#!/usr/bin/env python3
"""T-0336: regression tests for PRP-0579 and PRP-0578.

  PRP-0579  quickshell/vitals-io.py: net_bytes() / parse_net_dev() partitions /proc/net/dev
            on ':' so >=6-char interface names (no leading space) and glued rx counters
            never shift columns onto packet counts or bypass virtual/VPN interface skipping.
  PRP-0578  quickshell/Store.qml + quickshell/Launcher.qml: Launcher "Uninstall..." sends a
            single IPC call `app:<sid>|<fallback>` and Store.qml handles fallback internally
            for both warm and cold-start (asynchronous catalog load), while preserving bare
            `app:<sid>` returning "unknown app" and cancelling queued targets on manual nav.

Run: python3 -B -m unittest -v tests/test_t0336_vitals_store_fallback.py
"""
from __future__ import annotations

import importlib.util
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
TESTS = REPO / "tests"
VITALS_IO = QS / "vitals-io.py"


def _load_module(name: str, path: pathlib.Path):
    spec = importlib.util.spec_from_file_location(name, str(path))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _proc_net_dev(rows: list[str]) -> str:
    return (
        "Inter-|   Receive                                                |  Transmit\n"
        " face |bytes    packets errs drop fifo frame compressed multicast|"
        "bytes    packets errs drop fifo colls carrier compressed\n"
        + "\n".join(rows)
        + "\n"
    )


