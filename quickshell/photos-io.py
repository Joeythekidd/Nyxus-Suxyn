#!/usr/bin/env python3
"""Photos library backend for Viewer.qml (the Photos app: library + viewer + editor).

What it keeps
  index.db      one row per picture / clip under the library folders: size, pixels, when it was taken,
                GPS and the town it was taken in, camera, kind, length; favourites, albums, hidden,
                captions and which picture an edited copy was made from.
  changed       the time of the last change to that index that somebody else has to know of (a picture came, went, was
                hidden or put back, its words changed): the Photos widget watches it, see cmd_day.
  thumbs/       small previews, made LAZILY (only for the tiles the grid actually shows), so a 60 000
                picture library does not fill the disk with previews nobody looked at.

What it never does
  It never changes a picture. Trash is the freedesktop Trash (put back from Recently Deleted); a
  permanent delete only happens on an explicit "Delete permanently" the person confirmed.
  The phone's People database (Photos.sqlite) is opened READ-ONLY.
  Place names come from a table that ships with the app (Natural Earth, public domain): no network.

Every command prints JSON on stdout: one document, or one line per step for the streaming ones
(scan, thumbs, import, avatars, export).
"""
from __future__ import annotations

import contextlib
import errno
import fcntl
import hashlib
import importlib.util
import json
import math
import os
import re
import shutil
import sqlite3
import stat
import struct
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path

HOME = Path.home()
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import nyxus_safe as _safe  # noqa: E402  (a file that can not be read is never written over)

DATA = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share")
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or HOME / ".cache") / "nyxus" / "photos"
STATE = DATA / "nyxus" / "photos"
DB = STATE / "index.db"
CFG = STATE / "config.json"
CHANGED = STATE / "changed"
THUMBS = CACHE / "thumbs"
IMG = {".png", ".jpg", ".jpeg", ".gif", ".bmp", ".webp", ".tif", ".tiff", ".avif", ".heic", ".heif", ".jxl"}
VID = {".mp4", ".mov", ".m4v", ".mkv", ".webm", ".avi", ".3gp"}
HEIF = {".heic", ".heif", ".avif"}
LIB_DEFAULT = HOME / "Pictures"
IMPORT_DEFAULT = HOME / "Pictures/Imported"
SHOTS_DEFAULT = HOME / "Pictures/Screenshots"
THUMB_EDGE = 320
PLACES_TSV = HERE / "photos-places.tsv"
SKIP_DIRS = {"meta", "thumbs", "cache", "@eaDir", "lost+found"}


def _idle():
    """Heavy work (the scan, thumbnails, faces, import, export) runs at the lowest CPU priority (nice 19) and
    in the IDLE I/O class, so it only ever uses what the person is not using. Threads and the decoders it
    starts (heif-dec, ffmpeg) inherit both. The window also starts these commands through nice / ionice."""
    try:
        os.nice(max(0, 19 - os.nice(0)))
    except OSError:
        pass
    try:
        import ctypes
        import platform
        nr = {"x86_64": 251, "aarch64": 30, "armv7l": 314, "i686": 289}.get(platform.machine())
        if nr:
            ctypes.CDLL(None, use_errno=True).syscall(nr, 1, 0, 3 << 13)   # ioprio_set(WHO_PROCESS, self, CLASS_IDLE)
    except Exception:
        pass


def workers() -> int:
    """worker threads for the heavy commands: 2 unless the person (config "workers") or PHOTOS_WORKERS says"""
    try:
        n = int(os.environ.get("PHOTOS_WORKERS") or cfg().get("workers") or 2)
    except (TypeError, ValueError, OverflowError):
        n = 2
    return max(1, min(8, n))


def out(o):
    sys.stdout.write(json.dumps(o, separators=(",", ":")))
    sys.stdout.write("\n")
    sys.stdout.flush()


def _viewer_io():
    """viewer-io.py's own routines (Trash, clipboard copy, wallpaper, edit copies): one behaviour for both."""
    spec = importlib.util.spec_from_file_location("viewer_io", HERE / "viewer-io.py")
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


# ── config ──────────────────────────────────────────────────────────────────
def default_roots() -> list[str]:
    roots = [str(LIB_DEFAULT)]
    for extra in (IMPORT_DEFAULT, SHOTS_DEFAULT):
        if extra.is_dir() and not str(extra).startswith(roots[0] + "/"):
            roots.append(str(extra))
    return roots


CFG_DEFAULT = {"roots": [], "import_dir": str(IMPORT_DEFAULT), "people_db": "", "exclude": [],
               "tile": 132, "zoom": "days", "rail": True, "sort": "new"}


def _tidy_cfg(d: dict) -> dict:
    """The entries the rest of this file can work with; what is not one of ours stays as it is."""
    good = {}
    for k, v in d.items():
        if k in ("roots", "exclude"):
            v = [x for x in v if isinstance(x, str)] if isinstance(v, list) else None
        elif k in ("import_dir", "people_db", "zoom", "sort"):
            v = v if isinstance(v, str) else None
        elif k == "rail":
            v = v if isinstance(v, bool) else None
        elif k == "tile":
            v = v if isinstance(v, (int, float)) and not isinstance(v, bool) and 0 < v < 10000 else None
        else:
            good[k] = v
        if v is not None:
            good[k] = v
    return good


def cfg() -> dict:
    """The settings, by nyxus_safe's rules (T-0141): a file that can not be read stays as it is and save_cfg refuses, a
    damaged one is set aside, and of one with entries nobody can use a copy is kept. Each time the person is told."""
    d, note = _safe.read_json(CFG, validate=lambda x: isinstance(x, dict))
    good = _tidy_cfg(d or {})
    if d is not None and good != d:
        note = _safe.keep_copy(CFG)
    if note:
        _safe.tell("Photos", note)
    c = {**CFG_DEFAULT, **good}
    if not c["roots"]:
        c["roots"] = default_roots()
    imp = c.get("import_dir") or str(IMPORT_DEFAULT)
    if Path(imp).is_dir() and not any(imp == r or imp.startswith(r + "/") for r in c["roots"]):
        c["roots"] = c["roots"] + [imp]
    return c


def save_cfg(c: dict) -> str:
    """"" or the sentence to show."""
    return _safe.write_json(CFG, c)


SCHEMA = 4


def db() -> sqlite3.Connection:
    """The index. The schema is set up ONCE per version (user_version): a reader never takes the write lock
    to re-check it, so a list / count while the scan writes does not hit "database is locked"."""
    STATE.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(DB, timeout=30)
    con.execute("PRAGMA busy_timeout=30000")
    con.execute("PRAGMA synchronous=NORMAL")        # WAL + NORMAL: safe, and far fewer disk flushes during a scan
    if con.execute("PRAGMA user_version").fetchone()[0] >= SCHEMA:
        return con
    for attempt in range(60):
        try:
            con.execute("PRAGMA journal_mode=WAL")
            con.executescript("""
            CREATE TABLE IF NOT EXISTS items(path TEXT PRIMARY KEY, mtime REAL, size INTEGER, w INTEGER, h INTEGER,
                taken REAL, lat REAL, lon REAL, cam TEXT, kind TEXT, dur REAL, th TEXT, added REAL, descr TEXT DEFAULT '');
            CREATE INDEX IF NOT EXISTS i_taken ON items(taken);
            CREATE TABLE IF NOT EXISTS fav(path TEXT PRIMARY KEY);
            CREATE TABLE IF NOT EXISTS hidden(path TEXT PRIMARY KEY);
            CREATE TABLE IF NOT EXISTS albums(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT UNIQUE, created REAL);
            CREATE TABLE IF NOT EXISTS album_items(album INTEGER, path TEXT, added REAL, PRIMARY KEY(album, path));
            CREATE TABLE IF NOT EXISTS edits(copy TEXT PRIMARY KEY, orig TEXT);
            CREATE TABLE IF NOT EXISTS dirs(path TEXT PRIMARY KEY, mtime REAL, n INTEGER);
            CREATE TABLE IF NOT EXISTS album_cover(album INTEGER PRIMARY KEY, path TEXT);
            CREATE TABLE IF NOT EXISTS person_pref(id INTEGER PRIMARY KEY, name TEXT, hidden INTEGER DEFAULT 0, merge_into INTEGER);
            """)
            cols = {r[1] for r in con.execute("PRAGMA table_info(items)")}
            for col, decl in (("place", "TEXT DEFAULT ''"), ("country", "TEXT DEFAULT ''"), ("lens", "TEXT DEFAULT ''"),
                              ("probed", "INTEGER DEFAULT 1"), ("sig", "TEXT DEFAULT ''"), ("dupe", "TEXT DEFAULT ''")):
                if col not in cols:
                    try:
                        con.execute(f"ALTER TABLE items ADD COLUMN {col} {decl}")
                    except sqlite3.OperationalError as e:
                        if "duplicate column" not in str(e):
                            raise
            con.execute(f"PRAGMA user_version={SCHEMA}")
            con.commit()
            return con
        except sqlite3.OperationalError as e:
            if "locked" not in str(e) and "busy" not in str(e):
                raise
            time.sleep(0.1)
    return con


def _changed() -> None:
    """Say that the library is not what it was. Nothing depends on it but the widget's next look."""
    try:
        CHANGED.write_text("%.3f\n" % time.time())
    except OSError:
        pass


def thumb_name(path: str, mtime: float) -> str:
    return hashlib.sha1(f"{path}|{int(mtime)}".encode()).hexdigest()[:20]


def thumb_file(name: str) -> str:
    return str(THUMBS / f"{name}.jpg") if name else ""


# ── places (offline nearest town) ───────────────────────────────────────────
_GRID = None
_GRID_LOCK = __import__("threading").Lock()


def _places_grid():
    """the town table by 1-degree cell; built once, published whole (the scan geocodes from several threads)"""
    global _GRID
    if _GRID is not None:
        return _GRID
    with _GRID_LOCK:
        if _GRID is not None:
            return _GRID
        grid = {}
        try:
            for ln in PLACES_TSV.read_text(encoding="utf-8").splitlines():
                if not ln or ln[0] == "#":
                    continue
                name, region, country, la, lo, pop = ln.split("\t")
                la, lo = float(la), float(lo)
                grid.setdefault((math.floor(la), math.floor(lo)), []).append((name, region, country, la, lo, int(pop)))
        except OSError:
            pass
        _GRID = grid
    return _GRID


def _km(la1, lo1, la2, lo2):
    p = math.pi / 180
    a = 0.5 - math.cos((la2 - la1) * p) / 2 + math.cos(la1 * p) * math.cos(la2 * p) * (1 - math.cos((lo2 - lo1) * p)) / 2
    return 12742 * math.asin(math.sqrt(max(0.0, a)))


def geocode(lat, lon):
    """-> (town, country): the nearest listed town within ~80 km, a bigger one winning a close call."""
    if lat is None or lon is None:
        return "", ""
    g = _places_grid()
    best, bd = None, 1e9
    for dla in (-1, 0, 1):
        for dlo in (-1, 0, 1):
            for row in g.get((math.floor(lat) + dla, math.floor(lon) + dlo), ()):
                d = _km(lat, lon, row[3], row[4])
                score = d - min(12.0, math.log10(max(10, row[5])) * 2.2)   # a city of millions beats a hamlet 10 km nearer
                if score < bd:
                    best, bd = row, score
    if not best or _km(lat, lon, best[3], best[4]) > 80:
        return ("%.2f°%s, %.2f°%s" % (abs(lat), "N" if lat >= 0 else "S", abs(lon), "E" if lon >= 0 else "W")), ""
    return best[0], best[2]


# ── EXIF ────────────────────────────────────────────────────────────────────
def _rat(v):
    try:
        return float(v)
    except Exception:
        try:
            return v[0] / v[1]
        except Exception:
            return None


def _dms(t, ref):
    try:
        d = _rat(t[0]) + _rat(t[1]) / 60 + _rat(t[2]) / 3600
        return -d if ref in ("S", "W") else d
    except Exception:
        return None


