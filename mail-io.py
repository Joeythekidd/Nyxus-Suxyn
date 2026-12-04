#!/usr/bin/env python3
"""Mail backend for Mail.qml (Q-039a, 2026-12-04): IMAP + SMTP with the standard library only.

Every command prints ONE JSON object. Nothing waits on a keyboard; every network step has a timeout.

Accounts
  presets                             the providers the setup sheet knows (servers, ports, help text)
  accounts                            the accounts (never the passwords)
  test <json>                         STDIN = password. Signs in to IMAP and SMTP with those settings
  addaccount <json>                   STDIN = password. Tests, then keeps the account; the password goes to
                                      the system keyring (secret-tool) when there is one, else to a 0600 file
  editaccount <id> <json>             name, signature, colour, check interval ... (STDIN = new password, optional)
  removeaccount <id>                  forgets the account, its password and its cached mail (the server is untouched)
Mail (one account / folder at a time; everything read is cached in ~/.cache/nyxus/mail, 0700)
  folders <acct>                      folder tree with special uses and unread counts (from the server)
  sync <acct> <folder> [n]            the newest n (default 300) message headers + flags -> cache
  list <acct> <folder>                the cached headers, newest first (instant, offline)
  body <acct> <folder> <uid> [remote 0|1]
                                      one message: plain text, safe rich text (scripts, forms and remote
                                      pictures removed unless remote=1), attachments, headers
  flag <acct> <folder> <uids> <+|-> <seen|flagged|answered>
  move <acct> <folder> <uids> <dest>  (MOVE, or COPY + delete when the server lacks MOVE)
  trash <acct> <folder> <uids>        to the account's Trash; in Trash itself: deleted for good
  search <acct> <folder> <query>      the server's own search (subject, from, to, body)
  att <acct> <folder> <uid> <n> <dest>
                                      one attachment written to dest ("-" = a private temp file to open)
  check                               new unread mail in every account's Inbox since the last check
  contacts                            addresses seen in cached mail, for To: completion
  prefs | setprefs <json>             check every n minutes, notify, mark read after n s, remote pictures, threads
Sending
  send <acct> <json>                  {to, cc, bcc, subject, text, inReplyTo, references, attachments[]}
                                      over SMTP; then a copy is put in Sent (except Gmail, which does it)
  drafts | savedraft <json> | dropdraft <id>
                                      local drafts (~/.local/state/nyxus/mail/drafts): never lost
Dialogs
  pickatt                             the Nyxus Open dialog for attachments
  picksave <name>                     the Nyxus Save dialog for an attachment
"""
from __future__ import annotations

import email
import email.header
import email.policy
import email.utils
import hashlib
import html as htmlmod
import imaplib
import json
import mimetypes
import os
import re
import shutil
import smtplib
import socket
import ssl
import subprocess
import sys
import tempfile
import time
from email.message import EmailMessage
from html.parser import HTMLParser
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nyxus_pick  # noqa: E402

CONF = Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config")) / "nyxus" / "mail"
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache")) / "nyxus" / "mail"
STATE = Path(os.environ.get("XDG_STATE_HOME") or (Path.home() / ".local" / "state")) / "nyxus" / "mail"
TIMEOUT = int(os.environ.get("NYXUS_MAIL_TIMEOUT") or 25)
LOCAL_HOSTS = ("localhost", "127.0.0.1", "::1")

PRESETS = [
    {"id": "gmail", "name": "Gmail", "domains": ["gmail.com", "googlemail.com"],
     "imap": ["imap.gmail.com", 993, "ssl"], "smtp": ["smtp.gmail.com", 465, "ssl"],
     "help": "Gmail needs an app password: Google Account → Security → 2-Step Verification → App passwords. "
             "Your normal Google password will not work here.", "url": "https://myaccount.google.com/apppasswords"},
    {"id": "outlook", "name": "Outlook / Hotmail", "domains": ["outlook.com", "hotmail.com", "live.com", "msn.com"],
     "imap": ["outlook.office365.com", 993, "ssl"], "smtp": ["smtp-mail.outlook.com", 587, "starttls"],
     "help": "Microsoft accounts need an app password (account.microsoft.com → Security → Advanced security options).",
     "url": "https://account.microsoft.com/security"},
    {"id": "icloud", "name": "iCloud Mail", "domains": ["icloud.com", "me.com", "mac.com"],
     "imap": ["imap.mail.me.com", 993, "ssl"], "smtp": ["smtp.mail.me.com", 587, "starttls"],
     "help": "iCloud needs an app-specific password (appleid.apple.com → Sign-In and Security).", "url": "https://appleid.apple.com"},
    {"id": "yahoo", "name": "Yahoo Mail", "domains": ["yahoo.com", "ymail.com"],
     "imap": ["imap.mail.yahoo.com", 993, "ssl"], "smtp": ["smtp.mail.yahoo.com", 465, "ssl"],
     "help": "Yahoo needs an app password (Account security → Generate app password).", "url": "https://login.yahoo.com/account/security"},
    {"id": "fastmail", "name": "Fastmail", "domains": ["fastmail.com", "fastmail.fm"],
     "imap": ["imap.fastmail.com", 993, "ssl"], "smtp": ["smtp.fastmail.com", 465, "ssl"],
     "help": "Fastmail needs an app password (Settings → Privacy & Security → Integrations).", "url": "https://www.fastmail.com/settings/security/devicekeys"},
    {"id": "proton", "name": "Proton Mail Bridge", "domains": ["proton.me", "protonmail.com", "pm.me"],
     "imap": ["127.0.0.1", 1143, "starttls"], "smtp": ["127.0.0.1", 1025, "starttls"],
     "help": "Proton Mail works through Proton Mail Bridge running on this computer. Use the password the Bridge shows.", "url": "https://proton.me/mail/bridge"},
    {"id": "other", "name": "Other (IMAP)", "domains": [], "imap": ["", 993, "ssl"], "smtp": ["", 465, "ssl"],
     "help": "Your mail provider's settings page lists the IMAP and SMTP servers.", "url": ""},
]


