#!/usr/bin/env python3
"""Photos library backend for Viewer.qml (the Photos app).

SQLite index of every picture / clip under the library roots, a thumbnail cache, EXIF + GPS
reader, favourites, albums, trash view (freedesktop Trash, restore from it), import, places
clusters and the phone's People database (SCHEMA-driven, read-only). Every command prints ONE
JSON document on stdout.  The pictures themselves are never modified here.
"""
from __future__ import annotations

import hashlib
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path

HOME = Path.home()
DATA = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share")
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or HOME / ".cache") / "nyxus" / "photos"
STATE = DATA / "nyxus" / "photos"
DB = STATE / "index.db"
CFG = STATE / "config.json"
THUMBS = CACHE / "thumbs"
TRASH_FILES = DATA / "Trash/files"
TRASH_INFO = DATA / "Trash/info"
IMG = {".png", ".jpg", ".jpeg", ".gif", ".bmp", ".webp", ".tif", ".tiff", ".avif", ".heic", ".heif", ".jxl", ".svg"}
VID = {".mp4", ".mov", ".m4v", ".mkv", ".webm", ".avi", ".3gp"}
DEFAULT_ROOT = str(HOME / "Pictures")
LIB_DEFAULT = str(HOME / "Pictures/GDrive-Photos")
PEOPLE_DB_CANDIDATES = [HOME / ".cache/vigil/create/photosdb/recovered.sqlite"]
APPLE_EPOCH = 978307200
THUMB_EDGE = 360


def out(o):
    sys.stdout.write(json.dumps(o, separators=(",", ":")))
    sys.stdout.write("\n")


def cfg() -> dict:
    c = {"roots": [], "import_dir": str(HOME / "Pictures/Imported"), "people_db": ""}
    try:
        c.update(json.loads(CFG.read_text()))
    except Exception:
        pass
    if not c["roots"]:
        c["roots"] = [LIB_DEFAULT] if Path(LIB_DEFAULT).is_dir() else [DEFAULT_ROOT]
    return c


def save_cfg(c: dict):
    STATE.mkdir(parents=True, exist_ok=True)
    CFG.write_text(json.dumps(c))


def db() -> sqlite3.Connection:
    STATE.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(DB, timeout=20)
    con.execute("PRAGMA journal_mode=WAL")
    con.executescript("""
    CREATE TABLE IF NOT EXISTS items(path TEXT PRIMARY KEY, mtime REAL, size INTEGER, w INTEGER, h INTEGER,
        taken REAL, lat REAL, lon REAL, cam TEXT, kind TEXT, dur REAL, th TEXT, added REAL, descr TEXT DEFAULT '');
    CREATE INDEX IF NOT EXISTS i_taken ON items(taken);
    CREATE TABLE IF NOT EXISTS fav(path TEXT PRIMARY KEY);
    CREATE TABLE IF NOT EXISTS albums(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT UNIQUE, created REAL);
    CREATE TABLE IF NOT EXISTS album_items(album INTEGER, path TEXT, added REAL, PRIMARY KEY(album, path));
    CREATE TABLE IF NOT EXISTS edits(copy TEXT PRIMARY KEY, orig TEXT);
    """)
    return con


def thumb_name(path: str, mtime: float) -> str:
    return hashlib.sha1(f"{path}|{int(mtime)}".encode()).hexdigest()[:20]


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


def read_exif(im):
    """-> (taken_epoch|None, lat, lon, camera)"""
    taken = lat = lon = None
    cam = ""
    try:
        ex = im.getexif()
        ifd = ex.get_ifd(0x8769)
        s = ifd.get(0x9003) or ifd.get(0x9004) or ex.get(0x0132)
        if s:
            taken = datetime.strptime(str(s)[:19], "%Y:%m:%d %H:%M:%S").timestamp()
        make, model = str(ex.get(0x010F, "")).strip(), str(ex.get(0x0110, "")).strip()
        cam = model if model.startswith(make) else (make + " " + model).strip()
        g = ex.get_ifd(0x8825)
        if g and 2 in g and 4 in g:
            lat, lon = _dms(g[2], g.get(1)), _dms(g[4], g.get(3))
    except Exception:
        pass
    return taken, lat, lon, cam


