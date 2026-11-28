#!/usr/bin/env python3
"""Library, mixes, play, and EasyEffects EQ for Media.qml."""
from __future__ import annotations

import fcntl
import hashlib
import json
import os
import re
import socket
import subprocess
import time
import sys
from collections import defaultdict
from pathlib import Path

LIB = Path.home() / ".local/share/nyxus/media/library.json"
CFG = Path.home() / ".config/nyxus/media.json"
MIX_DIR = Path.home() / ".local/share/nyxus/media/mixes"
KEEPS = str(Path.home() / "Music/NYXUS Keeps")
CACHE = Path.home() / ".cache/nyxus"
GENRE_CACHE = CACHE / "media-genre.json"
ART_DIR = CACHE / "media-art"
ARTIST_GENRE = CACHE / "media-artist-genre.json"
PLAYLIST = CACHE / "media-queue.m3u8"
SOCK = CACHE / "media.sock"
EQ_LOCK = CACHE / "media-eq.lock"
LIM_RELEASE = 20.0  # Easy Effects clamps the limiter release to 20 ms
EE_PRESET = os.environ.get("NYXUS_EE_PRESET") or "nyxus-media-eq"
EE_DIRS = (
    Path.home() / ".local/share/easyeffects/output",
    Path.home() / ".config/easyeffects/output",
)
EE_SOCK = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}") / "EasyEffectsServer"

