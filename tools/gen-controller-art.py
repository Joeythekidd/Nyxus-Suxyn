#!/usr/bin/env python3
"""Generate original per-system controller silhouettes for the arcade wheel.

docs/internal/ARCADE-CENTER.md Phase 2 and the owner's creative brief both call for a
`controller.svg` per system. There is no controller art in the Blast theme
pack -- checked 2026-09-16, `systems/<id>/` holds only `bg.jpg` and, for
three systems, `poster.png`.

These are ORIGINAL stylised silhouettes built from primitives: the brief is
explicit that art should be "stylized silhouettes, tribute art, or original
'inspired by' illustrations -- not raw ripped sprites pasted in (looks cheap
+ copyright messy if shared publicly)". Nothing here is traced from a
photograph or a vendor asset; each is the recognisable arrangement of pads,
buttons and sticks drawn as plain geometry.

Single flat colour, `#ffffff`, on transparent. The wheel tints them to each
machine's accent at draw time, so one file serves both the dim watermark and
the lit selected state without a second copy.

Output: quickshell/floor-art/controllers/<id>.svg
"""
from __future__ import annotations

from pathlib import Path

W, H = 512, 300
OUT = Path(__file__).resolve().parents[1] / "quickshell" / "floor-art" / "controllers"

C = "#ffffff"


def svg(body: str) -> str:
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" '
        f'width="{W}" height="{H}">\n{body}\n</svg>\n'
    )


def rrect(x, y, w, h, r, fill=C, op=1.0):
    return (f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" '
            f'fill="{fill}" fill-opacity="{op}"/>')


def circ(cx, cy, r, fill=C, op=1.0):
    return f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{fill}" fill-opacity="{op}"/>'


def dpad(cx, cy, arm, thick, op=0.92):
    """A plus, drawn as two crossed bars."""
    return (rrect(cx - arm, cy - thick / 2, arm * 2, thick, thick * 0.28, op=op)
            + rrect(cx - thick / 2, cy - arm, thick, arm * 2, thick * 0.28, op=op))


def path(d, fill=C, op=1.0):
    return f'<path d="{d}" fill="{fill}" fill-opacity="{op}"/>'


def brick() -> str:
    """NES: a flat slab, cross left, two buttons right, two pills centre."""
    b = [rrect(56, 86, 400, 150, 14, op=0.30)]
    b.append(dpad(132, 161, 44, 30))
    b += [circ(360, 168, 24, op=0.92), circ(416, 168, 24, op=0.92)]
    b += [rrect(216, 150, 34, 15, 7, op=0.85), rrect(262, 150, 34, 15, 7, op=0.85)]
    return svg("\n".join(b))


def dogbone(four_diamond=True) -> str:
    """SNES: rounded body, cross left, four buttons in a diamond right."""
    b = [rrect(40, 92, 432, 138, 66, op=0.30)]
    b.append(dpad(136, 161, 42, 29))
    if four_diamond:
        b += [circ(378, 124, 21, op=0.92), circ(420, 163, 21, op=0.92),
              circ(378, 202, 21, op=0.92), circ(336, 163, 21, op=0.92)]
    b += [rrect(216, 152, 32, 14, 7, op=0.85), rrect(258, 152, 32, 14, 7, op=0.85)]
    # shoulder nubs
    b += [rrect(64, 72, 92, 26, 13, op=0.55), rrect(356, 72, 92, 26, 13, op=0.55)]
    return svg("\n".join(b))


def genesis_pad() -> str:
    """Genesis: wedge body, cross left, three buttons on an arc."""
    b = [path("M64 176 q0-72 92-80 l200 0 q92 8 92 80 q0 56-92 60 l-200 0 "
              "q-92-4-92-60 z", op=0.30)]
    b.append(dpad(150, 168, 42, 29))
    b += [circ(318, 186, 23, op=0.92), circ(368, 172, 23, op=0.92),
          circ(418, 158, 23, op=0.92)]
    b.append(rrect(232, 196, 40, 15, 7, op=0.85))
    return svg("\n".join(b))


