#!/usr/bin/env python3
"""Backend for Files.qml — places, listing, and the real file operations.

2026-11-19: grown from a lister into the engine of a real file manager.
The LOGIC is ported from the retired GTK file manager (Gio copy/move, the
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
  emptytrash                             every Trash (home + drives), for good; a drive's Trash that is a
                                         link, not ours or open to others is left alone and named
  transfer copy|move <dest dir> <path>...   Gio copy/move, "name (2)" on clash
  clipset copy|cut <path>...             copy: text/uri-list; cut: x-special/gnome-copied-files "cut" (any file manager)
  clipget                                {op, paths} from the clipboard
  clipclear                              empty the clipboard (after a cut has been pasted)
  pasteto <dir>                          paste the clipboard's files into <dir>: copy, or a verified move for a cut,
                                         never overwrites ("name (2)"), one undo step; a finished cut empties the clipboard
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

2026-11-27 (fix-files): xfer <copy|move> <dest> <policy json> <path>... (Replace/Skip/Keep
both, SIGTERM = clean cancel) / conflicts <dest> <path>... / delperm <path>... (no undo; the
window asks first) / archive, copypath, extract <here|folder> on the WHOLE selection /
bookmark add|remove|rename / mount <dev|uri> / mimeset <app> <path> / apps <path> [all] /
openwith <app> <path> [always 1] / unmount <path|uri> [removable 1]. Trash now covers other
drives ($topdir/.Trash-uid). Every error is one plain sentence naming the file.

2026-11-30 (app-files-1130, the full file manager):
  list recent:/// | starred:///          Recent (recently-used.xbel) and Starred views
  star add|remove <path>...              Starred (~/.local/share/nyxus/files-starred.json)
  redo | undolist                        Ctrl+Shift+Z; every undo pushes its inverse to a redo list
  renames <json [[path, new name], ...]> batch rename, all-or-nothing checks, one undo step
  chmod <path> <octal>                   permissions (own files only), undoable
  info <path>                            the preview pane: preview + dimensions / duration / contents
  propsmulti <path>...                   Properties of a selection (count, total size, kinds)
  checksum <path> md5|sha256             on demand, streamed
  templates | newfrom <template> <dir>   New document from ~/Templates (never overwrites)
  link <path>...                         make a symlink beside it ("name (link)")
  compress <zip|tar.gz|tar.xz|tar.zst|7z> <name> <path>...   never overwrites
  extract here|folder [policy] <archive>...  through the Archive app's archive-io.py when present
  complete <text> <cwd>                  path-bar Tab completion
  search <folder> <hidden> <query> [opts json]  type / modified / contents filters
  prefs get | prefs set <json>           view mode, sort, zoom, panes (~/.config/nyxus/files-prefs.json)
Copy/move progress lines now carry bytes, total and the current name. A move across drives is
copy -> fsync -> VERIFY (same tree, same sizes, same bytes) -> remove only the verified source
files, folders last with rmdir (a file that appeared meanwhile is never removed).
"""
from __future__ import annotations

import contextlib
import errno
import hashlib
import warnings
import json
import os
import pwd
import re
import grp
import shutil
import signal
import stat
import subprocess
import sys
import time
import urllib.parse
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nyxus_safe as _safe  # noqa: E402  (a file that can not be read is never written over)
from nyxus_safe import log_exc as _log_exc  # noqa: E402

warnings.filterwarnings("ignore")      # gi deprecation chatter must not reach the window
HOME = Path.home()
DATA_HOME = Path(os.environ.get("XDG_DATA_HOME") or (HOME / ".local/share"))
TRASH_FILES = DATA_HOME / "Trash/files"
THUMB_DIR = Path(os.environ.get("XDG_CACHE_HOME") or (HOME / ".cache")) / "thumbnails/normal"
THUMB_PX = 128
THUMB_MAX_BYTES = 80 * 1024 * 1024
DISCOVERED_CAP = 6
# Test hook: a file in /proc/mounts format (a stand-in mount table). Unset = the real one.
SLOW_TEST = float(os.environ.get("NYXUS_FILES_SLOW") or 0)
# Test hook: seconds to wait at every copy / verify progress step (a big copy you can watch and Cancel).
THROTTLE_TEST = float(os.environ.get("NYXUS_FILES_THROTTLE") or 0)
# How long Eject waits for udisks / gio before answering "did not answer in time" (test hook: short).
UNMOUNT_TIMEOUT = float(os.environ.get("NYXUS_FILES_UNMOUNT_TIMEOUT") or 60)
MOUNTS_FILE = os.environ.get("NYXUS_FILES_MOUNTS") or "/proc/self/mounts"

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


FSYNC_FAILED: list = []     # files whose data could not be flushed to the drive (USB stick pulled, full, ...)
UNDO_NOTE = ""      # set when the undo journal could not be written; added to the reply so Files can say so


def out(obj) -> None:
    if isinstance(obj, dict) and obj.get("ok") and (UNDO_NOTE or FSYNC_FAILED):
        if UNDO_NOTE:
            obj["undoNote"] = UNDO_NOTE
            obj["undoable"] = False
        if FSYNC_FAILED:
            obj["undoNote"] = (obj.get("undoNote", "") + " Some files may not be fully written to the drive — check it before removing it.").strip()
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()


class _TrashUnsafe(OSError):
    """A Trash folder that must not be used, or something in it that must stay. str(e) is the sentence to show."""


def plain(e, name: str = "", act: str = "change") -> str:
    """One short sentence for a failure, naming the file. Never Python text
    ("[Errno 13] ...") and never a path dump. `act` is "open" when the failure
    came from READING (listing a folder, a preview, the source side of a copy),
    so an unreadable folder is not called something he may not "change"."""
    if isinstance(e, _TrashUnsafe):
        return str(e)                        # already one plain sentence
    who = f"“{name}”" if name else "That"
    en = getattr(e, "errno", None)
    msg = str(getattr(e, "message", None) or e)
    low = msg.lower()
    if en in (errno.EACCES, errno.EPERM) or "permission denied" in low or "operation not permitted" in low:
        if act == "open":
            return f"Can't open {who}: no permission to read it." if name else "Can't open that: no permission to read it."
        return f"No permission to change {who}." if name else "No permission to do that here."
    if en == errno.ENOSPC or "no space left" in low:
        return f"Not enough free space for {who}." if name else "Not enough free space."
    if en == errno.EROFS or "read-only" in low:
        return f"{who} is on a read-only disk or folder." if name else "That disk or folder is read-only."
    if en == errno.ENAMETOOLONG or "file name too long" in low or "filename too long" in low:
        return f"The name {who} is too long." if name else "That name is too long."
    if en == errno.ENOENT or "no such file" in low or "not found" in low or "no longer exists" in low:
        return f"{who} was not found. It may have been moved or deleted." if name else "That was not found."
    if en == errno.EEXIST or "file exists" in low or "already exists" in low:
        return f"{who} already exists." if name else "That already exists."
    if en == errno.ENOTEMPTY or "not empty" in low:
        return f"{who} is a folder that is not empty."
    if en == errno.EBUSY or "busy" in low:
        return f"{who} is in use right now."
    if en == errno.EISDIR or "is a directory" in low:
        return f"{who} is a folder."
    if en == errno.ENOTDIR or "not a directory" in low:
        return f"{who} is not a folder."
    if en == errno.EMLINK or en == errno.ELOOP or "too many" in low:
        return f"{who} could not be used (too many links)."
    if "cancel" in low:
        return "Stopped."
    if "not supported" in low:
        return f"{who} cannot be moved to the Trash on this disk." if name else "That is not supported on this disk."
    if en:
        return f"Could not finish with {who}: {os.strerror(en).lower()}."
    return f"Something went wrong with {who}." if name else "Something went wrong."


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


def _lsblk() -> list:
    """Flat list of block devices with rm/hotplug inherited from the parent disk."""
    try:
        r = subprocess.run(["lsblk", "-J", "-o", "NAME,PATH,LABEL,FSTYPE,MOUNTPOINTS,RM,HOTPLUG,TYPE,SIZE,PARTTYPE,RO,MODEL"],
                           capture_output=True, text=True, timeout=5)
        j = json.loads(r.stdout or "{}")
    except (OSError, ValueError, subprocess.SubprocessError):
        return []
    flat = []

    def walk(nodes, inh):
        for n in nodes or []:
            rm = bool(n.get("rm")) or bool(n.get("hotplug")) or inh
            n["removable"] = rm
            flat.append(n)
            walk(n.get("children"), rm)
    walk(j.get("blockdevices"), False)
    return flat


_SKIP_FS = {"swap", "LVM2_member", "crypto_LUKS", "linux_raid_member", "zfs_member", "bcache"}
_ESP = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b"


def _mounts() -> list[dict]:
    """User-visible mounts (USB sticks, SD cards) — /run/media, /media and /mnt —
    plus partitions that are NOT mounted yet (click = mount, no root), plus phones
    and cameras gvfs knows about. Each row says whether it is removable."""
    rows: list[dict] = []
    seen: set[str] = set()
    blk = _lsblk()
    by_path = {b.get("path"): b for b in blk}
    try:
        with open(MOUNTS_FILE, encoding="utf-8") as fh:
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
                b = by_path.get(parts[0]) or {}
                opts = parts[3].split(",") if len(parts) > 3 else []
                rows.append({"label": os.path.basename(mp) or mp, "path": mp,
                             "kind": "drive", "fs": parts[2], "state": "mounted",
                             "removable": bool(b.get("removable")), "dev": parts[0],
                             # mounted read-only (a write-protected card, a damaged filesystem the kernel
                             # remounted ro) or not ours to write: the sidebar says so before a copy fails
                             "readOnly": "ro" in opts or bool(b.get("ro"))
                                         or (os.path.isdir(mp) and not os.access(mp, os.W_OK))})
    except OSError:
        pass
    mounted_devs = {r["dev"] for r in rows}
    for b in blk:
        fs = b.get("fstype")
        mps = [m for m in (b.get("mountpoints") or []) if m]
        if (not fs or fs in _SKIP_FS or mps or b.get("type") not in ("part", "disk", "rom")
                or (b.get("parttype") or "").lower() == _ESP or b.get("path") in mounted_devs
                or b.get("children")):
            continue
        name = b.get("label") or (b.get("model") or "").strip() or f"{b.get('size') or ''} {fs}".strip()
        rows.append({"label": name, "path": "", "kind": "drive", "fs": fs, "state": "unmounted",
                     "removable": bool(b.get("removable")), "dev": b.get("path"),
                     "mountTarget": b.get("path"), "size": b.get("size") or ""})
    try:
        rows += _gvfs_devices(seen)
    except Exception:  # noqa: BLE001 — a phone problem must not break the sidebar
        pass
    return rows


_NET_SCHEMES = ("smb", "sftp", "ssh", "ftp", "ftps", "dav", "davs", "nfs", "afp", "http", "https")


