#!/usr/bin/env python3
"""T-0040 (P1-WOW1, PRP-0052 / PRP-0053): the first hour, the one file picker, one name per app, complete resets.

  Radio      a new account gets the starter stations, once; a list that is there (empty or damaged too) is never replaced.
  First hour firstrun-io.py puts in a note, the wallpapers (as copies, with an album) and the guide, each once and only
             where nothing is there; deleted stays deleted; nothing in the live session.
  Guide      the PDF was made from today's docs/USER-GUIDE.md.
  Picker     nyxus_pick.py as a program: picked / cancelled / busy / stopped; no page asks through zenity itself.
  Names      Start tile, desktop entry, window and Help agree on each app's name and icon.
  Holidays   the country comes from the region; known dates for several countries; a country not in the table has none.
  Reset      every settings key a SetPage writes is in that page's SetResetRow or in KEPT below with a reason.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
PASS = FAIL = 0


def check(ok: bool, what: str, detail: object = "") -> None:
    global PASS, FAIL
    if ok:
        PASS += 1
        print("PASS", what)
    else:
        FAIL += 1
        print("FAIL", what, detail)


def code(p: Path) -> str:
    """The file without its // comments (a comment that names zenity is not a call)."""
    return re.sub(r"(?m)(^|\s)//[^\n]*", r"\1", p.read_text(encoding="utf-8"))


def run(args: list, home: Path, **env: str) -> subprocess.CompletedProcess:
    e = {k: v for k, v in os.environ.items() if not k.startswith("XDG_")}
    e.update(HOME=str(home), PYTHONDONTWRITEBYTECODE="1", **env)
    return subprocess.run([sys.executable, "-B", *map(str, args)], capture_output=True, text=True, env=e, timeout=60)


# ── radio ───────────────────────────────────────────────────────────────────
def radio(t: Path) -> None:
    h = t / "radio"
    h.mkdir()
    f = h / ".local/share/nyxus/media/radio.json"
    io = QS / "media-io.py"
    rows = json.loads(run([io, "radio", "remove", "https://not.there/"], h).stdout)["radio"]
    check(8 <= len(rows) <= 12 and f.is_file(), "a new account gets 8 to 12 starter stations, written to radio.json", len(rows))
    check(all(r["url"].startswith("https://") and r["name"] and r["genre"] for r in rows) and len({r["url"] for r in rows}) == len(rows),
          "each has a name, a genre and its own https address", rows)
    check(not any("somafm" in r["url"].lower() for r in rows), "no SomaFM station (somafm.com/linktous asks not to be linked)")
    left = rows
    for r in rows:
        left = json.loads(run([io, "radio", "remove", r["url"]], h).stdout)["radio"]
    check(left == [] and json.loads(f.read_text()) == [], "every one of them can be removed")
    after = json.loads(run([io, "radio", "add", "Mine", "https://example.org/a"], h).stdout)["radio"]
    check([r["name"] for r in after] == ["Mine"], "an emptied list stays empty: the starters do not come back", after)
    f.write_text("{ damaged")
    run([io, "radio", "unknown"], h)
    check(f.read_text() == "{ damaged", "a damaged list is not replaced by the starters")


