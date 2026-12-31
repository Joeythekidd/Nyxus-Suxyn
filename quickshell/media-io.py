#!/usr/bin/env python3
"""Library, mixes, play, and EasyEffects EQ for Media.qml."""
from __future__ import annotations

import fcntl
import hashlib
import copy
import json
import os
import re
import socket
import stat
import subprocess
import time
import sys
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nyxus_safe as _safe  # noqa: E402  (a file that can not be read is never written over)
from nyxus_safe import log_exc  # noqa: E402

LIB = Path.home() / ".local/share/nyxus/media/library.json"
CFG = Path.home() / ".config/nyxus/media.json"
AWAY = LIB.with_name("library-away.json")
FIRST_READ = LIB.with_name("library-first")     # there while the library is read for the first time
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

# Band layout is the owner's approved "Deep Bass" layout: 31/50/80/125 Hz carry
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


def _id3v2_blob(data: bytes) -> tuple[dict, bytes, str]:
    """Parse an ID3v2.2/2.3/2.4 tag block (starting with b'ID3') into (tags, pic, mime)."""
    tags: dict = {}
    pic = b""
    mime = ""
    if len(data) < 10 or data[:3] != b"ID3":
        return tags, pic, mime
    ver = data[3]
    if ver not in (2, 3, 4):
        return tags, pic, mime
    flags = data[5]
    # Syncsafe: seven bits per byte.
    size = 0
    for b in data[6:10]:
        size = (size << 7) | (b & 0x7F)
    body = data[10:10 + size]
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
    # Track / disc / year / album artist / length (app/media 2026-11-30): the
    # album page orders by disc and track, and the year sorts the shelf.
    names = ({"TT2": "TITLE", "TP1": "ARTIST", "TAL": "ALBUM", "TCO": "GENRE",
              "TRK": "TRACKNUMBER", "TPA": "DISCNUMBER", "TYE": "DATE",
              "TP2": "ALBUMARTIST", "TLE": "TLEN", "PIC": "PIC"} if ver == 2 else
             {"TIT2": "TITLE", "TPE1": "ARTIST", "TALB": "ALBUM",
              "TCON": "GENRE", "TRCK": "TRACKNUMBER", "TPOS": "DISCNUMBER",
              "TDRC": "DATE", "TYER": "DATE", "TPE2": "ALBUMARTIST",
              "TLEN": "TLEN", "APIC": "PIC"})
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
        frame = body[o:o + fsize]
        o += fsize
        key = names.get(fid)
        if key == "PIC":
            if not pic:
                pic, mime = _id3_picture(frame, ver)
        elif key:
            val = _id3_text(frame)
            if val:
                tags[key] = val
    return tags, pic, mime


def _id3v2(path: Path) -> tuple[dict, bytes, str]:
    """ID3v2.2/2.3/2.4 tags and the first APIC picture."""
    try:
        with path.open("rb") as fh:
            head = fh.read(10)
            if len(head) < 10 or head[:3] != b"ID3":
                return {}, b"", ""
            size = 0
            for b in head[6:10]:
                size = (size << 7) | (b & 0x7F)
            body = fh.read(min(size, ART_MAX_BYTES + 2 * 1024 * 1024))
    except OSError:
        return {}, b"", ""
    return _id3v2_blob(head + body)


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
             b"\xa9gen": "GENRE", b"gnre": "GENRE", b"\xa9day": "DATE",
             b"aART": "ALBUMARTIST", b"trkn": "TRACKNUMBER", b"disk": "DISCNUMBER"}
# trkn / disk are binary (pad16, number16, total16), not text.
_MP4_PAIR = (b"trkn", b"disk")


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
                    elif name in _MP4_PAIR:
                        if len(payload) >= 4:
                            num = int.from_bytes(payload[2:4], "big")
                            if num > 0:
                                tags[_MP4_TEXT[name]] = str(num)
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


_VORBIS_KEEP = ("TITLE", "ARTIST", "ALBUM", "GENRE", "TRACKNUMBER", "DISCNUMBER",
                "DATE", "YEAR", "ALBUMARTIST", "ALBUM ARTIST")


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
            elif k in _VORBIS_KEEP and k not in tags:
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


_WAV_INFO = {
    b"INAM": "TITLE",
    b"IART": "ARTIST",
    b"IPRD": "ALBUM",
    b"IGNR": "GENRE",
    b"ICRD": "DATE",
    b"ITRK": "TRACKNUMBER",
    b"TRCK": "TRACKNUMBER",
    b"IPRT": "TRACKNUMBER",
    b"TPE2": "ALBUMARTIST",
}
_WAV_MAX_INFO = 2 * 1024 * 1024
_WAV_MAX_CHUNKS = 4096


def _riff_text(raw: bytes) -> str:
    raw = raw.split(b"\x00", 1)[0]
    try:
        return raw.decode("utf-8").strip()
    except UnicodeDecodeError:
        return raw.decode("latin-1").strip()