def open_pil(p: Path):
    from PIL import Image, ImageOps  # noqa
    ext = p.suffix.lower()
    if ext in (".heic", ".heif", ".avif", ".jxl"):
        tmp = Path(tempfile.mkdtemp(prefix="ph-"))
        try:
            dst = tmp / "o.png"
            subprocess.run(["heif-dec", str(p), str(dst)], capture_output=True, timeout=60)
            if not dst.exists():
                dst = next(tmp.glob("o*.png"), dst)
            im = Image.open(dst)
            im.load()
            return im
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
    return Image.open(p)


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
                if abs(rot) in (90, 270):
                    w, h = h, w
        dur = float(j.get("format", {}).get("duration", 0) or 0)
        tags = j.get("format", {}).get("tags", {}) or {}
        taken = None
        ct = tags.get("creation_time")
        if ct:
            try:
                taken = datetime.fromisoformat(ct.replace("Z", "+00:00")).timestamp()
            except Exception:
                pass
        return w, h, dur, taken
    except Exception:
        return 0, 0, 0.0, None


def make_thumb(path: str, mtime: float, kind: str) -> str:
    name = thumb_name(path, mtime)
    dst = THUMBS / f"{name}.jpg"
    if dst.exists():
        return name
    THUMBS.mkdir(parents=True, exist_ok=True)
    tmp = THUMBS / f"{name}.tmp{os.getpid()}.jpg"
    try:
        from PIL import Image, ImageOps
        if kind == "video":
            fr = THUMBS / f"{name}.tmpv{os.getpid()}.png"
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", "0.5", "-i", path, "-frames:v", "1", str(fr)],
                           capture_output=True, timeout=40)
            if not fr.exists():
                subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-frames:v", "1", str(fr)],
                               capture_output=True, timeout=40)
            im = Image.open(fr)
            im.load()
            fr.unlink(missing_ok=True)
        else:
            im = open_pil(Path(path))
            if path.lower().endswith((".jpg", ".jpeg")):
                im.draft("RGB", (THUMB_EDGE * 2, THUMB_EDGE * 2))
            im = ImageOps.exif_transpose(im)
        if getattr(im, "n_frames", 1) > 1:
            im.seek(0)
        im = im.convert("RGBA") if im.mode in ("P", "LA", "RGBA") else im.convert("RGB")
        if im.mode == "RGBA":
            bg = Image.new("RGB", im.size, (24, 24, 28))
            bg.paste(im, mask=im.split()[3])
            im = bg
        im.thumbnail((THUMB_EDGE, THUMB_EDGE))
        im.save(tmp, "JPEG", quality=84)
        os.replace(tmp, dst)
        return name
    except Exception:
        tmp.unlink(missing_ok=True)
        return ""


def index_one(p: str, st: os.stat_result):
    pp = Path(p)
    ext = pp.suffix.lower()
    kind = "video" if ext in VID else "photo"
    w = h = 0
    taken = lat = lon = None
    cam = ""
    dur = 0.0
    try:
        if kind == "video":
            w, h, dur, taken = probe_video(pp)
        else:
            im = open_pil(pp)
            w, h = im.size
            taken, lat, lon, cam = read_exif(im)
            try:
                o = im.getexif().get(0x0112, 1)
                if o in (5, 6, 7, 8):
                    w, h = h, w
            except Exception:
                pass
    except Exception:
        pass
    if taken is None:
        taken = st.st_mtime
    th = make_thumb(p, st.st_mtime, kind)
    return (p, st.st_mtime, st.st_size, w, h, taken, lat, lon, cam, kind, dur, th)


def walk(roots):
    for r in roots:
        for dp, dn, fn in os.walk(r):
            dn[:] = [d for d in dn if not d.startswith(".")]
            for f in fn:
                e = os.path.splitext(f)[1].lower()
                if e in IMG or e in VID:
                    yield os.path.join(dp, f)


