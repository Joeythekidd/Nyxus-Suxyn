#!/usr/bin/env python3
"""firstrun-io.py -- the first hour is not empty (T-0040, PRP-0053 #3).

    firstrun-io.py seed      put the starter things in place, each once; prints one line of JSON

Welcome.qml runs it at shell start, only on an account the installer made ({"done": false} in firstrun.json). It puts in:

    note    one Welcome note in Notes, a short cheat sheet           only when there is no note yet
    walls   the wallpapers Nyxus comes with, in ~/Pictures/Nyxus Wallpapers, and a Photos album of them
                                                                     only when ~/Pictures holds no picture
    guide   the user guide as a PDF in ~/Documents, for Reader       only when there is no PDF there

Rules:
  - ONCE. Each thing is written down in ~/.local/state/nyxus/first-hour.json the first time it is looked at, whether it
    was put in or not needed. Delete any of them and it stays deleted.
  - Nothing that is there is ever replaced.
  - The wallpapers are COPIES (shared blocks on btrfs, so they take no room there), never links: deleting a picture in
    Photos must not take the real wallpaper away.
  - Never in the live ISO session (/run/archiso): that home is thrown away.

Pure standard library. No network.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
HOME = Path.home()
LIVE = Path(os.environ.get("NYXUS_LIVE_FLAG") or "/run/archiso")
DONE = HOME / ".local/state/nyxus/first-hour.json"
NOTES = HOME / ".config/nyxus/notes"
PICTURES = HOME / "Pictures"                 # the same folder photos-io.py reads
ALBUM = "Nyxus Wallpapers"
GUIDE = HERE / "firstrun-user-guide.pdf"
GUIDE_NAME = "Nyxus User Guide.pdf"      # what it is called in Documents
PIC_EXT = {".png", ".jpg", ".jpeg", ".webp", ".heic", ".avif", ".gif", ".tif", ".tiff", ".bmp"}
# parts of the desktop kept beside the wallpapers (the cut-out layers, bar strips, the sign-in wall): the same list
# `nyxus-wallpaper-ctl list` leaves out
NOT_A_PICTURE = re.compile(r"-bg$|-fg$|tile|taskbar|topbar|rightbar|^bar-|login-wall|hyprlock")
# the wallpaper set: the one list `nyxus-wallpaper-ctl list` reads too ($NYXUS_WALLPAPER_SET names another file)
WALL_SET = Path(os.environ.get("NYXUS_WALLPAPER_SET") or HERE / "wallpaper-set.list")
ROOM = 2 * 1024 ** 3                         # the copies are made only with this much left over

NOTE = """Welcome to Nyxus

A few keys worth knowing. This is an ordinary note: change it, or delete it when you are done.

