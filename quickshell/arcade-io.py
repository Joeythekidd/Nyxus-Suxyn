#!/usr/bin/env python3
"""NYXUS ARCADE — the cabinet's hands.

docs/internal/ARCADE-CENTER.md Phase 2 calls for this: "scan ~/Games/roms/<System>/,
launch retroarch -L <core> <rom>". It is the data layer under ArcadeWheel and
ArcadeCabinet, and it replaces the part of EmulationStation we actually used.

Three things it must never do, because the library is a network mount of
someone else's disk and the shell blocks on our stdout:

  1. Never copy the mounted library. docs/internal/FLOOR-LIBRARY.md: "mounted, never
     copied". The one exception is set archives, below, and those land in a
     clearly-marked local cache, never back on the mount.
  2. Never hang. Every filesystem walk is under a SIGALRM budget, the same
     guard floor-scan.py uses, because sshfs to a sleeping laptop blocks in
     the kernel and an unguarded scandir takes the whole shell down with it.
  3. Never open a ROM. We read names and sizes. Nothing else.

── the set-archive problem ─────────────────────────────────────────────────
Measured on this machine 2026-09-16, the library is NOT per-game files:

    nes/      2 files    326 MB + 325 MB   No-Intro Parent-Clone (iNES 1.0/2.0)
    snes/     2 entries  3.4 GB            No-Intro Parent-Clone
    genesis/  1 file     1.9 GB            No-Intro Parent-Clone
    psx/      4 files    per-game .zip     <- the only usable shape

So a naive scanner reports "1 game: Nintendo - Nintendo Entertainment System
(Parent-Clone) (20210830-072140) (iNES1.0)" and RetroArch cannot load it:
libretro cores open a zip expecting ONE ROM inside, and these hold thousands.
That is why the cabinets came up empty, and it is not a bug in the wheel.

We classify by counting, not by guessing. A zip over the trigger size gets its
central directory read: one ROM member means a game, thousands mean a set. A
set is listed as a shelf the owner can unpack, never as a playable title.
`extract` unpacks one into the LOCAL cache so the mount stays clean and the
games land on the NVMe where seeking is free.

── roots ───────────────────────────────────────────────────────────────────
MOUNT  ~/Games/roms      the MSI over sshfs, read-only by convention
LOCAL  ~/Games/library   what we unpacked, fast, ours to write

Both are scanned; LOCAL wins on a title collision, because if we unpacked it
the local copy is the one that will actually load.
"""
from __future__ import annotations

import json
import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
import zipfile
from pathlib import Path

MOUNT = Path.home() / "Games" / "roms"
LOCAL = Path.home() / "Games" / "library"

# A zip this big *might* be a No-Intro set. Size alone is not enough to say:
# measured 2026-09-16, the four psx/ entries are 150-600 MB each and are
# single-game CD images, while snes/ is one 3.4 GB file holding thousands.
# So size is only the trigger for the real test, `_is_set_archive`, which
# counts ROM members in the zip's central directory. A game has one. A set
# has thousands.
SET_ARCHIVE_TRIGGER_BYTES = 150 * 1024 * 1024
SET_MEMBER_MIN = 25

# Reading the central directory of a 3.4 GB zip over sshfs is one seek to the
# end of the file plus a directory read -- cheap, but not free, and the wheel
# rescans every time it opens. Cache the verdict against (size, mtime) so the
# cost is paid once per archive, ever.
CACHE = Path(
    os.environ.get("XDG_CACHE_HOME", str(Path.home() / ".cache"))
) / "nyxus" / "arcade-setcheck.json"

# The last good answer, so the front-end has something true to draw
# immediately. A cold scan over the sshfs mount has been measured at over 75
# seconds -- MAME alone is ~7,000 directory entries -- and for that whole
# time the rack had nothing to show but a loading line and an empty cabinet.
# The counts barely move between runs, so showing yesterday's numbers now and
# correcting them when the real scan lands is both faster and honest.
CACHE_SYSTEMS = Path(
    os.environ.get("XDG_CACHE_HOME", str(Path.home() / ".cache"))
) / "nyxus" / "arcade-systems.json"

BUDGET_S = 25

