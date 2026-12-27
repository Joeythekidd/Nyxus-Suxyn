#!/usr/bin/env python3
"""Settings search-index gate: this path forwards to the ONE gate, quickshell/scripts/check-settings-index.py.

T-0049 / F-D3-05 (2026-12-19). An older copy of the gate stood here. No check-all ran it, it had fallen behind
the shell's copy (older string patterns, no prose baseline) and it exited 1 on a healthy tree with 301 "NOT
searchable" lines, all of them page prose the real gate allows. Anyone who ran it concluded the index was broken.

Nothing was deleted. The old copy is kept, byte for byte, as
docs/history/check-settings-index-root-twin-1219.py.txt (the note beside it says how to put it back).

Run it and you get the real gate with the same arguments and exit code. Import it (scripts/repair-settings-index.py
does) and you get the real gate's functions, so there is one parser and not two.
"""
import os
import sys

_REAL = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                     "quickshell", "scripts", "check-settings-index.py")

if __name__ == "__main__":
    if not os.path.isfile(_REAL):
        print("check-settings-index: the gate is missing: " + _REAL, file=sys.stderr)
        sys.exit(2)
    os.execv(sys.executable, [sys.executable, "-I", _REAL] + sys.argv[1:])
else:
    import importlib.util as _ilu
    _spec = _ilu.spec_from_file_location("nyxus_check_settings_index", _REAL)
    _mod = _ilu.module_from_spec(_spec)
    sys.modules[_spec.name] = _mod          # dataclasses in the gate look their own module up by name
    _spec.loader.exec_module(_mod)
    globals().update({k: v for k, v in vars(_mod).items() if not k.startswith("__")})