def _gvfs_blocks() -> list:
    """Parse `gio mount -l -i` into [{kind: Volume|Mount|Drive, name, uri, attrs}]."""
    try:
        r = subprocess.run(["gio", "mount", "-l", "-i"], capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return []
    blocks, cur = [], None
    for line in r.stdout.splitlines():
        m = re.match(r"^(Drive|Volume|Mount)\(\d+\): (.*)$", line)
        if m:
            cur = {"kind": m.group(1), "name": m.group(2), "uri": "", "attrs": {}, "text": ""}
            if cur["kind"] == "Mount" and " -> " in cur["name"]:
                cur["name"], _, cur["uri"] = cur["name"].rpartition(" -> ")
            blocks.append(cur)
        elif cur is not None:
            cur["text"] += line + "\n"
            m2 = re.match(r"^\s+([A-Za-z_]+)=(.*)$", line)
            if m2:
                cur["attrs"][m2.group(1)] = m2.group(2).strip()
    return blocks


def _gvfs_devices(seen: set) -> list:
    rows, uris = [], set()
    blocks = _gvfs_blocks()
    for b in blocks:
        if b["kind"] == "Mount" and b["uri"] and not b["uri"].startswith("file://"):
            if b["uri"] in uris:
                continue
            uris.add(b["uri"])
            scheme = b["uri"].split(":", 1)[0]
            path = _uri_path(b["uri"])
            net = scheme in _NET_SCHEMES
            rows.append({"label": b["name"], "path": path, "uri": b["uri"],
                         "kind": "network" if net else "phone", "state": "mounted",
                         "removable": not net, "dev": ""})
        elif b["kind"] == "Volume" and "unix-device" not in b["text"]:
            root = b["attrs"].get("activation_root", "")
            if not root or root in uris or b["attrs"].get("can_mount") != "1":
                continue
            # already mounted? then a Mount block above covers it
            if any(x["kind"] == "Mount" and x["uri"].rstrip("/") == root.rstrip("/") for x in blocks):
                continue
            uris.add(root)
            rows.append({"label": b["name"], "path": "", "uri": root, "mountTarget": root,
                         "kind": "phone", "state": "unmounted", "removable": True, "dev": ""})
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
    # 2026-11-30: other top-level folders of the home are no longer mixed into PLACES (they
    # crowded it); they come back as `folders` and the window offers them only as bookmarks.
    folders = [{"label": e.name, "path": str(e), "kind": "folder"} for e in rest[:DISCOVERED_CAP]]
    rows.append({"label": "Trash", "path": "trash:///", "kind": "trash", "count": _trash_count()})
    rows.append({"label": "Root", "path": "/", "kind": "root"})
    # Bookmarks that the places list already shows are not repeated (the discovered
    # folders are not shown any more, so they do not hide a bookmark).
    skip = {os.path.realpath(r["path"]) for r in rows if r["path"].startswith("/")}
    devs = _mounts()
    for d in devs:
        if d.get("state") == "mounted" and d.get("path"):
            d.update(_usage(d["path"]))
    computer = {"label": "Computer", "path": "/", "kind": "root", "state": "mounted", "removable": False}
    computer.update(_usage("/"))
    home_use = _usage(str(HOME))
    return {"places": rows, "devices": [d for d in devs if d["kind"] != "network"],
            "network": [d for d in devs if d["kind"] == "network"],
            "bookmarks": _bookmarks(skip), "folders": folders, "computer": computer,
            "home": home_use, "recentCount": len(_recent_list(cap=999)),
            "starredCount": len([p for p in _starred_load() if os.path.lexists(p)]),
            "templates": len(_templates())}


def _usage(path: str) -> dict:
    """{size, free, used fraction, freeText, sizeText} for the filesystem holding `path`."""
    try:
        du = shutil.disk_usage(path)
    except OSError:
        return {}
    used = (du.total - du.free) / du.total if du.total else 0.0
    return {"total": du.total, "free": du.free, "usedFrac": round(used, 4),
            "freeText": _fmt_size(du.free) + " free", "sizeText": _fmt_size(du.total)}


def _trash_count() -> int:
    return sum(len(b.names()) for b in _trash_roots())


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
    if kind in ("image", "video", "pdf"):
        r["thumb"] = _fresh_thumb(str(path), int(st.st_mtime)) or ""
    return r


def _dir_items(p: str) -> int:
    """How many things a folder holds (hidden ones included), -1 if it cannot be read."""
    try:
        with os.scandir(p) as it:
            return sum(1 for _ in it)
    except OSError:
        return -1


def _list_dir(path: Path, hidden: bool) -> dict:
    folders, files = [], []
    try:
        entries = list(os.scandir(path))
    except OSError as e:
        # the label too, so the tab and the window title name the folder he is in, not the last one that opened
        return {"ok": False, "error": plain(e, path.name or str(path), "open"), "path": str(path), "entries": [],
                "label": "Home" if path == HOME else path.name or str(path),
                "folders": 0, "files": 0, "free": ""}
    hidden_n = 0
    for ent in entries:
        if _TMP_RE.match(ent.name):
            continue                         # an Undo's own temp copy while it runs: not his file, never counted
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
    # Item counts in the Size column for folders (Nautilus does the same). Cheap scandirs,
    # skipped for a folder with very many subfolders so a big listing stays fast.
    # Never count inside another drive or a cloud mount (Music-5TB is rclone over the internet: a cold
    # count took 20+ s and Files showed an empty window until it finished), and stop counting after a
    # short budget so a slow disk can never hold up the listing. Explorer/Finder skip these too.
    if len(folders) <= 400:
        try:
            base_dev = os.stat(path).st_dev
        except OSError:
            base_dev = None
        deadline = time.monotonic() + 0.4
        for r in folders:
            if time.monotonic() > deadline:
                break
            try:
                if base_dev is not None and os.stat(r["path"]).st_dev != base_dev:
                    continue
            except OSError:
                continue
            n = _dir_items(r["path"])
            if n >= 0:
                r["items"] = n
                r["sizeText"] = "1 item" if n == 1 else f"{n} items"
    stars = set(_starred_load())
    for r in folders + files:
        if r["path"] in stars:
            r["starred"] = True
    free = ""
    use = _usage(str(path))
    if use:
        free = use["freeText"]
    return {
        "ok": True,
        "path": str(path),
        "label": "Home" if path == HOME else path.name or str(path),
        "entries": folders + files,
        "folders": len(folders),
        "files": len(files),
        "hiddenCount": hidden_n,
        "free": free,
        "usedFrac": use.get("usedFrac", -1) if use else -1,
        "writable": os.access(path, os.W_OK),
    }


# ── Recent + Starred (virtual views) ────────────────────────────────────
STARRED = DATA_HOME / "nyxus/files-starred.json"


def _is_list(d) -> bool:
    return isinstance(d, list)


def _starred_load(change: bool = False) -> list:
    """The starred paths, by nyxus_safe's rules (T-0151). `change`: a save follows, so a damaged list is set aside now,
    and a copy is kept of one with entries that are no paths."""
    j, note = _safe.read_json(STARRED, validate=_is_list, look=not change)
    good = [p for p in j or [] if isinstance(p, str)]
    if change and good != (j or []):
        note = _safe.keep_copy(STARRED)
    if change and note:
        _safe.tell("Files", note)
    return good


def cmd_star(action: str, paths: list) -> None:
    with _safe.locked(STARRED):
        cur = _starred_load(change=True)
        n = 0
        for raw in paths:
            p = os.path.abspath(raw)
            if action == "add" and p not in cur and os.path.lexists(p):
                cur.append(p)
                n += 1
            elif action == "remove" and p in cur:
                cur.remove(p)
                n += 1
        err = _safe.write_json(STARRED, cur, indent=0, validate=_is_list)
    if err:
        out({"ok": False, "count": 0, "error": err, "message": err})
        return
    what = _short([os.path.basename(p) for p in paths]) if paths else "Nothing"
    out({"ok": True, "count": n,
         "message": (f"Starred {what}" if action == "add" else f"Removed {what} from Starred") if n
         else ("Already starred" if action == "add" else "Not starred")})


def _recent_list(cap: int = 200) -> list:
    """[(path, visited epoch)] from recently-used.xbel, newest first, files that still exist."""
    import xml.etree.ElementTree as ET
    f = DATA_HOME / "recently-used.xbel"
    try:
        root = ET.parse(f).getroot()
    except (OSError, ET.ParseError):
        return []
    rows = {}
    for bm in root.iter("bookmark"):
        href = bm.get("href") or ""
        if not href.startswith("file://"):
            continue
        p = urllib.parse.unquote(urllib.parse.urlparse(href).path)
        when = bm.get("visited") or bm.get("modified") or bm.get("added") or ""
        try:
            import calendar
            t = calendar.timegm(time.strptime(when[:19], "%Y-%m-%dT%H:%M:%S"))   # xbel times are UTC
        except ValueError:
            t = 0
        if p not in rows or rows[p] < t:
            rows[p] = t
    res = [(p, t) for p, t in rows.items() if os.path.lexists(p)]
    res.sort(key=lambda x: -x[1])
    return res[:cap]


def _virtual(path_key: str, label: str, paths: list, when: dict = None) -> dict:
    entries = []
    for p in paths:
        try:
            st = os.lstat(p)
        except OSError:
            continue
        is_dir = stat.S_ISDIR(st.st_mode) or (stat.S_ISLNK(st.st_mode) and os.path.isdir(p))
        r = _rec(Path(p), os.path.basename(p) or p, st, is_dir)
        r["where"] = os.path.dirname(p).replace(str(HOME), "~", 1)
        if when and p in when:
            r["mtime"] = int(when[p])
            r["mtimeText"] = time.strftime("%Y-%m-%d %H:%M", time.localtime(when[p]))
        if path_key == "starred:///":
            r["starred"] = True
        entries.append(r)
    return {"ok": True, "path": path_key, "label": label, "entries": entries,
            "folders": sum(1 for e in entries if e["dir"]),
            "files": sum(1 for e in entries if not e["dir"]),
            "hiddenCount": 0, "free": "", "writable": False, "virtual": True}


# ── trash (freedesktop spec: the home trash + one per other drive) ─────
def _mount_tops() -> list:
    """Mount points that can carry their own Trash ($topdir/.Trash-uid)."""
    tops = []
    try:
        with open(MOUNTS_FILE, encoding="utf-8") as fh:
            for line in fh:
                parts = line.split()
                if len(parts) < 2:
                    continue
                mp = parts[1].replace("\\040", " ")
                if mp.startswith(("/run/media/", "/media/", "/mnt/")):
                    tops.append(mp)
    except OSError:
        pass
    return tops


# ── a Trash is only ever used through open folders (audit A1, 2026-12-21) ──────
# A stick can carry a .Trash-1000 (or a files / info inside it) that is a LINK to the home folder: by path,
# Empty Trash followed it and wiped the home folder. So every Trash is opened step by step with
# O_DIRECTORY | O_NOFOLLOW, each open folder is checked (fstat on the fd: what was checked is what is used,
# nothing can be swapped in between), and listing, trashing, restoring and deleting all go through those fds.
_DIR_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC
# These keep no permissions: every folder on them shows one made-up mode from the mount line (0777 with
# ntfs-3g), so there it says nothing about who may change the folder. Owner, link and drive still count.
_NO_MODES = {"vfat", "msdos", "exfat", "ntfs", "ntfs3", "fuseblk"}


def _mount_type(top: str) -> str:
    """The file system mounted at `top` (the last line wins, as for the kernel), "" when the table does not say."""
    kind = ""
    try:
        with open(MOUNTS_FILE, encoding="utf-8") as fh:
            for line in fh:
                parts = line.split()
                if len(parts) > 2 and parts[1].replace("\\040", " ") == top:
                    kind = parts[2]
    except OSError:
        pass
    return kind


def _mnt_id(fd: int) -> str:
    """Which mount an open folder is on, "" when /proc cannot say. st_dev alone cannot tell: a folder of the
    SAME disk mounted a second time (mount --bind) has the same one, a btrfs subvolume has another."""
    try:
        with open(f"/proc/self/fdinfo/{fd}", encoding="ascii", errors="replace") as fh:
            for line in fh:
                if line.startswith("mnt_id:"):
                    return line.split(":", 1)[1].strip()
    except OSError:
        pass
    return ""


def _open_own(name: str, dfd: int, modes: bool = True) -> int:
    """Open the folder `name` inside the open folder dfd, never through a link. FileNotFoundError when it is not
    there; _TrashUnsafe (the reason, "its folder is ...") when it is a link or no folder, somebody else's, open to
    other people (`modes`), or on another drive than the folder it is in."""
    st = os.stat(name, dir_fd=dfd, follow_symlinks=False)
    if stat.S_ISLNK(st.st_mode):
        raise _TrashUnsafe("its folder is a link to another place")
    if not stat.S_ISDIR(st.st_mode):
        raise _TrashUnsafe("its folder is not a folder")
    if st.st_uid != os.getuid():
        raise _TrashUnsafe("its folder belongs to someone else")
    fd = os.open(name, _DIR_FLAGS, dir_fd=dfd)
    now, par = os.fstat(fd), os.fstat(dfd)   # from here on only what is really open counts
    why = ("its folder belongs to someone else" if now.st_uid != os.getuid()
           else "its folder can be changed by other people" if modes and now.st_mode & 0o022
           else "its folder is on another drive" if now.st_dev != par.st_dev or _mnt_id(fd) != _mnt_id(dfd)
           else "")
    if why:
        os.close(fd)
        raise _TrashUnsafe(why)
    return fd


class _Bin:
    """One Trash, held open: tfd its own folder, ffd files/, ifd info/ (-1 = not there)."""

    def __init__(self, base: Path, top, tfd: int):
        self.files, self.info, self.top = base / "files", base / "info", top
        self.tfd, self.ffd, self.ifd = tfd, -1, -1
        self.err = None                      # the disk failed while files/ or info/ was read

    def close(self) -> None:
        for fd in (self.ffd, self.ifd, self.tfd):
            if fd >= 0:
                os.close(fd)
        self.tfd = self.ffd = self.ifd = -1

    def _names(self, fd: int) -> list:
        try:
            return os.listdir(fd) if fd >= 0 else []
        except OSError as e:
            self.err = e
            return []

    def names(self) -> list:
        return self._names(self.ffd)

    def notes(self) -> list:
        return self._names(self.ifd)

    def has(self, name: str) -> bool:
        try:
            os.stat(name, dir_fd=self.ffd, follow_symlinks=False)
            return True
        except (OSError, ValueError):
            return False

    def holds(self, folder: Path) -> bool:
        """Is `folder` this Trash's files/ (the very folder that is open here, whatever it was called)?"""
        try:
            return self.ffd >= 0 and os.path.samestat(os.stat(folder), os.fstat(self.ffd))
        except (OSError, ValueError):
            return False

    def drop_note(self, name: str) -> None:
        """Remove name's .trashinfo (only a plain file: anything else there is not a note)."""
        try:
            note = name + ".trashinfo"
            if self.ifd >= 0 and stat.S_ISREG(os.stat(note, dir_fd=self.ifd, follow_symlinks=False).st_mode):
                os.unlink(note, dir_fd=self.ifd)
        except OSError:
            pass


def _private(fd: int) -> None:
    """The home Trash is the person's own: one made under a loose umask is closed to others, not hidden from its owner."""
    mode = stat.S_IMODE(os.fstat(fd).st_mode)
    if mode & 0o022:
        try:
            os.fchmod(fd, mode & ~0o022)
        except OSError:
            raise _TrashUnsafe("its folder can be changed by other people") from None


def _open_home_trash(make: bool = False) -> _Bin:
    """The home Trash, open. FileNotFoundError when there is none yet (`make` creates it, 0700 at every level).
    The Trash folder itself may be the person's own link to a bigger disk; files and info inside it never may."""
    base = DATA_HOME / "Trash"
    b = None
    try:
        if make and not os.path.lexists(base):
            try:
                os.mkdir(base, 0o700)
            except FileExistsError:
                pass
        if os.lstat(base).st_uid != os.getuid():
            raise _TrashUnsafe("its folder belongs to someone else")
        b = _Bin(base, None, os.open(os.path.realpath(base), _DIR_FLAGS))
        if os.fstat(b.tfd).st_uid != os.getuid():
            raise _TrashUnsafe("its folder belongs to someone else")
        _private(b.tfd)
        for name in ("files", "info"):
            if make:
                try:
                    os.mkdir(name, 0o700, dir_fd=b.tfd)
                except FileExistsError:
                    pass
            try:
                fd = _open_own(name, b.tfd, modes=False)
            except FileNotFoundError:
                continue
            if name == "files":
                b.ffd = fd
            else:
                b.ifd = fd
            _private(fd)
        return b
    except OSError as e:
        if b is not None:
            b.close()
        if isinstance(e, _TrashUnsafe) or e.errno in (errno.ENOTDIR, errno.ELOOP):
            why = str(e) if isinstance(e, _TrashUnsafe) else "its folder is not a folder"
            raise _TrashUnsafe(f"The Trash was left alone: {why}.") from None
        raise


def _drive_bases(top: str) -> list:
    """Where the spec lets a drive keep our Trash: $top/.Trash/<uid> (only when .Trash is a real folder with the
    sticky bit), then $top/.Trash-<uid>. Each is the list of names to walk from the top."""
    uid = str(os.getuid())
    bases = []
    try:
        st = os.lstat(os.path.join(top, ".Trash"))
        if stat.S_ISDIR(st.st_mode) and st.st_mode & stat.S_ISVTX:
            bases.append([".Trash", uid])
    except OSError:
        pass
    return bases + [[".Trash-" + uid]]


def _open_drive_trash(top: str, base: list) -> _Bin:
    """One drive's Trash, open and checked. FileNotFoundError when there is none; _TrashUnsafe says why it is left alone."""
    modes = _mount_type(top) not in _NO_MODES
    try:
        open_fds = [os.open(top, _DIR_FLAGS)]
    except PermissionError:                  # somebody else's drive: there is no Trash of ours on it
        raise FileNotFoundError(errno.ENOENT, "not our drive") from None
    b = None
    try:
        if len(base) > 1:                    # the shared .Trash: root's as a rule, so only link, sticky bit and drive
            fd = os.open(base[0], _DIR_FLAGS, dir_fd=open_fds[0])
            open_fds.append(fd)
            st = os.fstat(fd)
            if not st.st_mode & stat.S_ISVTX or st.st_dev != os.fstat(open_fds[0]).st_dev or _mnt_id(fd) != _mnt_id(open_fds[0]):
                raise FileNotFoundError(errno.ENOENT, "not a shared Trash")
        b = _Bin(Path(top, *base), Path(top), _open_own(base[-1], open_fds[-1], modes))
        b.ffd = _open_own("files", b.tfd, modes)
        try:
            b.ifd = _open_own("info", b.tfd, modes)
        except FileNotFoundError:
            pass
        return b
    except OSError as e:
        if b is not None:
            b.close()
        if isinstance(e, _TrashUnsafe):
            raise _TrashUnsafe(f"The Trash on “{os.path.basename(top) or top}” was left alone: {e}.") from None
        raise
    finally:
        for fd in open_fds:
            os.close(fd)


def _trash_roots(skipped: list = None):
    """Every Trash that is safe to use, open, the home Trash first (each is closed when the loop moves on).
    One that is there but must not be touched is passed over; the sentence saying so goes to `skipped`."""
    opens = [_open_home_trash]
    for top in _mount_tops():
        opens += [lambda top=top, base=base: _open_drive_trash(top, base) for base in _drive_bases(top)]
    for op in opens:
        try:
            b = op()
        except FileNotFoundError:            # none there
            continue
        except OSError as e:
            if skipped is not None:
                skipped.append(plain(e, "Trash", "open"))
            continue
        try:
            yield b
        finally:
            b.close()


@contextlib.contextmanager
def _bin_of(p: Path):
    """The open Trash whose files/ folder holds p, or None."""
    for b in _trash_roots():
        if b.holds(p.parent):
            yield b
            return
    yield None


@contextlib.contextmanager
def _home_bin():
    """The home Trash, open, or None when there is none or it must not be used."""
    try:
        b = _open_home_trash()
    except OSError:
        b = None
    try:
        yield b
    finally:
        if b is not None:
            b.close()


def _trash_refusal(p: Path) -> str:
    """Why p must not be touched by its path: it lies in a Trash that is not safe to use. "" for anything else."""
    opens = [(DATA_HOME / "Trash", _open_home_trash)]
    for top in _mount_tops():
        opens += [(Path(top, *base), lambda top=top, base=base: _open_drive_trash(top, base)) for base in _drive_bases(top)]
    for base, op in opens:
        if base in p.parents:
            try:
                op().close()
            except _TrashUnsafe as e:
                return str(e)
            except OSError:
                pass
    return ""


def _drive_refusal(p: Path) -> str:
    """Why p cannot go to the Trash of the drive it is on (gio would put it where Files then never looks), "" = fine."""
    par = os.path.realpath(p.parent)
    tops = [t for t in _mount_tops() if par == t or par.startswith(t.rstrip("/") + "/")]
    if not tops:
        return ""
    top, why = max(tops, key=len), ""
    for base in _drive_bases(top):           # the same order as gio
        try:
            _open_drive_trash(top, base).close()
            return ""
        except _TrashUnsafe as e:
            why = str(e)
        except OSError:                      # none yet: gio makes one (0700)
            why = ""
    return why


def _rm_at(dfd: int, name: str) -> None:
    """Delete `name` in the open folder dfd for good, folder and all, only ever through open folders. A link goes as
    a link: what it points to is never touched. A folder with another drive (or a second mount of this one) on it
    is left alone, so emptying the Trash can not reach through a mount either."""
    if not stat.S_ISDIR(os.stat(name, dir_fd=dfd, follow_symlinks=False).st_mode):
        os.unlink(name, dir_fd=dfd)
        return
    mnt, dev = _mnt_id(dfd), os.fstat(dfd).st_dev
    stack = [[dfd, name, -1, []]]            # [parent fd, name in it, its own fd, names still to go]
    try:
        while stack:
            par, nm, fd, todo = stack[-1]
            if fd < 0:
                fd = stack[-1][2] = os.open(nm, _DIR_FLAGS, dir_fd=par)
                here = _mnt_id(fd)
                if here != mnt if here and mnt else os.fstat(fd).st_dev != dev:
                    raise _TrashUnsafe(f"“{name}” could not be removed completely: another drive is mounted in it, and that was left alone.")
                todo = stack[-1][3] = os.listdir(fd)
            if todo:
                n = todo.pop()
                if stat.S_ISDIR(os.stat(n, dir_fd=fd, follow_symlinks=False).st_mode):
                    stack.append([fd, n, -1, []])
                else:
                    os.unlink(n, dir_fd=fd)
                continue
            os.close(fd)
            stack.pop()
            os.rmdir(nm, dir_fd=par)
    finally:
        for lv in stack:
            if lv[2] >= 0:
                os.close(lv[2])


def _rm_path(p: Path) -> None:
    """Delete p for good, wherever it lies, by the same rules as _rm_at (a drive mounted in it is left alone)."""
    fd = os.open(p.parent, os.O_PATH | os.O_DIRECTORY | os.O_CLOEXEC)
    try:
        _rm_at(fd, p.name)
    finally:
        os.close(fd)


def _drive_parts(raw: str, top: Path, name: str) -> list:
    """Where a drive's Trash note says `name` came from, as the folder names from the top of that drive, file name last.
    The note is whatever the drive's last user wrote: the spec allows only a relative path without "..", and anything
    else (a path of this computer, a way out of the drive) names no place on it. Then it is the top folder."""
    if raw.startswith(str(top).rstrip("/") + "/"):      # our own drive, spelled out in full: still a place on it
        raw = raw[len(str(top).rstrip("/")) + 1:]
    parts = [x for x in raw.split("/") if x not in ("", ".")]
    if raw.startswith("/") or ".." in parts or "\0" in raw or not parts:
        last = parts[-1] if parts and parts[-1] != ".." and "\0" not in raw else name
        return [last]
    return parts


def _open_drive_place(top: Path, folders: list) -> tuple:
    """-> (open folder, its names from the top): the folder to put something back into, made when it is gone. Walked from
    the top of the drive one open folder at a time. A link on the way, or another drive mounted there, would lead off
    the drive: then it is the top folder itself."""
    root = os.open(top, _DIR_FLAGS)
    fd = root
    try:
        for n in folders:
            try:
                os.mkdir(n, 0o755, dir_fd=fd)
            except FileExistsError:
                pass
            nxt = os.open(n, _DIR_FLAGS, dir_fd=fd)
            if fd != root:
                os.close(fd)
            fd = nxt
            if _mnt_id(fd) != _mnt_id(root):
                raise OSError(errno.ELOOP, "leads off the drive")
    except OSError as e:
        if fd != root:
            os.close(fd)
        if e.errno in (errno.ELOOP, errno.ENOTDIR):
            return root, []
        os.close(root)
        raise
    if fd != root:
        os.close(root)
    return fd, folders


def _trashinfo(name: str, b) -> dict:
    """{orig, deleted} from name's note in the open Trash b."""
    res = {"orig": "", "deleted": ""}
    if b is None or b.ifd < 0:
        return res
    try:
        # a plain file only, never through a link (O_NONBLOCK: a pipe planted there cannot hang the list)
        fd = os.open(name + ".trashinfo", os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC, dir_fd=b.ifd)
        with os.fdopen(fd, encoding="utf-8", errors="replace") as fh:
            text = fh.read(1 << 20) if stat.S_ISREG(os.fstat(fd).st_mode) else ""
    except OSError:
        return res
    for line in text.splitlines():
        if line.startswith("Path="):
            raw = urllib.parse.unquote(line[5:].strip())
            # Relative paths are relative to the trash's top dir. A drive's Trash never names a place outside the drive.
            if b.top is not None:
                res["orig"] = str(b.top.joinpath(*_drive_parts(raw, b.top, name)))
            elif raw.startswith("/"):
                res["orig"] = raw
            else:
                res["orig"] = str(DATA_HOME.parent / raw)
        elif line.startswith("DeletionDate="):
            res["deleted"] = line.split("=", 1)[1].strip().replace("T", " ")[:16]
    return res


def _list_trash() -> dict:
    entries = []
    for b in _trash_roots():
        for name in b.names():
            try:
                st = os.stat(name, dir_fd=b.ffd, follow_symlinks=False)
            except OSError:
                continue
            r = _rec(b.files / name, name, st, stat.S_ISDIR(st.st_mode))
            ti = _trashinfo(name, b)
            r["orig"] = ti["orig"]
            r["trashed"] = True
            r["drive"] = str(b.top) if b.top else ""
            if ti["orig"]:
                r["name"] = os.path.basename(ti["orig"]) or name
            if ti["deleted"]:
                r["mtimeText"] = ti["deleted"]
            entries.append(r)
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
    if raw in ("recent:///", "recent:"):
        rl = _recent_list()
        out(_virtual("recent:///", "Recent", [p for p, _t in rl], {p: t for p, t in rl}))
        return
    if raw in ("starred:///", "starred:"):
        why = _safe.unreadable(STARRED)
        if why:
            _safe.tell("Files", why)
        out(_virtual("starred:///", "Starred", _starred_load()))
        return
    p = Path(os.path.expanduser(raw or str(HOME))).resolve()
    out(_list_dir(p, hidden))


def cmd_mkdir(raw: str) -> None:
    p = Path(os.path.expanduser(raw))
    try:
        p.mkdir(parents=False, exist_ok=False)
    except OSError as e:
        out({"ok": False, "error": plain(e, p.name)})
        return
    journal_add({"t": "create", "paths": [str(p)]}, f"New folder “{p.name}”")
    out({"ok": True, "path": str(p)})


def cmd_touch(raw: str) -> None:
    p = Path(os.path.expanduser(raw))
    try:
        fd = os.open(p, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o666)
    except OSError as e:
        out({"ok": False, "error": plain(e, p.name)})
        return
    os.close(fd)
    journal_add({"t": "create", "paths": [str(p)]}, f"New file “{p.name}”")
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
        out({"ok": False, "error": f"“{new}” already exists."})
        return
    try:
        os.rename(p, dest)
    except OSError as e:
        out({"ok": False, "error": plain(e, p.name)})
        return
    journal_add({"t": "rename", "old": str(p), "new": str(dest),
                 "label": f"Renamed “{p.name}” to “{dest.name}”"})
    out({"ok": True, "path": str(dest), "old": str(p)})


_LAST_TRASH_NAME = ""


def _fit_name(stem: str, tail: str, room: int) -> str:
    """stem + tail in at most `room` bytes: the stem is cut (on a character boundary)
    when it is too long. Used for the name INSIDE the Trash only; the full original
    path is kept in the .trashinfo Path= line, so restoring brings the full name back."""
    whole = stem + tail
    if len(os.fsencode(whole)) <= room:
        return whole
    b = os.fsencode(stem)[:max(1, room - len(os.fsencode(tail)))]
    for k in range(4):                       # back off to the start of a UTF-8 character
        try:
            return b[:len(b) - k].decode("utf-8") + tail
        except UnicodeDecodeError:
            continue
    return os.fsdecode(b) + tail             # not UTF-8 to begin with: keep the raw bytes


def _home_trash(p: Path) -> bool:
    """Trash `p` into the home trash per the freedesktop spec, when it lives
    on the same filesystem as the home trash (a rename, never a copy).
    Returns False when it does not, so the caller hands it to `gio trash`
    (which knows the per-mount $topdir/.Trash-$uid rules). _TrashUnsafe when the
    home Trash is not a safe place (files or info is a link ...): gio would follow it."""
    try:
        DATA_HOME.mkdir(parents=True, exist_ok=True)
        if os.lstat(p).st_dev != os.stat(DATA_HOME).st_dev:
            return False
        b = _open_home_trash(make=True)
    except _TrashUnsafe:
        raise
    except OSError:
        return False
    try:
        return _into_trash(p, b)
    finally:
        b.close()


def _into_trash(p: Path, b: _Bin) -> bool:
    """Move p into the open Trash b: its note first, then one rename."""
    stem = p.name
    try:
        name_max = int(os.fpathconf(b.ifd, "PC_NAME_MAX"))
    except (OSError, ValueError):
        name_max = 255
    # A name of 246-255 bytes is legal, but name + ".trashinfo" is not: shorten the
    # Trash's own copy of the name (the full one stays in Path=).
    room = max(16, name_max - len(".trashinfo"))
    n = 1
    while True:
        name = _fit_name(stem, "" if n == 1 else f".{n}", room)
        note = name + ".trashinfo"
        try:
            # The .trashinfo is claimed FIRST, with O_EXCL — that is the
            # spec's lock against two trashers picking the same name.
            fd = os.open(note, os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600, dir_fd=b.ifd)
        except FileExistsError:
            n += 1
            continue
        if b.has(name):
            os.close(fd)
            os.unlink(note, dir_fd=b.ifd)
            n += 1
            continue
        break
    body = ("[Trash Info]\nPath=%s\nDeletionDate=%s\n"
            % (urllib.parse.quote(str(p.absolute())), time.strftime("%Y-%m-%dT%H:%M:%S")))
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write(body)
    try:
        os.rename(p, name, dst_dir_fd=b.ffd)
    except OSError:
        os.unlink(note, dir_fd=b.ifd)
        raise
    global _LAST_TRASH_NAME
    _LAST_TRASH_NAME = name
    return True


def _trash_core(paths: list) -> tuple:
    """-> (count, failed messages, undo items). Used by Trash and by Replace."""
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
            failed.append(plain(e, p.name))
            continue
        why = _drive_refusal(p)
        if why:
            failed.append(why)
            continue
        r = subprocess.run(["gio", "trash", "--", str(p)], capture_output=True, text=True)
        if r.returncode == 0:
            done += 1
            undo_items.append({"orig": absp, "name": ""})
        else:
            failed.append(plain(r.stderr.strip() or "could not be trashed", p.name))
    return done, failed, undo_items


def cmd_trash(paths: list[str]) -> None:
    done, failed, undo_items = _trash_core(paths)
    if undo_items:
        journal_add({"t": "trash", "items": undo_items,
                     "label": f"Moved {_short([os.path.basename(i['orig']) for i in undo_items])} to Trash"})
    out({"ok": not failed, "count": done, "error": failed[0] if failed else ""})


def _put_back_on_drive(b: _Bin, name: str, dest: Path) -> str:
    """Out of a drive's Trash to its place on the SAME drive, through open folders only. -> where it is now."""
    *folders, leaf = dest.relative_to(b.top).parts
    fd, folders = _open_drive_place(b.top, folders)
    try:
        here = Path(f"/proc/self/fd/{fd}")
        if os.path.lexists(here / leaf):
            leaf = _unique(here, leaf).name
        try:
            os.rename(name, leaf, src_dir_fd=b.ffd, dst_dir_fd=fd)
        except OSError as e:
            if e.errno != errno.EXDEV:       # another subvolume of the drive: a copy, still between the open folders
                raise
            shutil.move(f"/proc/self/fd/{b.ffd}/{name}", str(here / leaf))
    finally:
        os.close(fd)
    b.drop_note(name)
    return str(b.top.joinpath(*folders, leaf))


def cmd_restore(paths: list[str]) -> None:
    back, failed, restored = 0, [], []
    for raw in paths:
        p = Path(raw)
        with _bin_of(p) as b:
            if b is None:
                failed.append(_trash_refusal(p) or f"“{p.name}” is not in the Trash.")
                continue
            ti = _trashinfo(p.name, b)
            if not ti["orig"]:
                failed.append(f"“{p.name}” has no recorded original place, so it cannot be put back.")
                continue
            dest = Path(ti["orig"])
            if b.top is not None:
                try:
                    restored.append(_put_back_on_drive(b, p.name, dest))
                    back += 1
                except OSError as e:
                    failed.append(plain(e, p.name))
                continue
            try:
                dest.parent.mkdir(parents=True, exist_ok=True)
                if os.path.lexists(dest):
                    dest = _unique(dest.parent, dest.name)
                try:
                    os.rename(p.name, dest, src_dir_fd=b.ffd)
                except OSError as e:
                    if e.errno != errno.EXDEV:
                        raise
                    shutil.move(f"/proc/self/fd/{b.ffd}/{p.name}", str(dest))   # a copy, still out of the open folder
                b.drop_note(p.name)
                back += 1
                restored.append(str(dest))
            except OSError as e:
                failed.append(plain(e, p.name))
    if restored:
        journal_add({"t": "restored", "paths": restored},
                    f"Restored {_short([os.path.basename(x) for x in restored])}")
    out({"ok": not failed, "count": back, "error": failed[0] if failed else "", "paths": restored})


def cmd_emptytrash() -> None:
    """Every Trash, for good. A drive's Trash that is not safe to touch (see _open_own) is left as it is, and
    the answer says which one and why."""
    gone, failed, skipped = 0, [], []
    for b in _trash_roots(skipped):
        for name in b.names():
            try:
                _rm_at(b.ffd, name)
                gone += 1
            except OSError as e:
                failed.append(plain(e, name))
        for note in b.notes():
            if note.endswith(".trashinfo") and b.has(note[:-len(".trashinfo")]):
                continue                     # its file could not be removed: it can still be put back
            try:
                _rm_at(b.ifd, note)
            except OSError as e:
                failed.append(plain(e, note))
        try:
            os.unlink("directorysizes", dir_fd=b.tfd)
        except OSError:
            pass
        if b.err is not None:
            failed.append(plain(b.err, "Trash", "open"))
    failed += skipped
    out({"ok": not failed, "count": gone, "error": failed[0] if failed else "", "skipped": skipped})


def _forbidden_delete(p: Path) -> bool:
    try:
        rp = p.parent.resolve() / p.name
    except OSError:
        return True
    return (not p.is_absolute() or p.name in ("", "..") or str(rp) in ("/", str(HOME), str(HOME.resolve()))
            or os.path.ismount(str(p)))


def cmd_delperm(paths: list[str]) -> None:
    """Delete for good. The window asks first and names the count; this verb
    only refuses the few things that must never go (/, $HOME, a mount point)."""
    gone, failed = 0, []
    for raw in paths:
        p = Path(raw)
        if not os.path.lexists(p):
            failed.append(plain(FileNotFoundError(errno.ENOENT, "gone"), p.name))
            continue
        if _forbidden_delete(p):
            failed.append(f"“{p.name or str(p)}” is protected and was not deleted.")
            continue
        why = _trash_refusal(p)
        if why:                              # it lies in a Trash that turned into a link, or is not ours
            failed.append(why)
            continue
        try:
            with _bin_of(p) as b:
                if b is not None:            # out of the Trash: through its open folder
                    _rm_at(b.ffd, p.name)
                    b.drop_note(p.name)
                else:
                    _rm_path(p)
            gone += 1
        except OSError as e:
            failed.append(plain(e, p.name))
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
        self.name = ""
        self.phase = "copy"          # copy | verify

    def tick(self, cur: int, force: bool = False):
        now = time.monotonic()
        if force or now - self.last > 0.15:
            self.last = now
            b = min(self.total, self.base + cur)
            out({"progress": min(1.0, b / self.total), "bytes": b, "total": self.total,
                 "index": self.index, "count": self.count, "name": self.name, "phase": self.phase})


class _Cancelled(Exception):
    pass


_CANCEL = {"flag": False, "c": None}


def _on_stop(signum, frame):
    """SIGTERM / SIGINT from the window's Cancel button: stop at the next safe point."""
    _CANCEL["flag"] = True
    c = _CANCEL["c"]
    if c is not None:
        try:
            c.cancel()
        except Exception:  # noqa: BLE001
            pass


def _check_cancel() -> None:
    if _CANCEL["flag"]:
        raise _Cancelled()


def _copy_tree(src: Path, dst: Path, prog: _Progress, man: list = None, rel: str = "") -> None:
    """Copy src to dst (which must not exist). `man`, when given, records every
    entry copied as (rel path, kind d|f|l, size) — the manifest a verified move
    checks and then removes, and nothing else."""
    G = gio()
    flags = G.FileCopyFlags.NOFOLLOW_SYMLINKS | G.FileCopyFlags.ALL_METADATA
    _check_cancel()
    st = src.lstat()
    if stat.S_ISDIR(st.st_mode):
        dst.mkdir()
        if man is not None:
            man.append((rel, "d", 0))
        for ent in sorted(os.scandir(src), key=lambda e: e.name):
            _copy_tree(Path(ent.path), dst / ent.name, prog, man, (rel + "/" if rel else "") + ent.name)
        try:
            shutil.copystat(src, dst, follow_symlinks=False)
        except OSError:
            pass
        return
    if man is not None:
        man.append((rel, "l" if stat.S_ISLNK(st.st_mode) else "f", st.st_size))
    size = st.st_size if stat.S_ISREG(st.st_mode) else 0

    def tick(cur, tot, *_):
        prog.tick(cur)
        if THROTTLE_TEST:
            time.sleep(THROTTLE_TEST)
        if _CANCEL["flag"] and _CANCEL["c"] is not None:
            _CANCEL["c"].cancel()

    try:
        G.File.new_for_path(str(src)).copy(
            G.File.new_for_path(str(dst)), flags, _CANCEL["c"], tick, None)
    except Exception as e:  # noqa: BLE001
        if _CANCEL["flag"] or "cancel" in str(getattr(e, "message", e)).lower():
            raise _Cancelled()
        raise
    prog.base += size
    prog.tick(0)


def _same(a: Path, b: Path) -> bool:
    try:
        return os.path.samefile(a, b)
    except OSError:
        return str(a) == str(b)


def _fsync_tree(p: Path) -> None:
    """Push a finished copy to the disk before anything is removed (a USB stick
    pulled right after a move must not lose the only copy)."""
    try:
        st = p.lstat()
    except OSError:
        return
    targets = []
    if stat.S_ISDIR(st.st_mode):
        for root, dirs, files in os.walk(p):
            targets += [os.path.join(root, f) for f in files]
            targets.append(root)
    elif stat.S_ISREG(st.st_mode):
        targets = [str(p), str(p.parent)]
    for t in targets:
        try:
            if os.path.islink(t):
                continue
            fd = os.open(t, os.O_RDONLY)
            try:
                os.fsync(fd)
            finally:
                os.close(fd)
        except OSError as e:
            _log_exc("files fsync after copy", e)
            FSYNC_FAILED.append(os.path.basename(t))


def _same_bytes(a: str, b: str, prog: _Progress) -> bool:
    with open(a, "rb") as fa, open(b, "rb") as fb:
        while True:
            _check_cancel()
            x = fa.read(1 << 20)
            y = fb.read(1 << 20)
            if x != y:
                return False
            if not x:
                return True
            prog.base += len(x)
            prog.tick(0)
            if THROTTLE_TEST:
                time.sleep(THROTTLE_TEST)


def _verify_copy(src: Path, dst: Path, man: list, prog: _Progress) -> str:
    """'' when every manifest entry exists in dst with the same kind, size and bytes
    (and the source still has the size that was copied); otherwise why not."""
    prog.phase = "verify"
    prog.base = 0
    prog.total = max(1, sum(sz for _r, k, sz in man if k == "f"))
    for rel, kind, size in man:
        s = src / rel if rel else src
        d = dst / rel if rel else dst
        try:
            ss, ds = s.lstat(), d.lstat()
        except OSError:
            return f"“{rel or src.name}” is missing from the copy"
        if kind == "d":
            if not (stat.S_ISDIR(ss.st_mode) and stat.S_ISDIR(ds.st_mode)):
                return f"“{rel or src.name}” changed while it was being moved"
        elif kind == "l":
            if not (stat.S_ISLNK(ds.st_mode) and os.readlink(s) == os.readlink(d)):
                return f"the link “{rel or src.name}” did not copy exactly"
        else:
            if ss.st_size != size or ds.st_size != size:
                return f"“{rel or src.name}” changed size while it was being moved"
            if stat.S_ISREG(ss.st_mode) and not _same_bytes(str(s), str(d), prog):
                return f"the copy of “{rel or src.name}” does not match the original"
    return ""


def _remove_verified(src: Path, man: list) -> int:
    """Remove ONLY what the manifest lists (and was verified): files and links first,
    then folders deepest-first with rmdir, which refuses a folder that is not empty.
    Returns how many entries had to be left (something new appeared meanwhile)."""
    left = 0
    for rel, kind, _sz in man:
        if kind == "d":
            continue
        try:
            os.unlink(src / rel if rel else src)
        except OSError:
            left += 1
    for rel, kind, _sz in sorted((m for m in man if m[1] == "d"), key=lambda m: -m[0].count("/") - len(m[0])):
        try:
            os.rmdir(src / rel if rel else src)
        except OSError:
            left += 1
    return left


def _stamp(p: Path) -> dict:
    try:
        st = p.stat()
    except OSError:
        return {}
    is_dir = stat.S_ISDIR(st.st_mode)
    d = {"mtime": int(st.st_mtime),
         "mtimeText": time.strftime("%Y-%m-%d %H:%M", time.localtime(st.st_mtime))}
    if is_dir:
        n = _dir_items(str(p))
        d["sizeText"] = ("1 item" if n == 1 else f"{n} items") if n >= 0 else "folder"
    else:
        d["size"] = st.st_size
        d["sizeText"] = _fmt_size(st.st_size)
    return d


def cmd_conflicts(dest_raw: str, paths: list[str]) -> None:
    """Names that already exist in the destination (so the window can ask
    Replace / Skip / Keep both), with both sides' size and date so the choice is
    informed. Copying a file into its own folder is not a clash: that always makes
    "name (2)"."""
    dest_dir = Path(dest_raw)
    clashes = []
    for raw in paths:
        src = Path(raw)
        dst = dest_dir / src.name
        if os.path.lexists(dst) and not _same(src, dst):
            a, b = _stamp(dst), _stamp(src)
            clashes.append({"name": src.name, "dir": dst.is_dir() and not dst.is_symlink(),
                            "src": str(src), "dst": str(dst), "old": a, "new": b,
                            "newer": (b.get("mtime", 0) > a.get("mtime", 0)),
                            "srcDir": src.is_dir() and not src.is_symlink()})
    out({"ok": True, "clashes": clashes})


def _rm_made(dst: Path) -> bool:
    """Remove something THIS run created (a half-written copy). Returns True if removed."""
    try:
        if not os.path.lexists(dst):
            return False
        _rm_path(dst)
        return True
    except OSError:
        return False


def _read_side(e, src: Path) -> bool:
    """True when a copy failed while READING the source (an unreadable file or folder in it),
    not while writing the destination: the message then says "can't open", not "change"."""
    en = getattr(e, "errno", None)
    low = str(getattr(e, "message", None) or e).lower()
    if en not in (errno.EACCES, errno.EPERM) and "permission denied" not in low and "not permitted" not in low:
        return False
    try:
        if src.is_symlink():
            return False
        if not os.access(src, os.R_OK):
            return True
        if src.is_dir():
            for root, dirs, files in os.walk(src):
                if not os.access(root, os.R_OK | os.X_OK):
                    return True
                for n in dirs:
                    q = os.path.join(root, n)
                    if not os.path.islink(q) and not os.access(q, os.R_OK | os.X_OK):
                        return True
                for n in files:
                    q = os.path.join(root, n)
                    if not os.path.islink(q) and not os.access(q, os.R_OK):
                        return True
    except OSError:
        return False
    return False


def cmd_xfer(op: str, dest_raw: str, policy_raw: str, paths: list[str]) -> None:
    """Copy / move with a per-name policy {name: replace|skip|both}. Default is
    keep both ("name (2)"). Replace first moves the old item to the Trash, so
    nothing is lost. SIGTERM stops cleanly: the item being written is removed
    again, finished items stay, and the last line says which is which.

    A move inside one drive is a rename. A move to another drive is
    copy -> fsync -> verify (every file's bytes) -> remove ONLY the verified
    source entries; if the copy does not match, the copy is removed and the
    original stays. Every finished copy / move / replace is one undo step."""
    G = gio()
    signal.signal(signal.SIGTERM, _on_stop)
    signal.signal(signal.SIGINT, _on_stop)
    _CANCEL["flag"] = False
    _CANCEL["c"] = G.Cancellable()
    try:
        policy = json.loads(policy_raw or "{}")
        if not isinstance(policy, dict):
            policy = {}
    except ValueError:
        policy = {}
    dest_dir = Path(dest_raw)
    if not dest_dir.is_dir():
        out({"ok": False, "done": True, "error": "The destination is not a folder.",
             "summary": "The destination is not a folder."})
        return
    srcs = [Path(p) for p in paths if p]
    total = sum(_tree_size(s) for s in srcs)
    prog = _Progress(total, len(srcs))
    made, failed, moved, skipped, replaced, removed = [], [], [], [], [], []
    replaced_undo = []                 # trash records of what Replace put in the Trash
    left_behind = 0
    cancelled = False
    for i, src in enumerate(srcs):
        prog.index = i + 1
        prog.name = src.name
        prog.phase = "copy"
        prog.tick(0, force=True)
        dst = None
        created = False
        try:
            _check_cancel()
            if SLOW_TEST:                      # test hook: make a copy slow enough to press Cancel
                time.sleep(SLOW_TEST)
                _check_cancel()
            if not os.path.lexists(src):
                raise OSError(errno.ENOENT, "gone")
            if src.is_dir() and not src.is_symlink():
                try:
                    dest_dir.resolve().relative_to(src.resolve())
                    failed.append(f"“{src.name}” cannot be put inside itself.")
                    continue
                except ValueError:
                    pass
            if op == "move" and src.parent.resolve() == dest_dir.resolve():
                prog.base += _tree_size(src)
                continue  # moving into the folder it is already in: nothing
            want = dest_dir / src.name
            pol = str(policy.get(src.name) or "both")
            clash = os.path.lexists(want) and not _same(src, want)
            if clash and pol == "skip":
                skipped.append(src.name)
                prog.base += _tree_size(src)
                continue
            if clash and pol == "replace":
                try:
                    src.resolve().relative_to(want.resolve())
                    failed.append(f"“{src.name}” cannot replace the folder it is inside.")
                    continue
                except ValueError:
                    pass
                n_ok, n_bad, undo_items = _trash_core([str(want)])
                if n_bad or os.path.lexists(want):
                    failed.append(f"The old “{src.name}” could not be moved to the Trash, so it was not replaced.")
                    continue
                replaced.append(src.name)
                replaced_undo += undo_items
                dst = want
            else:
                dst = _unique(dest_dir, src.name)
            created = True
            if op == "move":
                renamed = False
                try:
                    G.File.new_for_path(str(src)).move(
                        G.File.new_for_path(str(dst)),
                        G.FileCopyFlags.NOFOLLOW_SYMLINKS | G.FileCopyFlags.NO_FALLBACK_FOR_MOVE
                        | G.FileCopyFlags.ALL_METADATA, None, None, None)
                    renamed = True
                except _Cancelled:
                    raise
                except Exception:  # noqa: BLE001 — another drive (or no rename): copy + verify
                    renamed = False
                if renamed:
                    prog.base += _tree_size(dst)
                else:
                    man = []
                    base0 = prog.base
                    _copy_tree(src, dst, prog, man)
                    _fsync_tree(dst)
                    t0, b0 = prog.total, prog.base
                    why = _verify_copy(src, dst, man, prog)
                    prog.phase, prog.total, prog.base = "copy", t0, b0
                    if why:
                        _rm_made(dst)
                        created = False
                        prog.base = base0 + _tree_size(src)
                        failed.append(f"Not moved: {why}. The original was kept and the copy removed.")
                        continue
                    left_behind += _remove_verified(src, man)
            else:
                _copy_tree(src, dst, prog)
            made.append(str(dst))
            created = False
            if op == "move":
                moved.append([str(src), str(dst)])
        except _Cancelled:
            cancelled = True
            if created and dst is not None and _rm_made(dst):
                removed.append(src.name)
            break
        except Exception as e:  # noqa: BLE001 — every failure is reported
            if created and dst is not None and _rm_made(dst):
                removed.append(src.name)
            failed.append(plain(e, src.name, "open" if _read_side(e, src) else "change"))
        prog.tick(0, force=True)
    # one undo step for the whole operation (and what Replace put in the Trash)
    steps = []
    if replaced_undo:
        steps.append({"t": "trash", "items": replaced_undo})
    if op == "move" and moved:
        steps.append({"t": "move", "pairs": moved})
    elif op == "copy" and made:
        steps.append({"t": "copy", "made": made})
    if steps:
        names = [os.path.basename(m) for m in made] or [s.name for s in srcs]
        lab = (f"Moved {_short(names)}" if op == "move" else f"Copied {_short(names)}")
        journal_add(steps[0] if len(steps) == 1 else {"t": "multi", "steps": steps}, lab)
    verb = "moved" if op == "move" else "copied"
    n = len(srcs)
    bits = []
    if cancelled:
        bits.append(f"Stopped. {len(made)} of {n} item{'s' if n != 1 else ''} {verb}.")
        if removed:
            bits.append(f"The unfinished “{removed[0]}” was removed.")
        left = n - len(made) - len(skipped)
        if left > 0:
            bits.append("The rest was not touched.")
    elif failed:
        bits.append(failed[0] + (f" (and {len(failed) - 1} more)" if len(failed) > 1 else ""))
        if made:
            bits.append(f"{len(made)} {verb}.")
        if removed:
            bits.append(f"The unfinished “{removed[0]}” was removed.")
    if skipped:
        bits.append(f"Skipped {len(skipped)} that already existed.")
    if left_behind:
        bits.append(f"{left_behind} item{'s were' if left_behind != 1 else ' was'} left in the original "
                    "place (new since the move started, in use, or not removable); nothing unverified was removed.")
    if replaced and not cancelled and not failed:
        bits.append(f"Replaced {len(replaced)}; the old {'one is' if len(replaced) == 1 else 'ones are'} in the Trash.")
    elif replaced:
        bits.append("The old version of what was replaced is in the Trash.")
    res = {"ok": not failed and not cancelled, "done": True, "op": op, "made": made,
           "cancelled": cancelled, "skipped": skipped, "replaced": replaced, "removed": removed,
           "error": failed[0] if failed else "", "failed": len(failed), "undoable": bool(steps),
           "summary": " ".join(bits)}
    out(res)
    return res


def cmd_transfer(op: str, dest_raw: str, paths: list[str]) -> None:
    cmd_xfer(op, dest_raw, "{}", paths)


# ── clipboard ──────────────────────────────────────────────────────────
def cmd_clipset(op: str, paths: list[str]) -> None:
    """Copy -> text/uri-list (what browsers, chats and every file manager accept).
    Cut -> x-special/gnome-copied-files "cut\n<uris>" (Phase 10): the format Nautilus, Thunar, Dolphin, this
    Files app and the desktop all read as "move these when pasted". It used to be a plain uri-list for a cut
    too, with the cut only remembered inside Files, so a cut pasted anywhere else became a copy."""
    paths = [p for p in paths if p]
    if not paths:
        out({"ok": False, "error": "Nothing to copy."})
        return
    if op == "cut":
        mime, data = "x-special/gnome-copied-files", "cut\n" + "\n".join(Path(p).absolute().as_uri() for p in paths)
    else:
        mime, data = "text/uri-list", "\r\n".join(Path(p).absolute().as_uri() for p in paths) + "\r\n"
    try:
        subprocess.Popen(["wl-copy", "--type", mime], stdin=subprocess.PIPE,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True).communicate(data.encode(), timeout=3)
        out({"ok": True, "op": op, "count": len(paths), "type": mime})
    except (OSError, subprocess.TimeoutExpired) as e:
        _log_exc("files wl-copy", e)
        out({"ok": False, "error": "Couldn't copy to the clipboard — wl-copy is not available."})


def cmd_clipclear() -> None:
    try:
        subprocess.run(["wl-copy", "--clear"], timeout=3, capture_output=True)
        out({"ok": True})
    except (OSError, subprocess.TimeoutExpired) as e:
        _log_exc("files wl-copy --clear", e)
        out({"ok": False, "error": "Couldn't clear the clipboard — wl-copy is not available."})


def cmd_pasteto(dest_raw: str) -> None:
    """The clipboard's files into one folder (the desktop's Paste and Ctrl+V, Phase 10). Copy, or for a cut a
    verified move (cmd_xfer: rename on one drive, copy -> verify -> remove across drives), never overwriting,
    one undo step. Only a cut that finished completely empties the clipboard, so a half-done one can be retried."""
    op, paths = _clip_read()
    if not paths:
        out({"ok": False, "done": True, "error": "There are no files on the clipboard.",
             "summary": "There are no files on the clipboard."})
        return
    res = cmd_xfer(op, dest_raw, "{}", paths) or {}
    if op == "move" and res.get("ok"):
        try:
            subprocess.run(["wl-copy", "--clear"], timeout=3, capture_output=True)
        except (OSError, subprocess.TimeoutExpired) as e:
            _log_exc("files wl-copy --clear after move", e)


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
    op, paths = _clip_read()
    # "known": the system clipboard was really read (an empty one counts). False = wl-paste missing or no
    # compositor, so the caller must not read "no paths" as "the clipboard was emptied" and drop its own state.
    out({"ok": True, "op": op, "paths": paths, "known": _CLIP_KNOWN})


_CLIP_KNOWN = False


def _clip_read() -> tuple:
    global _CLIP_KNOWN
    types = ""
    _CLIP_KNOWN = False
    try:
        r = subprocess.run(["wl-paste", "--list-types"], capture_output=True, text=True, timeout=1.5)
        types = r.stdout
        _CLIP_KNOWN = r.returncode == 0 or "nothing is copied" in (r.stderr or "").lower()
    except (OSError, subprocess.TimeoutExpired) as e:
        _log_exc("files wl-paste --list-types", e)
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
    return op, paths


# ── thumbnails (shared freedesktop cache, made lazily) ─────────────────
DECODE_DIR = Path(os.environ.get("XDG_CACHE_HOME") or (HOME / ".cache")) / "nyxus/files-decode"
_HEIF = {"heic", "heif", "avif", "hif"}


def _decode_png(src: Path, dest_png: Path, maxpx: int) -> bool:
    """Decode a picture ImageMagick could not read (HEIC/AVIF without its delegate,
    odd WEBP, JXL) to a PNG through heif-dec or ffmpeg. No root, no network.
    The scratch file lives under ~/.cache/nyxus/files-decode and is removed after."""
    ext = src.name.rsplit(".", 1)[-1].lower() if "." in src.name else ""
    DECODE_DIR.mkdir(parents=True, exist_ok=True, mode=0o700)
    tries = []
    if ext in _HEIF and shutil.which("heif-dec"):
        mid = DECODE_DIR / f"{os.getpid()}-mid.png"
        tries.append((["heif-dec", "-q", str(src), str(mid)], mid))
    if shutil.which("ffmpeg"):
        tries.append((["ffmpeg", "-v", "error", "-y", "-i", str(src), "-frames:v", "1",
                       "-vf", f"scale='min({maxpx},iw)':-2", str(dest_png)], None))
    for argv, mid in tries:
        try:
            r = subprocess.run(argv, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=25)
        except (OSError, subprocess.TimeoutExpired):
            r = None
        if r is not None and r.returncode == 0:
            if mid is None and dest_png.exists():
                return True
            if mid is not None and mid.exists():
                try:
                    r2 = subprocess.run(["magick", str(mid), "-auto-orient", "-thumbnail",
                                         f"{maxpx}x{maxpx}>", "png:" + str(dest_png)],
                                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20)
                except (OSError, subprocess.TimeoutExpired):
                    r2 = None
                try:
                    mid.unlink()
                except OSError:
                    pass
                if r2 is not None and r2.returncode == 0 and dest_png.exists():
                    return True
        if mid is not None:
            try:
                mid.unlink()
            except OSError:
                pass
    return False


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
    elif kind == "pdf":
        # first page -> png, then stamped like any other thumbnail below
        argv = ["pdftoppm", "-f", "1", "-l", "1", "-scale-to", str(THUMB_PX), "-png", "-singlefile",
                str(src), str(tmp)[:-4]]
    else:
        argv = ["magick", str(src) + "[0]", "-auto-orient", "-thumbnail",
                f"{THUMB_PX}x{THUMB_PX}>", "-set", "Thumb::URI", uri,
                "-set", "Thumb::MTime", str(int(st.st_mtime)), "png:" + str(tmp)]
    try:
        r = subprocess.run(argv, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        r = None
    if kind == "pdf" and r is not None and r.returncode == 0 and tmp.exists():
        try:
            subprocess.run(["magick", str(tmp), "-set", "Thumb::URI", uri, "-set", "Thumb::MTime",
                            str(int(st.st_mtime)), "png:" + str(tmp)], stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL, timeout=20)
        except (OSError, subprocess.SubprocessError):
            pass
    if (r is None or r.returncode != 0 or not tmp.exists()) and kind not in ("video", "pdf"):
        try:
            tmp.unlink()
        except OSError:
            pass
        # ImageMagick could not read it: try heif-dec / ffmpeg, then stamp the
        # freedesktop keys so the cache stays valid.
        if _decode_png(src, tmp, THUMB_PX * 2) and tmp.exists():
            try:
                subprocess.run(["magick", str(tmp), "-thumbnail", f"{THUMB_PX}x{THUMB_PX}>",
                                "-set", "Thumb::URI", uri, "-set", "Thumb::MTime", str(int(st.st_mtime)),
                                "png:" + str(tmp)], stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL, timeout=20, check=True)
                r = subprocess.CompletedProcess(argv, 0)
            except (OSError, subprocess.SubprocessError):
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
        if k not in ("image", "video", "pdf"):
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
        out({"ok": False, "error": plain(e, p.name)})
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
    broken = stat.S_ISLNK(st.st_mode) and not os.path.exists(p)
    mime = "inode/directory" if is_dir else ("inode/symlink" if broken else _mime(raw))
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
        "broken": broken,
    })


