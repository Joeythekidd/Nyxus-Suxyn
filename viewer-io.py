#!/usr/bin/env python3
"""Folder listing + memory for Viewer.qml. Same job as GTK nyxus_viewer.py."""
from __future__ import annotations

import hashlib
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.parse
from pathlib import Path

# Qt can draw these itself. Everything else in EXTS is converted on the fly
# into a cached picture (see cmd_prep) because the Qt image-format plugins for
# them are not installed.
NATIVE = {".png", ".jpg", ".jpeg", ".gif", ".bmp", ".svg", ".ico"}
CONVERT = {".webp", ".tif", ".tiff", ".avif", ".heif", ".heic", ".jxl"}
EXTS = NATIVE | CONVERT
CONFIG = Path.home() / ".config/nyxus/viewer.json"
DATA_HOME = Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local/share"))
TRASH_FILES = DATA_HOME / "Trash/files"
TRASH_INFO = DATA_HOME / "Trash/info"
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache")) / "nyxus" / "viewer"
MAX_EDGE = 8000          # converted pictures are never larger than this (memory)
SLIDESHOW_CHOICES = (2, 4, 8, 15, 30)


def _cfg() -> dict:
    cfg = {
        "info_visible": False,
        "strip_visible": True,
        "zoom_mode": "fit",
        "slideshow_seconds": 4,
        "last_file": "",
        "rotations": {},
    }
    try:
        raw = json.loads(CONFIG.read_text())
    except (OSError, json.JSONDecodeError, TypeError, ValueError):
        return cfg
    if not isinstance(raw, dict):
        return cfg
    if isinstance(raw.get("info_visible"), bool):
        cfg["info_visible"] = raw["info_visible"]
    if isinstance(raw.get("strip_visible"), bool):
        cfg["strip_visible"] = raw["strip_visible"]
    if raw.get("zoom_mode") in ("fit", "actual"):
        cfg["zoom_mode"] = raw["zoom_mode"]
    try:
        cfg["slideshow_seconds"] = min(
            SLIDESHOW_CHOICES, key=lambda c: abs(c - int(raw.get("slideshow_seconds"))))
    except (TypeError, ValueError):
        pass
    if isinstance(raw.get("last_file"), str):
        cfg["last_file"] = raw["last_file"]
    rots = raw.get("rotations")
    if isinstance(rots, dict):
        cfg["rotations"] = {
            str(k): int(v) for k, v in rots.items()
            if isinstance(v, int) and not isinstance(v, bool) and int(v) in (90, 180, 270)
        }
    return cfg


def _save(cfg: dict) -> None:
    try:
        CONFIG.parent.mkdir(parents=True, exist_ok=True)
        tmp = CONFIG.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(cfg, indent=2) + "\n")
        os.replace(tmp, CONFIG)
    except OSError:
        pass


def _list(folder: Path) -> list[str]:
    """Pictures of a folder in the order Files shows them (name, case-blind,
    hidden files left out)."""
    try:
        names = [p for p in folder.iterdir()
                 if not p.name.startswith(".") and p.is_file() and p.suffix.lower() in EXTS]
    except OSError:
        return []
    names.sort(key=lambda p: (p.name.lower(), p.name))
    return [str(p) for p in names]


def cmd_open(path: str) -> None:
    p = Path(path).expanduser()
    cfg = _cfg()
    if p.is_dir():
        files = _list(p)
        idx = 0
        current = files[0] if files else ""
    elif p.is_file():
        parent = p.resolve().parent
        files = _list(parent)
        current = str(parent / p.resolve().name)
        if current not in files:
            # opened a file whose type is not on our list: still show it
            files = sorted(files + [current], key=lambda q: (os.path.basename(q).lower(), q))
        idx = files.index(current)
    else:
        json.dump({"ok": False, "error": "That picture is not there any more.", "files": []}, sys.stdout)
        return
    if current:
        cfg["last_file"] = current
        _save(cfg)
    json.dump({
        "ok": True,
        "files": files,
        "index": idx,
        "current": current,
        "folder": str((p if p.is_dir() else p.parent).resolve()),
        "strip": cfg["strip_visible"],
        "info": cfg["info_visible"],
        "zoom": cfg["zoom_mode"],
        "interval": cfg["slideshow_seconds"],
        "rot": (cfg["rotations"] or {}).get(current, 0),
    }, sys.stdout)


