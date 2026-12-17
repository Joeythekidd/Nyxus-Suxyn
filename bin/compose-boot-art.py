#!/usr/bin/env python3
# ════════════════════════════════════════════════════════════════════
#  compose-boot-art.py — unprivileged composer for the Nyxus Suxyn
#  GRUB + Plymouth boot identity.
#
#  bin/nyxus-refresh-boot-art.sh is the ROOT step: it only copies an
#  already-staged tree from ~/.local/share/nyxus/boot-art/{grub,plymouth}
#  into /usr/share and rebuilds the initramfs. This script is the step
#  BEFORE that — it builds the staged tree, with no root, from assets
#  that already live in this repository:
#
#    hypr/walls/suxyn-starlight-galaxy.png   the "starlight still"
#        (deep-navy, corners sample within a few LSBs of the fixed void
#        ground #020506 — see dunst/nyxus-palette.css `nyx_void` and
#        hypr/hyprlock.conf's fallback comment)
#    quickshell/Theme.qml `iceLayer`         the 7-stop glacier ramp
#        ("glacier ice", not stock GRUB cyan) — hex values below are
#        copied verbatim from that array, same as every CSS palette
#        mirror in this repo (e.g. dunst/nyxus-palette.css) does.
#    Inter (system font)                     packaged as `inter-font`
#        in iso-builder/packages.x86_64, exactly like every other
#        system font this build resolves through fontconfig — not a
#        repo asset, and not vendored here for the same reason the
#        other system fonts aren't.
#
#  Run as the owner, no sudo:
#      python3 bin/compose-boot-art.py
#
#  Every input above is checked before anything is written. If one is
#  missing, this prints the exact missing path/package and exits
#  non-zero — it does not draw placeholder art or write a zero-byte
#  file that would let the root step "succeed" over broken output.
#
# © 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
# ════════════════════════════════════════════════════════════════════
import argparse
import shutil
import subprocess
import sys
from pathlib import Path
from typing import NoReturn

try:
    from PIL import Image, ImageDraw, ImageFilter, ImageFont
except ImportError:
    print("missing: python-pillow (PIL). Install it and rerun — "
          "this composer does not have a no-Pillow fallback path.",
          file=sys.stderr)
    sys.exit(3)

# ── THE GLACIER RAMP — quickshell/Theme.qml `iceLayer`, verbatim ──────────
# Index order matches that array exactly; do not reorder or "clean up".
GLACIER = [
    "#7fe8ff",  # 0  accent-interactive / bright — the selection colour
    "#123a5e",  # 1
    "#0c1f66",  # 2
    "#274b7a",  # 3
    "#4f7fa6",  # 4  hairline / seam — never a fill (gtk-3.0/gtk.css)
    "#b7e6f2",  # 5  resting / pale
    "#eefcff",  # 6  peak / air — the brightest stop
]
NYX_VOID = "#020506"          # dunst/nyxus-palette.css `nyx_void`
NYX_INK_FADED = "#040b0e"     # dunst/nyxus-palette.css `nyx_ink_faded`

WALLPAPER_REL = "hypr/walls/suxyn-starlight-galaxy.png"
WORDMARK_TEXT = "NYXUS SUXYN"
RENDER_SIZE = (1920, 1080)

# candidate locations for the system Inter font (package: inter-font)
INTER_TTC_CANDIDATES = [
    Path("/usr/share/fonts/inter/Inter.ttc"),
    Path("/usr/share/fonts/TTF/Inter.ttc"),
]
# face indices inside Inter.ttc (confirmed with fc-scan against the
# installed inter-font package — see docs note in the commit message)
FACE_INTER_BOLD = 14           # "Inter Bold"
FACE_INTER_REGULAR = 0         # "Inter Regular"
FACE_INTER_DISPLAY_BOLD = 32   # "Inter Display Bold"


def die(msg: str) -> NoReturn:
    print(f"compose-boot-art.py: {msg}", file=sys.stderr)
    sys.exit(1)


def find_repo_root(explicit: str | None) -> Path:
    if explicit:
        root = Path(explicit).resolve()
    else:
        root = Path(__file__).resolve().parent.parent
    if not (root / WALLPAPER_REL).is_file():
        die(f"does not look like the Nyxus Suxyn repo root: {root} "
            f"(expected {WALLPAPER_REL} under it). Pass --repo-root.")
    return root