def cmd_apps(raw: str, everything: bool = False) -> None:
    G = gio()
    mime = "inode/directory" if os.path.isdir(raw) else _mime(raw)
    apps, seen = [], set()
    default = G.AppInfo.get_default_for_type(mime, False) if mime else None
    if everything:
        cands = list(G.AppInfo.get_all())
    else:
        cands = ([default] if default else []) + (list(G.AppInfo.get_all_for_type(mime)) if mime else [])
    for a in cands:
        aid = a.get_id() or ""
        if not aid or aid in seen or not a.should_show():
            continue
        seen.add(aid)
        apps.append({"id": aid, "name": a.get_display_name() or aid,
                     "default": bool(default and aid == default.get_id())})
    if everything:
        apps.sort(key=lambda x: x["name"].lower())
    out({"ok": True, "mime": mime, "apps": apps, "all": everything})


def _set_default_app(app_id: str, raw: str) -> dict:
    """Make `app_id` the default for this file's type (xdg-mime, then gio mime).
    Says what changed. Touches only ~/.config/mimeapps.list."""
    G = gio()
    mime = "inode/directory" if os.path.isdir(raw) else _mime(raw)
    if not mime:
        return {"ok": False, "error": "Could not tell what kind of file that is."}
    try:
        info = G.DesktopAppInfo.new(app_id)
    except TypeError:
        info = None
    if info is None:
        return {"ok": False, "error": "That app is not installed."}
    prev = G.AppInfo.get_default_for_type(mime, False)
    r = subprocess.run(["xdg-mime", "default", app_id, mime], capture_output=True, text=True)
    if r.returncode != 0:
        r = subprocess.run(["gio", "mime", mime, app_id], capture_output=True, text=True)
    now = G.AppInfo.get_default_for_type(mime, False)
    if r.returncode != 0 and not (now and now.get_id() == app_id):
        return {"ok": False, "error": "The default app could not be changed."}
    cfg = os.path.join(os.environ.get("XDG_CONFIG_HOME") or str(HOME / ".config"), "mimeapps.list")
    cfg = cfg.replace(str(HOME), "~")
    pname = prev.get_display_name() if prev else ""
    msg = f"“{info.get_display_name()}” now opens {mime} files"
    msg += f" (it was “{pname}”)." if pname and prev.get_id() != app_id else "."
    msg += f" Changed: {cfg}"
    return {"ok": True, "mime": mime, "app": info.get_display_name(), "previous": pname, "message": msg}