# Mirrors quickshell/floor-systems.js, which stays canonical for the QML side.
# `--check-map` diffs the two so they cannot drift apart silently.
SYSTEMS: list[dict] = [
    {"id": "nes", "name": "NES", "core": "nestopia",
     "folders": ["NES", "nes"], "ext": [".nes", ".unf", ".unif", ".fds", ".zip"]},
    {"id": "snes", "name": "SNES", "core": "snes9x",
     "folders": ["SNES", "snes"], "ext": [".sfc", ".smc", ".fig", ".swc", ".zip"]},
    {"id": "genesis", "name": "Genesis", "core": "genesis_plus_gx",
     "folders": ["Sega Genesis", "genesis", "megadrive", "Mega Drive"],
     "ext": [".md", ".gen", ".bin", ".smd", ".zip"]},
    {"id": "n64", "name": "N64", "core": "mupen64plus_next",
     "folders": ["Nintendo 64", "N64", "n64"], "ext": [".n64", ".z64", ".v64", ".zip"]},
    {"id": "gb", "name": "GB", "core": "gambatte",
     "folders": ["GB", "gb", "Game Boy"], "ext": [".gb", ".zip"]},
    {"id": "gbc", "name": "GBC", "core": "gambatte",
     "folders": ["GBC", "gbc", "Game Boy Color"], "ext": [".gbc", ".zip"]},
    {"id": "gba", "name": "GBA", "core": "mgba",
     "folders": ["Game Boy Advance", "GBA", "gba"], "ext": [".gba", ".zip"]},
    {"id": "mastersystem", "name": "Master System", "core": "genesis_plus_gx",
     "folders": ["Master System", "Sega Master System", "mastersystem", "sms"],
     "ext": [".sms", ".zip"]},
    {"id": "gamegear", "name": "Game Gear", "core": "genesis_plus_gx",
     "folders": ["Game Gear", "Sega Game Gear", "gamegear", "gg"],
     "ext": [".gg", ".zip"]},
    {"id": "ps1", "name": "PlayStation", "core": "pcsx_rearmed",
     "folders": ["PlayStation", "PS1", "psx", "ps1"],
     "ext": [".chd", ".cue", ".pbp", ".m3u", ".zip"]},
    {"id": "ps2", "name": "PS2", "core": "pcsx2",
     "folders": ["PS2", "ps2", "PlayStation 2"], "ext": [".iso", ".chd", ".bin"]},
    {"id": "arcade", "name": "Arcade", "core": "mame",
     "folders": ["Arcade (MAME)", "Arcade", "MAME", "mame", "arcade"],
     "ext": [".zip", ".7z"]},
    {"id": "atari2600", "name": "Atari 2600", "core": "stella",
     "folders": ["Atari 2600", "atari2600", "a2600"], "ext": [".a26", ".bin", ".zip"]},
    {"id": "tg16", "name": "TurboGrafx-16", "core": "mednafen_pce_fast",
     "folders": ["TurboGrafx-16", "PC Engine", "pcengine", "tg16"],
     "ext": [".pce", ".cue", ".chd", ".zip"]},
    {"id": "32x", "name": "32X", "core": "picodrive",
     "folders": ["32X", "Sega 32X", "32x"], "ext": [".32x", ".bin", ".zip"]},
]

CORE_DIRS = ["/usr/lib/libretro", "/usr/lib64/libretro",
             str(Path.home() / ".config/retroarch/cores")]

# No-Intro / TOSEC decorations we strip for display. The owner sees "Zelda",
# not "Legend of Zelda, The (USA) (Rev 1) [!]".
_PAREN = re.compile(r"\s*[\(\[][^)\]]*[\)\]]")
_ARTICLE = re.compile(r"^(.*?),\s+(The|A|An)$", re.IGNORECASE)


class ScanTimeout(Exception):
    pass


def _on_alarm(signum, frame):
    raise ScanTimeout()


class budget:
    """SIGALRM guard. sshfs can block in the kernel; we refuse to wait."""

    def __init__(self, seconds: int = BUDGET_S):
        self.seconds = seconds

    def __enter__(self):
        self._old = signal.signal(signal.SIGALRM, _on_alarm)
        signal.alarm(self.seconds)
        return self

    def __exit__(self, *exc):
        signal.alarm(0)
        signal.signal(signal.SIGALRM, self._old)
        return False