def parse_exif(ex):
    """PIL Exif -> (taken|None, lat, lon, camera, lens, orientation)"""
    taken = lat = lon = None
    cam = lens = ""
    orient = 1
    try:
        ifd = ex.get_ifd(0x8769)
        s = ifd.get(0x9003) or ifd.get(0x9004) or ex.get(0x0132)
        if s:
            taken = datetime.strptime(str(s).strip("\x00 ")[:19], "%Y:%m:%d %H:%M:%S").timestamp()
        make, model = str(ex.get(0x010F, "")).strip("\x00 "), str(ex.get(0x0110, "")).strip("\x00 ")
        cam = model if model.startswith(make) else (make + " " + model).strip()
        lens = str(ifd.get(0xA434, "") or "").strip("\x00 ")
        orient = int(ex.get(0x0112, 1) or 1)
        g = ex.get_ifd(0x8825)
        if g and 2 in g and 4 in g:
            lat, lon = _dms(g[2], g.get(1)), _dms(g[4], g.get(3))
            if lat is not None and lon is not None and abs(lat) < 1e-6 and abs(lon) < 1e-6:
                lat = lon = None          # 0,0 is a camera with no fix, not the Gulf of Guinea
    except Exception:
        pass
    return taken, lat, lon, cam, lens, orient


def _heif_boxes(head: bytes):
    """-> (w, h) of the largest image-spatial-extent ('ispe') in the file's head (the full picture, not a tile or
    the embedded thumbnail), turned by the 'irot' property; (0, 0) when there is none"""
    best, rot = (0, 0), 0
    i = head.find(b"ispe")
    while i >= 4:
        try:
            w, h = struct.unpack(">II", head[i + 8:i + 16])
            if w * h > best[0] * best[1]:
                best = (w, h)
        except struct.error:
            break
        i = head.find(b"ispe", i + 4)
    j = head.find(b"irot")
    if j >= 4 and j + 4 < len(head):
        rot = head[j + 4] & 3
    w, h = best
    return (h, w) if rot in (1, 3) else (w, h)


def heif_meta(p: Path):
    """HEIC/AVIF without decoding: the size from the file's ispe / irot boxes (heif-info only when they are not in
    the head), the EXIF block found in the file's head."""
    from PIL import Image
    w = h = 0
    try:
        with open(p, "rb") as f:
            head0 = f.read(1 << 18)
        w, h = _heif_boxes(head0)
    except OSError:
        pass
    try:
        if w and h:
            raise StopIteration
        r = subprocess.run(["heif-info", str(p)], capture_output=True, text=True, timeout=20)
        for ln in r.stdout.splitlines():
            ln = ln.strip()
            if ln.startswith("image:") and "primary" in ln:
                dims = ln.split()[1]
                w, h = (int(x) for x in dims.split("x"))
                break
    except StopIteration:
        pass
    except Exception:
        pass
    meta = (None, None, None, "", "", 1)
    try:
        with open(p, "rb") as f:
            head = f.read(1 << 20)
        for sig in (b"MM\x00\x2a", b"II\x2a\x00"):
            i = head.find(b"Exif\x00\x00" + sig)
            j = i + 6 if i >= 0 else head.find(sig)
            if j >= 0:
                ex = Image.Exif()
                ex.load(head[j:])
                meta = parse_exif(ex)
                break
    except Exception:
        pass
    return w, h, meta


def probe_video(p: Path):
    try:
        r = subprocess.run(["ffprobe", "-v", "error", "-print_format", "json", "-show_format", "-show_streams", str(p)],
                           capture_output=True, text=True, timeout=30)
        j = json.loads(r.stdout or "{}")
        w = h = 0
        for s in j.get("streams", []):
            if s.get("codec_type") == "video":
                w, h = int(s.get("width", 0)), int(s.get("height", 0))
                rot = 0
                for sd in s.get("side_data_list", []) or []:
                    rot = int(sd.get("rotation", 0) or 0)
                rot = rot or int((s.get("tags") or {}).get("rotate", 0) or 0)
                if abs(rot) in (90, 270):
                    w, h = h, w
                break
        fmt = j.get("format", {})
        dur = float(fmt.get("duration", 0) or 0)
        tags = {k.lower(): v for k, v in (fmt.get("tags", {}) or {}).items()}
        taken = None
        ct = tags.get("com.apple.quicktime.creationdate") or tags.get("creation_time")
        if ct:
            ct = ct.split(";")[0].strip()          # some muxers write the tag twice, joined by ";"
            try:
                taken = datetime.fromisoformat(ct.replace("Z", "+00:00")).timestamp()
            except Exception:
                pass
        lat = lon = None
        loc = tags.get("com.apple.quicktime.location.iso6709") or tags.get("location")
        if loc:
            import re
            m = re.match(r"([+-]\d+\.?\d*)([+-]\d+\.?\d*)", loc)
            if m:
                lat, lon = float(m.group(1)), float(m.group(2))
        cam = (tags.get("com.apple.quicktime.model") or "").strip()
        return w, h, dur, taken, lat, lon, cam
    except Exception:
        return 0, 0, 0.0, None, None, None, ""


_EPOCH_1904 = 2082844800


def _mp4_children(data: bytes):
    off = 0
    while off + 8 <= len(data):
        sz, typ = struct.unpack(">I4s", data[off:off + 8])
        hl = 8
        if sz == 1:
            if off + 16 > len(data):
                return
            sz = struct.unpack(">Q", data[off + 8:off + 16])[0]
            hl = 16
        elif sz == 0:
            sz = len(data) - off
        if sz < hl:
            return
        yield typ, data[off + hl:off + sz]
        off += sz


def mp4_meta(p: Path):
    """-> (w, h, duration s, taken|None) from an MP4 / MOV's own header boxes: the moov box is found by hopping
    over the top-level boxes (a few small reads, wherever moov sits), then mvhd (time, length) and the video
    track's tkhd (size, quarter-turn). None when it is not that kind of file."""
    try:
        with open(p, "rb") as f:
            size = os.fstat(f.fileno()).st_size
            off, moov = 0, None
            for _ in range(64):
                if off + 8 > size:
                    break
                f.seek(off)
                hdr = f.read(16)
                sz, typ = struct.unpack(">I4s", hdr[:8])
                hl = 8
                if sz == 1:
                    sz, hl = struct.unpack(">Q", hdr[8:16])[0], 16
                elif sz == 0:
                    sz = size - off
                if typ == b"moov":
                    if sz > (48 << 20):
                        return None
                    f.seek(off + hl)
                    moov = f.read(sz - hl)
                    break
                if sz < 8:
                    break
                off += sz
        if not moov:
            return None
        w = h = 0
        dur, taken = 0.0, None
        for typ, body in _mp4_children(moov):
            if typ == b"mvhd" and body:
                if body[0] == 1:
                    ct, _mt, ts, du = struct.unpack(">QQIQ", body[4:32])
                else:
                    ct, _mt, ts, du = struct.unpack(">IIII", body[4:20])
                dur = du / ts if ts else 0.0
                if ct > _EPOCH_1904:
                    taken = ct - _EPOCH_1904
            elif typ == b"trak":
                for t2, b2 in _mp4_children(body):
                    if t2 != b"tkhd" or not b2:
                        continue
                    base = 4 + (32 if b2[0] == 1 else 20) + 8 + 8      # version/flags, times+id+dur, reserved, layer..volume+res
                    try:
                        a, b, _u, c, d = struct.unpack(">iiiii", b2[base:base + 20])
                        tw, th = struct.unpack(">II", b2[base + 36:base + 44])
                    except struct.error:
                        continue
                    tw, th = tw >> 16, th >> 16
                    if tw and th and not w:
                        w, h = (th, tw) if (a == 0 and d == 0) else (tw, th)
        return w, h, dur, taken
    except (OSError, struct.error, ValueError):
        return None


def index_one(p: str, st: os.stat_result):
    pp = Path(p)
    ext = pp.suffix.lower()
    kind = "video" if ext in VID else "photo"
    w = h = 0
    taken = lat = lon = None
    cam = lens = ""
    dur = 0.0
    probed = 1
    try:
        if kind == "video":
            # the cheap header read now; ffprobe (place, camera, odd containers) only when the clip is opened
            m = mp4_meta(pp) if ext in (".mp4", ".mov", ".m4v", ".3gp") else None
            if m:
                w, h, dur, taken = m
            probed = 0
        elif ext in HEIF:
            w, h, (taken, lat, lon, cam, lens, o) = heif_meta(pp)
        else:
            from PIL import Image
            with Image.open(pp) as im:
                w, h = im.size
                taken, lat, lon, cam, lens, o = parse_exif(im.getexif())
            if o in (5, 6, 7, 8):
                w, h = h, w
    except Exception:
        pass
    if taken is None:
        taken = st.st_mtime
    place, country = geocode(lat, lon) if lat is not None else ("", "")
    return (p, st.st_mtime, st.st_size, w, h, taken, lat, lon, cam, kind, dur, "", place, country, lens, probed)


def walk(roots, exclude=()):
    for r in roots:
        for dp, dn, fn in os.walk(r):
            dn[:] = [d for d in dn if not d.startswith(".") and d not in SKIP_DIRS
                     and os.path.join(dp, d) not in exclude]
            for f in fn:
                if f.startswith("."):
                    continue
                e = os.path.splitext(f)[1].lower()
                if e in IMG or e in VID:
                    yield os.path.join(dp, f)


UPSERT = """INSERT INTO items(path,mtime,size,w,h,taken,lat,lon,cam,kind,dur,th,place,country,lens,probed,added)
    VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT(path) DO UPDATE SET mtime=excluded.mtime,
    size=excluded.size,w=excluded.w,h=excluded.h,taken=excluded.taken,lat=excluded.lat,lon=excluded.lon,
    cam=excluded.cam,kind=excluded.kind,dur=excluded.dur,th='',place=excluded.place,country=excluded.country,
    lens=excluded.lens,probed=excluded.probed,sig='',dupe=''"""


def _index_paths(con, todo, progress=True, start=0, total=None):
    """index `todo` [(path, stat)] with workers() threads, committing every 100 (so an interrupted scan keeps
    what it did and the next one carries on), one progress line per commit"""
    n = 0
    total = total if total is not None else len(todo)
    con.execute("PRAGMA cache_size=-65536")          # 64 MiB: the index's pages stay in memory between commits
    last = time.time()
    with ThreadPoolExecutor(max_workers=workers()) as ex:
        for row, (_p, st) in zip(ex.map(lambda t: index_one(*t), todo), todo):
            # `added` = when the file arrived here (its inode change time), kept on re-index
            con.execute(UPSERT, row + (st.st_ctime,))
            n += 1
            # commits: the first 300 at once (the window shows them), then every 5000 or 15 s. Each commit
            # rewrites the index pages it touched, so few large commits keep the disk writes low; a stopped scan
            # loses at most one batch, which the next scan redoes.
            if n == 300 or n % 5000 == 0 or time.time() - last > 15:
                con.commit()
                if n == 300:
                    _changed()          # a first scan of a large library: there is something to show from here on
                last = time.time()
                if progress:
                    out({"phase": "committed", "done": start + n, "total": total})
            if progress and n % 100 == 0:
                out({"phase": "index", "done": start + n, "total": total})
    con.commit()
    return n


