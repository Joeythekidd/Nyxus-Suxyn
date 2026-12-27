# The repo-root copy of the settings-index gate (archived 2026-12-19, T-0049 / F-D3-05)

`check-settings-index-root-twin-1219.py.txt` in this folder is the file that stood at
`scripts/check-settings-index.py` up to ship `ce05028a` (git blob `449dcd28`, 440 lines,
sha256 `7c381ed1bdaab294db48a3c103032a17dc9efad0108e7dc7262982320e85e212`). It is kept byte for byte;
only the name has `.txt` added so that no linter or test runner picks it up as live code.

## Why it was taken out of service

It was an older twin of the gate that `quickshell/scripts/check-all.sh` really runs
(`quickshell/scripts/check-settings-index.py`). No check-all ran the root copy. It lacked the newer string
patterns and the prose baseline, so on a healthy tree it exited 1 and printed 301 "NOT searchable" lines that the
real gate counts as allowed page prose. The final audit (T-0042, row D3-010) recorded it as a second,
disagreeing copy of a gate.

`scripts/check-settings-index.py` is now a short forwarder: run it and the real gate runs with the same
arguments and exit code; import it and the real gate's functions are what you get.

## How to put the old copy back

    cp docs/history/check-settings-index-root-twin-1219.py.txt scripts/check-settings-index.py
    chmod 755 scripts/check-settings-index.py

Its sha256 must then read `7c381ed1…5e212` (the full value is above).
