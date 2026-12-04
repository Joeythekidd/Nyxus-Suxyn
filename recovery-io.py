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
def _mask(text: str) -> str:
    """Home path, user name and host name out of anything that may be shared."""
    home = str(HOME)
    user = os.environ.get("USER") or HOME.name
    try:
        host = os.uname().nodename
    except OSError:
        host = ""
    t = text.replace(home, "~")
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
    done, manifest = [], {"made": int(time.time()), "categories": [c["id"] for c in cats], "entries": []}
    try:
        (bundle / "files").mkdir(parents=True)
        for cat in cats:
            for src in _cat_files(cat):
                rel = "%s/%s" % (cat["id"], src.name)
                dst = bundle / "files" / rel
                if cat["how"] == "copy":
                    dst.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(src, dst)
                else:
                    _move(src, dst)
                    if cat["how"] == "blank":
                        src.write_text("# Reset by Nyxus Recovery on %s. Your earlier file is kept in\n# %s\n"
                                       % (time.strftime("%Y-%m-%d %H:%M"), _shown(dst)), encoding="utf-8")
                entry = {"cat": cat["id"], "how": cat["how"], "path": str(src), "kept": rel}
                manifest["entries"].append(entry)
                done.append(entry)
        tmp = bundle / "manifest.json.tmp"
        tmp.write_text(json.dumps(manifest, indent=1), encoding="utf-8")
        os.replace(tmp, bundle / "manifest.json")
    except OSError as e:
        # put back whatever was already moved, so a failed reset changes nothing
        for entry in reversed(done):
            try:
                if entry["how"] != "copy":
                    _move(bundle / "files" / entry["kept"], Path(entry["path"]))
            except OSError:
                pass
        return out({"ok": False, "error": "Nothing was reset: %s" % (e.strerror or e), "bundle": str(bundle)})
    return out({"ok": True, "bundle": str(bundle), "name": bundle.name, "files": len(done),
                "settings": "settings" in manifest["categories"]})


def _bundles() -> list:
    items = []
    try:
        for b in sorted(RESETS.glob("reset-*"), reverse=True):
            m = b / "manifest.json"
            if not m.is_file():
                continue
            try:
                d = json.loads(m.read_text(encoding="utf-8"))
            except (OSError, ValueError):
                continue
            items.append({"path": str(b), "name": b.name, "when": time.strftime("%Y-%m-%d %H:%M", time.localtime(d.get("made", 0))),
                          "categories": d.get("categories", []), "files": len(d.get("entries", [])),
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
    try:
        man = json.loads((b / "manifest.json").read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        return out({"ok": False, "error": "the reset's list could not be read (%s)" % e})
    back, after = 0, b / ("after-reset-%s" % time.strftime("%Y%m%d-%H%M%S"))
    try:
        for entry in man.get("entries", []):
            kept = b / "files" / entry["kept"]
            dest = Path(entry["path"])
            roots = (HOME.resolve(), HYPR_CONF.resolve())        # only where a reset ever takes files from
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
    return out({"ok": True, "files": back, "settings": "settings" in man.get("categories", [])})


VERBS = {"points": cmd_points, "settings-archive": cmd_settings_archive,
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