def cmd_scan(args):
    c = cfg()
    con = db()
    known = {r[0]: r[1] for r in con.execute("SELECT path, mtime FROM items")}
    seen = set()
    todo = []
    for p in walk(c["roots"]):
        seen.add(p)
        try:
            st = os.stat(p)
        except OSError:
            continue
        if known.get(p) != st.st_mtime:
            todo.append((p, st))
    now = time.time()
    added = 0
    with ThreadPoolExecutor(max_workers=min(8, os.cpu_count() or 2)) as ex:
        for row in ex.map(lambda t: index_one(*t), todo):
            con.execute("""INSERT INTO items(path,mtime,size,w,h,taken,lat,lon,cam,kind,dur,th,added)
                VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT(path) DO UPDATE SET mtime=excluded.mtime,
                size=excluded.size,w=excluded.w,h=excluded.h,taken=excluded.taken,lat=excluded.lat,lon=excluded.lon,
                cam=excluded.cam,kind=excluded.kind,dur=excluded.dur,th=excluded.th""", row + (now,))
            added += 1
            if added % 200 == 0:
                con.commit()
    gone = [p for p in known if p not in seen]
    for p in gone:
        con.execute("DELETE FROM items WHERE path=?", (p,))
    con.commit()
    total = con.execute("SELECT COUNT(*) FROM items").fetchone()[0]
    out({"ok": True, "added": added, "removed": len(gone), "total": total, "roots": c["roots"]})


# ── queries ─────────────────────────────────────────────────────────────────
MONTHS = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october",
          "november", "december"]


def search_clause(q: str):
    """free text -> (sql, params). Understands words, 2026, 2026-11, 'november 2026', 'video', 'fav',
    'screenshot', 'panorama', 'portrait', 'landscape', 'gps', camera names."""
    where, par = [], []
    for tok in q.lower().split():
        if tok.isdigit() and len(tok) == 4:
            where.append("strftime('%Y', taken, 'unixepoch','localtime')=?"); par.append(tok)
        elif len(tok) == 7 and tok[4] == "-" and tok[:4].isdigit() and tok[5:].isdigit():
            where.append("strftime('%Y-%m', taken, 'unixepoch','localtime')=?"); par.append(tok)
        elif len(tok) == 10 and tok[4] == "-" and tok[7] == "-":
            where.append("strftime('%Y-%m-%d', taken, 'unixepoch','localtime')=?"); par.append(tok)
        elif tok in MONTHS or tok[:3] in [m[:3] for m in MONTHS] and len(tok) >= 3 and tok[:3].isalpha():
            idx = next((i for i, m in enumerate(MONTHS) if m.startswith(tok[:3])), None)
            if idx is not None and MONTHS[idx].startswith(tok):
                where.append("strftime('%m', taken, 'unixepoch','localtime')=?"); par.append("%02d" % (idx + 1)); continue
            where.append("(lower(path) LIKE ? OR lower(cam) LIKE ? OR lower(descr) LIKE ?)"); par += [f"%{tok}%"] * 3
        elif tok in ("video", "videos", "clip", "clips"):
            where.append("kind='video'")
        elif tok in ("photo", "photos", "picture", "pictures"):
            where.append("kind='photo'")
        elif tok in ("fav", "favorite", "favorites", "favourite", "favourites"):
            where.append("path IN (SELECT path FROM fav)")
        elif tok == "screenshot" or tok == "screenshots":
            where.append("lower(path) LIKE '%screenshot%'")
        elif tok in ("panorama", "panoramas"):
            where.append("w >= 3*h AND h>0")
        elif tok in ("portrait", "tall"):
            where.append("h > w")
        elif tok in ("landscape", "wide"):
            where.append("w > h")
        elif tok in ("gps", "located", "geotagged"):
            where.append("lat IS NOT NULL")
        elif tok == "edited":
            where.append("path IN (SELECT copy FROM edits)")
        else:
            where.append("(lower(path) LIKE ? OR lower(cam) LIKE ? OR lower(descr) LIKE ?)"); par += [f"%{tok}%"] * 3
    return " AND ".join(where) if where else "1", par


