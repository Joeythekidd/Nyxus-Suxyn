#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""test_nyx_bar_eyes_t0352.py — Nyx's eyes in the bar's smoke (T-0352): off by default, and nothing of hers while quiet.

Run: python3 tests/test_nyx_bar_eyes_t0352.py     (exit 0 pass, 1 fail, 77 = checks 1 to 3 passed, 4 was skipped)

While Hey Nyxus speaks, her eyes are in the bottom bar's smoke (quickshell/NyxBarEyes.qml, hosted by BarSeam.qml through
the Swirl's guest places). The owner's hard rule for it: while she is quiet or off, the bar looks exactly as it does
without her and costs nothing more: no extra pass, no extra buffer, no uniform written.

1. WORDS. The setting is off by default and read-only in Prefs. BarSeam loads her file only while the setting is on
   AND she has been called, and is the only file that names it. The Swirl's guest places default to nothing, each of
   its three reads falls back to the buffer it always read, and the step sends its guest signal only to a guest.
   The Swirl itself loads no shader of hers.
2. THE CALLS. The `barseam` IPC target has her four calls, they are in docs/dev/IPC.md, and each says "off" before it
   does anything while the setting is off.
3. HER SHADERS are what their sources make (rebuilt with qsb and compared byte for byte; skipped without qsb).
4. THE REAL SWIRL AND THE REAL NyxBarEyes.qml, headless, hosted as BarSeam hosts them:
   · quiet: the solver steps, there is no guest, the guest signal is never sent, curl and vorticity read the velocity
     splat and the dye advection reads the dye splat, and no shader of hers is in the scene;
   · called: her file loads, takes both guest places, is stepped once per solver step, forms, opens her eyes and
     follows the loudness she is given;
   · stopped: she lets go, hands both places back in the step she says she has gone, and is unloaded;
   · after: the scene has the items, the shaders and the three reads it had before she came, and the guest signal
     has stopped. That is the quiet rule, measured: the same passes and buffers, and her step (the only thing that
     writes her uniforms) does not run.
   · called back while she is leaving: she takes her places again and forms again.

NOT checked here: what reaches the eye. This compositor draws without a GPU and she is made of fragment shaders. The
pictures and clips of her in the bar's real solver on the GPU were made for the ticket and are named in its submit.

The run is sealed: its own HOME and runtime folder, no session bus, no system bus. Without `qs` or `cage` check 4 is
SKIPPED (exit 77) after the others have given their verdict. To keep the log of a run: NYX_EYES_KEEP=<folder>.
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile

repo = pathlib.Path(__file__).resolve().parent.parent
QS = repo / "quickshell"
SH = QS / "shaders"
QSB = "/usr/lib/qt6/bin/qsb"
bad = 0
def ok(cond, msg):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg)
    if not cond: bad += 1

def code(text):
    """QML with its // comments taken off (a word in a comment must not satisfy a check)."""
    return "\n".join(re.sub(r"//.*$", "", l) for l in text.split("\n"))

