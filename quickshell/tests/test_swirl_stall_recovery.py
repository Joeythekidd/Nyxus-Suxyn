#!/usr/bin/env python3
"""T-0330 (PRP-0576): the bar's smoke can no longer stand still for good.

What was seen (the Alienware, 2026-12-28, the shell up for 11 hours): the smoke of both bars stood still, with the
outputs on and nothing holding it. The paint's stall gate (`_stalled`) was up, its step counter and the clock
window's frame counter did not move. Read in Swirl.qml, the gate had ONE way down: a frame of the bar's window. Its
probe asked for that frame with update() every 400 ms and nothing made sure the window could answer. Since T-0327
there are two new ways into that corner, both from the resting path (the window takes no update requests between
two steps, and the steps are counted in another window):

  - the gate goes up while the output is on. At rest the steps go on in the clock window while the bar's window
    shows nothing; 16 of them and the gate stopped the solver, although nothing was dark.
  - the window is left not taking updates. Then update() is ignored, the probe's frame cannot come, and the gate
    stays up for as long as the shell runs.

Two kinds of check.

  words   Swirl.qml and BarSeam.qml, comments taken off: the probe opens the window before it asks; at rest a
          window that shows nothing is taken off the resting path and the solver is NOT stopped; the watch runs by
          the wall clock and reads neither the gate nor a frame; nothing new can stop the solver (the owner's
          standing rule: the smoke and swirls never pause); the host builds its window anew when asked.
  live    the real Swirl.qml in the real Quickshell, in a headless compositor, hosted as the bar hosts it at rest
          (open top, stepped on presented frames, a clock window of one pixel, the stall gate on). Faults are put in
          from outside and the step counter is read:
            rest      it rests: the window draws the steps and not every panel frame (T-0327 is kept)
            dropped   the window is made deaf for 2.5 s at rest (every frame of it is dropped) and is LEFT deaf
            gate      the state seen live: the gate put up by hand, the window deaf, nothing holding the smoke
            dead      the window stays deaf for 9 s whatever opens it, while the clock window is drawn
            clock     the CLOCK window is up and never drawn for 15 s: the bar's window goes on with its own frames
                      and the steps do not stop at every new try of the clock (they did: a second, every 6 s)
            again     the watch is put where a long run of tries leaves it (the next one minutes away), frames
                      come, and the window goes deaf once more: the watch must be back at 3 s, not minutes (VER-0750)
          After each fault the solver must be stepping again by itself. In `dead` the watch must have made its
          fresh starts and asked for a new window ONCE (spaced, no loop), the new window must not break the shell,
          and the clock window that comes with it must be untrusted until it has answered (VER-0750).

On ship 15b12946 (before this ticket) the words fail and `dropped`, `gate` and `dead` end with 0 steps: the smoke
stands still for the rest of the run. To see that: SWIRL_STALL_TREE=<an older quickshell folder> (the entry file
loads there too).

NOT checked here: what the eye sees (the headless compositor draws without a GPU), a layer-shell window (the test
host is an ordinary window, and BarSeam's own `revive` and the line that opens its clock window are held to the
words; so the air off and the timer cadence are not run live), a real wait of 30 s and 5 minutes in `again` (the
watch's counters are set by hand to 3 s before its 30 s of good frames), and whatever stopped the frames on
2026-12-28. That was not reproduced: the faults here are put in by hand.

The run is sealed: its own HOME and runtime folder, no session bus, no system bus. Without `qs` or `cage` the live
checks are skipped. To keep the log of a run: SWIRL_STALL_KEEP=<folder>.
"""
import json, os, pathlib, re, shutil, subprocess, tempfile, unittest

HERE = pathlib.Path(__file__).resolve().parent
QS = pathlib.Path(os.environ.get("SWIRL_STALL_TREE") or HERE.parent).resolve()


def code(text):
    """QML with its // comments taken off (a word in a comment must not satisfy a check)."""
    return "\n".join(re.sub(r"//.*$", "", l) for l in text.split("\n"))


def body(src, head):
    """The text of one { } block that starts at `head`."""
    at = src.index(head)
    i = src.index("{", at)
    depth, j = 0, i
    while True:
        if src[j] == "{": depth += 1
        elif src[j] == "}":
            depth -= 1
            if depth == 0: return src[i:j + 1]
        j += 1


