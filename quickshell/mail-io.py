#!/usr/bin/env python3
"""Mail backend for Mail.qml (Q-039a + Q-039a2, 2026-12-04): IMAP + SMTP with the standard library only.

Every command prints ONE JSON object (except `idle`, which prints one JSON line per event). Nothing waits on a
keyboard; every network step has a timeout. Passwords only ever arrive on STDIN, never in argv, logs or prefs.

Accounts
  presets                             the providers the setup sheet knows (servers, ports, plain-words help, links)
  detect <email>                      the server settings for an address: presets, then (only for that domain, and
                                      the answer says so) the provider's DNS (MX, SRV) and Mozilla's public list
  accounts                            the accounts in their order (never the passwords)
  test <json>                         STDIN = password. Signs in to IMAP and SMTP with those settings
  addaccount <json>                   STDIN = password (or {"pending": id} from oauthpoll). Tests, then keeps it;
                                      the secret goes to the system keyring (secret-tool), else a 0600 file
  editaccount <id> <json>             label, name, colour, signature, identities, servers ... (STDIN = new password)
  reorder <json ids>                  the order of the accounts (rail, unified inbox, From menu)
  removeaccount <id>                  forgets the account, its secret and its cached mail (the server is untouched)
  oauthstart <json> | oauthpoll <json> <device_code>
                                      a Microsoft-style device-code sign-in (XOAUTH2) for providers that no longer
                                      take passwords; the refresh token never leaves this program
  oauthweb <google|microsoft>         the same in the browser (PKCE), with Nyxus's own registered app; answers when the
                                      person is done. Off until OAUTH_APPS has its client ID (`presets` says: signin)
Mail (everything read is cached in ~/.cache/nyxus/mail, 0700: offline reading)
  folders <acct>                      folders with special uses (SPECIAL-USE, XLIST, then names: iCloud "Sent
                                      Messages" / "Deleted Messages", Gmail "[Gmail]/..."), unread counts
  sync <acct> <folder> [n]            incremental: new headers + previews, changed flags, gone messages; rules,
                                      blocked senders and muted threads run on newly arrived mail
  list <acct> <folder>                the cached headers, newest first (instant, offline)
  body <acct> <folder> <uid> [remote] one message: text, safe rich text, attachments (with a "risky" mark),
                                      deceptive links, unsubscribe options (acct "@file" + folder PATH = an .eml file)
  prefetch <acct> <folder> <n>        download the newest n bodies for reading offline
  flag <acct> <folder> <uids> <+|-> <seen|flagged|answered>      flagall <acct> <folder> <+|-> seen
  move | trash | empty | search | localsearch | mkfolder | renfolder | rmfolder
  att <acct> <folder> <uid> <n> <dest>     one attachment ("-" = a private temp copy to open); safe names
  saveeml <acct> <folder> <uid> <dest>     the whole message as an .eml file;  openeml <path>
  unsub <acct> <folder> <uid> [go]    how to leave a mailing list (one-click POST, mailto, or the web page)
  check                               new mail in every Inbox (incremental sync), for notifications + the badge
  idle <acct>                         IMAP IDLE (push) on the Inbox: one JSON line per change; reconnects by itself
  contacts                            addresses from mail + the ones mail was sent to, for To: completion
  prefs | setprefs <json>             see DEFAULT_PREFS
  kv <name> | setkv <name> <json>     rules, vip, blocked, templates, searches (lists kept in ~/.config/nyxus/mail)
                                      <json> of setkv may be "-" (or omitted) to read the JSON list (or {"value", "before"}) on STDIN
  marks | setmark <json>              colour flags, muted threads, snoozes and reminders (~/.local/state/nyxus/mail)
  due                                 snoozes that are over, reminders that are due, follow-ups nobody answered
Sending
  send <acct> <json>                  {from, to, cc, bcc, subject, text, html, inline[], attachments[], followUp}
  queue <acct> <json> | outbox | unqueue <id> | sendqueue          send later (scheduled); unqueue puts it in the drafts
  drafts | savedraft <json> | dropdraft <id>                         local drafts: never lost
                                      a <json> of send, queue and savedraft that is "-" comes on STDIN (a long letter)
  fileinfo <json paths>               sizes of files to attach (big-attachment warning)
  spell <lang>                        STDIN = text; misspelled words with UTF-16 offsets and suggestions (hunspell)
  addword <word>                      into the personal dictionary
Dialogs
  pickatt | pickimg | picksave <name> | pickeml
"""
from __future__ import annotations

import base64
import contextlib
import email
import email.header
import email.policy
import email.utils
import fcntl
import hashlib
import hmac
import html as htmlmod
import imaplib
import json
import mimetypes
import os
import quopri
import random
import re
import secrets
import select
import shutil
import smtplib
import socket
import ssl
import struct
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
from email.message import EmailMessage
from html.parser import HTMLParser
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nyxus_pick  # noqa: E402
import nyxus_safe as _safe  # noqa: E402  (everything in CONF: a file that can not be read is never written over)

CONF = Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config")) / "nyxus" / "mail"
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache")) / "nyxus" / "mail"
STATE = Path(os.environ.get("XDG_STATE_HOME") or (Path.home() / ".local" / "state")) / "nyxus" / "mail"
TIMEOUT = int(os.environ.get("NYXUS_MAIL_TIMEOUT") or 25)
LOCAL_HOSTS = ("localhost", "127.0.0.1", "::1")
MS_AUTHORITY = "https://login.microsoftonline.com/consumers/oauth2/v2.0"
MS_SCOPE = "https://outlook.office.com/IMAP.AccessAsUser.All https://outlook.office.com/SMTP.Send offline_access"
# Nyxus's own apps for `oauthweb` (RFC 8252 + PKCE). No client ID = that sign-in is off. The IDs come from registering
# Nyxus with each company and are public by design, and so is the "secret" Google gives a desktop app (its token server
# insists on one). `host` is the loopback name each company accepts with any port.
OAUTH_APPS = {
    "google": {"name": "Google", "client": "", "secret": "", "host": "127.0.0.1", "scope": "https://mail.google.com/",
               "authorize": "https://accounts.google.com/o/oauth2/v2/auth", "token": "https://oauth2.googleapis.com/token",
               "extra": {"access_type": "offline", "prompt": "consent"}},
    "microsoft": {"name": "Microsoft", "client": "", "secret": "", "host": "localhost", "scope": MS_SCOPE,
                  "authorize": "https://login.microsoftonline.com/common/oauth2/v2.0/authorize",
                  "token": "https://login.microsoftonline.com/common/oauth2/v2.0/token", "extra": {"prompt": "select_account"}},
}
OAUTH_WAIT = 300                                 # seconds a person has to finish in the browser

PRESETS = [
    {"id": "icloud", "name": "iCloud Mail", "domains": ["icloud.com", "me.com", "mac.com"],
     "imap": ["imap.mail.me.com", 993, "ssl"], "smtp": ["smtp.mail.me.com", 587, "starttls"], "maxMB": 20,
     "user": "email", "secret": "App-specific password",
     "help": "iCloud needs an app-specific password, not your Apple Account password. On account.apple.com sign in, "
             "open Sign-In and Security → App-Specific Passwords, press +, name it “Nyxus Mail” and copy the "
             "password it shows (four groups of letters) into the box below. Your Apple Account needs two-factor "
             "authentication, which almost every account already has. Use your full @icloud.com address.",
     "url": "https://account.apple.com/account/manage"},
    {"id": "gmail", "name": "Gmail", "domains": ["gmail.com", "googlemail.com"],
     "imap": ["imap.gmail.com", 993, "ssl"], "smtp": ["smtp.gmail.com", 465, "ssl"], "maxMB": 25,
     "user": "email", "secret": "App password",
     "help": "Gmail needs an app password, and Google only offers those once 2-Step Verification is on. On "
             "myaccount.google.com open Security → 2-Step Verification (turn it on if it is off), then search "
             "“App passwords”, make one called “Nyxus Mail” and copy the 16 letters into the box below. "
             "Archive moves mail to All Mail, the way Gmail does it.",
     "url": "https://myaccount.google.com/apppasswords"},
    {"id": "outlook", "name": "Outlook.com / Hotmail", "domains": ["outlook.com", "hotmail.com", "live.com", "msn.com",
                                                                    "hotmail.co.uk", "outlook.co.uk", "live.co.uk"],
     "imap": ["outlook.office365.com", 993, "ssl"], "smtp": ["smtp-mail.outlook.com", 587, "starttls"], "maxMB": 20,
     "user": "email", "secret": "Password", "auth": "oauth", "oauth": {"authority": MS_AUTHORITY, "scope": MS_SCOPE, "client": ""},
     "help": "Microsoft no longer lets mail apps sign in with a password for Outlook.com and Hotmail; it wants a "
             "Microsoft sign-in in the browser. Choose “Sign in with Microsoft”: Mail shows a short code, you open "
             "microsoft.com/link, type the code and approve. Microsoft asks every app to have its own app ID for "
             "this; paste yours under Server settings (one-time, free: entra.microsoft.com → App registrations → "
             "New, “Personal Microsoft accounts”, allow public client flows). This is for personal accounts: "
             "work and school accounts on Microsoft 365 cannot sign in here yet.",
     "url": "https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade"},
    {"id": "yahoo", "name": "Yahoo Mail", "domains": ["yahoo.com", "ymail.com", "rocketmail.com", "yahoo.co.uk"],
     "imap": ["imap.mail.yahoo.com", 993, "ssl"], "smtp": ["smtp.mail.yahoo.com", 465, "ssl"], "maxMB": 25,
     "user": "email", "secret": "App password",
     "help": "Yahoo needs an app password. On login.yahoo.com open Account security → Generate app password, name "
             "it “Nyxus Mail” and copy it into the box below.",
     "url": "https://login.yahoo.com/account/security"},
    {"id": "aol", "name": "AOL Mail", "domains": ["aol.com", "aim.com"],
     "imap": ["imap.aol.com", 993, "ssl"], "smtp": ["smtp.aol.com", 465, "ssl"], "maxMB": 25,
     "user": "email", "secret": "App password",
     "help": "AOL needs an app password. On login.aol.com open Account security → Generate app password, name it "
             "“Nyxus Mail” and copy it into the box below.",
     "url": "https://login.aol.com/account/security"},
    {"id": "fastmail", "name": "Fastmail", "domains": ["fastmail.com", "fastmail.fm", "messagingengine.com"],
     "imap": ["imap.fastmail.com", 993, "ssl"], "smtp": ["smtp.fastmail.com", 465, "ssl"], "maxMB": 50,
     "user": "email", "secret": "App password",
     "help": "Fastmail needs an app password: Settings → Privacy & Security → Manage app passwords → New app "
             "password, access “Mail (IMAP/POP/SMTP)”. Copy it into the box below.",
     "url": "https://app.fastmail.com/settings/security/apppasswords"},
    {"id": "proton", "name": "Proton Mail (Bridge)", "domains": ["proton.me", "protonmail.com", "pm.me", "protonmail.ch"],
     "imap": ["127.0.0.1", 1143, "starttls"], "smtp": ["127.0.0.1", 1025, "starttls"], "maxMB": 25,
     "user": "email", "secret": "Bridge password",
     "help": "Proton Mail works through Proton Mail Bridge running on this computer (a paid Proton plan). Open the "
             "Bridge, pick your account and copy the password the Bridge shows (not your Proton password).",
     "url": "https://proton.me/mail/bridge"},
    {"id": "other", "name": "Other (IMAP)", "domains": [], "imap": ["", 993, "ssl"], "smtp": ["", 465, "ssl"], "maxMB": 25,
     "user": "email", "secret": "Password",
     "help": "Most providers work with the address and password. If sign-in fails, your provider's help page "
             "lists the IMAP and SMTP servers (Server settings below) and whether it wants an app password.",
     "url": ""},
]
# a domain whose mail is handled by a big provider (Google Workspace, Microsoft 365, iCloud custom domains ...)
MX_PROVIDERS = [("google.com", "gmail"), ("googlemail.com", "gmail"), ("outlook.com", "outlook"), ("icloud.com", "icloud"),
                ("yahoodns.net", "yahoo"), ("messagingengine.com", "fastmail"), ("protonmail.ch", "proton"), ("aol.com", "aol")]
RISKY = {".desktop", ".sh", ".bash", ".run", ".bin", ".appimage", ".exe", ".msi", ".bat", ".cmd", ".com", ".scr", ".pif",
         ".vbs", ".vbe", ".js", ".jse", ".wsf", ".ps1", ".jar", ".py", ".pl", ".lnk", ".reg", ".hta", ".deb", ".rpm",
         ".dmg", ".pkg", ".iso", ".img", ".html", ".htm", ".svg"}


_NOTES: list[dict] = []                          # what happened to the files on the way: every answer brings it along


def out(obj) -> None:
    if _NOTES and isinstance(obj, dict):
        obj = dict(obj, notes=_NOTES)
    json.dump(obj, sys.stdout, ensure_ascii=False)


def _private_dir(p: Path) -> Path:
    p.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(p, 0o700)
    except OSError:
        pass
    return p


def _umask_mode() -> int:
    """The mode a new file would get from the user's umask (0644 under the usual 022)."""
    um = os.umask(0)
    os.umask(um)
    return 0o666 & ~um


def _atomic(path: Path, data: bytes, mode: int = 0o600, own_dir: bool = True) -> None:
    """Write atomically. own_dir=True: the folder is one of Mail's own and is made private (0700).
    own_dir=False: a folder the user picked; it must exist and is never touched (Q-039a D5)."""
    if own_dir:
        _private_dir(path.parent)
    elif not path.parent.is_dir():
        raise FileNotFoundError(str(path.parent))
    fd, tmp = tempfile.mkstemp(prefix="." + path.name[:40] + ".", dir=str(path.parent))
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def _jload(p: Path, default):
    try:
        v = json.loads(p.read_text(encoding="utf-8"))
        return v if isinstance(v, type(default)) else default
    except (OSError, ValueError):
        return default


def _jsave(p: Path, v, indent: int | None = 1) -> None:
    _atomic(p, (json.dumps(v, ensure_ascii=False, indent=indent, separators=None if indent else (",", ":")) + "\n").encode("utf-8"))


def _nid() -> str:
    return hashlib.sha1(("%s-%s" % (time.time(), random.random())).encode()).hexdigest()[:10]


# ── the person's files: accounts, passwords, lists and preferences, by nyxus_safe's rules (T-0155, T-0236) ──
# One that can not be read stays as it is, and nothing is saved to it. A damaged one is kept beside the new one. A change
# is read, made and saved under one lock. Nothing slow (a server, the keyring) runs inside it: others wait 10 s at most.
class StoreError(Exception):
    """One of the files in CONF can not be used. `store` says which and why; Mail.qml has the words (storeWords)."""
    def __init__(self, store: dict):
        super().__init__(store["text"])
        self.store = store


def _accounts_file() -> Path:
    return CONF / "accounts.json"


def _secrets_file() -> Path:
    return CONF / "secrets.json"


#: The lists and the preferences (T-0236): what each holds, and how a new one starts.
#: `marks` (T-0269: colour flags, muted threads, snoozes, reminders) lives in STATE and goes by the same rules.
LISTS = {"rules": [], "blocked": [], "vip": [], "templates": [], "searches": [], "contacts": {}, "prefs": {}, "marks": {}}


def _what(p: Path) -> str:
    return p.name.split(".")[0]                  # also of a copy: rules.json.bak


def _shape(p: Path):
    return lambda d: isinstance(d, type(LISTS.get(_what(p), {} if p.name.startswith("secrets") else [])))


def _store(p: Path, state: str, text: str) -> dict:
    """state: closed | shape (whole, but no such list: only for LISTS) | damaged (no backup) | backup (in use) when looking; restored | aside | odd | emptied | left after a change;
    unsaved (nothing was changed) | partly (something was) | stray (a password without its account) | copy (it can not be read)
    when a change was refused."""
    copies = sorted(_safe.beside(p, "kept" if state == "odd" else "corrupt"), key=lambda c: c.lstat().st_ctime_ns)
    home, s = str(Path.home()) + "/", str(p)
    return {"what": _what(p) if _what(p) in LISTS else "secrets" if p.name.startswith("secrets") else "accounts", "state": state, "text": text,
            "file": "~/" + s[len(home):] if s.startswith(home) else s, "kept": copies[-1].name if copies else ""}


def _look(p: Path) -> tuple:
    """(what is in it, what is wrong with it or None). Nothing on the disk changes."""
    d, note = _safe.read_json(p, validate=_shape(p), look=True)
    why = _safe.unreadable(p)
    if why:
        return None, _store(p, "closed", why)
    if note and _what(p) in LISTS and _other_shape(p):
        return None, _store(p, "shape", "%s does not hold what Mail keeps there. It was left as it is, and nothing is saved to it." % p.name)
    if not note and d is None and _safe.beside(p, "corrupt") and not p.with_name(p.name + ".bak").exists():
        note = "%s was damaged and is set aside; nothing was saved since." % p.name
    return d, _store(p, "damaged" if d is None else "backup", note) if note else None


def _other_shape(p: Path) -> bool:
    """Whole JSON of another kind: not damage, somebody or something else wrote it. It is not Mail's to replace."""
    try:
        raw = _safe.read_bytes(p)
        return raw is not None and not _shape(p)(_safe.parse_json(raw))
    except (OSError, ValueError):
        return False


def _open(p: Path):
    """What is in it, for a change: only inside `locked`. A damaged file is set aside and its backup comes back."""
    d, note = _safe.read_json(p, validate=_shape(p))
    why = _safe.unreadable(p)
    if why:
        raise StoreError(_store(p, "closed", why))
    if note:
        _NOTES.append(_store(p, "aside" if d is None else "restored", note))
    return d


def _save(p: Path, v, keep_bak: bool = True, indent: int | None = 1) -> None:
    try:
        _private_dir(p.parent)
    except OSError:
        pass                                     # write_json says why
    err = _safe.write_json(p, v, indent=indent, mode=0o600, keep_bak=keep_bak, validate=_shape(p))
    if err:
        raise StoreError(_store(p, "partly" if _NOTES and _what(p) not in LISTS else "unsaved", err))


def _readable(p: Path) -> None:
    """Before something that can not be taken back (a sign-in, a password in the keyring)."""
    why = _safe.unreadable(p)
    if why:
        raise StoreError(_store(p, "closed", why))


def _list_file(name: str) -> Path:
    return (STATE if name == "marks" else CONF) / (name + ".json")


def _tell(store: dict) -> None:
    if store not in _NOTES:
        _NOTES.append(store)


def _list(name: str):
    """One of LISTS, to use it. StoreError when it can not be used: never "there is nothing in it"."""
    d, bad = _look(_list_file(name))
    if d is None and bad:
        raise StoreError(bad)
    if bad:
        _tell(bad)
    return LISTS[name].copy() if d is None else d


def _change_list(name: str) -> tuple:
    """(what is in it or None, is that all there was), about to be changed and saved (inside `locked`)."""
    p = _list_file(name)
    d, bad = _look(p)
    if not bad:
        return d, True
    if bad["state"] in ("closed", "shape"):
        raise StoreError(bad)
    return _open(p), False


def _is_account(a) -> bool:
    return isinstance(a, dict) and all(isinstance(a.get(k), str) and a[k] for k in ("id", "email"))


# ── accounts and secrets ────────────────────────────────────────────────────────────────────────
def _accounts() -> list:
    d, bad = _look(_accounts_file())
    if d is None and bad:
        raise StoreError(bad)                    # never "there are no accounts"
    return [a for a in d or [] if _is_account(a)]


def _change_accounts(first: bool = False) -> list:
    """The accounts, about to be changed and saved (inside `locked`). first: a new list may start when the old one is lost."""
    p = _accounts_file()
    seen = [] if first else _accounts()
    notes_before = len(_NOTES)
    d = _open(p) or []
    good = [a for a in d if _is_account(a)]
    if not first and seen and not good:
        del _NOTES[notes_before:]
        raise StoreError(_store(p, "closed", "%s could not be read from its backup just now. Nothing was changed; try again." % p.name))
    if good != d:
        _NOTES.append(_store(p, "odd", _safe.keep_copy(p)))
    return good


def _account(aid: str) -> dict:
    for a in _accounts():
        if a["id"] == aid:
            return a
    raise LookupError("That mail account is no longer set up.")


def cmd_accounts(lists: bool = False) -> dict:
    """What is there, and what is wrong with the two files (lists: and with the lists and preferences). ok is False when the list itself can not be read."""
    d, bad = _look(_accounts_file())
    stores = [bad] if bad else []
    if d is None or any(_is_account(a) and a.get("secretIn") != "keyring" for a in d):
        stores += [x for x in (_look(_secrets_file())[1],) if x]
    if lists:
        stores += [x for x in (_look(_list_file(n))[1] for n in LISTS) if x]
    closed = bool(bad) and bad["state"] == "closed"
    return {"ok": not closed, "error": bad["text"] if closed else "", "stores": stores,
            "accounts": [_public(a) for a in d or [] if _is_account(a)]}


def _public(a: dict) -> dict:
    return {k: v for k, v in a.items() if k not in ("password", "pending")}


def _secret_tool() -> str:
    return shutil.which("secret-tool") or ""


def _to_keyring(aid: str, pw: str) -> bool:
    st = _secret_tool()
    try:
        return bool(st) and subprocess.run([st, "store", "--label=Nyxus Mail " + aid, "service", "nyxus-mail", "account", aid],
                                           input=pw, capture_output=True, text=True, timeout=15).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def _clear_keyring(aid: str) -> None:
    st = _secret_tool()
    if st:
        try:
            subprocess.run([st, "clear", "service", "nyxus-mail", "account", aid], capture_output=True, timeout=15,
                           stdin=subprocess.DEVNULL)
        except (OSError, subprocess.TimeoutExpired):
            pass


def _keep_secret(aid: str, pw: str, in_keyring: bool) -> str:
    """Inside `locked`. In the keyring already: the file must not hold an older one. Else into the file."""
    if in_keyring:
        try:
            _drop_file_secret(aid)
        except StoreError as e:
            if e.store["state"] == "unsaved":
                e.store["state"] = "partly"      # the new one is in the keyring
            _NOTES.append(e.store)               # the keyring's counts; the older one goes with the account at the latest
        return "keyring"
    _save(_secrets_file(), dict(_open(_secrets_file()) or {}, **{aid: pw}))
    return "file"