def out(obj) -> None:
    json.dump(obj, sys.stdout, ensure_ascii=False)


def _private_dir(p: Path) -> Path:
    p.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(p, 0o700)
    except OSError:
        pass
    return p


def _atomic(path: Path, data: bytes, mode: int = 0o600) -> None:
    _private_dir(path.parent)
    fd, tmp = tempfile.mkstemp(prefix="." + path.name + ".", dir=str(path.parent))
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


def _jsave(p: Path, v) -> None:
    _atomic(p, (json.dumps(v, ensure_ascii=False, indent=1) + "\n").encode("utf-8"))


# ── accounts and secrets ────────────────────────────────────────────────────────────────────────
def _accounts() -> list:
    return [a for a in _jload(CONF / "accounts.json", []) if isinstance(a, dict) and a.get("id")]


def _account(aid: str) -> dict:
    for a in _accounts():
        if a["id"] == aid:
            return a
    raise LookupError("That mail account is no longer set up.")


def _public(a: dict) -> dict:
    return {k: v for k, v in a.items() if k not in ("password",)}


def _secret_tool() -> str:
    return shutil.which("secret-tool") or ""


def _store_secret(aid: str, pw: str) -> str:
    st = _secret_tool()
    if st:
        try:
            r = subprocess.run([st, "store", "--label=Nyxus Mail " + aid, "service", "nyxus-mail", "account", aid],
                               input=pw, capture_output=True, text=True, timeout=15)
            if r.returncode == 0:
                _drop_file_secret(aid)
                return "keyring"
        except (OSError, subprocess.TimeoutExpired):
            pass
    s = _jload(CONF / "secrets.json", {})
    s[aid] = pw
    _jsave(CONF / "secrets.json", s)
    return "file"


def _drop_file_secret(aid: str) -> None:
    s = _jload(CONF / "secrets.json", {})
    if aid in s:
        del s[aid]
        _jsave(CONF / "secrets.json", s)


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
    return str(_jload(CONF / "secrets.json", {}).get(aid) or "")


def _forget_secret(aid: str) -> None:
    st = _secret_tool()
    if st:
        try:
            subprocess.run([st, "clear", "service", "nyxus-mail", "account", aid], capture_output=True, timeout=15,
                           stdin=subprocess.DEVNULL)
        except (OSError, subprocess.TimeoutExpired):
            pass
    _drop_file_secret(aid)


# ── connections ─────────────────────────────────────────────────────────────────────────────────
def _ctx(host: str) -> ssl.SSLContext:
    ctx = ssl.create_default_context()
    if host in LOCAL_HOSTS:          # a bridge on this computer (Proton) uses its own certificate
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
    return ctx


def _auth_failed(e: Exception) -> bool:
    """The server answered but said no to the email + password (as opposed to an unreachable server)."""
    s = str(e)
    low = s.lower()
    return ("authenticationfailed" in low or "auth" in low and ("fail" in low or "invalid" in low) or "535" in s
            or "credentials" in low or "login" in low and "fail" in low)


def _plain_net(e: Exception, what: str) -> str:
    s = str(e)
    low = s.lower()
    if isinstance(e, (socket.gaierror,)) or "name or service not known" in low or "temporary failure in name" in low:
        return "Couldn't find the %s server. Check the server name and your internet connection." % what
    if isinstance(e, (ConnectionRefusedError,)) or "refused" in low:
        return "The %s server refused the connection. Check the server and port." % what
    if isinstance(e, (socket.timeout, TimeoutError)) or "timed out" in low:
        return "The %s server didn't answer in time." % what
    if isinstance(e, ssl.SSLError) or "certificate" in low or "ssl" in low:
        return "A secure connection to the %s server couldn't be made (%s)." % (what, s[:80])
    if _auth_failed(e):
        return "The %s server didn't accept that email and password. Many providers need an app password." % what
    return "%s: %s" % (what.capitalize(), s[:160])


def _imap(a: dict, pw: str | None = None) -> imaplib.IMAP4:
    host, port, sec = a["imapHost"], int(a["imapPort"]), a.get("imapSec", "ssl")
    if sec == "none" and host not in LOCAL_HOSTS:
        raise ValueError("Mail without encryption is only allowed to this computer (a bridge). Choose SSL/TLS or STARTTLS.")
    if sec == "ssl":
        m = imaplib.IMAP4_SSL(host, port, ssl_context=_ctx(host), timeout=TIMEOUT)
    else:
        m = imaplib.IMAP4(host, port, timeout=TIMEOUT)
        if sec == "starttls":
            m.starttls(ssl_context=_ctx(host))
    m.login(a.get("user") or a["email"], pw if pw is not None else _secret(a["id"]))
    return m


def _smtp(a: dict, pw: str | None = None) -> smtplib.SMTP:
    host, port, sec = a["smtpHost"], int(a["smtpPort"]), a.get("smtpSec", "ssl")
    if sec == "none" and host not in LOCAL_HOSTS:
        raise ValueError("Sending without encryption is only allowed to this computer (a bridge). Choose SSL/TLS or STARTTLS.")
    if sec == "ssl":
        s = smtplib.SMTP_SSL(host, port, timeout=TIMEOUT, context=_ctx(host))
    else:
        s = smtplib.SMTP(host, port, timeout=TIMEOUT)
        s.ehlo()
        if sec == "starttls":
            s.starttls(context=_ctx(host))
            s.ehlo()
    s.login(a.get("user") or a["email"], pw if pw is not None else _secret(a["id"]))
    return s


