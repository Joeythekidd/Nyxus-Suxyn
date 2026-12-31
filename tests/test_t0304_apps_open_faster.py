#!/usr/bin/env python3
"""T-0304: an app's parts come in after its window (AppPolicy.fill), and Calendar uses it.

  1. The queue itself, with the REAL AppPolicy.qml and AppSlot.qml in a small offscreen Quickshell (own HOME, no session bus):
     lowest rank first, spread over many frames, nothing before the app is whole, nothing lost when a part asks for parts of its
     own or its app goes, and nothing running once all is in.
  2. Calendar's files: what must stay out of the first build stays out, and no Repeater gets a growing NUMBER as its model
     (Qt then builds every row again at each step: 42 days became 903).
"""
import json
import pathlib
import re
import shutil
import subprocess
import tempfile
import unittest

QS = pathlib.Path(__file__).resolve().parent.parent / "quickshell"
QS_BIN = shutil.which("qs", path="/usr/bin:/usr/local/bin")

SHELL = r"""import QtQuick
import Quickshell
ShellRoot {
    id: root
    settings.watchFiles: false
    property var log: []
    property int frames: 0
    component Pace: QtObject {
        id: p
        property string name; property int up: 0; property bool all: false
        property var host: null; property int to: 5; property int rank: 1; property int cost: 0
        onUpChanged: { root.log.push(p.name); const t = Date.now(); while (Date.now() - t < p.cost) {} }
    }
    Component { id: paceC; Pace {} }
    FrameAnimation { running: true; onTriggered: root.frames++ }
    Pace { id: late; name: "late"; rank: 9 }
    Pace { id: first; name: "first"; rank: 1; to: 20; cost: 4 }
    Pace { id: nest; name: "nest"; rank: 2; to: 2; property var inner: null
           onUpChanged: if (nest.up === 1) { nest.inner = paceC.createObject(root, { name: "inner", rank: 3 }); AppPolicy.fill(nest.inner); } }
    // a part of rank 5 asks for one of rank 9 and then for one of rank 1: 1 goes first, 9 last (it used to be the order of asking)
    Pace { id: odd; name: "odd"; rank: 5; to: 3; property var in9: null; property var in1: null
           onUpChanged: if (odd.up === 1) { odd.in9 = paceC.createObject(root, { name: "in9", rank: 9, to: 2 }); AppPolicy.fill(odd.in9);
                                            odd.in1 = paceC.createObject(root, { name: "in1", rank: 1, to: 2 }); AppPolicy.fill(odd.in1); } }
    // parts that take several frames themselves: never two at once, and what is behind them waits
    Pace { id: slow; name: "slow"; rank: 6; to: 3; property bool busy: false; property int most: 0; property int inAir: 0
           onUpChanged: { slow.busy = true; slow.inAir++; slow.most = Math.max(slow.most, slow.inAir); landing.restart(); } }
    Timer { id: landing; interval: 70; onTriggered: { slow.inAir--; root.log.push("landed"); slow.busy = false; } }
    AppSlot { id: slot; target: "app"; src: "App.qml"; prepMs: 999999 }
    property int stage: 0
    property int f0: 0
    property int ticks: 0
    property var gone: null
    function say(o) { console.log("T0304 " + JSON.stringify(o)); }
    Timer {
        interval: 20; repeat: true; running: true
        onTriggered: {
            if (++root.ticks > 700) { root.say({ timeout: root.stage, log: root.log }); Qt.exit(2); return; }
            if (root.stage === 0) {
                AppPolicy.fill(late); AppPolicy.fill(slow); AppPolicy.fill(odd); AppPolicy.fill(nest); AppPolicy.fill(first); root.f0 = root.frames; root.stage = 1;
            } else if (root.stage === 1) {
                if (AppPolicy._fills.length) return;
                root.say({ order: root.log, frames: root.frames - root.f0, most: slow.most, all: [late.all, first.all, nest.all, nest.inner !== null && nest.inner.all] });
                Bus.whole = function () { return slot.built; }; root.f0 = root.frames; slot.build(); root.stage = 2;
            } else if (root.stage === 2) {
                if (!slot.ready || !slot.item.pace.all) return;
                root.say({ early: Bus.early, took: root.frames - root.f0, up: slot.item.pace.up });
                root.gone = paceC.createObject(root, { name: "gone", to: 100000, cost: 1 }); AppPolicy.fill(root.gone); root.stage = 3;
            } else if (root.stage === 3) {
                if (!root.gone.up) return;
                root.gone.destroy(); root.stage = 4;
            } else {
                if (AppPolicy._fills.length) return;
                root.say({ goneOk: true }); Qt.exit(0);
            }
        }
    }
}
"""
APP = r"""import QtQuick
import Quickshell
Scope {
    id: app
    readonly property var pace: pace
    QtObject { id: pace; property int up: 0; property bool all: false; readonly property var host: app; readonly property int to: 6; readonly property int rank: 1
               onUpChanged: if (!Bus.whole()) Bus.early++
               Component.onCompleted: AppPolicy.fill(pace) }
    // enough to build that it takes many frames
    Item { Repeater { model: 300; Item { Component.onCompleted: { const t = Date.now(); while (Date.now() - t < 1) {} } } } }
}
"""


