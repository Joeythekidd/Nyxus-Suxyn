#!/usr/bin/env python3
"""test_t0146_settings_stages.py [TREE] [--no-live]: twelve more Settings pages open on a stage of their own (T-0146).

The pages: Backup, Keyboard, Usb, Pending, Services, Sharing, Shortcuts, Startup, Store, StoreSearch, Terminal, Weather.
Their stages are built from the kit T-0144 put in SetHero.qml; this task adds no part to it and copies none.

  1. each page says it brings its own stage, builds it from the kit under the look it belongs to, names it for a
     screen reader, and keeps its older summary for the other look
  2. each stage is its own idea, drawn from what the page really holds; no two share a shape; no reading is
     written in by hand
  3. what is wrong comes first: the fault is asked before the healthy headline, on every page that can have one
  4. cheap at rest: no stage runs a clock, a process or an endless animation; the readers this task adds are
     started by the page opening or by a change, never by a timer
  5. every section a pill opens is a section of the page; the actions the old hero had are on the stage; the
     actions drop under the pills when the widest pill does not fit beside them
  6. the audit's three: USB link speed is read from the kernel's own files (the page's command is run on a small
     stand-in tree), Services counts failed ones in both scopes and names them first, Backup draws the last
     fourteen days from the tool's own record (the page's own code is run on a made-up record)
  7. things carry their own colour: apps, devices and places are drawn by the kit's Mark, a profile's accent is
     read from the terminal's own table (the page's command is run on this tree's helper), no stage picks a colour
  8. Qt 6 qmllint reads the twelve files with no error (the linter is first proved on a planted fault)
  9. live (needs cage and qs; skipped with a note when they are missing or with --no-live): the twelve pages load
     in a sealed headless session, each shows one stage and no hero, and none writes a type or script error.
     The session's PATH is this test's stand-ins and the system's own tools only, its HOME is a scratch folder,
     its system bus address points nowhere, and the terminal helper is told not to signal running terminals.

Exit 0 = all pass."""
import os
import re
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True

ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
LIVE = "--no-live" not in sys.argv[1:]
ROOT = os.path.abspath(ARGS[0] if ARGS else os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
KIT = "SetHero.qml"
# page -> (readings its scene is drawn from, [fault asked first, ..., the healthy headline] in its title)
PAGES = {
    "SetPageBackup.qml": (["page.nights", "page.nightsTop", "page.bkLastRun", "page.bkJob.pct", "page.bkTargets"],
                          ["page.bkStatusFailed", "page.lastFailed", "page.nightsMissed", 'qsTr("Backed up %1 %2")']),
    "SetPageKeyboard.qml": (["page.delayMs", "page.ratePerS", "page.lettersInSpan", "page.boards"],
                            ["page.badLayout", "page.boards.length === 0", "page.layoutName("]),
    "SetPageUsb.qml": (["page.gear", "page.speedText(", "page.speedFrac(", "page.disks"],
                       ["UsbWatch.lastError", 'qsTr("%1 drives plugged in")']),
    "SetPagePending.qml": (["page.wantedKey", "page.wantedFile", "page.entry"], []),
    "SetPageServices.qml": (["page.failedAll", "page.mine", "page.theirs", "page.pick("],
                            ["page.noneRead", "page.failedAll.length > 0", 'qsTr("All services are well")']),
    "SetPageSharing.qml": (["page.shares", "page.servingActive", "page.myName", "page.deviceIcon("],
                           ["page.statusFailed", "page.servingActive"]),
    "SetPageShortcuts.qml": (["page.lanes", "page.conflicts", "page.userBinds", "page.binds"],
                             ["page.unread", "page.conflicts.length", 'qsTr("%1 shortcuts")']),
    "SetPageStartup.qml": (["page.entries", "page.enabledCount", "page.hypr", "page.dex"],
                           ["page.failed", "!page.dex", 'qsTr("%1 apps start with you")']),
    "SetPageStore.qml": (["page.shelfCount", "page.aurOn", "page.flatpakOn", "page.asksFirst"],
                         ["page.signFault", 'qsTr("Nyxus Store")']),
    "SetPageStoreSearch.qml": (["page.foundPicks", "page.foundSystem", "page.foundFlatpak", "page.foundAur"],
                               ["page.txBad", "page.silentSources", 'qsTr("%1 apps found")']),
    "SetPageTerminal.qml": (["page.tabs", "page.accentHex", "page.openLine", "page.vCursor"],
                            ["page.probeFailed", "!page.installed", "page.lastFailed", 'qsTr("Ghostty")']),
    "SetPageWeather.qml": (["page.wx", "page.wxLine", "page.wxAge", "page.wxRaw"],
                           ["page.failedUnits", "!page.wxHas", "page.wx.stale", "page.wx.place"]),
}
# the readers this task adds: (page, id, what starts it)
READERS = [("SetPageUsb.qml", "gearProc"), ("SetPageKeyboard.qml", "boardsProc"), ("SetPageStore.qml", "shelfProc"),
           ("SetPageTerminal.qml", "accentFile"), ("SetPageWeather.qml", "fxFile")]
BUTTONS = {
    "SetPageBackup.qml": ["page.bkRun(0)", 'Bus.openSettings("recovery")', 'Bus.openSettings("storage")'],
    "SetPageKeyboard.qml": ['Bus.openSettings("shortcuts")'],
    "SetPageStore.qml": ['qsTr("Open the Store")', 'qsTr("Find & install apps")'],
    "SetPageStoreSearch.qml": ['qsTr("Open the Store")'],
    "SetPageTerminal.qml": ['qsTr("Open terminal")', "page.openTerminal("],
    "SetPageWeather.qml": ['qsTr("Open Weather")', "Bus.openWeather()"],
    "SetPageServices.qml": ["page.refresh("],
    "SetPagePending.qml": ['qsTr("Back to Settings home")'],
}
STAND_INS = {}
for _n in ("scanimage lpstat lpinfo lpadmin cupsctl bluetoothctl rfkill nmcli busctl gsettings hyprctl notify-send nyxus-chromium nyxus-mono-audio "
           "nyxus-publish-look nyxus-qt-look nyxus-shader pgrep pkexec pkill powerprofilesctl run0 setsid sudo systemctl wl-copy xdg-open "
           "ghostty nyxus-terminal nyxus-backup nyxus-undo snapper").split():
    STAND_INS[_n] = "exit 1"
fails = 0


def ok(cond, what, extra=""):
    global fails
    if not cond:
        fails += 1
    print(("ok    " if cond else "FAIL  ") + what + ("" if cond or not extra else ": " + str(extra)[:900]))
    return bool(cond)


def read(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as fh:
        return fh.read()


def scrub(src):
    """The source with comments blanked and the inside of strings blanked; offsets and lines are kept."""
    out, i, n = list(src), 0, len(src)
    while i < n:
        c = src[i]
        if c == "/" and i + 1 < n and src[i + 1] == "/":
            j = src.find("\n", i)
            j = n if j < 0 else j
            out[i:j] = " " * (j - i)
            i = j
        elif c == "/" and i + 1 < n and src[i + 1] == "*":
            j = src.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out[i:j] = [ch if ch == "\n" else " " for ch in src[i:j]]
            i = j
        elif c in "\"'`":
            j = i + 1
            while j < n and src[j] != c:
                j += 2 if src[j] == "\\" else 1
            out[i + 1:j] = [ch if ch == "\n" else " " for ch in src[i + 1:j]]
            i = j + 1
        else:
            i += 1
    return "".join(out)


def block(src, bare, start):
    """The text of the { } block that opens at or after `start` (matched on the scrubbed source)."""
    a = bare.find("{", start)
    if a < 0:
        return ""
    depth = 0
    for j in range(a, len(bare)):
        if bare[j] == "{":
            depth += 1
        elif bare[j] == "}":
            depth -= 1
            if depth == 0:
                return src[start:j + 1]
    return ""


def no_comments(src):
    """Comments blanked, strings kept (for reading what the code says)."""
    bare, out = scrub(src), list(src)
    for m in re.finditer(r"//[^\n]*|/\*.*?\*/", src, re.S):
        if bare[m.start():m.end()].strip() == "":      # a real comment is blank in the scrubbed text
            out[m.start():m.end()] = [ch if ch == "\n" else " " for ch in src[m.start():m.end()]]
    return "".join(out)


def shell_of(src, proc_id):
    """The sh -c text of the Process with this id, as the shell gets it."""
    m = re.search(r"id:\s*%s\b.*?command:\s*\[\s*\"sh\",\s*\"-c\",(.*?)\]\s*\n\s*stdout:" % proc_id, src, re.S)
    if not m:
        return ""
    parts = re.findall(r"'((?:[^'\\]|\\.)*)'", m.group(1))
    return re.sub(r"\\(.)", lambda k: k.group(1), "".join(parts))


# ── 1. the twelve pages ──────────────────────────────────────────────────────────────────────────
print("== 1. each page brings its own stage, built from the kit")
kit_bare = scrub(read(KIT))
PARTS = re.findall(r"^\s*component\s+(\w+)\s*:", kit_bare, re.M)
ok(len(PARTS) >= 15 and len(PARTS) == len(set(PARTS)), "the kit in SetHero.qml declares each part once", PARTS)
second = [n for n in sorted(os.listdir(ROOT)) if re.match(r"SetStage\w*\.qml$", n) and len(read(n).splitlines()) > 12]
ok(not second, "this task adds no second kit: a SetStage*.qml file is at most an alias of a SetHero part", second)
stage_of, code_of = {}, {}
for name in PAGES:
    src = read(name)
    bare = scrub(src)
    code = no_comments(src)
    code_of[name] = code
    ok(re.search(r"^\s*ownStage:\s*true\b", bare, re.M), name + " says it brings its own stage (ownStage: true)")
    m = re.search(r"Loader\s*\{[^{}]*?sourceComponent:\s*SetHero\.Stage\s*\{", bare, re.S)
    if not ok(m, name + " opens on a Loader whose component is SetHero.Stage"):
        stage_of[name] = ""
        continue
    head = bare[m.start():m.end()]
    ok(re.search(r"active:\s*Theme\.mxBleed\b", head) and re.search(r"visible:\s*active\b", head),
       name + ": the stage exists only under the look it belongs to, and leaves no gap otherwise")
    ok(len(re.findall(r"sourceComponent:\s*SetHero\.Stage\s*\{", bare)) == 1, name + " has one stage")
    stage = block(code, bare, bare.find("SetHero.Stage", m.start()))
    stage_of[name] = stage
    ok(re.search(r"\bname:\s*qsTr\(", stage), name + ": the stage has a translated name for a screen reader")
    used = set(re.findall(r"\bSetHero\.(\w+)\s*\{", bare))
    ok("Stage" in used and "Words" in used and used <= set(PARTS), name + ": every SetHero.<Part> it uses is a declared kit part", sorted(used - set(PARTS)))
    old = re.search(r"SetInstGeneric\s*\{", bare)
    ok(old and re.search(r"visible:\s*!Theme\.mxBleed\b", block(src, bare, old.start())) and old.start() > m.start(),
       name + ": the older summary is kept for the other look and steps back under this one")
    ok(not re.search(r"\b(heroTitle|heroSub|heroReads|heroActions)\s*:", bare), name + ": no second hero is left under the stage")

# ── 2. its own idea, from real state ─────────────────────────────────────────────────────────────
print("== 2. each stage is its own idea, drawn from what the page really holds")


def shape(stage):
    s = scrub(stage)
    s = re.sub(r"\b(page|Sys|Prefs|SettingsStore|Theme|UsbWatch|UpdateWatch)\.\w+", "X", s)
    s = re.sub(r"\d+(\.\d+)?", "0", s)
    return re.sub(r"\s+", "", s)


def tokens(stage):
    return set(re.findall(r"\b(?:page|Sys|UsbWatch)\.\w+", stage))


shapes = {n: shape(s) for n, s in stage_of.items() if s}
twins = [(a, b) for a in shapes for b in shapes if a < b and shapes[a] == shapes[b]]
ok(len(shapes) == len(PAGES) and not twins, "no two stages share a shape", twins)
for name, (state, _order) in PAGES.items():
    stage = stage_of.get(name, "")
    lost = [t for t in state if t not in stage]
    ok(stage and not lost, name + ": the scene reads the page's own state", lost)
    own = tokens(stage) - set().union(*[tokens(s) for n, s in stage_of.items() if n != name]) - {"page.reveal"}
    ok(len(own) >= 2, name + ": at least two readings on its stage are on no other stage", sorted(own))
    made_up = re.findall(r"\b(?:value|title|sub|caption):\s*\"[^\"]*\d[^\"]*\"", stage)
    ok(not made_up, name + ": no reading on the stage is written in by hand", made_up)

# ── 3. what is wrong comes first ─────────────────────────────────────────────────────────────────
print("== 3. what is wrong is asked before the healthy headline")
for name, (_state, order) in PAGES.items():
    if not order:
        continue
    stage = stage_of.get(name, "")
    m = re.search(r"\n\s*title:(.*?)\n\s*(?:sub|kicker|tone):", stage, re.S)
    title = m.group(1) if m else ""
    at = [title.find(t) for t in order]
    ok(title and all(a >= 0 for a in at) and at == sorted(at), name + ": its headline asks " + ", then ".join(order[:-1]) + " before saying all is well", at)
    ok(re.search(r"\n\s*sub:", stage), name + ": the line under the headline says what to do about it")

# ── 4. cheap at rest ─────────────────────────────────────────────────────────────────────────────
print("== 4. nothing runs on a clock")
for name, stage in stage_of.items():
    busy = re.findall(r"\bTimer\s*\{|\bProcess\s*\{|loops:\s*Animation\.Infinite|\bFrameAnimation\b|NumberAnimation\s+on\b|Date\.now\(\)", scrub(stage))
    ok(stage and not busy, name + ": its stage starts no timer, no process, no endless animation and reads no clock", busy)
    durs = re.findall(r"duration:\s*([^;\n}]+)", stage)
    ok(all("Theme." in d for d in durs), name + ": every move on its stage takes a Theme time", durs)
for name, rid in READERS:
    code = code_of[name]
    bare = scrub(code)
    timers = [block(code, bare, m.start()) for m in re.finditer(r"\bTimer\s*\{", bare)]
    ok(re.search(r"\bid:\s*%s\b" % rid, bare) and not any(rid in t for t in timers), "%s: no timer starts %s" % (name, rid))
ok(re.search(r"id:\s*fxFile\b[^}]*watchChanges:\s*false", code_of["SetPageWeather.qml"], re.S), "Weather: the saved forecast is read when the page is shown, not watched")
ok(re.search(r"target:\s*UsbWatch;\s*function onDevicesChanged\(\)\s*\{\s*page\.gearReload\(\)", code_of["SetPageUsb.qml"]),
   "USB: the bus is read again when something is plugged in or pulled, and at no other time")
ok("curl" not in "".join(stage_of.values()) and "XMLHttpRequest" not in "".join(stage_of.values()), "no stage sends anything to the internet")

# ── 5. real controls ─────────────────────────────────────────────────────────────────────────────
print("== 5. a pill opens a real section, and the old actions are still there")
for name, stage in stage_of.items():
    goes = re.findall(r"page\.reveal\((\w+)\)", code_of[name])
    src = scrub(read(name))
    lost = sorted(set(g for g in goes if not re.search(r"\bid:\s*%s\b" % g, src)))
    ok(not lost, name + ": every section a pill opens is a section the page has", lost)
for name, want in BUTTONS.items():
    lost = [w for w in want if w not in stage_of.get(name, "")]
    ok(not lost, name + ": the actions its hero had are on its stage", lost)
# a pill has no way to shorten itself, so the row gives way: the actions drop under the pills when the widest pill
# does not fit beside them (a longer language, larger text, a narrow window), and a name from outside is cut
for name, stage in stage_of.items():
    if "id: acts" not in stage:
        continue
    ok(re.search(r"GridLayout\s*\{\s*id:\s*foot\b", stage) and "columns: acts.implicitWidth + foot.widest + Theme.s5 <= foot.width ? 2 : 1" in stage
       and re.search(r"pills\.children\[i\]\.visible\)\s*m = Math\.max\(m, pills\.children\[i\]\.implicitWidth\)", stage)
       and re.search(r"Flow\s*\{\s*id:\s*pills\b", stage) and re.search(r"RowLayout\s*\{\s*id:\s*acts\b", stage),
       name + ": the actions share a row with the pills only while the widest pill fits beside them")
    beside = re.search(r"RowLayout\s*\{[^{}]*\bFlow\s*\{", scrub(stage))
    ok(not beside, name + ": no row of pills is squeezed beside something in a plain row")
ok(sum(1 for s in stage_of.values() if "id: acts" in s) >= 10, "ten of the stages have actions beside their pills, and all ten give way")
for name, free in (("SetPageKeyboard.qml", "page.brief(modelData.name)"), ("SetPageServices.qml", "page.brief(page.selected"), ("SetPageServices.qml", "page.brief(failedPill.modelData.unit"),
                   ("SetPageStoreSearch.qml", "page.brief(page.ranQuery)"), ("SetPageWeather.qml", "page.brief(page.hereInfo.name)")):
    ok(free in stage_of[name] and re.search(r"function brief\(s\)[^\n]*s\.length > 34 \? s\.slice\(0, 33\)", code_of[name]),
       name + ": a name from outside (%s) is cut to what a pill can hold" % free)

# ── 6. the audit's three ─────────────────────────────────────────────────────────────────────────
print("== 6. USB link speed, failed services first, the backup's nights")
usb = code_of["SetPageUsb.qml"]
cmd = shell_of(read("SetPageUsb.qml"), "gearProc")
ok('"$d/speed"' in cmd and "/sys/bus/usb/devices/" in cmd, "USB: the link speed is read from /sys/bus/usb/devices/*/speed")
ok(not re.search(r"\b(sudo|pkexec|run0|udevadm trigger|tee)\b|>\s*/(?!dev/null)", cmd), "USB: the reader only reads", cmd)
ok(re.search(r"qsTr\(\"%1 Gbit/s\"\)", usb) and re.search(r"qsTr\(\"%1 Mbit/s\"\)", usb), "USB: a speed is said in Gbit/s or Mbit/s")
ok(re.search(r"page\.speedText\(", block(usb, scrub(usb), usb.find("id: drivesCard") - 40)), "USB: a drive's row says the speed its link runs at")
if cmd and shutil.which("sh"):
    work = os.path.realpath(tempfile.mkdtemp(prefix="t0146-usb-"))
    try:
        def put(rel, text=None):
            p = os.path.join(work, rel)
            os.makedirs(os.path.dirname(p) if text is not None else p, exist_ok=True)
            if text is not None:
                with open(p, "w", encoding="utf-8") as fh:
                    fh.write(text + "\n")
        put("usb/usb1/speed", "480")                                  # a root hub: not a thing somebody plugged in
        put("usb/1-0:1.0/bInterfaceClass", "09")                      # an interface, not a device
        put("usb/1-1/speed", "480"); put("usb/1-1/bDeviceClass", "09")           # a hub
        for f, v in (("speed", "5000"), ("manufacturer", "Acme"), ("product", "Fast_Stick"), ("bDeviceClass", "00")):
            put("usb/1-2/" + f, v)
        put("usb/1-2/1-2:1.0/bInterfaceClass", "08"); put("usb/1-2/1-2:1.0/bInterfaceProtocol", "50")
        put("usb/1-2/1-2:1.0/host0/target0/0:0:0:0")
        for f, v in (("speed", "1.5"), ("manufacturer", "Keys"), ("product", "Board"), ("bDeviceClass", "00")):
            put("usb/1-3/" + f, v)
        put("usb/1-3/1-3:1.0/bInterfaceClass", "03"); put("usb/1-3/1-3:1.0/bInterfaceProtocol", "01")
        put("block/sdx")
        os.symlink(os.path.join(work, "usb/1-2/1-2:1.0/host0/target0/0:0:0:0"), os.path.join(work, "block/sdx/device"))
        here = cmd.replace("/sys/bus/usb/devices", os.path.join(work, "usb")).replace("/sys/block", os.path.join(work, "block"))
        r = subprocess.run(["sh", "-c", here], capture_output=True, text=True, timeout=20, env={"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8"})
        rows = [l.split("\t") for l in r.stdout.splitlines()]
        ok(r.returncode == 0 and [x[0] for x in rows] == ["1-2", "1-3"], "USB reader on a stand-in bus: hubs and interfaces are left out, devices are listed", (r.returncode, r.stdout, r.stderr))
        ok(len(rows) == 2 and rows[0][1] == "5000" and rows[0][2:4] == ["Acme", "Fast_Stick"] and rows[0][4].split() == ["00", "08", "50"] and rows[0][5].split() == ["sdx"],
           "USB reader: a drive's speed, maker, name, kind and disk come out of the kernel's files", rows[:1])
        ok(len(rows) == 2 and rows[1][1] == "1.5" and rows[1][4].split() == ["00", "03", "01"] and rows[1][5].strip() == "", "USB reader: a keyboard is listed with its own speed and no disk", rows[1:])
    finally:
        shutil.rmtree(work, ignore_errors=True)
else:
    ok(bool(cmd), "the USB reader's command is read from the page")

svc = code_of["SetPageServices.qml"]
m = re.search(r"readonly property var failedAll:", svc)
fa = block(svc, scrub(svc), m.start()) if m else ""
ok("page.userUnits" in fa and "page.systemUnits" in fa and fa.count('=== "failed"') == 2, "Services: failed ones are counted in both scopes, yours and the system's")
st = stage_of["SetPageServices.qml"]
ok(re.search(r"model:\s*page\.failedAll\b", st) and re.search(r"page\.pick\(", st) and re.search(r"tone:\s*\"bad\"", st),
   "Services: each failed service stands on the stage by name, in red, and a press goes to it")
lane = re.search(r"\bLane\s*\{", st)
ok(lane and 0 <= st.find("model: page.failedAll") < lane.start(), "Services: the failed ones come before the roll call")

bk = code_of["SetPageBackup.qml"]
bbare = scrub(bk)
m = re.search(r"readonly property var nights:", bbare)
nights_js = block(bk, bbare, bbare.find("{", m.start())) if m else ""
ok("page.bkRuns" in nights_js and "page.nightSpan" in nights_js, "Backup: the nights are built from the backup tool's own record of its runs")
ok(re.search(r"readonly property bool nightsMissed:\s*page\.bkScheduled && page\.daysSince >= 2", bk),
   "Backup: nights count as missed only when it runs daily and at least one whole night went by")
ok(re.search(r"readonly property int daysSince:\s*page\.bkLastAge < 0 \? -1 : Math\.floor\(page\.bkLastAge / 1440\)", bk), "Backup: the days without one are whole days since the newest run")
sb = stage_of["SetPageBackup.qml"]
ok(re.search(r"value:\s*page\.bkAgeValue\(\)", sb) and re.search(r"hot:\s*page\.lastFailed", sb) and 'qsTr("did not finish")' in sb,
   "Backup: the stage says how old the last run is and whether it finished")
ok(re.search(r"page\.bkJob\.busy", sb) and re.search(r"SetHero\.Meter\s*\{[^}]*page\.bkJob\.pct", sb), "Backup: a run that is going shows how far it is")
rd = block(bk, bbare, bbare.find("id: bkStatusProc") - 30)
ok(rd.count("page.bkStatusFailed = true") == 2 and "page.bkStatusFailed = false" in rd, "Backup: an answer that cannot be read is known as that, and is not shown as 'no backup'")
node = shutil.which("node")
if not node or not nights_js:
    print("skip  node is needed to run the page's own nights code (node: %s)" % bool(node))
else:
    js = r"""
const pad = n => (n < 10 ? "0" : "") + n;
const stamp = (daysAgo, h) => { const d = new Date(); d.setDate(d.getDate() - daysAgo); d.setHours(h, 5, 0, 0);
  return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()) + "T" + pad(h) + ":05:00"; };
const page = { nightSpan: 14, bkDays: null, bkRuns: [
  { when: stamp(20, 0), ok: true, bytes: 9e9 }, { when: stamp(3, 0), ok: false, bytes: 0 },
  { when: stamp(1, 0), ok: false, bytes: 0 }, { when: stamp(1, 1), ok: true, bytes: 4e9 }, { when: "not a date", ok: true, bytes: 1 },
  { when: stamp(0, 0), ok: true, bytes: 8e9 } ] };
// the page's clock (T-0243): the days are counted from the page's own today, here the moment of this run
page.dayOf = ms => { const d = new Date(ms); return Math.round(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / 86400000); };
page.dateOf = day => { const d = new Date(day * 86400000); return new Date(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()); };
page.dayNow = page.dayOf(Date.now());
const nights = (function () %s)();
const day = n => { const d = new Date(); d.setDate(d.getDate() - n); return d.getDate(); };
console.log(JSON.stringify({ n: nights.length, today: nights[13].today, others: nights.slice(0, 13).some(x => x.today),
  dom: nights.every((x, i) => x.dom === day(13 - i)), ran: nights.map(x => x.ran).join(""), bad: nights.map(x => x.bad ? 1 : 0).join(""),
  bytes: [nights[12].bytes, nights[13].bytes] }));
""" % nights_js
    r = subprocess.run([node, "-e", js], capture_output=True, text=True, timeout=30)
    try:
        import json
        got = json.loads(r.stdout)
    except ValueError:
        got = {}
    ok(got.get("n") == 14 and got.get("today") is True and got.get("others") is False and got.get("dom") is True,
       "Backup nights (the page's own code): fourteen days, oldest first, the last one is today", (r.stdout, r.stderr[-400:]))
    ok(got.get("ran") == "00000000001021", "Backup nights: a day has a run only where the record has one; an old run and an unreadable date add nothing", got.get("ran"))
    ok(got.get("bad") == "00000000001000", "Backup nights: a day is red when its newest run did not finish, and not when a later run that day did", got.get("bad"))
    ok(got.get("bytes") == [4e9, 8e9], "Backup nights: an upright is as tall as what that run checked", got.get("bytes"))

# ── 7. things carry their own colour ─────────────────────────────────────────────────────────────
print("== 7. things carry their own colour")
USES = {"SetPageBackup.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*page\.placeIcon\("],
        "SetPageKeyboard.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*\"input-keyboard\""],
        "SetPageUsb.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*page\.kindIcon\["],
        "SetPageSharing.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*\"computer\"", r"icon:\s*\"folder-remote\"", r"page\.deviceIcon\("],
        "SetPageShortcuts.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*\"input-keyboard\""],
        "SetPageStartup.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*String\(app\.modelData\.icon"],
        "SetPageStore.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*\"nyxus-store\""],
        "SetPageStoreSearch.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*String\(pick\.modelData\.icon", r"SetHero\.Mark\s*\{[^}]*icon:\s*\"nyxus-store\""],
        "SetPageTerminal.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*\"nyxus-terminal\"", r"SetHero\.Own\s*\{[^}]*given:"],
        "SetPageWeather.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*\"nyxus-weather\""]}
