#!/usr/bin/env python3
"""T-0122: what a Settings page says is what the shell does.

  A  wiring     every setting a Settings page writes has a reader outside the pages (or is one of a few the page or a helper
                acts on itself, each shown to be so here), and every door, Prefs / Bus name and first-party helper a page
                names exists
  B  values     a page never asks whether a setting holds a word nothing ever stores (the Appearance hero asked for
                "layers" and "hover"; the stored words are "layered" and "interactive")
  C  words      the sentences the audit found untrue are gone, and what replaced them is true of the shell files they describe
  D  the page   Appearance, built headless: which rows are really on the page under Black from the glass, under the older
                looks and with Paint in controls saved as on; and File sharing, given the answers an installed machine gives

SetPageMouse.qml and SetPagePrinters.qml are being changed by other tickets: A reads them, B and C leave them alone.
Nothing here writes outside a scratch folder, and D runs with its own HOME and runtime folder and no session or system bus.
"""
import collections, json, os, pathlib, re, shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
bad = 0


def ok(cond, msg, more=None):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or more in (None, "", [], {}) else ": %s" % (more,)))
    if not cond: bad += 1


def code(text):
    """QML / JS without its comments (a // inside a string, such as a web address, stays)."""
    return re.sub(r'("(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\')|//[^\n]*|/\*.*?\*/', lambda m: m.group(1) or "", text, flags=re.S)


def read(p): return p.read_text(encoding="utf-8")


IN_FLIGHT = {"SetPageMouse.qml", "SetPagePrinters.qml"}
PAGES = {p.name: code(read(p)) for p in sorted(QS.glob("SetPage*.qml"))}
MINE = {n: t for n, t in PAGES.items() if n not in IN_FLIGHT}
AP = PAGES["SetPageAppearance.qml"]
# what Settings itself is made of: naming a key here is not using it
NOT_READERS = {"SettingsIndex.qml", "SettingsSchema.js", "SettingsCatalog.qml", "SetLive.qml"}
SHELL = {p.relative_to(QS).as_posix(): code(read(p)) for ext in ("*.qml", "*.js") for p in sorted(QS.rglob(ext))
         if not {"tests", "archive", "node_modules"} & set(p.relative_to(QS).parts)}
READERS = {n: t for n, t in SHELL.items() if n not in NOT_READERS and n not in PAGES}
PREFS = READERS.pop("Prefs.qml")
TOOLS = {}
for d, pats in ((QS, ("*.py",)), (QS / "scripts", ("nyxus*",)), (REPO / "bin", ("*",)), (REPO / "opt" / "nyxus", ("*.py",)), (REPO / "libexec", ("*",))):
    for pat in pats:
        for p in sorted(d.glob(pat)):
            if p.is_file():
                try: TOOLS[p.relative_to(REPO).as_posix()] = re.sub(r"(?m)^\s*#(?!!).*$", "", read(p))
                except UnicodeDecodeError: pass


# ── A. wiring ─────────────────────────────────────────────────────────────────────────────────────────────────────────
def written(text):
    keys = set(re.findall(r'\bset(?:Value)\(\s*"([a-z][a-z0-9_]+)"', text))
    for m in re.finditer(r'\b(?:SetSwitch|SetSlider|SetChoice|SetField|SetStepper)\s*\{[^{}]*?\bkey:\s*"([a-z][a-z0-9_]+)"', text): keys.add(m.group(1))
    for blk in re.findall(r"\bsetValues\(\{(.*?)\}\)", text, re.S): keys |= set(re.findall(r"(?:^|[,{\s])([a-z][a-z0-9_]+)\s*:", blk))
    return keys


# Prefs hands a key on under another name: its readers are the readers of that name (followed through Prefs itself).
PROPS = dict(re.findall(r"(?ms)^    readonly property [\w<>]+\s+(\w+)\s*:(.*?)(?=^    (?:readonly |property |function |on[A-Z]|FileView|Process|Timer|\}))", PREFS))


def prefs_names(key):
    names = {n for n, body in PROPS.items() if re.search(r"\b(?:adapter|_stored)\.%s\b" % key, body)}
    while True:
        more = {n for n, body in PROPS.items() if n not in names and any(re.search(r"(?<![\w.])(?:prefs\.)?%s\b" % x, body) for x in names)}
        if not more: return names
        names |= more


WORDS = {n: set(re.findall(r"\w+", t)) for n, t in list(READERS.items()) + list(TOOLS.items())}
ASKED = {n: set(re.findall(r"\bPrefs\.(\w+)", t)) for n, t in READERS.items()}


def readers(key):
    lit = [n for n, ws in WORDS.items() if key in ws]
    names = prefs_names(key)
    via = [n for n, xs in ASKED.items() if names & xs]
    inside = ["Prefs.qml"] if names and re.search(r"\bprefs\.(?:%s)\b" % "|".join(names), re.sub(r"(?m)^    readonly property .*$", "", PREFS)) else []
    return lit + via + inside


