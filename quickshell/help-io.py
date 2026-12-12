#!/usr/bin/env python3
"""Dump Help topics for Help.qml. Same book as GTK nyxus_help_content.py."""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

# nyxus_help_content ships next to this file. It used to be imported from
# /opt/nyxus, a tree on the developer's machine that nothing in this
# repository installs, with /opt inserted at sys.path[0]. Everywhere else
# the import raised ModuleNotFoundError and Help never opened — 23 topics
# written for exactly the person who needed them, reaching nobody.
#
# sys.path[0] is already this script's directory. /opt is appended as a
# fallback only, so the shipped book is the one that gets read.
_OPT = "/opt/nyxus"
if Path(_OPT).is_dir() and _OPT not in sys.path:
    sys.path.append(_OPT)
from nyxus_help_content import BY_SLUG, CATEGORIES, TOPICS  # noqa: E402


def _ordered():
    """Topics grouped by CATEGORIES order (declaration order inside each)."""
    cats = list(CATEGORIES)
    return sorted(TOPICS, key=lambda t: cats.index(t.category) if t.category in cats else len(cats))


def cmd_list() -> None:
    topics = [{
        "slug": t.slug,
        "title": t.title,
        "category": t.category,
        "summary": getattr(t, "summary", "") or "",
    } for t in _ordered()]
    json.dump({"ok": True, "categories": list(CATEGORIES), "topics": topics}, sys.stdout)


# The page text carries this placeholder where the old GTK toolkit's shortcut
# table went. The Quickshell windows share one frame (AppWindow), so say what
# that frame actually binds.
_APPKIT = ("@APPKIT_SHORTCUTS@",
           "* **Esc** — close the window\n"
           "* **F1** — open Help at this app's page\n"
           "* **?** in the title bar — the same, with the mouse")


def cmd_page(slug: str) -> None:
    t = BY_SLUG.get(slug)
    if t is None:
        json.dump({"ok": False, "error": "unknown topic"}, sys.stdout)
        return
    json.dump({
        "ok": True,
        "slug": t.slug,
        "title": t.title,
        "category": t.category,
        "body": (t.body or "").replace(_APPKIT[0], _APPKIT[1]),
    }, sys.stdout)


_MD = re.compile(r"[#*_`>\\]|\[|\]")


def _plain(text: str) -> str:
    return re.sub(r"\s+", " ", _MD.sub("", text)).strip()


# help-tips: a tip is ONE existing bullet of an existing topic that names a shortcut ("**Super** + **E** for Files ..."
# or "**Super** + **A** — the side panel"), shown as it already reads there; nothing is written for it. The order is the
# book's own, so the same install always yields the same list (the Help home picks today's by date).
_TIP = re.compile(r"^\* \*\*(?:Super|Ctrl|Alt|Shift)\*\*(?: \+ \*\*[^*]+\*\*)*\s+\S.{8,}[^,;:\s]$")


def tips_from(topics) -> list[dict]:
    out = []
    for t in topics:
        if t.category == "What's new":
            continue
        lines = (t.body or "").splitlines()
        for i, line in enumerate(lines):
            if not line.startswith("* "):
                continue
            joined = line.strip()
            k = i + 1
            while k < len(lines) and lines[k].startswith("  ") and lines[k].strip():     # a bullet wrapped over lines
                joined += " " + lines[k].strip()
                k += 1
            if _TIP.match(joined):
                out.append({"slug": t.slug, "title": t.title, "text": _plain(joined[2:])})
    return out


def cmd_tips() -> None:
    json.dump({"ok": True, "tips": tips_from(_ordered())}, sys.stdout)


