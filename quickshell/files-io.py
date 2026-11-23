#!/usr/bin/env python3
"""Backend for Files.qml — places, listing, and the real file operations.

2026-11-19: grown from a lister into the engine of a real file manager.
The LOGIC is ported from /opt/nyxus/nyxus_files.py (Gio copy/move, the
freedesktop Trash with .trashinfo Put Back, the shared thumbnail cache,
Open With from the MIME database); the UI stays the glass Files.qml.

Commands (all print JSON on stdout; `transfer` and `thumbs` stream one JSON
object per line so the window can show progress):

  places                                 sidebar: places, devices, bookmarks
  list <path> [hidden 0|1]               a folder (or trash:///)
  mkdir <path> | touch <path>            new folder / new empty file
  rename <path> <new name>               same folder, never overwrites
  trash <path>...                        freedesktop Trash (gio trash)
  restore <trash path>...                Put Back from .trashinfo
  emptytrash                             the home Trash, for good
  transfer copy|move <dest dir> <path>...   Gio copy/move, "name (2)" on clash
  clipset copy|cut <path>...             text/uri-list onto the clipboard
  clipget                                {op, paths} from the clipboard
  thumbs <path>...                       cached thumbnails (lazily made)
  props <path>                           size, dates, permissions, type
  apps <path>                            .desktop apps for the MIME type
  openwith <desktop id> <path>           launch one of them
  unmount <mount path>                   gio mount -u
  open <path> | writepick <dest> <text>
  resolve <typed text> <cwd>             path bar: ~ / relative / file:// / trash
  search <folder> <hidden 0|1> <query>   recursive, streams hits, capped at 500
  undo | undolist                        Ctrl+Z journal (last 20 trash/rename/move)
  preview <path>                         Space quick look: image / text / pdf page
"""
from __future__ import annotations

import hashlib
import json
import os
import pwd
import grp
import shutil
import stat
import subprocess
import sys
import time
import urllib.parse
from pathlib import Path

HOME = Path.home()
DATA_HOME = Path(os.environ.get("XDG_DATA_HOME") or (HOME / ".local/share"))
TRASH_FILES = DATA_HOME / "Trash/files"
TRASH_INFO = DATA_HOME / "Trash/info"
THUMB_DIR = Path(os.environ.get("XDG_CACHE_HOME") or (HOME / ".cache")) / "thumbnails/normal"
THUMB_PX = 128
THUMB_MAX_BYTES = 80 * 1024 * 1024
DISCOVERED_CAP = 6

_Gio = None


def gio():
    """Gio, imported only by the commands that need it (listing stays fast)."""
    global _Gio
    if _Gio is None:
        import gi
        gi.require_version("Gio", "2.0")
        from gi.repository import Gio as _G
        _Gio = _G
    return _Gio


def out(obj) -> None:
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()


def _xdg_user_dirs() -> dict[str, Path]:
    res: dict[str, Path] = {}
    cfg = HOME / ".config/user-dirs.dirs"
    try:
        for line in cfg.read_text(encoding="utf-8", errors="replace").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            v = v.strip().strip('"').replace("$HOME", str(HOME))
            res[k] = Path(v)
    except OSError:
        pass
    return res


def _mounts() -> list[dict]:
    """User-visible mounts (USB sticks, SD cards, phones) — /run/media,
    /media and /mnt, plus anything gio knows about that has a local path."""
    rows: list[dict] = []
    seen: set[str] = set()
    try:
        with open("/proc/self/mounts", encoding="utf-8") as fh:
            for line in fh:
                parts = line.split()
                if len(parts) < 3:
                    continue
                mp = parts[1].replace("\\040", " ")
                if not (mp.startswith("/run/media/") or mp.startswith("/media/")
                        or mp.startswith("/mnt/")):
                    continue
                if mp in seen:
                    continue
                seen.add(mp)
                rows.append({"label": os.path.basename(mp) or mp, "path": mp,
                             "kind": "drive", "fs": parts[2]})
    except OSError:
        pass
    return rows


def _bookmarks(skip: set[str]) -> list[dict]:
    rows = []
    for f in (HOME / ".config/gtk-3.0/bookmarks", HOME / ".config/gtk-4.0/bookmarks"):
        try:
            lines = f.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        for line in lines:
            line = line.strip()
            if not line.startswith("file://"):
                continue
            uri, _, label = line.partition(" ")
            p = urllib.parse.unquote(urllib.parse.urlparse(uri).path)
            real = os.path.realpath(p)
            if real in skip or not os.path.isdir(p):
                continue
            skip.add(real)
            rows.append({"label": label or os.path.basename(p) or p, "path": p,
                         "kind": "bookmark"})
    return rows


def places() -> dict:
    xdg = _xdg_user_dirs()

    def user_dir(key: str, fallback: str) -> Path:
        p = xdg.get(key)
        if p is not None and p != HOME:
            return p
        return HOME / fallback

    known = [
        ("Home", str(HOME)),
        ("Desktop", str(user_dir("XDG_DESKTOP_DIR", "Desktop"))),
        ("Documents", str(user_dir("XDG_DOCUMENTS_DIR", "Documents"))),
        ("Downloads", str(user_dir("XDG_DOWNLOAD_DIR", "Downloads"))),
        ("Pictures", str(user_dir("XDG_PICTURES_DIR", "Pictures"))),
        ("Music", str(user_dir("XDG_MUSIC_DIR", "Music"))),
        ("Videos", str(user_dir("XDG_VIDEOS_DIR", "Videos"))),
    ]
    rows = []
    seen: set[str] = set()
    for label, raw in known:
        p = Path(raw)
        try:
            if not p.is_dir():
                continue
            if p != HOME:
                try:
                    if next(os.scandir(p), None) is None:
                        continue
                except OSError:
                    continue
            rows.append({"label": label, "path": str(p), "kind": "place"})
            seen.add(os.path.realpath(p))
        except OSError:
            continue
    rest = []
    try:
        for entry in HOME.iterdir():
            if entry.name.startswith("."):
                continue
            try:
                if not entry.is_dir():
                    continue
                real = os.path.realpath(entry)
            except OSError:
                continue
            if real in seen:
                continue
            seen.add(real)
            rest.append(entry)
    except OSError:
        pass
    rest.sort(key=lambda p: (p.name.lower(), p.name))
    for entry in rest[:DISCOVERED_CAP]:
        rows.append({"label": entry.name, "path": str(entry), "kind": "folder"})
    rows.append({"label": "Trash", "path": "trash:///", "kind": "trash"})
    rows.append({"label": "Root", "path": "/", "kind": "root"})
    # Bookmarks that the places list already shows are not repeated.
    skip = set(seen)
    return {"places": rows, "devices": _mounts(), "bookmarks": _bookmarks(skip)}