def cmd_last() -> None:
    cfg = _cfg()
    last = cfg.get("last_file") or ""
    if last and Path(last).is_file():
        cmd_open(last)
        return
    json.dump({
        "ok": True, "files": [], "index": 0, "current": "",
        "folder": "", "strip": cfg["strip_visible"], "info": cfg["info_visible"],
        "zoom": cfg["zoom_mode"], "interval": cfg["slideshow_seconds"], "rot": 0,
    }, sys.stdout)


def cmd_save(path: str, strip: str, info: str, zoom: str, interval: str, rot: str) -> None:
    cfg = _cfg()
    if path:
        cfg["last_file"] = path
        try:
            r = int(rot)
            if r in (90, 180, 270):
                rots = dict(cfg.get("rotations") or {})
                rots[path] = r
                if len(rots) > 200:
                    rots = dict(list(rots.items())[-200:])
                cfg["rotations"] = rots
            elif r == 0:
                rots = dict(cfg.get("rotations") or {})
                rots.pop(path, None)
                cfg["rotations"] = rots
        except ValueError:
            pass
    cfg["strip_visible"] = strip == "1"
    cfg["info_visible"] = info == "1"
    if zoom in ("fit", "actual"):
        cfg["zoom_mode"] = zoom
    try:
        cfg["slideshow_seconds"] = min(SLIDESHOW_CHOICES, key=lambda c: abs(c - int(interval)))
    except ValueError:
        pass
    _save(cfg)
    json.dump({"ok": True}, sys.stdout)


def _run(cmd, timeout=30):
    """Run a helper with no keyboard, so nothing can sit waiting for input."""
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout,
                           stdin=subprocess.DEVNULL)
        return r.returncode, r.stdout or "", r.stderr or ""
    except subprocess.TimeoutExpired:
        return 124, "", "timed out"
    except Exception as e:  # noqa: BLE001
        return 1, "", str(e)


_EXIF_KEYS = ("Make", "Model", "DateTimeOriginal", "DateTime", "LensModel",
              "FNumber", "ExposureTime", "ISOSpeedRatings", "FocalLength", "Software")


def _identify(p: Path) -> tuple[int, int, dict]:
    """Size + EXIF through ImageMagick (reads HEIC/AVIF/WebP/TIFF)."""
    magick = shutil.which("magick")
    if not magick:
        return 0, 0, {}
    keys = ("Make", "Model", "DateTimeOriginal", "DateTime", "LensModel",
            "FNumber", "ExposureTime", "PhotographicSensitivity", "FocalLength", "Software")
    fmt = "%w\x1f%h\x1f" + "\x1f".join("%[EXIF:" + k + "]" for k in keys)
    rc, out, _ = _run([magick, "identify", "-format", fmt, str(p) + "[0]"], timeout=20)
    if rc != 0 or not out:
        return 0, 0, {}
    parts = out.split("\x1f")
    try:
        w, h = int(parts[0]), int(parts[1])
    except (ValueError, IndexError):
        return 0, 0, {}
    exif = {}
    for k, v in zip(_EXIF_KEYS, parts[2:]):
        v = v.strip()
        if v and not v.startswith("unknown"):
            exif[k] = v
    return w, h, exif


def cmd_stat(path: str) -> None:
    p = Path(path).expanduser()
    if not p.is_file():
        json.dump({"ok": False}, sys.stdout)
        return
    st = p.stat()
    exif: dict = {}
    width = height = 0
    try:
        from PIL import Image, ExifTags
        with Image.open(p) as im:
            width, height = im.size
            raw = im.getexif()
            if raw:
                tags = {ExifTags.TAGS.get(k, str(k)): v for k, v in raw.items()}
                try:   # the camera details live in the Exif sub-block
                    for k, v in raw.get_ifd(0x8769).items():
                        tags.setdefault(ExifTags.TAGS.get(k, str(k)), v)
                except Exception:  # noqa: BLE001
                    pass
                for key in _EXIF_KEYS:
                    if key in tags and tags[key] not in (None, ""):
                        exif[key] = str(tags[key])
    except Exception:  # noqa: BLE001
        pass
    if not width or p.suffix.lower() in CONVERT:
        w, h, ex = _identify(p)
        width, height = width or w, height or h
        for k, v in ex.items():
            exif.setdefault(k, v)
    json.dump({
        "ok": True,
        "name": p.name,
        "path": str(p.resolve()),
        "bytes": st.st_size,
        "mtime": int(st.st_mtime),
        "ext": p.suffix.lower(),
        "width": width,
        "height": height,
        "exif": exif,
        "rot": (_cfg().get("rotations") or {}).get(str(p.resolve()), (_cfg().get("rotations") or {}).get(str(p), 0)),
    }, sys.stdout)