def find_inter_ttc() -> Path:
    for p in INTER_TTC_CANDIDATES:
        if p.is_file():
            return p
    die("missing font: Inter.ttc not found at any of "
        + ", ".join(str(p) for p in INTER_TTC_CANDIDATES)
        + " — install the `inter-font` package (it is already declared "
          "in iso-builder/packages.x86_64; this machine is missing it "
          "or ships Inter under a different layout).")


def require_grub_mkfont() -> str:
    exe = shutil.which("grub-mkfont")
    if not exe:
        die("missing tool: grub-mkfont (part of the `grub` package, "
            "already declared in iso-builder/packages.x86_64) — "
            "install it to compose the GRUB pf2 fonts.")
    return exe


def load_wallpaper(repo_root: Path) -> Image.Image:
    wp_path = repo_root / WALLPAPER_REL
    if not wp_path.is_file():
        die(f"missing source asset: {wp_path} "
            "(the 'starlight still' wallpaper) is not in the repository "
            "— the owner must add it before boot art can be composed.")
    im = Image.open(wp_path).convert("RGB")
    if im.size != RENDER_SIZE:
        # cover-fit, never stretch, so the starfield doesn't distort
        from PIL import ImageOps
        im = ImageOps.fit(im, RENDER_SIZE, method=Image.LANCZOS)
    return im


# ── GRUB ────────────────────────────────────────────────────────────────

def hex_to_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def build_grub(repo_root: Path, out_dir: Path, inter_ttc: Path,
               mkfont: str) -> None:
    grub_dir = out_dir / "grub"
    grub_dir.mkdir(parents=True, exist_ok=True)

    # background.png — the same starlight still Plymouth uses for hero.png
    bg = load_wallpaper(repo_root)
    bg.save(grub_dir / "background.png")

    # bold16.pf2 — filename is load-bearing, see nyxus-refresh-boot-art.sh:
    # grub-mkconfig's 00_header loadfont-s every *.pf2 beside theme.txt by
    # NAME, and the loadfont line already in grub.cfg on installed systems
    # names this file. Only the face inside changes (DejaVu -> Inter).
    for out_name, face, size in (
        ("bold16.pf2", FACE_INTER_BOLD, 16),
        ("regular12.pf2", FACE_INTER_REGULAR, 12),
    ):
        dest = grub_dir / out_name
        r = subprocess.run(
            [mkfont, "-i", str(face), "-n", "Inter", "-s", str(size),
             "-o", str(dest), str(inter_ttc)],
            capture_output=True, text=True)
        if r.returncode != 0 or not dest.is_file() or dest.stat().st_size == 0:
            die(f"grub-mkfont failed producing {dest}: {r.stderr.strip()}")

    # terminal_box_*.png — fully transparent nine-slice. GRUB's terminal
    # window (the panel it draws over the menu the instant something
    # boots) only accepts PIXEL geometry, never percent, so it cannot be
    # sized to zero from theme.txt. Making every slice transparent is the
    # only way to keep it from painting a plain box over the art.
    for name in ("n", "ne", "e", "se", "s", "sw", "w", "nw", "c"):
        Image.new("RGBA", (4, 4), (0, 0, 0, 0)).save(
            grub_dir / f"terminal_box_{name}.png")

    theme_txt = f"""\
# ════════════════════════════════════════════════════════════════════
#  NYXUS SUXYN · GRUB theme
#
#  Generated by bin/compose-boot-art.py — do not hand-edit.
#  Regenerate with: python3 bin/compose-boot-art.py
#
#  Palette: quickshell/Theme.qml `iceLayer` (glacier ramp) and
#  dunst/nyxus-palette.css `nyx_void` (the fixed void ground used
#  everywhere in this build — see hypr/hyprlock.conf's fallback).
#  Background: hypr/walls/suxyn-starlight-galaxy.png, the starlight
#  still. Fonts: Inter Bold 16 (bold16.pf2) / Inter Regular 12
#  (regular12.pf2), both next to this file — package `inter-font`.
#
#  THE LEADING '+' ON EVERY COMPONENT BLOCK IS LOAD-BEARING.
#  Without it GRUB's theme parser aborts on the first block and the
#  menu silently drops to plain text:
#    error: gfxmenu/theme_loader.c:read_property: expected separator
#           after property name `boot_menu'.
# ════════════════════════════════════════════════════════════════════

desktop-image: "background.png"
desktop-color: "{NYX_VOID}"
title-text: ""
message-color: "{GLACIER[6]}"
message-bg-color: "{NYX_VOID}"
terminal-font: "Inter Regular 12"
terminal-box: "terminal_box_*.png"
terminal-border: "0"

+ boot_menu {{
    left   = 15%
    top    = 25%
    width  = 70%
    height = 62%

    item_font           = "Inter Bold 16"
    item_color          = "{GLACIER[5]}"
    selected_item_font   = "Inter Bold 16"
    selected_item_color  = "{GLACIER[6]}"

    item_height     = 32
    item_padding    = 6
    item_spacing    = 8
    item_icon_space = 0
    icon_width      = 0
    icon_height     = 0

    scrollbar = false
}}

+ progress_bar {{
    id           = "__timeout__"
    left         = 15%
    top          = 90%
    width        = 70%
    height       = 16
    font         = "Inter Regular 12"
    text_color   = "{GLACIER[5]}"
    fg_color     = "{GLACIER[0]}"
    bg_color     = "{NYX_INK_FADED}"
    border_color = "{GLACIER[4]}"
    text         = "@TIMEOUT_NOTIFICATION_LONG@"
}}
"""
    (grub_dir / "theme.txt").write_text(theme_txt)