def _fmt_size(n: int) -> str:
    if n < 1024:
        return f"{n} B"
    # 1024-based, so the label is KiB/MiB/GiB (QA 2026-11-20: was "GB").
    for unit, div in (("KiB", 1024), ("MiB", 1024 ** 2), ("GiB", 1024 ** 3), ("TiB", 1024 ** 4)):
        if n < div * 1024 or unit == "TiB":
            v = n / div
            return f"{v:.0f} {unit}" if v >= 10 else f"{v:.1f} {unit}"
    return f"{n} B"


# ── types ──────────────────────────────────────────────────────────────
_EXT_KIND = {}
for _k, _exts in {
    "image": "png jpg jpeg gif webp bmp svg tif tiff ico heic avif jxl",
    "video": "mp4 mkv webm avi mov m4v wmv flv mpg mpeg ts",
    "audio": "mp3 flac ogg opus wav m4a aac wma aiff",
    "archive": "zip tar gz tgz bz2 tbz2 xz txz zst tzst 7z rar deb rpm iso",
    "pdf": "pdf",
    "code": "py js ts qml c h cpp hpp rs go java sh bash zsh fish rb php lua "
            "json yaml yml toml xml html css ini conf frag vert glsl sql",
    "text": "txt md rst log csv org tex",
    "doc": "odt ods odp doc docx xls xlsx ppt pptx rtf epub",
}.items():
    for _e in _exts.split():
        _EXT_KIND[_e] = _k


def _kind(name: str, is_dir: bool) -> str:
    if is_dir:
        return "folder"
    ext = name.rsplit(".", 1)[-1].lower() if "." in name else ""
    return _EXT_KIND.get(ext, "file")


def _type_label(name: str, is_dir: bool) -> str:
    if is_dir:
        return ""
    return name.rsplit(".", 1)[-1].lower() if "." in name[1:] else ""


def _thumb_path(p: str) -> Path:
    uri = Path(p).as_uri()
    return THUMB_DIR / (hashlib.md5(uri.encode("utf-8")).hexdigest() + ".png")


def _png_mtime(png: Path):
    """Thumb::MTime from a PNG's tEXt chunks (freedesktop thumbnail spec)."""
    try:
        with open(png, "rb") as fh:
            if fh.read(8) != b"\x89PNG\r\n\x1a\n":
                return None
            while True:
                hdr = fh.read(8)
                if len(hdr) < 8:
                    return None
                ln = int.from_bytes(hdr[:4], "big")
                typ = hdr[4:8]
                if typ == b"IDAT" or typ == b"IEND":
                    return None
                data = fh.read(ln)
                fh.read(4)
                if typ == b"tEXt" and data.startswith(b"Thumb::MTime\x00"):
                    return int(data.split(b"\x00", 1)[1].decode() or 0)
    except (OSError, ValueError):
        return None


def _fresh_thumb(p: str, mtime: int):
    t = _thumb_path(p)
    try:
        tst = t.stat()
    except OSError:
        return None
    rec = _png_mtime(t)
    if rec is not None:
        return str(t) if rec == int(mtime) else None
    return str(t) if tst.st_mtime >= mtime else None


def _rec(path: Path, name: str, st, is_dir: bool) -> dict:
    kind = _kind(name, is_dir)
    r = {
        "name": name,
        "path": str(path),
        "dir": is_dir,
        "kind": kind,
        "type": _type_label(name, is_dir),
        "hidden": name.startswith("."),
        "link": stat.S_ISLNK(st.st_mode),
        "size": 0 if is_dir else int(st.st_size),
        "sizeText": "—" if is_dir else _fmt_size(int(st.st_size)),
        "mtime": int(st.st_mtime),
        "mtimeText": time.strftime("%Y-%m-%d %H:%M", time.localtime(st.st_mtime)),
        "thumb": "",
    }
    if kind in ("image", "video"):
        r["thumb"] = _fresh_thumb(str(path), int(st.st_mtime)) or ""
    return r


def _list_dir(path: Path, hidden: bool) -> dict:
    folders, files = [], []
    try:
        entries = list(os.scandir(path))
    except OSError as e:
        return {"ok": False, "error": str(e), "path": str(path), "entries": [],
                "folders": 0, "files": 0, "free": ""}
    hidden_n = 0
    for ent in entries:
        if ent.name.startswith("."):
            hidden_n += 1
            if not hidden:
                continue
        try:
            st = ent.stat(follow_symlinks=False)
            is_dir = stat.S_ISDIR(st.st_mode)
            if stat.S_ISLNK(st.st_mode):
                try:
                    is_dir = ent.is_dir(follow_symlinks=True)
                except OSError:
                    pass
        except OSError:
            continue
        rec = _rec(Path(path) / ent.name, ent.name, st, is_dir)
        (folders if is_dir else files).append(rec)
    folders.sort(key=lambda r: r["name"].lower())
    files.sort(key=lambda r: r["name"].lower())
    free = ""
    try:
        du = shutil.disk_usage(path)
        free = f"{du.free / (1024 ** 3):.1f} GiB free"
    except OSError:
        pass
    return {
        "ok": True,
        "path": str(path),
        "label": "Home" if path == HOME else path.name or str(path),
        "entries": folders + files,
        "folders": len(folders),
        "files": len(files),
        "hiddenCount": hidden_n,
        "free": free,
        "writable": os.access(path, os.W_OK),
    }