def cmd_scan(args):
    """Bring the index in line with the folders, cheaply and resumably.
    A folder whose modification time is what it was at the last finished scan has the same files (adding,
    removing or renaming a file changes its folder's time), so only CHANGED folders have their files looked
    at; unchanged files are never read again. New / changed files are indexed newest first, committed every
    100, and a folder is marked done only when all of its files are in, so a scan that is stopped (the window
    closed, the computer shut down) carries on where it was next time. `--full` looks at every file.
    Streams {"phase": "walk"|"index", ...} lines, ends with {"ok": true, ...}."""
    _idle()
    _halves_clear()
    full = "--full" in args
    c = cfg()
    why = _safe.unreadable(CFG)
    if why:                                          # which folders, and which of them are left out, is not known now
        out({"ok": False, "error": why})
        return
    con = db()
    t0 = time.time()
    known_dirs = {r[0]: r[1] for r in con.execute("SELECT path, mtime FROM dirs")}
    known = {}
    for pth, mt in con.execute("SELECT path, mtime FROM items"):
        known[pth] = mt
    exclude = set(c.get("exclude") or [])
    seen_dirs, changed, todo, gone = set(), [], [], []
    ndirs = nfiles = 0
    stack = [r for r in c["roots"] if os.path.isdir(r)]
    while stack:
        d = stack.pop()
        try:
            dst = os.stat(d)
            entries = list(os.scandir(d))
        except OSError:
            continue
        seen_dirs.add(d)
        ndirs += 1
        unchanged = not full and known_dirs.get(d) == dst.st_mtime
        here = set()
        for e in entries:
            name = e.name
            if name.startswith("."):
                continue
            try:
                if e.is_dir(follow_symlinks=False):
                    if name not in SKIP_DIRS and e.path not in exclude:
                        stack.append(e.path)
                    continue
            except OSError:
                continue
            ext = os.path.splitext(name)[1].lower()
            if ext not in IMG and ext not in VID:
                continue
            nfiles += 1
            if unchanged:
                continue
            here.add(e.path)
            try:
                st = e.stat()
            except OSError:
                continue
            if known.get(e.path) != st.st_mtime:
                todo.append((e.path, st))
        if not unchanged:
            changed.append((d, dst.st_mtime, len(here)))
            prefix = d + "/"
            for pth in [k for k in known if k.startswith(prefix) and "/" not in k[len(prefix):]]:
                if pth not in here:
                    gone.append(pth)
        if ndirs % 50 == 0:
            out({"phase": "walk", "dirs": ndirs, "found": nfiles})
    # folders that are not there any more
    for d in known_dirs:
        if d not in seen_dirs:
            prefix = d + "/"
            gone += [k for k in known if k.startswith(prefix) and "/" not in k[len(prefix):]]
            con.execute("DELETE FROM dirs WHERE path=?", (d,))
    for pth in gone:
        con.execute("DELETE FROM items WHERE path=?", (pth,))
    con.commit()
    todo.sort(key=lambda t: -t[1].st_mtime)                  # the newest first: the top of the timeline fills first
    out({"phase": "index", "done": 0, "total": len(todo), "found": nfiles, "walkSecs": round(time.time() - t0, 2)})
    added = _index_paths(con, todo, total=len(todo))
    for d, mt, n in changed:
        con.execute("INSERT OR REPLACE INTO dirs VALUES(?,?,?)", (d, mt, n))
    con.commit()
    if added or gone:
        _changed()
    total = con.execute("SELECT COUNT(*) FROM items").fetchone()[0]
    out({"ok": True, "added": added, "removed": len(gone), "total": total, "roots": c["roots"], "dirs": ndirs,
         "changedDirs": len(changed), "secs": round(time.time() - t0, 2)})


# ── thumbnails (lazy) ───────────────────────────────────────────────────────
def make_thumb(path: str, mtime: float, kind: str) -> str:
    name = thumb_name(path, mtime)
    dst = THUMBS / f"{name}.jpg"
    if dst.exists():
        return name
    THUMBS.mkdir(parents=True, exist_ok=True)
    tmpdir = Path(tempfile.mkdtemp(prefix="th-", dir=THUMBS))
    try:
        from PIL import Image, ImageOps
        ext = Path(path).suffix.lower()
        if kind == "video":
            fr = tmpdir / "f.png"
            for ss in ("1.0", "0"):
                subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", ss, "-i", path, "-frames:v", "1",
                                "-vf", "scale=%d:-2" % (THUMB_EDGE * 2), str(fr)], capture_output=True, timeout=40)
                if fr.exists():
                    break
            im = Image.open(fr)
            im.load()
        elif ext in HEIF:
            fr = tmpdir / "f.jpg"
            subprocess.run(["heif-dec", "-q", "85", path, str(fr)], capture_output=True, timeout=90)
            if not fr.exists():
                fr = next(tmpdir.glob("f*.jpg"), fr)
            im = Image.open(fr)
            im.draft("RGB", (THUMB_EDGE * 2, THUMB_EDGE * 2))
            im.load()
        else:
            im = Image.open(path)
            if ext in (".jpg", ".jpeg"):
                im.draft("RGB", (THUMB_EDGE * 2, THUMB_EDGE * 2))
            im = ImageOps.exif_transpose(im)
        if getattr(im, "n_frames", 1) > 1:
            im.seek(0)
        if im.mode in ("P", "LA", "RGBA", "PA"):
            im = im.convert("RGBA")
            bg = Image.new("RGB", im.size, (20, 20, 24))      # content colour: a neutral near-black well
            bg.paste(im, mask=im.split()[3])
            im = bg
        else:
            im = im.convert("RGB")
        im.thumbnail((THUMB_EDGE, THUMB_EDGE))
        tmp = tmpdir / "t.jpg"
        im.save(tmp, "JPEG", quality=82, optimize=True)
        os.replace(tmp, dst)
        return name
    except Exception:
        return ""
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)


def cmd_thumbs(args):
    """thumbs <path>... -> one line per picture as soon as its preview exists: {"path","th"}"""
    con = db()
    rows = {}
    for p in args:
        r = con.execute("SELECT mtime,kind,th FROM items WHERE path=?", (p,)).fetchone()
        rows[p] = r
    con.close()

    def one(p):
        r = rows.get(p)
        try:
            mt = r[0] if r else os.stat(p).st_mtime
        except OSError:
            return p, ""
        kind = r[1] if r else ("video" if Path(p).suffix.lower() in VID else "photo")
        return p, make_thumb(p, mt, kind)

    _idle()
    done = []
    with ThreadPoolExecutor(max_workers=workers()) as ex:
        for p, th in ex.map(one, args):
            if th:
                out({"path": p, "th": thumb_file(th)})
                done.append((th, p))
            else:
                out({"path": p, "th": "", "bad": 1})      # not readable: the tile says so instead of waiting
    if done:
        con = db()
        con.executemany("UPDATE items SET th=? WHERE path=?", done)
        con.commit()


# ── queries ─────────────────────────────────────────────────────────────────
MONTHS = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october",
          "november", "december"]
DAYS = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]


def _person_ids(pcon, name_or_id) -> list[int]:
    """The phone People ids one person stands for: their own and everyone merged into them (Merge is kept in
    Photos' own data, the phone's database is read-only). An id opens that person; a name matches the name
    given with Rename, or the phone's name when they were not renamed. A merged-away person's name leads to
    the person they joined."""
    own = db()
    pref = {r[0]: (r[1], r[2]) for r in own.execute("SELECT id, name, merge_into FROM person_pref")}

    def root(i):
        seen = set()
        while i in pref and pref[i][1] is not None and i not in seen:
            seen.add(i)
            i = pref[i][1]
        return i
    if isinstance(name_or_id, int):
        roots = [root(name_or_id)]
    else:
        q = name_or_id.lower()
        roots = []
        for pk, full, disp in pcon.execute("SELECT Z_PK, ZFULLNAME, ZDISPLAYNAME FROM ZPERSON WHERE ZMERGETARGETPERSON IS NULL"):
            given = pref.get(pk, (None, None))[0]
            names = [given] if given else [full or "", disp or ""]
            if any(q in (n or "").lower() for n in names):
                r = root(pk)
                if r not in roots:
                    roots.append(r)
    ids = []
    for r in roots:
        for i in [r] + _merged_from(own, r):
            if i not in ids:
                ids.append(i)
    own.close()
    return ids


def _person_paths(name_or_id) -> list[str] | None:
    """every picture of a person (by id) or of the people a name matches, merges included"""
    p = _people_db()
    if not p:
        return None
    try:
        con = _pcon(p)
        pids = _person_ids(con, name_or_id)
        if not pids:
            return None
        roots = cfg()["roots"]
        res, seen = [], set()
        for pid in pids:
            for d, fn in con.execute("""SELECT DISTINCT a.ZDIRECTORY, a.ZFILENAME FROM ZDETECTEDFACE f
                    JOIN ZASSET a ON a.Z_PK=f.ZASSETFORFACE WHERE f.ZPERSONFORFACE=? AND COALESCE(f.ZHIDDEN,0)=0
                    AND COALESCE(a.ZTRASHEDSTATE,0)=0""", (pid,)):
                x = _asset_path(roots, d, fn)
                if x and x not in seen:
                    seen.add(x)
                    res.append(x)
        return res
    except Exception:
        return None


def search_clause(q: str):
    """free text -> (sql, params). Words are ANDed. Understands: 2026, 2026-11, 2026-11-29, 'november',
    'november 2026', weekday names, 'today' / 'yesterday', place names (town or country), a person's name
    (from the People database), file and folder names, camera names, captions, and the kinds:
    video, photo, favourite, screenshot, panorama, portrait, landscape, gps, edited, heic, png, gif."""
    where, par = [], []
    now = datetime.now()
    for tok in q.lower().split():
        if tok.isdigit() and len(tok) == 4:
            where.append("strftime('%Y', taken, 'unixepoch','localtime')=?"); par.append(tok)
        elif len(tok) == 7 and tok[4] == "-" and tok[:4].isdigit() and tok[5:].isdigit():
            where.append("strftime('%Y-%m', taken, 'unixepoch','localtime')=?"); par.append(tok)
        elif len(tok) == 10 and tok[4] == "-" and tok[7] == "-":
            where.append("strftime('%Y-%m-%d', taken, 'unixepoch','localtime')=?"); par.append(tok)
        elif tok in ("today", "yesterday"):
            d = now.timestamp() - (86400 if tok == "yesterday" else 0)
            where.append("strftime('%Y-%m-%d', taken, 'unixepoch','localtime')=?")
            par.append(datetime.fromtimestamp(d).strftime("%Y-%m-%d"))
        elif tok in MONTHS or tok in [m[:3] for m in MONTHS] or tok == "sept":
            idx = next(i for i, m in enumerate(MONTHS) if m.startswith(tok))
            where.append("strftime('%m', taken, 'unixepoch','localtime')=?"); par.append("%02d" % (idx + 1))
        elif tok in DAYS or tok in ("mon", "tue", "tues", "thu", "thur", "thurs", "fri"):
            idx = next(i for i, d in enumerate(DAYS) if d.startswith(tok))
            where.append("strftime('%w', taken, 'unixepoch','localtime')=?"); par.append(str((idx + 1) % 7))
        elif tok in ("video", "videos", "clip", "clips", "movie", "movies"):
            where.append("kind='video'")
        elif tok in ("photo", "photos", "picture", "pictures"):
            where.append("kind='photo'")
        elif tok in ("fav", "favs", "favorite", "favorites", "favourite", "favourites", "loved"):
            where.append("path IN (SELECT path FROM fav)")
        elif tok in ("screenshot", "screenshots"):
            where.append("lower(path) LIKE '%screenshot%'")
        elif tok in ("panorama", "panoramas", "pano"):
            where.append("w >= 2.5*h AND h>0")
        elif tok in ("portrait", "tall", "vertical"):
            where.append("h > w")
        elif tok in ("landscape", "wide", "horizontal"):
            where.append("w > h")
        elif tok in ("square",):
            where.append("w = h")
        elif tok in ("gps", "located", "geotagged", "map"):
            where.append("lat IS NOT NULL")
        elif tok == "edited":
            where.append("path IN (SELECT copy FROM edits)")
        elif tok in ("heic", "png", "gif", "webp", "jpg", "jpeg", "tif", "tiff", "mp4", "mov", "raw"):
            where.append("lower(path) LIKE ?"); par.append(f"%.{tok}")
        else:
            like = f"%{tok}%"
            alts = ["lower(path) LIKE ?", "lower(cam) LIKE ?", "lower(descr) LIKE ?", "lower(place) LIKE ?",
                    "lower(country) LIKE ?"]
            pp = [like] * 5
            people = _person_paths(tok) if len(tok) >= 3 else None
            if people:
                alts.append("path IN (%s)" % ",".join("?" * len(people)))
                pp += people
            where.append("(" + " OR ".join(alts) + ")")
            par += pp
    return " AND ".join(where) if where else "1", par


ROW_SQL = """SELECT path,taken,w,h,kind,dur,th,(path IN (SELECT path FROM fav)),place,country,lat,lon,size,
    CAST(strftime('%Y%m%d', taken, 'unixepoch', 'localtime') AS INTEGER) FROM items"""


def _row(r):
    # [path, taken, w, h, kind, dur, thumb NAME (the window adds the folder), fav, place, country, lat, lon, size,
    #  local day YYYYMMDD]  -- the day is worked out here so the window's layout needs no date arithmetic
    return [r[0], round(r[1] or 0), r[2] or 0, r[3] or 0, r[4], round(r[5] or 0, 1), r[6] or "",
            int(r[7]), r[8] or "", r[9] or "", None if r[10] is None else round(r[10], 4),
            None if r[11] is None else round(r[11], 4), r[12] or 0, r[13] or 0]