def _wav_meta(path: Path) -> tuple[dict, bytes, str]:
    """RIFF/WAV metadata: LIST/INFO subchunks, embedded id3/ID3 chunk, and fmt/data duration."""
    info_tags: dict = {}
    id3_tags: dict = {}
    pic = b""
    mime = ""
    rate = ch = bits = byte_rate = data_size = 0
    try:
        file_size = path.stat().st_size
        if file_size < 12:
            return {}, b"", ""
        with path.open("rb") as fh:
            hdr = fh.read(12)
            if len(hdr) < 12 or hdr[:4] != b"RIFF" or hdr[8:12] != b"WAVE":
                return {}, b"", ""
            chunks = 0
            while chunks < _WAV_MAX_CHUNKS:
                pos = fh.tell()
                if pos + 8 > file_size:
                    break
                chdr = fh.read(8)
                if len(chdr) < 8:
                    break
                chunks += 1
                cid = chdr[0:4]
                csize = int.from_bytes(chdr[4:8], "little")
                payload_pos = pos + 8
                avail = file_size - payload_pos
                if csize > avail:
                    break
                next_pos = payload_pos + csize + (csize & 1)
                if cid == b"fmt " and csize >= 16:
                    fmt = fh.read(min(csize, 64))
                    if len(fmt) >= 16:
                        wtag = int.from_bytes(fmt[0:2], "little")
                        ch = int.from_bytes(fmt[2:4], "little")
                        rate = int.from_bytes(fmt[4:8], "little")
                        byte_rate = int.from_bytes(fmt[8:12], "little")
                        bits = int.from_bytes(fmt[14:16], "little")
                        if wtag == 0xFFFE and len(fmt) >= 20:
                            vbits = int.from_bytes(fmt[18:20], "little")
                            if vbits > 0:
                                bits = vbits
                elif cid == b"data":
                    data_size = csize
                elif cid == b"LIST" and 4 <= csize <= _WAV_MAX_INFO:
                    body = fh.read(csize)
                    if len(body) >= 4 and body[0:4] == b"INFO":
                        o = 4
                        while o + 8 <= len(body):
                            sid = body[o:o + 4]
                            slen = int.from_bytes(body[o + 4:o + 8], "little")
                            o += 8
                            if slen > len(body) - o:
                                break
                            raw_val = body[o:o + slen]
                            o += slen + (slen & 1)
                            key = _WAV_INFO.get(sid)
                            if key:
                                val = _riff_text(raw_val)
                                if val and (key not in info_tags or sid == b"ITRK"):
                                    info_tags[key] = val
                elif cid in (b"id3 ", b"ID3 ") and 10 <= csize <= ART_MAX_BYTES + _WAV_MAX_INFO:
                    blob = fh.read(csize)
                    itags, ipic, imime = _id3v2_blob(blob)
                    id3_tags.update(itags)
                    if ipic and not pic:
                        pic, mime = ipic, imime
                if next_pos <= pos or next_pos >= file_size:
                    break
                fh.seek(next_pos)
    except (OSError, ValueError):
        return {}, b"", ""
    tags = {**info_tags, **id3_tags}
    if rate > 0:
        tags["__RATE"] = str(rate)
    if ch > 0:
        tags["__CH"] = str(ch)
    if bits > 0:
        tags["__BITS"] = str(bits)
    if data_size > 0:
        bps = byte_rate
        if bps <= 0 and rate > 0 and ch > 0 and bits > 0:
            bps = rate * ch * ((bits + 7) // 8)
        if bps > 0:
            tags["__DURATION"] = f"{data_size / bps:.3f}"
    return tags, pic, mime


def _other_meta(path: Path, mtime: int) -> tuple[dict, str]:
    """Tags and cached art path for any non-FLAC format we understand."""
    suf = path.suffix.lower()
    if suf in (".mp3", ".mp2", ".aiff", ".aif"):
        tags, pic, mime = _id3v2(path)
    elif suf in (".m4a", ".mp4", ".aac", ".alac", ".m4b"):
        tags, pic, mime = _mp4_meta(path)
    elif suf in (".ogg", ".oga", ".opus", ".spx"):
        tags, pic, mime = _ogg_meta(path)
    elif suf == ".wav":
        tags, pic, mime = _wav_meta(path)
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


def _is_dict(d) -> bool:
    return isinstance(d, dict)


def _load_cfg() -> dict:
    return _safe.read_json(CFG, validate=_is_dict, look=True)[0] or {}


def _json_of(path: Path) -> dict:
    """What Media wrote for itself ({} when there is nothing of use). A byte that is no text spoils one name, not the library."""
    try:
        d = json.loads(path.read_bytes().decode("utf-8", "replace"))
    except FileNotFoundError:
        return {}
    except (OSError, ValueError, RecursionError) as e:
        log_exc(f"media {path.name}", e)
        return {}
    return d if isinstance(d, dict) else {}


def _music_dir() -> Path:
    """The person's own music folder: "Musik", "Música", ... in a home that was made in another language."""
    home = Path.home()
    try:
        text = (Path(os.environ.get("XDG_CONFIG_HOME") or home / ".config") / "user-dirs.dirs").read_text(errors="replace")
        said = re.findall(r'^\s*XDG_MUSIC_DIR="([^"]*)"', text, re.M)
    except OSError:
        said = []
    p = Path(said[-1].replace("$HOME", str(home), 1)) if said else home / "Music"
    if not p.is_absolute() or p == home or (os.path.lexists(home / "Music") and not os.path.lexists(p)):
        return home / "Music"               # the home itself stands for "none"
    return p


def _wanted(cfg: dict) -> list[str]:
    """The music folders that are asked for, there or not."""
    raw, home = cfg.get("folders"), str(Path.home() / "Music")
    out = [str(Path(p).expanduser()) for p in raw if isinstance(p, str) and p] if isinstance(raw, list) else []
    # ~/Music that was only ever the default, in a home that has another name for it
    return [str(_music_dir()) if p == home and not os.path.lexists(p) else p for p in out] or [str(_music_dir())]


def _save_cfg(cfg: dict) -> str:
    """"" or why it was not saved; told as a notification too, for most of these answers are not read."""
    err = _safe.write_json(CFG, cfg, indent=2, validate=_is_dict)
    if err:
        _safe.tell("Media", err)
    return err


def _flac_tags(path: Path) -> dict:
    """Vorbis comments of a FLAC, read from the metadata blocks only.

    The blocks sit at the front of the file and end at the block flagged
    "last", so we stream header by header and seek past the ones we do not
    want (PICTURE, SEEKTABLE...) instead of pulling the whole lossless file
    into memory. Same result as the old whole-file parse.

    app/media 2026-11-30: STREAMINFO (block 0, always first, 34 bytes) is
    read on the same pass for the length and the audio format. It costs no
    extra seek and is the only way the library ever had a duration -- every
    row on the Songs page used to read 0:00.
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
                if typ == 0 and size >= 18:
                    si = fh.read(size)
                    if len(si) >= 18:
                        v = int.from_bytes(si[10:18], "big")
                        rate = v >> 44
                        ch = ((v >> 41) & 0x7) + 1
                        bits = ((v >> 36) & 0x1F) + 1
                        total = v & 0xFFFFFFFFF
                        if rate > 0:
                            out["__RATE"] = str(rate)
                            out["__CH"] = str(ch)
                            out["__BITS"] = str(bits)
                            if total > 0:
                                out["__DURATION"] = f"{total / rate:.3f}"
                elif typ == 4:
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


def _lookups_on() -> bool:
    """m-17: the Privacy switch `music_metadata_lookups` (settings.json). Default ON when the key is absent
    (the lookups were always user-triggered); only an explicit false stops every iTunes / MusicBrainz request.
    Fails OPEN to the default on an unreadable file, but never overrides an explicit false."""
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    try:
        doc = json.loads(Path(base, "nyxus", "settings.json").read_text(encoding="utf-8"))
    except Exception:
        return True
    return not (isinstance(doc, dict) and doc.get("music_metadata_lookups") is False)


def _mb_artist_genre(name: str, timeout: float = 12.0) -> str:
    """MusicBrainz artist lookup. Returns "" on any failure.

    Tries the full credit first -- some acts really are named with an
    ampersand ("Hall & Oates") and deserve their own answer -- then falls
    back to the lead credit.
    """
    import urllib.parse
    import urllib.request
    if not _lookups_on():
        return ""

    def ask(term: str) -> str:
        url = ("https://musicbrainz.org/ws/2/artist?query="
               + urllib.parse.quote(f'artist:"{term}"')
               + "&fmt=json&limit=1")
        req = urllib.request.Request(url, headers={
            # MusicBrainz requires an identifying agent and 403s without one.
            "User-Agent": "NyxusSuxyn-Media/1.0 "
                          "( https://github.com/Joeythekidd/Nyxus-Suxyn )",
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
    if not _lookups_on():
        return ""
    url = ("https://itunes.apple.com/search?term=" + urllib.parse.quote(name)
           + "&entity=musicArtist&limit=1")
    req = urllib.request.Request(url, headers={"User-Agent": "NyxusSuxyn-Media/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as fh:
            data = json.load(fh)
    except Exception as e:
        log_exc("media artist lookup (offline or bad reply)", e)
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
    d = _json_of(ARTIST_GENRE)
    return d if isinstance(d, dict) else {}


def _save_artist_genres(d: dict) -> None:
    try:
        CACHE.mkdir(parents=True, exist_ok=True)
        tmp = ARTIST_GENRE.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(d))
        tmp.replace(ARTIST_GENRE)
    except OSError:
        pass


def _genre_artists(lib: dict) -> list[str]:
    """Whose genre is worth a question: the artists with a certain name. Before the names were read: those of the tags."""
    names = _brained("artist_names")
    if names is None:
        names = [str(r.get("artist") or "").strip() for p, r in lib.items()
                 if isinstance(r, dict) and (r.get("title") != Path(p).stem or p.startswith(KEEPS))]
    return sorted({a.casefold(): a for a in names if a}.values(), key=str.casefold)


def cmd_genre_fetch() -> None:
    """Fill the artist->genre cache from MusicBrainz. Resumable.

    Paced at one request per 1.2 s because that is MusicBrainz's published
    limit and exceeding it earns a 503 and then a block. 1,314 artists is
    about 26 minutes ONCE; every run after this is a no-op for artists we
    already know, so a new album costs one request, not a rescan.

    Takes an optional cap so the UI can do this in visible chunks instead
    of one silent half-hour.
    """
    if not _lookups_on():
        # m-17: switched off on the Privacy page: no request, and no "" misses written to the cache
        json.dump({"ok": False, "off": True, "asked": 0, "resolved": 0, "remaining": 0,
                   "error": "Online music lookups are off (Settings > Privacy)"}, sys.stdout)
        return
    limit = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    cfg = _load_cfg()
    lib = _scan_library(cfg)
    known = _artist_genres()
    names = [a for a in _genre_artists(lib) if a.casefold() not in known]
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
        "track": int(rec.get("track") or 0),
        "disc": int(rec.get("disc") or 0),
        "year": int(rec.get("year") or 0),
        "albumArtist": rec.get("albumArtist") or "",
        "format": rec.get("format") or Path(path).suffix.lower().lstrip("."),
        "added": int(rec.get("added") or rec.get("mtime") or 0),
        "size": int(rec.get("size") or 0),
        "rate": int(rec.get("rate") or 0),
        "bits": int(rec.get("bits") or 0),
    }


def _alpha(t: dict) -> str:
    return (t.get("title") or "").casefold()


def _user_mixes() -> list:
    MIX_DIR.mkdir(parents=True, exist_ok=True)
    out = []
    for p in sorted(MIX_DIR.glob("*.m3u8"), key=lambda q: q.stem.casefold()):
        if p.stem.startswith("Auto · "):
            continue
        try:
            paths = _pl_rows(_safe.read_bytes(p) or b"")
        except OSError:
            _safe.tell("Media", _safe.unreadable(p))
            continue
        out.append({"name": p.stem, "auto": False, "count": len(paths),
                    "art": [], "paths": paths})
    return out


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


AUDIO_EXT = {
    ".mp3", ".flac", ".ogg", ".oga", ".opus", ".m4a", ".mp4", ".aac", ".wav",
    ".wma", ".aiff", ".aif", ".ape", ".wv", ".mpc", ".alac", ".m4b", ".spx",
}


def _folders(cfg: dict) -> list[Path]:
    return [Path(p) for p in _wanted(cfg) if os.path.isdir(p)]


def _folders_away(cfg: dict, lib: dict | None = None) -> bool:
    """None of the music folders is there, but there were some: chosen ones, or ~/Music with songs Media knew, or as a link that
    leads nowhere (an outside drive). False for somebody who never had a ~/Music. Asked after the scan: that is what files the lost
    songs; before it they still stand in `lib`."""
    if _folders(cfg):
        return False
    if [p for p in cfg.get("folders") or [] if p]:
        return True
    d = _music_dir()
    return d.is_symlink() or any(k.startswith(f"{d}/") for k in (*(lib or ()), *_away()))


def _walk_audio(folders: list[Path]):
    """Every music file in the folders with its stat(), as they are found. A pipe or a device that is called like a song is
    none: to read it would wait for ever."""
    for root in folders:
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames[:] = [d for d in dirnames if not d.startswith(".")]
            for name in filenames:
                if os.path.splitext(name)[1].lower() in AUDIO_EXT:
                    path = Path(dirpath) / name
                    try:
                        st = path.stat()
                    except OSError:
                        continue
                    if stat.S_ISREG(st.st_mode):
                        yield path, st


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
        if rec["artist"] in ("Music", "NYXUS Keeps", _music_dir().name):
            rec["artist"] = ""
    if path.suffix.lower() == ".flac":
        tags = _flac_tags(path)
        rec["art"] = _flac_art(path, rec["mtime"])
    else:
        tags, art = _other_meta(path, rec["mtime"])
        rec["art"] = art
    tag_artist = (tags.get("ARTIST") or "").strip()
    if tags.get("TITLE"):
        rec["title"] = tags["TITLE"]
    if tag_artist:
        rec["artist"] = tag_artist
    if tags.get("ALBUM"):
        rec["album"] = tags["ALBUM"]
    if tags.get("GENRE"):
        rec["genre"] = tags["GENRE"]
    rec["tagArtist"] = bool(tag_artist)
    if not rec["art"]:
        rec["art"] = _sidecar_art(path.parent)
    _apply_meta(rec, tags, path)
    return rec


# ── app/media 2026-11-30: the fields an album page and a sortable table need ──
# Bumped whenever _apply_meta learns a new field. A record whose metav is
# older keeps everything it has (title, art, genre) and is topped up by the
# background `enrich` pass -- never by `list`, which must stay fast on a
# 4,400-file library (AUDIT P1-1: the window once took 52-62 s to open).
META_V = 1


def _num(v) -> int:
    m = re.match(r"\s*(\d+)", str(v or ""))
    return int(m.group(1)) if m else 0


def _apply_meta(rec: dict, tags: dict, path: Path) -> None:
    rec["track"] = _num(tags.get("TRACKNUMBER"))
    rec["disc"] = _num(tags.get("DISCNUMBER"))
    yr = _num(tags.get("DATE") or tags.get("YEAR"))
    rec["year"] = yr if 1000 < yr < 3000 else 0
    rec["albumArtist"] = (tags.get("ALBUMARTIST") or tags.get("ALBUM ARTIST") or "").strip()
    rec["format"] = path.suffix.lower().lstrip(".")
    rec["tagArtist"] = bool((tags.get("ARTIST") or "").strip())
    dur = 0.0
    try:
        dur = float(tags.get("__DURATION") or 0)
    except ValueError:
        dur = 0.0
    if dur <= 0 and tags.get("TLEN"):
        dur = _num(tags["TLEN"]) / 1000.0
    if dur > 0:
        rec["duration"] = round(dur, 3)
    for k, out in (("__RATE", "rate"), ("__BITS", "bits"), ("__CH", "ch")):
        if tags.get(k):
            rec[out] = _num(tags[k])
    rec["metav"] = META_V


def _tags_for(path: Path) -> dict:
    """Tags only (no art), any format we parse. Used by enrich and info."""
    suf = path.suffix.lower()
    try:
        if suf == ".flac":
            return _flac_tags(path)
        if suf in (".mp3", ".mp2", ".aiff", ".aif"):
            return _id3v2(path)[0]
        if suf in (".m4a", ".mp4", ".aac", ".alac", ".m4b"):
            return _mp4_meta(path)[0]
        if suf in (".ogg", ".oga", ".opus", ".spx"):
            return _ogg_meta(path)[0]
        if suf == ".wav":
            return _wav_meta(path)[0]
    except Exception:
        return {}
    return {}


def _probe(path: Path, timeout: float = 12.0) -> dict:
    """ffprobe, for the length of formats whose header does not carry it and
    for the Get Info sheet. Returns {} when ffprobe is missing or fails."""
    try:
        r = subprocess.run(
            ["ffprobe", "-v", "error", "-print_format", "json", "-show_format",
             "-show_streams", "-select_streams", "a:0", str(path)],
            capture_output=True, text=True, timeout=timeout)
        return json.loads(r.stdout or "{}") if r.returncode == 0 else {}
    except (OSError, subprocess.TimeoutExpired, ValueError) as e:
        log_exc("media ffprobe tags", e)
        return {}


def _scan_library(cfg: dict, tell=None) -> dict:
    """Incremental walk of the configured folders into library.json. `tell(n, kept)` hears how many songs it has gone through,
    and whether what was read of them was just written: a first reading takes minutes, and it goes on where it was broken off.

    Tape keeps dropping FLACs into NYXUS Keeps; Media used to only *read*
    the cache GTK last wrote, so the count froze while the tape ran.
    """
    lib = _json_of(LIB)
    dirty = False
    live: dict = {}
    fresh: set = set()
    first_scan = not lib or FIRST_READ.exists()
    away: dict | None = None
    now = int(time.time())
    wrote = time.monotonic()
    if first_scan:
        try:
            LIB.parent.mkdir(parents=True, exist_ok=True)
            FIRST_READ.touch()
        except OSError as e:
            log_exc("media first reading", e)
    for path, st in _walk_audio(_folders(cfg)):
        key = str(path)
        if tell and live:
            kept = len(fresh) > 0 and time.monotonic() - wrote > 45
            if kept:
                _write_library({**lib, **live}, fresh)
                fresh.clear()
                wrote = time.monotonic()
            tell(len(live), kept)
        ent = lib.get(key)
        if not (isinstance(ent, dict)
                and ent.get("mtime") == int(st.st_mtime)
                and ent.get("size") == st.st_size
                and ent.get("artv") == ART_SCHEMA):
            old = ent if isinstance(ent, dict) else {}
            # A song that went and came back (its drive was not plugged in) is the same song: it is not read again.
            if not old:
                if away is None:
                    away = _away()
                was = away.get(key)
                if (isinstance(was, dict) and was.get("mtime") == int(st.st_mtime) and was.get("size") == st.st_size
                        and was.get("artv") == ART_SCHEMA):
                    live[key] = was
                    dirty = True
                    continue
            ent = _meta_from_path(path, st)
            if old.get("mtime") == ent["mtime"] and old.get("size") == ent["size"]:
                for k in ("duration", "rate", "bits", "ch", "durx"):       # only the cover was looked for again
                    if old.get(k) and not ent.get(k):
                        ent[k] = old[k]
            # "Date added" is when Media first saw the file. A first-ever scan
            # uses the file's own date, so a new install does not file the
            # whole library under "added today".
            ent["added"] = old.get("added") or (int(st.st_mtime) if first_scan else now)
            fresh.add(key)
            dirty = True
        live[key] = ent
    gone = {k: e for k, e in lib.items() if k not in live and isinstance(e, dict)}
    if gone:
        dirty = True
        _away_keep(gone, away)
    if dirty:
        _write_library(live, fresh)
    if first_scan:
        try:
            FIRST_READ.unlink(missing_ok=True)
        except OSError as e:
            log_exc("media first reading", e)
    return live


def _write_library(live: dict, fresh: set) -> None:
    LIB.parent.mkdir(parents=True, exist_ok=True)
    with _LibLock():
        # enrich may have written since we read: keep its newer records
        # for every file this scan did not re-read itself.
        cur = _json_of(LIB)
        for k, ent in live.items():
            c = cur.get(k)
            if (k not in fresh and isinstance(c, dict)
                    and c.get("mtime") == ent.get("mtime")
                    and c.get("size") == ent.get("size")
                    and c.get("artv") == ent.get("artv")):
                live[k] = c
        tmp = LIB.with_name(f"library.{os.getpid()}.tmp")
        tmp.write_text(json.dumps(live))
        tmp.replace(LIB)


def _away() -> dict:
    """What Media knew of songs that are not there now. Without it a drive that was away once had to be read all over again."""
    return _json_of(AWAY)


def _away_keep(gone: dict, had: dict | None) -> None:
    d = _away() if had is None else dict(had)
    for k, e in gone.items():
        d.pop(k, None)
        d[k] = e                                    # the newest last
    for k in list(d)[:-60000]:
        del d[k]
    try:
        tmp = AWAY.with_name(f"library-away.{os.getpid()}.tmp")
        tmp.write_text(json.dumps(d))
        tmp.replace(AWAY)
    except OSError as e:
        log_exc("media library-away", e)


def _needs_enrich(ent: dict) -> bool:
    if not isinstance(ent, dict):
        return False
    if int(ent.get("metav") or 0) < META_V:
        return True
    return float(ent.get("duration") or 0) <= 0 and not ent.get("durx")


class _LibLock:
    """One writer of library.json at a time (list, enrich, edits)."""
    def __enter__(self):
        CACHE.mkdir(parents=True, exist_ok=True)
        self.fh = open(CACHE / "media-lib.lock", "a")
        fcntl.flock(self.fh.fileno(), fcntl.LOCK_EX)
        return self

    def __exit__(self, *a):
        try:
            fcntl.flock(self.fh.fileno(), fcntl.LOCK_UN)
        finally:
            self.fh.close()


def cmd_enrich() -> None:
    """Background top-up of records older than META_V, and lengths for the
    formats whose header has none (ffprobe). Runs detached from the window,
    one at a time (its own lock). `enrich [SONGS] [SECONDS]`: a run is short (2000 songs, two minutes), the next one goes on
    where it stopped. Never touches the audio files: read-only.

    It gives way to everything: lowest priority for the processor, and the disk only when nobody else wants it. library.json is
    11 MB at 27,000 songs and is written whole, so every 30 s and at the end, not after each 150 songs (T-0169)."""
    CACHE.mkdir(parents=True, exist_ok=True)
    run = open(CACHE / "media-enrich.lock", "a")
    try:
        fcntl.flock(run.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        json.dump({"ok": True, "busy": True}, sys.stdout)
        return
    lib = _json_of(LIB)
    todo = [k for k, e in lib.items() if _needs_enrich(e)]
    waiting = len(todo)
    given = [int(x) for x in sys.argv[2:4] if x.isdigit()]
    todo = todo[:given[0] if given else 2000]
    began = wrote = time.monotonic()
    most = given[1] if len(given) > 1 else 120
    done = fixed = 0
    try:
        os.nice(19)
    except OSError:
        pass
    _disk_class("3")
    batch: dict = {}

    def flush() -> None:
        nonlocal wrote, fixed
        wrote = time.monotonic()
        if not batch:
            return
        _disk_class("2")                            # whoever wants the library now must not wait for an idle disk
        with _LibLock():
            cur = _json_of(LIB)
            for k, upd in batch.items():
                c = cur.get(k)
                if isinstance(c, dict) and c.get("mtime") == upd["mtime"]:
                    c.update(upd)
                    fixed += 1
            tmp = LIB.with_name(f"library.{os.getpid()}.tmp")
            tmp.write_text(json.dumps(cur))
            tmp.replace(LIB)
        batch.clear()
        _disk_class("3")

    for k in todo:
        if time.monotonic() - began > most:
            break
        ent = lib.get(k) or {}
        p = Path(k)
        try:
            p.stat()
        except OSError:
            continue
        rec = {"mtime": ent.get("mtime")}
        if int(ent.get("metav") or 0) < META_V:
            _apply_meta(rec, _tags_for(p), p)       # else the tags were read already, and only the length is missing
        if float(rec.get("duration") or 0) <= 0:
            pr = _probe(p)
            try:
                d = float((pr.get("format") or {}).get("duration") or 0)
            except (TypeError, ValueError):
                d = 0.0
            if d > 0:
                rec["duration"] = round(d, 3)
            st = (pr.get("streams") or [{}])[0] if pr.get("streams") else {}
            if st.get("sample_rate"):
                rec["rate"] = _num(st.get("sample_rate"))
            if st.get("channels"):
                rec["ch"] = int(st.get("channels") or 0)
            rec["durx"] = 1
        batch[k] = rec
        done += 1
        if time.monotonic() - wrote > 30:
            flush()
    flush()
    json.dump({"ok": True, "done": fixed, "left": max(0, waiting - fixed)}, sys.stdout)


def _disk_class(cls: str) -> None:
    """This process and what it starts: 3 = the disk only when it is idle, 2 = as usual."""
    try:
        subprocess.run(["ionice", "-c", cls, "-p", str(os.getpid())], capture_output=True, timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        pass


# ══ app/media 2026-11-30: what Media remembers about the music ════════════════
# Everything below lives in Media's own files. The audio files are never
# written: a rating, a heart, a corrected title are Media's notes ABOUT a song,
# kept beside the library, so nothing here can damage the collection.
DATA = Path.home() / ".local/share/nyxus/media"
STATS = DATA / "stats.json"          # {path: {loved, rating, plays, skips, last, edit}}
HISTORY = DATA / "history.jsonl"     # one {"t", "path", "secs"} per finished listen
HEARTS = DATA / "hearts.jsonl"       # one {"t", "path"} per heart given: only when; whether it is there says STATS
SMART_DIR = DATA / "smart"           # one rule file per smart playlist
RADIO = DATA / "radio.json"          # [{name, url, genre}]
# The stations a new account starts with (T-0040): written once, when radio.json does not exist. Each is an ordinary
# saved station afterwards, so each can be removed, and a list someone emptied stays empty.
# Only stations that publish these addresses for other players and are paid for by their listeners:
#   Radio Paradise  https://radioparadise.com/listen/stream-links
#   WFMU            https://wfmu.org/audiostream.shtml
# SomaFM is left out ON PURPOSE: https://somafm.com/linktous asks people not to link to it, because more listener
# hours would move it to much higher royalty rates. Do not add it here without its permission.
STARTER_STATIONS = [
    {"name": "Radio Paradise · Main Mix", "url": "https://stream.radioparadise.com/mp3-192", "genre": "Eclectic"},
    {"name": "Radio Paradise · Mellow Mix", "url": "https://stream.radioparadise.com/mellow-192", "genre": "Mellow"},
    {"name": "Radio Paradise · Rock Mix", "url": "https://stream.radioparadise.com/rock-192", "genre": "Rock"},
    {"name": "Radio Paradise · Global Mix", "url": "https://stream.radioparadise.com/global-192", "genre": "World"},
    {"name": "Radio Paradise · Beyond", "url": "https://stream.radioparadise.com/beyond-192", "genre": "Exploratory"},
    {"name": "Radio Paradise · Serenity", "url": "https://stream.radioparadise.com/serenity", "genre": "Ambient"},
    {"name": "WFMU · Freeform", "url": "https://stream0.wfmu.org/freeform-128k", "genre": "Freeform"},
    {"name": "WFMU · Rock'n'Soul Radio", "url": "https://stream0.wfmu.org/rocknsoul", "genre": "Rock and soul"},
    {"name": "WFMU · Give the Drummer Radio", "url": "https://stream0.wfmu.org/drummer", "genre": "Around the world"},
    {"name": "WFMU · Sheena's Jungle Room", "url": "https://stream0.wfmu.org/sheena", "genre": "Garage and oldies"},
]
TRASH = DATA / "trash"               # deleted playlists, restorable
SESSION = DATA / "session.json"      # the queue as the player last had it
SESSION_AT = DATA / "session-at.json"   # the place in it, newer than the one in SESSION if it names the same list
EDIT_KEYS = ("title", "artist", "album", "albumArtist", "genre", "year", "track", "disc")


class NotSaved(Exception):
    """A file of the person's was not written: the sentence that says which one, and why."""


def _atomic_json(path: Path, obj) -> None:
    err = _safe.write_json(path, obj, indent=1 if path.suffix == ".json" else None,
                           validate=lambda v: isinstance(v, type(obj)))
    if err:
        raise NotSaved(err)


def _read_json(path: Path, default, change: bool = False):
    """`change`: a save follows, so a damaged file is set aside now (nyxus_safe, T-0151)."""
    v, note = _safe.read_json(path, validate=lambda d: isinstance(d, type(default)), look=not change)
    if change and note:
        _safe.tell("Media", note)
    return default if v is None else v


class _Locked:
    def __init__(self, name: str):
        self.name = name

    def __enter__(self):
        CACHE.mkdir(parents=True, exist_ok=True)
        self.fh = open(CACHE / f"media-{self.name}.lock", "a")
        fcntl.flock(self.fh.fileno(), fcntl.LOCK_EX)
        return self

    def __exit__(self, *a):
        try:
            fcntl.flock(self.fh.fileno(), fcntl.LOCK_UN)
        finally:
            self.fh.close()


class _NotKept(NotSaved):
    """stats.json could not be read or written, so nothing was changed. str(e) is the sentence to show."""


def _stats_held(change: bool = False) -> dict:
    """stats.json, for whoever holds its lock. Hearts, stars, play counts and corrected titles are only here: a file that
    does not read is set aside (stats.json.corrupt-<date>) and the last good copy (.bak) put back, never taken for an empty
    one and written over. One that is there but can not be opened stays as it is: _NotKept. `change`: a save follows, so of
    a file with entries that can not be used a copy is kept first, and what was done is said as a notification too."""
    st, note = _safe.read_json(STATS, validate=_is_dict)
    if st is None and (os.path.lexists(STATS) or _safe.unreadable(STATS)):
        raise _NotKept(note or "stats.json could not be read. Nothing was changed.")
    st = st or {}
    if change:
        if any(not isinstance(v, dict) for v in st.values()):
            note = _safe.keep_copy(STATS)
            st = {k: v for k, v in st.items() if isinstance(v, dict)}
        if note:
            _safe.tell("Media", note)
    return st


def _stats() -> dict:
    """What stats.json says, to show it."""
    st, note = _safe.read_json(STATS, validate=_is_dict, look=True)
    if not note:
        return st or {}
    try:
        with _Locked("stats"):              # damaged: put it right before anything is written
            return _stats_held()
    except _NotKept:
        return {}


def _stat_update(paths: list[str], fn) -> dict:
    with _Locked("stats"):
        st = _stats_held(change=True)
        for p in paths:
            ent = st.get(p) if isinstance(st.get(p), dict) else {}
            fn(ent)
            # an entry with nothing left in it is not kept
            if any(v for v in ent.values()):
                st[p] = ent
            else:
                st.pop(p, None)
        err = _safe.write_json(STATS, st, validate=_is_dict)      # keeps the last good one as .bak
        if err:
            raise _NotKept(err[:1].upper() + err[1:] + ".")
    return st


def _kept(cmd) -> None:
    try:
        cmd()
    except _NotKept as e:
        json.dump({"ok": False, "error": str(e)}, sys.stdout)


def _hearts_at(given: list[tuple[int, str]]) -> None:
    """Notes when hearts were given, for "the newest first". The heart itself is in stats.json already: one that is not noted
    here is an old one, and no heart is lost."""
    try:
        with _Locked("history"), HEARTS.open("a", encoding="utf-8") as fh:
            fh.write("".join(json.dumps({"t": t, "path": p}) + "\n" for t, p in given))
    except OSError as e:
        log_exc("media hearts", e)


def cmd_love() -> None:
    """love on|off|toggle PATH..."""
    mode = sys.argv[2] if len(sys.argv) > 2 else "toggle"
    paths = sys.argv[3:]

    turn, new = iter(paths), []

    def f(e):
        p, was = next(turn), bool(e.get("loved"))
        e["loved"] = (not was) if mode == "toggle" else (mode == "on")
        if e["loved"] and not was:
            new.append((int(time.time()), p))
    st = _stat_update(paths, f)
    if new:
        _hearts_at(new)
    json.dump({"ok": True, "loved": {p: bool((st.get(p) or {}).get("loved")) for p in paths}}, sys.stdout)


def cmd_rate() -> None:
    """rate N PATH...   (0 clears)"""
    n = max(0, min(5, _num(sys.argv[2] if len(sys.argv) > 2 else 0)))
    paths = sys.argv[3:]

    def f(e):
        e["rating"] = n
    _stat_update(paths, f)
    json.dump({"ok": True, "rating": n, "n": len(paths)}, sys.stdout)


def cmd_edit() -> None:
    """edit PATH JSON — Media's own corrections (title, artist, ...). The file
    on disk is not touched; {} or empty strings clear a correction."""
    path = sys.argv[2]
    try:
        req = json.loads(sys.argv[3] if len(sys.argv) > 3 else "{}")
    except json.JSONDecodeError as e:
        json.dump({"ok": False, "error": str(e)}, sys.stdout)
        return

    def f(e):
        ed = dict(e.get("edit") or {})
        for k in EDIT_KEYS:
            if k in req:
                v = req[k]
                if v in ("", None, 0):
                    ed.pop(k, None)
                else:
                    ed[k] = _num(v) if k in ("year", "track", "disc") else str(v).strip()
        if ed:
            e["edit"] = ed
        else:
            e.pop("edit", None)
    _stat_update([path], f)
    json.dump({"ok": True}, sys.stdout)


def cmd_played() -> None:
    """played PATH SECS [eof]  — one finished listen. The MPRIS bridge calls
    this when a track changes; a listen of half the track (or 4 min) counts
    as a play, anything shorter than 30 s is a skip."""
    path = sys.argv[2]
    secs = float(sys.argv[3]) if len(sys.argv) > 3 else 0.0
    eof = len(sys.argv) > 4 and sys.argv[4] == "eof"
    dur = 0.0
    try:
        dur = float((_json_of(LIB).get(path) or {}).get("duration") or 0)
    except (TypeError, ValueError, AttributeError):
        dur = 0.0
    counted = eof or secs >= 240 or (dur > 0 and secs >= dur * 0.5) or (dur <= 0 and secs >= 60)
    skipped = not counted and secs < 30
    now = int(time.time())

    def f(e):
        if counted:
            e["plays"] = int(e.get("plays") or 0) + 1
            e["last"] = now
        elif skipped:
            e["skips"] = int(e.get("skips") or 0) + 1
    if counted or skipped:
        _stat_update([path], f)
    if counted:
        DATA.mkdir(parents=True, exist_ok=True)
        with _Locked("history"), HISTORY.open("a", encoding="utf-8") as fh:
            fh.write(json.dumps({"t": now, "path": path, "secs": round(secs)}) + "\n")
    json.dump({"ok": True, "counted": counted, "skipped": skipped}, sys.stdout)


def _history(limit: int = 400) -> list:
    try:
        lines = HISTORY.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return []
    out = []
    for ln in reversed(lines[-limit * 2:]):
        try:
            j = json.loads(ln)
        except ValueError:
            continue
        if isinstance(j, dict) and j.get("path"):
            try:
                out.append({"t": int(j.get("t") or 0), "path": str(j["path"])})
            except (TypeError, ValueError, OverflowError):
                continue
        if len(out) >= limit:
            break
    return out


def _tag_text(v) -> str:
    """A tag as words. A file can carry several of one kind, and the library then keeps them as a list."""
    if isinstance(v, (list, tuple)):
        return ", ".join(s for s in (_tag_text(x) for x in v) if s)
    return str(v).strip() if isinstance(v, (str, int, float)) and not isinstance(v, bool) else ""


def cmd_heard() -> None:
    """heard [N] - Settings, Media: the listening history a day (songs and seconds, the last 14 days, today last) and
    its newest N songs with their covers, and the artist heard longest in those days (`top`). It only reads. No history yet is an answer ("none"); one that is there and cannot be read is
    not: {"ok": false, "error"} and exit 1. `since` is the oldest listen the file still has, so a day before it is a
    day nobody knows about, not a silent one. `untimed`: plays taken over from another player, which kept no length. They are
    in no day and in no sum, for "0 seconds" would not be true."""
    import datetime
    want = max(1, min(60, _num(sys.argv[2]) or 12)) if len(sys.argv) > 2 else 12
    why = _safe.unreadable(HISTORY)
    if why:
        json.dump({"ok": False, "error": why}, sys.stdout)
        sys.exit(1)
    try:
        lines = [ln for ln in HISTORY.read_text(encoding="utf-8", errors="replace").splitlines() if ln.strip()]
    except FileNotFoundError:
        lines = []
    seen, soon, untimed = [], time.time() + 86400, 0
    for ln in lines:
        try:                        # one line that cannot be true (a time no calendar has, a song without an end) is left out, alone
            j = json.loads(ln)
            t, secs = int(j.get("t") or 0), max(0, int(j.get("secs") or 0))
            datetime.date.fromtimestamp(t)
            if j.get("src") and "secs" not in j:
                untimed += 1
            elif j.get("path") and 0 < t < soon and secs < 7 * 86400:
                seen.append((t, str(j["path"]), secs))
        except (ValueError, TypeError, AttributeError, OverflowError, OSError, RecursionError):
            continue
    if lines and not seen and not untimed:
        json.dump({"ok": False, "error": "the listening history holds nothing that can be read"}, sys.stdout)
        sys.exit(1)
    today = datetime.date.today()
    days = [{"dom": (today - datetime.timedelta(days=i)).day, "n": 0, "secs": 0} for i in range(13, -1, -1)]
    lib, st, rows, by = _read_json(LIB, {}), _read_json(STATS, {}), [], {}

    def song(path):
        rec = lib.get(path) if isinstance(lib.get(path), dict) else {}
        mine = st.get(path) if isinstance(st.get(path), dict) else {}
        rec = {**rec, **(mine.get("edit") if isinstance(mine.get("edit"), dict) else {})}
        art = rec.get("art") if isinstance(rec.get("art"), str) else ""
        try:
            if art and Path(art + ".jpg").is_file():        # the name with an ending that `usable_art` made; none is made here
                art += ".jpg"
            art = art if art and Path(art).is_file() else ""
        except (OSError, ValueError):                       # no path at all
            art = ""
        return {"title": _tag_text(rec.get("title")) or Path(path).stem, "artist": _tag_text(rec.get("artist")), "art": art}

    for t, path, secs in sorted(seen, reverse=True):
        if len(rows) < want:
            rows.append({"t": t, "secs": secs, **song(path)})
        gone = (today - datetime.date.fromtimestamp(t)).days
        if 0 <= gone < 14:
            days[13 - gone]["n"] += 1
            days[13 - gone]["secs"] += secs
            who = song(path)
            if who["artist"]:
                a = by.setdefault(who["artist"], {"artist": who["artist"], "n": 0, "secs": 0, "art": ""})
                a["n"] += 1
                a["secs"] += secs
                a["art"] = a["art"] or who["art"]
    top = max(by.values(), key=lambda a: (a["secs"], a["n"]), default=None)
    since = min(seen)[0] if seen else 0
    json.dump({"ok": True, "none": not seen, "total": len(seen), "untimed": untimed, "since": since,
               "sinceDays": (today - datetime.date.fromtimestamp(since)).days if since else 0,
               "days": days, "rows": rows, "top": top}, sys.stdout)


def cmd_history_clear() -> None:
    """Clears the listening history and the play counts (asked first by the UI).
    The old history is kept beside it as history.jsonl.<date>, not erased."""
    with _Locked("stats"):
        st = _stats_held(change=True)
        changed = False
        for k, ent in list(st.items()):
            if k == "__taken" or not isinstance(ent, dict):
                continue
            if "plays" in ent or "last" in ent:
                ent.pop("plays", None)
                ent.pop("last", None)
                changed = True
                if not any(v for v in ent.values()):
                    st.pop(k, None)
        if changed:
            err = _safe.write_json(STATS, st, validate=_is_dict)      # keeps the last good one as .bak
            if err:
                raise _NotKept(err[:1].upper() + err[1:] + ".")
    with _Locked("history"):
        if HISTORY.exists():
            HISTORY.replace(HISTORY.with_name(f"history.jsonl.{time.strftime('%Y%m%d-%H%M%S')}"))
    with _Locked("mixes"):
        try:
            (DATA / "mixes-today.json").unlink()
        except FileNotFoundError:
            pass
    json.dump({"ok": True}, sys.stdout)


# ── playlists you make (m3u8 in MIX_DIR, the format every player reads) ──────
def _safe_name(name: str) -> str:
    return "".join(c if c.isalnum() or c in " ·-_()&'.,!" else "_" for c in name).strip(" .")[:80]


def _pl_path(name: str) -> Path:
    return MIX_DIR / f"{_safe_name(name)}.m3u8"


def _pl_rows(raw: bytes) -> list[str]:
    """The songs in a playlist. A file name may hold bytes that are no UTF-8: they go through unchanged."""
    lines = (x.strip() for x in raw.decode("utf-8", "surrogateescape").splitlines())
    return [x for x in lines if x and not x.startswith("#")]


def _pl_read(name: str, change: bool = False) -> list[str]:
    """ValueError with the sentence to show when it can not be read. `change`: a save follows, and it writes only the
    songs and their titles, so a copy is kept of a playlist with anything else in it (another player's lines, text that
    is no UTF-8)."""
    p = _pl_path(name)
    why = _safe.unreadable(p)
    if why:
        raise ValueError(why)
    raw = _safe.read_bytes(p) or b""
    if change:
        try:
            odd = any(x.startswith("#") and not x.startswith(("#EXTM3U", "#PLAYLIST:", "#EXTINF:"))
                      for x in raw.decode("utf-8").splitlines())
        except UnicodeDecodeError:                   # those bytes stay in it, so one copy is enough
            odd = not _safe.beside(p, "kept")
        if odd:
            _safe.tell("Media", _safe.keep_copy(p))
    return _pl_rows(raw)


def _pl_write(name: str, paths: list[str]) -> None:
    lib = _read_json(LIB, {})
    lines = ["#EXTM3U", f"#PLAYLIST:{name}"]
    for p in paths:
        rec = lib.get(p) if isinstance(lib.get(p), dict) else {}
        lines.append(f"#EXTINF:{int(float(rec.get('duration') or 0))},"
                     f"{rec.get('artist') or ''} - {rec.get('title') or Path(p).stem}")
        lines.append(p)
    err = _safe.write_bytes(_pl_path(name), ("\n".join(lines) + "\n").encode("utf-8", "surrogateescape"), keep_bak=False)
    if err:
        raise ValueError(err)


def _pl_free(name: str) -> str:
    base = _safe_name(name) or "Playlist"
    if base.startswith("Auto · "):
        base = base[len("Auto · "):] or "Playlist"
    n, cand = 1, base
    while os.path.lexists(_pl_path(cand)) or os.path.lexists(SMART_DIR / f"{cand}.json"):
        n += 1
        cand = f"{base} {n}"
    return cand


def cmd_pl() -> None:
    """pl <op> ...   create NAME [PATH...] | rename OLD NEW | delete NAME |
    restore NAME | add NAME PATH... | remove NAME IDX... | move NAME FROM TO |
    set NAME PATH... | dup NAME | import FILE... | export NAME DEST"""
    a = sys.argv[2:]
    op = a[0] if a else ""
    try:
        with _Locked("playlists"):
            if op == "create":
                name = _pl_free(a[1] if len(a) > 1 else "New Playlist")
                _pl_write(name, [p for p in a[2:] if p])
                return json.dump({"ok": True, "name": name}, sys.stdout)
            name = _safe_name(a[1]) if len(a) > 1 else ""
            if op == "import":
                got = []
                for f in a[1:]:
                    src = Path(f).expanduser()
                    rows = []
                    try:
                        text = src.read_text(encoding="utf-8", errors="replace")
                    except OSError:
                        continue
                    for line in text.splitlines():
                        line = line.strip()
                        if src.suffix.lower() == ".pls":
                            if not re.match(r"(?i)file\d+=", line):
                                continue
                            line = line.split("=", 1)[1].strip()
                        elif not line or line.startswith("#"):
                            continue
                        if not re.match(r"^[a-z]+://", line) and not line.startswith("/"):
                            line = str((src.parent / line).resolve())
                        if line.startswith("file://"):
                            from urllib.parse import unquote
                            line = unquote(line[7:])
                        rows.append(line)
                    nm = _pl_free(src.stem)
                    _pl_write(nm, rows)
                    got.append({"name": nm, "count": len(rows)})
                return json.dump({"ok": True, "imported": got}, sys.stdout)
            there = bool(name) and os.path.lexists(_pl_path(name))
            why = _safe.unreadable(_pl_path(name)) if name and op != "restore" else ""
            if why and (op != "delete" or not there):
                return json.dump({"ok": False, "error": why}, sys.stdout)
            if not name or not there and op not in ("restore",):
                return json.dump({"ok": False, "error": "No playlist called that."}, sys.stdout)
            if op == "rename":
                new = _pl_free(a[2]) if _safe_name(a[2]) != name else name
                if new != name:
                    rows = _pl_read(name, change=True)
                    _pl_path(name).replace(_pl_path(new))
                    _pl_write(new, rows)
                return json.dump({"ok": True, "name": new}, sys.stdout)
            if op == "delete":
                TRASH.mkdir(parents=True, exist_ok=True)
                _pl_path(name).replace(TRASH / _pl_path(name).name)
                return json.dump({"ok": True, "trashed": name}, sys.stdout)
            if op == "restore":
                src = TRASH / f"{name}.m3u8"
                if not src.exists():
                    return json.dump({"ok": False, "error": "Nothing to restore."}, sys.stdout)
                dest = _pl_free(name)
                MIX_DIR.mkdir(parents=True, exist_ok=True)
                src.replace(_pl_path(dest))
                return json.dump({"ok": True, "name": dest}, sys.stdout)
            rows = _pl_read(name, change=op in ("add", "remove", "move", "set"))
            if op == "add":
                have = set(rows)
                add = [p for p in a[2:] if p and p not in have]
                _pl_write(name, rows + add)
                return json.dump({"ok": True, "added": len(add), "dupes": len(a[2:]) - len(add)}, sys.stdout)
            if op == "remove":
                idx = sorted({int(x) for x in a[2:] if x.lstrip("-").isdigit()}, reverse=True)
                for i in idx:
                    if 0 <= i < len(rows):
                        rows.pop(i)
                _pl_write(name, rows)
                return json.dump({"ok": True, "count": len(rows)}, sys.stdout)
            if op == "move":
                i, j = int(a[2]), int(a[3])
                if 0 <= i < len(rows) and 0 <= j < len(rows):
                    rows.insert(j, rows.pop(i))
                    _pl_write(name, rows)
                return json.dump({"ok": True}, sys.stdout)
            if op == "set":
                _pl_write(name, [p for p in a[2:] if p])
                return json.dump({"ok": True}, sys.stdout)
            if op == "dup":
                nm = _pl_free(name + " copy")
                _pl_write(nm, rows)
                return json.dump({"ok": True, "name": nm}, sys.stdout)
            if op == "export":
                dest = Path(a[2]).expanduser()
                if dest.is_dir():
                    dest = dest / _pl_path(name).name
                dest.write_bytes(_safe.read_bytes(_pl_path(name)) or b"")
                return json.dump({"ok": True, "path": str(dest)}, sys.stdout)
    except (IndexError, ValueError, OSError) as e:
        return json.dump({"ok": False, "error": str(e)}, sys.stdout)
    json.dump({"ok": False, "error": "unknown playlist command"}, sys.stdout)


# ── smart playlists: rules evaluated against the library every listing ──────
SMART_FIELDS = ("title", "artist", "album", "genre", "year", "plays", "skips", "rating",
                "loved", "added", "last", "duration", "format", "kept")


def _smart_match(t: dict, r: dict, now: int) -> bool:
    f, op, v = r.get("field"), r.get("op"), r.get("value")
    x = t.get(f)
    if f in ("added", "last"):
        if op in ("within", "notwithin"):
            days = max(0.0, float(_num(v)))
            inside = bool(x) and (now - int(x or 0)) <= days * 86400
            return inside if op == "within" else not inside
        return False
    if f in ("loved", "kept"):
        want = str(v).lower() not in ("0", "false", "no", "")
        return bool(x) == want if op in ("is", "") else bool(x) != want
    if f in ("year", "plays", "skips", "rating", "duration"):
        xv = float(x or 0)
        try:
            vv = float(v)
        except (TypeError, ValueError):
            vv = 0.0
        return {"gt": xv > vv, "lt": xv < vv, "is": xv == vv, "isnot": xv != vv,
                "gte": xv >= vv, "lte": xv <= vv}.get(op, False)
    xs, vs = str(x or "").casefold(), str(v or "").casefold()
    return {"is": xs == vs, "isnot": xs != vs, "contains": vs in xs,
            "notcontains": vs not in xs, "starts": xs.startswith(vs)}.get(op, False)


def _smart_eval(rule: dict, tracks: list[dict]) -> list[str]:
    now = int(time.time())
    rules = [r for r in (rule.get("rules") or []) if isinstance(r, dict) and r.get("field") in SMART_FIELDS]
    anyof = rule.get("match") == "any"
    rows = []
    for t in tracks:
        if not rules:
            ok = True
        elif anyof:
            ok = any(_smart_match(t, r, now) for r in rules)
        else:
            ok = all(_smart_match(t, r, now) for r in rules)
        if ok:
            rows.append(t)
    srt = rule.get("sort") or "added"
    if srt == "random":
        import random
        random.Random(time.strftime("%Y-%m-%d") + str(rule.get("name"))).shuffle(rows)
    elif srt in ("added", "last", "plays", "rating", "year"):
        rows.sort(key=lambda t: t.get(srt) or 0, reverse=True)
    elif srt in ("title", "artist", "album"):
        rows.sort(key=lambda t: str(t.get(srt) or "").casefold())
    lim = int(rule.get("limit") or 0)
    if lim > 0:
        rows = rows[:lim]
    return [t["path"] for t in rows]


def _smart_defs() -> list[dict]:
    out = []
    if SMART_DIR.is_dir():
        for p in sorted(SMART_DIR.glob("*.json"), key=lambda q: q.stem.casefold()):
            d = _read_json(p, {})
            if d:
                d["name"] = p.stem
                out.append(d)
    return out


def cmd_smart() -> None:
    """smart save JSON [OLDNAME] | smart delete NAME | smart restore NAME"""
    op = sys.argv[2] if len(sys.argv) > 2 else ""
    with _Locked("playlists"):
        if op == "save":
            d = json.loads(sys.argv[3])
            old = _safe_name(sys.argv[4]) if len(sys.argv) > 4 else ""
            name = _safe_name(str(d.get("name") or "Smart Playlist")) or "Smart Playlist"
            if name != old and ((SMART_DIR / f"{name}.json").exists() or _pl_path(name).exists()):
                name = _pl_free(name)
            d = {"name": name, "match": "any" if d.get("match") == "any" else "all",
                 "rules": [r for r in (d.get("rules") or []) if isinstance(r, dict)][:12],
                 "limit": max(0, int(d.get("limit") or 0)), "sort": str(d.get("sort") or "added")}
            SMART_DIR.mkdir(parents=True, exist_ok=True)
            _atomic_json(SMART_DIR / f"{name}.json", d)          # first the new one: a full disk leaves the old one
            if old and old != name and (SMART_DIR / f"{old}.json").exists():
                (SMART_DIR / f"{old}.json").unlink()
            return json.dump({"ok": True, "name": name}, sys.stdout)
        name = _safe_name(sys.argv[3]) if len(sys.argv) > 3 else ""
        if op == "delete" and (SMART_DIR / f"{name}.json").exists():
            TRASH.mkdir(parents=True, exist_ok=True)
            (SMART_DIR / f"{name}.json").replace(TRASH / f"{name}.smart.json")
            return json.dump({"ok": True, "trashed": name}, sys.stdout)
        if op == "restore" and (TRASH / f"{name}.smart.json").exists():
            SMART_DIR.mkdir(parents=True, exist_ok=True)
            (TRASH / f"{name}.smart.json").replace(SMART_DIR / f"{_pl_free(name)}.json")
            return json.dump({"ok": True}, sys.stdout)
    json.dump({"ok": False, "error": "unknown smart playlist command"}, sys.stdout)


# ── radio stations and library folders ─────────────────────────────────────
def _radio_rows(change: bool = False) -> list:
    """The saved stations. No radio.json yet = a new account: it gets the starter list, once. A file that is there is
    never replaced, not even an empty or a damaged one."""
    if not os.path.lexists(RADIO) and not _safe.undone(RADIO):
        rows = [dict(r) for r in STARTER_STATIONS]
        try:
            _atomic_json(RADIO, rows)
        except NotSaved:
            pass                            # a read-only home still gets the list on screen
        return rows
    rows = _read_json(RADIO, [], change)
    good = [r for r in rows if isinstance(r, dict)]
    if change and good != rows:
        _safe.tell("Media", _safe.keep_copy(RADIO))
    return good


def cmd_radio() -> None:
    """radio add NAME URL [GENRE] | radio remove URL"""
    op = sys.argv[2] if len(sys.argv) > 2 else ""
    if len(sys.argv) <= {"add": 4, "remove": 3}.get(op, 99):         # nothing is touched for these two answers
        return json.dump({"ok": False, "error": "unknown radio command"}, sys.stdout)
    url = sys.argv[4].strip() if op == "add" else ""
    if op == "add" and not re.match(r"^(https?|mms|rtsp|icy)://", url):
        return json.dump({"ok": False, "error": "A station address starts with http:// or https://"}, sys.stdout)
    with _safe.locked(RADIO):
        rows = _radio_rows(change=True)
        if op == "add":
            rows = [r for r in rows if r.get("url") != url]
            rows.append({"name": sys.argv[3].strip() or url, "url": url,
                         "genre": sys.argv[5].strip() if len(sys.argv) > 5 else ""})
        else:
            rows = [r for r in rows if r.get("url") != sys.argv[3]]
        _atomic_json(RADIO, rows)
    json.dump({"ok": True, "radio": rows}, sys.stdout)


def cmd_folders() -> None:
    """folders add PATH | folders remove PATH | folders reset"""
    op = sys.argv[2] if len(sys.argv) > 2 else ""
    cfg = _load_cfg()
    cur = _wanted(cfg)
    if op == "add" and len(sys.argv) > 3:
        p = str(Path(sys.argv[3]).expanduser())
        if not Path(p).is_dir():
            return json.dump({"ok": False, "error": "That folder does not exist."}, sys.stdout)
        if p not in cur:
            cur.append(p)
    elif op == "remove" and len(sys.argv) > 3:
        cur = [p for p in cur if p != sys.argv[3]]
    elif op == "reset":
        cur = [str(_music_dir())]
    else:
        return json.dump({"ok": False, "error": "unknown folders command"}, sys.stdout)
    cfg["folders"] = cur or [str(_music_dir())]
    err = _save_cfg(cfg)
    json.dump({"ok": False, "error": err} if err else {"ok": True, "folders": cfg["folders"]}, sys.stdout)


# ── lyrics that live with the music (no network) ────────────────────────────
_LRC_TS = re.compile(r"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]")


def _parse_lrc(text: str) -> tuple[bool, list]:
    rows, plain = [], []
    offset = 0.0
    for raw in text.splitlines():
        m_off = re.match(r"\[offset:\s*([+-]?\d+)\]", raw.strip(), re.I)
        if m_off:
            offset = int(m_off.group(1)) / 1000.0
            continue
        stamps = list(_LRC_TS.finditer(raw))
        if stamps:
            words = _LRC_TS.sub("", raw).strip()
            words = re.sub(r"<\d+:\d+(?:\.\d+)?>", "", words).strip()
            for m in stamps:
                frac = m.group(3) or "0"
                t = int(m.group(1)) * 60 + int(m.group(2)) + int(frac) / (10 ** len(frac))
                rows.append([round(max(0.0, t - offset), 3), words])
        elif not re.match(r"^\s*\[[a-z]+:.*\]\s*$", raw, re.I):
            plain.append([-1, raw.rstrip()])
    if rows:
        rows.sort(key=lambda r: r[0])
        return True, rows
    while plain and not plain[0][1].strip():
        plain.pop(0)
    return False, plain


def _embedded_lyrics(path: Path) -> str:
    suf = path.suffix.lower()
    try:
        if suf == ".flac":
            t = _flac_tags(path)
            return t.get("LYRICS") or t.get("UNSYNCEDLYRICS") or ""
        if suf in (".ogg", ".oga", ".opus"):
            with path.open("rb") as fh:
                buf = fh.read(512 * 1024)
            for marker, skip in ((b"\x03vorbis", 7), (b"OpusTags", 8)):
                i = buf.find(marker)
                if i >= 0:
                    blk = buf[i + skip:]
                    o = 4 + int.from_bytes(blk[0:4], "little")
                    n = int.from_bytes(blk[o:o + 4], "little"); o += 4
                    for _ in range(min(n, 400)):
                        ln = int.from_bytes(blk[o:o + 4], "little"); o += 4
                        k, _, v = blk[o:o + ln].decode("utf-8", "replace").partition("="); o += ln
                        if k.upper() in ("LYRICS", "UNSYNCEDLYRICS"):
                            return v
        if suf in (".mp3", ".mp2"):
            with path.open("rb") as fh:
                head = fh.read(10)
                if head[:3] != b"ID3":
                    return ""
                size = 0
                for b in head[6:10]:
                    size = (size << 7) | (b & 0x7F)
                body = fh.read(size)
            i = body.find(b"USLT")
            if i >= 0 and head[3] >= 3:
                fsz = int.from_bytes(body[i + 4:i + 8], "big") if head[3] == 3 else \
                    sum((b & 0x7F) << (7 * (3 - k)) for k, b in enumerate(body[i + 4:i + 8]))
                data = body[i + 10:i + 10 + fsz]
                enc = data[0]
                rest = data[4:]
                sep = b"\x00\x00" if enc in (1, 2) else b"\x00"
                j = rest.find(sep)
                txt = rest[j + len(sep):] if j >= 0 else rest
                return txt.decode({0: "latin-1", 1: "utf-16", 2: "utf-16-be"}.get(enc, "utf-8"), "replace")
    except (OSError, IndexError, ValueError):
        return ""
    return ""


def cmd_lyrics() -> None:
    """lyrics PATH -> {found, synced, lines:[[t, text]...], source}.
    Looks beside the file (.lrc, then .txt) and inside it (LYRICS tags, USLT).
    Nothing leaves the machine."""
    p = Path(sys.argv[2]) if len(sys.argv) > 2 else Path("")
    for ext in (".lrc", ".LRC", ".txt"):
        side = p.with_suffix(ext)
        if side.is_file() and side != p:
            try:
                synced, rows = _parse_lrc(side.read_text(encoding="utf-8", errors="replace")[:400000])
            except OSError:
                continue
            if rows:
                return json.dump({"found": True, "synced": synced, "lines": rows,
                                  "source": side.name}, sys.stdout)
    txt = _embedded_lyrics(p) if p.is_file() else ""
    if txt.strip():
        synced, rows = _parse_lrc(txt)
        return json.dump({"found": True, "synced": synced, "lines": rows,
                          "source": "tag"}, sys.stdout)
    json.dump({"found": False, "synced": False, "lines": [], "source": ""}, sys.stdout)


def cmd_info() -> None:
    """info PATH -> everything known about one file, for the Get Info sheet."""
    p = Path(sys.argv[2]) if len(sys.argv) > 2 else Path("")
    out: dict = {"path": str(p), "exists": p.is_file()}
    try:
        st = p.stat()
        out["size"] = st.st_size
        out["mtime"] = int(st.st_mtime)
    except OSError:
        pass
    rec = _read_json(LIB, {}).get(str(p)) or {}
    out["library"] = {k: rec.get(k) for k in ("title", "artist", "album", "albumArtist", "genre",
                                               "year", "track", "disc", "duration", "added", "art")}
    out["stats"] = _stats().get(str(p)) or {}
    tags = _tags_for(p) if p.is_file() else {}
    out["tags"] = {k: v for k, v in tags.items() if not k.startswith("__") and len(str(v)) < 300}
    pr = _probe(p, 8.0) if p.is_file() else {}
    fmt = pr.get("format") or {}
    s0 = (pr.get("streams") or [{}])[0] if pr.get("streams") else {}
    out["audio"] = {
        "codec": s0.get("codec_long_name") or s0.get("codec_name") or "",
        "container": fmt.get("format_long_name") or "",
        "rate": _num(s0.get("sample_rate")), "channels": int(s0.get("channels") or 0),
        "layout": s0.get("channel_layout") or "",
        "bits": int(s0.get("bits_per_raw_sample") or s0.get("bits_per_sample") or rec.get("bits") or 0),
        "bitrate": _num(fmt.get("bit_rate") or s0.get("bit_rate")),
        "duration": float(fmt.get("duration") or rec.get("duration") or 0),
    }
    lyr = False
    for ext in (".lrc", ".txt"):
        if p.with_suffix(ext).is_file():
            lyr = True
    out["lyrics"] = lyr or bool(_embedded_lyrics(p).strip()) if p.is_file() else False
    json.dump(out, sys.stdout)


SETTINGS = Path.home() / ".config/nyxus/settings.json"


def _auto_mixes_on(cfg: dict, argv: list | None = None) -> bool:
    """Automatic mixes: ONE source of truth, the settings key `app_media_auto_mixes` (Settings > Apps > Media
    and the Media app's own menu both write it). The shell hands over its live value as `--auto-mixes=on|off`
    (settings.json is saved a moment after a switch, so the file can lag); a CLI call reads settings.json;
    only a key that was never set falls back to the old media.json `auto_mixes` (audit m-3)."""
    for a in (sys.argv[2:] if argv is None else argv):
        if a.startswith("--auto-mixes="):
            return a.split("=", 1)[1].strip().lower() not in ("off", "false", "0", "no")
    v = _json_of(SETTINGS).get("app_media_auto_mixes")
    if isinstance(v, bool):
        return v
    return bool(cfg.get("auto_mixes", True))


class _Me:
    """This module, for media-brain.py: whatever is called here now, also when a test replaced it."""
    def __getattr__(self, name):
        try:
            return globals()[name]
        except KeyError:
            raise AttributeError(name) from None


_BRAIN = None


def _brain():
    """media-brain.py: names, mixes, top artists and the answers for the pages. Only loaded by a command that needs it."""
    global _BRAIN
    if _BRAIN is None:
        import importlib.util
        spec = importlib.util.spec_from_file_location("media_brain", Path(__file__).resolve().with_name("media-brain.py"))
        _BRAIN = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(_BRAIN)
        _BRAIN.io = _Me()
    return _BRAIN


def _brained(what: str, *args):
    """One thing from media-brain.py for a command that goes on without it: playing and the listing never wait for a mix.
    None when it could not be had; the reason is in the error log."""
    try:
        return getattr(_brain(), what)(*args)
    except Exception as e:
        log_exc("media brain", e)
        return None


def cmd_look() -> None:
    """look: goes through the music folders and brings library.json up to date, one at a time. It says how far it is while it does,
    a line at a time: {"read": N}, with "kept" when what was read so far can be listed; at the end {"ok", "changed", "songs"}."""
    CACHE.mkdir(parents=True, exist_ok=True)
    fh = open(CACHE / "media-look.lock", "a")
    try:
        fcntl.flock(fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        fcntl.flock(fh.fileno(), fcntl.LOCK_EX)     # another one is at it: its work is as good
        print(json.dumps({"ok": True, "changed": True, "songs": len(_json_of(LIB))}), flush=True)
        return
    said = 0.0

    def tell(n: int, kept: bool) -> None:
        nonlocal said
        if kept or time.monotonic() - said > 0.25:
            said = time.monotonic()
            print(json.dumps({"read": n, **({"kept": True} if kept else {})}), flush=True)

    def stamp():
        try:
            st = LIB.stat()
            return st.st_ino, st.st_mtime_ns
        except OSError:
            return None
    was = stamp()
    try:
        lib = _scan_library(_load_cfg(), tell)
    except OSError as e:
        log_exc("media look", e)
        print(json.dumps({"ok": False, "error": f"The library could not be written: {e.strerror or e}."}), flush=True)
        return
    print(json.dumps({"ok": True, "changed": stamp() != was, "songs": len(lib)}), flush=True)


def cmd_list() -> None:
    """list [names] [--known] [--parts [have=SIG]]: everything at once. `names`: with artist and title as they were read from the
    file names. `--known`: the library as it was read last, no folder is looked into (`look` does that)."""
    cfg = _load_cfg()
    lib = _json_of(LIB) if "--known" in sys.argv[2:] else _scan_library(cfg)
    auto = _auto_mixes_on(cfg)
    gcache = {}
    gcache = _json_of(GENRE_CACHE)
    if not isinstance(gcache, dict):
        gcache = {}
    stats = _stats()

    tracks = []
    pending = 0
    for p, rec in lib.items():
        if not rec:
            continue
        if _needs_enrich(rec):
            pending += 1
        g = _genre_of(p, rec, gcache)
        t = _track(p, rec, g)
        s = stats.get(p) or {}
        ed = s.get("edit") or {}
        for k in EDIT_KEYS:
            if ed.get(k):
                t[k] = ed[k]
        t["edited"] = bool(ed)
        t["loved"] = bool(s.get("loved"))
        t["rating"] = int(s.get("rating") or 0)
        t["plays"] = int(s.get("plays") or 0)
        t["skips"] = int(s.get("skips") or 0)
        t["last"] = int(s.get("last") or 0)
        tracks.append(t)
    if "names" in sys.argv[2:]:
        _brained("name_tracks", tracks)
    tracks.sort(key=_alpha)
    try:
        CACHE.mkdir(parents=True, exist_ok=True)
        GENRE_CACHE.write_text(json.dumps(
            {k: v for k, v in gcache.items() if not k.startswith("__")}))
    except OSError:
        pass

    # An album is its title and its ALBUM artist (a compilation is one album
    # with many track artists, not twelve one-song albums).
    albums_map: dict[tuple[str, str], dict] = {}
    genre_map: dict[str, list] = defaultdict(list)
    for t in tracks:
        aa = (t.get("albumArtist") or t.get("artist") or "").strip()
        key = ((t["album"] or "Unknown album").casefold(), aa.casefold())
        slot = albums_map.get(key)
        if slot is None:
            albums_map[key] = slot = {
                "title": t["album"] or "Unknown album", "artist": aa, "art": t["art"],
                "count": 0, "paths": [], "rows": [], "year": 0, "dur": 0.0,
                "added": 0, "plays": 0, "genre": t["genre"], "loved": 0,
            }
        slot["count"] += 1
        slot["rows"].append(t)
        slot["dur"] += float(t.get("duration") or 0)
        slot["added"] = max(slot["added"], int(t.get("added") or 0))
        slot["plays"] += int(t.get("plays") or 0)
        slot["loved"] += 1 if t.get("loved") else 0
        if t.get("year") and not slot["year"]:
            slot["year"] = t["year"]
        if not slot["art"] and t["art"]:
            slot["art"] = t["art"]
        genre_map[t["genre"] or "Untagged"].append(t)
    albums = []
    for slot in albums_map.values():
        rows = sorted(slot.pop("rows"), key=lambda r: (r.get("disc") or 1, r.get("track") or 9999,
                                                       _alpha(r)))
        slot["paths"] = [r["path"] for r in rows]
        slot["discs"] = len({r.get("disc") or 1 for r in rows})
        slot["dur"] = round(slot["dur"])
        albums.append(slot)
    albums.sort(key=lambda a: a["title"].casefold())

    # ── ARTISTS, and the genre each one is filed under ────────────────
    # The owner: "put them in categories for what type of music per artist
    # as well alphabetical order and by artist too". Genre per artist is the
    # majority genre of their tracks.
    artist_map: dict[str, dict] = {}
    for t in tracks:
        name = (t.get("artist") or "").strip() or "Unknown artist"
        slot = artist_map.get(name.casefold())
        if slot is None:
            artist_map[name.casefold()] = slot = {
                "name": name, "count": 0, "art": t["art"], "genres": {}, "albums": {},
                "paths": [], "dur": 0.0, "plays": 0, "added": 0,
            }
        slot["count"] += 1
        slot["paths"].append(t["path"])
        slot["dur"] += float(t.get("duration") or 0)
        slot["plays"] += int(t.get("plays") or 0)
        slot["added"] = max(slot["added"], int(t.get("added") or 0))
        if not slot["art"] and t["art"]:
            slot["art"] = t["art"]
        slot["genres"][t["genre"]] = slot["genres"].get(t["genre"], 0) + 1
        if t["album"]:
            slot["albums"][t["album"]] = slot["albums"].get(t["album"], 0) + 1
    artists = []
    for slot in artist_map.values():
        gs = {k: v for k, v in slot["genres"].items() if k and k != "Untagged"}
        primary = max(gs.items(), key=lambda kv: kv[1])[0] if gs else "Untagged"
        artists.append({
            "name": slot["name"], "count": slot["count"], "art": slot["art"],
            "genre": primary, "albumCount": len(slot["albums"]),
            "albums": sorted(slot["albums"].keys(), key=str.casefold),
            "paths": slot["paths"], "dur": round(slot["dur"]), "plays": slot["plays"],
            "added": slot["added"],
        })
    artists.sort(key=lambda a: a["name"].casefold())

    genre_artists: dict[str, list] = defaultdict(list)
    for a in artists:
        genre_artists[a["genre"]].append(a["name"])
    genres = []
    for name in sorted(genre_map.keys(), key=str.casefold):
        rows = sorted(genre_map[name], key=_alpha)
        genres.append({
            "name": name, "count": len(rows),
            "artistCount": len(genre_artists.get(name, [])),
            "artists": genre_artists.get(name, [])[:40],
            "art": _mix_art(rows), "paths": [r["path"] for r in rows],
            "dur": round(sum(float(r.get("duration") or 0) for r in rows)),
        })
    kept = [t for t in tracks if t["kept"]]
    user = _user_mixes()
    for m in user:
        rows = [lib.get(p) or {} for p in m["paths"]]
        m["dur"] = round(sum(float(r.get("duration") or 0) for r in rows))
        m["art"] = _mix_art([{"art": usable_art(r.get("art") or "")} for r in rows])
    autos = _brained("for_list", tracks, lib) or [] if auto else []
    smart = []
    for d in _smart_defs():
        paths = _smart_eval(d, tracks)
        smart.append({"name": d["name"], "rules": d.get("rules") or [], "match": d.get("match") or "all",
                      "limit": d.get("limit") or 0, "sort": d.get("sort") or "added",
                      "paths": paths, "count": len(paths),
                      "art": _mix_art([lib.get(p) and {"art": usable_art(lib[p].get("art") or "")} or {}
                                       for p in paths[:40]])})
    hist = [h for h in _history(400) if h["path"] in lib]
    total_dur = sum(float(t.get("duration") or 0) for t in tracks)

    everything = {
        "tracks": tracks,
        "albums": albums,
        "artists": artists,
        "kept": kept,
        "genres": genres,
        # `mixes` keeps its old shape (autos + yours) for FloorPageMusic;
        # Media reads the split lists below.
        "mixes": autos + user,
        "autoMixesList": autos,
        "playlists": user,
        "smart": smart,
        "history": hist,
        "radio": _radio_rows(),
        "folders": [str(p) for p in _folders(cfg)],      # those that are there; folderCfg names all of them
        "away": _folders_away(cfg, lib),
        "folderCfg": _wanted(cfg),
        "ownFolder": str(_music_dir()),
        "albumCount": len(albums),
        "trackCount": len(tracks),
        "genreCount": len(genres),
        "artistCount": len(artists),
        "totalSec": round(total_dur),
        "lovedCount": sum(1 for t in tracks if t["loved"]),
        "playsTotal": sum(t["plays"] for t in tracks),
        "pending": pending,
        "notices": _safe.pending_notices([STATS]),      # a damaged file that was set aside: Media says so once
        "autoMixes": auto,
        "now": int(time.time()),
    }
    if "--parts" in sys.argv[2:]:
        _list_parts(everything)
    else:
        json.dump(everything, sys.stdout)


def _list_parts(o: dict) -> None:
    """The listing in lines of some 100 KB in a file, for a window that reads a few of them per frame: {key, rows}, then {rest},
    then {end}. The answer names the file and the listing (`sig`); a window that has that one already (`have=SIG`) gets no songs.
    `kept` and `mixes` are not in it: Media takes both from the other lists."""
    lines = []
    for key in ("tracks", "albums", "artists", "genres", "history"):
        rows, size = [], 0
        for r in o.pop(key):
            text = json.dumps(r)
            if rows and size + len(text) > 100_000:
                lines.append('{"key": "%s", "rows": [%s]}' % (key, ",".join(rows)))
                rows, size = [], 0
            rows.append(text)
            size += len(text)
        lines.append('{"key": "%s", "rows": [%s]}' % (key, ",".join(rows)))
    del o["kept"], o["mixes"]
    told = {"notices": o["notices"], "pending": o["pending"]}
    now = o.pop("now")
    lines.append(json.dumps({"rest": o}))
    h = hashlib.blake2b(digest_size=8)
    for x in lines:
        h.update(x.encode("utf-8", "surrogateescape"))
    sig = h.hexdigest()
    if "have=" + sig in sys.argv[2:]:
        json.dump({"ok": True, "same": True, **told}, sys.stdout)
        return
    lines.append(json.dumps({"rest": {"now": now}}))
    out = CACHE / "media-list.jsonl"
    tmp = CACHE / f"media-list.{os.getpid()}.tmp"
    tmp.write_text("\n".join(lines) + '\n{"end": true}\n', encoding="utf-8")
    tmp.replace(out)
    json.dump({"ok": True, "parts": str(out), "sig": sig}, sys.stdout)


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


def _own_presets(cfg: dict) -> dict:
    """The presets the person saved, in the shape of PRESETS. media.json has a list of ten bands under each name, or
    {bands, bass}. One that does not read is not offered, and it stays in the file as it is."""
    out = {}
    raw = cfg.get("eq_user_presets")
    for name, v in raw.items() if isinstance(raw, dict) else ():
        v = v if isinstance(v, dict) else {"bands": v}
        try:
            bands = [float(x) for x in v["bands"]]
            bass = float(v.get("bass") or 0)
        except (KeyError, TypeError, ValueError):
            continue
        if len(bands) == 10 and name not in PRESETS:
            out[name] = dict(bands=[_clampf(x, -12, 12) for x in bands], bass=_clampf(bass, 0, 100), enh=0.0, lim=None)
    return out


def _eq_state() -> dict:
    """Saved EQ state, tolerant of the old media.json (bands only)."""
    cfg = _load_cfg()
    name = str(cfg.get("eq_preset") or DEFAULT_PRESET)
    p = PRESETS.get(name) or _own_presets(cfg).get(name)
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


def _own_players() -> list[int]:
    """Every mpv that was started for our socket, whether it still answers there or not."""
    want, out = f"--input-ipc-server={SOCK}", []
    for ent in os.listdir("/proc"):
        if not ent.isdigit() or int(ent) == os.getpid():
            continue
        try:
            argv = Path(f"/proc/{ent}/cmdline").read_bytes().decode("utf-8", "surrogateescape").split("\0")
            dead = Path(f"/proc/{ent}/stat").read_text(errors="replace").rpartition(")")[2].split()[:1] == ["Z"]
        except OSError:
            continue
        if want in argv and not dead and any(Path(x).name == "mpv" for x in argv[:3]):
            out.append(int(ent))
    return out


def _kill_stale_players(but: int = 0) -> None:
    """Stop every mpv bound to our IPC socket (`but`: except this one). Unlinking the socket does not
    kill them — that is how a pile of headless players kept audio going with
    no window (owner, third time).
    It is over when they are gone, not when they were asked to go: one that hangs (its drive went away) went on beside the new
    player, and one that ended late took the socket of the new player with it."""
    for sig, wait in ((15, 1.5), (9, 1.5)):
        left = [p for p in _own_players() if p != but]
        for pid in left:
            try:
                os.kill(pid, sig)
            except OSError:
                pass
        end = time.monotonic() + wait
        while left and time.monotonic() < end:
            time.sleep(0.03)
            left = [p for p in _own_players() if p != but]
        if not left:
            break
    if not but:
        try:
            SOCK.unlink()
        except OSError:
            pass


def cmd_care() -> None:
    lib = _json_of(LIB)
    # app/media 2026-11-30: library.json is {path: record} (since _scan_library
    # was written). This read `lib["tracks"]`, which never exists, so Care
    # reported "0 songs · 0 kept · 0 missing" on every library.
    if isinstance(lib, dict) and not ("tracks" in lib or "songs" in lib):
        recs = [dict(v, path=k) for k, v in lib.items() if isinstance(v, dict)]
    elif isinstance(lib, dict):
        recs = lib.get("tracks") or lib.get("songs") or []
    else:
        recs = []
    if not isinstance(recs, list):
        recs = []
    noart = sum(1 for r in recs if not usable_art(str(r.get("art") or "")))
    untagged = sum(1 for r in recs if not (r.get("artist") and r.get("album")))
    nolen = sum(1 for r in recs if float(r.get("duration") or 0) <= 0)
    big = sum(int(r.get("size") or 0) for r in recs)
    fmts: dict = defaultdict(int)
    for r in recs:
        fmts[Path(str(r.get("path") or "")).suffix.lower().lstrip(".") or "?"] += 1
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
        "dups": [{"title": g[0]["title"], "artist": g[0]["artist"], "n": len(g),
                  "paths": [x["path"] for x in g]}
                 for g in dups[:30]],
        "noArt": noart, "untagged": untagged, "noLength": nolen, "bytes": big,
        "formats": dict(sorted(fmts.items(), key=lambda kv: -kv[1])),
    }, sys.stdout)


