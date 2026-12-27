#!/usr/bin/env python3
"""Nyxus Terminal engine (Q-022): Settings > Apps > Terminal and `nyxus-terminal`.

Ghostty is the terminal. It has tabs, splits and search of its own; what Nyxus adds is a small
settings layer on top of its config and named PROFILES.

  settings -> ~/.config/nyxus/terminal/user.conf      (the base config's last include)
  profile  -> ~/.config/nyxus/terminal/profiles/<id>.conf  (loaded on top, per launch)
  profiles list -> ~/.config/nyxus/terminal/profiles.json
  one launcher entry per profile -> ~/.local/share/applications/nyxus-terminal-<id>.desktop

Commands (all print one JSON object, except `conf-path` / `launch-args`):
  state                       settings, profiles, installed fonts, running terminals
  apply [--settings JSON]     write user.conf from the settings (JSON given, else settings.json) and
                              tell running terminals to reload (SIGUSR2)
  fonts                       installed monospace families
  profile-save JSON           create or update a profile (the id is made from the name when absent)
  profile-delete ID
  profile-default ID          which profile Super+Return and the taskbar start
  conf-path [ID]              path of the config a launch should load ("" for the default profile)
  launch-args [ID]            the ghostty arguments for a profile, one per line
Everything is stdlib. Paths come from HOME / XDG_* so a test can point them at a scratch dir.
"""
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nyxus_safe as _safe  # noqa: E402  (a file that can not be read is never written over)

HOME = os.path.expanduser("~")
CFG = os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config")
DATA = os.environ.get("XDG_DATA_HOME") or os.path.join(HOME, ".local", "share")
NX = os.path.join(CFG, "nyxus")
TDIR = os.path.join(NX, "terminal")
USER_CONF = os.path.join(TDIR, "user.conf")
PROFILES_JSON = os.path.join(TDIR, "profiles.json")
PROFILE_DIR = os.path.join(TDIR, "profiles")
SETTINGS = os.path.join(NX, "settings.json")
APPS = os.path.join(DATA, "applications")

DEFAULT_FONT = "JetBrains Mono Nerd Font"

# setting key -> (default, kind, allowed)  — every key is NEW with a default (no migration)
DEFAULTS = {
    "term_font": ("", "str", None),                 # "" = the shipped face
    "term_font_size": (12, "int", (8, 32)),
    "term_opacity": (88, "int", (30, 100)),         # percent; below 100 the desktop shows through. See base_opacity()
    "term_padding": (16, "int", (0, 40)),
    # "auto" = what the terminal does by itself: a thin bar at the prompt, a block inside programs
    "term_cursor": ("auto", "str", ("auto", "block", "bar", "underline", "block_hollow")),
    "term_cursor_blink": ("auto", "str", ("auto", "on", "off")),
    "term_tab_bar": ("auto", "str", ("auto", "always", "never")),
    "term_new_tab": ("current", "str", ("current", "end")),
    "term_scrollback": (10000, "int", (1000, 100000)),
    "term_copy_on_select": ("primary", "str", ("off", "primary", "clipboard", "both")),
    "term_confirm_close": (False, "bool", None),
    "term_default_profile": ("default", "str", None),
}
# Ghostty's shell integration draws a thin bar at the prompt whatever cursor-style says; a chosen shape is for there too.
CURSOR_EVERYWHERE = "shell-integration-features = no-cursor"
WINE_BED = "#701848"        # Theme.wineLine
CURSOR_COLORS = {            # profile accent -> cursor colour. T-0209: the look's own (white, wine) and the "ok" green
    "white": "#FFFFFF", "wine": "#9D3A6F", "green": "#2cf597",
}
OLD_ACCENTS = {"ice": "white", "copper": "wine", "violet": "wine"}     # a profile saved before 2.0: read as today's colour


def _clamp(v, lo, hi):
    return max(lo, min(hi, v))


