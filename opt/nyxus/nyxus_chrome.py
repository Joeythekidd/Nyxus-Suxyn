#!/usr/bin/env python3
"""
NYXUS — Shared Chrome Module
Drop-in chrome (rainbow titles, hand-painted graffiti backgrounds, neon
edges, shared CSS) for every NYXUS GTK4 application. One canonical
implementation -- every app imports from here.

Usage in any GTK4 NYXUS app:
    # at top of file (after gi imports)
    import sys, os
    try:
        from nyxus_chrome import install_chrome, rainbow_markup
    except ImportError:
        # LOCAL ONLY. The ISO ships this module in /opt/nyxus beside every
        # app, so an ImportError means sys.path is unusual, not that the
        # module is absent. Never fetch it over the network -- see below.
        try:
            _here = os.path.dirname(os.path.abspath(__file__))
            for _d in (_here, "/opt/nyxus"):
                if _d not in sys.path: sys.path.insert(0, _d)
            from nyxus_chrome import install_chrome, rainbow_markup
        except Exception:
            def install_chrome(*a, **kw): return None
            def rainbow_markup(t): return t

    # in do_activate, AFTER window content is set:
    install_chrome(self.win, page_key="_notepad")    # or "_stickies", etc.

★ DO NOT RESTORE THE NETWORK FALLBACK (WIP-254, 2026-08-10).
    This snippet used to tell every app to urlretrieve nyxus_chrome.py from
    https://nyxus-core.replit.app/api/download/nyxus/nyxus_chrome.py and
    import it on ImportError, and three apps copied it verbatim
    (nyxus_control.py, nyxus_stickies.py, nyxus_sysmon_gtk.py). That is
    remote code execution with no TLS pinning, no checksum and no
    signature, against a host this very file calls retired a few dozen
    lines down. This docstring is where the pattern came from, which is why
    it is fixed here too even though a docstring cannot execute -- the next
    app to be written would have copied it again. Gate 13q13 fails the
    build if any /opt/nyxus module regains a network import path.

© 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
"""
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import Gtk, Gdk, GLib, GdkPixbuf  # noqa: E402

import cairo  # type: ignore
# `os` is load-bearing and was missing (fixed 2026-08-11, Agent S). Without
# it install_chrome raised NameError at the NYXUS_COSMIC_BACKDROPS lookup —
# on EVERY window, in EVERY app. Nobody saw it because every caller wraps the
# call in `try: install_chrome(...) except Exception: pass`, so the window
# still appeared, just missing everything the function does after that line:
# the rainbow hero title and the hover-scramble walk (plus its +600ms and
# +2000ms re-walks). Both gates were green throughout — they scan the text of
# these files, they never call them. Proved by running install_chrome from
# the HEAD copy unguarded and watching it raise.
import logging, os, random
from pathlib import Path
from typing import Dict, Optional, Tuple

log = logging.getLogger("nyxus.chrome")

# Bumped with every visible chrome change so apps can log which chrome
# version actually loaded. Curl /api/download/nyxus/nyxus_chrome.py |
# grep NYXUS_CHROME_VERSION to confirm freshness from prod.
NYXUS_CHROME_VERSION = "2026.05.07-r12-darkmirror"

# ── Palette (GALAXY — see nyxus_palette.py for canonical source) ───────
# Cairo float tuples kept here for legacy callers; new code should import
# from nyxus_palette directly.
# 2026-08-10: these four tuples did not hold the colours their own comments
# claimed. Measured: (0.78,0.80,0.84) is #c7ccd6 and (0.41,0.43,0.47) is
# #696e78 — near-neutral greys at chroma 0.06, while the ladder they named
# (#a9b3d9 / #6c76a8) carries a blue cast at chroma 0.19-0.24. So the comment
# was wrong twice over: wrong about the value, and naming a rung the text
# ladder had already retired. Re-derived from nyxus_palette's CURRENT ladder
# (WHITE_OFF / GREY_LIGHT / GREY_MID / GREY_TERTIARY) so the legacy Cairo
# callers and the CSS agree on one set of colours.
DM_WHITE      = (1.000, 1.000, 1.000)   # #ffffff  WHITE_PURE
DM_OFFWHITE   = (0.953, 0.933, 0.949)   # #f3eef2  WHITE_OFF   (text)
DM_GREY_LIGHT = (0.831, 0.812, 0.831)   # #d4cfd4  GREY_LIGHT  (text_muted)
DM_GREY_MID   = (0.831, 0.812, 0.831)   # #d4cfd4  GREY_MID    (text_muted)
DM_GREY_TERT  = (0.698, 0.682, 0.702)   # #b2aeb3  GREY_TERTIARY (text_dim)
# ^ v1.0, Black from the Glass (owner, 2026-12-18): app chrome is white-only. These four follow
#   nyxus_palette's same-named constants (hue out, same luminance); every colour literal in CHROME_CSS below went the same way.
DM_INK        = (0.000, 0.000, 0.000)   # #000000

# Mono ramp used by rainbow_markup (was a 7-color neon cycle, now a
# monochrome white→grey→ink shimmer matching GALAXY).
#
# 2026-08-10: the three grey stops were #a9b3d9 — the text_muted rung the
# ladder retired on 2026-08-09 (WIP-232, then WIP-250). This ramp paints the
# per-letter TITLE of every window install_chrome() dresses, so a glyph
# colour here has to follow the text lift; the edge colours that deliberately
# did NOT follow it are _chrome.rim_light/rim_dim, which live elsewhere and
# are untouched. Now the current muted rung, #c9d0e8.
_RAINBOW_HEX = ("#ffffff", "#f4f0f4", "#d4cfd4", "#d4cfd4",
                "#d4cfd4", "#f4f0f4", "#ffffff", "#f4f0f4")


def rainbow_markup(text: str) -> str:
    """Per-letter Pango spans cycling through the GALAXY mono ramp
    (white → off-white → grey → mid-grey → back). Whitespace stays
    neutral so the readable letters do the shimmer."""
    out, i = [], 0
    for ch in text:
        if ch.isspace():
            out.append(ch); continue
        col = _RAINBOW_HEX[i % len(_RAINBOW_HEX)]
        esc = (ch.replace("&", "&amp;").replace("<", "&lt;")
                  .replace(">", "&gt;"))
        out.append(f'<span foreground="{col}">{esc}</span>')
        i += 1
    return "".join(out)


# ── Urban-alien image background (page-aware) ───────────────────────────────
# This pool WAS `nyxus-graffiti-01..24`, and those were the wrong pictures: the
# 2026-07-30 style audit measured them at 16-74% of their colour weight outside
# the urban-alien hue arc, six of them more than half white, all of them between
# 192x108 and 300x168 px — rainbow paint-splatter stock art, upscaled ~6x behind
# every NYXUS window. One even carried a VectorStock watermark. The owner's
# instruction was "the same style" everywhere, measured against the body-shop
# mural, so the pool now points at the 28-image urban-alien rotation set, which
# already scores on-spec (off-arc ~0.0%, 1536x1024) and needed no new art.
#
# nyxus-rot-black-void is deliberately absent: 99.8% pure black with one star,
# which behind a window is indistinguishable from having no background at all.
# ⛔ 2026-08-05 — THE LAST OF THE ALIEN BUILD, sitting armed in a code path
# nobody was calling. This held the 27-image urban-ALIEN rotation set —
# `alien-block-party`, `beam-down`, `saucer-fleet`, `court-saucer`,
# `deep-void-stars` — as the mural `GraffitiBackground` paints behind a NYXUS
# window.
#
# **Correction, so the next reader is not misled:** this is NOT what the owner
# was seeing when he reported "there's stars in the background of some of
# these apps". That was `nyxus_cosmic_bg`'s animated starfield, disabled in
# `install_chrome` below. `GraffitiBackground` is currently instantiated
# nowhere — install_chrome stopped embedding a mural at r4. So this list was
# dormant, not visible. It is fixed anyway, because dormant is one edit away
# from shipping, and it is exactly the shape of the four identity leaks this
# project has already found the hard way.
#
# Why four identity passes and three gates all missed it: these are FILENAMES
# in a Python list. `13pq` greps for alien branding strings, `13pr` greps for
# alien hexes, and the bake's sweep rewrites hardcoded *wallpaper paths* in
# configs. None of them look at a list of image basenames inside an app
# module, and none could tell `nyxus-rot-rooftop.png` from anything else.
# Gate `13pt` now asserts this pool by name.
#
# The pool is the Suxyn set: rendered for this build against the galaxy ramp,
# near-black ground, no saucers. They live in /usr/share/backgrounds/nyxus,
# which is already on _LOCAL_IMAGE_DIRS, so they resolve offline with no fetch.
_IMAGE_POOL = [
    "suxyn-concrete-rose.png",           "suxyn-twin-moons.png",
    "suxyn-tatra-nocturne.png",          "suxyn-urban-astronaut.png",
    "suxyn-liquid-horizon.png",          "suxyn-horizon-sweep.png",
]
_IMAGE_CACHE_DIR = Path.home() / ".cache" / "nyxus" / "graffiti"

# Local-only sources. The ISO ships every mural, so app backgrounds render
# OFFLINE, always (rev 2026-07-23; made absolute by WIP-254 on 2026-08-10).
#
# `_IMAGE_BASE_URL = "https://nyxus-core.replit.app/api/download/nyxus"` stood
# here, described in this very comment as "the old production server is
# retired" and "a dev-only last resort". It was neither dev-only nor harmless:
# two live call sites curl'd it — one synchronously, with a 20 s timeout, on
# any machine whose mural was missing. A retired hostname the project no
# longer controls is not a fallback, it is an open slot. Both call sites are
# gone; these dirs are now the only source there is.
#
# The rotation/ subdirs are NOT optional (rev 2026-07-30). Every nyxus-rot-*.png
# lives one level down, so with only the three parent dirs listed here
# _seed_from_local would miss the entire pool and every app window would fall
# back to flat cream while trying to fetch from a server that no longer exists.
# This is the same subdir miss that made 27 of the 32 rotation wallpapers absent
# from every stick baked before 2026-07-29.
_LOCAL_IMAGE_DIRS = [
    Path.home() / ".config" / "hypr" / "walls",
    Path.home() / ".config" / "hypr" / "walls" / "rotation",
    Path("/opt/nyxus-cache/hypr-walls"),
    Path("/opt/nyxus-cache/hypr-walls/rotation"),
    Path("/usr/share/backgrounds/nyxus"),
    Path("/usr/share/backgrounds/nyxus/rotation"),
]


def _seed_from_local(name: str) -> bool:
    """Copy `name` from a local wall dir into the graffiti cache if present, so
    the rest of the pipeline finds it with no network. Returns True on success
    (or if it is already cached)."""
    import shutil
    dst = _IMAGE_CACHE_DIR / name
    try:
        if dst.exists() and dst.stat().st_size > 1024:
            return True
    except Exception:
        pass
    for _d in _LOCAL_IMAGE_DIRS:
        src = _d / name
        try:
            if src.exists() and src.stat().st_size > 1024:
                _IMAGE_CACHE_DIR.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(src, dst)
                return True
        except Exception:
            continue
    return False

# Frost tile assets — small repeatable textures used as background-image
# fills inside cards / headerbars. Fetched once at chrome install time and
# substituted into CHROME_CSS via __NYX_TILE_*__ placeholders. Failing to
# fetch is fine — placeholder becomes empty, CSS falls back to flat cream.
_FROST_TILE_GRID   = "nyxus-frost-tile-grid.png"
_FROST_TILE_GLYPHS = "nyxus-frost-tile-glyphs.png"
# The rose chrome tile (2026-08-09, owner's ask): solid chrome surfaces carry
# the concrete-rose's OWN texture and colors — real pixels cut from
# suxyn-concrete-rose.png by scripts/render-rose-chrome.py, mirror-tiled
# seamless, darkened to 42% value so headerbar/sidebar text stays legible.
# "I didn't want just a plain look — that exact look from the rose, texture,
# style… and exact colors, not guessing it either."
_ROSE_TILE_DEEP    = "nyxus-rose-tile-deep.png"
_FROST_TILE_ASSETS = [_FROST_TILE_GRID, _FROST_TILE_GLYPHS, _ROSE_TILE_DEEP]


def _ensure_frost_tile(name: str) -> str:
    """Ensure the named frost tile exists in the local cache. Returns a
    file:// URL string usable inside a GTK CSS background-image rule, or
    empty string if the tile could not be fetched."""
    try:
        _IMAGE_CACHE_DIR.mkdir(parents=True, exist_ok=True)
    except Exception as e:
        log.warning("frost tile cache dir: %s", e)
        return ""
    local = _IMAGE_CACHE_DIR / name
    if not (local.exists() and local.stat().st_size > 1024):
        _seed_from_local(name)  # local-first (offline); no-op if not shipped
    # No network fallback (WIP-254, 2026-08-10). This used to curl the tile
    # from the retired nyxus-core.replit.app; every mural ships on the ISO and
    # _seed_from_local above already found it, or it is genuinely not shipped
    # and the caller degrades to a flat ground. A fetch here bought nothing
    # except a 20 s stall on a machine with no route and a live dependency on
    # a hostname this project no longer controls.
    if local.exists() and local.stat().st_size > 1024:
        return f"file://{local}"
    return ""

# Per-app default image picks. Each NYXUS app has a signature mural.
# These are INDICES into _IMAGE_POOL, and the pool was repointed on 2026-07-30
# from the off-style graffiti splatter to the urban-alien rotation set, so every
# app now wears a different (and on-style) scene than it did. The indices are
# all < 27 so nothing falls out of range; the old per-key notes described the
# retired splatter art and have been removed rather than left lying.
_PAGE_IMAGE_OVERRIDE = {
    # nyxus_settings page keys
    "_home":         0,
    "account":       16, "display":       3,  "network":       4,
    "bluetooth":     7,  "sound":        12,  "keyboard":      6,
    "mouse":        15,  "power":        11,  "appearance":   10,
    "workspaces":    5,  "datetime":      9,  "notifications":13,
    "users":        14,  "privacy":      12,  "apps":          1,
    "storage":       1,  "language":      2,  "a11y":          5,
    "printers":      8,  "gaming":        3,  "developer":     8,
    "wallpaper":    10,  "fonts":         6,  "about":         0,
    # other NYXUS apps
    "_notepad":      6,   "_stickies":    10,  "_sysmon":       8,
    "_control":     11,   "_terminal":     8,  "_weather":      9,
    "_quicksettings": 7,  "_widgets":      4,  "_web":          0,
}


