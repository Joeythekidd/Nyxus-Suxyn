#!/usr/bin/env python3
"""recovery-io.py — the reader/writer behind Settings > Recovery (never root).

    points                 restore points of the root and home snapper configs, newest first
    settings-archive       tar.gz of ~/.config/nyxus into ~/.local/state/nyxus/recovery/ (prints the path)
    settings-archives      the archives made so far, newest first
    settings-restore FILE  put an archive made by settings-archive back over ~/.config/nyxus
    crashes                the crash digests nyxus-crashd wrote (~/.cache/nyxus/crashes), newest first
    crash-text FILE        one digest as plain text (what "Copy report" copies)
    crash-report FILE|last one readable report: the crash digest, the coredump's stack (coredumpctl info),
                           the logs around the crash time, the shell log, the system; saved as
                           report-*.txt next to the digests. Local only; home path, user and host masked.
    boot-state             is a recovery boot entry present, and is one already queued (read-only)
    session-save JSON      write ~/.local/state/nyxus/session.json (the Nyxus windows open right now)
    session-check          after a non-clean shell exit (supervisor's shell-exit.json): what was open

Rules: never writes outside the user's home; never deletes (an archive stays until the person removes
it; a restore overwrites files from the archive and leaves every other file alone); every verb prints
one JSON object. Everything privileged is done by pkexec + the shipped helpers, from the page.
Test hooks (env): NYXUS_SNAP_DIR, NYXUS_SNAP_HOME_DIR, NYXUS_CRASH_DIR, NYXUS_GRUB_CFG,
NYXUS_COREDUMPCTL, NYXUS_JOURNALCTL, NYXUS_VERSION.
"""
from __future__ import annotations

import json
import os
import re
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
        return out({"ok": True, "text": raw})
    lines = ["Nyxus crash report", "file: " + f.name, ""]
    if isinstance(d, dict):
        for k, v in d.items():
            if isinstance(v, (list, dict)):
                v = json.dumps(v, indent=1)
            lines.append("%s: %s" % (k, v))
    return out({"ok": True, "text": "\n".join(lines)})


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


def cmd_session_save(a) -> int:
    try:
        d = json.loads(a[0]) if a else {}
        apps = [str(x) for x in d.get("open", []) if re.fullmatch(r"[A-Za-z0-9_-]{1,32}", str(x))]
        STATE.mkdir(parents=True, exist_ok=True)
        tmp = SESSION.with_name("session.json.tmp")
        tmp.write_text(json.dumps({"written": int(time.time()), "open": apps}), encoding="utf-8")
        os.replace(tmp, SESSION)
    except (OSError, ValueError, AttributeError) as e:
        return out({"ok": False, "error": str(e)})
    return out({"ok": True, "open": apps})


def cmd_session_check(_a) -> int:
    ex, prev = _json(EXIT_REC), _json(SESSION)
    try:
        handled = int(HANDLED.read_text().strip() or 0)
    except (OSError, ValueError):
        handled = 0
    at = int(ex.get("at") or 0)
    rc = ex.get("rc")
    res = {"ok": True, "crash": False, "rc": rc, "apps": []}
    if at and at > handled:
        try:                       # one decision per exit record, whatever it was
            STATE.mkdir(parents=True, exist_ok=True)
            HANDLED.write_text(str(at))
        except OSError:
            pass
        apps = [str(x) for x in prev.get("open", [])]
        recent = (time.time() - at) < 900
        if isinstance(rc, int) and rc not in CLEAN_RC and apps and recent:
            res.update({"crash": True, "apps": apps})
    return out(res)


CRASH_FLAG = CONF / "crashd.disabled"


def _crashd_unit(verb: str) -> str:
    """Start/stop the user unit that nyxus_crashd.py runs under. The daemon exits on its own when the flag
    appears (it checks every 2 s), and its unit has ConditionPathExists=!flag, so only "on" has to start it."""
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