def _q(name: str) -> str:
    """A folder name as an IMAP argument (quoted; modified UTF-7 for non-ASCII)."""
    return '"' + _utf7_enc(name).replace("\\", "\\\\").replace('"', '\\"') + '"'


def _utf7_enc(s: str) -> str:
    out, buf = [], ""

    def flush():
        nonlocal buf
        if buf:
            import base64
            b = base64.b64encode(buf.encode("utf-16-be")).decode().rstrip("=").replace("/", ",")
            out.append("&" + b + "-")
            buf = ""
    for ch in s:
        if 0x20 <= ord(ch) <= 0x7e:
            flush()
            out.append("&-" if ch == "&" else ch)
        else:
            buf += ch
    flush()
    return "".join(out)


def _utf7_dec(s: str) -> str:
    import base64
    out, i = [], 0
    while i < len(s):
        if s[i] == "&":
            j = s.find("-", i)
            if j == i + 1:
                out.append("&")
            else:
                b = s[i + 1:j].replace(",", "/")
                b += "=" * (-len(b) % 4)
                try:
                    out.append(base64.b64decode(b).decode("utf-16-be"))
                except Exception:  # noqa: BLE001
                    out.append(s[i:j + 1])
            i = j + 1
        else:
            out.append(s[i])
            i += 1
    return "".join(out)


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


SPECIAL = {"\\Inbox": "inbox", "\\Sent": "sent", "\\Drafts": "drafts", "\\Trash": "trash", "\\Junk": "junk",
           "\\Archive": "archive", "\\All": "all", "\\Flagged": "flagged"}
GUESS = {"sent": "sent", "sent items": "sent", "sent mail": "sent", "drafts": "drafts", "trash": "trash",
         "deleted items": "trash", "bin": "trash", "junk": "junk", "spam": "junk", "archive": "archive", "all mail": "all"}


def _folders(m: imaplib.IMAP4) -> list:
    typ, data = m.list()
    res = []
    for line in data or []:
        if not isinstance(line, bytes):
            continue
        f = _parse_list(line)
        if not f or "\\Noselect" in f["flags"] or "\\NonExistent" in f["flags"]:
            continue
        use = ""
        for fl in f["flags"]:
            if fl in SPECIAL:
                use = SPECIAL[fl]
        leaf = f["label"].split(f["delim"])[-1] if f["delim"] else f["label"]
        if not use:
            use = "inbox" if f["name"].upper() == "INBOX" else GUESS.get(leaf.lower(), "")
        res.append({"name": f["name"], "label": "Inbox" if f["name"].upper() == "INBOX" else leaf, "path": f["label"],
                    "delim": f["delim"] or "", "depth": f["label"].count(f["delim"]) if f["delim"] else 0, "use": use})
    order = {"inbox": 0, "drafts": 1, "sent": 2, "archive": 3, "all": 4, "flagged": 5, "junk": 6, "trash": 7}
    res.sort(key=lambda x: (order.get(x["use"], 50), x["path"].lower()))
    return res


def _status(m: imaplib.IMAP4, name: str) -> dict:
    try:
        typ, data = m.status(_q(name), "(MESSAGES UNSEEN UIDNEXT)")
        s = (data[0] or b"").decode(errors="replace")
        g = lambda k: int(re.search(k + r" (\d+)", s).group(1)) if re.search(k + r" (\d+)", s) else 0  # noqa: E731
        return {"total": g("MESSAGES"), "unread": g("UNSEEN"), "uidnext": g("UIDNEXT")}
    except Exception:  # noqa: BLE001
        return {"total": 0, "unread": 0, "uidnext": 0}


# ── cache ───────────────────────────────────────────────────────────────────────────────────────
def _fkey(folder: str) -> str:
    return hashlib.sha1(folder.encode()).hexdigest()[:16]


def _cdir(aid: str) -> Path:
    return _private_dir(CACHE / re.sub(r"[^\w.-]", "_", aid))


def _hdrs_path(aid: str, folder: str) -> Path:
    return _cdir(aid) / ("h-" + _fkey(folder) + ".json")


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


FETCH_HDR = "(UID FLAGS RFC822.SIZE INTERNALDATE BODY.PEEK[HEADER.FIELDS (FROM TO CC SUBJECT DATE MESSAGE-ID IN-REPLY-TO REFERENCES CONTENT-TYPE LIST-UNSUBSCRIBE)])"