# ── trash (freedesktop spec, home trash) ───────────────────────────────
def _trashinfo(name: str) -> dict:
    info = TRASH_INFO / (name + ".trashinfo")
    res = {"orig": "", "deleted": ""}
    try:
        for line in info.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith("Path="):
                raw = urllib.parse.unquote(line[5:].strip())
                # Relative paths are relative to the trash's top dir; the
                # home trash's top dir is $XDG_DATA_HOME's filesystem root,
                # and in practice the home trash always stores absolute ones.
                res["orig"] = raw if raw.startswith("/") else str(DATA_HOME.parent / raw)
            elif line.startswith("DeletionDate="):
                res["deleted"] = line.split("=", 1)[1].strip().replace("T", " ")[:16]
    except OSError:
        pass
    return res


def _list_trash() -> dict:
    entries = []
    if TRASH_FILES.is_dir():
        try:
            for ent in os.scandir(TRASH_FILES):
                try:
                    st = ent.stat(follow_symlinks=False)
                    is_dir = stat.S_ISDIR(st.st_mode)
                except OSError:
                    continue
                r = _rec(Path(TRASH_FILES) / ent.name, ent.name, st, is_dir)
                ti = _trashinfo(ent.name)
                r["orig"] = ti["orig"]
                r["trashed"] = True
                if ti["orig"]:
                    r["name"] = os.path.basename(ti["orig"]) or ent.name
                if ti["deleted"]:
                    r["mtimeText"] = ti["deleted"]
                entries.append(r)
        except OSError:
            pass
    entries.sort(key=lambda r: r["name"].lower())
    return {
        "ok": True,
        "path": "trash:///",
        "label": "Trash",
        "entries": entries,
        "folders": sum(1 for e in entries if e["dir"]),
        "files": sum(1 for e in entries if not e["dir"]),
        "hiddenCount": 0,
        "free": "",
        "writable": False,
    }


def _unique(dest_dir: Path, name: str) -> Path:
    """`name`, or `name (2)`, `name (3)` … — the extension stays last."""
    cand = dest_dir / name
    if not os.path.lexists(cand):
        return cand
    stem, ext = name, ""
    if not name.startswith(".") and "." in name:
        stem, ext = name.rsplit(".", 1)
        ext = "." + ext
        if stem.endswith(".tar"):
            stem, ext = stem[:-4], ".tar" + ext
    n = 2
    while True:
        cand = dest_dir / f"{stem} ({n}){ext}"
        if not os.path.lexists(cand):
            return cand
        n += 1


def cmd_list(raw: str, hidden: bool) -> None:
    if raw in ("trash:///", "trash:"):
        out(_list_trash())
        return
    p = Path(os.path.expanduser(raw or str(HOME))).resolve()
    out(_list_dir(p, hidden))


def cmd_mkdir(raw: str) -> None:
    p = Path(os.path.expanduser(raw))
    p.mkdir(parents=False, exist_ok=False)
    out({"ok": True, "path": str(p)})


def cmd_touch(raw: str) -> None:
    p = Path(os.path.expanduser(raw))
    fd = os.open(p, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o644)
    os.close(fd)
    out({"ok": True, "path": str(p)})


def cmd_rename(raw: str, new: str) -> None:
    p = Path(raw)
    new = new.strip()
    if not new or "/" in new or new in (".", ".."):
        out({"ok": False, "error": "That name cannot be used"})
        return
    dest = p.parent / new
    if dest == p:
        out({"ok": True, "path": str(p)})
        return
    if os.path.lexists(dest) and not os.path.samefile(dest, p):
        out({"ok": False, "error": f"“{new}” already exists"})
        return
    os.rename(p, dest)
    journal_add({"t": "rename", "old": str(p), "new": str(dest),
                 "label": f"Renamed “{p.name}” to “{dest.name}”"})
    out({"ok": True, "path": str(dest), "old": str(p)})


_LAST_TRASH_NAME = ""