# ── Q-035 · crash report: one readable, local report ─────────────────────────────────────────────────
def _mask(text: str) -> str:
    """Home path, user name and host name out of anything that may be shared."""
    home = str(HOME)
    home_real = str(HOME.resolve())
    user = os.environ.get("USER") or os.environ.get("LOGNAME") or HOME.name
    try:
        host = os.uname().nodename
    except OSError:
        host = ""
    t = text
    for h in sorted({home, home_real}, key=len, reverse=True):
        if h and h != "/":
            t = t.replace(h, "~")
    if user and len(user) > 2:
        t = re.sub(r"\b%s\b" % re.escape(user), "<user>", t)
    if host and len(host) > 2:
        t = re.sub(r"\b%s\b" % re.escape(host), "<host>", t)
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
        if path.is_symlink() or not path.is_file():
            return []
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
    pid_ok = bool(re.fullmatch(r"[0-9]+", pid))
    comm = str(d.get("comm") or os.path.basename(str(d.get("exe") or "")) or "unknown")
    ts = _digest_ts(d)
    when = "unknown"
    if ts:
        try:
            when = datetime.fromtimestamp(ts).strftime("%Y-%m-%d %H:%M:%S")
        except (ValueError, OSError, OverflowError):
            ts = 0.0
    cdc = os.environ.get("NYXUS_COREDUMPCTL") or "coredumpctl"
    jctl = os.environ.get("NYXUS_JOURNALCTL") or "journalctl"
    info = _run([cdc, "info", pid, "--no-pager"])[1] if pid_ok else ""

    def field(name: str) -> str:
        for line in info.splitlines():
            s2 = line.strip()
            if s2.startswith(name + ":"):
                return s2.split(":", 1)[1].strip()
        return ""
    frames = [ln.strip() for ln in info.splitlines() if re.match(r"\s*#\d+\s", ln)][:25]
    storage = field("Storage")
    core = "kept (%s)" % storage if storage and "missing" not in storage and "none" not in storage.lower() else "not kept"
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
        jl = _run([jctl, "--user", "--no-pager", "-o", "short-iso", "-n", "60",
                   "--since", "@%d" % int(ts - 120), "--until", "@%d" % int(ts + 5)])[1]
        jl_lines = [ln for ln in jl.splitlines() if ln.strip()][-60:]
        lines += jl_lines if jl_lines else ["(nothing was logged in that window)"]
        if pid_ok:
            pj = _run([jctl, "--no-pager", "-o", "short-iso", "-n", "30", "_PID=%s" % pid])[1]
            pj_lines = [ln for ln in pj.splitlines() if ln.strip() and "No entries" not in ln][-30:]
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
              "Full detail : coredumpctl info %s" % pid if pid_ok else "Full detail : coredumpctl list"]
    text = _mask("\n".join(str(x) for x in lines))
    return {"app": comm, "when": when, "signal": sig, "pid": pid, "frames": len(frames), "core": core, "text": text}


def cmd_crash_report(a) -> int:
    target = a[0] if a else "last"
    if target == "last":
        try:
            js = [p for p in sorted(CRASH.glob("*.json")) if not p.is_symlink() and p.is_file()]
        except OSError:
            js = []
        if not js:
            return out({"ok": False, "error": "There are no crash reports on this computer."})
        f = js[-1].resolve()
        if f.parent != CRASH.resolve() or f.suffix != ".json":
            return out({"ok": False, "error": "not a crash digest"})
    else:
        if not target:
            return out({"ok": False, "error": "not a crash digest"})
        p = Path(target)
        if p.is_symlink():
            return out({"ok": False, "error": "not a crash digest"})
        f = p.resolve()
        if f.parent != CRASH.resolve() or f.suffix != ".json" or (f.exists() and not f.is_file()):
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


VERBS = {"crash-reports": cmd_crash_reports, "points": cmd_points, "settings-archive": cmd_settings_archive,
         "settings-archives": cmd_settings_archives, "settings-restore": cmd_settings_restore,
         "crashes": cmd_crashes, "crash-text": cmd_crash_text, "crash-report": cmd_crash_report,
         "boot-state": cmd_boot_state, "session-save": cmd_session_save, "session-check": cmd_session_check}

if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in VERBS:
        sys.stderr.write("usage: recovery-io.py {%s}\n" % "|".join(VERBS))
        sys.exit(2)
    sys.exit(VERBS[sys.argv[1]](sys.argv[2:]))
