#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
"""T-0206: the installer wears 2.0's colours: near-black, white and the dark wine. No ice blue, no orange, no violet.

Every colour the installer's own files can put on a screen is read from them and from their two pictures. Comments may
name an old colour; a rule may not.
"""
import colorsys
import re
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageChops

REPO = Path(__file__).resolve().parents[1]
B = REPO / "installer/calamares/branding/nyxus"
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"))
    bad += 0 if cond else 1


def lum(c):
    lin = [v / 255 / 12.92 if v / 255 <= 0.04045 else ((v / 255 + 0.055) / 1.055) ** 2.4 for v in c]
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def contrast(a, b):
    hi, lo = sorted((lum(a), lum(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


def rgb(h):
    return tuple(int(h.lstrip("#")[i:i + 2], 16) for i in (0, 2, 4))


def fits(c):
    """Black, grey and white (nearly no colour), or the wine: a red-violet between 310 and 335 degrees, never bright."""
    h, _, _ = colorsys.rgb_to_hsv(*(v / 255 for v in c))
    return max(c) - min(c) <= 14 or (310 <= h * 360 <= 335 and max(c) <= 160)


def odd(text):
    """Colours written another way than #rrggbb or rgba(r, g, b, a), which colours() would not see."""
    return re.findall(r"#[0-9a-fA-F]{3,4}\b|#[0-9a-fA-F]{8}\b|\bhs[lv]a?\(", text) + re.findall(
        r"colou?r\s*:\s*\"?(?!transparent\b)([a-zA-Z]+)\b(?!\s*[.(=])", text) + re.findall(r"\bsolid\s+(?!transparent\b)([a-zA-Z]+)\b(?!\()", text)


def colours(text):
    return {rgb(m) for m in re.findall(r"#[0-9a-fA-F]{6}\b", text)} | {
        tuple(int(v) for v in m) for m in re.findall(r"rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)", text)}


ok(not fits(rgb("#0aa2d6")) and not fits(rgb("#ff7847")) and not fits(rgb("#b7e6f2")) and not fits(rgb("#7a63f0")),
   "this test refuses the old blue, orange, ice and indigo")
qss = re.sub(r"/\*.*?\*/", "", (B / "stylesheet.qss").read_text(encoding="utf-8"), flags=re.S)
qml = re.sub(r"/\*.*?\*/|//[^\n]*", "", (B / "show.qml").read_text(encoding="utf-8"), flags=re.S)
desc = re.sub(r"^\s*#[^\n]*", "", (B / "branding.desc").read_text(encoding="utf-8"), flags=re.M)
for name, text, least in (("stylesheet.qss", qss, 8), ("show.qml", qml, 4), ("branding.desc", desc, 4)):
    found = colours(text)
    wrong = sorted("#%02x%02x%02x" % c for c in found if not fits(c))
    ok(len(found) >= least and not wrong, f"{name}: only black, white and the wine", f"{len(found)} colours, wrong: {wrong}")
    ok(not odd(text), f"{name}: every colour is written so that this test can read it", odd(text)[:6])
ok(odd("color: blue;") and odd("border: 1px solid teal;") and odd("color: #33f;") and not odd("color: root.ink"), "this test refuses a colour name and a short code")
names = set(re.findall(r"property\s+\w+\s+(\w+)\s*:", qml))
used = set(re.findall(r"\broot\.(\w+)", qml))
ok(used <= names, "show.qml: every colour and value it uses is defined", sorted(used - names))

rules = {sel.strip(): dict(re.findall(r"([\w-]+)\s*:\s*([^;]+);", body)) for sel, body in re.findall(r"([^{}]+)\{([^{}]*)\}", qss)}
page, off = rgb("#050407"), rgb(rules["QPushButton:disabled"]["color"])
button = rgb(rules["QPushButton"]["color"])
ok(contrast(button, rgb(rules["QPushButton"]["background-color"])) >= 7, "a button's words can be read")
ok(contrast(off, page) >= 4.5, "a disabled button's words can be read")

side = dict(re.findall(r'(Sidebar\w+):\s*"(#\w{6})"', desc))
ok(len(side) == 4, "branding.desc has the four step-list colours", side)
if len(side) == 4:
    ok(contrast(rgb(side["SidebarText"]), rgb(side["SidebarBackground"])) >= 7, "the steps can be read")
    ok(contrast(rgb(side["SidebarTextCurrent"]), rgb(side["SidebarBackgroundCurrent"])) >= 7, "the current step can be read")
    ok(side["SidebarBackgroundCurrent"] != side["SidebarBackground"], "the current step stands on its own ground")

for name, size in (("logo.png", (256, 256)), ("welcome.png", (800, 400))):
    img = Image.open(B / name).convert("RGBA")
    seen = [c[:3] for _, c in img.getcolors(1 << 20) if c[3] > 200]      # a nearly clear edge point has no colour to see
    wrong = [c for c in seen if not fits(c)]
    ok(img.size == size and not wrong, f"{name}: {size[0]} by {size[1]}, only black, white and the wine", f"{img.size}, {wrong[:5]}")
    ok(max(lum(c) for c in seen) > 0.8, f"{name}: the letters are white")
with tempfile.TemporaryDirectory() as t:
    r = subprocess.run([sys.executable, "-B", str(REPO / "tools/make-installer-art.py"), t], capture_output=True, text=True)
    same = r.returncode == 0 and all(
        ImageChops.difference(Image.open(Path(t) / n).convert("RGBA"), Image.open(B / n).convert("RGBA")).getbbox(alpha_only=False) is None
        for n in ("logo.png", "welcome.png"))
    ok(same, "tools/make-installer-art.py draws the two pictures that ship", r.stderr[-300:])

print(f"test_t0206_installer_colours: {'PASS' if bad == 0 else 'FAIL'} ({bad} wrong)")
sys.exit(1 if bad else 0)
