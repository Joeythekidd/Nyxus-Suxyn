#!/usr/bin/env python3
"""recovery-io.py — the reader/writer behind Settings > Recovery (never root).

    points                 restore points of the root and home snapper configs, newest first
    settings-archive       tar.gz of ~/.config/nyxus into ~/.local/state/nyxus/recovery/ (prints the path)
    settings-archives      the archives made so far, newest first
    settings-restore FILE  put an archive made by settings-archive back over ~/.config/nyxus
    crashes                the crash digests nyxus-crashd wrote (~/.cache/nyxus/crashes), newest first
    crash-text FILE        one digest as plain text (what "Copy report" copies)
    boot-state             is a recovery boot entry present, and is one already queued (read-only)
    session-save JSON      write ~/.local/state/nyxus/session.json (the Nyxus windows open right now,
                           and where each one is: {"open":[ids], "where":{id: page/folder/file}})
    session-check          after a non-clean shell exit (supervisor's shell-exit.json): what was open,
                           where, and "quick" when that shell had run under a minute (never auto-reopen)
    crash-report FILE|last one readable report: the crash digest, the coredump's stack (coredumpctl info),
                           the logs around the crash time, the shell log, the system; saved as
                           report-*.txt next to the digests. Local only; home path, user and host masked.
    safe-next on|off|state the one-time "start in safe mode at the next sign-in" flag (nyxus-session-start
                           uses it up) and how the last safe sign-in was chosen
    reset-preview          Reset this PC (keep my files): every category, the files it would touch, what stays
    reset-apply IDS        move those files into one reset bundle (~/.local/state/nyxus/recovery/reset-*)
                           with a manifest; settings.json is COPIED (the shell resets it in-process)
    reset-undo BUNDLE      put a reset bundle back (anything written since is kept inside the bundle)
    reset-list             the reset bundles, newest first

Rules: never writes outside the user's home; never deletes (an archive stays until the person removes
it; a restore overwrites files from the archive and leaves every other file alone); every verb prints
one JSON object. Everything privileged is done by pkexec + the shipped helpers, from the page.
Test hooks (env): NYXUS_SNAP_DIR, NYXUS_SNAP_HOME_DIR, NYXUS_CRASH_DIR, NYXUS_GRUB_CFG,
NYXUS_HYPR_CONF_DIR, NYXUS_COREDUMPCTL, NYXUS_JOURNALCTL.
"""
from __future__ import annotations

import errno
import html
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import time
import unicodedata
from datetime import datetime, timezone
from pathlib import Path

HOME = Path(os.environ.get("HOME") or str(Path.home()))
CONF = HOME / ".config" / "nyxus"
STATE = HOME / ".local" / "state" / "nyxus"
ARCH = STATE / "recovery"
CRASH = Path(os.environ.get("NYXUS_CRASH_DIR") or (HOME / ".cache" / "nyxus" / "crashes"))


def out(obj) -> int:
    json.dump(obj, sys.stdout)
    sys.stdout.write("\n")
    return 0


def xml_field(text: str, tag: str) -> str:
    m = re.search(r"<%s>(.*?)</%s>" % (tag, tag), text, re.S)
    if not m:
        return ""
    return (m.group(1).strip().replace("&lt;", "<").replace("&gt;", ">")
            .replace("&quot;", '"').replace("&apos;", "'").replace("&amp;", "&"))


def classify(kind: str, desc: str, cleanup: str) -> tuple[str, str]:
    """(code, plain words) for what made a restore point."""
    d = desc.lower()
    if kind in ("pre", "post") or "pacman" in d or "autoupdate" in d or "nyxus-update" in d:
        return "update", "System update"
    if cleanup == "timeline" or d == "timeline":
        return "auto", "Automatic (hourly)"
    if d.startswith("before") or d.startswith("pre-") or d.startswith("pre ") or "nyxus-undo" in d or "safety" in d:
        return "before", "Before a change"
    return "manual", "Made by you"


def read_config(root: Path, config: str) -> dict:
    snaps = []
    try:
        names = os.listdir(root)
    except OSError as e:
        return {"config": config, "readable": False, "error": e.strerror or str(e), "points": []}
    for n in names:
        if not n.isdigit():
            continue
        try:
            text = (root / n / "info.xml").read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        raw = xml_field(text, "date")
        local, ts = raw, 0
        try:
            dt = datetime.strptime(raw, "%Y-%m-%d %H:%M:%S").replace(tzinfo=timezone.utc)
            local = dt.astimezone().strftime("%Y-%m-%d %H:%M")
            ts = int(dt.timestamp())
        except ValueError:
            pass
        kind = xml_field(text, "type") or "single"
        desc = xml_field(text, "description")
        cleanup = xml_field(text, "cleanup")
        code, label = classify(kind, desc, cleanup)
        pre = xml_field(text, "pre_num")
        snaps.append({"config": config, "num": int(n), "type": kind, "date": local, "ts": ts,
                      "description": desc, "cleanup": cleanup, "kind": code, "label": label,
                      "pre": int(pre) if pre.isdigit() else 0})
    snaps.sort(key=lambda s: s["num"], reverse=True)
    return {"config": config, "readable": True, "error": "", "points": snaps}


def cmd_points(_a) -> int:
    root = read_config(Path(os.environ.get("NYXUS_SNAP_DIR") or "/.snapshots"), "root")
    home = read_config(Path(os.environ.get("NYXUS_SNAP_HOME_DIR") or "/home/.snapshots"), "home")
    # an update is a pre/post pair: show it once, as the post (the finished update), keeping the pre number
    posts = {p["pre"]: p for p in root["points"] if p["type"] == "post" and p["pre"]}
    shown = []
    for p in root["points"]:
        if p["type"] == "pre" and p["num"] in posts:
            continue
        shown.append(p)
    root["points"] = shown
    latest = max([p["num"] for p in read_config(Path(os.environ.get("NYXUS_SNAP_DIR") or "/.snapshots"), "root")["points"]] or [0])
    return out({"ok": True, "latest": latest, "root": root, "home": home})


def cmd_settings_archive(_a) -> int:
    if not CONF.is_dir():
        return out({"ok": False, "error": "There is no settings folder yet."})
    ARCH.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    path = ARCH / ("nyxus-settings-%s.tar.gz" % stamp)
    n = 0
    try:
        with tarfile.open(path, "w:gz") as tf:
            for f in sorted(CONF.rglob("*")):
                if f.is_file() and not f.is_symlink() and f.stat().st_size < 64 * 1024 * 1024:
                    tf.add(f, arcname=str(f.relative_to(CONF)))
                    n += 1
        with tarfile.open(path) as tf:      # read it back before anyone relies on it
            if len(tf.getmembers()) != n:
                raise OSError("archive read-back differs")
    except (OSError, tarfile.TarError) as e:
        return out({"ok": False, "error": str(e)})
    return out({"ok": True, "path": str(path), "files": n})


def cmd_settings_archives(_a) -> int:
    items = []
    try:
        for f in sorted(ARCH.glob("nyxus-settings-*.tar.gz"), reverse=True):
            st = f.stat()
            items.append({"path": str(f), "name": f.name, "bytes": st.st_size,
                          "when": time.strftime("%Y-%m-%d %H:%M", time.localtime(st.st_mtime))})
    except OSError:
        pass
    return out({"ok": True, "archives": items})