def _home_trash(p: Path) -> bool:
    """Trash `p` into the home trash per the freedesktop spec, when it lives
    on the same filesystem as the home trash (a rename, never a copy).
    Returns False when it does not, so the caller hands it to `gio trash`
    (which knows the per-mount $topdir/.Trash-$uid rules)."""
    try:
        DATA_HOME.mkdir(parents=True, exist_ok=True)
        if os.lstat(p).st_dev != os.stat(DATA_HOME).st_dev:
            return False
        TRASH_FILES.mkdir(parents=True, exist_ok=True, mode=0o700)
        TRASH_INFO.mkdir(parents=True, exist_ok=True, mode=0o700)
    except OSError:
        return False
    stem = p.name
    n = 1
    while True:
        name = stem if n == 1 else f"{stem}.{n}"
        info = TRASH_INFO / (name + ".trashinfo")
        try:
            # The .trashinfo is claimed FIRST, with O_EXCL — that is the
            # spec's lock against two trashers picking the same name.
            fd = os.open(info, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
        except FileExistsError:
            n += 1
            continue
        if os.path.lexists(TRASH_FILES / name):
            os.close(fd)
            os.unlink(info)
            n += 1
            continue
        break
    body = ("[Trash Info]\nPath=%s\nDeletionDate=%s\n"
            % (urllib.parse.quote(str(p.absolute())), time.strftime("%Y-%m-%dT%H:%M:%S")))
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write(body)
    try:
        os.rename(p, TRASH_FILES / name)
    except OSError:
        os.unlink(info)
        raise
    global _LAST_TRASH_NAME
    _LAST_TRASH_NAME = name
    return True


def cmd_trash(paths: list[str]) -> None:
    done, failed, undo_items = 0, [], []
    for raw in paths:
        p = Path(os.path.expanduser(raw))
        absp = str(p.absolute())
        try:
            if _home_trash(p):
                done += 1
                undo_items.append({"orig": absp, "name": _LAST_TRASH_NAME})
                continue
        except OSError as e:
            failed.append(f"{p.name}: {e}")
            continue
        r = subprocess.run(["gio", "trash", "--", str(p)], capture_output=True, text=True)
        if r.returncode == 0:
            done += 1
            undo_items.append({"orig": absp, "name": ""})
        else:
            failed.append(f"{p.name}: {r.stderr.strip() or 'could not be trashed'}")
    if undo_items:
        journal_add({"t": "trash", "items": undo_items,
                     "label": f"Moved {_short([os.path.basename(i['orig']) for i in undo_items])} to Trash"})
    out({"ok": not failed, "count": done, "error": failed[0] if failed else ""})


def cmd_restore(paths: list[str]) -> None:
    back, failed = 0, []
    for raw in paths:
        p = Path(raw)
        try:
            if p.parent.resolve() != TRASH_FILES.resolve():
                failed.append(f"{p.name}: not in the Trash")
                continue
        except OSError:
            continue
        ti = _trashinfo(p.name)
        if not ti["orig"]:
            failed.append(f"{p.name}: no recorded original location")
            continue
        dest = Path(ti["orig"])
        try:
            dest.parent.mkdir(parents=True, exist_ok=True)
            if os.path.lexists(dest):
                dest = _unique(dest.parent, dest.name)
            shutil.move(str(p), str(dest))
            try:
                (TRASH_INFO / (p.name + ".trashinfo")).unlink()
            except OSError:
                pass
            back += 1
        except OSError as e:
            failed.append(f"{p.name}: {e}")
    out({"ok": not failed, "count": back, "error": failed[0] if failed else ""})


def cmd_emptytrash() -> None:
    gone, failed = 0, []
    for d in (TRASH_FILES, TRASH_INFO):
        if not d.is_dir():
            continue
        for ent in list(os.scandir(d)):
            try:
                if ent.is_dir(follow_symlinks=False):
                    shutil.rmtree(ent.path)
                else:
                    os.unlink(ent.path)
                if d == TRASH_FILES:
                    gone += 1
            except OSError as e:
                failed.append(str(e))
    try:
        (DATA_HOME / "Trash/directorysizes").unlink()
    except OSError:
        pass
    out({"ok": not failed, "count": gone, "error": failed[0] if failed else ""})


# ── copy / move ────────────────────────────────────────────────────────
def _tree_size(p: Path) -> int:
    try:
        st = p.lstat()
    except OSError:
        return 0
    if not stat.S_ISDIR(st.st_mode):
        return st.st_size
    total = 0
    for root, dirs, files in os.walk(p):
        for f in files:
            try:
                total += os.lstat(os.path.join(root, f)).st_size
            except OSError:
                pass
    return total


class _Progress:
    def __init__(self, total: int, count: int):
        self.total = max(1, total)
        self.done = 0
        self.count = count
        self.index = 0
        self.last = 0.0
        self.base = 0

    def tick(self, cur: int, force: bool = False):
        now = time.monotonic()
        if force or now - self.last > 0.15:
            self.last = now
            out({"progress": min(1.0, (self.base + cur) / self.total),
                 "index": self.index, "count": self.count})


def _copy_tree(src: Path, dst: Path, prog: _Progress) -> None:
    G = gio()
    flags = G.FileCopyFlags.NOFOLLOW_SYMLINKS | G.FileCopyFlags.ALL_METADATA
    st = src.lstat()
    if stat.S_ISDIR(st.st_mode):
        dst.mkdir()
        for ent in sorted(os.scandir(src), key=lambda e: e.name):
            _copy_tree(Path(ent.path), dst / ent.name, prog)
        try:
            shutil.copystat(src, dst, follow_symlinks=False)
        except OSError:
            pass
        return
    size = st.st_size if stat.S_ISREG(st.st_mode) else 0
    G.File.new_for_path(str(src)).copy(
        G.File.new_for_path(str(dst)), flags, None,
        lambda cur, tot, *_: prog.tick(cur), None)
    prog.base += size
    prog.tick(0)


def cmd_transfer(op: str, dest_raw: str, paths: list[str]) -> None:
    G = gio()
    dest_dir = Path(dest_raw)
    if not dest_dir.is_dir():
        out({"ok": False, "done": True, "error": "The destination is not a folder"})
        return
    srcs = [Path(p) for p in paths if p]
    total = sum(_tree_size(s) for s in srcs)
    prog = _Progress(total, len(srcs))
    made, failed, moved = [], [], []
    for i, src in enumerate(srcs):
        prog.index = i + 1
        try:
            if not os.path.lexists(src):
                raise OSError(f"{src.name} no longer exists")
            if src.is_dir() and not src.is_symlink():
                try:
                    dest_dir.resolve().relative_to(src.resolve())
                    raise OSError(f"cannot put {src.name} inside itself")
                except ValueError:
                    pass
            if op == "move" and src.parent.resolve() == dest_dir.resolve():
                prog.base += _tree_size(src)
                continue  # moving into the folder it is already in: nothing
            dst = _unique(dest_dir, src.name)
            if op == "move":
                try:
                    G.File.new_for_path(str(src)).move(
                        G.File.new_for_path(str(dst)),
                        G.FileCopyFlags.NOFOLLOW_SYMLINKS | G.FileCopyFlags.NO_FALLBACK_FOR_MOVE
                        | G.FileCopyFlags.ALL_METADATA, None, None, None)
                    prog.base += _tree_size(dst)
                except Exception:
                    # Different filesystem: copy, then remove the original
                    # only once the copy finished without an error.
                    _copy_tree(src, dst, prog)
                    if src.is_dir() and not src.is_symlink():
                        shutil.rmtree(src)
                    else:
                        os.unlink(src)
            else:
                _copy_tree(src, dst, prog)
            made.append(str(dst))
            if op == "move":
                moved.append([str(src), str(dst)])
        except Exception as e:  # noqa: BLE001 — every failure is reported
            msg = getattr(e, "message", None) or str(e)
            failed.append(f"{src.name}: {msg}")
        prog.tick(0, force=True)
    if moved:
        journal_add({"t": "move", "pairs": moved,
                     "label": f"Moved {_short([os.path.basename(m[1]) for m in moved])}"})
    out({"ok": not failed, "done": True, "op": op, "made": made,
         "error": failed[0] if failed else "", "failed": len(failed)})


# ── clipboard ──────────────────────────────────────────────────────────
def cmd_clipset(op: str, paths: list[str]) -> None:
    uris = "\r\n".join(Path(p).as_uri() for p in paths) + "\r\n"
    try:
        subprocess.Popen(["wl-copy", "--type", "text/uri-list"], stdin=subprocess.PIPE,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True).communicate(uris.encode(), timeout=3)
        out({"ok": True, "op": op, "count": len(paths)})
    except (OSError, subprocess.TimeoutExpired) as e:
        out({"ok": False, "error": str(e)})


def _parse_uris(text: str) -> list[str]:
    res = []
    for line in text.replace("\r", "\n").split("\n"):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("file://"):
            res.append(urllib.parse.unquote(urllib.parse.urlparse(line).path))
        elif line.startswith("/") and os.path.lexists(line):
            res.append(line)
    return res


def cmd_clipget() -> None:
    types = ""
    try:
        types = subprocess.run(["wl-paste", "--list-types"], capture_output=True,
                               text=True, timeout=1.5).stdout
    except (OSError, subprocess.TimeoutExpired):
        pass
    op, paths = "copy", []
    for mime in ("x-special/gnome-copied-files", "text/uri-list", "text/plain"):
        if mime not in types.split():
            continue
        try:
            text = subprocess.run(["wl-paste", "--no-newline", "--type", mime],
                                  capture_output=True, text=True, timeout=1.5).stdout
        except (OSError, subprocess.TimeoutExpired):
            continue
        if mime == "x-special/gnome-copied-files":
            first, _, rest = text.partition("\n")
            if first.strip() in ("cut", "copy"):
                op = "move" if first.strip() == "cut" else "copy"
                text = rest
        paths = [p for p in _parse_uris(text) if os.path.lexists(p)]
        if paths:
            break
    out({"ok": True, "op": op, "paths": paths})


# ── thumbnails (shared freedesktop cache, made lazily) ─────────────────
def _make_thumb(src: Path, kind: str) -> str:
    st = src.stat()
    if st.st_size > THUMB_MAX_BYTES:
        return ""
    cached = _fresh_thumb(str(src), int(st.st_mtime))
    if cached:
        return cached
    THUMB_DIR.mkdir(parents=True, exist_ok=True, mode=0o700)
    dest = _thumb_path(str(src))
    tmp = dest.with_name(f"{dest.stem}.{os.getpid()}.tmp.png")
    uri = src.as_uri()
    if kind == "video":
        argv = ["ffmpegthumbnailer", "-i", str(src), "-o", str(tmp), "-s", str(THUMB_PX), "-c", "png"]
    else:
        argv = ["magick", str(src) + "[0]", "-auto-orient", "-thumbnail",
                f"{THUMB_PX}x{THUMB_PX}>", "-set", "Thumb::URI", uri,
                "-set", "Thumb::MTime", str(int(st.st_mtime)), "png:" + str(tmp)]
    try:
        r = subprocess.run(argv, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        r = None
    if r is None or r.returncode != 0 or not tmp.exists():
        try:
            tmp.unlink()
        except OSError:
            pass
        return ""
    os.chmod(tmp, 0o600)
    os.replace(tmp, dest)
    # If the helper did not record Thumb::MTime, the cache file's own mtime
    # (now) is newer than the source, which the freshness fallback accepts.
    return str(dest)


def cmd_thumbs(paths: list[str]) -> None:
    for raw in paths:
        p = Path(raw)
        k = _kind(p.name, False)
        if k not in ("image", "video"):
            continue
        try:
            t = _make_thumb(p, k)
        except OSError:
            t = ""
        if t:
            out({"path": raw, "thumb": t})
    out({"done": True})


# ── properties / open with ─────────────────────────────────────────────
def _mime(p: str) -> str:
    try:
        G = gio()
        info = G.File.new_for_path(p).query_info("standard::content-type", G.FileQueryInfoFlags.NONE, None)
        return info.get_content_type() or ""
    except Exception:
        return ""


def cmd_props(raw: str) -> None:
    p = Path(raw)
    try:
        st = p.lstat()
    except OSError as e:
        out({"ok": False, "error": str(e)})
        return
    is_dir = stat.S_ISDIR(st.st_mode)
    size, items, partial = st.st_size, 0, False
    if is_dir:
        size, deadline = 0, time.monotonic() + 2.0
        for root, dirs, files in os.walk(p):
            items += len(dirs) + len(files)
            for f in files:
                try:
                    size += os.lstat(os.path.join(root, f)).st_size
                except OSError:
                    pass
            if time.monotonic() > deadline:
                partial = True
                break
    try:
        owner = pwd.getpwuid(st.st_uid).pw_name
    except KeyError:
        owner = str(st.st_uid)
    try:
        group = grp.getgrgid(st.st_gid).gr_name
    except KeyError:
        group = str(st.st_gid)
    fmt = lambda t: time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(t))  # noqa: E731
    mime = "inode/directory" if is_dir else _mime(raw)
    out({
        "ok": True, "name": p.name or raw, "path": raw, "dir": is_dir,
        "mime": mime,
        "size": size, "sizeText": ("≥ " if partial else "") + _fmt_size(size)
        + ("" if is_dir or size < 1024 else f"  ({size:,} bytes)"),
        "items": items,
        "modified": fmt(st.st_mtime), "accessed": fmt(st.st_atime),
        "changed": fmt(st.st_ctime),
        "mode": stat.filemode(st.st_mode), "octal": oct(st.st_mode & 0o7777)[2:].zfill(4),
        "owner": owner, "group": group,
        "link": os.readlink(p) if stat.S_ISLNK(st.st_mode) else "",
    })


def cmd_apps(raw: str) -> None:
    G = gio()
    mime = "inode/directory" if os.path.isdir(raw) else _mime(raw)
    apps, seen = [], set()
    default = G.AppInfo.get_default_for_type(mime, False) if mime else None
    cands = ([default] if default else []) + (list(G.AppInfo.get_all_for_type(mime)) if mime else [])
    for a in cands:
        aid = a.get_id() or ""
        if not aid or aid in seen or not a.should_show():
            continue
        seen.add(aid)
        apps.append({"id": aid, "name": a.get_display_name() or aid,
                     "default": bool(default and aid == default.get_id())})
    out({"ok": True, "mime": mime, "apps": apps})


def cmd_openwith(app_id: str, raw: str) -> None:
    G = gio()
    try:
        a = G.DesktopAppInfo.new(app_id)
    except TypeError:
        a = None
    if a is None:
        out({"ok": False, "error": "That app is not installed"})
        return
    ok = a.launch([G.File.new_for_path(raw)], None)
    out({"ok": bool(ok)})


def cmd_unmount(raw: str) -> None:
    r = subprocess.run(["gio", "mount", "-u", raw], capture_output=True, text=True)
    out({"ok": r.returncode == 0, "error": r.stderr.strip()})


def cmd_open(raw: str) -> None:
    subprocess.Popen(["xdg-open", raw], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     start_new_session=True)
    out({"ok": True})


# ═══ 2026-11-21 · apps step 4 ═══════════════════════════════════════════
# path bar parsing · recursive search · undo journal · quick preview.

# ── path bar ───────────────────────────────────────────────────────────
def parse_path(text: str, cwd: str = "") -> dict:
    """What the user typed in the path bar -> where to go.

    `~` and `~user` expand, `$HOME`-style variables expand, `file://` URIs are
    unquoted, a relative path is relative to the folder being shown, and
    `trash:` means the Trash view. `..` is resolved lexically (symlinks are
    left alone, so what you typed is what you see). Pure; never raises.
    Returns {ok, kind: dir|file|trash|missing, path, parent, nearest}.
    """
    t = str(text or "").strip()
    if not t:
        return {"ok": True, "kind": "dir", "path": str(HOME), "parent": str(HOME)}
    if t.lower() in ("trash", "trash:", "trash:/", "trash://", "trash:///"):
        return {"ok": True, "kind": "trash", "path": "trash:///", "parent": "trash:///"}
    if t.startswith("file://"):
        t = urllib.parse.unquote(urllib.parse.urlparse(t).path)
    if t.startswith("\"") and t.endswith("\"") and len(t) > 1:
        t = t[1:-1]
    t = os.path.expandvars(t)
    t = os.path.expanduser(t)
    if t.startswith("~"):                      # ~nobody: no such user
        return {"ok": False, "kind": "missing", "path": t, "parent": "", "nearest": str(HOME),
                "error": "No such user"}
    base = cwd if cwd and not cwd.startswith("trash:") else str(HOME)
    if not os.path.isabs(t):
        t = os.path.join(base, t)
    p = os.path.normpath(t)
    if p.startswith("//"):
        p = "/" + p.lstrip("/")
    if os.path.isdir(p):
        return {"ok": True, "kind": "dir", "path": p, "parent": p}
    if os.path.lexists(p):
        return {"ok": True, "kind": "file", "path": p, "parent": os.path.dirname(p) or "/"}
    near = p
    while near != "/" and not os.path.isdir(near):
        near = os.path.dirname(near) or "/"
    return {"ok": False, "kind": "missing", "path": p, "parent": "", "nearest": near,
            "error": f"“{os.path.basename(p) or p}” does not exist"}


def cmd_resolve(text: str, cwd: str) -> None:
    out(parse_path(text, cwd))


# ── recursive search ───────────────────────────────────────────────────
SEARCH_CAP = 500
SEARCH_SECONDS = 45
SEARCH_SKIP = frozenset({".cache", "node_modules", ".git"})


def _matcher(query: str):
    """name -> bool. Words are all required (any order, any case); a `*` or
    `?` in the query switches to a whole-name glob."""
    q = query.strip().lower()
    if not q:
        return lambda name: False
    if "*" in q or "?" in q:
        import fnmatch
        return lambda name: fnmatch.fnmatchcase(name.lower(), q)
    words = q.split()
    return lambda name: all(w in name.lower() for w in words)


def search_walk(root: Path, query: str, hidden: bool, cap: int = SEARCH_CAP,
                seconds: float = SEARCH_SECONDS):
    """Breadth-first walk under `root` (shallow results first). Yields
    ("hit", rec) and finally ("done", {count, capped, scanned, timeout}).
    Never follows symlinked folders; skips .cache, node_modules and .git
    everywhere, and other dot-folders unless `hidden`."""
    from collections import deque
    match = _matcher(query)
    t0 = time.monotonic()
    queue = deque([root])
    count = scanned = 0
    capped = timeout = False
    while queue and not capped:
        d = queue.popleft()
        scanned += 1
        if time.monotonic() - t0 > seconds:
            timeout = True
            break
        try:
            it = os.scandir(d)
        except OSError:
            continue
        with it:
            for ent in it:
                name = ent.name
                if name.startswith(".") and not hidden:
                    continue
                try:
                    is_dir = ent.is_dir(follow_symlinks=False)
                except OSError:
                    continue
                if is_dir and name in SEARCH_SKIP:
                    continue
                if match(name):
                    try:
                        st = ent.stat(follow_symlinks=False)
                    except OSError:
                        continue
                    if not is_dir and stat.S_ISLNK(st.st_mode):
                        try:
                            is_dir = ent.is_dir(follow_symlinks=True)
                        except OSError:
                            pass
                    rec = _rec(Path(d) / name, name, st, is_dir)
                    rel = os.path.relpath(str(d), str(root))
                    rec["where"] = "" if rel == "." else rel
                    yield ("hit", rec)
                    count += 1
                    if count >= cap:
                        capped = True
                        break
                if is_dir:
                    queue.append(Path(d) / name)
    yield ("done", {"count": count, "capped": capped, "scanned": scanned, "timeout": timeout})


def cmd_search(raw_root: str, hidden: bool, query: str) -> None:
    """Streams {"hits": [...]} lines, then {"done": true, ...}. The window
    cancels by killing this process; a closed pipe ends it quietly."""
    root = Path(os.path.expanduser(raw_root or str(HOME)))
    if raw_root.startswith("trash:") or not root.is_dir():
        out({"ok": False, "done": True, "error": "Search works inside a folder", "count": 0})
        return
    batch, last = [], time.monotonic()
    try:
        for kind, val in search_walk(root, query, hidden):
            if kind == "hit":
                batch.append(val)
                if len(batch) >= 25 or time.monotonic() - last > 0.2:
                    out({"hits": batch})
                    batch, last = [], time.monotonic()
            else:
                if batch:
                    out({"hits": batch})
                out(dict(val, ok=True, done=True))
    except BrokenPipeError:
        os._exit(0)


# ── undo journal (last 20: trash, rename, move) ───────────────────────
UNDO_MAX = 20
STATE_HOME = Path(os.environ.get("XDG_STATE_HOME") or (HOME / ".local/state"))
JOURNAL = STATE_HOME / "nyxus/files-undo.json"


def _journal_load() -> list:
    try:
        j = json.loads(JOURNAL.read_text(encoding="utf-8"))
        return j if isinstance(j, list) else []
    except (OSError, ValueError):
        return []


def _journal_save(items: list) -> None:
    JOURNAL.parent.mkdir(parents=True, exist_ok=True)
    tmp = JOURNAL.with_name(JOURNAL.name + f".{os.getpid()}.tmp")
    tmp.write_text(json.dumps(items[-UNDO_MAX:]), encoding="utf-8")
    os.replace(tmp, JOURNAL)


def _journal_edit(fn) -> object:
    """Read-modify-write under an flock, so two helpers never lose an entry."""
    import fcntl
    JOURNAL.parent.mkdir(parents=True, exist_ok=True)
    with open(JOURNAL.with_name(JOURNAL.name + ".lock"), "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        items = _journal_load()
        res = fn(items)
        _journal_save(items)
        return res


def journal_add(entry: dict) -> None:
    """Remember one undoable action. Never lets a journal problem fail the
    operation the user actually asked for."""
    entry = dict(entry, ts=int(time.time()))
    try:
        _journal_edit(lambda items: items.append(entry))
    except OSError:
        pass


def _short(names: list) -> str:
    n = len(names)
    return f"“{names[0]}”" if n == 1 else f"{n} items"


def _trash_lookup(orig: str) -> str:
    """Name in the home Trash whose .trashinfo says it came from `orig`
    (the newest, if there are several). '' when there is none."""
    best, best_date = "", ""
    if not TRASH_INFO.is_dir():
        return ""
    for ent in os.scandir(TRASH_INFO):
        if not ent.name.endswith(".trashinfo"):
            continue
        name = ent.name[:-len(".trashinfo")]
        ti = _trashinfo(name)
        if ti["orig"] == orig and os.path.lexists(TRASH_FILES / name) and ti["deleted"] >= best_date:
            best, best_date = name, ti["deleted"]
    return best


def _undo_one(e: dict) -> tuple[int, list]:
    done, failed = 0, []
    t = e.get("t")
    if t == "trash":
        for it in e.get("items", []):
            orig = it.get("orig", "")
            name = it.get("name") or _trash_lookup(orig)
            src = TRASH_FILES / name if name else None
            if not name or not os.path.lexists(src):
                failed.append(f"{os.path.basename(orig)} is no longer in the Trash")
                continue
            try:
                dest = Path(orig)
                dest.parent.mkdir(parents=True, exist_ok=True)
                if os.path.lexists(dest):
                    dest = _unique(dest.parent, dest.name)
                shutil.move(str(src), str(dest))
                try:
                    (TRASH_INFO / (name + ".trashinfo")).unlink()
                except OSError:
                    pass
                done += 1
            except OSError as ex:
                failed.append(f"{os.path.basename(orig)}: {ex}")
    elif t == "rename":
        old, new = Path(e["old"]), Path(e["new"])
        if not os.path.lexists(new):
            failed.append(f"{new.name} is gone")
        elif os.path.lexists(old):
            failed.append(f"“{old.name}” is taken again")
        else:
            try:
                os.rename(new, old)
                done += 1
            except OSError as ex:
                failed.append(str(ex))
    elif t == "move":
        for src, dst in e.get("pairs", []):
            s, d = Path(src), Path(dst)
            if not os.path.lexists(d):
                failed.append(f"{d.name} is gone")
                continue
            try:
                s.parent.mkdir(parents=True, exist_ok=True)
                target = _unique(s.parent, s.name) if os.path.lexists(s) else s
                shutil.move(str(d), str(target))
                done += 1
            except OSError as ex:
                failed.append(f"{d.name}: {ex}")
    else:
        failed.append("unknown action")
    return done, failed


def cmd_undo() -> None:
    """Revert the newest journal entry (Ctrl+Z). An entry that cannot be
    reverted is dropped with a message, so Ctrl+Z never gets stuck on it."""
    def pop(items):
        return items.pop() if items else None
    try:
        e = _journal_edit(pop)
    except OSError as ex:
        out({"ok": False, "error": str(ex)})
        return
    if e is None:
        out({"ok": False, "error": "Nothing to undo", "empty": True})
        return
    done, failed = _undo_one(e)
    out({"ok": not failed, "done": done, "label": e.get("label", ""),
         "error": failed[0] if failed else "", "left": len(_journal_load())})


def cmd_undolist() -> None:
    items = _journal_load()
    out({"ok": True, "items": [i.get("label", "") for i in reversed(items)]})


# ── quick preview (Space) ──────────────────────────────────────────────
PREVIEW_DIR = Path(os.environ.get("XDG_CACHE_HOME") or (HOME / ".cache")) / "nyxus-files/preview"
PREVIEW_TEXT_BYTES = 24 * 1024
_RASTER = {"png", "jpg", "jpeg", "gif", "webp", "bmp", "ico"}


def _render_cached(src: Path, st, argv_fn, tag: str) -> str:
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True, mode=0o700)
    key = hashlib.md5(f"{tag}|{src}|{int(st.st_mtime)}|{st.st_size}".encode()).hexdigest()
    dest = PREVIEW_DIR / (key + ".png")
    if dest.exists():
        return str(dest)
    tmp = dest.with_name(f"{key}.{os.getpid()}.tmp.png")
    try:
        r = subprocess.run(argv_fn(tmp), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        r = None
    if r is None or r.returncode != 0 or not tmp.exists():
        try:
            tmp.unlink()
        except OSError:
            pass
        return ""
    os.replace(tmp, dest)
    return str(dest)


def cmd_preview(raw: str) -> None:
    p = Path(os.path.expanduser(raw))
    try:
        st = p.stat()
    except OSError as e:
        out({"ok": False, "error": str(e)})
        return
    is_dir = stat.S_ISDIR(st.st_mode)
    r = {"ok": True, "kind": "none", "name": p.name or str(p), "src": "", "text": "", "note": "",
         "sizeText": "—" if is_dir else _fmt_size(int(st.st_size)),
         "mtimeText": time.strftime("%Y-%m-%d %H:%M", time.localtime(st.st_mtime))}
    ext = p.name.rsplit(".", 1)[-1].lower() if "." in p.name[1:] else ""
    if is_dir:
        try:
            n = len(os.listdir(p))
        except OSError:
            n = 0
        r.update(kind="dir", note=f"Folder with {n} item{'s' if n != 1 else ''}")
    elif _kind(p.name, False) == "image" and st.st_size <= THUMB_MAX_BYTES:
        if ext in _RASTER:
            r.update(kind="image", src=str(p))
        else:
            png = _render_cached(p, st, lambda t: ["magick", str(p) + "[0]", "-auto-orient",
                                                   "-resize", "1200x1200>", "png:" + str(t)], "img")
            if png:
                r.update(kind="image", src=png)
            else:
                r["note"] = "No preview is available for this picture"
    elif ext == "pdf":
        if shutil.which("pdftoppm") is None:
            r["note"] = "No PDF renderer is installed (pdftoppm)"
        else:
            def argv(t):
                return ["pdftoppm", "-f", "1", "-l", "1", "-r", "90", "-png", "-singlefile",
                        str(p), str(t)[:-4]]
            png = _render_cached(p, st, argv, "pdf")
            if png:
                r.update(kind="pdf", src=png, note="First page")
            else:
                r["note"] = "This PDF could not be rendered"
    else:
        try:
            with open(p, "rb") as fh:
                head = fh.read(PREVIEW_TEXT_BYTES + 1)
        except OSError as e:
            head = None
            r["note"] = str(e)
        if head is not None:
            if b"\x00" in head[:4096]:
                r["note"] = "No preview for this kind of file"
            else:
                txt = head[:PREVIEW_TEXT_BYTES].decode("utf-8", errors="replace")
                r.update(kind="text", text=txt)
                if len(head) > PREVIEW_TEXT_BYTES:
                    r["note"] = "Showing the first 24 KiB"
    out(r)


def main() -> None:
    a = sys.argv[1:]
    op = a[0] if a else "places"
    arg = a[1] if len(a) > 1 else ""
    rest = a[1:]
    try:
        if op == "places":
            out(places())
        elif op == "list":
            cmd_list(arg or str(HOME), len(a) > 2 and a[2] == "1")
        elif op == "mkdir":
            cmd_mkdir(arg)
        elif op == "touch":
            cmd_touch(arg)
        elif op == "rename":
            cmd_rename(arg, a[2] if len(a) > 2 else "")
        elif op == "trash":
            cmd_trash(rest)
        elif op == "restore":
            cmd_restore(rest)
        elif op == "emptytrash":
            cmd_emptytrash()
        elif op == "transfer":
            cmd_transfer(arg, a[2] if len(a) > 2 else "", a[3:])
        elif op == "clipset":
            cmd_clipset(arg, a[2:])
        elif op == "clipget":
            cmd_clipget()
        elif op == "thumbs":
            cmd_thumbs(rest)
        elif op == "props":
            cmd_props(arg)
        elif op == "apps":
            cmd_apps(arg)
        elif op == "openwith":
            cmd_openwith(arg, a[2] if len(a) > 2 else "")
        elif op == "unmount":
            cmd_unmount(arg)
        elif op == "open":
            cmd_open(arg)
        elif op == "resolve":
            cmd_resolve(arg, a[2] if len(a) > 2 else "")
        elif op == "search":
            cmd_search(arg, len(a) > 2 and a[2] == "1", " ".join(a[3:]))
        elif op == "undo":
            cmd_undo()
        elif op == "undolist":
            cmd_undolist()
        elif op == "preview":
            cmd_preview(arg)
        elif op == "writepick":
            dest = Path(arg)
            text = a[2] if len(a) > 2 else ""
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_text(text if text.endswith("\n") or text == "" else text + "\n", encoding="utf-8")
            out({"ok": True, "path": str(dest)})
        else:
            out({"ok": False, "error": "unknown"})
    except Exception as e:  # noqa: BLE001 — the window shows the message
        out({"ok": False, "done": True, "error": getattr(e, "message", None) or str(e)})


if __name__ == "__main__":
    main()
