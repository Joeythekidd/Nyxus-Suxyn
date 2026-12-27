#!/usr/bin/env python3
"""T-0150 (PRP-0381): a reload that comes while an app window is still being built does not end the shell.

  Source   what the fix in quickshell/AppSlot.qml stands on: shell.qml turns watchFiles off as a plain literal and nothing
           else touches it, and no other LazyLoader builds in the background.
  Engine   the REAL AppSlot.qml in a small Quickshell of its own (offscreen, own HOME and runtime folder, no bus), which
           reloads itself several times in the middle of a build. Then: no crash, nothing left half built ("There are still
           N items in the process of being created"), every reload arrived, and the last shell still builds its apps. The
           same with a load that fails: the old shell stays and still builds its apps.

    python3 tests/test_t0150_reload_builds.py        (or pytest)
"""
import os
import pathlib
import re
import resource
import shutil
import subprocess
import tempfile
import unittest

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
RELOADS = 5
PARTS = 100          # of the app that is being built, 4 ms each


def code(path):
    """A QML file without its comments."""
    t = re.sub(r"/\*.*?\*/", "", path.read_text(encoding="utf-8"), flags=re.S)
    return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", line).rstrip() for line in t.split("\n"))


def real(tool):
    """The program itself: scripts/run-tests.sh puts stand-ins that only print TRIPWIRE first on PATH."""
    for p in [os.path.join(d or ".", tool) for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep)]:
        if os.path.isfile(p) and os.access(p, os.X_OK):
            with open(p, "rb") as f:
                if b"TRIPWIRE" not in f.read(256):
                    return p
    return None


class Source(unittest.TestCase):
    def test_the_word_a_reload_gives(self):
        self.assertRegex(code(QS / "shell.qml"), r"(?m)^    settings\.watchFiles: false$")
        for f in sorted(QS.glob("*.qml")):
            for line in code(f).split("\n"):
                if re.search(r"\bwatchFiles\b", line):
                    self.assertEqual(line.strip(), "settings.watchFiles: false", f.name + ": an app slot takes any other change for a reload")

    def test_only_app_slots_build_in_the_background(self):
        for f in sorted(QS.rglob("*.qml")):
            src = code(f)
            if f.name == "AppSlot.qml" or "LazyLoader" not in src:
                continue
            for bad in (r"\bactiveAsync\b", r"\bloading\s*:", r"\.loading\s*=[^=]"):
                self.assertNotRegex(src, bad, f.name + ": a LazyLoader that builds in the background needs what AppSlot.qml does at a reload")


SHELL = {
    "qmldir": "singleton Bus 1.0 Bus.qml\nsingleton AppPolicy 1.0 AppPolicy.qml\nAppSlot 1.0 AppSlot.qml\n",
    "Bus.qml": "pragma Singleton\nimport Quickshell\nSingleton { property bool loginSkyWait: false; property int parts: 0 }\n",
    "AppPolicy.qml": "pragma Singleton\nimport Quickshell\nSingleton { property int idleMs: 900000 }\n",
    # An app like the real ones: slow to finish, something moving in it, and parts that wait on an item nobody owns. Its parts
    # are written out one by one: with a Repeater, Qt lets go of the build by another way and nothing is left behind.
    "Slow.qml": """import QtQuick
import Quickshell
Scope {
    id: app
    Component { id: ghost; Item {} }
    Item {
        id: shelf
        property real t: 0
        NumberAnimation on t { running: true; loops: Animation.Infinite; from: 0; to: 1; duration: 300 }
        function work() { const t0 = Date.now(); while (Date.now() - t0 < 4) {} Bus.parts += 1; }
%s
        Item { Component.onCompleted: shelf.parent = ghost.createObject(null) }
    }
}
""" % "\n".join("        Item { id: p%d; property bool seen: p%d.visible && shelf.t >= 0; width: p%d.seen ? 10 + shelf.t : 0; Component.onCompleted: shelf.work() }"
                % (n, n, n) for n in range(PARTS)),
    "shell.qml": """import QtQuick
import Quickshell
ShellRoot {
    id: root
    settings.watchFiles: false
    AppSlot { id: one; target: "one"; src: "Slow.qml"; prepMs: 1 }
    AppSlot { id: two; target: "two"; src: "Two.qml"; prepMs: 100000 }
    AppSlot { id: three; target: "three"; src: "Three.qml"; prepMs: 100000 }
    PersistentProperties { id: kept; reloadableId: "kept"; property int n: 0 }
    property bool asked: false
    property bool told: false
    property int waited: 0
    Timer {
        interval: 5; repeat: true; running: true
        onTriggered: {
            if (kept.n < WANT || (BROKEN && root.asked)) {
                one.build();
                if (one.built && !root.asked) { console.error("TOO LATE: it was built in one go"); Qt.exit(3); return; }
                if (Bus.parts >= 15 && !root.asked) {           // 15 of its 100 parts are done: it is half built
                    two.build();                                // and another one has only begun to compile
                    root.asked = true;
                    kept.n += 1;
                    Quickshell.reload(false);
                    return;
                }
                if (!BROKEN) return;
            }
            one.build(); two.build(); three.build();
            root.waited += 1;
            if (one.built && two.built && three.built && !root.told) { root.told = true; console.info("ALL BUILT after " + kept.n + " reloads"); Qt.exit(0); }
        }
    }
}
""",
}