def pretty(stem: str) -> str:
    """'Legend of Zelda, The (USA) (Rev 1)' -> 'The Legend of Zelda'."""
    name = _PAREN.sub("", stem).strip(" -_.")
    m = _ARTICLE.match(name)
    if m:
        name = f"{m.group(2)} {m.group(1)}"
    return name or stem


def core_path(core: str) -> str | None:
    for d in CORE_DIRS:
        p = Path(d) / f"{core}_libretro.so"
        if p.exists():
            return str(p)
    return None


def _cache_load() -> dict:
    try:
        return json.loads(CACHE.read_text())
    except (OSError, ValueError):
        return {}


def _cache_save(data: dict) -> None:
    try:
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        CACHE.write_text(json.dumps(data))
    except OSError:
        pass


def _is_set_archive(path: str, size: int, mtime: int, exts: set[str],
                    cache: dict) -> bool:
    """True if this zip holds a whole No-Intro set rather than one game.

    Only called for zips past the trigger size. Counts members in the central
    directory -- a game has one or two, a set has thousands.

    ⚠ Counts EVERY member, not just ROM extensions. Measured 2026-09-16: the
    No-Intro Parent-Clone sets on this library are zip-OF-ZIPS -- the 3.4 GB
    snes archive contains thousands of per-game `.zip` files, not loose
    `.sfc`. An earlier version of this filtered members by ROM extension,
    counted zero, and cheerfully reported the entire SNES library as one
    playable game called "Nintendo - Super Nintendo Entertainment System
    (Parent-Clone) (20210925-225212)".
    """
    key = f"{path}:{size}:{mtime}"
    hit = cache.get(key)
    if hit is not None:
        return bool(hit)
    verdict = False
    try:
        with zipfile.ZipFile(path) as zf:
            n = 0
            for m in zf.infolist():
                if m.is_dir():
                    continue
                n += 1
                if n >= SET_MEMBER_MIN:
                    verdict = True
                    break
    except (OSError, zipfile.BadZipFile):
        # Unreadable over the mount: treat as a game so it still shows up,
        # and let the launch fail loudly rather than hiding the title.
        verdict = False
    cache[key] = verdict
    return verdict


def system_dirs(sysdef: dict) -> list[Path]:
    """Every existing folder for a system, LOCAL first so it wins."""
    out: list[Path] = []
    for root in (LOCAL, MOUNT):
        for folder in sysdef["folders"]:
            p = root / folder
            try:
                if p.is_dir():
                    out.append(p)
            except OSError:
                continue
    return out


def scan_system(sysdef: dict) -> dict:
    """Games and set-archive shelves for one system. Never opens a ROM."""
    exts = set(sysdef["ext"])
    rom_exts = exts - {".zip", ".7z"}
    games: dict[str, dict] = {}
    shelves: list[dict] = []
    truncated = False
    cache = _cache_load()
    cache_dirty = False

    try:
        with budget():
            for d in system_dirs(sysdef):
                local = d.is_relative_to(LOCAL)
                try:
                    entries = list(os.scandir(d))
                except OSError:
                    continue
                for ent in entries:
                    if ent.name.startswith("."):
                        continue
                    try:
                        if not ent.is_file(follow_symlinks=True):
                            continue
                        st = ent.stat()
                    except OSError:
                        continue
                    size = st.st_size
                    ext = Path(ent.name).suffix.lower()
                    if ext not in exts:
                        continue
                    if ext == ".zip" and size >= SET_ARCHIVE_TRIGGER_BYTES:
                        before = len(cache)
                        is_set = _is_set_archive(ent.path, size,
                                                 int(st.st_mtime), rom_exts,
                                                 cache)
                        cache_dirty = cache_dirty or len(cache) != before
                        if is_set:
                            shelves.append({
                                "path": ent.path,
                                "name": Path(ent.name).stem,
                                "bytes": size,
                            })
                            continue
                    title = pretty(Path(ent.name).stem)
                    key = title.lower()
                    # LOCAL is scanned first; never let the mount overwrite it.
                    if key in games and not local:
                        continue
                    games[key] = {
                        "title": title,
                        "path": ent.path,
                        "bytes": size,
                        "local": local,
                    }
    except ScanTimeout:
        truncated = True

    if cache_dirty:
        _cache_save(cache)

    ordered = sorted(games.values(), key=lambda g: g["title"].lower())
    return {
        "id": sysdef["id"],
        "name": sysdef["name"],
        "core": sysdef["core"],
        "corePath": core_path(sysdef["core"]),
        "games": ordered,
        "count": len(ordered),
        "shelves": shelves,
        "truncated": truncated,
    }