# ── the first hour ──────────────────────────────────────────────────────────
def first_hour(t: Path) -> None:
    io = QS / "firstrun-io.py"
    # T-0052: the album holds the wallpaper SET (quickshell/wallpaper-set.list), not the whole folder. This home's
    # pictures have made-up names, so the run is given its own list; suxyn-c is a whole picture the list leaves out.
    (t / "set.list").write_text("# a comment\nsuxyn-a\n  suxyn-b  # with a note\n")
    off = {"NYXUS_LIVE_FLAG": str(t / "no-such-flag"), "NYXUS_WALLPAPER_SET": str(t / "set.list")}

    def home(name: str) -> Path:
        h = t / name
        w = h / ".config/hypr/walls"
        w.mkdir(parents=True)
        for n in ("suxyn-a.png", "suxyn-b.jpg", "suxyn-b-fg.png", "suxyn-b-bg.png", "suxyn-c.png", "nyxus-login-wall.png", "bar-strip.png"):
            (w / n).write_bytes(b"wall " + n.encode())
        return h

    h = home("new")
    r = json.loads(run([io, "seed"], h, **off).stdout)
    check(r["done"] == {"note": "added", "guide": "added", "walls": "added"}, "a new account gets the note, the guide and the wallpapers", r)
    note, pdf, album = h / ".config/nyxus/notes/Welcome to Nyxus.txt", h / "Documents/Nyxus User Guide.pdf", h / "Pictures/Nyxus Wallpapers"
    check(note.read_text().startswith("Welcome to Nyxus\n") and pdf.read_bytes()[:5] == b"%PDF-", "they are a readable note and a PDF")
    check(sorted(p.name for p in album.iterdir()) == ["suxyn-a.png", "suxyn-b.jpg"], "only whole pictures of the set: no layers, bar strips or sign-in wall, and not a picture the list leaves out")
    al = json.loads(run([QS / "photos-io.py", "albums"], h).stdout)["albums"]
    check([(a["name"], a["n"]) for a in al] == [("Nyxus Wallpapers", 2)], "Photos has the album", al)
    lst = json.loads(run([QS / "notes-io.py", "list"], h).stdout)
    check([n["title"] for n in lst] == ["Welcome to Nyxus"], "Notes lists the note under its title", lst)
    (album / "suxyn-a.png").unlink()
    check((h / ".config/hypr/walls/suxyn-a.png").is_file(), "deleting a picture leaves the real wallpaper alone (a copy, not a link)")
    note.unlink(); pdf.unlink(); shutil.rmtree(album)
    run([io, "seed"], h, **off)
    check(not note.exists() and not pdf.exists() and not album.exists(), "what was deleted stays deleted")

    h = home("lived-in")
    for p, b in ((".config/nyxus/notes/mine.txt", b"mine"), ("Documents/Letters/a.pdf", b"mine"), ("Pictures/2024/me.JPG", b"mine")):
        (h / p).parent.mkdir(parents=True, exist_ok=True)
        (h / p).write_bytes(b)
    before = sorted(str(p) for p in h.rglob("*") if p.is_file())
    r = json.loads(run([io, "seed"], h, **off).stdout)
    now = sorted(str(p) for p in h.rglob("*") if p.is_file() and p.name != "first-hour.json")
    check(set(r["done"].values()) == {"not needed"} and now == before, "an account with its own files gets nothing added", r)

    h = home("live")
    (t / "flag").write_text("")
    r = json.loads(run([io, "seed"], h, NYXUS_LIVE_FLAG=str(t / "flag")).stdout)
    check(r.get("live") is True and not (h / "Pictures").exists() and not (h / ".local").exists(), "the live session gets nothing", r)

    wel = code(QS / "Welcome.qml")
    check(re.search(r"j\.done === false\) \{ firstHour\.running = true;", wel) is not None and '"firstrun-io.py"' in wel,
          "the Welcome runs it, and only for an account the installer made")
    g = (REPO / "docs/USER-GUIDE.md").read_text(encoding="utf-8")
    want = hashlib.sha256(g[g.index("## First run"):].encode()).hexdigest().encode()
    check(want in (QS / "firstrun-user-guide.pdf").read_bytes(),
          "the PDF was made from today's docs/USER-GUIDE.md (else run: python3 quickshell/firstrun-guide.py)")


# ── the file picker ─────────────────────────────────────────────────────────
FAKE_QS = r'''#!/usr/bin/env python3
import os, sys
d = os.path.dirname(os.path.abspath(__file__))
a = sys.argv[1:]
open(os.path.join(d, "calls"), "a").write("\t".join(a) + "\n")
if a[:4] == ["ipc", "call", "files", "pickx"]:
    mode = open(os.path.join(d, "mode")).read()
    if mode == "busy": print("busy"); sys.exit(0)
    if mode == "pick": open(a[4], "w").write("/p/one two.png\n/p/b.png\n# filter 0\n")
    if mode == "cancel": open(a[4], "w").write("__CANCEL__\n")
    print("pick open")
'''