for name, wants in USES.items():
    lost = [w for w in wants if not re.search(w, code_of[name], re.S)]
    ok(not lost, name + ": the things it shows carry their own colour", lost)
for name in PAGES:
    code = code_of[name]
    a = code.find("sourceComponent: SetHero.Stage")
    mine = stage_of[name] + "".join(block(code, scrub(code), m.start()) for m in re.finditer(r"\bcomponent\s+\w+\s*:", scrub(code)))
    picked = re.findall(r"Qt\.hsva\(|Qt\.hsla\(|Qt\.rgba\(|#[0-9a-fA-F]{6}\b|\"(?:white|black|yellow|grey|gray)\"", mine)
    ok(a > 0 and not picked, name + ": its stage picks no colour of its own", picked)
term = code_of["SetPageTerminal.qml"]
tb = scrub(term)
helper = os.path.join(ROOT, "terminal-io.py")
m = re.search(r"function accentsIn\(text\)", tb)
fn = block(term, tb, m.start()) if m else ""
ok(fn and re.search(r"id:\s*accentFile\b[^}]*path:\s*page\.io\b[^}]*watchChanges:\s*false[^}]*page\.accentsIn\(accentFile\.text\(\)\)", term, re.S) and os.path.exists(helper),
   "Terminal: a profile's accent is read out of the terminal helper's own table, as a plain file read (no tool is started for it)")