BRIDGE = Path(__file__).resolve().with_name("media-mpris.py")
BRIDGE_PID = CACHE / "media-mpris.pid"


def _pid_alive(pid: int, needle: str) -> bool:
    try:
        cmd = Path(f"/proc/{pid}/cmdline").read_bytes().replace(b"\0", b" ").decode("utf-8", "replace")
    except OSError:
        return False
    return needle in cmd


def _bridge_alive() -> bool:
    try:
        pid = int(BRIDGE_PID.read_text().strip() or 0)
    except (OSError, ValueError):
        return False
    return pid > 0 and _pid_alive(pid, "media-mpris.py")


def _start_bridge(new: bool = False) -> bool:
    """The MPRIS face of this player, so the bar, the flyout, the lock screen
    and the media keys can see and drive it. One per player; it exits by
    itself when mpv goes away."""
    if os.environ.get("NYXUS_MEDIA_NO_MPRIS") or not BRIDGE.is_file():
        return False
    for _ in range(40 if new else 0):       # the one of the player before is on its way out: it does not speak for this one
        if not _bridge_alive():
            break
        time.sleep(0.05)
    if _bridge_alive():
        return False
    subprocess.Popen([sys.executable, "-I", str(BRIDGE), str(SOCK)],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     stdin=subprocess.DEVNULL, start_new_session=True, env=os.environ.copy())
    return True