def _snippet(body: str, words: list[str], width: int = 110) -> str:
    """A short piece of the page around the first word that appears in it."""
    body = re.sub(r"^\s*#[^\n]*\n", "", body, count=1)       # the page's own title line
    flat = _plain(body)
    low = flat.lower()
    pos = min((p for p in (low.find(w) for w in words) if p >= 0), default=-1)
    if pos < 0:
        return ""
    start = max(0, pos - width // 3)
    end = min(len(flat), start + width)
    piece = flat[start:end].strip()
    return ("…" if start > 0 else "") + piece + ("…" if end < len(flat) else "")


def cmd_search(query: str, limit: int = 30) -> None:
    """Full-text search over every page (title, summary, keywords, body).
    Every word must appear somewhere on the page; title hits rank first,
    then summary / keywords, then how often the words occur in the body."""
    words = [w for w in query.lower().split() if w]
    if not words:
        json.dump({"ok": True, "query": query, "hits": []}, sys.stdout)
        return
    ranked = []
    for i, t in enumerate(_ordered()):
        title, summ = t.title.lower(), (t.summary or "").lower()
        kw, body = (t.keywords or "").lower(), (t.body or "").lower()
        hay = " ".join((title, summ, kw, t.slug, body))
        if not all(w in hay for w in words):
            continue
        score = 0
        for w in words:
            score += 100 if w in title else 0
            score += 40 if w in summ else 0
            score += 30 if w in kw else 0
            score += min(body.count(w), 10)
        ranked.append((-score, i, t))
    ranked.sort(key=lambda r: (r[0], r[1]))
    hits = [{
        "slug": t.slug, "title": t.title, "category": t.category,
        "snippet": _snippet(t.body or "", words) or (t.summary or ""),
    } for _, _, t in ranked[:limit]]
    json.dump({"ok": True, "query": query, "hits": hits, "total": len(ranked)}, sys.stdout)


# ── LIVE KEYBOARD SHORTCUTS (2026-12-01) ─────────────────────────────────────
# The shortcut page used to be prose written by hand, which goes stale the day a
# bind changes. This reads what the compositor is really listening for
# (`hyprctl binds -j`) and says each one in plain words.
_MODS = [(64, "Super"), (4, "Ctrl"), (8, "Alt"), (1, "Shift")]
_KEYNAMES = {
    "Return": "Enter", "space": "Space", "Escape": "Esc", "Print": "PrtSc", "Delete": "Del", "BackSpace": "Backspace",
    "left": "←", "right": "→", "up": "↑", "down": "↓", "Left": "←", "Right": "→", "Up": "↑", "Down": "↓",
    "grave": "`", "minus": "-", "equal": "=", "comma": ",", "period": ".", "slash": "/", "semicolon": ";",
    "bracketleft": "[", "bracketright": "]", "backslash": "\\", "apostrophe": "'", "Tab": "Tab",
    "mouse:272": "Left button", "mouse:273": "Right button", "mouse:274": "Middle button",
    "mouse_down": "Wheel down", "mouse_up": "Wheel up", "Prior": "PgUp", "Next": "PgDn",
    "XF86AudioRaiseVolume": "Volume up key", "XF86AudioLowerVolume": "Volume down key", "XF86AudioMute": "Mute key",
    "XF86AudioMicMute": "Mic mute key", "XF86AudioPlay": "Play/Pause key", "XF86AudioPause": "Pause key",
    "XF86AudioNext": "Next track key", "XF86AudioPrev": "Previous track key", "XF86AudioStop": "Stop key",
    "XF86MonBrightnessUp": "Brightness up key", "XF86MonBrightnessDown": "Brightness down key",
    "XF86KbdBrightnessUp": "Keyboard light up key", "XF86KbdBrightnessDown": "Keyboard light down key",
    "XF86Calculator": "Calculator key", "XF86PowerOff": "Power key", "XF86Sleep": "Sleep key",
    "XF86Battery": "Battery key", "XF86Display": "Display key", "XF86Launch1": "Performance key", "XF86WLAN": "Wi-Fi key",
    "switch:on:Lid Switch": "Closing the lid", "switch:off:Lid Switch": "Opening the lid",
}
_DIRS = {"l": "left", "r": "right", "u": "up", "d": "down"}
_NYX = {  # qs ipc call nyxus <fn>
    "launcher": "Open Start", "taskview": "Task view — every open window", "flyout": "Quick settings",
    "power": "Power menu", "settings": "Open Settings", "pulldown": "Quick Workspace (top drop-down)",
    "condition": "Open Condition", "clock": "Clock pop-up", "emoji": "Emoji picker", "closeAll": "Close every panel",
    "minimize": "Minimize the window", "notes": "Open Notes", "calculator": "Open Calculator", "media": "Open Media",
    "files": "Open Files", "store": "Open Store", "reader": "Open Reader", "calendar": "Open Calendar",
    "viewer": "Open Photos", "archive": "Open Archive", "weather": "Open Weather", "clockapp": "Open Clock",
    "screenshot": "Open Screenshot", "help": "Open Help", "brain": "Open Brain", "hardware": "Open Hardware",
    "sysmon": "Open Monitor", "release": "Release every overlay", "barHold": "Keep the bar up",
}
_CMDS = [  # (regex on the command line, words, group)
    (r"nyxus-dream", "Dream mode (ambient screen)", "Look"),
    (r"nyxus-house carry", "House: carry the window to another room", "TV and house"),
    # audit b3 (2026-12-02): the window switcher and snap layouts
    (r"nyxus-alttab next-app", "Switch between the windows of this app", "Windows"),
    (r"nyxus-alttab prev-app", "Switch between the windows of this app (backwards)", "Windows"),
    (r"nyxus-alttab next", "Switch windows", "Windows"),
    (r"nyxus-alttab prev", "Switch windows (backwards)", "Windows"),
    (r"nyxus-alttab sticky", "Switch windows — the switcher stays open", "Windows"),
    (r"winsnap layouts", "Snap layouts for this window", "Windows"),
    (r"nyxus-snap-window left", "Snap the window to the left half", "Windows"),
    (r"nyxus-snap-window right", "Snap the window to the right half", "Windows"),
    (r"nyxus-snap-window up", "Maximize the window", "Windows"),
    (r"nyxus-snap-window down", "Restore / minimize the window", "Windows"),
    (r"nyxus-snap-window tl", "Snap the window to the top-left corner", "Windows"),
    (r"nyxus-snap-window tr", "Snap the window to the top-right corner", "Windows"),
    (r"nyxus-snap-window bl", "Snap the window to the bottom-left corner", "Windows"),
    (r"nyxus-snap-window br", "Snap the window to the bottom-right corner", "Windows"),
    (r"nyxus-show-desktop xray", "Peek through the windows at the desktop", "Windows"),
    (r"nyxus-show-desktop", "Show the desktop", "Windows"),
    (r"nyxus-minimize", "Minimize the window", "Windows"),
    (r"nyxus-freeform", "Freeform windows on / off", "Windows"),
    (r"nyxus-tint", "Window tint on / off", "Windows"),
    (r"hyprctl dispatch exit", "Sign out", "System"),
    (r"loginctl terminate-session", "Leave arcade mode", "System"),
    (r"nyxus-powermenu|wlogout", "Power menu", "System"),
    (r"nyxus-focusmode", "Focus mode on / off", "System"),
    (r"nyxus-gamemode", "Game mode on / off", "System"),
    (r"nyxus-fan-mode", "Change the fan mode", "System"),
    (r"nyxus-perf-cycle", "Change the performance mode", "System"),
    (r"nyxus-battery", "Battery status", "System"),
    (r"nyxus-display-key", "Switch displays", "Sound and screen"),
    (r"nyxus-wlan-key", "Wi-Fi on / off", "System"),
    (r"nyxus-sysmon", "Open Monitor", "Apps"),
    (r"/nyxus files|nyxus files", "Open Files", "Apps"),
    (r"nyxus-lens qr", "Scan a QR code on the screen", "Screenshots"),
    (r"nyxus-lens text", "Copy text from the screen", "Screenshots"),
    (r"nyxus-lens\.sh in", "Zoom in", "Sound and screen"),
    (r"nyxus-lens\.sh out", "Zoom out", "Sound and screen"),
    (r"nyxus-lens\.sh reset", "Reset the zoom", "Sound and screen"),
    (r"nyxus-clip toggle", "Record a screen clip: start / stop", "Screenshots"),
    (r"nyxus-clip scene", "Record a clip of one area", "Screenshots"),
    (r"nyxus-clip folder", "Open the clips folder", "Screenshots"),
    (r"nyxus-shader next", "Screen shader: next", "Look"),
    (r"nyxus-shader off", "Screen shader: off", "Look"),
    (r"nyxus-shader (\w+)", "Screen shader", "Look"),
    (r"nyxus-living", "Living wallpaper on / off", "Look"),
    (r"nyxus-wall-next", "Next wallpaper", "Look"),
    (r"nyxus-wall-cycle", "Wallpaper slideshow on / off", "Look"),
    (r"nyxus-wall-fx", "Wallpaper effects on / off", "Look"),
    (r"nyxus-accent-from-wallpaper", "Take the accent colour from the wallpaper", "Look"),
    (r"nyxus-galaxy-pulse", "Galaxy pulse", "Look"),
    (r"nyxus-beat toggle", "Beat reaction on / off", "Look"),
    (r"nyxus-sound toggle", "Interface sounds on / off", "Sound and screen"),
    (r"nyxus-games-tv", "TV: games", "TV and house"), (r"nyxus-neon-tv", "TV: neon visualizer", "TV and house"),
    (r"nyxus-pi-input", "TV: switch to the Pi", "TV and house"), (r"nyxus-tv-board", "TV: board", "TV and house"),
    (r"nyxus-tv-input", "TV: switch input", "TV and house"),
    (r"recording_hotkey", "Remote: record", "Apps"), (r"mimir-toggle", "Librarian (Mimir) on / off", "Apps"),
    (r"wpctl set-mute @DEFAULT_AUDIO_SOURCE@", "Mute the microphone", "Sound and screen"),
    (r"loginctl lock-session|hyprlock|nyxus-lock\b", "Lock the screen", "System"),
    (r"nyxus-clipboard", "Clipboard history", "Apps"),
    (r"nyxus-screenshot.*(region|area)|grim.*slurp|slurp", "Screenshot of an area", "Screenshots"),
    (r"nyxus-screenshot.*window", "Screenshot of a window", "Screenshots"),
    (r"nyxus-screenshot|grim\b", "Screenshot", "Screenshots"),
    (r"nyxus-settings (\S+)", None, "Apps"),
    (r"wpctl set-volume .*\+|pamixer -i|nyxus-volume .*up", "Volume up", "Sound and screen"),
    (r"wpctl set-volume .*-|pamixer -d|nyxus-volume .*down", "Volume down", "Sound and screen"),
    (r"wpctl set-mute @DEFAULT_AUDIO_SOURCE@|mic.*mute", "Mute the microphone", "Sound and screen"),
    (r"wpctl set-mute|pamixer -t|nyxus-volume .*mute", "Mute sound", "Sound and screen"),
    (r"brightness.*(up|\+|inc)", "Screen brighter", "Sound and screen"),
    (r"brightness.*(down|-|dec)", "Screen dimmer", "Sound and screen"),
    (r"playerctl.*play-pause", "Play / pause", "Sound and screen"),
    (r"playerctl.*next", "Next track", "Sound and screen"),
    (r"playerctl.*previous", "Previous track", "Sound and screen"),
    (r"\b(ghostty|kitty|foot|alacritty|wezterm)\b", "Open a terminal", "Apps"),
    (r"rofi -show run|wofi --show run", "Run a command", "Apps"),
    (r"rofi|wofi|apps-launcher", "App launcher", "Apps"),
    (r"\b(chromium|firefox|brave|google-chrome)\b", "Open the web browser", "Apps"),
    (r"\b(thunar|nautilus|dolphin)\b", "Open the file manager", "Apps"),
    (r"nyxus-shell-restart", "Restart the desktop shell", "System"),
    (r"systemctl suspend", "Sleep", "System"), (r"systemctl poweroff", "Shut down", "System"),
    (r"systemctl reboot", "Restart", "System"), (r"hyprpicker", "Colour picker", "Apps"),
]


def _keys(b: dict) -> str:
    mods = [n for bit, n in _MODS if int(b.get("modmask", 0)) & bit]
    k = str(b.get("key") or "")
    if not k and b.get("keycode"):
        k = "key %s" % b["keycode"]
    k = _KEYNAMES.get(k, k.upper() if len(k) == 1 else k)
    return "+".join(mods + [k])


def _say(b: dict) -> tuple[str, str]:
    d, a = str(b.get("dispatcher") or ""), str(b.get("arg") or "").strip()
    if d == "exec":
        m = re.search(r"qs ipc call nyxus (\w+)(?: (\S+))?", a)
        if m:
            return _NYX.get(m.group(1), "Shell: %s" % m.group(1)) + ((" › " + m.group(2)) if m.group(2) else ""), "Apps"
        m = re.search(r"qs ipc call (\w+) (\w+)(?: (\w+))?", a)
        if m:
            grp = "TV and house" if m.group(1) == "house" else "Apps"
            return "%s: %s%s" % (m.group(1).capitalize(), m.group(2), (" " + m.group(3)) if m.group(3) else ""), grp
        for rx, words, group in _CMDS:
            m = re.search(rx, a)
            if m:
                if words is None:
                    return "Settings › %s" % m.group(1).replace("-", " ").capitalize(), group
                return words, group
        short = re.sub(r"export PATH=(\"[^\"]*\"|\S+);?\s*", "", a)
        short = re.sub(r"^sh -c ['\"]?(exec )?|['\"]$", "", short)
        short = re.sub(r"\(command -v \S+ >/dev/null && ([^)]+)\).*", r"\1", short)
        return "Run: %s" % (short[:70] + ("…" if len(short) > 70 else "")), "Apps"
    if d == "workspace":
        if a in ("e+1", "+1", "m+1", "r+1"):
            return "Next desktop", "Desktops"
        if a in ("e-1", "-1", "m-1", "r-1"):
            return "Previous desktop", "Desktops"
        return "Go to desktop %s" % a, "Desktops"
    if d in ("movetoworkspace", "movetoworkspacesilent"):
        return "Move the window to desktop %s%s" % (a.replace("special:", "the side desk "), " (stay here)" if d.endswith("silent") else ""), "Desktops"
    if d == "togglespecialworkspace":
        return "Show / hide the side desk%s" % ((" “%s”" % a) if a else ""), "Desktops"
    if d == "movefocus":
        return "Focus the window %s" % {"l": "to the left", "r": "to the right", "u": "above", "d": "below"}.get(a, a), "Windows"
    if d == "movewindow":
        return "Move the window %s" % _DIRS.get(a, a), "Windows"
    if d == "swapwindow":
        return "Swap with the window %s" % {"l": "to the left", "r": "to the right", "u": "above", "d": "below"}.get(a, a), "Windows"
    if d == "resizeactive":
        return "Resize the window (%s)" % a, "Windows"
    if d == "mouse":
        return {"movewindow": "Drag to move a window", "resizewindow": "Drag to resize a window"}.get(a, "Mouse: %s" % a), "Windows"
    if d == "layoutmsg":
        return {"togglesplit": "Flip the split", "swapsplit": "Swap the two halves", "preselect": "Choose where the next window opens"}.get(a.split(" ")[0], "Layout: %s" % a), "Windows"
    simple = {
        "moveoutofgroup": "Take the window out of its group", "moveintogroup": "Put the window into a group",
        "killactive": "Close the window", "togglefloating": "Float / tile the window", "pseudo": "Pseudo-tile the window",
        "togglesplit": "Flip the split", "pin": "Pin the window on every desktop", "cyclenext": "Next window",
        "bringactivetotop": "Bring the window to the front", "changegroupactive": "Next tab in the window group",
        "togglegroup": "Group / ungroup windows", "exit": "Sign out", "centerwindow": "Centre the window",
        "fullscreenstate": "Full screen", "focuscurrentorlast": "Switch to the last window",
    }
    if d == "fullscreen":
        return ("Maximize the window" if a == "1" else "Full screen"), "Windows"
    if d in simple:
        return simple[d], ("System" if d == "exit" else "Windows")
    return ("%s %s" % (d, a)).strip(), "Other"


def cmd_binds() -> None:
    import subprocess
    try:
        raw = subprocess.run(["hyprctl", "binds", "-j"], capture_output=True, text=True, timeout=5).stdout
        binds = json.loads(raw)
    except Exception:  # no compositor (a test, a TTY): say so, never invent a list
        json.dump({"ok": False, "error": "The desktop did not answer, so its shortcuts cannot be listed right now.", "binds": []}, sys.stdout)
        return
    out, seen = [], set()
    for b in binds:
        if b.get("submap"):
            continue
        if "nyxus-alttab release" in str(b.get("arg") or "") or (b.get("dispatcher") == "global" and str(b.get("arg") or "").startswith("nyxus:")):
            continue
        keys = _keys(b)
        words, group = _say(b)
        if str(b.get("key")) == "XF86AudioMicMute":
            words = "Mute the microphone"
        if (keys, words) in seen:
            continue
        seen.add((keys, words))
        out.append({"keys": keys, "does": words, "group": group, "command": str(b.get("arg") or "")[:300],
                    "dispatcher": str(b.get("dispatcher") or "")})
    order = {"Windows": 0, "Desktops": 1, "Apps": 2, "Screenshots": 3, "Sound and screen": 4, "Look": 5, "System": 6, "TV and house": 7, "Other": 8}
    out.sort(key=lambda r: (order.get(r["group"], 9), r["does"].lower(), r["keys"]))
    json.dump({"ok": True, "binds": out, "total": len(out)}, sys.stdout)


def _md_html(body: str) -> str:
    import html
    lines, out, in_list = body.splitlines(), [], False

    def inline(t: str) -> str:
        t = html.escape(t)
        t = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", t)
        t = re.sub(r"(?<![*\w])\*(.+?)\*(?!\w)", r"<i>\1</i>", t)
        return re.sub(r"`(.+?)`", r"<code>\1</code>", t)
    for ln in lines:
        st = ln.strip()
        is_item = st.startswith(("- ", "* ")) or re.match(r"^\d+\. ", st) is not None
        if in_list and not is_item:
            out.append("</ul>"); in_list = False
        if not st:
            continue
        m = re.match(r"^(#{1,4})\s+(.*)$", st)
        if m:
            out.append("<h%d>%s</h%d>" % (len(m.group(1)) + 1, inline(m.group(2)), len(m.group(1)) + 1))
        elif is_item:
            if not in_list:
                out.append("<ul>"); in_list = True
            out.append("<li>%s</li>" % inline(re.sub(r"^(- |\* |\d+\. )", "", st)))
        else:
            out.append("<p>%s</p>" % inline(st))
    if in_list:
        out.append("</ul>")
    return "\n".join(out)


def cmd_export(slug: str, kind: str = "txt") -> None:
    """Save one page to Downloads as text or a web page. Never overwrites."""
    import subprocess
    t = BY_SLUG.get(slug)
    if t is None:
        json.dump({"ok": False, "error": "unknown topic"}, sys.stdout)
        return
    try:
        d = Path(subprocess.run(["xdg-user-dir", "DOWNLOAD"], capture_output=True, text=True, timeout=3).stdout.strip() or "")
    except Exception:
        d = Path("")
    if not str(d) or not d.is_dir():
        d = Path.home() / "Downloads"
    d.mkdir(parents=True, exist_ok=True)
    body = (t.body or "").replace(_APPKIT[0], _APPKIT[1])
    ext = "html" if kind == "html" else "txt"
    safe = re.sub(r"\s+", " ", re.sub(r"[^\w .()'-]+", " ", t.title)).strip() or slug
    path, n = d / ("Nyxus Help - %s.%s" % (safe, ext)), 2
    while path.exists():
        path = d / ("Nyxus Help - %s (%d).%s" % (safe, n, ext)); n += 1
    if ext == "html":
        import html
        text = ("<!doctype html><meta charset=\"utf-8\"><title>%s — Nyxus Help</title>"
                "<style>body{font:16px/1.55 system-ui,sans-serif;max-width:46rem;margin:3rem auto;padding:0 1rem;color:#16181d}"
                "h1{font-size:1.7rem}h2,h3{margin-top:1.6em}code{background:#eef;padding:0 .25em;border-radius:3px}</style>\n"
                "<h1>%s</h1>\n%s\n") % (html.escape(t.title), html.escape(t.title), _md_html(body))
    else:
        text = "%s\n%s\n\n%s\n" % (t.title, "=" * len(t.title), _plain(body) if False else re.sub(r"[*_`]", "", body))
    path.write_text(text, encoding="utf-8")
    json.dump({"ok": True, "path": str(path), "kind": ext}, sys.stdout)


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "list"
    if op == "tips":
        cmd_tips()
    elif op == "page" and len(sys.argv) > 2:
        cmd_page(sys.argv[2])
    elif op == "search":
        cmd_search(" ".join(sys.argv[2:]))
    elif op == "binds":
        cmd_binds()
    elif op == "export" and len(sys.argv) > 2:
        cmd_export(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else "txt")
    else:
        cmd_list()