def _cache_key(p: Path, tag: str = "") -> str:
    st = p.stat()
    return hashlib.sha1(f"{p.resolve()}::{st.st_mtime_ns}::{st.st_size}::{tag}".encode()).hexdigest()[:24]


def _convert(p: Path, out: Path, thumb: int = 0) -> str:
    """Make `out` (jpg/png by its suffix) from `p`. Returns "" or a plain
    sentence saying why not. Writes only into the cache folder; never touches
    the original."""
    CACHE.mkdir(parents=True, exist_ok=True)
    tmp = out.with_name(out.stem + ".part" + out.suffix)
    ext = p.suffix.lower()
    err = ""
    done = False
    if not thumb and ext in (".heic", ".heif") and shutil.which("heif-dec") and out.suffix == ".jpg":
        rc, _o, e = _run(["heif-dec", "-q", "92", str(p), str(tmp)], timeout=90)
        # a multi-picture file is written as name-1.jpg, name-2.jpg ...
        extras = sorted(tmp.parent.glob(tmp.stem + "-*" + tmp.suffix))
        first = tmp if tmp.is_file() else (extras[0] if extras else None)
        if rc == 0 and first is not None and first.is_file():
            if first != tmp:
                os.replace(first, tmp)
            for extra in tmp.parent.glob(tmp.stem + "-*" + tmp.suffix):
                try:
                    extra.unlink()          # our own half-made scratch files
                except OSError:
                    pass
            done = True
        else:
            err = e
    if not done:
        magick = shutil.which("magick")
        if not magick:
            return "No picture converter is installed, so this kind of picture cannot be shown."
        edge = thumb or MAX_EDGE
        cmd = [magick, str(p) + "[0]", "-auto-orient",
               "-thumbnail" if thumb else "-resize", "%dx%d>" % (edge, edge)]
        if out.suffix == ".jpg":
            cmd += ["-background", "white", "-alpha", "remove", "-alpha", "off",
                    "-quality", "80" if thumb else "92"]
        cmd += [str(tmp)]
        rc, _o, e = _run(cmd, timeout=120)
        if rc != 0 or not tmp.is_file():
            err = e or err
            try:
                tmp.unlink()
            except OSError:
                pass
            if rc == 124:
                return "This picture took too long to convert."
            if "no decode delegate" in err.lower():
                return "This kind of picture is not supported here."
            return "This picture could not be opened. The file may be damaged."
    os.replace(tmp, out)
    return ""


def cmd_prep(path: str) -> None:
    """Give the Viewer something Qt can draw: the original when Qt can read
    it, otherwise a cached copy (keyed by path + mtime + size)."""
    p = Path(path).expanduser()
    if not p.is_file():
        json.dump({"ok": False, "path": path, "error": "That picture is not there any more."}, sys.stdout)
        return
    ext = p.suffix.lower()
    if ext not in CONVERT:
        json.dump({"ok": True, "path": path, "src": str(p), "converted": False}, sys.stdout)
        return
    out = CACHE / (_cache_key(p) + (".jpg" if ext in (".heic", ".heif") else ".png"))
    if out.is_file() and out.stat().st_size > 0:
        json.dump({"ok": True, "path": path, "src": str(out), "converted": True, "cached": True}, sys.stdout)
        return
    msg = _convert(p, out)
    if msg:
        json.dump({"ok": False, "path": path, "error": msg}, sys.stdout)
    else:
        json.dump({"ok": True, "path": path, "src": str(out), "converted": True}, sys.stdout)


def cmd_thumbs(paths: list[str]) -> None:
    """Small cached previews for the filmstrip (only for types Qt cannot read).
    One JSON line per picture, as each is ready."""
    for raw in paths:
        p = Path(raw)
        try:
            if p.suffix.lower() not in CONVERT or not p.is_file():
                continue
            out = CACHE / (_cache_key(p, "t") + ".jpg")
            if not (out.is_file() and out.stat().st_size > 0):
                if _convert(p, out, thumb=160):
                    continue
            print(json.dumps({"path": raw, "thumb": str(out)}), flush=True)
        except OSError:
            continue


_PICK_TYPES = "png jpg jpeg webp gif bmp svg tif tiff heic heif avif jxl ico"


def cmd_pick() -> None:
    out = ""
    try:
        pats = " ".join(f"*.{e} *.{e.upper()}" for e in _PICK_TYPES.split())
        r = subprocess.run(
            ["zenity", "--file-selection", "--title=Open a picture",
             "--file-filter=Pictures | " + pats],
            capture_output=True, text=True, timeout=300, stdin=subprocess.DEVNULL,
        )
        out = r.stdout or ""
    except Exception:  # noqa: BLE001
        pass
    path = out.strip()
    if path and Path(path).exists():
        cmd_open(path)
    else:
        json.dump({"ok": False, "files": [], "current": ""}, sys.stdout)