class GraffitiBackground(Gtk.DrawingArea):
    """Hand-painted graffiti mural behind any NYXUS window. Cover-fits
    the picked image, lays a soft radial vignette over it, plus a faint
    pink edge bloom. Images live in ~/.cache/nyxus/graffiti/ and are
    fetched async on first launch from the api-server."""

    def __init__(self, page_key: str = "_home"):
        super().__init__()
        self.set_hexpand(True); self.set_vexpand(True)
        self.set_can_target(False)  # never steals clicks
        self.add_css_class("nyx-graffiti-host")
        self.set_draw_func(self._draw)
        self._page_key = page_key if page_key in _PAGE_IMAGE_OVERRIDE else "_home"
        self._pixbuf_cache: Dict[str, GdkPixbuf.Pixbuf] = {}
        self._scaled_cache: Dict[Tuple[str, int, int], GdkPixbuf.Pixbuf] = {}
        try:
            _IMAGE_CACHE_DIR.mkdir(parents=True, exist_ok=True)
        except Exception as e:
            log.warning("graffiti cache dir: %s", e)

    def set_page_key(self, key: str):
        new = key if key in _PAGE_IMAGE_OVERRIDE else "_home"
        if new == self._page_key: return
        self._page_key = new
        self.queue_draw()

    def _image_for_page(self, key: str) -> str:
        idx = _PAGE_IMAGE_OVERRIDE.get(key)
        if idx is None:
            idx = abs(hash(("nyx-graffiti-pick", key))) % len(_IMAGE_POOL)
        # WRAP, do not clamp. _PAGE_IMAGE_OVERRIDE holds indexes up to 16 from
        # when the pool was 27 alien murals; the Suxyn pool is six. A clamp
        # (`min(idx, len-1)`) would collapse every page numbered 5 or higher
        # onto the same last image, which is most of Settings. Modulo spreads
        # them and stays correct whatever the pool size becomes next.
        idx = abs(idx) % len(_IMAGE_POOL)
        return _IMAGE_POOL[idx]

    def _load_pixbuf(self, name: str) -> Optional[GdkPixbuf.Pixbuf]:
        if name in self._pixbuf_cache:
            return self._pixbuf_cache[name]
        local = _IMAGE_CACHE_DIR / name
        if local.exists() and local.stat().st_size > 1024:
            try:
                pb = GdkPixbuf.Pixbuf.new_from_file(str(local))
                self._pixbuf_cache[name] = pb
                return pb
            except Exception as e:
                log.warning("graffiti load %s: %s", name, e)
                try: local.unlink()
                except Exception: pass
        # local-first: the ISO ships every graffiti mural, so seed from disk
        # and render immediately — no network needed (rev 2026-07-23).
        if _seed_from_local(name):
            try:
                pb = GdkPixbuf.Pixbuf.new_from_file(str(local))
                self._pixbuf_cache[name] = pb
                return pb
            except Exception as e:
                log.warning("graffiti load(local) %s: %s", name, e)
        # No network fallback (WIP-254, 2026-08-10). The async curl that used
        # to live here fetched murals from the retired nyxus-core.replit.app.
        # _seed_from_local above is the only source now: every mural in
        # _IMAGE_POOL ships in /usr/share/backgrounds/nyxus, which is already
        # on _LOCAL_IMAGE_DIRS. If it is not on disk it is not shipped, and
        # returning None lets the caller paint the flat ground instead of
        # spawning a thread to talk to a hostname this project retired.
        # `_on_fetched` went with it — grep proved that worker was its only
        # caller — and so did the `_fetch_inflight` set it drained.
        return None

    def _scaled_for(self, name: str, w: int, h: int) -> Optional[GdkPixbuf.Pixbuf]:
        bw = max(64, (w // 32) * 32)
        bh = max(64, (h // 32) * 32)
        ck = (name, bw, bh)
        if ck in self._scaled_cache:
            return self._scaled_cache[ck]
        src = self._load_pixbuf(name)
        if src is None: return None
        sw, sh = src.get_width(), src.get_height()
        if sw <= 0 or sh <= 0: return None
        scale = max(bw / sw, bh / sh)  # COVER fit
        tw, th = max(1, int(sw * scale)), max(1, int(sh * scale))
        try:
            scaled = src.scale_simple(tw, th, GdkPixbuf.InterpType.BILINEAR)
        except Exception as e:
            log.warning("graffiti scale %s: %s", name, e)
            return None
        if len(self._scaled_cache) > 6:
            self._scaled_cache.pop(next(iter(self._scaled_cache)))
        self._scaled_cache[ck] = scaled
        return scaled

    def _draw(self, area, cr, w, h, _=None):
        # PURE black baseline
        cr.set_source_rgba(0.0, 0.0, 0.0, 1.0)
        cr.rectangle(0, 0, w, h); cr.fill()

        img_name = self._image_for_page(self._page_key)
        scaled = self._scaled_for(img_name, w, h)
        if scaled is not None:
            sw, sh = scaled.get_width(), scaled.get_height()
            ox = (w - sw) // 2
            oy = (h - sh) // 2
            cr.save()
            cr.rectangle(0, 0, w, h); cr.clip()
            Gdk.cairo_set_source_pixbuf(cr, scaled, ox, oy)
            cr.paint()
            cr.restore()

            # softer vignette -- lets the wall breathe through
            try:
                pat = cairo.RadialGradient(w / 2, h / 2, 0,
                                           w / 2, h / 2, max(w, h) * 0.7)
                pat.add_color_stop_rgba(0.00, 0.0, 0.0, 0.0, 0.36)
                pat.add_color_stop_rgba(0.55, 0.0, 0.0, 0.0, 0.52)
                pat.add_color_stop_rgba(1.00, 0.0, 0.0, 0.0, 0.70)
                cr.set_source(pat)
            except Exception:
                cr.set_source_rgba(0.0, 0.0, 0.0, 0.50)
            cr.rectangle(0, 0, w, h); cr.fill()

            # faint top/bottom edge bloom (was pink; hue out, same luminance, 2026-12-18)
            try:
                pat2 = cairo.LinearGradient(0, 0, 0, h)
                pat2.add_color_stop_rgba(0.00, 0.580, 0.569, 0.584, 0.07)
                pat2.add_color_stop_rgba(0.50, 0.580, 0.569, 0.584, 0.00)
                pat2.add_color_stop_rgba(1.00, 0.580, 0.569, 0.584, 0.07)
                cr.set_source(pat2)
                cr.rectangle(0, 0, w, h); cr.fill()
            except Exception:
                pass


# ── Shared NYXUS chrome CSS -- "godsapp visual language", system-wide. ────
# Reference: the godsapp screenshot — transparent window so the graffiti
# mural shows through, translucent dark inner panels, semi-opaque entries
# /textviews where text needs to be readable, and rainbow-cycling neon
# button outlines with handwritten Inter labels. We promote godsapp's
# `* { font-family: 'Inter Display', 'Inter', 'Cantarell', 'DejaVu Sans', sans-serif}` universal rule across every NYXUS app, with
# a `.nyx-mono` opt-out class for places that genuinely need a monospace
# face (terminals, code editors, log views). This CSS is loaded at
# Gtk.STYLE_PROVIDER_PRIORITY_USER so it overrides each app's own
# APPLICATION provider — apps don't have to opt-in.
CHROME_CSS = """
/* ═══════════════════════════════════════════════════════════════════════ *
 *  NYXUS UNIVERSAL APP CHROME · GALAXY · rev 2026-05-07 r12         *
 *                                                                         *
 *  System-wide unified frosted glass for every NYXUS GTK4 app + flyout.  *
 *  Loads at GTK_STYLE_PROVIDER_PRIORITY_USER so it overrides every       *
 *  per-app provider (priority APPLICATION) — no app code changes needed. *
 *                                                                         *
 *  PALETTE — NYXUS GLASS (spec: docs/DESIGN_LANGUAGE_NYXUS_GLASS_2026-08-05) *
 *  One material: a cool green-teal near-black, because glass is green in    *
 *  section and that is also where the galaxy sweep starts. Every ground     *
 *  below moved off the inherited violet-black on 2026-08-05 (WIP-56/57);    *
 *  the LUMA of each was preserved exactly, so only the hue changed.         *
 *  THE BODY OF EVERY SURFACE IS TWO RAMPS, NOT A NUMBER (WIP-470):         *
 *      ground   rgba(4,3,10,.84) -> rgba(3,2,8,.89) -> rgba(3,2,8,.93)      *
 *               shell/Theme.qml swellGroundTop/Mid/Foot — what the Start   *
 *               menu and the desktop widgets actually draw                 *
 *      surface  rgba(7,5,17,.15) -> rgba(6,4,14,.20) -> rgba(7,5,17,.34)    *
 *               surfaceTop/Mid/Deep, aliased from the bar's shelf ladder   *
 *  The flat rgba(6, 4, 14, 0.66) that stood here called itself             *
 *  `glassFillStrong` and "the same value the Start menu carries". It had   *
 *  stopped being that, and the sentence outlived the fact by two days.     *
 *      #edf1ff  primary text (off-white)                                 *
 *      #c9d0e8  secondary text                                           *
 *      #a8aecc  tertiary / disabled                                      *
 *      #ffffff  pure white (only on hover halos + selected pip)          *
 *                                                                         *
 *  CHROME IS THE START MENU'S GLASS (2026-08-12, OWNER OVERTURN).         *
 *  Was "CHROME IS SOLID AND IT IS ROSE (2026-08-08)": plum rungs at FULL  *
 *  alpha, #2a0f3f body, #1c0628 backdrop, plus the rose TEXTURE on the    *
 *  headerbar and sidebar. He reversed it on a booted ISO — "still shows   *
 *  that redish rose colors and the image of the rose texture and thats    *
 *  not what it is supposed to be". Bodies are the two ramps above; rose   *
 *  keeps #b02478 rules, #ff4f9e the mark, #d24bea the light off it.       *
 *  Glass carries, solid signals — nine parts glass to one part solid.     *
 * ═══════════════════════════════════════════════════════════════════════ */

/* ── libadwaita's own named colours ────────────────────────────────────────
 * Added 2026-08-05. Nothing in this build had ever defined them, so every
 * widget libadwaita paints from a named colour rather than from a selector
 * — sidebars, split-view panes, cards, popovers, dialogs, the header-bar
 * backdrop — fell through to stock Adwaita grey. Files is the clearest
 * case: its content area was our glass and its sidebar was #140a58, in the
 * same window, and no amount of `box { background: transparent }` reached
 * it because the sidebar is painted from @sidebar_bg_color.
 *
 * These are deliberately mostly ALPHA over the root glass rather than
 * opaque hexes, so the layers read as depth in one material instead of as
 * four flat greys. The opaque ones are the surfaces the compositor gives
 * their own window to (popover, dialog, tooltip) — those have no root
 * beneath them to composite against.
 */
@define-color window_bg_color              #0a080c;
@define-color window_fg_color              #f4f0f4;
@define-color view_bg_color                rgba(7, 6, 9, 0.16);
@define-color view_fg_color                #f4f0f4;

/* ── CHROME IS SOLID AND IT IS ROSE (unified 2026-08-12, WIP-420) ────────── *
 * Every name in this block used to be WHITE AT 1.2-10% ALPHA. White at low
 * alpha over a dark ground is a GREY, which §4.5 bans outright, and gtk-3.0/
 * gtk-4.0 moved off it on 2026-08-08 under this same heading.
 *
 * This file did not move with them, and that is the defect: CHROME_CSS loads
 * at GTK_STYLE_PROVIDER_PRIORITY_USER, which OUTRANKS the gtk-4.0 sheet. So
 * the ~20 apps that import nyxus_chrome had the 08-08 rose migration undone
 * for them, while the apps that do not import it kept it — two chromes in one
 * session, decided by whether an app imports a Python module. That is the
 * "all these different styles going on at once" the owner rejected.
 *
 * These are now byte-for-byte the values gtk-4.0/gtk.css already carries, so
 * the toolkits cannot disagree about what the build is made of. Gate 13us
 * asserts that agreement name by name; retune in BOTH files or it fails.
 *
 * The accent trio below is deliberately NOT unified here — gtk-4.0's accent
 * lives inside the `nyxus-accent-begin/end` markers that nyxus-apply-accent
 * regenerates, so it is that generator's to set, not this file's. */
/* ⚠ WIP-470, 2026-08-12 — OWNER OVERTURN. These were #2a0f3f / #1c0628 /
 * #270834, the plumHaze chrome bodies, on his 2026-08-08 ruling "the outer
 * bars scrollbars ETC are solid and colored ... with the colors from the
 * rose". He reversed it looking at app windows on a booted ISO: "the theme
 * isnt done still shows that redish rose colors and the image of the rose
 * texture and thats not what it is supposed to be", and "i wanted it to have
 * that same look as the start menu and the same as the widgets".
 *
 * A headerbar and a sidebar are chrome sitting ON the window's one slab, not
 * slabs of their own, so their bodies are transparent and the root rule below
 * carries the material for all of them. Rose is not gone — it stays the rim
 * (#b02478) and the mark (#ff4f9e), which is what Theme.qml sec. THE RATION
 * always said it was. It is no longer the BODY of anything.
 * Keep byte-identical with gtk-4.0/gtk.css; gates 13us and 13vd both check. */
@define-color headerbar_bg_color           transparent;
@define-color headerbar_fg_color           #f4f0f4;
/* WIP-520: damped to the widgets' weight, and kept in step with the
 * --headerbar-border-color twin in the :root block below. Two spellings of one
 * name must never disagree (gate 13us, WIP-420). */
@define-color headerbar_border_color       rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
@define-color headerbar_backdrop_color     transparent;
@define-color headerbar_shade_color        rgba(0, 0, 0, 0.42);
@define-color headerbar_darker_shade_color rgba(0, 0, 0, 0.55);

@define-color sidebar_bg_color             transparent;
@define-color sidebar_fg_color             #f4f0f4;
@define-color sidebar_backdrop_color       transparent;
/* WIP-520: damped, in step with --sidebar-border-color below (gate 13us). */
@define-color sidebar_border_color         rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
@define-color sidebar_shade_color          rgba(0, 0, 0, 0.38);
@define-color secondary_sidebar_bg_color   transparent;
@define-color secondary_sidebar_fg_color   #f4f0f4;
@define-color secondary_sidebar_backdrop_color transparent;
/* WIP-520: same long vertical line, same damped weight. */
@define-color secondary_sidebar_border_color   rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
@define-color secondary_sidebar_shade_color    rgba(0, 0, 0, 0.34);

/* A card is an inline surface, not chrome -- it stays glass, but tinted with
 * the plum rather than with white. */
@define-color card_bg_color                rgba(6, 5, 8, 0.34); /* finish 2026-09-08 */
@define-color card_fg_color                #f4f0f4;
@define-color card_shade_color             rgba(0, 0, 0, 0.38);

/* Dialogs and popovers are the DEEP end of the one material: their whole
 * payload is text you must read, over content you do not control. They were
 * opaque #0a0715 here on the argument that a popover is its own compositor
 * surface with no root beneath it. That argument is answered by the
 * compositor, not by opacity — decoration:blur:popups frosts them, and gate
 * 13pu check 12 holds the glass and the blur together as one decision. */
/* WIP-470: was a flat rgba(6, 4, 14, 0.66). A named colour cannot hold a
 * gradient, so this is the Start menu's material sampled at its mid stop —
 * ground rgba(3,2,8,0.89) over surface rgba(6,4,14,0.20) = rgba(3,2,8,0.91).
 * The real three-stop ramp is painted by the popover/menu/tooltip rules. */
@define-color dialog_bg_color              rgba(3, 2, 4, 0.91);
@define-color dialog_fg_color              #f4f0f4;
@define-color popover_bg_color             rgba(3, 2, 4, 0.91);
@define-color popover_fg_color             #f4f0f4;
@define-color popover_shade_color          rgba(0, 0, 0, 0.45);
@define-color thumbnail_bg_color           #110e13;
@define-color thumbnail_fg_color           #f4f0f4;

@define-color shade_color                  rgba(0, 0, 0, 0.40);
@define-color scrollbar_outline_color      rgba(0, 0, 0, 0.55);
/* `borders` is libadwaita's catch-all rule colour -- the line between a
 * sidebar and a content pane, around entries, under list rows. White at 10%
 * is the grey that outlined every square in every app that imports this.
 *
 * ⚠ MOVED 2026-08-17 (task 1b) TO THE **IDLE EDGE**, NOT TO A NEUTRAL, AND THE
 * REASON IS A RESOLVED DOCUMENT CONFLICT. DO NOT "FIX" THIS BACK TO GREY.
 *
 * This is the single highest-leverage border in the build, and THIS file is
 * where it matters: CHROME_CSS loads at GTK_STYLE_PROVIDER_PRIORITY_USER,
 * which per the header at :478 OUTRANKS the gtk-4.0 sheet. Task 1 (eb9c3ff)
 * moved fourteen border values in the sheets and could not move this token;
 * because this file kept the plum, that pass was INVISIBLE in the ~20 apps
 * that import nyxus_chrome, Settings included.
 *
 * Why not rev 3 §1.4's neutral structural rung rgba(255,255,255,0.07): gate
 * 13us check 2 BANS a light neutral at partial alpha as an @define-color value
 * -- "white at 1-10% alpha over a dark ground IS a grey", §4.5 / HORIZON §3.5
 * -- which is exactly what the line above records this token used to be.
 *
 * THE RULING, on the owner's own authority ordering: NYXUS GLASS rev 3's
 * precedence notice states that where that document conflicts with HORIZON,
 * **HORIZON WINS**. HORIZON §3.5's grey ban therefore OUTRANKS §1.4's
 * "structural is neutral, not accent". A structural edge in this palette may
 * not be neutral, because this palette has no neutral to be. It takes the
 * quietest rung of the edge ladder instead: EDGE_IDLE, nyxus_palette.py.
 *
 * #3d6bff is rose[0], the bright teal end of the owner's own swirl ramp, and
 * it is canonical in theme/accent.json (_paint_layers.rose[0]) so 13q11
 * accepts it; min(r,g,b)=10, so 13us check 2 does not see a grey.
 *
 * Gate 13us check 1 requires all 45 shared @define-color names to be
 * byte-equal between this file and gtk-4.0/gtk.css. Retune in BOTH or it
 * fails. The rule-level sites further down use rgba(255,255,255,0.07) instead,
 * because 13us check 2 is scoped to @define-color only and does not reach rule
 * bodies -- that asymmetry is the gate's, not a second opinion. */
@define-color borders                      rgba(129, 126, 130, 0.25); /* finish 2026-09-08 */

/* ⚠ WIP-520, 2026-08-12 — THIS FILE HAD NO `:root` BLOCK AT ALL.
 *
 * GTK 4.16 moved libadwaita's palette from `@define-color` to CSS custom
 * properties and deprecated the old form. gtk-4.0/gtk.css was migrated (it
 * carries both spellings, and says why); this file never was. It loads at
 * GTK_STYLE_PROVIDER_PRIORITY_USER and OUTRANKS that sheet, so on a modern
 * GTK every `@define-color` above is the LOWER-precedence half of a pair whose
 * other half lives in another file -- the exact split that WIP-420 was filed
 * for, one layer up.
 *
 * Only the two BORDER properties are added here, deliberately, because they
 * are the ones this pass measured. libadwaita paints the split-view divider
 * and the headerbar under-edge from these, and because nothing in the build
 * defined them they fell back to `borders` (#b02478) at full strength:
 * rgb(150,24,96), red over green +102, running 762 px down a Settings window,
 * against a desktop-widget rim at +1..+5. Same token, damped to the weight
 * GlassEdge's ground ramp gives it in QML.
 *
 * Migrating the REST of the ladder above into this block is a real and
 * separate job -- it needs its own measurement pass, so it is filed rather
 * than half-done here. */
:root {
  --sidebar-border-color:   rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
  --headerbar-border-color: rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
  --borders:                rgba(129, 126, 130, 0.25); /* finish 2026-09-08 */
  --card-bg-color:          rgba(6, 5, 8, 0.34); /* finish 2026-09-08 */
}

/* TRK-3000 — libadwaita accent trio is glacier ice, never rose/plum as a
 * fill. Stops are `_paint_layers.glacier` + `_palette_fixed.void`.
 *
 *   accent_bg_color  FILL behind a switch / .primary / suggested-action
 *                    = glacier[5] #d9d5ff
 *   accent_color     STANDALONE text, icons and links on the dark ground
 *                    = glacier[0] #cba0ff (14.50:1 on the void)
 *   accent_fg_color  ink ON that ice fill = void #05030f (15.21:1).
 *                    White on glacier[5] was 4.02:1.
 *
 * #b02478 remains a seam token, never a fill. Keep this trio lockstep with
 * gtk-3.0/gtk-4.0 `nyxus-accent-begin/end` or the import split returns. */
@define-color accent_color                 #b5b2b7;
@define-color accent_bg_color              #0a080c;
@define-color accent_fg_color              #f4f0f4;

@define-color destructive_color            #ff5c7a;
@define-color destructive_bg_color         #ff2d55;
@define-color destructive_fg_color         #050407;
@define-color success_color                #2cf597;
@define-color success_bg_color             #2cf597;
@define-color success_fg_color             #050407;
@define-color warning_color                #d8a464; /* finish 2026-09-08 */
@define-color warning_bg_color             #9b621b;
@define-color warning_fg_color             #050407;
@define-color error_color                  #ff5c7a;
@define-color error_bg_color               #ff2d55;
@define-color error_fg_color               #050407;

/* -- Root window: DEEP GALAXY GLASS. ---------------------------------------
 * This was `transparent`, on the theory that Hyprland's blur would fill it
 * in. It does not. Blur frosts what sits behind a TRANSLUCENT surface; an
 * alpha-0 root is not translucent, it is absent, so there is nothing to
 * frost and the compositor hands you the window behind, unblurred. Every
 * app rendered as a window-shaped hole: Settings, Files and the Store were
 * all legible through each other at once, and the terminal showed three
 * apps through its own scrollback.
 *
 * The glass belongs to the app now, so legibility no longer depends on a
 * compositor setting in another file. Blur still runs and still softens the
 * wallpaper behind the 6% that is left open — it is polish now, not the
 * load-bearing part.
 *
 * `.nyx-transparent` keeps its hole: it is the explicit opt-in for the
 * surfaces that really do want the wallpaper straight through.
 */
/* -- and the glass EDGE, the same four cues the shell's chrome carries -----
 * The owner asked for one material across the whole build: "this sharp glass
 * look like the bottom bar ... throughout the build including all apps menus
 * flyouts ETC so it can be the build theme." `shell/GlassEdge.qml` is the
 * definition; these are the same numbers in CSS, so an app window and the
 * horizon are one slab seen at two sizes.
 *
 *   the Crown  1 px of the galaxy sweep along the very top edge
 *   the Lip    3 px of TINTED band under it — the pane seen edge-on, which is
 *              the one cue that gives a flat surface thickness. Tinted and
 *              not black: over a near-black desktop a black band darkens
 *              nothing, and the crown goes back to being a line drawn on a
 *              photograph
 *   the Sheen  30 px of light lying along the upper face
 *   the Glaze  light standing IN the pane, entering at the top and deepening
 *              toward the foot
 *
 * Layer order is CSS's — first listed paints on top — and the 135 deg ambient
 * sweep that was here before is kept unchanged as the last layer.
 *
 * VERIFIED BY LOOKING, because the first attempt at this was wrong in a way
 * no gate could see: a throwaway GTK4 window was rendered against this exact
 * file (`XDG_CONFIG_HOME` pointed at a copy of the skel) and photographed. A
 * column through the top edge reads 0x233769 for the crown, then 0x151A21 for
 * the lip, then 0x222934 for the lit face — specular line, section, face, the
 * same profile the bar measures. Multi-layer `background-image` with
 * `background-size`/`background-position` lists IS supported by GTK 4.
 */
/* THE BODY IS THE START MENU'S, AND IT IS TWO RAMPS RATHER THAN ONE NUMBER.
 *
 * This was a flat `rgba(6, 4, 14, 0.66)` under a comment asserting it was
 * "the same value the Start menu's body carries, not a colour chosen to look
 * like it". By 2026-08-12 that sentence was simply false: the Start menu
 * draws swellGround over surface (Launcher.qml:709-711, GlassEdge.qml), which
 * is a gradient. A flat 0.66 is precisely the "black rectangle with a rim on
 * it" GlassEdge.qml exists to name — and because the claim lived in a comment
 * rather than in a gate, it survived three reports that the theme was unified,
 * until the owner saw it himself on a booted ISO.
 *
 * The last two layers below are the Start menu's own two ramps, value for
 * value, so the sentence is now true by construction. This file matters more
 * than the two skel sheets: CHROME_CSS loads at
 * GTK_STYLE_PROVIDER_PRIORITY_USER and OUTRANKS gtk-4.0/gtk.css, so whatever
 * is here is what the ~20 apps that import nyxus_chrome actually wear.
 *
 * Retune this, gtk-4.0/gtk.css and gtk-3.0/gtk.css TOGETHER or gates 13pu and
 * 13vd fail: GTK applies whichever it reaches first, so a disagreement means
 * the material an app wears depends on how it was launched. */
window, window.background, window.solid-csd,
window > .background, window > .solid-csd {
    /* ── 0 · THE OPAQUE FLOOR · Theme.elevated (see WIDGET MATERIAL below) ─────────────────────────── *
     * TRK-3372. This was `surfaceTop` — rgba(7, 5, 17, 0.15) — a FALLBACK,
     * on the reasoning that a build mishandling the layer list should
     * degrade to glass rather than to WIP-19's hole. That reasoning is
     * kept and improved: an opaque floor degrades to a floor, which is
     * neither a hole nor a wall of the wrong colour.
     *
     * It is also the layer this sheet never had. `shell/SetSlab.qml`
     * (TRK-3310) measured what its absence costs: 10.6% of whatever is
     * BEHIND the window reaches the eye through the stack, which is why
     * the owner's terminal read straight through a Settings window. With
     * the floor it is 0.0%, and the composited colour does not move —
     * SetSlab's own arithmetic block carries the sum. */
    background-color: #060508;
    background-image:
        /* ── 3 · THE GLASS EDGE · shell/GlassEdge.qml at `body: 0` ─────── *
         * Crown, Lip, Sheen, Glaze, Bleed. FIVE background layers here and
         * ONE child item in QML, because CSS has no child items — the same
         * component seen from the same side, not a second recipe.
         *
         * ⚠ THE CROWN WAS THE FIVE-STOP GALAXY SWEEP until TRK-3372, at
         * alpha 0.44. `shaders/pane.frag:116` draws it as vec3(0.82, 0.88,
         * 1.00) — plain light — and a widget has no rainbow along its top
         * edge, so the sweep was the loudest single reason an app window
         * did not read as one of them. Same move TRK-3271 already made on
         * `.headrule`; reversing it is one gradient. */
        linear-gradient(to bottom,
            rgba(227, 222, 226, 0.38),
            rgba(227, 222, 226, 0.38)),
        linear-gradient(to bottom,
            rgba(8, 6, 10, 0.52),
            rgba(8, 6, 10, 0.00)),
        linear-gradient(to bottom,
            rgba(244, 240, 244, 0.055),
            rgba(244, 240, 244, 0.000)),
        linear-gradient(to bottom,
            rgba(195, 191, 196, 0.000)   0%,
            rgba(108, 105, 109, 0.000)  30%,
            rgba(9, 8, 11, 0.000) 100%),
        /* The bleed — `shaders/bleed.frag:82-87`, pool for pool. This sheet
         * did not carry it while gtk-4.0/gtk.css did, so a window drawn by
         * an app that imports this module was a clean linear ramp and the
         * same window under the skel sheet mottled. One material. */
        /* corners-1218 (the owner, P1-T7): pools 1 and 3 ON for the window, in the shell glass's own
         * plum (nyxus_palette BLEED_A / BLEED_C, the same numbers). They were written here with alpha
         * 0.000, which is why a helper app's window was one flat near-black. The ground under them is
         * untouched, and they fade to nothing, so the middle of the window stays that ground. */
        radial-gradient(ellipse 62% 48% at 17% 11%,
            rgba(85, 20, 75, 0.360)   0%,
            rgba(85, 20, 75, 0.000)  70%),
        radial-gradient(ellipse 44% 58% at 83% 74%,
            rgba(122, 119, 123, 0.000)   0%,
            rgba(122, 119, 123, 0.000)  72%),
        radial-gradient(ellipse 72% 38% at 52% 97%,
            rgba(85, 20, 75, 0.260)   0%,
            rgba(85, 20, 75, 0.000)  68%),
        /* ── 2 · THE GROUND RAMP · Theme.swellGround Top/Mid/Foot ──────── *
         * Identical to what `SetSlab.qml` and `Widgets.qml` draw as a child
         * OVER the paint. Mid at 50%, which is what those two draw;
         * GlassEdge's own 55% belongs to its `body: 1` gradient, and there
         * is no body in this stack.
         *
         * NOT swellTop/Mid/Foot (0.68/0.76/0.82, WIP-259): superseded, read
         * by nothing in shell/, and Theme.qml records that at those values
         * "a browser's text still read straight through". */
        linear-gradient(to bottom,
            rgba(4, 3, 6, 0.84)   0%,
            rgba(3, 2, 4, 0.89)  50%,
            rgba(3, 2, 4, 0.93) 100%),
        /* ── 1 · THE PAINT · Theme.panelMid, alpha 0.34 ────────────────── *
         * TRK-3372. This was the bar's shelf ladder, 0.15 → 0.20 → 0.34,
         * which is a DIFFERENT paint from the one every widget carries —
         * `Launcher.qml`'s `id: card` and `Widgets.qml`'s WidgetChip are
         * both flat `panelMid`. The bar keeps the shelf ladder; it is the
         * one surface that is not this stack, and it is fenced. */
        linear-gradient(to bottom,
            rgba(6, 5, 8, 0.34),
            rgba(6, 5, 8, 0.34));
    background-size: 100% 1px, 100% 3px, 100% 30px, 100% 100%,
                     100% 100%, 100% 100%, 100% 100%,
                     100% 100%, 100% 100%;
    background-position: 0 0, 0 1px, 0 4px, 0 0,
                         0 0, 0 0, 0 0,
                         0 0, 0 0;
    background-repeat: no-repeat;
    color: #f4f0f4;
}
window.nyx-transparent, window.nyx-transparent.background {
    background-color: transparent;
    background-image: none;
    color: #f4f0f4;
}
/* Strip every container that an app might fill with an opaque color so      *
 * the Hyprland blur reaches the surface under our explicit glass panels.    *
 * r14: extended to cover libadwaita + GTK4 deep selectors that previously   *
 * leaked an opaque background and defeated Hyprland blur per-pixel.         */
window > *, window > box, window > overlay,
window > scrolledwindow, window > grid,
window > stack, window > viewport,
window > toolbarview, window > toolbarview > *,
window > windowhandle, window > windowhandle > *,
box, grid, stack, viewport, overlay,
scrolledwindow, scrolledwindow > viewport,
scrolledwindow > viewport > *,
overlay > *,
/* libadwaita */
windowhandle, windowhandle.background,
windowhandle > *,
toolbarview, toolbarview > *,
.background, box.background, grid.background,
overlay.background, scrolledwindow.background,
viewport.background, stack.background,
/* containers commonly inside Adw.PreferencesPage / NavigationView */
preferencesgroup, preferencesgroup > *,
navigationview, navigationview > *,
navigationpage, navigationpage > *,
splitview, splitview > *,
banner, statuspage,
/* lists + columns + tabs */
listview, listview > row, columnview, columnview > *,
tabview, tabview > *, tabbar, tabbar > *,
/* flowbox / listbox row backgrounds (cards explicitly opt-in via .nyx-glass) */
flowbox, flowboxchild,
listbox, listbox > row,
/* sidebars + flap leaflets */
leaflet, leaflet > *,
flap, flap > * {
    background-color: transparent;
    background-image: none;
}

/* -- Universal text + font ------------------------------------------------ */
* {
    font-family: 'Inter', 'Cantarell', 'DejaVu Sans', sans-serif;
    font-size: 14px;
    color: #f4f0f4;
}
.nyx-mono, .nyx-mono *, .nyx-code, .nyx-code *,
.monospace, .monospace *,
textview.nyx-mono, textview.nyx-mono *,
textview.nyx-code, textview.nyx-code *,
.terminal, .terminal *,
vte-terminal, vte-terminal * {
    font-family: 'JetBrains Mono', 'Fira Code', 'DejaVu Sans Mono', monospace;
    font-size: 13px;
}
.nyx-display, .nyx-display *,
.nyx-clock, .nyx-clock *,
.nyx-headline, .nyx-headline *,
.nyx-app-title, .nyx-section-title,
.nyx-rainbow-title, .nyx-h1, .nyx-h2, .nyx-h3 {
    font-family: 'Inter Display', 'Inter', 'Cantarell', 'DejaVu Sans', sans-serif;
}
.nyx-h1 { font-size: 28px; color: #ffffff; }
.nyx-h2 { font-size: 22px; color: #f4f0f4; }
.nyx-h3 { font-size: 18px; color: #d4cfd4; }
.nyx-dim,   .nyx-faint  { color: #b2aeb3; }

/* -- Headerbar / titlebar: CHROME ON THE WINDOW'S ONE SLAB --------------- *
 * ⚠ WIP-470, 2026-08-12 — THE ROSE TEXTURE IS WITHDRAWN FROM THIS SURFACE.
 *
 * This rule painted `url("__NYX_TILE_ROSE__")` over rgba(10, 7, 22, 0.62):
 * real pixels cut from suxyn-concrete-rose.png by scripts/render-rose-chrome.py
 * and darkened to 42% value, on the owner's 2026-08-09 ruling that solids
 * carry "those exact colors, black included... the texture... not just a plain
 * look, and not guessing it either".
 *
 * HE OVERTURNED IT on 2026-08-12 after seeing this exact strip on a booted
 * ISO: "the theme isnt done still shows that redish rose colors and the image
 * of the rose texture and thats not what it is supposed to be", and "i wanted
 * it to have that same look as the start menu and the same as the widgets
 * that nice color they have as well". HANDOFF.md's Material row carries both
 * quotes side by side. DO NOT restore this citing the 08-09 quote.
 *
 * A title bar is chrome sitting ON the window's slab, not a slab of its own,
 * so it is transparent and the root rule's ground+surface ramps run unbroken
 * from its top edge to the foot of the content pane. The plum under-edge
 * stays: a border is not a surface.
 *
 * `__NYX_TILE_ROSE__`, `_ROSE_TILE_DEEP`, scripts/render-rose-chrome.py and
 * the nyxus-rose-tile*.png files are all DELIBERATELY LEFT IN PLACE. The
 * substitution below still runs and now resolves into no CSS rule, which is
 * inert. They are not dead: the rose art is the source of the galaxy palette
 * itself, and AGENTS.md's rule about load-bearing files that look dead applies
 * — removing them is a separate decision for the owner, not a tidy-up. */
headerbar, .titlebar {
    background-color: transparent;
    background-image: none;
    color: #f4f0f4;
    /* The under-edge separating the header from the content was white at 10%:
     * a grey rule drawn under a rose header. gtk-4.0/gtk.css draws this same
     * line as `inset 0 -1px 0 #b02478`, so it is the plum body rung here too
     * and the header is separated from the pane by a line of the family it is
     * painted in. The top inset stays white — that one is the specular Crown,
     * which is LIGHT lying on the surface, not a rule colour.
     *
     * ⚠ WIP-520, 2026-08-12 — THE WEIGHT, NOT THE COLOUR. The owner, on his
     * own screen minutes after the theme pass merged: "it still has the pink
     * or whatever — that part was supposed to be the same as the widgets".
     *
     * It is the same TOKEN as the widgets already: #b02478 = Theme.glassBorder
     * = plumBody. Measured on wayland-1, single pixel, against the live clock
     * and vitals chips beside it:
     *
     *     widget rim      rgb( 22, 21, 31)   red leads green by  +1 to +5
     *     this line       rgb(150, 24, 96)   red leads green by      +101
     *
     * Twenty times the weight from the identical hex. The mechanism is that
     * Widgets.qml paints `border.color: Theme.glassBorder` and then GlassEdge
     * (`body: 1`) draws the swellGround ramp OVER it, which crushes the rim to
     * a whisper. In CSS the border paints over the ground instead, so nothing
     * damps it — and a 1 px line held at full saturation across 840 px of dark
     * surface is a stripe, not an edge.
     *
     * So the hex is unchanged and the rim is NOT removed: only its rendered
     * weight is brought onto the widgets'. 0.10 lands it at red-leads-green
     * +6.7 over this ground, inside the +1..+5 band the widgets measure and
     * just above it for a surface this size. Retune with the numbers, never by
     * eye: photograph a Settings window and a widget in ONE frame and sample
     * both rims at single-pixel resolution. */
    border-bottom: 1px solid rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
    box-shadow: inset 0  1px 0 rgba(227, 222, 226, 0.20); /* finish 2026-09-08 */
    padding: 6px 14px;
}
/* TRK-3145 — first-party only. install_chrome adds .nyxus-app.
 * Chromium / Ghostty never load this class. Glacier Crown + Lip
 * (glacier[6] sheen, glacier[0] lip, hairline seam) — same tokens
 * as Start GlassEdge, not a second hue. */
window.nyxus-app headerbar, window.nyxus-app .titlebar {
    box-shadow: inset 0 1px 0 rgba(227, 222, 226, 0.38), /* finish 2026-09-08 */
                inset 0 -1px 0 rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
}
headerbar label, headerbar label.title,
.titlebar label, .titlebar label.title {
    color: #f4f0f4;
    font-family: 'Inter Display', 'Inter', 'Cantarell', 'DejaVu Sans', sans-serif;
    text-shadow: none; /* finish 2026-09-08 */
}
headerbar button, .titlebar button {
    background-color: transparent;
    background-image: none; /* finish 2026-09-08 */
    color: #f4f0f4;
    border: 1px solid rgba(129, 126, 130, 0.45);
    box-shadow: none; /* finish 2026-09-08 */
    text-shadow: none; /* finish 2026-09-08 */
}
headerbar button:hover, .titlebar button:hover {
    background-color: transparent; /* finish 2026-09-08 */
    background-image: linear-gradient(to bottom,
        rgba(244, 240, 244, 0.06), rgba(244, 240, 244, 0.06)); /* finish 2026-09-08 */
    border-color: #b5b2b7; /* finish 2026-09-08 */
    color: #f4f0f4; /* finish 2026-09-08 */
}
/* TRK-3000 — `headerbar button` is more specific than `button.primary`.
 * Without this, a dialog OK stays a glass hole. Same ice as the body rule. */
headerbar button.primary,
headerbar button.suggested-action,
headerbar button.default,
.titlebar button.primary,
.titlebar button.suggested-action,
.titlebar button.default {
    background-color: rgba(6, 5, 8, 0.34);  /* widget chip fill (audit 2026-09-08) */
    background-image: none;
    color: #dcd8dc; /* finish 2026-09-08 */
    border-color: #dcd8dc; /* finish 2026-09-08 */
    text-shadow: none;
    box-shadow: none; /* finish 2026-09-08 */
}
headerbar button.primary:hover,
headerbar button.suggested-action:hover,
headerbar button.default:hover,
.titlebar button.primary:hover,
.titlebar button.suggested-action:hover,
.titlebar button.default:hover {
    background-color: rgba(6, 5, 8, 0.34);  /* widget chip hover */
    background-image: linear-gradient(to bottom,
        rgba(244, 240, 244, 0.06), rgba(244, 240, 244, 0.06)); /* finish 2026-09-08 */
    border-color: #b5b2b7; /* finish 2026-09-08 */
    color: #f8f6f8;
    box-shadow: none; /* finish 2026-09-08 */
}
/* Window controls — min/max/close. The owner photographed these on
 * 2026-08-14: "that pinkish color and like it's boxes around those buttons —
 * we need to fix that, make sure it looks fresh and neat not sloppy." The
 * pink strip was the pre-08-12 plumHaze windowcontrols fill (already gone);
 * the BOXES are the `headerbar button` rule above, whose square 1px outline
 * lands on the round control glyphs too. A window control is a round target,
 * quiet until hovered — the same construction nyxus_settings.py's own
 * refinement block carries, value for value; retune the two files together.
 * Close hovers to DANGER_RED (#ff5c7a): destructive is the one state allowed
 * to shout, and it is reserved for exactly this. */
windowcontrols {
    background-color: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
}
windowcontrols button, .titlebar button.titlebutton {
    min-width: 22px;
    min-height: 22px;
    margin: 0 3px;
    padding: 0;
    border-radius: 999px;
    background-color: transparent;
    border: 1px solid transparent;
    color: #b2aeb3;
    box-shadow: none;
    transition: background-color 140ms ease, color 140ms ease,
                border-color 140ms ease;
}
windowcontrols button:hover, .titlebar button.titlebutton:hover {
    background-color: rgba(244, 240, 244, 0.12);
    border-color: transparent;
    color: #ffffff;
}
windowcontrols button.close:hover {
    background-color: rgba(255, 45, 85, 0.14); /* finish 2026-09-08 */
    border-color: rgba(255, 45, 85, 0.65); /* finish 2026-09-08 */
    color: #ff5c7a; /* finish 2026-09-08 */
}

/* -- Universal surface (every panel / card / frame / pane) ---------------- *
 * One treatment for ALL containers. Eliminates per-app neon card classes —
 * they all collapse here. Everything is the same.
 *
 * ⚠ 2026-08-28, TRK-3270 — THIS IS THE WIDGET'S FACE NOW, AND IT IS TWO
 * LAYERS RATHER THAN ONE FILL.
 *
 * Owner, 2026-08-27: "I need all the Nyxus apps to carry the same look as
 * the widgets -- that exact look, those colours, how they blend, however
 * they're made. I think it's from the different layers or something."
 *
 * He named the mechanism. What stood here was `rgba(10, 7, 22, 0.55)`: ONE
 * flat fill, so it could not blend, and a card in an app was a different
 * object from a card on the desktop no matter how close its colour got.
 * `shell/Widgets.qml` WidgetChip builds its face from Start's recipe
 * (`shell/Launcher.qml` Pane `id: card`) as a stack:
 *
 *     Pane { fill: Theme.panelMid }                    the translucent PAINT
 *       Rectangle { swellGroundTop/Mid/Foot }          the GROUND, over it
 *       GlassEdge { body: 0 }                          edging, NEVER a body
 *
 * In CSS the first background-image layer paints on TOP, so the order below
 * is that stacking transcribed. The pair composites to alpha 0.894 at the
 * head and 0.954 at the foot. `body: 0` has no CSS counterpart because
 * there is no body layer — adding one is WIP-259's photographed "dark box
 * on the wallpaper", which every reversal of this material has survived.
 *
 * The seam is glacier[4] `#7c70e0` at seam alpha. It was
 * `rgba(61, 107, 255, 0.10)` — teal, the swirl's hue, on an ice object.
 *
 * Same construction in nyxus_glass.py `widget_face()` (which OUTRANKS this
 * file at PRIORITY_USER + 1) and in gtk-3.0/gtk-4.0 gtk.css. Retune all
 * three together or an app's material depends on how it was launched. */
.nyx-bg, .nyx-shell-bg, .nyx-frosted, .nyx-panel,
.nyx-card, .nyx-card-dark, .nyx-hero,
.nyx-threat-score, .sage-issue, .nyx-doc-title,
.nyx-frost-cream, .nyx-frost-white-solid, .nyx-frost-fog,
.nyx-frost-white, .nyx-frost-tar, .nyx-frost-white-soft,
.nyx-frost-dark, .nyx-frost-deeper,
.nyx-frost-pink, .nyx-frost-cyan, .nyx-frost-purple,
.nyx-frost-gold, .nyx-frost-green, .nyx-frost-red, .nyx-frost-orange,
/* per-app card classes (home / notepad / passwords / weather style.py) */
.card-pink, .card-cyan, .card-purple, .card-gold, .card-green,
.card-orange, .card-red, .card-yellow, .card-mono, .card-white,
/* phantom theme.css consumers */
frame, .card, .boxed-list {
    /* ── 0 · THE OPAQUE FLOOR · Theme.elevated (TRK-3372) ──────────────── *
     * `transparent` was layer 0 missing. The block above describes the
     * recipe as a two-layer stack, and that description predates
     * `SetSlab.qml` (TRK-3310), which added the floor and made it five. */
    background-color: #110e13;
    background-image:
        /* ── 3 · THE GLASS EDGE · GlassEdge.qml at `body: 0` ───────────── *
         * Crown, Lip, Sheen, Glaze, Bleed. The comment above says "`body: 0`
         * has no CSS counterpart because there is no body layer" — true of
         * the BODY, and it was read as though the whole component had no
         * counterpart, so a card here carried the widget's colour and none
         * of its edge. `body: 0` is not "no GlassEdge"; it is GlassEdge with
         * its body off, and everything else on. */
        linear-gradient(to bottom,
            rgba(227, 222, 226, 0.38),
            rgba(227, 222, 226, 0.38)),
        linear-gradient(to bottom,
            rgba(8, 6, 10, 0.52),
            rgba(8, 6, 10, 0.00)),
        linear-gradient(to bottom,
            rgba(244, 240, 244, 0.055),
            rgba(244, 240, 244, 0.000)),
        linear-gradient(to bottom,
            rgba(195, 191, 196, 0.000)   0%,
            rgba(108, 105, 109, 0.000)  30%,
            rgba(9, 8, 11, 0.000) 100%),
        radial-gradient(ellipse 62% 48% at 17% 11%,
            rgba(149, 146, 151, 0.000)   0%,
            rgba(149, 146, 151, 0.000)  70%),
        radial-gradient(ellipse 44% 58% at 83% 74%,
            rgba(122, 119, 123, 0.000)   0%,
            rgba(122, 119, 123, 0.000)  72%),
        radial-gradient(ellipse 72% 38% at 52% 97%,
            rgba(98, 96, 100, 0.000)   0%,
            rgba(98, 96, 100, 0.000)  68%),
        /* ── 2 · THE GROUND RAMP, then 1 · THE PAINT ───────────────────── */
        linear-gradient(to bottom,
            rgba(4, 3, 6, 0.84)   0%,
            rgba(3, 2, 4, 0.89)  50%,
            rgba(3, 2, 4, 0.93) 100%),
        linear-gradient(to bottom, rgba(6, 5, 8, 0.34), rgba(6, 5, 8, 0.34));
    background-size: 100% 1px, 100% 3px, 100% 30px, 100% 100%,
                     100% 100%, 100% 100%, 100% 100%,
                     100% 100%, 100% 100%;
    background-position: 0 0, 0 1px, 0 4px, 0 0,
                         0 0, 0 0, 0 0,
                         0 0, 0 0;
    background-repeat: no-repeat;
    color: #f4f0f4;
    border: 1px solid rgba(129, 126, 130, 0.45);
    border-radius: 14px;
    padding: 12px 14px;
    /* The soft outer glow the reference capture shows around every card,
     * in the seam's own hue, standing in the void's shadow. The inset white
     * hairline that was here is the grey HORIZON sec.3.5 bans. */
    box-shadow: none;  /* widgets carry no drop shadow (audit 2026-09-08) */
}
/* `.nyx-godsapp-frame` WAS in the group above and is split out here, because
 * `.nyx-chrome-edge, .nyx-godsapp-frame` further down declares `border` for it
 * as well. Identical selector, so document order alone decided and the later
 * one won: the frame has always worn `1px solid rgba(61, 107, 255, 0.18)`, and
 * the 0.10 line above was dead FOR IT while staying live for the thirty-odd
 * other classes in that group -- which is why the selector moved instead of the
 * declaration. Same surface as its siblings, minus the frame line, which the
 * signature-frame rule owns. Gate 13q43: one selector, one declaration. */
.nyx-godsapp-frame {
    /* Same five layers as the card group above, minus the frame line, which
     * the signature-frame rule owns (13q43). TRK-3372. */
    background-color: #110e13;
    background-image:
        linear-gradient(to bottom,
            rgba(227, 222, 226, 0.38),
            rgba(227, 222, 226, 0.38)),
        linear-gradient(to bottom,
            rgba(8, 6, 10, 0.52),
            rgba(8, 6, 10, 0.00)),
        linear-gradient(to bottom,
            rgba(244, 240, 244, 0.055),
            rgba(244, 240, 244, 0.000)),
        linear-gradient(to bottom,
            rgba(195, 191, 196, 0.000)   0%,
            rgba(108, 105, 109, 0.000)  30%,
            rgba(9, 8, 11, 0.000) 100%),
        radial-gradient(ellipse 62% 48% at 17% 11%,
            rgba(149, 146, 151, 0.000)   0%,
            rgba(149, 146, 151, 0.000)  70%),
        radial-gradient(ellipse 44% 58% at 83% 74%,
            rgba(122, 119, 123, 0.000)   0%,
            rgba(122, 119, 123, 0.000)  72%),
        radial-gradient(ellipse 72% 38% at 52% 97%,
            rgba(98, 96, 100, 0.000)   0%,
            rgba(98, 96, 100, 0.000)  68%),
        linear-gradient(to bottom,
            rgba(4, 3, 6, 0.84)   0%,
            rgba(3, 2, 4, 0.89)  50%,
            rgba(3, 2, 4, 0.93) 100%),
        linear-gradient(to bottom, rgba(6, 5, 8, 0.34), rgba(6, 5, 8, 0.34));
    background-size: 100% 1px, 100% 3px, 100% 30px, 100% 100%,
                     100% 100%, 100% 100%, 100% 100%,
                     100% 100%, 100% 100%;
    background-position: 0 0, 0 1px, 0 4px, 0 0,
                         0 0, 0 0, 0 0,
                         0 0, 0 0;
    background-repeat: no-repeat;
    color: #f4f0f4;
    border-radius: 14px;
    padding: 12px 14px;
    box-shadow: none;  /* widgets carry no drop shadow (audit 2026-09-08) */
}
.nyx-card:hover, .card-pink:hover, .card-cyan:hover,
.card-purple:hover, .card-gold:hover, .card-green:hover,
.card-orange:hover, .card-red:hover, .card-yellow:hover,
.card-mono:hover, .card-white:hover,
.card-mono:hover, .nyx-frosted:hover {
    /* Hover is LIGHT, never a second outline colour (`shell/Pane.qml`
     * sec.4.4). The seam climbs one rung of the SAME ladder and the glow
     * widens; the two body layers do not move, so a hovered card is the
     * same object under more light and can never be mistaken for a
     * selected one (the TRK-2947 collision). */
    border-color: rgba(181, 178, 183, 0.55); /* finish 2026-09-08 */
    box-shadow: none;  /* widgets carry no drop shadow (audit 2026-09-08) */
}

/* Per-app neon halos collapse — no glow. Box-shadow stripped. */
.nyx-glow-pink, .nyx-glow-cyan, .nyx-glow-purple,
.nyx-glow-gold, .nyx-glow-green, .nyx-glow-red,
.card-pink-header-glyph, .card-cyan-header-glyph, .card-purple-header-glyph, .card-gold-header-glyph,
.card-green-header-glyph, .card-orange-header-glyph, .card-red-header-glyph, .card-yellow-header-glyph,
.card-mono-header-glyph, .card-white-header-glyph,
.card-pink-header-title, .card-cyan-header-title, .card-purple-header-title, .card-gold-header-title,
.card-green-header-title, .card-orange-header-title, .card-red-header-title, .card-yellow-header-title,
.card-mono-header-title, .card-white-header-title {
    color: #f4f0f4;
    text-shadow: 0  1px 0 rgba(0,   0,  0,  0.65),
                 0 -1px 0 rgba(255, 255, 255, 0.10);
    box-shadow: none;
}
.card-pink-header-stamp, .card-cyan-header-stamp, .card-purple-header-stamp, .card-gold-header-stamp,
.card-green-header-stamp, .card-orange-header-stamp, .card-red-header-stamp, .card-yellow-header-stamp,
.card-mono-header-stamp, .card-white-header-stamp,
.card-pink-footer, .card-cyan-footer, .card-purple-footer, .card-gold-footer,
.card-green-footer, .card-orange-footer, .card-red-footer, .card-yellow-footer,
.card-mono-footer, .card-white-footer {
    color: #b2aeb3;
}
.card-pink-header-rule, .card-cyan-header-rule, .card-purple-header-rule, .card-gold-header-rule,
.card-green-header-rule, .card-orange-header-rule, .card-red-header-rule, .card-yellow-header-rule,
.card-mono-header-rule, .card-white-header-rule {
    background: rgba(129, 126, 130, 0.25); /* finish 2026-09-08 */
    min-height: 1px;
}

/* -- Text views (notepad body, log surfaces) ------------------------------ */
textview {
    background-color: rgba(6, 5, 8, 0.34); /* finish 2026-09-08 */
    color: #f4f0f4;
    border: 1px solid rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
    border-radius: 10px;
    padding: 10px 12px;
    caret-color: #dcd8dc; /* finish 2026-09-08 */
}
textview:focus-within { border-color: #dcd8dc; box-shadow: none; } /* finish 2026-09-08 */
textview text { background-color: transparent; color: #f4f0f4; }

/* -- Lists / rows --------------------------------------------------------- */
list, listview, listbox,
list > row, listview > row, listbox > row {
    background-color: transparent;
    color: #f4f0f4;
}
listbox > row:hover, list > row:hover, listview > row:hover,
.navigation-sidebar > row:hover {
    background-color: rgba(244, 240, 244, 0.05); /* finish 2026-09-08 */
}
/* Selection is a RAMP, not a fill — the house rule from accent.json, and
 * the reason the old flat `rgba(255,255,255,0.14)` read as "unstyled GTK"
 * even after everything around it was on palette. Teal at the leading edge
 * where the marker is, plum at the trailing edge: the same left-to-right
 * sweep the Line runs across the screen, in miniature. */
/* ── THE SELECTED ROW IS SOLID, ONCE, AND IT MATCHES gtk.css ─────────────
 * Defined TWICE in this file (here as a teal->violet sweep, and again in the
 * neon block below as rose at 0.20), and both overrode the solid rose in
 * gtk-4.0/gtk.css because this stylesheet loads after it. So the sidebar
 * selection in every NYXUS app was a translucent gradient while the same
 * widget in a foreign GTK app was solid plum.
 *
 * Theme.qml sec. THE RATION names this widget explicitly: "anything that
 * reports STATE ... is solid, opaque colour with no alpha and no gradient --
 * the active/selected row". At 0.20-0.26 alpha over a glass pane over a
 * wallpaper, what colour the selected row appeared to be depended on the
 * wallpaper behind it, which is a signal that does not signal.
 *
 * Solid plum, white ink, plumGlow for the leading marker so the row still has
 * an edge to read against its own fill. Identical to gtk.css -- change both
 * together or the app layer splits from the desktop again. */
listbox > row:selected, list > row:selected, listview > row:selected,
.navigation-sidebar > row:selected, row.activatable:selected,
gridview > child:selected, flowboxchild:selected,
columnview > listview > row:selected {
    background-color: rgba(220, 216, 220, 0.13); /* finish 2026-09-08 */
    background-image: none;
    box-shadow: inset 3px 0 0 #dcd8dc; /* finish 2026-09-08 */
    color: #f4f0f4;
}
gridview > child:selected, flowboxchild:selected {
    box-shadow: inset 0 0 0 1px rgba(220, 216, 220, 0.55); /* finish 2026-09-08 */
    border-radius: 10px;
}
row:selected image, .navigation-sidebar > row:selected image { color: #dcd8dc; } /* finish 2026-09-08 */
gridview > child:hover, flowboxchild:hover { background-color: rgba(244, 240, 244, 0.05); } /* finish 2026-09-08 */

/* -- Split-view sidebars -------------------------------------------------- *
 * @sidebar_bg_color above does most of this, but libadwaita paints the
 * split-view divider from a `border` that survives the container reset. */
/* ⚠ THE NODE NAMES ARE HYPHENATED, and the un-hyphenated ones below never
 * matched anything. libadwaita's CSS node for Adw.NavigationSplitView is
 * `navigation-split-view` and for Adw.OverlaySplitView `overlay-split-view`;
 * `navigationsplitview` is the GType spelling, not the CSS one. So every rule
 * here that named only the un-hyphenated form was inert, and libadwaita went
 * on drawing the split-view divider from its own `borders` colour — which is
 * why Settings' sidebar divider still measured rgb(150,24,96), red over green
 * +102 down 762 px, after the headerbar rule beside it had already come down
 * to +5. Found by measuring the pixels after the edit rather than trusting
 * that the edit had landed (WIP-520). Keep BOTH spellings: the un-hyphenated
 * ones are harmless and some GTK builds have used them. */
.sidebar, .navigation-sidebar,
splitview > .sidebar-pane, splitview > .content-pane,
navigationsplitview > .sidebar-pane,
navigation-split-view > .sidebar-pane,
navigation-split-view > .content-pane,
overlay-split-view > .sidebar-pane {
    background-color: transparent;
    background-image: none;
}
splitview > .sidebar-pane, navigationsplitview > .sidebar-pane,
navigation-split-view > .sidebar-pane,
overlay-split-view > .sidebar-pane {
    /* ⚠ WIP-470, 2026-08-12 — the rose tile is withdrawn here too, and for the
     * same owner ruling recorded on the headerbar rule above. This carried the
     * identical tile over rgba(255, 255, 255, 0.035) so the two would "read as
     * one piece of the same concrete"; they now read as one piece of the same
     * GLASS, which is the whole point — the window's slab runs under both.
     *
     * The right-hand divider was white at 7%: white at low alpha over a dark
     * ground is the grey §4.5 bans, and it was the last grey rule left in this
     * file. It is `glassBorder` / plumBody now, the same rung every other rim
     * in the build takes.
     *
     * ⚠ WIP-520 — at the WIDGETS' weight, for the reason spelled out on the
     * headerbar rule above. This divider measured rgb(150, 24, 96) running
     * 762 px down the window (red leading green by +101) against a widget rim
     * at +1..+5; it is the "magenta edge glow down the window" in the owner's
     * photograph. Same hex, damped to what GlassEdge does to it in QML. */
    background-color: transparent;
    background-image: none;
    border-right: 1px solid rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
}

/* -- Scrollbars: off-white slider on transparent track -------------------- */
/* ── SCROLLBARS: one definition, and it is the same one gtk.css uses ──────
 * This file defined scrollbar sliders TWICE (here and again further down in
 * the neon block), both in white/teal alpha, and both override the rose rules
 * in gtk-4.0/gtk.css because this stylesheet loads after it. Net effect: the
 * desktop scrolled in rose and every app that imports nyxus_chrome scrolled in
 * white. That is the "everything looks different" complaint, in one control.
 *
 * A scrollbar is a mark reporting position, not a surface, so it takes the
 * solid plum rungs and no glass -- rest / hover / drag, the same triplet every
 * other solid control in the build uses.
 *
 * min-* is the VISUAL size PLUS both borders. With `min-width: 8px` against a
 * 2 px border GTK computes a negative minimum and refuses to draw the slider
 * at all ("reported min width -8, but sizes must be >= 0"), which is what the
 * warning storm in nyxus-files was. 12 - 2 - 2 leaves the 8 px bar intended. */
scrollbar { background-color: transparent; background: transparent; border: none; }
scrollbar trough {
    background-color: rgba(5, 4, 7, 0.62); /* finish 2026-09-08 · ScrollRail void_ @0.62 */
    border: 1px solid rgba(129, 126, 130, 0.70); /* finish 2026-09-08 · glacier[4] seam */
    border-radius: 3px;
    margin: 2px;
    min-width: 8px;
    min-height: 8px;
}
scrollbar slider {
    background-color: #dcd8dc; /* finish 2026-09-08 · glacier[5] grip */
    border-radius: 3px; /* finish 2026-09-08 · slab, not capsule */
    min-width: 12px;
    min-height: 12px;
    border: 3px solid transparent; /* finish 2026-09-08 */
    background-clip: padding-box;
    transition: background-color 120ms ease;
}
scrollbar slider:hover        { background-color: #b5b2b7; } /* finish 2026-09-08 · glacier[0] */
scrollbar slider:active,
scrollbar slider:hover:active {
    background-color: #f8f6f8; /* finish 2026-09-08 · glacier[6] */
    box-shadow: none; /* finish 2026-09-08 */
}
scrollbar slider:disabled     { background-color: rgba(220, 216, 220, 0.22); } /* finish 2026-09-08 */

/* -- Inputs --------------------------------------------------------------- */
entry, spinbutton,
.input-mono, .input-mono, .input-mono, .input-mono,
.input-mono, .input-mono, .input-mono, .input-mono, .input-mono {
    /* TRK-3003 — ice well: crown glacier[6], lip glacier[0], seam glacier[4]. */
    background-color: rgba(10, 8, 12, 0.86); /* finish 2026-09-08 */
    background-image: none; /* finish 2026-09-08 */
    color: #f4f0f4;
    border: 1px solid rgba(244, 240, 244, 0.14); /* finish 2026-09-08 */
    border-radius: 8px; /* finish 2026-09-08 */
    padding: 4px 10px; /* finish 2026-09-08 */
    min-height: 20px; /* finish 2026-09-08 */
    font-size: 14px;
    caret-color: #b5b2b7; /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
}
entry:hover, spinbutton:hover, searchentry:hover { border-color: rgba(244, 240, 244, 0.24); } /* finish 2026-09-08 */
entry > image, searchentry > image { color: #d4cfd4; } /* finish 2026-09-08 */
entry:focus-within > image, searchentry:focus-within > image { color: #b5b2b7; } /* finish 2026-09-08 */
spinbutton > button { background: transparent; border: none; box-shadow: none; color: #d4cfd4; } /* finish 2026-09-08 */
/* `entry:focus` and `spinbutton:focus` USED to head this selector list, and
 * BOTH declarations in it were dead for them: the GALAXY GLASS block at the
 * foot of this sheet declares that identical pair again, with its own
 * `border-color` AND its own `box-shadow`, and being later it wins outright. So
 * a focused field has always drawn the 0.75 teal rim and the rose ring from
 * down there, never the 0.45 rim and the white ring written here. Dropping the
 * two selectors leaves the rule to `.input-mono:focus`, which that block does
 * NOT name and which keeps both values it was already painting.
 * Gate 13q43: one selector, one declaration. */
.input-mono:focus, .input-mono:focus, .input-mono:focus,
.input-mono:focus, .input-mono:focus, .input-mono:focus,
.input-mono:focus, .input-mono:focus, .input-mono:focus {
    border-color: #b5b2b7; /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
}
entry placeholder, entry > placeholder { color: #b2aeb3; }

/* -- Buttons (universal) -------------------------------------------------- */
button,
.btn-nav-mono, .btn-nav-mono, .btn-nav-mono, .btn-nav-mono,
.btn-nav-mono, .btn-nav-mono, .btn-nav-mono, .btn-nav-mono, .btn-nav-mono,
.btn-primary-mono, .btn-primary-mono, .btn-primary-mono, .btn-primary-mono,
.btn-primary-mono, .btn-primary-mono, .btn-primary-mono,
.btn-primary-mono, .btn-primary-mono,
.btn-icon-mono, .btn-icon-mono, .btn-icon-mono, .btn-icon-mono,
.btn-icon-mono, .btn-icon-mono, .btn-icon-mono, .btn-icon-mono,
.btn-icon-mono {
    background-color: rgba(5, 4, 7, 0.34); /* finish 2026-09-08 */
    background-image:
        linear-gradient(to bottom, rgba(229, 224, 228, 0.22) 0px, rgba(229, 224, 228, 0.22) 4px,
                        rgba(181, 178, 183, 0.12) 4px, rgba(181, 178, 183, 0.12) 7px,
                        rgba(181, 178, 183, 0) 7px),
        linear-gradient(to bottom, rgba(59, 57, 60, 0.08), rgba(59, 57, 60, 0.08)); /* finish 2026-09-08 */
    color: #f4f0f4;
    border: 1px solid #817e82; /* finish 2026-09-08 */
    border-radius: 8px; /* finish 2026-09-08 */
    padding: 4px 12px; /* finish 2026-09-08 */
    min-height: 20px; /* finish 2026-09-08 */
    font-size: 12px; /* finish 2026-09-08 */
    font-weight: 500; /* finish 2026-09-08 */
    text-shadow: none; /* finish 2026-09-08 */
    transition: background-color 140ms ease, border-color 140ms ease,
                box-shadow 140ms ease, color 140ms ease;
    box-shadow: none; /* finish 2026-09-08 */
}
button:hover,
.btn-nav-mono:hover, .btn-nav-mono:hover, .btn-nav-mono:hover,
.btn-nav-mono:hover, .btn-nav-mono:hover, .btn-nav-mono:hover,
.btn-nav-mono:hover, .btn-nav-mono:hover, .btn-nav-mono:hover,
.btn-primary-mono:hover, .btn-primary-mono:hover, .btn-primary-mono:hover,
.btn-primary-mono:hover, .btn-primary-mono:hover, .btn-primary-mono:hover,
.btn-primary-mono:hover, .btn-primary-mono:hover, .btn-primary-mono:hover,
.btn-icon-mono:hover, .btn-icon-mono:hover, .btn-icon-mono:hover,
.btn-icon-mono:hover, .btn-icon-mono:hover, .btn-icon-mono:hover,
.btn-icon-mono:hover, .btn-icon-mono:hover, .btn-icon-mono:hover {
    background-color: rgba(5, 4, 7, 0.34);
    background-image:
        linear-gradient(to bottom, rgba(229, 224, 228, 0.40) 0px, rgba(229, 224, 228, 0.40) 4px,
                        rgba(181, 178, 183, 0.22) 4px, rgba(181, 178, 183, 0.22) 7px,
                        rgba(181, 178, 183, 0) 7px),
        linear-gradient(to bottom, rgba(86, 84, 88, 0.11), rgba(86, 84, 88, 0.11)); /* finish 2026-09-08 */
    border-color: #dcd8dc; /* finish 2026-09-08 */
    color: #f4f0f4; /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
}
/* ── SOFT PRESS (TRK-1048, 2026-08-21) ──────────────────────────
 * 5ce13177 is QML SoftPress.frag. GTK has no shader. Analog: inset AO well
 * + glacier[6] meniscus + glacier[0] inner rim on :active. The press is an
 * ICE DENT and carries no hue of its own, which is why it survived the
 * 2026-08-22 revert to the 87da09fe bake palette untouched (TRK-1460).
 * Keep lockstep with gtk-3.0/gtk-4.0 gtk.css (13us). */
button:active {
    background-color: rgba(5, 4, 7, 0.34); /* finish 2026-09-08 */
    background-image: linear-gradient(to bottom, rgba(86, 84, 88, 0.22), rgba(86, 84, 88, 0.22)); /* finish 2026-09-08 */
    border-color: #dcd8dc; /* finish 2026-09-08 */
    color: #f4f0f4;
    box-shadow: none; /* finish 2026-09-08 */
}
button:checked {
    background-color: rgba(5, 4, 7, 0.34); /* finish 2026-09-08 */
    background-image: linear-gradient(to bottom, rgba(86, 84, 88, 0.55), rgba(86, 84, 88, 0.55)); /* finish 2026-09-08 */
    border-color: #dcd8dc; /* finish 2026-09-08 */
    color: #f4f0f4; /* finish 2026-09-08 */
    font-weight: 600; /* finish 2026-09-08 */
    box-shadow: none;
}
button:checked image { color: #dcd8dc; } /* finish 2026-09-08 */
button image { color: #d4cfd4; } /* finish 2026-09-08 */
button:hover image { color: #f4f0f4; } /* finish 2026-09-08 */
button:disabled {
    color: rgba(244, 240, 244, 0.30);
    border-color: rgba(129, 126, 130, 0.20); /* finish 2026-09-08 */
    background-image: none; /* finish 2026-09-08 */
}
/* ── THE PRIMARY BUTTON IS DEFINED ONCE, in the GALAXY GLASS block below ───
 * Two rules stood here, `button.suggested-action` and its `:hover`, and every
 * declaration in both was dead. That block redeclares the identical selectors
 * later in the same sheet, and an identical selector means specificity ties and
 * document order alone decides — so the primary button has always drawn the
 * 0.75 teal rim, #edf1ff ink, the 0.25 rose hover fill and the 2px rose ring
 * from down there. The `border-color: rgba(61, 107, 255, 0.55)`, `#ffffff`,
 * `rgba(255, 255, 255, 0.18)` and 1px #edf1ff ring written here never reached a
 * screen; a WIP-629 pass retuned that ring in this rule and nothing changed,
 * which is the trap being removed. Nothing moves on screen.
 *
 * Do not re-add a suggested-action rule here — change the one below, and
 * gtk-3.0/gtk-4.0 gtk.css with it. Gate 13q43: one selector, one
 * declaration. */
button.destructive-action {
    background-color: rgba(5, 4, 7, 0.34); /* finish 2026-09-08 */
    background-image: none; /* finish 2026-09-08 */
    border-color: rgba(255, 120, 71, 0.60); /* finish 2026-09-08 · magma[5] */
    color: #ff7847; /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
}
button.destructive-action image { color: #ff7847; } /* finish 2026-09-08 */
button.destructive-action:hover {
    background-color: rgba(5, 4, 7, 0.34); /* finish 2026-09-08 */
    background-image: linear-gradient(to bottom,
        rgba(255, 120, 71, 0.10), rgba(255, 120, 71, 0.10)); /* finish 2026-09-08 */
    border-color: rgba(255, 120, 71, 0.80); /* finish 2026-09-08 */
    color: #f7a83b; /* finish 2026-09-08 */
}
button.flat {
    background-color: transparent;
    background-image: none; /* finish 2026-09-08 */
    border-color: transparent;
    box-shadow: none; /* finish 2026-09-08 */
}
button.flat:hover {
    background-color: transparent; /* finish 2026-09-08 */
    background-image: linear-gradient(to bottom,
        rgba(244, 240, 244, 0.06), rgba(244, 240, 244, 0.06)); /* finish 2026-09-08 */
    border-color: rgba(181, 178, 183, 0.45); /* finish 2026-09-08 */
}
button.flat:active { background-image: none; background-color: rgba(6, 5, 8, 0.50); } /* finish 2026-09-08 */

/* -- Sidebar / numbered tab list ----------------------------------------- */
.nyx-tab-list row, .nyx-tab-list listrow,
list.nyx-tab-list row, list.nyx-tab-list listrow {
    background-color: transparent;
    padding: 6px 12px;
    border-radius: 8px;
}
.nyx-tab-list row:hover, list.nyx-tab-list row:hover {
    background-color: rgba(244, 240, 244, 0.05); /* finish 2026-09-08 */
}
.nyx-tab-list row:selected, list.nyx-tab-list row:selected {
    background-color: rgba(220, 216, 220, 0.13); /* finish 2026-09-08 */
    box-shadow: inset 3px 0 0 #dcd8dc; /* finish 2026-09-08 */
    color: #f4f0f4; /* finish 2026-09-08 */
}
.nyx-tab-num {
    border: 1px solid rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
    border-radius: 999px;
    padding: 0 8px;
    color: #f4f0f4;
    font-family: 'Inter', 'Cantarell', 'DejaVu Sans', sans-serif; font-feature-settings: "tnum";
    font-size: 12px;
    margin-right: 8px;
}

/* ── SWITCHES ARE DEFINED ONCE, and it is the GALAXY GLASS block below ─────
 * A four-rule "Switch (mono)" set stood here — `switch`, `switch:checked`,
 * `switch slider`, `switch:checked slider` — in dark-teal glass and white. All
 * four selectors are declared AGAIN in the GALAXY GLASS CONTROLS block at the
 * foot of this sheet, whose own header says it is "appended last so it wins",
 * and with identical selectors document order alone decides. So every value
 * here was dead text: a toggle in a NYXUS app has always drawn the 0.66 void
 * body, the 0.28 teal rim, the rose ON pane and the #edf1ff / #ffffff knobs
 * from that block. Deleting these six declarations moves nothing on screen.
 *
 * This is the same shape, and the same remedy, as the scrollbar and
 * selected-row notes further down: a mono definition that the neon block
 * silently overrode, which is how the app layer came to disagree with the
 * desktop. Do not re-add a switch rule here — change the one below, and
 * gtk-3.0/gtk-4.0 gtk.css with it. Gate 13q43: one selector, one
 * declaration. */

/* -- Dropdowns / popovers / tooltips -------------------------------------- */
dropdown, dropdown > button {
    background-color: rgba(6, 5, 8, 0.34); /* finish 2026-09-08 */
    background-image: none; /* finish 2026-09-08 */
    color: #f4f0f4;
    border: 1px solid rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
    border-radius: 10px;
    padding: 4px 10px;
    box-shadow: none; /* finish 2026-09-08 */
}
dropdown > button:hover { border-color: #b5b2b7; } /* finish 2026-09-08 */
dropdown arrow, dropdown > button arrow { color: #d4cfd4; } /* finish 2026-09-08 */
dropdown > popover listview > row:selected { background-color: rgba(220, 216, 220, 0.13); box-shadow: none; } /* finish 2026-09-08 */
/* WIP-470: these were hand-tuned flats at 0.92 / 0.96 with a white-at-18%
 * rim — near-walls with a grey hairline, two more surfaces "painting their own
 * body" instead of reading the tokens. They are the DEEP end of the one
 * material now: the ground+surface pair, and the plum rim every other edge in
 * the build takes. The `background-image` for these is set by the glass-edge
 * rule further down, which lists the crown/lip/sheen/glaze and then these two
 * ramps; setting `none` here would have fought it. */
/* THE MENU FRAME IS STRUCTURAL, AND STRUCTURAL IS NEUTRAL (2026-08-17).
 *
 * Mirrors the same rule in gtk-4.0/gtk.css, moved by task 1 (eb9c3ff); this
 * copy is the one that actually shows, because CHROME_CSS outranks the sheet.
 * Was `#b02478`. NYXUS GLASS rev 3 §1.4: "Dividers, non-interactive borders.
 * Neutral, not accent." A popover frame is a frame, not a control.
 *
 * The measurement behind it: #b02478 is 2.27:1 on the void, the dullest rung of
 * the palette, and it was drawing every structural line in the build — which is
 * why the interface read magenta-outlined while the swirls behind it read vivid
 * (ADDENDUM_SCREENS Part B defect 1).
 *
 * A popover does NOT lose definition to this: the glass-edge rule below gives
 * this same selector group the Crown (a 1px sweep hairline along the top edge)
 * and the Lip, and those are what say where the surface stops.
 *
 * NOTE the deliberate asymmetry with @define-color borders far above, which is
 * EDGE_IDLE rgba(61,107,255,0.22): gate 13us check 2 bans white-at-low-alpha
 * for NAMED colours only and does not reach rule bodies, so the named token
 * could not take this value. Both are the same value CLASS — a quiet edge. */
/* ⚠ `popover > contents` came OFF this selector list on 2026-08-29
 * (TRK-3372, gate 13q43). The glass rule further down now declares
 * `background-color` and `border` for it — layer 0's opaque floor and layer
 * 4's glacier[4] seam — and identical selectors mean document order alone
 * decides, so the two lines here would have been dead FOR IT while staying
 * live for `popover` and `popover > arrow`. One selector, one declaration:
 * the selector moves, not the declaration. `border-radius` and `color` are
 * not redeclared down there, so they stay here for all three. */
popover, popover > contents, popover > arrow {
    border-radius: 14px; /* finish 2026-09-08 */
    color: #f4f0f4;
    box-shadow: none; /* finish 2026-09-08 */
}
popover, popover > arrow {
    /* The arrow and the popover shell keep the neutral structural hairline:
     * the arrow is a pointer, not a pane, and giving it the pane's seam
     * draws a second bright edge a few pixels from the real one. The pane
     * itself is `popover > contents`, and it takes the seam below. */
    background-color: #110e13;
    border: 1px solid rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
}
tooltip, tooltip.background {
    /* ── THE CANONICAL FIVE · see the window rule for the full annotation ─ *
     * TRK-3372. A tooltip carried TWO layers here — the ground ramp and the
     * bar's shelf ladder — and its own comment claimed it "keeps its Crown
     * and Lip". It did not: `tooltip` is not in the `.nyx-glass-edge`
     * selector group below, so nothing ever gave it one. It is the same
     * five layers as everything else now, at the same values. */
    background-color: #110e13;
    background-image:
        linear-gradient(to bottom,
            rgba(227, 222, 226, 0.38),
            rgba(227, 222, 226, 0.38)),
        linear-gradient(to bottom,
            rgba(8, 6, 10, 0.52),
            rgba(8, 6, 10, 0.00)),
        linear-gradient(to bottom,
            rgba(244, 240, 244, 0.055),
            rgba(244, 240, 244, 0.000)),
        linear-gradient(to bottom,
            rgba(195, 191, 196, 0.000)   0%,
            rgba(108, 105, 109, 0.000)  30%,
            rgba(9, 8, 11, 0.000) 100%),
        /* ── WIDGET MATERIAL (audit 2026-09-08) ─────────────────────────── *
         * The three plum/teal/maroon nebula ellipses and the 0.84→0.93 floor
         * that used to sit here are what made every GTK window look
         * different from the Quickshell bar, music popup and widgets. Those
         * surfaces are Theme.popupFill rgba(6,4,14,0.62) over Theme.panelMid
         * rgba(6,4,14,0.34) — flat, cool, no glow. Same two layers here. */
        linear-gradient(to bottom,
            rgba(6, 5, 8, 0.62),
            rgba(6, 5, 8, 0.62)),
        linear-gradient(to bottom,
            rgba(6, 5, 8, 0.34),
            rgba(6, 5, 8, 0.34));
    background-size: 100% 1px, 100% 3px, 100% 30px, 100% 100%,
                     100% 100%, 100% 100%;
    background-position: 0 0, 0 1px, 0 4px, 0 0,
                         0 0, 0 0;
    background-repeat: no-repeat;
    /* ── 4 · THE SEAM · glacier[4] at the idle rung ────────────────────── *
     * TRK-3372. This was rgba(61, 107, 255, 0.07) — a neutral structural
     * hairline, correct under the rule that a frame is not a control, but
     * it is not the seam the widgets carry. Layer 4 of the canonical stack
     * is glacier[4] `#7c70e0` at alpha, which is a SEAM and therefore
     * exempt from the 3:1 mark floor ("alpha means seam, solid means
     * state"). Same rung `widget_face()` hands every GTK card. */
    border: 1px solid rgba(129, 126, 130, 0.45);
    border-radius: 14px; /* finish 2026-09-08 */
    color: #f4f0f4;
    padding: 6px 10px; /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
}

/* -- Menus, popovers and dialogs are GLASS TOO ----------------------------
 * They were the surfaces this build kept forgetting: flat #05030f with a
 * white hairline, so opening a menu inside an app dropped you out of the
 * material for as long as it was on screen. Each one is a small pane of the
 * same slab and carries the same crown / lip / sheen / glaze as a window —
 * its OWN top edge, because a popover is its own compositor surface with
 * nothing of ours behind it.
 *
 * ⚠ TRK-3372 removed the two ways this group used to differ from a window:
 * a quieter crown (0.30 against the window's 0.44) and a 22 px sheen against
 * the window's 30. Both were tuning ONE surface against another, which is
 * exactly how five surfaces end up each looking right alone and none looking
 * like the same object — `GlassEdge.qml`'s own opening paragraph. The reason
 * given for the quiet crown was that two bright rims a centimetre apart read
 * as noise, and that was true of a five-stop galaxy bar; the crown is a 1 px
 * line of plain light now, and it is the same line everywhere. A surface that
 * genuinely wants a quieter edge scales `edging` in QML, which moves the Lip
 * and the Sheen together and leaves the crown alone.
 */
popover > contents,
menu, .menu, .context-menu,
window.dialog, window.messagedialog, window.alert,
.nyx-glass-edge {
    /* ── 0 · THE OPAQUE FLOOR · Theme.elevated ─────────────────────────── *
     * Declared HERE and not left to the `popover` rule above, which sets
     * `transparent`: this group is later in the sheet at equal specificity,
     * so it wins. A menu can open over a white PDF; nothing behind it may
     * reach the eye. */
    background-color: #110e13;
    background-image:
        linear-gradient(to bottom,
            rgba(227, 222, 226, 0.38),
            rgba(227, 222, 226, 0.38)),
        linear-gradient(to bottom,
            rgba(8, 6, 10, 0.52),
            rgba(8, 6, 10, 0.00)),
        linear-gradient(to bottom,
            rgba(244, 240, 244, 0.055),
            rgba(244, 240, 244, 0.000)),
        linear-gradient(to bottom,
            rgba(195, 191, 196, 0.000)   0%,
            rgba(108, 105, 109, 0.000)  30%,
            rgba(9, 8, 11, 0.000) 100%),
        radial-gradient(ellipse 62% 48% at 17% 11%,
            rgba(149, 146, 151, 0.000)   0%,
            rgba(149, 146, 151, 0.000)  70%),
        radial-gradient(ellipse 44% 58% at 83% 74%,
            rgba(122, 119, 123, 0.000)   0%,
            rgba(122, 119, 123, 0.000)  72%),
        radial-gradient(ellipse 72% 38% at 52% 97%,
            rgba(98, 96, 100, 0.000)   0%,
            rgba(98, 96, 100, 0.000)  68%),
        /* the ground, then the paint. No exception for a menu being small or
         * short-lived: it is the only thing you are looking at and it can
         * open over a white PDF. `shell/ContextMenu.qml` draws the same five
         * layers, at `body: 0`. */
        linear-gradient(to bottom,
            rgba(4, 3, 6, 0.84)   0%,
            rgba(3, 2, 4, 0.89)  50%,
            rgba(3, 2, 4, 0.93) 100%),
        linear-gradient(to bottom,
            rgba(6, 5, 8, 0.34),
            rgba(6, 5, 8, 0.34));
    background-size: 100% 1px, 100% 3px, 100% 30px, 100% 100%,
                     100% 100%, 100% 100%, 100% 100%,
                     100% 100%, 100% 100%;
    background-position: 0 0, 0 1px, 0 4px, 0 0,
                         0 0, 0 0, 0 0,
                         0 0, 0 0;
    background-repeat: no-repeat;
    /* ── 4 · THE SEAM · glacier[4] at the idle rung ────────────────────── */
    border: 1px solid rgba(129, 126, 130, 0.45);
}

/* -- Hero / rainbow titles (mono override — no neon) --------------------- */
.nyx-rainbow-title, .nyx-app-title, .nyx-section-title {
    color: #ffffff;
    text-shadow: 0  1px 0 rgba(0,   0,  0,  0.65),
                 0 -1px 0 rgba(255, 255, 255, 0.15),
                 0  0  18px rgba(255, 255, 255, 0.20);
}

/* -- Output / log / terminal area (deepest glass, mono font) ------------- */
.nyx-output, .nyx-output text, .nyx-output textview,
.nyx-output * textview {
    background-color: rgba(7, 6, 9, 0.82);
    color: #d4cfd4;
    font-family: 'JetBrains Mono', 'Fira Code', monospace;
    font-size: 13px;
    border: 1px solid rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
    border-radius: 10px;
    padding: 10px 14px;
}

/* -- The signature outer frame (collapses to a single white hairline) ---- */
.nyx-chrome-edge, .nyx-godsapp-frame {
    border: 1px solid rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
    border-radius: 14px;
    box-shadow: none; /* finish 2026-09-08 */
}

/* -- Statusbar / footer --------------------------------------------------- */
.nyx-statusbar {
    color: #b2aeb3;
    padding: 6px 14px;
    font-size: 13px;
    font-family: 'Inter', 'Cantarell', 'DejaVu Sans', sans-serif; font-feature-settings: "tnum";
    background-color: transparent;
}

/* -- Phantom @nyx_* consumer overrides (in case @define-color leaks) ----- *
 * Phantom's nyxus_theme.css defines GALAXY monochrome tokens used for      *
 * window bg, headerbars, h1/h2/h3, .nyx-card-active. We override the      *
 * consumers directly here at PRIORITY_USER so phantom looks identical to  *
 * every other NYXUS app.                                                   */
.nyx-card-active {
    border: 1px solid #dcd8dc; /* finish 2026-09-08 */
    /* Halo → 0-blur ring at the same damped weight (WIP-629, §12.2). */
    box-shadow: none; /* finish 2026-09-08 */
    background-color: rgba(220, 216, 220, 0.13); /* finish 2026-09-08 */
}

/* ══════════════════════════════════════════════════════════════════════════
 *  GALAXY GLASS CONTROLS (2026-08-08, WIP-139) — the owner's "frosted +
 *  blurred + neon mixed in everywhere": toggles, scrollbars, sliders,
 *  checks, focus rings and selection all wear the galaxy accent instead
 *  of flat white. Appended last so it wins at PRIORITY_USER across every
 *  app that installs this chrome; kept translucent so the glass reads
 *  through. The section's original soft outer glows were swept 2026-08-15
 *  (WIP-629, §12.2: edges do the work, halos are banned) — presence is
 *  now carried by 0-blur rings, drop shadows and the solid state colours,
 *  the same values the skel gtk.css sheets ship.
 * ══════════════════════════════════════════════════════════════════════════ */

/* toggles — off is dark glass, ON is a lit rose pane; the lit edge is the
 * border, not a halo (WIP-629 — the skel sheets ship no switch glow). */
switch {
    /* SetSwitch.qml slot: r9, void 0.86/0.42, glacier/ice rim, slab knob. */
    min-width: 44px;
    min-height: 24px;
    background-color: rgba(5, 4, 7, 0.86); /* finish 2026-09-08 */
    background-image: linear-gradient(to bottom,
        rgba(229, 224, 228, 0.32) 0px, rgba(229, 224, 228, 0.18) 3px,
        rgba(229, 224, 228, 0) 4px); /* finish 2026-09-08 */
    border: 1px solid rgba(129, 126, 130, 0.70); /* finish 2026-09-08 */
    border-radius: 9px; /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
}
switch:hover { border-color: rgba(129, 126, 130, 0.84); } /* finish 2026-09-08 */
switch:checked {
    background-color: rgba(5, 4, 7, 0.42); /* finish 2026-09-08 */
    background-image: linear-gradient(to bottom,
        rgba(229, 224, 228, 0.28) 0px, rgba(229, 224, 228, 0.15) 3px,
        rgba(181, 178, 183, 0.18) 3px, rgba(181, 178, 183, 0.18) 6px,
        rgba(181, 178, 183, 0) 7px); /* finish 2026-09-08 */
    border-color: rgba(220, 216, 220, 0.72); /* finish 2026-09-08 */
}
switch:checked:hover { border-color: rgba(220, 216, 220, 0.85); } /* finish 2026-09-08 */
switch:active         { border-color: rgba(129, 126, 130, 0.95); box-shadow: none; } /* finish 2026-09-08 */
switch:checked:active { border-color: rgba(220, 216, 220, 0.95); box-shadow: none; } /* finish 2026-09-08 */
switch slider {
    min-width: 18px; min-height: 18px; margin: 2px;
    border-radius: 6px; /* finish 2026-09-08 */
    background-color: #d4cfd4;
    background-image:
        linear-gradient(to bottom, rgba(248, 246, 248, 0) 2px, rgba(248, 246, 248, 0.58) 2px,
                        rgba(248, 246, 248, 0.58) 5px, rgba(248, 246, 248, 0) 5px),
        linear-gradient(to bottom, rgba(248, 246, 248, 0.22) 0%, rgba(248, 246, 248, 0) 40%,
                        rgba(5, 4, 7, 0.30) 100%); /* finish 2026-09-08 */
    box-shadow: none; border: 1px solid transparent; /* finish 2026-09-08 */
}
switch:checked slider { background-color: #f4f0f4; border-color: rgba(220, 216, 220, 0.85); } /* finish 2026-09-08 */
switch image { color: transparent; } /* finish 2026-09-08 */

/* Scrollbars are defined ONCE, above, on the plum rungs. The teal-glass block
 * that stood here was the second of two definitions in this same file and it
 * won purely by being later, which is how the app layer ended up disagreeing
 * with the desktop about the colour of a scrollbar. Do not re-add a scrollbar
 * rule here; change the one above and gtk-3.0/gtk-4.0 gtk.css together. */

/* sliders / scales — rose fill, glass trough, pale knob */
scale trough {
    background-color: rgba(7, 6, 9, 0.34); /* finish 2026-09-08 */
    background-image: linear-gradient(to bottom, rgba(5, 4, 7, 0.55), rgba(5, 4, 7, 0)); /* finish 2026-09-08 */
    border: 1px solid rgba(129, 126, 130, 0.70); /* finish 2026-09-08 */
    border-radius: 5px; min-height: 12px; /* finish 2026-09-08 · SetSlider */
}
scale:hover trough { border-color: rgba(181, 178, 183, 0.72); } /* finish 2026-09-08 */
scale highlight, scale progress {
    background-color: #dcd8dc;
    background-image:
        linear-gradient(to bottom, rgba(248, 246, 248, 0.90) 0px, rgba(248, 246, 248, 0.90) 1px,
                        rgba(248, 246, 248, 0) 4px),
        linear-gradient(to right, rgba(220, 216, 220, 0.55), #dcd8dc); /* finish 2026-09-08 */
    border: none; /* finish 2026-09-08 */
    margin: -1px; /* finish 2026-09-08 */
    border-radius: 5px;
    min-height: 12px;
}
scale slider {
    background-color: rgba(181, 178, 183, 0.92); /* finish 2026-09-08 */
    border: 2px solid transparent; /* finish 2026-09-08 */
    background-clip: padding-box;
    box-shadow: none; /* finish 2026-09-08 */
    border-radius: 2px; /* finish 2026-09-08 · SetSlider bar, not a disc */
    min-width: 5px; min-height: 10px; margin: -2px 0;
}
scale slider:hover { background-color: #b5b2b7; } /* finish 2026-09-08 */

/* checks & radios — teal when set.
 * The unchecked / hover / disabled states were never styled here, so an
 * app run without the user gtk.css showed a stock Adwaita box next to a
 * rose tick (2026-08-14). The base states are the skel sheets' own rules,
 * value for value — the two files must keep agreeing. */
check, radio {
    min-width: 18px;
    min-height: 18px;
    background-color: rgba(6, 5, 8, 0.34); /* finish 2026-09-08 */
    background-image: none; /* finish 2026-09-08 */
    border: 1px solid rgba(129, 126, 130, 0.45); /* finish 2026-09-08 */
    color: #dcd8dc; /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
    transition: background-color 140ms ease, border-color 140ms ease;
}
check { border-radius: 6px; } /* finish 2026-09-08 */
radio { border-radius: 999px; }
check:hover, radio:hover       { border-color: #b5b2b7; } /* finish 2026-09-08 */
check:disabled, radio:disabled { opacity: 0.45; }
check:checked, radio:checked, check:indeterminate {
    background-color: rgba(6, 5, 8, 0.50); /* finish 2026-09-08 */
    background-image: none; /* finish 2026-09-08 */
    border-color: #dcd8dc; /* finish 2026-09-08 */
    /* The 6px halo is gone (WIP-629): the skel sheets carry no checked
     * glow — the solid ice fill and the lit border are the state. */
    color: #dcd8dc; /* finish 2026-09-08 */
}
check:active, radio:active {
    background-color: rgba(6, 5, 8, 0.50); /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
}

/* progress bars — rose on glass; no halo, the fill is the light
 * (WIP-629 — the skel sheets' progress carries no glow either). */
/* The groove is `Theme.shelfDeep` with the void catch-shadow along its
 * head, and the fill is soften(glacier[5], 0.55) -> glacier[5] under a
 * glacier[6] catch-light — `shell/MeterRow.qml`, value for value, so a
 * meter in an app and a meter on the desktop are one instrument. */
progressbar trough {
    background-color: rgba(7, 6, 9, 0.34);
    background-image: linear-gradient(to bottom,
        rgba(5, 4, 7, 0.55) 0%, rgba(5, 4, 7, 0) 60%);
    border-radius: 999px;
}
progressbar progress {
    background-color: #dcd8dc;
    min-height: 4px; /* finish 2026-09-08 */
    background-image: none; /* finish 2026-09-08 */
    background-image:
        linear-gradient(to bottom,
            rgba(248, 246, 248, 0.90) 0%, rgba(248, 246, 248, 0) 46%),
        linear-gradient(to right,
            rgba(220, 216, 220, 0.55) 0%, #dcd8dc 100%);
    border-radius: 999px;
}

/* focus + selection accents move from white to galaxy teal */
entry:focus, spinbutton:focus, entry:focus-within, spinbutton:focus-within,
searchentry:focus-within {
    border-color: #b5b2b7; /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
    outline: none; /* finish 2026-09-08 */
}
/* Text selection. The comment above promised "selection" and the rule
 * below it only ever set entry:focus, so highlighted text inside every
 * NYXUS entry/textview fell back to stock Adwaita blue whenever the app
 * ran without the user gtk.css (2026-08-14). Solid with white ink — the
 * same values the skel sheet's `selection` rule carries, per THE RATION:
 * state is solid, never glass. */
selection,
entry selection,
spinbutton selection,
textview text selection,
label selection, *:selected {
    background-color: rgba(220, 216, 220, 0.13); /* finish 2026-09-08 */
    color: #f4f0f4;
}
/* The selected row is defined ONCE, above, and it is solid. The 0.20-alpha
 * block that stood here was the second of two definitions in this file. Do not
 * re-add one; change the rule above and gtk-3.0/gtk-4.0 gtk.css together. */
/* TRK-3000 — Adwaita / first-party primary is glacier ice, never rose.
 * TRK-3366 — and it is the STONE, not a plate: dark derived ground
 * (elevated + glacier[0] 0.16 = #221a4a), glacier[0] ring, peak-ice text —
 * the shell's own SetIceFace lens language, owner 2026-08-28 "all nyxus
 * apps follow that same look". Checked = the ruled selected ground #150e33.
 * Defined once; do not re-add a suggested-action rule (13q43). */
button.primary,
button.suggested-action,
.suggested-action,
button.default {
    background-color: #565458; /* finish 2026-09-08 · SetButton primary ground */
    background-image:
        linear-gradient(to bottom, rgba(229, 224, 228, 0.22) 0px, rgba(229, 224, 228, 0.22) 4px,
                        rgba(181, 178, 183, 0.12) 4px, rgba(181, 178, 183, 0.12) 7px,
                        rgba(181, 178, 183, 0) 7px); /* finish 2026-09-08 */
    color: #f4f0f4; /* finish 2026-09-08 */
    font-weight: 600; /* finish 2026-09-08 */
    border-color: #817e82; /* finish 2026-09-08 */
    text-shadow: none;
    box-shadow: none; /* finish 2026-09-08 */
}
button.primary:hover,
button.suggested-action:hover,
.suggested-action:hover,
button.default:hover {
    background-color: #565458; /* finish 2026-09-08 */
    background-image:
        linear-gradient(to bottom, rgba(229, 224, 228, 0.40) 0px, rgba(229, 224, 228, 0.40) 4px,
                        rgba(181, 178, 183, 0.22) 4px, rgba(181, 178, 183, 0.22) 7px,
                        rgba(181, 178, 183, 0) 7px); /* finish 2026-09-08 */
    border-color: #dcd8dc; /* finish 2026-09-08 */
    color: #f8f6f8;
    box-shadow: none; /* finish 2026-09-08 */
}
button.primary:active,
button.suggested-action:active,
.suggested-action:active,
button.default:active {
    background-color: #565458; /* finish 2026-09-08 */
    background-image: linear-gradient(to bottom, rgba(5, 4, 7, 0.22), rgba(5, 4, 7, 0.22)); /* finish 2026-09-08 */
    border-color: #dcd8dc; /* finish 2026-09-08 */
    color: #f8f6f8;
    box-shadow: none; /* finish 2026-09-08 */
}

/* ══ THE LONG TAIL (2026-08-14) — same block as the skel sheets, value for
 * value: notebook tabs, levelbar, separator, expander, calendar, column
 * headers. These had no rule HERE either, so an app carrying one of them
 * showed a stock widget even with chrome installed. */
notebook > header             { background-color: transparent; border: none; }
notebook > header > tabs > tab {
    min-height: 32px;
    padding: 4px 14px;
    border-radius: 0; /* finish 2026-09-08 */
    border: none; /* finish 2026-09-08 */
    background-color: transparent;
    color: #b2aeb3;
    box-shadow: inset 0 -2px 0 transparent; /* finish 2026-09-08 */
    transition: box-shadow 140ms ease, color 140ms ease;
}
notebook > header > tabs > tab:hover    { color: #f4f0f4;
                                          box-shadow: inset 0 -2px 0 rgba(220, 216, 220, 0.35); } /* finish 2026-09-08 */
notebook > header > tabs > tab:checked  { color: #f4f0f4;
                                          background-color: transparent;
                                          box-shadow: inset 0 -2px 0 #dcd8dc; } /* finish 2026-09-08 */
viewswitcher button, viewswitcherbar button, tabbar tab { /* finish 2026-09-08 */
    background-color: transparent; background-image: none;
    border: none; border-radius: 0; box-shadow: inset 0 -2px 0 transparent;
    color: #b2aeb3; text-shadow: none;
}
viewswitcher button:hover, viewswitcherbar button:hover, tabbar tab:hover {
    background-color: rgba(244, 240, 244, 0.05); color: #f4f0f4;
}
viewswitcher button:checked, viewswitcherbar button:checked, tabbar tab:selected {
    background-color: transparent; color: #f4f0f4;
    box-shadow: inset 0 -2px 0 #dcd8dc;
}
viewswitcher button:checked image { color: #dcd8dc; }

levelbar trough {
    background-color: rgba(7, 6, 9, 0.34);
    background-image: linear-gradient(to bottom,
        rgba(5, 4, 7, 0.55) 0%, rgba(5, 4, 7, 0) 60%);
    border: none;
    border-radius: 999px;
    min-height: 6px;
}
levelbar block {
    border: none;
    border-radius: 999px;
    background-color: rgba(17, 14, 19, 0.92);
}
levelbar block.filled { background-color: #dcd8dc; }
levelbar block.low    { background-color: #d8a464; } /* finish 2026-09-08 */
levelbar block.high,
levelbar block.full   { background-color: #2cf597; }

/* A separator is the definition of a structural divider, so §1.4's structural
 * rung is not a compromise here, it is the spec: "Dividers, non-interactive
 * borders. Neutral, not accent." Was rgba(176,36,120,0.35). Mirrors gtk-4.0's
 * `separator` (task 1) — and this copy is the one that shows, because
 * CHROME_CSS loads at PRIORITY_USER. */
separator {
    background-color: rgba(129, 126, 130, 0.25); /* finish 2026-09-08 */
    min-width: 1px;
    min-height: 1px;
}

expander        { color: #d4cfd4; }
expander:hover  { color: #f4f0f4; }

calendar { background-color: transparent; color: #f4f0f4; }
/* Same structural rule as the column header below, seventeen lines apart — they
 * move together or this file has two kinds of divider (§1.4, law 1). Mirrors
 * gtk-4.0's `calendar > header` (task 1). Was rgba(176,36,120,0.35). */
calendar > header { color: #f4f0f4; border-bottom: 1px solid rgba(129, 126, 130, 0.25); } /* finish 2026-09-08 */
calendar > grid > label.today {
    background-color: transparent; /* finish 2026-09-08 */
    color: #f4f0f4;
    border-radius: 8px;
    /* gold_glow #d8a464 — a point of light, never a gold fill (TRK-3000). */
    box-shadow: inset 0 0 0 1px #d8a464;
}
calendar > grid > label:selected {
    background-color: rgba(220, 216, 220, 0.13); /* finish 2026-09-08 */
    box-shadow: inset 0 0 0 1px rgba(220, 216, 220, 0.55); /* finish 2026-09-08 */
    color: #f4f0f4;
    border-radius: 8px;
}
calendar > grid > label.other-month { color: rgba(178, 174, 179, 0.5); }

columnview > header > button {
    background-color: transparent;
    color: #b2aeb3;
    border: none;
    /* A column-header rule is the longest structural line in a list view.
     * WIP-520 damped it to rgba(176,36,120,0.35) because a long line must never
     * take the plum at full strength; that reasoning is PRESERVED and generalised
     * by §1.4 — a structural line does not take the accent at any strength. It is
     * the neutral structural rung now. Mirrors gtk-4.0's
     * `columnview > header > button, treeview header button` (task 1). */
    border-bottom: 1px solid rgba(129, 126, 130, 0.25); /* finish 2026-09-08 */
    padding: 6px 10px;
}
columnview > header > button:hover { color: #f4f0f4; }

/* ── THE CARD SECTION HEADER (TRK-3272) ─────────────────────────────────── *
 * The reference capture of the owner's own desktop shows the same header on
 * every widget: a small uppercase letterspaced title with a coloured pip at
 * the leading edge, and a dimmed readout trailing right. `Widgets.qml`
 * ChipHead is the definition — a 7 px pip, the title at Theme.tMicro (9 px)
 * / wStrong / trackMicro (1.4 px) in textDim, a spacer, the trail in
 * textMuted at Theme.fNum.
 *
 * It is declared here as well as in nyxus_glass.py because the apps that do
 * NOT call apply_glass (Settings, Notepad, Stickies, the Launcher, Clock,
 * Terminal, Battery, Drop, Net usage) wear this sheet and only this sheet.
 * Same values in both, or the header an app gets depends on which module it
 * happened to import.
 *
 * The pip is also the build's ATTENTION cue — "attention/busy = a small
 * filled pip at the leading edge" — so one element does both jobs instead of
 * two that can drift apart. */
.nyx-section {
    font-family: 'Inter Display', 'Inter', 'Cantarell', 'DejaVu Sans', sans-serif;
    font-size: 9px;
    font-weight: 700;
    letter-spacing: 1.4px;
    text-transform: uppercase;
    color: #b2aeb3;
}
.nyx-section-trail {
    font-family: 'Inter', 'Cantarell', 'DejaVu Sans', sans-serif; font-feature-settings: "tnum";
    font-size: 9px;
    color: #d4cfd4;
}
.nyx-section-pip {
    background-color: #b5b2b7;
    border-radius: 999px;
    min-width: 7px;
    min-height: 7px;
}
.nyx-section-pip.ok    { background-color: #2cf597; }
.nyx-section-pip.warn  { background-color: #d8a464; }
.nyx-section-pip.alert { background-color: #ff2d55; }

/* The hairline between a head and its body. ALPHA on glacier[4], therefore a
 * SEAM under `_tokens.edges.seams.idle._role` and exempt from the 3:1 mark
 * floor by that ruling. `Theme.soften(glacier[4], 0.34)` exactly — this is
 * Widgets.qml ChipRule, not a value chosen to resemble it. */
.nyx-rule {
    background-color: rgba(129, 126, 130, 0.34);
    min-height: 1px;
}

/* ══ FINISH PASS 2026-09-08 · the little stuff ═══════════════════════════ *
 * Same block as ~/.config/gtk-4.0/gtk.css carries, so an app that loads
 * this chrome and one that only reads the user sheet wear one finish.
 * Material: chip rgba(6,4,14,0.34), panel 0.62 over it, glacier rim
 * rgba(124,112,224,0.45), ice #d9d5ff as text / hairline / dot / thin fill
 * only. No shadows, no glows, no filled accent areas. */
/* finish 2026-09-08 */
*:focus-visible, button:focus-visible, entry:focus-visible, switch:focus-visible,
check:focus-visible, radio:focus-visible, row:focus-visible, dropdown:focus-visible,
scale:focus-visible slider {
    outline: 1px solid #dcd8dc;
    outline-offset: -1px;
    box-shadow: none;
}
link, label.link, *:link, label > link, .link { color: #dcd8dc; text-decoration: none; }
link:hover, label.link:hover, *:link:hover { color: #b5b2b7; text-decoration: underline; }
*:visited { color: #dcd8dc; }
image { color: #d4cfd4; }
row:selected image, button:checked image { color: #dcd8dc; }
label.dim-label, .dim-label, .caption, .subtitle { color: #b2aeb3; }
.accent, label.accent { color: #dcd8dc; }
.error, label.error { color: #ff5c7a; }
.warning, label.warning { color: #d8a464; }
.success, label.success { color: #2cf597; }
.navigation-sidebar > row, .sidebar-pane list > row, .sidebar list > row {
    border-radius: 10px;
}
.sidebar-pane list > row:selected, .sidebar list > row:selected,
.navigation-sidebar > row:selected:hover {
    background-color: rgba(220, 216, 220, 0.13);
    box-shadow: inset 3px 0 0 #dcd8dc;
    color: #f4f0f4;
}
window.dialog, window.messagedialog, window.alert,
dialog > sheet, dialog.alert > sheet, dialog.floating > sheet,
dialog-host > dialog > sheet, window.dialog > box, window.messagedialog > box {
    border-radius: 22px;
    box-shadow: none;
}
dialog > sheet, dialog.alert > sheet, dialog.floating > sheet, dialog-host > dialog > sheet {
    background-color: #110e13;
    background-image: linear-gradient(to bottom, rgba(6, 5, 8, 0.62), rgba(6, 5, 8, 0.62)),
                      linear-gradient(to bottom, rgba(6, 5, 8, 0.34), rgba(6, 5, 8, 0.34));
    border: 1px solid rgba(129, 126, 130, 0.45);
    color: #f4f0f4;
}
dialog.alert .response-area > button, messagedialog .response-area > button { border-radius: 10px; margin: 4px; }
dialog-host > .dimming, window.dialog > .dimming { background-color: rgba(6, 5, 8, 0.45); }
toast, .toast {
    background-color: #110e13;
    background-image: linear-gradient(to bottom, rgba(6, 5, 8, 0.62), rgba(6, 5, 8, 0.62)),
                      linear-gradient(to bottom, rgba(6, 5, 8, 0.34), rgba(6, 5, 8, 0.34));
    border: 1px solid rgba(129, 126, 130, 0.45);
    border-radius: 14px;
    box-shadow: inset 3px 0 0 #dcd8dc;
    color: #f4f0f4;
    padding-left: 8px;
}
toast button, toast button.circular { background-color: transparent; background-image: none; border-color: transparent; }
toast button:hover { border-color: rgba(181, 178, 183, 0.45); }
banner > revealer > widget, infobar > revealer > box, infobar, .infobar {
    background-color: rgba(6, 5, 8, 0.62);
    background-image: none;
    border: 1px solid rgba(129, 126, 130, 0.45);
    border-radius: 14px;
    box-shadow: inset 3px 0 0 #dcd8dc;
    color: #f4f0f4;
    padding-left: 8px;
}
infobar.warning > revealer > box, infobar.warning, banner.warning > revealer > widget,
.infobar.warning { box-shadow: inset 3px 0 0 #E0B072; }
infobar.error > revealer > box, infobar.error, banner.error > revealer > widget,
.infobar.error { box-shadow: inset 3px 0 0 #E0A05A; }
infobar button, banner button {
    background-color: rgba(6, 5, 8, 0.34); background-image: none;
    border: 1px solid rgba(129, 126, 130, 0.45); color: #f4f0f4;
}
.boxed-list > row, list.boxed-list > row, preferencesgroup list > row {
    border-bottom: 1px solid rgba(129, 126, 130, 0.20);
    background-color: transparent;
}
.boxed-list > row:last-child, preferencesgroup list > row:last-child { border-bottom: none; }
.boxed-list > row:hover, preferencesgroup list > row:hover { background-color: rgba(244, 240, 244, 0.05); }
row.expander > list, row.expander list.nested { background-color: rgba(6, 5, 8, 0.20); }
spinbutton > text { background: transparent; border: none; box-shadow: none; }
spinner { color: #dcd8dc; }
paned > separator { background-color: rgba(129, 126, 130, 0.25); background-image: none; min-width: 1px; min-height: 1px; }
paned > separator:hover { background-color: rgba(181, 178, 183, 0.45); }
searchbar > revealer > box { background-color: transparent; border-bottom: 1px solid rgba(129, 126, 130, 0.25); box-shadow: none; }
actionbar > revealer > box, .toolbar, toolbar {
    background-color: transparent; background-image: none;
    border-top: 1px solid rgba(129, 126, 130, 0.25); box-shadow: none;
}
menubar { background-color: transparent; }
menubar > item { color: #d4cfd4; border-radius: 8px; }
menubar > item:hover { background-color: rgba(244, 240, 244, 0.06); color: #f4f0f4; box-shadow: none; }
colorswatch { border-radius: 8px; box-shadow: inset 0 0 0 1px rgba(129, 126, 130, 0.45); }
colorswatch:selected { box-shadow: inset 0 0 0 1px #dcd8dc; }
.osd, .osd.background { background-color: rgba(6, 5, 8, 0.62); border: 1px solid rgba(129, 126, 130, 0.45); border-radius: 14px; box-shadow: none; color: #f4f0f4; }
popover > contents modelbutton:hover, popover > contents button.flat:hover,
menu menuitem:hover { background-color: rgba(86, 84, 88, 0.11); background-image: none; box-shadow: inset 0 0 0 1px #dcd8dc; color: #f4f0f4; } /* finish 2026-09-08 */
popover > contents modelbutton:active, menu menuitem:active { color: #dcd8dc; }
popover > contents separator, menu separator { background-color: rgba(129, 126, 130, 0.25); margin: 4px 0; }
placessidebar row:selected, .places-list row:selected {
    background-color: rgba(220, 216, 220, 0.13); box-shadow: inset 3px 0 0 #dcd8dc; color: #f4f0f4;
}
placessidebar row:hover, .places-list row:hover { background-color: rgba(244, 240, 244, 0.05); }
/* ══ END FINISH PASS 2026-09-08 ══ */
"""

# ── THE WINDOW'S OWN CONTROLS, SAID LAST (2026-12-18, P1-T1c) ──────────────
# CHROME_CSS above already makes minimise / maximise / close bare. It loads at
# PRIORITY_USER. `nyxus_glass.apply_glass` loads each app's sheet one rung up
# (USER + 1), and that sheet has a plain `button` rule: a filled, bordered body
# with a 12 px radius and 8/16 px padding. A provider on a higher rung wins
# whatever the selector weighs, so that rule put a BOX back around the three
# window controls of every app that wears the glass, and the toolkit's own
# theme drew a disc behind each glyph inside the box. The owner: no boxes.
#
# So these few rules are loaded by themselves, on a rung ABOVE every app sheet
# (USER + CONTROLS_PRIORITY_STEP), and they clear the glyph's disc too. The
# colours are the gtk-4.0 sheet's ("THE WINDOW'S OWN CONTROLS"): bare and quiet
# at rest, the words' white under the hand, the look's red for close. Retune
# the two together.
#
# The wash under the hand is DRAWN AS A DISC (a radial gradient with fixed
# radii), not as the button's own background: a header gives these buttons its
# full height (22 x 32 px measured), and a filled 22 x 32 body with a round
# radius is a lozenge, not a circle. Close adds a one-pixel ring of the red.
#
# THE CLOSE CROSS IS DRAWN HERE TOO. The icon theme's own
# `window-close-symbolic.svg` is a stroked path with no fill, and GTK 4.24
# draws a symbolic icon from its fills only: the glyph comes out EMPTY
# (measured in a sealed session, before and after this change). Inside a box
# that was an empty box; on a bare control it would be nothing at all. So the
# cross is two 1.5 px diagonals in an 11 px square, in the glyph's colour, and
# the theme's picture for close is hidden so the two can never double up.
# The rungs in use today: glass and the apps' own sheets USER + 1, the kit's
# depth sheet USER + 2, nyxus_field / nyxus_settings_kit / nyxus_account
# USER + 3. Ten leaves room; tests/test_p1t1c_live_chrome.py fails the day
# another module loads a sheet on a rung as high as this one.
CONTROLS_PRIORITY_STEP = 10
CONTROLS_CSS = """
windowcontrols {
    background-color: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
}
windowcontrols button, button.titlebutton {
    min-width: 22px;
    min-height: 22px;
    margin: 0 3px;
    padding: 0;
    border-radius: 999px;
    background-color: transparent;
    background-image: none;
    border: 1px solid transparent;
    box-shadow: none;
    outline: none;
    text-shadow: none;
    color: #c2bec3;
    transition: background-color 140ms ease, color 140ms ease,
                border-color 140ms ease;
}
windowcontrols button image, button.titlebutton image {
    background-color: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
    padding: 0;
    color: #c2bec3;
}
windowcontrols button.close, button.titlebutton.close {
    background-image:
        linear-gradient(45deg, rgba(194, 190, 195, 0) 42%, rgba(194, 190, 195, 1) 45.2%,
                        rgba(194, 190, 195, 1) 54.8%, rgba(194, 190, 195, 0) 58%),
        linear-gradient(135deg, rgba(194, 190, 195, 0) 42%, rgba(194, 190, 195, 1) 45.2%,
                        rgba(194, 190, 195, 1) 54.8%, rgba(194, 190, 195, 0) 58%);
    background-size: 11px 11px, 11px 11px;
    background-position: center, center;
    background-repeat: no-repeat, no-repeat;
}
windowcontrols button.close image, button.titlebutton.close image {
    opacity: 0;
}
windowcontrols button:hover, button.titlebutton:hover {
    background-color: transparent;
    background-image: radial-gradient(circle,
        rgba(243, 238, 242, 0.12) 0px, rgba(243, 238, 242, 0.12) 10.5px,
        rgba(243, 238, 242, 0) 11.5px);
    border-color: transparent;
    box-shadow: none;
    color: #ffffff;
}
windowcontrols button:hover image, button.titlebutton:hover image {
    color: #ffffff;
}
windowcontrols button:active, button.titlebutton:active {
    background-color: transparent;
    background-image: radial-gradient(circle,
        rgba(243, 238, 242, 0.20) 0px, rgba(243, 238, 242, 0.20) 10.5px,
        rgba(243, 238, 242, 0) 11.5px);
    border-color: transparent;
    box-shadow: none;
}
windowcontrols button.close:hover, button.titlebutton.close:hover {
    background-color: transparent;
    background-size: 11px 11px, 11px 11px, auto;
    background-position: center, center, center;
    background-repeat: no-repeat, no-repeat, no-repeat;
    background-image:
        linear-gradient(45deg, rgba(255, 92, 122, 0) 42%, rgba(255, 92, 122, 1) 45.2%,
                        rgba(255, 92, 122, 1) 54.8%, rgba(255, 92, 122, 0) 58%),
        linear-gradient(135deg, rgba(255, 92, 122, 0) 42%, rgba(255, 92, 122, 1) 45.2%,
                        rgba(255, 92, 122, 1) 54.8%, rgba(255, 92, 122, 0) 58%),
        radial-gradient(circle,
        rgba(255, 92, 122, 0.14) 0px, rgba(255, 92, 122, 0.14) 9.5px,
        rgba(255, 92, 122, 0.65) 10px, rgba(255, 92, 122, 0.65) 11px,
        rgba(255, 92, 122, 0) 11.5px);
    border-color: transparent;
    box-shadow: none;
    color: #ff5c7a;
}
windowcontrols button.close:active, button.titlebutton.close:active {
    background-color: transparent;
    background-size: 11px 11px, 11px 11px, auto;
    background-position: center, center, center;
    background-repeat: no-repeat, no-repeat, no-repeat;
    background-image:
        linear-gradient(45deg, rgba(255, 92, 122, 0) 42%, rgba(255, 92, 122, 1) 45.2%,
                        rgba(255, 92, 122, 1) 54.8%, rgba(255, 92, 122, 0) 58%),
        linear-gradient(135deg, rgba(255, 92, 122, 0) 42%, rgba(255, 92, 122, 1) 45.2%,
                        rgba(255, 92, 122, 1) 54.8%, rgba(255, 92, 122, 0) 58%),
        radial-gradient(circle,
        rgba(255, 92, 122, 0.26) 0px, rgba(255, 92, 122, 0.26) 9.5px,
        rgba(255, 92, 122, 0.65) 10px, rgba(255, 92, 122, 0.65) 11px,
        rgba(255, 92, 122, 0) 11.5px);
    border-color: transparent;
    box-shadow: none;
    color: #ff5c7a;
}
windowcontrols button.close:hover image, button.titlebutton.close:hover image {
    color: #ff5c7a;
}
windowcontrols button:disabled:not(.close),
button.titlebutton:disabled:not(.close) {
    background-color: transparent;
    background-image: none;
    border-color: transparent;
    box-shadow: none;
    color: rgba(194, 190, 195, 0.45);
}
windowcontrols button:disabled image, button.titlebutton:disabled image {
    color: rgba(194, 190, 195, 0.45);
}
"""

_CHROME_PROVIDER_INSTALLED = False


# ── Hover scramble effect ────────────────────────────────────────────────────
# Owner 2026-08-25 / TRK-3069: prior-build leftover. Off means off.
# The letter-shuffle was inherited from the prior NYXUS build. Do not
# re-arm it. The class and helpers stay so leftover callers cannot
# resurrect the walk; attach_scramble / _walk_attach_scramble / trigger
# all return immediately.
#
# When it was live: the mouse entering any plain Gtk.Label rapidly cycled
# visible characters through random ASCII/symbol chars and then "settled"
# left-to-right back to the original text. That is no longer a feature.
_SCRAMBLE_POOL = ("!<>-_\\/[]{}=+*^?#@&%$" +
                  "ABCDEFGHIJKLMNOPQRSTUVWXYZ" +
                  "abcdefghijklmnopqrstuvwxyz" +
                  "0123456789")
_SCRAMBLE_TICK_MS    = 28      # frame interval
_SCRAMBLE_TOTAL_TICKS = 18     # ~500ms total animation
_SCRAMBLE_MAX_LEN     = 200    # r4: was 60 — bumped so status bars,
                               # full button labels, and footer copy
                               # all qualify for hover-scramble.


class _Scrambler:
    """Per-label scramble animator. One instance attached to each label."""
    __slots__ = ("label", "original", "tick_id", "step")

    def __init__(self, label: Gtk.Label):
        self.label    = label
        self.original = None
        self.tick_id  = 0
        self.step     = 0

    def trigger(self):
        # Owner 2026-08-25 / TRK-3069: prior-build leftover. Off means off.
        return
        # Don't re-trigger mid-animation
        if self.tick_id:
            return
        try:
            text = self.label.get_text() or ""
        except Exception:
            return
        if not text or len(text) > _SCRAMBLE_MAX_LEN:
            return
        self.original = text
        self.step     = 0
        try:
            self.tick_id = GLib.timeout_add(_SCRAMBLE_TICK_MS, self._tick)
        except Exception:
            self.tick_id = 0

    def _tick(self):
        self.step += 1
        if self.step >= _SCRAMBLE_TOTAL_TICKS or self.original is None:
            try: self.label.set_text(self.original or "")
            except Exception: pass
            self.tick_id = 0
            return False
        progress = self.step / _SCRAMBLE_TOTAL_TICKS
        reveal   = int(len(self.original) * progress)
        out = []
        for i, ch in enumerate(self.original):
            if i < reveal or ch in (" ", "\n", "\t"):
                out.append(ch)
            else:
                out.append(random.choice(_SCRAMBLE_POOL))
        try:
            self.label.set_text("".join(out))
        except Exception:
            self.tick_id = 0
            return False
        return True


_SCRAMBLE_OPT_OUT_CLASSES = (
    "nyx-no-scramble",
    # NOTE r4: per user request the scramble effect now applies to *every*
    # eligible label across every NYXUS app — including status bars,
    # footers, and mono-font labels. The only opt-out left is the explicit
    # `.nyx-no-scramble` class for cases where an app genuinely needs to
    # disable scrambling on a specific label (e.g. live tickers whose text
    # changes faster than the scramble animation can resolve).
)


def _attach_scramble_to_label(label: Gtk.Label) -> None:
    """Wire a single Gtk.Label up for hover-scramble. Idempotent + defensive."""
    try:
        if not isinstance(label, Gtk.Label):
            return
        if getattr(label, "_nyx_scramble_attached", False):
            return
        # Skip markup labels (rainbow titles etc.) -- scrambling would
        # destroy their Pango spans.
        try:
            if label.get_use_markup():
                return
        except Exception:
            pass
        # Opt-out CSS classes
        for cls in _SCRAMBLE_OPT_OUT_CLASSES:
            try:
                if label.has_css_class(cls):
                    return
            except Exception:
                pass
        text = ""
        try: text = label.get_text() or ""
        except Exception: pass
        if not text or len(text) > _SCRAMBLE_MAX_LEN:
            return

        scrambler = _Scrambler(label)
        motion = Gtk.EventControllerMotion()
        motion.connect("enter", lambda *_a: scrambler.trigger())
        label.add_controller(motion)
        label._nyx_scramble_attached = True
    except Exception as e:
        log.debug("attach_scramble label: %s", e)


def _walk_attach_scramble(widget) -> None:
    """Walk widget tree, attach scramble to every eligible Gtk.Label.

    Owner 2026-08-25 / TRK-3069: prior-build leftover. Off means off.
    Leftover callers must not re-arm the hover shuffle.
    """
    return
    try:
        if widget is None:
            return
        if isinstance(widget, Gtk.Label):
            _attach_scramble_to_label(widget)
            return  # labels have no relevant children to walk
        # Skip editable surfaces -- never mess with user-entered text.
        if isinstance(widget, (Gtk.Entry, Gtk.TextView, Gtk.SpinButton,
                               Gtk.SearchEntry, Gtk.PasswordEntry)):
            return
        # Walk children. GTK4 widgets expose get_first_child/get_next_sibling.
        if hasattr(widget, "get_first_child"):
            child = widget.get_first_child()
            while child is not None:
                _walk_attach_scramble(child)
                child = child.get_next_sibling()
    except Exception as e:
        log.debug("walk scramble: %s", e)


def attach_scramble(widget) -> None:
    """Public helper -- leftover callers must not re-arm scramble.

    Owner 2026-08-25 / TRK-3069: prior-build leftover. Off means off.
    install_chrome no longer walks or schedules re-walks.
    """
    return


def _install_global_css():
    global _CHROME_PROVIDER_INSTALLED
    if _CHROME_PROVIDER_INSTALLED: return
    try:
        prov = Gtk.CssProvider()
        # r12: substitute frost-tile placeholders with resolved file:// URLs.
        # Fetches the tile PNGs into ~/.cache/nyxus/graffiti/ on first call.
        # On fetch failure the placeholder becomes empty -> CSS falls back
        # gracefully to flat cream (background-image: url("") is a no-op).
        css_text = (CHROME_CSS if isinstance(CHROME_CSS, str)
                    else CHROME_CSS.decode("utf-8"))
        try:
            grid_url = _ensure_frost_tile(_FROST_TILE_GRID)
            glyph_url = _ensure_frost_tile(_FROST_TILE_GLYPHS)
            rose_url = _ensure_frost_tile(_ROSE_TILE_DEEP)
            css_text = (css_text
                        .replace("__NYX_TILE_GRID__",   grid_url)
                        .replace("__NYX_TILE_GLYPHS__", glyph_url)
                        .replace("__NYX_TILE_ROSE__",   rose_url))
        except Exception as e:
            log.warning("frost tile substitute: %s", e)
            css_text = (css_text
                        .replace("__NYX_TILE_GRID__",   "")
                        .replace("__NYX_TILE_GLYPHS__", "")
                        .replace("__NYX_TILE_ROSE__",   ""))
        css_bytes = css_text.encode("utf-8")
        try:
            prov.load_from_data(css_bytes)
        except TypeError:
            try:
                prov.load_from_data(css_bytes.decode("utf-8"))
            except Exception as e:
                log.warning("nyxus_chrome css load: %s", e)
                return
        disp = Gdk.Display.get_default()
        if disp is None: return
        # USER priority -- runs AFTER each app's APPLICATION provider so
        # the chrome translucency overrides whatever the app set first.
        Gtk.StyleContext.add_provider_for_display(
            disp, prov, Gtk.STYLE_PROVIDER_PRIORITY_USER)
        # The window's own controls: their own sheet, above every app sheet
        # (see CONTROLS_CSS). A failure here costs the bare controls only.
        try:
            ctl = Gtk.CssProvider()
            try:
                ctl.load_from_data(CONTROLS_CSS.encode("utf-8"))
            except TypeError:
                ctl.load_from_data(CONTROLS_CSS)
            Gtk.StyleContext.add_provider_for_display(
                disp, ctl,
                Gtk.STYLE_PROVIDER_PRIORITY_USER + CONTROLS_PRIORITY_STEP)
        except Exception as e:
            log.warning("nyxus_chrome controls css: %s", e)
        # The Board's wine line on every card and head (nyxus_glass.BOARD_CSS):
        # here too, for the tools that never call `apply_glass`.
        try:
            from nyxus_glass import wear_board
            wear_board(disp)
        except Exception as e:
            log.warning("nyxus_chrome board css: %s", e)
        _CHROME_PROVIDER_INSTALLED = True
    except Exception as e:
        log.warning("nyxus_chrome css: %s", e)


def _is_adw_app_window(window) -> bool:
    """True if `window` is an Adw.ApplicationWindow (uses set_content/
    get_content), False for plain Gtk.ApplicationWindow (uses set_child/
    get_child). Adw is optional — falls back to False if unavailable."""
    try:
        import gi as _gi
        _gi.require_version("Adw", "1")
        from gi.repository import Adw as _Adw
        return isinstance(window, _Adw.ApplicationWindow)
    except Exception:
        return False


def _apply_size_policy(window: Gtk.Window) -> None:
    """r5: open SMALL and let GTK auto-grow to natural content size.
    Default 480x320 is intentionally small; min 320x240 so the user can
    shrink further. resizable=True + setting size_request to the small
    minimum (not the default) means content can request more space and
    the window will naturally expand to fit it. Universal NYXUS rule:
    every app + every flyout opens compact, then grows to its content.

    r6 (2026-08-01, SS-09): that rule was being applied as an OVERRIDE, not a
    default, and it broke the apps that had already made a decision.

    The Welcome wizard calls self.fullscreen() in __init__ and then
    install_chrome() at the end of it. This function ran unfullscreen()
    followed by set_default_size(480, 320), so the wizard mapped at 480x320
    with its content — a 720px-minimum column inside a ScrolledWindow whose
    own minimum height is near zero — collapsed to nothing. That is the blank
    `dev.nyxus.welcome` window the VM audit found, and it is the first thing a
    new user is supposed to see.

    Same shape of problem, quieter: roughly two dozen NYXUS apps call
    set_default_size() themselves and then install_chrome(), and every one of
    those sizes was being thrown away here.

    So: apps that manage their own geometry set `_nyxus_own_geometry = True`
    and are left alone entirely; apps that chose a default size keep it; the
    compact policy still applies to everything that expressed no preference,
    which is what it was written for."""
    if getattr(window, "_nyxus_own_geometry", False):
        return
    try:
        window.unmaximize()
    except Exception: pass
    try:
        window.unfullscreen()
    except Exception: pass
    try:
        window.set_resizable(True)
    except Exception: pass

    chosen_w = chosen_h = -1
    try:
        chosen_w, chosen_h = window.get_default_size()
    except Exception:
        pass
    if chosen_w <= 0 or chosen_h <= 0:
        try:
            window.set_default_size(480, 320)
        except Exception as e:
            log.debug("set_default_size: %s", e)

    req_w = req_h = -1
    try:
        req_w, req_h = window.get_size_request()
    except Exception:
        pass
    if req_w <= 0 and req_h <= 0:
        try:
            # Min size only — natural request from content drives the actual size.
            window.set_size_request(320, 240)
        except Exception as e:
            log.debug("set_size_request: %s", e)


# ── AppKit naming ───────────────────────────────────────────────────────
# What the About window calls this app. `page_key` is the only identifier
# install_chrome is reliably given, so it is the primary key; a window title
# is the fallback but cannot be trusted alone because several apps put live
# content in it (Files shows the folder, Reader shows the filename), and
# "About Documents" is not a sentence anyone wants to read.
_APPKIT_NAMES = {
    "_home": "Settings",        "_control": "Control Center",
    "_store": "App Store",      "_sysmon": "System Monitor",
    "_screenshot": "Screenshot", "_notepad": "Notepad",
    "_launcher": "Launcher",    "_welcome": "Welcome",
    "_stickies": "Stickies",    "_powermenu": "Power",
    "_netusage": "Network Usage", "_battery": "Battery",
    "files": "Files",           "media": "Media",
    "calculator": "Calculator", "calendar": "Calendar",
    "clipboard": "Clipboard",   "weather": "Weather",
    "viewer": "Viewer",         "reader": "Reader",
    "archive": "Archive",       "clock": "Clock",
    "drop": "Drop",             "reminders": "Reminders",
    "shortcuts": "Shortcuts",
}


def _appkit_name(window: Gtk.Window, page_key: str) -> str:
    name = _APPKIT_NAMES.get(page_key or "")
    if name:
        return name
    try:
        t = (window.get_title() or "").strip()
    except Exception:
        t = ""
    if t:
        # "NYXUS Files" → "Files", so About does not read "NYXUS NYXUS Files".
        return t[6:].strip() if t.upper().startswith("NYXUS ") else t
    pretty = (page_key or "").lstrip("_").replace("_", " ").replace("-", " ")
    return pretty.title() or "NYXUS"


def install_chrome(window: Gtk.Window, *, page_key: str = "_home",
                   key: Optional[str] = None,
                   title_label: Optional[Gtk.Label] = None) -> None:
    """Install NYXUS chrome on `window`.

    NEW (r4): the window is made fully transparent so the user\'s desktop
    wallpaper shows through. The graffiti seen behind every app is the
    desktop wallpaper, NOT an embedded image. We no longer wrap the
    window\'s child in a Gtk.Overlay+GraffitiBackground (that was the old
    behaviour — it embedded the mural inside the app, which was wrong).

    What this function still does:
      * installs the global NYXUS CSS provider (Inter font, neon
        button outlines, frosted-glass panels, GodsApp visual language)
      * forces a sensible 900x650 default window size and clears any
        fullscreen/maximize state the app may have set
      * marks the window transparent so Hyprland can apply blur on top
        of the wallpaper for the frosted-glass look
      * optionally swaps a hero label\'s markup to the rainbow palette
      * does not attach hover-scramble (owner 2026-08-25 / TRK-3069:
        prior-build leftover; off means off)

    Compatible with both `Gtk.ApplicationWindow`, `Gtk.Window`, and
    `Adw.ApplicationWindow`. Idempotent: safe to call repeatedly.
    `page_key` is accepted for backward compatibility with the previous
    GraffitiBackground-based API, but is no longer used for image
    selection (no more embedded images). Returns None."""
    if window is None:
        return None
    if key is not None:
        page_key = key
    _install_global_css()
    _apply_size_policy(window)
    _clear_window_opaque_classes(window)
    try:
        window.add_css_class("nyxus-app")
    except Exception:
        pass

    # Re-entrancy guard. Use a plain attribute on the window itself —
    # Gtk.Widget.set_data was removed in PyGObject 3.42+ and would raise.
    if getattr(window, "_nyxus_chrome_installed", False):
        return None
    try:
        window._nyxus_chrome_installed = True
    except Exception:
        # Some widget subclasses are __slots__-locked; we tolerate that
        # and just lose the re-entrancy guard for those windows.
        pass

    # ── NYXUS AppKit (2026-08-11, Agent S) ──────────────────────────────
    # About, the Ctrl+? shortcuts window, Ctrl+W / Ctrl+Q, and remembered
    # window geometry. An audit of the 19-app roster found all four missing
    # from all nineteen — 76 defects with one shape.
    #
    # It is wired HERE rather than in each app on purpose. Every roster app
    # already calls install_chrome exactly once per window, so this reaches
    # all of them without nineteen near-identical edits that would then have
    # to be kept in step forever. It sits AFTER _apply_size_policy so that a
    # remembered size wins over the compact-open default, and after the
    # re-entrancy guard so it runs once per window.
    #
    # `install_appkit` is contracted never to raise; the guard here is for
    # the import itself, on hosts where the module is genuinely absent.
    #
    # ── SPEC §3 (2026-08-11, Agent U) ────────────────────────────────────
    # The same one-place argument now carries the app's PREFERENCES too.
    # `nyxus_app_specs` declares each roster app's spec once; passing it
    # here means an app's own Ctrl+, panel and its NYXUS Settings ▸ NYXUS
    # Apps sub-section render the identical list from the identical source
    # and write the identical keys. That is the whole defence against the
    # failure this repo has shipped three times (WIP-316/321/323): one
    # setting with two definitions, of which only one is read.
    #
    # `state_key` — page_key with the leading underscore stripped — is the
    # app's preference key. It is NOT the lowercased app name; that path in
    # install_appkit only runs when no state_key is passed, and one is
    # always passed here. Looking the spec up by the same string the prefs
    # are stored under is what makes the two surfaces agree by
    # construction rather than by matching literals in two files.
    _app_key = (page_key or "_home").lstrip("_")
    try:
        from nyxus_appkit import install_appkit, pref

        try:
            from nyxus_app_specs import spec_for
            _spec = spec_for(_app_key)
        except Exception as e:                            # pragma: no cover
            # A missing registry costs the per-app block and nothing else:
            # install_appkit still contributes UNIVERSAL_PREFS, so every
            # window keeps a settings panel.
            log.debug("install_chrome app specs: %s", e)
            _spec = None

        # "Remember window size and position" (UNIVERSAL_PREFS) had nothing
        # reading it — a toggle that does nothing is the placeholder the
        # spec's definition-of-done forbids. Reading it HERE rather than in
        # install_appkit keeps the change inside install_chrome's own lane
        # and still reaches all nineteen apps.
        _remember = True
        try:
            _remember = bool(pref(_app_key, "remember_geometry", True))
        except Exception:
            pass

        install_appkit(window, _appkit_name(window, page_key),
                       state_key=_app_key,
                       settings=_spec,
                       # Dialogs and flyouts are transient. Persisting a size
                       # per popup would fill the state file with entries
                       # nobody set and nobody can clear.
                       geometry=(window.get_transient_for() is None
                                 and page_key != "shortcuts"
                                 and _remember))
    except Exception as e:                                # pragma: no cover
        log.debug("install_chrome appkit: %s", e)

    # "Start minimised when launched at login" (UNIVERSAL_PREFS). The pref
    # is meaningless on a window the person opened themselves, so it is
    # honoured ONLY when the launch came from the autostart entry NYXUS
    # Settings writes — which sets NYXUS_AUTOSTART=1 in its Exec line. That
    # marker is the whole reason Settings writes its own entry rather than
    # symlinking the shipped .desktop.
    if os.environ.get("NYXUS_AUTOSTART") == "1":
        try:
            from nyxus_appkit import pref as _pref
            if bool(_pref(_app_key, "start_hidden", False)):
                window.minimize()
        except Exception as e:                            # pragma: no cover
            log.debug("install_chrome start_hidden: %s", e)

    # Find the current content widget (Adw uses get_content / Gtk uses
    # get_child) so a cosmic wrap can reparent it when that switch is on.
    cur = None
    try:
        if _is_adw_app_window(window):
            cur = window.get_content()
        elif hasattr(window, "get_child"):
            cur = window.get_child()
    except Exception as e:
        log.debug("install_chrome get content: %s", e)

    # ── Cosmic scene backdrops — OFF by default as of 2026-08-05 ─────────
    # These were added 2026-07-12: an animated deep-space vista drawn behind
    # every app's content. The owner found them and did not recognise them —
    # "there's stars in the background of some of these apps I open, that's
    # from an older date in a different build". He was right about where they
    # came from, and there are two good reasons they are not coming back on:
    #
    #   · They are NOISE behind content. A file list, a settings page and a
    #     terminal are things you read. The build's own material language is
    #     the galaxy glass the root window now paints (see the root rule in
    #     CHROME_CSS) — one calm surface, colour in the rim and the accent.
    #     A twinkling starfield underneath it is the opposite of that, and
    #     it is most of why these windows looked busy rather than designed.
    #   · They are expensive and unconditional. `CosmicSceneArea.__init__`
    #     starts a `GLib.timeout_add(50, ...)` that repaints 180 Cairo stars
    #     20 times a second FOREVER, in every window that has one, whether
    #     the window is focused, visible, or covered. Nothing stops it. On a
    #     laptop that is a background battery drain nobody asked for, in an
    #     app that is doing nothing.
    #
    # Kept behind a switch rather than deleted: the scenes are nice work and
    # a full-bleed one behind the Welcome wizard or About is a real use. Set
    # NYXUS_COSMIC_BACKDROPS=1 to bring them back.
    _cosmic_on = os.environ.get("NYXUS_COSMIC_BACKDROPS", "0") not in (
        "0", "", "false", "no", "off")
    try:
        from nyxus_cosmic_bg import CosmicSceneArea, scene_for, APP_SCENES
        if _cosmic_on and page_key in APP_SCENES and cur is not None:
            overlay = Gtk.Overlay()
            overlay.set_child(CosmicSceneArea(scene_for(page_key)))
            # `cur` is still parented to the window at this point. GTK4
            # refuses to reparent a widget that already has a parent — it
            # only logs `Can't set new parent GtkOverlay on widget GtkBox`
            # and leaves the overlay empty, and then set_child(overlay)
            # below drops `cur` on the floor. The window ends up showing
            # nothing but the cosmic backdrop. Detach first.
            if _is_adw_app_window(window):
                window.set_content(None)
            else:
                window.set_child(None)
            overlay.add_overlay(cur)
            if _is_adw_app_window(window):
                window.set_content(overlay)
            else:
                window.set_child(overlay)
    except Exception as e:
        log.debug("install_chrome cosmic wrap: %s", e)

    # Optional rainbow markup on a passed-in hero title.
    if title_label is not None:
        try:
            txt = title_label.get_text() or title_label.get_label() or ""
            if txt:
                title_label.set_use_markup(True)
                title_label.set_markup(rainbow_markup(txt))
                title_label.add_css_class("nyx-rainbow-title")
        except Exception as e:
            log.warning("install_chrome title: %s", e)

    # Owner 2026-08-25 / TRK-3069: prior-build leftover. Off means off.
    # Do not call _walk_attach_scramble or schedule +600/+2000 re-walks.
    return None


def _clear_window_opaque_classes(window: Gtk.Window) -> None:
    """Strip the classes that would re-paint the surface opaque, so the window
    wears CHROME_CSS's `window {}` glass — the body, Crown, Lip, Sheen, Glaze
    and ambient sweep defined above.

    ⛔ THIS FUNCTION USED TO ADD `.nyx-transparent` TO EVERY WINDOW, AND THAT
    IS WHY NO GTK APP IN THIS BUILD HAS EVER WORN ITS OWN MATERIAL.

    The two halves of this file have contradicted each other in writing since
    the glass landed. CHROME_CSS says, in its own comment, forty lines above
    the rule:

        `.nyx-transparent` keeps its hole: it is the explicit OPT-IN for the
        surfaces that really do want the wallpaper straight through.

    An opt-in that `install_chrome()` applies unconditionally is not an opt-in;
    it is a universal override. `window.nyx-transparent` sets
    `background-color: transparent; background-image: none`, so it cancelled
    the entire material rule immediately above it — every gradient, the Crown's
    sweep, all of it — for all 19 roster apps, plus every app that never calls
    `install_chrome` at all and is reached by the `present()` monkey-patch
    below. The elaborate glass was dead code on every window in the build.

    That is `WIP-19` exactly — "alpha 0 is a hole and alpha 1 is a wall, so a
    glass value at either end is a bug on sight" — reached from the alpha-0
    end for the second time, and it survived because a stylesheet that is
    correct in the file looks correct to every gate that greps the file.

    The stripping below is the half that was always right and stays: an app
    that sets `.background` or `.solid-csd` paints an opaque fill over the
    glass, which is the wall end of the same rule.

    Genuine opt-outs add `.nyx-transparent` themselves. That is one caller,
    not all of them."""
    if window is None:
        return
    try:
        if window.has_css_class("nyx-transparent"):
            window.remove_css_class("nyx-transparent")
    except Exception as e:
        log.debug("clear nyx-transparent: %s", e)
    try:
        if window.has_css_class("background"):
            window.remove_css_class("background")
    except Exception:
        pass
    try:
        if window.has_css_class("solid-csd"):
            window.remove_css_class("solid-csd")
    except Exception:
        pass


# ──────────────────────────────────────────────────────────────────────────────
# UNIVERSAL ENFORCEMENT (rev 2026-05-07 r13)
# ──────────────────────────────────────────────────────────────────────────────
# Until now, install_chrome() had to be called explicitly by every app — and
# any per-app set_default_size(900, 700) call would override the small-size
# policy. r13 fixes both by monkey-patching at module import time:
#
#   1. Gtk.Window.set_default_size  → clamped to NYXUS_MAX_DEFAULT (700x480)
#      so no app can open larger than the universal NYXUS default. Apps can
#      still be resized larger BY THE USER via the resizable window edge.
#   2. Gtk.Window.present / Adw.ApplicationWindow.present → wrapped to
#      auto-call install_chrome(self) on first present, so apps that forgot
#      to import or call install_chrome still get GALAXY styling, the
#      small default size, and the transparent surface.
#
# Both patches are idempotent + crash-proof (each call is wrapped in try).
# ──────────────────────────────────────────────────────────────────────────────

NYXUS_MAX_DEFAULT_W = 700
NYXUS_MAX_DEFAULT_H = 480

_NYX_PATCHED_FLAG = "_nyxus_universal_patched"

def _nyx_install_universal_patches():
    """Monkey-patch Gtk.Window + Adw.ApplicationWindow exactly once."""
    try:
        if getattr(Gtk.Window, _NYX_PATCHED_FLAG, False):
            return
    except Exception:
        return

    # ── 1. Clamp set_default_size on EVERY Gtk.Window subclass ──────────────
    try:
        _orig_sds = Gtk.Window.set_default_size
        def _nyx_set_default_size(self, w, h):
            try:
                cw = min(int(w) if w and w > 0 else NYXUS_MAX_DEFAULT_W,
                         NYXUS_MAX_DEFAULT_W)
                ch = min(int(h) if h and h > 0 else NYXUS_MAX_DEFAULT_H,
                         NYXUS_MAX_DEFAULT_H)
                return _orig_sds(self, cw, ch)
            except Exception:
                return _orig_sds(self, w, h)
        Gtk.Window.set_default_size = _nyx_set_default_size
    except Exception as e:
        log.debug("nyx patch set_default_size: %s", e)

    # ── 2. Auto-install chrome on first present() ───────────────────────────
    try:
        _orig_present = Gtk.Window.present
        def _nyx_present(self, *a, **kw):
            try:
                if not getattr(self, "_nyxus_chrome_installed", False):
                    install_chrome(self)
                _apply_size_policy(self)
            except Exception as e:
                log.debug("nyx present hook: %s", e)
            return _orig_present(self, *a, **kw)
        Gtk.Window.present = _nyx_present
    except Exception as e:
        log.debug("nyx patch present: %s", e)

    # ── 3. Same for Adw.ApplicationWindow if available ──────────────────────
    try:
        import gi as _gi
        _gi.require_version("Adw", "1")
        from gi.repository import Adw as _Adw
        _orig_adw_present = _Adw.ApplicationWindow.present
        def _nyx_adw_present(self, *a, **kw):
            try:
                if not getattr(self, "_nyxus_chrome_installed", False):
                    install_chrome(self)
                _apply_size_policy(self)
            except Exception as e:
                log.debug("nyx adw present hook: %s", e)
            return _orig_adw_present(self, *a, **kw)
        _Adw.ApplicationWindow.present = _nyx_adw_present
    except Exception as e:
        log.debug("nyx patch Adw.present (Adw missing is OK): %s", e)

    try:
        setattr(Gtk.Window, _NYX_PATCHED_FLAG, True)
    except Exception:
        pass

# Install patches at module import — every script that imports nyxus_chrome
# gets universal enforcement, even if it never explicitly calls install_chrome.
try:
    _nyx_install_universal_patches()
except Exception as _e:
    log.warning("nyxus_chrome universal patch failed: %s", _e)