def section_where(q: dict):
    sec = q.get("section", "all")
    w, par = [], []
    if sec != "hidden":
        w.append("path NOT IN (SELECT path FROM hidden)")
    if sec == "fav":
        w.append("path IN (SELECT path FROM fav)")
    elif sec == "hidden":
        w.append("path IN (SELECT path FROM hidden)")
    elif sec == "videos":
        w.append("kind='video'")
    elif sec == "recent":
        w.append("added >= ?"); par.append(time.time() - 30 * 86400)
    elif sec == "screens":
        w.append("lower(path) LIKE '%screenshot%'")
    elif sec == "pano":
        w.append("w >= 2.5*h AND h>0")
    elif sec == "edited":
        w.append("path IN (SELECT copy FROM edits)")
    elif sec == "places":
        w.append("lat IS NOT NULL")
        if q.get("place"):
            w.append("place=?"); par.append(q["place"])
        if q.get("country"):
            w.append("country=?"); par.append(q["country"])
    elif sec == "album":
        w.append("path IN (SELECT path FROM album_items WHERE album=?)"); par.append(int(q["album"]))
    elif sec == "folder":
        w.append("path LIKE ? || '/%' AND instr(substr(path, length(?)+2), '/')=0"); par += [q["folder"], q["folder"]]
    elif sec == "person":
        ps = _person_paths(int(q["person"])) or []
        w.append("path IN (%s)" % (",".join("?" * len(ps)) or "''")); par += ps
    elif sec == "dupes":
        w.append("dupe != ''")          # verified by content (cmd_dupes), not just the same size
    elif sec == "paths":
        ps = q.get("paths", [])
        w.append("path IN (%s)" % (",".join("?" * len(ps)) or "''")); par += ps
    if q.get("q"):
        s, p = search_clause(q["q"]); w.append(s); par += p
    if q.get("kind") in ("photo", "video"):
        w.append("kind=?"); par.append(q["kind"])
    if q.get("from"):
        w.append("taken >= ?"); par.append(q["from"])
    if q.get("to"):
        w.append("taken < ?"); par.append(q["to"])
    return " AND ".join(w) if w else "1", par


def cmd_list(args):
    q = json.loads(args[0]) if args else {}
    con = db()
    where, par = section_where(q)
    order = "taken ASC" if q.get("asc") else "taken DESC"
    if q.get("section") == "dupes":
        order = "dupe, taken"
    if q.get("section") == "album" and q.get("asc") is None:
        order = "taken ASC"
    lim = int(q.get("limit", 500000))
    rows = con.execute(f"{ROW_SQL} WHERE {where} ORDER BY {order}, path LIMIT ?", par + [lim]).fetchall()
    if q.get("chunk"):
        # streamed: a head line, then the rows a few thousand per line (the window parses one line per turn of its
        # event loop, so even 60 000 pictures never freeze it), then an end line
        n = max(500, int(q["chunk"]))
        out({"head": True, "ok": True, "total": len(rows), "videos": sum(1 for r in rows if r[4] == "video"),
             "thumbDir": str(THUMBS) + "/"})
        for i in range(0, len(rows), n):
            out({"items": [_row(r) for r in rows[i:i + n]]})
        out({"end": True})
        return
    out({"ok": True, "total": len(rows), "thumbDir": str(THUMBS) + "/", "items": [_row(r) for r in rows]})


def cmd_counts(args):
    con = db()
    g = lambda s, *a: con.execute(s, a).fetchone()[0]
    nh = "path NOT IN (SELECT path FROM hidden)"
    pdb = _people_db()
    out({"ok": True, "all": g(f"SELECT COUNT(*) FROM items WHERE {nh}"),
         "photos": g(f"SELECT COUNT(*) FROM items WHERE kind='photo' AND {nh}"),
         "fav": g(f"SELECT COUNT(*) FROM items WHERE path IN (SELECT path FROM fav) AND {nh}"),
         "videos": g(f"SELECT COUNT(*) FROM items WHERE kind='video' AND {nh}"),
         "places": g(f"SELECT COUNT(*) FROM items WHERE lat IS NOT NULL AND {nh}"),
         "placeNames": g(f"SELECT COUNT(DISTINCT place) FROM items WHERE lat IS NOT NULL AND {nh}"),
         "screens": g(f"SELECT COUNT(*) FROM items WHERE lower(path) LIKE '%screenshot%' AND {nh}"),
         "pano": g(f"SELECT COUNT(*) FROM items WHERE w>=2.5*h AND h>0 AND {nh}"),
         "recent": g(f"SELECT COUNT(*) FROM items WHERE added>=? AND {nh}", time.time() - 30 * 86400),
         "hidden": g("SELECT COUNT(*) FROM items WHERE path IN (SELECT path FROM hidden)"),
         "edited": g("SELECT COUNT(*) FROM items WHERE path IN (SELECT copy FROM edits)"),
         "dupes": g("SELECT COUNT(*) FROM items WHERE dupe != ''"),
         "albums": g("SELECT COUNT(*) FROM albums"),
         "trash": len(_trash_rows()),
         "size": g("SELECT COALESCE(SUM(size),0) FROM items"),
         "first": g("SELECT COALESCE(MIN(taken),0) FROM items"), "last": g("SELECT COALESCE(MAX(taken),0) FROM items"),
         "people": bool(pdb), "roots": cfg()["roots"],
         "cams": [r[0] for r in con.execute("SELECT cam FROM items WHERE cam!='' GROUP BY cam ORDER BY COUNT(*) DESC LIMIT 6")]})


def _sig(p: str, size: int) -> str:
    """a content signature for duplicate checks: the size, the first and the last 16 KiB"""
    h = hashlib.sha1(str(size).encode())
    with open(p, "rb") as f:
        h.update(f.read(16384))
        if size > 32768:
            f.seek(-16384, os.SEEK_END)
            h.update(f.read(16384))
    return h.hexdigest()[:24]


def cmd_dupes(args):
    """Find TRUE duplicates, at idle priority: pictures with the same size and dimensions are only candidates;
    each candidate's content signature (cached, re-read only when the file changes) decides. Run after a scan."""
    _idle()
    con = db()
    cands = con.execute("""SELECT path, size, mtime, sig FROM items WHERE (size, w, h) IN
        (SELECT size, w, h FROM items GROUP BY size, w, h HAVING COUNT(*) > 1)""").fetchall()
    groups, done = {}, 0
    for p, size, mt, sig in cands:
        if not sig:
            try:
                sig = _sig(p, size)
            except OSError:
                continue
            con.execute("UPDATE items SET sig=? WHERE path=?", (sig, p))
            done += 1
            if done % 500 == 0:
                con.commit()
        groups.setdefault(sig, []).append(p)
    con.execute("UPDATE items SET dupe='' WHERE dupe != ''")
    n = 0
    for sig, ps in groups.items():
        if len(ps) > 1:
            con.executemany("UPDATE items SET dupe=? WHERE path=?", [(sig, x) for x in ps])
            n += len(ps)
    con.commit()
    out({"ok": True, "candidates": len(cands), "read": done, "duplicates": n})


def cmd_onthisday(args):
    """pictures taken on this calendar day (± 3 days) in earlier years, grouped by year"""
    con = db()
    now = datetime.now()
    rows = con.execute(f"""{ROW_SQL} WHERE path NOT IN (SELECT path FROM hidden)
        AND strftime('%Y', taken, 'unixepoch','localtime') < ?
        AND abs(julianday(strftime('{now.year}-%m-%d', taken, 'unixepoch','localtime')) - julianday(?)) <= 3
        ORDER BY taken DESC LIMIT 400""", (str(now.year), now.strftime("%Y-%m-%d"))).fetchall()
    years = {}
    for r in rows:
        y = datetime.fromtimestamp(r[1]).year
        years.setdefault(y, []).append(_row(r))
    out({"ok": True, "years": [{"year": y, "ago": now.year - y, "items": v} for y, v in sorted(years.items(), reverse=True)]})


def cmd_info(args):
    con = db()
    p = args[0]
    pr = con.execute("SELECT kind, probed, taken FROM items WHERE path=?", (p,)).fetchone()
    if pr and pr[0] == "video" and not pr[1]:
        # the clip is being shown: now (and only now) ffprobe it for its place, camera and exact size
        w, h, dur, taken, lat, lon, cam = probe_video(Path(p))
        place, country = geocode(lat, lon) if lat is not None else ("", "")
        con.execute("""UPDATE items SET w=COALESCE(NULLIF(?,0),w), h=COALESCE(NULLIF(?,0),h), dur=COALESCE(NULLIF(?,0),dur),
            taken=COALESCE(?,taken), lat=?, lon=?, cam=?, place=?, country=?, probed=1 WHERE path=?""",
                    (w, h, dur, taken, lat, lon, cam, place, country, p))
        con.commit()
    r = con.execute("SELECT w,h,taken,lat,lon,cam,kind,dur,descr,size,place,country,lens,added FROM items WHERE path=?",
                    (p,)).fetchone()
    albums = [{"id": a, "name": n} for a, n in con.execute(
        "SELECT a.id,a.name FROM albums a JOIN album_items i ON i.album=a.id WHERE i.path=? ORDER BY a.name", (p,))]
    fav = bool(con.execute("SELECT 1 FROM fav WHERE path=?", (p,)).fetchone())
    hid = bool(con.execute("SELECT 1 FROM hidden WHERE path=?", (p,)).fetchone())
    orig = con.execute("SELECT orig FROM edits WHERE copy=?", (p,)).fetchone()
    copies = [x[0] for x in con.execute("SELECT copy FROM edits WHERE orig=?", (p,))]
    res = {"ok": True, "path": p, "indexed": bool(r), "fav": fav, "hidden": hid, "albums": albums,
           "orig": orig[0] if orig else "", "copies": copies}
    if r:
        res.update({"w": r[0], "h": r[1], "taken": r[2], "lat": r[3], "lon": r[4], "cam": r[5], "kind": r[6],
                    "dur": r[7], "descr": r[8], "size": r[9], "place": r[10], "country": r[11], "lens": r[12],
                    "added": r[13]})
    else:
        ext = Path(p).suffix.lower()
        res["kind"] = "video" if ext in VID else "photo"
        if ext in VID:
            w, h, dur, taken, lat, lon, cam = probe_video(Path(p))
            place, country = geocode(lat, lon) if lat is not None else ("", "")
            res.update({"w": w, "h": h, "dur": dur, "taken": taken, "lat": lat, "lon": lon, "cam": cam,
                        "place": place, "country": country})
    out(res)


# ── favourites / hidden / albums / captions ─────────────────────────────────
def cmd_fav(args):
    con = db()
    on = args[0] == "1"
    for p in args[1:]:
        con.execute("INSERT OR IGNORE INTO fav VALUES(?)" if on else "DELETE FROM fav WHERE path=?", (p,))
    con.commit()
    out({"ok": True, "n": len(args) - 1, "on": on})


def cmd_hide(args):
    con = db()
    on = args[0] == "1"
    for p in args[1:]:
        con.execute("INSERT OR IGNORE INTO hidden VALUES(?)" if on else "DELETE FROM hidden WHERE path=?", (p,))
    con.commit()
    _changed()
    out({"ok": True, "n": len(args) - 1, "on": on})


def cmd_albums(args):
    con = db()
    rows = con.execute("""SELECT a.id, a.name, a.created,
        (SELECT COUNT(*) FROM album_items i WHERE i.album=a.id),
        (SELECT group_concat(path, char(31)) FROM (SELECT ai.path FROM album_items ai JOIN items it ON it.path=ai.path
            WHERE ai.album=a.id ORDER BY (it.w > 0) DESC, it.taken DESC LIMIT 4)),
        (SELECT MIN(it.taken) FROM album_items ai JOIN items it ON it.path=ai.path WHERE ai.album=a.id),
        (SELECT MAX(it.taken) FROM album_items ai JOIN items it ON it.path=ai.path WHERE ai.album=a.id)
        FROM albums a ORDER BY a.name COLLATE NOCASE""").fetchall()
    res = []
    for r in rows:
        paths = r[4].split("\x1f") if r[4] else []
        ths = []
        for p in paths:
            t = con.execute("SELECT th FROM items WHERE path=?", (p,)).fetchone()
            ths.append(thumb_file(t[0]) if t and t[0] else "")
        cv = con.execute("SELECT c.path FROM album_cover c JOIN album_items i ON i.album=c.album AND i.path=c.path WHERE c.album=?", (r[0],)).fetchone()
        if cv:
            cp = cv[0]
            paths = [cp] + [x for x in paths if x != cp][:3]
            ths = []
            for q in paths:
                t = con.execute("SELECT th FROM items WHERE path=?", (q,)).fetchone()
                ths.append(thumb_file(t[0]) if t and t[0] else "")
        res.append({"id": r[0], "name": r[1], "created": r[2], "n": r[3], "paths": paths, "th": ths,
                    "from": r[5] or 0, "to": r[6] or 0})
    out({"ok": True, "albums": res})


