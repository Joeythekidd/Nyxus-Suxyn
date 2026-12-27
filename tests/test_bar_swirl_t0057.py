#!/usr/bin/env python3
"""T-0057 (PRP-0096): the bar's living paint can be seen, and it moves.

What was wrong, measured in a sealed session on ship a17b2cb8 (frames of the bar, no icon or clock in the measured part):
nothing in the bar's body changed between frames, at rest or with a pointer gliding along it. Two separate faults.

  A. THE FIELD NEVER MOVED on a default install of that time. The bar steps its solver on its window's presented frames (the
     "vsync cadence", Swirl.qml). Every buffer of the solver had `live: frames.running && root._stepNow`, and under
     that cadence the FrameAnimation `frames` never runs. With `bar_swirl_air` off (the default until T-0211) the solver counted
     its steps and no buffer was ever refreshed. (With `bar_swirl_air` open the buffers are refreshed another way,
     which is why a machine set to "open" did step.)
  B. THE DYE COULD NOT BE SEEN under theme_bleed (the one look). Five of the ramp's seven stops were sent to Onyx,
     the two white ones were shown at 0.22 gain, and the paint is drawn at 0.45 opacity.

Three checks. The first needs no display.

  1. words   Swirl.qml: all ten buffers follow whichever clock is stepping the solver. BarSeam.qml: under
             theme_bleed the paint takes its ramp from Theme.sbMonoPlum and its gain from Theme.sbPaintGain, and
             the bar's pointer still reaches it (Bus.paint -> feedAt). Theme.qml: the tokens are there and modest.
  2. clock   the real Swirl.qml in the real Quickshell, in a headless compositor, as the bar hosts it with
             `bar_swirl_air` off (plain, vsync cadence): while the step counter climbs, EVERY solver buffer goes live. Then the same
             Swirl is put on the other clock (the FrameAnimation every other surface uses) and must do the same.
  3. ramp    in that same run, the ramp the bar hands its paint: the white threads are sbMono's, untouched; one or
             two threads carry plum (red and blue over green) and stay dark; every other stop is still Onyx.

On ship a17b2cb8 check 1 fails on every new word, check 2 fails with "0 of 15 buffers went live" on the vsync clock
and passes on the timer clock, and check 3 fails (Theme has no sbMonoPlum).

NOT checked here: what reaches the eye. The headless compositor of this test draws without a GPU, and the paint is
a chain of fragment shaders. The pixel proof (frames of the bar at rest and under a real virtual pointer, on the
GPU, in the sealed demo session) was made for the ticket and is quoted in its submit.

The run is sealed: its own HOME and runtime folder, no session bus, no system bus. Without `qs` or `cage` checks 2
and 3 are SKIPPED (exit 77) after check 1 has given its verdict.
To keep the log of a run: BAR_SWIRL_KEEP=<folder>.
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile

repo = pathlib.Path(__file__).resolve().parent.parent
QS = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg)
    if not cond: bad += 1

def code(text):
    """QML with its // comments taken off (a word in a comment must not satisfy a check)."""
    return "\n".join(re.sub(r"//.*$", "", l) for l in text.split("\n"))