class Words(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.swirl = code((QS / "Swirl.qml").read_text(encoding="utf-8"))
        cls.seam = code((QS / "BarSeam.qml").read_text(encoding="utf-8"))

    def has(self, text, pattern, msg):
        self.assertTrue(re.search(pattern, text) is not None, "%s (not found: %s)" % (msg, pattern))

    def block(self, text, head):
        self.assertIn(head, text, "`%s` is there" % head)
        return body(text, head)

    def test_probe_opens_the_window_before_it_asks(self):
        s = self.swirl
        self.has(s, r"running: root\._stalled && !root\.hold\s+onTriggered: root\._askFrame\(\)",
                 "the 400 ms probe asks through _askFrame()")
        ask = self.block(s, "function _askFrame()")
        self.assertGreaterEqual(ask.find("_restOpen()"), 0, "_askFrame opens the window")
        self.assertLess(ask.find("_restOpen()"), ask.find("_win.update()"), "and then asks")
        opened = self.block(s, "function _restOpen()")
        self.assertIn("w.updatesEnabled === false", opened, "_restOpen goes by what the window says")
        self.assertIn("w.updatesEnabled = true", opened)
        self.assertNotIn("return", opened, "and has no early way out")
        self.has(s, r"running: root\._deaf && !root\._restOn\s+onTriggered: root\._askFrame\(\)",
                 "a window closed to updates outside the resting path is opened again")

    def test_at_rest_a_missing_frame_does_not_stop_the_solver(self):
        s = self.swirl
        check = self.block(s, "function _stallCheck()")
        self.has(check, r"if \(_restOn\) _seamMissed\(\);\s+else _stalled = true;",
                 "at rest the window leaves the resting path; the latch is for the other clock")
        missed = self.block(s, "function _seamMissed()")
        self.assertIn("_seamBad = true", missed)
        self.assertNotIn("_stalled", missed, "leaving the resting path does not put the gate up")
        self.has(s, r"readonly property bool _restWant: [^\n]*!_seamBad", "the resting path reads _seamBad")
        left = self.block(s, "on_RestOnChanged:")
        self.assertIn("_restOpen()", left, "leaving the resting path opens the window")
        self.assertIn("_win.update()", left, "and asks for the first frame of its own")

    def test_the_clock_window_answers_before_it_is_trusted(self):
        s = self.swirl
        self.has(s, r"readonly property bool _restOn: _restWant && !_clkBad\n", "the resting path needs a trusted clock window")
        self.has(s, r"property bool _clkBad: true\n", "which starts untrusted")
        self.has(s, r"if \(root\._clkBad\) \{\s+if \(root\._clkAns >= 3\) \{ root\._clkAsked = 0; root\._clkBad = false; return; \}",
                 "and is trusted only after three frames of it in a row have been seen")
        self.assertNotIn("if (root._clkBad) { root._clkBad = false; return; }", s, "never again on the strength of time passed")
        self.has(s, r"\n\s*on_ClkWinChanged: \{ _clkAns = 0; _clkAsked = 0; _clkBad = true; \}\n",
                 "a NEW clock window (after the host built its windows anew) starts untrusted too (VER-0750)")
        self.assertEqual(len(re.findall(r"_clkBad = false", s)), 1, "and there is one way to be trusted: the three frames")

    def test_the_watch_needs_no_frame_and_no_step(self):
        s = self.swirl
        self.has(s, r"interval: 1000; repeat: true\s+running: root\.stallGate && root\._wants\s",
                 "the watch runs while the smoke is meant to move, gate up or not")
        watch = self.block(s, "function _stallWatch()")
        self.assertIn("Date.now()", watch, "it goes by the wall clock")
        self.assertIn("if (shown >= 2) {", watch, "one frame of our window is not yet `showing frames`")
        self.assertIn("const outputOn = _wdClk >= 3;", watch, "and one frame of the clock window does not prove the output is on")
        self.has(watch, r"Math\.min\(300, 3 \* Math\.pow\(2, _wdTries\)\)", "the gaps double up to 5 minutes")
        self.has(watch, r"if \(_wdTries > 0 && \+\+_wdFlow >= 30\) \{ _wdTries = 0; _wdFlow = 0; _wdNextMs = 0; \}",
                 "30 s of frames start the gaps short again AND end the wait that is still running (VER-0750)")
        self.has(watch, r"if \(_wdQuiet < 3 \|\| now < _wdNextMs\) return;", "which is the one thing that puts a try off")
        self.has(watch, r"if \(_wdTries >= 2 && outputOn\) \{ stallRebuilds\+\+; stallRebuild\(\); \}",
                 "a new window is asked for from the second try, and only with the output proven on")
        retry = self.block(s, "function _stallRetry()")
        self.assertIn("if (_stalled) _stalled = false;", retry, "a fresh start lifts the gate")
        self.assertIn("_askFrame()", retry)
        self.assertIn("_seamBad = true", retry)

    def test_nothing_new_can_stop_the_solver(self):
        """The owner's standing rule: the smoke and swirls never pause."""
        s = self.swirl
        m = re.search(r"readonly property bool _wants: (.*?)\n\s*readonly property bool running: _wants && !_stalled\n", s, re.S)
        self.assertIsNotNone(m, "`running` is `_wants` and the gate")
        terms = re.sub(r"\s+", " ", m.group(1)).strip()
        self.assertEqual(terms, "visible && windowExposed && width > 8 && height > 8 && !hold && !(_frozen && _floorSpent) "
                                "&& ((alwaysAlive && !_saving) || _stimulus || linger.running)",
                         "`_wants` is the old `running` without the gate, term for term")
        self.assertEqual(len(re.findall(r"_stalled = true", s)), 1, "the gate goes up in one place only (the timer clock's check)")
        for name in ("_stallWatch", "_stallRetry", "_seamMissed", "_askFrame", "_restOpen"):
            b = self.block(s, "function %s()" % name)
            for word in ("hold = ", "_floorSpent = true", "visible = false", "timeScale", "linger.stop", "updatesEnabled = false"):
                self.assertNotIn(word, b, "%s() must not hold, hide, slow or close anything" % name)
        self.assertEqual(len(re.findall(r"updatesEnabled = false", s)), 1,
                         "the window is closed to updates in one place only (between two steps at rest)")

    def test_the_host_builds_its_window_anew(self):
        b = self.seam
        self.assertIn("onStallRebuild: seam.revive()", b)
        self.has(b, r"\n\s*visible: !seam\._reviving\n", "the window is down only while it is built anew")
        rev = self.block(b, "function revive()")
        self.has(rev, r"if \(seam\._reviving\) return;", "a call during a rebuild is dropped")
        self.has(b, r"id: reviveTimer; interval: \d+; repeat: false; onTriggered: seam\._reviving = false",
                 "the window always comes back")
        self.assertEqual(len(re.findall(r"_reviving = true", b)), 1, "and is taken down in one place only")
        self.has(b, r"\n\s*visible: seam\.visible && Prefs\.swirlEnabled\n\s*"
                    r"&& \(\(seam\.airOpen && paint\._vs && paint\._vsPeriod > 0 && paint\._vsN >= 2\) \|\| paint\.clockWanted\)\n",
                 "the clock window opens for the watch's question on any panel, with the air off and on the timer cadence "
                 "too: only the resting path asks for the open air and the vsync cadence (VER-0750)")
        self.assertNotIn("stalled", re.sub(r"stalled: p\._stalled", "", self.block(b, "function revive()")),
                         "the host reads no gate of its own")


# ── live: the real Swirl in the real Quickshell, headless ───────────────────────────────────────────────────────────
ENTRY = """import Quickshell
import QtQuick
ShellRoot {
    id: root
    function say(step, o) { o.step = step; console.log("T330 " + JSON.stringify(o)); }
    property int seamFrames: 0
    property int clockFrames: 0
    property bool deaf: false          // the fault: the window takes no update requests, whoever opens it
    property bool reviving: false
    property int rebuilt: 0
    property int clkNew: 0             // clock windows the paint was given
    property int clkTrusted: 0         // of those, trusted with the steps at once (VER-0750: must be none)
    property int closedSeen: 0         // looks that found the window closed to updates (the resting path at work)
    property int maxGapMs: 0           // the longest time without a step since the last mark
    property double lastStepMs: 0
    property int lastSteps: 0
    property var mark: ({})
    function gate() { return paint._stalled === true; }
    function note() {
        return { steps: paint._stepCount, seam: root.seamFrames, clock: root.clockFrames, running: paint.running,
                 stalled: root.gate(), rest: paint._restOn === true, updates: host.updatesEnabled, closed: root.closedSeen,
                 retries: paint.stallRetries === undefined ? -1 : paint.stallRetries,
                 rebuilds: paint.stallRebuilds === undefined ? -1 : paint.stallRebuilds, rebuilt: root.rebuilt,
                 vsN: paint._vsN, period: paint._vsPeriod, gap: root.maxGapMs, exposed: paint.windowExposed,
                 clkNew: root.clkNew, clkTrusted: root.clkTrusted, clkBad: paint._clkBad === true,
                 wdTries: paint._wdTries === undefined ? -1 : paint._wdTries,
                 wdNext: paint._wdNextMs === undefined ? -1 : paint._wdNextMs };
    }
    function start() { root.mark = root.note(); root.maxGapMs = 0; root.lastStepMs = Date.now(); root.lastSteps = paint._stepCount; }
    function tell(step) {
        var a = root.mark, b = root.note();
        b.d_steps = b.steps - a.steps; b.d_seam = b.seam - a.seam; b.d_clock = b.clock - a.clock; b.d_closed = b.closed - a.closed;
        root.say(step, b);
    }
    FloatingWindow {
        id: host
        visible: !root.reviving
        implicitWidth: 640; implicitHeight: 160; color: "black"
        // as BarSeam hosts it at rest: open top, not interactive, always alive, stepped on presented frames, the stall
        // gate on, the window handed over for the resting path. 10 steps a second, so that a slow software renderer
        // still has more than one panel frame per step.
        Swirl { id: paint; anchors.fill: parent; interactive: false; alwaysAlive: true; batterySaver: false; restOpacity: 1.0
                headroom: 60; openTop: 1; maxStepHz: 10; vsyncCadence: true; stallGate: true
                updatesWindow: host; clockItem: clockPixel; atRest: true }
    }
    PopupWindow {
        id: clockWin
        anchor.window: host; anchor.rect.x: 0; anchor.rect.y: 0
        visible: paint.windowExposed          // a popup needs its parent on the screen first
        implicitWidth: 1; implicitHeight: 1; color: "transparent"
        Item { id: clockPixel; anchors.fill: parent }
    }
    Connections { target: paint._win; function onFrameSwapped() { root.seamFrames++; } }
    Connections { target: clockPixel.Window.window; function onFrameSwapped() { root.clockFrames++; } }
    // the fault. Closed again in the same turn it is opened in, so no request gets through.
    Connections { target: host; function onUpdatesEnabledChanged() { if (root.deaf && host.updatesEnabled) host.updatesEnabled = false; } }
    onDeafChanged: if (root.deaf) host.updatesEnabled = false
    // the other fault: the CLOCK window is up and is never drawn
    property bool clockDead: false
    Connections { target: clockWin; function onUpdatesEnabledChanged() { if (root.clockDead && clockWin.updatesEnabled) clockWin.updatesEnabled = false; } }
    onClockDeadChanged: clockWin.updatesEnabled = !root.clockDead
    // what BarSeam does when it is asked for a new window (an older Swirl has no such signal)
    Connections {
        target: paint; ignoreUnknownSignals: true
        function onStallRebuild() { if (root.reviving) return; root.rebuilt++; root.reviving = true; back.restart(); }
        // read after the paint's own handler for the same change (that one is connected first)
        function on_ClkWinChanged() { if (!paint._clkWin) return; root.clkNew++; if (paint._clkBad !== true) root.clkTrusted++; }
    }
    // where a long run of tries leaves the watch: the gaps at their longest, the next try 5 minutes away. And 27 of
    // the 30 looks with frames that start it short again already counted, so the run need not wait half a minute.
    function longBackoff() {
        if (paint._wdTries === undefined) return;       // an older Swirl has no watch
        paint._wdTries = 7; paint._wdFlow = 27; paint._wdNextMs = Date.now() + 300000;
    }
    Timer { id: back; interval: 80; onTriggered: root.reviving = false }
    Timer { interval: 10; repeat: true; running: true
        onTriggered: {
            if (host.updatesEnabled === false) root.closedSeen++;
            var now = Date.now();
            if (paint._stepCount !== root.lastSteps) { root.lastSteps = paint._stepCount; root.lastStepMs = now; }
            else if (now - root.lastStepMs > root.maxGapMs) root.maxGapMs = now - root.lastStepMs;
        } }
    // wait for the resting path (the panel's rate has to be measured first), then the plan
    property int waited: 0
    Timer { id: wait; interval: 100; repeat: true; running: true
        onTriggered: {
            root.waited++;
            if (paint._restOn !== true && root.waited < 150) return;
            wait.stop(); root.start(); root.say("ready", root.note()); step.start();
        } }
    property var plan: [
        [4000, function () { root.tell("rest"); root.start(); root.deaf = true; }],
        [2500, function () { root.tell("dropped_during"); root.deaf = false; }],                 // left as it is: deaf
        [3000, function () { root.start(); }],
        [3000, function () { root.tell("dropped"); paint._stalled = true; host.updatesEnabled = false; }],
        [2500, function () { root.start(); }],
        [3000, function () { root.tell("gate"); root.clockDead = true; }],
        [2000, function () { root.start(); }],                                                  // the one stop of finding out is over
        [13000, function () { root.tell("clock_dead"); root.clockDead = false; }],
        [7000, function () { root.start(); }],
        [3000, function () { root.tell("clock_back"); root.start(); root.deaf = true; }],
        [9000, function () { root.tell("dead_during"); root.deaf = false; }],
        [2500, function () { root.start(); }],
        [3000, function () { root.tell("dead"); root.longBackoff(); root.start(); }],
        [5000, function () { root.tell("backoff_reset"); root.start(); root.deaf = true; }],
        [5500, function () { root.tell("again_during"); root.deaf = false; }],
        [2500, function () { root.start(); }],
        [3000, function () { root.tell("again"); }],
        [200,  function () { Qt.quit(); }]
    ]
    property int at: 0
    Timer { id: step; interval: root.plan[0][0]
        onTriggered: { var p = root.plan[root.at]; p[1](); root.at++; if (root.at < root.plan.length) { step.interval = root.plan[root.at][0]; step.start(); } } }
}
"""


# Under scripts/run-tests.sh the first `qs` and `cage` on PATH are stand-ins that only print TRIPWIRE. This run is sealed,
# so it takes the real programs by full path; every other stand-in stays where the shell would reach it.
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK):
                with open(p, "rb") as f:
                    if b"TRIPWIRE" not in f.read(256): return p
        except OSError: pass
    return None