def cmd_album(args):
    con = db()
    act = args[0]
    if act == "create":
        name = args[1].strip() or "Untitled album"
        base, k = name, 2
        while con.execute("SELECT 1 FROM albums WHERE name=?", (name,)).fetchone():
            name = f"{base} {k}"; k += 1
        try:
            cur = con.execute("INSERT INTO albums(name,created) VALUES(?,?)", (name, time.time()))
        except sqlite3.IntegrityError:        # the same name made twice at once (a double Enter): the first one stands
            con.close(); out({"ok": False, "error": "That album already exists."}); return
        aid = cur.lastrowid
        for p in args[2:]:
            con.execute("INSERT OR IGNORE INTO album_items VALUES(?,?,?)", (aid, p, time.time()))
        con.commit(); out({"ok": True, "id": aid, "name": name, "n": len(args) - 2}); return
    aid = int(args[1])
    if act == "add":
        for p in args[2:]:
            con.execute("INSERT OR IGNORE INTO album_items VALUES(?,?,?)", (aid, p, time.time()))
    elif act == "remove":
        for p in args[2:]:
            con.execute("DELETE FROM album_items WHERE album=? AND path=?", (aid, p))
    elif act == "rename":
        try:
            con.execute("UPDATE albums SET name=? WHERE id=?", (args[2].strip() or "Untitled album", aid))
        except sqlite3.IntegrityError:
            con.close(); out({"ok": False, "error": "An album with that name already exists."}); return
    elif act == "cover":
        con.execute("INSERT OR REPLACE INTO album_cover VALUES(?,?)", (aid, args[2]))
    elif act == "delete":
        con.execute("DELETE FROM album_cover WHERE album=?", (aid,))
        # the album goes; the pictures in it stay in the library
        con.execute("DELETE FROM album_items WHERE album=?", (aid,))
        con.execute("DELETE FROM albums WHERE id=?", (aid,))
    con.commit()
    out({"ok": True, "act": act, "id": aid})


def cmd_describe(args):
    con = db()
    con.execute("UPDATE items SET descr=? WHERE path=?", (args[1], args[0]))
    con.commit()
    _changed()
    out({"ok": True})


def cmd_link(args):
    """an edited copy was saved: remember which picture it came from, and index it straight away"""
    con = db()
    copy, orig = args[0], args[1]
    con.execute("INSERT OR REPLACE INTO edits VALUES(?,?)", (copy, orig))
    try:
        _index_paths(con, [(copy, os.stat(copy))], progress=False)
    except OSError:
        pass
    con.commit()
    _changed()
    out({"ok": True})


def cmd_folders(args):
    con = db()
    d = {}
    for p, th in con.execute("SELECT path, th FROM items WHERE path NOT IN (SELECT path FROM hidden) ORDER BY (w > 0) DESC, taken DESC"):
        f = os.path.dirname(p)
        e = d.setdefault(f, [0, [], []])
        e[0] += 1
        if len(e[1]) < 4:
            e[1].append(thumb_file(th) if th else "")
            e[2].append(p)
    roots = cfg()["roots"]

    def nm(f):
        rel = f
        for r in roots:
            if f == r:
                return os.path.basename(r) or r
            if f.startswith(r + "/"):
                rel = f[len(r) + 1:]
                break
        parts = rel.split("/")
        return " / ".join(parts[-2:]) if len(parts) > 1 else parts[0]
    rows = [{"folder": f, "name": nm(f), "n": v[0], "th": v[1], "paths": v[2]} for f, v in d.items()]
    rows.sort(key=lambda r: r["name"].lower())
    out({"ok": True, "folders": rows})


def cmd_years(args):
    """one cover + counts per year and per month (the Years / Months views)"""
    q = json.loads(args[0]) if args else {}
    con = db()
    where, par = section_where(q)
    rows = con.execute(f"""SELECT strftime('%Y-%m', taken, 'unixepoch','localtime') ym, COUNT(*),
        SUM(kind='video'), MAX(taken), group_concat(DISTINCT place) FROM items WHERE {where}
        GROUP BY ym ORDER BY ym DESC""", par).fetchall()
    months = []
    for ym, n, nv, last, places in rows:
        cover = con.execute(f"""{ROW_SQL} WHERE {where} AND strftime('%Y-%m', taken, 'unixepoch','localtime')=?
            ORDER BY (path IN (SELECT path FROM fav)) DESC, (w*h) DESC LIMIT 4""", par + [ym]).fetchall()
        pl = [x for x in (places or "").split(",") if x][:3]
        months.append({"ym": ym, "n": n, "videos": nv or 0, "last": last, "places": pl, "cover": [_row(c) for c in cover]})
    out({"ok": True, "months": months})


# ── trash ───────────────────────────────────────────────────────────────────
@contextlib.contextmanager
def _open_trash():
    """(files-io.py, the home Trash held open), or (files-io.py, None) when there is none or it must not be used (its files or
    info is a link ...). Everything below goes through its open folders, never by path (T-0141, PRP-0201)."""
    fio = _viewer_io()._files_io()
    with fio._home_bin() as b:
        yield fio, (b if b is not None and b.ffd >= 0 else None)


def _trash_rows():
    with _open_trash() as (fio, b):
        return _rows_of(fio, b) if b is not None else []


def _rows_of(fio, b):
    """the pictures in the open Trash b, newest first: (name in it, where it was, where it is, when)"""
    rows = []
    for note in b.notes():
        name = note[:-10]
        if not note.endswith(".trashinfo") or not b.has(name):
            continue
        ti = fio._trashinfo(name, b)
        if Path(ti["orig"]).suffix.lower() not in IMG | VID:
            continue
        try:
            wrote = os.stat(note, dir_fd=b.ifd, follow_symlinks=False).st_mtime      # tells two of the same minute apart
            ts = datetime.strptime(ti["deleted"], "%Y-%m-%d %H:%M").timestamp() if ti["deleted"] else wrote
        except (OSError, ValueError):
            continue
        rows.append((ts, wrote, (name, ti["orig"], str(b.files / name), ts)))
    rows.sort(key=lambda r: r[:2], reverse=True)
    return [r[2] for r in rows]


def _bin_mark(b, name):
    """`name` in the open Trash b, as exactly this file with exactly this note: "<mark>/<name>" (no file name holds a "/"), or ""
    when one of the two is not there. A name alone is not enough: Files can empty the Trash, and the next holiday.jpg takes the same name."""
    try:
        f = os.stat(name, dir_fd=b.ffd, follow_symlinks=False)
        note = os.stat(name + ".trashinfo", dir_fd=b.ifd, follow_symlinks=False)
    except (OSError, ValueError):
        return ""
    raw = "|".join(str(v) for s in (f, note) for v in (s.st_ino, s.st_size, s.st_mtime_ns, s.st_ctime_ns))
    return hashlib.sha256(raw.encode()).hexdigest()[:24] + "/" + name


# Why an entry of the bin was left alone, one word each; PhotosLib.qml says them in plain words (whyLeft):
#   changed  gone from the bin, or another one by now          away    the drive or folder it came from is not there
#   room     no room there                                     denied  that folder must not be changed
#   bin      the bin itself could not be read                  failed  anything else (the disk gave an error, a name it does not take)
def _why(e, there=None) -> str:
    if there is not None and not os.path.isdir(there):          # pulled out while it was being used
        return "away"
    if e.errno in (errno.ENOSPC, errno.EDQUOT):
        return "room"
    return "denied" if e.errno in (errno.EACCES, errno.EPERM, errno.EROFS) else "failed"


def _bin_shut(fio) -> str:
    """The bin did not open: there is none any more ("changed": what was in it is gone), or it must not be used ("bin")."""
    try:
        os.lstat(fio.DATA_HOME / "Trash" / "files")
    except FileNotFoundError:
        return "changed"
    except OSError:
        pass
    return "bin"


def _bin_why(b, ident) -> str:
    """"" while exactly the entry `ident` stands for is in the open Trash b, else why it is not to be used."""
    name = ident.partition("/")[2]
    if not name or "/" in name or name.startswith("."):
        return "changed"
    try:
        st = os.stat(name, dir_fd=b.ffd, follow_symlinks=False)
        os.stat(name + ".trashinfo", dir_fd=b.ifd, follow_symlinks=False)
    except (FileNotFoundError, ValueError):
        return "changed"
    except OSError:
        return "bin"
    return "changed" if stat.S_ISDIR(st.st_mode) or _bin_mark(b, name) != ident else ""


