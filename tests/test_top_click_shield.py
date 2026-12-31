#!/usr/bin/env python3
"""T-0354: regression tests for top-of-screen invisible click shields across
winbar-probe.py, WinDeco.qml, WinBars.qml, and PullGlance.qml.

Verifies all 4 root causes:
  1. Electron / CSD apps (e.g. com.anthropic.Claude, cursor, antigravity) are
     recognized as electron/CSD rather than misclassified as bare gtk3 windows,
     while preserving VS Code's window.titleBarStyle config check and bare
     Electron overrides (obsidian, spotify, signal, element).
  2. WinBars.qml's Wayland wl_region input mask stays synchronized and signals
     maskRoot.changed() on same-length rect moves, 1->0 and 2->0 removals
     (workspace switches / closes), and monitor offset updates.
  3. Tucked title bars (b.tucked === true) narrow their input region and slot
     to a compact centred drag handle (<= 260 x 24 px) rather than a full-width
     36 px shield over the app's own top controls, while non-tucked bars keep
     their full-width floating grab strip and covering-window cuts still apply.
  4. PullGlance.qml keeps nyxus-pulldown-edge tightly centred over the visible
     grip (96 px wide, not screen.width / 3) and clears nyxus-pulldown's input
     mask immediately when closing (pd.open === false, even while pd.t > 0).

Run: PYTHONDONTWRITEBYTECODE=1 python3 -m unittest tests/test_top_click_shield.py
"""
import importlib.util
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"