def cmd_systems(_args: list[str]) -> int:
    """Systems with something to show.

    `truncated` systems are kept even when they look empty. A scan that ran
    out of budget on a cold sshfs mount reports zero games, and dropping it
    would make the whole console vanish from the wheel with no explanation --
    which is exactly what happened to NES on the first run of this tool.
    """
    out = []
    for s in SYSTEMS:
        r = scan_system(s)
        if r["count"] or r["shelves"] or r["truncated"]:
            out.append({
                "id": r["id"], "name": r["name"], "core": r["core"],
                "corePath": r["corePath"], "count": r["count"],
                "shelves": len(r["shelves"]), "truncated": r["truncated"],
            })
    payload = {"ok": True, "mount": str(MOUNT), "local": str(LOCAL),
               "systems": out}
    try:
        CACHE_SYSTEMS.parent.mkdir(parents=True, exist_ok=True)
        # Written via a temp file and renamed: a half-written cache that the
        # shell then tries to parse is worse than no cache at all.
        tmp = CACHE_SYSTEMS.with_suffix(".tmp")
        tmp.write_text(json.dumps(payload))
        tmp.replace(CACHE_SYSTEMS)
    except OSError:
        # A cache that cannot be written is not a reason to fail the scan.
        pass
    print(json.dumps(payload))
    return 0


def cmd_cached(_args: list[str]) -> int:
    """The last good scan, immediately, or an explicit miss.

    Never scans. The caller is expected to fire this first to paint, then run
    `systems` to correct it.
    """
    try:
        payload = json.loads(CACHE_SYSTEMS.read_text())
    except (OSError, ValueError):
        print(json.dumps({"ok": False, "cached": False, "systems": [],
                          "error": "no cached scan"}))
        return 0
    payload["cached"] = True
    print(json.dumps(payload))
    return 0


def _find(system_id: str) -> dict | None:
    return next((s for s in SYSTEMS if s["id"] == system_id), None)


def cmd_games(args: list[str]) -> int:
    if not args:
        print(json.dumps({"ok": False, "error": "usage: games <system>"}))
        return 2
    sysdef = _find(args[0])
    if not sysdef:
        print(json.dumps({"ok": False, "error": f"unknown system {args[0]}"}))
        return 2
    r = scan_system(sysdef)
    r["ok"] = True
    print(json.dumps(r))
    return 0