@contextlib.contextmanager
def _bin_quiet(b):
    """One helper at a time takes and gives names in the open Trash b. Held for a rename or two, never while a picture is copied.
    -> False when another one did not let go within two seconds (a stopped process): work goes on, nothing is healed then."""
    held, until = False, time.monotonic() + 2
    while not held:
        try:
            fcntl.flock(b.ffd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            held = True
        except BlockingIOError:
            if time.monotonic() > until:
                break
            time.sleep(0.02)
        except OSError:                      # a disk that knows no locks
            break
    try:
        yield held
    finally:
        if held:
            fcntl.flock(b.ffd, fcntl.LOCK_UN)


def _own_tail(name) -> str:
    return hashlib.sha256(os.fsencode(name)).hexdigest()[:16]


def _bin_take(b, ident):
    """Take the very entry `ident` stands for out of everyone's reach: (its name, its private name in the open Trash b, ""), or
    ("", "", why) when it is gone or is another one now. It is looked at once more under the private name, where no other program puts
    a file: a picture that took the name in the moment between goes straight back and is never the one that is deleted.
    The private name ends in a mark of the real one, so that _bin_heal finds it again when the helper is ended right here."""
    name = ident.partition("/")[2]
    why = _bin_why(b, ident)
    if why:
        return "", "", why
    own = ".nyx-" + os.urandom(4).hex() + _own_tail(name)
    try:
        was = os.stat(name, dir_fd=b.ffd, follow_symlinks=False)
        os.rename(name, own, src_dir_fd=b.ffd, dst_dir_fd=b.ffd)
        now = os.stat(own, dir_fd=b.ffd, follow_symlinks=False)
    except FileNotFoundError:
        return "", "", "changed"
    except (OSError, ValueError) as e:
        return "", "", _why(e) if isinstance(e, OSError) else "changed"
    if (now.st_ino, now.st_size, now.st_mtime_ns) == (was.st_ino, was.st_size, was.st_mtime_ns):
        return name, own, ""
    _bin_put(b, own, name)
    return "", "", "changed"


def _bin_heal(b):
    """A helper that was ended between taking an entry and finishing with it left the picture under its private name: it gets its own
    name back, the one whose note is still there. Without a mark in the private name only when there is no doubt which one it is."""
    names = set(b.names())
    lost = sorted(n for n in names if re.fullmatch(r"\.nyx-[0-9a-f]{24}", n))
    if not lost:
        return
    free = [n[:-10] for n in b.notes() if n.endswith(".trashinfo") and n[:-10] not in names]
    by = {_own_tail(n): n for n in free}
    rest = []
    for own in lost:
        name = by.get(own[-16:])
        if name in free:
            free.remove(name)
            _bin_put(b, own, name)
        else:
            rest.append(own)
    if len(rest) == 1 and len(free) == 1:
        _bin_put(b, rest[0], free[0])


def _bin_put(b, own, name):
    """Give a taken entry its name back; when the name is taken by now it stands beside it under a free one, never over it."""
    for n in [name] + ["%s.%d" % (name, i) for i in range(2, 1000)]:
        if not b.has(n):
            try:
                os.rename(own, n, src_dir_fd=b.ffd, dst_dir_fd=b.ffd)
            except OSError:
                pass
            return


def cmd_trashlist(args):
    _halves_clear()
    with _open_trash() as (fio, b):
        if b is not None:
            with _bin_quiet(b) as held:
                if held:
                    _bin_heal(b)
        rows = [(m, *r[1:]) for r in (_rows_of(fio, b) if b is not None else []) if (m := _bin_mark(b, r[0]))]
    items = []
    for n, p, s, t in rows:
        kind = "video" if Path(p).suffix.lower() in VID else "photo"
        try:
            th = make_thumb(s, os.stat(s).st_mtime, kind)
        except OSError:
            th = ""
        items.append({"id": n, "orig": p, "stored": s, "when": t, "kind": kind, "th": thumb_file(th),
                      "ago": max(0, int((time.time() - t) / 86400))})
    out({"ok": True, "items": items})


def cmd_trash(args):
    """move pictures to the Trash (freedesktop, so Files' Trash and Recently Deleted are the same place)"""
    vio = _viewer_io()
    moved, failed, ids = [], [], []          # ids: their names in the Trash, so Undo can put exactly these back
    for raw in args:
        p = Path(raw)
        why, name = vio._to_trash(p) if p.is_file() else ("gone", "")
        (failed if why else moved).append(raw)
        if name:
            ids.append(name)
    if moved:
        con = db()
        con.executemany("DELETE FROM items WHERE path=?", [(m,) for m in moved])
        con.commit()
        _changed()
    if ids:
        with _open_trash() as (fio, b):
            ids = [m for m in (_bin_mark(b, n) for n in ids) if m] if b is not None else []
    out({"ok": bool(moved), "moved": moved, "failed": failed, "ids": ids})


FSTAB, MOUNTS = "/etc/fstab", "/proc/self/mounts"


def _drive_out(p: Path) -> bool:
    """Is p on a drive that fstab names and that is not mounted now? The empty folder it is mounted on is there all the same, and a
    picture put into it would lie hidden under the drive as soon as that is back."""
    def places(f):
        try:
            with open(f, encoding="utf-8", errors="surrogateescape") as fh:
                rows = [ln.split() for ln in fh if ln.strip() and not ln.lstrip().startswith("#")]
        except OSError:
            return set()
        return {re.sub(r"\\([0-7]{3})", lambda m: chr(int(m[1], 8)), r[1]).rstrip("/") for r in rows if len(r) > 1 and r[1].startswith("/")}
    named = places(FSTAB) - {""}
    out_ = named - places(MOUNTS) if named else set()
    ways = {str(p), os.path.join(os.path.realpath(p.parent), p.name)}
    return any(w.startswith(m + "/") for m in out_ for w in ways)


# A put back onto another disk is a copy first. It is written under a private name beside its place, and written down here before it
# begins: one that was cut short is cleared away the next time, and nothing else ever is.
_HALF = re.compile(r"\.nyx-[0-9a-f]{24}\.part")


def _half_note(part: Path, on: bool) -> None:
    try:
        con = db()
        con.execute("CREATE TABLE IF NOT EXISTS halfput(path TEXT PRIMARY KEY, at REAL)")
        if on:
            con.execute("INSERT OR REPLACE INTO halfput VALUES(?,?)", (str(part), time.time()))
        else:
            con.execute("DELETE FROM halfput WHERE path=?", (str(part),))
        con.commit()
        con.close()
    except (sqlite3.Error, OSError, UnicodeEncodeError):
        pass                                 # an index that cannot be written must not keep a picture from coming back


def _halves_clear() -> None:
    """Remove half copies of an earlier put back: only what _half_note wrote down, only by the private name, and never one that is
    being written now (its writer holds a lock on it). On a drive that is out they wait until it is back."""
    if not DB.exists():
        return
    try:
        con = db()
        rows = con.execute("SELECT path, at FROM halfput").fetchall()
        con.close()
    except (sqlite3.Error, OSError):         # none was ever written down
        return
    for raw, at in rows:
        p = Path(raw)
        if not _HALF.fullmatch(p.name):
            _half_note(p, False)
            continue
        try:
            st = os.lstat(p)
            if stat.S_ISREG(st.st_mode) and st.st_uid == os.getuid():
                fd = os.open(p, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC)
                try:
                    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    os.unlink(p)
                finally:
                    os.close(fd)
            elif stat.S_ISLNK(st.st_mode) and time.time() - at > 60:
                os.unlink(p)
            else:
                continue
            _half_note(p, False)
        except FileNotFoundError:
            if p.parent.is_dir() and time.time() - at > 3600:
                _half_note(p, False)
        except OSError:                      # being written, or not to be reached: another time
            pass


def _name_free(fio, src, folder: Path, leaf: str) -> str:
    """Give src the name `leaf` in `folder`, or "leaf (2)" ... when it is taken; never over anything."""
    for _ in range(100):
        dest = fio._unique(folder, leaf)
        try:
            fio._rename_noreplace(src, dest)
            return str(dest)
        except FileExistsError:
            continue
    raise FileExistsError(errno.EEXIST, "no free name")


def _copy_back(fio, b, ident, folder: Path, leaf: str) -> tuple:
    """Another disk: (where it is now, "") or ("", why). The entry keeps its name and its note in the bin until the whole picture lies
    in its place under its own name, so an end at any moment leaves it in the bin, and a half copy never has a picture's name."""
    name = ident.partition("/")[2]
    try:
        was = os.stat(name, dir_fd=b.ffd, follow_symlinks=False)
        link = os.readlink(name, dir_fd=b.ffd) if stat.S_ISLNK(was.st_mode) else None
        src = -1 if link is not None else os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC, dir_fd=b.ffd)
    except FileNotFoundError:
        return "", "changed"
    except OSError:
        return "", "failed"
    part = folder / (".nyx-" + os.urandom(12).hex() + ".part")
    dst, placed = -1, False
    try:
        if link is None:
            vfs = os.statvfs(folder)
            if vfs.f_blocks and vfs.f_bavail * vfs.f_frsize < was.st_size:
                return "", "room"            # said before the disk is filled to the last byte
        _half_note(part, True)
        if link is not None:
            os.symlink(link, part)
        else:
            dst = os.open(part, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600)
            try:
                fcntl.flock(dst, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except OSError:
                pass
            with open(src, "rb", closefd=False) as fr, open(dst, "wb", closefd=False) as fw:
                shutil.copyfileobj(fr, fw, 4 << 20)
            try:
                shutil.copystat(f"/proc/self/fd/{src}", part)
            except OSError:                  # a stick keeps no permissions; the picture itself is whole
                pass
            os.fsync(dst)
            if os.fstat(dst).st_size != was.st_size:
                return "", "changed" if _bin_why(b, ident) else "failed"
        with _bin_quiet(b):
            why = _bin_why(b, ident)         # still exactly the one that was copied?
            if why:
                return "", why
            dest = _name_free(fio, part, folder, leaf)
            placed = True
            fio._fsync_dir(folder)
            n, own, why = _bin_take(b, ident)
            if n:
                try:
                    os.unlink(own, dir_fd=b.ffd)
                    b.drop_note(n)
                except OSError:
                    _bin_put(b, own, n)
        return dest, ""
    except OSError as e:
        return "", _why(e, folder)
    finally:
        if not placed:
            try:
                os.unlink(part)
            except OSError:
                pass
        for fd in (src, dst):
            if fd >= 0:
                os.close(fd)
        if not os.path.lexists(part):
            _half_note(part, False)


def _put_back(fio, b, ident, dest: Path) -> tuple:
    """Exactly this entry back to where it was: (where it is now, "") or ("", why)."""
    if _drive_out(dest):
        return "", "away"
    try:
        dest.parent.mkdir(parents=True, exist_ok=True)
        same = os.stat(dest.parent).st_dev == os.fstat(b.ffd).st_dev
    except OSError as e:
        return "", "room" if _why(e) == "room" else "away"
    if same:
        with _bin_quiet(b):
            n, own, why = _bin_take(b, ident)
            if why:
                return "", why
            try:
                at = _name_free(fio, f"/proc/self/fd/{b.ffd}/{own}", dest.parent, dest.name)
                b.drop_note(n)
                return at, ""
            except OSError as e:
                _bin_put(b, own, n)
                if e.errno != errno.EXDEV:   # EXDEV: one disk, mounted twice
                    return "", _why(e, dest.parent)
        ident = _bin_mark(b, n)              # taken and given back: its times are new
        if not ident:
            return "", "changed"
    return _copy_back(fio, b, ident, dest.parent, dest.name)


def cmd_restore(args):
    """Put exactly these entries back. "left" says of every other one why it was left alone (see _why)."""
    back, left = [], []
    _halves_clear()
    with _open_trash() as (fio, b):
        if b is not None:
            with _bin_quiet(b) as held:
                if held:
                    _bin_heal(b)
        rows = {r[0]: r for r in _rows_of(fio, b)} if b is not None else {}
        for ident in args:
            row = rows.get(ident.partition("/")[2])
            at, why = "", _bin_shut(fio) if b is None else _bin_why(b, ident) or ("" if row else "bin")
            if not why:
                at, why = _put_back(fio, b, ident, Path(row[1]))
            if why:
                left.append({"id": ident, "why": why})
            else:
                back.append(at)
    if back:
        con = db()
        todo = []
        for p in back:
            try:
                todo.append((p, os.stat(p)))
            except OSError:
                pass
        _index_paths(con, todo, progress=False)
        _changed()
    out({"ok": True, "restored": len(back), "refused": len(left), "left": left, "paths": back})


def cmd_purge(args):
    """Permanent delete of exactly the Trash entries that were shown. Only called after the person confirmed it."""
    left = []
    with _open_trash() as (fio, b):
        for ident in args:
            if b is None:
                left.append({"id": ident, "why": _bin_shut(fio)})
                continue
            with _bin_quiet(b):
                name, own, why = _bin_take(b, ident)      # a folder is refused, a link goes as a link
                if not why:
                    try:
                        os.unlink(own, dir_fd=b.ffd)
                        b.drop_note(name)
                    except OSError as e:
                        _bin_put(b, own, name)
                        why = _why(e)
            if why:
                left.append({"id": ident, "why": why})
    out({"ok": True, "purged": len(args) - len(left), "refused": len(left), "left": left})


# ── import ──────────────────────────────────────────────────────────────────
def _quick_sig(p: Path, size: int) -> str:
    h = hashlib.sha1(str(size).encode())
    with open(p, "rb") as f:
        h.update(f.read(65536))
    return h.hexdigest()


def cmd_import(args):
    """import <src file|folder> [dest root]   copies (never moves) into <dest>/YYYY/YYYY-MM-DD by the date taken,
    skips what the library already has. Streams {"done","total","name"} lines, ends with {"ok":true,...}."""
    _idle()
    c = cfg()
    why = _safe.unreadable(CFG)
    if why:                                          # said before anything is copied
        out({"ok": False, "error": why})
        return
    src = Path(args[0])
    dest_root = Path(args[1]) if len(args) > 1 and args[1] else Path(c["import_dir"])
    if not src.exists():
        out({"ok": False, "error": "Nothing at " + str(src)}); return
    files = [src] if src.is_file() else [Path(p) for p in walk([str(src)])]
    files = [f for f in files if f.suffix.lower() in IMG | VID]
    con = db()
    sizes = {}
    for p, sz in con.execute("SELECT path, size FROM items"):
        sizes.setdefault(sz, []).append(p)
    copied, skipped, failed = [], 0, 0
    total = len(files)
    out({"done": 0, "total": total, "name": ""})
    for i, f in enumerate(files, 1):
        try:
            st = f.stat()
            sig = None
            dup = False
            for other in sizes.get(st.st_size, []):
                try:
                    sig = sig or _quick_sig(f, st.st_size)
                    if _quick_sig(Path(other), st.st_size) == sig:
                        dup = True; break
                except OSError:
                    continue
            if dup:
                skipped += 1
            else:
                row = index_one(str(f), st)
                d = datetime.fromtimestamp(row[5])
                tgt = dest_root / f"{d:%Y}" / f"{d:%Y-%m-%d}"
                tgt.mkdir(parents=True, exist_ok=True)
                dst = tgt / f.name
                k = 2
                while dst.exists():
                    dst = tgt / f"{f.stem} ({k}){f.suffix}"; k += 1
                shutil.copy2(f, dst)
                copied.append(str(dst))
                sizes.setdefault(st.st_size, []).append(str(dst))
        except (OSError, ValueError):                # ValueError: a folder name in the settings that can be none
            failed += 1
        if i % 5 == 0 or i == total:
            out({"done": i, "total": total, "name": f.name})
    if copied:
        if not any(str(dest_root) == r or str(dest_root).startswith(r + "/") for r in c["roots"]):
            c["roots"] = c["roots"] + [str(dest_root)]
            why = save_cfg(c)
            if why:
                why = f"The pictures were copied to {dest_root}, but that folder could not be added to the library: {why}"
        todo = []
        for p in copied:
            try:
                todo.append((p, os.stat(p)))
            except OSError:
                pass
        _index_paths(con, todo, progress=False)
        _changed()
    out({"ok": True, "copied": len(copied), "skipped": skipped, "failed": failed, "into": str(dest_root),
         "paths": copied[:2000], "error": why})


def cmd_sources(args):
    """cameras / phones / cards that show up as a DCIM folder"""
    import glob
    uid = os.getuid()
    pats = ["/run/media/*/*/DCIM", f"/run/user/{uid}/gvfs/*/DCIM", f"/run/user/{uid}/gvfs/*/*/DCIM",
            "/media/*/DCIM", "/media/*/*/DCIM", "/mnt/*/DCIM"]
    found = []
    for pt in pats:
        for d in glob.glob(pt):
            if d not in found:
                found.append(d)

    def nm(d):
        base = d.split("/DCIM")[0].rsplit("/", 1)[-1]
        if base.startswith("afc:host="):
            return "iPhone"
        if base.startswith("mtp:host="):
            return base[9:].split("_")[0] or "Phone"
        return base
    out({"ok": True, "sources": [{"path": d, "name": nm(d)} for d in found]})


def cmd_export(args):
    """export <json {dest, mode: original|jpeg, edge}> <path>...   copies into dest; streams lines"""
    _idle()
    o = json.loads(args[0])
    dest = Path(o.get("dest") or (HOME / "Pictures/Exports"))
    dest.mkdir(parents=True, exist_ok=True)
    mode = o.get("mode", "original")
    edge = int(o.get("edge") or 0)
    n = 0
    for raw in args[1:]:
        p = Path(raw)
        try:
            if mode == "original" or p.suffix.lower() in VID:
                dst = dest / p.name
                k = 2
                while dst.exists():
                    dst = dest / f"{p.stem} ({k}){p.suffix}"; k += 1
                shutil.copy2(p, dst)
            else:
                from PIL import Image, ImageOps
                if p.suffix.lower() in HEIF:
                    STATE.mkdir(parents=True, exist_ok=True)
                    tmpd = Path(tempfile.mkdtemp(prefix="ex-", dir=STATE))
                    subprocess.run(["heif-dec", "-q", "95", str(p), str(tmpd / "x.png")], capture_output=True, timeout=120)
                    im = Image.open(next(tmpd.glob("x*.png")))
                    im.load()
                    shutil.rmtree(tmpd, ignore_errors=True)
                else:
                    im = ImageOps.exif_transpose(Image.open(p))
                exif = None
                try:
                    if p.suffix.lower() in HEIF:
                        # Pillow cannot open HEIC: carry its own EXIF block (date, place, camera) across
                        with open(p, "rb") as f:
                            head = f.read(1 << 20)
                        for sig in (b"MM\x00\x2a", b"II\x2a\x00"):
                            j = head.find(sig)
                            if j >= 0:
                                exif = Image.Exif()
                                exif.load(head[j:])
                                break
                    else:
                        exif = Image.open(p).getexif()
                    if exif is not None:
                        exif[0x0112] = 1          # the pixels are upright now
                except Exception:
                    exif = None
                im = im.convert("RGB")
                if edge:
                    im.thumbnail((edge, edge))
                dst = dest / (p.stem + ".jpg")
                k = 2
                while dst.exists():
                    dst = dest / f"{p.stem} ({k}).jpg"; k += 1
                im.save(dst, "JPEG", quality=90, exif=exif.tobytes() if exif else b"")
            n += 1
            out({"done": n, "total": len(args) - 1, "name": p.name})
        except Exception as e:  # noqa: BLE001
            out({"done": n, "total": len(args) - 1, "name": p.name, "error": str(e)[:120]})
    out({"ok": True, "exported": n, "into": str(dest)})


# ── places ──────────────────────────────────────────────────────────────────
def cmd_places(args):
    con = db()
    rows = con.execute("""SELECT place, country, COUNT(*), MAX(taken), MIN(taken), avg(lat), avg(lon),
        (SELECT i2.path FROM items i2 WHERE i2.place=i.place AND i2.country=i.country ORDER BY i2.taken DESC LIMIT 1)
        FROM items i WHERE lat IS NOT NULL AND path NOT IN (SELECT path FROM hidden)
        GROUP BY place, country ORDER BY COUNT(*) DESC""").fetchall()
    res = []
    for r in rows:
        t = con.execute("SELECT th FROM items WHERE path=?", (r[7],)).fetchone()
        res.append({"place": r[0], "country": r[1], "n": r[2], "last": r[3], "first": r[4], "lat": r[5], "lon": r[6],
                    "cover": r[7], "th": thumb_file(t[0]) if t and t[0] else ""})
    countries = {}
    for p in res:
        if p["country"]:
            countries[p["country"]] = countries.get(p["country"], 0) + p["n"]
    out({"ok": True, "places": res,
         "countries": [{"country": k, "n": v} for k, v in sorted(countries.items(), key=lambda kv: -kv[1])]})


def cmd_geocode(args):
    """re-name every located picture (after the places table changed)"""
    con = db()
    rows = con.execute("SELECT path, lat, lon FROM items WHERE lat IS NOT NULL").fetchall()
    for p, la, lo in rows:
        pl, co = geocode(la, lo)
        con.execute("UPDATE items SET place=?, country=? WHERE path=?", (pl, co, p))
    con.commit()
    if rows:
        _changed()
    out({"ok": True, "n": len(rows)})


# ── people (the phone's Photos.sqlite, read-only, schema-driven) ───────────
def _people_db():
    c = cfg()
    cands = ([Path(c["people_db"])] if c.get("people_db") else [])
    for r in c["roots"]:
        cands += [Path(r) / "Pictures/iPhone-pick/meta/Photos.sqlite", Path(r) / "meta/Photos.sqlite"]
    for p in cands:
        if p.is_file():
            return p
    return None


def _pcon(p: Path):
    return sqlite3.connect(f"file:{p}?mode=ro", uri=True, timeout=10)


def _asset_path(roots, directory, filename):
    for r in roots:
        for base in (Path(r), Path(r) / "files", Path(r) / "Pictures/iPhone-pick/files"):
            f = base / (directory or "") / (filename or "")
            if f.is_file():
                return str(f)
    return ""


def _best_face(con, pid, roots):
    rows = con.execute("""SELECT a.ZDIRECTORY, a.ZFILENAME, f.ZCENTERX, f.ZCENTERY, f.ZSIZE
        FROM ZDETECTEDFACE f JOIN ZASSET a ON a.Z_PK=f.ZASSETFORFACE
        WHERE f.ZPERSONFORFACE=? AND COALESCE(f.ZHIDDEN,0)=0 AND COALESCE(a.ZTRASHEDSTATE,0)=0 AND f.ZCENTERX IS NOT NULL
        ORDER BY f.ZSIZE DESC, a.ZDATECREATED DESC LIMIT 60""", (pid,)).fetchall()
    for d, fn, cx, cy, sz in rows:
        path = _asset_path(roots, d, fn)
        if path:
            return {"path": path, "cx": cx, "cy": cy, "size": sz}
    return None


def _avatar_file(pid) -> Path:
    return THUMBS / f"face-{pid}.jpg"


def _make_avatar(pid, face) -> str:
    dst = _avatar_file(pid)
    if dst.exists():
        return str(dst)
    CACHE.mkdir(parents=True, exist_ok=True)
    tmpd = Path(tempfile.mkdtemp(prefix="fa-", dir=CACHE))
    try:
        from PIL import Image, ImageOps
        p = Path(face["path"])
        if p.suffix.lower() in HEIF:
            subprocess.run(["heif-dec", "-q", "90", str(p), str(tmpd / "x.jpg")], capture_output=True, timeout=90)
            im = Image.open(next(tmpd.glob("x*.jpg")))
        else:
            im = ImageOps.exif_transpose(Image.open(p))
        im = im.convert("RGB")
        W, H = im.size
        s = max(0.05, min(1.0, face["size"] or 0.2)) * max(W, H) * 1.6
        x, y = face["cx"] * W, (1 - face["cy"]) * H
        box = (int(max(0, x - s / 2)), int(max(0, y - s / 2)), int(min(W, x + s / 2)), int(min(H, y + s / 2)))
        c = im.crop(box)
        c.thumbnail((240, 240))
        THUMBS.mkdir(parents=True, exist_ok=True)
        c.save(dst, "JPEG", quality=86)
        return str(dst)
    except Exception:
        return ""
    finally:
        shutil.rmtree(tmpd, ignore_errors=True)


def cmd_people(args):
    """named people with how many of their pictures are in the library; avatars only if already made"""
    p = _people_db()
    if not p:
        out({"ok": True, "available": False, "people": []}); return
    try:
        con = _pcon(p)
        rows = con.execute("""SELECT p.Z_PK, COALESCE(NULLIF(p.ZFULLNAME,''), NULLIF(p.ZDISPLAYNAME,'')), p.ZFACECOUNT
            FROM ZPERSON p WHERE COALESCE(NULLIF(p.ZFULLNAME,''), NULLIF(p.ZDISPLAYNAME,'')) IS NOT NULL
            AND p.ZMERGETARGETPERSON IS NULL ORDER BY p.ZFACECOUNT DESC LIMIT 200""").fetchall()
        pc = db()
        pref = {r[0]: r for r in pc.execute("SELECT id, name, hidden, merge_into FROM person_pref")}
        want_hidden = "hidden" in args
        people, byid = [], {}
        for pid, name, n in rows:
            pr = pref.get(pid)
            if pr and pr[3] is not None:
                continue                      # merged into someone else
            hid = bool(pr and pr[2])
            if hid != want_hidden:
                continue
            nm = (pr[1] if pr and pr[1] else name)
            av = _avatar_file(pid)
            e = {"id": pid, "name": nm, "faces": n or 0, "avatar": str(av) if av.exists() else "", "hidden": hid,
                 "merged": []}
            byid[pid] = e; people.append(e)
        for pid, name, n in rows:             # a merged person's faces count toward the person they joined
            pr = pref.get(pid)
            if pr and pr[3] is not None:
                t = pr[3]
                while t in pref and pref[t][3] is not None:
                    t = pref[t][3]
                if t in byid:
                    byid[t]["faces"] += n or 0
                    nm = pr[1] if pr[1] else name
                    byid[t].setdefault("merged", []).append({"id": pid, "name": nm})
        people.sort(key=lambda e: -e["faces"])
        out({"ok": True, "available": True, "people": people})
    except Exception as e:
        out({"ok": False, "available": False, "error": str(e)[:200], "people": []})


def cmd_avatars(args):
    """make the missing face pictures, one line per person as each is ready"""
    _idle()
    p = _people_db()
    if not p:
        out({"ok": True}); return
    con = _pcon(p)
    roots = cfg()["roots"]
    ids = [int(a) for a in args] if args else [r[0] for r in con.execute(
        "SELECT Z_PK FROM ZPERSON WHERE ZMERGETARGETPERSON IS NULL AND COALESCE(NULLIF(ZFULLNAME,''), NULLIF(ZDISPLAYNAME,'')) IS NOT NULL ORDER BY ZFACECOUNT DESC LIMIT 200")]
    for pid in ids:
        if _avatar_file(pid).exists():
            continue
        face = _best_face(con, pid, roots)
        if face:
            a = _make_avatar(pid, face)
            if a:
                out({"id": pid, "avatar": a})
    out({"ok": True})


def _merged_from(con, pid):
    """ids merged into `pid` by the person's own choice (kept in Photos' data; the phone's database is read-only)"""
    ids, todo = [], [pid]
    while todo:
        cur = todo.pop()
        for (i,) in con.execute("SELECT id FROM person_pref WHERE merge_into=?", (cur,)):
            if i not in ids and i != pid:
                ids.append(i); todo.append(i)
    return ids


def cmd_person(args):
    out({"ok": True, "paths": _person_paths(int(args[0])) or []})


def cmd_personpref(args):
    """personpref <id> rename <name> | hide | unhide | merge <target id> | unmerge  (stored in Photos' own data)"""
    pid, act = int(args[0]), args[1]
    con = db()
    con.execute("INSERT OR IGNORE INTO person_pref(id) VALUES(?)", (pid,))
    if act == "rename":
        con.execute("UPDATE person_pref SET name=? WHERE id=?", (args[2].strip() or None, pid))
    elif act in ("hide", "unhide"):
        con.execute("UPDATE person_pref SET hidden=? WHERE id=?", (1 if act == "hide" else 0, pid))
    elif act == "merge":
        tgt = int(args[2])
        if tgt == pid or tgt in _merged_from(con, pid):
            con.close(); out({"ok": False, "error": "Cannot merge a person into themselves."}); return
        con.execute("UPDATE person_pref SET merge_into=? WHERE id=?", (tgt, pid))
    elif act == "unmerge":
        con.execute("UPDATE person_pref SET merge_into=NULL WHERE id=?", (pid,))
    con.commit()
    out({"ok": True, "act": act, "id": pid})


# ── misc ────────────────────────────────────────────────────────────────────
def cmd_config(args):
    c = cfg()
    err = _safe.unreadable(CFG)
    if err:
        pass                                         # shown below; nothing is changed
    elif args and args[0] == "set":
        k, v = args[1], args[2]
        try:
            new = {k: json.loads(v) if k in ("roots", "exclude", "tile", "rail") else v}
        except (ValueError, RecursionError):
            new = {}
        if new and _tidy_cfg(new) == new:
            c.update(new)
            err = save_cfg(c)
        else:
            err = "Photos can not use that value for “%s”." % k
    elif args and args[0] == "addroot":
        r = str(Path(args[1]).expanduser())
        if Path(r).is_dir() and r not in c["roots"]:
            c["roots"].append(r)
            err = save_cfg(c)
    elif args and args[0] == "delroot":
        c["roots"] = [r for r in c["roots"] if r != args[1]]
        err = save_cfg(c)
    if err:
        c = cfg()                                    # what is saved, not what was asked for
    out({"ok": not err, "error": err, "config": {k: c[k] for k in CFG_DEFAULT}, "thumbs": str(THUMBS), "defaults": default_roots()})


def cmd_share(args):
    """one picture: the picture itself on the clipboard; several: their file links (paste into Files, a chat)"""
    if len(args) == 1 and Path(args[0]).suffix.lower() not in VID:
        _viewer_io().cmd_copy(args[0])
        sys.stdout.write("\n")
        return
    from urllib.parse import quote
    body = "".join("file://%s\r\n" % quote(a) for a in args)
    try:
        r = subprocess.run(["wl-copy", "--type", "text/uri-list"], input=body.encode(), timeout=10)
        out({"ok": r.returncode == 0, "n": len(args)})
    except Exception as e:  # noqa: BLE001
        out({"ok": False, "error": str(e)})


def _phone_tool():
    return shutil.which("nyxus-phone") or str(HOME / ".local" / "bin" / "nyxus-phone")


def _phone_link_on() -> bool:
    """Q-014: no KDE Connect call of any kind unless Phone link is switched on (settings.json phone_link_enabled);
    even asking the daemon over D-Bus would start it."""
    try:
        v = _safe.parse_json(_safe.read_bytes(HOME / ".config" / "nyxus" / "settings.json") or b"{}").get("phone_link_enabled")
    except (OSError, ValueError, AttributeError):
        return False
    return v is True or v == "true"


def cmd_phones(args):
    """paired, reachable phones (KDE Connect through nyxus-phone) that can take a file"""
    if not _phone_link_on():
        return out({"ok": False, "phones": [], "pairedOffline": 0, "off": True, "error": "Phone link is off."})
    try:
        r = subprocess.run([_phone_tool(), "status"], capture_output=True, text=True, timeout=15)
        j = json.loads(r.stdout or "{}")
    except Exception:  # noqa: BLE001
        return out({"ok": False, "phones": [], "error": "KDE Connect is not running."})
    ph = [{"id": d["id"], "name": d.get("name") or d["id"]} for d in j.get("devices", [])
          if d.get("paired") and d.get("reachable") and (d.get("capabilities") or {}).get("share", True)]
    paired = [d for d in j.get("devices", []) if d.get("paired")]
    out({"ok": bool(j.get("ok")), "phones": ph, "pairedOffline": max(0, len(paired) - len(ph)),
         "error": "" if j.get("ok") else (j.get("note") or "KDE Connect is not running.")})


def cmd_sendphone(args):
    """send files to a phone: sendphone <device-id> <path>..."""
    dev, files = args[0], args[1:]
    if not _phone_link_on():
        return out({"ok": False, "sent": 0, "of": len(files), "off": True})
    sent = 0
    for f in files:
        try:
            r = subprocess.run([_phone_tool(), "send-file", dev, f], capture_output=True, text=True, timeout=90)
            sent += 1 if r.returncode == 0 else 0
        except Exception:  # noqa: BLE001
            pass
    out({"ok": sent == len(files) and sent > 0, "sent": sent, "of": len(files)})


def cmd_poster(args):
    """a clip's first frame at full size (cached), shown while the clip is paused at its start or has ended"""
    _idle()
    p = Path(args[0])
    try:
        st = p.stat()
    except OSError:
        out({"ok": False, "path": args[0]}); return
    d = CACHE / "posters"
    d.mkdir(parents=True, exist_ok=True)
    dst = d / (hashlib.sha1(f"{p}|{st.st_mtime_ns}|{st.st_size}".encode()).hexdigest()[:24] + ".jpg")
    if not dst.exists():
        tmp = dst.with_suffix(".part.jpg")
        for ss in ("0.4", "0"):
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", ss, "-i", str(p), "-frames:v", "1", "-q:v", "3", str(tmp)],
                           capture_output=True, timeout=60)
            if tmp.exists():
                break
        if tmp.exists():
            os.replace(tmp, dst)
    out({"ok": dst.exists(), "path": args[0], "poster": str(dst) if dst.exists() else ""})


