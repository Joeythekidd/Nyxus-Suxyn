#!/usr/bin/env python3
"""gate.py - speed regression gate comparator (T-0333 / T-0302 / PRP-0538).

Compares a candidate measurement report (idle CPU %, idle GPU %, shell RSS MiB, and per-app
idle & busy click-to-first-picture latency in ms) against a saved baseline JSON.

Features:
  * Dual noise margins (relative % AND absolute floor) to absorb normal host jitter without hiding
    real regressions.
  * Repeat-on-fail: retries once (configurable --retries) when a live retry runner or command is
    provided, recording attempt 1, attempt 2, delta, margin, and PASS / FAIL / RECOVERED_ON_RETRY.
  * Explicit waiver rule (--waiver-reason): slower or heavier than before does not land without a
    logged reason.
  * Exit codes: 0 = PASS / RECOVERED_ON_RETRY / WAIVED, 1 = REGRESSION FAIL, 2 = usage/invalid input.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import shlex
import subprocess
import sys
import time
from typing import Any, Callable

SCHEMA_VERSION = 1

DEFAULT_MARGINS: dict[str, dict[str, float]] = {
    "idle_cpu_pct": {"rel_pct": 15.0, "abs_floor": 1.5},
    "idle_gpu_pct": {"rel_pct": 15.0, "abs_floor": 3.0},
    "shell_rss_mib": {"rel_pct": 10.0, "abs_floor": 32.0},
    "app_open_idle_ms": {"rel_pct": 10.0, "abs_floor": 15.0},
    "app_open_busy_ms": {"rel_pct": 10.0, "abs_floor": 15.0},
}

METRIC_UNITS: dict[str, str] = {
    "idle_cpu_pct": "%",
    "idle_gpu_pct": "%",
    "shell_rss_mib": "MiB",
    "app_open_idle_ms": "ms",
    "app_open_busy_ms": "ms",
}

SCALAR_KEYS = ("idle_cpu_pct", "idle_gpu_pct", "shell_rss_mib")
MAP_KEYS = ("app_open_idle_ms", "app_open_busy_ms")


class GateInputError(ValueError):
    """Raised when baseline, candidate, or margin input is missing or malformed."""


def timestamp_12h() -> str:
    return time.strftime("%Y-%m-%d %I:%M:%S %p")


def _validate_nonneg_number(value: Any, field: str) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise GateInputError(f"metric {field!r} must be a finite number, got {type(value).__name__}")
    num = float(value)
    if not math.isfinite(num) or num < 0:
        raise GateInputError(f"metric {field!r} must be finite and >= 0, got {value!r}")
    return num


def _read_json_file(path: str, role: str) -> Any:
    try:
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    except FileNotFoundError as exc:
        raise GateInputError(f"{role} file not found: {path}") from exc
    except OSError as exc:
        raise GateInputError(f"cannot read {role} file {path}: {exc}") from exc
    except ValueError as exc:
        raise GateInputError(f"malformed JSON in {role} file {path}: {exc}") from exc


def _read_last_jsonl_record(path: str, role: str) -> dict[str, Any]:
    try:
        with open(path, encoding="utf-8") as fh:
            lines = [ln.strip() for ln in fh if ln.strip()]
    except FileNotFoundError as exc:
        raise GateInputError(f"{role} file not found: {path}") from exc
    except OSError as exc:
        raise GateInputError(f"cannot read {role} file {path}: {exc}") from exc
    if not lines:
        raise GateInputError(f"{role} file is empty: {path}")
    try:
        row = json.loads(lines[-1])
    except ValueError as exc:
        raise GateInputError(f"malformed JSONL in {role} file {path}: {exc}") from exc
    if not isinstance(row, dict):
        raise GateInputError(f"{role} JSONL record must be an object")
    return row


def extract_from_measure_row(row: dict[str, Any]) -> dict[str, float]:
    """Extract idle CPU %, idle GPU %, and shell RSS/PSS MiB from a measure.py JSONL row."""
    out: dict[str, float] = {}
    if "total_pct" in row and row["total_pct"] is not None:
        out["idle_cpu_pct"] = _validate_nonneg_number(row["total_pct"], "measure.total_pct")
    if "gpu_awake_pct" in row and row["gpu_awake_pct"] is not None:
        out["idle_gpu_pct"] = _validate_nonneg_number(row["gpu_awake_pct"], "measure.gpu_awake_pct")
    mem_mb = row.get("mem_mb")
    if isinstance(mem_mb, dict):
        shell_mem = mem_mb.get("shell")
        if isinstance(shell_mem, dict):
            val = shell_mem.get("Pss")
            if val is None:
                val = shell_mem.get("Pss_Anon")
            if val is not None:
                out["shell_rss_mib"] = _validate_nonneg_number(val, "measure.mem_mb.shell.Pss")
    return out


def extract_from_app_open_row(row: dict[str, Any]) -> dict[str, dict[str, float]]:
    """Extract per-app median idle & busy open latency (ms) from an app_open.py JSONL row."""
    apps = row.get("apps")
    if not isinstance(apps, dict):
        raise GateInputError("app_open record missing 'apps' object")
    idle_map: dict[str, float] = {}
    busy_map: dict[str, float] = {}
    for app_name, entry in apps.items():
        if not isinstance(entry, dict):
            raise GateInputError(f"app_open.apps[{app_name!r}] must be an object")
        idle_block = entry.get("idle")
        if isinstance(idle_block, dict) and idle_block.get("median_ms") is not None:
            idle_map[app_name] = _validate_nonneg_number(
                idle_block["median_ms"], f"app_open.apps.{app_name}.idle.median_ms"
            )
        busy_block = entry.get("busy")
        if isinstance(busy_block, dict) and busy_block.get("median_ms") is not None:
            busy_map[app_name] = _validate_nonneg_number(
                busy_block["median_ms"], f"app_open.apps.{app_name}.busy.median_ms"
            )
    out: dict[str, dict[str, float]] = {}
    if idle_map:
        out["app_open_idle_ms"] = idle_map
    if busy_map:
        out["app_open_busy_ms"] = busy_map
    return out


def normalize_report(raw: Any, role: str = "report") -> dict[str, Any]:
    """Normalize a baseline or candidate JSON object into the canonical metrics dictionary."""
    if not isinstance(raw, dict):
        raise GateInputError(f"{role} must be a JSON object")

    source = raw.get("metrics") if isinstance(raw.get("metrics"), dict) else raw
    metrics: dict[str, Any] = {}

    if isinstance(raw.get("measure"), dict):
        metrics.update(extract_from_measure_row(raw["measure"]))
    if isinstance(raw.get("app_open"), dict):
        metrics.update(extract_from_app_open_row(raw["app_open"]))

    for key in SCALAR_KEYS:
        if key in source and source[key] is not None:
            metrics[key] = _validate_nonneg_number(source[key], f"{role}.{key}")

    for key in MAP_KEYS:
        if key in source and source[key] is not None:
            raw_map = source[key]
            if not isinstance(raw_map, dict):
                raise GateInputError(f"{role}.{key} must be an object mapping app -> ms")
            cleaned: dict[str, float] = {}
            for app_name, val in raw_map.items():
                if not isinstance(app_name, str) or not app_name.strip():
                    raise GateInputError(f"{role}.{key} contains empty app name")
                cleaned[app_name] = _validate_nonneg_number(val, f"{role}.{key}.{app_name}")
            metrics[key] = cleaned

    if not metrics:
        raise GateInputError(
            f"{role} contains no recognized metrics (expected any of {', '.join(SCALAR_KEYS + MAP_KEYS)})"
        )

    return {
        "schema_version": SCHEMA_VERSION,
        "recorded_at": str(raw.get("recorded_at") or raw.get("at") or timestamp_12h()),
        "commit": str(raw.get("commit", "")),
        "label": str(raw.get("label", "")),
        "metrics": metrics,
    }


def flatten_metrics(normalized: dict[str, Any]) -> dict[str, tuple[str, float]]:
    """Flatten normalized metrics into {metric_id: (category, value)}."""
    metrics = normalized["metrics"]
    flat: dict[str, tuple[str, float]] = {}
    for key in SCALAR_KEYS:
        if key in metrics:
            flat[key] = (key, float(metrics[key]))
    for key in MAP_KEYS:
        if key in metrics:
            for app_name in sorted(metrics[key]):
                flat[f"{key}.{app_name}"] = (key, float(metrics[key][app_name]))
    return flat


def merge_margins(overrides: dict[str, dict[str, float]] | None = None) -> dict[str, dict[str, float]]:
    margins = {k: dict(v) for k, v in DEFAULT_MARGINS.items()}
    if not overrides:
        return margins
    if not isinstance(overrides, dict):
        raise GateInputError("margins config must be a JSON object")
    for category, cfg in overrides.items():
        if category not in margins:
            raise GateInputError(f"unknown margin category: {category!r}")
        if not isinstance(cfg, dict):
            raise GateInputError(f"margin config for {category!r} must be an object")
        for field in ("rel_pct", "abs_floor"):
            if field in cfg:
                margins[category][field] = _validate_nonneg_number(cfg[field], f"margins.{category}.{field}")
    return margins


def evaluate_metric(
    name: str,
    category: str,
    baseline_val: float,
    candidate_val: float,
    margin_cfg: dict[str, float],
) -> dict[str, Any]:
    rel_pct = float(margin_cfg["rel_pct"])
    abs_floor = float(margin_cfg["abs_floor"])
    allowed_delta = max(baseline_val * (rel_pct / 100.0), abs_floor)
    limit = baseline_val + allowed_delta
    delta = candidate_val - baseline_val
    delta_pct = (delta / baseline_val * 100.0) if baseline_val > 0 else (0.0 if delta == 0 else float("inf"))
    regressed = candidate_val > limit + 1e-9
    return {
        "name": name,
        "category": category,
        "unit": METRIC_UNITS[category],
        "baseline": round(baseline_val, 3),
        "attempt_1": round(candidate_val, 3),
        "attempt_2": None,
        "attempts": [round(candidate_val, 3)],
        "final": round(candidate_val, 3),
        "delta": round(delta, 3),
        "delta_pct": None if not math.isfinite(delta_pct) else round(delta_pct, 2),
        "margin_rel_pct": round(rel_pct, 2),
        "margin_abs": round(abs_floor, 3),
        "allowed_delta": round(allowed_delta, 3),
        "limit": round(limit, 3),
        "status": "FAIL" if regressed else "PASS",
    }


def evaluate_gate(
    baseline_raw: dict[str, Any],
    candidate_raw: dict[str, Any],
    margins: dict[str, dict[str, float]] | None = None,
    retries: int = 1,
    retry_runner: Callable[[int, list[str]], dict[str, Any]] | None = None,
    waiver_reason: str | None = None,
) -> dict[str, Any]:
    """Compare candidate against baseline with dual noise margins, repeat-on-fail, and waiver support."""
    if retries < 0:
        raise GateInputError("--retries must be >= 0")

    waiver_clean: str | None = None
    if waiver_reason is not None:
        waiver_clean = waiver_reason.strip()
        if not waiver_clean:
            raise GateInputError("--waiver-reason cannot be empty")

    margin_map = merge_margins(margins)
    baseline = normalize_report(baseline_raw, role="baseline")
    candidate = normalize_report(candidate_raw, role="candidate")

    base_flat = flatten_metrics(baseline)
    cand_flat = flatten_metrics(candidate)

    shared_names = [name for name in base_flat if name in cand_flat]
    if not shared_names:
        raise GateInputError("no overlapping metrics between baseline and candidate")

    rows: list[dict[str, Any]] = []
    for name in shared_names:
        category, base_val = base_flat[name]
        _, cand_val = cand_flat[name]
        rows.append(evaluate_metric(name, category, base_val, cand_val, margin_map[category]))

    retries_used = 0
    failing = [row for row in rows if row["status"] == "FAIL"]

    while failing and retries_used < retries and retry_runner is not None:
        retries_used += 1
        failed_names = [row["name"] for row in failing]
        retry_raw = retry_runner(retries_used + 1, failed_names)
        retry_norm = normalize_report(retry_raw, role=f"retry attempt {retries_used + 1}")
        retry_flat = flatten_metrics(retry_norm)

        next_failing: list[dict[str, Any]] = []
        for row in failing:
            name = row["name"]
            if name not in retry_flat:
                next_failing.append(row)
                continue
            category, retry_val = retry_flat[name]
            reeval = evaluate_metric(name, category, row["baseline"], retry_val, margin_map[category])
            row["attempts"].append(round(retry_val, 3))
            if retries_used == 1:
                row["attempt_2"] = round(retry_val, 3)
            row["final"] = reeval["final"]
            row["delta"] = reeval["delta"]
            row["delta_pct"] = reeval["delta_pct"]
            if reeval["status"] == "PASS":
                row["status"] = "RECOVERED_ON_RETRY"
            else:
                row["status"] = "FAIL"
                next_failing.append(row)
        failing = next_failing

    failed_count = sum(1 for row in rows if row["status"] == "FAIL")
    recovered_count = sum(1 for row in rows if row["status"] == "RECOVERED_ON_RETRY")
    passed_count = sum(1 for row in rows if row["status"] == "PASS")

    waived = False
    if failed_count == 0:
        overall = "RECOVERED_ON_RETRY" if recovered_count > 0 else "PASS"
        exit_code = 0
    elif waiver_clean is not None:
        overall = "WAIVED"
        waived = True
        exit_code = 0
    else:
        overall = "FAIL"
        exit_code = 1

    return {
        "schema_version": SCHEMA_VERSION,
        "checked_at": timestamp_12h(),
        "status": overall,
        "exit_code": exit_code,
        "waived": waived,
        "waiver_reason": waiver_clean if waived else None,
        "retries_configured": retries,
        "retries_used": retries_used,
        "summary": {
            "total": len(rows),
            "passed": passed_count,
            "recovered_on_retry": recovered_count,
            "failed": failed_count,
        },
        "metrics": rows,
    }


def _fmt_num(value: float | None, unit: str) -> str:
    if value is None:
        return "-"
    return f"{value:.2f} {unit}"


def _fmt_delta(delta: float, delta_pct: float | None, unit: str) -> str:
    sign = "+" if delta > 0 else ""
    pct = f" ({sign}{delta_pct:.1f}%)" if delta_pct is not None else ""
    return f"{sign}{delta:.2f} {unit}{pct}"


def render_markdown(verdict: dict[str, Any]) -> str:
    lines = [
        f"## Speed Regression Gate: {verdict['status']}",
        "",
        f"Checked: {verdict['checked_at']} | Metrics: {verdict['summary']['total']} "
        f"(pass={verdict['summary']['passed']}, recovered={verdict['summary']['recovered_on_retry']}, "
        f"fail={verdict['summary']['failed']}) | Retries used: {verdict['retries_used']}",
        "",
        "| Metric | Baseline | Attempt 1 | Attempt 2 | Delta | Allowed Margin | Status |",
        "|---|---:|---:|---:|---:|---:|---|",
    ]
    for row in verdict["metrics"]:
        u = row["unit"]
        margin_txt = f"+{row['allowed_delta']:.2f} {u} (max {row['margin_rel_pct']:.0f}%, {row['margin_abs']:.1f} {u})"
        lines.append(
            f"| `{row['name']}` | {_fmt_num(row['baseline'], u)} | {_fmt_num(row['attempt_1'], u)} | "
            f"{_fmt_num(row['attempt_2'], u)} | {_fmt_delta(row['delta'], row['delta_pct'], u)} | "
            f"{margin_txt} | **{row['status']}** |"
        )
    if verdict["waived"]:
        lines.extend(["", f"> **WAIVED**: {verdict['waiver_reason']}"])
    return "\n".join(lines)


def write_baseline_atomic(path: str, normalized: dict[str, Any]) -> None:
    target = os.path.abspath(path)
    parent = os.path.dirname(target)
    if parent:
        os.makedirs(parent, exist_ok=True)
    tmp = f"{target}.tmp.{os.getpid()}"
    payload = (json.dumps(normalized, indent=2) + "\n").encode("utf-8")
    try:
        with open(tmp, "wb") as fh:
            fh.write(payload)
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp, target)
    except Exception:
        if os.path.exists(tmp):
            try:
                os.unlink(tmp)
            except OSError:
                pass
        raise


def load_candidate_from_args(args: argparse.Namespace) -> dict[str, Any]:
    if args.candidate:
        return _read_json_file(args.candidate, role="candidate")
    combined: dict[str, Any] = {}
    if args.measure_jsonl:
        combined["measure"] = _read_last_jsonl_record(args.measure_jsonl, role="measure JSONL")
    if args.app_open_jsonl:
        combined["app_open"] = _read_last_jsonl_record(args.app_open_jsonl, role="app_open JSONL")
    if not combined:
        raise GateInputError("provide --candidate <file> or --measure-jsonl / --app-open-jsonl")
    return combined


def make_retry_runner(args: argparse.Namespace) -> Callable[[int, list[str]], dict[str, Any]] | None:
    if args.retry_candidate:
        paths = list(args.retry_candidate)

        def _from_file(attempt_num: int, _failed: list[str]) -> dict[str, Any]:
            idx = min(attempt_num - 2, len(paths) - 1)
            return _read_json_file(paths[idx], role=f"retry candidate (attempt {attempt_num})")

        return _from_file

    if args.retry_cmd:
        cmd_argv = shlex.split(args.retry_cmd)
        if not cmd_argv:
            raise GateInputError("--retry-cmd cannot be empty")

        def _from_cmd(attempt_num: int, _failed: list[str]) -> dict[str, Any]:
            res = subprocess.run(
                cmd_argv,
                capture_output=True,
                text=True,
                timeout=args.retry_timeout,
                check=False,
            )
            if res.returncode != 0:
                detail = (res.stderr or res.stdout).strip()
                raise GateInputError(f"retry command failed on attempt {attempt_num} (rc={res.returncode}): {detail}")
            try:
                return json.loads(res.stdout)
            except ValueError as exc:
                raise GateInputError(f"retry command did not emit valid JSON on attempt {attempt_num}: {exc}") from exc

        return _from_cmd

    return None


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(
        description="Compare desktop speed metrics against a saved baseline with noise margins and repeat-on-fail."
    )
    ap.add_argument("--baseline", default="", help="Path to saved baseline JSON")
    ap.add_argument("--candidate", default="", help="Path to candidate measurement report JSON")
    ap.add_argument("--measure-jsonl", default="", help="Path to measure.py JSONL (alternative/complement to --candidate)")
    ap.add_argument("--app-open-jsonl", default="", help="Path to app_open.py JSONL (alternative/complement to --candidate)")
    ap.add_argument(
        "--write-baseline",
        default="",
        help="Write the validated candidate report as the new baseline JSON at this path and exit 0",
    )
    ap.add_argument("--margins", default="", help="Optional JSON file overriding per-category rel_pct / abs_floor margins")
    ap.add_argument("--retries", type=int, default=1, help="Repeat-on-fail retry count when a retry source is provided (default: 1)")
    ap.add_argument(
        "--retry-candidate",
        action="append",
        default=[],
        help="Path to a retry measurement JSON (repeatable) used when attempt 1 fails",
    )
    ap.add_argument(
        "--retry-cmd",
        default="",
        help="Command (parsed via shlex, zero shell=True) that prints a fresh candidate JSON on stdout when attempt 1 fails",
    )
    ap.add_argument("--retry-timeout", type=float, default=120.0, help="Timeout in seconds for --retry-cmd (default: 120)")
    ap.add_argument(
        "--waiver-reason",
        default=None,
        help="Explicit written reason allowing a regression to land (logged in report; exits 0)",
    )
    ap.add_argument("--json", action="store_true", dest="as_json", help="Emit structured JSON report")
    ap.add_argument("--markdown", action="store_true", dest="as_markdown", help="Emit Markdown comparison table")
    ap.add_argument("--commit", default="", help="Optional commit SHA metadata when writing a baseline")
    ap.add_argument("--label", default="", help="Optional label metadata when writing a baseline")
    return ap


def main(argv: list[str] | None = None) -> int:
    ap = build_parser()
    args = ap.parse_args(argv)

    if args.as_json and args.as_markdown:
        print("gate.py: choose either --json or --markdown, not both", file=sys.stderr)
        return 2

    try:
        candidate_raw = load_candidate_from_args(args)
        if args.write_baseline:
            normalized = normalize_report(candidate_raw, role="candidate")
            if args.commit:
                normalized["commit"] = args.commit
            if args.label:
                normalized["label"] = args.label
            write_baseline_atomic(args.write_baseline, normalized)
            if args.as_json:
                print(json.dumps({"status": "BASELINE_WRITTEN", "path": args.write_baseline, "baseline": normalized}))
            else:
                print(f"Baseline written to {args.write_baseline} ({normalized['recorded_at']})")
            return 0

        if not args.baseline:
            raise GateInputError("--baseline <file> is required unless --write-baseline is set")

        baseline_raw = _read_json_file(args.baseline, role="baseline")
        margins_override = _read_json_file(args.margins, role="margins") if args.margins else None
        retry_runner = make_retry_runner(args)
        verdict = evaluate_gate(
            baseline_raw=baseline_raw,
            candidate_raw=candidate_raw,
            margins=margins_override,
            retries=args.retries,
            retry_runner=retry_runner,
            waiver_reason=args.waiver_reason,
        )
    except GateInputError as exc:
        print(f"gate.py: {exc}", file=sys.stderr)
        return 2

    if args.as_json:
        print(json.dumps(verdict, indent=2))
    else:
        print(render_markdown(verdict))
    return int(verdict["exit_code"])


if __name__ == "__main__":
    sys.exit(main())