def _seek_when_ready(pos: float, wait: float = 4.0) -> None:
    t0 = time.time()
    while time.time() - t0 < wait:
        r = _mpv_ask([["get_property", "duration"]])
        if r and r.get(0):
            if pos < float(r[0]) - 2:          # a song that was heard to its end starts again
                _mpv_cmd(["seek", pos, "absolute"])
            return
        time.sleep(0.15)


NO_ANSWER = "The player does not answer. Try again in a moment."
PLAY_WAIT = 5.0       # seconds: a player that has not answered by then hangs
PLAY_LOCK = CACHE / "media-play.lock"


def _play_in_player(start: int) -> str | None:
    """Give the running player the list in PLAYLIST and start the song at `start`. Says what went wrong ("": nothing), or None
    when there is no player.
    `loadlist replace` starts song 1, and a jump sent beside it may come before the list is in. So everything goes over one
    connection, each step after the answer to the one before. The new songs go in beside the one that plays, that one is put
    right before the chosen song and taken out there: the player goes on to the chosen song in the same moment. No other song
    is heard, and one that cannot be opened never leads back to the old one, also when the list repeats."""
    end = time.monotonic() + PLAY_WAIT
    s = socket.socket(socket.AF_UNIX)
    s.settimeout(PLAY_WAIT)
    buf, n = b"", 0

    def ask(*cmd, must: bool = False):
        nonlocal buf, n
        n += 1
        s.settimeout(max(0.01, end - time.monotonic()))
        s.sendall((json.dumps({"command": cmd, "request_id": n}) + "\n").encode())
        while True:
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                try:
                    m = json.loads(line)
                except ValueError:
                    continue
                if m.get("request_id") == n:
                    if must and m.get("error") != "success":
                        raise ValueError(cmd[0])
                    return m.get("data") if m.get("error") == "success" else None
            left = end - time.monotonic()
            if left <= 0:
                raise TimeoutError
            s.settimeout(left)
            chunk = s.recv(65536)
            if not chunk:
                raise ConnectionError
            buf += chunk

    try:
        s.connect(str(SOCK))
        ask("get_property", "pid")            # one that hangs gets nothing it would do later, when nobody wants it any more
        ask("playlist-clear")                 # all but the one that plays
        old = ask("get_property", "playlist/0/id")
        ask("loadlist", str(PLAYLIST), "insert-at", 0, must=True)
        goes = False
        if old is not None:
            count = int(ask("get_property", "playlist-count") or 0)
            old_idx = count - 1
            if old_idx < 0 or ask("get_property", f"playlist/{old_idx}/id") != old:
                rows = ask("get_property", "playlist")
                old_idx = next((i for i, e in enumerate(rows or ()) if isinstance(e, dict) and e.get("id") == old), -1)
            if old_idx >= 0:
                target = max(0, min(start, max(0, count - 1)))
                if old_idx != target:
                    ask("playlist-move", old_idx, target + 1 if target > old_idx else target, must=True)
                goes = ask("get_property", "playlist-pos") in (target, target + 1)      # else the old one came to its end before this
                ask("playlist-remove", target, must=True)
        if not goes:
            ask("playlist-play-index", start, must=True)
        while ask("get_property", "playlist-playing-pos") in (None, -1) and not ask("get_property", "idle-active"):
            time.sleep(0.003)                 # until the old one is silent: not a moment of it when it was paused
        ask("set_property", "pause", False)
        return ""
    except (TimeoutError, BlockingIOError):
        return NO_ANSWER
    except ValueError:
        return "The player could not play this list."
    except OSError:                           # not there, or it ended just now
        return None
    finally:
        s.close()


