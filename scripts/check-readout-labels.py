#!/usr/bin/env python3
"""Catch readouts whose label contradicts the value they are given.

The defect this exists for was on screen for a long time before anyone
noticed. The vitals widget showed:

    Screen time     since boot    1d 17h remaining

`Sys.uptimeText` is time *elapsed* since boot. The row rendered it through
`qsTr("%1 remaining")`, wording copied from the Battery row a few lines
above, where a percentage genuinely is a countdown. So the widget stated
the exact opposite of what the number meant, and it read as plausible --
which is why it survived. The settings page had the same copy and went
further, saying "%1 remaining - session since boot", contradicting itself
inside one string.

Nothing about that is a crash, a warning, or a failing pixel. The only
thing wrong with it is that it was untrue, so only a check that reads the
words can find it.

This is deliberately narrow. It asserts one rule per known-elapsed value
rather than trying to grade English, because a vague check produces noise
and noise gets switched off.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
SHELL = REPO / "quickshell"

# Properties that hold time ALREADY SPENT. None of these is a countdown.
ELAPSED_PROPS = ("uptimeText",)

# Wording that promises time still to come.
COUNTDOWN = re.compile(r"\b(remaining|left|until|to go)\b", re.IGNORECASE)

# A QML expression that both interpolates an elapsed property and carries
# countdown wording, on one logical line.
def offending_lines(text: str, prop: str) -> list[tuple[int, str]]:
    hits: list[tuple[int, str]] = []
    for n, line in enumerate(text.splitlines(), 1):
        if prop not in line:
            continue
        # `.arg(Sys.uptimeText)` puts the value and its label together, but
        # the label may sit on the line above when the ternary is wrapped.
        if COUNTDOWN.search(line):
            hits.append((n, line.strip()))
    return hits


def wrapped_offences(text: str, prop: str) -> list[tuple[int, str]]:
    """Catch `qsTr("... remaining ...")\n    .arg(Sys.uptimeText)` too.

    Checked as a 3-line sliding window rather than the whole file, because
    matching across an unbounded gap would pair a countdown string with an
    elapsed value that has nothing to do with it and report a lie that is
    not there.
    """
    lines = text.splitlines()
    hits: list[tuple[int, str]] = []
    for i, line in enumerate(lines):
        if f".arg(Sys.{prop})" not in line and f".arg({prop})" not in line:
            continue
        window = "\n".join(lines[max(0, i - 2): i + 1])
        if COUNTDOWN.search(window) and not COUNTDOWN.search(line):
            hits.append((i + 1, " ".join(w.strip() for w in window.splitlines())))
    return hits


def main() -> int:
    if not SHELL.is_dir():
        print(f"FAIL  labels   no shell directory at {SHELL}", file=sys.stderr)
        return 1

    qml = sorted(SHELL.rglob("*.qml"))
    if not qml:
        print("FAIL  labels   no .qml files found -- this check would pass vacuously",
              file=sys.stderr)
        return 1

    failures: list[str] = []
    for path in qml:
        text = path.read_text(encoding="utf-8", errors="replace")
        for prop in ELAPSED_PROPS:
            for n, snippet in offending_lines(text, prop) + wrapped_offences(text, prop):
                failures.append(
                    f"FAIL  labels   {path.relative_to(REPO)}:{n} "
                    f"presents elapsed `{prop}` as a countdown: {snippet}"
                )

    if failures:
        for f in failures:
            print(f, file=sys.stderr)
        print(f"\n{len(failures)} readout(s) label a value as the opposite of what it is.",
              file=sys.stderr)
        return 1

    print(f"  ok    labels   {len(qml)} qml files: no elapsed value is labelled as a countdown")
    print("  readout label check — all good")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