def _parse_fetch(data: list) -> list:
    rows = []
    for part in data or []:
        if not isinstance(part, tuple) or len(part) < 2:
            continue
        meta = part[0].decode(errors="replace")
        um = re.search(r"UID (\d+)", meta)
        if not um:
            continue
        fm = re.search(r"FLAGS \(([^)]*)\)", meta)
        sm = re.search(r"RFC822\.SIZE (\d+)", meta)
        flags = fm.group(1).split() if fm else []
        h = email.message_from_bytes(part[1], policy=email.policy.compat32)
        frm = _addr_list(h.get("From", ""))
        date = h.get("Date", "")
        try:
            ts = email.utils.parsedate_to_datetime(date).timestamp() if date else 0
        except Exception:  # noqa: BLE001
            ts = 0
        ct = (h.get("Content-Type", "") or "").lower()
        refs = (h.get("References", "") or "").split()
        irt = (h.get("In-Reply-To", "") or "").strip()
        mid = (h.get("Message-ID", "") or "").strip()
        subj = _dec(h.get("Subject", "")).replace("\r", "").replace("\n", " ")
        rows.append({"uid": int(um.group(1)), "subject": subj, "from": frm[0] if frm else {"name": "", "email": ""},
                     "to": _addr_list(h.get("To", "")), "cc": _addr_list(h.get("Cc", "")), "date": ts,
                     "seen": "\\Seen" in flags, "flagged": "\\Flagged" in flags, "answered": "\\Answered" in flags,
                     "size": int(sm.group(1)) if sm else 0, "attach": "multipart/mixed" in ct, "mid": mid,
                     "thread": (refs[0] if refs else irt) or mid or ("s:" + _norm_subject(subj)),
                     "tsubj": _norm_subject(subj), "list": bool(h.get("List-Unsubscribe"))})
    return rows


# ── body → safe rich text ───────────────────────────────────────────────────────────────────────
class _Clean(HTMLParser):
    KEEP = {"p", "br", "div", "span", "b", "strong", "i", "em", "u", "s", "a", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol",
            "li", "blockquote", "pre", "code", "table", "tr", "td", "th", "thead", "tbody", "img", "hr", "center", "small", "big", "sub", "sup", "font"}
    DROP = {"script", "style", "head", "title", "iframe", "object", "embed", "form", "input", "button", "select", "textarea",
            "svg", "math", "noscript", "template", "video", "audio", "canvas", "link", "meta", "base"}
    VOID = {"br", "img", "hr"}

    def __init__(self, remote: bool, cids: dict, colours: bool):
        super().__init__(convert_charrefs=True)
        self.remote, self.cids, self.colours = remote, cids, colours
        self.out, self.skip, self.blocked, self.links = [], 0, 0, 0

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
            if re.match(r"^(https?:|mailto:)", href, re.I):
                keep.append('href="%s"' % htmlmod.escape(href, quote=True))
                self.links += 1
        if tag == "img":
            src = (a.get("src") or "").strip()
            alt = a.get("alt") or ""
            if src.lower().startswith("cid:") and src[4:].strip("<>") in self.cids:
                keep.append('src="file://%s"' % htmlmod.escape(self.cids[src[4:].strip("<>")], quote=True))
            elif re.match(r"^https?:", src, re.I) and self.remote:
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
            if a.get("color"):
                keep.append('color="%s"' % htmlmod.escape(a["color"], quote=True))
            if a.get("bgcolor") and tag in ("table", "tr", "td", "th"):
                keep.append('bgcolor="%s"' % htmlmod.escape(a["bgcolor"], quote=True))
            css = []
            for prop, val in re.findall(r"(?:^|;)\s*(color|background-color|font-weight|font-style|text-align)\s*:\s*([#\w%(),. -]{1,40})", a.get("style") or "", re.I):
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
        self.out.append("</%s>" % ("span" if tag == "font" else tag))

    def handle_data(self, data):
        if not self.skip:
            self.out.append(htmlmod.escape(data))


def clean_html(src: str, remote: bool = False, cids: dict | None = None, colours: bool = False) -> dict:
    p = _Clean(remote, cids or {}, colours)
    try:
        p.feed(src)
        p.close()
    except Exception:  # noqa: BLE001
        pass
    return {"html": "".join(p.out), "blocked": p.blocked, "links": p.links}


def text_to_html(t: str) -> str:
    esc = htmlmod.escape(t)
    esc = re.sub(r"(https?://[^\s<>&\"]+)", r'<a href="\1">\1</a>', esc)
    lines = []
    for ln in esc.split("\n"):
        q = len(re.match(r"^(&gt;\s?)*", ln).group(0).replace(" ", "")) // 4
        lines.append(('<span style="color:@@QUOTE@@">' + ln + "</span>") if q else ln)
    return "<div style=\"white-space:pre-wrap\">" + "<br>".join(lines) + "</div>"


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
        if disp == "attachment" or (fname and disp != "inline") or (fname and not ctype.startswith(("text/", "image/"))):
            payload = part.get_payload(decode=True) or b""
            atts.append({"n": n, "name": _dec(fname) or "attachment", "type": ctype, "size": len(payload)})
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
            atts.append({"n": n, "name": _dec(fname), "type": ctype, "size": len(payload)})
            n += 1
    if html_s:
        c = clean_html(html_s, remote, cids)
        c2 = clean_html(html_s, remote, cids, colours=True)
        rich, blocked, original = c["html"], c["blocked"], c2["html"]
        if not text:
            text = re.sub(r"\n{3,}", "\n\n", re.sub(r"<[^>]+>", "", htmlmod.unescape(re.sub(r"<br\s*/?>|</p>|</div>", "\n", html_s, flags=re.I)))).strip()
    else:
        rich, blocked, original = text_to_html(text), 0, ""
    frm = _addr_list(msg.get("From", ""))
    date = msg.get("Date", "")
    try:
        ts = email.utils.parsedate_to_datetime(date).timestamp() if date else 0
    except Exception:  # noqa: BLE001
        ts = 0
    return {"ok": True, "uid": int(uid), "subject": _dec(msg.get("Subject", "")), "from": frm[0] if frm else {"name": "", "email": ""},
            "to": _addr_list(msg.get("To", "")), "cc": _addr_list(msg.get("Cc", "")), "replyTo": _addr_list(msg.get("Reply-To", "")),
            "date": ts, "mid": (msg.get("Message-ID") or "").strip(), "references": (msg.get("References") or "").strip(),
            "text": text, "html": rich, "original": original, "hasHtml": bool(html_s), "blocked": blocked, "attachments": atts,
            "unsubscribe": (msg.get("List-Unsubscribe") or "").strip()[:400], "words": len((text or "").split())}