def _last_session() -> dict:
    ses, at = _read_json(SESSION, {}), _read_json(SESSION_AT, {})
    if ses.get("list") and at.get("list") == ses["list"]:
        ses.update({k: at[k] for k in ("index", "pos") if k in at})
    return ses


def cmd_play() -> None:
    raw = sys.argv[2] if len(sys.argv) > 2 else sys.stdin.read()
    req = json.loads(raw)
    said = ""
    if req.get("resume"):
        ses = _last_session()
        req["paths"] = [str(p) for p in (ses.get("paths") or []) if p]
        req["start"] = max(0, min(int(ses.get("index") or 0), len(req["paths"]) - 1))
        req["pos"] = ses.get("pos") or 0
        req["shuffle"] = False
        way = int(req.get("step") or 0)           # 1: Next was pressed while no player runs, -1: Previous
        if way and req["paths"]:
            req["pos"] = 0
            req["start"] += way
            if req["start"] < 0:
                req["start"], said = 0, FIRST_SONG
            elif req["start"] >= len(req["paths"]):
                more, why = _more_songs(req["paths"])
                if not more:
                    json.dump({"ok": True, "said": why}, sys.stdout)
                    return
                req["paths"] += more
    else:
        _brained("note_source", req.get("source"))
    paths = [str(p) for p in (req.get("paths") or []) if p]
    start = int(req.get("start") or 0)
    pos = float(req.get("pos") or 0)
    if not paths:
        json.dump({"ok": False, "error": "nothing to play"}, sys.stdout)
        return
    start = max(0, min(start, len(paths) - 1))
    near = paths[start:start + 60] + paths[:60]
    if not any(_there(p) or os.path.isdir(os.path.dirname(p)) for p in near):        # the drive, not a song: the queue at hand stays
        json.dump({"ok": False, "error": _not_there(paths[start:] + paths[:start])}, sys.stdout)
        return
    if req.get("shuffle") and len(paths) > 1:
        import random
        head = paths[start]
        rest = paths[:start] + paths[start + 1 :]
        random.shuffle(rest)
        paths = [head] + rest
        start = 0
    CACHE.mkdir(parents=True, exist_ok=True)
    lock_fh = open(PLAY_LOCK, "a")            # one choice after the other: the last one wins
    fcntl.flock(lock_fh.fileno(), fcntl.LOCK_EX)
    try:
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
        why = _play_in_player(start)
        if why:
            json.dump({"ok": False, "error": why}, sys.stdout)
            return
        if why is not None:
            pid = (_mpv_ask([["get_property", "pid"]]) or {}).get(0)
            if isinstance(pid, int) and pid in _own_players():
                _kill_stale_players(but=pid)              # one that lost its socket to this one
            lock_fh.close()
            if not ee_live:
                _apply_eq_to_mpv(enabled, bands, plan)
            if pos > 1:
                _seek_when_ready(pos)
            _start_bridge()
            json.dump({"ok": True, "n": len(paths), "via": "ipc", **({"said": said} if said else {})}, sys.stdout)
            return
        _kill_stale_players()
        cfg = _load_cfg()
        rg = str(cfg.get("replaygain") or "no")
        argv = [
            "mpv", "--no-video", "--force-window=no",
            "--idle=yes", "--keep-open=no",
            # app/media 2026-11-30: our own MPRIS bridge (media-mpris.py) speaks
            # for this player on every machine. mpv-mpris is installed on the
            # Alienware (auto-loaded from /etc/mpv/scripts) and not on the MSI, so
            # the bar / lock / flyout saw the player on one machine only; loading
            # both would put it on the bus twice.
            "--load-scripts=no",
            f"--gapless-audio={'yes' if cfg.get('gapless', True) else 'no'}",
            "--prefetch-playlist=yes",
            f"--replaygain={rg if rg in ('track', 'album') else 'no'}",
            f"--volume={_volume(cfg)}",
            f"--speed={_clampf(cfg.get('speed') or 1, 0.5, 2.0, 1.0):g}",
            f"--input-ipc-server={SOCK}",
            f"--playlist-start={start}",
            "--title=Media",
            str(PLAYLIST),
        ]
        dev = str(cfg.get("device") or "auto")
        if dev != "auto":
            argv.insert(-1, f"--audio-device={dev}")
        if af:
            argv.insert(-1, f"--af={af}")
        if os.environ.get("NYXUS_MEDIA_AO"):          # tests: "null" so nothing is ever played out loud
            argv.insert(1, "--ao=" + os.environ["NYXUS_MEDIA_AO"])
        try:
            player = subprocess.Popen(
                argv,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
                env=os.environ.copy(),
            )
        except OSError as e:
            log_exc("media player", e)
            json.dump({"ok": False, "error": "The player (mpv) could not be started."}, sys.stdout)
            return
        for _ in range(200):                    # the bridge needs the socket to exist; and a choice made before it does would start a second player
            if SOCK.exists() or player.poll() is not None:
                break
            time.sleep(0.05)
        if player.poll() is not None and not SOCK.exists():
            json.dump({"ok": False, "error": "The player (mpv) ended as soon as it was started."}, sys.stdout)
            return
        for _ in range(40 if SOCK.exists() else 0):     # and the next choice writes PLAYLIST anew: this one has to be read by then
            r = _mpv_ask([["get_property", "playlist/0/filename"]])
            if r and r.get(0) != str(PLAYLIST):
                break
            time.sleep(0.05)
        lock_fh.close()
    finally:
        if not lock_fh.closed:
            lock_fh.close()
    if pos > 1:
        _seek_when_ready(pos)
    _start_bridge(new=True)
    json.dump({"ok": True, "n": len(paths), "via": "mpv", **({"said": said} if said else {})}, sys.stdout)


