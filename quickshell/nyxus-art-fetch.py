#!/usr/bin/env python3
"""Replace thumbnail-grade album art with real covers.

The owner: "album art is blurry i keep noticing this".

Measured before writing any of this, over the 2,357 distinct cover files the
library had cached:

    1637  120x120
     485  600x600
     199  150x84      <- not even square
      26  other, small

So 79% of the covers were thumbnail-grade, and the hero on the Now Playing
page draws at ~460px. A 120px image shown at 460px is a 3.9x upscale, which
is exactly the blur that was being reported.

It is NOT an extraction bug. 60 of the low-res files were probed for every
PICTURE block they carry and *none* of them held anything larger than what
was already cached -- these FLACs were tagged with thumbnails. The art has to
come from somewhere else, so it comes from the iTunes Search API, which this
codebase already queries for artist genres.

What this does NOT do:
  * touch the audio files. Nothing is retagged.
  * overwrite good art. Anything already >= 500px is left alone.
  * replace the `art` column. The originals stay exactly where they are and
    a rescan still rebuilds them; the upgrade lives in its own table, so
    re-running a scan cannot undo this work and this cannot corrupt a scan.
  * accept a cover on trust. A wrong sleeve is worse than a soft one, so a
    result has to match on BOTH artist and album after normalisation or it
    is refused and the album keeps what it had.

Resumable: every album already in art_override is skipped, and no-match/failed
lookups are recorded in art_fetch_status so a re-run does not hammer iTunes
with the same hopeless requests. Use --retry-misses when deliberately topping
up old failures after a rate-limit window clears.

Usage:  nyxus-art-fetch.py [--limit N] [--stop-after-upgrades N]
                            [--retry-misses] [--dry-run] [--min-size PX]
"""

from __future__ import annotations

import argparse
import email.utils
import hashlib
import io
import json
import os
import random
import re
import sqlite3
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

DB = Path.home() / ".local/share/nyxus/media/library.db"
OUT_DIR = Path.home() / ".local/share/nyxus/media/art-hires"
UA = "nyxus-media/1.0 (+local library art)"

# iTunes is not a bulk endpoint. This stays deliberately slow: the job is
# resumable, so being polite costs nothing that matters.
DELAY = 3.2
RETRIES = 4
INITIAL_BACKOFF = 8.0
MAX_BACKOFF = 300.0
RETRY_HTTP = {403, 408, 425, 429, 500, 502, 503, 504}
WANT = ["1200x1200bb.jpg", "600x600bb.jpg"]

_PAREN = re.compile(r"\([^)]*\)|\[[^\]]*\]")
_NOISE = re.compile(
    r"\b(deluxe|expanded|explicit|edition|version|remaster(ed)?|bonus|"
    r"anniversary|complete|extended|reissue|original|motion|picture|"
    r"soundtrack|the)\b")
_PUNCT = re.compile(r"[^a-z0-9]+")


class FetchBlocked(RuntimeError):
    """The remote endpoint/network would not answer after polite retries."""


def norm(s: str) -> str:
    """Fold a title down to something two catalogues can agree on."""
    s = (s or "").lower()
    s = _PAREN.sub(" ", s)
    s = s.replace("&", " and ")
    s = _NOISE.sub(" ", s)
    return _PUNCT.sub("", s)


def lead_artist(s: str) -> str:
    """First credited name. Compilations list six; iTunes lists one."""
    s = (s or "")
    for sep in ("feat.", "featuring", " ft.", " ft ", " x ", ",", "&", "/"):
        i = s.lower().find(sep)
        if i > 0:
            s = s[:i]
    return s.strip()