# No file outside the page reads these by name, and that is right: (where the setting is acted on, what shows it).
ACTED_ON = {
    "display_brightness": ("SetPageDisplay.qml", r"nyxus-brightness|brightnessctl"),
    "diskfree_dl_days": ("SetPageStorage.qml", r"\bdlDays\b"),
    "updates_autocheck": ("SetPageUpdates.qml", r"\bautoCheck\b"),
    "updates_snapshot": ("SetPageUpdates.qml", r"\bsnapBefore\b"),
    "security_setup_done": ("SetPageSecurity.qml", r"\bsetupDone\b"),
    "focus_work": ("ClockApp.qml", r'"focus_"\s*\+\s*k'), "focus_short": ("ClockApp.qml", r'"focus_"\s*\+\s*k'),
    "focus_long": ("ClockApp.qml", r'"focus_"\s*\+\s*k'), "focus_rounds": ("ClockApp.qml", r'"focus_"\s*\+\s*k'),
    "focus_dnd": ("ClockApp.qml", r'"focus_"\s*\+\s*k'), "focus_auto": ("ClockApp.qml", r'"focus_"\s*\+\s*k'),
    "focus_chime": ("ClockApp.qml", r'"focus_"\s*\+\s*k'),
}


HIDDEN = {"update_channel": ("Updates", "Update channel")}


def part_wiring():
    print("A. every control reaches something")
    keys = collections.defaultdict(set)
    for n, t in PAGES.items():
        for k in written(t): keys[k].add(n)
    ok(len(keys) > 150, "the pages write %d settings (the reader below found them)" % len(keys))
    dead = {k: sorted(v) for k, v in sorted(keys.items()) if not readers(k) and k not in ACTED_ON}
    # a control nothing reads may wait in the file, as long as nobody is shown it
    waiting = {k for k, (n, title) in HIDDEN.items() if re.search(r"available:\s*false\b", row(n, title))}
    ok(not set(dead) - waiting, "every setting a page offers is read by the shell or a shipped tool", dead)
    for k, (f, rx) in ACTED_ON.items():
        t = SHELL[f]
        ok(len(re.findall(rx, t)) >= (1 if "focus" in k or "bright" in k else 2) and k in keys, "%s is acted on in %s" % (k, f))
    fk = re.search(r"focusKeys:\s*\[([^\]]*)\]", SHELL["ClockApp.qml"])
    named = {"focus_" + x for x in re.findall(r'"(\w+)"', fk.group(1))} if fk else set()
    ok({k for k in ACTED_ON if k.startswith("focus_")} <= named, "the Clock's focus timer reads every focus_* setting Date & time offers", sorted(named))
    doors = set(re.findall(r'\bkey:\s*"([\w-]+)"', SHELL["SettingsCatalog.qml"]))
    lost = sorted({(n, d) for n, t in PAGES.items() for d in re.findall(r'\bopenSettings\("([\w-]+)"', t) if d not in doors})
    ok(not lost, "every door a page opens leads to a page in the catalogue (%d pages)" % len(doors), lost)
    for single in ("Prefs", "Bus", "Theme"):
        have = set(re.findall(r"(?:property\s+[\w<>]+|function|signal)\s+(\w+)", code(read(QS / (single + ".qml")))))
        miss = sorted({(n, x) for n, t in PAGES.items() for x in re.findall(r"\b%s\.([a-z]\w*)" % single, t) if x not in have and not re.match(r"on[A-Z]", x)})
        ok(not miss, "every %s name a page uses exists" % single, miss)
    ship = {p.name for d in ("bin", "libexec", "opt", "quickshell", "scripts", "tools") for p in (REPO / d).rglob("*")}
    miss = sorted({(n, x) for n, t in PAGES.items() for x in re.findall(r'"(nyxus-[a-z0-9-]+|[a-z0-9_-]+-io\.py)"', t) if x not in ship})
    ok(not miss, "every first-party tool a page starts is in this tree", miss)


# ── B. values ─────────────────────────────────────────────────────────────────────────────────────────────────────────
# Words a page may ask for although no Settings page stores them: (why they occur).
STORED_ELSEWHERE = {("swirl_mode", "shadow-rendered"): "an older settings file's word, still drawn by Swirl.qml"}


def part_values():
    print("B. a page only asks for words that are really stored")
    stored = collections.defaultdict(set)
    for t in PAGES.values():
        for k, v in re.findall(r'\bsetValue\("(\w+)",\s*"([^"]*)"', t): stored[k].add(v)
        for k, v in re.findall(r'\b(\w+):\s*"([^"]*)"', " ".join(re.findall(r"\bsetValues\(\{(.*?)\}\)", t, re.S))): stored[k].add(v)
        for m in re.finditer(r"\bSetChoice\s*\{", t):
            i, depth = m.end(), 1
            while i < len(t) and depth: depth += {"{": 1, "}": -1}.get(t[i], 0); i += 1
            block = t[m.end():i]
            ks = re.findall(r'\bkey:\s*"(\w+)"', block) + re.findall(r'\bsetValue\("(\w+)"', block)
            for k in ks: stored[k] |= set(re.findall(r'\bvalue:\s*"([^"]*)"', block))
    odd = []
    seen = 0
    for n, t in MINE.items():
        for name, k, dflt in re.findall(r'readonly property string (\w+):\s*SettingsStore\.stringValue\("(\w+)",\s*"([^"]*)"\)', t):
            for lit in re.findall(r'\bpage\.%s\s*[!=]==?\s*"([^"]*)"' % name, t):
                seen += 1
                if lit not in stored[k] | {dflt} and (k, lit) not in STORED_ELSEWHERE: odd.append((n, "page." + name, lit))
    ok(seen > 30 and not odd, "no page compares a setting with a word nothing stores (%d comparisons)" % seen, odd)
    ok('page.sky === "layered" ? qsTr("Layers")' in AP and 'page.motion === "interactive" ? qsTr("move when you point")' in AP,
       "the Appearance hero names the Layers sky and the on-hover motion by their stored words")


