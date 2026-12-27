#!/usr/bin/python3 -I
"""check-picture: is this file the whole picture its name says? (T-0137, VER-0322 S3)

    check-picture.py FILE...        one line per file that is not; exit 1 when there was one

build-iso.sh asks before it stages a picture the system opens by name. A file that is there and holds nothing, a text, or
half a picture gives a black power menu or login screen, and nothing else in the bake looks inside. Only Python's own
library, so the bake needs no package for it. A PNG is unpacked to its last row; a JPEG and a WebP are followed from part
to part up to their end, which finds a cut or empty file but not a wrong colour in the middle.
"""
import struct
import sys
import zlib


def png(b):
    if b[:8] != b"\x89PNG\r\n\x1a\n":
        return "is not a PNG"
    at, head, data, ended = 8, None, [], False
    while at + 12 <= len(b) and not ended:
        n, kind = struct.unpack(">I4s", b[at:at + 8])
        body = b[at + 8:at + 8 + n]
        if len(body) != n or at + 12 + n > len(b):
            return "is cut off"
        if zlib.crc32(kind + body) != struct.unpack(">I", b[at + 8 + n:at + 12 + n])[0]:
            return "is damaged (part %s)" % kind.decode("latin-1")
        if kind == b"IHDR":
            head = struct.unpack(">IIBBBBB", body) if n == 13 else None
        elif kind == b"IDAT":
            data.append(body)
        ended = kind == b"IEND"
        at += 12 + n
    if not ended:
        return "is cut off"
    if not head or not head[0] or not head[1] or head[3] not in (0, 2, 3, 4, 6):
        return "has no size"
    w, h, depth, colour, _, _, laced = head
    bits = depth * {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[colour]
    # each row has one byte in front; an interlaced picture is seven small ones
    parts = [(0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2)] if laced else [(0, 0, 1, 1)]
    want = 0
    for x, y, dx, dy in parts:
        pw, ph = (w - x + dx - 1) // dx, (h - y + dy - 1) // dy
        want += ph * (1 + (pw * bits + 7) // 8) if pw > 0 and ph > 0 else 0
    try:
        got = len(zlib.decompress(b"".join(data)))
    except zlib.error as e:
        return "cannot be unpacked (%s)" % e
    return "" if got == want else "holds %d of %d bytes of picture" % (got, want)


def jpeg(b):
    if b[:3] != b"\xff\xd8\xff":
        return "is not a JPEG"
    at, size, scan = 2, None, False
    while at + 4 <= len(b):
        if b[at] != 0xFF:
            return "is damaged"
        mark = b[at + 1]
        if mark == 0xFF:
            at += 1
            continue
        if mark == 0xD9:
            break
        n = struct.unpack(">H", b[at + 2:at + 4])[0]
        if n < 2 or at + 2 + n > len(b):
            return "is cut off"
        if 0xC0 <= mark <= 0xCF and mark not in (0xC4, 0xC8, 0xCC):
            size = struct.unpack(">HH", b[at + 5:at + 9])
        at += 2 + n
        if mark == 0xDA:                            # the picture itself, up to the next mark that is not part of it
            scan = True
            while at + 1 < len(b) and not (b[at] == 0xFF and b[at + 1] not in (0, *range(0xD0, 0xD8))):
                at = b.find(b"\xff", at + 1)
                if at < 0:
                    return "is cut off"
    if b[at:at + 2] != b"\xff\xd9":
        return "is cut off"
    return "" if scan and size and all(size) else "has no picture in it"


def webp(b):
    if b[:4] != b"RIFF" or b[8:12] != b"WEBP":
        return "is not a WebP"
    end = 8 + struct.unpack("<I", b[4:8])[0]
    if end > len(b):
        return "is cut off"
    at, found = 12, False
    while at + 8 <= end:
        kind, n = struct.unpack("<4sI", b[at:at + 8])
        if at + 8 + n > end:
            return "is cut off"
        found = found or (kind in (b"VP8 ", b"VP8L", b"ANMF") and n > 10)
        at += 8 + n + n % 2
    return "" if found else "has no picture in it"


def wrong(path):
    try:
        with open(path, "rb") as f:
            b = f.read()
    except OSError as e:
        return "cannot be read (%s)" % e.strerror
    if not b:
        return "is empty"
    # by the name's ending: the program that opens it may go by that
    look = {"png": png, "jpg": jpeg, "jpeg": jpeg, "webp": webp}.get(path.rsplit(".", 1)[-1].lower())
    try:
        return look(b) if look else "is not a kind of picture this knows"
    except struct.error:
        return "is cut off"


def main(argv):
    if not argv:
        print(__doc__, file=sys.stderr)
        return 2
    bad = [(p, w) for p in argv for w in [wrong(p)] if w]
    for p, w in bad:
        print("%s %s" % (p, w))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
