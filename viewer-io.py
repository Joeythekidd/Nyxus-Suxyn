#!/usr/bin/env python3
"""Folder listing, memory, metadata and non-destructive edits for Viewer.qml.
Same job as GTK nyxus_viewer.py, plus: stat (full metadata), hist (histogram), edit (flip / turn /
straighten / crop / adjust, saved as a NEW file by default), batch, diff, trashmany."""
from __future__ import annotations

import hashlib
import json
import math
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
        "flips": {},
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
    flips = raw.get("flips")
    if isinstance(flips, dict):
        cfg["flips"] = {str(k): v for k, v in flips.items() if v in ("h", "v", "hv")}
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
        "flip": (cfg["flips"] or {}).get(current, ""),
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
        "zoom": cfg["zoom_mode"], "interval": cfg["slideshow_seconds"], "rot": 0, "flip": "",
    }, sys.stdout)


def cmd_save(path: str, strip: str, info: str, zoom: str, interval: str, rot: str,
             flip: str = "") -> None:
    cfg = _cfg()
    if path:
        cfg["last_file"] = path
        flips = dict(cfg.get("flips") or {})
        if flip in ("h", "v", "hv"):
            flips[path] = flip
        else:
            flips.pop(path, None)
        if len(flips) > 200:
            flips = dict(list(flips.items())[-200:])
        cfg["flips"] = flips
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


_ORIENT = {1: "Normal", 2: "Mirrored", 3: "Rotated 180°", 4: "Flipped", 5: "Mirrored, turned",
           6: "Rotated 90° (cw)", 7: "Mirrored, turned", 8: "Rotated 90° (ccw)"}
_METER = {0: "Unknown", 1: "Average", 2: "Centre-weighted", 3: "Spot", 4: "Multi-spot", 5: "Pattern",
          6: "Partial"}
_PROGRAM = {0: "Not defined", 1: "Manual", 2: "Program", 3: "Aperture priority", 4: "Shutter priority",
            5: "Creative", 6: "Action", 7: "Portrait", 8: "Landscape"}
_BITS = {"1": 1, "L": 8, "P": 8, "RGB": 8, "RGBA": 8, "LA": 8, "CMYK": 8, "YCbCr": 8, "I;16": 16,
         "I": 32, "F": 32, "RGBX": 8, "PA": 8, "La": 8, "RGBa": 8}


def _rat(v) -> float | None:
    """A number from an EXIF value: an IFDRational, a float, or ImageMagick's "9/5"."""
    try:
        if isinstance(v, str) and "/" in v:
            a, b = v.split("/", 1)
            return float(a) / float(b)
        return float(v)
    except (TypeError, ValueError, ZeroDivisionError):
        return None


def _tidy_exif(exif: dict) -> None:
    """Say the exposure figures the way a camera does: 1/250 s, f/2.8's 2.8, 35 mm."""
    v = _rat(exif.get("FNumber"))
    if v:
        exif["FNumber"] = ("%.1f" % v).rstrip("0").rstrip(".")
    v = _rat(exif.get("ExposureTime"))
    if v:
        exif["ExposureTime"] = _fmt_time(v)
    v = _rat(exif.get("FocalLength"))
    if v:
        exif["FocalLength"] = ("%g mm" % round(v, 1))
    v = _rat(exif.get("ISOSpeedRatings"))
    if v:
        exif["ISOSpeedRatings"] = str(int(v))


def _gps_text(gps: dict) -> tuple[str, float | None, float | None]:
    """'47°36′12.6″ N, 122°19′58.8″ W' and the decimal pair, from the GPS block."""
    def conv(dms, ref):
        try:
            d, m, sec = (float(x) for x in dms)
        except (TypeError, ValueError):
            return None, ""
        val = d + m / 60.0 + sec / 3600.0
        ref = ref.decode() if isinstance(ref, bytes) else str(ref or "")
        if ref.upper() in ("S", "W"):
            val = -val
        return val, "%d°%02d′%04.1f″ %s" % (int(d), int(m), sec, ref.upper())
    try:
        lat, lat_t = conv(gps.get(2), gps.get(1))
        lon, lon_t = conv(gps.get(4), gps.get(3))
    except Exception:  # noqa: BLE001
        return "", None, None
    if lat is None or lon is None:
        return "", None, None
    return "%s, %s" % (lat_t, lon_t), lat, lon