def cmd_list(args):
    q = json.loads(args[0]) if args else {}
    con = db()
    sec = q.get("section", "all")
    w, par = ["1"], []
    if sec == "fav":
        w.append("path IN (SELECT path FROM fav)")
    elif sec == "videos":
        w.append("kind='video'")
    elif sec == "recent":
        w.append("added >= ?"); par.append(time.time() - 14 * 86400)
    elif sec == "screens":
        w.append("lower(path) LIKE '%screenshot%'")
    elif sec == "pano":
        w.append("w >= 3*h AND h>0")
    elif sec == "places":
        w.append("lat IS NOT NULL")
        if q.get("cell"):
            la, lo = q["cell"]
            w.append("round(lat,1)=? AND round(lon,1)=?"); par += [la, lo]
    elif sec == "album":
        w.append("path IN (SELECT path FROM album_items WHERE album=?)"); par.append(int(q["album"]))
    elif sec == "folder":
        w.append("path LIKE ? || '/%' AND instr(substr(path, length(?)+2), '/')=0"); par += [q["folder"], q["folder"]]
    elif sec == "paths":
        ps = q.get("paths", [])
        w.append("path IN (%s)" % ",".join("?" * len(ps))); par += ps
    if q.get("q"):
        s, p = search_clause(q["q"]); w.append(s); par += p
    if q.get("from"):
        w.append("taken >= ?"); par.append(q["from"])
    if q.get("to"):
        w.append("taken < ?"); par.append(q["to"])
    order = "taken ASC" if q.get("asc") else "taken DESC"
    lim = int(q.get("limit", 200000))
    rows = con.execute(f"""SELECT path,taken,w,h,kind,dur,th,(path IN (SELECT path FROM fav)),lat,lon
        FROM items WHERE {' AND '.join(w)} ORDER BY {order}, path LIMIT ?""", par + [lim]).fetchall()
    out({"ok": True, "total": len(rows), "items": [list(r[:5]) + [round(r[5] or 0, 1), r[6], int(r[7]), r[8], r[9]] for r in rows]})


def cmd_counts(args):
    con = db()
    g = lambda s, *a: con.execute(s, a).fetchone()[0]
    out({"ok": True, "all": g("SELECT COUNT(*) FROM items"),
         "fav": g("SELECT COUNT(*) FROM items WHERE path IN (SELECT path FROM fav)"),
         "videos": g("SELECT COUNT(*) FROM items WHERE kind='video'"),
         "places": g("SELECT COUNT(*) FROM items WHERE lat IS NOT NULL"),
         "screens": g("SELECT COUNT(*) FROM items WHERE lower(path) LIKE '%screenshot%'"),
         "pano": g("SELECT COUNT(*) FROM items WHERE w>=3*h AND h>0"),
         "recent": g("SELECT COUNT(*) FROM items WHERE added>=?", time.time() - 14 * 86400),
         "trash": len(_trash_rows()),
         "size": g("SELECT COALESCE(SUM(size),0) FROM items"),
         "first": g("SELECT COALESCE(MIN(taken),0) FROM items"), "last": g("SELECT COALESCE(MAX(taken),0) FROM items"),
         "cams": [r[0] for r in con.execute("SELECT cam FROM items WHERE cam!='' GROUP BY cam ORDER BY COUNT(*) DESC LIMIT 6")]})


def cmd_info(args):
    con = db()
    p = args[0]
    r = con.execute("SELECT w,h,taken,lat,lon,cam,kind,dur,descr,size FROM items WHERE path=?", (p,)).fetchone()
    albums = [{"id": a, "name": n} for a, n in con.execute(
        "SELECT a.id,a.name FROM albums a JOIN album_items i ON i.album=a.id WHERE i.path=?", (p,))]
    fav = bool(con.execute("SELECT 1 FROM fav WHERE path=?", (p,)).fetchone())
    orig = con.execute("SELECT orig FROM edits WHERE copy=?", (p,)).fetchone()
    copies = [x[0] for x in con.execute("SELECT copy FROM edits WHERE orig=?", (p,))]
    out({"ok": True, "indexed": bool(r), "fav": fav, "albums": albums, "orig": orig[0] if orig else "", "copies": copies,
         "descr": r[8] if r else "", "cam": r[5] if r else "", "kind": r[6] if r else "photo", "dur": r[7] if r else 0,
         "lat": r[3] if r else None, "lon": r[4] if r else None, "taken": r[2] if r else None})


# ── favourites / albums / description ───────────────────────────────────────
def cmd_fav(args):
    con = db()
    on = args[0] == "1"
    for p in args[1:]:
        if on:
            con.execute("INSERT OR IGNORE INTO fav VALUES(?)", (p,))
        else:
            con.execute("DELETE FROM fav WHERE path=?", (p,))
    con.commit()
    out({"ok": True})