def words():
    print("1. off by default, and nothing of hers unless she is called")
    prefs = code((QS / "Prefs.qml").read_text(encoding="utf-8"))
    for key, name in (("bar_nyx_eyes", "barNyxEyes"),):
        ok(re.search(r"^\s*property bool %s: false\s*$" % key, prefs, re.M) is not None, "the setting %s is declared, and is false" % key)
        ok(re.search(r"^\s*readonly property alias %s: adapter\.%s\s*$" % (name, key), prefs, re.M) is not None, "Prefs.%s reads it, read-only" % name)
    seam = code((QS / "BarSeam.qml").read_text(encoding="utf-8"))
    ok("readonly property bool nyxOn: Prefs.barNyxEyes" in seam, "BarSeam takes it from Prefs")
    bar = (QS / "Bar.qml").read_text(encoding="utf-8")
    geo = (QS / "BarGeo.qml").read_text(encoding="utf-8")
    ok("property bool nyxHere: false" in geo and "onNyxHereChanged: BarGeo.nyxHere = seam.nyxHere" in seam, "BarSeam tells the bar's other window when she is in the smoke")
    ok(re.search(r"&& Beat\.hot && Beat\.spectrum\.length > 0\s*\n\s*&& !BarGeo\.nyxHere\n", bar) is not None,
       "her own voice does not turn the bar over to its music view, and that is the LAST term (not read on a resting bar)")
    m = re.search(r"Loader \{\s*id: nyxEyes\b(.*?)\n    \}", seam, re.S)
    ok(m is not None, "BarSeam has her loader")
    body = m.group(1) if m else ""
    ok(re.search(r"active: seam\.nyxOn && seam\.nyxHere\b", body) is not None, "it is active only while the setting is on AND she has been called")
    ok('source: active ? Qt.resolvedUrl("NyxBarEyes.qml") : ""' in body, "and names her file only while it is active")
    ok(re.search(r"property bool nyxHere: false\b", seam) is not None, "she is not here until she is called")
    ok(re.search(r"onGuestGone: if \(!seam\.nyxSpeaking\) seam\.nyxHere = false", seam) is not None, "she is unloaded when she says she has gone")
    ok(re.search(r"onNyxOnChanged: if \(!seam\.nyxOn\) \{[^}]*seam\.nyxHere = false", seam) is not None, "and at once when the setting is turned off")
    binds = re.findall(r"Binding \{ target: nyxEyes\.item; when: nyxEyes\.item !== null; property: \"(\w+)\"", seam)
    ok(sorted(binds) == sorted(["cx", "cy", "size", "speaking", "level", "previewSecs", "previewN", "swirl"]),
       "what she is told is bound only while her file is loaded (%s)" % " ".join(binds))
    users = sorted(p.name for p in QS.rglob("*.qml") if p.name != "NyxBarEyes.qml" and "NyxBarEyes" in code(p.read_text(encoding="utf-8", errors="replace")))
    ok(users == ["BarSeam.qml"], "no other file names NyxBarEyes.qml (%s)" % ", ".join(users))
    setters = sorted(p.name for p in QS.rglob("*.qml") if re.search(r"\.guest(Vel|Dye)Out\s*=[^=]", code(p.read_text(encoding="utf-8", errors="replace"))))
    ok(setters == ["NyxBarEyes.qml"], "only she ever takes the Swirl's guest places (%s)" % ", ".join(setters))

    sw = code((QS / "Swirl.qml").read_text(encoding="utf-8"))
    ok("property ShaderEffectSource guestVelOut: null" in sw and "property ShaderEffectSource guestDyeOut: null" in sw, "the Swirl's two guest places are empty by default")
    ok(sw.count("property variant uVelocity: root.guestVelOut ? root.guestVelOut : velSplatBuf") == 2, "curl and vorticity read the velocity splat unless a guest stands there")
    ok(sw.count("property variant uSource: root.guestDyeOut ? root.guestDyeOut : dyeSplatBuf") == 1, "the dye advection reads the dye splat unless a guest stands there")
    ok(sw.count("root.guestStep(") == 1 and "if (root.guestDyeOut) root.guestStep(dt);" in sw, "the step signals a guest only when there is one")
    ok(sw.count("guestVelOut.scheduleUpdate()") == 1 and "if (guestVelOut) guestVelOut.scheduleUpdate();" in sw
       and sw.count("guestDyeOut.scheduleUpdate()") == 1 and "if (guestDyeOut) guestDyeOut.scheduleUpdate();" in sw, "and sends a guest's buffers only when there are any")
    ok("readonly property Item guestDyeShown: _primed ? dyeBuf : zeroBuf" in sw, "a guest reads the shown dye through the same guard as the solver's own feedback")
    ok("nyx_" not in sw and "NyxBarEyes" not in sw, "the Swirl itself loads no shader and no file of hers")
    eyes = code((QS / "NyxBarEyes.qml").read_text(encoding="utf-8"))
    ok(not re.search(r"\b(Timer|FrameAnimation|NumberAnimation|Behavior|SequentialAnimation)\s*\{", eyes), "her file has no timer and no animation: she moves only on the solver's step")
    ok(re.search(r"function onGuestStep\(dt\) \{ eyes\.step\(dt\); \}", eyes) is not None, "her step runs on the Swirl's guest signal")
    ok("Component.onDestruction: _handBack()" in eyes, "she hands her places back if she is unloaded first")
    shaders = sorted(set(re.findall(r'Qt\.resolvedUrl\("shaders/([\w.]+)"\)', eyes)))
    ok(shaders == ["nyx_eyes.frag.qsb", "nyx_eyes_map.frag.qsb", "nyx_eyes_vel.frag.qsb"], "she is three shaders of her own (%s)" % ", ".join(shaders))

    print("2. the calls Hey Nyxus drives her with")
    full = (QS / "BarSeam.qml").read_text(encoding="utf-8")
    h = re.search(r'IpcHandler \{\s*target: "barseam"(.*)', seam, re.S)
    hb = h.group(1) if h else ""
    for sig in ("function nyxSpeak(on: string): string", "function nyxVoice(level: string): string",
                "function nyxPreview(seconds: string): string", "function nyxState(): string"):
        ok(sig in hb, "barseam has `%s`" % sig)
    ok('return !seam.nyxOn ? "off"' in seam, "the reason a call does nothing starts with \"off\"")
    ok(re.search(r"function nyxSpeak\(on\) \{\s*const why = seam\.nyxWhyNot\(\);\s*if \(why === \"off\"\) return \"off\";", seam) is not None, "nyxSpeak answers \"off\" before anything else")
    ok(re.search(r"function nyxVoice\(level\) \{\s*if \(!seam\.nyxOn\) return \"off\";", seam) is not None, "nyxVoice answers \"off\" before anything else")
    ok(re.search(r"function nyxPreview\(secs\) \{\s*const why = seam\.nyxWhyNot\(\);\s*if \(why !== \"\"\) return why;", seam) is not None, "nyxPreview answers the reason before anything else")
    ok("§ NYX'S EYES" in full and "v2.2" in full, "BarSeam says what she is and that she is for v2.2")
    doc = (repo / "docs/dev/IPC.md").read_text(encoding="utf-8")
    row = next((l for l in doc.split("\n") if l.startswith("| `barseam` |")), "")
    ok(all(w in row for w in ("`nyxSpeak(on:string)`", "`nyxVoice(level:string)`", "`nyxPreview(seconds:string)`", "`nyxState()`", "`state()`", "`deep()`")),
       "docs/dev/IPC.md lists them with the two that were there")

    print("3. her shaders are what their sources make")
    for name in ("nyx_eyes", "nyx_eyes_map", "nyx_eyes_vel"):
        ok((SH / (name + ".frag")).is_file() and (SH / (name + ".frag.qsb")).is_file(), "shaders/%s.frag and its .qsb are there" % name)
    if not os.access(QSB, os.X_OK):
        print("     (no qsb here: the compiled files were not rebuilt)")
    else:
        with tempfile.TemporaryDirectory() as td:
            for name in ("nyx_eyes", "nyx_eyes_map", "nyx_eyes_vel"):
                out = os.path.join(td, name + ".qsb")
                r = subprocess.run([QSB, "--glsl", "300 es,330", "-o", out, str(SH / (name + ".frag"))], capture_output=True, text=True)
                ok(r.returncode == 0, "%s.frag compiles%s" % (name, "" if r.returncode == 0 else ": " + (r.stdout + r.stderr)[-300:]))
                if r.returncode == 0:
                    ok(open(out, "rb").read() == (SH / (name + ".frag.qsb")).read_bytes(), "%s.frag.qsb is what %s.frag makes" % (name, name))
    src = (SH / "nyx_eyes.frag").read_text(encoding="utf-8")
    ok(re.search(r"fragColor = vec4\(max\(lit, 0\.0\), 0\.0\);", src) is not None, "her light is a pure add (alpha 0): it never covers the bar's glass")
    ok("* smoke * v * qt_Opacity)" in src, "and is multiplied by the smoke that is really there")
    vel = (SH / "nyx_eyes_vel.frag").read_text(encoding="utf-8")
    mp = (SH / "nyx_eyes_map.frag").read_text(encoding="utf-8")
    def place(text):
        m = re.search(r"// ── HER PLACE.*?// ── end of her place ──", text, re.S)
        return m.group(0) if m else None
    ok(place(src) is not None and place(src) == place(vel) == place(mp), "her place is the same text in all three shaders")
    ok("mix(vel, vec2(tang.x * s, tang.y) * spin," in vel and "vel *= 1.0 -" in vel, "the air at her is eased toward rest, never set")
    ok("texture(uMap, uv - step).xy - step * geo.xy" in mp, "her picture is carried by the fluid's own velocity (the map)")
    ok("p += texture(uMap, uv).xy" in src, "and both her smoke and her light read her picture through that map")


