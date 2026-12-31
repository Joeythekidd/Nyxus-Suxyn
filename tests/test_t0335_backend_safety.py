#!/usr/bin/env python3
"""T-0335 backend safety tests:
  - PRP-0475: viewer-io.py repeating save timer + _STOPPED / _check_stop() never misses a deadline
  - PRP-0509: media-io.py + media-brain.py explicit artist tag provenance + pure-Python WAV tag/format parser
  - PRP-0502: editor-io.py never silently replaces damaged UTF-8 BOM or UTF-16 BOM bytes with U+FFFD

Run: python3 -B -m unittest -v tests/test_t0335_backend_safety.py
"""
from __future__ import annotations

import codecs
import importlib.util
import io
import json
import os
import shutil
import signal
import sqlite3
import struct
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parent.parent
QS = ROOT / "quickshell"


def _load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, str(path))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _syncsafe(n: int) -> bytes:
    return bytes(((n >> 21) & 0x7F, (n >> 14) & 0x7F, (n >> 7) & 0x7F, n & 0x7F))


def _make_flac(
    path: Path,
    tags: dict[str, str],
    sample_rate: int = 44100,
    channels: int = 2,
    bits: int = 16,
    total_samples: int = 44100 * 3,
) -> None:
    """Write a minimal spec-compliant FLAC file with STREAMINFO and VORBIS_COMMENT blocks."""
    # STREAMINFO (34 bytes): min/max block size (4096), min/max frame size (0),
    # 64-bit packed rate(20) | (ch-1)(3) | (bits-1)(5) | total_samples(36), 16-byte MD5.
    packed = (
        ((sample_rate & 0xFFFFF) << 44)
        | (((channels - 1) & 0x7) << 41)
        | (((bits - 1) & 0x1F) << 36)
        | (total_samples & 0xFFFFFFFFF)
    )
    streaminfo = (
        struct.pack(">HH", 4096, 4096)
        + b"\x00\x00\x00"
        + b"\x00\x00\x00"
        + packed.to_bytes(8, "big")
        + b"\x00" * 16
    )
    assert len(streaminfo) == 34

    vendor = b"nyxus-test"
    vc = bytearray()
    vc += struct.pack("<I", len(vendor)) + vendor
    vc += struct.pack("<I", len(tags))
    for k, v in tags.items():
        entry = f"{k}={v}".encode("utf-8")
        vc += struct.pack("<I", len(entry)) + entry

    def blk(btype: int, payload: bytes, last: bool) -> bytes:
        hdr = ((1 if last else 0) << 31) | ((btype & 0x7F) << 24) | (len(payload) & 0xFFFFFF)
        return hdr.to_bytes(4, "big") + payload

    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"fLaC" + blk(0, streaminfo, last=False) + blk(4, bytes(vc), last=True))


def _riff_chunk(cid: bytes, payload: bytes) -> bytes:
    pad = b"\x00" if (len(payload) & 1) else b""
    return cid + struct.pack("<I", len(payload)) + payload + pad


def _make_list_info(entries: list[tuple[bytes, bytes]]) -> bytes:
    body = bytearray(b"INFO")
    for sid, raw_val in entries:
        body += _riff_chunk(sid, raw_val)
    return _riff_chunk(b"LIST", bytes(body))


def _make_id3v23(frames: list[tuple[str, str]], apic: tuple[str, bytes] | None = None) -> bytes:
    """Build a valid ID3v2.3 tag block with UTF-8 text frames and optional APIC cover."""
    body = bytearray()
    for fid, text in frames:
        # Encoding 3 (UTF-8) works cleanly across ID3v2.3/2.4 in _id3_text
        payload = b"\x03" + text.encode("utf-8")
        body += fid.encode("ascii") + struct.pack(">I", len(payload)) + b"\x00\x00" + payload
    if apic is not None:
        mime, img_bytes = apic
        payload = b"\x00" + mime.encode("ascii") + b"\x00" + b"\x03" + b"cover\x00" + img_bytes
        body += b"APIC" + struct.pack(">I", len(payload)) + b"\x00\x00" + payload
    return b"ID3\x03\x00\x00" + _syncsafe(len(body)) + bytes(body)


