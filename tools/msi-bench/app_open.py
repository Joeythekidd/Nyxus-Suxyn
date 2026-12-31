#!/usr/bin/env python3
"""app_open.py - click-to-first-picture latency benchmark for native desktop apps (T-0333 / T-0302 / PRP-0535 step 1).

Measures IPC-to-first-painted-window latency (ms) per native app both at rest (idle) and under
controlled CPU load, reporting per-round timings, median, and p95.

Safety:
  * Refuses to touch a live desktop unless an empty `IS-BENCH` sentinel file exists beside this script
    (same guard as ab.py), except in `--dry-run` mode.
  * Zero shell=True, zero root/sudo, and every opened window and CPU load worker is cleaned up in finally:.
"""
from __future__ import annotations

import argparse
import glob
import json
import math
import os
import signal
import statistics
import subprocess
import sys
import time
from typing import Any, Callable

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_SENTINEL = os.path.join(HERE, "IS-BENCH")

DEFAULT_APPS = (
    "notes",
    "calendar",
    "hardware",
    "files",
    "media",
    "settings",
    "sysmon",
    "store",
)

# Friendly app name -> AppDoors.qml IpcHandler target
APP_TARGETS = {
    "settings": "qmlsettings",
    "qmlsettings": "qmlsettings",
    "notes": "notes",
    "calendar": "calendar",
    "hardware": "hardware",
    "files": "files",
    "media": "media",
    "sysmon": "sysmon",
    "store": "store",
    "clock": "clockapp",
    "clockapp": "clockapp",
    "calculator": "calculator",
    "condition": "condition",
    "reader": "reader",
    "editor": "editor",
    "mail": "mail",
    "viewer": "viewer",
    "archive": "archive",
    "weather": "weather",
    "help": "help",
}

# Bounded self-terminating CPU worker loop (zero shell=True; auto-stops if orphaned)
_WORKER_CODE = (
    "import sys, time; "
    "end = time.monotonic() + float(sys.argv[1]); "
    "x = 0\n"
    "while time.monotonic() < end:\n"
    "    for i in range(10000):\n"
    "        x = (x + i * i) & 0xFFFFFFFF\n"
)


def timestamp_12h() -> str:
    return time.strftime("%Y-%m-%d %I:%M:%S %p")


def require_bench(sentinel_path: str | None = None) -> None:
    path = sentinel_path if sentinel_path is not None else DEFAULT_SENTINEL
    if not os.path.isfile(path):
        sys.exit(
            "app_open.py opens live desktop windows: only for a computer marked as a test bench "
            "(missing sentinel file IS-BENCH)"
        )


def resolve_app_target(name: str) -> str:
    key = name.strip().lower()
    if key not in APP_TARGETS:
        known = ", ".join(sorted(set(APP_TARGETS)))
        raise ValueError(f"unknown app {name!r} (known: {known})")
    return APP_TARGETS[key]


def parse_apps(raw: str) -> list[str]:
    items = [part.strip().lower() for part in raw.split(",") if part.strip()]
    if not items:
        raise ValueError("--apps must name at least one app")
    seen: list[str] = []
    for item in items:
        resolve_app_target(item)
        if item not in seen:
            seen.append(item)
    return seen


def percentile(sorted_values: list[float], pct: float) -> float:
    """Linear-interpolated percentile (0..100) on a non-empty sorted list."""
    if not sorted_values:
        raise ValueError("percentile requires at least one sample")
    if len(sorted_values) == 1:
        return float(sorted_values[0])
    rank = (pct / 100.0) * (len(sorted_values) - 1)
    lo = int(math.floor(rank))
    hi = int(math.ceil(rank))
    if lo == hi:
        return float(sorted_values[lo])
    frac = rank - lo
    return float(sorted_values[lo] + (sorted_values[hi] - sorted_values[lo]) * frac)