def cmd_settings_restore(a) -> int:
    if not a:
        return out({"ok": False, "error": "no archive given"})
    f = Path(a[0]).resolve()
    if f.parent != ARCH.resolve() or not f.name.startswith("nyxus-settings-"):
        return out({"ok": False, "error": "that is not one of the settings archives made here"})
    n = 0
    try:
        with tarfile.open(f) as tf:
            for m in tf.getmembers():
                dest = (CONF / m.name).resolve()
                if not m.isfile() or CONF.resolve() not in dest.parents:
                    continue
                dest.parent.mkdir(parents=True, exist_ok=True)
                src = tf.extractfile(m)
                if src is None:
                    continue
                tmp = dest.with_name(dest.name + ".recovery-tmp")
                tmp.write_bytes(src.read())
                os.replace(tmp, dest)
                n += 1
    except (OSError, tarfile.TarError) as e:
        return out({"ok": False, "error": str(e)})
    return out({"ok": True, "files": n})


def cmd_crashes(_a) -> int:
    items = []
    try:
        names = sorted(CRASH.glob("*.json"), reverse=True)
    except OSError:
        names = []
    for f in names[:200]:
        raw = ""
        try:
            raw = f.read_text(encoding="utf-8", errors="replace")
        except OSError:
            pass
        try:
            d = json.loads(raw)
        except ValueError:
            d = {}
        if not isinstance(d, dict):
            d = {}
        if not d:           # the older digests are the plain-text report itself
            for key, tag in (("comm", "Program"), ("signal", "Signal"), ("pid", "Process ID")):
                m = re.search(r"^%s\s*:\s*(.+)$" % tag, raw, re.M)
                if m:
                    d[key] = m.group(1).strip()
        when = ""
        try:
            ts = float(d.get("timestamp") or 0)
            if ts > 1e14:
                ts /= 1e6
            elif ts > 1e11:
                ts /= 1e3
            when = datetime.fromtimestamp(ts).strftime("%Y-%m-%d %H:%M") if ts else ""
        except (ValueError, OSError, OverflowError, TypeError):
            when = ""
        if not when:
            m = re.match(r"(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})", f.name)
            when = "%s-%s-%s %s:%s" % m.groups() if m else ""
        comm = str(d.get("comm") or d.get("exe") or re.sub(r"^\d{8}-\d{6}-", "", f.stem))
        items.append({"path": str(f), "name": f.name, "app": os.path.basename(comm) or comm,
                      "when": when, "signal": str(d.get("signal") or d.get("sig") or ""),
                      "pid": str(d.get("pid") or "")})
    return out({"ok": True, "dir": str(CRASH), "crashes": items})


def cmd_crash_text(a) -> int:
    if not a:
        return out({"ok": False, "error": "no file"})
    f = Path(a[0]).resolve()
    if f.parent != CRASH.resolve():
        return out({"ok": False, "error": "not a crash digest"})
    try:
        raw = f.read_text(encoding="utf-8", errors="replace")
    except OSError as e:
        return out({"ok": False, "error": str(e)})
    try:
        d = json.loads(raw)
    except ValueError:
        return out({"ok": True, "text": _mask(raw)})
    lines = ["Nyxus crash report", "file: " + f.name, ""]
    if isinstance(d, dict):
        for k, v in d.items():
            if isinstance(v, (list, dict)):
                v = json.dumps(v, indent=1, ensure_ascii=False)     # an accented name stays readable to the mask
            lines.append("%s: %s" % (k, v))
    return out({"ok": True, "text": _mask("\n".join(lines))})


def cmd_boot_state(_a) -> int:
    cfg = Path(os.environ.get("NYXUS_GRUB_CFG") or "/boot/grub/grub.cfg")
    try:
        text = cfg.read_text(encoding="utf-8", errors="replace")
    except OSError as e:
        return out({"ok": True, "readable": False, "entry": False, "error": e.strerror or str(e)})
    return out({"ok": True, "readable": True, "entry": "nyxus-recovery" in text or "(recovery)" in text})


SESSION = STATE / "session.json"
EXIT_REC = STATE / "shell-exit.json"
HANDLED = STATE / "crash-handled"
CLEAN_RC = (0, 130, 143)           # 143 = SIGTERM from nyxus-shell-restart, 130 = SIGINT: deliberate


def _json(path: Path):
    try:
        v = json.loads(path.read_text(encoding="utf-8"))
        return v if isinstance(v, dict) else {}
    except (OSError, ValueError):
        return {}


def clean_where(raw, apps) -> dict:
    """Only the open apps, only short one-line strings (a page key, a folder, a file path)."""
    w = {}
    if isinstance(raw, dict):
        for k, v in raw.items():
            k, v = str(k), str(v if v is not None else "")
            if k in apps and v and len(v) <= 2048 and "\n" not in v and "\x00" not in v:
                w[k] = v
    return w


QUICK_S = 60                       # a shell that died this soon after starting is not auto-reopened


def cmd_session_save(a) -> int:
    try:
        d = json.loads(a[0]) if a else {}
        apps = [str(x) for x in d.get("open", []) if re.fullmatch(r"[A-Za-z0-9_-]{1,32}", str(x))]
        where = clean_where(d.get("where"), apps)
        STATE.mkdir(parents=True, exist_ok=True)
        tmp = SESSION.with_name("session.json.tmp")
        fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)   # paths of open files: owner only
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(json.dumps({"written": int(time.time()), "open": apps, "where": where}))
        os.replace(tmp, SESSION)
    except (OSError, ValueError, AttributeError) as e:
        return out({"ok": False, "error": str(e)})
    return out({"ok": True, "open": apps, "where": where})


def cmd_session_check(_a) -> int:
    ex, prev = _json(EXIT_REC), _json(SESSION)
    try:
        handled = int(HANDLED.read_text().strip() or 0)
    except (OSError, ValueError):
        handled = 0
    at = int(ex.get("at") or 0)
    rc = ex.get("rc")
    res = {"ok": True, "crash": False, "rc": rc, "apps": [], "where": {}, "quick": False}
    if at and at > handled:
        try:                       # one decision per exit record, whatever it was
            STATE.mkdir(parents=True, exist_ok=True)
            HANDLED.write_text(str(at))
        except OSError:
            pass
        apps = [str(x) for x in prev.get("open", [])]
        recent = (time.time() - at) < 900
        if isinstance(rc, int) and rc not in CLEAN_RC and apps and recent:
            ran = ex.get("ran")
            quick = isinstance(ran, int) and 0 <= ran < QUICK_S
            res.update({"crash": True, "apps": apps, "where": clean_where(prev.get("where"), apps), "quick": quick})
    return out(res)


# ── Q-035 · crash report: one readable, local report ─────────────────────────────────────────────────
_W = "A-Za-z0-9_"
# a token may start right after a word character when that character ends an escape: %XX (also the %25 of a
# double-encoded "%"), \xHH (systemd unit names), \uHHHH (JSON)
_LB = r"(?:(?<![%s])|(?<=%%[0-9A-Fa-f]{2})|(?<=\\x[0-9A-Fa-f]{2})|(?<=\\u[0-9A-Fa-f]{4}))" % _W
# ... and the escape just before a token is never eaten by the whole-word widening
_PRE = r"(?P<pre>(?<=%)[0-9A-Fa-f]{2}|(?<=\\)x[0-9A-Fa-f]{2}|(?<=\\)u[0-9A-Fa-f]{4})?"
_HIDDEN = "<hidden>"
_SYSTEMD_TLD = {"service", "socket", "target", "mount", "automount", "scope", "slice", "timer", "path",
                "device", "swap", "busname"}