def _make_wav(
    path: Path,
    *,
    sample_rate: int = 44100,
    channels: int = 2,
    bits: int = 16,
    duration_s: float = 2.0,
    info_entries: list[tuple[bytes, bytes]] | None = None,
    id3_blob: bytes | None = None,
    id3_chunk_id: bytes = b"id3 ",
    trailing_tags: bool = True,
) -> None:
    """Build a real RIFF/WAVE PCM file with optional LIST/INFO and id3/ID3 chunks."""
    block_align = channels * (bits // 8)
    byte_rate = sample_rate * block_align
    fmt_payload = struct.pack("<HHIIHH", 1, channels, sample_rate, byte_rate, block_align, bits)
    data_len = int(round(byte_rate * duration_s))
    # Align to sample frame boundary
    data_len -= data_len % block_align
    data_payload = b"\x00" * data_len

    tag_chunks = b""
    if info_entries:
        tag_chunks += _make_list_info(info_entries)
    if id3_blob:
        tag_chunks += _riff_chunk(id3_chunk_id, id3_blob)

    chunks = _riff_chunk(b"fmt ", fmt_payload)
    if trailing_tags:
        chunks += _riff_chunk(b"data", data_payload) + tag_chunks
    else:
        chunks += tag_chunks + _riff_chunk(b"data", data_payload)

    riff = b"RIFF" + struct.pack("<I", 4 + len(chunks)) + b"WAVE" + chunks
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(riff)


def _tiny_png_bytes() -> bytes:
    from PIL import Image

    buf = io.BytesIO()
    Image.new("RGB", (8, 8), (30, 120, 210)).save(buf, "PNG")
    return buf.getvalue()


class TestPRP0475ViewerSaveTimeLimit(unittest.TestCase):
    """PRP-0475: Photo editor save time limit must never be lost."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="t0335-vio-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.vio = _load_module("viewer_io_t0335", QS / "viewer-io.py")
        self.addCleanup(self._disarm)

    def _disarm(self):
        self.vio._clock_off()
        signal.signal(signal.SIGALRM, signal.SIG_DFL)
        signal.signal(signal.SIGTERM, signal.SIG_DFL)

    def test_clock_arms_repeating_itimer_and_clock_off_disarms(self):
        old_env = os.environ.get("NYXUS_PHOTOS_SAVE_LIMIT")
        os.environ["NYXUS_PHOTOS_SAVE_LIMIT"] = "0.5"
        try:
            self.vio._clock()
            rem, interval = signal.getitimer(signal.ITIMER_REAL)
            self.assertGreater(rem, 0.0)
            self.assertGreaterEqual(interval, 0.02)
            self.assertLessEqual(interval, 0.1)
            self.assertFalse(self.vio._STOPPED)
        finally:
            self.vio._clock_off()
            if old_env is None:
                os.environ.pop("NYXUS_PHOTOS_SAVE_LIMIT", None)
            else:
                os.environ["NYXUS_PHOTOS_SAVE_LIMIT"] = old_env

        self.assertEqual(signal.getitimer(signal.ITIMER_REAL), (0.0, 0.0))
        self.assertFalse(self.vio._STOPPED)

    def test_swallowed_first_sigalrm_triggers_second_sigalrm_and_sets_flag(self):
        old_env = os.environ.get("NYXUS_PHOTOS_SAVE_LIMIT")
        os.environ["NYXUS_PHOTOS_SAVE_LIMIT"] = "0.06"
        try:
            self.vio._clock()
            first_caught = False
            deadline = time.monotonic() + 1.5
            try:
                while time.monotonic() < deadline:
                    time.sleep(0.01)
            except self.vio._Stop:
                first_caught = True
            self.assertTrue(first_caught, "First SIGALRM must raise _Stop")
            self.assertTrue(self.vio._STOPPED, "_STOPPED must be True after _stop runs")

            # Even if a C/Pillow callback swallows the first _Stop, the repeating timer
            # MUST fire again shortly afterward and raise _Stop a second time.
            second_caught = False
            deadline = time.monotonic() + 1.5
            try:
                while time.monotonic() < deadline:
                    time.sleep(0.01)
            except self.vio._Stop:
                second_caught = True
            self.assertTrue(second_caught, "Repeating ITIMER_REAL must fire a second _Stop")

            # _check_stop() also enforces the tripped flag immediately.
            with self.assertRaises(self.vio._Stop):
                self.vio._check_stop()
        finally:
            self.vio._clock_off()
            if old_env is None:
                os.environ.pop("NYXUS_PHOTOS_SAVE_LIMIT", None)
            else:
                os.environ["NYXUS_PHOTOS_SAVE_LIMIT"] = old_env

        self.assertEqual(signal.getitimer(signal.ITIMER_REAL), (0.0, 0.0))
        self.assertFalse(self.vio._STOPPED)

    def test_edit_one_never_trashes_or_publishes_when_first_sigalrm_swallowed(self):
        from PIL import Image

        pic = self.tmp / "photo.png"
        Image.new("RGB", (64, 64), (100, 150, 200)).save(pic)
        orig_bytes = pic.read_bytes()

        trash_calls = []
        orig_apply = self.vio._apply_ops
        orig_trash = self.vio._to_trash

        def swallow_first_stop(im, ops, full=None, sized=True):
            # Simulate a C extension swallowing the first SIGALRM/_Stop and returning normally.
            try:
                t0 = time.monotonic()
                while time.monotonic() - t0 < 1.5:
                    time.sleep(0.01)
            except self.vio._Stop:
                pass
            return im

        self.vio._apply_ops = swallow_first_stop
        self.vio._to_trash = lambda p: (trash_calls.append(p), ("", "x"))[1]
        old_env = os.environ.get("NYXUS_PHOTOS_SAVE_LIMIT")
        os.environ["NYXUS_PHOTOS_SAVE_LIMIT"] = "0.06"
        try:
            res = self.vio._edit_one(pic, {"bright": 0.1}, "replace")
        finally:
            self.vio._apply_ops = orig_apply
            self.vio._to_trash = orig_trash
            if old_env is None:
                os.environ.pop("NYXUS_PHOTOS_SAVE_LIMIT", None)
            else:
                os.environ["NYXUS_PHOTOS_SAVE_LIMIT"] = old_env

        self.assertFalse(res.get("ok"), res)
        self.assertIn("too long", res.get("error", ""))
        self.assertEqual(trash_calls, [], "Must NEVER trash original after deadline tripped")
        self.assertEqual(pic.read_bytes(), orig_bytes, "Original file must be untouched")
        self.assertEqual(list(self.tmp.glob(".viewer-edit*")), [])
        self.assertEqual(signal.getitimer(signal.ITIMER_REAL), (0.0, 0.0))
        self.assertFalse(self.vio._STOPPED)

    def test_swallowed_stop_converted_to_oserror_still_reports_timeout(self):
        from PIL import Image

        pic = self.tmp / "photo2.png"
        Image.new("RGB", (64, 64), (40, 80, 120)).save(pic)

        orig_encode = self.vio._encode

        def encode_turns_stop_into_oserror(im, fmt, quality, exif, icc):
            try:
                t0 = time.monotonic()
                while time.monotonic() - t0 < 1.5:
                    time.sleep(0.01)
            except self.vio._Stop:
                raise OSError("simulated C encoder error after swallowed SIGALRM")
            return orig_encode(im, fmt, quality, exif, icc)

        self.vio._encode = encode_turns_stop_into_oserror
        old_env = os.environ.get("NYXUS_PHOTOS_SAVE_LIMIT")
        os.environ["NYXUS_PHOTOS_SAVE_LIMIT"] = "0.06"
        try:
            res = self.vio._edit_one(pic, {"bright": 0.1}, "copy")
        finally:
            self.vio._encode = orig_encode
            if old_env is None:
                os.environ.pop("NYXUS_PHOTOS_SAVE_LIMIT", None)
            else:
                os.environ["NYXUS_PHOTOS_SAVE_LIMIT"] = old_env

        self.assertFalse(res.get("ok"), res)
        self.assertIn("too long", res.get("error", ""))
        self.assertEqual(signal.getitimer(signal.ITIMER_REAL), (0.0, 0.0))
        self.assertFalse(self.vio._STOPPED)

    def test_normal_save_disarms_repeating_timer_cleanly(self):
        from PIL import Image

        pic = self.tmp / "small.png"
        Image.new("RGB", (48, 32), (10, 20, 30)).save(pic)
        old_env = os.environ.get("NYXUS_PHOTOS_SAVE_LIMIT")
        os.environ["NYXUS_PHOTOS_SAVE_LIMIT"] = "0.1"
        try:
            res = self.vio._edit_one(pic, {"bright": 0.1}, "copy")
            self.assertTrue(res.get("ok"), res)
            self.assertEqual(signal.getitimer(signal.ITIMER_REAL), (0.0, 0.0))
            self.assertFalse(self.vio._STOPPED)
            # Wait past the old deadline to ensure no stale SIGALRM fires.
            time.sleep(0.16)
        finally:
            if old_env is None:
                os.environ.pop("NYXUS_PHOTOS_SAVE_LIMIT", None)
            else:
                os.environ["NYXUS_PHOTOS_SAVE_LIMIT"] = old_env

    def test_repeated_subprocess_timeouts_never_miss_stop(self):
        import numpy as np
        from PIL import Image

        rng = np.random.default_rng(42)
        pic = self.tmp / "big.png"
        Image.fromarray(rng.integers(0, 256, (2000, 3000, 3), dtype=np.uint8), "RGB").save(
            pic, compress_level=1
        )
        ops = json.dumps({"sharp": 1, "clarity": 1, "noise": 1, "texture": 1, "dehaze": 0.5})
        env = dict(
            os.environ,
            HOME=str(self.tmp),
            XDG_CACHE_HOME=str(self.tmp / ".cache"),
            XDG_CONFIG_HOME=str(self.tmp / ".config"),
            NYXUS_PHOTOS_SAVE_LIMIT="0.2",
        )
        for i in range(5):
            r = subprocess.run(
                [sys.executable, "-B", str(QS / "viewer-io.py"), "edit", str(pic), ops, "copy"],
                capture_output=True,
                text=True,
                env=env,
                timeout=30,
            )
            self.assertEqual(r.returncode, 0, f"run {i}: stderr={r.stderr}")
            self.assertNotIn("Traceback", r.stderr)
            j = json.loads(r.stdout or "{}")
            self.assertIs(j.get("ok"), False, f"run {i}: {j}")
            self.assertIn("too long", j.get("error", ""), f"run {i}: {j}")
        self.assertEqual(list(self.tmp.glob(".viewer-edit*")), [])
        self.assertEqual([p.name for p in self.tmp.glob("big (*")], [])


class TestPRP0509MediaTagsAndWav(unittest.TestCase):
    """PRP-0509: Tagged FLACs never misread as Unknown artist + pure-Python WAV tag/format parsing."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="t0335-media-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.home = self.tmp / "home"
        self.music = self.home / "Music"
        for d in (
            self.music,
            self.home / ".local/share/nyxus/media",
            self.home / ".cache/nyxus",
            self.home / ".config/nyxus",
        ):
            d.mkdir(parents=True, exist_ok=True)
        self._old_home = os.environ.get("HOME")
        os.environ["HOME"] = str(self.home)
        self.addCleanup(self._restore_home)
        self.mio = _load_module("media_io_t0335", QS / "media-io.py")
        self.brain = self.mio._brain()

    def _restore_home(self):
        if self._old_home is None:
            os.environ.pop("HOME", None)
        else:
            os.environ["HOME"] = self._old_home

    def _query_index(self, path: Path) -> tuple[dict, list[tuple]]:
        con = sqlite3.connect(self.brain.INDEX())
        try:
            cols = [d[0] for d in con.execute("SELECT * FROM songs LIMIT 0").description]
            row = con.execute("SELECT * FROM songs WHERE path=?", (str(path),)).fetchone()
            artists = con.execute("SELECT k, name, n FROM artists").fetchall()
            return (dict(zip(cols, row)) if row else {}), artists
        finally:
            con.close()

    def test_tagged_flac_matching_folder_trusted_not_unknown_artist(self):
        flac = self.music / "Velmo Trask" / "Copper Nights" / "Midnight Rain.flac"
        _make_flac(
            flac,
            {
                "ARTIST": "Velmo Trask",
                "ALBUM": "Copper Nights",
                "TITLE": "Midnight Rain",
                "GENRE": "Jazz",
                "DATE": "2024",
                "TRACKNUMBER": "4",
            },
            sample_rate=44100,
            channels=2,
            bits=16,
            total_samples=44100 * 3,
        )
        rec = self.mio._meta_from_path(flac, flac.stat())
        self.assertEqual(rec["artist"], "Velmo Trask")
        self.assertEqual(rec["title"], "Midnight Rain")
        self.assertEqual(rec["album"], "Copper Nights")
        self.assertIs(rec["tagArtist"], True)
        self.assertAlmostEqual(rec["duration"], 3.0, places=2)
        self.assertIs(self.brain._from_folder(flac, rec), False)

        # Single song by this artist, outside NYXUS Keeps: must STILL be sure=1, how="tag".
        self.brain.build({str(flac): rec}, {}, {str(self.music): True})
        row, artists = self._query_index(flac)
        self.assertEqual(row["sure"], 1, row)
        self.assertEqual(row["artist"], "Velmo Trask", row)
        self.assertEqual(row["title"], "Midnight Rain", row)
        self.assertEqual(row["album"], "Copper Nights", row)
        self.assertEqual(row["how"], "tag", row)
        self.assertEqual(row["genre"], "Jazz", row)
        self.assertTrue(any(name == "Velmo Trask" for _, name, _ in artists), artists)

    def test_untagged_folder_only_flac_remains_folder_guessed(self):
        flac = self.music / "Solo Folder" / "Plain Album" / "Untitled Track.flac"
        _make_flac(flac, {})
        rec = self.mio._meta_from_path(flac, flac.stat())
        self.assertIs(rec["tagArtist"], False)
        self.assertEqual(rec["artist"], "Solo Folder")
        self.assertEqual(rec["title"], "Untitled Track")
        self.assertIs(self.brain._from_folder(flac, rec), True)

        self.brain.build({str(flac): rec}, {}, {str(self.music): True})
        row, _ = self._query_index(flac)
        self.assertEqual(row["sure"], 0, row)
        self.assertEqual(row["artist"], "", row)

    def test_legacy_records_without_tagArtist_backwards_compatible(self):
        p = self.music / "Folder Name" / "Album Name" / "Track Stem.flac"
        legacy_folder = {"title": "Track Stem", "artist": "Folder Name", "album": "Album Name"}
        self.assertIs(self.brain._from_folder(p, legacy_folder), True)

        legacy_tagged_title = {"title": "Real Tag Title", "artist": "Folder Name", "album": "Album Name"}
        self.assertIs(self.brain._from_folder(p, legacy_tagged_title), False)

        legacy_tagged_artist = {"title": "Track Stem", "artist": "Different Artist", "album": "Album Name"}
        self.assertIs(self.brain._from_folder(p, legacy_tagged_artist), False)

        # _apply_meta populates tagArtist when enriching older records.
        upgraded = {"title": "Track Stem", "artist": "Folder Name"}
        self.mio._apply_meta(upgraded, {"ARTIST": "Folder Name"}, p)
        self.assertIs(upgraded["tagArtist"], True)
        self.assertIs(self.brain._from_folder(p, upgraded), False)

    def test_wav_list_info_tags_and_pcm_duration(self):
        wav = self.music / "IgnoredFolder" / "IgnoredAlbum" / "track01.wav"
        # Include odd-length payloads (testing RIFF even padding), NUL terminators,
        # UTF-8 text, and Latin-1 fallback text, with LIST/INFO placed AFTER data.
        info = [
            (b"INAM", "Harbor Lights\x00".encode("utf-8")),       # 14 bytes (even)
            (b"IART", "Nora Vale\x00".encode("utf-8")),           # 10 bytes (even)
            (b"IPRD", b"Caf\xe9 Tides"),                          # 10 bytes, Latin-1 fallback, no NUL
            (b"IGNR", b"Folk\x00"),                               # 5 bytes (ODD -> padded!)
            (b"ICRD", b"2023-08-15\x00"),                         # 11 bytes (ODD -> padded!)
            (b"ITRK", b"7/10\x00"),                               # 5 bytes (ODD -> padded!)
            (b"TPE2", b"Nora Vale Ensemble\x00"),                 # 19 bytes (ODD -> padded!)
        ]
        _make_wav(
            wav,
            sample_rate=48000,
            channels=2,
            bits=24,
            duration_s=2.5,
            info_entries=info,
            trailing_tags=True,
        )

        tags = self.mio._tags_for(wav)
        self.assertEqual(tags.get("TITLE"), "Harbor Lights")
        self.assertEqual(tags.get("ARTIST"), "Nora Vale")
        self.assertEqual(tags.get("ALBUM"), "Café Tides")
        self.assertEqual(tags.get("GENRE"), "Folk")
        self.assertEqual(tags.get("DATE"), "2023-08-15")
        self.assertEqual(tags.get("TRACKNUMBER"), "7/10")
        self.assertEqual(tags.get("ALBUMARTIST"), "Nora Vale Ensemble")
        self.assertEqual(tags.get("__RATE"), "48000")
        self.assertEqual(tags.get("__CH"), "2")
        self.assertEqual(tags.get("__BITS"), "24")
        self.assertAlmostEqual(float(tags.get("__DURATION", "0")), 2.5, places=2)

        rec = self.mio._meta_from_path(wav, wav.stat())
        self.assertEqual(rec["title"], "Harbor Lights")
        self.assertEqual(rec["artist"], "Nora Vale")
        self.assertEqual(rec["album"], "Café Tides")
        self.assertEqual(rec["genre"], "Folk")
        self.assertEqual(rec["year"], 2023)
        self.assertEqual(rec["track"], 7)
        self.assertEqual(rec["albumArtist"], "Nora Vale Ensemble")
        self.assertEqual(rec["rate"], 48000)
        self.assertEqual(rec["ch"], 2)
        self.assertEqual(rec["bits"], 24)
        self.assertAlmostEqual(rec["duration"], 2.5, places=2)
        self.assertIs(rec["tagArtist"], True)

        self.brain.build({str(wav): rec}, {}, {str(self.music): True})
        row, _ = self._query_index(wav)
        self.assertEqual(row["sure"], 1, row)
        self.assertEqual(row["artist"], "Nora Vale", row)
        self.assertEqual(row["how"], "tag", row)

    def test_wav_embedded_id3_chunk_art_and_info_merge(self):
        png = _tiny_png_bytes()
        id3_1 = _make_id3v23(
            [
                ("TIT2", "Glass Harbor"),
                ("TPE1", "Lumo Vale"),
                ("TALB", "Night Pier"),
                ("TCON", "Jazz"),
                ("TRCK", "5/12"),
                ("TPOS", "2/2"),
                ("TYER", "2025"),
                ("TPE2", "Lumo Collective"),
            ],
            apic=("image/png", png),
        )
        wav1 = self.music / "Lumo Vale" / "Night Pier" / "Glass Harbor.wav"
        _make_wav(
            wav1,
            sample_rate=44100,
            channels=2,
            bits=16,
            duration_s=1.5,
            id3_blob=id3_1,
            id3_chunk_id=b"id3 ",
        )
        rec1 = self.mio._meta_from_path(wav1, wav1.stat())
        self.assertEqual(rec1["title"], "Glass Harbor")
        self.assertEqual(rec1["artist"], "Lumo Vale")
        self.assertEqual(rec1["album"], "Night Pier")
        self.assertEqual(rec1["genre"], "Jazz")
        self.assertEqual(rec1["track"], 5)
        self.assertEqual(rec1["disc"], 2)
        self.assertEqual(rec1["year"], 2025)
        self.assertEqual(rec1["albumArtist"], "Lumo Collective")
        self.assertAlmostEqual(rec1["duration"], 1.5, places=2)
        self.assertIs(rec1["tagArtist"], True)
        self.assertTrue(rec1["art"] and Path(rec1["art"]).is_file(), rec1["art"])
        self.assertEqual(Path(rec1["art"]).read_bytes(), png)

        # Uppercase "ID3 " chunk merging cleanly with LIST/INFO (INFO provides genre + track,
        # ID3 provides title/artist/album).
        id3_2 = _make_id3v23([("TIT2", "Dawn Echo"), ("TPE1", "Ossa"), ("TALB", "Stillness")])
        wav2 = self.music / "Ossa" / "Stillness" / "Dawn Echo.wav"
        _make_wav(
            wav2,
            sample_rate=44100,
            channels=1,
            bits=16,
            duration_s=1.0,
            info_entries=[(b"IGNR", b"Electronic\x00"), (b"TRCK", b"3\x00")],
            id3_blob=id3_2,
            id3_chunk_id=b"ID3 ",
        )
        tags2 = self.mio._tags_for(wav2)
        self.assertEqual(tags2.get("TITLE"), "Dawn Echo")
        self.assertEqual(tags2.get("ARTIST"), "Ossa")
        self.assertEqual(tags2.get("ALBUM"), "Stillness")
        self.assertEqual(tags2.get("GENRE"), "Electronic")
        self.assertEqual(tags2.get("TRACKNUMBER"), "3")
        self.assertEqual(tags2.get("__CH"), "1")
        self.assertAlmostEqual(float(tags2.get("__DURATION", "0")), 1.0, places=2)

    def test_wav_malformed_and_truncated_files_do_not_crash(self):
        cases = {
            "empty.wav": b"",
            "short.wav": b"RIFF\x10\x00",
            "not_wave.wav": b"RIFF\x10\x00\x00\x00AVI " + b"\x00" * 16,
            "huge_chunk.wav": b"RIFF\xff\xff\xff\xffWAVEfmt \xff\xff\xff\xff" + b"\x00" * 24,
            "bad_list.wav": (
                b"RIFF\x30\x00\x00\x00WAVE"
                + _riff_chunk(b"LIST", b"INFOINAM\xff\xff\xff\x7fshort")
            ),
            "bad_id3.wav": b"RIFF\x20\x00\x00\x00WAVE" + _riff_chunk(b"ID3 ", b"ID3\x03\x00\x00\x7f\x7f\x7f\x7f"),
            "zero_rate.wav": (
                b"RIFF\x30\x00\x00\x00WAVE"
                + _riff_chunk(b"fmt ", struct.pack("<HHIIHH", 1, 0, 0, 0, 0, 0))
                + _riff_chunk(b"data", b"\x00" * 16)
            ),
            # Odd-sized final chunk missing its trailing pad byte at EOF
            "odd_eof.wav": (
                b"RIFF\x30\x00\x00\x00WAVE"
                + _riff_chunk(b"fmt ", struct.pack("<HHIIHH", 1, 2, 44100, 176400, 4, 16))
                + b"LIST"
                + struct.pack("<I", 17)
                + b"INFOINAM"
                + struct.pack("<I", 5)
                + b"Hello"
            ),
        }
        for name, raw in cases.items():
            p = self.music / "Bad" / "Album" / name
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_bytes(raw)
            tags = self.mio._tags_for(p)
            self.assertIsInstance(tags, dict, name)
            rec = self.mio._meta_from_path(p, p.stat())
            self.assertIsInstance(rec, dict, name)
            if name == "odd_eof.wav":
                self.assertEqual(tags.get("TITLE"), "Hello")
            if name == "zero_rate.wav":
                self.assertEqual(rec["duration"], 0)


class TestPRP0502EditorDecodingSafety(unittest.TestCase):
    """PRP-0502: Never silently replace damaged bytes in UTF-8 (BOM) or UTF-16 (BOM) files."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="t0335-ed-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.docs = self.tmp / "docs"
        self.docs.mkdir()
        self.env = dict(
            os.environ,
            XDG_CONFIG_HOME=str(self.tmp / "cfg"),
            XDG_STATE_HOME=str(self.tmp / "state"),
        )
        self.eio = _load_module("editor_io_t0335", QS / "editor-io.py")

    def _run(self, *args: str, stdin: str | None = None) -> dict:
        r = subprocess.run(
            [sys.executable, "-B", str(QS / "editor-io.py"), *args],
            input=stdin,
            capture_output=True,
            text=True,
            env=self.env,
            timeout=30,
        )
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertNotIn("Traceback", r.stderr)
        return json.loads(r.stdout)

    def test_valid_utf8_bom_and_utf16_le_be_bom_decode_cleanly(self):
        f_u8 = self.docs / "valid_u8_bom.txt"
        raw_u8 = codecs.BOM_UTF8 + "hello café\n".encode("utf-8")
        f_u8.write_bytes(raw_u8)
        r = self._run("open", str(f_u8))
        self.assertTrue(r["ok"], r)
        self.assertEqual((r["encoding"], r["bom"], r["text"]), ("utf-8", True, "hello café\n"))

        f_le = self.docs / "valid_u16_le.txt"
        f_le.write_bytes(codecs.BOM_UTF16_LE + "héllo 🌿\n".encode("utf-16-le"))
        r_le = self._run("open", str(f_le))
        self.assertTrue(r_le["ok"], r_le)
        self.assertEqual((r_le["encoding"], r_le["bom"], r_le["text"]), ("utf-16", True, "héllo 🌿\n"))

        f_be = self.docs / "valid_u16_be.txt"
        f_be.write_bytes(codecs.BOM_UTF16_BE + "héllo 🌿\n".encode("utf-16-be"))
        r_be = self._run("open", str(f_be))
        self.assertTrue(r_be["ok"], r_be)
        self.assertEqual((r_be["encoding"], r_be["bom"], r_be["text"]), ("utf-16", True, "héllo 🌿\n"))

    def test_damaged_utf8_bom_round_trips_byte_for_byte_with_zero_fffd(self):
        for name, raw in (
            ("damaged_u8_lf.txt", b"\xef\xbb\xbfhello \xff world\n"),
            ("damaged_u8_multi.txt", b"\xef\xbb\xbfline1 \x80\xfe\xff\r\nline2 \xc3(\r\n"),
        ):
            with self.subTest(name):
                p = self.docs / name
                p.write_bytes(raw)
                self.assertFalse(self.eio.looks_binary(raw))
                r = self._run("open", str(p))
                self.assertTrue(r["ok"], r)
                self.assertEqual(r["encoding"], "latin-1")
                self.assertIs(r["bom"], False)
                self.assertNotIn("\ufffd", r["text"])

                meta = json.dumps(
                    {
                        "encoding": r["encoding"],
                        "bom": r["bom"],
                        "eol": r["eol"],
                        "mtime": r["mtime"],
                    }
                )
                saved = self._run("save", str(p), meta, stdin=r["text"])
                self.assertTrue(saved["ok"], saved)
                self.assertEqual(p.read_bytes(), raw, "Damaged UTF-8 BOM file must round-trip byte-for-byte")

    def test_damaged_utf16_le_and_be_bom_refused_cleanly_without_corruption(self):
        cases = {
            "u16_le_odd_byte.txt": b"\xff\xfeh\x00i",
            "u16_be_odd_byte.txt": b"\xfe\xff\x00h\x00",
            "u16_le_unpaired_high.txt": b"\xff\xfe\x00\xd8A\x00",
            "u16_be_unpaired_low.txt": b"\xfe\xff\xdc\x00\x00A",
            "u16_le_trailing_high.txt": b"\xff\xfeA\x00\x00\xd8",
        }
        for name, raw in cases.items():
            with self.subTest(name):
                p = self.docs / name
                p.write_bytes(raw)
                self.assertFalse(self.eio.looks_binary(raw))
                with self.assertRaises(UnicodeDecodeError):
                    self.eio.decode(raw)
                r = self._run("open", str(p))
                self.assertIs(r.get("ok"), False, r)
                self.assertIs(r.get("damaged"), True, r)
                self.assertTrue(r.get("error"), r)
                self.assertNotIn("text", r)
                self.assertEqual(p.read_bytes(), raw, "Original damaged UTF-16 bytes must stay untouched")


if __name__ == "__main__":
    unittest.main()