def trident() -> str:
    """N64: three prongs and a centre stick."""
    b = [path("M96 104 l80 0 l0 96 q0 44-40 44 q-40 0-40-44 z", op=0.30),
         path("M336 104 l80 0 l0 96 q0 44-40 44 q-40 0-40-44 z", op=0.30),
         rrect(176, 104, 160, 74, 16, op=0.30),
         path("M216 160 l80 0 l0 46 q0 40-40 40 q-40 0-40-40 z", op=0.30)]
    b.append(dpad(136, 150, 32, 22))
    b += [circ(256, 150, 27, op=0.92)]
    b += [circ(372, 132, 19, op=0.92), circ(410, 160, 19, op=0.92)]
    return svg("\n".join(b))


def dualshock() -> str:
    """PlayStation: two handles, cross, four face buttons, two sticks."""
    b = [rrect(96, 84, 320, 96, 26, op=0.30),
         path("M120 160 q-40 0-52 52 q-10 44 24 52 q34 8 54-36 l24-52 z", op=0.30),
         path("M392 160 q40 0 52 52 q10 44-24 52 q-34 8-54-36 l-24-52 z", op=0.30)]
    b.append(dpad(158, 126, 34, 23))
    b += [circ(354, 98, 18, op=0.92), circ(384, 126, 18, op=0.92),
          circ(354, 154, 18, op=0.92), circ(324, 126, 18, op=0.92)]
    b += [circ(212, 196, 27, op=0.78), circ(300, 196, 27, op=0.78)]
    b += [rrect(120, 62, 90, 22, 11, op=0.55), rrect(302, 62, 90, 22, 11, op=0.55)]
    return svg("\n".join(b))


def handheld(screen_w=196, screen_h=132, wide=False) -> str:
    """Game Boy family: body, screen, cross and buttons."""
    if wide:
        b = [rrect(56, 76, 400, 156, 44, op=0.30)]
        sx, sy = 156, 106
        b.append(rrect(sx, sy, screen_w, screen_h, 10, op=0.62))
        b.append(dpad(106, 154, 32, 22))
        b += [circ(414, 140, 20, op=0.92), circ(414, 186, 20, op=0.92)]
    else:
        b = [rrect(152, 40, 208, 236, 26, op=0.30)]
        b.append(rrect(180, 66, 152, 116, 8, op=0.62))
        b.append(dpad(206, 216, 28, 20))
        b += [circ(300, 212, 18, op=0.92), circ(336, 196, 18, op=0.92)]
        b += [rrect(232, 250, 28, 11, 5, op=0.8), rrect(268, 250, 28, 11, 5, op=0.8)]
    return svg("\n".join(b))


def joystick() -> str:
    """Atari-style stick: base, shaft, ball, one button."""
    b = [rrect(156, 176, 200, 84, 18, op=0.30),
         rrect(244, 96, 24, 88, 12, op=0.55),
         circ(256, 84, 40, op=0.92),
         circ(196, 214, 20, op=0.92)]
    return svg("\n".join(b))


def arcade_panel() -> str:
    """Arcade: ball top stick and a six-button cluster."""
    b = [rrect(48, 168, 416, 88, 20, op=0.30),
         rrect(124, 110, 22, 66, 11, op=0.55),
         circ(135, 96, 34, op=0.92)]
    for i in range(3):
        b.append(circ(268 + i * 62, 132, 23, op=0.92))
        b.append(circ(286 + i * 62, 196, 23, op=0.92))
    return svg("\n".join(b))


def pce_pad() -> str:
    """TurboGrafx: small slab, cross, two buttons."""
    b = [rrect(96, 104, 320, 112, 18, op=0.30)]
    b.append(dpad(168, 160, 38, 26))
    b += [circ(336, 160, 24, op=0.92), circ(392, 160, 24, op=0.92)]
    b += [rrect(240, 150, 30, 13, 6, op=0.85), rrect(278, 150, 30, 13, 6, op=0.85)]
    return svg("\n".join(b))


ART = {
    "nes": brick(),
    "snes": dogbone(),
    "genesis": genesis_pad(),
    "32x": genesis_pad(),
    "mastersystem": pce_pad(),
    "gamegear": handheld(wide=True),
    "n64": trident(),
    "ps1": dualshock(),
    "ps2": dualshock(),
    "gb": handheld(),
    "gbc": handheld(),
    "gba": handheld(wide=True),
    "atari2600": joystick(),
    "arcade": arcade_panel(),
    "tg16": pce_pad(),
}


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    for name, data in ART.items():
        (OUT / f"{name}.svg").write_text(data)
    print(f"wrote {len(ART)} controllers to {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
