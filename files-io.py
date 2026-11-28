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

2026-11-27 (fix-files): xfer <copy|move> <dest> <policy json> <path>... (Replace/Skip/Keep
both, SIGTERM = clean cancel) / conflicts <dest> <path>... / delperm <path>... (no undo; the
window asks first) / archive, copypath, extract <here|folder> on the WHOLE selection /
bookmark add|remove|rename / mount <dev|uri> / mimeset <app> <path> / apps <path> [all] /
openwith <app> <path> [always 1] / unmount <path|uri> [removable 1]. Trash now covers other
drives ($topdir/.Trash-uid). Every error is one plain sentence naming the file.
"""
from __future__ import annotations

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

warnings.filterwarnings("ignore")      # gi deprecation chatter must not reach the window
HOME = Path.home()
DATA_HOME = Path(os.environ.get("XDG_DATA_HOME") or (HOME / ".local/share"))
TRASH_FILES = DATA_HOME / "Trash/files"
TRASH_INFO = DATA_HOME / "Trash/info"
THUMB_DIR = Path(os.environ.get("XDG_CACHE_HOME") or (HOME / ".cache")) / "thumbnails/normal"
THUMB_PX = 128
THUMB_MAX_BYTES = 80 * 1024 * 1024
DISCOVERED_CAP = 6
# Test hook: a file in /proc/mounts format (a stand-in mount table). Unset = the real one.
SLOW_TEST = float(os.environ.get("NYXUS_FILES_SLOW") or 0)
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


def out(obj) -> None:
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()


def plain(e, name: str = "") -> str:
    """One short sentence for a failure, naming the file. Never Python text
    ("[Errno 13] ...") and never a path dump."""
    who = f"“{name}”" if name else "That"
    en = getattr(e, "errno", None)
    msg = str(getattr(e, "message", None) or e)
    low = msg.lower()
    if en in (errno.EACCES, errno.EPERM) or "permission denied" in low or "operation not permitted" in low:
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
                rows.append({"label": os.path.basename(mp) or mp, "path": mp,
                             "kind": "drive", "fs": parts[2], "state": "mounted",
                             "removable": bool(b.get("removable")), "dev": parts[0]})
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
    for entry in rest[:DISCOVERED_CAP]:
        rows.append({"label": entry.name, "path": str(entry), "kind": "folder"})
    rows.append({"label": "Trash", "path": "trash:///", "kind": "trash"})
    rows.append({"label": "Root", "path": "/", "kind": "root"})
    # Bookmarks that the places list already shows are not repeated.
    skip = set(seen)
    devs = _mounts()
    return {"places": rows, "devices": [d for d in devs if d["kind"] != "network"],
            "network": [d for d in devs if d["kind"] == "network"],
            "bookmarks": _bookmarks(skip)}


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
        return {"ok": False, "error": plain(e, path.name or str(path)), "path": str(path), "entries": [],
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


def _trash_roots() -> list:
    """[(files dir, info dir, topdir or None)] — the home Trash first."""
    roots = [(TRASH_FILES, TRASH_INFO, None)]
    uid = str(os.getuid())
    for top in _mount_tops():
        t = Path(top)
        cands = [t / (".Trash-" + uid)]
        shared = t / ".Trash"
        try:
            st = os.lstat(shared)
            if stat.S_ISDIR(st.st_mode) and (st.st_mode & stat.S_ISVTX):
                cands.append(shared / uid)
        except OSError:
            pass
        for d in cands:
            if (d / "files").is_dir():
                roots.append((d / "files", d / "info", t))
    return roots


def _root_for(p: Path):
    try:
        par = p.parent.resolve()
    except OSError:
        return None
    for files, info, top in _trash_roots():
        try:
            if par == files.resolve():
                return (files, info, top)
        except OSError:
            continue
    return None


def _trashinfo(name: str, info_dir: Path = None, top: Path = None) -> dict:
    info = (info_dir or TRASH_INFO) / (name + ".trashinfo")
    res = {"orig": "", "deleted": ""}
    try:
        for line in info.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith("Path="):
                raw = urllib.parse.unquote(line[5:].strip())
                # Relative paths are relative to the trash's top dir.
                if raw.startswith("/"):
                    res["orig"] = raw
                elif top is not None:
                    res["orig"] = str(top / raw)
                else:
                    res["orig"] = str(DATA_HOME.parent / raw)
            elif line.startswith("DeletionDate="):
                res["deleted"] = line.split("=", 1)[1].strip().replace("T", " ")[:16]
    except OSError:
        pass
    return res


def _list_trash() -> dict:
    entries = []
    for files, info, top in _trash_roots():
        if not files.is_dir():
            continue
        try:
            for ent in os.scandir(files):
                try:
                    st = ent.stat(follow_symlinks=False)
                    is_dir = stat.S_ISDIR(st.st_mode)
                except OSError:
                    continue
                r = _rec(Path(files) / ent.name, ent.name, st, is_dir)
                ti = _trashinfo(ent.name, info, top)
                r["orig"] = ti["orig"]
                r["trashed"] = True
                r["drive"] = str(top) if top else ""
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
    try:
        p.mkdir(parents=False, exist_ok=False)
    except OSError as e:
        out({"ok": False, "error": plain(e, p.name)})
        return
    out({"ok": True, "path": str(p)})


def cmd_touch(raw: str) -> None:
    p = Path(os.path.expanduser(raw))
    try:
        fd = os.open(p, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o644)
    except OSError as e:
        out({"ok": False, "error": plain(e, p.name)})
        return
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


def cmd_restore(paths: list[str]) -> None:
    back, failed = 0, []
    for raw in paths:
        p = Path(raw)
        root = _root_for(p)
        if root is None:
            failed.append(f"“{p.name}” is not in the Trash.")
            continue
        files, info, top = root
        ti = _trashinfo(p.name, info, top)
        if not ti["orig"]:
            failed.append(f"“{p.name}” has no recorded original place, so it cannot be put back.")
            continue
        dest = Path(ti["orig"])
        try:
            dest.parent.mkdir(parents=True, exist_ok=True)
            if os.path.lexists(dest):
                dest = _unique(dest.parent, dest.name)
            shutil.move(str(p), str(dest))
            try:
                (info / (p.name + ".trashinfo")).unlink()
            except OSError:
                pass
            back += 1
        except OSError as e:
            failed.append(plain(e, p.name))
    out({"ok": not failed, "count": back, "error": failed[0] if failed else ""})


def cmd_emptytrash() -> None:
    gone, failed = 0, []
    for files, info, top in _trash_roots():
        for d in (files, info):
            if not d.is_dir():
                continue
            for ent in list(os.scandir(d)):
                try:
                    if ent.is_dir(follow_symlinks=False):
                        shutil.rmtree(ent.path)
                    else:
                        os.unlink(ent.path)
                    if d == files:
                        gone += 1
                except OSError as e:
                    failed.append(plain(e, ent.name))
        try:
            (files.parent / "directorysizes").unlink()
        except OSError:
            pass
    out({"ok": not failed, "count": gone, "error": failed[0] if failed else ""})


def _forbidden_delete(p: Path) -> bool:
    try:
        rp = p.parent.resolve() / p.name
    except OSError:
        return True
    return (not p.is_absolute() or str(rp) in ("/", str(HOME), str(HOME.resolve()))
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
        root = _root_for(p)
        try:
            if p.is_dir() and not p.is_symlink():
                shutil.rmtree(p)
            else:
                os.unlink(p)
            if root is not None:
                try:
                    (root[1] / (p.name + ".trashinfo")).unlink()
                except OSError:
                    pass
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

    def tick(self, cur: int, force: bool = False):
        now = time.monotonic()
        if force or now - self.last > 0.15:
            self.last = now
            out({"progress": min(1.0, (self.base + cur) / self.total),
                 "index": self.index, "count": self.count})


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


def _copy_tree(src: Path, dst: Path, prog: _Progress) -> None:
    G = gio()
    flags = G.FileCopyFlags.NOFOLLOW_SYMLINKS | G.FileCopyFlags.ALL_METADATA
    _check_cancel()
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

    def tick(cur, tot, *_):
        prog.tick(cur)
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


def cmd_conflicts(dest_raw: str, paths: list[str]) -> None:
    """Names that already exist in the destination (so the window can ask
    Replace / Skip / Keep both). Copying a file into its own folder is not a clash:
    that always makes "name (2)"."""
    dest_dir = Path(dest_raw)
    clashes = []
    for raw in paths:
        src = Path(raw)
        dst = dest_dir / src.name
        if os.path.lexists(dst) and not _same(src, dst):
            clashes.append({"name": src.name, "dir": dst.is_dir() and not dst.is_symlink(),
                            "src": str(src)})
    out({"ok": True, "clashes": clashes})


def _rm_made(dst: Path) -> bool:
    """Remove something THIS run created (a half-written copy). Returns True if removed."""
    try:
        if not os.path.lexists(dst):
            return False
        if dst.is_dir() and not dst.is_symlink():
            shutil.rmtree(dst)
        else:
            os.unlink(dst)
        return True
    except OSError:
        return False


def cmd_xfer(op: str, dest_raw: str, policy_raw: str, paths: list[str]) -> None:
    """Copy / move with a per-name policy {name: replace|skip|both}. Default is
    keep both ("name (2)"). Replace first moves the old item to the Trash, so
    nothing is lost. SIGTERM stops cleanly: the item being written is removed
    again, finished items stay, and the last line says which is which."""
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
    cancelled = False
    done_names = []
    for i, src in enumerate(srcs):
        prog.index = i + 1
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
                n_ok, n_bad, _u = _trash_core([str(want)])
                if n_bad or os.path.lexists(want):
                    failed.append(f"The old “{src.name}” could not be moved to the Trash, so it was not replaced.")
                    continue
                replaced.append(src.name)
                dst = want
            else:
                dst = _unique(dest_dir, src.name)
            created = True
            if op == "move":
                try:
                    G.File.new_for_path(str(src)).move(
                        G.File.new_for_path(str(dst)),
                        G.FileCopyFlags.NOFOLLOW_SYMLINKS | G.FileCopyFlags.NO_FALLBACK_FOR_MOVE
                        | G.FileCopyFlags.ALL_METADATA, None, None, None)
                    prog.base += _tree_size(dst)
                except _Cancelled:
                    raise
                except Exception:
                    # Different filesystem: copy, then remove the original
                    # only once the copy finished without an error.
                    _copy_tree(src, dst, prog)
                    try:
                        if src.is_dir() and not src.is_symlink():
                            shutil.rmtree(src)
                        else:
                            os.unlink(src)
                    except OSError as e2:
                        failed.append(plain(e2, src.name) + " The copy was made; the original is still there.")
            else:
                _copy_tree(src, dst, prog)
            made.append(str(dst))
            done_names.append(src.name)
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
            failed.append(plain(e, src.name))
        prog.tick(0, force=True)
    if moved:
        journal_add({"t": "move", "pairs": moved,
                     "label": f"Moved {_short([os.path.basename(m[1]) for m in moved])}"})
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
    if replaced and not cancelled and not failed:
        bits.append(f"Replaced {len(replaced)}; the old {'one is' if len(replaced) == 1 else 'ones are'} in the Trash.")
    elif replaced:
        bits.append("The old version of what was replaced is in the Trash.")
    out({"ok": not failed and not cancelled, "done": True, "op": op, "made": made,
         "cancelled": cancelled, "skipped": skipped, "replaced": replaced, "removed": removed,
         "error": failed[0] if failed else "", "failed": len(failed),
         "summary": " ".join(bits)})


def cmd_transfer(op: str, dest_raw: str, paths: list[str]) -> None:
    cmd_xfer(op, dest_raw, "{}", paths)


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
    else:
        argv = ["magick", str(src) + "[0]", "-auto-orient", "-thumbnail",
                f"{THUMB_PX}x{THUMB_PX}>", "-set", "Thumb::URI", uri,
                "-set", "Thumb::MTime", str(int(st.st_mtime)), "png:" + str(tmp)]
    try:
        r = subprocess.run(argv, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        r = None
    if (r is None or r.returncode != 0 or not tmp.exists()) and kind != "video":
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


def cmd_unmount(raw: str, removable: bool = False) -> None:
    r = subprocess.run(["gio", "mount", "-u", raw], capture_output=True, text=True)
    err = r.stderr.strip()
    if r.returncode != 0:
        low = err.lower()
        if "busy" in low or "in use" in low:
            err = "It is still in use. Close what is open on it, then try again."
        else:
            err = "It could not be unmounted."
    out({"ok": r.returncode == 0, "error": err, "removable": removable,
         "message": ("Unmounted. Safe to remove." if removable else "Unmounted.") if r.returncode == 0 else ""})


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
            err = "This disk needs administrator permission to open, so it was not mounted."
        elif "already mounted" in low:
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


def _uri_path(uri: str) -> str:
    try:
        return gio().File.new_for_uri(uri).get_path() or ""
    except Exception:  # noqa: BLE001
        return ""


OPEN_IMAGE_VIEWER = "nyxus-viewer"


def cmd_open(raw: str) -> None:
    """Open with the system default. A picture goes to the Nyxus Viewer, which
    loads the other pictures in the same folder so the arrow keys step through them."""
    ext = raw.rsplit(".", 1)[-1].lower() if "." in os.path.basename(raw) else ""
    if _EXT_KIND.get(ext) == "image" and os.path.isfile(raw) and shutil.which(OPEN_IMAGE_VIEWER):
        subprocess.Popen([OPEN_IMAGE_VIEWER, raw], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
        out({"ok": True, "viewer": True})
        return
    # Through nyxus-open when it is there, so Start's RECENT lists what Files opened
    # (it registers the path, then runs xdg-open itself). Without it: xdg-open, as before.
    helper = os.path.expanduser("~/.local/bin/nyxus-open")
    opener = [helper, raw] if os.access(helper, os.X_OK) else ["xdg-open", raw]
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


def cmd_bookmark(action: str, path: str, label: str = "") -> None:
    path = os.path.normpath(path) if path else ""
    files = _bm_files()
    changed = 0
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
            if not png:
                png = _render_cached_fn(p, st, lambda t: _decode_png(p, t, 1200), "img2")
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
            cmd_extract(arg, a[2:])
        elif op == "bookmark":
            cmd_bookmark(arg, a[2] if len(a) > 2 else "", a[3] if len(a) > 3 else "")
        elif op == "mount":
            cmd_mount(arg)
        elif op == "mimeset":
            cmd_mimeset(arg, a[2] if len(a) > 2 else "")
        elif op == "clipset":
            cmd_clipset(arg, a[2:])
        elif op == "clipget":
            cmd_clipget()
        elif op == "thumbs":
            cmd_thumbs(rest)
        elif op == "props":
            cmd_props(arg)
        elif op == "apps":
            cmd_apps(arg, len(a) > 2 and a[2] == "all")
        elif op == "openwith":
            cmd_openwith(arg, a[2] if len(a) > 2 else "", len(a) > 3 and a[3] == "1")
        elif op == "unmount":
            cmd_unmount(arg, len(a) > 2 and a[2] == "1")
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
    except Exception as e:  # noqa: BLE001 — the window shows a plain sentence
        nm = os.path.basename(arg.rstrip("/")) if op in ("mkdir", "touch", "rename", "props", "preview",
                                                        "list", "trash", "restore") and arg else ""
        out({"ok": False, "done": True, "error": plain(e, nm)})


if __name__ == "__main__":
    main()
