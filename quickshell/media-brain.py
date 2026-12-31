#!/usr/bin/env python3
"""media-brain.py: what the Media app knows about the music and about the person (T-0261).

Loaded by media-io.py, which gives it `io` (its own functions and paths) and passes the commands on; the window only ever calls
media-io.py. Three kinds of things are kept, each in one place:
  the person's own (hearts, plays, skips, corrections)  stats.json and history.jsonl, as before
  today's mixes                                         mixes-today.json, and as lists in mixes/ for the phone
  what can be worked out again (names, genres, doubles) media-index.db in the cache
Every part of an answer says how it stands: ready, none, wait, old or unread. What could not be read is never an empty list.
The music itself is never opened here.
"""
from __future__ import annotations

import fcntl
import hashlib
import importlib.util
import json
import math
import os
import random
import re
import sqlite3
import subprocess
import sys
import time
from collections import Counter, defaultdict
from pathlib import Path
from urllib.parse import quote

io = None                     # media-io.py, set by it
clock = time.time             # the tests set the clock here
VERSION = 1                   # another number: the index is made anew
SIZES = (50, 100, 150, 200)
APART = 5                     # so many songs stand between two by the same artist
HEAD = 30                     # so many songs at the top were not in the last edition of the mix
LEAST = 5                     # under this it is no mix
GENRE_OWN = 100               # a genre with so many songs has a mix of its own
DAY_STARTS = 4 * 3600         # a listener at 1 in the night still has the mixes of the evening
TIME_NEEDS = 40               # plays in one part of the day before it says anything
TOP_NEEDS = (5, 3)            # plays, artists
INLINE = 3000                 # up to so many songs `list` draws the mixes itself; above, they are made in the background


class NoIndex(Exception):
    """There is no index yet, or it does not read: it is made again in the background."""


_names = None


def names():
    global _names
    if _names is None:
        spec = importlib.util.spec_from_file_location("media_names", Path(__file__).resolve().with_name("media-names.py"))
        _names = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(_names)
    return _names


def _answer(**kw) -> None:
    json.dump({"ok": True, **kw}, sys.stdout)


def _refuse(text: str, **kw) -> None:
    json.dump({"ok": False, "error": text, **kw}, sys.stdout)


def _say(code: str, text: str, **nums) -> dict:
    """A sentence for the window: in English, and as a code with its numbers for the other languages."""
    return {"code": code, "say": text.format(**{k: f"{v:,}" if isinstance(v, int) else v for k, v in nums.items()}), "nums": nums}


def _wait_index() -> dict:
    return {"state": "wait", **_say("index", "Media is reading your library. The first time takes a moment."), "refresh": True}


# ── the person's own ────────────────────────────────────────────────────────
TAKEN = "__taken"             # in stats.json: what was taken over from where


def _personal() -> tuple[dict | None, str]:
    """(stats.json, ""), or (None, why it could not be read)."""
    st, note = io._safe.read_json(io.STATS, validate=io._is_dict, look=True)
    if note or st is None and os.path.lexists(io.STATS):
        try:
            with io._Locked("stats"):                   # damaged: put right before anything is written
                st = io._stats_held()
        except (io._NotKept, OSError) as e:
            return None, str(e)
    return {k: v for k, v in (st or {}).items() if isinstance(v, dict)}, ""


def _plays() -> tuple[list | None, str]:
    """Every play the history has, the oldest first: [(when, path)], or (None, why)."""
    return _log(io.HISTORY, "The listening history holds nothing that can be read.")


def _heart_times() -> dict[str, int]:
    """When each heart was given last. Only the order of the liked songs hangs on it: one that is not noted is an old one."""
    return {p: t for t, p in _log(io.HEARTS, "")[0] or []}


def _log(path: Path, empty: str) -> tuple[list | None, str]:
    why = io._safe.unreadable(path)
    if why:
        return None, why
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except FileNotFoundError:
        return [], ""
    except OSError as e:
        return None, str(e)
    out, lines = [], [x for x in text.splitlines() if x.strip()]
    for line in lines:
        try:
            j = json.loads(line)
            t = int(j["t"])
            time.localtime(t)
            if j.get("path") and t > 0:
                out.append((t, str(j["path"])))
        except (ValueError, TypeError, KeyError, AttributeError, OverflowError, OSError, RecursionError):
            continue
    if lines and not out:
        return None, empty
    out.sort()
    return out, ""


def _json_there(path: Path):
    """(data, "") · (None, "") when there is no such file · (None, why) when it is there and does not read."""
    data, note = io._safe.read_json(path, validate=io._is_dict, look=True)
    if data is None and os.path.lexists(path):
        return None, note or io._safe.unreadable(path) or f"{path.name} could not be read."
    return data, ""


def _mark(v) -> int:
    try:
        return max(0, int(v or 0))
    except (TypeError, ValueError, OverflowError):
        return 0


def _float(v) -> float:
    try:
        v = float(v or 0)
        return v if math.isfinite(v) and v > 0 else 0.0
    except (TypeError, ValueError):
        return 0.0


def _source_db(taken: dict) -> dict:
    """library.db, the player before this one."""
    db = io.DATA / "library.db"
    if not db.exists():
        return {}
    con = sqlite3.connect(f"file:{quote(str(db))}?mode=ro", uri=True, timeout=5)
    try:
        there = {r[0] for r in con.execute("SELECT name FROM sqlite_master WHERE type='table'")}
        loved = dict(con.execute("SELECT path, loved_at FROM loved")) if "loved" in there else {}
        plays = [(int(t), str(p)) for p, t in con.execute("SELECT path, played_at FROM plays")] if "plays" in there else []
        lists = {}
        if {"playlists", "playlist_items"} <= there:
            for i, name in con.execute("SELECT id, name FROM playlists").fetchall():
                lists[str(i)] = (str(name), [r[0] for r in con.execute(
                    "SELECT path FROM playlist_items WHERE playlist_id=? ORDER BY pos", (i,))])
    finally:
        con.close()
    last, had = _mark(taken.get("plays")), set(taken.get("loved") or [])
    return {"hearts": {p: _mark(t) for p, t in loved.items() if p not in had}, "off": {},
            "plays": [(t, p) for t, p in plays if t > last], "lists": lists,
            "taken": {"plays": max([last] + [t for t, _ in plays]), "loved": sorted(loved)}}


def _source_phone(taken: dict) -> dict:
    """phone-music.json: what the phone sends of its hearts, playlists and plays."""
    data, why = _json_there(io.DATA / "phone-music.json")
    if why:
        raise ValueError(why)
    data = (data or {}).get("data")
    if not isinstance(data, dict):
        return {}

    def secs(v) -> int:                                 # the phone counts in thousandths
        v = _mark(v)
        return v // 1000 if v > 10 ** 11 else v
    had = taken.get("favs") if isinstance(taken.get("favs"), dict) else {}
    hearts, off, favs = {}, {}, dict(had)
    for p, f in (data.get("favs") if isinstance(data.get("favs"), dict) else {}).items():
        if not isinstance(f, dict):
            continue
        at, on = _mark(f.get("at")), f.get("on", True)
        if (p not in had or at > _mark(had[p])) and (on or p in had):
            (hearts if on else off)[p] = secs(at)
            favs[p] = at
    last = _mark(taken.get("hist"))
    hist = [h for h in data.get("hist") or [] if isinstance(h, dict) and h.get("path") and _mark(h.get("at"))]
    lists = {str(i): (str(p.get("name") or "From the phone"), [x for x in p.get("tracks") or [] if isinstance(x, str)])
             for i, p in (data.get("pls") if isinstance(data.get("pls"), dict) else {}).items()
             if isinstance(p, dict) and not p.get("deleted")}
    return {"hearts": hearts, "off": off, "plays": [(secs(h["at"]), str(h["path"])) for h in hist if _mark(h["at"]) > last],
            "lists": lists, "taken": {"favs": favs, "hist": max([last] + [_mark(h["at"]) for h in hist])}}


def _source_cfg(taken: dict) -> dict:
    """The hearts media.json once had."""
    data, why = _json_there(io.CFG)
    if why:
        raise ValueError(why)
    loved = [p for p in (data or {}).get("loved") or [] if isinstance(p, str)]
    had = set(taken.get("loved") or [])
    return {"hearts": {p: 0 for p in loved if p not in had}, "off": {}, "plays": [], "lists": {},
            "taken": {"loved": sorted(had | set(loved))}} if loved else {}


SOURCES = (("player", _source_db), ("phone", _source_phone), ("settings", _source_cfg))