def cmd_albums(args):
    con = db()
    rows = con.execute("""SELECT a.id,a.name,COUNT(i.path),
        (SELECT th FROM items WHERE path=(SELECT path FROM album_items WHERE album=a.id ORDER BY added DESC LIMIT 1)),
        (SELECT group_concat(th,',') FROM (SELECT it.th FROM album_items ai JOIN items it ON it.path=ai.path
            WHERE ai.album=a.id ORDER BY ai.added DESC LIMIT 4))
        FROM albums a LEFT JOIN album_items i ON i.album=a.id GROUP BY a.id ORDER BY a.name COLLATE NOCASE""").fetchall()
    out({"ok": True, "albums": [{"id": r[0], "name": r[1], "n": r[2], "th": (r[4] or "").split(",") if r[4] else []} for r in rows]})


def cmd_album(args):
    con = db()
    act = args[0]
    if act == "create":
        name = args[1].strip() or "Untitled"
        try:
            cur = con.execute("INSERT INTO albums(name,created) VALUES(?,?)", (name, time.time()))
            aid = cur.lastrowid
        except sqlite3.IntegrityError:
            aid = con.execute("SELECT id FROM albums WHERE name=?", (name,)).fetchone()[0]
        for p in args[2:]:
            con.execute("INSERT OR IGNORE INTO album_items VALUES(?,?,?)", (aid, p, time.time()))
        con.commit(); out({"ok": True, "id": aid, "name": name}); return
    aid = int(args[1])
    if act == "add":
        for p in args[2:]:
            con.execute("INSERT OR IGNORE INTO album_items VALUES(?,?,?)", (aid, p, time.time()))
    elif act == "remove":
        for p in args[2:]:
            con.execute("DELETE FROM album_items WHERE album=? AND path=?", (aid, p))
    elif act == "rename":
        try:
            con.execute("UPDATE albums SET name=? WHERE id=?", (args[2].strip() or "Untitled", aid))
        except sqlite3.IntegrityError:
            con.close(); out({"ok": False, "error": "An album with that name exists"}); return
    elif act == "delete":
        con.execute("DELETE FROM album_items WHERE album=?", (aid,))
        con.execute("DELETE FROM albums WHERE id=?", (aid,))
    con.commit()
    out({"ok": True})


def cmd_describe(args):
    con = db()
    con.execute("UPDATE items SET descr=? WHERE path=?", (args[1], args[0]))
    con.commit()
    out({"ok": True})


def cmd_link(args):
    con = db()
    con.execute("INSERT OR REPLACE INTO edits VALUES(?,?)", (args[0], args[1]))
    con.commit()
    out({"ok": True})


def cmd_folders(args):
    con = db()
    d = {}
    for p, th in con.execute("SELECT path, th FROM items ORDER BY taken DESC"):
        f = os.path.dirname(p)
        e = d.setdefault(f, [0, []])
        e[0] += 1
        if len(e[1]) < 4:
            e[1].append(th)
    rows = [{"folder": f, "name": os.path.basename(f) or f, "n": v[0], "th": v[1]} for f, v in d.items()]
    rows.sort(key=lambda r: r["name"].lower())
    out({"ok": True, "folders": rows})


# ── thumbs ──────────────────────────────────────────────────────────────────
def cmd_thumbs(args):
    con = db()
    made = 0
    for p in args:
        r = con.execute("SELECT mtime,kind FROM items WHERE path=?", (p,)).fetchone()
        try:
            mt = r[0] if r else os.stat(p).st_mtime
        except OSError:
            continue
        kind = r[1] if r else ("video" if Path(p).suffix.lower() in VID else "photo")
        th = make_thumb(p, mt, kind)
        if th and r:
            con.execute("UPDATE items SET th=? WHERE path=?", (th, p))
        made += bool(th)
    con.commit()
    out({"ok": True, "made": made})


# ── trash ───────────────────────────────────────────────────────────────────
def _trash_rows():
    rows = []
    if not TRASH_INFO.is_dir():
        return rows
    for f in TRASH_INFO.glob("*.trashinfo"):
        try:
            txt = f.read_text()
            path = date = ""
            for ln in txt.splitlines():
                if ln.startswith("Path="):
                    from urllib.parse import unquote
                    path = unquote(ln[5:])
                elif ln.startswith("DeletionDate="):
                    date = ln[13:]
            name = f.name[:-10]
            if Path(path).suffix.lower() not in IMG | VID:
                continue
            stored = TRASH_FILES / name
            if not stored.exists():
                continue
            ts = datetime.strptime(date[:19], "%Y-%m-%dT%H:%M:%S").timestamp() if date else stored.stat().st_mtime
            rows.append((name, path, str(stored), ts))
        except Exception:
            continue
    rows.sort(key=lambda r: -r[3])
    return rows


