#!/usr/bin/env python3
"""T-0340 (PRP-0184): nyxus-shieldd guardian UI in Settings > Security and Ctrl+Alt+Del SecurityScreen.

Verifies:
  1. Static contract on SetPageSecurity.qml and SecurityScreen.qml:
     - argv-only `nyxus-shieldd` invocations (`status --json`, `allow --event <id>`, `ack <id>`)
     - zero `sh -c` / shell interpolation, zero `sudo` / `pkexec` on guardian actions
     - `Text.PlainText` on every guardian/alert text element (prevents HTML/QML markup injection)
     - `readRound` stale-response guard and double-click / concurrent action lock
     - Spanish and French translations present for every new qsTr string
  2. Real offscreen Quickshell UI tests (headless cage + qs, stateful stub `nyxus-shieldd` on PATH):
     - Case 1: Guardian running with 2 open alerts in SetPageSecurity.qml -> renders headline,
       watcher state, both alerts (title, literal plain-text body, recommended fix steps);
       triggering `This is mine` invokes `allow --event <id1>` and refreshes list;
       triggering `Seen` invokes `ack <id2>` and refreshes list to 0 open alerts ("Nothing new").
     - Case 1b: Failed `ack` action reports stderr honestly without leaving busy state stuck.
     - Case 2: Guardian stopped (`daemon.running: false`) and guardian unavailable (exit 127) ->
       shows honest "The guardian is not running" (never fake "No open alerts" / "Nothing new").
     - Case 3: SecurityScreen.qml (Ctrl+Alt+Del) -> shows concise guardian headline both with
       open alerts and when stopped, while preserving `nyxus-shield` score and Lock/Log out/Cancel.

Run: PYTHONDONTWRITEBYTECODE=1 python3 -B -m unittest -v tests/test_t0340_shield_ui.py
"""
import fcntl
import json
import os
import pathlib
import re
import shutil
import subprocess
import tempfile
import textwrap
import unittest

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
SET_SEC = QS / "SetPageSecurity.qml"
SCR_SEC = QS / "SecurityScreen.qml"


def strip_comments(src: str) -> str:
    src = re.sub(r"/\*[\s\S]*?\*/", "", src)
    return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", ln) for ln in src.splitlines())


def real_bin(tool: str) -> str | None:
    """Resolve real binary past run-tests.sh TRIPWIRE stand-ins."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK):
                with open(p, "rb") as fh:
                    if b"TRIPWIRE" not in fh.read(256):
                        return p
        except OSError:
            pass
    return None


def windowed_security_screen(text: str) -> str:
    """Convert SecurityScreen PanelWindow to FloatingWindow in a temp copy for headless cage."""
    text = re.sub(r"\n\s*mask: Region \{.*\}(?=\n)", "", text)
    text = re.sub(r"\n\s*WlrLayershell\.\w+:.*", "", text)
    text = re.sub(r"\n\s*exclusionMode:.*", "", text)
    text = re.sub(r"\n\s*anchors \{ top: true;.*\}", "", text)
    return text.replace("PanelWindow {", "FloatingWindow {\n    implicitWidth: 1400; implicitHeight: 900", 1)


FAKE_SHIELDD = textwrap.dedent(r"""#!/usr/bin/env python3
import json, os, sys

state_path = os.environ["T0340_STATE"]
calls_path = os.environ["T0340_CALLS"]
fail_ack = os.environ.get("T0340_FAIL_ACK", "")

with open(calls_path, "a", encoding="utf-8") as f:
    f.write(json.dumps(sys.argv[1:]) + "\n")

args = sys.argv[1:]
if not args:
    sys.exit(2)

with open(state_path, encoding="utf-8") as f:
    st = json.load(f)

def recompute(d):
    alerts = d.get("alerts", [])
    d["counts"] = {
        "open": len(alerts),
        "critical": sum(1 for a in alerts if a.get("severity") == "critical"),
        "warning": sum(1 for a in alerts if a.get("severity") == "warning"),
        "notice": sum(1 for a in alerts if a.get("severity") == "notice"),
    }
    running = bool(d.get("daemon", {}).get("running"))
    if alerts:
        n = len(alerts)
        d["headline"] = f"{n} {'thing' if n == 1 else 'things'} to look at"
    else:
        d["headline"] = "Nothing new" if running else "Nothing new at the last look"
    for k, w in d.get("watchers", {}).items():
        w["open"] = sum(1 for a in alerts if a.get("kind") == k)