# ── commands ────────────────────────────────────────────────────────────────────────────────────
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
    return a


def _save_dir() -> str:
    """Where attachments are saved by default: the XDG download folder, else Downloads, else home."""
    for d in (os.environ.get("XDG_DOWNLOAD_DIR", ""), str(Path.home() / "Downloads")):
        if d and os.path.isdir(d):
            return d
    return str(Path.home())


def cmd_test(blob: str, pw: str) -> dict:
    a = _norm_account(json.loads(blob))
    if not re.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$", a["email"]):
        return {"ok": False, "step": "email", "error": "That doesn't look like an email address."}
    if not a["imapHost"] or not a["smtpHost"]:
        return {"ok": False, "step": "servers", "error": "Type the incoming (IMAP) and outgoing (SMTP) servers."}
    if not pw:
        return {"ok": False, "step": "password", "error": "Type the password (or app password)."}
    try:
        m = _imap(a, pw)
        fl = _folders(m)
        m.logout()
    except Exception as e:  # noqa: BLE001
        return {"ok": False, "step": "password" if _auth_failed(e) else "imap", "error": _plain_net(e, "incoming mail")}
    try:
        s = _smtp(a, pw)
        s.quit()
    except Exception as e:  # noqa: BLE001
        return {"ok": False, "step": "password" if _auth_failed(e) else "smtp", "error": _plain_net(e, "outgoing mail")}
    return {"ok": True, "folders": len(fl)}


def cmd_addaccount(blob: str, pw: str) -> dict:
    t = cmd_test(blob, pw)
    if not t["ok"]:
        return t
    a = _norm_account(json.loads(blob))
    accts = _accounts()
    if any(x["email"].lower() == a["email"].lower() for x in accts):
        return {"ok": False, "step": "email", "error": "%s is already set up." % a["email"]}
    a["id"] = re.sub(r"[^\w]", "-", a["email"].lower())[:40] + "-" + hashlib.sha1(str(time.time()).encode()).hexdigest()[:6]
    a.setdefault("signature", "")
    a.setdefault("colour", len(accts) % 6)
    a["provider"] = str(a.get("provider") or "other")
    where = _store_secret(a["id"], pw)
    a["secretIn"] = where
    accts.append(a)
    _jsave(CONF / "accounts.json", accts)
    return {"ok": True, "account": _public(a), "secretIn": where}


def cmd_editaccount(aid: str, blob: str, pw: str) -> dict:
    accts = _accounts()
    v = json.loads(blob or "{}")
    for a in accts:
        if a["id"] == aid:
            for k in ("name", "signature", "colour", "imapHost", "imapPort", "imapSec", "smtpHost", "smtpPort", "smtpSec", "user"):
                if k in v:
                    a[k] = v[k]
            a.update(_norm_account(a))
            if pw:
                t = cmd_test(json.dumps(a), pw)
                if not t["ok"]:
                    return t
                a["secretIn"] = _store_secret(aid, pw)
            _jsave(CONF / "accounts.json", accts)
            return {"ok": True, "account": _public(a)}
    return {"ok": False, "error": "That mail account is no longer set up."}


def cmd_removeaccount(aid: str) -> dict:
    accts = _accounts()
    keep = [a for a in accts if a["id"] != aid]
    if len(keep) == len(accts):
        return {"ok": False, "error": "That mail account is no longer set up."}
    _jsave(CONF / "accounts.json", keep)
    _forget_secret(aid)
    d = CACHE / re.sub(r"[^\w.-]", "_", aid)
    if d.is_dir() and CACHE in d.parents:
        shutil.rmtree(d)                     # the app's own cached copies; the mail stays on the server
    return {"ok": True}


def cmd_folders(aid: str) -> dict:
    a = _account(aid)
    m = _imap(a)
    try:
        fl = _folders(m)
        for f in fl:
            f.update(_status(m, f["name"]))
    finally:
        try:
            m.logout()
        except Exception:  # noqa: BLE001
            pass
    _jsave(_cdir(aid) / "folders.json", fl)
    return {"ok": True, "folders": fl}


def cmd_sync(aid: str, folder: str, n: int = 300) -> dict:
    a = _account(aid)
    m = _imap(a)
    try:
        typ, _ = m.select(_q(folder), readonly=True)
        if typ != "OK":
            return {"ok": False, "error": "The folder “%s” couldn't be opened." % folder}
        typ, data = m.uid("SEARCH", None, "ALL")
        uids = [int(x) for x in (data[0] or b"").split()] if typ == "OK" else []
        uids = sorted(uids)[-n:]
        rows = []
        if uids:
            typ, data = m.uid("FETCH", ",".join(str(u) for u in uids), FETCH_HDR)
            rows = _parse_fetch(data)
    finally:
        try:
            m.logout()
        except Exception:  # noqa: BLE001
            pass
    rows.sort(key=lambda r: (r["date"], r["uid"]), reverse=True)
    old = {r["uid"]: r for r in _jload(_hdrs_path(aid, folder), [])}
    for r in rows:
        o = old.get(r["uid"])
        if o and o.get("snippet"):
            r["snippet"] = o["snippet"]
    _jsave(_hdrs_path(aid, folder), rows)
    return {"ok": True, "messages": rows, "folder": folder, "at": time.time()}