table = re.search(r"^CURSOR_COLORS = \{(.*?)^\}", open(helper, encoding="utf-8").read(), re.S | re.M) if os.path.exists(helper) else None
want = dict(re.findall(r"\"(\w+)\":\s*\"(#[0-9a-fA-F]{6})\"", table.group(1))) if table else {}
if not node or not fn:
    print("skip  node is needed to run the page's own accent reader (node: %s)" % bool(node))
else:
    js = "const fs = require('fs');\n" + fn + "\nconsole.log(JSON.stringify([accentsIn(fs.readFileSync(process.argv[1], 'utf8')), accentsIn('nothing here'), accentsIn('X = {\\n \"a\": \"#123456\"\\n}\\n')]));"
    r = subprocess.run([node, "-e", js, helper], capture_output=True, text=True, timeout=30)
    try:
        import json
        got = json.loads(r.stdout)
    except ValueError:
        got = []
    ok(want and len(got) == 3 and got[0] == want, "Terminal: the page's own reader returns every accent the helper writes, and nothing else", (r.stdout[:300], r.stderr[-300:], want))
    ok(len(got) == 3 and got[1] == {} and got[2] == {}, "Terminal: a helper without that table, or a colour in another table, gives no colour at all", got[1:])
ok(re.search(r"given:\s*[^\n]*page\.accentHex\[", code_of["SetPageTerminal.qml"]), "Terminal: a tab's point takes the colour that was read, not one the page chose")