def picker(t: Path) -> None:
    b = t / "bin"
    b.mkdir()
    (b / "qs").write_text(FAKE_QS)
    (b / "qs").chmod(0o755)
    (b / "zenity").write_text("#!/bin/sh\necho zenity >> '%s/calls'\n" % b)
    (b / "zenity").chmod(0o755)
    run_dir = t / "run"
    run_dir.mkdir()
    env = dict(PATH=f"{b}:{os.environ['PATH']}", XDG_RUNTIME_DIR=str(run_dir))
    spec = json.dumps({"kind": "open", "title": "T", "multiple": True, "filters": [{"name": "Images", "globs": ["*.png"]}]})
    for mode, want in (("pick", {"ok": True, "paths": ["/p/one two.png", "/p/b.png"], "why": ""}),
                       ("cancel", {"ok": False, "cancelled": True, "why": ""}),
                       ("busy", {"ok": False, "cancelled": False, "why": "busy"})):
        (b / "mode").write_text(mode)
        got = json.loads(run([QS / "nyxus_pick.py", spec], t, **env).stdout)
        check(all(got.get(k) == v for k, v in want.items()), f"nyxus_pick.py answers '{mode}'", got)
    sent = json.loads((b / "calls").read_text().splitlines()[0].split("\t")[5])
    check(sent["multiple"] is True and sent["filters"] == [{"name": "Images", "globs": ["*.png"]}], "the request reaches Files as asked", sent)
    (b / "mode").write_text("wait")
    e = {**os.environ, **env, "HOME": str(t), "PYTHONDONTWRITEBYTECODE": "1"}
    p = subprocess.Popen([sys.executable, "-B", str(QS / "nyxus_pick.py"), spec], env=e, stdout=subprocess.PIPE, text=True)
    n, t0 = (b / "calls").read_text().count("pickx"), time.monotonic()
    while (b / "calls").read_text().count("pickx") <= n - 1 or time.monotonic() - t0 < 1.5:
        if time.monotonic() - t0 > 30:
            break
        time.sleep(0.1)
    p.send_signal(signal.SIGTERM)
    p.communicate(timeout=20)
    calls = (b / "calls").read_text()
    check("pickcancel" in calls.splitlines()[-1], "stopped while waiting, it closes the dialog it opened", calls.splitlines()[-1])
    check("zenity" not in calls, "zenity is never used while the shell answers")
    for f in ("Welcome.qml", "SetPageAccount.qml", "SetPageWallpaper.qml", "Store.qml"):
        c = code(QS / f)
        check("zenity" not in c and "SetPickFile {" in c, f"{f} asks through SetPickFile")
    check(re.search(r"(?m)^SetPickFile\s", (QS / "qmldir").read_text()) is not None, "SetPickFile is in qmldir")