ENTRY = """import Quickshell
import QtQuick
ShellRoot {
    id: t
    function say(step, o) { o.step = step; console.log("T352 " + JSON.stringify(o)); }
    // what BarSeam holds of her
    property bool here: false
    property bool speaking: false
    property real level: 0
    property int sig: 0          // guestStep signals seen
    property int gone: 0         // guestGone signals seen
    property bool handedBackAtGone: false
    property int sig0: 0
    property int steps0: 0
    function mark() { t.sig0 = t.sig; t.steps0 = paint._stepCount; }
    // every shader pass and texture source under the paint, and who reads what
    function scene() {
        var fx = 0, src = 0, shaders = {}, velIn = 0, velOut = 0, dyeIn = 0, dyeOut = 0, items = 0;
        function walk(it, depth) {
            if (!it || depth > 6) return;
            var kids = it.children || [];
            for (var i = 0; i < kids.length; i++) {
                var c = kids[i]; items++;
                if (c.fragmentShader !== undefined) {
                    fx++; shaders[String(c.fragmentShader).split("/").pop()] = true;
                    if (c.uVelocity !== undefined && c.uVelocity === paint.guestVelIn) velIn++;
                    if (c.uVelocity !== undefined && paint.guestVelOut && c.uVelocity === paint.guestVelOut) velOut++;
                    if (c.uSource !== undefined && c.uSource === paint.guestDyeIn) dyeIn++;
                    if (c.uSource !== undefined && paint.guestDyeOut && c.uSource === paint.guestDyeOut) dyeOut++;
                }
                if (c.sourceItem !== undefined && c.hideSource !== undefined) src++;
                walk(c, depth + 1);
            }
        }
        walk(paint, 0);
        var e = her.item;
        return { running: paint.running, open: paint._open, steps: paint._stepCount - t.steps0, sig: t.sig - t.sig0, gone: t.gone,
                 guestVel: paint.guestVelOut !== null, guestDye: paint.guestDyeOut !== null, loaded: e !== null,
                 items: items, fx: fx, src: src, shaders: Object.keys(shaders).sort(), velIn: velIn, velOut: velOut, dyeIn: dyeIn, dyeOut: dyeOut,
                 her: e ? { form: e.form, lids: e.lids, voice: e.voice, light: e.light, flow: e.flow, leaving: e.leaving, steps: e.steps } : null };
    }
    FloatingWindow {
        visible: true; implicitWidth: 960; implicitHeight: 294; color: "black"
        // as BarSeam hosts its paint by default: open top, the black shadow with the wine band, not interactive
        Swirl { id: paint; anchors.fill: parent; interactive: false; alwaysAlive: true; batterySaver: false; restOpacity: 1.0
                maxStepHz: 60; headroom: 126; openTop: 1; paintMode: "shadow"; shadowNorm: 1.55
                shadowFilament: 48; shadowFilamentT: 0.5; shadowFilamentW: 0.55
                onGuestGone: { t.gone++; t.handedBackAtGone = paint.guestVelOut === null && paint.guestDyeOut === null; if (!t.speaking) t.here = false; } }
        Connections { target: paint; function onGuestStep(dt) { t.sig++; } }
        Loader { id: her; parent: paint; anchors.fill: parent; active: t.here; source: active ? Qt.resolvedUrl("NyxBarEyes.qml") : "" }
        Binding { target: her.item; when: her.item !== null; property: "cx"; value: 600 }
        Binding { target: her.item; when: her.item !== null; property: "cy"; value: 173 }
        Binding { target: her.item; when: her.item !== null; property: "size"; value: 1.5 }
        Binding { target: her.item; when: her.item !== null; property: "speaking"; value: t.speaking }
        Binding { target: her.item; when: her.item !== null; property: "level"; value: t.level }
        Binding { target: her.item; when: her.item !== null; property: "swirl"; value: paint }
    }
    property var plan: [
        [1500, function () { t.mark(); }],
        [2500, function () { t.say("quiet", t.scene()); t.mark(); t.level = 0.6; t.speaking = true; t.here = true; }],
        [3200, function () { t.say("here", t.scene()); t.speaking = false; }],
        [300,  function () { t.say("leaving", t.scene()); }],
        [5000, function () { var s = t.scene(); s.handedBack = t.handedBackAtGone; t.say("gone", s); t.mark(); }],
        [2000, function () { t.say("after", t.scene()); t.mark(); t.speaking = true; t.here = true; }],
        [2600, function () { t.speaking = false; }],
        [1200, function () { t.say("going", t.scene()); t.speaking = true; }],
        [2600, function () { t.say("back", t.scene()); }],
        [100,  function () { Qt.quit(); }]
    ]
    property int at: 0
    Timer { id: step; interval: t.plan[0][0]; running: true
        onTriggered: { var p = t.plan[t.at]; p[1](); t.at++; if (t.at < t.plan.length) { step.interval = t.plan[t.at][0]; step.start(); } } }
}
"""