@unittest.skipUnless(QS_BIN, "Quickshell (qs) is not installed")
class Queue(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with tempfile.TemporaryDirectory(prefix="t0304-") as tmp:
            top = pathlib.Path(tmp)
            tree = top / "s"
            tree.mkdir()
            for d in ("h", "x"):
                (top / d).mkdir(mode=0o700)
            for f in ("AppPolicy.qml", "AppSlot.qml", "AppSlotKeep.js"):
                shutil.copy(QS / f, tree / f)
            (tree / "qmldir").write_text("singleton Bus 1.0 Bus.qml\nsingleton AppPolicy 1.0 AppPolicy.qml\nAppSlot 1.0 AppSlot.qml\n")
            (tree / "Bus.qml").write_text("pragma Singleton\nimport Quickshell\nSingleton { property bool loginSkyWait: false; property int early: 0; property var whole: null }\n")
            (tree / "App.qml").write_text(APP)
            (tree / "shell.qml").write_text(SHELL)
            env = {"HOME": str(top / "h"), "XDG_RUNTIME_DIR": str(top / "x"), "PATH": "/nonexistent", "LANG": "C.UTF-8",
                   "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software", "QS_NO_RELOAD_POPUP": "1",
                   "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent"}
            r = subprocess.run([QS_BIN, "-p", str(tree)], env=env, capture_output=True, text=True, timeout=60)
            cls.out = r.stdout + r.stderr
            cls.rc = r.returncode
            cls.said = {}
            for m in re.finditer(r"T0304 (\{.*\})", cls.out):
                cls.said.update(json.loads(m.group(1)))

    def test_it_ends_well(self):
        self.assertEqual(self.rc, 0, self.out[-1500:])
        self.assertNotIn("TypeError", self.out)

    def test_the_lowest_rank_first_and_nothing_lost(self):
        o = self.said["order"]
        self.assertEqual([x for x in o if x == "first"], ["first"] * 20)
        self.assertLess(max(i for i, x in enumerate(o) if x == "first"), min(i for i, x in enumerate(o) if x == "nest"))
        self.assertEqual(o.count("inner"), 5, "a part that asked for parts of its own lost them")
        self.assertEqual(o.count("late"), 5)
        self.assertEqual(self.said["all"], [True] * 4)

    def test_a_part_that_asks_later_still_goes_by_its_rank(self):
        o = [x for x in self.said["order"] if x in ("odd", "in1", "in9")]
        self.assertEqual(o, ["odd", "in1", "in1", "odd", "odd", "in9", "in9"])

    def test_a_slow_part_is_waited_for(self):
        o = [x for x in self.said["order"] if x in ("slow", "landed", "late", "in9")]
        self.assertEqual(self.said["most"], 1, "a part was asked for while the one before it was still coming in")
        self.assertEqual(o[:6], ["slow", "landed"] * 3)
        self.assertEqual(sorted(o[6:]), ["in9"] * 2 + ["late"] * 5)

    def test_it_is_spread_over_frames(self):
        self.assertGreaterEqual(self.said["frames"], 5, "80 ms of work went in as one piece")

    def test_nothing_before_the_app_is_whole(self):
        self.assertGreater(self.said["took"], 5, "the app was built in one go: this proves nothing")
        self.assertEqual(self.said["early"], 0, "parts were made while the app was still being built")
        self.assertEqual(self.said["up"], 6)

    def test_an_app_that_goes_leaves_nothing_running(self):
        self.assertTrue(self.said.get("goneOk"))


class Calendar(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = (QS / "CalendarApp.qml").read_text(encoding="utf-8")
        cls.mini = (QS / "CalMiniMonth.qml").read_text(encoding="utf-8")
        cls.ed = (QS / "CalEditor.qml").read_text(encoding="utf-8")

    def test_no_model_is_a_growing_number(self):
        for name, s in (("CalendarApp", self.app), ("CalMiniMonth", self.mini), ("CalEditor", self.ed)):
            self.assertEqual(re.findall(r"model:[^\n]*(?:Pace|pace)\.up", s), [], name)

    def test_every_closed_sheet_waits(self):
        self.assertEqual(re.findall(r"^    CalSheet \{", self.app, re.M), [], "a sheet is built with the window again")
        late = re.findall(r"^    LateSheet \{ id: (\w+); place: (\d+); want: win\.(\w+);.*sourceComponent: CalSheet \{\n(?:.*\n)*?        shown: (\w+)\.up$", self.app, re.M)
        self.assertEqual(len(late), 7)
        for i, _, _, shown in late:
            self.assertEqual(i, shown, "the sheet must open by its own LateSheet, or its rise is lost")
        places = sorted(int(p) for p in re.findall(r"\bplace: (\d+)", self.app))
        self.assertEqual(places, list(range(1, 9)))
        self.assertRegex(self.app, r"id: latePace\n(?:.*\n){0,5}?.*readonly property int to: 8\n")
        self.assertRegex(self.app, r"readonly property bool busy: latePace\.coming !== null && latePace\.coming\.status === Loader\.Loading\n")
        self.assertRegex(self.app, r"onStatusChanged: if \(late\.status === Loader\.Loading\) latePace\.coming = late\n")

    def test_the_agenda_waits_too(self):
        self.assertRegex(self.app, r"want: win\.view === \"agenda\" \|\| win\.searching\n(?:.*\n){0,4}?\s+sourceComponent: CalAgenda \{")

    def test_every_small_month_says_whose_it_is(self):
        for name, s in (("CalendarApp", self.app), ("CalEditor", self.ed)):
            for m in re.finditer(r"CalMiniMonth \{\n(.*\n)(.*\n)", s):
                self.assertIn("host: ", m.group(0), name)


FIVE = ("Hardware", "Weather", "Condition", "Mail", "Viewer")
LATE = re.compile(r"    QtObject \{\n        id: latePace\n.*?\n    \}\n    component Late: Loader \{\n.*?\n    \}\n", re.S)

# the real `Late` of an app, in a small shell: three parts that take a while each
LATE_SHELL = r"""import QtQuick
import Quickshell
ShellRoot {
    id: win
    settings.watchFiles: false
    property var log: []
    property int air: 0
    property int most: 0
    property bool sheet: false
    property int stage: 0
    property int ticks: 0
    function spin(ms) { const t = Date.now(); while (Date.now() - t < ms) {} }
    function say(o) { console.log("LATE " + JSON.stringify(o)); }
    component Part: Item { id: p; property string name; property bool shown: false; property int rises: 0
        onShownChanged: if (p.shown) p.rises++
        Repeater { model: 60; Item { Component.onCompleted: win.spin(1) } }
        Component.onCompleted: win.log.push(p.name) }
@LATE@
    Late { id: a; place: 1; onStatusChanged: win.count(a, status); sourceComponent: Part { name: "a"; shown: a.up } }
    Late { id: b; place: 2; want: win.sheet; onStatusChanged: win.count(b, status); sourceComponent: Part { name: "b"; shown: b.up } }
    Late { id: c; place: 3; onStatusChanged: win.count(c, status); sourceComponent: Part { name: "c"; shown: c.up } }
    Late { id: never; sourceComponent: Part { name: "never"; shown: never.up } }
    function count(l, s) { if (s === Loader.Loading) { win.air++; win.most = Math.max(win.most, win.air); } else if (s === Loader.Ready) win.air--; }
    property real beat: 0
    NumberAnimation on beat { running: true; loops: Animation.Infinite; from: 0; to: 1; duration: 1000 }
    Timer {
        interval: 5; repeat: true; running: true
        onTriggered: {
            if (++win.ticks > 4000) { win.say({ timeout: win.stage, log: win.log }); Qt.exit(2); return; }
            if (win.stage === 0) {
                if (a.status !== Loader.Loading) return;          // the first one is half made
                win.sheet = true;                                 // and the second is asked for
                win.say({ now: b.item !== null, up: b.up, rises: b.item ? b.item.rises : -1, askedBefore: a.item === null });
                win.stage = 1;
            } else if (win.stage === 1) {
                if (!latePace.all) return;
                win.say({ log: win.log, most: win.most, never: never.item === null, shut: a.up, stillUp: b.up });
                win.sheet = false; never.now();
                win.say({ down: b.up, kept: b.item !== null, neverNow: never.item !== null, neverUp: never.up }); win.sheet = true;
                win.say({ again: b.up, rises2: b.item.rises }); Qt.exit(0);
            }
        }
    }
}
"""


class FiveApps(unittest.TestCase):
    """Hardware, Weather, Doctor (Condition), Mail and Photos (Viewer): what nobody looks at yet comes in after the window."""
    @classmethod
    def setUpClass(cls):
        cls.src = {n: (QS / (n + ".qml")).read_text(encoding="utf-8") for n in FIVE}
        cls.uses = {n: re.findall(r"^ +Late \{ (.*?)sourceComponent: (\w+) \{", s, re.M) for n, s in cls.src.items()}

    def test_the_five_hold_the_same_part(self):
        found = {n: LATE.search(s) for n, s in self.src.items()}
        self.assertTrue(all(found.values()), found)
        self.assertEqual(len({re.sub(r"to: \d+", "to: N", m.group(0)) for m in found.values()}), 1, "one app's Late is not the others'")

    def test_every_place_is_counted(self):
        for n, s in self.src.items():
            to = int(re.search(r"id: latePace\n(?:.*\n){0,5}?.*readonly property int to: (\d+)\n", s).group(1))
            self.assertEqual(sorted(int(p) for h, _ in self.uses[n] for p in re.findall(r"\bplace: (\d+)", h)), list(range(1, to + 1)), n)

    def test_what_waits(self):
        kinds = {n: [k for _, k in u] for n, u in self.uses.items()}
        self.assertEqual(len([k for k in kinds["Hardware"] if k.startswith("Hw")]), 16)
        self.assertEqual(kinds["Weather"], ["Flickable"] * 4)
        self.assertEqual(kinds["Condition"], ["ColumnLayout"] * 7 + ["Item"])
        self.assertEqual(kinds["Mail"], ["MailCompose", "Item", "PrintSheet"])
        self.assertEqual(sorted(kinds["Viewer"]), sorted(["PhotosVideo", "AppSheet", "AppSheet", "AppSheet", "ViewerSaveSheet", "ViewerHelp", "PrintSheet"]))
        for n, s in self.src.items():
            self.assertEqual(re.findall(r"^    (?:AppSheet|ViewerSaveSheet|ViewerHelp|PrintSheet|MailCompose|HwProps) \{", s, re.M), [], n)

    def test_a_sheet_opens_by_its_own_part(self):
        for n, s in self.src.items():
            for i, shown in re.findall(r"Late \{ id: (\w+);[^\n]*sourceComponent: \w+ \{\n(?:.*\n)??        shown: (\w+)\.up$", s, re.M):
                self.assertEqual(i, shown, n)
            for line in re.findall(r"^ +Late \{ id: .*$", s, re.M):
                i = re.search(r"id: (\w+)", line).group(1)
                self.assertEqual(set(re.findall(r"\b(\w+)\.up\b", line)) - {i}, set(), n + ": " + line.strip()[:80])

    def test_the_boards_of_the_doctor_stay(self):
        s = self.src["Condition"]
        self.assertNotRegex(s, r"model: win\.boards\b", "a new list with every answer makes all six boards again")
        self.assertRegex(s, r"readonly property string moreText: JSON\.stringify\(win\.boardMore\[bb\.key\]\)")

    def test_mail_closes_what_was_never_there(self):
        for f in ("closeCompose(keep)", "discardCompose()"):
            self.assertIn("    function %s {\n        if (!win.composer) { win.takeKeys(); return; }" % f, self.src["Mail"])

    def test_mail_asks_for_the_accounts_first(self):
        first = self.src["Mail"].split("    function firstOpen() {\n")[1].split("\n    }\n")[0]
        self.assertLess(first.index("win.loadAccounts(true);"), first.index('local.run(["prefs"]'))

    @unittest.skipUnless(QS_BIN, "Quickshell (qs) is not installed")
    def test_the_part_itself(self):
        with tempfile.TemporaryDirectory(prefix="t0304l-") as tmp:
            top = pathlib.Path(tmp)
            tree = top / "s"
            tree.mkdir()
            for d in ("h", "x"):
                (top / d).mkdir(mode=0o700)
            for f in ("AppPolicy.qml", "AppSlot.qml", "AppSlotKeep.js"):
                shutil.copy(QS / f, tree / f)
            (tree / "qmldir").write_text("singleton Bus 1.0 Bus.qml\nsingleton AppPolicy 1.0 AppPolicy.qml\nAppSlot 1.0 AppSlot.qml\n")
            (tree / "Bus.qml").write_text("pragma Singleton\nimport Quickshell\nSingleton { property bool loginSkyWait: false }\n")
            part = re.sub(r"to: \d+", "to: 3", LATE.search(self.src["Mail"]).group(0))
            (tree / "shell.qml").write_text(LATE_SHELL.replace("@LATE@", part))
            env = {"HOME": str(top / "h"), "XDG_RUNTIME_DIR": str(top / "x"), "PATH": "/nonexistent", "LANG": "C.UTF-8",
                   "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software", "QS_NO_RELOAD_POPUP": "1",
                   "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent"}
            r = subprocess.run([QS_BIN, "-p", str(tree)], env=env, capture_output=True, text=True, timeout=60)
            out = r.stdout + r.stderr
        said = {}
        for m in re.finditer(r"LATE (\{.*\})", out):
            said.update(json.loads(m.group(1)))
        self.assertEqual(r.returncode, 0, out[-1500:])
        self.assertTrue(said["askedBefore"], "the first part was made in one go: this proves nothing")
        self.assertTrue(said["now"], "a part that is asked for must be there in the next line")
        self.assertEqual((said["up"], said["rises"]), (True, 1), "it must rise once, where it can be seen")
        self.assertEqual(sorted(said["log"]), ["a", "b", "c"])
        self.assertTrue(said["never"], "place 0 is only made when it is asked for")
        self.assertEqual((said["shut"], said["stillUp"], said["down"], said["kept"]), (False, True, False, True))
        self.assertEqual((said["neverNow"], said["neverUp"]), (True, False))
        self.assertEqual((said["again"], said["rises2"]), (True, 2))


if __name__ == "__main__":
    unittest.main(verbosity=2)
