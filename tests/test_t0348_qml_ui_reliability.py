#!/usr/bin/env python3
"""T-0348 (TK-1210): QML UI reliability, focus, tooltip, toast, watcher & editor find/replace fixes.

Covers all 7 proposals:
  1. PRP-0587  quickshell/SetTooltip.qml         — `textFormat: Text.PlainText` on `id: kb` shortcut badge
  2. PRP-0168  quickshell/Files.qml              — F1/open sheet Tab->Down->Esc closes sheet; FocusRing on foot badges
  3. PRP-0180  quickshell/ShotHub.qml, Screenshot.qml — Trash AppSheet `onClosed` focus restoration (Cancel & Trash)
  4. PRP-0388  quickshell/Toasts.qml             — `_forgetEnded()` closes live server cards when ended/dismissed
  5. PRP-0055  quickshell/Toasts.qml, docs/dev/IPC.md, tests/test_ipc_calls_have_handlers.py — `toasts.system()` IPC
  6. PRP-0464  quickshell/PhotosLib.qml          — `setpriv --pdeathsig TERM` prevents orphaned `inotifywait`
  7. PRP-0290  quickshell/Editor.qml             — synchronous match refresh in `replaceOne()`/`replaceAll()` on stale text

Run: PYTHONDONTWRITEBYTECODE=1 python3 -B tests/test_t0348_qml_ui_reliability.py -v
"""
from __future__ import annotations

import fcntl
import json
import os
import pathlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import textwrap
import time
import unittest

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"