# Trash: the freedesktop routine Files uses (copied from files-io.py so the
# Viewer never depends on that file). Never overwrites a trashed file, always
# writes the .trashinfo that "Put Back" needs.
def _home_trash(p: Path) -> bool:
    """Trash `p` into the home trash when it is on the same filesystem (a
    rename). False when it is not: the caller then asks `gio trash`, which
    knows the per-drive rules."""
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
            # the .trashinfo is claimed first, with O_EXCL: the spec's lock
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
    return True


def _plain_oserror(e: OSError) -> str:
    import errno
    if e.errno in (errno.EACCES, errno.EPERM):
        return "You do not have permission to move this picture to the Trash."
    if e.errno == errno.EROFS:
        return "This picture is on a read-only drive, so it cannot be moved to the Trash."
    if e.errno == errno.ENOSPC:
        return "There is no room left to move this picture to the Trash."
    return "This picture could not be moved to the Trash."


def cmd_trash(path: str) -> None:
    p = Path(path).expanduser()
    if not p.is_file():
        json.dump({"ok": False, "error": "That picture is not there any more."}, sys.stdout)
        return
    folder = p.parent
    ok, error = False, ""
    try:
        ok = _home_trash(p)
        if not ok:      # another drive, or no home Trash: let gio decide
            rc, _o, err = _run(["gio", "trash", "--", str(p)], timeout=20)
            ok = rc == 0
            if not ok:
                error = "This picture could not be moved to the Trash."
                if "permission" in err.lower():
                    error = "You do not have permission to move this picture to the Trash."
    except OSError as e:
        error = _plain_oserror(e)
    json.dump({"ok": ok, "error": error, "files": _list(folder), "folder": str(folder)}, sys.stdout)


def cmd_copy(path: str) -> None:
    """Put the picture itself on the clipboard (image data), so it pastes into
    a chat or a document."""
    p = Path(path).expanduser()
    if not p.is_file():
        json.dump({"ok": False, "error": "That picture is not there any more."}, sys.stdout)
        return
    if not shutil.which("wl-copy"):
        json.dump({"ok": False, "error": "Copying needs wl-clipboard, which is not installed."}, sys.stdout)
        return
    ext = p.suffix.lower()
    src = p
    mime = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg",
            ".gif": "image/gif"}.get(ext, "")
    if not mime:
        out = CACHE / (_cache_key(p, "c") + ".png")
        if not out.is_file():
            msg = _convert(p, out)
            if msg:
                json.dump({"ok": False, "error": msg}, sys.stdout)
                return
        src, mime = out, "image/png"
    try:
        with open(src, "rb") as fh:
            r = subprocess.run(["wl-copy", "-t", mime], stdin=fh, stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL, timeout=15)
        ok = r.returncode == 0
    except Exception:  # noqa: BLE001
        ok = False
    json.dump({"ok": ok, "error": "" if ok else "The picture could not be copied."}, sys.stdout)


def cmd_wallpaper(path: str) -> None:
    p = Path(path).expanduser()
    if not p.is_file():
        json.dump({"ok": False}, sys.stdout)
        return
    bin_ = shutil.which("nyxus-set-wallpaper") or "/usr/local/bin/nyxus-set-wallpaper"
    try:
        r = subprocess.run([bin_, str(p)], capture_output=True, timeout=20)
        json.dump({"ok": r.returncode == 0}, sys.stdout)
    except Exception as e:
        json.dump({"ok": False, "error": str(e)}, sys.stdout)


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "last"
    args = sys.argv[2:]
    if op == "open" and args:
        cmd_open(args[0])
    elif op == "stat" and args:
        cmd_stat(args[0])
    elif op == "save" and args:
        cmd_save(args[0],
                 args[1] if len(args) > 1 else "1",
                 args[2] if len(args) > 2 else "0",
                 args[3] if len(args) > 3 else "fit",
                 args[4] if len(args) > 4 else "4",
                 args[5] if len(args) > 5 else "0")
    elif op == "pick":
        cmd_pick()
    elif op == "prep" and args:
        cmd_prep(args[0])
    elif op == "thumbs" and args:
        cmd_thumbs(args)
    elif op == "copy" and args:
        cmd_copy(args[0])
    elif op == "trash" and args:
        cmd_trash(args[0])
    elif op == "wallpaper" and args:
        cmd_wallpaper(args[0])
    else:
        cmd_last()