def load_probe():
    spec = importlib.util.spec_from_file_location("winbar_probe_t0354", str(QS / "winbar-probe.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def read_qs(name):
    return (QS / name).read_text(encoding="utf-8")


def strip_qml_comments(text):
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", line) for line in text.splitlines())


def real_tool(name):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", name)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK):
                with open(p, "rb") as fh:
                    if b"TRIPWIRE" not in fh.read(256):
                        return p
        except OSError:
            pass
    return None


class TestElectronProbeAndWinDecoRules(unittest.TestCase):
    """Root cause 1: Electron / CSD apps must not be misjudged as bare GTK3."""

    @classmethod
    def setUpClass(cls):
        cls.probe = load_probe()
        cls.deco_src = strip_qml_comments(read_qs("WinDeco.qml"))

    def _maps(self, *libs, extra=()):
        lines = ["7f00-7f01 r-xp 0 0:0 0 /usr/lib/%s.so.0" % lib for lib in libs]
        lines.extend(extra)
        return "\n".join(lines)

    def test_toolkit_of_detects_electron_before_gtk3(self):
        p = self.probe
        self.assertEqual(p.toolkit_of(self._maps("libgtk-3", "libffmpeg"), "electron"), "electron")
        self.assertEqual(
            p.toolkit_of(
                self._maps("libgtk-3", "libffmpeg", extra=["7f02-7f03 r--p 0 0:0 0 /opt/Claude/resources/app.asar"]),
                "claude-desktop",
            ),
            "electron",
        )
        self.assertEqual(
            p.toolkit_of(
                self._maps(
                    "libgtk-3",
                    "libffmpeg",
                    extra=["7f02-7f03 r--p 0 0:0 0 /usr/share/antigravity/chrome_100_percent.pak"],
                ),
                "antigravity",
            ),
            "electron",
        )
        self.assertEqual(
            p.toolkit_of(
                self._maps("libgtk-3", extra=["7f02-7f03 r-xp 0 0:0 0 /usr/lib/electron34/electron"]),
                "claude",
            ),
            "electron",
        )
        # Regular GTK3/GTK4/Adwaita/Qt apps are unaffected.
        self.assertEqual(p.toolkit_of(self._maps("libgtk-3", "libgdk-3"), "plain-gtk3"), "gtk3")
        self.assertEqual(p.toolkit_of(self._maps("libgtk-4", "libglib-2.0"), "plain-gtk4"), "gtk4")
        self.assertEqual(p.toolkit_of(self._maps("libgtk-4", "libadwaita-1"), "nautilus"), "libadwaita")
        self.assertEqual(p.toolkit_of(self._maps("libQt6Gui", "libQt6Core"), "vlc"), "qt")

    def test_judge_wayland_handles_claude_electron_code_and_bare_apps(self):
        p = self.probe
        self.assertFalse(p.judge_wayland("com.anthropic.Claude", "electron", "/nonexistent")[0])
        self.assertFalse(p.judge_wayland("com.anthropic.Claude", "gtk3", "/nonexistent")[0])
        self.assertFalse(p.judge_wayland("claude-desktop", "electron", "/nonexistent")[0])
        self.assertFalse(p.judge_wayland("cursor", "electron", "/nonexistent")[0])
        self.assertFalse(p.judge_wayland("antigravity", "electron", "/nonexistent")[0])
        self.assertFalse(p.judge_wayland("notion-app", "electron", "/nonexistent")[0])
        # Known bare Electron apps still get a bar.
        for bare_cls in ("obsidian", "spotify", "signal", "element"):
            self.assertTrue(p.judge_wayland(bare_cls, "electron", "/nonexistent")[0], bare_cls)
        # VS Code / Code-OSS still honours window.titleBarStyle in settings.json.
        with tempfile.TemporaryDirectory() as td:
            cfg_dir = os.path.join(td, ".config", "Code - OSS", "User")
            os.makedirs(cfg_dir)
            self.assertFalse(p.judge_wayland("code-oss", "electron", td)[0])
            with open(os.path.join(cfg_dir, "settings.json"), "w", encoding="utf-8") as fh:
                fh.write('{ "window.titleBarStyle": "native" }\n')
            self.assertTrue(p.judge_wayland("code-oss", "electron", td)[0])

    def test_windeco_ownrx_covers_claude_antigravity_cursor_without_bypassing_code(self):
        m = re.search(r"readonly property var ownRx:\s*/(.+?)/$", self.deco_src, re.M)
        self.assertIsNotNone(m, "ownRx declaration missing in WinDeco.qml")
        own_rx = re.compile(m.group(1))
        for cls in ("com.anthropic.claude", "claude-desktop", "claude", "antigravity", "cursor"):
            self.assertIsNotNone(own_rx.search(cls), "ownRx should match %s" % cls)
        for cls in ("code", "code-oss", "codium", "vscodium"):
            self.assertIsNone(own_rx.search(cls), "ownRx must not bypass winbar-probe code check for %s" % cls)
        for cls in ("com.mitchellh.ghostty", "mpv", "imv", "vlc", "obsidian"):
            self.assertIsNone(own_rx.search(cls), "ownRx must not suppress bare app %s" % cls)


class TestStaticGeometryAndMaskContracts(unittest.TestCase):
    """Static checks for WinDeco tucked handle, WinBars mask sync, and PullGlance."""

    def test_windeco_narrows_tucked_input_rect_and_guards_onscreen(self):
        deco = strip_qml_comments(read_qs("WinDeco.qml"))
        self.assertIn("readonly property int tuckedMaxW: 260", deco)
        self.assertIn("readonly property int tuckedH: 24", deco)
        self.assertIn("function plateInputRect(b)", deco)
        self.assertIn("const bRect = deco.plateInputRect(b);", deco)
        self.assertIn("if (o.bar) vis = deco._minus(vis, deco.plateInputRect(o.bar));", deco)
        self.assertIn("m.wsId > 0 && w.wsId > 0 && m.wsId === w.wsId", deco)

    def test_winbars_syncs_and_signals_mask_on_all_rect_changes(self):
        bars = strip_qml_comments(read_qs("WinBars.qml"))
        self.assertIn("onRectsChanged: root._syncMask(null)", bars)
        self.assertIn("onOxChanged: root._syncMask(null)", bars)
        self.assertIn("onOyChanged: root._syncMask(null)", bars)
        self.assertIn("onObjectAdded: root._syncMask(null)", bars)
        self.assertIn("onObjectRemoved: function (_index, object) { root._syncMask(object); }", bars)
        self.assertIn("Qt.callLater(root._mask);", bars)
        self.assertIn("if (o && o !== skip) l.push(o);", bars)
        self.assertIn("maskRoot.regions = l;", bars)
        self.assertIn("maskRoot.changed();", bars)
        self.assertIn("readonly property var hitRect: slot.live ? WinDeco.plateInputRect(slot.b) : null", bars)

    def test_pullglance_tight_grip_strip_and_closing_mask_clear(self):
        pg = strip_qml_comments(read_qs("PullGlance.qml"))
        self.assertIn("readonly property int gripW: 64", pg)
        self.assertIn("readonly property int stripW: Math.max(pd.gripW + 32, 96)", pg)
        self.assertNotIn("screen.width / 3", pg)
        self.assertIn("implicitWidth: pd.stripW", pg)
        self.assertIn("mask: Region { item: (edge.visible && pd.armed && !pd.open) ? strip : null }", pg)
        self.assertIn("mask: Region { item: pd.open ? catcher : null }", pg)
        self.assertNotIn("mask: Region { item: catcher }", pg)


FAKEHYPR_T0354 = r"""
import json, os, socket, sys, threading, time
rt, sig, ctl = sys.argv[1], sys.argv[2], sys.argv[3]
d = os.path.join(rt, "hypr", sig)
os.makedirs(d, exist_ok=True)

def win(addr, cls, title, pid, x, y, w, h, focus=1, ws_id=1, ws_name="1", hidden=False):
    return {
        "address": addr, "mapped": True, "hidden": hidden, "visible": not hidden,
        "at": [x, y], "size": [w, h], "workspace": {"id": ws_id, "name": ws_name},
        "floating": True, "pseudo": False, "monitor": 0,
        "class": cls, "title": title, "initialClass": cls, "initialTitle": cls,
        "pid": pid, "xwayland": False, "pinned": False,
        "fullscreen": 0, "fullscreenClient": 0, "grouped": [], "tags": [],
        "swallowing": "0x0", "focusHistoryID": focus,
    }

# Initial scene:
# - Claude Desktop at y=41 (must NOT get a bar!)
# - Tucked bare mpv window at x=40, y=0, w=1200, h=600 (tucked=true; must NOT shield full width!)
# - Normal floating bare imv window at x=100, y=100, w=500, h=300 (tucked=false; full-width floating bar)
wins = [
    win("0xc1a0", "com.anthropic.Claude", "Claude", 5001, 20, 41, 1100, 620, focus=2),
    win("0xaaa1", "mpv", "top-video.mkv", 5002, 40, 0, 1200, 600, focus=0),
    win("0xbbb2", "imv", "photo.png", 5003, 100, 100, 500, 300, focus=1),
]
mons = [{
    "id": 0, "name": "HEADLESS-1", "description": "stand-in",
    "width": 1280, "height": 720, "x": 0, "y": 0, "scale": 1.0, "transform": 0,
    "focused": True, "disabled": False, "reserved": [0, 0, 0, 84],
    "activeWorkspace": {"id": 1, "name": "1"},
    "specialWorkspace": {"id": 0, "name": ""},
}]
lock = threading.Lock()

def serve_req():
    p = os.path.join(d, ".socket.sock")
    s = socket.socket(socket.AF_UNIX)
    s.bind(p)
    s.listen(64)
    while True:
        c, _ = s.accept()
        try:
            req = c.recv(65536).decode(errors="replace").strip()
            base = req.split("/")[-1] if "/" in req else req
            with lock:
                if base.startswith("monitors"):
                    out = json.dumps(mons)
                elif base.startswith("clients"):
                    out = json.dumps(wins)
                elif base.startswith(("workspaces", "layers", "devices", "binds")):
                    out = "[]"
                elif base.startswith(("activewindow", "activeworkspace", "version")):
                    out = "{}"
                else:
                    out = "ok"
            c.sendall(out.encode())
        except Exception as e:
            sys.stderr.write("fakehypr req: %r\n" % e)
        finally:
            c.close()

ears = []
def serve_ev():
    p = os.path.join(d, ".socket2.sock")
    s = socket.socket(socket.AF_UNIX)
    s.bind(p)
    s.listen(16)
    while True:
        c, _ = s.accept()
        ears.append(c)

def send(line):
    for c in list(ears):
        try:
            c.sendall((line + "\n").encode())
        except OSError:
            ears.remove(c)

threading.Thread(target=serve_req, daemon=True).start()
threading.Thread(target=serve_ev, daemon=True).start()
open(os.path.join(ctl, "ready"), "w").close()

while True:
    time.sleep(0.03)
    for name in sorted(os.listdir(ctl)):
        if name == "ready":
            continue
        os.unlink(os.path.join(ctl, name))
        with lock:
            if name == "single":
                # Keep only imv so rects length = 1
                wins[:] = [win("0xbbb2", "imv", "photo.png", 5003, 100, 100, 500, 300, focus=0)]
                ev = "closewindow>>aaa1"
            elif name == "move-same-len":
                # Move imv while keeping rects length = 1
                wins[:] = [win("0xbbb2", "imv", "photo.png", 5003, 460, 220, 420, 300, focus=0)]
                ev = "movewindowv2>>bbb2,1,1"
            elif name == "switch-ws2":
                # Switch monitor to empty workspace 2 (1 -> 0 rects)
                mons[0]["activeWorkspace"] = {"id": 2, "name": "2"}
                ev = "workspacev2>>2,2"
            elif name == "back-ws1-two":
                # Back to workspace 1 with two bars, one covering the tucked handle
                mons[0]["activeWorkspace"] = {"id": 1, "name": "1"}
                wins[:] = [
                    win("0xaaa1", "mpv", "top-video.mkv", 5002, 40, 0, 1200, 600, focus=1),
                    win("0xccc3", "vlc", "cover.mp4", 5004, 580, 0, 140, 120, focus=0),
                ]
                ev = "workspacev2>>1,1"
            elif name == "minimize-all":
                # Minimize both windows (2 -> 0 rects)
                for w in wins:
                    w["workspace"] = {"id": -98, "name": "special:minimized"}
                ev = "movewindowv2>>aaa1,-98,special:minimized"
            else:
                ev = ""
        if ev:
            send(ev)
"""


ENTRY_WINBARS_T0354 = r"""
import Quickshell
import Quickshell.Io
import QtQuick

ShellRoot {
    id: root
    WinBars { id: bars; screen: Quickshell.screens[0] }
    property int maskChanges: 0
    Connections {
        target: bars.mask
        function onChanged() { root.maskChanges++; }
    }
    Process { id: cmd }
    function tell(what) { cmd.running = false; cmd.command = ["@TOUCH@", "@CTL@/" + what]; cmd.running = true; }
    function maskRegions() {
        let out = [], regs = bars.mask ? bars.mask.regions : [];
        for (let i = 0; i < regs.length; i++) {
            const r = regs[i];
            out.push({ x: r.x, y: r.y, w: r.width, h: r.height });
        }
        return out;
    }
    function say(step) {
        console.log("T0354 " + JSON.stringify({
            step: step,
            bars: WinDeco.bars.map(function (b) {
                return { addr: b.address, cls: b.cls, x: b.x, y: b.y, w: b.w, h: b.h, tucked: b.tucked };
            }),
            inputRects: WinDeco.inputRects.map(function (r) {
                return { addr: r.address, x: r.x, y: r.y, w: r.w, h: r.h };
            }),
            regions: root.maskRegions(),
            maskChanges: root.maskChanges,
        }));
    }
    property int at: 0
    property var plan: [
        [2400, function () { root.say("initial"); root.tell("single"); }],
        [900,  function () { root.say("single"); root.tell("move-same-len"); }],
        [900,  function () { root.say("moved"); root.tell("switch-ws2"); }],
        [900,  function () { root.say("ws2-empty"); root.tell("back-ws1-two"); }],
        [900,  function () { root.say("covered-tucked"); root.tell("minimize-all"); }],
        [900,  function () { root.say("minimized-empty"); }],
        [150,  function () { Qt.quit(); }],
    ]
    Timer {
        id: tick
        interval: root.plan[0][0]; running: true
        onTriggered: {
            const fn = root.plan[root.at][1];
            root.at++;
            fn();
            if (root.at < root.plan.length) { tick.interval = root.plan[root.at][0]; tick.restart(); }
        }
    }
}
"""


ENTRY_PULLGLANCE_T0354 = r"""
import Quickshell
import QtQuick

ShellRoot {
    id: root
    PullGlance { id: pg }
    function snap(step) {
        const edgeWin = pg.edgeWindow;
        const sheetWin = pg.sheetWindow;
        const edgeItem = (edgeWin && edgeWin.mask) ? edgeWin.mask.item : null;
        console.log("T0354PG " + JSON.stringify({
            step: step,
            open: pg.open,
            t: Math.round(pg.t * 1000) / 1000,
            gripW: pg.gripW,
            stripW: pg.stripW,
            edgeW: edgeWin ? edgeWin.implicitWidth : -1,
            edgeMaskHasItem: !!edgeItem,
            edgeMaskW: edgeItem ? edgeItem.width : 0,
            edgeMaskH: edgeItem ? edgeItem.height : 0,
            sheetMaskHasItem: !!(sheetWin && sheetWin.mask && sheetWin.mask.item),
            sheetVisible: !!(sheetWin && sheetWin.visible),
        }));
    }
    property int at: 0
    property var plan: [
        [1200, function () { root.snap("closed"); Bus.pullDownOpen = true; }],
        [700,  function () { root.snap("open"); Bus.pullDownOpen = false; root.snap("closing-immediate"); }],
        [700,  function () { root.snap("closed-after"); }],
        [150,  function () { Qt.quit(); }],
    ]
    Timer {
        id: tick
        interval: root.plan[0][0]; running: true
        onTriggered: {
            const fn = root.plan[root.at][1];
            root.at++;
            fn();
            if (root.at < root.plan.length) { tick.interval = root.plan[root.at][0]; tick.restart(); }
        }
    }
}
"""


def run_sealed_qs(entry_qml, tag, hypr=False):
    cage, qs = real_tool("cage"), real_tool("qs")
    if not cage or not qs:
        return None, "missing %s" % ("cage" if not cage else "qs")
    work = pathlib.Path(tempfile.mkdtemp(prefix="t0354-"))
    fake = None
    try:
        tree = work / "tree"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        home, rt, ctl = work / "h", work / "r", work / "ctl"
        (home / ".config/nyxus").mkdir(parents=True)
        rt.mkdir(mode=0o700)
        ctl.mkdir()
        (home / ".config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5}), encoding="utf-8")
        (tree / "zz_t0354.qml").write_text(
            entry_qml.replace("@TOUCH@", shutil.which("touch") or "/usr/bin/touch").replace("@CTL@", str(ctl)),
            encoding="utf-8",
        )
        env = {
            "LANG": "C.UTF-8",
            "PATH": os.environ.get("PATH", "/usr/bin"),
            "HOME": str(home),
            "XDG_RUNTIME_DIR": str(rt),
            "PYTHONDONTWRITEBYTECODE": "1",
            "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0354-sys",
            "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0354-ses",
            "WLR_BACKENDS": "headless",
            "WLR_LIBINPUT_NO_DEVICES": "1",
            "WLR_RENDERER": "pixman",
            "QT_QPA_PLATFORM": "wayland",
        }
        if hypr:
            (work / "fakehypr.py").write_text(FAKEHYPR_T0354, encoding="utf-8")
            fake = subprocess.Popen(
                [sys.executable, "-I", "-B", str(work / "fakehypr.py"), str(rt), "t0354", str(ctl)],
                stderr=subprocess.PIPE,
                text=True,
            )
            for _ in range(100):
                if (ctl / "ready").exists():
                    break
                time.sleep(0.05)
            env["HYPRLAND_INSTANCE_SIGNATURE"] = "t0354"
        r = subprocess.run(
            ["timeout", "-k", "5", "45", cage, "--", qs, "-p", str(tree / "zz_t0354.qml")],
            env=env,
            capture_output=True,
            text=True,
        )
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        out = {}
        for m in re.finditer(r"%s (\{.*\})" % re.escape(tag), log):
            d = json.loads(m.group(1))
            out[d["step"]] = d
        errs = [
            line
            for line in log.splitlines()
            if re.search(
                r"(ReferenceError|TypeError|is not a type|is not defined|Cannot assign|Failed to load configuration|Unable to assign)",
                line,
            )
            and re.search(r"(WinBars|WinDeco|PullGlance|zz_t0354)\.qml", line)
        ]
        return out, "\n".join(errs[:5])
    finally:
        if fake:
            fake.kill()
            fake.wait()
            if fake.stderr:
                fake.stderr.close()
        shutil.rmtree(work, ignore_errors=True)


class TestSealedQuickshellRuntime(unittest.TestCase):
    """End-to-end runtime verification in headless cage + real Quickshell."""

    def test_winbars_and_windeco_live_mask_and_tucked_handle(self):
        data, err = run_sealed_qs(ENTRY_WINBARS_T0354, "T0354", hypr=True)
        if data is None:
            self.skipTest("sealed Quickshell unavailable: %s" % err)
        self.assertEqual(err, "", "QML runtime errors: %s" % err)
        for step in ("initial", "single", "moved", "ws2-empty", "covered-tucked", "minimized-empty"):
            self.assertIn(step, data, "missing step %s (got %s)" % (step, sorted(data)))

        # 1. Initial scene: Claude Desktop must NOT get a bar; mpv is tucked & narrowed; imv is full-width floating.
        init = data["initial"]
        bar_by = {b["addr"]: b for b in init["bars"]}
        self.assertNotIn("0xc1a0", bar_by, "Claude Desktop must not receive a WinDeco bar")
        self.assertIn("0xaaa1", bar_by)
        self.assertTrue(bar_by["0xaaa1"]["tucked"])
        self.assertIn("0xbbb2", bar_by)
        self.assertFalse(bar_by["0xbbb2"]["tucked"])

        rects_by = {}
        for r in init["inputRects"]:
            rects_by.setdefault(r["addr"], []).append(r)
        self.assertNotIn("0xc1a0", rects_by)
        # Tucked 1200px-wide window at x=40, y=0 -> centred 260x24 handle at x=510, y=0.
        self.assertEqual(len(rects_by["0xaaa1"]), 1)
        tucked_r = rects_by["0xaaa1"][0]
        self.assertEqual((tucked_r["x"], tucked_r["y"], tucked_r["w"], tucked_r["h"]), (510, 0, 260, 24))
        # Normal floating 500px-wide window at x=100, y=100 -> full 500x36 plate at x=100, y=58.
        self.assertEqual(len(rects_by["0xbbb2"]), 1)
        float_r = rects_by["0xbbb2"][0]
        self.assertEqual((float_r["x"], float_r["y"], float_r["w"], float_r["h"]), (100, 58, 500, 36))

        # 2. Same-length move: maskRoot.regions updates to new x=460, y=178, w=420 AND signals changed().
        single = data["single"]
        moved = data["moved"]
        self.assertEqual(len(single["regions"]), 1)
        self.assertEqual(single["regions"][0], {"x": 100, "y": 58, "w": 500, "h": 36})
        self.assertEqual(len(moved["regions"]), 1)
        self.assertEqual(moved["regions"][0], {"x": 460, "y": 178, "w": 420, "h": 36})
        self.assertGreater(moved["maskChanges"], single["maskChanges"], "same-length move must emit maskRoot.changed()")

        # 3. 1 -> 0 transition (workspace switch to empty ws 2): regions empty AND maskRoot.changed() fired!
        ws2 = data["ws2-empty"]
        self.assertEqual(ws2["bars"], [])
        self.assertEqual(ws2["inputRects"], [])
        self.assertEqual(ws2["regions"], [])
        self.assertGreater(ws2["maskChanges"], moved["maskChanges"], "1->0 removal must emit maskRoot.changed()")

        # 4. Covering window cuts through the tucked handle cleanly (510..770 minus 580..720 -> two pieces 510..580 and 720..770).
        cov = data["covered-tucked"]
        tucked_pieces = sorted(
            [(r["x"], r["y"], r["w"], r["h"]) for r in cov["inputRects"] if r["addr"] == "0xaaa1"]
        )
        self.assertEqual(tucked_pieces, [(510, 0, 70, 24), (720, 0, 50, 24)])

        # 5. 2 -> 0 transition (all minimized): regions empty AND maskRoot.changed() fired!
        mini = data["minimized-empty"]
        self.assertEqual(mini["bars"], [])
        self.assertEqual(mini["inputRects"], [])
        self.assertEqual(mini["regions"], [])
        self.assertGreater(mini["maskChanges"], cov["maskChanges"], "2->0 minimization must emit maskRoot.changed()")

    def test_pullglance_live_tight_edge_and_immediate_close_mask_clear(self):
        data, err = run_sealed_qs(ENTRY_PULLGLANCE_T0354, "T0354PG", hypr=False)
        if data is None:
            self.skipTest("sealed Quickshell unavailable: %s" % err)
        self.assertEqual(err, "", "QML runtime errors: %s" % err)
        for step in ("closed", "open", "closing-immediate", "closed-after"):
            self.assertIn(step, data, "missing step %s (got %s)" % (step, sorted(data)))

        closed = data["closed"]
        self.assertEqual(closed["gripW"], 64)
        self.assertEqual(closed["stripW"], 96)
        self.assertEqual(closed["edgeW"], 96)
        if closed["edgeMaskHasItem"]:
            self.assertEqual(closed["edgeMaskW"], 96)
            self.assertEqual(closed["edgeMaskH"], 2)
        self.assertFalse(closed["sheetMaskHasItem"], "closed PullGlance sheet must have empty input mask")

        opened = data["open"]
        self.assertTrue(opened["open"])
        self.assertTrue(opened["sheetMaskHasItem"], "open PullGlance sheet must take pointer input")
        self.assertFalse(opened["edgeMaskHasItem"], "edge strip mask must clear while PullGlance is open")

        closing = data["closing-immediate"]
        self.assertFalse(closing["open"])
        self.assertFalse(
            closing["sheetMaskHasItem"],
            "PullGlance sheet mask must clear immediately when closing (even while t=%.3f)" % closing["t"],
        )

        after = data["closed-after"]
        self.assertFalse(after["sheetMaskHasItem"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