# ── C. words ──────────────────────────────────────────────────────────────────────────────────────────────────────────
# Each was on a page and was not true. (page, a piece of the sentence)
RETIRED = [
    ("Appearance", "Window edges and filaments"), ("Appearance", "Return to Glacier"), ("Appearance", "returns to Glacier"),
    ("StoreSearch", "(page.res.flatpakTotal || 0))\n"), ("Store", "before installing or uninstalling anything"),
    ("Usb", "nothing is watching"), ("Usb", 'value: "ask"'), ("Usb", "Ask shows the plug-in pop-up"), ("Backup", "offers a restore"),
    ("Updates", "no snapshot"), ("Updates", "without a snapshot"), ("Updates", "Copy the row above"), ("Updates", "The full list is in Update history"),
    ("Idle", "pauses both for one session"), ("Display", "Until sign-out"), ("Display", "Warmer colours in the evening"), ("Display", "3D sky"),
    ("Wallpaper", "stars over the picture"), ("Wallpaper", "The live sky, over"), ("Wallpaper", "lava planet"),
    ("Appearance", "ava planet"), ("Appearance", "magma_planet"), ("Wallpaper", "ava planet"), ("Wallpaper", "is on Appearance"),
    ("Display", "are set on Appearance"), ("Screenlock", "starts is set on Keep awake"), ("Screenlock", "Screensaver and idle lock timers"),
    ("Dock", "taskbar's own settings"), ("Dock", "built-in icons stay"), ("Widgets", "cards you place"), ("Widgets", "add one below"),
    ("About", "Glacier · the one look"), ("About", "return to Glacier"), ("Privacy", "nmcheck.gnome.org"), ("Network", "The password stays in this window"),
    ("Station", "at most two moves away"), ("Station", "120 ms"), ("Station", "450 ms"), ("Permissions", "stops every app"),
    ("Phone", "never silent"), ("Sessions", "puts their windows back"), ("Sound", "keeps the desktop silent"), ("Sound", "battery and USB sounds"),
    ("Language", "twice"), ("Keyboard", "with the language key"), ("Datetime", "has no format switch"), ("Datetime", "Its own zone"),
    ("Notifications", "Timers and reminders "), ("Notifications", "switches are in Privacy"), ("Notifications", "a soft knock"),
    ("Account", "Screensaver and idle lock timers"), ("Power", "Screensaver and lock timers"), ("Power", "When the screensaver and the lock screen take over"),
    ("Security", "Screensaver and lock delays"),
    ("Account", "Fingerprint enrolment stays"), ("Access", "fades toasts"), ("Access", "keep their accent colours"),
    ("Apps", "Look it up in the Store"), ("Apps", "bar popup is unchanged"),
]


def page(name): return PAGES["SetPage%s.qml" % name]


def row(name, title):
    """The SetRow { ... } on a page whose title is exactly qsTr("<title>")."""
    t = page(name); at = t.index('title: qsTr("%s")' % title); i = t.rindex("SetRow {", 0, at) + 8; j, depth = i, 1
    while depth: depth += {"{": 1, "}": -1}.get(t[j], 0); j += 1
    return t[i:j]


