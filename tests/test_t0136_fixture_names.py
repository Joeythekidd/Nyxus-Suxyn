#!/usr/bin/env python3
"""The device names in the published USB fixtures are made up, never read off somebody's machine.

The personal-data check does not look inside tests/, so this one does, for the file that had a real drive's name.
"""
import re
import sys
from pathlib import Path

STAND_INS = {"xHCI Host Controller", "USB Receiver", "EXAMPLE DRIVE", "K", "X", "ok", "Pad"}
text = (Path(__file__).resolve().parent / "test_p1_8_helpers.py").read_text(encoding="utf-8")
# lines that are whole USB rules; the quoting and parsing cases use broken text on purpose
names = re.findall(r'\ballow id [0-9a-f]{4}:[0-9a-f]{4}[^\n]*?\bname "([^"\\]*)"', text)
bad = sorted(set(names) - STAND_INS)
ok = "EXAMPLE DRIVE" in names and not bad
# the unknown name is counted, not printed: it may be a real one, and test logs get shared
print(("ok    " if ok else "FAIL  ") + f"{len(names)} device names in the fixtures, {len(bad)} of them not a listed stand-in")
sys.exit(0 if ok else 1)