if args[0] in ("status", "--status"):
    recompute(st)
    print(json.dumps(st))
    sys.exit(0)

if args[0] in ("allow", "--allow"):
    if len(args) >= 3 and args[1] == "--event":
        eid = args[2]
        before = len(st.get("alerts", []))
        st["alerts"] = [a for a in st.get("alerts", []) if a.get("id") != eid]
        if len(st["alerts"]) == before:
            print(f"nyxus-shieldd: there is no event {eid}", file=sys.stderr)
            sys.exit(1)
        recompute(st)
        with open(state_path, "w", encoding="utf-8") as f:
            json.dump(st, f)
        print(f"Allowed: {eid}")
        sys.exit(0)
    print("nyxus-shieldd: bad allow args", file=sys.stderr)
    sys.exit(2)

if args[0] in ("ack", "--ack"):
    if fail_ack:
        print(f"nyxus-shieldd: {fail_ack}", file=sys.stderr)
        sys.exit(1)
    if len(args) >= 2:
        eid = args[1]
        before = len(st.get("alerts", []))
        st["alerts"] = [a for a in st.get("alerts", []) if a.get("id") != eid]
        if len(st["alerts"]) == before:
            print(f"nyxus-shieldd: there is no open alert {eid}", file=sys.stderr)
            sys.exit(1)
        recompute(st)
        with open(state_path, "w", encoding="utf-8") as f:
            json.dump(st, f)
        print("Closed 1 alert. Nothing was allowed.")
        sys.exit(0)
    sys.exit(2)