# ── one name per app ────────────────────────────────────────────────────────
# name, icon, desktop entry, window, Help page. "" = the app has none of that.
APPS = [
    ("Files", "nyxus-files", "nyxus-files", "Files.qml", "files-app"),
    ("Mail", "nyxus-mail", "nyxus-mail", "Mail.qml", "mail-app"),
    ("Notes", "nyxus-notes", "nyxus-notes", "Notes.qml", "notes-app"),
    ("Text Editor", "nyxus-editor", "nyxus-editor", "Editor.qml", "text-editor-app"),
    ("Calendar", "nyxus-calendar", "nyxus-calendar", "CalendarApp.qml", "calendar-app"),
    ("Weather", "nyxus-weather", "nyxus-weather", "Weather.qml", "weather-app"),
    ("Store", "nyxus-store", "nyxus-store", "Store.qml", ""),
    ("Media", "nyxus-media", "nyxus-media", "Media.qml", "media-app"),
    ("Photos", "nyxus-viewer", "nyxus-viewer", "Viewer.qml", "photos-app"),
    ("Reader", "nyxus-reader", "nyxus-reader", "Reader.qml", "reader-app"),
    ("Help", "nyxus-help", "nyxus-help", "Help.qml", ""),
    ("Hardware", "nyxus-control", "nyxus-control", "Hardware.qml", "hardware-app"),
    ("Clock", "nyxus-clock", "nyxus-clock", "ClockApp.qml", ""),
    ("System Monitor", "nyxus-sysmon-gtk", "nyxus-sysmon", "Sysmon.qml", "monitor-app"),
    ("Calculator", "nyxus-calculator", "nyxus-calculator", "Calculator.qml", "calculator-app"),
    ("Archive", "nyxus-archive", "nyxus-archive", "Archive.qml", "archive-app"),
]
# What still differs, and why. A RATCHET: a row here must still differ (fix it -> drop the row), and nothing else may.
# Empty since T-0044: keep it that way.
NAMES_KNOWN: dict[tuple[str, str], str] = {}


def names() -> None:
    start = {m.group(1): m.group(2) for m in re.finditer(r'\{\s*name:\s*(?:qsTr\()?"([^"]+)"\)?,\s*icon:\s*"([^"]+)"', code(QS / "Launcher.qml"))}
    helps = dict(re.findall(r'(?m)^\s+"([a-z-]+)",\s*"([^"]+)",\s*"[^"]+",\s*$', (QS / "nyxus_help_content.py").read_text(encoding="utf-8")))
    opens = dict(re.findall(r'"([a-z-]+)":\s*\["([^"]+)",\s*function', code(QS / "Help.qml")))
    icons = dict(re.findall(r'"([a-z ]+)":\s*"(nyxus-[a-z-]+)"', re.search(r"qsIcons:\s*\(\{(.*?)\}\)", code(QS / "Tasks.qml"), re.S).group(1)))
    differs: dict[tuple[str, str], str] = {}
    for name, icon, desk, win, slug in APPS:
        check(start.get(name) == icon, f"Start: {name} has the icon {icon}", start.get(name))
        d = (REPO / "applications" / f"{desk}.desktop").read_text(encoding="utf-8")
        got = (re.search(r"(?m)^Name=(.*)$", d).group(1), re.search(r"(?m)^Icon=(.*)$", d).group(1))
        check(got == (name, icon), f"{desk}.desktop says {name}", got)
        w = code(QS / win)
        title = re.search(r'(?m)^    titleText:\s*qsTr\("([^"]+)"\)', w).group(1)
        wicon = re.search(r'(?m)^    iconName:\s*"([^"]+)"', w).group(1)
        if title != name:
            differs[(win, "name")] = title
        if wicon != icon:
            differs[(win, "icon")] = wicon
        key = title.lower()
        if icons.get(key, "nyxus-" + key.replace(" ", "-")) != icon:
            differs[("Tasks.qml", name)] = key
        if slug:
            check(helps.get(slug) == name, f"Help's page about it is called {name}", helps.get(slug))
        if slug in opens:
            check(opens[slug] == name, f"Help's button opens '{name}'", opens[slug])
    rules = set(re.findall(r"(?m)^windowrule = size .*match:title \^\(([^)]+)\)", (REPO / "hypr/conf.d/nyxus-hyprland-rules.conf").read_text(encoding="utf-8")))
    check({"System Monitor", "Photos", "Hardware"} <= rules and "Monitor" not in rules, "the size rules of the compositor match the window names", rules)
    check(set(differs) <= set(NAMES_KNOWN), "window names, window icons and taskbar icons agree too", {k: v for k, v in differs.items() if k not in NAMES_KNOWN})
    check(set(NAMES_KNOWN) <= set(differs), "every known difference is still there (fixed? drop its row)", set(NAMES_KNOWN) - set(differs))