def cmd_prep(args):
    """something Qt can draw for a full-size picture (the original, or viewer-io's cached conversion)"""
    _viewer_io().cmd_prep(args[0])
    sys.stdout.write("\n")


# ── the picture of the day (the Photos widget, WidgetPhotos.qml, which has the answer written down) ─────────
def _drawable(p: Path) -> str:
    """A file Qt can draw for this picture: itself, or the Viewer's own cached conversion. "" when there is none."""
    vio = _viewer_io()
    ext = p.suffix.lower()
    if ext not in vio.CONVERT:
        try:                                          # one damaged file must not cost the widget its day
            from PIL import Image
            with Image.open(p):
                return str(p)
        except ImportError:
            return str(p)
        except Exception:
            return ""
    to = vio.CACHE / (vio._cache_key(p) + (".jpg" if ext in (".heic", ".heif") else ".png"))
    if to.is_file() and to.stat().st_size > 0:
        return str(to)
    return "" if vio._convert(p, to) else str(to)


def _when(p: Path) -> str:
    """The day the picture itself says it was taken, "" when it does not say. (The index has the file's own time then,
    which is the day it was copied here as often as not.)"""
    try:
        if p.suffix.lower() in HEIF:
            taken = heif_meta(p)[2][0]
        else:
            from PIL import Image
            with Image.open(p) as im:
                taken = parse_exif(im.getexif())[0]
        return datetime.fromtimestamp(taken).strftime("%Y-%m-%d") if taken else ""
    except Exception:
        return ""


