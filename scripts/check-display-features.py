#!/usr/bin/env python3
"""Release checks for Display items 37, 44 and 58.

TRK-4221: monitor arrangement is the class of setting that can black out the
owner's live display, so the gate never calls `hyprctl`. It checks the command
builder against the real two-output desk shape named in the checklist, and it
checks that Night Light custom scheduling and ICC profiles have a UI, persisted
keys, and a single applier path.

TRK-4258 adds the same rule for mirroring: generate mirror keywords and prove
the ordinary two-output round trip still comes back byte for byte.
"""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent

REAL_DESK = [
    {
        "name": "eDP-1",
        "width": 1920,
        "height": 1200,
        "refreshRate": 165.0,
        "x": 0,
        "y": 0,
        "scale": 1.0,
        "transform": 0,
        "mirrorOf": "none",
    },
    {
        "name": "HDMI-A-1",
        "description": "TV",
        "width": 3840,
        "height": 2160,
        "refreshRate": 60.0,
        "x": 1920,
        "y": 0,
        "scale": 1.0,
        "transform": 0,
        "mirrorOf": "none",
    },
]


def run(args: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(args, cwd=REPO, capture_output=True, text=True, check=False)


def fail(msg: str) -> int:
    print(f"  FAIL  {msg}")
    return 1


def ok(msg: str) -> None:
    print(f"  ok    {msg}")


def check_monitor_plan() -> int:
    raw = json.dumps(REAL_DESK)
    got = run(["bin/nyxus-monitor-plan", "--monitors", raw, "--batch"])
    if got.returncode != 0:
        return fail("nyxus-monitor-plan rejected the real desk fixture: " + got.stderr.strip())
    want = (
        "keyword monitor eDP-1,1920x1200@165.00,0x0,1.000000 ; "
        "keyword monitor HDMI-A-1,3840x2160@60.00,1920x0,1.000000"
    )
    if got.stdout.strip() != want:
        return fail("real desk batch drifted:\n    got  " + got.stdout.strip() + "\n    want " + want)
    moved = run([
        "bin/nyxus-monitor-plan", "--monitors", raw,
        "--set", "HDMI-A-1=0x1200", "--batch",
    ])
    if "HDMI-A-1,3840x2160@60.00,0x1200,1.000000" not in moved.stdout:
        return fail("dragged TV position did not reach the generated monitor keyword")
    mirrored = run([
        "bin/nyxus-monitor-plan", "--monitors", raw,
        "--mirror", "HDMI-A-1=eDP-1", "--batch",
    ])
    want_mirror = "keyword monitor HDMI-A-1,3840x2160@60.00,1920x0,1.000000,mirror,eDP-1"
    if want_mirror not in mirrored.stdout:
        return fail("TV mirror keyword was not generated:\n    got  " + mirrored.stdout.strip())
    self_mirror = run([
        "bin/nyxus-monitor-plan", "--monitors", raw,
        "--mirror", "eDP-1=eDP-1", "--batch",
    ])
    if self_mirror.returncode == 0:
        return fail("self-mirroring output was accepted")
    # Two panels mirroring each other leaves no output drawing its own picture,
    # which is the easy way to end up looking at two blank screens.
    loop_mirror = run([
        "bin/nyxus-monitor-plan", "--monitors", raw,
        "--mirror", "HDMI-A-1=eDP-1", "--mirror", "eDP-1=HDMI-A-1", "--batch",
    ])
    if loop_mirror.returncode == 0:
        return fail("a mirror loop was accepted:\n    got  " + loop_mirror.stdout.strip())
    ok("monitor plan matches the real desk, moves the TV, and emits/rejects mirror keywords")
    return 0


def check_qml_wiring() -> int:
    display = (REPO / "quickshell" / "SetPageDisplay.qml").read_text(encoding="utf-8")
    hypr = (REPO / "quickshell" / "HyprApply.qml").read_text(encoding="utf-8")
    required_display = [
        "Arrange displays", "nyxus-monitor-plan", "display_nightlight_start",
        "display_nightlight_end", "display_icc_output", "display_icc_profile",
        "nyxus-icc-profile", "Apply profile", "Mirror displays",
        "Apply mirror", "display mirror", "mirrorPlannedMonitors",
        "expect scaling or letterboxing, not native detail",
    ]
    missing = [s for s in required_display if s not in display]
    if missing:
        return fail("SetPageDisplay missing " + ", ".join(missing))
    required_hypr = [
        "nightStart", "nightEnd", '"custom"', 'wlsunset -T 6500 -t "$t" -S "$5" -s "$4"',
        "applyIcc", "nyxus-icc-profile",
    ]
    missing = [s for s in required_hypr if s not in hypr]
    if missing:
        return fail("HyprApply missing " + ", ".join(missing))
    ok("Display QML exposes arrangement, custom Night Light, ICC, and mirroring")
    return 0


def check_icc_dry_run() -> int:
    apply = run([
        "bin/nyxus-icc-profile", "apply", "--dry-run",
        "--output", "eDP-1", "--profile", "/usr/share/color/icc/example.icc",
    ])
    if apply.returncode != 0:
        return fail("ICC dry-run apply failed: " + apply.stderr.strip())
    for needle in ("find-device", "import-profile", "device-make-profile-default"):
        if needle not in apply.stdout:
            return fail(f"ICC dry-run did not include {needle}")
    clear = run([
        "bin/nyxus-icc-profile", "apply", "--dry-run",
        "--output", "eDP-1", "--profile", "",
    ])
    if "device-set-enabled" not in clear.stdout or '"false"' not in clear.stdout:
        return fail("ICC dry-run clear does not disable the device profile")
    ok("ICC helper dry-runs apply and clear without touching colord")
    return 0


def main() -> int:
    failed = 0
    failed |= check_monitor_plan()
    failed |= check_qml_wiring()
    failed |= check_icc_dry_run()
    print("  display feature check — " + ("FAILED" if failed else "all good"))
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