def cmd_list(aid: str, folder: str) -> dict:
    rows = _jload(_hdrs_path(aid, folder), [])
    return {"ok": True, "messages": rows, "folder": folder, "cached": True}


def _fetch_raw(a: dict, folder: str, uid: str) -> bytes:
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
        try:
            m.logout()
        except Exception:  # noqa: BLE001
            pass
    if not raw:
        raise LookupError("That message is no longer on the server.")
    _atomic(bp, raw)
    return raw


def cmd_body(aid: str, folder: str, uid: str, remote: str = "0") -> dict:
    a = _account(aid)
    raw = _fetch_raw(a, folder, uid)
    r = _parse_body(raw, aid, folder, uid, remote == "1")
    # the list shows the first words of what has been read
    rows = _jload(_hdrs_path(aid, folder), [])
    snip = re.sub(r"\s+", " ", r["text"] or "")[:160]
    for row in rows:
        if row["uid"] == int(uid) and row.get("snippet") != snip:
            row["snippet"] = snip
            _jsave(_hdrs_path(aid, folder), rows)
            break
    r["folder"] = folder
    return r


FLAG = {"seen": "\\Seen", "flagged": "\\Flagged", "answered": "\\Answered"}


def _uidset(uids: str) -> str:
    return ",".join(str(int(u)) for u in str(uids).split(",") if u.strip())


def _update_cache(aid: str, folder: str, uids: list, fn) -> None:
    rows = _jload(_hdrs_path(aid, folder), [])
    s = set(uids)
    rows = [r for r in (fn(r) if r["uid"] in s else r for r in rows) if r is not None]
    _jsave(_hdrs_path(aid, folder), rows)


def cmd_flag(aid: str, folder: str, uids: str, sign: str, which: str) -> dict:
    a = _account(aid)
    us = _uidset(uids)
    m = _imap(a)
    try:
        m.select(_q(folder))
        typ, _ = m.uid("STORE", us, ("+" if sign == "+" else "-") + "FLAGS.SILENT", "(%s)" % FLAG[which])
    finally:
        try:
            m.logout()
        except Exception:  # noqa: BLE001
            pass
    if typ != "OK":
        return {"ok": False, "error": "The server didn't change that."}

    def upd(r):
        r[which] = sign == "+"
        return r
    _update_cache(aid, folder, [int(u) for u in us.split(",")], upd)
    return {"ok": True}


def _caps(m: imaplib.IMAP4) -> set:
    return {c.upper() for c in (m.capabilities or ())}


def _move(m: imaplib.IMAP4, us: str, dest: str) -> str:
    if "MOVE" in _caps(m):
        typ, data = m.uid("MOVE", us, _q(dest))
        return typ
    typ, _ = m.uid("COPY", us, _q(dest))
    if typ != "OK":
        return typ
    m.uid("STORE", us, "+FLAGS.SILENT", "(\\Deleted)")
    if "UIDPLUS" in _caps(m):
        m.uid("EXPUNGE", us)
    else:
        m.expunge()
    return "OK"


def cmd_move(aid: str, folder: str, uids: str, dest: str) -> dict:
    a = _account(aid)
    us = _uidset(uids)
    if dest == folder:
        return {"ok": True, "moved": 0}
    m = _imap(a)
    try:
        typ, _ = m.select(_q(folder))
        typ = _move(m, us, dest)
    finally:
        try:
            m.logout()
        except Exception:  # noqa: BLE001
            pass
    if typ != "OK":
        return {"ok": False, "error": "The server couldn't move that message."}
    _update_cache(aid, folder, [int(u) for u in us.split(",")], lambda r: None)
    return {"ok": True, "moved": len(us.split(","))}


def _use_folder(aid: str, use: str) -> str:
    for f in _jload(_cdir(aid) / "folders.json", []):
        if f.get("use") == use:
            return f["name"]
    return ""


def cmd_trash(aid: str, folder: str, uids: str) -> dict:
    trash = _use_folder(aid, "trash")
    if trash and trash != folder:
        r = cmd_move(aid, folder, uids, trash)
        r["to"] = trash
        return r
    a = _account(aid)
    us = _uidset(uids)
    m = _imap(a)
    try:
        m.select(_q(folder))
        m.uid("STORE", us, "+FLAGS.SILENT", "(\\Deleted)")
        if "UIDPLUS" in _caps(m):
            m.uid("EXPUNGE", us)
        else:
            m.expunge()
    finally:
        try:
            m.logout()
        except Exception:  # noqa: BLE001
            pass
    _update_cache(aid, folder, [int(u) for u in us.split(",")], lambda r: None)
    return {"ok": True, "forever": True}


def cmd_search(aid: str, folder: str, query: str) -> dict:
    a = _account(aid)
    q = query.replace("\\", "").replace('"', "")
    m = _imap(a)
    try:
        m.select(_q(folder), readonly=True)
        typ, data = m.uid("SEARCH", "CHARSET", "UTF-8", "OR", "OR", "SUBJECT", '"%s"' % q, "FROM", '"%s"' % q, "TEXT", '"%s"' % q)
        if typ != "OK":
            typ, data = m.uid("SEARCH", None, "TEXT", '"%s"' % q)
        uids = [int(x) for x in (data[0] or b"").split()] if typ == "OK" else []
        rows = []
        if uids:
            typ, data = m.uid("FETCH", ",".join(str(u) for u in uids[-300:]), FETCH_HDR)
            rows = _parse_fetch(data)
    finally:
        try:
            m.logout()
        except Exception:  # noqa: BLE001
            pass
    rows.sort(key=lambda r: (r["date"], r["uid"]), reverse=True)
    return {"ok": True, "messages": rows, "query": query}