def cmd_stop() -> None:
    _mpv_cmd(["stop"])
    with _Locked("play"):
        _kill_stale_players()
    json.dump({"ok": True}, sys.stdout)


# ── the two ends of the queue (T-0279) ──────────────────────────────────────
# Every way to Next and Previous ends here: the window calls `ctl next`, and media-mpris.py (the bar, the media keys, the lock
# screen) does too, as soon as the player itself has nothing to go to. A press that does nothing says why.
GO_ON = 25                              # so many songs are put behind the last one
LAST_SONG = "That was the last song."
FIRST_SONG = "That is the first song."
NOT_PLAYING = "Nothing is playing yet. Start a song first."


def _volume(cfg: dict) -> int:
    """The volume the next player opens with. The player before 2.0 wrote a share (0.85), which is not 0 %."""
    v = cfg.get("volume")
    if isinstance(v, bool) or not isinstance(v, (int, float)) or not v > 0:
        return 80
    if isinstance(v, float) and v <= 1:
        v = v * 100
    return max(1, min(VOL_MAX, int(round(v))))


def _switch(key: str, default: bool) -> bool:
    """A switch of Settings."""
    v = (_safe.read_json(SETTINGS, validate=_is_dict, look=True)[0] or {}).get(key)
    return v if isinstance(v, bool) else default


def _is_stream(p) -> bool:
    return "://" in str(p)


def _there(p: str) -> bool:
    return _is_stream(p) or os.path.isfile(p)


def _not_there(paths: list[str]) -> str:
    """Why none of these songs can be played: their files are gone, or everything that was on that drive is."""
    p = paths[0]
    if os.path.isdir(os.path.dirname(p)):
        return f"“{Path(p).stem}” is not there any more." if len(set(paths)) == 1 else "These songs are not there any more."
    return "The music is not there. Is its drive plugged in?"


def _more_songs(queue: list[str]) -> tuple[list[str], str]:
    """What plays after the last song of `queue`: more of the library, what is like that song first, nothing twice.
    ([], the word to say) when there is nothing, or when it is switched off (Settings, Media, "Keep playing")."""
    if not _switch("app_media_keep_playing", True):
        return [], LAST_SONG
    have = set(queue)
    line = _brained("go_on", queue[-1] if queue else "", have, 8 * GO_ON)
    if not line:                        # nothing is worked out yet, or there are only short pieces and recordings: any of them will do
        import random
        line = [p for p in _read_json(LIB, {}) if p not in have]
        random.shuffle(line)
    out = []
    for p in line[:40 * GO_ON]:
        if _there(p):
            out.append(p)
            if len(out) == GO_ON:
                break
    if out or not line:
        return out, "" if out else LAST_SONG
    return [], LAST_SONG if os.path.isdir(os.path.dirname(line[0])) else LAST_SONG + " The rest of your music is not there. Is its drive plugged in?"


def _place(count: int) -> tuple[int, float]:
    """Where the queue of a player that came to rest stands: the song that was heard last, and how far (0 when it was heard to its end)."""
    ses = _last_session()
    i = ses.get("index")
    if not isinstance(i, int) or not 0 <= i < count or len(ses.get("paths") or []) != count:
        return max(0, count - 1), 0.0
    return i, _clampf(ses.get("pos"), 0, 1e9)