# ── 8. the linter ────────────────────────────────────────────────────────────────────────────────
print("== 8. Qt 6 qmllint")
LINT = "/usr/lib/qt6/bin/qmllint"
if not os.path.exists(LINT):
    LINT = shutil.which("qmllint6") or ""
if not LINT:
    print("skip  no Qt 6 qmllint on this machine")
else:
    def errors(path):
        r = subprocess.run([LINT, path], capture_output=True, text=True, cwd=ROOT)
        found = [l for l in (r.stdout + r.stderr).splitlines() if re.match(r"\s*Error\b", l) or "error:" in l.lower()[:40]]
        return found or (["exit %d" % r.returncode] if r.returncode != 0 else [])

    scratch = tempfile.mkdtemp(prefix="t0146-lint-")          # never inside the tree under test
    try:
        bad = os.path.join(scratch, "Planted.qml")
        with open(bad, "w", encoding="utf-8") as fh:
            fh.write("import QtQuick\nItem { width: }\n")
        ok(errors(bad), "the linter reports a planted syntax fault")
    finally:
        shutil.rmtree(scratch)
    for name in PAGES:
        e = errors(os.path.join(ROOT, name))
        ok(not e, "qmllint: no error in " + name, e[:4])

# ── 9. live ──────────────────────────────────────────────────────────────────────────────────────
print("== 9. the pages load for real, in a sealed headless session")
PROBE = r"""
import Quickshell
import QtQuick
ShellRoot {
    FloatingWindow {
        id: w
        visible: true
        implicitWidth: 1000; implicitHeight: 700
        property var files: %s
        property int i: 0
        property int phase: 0
        Loader { id: ld; anchors.fill: parent }
        function count(it, depth, acc) {
            if (!it || depth > 40) return;
            if (it.isSetStage === true && it.visible) acc.stages++;
            if (it.isSetHero === true && it.visible) acc.heroes++;
            var k = it.children;
            for (var j = 0; k && j < k.length; j++) w.count(k[j], depth + 1, acc);
        }
        Timer {
            interval: 500; running: true; repeat: true
            onTriggered: {
                if (w.phase === 1) {
                    var acc = { stages: 0, heroes: 0 };
                    w.count(ld.item, 0, acc);
                    console.log("T0146 " + w.files[w.i] + " status=" + ld.status + " bleed=" + Theme.mxBleed + " own=" + (ld.item ? ld.item.ownStage : "-")
                                + " stages=" + acc.stages + " heroes=" + acc.heroes + " .");
                    w.i++; w.phase = 0;
                    return;
                }
                if (w.i >= w.files.length) { Qt.quit(); return; }
                ld.setSource(Qt.resolvedUrl(w.files[w.i]), {});
                w.phase = 1;
            }
        }
    }
}
"""
# scripts/run-tests.sh puts stand-ins first on PATH for system tools, qs among them (each prints TRIPWIRE, exits 97). This sealed run needs the
# REAL cage and qs, taken by full path past a stand-in: the rule of tests/test_p1t8_bar_live_stage.py and tests/test_p0_bar_visual_fix.py.
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