# ── PLYMOUTH ─────────────────────────────────────────────────────────────

def build_hero(repo_root: Path, inter_ttc: Path) -> Image.Image:
    bg = load_wallpaper(repo_root).convert("RGBA")
    w, h = bg.size

    max_width = int(w * 0.82)
    size = int(h * 0.16)
    font = None
    measurer = ImageDraw.Draw(Image.new("L", (1, 1)))
    while size > 10:
        font = ImageFont.truetype(str(inter_ttc), size=size,
                                   index=FACE_INTER_DISPLAY_BOLD)
        l, t, r, b = measurer.textbbox((0, 0), WORDMARK_TEXT, font=font)
        if (r - l) <= max_width:
            break
        size -= 4
    l, t, r, b = measurer.textbbox((0, 0), WORDMARK_TEXT, font=font)
    tw, th = r - l, b - t
    pad = max(20, size // 3)

    # crisp text + a soft glacier[0] glow behind it, both baked into the
    # PNG: Plymouth runs in the initramfs with no Inter available, so the
    # wordmark must be pixels, not a live Image.Text() call.
    glyph = Image.new("L", (tw + pad * 2, th + pad * 2), 0)
    gd = ImageDraw.Draw(glyph)
    gd.text((pad - l, pad - t), WORDMARK_TEXT, font=font, fill=255)
    glow_mask = glyph.filter(ImageFilter.GaussianBlur(radius=max(4, size // 10)))

    glow_rgb = hex_to_rgb(GLACIER[0])
    glow_layer = Image.new("RGBA", glyph.size, glow_rgb + (0,))
    glow_layer.putalpha(glow_mask.point(lambda v: int(v * 0.85)))

    text_rgb = hex_to_rgb(GLACIER[6])
    text_layer = Image.new("RGBA", glyph.size, text_rgb + (0,))
    text_layer.putalpha(glyph)

    x = (w - glyph.width) // 2
    y = int(h * 0.46) - glyph.height // 2

    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    canvas.alpha_composite(glow_layer, (x, y))
    canvas.alpha_composite(text_layer, (x, y))

    out = Image.alpha_composite(bg, canvas).convert("RGB")
    return out


PLYMOUTH_SCRIPT = """\
// ════════════════════════════════════════════════════════════════════
// suxyn.script — Nyxus Suxyn boot splash
//
// Generated by bin/compose-boot-art.py. hero.png already carries the
// wordmark (baked at compose time — Plymouth has no Inter in the
// initramfs), so this script only scales it to the panel and holds it,
// plus a status line and a LUKS password prompt for encrypted installs.
// ════════════════════════════════════════════════════════════════════

screen.w = Window.GetWidth();
screen.h = Window.GetHeight();

hero.sprite = Sprite();
hero.sprite.SetX(0);
hero.sprite.SetY(0);
hero.sprite.SetZ(0);
hero.sprite.SetImage(Image("hero.png").Scale(screen.w, screen.h));

// Boot status line, bottom-left, dim — only interesting when something
// is wrong, so it should not compete with the wordmark.
status.sprite = Sprite();
status.sprite.SetX(screen.w * 0.04);
status.sprite.SetY(screen.h * 0.93);
status.sprite.SetZ(10);

fun MessageCallback(text) {
    status.sprite.SetImage(Image.Text(text, 0.62, 0.69, 0.80, 0.75, "Sans 9"));
}
Plymouth.SetMessageFunction(MessageCallback);

// LUKS password prompt, centered, appears only when Calamares shipped
// an encrypted install and the initramfs needs the passphrase.
prompt.sprite = Sprite();
prompt.sprite.SetZ(20);
prompt.sprite.SetOpacity(0);
prompt.shown = 0;
bullet.count = 0;

fun ShowPrompt(text) {
    prompt.image = Image.Text(text, 0.93, 0.95, 1.0, 1.0, "Sans 11");
    prompt.sprite.SetImage(prompt.image);
    prompt.sprite.SetX((screen.w - prompt.image.GetWidth()) / 2);
    prompt.sprite.SetY(screen.h * 0.62);
    prompt.sprite.SetOpacity(1);
    prompt.shown = 1;
}

fun ClearBullets() {
    for (i = 0; i < bullet.count; i++) {
        bullets[i].SetOpacity(0);
    }
    bullet.count = 0;
}

fun DisplayPasswordCallback(prompt_text, bullets_count) {
    if (prompt_text == "") prompt_text = "Password";
    ShowPrompt(prompt_text);
    ClearBullets();
    dot = Image.Text("*", 0.50, 0.90, 1.0, 1.0, "Sans 11");
    total_w = bullets_count * (dot.GetWidth() + 6);
    for (i = 0; i < bullets_count; i++) {
        bullets[i] = Sprite(dot);
        bullets[i].SetX((screen.w - total_w) / 2 + i * (dot.GetWidth() + 6));
        bullets[i].SetY(screen.h * 0.68);
        bullets[i].SetZ(20);
        bullets[i].SetOpacity(1);
    }
    bullet.count = bullets_count;
}
Plymouth.SetDisplayPasswordFunction(DisplayPasswordCallback);

fun DisplayNormalCallback() {
    ClearBullets();
    if (prompt.shown) {
        prompt.sprite.SetOpacity(0);
        prompt.shown = 0;
    }
}
Plymouth.SetDisplayNormalFunction(DisplayNormalCallback);
"""


def build_plymouth(repo_root: Path, out_dir: Path, inter_ttc: Path) -> None:
    ply_dir = out_dir / "plymouth"
    ply_dir.mkdir(parents=True, exist_ok=True)

    hero = build_hero(repo_root, inter_ttc)
    hero.save(ply_dir / "hero.png")

    (ply_dir / "suxyn.script").write_text(PLYMOUTH_SCRIPT)

    # Paths inside suxyn.plymouth are where nyxus-refresh-boot-art.sh
    # (PLY_DST) installs the theme, NOT this staging directory — Plymouth
    # reads this file only after it has been copied there.
    ini = """\
[Plymouth Theme]
Name=Nyxus Suxyn
Description=Starlight still, Inter Display ice wordmark — composed by bin/compose-boot-art.py
ModuleName=script

[script]
ImageDir=/usr/share/plymouth/themes/suxyn
ScriptFile=/usr/share/plymouth/themes/suxyn/suxyn.script
"""
    (ply_dir / "suxyn.plymouth").write_text(ini)


# ── main ──────────────────────────────────────────────────────────────

def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo-root", default=None,
                     help="Nyxus Suxyn repo root (default: parent of bin/)")
    ap.add_argument("--out", default=None,
                     help="staging output dir "
                          "(default: ~/.local/share/nyxus/boot-art)")
    args = ap.parse_args()

    repo_root = find_repo_root(args.repo_root)
    out_dir = Path(args.out).expanduser().resolve() if args.out else \
        Path.home() / ".local" / "share" / "nyxus" / "boot-art"

    inter_ttc = find_inter_ttc()
    mkfont = require_grub_mkfont()

    build_grub(repo_root, out_dir, inter_ttc, mkfont)
    build_plymouth(repo_root, out_dir, inter_ttc)

    print(f"boot art composed under {out_dir}")
    for p in sorted((out_dir / "grub").rglob("*")) + \
             sorted((out_dir / "plymouth").rglob("*")):
        print(f"  {p.relative_to(out_dir)}  ({p.stat().st_size} bytes)")
    print()
    print("next: sudo NYXUS_I_MEAN_IT=1 bin/nyxus-refresh-boot-art.sh")
    return 0


if __name__ == "__main__":
    sys.exit(main())