def matches(want_ar: str, want_al: str, got_ar: str, got_al: str) -> bool:
    """Both fields must agree. The ALBUM has to match exactly once folded.

    'Based On A T.R.U. Story' vs 'Based On a T.R.U. Story (Deluxe Version)'
    is the same record and passes, because norm() strips the parenthetical.

    The album deliberately does NOT accept a prefix match. Allowing one put
    'Pink Friday''s sleeve on 'Pink Friday 2' -- and this library holds both.
    'Tha Carter III' vs 'Tha Carter II' fails the same way. A sequel is a
    different record, and a confident wrong cover is worse than a soft one.

    The artist keeps some slack, because credits genuinely vary between a
    local tag and a catalogue ('2 Chainz & Lil Wayne' vs '2 Chainz').
    """
    a, b = norm(want_al), norm(got_al)
    if not a or not b or a != b:
        return False
    x, y = norm(lead_artist(want_ar)), norm(lead_artist(got_ar))
    if not x or not y:
        return False
    return x == y or x.startswith(y) or y.startswith(x)


def retry_after(headers) -> float | None:
    raw = headers.get("Retry-After") if headers else None
    if not raw:
        return None
    try:
        return max(0.0, float(raw))
    except ValueError:
        try:
            dt = email.utils.parsedate_to_datetime(raw)
            return max(0.0, dt.timestamp() - time.time())
        except (TypeError, ValueError, OSError):
            return None


def backoff_delay(headers, attempt: int, base: float, cap: float) -> float:
    server = retry_after(headers)
    exponential = base * (2 ** attempt)
    delay = max(server or 0.0, exponential)
    delay = min(cap, delay)
    return delay + random.uniform(0.0, min(1.0, delay * 0.1))


def request_bytes(req: urllib.request.Request, *, label: str, timeout: float,
                  retries: int, initial_backoff: float, max_backoff: float,
                  allow_not_found: bool = False) -> bytes | None:
    for attempt in range(retries + 1):
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if allow_not_found and e.code == 404:
                return None
            if e.code not in RETRY_HTTP:
                raise FetchBlocked(f"{label}: HTTP {e.code}") from e
            if attempt >= retries:
                raise FetchBlocked(
                    f"{label}: HTTP {e.code} after {retries + 1} attempts") from e
            delay = backoff_delay(e.headers, attempt, initial_backoff, max_backoff)
            print(f"  backoff: {label}: HTTP {e.code}; "
                  f"retry {attempt + 1}/{retries} in {delay:.1f}s",
                  file=sys.stderr, flush=True)
            time.sleep(delay)
        except (urllib.error.URLError, OSError, TimeoutError) as e:
            if attempt >= retries:
                raise FetchBlocked(
                    f"{label}: {e.__class__.__name__} after "
                    f"{retries + 1} attempts") from e
            delay = backoff_delay(None, attempt, initial_backoff, max_backoff)
            print(f"  backoff: {label}: {e.__class__.__name__}; "
                  f"retry {attempt + 1}/{retries} in {delay:.1f}s",
                  file=sys.stderr, flush=True)
            time.sleep(delay)
    raise FetchBlocked(f"{label}: exhausted retries")


def request_json(req: urllib.request.Request, *, label: str, timeout: float,
                 retries: int, initial_backoff: float,
                 max_backoff: float) -> dict:
    raw = request_bytes(req, label=label, timeout=timeout, retries=retries,
                        initial_backoff=initial_backoff,
                        max_backoff=max_backoff)
    try:
        return json.loads((raw or b"{}").decode("utf-8"))
    except json.JSONDecodeError as e:
        raise FetchBlocked(f"{label}: invalid JSON from iTunes") from e


def itunes(artist: str, album: str, *, timeout: float = 12.0,
           retries: int = RETRIES, initial_backoff: float = INITIAL_BACKOFF,
           max_backoff: float = MAX_BACKOFF) -> tuple | None:
    term = f"{lead_artist(artist)} {album}".strip()
    url = ("https://itunes.apple.com/search?term="
           + urllib.parse.quote(term)
           + "&entity=album&limit=6")
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    data = request_json(req, label=f"iTunes search {artist} -- {album}",
                        timeout=timeout, retries=retries,
                        initial_backoff=initial_backoff,
                        max_backoff=max_backoff)
    for res in data.get("results", []):
        got_ar = res.get("artistName", "")
        got_al = res.get("collectionName", "")
        url100 = res.get("artworkUrl100", "")
        if not url100:
            continue
        if matches(artist, album, got_ar, got_al):
            return got_ar, got_al, url100
    return None


