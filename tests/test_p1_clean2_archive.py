#!/usr/bin/env python3
"""T-0037 (P1-Clean2, split from T-0017): the personal nyxus-tape song keeper, the 9 retired opt/nyxus Python apps and
the leftover arcade helpers were archived out of the OS (Owner ruling 2026-12-18; bytes in
~/.nyxus/personal-apps/archive-clean2-20261218). Guard that none of them comes back and nothing still points at them:
no file, no exec-once / source line, no shell control spawning `nyxus-tape`, no Python import of a removed module,
no fallback to the old GTK power menu, no Settings ▸ Sound tape card.
quickshell/TapeState.qml is the one exception, on purpose: Bar.qml [LOCK: FABLE] still reads it until Fable drops the
bar's tape menu entries; this test then names the only readers allowed until that follow-up.
To bring any of it back on purpose, restore it (restore.sh in the archive, or git revert) and drop it from this test.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
APPS = ["nyxus_error", "nyxus_hotcorners", "nyxus_wallpaper_studio", "nyxus_welcome", "nyxus_powermenu",
        "nyxus_launcher", "nyxus_parental", "nyxus_sky", "nyxus_swirl_preview"]
GONE = ([f"opt/nyxus/{a}.py" for a in APPS]
        + ["bin/nyxus-welcome", "bin/nyxus-wallpaper-studio", "bin/nyxus-powermenu", "bin/nyxus-tape",
           "bin/nyxus-arcade-autostart", "bin/nyxus-arcade-display", "bin/nyxus-arcade-start",
           "systemd/user/nyxus-tape-resume.service", "hypr/conf.d/nyxus-arcade.conf", "docs/ARCADE-CENTER.md",
           "quickshell/arcade-io.py", "quickshell/floor-systems.js", "tests/test_nyxus_tape_streams.py"])
# Bar.qml is [LOCK: FABLE] and still carries the tape menu (follow-up); TapeState.qml is the type itself
TAPESTATE_READERS_ALLOWED = {"quickshell/Bar.qml", "quickshell/TapeState.qml"}
PASS = FAIL = 0


def check(cond: bool, msg: str, detail: str = "") -> None:
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"ok    {msg}")
    else:
        FAIL += 1
        print(f"FAIL  {msg}" + (f": {detail}" if detail else ""))


def code(path: Path) -> str:
    """the file without its comments (# for shell/conf/python, // and /* */ for QML/JS)"""
    t = path.read_text(errors="replace")
    if path.suffix in (".qml", ".js"):
        t = re.sub(r"/\*.*?\*/", "", t, flags=re.S)
        return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", line) for line in t.split("\n"))
    return "\n".join(line for line in t.split("\n") if not line.lstrip().startswith("#"))


def files(*globs: str) -> list[Path]:
    out: list[Path] = []
    for g in globs:
        out += [p for p in REPO.glob(g) if p.is_file() and "/tests/" not in str(p.relative_to(REPO)) and "__pycache__" not in str(p)]
    return sorted(set(out))


def main() -> int:
    back = [p for p in GONE if (REPO / p).exists()]
    check(not back, f"the {len(GONE)} archived files are not in the repo", ", ".join(back))

    hy = code(REPO / "hypr" / "hyprland.conf")
    check("nyxus-tape" not in hy, "hyprland.conf starts no nyxus-tape")
    check(re.search(r"^\s*source\s*=.*nyxus-arcade\.conf", hy, re.M) is None, "hyprland.conf sources no nyxus-arcade.conf")
    check(re.search(r"^\s*exec(-once)?\s*=.*nyxus-arcade-", hy, re.M) is None, "hyprland.conf runs no nyxus-arcade-* helper")

    spawn = re.compile(r"[\"']nyxus-tape[\"']")
    users = [str(p.relative_to(REPO)) for p in files("quickshell/*.qml", "quickshell/*.js")
             if spawn.search(code(p)) and str(p.relative_to(REPO)) not in TAPESTATE_READERS_ALLOWED]
    check(not users, "no shell file outside Bar.qml spawns nyxus-tape", ", ".join(users))
    readers = [str(p.relative_to(REPO)) for p in files("quickshell/*.qml", "quickshell/*.js")
               if re.search(r"\bTapeState\b", code(p)) and str(p.relative_to(REPO)) not in TAPESTATE_READERS_ALLOWED]
    check(not readers, "TapeState is read only by Bar.qml (Fable follow-up) and itself", ", ".join(readers))
    snd = code(REPO / "quickshell" / "SetPageSound.qml")
    check(not re.search(r"\btape_(source|format|min_seconds)\b", snd), "Settings ▸ Sound has no tape card or tape reset keys")

    # column 0 only: an indented import sits in a function (nyxus_settings_kit's guarded one is checked below)
    imp = re.compile(r"^(?:from\s+(" + "|".join(APPS) + r")\b|import\s+(?:[\w.]+\s*,\s*)*(" + "|".join(APPS) + r")\b)", re.M)
    found = []
    for p in files("opt/nyxus/*.py", "bin/*", "quickshell/*.py", "tools/*", "scripts/*.py"):
        for m in imp.finditer(code(p)):
            found.append(f"{p.relative_to(REPO)}: {m.group(1) or m.group(2)}")
    check(not found, "no module imports a removed app at top level", "; ".join(found))
    lazy = code(REPO / "opt" / "nyxus" / "nyxus_settings_kit.py")
    check("from nyxus_swirl_preview import" not in lazy or "except" in lazy,
          "nyxus_settings_kit's swirl preview import stays guarded (it returns None without the module)")

    # the ship-drift allow row for nyxus-tape exists ONLY while Bar.qml (Fable) still names it: it cannot outlive it
    allow = re.search(r"^command:nyxus-tape\s", (REPO / "scripts" / "ship-drift-allow.txt").read_text(), re.M) is not None
    bar_names = bool(spawn.search(code(REPO / "quickshell" / "Bar.qml")))
    check(allow == bar_names, "the ship-drift allow row for nyxus-tape is there exactly while Bar.qml still runs it",
          f"allow row {allow}, Bar.qml runs it {bar_names}")

    se = code(REPO / "quickshell" / "scripts" / "nyxus-session-end")
    check("nyxus-powermenu" not in se, "nyxus-session-end no longer falls back to the old GTK power menu")
    pre = (REPO / "systemd" / "user-preset" / "80-nyxus.preset").read_text()
    check("nyxus-tape" not in pre, "the user preset does not name the tape unit")

    # self-checks: the patterns catch what they are meant to
    check(bool(imp.search("import os, nyxus_sky\n")) and bool(imp.search("from nyxus_welcome import X\n"))
          and not imp.search("import nyxus_skyline\n") and not imp.search("    from nyxus_sky import X\n"),
          "self-check: the import pattern catches a top-level removed module, not a look-alike or a guarded lazy one")
    check(bool(spawn.search('command: ["env", p, "nyxus-tape", "--toggle"]')) and not spawn.search("nyxus-tape-x"),
          "self-check: the spawn pattern catches an argv nyxus-tape")

    print(f"test_p1_clean2_archive: {'PASS' if not FAIL else f'FAIL ({FAIL})'} ({PASS} ok)")
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