class TestPRP0579VitalsNetBytes(unittest.TestCase):
    """PRP-0579: /proc/net/dev parser handles all interface widths, glued counts, and skip list."""

    @classmethod
    def setUpClass(cls):
        cls.vitals = _load_module("vitals_io_t0336", VITALS_IO)

    def test_short_and_long_names_with_and_without_space_after_colon(self):
        # Short (5-char, leading space), 6-char (no leading space), 6-char with rx glued to ':',
        # and 11-char USB/PCIe name. Distinct rx_bytes/tx_bytes vs rx_packets/tx_packets ensure
        # any column shift fails immediately.
        cases = [
            (" wlan0: 900000000 700000 0 0 0 0 0 0 100000000 90000 0 0 0 0 0 0", 1_000_000_000),
            ("enp2s0: 123456789 55555 0 0 0 0 0 0 876543211 44444 0 0 0 0 0 0", 1_000_000_000),
            ("wlp3s0:9000000000 7000000 0 0 0 0 0 0 1000000000 900000 0 0 0 0 0 0", 10_000_000_000),
            ("enp10s0u1u2: 4000 10 0 0 0 0 0 0 6000 20 0 0 0 0 0 0", 10_000),
        ]
        for row, expected in cases:
            with self.subTest(row=row.split(":")[0].strip()):
                text = _proc_net_dev([row])
                self.assertEqual(self.vitals.parse_net_dev(text), expected)
                self.assertEqual(self.vitals.net_bytes(proc_net_dev=text), str(expected))

        combined = _proc_net_dev([row for row, _ in cases])
        total = sum(expected for _, expected in cases)
        self.assertEqual(self.vitals.parse_net_dev(combined), total)
        self.assertEqual(self.vitals.net_bytes(proc_net_dev=combined), str(total))

    def test_skips_loopback_container_bridge_and_vpn_interfaces(self):
        skipped_rows = [
            "    lo: 999999999 100 0 0 0 0 0 0 999999999 100 0 0 0 0 0 0",
            "docker0: 888888888 200 0 0 0 0 0 0 888888888 200 0 0 0 0 0 0",
            "virbr0: 777777777 300 0 0 0 0 0 0 777777777 300 0 0 0 0 0 0",
            "veth1234: 666666666 400 0 0 0 0 0 0 666666666 400 0 0 0 0 0 0",
            "br-abcd12: 555555555 500 0 0 0 0 0 0 555555555 500 0 0 0 0 0 0",
            "tailscale0: 444444444 600 0 0 0 0 0 0 444444444 600 0 0 0 0 0 0",
            "   wg0: 333333333 700 0 0 0 0 0 0 333333333 700 0 0 0 0 0 0",
            "  tun0: 222222222 800 0 0 0 0 0 0 222222222 800 0 0 0 0 0 0",
            "  tap0: 111111111 900 0 0 0 0 0 0 111111111 900 0 0 0 0 0 0",
        ]
        only_skipped = _proc_net_dev(skipped_rows)
        self.assertEqual(self.vitals.parse_net_dev(only_skipped), 0)
        self.assertEqual(self.vitals.net_bytes(proc_net_dev=only_skipped), "0")

        with_real = _proc_net_dev(
            skipped_rows
            + ["enp2s0: 123456 77 0 0 0 0 0 0 654321 88 0 0 0 0 0 0"]
        )
        self.assertEqual(self.vitals.parse_net_dev(with_real), 777_777)
        self.assertEqual(self.vitals.net_bytes(proc_net_dev=with_real), "777777")

    def test_malformed_and_empty_inputs_never_crash(self):
        self.assertEqual(self.vitals.net_bytes(proc_net_dev=""), "0")
        weird = _proc_net_dev(
            [
                "no colon here at all",
                "   : 5000 1 0 0 0 0 0 0 6000 1 0 0 0 0 0 0",
                "enp2s0: 100 200 300",
                "eth1: bad 1 0 0 0 0 0 0 bad 1 0 0 0 0 0 0",
                "eth2: 42 1 0 0 0 0 0 0 58 2 0 0 0 0 0 0",
            ]
        )
        self.assertEqual(self.vitals.parse_net_dev(weird), 100)
        self.assertEqual(self.vitals.net_bytes(proc_net_dev=weird), "100")

    def test_sample_subprocess_with_synthetic_proc_net_dev(self):
        """Runs vitals-io.py sample('core') in a child process with synthetic /proc/net/dev."""
        synthetic = _proc_net_dev(
            [
                "    lo: 999999999 100 0 0 0 0 0 0 999999999 100 0 0 0 0 0 0",
                " wlan0: 900000000 700000 0 0 0 0 0 0 100000000 90000 0 0 0 0 0 0",
                "enp2s0: 250000000 300000 0 0 0 0 0 0 150000000 40000 0 0 0 0 0 0",
                "wlp3s0:500000000 100000 0 0 0 0 0 0 200000000 50000 0 0 0 0 0 0",
                "docker0: 888888888 200 0 0 0 0 0 0 888888888 200 0 0 0 0 0 0",
                "virbr0: 777777777 300 0 0 0 0 0 0 777777777 300 0 0 0 0 0 0",
                "veth99ab: 666666666 400 0 0 0 0 0 0 666666666 400 0 0 0 0 0 0",
                "br-1234ef: 555555555 500 0 0 0 0 0 0 555555555 500 0 0 0 0 0 0",
                "tailscale0: 444444444 600 0 0 0 0 0 0 444444444 600 0 0 0 0 0 0",
                "   wg0: 333333333 700 0 0 0 0 0 0 333333333 700 0 0 0 0 0 0",
                "  tun0: 222222222 800 0 0 0 0 0 0 222222222 800 0 0 0 0 0 0",
                "  tap0: 111111111 900 0 0 0 0 0 0 111111111 900 0 0 0 0 0 0",
            ]
        )
        # First verify the real CLI `vitals-io.py once core` runs cleanly and emits a valid byte count.
        cli = subprocess.run(
            [sys.executable, "-I", "-B", str(VITALS_IO), "once", "core"],
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(cli.returncode, 0, msg=cli.stderr)
        self.assertEqual(cli.stderr, "")
        cli_lines = cli.stdout.rstrip("\n").split("\n")
        self.assertEqual(len(cli_lines), 7)
        self.assertTrue(cli_lines[4].isdigit(), msg=cli_lines)

        # Next exercise sample(False) end-to-end with synthetic /proc/net/dev via rd_raw.
        runner = (
            "import importlib.util, sys; "
            "spec = importlib.util.spec_from_file_location('v', sys.argv[1]); "
            "m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); "
            "orig = m.rd_raw; fake = sys.stdin.read(); "
            "m.rd_raw = lambda p: fake if p == '/proc/net/dev' else orig(p); "
            "sys.stdout.write(m.sample(False))"
        )
        r = subprocess.run(
            [sys.executable, "-I", "-B", "-c", runner, str(VITALS_IO)],
            input=synthetic,
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(r.returncode, 0, msg=r.stderr)
        self.assertEqual(r.stderr, "")
        lines = r.stdout.rstrip("\n").split("\n")
        self.assertEqual(len(lines), 7)
        # wlan0 (1_000_000_000) + enp2s0 (400_000_000) + wlp3s0 (700_000_000)
        self.assertEqual(lines[4], "2100000000")

        # When unprivileged bwrap user namespaces are available, also verify real /proc/net/dev bind.
        if shutil.which("bwrap"):
            probe = subprocess.run(
                ["bwrap", "--ro-bind", "/", "/", "/bin/true"],
                capture_output=True,
                text=True,
                timeout=10,
            )
            if probe.returncode == 0:
                with tempfile.TemporaryDirectory(prefix="nyx-t0336-net-") as td:
                    box = pathlib.Path(td)
                    sysfs, proc = box / "sys", box / "proc"
                    for d in (
                        sysfs / "class/drm",
                        sysfs / "class/hwmon",
                        sysfs / "class/net",
                        sysfs / "bus/pci/devices",
                        proc / "net",
                    ):
                        d.mkdir(parents=True)
                    (proc / "stat").write_text("cpu  100 0 50 1000 5 0 1 0 0 0\n")
                    (proc / "meminfo").write_text(
                        "MemTotal: 32000000 kB\nMemAvailable: 16000000 kB\n"
                        "SwapTotal: 0 kB\nSwapFree: 0 kB\n"
                    )
                    (proc / "uptime").write_text("1234.56 999.00\n")
                    (proc / "net/dev").write_text(synthetic)
                    br = subprocess.run(
                        [
                            "bwrap",
                            "--ro-bind", "/", "/",
                            "--dev", "/dev",
                            "--bind", str(sysfs), "/sys",
                            "--bind", str(proc), "/proc",
                            "--die-with-parent",
                            sys.executable, "-I", "-B", str(VITALS_IO), "once", "core",
                        ],
                        capture_output=True,
                        text=True,
                        timeout=30,
                    )
                    self.assertEqual(br.returncode, 0, msg=br.stderr)
                    self.assertEqual(br.stderr, "")
                    self.assertEqual(br.stdout.rstrip("\n").split("\n")[4], "2100000000")


STORE_IO_STUB = r'''#!/usr/bin/env python3
import json, os, sys, time

cmd = sys.argv[1] if len(sys.argv) > 1 else ""
if cmd == "catalog":
    time.sleep(float(os.environ.get("T336_CAT_DELAY", "0.35")))
    fail_flag = os.path.join(os.environ.get("T90_OUT", ""), "fail-catalog")
    if os.environ.get("T336_CAT_FAIL") == "1" or (fail_flag and os.path.exists(fail_flag)):
        sys.exit(1)
    firefox = {
        "id": "firefox",
        "name": "Firefox",
        "summary": "Web browser",
        "pkgs": ["firefox"],
        "source": "pacman",
        "repo": "extra",
        "categoryId": "web",
        "category": "Web",
        "installed": True,
    }
    print(json.dumps({
        "ok": True,
        "mode": "mock",
        "categories": [{"id": "web", "name": "Web", "icon": "globe", "apps": [firefox]}],
        "featured": [firefox],
        "recommended": [],
        "collections": [],
        "hasAurHelper": False,
        "aurHelperName": "",
        "hasFlatpak": False,
    }))
elif cmd == "updates":
    print(json.dumps({"ok": True, "updates": [], "checked": 1700000000}))
elif cmd == "net":
    print(json.dumps({"ok": True, "online": True, "why": ""}))
elif cmd == "autoupdate":
    print(json.dumps({"ok": True, "enabled": False}))
elif cmd == "lastupdate":
    print(json.dumps({"ok": True, "found": False}))
elif cmd == "news":
    print(json.dumps({"ok": True, "items": [], "stale": False}))
elif cmd == "installed":
    print(json.dumps({"ok": True, "installed": [], "orphans": []}))
elif cmd == "search":
    q = sys.argv[2] if len(sys.argv) > 2 else ""
    print(json.dumps({"ok": True, "query": q, "repos": [], "aur": [], "flatpak": []}))
elif cmd == "info":
    pkg = sys.argv[3] if len(sys.argv) > 3 else ""
    print(json.dumps({"ok": True, "id": pkg, "name": pkg, "installed": True}))
elif cmd == "preview":
    print(json.dumps({"ok": True, "items": []}))
elif cmd == "shots":
    print(json.dumps({"ok": True, "shots": []}))
elif cmd == "changelog":
    print(json.dumps({"ok": True, "notes": []}))
else:
    print(json.dumps({"ok": True}))
'''


class TestPRP0578StoreUninstallFallback(unittest.TestCase):
    """PRP-0578: Launcher Uninstall... single IPC call + Store cold/warm app:<id>|<fallback>."""

    def test_check_app_doors_and_static_contracts(self):
        r = subprocess.run(
            [sys.executable, "-I", "-B", str(QS / "scripts" / "check-app-doors.py")],
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(r.returncode, 0, msg=f"stdout={r.stdout}\nstderr={r.stderr}")
        self.assertIn("up to date", r.stdout)

        launcher = (QS / "Launcher.qml").read_text(encoding="utf-8")
        m = re.search(r'label:\s*qsTr\("Uninstall…"\).*?\}\s*\}\);', launcher, re.S)
        self.assertIsNotNone(m, "Uninstall… context menu action missing from Launcher.qml")
        uninstall_block = m.group(0)
        self.assertNotIn('sh", "-c"', uninstall_block)
        self.assertNotIn("2>/dev/null", uninstall_block)
        self.assertNotIn("*unknown*", uninstall_block)
        self.assertIn('Quickshell.execDetached(["qs", "ipc", "call", "store", "at", "app:" + sid + "|" + fallback])', uninstall_block)

        store = (QS / "Store.qml").read_text(encoding="utf-8")
        self.assertIn("property var pendingApp: null", store)
        self.assertIn("function openAppTarget(spec)", store)
        self.assertIn("function finishPendingApp()", store)
        self.assertIn('if (s.indexOf("app:") === 0) return win.openAppTarget(raw.substring(4));', store)

    def test_real_store_cold_start_and_warm_fallback_in_quickshell(self):
        """Runs the real Store.qml + AppSlot.qml offscreen in Quickshell to verify:
          1. Cold start via AppSlot.later('at', ['app:customapp|Custom App']) waits for
             async catalog load and then falls back to Search for 'Custom App'.
          2. Warm Store: 'app:firefox|Firefox' opens detail and returns 'app'.
          3. Warm Store: 'app:missing|Foo | Bar Editor' opens Search with full 'Foo | Bar Editor'
             (splitting only on the FIRST '|') and returns 'search'.
          4. Warm Store: bare 'app:firefox' returns 'app'; bare 'app:does-not-exist' returns
             'unknown app' without switching to Search.
          5. Warm reopen with the SAME previous query ('Foo | Bar Editor') still enters Search
             instead of staying on Home.
          6. Cold start via fresh AppSlot for a KNOWN catalog app ('app:firefox|Firefox') waits
             for async catalog load and opens Firefox's detail page (NOT Search).
          7. Cold start pending app target is cancelled if the user navigates manually
             (`go("installed")`) before the catalog finishes loading.
          8. Cold start catalog-load failure (`!j`) still falls back to Search when `|`
             fallback is present instead of staying stuck on Home.
        """
        sys.path.insert(0, str(TESTS))
        import test_audit_pack_data_safety as A

        qs_bin = A.real("qs")
        if not qs_bin:
            self.skipTest("Quickshell (qs) is not installed")
        A.TREE["qs"] = qs_bin

        body = r"""
    AppSlot { id: slotUnknown; target: "store"; flag: "storeOpen"; src: "Store.qml"; prepMs: 10 }
    AppSlot { id: slotKnown;   target: "store"; flag: ""; Store {} }
    AppSlot { id: slotManual;  target: "store"; flag: ""; Store {} }
    AppSlot { id: slotFail;    target: "store"; flag: ""; Store {} }

    property string rColdUnknown: ""
    property string rWarmKnown: ""
    property string rWarmPipe: ""
    property string rBareKnown: ""
    property string rBareUnknown: ""
    property string rSameQueryReopen: ""
    property string rColdKnown: ""
    property string rColdManual: ""
    property string rColdFail: ""

    function snap(s) {
        if (!s) return { built: false };
        return {
            built: true,
            open: s.open,
            catalogLoaded: s.catalogLoaded,
            page: s.page,
            detail: s.detailApp ? s.detailApp.id : "",
            query: s.query,
            pending: s.pendingApp !== null
        };
    }

    property var plan: [
        // 1. Cold start via AppSlot.later (src: Store.qml): unknown app with fallback
        [100, function () {
            root.rColdUnknown = String(slotUnknown.later("at", ["app:customapp|Custom App"], "app:customapp|Custom App"));
            root.say("c1_queued", { ret: root.rColdUnknown, built: slotUnknown.built });
        }],
        [function () { return slotUnknown.built && slotUnknown.item.catalogLoaded; }, function () {
            root.say("c1_done", root.snap(slotUnknown.item));
        }],

        // 2. Warm Store: known app with fallback -> detail page + "app"
        [100, function () {
            root.rWarmKnown = slotUnknown.item.ipcDoor.at("app:firefox|Firefox");
            root.say("c2_warm_known", Object.assign({ ret: root.rWarmKnown }, root.snap(slotUnknown.item)));
        }],

        // 3. Warm Store: unknown app with '|' inside display name -> search + "search"
        [100, function () {
            root.rWarmPipe = slotUnknown.item.ipcDoor.at("app:missing-id|Foo | Bar Editor");
            root.say("c3_warm_pipe", Object.assign({ ret: root.rWarmPipe }, root.snap(slotUnknown.item)));
        }],

        // 4. Warm Store: bare app:<id> (no '|') keeps exact existing return contract
        [100, function () {
            root.rBareKnown = slotUnknown.item.ipcDoor.at("app:firefox");
            root.say("c4_bare_known", Object.assign({ ret: root.rBareKnown }, root.snap(slotUnknown.item)));
            slotUnknown.item.go("home");
            root.rBareUnknown = slotUnknown.item.ipcDoor.at("app:does-not-exist");
            root.say("c4_bare_unknown", Object.assign({ ret: root.rBareUnknown }, root.snap(slotUnknown.item)));
        }],

        // 5. Warm reopen with the SAME query as before closing -> still opens Search, not Home
        [100, function () {
            slotUnknown.item.ipcDoor.at("app:missing-id|Foo | Bar Editor");
            Bus.storeOpen = false;
            root.rSameQueryReopen = slotUnknown.item.ipcDoor.at("app:missing-id|Foo | Bar Editor");
            root.say("c5_same_query_reopen", Object.assign({ ret: root.rSameQueryReopen }, root.snap(slotUnknown.item)));
            Bus.storeOpen = false;
            slotUnknown.destroy();
        }],

        // 6. Cold start via fresh unbuilt AppSlot: KNOWN catalog app opens detail after async catalog load
        [150, function () {
            root.rColdKnown = String(slotKnown.later("at", ["app:firefox|Firefox"], "app:firefox|Firefox"));
            root.say("c6_queued", { ret: root.rColdKnown, built: slotKnown.built });
        }],
        [function () { return slotKnown.built && slotKnown.item.catalogLoaded; }, function () {
            root.say("c6_cold_known", Object.assign({ ret: root.rColdKnown }, root.snap(slotKnown.item)));
            Bus.storeOpen = false;
            slotKnown.destroy();
        }],

        // 7. Cold start pendingApp is cancelled when user navigates manually before catalog arrives
        [150, function () {
            root.rColdManual = String(slotManual.later("at", ["app:customapp|Custom App"], "app:customapp|Custom App"));
        }],
        [function () { return slotManual.built && slotManual.item.pendingApp !== null; }, function () {
            root.say("c7_before_nav", root.snap(slotManual.item));
            slotManual.item.go("installed");
        }],
        [function () { return slotManual.built && slotManual.item.catalogLoaded; }, function () {
            root.say("c7_after_cat", Object.assign({ ret: root.rColdManual }, root.snap(slotManual.item)));
            Bus.storeOpen = false;
            slotManual.destroy();
            Quickshell.execDetached(["sh", "-c", ': > "$1/fail-catalog"', "sh", Quickshell.env("T90_OUT")]);
        }],

        // 8. Cold start when catalog helper fails (!j) still falls back to Search
        [250, function () {
            root.rColdFail = String(slotFail.later("at", ["app:customapp|Broken Catalog App"], "app:customapp|Broken Catalog App"));
            root.say("c8_queued", { ret: root.rColdFail, built: slotFail.built });
        }],
        [function () { return slotFail.built && slotFail.item.page === "search"; }, function () {
            root.say("c8_after_fail", Object.assign({ ret: root.rColdFail }, root.snap(slotFail.item)));
            Qt.quit();
        }]
    ]
"""
        with tempfile.TemporaryDirectory(prefix="t336-qml-") as tree_tmp:
            A.TREE["dir"] = pathlib.Path(tree_tmp) / "quickshell"
            shutil.copytree(
                QS,
                A.TREE["dir"],
                ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"),
            )
            stub_io = A.TREE["dir"] / "store-io.py"
            stub_io.write_text(STORE_IO_STUB, encoding="utf-8")
            stub_io.chmod(0o755)
            with A.room("t336store") as w:
                A.link(w, "python3")
                rows, log = A.qml(w, "t336_store_fallback", body, secs=60, T336_CAT_DELAY="0.6")

        expected_steps = (
            "c1_queued",
            "c1_done",
            "c2_warm_known",
            "c3_warm_pipe",
            "c4_bare_known",
            "c4_bare_unknown",
            "c5_same_query_reopen",
            "c6_queued",
            "c6_cold_known",
            "c7_before_nav",
            "c7_after_cat",
            "c8_queued",
            "c8_after_fail",
        )
        for step in expected_steps:
            self.assertIn(step, rows, msg=f"missing step {step}\n{log[-2000:]}")

        # 1. Cold start unknown app -> later() returned section immediately, then catalog finished -> Search
        self.assertEqual(rows["c1_queued"]["ret"], "app:customapp|Custom App")
        self.assertFalse(rows["c1_queued"]["built"])
        c1 = rows["c1_done"]
        self.assertTrue(c1["open"])
        self.assertTrue(c1["catalogLoaded"])
        self.assertEqual(c1["page"], "search", msg=c1)
        self.assertEqual(c1["detail"], "", msg=c1)
        self.assertEqual(c1["query"], "Custom App", msg=c1)
        self.assertFalse(c1["pending"], msg=c1)

        # 2. Warm known app with fallback -> Detail page + "app"
        c2 = rows["c2_warm_known"]
        self.assertEqual(c2["ret"], "app", msg=c2)
        self.assertEqual(c2["detail"], "firefox", msg=c2)

        # 3. Warm unknown app with '|' inside name -> Search with full name + "search"
        c3 = rows["c3_warm_pipe"]
        self.assertEqual(c3["ret"], "search", msg=c3)
        self.assertEqual(c3["page"], "search", msg=c3)
        self.assertEqual(c3["detail"], "", msg=c3)
        self.assertEqual(c3["query"], "Foo | Bar Editor", msg=c3)

        # 4. Warm bare app:<id> without '|' -> exact backwards-compatible contract
        c4k = rows["c4_bare_known"]
        self.assertEqual(c4k["ret"], "app", msg=c4k)
        self.assertEqual(c4k["detail"], "firefox", msg=c4k)
        c4u = rows["c4_bare_unknown"]
        self.assertEqual(c4u["ret"], "unknown app", msg=c4u)
        self.assertEqual(c4u["page"], "home", msg=c4u)
        self.assertEqual(c4u["detail"], "", msg=c4u)

        # 5. Warm reopen with same previous query -> Search page (not Home)
        c5 = rows["c5_same_query_reopen"]
        self.assertEqual(c5["ret"], "search", msg=c5)
        self.assertEqual(c5["page"], "search", msg=c5)
        self.assertEqual(c5["detail"], "", msg=c5)
        self.assertEqual(c5["query"], "Foo | Bar Editor", msg=c5)

        # 6. Cold start known catalog app -> opens detail page after catalog loads (NOT Search)
        self.assertEqual(rows["c6_queued"]["ret"], "app:firefox|Firefox")
        self.assertFalse(rows["c6_queued"]["built"])
        c6 = rows["c6_cold_known"]
        self.assertEqual(c6["ret"], "app:firefox|Firefox", msg=c6)
        self.assertEqual(c6["detail"], "firefox", msg=c6)
        self.assertFalse(c6["pending"], msg=c6)

        # 7. Manual navigation before catalog finishes cancels pendingApp
        self.assertTrue(rows["c7_before_nav"]["pending"], msg=rows["c7_before_nav"])
        self.assertFalse(rows["c7_before_nav"]["catalogLoaded"], msg=rows["c7_before_nav"])
        c7 = rows["c7_after_cat"]
        self.assertTrue(c7["catalogLoaded"], msg=c7)
        self.assertEqual(c7["page"], "installed", msg=c7)
        self.assertEqual(c7["detail"], "", msg=c7)
        self.assertEqual(c7["query"], "", msg=c7)
        self.assertFalse(c7["pending"], msg=c7)

        # 8. Catalog helper failure still falls back to Search
        self.assertEqual(rows["c8_queued"]["ret"], "app:customapp|Broken Catalog App")
        self.assertFalse(rows["c8_queued"]["built"])
        c8 = rows["c8_after_fail"]
        self.assertFalse(c8["catalogLoaded"], msg=c8)
        self.assertEqual(c8["page"], "search", msg=c8)
        self.assertEqual(c8["detail"], "", msg=c8)
        self.assertEqual(c8["query"], "Broken Catalog App", msg=c8)
        self.assertFalse(c8["pending"], msg=c8)


if __name__ == "__main__":
    unittest.main()
