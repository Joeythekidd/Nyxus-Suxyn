#!/usr/bin/env python3
"""test_nyxus_house_default_map.py — PRP-0057: on a fresh install (no ~/.config/nyxus/station.json and no
/usr/share/nyxus/station.json) bin/nyxus-house makes the user map from its built-in default, so Rooms works.
A dry run leaves HOME alone. An existing map and an NYXUS_STATION_MAP override are never overwritten. qs is a
recording stub; the real one is never reached. Where this machine has a /usr/share/nyxus (the Alienware does),
the fresh-install cases run under bwrap with that folder masked by an empty tmpfs, so they always run."""
import hashlib
import shutil
import json
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
HOUSE = REPO / "bin" / "nyxus-house"
PASS = FAIL = 0
SYSDIR = Path("/usr/share/nyxus")
MASK = []
if SYSDIR.exists():
    if not shutil.which("bwrap"):
        print("SKIP: /usr/share/nyxus exists here and bwrap is missing, so a fresh install cannot be simulated")
        sys.exit(77)
    MASK = ["bwrap", "--dev-bind", "/", "/", "--tmpfs", str(SYSDIR), "--"]


def check(cond, msg, detail=""):
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"ok    {msg}")
    else:
        FAIL += 1
        print(f"FAIL  {msg}" + (f": {detail}" if detail else ""))


def run(home: Path, *args, **extra):
    env = {"HOME": str(home), "XDG_RUNTIME_DIR": str(home / "run"), "PATH": f"{home / 'stub'}:/usr/bin:/bin",
           "LC_ALL": "C.UTF-8", "QS_LOG": str(home / "qs.log"), "PYTHONDONTWRITEBYTECODE": "1"}
    env.update(extra)
    return subprocess.run([*MASK, "/usr/bin/bash", str(HOUSE), *args], env=env, capture_output=True, text=True, timeout=30)


def fresh(td: Path, name: str) -> Path:
    home = td / name
    (home / "stub").mkdir(parents=True)
    (home / "run").mkdir(mode=0o700)
    qs = home / "stub" / "qs"
    qs.write_text('#!/bin/sh\nprintf "%s\\n" "$*" >>"$QS_LOG"\n')
    qs.chmod(0o755)
    return home


def valid_map(p: Path) -> str:
    try:
        m = json.loads(p.read_text())
    except (OSError, ValueError) as e:
        return f"not JSON: {e}"
    grid = m.get("grid", [])
    if len(grid) != m.get("rows") or any(len(r) != m.get("cols") for r in grid):
        return "grid does not match rows x cols"
    rooms = [r for row in grid for r in row]
    if m.get("home") not in rooms:
        return "home room not on the grid"
    if missing := [r for r in rooms if r not in m.get("labels", {})]:
        return f"rooms without a label: {missing}"
    for room, items in m.get("shelves", {}).items():
        for it in items:
            exe = it.get("exec")
            if exe and exe != "chromium" and not (REPO / "bin" / exe).is_file():
                return f"shelf {room}: {exe} is not a Nyxus program"
    return ""


def main() -> int:
    with tempfile.TemporaryDirectory() as t:
        td = Path(t)

        # 1 dry run on a fresh HOME: a default in the runtime dir, HOME untouched, no reload
        h = fresh(td, "dry")
        r = run(h, "mappath", NYXUS_STATION_DRY="1")
        user_map = h / ".config" / "nyxus" / "station.json"
        want = h / "run" / "nyxus-rooms" / "station-default.json"
        check(r.returncode == 0 and r.stdout.strip() == str(want), "dry run: the map is a default in the runtime dir",
              f"rc {r.returncode} out {r.stdout!r} err {r.stderr!r}")
        check(want.is_file() and not valid_map(want), "dry run: that default is a valid map", valid_map(want))
        check(not user_map.exists() and not (h / "qs.log").exists(), "dry run: HOME untouched, no reload")

        # 2 real run on a fresh HOME: the user map is made, valid, and the shell is told to reload
        h = fresh(td, "real")
        r = run(h, "mappath")
        user_map = h / ".config" / "nyxus" / "station.json"
        check(r.returncode == 0 and r.stdout.strip() == str(user_map), "fresh install: the user map is made",
              f"rc {r.returncode} out {r.stdout!r} err {r.stderr!r}")
        check(not valid_map(user_map), "fresh install: it is a valid 3x3 map whose shelves run Nyxus programs",
              valid_map(user_map))
        check(not list(user_map.parent.glob("*.tmp")), "fresh install: no half-written .tmp left")
        log = (h / "qs.log").read_text() if (h / "qs.log").exists() else ""
        check(log.strip() == "ipc call house reload", "fresh install: the shell is told to reload the map", repr(log))

        # 3 an existing user map is never rewritten, and nothing reloads
        h = fresh(td, "existing")
        user_map = h / ".config" / "nyxus" / "station.json"
        user_map.parent.mkdir(parents=True)
        user_map.write_text('{"shape": "grid", "cols": 1, "rows": 1, "home": "MINE", "grid": [["MINE"]], "labels": {"MINE": "mine"}}\n')
        before = hashlib.sha256(user_map.read_bytes()).hexdigest()
        r = run(h, "mappath")
        check(r.returncode == 0 and r.stdout.strip() == str(user_map)
              and hashlib.sha256(user_map.read_bytes()).hexdigest() == before and not (h / "qs.log").exists(),
              "an existing user map is used as it is: not rewritten, no reload", r.stderr)

        # 4 NYXUS_STATION_MAP pointing at a missing file: the override is respected, nothing is made
        h = fresh(td, "override")
        missing = h / "elsewhere" / "map.json"
        r = run(h, "mappath", NYXUS_STATION_MAP=str(missing))
        check(r.stdout.strip() == str(missing) and not missing.exists()
              and not (h / ".config" / "nyxus" / "station.json").exists(),
              "an NYXUS_STATION_MAP override is respected: no default written anywhere", r.stderr)

    print(f"test_nyxus_house_default_map: {'PASS' if not FAIL else f'FAIL ({FAIL})'} ({PASS} ok)")
    return 0 if not FAIL else 1


if __name__ == "__main__":
    sys.exit(main())
