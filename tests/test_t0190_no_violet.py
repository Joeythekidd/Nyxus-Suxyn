#!/usr/bin/env python3
"""T-0190: the pictures that ship carry the 2.0 colours. No violet.

Owner decision, 2026-12-24: "our images that ship with this need the colors changes to match this now new look
all of them", "no purple anywhere", "more black with little of the other two colors". The look is black first,
then the dark wine (112,24,72) and the glass's faint plum, with red level with or ahead of blue.

What is held here:

  1. No picture in hypr/walls/ has more than a small share of VIOLET pixels. A pixel is violet when blue is level
     with or ahead of red AND clearly above green (blue - green of 12 levels or more). Wine and plum have red ahead
     of blue, white and grey have no colour, and warm light has blue last, so none of them counts.
  2. Every picture in hypr/walls/ is named in tools/recolour-walls.py, either in the table of fixed values or in
     the list of pictures left alone (with the reason), and the tables name nothing that is not there. A picture
     added later has to be looked at before it ships.
  3. A layered picture (NAME, NAME-bg, NAME-fg) is one picture: its files share one row of values, and they are the
     same size.
  4. The originals can still be reached: archive/wallpapers-violet-1224/ has RESTORE.md and restore.sh, both name
     the commit the script reads its input from, and no picture is stored there a second time.
  5. The colour scale of the desktop's glass ground (quickshell/shaders/plumkey.frag) has red level with or ahead
     of blue at every stop. (tests/test_p1t6_velvet_title.py holds the rest of that scale.)

Reads files of the tree only. Pillow and numpy read the pixels; without them part 1 says SKIP and is NOT checked.
"""
import importlib.util
import pathlib
import re
import struct
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
WALLS = REPO / "hypr" / "walls"
LIMIT = 1.0           # per cent of a picture's pixels that may be violet
CLEARLY = 12          # levels (of 255) that blue must be above green to count
bad = 0


def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    bad += 0 if cond else 1


def png_size(path):
    with open(path, "rb") as fh:
        head = fh.read(26)
    if head[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    return struct.unpack(">II", head[16:24])


spec = importlib.util.spec_from_file_location("recolour_walls", REPO / "tools" / "recolour-walls.py")
tool = None
try:
    tool = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tool)
except ImportError as e:                                  # the script itself needs Pillow and numpy
    print("SKIP tools/recolour-walls.py could not be loaded (%s): parts 1 to 3 were NOT checked" % e)

files = sorted(p.name for p in WALLS.glob("*.png"))
ok(len(files) >= 30, "hypr/walls/ holds the shipped pictures (%d PNG files)" % len(files))

# ---------------------------------------------------------------- 1. no violet
if tool is not None:
    import numpy as np
    from PIL import Image
    Image.MAX_IMAGE_PIXELS = None
    worst = []
    for name in files:
        with Image.open(WALLS / name) as im:
            rgb = im.convert("RGB")
            if rgb.width > 1920:                          # a 4K picture is read at half size: the share is the same
                rgb = rgb.reduce(2)
            a = np.asarray(rgb).astype(np.int16)
        r, g, b = a[..., 0], a[..., 1], a[..., 2]
        share = 100.0 * float(((b >= r) & (b - g >= CLEARLY)).mean())
        worst.append((share, name))
        if share > LIMIT:
            ok(False, "%s: %.2f%% of it is violet (blue level with or ahead of red, and %d or more above green); the limit is %.1f%%"
               % (name, share, CLEARLY, LIMIT))
    worst.sort(reverse=True)
    ok(all(s <= LIMIT for s, _ in worst),
       "no shipped picture is more than %.1f%% violet (the most: %s)" % (LIMIT, ", ".join("%s %.2f%%" % (n, s) for s, n in worst[:3])))

    # self-check: the measure does catch violet, and does not catch the look's own colours
    def share_of(colour):
        a = np.zeros((4, 4, 3), np.int16) + np.array(colour, np.int16)
        r, g, b = a[..., 0], a[..., 1], a[..., 2]
        return float(((b >= r) & (b - g >= CLEARLY)).mean())
    ok(all(share_of(c) == 1.0 for c in ((76, 12, 92), (123, 36, 145), (190, 143, 204), (120, 60, 255), (40, 40, 60))),
       "self-check: velvet violet, lilac, blue-violet and a cold navy are all counted as violet")
    ok(all(share_of(c) == 0.0 for c in ((112, 24, 72), (157, 58, 111), (20, 9, 18), (52, 14, 40), (255, 255, 255), (226, 115, 63), (0, 0, 0), (128, 128, 128))),
       "self-check: the wine, the plum, white, grey, black and copper are not")