cage, qs = real("cage"), real("qs")
if not LIVE:
    print("skip  --no-live")
elif not cage or not qs:
    print("skip  cage and qs are needed for the live part (cage: %s, qs: %s)" % (bool(cage), bool(qs)))
else:
    base = os.environ.get("TMPDIR") or os.path.expanduser("~/.nyxus/agent-state/scratch")
    work = tempfile.mkdtemp(prefix="t0146-live-", dir=base if os.path.isdir(base) else None)
    run = None
    for d in ("/tmp", tempfile.gettempdir(), "/dev/shm"):          # the session socket needs a short path
        try:
            run = tempfile.mkdtemp(prefix="t0146x", dir=d)
            break
        except OSError:
            continue
    try:
        tree = os.path.join(work, "tree")
        shutil.copytree(ROOT, tree, ignore=shutil.ignore_patterns(".git", "__pycache__", "*.bak*", "t0146-*"))
        files = list(PAGES)
        with open(os.path.join(tree, "t0146-probe.qml"), "w", encoding="utf-8") as fh:
            fh.write(PROBE % repr(files).replace("'", '"'))
        home = os.path.join(work, "home")
        os.makedirs(os.path.join(home, ".config", "nyxus"))
        with open(os.path.join(home, ".config", "nyxus", "settings.json"), "w", encoding="utf-8") as fh:
            fh.write('{"schema_version":5,"look_set":"ice"}')
        os.chmod(run, 0o700)
        stand = os.path.join(work, "stand-ins")
        os.makedirs(stand)
        for tool, body in STAND_INS.items():
            with open(os.path.join(stand, tool), "w", encoding="utf-8") as fh:
                fh.write("#!/bin/sh\n# test stand-in (test_t0146_settings_stages.py): the real tool is never run from this test\n%s\n" % body)
            os.chmod(os.path.join(stand, tool), 0o755)
        # the stand-ins, then the system's own tools: nothing from a home folder, whoever runs the test
        path = os.pathsep.join([stand] + sorted({os.path.dirname(cage), os.path.dirname(qs)} - {"/usr/bin"}) + ["/usr/bin", "/bin"])
        ok(all(shutil.which(t, path=path) == os.path.join(stand, t) for t in STAND_INS),
           "the session finds this test's stand-ins first: no real root, service, terminal or backup tool is run")
        env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": path, "HOME": home, "XDG_RUNTIME_DIR": run,
               "PYTHONDONTWRITEBYTECODE": "1", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0146-system-bus", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland",
               "NYXUS_TERM_NO_RELOAD": "1", "NYXUS_FORECAST_NOFETCH": "1"}
        r = subprocess.run(["timeout", "-k", "5", "90", cage, "--", qs, "-p", os.path.join(tree, "t0146-probe.qml")],
                           env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        rows = dict(re.findall(r"T0146 (\S+) (status=.*)", log))
        ok(len(rows) == len(files), "all %d pages reported" % len(files), "got %d, rc %d\n%s" % (len(rows), r.returncode, log[-1500:]))
        ok(rows and all("bleed=true" in v for v in rows.values()), "the session wears the look the stages belong to")
        for name in PAGES:
            v = rows.get(name, "")
            ok("status=1 " in v and "own=true" in v and "stages=1 " in v and "heroes=0 " in v, name + " loads and shows one stage and no hero", v)
        mine = "|".join(re.escape(n) for n in PAGES)
        fatal = [l for l in log.splitlines() if re.search(mine, l)
                 and re.search(r"is not a type|neither a type|unavailable|ReferenceError|TypeError|is not defined|Cannot assign|Unable to assign|Binding loop|Cannot instantiate", l)]
        ok(not fatal, "none of the twelve files writes a type or script error while loading", sorted(set(fatal))[:6])
    finally:
        shutil.rmtree(work, ignore_errors=True)
        if run:
            shutil.rmtree(run, ignore_errors=True)

print("\n%s: %d failed" % ("PASS" if fails == 0 else "FAIL", fails))
sys.exit(1 if fails else 0)