def _renew_secret(aid: str, pw: str) -> None:
    """A sign-in that renewed itself while mail was read. Not for an account that was removed meanwhile."""
    kept, there = _to_keyring(aid, pw), True
    with _safe.locked(_accounts_file()):
        try:
            there = any(a["id"] == aid for a in _accounts())
            if there:
                _keep_secret(aid, pw, kept)
        except StoreError as e:
            _NOTES.append(e.store)
    if kept and not there:
        _clear_keyring(aid)


def _copies() -> dict:
    """The copies of secrets.json and what is in each: backups, set-aside and kept ones. StoreError when one can not be read
    now (closed, a read error, a link to a drive that is not there): that is no damaged one, and may be the last good one."""
    f, out = _secrets_file(), {}
    for p in sorted({f.with_name("secrets.json.bak"), *CONF.glob("secrets.json.bak*"), *(c for w in ("bak", "corrupt", "kept") for c in _safe.beside(f, w))}):
        try:
            if os.path.lexists(p) and (not p.exists() or p.is_file()):       # a folder or a pipe is no copy
                out[p] = _safe.read_bytes(p) or b""
        except OSError as e:
            raise StoreError(_store(p, "copy", "%s can not be read (%s), and the password may be in it. It was left as it is, and the account was not removed."
                                    % (p.name, e.strerror or e))) from None
    return out


def _drop_file_secret(aid: str, gone: bool = False) -> None:
    """The password leaves secrets.json and its copies. Inside `locked`. StoreError when one of them can not be read or saved.
    gone: the account is being removed, so damaged copies are emptied too, and what a save that was ended half way left goes.
    The copies come first: refused there, secrets.json still has the password."""
    n = len(_NOTES)
    d = _open(_secrets_file())
    changed = len(_NOTES) > n
    damaged = _clean_copies(aid, gone)
    if d is not None and (aid in d or changed):
        _save(_secrets_file(), {k: v for k, v in d.items() if k != aid}, keep_bak=False)
        damaged = _clean_copies(aid, gone)       # a save can set one more aside
    if not gone:
        return
    own = {_secrets_file().with_name("secrets.json.bak"), *(c for w in ("bak", "corrupt", "kept") for c in _safe.beside(_secrets_file(), w))}
    empty = {p.name: p for p in damaged if p in own and _wipe(p)}             # emptied, not deleted: it still shows what happened
    for p in {*_safe.leftovers(_secrets_file()), *CONF.glob(".secrets.json.*")}:          # the second: from before T-0155
        _wipe(p)
    for x in _NOTES[n:]:
        if x["state"] in ("restored", "aside") and empty.pop(x["kept"], None):
            x.update(kept="", text="secrets.json was damaged. The damaged copy was emptied, so that the removed password is gone.")
    for p in empty.values():                     # kept until now, and the person was told so
        _NOTES.append(_store(p, "emptied", "%s was damaged and could hold the removed password, so nothing of it was kept." % p.name))


def _clean_copies(aid: str, gone: bool) -> list:
    """The password leaves every copy that reads well; the others keep theirs. -> the damaged ones, as they are."""
    try:
        copies = _copies()
    except StoreError:
        if gone:
            raise
        return []                                # nothing is removed: it goes with the account
    damaged = []
    for p, raw in copies.items():
        try:
            v = _safe.parse_json(raw)
        except ValueError:
            v = None
        if not isinstance(v, dict):
            damaged += [p] if raw else []        # an empty one has nothing to lose
        elif aid in v:
            del v[aid]
            err = _safe.write_bytes(p, (json.dumps(v, indent=1) + "\n").encode(), keep_bak=False, mode=0o600)
            if err:                              # a good copy is never emptied
                raise StoreError(_store(p, "partly" if _NOTES else "unsaved", err))
    return damaged


def _wipe(p: Path) -> bool:
    """Nothing of it stays, also not in the file a link leads to. One that can not be emptied goes; else it is named (False)."""
    far = Path(os.path.realpath(p))
    try:
        os.truncate(far, 0)
        if p.name.startswith("."):
            far.unlink()
    except OSError as e:
        try:
            far.unlink()
        except OSError:
            _NOTES.append(_store(far, "left", "%s can not be changed (%s), and a password may still be in it." % (far.name, e.strerror or e)))
            return False
    return True


def _secret(aid: str) -> str:
    st = _secret_tool()
    if st:
        try:
            r = subprocess.run([st, "lookup", "service", "nyxus-mail", "account", aid], capture_output=True, text=True,
                               timeout=15, stdin=subprocess.DEVNULL)
            if r.returncode == 0 and r.stdout:
                return r.stdout.rstrip("\n")
        except (OSError, subprocess.TimeoutExpired):
            pass
    d, bad = _look(_secrets_file())
    pw = str((d or {}).get(aid) or "")
    if bad and not pw:
        raise StoreError(bad)                    # not "wrong password": the server is not even asked
    return pw


def _forget_tokens(aid: str) -> None:
    t = _jload(STATE / "tokens.json", {})
    if aid in t:
        del t[aid]
        _jsave(STATE / "tokens.json", t)


# ── OAuth 2.0 for XOAUTH2: the device code (RFC 8628) and, with Nyxus's own app, the browser (PKCE) ──
def _oauth_app(app: str) -> dict:
    o = OAUTH_APPS.get(app)
    if not o:
        raise ValueError("Nyxus has no browser sign-in for that service.")
    if not o["client"]:
        raise ValueError("Signing in with %s is not available in Nyxus yet." % o["name"])
    return o


def _oauth_conf(a: dict) -> dict:
    o = dict(a.get("oauth") or {})
    if o.get("app"):                             # signed in with `oauthweb`: everything comes from the table above
        return _oauth_app(str(o["app"]))
    o.setdefault("authority", MS_AUTHORITY)
    o.setdefault("scope", MS_SCOPE)
    auth = str(o.get("authority") or "").rstrip("/")
    u = urllib.parse.urlparse(auth)
    if u.scheme != "https" and not (u.scheme == "http" and u.hostname in LOCAL_HOSTS):
        raise ValueError("The sign-in server has to be an https:// address.")
    o["authority"] = auth
    o["token"] = auth + "/token"
    if not str(o.get("client") or "").strip():
        raise ValueError("Paste the app ID (client ID) under Server settings first. The help above says where it comes from.")
    return o


