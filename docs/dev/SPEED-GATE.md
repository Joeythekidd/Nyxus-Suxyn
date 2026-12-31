# Speed regression gate

Repeatable before-landing performance check (PRP-0538 + PRP-0535 step 1) built on top of the bench scripts (`measure.py`, `app_open.py`, and `gate.py`).

**Rule in one line: slower or heavier than before does not land without a written reason.**

## What the gate measures

| Metric | Source | Unit | What it guards |
|---|---|---|---|
| `idle_cpu_pct` | `measure.py` (`total_pct`) | `%` | Whole-system CPU use at rest |
| `idle_gpu_pct` | `measure.py` (`gpu_awake_pct`) | `%` | Render engine awake share at rest |
| `shell_rss_mib` | `measure.py` (`mem_mb.shell.Pss`) | `MiB` | Desktop shell memory footprint |
| `app_open_idle_ms.<app>` | `app_open.py` (`idle.median_ms`) | `ms` | Click/IPC-to-first-painted-window latency at rest |
| `app_open_busy_ms.<app>` | `app_open.py` (`busy.median_ms`) | `ms` | Click/IPC-to-first-painted-window latency under controlled CPU load |

Default apps measured by `app_open.py`: `notes`, `calendar`, `hardware`, `files`, `media`, `settings`, `sysmon`, `store` (3 rounds each, reporting `min_ms`, `median_ms`, `p95_ms`, and `max_ms`).

## Machine safety (`IS-BENCH` sentinel)

Shared or busy developer machines produce noisy numbers and must never have apps opened or closed automatically.

- `app_open.py` checks for an empty sentinel file named `IS-BENCH` in its own directory (the same guard used by `ab.py`).
- On any computer without `IS-BENCH`, `app_open.py` exits non-zero before touching Hyprland or Quickshell IPC.
- Use `--dry-run` to test CLI options and output formatting offline without creating `IS-BENCH`.
- Every opened window is dismissed in a `finally:` block, and busy-mode CPU workers have both a `finally:` terminator and a built-in wall-clock ceiling so no background process is left behind.

## Baseline JSON schema

A baseline saved by `gate.py --write-baseline` uses schema version 1 and 12-hour AM/PM timestamps:

```json
{
  "schema_version": 1,
  "recorded_at": "2026-12-29 02:30:00 AM",
  "commit": "38b2acfe",
  "label": "ship-baseline",
  "metrics": {
    "idle_cpu_pct": 3.4,
    "idle_gpu_pct": 58.0,
    "shell_rss_mib": 742.0,
    "app_open_idle_ms": {
      "notes": 45.0,
      "calendar": 52.0,
      "files": 38.0
    },
    "app_open_busy_ms": {
      "notes": 78.0,
      "calendar": 89.0,
      "files": 64.0
    }
  }
}
```

`gate.py` also accepts raw `--measure-jsonl` + `--app-open-jsonl` files directly and normalizes them into the schema above.

## Noise margins

Normal readings swing slightly between runs. A metric fails only when it exceeds **both** the relative margin and the absolute floor (`allowed_delta = max(baseline * rel_pct / 100, abs_floor)`):

| Category | Relative margin | Absolute floor |
|---|---:|---:|
| `idle_cpu_pct` | `+15%` | `+1.5 %` |
| `idle_gpu_pct` | `+15%` | `+3.0 %` |
| `shell_rss_mib` | `+10%` | `+32 MiB` |
| `app_open_idle_ms` | `+10%` | `+15 ms` |
| `app_open_busy_ms` | `+10%` | `+15 ms` |

Pass `--margins custom-margins.json` to override any category's `rel_pct` or `abs_floor`.

## Repeat-on-fail workflow

A single transient host spike should not block a clean change:

1. Attempt 1 compares the candidate reading against the baseline.
2. If every metric is within margin, the gate exits `0` (`PASS`) immediately without retrying.
3. If any metric exceeds margin and a retry source (`--retry-cmd` or `--retry-candidate`) is configured with `--retries >= 1`, the gate re-measures and re-checks the failing metrics.
4. If the retry returns within margin, the metric is recorded as `RECOVERED_ON_RETRY` (with both attempt 1 and attempt 2 preserved in the report) and the gate exits `0`.
5. If the regression reproduces on retry, the gate exits `1` (`FAIL`).

## Waiver rule

If a change intentionally trades speed or memory for a justified feature or fix, pass an explicit reason:

```bash
python3 gate.py --baseline baseline.json --candidate candidate.json \
  --waiver-reason "Adds live thumbnail decode cache (+48 MiB PSS) approved on ticket"
```

The gate logs the full regression table and the waiver reason, marks the verdict `WAIVED`, and exits `0`. Passing an empty waiver reason fails with exit code `2`.

## Exit codes

| Code | Meaning |
|---:|---|
| `0` | `PASS`, `RECOVERED_ON_RETRY`, `WAIVED` (with logged reason), or baseline written |
| `1` | `FAIL` — regression exceeded noise margin and reproduced (no waiver) |
| `2` | Usage error or missing/malformed baseline, candidate, or margins input |

## Commands on the test laptop (`tools/msi-bench/`)

```bash
# Run from tools/msi-bench/ on a machine marked with IS-BENCH
touch IS-BENCH

# 1. Record rest metrics (keep screen awake, desktop not in 5-min rest)
python3 measure.py --seconds 15 --label baseline > /tmp/base-measure.jsonl

# 2. Record idle + busy click-to-first-picture latency across native apps
python3 app_open.py --rounds 3 --load both --label baseline --out /tmp/base-open.jsonl

# 3. Save the normalized baseline for the last landed commit
python3 gate.py --write-baseline baseline.json \
  --measure-jsonl /tmp/base-measure.jsonl \
  --app-open-jsonl /tmp/base-open.jsonl \
  --commit "$(git rev-parse --short HEAD)"

# 4. After a change, measure candidate and run the gate (with Markdown table or --json)
python3 measure.py --seconds 15 --label candidate > /tmp/cand-measure.jsonl
python3 app_open.py --rounds 3 --load both --label candidate --out /tmp/cand-open.jsonl
python3 gate.py --baseline baseline.json \
  --measure-jsonl /tmp/cand-measure.jsonl \
  --app-open-jsonl /tmp/cand-open.jsonl \
  --markdown
```

To test the tooling offline on a developer workstation without `IS-BENCH`:

```bash
# Run from tools/msi-bench/
python3 app_open.py --dry-run --apps notes,calendar,files --rounds 3 --load both
```