# Under scripts/run-tests.sh the first `qs` and `cage` on PATH are stand-ins that only print TRIPWIRE. This run is sealed,
# so it takes the real programs by full path; every other stand-in stays where the shell would reach it.
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
        except OSError: pass
    return None

def live():
    qs, cage = real("qs"), real("cage")
    if not (qs and cage):
        print("SKIP check 4: it needs qs and cage (found: qs %s, cage %s)" % (qs, cage))
        return False
    work = pathlib.Path(tempfile.mkdtemp(prefix="nyxe-"))
    run_dir = work / "r"
    try:
        if len(str(run_dir / "wayland-0")) > 100:       # a socket path over 107 bytes makes the compositor abort: use a short one
            run_dir = pathlib.Path(tempfile.mkdtemp(prefix="nyxe-", dir="/tmp"))
        run_dir.mkdir(mode=0o700, exist_ok=True)
        tree = work / "tree" / "quickshell"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        (tree / "zz_t0352.qml").write_text(ENTRY, encoding="utf-8")
        home, stub = work / "h", work / "bin"
        (home / ".config/nyxus").mkdir(parents=True); stub.mkdir()
        (home / ".config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5}))      # every setting at its default
        for tool in ("hyprctl", "loginctl", "systemctl", "udevadm", "nyxus-brightness", "nyxus-set-wallpaper"):
            (stub / tool).write_text("#!/bin/sh\nexit 0\n"); (stub / tool).chmod(0o755)
        (stub / "hyprctl").write_text("#!/bin/sh\necho '[]'\nexit 0\n")
        env = {"PATH": "%s%s%s" % (stub, os.pathsep, os.environ.get("PATH", "/usr/bin")), "LANG": "C.UTF-8", "HOME": str(home), "USER": "newuser",
               "TMPDIR": str(work), "XDG_RUNTIME_DIR": str(run_dir), "PYTHONDONTWRITEBYTECODE": "1",
               "NYXUS_LOOK_SOCK": str(work / "no-look.sock"), "NYXUS_LOOK_FILE": str(work / "no-look-state" / "look"),
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/nyx-eyes-bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/nyx-eyes-bus",
               "QT_QPA_PLATFORM": "wayland", "QT_WAYLAND_DISABLE_WINDOWDECORATION": "1", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_LOGGING_RULES": "qt.qpa.*=false"}
        r = subprocess.run(["timeout", "-k", "5", "60", cage, "--", qs, "-p", str(tree / "zz_t0352.qml")], env=env, cwd=str(work), capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        keep = os.environ.get("NYX_EYES_KEEP")
        if keep:
            pathlib.Path(keep).mkdir(parents=True, exist_ok=True); (pathlib.Path(keep) / "nyx-eyes.log").write_text(log, encoding="utf-8")
    finally:
        shutil.rmtree(work, ignore_errors=True)
        if run_dir.parent != work: shutil.rmtree(run_dir, ignore_errors=True)
    rows = {}
    for m in re.finditer(r"T352 (\{.*\})", log):
        d = json.loads(m.group(1)); rows[d["step"]] = d

    print("4. the real Swirl and the real NyxBarEyes.qml, headless")
    ok("TRIPWIRE" not in log, "the run reached no real system tool")
    faults = [l for l in log.split("\n") if "T352 {" not in l and re.search(r"NyxBarEyes\.qml|nyx_eyes|ShaderEffect: |is not a type|ReferenceError|TypeError", l)]
    ok(not faults, "no fault was logged about her file, her shaders or a type" + ("" if not faults else ":\n     " + "\n     ".join(faults[:6])))
    want = ("quiet", "here", "leaving", "gone", "after", "going", "back")
    miss = [s for s in want if s not in rows]
    ok(not miss, "every reading came back" + ("" if not miss else " (missing %s)\n%s" % (miss, log[-1500:])))
    if miss: return True
    q, h, lv, g, a, gg, b = (rows[s] for s in want)
    own = [s for s in q["shaders"] if s.startswith("nyx_")]
    ok(q["running"] and q["open"] and q["steps"] >= 30, "QUIET: the solver steps as the bar hosts it, open top (%d steps in 2.5 s)" % q["steps"])
    ok(not q["guestVel"] and not q["guestDye"] and not q["loaded"], "quiet: there is no guest and her file is not loaded")
    ok(q["sig"] == 0, "quiet: the guest signal was never sent (%d in %d steps)" % (q["sig"], q["steps"]))
    ok(q["velIn"] == 2 and q["dyeIn"] == 1, "quiet: curl and vorticity read the velocity splat, the dye advection reads the dye splat (%d, %d)" % (q["velIn"], q["dyeIn"]))
    ok(not own, "quiet: no shader of hers is in the scene (%d passes, %d texture sources)" % (q["fx"], q["src"]))

    ok(h["loaded"] and h["guestVel"] and h["guestDye"], "CALLED: her file is loaded and has both guest places")
    ok(h["fx"] == q["fx"] + 4 and h["src"] == q["src"] + 3, "called: four passes and three buffers more than quiet (%d and %d, from %d and %d)" % (h["fx"], h["src"], q["fx"], q["src"]))
    ok(sorted(set(h["shaders"]) - set(q["shaders"])) == ["nyx_eyes.frag.qsb", "nyx_eyes_map.frag.qsb", "nyx_eyes_vel.frag.qsb"], "called: the shaders that came are her three")
    ok(h["velOut"] == 3 and h["dyeOut"] == 1 and h["velIn"] == 1 and h["dyeIn"] == 1,
       "called: curl, vorticity, her own map and the dye advection read HER buffers, and she reads the splats (%d %d / %d %d)" % (h["velOut"], h["dyeOut"], h["velIn"], h["dyeIn"]))
    ok(h["steps"] >= 30 and abs(h["sig"] - h["steps"]) <= 2 and h["her"] and abs(h["her"]["steps"] - h["sig"]) <= 2,
       "called: she is stepped once per solver step (%d steps, %d signals, %s of hers)" % (h["steps"], h["sig"], h["her"] and h["her"]["steps"]))
    e = h["her"] or {}
    ok(e.get("form", 0) >= 0.999 and e.get("lids", 0) >= 0.05 and e.get("flow", 0) > 0.8, "called: she has formed and the air at her eyes is still (form %.2f, flow %.2f)" % (e.get("form", 0), e.get("flow", 0)))
    ok(abs(e.get("voice", 0) - 0.6) < 0.05, "called: her voice follows the loudness she was given (%.3f for 0.6)" % e.get("voice", 0))
    ok(0.3 < e.get("light", 0) <= 1.0, "called: and her light follows her voice (%.3f)" % e.get("light", 0))

    ok(lv["loaded"] and lv["her"] and lv["her"]["voice"] < 0.2 and lv["guestDye"], "STOPPED: 0.3 s on she is still there, her voice falling (%.3f)" % (lv["her"] or {}).get("voice", 9))
    ok(g["gone"] == 1 and g["handedBack"], "she said once that she had gone, and had handed both places back in that same step")
    ok(not g["loaded"] and not g["guestVel"] and not g["guestDye"], "GONE: her file is unloaded and the Swirl has no guest")

    ok(a["steps"] >= 30 and a["sig"] == 0, "AFTER: the solver steps on and the guest signal is silent (%d steps, %d signals)" % (a["steps"], a["sig"]))
    ok(a["fx"] == q["fx"] and a["src"] == q["src"] and a["items"] == q["items"],
       "after: the same passes, buffers and items as before she came (%d %d %d, before %d %d %d)" % (a["fx"], a["src"], a["items"], q["fx"], q["src"], q["items"]))
    ok(a["shaders"] == q["shaders"], "after: the same shaders as before she came")
    ok(a["velIn"] == 2 and a["dyeIn"] == 1 and a["velOut"] == 0 and a["dyeOut"] == 0, "after: the three reads are the splats again")

    ok(gg["loaded"] and gg["her"] and gg["her"]["leaving"] and gg["her"]["form"] < 1.0, "CALLED BACK: 1.2 s after she stopped she was leaving (form %.2f)" % (gg["her"] or {}).get("form", 9))
    ok(b["loaded"] and b["guestVel"] and b["guestDye"] and b["her"] and b["her"]["form"] >= 0.999 and not b["her"]["leaving"],
       "called back: she kept her places and formed again (form %.2f)" % (b["her"] or {}).get("form", 0))
    ok(b["gone"] == g["gone"], "called back: she did not say she had gone")
    return True

def main() -> int:
    words()
    ran = live()
    if bad:
        print("\ntest_nyx_bar_eyes_t0352: FAIL (%d)" % bad); return 1
    if not ran:
        print("\ntest_nyx_bar_eyes_t0352: SKIP (checks 1 to 3 passed; check 4 did not run)"); return 77
    print("\ntest_nyx_bar_eyes_t0352: PASS"); return 0

if __name__ == "__main__":
    sys.exit(main())