# ---------------------------------------------------------------- 2. every picture is in one of the two tables
if tool is not None:
    named = set(tool.PICTURES) | set(tool.UNCHANGED)
    ok(not (set(tool.PICTURES) & set(tool.UNCHANGED)), "no picture is in both tables of tools/recolour-walls.py")
    ok(set(files) <= named, "every picture in hypr/walls/ is named in tools/recolour-walls.py (not named: %s)" % (sorted(set(files) - named) or "none"))
    ok(named <= set(files), "the tables name no picture that is not in hypr/walls/ (missing: %s)" % (sorted(named - set(files)) or "none"))
    ok(all(isinstance(v, str) and v.strip() for v in tool.UNCHANGED.values()), "every picture left alone has its reason written beside it")
    src = (REPO / "tools" / "recolour-walls.py").read_text(encoding="utf-8")
    ok("import random" not in src and "np.random" not in src and "time." not in src, "the script uses no randomness and no clock: the same originals give the same pixels")

# ---------------------------------------------------------------- 3. a layered picture is one picture
if tool is not None:
    wholes = sorted(n[:-len("-bg.png")] for n in files if n.endswith("-bg.png"))
    ok(len(wholes) >= 2, "the layered pictures were found (%s)" % ", ".join(wholes))
    for w in wholes:
        trio = [w + ".png", w + "-bg.png", w + "-fg.png"]
        ok(all(t in files for t in trio), "%s: the whole picture and both halves are there" % w)
        rows = [tool.PICTURES.get(t) for t in trio]
        left = [t in tool.UNCHANGED for t in trio]
        ok((all(left) and not any(rows)) or (not any(left) and rows[0] is not None and rows[0] == rows[1] == rows[2]),
           "%s: its three files get the same treatment (one row of values, or all three left alone)" % w)
        sizes = {png_size(WALLS / t) for t in trio if (WALLS / t).is_file()}
        ok(len(sizes) == 1, "%s: its three files are the same size (%s)" % (w, sorted(sizes)))

# ---------------------------------------------------------------- 4. the way back
arch = REPO / "archive" / "wallpapers-violet-1224"
ok((arch / "RESTORE.md").is_file() and (arch / "restore.sh").is_file(), "archive/wallpapers-violet-1224/ has RESTORE.md and restore.sh")
if (arch / "RESTORE.md").is_file() and (arch / "restore.sh").is_file():
    md, sh = (arch / "RESTORE.md").read_text(encoding="utf-8"), (arch / "restore.sh").read_text(encoding="utf-8")
    m = re.search(r"^FROM=([0-9a-f]{7,40})\b", sh, re.M)
    ok(m is not None, "restore.sh names the commit that holds the originals")
    if m:
        ok("`%s`" % m.group(1) in md, "RESTORE.md names the same commit (%s)" % m.group(1))
        if tool is not None:
            ok(tool.ORIGINALS == m.group(1), "tools/recolour-walls.py reads its input from that commit too")
    ok("--dry-run" in sh and "--apply" in sh and "--list" in sh, "restore.sh can list, show first (--dry-run) and do (--apply)")
    ok(not re.search(r"\bgit\b(?:\s+-C\s+\S+)?\s+(commit|push|add|reset|clean|mv|rm)\b", sh), "restore.sh stages, commits and pushes nothing")
    ok(sorted(p.name for p in arch.iterdir()) == ["RESTORE.md", "restore.sh"], "no picture is stored a second time in the archive folder (git holds the originals)")

# ---------------------------------------------------------------- 5. the glass ground's scale
frag = (REPO / "quickshell" / "shaders" / "plumkey.frag").read_text(encoding="utf-8")
code = "\n".join(re.sub(r"//.*$", "", line) for line in frag.split("\n"))
stops = [tuple(int(x) for x in s) for s in re.findall(r"hx\((\d+),\s*(\d+),\s*(\d+)\)", code)]
ok(len(set(stops)) == 9, "plumkey.frag: the nine colour stops were read (%d)" % len(set(stops)))
ok(bool(stops) and all(r >= b for r, g, b in stops), "plumkey.frag: red is level with or ahead of blue at every stop (the starry desktop has no violet glow)")
ok((112, 24, 72) in stops, "plumkey.frag: the wine 112,24,72 is one of the stops")

print("test_t0190_no_violet: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