@unittest.skipUnless(real("qs"), "no Quickshell here")
class Engine(unittest.TestCase):
    def run_shell(self, want, broken=False):
        with tempfile.TemporaryDirectory(prefix="t0150-") as tmp:
            top = pathlib.Path(tmp)
            tree = top / "s"
            tree.mkdir()
            for name in ("home", "x"):
                (top / name).mkdir(mode=0o700)
            for name, text in SHELL.items():
                (tree / name).write_text(text.replace("WANT", str(want)).replace("BROKEN", str(broken).lower()), encoding="utf-8")
            for name in ("Two.qml", "Three.qml"):
                shutil.copy(tree / "Slow.qml", tree / name)
            for name in ("AppSlot.qml", "AppSlotKeep.js"):
                shutil.copy(QS / name, tree / name)
            if broken:      # the first load is whole; the file is broken under the running shell
                t = (tree / "shell.qml").read_text(encoding="utf-8")
                t = t.replace("Quickshell.reload(false);", 'spoil.setText("}}}"); Quickshell.reload(false);')
                t = t.replace("    property bool asked", '    FileView { id: spoil; path: Quickshell.shellDir + "/Three.qml"; blockWrites: true; atomicWrites: false }\n    property bool asked', 1)
                t = t.replace("import Quickshell\n", "import Quickshell\nimport Quickshell.Io\n", 1).replace("two.build(); three.build();", "two.build();").replace(" && three.built", "")
                # a type the shell itself names, so that the whole load fails
                t = t.replace("ShellRoot {", "ShellRoot {\n    Component { Three {} }", 1)
                with open(tree / "qmldir", "a", encoding="utf-8") as f:
                    f.write("Three 1.0 Three.qml\n")
                (tree / "shell.qml").write_text(t, encoding="utf-8")
            env = {"HOME": str(top / "home"), "XDG_RUNTIME_DIR": str(top / "x"), "PATH": "/nonexistent", "LANG": "C.UTF-8",
                   "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software", "QS_NO_RELOAD_POPUP": "1",
                   "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent"}
            # a core limit of one byte: if it does crash, this computer's crash watcher hears nothing of it
            r = subprocess.run([real("qs"), "-p", str(tree / "shell.qml")], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               timeout=60, preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_CORE, (1, 1)))
            return r.returncode, re.sub(r"\x1b\[[0-9;]*m", "", r.stdout.decode("utf-8", "replace"))

    def test_reloads_in_the_middle_of_a_build(self):
        rc, log = self.run_shell(RELOADS)
        self.assertNotIn("has crashed", log, log[-3000:])
        self.assertNotIn("in the process of being created", log, "a half-built app outlived its shell\n" + log[-3000:])
        self.assertEqual(log.count("Reloading configuration"), RELOADS, log[-3000:])
        self.assertIn("ALL BUILT after %d reloads" % RELOADS, log, log[-3000:])
        self.assertEqual(rc, 0, log[-3000:])

    def test_a_load_that_fails_leaves_the_old_shell_working(self):
        rc, log = self.run_shell(1, broken=True)
        self.assertIn("Failed to load configuration", log, log[-3000:])
        self.assertNotIn("has crashed", log, log[-3000:])
        self.assertIn("ALL BUILT after 1 reloads", log, log[-3000:])
        self.assertEqual(rc, 0, log[-3000:])


if __name__ == "__main__":
    unittest.main(verbosity=2)
