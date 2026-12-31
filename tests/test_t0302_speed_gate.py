#!/usr/bin/env python3
"""T-0302 / T-0333: offline unit tests for the speed regression gate and click-to-first-picture benchmark.

100% offline and safe: never touches a live desktop, Hyprland, or Quickshell IPC.
Run: python3 -m unittest -v tests/test_t0302_speed_gate.py
"""
from __future__ import annotations

import ast
import copy
import importlib.util
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parent.parent
APP_OPEN_PATH = REPO / "tools/msi-bench/app_open.py"
GATE_PATH = REPO / "tools/msi-bench/gate.py"
sys.dont_write_bytecode = True


def load_module(path: Path, name: str):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(mod)
    return mod


def sample_report(
    cpu: float = 3.4,
    gpu: float = 55.0,
    rss: float = 740.0,
    idle_apps: dict[str, float] | None = None,
    busy_apps: dict[str, float] | None = None,
) -> dict:
    return {
        "schema_version": 1,
        "recorded_at": "2026-12-29 02:15:00 AM",
        "commit": "38b2acfe",
        "metrics": {
            "idle_cpu_pct": cpu,
            "idle_gpu_pct": gpu,
            "shell_rss_mib": rss,
            "app_open_idle_ms": dict(idle_apps if idle_apps is not None else {"notes": 45.0, "calendar": 200.0}),
            "app_open_busy_ms": dict(busy_apps if busy_apps is not None else {"notes": 80.0, "calendar": 300.0}),
        },
    }