def summarize_samples(samples_ms: list[float | None]) -> dict[str, Any]:
    """Aggregate round timings into min, median, p95, max, and timeout counts."""
    valid = [round(float(v), 2) for v in samples_ms if v is not None]
    timeouts = sum(1 for v in samples_ms if v is None)
    if not valid:
        return {
            "rounds": 0,
            "timeouts": timeouts,
            "samples_ms": [],
            "min_ms": None,
            "median_ms": None,
            "p95_ms": None,
            "max_ms": None,
        }
    ordered = sorted(valid)
    return {
        "rounds": len(valid),
        "timeouts": timeouts,
        "samples_ms": valid,
        "min_ms": round(ordered[0], 2),
        "median_ms": round(float(statistics.median(ordered)), 2),
        "p95_ms": round(percentile(ordered, 95.0), 2),
        "max_ms": round(ordered[-1], 2),
    }


def _read_text(path: str) -> str:
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            return fh.read()
    except OSError:
        return ""


def find_shell_pid() -> int:
    """Locate the live Quickshell desktop shell PID (not lock screen or polkit)."""
    for proc_dir in glob.glob("/proc/[0-9]*"):
        stat = _read_text(proc_dir + "/stat")
        if not stat or ")" not in stat:
            continue
        comm = stat[stat.index("(") + 1 : stat.rindex(")")]
        if comm not in ("qs", "quickshell"):
            continue
        rest = stat[stat.rindex(")") + 2 :].split()
        if len(rest) < 2:
            continue
        pid = int(os.path.basename(proc_dir))
        ppid = int(rest[1])
        cmdline = _read_text(f"/proc/{pid}/cmdline")
        parent_cmd = _read_text(f"/proc/{ppid}/cmdline")
        if "polkit-agent" in cmdline:
            continue
        if "nyxus-shell-supervisor" in parent_cmd:
            return pid
    raise RuntimeError("could not find running desktop shell PID in /proc")


def list_mapped_window_addresses(timeout_s: float = 3.0) -> set[str]:
    """Return Hyprland window addresses that are currently mapped with non-zero size."""
    res = subprocess.run(
        ["hyprctl", "clients", "-j"],
        capture_output=True,
        text=True,
        timeout=timeout_s,
        check=False,
    )
    if res.returncode != 0 or not res.stdout.strip():
        return set()
    try:
        clients = json.loads(res.stdout)
    except ValueError:
        return set()
    addrs: set[str] = set()
    for client in clients:
        if not isinstance(client, dict):
            continue
        addr = str(client.get("address", ""))
        mapped = client.get("mapped", True)
        hidden = client.get("hidden", False)
        size = client.get("size") or [0, 0]
        width = size[0] if len(size) >= 2 else 0
        height = size[1] if len(size) >= 2 else 0
        if addr and mapped and not hidden and width > 0 and height > 0:
            addrs.add(addr)
    return addrs


def qs_ipc_call(shell_pid: int, target: str, method: str, timeout_s: float = 5.0) -> str:
    res = subprocess.run(
        ["qs", "ipc", "--pid", str(shell_pid), "call", target, method],
        capture_output=True,
        text=True,
        timeout=timeout_s,
        check=False,
    )
    if res.returncode != 0:
        detail = (res.stderr or res.stdout).strip()
        raise RuntimeError(f"qs ipc call {target} {method} failed (rc={res.returncode}): {detail}")
    return res.stdout.strip()