def grab(url100: str, *, timeout: float = 25.0, retries: int = RETRIES,
         initial_backoff: float = INITIAL_BACKOFF,
         max_backoff: float = MAX_BACKOFF) -> tuple[bytes, int, int] | None:
    """Ask for the big rendition. The 100x100 in the URL is just a filename."""
    base = url100.rsplit("/", 1)[0]
    for size in WANT:
        req = urllib.request.Request(base + "/" + size,
                                     headers={"User-Agent": UA})
        raw = request_bytes(req, label=f"cover download {size}", timeout=timeout,
                            retries=retries,
                            initial_backoff=initial_backoff,
                            max_backoff=max_backoff,
                            allow_not_found=True)
        if raw is None:
            continue
        if len(raw) < 4096:
            continue
        try:
            from PIL import Image
            w, h = Image.open(io.BytesIO(raw)).size
        except Exception:
            # Pillow is not a hard dependency: trust the rendition name.
            w = h = int(size.split("x")[0])
        return raw, w, h
    return None


def current_width(path: str) -> int:
    if not path:
        return 0
    try:
        from PIL import Image
        return Image.open(path).size[0]
    except Exception:
        return 0


def ensure_schema(cx: sqlite3.Connection) -> None:
    # Its own table. library.cpp builds `tracks` with CREATE TABLE IF NOT
    # EXISTS and never drops it, so this survives every future rescan.
    cx.execute("""CREATE TABLE IF NOT EXISTS art_override(
                      akey TEXT PRIMARY KEY,
                      artist TEXT, album TEXT,
                      path TEXT, w INTEGER, h INTEGER,
                      src TEXT, matched TEXT, fetched INTEGER)""")
    cx.execute("""CREATE TABLE IF NOT EXISTS art_fetch_status(
                      akey TEXT PRIMARY KEY,
                      artist TEXT, album TEXT,
                      status TEXT, detail TEXT, tried INTEGER)""")
    cx.commit()