# ── holidays ────────────────────────────────────────────────────────────────
def js_function(src: str, name: str) -> str:
    m = re.search(r"\bfunction\s+" + name + r"\s*\(", src)
    i = src.index("{", m.end())
    depth, j = 0, i
    while j < len(src):
        depth += {"{": 1, "}": -1}.get(src[j], 0)
        j += 1
        if depth == 0:
            break
    return src[m.start():j]


def holidays() -> None:
    src = code(QS / "Holidays.qml")
    fns = ("countryOf", "nthWeekday", "lastWeekday", "observed", "plusDays", "sameDay", "easter", "taxDay", "publicRows", "tableForYear")
    js = "var hol = { _cache: {}, dstChanges: function () { return []; }, seasonInstant: function (y) { return new Date(y, 5, 21); } };\n"
    js += "hol.matariki = " + re.search(r"property var matariki: (\[[\d,\s]+\])", src).group(1) + ";\n"
    js += "var Qt = { formatTime: function () { return ''; } }, Prefs = {};\n"
    js += "\n".join(f"hol.{f} = {js_function(src, f)};" for f in fns)
    js += r"""
    function table(cc, y) { hol.country = cc; hol._cache = {};
        return hol.tableForYear(y).filter(r => r.kind !== "season").map(r => (r.m + 1) + "-" + r.d + " " + r.kind + " " + r.name); }
    var out = { cc: ["en_US", "en_GB", "de_DE.UTF-8", "C", "", "sr_Latn_RS"].map(hol.countryOf) };
    for (const [c, y] of [["US", 2026], ["US", 2033], ["GB", 2026], ["IE", 2026], ["CA", 2026], ["DE", 2026], ["FR", 2026], ["NL", 2025], ["SE", 2026], ["BR", 2026], ["NZ", 2021], ["NZ", 2026], ["NZ", 2052], ["NZ", 2053], ["JP", 2026]]) out[c + y] = table(c, y);
    out.matariki = hol.matariki.map((v, i) => [2022 + i, new Date(2022 + i, Math.floor(v / 100) - 1, v % 100).getDay()]);
    console.log(JSON.stringify(out));"""
    r = subprocess.run(["node", "-e", js], capture_output=True, text=True, timeout=30, env={**os.environ, "TZ": "UTC"})
    if r.returncode:
        check(False, "the holiday table runs", r.stderr[-600:])
        return
    o = json.loads(r.stdout)
    check(o["cc"] == ["US", "GB", "DE", "US", "US", "RS"], "the country is read from the region", o["cc"])
    fed = lambda k: {x.replace(" federal", "") for x in o[k] if " federal " in x}
    known = {
        "US2026": {"7-4 Independence Day", "11-26 Thanksgiving", "5-25 Memorial Day", "1-19 Martin Luther King Jr. Day"},
        "GB2026": {"4-3 Good Friday", "4-6 Easter Monday (except Scotland)", "5-4 Early May bank holiday", "5-25 Spring bank holiday", "12-26 Boxing Day"},
        "IE2026": {"2-2 St. Brigid's Day", "3-17 St. Patrick's Day", "10-26 October holiday"},
        "CA2026": {"5-18 Victoria Day", "7-1 Canada Day", "10-12 Thanksgiving"},
        "DE2026": {"4-3 Good Friday", "5-14 Ascension Day", "5-25 Whit Monday", "10-3 German Unity Day"},
        "FR2026": {"7-14 Bastille Day", "5-14 Ascension Day", "5-25 Whit Monday"},
        "NL2025": {"4-26 King's Day"},
        "SE2026": {"6-20 Midsummer Day", "10-31 All Saints' Day"},
        "NZ2026": {"2-6 Waitangi Day", "6-1 King's Birthday", "7-10 Matariki", "10-26 Labour Day"},
        "BR2026": {"9-7 Independence Day", "11-20 Black Awareness Day"},
    }
    for k, want in known.items():
        check(want <= fed(k), f"{k[:2]} {k[2:]}: the dates are right", want - fed(k))
    check(len(fed("US2026")) == 11 and "7-3 observed Independence Day (observed)" in o["US2026"], "the US table still has its eleven holidays and the observed day")
    check("6-19 observance Father's Day" in o["US2033"], "two things on one day are both listed (Father's Day on Juneteenth)")
    check(len(o["matariki"]) == 31 and all(wd == 5 for _y, wd in o["matariki"]) and "6-21 Matariki" in fed("NZ2052"),
          "Matariki: 31 years by law, 2022 to 2052, every one a Friday", o["matariki"])
    check(not any("Matariki" in x for k in ("NZ2021", "NZ2053") for x in o[k]), "no Matariki before the law or after its list ends")
    check(not fed("JP2026") and any("Valentine" in x for x in o["JP2026"]), "a country not in the table shows no holidays, not another country's")
    check(sum("Good Friday" in x for x in o["DE2026"]) == 1 and not any("Tax Day" in x or "Thanksgiving" in x for x in o["DE2026"]),
          "Germany lists Good Friday once and no US days")
    check("holidays: true" in code(QS / "CalendarApp.qml"), "Calendar shows them from the start")