def run_live():
    qs, cage = real("qs"), real("cage")
    if not (qs and cage):
        return None, "needs qs and cage (found: qs %s, cage %s)" % (qs, cage)
    work = pathlib.Path(tempfile.mkdtemp(prefix="ss330-"))
    run_dir = work / "r"
    try:
        if len(str(run_dir / "wayland-0")) > 100:       # a socket path over 107 bytes makes the compositor abort: use a short one
            run_dir = pathlib.Path(tempfile.mkdtemp(prefix="ss330-", dir="/tmp"))
        run_dir.mkdir(mode=0o700, exist_ok=True)
        tree = work / "tree" / "quickshell"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "tests", "greeter"))
        (tree / "zz_t0330.qml").write_text(ENTRY, encoding="utf-8")
        home, stub = work / "h", work / "bin"
        (home / ".config/nyxus").mkdir(parents=True); stub.mkdir()
        (home / ".config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5}))      # every setting at its default
        for tool in ("hyprctl", "loginctl", "systemctl", "udevadm", "nyxus-brightness", "nyxus-set-wallpaper"):
            (stub / tool).write_text("#!/bin/sh\nexit 0\n"); (stub / tool).chmod(0o755)
        (stub / "hyprctl").write_text("#!/bin/sh\necho '[]'\nexit 0\n")
        env = {"PATH": "%s%s%s" % (stub, os.pathsep, os.environ.get("PATH", "/usr/bin")), "LANG": "C.UTF-8", "HOME": str(home), "USER": "newuser",
               "TMPDIR": str(work), "XDG_RUNTIME_DIR": str(run_dir), "PYTHONDONTWRITEBYTECODE": "1",
               "NYXUS_LOOK_SOCK": str(work / "no-look.sock"), "NYXUS_LOOK_FILE": str(work / "no-look-state" / "look"),
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/swirl-stall-bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/swirl-stall-bus",
               "QT_QPA_PLATFORM": "wayland", "QT_WAYLAND_DISABLE_WINDOWDECORATION": "1", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_LOGGING_RULES": "qt.qpa.*=false"}
        r = subprocess.run(["timeout", "-k", "5", "150", cage, "--", qs, "-p", str(tree / "zz_t0330.qml")],
                           env=env, cwd=str(work), capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        keep = os.environ.get("SWIRL_STALL_KEEP")
        if keep:
            pathlib.Path(keep).mkdir(parents=True, exist_ok=True)
            (pathlib.Path(keep) / "swirl-stall.log").write_text(log, encoding="utf-8")
    finally:
        shutil.rmtree(work, ignore_errors=True)
        if run_dir.parent != work: shutil.rmtree(run_dir, ignore_errors=True)
    rows = {}
    for m in re.finditer(r"T330 (\{.*\})", log):
        d = json.loads(m.group(1)); rows[d["step"]] = d
    return rows, log


class Live(unittest.TestCase):
    rows, log, why = None, "", ""

    @classmethod
    def setUpClass(cls):
        rows, log = run_live()
        if rows is None:
            cls.why = log
            return
        cls.rows, cls.log = rows, log
        for name in ("ready", "rest", "dropped_during", "dropped", "gate", "clock_dead", "clock_back", "dead_during", "dead",
                     "backoff_reset", "again_during", "again"):
            if name in rows: print("  %-15s %s" % (name, json.dumps(rows[name], sort_keys=True)))

    def row(self, name):
        if self.rows is None: self.skipTest(self.why)
        self.assertNotIn("TRIPWIRE", self.log, "the run reached no real system tool")
        self.assertIn(name, self.rows, "the reading `%s` came back\n%s" % (name, self.log[-3000:]))
        return self.rows[name]

    def moving(self, r, what):
        self.assertGreaterEqual(r["d_steps"], 12, "%s: the solver steps again by itself (%d steps in 3 s; 0 = it stands still)" % (what, r["d_steps"]))
        self.assertGreaterEqual(r["d_seam"], 12, "%s: and the window shows them (%d frames in 3 s)" % (what, r["d_seam"]))
        self.assertTrue(r["running"] and not r["stalled"], "%s: running, the gate down" % what)
        self.assertTrue(r["exposed"], "%s: the window is up" % what)

    def test_1_it_rests_and_draws_the_steps_only(self):
        a, r = self.row("ready"), self.row("rest")
        self.assertTrue(a["rest"], "the resting path came on (frames per step %s, period %s s)" % (a["vsN"], a["period"]))
        self.assertTrue(r["rest"] and r["running"] and not r["stalled"], "4 s later it still rests, running, the gate down")
        self.assertGreaterEqual(r["d_steps"], 20, "the solver steps (%d steps in 4 s at 10 a second)" % r["d_steps"])
        self.assertGreater(r["d_closed"], 0, "between two steps the window takes no updates (T-0327)")
        self.assertLessEqual(r["d_seam"], 0.7 * r["d_clock"],
                             "the window draws the steps, not every panel frame (%d frames of it against %d of the clock window)" % (r["d_seam"], r["d_clock"]))
        self.assertGreaterEqual(r["d_seam"], 0.8 * r["d_steps"], "and every step is shown (%d frames for %d steps)" % (r["d_seam"], r["d_steps"]))
        if r["retries"] >= 0:
            self.assertEqual((r["retries"], r["rebuilds"], r["rebuilt"]), (0, 0, 0), "a shell that is well is left alone by the watch")

    def test_2_frames_dropped_at_rest(self):
        d, r = self.row("dropped_during"), self.row("dropped")
        self.assertLessEqual(d["d_seam"], 2, "the fault is real: the window showed %d frames in its 2.5 deaf seconds" % d["d_seam"])
        self.assertGreater(d["d_clock"], 20, "while the clock window was drawn (%d frames): the output is on" % d["d_clock"])
        self.moving(r, "left deaf after frames were dropped at rest")
        self.assertTrue(r["rest"], "and it is back on the resting path")

    def test_3_the_gate_up_and_the_window_deaf(self):
        r = self.row("gate")
        self.moving(r, "the state seen live (gate up, window deaf, nothing holding)")

    def test_5_no_frame_at_all_while_the_output_is_on(self):
        d, r = self.row("dead_during"), self.row("dead")
        base = self.row("clock_back")
        if d["retries"] < 0: self.fail("this Swirl has no stall watch (stallRetries is not there)")
        tries, builds = d["retries"] - base["retries"], d["rebuilds"] - base["rebuilds"]
        self.assertGreaterEqual(tries, 2, "the watch made its fresh starts in 9 dead seconds (%d)" % tries)
        self.assertLessEqual(tries, 3, "spaced, not in a loop (%d)" % tries)
        self.assertEqual(builds, 1, "it asked for a new window once: the output was proven on by the clock window (%d)" % builds)
        self.assertEqual(d["rebuilt"] - base["rebuilt"], 1, "and the host built one")
        self.moving(r, "after 9 s without one frame and a new window")
        self.assertEqual(r["rebuilds"], d["rebuilds"], "no further window once frames are back")
        self.assertGreaterEqual(d["clkNew"] - base["clkNew"], 1, "the paint was given a new clock window with the new window")
        self.assertEqual(r["clkTrusted"], 0, "and no new clock window was trusted with the steps before it had answered "
                                             "(%d were; VER-0750)" % r["clkTrusted"])

    def test_6_after_good_frames_the_watch_is_quick_again(self):
        """VER-0750: 30 s of frames set the tries back to 0 but left the running wait (up to 5 minutes) standing."""
        b, d, r = self.row("backoff_reset"), self.row("again_during"), self.row("again")
        if b["wdTries"] < 0: self.fail("this Swirl has no stall watch")
        self.assertGreaterEqual(b["d_seam"], 20, "frames came while the watch was at its longest gap (%d in 5 s)" % b["d_seam"])
        self.assertEqual(b["wdTries"], 0, "so the gaps start short again (tries %d)" % b["wdTries"])
        self.assertEqual(b["wdNext"], 0, "and the wait that was running (5 minutes) is over with them")
        self.assertLessEqual(d["d_seam"], 2, "the fault is real: the window showed %d frames in its 5.5 deaf seconds" % d["d_seam"])
        tries = d["retries"] - b["retries"]
        self.assertGreaterEqual(tries, 1, "a new stall gets its fresh start after 3 s, not after the old wait (%d in 5.5 s)" % tries)
        self.assertLessEqual(tries, 2, "spaced (%d)" % tries)
        self.moving(r, "a stall that comes after the watch had been at its longest gap")

    def test_4_a_clock_window_that_is_never_drawn(self):
        r, b = self.row("clock_dead"), self.row("clock_back")
        self.assertEqual(r["d_clock"], 0, "the fault is real: the clock window showed no frame in 13 s (%d)" % r["d_clock"])
        self.assertTrue(r["running"] and not r["stalled"] and not r["rest"], "the bar's window is on its own frames, running")
        self.assertGreaterEqual(r["d_steps"], 100, "and steps all the time (%d steps in 13 s at 10 a second)" % r["d_steps"])
        self.assertLessEqual(r["gap"], 400, "no stop at a new try of the clock window: the longest time without a step "
                                            "was %d ms (a step is 100 ms; a second before this ticket)" % r["gap"])
        self.assertEqual((r["retries"], r["rebuilds"]), (self.row("gate")["retries"], self.row("gate")["rebuilds"]),
                         "the stall watch has nothing to do: the bar's window is showing frames")
        self.assertTrue(b["rest"] and b["running"], "with the clock window drawn again it has answered and the bar rests again")
        self.assertLessEqual(b["d_seam"], 0.7 * b["d_clock"], "drawing the steps only (%d frames against %d)" % (b["d_seam"], b["d_clock"]))


if __name__ == "__main__":
    unittest.main(verbosity=2)