def real_bin(tool: str) -> str | None:
    """Resolve real binary past run-tests.sh TRIPWIRE stand-ins."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) + ["/usr/bin"]:
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK):
                with open(p, "rb") as fh:
                    if b"TRIPWIRE" not in fh.read(256):
                        return p
        except OSError:
            pass
    return None


def copy_qs_tree(dst: pathlib.Path) -> None:
    shutil.copytree(
        QS,
        dst,
        ignore=shutil.ignore_patterns(".git", ".claude", "*.bak*", "__pycache__", "archive", "tests"),
    )


def strip_comments(src: str) -> str:
    src = re.sub(r"/\*[\s\S]*?\*/", "", src)
    return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", ln) for ln in src.splitlines())


def run_cage_probe(
    tree: pathlib.Path,
    probe_name: str,
    probe_qml: str,
    home: pathlib.Path,
    *,
    with_dbus: bool = False,
    extra_env: dict[str, str] | None = None,
    timeout_s: int = 75,
) -> str:
    cage = real_bin("cage")
    qs = real_bin("qs") or real_bin("quickshell")
    if not cage or not qs:
        raise unittest.SkipTest("cage or qs is not installed")
    dbus_run = real_bin("dbus-run-session") if with_dbus else None
    if with_dbus and not dbus_run:
        raise unittest.SkipTest("dbus-run-session is not installed")

    probe = tree / probe_name
    probe.write_text(probe_qml, encoding="utf-8")
    run_dir = pathlib.Path(tempfile.mkdtemp(prefix="x348-", dir="/tmp"))
    run_dir.chmod(0o700)
    bus_dir = None
    try:
        env = {
            "LANG": "C.UTF-8",
            "QML_XHR_ALLOW_FILE_READ": "1",
            "PATH": os.environ.get("PATH", "/usr/bin"),
            "HOME": str(home),
            "XDG_CONFIG_HOME": str(home / ".config"),
            "XDG_STATE_HOME": str(home / ".local" / "state"),
            "XDG_RUNTIME_DIR": str(run_dir),
            "PYTHONDONTWRITEBYTECODE": "1",
            "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0348-sys-bus",
            "NYXUS_LOOK_SOCK": str(run_dir / "no-look.sock"),
            "NYXUS_LOOK_FILE": str(run_dir / "no-look" / "look"),
            "WLR_BACKENDS": "headless",
            "WLR_LIBINPUT_NO_DEVICES": "1",
            "WLR_RENDERER": "pixman",
            "NYXUS_LOOK": "ice",
            "QT_QPA_PLATFORM": "wayland",
        }
        if not with_dbus:
            env["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=/nonexistent/t0348-sess-bus"
        if extra_env:
            env.update(extra_env)

        cmd = ["timeout", "-k", "5", str(timeout_s), cage, "--", qs, "-p", str(probe)]
        if with_dbus:
            bus_dir = pathlib.Path(tempfile.mkdtemp(prefix="b348-", dir="/tmp"))
            bus_dir.chmod(0o700)
            bus_conf = bus_dir / "bus.conf"
            bus_conf.write_text(
                '<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" '
                '"http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">'
                f'<busconfig><type>session</type><listen>unix:dir={bus_dir}</listen><auth>EXTERNAL</auth>'
                '<policy context="default"><allow send_destination="*" eavesdrop="true"/>'
                '<allow eavesdrop="true"/><allow own="*"/></policy></busconfig>\n',
                encoding="utf-8",
            )
            cmd = [dbus_run, "--config-file", str(bus_conf), "--"] + cmd

        lockp = pathlib.Path(
            os.environ.get("NYX_APPS_LOCK")
            or os.environ.get("NYX_HEAVY_LOCK")
            or str(pathlib.Path.home() / ".nyx-test" / "apps.lock")
        )
        lockp.parent.mkdir(parents=True, exist_ok=True)
        with open(lockp, "w", encoding="utf-8") as lk:
            fcntl.flock(lk, fcntl.LOCK_EX)
            p = subprocess.run(cmd, env=env, capture_output=True, text=True, errors="replace")
        return re.sub(r"\x1b\[[0-9;]*m", "", p.stderr + "\n" + p.stdout)
    finally:
        shutil.rmtree(run_dir, ignore_errors=True)
        if bus_dir is not None:
            shutil.rmtree(bus_dir, ignore_errors=True)


def grab_json(log: str, tag: str) -> dict:
    marker = tag + "\u001f"
    for ln in log.splitlines():
        if marker in ln:
            return json.loads(ln.split(marker, 1)[1])
    raise AssertionError(f"Missing {tag} marker in Quickshell output:\n{log[-2000:]}")


def make_home(tmp: pathlib.Path, settings: dict | None = None) -> pathlib.Path:
    home = tmp / "home"
    for sub in (".config/nyxus", ".local/share", ".local/state/nyxus/editor", ".cache"):
        (home / sub).mkdir(parents=True, exist_ok=True)
    cfg = {"schema_version": 5, "look_set": "ice"}
    if settings:
        cfg.update(settings)
    (home / ".config/nyxus/settings.json").write_text(json.dumps(cfg), encoding="utf-8")
    return home


class TestPRP0587SetTooltipPlainText(unittest.TestCase):
    """PRP-0587: SetTooltip shortcut badge (`id: kb`) uses Text.PlainText."""

    def test_static_plaintext_on_both_text_items(self):
        src = (QS / "SetTooltip.qml").read_text(encoding="utf-8")
        self.assertRegex(
            src,
            r"Text\s*\{[^}]*textFormat\s*:\s*Text\.PlainText[^}]*text\s*:\s*tp\.text",
        )
        self.assertRegex(
            src,
            r"Text\s*\{[^}]*id\s*:\s*kb[^}]*textFormat\s*:\s*Text\.PlainText[^}]*text\s*:\s*tp\.kbd",
        )
        r = subprocess.run(
            [sys.executable, "-B", str(QS / "scripts" / "check-plaintext.py")],
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("findings: 0;", r.stdout)

    def test_live_settooltip_kb_renders_as_plaintext(self):
        tmp = pathlib.Path(tempfile.mkdtemp(prefix="t0348-tip-"))
        self.addCleanup(lambda: shutil.rmtree(tmp, ignore_errors=True))
        tree = tmp / "qs"
        copy_qs_tree(tree)
        # Non-mxBleed look (`rose`) makes the `id: kb` Text badge visible so we verify its live textFormat.
        home = make_home(tmp, settings={"look_set": "rose"})
        probe = textwrap.dedent(r"""
            import Quickshell
            import QtQuick
            ShellRoot {
                FloatingWindow {
                    id: w
                    visible: true; implicitWidth: 400; implicitHeight: 200
                    SetTooltip {
                        id: tip
                        text: "<b>Unsafe</b>"
                        kbd: "<b>Ctrl</b>+<img src=x>"
                    }
                    function walkTexts(it, out) {
                        if (!it) return out;
                        if (it.textFormat !== undefined && typeof it.text === "string" && it.text !== "")
                            out.push({ text: it.text, fmt: it.textFormat, plain: it.textFormat === Text.PlainText, vis: it.visible });
                        for (var i = 0; i < it.children.length; i++) w.walkTexts(it.children[i], out);
                        return out;
                    }
                    Timer {
                        interval: 350; running: true
                        onTriggered: {
                            try {
                                console.log("TIP\u001f" + JSON.stringify({ mxBleed: Theme.mxBleed, texts: w.walkTexts(tip, []) }));
                            } catch (e) {
                                console.log("TIP_ERR " + e);
                            }
                            Qt.quit();
                        }
                    }
                }
            }
        """)
        log = run_cage_probe(tree, "zz_t0348_tip.qml", probe, home, timeout_s=45)
        self.assertNotIn("TIP_ERR", log, log[-1200:])
        data = grab_json(log, "TIP")
        self.assertGreaterEqual(len(data["texts"]), 2, data)
        for item in data["texts"]:
            self.assertTrue(item["plain"], f"Expected Text.PlainText on {item}")
        texts = [t["text"] for t in data["texts"]]
        self.assertIn("<b>Unsafe</b>", texts)
        self.assertIn("<b>Ctrl</b>+<img src=x>", texts)


class TestPRP0168FilesSheetEscAndBadgeFocusRing(unittest.TestCase):
    """PRP-0168: Files F1/open sheet Tab->Down->Esc closes sheet & foot badges use FocusRing."""

    def test_static_files_shortcut_and_badge_focus_ring(self):
        src = strip_comments((QS / "Files.qml").read_text(encoding="utf-8"))
        self.assertRegex(
            src,
            r'Shortcut\s*\{[^}]*sequence\s*:\s*"Escape"[^}]*context\s*:\s*Qt\.WindowShortcut[^}]*'
            r"enabled\s*:\s*win\.visible\s*&&\s*win\.sheet\.length\s*>\s*0[^}]*onActivated\s*:\s*win\.closeSheet\(\)",
        )
        i = src.index("id: bdg")
        bdg = src[i : src.index("id: sumPill", i)]
        self.assertIn("FocusRing { anchors.fill: parent; radius: bdg.height / 2; active: bdg.activeFocus }", bdg)
        self.assertNotIn("gap:", bdg)
        self.assertIn("activeFocusOnTab: bdg.activeFocus || (!win.sheet.length && !win.previewPath.length)", bdg)

    def test_live_files_f1_tab_down_esc_and_badge_focus_ring(self):
        tmp = pathlib.Path(tempfile.mkdtemp(prefix="t0348-files-"))
        self.addCleanup(lambda: shutil.rmtree(tmp, ignore_errors=True))
        tree = tmp / "qs"
        copy_qs_tree(tree)
        home = make_home(tmp)
        (home / "alpha.txt").write_text("hello", encoding="utf-8")
        (home / "beta.py").write_text("print(1)\n", encoding="utf-8")
        (home / "gamma.md").write_text("# hi\n", encoding="utf-8")

        probe = textwrap.dedent(r"""
            import Quickshell
            import QtQuick
            ShellRoot {
                id: root
                Files { id: fw }
                property var ev: null
                function key(k) {
                    if (!root.ev) root.ev = Qt.createQmlObject("import QtTest; TestEvent { }", fw.contentItem);
                    root.ev.keyClick(k, 0, -1);
                }
                function findAll(it, pred, out) {
                    if (!it) return out;
                    if (pred(it)) out.push(it);
                    for (var i = 0; i < it.children.length; i++) findAll(it.children[i], pred, out);
                    return out;
                }
                property int step: 0
                Timer {
                    id: t; interval: 600; running: true
                    onTriggered: {
                        if (root.step === 0) {
                            Bus.filesOpen = true;
                            root.step = 1; t.interval = 1800; t.restart(); return;
                        }
                        if (root.step === 1) {
                            // 1) Foot strip badges: check FocusRing child tracks activeFocus
                            var badges = root.findAll(fw.contentItem, function (x) {
                                return x.Accessible && String(x.Accessible.name).indexOf("Select all ") === 0;
                            }, []);
                            var badgeOk = false, ringBefore = null, ringDuring = null, ringAfter = null;
                            if (badges.length > 0) {
                                var b = badges[0];
                                var rings = root.findAll(b, function (x) { return x.stroke === 1.5 && x.active !== undefined && x.cut !== undefined; }, []);
                                if (rings.length === 1) {
                                    ringBefore = rings[0].active;
                                    b.forceActiveFocus(Qt.TabFocusReason);
                                    ringDuring = rings[0].active;
                                    badgeOk = (ringBefore === false && ringDuring === true);
                                }
                            }
                            // 2) Open F1 shortcuts sheet
                            var body = root.findAll(fw.contentItem, function (x) { return typeof x.partKey === "function"; }, [])[0];
                            if (body) body.forceActiveFocus();
                            root.key(Qt.Key_F1);
                            console.log("FILES1\u001f" + JSON.stringify({
                                badgeCount: badges.length,
                                badgeOk: badgeOk,
                                ringBefore: ringBefore,
                                ringDuring: ringDuring,
                                sheetAfterF1: fw.sheet
                            }));
                            root.step = 2; t.interval = 350; t.restart(); return;
                        }
                        if (root.step === 2) {
                            // Press Tab -> Down -> Esc with F1 sheet open
                            root.key(Qt.Key_Tab);
                            root.key(Qt.Key_Down);
                            var beforeEsc = fw.sheet;
                            root.key(Qt.Key_Escape);
                            console.log("FILES2\u001f" + JSON.stringify({
                                beforeEsc: beforeEsc,
                                afterEsc: fw.sheet
                            }));
                            root.step = 3; t.interval = 350; t.restart(); return;
                        }
                        if (root.step === 3) {
                            // Reopen F1 sheet, force focus onto a background tabPart item (e.g. places in FiRail),
                            // press Down then Esc: Esc MUST still close the sheet rather than being swallowed by partKey!
                            fw.sheetTitle = "Keyboard shortcuts";
                            fw.sheet = "keys";
                            var place = root.findAll(fw.contentItem, function (x) { return x.tabPart === "places" && x.visible; }, [])[0];
                            if (place) place.forceActiveFocus();
                            root.key(Qt.Key_Down);
                            var midSheet = fw.sheet;
                            root.key(Qt.Key_Escape);
                            console.log("FILES3\u001f" + JSON.stringify({
                                hadPlace: !!place,
                                midSheet: midSheet,
                                afterPlaceEsc: fw.sheet
                            }));
                            Qt.quit();
                        }
                    }
                }
            }
        """)
        log = run_cage_probe(tree, "zz_t0348_files.qml", probe, home, timeout_s=60)
        f1 = grab_json(log, "FILES1")
        f2 = grab_json(log, "FILES2")
        f3 = grab_json(log, "FILES3")
        self.assertGreaterEqual(f1["badgeCount"], 1, f"Expected foot type badges: {f1}")
        self.assertTrue(f1["badgeOk"], f"Foot badge FocusRing did not track activeFocus: {f1}")
        self.assertEqual(f1["sheetAfterF1"], "keys", f1)
        self.assertEqual(f2["beforeEsc"], "keys", f2)
        self.assertEqual(f2["afterEsc"], "", f"Esc failed to close F1 sheet after Tab->Down: {f2}")
        self.assertTrue(f3["hadPlace"], f3)
        self.assertEqual(f3["midSheet"], "keys", f3)
        self.assertEqual(f3["afterPlaceEsc"], "", f"Esc swallowed by tabPart instead of closing sheet: {f3}")


class TestPRP0180ShotHubTrashSheetFocus(unittest.TestCase):
    """PRP-0180: ShotHub Trash AppSheet restores keyboard focus on Cancel and Move to Trash."""

    def test_static_shothub_onclosed_and_screenshot_wiring(self):
        hub_src = (QS / "ShotHub.qml").read_text(encoding="utf-8")
        shot_src = (QS / "Screenshot.qml").read_text(encoding="utf-8")
        self.assertIn("signal trashClosed()", hub_src)
        i = hub_src.index("AppSheet {")
        depth = 0
        j = hub_src.index("{", i)
        for k in range(j, len(hub_src)):
            depth += {"{": 1, "}": -1}.get(hub_src[k], 0)
            if depth == 0:
                sheet_block = hub_src[i : k + 1]
                break
        else:
            self.fail("Unclosed AppSheet block in ShotHub.qml")
        self.assertIn("id: trashSheet", sheet_block)
        self.assertIn("onClosed: { keyHost.forceActiveFocus(); hub.trashClosed(); }", sheet_block)
        self.assertIn("onTrashClosed: Qt.callLater(root.keysBack)", shot_src)
        self.assertNotIn("onAskTrashChanged:", shot_src)

    def test_live_trash_cancel_and_confirm_restore_keyboard(self):
        tmp = pathlib.Path(tempfile.mkdtemp(prefix="t0348-shot-"))
        self.addCleanup(lambda: shutil.rmtree(tmp, ignore_errors=True))
        tree = tmp / "qs"
        copy_qs_tree(tree)
        home = make_home(tmp)
        io_log = tmp / "io.log"
        # Stand-in screenshot-io.py returning 3 dummy shots and recording trash calls
        (tree / "screenshot-io.py").write_text(
            textwrap.dedent(f"""\
                #!/usr/bin/env python3
                import json, sys, time
                now = int(time.time())
                day = time.strftime("%Y-%m-%d", time.localtime(now))
                with open({json.dumps(str(io_log))}, "a") as fh:
                    fh.write(json.dumps(sys.argv[1:]) + "\\n")
                cmd = sys.argv[1] if len(sys.argv) > 1 else ""
                if cmd == "recents":
                    shots = [
                        {{"path": "/tmp/s1.png", "name": "s1.png", "w": 640, "h": 400, "bytes": 1200, "mtime": now - 10, "day": day}},
                        {{"path": "/tmp/s2.png", "name": "s2.png", "w": 640, "h": 400, "bytes": 1300, "mtime": now - 20, "day": day}},
                        {{"path": "/tmp/s3.png", "name": "s3.png", "w": 640, "h": 400, "bytes": 1400, "mtime": now - 30, "day": day}},
                    ]
                    print(json.dumps({{"ok": True, "shots": shots, "count": 3, "today": 3, "bytes": 3900, "dir": "/tmp"}}))
                else:
                    print(json.dumps({{"ok": True}}))
            """),
            encoding="utf-8",
        )
        (tree / "screenshot-io.py").chmod(0o755)

        probe = textwrap.dedent(r"""
            import Quickshell
            import QtQuick
            ShellRoot {
                id: root
                Screenshot { id: app }
                readonly property var hub: app.hubWindow
                property var ev: null
                function key(k, mods) {
                    if (!root.ev) root.ev = Qt.createQmlObject("import QtTest; TestEvent { }", hub.contentItem);
                    root.ev.keyClick(k, mods || 0, -1);
                }
                function findItem(it, pred) {
                    if (!it) return null;
                    if (pred(it)) return it;
                    for (var i = 0; i < it.children.length; i++) {
                        var hit = findItem(it.children[i], pred);
                        if (hit) return hit;
                    }
                    return null;
                }
                property int step: 0
                Timer {
                    id: t; interval: 500; running: true
                    onTriggered: {
                        if (root.step === 0) {
                            Bus.screenshotOpen = true;
                            root.step = 1; t.interval = 1400; t.restart(); return;
                        }
                        if (root.step === 1) {
                            // Part A: Recents page -> Delete -> Cancel (Esc) -> Right arrow moves selection
                            hub.page = "recents";
                            hub.selPath = "/tmp/s1.png";
                            hub.takeKeys();
                            root.key(Qt.Key_Delete);
                            root.step = 2; t.interval = 450; t.restart(); return;
                        }
                        if (root.step === 2) {
                            var askedA = hub.askTrash;
                            root.key(Qt.Key_Escape);
                            root.step = 3; t.interval = 350; t.restart();
                            root._askedA = askedA; return;
                        }
                        if (root.step === 3) {
                            root.key(Qt.Key_Right);
                            console.log("SHOT_A\u001f" + JSON.stringify({
                                asked: root._askedA,
                                askTrash: hub.askTrash,
                                selAfterRight: hub.selPath
                            }));
                            // Part B: Delete -> Tab, Tab, Enter (arm), Enter (confirm Move to Trash) -> Ctrl+1 switches to Capture
                            root.key(Qt.Key_Delete);
                            root.step = 4; t.interval = 450; t.restart(); return;
                        }
                        if (root.step === 4) {
                            root._askedB = hub.askTrash;
                            root.key(Qt.Key_Tab);
                            root.key(Qt.Key_Tab);
                            root.key(Qt.Key_Return);
                            root.key(Qt.Key_Return);
                            root.step = 5; t.interval = 450; t.restart(); return;
                        }
                        if (root.step === 5) {
                            root.key(Qt.Key_1, Qt.ControlModifier);
                            console.log("SHOT_B\u001f" + JSON.stringify({
                                asked: root._askedB,
                                askTrash: hub.askTrash,
                                pageAfterCtrl1: hub.page
                            }));
                            // Part C: CaptureDeck strip focus -> Delete -> Cancel -> focus returns to strip and Right increments strip.at
                            var strip = root.findItem(hub.contentItem, function (x) { return x.across !== undefined && x.at !== undefined && x.newest !== undefined; });
                            root._strip = strip;
                            if (strip) {
                                strip.at = 0;
                                strip.forceActiveFocus(Qt.TabFocusReason);
                                root.key(Qt.Key_Delete);
                            }
                            root.step = 6; t.interval = 450; t.restart(); return;
                        }
                        if (root.step === 6) {
                            root._askedC = hub.askTrash;
                            root._askerWasStrip = (app.asker === root._strip);
                            root.key(Qt.Key_Escape);
                            root.step = 7; t.interval = 350; t.restart(); return;
                        }
                        if (root.step === 7) {
                            var focusedBack = !!(root._strip && root._strip.activeFocus);
                            root.key(Qt.Key_Right);
                            console.log("SHOT_C\u001f" + JSON.stringify({
                                hadStrip: !!root._strip,
                                asked: root._askedC,
                                askerWasStrip: root._askerWasStrip,
                                focusedBack: focusedBack,
                                stripAtAfterRight: root._strip ? root._strip.at : -1
                            }));
                            Qt.quit();
                        }
                    }
                }
                property string _askedA: ""
                property string _askedB: ""
                property string _askedC: ""
                property bool _askerWasStrip: false
                property var _strip: null
            }
        """)
        log = run_cage_probe(tree, "zz_t0348_shot.qml", probe, home, timeout_s=60)
        a = grab_json(log, "SHOT_A")
        b = grab_json(log, "SHOT_B")
        c = grab_json(log, "SHOT_C")
        self.assertEqual(a["asked"], "/tmp/s1.png", a)
        self.assertEqual(a["askTrash"], "", a)
        self.assertEqual(a["selAfterRight"], "/tmp/s2.png", f"Keyboard dead after Trash Cancel: {a}")
        self.assertEqual(b["asked"], "/tmp/s2.png", b)
        self.assertEqual(b["askTrash"], "", b)
        self.assertEqual(b["pageAfterCtrl1"], "capture", f"Keyboard dead after Move to Trash: {b}")
        self.assertTrue(c["hadStrip"] and c["askerWasStrip"], c)
        self.assertEqual(c["asked"], "/tmp/s1.png", c)
        self.assertTrue(c["focusedBack"], f"CaptureDeck strip did not regain focus: {c}")
        self.assertEqual(c["stripAtAfterRight"], 1, f"Strip keyboard dead after Cancel: {c}")
        calls = [json.loads(ln) for ln in io_log.read_text(encoding="utf-8").splitlines()]
        self.assertIn(["trash", "/tmp/s2.png"], calls)


class TestPRP0388And0055ToastsLive(unittest.TestCase):
    """PRP-0388 (_forgetEnded closes live server cards) & PRP-0055 (toasts.system IPC)."""

    def test_static_ipc_docs_and_handler_ratchet(self):
        r1 = subprocess.run(
            [sys.executable, "-B", str(REPO / "scripts" / "check-ipc-doc.py")],
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(r1.returncode, 0, r1.stdout + r1.stderr)
        r2 = subprocess.run(
            [sys.executable, "-B", str(REPO / "tests" / "test_ipc_calls_have_handlers.py")],
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(r2.returncode, 0, r2.stdout + r2.stderr)

    def test_live_toasts_system_ipc_and_forget_ended_live_cards(self):
        gdbus = real_bin("gdbus")
        qs = real_bin("qs") or real_bin("quickshell")
        if not gdbus or not qs:
            self.skipTest("gdbus or qs is not installed")
        tmp = pathlib.Path(tempfile.mkdtemp(prefix="t0348-toasts-"))
        self.addCleanup(lambda: shutil.rmtree(tmp, ignore_errors=True))
        tree = tmp / "qs"
        copy_qs_tree(tree)
        home = make_home(tmp, settings={"toast_seconds": 30})
        entry_path = tree / "zz_t0348_toasts.qml"

        probe = textwrap.dedent(f"""
            import Quickshell
            import Quickshell.Io
            import QtQuick
            ShellRoot {{
                id: root
                Bar {{ screen: Quickshell.screens[0] }}
                Toasts {{ id: toasts }}
                function liveCards(pile) {{
                    var out = [];
                    for (var i = 0; i < pile.count; i++) {{
                        if (pile.goneAt(i)) continue;
                        var c = pile.cardAt(i);
                        if (c) out.push({{ summary: c.summary, body: c.body, appName: c.appName, urgency: c.urgency, acts: c.actions.length }});
                    }}
                    return out;
                }}
                Process {{ id: tool }}
                Process {{
                    id: ipcProc
                    stdout: StdioCollector {{
                        onStreamFinished: root.ipcOut = String(this.text).trim()
                    }}
                }}
                property string ipcOut: ""
                function notify(summary, body, actions, hints) {{
                    tool.command = [{json.dumps(gdbus)}, "call", "--session", "--dest", "org.freedesktop.Notifications",
                                    "--object-path", "/org/freedesktop/Notifications",
                                    "--method", "org.freedesktop.Notifications.Notify",
                                    "Tester", "0", "", summary, body, actions || "[]", hints || "{{}}", "60000"];
                    tool.running = true;
                }}
                function closeNotif(id) {{
                    tool.command = [{json.dumps(gdbus)}, "call", "--session", "--dest", "org.freedesktop.Notifications",
                                    "--object-path", "/org/freedesktop/Notifications",
                                    "--method", "org.freedesktop.Notifications.CloseNotification", String(id)];
                    tool.running = true;
                }}
                property int step: 0
                Timer {{
                    id: t; interval: 1800; running: true
                    onTriggered: {{
                        if (root.step === 0) {{
                            // PRP-0055: call real `qs -p ... ipc call toasts system`
                            ipcProc.command = [{json.dumps(qs)}, "-p", {json.dumps(str(entry_path))}, "ipc", "call",
                                               "toasts", "system", "Desktop started from a safe copy", "Fallback body text"];
                            ipcProc.running = true;
                            root.step = 1; t.interval = 1200; t.restart(); return;
                        }}
                        if (root.step === 1) {{
                            console.log("SYS_IPC\u001f" + JSON.stringify({{
                                out: root.ipcOut,
                                corner: root.liveCards(toasts.cornerPile),
                                awayCount: Object.keys(toasts._away).length
                            }}));
                            // PRP-0388 Case 1: send server notif #1 with action buttons while _away is EMPTY
                            root.notify("Offer", "Accept file?", "['ok', 'Accept', 'no', 'Decline']");
                            root.step = 2; t.interval = 1000; t.restart(); return;
                        }}
                        if (root.step === 2) {{
                            root._beforeClose = root.liveCards(toasts.heroPile);
                            root._awayBeforeClose = Object.keys(toasts._away).length;
                            root.closeNotif(1);
                            root.step = 3; t.interval = 800; t.restart(); return;
                        }}
                        if (root.step === 3) {{
                            console.log("CLOSE_NOTIF\u001f" + JSON.stringify({{
                                before: root._beforeClose,
                                awayBefore: root._awayBeforeClose,
                                afterHero: root.liveCards(toasts.heroPile),
                                cornerStillUp: root.liveCards(toasts.cornerPile),
                                awayAfter: Object.keys(toasts._away).length
                            }}));
                            // PRP-0388 Case 2: send server notif #2 with buttons, then dismiss it in inbox (n.dismiss())
                            root.notify("InboxItem", "Dismiss me from inbox", "['open', 'Open']");
                            root.step = 4; t.interval = 1000; t.restart(); return;
                        }}
                        if (root.step === 4) {{
                            root._beforeInbox = root.liveCards(toasts.heroPile);
                            var vals = Sys.notifications.values;
                            for (var i = 0; i < vals.length; i++) {{
                                if (vals[i] && vals[i].summary === "InboxItem") {{ vals[i].dismiss(); break; }}
                            }}
                            root.step = 5; t.interval = 800; t.restart(); return;
                        }}
                        if (root.step === 5) {{
                            console.log("INBOX_DISMISS\u001f" + JSON.stringify({{
                                before: root._beforeInbox,
                                afterHero: root.liveCards(toasts.heroPile)
                            }}));
                            // PRP-0388 Case 3: urgent server notif #3 ended via CloseNotification clears live card AND Prefs.stageAlarm
                            root.notify("CriticalAlert", "Urgent problem", "[]", "{{'urgency': <byte 2>}}");
                            root.step = 6; t.interval = 1000; t.restart(); return;
                        }}
                        if (root.step === 6) {{
                            root._urgentBefore = root.liveCards(toasts.cornerPile);
                            root._alarmBefore = Prefs.stageAlarm !== null;
                            root.closeNotif(3);
                            root.step = 7; t.interval = 800; t.restart(); return;
                        }}
                        if (root.step === 7) {{
                            console.log("URGENT_CLOSE\u001f" + JSON.stringify({{
                                beforeCorner: root._urgentBefore,
                                alarmBefore: root._alarmBefore,
                                afterCorner: root.liveCards(toasts.cornerPile),
                                alarmAfter: Prefs.stageAlarm !== null
                            }}));
                            Qt.quit();
                        }}
                    }}
                }}
                property var _beforeClose: []
                property int _awayBeforeClose: -1
                property var _beforeInbox: []
                property var _urgentBefore: []
                property bool _alarmBefore: false
            }}
        """)
        log = run_cage_probe(tree, entry_path.name, probe, home, with_dbus=True, timeout_s=75)
        sys_ipc = grab_json(log, "SYS_IPC")
        close_n = grab_json(log, "CLOSE_NOTIF")
        inbox_d = grab_json(log, "INBOX_DISMISS")
        urgent_c = grab_json(log, "URGENT_CLOSE")

        self.assertEqual(sys_ipc["out"], "pushed", f"toasts.system did not return 'pushed': {sys_ipc}")
        self.assertEqual(len(sys_ipc["corner"]), 1, sys_ipc)
        self.assertEqual(sys_ipc["corner"][0]["summary"], "Desktop started from a safe copy")
        self.assertEqual(sys_ipc["corner"][0]["body"], "Fallback body text")
        self.assertEqual(sys_ipc["corner"][0]["appName"], "Nyxus")
        self.assertEqual(sys_ipc["corner"][0]["urgency"], "normal")

        self.assertEqual(close_n["awayBefore"], 0, "Expected _away empty before CloseNotification")
        self.assertEqual(len(close_n["before"]), 1, close_n)
        self.assertEqual(close_n["before"][0]["acts"], 2, close_n)
        self.assertEqual(close_n["afterHero"], [], f"Live hero card survived CloseNotification: {close_n}")
        self.assertEqual(close_n["awayAfter"], 0, f"_away should not retain ended 'over' id: {close_n}")
        self.assertEqual(len(close_n["cornerStillUp"]), 1, "Non-server system card should remain untouched")

        self.assertEqual(len(inbox_d["before"]), 1, inbox_d)
        self.assertEqual(inbox_d["afterHero"], [], f"Live hero card survived inbox dismiss(): {inbox_d}")

        self.assertTrue(urgent_c["alarmBefore"], urgent_c)
        self.assertTrue(any(c["summary"] == "CriticalAlert" for c in urgent_c["beforeCorner"]), urgent_c)
        self.assertFalse(any(c["summary"] == "CriticalAlert" for c in urgent_c["afterCorner"]), urgent_c)
        self.assertFalse(urgent_c["alarmAfter"], f"Prefs.stageAlarm stayed set after CloseNotification: {urgent_c}")


class TestPRP0464PhotosWatcherPdeathsig(unittest.TestCase):
    """PRP-0464: PhotosLib inotifywait uses `setpriv --pdeathsig TERM` so child dies with parent."""

    def test_static_command_and_ship_drift(self):
        src = (QS / "PhotosLib.qml").read_text(encoding="utf-8")
        self.assertIn(
            'watcher.command = ["setpriv", "--pdeathsig", "TERM", "nice", "-n", "19", "inotifywait",',
            src,
        )
        r = subprocess.run(
            [sys.executable, "-B", str(REPO / "scripts" / "check-ship-drift.py"), "--root", str(REPO)],
            capture_output=True,
            text=True,
            timeout=60,
        )
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def _proc_state(self, pid: int) -> str | None:
        """Return single-letter Linux /proc/<pid>/status State (e.g. 'S', 'Z'), or None if gone."""
        try:
            for ln in pathlib.Path(f"/proc/{pid}/status").read_text(encoding="utf-8").splitlines():
                if ln.startswith("State:"):
                    return ln.split()[1]
        except OSError:
            return None
        return None

    def test_parent_sigterm_and_sigkill_terminate_inotifywait_child(self):
        setpriv = real_bin("setpriv")
        inotifywait = real_bin("inotifywait")
        if not setpriv or not inotifywait:
            self.skipTest("setpriv or inotifywait not installed")
        watch_dir = pathlib.Path(tempfile.mkdtemp(prefix="t0348-watch-"))
        self.addCleanup(lambda: shutil.rmtree(watch_dir, ignore_errors=True))

        for sig in (signal.SIGTERM, signal.SIGKILL):
            with self.subTest(parent_signal=sig.name):
                parent_code = textwrap.dedent(f"""\
                    import subprocess, time
                    p = subprocess.Popen(
                        [{json.dumps(setpriv)}, "--pdeathsig", "TERM", "nice", "-n", "19",
                         {json.dumps(inotifywait)}, "-m", "-r", "-q",
                         "-e", "create,close_write,moved_to,moved_from,delete",
                         "--format", "%e|%w%f", {json.dumps(str(watch_dir))}],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                    )
                    print(p.pid, flush=True)
                    time.sleep(60)
                """)
                parent = subprocess.Popen(
                    [sys.executable, "-c", parent_code],
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    text=True,
                )
                child_pid = None
                try:
                    assert parent.stdout is not None
                    line = parent.stdout.readline().strip()
                    self.assertTrue(line.isdigit(), f"Did not get child PID: {line!r}")
                    child_pid = int(line)
                    # Wait until exec chain reaches `inotifywait`
                    deadline = time.monotonic() + 3.0
                    comm = ""
                    while time.monotonic() < deadline:
                        try:
                            comm = pathlib.Path(f"/proc/{child_pid}/comm").read_text(encoding="utf-8").strip()
                            if comm == "inotifywait":
                                break
                        except OSError:
                            break
                        time.sleep(0.02)
                    self.assertEqual(comm, "inotifywait", f"Expected child to exec inotifywait, got {comm!r}")
                    self.assertNotEqual(self._proc_state(child_pid), "Z")

                    # Terminate parent directly (simulating parent crash/exit without manually killing child)
                    parent.send_signal(sig)
                    parent.wait(timeout=5)

                    # Child MUST terminate from PR_SET_PDEATHSIG(SIGTERM) (either reaped/gone or zombie 'Z')
                    terminated = False
                    deadline = time.monotonic() + 3.0
                    while time.monotonic() < deadline:
                        st = self._proc_state(child_pid)
                        if st is None or st == "Z":
                            terminated = True
                            break
                        time.sleep(0.02)
                    self.assertTrue(terminated, f"inotifywait PID {child_pid} still alive ({self._proc_state(child_pid)}) after parent {sig.name}")
                finally:
                    if parent.poll() is None:
                        parent.kill()
                        parent.wait(timeout=5)
                    if parent.stdout is not None:
                        parent.stdout.close()
                    if parent.stderr is not None:
                        parent.stderr.close()
                    if child_pid is not None:
                        try:
                            os.kill(child_pid, signal.SIGKILL)
                        except ProcessLookupError:
                            pass


class TestPRP0290EditorImmediateReplace(unittest.TestCase):
    """PRP-0290: Editor replaceOne/replaceAll never operate on stale offsets during 200ms findRefresh window."""

    def _run_editor_js(self, steps: str, text: str = "hello foo world foo", query: str = "foo", rep: str = "BAR") -> dict:
        node = real_bin("node")
        if not node:
            self.skipTest("node is not installed")
        ed = (QS / "Editor.qml").read_text(encoding="utf-8")
        a1 = ed.index("    function findRe()")
        b1 = ed.index("    // F15: plain text", a1)
        a2 = ed.index("    function runFind(")
        b2 = ed.index("    function openFind(", a2)
        fns = ed[a1:b1] + ed[a2:b2]
        names = re.findall(r"^    function (\w+)\(", fns, re.M)
        js = (
            "function qsTr(s) { return s; }\n"
            "String.prototype.arg = function (v) { return this.replace(/%\\d/, v); };\n"
            f"var doc = {json.dumps(text)}, sel = [0, 0];\n"
            "var pane = { readOnly: false, text: function () { return doc; }, part: function (a, b) { return doc.substring(a, b); },\n"
            "  caret: function () { return sel[1]; }, selStart: function () { return sel[0]; }, selEnd: function () { return sel[1]; },\n"
            "  paintMatches: function () {}, selectRange: function (a, b) { sel = [a, b]; },\n"
            "  replaceRange: function (a, b, s) { doc = doc.slice(0, a) + s + doc.slice(b); sel = [a, a + s.length]; },\n"
            "  insertAt: function (p, s) { doc = doc.slice(0, p) + s + doc.slice(p); sel = [p + s.length, p + s.length]; } };\n"
            f"var win = {{ cur: pane, matches: [], matchAt: -1, findSeq: 0, findTab: null, findText: '', findSpec: '',\n"
            f"  findError: '', findCase: true, findWord: false, findRegex: false, findQuery: {json.dumps(query)},\n"
            f"  replaceText: {json.dumps(rep)}, said: '', say: function (t) {{ win.said = t; }} }};\n"
            "var finder = { ask: function () { throw new Error('unexpected worker in plain mode'); } };\n"
            + fns
            + "".join(f"win.{n} = {n};\n" for n in names)
            + "win.runFind(true);\n"
            + steps
            + "\nconsole.log(JSON.stringify({ doc: doc, sel: sel, matches: win.matches, matchAt: win.matchAt, said: win.said }));\n"
        )
        r = subprocess.run([node, "-e", js], capture_output=True, text=True, timeout=20)
        self.assertEqual((r.returncode, r.stderr), (0, ""), r.stderr)
        return json.loads(r.stdout)

    def test_plain_immediate_replace_one_and_all_recompute_stale_offsets(self):
        # 1. Insert prefix BEFORE matched word (without calling runFind!) then immediately replaceOne()
        r1 = self._run_editor_js("pane.insertAt(0, 'PREFIX '); win.replaceOne();")
        self.assertEqual(r1["doc"], "PREFIX hello BAR world foo")
        self.assertEqual(r1["sel"], [23, 26], "should advance to second 'foo' at fresh offset")

        # 2. Insert prefix BEFORE matches then immediately replaceAll()
        r2 = self._run_editor_js("pane.insertAt(0, 'PREFIX '); win.replaceAll();")
        self.assertEqual(r2["doc"], "PREFIX hello BAR world BAR")

        # 3. Delete all matches then immediately replaceOne(): no stale-offset corruption
        r3 = self._run_editor_js("doc = 'nothing here'; sel = [0, 0]; win.replaceOne();")
        self.assertEqual(r3["doc"], "nothing here")
        self.assertEqual(r3["matches"], [])

        # 4. Change findQuery without waiting for findLive debounce, then replaceAll()
        r4 = self._run_editor_js("win.findQuery = 'world'; win.replaceAll();")
        self.assertEqual(r4["doc"], "hello foo BAR foo")

    def test_live_editor_type_then_immediate_replace_and_undo(self):
        tmp = pathlib.Path(tempfile.mkdtemp(prefix="t0348-ed-"))
        self.addCleanup(lambda: shutil.rmtree(tmp, ignore_errors=True))
        tree = tmp / "qs"
        copy_qs_tree(tree)
        home = make_home(tmp)
        doc = tmp / "sample.txt"
        doc.write_bytes("hello\u00a0foo world foo".encode("utf-8"))

        probe = textwrap.dedent(f"""
            import Quickshell
            import QtQuick
            ShellRoot {{
                Scope {{
                    id: w
                    property int at: -1
                    Loader {{ id: ld }}
                    property var steps: [
                        [2000, function () {{ Bus.editorOpen = true; ld.item.firstOpen(); }}],
                        [2000, function () {{ ld.item.openPath({json.dumps(str(doc))}); }}],
                        [800, function () {{
                            var ed = ld.item, c = ed.cur;
                            ed.openFind(true);
                            ed.findQuery = "foo";
                            ed.replaceText = "BAR";
                            ed.runFind(true);
                            var beforeEdit = {{ text: c.text(), matches: ed.matches.slice(), matchAt: ed.matchAt }};
                            // Synchronously type BEFORE the first match (within the 200 ms findRefresh window!)
                            // and IMMEDIATELY call replaceOne() in the exact same turn.
                            c.selectRange(0, 0);
                            c.insertAtCaret("PREFIX ");
                            ed.replaceOne();
                            var afterOne = c.text();
                            // Synchronously insert again and IMMEDIATELY call replaceAll() in the exact same turn.
                            c.selectRange(0, 0);
                            c.insertAtCaret("TOP ");
                            ed.replaceAll();
                            var afterAll = c.text();
                            // Undo last replaceAll (replaceRange uses cutOut + put) and confirm T-0342 NBSP preservation
                            c.undo();
                            c.undo();
                            var afterUndo = c.text();
                            console.log("EDITOR\u001f" + JSON.stringify({{
                                beforeEdit: beforeEdit,
                                afterOne: afterOne,
                                afterAll: afterAll,
                                afterUndo: afterUndo
                            }}));
                        }}]
                    ]
                    Timer {{
                        id: t; interval: 800; running: true
                        onTriggered: {{
                            if (w.at < 0) {{
                                if (ld.status === Loader.Null) ld.setSource(Qt.resolvedUrl("Editor.qml"));
                                if (ld.status === Loader.Error) {{ console.log("LOADFAIL"); Qt.quit(); return; }}
                                if (ld.status !== Loader.Ready) {{ t.restart(); return; }}
                                w.at = 0;
                            }}
                            if (w.at >= w.steps.length) {{ Qt.quit(); return; }}
                            var s = w.steps[w.at++];
                            try {{ s[1](); }} catch (e) {{ console.log("STEPERR " + e); }}
                            t.interval = s[0]; t.restart();
                        }}
                    }}
                }}
            }}
        """)
        log = run_cage_probe(tree, "zz_t0348_ed.qml", probe, home, timeout_s=60)
        self.assertNotIn("LOADFAIL", log, log[-1200:])
        self.assertNotIn("STEPERR", log, log[-1200:])
        data = grab_json(log, "EDITOR")
        self.assertEqual(data["beforeEdit"]["matches"], [[6, 9], [16, 19]], data)
        self.assertEqual(data["afterOne"], "PREFIX hello\u00a0BAR world foo", data)
        self.assertEqual(data["afterAll"], "TOP PREFIX hello\u00a0BAR world BAR", data)
        self.assertEqual(data["afterUndo"], "TOP PREFIX hello\u00a0BAR world foo", data)


if __name__ == "__main__":
    unittest.main()