def part_words():
    print("C. the untrue sentences are gone, and the new ones are true")
    back = [(n, s) for n, s in RETIRED if s in page(n)]
    ok(not back, "none of the %d retired sentences is on its page" % len(RETIRED), back)
    glacier = [n for n, t in MINE.items() if n not in ("SetPageLayerLab.qml",) and re.search(r'qsTr\("[^"]*Glacier[^"]*"\)', t)
               and not re.search(r"mxBleed|lookSet|lookMagma", t)]
    ok(not glacier, "no page names Glacier without first asking which look is on", glacier)

    sh = lambda n: SHELL[n]
    # Appearance
    ok("The bar's swirls and filaments and the music visualiser move to the beat" in AP, "Appearance: Follow music names the bar and the visualiser")
    ok(re.search(r"(?s)_tone[^\n]*mxBleed[^\n]*lookMagma", sh("BorderPulse.qml")), "  and window edges do stand still under Black from the glass (BorderPulse._tone)")
    users = [n for n, t in SHELL.items() if re.search(r"\blivingPaint:\s*true\b", t)]
    ok(bool(users) != bool(re.search(r"controlsPainted:\s*false\b", AP)), "  Paint in controls is on the page exactly when some control can be painted", users)
    ramp = re.search(r"readonly property var paintRamp:(.*?)\n    (?:readonly |property |function )", sh("Theme.qml"), re.S).group(1)
    ok("rose" in ramp and ramp.index("rose") < ramp.index("swirlPreview") and "lookColoursOff: Theme.mxBleed || Theme.rose" in AP,
       "  Swirl colour steps aside under the looks whose paint does not read it (Theme.paintRamp)")

    # one owner per setting, read where the page says it is
    act = set(re.findall(r'afterPlug\s*===?\s*"(\w+)"', sh("UsbWatch.qml")))
    offered = set(re.findall(r'value:\s*"(\w+)"', row("Usb", "After connecting")))
    ok(act and offered == act | {"nothing"}, "USB: After connecting offers what UsbWatch can do, and Nothing", (sorted(offered), sorted(act)))
    ms = [int(x) for x in re.findall(r"value:\s*(\d+)\s*\}", row("Station", "Switch speed"))]
    ok(len(ms) == 4 and all(100 <= m <= 600 and m % 100 == 0 for m in ms) and "ms / 100.0" in TOOLS["bin/nyxus-house"],
       "Rooms: every speed offered is one Hyprland can keep (tenths of a second)", ms)
    heard = set(re.findall(r'\bplaySound\(\s*"([\w-]+)"', "\n".join(SHELL.values())))
    groups = dict((p, set(re.findall(r'case "([\w-]+)"', c))) for c, p in re.findall(r'((?:case "[\w-]+":\s*)+)return Prefs\.(\w+);', sh("Sys.qml")))
    for title, prop in (("Press", "uiSoundPress"), ("Knock", "uiSoundKnock"), ("Lock", "uiSoundLock")):
        plays = heard & groups[prop]
        ok(bool(plays) != bool(re.search(r"available:\s*false\b", row("Sound", title))), "Sound: %s is offered exactly when the switch can silence something" % title, sorted(plays))
    ok("update_channel" in page("Updates") and bool(readers("update_channel")) != bool(re.search(r"available:\s*false\b", row("Updates", "Update channel"))),
       "Updates: the channel is offered exactly when something reads it", readers("update_channel"))
    ok("get-updates --json" in page("Updates") and "Releases.length > 0" in page("Updates"), "Updates: firmware counts devices with a release to install")
    ok(page("Updates").count("page.txDetail(") == 1 and "wl-copy" in page("Updates"), "Updates: the whole list of a change can be copied")
    ok("page.autoCheck && page.cad.check_enabled" in page("Updates"), "Updates: with the background check off, the page says so")
    ok('"systemd-inhibit", "--what=idle:sleep"' in sh("Sys.qml") and "IdleInhibitor" in sh("Sys.qml")
       and "the screensaver, the lock, screen off and sleep" in page("Idle"),
       "Keep awake: the flyout's switch holds off the screensaver and the idle lock too, and the page says so")
    ok("$battery_sleep" in read(REPO / "hypr" / "hypridle.conf") and "batterySleepSecs" in row_sub("Power", "suspendSub"), "Power: the sleep row knows the battery's own timer")
    ok(re.search(r"showEarth:\s*Prefs\.lockEarthOn\s*(?://[^\n]*)?\n", sh("Lock.qml")) and "available:" not in row("Screenlock", "Earth")
       and 'page.scene === "sky"' in re.search(r"available:[^\n]*", row("Screenlock", "Earth size")).group(0)
       and all(re.search(r"available: page\.earthOn\s*\n", row("Screenlock", t)) for t in ("Earth position", "Thunderstorms")),
       "Lock screen: both scenes have an Earth, so its rows follow its own switch, and its size is offered in orbit (T-0207)")
    ok('HyprApply._lastCursor = ""' in row("Cursor", "Apply again") and "_lastCursor" in sh("HyprApply.qml"), "Pointer: Apply again applies again")
    ok("WinDeco.count" in page("Compositor") and "barApps.length)" not in page("Compositor"), "Compositor: Title bars counts the windows that wear one")
    ok("sharePackages[" not in page("Sharing") and "page.shareTools.smbd && page.shareTools.net" in page("Sharing"), "Sharing: what is installed is asked of this machine")
    status = re.search(r"(?s)id: shareStatus\b.*?\n    \}\n", page("Sharing")).group(0)
    ok("j.note" not in status and STALE.split(";")[0] in TOOLS["bin/nyxus-share"], "Sharing: the status answer's own note, written from the ISO's package list, is not shown")
    ok('r.verdict !== "blocked"' in page("Firewall") and '"blocked"' in TOOLS["bin/nyxus-listeners-check"], "Firewall: a blocked program is not called reachable")
    ok('modelData.kind === "wireguard"' in row("Network", "Connect at login"), "Network: Connect at login only where NetworkManager does it")
    ok("isAlarm === true" in sh("Sys.qml") and ("alarms and timers always ring" in page("Notifications") or "alarms and timers still ring" in page("Notifications")), "Notifications: alarms and timers ring through Do Not Disturb")
    ok("Prefs.uiSounds && Prefs.uiSoundNotify" in page("Notifications"), "Notifications: Sound reads Off when all desktop sounds are off")
    ok('"SMART read complete"' in page("Storage") and '"SMART read complete"' in TOOLS["bin/nyxus-storage"], "Storage: a health nobody could read is not shown as read")
    ok("page.aurFound === 0" in page("StoreSearch") and "aurTotal" in TOOLS["quickshell/store-io.py"], "Store search: AUR matches are counted before it says Nothing found")
    ok("clockTimeZone" not in sh("Bar.qml") and "is not used" in page("Datetime"), "Date & time: the bar clock has no zone of its own, and the page says so")
    ok("lookOwnsPaint" in page("LayerLab"), "Layer lab: says when the look in use has a paint of its own")

    # T-0125: what is behind the windows, and the screensaver, are set on Wallpaper and nowhere else
    sky = [n for n, t in PAGES.items() if re.search(r'\bvalue:\s*"headliner"', t)]
    ok(sky == ["SetPageWallpaper.qml"] and set(re.findall(r'\bvalue:\s*"(\w+)"', row("Wallpaper", "Sky"))) == {"headliner", "wallpaper", "layered"},
       "Desktop sky: one picker, on Wallpaper, with Starlight, Picture and Layers", sky)
    ok("ava planet" not in read(QS / "SettingsIndex.qml") and "More desktop sky options" not in read(QS / "SettingsIndex.qml"),
       "Settings search no longer names the lava planet or the row that led to it")
    live = sh("SetLive.qml")
    ok('"layers"' not in live and live.count('=== "layered" ? qsTr("Layers")') == 2, "Home's tile reads Layers by its stored word (it said Picture)")
    ok("setSaver" in row("Wallpaper", "Screensaver") and "setSaver" in row("Wallpaper", "Start after")
       and 'openSettings("wallpaper")' in row("Idle", "Screensaver") and not re.search(r"\bsaver_\w+\s*[:=][^\n]*\bv\b", page("Idle")),
       "Screensaver: switched and timed on Wallpaper; Keep awake shows it and leads there")
    ok('openSettings("wallpaper")' in row("Display", "Desktop sky") and 'openSettings("appearance")' not in row("Display", "Desktop sky")
       and "chosen on Wallpaper" in page("Display"), "Display: Desktop sky says Wallpaper and leads there")
    ok("saver_style" not in page("Screenlock") and "saver_style" in page("Wallpaper") and 'openSettings("wallpaper")' in row("Screenlock", "Wallpaper"),
       "Lock screen: the screensaver and its style are on Wallpaper, and a row leads there")
    ok('"power"' not in " ".join(re.findall(r"\bkeys:\s*\[([^\]]*)\]", page("Wallpaper"))) and "onCleared: page.keepSaver()" in page("Idle"),
       "  Wallpaper's Reset leaves the object they share alone, and Keep awake's puts the screensaver back")

    # nothing a page used to give back is forgotten by its Reset row
    for name, keys in (("Sound", ["ui_sound_press", "ui_sound_knock", "ui_sound_lock"]), ("Updates", ["update_channel"]), ("Usb", ["usb_action"]),
                       ("Datetime", ["clock_timezone"]), ("Appearance", ["swirl_controls", "swirl_preview"])):
        reset = " ".join(re.findall(r"\bkeys:\s*\[([^\]]*)\]", page(name)))
        ok(all('"%s"' % k in reset for k in keys), "%s: Reset still puts back %s" % (name, ", ".join(keys)))