def _fold(s: str) -> str:
    """Lower case, accents off (NFKD without the combining marks): how a name is compared."""
    return "".join(c for c in unicodedata.normalize("NFKD", s) if not unicodedata.combining(c)).lower()


def _enc(tok: str) -> str:
    """A regex for TOK as it may appear in a log, one alternative set per character: as is (any case: the
    regex is used with IGNORECASE), decomposed (NFD), without its accent, %-encoded from its UTF-8 bytes
    (once or twice) or from its Latin-1 byte, as a \\xHH run (systemd escapes) or a \\uHHHH escape (JSON),
    and '/' also as a JSON-escaped slash."""
    parts = []
    for ch in unicodedata.normalize("NFC", tok):
        alts = set()
        for c in {ch, ch.lower(), ch.upper()}:
            if len(c) != 1:                                   # 'ß'.upper() == 'SS'
                continue
            alts.add(re.escape(c))
            d = unicodedata.normalize("NFD", c)
            if d != c:
                alts.add(re.escape(d))
                alts.add("".join("%%%02X" % x for x in d.encode("utf-8")))       # decomposed, then %-encoded
                base = "".join(x for x in d if not unicodedata.combining(x))
                if base:
                    alts.add(re.escape(base))
            b = c.encode("utf-8")
            alts.add("".join("%%%02X" % x for x in b))
            alts.add("".join("%%25%02X" % x for x in b))
            alts.add("".join(r"\\{1,4}x%02x" % x for x in b))     # \x2d, also JSON-escaped again (up to 3 times)
            alts.add("".join(r"\\{1,4}%03o" % x for x in b))      # \303\253: git quotePath, g_strescape, C escapes
            alts.add("&#0*%d;" % ord(c))                          # HTML numeric references
            alts.add("&#x0*%x;" % ord(c))
            if ord(c) < 0x10000:
                alts.add(r"\\{1,4}u%04x" % ord(c))
            try:
                l1 = c.encode("latin-1")
                if l1 != b:
                    alts.add("%%%02X" % l1[0])
            except UnicodeEncodeError:
                pass
        if ch == "/":
            alts.add(r"\\{1,4}/")
        parts.append("(?:%s)" % "|".join(sorted(alts, key=len, reverse=True)))
    return "".join(parts)


def _identity() -> tuple[list[str], list[str], list[str], list[str]]:
    """Looked up at run time, never written into the code: the home paths, the host names, the account
    name and the person's name tokens (the GECOS full-name field, as `getent passwd` shows it; a
    hyphenated or apostrophe name counts whole and by its parts)."""
    homes, hosts, users, names = [str(HOME)], [], [], []
    try:
        homes.append(os.path.realpath(str(HOME)))
    except OSError:
        pass
    users += [os.environ.get("USER") or "", os.environ.get("LOGNAME") or "", HOME.name]
    try:
        import pwd
        pw = pwd.getpwuid(os.getuid())
        users.append(pw.pw_name)
        homes.append(pw.pw_dir)
        users.append(os.path.basename(pw.pw_dir.rstrip("/")))
        for w in re.split(r"[^\w'-]+|_", unicodedata.normalize("NFC", (pw.pw_gecos or "").split(",")[0])):
            names.append(w)
            names += re.split(r"['-]+", w)
    except (ImportError, KeyError, OSError):
        pass
    try:
        hosts.append(os.uname().nodename)
    except OSError:
        pass
    try:
        import socket
        hosts.append(socket.gethostname())
    except OSError:
        pass
    for f, key in (("/etc/hostname", None), ("/etc/machine-info", "PRETTY_HOSTNAME=")):
        try:
            for line in Path(f).read_text(encoding="utf-8", errors="replace").splitlines():
                line = line.strip()
                if key is None and line and not line.startswith("#"):
                    hosts.append(line)
                elif key and line.startswith(key):
                    hosts.append(line[len(key):].strip().strip('"\''))
        except OSError:
            pass
    hosts += [h.split(".")[0] for h in hosts]

    def uniq(xs, n):          # longest first, so "name-host" is masked before "name"; drop short/generic ones
        seen, res = set(), []
        for x in sorted((x.strip() for x in xs if x), key=len, reverse=True):
            if len(x) >= n and x.lower() not in seen and x.lower() not in ("localhost", "root", "home", "user"):
                seen.add(x.lower())
                res.append(x)
        return res
    return uniq(homes, 2), uniq(hosts, 3), uniq(users, 3), uniq(names, 3)


def _check_tokens(hosts, users, names) -> list:
    """The folded tokens the decoded-run scan and the last check look for (3+ letters)."""
    toks = set()
    for x in list(hosts) + list(users) + list(names):
        f = _fold(x)
        if len(f) >= 3:
            toks.add(f)
    return sorted(toks, key=len, reverse=True)


def _has_tok(s: str, toks) -> bool:
    f = _fold(s)
    for t in toks:
        if len(t) >= 4:
            if t in f:
                return True
        elif re.search(r"(?<![a-z0-9])%s(?![a-z0-9])" % re.escape(t), f):
            return True
    return False


def _nlook(n: str) -> str:
    try:
        return unicodedata.lookup(n)
    except KeyError:
        return ""