def cmd_day(args):
    """One picture a day out of the library: the same day gives the same one, and one that comes, goes or is hidden
    changes the choice only when it is the one chosen. Never a clip, never one that is hidden or in Recently Deleted.
    Photographs come before screenshots, the wallpapers Nyxus brings and very small or very long pictures, which take
    their turn only when there is nothing else. It reads: a library that is not there yet is not made here.
    `--not FILE ...`: pictures the widget could not draw although they open here. They are passed over."""
    skip = set(args[1:]) if args and args[0] == "--not" else set()
    day = datetime.now().strftime("%Y-%m-%d")
    if not DB.is_file():
        out({"ok": True, "day": day, "state": "empty"})
        return
    try:
        rows = db().execute("""SELECT path, w, h, place, descr FROM items WHERE kind='photo'
            AND path NOT IN (SELECT path FROM hidden)""").fetchall()
    except sqlite3.DatabaseError as e:               # the widget says so on its own face: no notice for each question
        _safe.log_exc("photos day")
        out({"ok": False, "error": "The library can not be used now (%s)." % e})
        sys.exit(1)
    if not rows:
        out({"ok": True, "day": day, "state": "empty"})
        return

    def second(r):
        w, h = r[1] or 0, r[2] or 0
        return "screenshot" in r[0].lower() or "/Nyxus Wallpapers/" in r[0] or min(w, h) < 480 or max(w, h) > 3 * min(w, h)
    rows.sort(key=lambda r: (second(r), hashlib.sha1((day + "\0" + r[0]).encode("utf-8", "surrogatepass")).digest()))
    for path, w, h, place, descr in rows[:2000]:     # the first that is there and can be drawn
        if path in skip:
            continue
        p = Path(path)
        try:
            shown = _drawable(p) if p.is_file() else ""
        except OSError:
            shown = ""
        if shown:
            out({"ok": True, "day": day, "state": "picture", "path": shown, "file": path, "title": descr or p.stem,
                 "date": _when(p), "place": place or "", "w": w or 0, "h": h or 0})
            return
    out({"ok": False, "error": "None of the library's pictures could be opened."})


def cmd_wallpaper(args):
    _viewer_io().cmd_wallpaper(args[0])
    sys.stdout.write("\n")


def cmd_pickdir(args):
    title = args[0] if args else "Choose a folder"
    for cmd in (["zenity", "--file-selection", "--directory", "--title", title],
                ["kdialog", "--getexistingdirectory", str(HOME)]):
        if shutil.which(cmd[0]):
            r = subprocess.run(cmd, capture_output=True, text=True)
            out({"ok": bool(r.stdout.strip()), "path": r.stdout.strip()}); return
    out({"ok": False, "path": "", "error": "No folder chooser is installed."})


def cmd_stats(args):
    """the library at a glance: by year, by kind, by camera, storage"""
    con = db()
    years = con.execute("""SELECT strftime('%Y', taken, 'unixepoch','localtime') y, COUNT(*) FROM items
        GROUP BY y ORDER BY y""").fetchall()
    kinds = con.execute("SELECT kind, COUNT(*), SUM(size) FROM items GROUP BY kind").fetchall()
    exts = con.execute("""SELECT lower(substr(path, length(rtrim(path, replace(path, '.', ''))))) e, COUNT(*)
        FROM items GROUP BY e ORDER BY COUNT(*) DESC LIMIT 8""").fetchall()
    tb = sum(f.stat().st_size for f in THUMBS.glob("*.jpg")) if THUMBS.is_dir() else 0
    out({"ok": True, "years": [{"y": y, "n": n} for y, n in years],
         "kinds": [{"kind": k, "n": n, "size": s or 0} for k, n, s in kinds],
         "exts": [{"ext": e, "n": n} for e, n in exts], "thumbBytes": tb})


CMDS = {k[4:]: v for k, v in list(globals().items()) if k.startswith("cmd_")}

if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in CMDS:
        out({"ok": False, "error": "commands: " + " ".join(sorted(CMDS))}); sys.exit(2)
    try:
        CMDS[sys.argv[1]](sys.argv[2:])
    except sqlite3.DatabaseError as e:               # damaged, closed to us, or busy: it is never made anew
        why = f"The library can not be used now ({e}). {_safe._shown(DB)} was left as it is."
        _safe.log_exc("photos " + sys.argv[1])
        if "locked" not in str(e) and "busy" not in str(e):
            _safe.tell("Photos", why)
        out({"ok": False, "error": why})
        sys.exit(1)