def base_opacity():
    """The opacity nobody has chosen yet: what the account's own ghostty config says. That is 88 in the shipped one and
    100 in the one 1.0 brought. An update leaves that file alone, so opening Settings must not make an older terminal
    see-through. A config without the line has ghostty's own default, 100; without any config it is the shipped 88."""
    default, _, (lo, hi) = DEFAULTS["term_opacity"]
    pct = None
    for name in ("config.ghostty", "config"):               # the order ghostty reads them in; the last one wins
        try:
            with open(os.path.join(CFG, "ghostty", name), encoding="utf-8", errors="replace") as f:
                found = re.findall(r"^[ \t]*background-opacity[ \t]*=[ \t]*([0-9]*\.?[0-9]+)[ \t]*$", f.read(), re.M)
        except OSError:
            continue
        pct = int(round(float(found[-1]) * 100)) if found else pct or 100
    return _clamp(pct, lo, hi) if pct is not None else default


def normalise(raw):
    """Settings dict (any garbage) -> a complete, valid settings dict."""
    out = {}
    raw = raw if isinstance(raw, dict) else {}
    for k, (d, kind, allowed) in DEFAULTS.items():
        if k == "term_opacity":
            d = base_opacity()
        v = raw.get(k, d)
        if kind == "int":
            try:
                v = int(round(float(v)))
            except (TypeError, ValueError):
                v = d
            v = _clamp(v, allowed[0], allowed[1])
        elif kind == "bool":
            v = bool(v) if isinstance(v, bool) else str(v).lower() in ("1", "true", "yes", "on")
        else:
            v = str(v) if v is not None else d
            if allowed and v not in allowed:
                v = d
        out[k] = v
    out["term_font"] = _clean_line(out["term_font"])
    out["term_default_profile"] = _slug(out["term_default_profile"]) or "default"
    return out


def _clean_line(s):
    """A value that goes on ONE config line: no newlines, no leading/trailing space."""
    return re.sub(r"[\r\n\x00]+", " ", str(s)).strip()


def _slug(s):
    return re.sub(r"[^a-z0-9]+", "-", str(s).lower()).strip("-")[:32]


def read_settings():
    try:
        with open(SETTINGS, encoding="utf-8") as f:
            return normalise(json.load(f))
    except (OSError, ValueError):
        return normalise({})


def _opacity(pct):
    return ("%.2f" % (pct / 100.0)).rstrip("0").rstrip(".") if pct < 100 else "1"