def cmd_mimeset(app_id: str, raw: str) -> None:
    out(_set_default_app(app_id, raw))


def cmd_openwith(app_id: str, raw: str, always: bool = False) -> None:
    G = gio()
    try:
        a = G.DesktopAppInfo.new(app_id)
    except TypeError:
        a = None
    if a is None:
        out({"ok": False, "error": "That app is not installed."})
        return
    res = {}
    if always:
        res = _set_default_app(app_id, raw)
        if not res.get("ok"):
            out(res)
            return
    ok = a.launch([G.File.new_for_path(raw)], None)
    out({"ok": bool(ok), "message": res.get("message", ""),
         "error": "" if ok else "That app could not be started."})


def cmd_unmount(raw: str, removable: bool = False, dev: str = "") -> None:
    """Unmount / eject. A partition (/dev/…) goes through udisks with --no-user-interaction, so a disk
    that only an administrator may unmount (mounted by root, fstab) answers "not authorized" instead
    of raising a password box; phones, cameras and servers (gvfs) go through `gio mount -u`."""
    ok_msg = "Unmounted. Safe to remove." if removable else "Unmounted."
    slow = {"ok": False, "removable": removable, "message": "",
            "error": "The disk did not answer in time. It may still be busy; try again in a moment."}
    if dev.startswith("/dev/"):
        try:
            r = subprocess.run(["udisksctl", "unmount", "-b", dev, "--no-user-interaction"],
                               capture_output=True, text=True, timeout=UNMOUNT_TIMEOUT)
        except subprocess.TimeoutExpired:
            # udisks has it and is still working on it: answer now (the op queue must not stall) and
            # do not start a second unmount through gio on top of it
            out(slow)
            return
        except OSError:
            r = None
        if r is not None:
            if r.returncode == 0:
                out({"ok": True, "error": "", "removable": removable, "message": ok_msg})
                return
            low = (r.stdout + r.stderr).lower()
            if "not authorized" in low or "authentication" in low:
                out({"ok": False, "needsAdmin": True, "removable": removable, "message": "",
                     "error": "Only an administrator can unmount this disk, so it stays mounted."})
                return
            if "busy" in low or "in use" in low:
                out({"ok": False, "removable": removable, "message": "",
                     "error": "It is still in use. Close what is open on it, then try again."})
                return
            if "not mounted" in low:
                out({"ok": True, "error": "", "removable": removable, "message": ok_msg})
                return
            # udisks does not know this mount (not a udisks one): let gio try, below
    try:
        r = subprocess.run(["gio", "mount", "-u", raw], capture_output=True, text=True,
                           stdin=subprocess.DEVNULL, timeout=UNMOUNT_TIMEOUT)
    except subprocess.TimeoutExpired:
        out(slow)
        return
    except OSError:
        out({"ok": False, "removable": removable, "message": "", "error": "It could not be unmounted."})
        return
    err = r.stderr.strip()
    if r.returncode != 0:
        low = err.lower()
        if "busy" in low or "in use" in low:
            err = "It is still in use. Close what is open on it, then try again."
        else:
            err = "It could not be unmounted."
    out({"ok": r.returncode == 0, "error": err, "removable": removable,
         "message": ok_msg if r.returncode == 0 else ""})


def cmd_mount(target: str) -> None:
    """Mount a partition (/dev/…, via udisks, no root) or a gvfs volume / server (uri)."""
    if target.startswith("/dev/"):
        r = subprocess.run(["udisksctl", "mount", "-b", target, "--no-user-interaction"],
                           capture_output=True, text=True, timeout=40)
        txt = (r.stdout + r.stderr).strip()
        if r.returncode == 0:
            mp = txt.split(" at ", 1)[-1].strip().rstrip(".") if " at " in txt else ""
            out({"ok": True, "path": mp, "message": "Mounted."})
            return
        low = txt.lower()
        if "not authorized" in low or "authentication" in low:
            # --no-user-interaction: polkit is never asked, so no password box. The window keeps the
            # drive listed (locked) and says why.
            out({"ok": False, "needsAdmin": True,
                 "error": "This disk needs administrator permission to open, so it was not mounted."})
            return
        if "already mounted" in low:
            err = "It is already mounted."
        else:
            err = "It could not be mounted."
        out({"ok": False, "error": err})
        return
    try:
        r = subprocess.run(["gio", "mount", target], capture_output=True, text=True,
                           stdin=subprocess.DEVNULL, timeout=40)
    except subprocess.TimeoutExpired:
        out({"ok": False, "error": "The server did not answer in time."})
        return
    if r.returncode == 0:
        out({"ok": True, "path": _uri_path(target), "message": "Connected."})
        return
    low = (r.stderr or "").lower()
    if "password" in low or "authenticat" in low or "denied" in low or "login" in low:
        err = "The server wants a password, which cannot be entered here yet."
    elif "not supported" in low or "unknown" in low:
        err = "That kind of address is not supported."
    else:
        err = "Could not connect to that address."
    out({"ok": False, "error": err})


# ── CONNECT TO SERVER (audit O1): address + user / password / domain, remembered in the keyring ─────────────
SERVER_SCHEMES = {"smb": "smb", "sftp": "sftp", "ssh": "sftp", "ftp": "ftp", "ftps": "ftps", "dav": "dav",
                  "davs": "davs", "http": "dav", "https": "davs", "nfs": "nfs", "afp": "afp"}


def _server_uri(raw: str) -> str:
    """What was typed -> the address gvfs takes. `\\\\host\\share` is an smb:// address; a bare `host/share` is not guessed."""
    t = (raw or "").strip()
    if t.startswith("\\\\"):
        t = "smb://" + t[2:].replace("\\", "/")
    m = re.match(r"^([A-Za-z][A-Za-z0-9+.-]*)://(.*)$", t)
    if not m:
        return ""
    sch = SERVER_SCHEMES.get(m.group(1).lower())
    return (sch + "://" + m.group(2)) if sch and m.group(2) else ""


def _keyring_running() -> bool:
    try:
        G = gio()
        c = G.bus_get_sync(G.BusType.SESSION, None)
        r = c.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner",
                        __import__("gi.repository.GLib", fromlist=["GLib"]).Variant("(s)", ("org.freedesktop.secrets",)),
                        None, G.DBusCallFlags.NONE, 3000, None)
        return bool(r.unpack()[0])
    except Exception:  # noqa: BLE001
        return False


def cmd_connect(spec_json: str) -> None:
    """Mount a server. spec: {uri, user, password, domain, remember, anonymous, hostkey}.
    Answers {ok, path, message} or, when the server wants more, {ok:false, needs:"login", fields:{...}} /
    {ok:false, needs:"question", question, choices} so the sheet can ask. Wrong password -> {error, wrong:true}.
    The password is only ever handed to gvfs (which keeps it in the keyring when `remember` is set)."""
    try:
        spec = json.loads(spec_json)
    except ValueError:
        return out({"ok": False, "error": "That request was not understood."})
    uri = _server_uri(spec.get("uri", ""))
    if not uri:
        return out({"ok": False, "error": "Start the address with smb://, sftp://, ftp://, davs:// or nfs://, for example smb://nas/photos."})
    import gi
    gi.require_version("Gio", "2.0")
    from gi.repository import Gio, GLib
    user, pw, dom = spec.get("user") or "", spec.get("password") or "", spec.get("domain") or ""
    given = bool(user or pw or dom or spec.get("anonymous"))
    remember = bool(spec.get("remember"))
    state = {"asked": 0, "needs": None, "question": None, "wrong": False, "saveable": False, "done": False, "err": None}
    loop = GLib.MainLoop()
    op = Gio.MountOperation()

    def on_pw(o, message, def_user, def_dom, flags):
        state["asked"] += 1
        fl = Gio.AskPasswordFlags
        state["saveable"] = bool(flags & fl.SAVING_SUPPORTED)
        if not given:
            state["needs"] = {"message": message, "user": def_user or "", "domain": def_dom or "",
                              "needUser": bool(flags & fl.NEED_USERNAME), "needDomain": bool(flags & fl.NEED_DOMAIN),
                              "needPassword": bool(flags & fl.NEED_PASSWORD), "anonymous": bool(flags & fl.ANONYMOUS_SUPPORTED),
                              "save": bool(flags & fl.SAVING_SUPPORTED)}
            o.reply(Gio.MountOperationResult.ABORTED)
            return
        if state["asked"] > 1:                           # it asked again after we answered: the answer was refused
            state["wrong"] = True
            o.reply(Gio.MountOperationResult.ABORTED)
            return
        if spec.get("anonymous") and (flags & fl.ANONYMOUS_SUPPORTED):
            o.set_anonymous(True)
        else:
            if flags & fl.NEED_USERNAME:
                o.set_username(user)
            if flags & fl.NEED_DOMAIN:
                o.set_domain(dom or def_dom or "WORKGROUP")
            if flags & fl.NEED_PASSWORD:
                o.set_password(pw)
        o.set_password_save(Gio.PasswordSave.PERMANENTLY if (remember and flags & fl.SAVING_SUPPORTED) else Gio.PasswordSave.NEVER)
        o.reply(Gio.MountOperationResult.HANDLED)

    def on_q(o, message, choices):
        hk = spec.get("hostkey")
        if isinstance(hk, int) and 0 <= hk < len(choices):
            o.set_choice(hk)
            o.reply(Gio.MountOperationResult.HANDLED)
            return
        state["question"] = {"message": message, "choices": list(choices)}
        o.reply(Gio.MountOperationResult.ABORTED)

    op.connect("ask-password", on_pw)
    op.connect("ask-question", on_q)
    f = Gio.File.new_for_uri(uri)

    def finished(src, res):
        try:
            src.mount_enclosing_volume_finish(res)
        except GLib.Error as e:
            state["err"] = e
        state["done"] = True
        loop.quit()

    def timeout():
        if not state["done"]:
            state["err"] = "timeout"
            loop.quit()
        return False

    f.mount_enclosing_volume(Gio.MountMountFlags.NONE, op, None, finished)
    GLib.timeout_add_seconds(60, timeout)
    loop.run()
    e = state["err"]
    host = re.sub(r"^[a-z]+://", "", uri).split("/")[0].split("@")[-1]
    if e is None or (isinstance(e, GLib.Error) and e.matches(Gio.io_error_quark(), Gio.IOErrorEnum.ALREADY_MOUNTED)):
        msg = "Connected to %s." % host
        if remember and given:
            if state["saveable"] and _keyring_running():
                msg += " The password is saved in your keyring."
            elif state["saveable"]:
                msg += " The password could not be saved: no keyring is running."
        return out({"ok": True, "path": f.get_path() or "", "uri": uri, "message": msg})
    if state["question"]:
        return out({"ok": False, "needs": "question", "question": state["question"]["message"],
                    "choices": state["question"]["choices"]})
    if state["needs"]:
        return out({"ok": False, "needs": "login", "fields": state["needs"]})
    if state["wrong"]:
        return out({"ok": False, "wrong": True, "error": "The user name or password was not accepted by %s." % host})
    if e == "timeout":
        return out({"ok": False, "error": "%s did not answer in time. Check the address and that the server is on." % host})
    em = str(e.message if isinstance(e, GLib.Error) else e)
    low = em.lower()
    IE = Gio.IOErrorEnum
    if isinstance(e, GLib.Error) and e.matches(Gio.io_error_quark(), IE.FAILED_HANDLED):
        err = "The connection was cancelled."
    elif any(w in low for w in ("authentication", "permission denied", "logon failure", "access denied", "401", "unauthorized")):
        err = "The user name or password was not accepted by %s." % host
    elif "refused" in low:
        err = "%s refused the connection. Is the server running, and is the address right?" % host
    elif any(w in low for w in ("not found", "no such host", "resolve", "name or service")) or \
            (isinstance(e, GLib.Error) and e.matches(Gio.io_error_quark(), IE.HOST_NOT_FOUND)):
        err = "Could not find %s. Check the address." % host
    elif "timed out" in low or "timeout" in low or (isinstance(e, GLib.Error) and e.matches(Gio.io_error_quark(), IE.TIMED_OUT)):
        err = "%s did not answer in time. Check the address and that the server is on." % host
    elif "not supported" in low or (isinstance(e, GLib.Error) and e.matches(Gio.io_error_quark(), IE.NOT_SUPPORTED)):
        err = "That kind of address is not supported."
    elif "share" in low and ("not" in low or "invalid" in low):
        err = "That share does not exist on %s." % host
    else:
        err = "Could not connect to %s. (%s)" % (host, em.strip()[:140])
    out({"ok": False, "error": err})


def _uri_path(uri: str) -> str:
    try:
        return gio().File.new_for_uri(uri).get_path() or ""
    except Exception:  # noqa: BLE001
        return ""


OPEN_IMAGE_VIEWER = "nyxus-viewer"
OPEN_IMAGE_VIEWER_DESKTOP = "nyxus-viewer.desktop"


def _mimeapps_chain() -> list:
    """mimeapps.list files in the freedesktop lookup order (same order as settings-io.py)."""
    home = Path(os.path.expanduser("~"))
    cfg = Path(os.environ.get("XDG_CONFIG_HOME") or home / ".config")
    data = Path(os.environ.get("XDG_DATA_HOME") or home / ".local/share")
    desk = (os.environ.get("XDG_CURRENT_DESKTOP") or "").split(":")[0].lower()
    paths = []
    if desk:
        paths.append(cfg / ("%s-mimeapps.list" % desk))
    paths.append(cfg / "mimeapps.list")
    for d in (os.environ.get("XDG_CONFIG_DIRS") or "/etc/xdg").split(":"):
        if d:
            paths += ([Path(d) / ("%s-mimeapps.list" % desk)] if desk else []) + [Path(d) / "mimeapps.list"]
    if desk:
        paths.append(data / "applications" / ("%s-mimeapps.list" % desk))
    paths.append(data / "applications" / "mimeapps.list")
    for d in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":"):
        if d:
            paths += ([Path(d) / "applications" / ("%s-mimeapps.list" % desk)] if desk else []) \
                     + [Path(d) / "applications" / "mimeapps.list"]
    return paths