def _post_form(url: str, fields: dict, timeout: int = 20) -> tuple[int, dict]:
    data = urllib.parse.urlencode(fields).encode()
    req = urllib.request.Request(url, data=data, headers={"Content-Type": "application/x-www-form-urlencoded",
                                                          "Accept": "application/json", "User-Agent": "Nyxus-Mail"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:  # noqa: S310 (https, or the loopback in tests)
            return r.status, json.loads(r.read().decode() or "{}")
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read().decode() or "{}")
        except ValueError:
            return e.code, {"error": "http %d" % e.code}


def _keep_pending(r: dict) -> str:
    """Hold a finished sign-in until `addaccount` moves it to the keyring. One nobody came back for goes after an hour."""
    d = _private_dir(STATE / "pending")
    for p in d.glob("*.json"):
        try:
            if time.time() - p.stat().st_mtime > 3600:
                p.unlink()
        except OSError:
            pass
    pid = secrets.token_hex(8)
    _jsave(d / (pid + ".json"), {"oauth": 1, "refresh": r["refresh_token"], "access": r.get("access_token", ""),
                                 "exp": time.time() + int(r.get("expires_in") or 0) - 60})
    return pid


def _open_browser(url: str) -> bool:
    try:
        return subprocess.run(["xdg-open", url], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL, timeout=20).returncode == 0
    except subprocess.TimeoutExpired:
        return True                              # a browser that was not running yet can stay in the foreground
    except OSError:
        return False


def cmd_oauthweb(app: str) -> dict:
    """Sign in in the browser: it comes back to a port on this computer only, open just for this (RFC 8252)."""
    import http.server                           # only this needs it; Mail starts this program often
    o = _oauth_app(app)
    state, verifier, got = secrets.token_urlsafe(24), secrets.token_urlsafe(64), {}

    class Back(http.server.BaseHTTPRequestHandler):
        timeout = 5

        def do_GET(self):  # noqa: N802
            u = urllib.parse.urlparse(self.path)
            q = {k: v[0] for k, v in urllib.parse.parse_qs(u.query).items()}
            # Any page or program here can call this port. Only the answer to this very request counts.
            mine = u.path == "/" and hmac.compare_digest(q.get("state", "").encode(), state.encode())
            if mine and not got:
                got.update(q)
            text = ("You can close this tab and go back to Nyxus Mail." if mine else "Nothing to see here.").encode()
            self.send_response(200 if mine else 404)
            for k, v in (("Content-Type", "text/plain; charset=utf-8"), ("Content-Length", str(len(text))),
                         ("Cache-Control", "no-store"), ("Referrer-Policy", "no-referrer"), ("Connection", "close")):
                self.send_header(k, v)
            self.end_headers()
            self.wfile.write(text)

        def log_message(self, *_a):              # the default writes the address, and the code in it, to stderr
            pass

    with http.server.HTTPServer(("127.0.0.1", 0), Back) as srv:
        srv.timeout = 1
        back = "http://%s:%d/" % (o["host"], srv.server_port)
        challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
        ask = {"client_id": o["client"], "redirect_uri": back, "response_type": "code", "scope": o["scope"], "state": state,
               "code_challenge": challenge, "code_challenge_method": "S256", **o["extra"]}
        if not _open_browser(o["authorize"] + "?" + urllib.parse.urlencode(ask)):
            return {"ok": False, "error": "The browser could not be opened."}
        t_end = time.monotonic() + OAUTH_WAIT
        while not got and time.monotonic() < t_end:
            srv.handle_request()
    if not got:
        return {"ok": False, "error": "The sign-in was not finished in time. Start it again."}
    if not got.get("code"):
        return {"ok": False, "error": "The sign-in was turned down in the browser." if got.get("error") == "access_denied"
                else "The sign-in didn't finish: %s" % (got.get("error_description") or got.get("error") or "no code")}
    form = {"client_id": o["client"], "grant_type": "authorization_code", "code": got["code"], "redirect_uri": back,
            "code_verifier": verifier}
    code, r = _post_form(o["token"], dict(form, client_secret=o["secret"]) if o["secret"] else form)
    if code != 200 or not r.get("refresh_token"):
        return {"ok": False, "error": "The sign-in didn't finish: %s" % (r.get("error_description") or r.get("error") or code)}
    return {"ok": True, "pending": _keep_pending(r), "oauth": {"app": app}}


def cmd_oauthstart(blob: str) -> dict:
    o = _oauth_conf(json.loads(blob))
    code, r = _post_form(o["authority"] + "/devicecode", {"client_id": o["client"], "scope": o["scope"]})
    if code != 200 or not r.get("device_code"):
        return {"ok": False, "error": "The sign-in server said no: %s" % (r.get("error_description") or r.get("error") or code)}
    return {"ok": True, "user_code": r["user_code"], "verification_uri": r.get("verification_uri") or r.get("verification_url", ""),
            "device_code": r["device_code"], "interval": int(r.get("interval") or 5), "expires_in": int(r.get("expires_in") or 900)}


def cmd_oauthpoll(blob: str, device_code: str) -> dict:
    o = _oauth_conf(json.loads(blob))
    t_end = time.monotonic() + 900
    wait = 2
    while time.monotonic() < t_end:
        code, r = _post_form(o["token"], {"client_id": o["client"], "device_code": device_code,
                                          "grant_type": "urn:ietf:params:oauth:grant-type:device_code"})
        if code == 200 and r.get("refresh_token"):
            return {"ok": True, "pending": _keep_pending(r)}
        err = r.get("error", "")
        if err == "authorization_pending":
            time.sleep(wait)
            continue
        if err == "slow_down":
            wait += 5
            time.sleep(wait)
            continue
        if err in ("authorization_declined", "access_denied"):
            return {"ok": False, "error": "The sign-in was turned down in the browser."}
        if err == "expired_token":
            return {"ok": False, "error": "The code ran out of time. Start the sign-in again."}
        return {"ok": False, "error": "The sign-in didn't finish: %s" % (r.get("error_description") or err or code)}
    return {"ok": False, "error": "The code ran out of time. Start the sign-in again."}


def _access_token(a: dict, secret: str) -> str:
    try:
        s = json.loads(secret)
    except ValueError:
        raise ValueError("This account's sign-in is missing. Remove the account and add it again.")
    toks = _jload(STATE / "tokens.json", {})
    t = toks.get(a.get("id", "")) or {}
    if t.get("access") and float(t.get("exp") or 0) > time.time():
        return t["access"]
    if s.get("access") and float(s.get("exp") or 0) > time.time():
        return s["access"]
    o = _oauth_conf(a)
    form = {"client_id": o["client"], "grant_type": "refresh_token", "refresh_token": s.get("refresh", ""), "scope": o["scope"]}
    code, r = _post_form(o["token"], dict(form, client_secret=o["secret"]) if o.get("secret") else form)
    if code != 200 or not r.get("access_token"):
        raise imaplib.IMAP4.error("AUTHENTICATIONFAILED the sign-in has expired: %s" % (r.get("error") or code))
    if a.get("id"):
        toks[a["id"]] = {"access": r["access_token"], "exp": time.time() + int(r.get("expires_in") or 3600) - 60}
        _jsave(STATE / "tokens.json", toks)
        if r.get("refresh_token") and r["refresh_token"] != s.get("refresh"):
            s["refresh"] = r["refresh_token"]
            s.pop("access", None)
            _renew_secret(a["id"], json.dumps(s))
    return r["access_token"]


def _xoauth(user: str, token: str) -> str:
    return "user=%s\x01auth=Bearer %s\x01\x01" % (user, token)


# ── connections + plain-words errors ────────────────────────────────────────────────────────────
def _ctx(host: str) -> ssl.SSLContext:
    ctx = ssl.create_default_context()           # TLS certificates are always verified ...
    if host in LOCAL_HOSTS:                       # ... except a bridge on this computer (Proton) with its own certificate
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
    return ctx


def _auth_failed(e: Exception) -> bool:
    """The server answered but said no to the email + password (as opposed to an unreachable server)."""
    s = str(e)
    low = s.lower()
    return ("authenticationfailed" in low or "auth" in low and ("fail" in low or "invalid" in low) or "535" in s
            or "534" in s or "credentials" in low or "login" in low and "fail" in low or "application-specific" in low)


def _offline() -> bool:
    """No default route at all: the computer is not on any network (only used to explain an error)."""
    try:
        for ln in Path("/proc/net/route").read_text().splitlines()[1:]:
            f = ln.split()
            if len(f) > 2 and f[1] == "00000000":
                return False
        for ln in Path("/proc/net/ipv6_route").read_text().splitlines():
            f = ln.split()
            if f and f[0] == "0" * 32 and f[1] == "00" and not f[-1].startswith("lo"):
                return False
    except OSError:
        return False
    return True


def _err(e: Exception, what: str) -> tuple[str, str]:
    """(kind, plain words). kind: auth | offline | server | tls | quota | other."""
    s = str(e)
    low = s.lower()
    if isinstance(e, StoreError):
        return "store", s
    if "552" in s and ("size" in low or "too large" in low or "exceed" in low):
        return "size", "The message is too big for the %s server. Send the big files another way (a share link) or in parts." % what
    if "overquota" in low or "quota" in low or "552" in s or "mailbox is full" in low:
        return "quota", "Your mailbox is full, so the server refused that. Empty Trash or delete big messages, then try again."
    if "application-specific password required" in low or "534-5.7.9" in s or "app password" in low:
        return "auth", "The %s server wants an app password, not your normal password. The help in the account setup says where to make one." % what
    if "web browser" in low or "webloginrequired" in low or "please log in via" in low:
        return "auth", "The %s server wants you to sign in once on its website first (a security check). Then try again." % what
    if isinstance(e, socket.gaierror) or "name or service not known" in low or "temporary failure in name" in low \
            or "network is unreachable" in low or getattr(e, "errno", 0) in (101, 113):
        if _offline():
            return "offline", "You're offline. Mail shows what's saved on this computer and reconnects by itself."
        return "server", "Couldn't find the %s server. Check the server name; Mail keeps trying." % what
    if isinstance(e, ConnectionRefusedError) or "refused" in low:
        return "server", "The %s server isn't answering right now (connection refused). Mail keeps trying." % what
    if isinstance(e, (socket.timeout, TimeoutError)) or "timed out" in low:
        return "server", "The %s server didn't answer in time. Mail keeps trying." % what
    if "unavailable" in low or "too many" in low or "try again later" in low or "421" in s:
        return "server", "The %s server is busy and asked to try again later. Mail will." % what
    if isinstance(e, ssl.SSLCertVerificationError) or "certificate" in low:
        return "tls", "The %s server's security certificate isn't valid, so Mail didn't send your password to it. (%s)" % (what, s[:80])
    if isinstance(e, ssl.SSLError) or "ssl" in low:
        return "tls", "A secure connection to the %s server couldn't be made. Check SSL / STARTTLS and the port. (%s)" % (what, s[:80])
    if _auth_failed(e):
        return "auth", "The %s server didn't accept that email and password. Many providers need an app password (see the help)." % what
    if isinstance(e, (ConnectionResetError, BrokenPipeError, EOFError)) or "eof" in low or "reset" in low:
        return "server", "The connection to the %s server dropped. Mail keeps trying." % what
    return "other", "%s: %s" % (what.capitalize(), s[:160])


def _plain_net(e: Exception, what: str) -> str:
    return _err(e, what)[1]


def _imap(a: dict, pw: str | None = None) -> imaplib.IMAP4:
    host, port, sec = a["imapHost"], int(a["imapPort"]), a.get("imapSec", "ssl")
    if sec == "none" and host not in LOCAL_HOSTS:
        raise ValueError("Mail without encryption is only allowed to this computer (a bridge). Choose SSL/TLS or STARTTLS.")
    secret = pw if pw is not None else _secret(a["id"])      # before the server is asked: without it there is nothing to say to it
    if sec == "ssl":
        m = imaplib.IMAP4_SSL(host, port, ssl_context=_ctx(host), timeout=TIMEOUT)
    else:
        m = imaplib.IMAP4(host, port, timeout=TIMEOUT)
        if sec == "starttls":
            m.starttls(ssl_context=_ctx(host))
    user = a.get("user") or a["email"]
    if a.get("auth") == "oauth":
        tok = _access_token(a, secret)
        m.authenticate("XOAUTH2", lambda _c: _xoauth(user, tok).encode())
    else:
        m.login(user, secret)
    return m


def _smtp(a: dict, pw: str | None = None) -> smtplib.SMTP:
    host, port, sec = a["smtpHost"], int(a["smtpPort"]), a.get("smtpSec", "ssl")
    if sec == "none" and host not in LOCAL_HOSTS:
        raise ValueError("Sending without encryption is only allowed to this computer (a bridge). Choose SSL/TLS or STARTTLS.")
    secret = pw if pw is not None else _secret(a["id"])      # before the server is asked: without it there is nothing to say to it
    if sec == "ssl":
        s = smtplib.SMTP_SSL(host, port, timeout=TIMEOUT, context=_ctx(host))
    else:
        s = smtplib.SMTP(host, port, timeout=TIMEOUT)
        s.ehlo()
        if sec == "starttls":
            s.starttls(context=_ctx(host))
            s.ehlo()
    user = a.get("user") or a["email"]
    if a.get("auth") == "oauth":
        tok = _access_token(a, secret)
        s.auth("XOAUTH2", lambda challenge=None: _xoauth(user, tok), initial_response_ok=True)
    else:
        s.login(user, secret)
    return s


def _bye(m) -> None:
    try:
        m.logout()
    except Exception:  # noqa: BLE001
        pass


def _q(name: str) -> str:
    """A folder name as an IMAP argument (quoted; modified UTF-7 for non-ASCII)."""
    return '"' + _utf7_enc(name).replace("\\", "\\\\").replace('"', '\\"') + '"'


def _utf7_enc(s: str) -> str:
    out_, buf = [], ""

    def flush():
        nonlocal buf
        if buf:
            b = base64.b64encode(buf.encode("utf-16-be")).decode().rstrip("=").replace("/", ",")
            out_.append("&" + b + "-")
            buf = ""
    for ch in s:
        if 0x20 <= ord(ch) <= 0x7e:
            flush()
            out_.append("&-" if ch == "&" else ch)
        else:
            buf += ch
    flush()
    return "".join(out_)


def _utf7_dec(s: str) -> str:
    out_, i = [], 0
    while i < len(s):
        if s[i] == "&":
            j = s.find("-", i)
            if j < 0:
                out_.append(s[i:])
                break
            if j == i + 1:
                out_.append("&")
            else:
                b = s[i + 1:j].replace(",", "/")
                b += "=" * (-len(b) % 4)
                try:
                    out_.append(base64.b64decode(b).decode("utf-16-be"))
                except Exception:  # noqa: BLE001
                    out_.append(s[i:j + 1])
            i = j + 1
        else:
            out_.append(s[i])
            i += 1
    return "".join(out_)


imaplib.Commands.setdefault("XLIST", ("AUTH", "SELECTED"))
LIST_RE = re.compile(rb'\((?P<flags>[^)]*)\) (?P<delim>"[^"]*"|NIL) (?P<name>.+)')


def _parse_list(line: bytes) -> dict | None:
    m = LIST_RE.match(line)
    if not m:
        return None
    flags = m.group("flags").decode(errors="replace").split()
    d = m.group("delim").decode()
    d = None if d == "NIL" else d.strip('"')
    raw = m.group("name").decode(errors="replace").strip()
    if raw.startswith('"') and raw.endswith('"'):
        raw = raw[1:-1].replace('\\"', '"').replace("\\\\", "\\")
    return {"flags": flags, "delim": d, "name": raw, "label": _utf7_dec(raw)}


SPECIAL = {"\\Inbox": "inbox", "\\Sent": "sent", "\\Drafts": "drafts", "\\Trash": "trash", "\\Junk": "junk", "\\Spam": "junk",
           "\\Archive": "archive", "\\All": "all", "\\AllMail": "all", "\\Flagged": "flagged", "\\Starred": "flagged",
           "\\Important": "important"}
GUESS = {"sent": "sent", "sent items": "sent", "sent mail": "sent", "sent messages": "sent", "outbox": "",
         "drafts": "drafts", "draft": "drafts", "trash": "trash", "deleted items": "trash", "deleted messages": "trash",
         "deleted": "trash", "bin": "trash", "junk": "junk", "spam": "junk", "junk e-mail": "junk", "junk email": "junk",
         "bulk mail": "junk", "archive": "archive", "archives": "archive", "all mail": "all", "starred": "flagged",
         "important": "important"}
ORDER = {"inbox": 0, "drafts": 1, "sent": 2, "archive": 3, "all": 4, "flagged": 5, "important": 6, "junk": 7, "trash": 8}


def _folders(m: imaplib.IMAP4) -> list:
    caps = _caps(m)
    lines = []
    if "XLIST" in caps and "SPECIAL-USE" not in caps:      # older Gmail / iCloud servers flag special folders here
        try:
            typ, data = m._simple_command("XLIST", '""', '"*"')
            if typ == "OK":
                lines = m._untagged_response(typ, data, "XLIST")[1] or []
        except Exception:  # noqa: BLE001
            lines = []
    if not [x for x in lines if isinstance(x, bytes)]:
        typ, lines = m.list()
    res, gmail_root = [], ""
    for line in lines or []:
        if not isinstance(line, bytes):
            continue
        f = _parse_list(line)
        if not f:
            continue
        if f["name"] in ("[Gmail]", "[Google Mail]"):
            gmail_root = f["name"]
        if "\\Noselect" in f["flags"] or "\\NonExistent" in f["flags"]:
            continue
        use = ""
        for fl in f["flags"]:
            if fl in SPECIAL:
                use = SPECIAL[fl]
        if use == "inbox" and f["name"].upper() != "INBOX":
            use = ""
        leaf = f["label"].split(f["delim"])[-1] if f["delim"] else f["label"]
        if not use:
            use = "inbox" if f["name"].upper() == "INBOX" else GUESS.get(leaf.lower(), "") if f["label"].count(f["delim"] or "\0") <= 1 else ""
        res.append({"name": f["name"], "label": "Inbox" if f["name"].upper() == "INBOX" else leaf, "path": f["label"],
                    "delim": f["delim"] or "", "depth": f["label"].count(f["delim"]) if f["delim"] else 0, "use": use, "group": ""})
    # Gmail: "[Gmail]/Sent Mail" sits under a hidden parent; show it at the top level; other folders are labels
    if gmail_root or any(x["path"].startswith(("[Gmail]", "[Google Mail]")) for x in res):
        for x in res:
            if x["path"].startswith(("[Gmail]/", "[Google Mail]/")):
                x["depth"] = max(0, x["depth"] - 1)
            elif x["use"] != "inbox":
                x["group"] = "labels"
    # one folder per special use (the first one the server flagged wins; a name guess never beats a flag)
    seen = set()
    for x in res:
        if x["use"] and x["use"] in seen:
            x["use"] = ""
        elif x["use"]:
            seen.add(x["use"])
    res.sort(key=lambda x: (1 if x["group"] else 0, ORDER.get(x["use"], 50), x["path"].lower()))
    return res


def _status(m: imaplib.IMAP4, name: str) -> dict:
    try:
        typ, data = m.status(_q(name), "(MESSAGES UNSEEN UIDNEXT)")
        s = (data[0] or b"").decode(errors="replace")
        g = lambda k: int(re.search(k + r" (\d+)", s).group(1)) if re.search(k + r" (\d+)", s) else 0  # noqa: E731
        return {"total": g("MESSAGES"), "unread": g("UNSEEN"), "uidnext": g("UIDNEXT")}
    except Exception:  # noqa: BLE001
        return {"total": 0, "unread": 0, "uidnext": 0}


def _caps(m: imaplib.IMAP4) -> set:
    return {c.upper() for c in (m.capabilities or ())}


# ── cache ───────────────────────────────────────────────────────────────────────────────────────
def _fkey(folder: str) -> str:
    return hashlib.sha1(folder.encode()).hexdigest()[:16]


def _cdir(aid: str) -> Path:
    return _private_dir(CACHE / re.sub(r"[^\w.-]", "_", aid))


def _hdrs_path(aid: str, folder: str) -> Path:
    return _cdir(aid) / ("h-" + _fkey(folder) + ".json")


def _meta_path(aid: str, folder: str) -> Path:
    return _cdir(aid) / ("m-" + _fkey(folder) + ".json")


def _body_path(aid: str, folder: str, uid: str) -> Path:
    return _private_dir(_cdir(aid) / ("b-" + _fkey(folder))) / (str(int(uid)) + ".eml")


def _dec(v) -> str:
    if v is None:
        return ""
    try:
        return str(email.header.make_header(email.header.decode_header(str(v))))
    except Exception:  # noqa: BLE001
        return str(v)


def _addr_list(v: str) -> list:
    return [{"name": _dec(n), "email": e} for n, e in email.utils.getaddresses([v or ""]) if e]


def _norm_subject(s: str) -> str:
    return re.sub(r"^\s*((re|fwd?|aw|sv|tr)\s*(\[\d+\])?\s*:\s*)+", "", s or "", flags=re.I).strip().lower()


HDR_FIELDS = "FROM TO CC SUBJECT DATE MESSAGE-ID IN-REPLY-TO REFERENCES CONTENT-TYPE CONTENT-TRANSFER-ENCODING LIST-UNSUBSCRIBE"
FETCH_HDR = "(UID FLAGS RFC822.SIZE INTERNALDATE BODY.PEEK[HEADER.FIELDS (%s)] BODY.PEEK[TEXT]<0.2048>%s)"


def _fetch_items(gmail: bool) -> str:
    return FETCH_HDR % (HDR_FIELDS, " X-GM-LABELS" if gmail else "")


def _gm_labels(meta: str) -> list:
    m = re.search(r"X-GM-LABELS \(((?:[^()\"]|\"(?:[^\"\\]|\\.)*\")*)\)", meta)
    if not m:
        return []
    out_ = []
    for t in re.findall(r'"((?:[^"\\]|\\.)*)"|(\S+)', m.group(1)):
        v = (t[0] or t[1]).replace('\\"', '"').replace("\\\\", "\\")
        if v and not v.startswith("\\"):
            out_.append(_utf7_dec(v))
        elif v == "\\Important":
            out_.append("Important")
    return out_


def _split_fetch(data: list) -> list:
    """imaplib's FETCH answer as one dict per message: meta text + header / text literals."""
    msgs, cur = [], None
    for part in data or []:
        if isinstance(part, tuple) and len(part) >= 2:
            meta = part[0].decode(errors="replace")
            if re.match(r"^\d+ \(", meta):
                cur = {"meta": meta, "hdr": b"", "text": b""}
                msgs.append(cur)
            elif cur is None:
                continue
            else:
                cur["meta"] += " " + meta
            nm = re.search(r"(BODY\[[^\]]*\](?:<\d+>)?) \{\d+\}$", meta)
            which = nm.group(1).upper() if nm else ""
            if "HEADER" in which:
                cur["hdr"] = part[1]
            elif "TEXT" in which:
                cur["text"] = part[1]
        elif isinstance(part, bytes):
            t = part.decode(errors="replace")
            if re.match(r"^\d+ \(", t):
                cur = {"meta": t, "hdr": b"", "text": b""}
                msgs.append(cur)
            elif cur is not None:
                cur["meta"] += " " + t
    return msgs


def _flags_of(meta: str) -> list:
    fm = re.search(r"FLAGS \(([^)]*)\)", meta)
    return fm.group(1).split() if fm else []


def _decode_part(body: bytes, cte: str, charset: str) -> str:
    cte = (cte or "").strip().lower()
    try:
        if cte == "quoted-printable":
            body = quopri.decodestring(body)
        elif cte == "base64":
            b = re.sub(rb"[^A-Za-z0-9+/=]", b"", body)
            b = b[: len(b) - len(b) % 4]
            body = base64.b64decode(b) if b else b""
    except Exception:  # noqa: BLE001
        pass
    try:
        return body.decode(charset or "utf-8", errors="replace")
    except LookupError:
        return body.decode("utf-8", errors="replace")


def _html_to_text(h: str) -> str:
    h = re.sub(r"(?is)<(script|style|head|title)[^>]*>.*?</\1>", " ", h)
    h = re.sub(r"(?is)<(style|script)[^>]*>.*$", " ", h)            # a cut-off style block in a partial
    h = re.sub(r"(?i)<li[^>]*>", "\n• ", h)
    h = re.sub(r"(?i)<br\s*/?>|</p>|</div>|</h\d>|</tr>|</li>|</ul>|</ol>", "\n", h)
    h = re.sub(r"(?i)<blockquote[^>]*>", "\n> ", h)
    h = re.sub(r"<[^>]*>?", "", h)
    return htmlmod.unescape(h)


def _snippet(hdr, text: bytes) -> str:
    """The first readable words of a message from the first 2 KB of its body (no full download)."""
    ctype_hdr = (hdr.get("Content-Type", "") if hdr is not None else "") or "text/plain"
    ct = hdr.get_content_type() if hdr is not None else "text/plain"
    cte = hdr.get("Content-Transfer-Encoding", "") if hdr is not None else ""
    charset = (hdr.get_content_charset() if hdr is not None else "") or ""
    body = text
    for _depth in range(3):
        if not ct.startswith("multipart/"):
            break
        bnd = re.search(r'boundary="?([^";\r\n]+)"?', str(ctype_hdr), re.I)
        if not bnd:
            return ""
        pieces = re.split(rb"(?m)^--" + re.escape(bnd.group(1).encode()) + rb"(?:--)?[ \t]*\r?$", body)
        chosen = None
        for p in pieces[1:]:
            p = p.lstrip(b"\r\n")
            sep = re.search(rb"\r?\n\r?\n", p)
            if not sep:
                continue
            ph = email.message_from_bytes(p[:sep.start()] + b"\r\n\r\n", policy=email.policy.compat32)
            pct = ph.get_content_type()
            if pct.startswith("multipart/") or pct in ("text/plain", "text/html"):
                if chosen is None or (pct == "text/plain" and chosen[1] != "text/plain"):
                    chosen = (p[sep.end():], pct, ph.get("Content-Transfer-Encoding", ""), ph.get_content_charset() or "", ph.get("Content-Type", ""))
                if pct == "text/plain" or pct.startswith("multipart/"):
                    break
        if not chosen:
            return ""
        body, ct, cte, charset, ctype_hdr = chosen
    if not ct.startswith("text/"):
        return ""
    s = _decode_part(body, cte, charset)
    if ct == "text/html":
        s = _html_to_text(s)
    lines = [ln.strip() for ln in s.splitlines() if ln.strip() and not ln.strip().startswith(">")]
    return re.sub(r"\s+", " ", " ".join(lines)).strip()[:220]


def _rows(data: list, labels: bool = False) -> list:
    rows = []
    for x in _split_fetch(data):
        um = re.search(r"UID (\d+)", x["meta"])
        if not um or not x["hdr"]:
            continue
        flags = _flags_of(x["meta"])
        sm = re.search(r"RFC822\.SIZE (\d+)", x["meta"])
        h = email.message_from_bytes(x["hdr"], policy=email.policy.compat32)
        frm = _addr_list(h.get("From", ""))
        date = h.get("Date", "")
        try:
            ts = email.utils.parsedate_to_datetime(date).timestamp() if date else 0
        except Exception:  # noqa: BLE001
            ts = 0
        if not ts:
            im = re.search(r'INTERNALDATE "([^"]+)"', x["meta"])
            try:
                ts = email.utils.parsedate_to_datetime(im.group(1)).timestamp() if im else 0
            except Exception:  # noqa: BLE001
                ts = 0
        ct = (h.get("Content-Type", "") or "").lower()
        refs = (h.get("References", "") or "").split()
        irt = (h.get("In-Reply-To", "") or "").strip().split(" ")[0]
        mid = (h.get("Message-ID", "") or "").strip()
        subj = _dec(h.get("Subject", "")).replace("\r", "").replace("\n", " ")
        try:
            snip = _snippet(h, x["text"]) if x["text"] else ""
        except Exception:  # noqa: BLE001
            snip = ""
        r = {"uid": int(um.group(1)), "subject": subj, "from": frm[0] if frm else {"name": "", "email": ""},
             "to": _addr_list(h.get("To", ""))[:8], "cc": _addr_list(h.get("Cc", ""))[:8], "date": ts,
             "seen": "\\Seen" in flags, "flagged": "\\Flagged" in flags, "answered": "\\Answered" in flags,
             "size": int(sm.group(1)) if sm else 0, "attach": "multipart/mixed" in ct, "mid": mid, "irt": irt,
             "thread": (refs[0] if refs else irt) or mid or ("s:" + _norm_subject(subj)), "list": bool(h.get("List-Unsubscribe")),
             "snippet": snip}
        if labels:
            r["labels"] = _gm_labels(x["meta"])
        rows.append(r)
    return rows


# kept for callers of the Q-039a name
def _parse_fetch(data: list) -> list:
    return _rows(data)


# ── body → safe rich text ───────────────────────────────────────────────────────────────────────
def _host(u: str) -> str:
    try:
        h = (urllib.parse.urlparse(u if "://" in u else "http://" + u).hostname or "").lower()
    except ValueError:
        return ""
    return h[4:] if h.startswith("www.") else h


class _Clean(HTMLParser):
    KEEP = {"p", "br", "div", "span", "b", "strong", "i", "em", "u", "s", "a", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol",
            "li", "blockquote", "pre", "code", "table", "tr", "td", "th", "thead", "tbody", "img", "hr", "center", "small", "big", "sub", "sup", "font"}
    DROP = {"script", "style", "head", "title", "iframe", "object", "embed", "form", "input", "button", "select", "textarea",
            "svg", "math", "noscript", "template", "video", "audio", "canvas", "link", "meta", "base", "frame", "frameset", "applet"}
    VOID = {"br", "img", "hr"}

    def __init__(self, remote: bool, cids: dict, colours: bool):
        super().__init__(convert_charrefs=True)
        self.remote, self.cids, self.colours = remote, cids, colours
        self.out, self.skip, self.blocked, self.links = [], 0, 0, 0
        self.a_href, self.a_text, self.deceptive = None, [], {}

    def handle_starttag(self, tag, attrs):
        if tag in self.DROP:
            if tag not in ("meta", "link", "base", "input"):
                self.skip += 1
            return
        if self.skip or tag not in self.KEEP:
            return
        a = dict(attrs)
        keep = []
        if tag == "a":
            href = (a.get("href") or "").strip()
            if re.match(r"^(https?:|mailto:)", href, re.I) and not re.search(r"[\s\"'<>]", href):
                keep.append('href="%s"' % htmlmod.escape(href, quote=True))
                self.links += 1
                self.a_href, self.a_text = href, []
        if tag == "img":
            src = (a.get("src") or "").strip()
            alt = a.get("alt") or ""
            if src.lower().startswith("cid:") and src[4:].strip("<>") in self.cids:
                keep.append('src="file://%s"' % htmlmod.escape(self.cids[src[4:].strip("<>")], quote=True))
            elif re.match(r"^https?:", src, re.I) and self.remote and not re.search(r"[\s\"'<>]", src):
                keep.append('src="%s"' % htmlmod.escape(src, quote=True))
            else:
                if re.match(r"^https?:", src, re.I):
                    self.blocked += 1
                self.out.append("<span>[%s]</span>" % htmlmod.escape(alt or "picture"))
                return
            for k in ("width", "height"):
                if (a.get(k) or "").isdigit():
                    keep.append('%s="%s"' % (k, min(int(a[k]), 640)))
        if tag in ("td", "th") and (a.get("colspan") or "").isdigit():
            keep.append('colspan="%s"' % a["colspan"])
        if self.colours:
            if a.get("color") and re.match(r"^#?[\w]{1,20}$", a["color"]):
                keep.append('color="%s"' % htmlmod.escape(a["color"], quote=True))
            if a.get("bgcolor") and tag in ("table", "tr", "td", "th") and re.match(r"^#?[\w]{1,20}$", a["bgcolor"]):
                keep.append('bgcolor="%s"' % htmlmod.escape(a["bgcolor"], quote=True))
            css = []
            for prop, val in re.findall(r"(?:^|;)\s*(color|background-color|font-weight|font-style|text-align)\s*:\s*([#\w%(),. -]{1,40})", a.get("style") or "", re.I):
                if "url" not in val.lower() and "expression" not in val.lower():
                    css.append("%s:%s" % (prop.lower(), val.strip()))
            if css:
                keep.append('style="%s"' % htmlmod.escape(";".join(css), quote=True))
        if tag == "font":
            tag = "span"
        self.out.append("<%s%s>" % (tag, (" " + " ".join(keep)) if keep else ""))

    def handle_endtag(self, tag):
        if tag in self.DROP:
            if tag not in ("meta", "link", "base", "input"):
                self.skip = max(0, self.skip - 1)
            return
        if self.skip or tag not in self.KEEP or tag in self.VOID:
            return
        if tag == "a" and self.a_href is not None:
            shown = "".join(self.a_text).strip()
            # the text of the link looks like an address, but the link goes somewhere else: a classic phishing trick
            if re.match(r"^(https?://)?[\w-]+(\.[\w-]+)+(/\S*)?$", shown, re.I) and _host(shown) and _host(self.a_href) \
                    and not self.a_href.lower().startswith("mailto:") \
                    and _host(shown) != _host(self.a_href) and not _host(self.a_href).endswith("." + _host(shown)):
                self.deceptive[self.a_href] = shown
            self.a_href = None
        self.out.append("</%s>" % ("span" if tag == "font" else tag))

    def handle_data(self, data):
        if not self.skip:
            if self.a_href is not None:
                self.a_text.append(data)
            self.out.append(htmlmod.escape(data))


def clean_html(src: str, remote: bool = False, cids: dict | None = None, colours: bool = False) -> dict:
    p = _Clean(remote, cids or {}, colours)
    try:
        p.feed(src)
        p.close()
    except Exception:  # noqa: BLE001
        pass
    return {"html": "".join(p.out), "blocked": p.blocked, "links": p.links, "deceptive": p.deceptive}


def text_to_html(t: str) -> str:
    esc = htmlmod.escape(t)
    esc = re.sub(r"(https?://[^\s<>&\"]+)", r'<a href="\1">\1</a>', esc)
    lines = []
    for ln in esc.split("\n"):
        q = len(re.match(r"^(&gt;\s?)*", ln).group(0).replace(" ", "")) // 4
        lines.append(('<span style="color:@@QUOTE@@">' + ln + "</span>") if q else ln)
    return "<div style=\"white-space:pre-wrap\">" + "<br>".join(lines) + "</div>"


def _safe_name(name: str, default: str = "attachment") -> str:
    """A file name that can only ever be a plain name in the chosen folder."""
    n = str(name or "").replace("\\", "/").split("/")[-1]
    n = re.sub(r"[\x00-\x1f\x7f]", "", n).strip().lstrip(".").strip()
    n = re.sub(r"\s+", " ", n)
    if len(n) > 180:
        stem, ext = os.path.splitext(n)
        n = stem[: 180 - len(ext[:20])] + ext[:20]
    return n or default


def _unique(p: Path) -> Path:
    if not p.exists():
        return p
    stem, ext = os.path.splitext(p.name)
    for i in range(2, 1000):
        q = p.with_name("%s (%d)%s" % (stem, i, ext))
        if not q.exists():
            return q
    return p.with_name("%s-%s%s" % (stem, _nid(), ext))


def _risky(name: str, ctype: str) -> bool:
    ext = os.path.splitext(name.lower())[1]
    return ext in RISKY or ctype in ("application/x-executable", "application/x-sharedlib", "application/x-msdownload",
                                     "application/x-sh", "application/x-desktop", "text/html")


def _unsub_info(msg) -> dict:
    v = (msg.get("List-Unsubscribe") or "").strip()
    post = (msg.get("List-Unsubscribe-Post") or "").strip().lower()
    links = re.findall(r"<([^>]+)>", v)
    web = next((u for u in links if re.match(r"^https?://", u, re.I)), "")
    mto = next((u for u in links if u.lower().startswith("mailto:")), "")
    how = "oneclick" if web and "list-unsubscribe=one-click" in post else ("mailto" if mto else ("web" if web else ""))
    return {"how": how, "url": web, "mailto": mto}


def _parse_body(raw: bytes, aid: str, folder: str, uid: str, remote: bool) -> dict:
    msg = email.message_from_bytes(raw, policy=email.policy.default)
    text, html_s, atts, cids = "", "", [], {}
    cdir = _private_dir(_cdir(aid) / ("i-" + _fkey(folder) + "-" + str(int(uid))))
    n = 0
    for part in msg.walk():
        if part.is_multipart():
            continue
        ctype = part.get_content_type()
        disp = (part.get_content_disposition() or "")
        fname = part.get_filename()
        cid = (part.get("Content-ID") or "").strip().strip("<>")
        if disp == "attachment" or (fname and disp != "inline") or (fname and not ctype.startswith(("text/", "image/"))) \
                or ctype == "message/rfc822":
            payload = part.get_payload(decode=True) or b""
            nm = _safe_name(_dec(fname) or ("message.eml" if ctype == "message/rfc822" else "attachment"))
            atts.append({"n": n, "name": nm, "type": ctype, "size": len(payload), "risky": _risky(nm, ctype)})
            n += 1
            continue
        if cid and ctype.startswith("image/"):
            payload = part.get_payload(decode=True) or b""
            ext = mimetypes.guess_extension(ctype) or ".img"
            p = cdir / (hashlib.sha1(cid.encode()).hexdigest()[:12] + ext)
            if not p.exists():
                _atomic(p, payload)
            cids[cid] = str(p)
            n += 1
            continue
        if ctype == "text/plain" and not text:
            try:
                text = part.get_content()
            except Exception:  # noqa: BLE001
                text = (part.get_payload(decode=True) or b"").decode("utf-8", errors="replace")
        elif ctype == "text/html" and not html_s:
            try:
                html_s = part.get_content()
            except Exception:  # noqa: BLE001
                html_s = (part.get_payload(decode=True) or b"").decode("utf-8", errors="replace")
        elif fname:
            payload = part.get_payload(decode=True) or b""
            nm = _safe_name(_dec(fname))
            atts.append({"n": n, "name": nm, "type": ctype, "size": len(payload), "risky": _risky(nm, ctype)})
            n += 1
    deceptive = {}
    if html_s:
        c = clean_html(html_s, remote, cids)
        c2 = clean_html(html_s, remote, cids, colours=True)
        rich, blocked, original, deceptive = c["html"], c["blocked"], c2["html"], c["deceptive"]
        if not text:
            text = re.sub(r"\n{3,}", "\n\n", _html_to_text(html_s)).strip()
    else:
        rich, blocked, original = text_to_html(text), 0, ""
    frm = _addr_list(msg.get("From", ""))
    date = msg.get("Date", "")
    try:
        ts = email.utils.parsedate_to_datetime(date).timestamp() if date else 0
    except Exception:  # noqa: BLE001
        ts = 0
    us = _unsub_info(msg)
    return {"ok": True, "uid": int(uid), "subject": _dec(msg.get("Subject", "")), "from": frm[0] if frm else {"name": "", "email": ""},
            "to": _addr_list(msg.get("To", "")), "cc": _addr_list(msg.get("Cc", "")), "replyTo": _addr_list(msg.get("Reply-To", "")),
            "date": ts, "mid": (msg.get("Message-ID") or "").strip(), "references": (msg.get("References") or "").strip(),
            "text": text, "html": rich, "original": original, "hasHtml": bool(html_s), "blocked": blocked, "attachments": atts,
            "unsubscribe": (msg.get("List-Unsubscribe") or "").strip()[:400], "unsub": us, "deceptive": deceptive,
            "listName": _dec(msg.get("List-Id", "")).split("<")[0].strip().strip('"'),
            "words": len((text or "").split()), "inline": len(cids)}


# ── commands: accounts ──────────────────────────────────────────────────────────────────────────
def _read_pw() -> str:
    return sys.stdin.read().rstrip("\n") if not sys.stdin.isatty() else ""


def _norm_account(a: dict) -> dict:
    a = dict(a)
    a["email"] = str(a.get("email", "")).strip()
    a["user"] = str(a.get("user") or a["email"]).strip()
    a["name"] = str(a.get("name") or "").strip()
    for k, d in (("imapPort", 993), ("smtpPort", 465)):
        try:
            a[k] = int(a.get(k) or d)
        except (TypeError, ValueError):
            a[k] = d
    for k in ("imapSec", "smtpSec"):
        if a.get(k) not in ("ssl", "starttls", "none"):
            a[k] = "ssl"
    a["imapHost"] = str(a.get("imapHost", "")).strip()
    a["smtpHost"] = str(a.get("smtpHost", "")).strip()
    if a.get("auth") not in ("basic", "oauth"):
        a["auth"] = "basic"
    ids = []
    for i in a.get("identities") or []:
        if isinstance(i, dict) and re.match(r"^[^@\s]+@[^@\s]+$", str(i.get("email", "")).strip()):
            ids.append({"name": str(i.get("name") or "").strip(), "email": str(i["email"]).strip(),
                        "signature": str(i.get("signature") or ""), "replyTo": str(i.get("replyTo") or "").strip()})
    a["identities"] = ids
    return a


def _save_dir() -> str:
    """Where attachments are saved by default: the XDG download folder, else Downloads, else home."""
    for d in (os.environ.get("XDG_DOWNLOAD_DIR", ""), str(Path.home() / "Downloads")):
        if d and os.path.isdir(d):
            return d
    return str(Path.home())


def _pending_secret(pid: str) -> str:
    p = STATE / "pending" / (re.sub(r"[^\w]", "", pid) + ".json")
    v = _jload(p, {})
    return json.dumps(v) if v else ""


def cmd_test(blob: str, pw: str) -> dict:
    a = _norm_account(json.loads(blob))
    if not re.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$", a["email"]):
        return {"ok": False, "step": "email", "kind": "input", "error": "That doesn't look like an email address."}
    if not a["imapHost"] or not a["smtpHost"]:
        return {"ok": False, "step": "servers", "kind": "input", "error": "Type the incoming (IMAP) and outgoing (SMTP) servers."}
    if a["auth"] == "oauth":
        pw = _pending_secret(str(json.loads(blob).get("pending") or "")) or pw
        if not pw:
            return {"ok": False, "step": "password", "kind": "input", "error": "Sign in with the button first."}
    elif not pw:
        return {"ok": False, "step": "password", "kind": "input", "error": "Type the password (or app password)."}
    try:
        m = _imap(a, pw)
        fl = _folders(m)
        _bye(m)
    except Exception as e:  # noqa: BLE001
        k, w = _err(e, "incoming mail")
        return {"ok": False, "step": "password" if k == "auth" else "imap", "kind": k, "error": w}
    try:
        s = _smtp(a, pw)
        s.quit()
    except Exception as e:  # noqa: BLE001
        k, w = _err(e, "outgoing mail")
        return {"ok": False, "step": "password" if k == "auth" else "smtp", "kind": k, "error": w}
    return {"ok": True, "folders": len(fl), "secret": pw if a["auth"] == "oauth" else None}


def _ready_to_keep() -> None:
    """Asked before the sign-in: could an account and its password be saved?"""
    _readable(_accounts_file())
    if not _secret_tool():
        _readable(_secrets_file())


def cmd_addaccount(blob: str, pw: str) -> dict:
    _ready_to_keep()
    t = cmd_test(blob, pw)
    secret = t.pop("secret", None) or pw
    if not t["ok"]:
        return t
    v = json.loads(blob)
    a = _norm_account(v)
    a["id"] = re.sub(r"[^\w]", "-", a["email"].lower())[:40] + "-" + _nid()[:6]
    a.setdefault("signature", "")
    a["provider"] = str(a.get("provider") or "other")
    a.setdefault("label", "")
    a.pop("pending", None)
    kept, done = _to_keyring(a["id"], secret), False
    try:
        with _safe.locked(_accounts_file()):
            accts = _change_accounts(first=True)
            if any(x["email"].lower() == a["email"].lower() for x in accts):
                return {"ok": False, "step": "email", "error": "%s is already set up." % a["email"]}
            used = {x.get("colour") for x in accts}
            a["colour"] = next((i for i in range(8) if i not in used), len(accts) % 8) if a.get("colour") is None else a["colour"]
            a["secretIn"] = "keyring" if kept else _keep_secret(a["id"], secret, False)
            try:
                _save(_accounts_file(), accts + [a])
                done = True
            except StoreError as e:
                try:
                    if not kept:
                        _drop_file_secret(a["id"])
                except StoreError:
                    e.store["state"] = "stray"
                raise
    finally:
        if kept and not done:
            _clear_keyring(a["id"])
    if v.get("pending"):
        try:
            (STATE / "pending" / (re.sub(r"[^\w]", "", v["pending"]) + ".json")).unlink()
        except OSError:
            pass
    return {"ok": True, "account": _public(a), "secretIn": a["secretIn"]}


EDITABLE = ("name", "label", "signature", "colour", "imapHost", "imapPort", "imapSec", "smtpHost", "smtpPort", "smtpSec", "user",
            "identities", "notify", "oauth", "sigAbove")


def _edited(a: dict, v: dict) -> dict:
    return _norm_account(dict(a, **{k: v[k] for k in EDITABLE if k in v}))


def cmd_editaccount(aid: str, blob: str, pw: str) -> dict:
    v = json.loads(blob or "{}")
    secret, kept = "", False
    a = _account(aid)
    if pw or v.get("pending"):
        _ready_to_keep()
        t = cmd_test(json.dumps(dict(_edited(a, v), pending=v.get("pending", ""))), pw)
        secret = t.pop("secret", None) or pw
        if not t["ok"]:
            return t
        kept = _to_keyring(aid, secret)
    with _safe.locked(_accounts_file()):
        accts = _change_accounts()
        i = next((i for i, x in enumerate(accts) if x["id"] == aid), -1)
        if i >= 0:                               # as it is now: another window may have changed something else of it
            a = accts[i] = _edited(accts[i], v)
            if secret:
                a["secretIn"] = _keep_secret(aid, secret, kept)
            try:
                _save(_accounts_file(), accts)
            except StoreError as e:
                if secret:
                    e.store["state"] = "partly"  # the new password is saved: the server took it
                raise
    if i < 0:                                    # removed meanwhile
        if kept:
            _clear_keyring(aid)
        return {"ok": False, "error": "That mail account is no longer set up."}
    return {"ok": True, "account": _public(a)}


def cmd_reorder(blob: str) -> dict:
    order = [str(x) for x in json.loads(blob or "[]")]
    pos = {aid: i for i, aid in enumerate(order)}
    with _safe.locked(_accounts_file()):
        accts = _change_accounts()
        accts.sort(key=lambda a: pos.get(a["id"], 999))
        _save(_accounts_file(), accts)
    return {"ok": True, "accounts": [_public(a) for a in accts]}


def _as_before(aid: str, was: dict, had) -> bool:
    """A removal was refused half way: the password goes back into secrets.json. Is everything as it was?"""
    try:
        now = _look(_secrets_file())[0]
        if had and aid in had and aid not in (now or {}):
            _save(_secrets_file(), dict(now or {}, **{aid: had[aid]}), keep_bak=False)
        return _look(_secrets_file())[0] == had and _copies() == was
    except StoreError:
        return False


def cmd_removeaccount(aid: str) -> dict:
    with _safe.locked(_accounts_file()):
        _account(aid)
        _readable(_secrets_file())
        was, had = _copies(), _look(_secrets_file())[0]                      # refused here, nothing at all has changed
        keep = [a for a in _change_accounts() if a["id"] != aid]
        try:
            _drop_file_secret(aid, gone=True)    # first: ended here, the account is still in the list and can be removed again
            _save(_accounts_file(), keep)
        except StoreError as e:
            if not _as_before(aid, was, had) and e.store["state"] == "unsaved":
                e.store["state"] = "partly"
            raise
    _clear_keyring(aid)
    _forget_tokens(aid)
    d = CACHE / re.sub(r"[^\w.-]", "_", aid)
    if d.is_dir() and CACHE in d.parents:
        shutil.rmtree(d)                     # the app's own cached copies; the mail stays on the server
    return {"ok": True}


# ── autodetect: presets, then DNS (MX / SRV) and autoconfig, for the typed domain only ──────────
def _nameserver() -> tuple[str, int]:
    env = os.environ.get("NYXUS_MAIL_DNS", "")
    if env:
        h, _, p = env.rpartition(":")
        return h or env, int(p or 53)
    try:
        for ln in Path("/etc/resolv.conf").read_text().splitlines():
            f = ln.split()
            if len(f) >= 2 and f[0] == "nameserver":
                return f[1], 53
    except OSError:
        pass
    return "127.0.0.53", 53


def _dns_name(b: bytes, i: int) -> tuple[str, int]:
    labels, jumped, end = [], False, i
    for _ in range(64):
        n = b[i]
        if n == 0:
            i += 1
            break
        if n & 0xC0 == 0xC0:
            if not jumped:
                end = i + 2
            i = ((n & 0x3F) << 8) | b[i + 1]
            jumped = True
            continue
        labels.append(b[i + 1:i + 1 + n].decode(errors="replace"))
        i += 1 + n
    return ".".join(labels), (end if jumped else i)


def dns_query_packet(name: str, qtype: int, qid: int) -> bytes:
    q = b"".join(bytes([len(x)]) + x.encode() for x in name.strip(".").split(".")) + b"\0"
    return struct.pack(">HHHHHH", qid, 0x0100, 1, 0, 0, 0) + q + struct.pack(">HH", qtype, 1)


def dns_parse(b: bytes, qtype: int) -> list:
    qd, an = struct.unpack(">HH", b[4:8])
    i = 12
    for _ in range(qd):
        _, i = _dns_name(b, i)
        i += 4
    res = []
    for _ in range(an):
        _, i = _dns_name(b, i)
        t, _c, _ttl, ln = struct.unpack(">HHIH", b[i:i + 10])
        i += 10
        rd = i
        if t == qtype == 15:
            pref = struct.unpack(">H", b[rd:rd + 2])[0]
            res.append((pref, _dns_name(b, rd + 2)[0].lower()))
        elif t == qtype == 33:
            prio, w, port = struct.unpack(">HHH", b[rd:rd + 6])
            res.append((prio, w, port, _dns_name(b, rd + 6)[0].lower()))
        i = rd + ln
    return sorted(res)


def _dns(name: str, qtype: int) -> list:
    host, port = _nameserver()
    qid = random.randrange(65536)
    s = socket.socket(socket.AF_INET6 if ":" in host else socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(3)
    try:
        s.sendto(dns_query_packet(name, qtype, qid), (host, port))
        b, _ = s.recvfrom(4096)
    finally:
        s.close()
    if struct.unpack(">H", b[:2])[0] != qid:
        return []
    return dns_parse(b, qtype)


def parse_autoconfig(xml: str, addr: str) -> dict | None:
    import xml.etree.ElementTree as ET
    try:
        root = ET.fromstring(xml)
    except ET.ParseError:
        return None
    local = addr.split("@")[0]

    def srv(kind):
        for s in root.iter(kind):
            if s.get("type") not in ("imap", "smtp"):
                continue
            host = (s.findtext("hostname") or "").strip()
            port = int((s.findtext("port") or "0").strip() or 0)
            sock = (s.findtext("socketType") or "").strip().upper()
            user = (s.findtext("username") or "%EMAILADDRESS%").strip()
            auth = [x.text or "" for x in s.findall("authentication")]
            if host and port:
                return {"host": host, "port": port, "sec": {"SSL": "ssl", "STARTTLS": "starttls"}.get(sock, "none"),
                        "user": user.replace("%EMAILADDRESS%", addr).replace("%EMAILLOCALPART%", local),
                        "oauth": any("OAuth2" in x for x in auth) and not any(x.startswith("password") for x in auth)}
        return None
    i, o = srv("incomingServer"), srv("outgoingServer")
    if not i or not o:
        return None
    name = (root.findtext(".//displayName") or "").strip()
    return {"imap": [i["host"], i["port"], i["sec"]], "smtp": [o["host"], o["port"], o["sec"]], "user": i["user"], "name": name,
            "oauth": i["oauth"]}


def _http_get(url: str, timeout: int = 5) -> str:
    u = urllib.parse.urlparse(url)
    if u.scheme != "https" and not (u.scheme == "http" and u.hostname in LOCAL_HOSTS):
        return ""
    req = urllib.request.Request(url, headers={"User-Agent": "Nyxus-Mail", "Accept": "application/xml"})
    with urllib.request.urlopen(req, timeout=timeout) as r:  # noqa: S310
        return r.read(200000).decode("utf-8", errors="replace")


def _preset(pid: str) -> dict | None:
    return next((p for p in PRESETS if p["id"] == pid), None)


def cmd_detect(addr: str) -> dict:
    addr = addr.strip()
    if not re.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$", addr):
        return {"ok": False, "error": "That doesn't look like an email address."}
    dom = addr.split("@")[1].lower().strip(".")
    for p in PRESETS:
        if dom in p["domains"]:
            return {"ok": True, "provider": p["id"], "source": "preset", "asked": [], "domain": dom}
    asked, found = [], None
    guess = {"ok": True, "provider": "other", "source": "guess", "asked": asked, "domain": dom,
             "settings": {"imap": ["imap." + dom, 993, "ssl"], "smtp": ["smtp." + dom, 587, "starttls"], "user": addr, "name": ""}}
    # 1. who handles this domain's mail (MX): Google Workspace, Microsoft 365, iCloud custom domains ...
    try:
        asked.append("dns-mx")
        mx = _dns(dom, 15)
        for _pref, host in mx:
            for suffix, pid in MX_PROVIDERS:
                if host == suffix or host.endswith("." + suffix):
                    return {"ok": True, "provider": pid, "source": "mx", "mx": host, "asked": asked, "domain": dom}
    except (OSError, struct.error, IndexError, ValueError):
        # no answer from DNS at all: everything after this needs it too, so don't sit through their timeouts
        return dict(guess, offline=True)
    # 2. Mozilla's public provider list, then the provider's own autoconfig files
    urls = [os.environ.get("NYXUS_MAIL_ISPDB", "https://autoconfig.thunderbird.net/v1.1/{domain}").replace("{domain}", dom)]
    if not os.environ.get("NYXUS_MAIL_ISPDB"):
        urls += ["https://autoconfig.%s/mail/config-v1.1.xml" % dom, "https://%s/.well-known/autoconfig/mail/config-v1.1.xml" % dom]
    for u in urls:
        try:
            asked.append("ispdb" if "thunderbird.net" in u or u == urls[0] else "autoconfig")
            found = parse_autoconfig(_http_get(u), addr)
        except (OSError, ValueError):
            found = None
        if found:
            return {"ok": True, "provider": "other", "source": asked[-1], "settings": found, "asked": asked, "domain": dom}
    # 3. RFC 6186 SRV records
    try:
        asked.append("dns-srv")
        im = _dns("_imaps._tcp." + dom, 33)
        sm = _dns("_submissions._tcp." + dom, 33) or _dns("_submission._tcp." + dom, 33)
        if im and im[0][3] not in ("", ".") and sm and sm[0][3] not in ("", "."):
            return {"ok": True, "provider": "other", "source": "srv", "asked": asked, "domain": dom,
                    "settings": {"imap": [im[0][3], im[0][2], "ssl"], "smtp": [sm[0][3], sm[0][2], "ssl" if sm[0][2] == 465 else "starttls"],
                                 "user": addr, "name": ""}}
    except (OSError, struct.error, IndexError, ValueError):
        pass
    # 4. the usual names
    return guess


# ── commands: folders ───────────────────────────────────────────────────────────────────────────
def cmd_folders(aid: str) -> dict:
    a = _account(aid)
    m = _imap(a)
    try:
        fl = _folders(m)
        for f in fl:
            f.update(_status(m, f["name"]))
    finally:
        _bye(m)
    _jsave(_cdir(aid) / "folders.json", fl)
    return {"ok": True, "folders": fl, "gmail": "X-GM-EXT-1" in _caps(m)}


def cmd_cachedfolders(aid: str) -> dict:
    return {"ok": True, "folders": _jload(_cdir(aid) / "folders.json", []), "cached": True}


def _folder_op(aid: str, fn) -> dict:
    a = _account(aid)
    m = _imap(a)
    try:
        typ, data = fn(m)
    finally:
        _bye(m)
    if typ != "OK":
        return {"ok": False, "error": "The server said no: %s" % ((data or [b""])[0] or b"").decode(errors="replace")[:120]}
    return cmd_folders(aid)


def cmd_mkfolder(aid: str, name: str) -> dict:
    name = name.strip()
    if not name or len(name) > 200 or any(c in name for c in "\r\n\0*%"):
        return {"ok": False, "error": "That name can't be a folder name."}
    return _folder_op(aid, lambda m: m.create(_q(name)))


def cmd_renfolder(aid: str, old: str, new: str) -> dict:
    new = new.strip()
    if not new or len(new) > 200 or any(c in new for c in "\r\n\0*%") or old.upper() == "INBOX":
        return {"ok": False, "error": "That folder can't be renamed to that."}
    return _folder_op(aid, lambda m: m.rename(_q(old), _q(new)))


def cmd_rmfolder(aid: str, name: str) -> dict:
    if name.upper() == "INBOX":
        return {"ok": False, "error": "The Inbox can't be deleted."}
    return _folder_op(aid, lambda m: m.delete(_q(name)))


# ── commands: sync (incremental) + rules ────────────────────────────────────────────────────────
def _prefs() -> dict:
    p = dict(DEFAULT_PREFS)
    p.update({k: v for k, v in _list("prefs").items() if k in DEFAULT_PREFS})
    return p


def _addr_match(addr: str, pats: list) -> bool:
    a = (addr or "").lower()
    for p in pats:
        p = str(p or "").lower().strip()
        if p and (a == p or (p.startswith("@") and a.endswith(p)) or ("@" not in p and a.endswith("@" + p))):
            return True
    return False


def rule_matches(rule: dict, r: dict) -> bool:
    conds = [c for c in rule.get("conds") or [] if str(c.get("value") or "").strip()]
    if not conds:
        return False
    res = []
    for c in conds:
        f, op, v = c.get("field", "from"), c.get("op", "contains"), str(c.get("value")).lower().strip()
        if f == "from":
            hay = [(r.get("from") or {}).get("email", ""), (r.get("from") or {}).get("name", "")]
        elif f == "to":
            hay = [x.get("email", "") for x in (r.get("to") or []) + (r.get("cc") or [])] + [x.get("name", "") for x in (r.get("to") or [])]
        elif f == "subject":
            hay = [r.get("subject", "")]
        else:
            hay = [r.get("subject", ""), (r.get("from") or {}).get("email", ""), (r.get("from") or {}).get("name", ""), r.get("snippet", "")]
        hay = [str(h or "").lower() for h in hay]
        if op == "is":
            hit = any(h == v for h in hay)
        elif op == "ends":
            hit = any(h.endswith(v) for h in hay)
        elif op == "starts":
            hit = any(h.startswith(v) for h in hay)
        elif op == "not":
            hit = not any(v in h for h in hay)
        else:
            hit = any(v in h for h in hay)
        res.append(hit)
    return all(res) if rule.get("match", "all") == "all" else any(res)


def plan_rules(aid: str, rows: list, use_of: dict) -> list:
    """What happens to newly arrived messages: [(row, actions)]. Blocked senders and muted threads first.
    StoreError when the rules, the blocked senders or the preferences can not be used: then nothing is sorted by half of them."""
    rules = [r for r in _list("rules") if isinstance(r, dict) and r.get("enabled", True) and (not r.get("accounts") or aid in r.get("accounts"))]
    blocked = [b.get("email", b) if isinstance(b, dict) else b for b in _list("blocked")]
    muted = _mark(_list("marks"), "muted", {})
    prefs = _prefs()
    plan = []
    for r in rows:
        acts = []
        if _addr_match((r.get("from") or {}).get("email", ""), blocked):
            acts.append({"do": prefs.get("blockAction", "junk")})
            acts.append({"do": "read"})
        elif r.get("thread") in muted:
            acts.append({"do": "read"})
            if prefs.get("muteArchive"):
                acts.append({"do": "archive"})
        else:
            for ru in rules:
                if rule_matches(ru, r):
                    acts += [dict(x, rule=ru.get("name", "")) for x in ru.get("actions") or []]
                    if ru.get("stop", True):
                        break
        if acts:
            plan.append((r, acts))
    return plan


def _apply_plan(m, aid: str, folder: str, plan: list, use_of: dict) -> list:
    """Carry the actions out on the server (the folder is selected read-write). Returns what was done."""
    done = []
    for r, acts in plan:
        u = str(r["uid"])
        did, moved = [], False
        for a in acts:
            d = a.get("do")
            try:
                if d in ("read", "unread", "star", "unstar"):
                    flag = "\\Seen" if d in ("read", "unread") else "\\Flagged"
                    m.uid("STORE", u, ("+" if d in ("read", "star") else "-") + "FLAGS.SILENT", "(%s)" % flag)
                    r["seen" if flag == "\\Seen" else "flagged"] = d in ("read", "star")
                    did.append(d)
                elif d in ("move", "junk", "trash", "archive") and not moved:
                    dest = a.get("folder") if d == "move" else (use_of.get("archive") or use_of.get("all") if d == "archive" else use_of.get(d))
                    if dest and dest != folder and _move(m, u, dest)[0] == "OK":
                        moved = True
                        did.append("%s:%s" % (d, dest))
                elif d == "flag":
                    did.append("flag:%s" % a.get("colour", 0))
            except Exception:  # noqa: BLE001
                continue
        done.append({"uid": r["uid"], "mid": r.get("mid", ""), "subject": r.get("subject", ""), "did": did, "moved": moved,
                     "flag": next((a.get("colour", 0) for a in acts if a.get("do") == "flag"), None),
                     "rule": next((a.get("rule") for a in acts if a.get("rule")), "")})
    flags = [x for x in done if x["flag"] is not None and x["mid"]]
    if flags:
        try:
            with _marks_change() as mk:
                for x in flags:
                    mk["flags"][x["mid"]] = int(x["flag"])
        except StoreError as e:                  # the message is sorted; only its colour can not be kept now
            _tell(e.store)
    return done


def cmd_sync(aid: str, folder: str, n: int | None = None) -> dict:
    a = _account(aid)
    known = True
    try:
        keep = int(n if n is not None else _prefs().get("keep", 2000) or 0)
    except StoreError as e:                      # how many to keep is not known now: what is here stays
        _tell(e.store)
        keep, known = int(DEFAULT_PREFS["keep"]), False
    fl = _jload(_cdir(aid) / "folders.json", [])
    use_of = {f["use"]: f["name"] for f in fl if f.get("use")}
    this_use = next((f.get("use") for f in fl if f["name"] == folder), "inbox" if folder.upper() == "INBOX" else "")
    meta = _jload(_meta_path(aid, folder), {})
    cached = {r["uid"]: r for r in _jload(_hdrs_path(aid, folder), [])}
    m = _imap(a)
    arrived, ruled, waiting = [], [], set()
    try:
        gmail = "X-GM-EXT-1" in _caps(m)
        typ, _ = m.select(_q(folder), readonly=True)
        if typ != "OK":
            return {"ok": False, "error": "The folder “%s” couldn't be opened." % folder}
        uv = _uidvalidity(m)
        if meta.get("uidvalidity") != uv:
            cached = {}                                   # the server renumbered the folder: start again
        typ, data = m.uid("SEARCH", None, "ALL")
        if typ != "OK":                                   # a server hiccup is not an empty folder: keep the offline list (D8)
            return {"ok": False, "error": "The server didn't list “%s” just now. The copy on this computer is kept; Mail tries again." % folder}
        uids = sorted(int(x) for x in (data[0] or b"").split())
        want = uids[-keep:] if keep > 0 else uids
        if not known:
            want = sorted({*want, *(u for u in uids if u in cached)})
        wset = set(want)
        new = [u for u in want if u not in cached]
        # flags of what is already cached (cheap: one line per message)
        old = [u for u in want if u in cached]
        if old:
            lo = min(old)
            typ, data = m.uid("FETCH", "%d:*" % lo, "(UID FLAGS%s)" % (" X-GM-LABELS" if gmail else ""))
            for x in _split_fetch(data):
                um = re.search(r"UID (\d+)", x["meta"])
                if um and int(um.group(1)) in cached:
                    r = cached[int(um.group(1))]
                    f = _flags_of(x["meta"])
                    r["seen"], r["flagged"], r["answered"] = "\\Seen" in f, "\\Flagged" in f, "\\Answered" in f
                    if gmail:
                        r["labels"] = _gm_labels(x["meta"])
        rows_new = []
        for i in range(0, len(new), 400):
            chunk = new[-(i + 400):len(new) - i] if i else new[-400:]
            typ, data = m.uid("FETCH", ",".join(str(u) for u in chunk), _fetch_items(gmail))
            rows_new += _rows(data, gmail)
        maxuid = int(meta.get("maxuid") or 0)
        if meta.get("uidvalidity") == uv and maxuid:
            arrived = [r for r in rows_new if r["uid"] > maxuid]
            waiting = set(meta.get("unsorted") or [])
        late = [r for r in [*cached.values(), *rows_new] if r["uid"] in waiting and r["uid"] in wset and r["uid"] <= maxuid]
        if (arrived or late) and this_use == "inbox":
            try:
                plan, waiting = plan_rules(aid, arrived + late, use_of), set()
            except StoreError as e:              # shown, but not sorted as if there were no rules: that is done once they can be used
                plan, waiting = [], {r["uid"] for r in arrived + late}
                _tell(e.store)
            if plan:
                m.select(_q(folder))
                ruled = _apply_plan(m, aid, folder, plan, use_of)
                gone = {x["uid"] for x in ruled if x["moved"]}
                rows_new = [r for r in rows_new if r["uid"] not in gone]
                wset -= gone
    finally:
        _bye(m)
    rows = [cached[u] for u in cached if u in wset] + rows_new
    rows.sort(key=lambda r: (r["date"], r["uid"]), reverse=True)
    _jsave(_hdrs_path(aid, folder), rows, indent=None)
    _jsave(_meta_path(aid, folder), {"uidvalidity": uv, "maxuid": max(uids) if uids else 0, "at": time.time(), "total": len(uids),
                                     **({"unsorted": sorted(waiting & wset)} if waiting & wset else {})})
    moved_uids = {x["uid"] for x in ruled if x["moved"]}
    return {"ok": True, "messages": rows, "folder": folder, "at": time.time(), "total": len(uids),
            "arrived": [_brief(r) for r in arrived if r["uid"] not in moved_uids and not r.get("seen")], "ruled": ruled, "new": len(rows_new)}


def _brief(r: dict) -> dict:
    return {"uid": r["uid"], "subject": r.get("subject", ""), "from": r.get("from"), "mid": r.get("mid", ""),
            "thread": r.get("thread", ""), "seen": r.get("seen", False), "snippet": r.get("snippet", "")[:120]}


def cmd_list(aid: str, folder: str) -> dict:
    """The copy on this computer. lost: there is one and it can not be read, which is not an empty folder (T-0269)."""
    p, meta = _hdrs_path(aid, folder), _jload(_meta_path(aid, folder), {})
    try:
        rows = json.loads(p.read_text(encoding="utf-8"))
    except FileNotFoundError:
        rows = []
    except (OSError, ValueError):
        rows = None
    lost = not isinstance(rows, list)
    return {"ok": True, "messages": [] if lost else rows, "folder": folder, "cached": True, "at": 0 if lost else _when(meta.get("at")), "lost": lost}


def cmd_runrules(aid: str, folder: str) -> dict:
    """Run the rules on what is in a folder now (Rules sheet → Run now)."""
    a = _account(aid)
    fl = _jload(_cdir(aid) / "folders.json", [])
    use_of = {f["use"]: f["name"] for f in fl if f.get("use")}
    rows = _jload(_hdrs_path(aid, folder), [])
    plan = plan_rules(aid, rows, use_of)
    if not plan:
        return {"ok": True, "ruled": []}
    m = _imap(a)
    try:
        m.select(_q(folder))
        ruled = _apply_plan(m, aid, folder, plan, use_of)
    finally:
        _bye(m)
    gone = {x["uid"] for x in ruled if x["moved"]}
    byuid = {x["uid"]: x for x in ruled}
    keep = []
    for r in rows:
        if r["uid"] in gone:
            continue
        keep.append(r)
    _jsave(_hdrs_path(aid, folder), keep, indent=None)
    return {"ok": True, "ruled": list(byuid.values())}


# ── commands: bodies, flags, moves ──────────────────────────────────────────────────────────────
def _fetch_raw(a: dict, folder: str, uid: str) -> bytes:
    if a.get("id") == "@file":
        p = Path(folder)
        if not p.is_file() or p.stat().st_size > 60 * 1048576:
            raise LookupError("That file isn't a mail message Mail can open.")
        return p.read_bytes()
    bp = _body_path(a["id"], folder, uid)
    if bp.exists():
        return bp.read_bytes()
    m = _imap(a)
    try:
        m.select(_q(folder), readonly=True)
        typ, data = m.uid("FETCH", str(int(uid)), "(BODY.PEEK[])")
        raw = b""
        for part in data or []:
            if isinstance(part, tuple) and len(part) > 1:
                raw = part[1]
                break
    finally:
        _bye(m)
    if not raw:
        raise LookupError("That message is no longer on the server.")
    _atomic(bp, raw)
    return raw


def _acct_or_file(aid: str) -> dict:
    return {"id": "@file"} if aid == "@file" else _account(aid)


def cmd_body(aid: str, folder: str, uid: str, remote: str = "0") -> dict:
    a = _acct_or_file(aid)
    raw = _fetch_raw(a, folder, uid)
    r = _parse_body(raw, aid, folder if aid != "@file" else "file:" + folder, uid, remote == "1")
    if aid != "@file":
        rows = _jload(_hdrs_path(aid, folder), [])
        snip = re.sub(r"\s+", " ", " ".join(x for x in (r["text"] or "").splitlines() if not x.strip().startswith(">")))[:220].strip()
        for row in rows:
            if row["uid"] != int(uid):
                continue
            if not r["date"]:
                r["date"] = row.get("date") or 0      # no (or a broken) Date header: the server's receive date, as the list shows (D7)
            if not row.get("snippet") and snip:
                row["snippet"] = snip
                _jsave(_hdrs_path(aid, folder), rows, indent=None)
            break
    r["folder"] = folder
    r["size"] = len(raw)
    return r


def cmd_openeml(path: str) -> dict:
    p = Path(path).expanduser()
    if not p.is_file():
        return {"ok": False, "error": "That file is no longer there."}
    r = cmd_body("@file", str(p.resolve()), "0", "0")
    r["acct"] = "@file"
    r["path"] = str(p.resolve())
    return r


def cmd_prefetch(aid: str, folder: str, n: str) -> dict:
    """Bodies of the newest n messages, for reading offline (skips big ones and ones already here)."""
    a = _account(aid)
    rows = _jload(_hdrs_path(aid, folder), [])[: max(0, int(n))]
    need = [r["uid"] for r in rows if not _body_path(aid, folder, str(r["uid"])).exists() and int(r.get("size") or 0) < 3 * 1048576]
    if not need:
        return {"ok": True, "fetched": 0}
    m = _imap(a)
    got = 0
    try:
        m.select(_q(folder), readonly=True)
        for i in range(0, len(need), 25):
            typ, data = m.uid("FETCH", ",".join(str(u) for u in need[i:i + 25]), "(UID BODY.PEEK[])")
            for part in data or []:
                if isinstance(part, tuple) and len(part) > 1:
                    um = re.search(rb"UID (\d+)", part[0])
                    if um and part[1]:
                        _atomic(_body_path(aid, folder, um.group(1).decode()), part[1])
                        got += 1
    finally:
        _bye(m)
    return {"ok": True, "fetched": got}


FLAG = {"seen": "\\Seen", "flagged": "\\Flagged", "answered": "\\Answered"}


def _uidset(uids: str) -> str:
    return ",".join(str(int(u)) for u in str(uids).split(",") if u.strip())


def _update_cache(aid: str, folder: str, uids: list, fn) -> None:
    rows = _jload(_hdrs_path(aid, folder), [])
    s = set(uids)
    rows = [r for r in (fn(r) if r["uid"] in s else r for r in rows) if r is not None]
    _jsave(_hdrs_path(aid, folder), rows, indent=None)


def cmd_flag(aid: str, folder: str, uids: str, sign: str, which: str) -> dict:
    a = _account(aid)
    us = _uidset(uids)
    if which not in FLAG or not us:
        return {"ok": False, "error": "Nothing to change."}
    m = _imap(a)
    try:
        m.select(_q(folder))
        typ, _ = m.uid("STORE", us, ("+" if sign == "+" else "-") + "FLAGS.SILENT", "(%s)" % FLAG[which])
    finally:
        _bye(m)
    if typ != "OK":
        return {"ok": False, "error": "The server didn't change that."}

    def upd(r):
        r[which] = sign == "+"
        return r
    _update_cache(aid, folder, [int(u) for u in us.split(",")], upd)
    return {"ok": True}


def cmd_flagall(aid: str, folder: str, sign: str, which: str) -> dict:
    a = _account(aid)
    m = _imap(a)
    try:
        m.select(_q(folder))
        typ, _ = m.uid("STORE", "1:*", ("+" if sign == "+" else "-") + "FLAGS.SILENT", "(%s)" % FLAG.get(which, "\\Seen"))
    finally:
        _bye(m)
    rows = _jload(_hdrs_path(aid, folder), [])
    for r in rows:
        r[which] = sign == "+"
    _jsave(_hdrs_path(aid, folder), rows, indent=None)
    return {"ok": typ == "OK"}


def _expand(spec: str) -> list:
    out = []
    for part in str(spec or "").split(","):
        a, _, b = part.partition(":")
        if not a.strip().isdigit():
            continue
        lo = int(a)
        hi = int(b) if b.strip().isdigit() else lo
        out.extend(range(lo, hi + 1) if lo <= hi else range(lo, hi - 1, -1))
    return out


def _copyuid(m: imaplib.IMAP4) -> dict:
    """old UID -> new UID in the destination, from the server's COPYUID answer (UIDPLUS), else {}"""
    got = {}
    for d in m.untagged_responses.pop("COPYUID", []) or []:
        p = (d.decode(errors="replace") if isinstance(d, bytes) else str(d or "")).split()
        if len(p) >= 3:
            src, dst = _expand(p[1]), _expand(p[2])
            if len(src) == len(dst):
                got.update(zip(src, dst))
    return got


def _fps(m: imaplib.IMAP4, us: str) -> dict:
    """UID -> fingerprint {mid, size, idate} for the selected folder. A moved message keeps all three (RFC 3501:
    COPY/MOVE preserve the internal date), so Undo can tell the exact message it moved from another copy that
    happens to carry the same Message-ID (a message sent to yourself, a list cross-post)."""
    out = {}
    try:
        typ, data = m.uid("FETCH", us, "(UID RFC822.SIZE INTERNALDATE BODY.PEEK[HEADER.FIELDS (MESSAGE-ID)])")
    except imaplib.IMAP4.error:
        return out
    if typ != "OK":
        return out
    data = list(data or [])
    for i, item in enumerate(data):
        if not isinstance(item, tuple):
            continue
        meta = item[0] or b""
        if i + 1 < len(data) and isinstance(data[i + 1], bytes):
            meta += b" " + data[i + 1]          # some servers send UID / SIZE after the literal
        um = re.search(rb"UID (\d+)", meta)
        if not um:
            continue
        sm = re.search(rb"RFC822\.SIZE (\d+)", meta)
        dm = re.search(rb'INTERNALDATE "([^"]+)"', meta)
        mm = re.search(rb"Message-ID:\s*(<[^>\r\n]+>)", item[1] or b"", re.I)
        out[int(um.group(1))] = {"mid": mm.group(1).decode(errors="replace") if mm else "",
                                 "size": int(sm.group(1)) if sm else -1,
                                 "idate": dm.group(1).decode(errors="replace") if dm else ""}
    return out


def _mids(m: imaplib.IMAP4, us: str) -> dict:
    """UID -> Message-ID for the selected folder"""
    return {u: f["mid"] for u, f in _fps(m, us).items() if f["mid"]}


def _dest_marks(m: imaplib.IMAP4, dest: str) -> tuple:
    """(UIDNEXT, UIDVALIDITY) of a folder that is not selected, before something is moved into it: every message
    the move adds gets a UID >= that UIDNEXT, so Undo never looks at what was already there. (0, 0) = unknown."""
    try:
        typ, data = m.status(_q(dest), "(UIDNEXT UIDVALIDITY)")
        s = (data[0] or b"").decode(errors="replace") if typ == "OK" else ""
    except imaplib.IMAP4.error:
        return 0, 0
    g = lambda k: int(re.search(k + r" (\d+)", s).group(1)) if re.search(k + r" (\d+)", s) else 0  # noqa: E731
    return g("UIDNEXT"), g("UIDVALIDITY")


def _uidvalidity(m: imaplib.IMAP4) -> int:
    """UIDVALIDITY of the folder just selected (0 = the server didn't say)"""
    for v in reversed(m.untagged_responses.get("UIDVALIDITY") or []):
        t = (v.decode(errors="replace") if isinstance(v, bytes) else str(v)).strip()
        if t.isdigit():
            return int(t)
    return 0


def _same(fp: dict, got: dict, strict: bool) -> bool:
    if strict:
        return (not fp.get("mid") or fp.get("mid") == got.get("mid", "")) and fp.get("size", -1) == got.get("size", -2) \
            and fp.get("idate", "") == got.get("idate", "") and bool(fp.get("mid") or fp.get("idate"))
    if fp.get("mid"):
        return fp["mid"] == got.get("mid", "")
    return bool(fp.get("idate")) and fp.get("size", -1) == got.get("size", -2) and fp.get("idate") == got.get("idate")


def _pick(fps: list, cands: dict) -> list:
    """match each moved message's fingerprint to exactly one candidate UID; a strict match (Message-ID + size +
    internal date) first, then Message-ID alone, but only where that leaves no doubt. Never two for one."""
    free = dict(cands)
    taken, left = [], []
    for fp in fps:
        hit = [u for u, g in sorted(free.items()) if _same(fp, g, True)]
        if hit:
            taken.append(hit[0]); free.pop(hit[0]); continue
        left.append(fp)
    for fp in left:
        # a record that holds size AND internal date only ever matches strictly: a MOVE keeps the internal date
        # (RFC 3501 6.4.7/6.4.8), so a compliant server always gives a strict match, and an older copy with the
        # same Message-ID that someone else put in its place is never taken for it (Gate 2 r1 D4c, case V7-N)
        if fp.get("idate") and isinstance(fp.get("size"), int) and fp.get("size", -1) >= 0:
            continue
        hit = [u for u, g in sorted(free.items()) if _same(fp, g, False)]
        if len(hit) == 1:
            taken.append(hit[0]); free.pop(hit[0])
    return taken


@contextlib.contextmanager
def _only_these(m: imaplib.IMAP4, us: str):
    """For a server without UIDPLUS, whose EXPUNGE takes out everything in the folder that is flagged deleted: what other
    mail programs flagged there (and still show) loses the flag for that moment and gets it back. Yields False when the
    server does not let us make sure of that: then nothing may be expunged."""
    if "UIDPLUS" in _caps(m):
        yield True
        return
    typ, data = m.uid("SEARCH", None, "DELETED")
    ours = {int(u) for u in us.split(",")}
    others = [x.decode() for x in ((data or [b""])[0] or b"").split() if x.isdigit() and int(x) not in ours] if typ == "OK" else []
    parts = [",".join(others[i:i + 500]) for i in range(0, len(others), 500)]
    spared, ok = [], typ == "OK"
    try:
        for p in parts if ok else []:
            spared.append(p)
            if m.uid("STORE", p, "-FLAGS.SILENT", "(\\Deleted)")[0] != "OK":
                ok = False
                break
        yield ok
    finally:
        for p in spared:
            m.uid("STORE", p, "+FLAGS.SILENT", "(\\Deleted)")


def _remove(m: imaplib.IMAP4, us: str) -> bool:
    """Take these messages, and no others, out of the selected folder for good (inside _only_these)."""
    if m.uid("STORE", us, "+FLAGS.SILENT", "(\\Deleted)")[0] != "OK":
        return False
    typ = m.uid("EXPUNGE", us)[0] if "UIDPLUS" in _caps(m) else m.expunge()[0]
    return typ == "OK"


def _move(m: imaplib.IMAP4, us: str, dest: str):
    """move UIDs to dest; returns (status, {old UID: new UID}) — the map is empty when the server doesn't say"""
    m.untagged_responses.pop("COPYUID", None)
    if "MOVE" in _caps(m):
        typ, data = m.uid("MOVE", us, _q(dest))
        return typ, _copyuid(m)
    with _only_these(m, us) as sure:
        if not sure:
            return "NO", {}
        typ, _ = m.uid("COPY", us, _q(dest))
        if typ != "OK":
            return typ, {}
        nu = _copyuid(m)
        _remove(m, us)
    return "OK", nu


def cmd_move(aid: str, folder: str, uids: str, dest: str) -> dict:
    a = _account(aid)
    us = _uidset(uids)
    if dest == folder:
        return {"ok": True, "moved": 0}
    m = _imap(a)
    try:
        typ, _ = m.select(_q(folder))
        fps = _fps(m, us)
        nxt, val = _dest_marks(m, dest)
        typ, nu = _move(m, us, dest)
    finally:
        _bye(m)
    if typ != "OK":
        return {"ok": False, "error": "The server couldn't move that message."}
    _update_cache(aid, folder, [int(u) for u in us.split(",")], lambda r: None)
    # what Undo needs to bring back exactly these messages (Q-039f D4): where they went, the new UIDs there when the
    # server says (COPYUID), the destination's UIDNEXT/UIDVALIDITY before the move, and each message's fingerprint
    old = [int(u) for u in us.split(",")]
    return {"ok": True, "moved": len(old), "from": folder, "to": dest,
            "back": [nu[u] for u in old if u in nu], "mids": [fps[u]["mid"] for u in old if u in fps and fps[u]["mid"]],
            "fp": [fps[u] for u in old if u in fps], "uidnext": nxt, "uidvalidity": val}


def _undo_args(blob: str):
    try:
        q = json.loads(blob or "{}")
    except ValueError:
        return None
    if not isinstance(q, dict):
        return None
    num = lambda v: int(v) if isinstance(v, int) or (isinstance(v, str) and v.isdigit()) else 0  # noqa: E731
    want = [num(u) for u in q.get("back") or [] if num(u) > 0]
    fps = []
    for f in q.get("fp") or []:
        if not isinstance(f, dict):
            continue
        mid = str(f.get("mid") or "")
        if mid and not re.fullmatch(r"<[^<>\s\"]{1,400}>", mid):
            mid = ""        # odd (but legal) Message-ID: never searched by id, still matched by size + internal date
        idate = str(f.get("idate") or "")
        if not re.fullmatch(r"[0-9A-Za-z :+-]{0,40}", idate):
            continue
        fps.append({"mid": mid, "size": num(f.get("size")) if f.get("size") not in (None, -1) else -1, "idate": idate})
    if not fps:     # an Undo record from before Q-039f: Message-IDs only
        fps = [{"mid": str(x), "size": -1, "idate": ""} for x in q.get("mids") or []
               if re.fullmatch(r"<[^<>\s\"]{1,400}>", str(x))]
    return want, fps, num(q.get("uidnext")), num(q.get("uidvalidity"))


def cmd_unmove(aid: str, folder: str, orig: str, blob: str) -> dict:
    """Undo a move: the messages that move put in `folder` go back to `orig`, and nothing else (Q-039f D4).
    They are found by the UIDs the server gave them (COPYUID), checked to still be there and still be the same
    message; without COPYUID only messages that arrived after the move (UID >= the UIDNEXT taken before it) are
    looked at, and each must match the moved message's fingerprint. A message that is not there any more is
    reported as missing, never pretended back (D4b)."""
    a = _account(aid)
    args = _undo_args(blob)
    if args is None:
        return {"ok": False, "moved": 0, "error": "That can't be undone."}
    back, fps, nxt, val = args
    total = len(back) or len(fps)
    if folder == orig or not (back or fps):
        return {"ok": False, "moved": 0, "error": "That can't be undone."}
    gone = {"ok": False, "moved": 0, "missing": total,
            "error": "Nothing came back: that message isn't in %s any more (it was moved or deleted there)." % folder}
    m = _imap(a)
    try:
        typ, _ = m.select(_q(folder))
        if typ != "OK":
            return gone
        now_val = _uidvalidity(m)
        if val and now_val and val != now_val:
            return {"ok": False, "moved": 0, "missing": total,
                    "error": "Undo can't be sure which message is yours: the server renumbered %s. Nothing was moved." % folder}
        want = []
        if back:
            have = _fps(m, ",".join(str(u) for u in sorted(set(back))))
            by_fp = fps if len(fps) == len(back) else []
            for i, u in enumerate(back):
                g = have.get(u)
                if g is None:
                    continue           # D4b: not there any more
                if by_fp and by_fp[i].get("mid") and g.get("mid") and by_fp[i]["mid"] != g["mid"]:
                    continue           # the UID now names another message
                want.append(u)
        elif nxt:
            cands = {u: g for u, g in _fps(m, "%d:*" % nxt).items() if u >= nxt}   # "N:*" also names the top message when N is past it
            want = _pick(fps, cands)
        else:
            # the server told neither COPYUID nor UIDNEXT: only an exact fingerprint match counts, and only one
            cands = {}
            for mid in sorted({f["mid"] for f in fps if f["mid"]}):
                typ, data = m.uid("SEARCH", None, "HEADER", "Message-ID", '"%s"' % mid)
                if typ == "OK":
                    us0 = ",".join(x.decode() for x in (data[0] or b"").split() if x.isdigit())
                    if us0:
                        cands.update(_fps(m, us0))
            for fp in fps:
                hit = [u for u, g in sorted(cands.items()) if _same(fp, g, True) and fp.get("size", -1) >= 0]
                if len(hit) == 1:
                    want.append(hit[0]); cands.pop(hit[0])
        if not want:
            return gone
        us = ",".join(str(u) for u in sorted(set(want)))
        typ, nu = _move(m, us, orig)
    finally:
        _bye(m)
    if typ != "OK":
        return {"ok": False, "moved": 0, "error": "The server couldn't move them back."}
    _update_cache(aid, folder, [int(u) for u in us.split(",")], lambda r: None)
    n = len(us.split(","))
    return {"ok": True, "moved": n, "missing": max(0, total - n), "to": orig}


def _use_folder(aid: str, use: str) -> str:
    for f in _jload(_cdir(aid) / "folders.json", []):
        if f.get("use") == use:
            return f["name"]
    return ""


def cmd_trash(aid: str, folder: str, uids: str, forever: bool = False) -> dict:
    """Move messages to the account's Trash. Ones that are in it already, or in an account that has none, can only be
    removed for good, and that needs `forever` (--forever): the window sends it only for messages it has asked about,
    naming the account (audit A9). Without it nothing on the server is touched."""
    trash = _use_folder(aid, "trash")
    if trash and trash != folder:
        r = cmd_move(aid, folder, uids, trash)
        r["to"] = trash
        return r
    a = _account(aid)
    if not forever:
        who = a.get("label") or a.get("email") or aid
        return {"ok": False, "needsForever": True, "error": "Nothing was deleted: " + (
            "these messages are in the Trash of %s already." if trash else "%s has no Trash folder.") % who
            + " Delete them again to remove them for good."}
    us = _uidset(uids)
    m = _imap(a)
    try:
        m.select(_q(folder))
        with _only_these(m, us) as sure:
            gone = sure and _remove(m, us)
    finally:
        _bye(m)
    if not gone:
        return {"ok": False, "error": "The server couldn't delete that for good. Nothing else was touched."}
    _update_cache(aid, folder, [int(u) for u in us.split(",")], lambda r: None)
    return {"ok": True, "forever": True}


def cmd_empty(aid: str, folder: str) -> dict:
    a = _account(aid)
    m = _imap(a)
    try:
        typ, data = m.select(_q(folder))
        n = int((data or [b"0"])[0] or 0)
        if n:
            m.uid("STORE", "1:*", "+FLAGS.SILENT", "(\\Deleted)")
            m.expunge()
    finally:
        _bye(m)
    _jsave(_hdrs_path(aid, folder), [], indent=None)
    return {"ok": True, "deleted": n}


def _imap_date(ts: float) -> str:
    t = time.localtime(ts)
    return "%d-%s-%d" % (t.tm_mday, ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][t.tm_mon - 1], t.tm_year)


def _istr(s: str) -> str:
    return '"%s"' % str(s).replace("\\", "").replace('"', "")[:200]


def search_criteria(q: dict) -> list:
    """IMAP SEARCH keys for a parsed query {text, from, to, subject, unread, starred, after, before, larger}."""
    c = []
    for k, key in (("from", "FROM"), ("to", "TO"), ("subject", "SUBJECT")):
        for v in (q.get(k) if isinstance(q.get(k), list) else [q.get(k)] if q.get(k) else []):
            c += [key, _istr(v)]
    for w in q.get("words") or ([q["text"]] if q.get("text") else []):
        if w:
            c += ["OR", "OR", "SUBJECT", _istr(w), "FROM", _istr(w), "TEXT", _istr(w)]
    if q.get("unread"):
        c.append("UNSEEN")
    if q.get("read"):
        c.append("SEEN")
    if q.get("starred"):
        c.append("FLAGGED")
    if q.get("after"):
        c += ["SINCE", _imap_date(float(q["after"]))]
    if q.get("before"):
        c += ["BEFORE", _imap_date(float(q["before"]))]
    if q.get("larger"):
        c += ["LARGER", str(int(q["larger"]))]
    return c or ["ALL"]


def cmd_search(aid: str, folder: str, query: str) -> dict:
    a = _account(aid)
    try:
        q = json.loads(query) if query.strip().startswith("{") else {"text": query}
    except ValueError:
        q = {"text": query}
    crit = search_criteria(q)
    m = _imap(a)
    try:
        gmail = "X-GM-EXT-1" in _caps(m)
        m.select(_q(folder), readonly=True)
        ascii_only = all(str(c).isascii() for c in crit)
        typ, data = "NO", []
        if ascii_only:
            try:
                typ, data = m.uid("SEARCH", "CHARSET", "UTF-8", *crit)
            except imaplib.IMAP4.error:
                typ, data = "NO", []
            if typ != "OK":
                typ, data = m.uid("SEARCH", None, *crit)
        else:                                   # words with accents: the copy on this computer answers instead
            rows = [r for r in _jload(_hdrs_path(aid, folder), []) if local_match(q, r)]
            return {"ok": True, "messages": rows, "query": q, "local": True}
        uids = [int(x) for x in (data[0] or b"").split()] if typ == "OK" else []
        rows = []
        if uids:
            typ, data = m.uid("FETCH", ",".join(str(u) for u in uids[-500:]), _fetch_items(gmail))
            rows = _rows(data, gmail)
    finally:
        _bye(m)
    if q.get("attach"):
        rows = [r for r in rows if r.get("attach")]
    rows.sort(key=lambda r: (r["date"], r["uid"]), reverse=True)
    return {"ok": True, "messages": rows, "query": q}


def local_match(q: dict, r: dict) -> bool:
    f = r.get("from") or {}
    def has(v, *hay):
        v = str(v).lower()
        return any(v in str(h or "").lower() for h in hay)
    for v in q.get("from") if isinstance(q.get("from"), list) else ([q["from"]] if q.get("from") else []):
        if not has(v, f.get("email"), f.get("name")):
            return False
    for v in q.get("to") if isinstance(q.get("to"), list) else ([q["to"]] if q.get("to") else []):
        if not has(v, *[x.get("email") for x in r.get("to") or []], *[x.get("name") for x in r.get("to") or []], *[x.get("email") for x in r.get("cc") or []]):
            return False
    for v in q.get("subject") if isinstance(q.get("subject"), list) else ([q["subject"]] if q.get("subject") else []):
        if not has(v, r.get("subject")):
            return False
    for w in q.get("words") or ([q["text"]] if q.get("text") else []):
        if w and not has(w, r.get("subject"), f.get("email"), f.get("name"), r.get("snippet"), *[x.get("name") for x in r.get("to") or []]):
            return False
    if q.get("mids") and r.get("mid") not in set(q["mids"]):
        return False
    if q.get("fromAny") and str(f.get("email") or "").lower() not in {str(x).lower() for x in q["fromAny"]}:
        return False
    if q.get("unread") and r.get("seen"):
        return False
    if q.get("read") and not r.get("seen"):
        return False
    if q.get("starred") and not r.get("flagged"):
        return False
    if q.get("attach") and not r.get("attach"):
        return False
    if q.get("after") and float(r.get("date") or 0) < float(q["after"]):
        return False
    if q.get("before") and float(r.get("date") or 0) >= float(q["before"]):
        return False
    if q.get("larger") and int(r.get("size") or 0) <= int(q["larger"]):
        return False
    return True


def cmd_localsearch(blob: str) -> dict:
    """Search everything saved on this computer: every account, every folder that has been opened."""
    q = json.loads(blob or "{}")
    only = q.get("account") or ""
    out_ = []
    for a in _accounts():
        if only and a["id"] != only:
            continue
        names = {_fkey(f["name"]): f for f in _jload(_cdir(a["id"]) / "folders.json", [])}
        for p in _cdir(a["id"]).glob("h-*.json"):
            f = names.get(p.stem[2:])
            if not f or f.get("use") in ("trash", "junk", "all") and not q.get("everything"):
                continue
            for r in _jload(p, []):
                if local_match(q, r):
                    r["acct"], r["folder"] = a["id"], f["name"]
                    out_.append(r)
    out_.sort(key=lambda r: r.get("date", 0), reverse=True)
    return {"ok": True, "messages": out_[:1000], "more": max(0, len(out_) - 1000)}


def cmd_att(aid: str, folder: str, uid: str, n: str, dest: str) -> dict:
    a = _acct_or_file(aid)
    raw = _fetch_raw(a, folder, uid)
    msg = email.message_from_bytes(raw, policy=email.policy.default)
    i = 0
    for part in msg.walk():
        if part.is_multipart():
            continue
        ctype = part.get_content_type()
        disp = part.get_content_disposition() or ""
        fname = part.get_filename()
        cid = (part.get("Content-ID") or "").strip()
        is_att = disp == "attachment" or (fname and disp != "inline") or (fname and not ctype.startswith(("text/", "image/"))) \
            or ctype == "message/rfc822"
        is_cid = cid and ctype.startswith("image/") and not is_att
        if not (is_att or is_cid or (fname and ctype not in ("text/plain", "text/html"))):
            continue
        if i == int(n):
            if ctype == "message/rfc822":
                pl = part.get_payload()
                data = (pl[0].as_bytes() if isinstance(pl, list) and pl else part.get_payload(decode=True)) or b""
            else:
                data = part.get_payload(decode=True) or b""
            name = _safe_name(_dec(fname) or ("message.eml" if ctype == "message/rfc822" else "attachment"))
            key = hashlib.sha1(("%s|%s|%s|%s" % (aid, folder, uid, n)).encode()).hexdigest()[:10]
            if dest == "-":                               # opened for viewing: a private 0600 copy
                p = _private_dir(CACHE / "open" / key) / name
                _atomic(p, data, 0o600)
            elif dest == "@drag":                         # dragged out: the folder stays private (0700), the file
                p = _private_dir(CACHE / "drag" / key) / name   # gets normal permissions, so the copy that lands
                _atomic(p, data, _umask_mode())           # in Files is like one from the Save button (D6)
            else:
                p = Path(dest)
                if p.is_dir():
                    p = _unique(p / name)
                _atomic(p, data, _umask_mode(), own_dir=False)
            return {"ok": True, "path": str(p), "name": p.name, "size": len(data), "risky": _risky(name, ctype)}
        i += 1
    return {"ok": False, "error": "That attachment is no longer in the message."}


def cmd_saveeml(aid: str, folder: str, uid: str, dest: str) -> dict:
    raw = _fetch_raw(_acct_or_file(aid), folder, uid)
    p = Path(dest)
    if p.is_dir():
        p = _unique(p / "message.eml")
    _atomic(p, raw, _umask_mode(), own_dir=False)
    return {"ok": True, "path": str(p), "size": len(raw)}


def cmd_unsub(aid: str, folder: str, uid: str, go: str = "0") -> dict:
    a = _acct_or_file(aid)
    msg = email.message_from_bytes(_fetch_raw(a, folder, uid), policy=email.policy.default)
    u = _unsub_info(msg)
    if not u["how"]:
        return {"ok": False, "error": "This message doesn't say how to unsubscribe."}
    if go != "1" or u["how"] == "web":
        return dict(u, ok=True, done=False)
    if u["how"] == "oneclick":
        p = urllib.parse.urlparse(u["url"])
        if p.scheme != "https" and not (p.scheme == "http" and p.hostname in LOCAL_HOSTS):
            return dict(u, ok=True, done=False, how="web")
        req = urllib.request.Request(u["url"], data=b"List-Unsubscribe=One-Click", method="POST",
                                     headers={"Content-Type": "application/x-www-form-urlencoded", "User-Agent": "Nyxus-Mail"})
        try:
            with urllib.request.urlopen(req, timeout=15) as r:  # noqa: S310
                ok = 200 <= r.status < 300
        except (OSError, urllib.error.HTTPError) as e:
            return dict(u, ok=False, error="The list's server didn't answer the request (%s). Its web page can do it instead." % str(e)[:80])
        return dict(u, ok=ok, done=ok)
    # mailto: send the list a short message from this account
    if aid == "@file":
        return dict(u, ok=False, error="Open the message from an account to send the unsubscribe request.")
    mt = urllib.parse.urlparse(u["mailto"])
    to = urllib.parse.unquote(mt.path)
    qs = urllib.parse.parse_qs(mt.query)
    r = cmd_send(aid, json.dumps({"to": to, "subject": (qs.get("subject") or ["unsubscribe"])[0], "text": (qs.get("body") or ["unsubscribe"])[0],
                                  "noSentCopy": True, "noLearn": True}))
    return dict(u, ok=r.get("ok", False), done=r.get("ok", False), error=r.get("error", ""))


# ── composing + sending ─────────────────────────────────────────────────────────────────────────
def _addrs(v) -> list:
    if isinstance(v, list):
        v = ", ".join(v)
    return [e for _, e in email.utils.getaddresses([v]) if e] if v else []


def _qt_html(h: str) -> str:
    """Qt's rich text as plain mail HTML: no Qt markers, no local file links."""
    h = re.sub(r"(?is)<!DOCTYPE[^>]*>", "", h)
    h = re.sub(r'(?is)<meta name="qrichtext"[^>]*/?>', "", h)
    h = re.sub(r"(?is)<style[^>]*>.*?</style>", "", h)
    h = re.sub(r"-qt-[\w-]+:[^;\"]*;?", "", h)
    h = re.sub(r'(?i)<a\s+href="file:[^"]*"', "<a", h)
    return h.strip()


def build_message(a: dict, d: dict) -> EmailMessage:
    msg = EmailMessage()
    ident = d.get("from") if isinstance(d.get("from"), dict) and d["from"].get("email") else {"name": a.get("name") or "", "email": a["email"]}
    msg["From"] = email.utils.formataddr((ident.get("name") or "", ident["email"]))
    if ident.get("replyTo"):
        msg["Reply-To"] = ident["replyTo"]
    if d.get("to"):
        msg["To"] = d["to"]
    if d.get("cc"):
        msg["Cc"] = d["cc"]
    msg["Subject"] = d.get("subject") or ""
    msg["Date"] = email.utils.formatdate(localtime=True)
    msg["Message-ID"] = email.utils.make_msgid(domain=ident["email"].split("@")[-1])
    if d.get("inReplyTo"):
        msg["In-Reply-To"] = d["inReplyTo"]
        msg["References"] = ((d.get("references") or "") + " " + d["inReplyTo"]).strip()
    msg["User-Agent"] = "Nyxus Mail"
    html_s = d.get("html") or ""
    if html_s:
        html_s = _qt_html(html_s)
        inline = {}
        for p in d.get("inline") or []:
            pp = Path(str(p))
            if pp.is_file() and (mimetypes.guess_type(pp.name)[0] or "").startswith("image/"):
                inline[str(pp)] = email.utils.make_msgid(domain="nyxus.local")[1:-1]

        def sub(mm):
            src = urllib.parse.unquote(mm.group(2))
            src = src[7:] if src.startswith("file://") else src
            cid = inline.get(src)
            return mm.group(1) + ("cid:" + cid if cid else "") + mm.group(3)
        html_s = re.sub(r'(?i)(<img[^>]*\ssrc=")([^"]*)(")', sub, html_s)
        html_s = re.sub(r'(?i)<img[^>]*\ssrc=""[^>]*>', "", html_s)
        text = d.get("text") or re.sub(r"\n{3,}", "\n\n", _html_to_text(html_s)).strip()
        msg.set_content(text)
        msg.add_alternative(html_s if "<html" in html_s.lower() else "<html><body>%s</body></html>" % html_s, subtype="html")
        if inline:
            hp = msg.get_payload()[1]
            for path, cid in inline.items():
                if "cid:" + cid not in html_s:
                    continue
                ctype = mimetypes.guess_type(path)[0] or "image/png"
                hp.add_related(Path(path).read_bytes(), maintype=ctype.split("/")[0], subtype=ctype.split("/")[1], cid="<%s>" % cid,
                               filename=Path(path).name)
    else:
        msg.set_content(d.get("text") or "")
    for p in d.get("attachments") or []:
        path = Path(p)
        data = path.read_bytes()
        ctype, _ = mimetypes.guess_type(path.name)
        maj, sub_ = (ctype or "application/octet-stream").split("/", 1)
        msg.add_attachment(data, maintype=maj, subtype=sub_, filename=path.name)
    return msg


def _number(v) -> int:
    try:
        return int(v or 0)
    except (TypeError, ValueError, OverflowError):
        return 0


def _learn(addrs: list) -> None:
    """The people written to. The message is sent already: nothing here may make that look as if it was not, or it is sent
    twice. A file that can not be used is told, anything else is logged."""
    try:
        with _safe.locked(_list_file("contacts")):
            _learn_in(_change_list("contacts")[0] or {}, addrs)
    except StoreError as e:
        _tell(e.store)
    except Exception:  # noqa: BLE001
        _safe.log_exc("mail: the people a sent message went to")


def _learn_in(c: dict, addrs: list) -> None:
    for n, e in addrs:
        k = e.lower()
        if not isinstance(c.get(k), dict):
            c[k] = {"email": e, "name": "", "n": 0}
        x = c[k]
        x["n"] = _number(x.get("n")) + 1
        x["at"] = time.time()
        if n and not x.get("name"):
            x["name"] = n
    if len(c) > 3000:
        c = dict(sorted(c.items(), key=lambda kv: -_number(kv[1].get("at")) if isinstance(kv[1], dict) else 0)[:3000])
    _save(_list_file("contacts"), c, indent=None)


def _prepared(a: dict, d: dict):
    """(who gets it, the message), or the answer that says why it can not be sent as it is."""
    try:
        rcpts = _addrs(d.get("to")) + _addrs(d.get("cc")) + _addrs(d.get("bcc"))
        if not rcpts:
            return {"ok": False, "error": "Add at least one address to send to."}
        bad = [r for r in rcpts if not re.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$", r) and not r.endswith("@localhost")]
        if bad:
            return {"ok": False, "error": "“%s” isn't an email address." % bad[0]}
        for p in d.get("attachments") or []:
            if not Path(p).is_file():
                return {"ok": False, "error": "The attachment “%s” is no longer there." % os.path.basename(p)}
        return rcpts, build_message(a, d)
    except OSError as e:
        return {"ok": False, "error": "An attachment couldn't be read: %s" % e}
    except (TypeError, ValueError, AttributeError, LookupError) as e:        # a field that is no such thing: only this letter waits
        return {"ok": False, "kind": "input", "error": "This message can't be sent as it is: %s" % str(e)[:120]}


UNSURE = "It is not known whether this message went out: the connection ended before the server confirmed it."


def _transmit(a: dict, d: dict, rcpts: list, msg: EmailMessage, before=None, after=None) -> dict:
    """The message goes to the outgoing server, once. before(): asked when the server is connected and signed in, at the
    last moment before it gets anything; an answer from it stops the sending. after(answer): what became of it, told
    before the server is even said goodbye to. kind "unsure": the whole message was handed over and nobody said yes or
    no. It may have gone out, so nothing sends it again by itself (T-0269)."""
    s, over = None, False
    try:
        try:
            s = _smtp(a)
            r = before() if before else None
            if r is None:
                hand = s.send

                def watch(b):
                    nonlocal over
                    hand(b)
                    over = over or isinstance(b, bytes) and b.endswith(b"\r\n.\r\n")      # the end of the message is with the server
                s.send = watch
                env = d["from"].get("email") if isinstance(d.get("from"), dict) else ""
                r = {"ok": True, "refused": sorted(s.send_message(msg, from_addr=env or a["email"], to_addrs=rcpts))}
        except StoreError:
            raise                                # nothing was sent, and the server was not asked
        except Exception as e:  # noqa: BLE001
            if over and not isinstance(e, smtplib.SMTPResponseException):
                r = {"ok": False, "kind": "unsure", "error": UNSURE}
            else:
                k, w = _err(e, "outgoing mail")
                r = {"ok": False, "kind": k, "error": w}
        if after:
            after(r)
        return r
    finally:
        if s is not None:
            try:
                s.quit()
            except Exception:  # noqa: BLE001
                pass


def _after_sent(aid: str, a: dict, d: dict, msg: EmailMessage) -> dict:
    """The copy in Sent, the answered mark, the people written to, the reminder. The message is sent already: nothing here
    may make that look as if it was not, or it is sent twice."""
    saved, sent_uid = "", 0
    if a.get("provider") != "gmail" and not d.get("noSentCopy"):
        try:
            sent = _use_folder(aid, "sent")
            if sent:
                m = _imap(a)
                typ, data = m.append(_q(sent), "(\\Seen)", imaplib.Time2Internaldate(time.time()), msg.as_bytes())
                um = re.search(rb"APPENDUID \d+ (\d+)", (data or [b""])[0] or b"")
                sent_uid = int(um.group(1)) if um else 0
                _bye(m)
                saved = sent if typ == "OK" else ""
        except Exception:  # noqa: BLE001
            saved = ""
    if d.get("replyTo") and d.get("replyFolder"):
        try:
            cmd_flag(aid, d["replyFolder"], str(d["replyTo"]), "+", "answered")
        except Exception:  # noqa: BLE001
            pass
    try:
        if not d.get("noLearn"):
            _learn([(n, e) for f in ("to", "cc", "bcc") if d.get(f) for n, e in email.utils.getaddresses([d[f]]) if e])
        if d.get("followUp"):
            with _marks_change() as mk:
                mk["remind"].append({"id": _nid(), "kind": "noreply", "acct": aid, "mid": msg["Message-ID"],
                                     "thread": ((d.get("references") or "").split() or [d.get("inReplyTo") or msg["Message-ID"]])[0],
                                     "subject": d.get("subject") or "", "to": d.get("to") or "", "at": time.time(),
                                     "until": time.time() + float(d["followUp"]) * 86400, "folder": saved, "uid": sent_uid})
    except StoreError as e:                      # only the reminder can not be kept, and that is said
        _tell(e.store)
    except Exception:  # noqa: BLE001
        _safe.log_exc("mail: after a message was sent")
    return {"savedIn": saved, "mid": msg["Message-ID"]}


def cmd_send(aid: str, blob: str) -> dict:
    """Now. While it is on its way its draft says so: a program that ends in between leaves a draft that tells."""
    a = _account(aid)
    d = json.loads(blob)
    got = _prepared(a, d)
    if isinstance(got, dict):
        return got
    rcpts, msg = got
    p = _letter_file("drafts", d["draft"]) if d.get("draft") else None
    busy = None
    if p:
        try:
            busy = _hold("drafts", fcntl.LOCK_SH, 2)
        except OSError:
            pass                                 # the draft can not tell then; the message goes all the same
    try:
        r = _transmit(a, d, rcpts, msg, before=lambda: _draft_state(p, None), after=lambda r: _draft_state(p, r))
    finally:
        if busy is not None:
            os.close(busy)
    return dict(r, to=rcpts, **_after_sent(aid, a, d, msg)) if r["ok"] else r


def _draft_state(p: Path | None, r: dict | None) -> None:
    """The draft of a message that is being sent (r None), or was: gone when it went out, else a draft again."""
    if p is None:
        return
    with _safe.locked(p):
        if r and r["ok"]:
            _letter_gone(p)
            return
        try:
            v = _letter(p)[1]
            v.pop("sending", None)
            if r is None:
                v["sending"] = time.time()
            elif r["kind"] == "unsure":
                v["unsure"] = True
            _jsave(p, v)
        except (OSError, ValueError):
            pass


# ── what is kept here to be sent: the drafts, and the scheduled letters (the outbox) ──
# A scheduled letter goes out at most once, and a cancelled one never (T-0269).
#   One run at a time sends: it holds outbox.lock, which the system lets go of when the program ends, however it ends.
#   The letter's file says `sending` before the server gets anything. If that can not be written, nothing is sent. So a
#   letter that says so while nobody holds the lock may have gone out: `unsure`. It waits for the person, who is asked.
#   Taking it back and changing it are one rename or one save under the lock of the folder, and the last look at the file
#   before the server gets it is under the same lock: whatever the person did until then counts.
def _letter_file(box: str, i) -> Path:
    """Its file, by the name the file really has: a sync program gives a copy a name of its own."""
    i = str(i)
    if not i or i.startswith(".") or "/" in i or "\0" in i:
        raise ValueError("That is not a message Mail keeps.")
    return STATE / box / (i + ".json")


def _letter(p: Path) -> tuple:
    """(its bytes, the letter). OSError or ValueError when it can not be read."""
    raw = p.read_bytes()
    v = json.loads(raw.decode("utf-8"))
    if not isinstance(v, dict) or not v:
        raise ValueError("no letter")
    return raw, v


def _letter_gone(p: Path) -> None:
    """It went out. When its file can not be removed it is written over in place, so it is no letter any more."""
    try:
        p.unlink(missing_ok=True)
    except OSError:
        try:
            with open(p, "r+b") as f:
                f.write(b'{"sent": 1}\n')
                f.truncate()
                os.fsync(f.fileno())
        except OSError:
            _safe.log_exc("mail: a sent message that can not be removed")


def _hold(box: str, how: int, secs: float) -> int | None:
    """The lock of those who send from `box`, for as long as this program lives. None: somebody else has it."""
    fd = os.open(_private_dir(STATE) / (box + ".lock"), os.O_RDWR | os.O_CREAT | os.O_CLOEXEC, 0o600)
    end = time.monotonic() + secs
    try:
        while True:
            try:
                fcntl.flock(fd, how | fcntl.LOCK_NB)
                return fd
            except BlockingIOError:
                if time.monotonic() >= end:
                    os.close(fd)
                    return None
                time.sleep(0.05)
    except OSError:
        os.close(fd)
        raise


def _on_its_way(box: str) -> bool:
    try:
        fd = _hold(box, fcntl.LOCK_EX, 0)
    except OSError:
        return False
    if fd is None:
        return True
    os.close(fd)
    return False


def _letters(d: Path) -> tuple:
    """(the letters kept in one folder of ours, how many of its files can not be read). A folder that can not be opened is
    an error: "there are none" is said only by somebody who looked (T-0269). `was`: the id it was saved under."""
    rows, bad = [], 0
    try:
        names = sorted(n for n in os.listdir(d) if n.endswith(".json") and not n.startswith("."))
    except FileNotFoundError:
        return [], 0
    for n in names:
        p = d / n
        try:
            v = _letter(p)[1]
            if v.get("sent"):
                continue
            v["was"], v["id"], v["mtime"] = v.get("id"), p.stem, p.stat().st_mtime
            rows.append(v)
        except FileNotFoundError:                # sent or dropped just now
            continue
        except (OSError, ValueError):
            bad += 1
    return rows, bad


def _doubt(v: dict, was) -> bool:
    """May it have gone out already? Also a copy under another name: the letter it was made from may be sent."""
    return bool(v.get("unsure") or v.get("sending") or was and was != v["id"])


def _when(v) -> float:
    try:
        return float(v or 0)
    except (TypeError, ValueError):
        return 0.0


def _unsaved(e: OSError) -> dict:
    return {"ok": False, "kind": "disk", "error": "It could not be saved (%s)." % (e.strerror or e)}


GONE = {"ok": False, "kind": "gone", "error": "That message is not in Scheduled any more: it was sent or taken back."}
BUSY = {"ok": False, "kind": "sending", "error": "It is being handed to the mail server right now. If that does not work, it is not sent again: it goes back to Drafts."}
CLOSED = {"ok": False, "error": "That scheduled message can't be read right now, so it was left as it is."}


def cmd_queue(aid: str, blob: str) -> dict:
    """A letter for later. With the id of one that waits: that one, changed. One that may have gone out already takes
    {"again": true}: the person was asked."""
    d = json.loads(blob)
    _account(aid)
    if not _when(d.get("sendAt")):
        return {"ok": False, "error": "Pick when to send it."}
    again = d.pop("again", False)
    for k in ("unsure", "sending", "stop", "mtime"):
        d.pop(k, None)
    _private_dir(STATE / "drafts")               # where it goes when it is taken back, also on a full disk
    p = _letter_file("outbox", d["id"]) if d.get("id") else _private_dir(STATE / "outbox") / ("q" + _nid() + ".json")
    with _safe.locked(p):
        if d.get("id"):
            try:
                v = _letter(p)[1]
            except FileNotFoundError:
                return GONE
            except (OSError, ValueError):
                return CLOSED
            if v.get("sent"):
                return GONE
            if v.get("sending") and _on_its_way("outbox"):
                return dict(BUSY, error="It is being handed to the mail server right now, so it was not changed.")
            if not again and _doubt(dict(v, id=p.stem), v.get("id")):
                return {"ok": False, "kind": "unsure", "error": UNSURE}
        d["id"], d["account"] = p.stem, aid
        try:
            _jsave(p, d)
        except OSError as e:
            return _unsaved(e)
    if d.get("draft"):
        _letter_gone(_letter_file("drafts", d["draft"]))
    return {"ok": True, "id": p.stem, "sendAt": d["sendAt"]}


def cmd_outbox() -> dict:
    rows, bad = _letters(STATE / "outbox")
    keep, back, busy = [], 0, any(r.get("sending") for r in rows) and _on_its_way("outbox")
    for r in rows:
        if r.get("stop") and not (r.get("sending") and busy) and cmd_unqueue(r["id"]).get("ok"):
            back += 1                            # taken back while it was on its way, and that did not work
            continue
        was = r.pop("was")
        r.pop("mtime")
        if busy and r.get("sending"):
            r["sending"] = True
        elif _doubt(r, was):
            r.pop("sending", None)
            r["unsure"] = True
        keep.append(r)
    keep.sort(key=lambda r: _when(r.get("sendAt")))
    return {"ok": True, "outbox": keep, "bad": bad, "back": back}


def cmd_unqueue(i: str) -> dict:
    """"Don't send it": the letter goes to the drafts, with one rename, so it is never nowhere and never in both. When it is
    with the server at this very moment, this waits a little for what becomes of it, and leaves word that it is not to be
    tried again."""
    p, end = _letter_file("outbox", i), time.monotonic() + 6
    back = _letter_file("drafts", "b" + p.stem)
    while True:
        with _safe.locked(p):
            try:
                v = _letter(p)[1]
            except FileNotFoundError:
                try:                             # somebody else read the word that was left, and moved it
                    return {"ok": True, "message": dict(_letter(back)[1], id=back.stem), "draft": back.stem}
                except (OSError, ValueError):
                    return GONE
            except (OSError, ValueError):        # it can not be read now: it may be the only copy of the letter
                return CLOSED
            if v.get("sent"):
                return GONE
            if not (v.get("sending") and _on_its_way("outbox")):
                return _to_drafts(p, v, back)
            if not v.get("stop"):
                with contextlib.suppress(OSError):
                    _jsave(p, dict(v, stop=True))
        if time.monotonic() > end:
            return BUSY
        time.sleep(0.1)


def _to_drafts(p: Path, v: dict, to: Path) -> dict:
    unsure = _doubt(dict(v, id=p.stem), v.get("id"))
    if os.path.lexists(to):
        to = _letter_file("drafts", "d" + _nid())
    try:
        _private_dir(to.parent)
        os.rename(p, to)                         # needs no room: it works on a full disk
    except OSError as e:
        return {"ok": False, "error": "It could not be taken back (%s), so it is still in Scheduled." % (e.strerror or e)}
    v = {k: x for k, x in v.items() if k not in ("sendAt", "error", "tries", "stop", "sending", "unsure")}
    v.update({"id": to.stem}, **({"unsure": True} if unsure else {}))
    with contextlib.suppress(OSError):           # cmd_drafts reads it right without this too
        _jsave(to, v)
    return {"ok": True, "message": v, "draft": to.stem}


def cmd_sendqueue() -> dict:
    try:
        run = _hold("outbox", fcntl.LOCK_EX, 1)
    except OSError as e:
        return dict(_unsaved(e), error="Scheduled messages can't be sent right now (%s)." % (e.strerror or e))
    if run is None:                              # another run is at it: it sends what is due
        return {"ok": True, "sent": [], "failed": [], "unsure": [], "busy": True}
    try:
        return _send_due()
    finally:
        os.close(run)


def _send_due() -> dict:
    """Inside outbox.lock."""
    ans = {"ok": True, "sent": [], "failed": [], "unsure": []}
    for v in sorted(_letters(STATE / "outbox")[0], key=lambda r: _when(r.get("sendAt"))):
        p = _letter_file("outbox", v["id"])
        brief = {"id": v["id"], "subject": v.get("subject", ""), "to": v.get("to", "")}
        if v.get("sending"):                     # nobody else sends now, so whoever wrote that has ended
            _settle(p, b"", True, {"ok": False, "kind": "unsure", "error": UNSURE})
            ans["unsure"].append(brief)
            continue
        if v.get("stop") or _doubt(v, v["was"]) or _when(v.get("sendAt")) > time.time():
            continue
        try:
            r = _send_letter(p, brief)
        except StoreError as e:                  # it waits as it is: this says nothing about the message or its account
            _tell(e.store)
            continue
        except Exception as e:  # noqa: BLE001 - one odd letter does not hold up the others
            _safe.log_exc("mail: a scheduled message")
            r = {"ok": False, "kind": "other", "error": str(e)[:160]}
        if r.get("ok"):
            ans["sent"].append(dict(brief, refused=r["refused"]))
        elif r.get("kind") == "unsure":
            ans["unsure"].append(brief)
        elif r.get("kind") != "stopped":
            ans["failed"].append(dict(brief, error=r.get("error", ""), kind=r.get("kind", "")))
    return ans


def _send_letter(p: Path, brief: dict) -> dict:
    """One letter that is due. The run looked at all of them before it began, and the ones before this one took their time:
    only what the file says now counts. `brief`, what is told about it, follows."""
    stopped, claimed = {"ok": False, "kind": "stopped", "error": ""}, False
    try:
        raw, v = _letter(p)
    except (OSError, ValueError):                # taken back, or it can not be read now: the next run looks again
        return stopped
    if v.get("sent") or v.get("stop") or _doubt(dict(v, id=p.stem), v.get("id")) or _when(v.get("sendAt")) > time.time():
        return stopped
    brief.update(subject=v.get("subject", ""), to=v.get("to", ""))
    a = next((a for a in _accounts() if a["id"] == v.get("account")), None)
    got = _prepared(a, v) if a else {"ok": False, "error": "Its account is no longer set up."}
    if isinstance(got, dict):
        _settle(p, raw, False, got)
        return got

    def last_look():
        nonlocal claimed
        with _safe.locked(p):
            try:
                if p.read_bytes() != raw:
                    return stopped               # another time or other words: the next run reads it anew
                _jsave(p, dict(v, sending=time.time()))
                claimed = True
                d = os.open(p.parent, os.O_RDONLY | os.O_DIRECTORY)
                try:
                    os.fsync(d)
                finally:
                    os.close(d)
            except FileNotFoundError:
                return stopped                   # taken back
            except OSError as e:                 # then nobody could tell later that it was sent
                return dict(_unsaved(e), error="It was not sent, because the disk does not take what has to be noted first (%s)." % (e.strerror or e))
        return None
    r = _transmit(a, v, got[0], got[1], before=last_look, after=lambda r: _settle(p, raw, claimed, r))
    if r["ok"]:
        _after_sent(a["id"], a, v, got[1])
    return r


def _settle(p: Path, raw: bytes, claimed: bool, r: dict) -> None:
    """What became of a try. Not `claimed`: the server never got it, and only the letter as it was tried (raw) is changed;
    one that was taken back or changed meanwhile stays as the person left it."""
    if r.get("kind") == "stopped":
        return
    with _safe.locked(p):
        if r["ok"]:
            _letter_gone(p)
            return
        try:
            now, v = _letter(p)
            if not claimed and now != raw or r.get("kind") == "disk" and not v.get("sending"):
                return
            v.pop("sending", None)
            v["error"] = r.get("error", "")
            if r.get("kind") == "unsure":
                v["unsure"] = True
            else:
                v["tries"] = _number(v.get("tries")) + 1
                v["sendAt"] = time.time() + min(3600, 60 * 2 ** min(v["tries"], 6))   # try again later, backing off
            _jsave(p, v)
        except (OSError, ValueError):
            _safe.log_exc("mail: what became of a scheduled message")


def cmd_drafts() -> dict:
    rows, bad = _letters(STATE / "drafts")
    busy = any(r.get("sending") for r in rows) and _on_its_way("drafts")
    for r in rows:
        if r.pop("sending", None) and not busy:
            r["unsure"] = True
        for k in ("was", "sendAt", "error", "tries", "stop"):
            r.pop(k, None)
    rows.sort(key=lambda r: r["mtime"], reverse=True)
    return {"ok": True, "drafts": rows, "bad": bad}


def cmd_savedraft(blob: str) -> dict:
    v = json.loads(blob)
    for k in ("sending", "sendAt", "error", "tries", "stop", "mtime"):
        v.pop(k, None)
    i = str(v.get("id") or "")
    try:
        p = _letter_file("drafts", i)
        if not p.exists():
            raise ValueError("a new one")
    except ValueError:
        p = _letter_file("drafts", re.sub(r"[^\w-]", "", i) or "d" + _nid())
    v["id"] = p.stem
    try:
        _private_dir(p.parent)
        with _safe.locked(p):
            _jsave(p, v)
    except OSError as e:
        return _unsaved(e)
    return {"ok": True, "id": p.stem, "at": time.time()}


def cmd_dropdraft(i: str) -> dict:
    _letter_file("drafts", i).unlink(missing_ok=True)
    return {"ok": True}


def _img_size(p: str) -> tuple[int, int]:
    """Width and height of a PNG / GIF / JPEG / WebP from its first bytes (0, 0 when unknown)."""
    try:
        with open(p, "rb") as f:
            h = f.read(64 * 1024)
        if h[:8] == b"\x89PNG\r\n\x1a\n":
            return struct.unpack(">II", h[16:24])
        if h[:6] in (b"GIF87a", b"GIF89a"):
            return struct.unpack("<HH", h[6:10])
        if h[:4] == b"RIFF" and h[8:12] == b"WEBP":
            if h[12:16] == b"VP8X":
                return 1 + int.from_bytes(h[24:27], "little"), 1 + int.from_bytes(h[27:30], "little")
            if h[12:16] == b"VP8 ":
                w, hh = struct.unpack("<HH", h[26:30])
                return w & 0x3FFF, hh & 0x3FFF
        if h[:2] == b"\xff\xd8":
            i = 2
            while i + 9 < len(h):
                if h[i] != 0xFF:
                    i += 1
                    continue
                mk = h[i + 1]
                if mk in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                    hh, w = struct.unpack(">HH", h[i + 5:i + 9])
                    return w, hh
                i += 2 + struct.unpack(">H", h[i + 2:i + 4])[0]
    except (OSError, struct.error):
        pass
    return 0, 0


def cmd_fileinfo(blob: str) -> dict:
    res = []
    for p in json.loads(blob or "[]"):
        try:
            st = os.stat(p)
            img = (mimetypes.guess_type(p)[0] or "").startswith("image/")
            row = {"path": p, "size": st.st_size, "ok": os.path.isfile(p), "image": img, "dir": os.path.isdir(p)}
            if img and row["ok"]:
                row["width"], row["height"] = _img_size(p)
            res.append(row)
        except OSError:
            res.append({"path": p, "size": 0, "ok": False, "image": False})
    return {"ok": True, "files": res}


# ── spelling (hunspell) ─────────────────────────────────────────────────────────────────────────
def _u16(s: str) -> int:
    return len(s.encode("utf-16-le")) // 2


def cmd_spell(lang: str, text: str) -> dict:
    hs = shutil.which("hunspell")
    if not hs:
        return {"ok": False, "error": "Spelling needs hunspell (not installed).", "words": []}
    lang = re.sub(r"[^\w-]", "", lang or "en_US") or "en_US"
    personal = _private_dir(CONF) / "words.txt"
    if not personal.exists():
        _atomic(personal, b"", 0o600)
    lines = text.split("\n")
    feed = []
    for ln in lines:
        # quoted lines, links and addresses are not checked: only what is being written now
        clean = re.sub(r"(https?://\S+|\S+@\S+\.\S+)", lambda m: " " * len(m.group(0)), ln)
        feed.append("" if ln.lstrip().startswith(">") else clean)
    try:
        r = subprocess.run([hs, "-a", "-i", "utf-8", "-d", lang, "-p", str(personal)], input="".join("^" + x + "\n" for x in feed),
                           capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.TimeoutExpired) as e:
        return {"ok": False, "error": str(e), "words": []}
    words, li = [], 0
    offsets, acc = [], 0
    for ln in lines:
        offsets.append(acc)
        acc += len(ln) + 1
    out_lines = r.stdout.split("\n")[1:]                    # first line = version banner
    for ol in out_lines:
        if ol == "":
            li += 1
            continue
        if ol[0] not in "&#":
            continue
        m = re.match(r"^[&#] (\S+)(?: \d+)? (\d+)(?:: (.*))?$", ol)
        if not m or li >= len(lines):
            continue
        w, off = m.group(1), int(m.group(2)) - 1
        ln = lines[li]
        pos = ln.find(w, max(0, off - 2))
        if pos < 0:
            pos = ln.find(w)
        if pos < 0 or (len(w) <= 2) or w.isupper() or any(ch.isdigit() for ch in w):
            continue
        start = offsets[li] + pos
        words.append({"word": w, "start": _u16(text[:start]), "len": _u16(w),
                      "sugg": [x.strip() for x in (m.group(3) or "").split(",") if x.strip()][:6]})
    return {"ok": True, "words": words[:300], "lang": lang}


def cmd_addword(word: str) -> dict:
    w = word.strip()
    if not w or len(w) > 60 or re.search(r"\s", w):
        return {"ok": False, "error": "Only one word at a time."}
    p = _private_dir(CONF) / "words.txt"
    with _safe.locked(p):
        have = p.read_text(encoding="utf-8").split("\n") if p.exists() else []
        if w not in have:
            _atomic(p, ("\n".join([x for x in have if x] + [w]) + "\n").encode(), 0o600)
    return {"ok": True}


# ── local lists and marks ───────────────────────────────────────────────────────────────────────
KV = ("rules", "vip", "blocked", "templates", "searches")


def cmd_kv(name: str) -> dict:
    if name not in KV:
        return {"ok": False, "error": "unknown list"}
    return {"ok": True, "name": name, "value": _list(name)}


def _merged(new: list, was: list, disk: list | None, whole: bool) -> list:
    """The list `new`, made from `was`, for a file that holds `disk`. The person's list counts, in its order (rules stop at
    the first match). Out of it goes only what somebody else took out meanwhile; into it comes only what somebody else added,
    next to the entry it is next to on the disk. whole False: the file was damaged and `disk` is its backup, which may be
    older: what is not in it was not taken out, and an older version of an entry (by its name) is not a new one."""
    if disk is None or disk == was:
        return new

    def name(x):
        return x.get("name") if isinstance(x, dict) else None
    out = [x for x in new if not (whole and x in was and x not in disk)]
    gone, made, became = [x for x in was if x not in new], [x for x in new if x not in was], []
    for x in list(gone):                         # what an entry was changed into: by its name, else one after the other
        y = next((y for y in made if name(x) and name(y) == name(x)), None)
        if y is not None:
            became.append((x, y))
            gone.remove(x)
            made.remove(y)
    if len(gone) == len(made):
        became += zip(gone, made)

    def place(k: int) -> int:
        """Where the entry disk[k] is in `out` (of several the same: the one of the same number), or -1."""
        if not 0 <= k < len(disk):
            return -1
        x = next((y for w, y in became if w == disk[k]), disk[k])
        at = [i for i, y in enumerate(out) if y == x]
        return at[min(disk[:k].count(disk[k]), len(at) - 1)] if at else -1
    older = [] if whole else [name(x) for x in was if name(x) and x not in disk]
    for k, x in enumerate(disk):
        if x in was or x in new or name(x) in older:
            continue
        at = 0
        for far in range(1, len(disk)):
            up, down = place(k - far), place(k + far)
            if up >= 0 or down >= 0:
                at = up + 1 if up >= 0 else down
                break
        out.insert(at, x)
    return out


def cmd_setkv(name: str, blob: str, before: str = "") -> dict:
    """The whole list, and the one it was made from: a change is made to what is in the file now."""
    if name not in KV:
        return {"ok": False, "error": "unknown list"}
    if blob == "-":
        blob = _long(blob)
    parsed = json.loads(blob or "[]")
    if isinstance(parsed, dict) and "value" in parsed and set(parsed) <= {"value", "before"}:
        v = parsed["value"]
        was = json.loads(before) if before else parsed.get("before")
    else:
        v = parsed
        was = json.loads(before) if before else None
    if not isinstance(v, list) or not isinstance(was, (list, type(None))):
        return {"ok": False, "error": "a list is needed"}
    with _safe.locked(_list_file(name)):
        disk, whole = _change_list(name)
        v = (v if was is None else _merged(v, was, disk, whole))[:2000]
        _save(_list_file(name), v)
    return {"ok": True, "name": name, "value": v}


def _mark(mk: dict, k: str, kind):
    """One part of the marks. An entry nobody can use (text where a snooze belongs) does not stop the others."""
    v = mk[k] if isinstance(mk.get(k), type(kind)) else kind
    return [x for x in v if isinstance(x, dict)] if isinstance(v, list) else v


@contextlib.contextmanager
def _marks_change():
    """marks.json for a change, by the rules of the other lists: one lock, a backup, and never over a file that can not be read."""
    with _safe.locked(_list_file("marks")):
        mk = _change_list("marks")[0] or {}
        was = dict(mk)
        for k, kind in (("flags", {}), ("muted", {}), ("snooze", []), ("remind", [])):
            mk[k] = _mark(mk, k, kind)
        if any(k in was and was[k] != mk[k] for k in was):       # the save drops what can not be used: a copy stays
            _tell(_store(_list_file("marks"), "odd", _safe.keep_copy(_list_file("marks"))))
        yield mk
        _save(_list_file("marks"), mk)


def _marks_out(mk: dict) -> dict:
    return {"ok": True, "flags": _mark(mk, "flags", {}), "muted": _mark(mk, "muted", {}), "snooze": _mark(mk, "snooze", []), "remind": _mark(mk, "remind", [])}


def cmd_marks() -> dict:
    return _marks_out(_list("marks"))


def cmd_setmark(blob: str) -> dict:
    """{op: flag|unflag|mute|unmute|snooze|unsnooze|remind|unremind, ...}"""
    v = json.loads(blob)
    if v.get("op") not in ("flag", "unflag", "mute", "unmute", "snooze", "unsnooze", "remind", "unremind"):
        return {"ok": False, "error": "unknown mark"}
    with _marks_change() as mk:
        _set_mark(mk, v)
    return _marks_out(mk)


def _set_mark(mk: dict, v: dict) -> None:
    op = v["op"]
    if op == "flag":
        for mid in v.get("mids") or []:
            mk.setdefault("flags", {})[mid] = int(v.get("colour", 0))
    elif op == "unflag":
        for mid in v.get("mids") or []:
            mk.setdefault("flags", {}).pop(mid, None)
    elif op == "mute":
        for t in v.get("threads") or []:
            mk.setdefault("muted", {})[t] = time.time()
    elif op == "unmute":
        for t in v.get("threads") or []:
            mk.setdefault("muted", {}).pop(t, None)
    elif op == "snooze":
        sz = [s for s in mk.get("snooze", []) if s.get("mid") not in {x.get("mid") for x in v.get("items") or []}]
        for x in v.get("items") or []:
            sz.append({"mid": x.get("mid", ""), "acct": x.get("acct", ""), "folder": x.get("folder", ""), "uid": x.get("uid", 0),
                       "subject": x.get("subject", ""), "from": x.get("from") or {}, "until": float(v.get("until") or 0), "at": time.time()})
        mk["snooze"] = sz
    elif op == "unsnooze":
        mk["snooze"] = [s for s in mk.get("snooze", []) if s.get("mid") not in set(v.get("mids") or [])]
    elif op == "remind":
        rm = [r for r in mk.get("remind", []) if not (r.get("kind") == "remind" and r.get("mid") in {x.get("mid") for x in v.get("items") or []})]
        for x in v.get("items") or []:
            rm.append({"id": _nid(), "kind": "remind", "mid": x.get("mid", ""), "acct": x.get("acct", ""), "folder": x.get("folder", ""),
                       "uid": x.get("uid", 0), "subject": x.get("subject", ""), "from": x.get("from") or {}, "until": float(v.get("until") or 0),
                       "at": time.time()})
        mk["remind"] = rm
    elif op == "unremind":
        ids = set(v.get("ids") or [])
        mids = set(v.get("mids") or [])
        mk["remind"] = [r for r in mk.get("remind", []) if r.get("id") not in ids and r.get("mid") not in mids]


def _replied(rem: dict) -> bool:
    """Has anyone answered a sent message since? (any cached message in that thread that came later, not from me)"""
    try:
        a = _account(rem.get("acct", ""))
    except LookupError:
        return True
    me = {a["email"].lower()} | {i["email"].lower() for i in a.get("identities") or []}
    for p in _cdir(a["id"]).glob("h-*.json"):
        for r in _jload(p, []):
            if _when(r.get("date")) <= _when(rem.get("at")):
                continue
            if (r.get("from") or {}).get("email", "").lower() in me:
                continue
            if r.get("irt") == rem.get("mid") or r.get("thread") in (rem.get("thread"), rem.get("mid")):
                return True
    return False


def cmd_due() -> dict:
    now = time.time()
    look = _list("marks")                        # every minute: written only when something is over
    if not any(_when(x.get("until")) <= now and not x.get("told") or x.get("kind") == "noreply" for x in _mark(look, "snooze", []) + _mark(look, "remind", [])):
        return dict(_marks_out(look), woke=[], due=[], answered=[])
    with _marks_change() as mk:
        woke = [s for s in mk["snooze"] if _when(s.get("until")) <= now]
        mk["snooze"] = [s for s in mk["snooze"] if _when(s.get("until")) > now]
        due, keep, answered = [], [], []
        for r in mk["remind"]:
            if r.get("kind") == "noreply" and _replied(r):
                answered.append(r)
                continue
            keep.append(r)
            if _when(r.get("until")) <= now and not r.get("told"):
                r["told"] = now
                due.append(r)
        mk["remind"] = keep
    return dict(_marks_out(mk), woke=woke, due=due, answered=answered)


# ── background: check + IDLE ────────────────────────────────────────────────────────────────────
def cmd_check() -> dict:
    news, errors, unread = [], [], {}
    for a in _accounts():
        try:
            r = cmd_sync(a["id"], "INBOX")
            unread[a["id"]] = sum(1 for x in r["messages"] if not x["seen"])
            for x in r["arrived"]:
                if not x["seen"]:
                    news.append(dict(x, account=a["id"], email=a["email"]))
        except Exception as e:  # noqa: BLE001
            k, w = _err(e, "incoming mail")
            errors.append({"account": a["id"], "kind": k, "error": w, "store": getattr(e, "store", None)})
    return {"ok": True, "new": news, "errors": errors, "unread": sum(unread.values()), "byAccount": unread}


def _say(obj) -> None:
    if _NOTES:
        obj = dict(obj, notes=list(_NOTES))
        _NOTES.clear()
    sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def _buffered(m, sock) -> bool:
    rb = getattr(m, "_readbuf", None)
    if rb and any(rb):
        return True
    try:
        return bool(sock.pending())               # TLS: bytes already decrypted
    except AttributeError:
        return False


def cmd_idle(aid: str) -> int:
    """Stay connected to the Inbox; print {"event": "changed"} whenever the server says something changed.
    Reconnects by itself after a dropped connection (5 s, 15 s, 30 s, 1 min, 2 min, then every 5 min)."""
    backoff = [5, 15, 30, 60, 120, 300]
    fails = 0
    while True:
        try:
            a = _account(aid)
        except LookupError:
            _say({"event": "gone", "acct": aid})
            return 0
        except StoreError as e:                  # the list can not be read now: this is no reason to stop for good
            _say({"event": "offline", "acct": aid, "kind": "store", "error": str(e), "store": e.store, "retry": 60})
            time.sleep(60)
            continue
        m = None
        try:
            m = _imap(a)
            typ, data = m.select("INBOX", readonly=True)
            exists = int((data or [b"0"])[0] or 0)
            _say({"event": "online", "acct": aid, "push": "IDLE" in _caps(m)})
            fails = 0
            if "IDLE" not in _caps(m):
                while True:                               # no push on this server: ask every minute
                    time.sleep(60)
                    typ, data = m.noop()
                    n = m.untagged_responses.get("EXISTS")
                    if n and int(n[-1]) != exists:
                        exists = int(n[-1])
                        _say({"event": "changed", "acct": aid})
            sock = m.socket()
            while True:
                tag = m._new_tag()
                m.send(tag + b" IDLE\r\n")
                ln = m.readline()
                if not ln.startswith(b"+"):
                    raise imaplib.IMAP4.error("IDLE refused: %r" % ln[:60])
                t_end = time.monotonic() + 25 * 60          # servers drop IDLE after ~30 min: renew before
                changed = False
                while time.monotonic() < t_end:
                    if not _buffered(m, sock):
                        r, _, _ = select.select([sock], [], [], 30)
                        if not r:
                            continue
                    ln = m.readline()
                    if not ln:
                        raise EOFError("connection closed")
                    if re.search(rb"^\* \d+ (EXISTS|EXPUNGE|FETCH)|^\* BYE", ln):
                        if ln.startswith(b"* BYE"):
                            raise EOFError("server said bye")
                        changed = True
                        break
                m.send(b"DONE\r\n")
                while True:
                    ln = m.readline()
                    if not ln:
                        raise EOFError("connection closed")
                    if ln.startswith(tag):
                        break
                if changed:
                    _say({"event": "changed", "acct": aid})
        except Exception as e:  # noqa: BLE001
            k, w = _err(e, "incoming mail")
            wait = backoff[min(fails, len(backoff) - 1)]
            _say({"event": "offline", "acct": aid, "kind": k, "error": w, "store": getattr(e, "store", None), "retry": wait})
            fails += 1
            if m is not None:
                try:
                    m.shutdown()
                except Exception:  # noqa: BLE001
                    pass
            if k == "auth" and fails > 2:
                wait = 900
            time.sleep(wait)


# ── contacts, prefs ─────────────────────────────────────────────────────────────────────────────
def cmd_contacts() -> dict:
    seen = {}
    me = {a["email"].lower() for a in _accounts()}
    if CACHE.is_dir():
        for p in CACHE.glob("*/h-*.json"):
            for r in _jload(p, []):
                for x in [r.get("from") or {}] + (r.get("to") or []) + (r.get("cc") or []):
                    e = (x.get("email") or "").lower()
                    if e and e not in me and not re.search(r"no-?reply|donotreply|mailer-daemon|bounce", e):
                        c = seen.setdefault(e, {"email": x.get("email"), "name": x.get("name") or "", "n": 0})
                        c["n"] += 1
                        if not c["name"] and x.get("name"):
                            c["name"] = x["name"]
    try:
        known = _list("contacts")
    except StoreError as e:                      # the people in the mail on this computer are still there
        _tell(e.store)
        known = {}
    for e, x in known.items():
        if not isinstance(x, dict):
            continue
        c = seen.setdefault(e, {"email": x.get("email") or e, "name": x.get("name") or "", "n": 0})
        c["n"] += 3 * (_number(x.get("n")) or 1)                 # people you write to come first
        c["sent"] = True
        if not c["name"] and x.get("name"):
            c["name"] = x["name"]
    rows = sorted(seen.values(), key=lambda c: -c["n"])[:1500]
    return {"ok": True, "contacts": rows}


DEFAULT_PREFS = {"checkEvery": 5, "notify": True, "markRead": 1, "remote": "block", "threads": True,
                 # Q-039a2 (additive)
                 "notifyVip": False, "density": "comfortable", "previewLines": 2, "pane": "right", "undoSeconds": 10,
                 "push": True, "keep": 2000, "offline": 50, "compose": "rich", "spell": True, "spellLang": "en_US",
                 "quickReplies": ["Thanks!", "Sounds good.", "Got it, I'll get back to you soon."],
                 "blockAction": "junk", "muteArchive": False, "followDays": 3, "background": True, "badge": True,
                 "attachWarn": True, "threadOrder": "newest"}


def cmd_prefs() -> dict:
    dicts = set()
    for d in ("/usr/share/hunspell", "/usr/share/myspell/dicts", str(Path.home() / ".local/share/hunspell")):
        if os.path.isdir(d):
            dicts |= {f[:-4] for f in os.listdir(d) if f.endswith(".dic") and not f.startswith("hyph")}
    try:
        p = _prefs()
    except StoreError as e:                      # not the defaults: they would look like the person's own
        _tell(e.store)
        p = {}
    return {"ok": True, "prefs": p, "keyring": bool(_secret_tool()), "hunspell": bool(shutil.which("hunspell")), "dicts": sorted(dicts)}


def cmd_setprefs(blob: str) -> dict:
    v = json.loads(blob)
    with _safe.locked(_list_file("prefs")):
        p = dict(DEFAULT_PREFS, **(_change_list("prefs")[0] or {}))
        p.update({k: v[k] for k in v if k in DEFAULT_PREFS})
        _save(_list_file("prefs"), p)
    return {"ok": True, "prefs": {k: p[k] for k in DEFAULT_PREFS}}


def _long(s: str) -> str:
    """A letter as an argument, or "-": on STDIN. The system takes no argument over 128 KB, and a letter can be longer."""
    return sys.stdin.read() if s == "-" else s


def main() -> int:
    op = sys.argv[1] if len(sys.argv) > 1 else ""
    a = sys.argv[2:]
    try:
        if op == "presets":
            out({"ok": True, "presets": PRESETS, "keyring": bool(_secret_tool()),
                 "signin": {k: bool(v["client"]) for k, v in OAUTH_APPS.items()}})
        elif op == "detect" and a:
            out(cmd_detect(a[0]))
        elif op == "prefs":
            out(cmd_prefs())
        elif op == "setprefs" and a:
            out(cmd_setprefs(a[0]))
        elif op == "accounts":
            out(cmd_accounts(a[:1] == ["lists"]))
        elif op == "test" and a:
            r = cmd_test(a[0], _read_pw())
            r.pop("secret", None)
            out(r)
        elif op == "addaccount" and a:
            out(cmd_addaccount(a[0], _read_pw()))
        elif op == "editaccount" and len(a) >= 2:
            out(cmd_editaccount(a[0], a[1], _read_pw()))
        elif op == "reorder" and a:
            out(cmd_reorder(a[0]))
        elif op == "removeaccount" and a:
            out(cmd_removeaccount(a[0]))
        elif op == "oauthweb" and a:
            out(cmd_oauthweb(a[0]))
        elif op == "oauthstart" and a:
            out(cmd_oauthstart(a[0]))
        elif op == "oauthpoll" and len(a) >= 2:
            out(cmd_oauthpoll(a[0], a[1]))
        elif op == "folders" and a:
            out(cmd_folders(a[0]))
        elif op == "cachedfolders" and a:
            out(cmd_cachedfolders(a[0]))
        elif op == "mkfolder" and len(a) >= 2:
            out(cmd_mkfolder(a[0], a[1]))
        elif op == "renfolder" and len(a) >= 3:
            out(cmd_renfolder(a[0], a[1], a[2]))
        elif op == "rmfolder" and len(a) >= 2:
            out(cmd_rmfolder(a[0], a[1]))
        elif op == "sync" and len(a) >= 2:
            out(cmd_sync(a[0], a[1], int(a[2]) if len(a) > 2 else None))
        elif op == "list" and len(a) >= 2:
            out(cmd_list(a[0], a[1]))
        elif op == "runrules" and len(a) >= 2:
            out(cmd_runrules(a[0], a[1]))
        elif op == "body" and len(a) >= 3:
            out(cmd_body(a[0], a[1], a[2], a[3] if len(a) > 3 else "0"))
        elif op == "openeml" and a:
            out(cmd_openeml(a[0]))
        elif op == "prefetch" and len(a) >= 3:
            out(cmd_prefetch(a[0], a[1], a[2]))
        elif op == "flag" and len(a) >= 5:
            out(cmd_flag(a[0], a[1], a[2], a[3], a[4]))
        elif op == "flagall" and len(a) >= 4:
            out(cmd_flagall(a[0], a[1], a[2], a[3]))
        elif op == "move" and len(a) >= 4:
            out(cmd_move(a[0], a[1], a[2], a[3]))
        elif op == "unmove" and len(a) >= 4:
            out(cmd_unmove(a[0], a[1], a[2], a[3]))
        elif op == "trash" and len(a) >= 3:
            out(cmd_trash(a[0], a[1], a[2], "--forever" in a[3:]))
        elif op == "empty" and len(a) >= 2:
            out(cmd_empty(a[0], a[1]))
        elif op == "search" and len(a) >= 3:
            out(cmd_search(a[0], a[1], a[2]))
        elif op == "localsearch" and a:
            out(cmd_localsearch(a[0]))
        elif op == "att" and len(a) >= 5:
            out(cmd_att(a[0], a[1], a[2], a[3], a[4]))
        elif op == "saveeml" and len(a) >= 4:
            out(cmd_saveeml(a[0], a[1], a[2], a[3]))
        elif op == "unsub" and len(a) >= 3:
            out(cmd_unsub(a[0], a[1], a[2], a[3] if len(a) > 3 else "0"))
        elif op == "send" and len(a) >= 2:
            out(cmd_send(a[0], _long(a[1])))
        elif op == "queue" and len(a) >= 2:
            out(cmd_queue(a[0], _long(a[1])))
        elif op == "outbox":
            out(cmd_outbox())
        elif op == "unqueue" and a:
            out(cmd_unqueue(a[0]))
        elif op == "sendqueue":
            out(cmd_sendqueue())
        elif op == "drafts":
            out(cmd_drafts())
        elif op == "savedraft" and a:
            out(cmd_savedraft(_long(a[0])))
        elif op == "dropdraft" and a:
            out(cmd_dropdraft(a[0]))
        elif op == "fileinfo" and a:
            out(cmd_fileinfo(a[0]))
        elif op == "spell":
            out(cmd_spell(a[0] if a else "en_US", sys.stdin.read() if not sys.stdin.isatty() else ""))
        elif op == "addword" and a:
            out(cmd_addword(a[0]))
        elif op == "kv" and a:
            out(cmd_kv(a[0]))
        elif op == "setkv" and a:
            if len(a) == 1:
                if sys.stdin.isatty():
                    out({"ok": False, "error": "a list is needed"})
                    return 2
                out(cmd_setkv(a[0], sys.stdin.read()))
            else:
                blob = _long(a[1])
                before = _long(a[2]) if len(a) > 2 and a[1] != "-" else (a[2] if len(a) > 2 else "")
                out(cmd_setkv(a[0], blob, before))
        elif op == "marks":
            out(cmd_marks())
        elif op == "setmark" and a:
            out(cmd_setmark(a[0]))
        elif op == "due":
            out(cmd_due())
        elif op == "check":
            out(cmd_check())
        elif op == "idle" and a:
            return cmd_idle(a[0])
        elif op == "contacts":
            out(cmd_contacts())
        elif op == "pickatt":
            out(nyxus_pick.pick("open", title="Attach files", accept="Attach", multiple=True, filters=[("All files", ["*"])]))
        elif op == "pickimg":
            out(nyxus_pick.pick("open", title="Insert a picture", accept="Insert", multiple=True,
                                filters=[("Pictures", ["*.png", "*.jpg", "*.jpeg", "*.gif", "*.webp"])]))
        elif op == "pickeml":
            out(nyxus_pick.pick("open", title="Open a mail message", accept="Open", filters=[("Mail messages", ["*.eml"]), ("All files", ["*"])]))
        elif op == "picksave" and a:
            out(nyxus_pick.pick("save", title=a[1] if len(a) > 1 else "Save attachment", accept="Save", name=_safe_name(a[0]), directory=_save_dir()))
        else:
            out({"ok": False, "error": "unknown command"})
            return 2
    except StoreError as e:
        out({"ok": False, "kind": "store", "error": str(e), "store": e.store})
        return 1
    except LookupError as e:
        out({"ok": False, "error": str(e)})
        return 1
    except (imaplib.IMAP4.error, OSError, smtplib.SMTPException, ssl.SSLError, ValueError, EOFError) as e:
        if isinstance(e, ValueError) and not isinstance(e, json.JSONDecodeError):
            out({"ok": False, "kind": "input", "error": str(e)})
        else:
            k, w = _err(e, "mail")
            out({"ok": False, "kind": k, "error": w})
        return 1
    except Exception as e:  # noqa: BLE001
        out({"ok": False, "kind": "other", "error": "Something went wrong: %s" % e})
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