def row_sub(name, prop): return re.search(r"readonly property string %s:(.*?)\n\n" % prop, page(name), re.S).group(1)


# ── D. the page, built ────────────────────────────────────────────────────────────────────────────────────────────────
PROBE = """import Quickshell
import QtQuick
ShellRoot {
    id: root
    property var page: hold.item
    Loader { id: hold; source: "%s.qml" }       // by file, as Settings loads a page (not every page is in qmldir)
    function rows(item, out) {
        for (var i = 0; i < item.children.length; i++) {
            var c = item.children[i];
            if (!c || !c.visible) continue;
            if (c.isSetRow === true) out.push([String(c.title), String(c.sub)]);
            rows(c, out);
        }
        return out;
    }
    function texts(item, out) {
        for (var i = 0; i < item.children.length; i++) {
            var c = item.children[i];
            if (!c || !c.visible) continue;
            if (typeof c.clicked === "function" && typeof c.text === "string") out.push(c.text);
            texts(c, out);
        }
        return out;
    }
    function notes(item, out) {
        for (var i = 0; i < item.children.length; i++) {
            var c = item.children[i];
            if (!c || !c.visible) continue;
            if (typeof c.kicker === "string" && typeof c.reading === "string") out.push([c.kicker, c.reading, String(c.caption)]);
            notes(c, out);
        }
        return out;
    }
    Timer { interval: 3500; running: true; onTriggered: { if (!root.page) { Qt.quit(); return; } %s; look.start(); } }
    Timer { id: look; interval: 700; onTriggered: { console.log("T122 " + JSON.stringify({ rows: root.rows(page, []), buttons: root.texts(page, []), notes: root.notes(page, []) })); Qt.quit(); } }
}
"""