def cmd_launch(args: list[str]) -> int:
    """retroarch -L <core> <rom>, detached so the shell is never the parent."""
    if len(args) < 2:
        print(json.dumps({"ok": False, "error": "usage: launch <system> <rom>"}))
        return 2
    sysdef = _find(args[0])
    if not sysdef:
        print(json.dumps({"ok": False, "error": f"unknown system {args[0]}"}))
        return 2
    rom = Path(args[1])
    if not rom.exists():
        print(json.dumps({"ok": False, "error": f"no such rom: {rom}"}))
        return 2
    core = core_path(sysdef["core"])
    if not core:
        print(json.dumps({"ok": False,
                          "error": f"core not installed: {sysdef['core']}"}))
        return 3
    cmd = ["retroarch", "-L", core, str(rom)]
    if shutil.which("retroarch") is None:
        print(json.dumps({"ok": False,
                          "error": "retroarch is not installed — the Arcade "
                                   "needs it to run games. Install it with "
                                   "'sudo pacman -S retroarch' and its cores."}))
        return 3
    try:
        subprocess.Popen(cmd, start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1
    print(json.dumps({"ok": True, "cmd": " ".join(shlex.quote(c) for c in cmd)}))
    return 0


def cmd_shelves(_args: list[str]) -> int:
    out = []
    for s in SYSTEMS:
        for sh in scan_system(s)["shelves"]:
            out.append({"system": s["id"], **sh})
    print(json.dumps({"ok": True, "shelves": out}))
    return 0


def cmd_extract(args: list[str]) -> int:
    """Unpack a set archive into LOCAL/<folder>/. Progress on stderr.

    Writes ONLY to LOCAL. The mount is never modified — that is the whole
    point of docs/internal/FLOOR-LIBRARY.md's "mounted, never copied", and unpacking
    3.4 GB back over sshfs would also take most of an evening.
    """
    if not args:
        print(json.dumps({"ok": False, "error": "usage: extract <system> [limit]"}))
        return 2
    sysdef = _find(args[0])
    if not sysdef:
        print(json.dumps({"ok": False, "error": f"unknown system {args[0]}"}))
        return 2
    limit = int(args[1]) if len(args) > 1 else 0

    shelves = scan_system(sysdef)["shelves"]
    if not shelves:
        print(json.dumps({"ok": False, "error": "no set archives for that system"}))
        return 2

    dest = LOCAL / sysdef["folders"][0]
    dest.mkdir(parents=True, exist_ok=True)
    # Pull ROM files AND per-game `.zip` members. The No-Intro sets here are
    # zip-of-zips, and libretro cores load a single-game zip natively, so an
    # extracted `.zip` per title is a first-class result, not a half-measure.
    exts = (set(sysdef["ext"]) - {".7z"}) | {".zip"}
    written = 0
    skipped = 0

    shelf = sorted(shelves, key=lambda s: s["bytes"])[0]
    try:
        with zipfile.ZipFile(shelf["path"]) as zf:
            members = [m for m in zf.infolist()
                       if not m.is_dir()
                       and Path(m.filename).suffix.lower() in exts]
            members.sort(key=lambda m: m.filename.lower())
            if limit:
                members = members[:limit]
            total = len(members)
            for i, m in enumerate(members, 1):
                target = dest / Path(m.filename).name
                if target.exists():
                    skipped += 1
                    continue
                with zf.open(m) as src, open(target, "wb") as dst:
                    while chunk := src.read(1 << 20):
                        dst.write(chunk)
                written += 1
                if i % 50 == 0 or i == total:
                    print(f"  {i}/{total}", file=sys.stderr, flush=True)
    except (OSError, zipfile.BadZipFile) as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1

    print(json.dumps({"ok": True, "system": sysdef["id"], "dest": str(dest),
                      "archive": shelf["name"], "written": written,
                      "skipped": skipped}))
    return 0


def cmd_check_map(_args: list[str]) -> int:
    """Diff our map against floor-systems.js so the two cannot drift."""
    js = Path(__file__).with_name("floor-systems.js")
    if not js.exists():
        print(json.dumps({"ok": False, "error": "floor-systems.js not found"}))
        return 2
    text = js.read_text()
    blocks = re.findall(r"\{(.*?)\}", text, re.S)
    theirs = {}
    for b in blocks:
        mid = re.search(r'id:\s*"([^"]+)"', b)
        mcore = re.search(r'core:\s*"([^"]+)"', b)
        if mid and mcore:
            theirs[mid.group(1)] = mcore.group(1)
    ours = {s["id"]: s["core"] for s in SYSTEMS}
    problems = []
    for sid, core in theirs.items():
        if sid not in ours:
            problems.append(f"{sid}: in floor-systems.js, missing here")
        elif ours[sid] != core:
            problems.append(f"{sid}: core {ours[sid]} here vs {core} there")
    for sid in ours:
        if sid not in theirs:
            problems.append(f"{sid}: here, missing from floor-systems.js")
    print(json.dumps({"ok": not problems, "problems": problems}))
    return 0 if not problems else 1


COMMANDS = {
    "systems": cmd_systems,
    "cached": cmd_cached,
    "games": cmd_games,
    "launch": cmd_launch,
    "shelves": cmd_shelves,
    "extract": cmd_extract,
    "check-map": cmd_check_map,
}


def main(argv: list[str]) -> int:
    if len(argv) < 2 or argv[1] in ("-h", "--help"):
        print(f"usage: {Path(argv[0]).name} "
              f"{{{'|'.join(COMMANDS)}}} [args]", file=sys.stderr)
        return 2
    fn = COMMANDS.get(argv[1])
    if not fn:
        print(json.dumps({"ok": False, "error": f"unknown command {argv[1]}"}))
        return 2
    return fn(argv[2:])


if __name__ == "__main__":
    sys.exit(main(sys.argv))