def _go(way: str) -> dict:
    """next · prev · play (the queue has ended: its song once more) · on (the last song has just ended by itself)"""
    if way == "next":
        did: dict = {}
        if _mpv_ask([["playlist-next", "weak"]], errors=did) is None:
            return {"ok": False, "error": NOT_PLAYING}
        if did.get(0) == "success":
            return {"ok": True}
        if not did:
            return {"ok": False, "error": NO_ANSWER}
    with _Locked("play"):
        props = ["playlist-pos", "playlist", "idle-active", "loop-playlist", "user-data/nyxus/hold"]
        did = {}
        # another press may have been here while this one waited
        r = _mpv_ask(([["playlist-next", "weak"]] if way == "next" else [["get_property", "pid"]]) + [["get_property", p] for p in props], 6.0, did)
        if r is None:
            return {"ok": False, "error": NOT_PLAYING}
        if way == "next" and did.get(0) == "success":
            return {"ok": True}
        if len(r) < 6 or not isinstance(r[2], list):
            return {"ok": False, "error": NO_ANSWER}
        queue = [str(e.get("filename") or "") for e in r[2] if isinstance(e, dict)]
        n, at, idle = len(queue), r[1] if isinstance(r[1], int) else -1, r[3] is True
        if not n:
            return {"ok": False, "error": NOT_PLAYING}
        if way in ("play", "prev") and (idle or at < 0):
            i, pos = _place(n)
            if not _there(queue[i]):
                return {"ok": False, "error": _not_there([queue[i]])}
            _mpv_ask([["playlist-play-index", i], ["set_property", "pause", False]])
            if way == "play" and pos > 1:
                _seek_when_ready(pos)
            return {"ok": True}
        if way == "play":
            _mpv_ask([["set_property", "pause", False]])
            return {"ok": True}
        if way == "prev":
            back = list(range(at - 1, -1, -1)) + (list(range(n - 1, at, -1)) if r[4] in ("inf", "yes", True) else [])
            i = next((i for i in back[:400] if _there(queue[i])), None)
            if i is not None:             # by its place: after `playlist-prev` mpv goes on backwards at the next file that is gone
                _mpv_ask([["playlist-play-index", i]])
                return {"ok": True}
            _mpv_ask([["seek", 0, "absolute"]])
            return {"ok": True, "said": FIRST_SONG if not back else "The songs before this one are not there any more."}
        if way == "on" and (not idle or r[5] is True):
            return {"ok": True}           # something plays already, or the sleep timer waits for this end
        if way == "on" and _is_stream(queue[-1]):
            return {"ok": True, "said": "The station has ended, or the connection to it was lost."}
        if way == "on" and not _switch("app_media_keep_playing", True):
            return {"ok": True}           # it ends where the person wants it to end; the window says it
        more, why = _more_songs(queue)
        if not more:
            return {"ok": True, "said": why}
        did = {}
        _mpv_ask([["loadfile", p, "append"] for p in more] + [["playlist-play-index", n]], 3.0, did)
        if did.get(len(more)) != "success":
            return {"ok": False, "error": "The player could not go on. Try again in a moment."}
        return {"ok": True, "more": len(more)}