# ── 1. words ─────────────────────────────────────────────────────────────────────────────────────────────────────────
def words():
    print("1. the words in Swirl.qml, BarSeam.qml and Theme.qml")
    swirl = code((QS / "Swirl.qml").read_text(encoding="utf-8"))
    lives = re.findall(r"\blive:\s*([^\n;}]+)", swirl)
    solver = [l.strip() for l in lives if "_stepNow" in l]
    ok(len(solver) == 10, "Swirl.qml has the ten solver buffers (found %d `live:` lines that read _stepNow)" % len(solver))
    ok(bool(solver) and all(l == "root._clockOn && root._stepNow" for l in solver),
       "each goes live on a step of EITHER clock (`root._clockOn && root._stepNow`)"
       + ("" if all(l == "root._clockOn && root._stepNow" for l in solver) else " (found: %s)" % sorted(set(solver))))
    ok(not any(re.search(r"\bframes\.running\b", l) for l in lives), "none reads the FrameAnimation alone (`frames.running`), which never runs under the vsync cadence")
    ok(re.search(r"readonly property bool _clockOn:\s*frames\.running \|\| _vsRun\s*$", swirl, re.M) is not None,
       "_clockOn is: the FrameAnimation is running, or the window's frames are stepping it (frames.running || _vsRun)")

    seam = code((QS / "BarSeam.qml").read_text(encoding="utf-8"))
    ok(re.search(r"\bramp:\s*Theme\.mxBleed \? Theme\.sbMonoPlum\(PaintMood\.ramp\) :", seam) is not None,
       "BarSeam.qml: under theme_bleed the paint's ramp is Theme.sbMonoPlum(PaintMood.ramp)")
    ok(re.search(r"\bexposure:\s*\(Theme\.mxBleed \? Theme\.sbPaintGain : 1\.0\) \*", seam) is not None,
       "BarSeam.qml: under theme_bleed the paint's gain is Theme.sbPaintGain (it was the number 0.22)")
    ok(re.search(r"function onPaint\(nx\)\s*\{[^}]*paint\.feedAt\(nx,", seam, re.S) is not None,
       "BarSeam.qml: the bar's pointer still reaches the paint (Bus.paint -> paint.feedAt)")
    ok(re.search(r"vsyncCadence:\s*SettingsStore\.stringValue\(\"bar_fog_cadence\", \"vsync\"\) !== \"timer\"", seam) is not None,
       "BarSeam.qml: the bar's paint is on the vsync cadence unless `bar_fog_cadence` says timer (the case check 2 runs)")

    theme = code((QS / "Theme.qml").read_text(encoding="utf-8"))
    def num(name):
        m = re.search(r"readonly property real\s+%s:\s*([0-9.]+)\s*$" % name, theme, re.M)
        return float(m.group(1)) if m else None
    gain, amt = num("sbPaintGain"), num("sbPlumAmt")
    ok(gain is not None and 2.0 <= gain <= 8.0, "Theme.sbPaintGain is a number the paint can be seen at and is not loud at (2 .. 8; it is %s; it was 0.22)" % gain)
    ok(amt is not None and 0.0 < amt <= 1.0, "Theme.sbPlumAmt is more than none and no more than the plum itself (0 .. 1; it is %s)" % amt)
    # T-0185, changed: the plum was read from calTodayPool. The apps' pools are the glass's own tone now (the owner,
    # 2026-12-24: no purple anywhere); the bar keeps the same plum under its own name, so the bar does not change.
    ok(re.search(r"readonly property color\s+sbPlum:\s*velvetPlum\s*$", theme, re.M) is not None
       and re.search(r"readonly property color\s+velvetPlum:\s*Qt\.rgba\(76/255, 12/255, 92/255, 1\)\s*$", theme, re.M) is not None,
       "Theme.sbPlum is the plum the look already has (velvetPlum #4C0C5C), not a new colour")
    ok(re.search(r"function sbMonoPlum\(r\)\s*\{\s*var o = sbMono\(r\);", theme) is not None,
       "Theme.sbMonoPlum starts from sbMono's ladder (the white threads are the ones that were there)")

    # T-0185 (the owner, 2026-12-24: "take the purple out the swirls in the bar and add a little of the layered glass color
    # and controll hub color", "mostly black then with the other two colors added", "more black with little of ther other
    # two colors"). The dye and its ramp are what they were (the checks above). What changed is how the bar SHOWS it under
    # theme_bleed: thick smoke is black, and two thin contours of the smoke's thickness are lit, one in the Control
    # Board's wine and one in the glass's plum. Dye shown through the tone curve cannot do that: the more dye, the paler.
    print("1b. the bar shows its smoke as black, with a wine thread and a plum thread (T-0185)")
    ok(re.search(r"readonly property bool threads:\s*Theme\.mxBleed && !Theme\.lookMagma\s*$", seam, re.M) is not None,
       "BarSeam.qml: `threads` is on under theme_bleed (and never on Magma)")
    arms = {}
    for key in ("shadowGlow", "shadowFlowLine", "shadowFilament", "shadowFilamentT", "shadowFilamentW", "contourColor", "contourTintAmount"):
        m = re.search(r"^\s*%s:\s*seam\.threads \? ([^:\n]+?) :" % key, seam, re.M)
        arms[key] = m.group(1).strip() if m else None
    ok(arms["shadowGlow"] == "Theme.sbThreadGlow", "the even glow under the smoke is Theme.sbThreadGlow then (%s)" % arms["shadowGlow"])
    ok(arms["shadowFlowLine"] == "Theme.sbThreadPlumLv / (1.35 * seam.paintRest)" and arms["contourColor"] == "Theme.sbThreadPlum",
       "the first contour is the plum, at Theme.sbThreadPlumLv levels on the screen (%s, %s)" % (arms["shadowFlowLine"], arms["contourColor"]))
    ok(arms["shadowFilament"] == "Theme.sbThreadWineLv / (1.35 * seam.paintRest)" and arms["shadowFilamentT"] == "Theme.sbThreadWineT"
       and arms["shadowFilamentW"] == "Theme.sbThreadWineW" and re.search(r"^\s*contourColor2:\s*Theme\.sbThreadWine\s*$", seam, re.M) is not None
       and re.search(r"^\s*contourTint2Amount:\s*seam\.threads \? 1\.0 : 0\s*$", seam, re.M) is not None,
       "the second contour is the wine, in a colour of its own, at Theme.sbThreadWineLv levels on the screen")
    ok(all(v is not None and "Beat" not in v for v in arms.values()),
       "none of them rides the beat: a struck beat cannot push the wine past its level into pink")
    glow, wlv, plv, wt, ww = num("sbThreadGlow"), num("sbThreadWineLv"), num("sbThreadPlumLv"), num("sbThreadWineT"), num("sbThreadWineW")
    ok(glow is not None and 0 < glow <= 1, "Theme.sbThreadGlow is under one level: bare bar and thick smoke stay black (it is %s; 0 would switch the branch off)" % glow)
    # T-0215 (the owner, 2026-12-24: "the bar swirls they look shinny or like silk almost i dont really care for that
    # look"): the wine is no longer a thin bright line at the smoke's edge (96 levels, 0.07 wide: a lit thread, which
    # is what made it silk). It is the smoke's own body: wide, soft, dark.
    ok(wlv is not None and 16 <= wlv <= 48, "the wine is dark and matte: bright enough to be seen, never a lit thread (it is %s; the thread was 96)" % wlv)
    ok(plv is not None and wlv is not None and 6 <= plv <= 20 and plv <= wlv / 2, "the plum round it is dim, under half the wine (it is %s)" % plv)
    ok(wt is not None and ww is not None and ww >= 0.40 and 0.35 <= wt <= 0.65,
       "the wine is a wide soft band over the middle of the smoke's body, not a line at its edge (at %s, width %s)" % (wt, ww))
    ok(wlv is not None and plv is not None and (wlv + plv) * 1.35 <= 60,
       "where the two lie on each other they stay under 60 levels on the screen: no edge of the smoke is a light of its own (%s)"
       % (round((wlv + plv) * 1.35, 1) if wlv is not None and plv is not None else None))
    ok(re.search(r"readonly property color\s+sbThreadWine:\s*Qt\.rgba\(1, wineLine\.g / wineLine\.r, wineLine\.b / wineLine\.r, 1\)\s*$", theme, re.M) is not None
       and re.search(r"readonly property color\s+wineLine:\s*(?:highContrast \? .#C8C8C8. : )?Qt\.rgba\(112/255, 24/255, 72/255, 1\)\s*$", theme, re.M) is not None,
       "the wine thread's colour is the Control Board's line (wineLine 112,24,72), at full strength for the contour to scale")
    m = re.search(r"readonly property color\s+sbThreadPlum:\s*Qt\.rgba\(1, ([0-9.]+), ([0-9.]+), 1\)\s*$", theme, re.M)
    ok(m is not None and float(m.group(1)) + 0.2 <= float(m.group(2)) <= 0.85,
       "the plum thread's colour is the glass's plum: red ahead of blue, both over green, never a violet (%s)" % (" ".join(m.groups()) if m else None))
    frag = (QS / "shaders" / "swirl_view.frag").read_text(encoding="utf-8")
    ok(re.search(r"vec4 contourTint2;\n\};", frag) is not None and frag.count("contourTint2.w > 0.0") == 2,
       "swirl_view.frag: the second contour's colour is the LAST uniform of the block (no other moves) and is read only when it is set")
    ok(re.search(r"property color contourColor2:", swirl) is not None and re.search(r"property real contourTint2Amount: 0\s*$", swirl, re.M) is not None
       and re.search(r"property vector4d contourTint2: Qt\.vector4d\(root\.contourColor2\.r,", swirl) is not None,
       "Swirl.qml hands it over, and it is off (0) for every host that does not ask")
    import zlib
    for name in ("swirl_view.frag.qsb", "swirl_view.open.frag.qsb"):
        raw = (QS / "shaders" / name).read_bytes()
        try: body = zlib.decompress(raw[4:])
        except zlib.error: body = b""
        ok(b"contourTint2" in body, "shaders/%s was built from that source (it carries the uniform)" % name)

