#!/usr/bin/env python3
"""T-0123: all twelve 4K wallpapers ship and are offered.

    python3 tests/test_all_12_4k_wallpapers.py

  The files   hypr/walls/ holds exactly these twelve nyxus-*-4k.png, each a whole PNG (every chunk CRC right, the
              image data inflates to exactly one 3840x2400 picture).
  The set     each is named once in quickshell/wallpaper-set.list, which is what the pickers read.
  Licences    scripts/check-assets.py passes with them in the tree.

Standard library only.
"""
import pathlib
import struct
import subprocess
import sys
import unittest
import zlib

REPO = pathlib.Path(__file__).resolve().parents[1]
WALLS = REPO / "hypr" / "walls"
SETLIST = REPO / "quickshell" / "wallpaper-set.list"
NAMES = (
    "nyxus-signature-4k",
    "nyxus-twin-moons-4k",
    "nyxus-velvet-nebula-4k",
    "nyxus-horizon-crescent-4k",
    "nyxus-pillars-4k",
    "nyxus-black-hole-4k",
    "nyxus-spiral-galaxy-4k",
    "nyxus-supernova-veil-4k",
    "nyxus-cosmos-v2-4k",
    "nyxus-banded-giant-4k",
    "nyxus-glass-bridge-4k",
    "nyxus-ringed-eclipse-4k",
)
SIZE = (3840, 2400)
CHANNELS = {0: 1, 2: 3, 4: 2, 6: 4}          # PNG colour type -> samples per pixel (no palette here)


def read_png(path):
    """(width, height) of a whole PNG. Raises ValueError on a damaged or cut-short one."""
    raw = path.read_bytes()
    if raw[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG")
    at, header, data, ended = 8, None, [], False
    while at < len(raw) and not ended:
        if at + 12 > len(raw):
            raise ValueError("cut short inside a chunk header")
        length, kind = struct.unpack(">I4s", raw[at:at + 8])
        body, crc = raw[at + 8:at + 8 + length], raw[at + 8 + length:at + 12 + length]
        if len(body) != length or len(crc) != 4 or struct.unpack(">I", crc)[0] != zlib.crc32(kind + body):
            raise ValueError("chunk %r is damaged" % kind)
        if kind == b"IHDR":
            header = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            data.append(body)
        ended = kind == b"IEND"
        at += 12 + length
    if header is None or not ended or at != len(raw):
        raise ValueError("no IHDR, no IEND, or bytes after IEND")
    width, height, depth, colour, _, _, interlace = header
    if colour not in CHANNELS or depth not in (8, 16) or interlace:
        raise ValueError("not a plain 8- or 16-bit picture")
    inflate = zlib.decompressobj()
    pixels = inflate.decompress(b"".join(data))
    want = height * (1 + width * CHANNELS[colour] * depth // 8)       # one filter byte per row
    if not inflate.eof or len(pixels) != want:
        raise ValueError("image data is %d bytes, %d expected" % (len(pixels), want))
    return width, height


class All12Wallpapers(unittest.TestCase):
    def test_exactly_these_twelve_files(self):
        self.assertEqual(sorted(p.stem for p in WALLS.glob("nyxus-*-4k.png")), sorted(NAMES))

    def test_each_is_a_whole_3840x2400_png(self):
        for name in NAMES:
            with self.subTest(name=name):
                self.assertEqual(read_png(WALLS / (name + ".png")), SIZE)

    def test_no_two_are_the_same_picture(self):
        self.assertEqual(len({(WALLS / (n + ".png")).read_bytes() for n in NAMES}), len(NAMES))

    def test_each_is_listed_once(self):
        listed = [ln.strip() for ln in SETLIST.read_text(encoding="utf-8").splitlines()]
        for name in NAMES:
            with self.subTest(name=name):
                self.assertEqual(listed.count(name), 1)

    def test_check_assets_passes(self):
        run = subprocess.run([sys.executable, str(REPO / "scripts" / "check-assets.py")],
                             capture_output=True, text=True, timeout=120)
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)


if __name__ == "__main__":
    unittest.main()