def cmd_trashlist(args):
    rows = _trash_rows()
    out({"ok": True, "items": [{"id": n, "orig": p, "stored": s, "when": t, "days": max(0, 30 - int((time.time() - t) / 86400))}
                               for n, p, s, t in rows]})


def cmd_restore(args):
    ok = 0
    for n in args:
        info = TRASH_INFO / f"{n}.trashinfo"
        stored = TRASH_FILES / n
        row = next((r for r in _trash_rows() if r[0] == n), None)
        if not row:
            continue
        dest = Path(row[1])
        dest.parent.mkdir(parents=True, exist_ok=True)
        if dest.exists():
            dest = dest.with_name(f"{dest.stem} (restored){dest.suffix}")
        try:
            shutil.move(str(stored), str(dest))
            info.unlink(missing_ok=True)
            ok += 1
        except OSError:
            pass
    out({"ok": True, "restored": ok})


def cmd_purge(args):
    """Permanent delete of items in the Trash. The caller (a confirm sheet) has the person's OK."""
    n = 0
    for name in args:
        if "/" in name or name.startswith("."):
            continue
        for f in (TRASH_FILES / name, TRASH_INFO / f"{name}.trashinfo"):
            try:
                f.unlink()
            except OSError:
                pass
        n += 1
    out({"ok": True, "purged": n})


# ── import ──────────────────────────────────────────────────────────────────
def cmd_import(args):
    c = cfg()
    src = Path(args[0])
    dest_root = Path(args[1]) if len(args) > 1 and args[1] else Path(c["import_dir"])
    if not src.exists():
        out({"ok": False, "error": "Nothing at " + str(src)}); return
    files = [src] if src.is_file() else [Path(p) for p in walk([str(src)])]
    con = db()
    have = {(r[0], r[1]) for r in con.execute("SELECT size, taken FROM items")}
    copied = skipped = 0
    first = ""
    for f in files:
        try:
            st = f.stat()
            if (st.st_size, st.st_mtime) in have:
                skipped += 1; continue
            d = datetime.fromtimestamp(st.st_mtime)
            tgt = dest_root / f"{d:%Y}" / f"{d:%Y-%m-%d}"
            tgt.mkdir(parents=True, exist_ok=True)
            dst = tgt / f.name
            k = 1
            while dst.exists():
                if dst.stat().st_size == st.st_size:
                    break
                dst = tgt / f"{f.stem} ({k}){f.suffix}"; k += 1
            if dst.exists():
                skipped += 1; continue
            shutil.copy2(f, dst)
            copied += 1
            first = first or str(dst)
        except OSError:
            skipped += 1
    out({"ok": True, "copied": copied, "skipped": skipped, "into": str(dest_root), "first": first})


# ── places ──────────────────────────────────────────────────────────────────
def cmd_places(args):
    con = db()
    rows = con.execute("""SELECT round(lat,1), round(lon,1), COUNT(*), MAX(taken), MIN(th), avg(lat), avg(lon)
        FROM items WHERE lat IS NOT NULL GROUP BY round(lat,1), round(lon,1) ORDER BY COUNT(*) DESC""").fetchall()
    out({"ok": True, "places": [{"cell": [r[0], r[1]], "n": r[2], "last": r[3], "th": r[4], "lat": r[5], "lon": r[6]} for r in rows]})


# ── people (the phone's Photos.sqlite, read-only, schema-driven) ───────────
def _people_db():
    c = cfg()
    cands = ([Path(c["people_db"])] if c["people_db"] else []) + PEOPLE_DB_CANDIDATES
    for p in cands:
        if p.is_file():
            return p
    for r in c["roots"]:
        for m in Path(r).glob("**/meta/Photos.sqlite"):
            return m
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