def _desktop_installed(did: str) -> bool:
    home = Path(os.path.expanduser("~"))
    dirs = [Path(os.environ.get("XDG_DATA_HOME") or home / ".local/share")]
    dirs += [Path(d) for d in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") if d]
    return any((d / "applications" / did).is_file() for d in dirs)


def _user_default_for(path: str) -> str:
    """The app the user CHOSE for this file's type: the first INSTALLED entry of that type's
    [Default Applications] line in the mimeapps.list chain. '' when nothing is chosen.
    Deliberately not `xdg-mime query default`: that also falls back to mimeinfo.cache (any
    installed app that merely declares the type), which is not a choice."""
    try:
        mime = gio().content_type_guess(path, None)[0]
    except Exception:  # noqa: BLE001
        return ""
    if not mime:
        return ""
    for p in _mimeapps_chain():
        try:
            text = p.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        ingroup = False
        for raw in text.splitlines():
            ln = raw.strip()
            if ln.startswith("["):
                ingroup = ln == "[Default Applications]"
                continue
            if ingroup and "=" in ln:
                k, v = ln.split("=", 1)
                if k.strip() == mime:
                    for cand in [c.strip() for c in v.split(";") if c.strip()]:
                        if _desktop_installed(cand):
                            return cand
    return ""


def _nyxus_open() -> str:
    """The nyxus-open helper (T-0034 / PRP-0032), or "": /usr/local/bin on an installed system (build-iso
    stages repo/bin there), ~/.local/bin on a dev machine, else PATH. NyxOpen.js tries the same order."""
    for c in ("/usr/local/bin/nyxus-open", os.path.expanduser("~/.local/bin/nyxus-open"),
              shutil.which("nyxus-open") or ""):
        if c and os.path.isfile(c) and os.access(c, os.X_OK):
            return c
    return ""


def cmd_open(raw: str) -> None:
    """Open with the user's default app (Settings > Apps & defaults / Open with > Always).
    A picture goes to the Nyxus Viewer ONLY when nothing else is chosen for its type: the
    Viewer loads the other pictures in the same folder so the arrow keys step through them.
    Every other choice goes through nyxus-open (xdg-open) like any other file."""
    ext = raw.rsplit(".", 1)[-1].lower() if "." in os.path.basename(raw) else ""
    if _EXT_KIND.get(ext) == "image" and os.path.isfile(raw) and shutil.which(OPEN_IMAGE_VIEWER):
        chosen = _user_default_for(raw)
        if chosen in ("", OPEN_IMAGE_VIEWER_DESKTOP):
            subprocess.Popen([OPEN_IMAGE_VIEWER, raw], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True)
            # Start > RECENT (AUD-020): the Viewer registers what it shows itself (NyxOpen.note).
            out({"ok": True, "viewer": True})
            return
    # Through nyxus-open when it is there, so Start's RECENT lists what Files opened
    # (it registers the path, then runs xdg-open itself). Without it: xdg-open, as before.
    helper = _nyxus_open()
    opener = [helper, raw] if helper else ["xdg-open", raw]
    subprocess.Popen(opener, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     start_new_session=True)
    out({"ok": True})


# ── archives of the WHOLE selection / copy path / extract with a clear count ──
def _archive_tool() -> str:
    return shutil.which("bsdtar") or shutil.which("tar") or ""


def cmd_archive(paths: list[str]) -> None:
    tool = _archive_tool()
    if not tool:
        out({"ok": False, "error": "No archive tool is installed (bsdtar)."})
        return
    srcs = [Path(x) for x in paths if x and os.path.lexists(x)]
    if not srcs:
        out({"ok": False, "error": "Nothing to put in an archive."})
        return
    parent = srcs[0].parent
    base = srcs[0].name if len(srcs) == 1 else (parent.name + " files" if parent.name else "Archive")
    dest = _unique(parent, base + ".tar.gz")
    argv = [tool, "-czf", str(dest)]
    for sp in srcs:
        argv += ["-C", str(sp.parent), "./" + sp.name]
    r = subprocess.run(argv, capture_output=True, text=True)
    if r.returncode != 0:
        _rm_made(dest)
        err = r.stderr.lower()
        if "permission denied" in err:
            msg = "No permission to read one of the files, so no archive was made."
        elif "no space" in err:
            msg = "Not enough free space for the archive."
        else:
            msg = "The archive could not be made."
        out({"ok": False, "error": msg})
        return
    out({"ok": True, "path": str(dest), "count": len(srcs),
         "message": f"Archive made: {dest.name} ({len(srcs)} item{'s' if len(srcs) != 1 else ''})"})


def cmd_copypath(paths: list[str]) -> None:
    text = "\n".join(paths)
    try:
        subprocess.Popen(["wl-copy"], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True).communicate(text.encode(), timeout=3)
        out({"ok": True, "count": len(paths),
             "message": "Path copied" if len(paths) == 1 else f"{len(paths)} paths copied"})
    except (OSError, subprocess.TimeoutExpired):
        out({"ok": False, "error": "The clipboard is not available."})


def _archive_stem(name: str) -> str:
    low = name.lower()
    for suf in (".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tgz", ".tbz2", ".txz", ".tzst"):
        if low.endswith(suf):
            return name[:-len(suf)] or "archive"
    return name.rsplit(".", 1)[0] if "." in name else name


def cmd_extract(mode: str, paths: list[str]) -> None:
    """mode 'here': into the archive's folder, never overwriting (existing files
    are kept and counted). mode 'folder': into a new folder named after the archive."""
    tool = shutil.which("bsdtar")
    if not tool:
        out({"ok": False, "error": "No archive tool is installed (bsdtar)."})
        return
    n_files = n_kept = 0
    failed, made = [], []
    for raw in paths:
        a = Path(raw)
        if not a.is_file():
            failed.append(f"“{a.name}” is not an archive file.")
            continue
        if mode == "folder":
            dest = _unique(a.parent, _archive_stem(a.name))
            dest.mkdir()
        else:
            dest = a.parent
        try:
            lst = subprocess.run([tool, "-tf", str(a)], capture_output=True, text=True, timeout=60)
        except subprocess.TimeoutExpired:
            failed.append(f"“{a.name}” took too long to read.")
            continue
        if lst.returncode != 0:
            if mode == "folder":
                _rm_made(dest)
            failed.append(f"“{a.name}” could not be read as an archive (damaged, or needs a password).")
            continue
        names = [n for n in lst.stdout.split("\n") if n and not n.endswith("/")]
        kept = [n for n in names if os.path.lexists(dest / n)] if mode != "folder" else []
        r = subprocess.run([tool, "-k", "-xf", str(a), "-C", str(dest)], capture_output=True, text=True)
        if r.returncode != 0:
            low = r.stderr.lower()
            if mode == "folder":
                if not any(dest.iterdir()):
                    _rm_made(dest)
            failed.append("No permission to extract there." if "permission" in low
                          else "Not enough free space to extract." if "no space" in low
                          else f"“{a.name}” could not be extracted.")
            continue
        n_files += len(names) - len(kept)
        n_kept += len(kept)
        made.append(str(dest))
    msg = f"Extracted {n_files} file{'s' if n_files != 1 else ''}"
    if n_kept:
        msg += f"; {n_kept} already there {'was' if n_kept == 1 else 'were'} kept, not replaced"
    msg += "."
    out({"ok": not failed, "count": n_files, "kept": n_kept, "message": msg,
         "error": failed[0] if failed else "", "made": made})


# ── bookmarks (sidebar favourites) ────────────────────────────────────────
def _bm_files() -> list:
    cfg = Path(os.environ.get("XDG_CONFIG_HOME") or (HOME / ".config"))
    return [cfg / "gtk-3.0/bookmarks", cfg / "gtk-4.0/bookmarks"]


def _bm_backup(f: Path) -> None:
    try:
        if f.exists():
            d = Path(os.environ.get("XDG_CACHE_HOME") or (HOME / ".cache")) / "nyxus/files-bookmarks-backup"
            d.mkdir(parents=True, exist_ok=True)
            shutil.copy2(f, d / (f.parent.name + "-bookmarks-" + time.strftime("%Y%m%d-%H%M%S")))
    except OSError:
        pass


def _bm_uri(path: str) -> str:
    return "file://" + urllib.parse.quote(path)


def _bm_move(path: str, delta: int) -> dict:
    """Move one bookmark up (delta -1) or down (+1) in every bookmarks file that has it. Only the
    `file://` lines take part in the order; any other line stays exactly where it was."""
    changed = 0
    for f in _bm_files():
        if not f.exists():
            continue
        lines = f.read_text(encoding="utf-8", errors="replace").splitlines()
        idx = [i for i, l in enumerate(lines) if l.startswith("file://")]
        at = [k for k, i in enumerate(idx)
              if os.path.normpath(urllib.parse.unquote(urllib.parse.urlparse(lines[i].partition(" ")[0]).path)) == path]
        if not at:
            continue
        k = at[0]; j = k + delta
        if j < 0 or j >= len(idx):
            continue
        a, b = idx[k], idx[j]
        lines[a], lines[b] = lines[b], lines[a]
        _bm_backup(f)
        tmp = f.with_name(f.name + ".tmp")
        tmp.write_text("\n".join(lines) + "\n", encoding="utf-8")
        os.replace(tmp, f)
        changed += 1
    return {"ok": bool(changed), "changed": changed,
            "message": ("Bookmark moved " + ("up" if delta < 0 else "down")) if changed else "That bookmark cannot move further.",
            "error": "" if changed else "That bookmark cannot move further."}


def cmd_samedev(dest_raw: str, paths: list) -> None:
    """Is every source on the same drive as the destination? A plain drag MOVES on one drive and COPIES
    to another one (Explorer / Finder / Nautilus), so a file dragged onto a USB stick is never taken off
    the computer by surprise."""
    try:
        dev = os.stat(os.path.expanduser(dest_raw)).st_dev
    except OSError as e:
        out({"ok": False, "same": False, "error": plain(e, os.path.basename(dest_raw) or dest_raw, "open")})
        return
    same = True
    for p in paths:
        try:
            if os.lstat(p).st_dev != dev:
                same = False
                break
        except OSError:
            same = False
            break
    out({"ok": True, "same": same})


def cmd_bookmark(action: str, path: str, label: str = "") -> None:
    path = os.path.normpath(path) if path else ""
    files = _bm_files()
    changed = 0
    if action in ("up", "down"):
        out(_bm_move(path, -1 if action == "up" else 1))
        return
    if action == "add":
        if not os.path.isdir(path):
            out({"ok": False, "error": "Only folders can go in the sidebar."})
            return
        label = label or os.path.basename(path) or path
        for i, f in enumerate(files):
            if i > 0 and not f.exists():
                continue
            lines = f.read_text(encoding="utf-8", errors="replace").splitlines() if f.exists() else []
            if any(urllib.parse.unquote(urllib.parse.urlparse(l.split(" ")[0]).path) == path
                   for l in lines if l.startswith("file://")):
                continue
            _bm_backup(f)
            f.parent.mkdir(parents=True, exist_ok=True)
            lines.append(_bm_uri(path) + " " + label)
            tmp = f.with_name(f.name + ".tmp")
            tmp.write_text("\n".join(lines) + "\n", encoding="utf-8")
            os.replace(tmp, f)
            changed += 1
        out({"ok": True, "changed": changed,
             "message": f"“{label}” added to the sidebar" if changed else f"“{label}” is already in the sidebar"})
        return
    for f in files:
        if not f.exists():
            continue
        lines = f.read_text(encoding="utf-8", errors="replace").splitlines()
        new = []
        hit = False
        for l in lines:
            if l.startswith("file://"):
                uri, _, lab = l.partition(" ")
                if os.path.normpath(urllib.parse.unquote(urllib.parse.urlparse(uri).path)) == path:
                    hit = True
                    if action == "rename":
                        new.append(uri + " " + label)
                    continue
            new.append(l)
        if hit:
            _bm_backup(f)
            tmp = f.with_name(f.name + ".tmp")
            tmp.write_text("\n".join(new) + ("\n" if new else ""), encoding="utf-8")
            os.replace(tmp, f)
            changed += 1
    word = "renamed" if action == "rename" else "removed from the sidebar"
    out({"ok": bool(changed), "changed": changed,
         "message": f"Bookmark {word}" if changed else "That bookmark was not found.",
         "error": "" if changed else "That bookmark was not found."})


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


_SEARCH_KINDS = {"folder": {"folder"}, "image": {"image"}, "video": {"video"}, "audio": {"audio"},
                 "doc": {"doc", "pdf", "text"}, "archive": {"archive"}, "code": {"code"}}


def _content_hit(path: str, q: str) -> bool:
    """Plain-text files up to 4 MiB whose text contains every word of the query."""
    try:
        if os.path.getsize(path) > 4 * 1024 * 1024:
            return False
        with open(path, "rb") as fh:
            data = fh.read()
    except OSError:
        return False
    if b"\x00" in data[:4096]:
        return False
    txt = data.decode("utf-8", errors="ignore").lower()
    return all(w in txt for w in q.lower().split())


def search_walk(root: Path, query: str, hidden: bool, cap: int = SEARCH_CAP,
                seconds: float = SEARCH_SECONDS, opts: dict = None):
    """Breadth-first walk under `root` (shallow results first). Yields
    ("hit", rec) and finally ("done", {count, capped, scanned, timeout}).
    Never follows symlinked folders; skips .cache, node_modules and .git
    everywhere, and other dot-folders unless `hidden`."""
    from collections import deque
    opts = opts or {}
    name_match = _matcher(query) if query.strip() else (lambda name: True)
    kinds = _SEARCH_KINDS.get(str(opts.get("type") or "any"))
    since = float(opts.get("since") or 0)
    contents = bool(opts.get("contents")) and query.strip() and "*" not in query and "?" not in query

    def match(name):           # the name test; kind / date / contents are checked below
        return name_match(name) or contents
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
                    ok = True
                    if kinds is not None and _kind(name, is_dir) not in kinds:
                        ok = False
                    if ok and since and st.st_mtime < since:
                        ok = False
                    via = ""
                    if ok and not name_match(name):
                        ok = (not is_dir) and _content_hit(os.path.join(d, name), query)
                        via = "contents"
                    if not ok:
                        if is_dir:
                            queue.append(Path(d) / name)
                        continue
                    rec = _rec(Path(d) / name, name, st, is_dir)
                    if via:
                        rec["via"] = via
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


def cmd_search(raw_root: str, hidden: bool, query: str, opts_raw: str = "") -> None:
    """Streams {"hits": [...]} lines, then {"done": true, ...}. The window
    cancels by killing this process; a closed pipe ends it quietly.
    opts (json): {type: any|folder|image|video|audio|doc|archive|code,
    since: epoch seconds (modified after), contents: bool}."""
    root = Path(os.path.expanduser(raw_root or str(HOME)))
    try:
        opts = json.loads(opts_raw) if opts_raw else {}
    except ValueError:
        opts = {}
    if raw_root.startswith(("trash:", "recent:", "starred:")) or not root.is_dir():
        out({"ok": False, "done": True, "error": "Search works inside a folder", "count": 0})
        return
    if not query.strip() and (opts.get("type") in (None, "", "any")) and not opts.get("since"):
        out({"ok": True, "done": True, "count": 0, "capped": False, "scanned": 0, "timeout": False})
        return
    batch, last = [], time.monotonic()
    try:
        for kind, val in search_walk(root, query, hidden, opts=opts):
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


# ── undo / redo journal (last 20 each) ────────────────────────────────
# Every entry has an inverse, so an undo pushes the inverse onto the redo list and
# a redo pushes its inverse back. Nothing here deletes for good: undoing a copy or
# a "new folder" moves those items to the Trash.
UNDO_MAX = 20
STATE_HOME = Path(os.environ.get("XDG_STATE_HOME") or (HOME / ".local/state"))
JOURNAL = STATE_HOME / "nyxus/files-undo.json"
REDO = STATE_HOME / "nyxus/files-redo.json"
_shared_log_exc = _log_exc


def _log_exc(where, exc=None):                   # noqa: F811 — the shared logger, but never through a forged folder
    """The shared error log lives in the same nyxus state folder: when that folder is a link or not ours,
    nothing is written (a refused state folder must not become a way to write somewhere else)."""
    try:
        st = os.lstat(STATE_HOME / "nyxus")
        if not stat.S_ISDIR(st.st_mode) or st.st_uid != os.geteuid():
            return f"{type(exc).__name__}: {exc}" if exc is not None else ""
    except OSError:
        pass
    return _shared_log_exc(where, exc)


# The state files (journal, step note, locks) are opened so that a planted symlink, a file of
# another user or a file that is not a plain file is REFUSED and never followed: locks are opened
# with O_NOFOLLOW and never truncated, temp files are created with O_EXCL | O_NOFOLLOW and renamed
# into place, and the state folder itself must be a real folder of ours (Q-017c round 2, D3).
class _NotOurs(OSError):
    pass


def _ours(st) -> bool:
    return stat.S_ISREG(st.st_mode) and st.st_uid == os.geteuid()


def _state_dir(d: Path) -> None:
    """Make sure `d` (the nyxus state folder) is a real folder owned by this user."""
    d.mkdir(parents=True, exist_ok=True, mode=0o700)
    st = os.lstat(d)
    if not stat.S_ISDIR(st.st_mode) or st.st_uid != os.geteuid():
        raise _NotOurs(errno.EPERM, f"the folder {d.name} is not a plain folder of yours")


def _read_own(f: Path) -> str:
    """Text of a state file that is a plain file of ours. FileNotFoundError when there is none;
    _NotOurs (never followed) when it is a symlink, another user's file or not a plain file."""
    try:
        fd = os.open(f, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC | os.O_NONBLOCK)
    except OSError as e:
        if e.errno == errno.ELOOP:
            raise _NotOurs(errno.ELOOP, f"{f.name} is a link") from None
        raise
    with os.fdopen(fd, "rb") as fh:
        if not _ours(os.fstat(fh.fileno())):
            raise _NotOurs(errno.EPERM, f"{f.name} is not a plain file of yours")
        return fh.read().decode("utf-8")


def _write_atomic(f: Path, text: str, sync: bool = True) -> None:
    """Replace state file `f` with `text`: a fresh temp (O_EXCL | O_NOFOLLOW, never through a
    link someone left at that name) -> fsync -> rename over `f` (which replaces a link itself,
    never what it points at)."""
    _state_dir(f.parent)
    tmp = f.with_name(f.name + f".{os.getpid()}.tmp")
    for _i in range(3):
        try:
            fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600)
            break
        except FileExistsError:
            os.unlink(tmp)                   # a leftover (or a planted link) at our own temp name: the name only
    else:
        raise FileExistsError(errno.EEXIST, f"{tmp.name} keeps coming back")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(text)
            fh.flush()
            if sync:
                os.fsync(fh.fileno())
        os.replace(tmp, f)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def _open_lock(f: Path):
    """Open lock file `f` (create it 0600 if missing) WITHOUT following a link and without
    truncating anything. Raises _NotOurs when it is not a plain file of ours."""
    _state_dir(f.parent)
    try:
        fd = os.open(f, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW | os.O_CLOEXEC | os.O_NONBLOCK, 0o600)
    except OSError as e:
        if e.errno == errno.ELOOP:
            raise _NotOurs(errno.ELOOP, f"its lock file {f.name} is a link") from None
        if e.errno in (errno.EISDIR, errno.ENXIO, errno.EACCES, errno.EPERM, errno.ETXTBSY):
            raise _NotOurs(e.errno, f"its lock file {f.name} is not a plain file of yours") from None
        raise
    if not _ours(os.fstat(fd)):
        os.close(fd)
        raise _NotOurs(errno.EPERM, f"its lock file {f.name} is not a plain file of yours")
    return os.fdopen(fd, "r+b")


def _jload(f: Path) -> list:
    try:
        j = json.loads(_read_own(f))
        return j if isinstance(j, list) else []
    except _NotOurs as e:
        _log_exc("files undo journal refused", e)
        return []
    except (OSError, ValueError):
        return []


def _journal_load() -> list:
    return _jload(JOURNAL)


def _jsave(f: Path, items: list) -> None:
    _write_atomic(f, json.dumps(items[-UNDO_MAX:]))


def _journal_edit(fn, redo_first: bool = False, between=None) -> object:
    """Read-modify-write of BOTH lists under one flock, so two helpers never lose an entry.
    `redo_first`: write the redo list first (an Undo moves a step TO redo: a kill between the two
    writes then leaves the step on both lists, never on neither)."""
    import fcntl
    with _open_lock(JOURNAL.with_name(JOURNAL.name + ".lock")) as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        undo, redo = _jload(JOURNAL), _jload(REDO)
        res = fn(undo, redo)
        for i, (f, items) in enumerate(((REDO, redo), (JOURNAL, undo)) if redo_first else ((JOURNAL, undo), (REDO, redo))):
            if i and between:
                between()
            _jsave(f, items)
        return res


def journal_add(entry: dict, label: str = None) -> None:
    """Remember one undoable action (a new action clears the redo list). Never lets
    a journal problem fail the operation the user actually asked for."""
    entry = dict(_stamped(entry), ts=int(time.time()))
    if label:
        entry["label"] = label

    def add(undo, redo):
        undo.append(entry)
        redo.clear()
    global UNDO_NOTE
    try:
        _journal_edit(add)
    except (OSError, ValueError) as e:
        # the action itself worked; the person must be told Undo will not be there
        _log_exc("files undo journal", e)
        UNDO_NOTE = "Undo not available for this action."


def _short(names: list) -> str:
    n = len(names)
    return f"“{names[0]}”" if n == 1 else f"{n} items"


def _trash_lookup(orig: str) -> str:
    """Name in the home Trash whose .trashinfo says it came from `orig`
    (the newest, if there are several). '' when there is none."""
    best, best_date = "", ""
    with _home_bin() as b:
        for note in b.notes() if b is not None else []:
            if not note.endswith(".trashinfo"):
                continue
            name = note[:-len(".trashinfo")]
            ti = _trashinfo(name, b)
            if ti["orig"] == orig and b.has(name) and ti["deleted"] >= best_date:
                best, best_date = name, ti["deleted"]
    return best