def real(tool):      # scripts/run-tests.sh puts a stand-in `qs` first on PATH; these runs are sealed, so they take the program itself
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
        except OSError: pass
    return None


def build(qs, tree, name, settings, show="0"):
    """{title: sub} of every row on the page that can be seen, the words on its buttons, the log, and its tiles as
    [kicker, reading, caption], and the settings file as the page left it. `show`: what the page is given to draw first (an answer it would have read; never one of its
    actions, but for File sharing's, whose tool is the stand-in SHARE)."""
    with tempfile.TemporaryDirectory(prefix="t122-") as w:
        w = pathlib.Path(w)
        mine = w / "quickshell"; mine.mkdir()
        for p in tree.iterdir(): (mine / p.name).symlink_to(p)
        (mine / "zz_t0122.qml").write_text(PROBE % ("SetPage" + name, show), encoding="utf-8")
        (w / "h/.config/nyxus").mkdir(parents=True); (w / "r").mkdir(mode=0o700); (w / "bin").mkdir()
        (w / "h/.config/nyxus/settings.json").write_text(json.dumps(dict({"schema_version": 5}, **settings)))
        for tool in ("hyprctl", "udevadm", "nyxus-brightness", "nyxus-look", "nyxus-house"):
            (w / "bin" / tool).write_text("#!/bin/sh\nexit 0\n"); (w / "bin" / tool).chmod(0o755)
        (w / "h/.local/bin").mkdir(parents=True); (w / "h/.local/bin/nyxus-wallpaper-ctl").write_text(walls(settings.get("zz_wall", "flat")))
        (w / "h/.local/bin/nyxus-wallpaper-ctl").chmod(0o755)
        (w / "bin/nyxus-share").write_text(SHARE); (w / "bin/nyxus-share").chmod(0o755)
        env = {"NYXUS_BIN_DIR": str(w / "bin"), "PATH": "%s:%s" % (w / "bin", os.environ.get("PATH", "/usr/bin")), "LANG": "C.UTF-8", "HOME": str(w / "h"), "XDG_RUNTIME_DIR": str(w / "r"),
               "QT_QPA_PLATFORM": "offscreen", "PYTHONDONTWRITEBYTECODE": "1", "NYXUS_LOOK_SOCK": str(w / "no.sock"), "NYXUS_LOOK_FILE": str(w / "no/look"),
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus"}
        r = subprocess.run(["timeout", "-k", "5", "60", qs, "-p", str(mine / "zz_t0122.qml")], env=env, capture_output=True, text=True)
        left = json.loads((w / "h/.config/nyxus/settings.json").read_text())
    log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
    m = re.search(r"T122 (\{.*\})", log)
    got = json.loads(m.group(1)) if m else {"rows": [], "buttons": [], "notes": []}
    return dict(got["rows"]), got["buttons"], log, got["notes"], left


# What `nyxus-share status` answers on an installed machine: there is no ISO package list there, so nothing counts as packaged.
STALE = "SMB browsing backend is missing; serving this computer needs the samba package"
REFUSED = "Use network:///, smb://, sftp:// or nfs://"
STATUS = {"ok": True, "note": STALE, "packaged": {"gvfs-smb": False, "samba": False}, "servingPossible": False, "servingActive": False, "shares": [],
          "tools": {"gio": True, "smbd": True, "net": True}}
SHARE = "#!/bin/sh\nif [ \"$1\" = status ]; then echo '%s'; else echo '%s'; exit 1; fi\n" % (json.dumps(STATUS), json.dumps({"ok": False, "note": REFUSED}))
HAS_SMB, NO_SMB = ("page.gvfs = %s; page.gvfsKnown = true" % g for g in ("{ smb: true, wsdd: true, dnssd: true }", "({})"))
# Two pictures, one of them cut in layers; `current` is the one a run names (zz_wall, a word only this test uses).
FLAT, DEEP = (str(REPO / "hypr/walls" / n) for n in ("nyxus-rose-tile.png", "nyxus-rose-tile-deep.png"))     # any two small pictures


def walls(current):
    out = {"list ": "flat\t%s\tuser\t\ndeep\t%s\tuser\t/w/deep" % (FLAT, DEEP), "current ": "%s\t%s" % (current, {"flat": FLAT, "deep": DEEP}[current]),
           "cycle status": "off", "cycle interval": "900", "ws daemon": "off", "ws list": "[]"}
    return "#!/bin/sh\ncase \"$1 $2\" in\n%s\nesac\n" % "\n".join("\"%s\") cat <<'E'\n%s\nE\n;;" % kv for kv in out.items())


TIMERS = {"power": {"saver_on": 1, "saver_secs": 300, "lock_secs": 1200, "kept": 7}}
SAVE = "; SettingsStore.flush()"
OLD = {"theme_master": False, "material_rose": False}
APP = {"id": "a", "pkgs": ["a"], "summary": "", "version": "", "installed": False, "repo": ""}
FOUND = {"ok": True, "helper": True, "notes": [], "catalog": [dict(APP, name="Alpha", source="aur"), dict(APP, name="Beta", source="pacman")],
         "pacman": [], "pacmanTotal": 0, "flatpak": [], "flatpakTotal": 0, "aur": [dict(APP, name="Gamma", source="aur")], "aurTotal": 3}
ONLY_AUR = dict(FOUND, catalog=[], aurTotal=1)
MANY = [{"name": "pkg%d" % i, "versions": "1 -> 2"} for i in range(20)]
CHANGE = {"when": "2026-12-01T10:00:00-0500", "status": "completed", "upgraded": MANY, "installed": [], "removed": [], "downgraded": [], "reinstalled": []}
RUNS = {
    "standard": ("Appearance", {}),
    "controls": ("Appearance", {"swirl_controls": True}),
    "older":    ("Appearance", OLD),
    "ember":    ("Appearance", dict(OLD, look_set="magma")),
    "sound":    ("Sound", {}),
    "rooms on": ("Station", {"station_enabled": True}),
    "rooms off": ("Station", {"station_enabled": False}),
    "orbit":    ("Screenlock", {"lock_scene": "sky"}),
    "ocular":   ("Screenlock", {"lock_scene": "ocular"}),
    "usb":      ("Usb", {"usb_action": "ask"}),
    "updates":  ("Updates", {}, "page.history = [%s]; page.histState = \"good\"; page.historyOpen = 0" % json.dumps(CHANGE)),
    "store":    ("StoreSearch", {"app_store_include_aur": True}, "page.ranQuery = 'x'; page.res = %s" % json.dumps(FOUND)),
    "only aur": ("StoreSearch", {"app_store_include_aur": True}, "page.ranQuery = 'x'; page.res = %s" % json.dumps(ONLY_AUR)),
    "sharing":  ("Sharing", {}, HAS_SMB),
    "no smb":   ("Sharing", {}, NO_SMB),
    "refused":  ("Sharing", {}, HAS_SMB + "; page.browseNetwork('ftp://host/')"),
    "wallpaper": ("Wallpaper", dict(TIMERS, sky_mode="layered", layered_wall_base="/w/deep", zz_wall="deep")),
    "saver":    ("Wallpaper", TIMERS, "page.setSaver({ saver_secs: 900 }); page.setSaver({ saver_on: 0 })" + SAVE),
    "saver new": ("Wallpaper", {}, "page.setSaver({ saver_on: 0 })" + SAVE),
    "layers":   ("Wallpaper", {"zz_wall": "deep"}, "page.chooseSky('layered')" + SAVE),
    "no layers": ("Wallpaper", {}, "page.chooseSky('layered')" + SAVE),
    "picture":  ("Wallpaper", {"zz_wall": "deep"}, "page.chooseSky('wallpaper')" + SAVE),
    "lock":     ("Idle", TIMERS, "page.setLock(0)" + SAVE),
    "lock reset": ("Idle", {"power": dict(TIMERS["power"], saver_secs=900)}, "SettingsStore.clearValues(['power']); page.keepSaver()" + SAVE),     # what its Reset does
}


def part_page():
    print("D. the pages, built headless")
    qs = real("qs")
    if not qs:
        print("  skip  qs (Quickshell) is not installed here: the pages were not built"); return
    with tempfile.TemporaryDirectory(prefix="t122-tree-") as td:
        tree = pathlib.Path(td) / "quickshell"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", "tests", "archive"))
        with ThreadPoolExecutor(4) as pool:
            got = dict(zip(RUNS, pool.map(lambda r: build(qs, tree, *r), RUNS.values())))
    for k, (rows, _, log, _, _) in got.items():
        errs = [l for l in log.splitlines() if re.search(r"SetPage\w+\.qml.*(?:Error|Cannot|Unable|undefined|is not)", l)]
        ok(rows and not errs, "%s: the page builds, without an error of its own (%d rows)" % (k, len(rows or {})), errs[:4] or log[-900:])
    if not all(g[0] for g in got.values()): return
    R, B = {k: v[0] for k, v in got.items()}, {k: v[1] for k, v in got.items()}
    ok("move to the beat" in R["standard"].get("Follow music", ""), "standard look: Follow music is there and says what moves", sorted(R["standard"]))
    gone = {"Theme", "Swirl colour", "Paint in controls"} & set(R["standard"])
    ok(not gone, "standard look: no Theme, Swirl colour or Paint in controls row", sorted(gone))
    ok("Paint in controls" not in R["controls"], "a saved Paint in controls does not bring its rows back")
    ok("Swirl colour" in R["older"], "older look: Swirl colour is offered, because there it works", sorted(R["older"]))
    ok("Theme" in R["ember"] and "Swirl colour" not in R["ember"], "Ember: the Theme row is there, with the way back to the standard look", sorted(R["ember"]))
    ok(not {"Press", "Knock", "Lock"} & set(R["sound"]) and {"Notify", "UI volume"} <= set(R["sound"]), "Sound: only the switches that work", sorted(R["sound"]))
    grid = {"Grid size", "Wrap at the edges", "Switch speed"}
    ok(grid <= set(R["rooms on"]) and not grid & set(R["rooms off"]), "Rooms: the grid's rows are there while Rooms is on")
    earth = {"Earth", "Earth size", "Earth position", "Thunderstorms"}
    ok(earth <= set(R["orbit"]) and R["ocular"] == R["orbit"], "Lock screen: the Earth's rows are there in orbit, and an older file's scene \"ocular\" is that same page (T-0207)", sorted(R["ocular"]))
    ok("After connecting" in R["usb"], "USB: After connecting is there with an old Ask saved")
    ok("Update channel" not in R["updates"], "Updates: no channel row")
    ok("8 more packages" in R["updates"] and "Copy" in B["updates"], "Updates: an opened change of 20 packages has a Copy button for the whole list", B["updates"])
    ok({"Alpha", "Beta", "3 matches in the AUR"} <= set(R["store"]) and B["store"].count("Install") == 1 and B["store"].count("Open the Store") == 2,
       "Store search: an AUR pick opens the Store, a system package installs here, and the AUR matches have a row", (sorted(R["store"]), B["store"]))
    ok("1 match in the AUR" in R["only aur"] and "Nothing found" not in R["only aur"], "Store search: a name only the AUR has is not Nothing found", sorted(R["only aur"]))
    ok("Lava planet" not in R["ember"] and R["standard"].get("Desktop sky") == "Starlight · set on Wallpaper", "Appearance: no planet under any look, and one row that leads to the sky's picker", sorted(R["ember"]))
    left = {k: v[4] for k, v in got.items()}
    ok(R["wallpaper"].get("Sky", "").startswith("Layers ·") and {"Screensaver", "Start after", "Preview"} <= set(R["wallpaper"]), "Wallpaper: Layers is named, and the screensaver is there", R["wallpaper"])
    ok(left["saver"]["power"] == {"saver_on": 0, "saver_secs": 900, "lock_secs": 1200, "kept": 7}, "Wallpaper: setting the screensaver keeps the lock timer", left["saver"].get("power"))
    ok(left["saver new"]["power"] == {"saver_on": 0, "saver_secs": 300, "lock_secs": 600}, "  and on a fresh machine writes the shipped lock timer beside it", left["saver new"].get("power"))
    ok("Start after" not in R["saver"] and "Reset Screensaver" in R["saver"] and "Reset Screensaver" not in R["wallpaper"], "  with it off there is no delay row, and its own Reset is there only when something changed", sorted(R["saver"]))
    ok((left["layers"].get("sky_mode"), left["layers"].get("layered_wall_base")) == ("layered", "/w/deep"), "Wallpaper: Layers takes the pair of the picture on the desktop", left["layers"])
    ok("sky_mode" not in left["no layers"] and "has no layers" in R["no layers"].get("Sky", ""), "  and with a picture that has none it says so and stores nothing", (left["no layers"], R["no layers"].get("Sky")))
    ok(left["picture"].get("sky_mode") == "wallpaper", "  and Picture is the flat picture, even when it could be layered", left["picture"])
    ok(left["lock"]["power"] == dict(TIMERS["power"], lock_secs=0) and R["lock"].get("Screensaver") == "On after 5 min idle · set on Wallpaper",
       "Keep awake: switching the lock off keeps the screensaver, which it shows", (left["lock"].get("power"), R["lock"]))
    ok(left["lock reset"]["power"] == {"saver_on": 1, "saver_secs": 900, "lock_secs": 600, "kept": 7} and "Reset Keep awake" in R["lock"] and "Reset Keep awake" not in R["lock reset"],
       "  and its Reset puts back the lock timer only", (left["lock reset"].get("power"), sorted(R["lock"])))
    tiles = {k: {t[0]: t[1:] for t in got[k][3]} for k in ("sharing", "no smb", "refused")}
    said = {k: t.get("NOTE", ["", ""])[1] for k, t in tiles.items()}
    ok(tiles["sharing"].get("BROWSING", [""])[0] == "Installed" and tiles["sharing"].get("SAMBA", [""])[0] == "Installed" and said["sharing"] == "",
       "File sharing: with browsing and Samba installed, no note says they are missing", tiles["sharing"])
    ok(not any("backend is missing" in str(t) for t in tiles.values()), "File sharing: 'SMB browsing backend is missing' is never on the page", said)
    ok(tiles["no smb"].get("BROWSING", [""])[0] == "Missing" and "gvfs-smb" in said["no smb"], "File sharing: with browsing missing, the note names the package", tiles["no smb"])
    ok(said["refused"] == REFUSED, "File sharing: what an action answered stays up after the status is read again", said["refused"])


if __name__ == "__main__":
    part_wiring(); part_values(); part_words(); part_page()
    print("\n%s" % ("all good" if not bad else "%d FAILED" % bad))
    sys.exit(1 if bad else 0)
