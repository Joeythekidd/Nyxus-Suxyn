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
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import time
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
                v = json.dumps(v, indent=1)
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


def _enc(tok: str) -> str:
    """A regex for TOK as it may appear in a log: as is, or with any character %-encoded (once or twice,
    either hex case: the regex is used with IGNORECASE) and '/' also as a JSON-escaped slash."""
    parts = []
    for ch in tok:
        alts = {re.escape(ch)}
        for c in {ch.lower(), ch.upper()}:
            alts.update({"%%%02X" % ord(c), "%%25%02X" % ord(c)})
        if ch == "/":
            alts.add(r"\\/")
        parts.append("(?:%s)" % "|".join(sorted(alts, key=len, reverse=True)))
    return "".join(parts)


def _identity() -> tuple[list[str], list[str], list[str], list[str]]:
    """Looked up at run time, never written into the code: the home paths, the host names, the account
    name and the person's name tokens (the GECOS full-name field, as `getent passwd` shows it)."""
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
        names += re.split(r"[^\w'-]+|_", (pw.pw_gecos or "").split(",")[0])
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


def _mask(text: str) -> str:
    """Home path, host name, user name, the person's name, tailnet addresses and hardware addresses out
    of anything that may be shared. Case-insensitive, %-encoded and JSON-escaped forms included. Order
    matters: the home path first (-> ~), then the host (which often contains the user name), then the
    user and name tokens; a word that CONTAINS the user or a name token (4+ letters) goes as a whole."""
    homes, hosts, users, names = _identity()
    t = text
    for h in homes:
        if h not in ("/", ""):
            t = re.sub(_enc(h.rstrip("/")) + r"(?![%s])" % _W, "~", t, flags=re.I)
    for h in hosts:
        t = re.sub(r"(?<![%s])%s(?![%s])" % (_W, _enc(h), _W), "<host>", t, flags=re.I)
    for tag, toks in (("<user>", users), ("<name>", names)):
        for tok in toks:
            if len(tok) >= 4:   # the whole word around it, but never the hex of a %XX just before it
                pat = r"(?<!%%)(?<!%%[0-9A-Fa-f])[%s]*%s[%s]*" % (_W, _enc(tok), _W)
            else:
                pat = r"(?<![%s])%s(?![%s])" % (_W, _enc(tok), _W)
            t = re.sub(pat, tag, t, flags=re.I)
    # tailnet: 100.x.y.z (Tailscale's CGNAT range and the rest of 100/8), its IPv6 range, MagicDNS names
    t = re.sub(r"(?<![\d.])100\.\d{1,3}\.\d{1,3}\.\d{1,3}(?![\d])", "<tailnet-ip>", t)
    t = re.sub(r"\bfd7a:115c:a1e0(?::[0-9a-f]{0,4}){1,6}", "<tailnet-ip>", t, flags=re.I)
    t = re.sub(r"\b[\w-]+(?:\.[\w-]+)*\.ts\.net\b", "<tailnet-host>", t, flags=re.I)
    t = re.sub(r"(?<![0-9A-Fa-f:])(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}(?![0-9A-Fa-f:])", "<mac>", t)
    return t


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
        shutil.copy2(src, dst)                          # another filesystem: copy, check, then let go of the source
        if dst.stat().st_size != src.stat().st_size:
            raise OSError("copy of %s did not match" % src)
        os.unlink(src)


SKEL = Path(os.environ.get("NYXUS_SKEL_DIR") or "/etc/skel/.config/nyxus")   # what a fresh install starts with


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
            if cat["how"] == "copy":
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(src, dst)
            else:
                std = _standard_copy(cat, src)
                _move(src, dst)
                done.append(entry)
                if std is not None:                            # back to exactly what a fresh install has
                    shutil.copy2(std, src)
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
        if pid <= 0:
            return False
        os.kill(pid, 0)
        return "recovery-io" in Path("/proc/%d/cmdline" % pid).read_text(errors="replace")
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
    back, after = 0, b / ("after-reset-%s" % time.strftime("%Y%m%d-%H%M%S"))
    try:
        for entry in man.get("entries", []):
            kept = b / "files" / entry["kept"]
            dest = Path(entry["path"])
            roots = (HOME.resolve(), HYPR_CONF.resolve())        # only where a reset ever takes files from
            # a journal entry is put back whenever its file is in the bundle, done or not: a reset cut off
            # between the move and the journal update still has the file here
            if not any(r in dest.resolve().parents for r in roots) or not kept.is_file():
                continue
            if dest.exists():                      # what was written since the reset is kept, inside the bundle
                _move(dest, after / entry["kept"])
            if entry.get("how") == "copy":
                shutil.copy2(kept, dest)
            else:
                _move(kept, dest)
            back += 1
        (b / "undone").write_text("%d\n" % int(time.time()), encoding="utf-8")
    except OSError as e:
        return out({"ok": False, "error": str(e), "files": back})
    return out({"ok": True, "files": back, "settings": "settings" in man.get("categories", []),
                "interrupted": man.get("state") == "applying"})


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