# Band layout is Joseph's approved "Deep Bass" layout: 31/50/80/125 Hz carry
# the low end (soundbars cannot play 31, so it stays modest); the 62 Hz and
# 1 kHz bands were folded into 50/80 and 500/2k. Easy Effects 8.3.2 is proven
# fine with the plain Bell / left-only block, so that is what is written.
EQ_FREQS = [31.0, 50.0, 80.0, 125.0, 250.0, 500.0, 2000.0, 4000.0, 8000.0, 16000.0]
EQ_QS = [1.0, 0.9, 1.0, 1.0, 1.2, 1.0, 1.0, 1.0, 1.0, 1.0]
# How much of the Bass control lands on each band (x BASS_MAX_DB at 100 %).
BASS_W = [0.25, 1.0, 1.0, 0.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
BASS_MAX_DB = 8.0
BASS_MAX_ENH = 8.0
DEFAULT_PRESET = "Deep Bass"


def _legacy(old: list[float]) -> list[float]:
    """Old 31/62/125/250/500/1k/2k/4k/8k/16k curves -> the new layout."""
    return [old[0], old[1], (old[1] + old[2]) / 2.0, old[2], old[3], old[4],
            old[6], old[7], old[8], old[9]]


# name -> bands, default Bass 0-100, enh = bass_enhancer base amount (0 = off),
# margin = extra EQ headroom in dB, lim = (threshold dB, input gain dB)
# override for the limiter (None = clean peak shaver), flat = full bypass.
PRESETS = {
    "Deep Bass": dict(bands=[8.5, 6, 5, 2, -2, -0.5, 1, 2, 3, 3],
                      bass=0, enh=0.0, margin=0.0, lim=None),
    "Bass Max": dict(bands=[3, 6, 5, 2, -2, -0.5, 1, 2, 3, 3],
                     bass=75, enh=4.0, margin=1.0, lim=None),
    "Club / Trap": dict(bands=[3, 6, 5, 1, -2, -1, 1, 3, 4, 4],
                        bass=40, enh=3.0, margin=1.0, lim=None),
    "Balanced": dict(bands=[2, 2.5, 1.5, 0, -1, 0, 0.5, 1.5, 2.5, 2],
                     bass=0, enh=0.0, margin=1.0, lim=None),
    "Vocal Clarity": dict(bands=[-2, -2, -1.5, -0.5, -1, 1, 3, 3, 1.5, 0.5],
                          bass=0, enh=0.0, margin=1.0, lim=(-4.0, 5.0)),
    "Podcast / Speech": dict(bands=[-6, -5, -3, -1, 0, 1, 3, 2, 0, -2],
                             bass=0, enh=0.0, margin=1.0, lim=(-4.0, 6.0)),
    "Late Night": dict(bands=[1, 1.5, 1, 0, -1, 0, 1, 1, 0, -1],
                       bass=0, enh=0.0, margin=1.0, lim=(-12.0, 8.0)),
    "Flat": dict(bands=[0] * 10, bass=0, enh=0.0, margin=1.0, lim=None,
                 flat=True),
}
# The older presets stay selectable (EQ_PRESETS back-compat), remapped.
_LEGACY = {
    "Bass Boost":   [6.5, 5.5, 4.0, 2.0, 0, 0, 0, 0, 0, 0],
    "Bass Cut":     [-6.0, -5.0, -3.5, -1.5, 0, 0, 0, 0, 0, 0],
    "Treble Boost": [0, 0, 0, 0, 0.5, 1.5, 3.0, 5.0, 6.5, 7.0],
    "Vocal":        [-2.0, -1.5, 0, 2.5, 4.0, 4.0, 2.5, 1.0, 0, -1.0],
    "Acoustic":     [3.5, 2.5, 1.5, 0.5, 1.5, 1.0, 2.0, 3.0, 2.5, 1.5],
    "Rock":         [4.5, 3.0, 1.0, -1.0, -1.5, 0.5, 2.5, 4.0, 4.5, 4.0],
    "Pop":          [-1.0, 1.5, 3.0, 3.5, 2.5, 0, -1.0, -1.0, 0, 1.0],
    "Jazz":         [3.0, 2.0, 0.5, 1.5, -1.0, -1.0, 0, 1.0, 2.5, 3.5],
    "Classical":    [3.5, 2.5, 1.0, 0, 0, 0, -1.0, -1.5, -1.5, -2.5],
    "Electronic":   [4.5, 3.5, 0.5, -1.5, -2.0, 1.0, 0.5, 1.5, 4.0, 4.5],
    "Dance":        [5.5, 4.0, 1.5, 0, -1.5, -1.0, 1.0, 2.5, 4.0, 4.5],
    "Hip-Hop":      [7.0, 5.5, 1.5, 0, -1.0, 0.5, 1.5, 2.0, 3.0, 3.5],
    "Loudness":     [5.0, 3.5, 0, -2.0, -3.0, -2.0, 0, 2.0, 4.0, 5.0],
    "Night":        [-3.0, -2.0, 0, 2.0, 3.0, 3.0, 1.5, 0, -1.5, -3.0],
}
for _n, _b in _LEGACY.items():
    PRESETS[_n] = dict(bands=_legacy(_b), bass=0, enh=0.0, margin=1.0, lim=None)
# Back-compat: name -> bands, as before.
EQ_PRESETS = {n: [float(x) for x in p["bands"]] for n, p in PRESETS.items()}


# A cover bigger than this is not a cover, it is a scan of a gatefold, and
# decoding one per row would stall the library grid.
ART_MAX_BYTES = 12 * 1024 * 1024

# Bumped whenever art extraction changes. The library cache is keyed on
# mtime and size, so without this the 1,566 records already sitting in
# library.json with art:"" would keep their empty value forever -- the
# files have not changed, only our ability to read them has.
ART_SCHEMA = 3

# Picture types from the FLAC spec. 3 is the front cover and is what we
# want; the rest are accepted only when nothing better exists, because a
# file whose sole picture is the artist portrait or a media label still
# looks better with that than with an empty square.
_ART_RANK = {3: 0, 4: 1, 0: 2, 18: 3, 6: 4, 5: 5}


def _art_cache_path(token: str, suffix: str) -> Path:
    key = hashlib.sha1(token.encode("utf-8", "replace")).hexdigest()
    return ART_DIR / f"{key}{suffix}"


def _parse_picture(blk: bytes) -> tuple[int, str, bytes] | None:
    """One METADATA_BLOCK_PICTURE into (type, mime, bytes)."""
    try:
        o = 0
        ptype = int.from_bytes(blk[o:o + 4], "big"); o += 4
        mlen = int.from_bytes(blk[o:o + 4], "big"); o += 4
        mime = blk[o:o + mlen].decode("ascii", "replace").lower(); o += mlen
        dlen = int.from_bytes(blk[o:o + 4], "big"); o += 4
        o += dlen
        # width, height, depth, indexed colour count -- all unused here.
        o += 16
        n = int.from_bytes(blk[o:o + 4], "big"); o += 4
        data = blk[o:o + n]
    except (IndexError, ValueError):
        return None
    if not data or len(data) != n:
        return None
    return ptype, mime, data


def _flac_art(path: Path, mtime: int) -> str:
    """Pull the embedded cover out of a FLAC and cache it as a real file.

    This is the fix for the owner's "it was supposed to have album art on
    every song". Measured on the library as it stood: 2,371 tracks, 1,566
    of them with no art at all, and *zero* folders holding a sidecar image
    -- but 120 of 120 sampled art-less files carried an embedded PICTURE
    block. The art was there the whole time. `_meta_from_path` initialised
    art to "" and then never looked, so two thirds of the library drew as
    empty squares. Coverage after: 2,357 of 2,371.

    Streams the metadata blocks only. These files are lossless and run to
    tens of megabytes; `_flac_tags` reads whole files with read_bytes() and
    that is not a pattern to copy across 2,371 of them.

    The cache is keyed on STREAMINFO's MD5 of the *decoded audio*, not on
    the path and mtime. That matters because writing genre tags back into
    the library (see cmd_genre_write) rewrites every file header and moves
    every mtime, and a path+mtime key would throw away all 66 MB of
    extracted covers and re-extract them for files whose audio never
    changed. The audio MD5 is stable across any tag edit, and as a bonus
    two copies of one song share one cached cover instead of two.
    """
    best: tuple[int, str, bytes] | None = None
    token = ""
    try:
        with path.open("rb") as fh:
            if fh.read(4) != b"fLaC":
                return ""
            while True:
                hdr = fh.read(4)
                if len(hdr) < 4:
                    break
                n = int.from_bytes(hdr, "big")
                last = bool(n & 0x80000000)
                typ = (n >> 24) & 0x7F
                size = n & 0xFFFFFF
                if typ == 0 and size >= 34:
                    blk = fh.read(size)
                    md5 = blk[18:34]
                    # An all-zero MD5 means the encoder declined to write
                    # one, which is legal; fall back to path+mtime there.
                    if md5 != b"\x00" * 16:
                        token = md5.hex()
                elif typ == 6 and size <= ART_MAX_BYTES:
                    got = _parse_picture(fh.read(size))
                    if got is not None:
                        rank = _ART_RANK.get(got[0], 9)
                        if best is None or rank < _ART_RANK.get(best[0], 9):
                            best = got
                else:
                    fh.seek(size, 1)
                if last:
                    break
    except OSError:
        return ""
    if best is None:
        return ""
    if not token:
        token = f"{path}:{mtime}"
    suffix = ".png" if "png" in best[1] else ".jpg"
    out = _art_cache_path(token, suffix)
    if out.exists():
        return str(out)
    try:
        ART_DIR.mkdir(parents=True, exist_ok=True)
        # Written then renamed: a half-written cover that Qt then tries to
        # decode shows as a broken image and is cached as one.
        tmp = out.with_name(f"{out.stem}.{os.getpid()}.tmp")
        tmp.write_bytes(best[2])
        tmp.replace(out)
    except OSError:
        return ""
    return str(out)


# ── EMBEDDED METADATA FOR FORMATS THAT ARE NOT FLAC ──────────────────
# The owner: "i want it to be something though so anyone that uses it gets
# the full effects of what we build not just tied to my machine".
#
# That request found a real flaw. This library is 100% FLAC, so a
# FLAC-only reader looked complete here and was not: `_walk_audio` accepts
# eighteen extensions, `_meta_from_path` could read tags from exactly one,
# and MP3 support was ID3v1 -- the last 128 bytes of the file, a format
# effectively dead since 2005 and which has never been able to carry
# cover art at all. Anyone whose library is MP3s or AAC would have
# installed this and seen no titles, no artists, no genres and no art,
# which is the same empty-brown-square bug the owner reported, for a
# larger group of people.
#
# So: ID3v2 (mp3), MP4/iTunes atoms (m4a/mp4/aac/alac), and Vorbis
# comments (ogg/opus). Cover art comes out of all three the same way it
# does out of FLAC, and lands in the same cache.

_TEXT_ENC = {0: "latin-1", 1: "utf-16", 2: "utf-16-be", 3: "utf-8"}


def _id3_text(raw: bytes) -> str:
    if not raw:
        return ""
    enc = _TEXT_ENC.get(raw[0], "latin-1")
    try:
        out = raw[1:].decode(enc, "replace")
    except (LookupError, UnicodeDecodeError):
        out = raw[1:].decode("latin-1", "replace")
    return out.split("\x00")[0].strip()


def _id3v2(path: Path) -> tuple[dict, bytes, str]:
    """ID3v2.2/2.3/2.4 tags and the first APIC picture."""
    tags: dict = {}
    pic = b""
    mime = ""
    try:
        with path.open("rb") as fh:
            head = fh.read(10)
            if len(head) < 10 or head[:3] != b"ID3":
                return tags, pic, mime
            ver = head[3]
            flags = head[5]
            # Syncsafe: seven bits per byte.
            size = 0
            for b in head[6:10]:
                size = (size << 7) | (b & 0x7F)
            body = fh.read(size)
    except OSError:
        return tags, pic, mime
    if flags & 0x40:
        # Extended header; skip it.
        if ver >= 4 and len(body) >= 4:
            ext = 0
            for b in body[0:4]:
                ext = (ext << 7) | (b & 0x7F)
            body = body[ext:]
        elif len(body) >= 4:
            body = body[4 + int.from_bytes(body[0:4], "big"):]

    idlen = 3 if ver == 2 else 4
    o = 0
    names = ({"TT2": "TITLE", "TP1": "ARTIST", "TAL": "ALBUM", "TCO": "GENRE",
              "PIC": "PIC"} if ver == 2 else
             {"TIT2": "TITLE", "TPE1": "ARTIST", "TALB": "ALBUM",
              "TCON": "GENRE", "APIC": "PIC"})
    while o + idlen + (3 if ver == 2 else 4) + (0 if ver == 2 else 2) <= len(body):
        fid = body[o:o + idlen].decode("latin-1", "replace")
        o += idlen
        if ver == 2:
            fsize = int.from_bytes(body[o:o + 3], "big"); o += 3
        else:
            raw = body[o:o + 4]; o += 4
            if ver >= 4:
                fsize = 0
                for b in raw:
                    fsize = (fsize << 7) | (b & 0x7F)
            else:
                fsize = int.from_bytes(raw, "big")
            o += 2  # frame flags
        if not fid.strip("\x00 ") or fsize <= 0 or o + fsize > len(body):
            break
        data = body[o:o + fsize]
        o += fsize
        key = names.get(fid)
        if key == "PIC":
            if not pic:
                pic, mime = _id3_picture(data, ver)
        elif key:
            val = _id3_text(data)
            if val:
                tags[key] = val
    return tags, pic, mime


def _id3_picture(data: bytes, ver: int) -> tuple[bytes, str]:
    try:
        if ver == 2:
            fmt = data[1:4].decode("latin-1", "replace").lower()
            mime = "image/png" if fmt == "png" else "image/jpeg"
            o = 5
        else:
            end = data.index(b"\x00", 1)
            mime = data[1:end].decode("latin-1", "replace").lower()
            o = end + 1 + 1  # mime terminator, then picture type
        enc = data[0]
        # Description, terminated per the text encoding.
        if enc in (1, 2):
            while o + 1 < len(data) and data[o:o + 2] != b"\x00\x00":
                o += 2
            o += 2
        else:
            while o < len(data) and data[o] != 0:
                o += 1
            o += 1
        blob = data[o:]
    except (IndexError, ValueError):
        return b"", ""
    if not blob or len(blob) > ART_MAX_BYTES:
        return b"", ""
    if "png" not in mime and "jpeg" not in mime and "jpg" not in mime:
        mime = "image/jpeg"
    return blob, mime


_MP4_TEXT = {b"\xa9nam": "TITLE", b"\xa9ART": "ARTIST", b"\xa9alb": "ALBUM",
             b"\xa9gen": "GENRE", b"gnre": "GENRE"}


def _mp4_meta(path: Path) -> tuple[dict, bytes, str]:
    """iTunes-style MP4 atoms. Walks the container rather than reading it all."""
    tags: dict = {}
    pic = b""
    mime = ""

    def walk(fh, end: int, depth: int) -> None:
        nonlocal pic, mime
        while fh.tell() + 8 <= end and depth < 8:
            start = fh.tell()
            hdr = fh.read(8)
            if len(hdr) < 8:
                return
            size = int.from_bytes(hdr[0:4], "big")
            name = hdr[4:8]
            if size == 1:
                size = int.from_bytes(fh.read(8), "big")
            if size < 8 or start + size > end:
                return
            if name in (b"moov", b"udta", b"trak", b"mdia", b"minf", b"stbl"):
                walk(fh, start + size, depth + 1)
            elif name == b"meta":
                fh.seek(4, 1)  # version/flags
                walk(fh, start + size, depth + 1)
            elif name == b"ilst":
                walk(fh, start + size, depth + 1)
            elif name in _MP4_TEXT or name == b"covr":
                inner_end = start + size
                while fh.tell() + 8 <= inner_end:
                    dh = fh.read(8)
                    if len(dh) < 8:
                        break
                    dsize = int.from_bytes(dh[0:4], "big")
                    if dsize < 16 or fh.tell() + dsize - 8 > inner_end:
                        break
                    if dh[4:8] != b"data":
                        fh.seek(dsize - 8, 1)
                        continue
                    flag = int.from_bytes(fh.read(4), "big")
                    fh.seek(4, 1)  # reserved
                    payload = fh.read(dsize - 16)
                    if name == b"covr":
                        if not pic and 0 < len(payload) <= ART_MAX_BYTES:
                            pic = payload
                            mime = "image/png" if flag == 14 else "image/jpeg"
                    else:
                        try:
                            tags[_MP4_TEXT[name]] = payload.decode("utf-8", "replace").strip()
                        except (KeyError, UnicodeDecodeError):
                            pass
                fh.seek(inner_end)
            else:
                fh.seek(start + size)
    try:
        size = path.stat().st_size
        with path.open("rb") as fh:
            walk(fh, size, 0)
    except (OSError, ValueError, RecursionError):
        return {}, b"", ""
    return tags, pic, mime


def _vorbis_comment(block: bytes) -> tuple[dict, bytes, str]:
    """A Vorbis comment packet: tags, plus base64 METADATA_BLOCK_PICTURE."""
    tags: dict = {}
    pic = b""
    mime = ""
    try:
        o = 0
        vlen = int.from_bytes(block[o:o + 4], "little"); o += 4 + vlen
        n = int.from_bytes(block[o:o + 4], "little"); o += 4
        for _ in range(n):
            if o + 4 > len(block):
                break
            ln = int.from_bytes(block[o:o + 4], "little"); o += 4
            kv = block[o:o + ln].decode("utf-8", "replace"); o += ln
            k, _, v = kv.partition("=")
            k = k.upper()
            if k == "METADATA_BLOCK_PICTURE":
                if not pic:
                    import base64
                    got = _parse_picture(base64.b64decode(v))
                    if got:
                        _, mime, pic = got
            elif k in ("TITLE", "ARTIST", "ALBUM", "GENRE") and k not in tags:
                tags[k] = v.strip()
    except (IndexError, ValueError):
        pass
    return tags, pic, mime


def _ogg_meta(path: Path) -> tuple[dict, bytes, str]:
    """Vorbis/Opus comments out of the first few Ogg pages."""
    try:
        with path.open("rb") as fh:
            buf = fh.read(512 * 1024)
    except OSError:
        return {}, b"", ""
    for marker, skip in ((b"\x03vorbis", 7), (b"OpusTags", 8)):
        i = buf.find(marker)
        if i >= 0:
            # Ogg segments the packet across pages; for the common case the
            # comment header fits in what we read.
            return _vorbis_comment(buf[i + skip:])
    return {}, b"", ""


def _cache_picture(token: str, data: bytes, mime: str) -> str:
    if not data:
        return ""
    suffix = ".png" if "png" in (mime or "") else ".jpg"
    out = _art_cache_path(token, suffix)
    if out.exists():
        return str(out)
    try:
        ART_DIR.mkdir(parents=True, exist_ok=True)
        tmp = out.with_name(f"{out.stem}.{os.getpid()}.tmp")
        tmp.write_bytes(data)
        tmp.replace(out)
    except OSError:
        return ""
    return str(out)


def _other_meta(path: Path, mtime: int) -> tuple[dict, str]:
    """Tags and cached art path for any non-FLAC format we understand."""
    suf = path.suffix.lower()
    if suf in (".mp3", ".mp2", ".aiff", ".aif"):
        tags, pic, mime = _id3v2(path)
    elif suf in (".m4a", ".mp4", ".aac", ".alac", ".m4b"):
        tags, pic, mime = _mp4_meta(path)
    elif suf in (".ogg", ".oga", ".opus", ".spx"):
        tags, pic, mime = _ogg_meta(path)
    else:
        return {}, ""
    art = _cache_picture(f"{path}:{mtime}", pic, mime) if pic else ""
    return tags, art


# Covers sitting next to the music. None of the owner's 1,866 album folders
# has one today, but imports from other tools routinely do, and checking is
# four stats against a directory we have already walked.
_SIDECAR = ("cover", "folder", "front", "album", "albumart", "Cover", "Folder")
_SIDECAR_EXT = (".jpg", ".jpeg", ".png", ".webp")


def _sidecar_art(folder: Path) -> str:
    for stem in _SIDECAR:
        for ext in _SIDECAR_EXT:
            p = folder / f"{stem}{ext}"
            if p.is_file():
                return str(p)
    return ""


def usable_art(p: str) -> str:
    if not p:
        return ""
    path = Path(p)
    if not path.is_file():
        return ""
    if path.suffix.lower() in {".jpg", ".jpeg", ".png", ".webp", ".gif"}:
        return str(path)
    alias = Path(str(path) + ".jpg")
    if not alias.exists():
        try:
            alias.symlink_to(path.name)
        except OSError:
            return str(path)
    return str(alias)


def _load_cfg() -> dict:
    try:
        cfg = json.loads(CFG.read_text())
    except (OSError, json.JSONDecodeError):
        cfg = {}
    return cfg if isinstance(cfg, dict) else {}


def _save_cfg(cfg: dict) -> None:
    CFG.parent.mkdir(parents=True, exist_ok=True)
    tmp = CFG.with_name(f"{CFG.stem}.{os.getpid()}.tmp")
    tmp.write_text(json.dumps(cfg, indent=2) + "\n")
    tmp.replace(CFG)


def _flac_tags(path: Path) -> dict:
    """Vorbis comments of a FLAC, read from the metadata blocks only.

    The blocks sit at the front of the file and end at the block flagged
    "last", so we stream header by header and seek past the ones we do not
    want (STREAMINFO, PICTURE, SEEKTABLE...) instead of pulling the whole
    lossless file into memory. Same result as the old whole-file parse.
    """
    out: dict = {}
    try:
        with open(path, "rb") as fh:
            if fh.read(4) != b"fLaC":
                return {}
            while True:
                h = fh.read(4)
                if len(h) < 4:
                    break
                hdr = int.from_bytes(h, "big")
                last = bool(hdr & 0x80000000)
                typ = (hdr >> 24) & 0x7F
                size = hdr & 0xFFFFFF
                if typ == 4:
                    block = fh.read(size)
                    if len(block) >= 8:
                        vlen = int.from_bytes(block[0:4], "little")
                        o = 4 + vlen
                        if o + 4 > len(block):
                            break
                        n = int.from_bytes(block[o:o + 4], "little")
                        o += 4
                        for _ in range(n):
                            if o + 4 > len(block):
                                break
                            sl = int.from_bytes(block[o:o + 4], "little")
                            o += 4
                            s = block[o:o + sl].decode("utf-8", "replace")
                            o += sl
                            if "=" in s:
                                k, v = s.split("=", 1)
                                out[k.upper()] = v.strip()
                        break
                else:
                    fh.seek(size, 1)
                if last:
                    break
    except OSError:
        return {}
    return out


def _id3_genre(path: Path) -> str:
    try:
        with open(path, "rb") as fh:
            fh.seek(0, 2)
            if fh.tell() < 128:
                return ""
            fh.seek(-128, 2)
            tail = fh.read(128)
    except OSError:
        return ""
    if len(tail) == 128 and tail[:3] == b"TAG":
        g = tail[127]
        names = (
            "Blues", "Classic Rock", "Country", "Dance", "Disco", "Funk",
            "Grunge", "Hip-Hop", "Jazz", "Metal", "New Age", "Oldies", "Other",
            "Pop", "R&B", "Rap", "Reggae", "Rock", "Techno", "Industrial",
            "Alternative", "Ska", "Death Metal", "Pranks", "Soundtrack",
            "Euro-Techno", "Ambient", "Trip-Hop", "Vocal", "Jazz+Funk",
            "Fusion", "Trance", "Classical", "Instrumental", "Acid", "House",
        )
        if 0 <= g < len(names):
            return names[g]
    return ""


# ── GENRE, derived ───────────────────────────────────────────────────
# The owner: "its also is suppose to put them in categories for what type
# of music per artist as well".
#
# It could not. MEASURED on the library: all 2,371 tracks resolved to the
# single genre "Untagged", because not one file carries a GENRE tag --
# they hold TITLE, ARTIST, ALBUM, DESCRIPTION, ENCODER and nothing else.
# The Genres page was therefore one bucket with everything in it, and no
# amount of UI work on this side would have changed that. The genre has
# to be DERIVED, and there is nothing in the audio that says "this is rap"
# that we can compute cheaply and honestly.
#
# So it comes from MusicBrainz, keyed on the ARTIST, which is also the
# grouping the owner actually asked for. MusicBrainz is open data, the
# lookup needs no key, and the result is cached to disk permanently --
# 1,314 distinct artists here, one pass, then never again.
#
# Deriving per artist rather than per track is also what makes the answer
# STABLE. The owner: "is there a way to make it sure whatever i listen to
# it would know to keep it in the same genre ... because id be using a
# different music app". A per-track guess would drift between runs. An
# artist mapping cannot: the same artist is the same genre every time,
# and `cmd_genre_write` stamps it into the FLAC tags so every other
# player on the machine reads the same answer we do.

# MusicBrainz tags are crowd-sourced and carry a lot that is not a genre.
# Dropping these is the difference between "Hip-Hop" and "english".
_TAG_STOP = {
    "english", "spanish", "french", "german", "american", "usa", "uk",
    "british", "canadian", "australian", "seen live", "favorites",
    "favourites", "top 100", "sxsw", "god", "male vocalists",
    "female vocalists", "singer-songwriter", "producer", "composer",
    "under 2000 listeners", "beautiful", "awesome", "cool", "love",
}

# Ordered: the FIRST match wins, so "pop rap" must meet Hip-Hop before it
# meets Pop, and "alternative r&b" must meet R&B before it meets Rock.
_GENRE_CANON = [
    ("Hip-Hop", ("hip hop", "hip-hop", "rap", "trap", "drill", "grime",
                 "crunk", "boom bap")),
    ("R&B", ("r&b", "rnb", "soul", "funk", "motown", "new jack swing")),
    ("Reggae", ("reggae", "dancehall", "ska", "afrobeat", "reggaeton",
                "soca", "amapiano")),
    ("Country", ("country", "bluegrass", "americana", "honky tonk")),
    ("Electronic", ("electronic", "house", "techno", "edm", "dubstep",
                    "drum and bass", "trance", "dance", "synthpop",
                    "electro", "ambient", "idm", "breakbeat", "garage")),
    ("Metal", ("metal", "hardcore", "thrash")),
    ("Rock", ("rock", "punk", "grunge", "indie", "alternative", "emo")),
    ("Jazz", ("jazz", "blues", "swing", "bebop")),
    ("Latin", ("latin", "salsa", "bachata", "cumbia", "merengue",
               "mariachi", "tejano")),
    ("Classical", ("classical", "orchestral", "opera", "baroque",
                   "romantic", "symphony")),
    ("Folk", ("folk", "acoustic", "bluegrass")),
    ("Gospel", ("gospel", "christian", "worship", "spiritual")),
    ("Pop", ("pop", "k-pop", "j-pop", "boy band", "girl group")),
]


def _canon_genre(weighted: list[tuple[str, int]]) -> str:
    """Crowd tags with vote counts into one canonical genre.

    Weighted rather than first-past-the-post: an artist tagged 'rap' 40
    times and 'pop' twice is not a pop artist, and taking the top raw tag
    alone gets that wrong whenever a stray tag happens to sort first.
    """
    score: dict[str, int] = {}
    for raw, count in weighted:
        name = (raw or "").strip().casefold()
        if not name or name in _TAG_STOP:
            continue
        # Decades and bare years are not genres.
        if name.rstrip("s").isdigit():
            continue
        for canon, needles in _GENRE_CANON:
            if any(nd in name for nd in needles):
                score[canon] = score.get(canon, 0) + max(1, int(count or 1))
                break
    if not score:
        return ""
    return max(score.items(), key=lambda kv: (kv[1], kv[0]))[0]


# Artist fields in the wild are rarely one artist. This library has
# "2 Chainz & Lil Wayne", "1takejay, 1taketeezy, & 1takequan",
# "Ymo G & Trxpskull" -- none of which is a MusicBrainz artist, so a
# literal lookup returns nothing and the whole collaboration lands in
# Untagged. Splitting to the lead credit is what took the first test run
# from 0 of 12 resolved to something usable.
_FEAT_SPLIT = re.compile(
    r"\s*(?:feat\.?|ft\.?|featuring|with|,|&|\+|/|\bx\b|\bvs\.?\b)\s*",
    re.IGNORECASE)


def _primary_artist(name: str) -> str:
    """The lead credit from a possibly-collaborative artist string."""
    head = _FEAT_SPLIT.split(name.strip(), maxsplit=1)[0].strip()
    # Do not let the split eat a name that IS punctuation-heavy, e.g. the
    # artist literally called "X" or "AC/DC".
    if len(head) < 2:
        return name.strip()
    return head


def _mb_artist_genre(name: str, timeout: float = 12.0) -> str:
    """MusicBrainz artist lookup. Returns "" on any failure.

    Tries the full credit first -- some acts really are named with an
    ampersand ("Hall & Oates") and deserve their own answer -- then falls
    back to the lead credit.
    """
    import urllib.parse
    import urllib.request

    def ask(term: str) -> str:
        url = ("https://musicbrainz.org/ws/2/artist?query="
               + urllib.parse.quote(f'artist:"{term}"')
               + "&fmt=json&limit=1")
        req = urllib.request.Request(url, headers={
            # MusicBrainz requires an identifying agent and 403s without one.
            "User-Agent": "NyxusSuxyn-Media/1.0 "
                          "( https://github.com/ikswognereisj-ctrl/Nyxus-Suxyn )",
        })
        data = None
        # One retry. A 503 here is MusicBrainz asking us to slow down, not
        # a statement that the artist is unknown, and treating it as the
        # latter would cache an empty answer forever.
        for attempt in range(2):
            try:
                with urllib.request.urlopen(req, timeout=timeout) as fh:
                    data = json.load(fh)
                break
            except Exception:
                if attempt == 0:
                    time.sleep(2.5)
        if not data:
            return ""
        arts = data.get("artists") or []
        if not arts:
            return ""
        a = arts[0]
        # A weak name match is worse than no answer: it would file the
        # artist under someone else's genre and cache that forever.
        if int(a.get("score") or 0) < 85:
            return ""
        w = [(g.get("name", ""), g.get("count", 1)) for g in (a.get("genres") or [])]
        w += [(t.get("name", ""), t.get("count", 1)) for t in (a.get("tags") or [])]
        return _canon_genre(w)

    got = ask(name)
    if got:
        return got
    lead = _primary_artist(name)
    if lead and lead.casefold() != name.strip().casefold():
        time.sleep(1.2)
        return ask(lead)
    return ""


def _norm_name(s: str) -> str:
    """Compare artist names without punctuation or case getting in the way."""
    return re.sub(r"[^a-z0-9]+", "", (s or "").casefold())


def _itunes_artist_genre(name: str, timeout: float = 10.0) -> str:
    """Second opinion for artists MusicBrainz has never heard of.

    MusicBrainz is an editor-curated encyclopaedia, and it is excellent on
    anything with a physical release and thin on anything that went
    straight to streaming. MEASURED on this library: of the first 20
    artists, MusicBrainz resolved 6. The other 14 were underground rap --
    real artists with real catalogues, just not catalogued there.
    Apple's search endpoint knew nearly all of them, needs no key, and
    returns `primaryGenreName` outright.

    THE TRAP, and why the name check below is not optional: this endpoint
    always answers. Asked for "1Take Production" it confidently returned
    Ava Max, genre Pop. An unverified answer here does not leave a gap in
    the library, it puts a rapper in the Pop bucket and caches it forever.
    So the returned artist name must actually match what we asked for.

    Genre only. Artwork is fetched from the Cover Art Archive instead --
    a genre name is a fact about a recording, an album cover is somebody's
    artwork with its own terms.
    """
    import urllib.parse
    import urllib.request
    url = ("https://itunes.apple.com/search?term=" + urllib.parse.quote(name)
           + "&entity=musicArtist&limit=1")
    req = urllib.request.Request(url, headers={"User-Agent": "NyxusSuxyn-Media/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as fh:
            data = json.load(fh)
    except Exception:
        return ""
    res = data.get("results") or []
    if not res:
        return ""
    got = res[0]
    if _norm_name(got.get("artistName")) != _norm_name(name):
        return ""
    raw = str(got.get("primaryGenreName") or "").strip()
    if not raw:
        return ""
    # "Hip-Hop/Rap", "R&B/Soul", "Modern Dancehall" all fall through the
    # same canon table the MusicBrainz tags use, so both sources land on
    # one vocabulary instead of two.
    return _canon_genre([(raw, 10)])


def _artist_genres() -> dict:
    try:
        d = json.loads(ARTIST_GENRE.read_text())
        return d if isinstance(d, dict) else {}
    except (OSError, json.JSONDecodeError):
        return {}


def _save_artist_genres(d: dict) -> None:
    try:
        CACHE.mkdir(parents=True, exist_ok=True)
        tmp = ARTIST_GENRE.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(d))
        tmp.replace(ARTIST_GENRE)
    except OSError:
        pass


def cmd_genre_fetch() -> None:
    """Fill the artist->genre cache from MusicBrainz. Resumable.

    Paced at one request per 1.2 s because that is MusicBrainz's published
    limit and exceeding it earns a 503 and then a block. 1,314 artists is
    about 26 minutes ONCE; every run after this is a no-op for artists we
    already know, so a new album costs one request, not a rescan.

    Takes an optional cap so the UI can do this in visible chunks instead
    of one silent half-hour.
    """
    limit = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    cfg = _load_cfg()
    lib = _scan_library(cfg)
    known = _artist_genres()
    names: list[str] = []
    seen = set()
    for rec in lib.values():
        a = str((rec or {}).get("artist") or "").strip()
        k = a.casefold()
        if a and k not in seen and k not in known:
            seen.add(k)
            names.append(a)
    names.sort(key=str.casefold)
    todo = names[:limit] if limit > 0 else names
    done = 0
    for i, name in enumerate(todo):
        if i:
            time.sleep(0.45)
        # ORDER MATTERS, and it was the other way round first. Asking
        # MusicBrainz first MEASURED at 8.7 s per artist: it rate-limits to
        # one request a second, 503s under any pressure, and then the retry
        # and the lead-credit retry stack on top -- 1,307 artists would have
        # taken over three hours. Apple answers in well under a second and
        # knew far more of this library than MusicBrainz did (it is current
        # and streaming-first, which is what an underground rap catalogue
        # needs), so it goes first and MusicBrainz becomes the specialist
        # fallback it is actually good at: older and non-streaming catalogue.
        g = _itunes_artist_genre(name)
        lead = _primary_artist(name)
        if not g and lead and lead.casefold() != name.strip().casefold():
            time.sleep(0.45)
            g = _itunes_artist_genre(lead)
        if not g:
            time.sleep(1.2)
            g = _mb_artist_genre(name)
        # Cache the miss too, as "": an artist neither source knows must
        # not be re-asked on every single run forever.
        known[name.casefold()] = g
        if g:
            done += 1
        if (i + 1) % 25 == 0:
            _save_artist_genres(known)
    _save_artist_genres(known)
    json.dump({"ok": True, "asked": len(todo), "resolved": done,
               "remaining": max(0, len(names) - len(todo)),
               "known": len(known)}, sys.stdout)


def cmd_genre_write() -> None:
    """Stamp the derived genre into the FLAC tags themselves.

    The owner's reason, and it is a good one: "id be using a different
    music app". A genre that lives only in our cache is a genre only this
    app can see. Written into the file's VORBIS_COMMENT it belongs to the
    music, and every other player on the machine agrees with us.

    Only ever writes where there is no GENRE already -- a tag the owner or
    anyone else set by hand outranks anything we inferred.
    """
    cfg = _load_cfg()
    lib = _scan_library(cfg)
    known = _artist_genres()
    wrote = 0
    skipped = 0
    failed = 0
    for path, rec in lib.items():
        if not rec or str(rec.get("genre") or "").strip():
            skipped += 1
            continue
        if not path.lower().endswith(".flac"):
            skipped += 1
            continue
        g = known.get(str(rec.get("artist") or "").strip().casefold()) or ""
        if not g:
            skipped += 1
            continue
        try:
            r = subprocess.run(
                ["metaflac", "--remove-tag=GENRE", f"--set-tag=GENRE={g}", path],
                capture_output=True, timeout=30)
            if r.returncode == 0:
                wrote += 1
            else:
                failed += 1
        except (OSError, subprocess.SubprocessError):
            failed += 1
    json.dump({"ok": True, "wrote": wrote, "skipped": skipped,
               "failed": failed}, sys.stdout)


def _genre_of(path: str, rec: dict, cache: dict) -> str:
    tagged = str(rec.get("genre") or "").strip()
    if tagged:
        return tagged
    try:
        st = Path(path).stat()
        mtime = int(st.st_mtime)
    except OSError:
        return "Untagged"
    hit = cache.get(path)
    g = ""
    nofile = False
    if isinstance(hit, dict) and hit.get("mtime") == mtime:
        g = str(hit.get("genre") or "")
        # A remembered "this file carries no genre tag of its own" (keyed on
        # mtime AND size, so any rewrite re-checks it). It only skips the
        # file read; the artist map below is still consulted every time, so
        # the answer cannot go stale when the map grows.
        nofile = bool(hit.get("nofile")) and hit.get("size") == st.st_size
        # "Untagged" is NOT a cached answer, it is the absence of one. The
        # whole library was cached as Untagged before a genre source
        # existed, and returning that here meant the new artist map was
        # never consulted and the Genres page stayed one bucket -- which
        # is exactly what it did on the first run after the map was built.
        if g == "Untagged":
            g = ""
    if not g and not nofile:
        p = Path(path)
        suf = p.suffix.lower()
        if suf == ".flac":
            g = _flac_tags(p).get("GENRE") or ""
        elif suf in {".mp3", ".mp2"}:
            g = _id3_genre(p)
        g = (g or "").strip()
        if not g:
            nofile = True
    if not g:
        # No GENRE in the file. Fall back to what the artist is known for,
        # which is the only honest answer available and is also the
        # grouping the owner asked for.
        amap = cache.get("__artists__")
        if not isinstance(amap, dict):
            amap = _artist_genres()
            cache["__artists__"] = amap
        g = str(amap.get(str(rec.get("artist") or "").strip().casefold()) or "")
    if g:
        cache[path] = {"mtime": mtime, "genre": g}
        return g
    # Not known yet. The ANSWER is not cached (the artist map is still being
    # filled in the background and a miss written now would outlive it), but
    # the fact that the file itself has no tag is, so the next open does not
    # re-read every untagged file just to find that out again.
    if nofile:
        cache[path] = {"mtime": mtime, "size": st.st_size, "nofile": True}
    return "Untagged"


def _track(path: str, rec: dict, genre: str) -> dict:
    return {
        "path": path,
        "title": rec.get("title") or Path(path).stem,
        "artist": rec.get("artist") or "",
        "album": rec.get("album") or "",
        "genre": genre,
        "art": usable_art(rec.get("art") or ""),
        "duration": float(rec.get("duration") or 0),
        "mtime": int(rec.get("mtime") or 0),
        "kept": path.startswith(KEEPS),
    }


def _alpha(t: dict) -> str:
    return (t.get("title") or "").casefold()


def _user_mixes() -> list:
    MIX_DIR.mkdir(parents=True, exist_ok=True)
    out = []
    for p in sorted(MIX_DIR.glob("*.m3u8"), key=lambda q: q.stem.casefold()):
        if p.stem.startswith("Auto · "):
            continue
        paths = []
        try:
            for line in p.read_text(encoding="utf-8").splitlines():
                line = line.strip()
                if line and not line.startswith("#"):
                    paths.append(line)
        except OSError:
            continue
        out.append({"name": p.stem, "auto": False, "count": len(paths),
                    "art": [], "paths": paths})
    return out


def _write_mix(name: str, tracks: list[dict]) -> None:
    MIX_DIR.mkdir(parents=True, exist_ok=True)
    safe = "".join(c if c.isalnum() or c in " ·-_" else "_" for c in name)[:80]
    path = MIX_DIR / f"{safe}.m3u8"
    lines = ["#EXTM3U", f"#PLAYLIST:{name}"]
    for t in tracks:
        lines.append(f"#EXTINF:{int(t.get('duration') or 0)},{t.get('title')}")
        lines.append(t["path"])
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def _mix_art(rows: list[dict], want: int = 4) -> list:
    """Up to `want` distinct covers for a mix tile.

    The owner: "those should have a main art for the mixes too as well".
    A mix is not one album, so one cover would be a lie about what is in
    it; four distinct covers read as a collection at a glance. Distinct is
    the point -- an "Auto - Hip-Hop" mix that happens to open with four
    tracks off one album would otherwise draw as that album.
    """
    seen = []
    for t in rows:
        a = t.get("art") or ""
        if a and a not in seen:
            seen.append(a)
            if len(seen) >= want:
                break
    return seen


def _auto_mixes(tracks: list[dict]) -> list:
    """Built fresh daily, shuffled, and never the same forty songs.

    The owner: "it was supposed to randomize pre mixes as well". It did
    not -- every pack was `sorted(rows, key=_alpha)[:40]`, so "Auto - Kept"
    and every genre mix were the first forty titles alphabetically and
    were byte-identical on every single run. A mix you have already heard
    in that order is a playlist, not a mix.

    Seeded on the DATE rather than left to chance: the shuffle is stable
    for the whole day, so a mix does not reorder itself under you when the
    library rescans mid-song, and it is genuinely different tomorrow.
    """
    import random
    rng = random.Random(time.strftime("%Y-%m-%d") + f":{len(tracks)}")

    def pick(rows: list, n: int) -> list:
        rows = list(rows)
        rng.shuffle(rows)
        return rows[:n]

    by_mtime = sorted(tracks, key=lambda t: t.get("mtime") or 0, reverse=True)
    kept = [t for t in tracks if t.get("kept")]
    packs = [
        # Recently Added stays in time order -- shuffling "recent" destroys
        # the only thing the list is for.
        ("Auto \u00b7 Recently Added", by_mtime[:40]),
        ("Auto \u00b7 Fresh Keeps", pick(kept, 40)),
        ("Auto \u00b7 Surprise Me", pick(tracks, 60)),
    ]
    by_g: dict[str, list] = defaultdict(list)
    by_a: dict[str, list] = defaultdict(list)
    for t in tracks:
        g = t.get("genre") or "Untagged"
        if g != "Untagged":
            by_g[g].append(t)
        a = (t.get("artist") or "").strip()
        if a:
            by_a[a].append(t)
    for g, rows in sorted(by_g.items(), key=lambda kv: kv[0].casefold()):
        if len(rows) >= 4:
            packs.append((f"Auto \u00b7 {g}", pick(rows, 50)))
    # An artist with a real body of work here gets their own mix. Capped so
    # the Mixes page stays a shelf and not a phone book.
    for a, rows in sorted(by_a.items(), key=lambda kv: -len(kv[1]))[:8]:
        if len(rows) >= 8:
            packs.append((f"Auto \u00b7 Best of {a}", pick(rows, 40)))

    out = []
    for name, rows in packs:
        if not rows:
            continue
        _write_mix(name, rows)
        out.append({
            "name": name,
            "auto": True,
            "count": len(rows),
            "art": _mix_art(rows),
            "paths": [t["path"] for t in rows],
        })
    return out


AUDIO_EXT = {
    ".mp3", ".flac", ".ogg", ".oga", ".opus", ".m4a", ".mp4", ".aac", ".wav",
    ".wma", ".aiff", ".aif", ".ape", ".wv", ".mpc", ".alac", ".m4b", ".spx",
}


def _folders(cfg: dict) -> list[Path]:
    raw = cfg.get("folders")
    if isinstance(raw, list) and raw:
        out = [Path(p).expanduser() for p in raw if p]
    else:
        out = [Path.home() / "Music"]
    return [p for p in out if p.is_dir()]


def _walk_audio(folders: list[Path]) -> list[Path]:
    found: list[Path] = []
    for root in folders:
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames[:] = [d for d in dirnames if not d.startswith(".")]
            for name in filenames:
                if os.path.splitext(name)[1].lower() in AUDIO_EXT:
                    found.append(Path(dirpath) / name)
    return found


def _meta_from_path(path: Path, st: os.stat_result) -> dict:
    rec = {
        "mtime": int(st.st_mtime),
        "size": st.st_size,
        "title": path.stem,
        "artist": "",
        "album": "",
        "genre": "",
        "art": "",
        "artv": ART_SCHEMA,
        "duration": 0,
    }
    parts = path.parts
    # …/Artist/Album/Track.flac
    if len(parts) >= 3:
        rec["album"] = parts[-2]
        rec["artist"] = parts[-3]
        if rec["artist"] in ("Music", "NYXUS Keeps"):
            rec["artist"] = ""
    if path.suffix.lower() == ".flac":
        tags = _flac_tags(path)
        rec["art"] = _flac_art(path, rec["mtime"])
    else:
        tags, art = _other_meta(path, rec["mtime"])
        rec["art"] = art
    if tags.get("TITLE"):
        rec["title"] = tags["TITLE"]
    if tags.get("ARTIST"):
        rec["artist"] = tags["ARTIST"]
    if tags.get("ALBUM"):
        rec["album"] = tags["ALBUM"]
    if tags.get("GENRE"):
        rec["genre"] = tags["GENRE"]
    if not rec["art"]:
        rec["art"] = _sidecar_art(path.parent)
    return rec


def _scan_library(cfg: dict) -> dict:
    """Incremental walk of the configured folders into library.json.

    Tape keeps dropping FLACs into NYXUS Keeps; Media used to only *read*
    the cache GTK last wrote, so the count froze while the tape ran.
    """
    lib: dict = {}
    try:
        lib = json.loads(LIB.read_text())
    except (OSError, json.JSONDecodeError):
        lib = {}
    if not isinstance(lib, dict):
        lib = {}
    files = _walk_audio(_folders(cfg))
    dirty = False
    live = {}
    for path in files:
        key = str(path)
        try:
            st = path.stat()
        except OSError:
            continue
        ent = lib.get(key)
        if not (isinstance(ent, dict)
                and ent.get("mtime") == int(st.st_mtime)
                and ent.get("size") == st.st_size
                and ent.get("artv") == ART_SCHEMA):
            ent = _meta_from_path(path, st)
            dirty = True
        live[key] = ent
    if set(live) != set(lib):
        dirty = True
    if dirty:
        LIB.parent.mkdir(parents=True, exist_ok=True)
        tmp = LIB.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(live))
        tmp.replace(LIB)
    return live


def cmd_list() -> None:
    cfg = _load_cfg()
    lib = _scan_library(cfg)
    auto = bool(cfg.get("auto_mixes", True))
    gcache = {}
    try:
        gcache = json.loads(GENRE_CACHE.read_text())
    except (OSError, json.JSONDecodeError):
        gcache = {}
    if not isinstance(gcache, dict):
        gcache = {}

    tracks = []
    for p, rec in lib.items():
        if not rec:
            continue
        g = _genre_of(p, rec, gcache)
        tracks.append(_track(p, rec, g))
    tracks.sort(key=_alpha)
    try:
        CACHE.mkdir(parents=True, exist_ok=True)
        GENRE_CACHE.write_text(json.dumps(
            {k: v for k, v in gcache.items() if not k.startswith("__")}))
    except OSError:
        pass

    albums_map: dict[tuple[str, str], dict] = {}
    genre_map: dict[str, list] = defaultdict(list)
    for t in tracks:
        key = (t["album"] or "Unknown album", t["artist"] or "")
        slot = albums_map.get(key)
        if slot is None:
            albums_map[key] = {
                "title": key[0], "artist": key[1], "art": t["art"],
                "count": 1, "paths": [t["path"]],
            }
        else:
            slot["count"] += 1
            slot["paths"].append(t["path"])
            if not slot["art"] and t["art"]:
                slot["art"] = t["art"]
        genre_map[t["genre"] or "Untagged"].append(t)

    albums = sorted(albums_map.values(), key=lambda a: a["title"].casefold())

    # ── ARTISTS, and the genre each one is filed under ────────────────
    # The owner: "put them in categories for what type of music per artist
    # as well alphabetical order and by artist too". Albums were already
    # grouped; artists never were, so there was no surface that could sort
    # or categorise by artist at all. Genre per artist is the majority
    # genre of their tracks, which is stable and matches how the genre was
    # derived in the first place.
    artist_map: dict[str, dict] = {}
    for t in tracks:
        name = (t.get("artist") or "").strip()
        if not name:
            name = "Unknown artist"
        slot = artist_map.get(name.casefold())
        if slot is None:
            artist_map[name.casefold()] = {
                "name": name, "count": 1, "art": t["art"],
                "genres": {t["genre"]: 1}, "albums": {t["album"]: 1},
                "paths": [t["path"]],
            }
        else:
            slot["count"] += 1
            slot["paths"].append(t["path"])
            if not slot["art"] and t["art"]:
                slot["art"] = t["art"]
            slot["genres"][t["genre"]] = slot["genres"].get(t["genre"], 0) + 1
            slot["albums"][t["album"]] = slot["albums"].get(t["album"], 0) + 1
    artists = []
    for slot in artist_map.values():
        gs = {k: v for k, v in slot["genres"].items() if k and k != "Untagged"}
        primary = max(gs.items(), key=lambda kv: kv[1])[0] if gs else "Untagged"
        artists.append({
            "name": slot["name"],
            "count": slot["count"],
            "art": slot["art"],
            "genre": primary,
            "albumCount": len({a for a in slot["albums"] if a}),
            "paths": slot["paths"],
        })
    artists.sort(key=lambda a: a["name"].casefold())

    # Genre -> the artists inside it, which is the "categories for what
    # type of music per artist" view rather than a flat track dump.
    genre_artists: dict[str, list] = defaultdict(list)
    for a in artists:
        genre_artists[a["genre"]].append(a)
    genres = []
    for name in sorted(genre_map.keys(), key=str.casefold):
        rows = sorted(genre_map[name], key=_alpha)
        gas = sorted(genre_artists.get(name, []),
                     key=lambda a: (-a["count"], a["name"].casefold()))
        genres.append({
            "name": name,
            "count": len(rows),
            "artistCount": len(gas),
            "artists": gas,
            "art": _mix_art(rows),
            "tracks": rows,
        })
    kept = [t for t in tracks if t["kept"]]
    mixes = _user_mixes()
    if auto:
        mixes = _auto_mixes(tracks) + mixes

    json.dump({
        "tracks": tracks,
        "albums": albums,
        "artists": artists,
        "kept": kept,
        "genres": genres,
        "mixes": mixes,
        "albumCount": len(albums_map),
        "trackCount": len(tracks),
        "genreCount": len(genres),
        "artistCount": len(artists),
        "autoMixes": auto,
    }, sys.stdout)


def _clampf(v, lo, hi, dflt=0.0) -> float:
    try:
        return max(lo, min(hi, float(v)))
    except (TypeError, ValueError):
        return dflt


def _eq_plan(enabled: bool, preset: str, bands: list[float], bass: float,
             enh: float, lim=None, margin: float | None = None) -> dict:
    """Everything the audio chain needs, with headroom worked out.

    Chain: equalizer -> bass_enhancer -> limiter. The EQ input gain is
    -(largest positive band, after the Bass control) - margin, so the EQ can
    never push a full-scale sample past 0 dBFS; the limiter's input gain gives
    part of that loudness back (capped at +4 dB on the clean path) and only
    shaves the peaks the enhancer's harmonics add.
    """
    p = PRESETS.get(preset) or {}
    bass = _clampf(bass, 0, 100)
    b = bass / 100.0
    if margin is None:
        margin = float(p.get("margin", 1.0)) if preset in PRESETS else 1.0
    eff = [_clampf(x, -12, 12) for x in bands[:10]]
    while len(eff) < 10:
        eff.append(0.0)
    for i, w in enumerate(BASS_W):
        eff[i] += BASS_MAX_DB * b * w
    flat = bool(p.get("flat")) and bass < 0.5 and all(abs(x) < 0.05 for x in eff)
    peak = max([0.0] + eff)
    headroom = 0.0 if flat else peak + margin
    base_enh = max(0.0, float(enh))
    if base_enh > 0:
        amount = base_enh + (BASS_MAX_ENH - base_enh) * b
    else:
        amount = BASS_MAX_ENH * b
    if lim:
        thr, lgain = float(lim[0]), float(lim[1])
    else:
        thr, lgain = -1.0, round(min(4.0, headroom * 2.0 / 3.0), 2)
    return {
        "enabled": bool(enabled), "flat": flat, "bass": bass,
        "bands": eff, "headroom": round(headroom, 2),
        "eq_gain": round(-headroom, 2) + 0.0,
        "enh_amount": round(amount, 2), "enh_on": amount >= 0.05,
        "lim_thr": thr, "lim_gain": lgain,
    }


def _eq_af(enabled: bool, bands: list[float], plan: dict | None = None) -> str:
    """ffmpeg chain for mpv. Used only when EasyEffects is down.

    Same headroom (volume down by the largest boost) and an alimiter at
    -1 dBFS, so the fallback cannot clip either. The harmonic bass enhancer
    has no ffmpeg twin; the Bass control still works through the bands.
    """
    if not enabled:
        return ""
    if plan is None:
        plan = _eq_plan(True, "Custom", bands, 0, 0)
    if plan["flat"]:
        return ""
    parts = [f"volume={plan['eq_gain']:.2f}dB"]
    for i, gain in enumerate(plan["bands"]):
        if abs(gain) < 0.05:
            continue
        parts.append(f"equalizer=f={EQ_FREQS[i]:g}:t=q:width={EQ_QS[i]:g}:g={gain:.2f}")
    parts.append(f"volume={plan['lim_gain']:.2f}dB")
    lim = 10 ** (plan["lim_thr"] / 20.0)
    parts.append(f"alimiter=limit={lim:.4f}:attack=5:release=60:level=0")
    return "lavfi=[" + ",".join(parts) + "]"


def _apply_eq_to_mpv(enabled: bool, bands: list[float], plan: dict | None = None) -> bool:
    return _mpv_cmd(["set_property", "af", _eq_af(enabled, bands, plan)])


def _eq_state() -> dict:
    """Saved EQ state, tolerant of the old media.json (bands only)."""
    cfg = _load_cfg()
    name = str(cfg.get("eq_preset") or DEFAULT_PRESET)
    p = PRESETS.get(name)
    bands = cfg.get("eq_bands")
    if not isinstance(bands, list) or len(bands) != 10:
        bands = list((p or PRESETS[DEFAULT_PRESET])["bands"])
    bands = [float(x) for x in bands]
    enh = cfg.get("eq_enh")
    if enh is None:
        enh = p["enh"] if p else 0.0
    bass = cfg.get("eq_bass")
    if bass is None:
        bass = p["bass"] if p else 0
    lim = cfg.get("eq_lim")
    if not (isinstance(lim, list) and len(lim) == 2):
        lim = p["lim"] if p else None
    return {
        "enabled": bool(cfg.get("eq_enabled", True)),
        "preset": name, "bands": bands,
        "bass": _clampf(bass, 0, 100), "enh": _clampf(enh, 0, 8),
        "lim": lim,
    }


def _plan_for(st: dict) -> dict:
    return _eq_plan(st["enabled"], st["preset"], st["bands"], st["bass"],
                    st["enh"], st["lim"],
                    None if st["preset"] in PRESETS else 1.0)


def _eq_from_cfg() -> tuple[bool, list[float]]:
    st = _eq_state()
    return st["enabled"], st["bands"]


def _ee_talk(lines: list[str], want_reply: bool = False) -> str | None:
    """Talk to the already-running Easy Effects 8 local server.

    Never spawn `easyeffects`: a second Qt instance SIGSEGVs on teardown
    (coredump 2026-09-10 / 2026-09-12) and nyxus-crashd fires notify-send.
    """
    if not EE_SOCK.exists():
        return None
    blob = "".join(x if x.endswith("\n") else x + "\n" for x in lines).encode()
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(1.0)
    try:
        s.connect(str(EE_SOCK))
        s.sendall(blob)
        if not want_reply:
            return ""
        data = b""
        while True:
            chunk = s.recv(4096)
            if not chunk:
                break
            data += chunk
            if b"\n" in data:
                break
        return data.decode("utf-8", "replace").strip()
    except OSError:
        return None
    finally:
        try:
            s.close()
        except OSError:
            pass


def _ee_chain_ok() -> bool | None:
    """True if the loaded chain is ours (equalizer + enhancer + limiter)."""
    for plug in ("equalizer", "bass_enhancer", "limiter"):
        r = _ee_talk([f"get_property:output:{plug}:0:bypass"], want_reply=True)
        if r is None:
            return None
        if r.startswith("error_"):
            return False
    return True


def _ee_push(plan: dict) -> bool:
    """Set every parameter of our three plugins on the running service.

    Easy Effects 8.3.2 (checked on both machines, 2026-11-21) loads only the
    equalizer block of a preset sent through load_preset: the limiter and
    bass_enhancer blocks are ignored and those plugins sit at their
    defaults (limiter threshold 0 with auto gain-boost = peaks at 0 dBFS,
    enhancer amount 0). set_property does work, so the values are pushed
    explicitly after every load.
    """
    on = plan["enabled"] and not plan["flat"]
    p = "set_property:output:"
    cmds = [
        f"{p}equalizer:0:bypass:{'false' if on else 'true'}",
        f"{p}equalizer:0:inputGain:{plan['eq_gain'] if on else 0.0:.3f}",
    ]
    for i in range(10):
        g = plan["bands"][i] if on else 0.0
        cmds += [
            f"{p}equalizer:0:left:band{i}Frequency:{EQ_FREQS[i]:g}",
            f"{p}equalizer:0:left:band{i}Q:{EQ_QS[i]:g}",
            f"{p}equalizer:0:left:band{i}Gain:{g:.3f}",
        ]
    cmds += [
        f"{p}bass_enhancer:0:amount:{plan['enh_amount']:.3f}",
        f"{p}bass_enhancer:0:harmonics:8",
        f"{p}bass_enhancer:0:scope:100",
        f"{p}bass_enhancer:0:floor:20",
        f"{p}bass_enhancer:0:floorActive:true",
        f"{p}bass_enhancer:0:blend:0",
        f"{p}bass_enhancer:0:bypass:{'false' if (on and plan['enh_on']) else 'true'}",
        f"{p}limiter:0:gainBoost:false",
        f"{p}limiter:0:threshold:{plan['lim_thr']:.3f}",
        f"{p}limiter:0:inputGain:{plan['lim_gain']:.3f}",
        f"{p}limiter:0:attack:5",
        f"{p}limiter:0:release:{LIM_RELEASE:g}",
        f"{p}limiter:0:lookahead:5",
        f"{p}limiter:0:bypass:{'false' if on else 'true'}",
    ]
    if _ee_talk(cmds) is None:
        return False
    chk = _ee_talk(["get_property:output:limiter:0:threshold"], want_reply=True)
    try:
        return abs(float(chk) - plan["lim_thr"]) < 0.01
    except (TypeError, ValueError):
        return False


def _apply_eq_to_easyeffects(enabled: bool, bands: list[float],
                             plan: dict | None = None, reload: bool = False) -> bool:
    """Make the running EasyEffects play our chain: equalizer, bass_enhancer,
    limiter. The preset file is loaded by name (no GUI, no -l, no second
    process), then every parameter is written as a live property.
    """
    if _ee_chain_ok() is None:
        return False
    # Always (re)load by name: a property read cannot tell a live plugin
    # from a stale database entry, and loading is idempotent. It also makes
    # sure the chain is ours if someone loaded another preset meanwhile.
    _ee_talk([f"load_preset:output:{EE_PRESET}"])
    time.sleep(0.35)
    if not _ee_chain_ok():
        return False
    if plan is None:
        plan = _eq_plan(enabled, "Custom", bands, 0, 0)
    return _ee_push(plan)


def _apply_eq(enabled: bool, bands: list[float], plan: dict | None = None) -> bool:
    """EasyEffects socket first (system output). mpv lavfi only if EE is down."""
    if _apply_eq_to_easyeffects(enabled, bands, plan, reload=True):
        if SOCK.exists():
            _apply_eq_to_mpv(False, bands)
        return True
    return _apply_eq_to_mpv(enabled, bands, plan)


def _mpv_cmd(cmd: list) -> bool:
    try:
        s = socket.socket(socket.AF_UNIX)
        s.settimeout(0.5)
        s.connect(str(SOCK))
        s.sendall((json.dumps({"command": cmd}) + "\n").encode())
        s.close()
        return True
    except OSError:
        return False


def _kill_stale_players() -> None:
    """Stop every mpv bound to our IPC socket. Unlinking the socket does not
    kill them — that is how a pile of headless players kept audio going with
    no window (owner, third time)."""
    marker = str(SOCK)
    me = os.getpid()
    for ent in os.listdir("/proc"):
        if not ent.isdigit():
            continue
        pid = int(ent)
        if pid == me:
            continue
        try:
            raw = Path(f"/proc/{pid}/cmdline").read_bytes()
        except OSError:
            continue
        cmd = raw.replace(b"\0", b" ").decode("utf-8", "replace")
        if "mpv" in cmd and marker in cmd:
            try:
                os.kill(pid, 15)
            except OSError:
                pass
    try:
        SOCK.unlink()
    except OSError:
        pass


def cmd_care() -> None:
    try:
        lib = json.loads(LIB.read_text())
    except (OSError, json.JSONDecodeError):
        lib = {}
    recs = lib.get("tracks") or lib.get("songs") or []
    if not isinstance(recs, list):
        recs = []
    missing = []
    seen: dict[str, list] = defaultdict(list)
    kept = 0
    for rec in recs:
        if not isinstance(rec, dict):
            continue
        path = str(rec.get("path") or "")
        title = str(rec.get("title") or Path(path).stem)
        artist = str(rec.get("artist") or "")
        if rec.get("kept") or path.startswith(KEEPS):
            kept += 1
        if path and not Path(path).is_file():
            missing.append({"title": title, "artist": artist, "path": path})
        key = f"{artist.lower().strip()}|{title.lower().strip()}"
        if artist or title:
            seen[key].append({"title": title, "artist": artist, "path": path})
    dups = [v for v in seen.values() if len(v) > 1]
    json.dump({
        "total": len(recs),
        "kept": kept,
        "missing": missing[:40],
        "missingCount": len(missing),
        "dupGroups": len(dups),
        "dups": [{"title": g[0]["title"], "artist": g[0]["artist"], "n": len(g)}
                 for g in dups[:30]],
    }, sys.stdout)


def cmd_play() -> None:
    raw = sys.argv[2] if len(sys.argv) > 2 else sys.stdin.read()
    req = json.loads(raw)
    paths = [str(p) for p in (req.get("paths") or []) if p]
    start = int(req.get("start") or 0)
    if not paths:
        json.dump({"ok": False, "error": "nothing to play"}, sys.stdout)
        return
    start = max(0, min(start, len(paths) - 1))
    if req.get("shuffle") and len(paths) > 1:
        import random
        head = paths[start]
        rest = paths[:start] + paths[start + 1 :]
        random.shuffle(rest)
        paths = [head] + rest
        start = 0
    CACHE.mkdir(parents=True, exist_ok=True)
    lines = ["#EXTM3U"]
    lines.extend(paths)
    PLAYLIST.write_text("\n".join(lines) + "\n")
    # Reuse the live player if it still answers. NEVER unlink the socket
    # first: that makes IPC fail, starts a second mpv, and the old one
    # keeps playing with no window.
    st = _eq_state()
    plan = _plan_for(st)
    enabled, bands = st["enabled"], st["bands"]
    try:
        _write_easyeffects(st)
    except OSError:
        pass
    ee_live = _apply_eq_to_easyeffects(enabled, bands, plan)
    af = "" if ee_live else _eq_af(enabled, bands, plan)
    if _mpv_cmd(["loadlist", str(PLAYLIST), "replace"]):
        _mpv_cmd(["playlist-play-index", start])
        if not ee_live:
            _apply_eq_to_mpv(enabled, bands, plan)
        json.dump({"ok": True, "n": len(paths), "via": "ipc"}, sys.stdout)
        return
    _kill_stale_players()
    argv = [
        "mpv", "--no-video", "--force-window=no",
        "--idle=yes", "--keep-open=no",
        f"--input-ipc-server={SOCK}",
        f"--playlist-start={start}",
        "--title=Media",
        str(PLAYLIST),
    ]
    if af:
        argv.insert(-1, f"--af={af}")
    for mpris in (Path("/usr/lib/mpv/scripts/mpris.so"),
                  Path.home() / ".config/mpv/scripts/mpris.so"):
        if mpris.is_file():
            argv[1:1] = [f"--script={mpris}"]
            break
    if os.environ.get("NYXUS_MEDIA_AO"):          # tests: "null" so nothing is ever played out loud
        argv.insert(1, "--ao=" + os.environ["NYXUS_MEDIA_AO"])
    subprocess.Popen(
        argv,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
        env=os.environ.copy(),
    )
    json.dump({"ok": True, "n": len(paths), "via": "mpv"}, sys.stdout)


def cmd_stop() -> None:
    _mpv_cmd(["stop"])
    _kill_stale_players()
    json.dump({"ok": True}, sys.stdout)


def cmd_auto(on: bool) -> None:
    cfg = _load_cfg()
    cfg["auto_mixes"] = bool(on)
    _save_cfg(cfg)
    if not on:
        for p in MIX_DIR.glob("Auto · *.m3u8"):
            try:
                p.unlink()
            except OSError:
                pass
    json.dump({"ok": True, "autoMixes": bool(on)}, sys.stdout)


def _eq_reply(st: dict, plan: dict) -> dict:
    return {
        "enabled": st["enabled"], "preset": st["preset"],
        "bands": st["bands"], "bass": st["bass"], "enh": st["enh"],
        "headroom": plan["headroom"], "limiterGain": plan["lim_gain"],
        "protected": True,
        "freqs": EQ_FREQS,
        "labels": [(f"{f/1000:g}k" if f >= 1000 else f"{f:g}") for f in EQ_FREQS],
        "presets": list(EQ_PRESETS.keys()),
        "presetBass": {n: p["bass"] for n, p in PRESETS.items()},
    }


def cmd_eq_get() -> None:
    cfg = _load_cfg()
    st = _eq_state()
    on_player = _mpv_cmd(["get_property", "pause"])
    out = _eq_reply(st, _plan_for(st))
    out["applied"] = on_player or "eq_bands" in cfg or "eq_preset" in cfg
    out["onPlayer"] = on_player
    json.dump(out, sys.stdout)


def _ee_band(i: int, gain: float, enabled: bool) -> dict:
    # Bell bands, left block only, split-channels false: the shape proven
    # fine on Easy Effects 8.3.2 (8.2 crashed on shelves / a `right` block).
    return {
        "type": "Bell",
        "mode": "RLC (BT)",
        "slope": "x1",
        "solo": False,
        "mute": False,
        "gain": float(gain) if enabled else 0.0,
        "frequency": int(EQ_FREQS[i]),
        "q": EQ_QS[i],
    }


def _ee_preset(plan: dict) -> dict:
    on = plan["enabled"] and not plan["flat"]
    left = {f"band{i}": _ee_band(i, round(plan["bands"][i], 3), on) for i in range(10)}
    eq = {
        "input-gain": plan["eq_gain"] if on else 0.0,
        "output-gain": 0.0,
        "mode": "IIR",
        "num-bands": 10,
        "split-channels": False,
        "balance": 0.0,
        "pitch-left": 0.0,
        "pitch-right": 0.0,
        "bypass": not on,
        "left": left,
    }
    enh = {
        "amount": plan["enh_amount"],
        "blend": 0.0,
        "bypass": not (on and plan["enh_on"]),
        "floor": 20.0,
        "floor-active": True,
        "harmonics": 8.0,
        "input-gain": 0.0,
        "listen": False,
        "output-gain": 0.0,
        "scope": 100.0,
    }
    lim = {
        "alr": False, "alr-attack": 5.0, "alr-knee": 0.0, "alr-release": 50.0,
        "attack": 5.0,
        "bypass": not on,
        "dithering": "None",
        "external-sidechain": False,
        "gain-boost": False,  # True makes the limiter output peak at 0 dBFS (lsp auto-boost)
        "input-gain": plan["lim_gain"],
        "lookahead": 5.0,
        "mode": "Herm Thin",
        "output-gain": 0.0,
        "oversampling": "None",
        "release": LIM_RELEASE,
        "sidechain-preamp": 0.0,
        "stereo-link": 100.0,
        "threshold": plan["lim_thr"],
    }
    return {
        "output": {
            "blocklist": [],
            "plugins_order": ["equalizer#0", "bass_enhancer#0", "limiter#0"],
            "equalizer#0": eq,
            "bass_enhancer#0": enh,
            "limiter#0": lim,
        }
    }


def _write_easyeffects(st: dict) -> dict:
    plan = _plan_for(st)
    blob = json.dumps(_ee_preset(plan), indent=2)
    for d in EE_DIRS:
        d.mkdir(parents=True, exist_ok=True)
        (d / f"{EE_PRESET}.json").write_text(blob)
    return plan


def cmd_eq_set() -> None:
    raw = sys.argv[2] if len(sys.argv) > 2 else sys.stdin.read()
    try:
        req = json.loads(raw)
    except json.JSONDecodeError as e:
        json.dump({"ok": False, "applied": False, "error": str(e)}, sys.stdout)
        return
    enabled = bool(req.get("enabled", True))
    preset = str(req.get("preset") or "Custom")
    bands = [float(x) for x in (req.get("bands") or EQ_PRESETS["Flat"])]
    if len(bands) != 10:
        bands = list(EQ_PRESETS.get(preset, EQ_PRESETS["Flat"]))
    apply_preset = bool(req.get("applyPreset")) and preset in PRESETS
    applied = False
    err = ""
    lock_fh = None
    st: dict = {}
    plan: dict = {}
    try:
        CACHE.mkdir(parents=True, exist_ok=True)
        lock_fh = open(EQ_LOCK, "a")
        fcntl.flock(lock_fh.fileno(), fcntl.LOCK_EX)
        cfg = _load_cfg()
        old = _eq_state()
        if apply_preset:
            p = PRESETS[preset]
            bands = [float(x) for x in p["bands"]]
            bass, enh, lim = p["bass"], p["enh"], p["lim"]
            if preset != "Flat":
                enabled = True
        else:
            bass = req["bass"] if req.get("bass") is not None else old["bass"]
            enh, lim = old["enh"], old["lim"]
        st = {"enabled": enabled, "preset": preset, "bands": bands,
              "bass": _clampf(bass, 0, 100), "enh": enh, "lim": lim}
        cfg["eq_enabled"] = enabled
        cfg["eq_preset"] = preset
        cfg["eq_bands"] = bands
        cfg["eq_bass"] = st["bass"]
        cfg["eq_enh"] = enh
        cfg["eq_lim"] = list(lim) if lim else None
        _save_cfg(cfg)
        try:
            plan = _write_easyeffects(st)
        except OSError:
            plan = _plan_for(st)
        applied = _apply_eq(enabled, bands, plan)
    except Exception as e:
        err = str(e)
        applied = False
    finally:
        if lock_fh is not None:
            try:
                fcntl.flock(lock_fh.fileno(), fcntl.LOCK_UN)
            except OSError:
                pass
            try:
                lock_fh.close()
            except OSError:
                pass
    if not st:
        st = _eq_state()
    if not plan:
        plan = _plan_for(st)
    out = _eq_reply(st, plan)
    out.update({"ok": True, "applied": applied, "applyPreset": bool(req.get("applyPreset")),
                "error": err})
    json.dump(out, sys.stdout)


def cmd_genre_stat() -> None:
    """How far the genre derivation has got. Drives the UI's progress line."""
    cfg = _load_cfg()
    lib = _scan_library(cfg)
    known = _artist_genres()
    arts = set()
    for rec in lib.values():
        a = str((rec or {}).get("artist") or "").strip().casefold()
        if a:
            arts.add(a)
    resolved = sum(1 for a in arts if known.get(a))
    asked = sum(1 for a in arts if a in known)
    json.dump({"artists": len(arts), "asked": asked, "resolved": resolved,
               "pending": len(arts) - asked}, sys.stdout)


# ── direct player control over mpv's own socket (fix-apps) ────────────────
# The window used to drive playback only through MPRIS, which needs
# /usr/lib/mpv/scripts/mpris.so (not installed here), so the buttons, the
# progress bar and the media keys could not see the player. mpv's IPC socket is
# always there for the player this app starts, so transport, seek and volume go
# straight to it. The EasyEffects / EQ chain is not touched by any of this.
AUDIO_EXT = {".mp3", ".flac", ".wav", ".ogg", ".oga", ".opus", ".m4a", ".aac", ".wma", ".aiff", ".aif", ".ape", ".alac", ".mka", ".wv"}
VOL_MAX = 100          # never above 100: the Deep Bass chain keeps its headroom


def _mpv_ask(cmds: list[list]) -> dict | None:
    """Send several commands on one connection, return {index: data} or None if no player."""
    try:
        s = socket.socket(socket.AF_UNIX)
        s.settimeout(0.8)
        s.connect(str(SOCK))
    except OSError:
        return None
    out: dict = {}
    try:
        for i, c in enumerate(cmds):
            s.sendall((json.dumps({"command": c, "request_id": i + 1}) + "\n").encode())
        buf = b""
        t0 = time.time()
        while len(out) < len(cmds) and time.time() - t0 < 1.0:
            try:
                chunk = s.recv(65536)
            except OSError:
                break
            if not chunk:
                break
            buf += chunk
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                try:
                    m = json.loads(line)
                except ValueError:
                    continue
                rid = m.get("request_id")
                if isinstance(rid, int) and 1 <= rid <= len(cmds):
                    out[rid - 1] = m.get("data") if m.get("error") == "success" else None
    finally:
        s.close()
    return out


def cmd_status() -> None:
    props = ["pause", "time-pos", "duration", "volume", "mute", "playlist-pos", "playlist-count",
             "loop-playlist", "loop-file", "media-title", "metadata", "path", "idle-active", "playlist"]
    r = _mpv_ask([["get_property", p] for p in props])
    if r is None:
        json.dump({"alive": False}, sys.stdout)
        return
    g = lambda i: r.get(i)
    md = g(10) if isinstance(g(10), dict) else {}
    lp, lf = g(7), g(8)
    loop = "one" if lf in (True, "inf", "yes") else ("all" if lp in ("inf", "yes", True) else "off")
    json.dump({
        "alive": True, "paused": g(0) is True, "pos": g(1) or 0, "dur": g(2) or 0,
        "volume": g(3) if g(3) is not None else 100, "mute": g(4) is True,
        "index": g(5) if g(5) is not None else -1, "count": g(6) or 0, "loop": loop,
        "title": g(9) or "", "artist": md.get("artist") or md.get("ARTIST") or "",
        "path": g(11) or "", "idle": g(12) is True,
        "playlist": [str(e.get("filename") or "") for e in (g(13) or [])[:800] if isinstance(e, dict)],
    }, sys.stdout)


def cmd_ctl() -> None:
    """ctl <op> [arg...]: toggle play pause next prev seek-abs S seek-rel S volume N mute
    shuffle on|off loop off|one|all play-index N remove-index N append PATH..."""
    a = sys.argv[2:]
    if not a:
        json.dump({"ok": False, "error": "no command"}, sys.stdout)
        return
    op, rest = a[0], a[1:]
    cmds: list[list] = []
    try:
        if op == "toggle":
            cmds = [["cycle", "pause"]]
        elif op == "play":
            cmds = [["set_property", "pause", False]]
        elif op == "pause":
            cmds = [["set_property", "pause", True]]
        elif op == "next":
            cmds = [["playlist-next", "weak"]]
        elif op == "prev":
            cmds = [["playlist-prev", "weak"]]
        elif op == "seek-abs":
            cmds = [["seek", max(0.0, float(rest[0])), "absolute"]]
        elif op == "seek-rel":
            cmds = [["seek", float(rest[0]), "relative"]]
        elif op == "volume":
            cmds = [["set_property", "volume", max(0, min(VOL_MAX, int(round(float(rest[0])))))]]
        elif op == "mute":
            cmds = [["cycle", "mute"]]
        elif op == "shuffle":
            cmds = [["playlist-shuffle"]] if (rest[:1] == ["on"]) else [["playlist-unshuffle"]]
        elif op == "loop":
            m = rest[0] if rest else "off"
            cmds = [["set_property", "loop-file", "inf" if m == "one" else "no"],
                    ["set_property", "loop-playlist", "inf" if m == "all" else "no"]]
        elif op == "play-index":
            cmds = [["playlist-play-index", int(rest[0])]]
        elif op == "remove-index":
            cmds = [["playlist-remove", int(rest[0])]]       # takes it off the QUEUE only; the file is never touched
        elif op == "append":
            files = [x for x in rest if Path(x).is_file()]
            if not files:
                json.dump({"ok": False, "error": "no playable files"}, sys.stdout)
                return
            cmds = [["loadfile", f, "append-play"] for f in files]
    except (IndexError, ValueError):
        json.dump({"ok": False, "error": "bad argument"}, sys.stdout)
        return
    if not cmds:
        json.dump({"ok": False, "error": "unknown command"}, sys.stdout)
        return
    r = _mpv_ask(cmds)
    if r is None:
        json.dump({"ok": False, "error": "Nothing is playing yet. Start a song first."}, sys.stdout)
    else:
        json.dump({"ok": True}, sys.stdout)


def cmd_scan() -> None:
    """scan PATH...: audio files under the given files/folders, sorted, de-duplicated."""
    out: list[str] = []
    seen = set()
    for raw in sys.argv[2:]:
        p = Path(os.path.expanduser(raw))
        if p.is_file():
            cand = [p]
        elif p.is_dir():
            cand = sorted(q for q in p.rglob("*") if q.is_file())
        else:
            cand = []
        for q in cand:
            if q.suffix.lower() in AUDIO_EXT and str(q) not in seen:
                seen.add(str(q))
                out.append(str(q))
    json.dump({"ok": True, "files": out[:5000], "truncated": len(out) > 5000}, sys.stdout)


def cmd_pick() -> None:
    """pick files|folder: a file chooser (zenity). Returns the chosen paths."""
    kind = sys.argv[2] if len(sys.argv) > 2 else "files"
    start = str(Path.home() / "Music") + "/"
    if kind == "folder":
        cmd = ["zenity", "--file-selection", "--directory", "--title=Add a music folder", "--filename=" + start]
    else:
        cmd = ["zenity", "--file-selection", "--multiple", "--separator=\n", "--title=Add music files",
               "--filename=" + start, "--file-filter=Music | *.mp3 *.flac *.wav *.ogg *.opus *.m4a *.aac *.wma *.aiff *.ape *.mka"]
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=600)
    except (OSError, subprocess.TimeoutExpired) as e:
        json.dump({"ok": False, "error": "The file chooser could not open: %s" % e}, sys.stdout)
        return
    paths = [x for x in r.stdout.split("\n") if x.strip()]
    json.dump({"ok": True, "paths": paths, "cancelled": not paths}, sys.stdout)


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "list"
    if op == "eq-get":
        cmd_eq_get()
    elif op == "eq-set":
        cmd_eq_set()
    elif op == "play":
        cmd_play()
    elif op == "stop":
        cmd_stop()
    elif op == "status":
        cmd_status()
    elif op == "ctl":
        cmd_ctl()
    elif op == "scan":
        cmd_scan()
    elif op == "pick":
        cmd_pick()
    elif op == "care":
        cmd_care()
    elif op == "auto":
        cmd_auto(sys.argv[2] != "off" if len(sys.argv) > 2 else True)
    elif op == "genre-fetch":
        cmd_genre_fetch()
    elif op == "genre-write":
        cmd_genre_write()
    elif op == "genre-stat":
        cmd_genre_stat()
    else:
        cmd_list()