def cmd_att(aid: str, folder: str, uid: str, n: str, dest: str) -> dict:
    a = _account(aid)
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
        is_att = disp == "attachment" or (fname and disp != "inline") or (fname and not ctype.startswith(("text/", "image/")))
        is_cid = cid and ctype.startswith("image/") and not is_att
        if not (is_att or is_cid or (fname and ctype not in ("text/plain", "text/html"))):
            continue
        if i == int(n):
            data = part.get_payload(decode=True) or b""
            name = os.path.basename(_dec(fname) or "attachment").replace("/", "_") or "attachment"
            if dest == "-":
                d = _private_dir(CACHE / "open")
                p = d / name
            else:
                p = Path(dest)
                if p.is_dir():
                    p = p / name
            _atomic(p, data, 0o600 if dest == "-" else 0o644)
            return {"ok": True, "path": str(p), "name": name, "size": len(data)}
        i += 1
    return {"ok": False, "error": "That attachment is no longer in the message."}


def _addrs(v) -> list:
    if isinstance(v, list):
        v = ", ".join(v)
    return [e for _, e in email.utils.getaddresses([v or ""]) if e]


def build_message(a: dict, d: dict) -> EmailMessage:
    msg = EmailMessage()
    msg["From"] = email.utils.formataddr((a.get("name") or "", a["email"]))
    if d.get("to"):
        msg["To"] = d["to"]
    if d.get("cc"):
        msg["Cc"] = d["cc"]
    msg["Subject"] = d.get("subject") or ""
    msg["Date"] = email.utils.formatdate(localtime=True)
    msg["Message-ID"] = email.utils.make_msgid(domain=a["email"].split("@")[-1])
    if d.get("inReplyTo"):
        msg["In-Reply-To"] = d["inReplyTo"]
        msg["References"] = ((d.get("references") or "") + " " + d["inReplyTo"]).strip()
    msg["User-Agent"] = "Nyxus Mail"
    msg.set_content(d.get("text") or "")
    for p in d.get("attachments") or []:
        path = Path(p)
        data = path.read_bytes()
        ctype, _ = mimetypes.guess_type(path.name)
        maj, sub = (ctype or "application/octet-stream").split("/", 1)
        msg.add_attachment(data, maintype=maj, subtype=sub, filename=path.name)
    return msg