- **Super + Space** opens Start. Type to search for anything.
- **Super + I** opens Settings.
- **Super + /** shows every shortcut.
- **Super + Q** closes a window, **Super + Tab** shows them all.
- **Super + V** is the clipboard history.
- **Print** takes a screenshot.
- **Super + X** locks, restarts or shuts down.

## Where to go next

- **F1** in any app opens Help at the page about that app.
- The guided Tour is in Settings, under About.
- Media has a Radio page with stations ready to play.
- Photos has an album of the wallpapers Nyxus comes with.
- The user guide is in your Documents folder. It opens in Reader.
"""


def _documents() -> Path:
    """The Documents folder of this account, as xdg-user-dirs has it (it is translated on a non-English system)."""
    cfg = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config") / "user-dirs.dirs"
    try:
        m = re.search(r'^XDG_DOCUMENTS_DIR="([^"]+)"', cfg.read_text(encoding="utf-8"), re.M)
    except OSError:
        m = None
    if m:
        d = Path(m.group(1).replace("$HOME", str(HOME)))
        if d.is_absolute() and d != HOME:
            return d
    return HOME / "Documents"


def _holds(folder: Path, exts: set[str] | None) -> bool:
    """Is there a file here (of one of these kinds), at any depth? Hidden files and folders do not count."""
    for _root, dirs, files in os.walk(folder):
        dirs[:] = [d for d in dirs if not d.startswith(".")]
        for f in files:
            if not f.startswith(".") and (exts is None or os.path.splitext(f)[1].lower() in exts):
                return True
    return False


def _wall_set() -> set[str] | None:
    """The names in the wallpaper set, or None when there is no list (then every whole picture counts, as before)."""
    try:
        lines = WALL_SET.read_text(encoding="utf-8").splitlines()
    except OSError:
        return None
    return {n for n in ("".join(ln.split("#", 1)[0].split()) for ln in lines) if n}


def _walls() -> list[Path]:
    names = _wall_set()
    for d in (HOME / ".config/hypr/walls", Path("/usr/share/backgrounds/nyxus")):
        if d.is_dir():
            got = sorted(p for p in d.iterdir() if p.is_file() and p.suffix.lower() in PIC_EXT and not p.name.startswith(".")
                         and not NOT_A_PICTURE.search(p.stem) and (names is None or p.stem in names))
            if got:
                return got
    return []


def seed_note() -> str:
    if NOTES.is_dir() and _holds(NOTES, None):
        return "not needed"
    NOTES.mkdir(parents=True, exist_ok=True)
    with open(NOTES / "Welcome to Nyxus.txt", "x", encoding="utf-8") as f:
        f.write(NOTE)
    return "added"


def seed_walls() -> str:
    if PICTURES.is_dir() and _holds(PICTURES, PIC_EXT):
        return "not needed"
    walls = _walls()
    if not walls:
        return "nothing to add"
    PICTURES.mkdir(parents=True, exist_ok=True)
    if shutil.disk_usage(PICTURES).free < ROOM + sum(p.stat().st_size for p in walls):
        return "no room"
    dest = PICTURES / ALBUM
    dest.mkdir(exist_ok=True)
    subprocess.run(["cp", "--reflink=auto", "--update=none", "--preserve=timestamps", "--", *map(str, walls), str(dest)],
                   check=True, stdin=subprocess.DEVNULL, capture_output=True, timeout=600)
    copies = [str(dest / p.name) for p in walls]
    r = subprocess.run([sys.executable, "-B", str(HERE / "photos-io.py"), "album", "create", ALBUM, *copies],
                       stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=120)
    try:
        ok = bool(json.loads(r.stdout).get("ok"))
    except ValueError:
        ok = False
    return "added" if ok else "added, no album"      # the pictures are in the library either way


def seed_guide() -> str:
    docs = _documents()
    if docs.is_dir() and _holds(docs, {".pdf"}):
        return "not needed"
    if not GUIDE.is_file():
        return "nothing to add"
    docs.mkdir(parents=True, exist_ok=True)
    with open(GUIDE, "rb") as src, open(docs / GUIDE_NAME, "xb") as dst:
        shutil.copyfileobj(src, dst)
    return "added"


def seed() -> dict:
    if LIVE.exists():
        return {"ok": True, "live": True}
    try:
        done = json.loads(DONE.read_text(encoding="utf-8"))
        if not isinstance(done, dict):
            done = {}
    except (OSError, ValueError):
        done = {}
    errors = {}
    for name, fn in (("note", seed_note), ("guide", seed_guide), ("walls", seed_walls)):
        if name in done:
            continue
        try:
            done[name] = fn()
        except (OSError, subprocess.SubprocessError) as e:
            done[name] = "failed"                    # said once, not tried again at every login
            errors[name] = str(e)
        DONE.parent.mkdir(parents=True, exist_ok=True)
        tmp = DONE.with_name(f".{DONE.name}.{os.getpid()}.tmp")
        tmp.write_text(json.dumps(done) + "\n", encoding="utf-8")
        tmp.replace(DONE)
    return {"ok": not errors, "done": done, "errors": errors}


def main(argv: list[str]) -> int:
    if argv[1:] != ["seed"]:
        print("usage: firstrun-io.py seed", file=sys.stderr)
        return 2
    r = seed()
    print(json.dumps(r))
    return 0 if r["ok"] else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
