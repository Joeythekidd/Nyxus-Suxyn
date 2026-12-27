#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
"""Draws the installer's two pictures: logo.png (256 x 256) and welcome.png (800 x 400).

    python3 tools/make-installer-art.py [OUTPUT FOLDER]

Near-black, white, and one thin line of the 2.0 wine (Theme.qml wineGraph). The name is the sign-in screen's own
wordmark, quickshell/greeter/nyxus-wordmark.png; the N of the logo is drawn to the same proportions, because the letter
in that picture is too small to enlarge. SUXYN has the same five letters, so it is set from the same picture. The stars come from a fixed seed, so every run gives the same files.
"""
import random
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

REPO = Path(__file__).resolve().parents[1]
OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else REPO / "installer/calamares/branding/nyxus"
GROUND, WHITE, WINE = (5, 4, 7), (244, 241, 246), (157, 58, 111)


def hairline(img, x0, x1, y):
    """One pixel of wine that fades out at both ends."""
    px, mid, half = img.load(), (x0 + x1) / 2, (x1 - x0) / 2
    for x in range(x0, x1):
        a = max(0.0, 1 - (abs(x - mid) / half) ** 2)
        px[x, y] = tuple(round(g + (w - g) * a) for g, w in zip(GROUND, WINE)) + (255,)


def logo():
    k = 8                                                   # drawn eight times as large, then reduced
    big = Image.new("RGBA", (256 * k, 256 * k), (0, 0, 0, 0))
    d = ImageDraw.Draw(big)
    d.rounded_rectangle((k, k, 255 * k, 255 * k), 56 * k, fill=GROUND + (255,), outline=(52, 49, 56, 255), width=2 * k)
    x0, x1, y0, y1, stem, run = 58, 198, 70, 180, 15, 24    # the letter's box, its stems, the diagonal's flat ends
    d.rectangle((x0 * k, y0 * k, (x0 + stem) * k, y1 * k), fill=WHITE + (255,))
    d.rectangle(((x1 - stem) * k, y0 * k, x1 * k, y1 * k), fill=WHITE + (255,))
    d.polygon([(x0 * k, y0 * k), ((x0 + run) * k, y0 * k), (x1 * k, y1 * k), ((x1 - run) * k, y1 * k)], fill=WHITE + (255,))
    img = big.resize((256, 256), Image.Resampling.LANCZOS)
    hairline(img, 58, 198, 204)
    return img


def suxyn(word, height, gap):
    """SUXYN, set from the letters of the NYXUS picture."""
    solid = word.getchannel("A").point(lambda a: 255 if a > 128 else 0)      # the letters without their soft glow
    top, bottom = solid.getbbox()[1], solid.getbbox()[3]
    ink = [solid.crop((x, 0, x + 1, word.height)).getbbox() is not None for x in range(word.width)]
    starts = [x for x in range(1, len(ink)) if ink[x] and not ink[x - 1]]
    ends = [x for x in range(1, len(ink)) if not ink[x] and ink[x - 1]]
    if len(starts) != 5 or len(ends) != 5:
        raise SystemExit(f"expected the five letters of NYXUS, found {len(starts)}")
    letters = dict(zip("N Y X u S".split(), zip(starts, ends)))
    cut = [word.crop((letters[c][0] - 1, top - 1, letters[c][1] + 1, bottom + 1)) for c in "SuXYN"]
    cut = [c.resize((round(c.width * height / c.height), height), Image.Resampling.LANCZOS) for c in cut]
    out, x = Image.new("RGBA", (sum(c.width for c in cut) + gap * 4, height), (0, 0, 0, 0)), 0
    for c in cut:
        out.alpha_composite(c, (x, 0))
        x += c.width + gap
    return out


def welcome():
    img = Image.new("RGBA", (800, 400), GROUND + (255,))
    rnd, sky = random.Random(20261224), Image.new("L", (800, 400), 0)
    px = sky.load()
    for _ in range(260):
        px[rnd.randrange(800), rnd.randrange(400)] = rnd.choice((40, 55, 70, 90, 120, 170))
    img.paste(Image.new("RGBA", img.size, WHITE + (255,)), (0, 0), sky)
    word = Image.open(REPO / "quickshell/greeter/nyxus-wordmark.png").convert("RGBA")
    small = suxyn(word, 16, 14)
    word = word.resize((720, 128), Image.Resampling.LANCZOS)
    quiet = Image.new("L", img.size, 0)                     # no star behind a letter
    ImageDraw.Draw(quiet).rectangle((100, 120, 700, 285), fill=255)
    img.paste(Image.new("RGBA", img.size, GROUND + (255,)), (0, 0), quiet.filter(ImageFilter.GaussianBlur(14)))
    img.alpha_composite(word, (40, 122))
    hairline(img, 200, 600, 248)
    img.alpha_composite(small, ((800 - small.width) // 2, 268))
    return img.convert("RGB")


if __name__ == "__main__":
    logo().save(OUT / "logo.png", optimize=True)
    welcome().save(OUT / "welcome.png", optimize=True)