def cmd_send(aid: str, blob: str) -> dict:
    a = _account(aid)
    d = json.loads(blob)
    rcpts = _addrs(d.get("to")) + _addrs(d.get("cc")) + _addrs(d.get("bcc"))
    if not rcpts:
        return {"ok": False, "error": "Add at least one address to send to."}
    bad = [r for r in rcpts if not re.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$", r) and not r.endswith("@localhost")]
    if bad:
        return {"ok": False, "error": "“%s” isn't an email address." % bad[0]}
    for p in d.get("attachments") or []:
        if not Path(p).is_file():
            return {"ok": False, "error": "The attachment “%s” is no longer there." % os.path.basename(p)}
    try:
        msg = build_message(a, d)
    except OSError as e:
        return {"ok": False, "error": "An attachment couldn't be read: %s" % e}
    try:
        s = _smtp(a)
        try:
            s.send_message(msg, from_addr=a["email"], to_addrs=rcpts)
        finally:
            try:
                s.quit()
            except Exception:  # noqa: BLE001
                pass
    except Exception as e:  # noqa: BLE001
        return {"ok": False, "error": _plain_net(e, "outgoing mail")}
    saved = ""
    if a.get("provider") != "gmail":
        sent = _use_folder(aid, "sent")
        if sent:
            try:
                m = _imap(a)
                m.append(_q(sent), "(\\Seen)", imaplib.Time2Internaldate(time.time()), msg.as_bytes())
                m.logout()
                saved = sent
            except Exception:  # noqa: BLE001
                saved = ""
    if d.get("replyTo") and d.get("replyFolder"):
        try:
            cmd_flag(aid, d["replyFolder"], str(d["replyTo"]), "+", "answered")
        except Exception:  # noqa: BLE001
            pass
    if d.get("draft"):
        cmd_dropdraft(str(d["draft"]))
    return {"ok": True, "to": rcpts, "savedIn": saved, "mid": msg["Message-ID"]}


def cmd_drafts() -> dict:
    d = STATE / "drafts"
    rows = []
    if d.is_dir():
        for p in sorted(d.glob("*.json"), key=lambda q: q.stat().st_mtime, reverse=True):
            v = _jload(p, {})
            if v:
                v["id"] = p.stem
                v["mtime"] = p.stat().st_mtime
                rows.append(v)
    return {"ok": True, "drafts": rows}


def cmd_savedraft(blob: str) -> dict:
    v = json.loads(blob)
    i = re.sub(r"[^\w-]", "", str(v.get("id") or "")) or ("d" + hashlib.sha1(str(time.time()).encode()).hexdigest()[:10])
    v["id"] = i
    _jsave(_private_dir(STATE / "drafts") / (i + ".json"), v)
    return {"ok": True, "id": i, "at": time.time()}


def cmd_dropdraft(i: str) -> dict:
    p = STATE / "drafts" / (re.sub(r"[^\w-]", "", i) + ".json")
    if p.exists():
        p.unlink()
    return {"ok": True}


def cmd_check() -> dict:
    seen = _jload(STATE / "seen.json", {})
    news, total = [], 0
    for a in _accounts():
        try:
            m = _imap(a)
            try:
                m.select("INBOX", readonly=True)
                typ, data = m.uid("SEARCH", None, "UNSEEN")
                uids = [int(x) for x in (data[0] or b"").split()] if typ == "OK" else []
                total += len(uids)
                last = int(seen.get(a["id"], 0))
                fresh = [u for u in uids if u > last]
                if fresh:
                    typ, data = m.uid("FETCH", ",".join(str(u) for u in fresh[-5:]), FETCH_HDR)
                    for r in _parse_fetch(data):
                        news.append({"account": a["id"], "email": a["email"], "from": r["from"], "subject": r["subject"], "uid": r["uid"]})
                if uids:
                    seen[a["id"]] = max(uids + [last])
            finally:
                m.logout()
        except Exception as e:  # noqa: BLE001
            news.append({"account": a["id"], "error": _plain_net(e, "incoming mail")})
    _jsave(STATE / "seen.json", seen)
    return {"ok": True, "new": [n for n in news if "error" not in n], "errors": [n for n in news if "error" in n], "unread": total}


def cmd_contacts() -> dict:
    seen = {}
    if CACHE.is_dir():
        for p in CACHE.glob("*/h-*.json"):
            for r in _jload(p, []):
                for x in [r.get("from") or {}] + (r.get("to") or []) + (r.get("cc") or []):
                    e = (x.get("email") or "").lower()
                    if e and "noreply" not in e and "no-reply" not in e:
                        c = seen.setdefault(e, {"email": x.get("email"), "name": x.get("name") or "", "n": 0})
                        c["n"] += 1
                        if not c["name"] and x.get("name"):
                            c["name"] = x["name"]
    rows = sorted(seen.values(), key=lambda c: -c["n"])[:500]
    return {"ok": True, "contacts": rows}


DEFAULT_PREFS = {"checkEvery": 5, "notify": True, "markRead": 1, "remote": "block", "threads": True}


def cmd_prefs() -> dict:
    p = dict(DEFAULT_PREFS)
    p.update({k: v for k, v in _jload(CONF / "prefs.json", {}).items() if k in DEFAULT_PREFS})
    return {"ok": True, "prefs": p, "keyring": bool(_secret_tool())}


def cmd_setprefs(blob: str) -> dict:
    v = json.loads(blob)
    p = cmd_prefs()["prefs"]
    p.update({k: v[k] for k in v if k in DEFAULT_PREFS})
    _jsave(CONF / "prefs.json", p)
    return {"ok": True, "prefs": p}


def main() -> int:
    op = sys.argv[1] if len(sys.argv) > 1 else ""
    a = sys.argv[2:]
    try:
        if op == "presets":
            out({"ok": True, "presets": PRESETS, "keyring": bool(_secret_tool())})
        elif op == "prefs":
            out(cmd_prefs())
        elif op == "setprefs" and a:
            out(cmd_setprefs(a[0]))
        elif op == "accounts":
            out({"ok": True, "accounts": [_public(x) for x in _accounts()]})
        elif op == "test" and a:
            out(cmd_test(a[0], _read_pw()))
        elif op == "addaccount" and a:
            out(cmd_addaccount(a[0], _read_pw()))
        elif op == "editaccount" and len(a) >= 2:
            out(cmd_editaccount(a[0], a[1], _read_pw()))
        elif op == "removeaccount" and a:
            out(cmd_removeaccount(a[0]))
        elif op == "folders" and a:
            out(cmd_folders(a[0]))
        elif op == "sync" and len(a) >= 2:
            out(cmd_sync(a[0], a[1], int(a[2]) if len(a) > 2 else 300))
        elif op == "list" and len(a) >= 2:
            out(cmd_list(a[0], a[1]))
        elif op == "body" and len(a) >= 3:
            out(cmd_body(a[0], a[1], a[2], a[3] if len(a) > 3 else "0"))
        elif op == "flag" and len(a) >= 5:
            out(cmd_flag(a[0], a[1], a[2], a[3], a[4]))
        elif op == "move" and len(a) >= 4:
            out(cmd_move(a[0], a[1], a[2], a[3]))
        elif op == "trash" and len(a) >= 3:
            out(cmd_trash(a[0], a[1], a[2]))
        elif op == "search" and len(a) >= 3:
            out(cmd_search(a[0], a[1], a[2]))
        elif op == "att" and len(a) >= 5:
            out(cmd_att(a[0], a[1], a[2], a[3], a[4]))
        elif op == "send" and len(a) >= 2:
            out(cmd_send(a[0], a[1]))
        elif op == "drafts":
            out(cmd_drafts())
        elif op == "savedraft" and a:
            out(cmd_savedraft(a[0]))
        elif op == "dropdraft" and a:
            out(cmd_dropdraft(a[0]))
        elif op == "check":
            out(cmd_check())
        elif op == "contacts":
            out(cmd_contacts())
        elif op == "pickatt":
            out(nyxus_pick.pick("open", title="Attach files", accept="Attach", multiple=True, filters=[("All files", ["*"])]))
        elif op == "picksave" and a:
            out(nyxus_pick.pick("save", title="Save attachment", accept="Save", name=a[0], directory=_save_dir()))
        else:
            out({"ok": False, "error": "unknown command"})
            return 2
    except LookupError as e:
        out({"ok": False, "error": str(e)})
        return 1
    except (imaplib.IMAP4.error, OSError, smtplib.SMTPException, ssl.SSLError, ValueError) as e:
        out({"ok": False, "error": _plain_net(e, "mail") if not isinstance(e, ValueError) else str(e)})
        return 1
    except Exception as e:  # noqa: BLE001
        out({"ok": False, "error": "Something went wrong: %s" % e})
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
