#!/usr/bin/env python3
"""T-0017 (P1-Clean1, PRP-0013 + PRP-0031): the personal Floor / Arcade feature and the dead shell components and
asset folders were archived out of the OS (Owner ruling 2026-12-18). Guard that none of them comes back:
no file, no qmldir line, no `Floor {}` in shell.qml, no QML instance or JS import of a removed type, no ratchet
baseline entry for a removed file, and the three asset folders stay gone.
To bring any of it back on purpose, restore it from git history before T-0017 and drop it from this test.
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
FLOOR = ["Floor", "Floor3D", "FloorArcade", "FloorCeiling", "FloorCover", "FloorDoor", "FloorGlow", "FloorHero",
         "FloorHub", "FloorIsland", "FloorKiosk", "FloorMarquee", "FloorMovies", "FloorMusic", "FloorNeonName",
         "FloorNowPlaying", "FloorPageGames", "FloorPageMovies", "FloorPageMusic", "FloorPoster", "FloorPosterArt",
         "FloorRocket", "FloorScreens", "FloorSign", "ArcadeLibrary", "ArcadeRack", "ArcadeWheel"]
DEAD = ["SetHubDock", "PullDown", "SetInstHome", "SetNavItem", "InlayTile", "GlassTile", "Spill", "SetStone", "SetTile",
        "SetTopicBoard", "ChipScroll", "SetInstClassic", "SetTab", "SetChromeBtn", "CanonEdge", "AppIconChip",
        "MagmaSlab", "RoseNow", "SetInstSound", "FaceGround", "SetInstrument", "SliderRow", "TogglePill"]
TYPES = FLOOR + DEAD
FOLDERS = ["st-icons-rose", "thumbs", "audio"]
PASS = FAIL = 0


def check(cond: bool, msg: str, detail: str = "") -> None:
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"ok    {msg}")
    else:
        FAIL += 1
        print(f"FAIL  {msg}" + (f": {detail}" if detail else ""))


def strip_comments(t: str) -> str:
    t = re.sub(r"/\*.*?\*/", "", t, flags=re.S)
    return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", line) for line in t.split("\n"))


def main() -> int:
    back = [f"{n}.qml" for n in TYPES if (QS / f"{n}.qml").exists()] + (["WidgetPlace.js"] if (QS / "WidgetPlace.js").exists() else [])
    check(not back, f"the {len(TYPES) + 1} archived components are not in quickshell/", ", ".join(back))
    check(not [d for d in FOLDERS if (QS / d).exists()], "quickshell/{st-icons-rose,thumbs,audio} are not there")
    qd = [l.split() for l in (QS / "qmldir").read_text().splitlines()]
    reg = [t[-1] for t in qd if t and t[-1].rsplit(".", 1)[0] in TYPES]
    check(not reg, "qmldir registers none of them", ", ".join(reg))
    sh = strip_comments((QS / "shell.qml").read_text())
    check(re.search(r"^\s*Floor\s*\{", sh, re.M) is None, "shell.qml builds no Floor")
    pat = re.compile(r"(?<![\w.])(" + "|".join(TYPES) + r")\s*\{")
    users = []
    for f in sorted(QS.rglob("*.qml")):
        if "/tests/" in str(f):
            continue
        for m in pat.finditer(strip_comments(f.read_text(errors="replace"))):
            users.append(f"{f.relative_to(REPO)}: {m.group(1)}")
    check(not users, "no QML file builds an archived type", "; ".join(users[:10]))
    imp = [str(f.relative_to(REPO)) for f in QS.rglob("*.qml") if "WidgetPlace.js" in strip_comments(f.read_text(errors="replace"))]
    check(not imp, "nothing imports WidgetPlace.js", ", ".join(imp))
    for b in ("corners", "one-surface", "scale"):
        data = json.loads((QS / f"scripts/{b}-baseline.json").read_text())
        stale = [k for k in data.get("files", {}) if k.rsplit(".", 1)[0] in TYPES]
        check(not stale, f"{b}-baseline.json keeps no entry for an archived file", ", ".join(stale))
    print(f"---- {PASS} passed, {FAIL} failed")
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