class CpuLoadPool:
    """Controlled, bounded CPU load workers with guaranteed cleanup on exit or error."""

    def __init__(
        self,
        workers: int,
        max_seconds: float = 300.0,
        ramp_s: float = 0.15,
        python_exe: str | None = None,
    ) -> None:
        if workers < 1:
            raise ValueError("workers must be >= 1")
        if max_seconds <= 0:
            raise ValueError("max_seconds must be > 0")
        self.workers = workers
        self.max_seconds = max_seconds
        self.ramp_s = ramp_s
        self.python_exe = python_exe or sys.executable
        self.procs: list[subprocess.Popen[bytes]] = []

    def start(self) -> None:
        if self.procs:
            return
        try:
            for _ in range(self.workers):
                proc = subprocess.Popen(
                    [self.python_exe, "-c", _WORKER_CODE, str(self.max_seconds)],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
                self.procs.append(proc)
            if self.ramp_s > 0:
                time.sleep(self.ramp_s)
        except Exception:
            self.stop()
            raise

    def stop(self) -> None:
        procs = list(self.procs)
        self.procs = []
        for proc in procs:
            if proc.poll() is None:
                try:
                    proc.terminate()
                except OSError:
                    pass
        deadline = time.monotonic() + 2.0
        for proc in procs:
            remaining = max(0.05, deadline - time.monotonic())
            try:
                proc.wait(timeout=remaining)
            except subprocess.TimeoutExpired:
                try:
                    proc.kill()
                except OSError:
                    pass
                try:
                    proc.wait(timeout=1.0)
                except subprocess.TimeoutExpired:
                    pass

    def __enter__(self) -> "CpuLoadPool":
        self.start()
        return self

    def __exit__(self, _exc_type: Any, _exc: Any, _tb: Any) -> None:
        self.stop()


class LiveDesktopProbe:
    """Real desktop backend using Quickshell IPC and Hyprland mapped clients."""

    def __init__(self, shell_pid: int | None = None, poll_ms: float = 10.0, settle_s: float = 0.4) -> None:
        self.shell_pid = shell_pid if shell_pid is not None else find_shell_pid()
        self.poll_s = max(0.002, poll_ms / 1000.0)
        self.settle_s = max(0.0, settle_s)

    def dismiss(self, target: str) -> None:
        try:
            qs_ipc_call(self.shell_pid, target, "dismiss", timeout_s=3.0)
        except (OSError, RuntimeError, subprocess.TimeoutExpired):
            pass

    def measure_open_ms(self, target: str, timeout_s: float) -> float | None:
        """Open app via IPC and time until a new mapped window appears; always dismisses in finally."""
        self.dismiss(target)
        if self.settle_s > 0:
            time.sleep(self.settle_s)
        before = list_mapped_window_addresses()
        try:
            t0 = time.monotonic()
            qs_ipc_call(self.shell_pid, target, "engage", timeout_s=min(timeout_s, 5.0))
            deadline = t0 + timeout_s
            while time.monotonic() < deadline:
                now = list_mapped_window_addresses(timeout_s=min(2.0, max(0.2, deadline - time.monotonic())))
                if now - before:
                    return round((time.monotonic() - t0) * 1000.0, 2)
                time.sleep(self.poll_s)
            return None
        finally:
            self.dismiss(target)
            if self.settle_s > 0:
                time.sleep(min(self.settle_s, 0.25))


class DryRunProbe:
    """Offline probe for --dry-run validation (never touches live desktop)."""

    def measure_open_ms(self, target: str, timeout_s: float, load_mode: str = "idle", round_idx: int = 0) -> float:
        _ = timeout_s
        base = 25.0 + (sum(ord(ch) for ch in target) % 25)
        bump = 18.0 if load_mode == "busy" else 0.0
        return round(base + bump + round_idx * 1.5, 2)


def run_benchmark(
    apps: list[str],
    rounds: int = 3,
    load_mode: str = "both",
    timeout_s: float = 10.0,
    load_workers: int = 2,
    measure_fn: Callable[[str, str, int, float], float | None] | None = None,
    load_pool_factory: Callable[[int], CpuLoadPool] | None = None,
    label: str = "",
    dry_run: bool = False,
) -> dict[str, Any]:
    """Run idle and/or busy open-latency measurements across apps with guaranteed load cleanup."""
    if rounds < 1:
        raise ValueError("rounds must be >= 1")
    if timeout_s <= 0:
        raise ValueError("timeout_s must be > 0")
    if load_mode not in ("idle", "busy", "both"):
        raise ValueError("load_mode must be one of: idle, busy, both")
    if load_workers < 1:
        raise ValueError("load_workers must be >= 1")

    modes = ["idle", "busy"] if load_mode == "both" else [load_mode]
    results: dict[str, dict[str, Any]] = {
        app: {"target": resolve_app_target(app)} for app in apps
    }

    if measure_fn is None:
        if dry_run:
            dry_probe = DryRunProbe()
            measure_fn = lambda target, mode, idx, t_s: dry_probe.measure_open_ms(target, t_s, mode, idx)
        else:
            live_probe = LiveDesktopProbe()
            measure_fn = lambda target, _mode, _idx, t_s: live_probe.measure_open_ms(target, t_s)

    pool_factory = load_pool_factory or (lambda w: CpuLoadPool(workers=w))

    for mode in modes:
        if mode == "busy" and not dry_run:
            with pool_factory(load_workers):
                for app in apps:
                    target = results[app]["target"]
                    samples = [measure_fn(target, mode, idx, timeout_s) for idx in range(rounds)]
                    results[app][mode] = summarize_samples(samples)
        else:
            for app in apps:
                target = results[app]["target"]
                samples = [measure_fn(target, mode, idx, timeout_s) for idx in range(rounds)]
                results[app][mode] = summarize_samples(samples)

    return {
        "kind": "app_open",
        "label": label,
        "at": timestamp_12h(),
        "dry_run": dry_run,
        "rounds": rounds,
        "load_mode": load_mode,
        "load_workers": load_workers,
        "timeout_s": timeout_s,
        "apps": results,
    }


def default_load_workers() -> int:
    cpus = os.cpu_count() or 2
    return max(1, min(4, cpus // 2))


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(
        description="Measure click/IPC-to-first-painted-window latency (ms) per native app."
    )
    ap.add_argument(
        "--apps",
        default=",".join(DEFAULT_APPS),
        help="Comma-separated native app names (default: %(default)s)",
    )
    ap.add_argument("--rounds", type=int, default=3, help="Measured rounds per app and load mode (default: 3)")
    ap.add_argument(
        "--load",
        choices=("idle", "busy", "both"),
        default="both",
        help="Run at rest (idle), under controlled CPU load (busy), or both (default: both)",
    )
    ap.add_argument(
        "--load-workers",
        type=int,
        default=default_load_workers(),
        help="Number of bounded CPU worker processes during busy mode",
    )
    ap.add_argument("--timeout", type=float, default=10.0, help="Per-round timeout in seconds (default: 10)")
    ap.add_argument("--settle", type=float, default=0.4, help="Settle pause in seconds between rounds (default: 0.4)")
    ap.add_argument("--poll-ms", type=float, default=10.0, help="Window poll interval in ms (default: 10)")
    ap.add_argument("--out", default="", help="Optional JSONL file path to append the benchmark record")
    ap.add_argument("--label", default="", help="Optional run label")
    ap.add_argument(
        "--dry-run",
        action="store_true",
        help="Validate configuration and emit offline stub timings without touching the desktop",
    )
    return ap


def main(argv: list[str] | None = None, sentinel_path: str | None = None) -> int:
    ap = build_parser()
    args = ap.parse_args(argv)

    try:
        apps = parse_apps(args.apps)
        if args.rounds < 1:
            raise ValueError("--rounds must be >= 1")
        if args.timeout <= 0:
            raise ValueError("--timeout must be > 0")
        if args.load_workers < 1:
            raise ValueError("--load-workers must be >= 1")
        if args.settle < 0:
            raise ValueError("--settle must be >= 0")
        if args.poll_ms <= 0:
            raise ValueError("--poll-ms must be > 0")
    except ValueError as exc:
        print(f"app_open.py: {exc}", file=sys.stderr)
        return 2

    if not args.dry_run:
        require_bench(sentinel_path)

    for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
        signal.signal(sig, lambda *_: sys.exit(130))

    measure_fn: Callable[[str, str, int, float], float | None] | None = None
    if not args.dry_run:
        probe = LiveDesktopProbe(poll_ms=args.poll_ms, settle_s=args.settle)
        measure_fn = lambda target, _mode, _idx, t_s: probe.measure_open_ms(target, t_s)

    report = run_benchmark(
        apps=apps,
        rounds=args.rounds,
        load_mode=args.load,
        timeout_s=args.timeout,
        load_workers=args.load_workers,
        measure_fn=measure_fn,
        label=args.label,
        dry_run=args.dry_run,
    )

    line = json.dumps(report)
    if args.out:
        out_dir = os.path.dirname(os.path.abspath(args.out))
        if out_dir:
            os.makedirs(out_dir, exist_ok=True)
        with open(args.out, "a", encoding="utf-8") as fh:
            fh.write(line + "\n")
    print(line)
    return 0


if __name__ == "__main__":
    sys.exit(main())