# ── resets ──────────────────────────────────────────────────────────────────
# Keys a page writes that its Reset leaves alone ON PURPOSE. Anything else must be in the page's SetResetRow.
KEPT = {
    "quality_tier": "SetPageDisplay says why, beside it",
    "weather_auto_location": "a privacy choice",
    "bt_pair_agent": "the Bluetooth page has no Reset row; since T-0049 (F-D3-03) a key that is gone reads as ON, the default, "
                     "so Reset all settings no longer takes the pairing prompt away (tests/test_t0049_d3_live.py)",
    "phone_link_enabled": "a consent choice with a service behind it; Privacy has the switch",
    "theme_master": "a row the one look hides; not offered, so not reset",
    "light_tone": "a row the one look hides; not offered, so not reset",
    "developer_mode": "a safety switch, off until someone turns it on and means it",
    "music_metadata_lookups": "a privacy choice",
    "security_setup_done": "a marker that the setup was finished, not a setting",
}
# Real gaps. A RATCHET: each must still be missing; fix it -> drop it. Empty since T-0044: keep it that way.
RESET_GAPS: dict[str, str] = {}
# T-0049 (F-D3-04): a page also changes the store THROUGH a singleton (Sys.setAppNotifyRule(), NearbyShare.setEnabled(), ...).
# The reader below only saw literal writes in the page, so three settings were in no Reset row and nothing said so. It now
# follows every singleton function a page calls. What such a call stores is either a setting (then a Reset row or KEPT covers
# it) or one of these, which are not settings: the person's own lists, and timers that run out by themselves.
NOT_A_SETTING = {
    "bar_pins": "the person's own list of pinned apps (Taskbar unpins one; a Reset must not empty the bar)",
    "bar_pins_hidden": "the same list: which shipped pins the person took off",
    "disk_snooze": "a 'remind me later' on a low-disk warning; it runs out by itself, and Storage has 'Clear' for it",
    "restart_tonight_at": "a restart the person scheduled on Updates, not a preference",
    "restart_remind_until": "a 'remind me later' on a pending restart; it runs out by itself",
}