def _drop_home_note(name: str) -> None:
    with _home_bin() as b:
        if b is not None:
            b.drop_note(name)


# ── the journal is untrusted input ─────────────────────────────────────
# Anything that can write ~/.local/state could hand Undo a crafted entry. So every
# path in an entry must be absolute and already normal, a Trash name is one plain
# name (never "", ".", ".." or anything with "/"), and every path Undo would move,
# rename, chmod or send to the Trash must still be the SAME thing the action left
# there (its inode; for a file Undo would trash, its mtime too). An entry that fails
# any of that is refused: nothing outside what the action itself made is touched.
def _abs_ok(p) -> bool:
    return isinstance(p, str) and p.startswith("/") and "\x00" not in p and os.path.normpath(p) == p


def _trash_name_ok(n) -> bool:
    return isinstance(n, str) and n not in (".", "..") and "/" not in n and "\x00" not in n


def _ident(p: str) -> list:
    """What the journal remembers about a path the action left behind: [inode, mtime_ns]."""
    try:
        st = os.lstat(p)
    except (OSError, TypeError, ValueError):
        return []
    return [st.st_ino, st.st_mtime_ns]


def _still_same(p: str, rec, strict: bool) -> bool:
    """`p` is still what the action left there. `strict` (Undo would TRASH it): a file
    must also have the same mtime, so a file he changed since is never thrown away by
    Undo. A folder is checked by inode only (its mtime moves whenever its contents do)."""
    if not (isinstance(rec, list) and len(rec) == 2 and type(rec[0]) is int):
        return False
    try:
        st = os.lstat(p)
    except (OSError, TypeError, ValueError):
        return False
    if st.st_ino != rec[0]:
        return False
    if strict and not stat.S_ISDIR(st.st_mode) and st.st_mtime_ns != rec[1]:
        return False
    return True


def _made_list(e: dict) -> list:
    v = e.get("paths") if e.get("paths") is not None else e.get("made")
    return v if isinstance(v, list) else []


def _stamped(e):
    """`e` with the identity of everything a later Undo may act on (taken right after the action)."""
    if not isinstance(e, dict):
        return e
    e = dict(e)
    t = e.get("t")
    try:
        if t in ("restored", "copy", "create"):
            e["ids"] = [_ident(q) for q in _made_list(e)]
        elif t in ("move", "renames"):
            e["ids"] = [_ident(pr[1]) for pr in e.get("pairs") or []]
        elif t == "rename":
            e["ids"] = [_ident(e.get("new"))]
        elif t == "chmod":
            e["ids"] = [_ident(e.get("path"))]
        elif t == "multi":
            e["steps"] = [_stamped(x) for x in e.get("steps") or []]
    except (TypeError, IndexError, KeyError):
        pass
    return e


class _Quiet(_Progress):
    """Progress that prints nothing (the recovery of a step a kill interrupted)."""
    def tick(self, cur: int, force: bool = False):
        pass


# ── a step that survives being killed (Q-017c) ──────────────────────────
# Undo / Redo of a move from another drive copies into a HIDDEN temp name in the target folder,
# checks every byte, and only then renames it into place (never over anything). A small
# write-ahead note (files-step.json) says what the running step has done so far, and the
# journal entry is removed only when the step has finished. A kill at ANY moment therefore
# leaves: the good copy where it was, the real name either absent or the whole file, and Undo
# still offered. The next run (with no step running: the step lock) removes only its OWN temp
# names and finishes a move whose verified copy was already in place.
STEP_WAL = STATE_HOME / "nyxus/files-step.json"
STEP_LOCK = STATE_HOME / "nyxus/files-undo.json.step"
_TMP_RE = re.compile(r"^\.nyxus-undo-[0-9]+-[0-9a-f]{8}\.part$")
# Test hook: "point:seconds" pauses there (before-rename | after-rename) so a test can kill it.
STEP_HOOK = os.environ.get("NYXUS_FILES_STEP_HOOK") or ""
_STEP = {"prog": None, "wal": None, "moved": {}, "trashed": {}}


_HOOK_N = {}


def _hook(point: str) -> None:
    """Test hook NYXUS_FILES_STEP_HOOK="point[:seconds[:n]]": pause at `point` (every time, or only
    the n-th time it is reached) and say so, so a test can stop the helper exactly there."""
    if not STEP_HOOK:
        return
    f = STEP_HOOK.split(":")
    f = (f + ["5", "0"][len(f) - 1:])[:3]
    if f[0] != point:
        return
    _HOOK_N[point] = _HOOK_N.get(point, 0) + 1
    if int(f[2] or 0) not in (0, _HOOK_N[point]):
        return
    out({"hook": point, "n": _HOOK_N[point]})
    end = time.monotonic() + float(f[1] or 5)
    while time.monotonic() < end and not _CANCEL["flag"]:    # a Cancel (SIGTERM / SIGINT) ends the pause
        time.sleep(0.02)


def _wal_save() -> None:
    w = _STEP["wal"]
    if w is None:
        return
    _write_atomic(STEP_WAL, json.dumps(w))


def _wal_read():
    """The step note as a dict, or None when there is none. A note that is not a plain file of ours
    (a link, another user's file) raises _NotOurs and is never followed; garbage gives {}."""
    try:
        w = json.loads(_read_own(STEP_WAL))
    except FileNotFoundError:
        return None
    except ValueError:
        return {}
    return w if isinstance(w, dict) else {}


def _wal_note(item: dict):
    """Record one thing the running step is ABOUT to do (written to disk before it is done, so a
    kill at any moment leaves a note that says so); returns the record to update."""
    w = _STEP["wal"]
    if w is None:
        return None
    w["items"].append(item)
    try:
        _wal_save()
    except OSError as e:
        _log_exc("files step note", e)
    return item


def _wal_set(rec, state: str, save: bool = True) -> None:
    """Change one record. `save=False` when the new state can be worked out from the disk anyway
    (the next note, or the end of the step, writes it)."""
    if rec is None:
        return
    if state == "":
        try:
            _STEP["wal"]["items"].remove(rec)
        except (ValueError, TypeError, KeyError):
            pass
    else:
        rec["state"] = state
    if not save:
        return
    try:
        _wal_save()
    except OSError as e:
        _log_exc("files step note", e)


_RENAMEAT2 = []


def _rename_noreplace(a: Path, b: Path) -> None:
    """rename(a, b) that never replaces anything at b (renameat2 RENAME_NOREPLACE; on a
    filesystem without it: refuse if b exists, then rename)."""
    import ctypes
    if not _RENAMEAT2:
        try:
            fn = ctypes.CDLL(None, use_errno=True).renameat2
            fn.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint]
            fn.restype = ctypes.c_int
        except (OSError, AttributeError):
            fn = None
        _RENAMEAT2.append(fn)
    fn = _RENAMEAT2[0]
    if fn is not None:
        if fn(-100, os.fsencode(str(a)), -100, os.fsencode(str(b)), 1) == 0:   # AT_FDCWD, RENAME_NOREPLACE
            return
        en = ctypes.get_errno()
        if en not in (errno.EINVAL, errno.ENOSYS, errno.ENOTSUP):
            raise OSError(en, os.strerror(en))
    if os.path.lexists(b):
        raise FileExistsError(errno.EEXIST, "already exists")
    os.rename(a, b)


def _fsync_dir(p: Path) -> None:
    try:
        fd = os.open(p, os.O_RDONLY | os.O_DIRECTORY)
        try:
            os.fsync(fd)
        finally:
            os.close(fd)
    except OSError as e:
        _log_exc("files fsync folder", e)


def _move_safe(src: Path, dst: Path) -> None:
    """Move src to dst (which must not exist). On one drive: a rename. To another drive:
    copy into a hidden temp name next to dst -> fsync -> verify every byte -> rename it into
    place (never over anything) -> remove ONLY the verified source entries. A failure, Cancel
    (SIGTERM) or a kill never leaves a truncated file under the real name; on a failure the
    temp copy is removed again, the source is left as it was, and OSError says why in words
    plain() understands."""
    if os.path.lexists(dst):
        raise FileExistsError(errno.EEXIST, "already exists")
    if _CANCEL["flag"]:
        raise OSError(errno.ECANCELED, "cancelled")
    prog = _STEP["prog"] or _Quiet(0, 1)
    prog.index += 1
    prog.name = dst.name
    prog.phase = "copy"
    rec = _wal_note({"src": str(src), "dst": str(dst), "state": "renaming"})
    try:
        _hook("same-before")
        _rename_noreplace(src, dst)          # one drive: one rename, never over anything
        _wal_set(rec, "done", save=False)    # (src gone + dst there = done: the disk says so if we die here)
        _hook("same-after")
        return
    except OSError as e:
        _wal_set(rec, "", save=False)
        if e.errno != errno.EXDEV:
            raise
    prog.tick(0, force=True)
    tmp = dst.parent / f".nyxus-undo-{os.getpid()}-{os.urandom(4).hex()}.part"
    rec = _wal_note({"src": str(src), "dst": str(dst), "tmp": str(tmp), "state": "copy"})
    man = []
    why = ""
    try:
        _copy_tree(src, tmp, prog, man)
        _fsync_tree(tmp)
        t0, b0 = prog.total, prog.base
        why = _verify_copy(src, tmp, man, prog)
        prog.phase, prog.total, prog.base = "copy", t0, b0
        if not why:
            if rec is not None:              # the temp's identity: only THIS file may later count as placed
                tst = os.lstat(tmp)
                rec["tino"] = [tst.st_dev, tst.st_ino]
            _wal_set(rec, "placing")
            _hook("before-rename")
            _rename_noreplace(tmp, dst)
            _hook("after-rename")
    except BaseException as e:  # noqa: BLE001 — a GLib error from the copy, a full disk, Cancel
        _rm_made(tmp)                        # never leave a half copy behind (gone already if it was placed)
        _wal_set(rec, "")
        if isinstance(e, _Cancelled):
            raise OSError(errno.ECANCELED, "cancelled") from None
        if isinstance(e, OSError) or not isinstance(e, Exception):
            raise
        raise OSError(errno.EIO, str(getattr(e, "message", None) or e)) from None
    if why:
        _rm_made(tmp)
        _wal_set(rec, "")
        raise OSError(errno.EIO, f"Could not put it back: {why}")
    _fsync_dir(dst.parent)
    _wal_set(rec, "placed")
    _remove_verified(src, man)
    _wal_set(rec, "done")


def _finish_placed(src: Path, dst: Path) -> None:
    """A kill came after the verified copy was renamed into place at dst but before the source
    was removed: remove from src ONLY what dst holds byte for byte (anything else stays)."""
    q = _Quiet(0, 1)
    man = []
    try:
        st = src.lstat()
        a, b = os.path.realpath(src), os.path.realpath(dst)
    except OSError:
        return
    if a == b or a.startswith(b + "/") or b.startswith(a + "/"):
        return                               # one inside the other (a forged note): never compare a file with itself
    if stat.S_ISDIR(st.st_mode):
        man.append(("", "d", 0))
        for root, dirs, files in os.walk(src):
            for n in dirs + files:
                p = os.path.join(root, n)
                rel = os.path.relpath(p, src)
                try:
                    s = os.lstat(p)
                except OSError:
                    continue
                man.append((rel, "l" if stat.S_ISLNK(s.st_mode) else ("d" if stat.S_ISDIR(s.st_mode) else "f"),
                            s.st_size))
    else:
        man.append(("", "l" if stat.S_ISLNK(st.st_mode) else "f", st.st_size))
    keep = []
    for rel, kind, size in man:
        s, d = (src / rel, dst / rel) if rel else (src, dst)
        try:
            ss, ds = s.lstat(), d.lstat()
            if (ss.st_dev, ss.st_ino) == (ds.st_dev, ds.st_ino):
                ok = False                   # the same file reached two ways: removing it would lose it
            elif kind == "d":
                ok = stat.S_ISDIR(ds.st_mode)
            elif kind == "l":
                ok = stat.S_ISLNK(ds.st_mode) and os.readlink(s) == os.readlink(d)
            else:
                ok = (stat.S_ISREG(ss.st_mode) and stat.S_ISREG(ds.st_mode) and ss.st_size == ds.st_size
                      and _same_bytes(str(s), str(d), q))
        except OSError:
            ok = False
        if ok:
            keep.append((rel, kind, size))
    _remove_verified(src, keep)


def _note_scope(e, scope=None, depth: int = 0) -> dict:
    """What a step on journal entry `e` may touch: {"moves": {source: (target folder, stamp)},
    "made": {path}}. A step-note record outside this scope is a forgery (or stale) and is ignored."""
    if scope is None:
        scope = {"moves": {}, "made": set()}
    if not isinstance(e, dict) or depth > 40:
        return scope
    t = e.get("t")
    if t == "trash" and not _trash_refusal(TRASH_FILES / "x"):
        for it in e.get("items") or []:
            if not isinstance(it, dict):
                continue
            orig, nm = it.get("orig"), it.get("name") or ""
            if not _abs_ok(orig) or not _trash_name_ok(nm):
                continue
            nm = nm or _trash_lookup(orig)
            if nm:
                scope["moves"][str(TRASH_FILES / nm)] = (os.path.dirname(orig), None)
    elif t in ("move", "renames"):
        pairs, ids = e.get("pairs"), e.get("ids")
        if isinstance(pairs, list) and isinstance(ids, list) and len(ids) == len(pairs):
            for pr, rec in zip(pairs, ids):
                if isinstance(pr, list) and len(pr) == 2 and _abs_ok(pr[0]) and _abs_ok(pr[1]):
                    scope["moves"][pr[1]] = (os.path.dirname(pr[0]), rec)
    elif t in ("restored", "copy", "create"):
        scope["made"].update(q for q in _made_list(e) if _abs_ok(q))
    elif t == "multi":
        for st in e.get("steps") or []:
            _note_scope(st, scope, depth + 1)
    return scope


def _recover() -> None:
    """With the step lock held (no Undo / Redo running): tidy up after a step that was killed.

    The note is untrusted input, like the journal: it is used only when it is a plain file of ours,
    its entry is still on the list it names, and each record stays inside what that entry may touch
    (_note_scope). Then it removes only this helper's own temp names, finishes a verified move whose
    temp (the exact inode recorded) is already in place, and keeps a note of what that step had
    finished, so a retry counts it as done."""
    try:
        w = _wal_read()
    except _NotOurs as e:
        _log_exc("files step note refused", e)
        return
    if w is None:
        return
    if not isinstance(w.get("items"), list):
        try:
            STEP_WAL.unlink()                # garbage in a plain file of ours: drop the name
        except OSError:
            pass
        return
    lname, entry = w.get("list"), w.get("entry")
    live = lname in ("undo", "redo") and entry is not None \
        and any(x == entry for x in _jload(JOURNAL if lname == "undo" else REDO))
    scope = _note_scope(entry) if live else {"moves": {}, "made": set()}
    pid = w.get("pid")
    kept = []
    for it in w["items"] if live else []:
        if not isinstance(it, dict):
            continue
        s, d, t, st = it.get("src"), it.get("dst"), it.get("tmp"), it.get("state")
        if not (_abs_ok(s) and _abs_ok(d)):
            continue
        if st in ("trashing", "trashed"):
            if s != d or s not in scope["made"] or os.path.lexists(s):
                continue                     # not trashed after all (a retry trashes it), or not ours
            ti = it.get("titem") if st == "trashed" else None
            if not (isinstance(ti, dict) and ti.get("orig") == s and _trash_name_ok(ti.get("name") or "")):
                ti = {"orig": s, "name": _trash_lookup(s)}
            kept.append({"src": s, "dst": d, "state": "trashed", "titem": ti})
            continue
        mv = scope["moves"].get(s)
        if mv is None or os.path.dirname(d) != mv[0]:
            continue                         # a source or target the entry never named
        if t is not None:
            if not (_abs_ok(t) and os.path.dirname(t) == os.path.dirname(d)
                    and _TMP_RE.match(os.path.basename(t))
                    and os.path.basename(t).split("-")[2] == str(pid)):
                continue
            if os.path.lexists(t) and not os.path.islink(t):
                if st in ("copy", "placing"):
                    _rm_made(Path(t))        # a half copy, or a checked one never put in place: the source is whole
                continue
            if st == "copy":
                continue                     # nothing was made
        if st in ("placing", "placed"):
            tino = it.get("tino")
            try:
                dst_id = [os.lstat(d).st_dev, os.lstat(d).st_ino]
            except OSError:
                dst_id = None
            if not (isinstance(tino, list) and dst_id == tino):
                continue                     # what is at dst is not the copy this step placed
            if mv[1] is not None and os.path.lexists(s) and not _still_same(s, mv[1], False):
                continue                     # the source is not what the entry recorded
            if os.path.lexists(s):
                _finish_placed(Path(s), Path(d))
            st = "done"
        elif st == "renaming":
            st = "done"                      # done if (and only if) the disk says so, just below
        if st == "done" and not os.path.lexists(s) and os.path.lexists(d):
            kept.append({"src": s, "dst": d, "state": "done"})
            if os.path.dirname(s) == str(TRASH_FILES):    # put back from the Trash: its .trashinfo now describes nothing
                _drop_home_note(os.path.basename(s))
    w["items"] = kept
    _STEP["wal"] = w
    try:
        _wal_save()
    finally:
        _STEP["wal"] = None


def _xdev(src: Path, target_dir: Path) -> bool:
    try:
        dev = os.lstat(src).st_dev
    except OSError:
        return False
    p = target_dir
    while True:
        try:
            return os.stat(p).st_dev != dev
        except OSError:
            if p.parent == p:
                return False
            p = p.parent


def _plan(e, depth: int = 0) -> tuple:
    """(items, bytes that must be copied) of one journal entry, for the progress card."""
    if not isinstance(e, dict) or depth > 40:
        return 0, 0
    t, pairs, n = e.get("t"), [], 0
    if t == "trash":
        for it in e.get("items") or []:
            if isinstance(it, dict) and _abs_ok(it.get("orig")) and it.get("name") and _trash_name_ok(it.get("name")):
                pairs.append((TRASH_FILES / it["name"], Path(it["orig"]).parent))
            else:
                n += 1
    elif t in ("move", "renames"):
        for pr in e.get("pairs") or []:
            if isinstance(pr, list) and len(pr) == 2 and _abs_ok(pr[0]) and _abs_ok(pr[1]):
                pairs.append((Path(pr[1]), Path(pr[0]).parent))
    elif t in ("restored", "copy", "create"):
        n += len(_made_list(e))
    elif t == "multi":
        total = 0
        for s in e.get("steps") or []:
            a, b = _plan(s, depth + 1)
            n, total = n + a, total + b
        return n, total
    else:
        n = 1
    total = sum(_tree_size(s) for s, tp in pairs if _xdev(s, tp))
    return n + len(pairs), total


