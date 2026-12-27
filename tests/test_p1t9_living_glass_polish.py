#!/usr/bin/env python3
"""P1-T9 (T-0031): the live mark under a bare window title (and, 1b, the Appearance page's Reset).

A bare title strip (WinBars.qml) may carry a white hairline (this window's program is playing sound right now) and a
white dot (this window asked for attention). At rest the strip is as bare as the owner left it on 12-18.

  1. The source: who decides (WinBars), who draws (WinBarGlyph), white only, nothing that runs for ever.
  2. The mark itself, run for real in a mapped window (cage): nothing at rest, the hairline, the dot beside it, three
     breaths and then still, no breath under Reduce motion, and NO frame drawn while it just sits there.
  3. The real WinBars over a stand-in compositor (its two sockets, two bare windows): the compositor's "urgent" puts
     the dot on that window's strip; looking at the window or closing it takes it away; a focused window is not marked.
  4. Sound. A sealed run has no PipeWire, so there: nothing plays and no strip is marked. The matching itself is run on
     the real WinBars with the two kinds of stream measured on the owner's machine (through the Pulse door: has a
     process id; a native client like mpv: a name only). The whole path against the machine's own PipeWire (a silent
     mpv, playing then paused) is opt-in, because it needs that machine: P1T9_LIVE_SOUND=1.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_p1t9_living_glass_polish.py     (exit 0 = PASS)
 or: bash scripts/run-tests.sh -k test_p1t9
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile, threading, time

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def note(msg): print("NOTE " + msg)
def read(p): return (repo / p).read_text(encoding="utf-8")
def code(text): return re.sub(r"//[^\n]*", "", text)

bars, glyph, qmldir = code(read("quickshell/WinBars.qml")), code(read("quickshell/WinBarGlyph.qml")), read("quickshell/qmldir")

# ---------------------------------------------------------------- 1. the source
ok(re.search(r"^WinBarGlyph\s+1\.0\s+WinBarGlyph\.qml$", qmldir, re.M) is not None, "WinBarGlyph is a registered type (qmldir)")
ok("Number(all[i].type) === Number(PwNodeType.AudioOutStream)" in bars and "Number(g.state) !== Number(PwLinkState.Active)" in bars
   and bars.count("PwObjectTracker {") == 2,
   "sound = an app's playback stream whose link is Active right now (a paused player's is not); streams and links are bound so both can be read")
ok(re.search(r'if \(n !== "urgent" && n !== "activewindowv2" && n !== "closewindow"\)\s*return;', bars) is not None
   and re.search(r'if \(n === "urgent"\) \{ if \(a !== WinCtl\.activeAddr\) root\._ask\(a, true\); \}\s*else if \(root\.asking\[a\] === true\) root\._ask\(a, false\);', bars) is not None,
   "attention = the compositor's urgent event; focus or close ends it; the focused window is not marked")
_face = bars.index("id: face"); _mark = bars.index("WinBarGlyph {"); _cuts = bars.index("fragmentShader: Qt.resolvedUrl(\"shaders/winbar_cut.frag.qsb\")")
ok(_face < _mark < _cuts and bars.count("WinBarGlyph {") == 1
   and re.search(r"WinBarGlyph \{[^}]*sound: slot\.sounding\s*wants: slot\.asking\s*dim: !slot\.active\s*\}", bars) is not None,
   "each strip has one mark, on the plate after the title (so what covers the strip cuts it too), fed by that window's own two facts")
ok(re.search(r"readonly property bool sounding: slot\.live && root\.playing\.length > 0 && root\.soundOf\(slot\.b\)", bars) is not None,
   "no window is asked anything while nothing at all is playing")
ok("Timer" not in glyph and "Animation.Infinite" not in glyph and "running: true" not in glyph and "MouseArea" not in glyph and "HoverHandler" not in glyph
   and re.search(r"loops: g\.breaths", glyph) is not None and re.search(r"readonly property int breaths: 3\b", glyph) is not None,
   "the mark owns no timer, nothing in it loops for ever (three breaths, counted), and it takes no pointer")
_cols = set(c.strip() for c in re.findall(r"color: ([^\n;}]+)", glyph))
ok(_cols == {"Theme.keepVoid_", "FaceKit.text"} and not re.search(r'"#[0-9a-fA-F]{3,8}"', glyph) and "Qt.rgba" not in glyph,
   "white is the only light: the mark is the title's white on a one-pixel copy of itself in the void's ink (%s)" % sorted(_cols))
ok(re.search(r"visible: line\.opacity > 0 \|\| dot\.opacity > 0", glyph) is not None
   and re.search(r"if \(g\.wants && !g\.still\) breathe\.restart\(\);\s*else breathe\.stop\(\);", glyph) is not None
   and re.search(r"property bool still: Prefs\.reducedMotion", glyph) is not None,
   "at rest the mark is not in the scene at all; it breathes only when a window starts asking, and never under Reduce motion")
ok("progress" not in glyph.lower() and "busy" not in glyph.lower(), "there is no progress or busy line: a window cannot report background work, so none is drawn")

# ---------------------------------------------------------------- 1b. Reset Appearance resets the whole page (PRP-0052, folded in by Head #451)
# SetResetRow only appears when one of ITS keys is set and clears only those, so a key the page writes but the list lacks could never be reset.
page = code(read("quickshell/SetPageAppearance.qml"))
_m = re.search(r"SetResetRow \{\s*what: qsTr\(\"Appearance\"\)\s*keys: \[(.*?)\]", page, re.S)
reset = set(re.findall(r'"([a-z_]+)"', _m.group(1))) if _m else set()
written = set(re.findall(r'\bkey: "([a-z_]+)"', page)) | set(re.findall(r'SettingsStore\.setValue\("([a-z_]+)"', page))
for _blk in re.findall(r"SettingsStore\.setValues\(\{(.*?)\}\)", page, re.S): written |= set(re.findall(r"\b([a-z_]+):", _blk))
# written here, reset somewhere else or not offered under the one look: each with its reason
elsewhere = {"sky_mode": "the sky's own picker (Wallpaper)", "layered_wall_base": "the picture's own picker (Wallpaper)",
             "theme_master": "a row the one look hides", "light_tone": "a row the one look hides"}
ok(reset >= {"theme_black_glass", "theme_wear", "icons_white", "accent_tone", "light_meaning", "bar_fog_speed", "swirl_preview"},
   "Reset Appearance now covers the seven it missed: Black glass, Worn spots, White icons, Accent, Status colours, Swirl speed, Swirl colour")
ok("magma_planet" not in page and "lava planet" not in read("quickshell/SetPageAppearance.qml").lower(),
   "the retired planet's switch is gone from Appearance, and from its Reset (T-0125)")
ok(len(written) >= 26 and written - reset - set(elsewhere) == set() and reset - written == set(),
   "every setting the Appearance page writes can be reset from it, or is one of %d listed exceptions; and the list names nothing the page does not write (%d written, %d reset; stray: %s / %s)"
   % (len(elsewhere), len(written), len(reset), sorted(written - reset - set(elsewhere)), sorted(reset - written)))

# ---------------------------------------------------------------- the sealed runs
# scripts/run-tests.sh puts stand-ins first on PATH for qs and friends (each prints TRIPWIRE and exits 97). A test that needs the real
# shell takes it by full path, past a stand-in, and only for its own sealed run (see tests/test_p1t8_bar_live_stage.py).
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
        except OSError: pass
    return None

PLAN_TAIL = r'''
    property int at: 0
    Timer {
        id: tick
        interval: root.plan[0][0]; running: true
        onTriggered: {
            var f = root.plan[root.at][1]; root.at++;
            f();
            if (root.at < root.plan.length) { tick.interval = root.plan[root.at][0]; tick.restart(); }
        }
    }
}
'''

# 2. the mark, alone, in a real mapped window
ENTRY_MARK = r'''
import Quickshell
import QtQuick
ShellRoot {
    id: root
    property int frames: 0
    FloatingWindow {
        id: win
        visible: true
        implicitWidth: 480; implicitHeight: 160
        color: "black"
        WinBarGlyph { id: g; x: 40; y: 40; span: 120; dpr: 1 }
        WinBarGlyph { id: gStill; x: 40; y: 70; span: 120; dpr: 1; still: true }
        WinBarGlyph { id: gDim; x: 40; y: 100; span: 120; dpr: 1; dim: true }
        WinBarGlyph { id: gWide; x: 40; y: 130; span: 900; dpr: 2 }
        WinBarGlyph { id: gTiny; x: 300; y: 40; span: 5; dpr: 1.25 }
        WinBarGlyph { id: gMid; x: 300; y: 70; span: 60; dpr: 1.5 }
    }
    Connections {
        target: g.Window.window
        ignoreUnknownSignals: true
        function onFrameSwapped() { root.frames++; }
    }
    function r2(v) { return Math.round(v * 1000) / 1000; }
    function say(step) {
        console.log("P1T9 " + JSON.stringify({ step: step, on: g.on, vis: g.visible, line: root.r2(g.lineShown), dot: root.r2(g.dotShown),
            breathing: g.breathing, frames: root.frames, dotX: g.dotX, lineX: g.lineX, w: g.width, lineW: g.lineW, lineH: root.r2(g.lineH),
            stillBreathing: gStill.breathing, stillDot: root.r2(gStill.dotShown), dimLine: root.r2(gDim.lineShown), aInactive: Theme.aInactive,
            wideW: gWide.lineW, wideH: root.r2(gWide.lineH), tinyW: gTiny.lineW, tinyH: root.r2(gTiny.lineH), midH: root.r2(gMid.lineH),
            lineMin: g.lineMin, lineMax: g.lineMax, dotD: g.dotD, mapped: win.backingWindowVisible === true }));
        root.frames = 0;
    }
    // [wait before it in ms, what to do]
    property var plan: [
        [1500, function () { root.say("rest"); g.sound = true; gDim.sound = true; }],
        [900,  function () { root.say("sound"); }],
        [1200, function () { root.say("sound-held"); g.wants = true; gStill.wants = true; }],
        [600,  function () { root.say("both"); }],
        [4300, function () { root.say("breathed"); }],
        [1200, function () { root.say("both-held"); g.sound = false; }],
        [900,  function () { root.say("wants-only"); g.wants = false; }],
        [900,  function () { root.say("rest-again"); }],
        [200,  function () { Qt.quit(); }]
    ]
''' + PLAN_TAIL

# 3 + 4. the real WinBars over a stand-in compositor
ENTRY_BARS = r'''
import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    WinBars { id: bars; screen: Quickshell.screens[0] }
    Process { id: cmd }
    function tell(what) { cmd.running = false; cmd.command = ["@TOUCH@", "@CTL@/" + what]; cmd.running = true; }
    // every live mark on the strips, by window
    function marks() {
        var out = {};
        function walk(it, depth) {
            if (!it || depth > 12) return;
            if (it.winBarGlyph === true) { out[it.addr] = { sound: it.sound, wants: it.wants, on: it.on, dim: it.dim }; return; }
            var k = it.children || [];
            for (var i = 0; i < k.length; i++) walk(k[i], depth + 1);
        }
        walk(bars.contentItem, 0);
        return out;
    }
    // the two kinds of playback stream measured on the owner's machine (2026-12-18), as PipeWire describes them
    readonly property var pulseDoor: bars.streamId("Chromium", { "application.name": "Chromium", "application.process.binary": "chromium (deleted)", "application.process.id": "1105186", "media.class": "Stream/Output/Audio" })
    readonly property var nativeMpv: bars.streamId("mpv", { "application.name": "mpv", "media.class": "Stream/Output/Audio", "media.name": "film.mkv - mpv" })
    function say(step) {
        var b = [];
        for (var i = 0; i < WinDeco.bars.length; i++) b.push(WinDeco.bars[i].address + ":" + WinDeco.bars[i].cls);
        console.log("P1T9 " + JSON.stringify({ step: step, screen: bars.monName, hypr: WinCtl.haveHypr, on: WinDeco.on, bars: b, active: WinCtl.activeAddr,
            marks: root.marks(), asking: Object.keys(bars.asking).sort(), playing: bars.playing.length, streams: bars.outStreams.length,
            pulseDoor: root.pulseDoor, nativeMpv: root.nativeMpv,
            m: [bars.sounds([root.nativeMpv], 4242, "mpv", "mpv"),                 // a native mpv stream, an mpv window: by name
                bars.sounds([root.nativeMpv], 777, "kitty", "kitty"),              // the same stream, a terminal: no
                bars.sounds([root.pulseDoor], 1105186, "some-other-class", ""),    // through the Pulse door: by process id
                bars.sounds([root.pulseDoor], 5, "Chromium", ""),                  // or by class, whatever its case
                bars.sounds([root.pulseDoor], 5, "", ""),                          // a window with no class and another pid: no
                bars.sounds([], 4242, "mpv", "mpv"),                               // nothing playing: no
                bars.sounds([root.nativeMpv], 0, "mp", "")] }));                   // part of a name is not the name
    }
    property var plan: [
        [3000, function () { root.say("start"); root.tell("urgent-bbb2"); }],
        [1000, function () { root.say("b-asks"); root.tell("urgent-aaa1"); }],
        [1000, function () { root.say("focused-one-asks"); root.tell("focus-bbb2"); }],
        [1000, function () { root.say("b-looked-at"); root.tell("urgent-aaa1"); }],
        [1000, function () { root.say("a-asks"); root.tell("close-aaa1"); }],
        [1200, function () { root.say("a-closed"); }],
        [200,  function () { Qt.quit(); }]
    ]
''' + PLAN_TAIL

# 4b (opt-in). The same root with another plan: two readings, one while a silent mpv plays and one after it is paused.
_i = ENTRY_BARS.index("    property var plan: [")
ENTRY_LIVE = ENTRY_BARS[:_i] + r'''    property var plan: [
        [3500, function () { root.say("playing"); }],
        [4500, function () { root.say("paused"); }],
        [200,  function () { Qt.quit(); }]
    ]
''' + PLAN_TAIL

# A stand-in for the compositor's two sockets: the window list and monitor it is told to have, and the events a test step asks for
# (a file appearing in its control folder). Nothing in it is the real compositor and nothing it is sent goes anywhere.
FAKEHYPR = r'''
import json, os, socket, sys, threading, time
rt, sig, ctl = sys.argv[1], sys.argv[2], sys.argv[3]
d = os.path.join(rt, "hypr", sig); os.makedirs(d, exist_ok=True)
def win(addr, cls, title, pid, x, y, focus):
    return {"address": addr, "mapped": True, "hidden": False, "at": [x, y], "size": [520, 300], "workspace": {"id": 1, "name": "1"}, "floating": True,
            "pseudo": False, "monitor": 0, "class": cls, "title": title, "initialClass": cls, "initialTitle": cls, "pid": pid, "xwayland": False,
            "pinned": False, "fullscreen": 0, "fullscreenClient": 0, "grouped": [], "tags": [], "swallowing": "0x0", "focusHistoryID": focus}
wins = [win("0xaaa1", "mpv", "film.mkv - mpv", 4242, 60, 120, 0), win("0xbbb2", "imv", "photo.png", 4343, 660, 120, 1)]
mons = [{"id": 0, "name": "HEADLESS-1", "description": "stand-in", "width": 1280, "height": 720, "x": 0, "y": 0, "scale": 1.0, "transform": 0,
         "focused": True, "disabled": False, "reserved": [0, 0, 0, 84], "activeWorkspace": {"id": 1, "name": "1"}, "specialWorkspace": {"id": 0, "name": ""}}]
lock = threading.Lock()
def serve_req():
    p = os.path.join(d, ".socket.sock"); s = socket.socket(socket.AF_UNIX); s.bind(p); s.listen(64)
    while True:
        c, _ = s.accept()
        try:
            req = c.recv(65536).decode(errors="replace").strip(); base = req.split("/")[-1] if "/" in req else req
            with lock:
                if base.startswith("monitors"): out = json.dumps(mons)
                elif base.startswith("clients"): out = json.dumps(wins)
                elif base.startswith(("workspaces", "layers", "devices", "binds")): out = "[]"
                elif base.startswith(("activewindow", "activeworkspace", "version")): out = "{}"
                else: out = "ok"
            c.sendall(out.encode())
        except Exception as e: sys.stderr.write("fakehypr req: %r\n" % e)
        finally: c.close()
ears = []
def serve_ev():
    p = os.path.join(d, ".socket2.sock"); s = socket.socket(socket.AF_UNIX); s.bind(p); s.listen(16)
    while True:
        c, _ = s.accept(); ears.append(c)
def send(line):
    for c in list(ears):
        try: c.sendall((line + "\n").encode())
        except OSError: ears.remove(c)
threading.Thread(target=serve_req, daemon=True).start(); threading.Thread(target=serve_ev, daemon=True).start()
open(os.path.join(ctl, "ready"), "w").close()
while True:
    time.sleep(0.03)
    for name in sorted(os.listdir(ctl)):
        if name == "ready": continue
        os.unlink(os.path.join(ctl, name)); what, _, a = name.partition("-")
        with lock:
            if what == "urgent": pass
            elif what == "focus":
                for w in wins: w["focusHistoryID"] = 0 if w["address"] == "0x" + a else 1
            elif what == "close": wins[:] = [w for w in wins if w["address"] != "0x" + a]
        send({"urgent": "urgent>>" + a, "focus": "activewindowv2>>" + a, "close": "closewindow>>" + a}[what])
'''

def run(entry, hypr=False, live_sound=False):
    at = {tool: real(tool) for tool in ("cage", "qs")}
    for tool in at:
        if not at[tool]: return None, "%s is not installed" % tool
    work = pathlib.Path(tempfile.mkdtemp(prefix="p1t9-"))
    fake = None
    try:
        tree = work / "tree"
        shutil.copytree(qs, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        home, rt, ctl = work / "h", work / "r", work / "ctl"
        (home / ".config/nyxus").mkdir(parents=True); rt.mkdir(mode=0o700); ctl.mkdir()
        (home / ".config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5}))
        (tree / "zz_p1t9.qml").write_text(entry.replace("@TOUCH@", shutil.which("touch") or "/usr/bin/touch").replace("@CTL@", str(ctl)), encoding="utf-8")
        # sealed: own HOME and runtime folder, no session or system bus, and (run 3) a compositor that is the stand-in above. The shell under
        # test can reach neither the real compositor nor, unless live_sound asks for exactly that, the machine's PipeWire.
        env = {"LANG": "C.UTF-8", "PATH": os.environ.get("PATH", "/usr/bin"), "HOME": str(home), "XDG_RUNTIME_DIR": str(rt),
               "PYTHONDONTWRITEBYTECODE": "1", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/p1t9-system-bus",
               "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/p1t9-bus", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland"}
        if hypr:
            (work / "fakehypr.py").write_text(FAKEHYPR)
            fake = subprocess.Popen([sys.executable, "-I", "-B", str(work / "fakehypr.py"), str(rt), "standin", str(ctl)], stderr=subprocess.PIPE, text=True)
            for _ in range(100):
                if (ctl / "ready").exists(): break
                time.sleep(0.05)
            env["HYPRLAND_INSTANCE_SIGNATURE"] = "standin"
        if live_sound: env["PIPEWIRE_RUNTIME_DIR"] = live_sound
        r = subprocess.run(["timeout", "-k", "5", "60", at["cage"], "--", at["qs"], "-p", str(tree / "zz_p1t9.qml")], env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        if os.environ.get("P1T9_LOG"):          # keep the run's full log for a reader: P1T9_LOG=/some/prefix
            open("%s-%s.log" % (os.environ["P1T9_LOG"], "live" if live_sound else "bars" if hypr else "mark"), "w").write(log)
        out = {}
        for m in re.finditer(r"P1T9 (\{.*\})", log):
            d = json.loads(m.group(1)); out[d["step"]] = d
        errs = [l for l in log.split("\n") if re.search(r"(ReferenceError|TypeError|is not a type|is not defined|Cannot assign|Failed to load configuration|Unable to assign)", l)
                and re.search(r"(WinBars|WinBarGlyph|zz_p1t9)\.qml", l)]
        return out, "\n".join(errs[:5])
    finally:
        if fake: fake.kill(); fake.wait()
        shutil.rmtree(work, ignore_errors=True)

res = {}
def go(name, *a, **k): res[name] = run(*a, **k)
th = [threading.Thread(target=go, args=("mark", ENTRY_MARK)), threading.Thread(target=go, args=("bars", ENTRY_BARS), kwargs={"hypr": True})]
for t in th: t.start()
for t in th: t.join()

# ---------------------------------------------------------------- 2. the mark itself
mk, err = res["mark"]
if mk is None:
    ok(False, "the mark's run could not start: %s" % err)
else:
    def g(step, key): return (mk.get(step) or {}).get(key)
    ok(err == "" and len(mk) == 8 and g("rest", "mapped") is True, "the mark loads clean in a real mapped window and all 8 readings came back (%d) %s" % (len(mk), err))
    ok(g("rest", "on") is False and g("rest", "vis") is False and g("rest", "line") == 0 and g("rest", "dot") == 0,
       "at rest: nothing. The mark is not in the scene (%s)" % {k: g("rest", k) for k in ("on", "vis", "line", "dot")})
    ok(g("sound", "vis") is True and g("sound", "line") == 1 and g("sound", "dot") == 0 and g("sound", "breathing") is False,
       "playing: the hairline is there, no dot, nothing breathing")
    ok(g("sound", "lineW") == 120 and g("sound", "lineH") == 1 and g("sound", "wideW") == g("sound", "lineMax") == 160 and g("sound", "tinyW") == g("sound", "lineMin") == 24,
       "the hairline is as wide as the title group, never under 24 or over 160 px (120 -> %s, 900 -> %s, 5 -> %s)" % (g("sound", "lineW"), g("sound", "wideW"), g("sound", "tinyW")))
    ok(g("sound", "lineH") == 1 and g("sound", "wideH") == 1.5 and g("sound", "tinyH") == 0.8 and g("sound", "midH") == 1.333,
       "it is 1.5 px where the screen's grid has it and a whole device pixel otherwise (scale 1: %s, 1.25: %s, 1.5: %s, 2: %s)"
       % (g("sound", "lineH"), g("sound", "tinyH"), g("sound", "midH"), g("sound", "wideH")))
    ok(g("sound-held", "frames") == 0, "a window that just keeps playing costs NO frame (%s drawn in 1.2 s of holding the hairline)" % g("sound-held", "frames"))
    ok(g("sound", "dimLine") == g("sound", "aInactive") == 0.62, "an unfocused window's hairline is as quiet as its title (%s)" % g("sound", "dimLine"))
    ok(g("both", "dot") == 1 and g("both", "line") == 1 and g("both", "breathing") is True and g("both", "dotX") == g("both", "lineX") - 4 - g("both", "dotD"),
       "asking as well: the dot arrives at the hairline's left end and breathes (%s)" % {k: g("both", k) for k in ("dot", "breathing", "dotX", "lineX")})
    ok(g("both", "stillBreathing") is False and g("both", "stillDot") == 1, "under Reduce motion the dot is simply there: it never breathes")
    ok(g("breathed", "breathing") is False and g("breathed", "dot") == 1 and g("both-held", "frames") == 0,
       "three breaths (3.84 s), then still: no frame is drawn after them (%s in the next 1.2 s)" % g("both-held", "frames"))
    ok(g("wants-only", "line") == 0 and g("wants-only", "dot") == 1 and g("wants-only", "dotX") == (g("wants-only", "w") - g("wants-only", "dotD")) / 2,
       "asking only: the dot alone, under the middle of the title")
    ok(g("rest-again", "vis") is False and g("rest-again", "line") == 0 and g("rest-again", "dot") == 0, "and back to nothing")

# ---------------------------------------------------------------- 3 + 4. the real WinBars
br, err = res["bars"]
if br is None:
    ok(False, "the WinBars run could not start: %s" % err)
else:
    def b(step, key): return (br.get(step) or {}).get(key)
    A, B = "0xaaa1", "0xbbb2"
    ok(err == "" and len(br) == 6, "the real WinBars loads clean over the stand-in compositor and all 6 readings came back (%d) %s" % (len(br), err))
    ok(b("start", "screen") == "HEADLESS-1" and b("start", "hypr") is True and b("start", "on") is True
       and sorted(b("start", "bars") or []) == [A + ":mpv", B + ":imv"] and b("start", "active") == A,
       "it sees the stand-in's two bare windows and gives each a strip; mpv is the focused one (%s)" % b("start", "bars"))
    ok(b("start", "marks") == {A: {"sound": False, "wants": False, "on": False, "dim": False}, B: {"sound": False, "wants": False, "on": False, "dim": True}}
       and b("start", "asking") == [], "at rest both strips are bare: no mark is on (%s)" % b("start", "marks"))
    ok((b("b-asks", "marks") or {}).get(B, {}).get("wants") is True and (b("b-asks", "marks") or {}).get(A, {}).get("on") is False and b("b-asks", "asking") == [B],
       "the compositor says the other window is urgent: its strip gets the dot, the focused window's strip stays bare (%s)" % b("b-asks", "marks"))
    ok(b("focused-one-asks", "asking") == [B] and (b("focused-one-asks", "marks") or {}).get(A, {}).get("on") is False,
       "urgent for the window that is already focused marks nothing: it is being looked at")
    ok(b("b-looked-at", "active") == B and b("b-looked-at", "asking") == [] and (b("b-looked-at", "marks") or {}).get(B, {}).get("on") is False,
       "looking at the asking window (focus) takes its dot away (%s)" % b("b-looked-at", "marks"))
    ok(b("a-asks", "asking") == [A] and (b("a-asks", "marks") or {}).get(A, {}).get("wants") is True,
       "now the first window, no longer focused, asks: its strip gets the dot")
    ok(b("a-closed", "asking") == [] and b("a-closed", "bars") == [B + ":imv"] and list((b("a-closed", "marks") or {}).keys()) == [B],
       "closing an asking window forgets it: one strip left, nothing asking (%s)" % b("a-closed", "bars"))
    ok(all(b(s, "playing") == 0 and b(s, "streams") == 0 for s in br) and all(not v["sound"] for s in br for v in (b(s, "marks") or {}).values()),
       "sealed, there is no PipeWire: nothing is playing and no strip ever carries the hairline")
    ok(b("start", "pulseDoor") == {"pid": 1105186, "names": ["chromium"]} and b("start", "nativeMpv") == {"pid": 0, "names": ["mpv"]},
       "how a stream names its program: by process id and name through the Pulse door ('chromium (deleted)' is still chromium), by name only for native mpv (%s, %s)"
       % (b("start", "pulseDoor"), b("start", "nativeMpv")))
    ok(b("start", "m") == [True, False, True, True, False, False, False],
       "the matching: mpv by name, a terminal not; by process id; by class in any case; no class no match; nothing playing no match; part of a name is not a name (%s)" % b("start", "m"))

# ---------------------------------------------------------------- 4b. the whole sound path, on this machine's own PipeWire (opt-in)
# The one thing a sealed run cannot show: a strip getting its hairline because its program really is playing. With P1T9_LIVE_SOUND=1 (never under
# scripts/run-tests.sh, which clears the environment) the same real WinBars, still over the stand-in compositor, is joined to THIS machine's
# PipeWire while a real mpv plays 14 s of silence at volume 0 and is paused 5 s in. Nothing can be heard and nothing else is touched.
if os.environ.get("P1T9_LIVE_SOUND") == "1":
    import socket, wave
    mpv, live_rt = real("mpv"), os.environ.get("XDG_RUNTIME_DIR", "")
    if not mpv or not os.path.exists(os.path.join(live_rt, "pipewire-0")):
        ok(False, "live sound was asked for but mpv or this session's PipeWire socket is missing")
    else:
        tmp = pathlib.Path(tempfile.mkdtemp(prefix="p1t9-live-"))
        try:
            with wave.open(str(tmp / "silence.wav"), "wb") as w:
                w.setnchannels(2); w.setsampwidth(2); w.setframerate(48000); w.writeframes(b"\0" * (4 * 48000 * 14))
            player = subprocess.Popen([mpv, "--no-config", "--no-video", "--no-terminal", "--ao=pipewire", "--volume=0",
                                       "--input-ipc-server=%s" % (tmp / "mpv.sock"), str(tmp / "silence.wav")])
            def pause():
                time.sleep(5.0)
                try:
                    c = socket.socket(socket.AF_UNIX); c.connect(str(tmp / "mpv.sock")); c.sendall(b'{"command":["set_property","pause",true]}\n'); c.recv(200); c.close()
                except OSError as e: print("NOTE could not pause mpv: %r" % e)
            threading.Thread(target=pause, daemon=True).start()
            lv, err = run(ENTRY_LIVE, hypr=True, live_sound=live_rt)
            player.kill(); player.wait()
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
        if lv is None:
            ok(False, "the live-sound run could not start: %s" % err)
        else:
            def l(step, key): return (lv.get(step) or {}).get(key)
            ok(err == "" and len(lv) == 2 and l("playing", "playing") >= 1, "live: the real WinBars sees this machine's playing streams (%s playing, %s playback streams)" % (l("playing", "playing"), l("playing", "streams")))
            ok((l("playing", "marks") or {}).get("0xaaa1", {}).get("sound") is True and (l("playing", "marks") or {}).get("0xbbb2", {}).get("sound") is False,
               "live: while mpv plays, the mpv window's strip carries the hairline and the picture viewer's does not (%s)" % l("playing", "marks"))
            ok((l("paused", "marks") or {}).get("0xaaa1", {}).get("sound") is False and l("paused", "streams") >= 1,
               "live: 3 s after mpv is paused its stream is still there but the hairline is gone (%s; %s playback streams, %s playing)" % (l("paused", "marks"), l("paused", "streams"), l("paused", "playing")))
else:
    note("not run here: the hairline on a window whose program really is playing. It needs this machine's own PipeWire: P1T9_LIVE_SOUND=1 (a silent mpv, played then paused)")

print("\ntest_p1t9_living_glass_polish: %s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