def _icc_name(im) -> str:
    raw = im.info.get("icc_profile")
    if not raw:
        return ""
    try:
        import io
        from PIL import ImageCms
        prof = ImageCms.ImageCmsProfile(io.BytesIO(raw))
        return (ImageCms.getProfileDescription(prof) or "").strip() or "Embedded profile"
    except Exception:  # noqa: BLE001
        return "Embedded profile"


def _fmt_time(v: float | None) -> str:
    if v is None or v <= 0:
        return ""
    if v >= 1:
        return ("%g" % v) + " s"
    return "1/%d s" % round(1.0 / v)


def _read_meta(p: Path) -> dict:
    """Everything the Info panel and the stat tiles show, read with PIL. Never raises."""
    out: dict = {"exif": {}, "meta": {}, "info": {}, "width": 0, "height": 0}
    try:
        from PIL import Image, ExifTags
    except Exception:  # noqa: BLE001
        return out
    try:
        with Image.open(p) as im:
            width, height = im.size
            raw = im.getexif()
            tags: dict = {}
            gps: dict = {}
            orient = 1
            if raw:
                tags = {ExifTags.TAGS.get(k, str(k)): v for k, v in raw.items()}
                try:   # the camera details live in the Exif sub-block
                    for k, v in raw.get_ifd(0x8769).items():
                        tags.setdefault(ExifTags.TAGS.get(k, str(k)), v)
                except Exception:  # noqa: BLE001
                    pass
                try:
                    gps = dict(raw.get_ifd(0x8825))
                except Exception:  # noqa: BLE001
                    gps = {}
                try:
                    orient = int(raw.get(0x0112, 1) or 1)
                except (TypeError, ValueError):
                    orient = 1
            if orient in (5, 6, 7, 8):
                width, height = height, width       # the size as it is DRAWN (the Viewer auto-turns)
            exif = {}
            for key in _EXIF_KEYS:
                if key in tags and tags[key] not in (None, ""):
                    v = tags[key]
                    v = v.decode(errors="replace") if isinstance(v, bytes) else v
                    exif[key] = str(v).strip("\x00 ")
            if "ISOSpeedRatings" not in exif and "PhotographicSensitivity" in tags:
                exif["ISOSpeedRatings"] = str(tags["PhotographicSensitivity"])
            meta: dict = {}
            f35 = _rat(tags.get("FocalLengthIn35mmFilm"))
            if f35:
                meta["Focal35"] = "%d mm" % round(f35)
            bias = _rat(tags.get("ExposureBiasValue"))
            if bias is not None:
                meta["ExposureBias"] = ("%+.1f EV" % bias) if bias else "0 EV"
            fl = tags.get("Flash")
            if isinstance(fl, int):
                meta["Flash"] = "Fired" if fl & 1 else "Did not fire"
            wb = tags.get("WhiteBalance")
            if isinstance(wb, int):
                meta["WhiteBalance"] = "Manual" if wb else "Auto"
            mt = tags.get("MeteringMode")
            if isinstance(mt, int) and mt in _METER:
                meta["Metering"] = _METER[mt]
            pg = tags.get("ExposureProgram")
            if isinstance(pg, int) and pg in _PROGRAM:
                meta["Program"] = _PROGRAM[pg]
            for k in ("Artist", "Copyright"):
                if tags.get(k):
                    meta[k] = str(tags[k]).strip("\x00 ")
            if orient != 1:
                meta["Orientation"] = _ORIENT.get(orient, str(orient))
            gtxt, lat, lon = _gps_text(gps) if gps else ("", None, None)
            if gtxt:
                meta["Location"] = gtxt
                meta["Lat"] = round(lat, 6)
                meta["Lon"] = round(lon, 6)
                alt = _rat(gps.get(6))
                if alt is not None:
                    meta["Altitude"] = "%d m" % round(alt)
            cs = tags.get("ColorSpace")
            space = ""
            if cs == 1:
                space = "sRGB"
            elif cs == 0xFFFF:
                space = "Uncalibrated"
            icc = _icc_name(im)
            dpi = im.info.get("dpi")
            dpi_t = ""
            try:
                if dpi and float(dpi[0]) > 1:
                    dpi_t = "%d × %d dpi" % (round(float(dpi[0])), round(float(dpi[1])))
            except (TypeError, ValueError, IndexError):
                dpi_t = ""
            mode = im.mode
            info = {
                "format": im.format or "",
                "mode": mode,
                "depth": _BITS.get(mode, 8),
                "alpha": mode in ("RGBA", "LA", "PA", "RGBa", "La") or "transparency" in im.info,
                "frames": int(getattr(im, "n_frames", 1) or 1),
                "dpi": dpi_t,
                "icc": icc,
                "space": space,
                "progressive": bool(im.info.get("progressive") or im.info.get("progression")),
            }
            out.update({"exif": exif, "meta": meta, "info": info, "width": width, "height": height})
    except Exception:  # noqa: BLE001
        pass
    return out