def _undo_one(e: dict) -> tuple:
    """Revert one entry -> (done, failed messages, inverse entry or None, rest or None).
    `rest` is what could not be reverted for a reason that may pass (a full disk, a read
    error, no permission right now): it goes back on the same list so he can try again."""
    done, failed = 0, []
    if not isinstance(e, dict):
        return 0, ["That step cannot be undone"], None, None
    t = e.get("t")
    lab = e.get("label", "") if isinstance(e.get("label", ""), str) else ""
    unsafe = "That step cannot be undone safely (it does not match what is on the disk)"
    if t == "trash":
        why = _trash_refusal(TRASH_FILES / "x")
        if why:                              # files or info in the home Trash is a link now: nothing is moved out of it
            return 0, [why], None, e
        back, keep = [], []
        items = e.get("items", [])
        for it in items if isinstance(items, list) else []:
            if not isinstance(it, dict):
                continue
            orig, nm = it.get("orig", ""), it.get("name", "")
            if not _abs_ok(orig) or not _trash_name_ok(nm):
                failed.append(unsafe)
                continue
            name = nm or _trash_lookup(orig)
            src = TRASH_FILES / name if name else None
            fin = _STEP["moved"].get(str(src)) if src is not None else None
            if fin and os.path.dirname(fin) == os.path.dirname(orig) and not os.path.lexists(src) \
                    and os.path.lexists(fin):
                _drop_home_note(name)        # a killed run had already put it back: finish its tidy-up
                done += 1
                back.append(fin)
                continue
            if not name or not _trash_name_ok(name) or not os.path.lexists(src):
                failed.append(f"{os.path.basename(orig)} is no longer in the Trash")
                continue
            try:
                dest = Path(orig)
                dest.parent.mkdir(parents=True, exist_ok=True)
                if os.path.lexists(dest):
                    dest = _unique(dest.parent, dest.name)
                _move_safe(src, dest)
                _hook("info-before")
                _drop_home_note(name)
                done += 1
                back.append(str(dest))
            except OSError as ex:
                failed.append(plain(ex, os.path.basename(orig)))
                keep.append({"orig": orig, "name": name})
        return (done, failed, ({"t": "restored", "paths": back, "label": lab} if back else None),
                ({"t": "trash", "items": keep, "label": lab} if keep else None))
    if t in ("restored", "copy", "create"):
        paths, ids = _made_list(e), e.get("ids")
        if not isinstance(ids, list) or len(ids) != len(paths):
            return 0, [unsafe], None, None
        ok_p, ok_i, prior = [], [], []
        for q, rec in zip(paths, ids):
            if not _abs_ok(q):
                failed.append(unsafe)
            elif not os.path.lexists(q) and isinstance(_STEP["trashed"].get(q), dict):
                prior.append(_STEP["trashed"][q])   # a killed run had already sent it to the Trash
            elif not os.path.lexists(q):
                failed.append(f"{os.path.basename(q)} is gone")
            elif not _still_same(q, rec, True):
                failed.append(f"“{os.path.basename(q)}” was changed since, so Undo left it where it is")
            else:
                ok_p.append(q)
                ok_i.append(rec)
        d, f, items = len(prior), [], list(prior)
        prog = _STEP["prog"]
        for q in ok_p:
            if prog is not None:
                prog.index += 1
                prog.name = os.path.basename(q)
                prog.tick(0)
            rec = _wal_note({"src": q, "dst": q, "state": "trashing"})   # on disk BEFORE it goes
            _hook("trash-before")
            d1, f1, it1 = _trash_core([q])
            _hook("trash-after")
            d, f, items = d + d1, f + f1, items + it1
            if it1 and rec is not None:
                rec["titem"] = it1[0]
            _wal_set(rec, "trashed" if it1 else "", save=False)
        rest = [(q, rec) for q, rec in zip(ok_p, ok_i) if os.path.lexists(q)]
        return (d, failed + f, ({"t": "trash", "items": items, "label": lab} if items else None),
                ({"t": t, "paths": [q for q, _r in rest], "ids": [r for _q, r in rest], "label": lab} if rest else None))
    if t == "rename":
        o, n, ids = e.get("old"), e.get("new"), e.get("ids")
        if not (_abs_ok(o) and _abs_ok(n)) or os.path.dirname(o) != os.path.dirname(n) \
                or not isinstance(ids, list) or len(ids) != 1:
            return 0, [unsafe], None, None
        old, new = Path(o), Path(n)
        if not os.path.lexists(new):
            return 0, [f"{new.name} is gone"], None, None
        if not _still_same(n, ids[0], False):
            return 0, [unsafe], None, None
        if os.path.lexists(old):
            return 0, [f"“{old.name}” is taken again"], None, None
        try:
            os.rename(new, old)
        except OSError as ex:
            return 0, [plain(ex, new.name)], None, e
        return 1, [], {"t": "rename", "old": str(new), "new": str(old), "label": lab}, None
    if t in ("move", "renames"):
        pairs, ids = e.get("pairs"), e.get("ids")
        if not isinstance(pairs, list) or not isinstance(ids, list) or len(ids) != len(pairs):
            return 0, [unsafe], None, None
        pairs_back, keep = [], []
        for pr, rec in reversed(list(zip(pairs, ids))):
            if not (isinstance(pr, list) and len(pr) == 2 and _abs_ok(pr[0]) and _abs_ok(pr[1])):
                failed.append(unsafe)
                continue
            s, d = Path(pr[0]), Path(pr[1])
            fin = _STEP["moved"].get(str(d))
            if fin and os.path.dirname(fin) == str(s.parent) and not os.path.lexists(d) and os.path.lexists(fin):
                done += 1                    # a killed run had already moved it back
                pairs_back.append([str(d), fin])
                continue
            if not os.path.lexists(d):
                failed.append(f"{d.name} is gone")
                continue
            if not _still_same(pr[1], rec, False):
                failed.append(unsafe)
                continue
            try:
                s.parent.mkdir(parents=True, exist_ok=True)
                target = _unique(s.parent, s.name) if os.path.lexists(s) else s
                _move_safe(d, target)            # a rename in one folder is the one-drive case of it
                done += 1
                pairs_back.append([str(d), str(target)])
            except OSError as ex:
                failed.append(plain(ex, d.name))
                keep.append((pr, rec))
        keep.reverse()
        return (done, failed, ({"t": t, "pairs": pairs_back, "label": lab} if pairs_back else None),
                ({"t": t, "pairs": [k[0] for k in keep], "ids": [k[1] for k in keep], "label": lab} if keep else None))
    if t == "chmod":
        q, ids = e.get("path"), e.get("ids")
        try:
            mode = int(str(e.get("old")), 8)
            int(str(e.get("new")), 8)
        except ValueError:
            mode = -1
        if not _abs_ok(q) or not (0 <= mode <= 0o7777) or not isinstance(ids, list) or len(ids) != 1 \
                or not _still_same(q, ids[0], False):
            return 0, [unsafe], None, None
        p = Path(q)
        if p.is_symlink():                   # chmod would act on whatever the link points at
            return 0, [unsafe], None, None
        try:
            os.chmod(p, mode)
        except OSError as ex:
            return 0, [plain(ex, p.name)], None, e
        return 1, [], {"t": "chmod", "path": str(p), "old": e["new"], "new": e["old"], "label": lab}, None
    if t == "multi":
        invs, rests = [], []
        steps = e.get("steps", [])
        for step in reversed(steps if isinstance(steps, list) else []):
            d, f, inv, rest = _undo_one(step)
            done += d
            failed += f
            if inv:
                invs.append(inv)
            if rest:
                rests.insert(0, rest)
        return (done, failed, ({"t": "multi", "steps": invs, "label": lab} if invs else None),
                ({"t": "multi", "steps": rests, "label": lab} if rests else None))
    return 0, ["That step cannot be undone"], None, None


_JOINABLE = ("move", "renames", "trash", "restored", "copy", "create")


def _join(old: dict, new: dict) -> dict:
    """One inverse for one step: `old` (already on the list) joined with `new` (its resumed or finished rest).
    Items are united by identity, `new` winning (its stamps are the fresh ones). Kinds that cannot be joined
    item by item: `new` replaces `old` (only reachable for a resumed step, whose inverse is a superset)."""
    t = new.get("t")
    if t not in _JOINABLE or old.get("t") != t:
        return new
    res = dict(new, label=old.get("label", new.get("label", "")))
    if t in ("move", "renames"):
        a = list(zip(old.get("pairs") or [], old.get("ids") or []))
        b = list(zip(new.get("pairs") or [], new.get("ids") or []))
        key = {tuple(pr) for pr, _r in b if isinstance(pr, list)}
        both = [x for x in a if not (isinstance(x[0], list) and tuple(x[0]) in key)] + b
        res["pairs"], res["ids"] = [x[0] for x in both], [x[1] for x in both]
    elif t == "trash":
        b = [it for it in new.get("items") or [] if isinstance(it, dict)]
        key = {(it.get("orig"), it.get("name")) for it in b}
        res["items"] = [it for it in old.get("items") or []
                        if isinstance(it, dict) and (it.get("orig"), it.get("name")) not in key] + b
    else:
        a = list(zip(_made_list(old), old.get("ids") or []))
        b = list(zip(_made_list(new), new.get("ids") or []))
        key = {q for q, _r in b}
        both = [x for x in a if x[0] not in key] + b
        res.pop("made", None)
        res["paths"], res["ids"] = [x[0] for x in both], [x[1] for x in both]
    return res


def _first_name(e, depth: int = 0) -> str:
    """Name of the first item a step on `e` works on (for the card's first line)."""
    if not isinstance(e, dict) or depth > 40:
        return ""
    t = e.get("t")
    try:
        if t == "trash":
            return os.path.basename(e["items"][0]["orig"])
        if t in ("move", "renames"):
            return os.path.basename(e["pairs"][-1][0])       # pairs are undone last first
        if t in ("restored", "copy", "create"):
            return os.path.basename(_made_list(e)[0])
        if t in ("rename", "chmod"):
            return os.path.basename(e.get("new") if t == "rename" else e.get("path"))
        if t == "multi":
            return _first_name(e["steps"][-1], depth + 1)
    except (KeyError, IndexError, TypeError, AttributeError):
        pass
    return ""


def _step_lock():
    """The step lock, held for a whole Undo / Redo (the kernel drops it if the helper is killed).
    -> the open file, or None when another Undo / Redo is running right now."""
    import fcntl
    lk = _open_lock(STEP_LOCK)               # never through a link, never truncated (_NotOurs if not ours)
    try:
        fcntl.flock(lk, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        lk.close()
        return None
    return lk


def _step(src_list: str) -> None:
    """Undo (src_list 'undo') or redo ('redo') the newest entry of that list.

    Prints progress lines while it copies (the window shows the same card as a move), then one
    final line with done=true. SIGTERM / SIGINT (the card's Cancel, a log-out) stop it at the next
    safe point: what is not finished stays on the list. The entry is removed from the list only
    when the step has finished, so even a SIGKILL leaves Undo offered (see _recover)."""
    signal.signal(signal.SIGTERM, _on_stop)
    signal.signal(signal.SIGINT, _on_stop)
    _CANCEL["flag"] = False
    try:
        _CANCEL["c"] = gio().Cancellable()
    except Exception:  # noqa: BLE001 — no Gio: a step that only renames still works
        _CANCEL["c"] = None
    word = "Undo" if src_list == "undo" else "Redo"
    base = {"final": True, "op": src_list}
    try:
        lk = _step_lock()
    except _NotOurs as ex:
        _log_exc("files step lock refused", ex)
        out(dict(base, ok=False, error=f"{word} was not run: {ex.strerror}, so it was left alone. Nothing was changed."))
        return
    except OSError as ex:
        out(dict(base, ok=False, error=plain(ex)))
        return
    if lk is None:
        out(dict(base, ok=False, busy=True, error=f"{word} is still busy with the last step. Try again when it has finished."))
        return
    try:                                     # the list's own lock must be usable too, or the step could not be saved
        _open_lock(JOURNAL.with_name(JOURNAL.name + ".lock")).close()
    except OSError as ex:
        lk.close()
        _log_exc("files undo journal lock refused", ex)
        out(dict(base, ok=False, error=f"{word} was not run: the list of steps cannot be saved safely "
                                       f"({ex.strerror or ex}), so it was left alone. Nothing was changed."))
        return
    with lk:
        try:
            _recover()
        except (OSError, ValueError, _Cancelled) as ex:
            _log_exc("files step recover", ex)
        try:
            w = _wal_read() or {}
        except OSError as ex:                # a note that is not ours: refused, never followed
            _log_exc("files step note refused", ex)
            w = {}
        lst = _jload(JOURNAL if src_list == "undo" else REDO)
        e = lst[-1] if lst else None
        if e is None:
            out(dict(base, ok=False, empty=True, error="Nothing to undo" if src_list == "undo" else "Nothing to redo"))
            return
        same = isinstance(w, dict) and w.get("list") == src_list and w.get("entry") == e
        prior = w.get("items") if same else []
        prior = prior if isinstance(prior, list) else []
        # The step's id. A resumed step keeps it, so its inverse is never put on the other list twice; the part
        # of a step left over after a Cancel carries it too, so finishing that part later JOINS the inverse that
        # is already there (one Redo for the whole step, never two halves).
        def _sid_ok(v):
            return isinstance(v, str) and re.fullmatch(r"[0-9a-f]{12}", v) is not None
        sid = w["sid"] if same and _sid_ok(w.get("sid")) else \
            (e["sid"] if isinstance(e, dict) and _sid_ok(e.get("sid")) else os.urandom(6).hex())
        _STEP["moved"] = {i["src"]: i["dst"] for i in prior if isinstance(i, dict) and i.get("state") == "done"}
        _STEP["trashed"] = {i["src"]: i["titem"] for i in prior
                            if isinstance(i, dict) and i.get("state") == "trashed" and isinstance(i.get("titem"), dict)}
        _STEP["wal"] = {"pid": os.getpid(), "list": src_list, "entry": e, "sid": sid, "items": list(prior)}
        try:
            _wal_save()
        except OSError as ex:
            _log_exc("files step note", ex)
        try:
            n, total = _plan(e)
        except (OSError, RecursionError):
            n, total = 1, 0
        prog = _Progress(total, max(1, n))
        prog.name = _first_name(e)           # the card names the first item from the start, never "…"
        _STEP["prog"] = prog
        prog.tick(0, force=True)
        try:
            done, failed, inv, rest = _undo_one(e)
        except RecursionError:
            done, failed, inv, rest = 0, ["That step cannot be undone"], None, None
        if inv:
            inv = _stamped(inv)
            inv["ts"] = int(time.time())
            inv["sid"] = sid
        if rest:
            rest["ts"] = e.get("ts", int(time.time())) if isinstance(e, dict) else int(time.time())
            if rest.get("t") in _JOINABLE:
                rest["sid"] = sid

        def commit(undo, redo):
            here = undo if src_list == "undo" else redo
            for i in range(len(here) - 1, -1, -1):     # this entry only (others may have been added meanwhile)
                if here[i] == e:
                    del here[i]
                    break
            there = redo if src_list == "undo" else undo
            j = next((i for i in range(len(there) - 1, -1, -1)
                      if isinstance(there[i], dict) and there[i].get("sid") == sid), None)
            if inv and j is None:
                there.append(inv)
            elif inv:        # the same step already has an inverse there (a resumed step, or the rest of a stopped one)
                there[j] = _join(there[j], inv)
            if rest:          # what failed for a reason that may pass stays on top: he can try again
                here.append(rest)
        committed = False
        try:
            _journal_edit(commit, redo_first=(src_list == "undo"),   # the inverse lands before the entry goes
                          between=lambda: _hook("commit-mid"))
            committed = True
            _hook("commit-done")
        except OSError as ex:
            _log_exc("files undo journal", ex)
        _STEP["wal"] = None
        if committed:
            try:
                STEP_WAL.unlink()
            except OSError:
                pass
        u, r = _jload(JOURNAL), _jload(REDO)
        err = failed[0] if failed else ""
        if rest and err:
            err += (" Nothing was lost. " + word + " is still there, so you can try again.")
        if not committed and not err:
            err = "The step was done, but the list of steps could not be saved."
        lab = e.get("label", "") if isinstance(e, dict) else ""
        out(dict(base, ok=not failed and done > 0 and committed, done=done, label=lab, retry=bool(rest),
                 cancelled=_CANCEL["flag"], error=err, left=len(u),
                 nextUndo=u[-1].get("label", "") if u and isinstance(u[-1], dict) else "",
                 nextRedo=r[-1].get("label", "") if r and isinstance(r[-1], dict) else ""))


def cmd_undo() -> None:
    _step("undo")


def cmd_redo() -> None:
    _step("redo")


def cmd_undolist() -> None:
    lk = None
    try:
        lk = _step_lock()                    # no step running: tidy up after one that was killed
        if lk is not None:
            _recover()
    except (OSError, ValueError, _Cancelled) as ex:
        _log_exc("files step recover", ex)
    finally:
        if lk is not None:
            lk.close()
    u, r = _jload(JOURNAL), _jload(REDO)
    out({"ok": True, "items": [i.get("label", "") for i in reversed(u)],
         "redo": [i.get("label", "") for i in reversed(r)]})


# ── quick preview (Space) ──────────────────────────────────────────────
PREVIEW_DIR = Path(os.environ.get("XDG_CACHE_HOME") or (HOME / ".cache")) / "nyxus-files/preview"
PREVIEW_TEXT_BYTES = 24 * 1024
PREVIEW_PX = 1400                                   # what Quick Look asks for (files/FiInfoView.qml)
PREVIEW_CACHE_BYTES = 256 * 1024 * 1024
_PREVIEW_NAME = re.compile(r"[0-9a-f]{32}\.png")


def _preview_argv(src: Path, dest: Path) -> list:
    """First frame, turned the right way up, no larger than Quick Look shows. The shell never opens the file itself:
    a damaged or hostile picture can only stop this helper."""
    return ["magick", "-limit", "memory", "512MiB", "-limit", "map", "1GiB",
            str(src) + "[0]", "-auto-orient",
            "-resize", f"{PREVIEW_PX}x{PREVIEW_PX}>", "-strip", "-define", "png:compression-level=2", "png:" + str(dest)]


def _preview_prune(keep: Path) -> None:
    """Every picture looked at leaves a copy here: the least recently made go once they are too much together."""
    rows = []
    try:
        with os.scandir(PREVIEW_DIR) as it:
            for e in it:
                if _PREVIEW_NAME.fullmatch(e.name) and e.is_file(follow_symlinks=False):
                    st = e.stat(follow_symlinks=False)
                    rows.append((st.st_mtime, st.st_size, e.path))
    except OSError:
        return
    total = sum(r[1] for r in rows)
    for _t, size, path in sorted(rows):
        if total <= PREVIEW_CACHE_BYTES:
            break
        if path == str(keep):
            continue
        try:
            os.unlink(path)
            total -= size
        except OSError:
            pass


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
    _preview_prune(dest)
    return str(dest)


def _render_cached_fn(src: Path, st, fn, tag: str) -> str:
    """Like _render_cached, for a renderer that is a function (dest png) -> bool."""
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True, mode=0o700)
    key = hashlib.md5(f"{tag}|{src}|{int(st.st_mtime)}|{st.st_size}".encode()).hexdigest()
    dest = PREVIEW_DIR / (key + ".png")
    if dest.exists():
        return str(dest)
    tmp = dest.with_name(f"{key}.{os.getpid()}.tmp.png")
    try:
        ok = fn(tmp)
    except Exception:  # noqa: BLE001
        ok = False
    if not ok or not tmp.exists():
        try:
            tmp.unlink()
        except OSError:
            pass
        return ""
    os.replace(tmp, dest)
    _preview_prune(dest)
    return str(dest)


def cmd_preview(raw: str) -> None:
    out(_preview_dict(raw))


def _preview_dict(raw: str) -> dict:
    p = Path(os.path.expanduser(raw))
    try:
        st = p.stat()
    except OSError as e:
        return {"ok": False, "kind": "none", "error": plain(e, p.name, "open"), "note": plain(e, p.name, "open")}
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
        png = _render_cached(p, st, lambda t: _preview_argv(p, t), f"img{PREVIEW_PX}")
        if not png:
            png = _render_cached_fn(p, st, lambda t: _decode_png(p, t, PREVIEW_PX), f"alt{PREVIEW_PX}")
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
            r["note"] = plain(e, p.name, "open")
        if head is not None:
            if b"\x00" in head[:4096]:
                r["note"] = "No preview for this kind of file"
            else:
                txt = head[:PREVIEW_TEXT_BYTES].decode("utf-8", errors="replace")
                r.update(kind="text", text=txt)
                if len(head) > PREVIEW_TEXT_BYTES:
                    r["note"] = "Showing the first 24 KiB"
    return r


# ═══ 2026-11-30 · app-files-1130 · the full file manager ═══════════════
AIO = Path(__file__).resolve().parent / "archive-io.py"     # the Archive app's helper (same tree)


def _valid_name(name: str) -> str:
    """'' if `name` can be a file name here, else why not (one sentence)."""
    if not name or not name.strip():
        return "A name cannot be empty."
    if "/" in name or "\x00" in name:
        return "A name cannot contain “/”."
    if name in (".", ".."):
        return "That name cannot be used."
    if len(name.encode("utf-8")) > 255:
        return "That name is too long."
    return ""


def cmd_renames(raw_json: str) -> None:
    """Batch rename: [[path, new name], ...]. Every pair is checked first (valid
    name, no two the same, nothing already there) and NOTHING is renamed unless all
    of them pass, so a batch never half-happens because of a clash. One undo step."""
    try:
        pairs = json.loads(raw_json or "[]")
    except ValueError:
        out({"ok": False, "error": "The rename list could not be read."})
        return
    plan, targets, problems = [], set(), []
    for item in pairs:
        if not isinstance(item, list) or len(item) != 2:
            continue
        src, new = Path(str(item[0])), str(item[1]).strip()
        if new == src.name:
            continue
        why = _valid_name(new)
        if why:
            problems.append(f"“{new}”: {why}")
            continue
        if not os.path.lexists(src):
            problems.append(f"“{src.name}” is gone.")
            continue
        dst = src.parent / new
        key = str(dst)
        if key in targets:
            problems.append(f"Two items would both be called “{new}”.")
            continue
        if os.path.lexists(dst) and not _same(src, dst):
            problems.append(f"“{new}” already exists.")
            continue
        targets.add(key)
        plan.append((src, dst))
    if problems:
        out({"ok": False, "error": problems[0] + (f" ({len(problems) - 1} more problem"
                                                  f"{'s' if len(problems) > 2 else ''})" if len(problems) > 1 else ""),
             "problems": problems[:20], "count": 0})
        return
    done = []
    for src, dst in plan:
        try:
            if os.path.lexists(dst) and not _same(src, dst):        # appeared meanwhile: stop, never overwrite
                raise FileExistsError(errno.EEXIST, "exists")
            os.rename(src, dst)
            done.append([str(src), str(dst)])
        except OSError as e:
            if done:
                journal_add({"t": "renames", "pairs": done}, f"Renamed {len(done)} items")
            out({"ok": False, "count": len(done), "error": plain(e, src.name)})
            return
    if done:
        journal_add({"t": "renames", "pairs": done},
                    f"Renamed {_short([Path(d[0]).name for d in done])}")
    out({"ok": True, "count": len(done), "paths": [d[1] for d in done],
         "message": "Nothing to rename" if not done else
         (f"Renamed “{Path(done[0][0]).name}”" if len(done) == 1 else f"Renamed {len(done)} items")})


def cmd_chmod(raw: str, octal: str) -> None:
    """Change permissions of your own file or folder (never someone else's). Undoable."""
    p = Path(raw)
    try:
        st = p.lstat()
        new = int(octal, 8)
    except (OSError, ValueError) as e:
        out({"ok": False, "error": plain(e, p.name)})
        return
    if stat.S_ISLNK(st.st_mode):
        out({"ok": False, "error": "A link has no permissions of its own; change the file it points to."})
        return
    if st.st_uid != os.getuid():
        out({"ok": False, "error": f"“{p.name}” belongs to someone else, so its permissions cannot be changed here."})
        return
    if new & ~0o7777:
        out({"ok": False, "error": "Those permissions are not valid."})
        return
    old = st.st_mode & 0o7777
    if old == new:
        out({"ok": True, "message": "Nothing changed", "mode": stat.filemode(st.st_mode), "octal": oct(old)[2:].zfill(4)})
        return
    try:
        os.chmod(p, new)
    except OSError as e:
        out({"ok": False, "error": plain(e, p.name)})
        return
    journal_add({"t": "chmod", "path": str(p), "old": oct(old)[2:], "new": oct(new)[2:]},
                f"Changed permissions of “{p.name}”")
    st2 = p.lstat()
    out({"ok": True, "mode": stat.filemode(st2.st_mode), "octal": oct(st2.st_mode & 0o7777)[2:].zfill(4),
         "message": f"Permissions of “{p.name}” changed"})