def take_over() -> dict:
    """Hearts, plays and playlists from where they were before, once each. First the history, where a line that is there is
    not added again, then the counts together with the note of what was taken: stopping anywhere in between repeats nothing."""
    st, why = _personal()
    if st is None:
        return {"state": "unread", "why": why}
    before = st.get(TAKEN) or {}
    got, bad = {}, []
    out = {"state": "ready", "hearts": 0, "plays": 0, "playlists": 0, "unread": bad}
    for name, read in SOURCES:
        old = before.get(name) if isinstance(before.get(name), dict) else {}
        try:
            new = read(old)
        except (OSError, ValueError, TypeError, AttributeError, sqlite3.Error) as e:
            bad.append({"from": name, "why": str(e)})
            continue
        if new:
            had = old.get("lists") if isinstance(old.get("lists"), dict) else {}
            lists = {i: v for i, v in new["lists"].items() if v[1] and (had.get(i) or {}).get("paths") != v[1]}
            if new["hearts"] or new["off"] or new["plays"] or lists or any(old.get(k) != v for k, v in new["taken"].items()):
                got[name] = {**new, "lists": lists, "had": had}
    if not got:
        return out
    hist, why = _plays()
    if hist is None:
        return {**out, "state": "unread", "why": why}
    # one listen can stand in two places: the same song within a minute is one
    have = {(p, t // 60 + d) for t, p in hist for d in (-1, 0, 1)}
    counted: dict[str, list[int]] = defaultdict(list)    # new ones
    seen: dict[str, list[int]] = defaultdict(list)       # in the history already
    lines = []
    for name, new in got.items():
        for t, p in sorted(new["plays"]):
            if (p, t // 60) in have:
                seen[p].append(t)
                continue
            have.update((p, t // 60 + d) for d in (-1, 0, 1))
            lines.append(json.dumps({"t": t, "path": p, "src": name}))
            counted[p].append(t)
    made: dict[str, dict] = {}
    try:
        if lines:
            io.DATA.mkdir(parents=True, exist_ok=True)
            with io._Locked("history"), io.HISTORY.open("ab+") as fh:
                if fh.seek(0, os.SEEK_END):
                    fh.seek(-1, os.SEEK_END)
                    if fh.read(1) != b"\n":              # the last line was cut off: the new ones begin on their own
                        fh.write(b"\n")
                fh.write(("\n".join(lines) + "\n").encode())
                fh.flush()
                os.fsync(fh.fileno())
        for name, new in got.items():
            made[name] = dict(new["had"])
            for i, (title, paths) in new["lists"].items():
                with io._Locked("playlists"):
                    old = made[name].get(i)
                    if old and os.path.lexists(io._pl_path(old["name"])):
                        nm = old["name"]                 # it grew over there: what is new comes in, nothing is taken out
                        rows = io._pl_read(nm, change=True)
                        io._pl_write(nm, rows + [p for p in paths if p not in rows and p not in old["paths"]])
                    elif old:
                        nm = old["name"]                 # taken over once and deleted here since: it stays away
                    else:
                        nm = io._pl_free(title)
                        io._pl_write(nm, paths)
                        out["playlists"] += 1
                made[name][i] = {"name": nm, "paths": paths}
        in_history, times, given = Counter(p for _, p in hist), _heart_times(), []
        with io._Locked("stats"):
            st = io._stats_held(change=True)
            marks = dict(st.get(TAKEN) or {})
            if marks != before:
                return {**out, "state": "wait", "why": "Another run is taking it over."}
            for p in {**counted, **seen}:
                e = st.get(p) or {}
                # a run that was stopped has written the history and not the count
                more = len(counted[p]) + min(len(seen[p]), max(0, in_history[p] - _mark(e.get("plays"))))
                if more:
                    e["plays"] = _mark(e.get("plays")) + more
                    e["last"] = max([_mark(e.get("last"))] + counted[p] + seen[p])
                    st[p] = e
                    out["plays"] += more
            for name, new in got.items():
                for p, at in new["hearts"].items():
                    e = st.setdefault(p, {})
                    if not e.get("loved"):
                        e["loved"] = True
                        given.append((at, p))
                        out["hearts"] += 1
                for p, at in new["off"].items():         # taken off on the phone, after it was given
                    e = st.get(p) or {}
                    if e.get("loved") and times.get(p, 0) <= at:
                        e["loved"] = False
                marks[name] = {**new["taken"], "lists": made[name]}
            st[TAKEN] = marks
            err = io._safe.write_json(io.STATS, st, validate=io._is_dict)
            if err:
                return {**out, "state": "unread", "why": err}
        if given:
            io._hearts_at(given)
    except (OSError, ValueError, io.NotSaved) as e:
        return {**out, "state": "unread", "why": str(e)}
    return out


# ── the index ───────────────────────────────────────────────────────────────
def INDEX() -> Path:
    return io.CACHE / "media-index.db"


LOSSLESS = {"flac", "wav", "aiff", "aif", "alac", "ape", "wv"}
MUSIC = ("song", "beat")
COLUMNS = {"path": "TEXT PRIMARY KEY", "title": "TEXT", "artist": "TEXT", "feats": "TEXT", "cert": "REAL", "sure": "INT", "how": "TEXT",
           "guess": "TEXT", "kind": "TEXT", "why": "TEXT", "genre": "TEXT", "genreFrom": "TEXT", "art": "TEXT", "secs": "REAL", "added": "INT",
           "kept": "INT", "space": "TEXT", "song": "TEXT", "double": "TEXT", "album": "TEXT"}


def _genre_name(text) -> str:
    text = " ".join(str(text or "").split())
    if not text or text.casefold() in ("untagged", "unknown", "other", "music", "none"):
        return ""
    return io._canon_genre([(text, 1)]) or text[:40]


def _from_folder(path: Path, rec: dict) -> bool:
    """Is the artist only the name of a folder? That is what a file without tags gets."""
    if rec.get("tagArtist") is True:
        return False
    return rec.get("title") == path.stem and rec.get("artist") in ("", path.parts[-3] if len(path.parts) > 2 else "")


def _depth(p: str, roots: list[str]) -> int:
    """How deep in its music folder: 3 is Artist/Album/Song."""
    r = next((r for r in sorted(roots, key=len, reverse=True) if p.startswith(r.rstrip("/") + "/")), None)
    return len(Path(p[len(r.rstrip("/")) + 1:]).parts) if r else 1


def build(lib: dict, st: dict, folders: dict) -> dict:
    """Read every name, find the doubles, and put it all in a new index beside the old one; then it takes its place."""
    n = names()
    roots = [str(p) for p in _roots()]
    ag = io._artist_genres()
    by_key: dict[str, str] = {}
    for a, g in ag.items():
        if g:
            by_key.setdefault(n.key(a), g)
    songs, split, known = {}, {}, {a for a in ag if a}
    shelves = Counter()
    for p, rec in lib.items():
        if not isinstance(rec, dict) or not rec:
            continue
        path = Path(p)
        hand = (st.get(p) or {}).get("edit")
        s = songs[p] = {"rec": rec, "hand": hand if isinstance(hand, dict) else {}, "stem": n.stem_id(path.stem)[0],
                        "folder": _from_folder(path, rec), "deep": False}
        if s["hand"].get("artist"):
            known.add(str(s["hand"]["artist"]))
        if not s["folder"] and rec.get("artist"):
            known.add(str(rec["artist"]))
        else:
            s["deep"] = s["folder"] and bool(rec.get("artist")) and _depth(p, roots) >= 3
            shelves[str(rec.get("artist"))] += s["deep"]
            split[p] = n.split(s["stem"] if s["folder"] else str(rec.get("title") or s["stem"]))
    book = n.Names(known)
    for x in split.values():
        book.learn(x)
    rows, groups, spell, stood = [], defaultdict(list), defaultdict(Counter), Counter()
    credit, people = [], {}
    for p, s in songs.items():
        rec, hand = s["rec"], s["hand"]
        x = split.get(p) or n.split(str(rec.get("title") or s["stem"]))
        if p in split:
            got = book.read(x)
            if not got["sure"] and s["deep"] and (p.startswith(io.KEEPS + "/") or book.weight(rec["artist"]) >= 9 or shelves[rec["artist"]] >= 8):
                got = {**got, "artist": str(rec["artist"]), "title": s["stem"], "cert": 0.9, "sure": True, "how": "folder", "guess": None}
        else:
            got = {"artist": str(rec["artist"]), "title": str(rec.get("title") or s["stem"]), "feats": x.whole.feats, "extra": x.whole.extra,
                   "cert": 1.0, "sure": True, "how": "tag", "guess": None}
        if hand.get("artist"):
            got = {**got, "artist": str(hand["artist"]), "title": got["title"] if got["sure"] else s["stem"],
                   "cert": 1.0, "sure": True, "how": "hand", "guess": None}
        title = str(hand.get("title") or (got["title"] if got["sure"] else n.plain(s["stem"])))
        secs = _float(rec.get("duration"))
        kept = p.startswith(io.KEEPS + "/")
        kind, why = n.kind(x, got, s["stem"], secs)
        if kept and kind in ("unclear", "other", "set"):
            kind, why = "song", ""                       # kept by hand: it is what the person wants to hear
        who = [(n.key(a), a) for a in (book.credits(got["artist"]) if got["sure"] else []) if n.key(a)]
        keys = list(dict.fromkeys(k for k, _ in who))
        for k, a in who:
            spell[k][a] += 1
        with_ = [n.key(a) for f in got["feats"] for a in n.pieces(f) if n.key(a)]
        genre, whence = _genre_name(hand.get("genre")), "hand"
        if not genre:
            genre, whence = _genre_name(rec.get("genre")), "tag"
        if not genre and got["sure"]:
            genre = next((g for g in [ag.get(got["artist"].casefold())] + [by_key.get(k) for k in [n.key(got["artist"])] + keys] if g), "")
            whence = "artist"
        # a name that is not certain still tells who must not follow whom
        space = keys or [n.key(a) for g in got["guess"] or [] for a in n.pieces(g) if n.key(a)][:4]
        base, version = n.song_keys(title)
        lead = keys[0] if keys else ""
        size = _mark(rec.get("size"))
        fmt = str(rec.get("format") or Path(p).suffix.lstrip(".")).lower()
        if kind in MUSIC:
            label = " ".join(got["extra"]).casefold()
            groups[f"{lead}|{version}" if lead else f"?{n.key(s['stem'])}|{round(secs)}"].append((
                (kept, fmt in LOSSLESS, 2 if "audio" in label else 0 if "video" in label else 1, round(size / secs / 1000) if secs else 0, p), p))
        stood["sure" if got["sure"] else "unsure"] += 1
        stood[kind] += 1
        for k in dict.fromkeys(keys + with_):
            credit.append((k, p, int(k in keys)))
        album = hand.get("album") or ("" if s["folder"] and not s["deep"] else rec.get("album")) or ""
        rows.append({"path": p, "title": title, "artist": got["artist"], "feats": json.dumps(got["feats"]), "cert": got["cert"],
                     "sure": int(got["sure"]), "how": got["how"], "guess": json.dumps(got["guess"]) if got["guess"] else "", "kind": kind, "why": why,
                     "genre": genre, "genreFrom": whence if genre else "", "art": str(rec.get("art") or ""), "secs": secs,
                     "added": _mark(rec.get("added") or rec.get("mtime")), "kept": int(kept), "space": json.dumps(space),
                     "song": f"{lead or '?' + (space[0] if space else '')}|{base}", "double": "", "album": str(album)})
        rows[-1]["keys"] = keys
    better = {}
    for g in groups.values():
        g.sort(reverse=True)
        better.update((p, g[0][1]) for _, p in g[1:])
    stood["doubles"] = len(better)
    for r in rows:
        r["double"] = better.get(r["path"], "")
        for k in r.pop("keys"):
            a = people.setdefault(k, {"n": 0, "kept": 0, "genres": Counter()})
            if not r["double"] and r["kind"] in MUSIC:
                a["n"] += 1
                a["kept"] += r["kept"]
            if r["genre"]:
                a["genres"][r["genre"]] += 1
    asked = {n.key(a) for a in ag}
    meta = {"version": VERSION, "names": n.VERSION, "made": int(clock()), "counts": dict(stood), "songs": len(rows), "artists": len(people),
            "withGenre": sum(1 for k, a in people.items() if a["genres"] or by_key.get(k)), "asked": sum(k in asked for k in people),
            "folders": folders, "lib": _stamp(io.LIB)}
    io.CACHE.mkdir(parents=True, exist_ok=True)
    tmp = INDEX().with_name(f"media-index.{os.getpid()}.tmp")
    try:
        tmp.unlink(missing_ok=True)
        con = sqlite3.connect(tmp)
        con.executescript(f"""PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF;
            CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT);
            CREATE TABLE songs({', '.join(f'{k} {v}' for k, v in COLUMNS.items())}) WITHOUT ROWID;
            CREATE TABLE artists(k TEXT PRIMARY KEY, name TEXT, n INT, kept INT, genre TEXT) WITHOUT ROWID;
            CREATE TABLE credit(k TEXT, path TEXT, main INT);""")
        con.executemany(f"INSERT INTO songs VALUES({','.join('?' * len(COLUMNS))})", (_storable([r[c] for c in COLUMNS]) for r in rows))
        con.executemany("INSERT INTO artists VALUES(?,?,?,?,?)", (_storable([
            k, spell[k].most_common(1)[0][0], a["n"], a["kept"], a["genres"].most_common(1)[0][0] if a["genres"] else by_key.get(k, "")])
            for k, a in people.items()))
        con.executemany("INSERT INTO credit VALUES(?,?,?)", (_storable(r) for r in credit))
        con.executescript("""CREATE INDEX s_added ON songs(added); CREATE INDEX s_genre ON songs(genre COLLATE NOCASE);
            CREATE INDEX c_k ON credit(k); CREATE INDEX c_p ON credit(path);""")
        con.executemany("INSERT INTO meta VALUES(?,?)", [(k, json.dumps(v)) for k, v in meta.items()])
        con.commit()
        con.close()
        os.replace(tmp, INDEX())
    finally:
        tmp.unlink(missing_ok=True)
    return meta


def _storable(row) -> list:
    """A file name may hold bytes that are no UTF-8, which SQLite does not take as text: they go in as bytes."""
    def one(v):
        try:
            if isinstance(v, str):
                v.encode()
            return v
        except UnicodeEncodeError:
            return v.encode("utf-8", "surrogateescape")
    return [one(v) for v in row]


def _stamp(path: Path) -> list:
    try:
        s = path.stat()
        return [s.st_mtime_ns, s.st_size]
    except OSError:
        return []


ROW = "path,title,artist,feats,sure,cert,kind,why,genre,genreFrom,art,secs,added,kept,double,album,guess,how"
R_TITLE, R_ARTIST, R_ART, R_SECS = 1, 2, 10, 11


class Index:
    """The index, to read. It is never written, only replaced, so nobody waits for anybody."""

    def __init__(self):
        if not INDEX().is_file():
            raise NoIndex("none")
        try:
            self.con = sqlite3.connect(f"file:{quote(str(INDEX()))}?mode=ro&immutable=1", uri=True)
            self.meta = {k: json.loads(v) for k, v in self.con.execute("SELECT k, v FROM meta")}
        except (sqlite3.Error, ValueError) as e:
            raise NoIndex(str(e)) from None
        if self.meta.get("version") != VERSION or self.meta.get("names") != names().VERSION:
            raise NoIndex("made by another version")

    def __del__(self):
        if getattr(self, "con", None):
            self.con.close()

    def q(self, sql: str, args=()) -> list[tuple]:
        try:
            return [tuple(v.decode("utf-8", "surrogateescape") if isinstance(v, bytes) else v for v in r) for r in self.con.execute(sql, _storable(args))]
        except sqlite3.Error as e:
            raise NoIndex(str(e)) from None

    def by_path(self, paths) -> dict[str, tuple]:
        out, paths = {}, list(paths)
        for i in range(0, len(paths), 500):
            part = paths[i:i + 500]
            out.update((r[0], r) for r in self.q(f"SELECT {ROW} FROM songs WHERE path IN ({','.join('?' * len(part))})", part))
        return out


def _open() -> Index | None:
    try:
        return Index()
    except NoIndex:
        return None


def _art(p: str) -> str:
    """The cover under a name the window can show. `usable_art` may make such a name; this only looks."""
    if not p:
        return ""
    if Path(p).suffix.lower() not in {".jpg", ".jpeg", ".png", ".webp", ".gif"} and os.path.exists(p + ".jpg"):
        return p + ".jpg"
    return p if os.path.exists(p) else ""


def rows_for(paths: list[str], ix: Index | None, st: dict | None) -> list[dict]:
    """One row a song, in the order asked. Hearts and counts are null when they could not be read."""
    n, there, out = names(), ix.by_path(dict.fromkeys(paths)) if ix else {}, []
    for p in paths:
        mine = (st or {}).get(p) or {}
        hand = mine.get("edit") if isinstance(mine.get("edit"), dict) else {}
        r = there.get(p)
        if r:
            row = {"path": p, "title": r[1], "artist": r[2], "feats": json.loads(r[3] or "[]"), "sure": bool(r[4]), "cert": r[5],
                   "guess": json.loads(r[16]) if r[16] else None, "kind": r[6], "why": r[7], "genre": r[8], "genreFrom": r[9],
                   "art": _art(r[10]), "duration": r[11], "added": r[12], "kept": bool(r[13]), "album": r[15], "known": True}
        else:
            row = {"path": p, "title": p if "://" in p else n.plain(n.stem_id(Path(p).stem)[0]), "artist": "", "feats": [], "sure": False,
                   "cert": 0.0, "guess": None, "kind": "", "why": "", "genre": "", "genreFrom": "", "art": "", "duration": 0, "added": 0,
                   "kept": p.startswith(io.KEEPS + "/"), "album": "", "known": False}
        row.update({k: hand[k] for k in ("title", "artist", "album", "genre") if hand.get(k)})     # also those made since the index
        if hand.get("artist"):
            row.update(sure=True, cert=1.0, guess=None)
        elif r and r[17] == "hand" and st is not None:   # a correction taken back since the index: under its file name again
            row.update(title=hand.get("title") or n.plain(n.stem_id(Path(p).stem)[0]), artist="", sure=False, cert=0.0)
        if isinstance(mine.get("music"), bool):
            row["kind"], row["why"] = ("song", "") if mine["music"] else ("other", "you said it is no music")
        row.update({"loved": None, "plays": None, "skips": None, "rating": None} if st is None else {
            "loved": bool(mine.get("loved")), "plays": _mark(mine.get("plays")), "skips": _mark(mine.get("skips")), "rating": _mark(mine.get("rating"))})
        out.append(row)
    return out


# ── drawing a mix ───────────────────────────────────────────────────────────
class Song:
    __slots__ = ("path", "space", "song", "genre", "kept", "added", "kind", "sure", "secs", "loved", "plays", "skips", "last")

    def __init__(self, r):
        self.path, space, self.song, self.genre, self.kept, self.added, self.kind, self.sure, self.secs = r
        self.space = tuple(json.loads(space or "[]"))
        self.loved, self.plays, self.skips, self.last = False, 0, 0, 0

    def liked(self) -> bool:
        return bool(self.kept or self.loved or self.plays)

    def patience(self) -> float:
        """Every skip halves how often it comes."""
        return 0.5 ** min(self.skips, 5)


class Pool:
    """The best file of every song that is music, and how much the person likes it."""

    def __init__(self, ix: Index, st: dict):
        off = {p for p, e in st.items() if e.get("music") is False}
        on = {p for p, e in st.items() if e.get("music") is True}
        self.songs: dict[str, Song] = {}
        self.double: dict[str, str] = {}
        for r in ix.q("SELECT path,space,song,genre,kept,added,kind,sure,secs,double FROM songs"):
            if r[9] and r[9] not in off:
                self.double[r[0]] = r[9]
            elif r[0] in on or r[0] not in off and r[6] in MUSIC:
                self.songs[r[0]] = Song(r[:9])
        for p, e in st.items():
            s = self.songs.get(self.double.get(p, p))
            if s and p not in off:
                s.loved = s.loved or bool(e.get("loved"))
                s.plays += _mark(e.get("plays"))
                s.skips += _mark(e.get("skips"))
                s.last = max(s.last, _mark(e.get("last")))
        liking, genres = Counter(), Counter()
        for s in self.songs.values():
            v = s.kept + 4 * s.loved + min(s.plays, 10)
            if v:
                for a in s.space if s.sure else ():
                    liking[a] += v
                if s.genre:
                    genres[s.genre] += v
        self.liking = {a: min(3.0, math.log2(1 + v) / 2) for a, v in liking.items()}
        total = sum(genres.values()) or 1
        self.genres = {g: v / total for g, v in genres.items()}
        self.proper = [s for s in self.songs.values() if s.kind != "beat"]

    def near(self, s: Song) -> float:
        return max((self.liking.get(a, 0) for a in s.space), default=0) if s.sure else 0

    def weight(self, s: Song) -> float:
        return (1 + 3 * s.kept + 4 * s.loved + min(4, s.plays) + self.near(s)) * s.patience()


def _shuffled(songs, weight, rng) -> list[Song]:
    """A draw by weight: twice the weight, twice as likely to come first. What has no weight does not come at all."""
    keyed = []
    for s in songs:
        w = weight(s)
        if w > 0:
            keyed.append((math.log(1.0 - rng.random()) / w, s.path, s))
    keyed.sort(key=lambda x: x[:2], reverse=True)
    return [s for _, _, s in keyed]


def _weave(parts: list[tuple[list, float]]) -> list[Song]:
    """Several lists into one, each with its share from the first song to the last, for as long as it has any."""
    at, out = [0] * len(parts), []
    for _ in range(sum(len(p) for p, _ in parts)):
        i = min((i for i, (p, _) in enumerate(parts) if at[i] < len(p)), key=lambda i: (at[i] + 1) / max(1e-9, parts[i][1]))
        out.append(parts[i][0][at[i]])
        at[i] += 1
    return out


def arrange(line: list[Song], n: int, before: set[str]) -> tuple[list[Song], int]:
    """The first n songs of `line` that may stand together, in an order where nobody comes twice within APART songs, no song
    twice, and nothing from `before` within the first HEAD for as long as there is something else.
    (songs, how many of the first HEAD are new)"""
    seen, unique = set(), []
    for s in line:
        if s.song not in seen:
            seen.add(s.song)
            unique.append(s)
    old = {s.song for s in unique if s.path in before}
    n = min(n, len(unique))
    while True:
        def most(m):                                     # so often can one artist be in m songs
            return -(-m // (APART + 1))
        count, chosen = Counter(), []
        for s in unique:                                 # the top of the mix first, so that there is one
            if len(chosen) >= min(HEAD, n):
                break
            if s.song not in old and all(count[a] < most(min(HEAD, n)) for a in s.space):
                chosen.append(s)
                count.update(s.space)
        inside, spare = {s.path for s in chosen}, []
        for s in unique:
            if s.path in inside:
                continue
            if len(chosen) < n and all(count[a] < most(n) for a in s.space):
                chosen.append(s)
                count.update(s.space)
            else:
                spare.append(s)
        if len(chosen) == n:
            break
        n = len(chosen)                                  # shorter, so one artist may be there less often still
    rank = {s.path: i for i, s in enumerate(unique)}
    left = sorted(chosen, key=lambda s: rank[s.path])
    count = Counter(a for s in left for a in s.space)
    out: list[Song] = []
    while len(out) < n:
        taken = {a for s in out[-APART:] for a in s.space}
        may = [s for s in left if not taken.intersection(s.space)]
        if len(out) < HEAD:
            new = [s for s in may if s.song not in old]
            may = new or next(([s] for s in spare if s.song not in old and not taken.intersection(s.space)), may)
        room = n - len(out)
        # whoever is there so often that it must begin now, or else the next in line
        pick = next((s for s in may if any((count[a] - 1) * (APART + 1) + 1 >= room for a in s.space)), None) or (may[0] if may else None) \
            or next((s for s in spare if not taken.intersection(s.space)), None)
        if pick is None:
            break
        if pick in left:
            left.remove(pick)
            count.subtract(pick.space)
        else:
            spare.remove(pick)
        out.append(pick)
    return out, sum(s.song not in old for s in out[:HEAD])


# which genres stand beside which: a small one joins one of its row
NEAR = (("Rock", "Metal", "Punk", "Alternative", "Indie"), ("Country", "Folk", "Americana"), ("Folk", "Rock"), ("Electronic", "Pop", "Dance"),
        ("R&B", "Soul", "Funk", "Gospel", "Jazz", "Blues"), ("Hip-Hop", "R&B"), ("Reggae", "Latin", "Afrobeats"), ("Jazz", "Classical", "Blues"),
        ("Pop", "Latin"))


def genre_groups(count: dict[str, int]) -> list[tuple[str, ...]]:
    """Which genres have a mix, alone or with a neighbour: ("Rock", "Metal")."""
    groups = {g: [g] for g in count}

    def songs(k):
        return sum(count[x] for x in groups[k])
    for g in sorted((g for g, n in count.items() if n < GENRE_OWN), key=lambda g: (count[g], g)):
        if g not in groups or songs(g) >= GENRE_OWN:     # joined already, or others joined it
            continue
        beside = {x for f in NEAR if g in f for x in f if x != g}
        fits = [k for k, v in groups.items() if k != g and beside & set(v) and len(v) + len(groups[g]) <= 3]
        if fits:                                         # another small one first, else the big neighbour
            best = min(fits, key=lambda k: (songs(k) >= GENRE_OWN, -songs(k), k))
            groups[best] = groups[best] + groups.pop(g)
    out = [tuple(sorted(v, key=lambda x: (-count[x], x))) for k, v in groups.items() if songs(k) >= LEAST]
    return sorted(out, key=lambda v: (-sum(count[x] for x in v), v))


def _joined(words) -> str:
    words = list(words)
    return words[0] if len(words) == 1 else ", ".join(words[:-1]) + " & " + words[-1]


PARTS = ((5, "morning", "Your mornings"), (11, "afternoon", "Your afternoons"), (17, "evening", "Your evenings"), (22, "night", "Your nights"))


def part_of_day(t: float) -> str:
    h = time.localtime(t).tm_hour
    return next((name for at, name, _ in reversed(PARTS) if h >= at), "night")


class Drawer:
    def __init__(self, ix: Index, st: dict, hist: list, size: int, day: str, before: dict):
        self.ix, self.size, self.day, self.before = ix, size, day, before
        self.pool = Pool(ix, st)
        self.hist = [(t, self.pool.double.get(p, p)) for t, p in hist]
        self.now = clock()

    def all(self) -> tuple[list[dict], list[dict]]:
        """(the mixes there are, the ones there are not yet and what they wait for)"""
        ids = ["foryou", "recent", "onrepeat", "forgotten", "liked"]
        ids += ["genre-" + "+".join(g) for g in genre_groups(Counter(s.genre for s in self.pool.proper if s.genre))]
        ids += ["artist-" + k for k in self.artists()] + ["time-" + name for _, name, _ in PARTS] + ["surprise"]
        made, wait = [], []
        for i in ids:
            m = self.one(i, 0)
            (made if m.get("paths") else wait).append(m)
        return made, wait

    def artists(self) -> list[str]:
        """Six of the forty the person likes best, others than yesterday where there are enough."""
        P, rng = self.pool, random.Random(f"{self.day}|artists")
        rows = sorted(self.ix.q("SELECT k, n FROM artists WHERE n >= 8"), key=lambda r: (-P.liking.get(r[0], 0), -r[1], r[0]))[:40]
        had = {i[7:] for i in self.before if i.startswith("artist-")}
        return [k for k, _ in sorted(rows, key=lambda r: (r[0] in had, -rng.random() ** (1 / (0.2 + P.liking.get(r[0], 0)))))][:6]

    def one(self, i: str, gen: int) -> dict:
        kind, _, what = i.partition("-")
        rng = random.Random(f"{self.day}|{i}|{gen}")
        line, name, reason = getattr(self, "_" + kind)(what, rng)
        songs, fresh = arrange(line, self.size, set(self.before.get(i) or ()))
        if len(songs) < LEAST:
            return {"id": i, "kind": kind, "name": name, "state": "none",
                    **(_say("few", "There are too few songs for this mix.") if callable(reason) or line else reason)}
        if callable(reason):
            reason = reason(songs)
        return {"id": i, "kind": kind, "name": name, "state": "ready", "line": reason["say"], "code": reason["code"], "nums": reason["nums"],
                "gen": gen, "made": int(self.now), "count": len(songs), "wanted": self.size,
                "artists": len({s.space[0] if s.space else s.path for s in songs}), "secs": round(sum(s.secs for s in songs)),
                "unknownLengths": sum(s.secs <= 0 for s in songs), "freshHead": fresh, "paths": [s.path for s in songs]}

    # each gives (songs in the order they are wanted, name, the reason or what is missing)
    def _foryou(self, _, rng):
        P = self.pool
        mine = [s for s in P.proper if s.liked()]
        near = _shuffled([s for s in P.proper if not s.liked()], lambda s: (3 * P.near(s) + P.genres.get(s.genre, 0)) * s.patience(), rng)
        if not mine:
            return [], "For you", _say("foryou-none", "Give songs a heart or play some, and this mix starts from them.")
        kept, loved, played = sum(s.kept for s in mine), sum(s.loved for s in mine), sum(s.plays > 0 for s in mine)

        def reason(songs):
            fresh = sum(not s.liked() for s in songs)
            n, code = max((kept, "kept"), (loved, "loved"), (played, "played"), key=lambda x: x[0])
            text = {"kept": "you kept", "loved": "you gave a heart", "played": "you played"}[code]
            return _say("foryou-" + code, "From {n} songs " + text + ", and {fresh} you have never played", n=n, fresh=fresh)
        return _weave([(_shuffled(mine, P.weight, rng), 4), (near, 1)]), "For you", reason

    def _recent(self, _, rng):
        line = sorted(self.pool.songs.values(), key=lambda s: (-s.added, s.path))
        n = sum(self.now - 30 * 86400 < s.added for s in line)
        return line[:self.size * 4], "Recently downloaded", _say("recent", "The newest of {n} songs from the last 30 days", n=n) if n >= self.size \
            else _say("recent-all", "Your newest songs, {n} of them from the last 30 days", n=n)

    def _onrepeat(self, _, rng):
        mine = [s for s in self.pool.proper if s.plays >= 2]
        if len(mine) < LEAST:
            return [], "On repeat", {**_say("onrepeat-none", "Songs you play more than once come here. {n} of {need} so far.", n=len(mine), need=LEAST),
                                     "state": "wait", "have": len(mine), "need": LEAST}
        return _shuffled(mine, lambda s: s.plays * s.patience(), rng), "On repeat", _say("onrepeat", "{n} songs you played twice or more", n=len(mine))

    def _forgotten(self, _, rng):
        old = self.now - 30 * 86400
        mine = [s for s in self.pool.proper if s.liked() and s.last < old and (s.plays or s.added < old)]
        if len(mine) < LEAST:
            return [], "Haven't heard in a while", _say("forgotten-none", "Songs you like and have not played for 30 days come here.")
        return _shuffled(mine, self.pool.weight, rng), "Haven't heard in a while", \
            _say("forgotten", "From {n} songs you like and have not played for 30 days", n=len(mine))

    def _liked(self, _, rng):
        mine = [s for s in self.pool.proper if s.loved]
        if len(mine) < LEAST:
            return [], "Liked songs", {**_say("liked-none", "Give {need} songs a heart and they make a mix. {n} so far.", n=len(mine), need=LEAST),
                                       "state": "wait", "have": len(mine), "need": LEAST}
        return _shuffled(mine, self.pool.weight, rng), "Liked songs", _say("liked", "From {n} songs you gave a heart", n=len(mine))

    def _genre(self, what, rng):
        by = {g: [s for s in self.pool.proper if s.genre == g] for g in what.split("+")}
        total, name = sum(len(v) for v in by.values()), _joined(by)
        # the smaller one is named, so it is heard as well: a quarter of the mix, or all it has
        parts = [(_shuffled(v, self.pool.weight, rng), max(len(v) / (total or 1), 0.25 if len(by) > 1 else 0)) for v in by.values()]

        def reason(songs):
            return _say("genre-few", "All that fits of your {n} {genre} songs", n=total, genre=name) if len(songs) < self.size else \
                _say("genre", "From your {n} {genre} songs", n=total, genre=name)
        return _weave(parts), name, reason

    def _artist(self, k, rng):
        P = self.pool
        name, genre = (self.ix.q("SELECT name, genre FROM artists WHERE k=?", (k,)) or [("", "")])[0]
        with_ = _company(self.ix, [k])
        own = {P.double.get(p, p) for p, in self.ix.q("SELECT path FROM credit WHERE k=?", (k,))}
        others = _shuffled(P.proper, lambda s: 0 if s.path in own else _alike(P, s, with_, genre), rng)
        if len(others) < 5 * LEAST:
            return [], f"{name} mix", _say("artist-none", "There are too few songs beside this artist for a mix.")
        # one in six is by the artist: more can not be with five songs between them
        mine = _shuffled([P.songs[p] for p in sorted(own) if p in P.songs and P.songs[p].kind != "beat"], P.weight, rng)
        return _weave([(mine, 1), (others, APART)]), f"{name} mix", lambda songs: _say(
            "artist", "{n} with {artist}, and artists close to them", n=sum(s.path in own for s in songs), artist=name)

    def _time(self, part, rng):
        P, title = self.pool, next(t for _, name, t in PARTS if name == part)
        plays = Counter(p for t, p in self.hist if part_of_day(t) == part)
        n = sum(plays.values())
        if n < TIME_NEEDS:
            return [], title, {**_say("time-none", "From {need} plays in this part of the day on, there is a mix for it. {n} so far.", n=n, need=TIME_NEEDS),
                               "state": "wait", "have": n, "need": TIME_NEEDS}
        who, genres = Counter(), Counter()
        for p, c in plays.items():
            s = P.songs.get(p)
            if s:
                genres[s.genre] += c if s.genre else 0
                who.update({a: c for a in s.space if s.sure})
        heard = _shuffled([P.songs[p] for p in plays if p in P.songs], lambda s: plays[s.path], rng)
        near = _shuffled([s for s in P.proper if s.path not in plays],
                         lambda s: (2 * max((min(3, who[a]) for a in s.space), default=0) * s.sure + genres[s.genre] / n) * s.patience(), rng)
        return _weave([(heard, 1), (near, 2)]), title, _say("time", "From {n} songs you played at this time of day", n=len(heard))

    def _surprise(self, _, rng):
        songs = list(self.pool.songs.values())
        many = Counter(s.space[0] for s in songs if s.space)
        return _shuffled(songs, lambda s: s.patience() / math.sqrt(many[s.space[0]] if s.space else 1), rng), "Surprise me", \
            _say("surprise", "Anything out of {n} songs", n=len(songs))


def _company(ix: Index, keys: list[str]) -> Counter:
    """Who is on the same songs, and on how many."""
    out = Counter()
    for k in keys:
        out.update(r[0] for r in ix.q("SELECT b.k FROM credit a JOIN credit b ON a.path=b.path WHERE a.k=? AND b.k<>?", (k, k)))
    return out


def _alike(P: Pool, s: Song, with_: Counter, genre: str) -> float:
    if not s.sure:
        return 0
    return (9 * min(1, max((with_[a] for a in s.space), default=0)) + (0.3 + P.near(s) if genre and s.genre == genre else 0)) * s.patience()


# ── today's mixes ───────────────────────────────────────────────────────────
def TODAY() -> Path:
    return io.DATA / "mixes-today.json"


def day_of(t: float) -> str:
    return time.strftime("%Y-%m-%d", time.localtime(t - DAY_STARTS))


def _same_day(stored: str) -> bool:
    """Are the stored mixes today's? A clock that was put back by up to a day does not make new ones."""
    return day_of(clock()) <= stored <= day_of(clock() + 86400)


def mix_size(argv=None) -> int:
    v = next((a.split("=", 1)[1] for a in (sys.argv[2:] if argv is None else argv) if a.startswith("--mix-size=")), None)
    if v is None:
        try:
            v = json.loads(io.SETTINGS.read_text()).get("app_media_mix_size")
        except (OSError, ValueError, AttributeError):
            v = None
    v = _mark(v) if not isinstance(v, bool) else 0
    return v if v in SIZES else 100


def _good(d) -> bool:
    return isinstance(d, dict) and isinstance(d.get("mixes"), list) and isinstance(d.get("day"), str) and isinstance(d.get("before"), dict) and \
        all(isinstance(m, dict) and isinstance(m.get("paths"), list) and m.get("id") and m.get("name") for m in d["mixes"])


def _stored() -> tuple[dict | None, str]:
    """The mixes as they were last drawn: (them or None, why they could not be read)."""
    d, note = io._safe.read_json(TODAY(), validate=_good, look=True)
    if d is None and os.path.lexists(TODAY()):
        return None, note or f"{TODAY().name} could not be read."
    return d, ""


def _store(d: dict) -> None:
    err = io._safe.write_json(TODAY(), d, validate=_good)
    if err:
        raise io.NotSaved(err)


def _write_lists(mixes: list[dict], ix: Index | None) -> None:
    """Today's mixes as lists, for the phone and other players. Those of earlier days go to the trash folder."""
    io.MIX_DIR.mkdir(parents=True, exist_ok=True)
    now = set()
    there = ix.by_path({p for m in mixes for p in m["paths"]}) if ix else {}
    for m in mixes:
        f = io._pl_path("Auto · " + m["name"])
        now.add(f.name)
        lines = ["#EXTM3U", f"#PLAYLIST:Auto · {m['name']}"]
        for p in m["paths"]:
            r = there.get(p)
            lines += [f"#EXTINF:{int(r[R_SECS])},{(r[R_ARTIST] + ' - ' if r[R_ARTIST] else '') + r[R_TITLE]}" if r else f"#EXTINF:0,{Path(p).stem}", p]
        err = io._safe.write_bytes(f, ("\n".join(lines) + "\n").encode("utf-8", "surrogateescape"), keep_bak=False)
        if err:
            raise io.NotSaved(err)
    for f in io.MIX_DIR.glob("Auto · *.m3u8"):
        if f.name not in now:
            (io.TRASH / "auto-mixes").mkdir(parents=True, exist_ok=True)
            os.replace(f, io.TRASH / "auto-mixes" / f.name)


def draw(st: dict, size: int) -> tuple[dict | None, str]:
    """Today's mixes: the stored ones when they are today's, else new ones. (them, why there are no new ones)"""
    with io._Locked("mixes"):
        d, _ = _stored()                                 # damaged with no good copy: drawn again
        today = bool(d) and _same_day(d["day"])
        if today and d.get("size") == size:
            return d, ""
        hist, why = _plays()
        if hist is None:
            return d, why
        # only the size is another one: yesterday stays yesterday
        last = d["before"] if today else {m["id"]: m["paths"] for m in (d or {}).get("mixes") or []}
        ix, day = Index(), d["day"] if today else day_of(clock())
        made, wait = Drawer(ix, st, hist, size, day, last).all()
        if not made and d and d["mixes"] and not today:
            return d, "There are no songs to make mixes of."
        d = {"v": VERSION, "day": day, "size": size, "made": int(clock()), "mixes": made, "wait": wait, "before": last}
        _store(d)
        _write_lists(made, ix)
        return d, ""


def _covers(paths: list[str], there: dict, want: int = 4) -> list[str]:
    out = []
    for art in dict.fromkeys(there[p][R_ART] for p in paths if p in there and there[p][R_ART]):
        a = _art(art)
        if a:
            out.append(a)
            if len(out) == want:
                break
    return out


def cards(ix: Index | None) -> dict:
    """The mixes for a page: no songs, but covers, the reason, and how it stands."""
    if not io._auto_mixes_on(io._load_cfg()):
        return {"state": "none", "off": True, "rows": [], "wait": [], **_say("mixes-off", "Automatic mixes are switched off in Settings.")}
    d, why = _stored()
    if why:
        return {"state": "unread", "why": why, "refresh": True}
    if not d:
        return {"state": "wait", **_say("mixes-first", "Your mixes are being made. The first time takes a moment."), "refresh": True}
    there = ix.by_path({p for m in d["mixes"] for p in m["paths"]}) if ix else {}
    now, today = "time-" + part_of_day(clock()), _same_day(d["day"])
    return {"state": "ready" if today else "old", "day": d["day"], "made": d["made"], "size": d["size"], "wait": d.get("wait") or [],
            "rows": [{k: v for k, v in m.items() if k != "paths"} | {"covers": _covers(m["paths"], there), "now": m["id"] == now} for m in d["mixes"]],
            "refresh": not today or d["size"] != mix_size()}


def for_list(tracks: list[dict], lib: dict) -> list[dict]:
    """The mixes for `list`, in its old shape. A small library, or one that never had mixes, gets them at once; a big one shows
    what it has, and those of the new day are made in the background."""
    d, _ = _stored()
    size = mix_size()
    if not (d and _same_day(d["day"]) and d.get("size") == size):
        if d is not None and len(lib) > INLINE:
            start_refresh("quick")
        else:
            st, _ = _personal()
            if st is not None:
                try:
                    with io._Locked("refresh"):
                        ix = _open()
                        if not ix or ix.meta.get("lib") != _stamp(io.LIB):
                            build(lib, st, _folder_state())
                        d, _ = draw(st, size)
                except (NoIndex, sqlite3.Error, OSError, io.NotSaved) as e:
                    io.log_exc("media mixes", e)
    art = {t["path"]: t.get("art") or "" for t in tracks}
    out = []
    for m in (d or {}).get("mixes") or []:
        paths = [p for p in m["paths"] if p in art]
        if paths:
            out.append({"name": "Auto · " + m["name"], "auto": True, "count": len(paths), "art": io._mix_art([{"art": art[p]} for p in paths]),
                        "paths": paths, "id": m["id"], "line": m.get("line") or ""})
    return out


def name_tracks(tracks: list[dict]) -> None:
    """The listing with the names as they were read. A correction by hand is in it already and stays."""
    ix = _open()
    there = {r[0]: r for r in ix.q(f"SELECT {ROW} FROM songs")} if ix else {}
    for t in tracks:
        r = there.get(t["path"])
        if r:
            t["sure"], t["cert"], t["kind"] = bool(r[4]), r[5], r[6]
            if not t.get("edited"):
                t["title"], t["artist"], t["album"] = r[R_TITLE], r[R_ARTIST], r[15]
            if t["genre"] in ("", "Untagged") and r[8]:
                t["genre"] = r[8]


def start_refresh(*words) -> None:
    """`refresh` on its own, in the background: nobody waits for it, and it runs once at a time."""
    try:
        subprocess.Popen([sys.executable, "-I", str(Path(io.__file__).resolve()), "refresh", *words], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError as e:
        io.log_exc("media refresh", e)


# ── refresh ─────────────────────────────────────────────────────────────────
def _roots() -> list[Path]:
    return [Path(p) for p in io._wanted(io._load_cfg())]


def _folder_state() -> dict:
    return {str(p): os.path.isdir(p) for p in _roots()}


def _shown(p: str) -> str:
    home = str(Path.home())
    return "~" + p[len(home):] if p.startswith(home + "/") else p


def _has_songs(root: str) -> bool:
    """Is any song in it? It stops at the first."""
    for _, dirs, files in os.walk(root):
        dirs[:] = [d for d in dirs if not d.startswith(".")]
        if any(os.path.splitext(f)[1].lower() in io.AUDIO_EXT for f in files):
            return True
    return False


def cmd_refresh() -> None:
    """refresh [quick] [--mix-size=N] [--auto-mixes=on|off]: look for new songs, read names, take over, make today's mixes.
    Runs in the background, at the lowest priority, one at a time. `quick` does not look through the folders."""
    io.CACHE.mkdir(parents=True, exist_ok=True)
    with open(io.CACHE / "media-refresh.lock", "a") as fh:          # the lock of io._Locked("refresh")
        try:
            fcntl.flock(fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            return _answer(state="wait", busy=True)
        t0 = time.monotonic()
        try:
            os.nice(19)
        except OSError:
            pass
        io._disk_class("2")
        lib, bad = _json_there(io.LIB)
        lib, folders, old = lib or {}, _folder_state(), ""
        gone = [p for p, there in folders.items() if not there]
        if lib and gone:                                 # its drive is not there: a scan would take the songs for deleted
            old = f"{_shown(gone[0])} is not there. This is the library as it was."
        elif lib and "quick" in sys.argv[2:]:
            pass
        elif lib and not any(_has_songs(p) for p in folders):
            old = "There is no song in the music folder. This is the library as it was."
            folders = dict.fromkeys(folders, False)
        else:
            lib = io._scan_library(io._load_cfg())       # a damaged library.json is made again from the files
        if bad and not lib:
            return _refuse(bad)
        took = take_over()
        st, why = _personal()
        if st is None:
            return _refuse(why, takeover=took)
        meta = build(lib, st, folders)
        if io._auto_mixes_on(io._load_cfg()):
            d, why = draw(st, mix_size())
            mixes = {"state": "unread", "why": why} if why else {"state": "ready", "day": d["day"], "n": len(d["mixes"])}
        else:
            _write_lists([], None)
            mixes = {"state": "none", "off": True}
        _answer(state="old" if old else "ready", why=old, songs=meta["songs"], artists=meta["artists"], counts=meta["counts"], mixes=mixes,
                takeover=took, secs=round(time.monotonic() - t0, 1))


# ── what the window asks ────────────────────────────────────────────────────
def _args() -> tuple[list[str], dict]:
    """The words of a command and its `from=`, `n=` numbers."""
    words, nums = [], {}
    for a in sys.argv[2:]:
        m = re.fullmatch(r"(from|n)=(\d{1,7})", a)
        if m:
            nums[m[1]] = int(m[2])
        elif not a.startswith("--"):
            words.append(a)
    return words, nums


EMPTY = {
    "liked": ("liked-empty", "Songs you give a heart come here."),
    "recent": ("recent-none", "New songs in your music folders come here."),
    "played": ("played-none", "What you play comes here."),
    "kept": ("kept-none", "Songs in the folder NYXUS Keeps come here."),
    "mostplayed": ("mostplayed-none", "The songs you play most come here."),
    "artist": ("artist-empty", "There is no song by this artist."),
    "genre": ("genre-empty", "There is no song in this genre."),
    "unsure": ("unsure-none", "Every song has a sure name."),
    "notmusic": ("notmusic-none", "Everything looks like music."),
}
LISTS = {
    "recent": "SELECT path FROM songs ORDER BY added DESC, path",
    "kept": "SELECT path FROM songs WHERE kept=1 ORDER BY added DESC, path",
    "artist": "SELECT s.path FROM credit c JOIN songs s ON s.path=c.path WHERE c.k=? ORDER BY c.main DESC, s.kept DESC, s.title COLLATE NOCASE",
    "genre": "SELECT path FROM songs WHERE genre=? COLLATE NOCASE ORDER BY artist COLLATE NOCASE, title COLLATE NOCASE",
    "unsure": "SELECT path FROM songs WHERE sure=0 AND kind IN ('song','beat') ORDER BY added DESC, path",
    "notmusic": "SELECT path FROM songs WHERE kind NOT IN ('song','beat') ORDER BY kind, path",
}


def _song_list(what: str, arg: str, ix: Index | None, st: dict | None, why: str) -> dict:
    """{state, paths} of one list."""
    if what in ("liked", "mostplayed"):
        if st is None:
            return {"state": "unread", "why": why}
        if what == "liked":
            times = _heart_times()
            paths = sorted((p for p, e in st.items() if e.get("loved")), key=lambda p: (-times.get(p, 0), p))
        else:
            paths = sorted((p for p, e in st.items() if _mark(e.get("plays"))), key=lambda p: (-_mark(st[p]["plays"]), p))
    elif what == "played":
        hist, why = _plays()
        if hist is None:
            return {"state": "unread", "why": why}
        paths = list(dict.fromkeys(p for _, p in reversed(hist)))
    elif ix is None:
        return _wait_index()
    else:
        paths = [p for p, in ix.q(LISTS[what], (names().key(arg),) if what == "artist" else (arg,) if what == "genre" else ())]
        if what == "notmusic":
            said = {p: e["music"] for p, e in (st or {}).items() if isinstance(e.get("music"), bool)}
            paths = [p for p, v in said.items() if not v] + [p for p in paths if p not in said]
        elif what == "unsure":
            paths = [p for p in paths if not ((st or {}).get(p) or {}).get("edit", {}).get("artist")]
    return {"state": "ready", "paths": paths} if paths else {"state": "none", "paths": [], **_say(*EMPTY[what])}


def _page(part: dict, ix, st, start: int, n: int) -> dict:
    if "paths" not in part:
        return part
    paths = part.pop("paths")
    return {**part, "total": len(paths), "from": start, "rows": rows_for(paths[start:start + n], ix, st)}


def cmd_songs() -> None:
    """songs liked|recent|played|kept|mostplayed|unsure|notmusic [paths] · songs artist|genre NAME [paths]   [from=N] [n=N]
    `paths`: every path of the list and no rows, to play it."""
    words, nums = _args()
    what = words[0] if words else ""
    named = what in ("artist", "genre")
    if what not in EMPTY or named and len(words) < 2:
        return _refuse("songs: liked, recent, played, kept, mostplayed, artist NAME, genre NAME, unsure or notmusic")
    ix, (st, why) = _open(), _personal()
    try:
        part = _song_list(what, words[1] if named else "", ix, st, why)
        if words[2 if named else 1:] == ["paths"]:
            return _answer(list=what, **part, **({"total": len(part["paths"])} if "paths" in part else {}))
        _answer(list=what, **_page(part, ix, st, nums.get("from", 0), min(500, nums.get("n", 100))))
    except NoIndex:
        _answer(list=what, **_wait_index())


def cmd_rows() -> None:
    """rows PATH...: one row for each song, in this order"""
    (st, why), ix = _personal(), _open()
    _answer(state="ready" if ix else "wait", rows=rows_for(sys.argv[2:], ix, st), **({"unread": why} if why else {}))


def top(span: str, ix: Index | None, st: dict | None, why: str, n: int) -> dict:
    """The artists heard most: by plays, and only when there are too few of those by the songs that were kept."""
    if ix is None:
        return _wait_index()
    if span == "all":
        if st is None:
            return {"state": "unread", "why": why}
        plays = Counter({p: _mark(e.get("plays")) for p, e in st.items() if _mark(e.get("plays"))})
    else:
        hist, why = _plays()
        if hist is None:
            return {"state": "unread", "why": why}
        since = clock() - (7 if span == "week" else 30) * 86400
        plays = Counter(p for t, p in hist if since < t <= clock() + 86400)
    who, best, paths, known = Counter(), defaultdict(list), list(plays), set()
    for i in range(0, len(paths), 500):
        part = paths[i:i + 500]
        for p, k in ix.q(f"SELECT path, k FROM credit WHERE main=1 AND path IN ({','.join('?' * len(part))})", part):
            known.add(p)
            who[k] += plays[p]
            best[k].append((-plays[p], p))
    total, basis, note = sum(plays.values()), "plays", {}
    unknown = sum(c for p, c in plays.items() if p not in known)
    if total < TOP_NEEDS[0] or len(who) < TOP_NEEDS[1]:
        when = {"week": "this week", "month": "this month", "all": "so far"}[span]
        who = Counter(dict(ix.q("SELECT k, kept FROM artists WHERE kept>0 ORDER BY kept DESC, n DESC, k LIMIT ?", (n,))))
        if not who:
            return {"state": "wait", "have": total, "need": TOP_NEEDS[0],
                    **_say("top-none", "Your top artists come from what you play. {n} plays {when}.", n=total, when=when)}
        basis, note = "kept", _say("top-kept", "By songs you kept: there are only {n} plays {when}", n=total, when=when)
    rows = []
    for k, c in sorted(who.items(), key=lambda x: (-x[1], x[0]))[:n]:
        name, songs, genre = (ix.q("SELECT name, n, genre FROM artists WHERE k=?", (k,)) or [(k, 0, "")])[0]
        mine = [p for _, p in sorted(best[k])][:20] + [p for p, in ix.q(
            "SELECT s.path FROM credit c JOIN songs s ON s.path=c.path WHERE c.k=? AND c.main=1 AND s.art<>'' ORDER BY s.kept DESC, s.added DESC LIMIT 8", (k,))]
        art = _covers(mine, ix.by_path(dict.fromkeys(mine)), 1)
        rows.append({"artist": name, "k": k, basis: c, "songs": songs, "genre": genre, "art": art[0] if art else ""})
    return {"state": "ready", "span": span, "basis": basis, "total": total, "unknown": unknown, "rows": rows, **note}


def cmd_top() -> None:
    """top week|month|all [n=N]"""
    words, nums = _args()
    span = words[0] if words and words[0] in ("week", "month", "all") else "week"
    st, why = _personal()
    try:
        _answer(**top(span, _open(), st, why, min(200, nums.get("n", 50))))
    except NoIndex:
        _answer(**_wait_index())


def _session() -> tuple[dict | None, str]:
    """What was played last: ({paths, index, pos}, ""), (None, "") for nothing, or why it could not be read."""
    ses, why = _json_there(io.SESSION)
    if why or not ses:
        return None, why
    ses = io._last_session()
    paths = [str(p) for p in ses.get("paths") or [] if p] if isinstance(ses.get("paths"), list) else []
    return ({"paths": paths, "index": min(len(paths) - 1, _mark(ses.get("index"))), "pos": _float(ses.get("pos"))} if paths else None), ""


def _continue(ix, st) -> dict:
    ses, why = _session()
    if why:
        return {"state": "unread", "why": why}
    if not ses:
        return {"state": "none", **_say("continue-none", "What you play last waits here for you.")}
    return {"state": "ready", "index": ses["index"], "count": len(ses["paths"]), "pos": ses["pos"], "source": _source(),
            "song": rows_for([ses["paths"][ses["index"]]], ix, st)[0]}


def cmd_home() -> None:
    """home [n=N]: the first page, from what is stored. Nothing is looked for and nothing is written."""
    n = min(60, _args()[1].get("n", 20))
    ix, (st, why) = _open(), _personal()

    def part(f):
        try:
            return f()
        except NoIndex:
            return _wait_index()

    def songs(what):
        return part(lambda: _page(_song_list(what, "", ix, st, why), ix, st, 0, n))
    mixes = part(lambda: cards(ix))
    lost = [p for p, there in _folder_state().items() if not there]
    lib = _wait_index() if ix is None else {
        "state": "old" if lost or not all(ix.meta["folders"].values()) else "ready", **{k: ix.meta[k] for k in ("made", "songs", "artists", "counts")},
        **({"why": f"{_shown(lost[0])} is not there."} if lost else {})}
    _answer(**{"continue": part(lambda: _continue(ix, st))}, mixes=mixes, recent=songs("recent"), liked=songs("liked"), played=songs("played"),
            top=part(lambda: top("week", ix, st, why, n)), library=lib, now=int(clock()),
            refresh=ix is None or ix.meta.get("lib") != _stamp(io.LIB) or bool(mixes.get("refresh")), **({"unread": why} if why else {}))


def cmd_mixes() -> None:
    """mixes: today's mixes, without their songs"""
    try:
        _answer(**cards(_open()))
    except NoIndex:
        _answer(**_wait_index())


def cmd_mix() -> None:
    """mix show ID [from=N] [n=N] | mix again ID | mix keep ID [NAME]"""
    words, nums = _args()
    op, i = (words + ["", ""])[:2]
    if op not in ("show", "again", "keep") or not i:
        return _refuse("mix show|again|keep ID")
    (st, why), start, n = _personal(), nums.get("from", 0), nums.get("n", 200)

    def full(m, ix, state):
        return {"state": state, **{k: v for k, v in m.items() if k != "state"}, "from": start,
                "covers": _covers(m["paths"], ix.by_path(m["paths"])) if ix else [], "rows": rows_for(m["paths"][start:start + n], ix, st)}
    try:
        with io._Locked("mixes"):
            d, bad = _stored()
            at = next((x for x, m in enumerate((d or {}).get("mixes") or []) if m["id"] == i), None)
            if at is None:
                return _refuse(bad or "There is no such mix today.", state="unread" if bad else "none")
            m = d["mixes"][at]
            if op == "show":
                return _answer(**full(m, _open(), "ready" if _same_day(d["day"]) else "old"))
            if op == "keep":
                had = m.get("keptAs")
                with io._Locked("playlists"):
                    if had and (len(words) < 3 or io._safe_name(words[2]) == had) and os.path.lexists(io._pl_path(had)):
                        return _answer(name=had, already=True, count=len(io._pl_read(had)))
                    day = time.localtime(m.get("made") or clock())
                    name = io._pl_free(words[2] if len(words) > 2 else f"{m['name']} · {time.strftime('%b', day)} {day.tm_mday}")
                    io._pl_write(name, m["paths"])
                m["keptAs"] = name
                _store(d)
                return _answer(name=name, already=False, count=len(m["paths"]))
            hist, bad = _plays()
            if st is None or hist is None:
                return _refuse(why or bad)
            ix = Index()
            new = Drawer(ix, st, hist, mix_size(), d["day"], {i: m["paths"]}).one(i, _mark(m.get("gen")) + 1)
            if not new.get("paths"):
                return _refuse(new.get("say") or "There are no songs for this mix now.")
            d["mixes"][at] = new
            _store(d)
            _write_lists(d["mixes"], ix)
            _answer(**full(new, ix, "ready"))
    except NoIndex:
        _answer(**_wait_index())
    except (OSError, ValueError) as e:
        _refuse(str(e))


def cmd_more() -> None:
    """more PATH [n=N]: more like this song, by the same people, who sings with them, and the same genre"""
    words, nums = _args()
    st, why = _personal()
    if not words or st is None:
        return _refuse(why or "more PATH")
    try:
        ix = Index()
        here = ix.q("SELECT genre, space, sure FROM songs WHERE path=?", (words[0],))
        if not here:
            return _refuse("This song is not in the library.")
        genre, keys = here[0][0], set(json.loads(here[0][1])) if here[0][2] else set()
        if not keys and not genre:
            return _answer(state="none", rows=[], paths=[], **_say("more-none", "The artist of this song is not known. Correct its name, and there is more like it."))
        P, with_, me = Pool(ix, st), _company(ix, sorted(keys)), words[0]

        def fits(s):
            own = 9 if s.sure and keys.intersection(s.space) else 0
            return 0 if s.path == P.double.get(me, me) else own * s.patience() + _alike(P, s, with_, genre)
        songs, _ = arrange(_shuffled(P.proper, fits, random.Random(f"{me}|{int(clock())}")), min(200, nums.get("n", 50)), set())
        paths = [s.path for s in songs]
        _answer(state="ready" if paths else "none", paths=paths, rows=rows_for(paths, ix, st),
                **({} if paths else _say("more-few", "There is nothing like it in the library.")))
    except NoIndex:
        _answer(**_wait_index())


def go_on(last: str, have: set[str], n: int) -> list[str] | None:
    """What plays when the queue is at its end: songs by the same people and of the same genre as `last` first, then anything the
    person is likely to want. Nothing that was in the queue, also not as another file. None: nothing is worked out yet."""
    st, _ = _personal()
    try:
        ix = Index()
        here = ix.q("SELECT genre, space, sure FROM songs WHERE path=?", (last,))
        genre, keys = (here[0][0], set(json.loads(here[0][1])) if here[0][2] else set()) if here else ("", set())
        P, with_ = Pool(ix, st or {}), _company(ix, sorted(keys))
    except NoIndex:
        return None
    was = {P.double.get(p, p) for p in have}
    names_ = {P.songs[p].song for p in was if p in P.songs}
    now, rng = clock(), random.Random()

    def fresh(s):
        return 0.1 if now - s.last < 6 * 3600 else 1

    def like(s):
        own = 9 if s.sure and keys.intersection(s.space) else 0
        return (own * s.patience() + _alike(P, s, with_, genre)) * fresh(s)
    left = [s for s in P.proper if s.path not in was and s.song not in names_]
    near = _shuffled(left, like, rng)[:n]
    took = {s.path for s in near}
    line = near + _shuffled([s for s in left if s.path not in took], lambda s: P.weight(s) * fresh(s), rng)[:n]
    first, _ = arrange(line, min(n, 50), set())
    took = {s.path for s in first}
    return [s.path for s in first] + [s.path for s in line if s.path not in took]


def cmd_name() -> None:
    """name PATH: what the file is called, how it was read, how certain that is, and what else it could be"""
    path = sys.argv[2] if len(sys.argv) > 2 else ""
    (st, why), ix = _personal(), _open()
    if ix is None:
        return _answer(file=Path(path).name, **_wait_index())
    r = ix.q("SELECT how, double FROM songs WHERE path=?", (path,))
    if not r:
        return _answer(file=Path(path).name, state="none", **_say("name-none", "This song is not in the library."))
    row = rows_for([path], ix, st)[0]
    hand = ((st or {}).get(path) or {}).get("edit") or {}
    g = row["guess"] or []
    offer = [{"artist": g[0], "title": g[1]}, {"artist": g[1], "title": g[0]}] if len(g) == 2 else []
    _answer(state="ready", file=Path(path).name, how="hand" if hand.get("artist") else r[0][0], double=r[0][1], hand=hand, offer=offer,
            **{k: row[k] for k in ("title", "artist", "feats", "cert", "sure", "kind", "why", "genre", "genreFrom")}, **({"unread": why} if why else {}))


def cmd_music() -> None:
    """music on|off|auto PATH...: this is music, this is none, or decide yourself again"""
    mode, paths = sys.argv[2] if len(sys.argv) > 2 else "", sys.argv[3:]
    if mode not in ("on", "off", "auto") or not paths:
        return _refuse("music on|off|auto PATH...")

    def f(e):
        e.pop("music", None)
        e.pop("musicAt", None)
        if mode != "auto":
            e["music"], e["musicAt"] = mode == "on", int(clock())        # the time also keeps an entry that only says "no"
    io._stat_update(paths, f)
    _answer(n=len(paths), music=mode)


# ── what comes next ─────────────────────────────────────────────────────────
def SOURCE() -> Path:
    return io.CACHE / "media-source.json"


def _source() -> dict | None:
    return _json_there(SOURCE())[0] or None


def note_source(src) -> None:
    """`play` says where its songs come from ({kind, id, name}), so Up next can say it."""
    keep = {k: str(src[k])[:200] for k in ("kind", "id", "name") if src.get(k)} if isinstance(src, dict) else {}
    try:
        tmp = SOURCE().with_name(f"media-source.{os.getpid()}.tmp")
        tmp.write_text(json.dumps(keep))
        os.replace(tmp, SOURCE())
    except OSError as e:
        io.log_exc("media source", e)


def cmd_upnext() -> None:
    """upnext [from=N] [n=N]: what plays and what comes, with names, covers, hearts and lengths"""
    nums = _args()[1]
    props = ["playlist-pos", "playlist", "pid", "time-pos", "duration", "pause", "loop-playlist", "loop-file"]
    got = io._mpv_ask([["get_property", p] for p in props], 6.0)
    (st, why), ix = _personal(), _open()
    alive = got is not None
    if alive and (len(got) < len(props) or not isinstance(got[1], list)):
        return _answer(state="unread", alive=True, busy=True, why="The player had no time to answer.")
    if alive:
        paths = [str(e.get("filename") or "") for e in got[1] if isinstance(e, dict)]
        ids, at, pos, dur = io._queue_ids(got[1], got[2]), got[0] if isinstance(got[0], int) else -1, _float(got[3]), _float(got[4])
        paused, loop = got[5] is True, "one" if got[7] in (True, "inf", "yes") else "all" if got[6] in (True, "inf", "yes") else "off"
    else:
        ses, bad = _session()
        if bad:
            return _answer(state="unread", alive=False, why=bad)
        ses = ses or {"paths": [], "index": -1, "pos": 0}
        paths, ids, at, pos, dur, paused, loop = ses["paths"], [], ses["index"], ses["pos"], 0, True, "off"
    if not paths:
        return _answer(state="none", alive=alive, total=0, rows=[], **_say("queue-none", "Play something, and what comes next stands here."))
    at = min(at, len(paths) - 1)
    a, n = nums.get("from", at + 1), min(500, nums.get("n", 100))
    try:
        secs = {} if ix is None else dict(ix.q("SELECT path, secs FROM songs")) if len(paths) > 500 else {p: r[R_SECS] for p, r in ix.by_path(dict.fromkeys(paths)).items()}
        near = rows_for(paths[max(0, at):at + 2], ix, st)
        rows = rows_for(paths[a:a + n], ix, st)
    except NoIndex:
        secs, near, rows = {}, rows_for(paths[max(0, at):at + 2], None, st), rows_for(paths[a:a + n], None, st)
    for x, r in enumerate(rows, a):
        r["place"] = x
        if x < len(ids):
            r["id"] = ids[x]
    current = near.pop(0) if at >= 0 else None
    rest = [secs.get(p) or 0 for p in paths[at + 1:]]
    here = dur or (secs.get(paths[at]) or 0 if at >= 0 else 0)
    _answer(state="ready", alive=alive, paused=paused, loop=loop, index=at, total=len(paths), source=_source(), current=current,
            pos=pos, duration=here, next=near[0] if near else None, left=len(rest), leftSecs=round(sum(rest) + max(0, here - pos)),
            unknownLengths=sum(x <= 0 for x in rest), rows=rows, **{"from": a}, **({"unread": why} if why else {}))


# ── for pages: the library in numbers, and covers ───────────────────────────
def cmd_library() -> None:
    """library: what is there, in numbers. Read from library.json and the index; no folder is walked and nothing is written."""
    lib, why = _json_there(io.LIB)
    ix = _open()
    rows = [{"path": p, "shown": _shown(p), "there": there, "songs": 0, "bytes": 0} for p, there in _folder_state().items()]
    if lib is None:
        part = {"state": "unread", "why": why} if why else _wait_index()
        return _answer(**part, folders=[{k: r[k] for k in ("path", "shown", "there")} for r in rows])
    other, secs, unknown = {"songs": 0, "bytes": 0}, 0.0, 0
    order = sorted(rows, key=lambda r: -len(r["path"]))
    for p, r in lib.items():
        if isinstance(r, dict):
            slot = next((x for x in order if p.startswith(x["path"].rstrip("/") + "/")), other)
            slot["songs"] += 1
            slot["bytes"] += _mark(r.get("size"))
            d = _float(r.get("duration"))
            secs += d
            unknown += not d
    same = ix is not None and ix.meta["lib"] == _stamp(io.LIB)
    _answer(state="ready" if all(r["there"] for r in rows) else "old", folders=rows, other=other, songs=len(lib),
            bytes=sum(r["bytes"] for r in rows) + other["bytes"], secs=round(secs), unknownLengths=unknown,
            counted=max(int(io.LIB.stat().st_mtime), ix.meta["made"] if same else 0),
            names={"state": "ready" if same else "old", **{k: ix.meta[k] for k in ("artists", "withGenre", "asked", "counts", "made")}} if ix else _wait_index())


TIERS = (64, 128, 256, 512, 1024)


def _cover_file(art: str, px: int) -> Path:
    s = os.stat(art)
    h = hashlib.blake2b(f"{art}|{s.st_mtime_ns}|{s.st_size}".encode("utf-8", "surrogateescape"), digest_size=12).hexdigest()
    return io.CACHE / "media-covers" / str(px) / f"{h}.jpg"


def cmd_covers() -> None:
    """covers PX [make] PATH...: the cover of each song, small if there is a small one already (`made`), else as it is.
    `make` makes the missing ones first; the window asks without it, and then with it in the background."""
    a = sys.argv[2:]
    if not a or not a[0].isdigit():
        return _refuse("covers PX [make] PATH...")
    px = next((t for t in TIERS if t >= int(a[0])), TIERS[-1])
    make = a[1:2] == ["make"]
    paths = a[2 if make else 1:][:200]
    try:
        there = Index().by_path(dict.fromkeys(paths))
    except NoIndex:
        return _answer(**_wait_index())
    out, todo = {}, 0
    for p in paths:
        art = _art(there[p][R_ART]) if p in there else ""
        ok, f = False, None
        if art:
            try:
                f = _cover_file(art, px)
                ok = f.is_file() or make and _shrink(art, f, px)
            except OSError:
                ok = False
            todo += not ok
        out[p] = {"file": str(f) if ok else art, "made": bool(ok)}
    _answer(state="ready", px=px, covers=out, todo=todo)


def _shrink(art: str, to: Path, px: int) -> bool:
    tmp = to.with_name(f"{to.stem}.{os.getpid()}.tmp")
    try:
        from PIL import Image
        to.parent.mkdir(parents=True, exist_ok=True)
        with Image.open(art) as im:
            im.draft("RGB", (px, px))
            im = im.convert("RGB")
            im.thumbnail((px, px), Image.LANCZOS)
            im.save(tmp, "JPEG", quality=88)
        os.replace(tmp, to)
        return True
    except Exception as e:                               # no Pillow, or a picture that is none: the original stays
        tmp.unlink(missing_ok=True)
        io.log_exc("media cover", e)
        return False


def artist_names() -> list[str] | None:
    """The artists whose names are certain, for the genre lookup."""
    ix = _open()
    return [r[0] for r in ix.q("SELECT name FROM artists")] if ix else None


COMMANDS = {"home": cmd_home, "refresh": cmd_refresh, "mixes": cmd_mixes, "mix": cmd_mix, "songs": cmd_songs, "rows": cmd_rows, "top": cmd_top,
            "more": cmd_more, "name": cmd_name, "music": cmd_music, "upnext": cmd_upnext, "library": cmd_library, "covers": cmd_covers}