def _decoded_views(s: str) -> list:
    """What a reader (or a tool) could turn S into: %-decoded once and twice and with '+' as a space,
    JSON escapes resolved, base64 (standard and URL-safe, at every alignment) and hex runs decoded
    (as Latin-1 and as UTF-8), UTF-16 read as bytes, and the line backwards."""
    import binascii
    from urllib.parse import unquote, unquote_plus
    v = [s, unquote(s, errors="replace"), unquote(unquote(s, errors="replace"), errors="replace"),
         unquote_plus(s, errors="replace"), s.replace("\\/", "/")]
    try:
        v.append(json.loads('"%s"' % s.replace("\\", "\\\\").replace('"', '\\"').replace("\\\\u", "\\u")
                            .replace("\\\\n", "\\n").replace("\\\\/", "\\/")))
    except ValueError:
        pass
    v.append(re.sub(r"\\x([0-9A-Fa-f]{2})", lambda m: chr(int(m.group(1), 16)), s))
    o = re.sub(r"\\{1,4}([0-3][0-7]{2})", lambda m: chr(int(m.group(1), 8)), s)       # octal bytes (git, GLib)
    v.append(o)
    try:
        v.append(o.encode("latin-1").decode("utf-8"))                                     # ... read as UTF-8
    except (UnicodeError, ValueError):
        pass
    v.append(html.unescape(s))                                                            # &#235; &#xEB; &eacute;
    v.append(re.sub(r"\\N\{([^}]{1,80})\}", lambda m: _nlook(m.group(1)), s))           # Python \N{...}
    for blob in _b64_decodes(s):
        v.append(blob)
    for m in re.finditer(r"(?:\\x[0-9A-Fa-f]{2})+|(?:[0-9A-Fa-f]{2}[ :]){3,}[0-9A-Fa-f]{2}|(?:[0-9A-Fa-f]{2}){4,}", s):
        h = re.sub(r"\\x|[ :]", "", m.group(0))
        for off in (0, 1):
            seg = h[off: off + (len(h) - off) // 2 * 2]
            try:
                raw = binascii.unhexlify(seg)
            except (binascii.Error, ValueError):
                continue
            v += [raw.decode("latin-1"), raw.decode("utf-8", "replace")]
    try:
        v.append(s.encode("latin-1", "replace").decode("utf-16-le", "replace"))
    except (UnicodeError, ValueError):
        pass
    return v


def _b64_decodes(s: str) -> list:
    import base64
    res = []
    for m in re.finditer(r"[A-Za-z0-9+/_-]{8,}={0,2}", s):
        r = m.group(0)
        for off in range(4):
            seg = r[off:]
            seg = seg[: len(seg) - len(seg) % 4]
            for dec in (base64.b64decode, base64.urlsafe_b64decode):
                try:
                    raw = dec(seg + "==")
                except (ValueError, TypeError):
                    continue
                res += [raw.decode("latin-1"), raw.decode("utf-8", "replace")]
    return res


def _hide_encoded_runs(t: str, toks) -> str:
    """Runs that only DECODE to a name (base64, hex, \\xHH, a spaced hex dump, \\uHHHH runs) are replaced
    whole: decoding them back into readable text would only make the report longer, never more useful."""
    def run_hides(m):
        return _HIDDEN if any(_has_tok(x, toks) for x in _decoded_views(m.group(0))[1:]) else m.group(0)
    for rx in (r"(?:\\u[0-9A-Fa-f]{4})+", r"(?:\\x[0-9A-Fa-f]{2})+", r"(?:\\{1,4}[0-3][0-7]{2})+",
               r"(?:&#[xX]?[0-9A-Fa-f]{1,7};)+", r"(?:\\N\{[^}]{1,80}\})+",
               r"(?:[0-9A-Fa-f]{2}[ :]){3,}[0-9A-Fa-f]{2}", r"(?:[0-9A-Fa-f]{2}){4,}",
               r"[A-Za-z0-9+/_-]{8,}={0,2}"):
        t = re.sub(rx, run_hides, t)
    return t


def _hide_split(t: str, toks) -> str:
    """A name cut across two lines ("gow" at the end of one, "ski" at the start of the next; also across a
    JSON "\\n"): the pieces on both lines go."""
    sep = re.compile(r"(?:[ \t\r]|\\[nrt])*(?:\n|\\[nr])(?:[ \t\r\n]|\\[nrt])*")
    fold_s, where = [], []                               # folded characters, each with its index in t
    i = 0
    for m in list(sep.finditer(t)) + [None]:
        end = m.start() if m else len(t)
        for k in range(i, end):
            for c in _fold(t[k]):
                fold_s.append(c)
                where.append(k)
        if m:
            i = m.end()
    joined = "".join(fold_s)
    hide = set()
    for tok in toks:
        if len(tok) < 4:
            continue
        p = joined.find(tok)
        while p >= 0:
            span = where[p: p + len(tok)]
            if "\n" in t[span[0]: span[-1] + 1] or re.search(r"\\[nr]", t[span[0]: span[-1] + 1]):
                hide.update(span)
            p = joined.find(tok, p + 1)
    if not hide:
        return t
    out_, k = [], 0
    while k < len(t):
        if k in hide:
            while k < len(t) and k in hide:
                k += 1
            out_.append(_HIDDEN)
        else:
            out_.append(t[k])
            k += 1
    return "".join(out_)


def _mask_email(m) -> str:
    dom = m.group("dom").lower().rstrip(".")
    labels = dom.split(".")
    if labels[-1] in _SYSTEMD_TLD or not re.search(r"[a-z]", labels[0]):
        return m.group(0)                                # user@1000.service, getty@tty1.service: unit names
    return "<email>"


def _mask(text: str) -> str:
    """Home path, host name, user name, the person's name, e-mail addresses, tailnet addresses and hardware
    addresses out of anything that may be shared. Case-insensitive; %-encoded (UTF-8 or Latin-1, once or
    twice), \\xHH, \\uHHHH, JSON-escaped, decomposed and accent-stripped forms included; base64 and hex runs
    that decode to one of them are hidden whole; a name split across two lines is hidden on both; any line
    that STILL decodes to one of them is replaced as a last resort. Order matters: e-mail addresses first,
    then the home path (-> ~), the host (which often contains the user name), the user and name tokens; a
    word that CONTAINS the user or a name token (4+ letters) goes as a whole."""
    homes, hosts, users, names = _identity()
    toks = _check_tokens(hosts, users, names)
    t = unicodedata.normalize("NFC", text.replace("\x00", ""))
    t = re.sub(r"\\u0000", "", t)
    t = re.sub(r"[\w.+-]+(?:@|%40)(?P<dom>(?:[\w-]+\.)+[A-Za-z]{2,})(?![\w-])", _mask_email, t)
    for h in homes:
        if h not in ("/", ""):
            t = re.sub(_enc(h.rstrip("/")) + r"(?![%s])" % _W, "~", t, flags=re.I)
    for h in hosts:
        t = re.sub(_LB + _enc(h) + r"(?![%s])" % _W, "<host>", t, flags=re.I)
    for tag, group in (("<user>", users), ("<name>", names)):
        for tok in group:
            if len(tok) >= 4:   # the whole word around it, but never the escape just before it
                t = re.sub(_PRE + r"[%s]*%s[%s]*" % (_W, _enc(tok), _W),
                           lambda m, tag=tag: (m.group("pre") or "") + tag, t, flags=re.I)
            else:
                t = re.sub(_LB + _enc(tok) + r"(?![%s])" % _W, tag, t, flags=re.I)
            if len(tok) >= 5:   # written backwards ("ikswog"): only as a word of its own
                t = re.sub(r"(?<![%s])%s(?![%s])" % (_W, _enc(tok[::-1]), _W), tag, t, flags=re.I)
            if len(tok) >= 4 and tok.isalnum():   # spelled out with one separator: "g o w s k i", "g.o.w.s.k.i"
                t = re.sub(r"(?<![%s])%s([ ._-])%s(?![%s])"
                           % (_W, re.escape(tok[0]), r"\1".join(re.escape(c) for c in tok[1:]), _W), tag, t, flags=re.I)
    # a piece of the user or a name token, cut off (a truncated log line, a name broken over two lines):
    # a word that is its first or last 4+ letters goes too (only for 5+ letter tokens; 3 letters stay)
    for tag, group in (("<user>", users), ("<name>", names)):
        frags = {f for tok in group if len(tok) >= 5 and tok.isalnum()
                 for n in range(4, len(tok)) for f in (tok[:n], tok[-n:])}
        if frags:
            t = re.sub(r"(?<![%s])(?:%s)(?![%s])" % (_W, "|".join(_enc(f) for f in sorted(frags, key=len, reverse=True)), _W),
                       tag, t, flags=re.I)
    # tailnet: 100.x.y.z (Tailscale's CGNAT range and the rest of 100/8), its IPv6 range, MagicDNS names
    t = re.sub(r"(?<![\d.])100\.\d{1,3}\.\d{1,3}\.\d{1,3}(?![\d])", "<tailnet-ip>", t)
    t = re.sub(r"\bfd7a:115c:a1e0(?::[0-9a-f]{0,4}){1,6}", "<tailnet-ip>", t, flags=re.I)
    t = re.sub(r"\b[\w-]+(?:\.[\w-]+)*\.ts\.net\b", "<tailnet-host>", t, flags=re.I)
    t = re.sub(r"(?<![0-9A-Fa-f:])(?:[0-9A-Fa-f]{2}([:_-]))(?:[0-9A-Fa-f]{2}\1){4}[0-9A-Fa-f]{2}(?![0-9A-Fa-f:])",
               "<mac>", t)
    t = _hide_encoded_runs(t, toks)
    t = _hide_split(t, toks)
    # the last check: a line that a reader could still decode to a name is not shown at all
    lines = t.split("\n")
    for i, line in enumerate(lines):
        if any(_has_tok(x, toks) for x in _decoded_views(line)) or \
                any(len(tk) >= 5 and tk in _fold(line[::-1]) for tk in toks):
            lead = re.match(r"\s*", line).group(0)
            lines[i] = lead + "(a line was hidden here: it held personal details in an encoded form)"
    return "\n".join(lines)


def _run(argv, timeout=25) -> tuple[int, str]:
    try:
        p = subprocess.run(argv, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout + (("\n" + p.stderr.strip()) if p.returncode and p.stderr.strip() else "")
    except FileNotFoundError:
        return 127, "(%s is not installed)" % argv[0]
    except subprocess.TimeoutExpired:
        return 124, "(%s gave no answer in time)" % argv[0]
    except OSError as e:
        return 1, "(%s could not run: %s)" % (argv[0], e)


def _digest_ts(d: dict) -> float:
    try:
        ts = float(d.get("timestamp") or 0)
    except (TypeError, ValueError):
        return 0.0
    if ts > 1e14:
        ts /= 1e6
    elif ts > 1e11:
        ts /= 1e3
    return ts


def _tail(path: Path, n: int) -> list[str]:
    try:
        with open(path, "rb") as fh:
            fh.seek(0, 2)
            size = fh.tell()
            fh.seek(max(0, size - 64 * 1024))
            lines = fh.read().decode("utf-8", "replace").splitlines()
        return lines[-n:]
    except OSError:
        return []


def build_crash_report(f: Path) -> dict:
    raw = f.read_text(encoding="utf-8", errors="replace")
    try:
        d = json.loads(raw)
    except ValueError:
        d = {}
    if not isinstance(d, dict):
        d = {}
    pid = str(d.get("pid") or "")
    comm = str(d.get("comm") or os.path.basename(str(d.get("exe") or "")) or "unknown")
    ts = _digest_ts(d)
    when = datetime.fromtimestamp(ts).strftime("%Y-%m-%d %H:%M:%S") if ts else "unknown"
    cdc = os.environ.get("NYXUS_COREDUMPCTL") or "coredumpctl"
    jctl = os.environ.get("NYXUS_JOURNALCTL") or "journalctl"
    info = ""
    if pid.isdigit():
        _rc, info = _run([cdc, "info", pid, "--no-pager"])

    def field(name: str) -> str:
        for line in info.splitlines():
            s2 = line.strip()
            if s2.startswith(name + ":"):
                return s2.split(":", 1)[1].strip()
        return ""
    frames = [l.strip() for l in info.splitlines() if re.match(r"\s*#\d+\s", l)][:25]
    storage = field("Storage")
    core = ("kept · %s" % re.sub(r"\s*\((present|journal)\)\s*$", "", storage)
            if storage and "missing" not in storage and "none" not in storage.lower() else "not kept")
    sig = str(d.get("signal") or field("Signal") or "unknown")
    lines = ["NYXUS CRASH REPORT", "=" * 64,
             "Program     : %s" % comm,
             "When        : %s" % when,
             "What ran    : %s" % (d.get("cmdline") or field("Command Line") or d.get("exe") or "unknown"),
             "Signal      : %s" % sig,
             "Process ID  : %s" % (pid or "unknown"),
             "Core file   : %s" % core,
             "", "WHERE IT CRASHED (innermost first)", "-" * 64]
    lines += frames if frames else ["(no stack was recorded: the core file may have been rotated away)"]
    # the logs around the crash: this account's journal, 2 minutes before to 5 seconds after
    lines += ["", "WHAT HAPPENED JUST BEFORE (this account's log, 2 min before the crash)", "-" * 64]
    if ts:
        _rc, jl = _run([jctl, "--user", "--no-pager", "-o", "short-iso", "-n", "60",
                        "--since", "@%d" % int(ts - 120), "--until", "@%d" % int(ts + 5)])
        jl_lines = [l for l in jl.splitlines() if l.strip()][-60:]
        lines += jl_lines if jl_lines else ["(nothing was logged in that window)"]
        if pid.isdigit():
            _rc, pj = _run([jctl, "--no-pager", "-o", "short-iso", "-n", "30", "_PID=%s" % pid])
            pj_lines = [l for l in pj.splitlines() if l.strip() and "No entries" not in l][-30:]
            if pj_lines:
                lines += ["", "THE PROGRAM'S OWN LOG LINES", "-" * 64] + pj_lines
    else:
        lines += ["(the crash time is unknown, so no log could be matched)"]
    if comm in ("qs", "quickshell", ".quickshell-wra"):
        sl = _tail(HOME / ".cache" / "nyxus" / "shell.log", 40)
        if sl:
            lines += ["", "NYXUS SHELL LOG (last lines)", "-" * 64] + sl
    try:
        u = os.uname()
        kern = "%s %s" % (u.sysname, u.release)
    except OSError:
        kern = "unknown"
    ver = os.environ.get("NYXUS_VERSION") or ""
    for rel in ("/etc/nyxus-release", "/usr/lib/nyxus-release"):
        try:
            ver = ver or Path(rel).read_text(encoding="utf-8", errors="replace").strip().splitlines()[0]
        except (OSError, IndexError):
            pass
    lines += ["", "THIS SYSTEM", "-" * 64, "Kernel      : %s" % kern, "Nyxus       : %s" % (ver or "unknown"),
              "Report made : %s" % time.strftime("%Y-%m-%d %H:%M:%S"),
              "", "This report stays on this computer. Nothing was sent anywhere.",
              "Full detail : coredumpctl info %s" % pid if pid else "Full detail : coredumpctl list"]
    text = _mask("\n".join(str(x) for x in lines))
    return {"app": comm, "when": when, "signal": sig, "pid": pid, "frames": len(frames), "core": core, "text": text}


def cmd_crash_report(a) -> int:
    target = a[0] if a else "last"
    if target == "last":
        try:
            js = sorted(CRASH.glob("*.json"))
        except OSError:
            js = []
        if not js:
            return out({"ok": False, "error": "There are no crash reports on this computer."})
        f = js[-1].resolve()
    else:
        f = Path(target).resolve()
        if f.parent != CRASH.resolve() or f.suffix != ".json":
            return out({"ok": False, "error": "not a crash digest"})
    try:
        rep_ = build_crash_report(f)
    except OSError as e:
        return out({"ok": False, "error": str(e)})
    safe = re.sub(r"[^A-Za-z0-9._-]", "_", rep_["app"])[:40]
    dest = CRASH / ("report-%s-%s.txt" % (time.strftime("%Y%m%d-%H%M%S"), safe))
    try:
        fd = os.open(str(dest), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(rep_["text"] + "\n")
    except OSError as e:
        rep_.update({"ok": True, "path": "", "saveError": str(e)})
        return out(rep_)
    rep_.update({"ok": True, "path": str(dest), "digest": str(f)})
    return out(rep_)


# ── Q-035 · safe mode at the next sign-in (used up by nyxus-session-start) ──────────────────────────
SAFE_NEXT = STATE / "safe-next-login"
SAFE_LAST = STATE / "safe-last-login"


def cmd_safe_next(a) -> int:
    verb = a[0] if a else "state"
    try:
        if verb == "on":
            STATE.mkdir(parents=True, exist_ok=True)
            SAFE_NEXT.write_text("%d\n" % int(time.time()), encoding="utf-8")
        elif verb == "off":
            if SAFE_NEXT.exists():       # the flag is ours and one line; turning it off is putting it aside
                os.replace(SAFE_NEXT, STATE / "safe-next-login.cancelled")
        elif verb != "state":
            return out({"ok": False, "error": "use on, off or state"})
    except OSError as e:
        return out({"ok": False, "error": str(e)})
    last = {}
    try:
        for line in SAFE_LAST.read_text(encoding="utf-8").splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                last[k.strip()] = v.strip()
    except OSError:
        pass
    return out({"ok": True, "armed": SAFE_NEXT.exists(), "last": last,
                "active": os.environ.get("NYXUS_SAFE_MODE") == "1"})


# ── Q-035 · Reset this PC (keep my files) ────────────────────────────────────────────────────────────
HYPR_CONF = Path(os.environ.get("NYXUS_HYPR_CONF_DIR") or (HOME / ".config" / "hypr" / "conf.d"))
AUTOSTART = HOME / ".config" / "autostart"
RESETS = ARCH            # bundles live next to the settings archives: ~/.local/state/nyxus/recovery

# what each kind of entry does: "copy" (settings.json: the shell resets it in-process), "move" (the file is
# moved into the bundle and the app falls back to its standard), "blank" (moved into the bundle and a
# comment-only file left in its place, because hyprland.conf `source =`s it and a missing file is an error)
RESET_CATEGORIES = [
    {"id": "settings", "title": "Nyxus settings", "how": "copy",
     "what": "Every Nyxus setting goes back to how a fresh install has it",
     "files": [CONF / "settings.json"]},
    {"id": "look", "title": "Look, layout and desktop", "how": "move",
     "what": "Accent, theme, wallpaper choice, bar layout, quick settings and desktop layout",
     "files": [CONF / n for n in ("accent.json", "theme.json", "layout.toml", "desktop.toml", "quicksettings.toml",
                                   "station.json", "wallpaper.conf", "wallpaper.json", "livewall.conf", "wallfx.conf",
                                   "shader.state", "bar-cava.conf", "cava-beat.conf", "pulse.conf", "pulse-cava.conf",
                                   "launcher-extras.json", "clock.json", "snap.toml", "wall-rotation.list",
                                   "wallpaper-categories.json")]},
    {"id": "shortcuts", "title": "Your shortcuts and window rules", "how": "blank",
     "what": "Keyboard shortcuts and window rules you added go back to the standard set",
     "files": [CONF / "hotkeys.toml", HYPR_CONF / "nyxus-user-binds.conf", HYPR_CONF / "nyxus-user-rules.conf"]},
    {"id": "apps", "title": "App preferences", "how": "move",
     "what": "How Media, Photos, Screenshot, Weather, Sound and the voice are set up",
     "files": [CONF / n for n in ("app-prefs.json", "media.json", "viewer.json", "screenshot.json", "weather.conf",
                                   "sound.conf", "voice.conf", "quiet-hours.state")]},
    {"id": "startup", "title": "Startup apps", "how": "move",
     "what": "Apps you added to start-up, and start-up apps you switched off, go back to standard",
     "glob": (AUTOSTART, "*.desktop")},
    {"id": "defaults", "title": "Default apps", "how": "move",
     "what": "Which app opens which kind of file goes back to the system's choice",
     "files": [HOME / ".config" / "mimeapps.list"]},
]
KEPT = ["Your files and folders", "notes", "installed programs", "restore points", "Wi-Fi, accounts and passwords"]

SETTING_GROUPS = [("lock", "Lock screen"), ("screenlock", "Lock screen"), ("bar", "Taskbar"), ("dock", "Dock"),
                  ("wall", "Wallpaper"), ("background", "Wallpaper"), ("sound", "Sound"), ("audio", "Sound"),
                  ("notif", "Notifications"), ("app_", "Apps"), ("display", "Display"), ("monitor", "Display"),
                  ("kb", "Keyboard"), ("keyboard", "Keyboard"), ("mouse", "Mouse"), ("pointer", "Mouse"),
                  ("touchpad", "Mouse"), ("power", "Power"), ("idle", "Power"), ("battery", "Power"),
                  ("look", "Appearance"), ("theme", "Appearance"), ("accent", "Appearance"), ("font", "Appearance"),
                  ("ui_", "Appearance"), ("privacy", "Privacy"), ("net", "Network"), ("wifi", "Network"),
                  ("bt", "Bluetooth"), ("blue", "Bluetooth"), ("update", "Updates"), ("backup", "Backup"),
                  ("access", "Accessibility"), ("a11y", "Accessibility"), ("reduce", "Accessibility"),
                  ("high_contrast", "Accessibility"), ("lang", "Language"), ("time", "Date and time"),
                  ("clock", "Date and time"), ("osd", "Notifications"), ("toast", "Notifications"),
                  ("station", "Station"), ("widget", "Widgets"), ("flyout", "Quick settings"),
                  ("launcher", "Start"), ("start", "Start"), ("crash", "Recovery"), ("swirl", "Appearance"),
                  ("sky", "Wallpaper"), ("living", "Wallpaper"), ("layered", "Wallpaper"), ("mark", "Appearance"),
                  ("panel", "Appearance"), ("media", "Media"), ("lyrics", "Media"), ("help", "Help"),
                  ("notify", "Notifications"), ("dnd", "Notifications")]


def _setting_groups(keys) -> list:
    counts: dict = {}
    for k in keys:
        name = "Other"
        for pre, label in SETTING_GROUPS:
            if k.startswith(pre):
                name = label
                break
        counts[name] = counts.get(name, 0) + 1
    return sorted(({"name": n, "count": c} for n, c in counts.items()), key=lambda x: (-x["count"], x["name"]))


def _cat_files(cat) -> list:
    if "glob" in cat:
        d, pat = cat["glob"]
        try:
            return sorted(p for p in d.glob(pat) if p.is_file() and not p.is_symlink())
        except OSError:
            return []
    return [p for p in cat["files"] if p.is_file() and not p.is_symlink()]


def _shown(p: Path) -> str:
    try:
        return "~/" + str(p.relative_to(HOME))
    except ValueError:
        return p.name


def cmd_reset_preview(_a) -> int:
    cats = []
    for cat in RESET_CATEGORIES:
        files = _cat_files(cat)
        c = {"id": cat["id"], "title": cat["title"], "what": cat["what"], "how": cat["how"],
             "files": [_shown(p) for p in files], "count": len(files)}
        if cat["id"] == "settings":
            keys = []
            try:
                doc = json.loads((CONF / "settings.json").read_text(encoding="utf-8"))
                if isinstance(doc, dict):
                    keys = sorted(k for k in doc if k != "schema_version")
            except (OSError, ValueError):
                keys = []
            c["count"] = len(keys)
            c["groups"] = _setting_groups(keys)
        cats.append(c)
    return out({"ok": True, "categories": cats, "kept": KEPT, "bundles": _bundles()[:5]})


def _move(src: Path, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    try:
        os.replace(src, dst)
    except OSError as e:
        if e.errno != errno.EXDEV:
            raise
        _atomic_copy(src, dst)                          # another filesystem: copy (atomically), check, let go
        os.unlink(src)


SKEL = Path(os.environ.get("NYXUS_SKEL_DIR") or "/etc/skel/.config/nyxus")   # what a fresh install starts with


def _sha256(p: Path) -> str:
    import hashlib
    h = hashlib.sha256()
    with open(p, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def _fsync_path(p: Path, directory: bool = False) -> None:
    fd = os.open(str(p), os.O_RDONLY | (os.O_DIRECTORY if directory else 0))
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def _atomic_copy(src: Path, dst: Path, tries: int = 3) -> tuple[int, str]:
    """Copy SRC to DST so that DST is only ever absent, the old DST, or the complete copy: write a ".part"
    next to it, fsync it, check its size and sha256 against the source, then rename it into place (and
    fsync the folder). A copy cut off part-way (SIGKILL, power loss) leaves only the ".part", never a half
    file under the real name. Returns (size, sha256) of what landed. If the source changes during the copy
    (another program saving it), it tries again."""
    dst.parent.mkdir(parents=True, exist_ok=True)
    part = dst.with_name(dst.name + ".part")
    for _ in range(max(1, tries)):
        before = _sha256(src)
        shutil.copy2(src, part)
        _fsync_path(part)
        size, sha = part.stat().st_size, _sha256(part)
        if sha == before == _sha256(src) and size == src.stat().st_size:
            os.replace(part, dst)
            _fsync_path(dst.parent, directory=True)
            return size, sha
    raise OSError(errno.EIO, "the copy of %s did not match it (it kept changing)" % src.name)


def _write_manifest(bundle: Path, manifest: dict) -> None:
    """The bundle's journal. Written (atomically) BEFORE the first file moves and again after every
    entry, so a reset cut off at any point (power loss, SIGKILL) still says what it took and where from."""
    tmp = bundle / "manifest.json.tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        fh.write(json.dumps(manifest, indent=1))
        fh.flush()
        os.fsync(fh.fileno())
    os.replace(tmp, bundle / "manifest.json")


def _standard_copy(cat, src: Path):
    """The fresh-install copy of a file under ~/.config/nyxus, when the system ships one."""
    if cat["how"] == "copy" or src.parent != CONF:
        return None
    s = SKEL / src.name
    return s if s.is_file() and not s.is_symlink() else None


def cmd_reset_apply(a) -> int:
    want = [x for x in (a[0] if a else "").split(",") if x]
    cats = [c for c in RESET_CATEGORIES if c["id"] in want]
    if not cats:
        return out({"ok": False, "error": "Choose at least one part to reset."})
    stamp = time.strftime("%Y%m%d-%H%M%S")
    bundle = RESETS / ("reset-%s" % stamp)
    n = 1
    while bundle.exists():
        n += 1
        bundle = RESETS / ("reset-%s-%d" % (stamp, n))
    plan = [(cat, src) for cat in cats for src in _cat_files(cat)]
    manifest = {"made": int(time.time()), "state": "applying", "pid": os.getpid(),
                "categories": [c["id"] for c in cats],
                "entries": [{"cat": cat["id"], "how": cat["how"], "path": str(src),
                             "kept": "%s/%s" % (cat["id"], src.name), "done": False} for cat, src in plan]}
    done = []
    try:
        (bundle / "files").mkdir(parents=True)
        _write_manifest(bundle, manifest)                      # the journal exists before anything moves
        for (cat, src), entry in zip(plan, manifest["entries"]):
            dst = bundle / "files" / entry["kept"]
            if cat["how"] == "copy":                           # the live file is not touched; the kept copy is
                entry["size"], entry["sha256"] = _atomic_copy(src, dst)    # whole or absent, and checked
            else:
                std = _standard_copy(cat, src)
                _move(src, dst)
                done.append(entry)
                if std is not None:                            # back to exactly what a fresh install has
                    _atomic_copy(std, src)                     # (whole or not there, never half a file)
                    entry["standard"] = True
                elif cat["how"] == "blank":
                    src.write_text("# Reset by Nyxus Recovery on %s. Your earlier file is kept in\n# %s\n"
                                   % (time.strftime("%Y-%m-%d %H:%M"), _shown(dst)), encoding="utf-8")
            entry["done"] = True
            _write_manifest(bundle, manifest)
        manifest["state"] = "done"
        manifest.pop("pid", None)
        _write_manifest(bundle, manifest)
    except OSError as e:
        # put back whatever was already moved, so a failed reset changes nothing
        for entry in reversed(done):
            try:
                kept, dest = bundle / "files" / entry["kept"], Path(entry["path"])
                if kept.is_file():
                    if dest.exists():                          # the standard copy / blank written in its place
                        _move(dest, bundle / "rolled-back" / entry["kept"])
                    _move(kept, dest)
            except OSError:
                pass
        try:
            manifest["state"] = "rolled-back"
            _write_manifest(bundle, manifest)
            (bundle / "undone").write_text("%d\n" % int(time.time()), encoding="utf-8")
        except OSError:
            pass
        return out({"ok": False, "error": "Nothing was reset: %s" % (e.strerror or e), "bundle": str(bundle)})
    return out({"ok": True, "bundle": str(bundle), "name": bundle.name, "files": sum(1 for x in manifest["entries"] if x["done"]),
                "settings": "settings" in manifest["categories"]})


def _alive(pid) -> bool:
    try:
        pid = int(pid)
        if pid <= 0 or pid == os.getpid():                # a reused pid can be this very process
            return False
        os.kill(pid, 0)
        cmd = Path("/proc/%d/cmdline" % pid).read_text(errors="replace")
        return "recovery-io" in cmd and "reset-apply" in cmd
    except (TypeError, ValueError, OSError):
        return False


def _reconstruct(b: Path) -> dict:
    """A bundle with no manifest (a reset cut off by an older build before it wrote one): rebuild the
    list from the files it holds; each category says where its files came from."""
    entries = []
    for cat in RESET_CATEGORIES:
        d = b / "files" / cat["id"]
        if not d.is_dir():
            continue
        for f in sorted(d.iterdir()):
            if not f.is_file():
                continue
            if "glob" in cat:
                src = cat["glob"][0] / f.name
            else:
                src = next((p for p in cat["files"] if p.name == f.name), None)
            if src is not None:
                entries.append({"cat": cat["id"], "how": cat["how"], "path": str(src),
                                "kept": "%s/%s" % (cat["id"], f.name), "done": True})
    try:
        made = int(b.stat().st_mtime)
    except OSError:
        made = 0
    return {"made": made, "state": "applying", "categories": sorted({e["cat"] for e in entries}),
            "entries": entries, "reconstructed": True}


def _read_bundle(b: Path):
    m = b / "manifest.json"
    if m.is_file():
        try:
            d = json.loads(m.read_text(encoding="utf-8"))
            return d if isinstance(d, dict) else None
        except (OSError, ValueError):
            return None
    if (b / "files").is_dir():
        return _reconstruct(b)
    return None


def _bundles() -> list:
    items = []
    try:
        for b in sorted(RESETS.glob("reset-*"), reverse=True):
            if not b.is_dir():
                continue
            d = _read_bundle(b)
            if d is None:
                continue
            state = d.get("state", "done")                  # bundles from before the journal have no state
            running = state == "applying" and _alive(d.get("pid"))
            if running:
                continue                                      # a reset still in progress is not offered
            entries = d.get("entries", [])
            items.append({"path": str(b), "name": b.name,
                          "when": time.strftime("%Y-%m-%d %H:%M", time.localtime(d.get("made", 0))),
                          "categories": d.get("categories", []),
                          "files": sum(1 for e in entries if e.get("done", True) or (b / "files" / e.get("kept", "")).is_file()),
                          "interrupted": state == "applying",
                          "undone": (b / "undone").exists()})
    except OSError:
        pass
    return items


def cmd_reset_list(_a) -> int:
    return out({"ok": True, "bundles": _bundles()})


def cmd_reset_undo(a) -> int:
    if not a:
        return out({"ok": False, "error": "no reset given"})
    b = Path(a[0]).resolve()
    if b.parent != RESETS.resolve() or not b.name.startswith("reset-"):
        return out({"ok": False, "error": "that is not one of the resets made here"})
    if (b / "undone").exists():
        return out({"ok": False, "error": "this reset was already put back"})
    man = _read_bundle(b)
    if man is None:
        return out({"ok": False, "error": "the reset's list could not be read"})
    if man.get("state") == "applying" and _alive(man.get("pid")):
        return out({"ok": False, "error": "that reset is still running"})
    back, after, skipped, settings_back = 0, b / ("after-reset-%s" % time.strftime("%Y%m%d-%H%M%S")), [], False
    k = 1
    while after.exists():                          # a second try in the same second never mixes with the first
        k += 1
        after = b / ("after-reset-%s-%d" % (time.strftime("%Y%m%d-%H%M%S"), k))
    try:
        for entry in man.get("entries", []):
            kept = b / "files" / entry["kept"]
            dest = Path(entry["path"])
            roots = (HOME.resolve(), HYPR_CONF.resolve())        # only where a reset ever takes files from
            # a journal entry is put back whenever its file is in the bundle, done or not: a reset cut off
            # between the move and the journal update still has the file here
            if not any(r in dest.resolve().parents for r in roots):
                continue
            for left in (dest.with_name(dest.name + ".part"), dest.with_name(dest.name + ".undo-part")):
                if left.is_file() and not left.is_symlink():   # half a copy from a cut-off reset or undo:
                    _move(left, after / "unfinished" / (entry["kept"] + left.suffix))   # kept aside, never deleted
            if not kept.is_file():
                continue
            if entry.get("how") == "copy":
                # a "copy" entry never touched the live file, so an unfinished one has nothing to put back;
                # a finished one goes back only if the kept copy is exactly what was kept (size + sha256 in
                # the journal; older journals: it must at least read as JSON), written atomically, and the
                # current file stays in the bundle as the last good copy
                why = _kept_copy_problem(entry, kept)
                if why:
                    skipped.append({"path": _shown(dest), "why": why})
                    continue
                if dest.is_file() and _sha256(dest) == _sha256(kept):    # already back (an undo cut off
                    back += 1                                             # after its rename): nothing to do
                    settings_back = settings_back or entry.get("cat") == "settings"
                    continue
                tmp = dest.with_name(dest.name + ".undo-part")
                shutil.copy2(kept, tmp)
                _fsync_path(tmp)
                if _sha256(tmp) != _sha256(kept):
                    raise OSError(errno.EIO, "the copy of %s back did not match" % dest.name)
                if dest.exists():                  # what was written since the reset is kept, inside the bundle
                    _atomic_copy(dest, after / entry["kept"])
                os.replace(tmp, dest)
                _fsync_path(dest.parent, directory=True)
                back += 1
                settings_back = settings_back or entry.get("cat") == "settings"
                continue
            if dest.exists():                      # what was written since the reset is kept, inside the bundle
                _move(dest, after / entry["kept"])
            _move(kept, dest)
            back += 1
        (b / "undone").write_text("%d\n" % int(time.time()), encoding="utf-8")
    except OSError as e:
        return out({"ok": False, "error": str(e), "files": back, "skipped": skipped})
    return out({"ok": True, "files": back, "settings": settings_back, "skipped": skipped,
                "interrupted": man.get("state") == "applying"})


def _kept_copy_problem(entry: dict, kept: Path) -> str:
    """Why the kept copy of a "copy" entry must NOT be written back ("" = it is fine)."""
    if not entry.get("done"):
        return "the reset stopped before this copy was finished; the file was never changed"
    try:
        if "sha256" in entry:
            if kept.stat().st_size != entry.get("size") or _sha256(kept) != entry["sha256"]:
                return "the kept copy is damaged (it does not match what was kept)"
        elif kept.suffix == ".json":
            json.loads(kept.read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        return "the kept copy cannot be read (%s)" % (getattr(e, "strerror", None) or e)
    return ""


CRASH_FLAG = CONF / "crashd.disabled"


def _crashd_unit(verb: str) -> str:
    """Start/stop the user unit that nyxus_crashd.py runs under. The daemon exits on its own when the flag
    appears (it checks every 2 s), and its unit has ConditionPathExists=!flag, so only "on" has to start it."""
    import subprocess
    try:
        r = subprocess.run(["systemctl", "--user", verb, "nyxus-crashd.service"], capture_output=True, text=True, timeout=15)
        return "" if r.returncode == 0 else (r.stderr or r.stdout or "systemctl failed").strip()
    except (OSError, subprocess.SubprocessError) as e:
        return str(e)


def cmd_crash_reports(a) -> int:
    """crash-reports status|on|off. The flag file IS the setting (nyxus_crashd.py reads nothing else):
    absent = crash reports are kept, present = switched off."""
    mode = a[0] if a else "status"
    if mode not in ("status", "on", "off"):
        return out({"ok": False, "error": "usage: crash-reports status|on|off"})
    note = ""
    try:
        if mode == "off" and not CRASH_FLAG.exists():
            CONF.mkdir(parents=True, exist_ok=True)
            CRASH_FLAG.write_text("switched off in Settings > Privacy\n")
        elif mode == "on" and CRASH_FLAG.exists():
            CRASH_FLAG.unlink()                      # this is the flag the switch owns, not user data
    except OSError as e:
        return out({"ok": False, "error": "Could not change it: %s" % e, "on": not CRASH_FLAG.exists()})
    if mode == "on":
        note = _crashd_unit("start")
    return out({"ok": True, "on": not CRASH_FLAG.exists(), "flag": str(CRASH_FLAG), "note": note})


VERBS = {"crash-reports": cmd_crash_reports, "points": cmd_points, "settings-archive": cmd_settings_archive,
         "settings-archives": cmd_settings_archives, "settings-restore": cmd_settings_restore,
         "crashes": cmd_crashes, "crash-text": cmd_crash_text, "boot-state": cmd_boot_state,
         "session-save": cmd_session_save, "session-check": cmd_session_check,
         "crash-report": cmd_crash_report, "safe-next": cmd_safe_next, "reset-preview": cmd_reset_preview,
         "reset-apply": cmd_reset_apply, "reset-undo": cmd_reset_undo, "reset-list": cmd_reset_list}

if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in VERBS:
        sys.stderr.write("usage: recovery-io.py {%s}\n" % "|".join(VERBS))
        sys.exit(2)
    sys.exit(VERBS[sys.argv[1]](sys.argv[2:]))