sys.exit(2)
""")

SAMPLE_SHIELD = {
    "schema": 1,
    "score": 88,
    "grade": "B",
    "headline": "Look at: Encrypted DNS",
    "counts": {"HARDENED": 11, "WARN": 1, "EXPOSED": 0},
    "layers": [
        {"id": lid, "title": lid.title(), "glyph": "shield", "status": "WARN" if lid == "dns" else "HARDENED",
         "summary": "Summary " + lid, "why": "Why " + lid, "evidence": [], "fix": [], "action": "", "settings": ""}
        for lid in ("firewall", "mac", "fde", "secureboot", "sysctl", "ports", "ssh", "dns", "usb", "packages", "privacy", "lock")
    ],
}


def sample_guardian_running_two_alerts():
    return {
        "schema": 1,
        "updated": "2026-12-29T12:00:00-05:00",
        "updated_ts": 1798563600,
        "headline": "2 things to look at",
        "counts": {"open": 2, "critical": 1, "warning": 1, "notice": 0},
        "daemon": {"running": True, "pid": 4321, "since": "2026-12-29T09:00:00-05:00", "since_ts": 1798552800},
        "watchers": {
            "ports": {"enabled": True, "ok": True, "note": "", "known": 6, "open": 1},
            "persistence": {"enabled": True, "ok": True, "note": "", "known": 42, "open": 1},
            "usb": {"enabled": True, "ok": True, "note": "", "known": 4, "open": 0},
            "downloads": {"enabled": True, "ok": True, "note": "", "folder": "~/Downloads", "looked": 19, "clamav": "off", "open": 0},
        },
        "settings_notes": [],
        "alerts": [
            {
                "schema": 1,
                "id": "a1b2c3d4",
                "ts": 1798563500.0,
                "time": "2026-12-29T11:58:20-05:00",
                "kind": "ports",
                "what": "new",
                "severity": "critical",
                "title": "A program started listening on the network",
                "text": "python3 listens on 0.0.0.0:9090 (unblocked). <b>literal-tag</b>",
                "key": "ports/tcp/9090/python3",
                "fix": [
                    "Check PID 4242: ps -fp 4242",
                    "Stop it if you did not start it",
                ],
                "allow": "nyxus-shieldd allow --event a1b2c3d4",
            },
            {
                "schema": 1,
                "id": "e5f60708",
                "ts": 1798563400.0,
                "time": "2026-12-29T11:56:40-05:00",
                "kind": "persistence",
                "what": "new",
                "severity": "warning",
                "title": "Something new can start by itself",
                "text": "~/.config/autostart/helper.desktop is new. It runs /opt/helper --quiet.",
                "key": "persistence//home/user/.config/autostart/helper.desktop",
                "fix": [
                    "Look at it: less /home/user/.config/autostart/helper.desktop",
                ],
                "allow": "nyxus-shieldd allow --event e5f60708",
            },
        ],
        "recent": [],
        "test_hooks": [],
    }


def sample_guardian_stopped():
    return {
        "schema": 1,
        "updated": "",
        "updated_ts": 0,
        "headline": "The guardian has not looked yet",
        "counts": {"open": 0, "critical": 0, "warning": 0, "notice": 0},
        "daemon": {"running": False, "pid": 0},
        "watchers": {},
        "settings_notes": [],
        "alerts": [],
        "recent": [],
        "test_hooks": [],
    }


class TestT0340StaticContract(unittest.TestCase):
    def test_argv_only_no_shell_no_privilege_escalation(self):
        sec_code = strip_comments(SET_SEC.read_text(encoding="utf-8"))
        scr_code = strip_comments(SCR_SEC.read_text(encoding="utf-8"))

        # SetPageSecurity must invoke status, allow --event, and ack via argv arrays through env
        self.assertIn('["env", page.execPath, "nyxus-shieldd", "status", "--json"]', sec_code)
        self.assertIn('["env", page.execPath, "nyxus-shieldd", "allow", "--event", id]', sec_code)
        self.assertIn('["env", page.execPath, "nyxus-shieldd", "ack", id]', sec_code)

        # SecurityScreen must invoke status --json via argv array through env
        self.assertIn('["env", sec.execPath, "nyxus-shieldd", "status", "--json"]', scr_code)

        # Zero shell execution or privilege escalation on any nyxus-shieldd line/block
        for name, code in (("SetPageSecurity.qml", sec_code), ("SecurityScreen.qml", scr_code)):
            for ln in code.splitlines():
                if "nyxus-shieldd" in ln:
                    self.assertNotRegex(ln, r"\b(sh|bash|zsh|sudo|pkexec|doas|run0)\b", f"{name}: {ln}")

        # No sudo anywhere in non-comment QML
        self.assertNotRegex(sec_code + "\n" + scr_code, r"\bsudo\b")

    def test_plaintext_on_all_guardian_and_alert_text(self):
        sec_src = SET_SEC.read_text(encoding="utf-8")
        scr_src = SCR_SEC.read_text(encoding="utf-8")

        # Extract the guardianCard block in SetPageSecurity.qml
        start = sec_src.index('objectName: "guardian-card"')
        end = sec_src.index("// the twelve layers:", start)
        guardian_ui = sec_src[start:end]

        text_blocks = re.findall(r"\bText\s*\{([^}]*)\}", guardian_ui, re.S)
        self.assertGreaterEqual(len(text_blocks), 8, "expected guardian Text elements")
        for idx, blk in enumerate(text_blocks):
            self.assertIn("textFormat: Text.PlainText", blk, f"SetPageSecurity guardian Text block #{idx} missing Text.PlainText")
            self.assertNotIn("RichText", blk)
            self.assertNotIn("StyledText", blk)

        # Extract guardianStrip in SecurityScreen.qml
        s_start = scr_src.index('objectName: "guardian-status"')
        s_end = scr_src.index("HoverHandler { id: gh", s_start)
        strip_ui = scr_src[s_start:s_end]
        strip_texts = re.findall(r"\bText\s*\{([^}]*)\}", strip_ui, re.S)
        self.assertEqual(len(strip_texts), 1)
        self.assertIn("textFormat: Text.PlainText", strip_texts[0])

    def test_read_round_and_double_click_guards(self):
        sec_code = strip_comments(SET_SEC.read_text(encoding="utf-8"))
        scr_code = strip_comments(SCR_SEC.read_text(encoding="utf-8"))

        # Stale-response guards
        self.assertIn("guardianProc.round !== page.readRound", sec_code)
        self.assertIn("guardianProc.gRound !== page.guardianRound", sec_code)
        self.assertIn("shieldProc.round !== sec.readRound", scr_code)

        # Double-click prevention on alert actions
        self.assertIn('if (id === "" || guardianActProc.running || page.guardianBusyId !== "") return;', sec_code)
        self.assertIn('enabled: page.guardianBusyId === ""', sec_code)

    def test_i18n_translations_present_for_guardian_strings(self):
        needed = [
            "Guardian",
            "The guardian is not running",
            "No open alerts",
            "This is mine",
            "Seen",
            "Allowing…",
            "Closing…",
            "Guardian is not running",
            "Guardian · %1",
            "Guardian not running · %1",
        ]
        # All newly added qsTr strings exist in es.tsv and fr.tsv
        for lang in ("es", "fr"):
            tsv = (QS / "i18n" / f"{lang}.tsv").read_text(encoding="utf-8")
            keys = {ln.split("\t", 1)[0]: ln.split("\t", 1)[1] for ln in tsv.splitlines() if "\t" in ln and not ln.startswith("#! ")}
            for s in needed:
                self.assertIn(s, keys, f"{lang}.tsv missing {s!r}")
                self.assertTrue(keys[s].strip(), f"{lang}.tsv empty translation for {s!r}")

    def test_real_shieldd_status_schema_matches_qml(self):
        """Run the real bin/nyxus-shieldd status --json against an empty scratch HOME and verify schema fields."""
        with tempfile.TemporaryDirectory(prefix="t0340-real-shieldd-") as tmp:
            env = {
                "PATH": "/usr/bin:/bin",
                "HOME": tmp,
                "XDG_CONFIG_HOME": os.path.join(tmp, "cfg"),
                "XDG_STATE_HOME": os.path.join(tmp, "state"),
                "XDG_DATA_HOME": os.path.join(tmp, "data"),
                "LC_ALL": "C.UTF-8",
            }
            r = subprocess.run(
                ["python3", "-B", str(REPO / "bin" / "nyxus-shieldd"), "status", "--json"],
                env=env,
                capture_output=True,
                text=True,
                timeout=30,
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            rep = json.loads(r.stdout)
            self.assertEqual(rep["schema"], 1)
            self.assertIsInstance(rep["headline"], str)
            self.assertIsInstance(rep["daemon"], dict)
            self.assertIs(rep["daemon"]["running"], False)
            self.assertIsInstance(rep["counts"], dict)
            self.assertIn("open", rep["counts"])
            self.assertIsInstance(rep["watchers"], dict)
            self.assertIsInstance(rep["alerts"], list)
            self.assertIsInstance(rep["settings_notes"], list)


class TestT0340LiveHeadlessUI(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.qs = real_bin("qs") or real_bin("quickshell")
        cls.cage = real_bin("cage")
        if not cls.qs or not cls.cage:
            raise unittest.SkipTest("qs or cage not installed")

    def run_probe(self, probe_qml: str, guardian_state: dict | None, *, missing_shieldd: bool = False,
                  fail_ack: str = "", window_sec_screen: bool = False):
        base = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
        base.mkdir(parents=True, exist_ok=True)
        work = pathlib.Path(tempfile.mkdtemp(prefix="t0340-", dir=base))
        self.addCleanup(shutil.rmtree, work, True)

        tree = work / "tree"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("tests", "__pycache__", ".git", "*.bak*"))
        if window_sec_screen:
            p = tree / "SecurityScreen.qml"
            p.write_text(windowed_security_screen(p.read_text(encoding="utf-8")), encoding="utf-8")
        (tree / "zz_t0340.qml").write_text(probe_qml, encoding="utf-8")

        home = work / "h"
        rdir = work / "r"
        bdir = work / "bin"
        (home / ".config/nyxus").mkdir(parents=True)
        (home / ".local/state/nyxus").mkdir(parents=True)
        rdir.mkdir(mode=0o700)
        bdir.mkdir()
        (home / ".config/nyxus/settings.json").write_text('{"schema_version": 5}', encoding="utf-8")

        state_file = work / "guardian_state.json"
        calls_file = work / "shieldd_calls.jsonl"
        calls_file.write_text("", encoding="utf-8")
        if guardian_state is not None:
            state_file.write_text(json.dumps(guardian_state), encoding="utf-8")

        # Fake nyxus-shieldd (or explicit exit 127 when missing_shieldd=True)
        if missing_shieldd:
            (bdir / "nyxus-shieldd").write_text("#!/bin/sh\nexit 127\n", encoding="utf-8")
        else:
            (bdir / "nyxus-shieldd").write_text(FAKE_SHIELDD, encoding="utf-8")
        (bdir / "nyxus-shieldd").chmod(0o755)

        # Fake nyxus-shield + quiet stubs for other tools so nothing reaches host tools
        (work / "shield.json").write_text(json.dumps(SAMPLE_SHIELD), encoding="utf-8")
        (bdir / "nyxus-shield").write_text(
            f'#!/bin/sh\nif [ "$1" = status ]; then exec cat "{work}/shield.json"; fi\nexit 1\n', encoding="utf-8"
        )
        (bdir / "nyxus-shield").chmod(0o755)

        for stub in ("hyprctl", "nyxus-secure", "nyxus-hemera", "nyxus-pin-helper", "nyxus-lock-guard",
                     "fprintd-list", "wl-copy", "sudo", "pkexec"):
            p = bdir / stub
            p.write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
            p.chmod(0o755)

        # Build clean PATH: bdir first, then real system paths (excluding any TRIPWIRE directory)
        sys_path = [d for d in os.environ.get("PATH", "/usr/bin:/bin").split(os.pathsep) if d and "trip" not in d]
        env = {
            "PATH": os.pathsep.join([str(bdir), *sys_path]),
            "NYXUS_BIN_DIR": str(bdir),
            "T0340_STATE": str(state_file),
            "T0340_CALLS": str(calls_file),
            "T0340_FAIL_ACK": fail_ack,
            "LANG": "C.UTF-8",
            "HOME": str(home),
            "USER": "tester",
            "XDG_RUNTIME_DIR": str(rdir),
            "PYTHONDONTWRITEBYTECODE": "1",
            "NYXUS_LOOK_SOCK": str(work / "no.sock"),
            "NYXUS_LOOK_FILE": str(work / "no/look"),
            "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0340-bus",
            "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0340-bus",
            "QT_QPA_PLATFORM": "wayland",
            "QT_WAYLAND_DISABLE_WINDOWDECORATION": "1",
            "WLR_BACKENDS": "headless",
            "WLR_LIBINPUT_NO_DEVICES": "1",
            "WLR_RENDERER": "pixman",
        }

        lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK", str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
        lockp.parent.mkdir(parents=True, exist_ok=True)
        with open(lockp, "w") as lk:
            fcntl.flock(lk, fcntl.LOCK_EX)
            res = subprocess.run(
                ["timeout", "-k", "5", "60", self.cage, "--", self.qs, "-p", str(tree / "zz_t0340.qml")],
                env=env,
                capture_output=True,
                text=True,
            )

        log = re.sub(r"\x1b\[[0-9;]*m", "", res.stdout + res.stderr)
        rows = {}
        for m in re.finditer(r"T340 (\{.*\})", log):
            d = json.loads(m.group(1))
            rows[d["step"]] = d
        calls = [json.loads(ln) for ln in calls_file.read_text(encoding="utf-8").splitlines() if ln.strip()]
        return rows, calls, log

    def assert_no_qml_errors(self, log: str):
        errs = [
            ln for ln in log.splitlines()
            if re.search(r"(SetPageSecurity|SecurityScreen)\.qml.*(Error|Unable|loop|undefined|Cannot)", ln)
        ]
        self.assertEqual(errs, [], "QML runtime/binding errors:\n" + "\n".join(errs))

    def test_case1_running_two_alerts_allow_and_ack(self):
        probe = textwrap.dedent(r"""
        import Quickshell
        import QtQuick
        ShellRoot {
            id: root
            function say(step, obj) { obj.step = step; console.log("T340 " + JSON.stringify(obj)); }
            function find(o, name, d) {
                if (!o || d > 90) return null;
                if (o.objectName === name) return o;
                var k = o.children || [];
                for (var i = 0; i < k.length; i++) {
                    var r = root.find(k[i], name, d + 1);
                    if (r) return r;
                }
                return null;
            }
            function texts(o, out, d) {
                if (!o || d > 90 || o.visible === false) return out;
                if (typeof o.text === "string" && o.text !== "" && o.font !== undefined) out.push(o.text);
                var k = o.children || [];
                for (var i = 0; i < k.length; i++) root.texts(k[i], out, d + 1);
                return out;
            }
            FloatingWindow {
                visible: true; implicitWidth: 1100; implicitHeight: 1600
                Loader { id: sec; width: 1080; height: 1600; source: "SetPageSecurity.qml" }
            }
            property int stage: 0
            property int ticks: 0
            Timer {
                interval: 250; running: true; repeat: true
                onTriggered: {
                    root.ticks++;
                    if (root.ticks > 120) { root.say("timeout", { stage: root.stage }); Qt.quit(); return; }
                    var s = sec.item;
                    if (!s) return;
                    if (root.stage === 0 && s.guardianRead) {
                        var card = root.find(s, "guardian-card", 0);
                        var allow1 = root.find(s, "guardian-allow-a1b2c3d4", 0);
                        var ack2 = root.find(s, "guardian-ack-e5f60708", 0);
                        root.say("initial", {
                            running: s.guardianRunning,
                            headline: s.guardianHeadline,
                            alertCount: s.guardianAlerts.length,
                            hasAllow1: allow1 !== null,
                            hasAck2: ack2 !== null,
                            texts: card ? root.texts(card, [], 0) : []
                        });
                        root.stage = 1;
                        if (allow1) allow1.press();
                    } else if (root.stage === 1 && s.guardianBusyId === "" && s.guardianAlerts.length === 1) {
                        var card1 = root.find(s, "guardian-card", 0);
                        var ack2b = root.find(s, "guardian-ack-e5f60708", 0);
                        root.say("after_allow", {
                            headline: s.guardianHeadline,
                            alertCount: s.guardianAlerts.length,
                            msg: s.guardianMsg,
                            err: s.guardianErr,
                            texts: card1 ? root.texts(card1, [], 0) : []
                        });
                        root.stage = 2;
                        if (ack2b) ack2b.press();
                    } else if (root.stage === 2 && s.guardianBusyId === "" && s.guardianAlerts.length === 0) {
                        var card2 = root.find(s, "guardian-card", 0);
                        root.say("after_ack", {
                            headline: s.guardianHeadline,
                            alertCount: s.guardianAlerts.length,
                            msg: s.guardianMsg,
                            err: s.guardianErr,
                            texts: card2 ? root.texts(card2, [], 0) : []
                        });
                        Qt.quit();
                    }
                }
            }
        }
        """)
        rows, calls, log = self.run_probe(probe, sample_guardian_running_two_alerts())
        self.assert_no_qml_errors(log)
        self.assertEqual(set(rows.keys()), {"initial", "after_allow", "after_ack"}, f"missing steps; log:\n{log[-3000:]}")

        # Initial render: 2 alerts with headline, plain-text body (literal <b> tag), steps, buttons
        init = rows["initial"]
        self.assertTrue(init["running"])
        self.assertEqual(init["alertCount"], 2)
        self.assertTrue(init["hasAllow1"])
        self.assertTrue(init["hasAck2"])
        init_txt = "\n".join(init["texts"])
        self.assertIn("2 things to look at", init_txt)
        self.assertIn("A program started listening on the network", init_txt)
        self.assertIn("python3 listens on 0.0.0.0:9090 (unblocked). <b>literal-tag</b>", init_txt)
        self.assertIn("Check PID 4242: ps -fp 4242", init_txt)
        self.assertIn("Stop it if you did not start it", init_txt)
        self.assertIn("Something new can start by itself", init_txt)
        self.assertIn("~/.config/autostart/helper.desktop is new. It runs /opt/helper --quiet.", init_txt)
        self.assertIn("Look at it: less /home/user/.config/autostart/helper.desktop", init_txt)
        self.assertIn("This is mine", init_txt)
        self.assertIn("Seen", init_txt)

        # After `This is mine` on alert 1
        after_allow = rows["after_allow"]
        self.assertEqual(after_allow["alertCount"], 1)
        self.assertEqual(after_allow["err"], "")
        self.assertIn("Marked as yours", after_allow["msg"])
        allow_txt = "\n".join(after_allow["texts"])
        self.assertIn("1 thing to look at", allow_txt)
        self.assertNotIn("A program started listening on the network", allow_txt)
        self.assertIn("Something new can start by itself", allow_txt)

        # After `Seen` on alert 2
        after_ack = rows["after_ack"]
        self.assertEqual(after_ack["alertCount"], 0)
        self.assertEqual(after_ack["err"], "")
        self.assertIn("Alert closed", after_ack["msg"])
        ack_txt = "\n".join(after_ack["texts"])
        self.assertIn("Nothing new", ack_txt)
        self.assertIn("No open alerts", ack_txt)
        self.assertNotIn("Something new can start by itself", ack_txt)

        # Exact argv recorded by stub nyxus-shieldd
        self.assertIn(["status", "--json"], calls)
        self.assertIn(["allow", "--event", "a1b2c3d4"], calls)
        self.assertIn(["ack", "e5f60708"], calls)

    def test_case1b_action_error_reported_honestly(self):
        probe = textwrap.dedent(r"""
        import Quickshell
        import QtQuick
        ShellRoot {
            id: root
            function say(step, obj) { obj.step = step; console.log("T340 " + JSON.stringify(obj)); }
            function find(o, name, d) {
                if (!o || d > 90) return null;
                if (o.objectName === name) return o;
                var k = o.children || [];
                for (var i = 0; i < k.length; i++) {
                    var r = root.find(k[i], name, d + 1);
                    if (r) return r;
                }
                return null;
            }
            FloatingWindow {
                visible: true; implicitWidth: 1100; implicitHeight: 1600
                Loader { id: sec; width: 1080; height: 1600; source: "SetPageSecurity.qml" }
            }
            property int stage: 0
            property int ticks: 0
            Timer {
                interval: 250; running: true; repeat: true
                onTriggered: {
                    root.ticks++;
                    if (root.ticks > 100) { root.say("timeout", { stage: root.stage }); Qt.quit(); return; }
                    var s = sec.item;
                    if (!s) return;
                    if (root.stage === 0 && s.guardianRead) {
                        root.stage = 1;
                        root.find(s, "guardian-ack-e5f60708", 0).press();
                    } else if (root.stage === 1 && s.guardianBusyId === "" && s.guardianErr !== "") {
                        root.say("err", { err: s.guardianErr, msg: s.guardianMsg, count: s.guardianAlerts.length });
                        Qt.quit();
                    }
                }
            }
        }
        """)
        rows, calls, log = self.run_probe(probe, sample_guardian_running_two_alerts(), fail_ack="state folder is read-only")
        self.assert_no_qml_errors(log)
        self.assertIn("err", rows, f"error not reported; log:\n{log[-2500:]}")
        self.assertIn("state folder is read-only", rows["err"]["err"])
        self.assertEqual(rows["err"]["msg"], "")
        self.assertEqual(rows["err"]["count"], 2)
        self.assertIn(["ack", "e5f60708"], calls)

    def test_case2_stopped_and_unavailable_honest_status(self):
        probe = textwrap.dedent(r"""
        import Quickshell
        import QtQuick
        ShellRoot {
            id: root
            function say(step, obj) { obj.step = step; console.log("T340 " + JSON.stringify(obj)); }
            function find(o, name, d) {
                if (!o || d > 90) return null;
                if (o.objectName === name) return o;
                var k = o.children || [];
                for (var i = 0; i < k.length; i++) {
                    var r = root.find(k[i], name, d + 1);
                    if (r) return r;
                }
                return null;
            }
            function texts(o, out, d) {
                if (!o || d > 90 || o.visible === false) return out;
                if (typeof o.text === "string" && o.text !== "" && o.font !== undefined) out.push(o.text);
                var k = o.children || [];
                for (var i = 0; i < k.length; i++) root.texts(k[i], out, d + 1);
                return out;
            }
            FloatingWindow {
                visible: true; implicitWidth: 1100; implicitHeight: 1600
                Loader { id: sec; width: 1080; height: 1600; source: "SetPageSecurity.qml" }
            }
            property int ticks: 0
            Timer {
                interval: 250; running: true; repeat: true
                onTriggered: {
                    root.ticks++;
                    if (root.ticks > 100) { root.say("timeout", {}); Qt.quit(); return; }
                    var s = sec.item;
                    if (!s) return;
                    if (s.guardianRead || s.guardianFailed) {
                        var card = root.find(s, "guardian-card", 0);
                        root.say("settled", {
                            read: s.guardianRead,
                            failed: s.guardianFailed,
                            running: s.guardianRunning,
                            headline: s.guardianHeadline,
                            texts: card ? root.texts(card, [], 0) : []
                        });
                        Qt.quit();
                    }
                }
            }
        }
        """)
        # 2a: Installed but daemon stopped
        rows, _, log = self.run_probe(probe, sample_guardian_stopped())
        self.assert_no_qml_errors(log)
        self.assertIn("settled", rows, f"did not settle; log:\n{log[-2500:]}")
        s = rows["settled"]
        self.assertTrue(s["read"])
        self.assertFalse(s["running"])
        txt = "\n".join(s["texts"])
        self.assertIn("The guardian is not running", txt)
        self.assertIn("Not running", txt)
        self.assertNotIn("Nothing new", txt)
        self.assertNotIn("No open alerts", txt)
        self.assertNotIn("All clear", txt)

        # 2b: nyxus-shieldd unavailable (exit 127)
        rows2, _, log2 = self.run_probe(probe, None, missing_shieldd=True)
        self.assert_no_qml_errors(log2)
        self.assertIn("settled", rows2, f"did not settle; log:\n{log2[-2500:]}")
        s2 = rows2["settled"]
        self.assertFalse(s2["read"])
        self.assertTrue(s2["failed"])
        self.assertFalse(s2["running"])
        txt2 = "\n".join(s2["texts"])
        self.assertIn("The guardian is not running", txt2)
        self.assertIn("did not answer or is not installed", txt2)
        self.assertNotIn("Nothing new", txt2)
        self.assertNotIn("No open alerts", txt2)

    def test_case3_security_screen_guardian_headline(self):
        probe = textwrap.dedent(r"""
        import Quickshell
        import QtQuick
        ShellRoot {
            id: root
            function say(step, obj) { obj.step = step; console.log("T340 " + JSON.stringify(obj)); }
            function find(o, name, d) {
                if (!o || d > 90) return null;
                if (o.objectName === name) return o;
                var k = o.children || [];
                for (var i = 0; i < k.length; i++) {
                    var r = root.find(k[i], name, d + 1);
                    if (r) return r;
                }
                return null;
            }
            function texts(o, out, d) {
                if (!o || d > 90 || o.visible === false) return out;
                if (typeof o.text === "string" && o.text !== "" && o.font !== undefined) out.push(o.text);
                var k = o.children || [];
                for (var i = 0; i < k.length; i++) root.texts(k[i], out, d + 1);
                return out;
            }
            SecurityScreen { id: scr }
            property int ticks: 0
            Component.onCompleted: Bus.openSecurity()
            Timer {
                interval: 250; running: true; repeat: true
                onTriggered: {
                    root.ticks++;
                    if (root.ticks > 100) { root.say("timeout", {}); Qt.quit(); return; }
                    if ((scr.guardianRead || scr.guardianFailed) && Number(scr.shield.schema || 0) === 1) {
                        var strip = root.find(scr.contentItem, "guardian-status", 0);
                        root.say("ready", {
                            read: scr.guardianRead,
                            failed: scr.guardianFailed,
                            running: scr.guardianRunning,
                            headline: scr.guardianHeadline,
                            shieldScore: Number(scr.shield.score || 0),
                            stripVisible: strip ? strip.visible : false,
                            stripTexts: strip ? root.texts(strip, [], 0) : [],
                            allTexts: root.texts(scr.contentItem, [], 0)
                        });
                        Qt.quit();
                    }
                }
            }
        }
        """)
        # 3a: Running with 2 open alerts
        rows, calls, log = self.run_probe(probe, sample_guardian_running_two_alerts(), window_sec_screen=True)
        self.assert_no_qml_errors(log)
        self.assertIn("ready", rows, f"SecurityScreen did not settle; log:\n{log[-3000:]}")
        r = rows["ready"]
        self.assertTrue(r["read"])
        self.assertTrue(r["running"])
        self.assertTrue(r["stripVisible"])
        self.assertEqual(r["shieldScore"], 88)
        self.assertIn("Guardian · 2 things to look at", r["stripTexts"])
        for action in ("Lock", "Log out", "Change password", "Task Manager", "Cancel"):
            self.assertIn(action, r["allTexts"])
        self.assertIn(["status", "--json"], calls)

        # 3b: Guardian stopped
        rows2, _, log2 = self.run_probe(probe, sample_guardian_stopped(), window_sec_screen=True)
        self.assert_no_qml_errors(log2)
        self.assertIn("ready", rows2, f"SecurityScreen (stopped) did not settle; log:\n{log2[-3000:]}")
        r2 = rows2["ready"]
        self.assertTrue(r2["read"])
        self.assertFalse(r2["running"])
        self.assertTrue(r2["stripVisible"])
        self.assertEqual(r2["shieldScore"], 88)
        self.assertIn("Guardian is not running", r2["stripTexts"])
        self.assertNotIn("Nothing new", " ".join(r2["stripTexts"]))

        # 3c: Guardian unavailable (exit 127) still loads nyxus-shield and shows honest stopped note
        rows3, _, log3 = self.run_probe(probe, None, missing_shieldd=True, window_sec_screen=True)
        self.assert_no_qml_errors(log3)
        self.assertIn("ready", rows3, f"SecurityScreen (missing) did not settle; log:\n{log3[-3000:]}")
        r3 = rows3["ready"]
        self.assertFalse(r3["read"])
        self.assertTrue(r3["failed"])
        self.assertFalse(r3["running"])
        self.assertTrue(r3["stripVisible"])
        self.assertEqual(r3["shieldScore"], 88)
        self.assertIn("Guardian is not running", r3["stripTexts"])


if __name__ == "__main__":
    unittest.main()