def _dims(p: Path) -> str:
    try:
        from PIL import Image  # noqa: PLC0415
        with Image.open(p) as im:
            return f"{im.width} × {im.height}"
    except Exception:  # noqa: BLE001
        pass
    try:
        r = subprocess.run(["magick", "identify", "-format", "%w × %h", str(p) + "[0]"],
                           capture_output=True, text=True, timeout=8)
        return r.stdout.strip() if r.returncode == 0 else ""
    except (OSError, subprocess.TimeoutExpired):
        return ""


def _duration(p: Path) -> str:
    secs = 0.0
    if p.suffix.lower() == ".wav":
        try:
            import wave  # noqa: PLC0415
            with wave.open(str(p)) as wf:
                secs = wf.getnframes() / float(wf.getframerate() or 1)
        except Exception:  # noqa: BLE001
            secs = 0.0
    if not secs and shutil.which("ffprobe"):
        try:
            r = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration",
                                "-of", "csv=p=0", str(p)], capture_output=True, text=True, timeout=8)
            secs = float((r.stdout or "0").strip() or 0)
        except (OSError, ValueError, subprocess.TimeoutExpired):
            secs = 0.0
    if not secs:
        return ""
    s = int(round(secs))
    return f"{s // 3600}:{s % 3600 // 60:02d}:{s % 60:02d}" if s >= 3600 else f"{s // 60}:{s % 60:02d}"


def _archive_peek(p: Path) -> dict:
    if not AIO.exists():
        return {}
    try:
        r = subprocess.run([sys.executable, "-I", str(AIO), "list", str(p)], capture_output=True,
                           text=True, timeout=12, stdin=subprocess.DEVNULL)
        j = json.loads((r.stdout or "").strip().splitlines()[-1])
    except (OSError, ValueError, IndexError, subprocess.TimeoutExpired):
        return {}
    if not j.get("ok", True) and j.get("password"):
        return {"locked": True}
    rows = j.get("entries") or []
    names = []
    for row in rows[:14]:
        if isinstance(row, dict):
            nm = row.get("name") or row.get("path") or ""
            names.append(nm + ("/" if row.get("dir") else ""))
    return {"members": names, "memberCount": j.get("count", len(rows))}


def cmd_info(raw: str) -> None:
    """Everything the preview pane shows for one item."""
    p = Path(raw)
    try:
        lst = p.lstat()
    except OSError as e:
        out({"ok": False, "error": plain(e, p.name)})
        return
    broken = stat.S_ISLNK(lst.st_mode) and not os.path.exists(p)
    st = lst if broken else p.stat()
    is_dir = stat.S_ISDIR(st.st_mode)
    kind = _kind(p.name, is_dir)
    fmt = lambda t: time.strftime("%Y-%m-%d %H:%M", time.localtime(t))  # noqa: E731
    try:
        owner = pwd.getpwuid(st.st_uid).pw_name
    except KeyError:
        owner = str(st.st_uid)
    r = {"ok": True, "path": raw, "name": p.name or raw, "dir": is_dir, "kind": kind,
         "where": str(p.parent).replace(str(HOME), "~", 1),
         "modified": fmt(st.st_mtime), "accessed": fmt(st.st_atime),
         "mode": stat.filemode(st.st_mode), "octal": oct(st.st_mode & 0o7777)[2:].zfill(4),
         "owner": owner, "link": os.readlink(p) if stat.S_ISLNK(lst.st_mode) else "", "broken": broken,
         "mime": "inode/directory" if is_dir else ("inode/symlink" if broken else _mime(raw)),
         "starred": os.path.abspath(raw) in set(_starred_load())}
    if is_dir:
        n = _dir_items(raw)
        r["items"] = n
        r["sizeText"] = ("1 item" if n == 1 else f"{n} items") if n >= 0 else ""
        use = _usage(raw)
        if use:
            r.update({"usedFrac": use["usedFrac"], "freeText": use["freeText"], "diskText": use["sizeText"]})
        out(r)
        return
    r["size"] = st.st_size
    r["sizeText"] = _fmt_size(st.st_size) + (f" ({st.st_size:,} bytes)" if st.st_size >= 1024 else "")
    if broken:
        out(r)
        return
    if kind == "image":
        r["dims"] = _dims(p)
    if kind in ("audio", "video"):
        r["duration"] = _duration(p)
    if kind == "video":
        try:
            t = _make_thumb(p, "video")
        except OSError:
            t = ""
        if t:
            r["previewKind"], r["src"] = "image", t
    if kind == "archive":
        r.update(_archive_peek(p))
    if "previewKind" not in r:
        pv = _preview_dict(raw)
        r["previewKind"] = pv.get("kind", "none")
        r["src"] = pv.get("src", "")
        r["text"] = (pv.get("text") or "")[:3000]
        r["note"] = pv.get("note", "")
    out(r)


def cmd_propsmulti(paths: list) -> None:
    """Properties of a selection: how many, how big (measured, max 3 s), what kinds."""
    total, files, dirs, partial = 0, 0, 0, False
    kinds: dict = {}
    deadline = time.monotonic() + 3.0
    for raw in paths:
        p = Path(raw)
        try:
            st = p.lstat()
        except OSError:
            continue
        if stat.S_ISDIR(st.st_mode):
            dirs += 1
            kinds["folder"] = kinds.get("folder", 0) + 1
            if not partial:
                for root, ds, fs in os.walk(p):
                    for f in fs:
                        try:
                            total += os.lstat(os.path.join(root, f)).st_size
                        except OSError:
                            pass
                    if time.monotonic() > deadline:
                        partial = True
                        break
        else:
            files += 1
            total += st.st_size
            k = _kind(p.name, False)
            kinds[k] = kinds.get(k, 0) + 1
    parents = sorted({str(Path(x).parent) for x in paths})
    out({"ok": True, "count": len(paths), "files": files, "folders": dirs,
         "sizeText": ("≥ " if partial else "") + _fmt_size(total), "size": total,
         "kinds": kinds, "where": parents[0].replace(str(HOME), "~", 1) if len(parents) == 1 else f"{len(parents)} folders"})


def cmd_checksum(raw: str, algo: str) -> None:
    algo = algo if algo in ("md5", "sha1", "sha256", "sha512") else "sha256"
    h = hashlib.new(algo)
    p = Path(raw)
    try:
        with open(p, "rb") as fh:
            for chunk in iter(lambda: fh.read(1 << 20), b""):
                h.update(chunk)
    except OSError as e:
        out({"ok": False, "error": plain(e, p.name)})
        return
    out({"ok": True, "algo": algo, "sum": h.hexdigest()})


def _templates_dir() -> Path:
    t = _xdg_user_dirs().get("XDG_TEMPLATES_DIR")
    return t if t is not None and t != HOME else HOME / "Templates"


def _templates() -> list:
    d = _templates_dir()
    try:
        return sorted([e.path for e in os.scandir(d) if e.is_file() and not e.name.startswith(".")],
                      key=lambda x: os.path.basename(x).lower())[:20]
    except OSError:
        return []


def cmd_templates() -> None:
    out({"ok": True, "dir": str(_templates_dir()),
         "templates": [{"path": t, "name": os.path.basename(t), "kind": _kind(os.path.basename(t), False)}
                       for t in _templates()]})


def cmd_newfrom(tpl: str, dest_dir: str) -> None:
    src, d = Path(tpl), Path(dest_dir)
    if not src.is_file():
        out({"ok": False, "error": "That template is not there any more."})
        return
    dst = _unique(d, src.name)
    try:
        fd = os.open(dst, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o666)   # claim the name: never overwrite
        with os.fdopen(fd, "wb") as fo, open(src, "rb") as fi:
            shutil.copyfileobj(fi, fo)
        shutil.copymode(src, dst)
    except OSError as e:
        out({"ok": False, "error": plain(e, dst.name)})
        return
    journal_add({"t": "create", "paths": [str(dst)]}, f"New “{dst.name}”")
    out({"ok": True, "path": str(dst)})


def cmd_link(paths: list) -> None:
    made, failed = [], []
    for raw in paths:
        p = Path(raw)
        stem, ext = (p.name, "")
        if not p.is_dir() and "." in p.name[1:]:
            stem, ext = p.name.rsplit(".", 1)
            ext = "." + ext
        dst = _unique(p.parent, f"{stem} (link){ext}")
        try:
            os.symlink(p.name, dst)          # relative: the link survives moving the pair together
            made.append(str(dst))
        except OSError as e:
            failed.append(plain(e, p.name))
    if made:
        journal_add({"t": "create", "paths": made}, f"Made {len(made)} link{'s' if len(made) != 1 else ''}")
    out({"ok": not failed, "count": len(made), "paths": made, "error": failed[0] if failed else "",
         "message": f"Link made: {os.path.basename(made[0])}" if len(made) == 1 else f"{len(made)} links made"})


_FMT_EXT = {"zip": ".zip", "tar.gz": ".tar.gz", "tar.xz": ".tar.xz", "tar.zst": ".tar.zst", "7z": ".7z"}


def cmd_formats() -> None:
    fm = ["zip", "tar.gz", "tar.xz", "tar.zst"] if _archive_tool() else []
    if shutil.which("7z") or shutil.which("7zz"):
        fm.append("7z")
    out({"ok": True, "formats": fm})


def _aio_multicreate() -> bool:
    """True when archive-io.py is the version with `create <dest> <fmt> <paths…>` (older ones lack it)."""
    try:
        return AIO.exists() and "create <dest> <fmt>" in AIO.read_text(errors="replace")
    except OSError:
        return False


def cmd_compress(fmt: str, name: str, paths: list) -> None:
    """One archive of everything given, next to the first item. Never overwrites
    (a free name is chosen); a failed archive is removed again. Undoable."""
    srcs = [Path(x) for x in paths if x and os.path.lexists(x)]
    if not srcs:
        out({"ok": False, "error": "Nothing to put in an archive."})
        return
    ext = _FMT_EXT.get(fmt)
    if not ext:
        out({"ok": False, "error": "That archive format is not available."})
        return
    parent = srcs[0].parent
    name = (name or "").strip()
    if name.lower().endswith(ext):
        name = name[:-len(ext)]
    if not name:
        name = srcs[0].name if len(srcs) == 1 else (parent.name + " files" if parent.name else "Archive")
        if len(srcs) == 1 and not srcs[0].is_dir() and "." in name[1:]:
            name = name.rsplit(".", 1)[0]
    why = _valid_name(name + ext)
    if why:
        out({"ok": False, "error": why})
        return
    if _aio_multicreate():
        # the Archive engine's multi-item verb: never overwrites (picks a free name), also makes 7z / tar.bz2
        j = _aio(["create", str(parent / name), fmt] + [str(s) for s in srcs])
        if not j.get("ok"):
            out({"ok": False, "error": j.get("error") or "The archive could not be made."})
            return
        parts = j.get("parts") or [j.get("path")]
        journal_add({"t": "create", "paths": [str(q) for q in parts]}, f"Compressed into “{Path(parts[0]).name}”")
        out({"ok": True, "path": parts[0], "count": j.get("count", len(srcs)),
             "message": j.get("message") or f"Archive made: {Path(parts[0]).name}"})
        return
    dest = _unique(parent, name + ext)
    if fmt == "7z":
        tool = shutil.which("7z") or shutil.which("7zz")
        if not tool:
            out({"ok": False, "error": "7z is not installed."})
            return
        argv = [tool, "a", "-y", "-bso0", "-bsp0", str(dest)] + [str(s) for s in srcs]
    else:
        tool = _archive_tool()
        if not tool:
            out({"ok": False, "error": "No archive tool is installed (bsdtar)."})
            return
        argv = [tool, "-a", "-cf", str(dest)]
        for sp in srcs:
            nm = sp.name if not sp.name.startswith("-") else "./" + sp.name
            argv += ["-C", str(sp.parent), nm]
    try:
        r = subprocess.run(argv, capture_output=True, text=True, timeout=3600, stdin=subprocess.DEVNULL)
        rc, err = r.returncode, r.stderr.lower()
    except subprocess.TimeoutExpired:
        rc, err = 1, "timeout"
    if rc != 0:
        _rm_made(dest)                    # only ever the file this call just created (name was free)
        msg = ("No permission to read one of the files, so no archive was made." if "permission denied" in err
               else "Not enough free space for the archive." if "no space" in err
               else "The archive could not be made.")
        out({"ok": False, "error": msg})
        return
    journal_add({"t": "create", "paths": [str(dest)]}, f"Compressed into “{dest.name}”")
    out({"ok": True, "path": str(dest), "count": len(srcs),
         "message": f"Archive made: {dest.name} ({len(srcs)} item{'s' if len(srcs) != 1 else ''})"})


def _aio(args: list, timeout: int = 3600) -> dict:
    try:
        r = subprocess.run([sys.executable, "-I", str(AIO)] + args, capture_output=True, text=True,
                           timeout=timeout, stdin=subprocess.DEVNULL)
        return json.loads((r.stdout or "").strip().splitlines()[-1])
    except (OSError, ValueError, IndexError, subprocess.TimeoutExpired):
        return {"ok": False, "error": "The Archive helper did not answer."}


def cmd_extract2(mode: str, policy: str, paths: list) -> None:
    """Extract through the Archive app's helper (archive-io.py), which never overwrites:
    'here' merges into the archive's folder with policy ask|both|skip (ask reports clashes,
    writes nothing), 'folder' unpacks into a new folder named after the archive. Files never
    passes 'replace' (archive-io's replace overwrites; Files only replaces via the Trash)."""
    if not AIO.exists():
        cmd_extract(mode, paths)            # the older bsdtar path (keeps existing files)
        return
    policy = policy if policy in ("ask", "both", "skip") else "ask"
    made, tally, failed = [], {"new": 0, "skipped": 0, "renamed": 0}, []
    for i, raw in enumerate(paths):
        a = Path(raw)
        if mode == "folder":
            j = _aio(["extract", str(a), "fresh"])
        else:
            j = _aio(["extract", str(a), "into", str(a.parent), policy])
        if j.get("clash"):
            out({"ok": False, "clash": True, "archive": str(a), "names": j.get("names", []),
                 "count": j.get("count", 0), "remaining": paths[i:], "done": made})
            return
        if j.get("password"):
            failed.append(f"“{a.name}” is locked with a password. Open it in Archive to enter it.")
            continue
        if not j.get("ok"):
            failed.append(j.get("error") or f"“{a.name}” could not be extracted.")
            continue
        for k in tally:
            tally[k] += int(j.get(k) or 0)
        if j.get("dest"):
            made.append(j["dest"])
    if mode == "folder" and made:
        journal_add({"t": "create", "paths": made}, f"Extracted into {_short([os.path.basename(m) for m in made])}")
    msg = f"Extracted {tally['new']} item{'s' if tally['new'] != 1 else ''}"
    if tally["renamed"]:
        msg += f"; {tally['renamed']} kept both (renamed)"
    if tally["skipped"]:
        msg += f"; {tally['skipped']} already there skipped"
    out({"ok": not failed, "made": made, "message": msg + ".", "error": failed[0] if failed else "",
         "password": any("password" in f for f in failed)})


def cmd_complete(text: str, cwd: str) -> None:
    t = os.path.expandvars(os.path.expanduser(text.strip()))
    if not t.startswith("/"):
        base = cwd if cwd and cwd.startswith("/") else str(HOME)
        t = os.path.join(base, t)
    d, pre = os.path.split(t)
    try:
        names = sorted([e.name + ("/" if e.is_dir() else "") for e in os.scandir(d or "/")
                        if e.name.lower().startswith(pre.lower()) and (pre.startswith(".") or not e.name.startswith("."))],
                       key=str.lower)[:40]
    except OSError:
        names = []
    common = os.path.commonprefix(names) if names else ""
    if len(names) > 1 and common.endswith("/"):
        common = common[:-1]
    shown = text.strip()
    head = shown[:len(shown) - len(pre)] if pre and shown.endswith(pre) else (shown if shown.endswith("/") else shown + "/")
    out({"ok": True, "dir": d, "matches": names, "completion": (head + common) if common else "",
         "unique": len(names) == 1})


PREFS = Path(os.environ.get("XDG_CONFIG_HOME") or (HOME / ".config")) / "nyxus/files-prefs.json"
_PREF_KEYS = {"viewMode": ("list", "grid", "columns"), "sortKey": ("name", "date", "size", "type"),
              "sortDesc": (True, False), "showHidden": (True, False), "zoom": (0, 1, 2, 3),
              "previewPane": (True, False), "foldersFirst": (True, False)}


_COL_KEYS = ("size", "kind", "date")


def _cols_ok(v) -> dict | None:
    """The list view's column layout: {size|kind|date: width 56..360, hide: [size|kind|date…]}. Anything
    else is dropped (a hand-edited prefs file can never give a column a silly width)."""
    if not isinstance(v, dict):
        return None
    c = {}
    for k in _COL_KEYS:
        x = v.get(k)
        if isinstance(x, int) and not isinstance(x, bool) and 56 <= x <= 360:
            c[k] = x
    h = v.get("hide")
    c["hide"] = sorted({k for k in h if k in _COL_KEYS}) if isinstance(h, list) else []
    return c


def _prefs_load() -> dict:
    j = _safe.read_json(PREFS, validate=_is_dict, look=True)[0] or {}
    cur = {k: v for k, v in j.items() if k in _PREF_KEYS and v in _PREF_KEYS[k]}
    c = _cols_ok(j.get("cols"))
    if c is not None:
        cur["cols"] = c
    return cur


def _is_dict(d) -> bool:
    return isinstance(d, dict)


def cmd_prefs(action: str, raw: str) -> None:
    cur = _prefs_load()
    if action == "set":
        try:
            j = json.loads(raw or "{}")
        except ValueError:
            j = {}
        for k, v in (j.items() if isinstance(j, dict) else []):
            if k in _PREF_KEYS and v in _PREF_KEYS[k]:
                cur[k] = v
            elif k == "cols" and _cols_ok(v) is not None:
                cur[k] = _cols_ok(v)
        err = _safe.write_json(PREFS, cur, indent=1, validate=_is_dict)
        if err:
            out({"ok": False, "error": err})
            return
    out({"ok": True, "prefs": cur})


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
        elif op == "xfer":
            cmd_xfer(arg, a[2] if len(a) > 2 else "", a[3] if len(a) > 3 else "{}", a[4:])
        elif op == "conflicts":
            cmd_conflicts(arg, a[2:])
        elif op == "delperm":
            cmd_delperm(rest)
        elif op == "archive":
            cmd_archive(rest)
        elif op == "copypath":
            cmd_copypath(rest)
        elif op == "extract":
            if len(a) > 2 and a[2] in ("ask", "both", "skip"):
                cmd_extract2(arg, a[2], a[3:])
            else:
                cmd_extract2(arg, "ask", a[2:])
        elif op == "extract-old":
            cmd_extract(arg, a[2:])
        elif op == "star":
            cmd_star(arg, a[2:])
        elif op == "redo":
            cmd_redo()
        elif op == "renames":
            cmd_renames(arg)
        elif op == "chmod":
            cmd_chmod(arg, a[2] if len(a) > 2 else "")
        elif op == "info":
            cmd_info(arg)
        elif op == "propsmulti":
            cmd_propsmulti(rest)
        elif op == "checksum":
            cmd_checksum(arg, a[2] if len(a) > 2 else "sha256")
        elif op == "templates":
            cmd_templates()
        elif op == "newfrom":
            cmd_newfrom(arg, a[2] if len(a) > 2 else "")
        elif op == "link":
            cmd_link(rest)
        elif op == "formats":
            cmd_formats()
        elif op == "compress":
            cmd_compress(arg, a[2] if len(a) > 2 else "", a[3:])
        elif op == "complete":
            cmd_complete(arg, a[2] if len(a) > 2 else "")
        elif op == "prefs":
            cmd_prefs(arg or "get", a[2] if len(a) > 2 else "")
        elif op == "samedev":
            cmd_samedev(arg, a[2:])
        elif op == "bookmark":
            cmd_bookmark(arg, a[2] if len(a) > 2 else "", a[3] if len(a) > 3 else "")
        elif op == "mount":
            cmd_mount(arg)
        elif op == "connect":
            cmd_connect(arg)
        elif op == "mimeset":
            cmd_mimeset(arg, a[2] if len(a) > 2 else "")
        elif op == "clipset":
            cmd_clipset(arg, a[2:])
        elif op == "clipget":
            cmd_clipget()
        elif op == "clipclear":
            cmd_clipclear()
        elif op == "pasteto":
            cmd_pasteto(arg)
        elif op == "thumbs":
            cmd_thumbs(rest)
        elif op == "props":
            cmd_props(arg)
        elif op == "apps":
            cmd_apps(arg, len(a) > 2 and a[2] == "all")
        elif op == "openwith":
            cmd_openwith(arg, a[2] if len(a) > 2 else "", len(a) > 3 and a[3] == "1")
        elif op == "unmount":
            cmd_unmount(arg, len(a) > 2 and a[2] == "1", a[3] if len(a) > 3 else "")
        elif op == "open":
            cmd_open(arg)
        elif op == "resolve":
            cmd_resolve(arg, a[2] if len(a) > 2 else "")
        elif op == "search":
            cmd_search(arg, len(a) > 2 and a[2] == "1", a[3] if len(a) > 3 else "", a[4] if len(a) > 4 else "")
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
    except Exception as e:  # noqa: BLE001 — the window shows a plain sentence
        nm = os.path.basename(arg.rstrip("/")) if op in ("mkdir", "touch", "rename", "props", "preview",
                                                        "list", "trash", "restore") and arg else ""
        out({"ok": False, "done": True, "error": plain(e, nm)})


if __name__ == "__main__":
    main()