def cmd_stat(path: str) -> None:
    p = Path(path).expanduser()
    if not p.is_file():
        json.dump({"ok": False}, sys.stdout)
        return
    st = p.stat()
    m = _read_meta(p)
    exif, width, height = m["exif"], m["width"], m["height"]
    if not width or p.suffix.lower() in CONVERT:
        w, h, ex = _identify(p)
        width, height = width or w, height or h
        for k, v in ex.items():
            exif.setdefault(k, v)
    _tidy_exif(exif)
    if not m["info"]:
        m["info"] = {"format": p.suffix.lower().lstrip(".").upper(), "mode": "", "depth": 8, "alpha": False,
                     "frames": 1, "dpi": "", "icc": "", "space": "", "progressive": False}
    cfg = _cfg()
    rp = str(p.resolve())
    json.dump({
        "ok": True,
        "name": p.name,
        "path": rp,
        "bytes": st.st_size,
        "mtime": int(st.st_mtime),
        "ext": p.suffix.lower(),
        "width": width,
        "height": height,
        "exif": exif,
        "meta": m["meta"],
        "info": m["info"],
        "rot": (cfg.get("rotations") or {}).get(rp, (cfg.get("rotations") or {}).get(str(p), 0)),
        "flip": (cfg.get("flips") or {}).get(rp, (cfg.get("flips") or {}).get(str(p), "")),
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


# ── pictures as PIL sees them ────────────────────────────────────────────────
def _open_pil(p: Path):
    """Open `p` with PIL, turned upright by its EXIF orientation. Types PIL cannot read (HEIC, AVIF,
    JXL, SVG ...) go through the same cached conversion the Viewer already uses to DRAW them.
    Returns (image, source_exif_or_None, icc_or_None). The original file is only ever read."""
    from PIL import Image, ImageOps
    src = p
    try:
        im = Image.open(src)
        im.load()
    except Exception:  # noqa: BLE001
        out = CACHE / (_cache_key(p, "e") + ".png")
        if not (out.is_file() and out.stat().st_size > 0):
            msg = _convert(p, out)
            if msg:
                raise RuntimeError(msg)
        im = Image.open(out)
        im.load()
    exif = None
    try:
        exif = im.getexif()
    except Exception:  # noqa: BLE001
        exif = None
    icc = im.info.get("icc_profile")
    up = ImageOps.exif_transpose(im)
    return up, exif, icc


def _flatten(im, fmt: str):
    """Pixels in the mode the output format can hold."""
    from PIL import Image
    if fmt == "jpg" or fmt == "bmp":
        if im.mode in ("RGBA", "LA", "PA") or "transparency" in im.info:
            rgba = im.convert("RGBA")
            bg = Image.new("RGB", rgba.size, (255, 255, 255))
            bg.paste(rgba, mask=rgba.getchannel("A"))
            return bg
        return im.convert("RGB")
    if im.mode in ("RGB", "RGBA", "L", "LA"):
        return im
    return im.convert("RGBA" if ("A" in im.getbands() or "transparency" in im.info) else "RGB")


def _straighten(im, angle: float):
    """Turn by `angle` degrees clockwise about the centre, then keep the largest rectangle of the same shape
    that lies wholly inside the turned picture, so there are never empty corners."""
    from PIL import Image
    w, h = im.size
    a = abs(math.radians(angle))
    asp = w / h
    s = 1.0 / (math.cos(a) + math.sin(a) * max(asp, 1.0 / asp))
    if im.mode not in ("RGB", "RGBA", "L", "LA"):
        im = im.convert("RGBA" if "A" in im.getbands() else "RGB")
    turned = im.rotate(-angle, resample=Image.BICUBIC, expand=False)
    # two pixels in from the exact inscribed rectangle: the turned picture's edge is anti-aliased, and a crop
    # that sits exactly on it would keep a half-transparent border
    cw, ch = max(1, round(w * s) - 2), max(1, round(h * s) - 2)
    left, top = (w - cw) // 2, (h - ch) // 2
    return turned.crop((left, top, left + cw, top + ch))


def _clamp01(v: float) -> float:
    return 0.0 if v < 0.0 else (1.0 if v > 1.0 else v)


def _tone_lut(expo: float, sh: float, hi: float, bright: float, contrast: float) -> list[int]:
    """the per-channel stages of shaders/viewer_adjust.frag tone(), as one 8-bit lookup table"""
    k = 2.0 ** (1.5 * expo)
    t = []
    for i in range(256):
        v = _clamp01(i / 255.0 * k)
        v = _clamp01(v + sh * 0.6 * 4.0 * v * (1.0 - v) * (1.0 - v))
        v = _clamp01(v + hi * 0.6 * 4.0 * v * v * (1.0 - v))
        v = _clamp01(v * (1.0 + bright))
        v = _clamp01((v - 0.5) * (1.0 + contrast) + 0.5)
        t.append(int(round(v * 255.0)))
    return t


def _adjust(im, bright: float, contrast: float, sat: float, warm: float, filt: str,
            expo: float = 0.0, hi: float = 0.0, sh: float = 0.0):
    """The same arithmetic as shaders/viewer_adjust.frag, so the picture saved is the picture previewed:
    exposure, shadows, highlights, brightness, contrast (one per-channel curve), saturation (mix with 601
    luma), warmth (red up, blue down), then the filter; every stage clamped to 0..1."""
    from PIL import Image
    alpha = im.getchannel("A") if "A" in im.getbands() else None
    rgb = im.convert("RGB")
    if bright or contrast or expo or hi or sh:
        rgb = rgb.point(_tone_lut(expo, sh, hi, bright, contrast) * 3)
    if sat:
        grey = rgb.convert("L").convert("RGB")
        rgb = Image.blend(grey, rgb, 1.0 + sat)
    if warm:
        rg = [min(255, max(0, int(round(i * (1.0 + 0.25 * warm))))) for i in range(256)]
        bg = [min(255, max(0, int(round(i * (1.0 - 0.25 * warm))))) for i in range(256)]
        r, g, b = rgb.split()
        rgb = Image.merge("RGB", (r.point(rg), g, b.point(bg)))
    if filt == "mono":
        rgb = rgb.convert("L").convert("RGB")
    elif filt == "sepia":
        rgb = rgb.convert("RGB", (0.393, 0.769, 0.189, 0, 0.349, 0.686, 0.168, 0, 0.272, 0.534, 0.131, 0))
    elif filt == "vivid":
        rgb = Image.blend(rgb.convert("L").convert("RGB"), rgb, 1.35)
        rgb = rgb.point([int(round(_clamp01((i / 255.0 - 0.5) * 1.12 + 0.5) * 255)) for i in range(256)] * 3)
    elif filt == "fade":
        rgb = rgb.point([int(round(_clamp01(0.08 + i / 255.0 * 0.84) * 255)) for i in range(256)] * 3)
        rgb = Image.blend(rgb.convert("L").convert("RGB"), rgb, 0.8)
    elif filt == "cool":
        r, g, b = rgb.split()
        rgb = Image.merge("RGB", (r.point([min(255, int(round(i * 0.92))) for i in range(256)]), g,
                                  b.point([min(255, int(round(i * 1.08))) for i in range(256)])))
    elif filt == "noir":
        rgb = rgb.convert("L").point([int(round(_clamp01((i / 255.0 - 0.5) * 1.35 + 0.5) * 255)) for i in range(256)]).convert("RGB")
    if alpha is not None:
        rgb.putalpha(alpha)
    return rgb


def _vignette(im, amount: float):
    """shaders/photos_vignette.frag over the cropped picture: times 1 - amount * 0.85 * smoothstep(0.5, 1.5, r),
    r = |2 (uv - 0.5)| (an ellipse that meets the middle of each edge at 1)."""
    from PIL import Image
    n = 256
    mask = Image.new("L", (n, n))
    px = mask.load()
    for y in range(n):
        for x in range(n):
            u, v = (x + 0.5) / n, (y + 0.5) / n
            r = math.hypot((u - 0.5) * 2.0, (v - 0.5) * 2.0)
            t = _clamp01((r - 0.5) / 1.0)
            px[x, y] = int(round(amount * 0.85 * t * t * (3.0 - 2.0 * t) * 255))
    mask = mask.resize(im.size, Image.BILINEAR)
    alpha = im.getchannel("A") if "A" in im.getbands() else None
    black = Image.new("RGB", im.size, (0, 0, 0))
    out = Image.composite(black, im.convert("RGB"), mask)
    if alpha is not None:
        out.putalpha(alpha)
    return out


def _apply_ops(im, ops: dict):
    """flip -> quarter turns -> straighten -> crop -> adjust -> resize. The order is the Viewer's own."""
    from PIL import Image, ImageOps
    flip = str(ops.get("flip") or "")
    if "h" in flip:
        im = ImageOps.mirror(im)
    if "v" in flip:
        im = ImageOps.flip(im)
    rot = int(ops.get("rot") or 0) % 360
    if rot == 90:
        im = im.transpose(Image.Transpose.ROTATE_270)      # 90 degrees CLOCKWISE
    elif rot == 180:
        im = im.transpose(Image.Transpose.ROTATE_180)
    elif rot == 270:
        im = im.transpose(Image.Transpose.ROTATE_90)
    angle = float(ops.get("angle") or 0.0)
    if abs(angle) > 0.001:
        im = _straighten(im, max(-45.0, min(45.0, angle)))
    crop = ops.get("crop")
    if isinstance(crop, (list, tuple)) and len(crop) == 4:
        w, h = im.size
        x, y, cw, ch = (max(0.0, min(1.0, float(v))) for v in crop)
        box = (round(x * w), round(y * h), round(min(1.0, x + cw) * w), round(min(1.0, y + ch) * h))
        if box[2] - box[0] >= 1 and box[3] - box[1] >= 1 and box != (0, 0, w, h):
            im = im.crop(box)
    b = max(-1.0, min(1.0, float(ops.get("bright") or 0)))
    c = max(-1.0, min(1.0, float(ops.get("contrast") or 0)))
    s = max(-1.0, min(1.0, float(ops.get("sat") or 0)))
    wm = max(-1.0, min(1.0, float(ops.get("warm") or 0)))
    f = str(ops.get("filter") or "none")
    ex = max(-1.0, min(1.0, float(ops.get("expo") or 0)))
    hi = max(-1.0, min(1.0, float(ops.get("hi") or 0)))
    sh = max(-1.0, min(1.0, float(ops.get("sh") or 0)))
    if b or c or s or wm or ex or hi or sh or f in ("mono", "sepia", "vivid", "fade", "cool", "noir"):
        im = _adjust(im, b, c, s, wm, f, ex, hi, sh)
    vg = max(0.0, min(1.0, float(ops.get("vig") or 0)))
    if vg > 0.001:
        im = _vignette(im, vg)
    edge = int(ops.get("resize") or 0)
    if edge > 0 and max(im.size) > edge:
        k = edge / float(max(im.size))
        im = im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS)
    return im


_FMT_EXT = {"jpg": ".jpg", "png": ".png", "webp": ".webp", "tif": ".tif", "bmp": ".bmp"}
_SAME = {".jpg": "jpg", ".jpeg": "jpg", ".png": "png", ".webp": "webp", ".tif": "tif", ".tiff": "tif",
         ".bmp": "bmp"}


def _pick_format(p: Path, want: str, has_alpha: bool) -> str:
    want = (want or "same").lower()
    if want in _FMT_EXT:
        return want
    if p.suffix.lower() == ".gif":
        return "png"                              # a palette picture: PNG keeps it exact (frames beyond the first are not kept)
    f = _SAME.get(p.suffix.lower())
    if f:
        return f
    return "png" if has_alpha else "jpg"      # HEIC / AVIF / GIF / ICO ... have no writer here


def _write(im, tmp: Path, fmt: str, quality: int, exif, icc) -> None:
    kw: dict = {}
    if icc and fmt in ("jpg", "png", "webp", "tif"):
        kw["icc_profile"] = icc
    if exif is not None and fmt in ("jpg", "png", "webp"):
        try:
            from PIL import Image
            copy = Image.Exif()
            copy.load(exif.tobytes())              # a copy: the source's own tags are not touched
            copy[0x0112] = 1                       # the pixels are upright now
            kw["exif"] = copy.tobytes()
        except Exception:  # noqa: BLE001
            pass
    q = max(1, min(100, int(quality or 92)))
    if fmt == "jpg":
        im.save(tmp, "JPEG", quality=q, optimize=True, subsampling=0 if q >= 90 else -1, **kw)
    elif fmt == "png":
        im.save(tmp, "PNG", optimize=True, **kw)
    elif fmt == "webp":
        im.save(tmp, "WEBP", quality=q, lossless=(q >= 100), method=4, **kw)
    elif fmt == "tif":
        im.save(tmp, "TIFF", compression="tiff_lzw", **kw)
    else:
        im.save(tmp, "BMP")


def _publish(tmp: Path, folder: Path, stem: str, ext: str, tag: str, exact: Path | None = None) -> Path:
    """Put `tmp` in place WITHOUT ever overwriting a file: os.link fails if the name exists, so a name is
    only ever claimed once. `exact` asks for that one name first (Save as ...); otherwise
    "<stem> (<tag>).ext", "<stem> (<tag> 2).ext" ..."""
    n = 0
    while True:
        if n == 0 and exact is not None:
            dest = exact
        else:
            k = n if exact is not None else n + 1
            name = (f"{stem} ({tag}){ext}" if k <= 1 else f"{stem} ({tag} {k}){ext}")
            dest = folder / name
        try:
            os.link(tmp, dest)
            os.unlink(tmp)                       # our own scratch name
            return dest
        except FileExistsError:
            n += 1
        except OSError:
            # a filesystem without hard links: claim the name with O_EXCL, then move the bytes in
            try:
                fd = os.open(dest, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o666)
            except FileExistsError:
                n += 1
                continue
            os.close(fd)
            os.replace(tmp, dest)
            return dest


def _clean_name(raw: str) -> str:
    """A file name typed by a person: no folders, no leading dots, no control characters."""
    n = "".join(ch for ch in str(raw or "") if ch >= " " and ch not in '/\\:*?"<>|').strip().lstrip(".")
    return n[:200]


def _edit_one(p: Path, ops: dict, mode: str, tag: str = "edited") -> dict:
    if not p.is_file():
        return {"ok": False, "error": "That picture is not there any more."}
    try:
        im, exif, icc = _open_pil(p)
        has_alpha = "A" in im.getbands() or "transparency" in im.info
        im = _apply_ops(im, ops)
        fmt = _pick_format(p, str(ops.get("format") or "same"), has_alpha)
        im = _flatten(im, fmt)
    except RuntimeError as e:
        return {"ok": False, "error": str(e)}
    except MemoryError:
        return {"ok": False, "error": "This picture is too large to edit here."}
    except Exception as e:  # noqa: BLE001
        return {"ok": False, "error": "This picture could not be edited (%s)." % type(e).__name__}
    ext = _FMT_EXT[fmt]
    folder = p.parent
    tmp = folder / (".viewer-edit-%d-%s.part" % (os.getpid(), hashlib.sha1(str(p).encode()).hexdigest()[:6]))
    try:
        _write(im, tmp, fmt, int(ops.get("quality") or 92), exif, icc)
    except OSError as e:
        try:
            tmp.unlink()
        except OSError:
            pass
        import errno
        if e.errno == errno.ENOSPC:
            return {"ok": False, "error": "There is no room left to save this picture."}
        if e.errno in (errno.EACCES, errno.EPERM, errno.EROFS):
            return {"ok": False, "error": "This folder does not allow saving a picture here."}
        return {"ok": False, "error": "The edited picture could not be saved."}
    except Exception as e:  # noqa: BLE001
        try:
            tmp.unlink()
        except OSError:
            pass
        return {"ok": False, "error": "The edited picture could not be saved (%s)." % type(e).__name__}
    try:
        if mode == "replace":
            # the ORIGINAL goes to the Trash first (Put Back restores it); if that is not possible nothing
            # is replaced
            try:
                moved = _home_trash(p)
                if not moved:
                    rc, _o, _e = _run(["gio", "trash", "--", str(p)], timeout=20)
                    moved = rc == 0
            except OSError:
                moved = False
            if not moved:
                tmp.unlink()
                return {"ok": False, "error": "The original could not be moved to the Trash, so it was left alone."}
            want = folder / (p.stem + ext)
            dest = _publish(tmp, folder, p.stem, ext, "edited", exact=want)
        elif mode.startswith("as:"):
            name = _clean_name(mode[3:])
            if not name:
                tmp.unlink()
                return {"ok": False, "error": "Type a name for the new picture."}
            nstem = Path(name).stem if Path(name).suffix.lower() in _FMT_EXT.values() or \
                Path(name).suffix.lower() in (".jpeg", ".tiff") else name
            dest = _publish(tmp, folder, nstem, ext, "2", exact=folder / (nstem + ext))
        else:
            dest = _publish(tmp, folder, p.stem, ext, tag)
    except OSError:
        try:
            tmp.unlink()
        except OSError:
            pass
        return {"ok": False, "error": "The edited picture could not be saved."}
    return {"ok": True, "out": str(dest), "name": dest.name, "bytes": dest.stat().st_size,
            "width": im.width, "height": im.height, "files": _list(folder), "folder": str(folder),
            "mode": mode.split(":")[0]}


def cmd_edit(path: str, ops_json: str, mode: str = "copy") -> None:
    """edit <path> <ops-json> [copy | replace | as:<name>]   -> one JSON object.
    ops: flip "h|v|hv", rot 0/90/180/270, angle (deg, clockwise), crop [x,y,w,h] as 0..1 fractions of the
    straightened picture, bright/contrast/sat/warm -1..1, filter none|mono|sepia, resize (long edge px),
    format same|jpg|png|webp|tif|bmp, quality 1..100. DEFAULT is a NEW file beside the original."""
    try:
        ops = json.loads(ops_json or "{}")
        if not isinstance(ops, dict):
            ops = {}
    except (TypeError, ValueError):
        ops = {}
    mode = mode if (mode in ("copy", "replace") or mode.startswith("as:")) else "copy"
    json.dump(_edit_one(Path(path).expanduser(), ops, mode), sys.stdout)


def cmd_batch(ops_json: str, paths: list[str]) -> None:
    """batch <ops-json> <path>...   one JSON line per picture; each result is a NEW file ("<name> (resized)")."""
    try:
        ops = json.loads(ops_json or "{}")
        if not isinstance(ops, dict):
            ops = {}
    except (TypeError, ValueError):
        ops = {}
    for raw in paths:
        r = _edit_one(Path(raw).expanduser(), ops, "copy", tag=str(ops.get("tag") or "batch"))
        r["src"] = raw
        r.pop("files", None)
        print(json.dumps(r), flush=True)


def cmd_hist(path: str) -> None:
    """A 64-bin histogram (red, green, blue, luma) and how much of the picture is clipped, from a
    512 px copy, so it costs the same on a 12 MP photograph as on an icon."""
    p = Path(path).expanduser()
    if not p.is_file():
        json.dump({"ok": False}, sys.stdout)
        return
    try:
        from PIL import Image
        im, _e, _i = _open_pil(p)
        im.thumbnail((512, 512))
        rgb = im.convert("RGB")
        grey = rgb.convert("L")
        h = rgb.histogram()
        lum = grey.histogram()

        def fold(v):
            return [sum(v[i * 4:(i + 1) * 4]) for i in range(64)]
        total = float(sum(lum)) or 1.0
        mean = sum(i * c for i, c in enumerate(lum)) / total
        json.dump({
            "ok": True, "path": path,
            "r": fold(h[0:256]), "g": fold(h[256:512]), "b": fold(h[512:768]), "l": fold(lum),
            "clipLow": round(sum(lum[:3]) / total, 4), "clipHigh": round(sum(lum[253:]) / total, 4),
            "mean": round(mean / 255.0, 4),
        }, sys.stdout)
    except Exception:  # noqa: BLE001
        json.dump({"ok": False, "path": path}, sys.stdout)


def cmd_diff(a: str, b: str) -> None:
    """How different two pictures are: a mean difference in percent (both brought to one size) and a
    cached PNG of the difference, brightened so small changes show."""
    pa, pb = Path(a).expanduser(), Path(b).expanduser()
    if not (pa.is_file() and pb.is_file()):
        json.dump({"ok": False, "error": "A picture is not there any more."}, sys.stdout)
        return
    try:
        from PIL import Image, ImageChops, ImageStat
        ia, _e, _i = _open_pil(pa)
        ib, _e, _i = _open_pil(pb)
        same = ia.size == ib.size
        ia, ib = ia.convert("RGB"), ib.convert("RGB")
        edge = 1024
        k = edge / float(max(ia.size))
        size = (max(1, round(ia.width * k)), max(1, round(ia.height * k)))
        ia, ib = ia.resize(size, Image.LANCZOS), ib.resize(size, Image.LANCZOS)
        diff = ImageChops.difference(ia, ib)
        st = ImageStat.Stat(diff)
        mean = sum(st.mean) / 3.0 / 255.0
        bright = diff.point([min(255, i * 6) for i in range(256)] * 3)
        CACHE.mkdir(parents=True, exist_ok=True)
        key = hashlib.sha1(("%s|%s|%s|%s" % (_cache_key(pa), _cache_key(pb), pa, pb)).encode()).hexdigest()[:24]
        out = CACHE / (key + ".diff.png")
        bright.save(out, "PNG")
        json.dump({"ok": True, "percent": round(mean * 100.0, 2), "img": str(out), "sameSize": same,
                   "identical": mean < 0.0005}, sys.stdout)
    except Exception as e:  # noqa: BLE001
        json.dump({"ok": False, "error": "These pictures could not be compared (%s)." % type(e).__name__}, sys.stdout)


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


def cmd_trashmany(paths: list[str]) -> None:
    """Move several pictures to the Trash in one go; says which went. Same routine as cmd_trash."""
    moved, failed = [], []
    folder = ""
    for raw in paths:
        p = Path(raw).expanduser()
        folder = folder or str(p.parent)
        if not p.is_file():
            failed.append(raw)
            continue
        try:
            ok = _home_trash(p)
            if not ok:
                rc, _o, _e = _run(["gio", "trash", "--", str(p)], timeout=20)
                ok = rc == 0
        except OSError:
            ok = False
        (moved if ok else failed).append(raw)
    json.dump({"ok": bool(moved), "moved": moved, "failed": failed,
               "files": _list(Path(folder)) if folder else [], "folder": folder}, sys.stdout)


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
                 args[5] if len(args) > 5 else "0",
                 args[6] if len(args) > 6 else "")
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
    elif op == "edit" and args:
        cmd_edit(args[0], args[1] if len(args) > 1 else "{}", args[2] if len(args) > 2 else "copy")
    elif op == "batch" and len(args) > 1:
        cmd_batch(args[0], args[1:])
    elif op == "hist" and args:
        cmd_hist(args[0])
    elif op == "diff" and len(args) > 1:
        cmd_diff(args[0], args[1])
    elif op == "trashmany" and args:
        cmd_trashmany(args)
    else:
        cmd_last()