class TestSpeedGate(unittest.TestCase):
    def setUp(self) -> None:
        self.gate = load_module(GATE_PATH, "bench_gate")
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.base_path = Path(self.tmp.name) / "baseline.json"
        self.cand_path = Path(self.tmp.name) / "candidate.json"

    def _write_json(self, path: Path, payload: object) -> Path:
        path.write_text(json.dumps(payload), encoding="utf-8")
        return path

    def _run_gate(self, *args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [sys.executable, str(GATE_PATH), *args],
            capture_output=True,
            text=True,
            check=False,
        )

    def test_passes_within_relative_and_absolute_noise_margins(self) -> None:
        # CPU 3.4 -> abs floor 1.5 > 15% (0.51), so +1.2 (4.6) passes
        # GPU 55.0 -> rel 15% (8.25) > abs floor 3.0, so +7.5 (62.5) passes
        # RSS 740 -> rel 10% (74.0) > abs floor 32.0, so +60.0 (800.0) passes
        # notes idle 45 -> abs floor 15.0 > 10% (4.5), so +14.0 (59.0) passes
        # calendar idle 200 -> rel 10% (20.0) > abs floor 15.0, so +19.0 (219.0) passes
        # notes busy 80 -> abs floor 15.0 > 10% (8.0), so +14.5 (94.5) passes
        # calendar busy 300 -> rel 10% (30.0) > abs floor 15.0, so +29.0 (329.0) passes
        base = sample_report()
        cand = sample_report(
            cpu=4.6,
            gpu=62.5,
            rss=800.0,
            idle_apps={"notes": 59.0, "calendar": 219.0},
            busy_apps={"notes": 94.5, "calendar": 329.0},
        )
        verdict = self.gate.evaluate_gate(base, cand)
        self.assertEqual(verdict["status"], "PASS")
        self.assertEqual(verdict["exit_code"], 0)
        self.assertEqual(verdict["summary"]["failed"], 0)
        self.assertEqual(verdict["summary"]["passed"], 7)

    def test_catches_real_regression_on_every_metric_category(self) -> None:
        base = sample_report()
        cases = [
            ("idle_cpu_pct", sample_report(cpu=5.5)),
            ("idle_gpu_pct", sample_report(gpu=66.0)),
            ("shell_rss_mib", sample_report(rss=830.0)),
            ("app_open_idle_ms.notes", sample_report(idle_apps={"notes": 65.0, "calendar": 200.0})),
            ("app_open_busy_ms.calendar", sample_report(busy_apps={"notes": 80.0, "calendar": 345.0})),
        ]
        for expected_metric, cand in cases:
            with self.subTest(metric=expected_metric):
                verdict = self.gate.evaluate_gate(base, cand, retries=0)
                self.assertEqual(verdict["status"], "FAIL")
                self.assertEqual(verdict["exit_code"], 1)
                failed = [m["name"] for m in verdict["metrics"] if m["status"] == "FAIL"]
                self.assertEqual(failed, [expected_metric])

    def test_repeat_on_fail_recovers_transient_spike(self) -> None:
        base = sample_report()
        spike = sample_report(cpu=7.0, idle_apps={"notes": 95.0, "calendar": 200.0})
        clean_retry = sample_report(cpu=3.6, idle_apps={"notes": 47.0, "calendar": 202.0})
        calls: list[tuple[int, list[str]]] = []

        def runner(attempt_num: int, failed_names: list[str]) -> dict:
            calls.append((attempt_num, list(failed_names)))
            return clean_retry

        verdict = self.gate.evaluate_gate(base, spike, retries=1, retry_runner=runner)
        self.assertEqual(verdict["status"], "RECOVERED_ON_RETRY")
        self.assertEqual(verdict["exit_code"], 0)
        self.assertEqual(verdict["retries_used"], 1)
        self.assertEqual(calls, [(2, ["idle_cpu_pct", "app_open_idle_ms.notes"])])
        by_name = {m["name"]: m for m in verdict["metrics"]}
        self.assertEqual(by_name["idle_cpu_pct"]["status"], "RECOVERED_ON_RETRY")
        self.assertEqual(by_name["idle_cpu_pct"]["attempt_1"], 7.0)
        self.assertEqual(by_name["idle_cpu_pct"]["attempt_2"], 3.6)
        self.assertEqual(by_name["app_open_idle_ms.notes"]["status"], "RECOVERED_ON_RETRY")
        self.assertEqual(by_name["app_open_idle_ms.notes"]["attempt_1"], 95.0)
        self.assertEqual(by_name["app_open_idle_ms.notes"]["attempt_2"], 47.0)

    def test_repeat_on_fail_still_fails_persistent_regression(self) -> None:
        base = sample_report()
        bad1 = sample_report(rss=860.0)
        bad2 = sample_report(rss=855.0)
        self._write_json(self.base_path, base)
        self._write_json(self.cand_path, bad1)
        retry_path = self._write_json(Path(self.tmp.name) / "retry.json", bad2)

        res = self._run_gate(
            "--baseline", str(self.base_path),
            "--candidate", str(self.cand_path),
            "--retry-candidate", str(retry_path),
            "--json",
        )
        self.assertEqual(res.returncode, 1)
        verdict = json.loads(res.stdout)
        self.assertEqual(verdict["status"], "FAIL")
        self.assertEqual(verdict["retries_used"], 1)
        rss_row = next(m for m in verdict["metrics"] if m["name"] == "shell_rss_mib")
        self.assertEqual(rss_row["attempt_1"], 860.0)
        self.assertEqual(rss_row["attempt_2"], 855.0)
        self.assertEqual(rss_row["delta"], 115.0)
        self.assertEqual(rss_row["allowed_delta"], 74.0)
        self.assertEqual(rss_row["status"], "FAIL")

    def test_waiver_reason_logs_reason_and_exits_zero(self) -> None:
        self._write_json(self.base_path, sample_report())
        self._write_json(self.cand_path, sample_report(rss=890.0))
        reason = "Intentional shader cache preload approved for smoothness"

        res = self._run_gate(
            "--baseline", str(self.base_path),
            "--candidate", str(self.cand_path),
            "--waiver-reason", reason,
            "--json",
        )
        self.assertEqual(res.returncode, 0)
        verdict = json.loads(res.stdout)
        self.assertEqual(verdict["status"], "WAIVED")
        self.assertTrue(verdict["waived"])
        self.assertEqual(verdict["waiver_reason"], reason)
        self.assertEqual(verdict["summary"]["failed"], 1)

        # Empty/whitespace waiver reason is rejected as usage error rc 2
        res_empty = self._run_gate(
            "--baseline", str(self.base_path),
            "--candidate", str(self.cand_path),
            "--waiver-reason", "   ",
        )
        self.assertEqual(res_empty.returncode, 2)

    def test_malformed_or_missing_inputs_return_rc_2(self) -> None:
        self._write_json(self.cand_path, sample_report())

        # Missing baseline
        r_missing = self._run_gate("--baseline", str(Path(self.tmp.name) / "nope.json"), "--candidate", str(self.cand_path))
        self.assertEqual(r_missing.returncode, 2)

        # Malformed JSON baseline
        self.base_path.write_text("{broken json", encoding="utf-8")
        r_bad = self._run_gate("--baseline", str(self.base_path), "--candidate", str(self.cand_path))
        self.assertEqual(r_bad.returncode, 2)

        # Negative metric rejected
        bad_metric = copy.deepcopy(sample_report())
        bad_metric["metrics"]["idle_cpu_pct"] = -1.0
        self._write_json(self.base_path, bad_metric)
        r_neg = self._run_gate("--baseline", str(self.base_path), "--candidate", str(self.cand_path))
        self.assertEqual(r_neg.returncode, 2)

        # No overlapping metrics rejected
        self._write_json(self.base_path, {"metrics": {"idle_cpu_pct": 2.0}})
        self._write_json(self.cand_path, {"metrics": {"shell_rss_mib": 700.0}})
        r_disjoint = self._run_gate("--baseline", str(self.base_path), "--candidate", str(self.cand_path))
        self.assertEqual(r_disjoint.returncode, 2)

    def test_write_baseline_from_jsonl_and_markdown_json_outputs(self) -> None:
        measure_jsonl = Path(self.tmp.name) / "measure.jsonl"
        open_jsonl = Path(self.tmp.name) / "open.jsonl"
        measure_row = {
            "label": "cand",
            "at": "2026-12-29 02:20:00 AM",
            "total_pct": 3.2,
            "gpu_awake_pct": 54.0,
            "mem_mb": {"shell": {"Pss": 730, "Pss_Anon": 610}},
            "quiet": True,
        }
        open_row = {
            "kind": "app_open",
            "at": "2026-12-29 02:21:00 AM",
            "apps": {
                "notes": {"target": "notes", "idle": {"median_ms": 44.0}, "busy": {"median_ms": 79.0}},
                "files": {"target": "files", "idle": {"median_ms": 36.0}, "busy": {"median_ms": 62.0}},
            },
        }
        measure_jsonl.write_text(json.dumps(measure_row) + "\n", encoding="utf-8")
        open_jsonl.write_text(json.dumps(open_row) + "\n", encoding="utf-8")

        res_write = self._run_gate(
            "--write-baseline", str(self.base_path),
            "--measure-jsonl", str(measure_jsonl),
            "--app-open-jsonl", str(open_jsonl),
            "--commit", "38b2acfe",
            "--json",
        )
        self.assertEqual(res_write.returncode, 0)
        written = json.loads(self.base_path.read_text(encoding="utf-8"))
        self.assertEqual(written["schema_version"], 1)
        self.assertRegex(written["recorded_at"], r"\b(AM|PM)$")
        self.assertEqual(written["metrics"]["idle_cpu_pct"], 3.2)
        self.assertEqual(written["metrics"]["shell_rss_mib"], 730.0)
        self.assertEqual(written["metrics"]["app_open_idle_ms"]["notes"], 44.0)

        res_md = self._run_gate(
            "--baseline", str(self.base_path),
            "--measure-jsonl", str(measure_jsonl),
            "--app-open-jsonl", str(open_jsonl),
            "--markdown",
        )
        self.assertEqual(res_md.returncode, 0)
        self.assertIn("## Speed Regression Gate: PASS", res_md.stdout)
        self.assertIn("| Metric | Baseline | Attempt 1 | Attempt 2 | Delta | Allowed Margin | Status |", res_md.stdout)
        self.assertIn("`app_open_busy_ms.notes`", res_md.stdout)

    def test_retry_cmd_recovers_via_subprocess_without_shell(self) -> None:
        self._write_json(self.base_path, sample_report())
        self._write_json(self.cand_path, sample_report(idle_apps={"notes": 120.0, "calendar": 200.0}))
        retry_doc = self._write_json(Path(self.tmp.name) / "fresh.json", sample_report(idle_apps={"notes": 48.0, "calendar": 201.0}))
        retry_cmd = f"{sys.executable} -c 'import pathlib; print(pathlib.Path(\"{retry_doc}\").read_text())'"

        res = self._run_gate(
            "--baseline", str(self.base_path),
            "--candidate", str(self.cand_path),
            "--retry-cmd", retry_cmd,
            "--json",
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        verdict = json.loads(res.stdout)
        self.assertEqual(verdict["status"], "RECOVERED_ON_RETRY")
        self.assertEqual(verdict["retries_used"], 1)


class TestAppOpenBenchmark(unittest.TestCase):
    def setUp(self) -> None:
        self.app_open = load_module(APP_OPEN_PATH, "bench_app_open")
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)

    def test_refuses_to_run_without_is_bench_sentinel(self) -> None:
        self.assertFalse((REPO / "tools/msi-bench/IS-BENCH").exists())
        res = subprocess.run(
            [sys.executable, str(APP_OPEN_PATH), "--apps", "notes", "--rounds", "1", "--load", "idle"],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("IS-BENCH", res.stderr)

    def test_dry_run_works_offline_and_writes_jsonl(self) -> None:
        out_path = Path(self.tmp.name) / "out.jsonl"
        res = subprocess.run(
            [
                sys.executable,
                str(APP_OPEN_PATH),
                "--dry-run",
                "--apps",
                "notes,settings",
                "--rounds",
                "3",
                "--load",
                "both",
                "--out",
                str(out_path),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        row = json.loads(res.stdout)
        self.assertTrue(row["dry_run"])
        self.assertRegex(row["at"], r"\b(AM|PM)$")
        self.assertEqual(row["apps"]["settings"]["target"], "qmlsettings")
        self.assertEqual(row["apps"]["notes"]["idle"]["rounds"], 3)
        self.assertEqual(row["apps"]["notes"]["busy"]["rounds"], 3)
        self.assertEqual(len(out_path.read_text(encoding="utf-8").splitlines()), 1)

    def test_aggregates_multi_round_idle_and_busy_median_and_p95(self) -> None:
        scripted = {
            ("notes", "idle"): [40.0, 50.0, 100.0, 60.0],
            ("notes", "busy"): [80.0, None, 120.0, 100.0],
            ("qmlsettings", "idle"): [30.0, 32.0, 34.0, 36.0],
            ("qmlsettings", "busy"): [70.0, 75.0, 90.0, 85.0],
        }

        def fake_measure(target: str, mode: str, idx: int, _timeout_s: float):
            return scripted[(target, mode)][idx]

        class DummyPool:
            def __init__(self, _workers: int) -> None:
                self.entered = False
                self.exited = False

            def __enter__(self):
                self.entered = True
                return self

            def __exit__(self, _t, _e, _tb):
                self.exited = True

        pools: list[DummyPool] = []

        def make_pool(w: int) -> DummyPool:
            p = DummyPool(w)
            pools.append(p)
            return p

        report = self.app_open.run_benchmark(
            apps=["notes", "settings"],
            rounds=4,
            load_mode="both",
            timeout_s=5.0,
            load_workers=2,
            measure_fn=fake_measure,
            load_pool_factory=make_pool,
        )
        self.assertEqual(len(pools), 1)
        self.assertTrue(pools[0].entered and pools[0].exited)

        notes_idle = report["apps"]["notes"]["idle"]
        # sorted [40, 50, 60, 100] -> median 55.0, p95 at rank 0.95*3=2.85 -> 60 + 0.85*40 = 94.0
        self.assertEqual(notes_idle["rounds"], 4)
        self.assertEqual(notes_idle["timeouts"], 0)
        self.assertEqual(notes_idle["median_ms"], 55.0)
        self.assertEqual(notes_idle["p95_ms"], 94.0)

        notes_busy = report["apps"]["notes"]["busy"]
        # sorted valid [80, 100, 120], 1 timeout -> median 100.0, p95 at rank 0.95*2=1.9 -> 100 + 0.9*20 = 118.0
        self.assertEqual(notes_busy["rounds"], 3)
        self.assertEqual(notes_busy["timeouts"], 1)
        self.assertEqual(notes_busy["median_ms"], 100.0)
        self.assertEqual(notes_busy["p95_ms"], 118.0)

    def test_cpu_load_pool_cleans_up_workers_in_finally_on_error(self) -> None:
        spawned_pids: list[int] = []
        pool = self.app_open.CpuLoadPool(workers=2, max_seconds=30.0, ramp_s=0.05)

        def boom(_target: str, _mode: str, _idx: int, _timeout_s: float):
            spawned_pids.extend(p.pid for p in pool.procs)
            raise RuntimeError("simulated probe failure")

        with self.assertRaises(RuntimeError):
            self.app_open.run_benchmark(
                apps=["notes"],
                rounds=1,
                load_mode="busy",
                timeout_s=2.0,
                load_workers=2,
                measure_fn=boom,
                load_pool_factory=lambda _w: pool,
            )

        self.assertEqual(len(spawned_pids), 2)
        self.assertEqual(pool.procs, [])
        for pid in spawned_pids:
            with self.assertRaises(ProcessLookupError):
                os.kill(pid, 0)

    def test_live_probe_dismisses_window_in_finally_on_timeout(self) -> None:
        dismissed: list[str] = []
        engaged: list[str] = []

        def fake_ipc(_pid: int, target: str, method: str, timeout_s: float = 5.0) -> str:
            _ = timeout_s
            if method == "dismiss":
                dismissed.append(target)
            elif method == "engage":
                engaged.append(target)
            return "ok"

        probe = self.app_open.LiveDesktopProbe(shell_pid=12345, poll_ms=5.0, settle_s=0.0)
        with mock.patch.object(self.app_open, "qs_ipc_call", side_effect=fake_ipc), mock.patch.object(
            self.app_open, "list_mapped_window_addresses", return_value={"0x1"}
        ):
            elapsed = probe.measure_open_ms("notes", timeout_s=0.03)

        self.assertIsNone(elapsed)
        self.assertEqual(engaged, ["notes"])
        self.assertEqual(dismissed, ["notes", "notes"])

    def test_no_shell_true_or_sudo_in_new_tools(self) -> None:
        for path in (APP_OPEN_PATH, GATE_PATH):
            src = path.read_text(encoding="utf-8")
            tree = ast.parse(src, filename=str(path))
            for node in ast.walk(tree):
                if isinstance(node, ast.Call):
                    for kw in node.keywords:
                        if kw.arg == "shell":
                            self.assertFalse(
                                isinstance(kw.value, ast.Constant) and kw.value.value is True,
                                f"found shell=True call in {path}",
                            )
            self.assertNotRegex(src, r'\[\s*"sudo"')
            self.assertNotRegex(src, r'\[\s*"pkexec"')
            self.assertIsNone(re.search(r"\b2>/dev/null\b", src))


if __name__ == "__main__":
    unittest.main(verbosity=2)