def render_user_conf(s):
    """The drop-in the base config includes last. Every line is a ghostty key; nothing else."""
    s = normalise(s)
    font = s["term_font"] or DEFAULT_FONT
    pad = s["term_padding"]
    lines = [
        "# GENERATED by Settings > Apps > Terminal (terminal-io.py). Edit there, not here.",
        # font-family is a LIST in ghostty: a plain line only adds a fallback after the base
        # config's font. The empty value clears the list first, so the chosen font is THE font.
        'font-family = ""',
        "font-family = %s" % font,
        "font-size = %d" % s["term_font_size"],
        "background-opacity = %s" % _opacity(s["term_opacity"]),
        "window-padding-x = %d" % pad,
        "window-padding-y = %d" % max(0, pad * 3 // 4),
        "cursor-style = %s" % ("block" if s["term_cursor"] == "auto" else s["term_cursor"]),
        "window-show-tab-bar = %s" % s["term_tab_bar"],
        "window-new-tab-position = %s" % s["term_new_tab"],
        "scrollback-limit-lines = %d" % s["term_scrollback"],
        "confirm-close-surface = %s" % ("true" if s["term_confirm_close"] else "false"),
        "copy-on-select = %s" % {"off": "none", "primary": "primary", "clipboard": "clipboard", "both": "both"}[s["term_copy_on_select"]],
    ]
    if s["term_cursor"] != "auto":
        lines.append(CURSOR_EVERYWHERE)
    if s["term_cursor_blink"] != "auto":
        lines.append("cursor-style-blink = %s" % ("true" if s["term_cursor_blink"] == "on" else "false"))
    return "\n".join(lines) + "\n"


# ── profiles ───────────────────────────────────────────────────────────────
PROFILE_KEYS = ("id", "name", "font", "size", "opacity", "cursor", "accent", "command", "cwd")


def clean_profile(p):
    p = p if isinstance(p, dict) else {}
    name = _clean_line(p.get("name", ""))[:40]
    if not name:
        raise ValueError("A profile needs a name.")
    pid = _slug(p.get("id") or name)
    if not pid or pid == "default":
        raise ValueError("That name is taken by the built-in profile.")
    out = {"id": pid, "name": name}
    out["font"] = _clean_line(p.get("font", ""))
    try:
        size = int(round(float(p.get("size", 0) or 0)))
    except (TypeError, ValueError):
        size = 0
    out["size"] = _clamp(size, 8, 32) if size else 0          # 0 = same as the settings
    try:
        op = int(round(float(p.get("opacity", 0) or 0)))
    except (TypeError, ValueError):
        op = 0
    out["opacity"] = _clamp(op, 30, 100) if op else 0
    out["cursor"] = p.get("cursor") if p.get("cursor") in ("block", "bar", "underline", "block_hollow") else ""
    accent = p.get("accent") if isinstance(p.get("accent"), str) else ""
    accent = OLD_ACCENTS.get(accent, accent)
    out["accent"] = accent if accent in CURSOR_COLORS else ""
    out["command"] = _clean_line(p.get("command", ""))[:200]
    cwd = _clean_line(p.get("cwd", ""))[:300]
    out["cwd"] = cwd
    return out


def render_profile_conf(p):
    lines = ["# GENERATED profile \"%s\" (terminal-io.py). Loaded on top of the base config." % p["name"]]
    if p["font"]:
        lines.append('font-family = ""')         # clear the list (see render_user_conf), then the font
        lines.append("font-family = %s" % p["font"])
    if p["size"]:
        lines.append("font-size = %d" % p["size"])
    if p["opacity"]:
        lines.append("background-opacity = %s" % _opacity(p["opacity"]))
    if p["cursor"]:
        lines += ["cursor-style = %s" % p["cursor"], CURSOR_EVERYWHERE]
    if p["accent"]:
        lines.append("cursor-color = %s" % CURSOR_COLORS[p["accent"]])
        if p["accent"] == "wine":
            # Theme.wineLine: the wine accent's selection bed. The other accents keep the base
            # config's own selection colour, so no new colour is introduced.
            lines.append("selection-background = %s" % WINE_BED)
    if p["command"]:
        lines.append("command = %s" % p["command"])
    if p["cwd"]:
        lines.append("working-directory = %s" % p["cwd"])
    lines.append("title = %s" % p["name"])
    return "\n".join(lines) + "\n"


def _is_list(d):
    return isinstance(d, list)


def load_profiles(change=False):
    """The profiles, by nyxus_safe's rules (T-0151). `change`: a save follows, so a damaged list is set aside now, and a
    copy is kept of one with entries that are no profiles, or with more in them than this program knows."""
    raw, note = _safe.read_json(Path(PROFILES_JSON), validate=_is_list, look=not change)
    out, lost = [], False
    for p in raw or []:
        try:
            c = clean_profile(p)
        except (ValueError, TypeError, OverflowError):
            lost = True
            continue
        renamed = p.get("accent") in tuple(OLD_ACCENTS)      # nothing is lost by a colour's new name
        lost = lost or any(c.get(k) != v for k, v in p.items() if not (renamed and k == "accent"))
        out.append(c)
    if change and lost:
        note = _safe.keep_copy(Path(PROFILES_JSON))
    if change and note:
        _safe.tell("Terminal", note)
    return out


def _atomic_write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".tmp-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def save_profiles(profiles):
    err = _safe.write_json(Path(PROFILES_JSON), profiles, indent=1, mode=0o600, validate=_is_list)
    if err:
        raise ValueError(err)
    os.makedirs(PROFILE_DIR, exist_ok=True)
    keep = set()
    changed = False
    for p in profiles:
        path, text = os.path.join(PROFILE_DIR, p["id"] + ".conf"), render_profile_conf(p)
        try:
            with open(path, encoding="utf-8") as f:
                if f.read() == text:
                    keep.add(p["id"])
                    continue
        except OSError:
            pass
        _atomic_write(path, text)
        changed = True
        keep.add(p["id"])
    if changed:
        # a terminal opened with an edited profile picks the change up now (apply_settings leaves
        # running terminals alone when user.conf itself did not change)
        reload_running()
    try:
        sync_desktop(profiles)
    except OSError as e:
        # the profile itself is saved; only its Start entry could not be written
        return "The profile is saved, but its Start entry could not be written: %s" % (e.strerror or e)
    return ""


def desktop_text(p):
    exe = "nyxus-terminal --profile %s" % p["id"]
    return ("[Desktop Entry]\nVersion=1.0\nType=Application\nName=Terminal · %s\n"
            "Comment=Terminal with the \"%s\" profile\nExec=%s\nIcon=com.mitchellh.ghostty\n"
            "Categories=System;TerminalEmulator;\nStartupNotify=true\n"
            "X-Nyxus-Terminal-Profile=%s\n" % (p["name"], p["name"], exe, p["id"]))


def sync_desktop(profiles):
    """One entry per profile. Only files WE wrote (the marker key) are ever replaced or removed."""
    os.makedirs(APPS, exist_ok=True)
    want = {"nyxus-terminal-%s.desktop" % p["id"]: desktop_text(p) for p in profiles}
    for fn in os.listdir(APPS):
        if fn.startswith("nyxus-terminal-") and fn.endswith(".desktop") and fn not in want:
            path = os.path.join(APPS, fn)
            try:
                if "X-Nyxus-Terminal-Profile=" in open(path, encoding="utf-8").read():
                    os.unlink(path)
            except OSError:
                pass
    for fn, text in want.items():
        _atomic_write(os.path.join(APPS, fn), text)


def profile_save(p):
    p = clean_profile(p)
    with _safe.locked(Path(PROFILES_JSON)):
        return p, _put_profile(p)


def _put_profile(p):
    profiles = load_profiles(change=True)
    for i, q in enumerate(profiles):
        if q["id"] == p["id"]:
            profiles[i] = p
            break
    else:
        if len(profiles) >= 12:
            raise ValueError("Twelve profiles is the limit. Remove one first.")
        profiles.append(p)
    return save_profiles(profiles)


def profile_delete(pid):
    """Forget a profile. Its generated .conf stays on disk on purpose: a terminal that was opened
    with it keeps that file on its command line, and its next config reload must still find it
    (a missing file makes ghostty show a 'Configuration Errors' dialog)."""
    pid = _slug(pid)
    with _safe.locked(Path(PROFILES_JSON)):
        warn = save_profiles([q for q in load_profiles(change=True) if q["id"] != pid])
    return pid, warn


def conf_path(pid):
    pid = _slug(pid or "")
    if not pid or pid == "default":
        return ""
    for p in load_profiles():
        if p["id"] == pid:
            # written again when it is missing or older than this program: a cursor saved as cyan opens as white
            path, text = os.path.join(PROFILE_DIR, pid + ".conf"), render_profile_conf(p)
            try:
                with open(path, encoding="utf-8") as f:
                    fresh = f.read() == text
            except (OSError, UnicodeDecodeError):
                fresh = False
            if not fresh:
                _atomic_write(path, text)
            return path
    raise ValueError("No profile called %s." % pid)


def launch_args(pid):
    # a profile gets its own process: the single-instance D-Bus path would reuse the running
    # terminal's config and ignore the profile
    path = conf_path(pid)
    return ["--gtk-single-instance=false", "--config-file=" + path] if path else []


# ── running terminals + reload ─────────────────────────────────────────────
def running_terminals():
    pids = []
    me = os.getuid()
    try:
        names = os.listdir("/proc")
    except OSError:
        return pids
    for n in names:
        if not n.isdigit():
            continue
        try:
            if os.stat("/proc/%s" % n).st_uid != me:
                continue
            with open("/proc/%s/comm" % n) as f:
                if f.read().strip() == "ghostty":
                    pids.append(int(n))
        except OSError:
            continue
    return pids


def reload_running():
    done = []
    if os.environ.get("NYXUS_TERM_NO_RELOAD"):
        return done
    for pid in running_terminals():
        try:
            os.kill(pid, signal.SIGUSR2)        # ghostty reloads its config on SIGUSR2
            done.append(pid)
        except OSError:
            pass
    return done


def apply_settings(s):
    s = normalise(s)
    text = render_user_conf(s)
    # the default profile rides on the base config, so every plain launch (Super+Return, the taskbar
    # pin) gets it; a profile that was removed falls back to the plain settings
    for p in load_profiles():
        if p["id"] == s["term_default_profile"]:
            text += render_profile_conf(p).replace("title = %s\n" % p["name"], "")
    try:
        with open(USER_CONF, encoding="utf-8") as f:
            same = f.read() == text
    except OSError:
        same = False
    # opening the page re-applies the settings: when nothing changed, the file is left alone and no
    # running terminal is told to reload
    if not same:
        _atomic_write(USER_CONF, text)
    problems = validate()
    return {"conf": USER_CONF, "reloaded": 0 if same else len(reload_running()), "changed": not same,
            "valid": not problems, "problems": problems}


def validate():
    """Ask ghostty itself whether the config it will read is valid; its complaints, if any."""
    if os.environ.get("NYXUS_TERM_NO_VALIDATE"):
        return []
    try:
        r = subprocess.run(["ghostty", "+validate-config"], capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.SubprocessError):
        return []
    if r.returncode == 0:
        return []
    return [l.strip() for l in (r.stderr + r.stdout).splitlines() if l.strip()][:6]


def fonts():
    try:
        r = subprocess.run(["fc-list", ":spacing=mono", "family"], capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.SubprocessError):
        return []
    fam = set()
    for line in r.stdout.splitlines():
        name = line.split(",")[0].strip()
        if name:
            fam.add(name)
    return sorted(fam, key=str.lower)


def state():
    s = read_settings()
    why = _safe.unreadable(Path(PROFILES_JSON))
    if why:
        _safe.tell("Terminal", why)
    return {"ok": True, "settings": s, "base_opacity": base_opacity(), "profiles": load_profiles(), "fonts": fonts(),
            "running": len(running_terminals()), "conf": USER_CONF,
            "installed": subprocess.run(["sh", "-c", "command -v ghostty"], capture_output=True).returncode == 0}


def _arg_json(argv, flag="--settings"):
    if flag in argv:
        i = argv.index(flag)
        return json.loads(argv[i + 1])
    return None


def main(argv):
    cmd = argv[0] if argv else "state"
    try:
        if cmd == "state":
            out = state()
        elif cmd == "apply":
            given = _arg_json(argv)
            out = dict(apply_settings(given if given is not None else read_settings()), ok=True)
        elif cmd == "fonts":
            out = {"ok": True, "fonts": fonts()}
        elif cmd == "profile-save":
            prof, warn = profile_save(json.loads(argv[1]))
            out = {"ok": True, "profile": prof, "warning": warn}
        elif cmd == "profile-delete":
            pid, warn = profile_delete(argv[1])
            out = {"ok": True, "id": pid, "warning": warn}
        elif cmd == "profile-default":
            pid = _slug(argv[1]) or "default"
            if pid != "default" and pid not in [p["id"] for p in load_profiles()]:
                raise ValueError("No profile called %s." % pid)
            s = read_settings()
            out = {"ok": True, "id": pid, "settings": dict(s, term_default_profile=pid)}
        elif cmd == "conf-path":
            print(conf_path(argv[1] if len(argv) > 1 else ""))
            return 0
        elif cmd == "launch-args":
            print("\n".join(launch_args(argv[1] if len(argv) > 1 else "")))
            return 0
        else:
            raise ValueError("unknown command %s" % cmd)
    except (ValueError, IndexError, OSError) as e:
        print(json.dumps({"ok": False, "error": str(e) or e.__class__.__name__}))
        return 1
    print(json.dumps(out))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