def _word(text: str) -> None:
    """A short word on the screen, for a press that no window answers. The next one takes its place."""
    try:
        subprocess.Popen(["notify-send", "-a", "Media", "-i", "nyxus-media", "-t", "4000", "-h", "string:x-canonical-private-synchronous:nyxus-media",
                          "Media", text], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError as e:
        log_exc("media word", e)


def cmd_auto(on: bool) -> None:
    cfg = _load_cfg()
    cfg["auto_mixes"] = bool(on)
    err = _save_cfg(cfg)
    if err:
        return json.dump({"ok": False, "error": err}, sys.stdout)
    if not on:
        for p in MIX_DIR.glob("Auto · *.m3u8"):
            try:
                p.unlink()
            except OSError:
                pass
    json.dump({"ok": True, "autoMixes": bool(on)}, sys.stdout)


def _eq_reply(st: dict, plan: dict) -> dict:
    """What is saved. `based_on` is the preset it came from, also after a band was moved by hand (`changed`)."""
    cfg = _load_cfg()
    own = _own_presets(cfg)
    every = {**PRESETS, **own}
    base = st["preset"] if st["preset"] in every else str(cfg.get("eq_based_on") or "")
    p = every.get(base)
    same = p is not None and abs(st["bass"] - p["bass"]) < 0.5 and all(abs(x - y) < 0.05 for x, y in zip(st["bands"], p["bands"]))
    return {
        "enabled": st["enabled"], "preset": st["preset"],
        "bands": st["bands"], "bass": st["bass"], "enh": st["enh"],
        "headroom": plan["headroom"], "limiterGain": plan["lim_gain"],
        "protected": True,
        "freqs": EQ_FREQS,
        "labels": [(f"{f/1000:g}k" if f >= 1000 else f"{f:g}") for f in EQ_FREQS],
        "presets": list(every),
        "presetBass": {n: p["bass"] for n, p in every.items()},
        "presetList": [{"name": n, "own": n in own, "bands": [float(x) for x in p["bands"]], "bass": p["bass"]} for n, p in every.items()],
        "based_on": base if p else "", "changed": p is not None and not same,
        "saved": {"preset": st["preset"], "bands": st["bands"], "bass": st["bass"], "enabled": st["enabled"]},
    }


def _eq_output() -> dict:
    """The output the sound goes to: {state, name, label, port}. It only asks; nothing is changed or played."""
    def ask(*args):
        r = subprocess.run(["pactl", *args], capture_output=True, text=True, timeout=2, env={**os.environ, "LC_ALL": "C"})
        if r.returncode or not r.stdout.strip():
            raise ValueError(r.stderr.strip() or "no answer")
        return r.stdout.strip()
    try:
        name = ask("get-default-sink")
    except (OSError, ValueError, subprocess.TimeoutExpired) as e:
        return {"state": "unread", "why": f"The sound system did not say which output is in use ({type(e).__name__ if isinstance(e, subprocess.TimeoutExpired) else e})."}
    out = {"state": "ready", "name": name, "label": "", "port": ""}
    try:
        sink = next(x for x in json.loads(ask("-f", "json", "list", "sinks")) if x.get("name") == name)
        out.update(label=str(sink.get("description") or ""), port=str(sink.get("active_port") or ""))
    except (OSError, ValueError, AttributeError, StopIteration, subprocess.TimeoutExpired):
        pass                                             # the output is known, only not under a nicer name
    return out


def _eq_rule(out: dict) -> dict:
    """The preset Easy Effects loads by itself for this output, from its own rules."""
    if out["state"] != "ready":
        return {"state": "unread", "preset": "", "why": out["why"]}
    rules, bad = [], ""
    try:
        for f in sorted((Path.home() / ".local/share/easyeffects/autoload/output").glob("*.json")):
            try:
                r = json.loads(f.read_text())
                if r.get("device") == out["name"]:
                    rules.append((str(r.get("device-profile") or ""), str(r.get("preset-name") or "")))
            except (OSError, ValueError, AttributeError):
                bad = f"{f.name} could not be read."
    except OSError as e:
        bad = str(e)
    hit = [p for port, p in rules if port == out["port"]] or ([rules[0][1]] if len(rules) == 1 else [])
    if hit:
        return {"state": "ready", "preset": hit[0]}
    if rules:
        bad = bad or "There are several rules for this output, and which plug is in use is not known."
    return {"state": "unread", "preset": "", "why": bad} if bad else {"state": "none", "preset": ""}


def _eq_loaded() -> dict:
    """The preset Easy Effects says it loaded last for the output."""
    if not EE_SOCK.exists():
        return {"state": "none", "preset": "", "why": "Easy Effects is not running."}
    r = _ee_talk(["get_last_loaded_preset:output"], want_reply=True)
    if not r or r.startswith("error"):
        return {"state": "unread", "preset": "", "why": "Easy Effects did not say which preset it has loaded."}
    return {"state": "ready", "preset": r, "ours": r == EE_PRESET}


def _eq_heard(plan: dict) -> dict:
    """What the sound really goes through now, read back band by band, and whether it is what was saved. A curve that is not
    in effect must never look as if it were: what does not answer is unread, with `same` null."""
    on = plan["enabled"] and not plan["flat"]
    if EE_SOCK.exists():
        def ask(what):
            r = _ee_talk([f"get_property:output:equalizer:0:{what}"], want_reply=True)
            if r is None:
                raise ValueError("Easy Effects did not answer.")
            if r.startswith("error"):
                raise KeyError(what)
            return r
        try:
            off = ask("bypass").casefold() in ("true", "1")
            freqs = [float(ask(f"left:band{i}Frequency")) for i in range(10)]
            gains = [round(float(ask(f"left:band{i}Gain")), 2) for i in range(10)]
            head = float(ask("inputGain"))
        except KeyError:                                 # the loaded preset has no equalizer in it
            return {"state": "ready", "by": "easyeffects", "bands": None, "bypass": None, "same": False,
                    "why": "The loaded preset has no equalizer that can be read."}
        except ValueError as e:
            return {"state": "unread", "by": "easyeffects", "same": None, "why": str(e) if "answer" in str(e) else "Easy Effects gave no number for a band."}
        laid = all(abs(a - b) <= max(1, b * 0.02) for a, b in zip(freqs, EQ_FREQS))
        same = off if not on else (not off and laid and abs(head - plan["eq_gain"]) < 0.1 and all(abs(a - b) < 0.1 for a, b in zip(gains, plan["bands"])))
        return {"state": "ready", "by": "easyeffects", "freqs": freqs, "bands": gains, "bypass": off, "headroom": -head, "same": same}
    r = _mpv_ask([["get_property", "af"]])
    if r is None:
        return {"state": "none", "by": "", "same": None, "why": "Nothing is running that the equalizer works in."}
    if not isinstance(r.get(0), list):
        return {"state": "unread", "by": "player", "same": None, "why": "The player did not say what it plays through."}
    want = _eq_af(plan["enabled"], plan["bands"], plan)
    graphs = ["lavfi=[" + str((f.get("params") or {}).get("graph") or "") + "]" for f in r[0] if isinstance(f, dict)]
    return {"state": "ready", "by": "player", "same": graphs == ([want] if want else [])}


def cmd_eq_get() -> None:
    """eq-get: what is saved (`saved`, and the old fields), and apart from it what is loaded and heard, and on which output."""
    cfg = _load_cfg()
    st = _eq_state()
    plan = _plan_for(st)
    on_player = _mpv_cmd(["get_property", "pause"])
    out = _eq_reply(st, plan)
    out["applied"] = on_player or "eq_bands" in cfg or "eq_preset" in cfg
    out["onPlayer"] = on_player
    output = _eq_output()
    out.update(output=output, rule=_eq_rule(output), loaded=_eq_loaded(), heard=_eq_heard(plan))
    json.dump(out, sys.stdout)


def cmd_eq_preset() -> None:
    """eq-preset save NAME [replace] [JSON {bands, bass}]: keep the bands (else those that are set) under a name of one's own.
    A name that is there already is only written over with `replace`; the built-in ones never are."""
    a = sys.argv[2:]
    name = " ".join(a[1].split())[:60] if len(a) > 1 else ""
    given = next((x for x in a[2:] if x.lstrip().startswith("{")), "{}")
    if a[:1] != ["save"] or not name:
        return json.dump({"ok": False, "error": "eq-preset save NAME [replace] [JSON]"}, sys.stdout)
    if name.casefold() in {n.casefold() for n in (*PRESETS, "Custom")}:
        return json.dump({"ok": False, "exists": True, "error": f"“{name}” is a built-in preset. Choose another name."}, sys.stdout)
    CACHE.mkdir(parents=True, exist_ok=True)
    with open(EQ_LOCK, "a") as fh:
        fcntl.flock(fh.fileno(), fcntl.LOCK_EX)
        cfg, st = _load_cfg(), _eq_state()
        try:
            req = json.loads(given)
            bands = [_clampf(float(x), -12, 12) for x in req.get("bands") or st["bands"]]
            bass = _clampf(req["bass"] if req.get("bass") is not None else st["bass"], 0, 100)
            if len(bands) != 10:
                raise ValueError("ten bands are needed")
        except (ValueError, TypeError, AttributeError) as e:
            return json.dump({"ok": False, "error": str(e)}, sys.stdout)
        raw = cfg.get("eq_user_presets")
        own = dict(raw) if isinstance(raw, dict) else {}
        if raw is not None and not isinstance(raw, dict):
            return json.dump({"ok": False, "error": "Your presets in media.json could not be read. Nothing was changed."}, sys.stdout)
        if name in own and "replace" not in a[2:]:
            return json.dump({"ok": False, "exists": True, "error": f"There is a preset called “{name}” already."}, sys.stdout)
        own[name] = {"bands": bands, "bass": bass} if bass else bands      # the engine reads a plain list
        cfg["eq_user_presets"] = own
        if bands == st["bands"] and bass == st["bass"]:
            cfg["eq_preset"] = cfg["eq_based_on"] = name
        err = _save_cfg(cfg)
    if err:
        return json.dump({"ok": False, "error": err}, sys.stdout)
    st = _eq_state()
    json.dump({**_eq_reply(st, _plan_for(st)), "ok": True, "name": name}, sys.stdout)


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
        # EasyEffects 8.3.3 reads BOTH channel blocks even with split-channels off; a preset
        # without "right" fails with "key 'right' not found" (red bar at login, 12-12).
        "right": copy.deepcopy(left),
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
    """eq-set JSON {enabled, preset, bands, bass, applyPreset} or {"back": true}: back to the preset the bands came from."""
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
        every = {**PRESETS, **_own_presets(cfg)}
        came = old["preset"] if old["preset"] in every else str(cfg.get("eq_based_on") or "")
        if req.get("back"):
            if came not in every:
                raise ValueError("There is no preset to go back to.")
            preset, enabled = came, bool(req.get("enabled", old["enabled"]))
        apply_preset = bool(req.get("applyPreset") or req.get("back")) and preset in every
        if apply_preset:
            p = every[preset]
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
        cfg.pop("ee_system_preset", None)      # Media's chain is the one loaded now
        cfg["eq_preset"] = preset
        cfg["eq_based_on"] = preset if preset in every else came
        cfg["eq_bands"] = bands
        cfg["eq_bass"] = st["bass"]
        cfg["eq_enh"] = enh
        cfg["eq_lim"] = list(lim) if lim else None
        err = _save_cfg(cfg)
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
    out.update({"ok": not err, "applied": applied, "applyPreset": bool(req.get("applyPreset")),
                "error": err})
    json.dump(out, sys.stdout)


def cmd_genre_stat() -> None:
    """How far the genre derivation has got. Drives the UI's progress line."""
    cfg = _load_cfg()
    lib = _scan_library(cfg)
    known = _artist_genres()
    arts = {a.casefold() for a in _genre_artists(lib)}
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


def _mpv_ask(cmds: list[list], wait: float = 1.0, errors: dict | None = None) -> dict | None:
    """Send several commands on one connection, return {index: data} or None if no player. After `wait` seconds what has not
    been answered is missing from it (None is an answer: the player does not know). `errors` gets the player's word on each:
    "success", or why not."""
    try:
        s = socket.socket(socket.AF_UNIX)
        s.settimeout(max(0.8, wait))
        s.connect(str(SOCK))
    except OSError:
        return None
    out: dict = {}
    try:
        for i, c in enumerate(cmds):
            s.sendall((json.dumps({"command": c, "request_id": i + 1}) + "\n").encode())
        buf = b""
        t0 = time.time()
        while len(out) < len(cmds) and time.time() - t0 < wait:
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
                    if errors is not None:
                        errors[rid - 1] = str(m.get("error"))
    finally:
        s.close()
    return out


def _queue_rows(key: str, songs: list, ids: list | None = None) -> dict:
    """Every song of the queue under `key`, and what this list is called. A window that asks every second says which one it
    has (`have=<queueSig>`) and gets the songs again only when they changed: 10,000 of them are no small answer."""
    ids = ids or []
    sig = hashlib.blake2b("\n".join(songs + ids).encode("utf-8", "surrogateescape"), digest_size=8).hexdigest()
    return {"queueSig": sig} if "have=" + sig in sys.argv[2:] else {"queueSig": sig, key: songs, "ids": ids}


def _queue_ids(entries, pid) -> list[str]:
    """The player's own name for each place in its queue: it stays with the song when others come and go, and two copies of
    one song have two. The player's pid is part of it, since each player counts from 1. Empty when the player gives none."""
    ids = [e.get("id") for e in (entries or []) if isinstance(e, dict)]
    return [f"{pid}.{i}" for i in ids] if pid and None not in ids else []


def _queue_places(rest: list[str]) -> list[int | None]:
    """Places in the queue as `ctl` takes them: `N`, or `N@ID` for the song the player calls ID, wherever it stands by now
    (None: it is gone)."""
    now: dict[str, int] = {}
    if any("@" in x for x in rest):
        r = _mpv_ask([["get_property", "playlist"], ["get_property", "pid"]]) or {}
        now = {name: i for i, name in enumerate(_queue_ids(r.get(0), r.get(1)))}
    return [now.get(x.split("@", 1)[1]) if "@" in x else int(x) for x in rest]


def cmd_status() -> None:
    """status [full] [have=SIG [count=N]]

    With `count`, a queue that still has N songs is taken to be the one called SIG: the player writes the whole list anew each
    time it is asked for it, and at 27,000 songs that is 4 MB a second. {"busy": true}: there is a player, but it had no time
    to answer. That must never look like an empty queue: the window would drop its 27,000 songs and take them in again (T-0169)."""
    arg = {k: v for k, _, v in (a.partition("=") for a in sys.argv[2:])}
    props = ["pause", "time-pos", "duration", "volume", "mute", "playlist-pos", "playlist-count",
             "loop-playlist", "loop-file", "media-title", "metadata", "path", "idle-active", "playlist",
             "speed", "audio-device", "replaygain", "gapless-audio", "demuxer-cache-duration", "pid"]
    list_at, pid_at = props.index("playlist"), props.index("pid")
    first = [i for i in range(len(props)) if i != list_at]
    got = _mpv_ask([["get_property", props[i]] for i in first], 2.0)
    r = None if got is None else {first[n]: v for n, v in got.items()}
    kept = False
    if r is not None:
        busy = len(r) < len(first)
        kept = bool(arg.get("have")) and arg.get("count") == str(r.get(6) or 0) and int(r.get(6) or 0) > 0
        if not busy and not kept:
            songs = _mpv_ask([["get_property", "playlist"], ["get_property", "pid"]], 6.0)
            if songs is None or 0 not in songs or 1 not in songs:
                busy = True
            else:
                r[list_at], r[pid_at] = songs[0], songs[1]
        if busy:
            json.dump({"alive": True, "busy": True}, sys.stdout)
            return
    if r is None or (r.get(12) is True and not r.get(6)):      # no player, or one that was stopped and has no queue
        # Nothing playing: say what the last session was, so the window can
        # offer to pick up where it left off (Apple Music / Spotify do).
        ses = _last_session()
        sp = [str(p) for p in (ses.get("paths") or []) if p]
        si = max(0, min(len(sp) - 1, int(ses.get("index") or 0))) if sp else 0
        json.dump({"alive": False, "session": {
            "count": len(sp), "index": si, "pos": float(ses.get("pos") or 0),
            "path": sp[si] if sp else "", **_queue_rows("paths", sp)}}, sys.stdout)
        return
    if "full" in sys.argv[2:]:
        _start_bridge()                     # a player started before this build has none
    md0 = r.get(10) if isinstance(r.get(10), dict) else {}
    extra = {"speed": r.get(14) or 1, "device": r.get(15) or "auto",
             "replaygain": r.get(16) or "no", "gapless": r.get(17) or "weak",
             "album": md0.get("album") or md0.get("ALBUM") or "",
             "stream": str(r.get(11) or "").startswith(("http://", "https://")),
             "bridge": _bridge_alive()}
    g = lambda i: r.get(i)
    md = g(10) if isinstance(g(10), dict) else {}
    lp, lf = g(7), g(8)
    loop = "one" if lf in (True, "inf", "yes") else ("all" if lp in ("inf", "yes", True) else "off")
    if g(12) is True:                       # the queue came to its end: what "play" starts now
        i, at = _place(int(g(6) or 0))
        extra["session"] = {"count": int(g(6) or 0), "index": i, "pos": at, "path": str((_mpv_ask([["get_property", f"playlist/{i}/filename"]]) or {}).get(0) or "")}
    json.dump({
        "alive": True, "paused": g(0) is True, "pos": g(1) or 0, "dur": g(2) or 0,
        "volume": g(3) if g(3) is not None else 100, "mute": g(4) is True,
        "index": g(5) if g(5) is not None else -1, "count": g(6) or 0, "loop": loop,
        "title": g(9) or "", "artist": md.get("artist") or md.get("ARTIST") or "",
        "path": g(11) or "", "idle": g(12) is True,
        **({"queueSig": arg["have"]} if kept else
           _queue_rows("playlist", [str(e.get("filename") or "") for e in (g(13) or []) if isinstance(e, dict)], _queue_ids(g(13), g(19)))),
        **extra,
    }, sys.stdout)


def cmd_ctl() -> None:
    """ctl <op> [arg...]: toggle play pause next prev seek-abs S seek-rel S volume N mute
    shuffle on|off loop off|one|all play-index N remove-index N... move N N append PATH...
    hold on|off (the queue ends where it ends: a sleep timer waits for it)
    N is a row of the queue, or N@ID (see _queue_places). `tell` at the end of next, prev, play, toggle, on: what there is to
    say comes as a notification, for a press that no window answers."""
    a = sys.argv[2:]
    if not a:
        json.dump({"ok": False, "error": "no command"}, sys.stdout)
        return
    op, rest = a[0], a[1:]
    if op in ("toggle", "play") and (_mpv_ask([["get_property", "idle-active"]]) or {}).get(0) is True:
        op = "again"
    if op in ("next", "prev", "on", "again"):
        out = _go("play" if op == "again" else op)
        if rest[-1:] == ["tell"] and (out.get("said") or out.get("error")):
            _word(out.get("said") or out["error"])
        json.dump(out, sys.stdout)
        return
    cmds: list[list] = []
    try:
        if op == "toggle":
            cmds = [["cycle", "pause"]]
        elif op == "play":
            cmds = [["set_property", "pause", False]]
        elif op == "pause":
            cmds = [["set_property", "pause", True]]
        elif op == "seek-abs":
            cmds = [["seek", max(0.0, float(rest[0])), "absolute"]]
        elif op == "seek-rel":
            cmds = [["seek", float(rest[0]), "relative"]]
        elif op == "volume":
            v = max(0, min(VOL_MAX, int(round(float(rest[0])))))
            cmds = [["set_property", "volume", v]]
            cfg = _load_cfg(); cfg["volume"] = v; _save_cfg(cfg)   # the next session opens here
        elif op == "mute":
            cmds = [["cycle", "mute"]]
        elif op == "shuffle":
            cmds = [["playlist-unshuffle"]]
            if rest[:1] == ["on"]:                  # the song that plays goes to the top, or all that land before it are never heard
                r = _mpv_ask([["playlist-shuffle"], ["get_property", "playlist-pos"]])
                cmds = [["playlist-move", r[1], 0]] if r and isinstance(r.get(1), int) and r[1] > 0 else [["get_property", "pid"]]
            cfg = _load_cfg(); cfg["shuffle"] = rest[:1] == ["on"]; _save_cfg(cfg)   # MPRIS Shuffle reads this
        elif op == "loop":
            m = rest[0] if rest else "off"
            cmds = [["set_property", "loop-file", "inf" if m == "one" else "no"],
                    ["set_property", "loop-playlist", "inf" if m == "all" else "no"]]
        elif op == "play-index":
            cmds = [["playlist-play-index", i] for i in _queue_places([rest[0]]) if i is not None]
        elif op == "remove-index":
            # off the QUEUE only; the files are never touched. The last one first: each one that goes moves up all after it.
            at = {i for i in _queue_places([rest[0], *rest[1:]]) if i is not None}
            cmds = [["playlist-remove", i] for i in sorted(at, reverse=True)]
            if cmds and cmds[-1][1] < 0:
                raise ValueError("no such song")
        elif op == "append":
            files = [x for x in rest if Path(x).is_file() or re.match(r"^https?://", x)]
            if not files:
                json.dump({"ok": False, "error": "no playable files"}, sys.stdout)
                return
            cmds = [["loadfile", f, "append-play"] for f in files]
        # ── app/media 2026-11-30 ──
        elif op == "insert-next":
            # mpv >= 0.38: insert-next puts each right after the playing one,
            # so they go in reverse to come out in order.
            files = [x for x in rest if Path(x).is_file() or re.match(r"^https?://", x)]
            if not files:
                json.dump({"ok": False, "error": "no playable files"}, sys.stdout)
                return
            cmds = [["loadfile", f, "insert-next"] for f in reversed(files)]
        elif op == "move":
            # Final position semantics (row i ends up at row j). mpv's own
            # playlist-move targets the entry BEFORE which it lands.
            i, j = _queue_places([rest[0], rest[1]])
            cmds = [] if i is None or j is None else [["playlist-move", i, j + 1 if j > i else j]]
        elif op == "clear":
            cmds = [["playlist-clear"]]           # everything but the playing song
        elif op == "stop":
            cmds = [["stop"]]
        elif op == "speed":
            v = _clampf(rest[0], 0.5, 2.0, 1.0)
            cmds = [["set_property", "speed", v]]
            cfg = _load_cfg(); cfg["speed"] = v; _save_cfg(cfg)
        elif op == "device":
            cmds = [["set_property", "audio-device", rest[0] or "auto"]]
            cfg = _load_cfg(); cfg["device"] = rest[0] or "auto"; _save_cfg(cfg)
        elif op == "replaygain":
            m = rest[0] if rest and rest[0] in ("track", "album") else "no"
            cmds = [["set_property", "replaygain", m]]
            cfg = _load_cfg(); cfg["replaygain"] = m; _save_cfg(cfg)
        elif op == "gapless":
            on = rest[:1] != ["off"]
            cmds = [["set_property", "gapless-audio", "yes" if on else "no"]]
            cfg = _load_cfg(); cfg["gapless"] = on; _save_cfg(cfg)
        elif op == "hold":
            cmds = [["set_property", "user-data/nyxus/hold", rest[:1] == ["on"]]]
        elif op == "mute-set":
            cmds = [["set_property", "mute", rest[:1] == ["on"]]]
    except (IndexError, ValueError):
        json.dump({"ok": False, "error": "bad argument"}, sys.stdout)
        return
    if not cmds and op not in ("play-index", "remove-index", "move"):       # of these the song may be gone: nothing to do
        json.dump({"ok": False, "error": "unknown command"}, sys.stdout)
        return
    r = _mpv_ask(cmds)
    if r is None:
        # A setting the next session opens with is not an error when nothing
        # plays: it is saved (above) and the player picks it up at start.
        if op in ("speed", "device", "replaygain", "gapless", "volume", "shuffle"):
            json.dump({"ok": True, "saved": True}, sys.stdout)
        else:
            json.dump({"ok": False, "error": NOT_PLAYING}, sys.stdout)
    else:
        json.dump({"ok": True}, sys.stdout)


def cmd_prefs() -> None:
    cfg = _load_cfg()
    json.dump({"speed": _clampf(cfg.get("speed") or 1, 0.5, 2.0, 1.0), "device": cfg.get("device") or "auto",
               "replaygain": cfg.get("replaygain") or "no", "gapless": cfg.get("gapless", True) is not False,
               "volume": _volume(cfg), "shuffle": bool(cfg.get("shuffle"))}, sys.stdout)


def cmd_devices() -> None:
    """Outputs the player can send to: [{name, description}]. From the running
    player when there is one; otherwise mpv is asked to LIST them (it prints
    and exits -- nothing is opened, nothing plays)."""
    r = _mpv_ask([["get_property", "audio-device-list"], ["get_property", "audio-device"]])
    rows, cur = [], str(_load_cfg().get("device") or "auto")
    if r is not None and isinstance(r.get(0), list):
        rows = [{"name": str(d.get("name") or ""), "description": str(d.get("description") or "")}
                for d in r[0] if isinstance(d, dict)]
        cur = str(r.get(1) or cur)
    else:
        try:
            out = subprocess.run(["mpv", "--audio-device=help", "--no-config"], capture_output=True,
                                 text=True, timeout=6).stdout
        except (OSError, subprocess.TimeoutExpired):
            out = ""
        for line in out.splitlines():
            m = re.match(r"\s*'([^']+)'\s*\((.*)\)\s*$", line)
            if m:
                rows.append({"name": m.group(1), "description": m.group(2)})
    # Only the ways audio really leaves this machine: PipeWire nodes and auto.
    keep = [d for d in rows if d["name"] == "auto" or d["name"].startswith("pipewire")]
    json.dump({"ok": True, "devices": keep or rows, "current": cur}, sys.stdout)


# ── Easy Effects system presets: SHOWN and SWITCHED, never written ───────────
# the owner's approved "nyxus-deep-bass" preset is his (memory deep-bass-sound):
# this app may load it or another preset by name, and it never writes, renames
# or deletes any file but its own nyxus-media-eq.json.
LOCKED_PRESETS = {"nyxus-deep-bass"}


def cmd_ee_presets() -> None:
    names: dict = {}
    for d in EE_DIRS:
        if d.is_dir():
            for p in sorted(d.glob("*.json")):
                if p.stem.startswith("nyxus-media-eq-"):      # old test copies
                    continue
                names.setdefault(p.stem, str(p))
    cfg = _load_cfg()
    json.dump({
        "ok": True, "running": EE_SOCK.exists(),
        "presets": [{"name": n, "locked": n in LOCKED_PRESETS, "ours": n == EE_PRESET}
                    for n in sorted(names, key=str.casefold)],
        "active": cfg.get("ee_system_preset") or "",
    }, sys.stdout)


def cmd_ee_load() -> None:
    name = sys.argv[2] if len(sys.argv) > 2 else ""
    known = set()
    for d in EE_DIRS:
        if d.is_dir():
            known |= {p.stem for p in d.glob("*.json")}
    if name not in known:
        return json.dump({"ok": False, "error": "No Easy Effects preset by that name."}, sys.stdout)
    if _ee_talk([f"load_preset:output:{name}"]) is None:
        return json.dump({"ok": False, "error": "Easy Effects is not running."}, sys.stdout)
    cfg = _load_cfg()
    cfg["ee_system_preset"] = "" if name == EE_PRESET else name
    _save_cfg(cfg)
    json.dump({"ok": True, "active": name}, sys.stdout)


def cmd_ensure_bridge() -> None:
    alive = _mpv_ask([["get_property", "pause"]]) is not None
    json.dump({"ok": True, "player": alive, "started": _start_bridge() if alive else False,
               "bridge": _bridge_alive()}, sys.stdout)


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
    start = str(_music_dir()) + "/"
    if kind == "folder":
        cmd = ["zenity", "--file-selection", "--directory", "--title=Add a music folder", "--filename=" + start]
    elif kind == "library":
        cmd = ["zenity", "--file-selection", "--directory", "--title=Add a folder to the library", "--filename=" + start]
    elif kind == "playlist":
        cmd = ["zenity", "--file-selection", "--multiple", "--separator=\n", "--title=Import playlists",
               "--filename=" + start, "--file-filter=Playlists | *.m3u *.m3u8 *.pls"]
    elif kind == "save":
        nm = sys.argv[3] if len(sys.argv) > 3 else "Playlist"
        cmd = ["zenity", "--file-selection", "--save", "--confirm-overwrite", "--title=Export playlist",
               "--filename=" + str(Path.home() / f"{_safe_name(nm)}.m3u8")]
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


def _said(kind, e, tb) -> None:
    """A save that was refused ends the command with the sentence, also as a notification: hearts and counts read no answer."""
    if not issubclass(kind, NotSaved):
        return sys.__excepthook__(kind, e, tb)
    _safe.tell("Media", str(e))
    json.dump({"ok": False, "error": str(e)}, sys.stdout)


if __name__ == "__main__":
    sys.excepthook = _said
    op = sys.argv[1] if len(sys.argv) > 1 else "list"
    if op == "eq-get":
        cmd_eq_get()
    elif op == "eq-set":
        cmd_eq_set()
    elif op == "eq-preset":
        cmd_eq_preset()
    elif op == "play":
        cmd_play()
    elif op == "stop":
        cmd_stop()
    elif op == "look":
        cmd_look()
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
    elif op == "enrich":
        cmd_enrich()
    elif op == "ack-notices":
        _safe.ack_notices(sys.argv[2:])
        json.dump({"ok": True}, sys.stdout)
    elif op == "love":
        _kept(cmd_love)
    elif op == "rate":
        _kept(cmd_rate)
    elif op == "edit":
        _kept(cmd_edit)
    elif op == "played":
        cmd_played()                       # nobody reads this answer: _said tells it
    elif op == "heard":
        cmd_heard()
    elif op == "history-clear":
        _kept(cmd_history_clear)
    elif op == "pl":
        cmd_pl()
    elif op == "smart":
        cmd_smart()
    elif op == "radio":
        cmd_radio()
    elif op == "folders":
        cmd_folders()
    elif op == "lyrics":
        cmd_lyrics()
    elif op == "info":
        cmd_info()
    elif op == "devices":
        cmd_devices()
    elif op == "ee-presets":
        cmd_ee_presets()
    elif op == "ee-load":
        cmd_ee_load()
    elif op == "ensure-bridge":
        cmd_ensure_bridge()
    elif op == "prefs":
        cmd_prefs()
    elif op in ("home", "refresh", "mixes", "mix", "songs", "rows", "top", "more", "name", "music", "upnext", "library", "covers"):
        try:
            _brain()
        except Exception as e:                  # a file of the app is missing or damaged: said, not guessed around
            log_exc("media brain", e)
            json.dump({"ok": False, "state": "unread", "error": f"A part of Media could not be loaded: {e}"}, sys.stdout)
        else:
            _kept(_brain().COMMANDS[op])
    else:
        cmd_list()