# ── 2 and 3: the real Swirl and the real Theme, headless ─────────────────────────────────────────────────────────────
ENTRY = """import Quickshell
import QtQuick
ShellRoot {
    id: root
    function say(step, o) { o.step = step; console.log("T57 " + JSON.stringify(o)); }
    function hex(a) { var o = []; for (var i = 0; i < a.length; i++) o.push(String(Qt.color(a[i]))); return o; }
    property bool vs: true
    property var seen: ({})
    property int steps0: 0
    // the solver's buffers: every texture source under the paint that hides its source item (the ten `live:` lines;
    // the pressure pass is a Repeater, so there are more items than lines)
    function bufs() {
        var out = [];
        function walk(it, depth, path) {
            if (!it || depth > 3) return;
            var kids = it.children || [];
            for (var i = 0; i < kids.length; i++) {
                var c = kids[i], p = path + "/" + i;
                if (c.live !== undefined && c.hideSource === true && c.sourceItem && c.sourceItem.fragmentShader !== undefined) out.push({ p: p, item: c });
                walk(c, depth + 1, p);
            }
        }
        walk(paint, 0, "");
        return out;
    }
    function reading() {
        var b = root.bufs(), n = 0;
        for (var i = 0; i < b.length; i++) if (root.seen[b[i].p]) n++;
        return { vs: paint._vs, vsRun: paint._vsRun, open: paint._open, running: paint.running, steps: paint._stepCount - root.steps0, bufs: b.length, went_live: n };
    }
    FloatingWindow {
        visible: true; implicitWidth: 640; implicitHeight: 120; color: "black"
        // as BarSeam hosts it with `bar_swirl_air` off: plain (no open top, no fog), not interactive, always alive
        Swirl { id: paint; anchors.fill: parent; interactive: false; alwaysAlive: true; batterySaver: false; restOpacity: 1.0
                maxStepHz: 60; vsyncCadence: root.vs }
    }
    Timer { interval: 5; repeat: true; running: true
        onTriggered: { var b = root.bufs(); for (var i = 0; i < b.length; i++) if (b[i].item.live) root.seen[b[i].p] = true; } }
    property var plan: [
        [1500, function () { root.seen = ({}); root.steps0 = paint._stepCount; }],
        [3000, function () { root.say("vsync", root.reading()); root.vs = false; }],
        [800,  function () { root.seen = ({}); root.steps0 = paint._stepCount; }],
        [3000, function () { root.say("timer", root.reading()); }],
        [100,  function () { root.say("ramp", { bleed: Theme.mxBleed, has: typeof Theme.sbMonoPlum === "function",
                                                 src: root.hex(PaintMood.ramp), mono: root.hex(Theme.sbMono(PaintMood.ramp)),
                                                 plum: typeof Theme.sbMonoPlum === "function" ? root.hex(Theme.sbMonoPlum(PaintMood.ramp)) : [],
                                                 onyx: String(Theme.sbOnyx) }); }],
        [200,  function () { Qt.quit(); }]
    ]
    property int at: 0
    Timer { id: step; interval: root.plan[0][0]; running: true
        onTriggered: { var p = root.plan[root.at]; p[1](); root.at++; if (root.at < root.plan.length) { step.interval = root.plan[root.at][0]; step.start(); } } }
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

def rgb(h): return [int(h[i:i + 2], 16) for i in (1, 3, 5)]
def luma(h):
    r, g, b = rgb(h); return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255

def live():
    qs, cage = real("qs"), real("cage")
    if not (qs and cage):
        print("SKIP checks 2 and 3: they need qs and cage (found: qs %s, cage %s)" % (qs, cage))
        return False
    work = pathlib.Path(tempfile.mkdtemp(prefix="bs57-"))
    run_dir = work / "r"
    try:
        if len(str(run_dir / "wayland-0")) > 100:       # a socket path over 107 bytes makes the compositor abort: use a short one
            run_dir = pathlib.Path(tempfile.mkdtemp(prefix="bs57-", dir="/tmp"))
        run_dir.mkdir(mode=0o700, exist_ok=True)
        tree = work / "tree" / "quickshell"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        (tree / "zz_t0057.qml").write_text(ENTRY, encoding="utf-8")
        home, stub = work / "h", work / "bin"
        (home / ".config/nyxus").mkdir(parents=True); stub.mkdir()
        (home / ".config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5}))      # every setting at its default
        for tool in ("hyprctl", "loginctl", "systemctl", "udevadm", "nyxus-brightness", "nyxus-set-wallpaper"):
            (stub / tool).write_text("#!/bin/sh\nexit 0\n"); (stub / tool).chmod(0o755)
        (stub / "hyprctl").write_text("#!/bin/sh\necho '[]'\nexit 0\n")
        env = {"PATH": "%s%s%s" % (stub, os.pathsep, os.environ.get("PATH", "/usr/bin")), "LANG": "C.UTF-8", "HOME": str(home), "USER": "newuser",
               "TMPDIR": str(work), "XDG_RUNTIME_DIR": str(run_dir), "PYTHONDONTWRITEBYTECODE": "1",
               "NYXUS_LOOK_SOCK": str(work / "no-look.sock"), "NYXUS_LOOK_FILE": str(work / "no-look-state" / "look"),   # PRP-0102
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bar-swirl-bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bar-swirl-bus",
               "QT_QPA_PLATFORM": "wayland", "QT_WAYLAND_DISABLE_WINDOWDECORATION": "1", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_LOGGING_RULES": "qt.qpa.*=false"}
        r = subprocess.run(["timeout", "-k", "5", "45", cage, "--", qs, "-p", str(tree / "zz_t0057.qml")], env=env, cwd=str(work), capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        keep = os.environ.get("BAR_SWIRL_KEEP")
        if keep:
            pathlib.Path(keep).mkdir(parents=True, exist_ok=True); (pathlib.Path(keep) / "bar-swirl.log").write_text(log, encoding="utf-8")
    finally:
        shutil.rmtree(work, ignore_errors=True)
        if run_dir.parent != work: shutil.rmtree(run_dir, ignore_errors=True)
    rows = {}
    for m in re.finditer(r"T57 (\{.*\})", log):
        d = json.loads(m.group(1)); rows[d["step"]] = d

    print("2. the solver's buffers follow its clock (the real Swirl.qml, headless)")
    ok("TRIPWIRE" not in log, "the run reached no real system tool")
    miss = [s for s in ("vsync", "timer", "ramp") if s not in rows]
    ok(not miss, "every reading came back" + ("" if not miss else " (missing %s)\n%s" % (miss, log[-1500:])))
    if miss: return True
    v, t = rows["vsync"], rows["timer"]
    ok(v["running"] and v["vs"] and v["vsRun"] and not v["open"], "first as the bar hosts it by default: running, on the vsync cadence, plain (not open-top)")
    ok(v["steps"] >= 30, "the solver stepped on the window's frames (%d steps in 3 s)" % v["steps"])
    ok(v["bufs"] >= 10, "its buffers were found (%d)" % v["bufs"])
    ok(v["bufs"] >= 10 and v["went_live"] == v["bufs"], "EVERY buffer went live while it stepped (%d of %d)" % (v["went_live"], v["bufs"]))
    ok(t["running"] and not t["vs"] and t["steps"] >= 30, "then on the other clock, the FrameAnimation (%d steps in 3 s)" % t["steps"])
    ok(t["bufs"] >= 10 and t["went_live"] == t["bufs"], "every buffer goes live there too, as before (%d of %d)" % (t["went_live"], t["bufs"]))

    print("3. the ramp the bar hands its paint under theme_bleed")
    q = rows["ramp"]
    ok(q["bleed"], "a home with every setting at its default is in the one look (Theme.mxBleed)")
    ok(q["has"] and len(q["plum"]) == len(q["mono"]) == len(q["src"]) == 7, "Theme.sbMonoPlum gives the seven stops (%s)" % " ".join(q["plum"]))
    if not (q["has"] and len(q["plum"]) == 7): return True
    onyx = q["onyx"].lower()
    white = [i for i in range(7) if q["mono"][i].lower() != onyx]
    ok(len(white) >= 2 and all(q["plum"][i] == q["mono"][i] for i in white),
       "the white threads are sbMono's, untouched (stops %s: %s)" % (white, " ".join(q["mono"][i] for i in white)))
    changed = [i for i in range(7) if q["plum"][i] != q["mono"][i]]
    ok(1 <= len(changed) <= 2, "one or two threads were given plum, no more (stops %s of 7)" % changed)
    for i in changed:
        r, g, b = rgb(q["plum"][i])
        ok(r >= g + 12 and b >= g + 12, "stop %d is plum: red and blue stand over green (%s, from %s)" % (i, q["plum"][i], q["src"][i]))
        ok(luma(q["plum"][i]) <= 0.15, "stop %d stays dark: lightness %.3f of 1, the limit is 0.15 (a small amount, not a neon)" % (i, luma(q["plum"][i])))
    rest = [i for i in range(7) if i not in white and i not in changed]
    ok(len(rest) >= 3 and all(q["plum"][i].lower() == onyx for i in rest), "every other stop is still Onyx (stops %s)" % rest)
    return True

def main() -> int:
    words()
    ran = live()
    if bad:
        print("\ntest_bar_swirl_t0057: FAIL (%d)" % bad); return 1
    if not ran:
        print("\ntest_bar_swirl_t0057: SKIP (check 1 passed; checks 2 and 3 did not run)"); return 77
    print("\ntest_bar_swirl_t0057: PASS"); return 0

if __name__ == "__main__":
    sys.exit(main())