def cmd_people(args):
    p = _people_db()
    if not p:
        out({"ok": True, "available": False, "people": []}); return
    try:
        con = _pcon(p)
        rows = con.execute("""SELECT p.Z_PK, COALESCE(NULLIF(p.ZFULLNAME,''), NULLIF(p.ZDISPLAYNAME,'')), p.ZFACECOUNT
            FROM ZPERSON p WHERE COALESCE(NULLIF(p.ZFULLNAME,''), NULLIF(p.ZDISPLAYNAME,'')) IS NOT NULL
            AND p.ZMERGETARGETPERSON IS NULL ORDER BY p.ZFACECOUNT DESC LIMIT 200""").fetchall()
        out({"ok": True, "available": True, "db": str(p),
             "people": [{"id": r[0], "name": r[1], "faces": r[2] or 0} for r in rows]})
    except Exception as e:
        out({"ok": False, "available": False, "error": str(e), "people": []})


def cmd_person(args):
    """paths of one person's pictures that exist as files, + the face crop box of the first (for the avatar)"""
    p = _people_db()
    if not p:
        out({"ok": False, "items": []}); return
    roots = cfg()["roots"]
    con = _pcon(p)
    rows = con.execute("""SELECT a.ZDIRECTORY, a.ZFILENAME, f.ZCENTERX, f.ZCENTERY, f.ZSIZE, a.ZDATECREATED
        FROM ZDETECTEDFACE f JOIN ZASSET a ON a.Z_PK=f.ZASSETFORFACE
        WHERE f.ZPERSONFORFACE=? AND COALESCE(f.ZHIDDEN,0)=0 AND COALESCE(a.ZTRASHEDSTATE,0)=0
        ORDER BY a.ZDATECREATED DESC""", (int(args[0]),)).fetchall()
    items, seen, face = [], set(), None
    for d, fn, cx, cy, sz, dt in rows:
        path = _asset_path(roots, d, fn)
        if path and path not in seen:
            seen.add(path)
            items.append(path)
            if face is None and cx is not None:
                face = {"path": path, "cx": cx, "cy": cy, "size": sz}
    out({"ok": True, "items": items, "face": face, "total_faces": len(rows)})


def cmd_avatar(args):
    """cache a square face crop for one person (the app's own thumbnail of a recognised face)"""
    pid, path, cx, cy, size = args[0], args[1], float(args[2]), float(args[3]), float(args[4])
    dst = THUMBS / f"face-{pid}.jpg"
    if not dst.exists():
        from PIL import Image, ImageOps
        im = ImageOps.exif_transpose(open_pil(Path(path))).convert("RGB")
        W, H = im.size
        s = max(0.05, min(1.0, size)) * max(W, H) * 1.6
        x, y = cx * W, (1 - cy) * H
        box = (int(max(0, x - s / 2)), int(max(0, y - s / 2)), int(min(W, x + s / 2)), int(min(H, y + s / 2)))
        c = im.crop(box)
        c.thumbnail((200, 200))
        THUMBS.mkdir(parents=True, exist_ok=True)
        c.save(dst, "JPEG", quality=85)
    out({"ok": True, "path": str(dst)})


def cmd_config(args):
    c = cfg()
    if args and args[0] == "set":
        k, v = args[1], args[2]
        c[k] = json.loads(v) if k == "roots" else v
        save_cfg(c)
    out({"ok": True, "config": c, "thumbs": str(THUMBS)})


def cmd_share(args):
    """copy the picture itself (not the path) to the Wayland clipboard"""
    p = args[0]
    mt = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".gif": "image/gif", ".webp": "image/webp"}.get(
        Path(p).suffix.lower(), "")
    try:
        if mt:
            with open(p, "rb") as f:
                subprocess.run(["wl-copy", "--type", mt], stdin=f, timeout=10)
        else:
            subprocess.run(["wl-copy", "--type", "text/uri-list"], input=f"file://{p}\r\n".encode(), timeout=10)
        out({"ok": True})
    except Exception as e:
        out({"ok": False, "error": str(e)})


def cmd_pickdir(args):
    for cmd in (["zenity", "--file-selection", "--directory"], ["kdialog", "--getexistingdirectory", str(HOME)]):
        if shutil.which(cmd[0]):
            r = subprocess.run(cmd, capture_output=True, text=True)
            out({"ok": True, "path": r.stdout.strip()}); return
    out({"ok": False, "path": ""})


CMDS = {k[4:]: v for k, v in globals().items() if k.startswith("cmd_")}

if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in CMDS:
        out({"ok": False, "error": "commands: " + " ".join(sorted(CMDS))}); sys.exit(2)
    CMDS[sys.argv[1]](sys.argv[2:])
