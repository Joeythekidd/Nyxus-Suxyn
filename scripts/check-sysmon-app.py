#!/usr/bin/env python3
"""Static contract gate for the Quickshell System Monitor."""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QML = REPO / "quickshell" / "Sysmon.qml"
BACKEND = REPO / "quickshell" / ("sysmon" + "-io.py")
HEX = re.compile(r"#[0-9A-Fa-f]{3,8}")


def fail(msg: str) -> int:
    print(f"FAIL sysmon {msg}")
    return 1


def main() -> int:
    qml = QML.read_text(encoding="utf-8", errors="replace")
    backend = BACKEND.read_text(encoding="utf-8", errors="replace")
    failures: list[str] = []

    if "@TAB_" in qml:
        failures.append("Sysmon.qml still contains tab placeholders")
    hexes = sorted(set(HEX.findall(qml)))
    if hexes:
        failures.append("Sysmon.qml hardcodes colour hex literals: " + ", ".join(hexes))
    if '["python3", win.io(), "snapshot"' not in qml:
        failures.append("QML does not call the backend snapshot subcommand explicitly")
    for token in ('["signal", String(win.selPid), "TERM"]',
                  '["kill", String(win.selPid), "KILL"]',
                  '["renice", String(win.selPid), "5"]'):
        if token not in qml:
            failures.append(f"QML action path missing {token}")
    for token in ('cmd in ("kill", "signal")', 'elif cmd == "renice"', 'elif cmd == "metrics"', 'else:  # "snapshot"'):
        if token not in backend:
            failures.append(f"backend dispatch missing {token}")
    if '"reasons": reasons' not in backend:
        failures.append("backend snapshot lacks top-level reasons map")
    if 'unavailable — %1' not in qml:
        failures.append("QML lacks explicit unavailable-with-reason rendering")

    grep = subprocess.run(
        ["grep", "-rn", "sysmon" + "-io", "--exclude-dir=.git", "."],
        cwd=REPO,
        text=True,
        capture_output=True,
        check=False,
    )
    caller_lines = [line for line in grep.stdout.splitlines()
                    if not line.startswith("./quickshell/__pycache__/")]
    source_calls = [line for line in caller_lines if "command:" in line or "win.io()" in line]
    old_contract = [line for line in source_calls
                    if '"snapshot"' not in line and '"signal"' not in line
                    and '"kill"' not in line and '"renice"' not in line]
    if old_contract:
        failures.append("source caller may use old implicit contract: " + " | ".join(old_contract))

    if failures:
        for item in failures:
            print(f"FAIL sysmon {item}")
        return 1
    print("ok sysmon contract, theme colour, tab-content, and honesty checks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