def helper_writes() -> dict[tuple[str, str], set[str]]:
    """(singleton, function) -> the store keys that function writes by name."""
    singles = set(re.findall(r"(?m)^singleton\s+(\w+)", (QS / "qmldir").read_text(encoding="utf-8")))
    out: dict[tuple[str, str], set[str]] = {}
    for p in sorted(QS.glob("*.qml")):
        if p.stem not in singles:
            continue
        s = code(p)
        for m in re.finditer(r"(?m)^\s*function\s+(\w+)\s*\([^)]*\)[^{\n]*\{", s):
            depth, k = 0, m.end() - 1
            while k < len(s):
                depth += {"{": 1, "}": -1}.get(s[k], 0)
                if depth == 0:
                    break
                k += 1
            keys = set(re.findall(r'SettingsStore\.setValue\(\s*"([a-z0-9_]+)"', s[m.end() - 1:k]))
            if keys:
                out[(p.stem, m.group(1))] = keys
    return out


def resets() -> None:
    seen: set[str] = set()
    every: set[str] = set()     # a key two pages can change is reset by the page that owns it
    for f in QS.glob("SetPage*.qml"):
        # the list itself, or a list of the page's own by name (`keys: page.fontKeys` on Fonts)
        named = "|".join(["keys"] + re.findall(r"\bkeys:\s*page\.(\w+)", code(f)))
        for m in re.finditer(r"\b(?:%s):\s*\[([^\]]*)\]" % named, code(f), re.S):
            every |= set(re.findall(r'"([a-z0-9_.]+)"', m.group(1)))
    for f in sorted(QS.glob("SetPage*.qml")):
        s = code(f)
        wrote = set(re.findall(r'\bkey:\s*"([a-z0-9_.]+)"', s)) | set(re.findall(r'setValue\(\s*"([a-z0-9_.]+)"', s))
        for m in re.finditer(r"setValues\(\s*\{(.*?)\}\s*\)", s, re.S):
            wrote |= set(re.findall(r'(?:^|[,{\s])"?([a-z][a-z0-9_]+)"?\s*:', m.group(1)))
        miss = wrote - every - set(KEPT) - {k for k, page in RESET_GAPS.items() if page == f.name}
        seen |= wrote
        if wrote:
            check(not miss, f"{f.name}: a Reset covers every key it writes", sorted(miss))
    for k in ("ui_font_family", "phone_toast", "disk_warn", "cursor_shake_find", "living_wallpaper", "bar_start"):
        check(k in seen, f"the reader sees {k} being written (it is not blind)")
    helpers = helper_writes()
    through: dict[str, set[str]] = {}
    for f in sorted(QS.glob("SetPage*.qml")):
        s = code(f)
        for (comp, fn), keys in helpers.items():
            if re.search(r"(?<![A-Za-z0-9_.])" + comp + r"\." + fn + r"\s*\(", s):
                through.setdefault(f.name, set()).update(keys)
    for name, keys in sorted(through.items()):
        miss = keys - every - set(KEPT) - set(NOT_A_SETTING)
        check(not miss, f"{name}: a Reset also covers what it changes through a helper", sorted(miss))
    reached = set().union(*through.values()) if through else set()
    for k in ("notify_apps", "nearby_enabled", "nearby_name", "audio_app_routes"):
        check(k in reached, f"the reader follows the helper that writes {k} (it is not blind)")
    check(set(NOT_A_SETTING) <= reached, "every 'not a setting' row is still something a page changes (gone? drop its row)", sorted(set(NOT_A_SETTING) - reached))
    check(not set(NOT_A_SETTING) & (every | set(KEPT)), "nothing is listed twice", sorted(set(NOT_A_SETTING) & (every | set(KEPT))))
    check(not set(RESET_GAPS) & every, "every known gap is still there (fixed? drop its row)", sorted(set(RESET_GAPS) & every))
    check(not set(KEPT) & every, "nothing is both reset and listed as kept", sorted(set(KEPT) & every))
    check('onCleared: page.send("reset")' in code(QS / "SetPageFonts.qml"), "resetting Fonts also rewrites the files other apps read")


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="wow1-") as d:
        t = Path(d)
        radio(t)
        first_hour(t)
        picker(t)
    names()
    if shutil.which("node"):
        holidays()
    else:
        print("note: node not found, the holiday table was not run")
    resets()
    print(f"{PASS} passed, {FAIL} failed")
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