def akey(artist: str, album: str) -> str:
    return f"{(artist or '').lower()}|{(album or '').lower()}"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--stop-after-upgrades", type=int, default=0,
                    help="stop once this many covers have been upgraded")
    ap.add_argument("--min-size", type=int, default=500,
                    help="albums whose art is narrower than this are upgraded")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--retry-misses", action="store_true",
                    help="retry albums previously recorded as no-match/failed")
    ap.add_argument("--delay", type=float, default=DELAY,
                    help="seconds between iTunes searches")
    ap.add_argument("--retries", type=int, default=RETRIES,
                    help="per-request retries for rate limits/transient errors")
    ap.add_argument("--initial-backoff", type=float, default=INITIAL_BACKOFF,
                    help="first retry backoff in seconds")
    ap.add_argument("--max-backoff", type=float, default=MAX_BACKOFF,
                    help="maximum retry backoff in seconds")
    args = ap.parse_args()

    if not DB.exists():
        print(f"no library at {DB}", file=sys.stderr)
        return 1

    cx = sqlite3.connect(str(DB))
    ensure_schema(cx)

    done = {r[0] for r in cx.execute("SELECT akey FROM art_override")}
    skip_status = {}
    if not args.retry_misses:
        skip_status = {
            r[0]: r[1] for r in cx.execute(
                "SELECT akey,status FROM art_fetch_status "
                "WHERE status IN ('no-match','failed')")
        }

    rows = cx.execute(
        "SELECT artist, album, MAX(COALESCE(art,'')) FROM tracks "
        "WHERE album <> '' AND album <> 'Unknown album' "
        "  AND artist <> '' GROUP BY lower(artist), lower(album)").fetchall()

    todo = []
    for artist, album, art in rows:
        k = akey(artist, album)
        if k in done:
            continue
        if k in skip_status:
            continue
        if current_width(art) >= args.min_size:
            continue
        todo.append((k, artist, album))

    print(f"{len(rows)} albums, {len(done)} already upgraded, "
          f"{len(skip_status)} skipped from prior no-match/failed, "
          f"{len(todo)} to try")
    if args.limit:
        todo = todo[:args.limit]
    if args.dry_run:
        for k, ar, al in todo:
            print("  would fetch:", ar, "--", al)
        return 0

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    ok = miss = fail = blocked = 0

    for n, (k, artist, album) in enumerate(todo, 1):
        time.sleep(max(0.0, args.delay))
        try:
            hit = itunes(artist, album, retries=args.retries,
                         initial_backoff=args.initial_backoff,
                         max_backoff=args.max_backoff)
        except FetchBlocked as e:
            blocked += 1
            print(f"  stopped: {artist} -- {album}: {e}",
                  file=sys.stderr, flush=True)
            break
        if hit is None:
            miss += 1
            cx.execute(
                "INSERT OR REPLACE INTO art_fetch_status"
                "(akey,artist,album,status,detail,tried)"
                " VALUES(?,?,?,?,?,?)",
                (k, artist, album, "no-match",
                 "no confident iTunes album match", int(time.time())))
            cx.commit()
        else:
            got_ar, got_al, url100 = hit
            try:
                blob = grab(url100, retries=args.retries,
                            initial_backoff=args.initial_backoff,
                            max_backoff=args.max_backoff)
            except FetchBlocked as e:
                blocked += 1
                print(f"  stopped: {artist} -- {album}: {e}",
                      file=sys.stderr, flush=True)
                break
            if blob is None:
                fail += 1
                cx.execute(
                    "INSERT OR REPLACE INTO art_fetch_status"
                    "(akey,artist,album,status,detail,tried)"
                    " VALUES(?,?,?,?,?,?)",
                    (k, artist, album, "failed",
                     "matched iTunes album but no usable artwork rendition",
                     int(time.time())))
                cx.commit()
            else:
                raw, w, h = blob
                name = hashlib.sha1(k.encode("utf-8", "replace")).hexdigest()
                out = OUT_DIR / f"{name}.jpg"
                tmp = out.with_name(f"{out.stem}.{os.getpid()}.tmp")
                try:
                    tmp.write_bytes(raw)
                    tmp.replace(out)
                    cx.execute(
                        "INSERT OR REPLACE INTO art_override"
                        "(akey,artist,album,path,w,h,src,matched,fetched)"
                        " VALUES(?,?,?,?,?,?,?,?,?)",
                        (k, artist, album, str(out), w, h, "itunes",
                         f"{got_ar} -- {got_al}", int(time.time())))
                    cx.execute("DELETE FROM art_fetch_status WHERE akey = ?",
                               (k,))
                    cx.commit()
                    ok += 1
                    if args.stop_after_upgrades and ok >= args.stop_after_upgrades:
                        print(f"  stopping after {ok} requested upgrade(s)",
                              flush=True)
                        break
                except OSError:
                    fail += 1
                    cx.execute(
                        "INSERT OR REPLACE INTO art_fetch_status"
                        "(akey,artist,album,status,detail,tried)"
                        " VALUES(?,?,?,?,?,?)",
                        (k, artist, album, "failed",
                         f"could not write {out}", int(time.time())))
                    cx.commit()

        if n % 25 == 0 or n == len(todo):
            print(f"  {n}/{len(todo)}  upgraded {ok}  no-match {miss}  "
                  f"failed {fail}  blocked {blocked}", flush=True)

    print(f"done: {ok} upgraded, {miss} with no confident match, "
          f"{fail} failed, {blocked} blocked")
    cx.close()
    if blocked:
        return 2
    return 1 if fail else 0


if __name__ == "__main__":
    sys.exit(main())
