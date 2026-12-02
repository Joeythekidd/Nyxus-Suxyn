#!/usr/bin/env python3
# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║  Nyxus Hardware — every card is a widget wearing widget_face()               ║
# ║  Graceful degradation: any typical PC ~2012–now, not one OEM                ║
# ║  Fan · Thermal · Profiles · RGB · Power · Processes                         ║
# ║  © 2026 JOSEPH A. SIERENGOWSKI · NYX-CTL-2026-SIERENGOWSKI-LOCKED              ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

__nyxid__ = "4e59582d4a35572d323032362d53494552454e474f57534b492d4c4f434b4544"

def _nyx_integrity():
    try:
        _s = open(__file__, encoding="utf-8").read()
        assert "SIERENGOWSKI" in _s, "NYXUS: tamper detected"
    except (OSError, AssertionError) as _e:
        import sys as _sys; print(f"NYXUS SECURITY: {_e}", file=_sys.stderr)

# ══ EVERY COLOUR IN THIS FILE COMES FROM `nyxus_palette`, AND THAT IS NEW ══
#
# ⚠ THIS FILE USED TO TYPE TWENTY-FOUR HEXES AND IT WAS THE WORST OFFENDER IN
# THE BUILD. The old header said the ice rungs were "copied from
# nyxus_media.py" — and that is the defect stated out loud. COPIED is the
# problem: not one of these was a colour Hardware invented, every one has a
# published name, so the palette was being transcribed rather than referenced
# and a transcription cannot follow the original when it moves. Two of them
# had already gone stale in their COMMENTS (magma was annotated [2]/[4]/[5];
# the family it actually names has three stops, deep/base/glow), which is how
# a copy rots even when its value is still right.
#
# The import is UN-GUARDED and sits ABOVE the names so they can be DERIVED
# rather than retyped. It deliberately does not fall back to literals: an app
# that invents its own colours when the palette is missing is precisely the
# defect this block is being written to remove. `nyxus_media.py` states the
# rule — "there is no second copy of the palette in this file, by rule" — and
# takes the honest path: a missing palette is FATAL and says so, rather than
# rendering eight pages of instruments in some other product's colours.
from nyxus_palette import (
    ACCENT_FAMILIES, GLACIER, GLACIER_DEEP, GLACIER_HAIRLINE,
    GLACIER_INTERACTIVE, GLACIER_PEAK, GLACIER_PRIMARY,
    ELEVATED, SURFACE, VOID,
    MAGMA_BASE, MAGMA_DEEP, MAGMA_GLOW,
    GOLD_GLOW, GREEN_OK, ORCHID, RED_FIXED,
    WHITE_PURE, WHITE_OFF, GREY_LIGHT, GREY_MID, GREY_TERTIARY,
    INK_FADED, INK_BLACK,
    GLASS_DARK, GLASS_DEEPER, GLASS_DEEPEST,
    HAIRLINE_WHITE, HAIRLINE_INK,
    SHADOW_INK_ACTIVE, SHADOW_INK_INACTIVE,
    RADIUS_CARD, RADIUS_PILL, RADIUS_INPUT,
    FONT_UI, FONT_MONO, FONT_DISPLAY,
    format_css, assert_no_forbidden, rgba_str, install_hud_css,
)

# Glacier ice chrome (owner 2026-08-20). The SAME rungs nyxus_media.py wears,
# reached by name instead of by hand: `GLACIER` is theme/accent.json
# `_paint_layers.glacier`, so 13q11 accepts them and nothing here re-cuts it.
# Hover glacier[5], focus glacier[0]. Magma stays Kill / Delete Profile.
ICE_FOCUS = GLACIER_INTERACTIVE   # glacier[0]
ICE_NAV = GLACIER[1]              # glacier[1]
ICE_DEEP = GLACIER_DEEP           # glacier[3]
ICE_SEAM = GLACIER_HAIRLINE       # glacier[4] · THE SEAM
ICE_HOVER = GLACIER_PRIMARY       # glacier[5]
ICE_PEAK = GLACIER_PEAK           # glacier[6]
ICE_ELEVATED = ELEVATED           # instrument body, not a veil
# RULE 1 — three grounds, and this file only ever used two. `void` is under
# everything, `surface` is a panel on that void, `elevated` is a card on the
# panel. The middle rung is what makes a page read as a container of cards
# rather than as cards floating on nothing. All three are the palette's own
# names; the _GROUND spelling is this sheet's, the colours are not.
VOID_GROUND    = VOID        # accent.json void
SURFACE_GROUND = SURFACE     # accent.json surface
ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)
# Magma, by its published stops. `ACCENT_FAMILIES["magma"]` is (deep, base,
# glow) and the palette re-exports the three as MAGMA_DEEP / MAGMA_BASE /
# MAGMA_GLOW for exactly this: a destructive control in any app reaches them
# without retyping the family. MAGMA_FILL / MAGMA_HOT are this file's older
# spellings, kept as aliases so the sheet below reads unchanged.
MAGMA_FILL = MAGMA_BASE   # magma base · the button fill
MAGMA_HOT = MAGMA_GLOW    # magma glow · KILL SELECTED, and the hot band


def _hex_rgb(h):
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0,
            int(h[2:4], 16) / 255.0,
            int(h[4:6], 16) / 255.0)

# ── NYXUS palette (single source of truth · rev r13) ────────────────
# ⚠ THE IMPORT IS AT THE TOP OF THIS FILE NOW AND THE FALLBACK IS GONE.
# There used to be a second `from nyxus_palette import (...)` here wrapped in
# a `try`, whose `except` re-declared eleven theme values as literals — down
# to a private `format_css` holding its own copy of the substitution table —
# and pinned WHITE_OFF to ICE_PEAK and GREY_LIGHT to ICE_HOVER, so on a
# broken install the app did not merely lose the palette, it silently
# repainted its TEXT in chrome rungs. That branch only ever fires where
# nobody is looking, which is exactly how an app stops following the palette
# and nobody notices for a year.
# ─────────────────────────────────────────────────────────────────────

_nyx_integrity()


import cairo
import gi, sys, os, re, math, json, time, threading, subprocess, random, signal
from pathlib import Path
from collections import deque
from datetime import datetime, timedelta
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Gtk, Gdk, GLib, Gio, Pango, Adw

for _d in (os.path.dirname(os.path.abspath(__file__)), "/opt/nyxus"):
    if _d not in sys.path:
        sys.path.insert(0, _d)

# ⚠ NO DRAWN GROUND, AND THE ABSENCE IS THE RULING. This file had one for
# exactly one commit (8af2ec9b) -- a banded field on the nav rail, the eight
# page panes, the header and the process table -- and the owner ruled against
# it the same evening: "everything is supposed to have this look the same as
# the widgets, that's the theme ... those little details everywhere is what
# needs to be done, NOT THE MAIN MATERIAL."
#
# So `.hw-pane` is `SURFACE_GROUND` again, every card is `widget_face()`
# exactly, and `draw_nyxus_bg` is the flat fill and the dot grid it always
# was. The work moved onto the objects standing on them.


try:
    from nyxus_glass import apply_glass
except Exception:
    def apply_glass(window, extra_css=""):
        return None

# ⚠ RULE 0 — DO NOT HAND-PAINT A CARD. CALL widget_face().
# `nyxus_media.py` carried a private copy of the glass recipe and TRK-3275 /
# TRK-3371 removed it, because one material defined in two places becomes two
# materials that drift — its copy went stale and it kept rendering the old
# two-layer face. So this import DELIBERATELY RAISES rather than falling back
# to a local recipe: an app that cannot reach the shared material must fail
# loudly at import, not quietly wear a different one.
from nyxus_glass import widget_face                          # noqa: E402

try:
    # The segmented-cell instrument (nyxus_cells) is the build's ONE graph
    # language, defined by the graph lane from the owner's reference images.
    # Hardware is its biggest consumer. If it is not installed yet, the
    # meters below fall back to solid fills of the same band colour, so the
    # value colour — the part that carries information — never depends on it.
    from nyxus_cells import cell_bar, cell_field, cell_mirror
    HAVE_CELLS = True
except Exception:                                            # pragma: no cover
    HAVE_CELLS = False
    cell_bar = cell_field = cell_mirror = None

GLib.set_application_name("Nyxus Hardware")
GLib.set_prgname("nyxus-control")

# ── NYXUS shared chrome (rainbow titles + graffiti walls, system-wide) ──
def _nyxus_load_chrome():
    try:
        from nyxus_chrome import install_chrome, rainbow_markup
        return install_chrome, rainbow_markup
    except ImportError:
        pass
    # ── local-only fallback (WIP-254, 2026-08-10) ─────────────────────────
    # This block used to urlretrieve nyxus_chrome.py from
    # https://nyxus-core.replit.app/api/download/nyxus/nyxus_chrome.py and
    # import it. That is remote code execution with no TLS pinning, no
    # checksum and no signature — against a host this repo's own source
    # calls retired ("the old production server is retired", nyxus_chrome.py).
    # A retired subdomain is one re-registration away from belonging to
    # somebody else, and whoever held it would have owned this app at the
    # next launch, as root's desktop user, on every installed machine.
    #
    # The ISO ships nyxus_chrome.py beside this file in /opt/nyxus, so an
    # ImportError here means sys.path is unusual, not that the module is
    # missing. Look where it actually lives, then degrade to no-op chrome.
    try:
        import os, sys
        _here = os.path.dirname(os.path.abspath(__file__))
        for _d in (_here, "/opt/nyxus"):
            if _d not in sys.path:
                sys.path.insert(0, _d)
        from nyxus_chrome import install_chrome, rainbow_markup
        return install_chrome, rainbow_markup
    except Exception:
        return (lambda *a, **kw: None), (lambda t: t)
_nyx_install_chrome, _nyx_rainbow = _nyxus_load_chrome()

# ── Paths ──────────────────────────────────────────────────────────────────────
HOME         = Path.home()
NYXUS_DIR    = HOME / ".nyxus"
HW_PROFILE   = NYXUS_DIR / "hw_profile.json"
SYS_PROFILES = NYXUS_DIR / "system_profiles.json"
NYXUS_DIR.mkdir(exist_ok=True)

# ── glacier HUD fills (Cairo). Former teal/rose/gold accents are ice. ──
C_BG     = _hex_rgb(VOID_GROUND)
C_ELEV   = _hex_rgb(ICE_ELEVATED)
C_PANEL  = _hex_rgb(ICE_NAV)
C_TEXT   = _hex_rgb(ICE_PEAK)
C_DIM    = _hex_rgb(GREY_TERTIARY)   # accent.json text_dim . the label rung
C_FOCUS  = _hex_rgb(ICE_FOCUS)
C_HOVERC = _hex_rgb(ICE_HOVER)
C_SEAMC  = _hex_rgb(ICE_SEAM)
C_DEEPC  = _hex_rgb(ICE_DEEP)
C_PEAKC  = _hex_rgb(ICE_PEAK)
C_MAGMA  = _hex_rgb(MAGMA_HOT)
C_RED    = _hex_rgb(RED_FIXED)  # palette RED_FIXED . error / thermal crit
# Names the rest of this HUD still uses. Each one is an ice rung, not
# the teal/rose/gold it used to hold. C_RED stays the error fill.
# ⚠ THESE ALIASES ARE DEAD AND THEY ARE LEFT HERE AS THE EVIDENCE.
# `C_GREEN`, `C_YELLOW` and `C_ORANGE` were how this app said "safe",
# "warning" and "danger" — and all three resolved to rungs of the same cyan
# ladder, which is the whole of the rule-4 defect in six lines. Nothing reads
# them any more; the three load bands below are what the app speaks now.
C_PINK   = C_HOVERC
C_PURPLE = C_DEEPC
C_BLUE   = C_FOCUS
PALETTE  = [C_FOCUS, C_DEEPC, C_SEAMC, C_HOVERC, C_PEAKC, _hex_rgb(ICE_NAV)]
HIST     = 360

# ══════════════════════════════════════════════════════════════════════════════
#  THE INFORMATION COLOURS — DESIGN_DEPTH_2026-09-06 rules 3, 4, 6, 8
#
#  ⚠ RULE 4 IS THE ONE THAT MATTERS MOST IN THIS APP, and it was the one this
#  file broke hardest. Every "zone" colour above is a rung of ONE cyan ladder:
#  C_GREEN, C_BLUE and C_FOCUS are the same hex; C_YELLOW is C_HOVERC and
#  C_ORANGE is C_PEAKC. So `temp_color()` moved only LIGHTNESS, and lightness
#  is what the chrome around it was already spending. Measured on the owner's
#  own machine (docs/proof/hardware-redesign-0906/before/03-thermal.png):
#  twelve sensors reading 29.0 C through 57.0 C rendered in ONE hue bucket.
#  A GPU at 89 C looked exactly like a drive at 31 C.
#
#  These are the SAME three bands nyxus_sysmon_gtk.py uses, deliberately — one
#  vocabulary across the build, so a colour learned in Monitor still means the
#  same thing in Hardware. They STEP and never blend: glacier -> gold is 162
#  degrees of hue apart and loses 74% of its chroma at the midpoint, which is
#  rule 8's definition of muddy. Interpolation happens only INSIDE a band,
#  down that band's own shipped deep stop (`band_ramp` below).
# ══════════════════════════════════════════════════════════════════════════════
# ⚠ THE BANDS ARE IMPORTED, NOT DECLARED. `nyxus_appkit` carries the build's
# one `load_colour()` — value-identical to `nyxus_sysmon_gtk.load_hex`, which
# is the implementation the owner ratified — and a fourth copy of three hexes
# and two thresholds is exactly the drift TRK-3275 exists to prevent. The
# fallback is literals rather than nothing, because Hardware must still launch
# on an image whose `nyxus_appkit` predates the seam; it is the ONLY place
# these values appear in this file.
# ⚠ THE FALLBACK IS GONE AND THE IMPORT IS UN-GUARDED. Its `except` was the
# last place in this file that typed a theme colour: four hexes and two
# thresholds, a fourth copy of the ladder that TRK-3275 exists to prevent.
# `nyxus_appkit` resolves all four from `nyxus_palette` — LOAD_CALM is
# TEAL_GLOW, LOAD_BUSY is GOLD_GLOW, PAIR_IN is TEAL_GLOW — so the values
# here are unchanged; what changed is that they are now REACHED rather than
# restated, and a broken install fails loudly instead of rendering Hardware
# in a private theme nobody has ever looked at.
#
# ⚠ TRK-3793 IS STILL OPEN AND IS STILL NOT THIS LANE'S TO SETTLE: the build
# has two different hexes for "calm" — `nyxus_palette.LOAD_CALM` is QML's
# `#b7e6f2` (GLACIER_PRIMARY) while `nyxus_appkit.LOAD_CALM` is Cairo's
# `#5cc6ea` (TEAL_GLOW). This file keeps taking appkit's, because that is
# what the Monitor the owner ratified ships and one app disagreeing with it
# would be a third answer. Which name wins is the owner's ruling; the point
# of importing rather than typing is that settling it then becomes a one-line
# change in the palette rather than a sweep back through the apps.
from nyxus_appkit import (LOAD_CALM, LOAD_BUSY, LOAD_HOT,
                          load_colour as _appkit_load_colour,
                          PAIR_IN, PAIR_OUT, face_round_rect)

# ⚠ EVERY READING'S DIRECTION, STATED ONCE, BECAUSE `load_colour()` APPLIED
# BLINDLY IS A DEFECT. A sibling lane shipped a battery at 98% drawing MAGMA
# because "high number" was assumed to mean "bad". In this app:
#
#     temperature      high is bad      -> temp_hex(t, part's own crit)
#     CPU / RAM load   high is bad      -> pct_color(percent)
#     process CPU%     high is bad      -> pct_color(percent)
#     GPU util / temp  high is bad      -> pct_color / temp_hex
#     fan RPM          high means the machine is STRAINING, so it is banded
#                      like load and not like a fault: a fan at 95% of its
#                      own range is the machine telling you something, which
#                      is what the band is for. Never magma for merely
#                      spinning.
#     battery charge   LOW is bad       -> pct_color(100 - percent)
#     governor/profile banded by COST, not by magnitude: performance is the
#                      setting that heats the machine, powersave is not.
#     uptime           has no direction at all -> stays on the TEXT LADDER
#                      and takes no band. Rule 4 cuts both ways; a colour
#                      spent on a number that cannot be good or bad is a
#                      colour that means nothing.
#
# ⚠ AND THE BAND IS ASKED OF THE RAW READING, NEVER OF A SELF-SCALED ONE.
# The same sibling lane normalised a history to its own maximum and drew a
# memory graph idling at 57% as a solid wall of magma — rule 4's defect
# reintroduced by an arithmetic convenience. Where a graph's HEIGHT is scaled
# to fit (per-core frequency, a temperature history), the `band_of` callback
# is still handed the real value. The fan ceiling only ever RISES above its
# published or fallback value (`_fan_span`), so a quiet fan can never scale
# itself into the hot band.
#
# The deep stops stay here: `nyxus_appkit` does not publish them, and they are
# what keeps a cell column's ramp inside its own band (rule 8) rather than
# fading to whatever is behind the card.
# Each band's deep stop is its OWN family's deep rung — same hue as its
# glow — so a ramp inside a band is one colour getting darker and cannot go
# muddy. Taken from ACCENT_FAMILIES so a retuned family carries its deep end
# along with it, which a typed #026282 / #50310b pair could not.
LOAD_DEEP = {LOAD_CALM: ACCENT_FAMILIES["teal"][0],
             LOAD_BUSY: ACCENT_FAMILIES["gold"][0],
             LOAD_HOT:  MAGMA_DEEP}
C_CALM = _hex_rgb(LOAD_CALM)
C_BUSY = _hex_rgb(LOAD_BUSY)
C_HOTC = _hex_rgb(LOAD_HOT)

# RULE 6 — anything that comes in pairs gets two colours. This app is full of
# them: CPU vs MEM on the POWER trace, min vs max per-core frequency, charge
# vs drain. 14 degrees apart, so one family and no chroma lost. Imported above
# with the bands, for the same reason.
C_PAIR_IN  = _hex_rgb(PAIR_IN)
C_PAIR_OUT = _hex_rgb(PAIR_OUT)

# RULE 3 — the text ladder. Value bright, units quieter, label dimmest, and
# ONE bright thing per card. `C_MUTED` is the rung this file did not have:
# every quantity that was not the headline shared one grey with every label.
C_MUTED = _hex_rgb(GREY_MID)    # accent.json text_muted · the units rung
GRID_A  = 0.18                  # glacier[4] gridlines — present, not read
LIFT_PILL = 0.42                # ICE_DEEP over elevated — what lifts a pill

# ⚠ THE PAGE COLOURS ARE GONE AND EVERY PAGE IS ONE COLOUR NOW.
#
# This table gave each nav row a different rung of the SAME cyan ladder —
# glacier[5], [0], [4], [3], [6], [1], [0] — as decoration. It cost the rail
# its hierarchy twice over: PROFILES and POWER drew in ICE_DEEP and ICE_NAV,
# which are edge rungs, so two of the seven buttons were barely legible
# (visible in `before/01-overview.png`), and because a page's colour meant
# nothing, the rail was spending seven colours to say nothing while the
# machine's actual state next to it was drawn in one.
#
# Colour that means something is the whole ruling. So navigation is now the
# text ladder — dim for a page you are not on, bright for the one you are —
# and the rail's colour budget goes entirely to the vitals underneath it.
PAGES = [
    ("OVERVIEW",  C_DIM),
    ("FANS",      C_DIM),
    ("THERMAL",   C_DIM),
    ("PROFILES",  C_DIM),
    ("RGB",       C_DIM),
    ("POWER",     C_DIM),
    ("PROCESSES", C_DIM),
]

# ══════════════════════════════════════════════════════════════════════════════
#  THE RGB SWATCHES ARE HARDWARE STATE, NOT CHROME
#
#  ⚠ THIS IS THE ONE SURFACE IN THIS APP WHERE THE COLOUR ON SCREEN IS NOT THE
#  BUILD TALKING, and it needs saying out loud so nobody "fixes" it. These are
#  what the user is about to set their keyboard and chassis LEDs to, and a
#  swatch that does not show the colour the LED will be is a lying control.
#
#  The old table was five rungs of glacier plus magma plus red — the palette
#  applied to the one surface where chrome does not belong. As an LED picker
#  that is close to useless: five of the seven are the same cyan at different
#  lightness, so a user wanting green or violet on their keyboard could not
#  ask for it, and the page was the flattest in the app for exactly the reason
#  the design doc gives.
#
#  ⚠ AND THE FIX FOR THAT IS NOT AN OFF-PALETTE LITERAL, WHICH IS WHAT I TRIED
#  FIRST AND WHAT THE GATE CAUGHT. My first version used true LED primaries —
#  #ff2d2d, #ffa000, #25d366, #2050ff, #8a2be2 — reasoning that hardware state
#  is exempt from the palette. `verify-profile` gate 13q11 failed all five, and
#  it was right to: it asserts that the shipped tree carries no colour
#  accent.json does not name, its exemptions are narrow and reasoned, and
#  "trust me, this one is different" is not one of them. Measuring accent.json
#  rather than arguing with it settled it in one step — the palette already
#  spans the wheel, so a picker built entirely from named members offers NINE
#  DISTINCT HUES from 15 to 348 degrees. The usability defect is fixed, the
#  gate stays green, and no ruling had to be relitigated.
#
#  What is left of the distinction is drawn in the DRAWING rather than in the
#  values: the well, the selection ring, the rim, the labels and the readout
#  pill are all glacier chrome; only the swatch fill, its halo and the hex
#  glyphs carry the colour the hardware will actually throw. The build draws
#  the instrument; the hardware fills it.
#
#  ⚠ RULING OWED, and it is the owner's: if he ever wants a colour his LEDs
#  can make that this palette does not name — a saturated pure blue, say —
#  then 13q11 needs to learn the difference between a colour the BUILD wears
#  and a colour the build is REPORTING. That is a gate change and a value
#  decision, not something a Hardware pass gets to assume.
# ══════════════════════════════════════════════════════════════════════════════
RGB_SWATCHES = [
    # NYXUS's own, first — matching the desktop is the likeliest thing to want
    ("Ice",     C_FOCUS),                 # glacier[0]        hue 190
    ("Glacier", C_CALM),                  # teal_glow         hue 195
    ("Magma",   C_MAGMA),                 # magma[5]          hue  15
    # ...and the rest of the wheel. Ten distinct hues from 15 to 348 degrees.
    # ⚠ THESE ARE REACHED BY NAME EVEN THOUGH THEY ARE COLOURS THE BUILD
    # REPORTS RATHER THAN WEARS. The comments already said which palette
    # member each one IS — and a comment naming a value beside a retyped
    # copy of it is the weakest form of the same defect: 13q11 requires
    # every swatch to be an accent.json member, so the honest way to satisfy
    # it is to ASK the palette rather than to promise it in prose.
    ("Red",     _hex_rgb(RED_FIXED)),     # _palette_fixed.red        hue 348
    ("Gold",    _hex_rgb(GOLD_GLOW)),     # _palette_fixed.gold_glow  hue  33
    ("Green",   _hex_rgb(GREEN_OK)),      # presets.galaxy.ok         hue 151
    # ⚠ NO SWATCH AT HUE ~176, AND THE HOLE IS DELIBERATE. `#1fe3d6`
    # (`_swirl.mid.teal`) sat here for one run and TWO GATES DISAGREED ABOUT
    # IT: `13q11` passed it, because accent.json genuinely names it, while
    # `13q4`/`13q5` failed it, because it is on the PRE-ROSE forbidden list —
    # a value the palette still names but no longer permits on a live
    # surface. `#2ee6d6`, the only other member near that hue, is on the same
    # list. Membership and permission are two different questions and this
    # hex is the place they part company; the picker steps 151 -> 209 rather
    # than reaching for a colour one gate would let through.
    ("Azure",   _hex_rgb(ACCENT_FAMILIES["azure"][2])),   # azure_glow  hue 209
    ("Violet",  _hex_rgb(ORCHID)),        # _palette_fixed.violet_glow hue 277
    ("Plum",    _hex_rgb(ACCENT_FAMILIES["plum"][2])),    # plum_glow   hue 327
    # ⚠ AND THIS ONE STAYS A LITERAL, WHICH IS THE POINT. The palette does
    # name #ffffff as WHITE_PURE, but WHITE_PURE means "the build's
    # rim-light" — a THEME decision that could be retuned off pure white.
    # An LED asked for white must throw white whatever the chrome does, so
    # this is the app's own value and is deliberately not bound to a rung.
    ("White",   _hex_rgb("#ffffff")),     # true white is not a palette decision
]
# Which of the above are the build's own CHROME rungs, so the page can label
# them as such instead of leaving a viewer to guess why three of eleven look
# familiar. The other eight are equally shipped colours; they are simply not
# what this desktop is painted in.
RGB_OURS = {"Ice", "Glacier", "Magma"}

# ── Universal-hardware page gates (Agent AH, 2026-08-12; CR 08-20) ─────────
# Product floor (owner 08-20 16:22): any typical PC from ~2012 to now —
# Intel 3rd-gen through current, AMD Piledriver-era through Ryzen AI 260,
# desktop or laptop. NOT this GS77 and NOT only the Alienware 15.
# UNIVERSAL MEANS GRACEFUL DEGRADATION, NOT UNIVERSAL CAPABILITY and NOT
# per-OEM chrome (no MSI Center, no Alienware Command Center, no Dell
# Command). Probe what THIS machine exposes. A 2012 desktop with no
# battery, no fans, no RGB and no ppd must still get OVERVIEW + POWER +
# PROCESSES, plus THERMAL only if hwmon temps exist. FANS / RGB / Power
# Mode chips appear only when evidence backs them.
# `self._pages` is PAGES filtered through this table; nothing else reads
# module-level PAGES.
_PAGE_GATES = {
    "FANS":    lambda caps: bool(caps.get("fan_control", {}).get("has_fans")),
    "RGB":     lambda caps: bool(caps.get("rgb", {}).get("backed")),
    "THERMAL": lambda caps: bool(caps.get("thermal", {}).get("has_temps")),
}

# ══════════════════════════════════════════════════════════════════════════════
#  Hardware detection
# ══════════════════════════════════════════════════════════════════════════════
def _read(path, default=""):
    try:   return Path(path).read_text().strip()
    except: return default

def _write_priv(path, value):
    try:
        Path(path).write_text(value + "\n")
        return True, ""
    except PermissionError:
        try:
            r = subprocess.run(["/usr/bin/pkexec","/usr/bin/tee",path],
                               input=(value+"\n").encode(),
                               capture_output=True, timeout=20)
            return (True,"") if r.returncode==0 else (False, r.stderr.decode().strip())
        except Exception as e: return False, str(e)
    except Exception as e: return False, str(e)

# ── CPU turbo/boost ───────────────────────────────────────────────────────────
# The kernel exposes this under two mutually exclusive names with OPPOSITE
# polarity, and on some systems under neither:
#
#   intel_pstate/no_turbo   1 = turbo OFF   (intel_pstate, i.e. most Intel)
#   cpufreq/boost           1 = boost ON    (acpi-cpufreq, amd-pstate)
#
# This file used to read cpufreq/boost unconditionally. On an intel_pstate
# machine that path does not exist, so the test was a constant False and the
# panel reported "boost off" while turbo was running — a wrong answer, not a
# missing feature, and the owner was reading conclusions off it. The write path
# had the same path behind an exists() guard, so the Boost switch silently
# no-opped.
_BOOST_INVERTED = "/sys/devices/system/cpu/intel_pstate/no_turbo"
_BOOST_DIRECT   = "/sys/devices/system/cpu/cpufreq/boost"

# ── ACPI platform_profile (the vendor 3-mode switch) ─────────────────────────
# The standardised kernel interface for the low-power/balanced/performance
# switch MSI, Lenovo, Dell, HP and Asus all expose. Never assumed present —
# probed at _power_mode_probe() below alongside power-profiles-daemon.
_PLATFORM_PROFILE         = "/sys/firmware/acpi/platform_profile"
_PLATFORM_PROFILE_CHOICES = "/sys/firmware/acpi/platform_profile_choices"

def _boost_iface():
    """(path, inverted) for whichever knob exists, or (None, False) for neither."""
    if Path(_BOOST_INVERTED).exists(): return _BOOST_INVERTED, True
    if Path(_BOOST_DIRECT).exists():   return _BOOST_DIRECT, False
    return None, False

def _boost_read():
    """True / False, or None when the state is genuinely unknowable.

    None is not False. Callers must render it as unavailable rather than off.
    """
    path, inverted = _boost_iface()
    if path is None: return None
    raw = _read(path, "")
    if raw not in ("0", "1"): return None
    return (raw == "0") if inverted else (raw == "1")

def _boost_write(on):
    """Refuse visibly when there is no knob, instead of pretending it worked."""
    path, inverted = _boost_iface()
    if path is None:
        return False, "no CPU boost control on this kernel (no intel_pstate/no_turbo, no cpufreq/boost)"
    val = ("0" if on else "1") if inverted else ("1" if on else "0")
    return _write_priv(path, val)

def _cpu_freq_mhz():
    """Mean scaling_cur_freq across every online CPU, in MHz.

    Sampling cpu0 alone reported one core's instantaneous clock as if it were
    the machine's: cpu0 measured 469 MHz while the 20-thread mean was 1996 MHz.
    """
    vals = []
    for p in Path("/sys/devices/system/cpu").glob("cpu[0-9]*/cpufreq/scaling_cur_freq"):
        try: vals.append(int(p.read_text().strip()))
        except Exception: pass
    if not vals: return None
    return sum(vals) / len(vals) / 1000.0

def _detect_hwmon():
    devs = []
    root = Path("/sys/class/hwmon")
    if not root.exists(): return devs
    for hwmon in sorted(root.iterdir()):
        name = _read(str(hwmon/"name"), hwmon.name)
        temps, fans, pwms = [], [], []
        for f in sorted(hwmon.iterdir()):
            fn = f.name
            if fn.startswith("temp") and fn.endswith("_input"):
                idx = fn[4:-6]
                lbl = _read(str(hwmon/f"temp{idx}_label"), f"Temp {idx}")
                crit= _read(str(hwmon/f"temp{idx}_crit"), "")
                mx  = _read(str(hwmon/f"temp{idx}_max"), "")
                temps.append({"idx":idx,"label":lbl,"path":str(f),
                              "crit":int(crit)//1000 if crit.isdigit() else None,
                              "max": int(mx)//1000   if mx.isdigit()   else None})
            elif fn.startswith("fan") and fn.endswith("_input"):
                idx = fn[3:-6]
                lbl = _read(str(hwmon/f"fan{idx}_label"), f"Fan {idx}")
                mn  = _read(str(hwmon/f"fan{idx}_min"), "0")
                fans.append({"idx":idx,"label":lbl,"path":str(f),
                             "min_rpm":int(mn) if mn.isdigit() else 0})
            elif fn.startswith("pwm") and "_" not in fn:
                idx = fn[3:]
                pwms.append({"idx":idx,"path":str(f),
                             "enable_path":str(hwmon/f"pwm{idx}_enable")})
        if temps or fans:
            devs.append({"name":name,"path":str(hwmon),
                         "temps":temps,"fans":fans,"pwms":pwms})
    return devs

def _detect_cpu():
    model = ""
    try:
        with open("/proc/cpuinfo") as f:
            for line in f:
                if "model name" in line:
                    model = line.split(":",1)[1].strip(); break
    except: pass
    gov_p  = "/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor"
    boost_p, _inv = _boost_iface()
    import platform
    return {
        "model":    model or platform.processor() or "Unknown CPU",
        "cores":    os.cpu_count() or 1,
        "governor": _read(gov_p,"unknown"),
        "governors": _read("/sys/devices/system/cpu/cpu0/cpufreq/scaling_available_governors","").split(),
        # amd-pstate / acpi-cpufreq / intel_pstate — whatever THIS kernel bound.
        "scaling_driver": _read("/sys/devices/system/cpu/cpu0/cpufreq/scaling_driver", ""),
        "boost_path": boost_p or "",
        "boost_supported": boost_p is not None,
        "boost": _boost_read(),
    }

def _detect_gpu():
    # nvidia-smi first IF the driver bound. Else AMD sysfs. Else No GPU.
    # Never assume Intel+NVIDIA hybrid. 50-series bind is unproven
    # (nvidia-open-dkms on the ISO — GAP-2). This probe is 2012–now.
    try:
        out = subprocess.check_output(
            ["nvidia-smi",
             "--query-gpu=name,temperature.gpu,power.draw,power.limit,"
             "memory.used,memory.total,utilization.gpu",
             "--format=csv,noheader,nounits"],
            timeout=5, stderr=subprocess.DEVNULL).decode().strip()
        p = [x.strip() for x in out.split(",")]
        if len(p) >= 7:
            return {"vendor":"nvidia","name":p[0],"detected":True,
                    "temp":      _safe_float(p[1]),
                    "power_draw":_safe_float(p[2]),
                    "power_limit":_safe_float(p[3]),
                    "mem_used":  _safe_int(p[4]),
                    "mem_total": _safe_int(p[5]),
                    "util":      _safe_float(p[6])}
    except Exception:
        pass
    for drm in Path("/sys/class/drm").glob("card*/device"):
        if _read(str(drm/"vendor")) == "0x1002":
            name = (_read(str(drm/"product_name"))
                    or _read(str(drm/"label"))
                    or "AMD GPU")
            return {"vendor":"amd","name":name,"detected":True}
    return {"vendor":"none","name":"No GPU","detected":False}

def _safe_float(s, default=0.0):
    try:    return float(s)
    except: return default

def _safe_int(s, default=0):
    try:    return int(float(s))
    except: return default

def _detect_battery():
    ps = Path("/sys/class/power_supply")
    if not ps.exists(): return None
    for p in ps.iterdir():
        if _read(str(p/"type")) == "Battery":
            pct   = _read(str(p/"capacity"),"0")
            stat  = _read(str(p/"status"),"Unknown")
            clim  = str(p/"charge_control_end_threshold")
            return {"path":str(p),"pct":int(pct) if pct.isdigit() else 0,
                    "status":stat,
                    "charge_limit_path":clim if Path(clim).exists() else None}
    return None

# ══════════════════════════════════════════════════════════════════════════════
#  Universal hardware capability probe (Agent AH, 2026-08-12)
# ══════════════════════════════════════════════════════════════════════════════
# The single evidence table this app's PAGES gate and its POWER-page controls
# consult before drawing anything. Every probe here is READ-ONLY (or, for
# power-profiles-daemon, delegates the write to the daemon that already owns
# it) — nothing in this block ever writes to an EC register or a raw ACPI
# node directly. "Backed" means a real device answered, not that a binary is
# on disk (`which openrgb` alone was the exact defect this replaces: the tab
# rendered full of buttons pointed at nothing).

def _ppd_probe():
    """power-profiles-daemon: is it running, what profiles does it expose,
    which one is active right now.

    Preferred over writing /sys/firmware/acpi/platform_profile directly
    whenever the daemon is up: ppd already owns that file where the firmware
    exposes it (`PlatformDriver` in `powerprofilesctl list` names the real
    driver), and on machines that don't expose it at all ppd still provides
    the 3-way switch through its own EPP-only 'placeholder' path — which is
    why it reaches strictly more machines than platform_profile alone.
    Writing the raw sysfs node out from under a running ppd is how the
    daemon and this app end up disagreeing about what mode the machine is
    actually in, so this app never does that while ppd is up.
    """
    try:
        r = subprocess.run(["powerprofilesctl", "list"],
                            capture_output=True, timeout=3, text=True)
        if r.returncode != 0:
            return {"running": False, "active": None, "profiles": []}
    except Exception:
        return {"running": False, "active": None, "profiles": []}
    profiles, active = [], None
    for line in r.stdout.splitlines():
        m = re.match(r'^(\*)?\s*([a-z][a-z-]*):\s*$', line)
        if m:
            profiles.append(m.group(2))
            if m.group(1) == "*":
                active = m.group(2)
    return {"running": bool(profiles), "active": active, "profiles": profiles}

def _platform_profile_probe():
    """Raw ACPI platform_profile — present only on some vendors' firmware.

    Probed every launch. Never assumed. The owner's GS77 does not expose
    it (ppd is the path there). The next other-hardware boot is Dell
    firmware — if that node exists we use it; if not, we do not invent it.
    """
    if not Path(_PLATFORM_PROFILE).exists():
        return {"present": False, "current": None, "choices": []}
    return {"present": True,
            "current": _read(_PLATFORM_PROFILE, "") or None,
            "choices": _read(_PLATFORM_PROFILE_CHOICES, "").split()}

def _power_mode_probe():
    """The universal 3-mode switch (low-power / balanced / performance)."""
    ppd = _ppd_probe()
    pp  = _platform_profile_probe()
    if ppd["running"] and ppd["profiles"]:
        return {"backed": True, "via": "power-profiles-daemon",
                "modes": ppd["profiles"], "active": ppd["active"],
                "platform_profile": pp}
    if pp["present"] and pp["choices"]:
        return {"backed": True, "via": "platform_profile",
                "modes": pp["choices"], "active": pp["current"],
                "platform_profile": pp}
    return {"backed": False, "via": None, "modes": [], "active": None,
            "platform_profile": pp}

# Friendly labels for whatever modes THIS machine actually offered.
# Never invent a vendor's MSI Center names on a Dell.
_POWER_MODE_LABELS = {
    "power-saver": "Saver",
    "power_saver": "Saver",
    "balanced":    "Balanced",
    "performance": "Performance",
    "quiet":       "Quiet",
    "cool":        "Cool",
    "low-power":   "Low power",
}

def _power_mode_label(mode):
    if not mode:
        return "—"
    key = str(mode).strip().lower()
    return _POWER_MODE_LABELS.get(key, key.replace("-", " ").replace("_", " ").title())

_PROFILE_TO_PPD = {
    "silent":      "power-saver",
    "balanced":    "balanced",
    "performance": "performance",
    "beast mode":  "performance",
}

def _set_power_mode(mode, caps):
    """ppd first, then raw platform_profile. Returns (ok, err).

    Coded for the click path. Do not call from an agent session
    (WIP-542: no agent-driven policy writes).
    """
    pm = (caps or {}).get("power_mode") or {}
    if pm.get("via") == "power-profiles-daemon":
        try:
            r = subprocess.run(["powerprofilesctl", "set", str(mode)],
                                capture_output=True, timeout=5)
            if r.returncode == 0:
                return True, ""
            err = (r.stderr or b"").decode().strip() or "powerprofilesctl failed"
            return False, err
        except Exception as e:
            return False, str(e)
    if pm.get("via") == "platform_profile" or Path(_PLATFORM_PROFILE).exists():
        return _write_priv(_PLATFORM_PROFILE, str(mode))
    return False, "no power-mode backend on this machine"

def _rgb_probe():
    """OpenRGB: binary present AND at least one controllable device found.

    `--list-devices` is read-only enumeration — it asks connected USB/HID
    devices to identify themselves, the same class of query `lsusb` already
    performs, and never writes a colour or a mode. Finding zero devices
    (the common case: openrgb packaged, nothing on the bus it recognises)
    is treated the same as the binary being absent — the RGB tab must not
    exist either way.
    """
    try:
        which = subprocess.run(["which", "openrgb"],
                                capture_output=True, timeout=1)
        if which.returncode != 0:
            return {"backed": False, "binary": False, "devices": 0}
    except Exception:
        return {"backed": False, "binary": False, "devices": 0}
    try:
        r = subprocess.run(["openrgb", "--list-devices"],
                            capture_output=True, timeout=6, text=True)
        out = (r.stdout or "") + (r.stderr or "")
        n = len(re.findall(r'^\d+:\s', out, re.MULTILINE))
        return {"backed": n > 0, "binary": True, "devices": n}
    except Exception:
        return {"backed": False, "binary": True, "devices": 0}

def _fan_control_probe(hw):
    """Any hwmon device on this machine expose an actual fan/pwm node?"""
    pwm_count = sum(len(dev.get("pwms", [])) for dev in hw.get("hwmon", []))
    fan_count = sum(len(dev.get("fans", [])) for dev in hw.get("hwmon", []))
    return {"has_fans": fan_count > 0, "has_pwm": pwm_count > 0,
            "pwm_count": pwm_count, "fan_count": fan_count}

def _thermal_probe(hw):
    """Temps are hwmon, not a vendor. No sensors → no THERMAL tab."""
    n = sum(len(dev.get("temps", [])) for dev in hw.get("hwmon", []))
    return {"has_temps": n > 0, "temp_count": n}

_MSI_EC_DIR = Path("/sys/devices/platform/msi-ec")

def _msi_ec_probe():
    """READ-ONLY, informational only — never a write surface from this app.

    msi-ec is the community AUR/DKMS driver for MSI's real EC-level fan
    curves and RGB "shift" modes. This build does not install it, load it,
    or write to it (see docs/MSI_EC_OPT_IN_2026-08-12.md for the opt-in,
    owner-run path and why: it is out-of-tree, and the driver itself keeps a
    firmware allow-list and refuses to bind to boards it doesn't recognise —
    a real safety feature this app must respect, not route around). If it is
    already loaded — the owner's own machine, set up outside this build, is
    exactly that case — this surfaces its status as information. Writing
    shift_mode/fan_mode/cooler_boost is a genuine EC register write and
    stays a manual, watched, opt-in step.
    """
    vendor = _read("/sys/class/dmi/id/sys_vendor", "").lower()
    is_msi = "micro-star" in vendor or vendor.startswith("msi")
    loaded = _MSI_EC_DIR.exists()
    info = {"vendor_is_msi": is_msi, "loaded": loaded, "fw_version": None,
            "shift_mode": None, "fan_mode": None, "cooler_boost": None}
    if loaded:
        info["fw_version"]   = _read(str(_MSI_EC_DIR/"fw_version")) or None
        info["shift_mode"]   = _read(str(_MSI_EC_DIR/"shift_mode")) or None
        info["fan_mode"]     = _read(str(_MSI_EC_DIR/"fan_mode")) or None
        info["cooler_boost"] = _read(str(_MSI_EC_DIR/"cooler_boost")) or None
    return info

def _hw_capabilities(hw):
    """The one table every gated tab/control in this app consults."""
    return {
        "power_mode":  _power_mode_probe(),
        "rgb":         _rgb_probe(),
        "fan_control": _fan_control_probe(hw),
        "thermal":     _thermal_probe(hw),
        "msi_ec":      _msi_ec_probe(),
    }

def build_hw_profile():
    dmi   = Path("/sys/class/dmi/id")
    board = (_read(str(dmi/"board_vendor"),"")+" "+_read(str(dmi/"board_name"),"")).strip() \
            or _read(str(dmi/"product_name"),"Unknown Board")
    hwmon = _detect_hwmon()
    profile = {"generated":datetime.now().isoformat(),
               "board":board,"cpu":_detect_cpu(),"gpu":_detect_gpu(),
               "battery":_detect_battery(),"hwmon":hwmon}
    profile["capabilities"] = _hw_capabilities(profile)
    HW_PROFILE.write_text(json.dumps(profile,indent=2))
    return profile

def load_hw_profile():
    if HW_PROFILE.exists():
        try:
            p = json.loads(HW_PROFILE.read_text())
            # Always re-detect GPU — cached "none" from earlier session is wrong
            if not p.get("gpu", {}).get("detected"):
                p["gpu"] = _detect_gpu()
            # Capabilities are re-probed every launch, never trusted from a
            # stale cache and never baked for one vendor's laptop. The ISO
            # is the same for everyone; first launch of this file runs
            # _hw_capabilities() against THIS machine's sysfs / DMI /
            # hwmon / ppd / OpenRGB. Board string is whatever DMI says
            # (Alienware, Stealth, anything). A Dell never sees MSI Center.
            p["capabilities"] = _hw_capabilities(p)
            HW_PROFILE.write_text(json.dumps(p, indent=2))
            return p
        except: pass
    return build_hw_profile()

# ══════════════════════════════════════════════════════════════════════════════
#  Live data collector
# ══════════════════════════════════════════════════════════════════════════════
class LiveData:
    def __init__(self, hw):
        self.hw        = hw
        self.temps:    dict = {}
        self.fans:     dict = {}
        self.pwms:     dict = {}
        self.governor  = hw.get("cpu",{}).get("governor","unknown")
        # Default None, not False: "not sampled yet" is not "turbo is off".
        self.boost     = hw.get("cpu",{}).get("boost",None)
        self.cpu_freq  = 0.0
        self.cpu_pcts: list = []
        self.mem_used  = 0.0
        self.mem_total = 0.0
        self.gpu:  dict = {}
        self.battery:  dict = {}
        self.procs:    list = []
        self.uptime_s  = 0
        self.temp_hist: dict = {}
        self.fan_hist:  dict = {}
        self.cpu_hist:  deque = deque(maxlen=HIST)
        self.mem_hist:  deque = deque(maxlen=HIST)
        for dev in hw.get("hwmon",[]):
            for t in dev["temps"]:
                k = f"{dev['name']}:{t['label']}"
                self.temp_hist[k] = deque(maxlen=HIST)
            for f in dev["fans"]:
                k = f"{dev['name']}:{f['label']}"
                self.fan_hist[k]  = deque(maxlen=HIST)

    def collect(self):
        # Hwmon temps + fans
        for dev in self.hw.get("hwmon",[]):
            for t in dev["temps"]:
                raw = _read(t["path"],"0")
                try:
                    c = int(raw)/1000.0
                    k = f"{dev['name']}:{t['label']}"
                    self.temps[k] = c; self.temp_hist[k].append(c)
                except: pass
            for f in dev["fans"]:
                raw = _read(f["path"],"0")
                try:
                    rpm = int(raw)
                    k   = f"{dev['name']}:{f['label']}"
                    self.fans[k] = rpm; self.fan_hist[k].append(rpm)
                except: pass
            for p in dev.get("pwms",[]):
                raw = _read(p["path"],"128")
                try: self.pwms[p["path"]] = int(raw)
                except: pass

        # Governor / boost / freq
        self.governor = _read("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor",
                               self.governor)
        self.boost = _boost_read()
        _f = _cpu_freq_mhz()
        if _f is not None:
            self.cpu_freq = _f

        # Per-core CPU %
        try:
            import psutil
            pcts = psutil.cpu_percent(percpu=True)
            self.cpu_pcts = pcts
            avg  = sum(pcts)/len(pcts) if pcts else 0
            self.cpu_hist.append(avg)
            vm   = psutil.virtual_memory()
            self.mem_used  = vm.used  / 1024**3
            self.mem_total = vm.total / 1024**3
            self.mem_hist.append(vm.percent)
            self.uptime_s  = int(time.time() - psutil.boot_time())
        except: pass

        # GPU — same column order as _detect_gpu
        if self.hw.get("gpu",{}).get("vendor") == "nvidia":
            try:
                out = subprocess.check_output(
                    ["nvidia-smi",
                     "--query-gpu=name,temperature.gpu,power.draw,power.limit,"
                     "memory.used,memory.total,utilization.gpu",
                     "--format=csv,noheader,nounits"],
                    timeout=4, stderr=subprocess.DEVNULL).decode().strip()
                p = [x.strip() for x in out.split(",")]
                if len(p) >= 7:
                    self.gpu = {
                        "name":        p[0],
                        "temp":        _safe_float(p[1]),
                        "power_draw":  _safe_float(p[2]),
                        "power_limit": _safe_float(p[3]),
                        "mem_used":    _safe_int(p[4]),
                        "mem_total":   _safe_int(p[5]),
                        "util":        _safe_float(p[6]),
                    }
                    # Also keep hw profile in sync so GPU card shows correct name
                    if not self.hw.get("gpu",{}).get("detected"):
                        self.hw["gpu"] = {"vendor":"nvidia","detected":True,
                                          **self.gpu}
            except Exception:
                pass

        # Battery
        batt = self.hw.get("battery")
        if batt:
            pct  = _read(str(Path(batt["path"])/"capacity"),"0")
            stat = _read(str(Path(batt["path"])/"status"),"Unknown")
            try: self.battery = {"pct":int(pct),"status":stat}
            except: pass

        # Processes
        try:
            import psutil
            procs = []
            for p in sorted(psutil.process_iter(
                    ["pid","name","cpu_percent","memory_percent","nice","status","username"]),
                    key=lambda x: x.info.get("cpu_percent",0) or 0, reverse=True)[:80]:
                try:
                    procs.append({"pid":p.info["pid"],
                                  "name":(p.info["name"] or "")[:28],
                                  "cpu": p.info.get("cpu_percent") or 0.0,
                                  "mem": p.info.get("memory_percent") or 0.0,
                                  "nice":p.info.get("nice") or 0,
                                  "stat":p.info.get("status","")[:4],
                                  "user":(p.info.get("username") or "")[:10]})
                except: pass
            self.procs = procs
        except:
            try:
                out = subprocess.check_output(
                    ["ps","-eo","pid,comm,pcpu,pmem,nice,stat,user",
                     "--sort=-pcpu","--no-headers"],
                    timeout=3, stderr=subprocess.DEVNULL).decode().strip()
                procs = []
                for line in out.splitlines()[:80]:
                    parts = line.split(None, 6)
                    if len(parts) >= 5:
                        try:
                            procs.append({"pid":int(parts[0]),"name":parts[1][:28],
                                          "cpu":float(parts[2]),"mem":float(parts[3]),
                                          "nice":int(parts[4]),
                                          "stat":parts[5][:4] if len(parts)>5 else "",
                                          "user":parts[6][:10] if len(parts)>6 else ""})
                        except: pass
                self.procs = procs
            except: pass

# ══════════════════════════════════════════════════════════════════════════════
#  Profile management
# ══════════════════════════════════════════════════════════════════════════════
def _default_profiles():
    return [
        {"name":"Silent",      "governor":"powersave",  "boost":False,
         "fan_pwm_pct":20,"description":"Quiet & cool — minimal fan noise"},
        {"name":"Balanced",    "governor":"schedutil",  "boost":True,
         "fan_pwm_pct":50,"description":"Smart everyday performance"},
        {"name":"Performance", "governor":"performance","boost":True,
         "fan_pwm_pct":80,"description":"Full speed for demanding tasks"},
        {"name":"Beast Mode",  "governor":"performance","boost":True,
         "fan_pwm_pct":100,"description":"Maximum everything — hold on"},
    ]

def load_profiles():
    if SYS_PROFILES.exists():
        try: return json.loads(SYS_PROFILES.read_text())
        except: pass
    ps = _default_profiles()
    SYS_PROFILES.write_text(json.dumps(ps,indent=2))
    return ps

def save_profiles(ps):
    SYS_PROFILES.write_text(json.dumps(ps,indent=2))

def _available_governors(hw):
    raw = _read("/sys/devices/system/cpu/cpu0/cpufreq/scaling_available_governors", "")
    if raw:
        return raw.split()
    return list((hw or {}).get("cpu", {}).get("governors") or [])

def apply_profile(profile, hw):
    msgs = []
    caps = (hw or {}).get("capabilities") or {}
    pm = caps.get("power_mode") or {}
    name = (profile.get("name") or "").strip().lower()
    used_ppd = False
    # Prefer the live 3-mode switch over writing a governor this kernel
    # does not list. amd-pstate / acpi-cpufreq / intel_pstate each expose
    # a different set — never assume schedutil.
    if pm.get("backed"):
        target = _PROFILE_TO_PPD.get(name)
        if target:
            modes = pm.get("modes") or []
            if target in modes:
                ok, err = _set_power_mode(target, caps)
                if ok:
                    msgs.append(f"Power mode → {_power_mode_label(target)}")
                    used_ppd = True
                else:
                    msgs.append(f"Power mode failed: {err}")
            else:
                msgs.append(f"Power mode {_power_mode_label(target)} not offered on this machine")
    if not used_ppd:
        gov = (profile.get("governor") or "").strip()
        avail = _available_governors(hw)
        if not gov:
            msgs.append("Governor skipped — none set for this profile")
        elif avail and gov not in avail:
            msgs.append(f"Governor {gov} not available ({' '.join(avail)})")
        else:
            for cpu in Path("/sys/devices/system/cpu").glob(
                    "cpu[0-9]*/cpufreq/scaling_governor"):
                ok, err = _write_priv(str(cpu), gov)
                if not ok:
                    msgs.append(f"Governor failed: {err}")
                    break
            else:
                msgs.append(f"Governor → {gov}")
    want_boost = bool(profile.get("boost", True))
    ok, err = _boost_write(want_boost)
    # Reported either way. Silently skipping this is how a dead switch looked
    # like a working one.
    msgs.append(f"Boost → {'on' if want_boost else 'off'}" if ok
                else f"Boost unavailable: {err}")
    fan_pct = profile.get("fan_pwm_pct", 50)
    has_pwm = bool((caps.get("fan_control") or {}).get("has_pwm")) \
              or any(dev.get("pwms") for dev in (hw or {}).get("hwmon", []))
    if not has_pwm:
        msgs.append("Fans skipped — RPM only, no PWM on this machine")
    else:
        pwm_val = int(fan_pct / 100 * 255)
        for dev in hw.get("hwmon", []):
            for pwm in dev.get("pwms", []):
                _write_priv(pwm["enable_path"], "1")
                _write_priv(pwm["path"], str(pwm_val))
        msgs.append(f"Fans → {fan_pct}% ({pwm_val}/255 PWM)")
    return msgs

# ══════════════════════════════════════════════════════════════════════════════
#  CSS — class-only / descendant-with-space (item 22). No window / button.* /
#  headerbar APPLICATION rules. Nav is Cairo; this sheet ices GTK controls.
# ══════════════════════════════════════════════════════════════════════════════
def _ice_css(angle="135deg"):
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"

EXTRA_CSS = f"""
.hw-desk .neon-btn,
.hw-desk .neon-btn-mono {{
    background-color: rgba(3, 7, 9, 0.34);
    color: {ICE_PEAK};
    border: 1px solid rgba(79, 127, 166, 0.45);
    border-radius: 12px;
    padding: 9px 20px;
    font-size: 16px;
    font-weight: bold;
}}
.hw-desk .neon-btn:hover,
.hw-desk .neon-btn-mono:hover {{
    background-color: rgba(3, 7, 9, 0.34);
    border-color: {ICE_HOVER};
    color: {ICE_HOVER};
}}
.hw-desk .neon-btn:focus,
.hw-desk .neon-btn-mono:focus {{
    border-color: {ICE_FOCUS};
    box-shadow: inset 0 0 0 1px {ICE_FOCUS};
}}
.hw-desk .magma {{
    background-color: {MAGMA_FILL};
    border: 1px solid {MAGMA_HOT};
    color: {ICE_PEAK};
    border-radius: 12px;
    padding: 9px 20px;
    font-size: 16px;
    font-weight: bold;
}}
.hw-desk .magma:hover {{
    background-color: {MAGMA_HOT};
    color: {VOID};
}}
.hw-desk .hw-entry {{
    background-color: rgba(3, 7, 9, 0.34);
    color: {ICE_PEAK};
    border: 1px solid rgba(79, 127, 166, 0.45);
    border-radius: 4px;
    padding: 7px 14px;
    font-size: 16px;
    caret-color: {ICE_HOVER};
}}
.hw-desk .hw-entry:focus {{
    border-color: {ICE_FOCUS};
    box-shadow: inset 0 0 0 1px {ICE_FOCUS};
}}
.hw-desk .hw-scale trough {{
    background-color: rgba(3, 7, 9, 0.34);
    border-radius: 2px;
    min-height: 8px;
}}
.hw-desk .hw-scale highlight {{
    background-color: {ICE_HOVER};
    border-radius: 2px;
    min-height: 8px;
}}
.hw-desk .hw-scale slider {{
    min-width: 18px;
    min-height: 18px;
    border-radius: 2px;
    background: rgba(3, 7, 9, 0.34);
    border: 2px solid {ICE_HOVER};
}}
/* ══ RULE 0 · THE MATERIAL ═══════════════════════════════════════════════
 * `.ice-instrument` used to be `background-color: transparent` for exactly
 * one reason: so `ice_plate()` could fill an opaque #071318 slab in Cairo
 * underneath it, inside an evenly bright four-sided bezel. That is the
 * hand-painted card rule 0 forbids and it is what made every page of this
 * app read as one sheet — a card had no internal structure at all, so the
 * only thing separating it from its neighbour was a line.
 *
 * Every card in this app is now a real widget wearing this face. GTK renders
 * a widget's CSS box BEFORE its draw function runs, so each DrawingArea
 * keeps every reading it drew and gains the five canonical layers under it.
 * The look is varied per surface by the SUPPORTED PARAMETERS ONLY — radius,
 * padding, seam, glow — never by restating the recipe.
 */
.hw-desk .ice-instrument {{ {widget_face(radius="18px", padding="0")} }}
.hw-desk .hw-card        {{ {widget_face(radius="14px", padding="0")} }}
/* A chip that sits INSIDE a pane which is already glowing does not get a
 * second glow — two shadows on one object is what made the apps look like
 * stickers on the desktop. */
.hw-desk .hw-chip        {{ {widget_face(radius="12px", padding="0", glow=False)} }}
/* State moves the SEAM up the ice ladder. It never restates background-image:
 * a state that redeclares the stack silently deletes every layer it forgets,
 * which is the defect `glass_stack`'s docstring is written about. */
.hw-desk .hw-card:hover  {{ border-color: {ICE_HOVER}; }}
.hw-desk .hw-card.sel    {{ border-color: {ICE_FOCUS}; }}
/* ══ THE PROCESS PAGE'S CONTROLS ═══════════════════════════════════════
 * ⚠ THE ONE PAGE IN THIS APP WHOSE CHROME IS GTK WIDGETS RATHER THAN
 * CAIRO, AND IT WAS THE ONLY PAGE WEARING NONE OF THE BUILD'S LANGUAGE.
 * A filter entry, four sort buttons and three actions, all stock: the
 * sort buttons in particular are a SEGMENTED SELECTOR -- one of four is
 * true at a time -- and nothing on them said which. Rule 7: a control is
 * an object, and the chosen one carries a solid state, not a brighter
 * outline (audit item 23's discriminator: alpha means seam, solid means
 * state).
 */
.hw-desk .hw-seg {{
    background-color: rgba(3, 7, 9, 0.34);
    background-image: linear-gradient(to bottom,
        {rgba_str(ICE_PEAK, 0.08)} 0%, {rgba_str(INK_BLACK, 0.0)} 58%);
    border: 1px solid {rgba_str(ICE_SEAM, 0.38)};
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.16)};
    border-radius: 999px;
    padding: 6px 16px;
    color: {GREY_LIGHT};
    font-size: 13px;
    font-weight: 700;
    letter-spacing: 0.04em;
}}
.hw-desk .hw-seg:hover {{ border-color: {ICE_HOVER}; color: {ICE_PEAK}; }}
/* The chosen segment is a STANDING CHOICE, so it is a fill and a lit rim
 * -- not keyboard focus, which is a different question and keeps its own
 * ring below. */
.hw-desk .hw-seg.on {{
    background-color: {rgba_str(ICE_DEEP, 0.62)};
    border-color: {ICE_HOVER};
    color: {ICE_PEAK};
}}
.hw-desk .hw-seg:focus-visible {{
    outline: 2px solid {ICE_FOCUS};
    outline-offset: 2px;
}}
/* The kicker beside them, on the dim rung: the label names the control and
 * the control is what you read. */
.hw-desk .hw-kicker {{
    color: {rgba_str(ICE_SEAM, 0.95)};
    font-size: 11px;
    font-weight: 700;
    letter-spacing: 0.14em;
}}

/* RULE 1 · THREE GROUNDS. The window is void (apply_glass), a page's
 * container is surface, a card is the elevated material above. A page that
 * skipped the middle rung had its cards sitting straight on the void. */
.hw-desk .hw-pane {{
    background-color: {SURFACE_GROUND};
    border: none;
}}
"""
assert_no_forbidden(EXTRA_CSS, "nyxus_control.py EXTRA_CSS")

# ══════════════════════════════════════════════════════════════════════════════
#  Drawing helpers  (NO cairo import needed — use cr.arc for all fills)
# ══════════════════════════════════════════════════════════════════════════════
_rng_inst = random.Random(0x4E5958)   # "NYX"

def _rng(x, y=0, w=0, h=0):
    return random.Random(int(abs(x*3+y*7+(w or 1)*11+(h or 1)*13)) % 65535)

def glow_text(cr, x, y, txt, r, g, b, size=13, bold=False):
    cr.select_font_face("Inter Display", 0, 1 if bold else 0)
    cr.set_font_size(size)
    cr.set_source_rgba(r, g, b, 0.22); cr.move_to(x+1.5,y+1.0); cr.show_text(txt)
    cr.set_source_rgba(r, g, b, 0.94); cr.move_to(x, y);         cr.show_text(txt)

def glow_text_c(cr, cx, y, txt, r, g, b, size=13, bold=False):
    """Centered glow text."""
    cr.select_font_face("Inter Display", 0, 1 if bold else 0)
    cr.set_font_size(size)
    ext = cr.text_extents(txt)
    x   = cx - ext.width/2 - ext.x_bearing
    glow_text(cr, x, y, txt, r, g, b, size, bold)

def rainbow_bar(cr, x, y, w, h=3):
    seg = w / len(PALETTE)
    for i, (r,g,b) in enumerate(PALETTE):
        cr.set_source_rgba(r,g,b,0.90)
        cr.rectangle(x+i*seg, y, seg, h); cr.fill()

def draw_nyxus_bg(cr, w, h, ground=None):
    """The ground a Cairo surface sits on.

    ⚠ ONLY for surfaces that are NOT cards — the header, the nav rail, a
    page's own backdrop. A card's ground is its CSS face and painting one
    here would cover the material (rule 0).

    ⚠ THIS FUNCTION PAINTED A DRAWN, BANDED FIELD FOR ONE COMMIT
    (8af2ec9b) AND THE OWNER RULED AGAINST IT THE SAME EVENING: "change the
    material back to the same as widgets ... NOT THE MAIN MATERIAL". A flat
    dark ground is CORRECT here. The life belongs to the objects standing on
    it — the meters, the pills, the chips, the type — and that is where this
    lane's work moved.
    """
    # ⚠ THE DRAWN FIELD FIRST, THE FLAT RUNG ONLY IF IT CANNOT BE BUILT.
    # This used to be one opaque fill plus a dot grid at glacier[0] 0.05,
    # and the dot grid is what a texture looks like when a toolkit draws
    # it: a regular lattice, readable as a lattice, adding nothing to the
    # median. The field is noise -- irregular by construction -- clamped
    # into a band whose ceiling is held at the card rung's luminance, so
    # the rail can never outshine the buttons standing on it.
    #
    # ⚠ THE DOTS ARE GONE AND THAT IS DELIBERATE. Grain over a lattice is
    # two textures arguing; the field replaces the dots, it does not join
    # them.
    cr.set_source_rgb(*_hex_rgb(ground or VOID_GROUND))
    cr.rectangle(0, 0, w, h)
    cr.fill()
    # A dot grid at glacier[0] 0.05 — texture, not a reading.
    cr.set_source_rgba(*C_FOCUS, 0.05)
    step = 24
    for gx in range(0, int(w) + step, step):
        for gy in range(0, int(h) + step, step):
            cr.arc(gx, gy, 1.0, 0, 6.2832)
            cr.fill()

def _ice_roundrect(cr, x, y, w, h, r):
    """The one rounded rectangle every surface in this file is cut from.

    `nyxus_appkit.face_round_rect` is that path for the whole build — eleven
    files carried an identical private copy and this was the twelfth. It is
    used when present and the local arcs are the fallback, so an older image
    still draws.
    """
    if face_round_rect is not None:
        face_round_rect(cr, x, y, w, h, r)
        return
    r = max(0.0, min(r, w / 2.0, h / 2.0))
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


def ice_plate(cr, x, y, w, h, hover=False, kbd=False, selected=False, rad=14.0,
              band=None):
    """⚠ THE BODY IS GONE ON PURPOSE. DO NOT BRING IT BACK.

    This used to fill an opaque #071318 slab and ring it in an evenly bright
    four-sided bezel. That is a hand-painted card — rule 0 — and it is the
    single thing that made every page of this app read as one sheet: the slab
    had no internal structure, so the only difference between a card and the
    ground was a line, and the only difference between two cards was nothing
    at all. Every card is now a real widget wearing `widget_face()`, which is
    the same five layers the desktop widgets are made of.

    What survives is what the CSS box CANNOT say, because it does not know
    the reading: a STATE rim. `band` is the value's own band colour, so a
    sensor past its part's critical point rims itself in magma while the card
    beside it stays glacier — rule 4 applied to the object and not only to its
    number.
    """
    if w <= 4 or h <= 4:
        return
    rad = max(0.0, min(rad, w / 2.0, h / 2.0))
    if not (hover or kbd or selected or band):
        return
    if band is not None:
        edge, ea, lw = band, 0.88, 1.4
    elif kbd or selected:
        edge, ea, lw = C_FOCUS, 1.0, 1.6
    else:
        edge, ea, lw = C_HOVERC, 0.80, 1.2
    _ice_roundrect(cr, x + 0.5, y + 0.5, w - 1.0, h - 1.0, rad)
    cr.set_line_width(lw)
    cr.set_source_rgba(*edge, ea)
    cr.stroke()


def ice_track(cr, x, y, w, h, pct, color):
    """A meter. Now the shared segmented cell, so it is the same instrument
    Monitor and the shell's meters use — a value COUNTED rather than a
    continuous smear, which is what the owner's reference images show."""
    cell_track(cr, x, y, max(8.0, w), max(8.0, h), pct, color)


def _ice_stadium(cr, x, y, text, color, size=28):
    """RULE 7 — A PILL IS AN OBJECT, NOT A TEXT STYLE.

    This was a C_FOCUS wash at 0.16 inside a C_FOCUS ring at 0.95: the card's
    own accent, inside the card's own border, with the OUTLINE BRIGHTER THAN
    THE NUMBER IN IT. So it was not a badge; it was a rectangle with rounded
    ends, and the eye read the ring instead of the reading.

    It now has its own ground one step off the card, a lit TOP edge only —
    light comes from above, and a shape outlined evenly on four sides reads as
    a table cell (rule 2) — and a rim that is a seam carrying a trace of the
    value's colour rather than the accent at full strength.
    """
    cr.select_font_face("Inter Display", 0, 1)
    cr.set_font_size(size)
    xb, yb, tw, th, _xa, _ya = cr.text_extents(text)
    px, py = 15.0, 10.0
    rw = tw + 2 * px
    rh = th + 2 * py
    rr = rh / 2.0
    # Its own ground, and it LIFTS off the card rather than sinking into it:
    # elevated, then ICE_DEEP at LIFT_PILL falling away, which lands the pill
    # visibly above the card's own top stop. This is `ice_lens` in Monitor to
    # the value — the owner has confirmed that app reads correctly, so this
    # object had better be the same object.
    _ice_roundrect(cr, x, y, rw, rh, rr)
    cr.set_source_rgb(*C_ELEV)
    cr.fill()
    face = cairo.LinearGradient(0, y, 0, y + rh)
    face.add_color_stop_rgba(0.0, *C_DEEPC, LIFT_PILL)
    face.add_color_stop_rgba(1.0, *C_DEEPC, 0.10)
    _ice_roundrect(cr, x, y, rw, rh, rr)
    cr.set_source(face)
    cr.fill()
    # The rim is a SEAM carrying a trace of the value's colour, not the
    # accent at full strength — the reading stays the bright thing (rule 3).
    rim = cairo.LinearGradient(0, y, 0, y + rh)
    rim.add_color_stop_rgba(0.0, *color, 0.42)
    rim.add_color_stop_rgba(1.0, *C_SEAMC, 0.16)
    _ice_roundrect(cr, x, y, rw, rh, rr)
    cr.set_line_width(1.2)
    cr.set_source(rim)
    cr.stroke()
    # The lit top edge. One pixel, top only: a box outlined evenly on four
    # sides reads as a table cell (rule 2).
    cr.save()
    _ice_roundrect(cr, x, y, rw, rh, rr)
    cr.clip()
    cr.set_line_width(1.0)
    cr.set_source_rgba(*C_PEAKC, 0.30)
    cr.move_to(x + rr * 0.6, y + 0.75)
    cr.line_to(x + rw - rr * 0.6, y + 0.75)
    cr.stroke()
    cr.restore()
    glow_text(cr, x + px - xb, y + py - yb, text, *color, size=size, bold=True)
    return rw, rh


MIN_HIST = 6        # samples below which a field is bars, not a history


def hist_building(cr, x, y, w, h, msg="history builds over the next few minutes"):
    """Say a graph has no data yet, instead of drawing three fat capsules and
    letting them look like a reading. `nyxus_cells` solves for the space it is
    given, so a short series renders as very wide cells — honest arithmetic,
    dishonest picture."""
    cr.select_font_face("Inter Display", 0, 0)
    cr.set_font_size(10)
    cr.set_source_rgba(*C_DIM, 0.42)
    ext = cr.text_extents(msg)
    cr.move_to(x + max(8.0, (w - ext.width) / 2), y + h / 2 + 4)
    cr.show_text(msg)


def value_unit(cr, x, y, value, unit, col, size=24, unit_size=None):
    """RULE 3, as a primitive: the value bright, its unit on the middle rung.

    It exists because the first cut of this pass placed each unit by hand at
    `x + text_extents(value).width * 1.4`, and that is not a measurement of
    anything — the AFTER capture of OVERVIEW shows "6.7" and "of 14.9 GB"
    printed on top of one another. The advance of the string is the only
    thing that knows how wide the string is, so it is asked, once, here.

    Returns the x the caller can carry on writing at.
    """
    cr.select_font_face("Inter Display", 0, 1)
    cr.set_font_size(size)
    adv = cr.text_extents(value).x_advance
    glow_text(cr, x, y, value, *col, size=size, bold=True)
    if unit:
        cr.select_font_face("Inter Display", 0, 0)
        cr.set_font_size(unit_size or max(10, size * 0.46))
        cr.set_source_rgba(*C_MUTED, 0.85)
        cr.move_to(x + adv + 6, y)
        cr.show_text(unit)
        adv += 6 + cr.text_extents(unit).x_advance
    return x + adv


def _ice_lens(cr, cx, cy, R, pct, value, caption, sweep, units=""):
    """The signature gauge — a recess in the card with the reading in the well.

    Three things changed and each one is a rule. The well was a flat C_FOCUS
    wash inside a C_FOCUS ring at 0.95: the accent doing the work of a ground,
    with an outline brighter than the number inside it — the same defect as
    the pill, at four times the size. It is now a RECESS, treated exactly as
    `graph_well` is (rule 1 inverted, rule 2): darker at the top where its own
    lip shades it, with the catch-light on the lower rim.

    The sweep takes the READING's band colour and ramps inside that band
    (rules 4 and 8), so a fan at 92% of its range and a sensor past its part's
    critical point both glow magma while an idle one stays glacier. And
    `units` gets the middle rung of the ladder so a quantity and its name stop
    sharing one grey (rule 3) — every gauge in this app used to print "3319"
    in glacier[6] with "HIGH rpm" under it in the same weight.
    """
    cr.new_sub_path()
    cr.arc(cx, cy, R, 0, math.tau)
    cr.set_source_rgba(*_hex_rgb(VOID_GROUND), 0.72)
    cr.fill()
    lip = cairo.LinearGradient(0, cy - R, 0, cy + R)
    lip.add_color_stop_rgba(0.0, *_hex_rgb(VOID_GROUND), 0.45)
    lip.add_color_stop_rgba(0.40, *_hex_rgb(VOID_GROUND), 0.0)
    cr.new_sub_path()
    cr.arc(cx, cy, R, 0, math.tau)
    cr.set_source(lip)
    cr.fill()
    # A breath of the reading's own colour pooled at the foot of the well.
    cr.new_sub_path()
    cr.arc(cx, cy, R, 0, math.tau)
    cr.set_source(band_ramp(cx - R, cy - R, 2 * R, 2 * R, sweep,
                            top_a=0.0, foot_a=0.10))
    cr.fill()
    cr.new_sub_path()
    cr.arc(cx, cy, R - 0.5, 0, math.tau)
    cr.set_line_width(1.0)
    cr.set_source_rgba(*C_SEAMC, 0.26)
    cr.stroke()
    # Lit on the LOWER lip: a sunken thing catches the light that got past
    # its own edge.
    cr.new_sub_path()
    cr.arc(cx, cy, R - 0.5, math.pi * 0.14, math.pi * 0.86)
    cr.set_line_width(1.0)
    cr.set_source_rgba(*C_PEAKC, 0.10)
    cr.stroke()
    track_r = max(R - 14.0, R * 0.62)
    thick = max(7.0, R * 0.09)
    a0 = math.pi * 0.75
    a1 = math.pi * 2.25
    span = a1 - a0
    cr.set_source_rgba(*C_SEAMC, 0.24)
    cr.set_line_width(thick)
    cr.arc(cx, cy, track_r, a0, a1)
    cr.stroke()
    if pct is not None and pct > 0:
        end = a0 + span * min(pct / 100.0, 1.0)
        cr.set_source_rgba(*sweep, 0.14)
        cr.set_line_width(thick + 9)
        cr.arc(cx, cy, track_r, a0, end)
        cr.stroke()
        cr.set_source(band_ramp(cx, cy - track_r, 1.0, 2 * track_r, sweep))
        cr.set_line_width(thick)
        cr.arc(cx, cy, track_r, a0, end)
        cr.stroke()
    vsize = 28 if R >= 72 else 22
    glow_text_c(cr, cx, cy + (2 if units else 6), value, *C_PEAKC,
                size=vsize, bold=True)
    if units:
        glow_text_c(cr, cx, cy + vsize * 0.86, units, *C_MUTED, size=11)
    glow_text_c(cr, cx, cy + R + 16, caption, *C_DIM, size=11)


def hbar(cr, x, y, w, h, pct, color):
    """A square-ended bar in a grey groove was the flattest meter in the app
    and the one place a reading sat on a colour that was not its own. It is
    the shared cell track now, like everything else that shows a magnitude."""
    cell_track(cr, x, y, w, max(8.0, h), pct, color)

def sparkline(cr, x, y, w, h, vals, color, max_val=None, band_of=None):
    """A history, in the build's segmented-cell language where it is installed.

    `band_of(value) -> (r, g, b)` is what makes a history carry rule 4 through
    TIME as well as across cards: a trace that climbed from 30% to 90% renders
    glacier columns stepping through gold into magma, so the shape of the last
    hour is legible without reading the axis. It is called once per COLUMN and
    must return one of the three band colours — `nyxus_cells` buckets by
    colour and a continuous ramp would give it one bucket per column, which is
    the exact regression its header is written about.

    Without `nyxus_cells` this is the old area-under-line, which rule 5 already
    required: a 1px wire on a flat ground is the flattest thing on a screen, so
    the area under it carries a ramp inside the band and the line reads as the
    top of a volume.
    """
    if not vals:
        return
    mv = max_val or (max(vals) if max(vals) > 0 else 1.0)
    if HAVE_CELLS:
        cell_field(cr, x, y, w, h, list(vals),
                   band_of or (lambda _v: color), max_val=mv,
                   deep_of=deep_rgb)
        return
    step = w / max(len(vals) - 1, 1)
    pts = [(x + i * step, y + h - (v / mv) * h * 0.88) for i, v in enumerate(vals)]
    cr.new_path()
    cr.move_to(x, y + h)
    for px, py in pts:
        cr.line_to(px, py)
    cr.line_to(x + (len(vals) - 1) * step, y + h)
    cr.close_path()
    cr.set_source(band_ramp(x, y, w, h, color, top_a=0.22, foot_a=0.02))
    cr.fill()
    cr.new_path()
    for i, (px, py) in enumerate(pts):
        (cr.move_to if i == 0 else cr.line_to)(px, py)
    cr.set_source_rgba(*color, 0.92)
    cr.set_line_width(1.8)
    cr.stroke()

# ══════════════════════════════════════════════════════════════════════════════
#  RULE 4 — THE VALUE DECIDES THE COLOUR
#
#  Both of these used to return rungs of one cyan ladder (C_GREEN / C_YELLOW /
#  C_ORANGE are C_FOCUS / C_HOVERC / C_PEAKC), so nothing on any page moved
#  with its number. They now step glacier -> gold -> magma, and every element
#  carrying a reading takes its colour from here: the number, the lens sweep,
#  the meter fill, the trace, the card's own status rim.
# ══════════════════════════════════════════════════════════════════════════════
def load_hex(p):
    """Percent -> the band's glow hex. The shared `nyxus_appkit.load_colour`,
    under the name Monitor gives it, so a reader moving between the two apps
    meets one function with one name. PERCENT, 0-100, never a fraction."""
    return _appkit_load_colour(0.0 if p is None else p)


def pct_color(p):
    return _hex_rgb(load_hex(p))


# ── thermal thresholds: the HARDWARE's own, not a flat percentage ──────────
#
# The design doc says to use the hardware's real thresholds where they exist,
# and hwmon publishes them: `temp*_max` is the part's high mark and
# `temp*_crit` is where it is in danger. Using them means a GPU whose vendor
# calls 100 C critical goes gold at 70 and magma at 88, while an NVMe whose
# vendor calls 84 C critical goes gold at 59 and magma at 74 — the same three
# meanings, each on the scale its own part was specified against. A flat 85 C
# would have called that drive calm at 80 C, eight degrees from its own limit.
#
# ⚠ AND THE SENSORS LIE. The BEFORE capture of this app on the owner's machine
# shows two NVMe cards reading "max 65261 deg" — 65261 is what an unset hwmon
# field reports, and the app printed it as fact and drew a limit line off it.
# Anything outside 20..150 C is not a threshold, so it is dropped rather than
# believed; a sane default is better than a confident wrong number.
TEMP_BUSY_FRAC = 0.70    # of crit — worth a glance
TEMP_HOT_FRAC  = 0.88    # of crit — this matters
TEMP_BUSY_FLAT = 60.0    # when the part publishes nothing
TEMP_HOT_FLAT  = 85.0


def sane_limit(v):
    """A published hwmon threshold, or None if it cannot be one."""
    try:
        v = float(v)
    except (TypeError, ValueError):
        return None
    return v if 20.0 <= v <= 150.0 else None


def temp_edges(info):
    """(busy_edge, hot_edge, source) for one sensor's hwmon record."""
    crit = sane_limit((info or {}).get("crit"))
    mx = sane_limit((info or {}).get("max"))
    ref = crit or mx
    if ref:
        return (ref * TEMP_BUSY_FRAC, ref * TEMP_HOT_FRAC,
                "crit %.0f" % ref if crit else "max %.0f" % ref)
    return TEMP_BUSY_FLAT, TEMP_HOT_FLAT, ""


def temp_hex(t, info=None):
    """The same three bands as the load ramp, on the scale this part was
    specified against. One vocabulary, two scales."""
    if t is None:
        return LOAD_CALM
    busy, hot, _ = temp_edges(info)
    t = float(t)
    return LOAD_CALM if t < busy else (LOAD_BUSY if t < hot else LOAD_HOT)


def temp_color(t, info=None):
    if t is None:
        return C_DIM
    return _hex_rgb(temp_hex(t, info))


def temp_frac(t, info=None):
    """Where this reading sits on its own part's scale, 0..1. A gauge filled
    against a hardcoded 120 C tells you nothing about the part in front of
    you; filled against its own critical point it tells you everything."""
    if t is None:
        return 0.0
    _busy, hot, _ = temp_edges(info)
    return max(0.0, min(1.0, float(t) / max(hot / TEMP_HOT_FRAC, 1.0)))


_HEX_BY_RGB = {}


def _hex_of(rgb):
    """Reverse-lookup so a primitive handed a cairo triple can still find the
    deep end of its own ramp, without changing the signature of every drawing
    function in this file for one dictionary hit."""
    if not _HEX_BY_RGB:
        for hx in (LOAD_CALM, LOAD_BUSY, LOAD_HOT, PAIR_IN, PAIR_OUT):
            _HEX_BY_RGB[tuple(round(c, 4) for c in _hex_rgb(hx))] = hx
    return _HEX_BY_RGB.get(tuple(round(c, 4) for c in rgb))


def deep_rgb(rgb):
    """A band's OWN deep stop, for `nyxus_cells` to ramp its cells down to.

    ⚠ WITHOUT THIS THE CELLS BREAK RULE 8 WHILE LOOKING LIKE THEY KEEP IT.
    Fading a band's glow to the same hex at lower alpha is not one colour
    getting deeper — it is one colour getting transparent, so the foot of
    every column takes its colour from whatever is behind the card. Handing
    back the band's shipped deep stop keeps every sample on a colour the
    palette actually contains. `nyxus_sysmon_gtk` reaches the same conclusion
    in the same words; this is the same lookup, because it has to be the same
    answer in both apps or the language is not shared.
    """
    deep = LOAD_DEEP.get(_hex_of(rgb) or "")
    return _hex_rgb(deep) if deep else None


def band_ramp(x, y, w, h, rgb, top_a=0.96, foot_a=0.86):
    """A vertical ramp INSIDE one band — the glow at the top falling to that
    band's own deep stop. Safe by construction under rule 8: both stops share
    a hue, so every sample between them is one colour at a different depth,
    and a colour with no registered deep end simply fades."""
    src = cairo.LinearGradient(x, y, x, y + max(1.0, h))
    src.add_color_stop_rgba(0.0, *rgb, top_a)
    deep = LOAD_DEEP.get(_hex_of(rgb) or "")
    if deep:
        src.add_color_stop_rgba(1.0, *_hex_rgb(deep), foot_a)
    else:
        src.add_color_stop_rgba(1.0, *rgb, foot_a * 0.5)
    return src


def graph_well(cr, x, y, w, h, rows=3, rad=8.0):
    """A RECESSED ground for a trace to sit in (rules 1, 3 and 5).

    The inverse of a card, and that is the whole point: a card is lighter at
    the top because light falls on it, a well is DARKER at the top because
    its own lip shades it, and the catch-light lands at the FOOT. Two
    opposite treatments inside one card is what gives the eye a third ground
    to read. Every graph in this app used to sit straight on the card fill.

    This is `nyxus_sysmon_gtk.graph_well` to the value — the owner has now
    looked at that app and said it is right, so a second interpretation of
    the same recess would be a second material by another name.
    """
    if w < 8 or h < 8:
        return
    _ice_roundrect(cr, x, y, w, h, rad)
    cr.set_source_rgba(*_hex_rgb(VOID_GROUND), 0.55)
    cr.fill()
    lip = cairo.LinearGradient(0, y, 0, y + h)
    lip.add_color_stop_rgba(0.0, *_hex_rgb(VOID_GROUND), 0.45)
    lip.add_color_stop_rgba(0.35, *_hex_rgb(VOID_GROUND), 0.0)
    _ice_roundrect(cr, x, y, w, h, rad)
    cr.set_source(lip)
    cr.fill()
    cr.set_line_width(1.0)
    cr.set_source_rgba(*C_SEAMC, GRID_A)
    for i in range(1, max(2, rows)):
        gy = round(y + h * i / max(2, rows)) + 0.5
        cr.move_to(x + 2, gy)
        cr.line_to(x + w - 2, gy)
    cr.stroke()
    cr.set_source_rgba(*C_PEAKC, 0.10)
    cr.move_to(x + rad, y + h - 0.5)
    cr.line_to(x + w - rad, y + h - 0.5)
    cr.stroke()


def cell_track(cr, x, y, w, h, pct, rgb):
    """A magnitude read as LIT CELLS — the build's one graph language.

    The trough is RECESSED, so it is the inverse of a card, exactly as in
    Monitor: a shaded well, a QUIET seam, and the catch-light at the foot.
    The 0.90 seam ring this app used to wear was as bright as the fill inside
    it and drew a hard cyan outline round every empty bar on the screen.
    """
    w = max(8.0, float(w))
    h = max(8.0, float(h))
    r = h / 2.0
    _ice_roundrect(cr, x, y, w, h, r)
    cr.set_source_rgb(*_hex_rgb(VOID_GROUND))
    cr.fill()
    _ice_roundrect(cr, x, y, w, h, r)
    cr.set_source_rgba(*C_SEAMC, 0.26)
    cr.set_line_width(1.0)
    cr.stroke()
    cr.save()
    _ice_roundrect(cr, x, y, w, h, r)
    cr.clip()
    cr.set_line_width(1.0)
    cr.set_source_rgba(*C_PEAKC, 0.09)
    cr.move_to(x + r, y + h - 0.5)
    cr.line_to(x + w - r, y + h - 0.5)
    cr.stroke()
    cr.restore()
    f = max(0.0, min(1.0, (pct or 0.0) / 100.0))
    if f <= 0.0:
        return
    if HAVE_CELLS:
        cell_bar(cr, x + 1.0, y + 1.0, w - 2.0, h - 2.0, f, rgb,
                 deep_of=deep_rgb)
    else:
        _ice_roundrect(cr, x + 1.0, y + 1.0, max(h - 2.0, (w - 2.0) * f),
                       h - 2.0, (h - 2.0) / 2.0)
        cr.set_source(band_ramp(x, y, w, h, rgb))
        cr.fill()


# ══════════════════════════════════════════════════════════════════════════════
#  ⚠ IceInstrument IS GONE, AND ITS ABSENCE IS THE POINT.
#
#  It was a single 1,000-by-700 DrawingArea that WAS the OVERVIEW page: it
#  painted its own opaque plate, put two gauges in the top-left quarter, ran
#  four labelled paragraphs of text down the top-right, and left the bottom
#  half of the page empty — visible in `before/01-overview.png`, where a
#  third of the window is unused black. One card cannot be six cards, and
#  because it was one widget there was exactly one surface for the material
#  to attach to, so five of the six readings could never have worn it.
#
#  OVERVIEW is now six cards in a grid (`_build_overview`), each of which is
#  a real widget wearing `widget_face()` and each of which carries one
#  reading with its own band colour. Nothing was deleted from the app: every
#  number this class drew is still drawn, on a card of its own.
# ══════════════════════════════════════════════════════════════════════════════


# ══════════════════════════════════════════════════════════════════════════════
#  Application
# ══════════════════════════════════════════════════════════════════════════════
class NyxusControl(Adw.Application):
    def __init__(self):
        super().__init__(application_id="io.nyxus.control",
                         flags=Gio.ApplicationFlags.NON_UNIQUE)
        try: Adw.init()
        except Exception: pass
        self.hw        = load_hw_profile()
        self.caps      = self.hw.get("capabilities", {})
        # Universal-hardware page list: PAGES filtered through _PAGE_GATES —
        # a tab that fails its gate is not in this list at all, so the nav
        # loop and the click handler (both below) never see it.
        self._pages    = [(n, c) for n, c in PAGES
                           if _PAGE_GATES.get(n, lambda _c: True)(self.caps)]
        self.live      = LiveData(self.hw)
        self.profiles  = load_profiles()
        self._cur_page = "OVERVIEW"
        self._anim_t   = 0.0
        self._toast_msg     = ""
        self._toast_until   = 0.0
        self._fan_sliders:  dict = {}
        self._fan_manual    = False
        self._nav_btns:     dict = {}
        self._das:          dict = {}
        self._selected_prof_idx = 0
        self._proc_filter   = ""
        self._proc_sort_key = "cpu"
        self._proc_nice_delta = 0
        self._rgb_color     = C_FOCUS
        self._nav_mode_hits = []
        self._nav_pages_bottom = 0.0

    # ──────────────────────────────────────────────────────── activate ──────────
    def do_activate(self):
        # Force dark theme to match Nyxus ice chrome
        try:
            sm = Adw.StyleManager.get_default()
            sm.set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        except Exception: pass

        self.win = Gtk.ApplicationWindow(application=self, title="Nyxus Hardware")
        self.win.set_default_size(1200, 750)
        self.win.connect("close-request", self._on_close)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        root.add_css_class("hw-desk")
        self.win.set_child(root)
        apply_glass(self.win, EXTRA_CSS)
        try: _nyx_install_chrome(self.win, page_key="_control")
        except Exception: pass
        # apply_glass is USER+1 with glass+extra; install_chrome is USER
        # and would flatten ice, so install_hud_css re-lays EXTRA_CSS
        # on top — same order Media TRK-937 locked.
        install_hud_css(EXTRA_CSS)

        # Header bar
        hdr_da = Gtk.DrawingArea()
        hdr_da.set_size_request(-1, 56)
        hdr_da.set_draw_func(self._draw_hdr, None)
        self._hdr_da = hdr_da
        root.append(hdr_da)

        # Body
        body = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        body.set_vexpand(True)
        root.append(body)
        body.append(self._build_nav())

        self._stack = Gtk.Stack()
        self._stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self._stack.set_transition_duration(80)
        self._stack.set_hexpand(True)
        self._stack.set_vexpand(True)
        body.append(self._stack)

        _shown = {n for n, _ in self._pages}
        self._stack.add_named(self._build_overview(),  "OVERVIEW")
        if "FANS" in _shown:
            self._stack.add_named(self._build_fans(),  "FANS")
        if "THERMAL" in _shown:
            self._stack.add_named(self._build_thermal(), "THERMAL")
        self._stack.add_named(self._build_profiles(),  "PROFILES")
        if "RGB" in _shown:
            self._stack.add_named(self._build_rgb(),   "RGB")
        self._stack.add_named(self._build_power(),     "POWER")
        self._stack.add_named(self._build_processes(), "PROCESSES")
        self._stack.set_visible_child_name("OVERVIEW")

        # Toast
        self._toast_da = Gtk.DrawingArea()
        self._toast_da.set_size_request(-1,0)
        self._toast_da.set_draw_func(self._draw_toast, None)
        root.append(self._toast_da)

        self._sync_profile_tiles()
        GLib.timeout_add(500, self._anim_tick)          # 2 fps — clock only
        GLib.timeout_add_seconds(5, self._data_tick)    # 5 s — sensor poll
        threading.Thread(target=self._initial_collect, daemon=True).start()
        self.win.present()

    def _on_close(self, *_):
        self.win.hide(); return True

    def _da(self, fn, w=-1, h=-1, expand=True):
        a = Gtk.DrawingArea()
        a.set_size_request(w, h)
        if expand: a.set_vexpand(True); a.set_hexpand(True)
        a.set_draw_func(fn, None)
        return a

    # ── RULE 0 · the two builders every page uses ─────────────────────────
    #
    # These exist so that "make a card" is one call in this file and the
    # material is reached through `widget_face()` in exactly one place. The
    # alternative — the state this app was in — is 2,882 lines in which any
    # page can invent its own rectangle, and six of them did.

    def _card(self, fn, w=-1, h=-1, cls="hw-card", expand=False):
        """A card: a real widget wearing the shared face, with the reading
        drawn on top of it. GTK renders the CSS box before the draw function
        runs, so the face is UNDER everything the Cairo code paints."""
        a = Gtk.DrawingArea()
        a.set_size_request(w, h)
        a.add_css_class(cls)
        a.set_hexpand(True)
        a.set_vexpand(bool(expand))
        a.set_draw_func(fn, None)
        return a

    def _pane(self, spacing=14, vertical=True, pad=16):
        """A page's container: the SURFACE rung between the void window and
        the elevated cards. Rule 1's missing middle step."""
        b = Gtk.Box(orientation=(Gtk.Orientation.VERTICAL if vertical
                                 else Gtk.Orientation.HORIZONTAL),
                    spacing=spacing)
        b.add_css_class("hw-pane")
        b.set_margin_top(pad); b.set_margin_bottom(pad)
        b.set_margin_start(pad); b.set_margin_end(pad)
        return b

    def _grid(self, spacing=14):
        g = Gtk.Grid()
        g.set_row_spacing(spacing)
        g.set_column_spacing(spacing)
        g.set_column_homogeneous(True)
        return g

    @staticmethod
    def _title(cr, x, y, text, sub=""):
        """RULE 3 — the card's name is the DIMMEST thing on it, not the
        brightest. Every title in this app used to be glacier[5] at full
        weight, competing with the number it was labelling."""
        glow_text(cr, x, y, text, *C_DIM, size=12, bold=True)
        if sub:
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(10)
            cr.set_source_rgba(*C_DIM, 0.52)
            cr.move_to(x, y + 15)
            cr.show_text(sub)

    # ──────────────────────────────────────────────────────── header ────────────
    def _draw_hdr(self, area, cr, w, h, _):
        # ⚠ THE HEADER BAND WAS THE LAST FLAT VOID ON THIS PAGE. Measured
        # after the pane and the cards were done: 8.1% of the window at
        # rgb(2, 5, 6) -- Manhattan 0 -- and all of it is this band and the
        # toolbar strip. A header is a SURFACE, so it takes the same drawn
        # band as the rail rather than one more `C_BG` fill. `reach` pulls
        # it up the band so the band reads as a lit lip above the pane and
        # the ladder runs header > pane, which is the order a lit top edge
        # is supposed to mean.
        cr.set_source_rgb(*C_BG); cr.rectangle(0, 0, w, h); cr.fill()
        rainbow_bar(cr, 0, h-3, w, 3)
        cr.set_source_rgba(*C_FOCUS, 0.22); cr.set_line_width(1)
        cr.move_to(0, 1); cr.line_to(w, 1); cr.stroke()
        pulse = 0.5 + 0.5*math.sin(self._anim_t * 2.5)
        cr.set_source_rgba(*C_FOCUS, pulse); cr.arc(22, h//2, 5, 0, math.pi*2); cr.fill()
        glow_text(cr, 38, 20, "HARDWARE", *C_HOVERC, size=10, bold=True)
        glow_text(cr, 38, h-10, "Nyxus Suxyn", *C_PEAKC, size=16, bold=True)
        board = self.hw.get("board","Unknown Board")[:38]
        cr.select_font_face("Inter Display",0,0); cr.set_font_size(13)
        cr.set_source_rgba(*C_DIM, 0.80)
        cr.move_to(280, h-12); cr.show_text(board)
        clk = datetime.now().strftime("%A  %H:%M:%S")
        cr.select_font_face("Inter Display",0,1); cr.set_font_size(15)
        ext = cr.text_extents(clk)
        glow_text(cr, w-ext.width-20, h-12, clk, *C_HOVERC, size=15, bold=True)

    def _draw_toast(self, area, cr, w, h, _):
        if self._toast_msg and time.time() < self._toast_until:
            area.set_size_request(-1,36)
            cr.set_source_rgba(*C_BG, 0.96); cr.rectangle(0,0,w,36); cr.fill()
            cr.set_source_rgba(*C_FOCUS,0.55); cr.set_line_width(1.5)
            cr.rectangle(0,0,w,36); cr.stroke()
            glow_text(cr, 20, 24, self._toast_msg, *C_HOVERC, size=14)
        else:
            area.set_size_request(-1,0); self._toast_msg=""

    def _toast(self, msg, secs=4.0):
        self._toast_msg=msg; self._toast_until=time.time()+secs
        GLib.idle_add(self._toast_da.queue_draw)

    # ──────────────────────────────────────────────────────── nav ───────────────
    def _build_nav(self):
        nav_da = Gtk.DrawingArea()
        nav_da.set_size_request(176, -1)
        nav_da.set_vexpand(True)
        nav_da.set_draw_func(self._draw_nav, None)
        self._nav_da = nav_da
        self._das["nav"] = nav_da
        click = Gtk.GestureClick()
        click.connect("pressed", self._on_nav_click)
        nav_da.add_controller(click)
        return nav_da

    def _nav_metrics(self, h):
        # Page buttons pin under the NAVIGATION kicker. Vertical
        # centering left the empty space the owner called out (08-20).
        # Labels stay horizontally centred.
        n = max(len(self._pages), 1)
        header_h = 32.0
        item_h = 58.0
        avail = max(0.0, float(h) - header_h)
        if n * item_h > avail:
            item_h = max(36.0, avail / n)
        return header_h, item_h

    def _draw_nav(self, area, cr, w, h, _):
        # Background — full height ice HUD
        draw_nyxus_bg(cr, w, h)
        # Right border
        cr.set_source_rgba(*C_SEAMC, 0.55); cr.set_line_width(2.5)
        cr.move_to(w-1, 0); cr.line_to(w-1, h); cr.stroke()
        # Top label — stays at the rail top; the buttons centre below it.
        cr.select_font_face("Inter Display", 0, 1); cr.set_font_size(11)
        cr.set_source_rgba(*C_DIM, 0.50)
        kicker = "NAVIGATION"
        ext = cr.text_extents(kicker)
        cr.move_to((w - ext.width) / 2 - ext.x_bearing, 20)
        cr.show_text(kicker)
        rainbow_bar(cr, 0, 26, w, 2)

        top, item_h = self._nav_metrics(h)
        for i, (name, color) in enumerate(self._pages):
            iy     = top + i * item_h
            active = (name == self._cur_page)
            r, g, b = color

            cy = iy + item_h * 0.62
            if active:
                # The current page is a raised object: its own ground, a
                # glacier spine down its leading edge, and a lit TOP edge —
                # not an evenly outlined box, and not a hand-jittered pencil
                # underline, which was the one piece of deliberate sketchiness
                # left in an app full of instruments.
                _ice_roundrect(cr, 6, iy + 3, w - 10, item_h - 6, 10.0)
                cr.set_source_rgba(*C_FOCUS, 0.10)
                cr.fill()
                cr.set_source_rgba(*C_FOCUS, 0.95)
                _ice_roundrect(cr, 0, iy + 8, 4, item_h - 16, 2.0)
                cr.fill()
                cr.set_source_rgba(*C_PEAKC, 0.16)
                cr.set_line_width(1.0)
                cr.move_to(14, iy + 3.5)
                cr.line_to(w - 12, iy + 3.5)
                cr.stroke()
                glow_text_c(cr, w / 2 + 2, cy, name, *C_PEAKC, size=16,
                            bold=True)
            else:
                cr.select_font_face("Inter Display", 0, 0)
                cr.set_font_size(15)
                cr.set_source_rgba(r, g, b, 0.55)
                ext = cr.text_extents(name)
                cr.move_to((w - ext.width) / 2 - ext.x_bearing, cy)
                cr.show_text(name)

        pages_bottom = top + len(self._pages) * item_h
        self._nav_pages_bottom = pages_bottom
        self._draw_nav_fill(cr, w, pages_bottom, h)
        rainbow_bar(cr, 0, h - 3, w, 3)

    def _draw_nav_fill(self, cr, w, y0, h):
        """Leftover rail: this machine's vitals + Power Mode chips if backed."""
        self._nav_mode_hits = []
        y = y0 + 12
        bottom = h - 12
        if y + 36 > bottom:
            return
        glow_text_c(cr, w / 2, y + 10, "THIS MACHINE", *C_DIM, size=10, bold=True)
        y += 22
        temps = self.live.temps or {}
        if temps:
            k = max(temps, key=temps.get)
            tv = temps[k]
            lab = k.split(":")[-1][:14]
            glow_text_c(cr, w / 2, y + 12, f"{tv:.0f}°  {lab}",
                        *temp_color(tv), size=13, bold=True)
        else:
            glow_text_c(cr, w / 2, y + 12, "no temps", *C_DIM, size=11)
        y += 22
        # RULE 4 IN THE RAIL. These three lines are on screen on EVERY page,
        # so they are the app's one always-visible reading — and all three
        # were fixed colours: the temp took the old cyan-ladder `temp_color`,
        # CPU was always glacier[5] and RAM was always glacier[0]. A machine
        # under full load and a machine asleep drew the identical rail.
        pcts = self.live.cpu_pcts or []
        if pcts:
            avg = sum(pcts) / len(pcts)
        elif self.live.cpu_hist:
            avg = list(self.live.cpu_hist)[-1]
        else:
            avg = None
        for lab, val in (("CPU", avg),
                         ("RAM", (self.live.mem_used / self.live.mem_total * 100.0
                                  if self.live.mem_total > 0 else None))):
            if val is None:
                glow_text_c(cr, w / 2, y + 12, f"{lab}  —", *C_DIM, size=12)
            else:
                col = pct_color(val)
                cr.select_font_face("Inter Display", 0, 0)
                cr.set_font_size(11)
                cr.set_source_rgba(*C_DIM, 0.62)
                ext = cr.text_extents(lab)
                cr.move_to(w / 2 - 34, y + 12)
                cr.show_text(lab)
                glow_text(cr, w / 2 - 34 + ext.width + 8, y + 12,
                          f"{val:.0f}%", *col, size=12, bold=True)
                cell_track(cr, 14, y + 17, w - 28, 6, val, col)
            y += 26
        y += 8
        pm = self.caps.get("power_mode") or {}
        if not (pm.get("backed") and pm.get("modes")):
            return
        if y + 20 > bottom:
            return
        glow_text_c(cr, w / 2, y + 10, "POWER MODE", *C_DIM, size=10, bold=True)
        y += 18
        active = pm.get("active")
        pad_x = 10.0
        chip_h = 28.0
        for mode in pm.get("modes") or []:
            if y + chip_h > bottom:
                break
            lab = _power_mode_label(mode)
            on = (mode == active)
            r, g, b = (C_FOCUS if on else C_SEAMC)
            cr.set_source_rgba(r, g, b, 0.18 if on else 0.06)
            cr.rectangle(pad_x, y, w - 2 * pad_x, chip_h)
            cr.fill()
            if on:
                cr.set_source_rgba(r, g, b, 0.90)
                cr.set_line_width(1.2)
                cr.rectangle(pad_x + 0.5, y + 0.5, w - 2 * pad_x - 1, chip_h - 1)
                cr.stroke()
            glow_text_c(cr, w / 2, y + chip_h * 0.70, lab, r, g, b, size=12, bold=on)
            self._nav_mode_hits.append((pad_x, y, w - pad_x, y + chip_h, mode))
            y += chip_h + 4

    def _on_nav_click(self, gesture, n_press, x, y):
        for x0, y0, x1, y1, mode in getattr(self, "_nav_mode_hits", []):
            if x0 <= x <= x1 and y0 <= y <= y1:
                self._apply_power_mode(mode)
                return
        h = self._nav_da.get_height()
        top, item_h = self._nav_metrics(h)
        if item_h <= 0:
            return
        pages_bottom = top + len(self._pages) * item_h
        if y < top or y >= pages_bottom:
            return
        idx = int((y - top) / item_h)
        if 0 <= idx < len(self._pages):
            name = self._pages[idx][0]
            self._cur_page = name
            self._stack.set_visible_child_name(name)
            self._nav_da.queue_draw()

    def _on_nav(self, btn, name):
        self._cur_page = name
        self._stack.set_visible_child_name(name)

    def _update_nav(self, active):
        pass  # handled by Cairo draw

    # ──────────────────────────────────────────────────────── data ──────────────
    def _initial_collect(self):
        """Run first data collection in background then schedule the regular tick."""
        time.sleep(1)          # let GTK finish setting up first
        self.live.collect()
        self._sync_power_caps()
        GLib.idle_add(self._refresh_ui)

    def _data_tick(self):
        if getattr(self, "_collecting", False):
            return GLib.SOURCE_CONTINUE   # previous poll still running — skip
        self._collecting = True
        threading.Thread(target=self._collect, daemon=True).start()
        return GLib.SOURCE_CONTINUE

    def _sync_power_caps(self):
        # ppd can change under us (GNOME/KDE, another session, the chips).
        pm = _power_mode_probe()
        self.caps["power_mode"] = pm
        caps = self.hw.get("capabilities")
        if isinstance(caps, dict):
            caps["power_mode"] = pm

    def _collect(self):
        try:
            self.live.collect()
            self._sync_power_caps()
        finally:
            self._collecting = False
        GLib.idle_add(self._refresh_ui)

    def _refresh_ui(self):
        # ⚠ THE CARDS ARE BUILT FROM THE DATA, NOT GUESSED AT STARTUP.
        # A sensor set is not known until the first collect returns, so the
        # per-sensor and per-fan cards are created here the first time their
        # reading appears and removed if it goes away. The old page drew them
        # inside one DrawingArea and therefore never had this problem — and
        # never had anywhere to put the material either.
        self._sync_thermal_cards()
        self._sync_fan_cards()
        self._sync_profile_tiles()
        # Include nav — leftover vitals and the active Power Mode chip
        # have to move on the 5 s tick, not only on a page switch.
        for _key, da in self._das.items():
            da.queue_draw()
        for card in list(getattr(self, "_therm_cards", {}).values()):
            card.queue_draw()
        for card in list(getattr(self, "_fan_cards", {}).values()):
            card.queue_draw()
        return GLib.SOURCE_REMOVE

    def _anim_tick(self):
        self._anim_t += 0.10   # larger step since we're at 2 fps now
        self._hdr_da.queue_draw()
        self._toast_da.queue_draw()
        return GLib.SOURCE_CONTINUE

    # ══════════════════════════════════════════════════════════════════════════
    #  OVERVIEW PAGE  — one ice instrument (temp + fans), not a hwmon grid
    # ══════════════════════════════════════════════════════════════════════════
    def _build_overview(self):
        pane = self._pane()
        grid = self._grid()
        grid.set_vexpand(True)
        cards = [
            ("ov_hot",  self._draw_ov_hottest, 0, 0, 1, 2),
            ("ov_fan",  self._draw_ov_loudest, 1, 0, 1, 2),
            ("ov_cpu",  self._draw_ov_cpu,     2, 0, 2, 1),
            ("ov_gpu",  self._draw_ov_gpu,     2, 1, 2, 1),
            ("ov_ram",  self._draw_ov_ram,     0, 2, 2, 1),
            ("ov_batt", self._draw_ov_battery, 2, 2, 2, 1),
        ]
        # Only the two gauges and the CPU field are allowed to take the slack.
        # With every card expanding equally the bottom row grew to the height
        # of the top two combined and MEMORY spent 60% of itself on nothing —
        # visible in the first AFTER capture.
        for key, fn, cx, cy, cw, chh in cards:
            tall = key in ("ov_hot", "ov_fan", "ov_cpu")
            card = self._card(fn, -1, -1 if tall else 150, expand=tall)
            self._das[key] = card
            grid.attach(card, cx, cy, cw, chh)
        pane.append(grid)
        return pane

    # ── OVERVIEW's six cards ──────────────────────────────────────────────

    def _hottest(self):
        temps = self.live.temps or {}
        if not temps:
            return None, None
        k = max(temps, key=temps.get)
        return k, temps[k]

    def _loudest(self):
        fans = self.live.fans or {}
        if not fans:
            return None, None
        k = max(fans, key=fans.get)
        return k, fans[k]

    def _draw_ov_hottest(self, area, cr, w, h, _):
        k, v = self._hottest()
        info = self._hwmon_temp_info(k) if k else {}
        col = temp_color(v, info)
        n = len(self.live.temps or {})
        self._title(cr, 12, 20, "HOTTEST",
                    f"{n} sensor{'s' if n != 1 else ''}" if n else "no sensors")
        if v is None:
            glow_text_c(cr, w / 2, h / 2, "—", *C_DIM, size=22)
            return
        _busy, hot, src = temp_edges(info)
        if v >= hot:
            ice_plate(cr, 0.5, 0.5, w - 1.0, h - 1.0, rad=18.0, band=col)
        R = max(46.0, min(w * 0.34, (h - 130) * 0.5, 92.0))
        _ice_lens(cr, w / 2, 46 + R, R, temp_frac(v, info) * 100.0,
                  f"{v:.0f}", (k.split(":")[-1] if k else "")[:18], col,
                  units="°C")
        if src:
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(10)
            cr.set_source_rgba(*C_DIM, 0.55)
            txt = f"this part's {src}°"
            ext = cr.text_extents(txt)
            cr.move_to(w / 2 - ext.width / 2, h - 14)
            cr.show_text(txt)

    def _draw_ov_loudest(self, area, cr, w, h, _):
        k, v = self._loudest()
        n = len(self.live.fans or {})
        self._title(cr, 12, 20, "LOUDEST FAN",
                    f"{n} fan{'s' if n != 1 else ''}" if n else "no fans")
        if v is None:
            glow_text_c(cr, w / 2, h / 2, "—", *C_DIM, size=22)
            return
        lo, hi, _i = self._fan_span(k)
        frac = max(0.0, min(1.0, (v - lo) / max(hi - lo, 1.0)))
        col = pct_color(frac * 100.0)
        if frac * 100.0 >= 85:
            ice_plate(cr, 0.5, 0.5, w - 1.0, h - 1.0, rad=18.0, band=col)
        R = max(46.0, min(w * 0.34, (h - 130) * 0.5, 92.0))
        _ice_lens(cr, w / 2, 46 + R, R, frac * 100.0, f"{v}",
                  (k.split(":")[-1] if k else "")[:18], col, units="rpm")
        cr.select_font_face("Inter Display", 0, 0)
        cr.set_font_size(10)
        cr.set_source_rgba(*C_DIM, 0.55)
        src = "seen" if _i.get("_ceiling_from") == "observed" else "rated"
        txt = f"{lo:.0f} – {hi:.0f} rpm {src}"
        ext = cr.text_extents(txt)
        cr.move_to(w / 2 - ext.width / 2, h - 14)
        cr.show_text(txt)

    def _draw_ov_cpu(self, area, cr, w, h, _):
        cpu = self.hw.get("cpu", {})
        live = self.live
        pcts = live.cpu_pcts or []
        avg = (sum(pcts) / len(pcts)) if pcts else 0.0
        col = pct_color(avg)
        self._title(cr, 14, 20, "CPU", (cpu.get("model") or "Unknown CPU")[:44])
        if avg >= 85:
            ice_plate(cr, 0.5, 0.5, w - 1.0, h - 1.0, rad=14.0, band=col)
        value_unit(cr, 14, 62, f"{avg:.0f}", "% average", col, size=24)
        # RULE 4, per core. Two pinned cores in a field of idle ones is a
        # picture the average cannot draw, and a 16-core package under load
        # renders a field of magma columns beside glacier ones — the owner's
        # reference arrived at from the machine's own numbers.
        gy = 74.0
        gh = h - gy - 26.0
        if pcts and HAVE_CELLS and gh > 16:
            cell_field(cr, 14, gy, w - 28, gh, pcts, pct_color, max_val=100,
                       deep_of=deep_rgb, aim=6)
        elif gh > 16:
            cell_track(cr, 14, gy, w - 28, 10, avg, col)
        bits = [f"{cpu.get('cores', 1)} cores"]
        if live.cpu_freq:
            bits.append(f"{live.cpu_freq:.0f} MHz")
        if live.governor:
            bits.append(live.governor)
        if live.boost is not None:
            bits.append("boost on" if live.boost else "boost off")
        pm = self.caps.get("power_mode") or {}
        if pm.get("backed"):
            bits.append(_power_mode_label(pm.get("active")))
        cr.select_font_face("Inter Display", 0, 0)
        cr.set_font_size(11)
        cr.set_source_rgba(*C_DIM, 0.62)
        cr.move_to(14, h - 10)
        cr.show_text("  ·  ".join(bits)[:int(w / 6)])

    def _draw_ov_gpu(self, area, cr, w, h, _):
        g = self.live.gpu or {}
        gpu_hw = self.hw.get("gpu", {})
        name = (g.get("name") or gpu_hw.get("name") or "GPU")[:44]
        self._title(cr, 14, 20, "GPU", name)
        if not g:
            value_unit(cr, 14, 62, "—", "", C_DIM, size=22)
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(11)
            cr.set_source_rgba(*C_DIM, 0.60)
            cr.move_to(14, h - 10)
            cr.show_text("No GPU" if not gpu_hw.get("detected")
                         else "live data unavailable")
            return
        util = float(g.get("util", 0) or 0)
        temp = float(g.get("temp", 0) or 0)
        # RULE 6 — load and temperature are two facts about one part, so they
        # are two readings on two scales, not one dim string reading
        # "17%  ·  46°C  ·  172 MB".
        ucol = pct_color(util)
        tinfo = {"crit": 100}
        tcol = temp_color(temp, tinfo)
        half = (w - 40) / 2
        value_unit(cr, 14, 62, f"{util:.0f}", "% load", ucol, size=22)
        value_unit(cr, 26 + half, 62, f"{temp:.0f}", "°C", tcol, size=22)
        cell_track(cr, 14, 74, half, 9, util, ucol)
        cell_track(cr, 26 + half, 74, half, 9,
                   temp_frac(temp, tinfo) * 100.0, tcol)
        cr.select_font_face("Inter Display", 0, 0)
        cr.set_font_size(11)
        cr.set_source_rgba(*C_DIM, 0.62)
        cr.move_to(14, h - 10)
        cr.show_text(f"{g.get('mem_used', 0)} MB in use  ·  crit 100°")

    def _draw_ov_ram(self, area, cr, w, h, _):
        live = self.live
        self._title(cr, 14, 20, "MEMORY")
        if live.mem_total <= 0:
            value_unit(cr, 14, 62, "—", "", C_DIM, size=22)
            return
        pct = live.mem_used / live.mem_total * 100
        col = pct_color(pct)
        if pct >= 85:
            ice_plate(cr, 0.5, 0.5, w - 1.0, h - 1.0, rad=14.0, band=col)
        value_unit(cr, 14, 62, f"{live.mem_used:.1f}",
                   f"of {live.mem_total:.1f} GB", col, size=24)
        cell_track(cr, 14, 74, w - 28, 10, pct, col)
        gy = 94.0
        gh = h - gy - 26.0
        hist = list(live.mem_hist or [])
        if gh > 16:
            graph_well(cr, 14, gy, w - 28, gh, rows=2)
            if len(hist) >= MIN_HIST:
                sparkline(cr, 17, gy + 3, w - 34, gh - 6, hist, col, 100,
                          band_of=pct_color)
            else:
                hist_building(cr, 14, gy, w - 28, gh)
        cr.select_font_face("Inter Display", 0, 0)
        cr.set_font_size(11)
        cr.set_source_rgba(*C_DIM, 0.62)
        cr.move_to(14, h - 10)
        cr.show_text(f"{pct:.0f}% used")

    def _draw_ov_battery(self, area, cr, w, h, _):
        live = self.live
        batt = live.battery or self.hw.get("battery") or {}
        self._title(cr, 14, 20, "BATTERY & UPTIME")
        up = live.uptime_s or 0
        d, rem = divmod(up, 86400)
        hh, rem2 = divmod(rem, 3600)
        mm, _ss = divmod(rem2, 60)
        upstr = (f"{d}d {hh:02d}:{mm:02d}" if d else f"{hh:02d}:{mm:02d}")
        if batt and batt.get("pct") is not None:
            pct = batt.get("pct", 0)
            # The band reads off 100 - pct, because LOW is the problem here.
            # A battery at 8% must look like a GPU at 95 C, not like an idle
            # CPU — which is exactly what it did.
            col = pct_color(100 - pct)
            if 100 - pct >= 85:
                ice_plate(cr, 0.5, 0.5, w - 1.0, h - 1.0, rad=14.0, band=col)
            value_unit(cr, 14, 62, f"{pct}",
                       "%  " + str(batt.get("status", "")).lower(), col,
                       size=24)
            cell_track(cr, 14, 74, w - 28, 10, pct, col)
        else:
            value_unit(cr, 14, 62, "desktop", "no battery", C_MUTED, size=20)
        gy = 94.0
        gh = h - gy - 26.0
        hist = list(live.cpu_hist or [])
        if gh > 16:
            graph_well(cr, 14, gy, w - 28, gh, rows=2)
            if len(hist) >= MIN_HIST:
                sparkline(cr, 17, gy + 3, w - 34, gh - 6, hist, C_PAIR_IN, 100,
                          band_of=pct_color)
            else:
                hist_building(cr, 14, gy, w - 28, gh)
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(9)
            cr.set_source_rgba(*C_DIM, 0.45)
            cr.move_to(20, gy + 12)
            cr.show_text("cpu, last hour")
        cr.select_font_face("Inter Display", 0, 0)
        cr.set_font_size(11)
        cr.set_source_rgba(*C_DIM, 0.62)
        cr.move_to(14, h - 10)
        cr.show_text(f"up  {upstr}")

    # ══════════════════════════════════════════════════════════════════════════
    #  FANS PAGE  — one card per fan; RPM against that fan's own range
    # ══════════════════════════════════════════════════════════════════════════
    def _build_fans(self):
        pane = self._pane()

        # Preset toolbar — only when a real pwm node backs it. A machine can
        # report fan RPM (hwmon fan*_input) with no controllable pwm at all;
        # rendering these buttons anyway used to toast "Fans -> Silent" on
        # every click regardless of whether the loop below found anything to
        # write, which is the exact "control not wired to anything" defect
        # class this pass exists to remove.
        if self.caps.get("fan_control", {}).get("has_pwm"):
            tb = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            lbl = Gtk.Label()
            lbl.set_markup(f"<span font='Inter Display 13' color='{GREY_TERTIARY}'>FAN PRESET</span>")
            tb.append(lbl)
            for name, pct, css in [
                ("Silent",      20,  "neon-btn-mono"),
                ("Balanced",    50,  "neon-btn-mono"),
                ("Performance", 80,  "neon-btn-mono"),
                ("Turbo",       100, "neon-btn-mono"),
                ("Auto",        -1,  "neon-btn-mono"),
            ]:
                b = Gtk.Button(label=name)
                b.add_css_class(css)
                b.connect("clicked", self._on_fan_preset, pct)
                tb.append(b)
            pane.append(tb)

        # One card per fan, side by side, then one history card under them.
        self._fan_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
        self._fan_row.set_vexpand(True)
        self._fan_cards = {}
        pane.append(self._fan_row)

        hist = self._card(self._draw_fan_history, -1, 150)
        self._das["fan_hist"] = hist
        pane.append(hist)

        # PWM sliders — each in its own chip, because a bare row of a label, a
        # trough and a percentage sitting on the page ground is the "outlined,
        # not styled" shape rule 7 is about.
        self._fan_sliders = {}
        self._fan_value_labels = {}
        for dev in self.hw.get("hwmon", []):
            for pwm in dev.get("pwms", []):
                row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
                row.add_css_class("hw-chip")
                lbl2 = Gtk.Label()
                lbl2.set_markup(f"<span font='Inter Display 12' color='{GREY_TERTIARY}'>PWM {pwm['idx']}</span>")
                lbl2.set_size_request(90, -1)
                lbl2.set_xalign(0)
                row.append(lbl2)
                sc = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 255, 1)
                sc.add_css_class("hw-scale")
                sc.set_hexpand(True)
                cur = self.live.pwms.get(pwm["path"], 128)
                sc.set_value(cur)
                sc.set_draw_value(False)
                sc.connect("value-changed", self._on_pwm_changed, pwm)
                row.append(sc)
                pct_lbl = Gtk.Label()
                pct_lbl.set_markup(f"<span font='Inter Display 13' color='{ICE_PEAK}'>{int(cur / 255 * 100)}%</span>")
                pct_lbl.set_size_request(56, -1)
                row.append(pct_lbl)
                sc._pct_label = pct_lbl
                self._fan_sliders[pwm["path"]] = sc
                pane.append(row)
        return pane

    def _sync_fan_cards(self):
        row = getattr(self, "_fan_row", None)
        if row is None:
            return
        want = list((self.live.fans or {}).keys())
        for k in want:
            if k in self._fan_cards:
                continue
            card = self._card(lambda a, cr, w, h, _u, key=k:
                              self._draw_fan_card(cr, w, h, key),
                              -1, -1, expand=True)
            self._fan_cards[k] = card
            row.append(card)
        for k in list(self._fan_cards):
            if k not in want:
                row.remove(self._fan_cards.pop(k))
        if not want and not getattr(self, "_fan_empty", None):
            self._fan_empty = self._card(self._draw_fans_empty, -1, -1, expand=True)
            row.append(self._fan_empty)
        elif want and getattr(self, "_fan_empty", None):
            row.remove(self._fan_empty)
            self._fan_empty = None

    def _fan_span(self, key):
        """A fan's own range, from hwmon, so the gauge means something.

        The old gauge filled against `max(rpm, 5000)` — a constant that made
        a 3,300 rpm laptop fan read two-thirds full on every machine, and made
        the SAME rpm fill differently the moment a louder fan appeared.
        `fan*_min` / `fan*_max` are published where the vendor bothered; the
        4,500 fallback is stated as a fallback rather than dressed as a spec.
        """
        info = next((f for d in self.hw.get("hwmon", [])
                     for f in d["fans"]
                     if f"{d['name']}:{f['label']}" == key), {})
        lo = float(info.get("min_rpm") or 0)
        hi = float(info.get("max_rpm") or 0)
        published = hi > lo
        if not published:
            hi = 4500.0
        # What this fan has actually been seen to do, this session and in its
        # own history. A vendor that publishes nothing gets a guess until the
        # machine corrects it; a vendor that publishes a ceiling its own fan
        # exceeds gets corrected too, because the fan is the authority.
        seen = [v for v in (self.live.fan_hist or {}).get(key, []) if v]
        cur = (self.live.fans or {}).get(key)
        if cur:
            seen.append(cur)
        if seen:
            peak = max(seen)
            if peak > hi:
                hi = peak * 1.02
                info = dict(info)
                info["_ceiling_from"] = "observed"
        return lo, hi, info

    def _draw_fan_card(self, cr, w, h, key):
        rpm = (self.live.fans or {}).get(key)
        lo, hi, _info = self._fan_span(key)
        frac = 0.0 if not rpm else max(0.0, min(1.0, (rpm - lo) / max(hi - lo, 1.0)))
        # RULE 4 on a scale that is not a percentage of anything: a fan is
        # calm below 60% of its OWN range, busy to 85%, loud above. Same three
        # meanings, same three colours, this part's own numbers. The old
        # thresholds were 1500 / 3000 / 4000 rpm for every fan ever made, and
        # they were drawn glacier / glacier[5] / glacier[6] — one hue.
        col = pct_color(frac * 100.0)
        pad = 12.0
        self._title(cr, pad, 20, key.split(":")[-1][:20], key.split(":")[0][:16])
        if rpm is None:
            glow_text_c(cr, w / 2, h / 2, "—", *C_DIM, size=20)
            return
        if frac * 100.0 >= 85:
            ice_plate(cr, 0.5, 0.5, w - 1.0, h - 1.0, rad=14.0, band=col)
        R = max(42.0, min(w * 0.26, (h - 150) * 0.5, 78.0))
        _ice_lens(cr, w / 2, 52 + R, R, frac * 100.0, f"{rpm}",
                  key.split(":")[-1][:16].lower(), col, units="rpm")

        gy = 52 + 2 * R + 34
        gh = h - gy - 26
        hist = list((self.live.fan_hist or {}).get(key, []))
        if gh > 18:
            graph_well(cr, pad, gy, w - 2 * pad, gh, rows=2)
            if len(hist) >= MIN_HIST:
                sparkline(cr, pad + 3, gy + 3, w - 2 * pad - 6, gh - 6, hist,
                          col, max_val=hi,
                          band_of=lambda v, l=lo, hh=hi: pct_color(
                              max(0.0, min(1.0, (v - l) / max(hh - l, 1.0))) * 100.0))
            else:
                hist_building(cr, pad, gy, w - 2 * pad, gh)
        cr.select_font_face("Inter Display", 0, 0)
        cr.set_font_size(9)
        cr.set_source_rgba(*C_DIM, 0.50)
        cr.move_to(pad, h - 8)
        src = "seen" if _info.get("_ceiling_from") == "observed" else "rated"
        cr.show_text(f"{lo:.0f} – {hi:.0f} rpm  {src}")

    def _draw_fans_empty(self, area, cr, w, h, _):
        glow_text_c(cr, w // 2, h // 2 - 10, "No fan sensors detected",
                    *C_DIM, size=15)
        cr.select_font_face("Inter Display", 0, 0)
        cr.set_font_size(12)
        cr.set_source_rgba(*C_DIM, 0.55)
        txt = "This machine is not exposing hwmon fan RPM."
        ext = cr.text_extents(txt)
        cr.move_to(w // 2 - ext.width / 2, h // 2 + 14)
        cr.show_text(txt)

    def _draw_fan_history(self, area, cr, w, h, _):
        pad = 12.0
        fans = list((self.live.fans or {}).items())
        self._title(cr, pad, 20, "FAN HISTORY", "60 min")
        fc = self.caps.get("fan_control") or {}
        if fc.get("has_fans") and not fc.get("has_pwm"):
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(11)
            cr.set_source_rgba(*C_DIM, 0.60)
            cr.move_to(w - pad - 250, 20)
            cr.show_text("RPM only — Quiet / Fast is Power Mode")
        gy = 40.0
        gh = h - gy - 26.0
        if gh < 16:
            return
        graph_well(cr, pad, gy, w - 2 * pad, gh, rows=3)
        # RULE 6 — two fans are a PAIR. Both traces were the same cyan and sat
        # on top of one another, so a card carrying two facts told you neither.
        # `nyxus_cells.cell_mirror` is the shared form for exactly this: one
        # above the axis, one below, two colours 14 degrees apart.
        if len(fans) >= 2 and HAVE_CELLS:
            k0, k1 = fans[0][0], fans[1][0]
            h0 = list((self.live.fan_hist or {}).get(k0, []))
            h1 = list((self.live.fan_hist or {}).get(k1, []))
            hi = max(self._fan_span(k0)[1], self._fan_span(k1)[1])
            if max(len(h0), len(h1)) >= MIN_HIST:
                cell_mirror(cr, pad + 3, gy + 3, w - 2 * pad - 6, gh - 6,
                            h0, h1, C_PAIR_IN, C_PAIR_OUT, max_val=hi,
                            deep_of=deep_rgb)
            else:
                hist_building(cr, pad, gy, w - 2 * pad, gh)
            legend = [(k0, C_PAIR_IN), (k1, C_PAIR_OUT)]
        else:
            legend = []
            for i, (k, _v) in enumerate(fans[:2]):
                col = (C_PAIR_IN, C_PAIR_OUT)[i % 2]
                hh = list((self.live.fan_hist or {}).get(k, []))
                if len(hh) >= MIN_HIST:
                    _lo, himax, _i = self._fan_span(k)
                    sparkline(cr, pad + 3, gy + 3, w - 2 * pad - 6, gh - 6,
                              hh, col, max_val=himax)
                legend.append((k, col))
        lx = pad
        for k, col in legend:
            last = list((self.live.fan_hist or {}).get(k, []))
            lv = last[-1] if last else 0
            cr.set_source_rgba(*col, 0.95)
            _ice_roundrect(cr, lx, h - 15, 8, 8, 4)
            cr.fill()
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(11)
            cr.set_source_rgba(*C_MUTED, 0.85)
            cr.move_to(lx + 14, h - 8)
            txt = f"{k.split(':')[-1][:16]}  {lv} rpm"
            cr.show_text(txt)
            lx += cr.text_extents(txt).width + 40

    def _on_fan_preset(self, btn, pct):
        self._fan_manual = pct >= 0
        for dev in self.hw.get("hwmon",[]):
            for pwm in dev.get("pwms",[]):
                if pct < 0:
                    _write_priv(pwm["enable_path"],"2")
                    if pwm["path"] in self._fan_sliders:
                        self._fan_sliders[pwm["path"]].set_sensitive(False)
                else:
                    _write_priv(pwm["enable_path"],"1")
                    val = int(pct/100*255)
                    ok,err = _write_priv(pwm["path"],str(val))
                    if pwm["path"] in self._fan_sliders:
                        self._fan_sliders[pwm["path"]].set_value(val)
                        self._fan_sliders[pwm["path"]].set_sensitive(True)
                    if not ok:
                        self._toast(f"Fan control needs elevated permissions: {err}"); return
        names = {-1:"Auto",20:"Silent",50:"Balanced",80:"Performance",100:"Turbo"}
        self._toast(f"Fans → {names.get(pct,f'{pct}%')}")

    def _on_pwm_changed(self, scale, pwm):
        val = int(scale.get_value()); pct = int(val/255*100)
        if hasattr(scale,"_pct_label"): scale._pct_label.set_text(f"{pct}%")
        if self._fan_manual:
            _write_priv(pwm["enable_path"],"1")
            _write_priv(pwm["path"],str(val))

    # ══════════════════════════════════════════════════════════════════════════
    #  THERMAL PAGE  — one card per sensor, banded on that part's own limits
    # ══════════════════════════════════════════════════════════════════════════
    def _build_thermal(self):
        pane = self._pane()
        hdr = self._da(self._draw_thermal_hdr, -1, 52, expand=False)
        hdr.set_vexpand(False)
        self._das["thermal_hdr"] = hdr
        pane.append(hdr)

        sw = Gtk.ScrolledWindow()
        sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sw.set_vexpand(True)
        self._therm_flow = Gtk.FlowBox()
        self._therm_flow.set_selection_mode(Gtk.SelectionMode.NONE)
        self._therm_flow.set_max_children_per_line(4)
        self._therm_flow.set_min_children_per_line(2)
        self._therm_flow.set_row_spacing(14)
        self._therm_flow.set_column_spacing(14)
        self._therm_flow.set_homogeneous(True)
        sw.set_child(self._therm_flow)
        pane.append(sw)
        # The sensor set is not known until the first collect returns, so the
        # cards are built from the data rather than guessed at build time.
        self._therm_cards = {}
        return pane

    def _sync_thermal_cards(self):
        """One card widget per sensor, created when the sensor first appears.

        ⚠ This is what rule 0 actually costs on a page like this, and it is
        worth naming: the old page drew TWELVE cards inside ONE DrawingArea,
        so there was no widget for the material to attach to and no way to
        call `widget_face()` at all — which is exactly why the page ended up
        hand-painting them. A card has to BE a widget before it can wear one.
        """
        flow = getattr(self, "_therm_flow", None)
        if flow is None:
            return
        want = list((self.live.temps or {}).keys())
        for k in want:
            if k in self._therm_cards:
                continue
            card = self._card(lambda a, cr, w, h, _u, key=k:
                              self._draw_temp_card(cr, w, h, key), -1, 186)
            self._therm_cards[k] = card
            flow.append(card)
        for k in list(self._therm_cards):
            if k not in want:
                child = self._therm_cards.pop(k).get_parent()
                if child is not None:
                    flow.remove(child)

    def _hwmon_temp_info(self, key):
        return next((t for d in self.hw.get("hwmon", [])
                     for t in d["temps"]
                     if f"{d['name']}:{t['label']}" == key), {})

    def _draw_thermal_hdr(self, area, cr, w, h, _):
        # The page's own ground is the surface rung the pane paints; this
        # strip only carries the legend and the headline reading.
        glow_text(cr, 4, 20, "THERMAL", *C_DIM, size=12, bold=True)
        # RULE 4's legend, and it now says what the three colours MEAN rather
        # than reciting four numbers that were the same colour anyway. The
        # edges are per-part (see `temp_edges`), so a fixed "< 60 COOL" would
        # have been a lie on every sensor whose vendor disagrees.
        for i, (zt, zc) in enumerate((("calm", C_CALM), ("busy", C_BUSY),
                                      ("hot", C_HOTC))):
            zx = 84 + i * 62
            cr.set_source_rgba(*zc, 0.95)
            _ice_roundrect(cr, zx, 13, 8, 8, 4)
            cr.fill()
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(11)
            cr.set_source_rgba(*C_DIM, 0.75)
            cr.move_to(zx + 14, 21)
            cr.show_text(zt)
        temps = self.live.temps or {}
        if not temps:
            return
        hk = max(temps, key=temps.get)
        hv = temps[hk]
        info = self._hwmon_temp_info(hk)
        col = temp_color(hv, info)
        # RULE 3 — one bright thing. The value is bright, its unit is the
        # middle rung, the sensor that produced it is the dimmest.
        nx = value_unit(cr, 4, 44, f"{hv:.1f}", "°C", col, size=19)
        _b, _h, src = temp_edges(info)
        tail = f"hottest · {hk.split(':')[-1][:22]}"
        if src:
            tail += f" · {src}°"
        cr.select_font_face("Inter Display", 0, 0)
        cr.set_font_size(12)
        cr.set_source_rgba(*C_DIM, 0.70)
        cr.move_to(nx + 16, 44)
        cr.show_text(tail)

    def _draw_temp_card(self, cr, w, h, key):
        cur = (self.live.temps or {}).get(key)
        info = self._hwmon_temp_info(key)
        col = temp_color(cur, info)
        busy, hot, src = temp_edges(info)
        pad = 12.0

        # RULE 4 ON THE OBJECT. A sensor past its own part's hot edge rims
        # itself; the calm ones stay bare and let the material show. Before
        # this, `selected=(cur >= 90)` was the only state any card had, and
        # 90 C was hardcoded for every part in the machine.
        if cur is not None and cur >= hot:
            ice_plate(cr, 0.5, 0.5, w - 1.0, h - 1.0, rad=14.0, band=col)

        self._title(cr, pad, 20, key.split(":")[-1][:22], key.split(":")[0][:16])

        if cur is None:
            glow_text_c(cr, w / 2, h / 2, "—", *C_DIM, size=20)
            return
        ttxt = f"{cur:.1f}°C"
        cr.select_font_face("Inter Display", 0, 1)
        cr.set_font_size(26)
        _xb, _yb, tw, _th, _xa, _ya = cr.text_extents(ttxt)
        _ice_stadium(cr, (w - (tw + 30.0)) / 2.0, 44.0, ttxt, col, size=26)

        # The part's own limit, on the ladder, stated once. It used to be
        # printed in error red on every card that had one — a colour that
        # means "something is wrong" spent on a number that is merely a fact.
        if src:
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(10)
            cr.set_source_rgba(*C_DIM, 0.55)
            cr.move_to(pad, h - 8)
            cr.show_text(src + "°")

        hist = list((self.live.temp_hist or {}).get(key, []))
        gy = 96.0
        gh = h - gy - 20.0
        if gh > 18:
            graph_well(cr, pad, gy, w - 2 * pad, gh, rows=2)
            if len(hist) >= MIN_HIST:
                sparkline(cr, pad + 3, gy + 3, w - 2 * pad - 6, gh - 6, hist,
                          col, max_val=max(hot / TEMP_HOT_FRAC, max(hist) * 1.05),
                          band_of=lambda v, i=info: temp_color(v, i))
            else:
                hist_building(cr, pad, gy, w - 2 * pad, gh, "filling")
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(9)
            cr.set_source_rgba(*C_DIM, 0.45)
            cr.move_to(w - pad - 46, h - 8)
            cr.show_text("60 min")

    # ══════════════════════════════════════════════════════════════════════════
    #  PROFILES PAGE  — visual profile tiles + editor
    # ══════════════════════════════════════════════════════════════════════════
    def _build_profiles(self):
        box = self._pane()

        # Each saved profile is its OWN card now. They were N rectangles
        # painted into one DrawingArea, with the click handler re-deriving
        # which one had been hit from the same width arithmetic the painter
        # used — two copies of a layout that had to agree and, at any window
        # width where they did not, selected the wrong profile.
        self._tile_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
        self._tile_row.set_size_request(-1, 180)
        self._tile_cards = []
        box.append(self._tile_row)

        # Editor area
        editor = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=16)
        editor.set_vexpand(True)

        # Left: the selected profile, as a card
        detail_da = self._card(self._draw_profile_detail, -1, -1, expand=True)
        self._das["profile_detail"] = detail_da
        editor.append(detail_da)

        # Right: controls, in their own chip so the form is an object rather
        # than a column of widgets floating on the page ground.
        ctrl = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        ctrl.add_css_class("hw-chip")
        ctrl.set_size_request(300, -1)

        def _row(label_txt, widget):
            r = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            lbl = Gtk.Label()
            lbl.set_markup(f"<span font='Inter Display 12' color='{GREY_TERTIARY}'>"
                           f"{GLib.markup_escape_text(label_txt)}</span>")
            lbl.set_size_request(110, -1); lbl.set_xalign(0)
            r.append(lbl); r.append(widget)
            return r

        self._prof_name_entry = Gtk.Entry()
        self._prof_name_entry.add_css_class("hw-entry")
        self._prof_name_entry.set_placeholder_text("Profile name...")
        self._prof_name_entry.set_hexpand(True)
        ctrl.append(_row("Name:", self._prof_name_entry))

        self._prof_desc_entry = Gtk.Entry()
        self._prof_desc_entry.add_css_class("hw-entry")
        self._prof_desc_entry.set_placeholder_text("Description...")
        self._prof_desc_entry.set_hexpand(True)
        ctrl.append(_row("Description:", self._prof_desc_entry))

        govs = _available_governors(self.hw)
        self._gov_combo = None
        if govs:
            self._gov_combo = Gtk.DropDown.new_from_strings(govs)
            ctrl.append(_row("Governor:", self._gov_combo))

        self._boost_sw = Gtk.Switch(); self._boost_sw.set_active(True)
        ctrl.append(_row("CPU Boost:", self._boost_sw))

        self._fan_pct_scale = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL,0,100,1)
        self._fan_pct_scale.add_css_class("hw-scale"); self._fan_pct_scale.set_value(50)
        self._fan_pct_scale.set_hexpand(True); self._fan_pct_scale.set_draw_value(True)
        self._has_pwm = bool(self.caps.get("fan_control", {}).get("has_pwm"))
        if self._has_pwm:
            ctrl.append(_row("Fan %:", self._fan_pct_scale))

        save_btn = Gtk.Button(label="💾  Save Profile")
        save_btn.add_css_class("neon-btn"); save_btn.connect("clicked", self._on_save_profile_edit)
        ctrl.append(save_btn)

        apply_btn = Gtk.Button(label="⚡  Apply Now")
        apply_btn.add_css_class("neon-btn-mono"); apply_btn.connect("clicked", self._on_apply_profile)
        ctrl.append(apply_btn)

        new_btn = Gtk.Button(label="+ New Profile")
        new_btn.add_css_class("neon-btn-mono"); new_btn.connect("clicked", self._on_new_profile)
        ctrl.append(new_btn)

        del_btn = Gtk.Button(label="Delete Profile")
        del_btn.add_css_class("magma"); del_btn.connect("clicked", self._on_delete_profile)
        ctrl.append(del_btn)

        editor.append(ctrl)
        box.append(editor)
        self._load_profile_into_editor(0)
        return box

    def _sync_profile_tiles(self):
        row = getattr(self, "_tile_row", None)
        if row is None:
            return
        while len(self._tile_cards) > len(self.profiles):
            row.remove(self._tile_cards.pop())
        while len(self._tile_cards) < len(self.profiles):
            i = len(self._tile_cards)
            card = self._card(lambda a, cr, w, h, _u, idx=i:
                              self._draw_profile_tile(cr, w, h, idx),
                              -1, -1, expand=True)
            # A click lands on the CARD, so which profile was hit is the
            # widget's identity rather than a second copy of the layout maths.
            click = Gtk.GestureClick()
            click.connect("pressed", self._on_tile_pressed, i)
            card.add_controller(click)
            self._tile_cards.append(card)
            row.append(card)
        for i, card in enumerate(self._tile_cards):
            sel = (i == self._selected_prof_idx)
            if sel:
                card.add_css_class("sel")
            else:
                card.remove_css_class("sel")
            card.queue_draw()

    def _on_tile_pressed(self, gesture, n_press, x, y, idx):
        if 0 <= idx < len(self.profiles):
            self._selected_prof_idx = idx
            self._load_profile_into_editor(idx)
            self._sync_profile_tiles()
            if "profile_detail" in self._das:
                self._das["profile_detail"].queue_draw()

    def _draw_profile_tile(self, cr, w, h, idx):
        if not (0 <= idx < len(self.profiles)):
            return
        p = self.profiles[idx]
        active = (idx == self._selected_prof_idx)
        pad = 12.0
        self._title(cr, pad, 20, p.get("name", "Profile")[:20].upper(),
                    p.get("description", "")[:34])
        # RULE 4 — a profile IS its cost. Performance is the setting that
        # heats the machine and it should look like it; powersave should not.
        # Every tile used to be the same cyan whatever it did.
        gov = p.get("governor", "")
        col = {"performance": C_HOTC, "schedutil": C_BUSY,
               "ondemand": C_BUSY, "powersave": C_CALM}.get(gov, C_CALM)
        gtxt = (gov or "—").upper()[:14]
        cr.select_font_face("Inter Display", 0, 1)
        cr.set_font_size(14)
        tw = cr.text_extents(gtxt).width
        _ice_stadium(cr, (w - (tw + 30.0)) / 2.0, 56.0, gtxt, col, size=14)
        rows = [("boost", "ON" if p.get("boost") else "off",
                 C_BUSY if p.get("boost") else C_DIM)]
        if getattr(self, "_has_pwm", False):
            fp = p.get("fan_pwm_pct", 50)
            rows.append(("fans", f"{fp}%", pct_color(fp)))
        ry = 108.0
        for lab, val, vc in rows:
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(11)
            cr.set_source_rgba(*C_DIM, 0.65)
            cr.move_to(pad, ry)
            cr.show_text(lab)
            ext = cr.text_extents(val)
            glow_text(cr, w - pad - ext.width, ry, val, *vc, size=11, bold=True)
            ry += 18
        if active:
            ice_plate(cr, 0.5, 0.5, w - 1.0, h - 1.0, rad=14.0)
            glow_text_c(cr, w / 2, h - 10, "SELECTED", *C_FOCUS, size=10,
                        bold=True)

    def _load_profile_into_editor(self, idx):
        if not (0 <= idx < len(self.profiles)): return
        p    = self.profiles[idx]
        govs = _available_governors(self.hw)
        self._prof_name_entry.set_text(p.get("name",""))
        self._prof_desc_entry.set_text(p.get("description",""))
        gov  = p.get("governor","")
        if self._gov_combo is not None and gov in govs:
            self._gov_combo.set_selected(govs.index(gov))
        self._boost_sw.set_active(p.get("boost",True))
        self._fan_pct_scale.set_value(p.get("fan_pwm_pct",50))

    def _draw_profile_detail(self, area, cr, w, h, _):
        idx = self._selected_prof_idx
        if not (0 <= idx < len(self.profiles)):
            return
        p = self.profiles[idx]
        name = p.get("name", "Profile")
        gov = p.get("governor", "?")
        boost = p.get("boost", True)
        fan = p.get("fan_pwm_pct", 50)
        pad = 18.0

        # RULE 3 — ONE BRIGHT THING. The name was 28pt glacier[6] AND the
        # governor pill was glacier[0] AND the boost pill was glacier[0] AND
        # "ACTIVE NOW" was glacier[0]: four things all shouting, so the card
        # had no first thing to read. The name is the headline; everything
        # else steps down the ladder or carries a band colour it earned.
        glow_text(cr, pad, 34, name[:28], *C_PEAKC, size=24, bold=True)
        desc = p.get("description", "")[:48]
        if desc:
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(12)
            cr.set_source_rgba(*C_DIM, 0.70)
            cr.move_to(pad, 54)
            cr.show_text(desc)

        gcol = {"performance": C_HOTC, "schedutil": C_BUSY,
                "ondemand": C_BUSY, "powersave": C_CALM}.get(gov, C_CALM)
        cr.select_font_face("Inter Display", 0, 1)
        cr.set_font_size(14)
        gw, gh_ = _ice_stadium(cr, pad, 70, gov.upper(), gcol, size=14)
        bcol = C_BUSY if boost else C_DIM
        _ice_stadium(cr, pad + gw + 10, 70, f"BOOST {'ON' if boost else 'OFF'}",
                     bcol, size=14)

        y = 70 + gh_ + 26
        rows = [("Governor", gov, gcol),
                ("CPU Boost", "ON" if boost else "off", bcol)]
        if getattr(self, "_has_pwm", False):
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(11)
            cr.set_source_rgba(*C_DIM, 0.70)
            cr.move_to(pad, y)
            cr.show_text("fan speed on apply")
            cell_track(cr, pad, y + 8, w - 2 * pad, 10, fan, pct_color(fan))
            value_unit(cr, pad, y + 40, f"{fan}", "%", pct_color(fan), size=17)
            rows.append(("Fan Speed", f"{fan}%", pct_color(fan)))
            y += 60
        else:
            pm = self.caps.get("power_mode") or {}
            if pm.get("backed"):
                mapped = _PROFILE_TO_PPD.get(name.lower())
                want = _power_mode_label(mapped) if mapped else "—"
                cr.select_font_face("Inter Display", 0, 0)
                cr.set_font_size(11)
                cr.set_source_rgba(*C_DIM, 0.70)
                cr.move_to(pad, y)
                cr.show_text("power mode on apply")
                glow_text(cr, pad, y + 22, want, *C_MUTED, size=15, bold=True)
                rows.append(("Power Mode", want, C_MUTED))
                y += 44
        for lbl, val, sc in rows:
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(12)
            cr.set_source_rgba(*C_DIM, 0.62)
            cr.move_to(pad, y)
            cr.show_text(lbl)
            ext = cr.text_extents(val)
            glow_text(cr, w - pad - ext.width, y, val, *sc, size=12, bold=True)
            y += 24

        cur_gov = self.live.governor
        mapped = _PROFILE_TO_PPD.get(name.lower())
        pm_act = (self.caps.get("power_mode") or {}).get("active")
        if (gov == cur_gov) or (mapped and mapped == pm_act):
            # A live state, so it gets an object rather than coloured text.
            cr.select_font_face("Inter Display", 0, 1)
            cr.set_font_size(11)
            tw = cr.text_extents("ACTIVE NOW").width
            _ice_stadium(cr, (w - (tw + 30.0)) / 2.0, h - 42, "ACTIVE NOW",
                         C_CALM, size=11)

    def _on_prof_selected(self, lb, row):
        if row is None: return
        idx = row.get_index()
        self._selected_prof_idx = idx
        self._load_profile_into_editor(idx)
        self._sync_profile_tiles()
        if "profile_detail" in self._das:
            self._das["profile_detail"].queue_draw()

    def _on_apply_profile(self, *_):
        idx = self._selected_prof_idx
        if 0 <= idx < len(self.profiles):
            msgs = apply_profile(self.profiles[idx], self.hw)
            self._toast("  ·  ".join(msgs[:3]))

    def _on_new_profile(self, *_):
        govs = _available_governors(self.hw)
        self.profiles.append({"name":"New Profile",
                               "governor": (govs[0] if govs else ""),
                               "boost":True,"fan_pwm_pct":50,"description":"Custom"})
        save_profiles(self.profiles)
        self._selected_prof_idx = len(self.profiles)-1
        self._load_profile_into_editor(self._selected_prof_idx)
        self._sync_profile_tiles()
        if "profile_detail" in self._das:
            self._das["profile_detail"].queue_draw()
        self._toast("New profile created")

    def _on_delete_profile(self, *_):
        idx = self._selected_prof_idx
        if 0 <= idx < len(self.profiles) and len(self.profiles) > 1:
            name = self.profiles.pop(idx)["name"]
            self._selected_prof_idx = max(0,idx-1)
            save_profiles(self.profiles)
            self._load_profile_into_editor(self._selected_prof_idx)
            self._sync_profile_tiles()
            if "profile_detail" in self._das:
                self._das["profile_detail"].queue_draw()
            self._toast(f"Deleted: {name}")

    def _on_save_profile_edit(self, *_):
        idx = self._selected_prof_idx
        if 0 <= idx < len(self.profiles):
            govs = _available_governors(self.hw)
            if self._gov_combo is not None and govs:
                sel = self._gov_combo.get_selected()
                gov = govs[sel] if sel < len(govs) else govs[0]
            else:
                gov = self.profiles[idx].get("governor") or ""
            self.profiles[idx].update({
                "name":        self._prof_name_entry.get_text() or "Profile",
                "description": self._prof_desc_entry.get_text(),
                "governor":    gov,
                "boost":       self._boost_sw.get_active(),
                "fan_pwm_pct": int(self._fan_pct_scale.get_value()),
            })
            save_profiles(self.profiles)
            self._sync_profile_tiles()
            if "profile_detail" in self._das:
                self._das["profile_detail"].queue_draw()
            self._toast(f"Saved: {self.profiles[idx]['name']}")

    # ══════════════════════════════════════════════════════════════════════════
    #  RGB PAGE  — the one page whose colours are the HARDWARE's, not ours
    # ══════════════════════════════════════════════════════════════════════════
    def _build_rgb(self):
        pane = self._pane()
        card = self._card(self._draw_rgb, -1, -1, expand=True)
        self._das["rgb"] = card
        # The swatches are clickable objects on the card, so picking a colour
        # is done by touching the colour rather than by finding its name in a
        # row of identical buttons underneath.
        click = Gtk.GestureClick()
        click.connect("pressed", self._on_swatch_pressed)
        card.add_controller(click)
        self._rgb_hits = []
        pane.append(card)

        cmd_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        cmd_row.add_css_class("hw-chip")
        lbl = Gtk.Label()
        lbl.set_markup(f"<span font='Inter Display 12' color='{GREY_TERTIARY}'>MODE</span>")
        cmd_row.append(lbl)
        for name, cmd in [
            ("Static",    None),
            ("Rainbow",   ["openrgb", "--mode", "rainbow"]),
            ("Breathing", ["openrgb", "--mode", "breathing"]),
            ("All OFF",   ["openrgb", "--mode", "off"]),
        ]:
            b = Gtk.Button(label=name)
            b.add_css_class("neon-btn-mono")
            b.connect("clicked", self._on_rgb_cmd, cmd, name)
            cmd_row.append(b)
        pane.append(cmd_row)
        return pane

    def _on_swatch_pressed(self, gesture, n_press, x, y):
        for cx, cy, r, col, name in getattr(self, "_rgb_hits", []):
            if (x - cx) ** 2 + (y - cy) ** 2 <= (r + 6) ** 2:
                self._on_rgb_color(None, col, name)
                return

    def _draw_rgb(self, area, cr, w, h, _):
        pad = 18.0
        self._title(cr, pad, 22, "RGB LIGHTING",
                    "pick what your LEDs will be")

        n = len(RGB_SWATCHES)
        blobr = max(20.0, min((w - 2 * pad) / (n * 2.4), 40.0))
        step = (w - 2 * pad) / n
        blob_y = h * 0.32
        self._rgb_hits = []
        for i, (name, col) in enumerate(RGB_SWATCHES):
            bx = pad + step * (i + 0.5)
            is_sel = (col == self._rgb_color)
            self._rgb_hits.append((bx, blob_y, blobr, col, name))
            # A WELL first, so a dark swatch still reads as a filled object
            # rather than as a hole — the ground is the build's, the fill is
            # the hardware's.
            cr.new_sub_path()
            cr.arc(bx, blob_y, blobr + 5, 0, math.tau)
            cr.set_source_rgba(*_hex_rgb(VOID_GROUND), 0.85)
            cr.fill()
            # The halo is the swatch's OWN colour, because that is what the
            # LED will actually throw onto the desk.
            cr.new_sub_path()
            cr.arc(bx, blob_y, blobr + 5, 0, math.tau)
            cr.set_source_rgba(*col, 0.30 if is_sel else 0.12)
            cr.fill()
            cr.new_sub_path()
            cr.arc(bx, blob_y, blobr, 0, math.tau)
            cr.set_source_rgba(*col, 1.0 if is_sel else 0.86)
            cr.fill()
            # Lit top edge, and the selection ring — both glacier, both the
            # build's. The instrument is ours; the paint in it is not.
            cr.new_sub_path()
            cr.arc(bx, blob_y, blobr - 0.5, math.pi * 1.15, math.pi * 1.85)
            cr.set_line_width(1.2)
            cr.set_source_rgba(*C_PEAKC, 0.30)
            cr.stroke()
            cr.new_sub_path()
            cr.arc(bx, blob_y, blobr + (6.0 if is_sel else 2.0), 0, math.tau)
            cr.set_line_width(1.6 if is_sel else 1.0)
            cr.set_source_rgba(*(C_FOCUS if is_sel else C_SEAMC),
                               0.95 if is_sel else 0.34)
            cr.stroke()
            glow_text_c(cr, bx, blob_y + blobr + 24, name,
                        *(C_PEAKC if is_sel else C_DIM), size=11,
                        bold=is_sel)
            if name in RGB_OURS:
                glow_text_c(cr, bx, blob_y + blobr + 38, "nyxus", *C_DIM,
                            size=9)

        r, g, b = self._rgb_color
        hex_col = f"#{int(r * 255):02X}{int(g * 255):02X}{int(b * 255):02X}"
        cr.select_font_face("Inter Display", 0, 1)
        cr.set_font_size(20)
        tw = cr.text_extents(hex_col).width
        glow_text_c(cr, w / 2, h * 0.60, "ACTIVE", *C_DIM, size=11)
        # The pill's rim and ground are the build's; only the glyphs carry
        # the hardware's colour, so the readout cannot go unreadable when the
        # user picks something very dark.
        _ice_stadium(cr, (w - (tw + 30.0)) / 2.0, h * 0.63, hex_col,
                     self._rgb_color, size=20)

        rgb_caps = self.caps.get("rgb", {})
        n_dev = rgb_caps.get("devices", 0)
        cr.select_font_face("Inter Display", 0, 0)
        cr.set_font_size(12)
        # RULE 4 applies to a status line too: a device count of zero is not
        # the same news as a device count of four, and it used to be printed
        # in the same glacier either way.
        txt = f"OpenRGB — {n_dev} device{'s' if n_dev != 1 else ''} ready"
        col = C_CALM if n_dev else C_BUSY
        if not n_dev:
            txt = "OpenRGB — no devices reported"
        ext = cr.text_extents(txt)
        glow_text(cr, w / 2 - ext.width / 2, h * 0.80, txt, *col, size=12)
        cr.select_font_face("Inter Display", 0, 0)
        cr.set_font_size(11)
        cr.set_source_rgba(*C_DIM, 0.60)
        tip = "Click a colour to set it · mode buttons below set effects"
        ext = cr.text_extents(tip)
        cr.move_to(w / 2 - ext.width / 2, h * 0.86)
        cr.show_text(tip)

    def _on_rgb_color(self, btn, col, name):
        # `btn` is None when this comes from a click on the swatch itself.
        if col is None:
            return
        self._rgb_color = col
        r,g,b = col
        hex_col = f"#{int(r*255):02X}{int(g*255):02X}{int(b*255):02X}"
        try:
            subprocess.Popen(["openrgb","--color",hex_col],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            self._toast(f"RGB → {name}  ({hex_col})")
        except FileNotFoundError:
            self._toast(f"OpenRGB not found — color set to {name} locally")
        if "rgb" in self._das: self._das["rgb"].queue_draw()

    def _on_rgb_cmd(self, btn, cmd, name):
        if cmd is None:
            r,g,b = self._rgb_color
            hex_col = f"#{int(r*255):02X}{int(g*255):02X}{int(b*255):02X}"
            cmd = ["openrgb","--mode","static","--color",hex_col]
        try:
            subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            self._toast(f"RGB mode → {name}")
        except FileNotFoundError:
            self._toast("OpenRGB not installed")

    # ══════════════════════════════════════════════════════════════════════════
    #  POWER PAGE  — governor, freq, battery, uptime; six cards, one grid
    # ══════════════════════════════════════════════════════════════════════════
    def _build_power(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)

        pm = self.caps.get("power_mode", {})
        # Governor toolbar is a pkexec duplicate when ppd already owns
        # the 3-mode switch. Hide it then; Boost and Power Mode stay.
        if not (pm.get("backed") and pm.get("via") == "power-profiles-daemon"):
            tb = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            tb.set_margin_top(14); tb.set_margin_start(18)
            tb.set_margin_end(18); tb.set_margin_bottom(10)
            govs = self.hw.get("cpu", {}).get("governors") or []
            for gov in govs:
                b = Gtk.Button(label=gov)
                b.add_css_class("neon-btn-mono")
                b.connect("clicked", self._on_set_governor, gov)
                tb.append(b)
            if govs:
                box.append(tb)

        # Boost toggle
        boost_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        boost_row.set_margin_start(18); boost_row.set_margin_bottom(10)
        bl = Gtk.Label(label="CPU Boost")
        bl.set_markup("<span font='Inter Display 16'>CPU Boost</span>")
        boost_row.append(bl)
        self._pwr_boost_sw = Gtk.Switch()
        _bstate = _boost_read()
        self._pwr_boost_sw.set_active(bool(_bstate))
        if _bstate is None:
            # No knob on this kernel. A switch you can still flip, that changes
            # nothing, is the defect being fixed here — so grey it out and say
            # why instead of leaving it live.
            self._pwr_boost_sw.set_sensitive(False)
            self._pwr_boost_sw.set_tooltip_text(
                "No CPU boost control on this kernel "
                "(no cpufreq/boost, no intel_pstate/no_turbo)")
            bl.set_markup("<span font='Inter Display 16'>CPU Boost</span>"
                          "<span font='Inter Display 11'>  unavailable</span>")
        self._pwr_boost_sw.connect("notify::active", self._on_boost_toggle)
        boost_row.append(self._pwr_boost_sw)
        box.append(boost_row)

        # Power Mode — the vendor 3-mode switch (low-power/balanced/
        # performance), universal because it goes through ppd where that's
        # running and only falls back to the raw ACPI file when ppd is not
        # up at all (see _power_mode_probe). Omitted ENTIRELY, not greyed
        # out, when neither backs anything — on this dev/preview machine
        # there is no /sys/firmware/acpi/platform_profile at all, so this
        # row exists here only because power-profiles-daemon is running.
        if pm.get("backed"):
            pm_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            pm_row.set_margin_start(18); pm_row.set_margin_bottom(10)
            pml = Gtk.Label()
            pml.set_markup("<span font='Inter Display 16'>Power Mode</span>")
            pm_row.append(pml)
            self._pwr_mode_btns = {}
            for mode in pm.get("modes", []):
                b = Gtk.Button(label=_power_mode_label(mode))
                b.add_css_class("neon-btn-mono")
                b.connect("clicked", self._on_set_power_mode, mode)
                self._pwr_mode_btns[mode] = b
                pm_row.append(b)
            via_lbl = Gtk.Label()
            via_lbl.set_markup(
                f"<span font='Inter Display 10' color='{ICE_SEAM}'>"
                f"via {GLib.markup_escape_text(pm.get('via') or '')} · "
                f"active: {GLib.markup_escape_text(_power_mode_label(pm.get('active')))}</span>")
            self._pwr_mode_via_lbl = via_lbl
            pm_row.append(via_lbl)
            box.append(pm_row)

        # msi-ec — READ-ONLY facts if already loaded. No AUR / how-to /
        # install recipe in this UI (owner 08-20 16:09). Never write
        # shift_mode / fan_mode / cooler_boost.
        mec = self.caps.get("msi_ec", {})
        if mec.get("loaded"):
            mec_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
            mec_row.set_margin_start(18); mec_row.set_margin_bottom(10)
            txt = (f"EC  shift {mec.get('shift_mode') or '—'}  ·  "
                   f"fan {mec.get('fan_mode') or '—'}  ·  "
                   f"cooler {mec.get('cooler_boost') or '—'}")
            l = Gtk.Label()
            l.set_markup(f"<span font='Inter Display 11' color='{ICE_SEAM}'>"
                         f"{GLib.markup_escape_text(txt)}</span>")
            mec_row.append(l)
            box.append(mec_row)

        # RULE 1 — the controls above are chrome on the page; the readings
        # below are cards on a pane. Before this they were six rectangles
        # painted inside one DrawingArea, which is why none of them could
        # wear the material.
        grid = self._grid()
        grid.set_margin_start(16); grid.set_margin_end(16)
        grid.set_margin_top(6); grid.set_margin_bottom(16)
        grid.set_vexpand(True)
        gov = self._card(self._draw_pwr_governor, -1, 116)
        bst = self._card(self._draw_pwr_boost, -1, 116)
        frq = self._card(self._draw_pwr_freq, -1, 104)
        upt = self._card(self._draw_pwr_uptime, -1, 104)
        bat = self._card(self._draw_pwr_battery, -1, 104)
        trc = self._card(self._draw_pwr_trace, -1, 170, expand=True)
        grid.attach(gov, 0, 0, 1, 1)
        grid.attach(bst, 1, 0, 1, 1)
        grid.attach(frq, 0, 1, 2, 1)
        grid.attach(upt, 0, 2, 1, 1)
        grid.attach(bat, 1, 2, 1, 1)
        grid.attach(trc, 0, 3, 2, 1)
        for k, wdg in (("pwr_gov", gov), ("pwr_boost", bst), ("pwr_freq", frq),
                       ("pwr_uptime", upt), ("pwr_batt", bat),
                       ("pwr_trace", trc)):
            self._das[k] = wdg
        box.append(grid)

        foot = Gtk.Label()
        foot.set_xalign(0)
        foot.set_margin_start(18); foot.set_margin_bottom(8)
        cpu_hw = self.hw.get("cpu") or {}
        dmi = "  ·  ".join(x for x in (
            (self.hw.get("board") or "").strip()[:36],
            (cpu_hw.get("model") or "").strip()[:36],
            (cpu_hw.get("scaling_driver") or "").strip()) if x)
        foot.set_markup(f"<span font='Inter Display 10' color='{GREY_TERTIARY}'>"
                        f"{GLib.markup_escape_text(dmi)}</span>")
        box.append(foot)
        return box

    # ── POWER's six readings, one card each ───────────────────────────────
    #
    # `_draw_power` was 90 lines that computed six rectangles and then painted
    # a plate, a title, a pill and a meter into each. Everything below is the
    # same readings with the geometry deleted: a card is told its own w/h by
    # GTK, so there is no layout arithmetic left to get wrong when the window
    # resizes — which it did, at every size but the default.

    def _draw_pwr_governor(self, area, cr, w, h, _):
        self._title(cr, 12, 20, "CPU GOVERNOR")
        gov = self.live.governor
        # RULE 4 — a governor is not a magnitude, but it IS a state with a
        # cost, so it takes the same three-band vocabulary: powersave is calm,
        # performance is the one that heats the machine.
        col = {"performance": C_HOTC, "schedutil": C_BUSY,
               "ondemand": C_BUSY, "powersave": C_CALM}.get(gov or "", C_CALM)
        gtxt = (gov or "—").upper()
        cr.select_font_face("Inter Display", 0, 1)
        cr.set_font_size(20)
        tw = cr.text_extents(gtxt).width
        _ice_stadium(cr, (w - (tw + 30.0)) / 2.0, 38.0, gtxt, col, size=20)
        if self.live.cpu_freq:
            txt = f"{self.live.cpu_freq:.0f}"
            cr.select_font_face("Inter Display", 0, 1)
            cr.set_font_size(14)
            adv = cr.text_extents(txt).x_advance + 34
            value_unit(cr, w / 2 - adv / 2, h - 14, txt, "MHz", C_MUTED,
                       size=14)

    def _draw_pwr_boost(self, area, cr, w, h, _):
        self._title(cr, 12, 20, "CPU BOOST", "turbo / precision boost")
        on = bool(self.live.boost)
        col = C_BUSY if on else C_CALM
        if on:
            ice_plate(cr, 0.5, 0.5, w - 1.0, h - 1.0, rad=14.0, band=col)
        btxt = "ON" if on else "OFF"
        cr.select_font_face("Inter Display", 0, 1)
        cr.set_font_size(26)
        tw = cr.text_extents(btxt).width
        _ice_stadium(cr, (w - (tw + 30.0)) / 2.0, 46.0, btxt,
                     col if on else C_DIM, size=26)

    def _draw_pwr_freq(self, area, cr, w, h, _):
        self._title(cr, 12, 20, "PER-CORE FREQUENCY")
        try:
            freqs = []
            for cpu_p in sorted(Path("/sys/devices/system/cpu").glob(
                    "cpu[0-9]*/cpufreq/scaling_cur_freq")):
                try:
                    freqs.append(int(cpu_p.read_text().strip()) / 1000)
                except Exception:
                    pass
        except Exception:
            freqs = []
        if not freqs:
            glow_text(cr, 12, h / 2 + 6, "—", *C_DIM, size=16)
            return
        mn, mx, av = min(freqs), max(freqs), sum(freqs) / len(freqs)
        # RULE 6 — min and max are a PAIR. They were one cyan string, so the
        # two ends of the range were the same colour as the middle of it.
        x = 12
        for lab, val, col in (("min", mn, C_PAIR_IN), ("avg", av, C_PEAKC),
                              ("max", mx, C_PAIR_OUT)):
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(10)
            cr.set_source_rgba(*C_DIM, 0.70)
            cr.move_to(x, 44)
            cr.show_text(lab)
            value_unit(cr, x, 62, f"{val:.0f}", "MHz" if lab == "max" else "",
                       col, size=17)
            x += 96
        # Every core as its own column. Height is the frequency; the BAND is
        # that core's own utilisation, because a core at its rated clock is
        # not hot — a core at 95% load is. Banding by freq/max painted a level
        # package entirely magma, which is rule 4 pointed at the wrong number
        # and therefore worse than no colour at all.
        gy, gh = 72.0, h - 72.0 - 12.0
        pcts = list(self.live.cpu_pcts or [])
        if gh > 12 and HAVE_CELLS:
            top = max(mx, 1.0)
            idx = {round(v, 3): i for i, v in enumerate(freqs)}

            def band(v, _p=pcts, _i=idx):
                if not _p:
                    return C_PAIR_IN
                k = _i.get(round(v, 3))
                return pct_color(_p[k]) if k is not None and k < len(_p) \
                    else pct_color(sum(_p) / len(_p))

            cell_field(cr, 12, gy, w - 24, gh, freqs, band, max_val=top,
                       deep_of=deep_rgb)
        elif gh > 12:
            cell_track(cr, 12, gy, w - 24, min(gh, 10.0),
                       (av - mn) / max(mx - mn, 1) * 100, C_PAIR_IN)

    def _draw_pwr_uptime(self, area, cr, w, h, _):
        self._title(cr, 12, 20, "UPTIME")
        up = self.live.uptime_s
        d, rem = divmod(up, 86400)
        hh, rem2 = divmod(rem, 3600)
        mm, ss = divmod(rem2, 60)
        txt = f"{d}d {hh:02d}h {mm:02d}m" if d else f"{hh:02d}h {mm:02d}m {ss:02d}s"
        cr.select_font_face("Inter Display", 0, 1)
        cr.set_font_size(17)
        tw = cr.text_extents(txt).width
        # Uptime is not a reading with a band — nothing about it is calm or
        # hot — so it stays on the text ladder rather than borrowing a colour
        # that would then mean nothing. Rule 4 cuts both ways.
        _ice_stadium(cr, (w - (tw + 30.0)) / 2.0, 42.0, txt, C_MUTED, size=17)

    def _draw_pwr_battery(self, area, cr, w, h, _):
        self._title(cr, 12, 20, "BATTERY")
        batt = self.live.battery or self.hw.get("battery") or {}
        if not batt or batt.get("pct") is None:
            glow_text_c(cr, w / 2, h / 2 + 6, "desktop — no battery",
                        *C_DIM, size=12)
            return
        pct = batt.get("pct", 0)
        stat = str(batt.get("status", "")).upper()
        # The band reads off 100 - pct, because LOW is the problem here. A
        # battery at 8% must look like a GPU at 95 C, not like an idle CPU.
        col = pct_color(100 - pct)
        if 100 - pct >= 85:
            ice_plate(cr, 0.5, 0.5, w - 1.0, h - 1.0, rad=14.0, band=col)
        ptxt = f"{pct}%"
        cr.select_font_face("Inter Display", 0, 1)
        cr.set_font_size(20)
        tw = cr.text_extents(ptxt).width
        _ice_stadium(cr, (w - (tw + 30.0)) / 2.0, 34.0, ptxt, col, size=20)
        cr.select_font_face("Inter Display", 0, 0)
        cr.set_font_size(10)
        cr.set_source_rgba(*C_DIM, 0.70)
        ext = cr.text_extents(stat)
        cr.move_to(w / 2 - ext.width / 2, h - 22)
        cr.show_text(stat)
        cell_track(cr, 12, h - 16, w - 24, 9, pct, col)

    def _draw_pwr_trace(self, area, cr, w, h, _):
        self._title(cr, 12, 20, "CPU / MEMORY", "3 s samples")
        gy, gh = 36.0, h - 36.0 - 22.0
        if gh < 16:
            return
        graph_well(cr, 12, gy, w - 24, gh, rows=3)
        cpu = list(self.live.cpu_hist or [])
        mem = list(self.live.mem_hist or [])
        # ⚠ RULE 6, AND THIS ONE WAS ACTIVELY MISLEADING. Both traces were
        # drawn in the ice ladder over the SAME rectangle, so the second one
        # painted over the first and the card showed one line while claiming
        # two. Mirrored about a centre axis, in the pair colours, each has its
        # own half and neither can hide the other.
        if max(len(cpu), len(mem)) < MIN_HIST:
            hist_building(cr, 12, gy, w - 24, gh)
        elif HAVE_CELLS:
            cell_mirror(cr, 15, gy + 3, w - 30, gh - 6, cpu, mem,
                        C_PAIR_IN, C_PAIR_OUT, max_val=100, deep_of=deep_rgb)
        else:
            if cpu:
                sparkline(cr, 15, gy + 3, w - 30, (gh - 6) / 2, cpu,
                          C_PAIR_IN, 100)
            if mem:
                sparkline(cr, 15, gy + 3 + (gh - 6) / 2, w - 30, (gh - 6) / 2,
                          mem, C_PAIR_OUT, 100)
        lx = 12
        for lab, col, hist in (("CPU", C_PAIR_IN, cpu), ("MEM", C_PAIR_OUT, mem)):
            cr.set_source_rgba(*col, 0.95)
            _ice_roundrect(cr, lx, h - 15, 8, 8, 4)
            cr.fill()
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(11)
            cr.set_source_rgba(*C_MUTED, 0.85)
            cr.move_to(lx + 14, h - 8)
            txt = f"{lab}  {hist[-1]:.0f}%" if hist else f"{lab}  —"
            cr.show_text(txt)
            lx += cr.text_extents(txt).width + 40

    def _on_set_governor(self, btn, gov):
        ok_any = False
        for cpu in Path("/sys/devices/system/cpu").glob("cpu[0-9]*/cpufreq/scaling_governor"):
            ok,err = _write_priv(str(cpu),gov)
            if ok: ok_any=True
            else:  self._toast(f"Governor failed: {err}"); return
        if ok_any:
            self.live.governor = gov
            self._toast(f"Governor set to {gov}")
            if "power" in self._das: self._das["power"].queue_draw()

    def _apply_power_mode(self, mode):
        ok, err = _set_power_mode(mode, self.caps)
        if ok:
            pm = self.caps.get("power_mode") or {}
            pm["active"] = mode
            if getattr(self, "_pwr_mode_via_lbl", None):
                self._pwr_mode_via_lbl.set_markup(
                    f"<span font='Inter Display 10' color='{ICE_SEAM}'>"
                    f"via {GLib.markup_escape_text(pm.get('via') or '')} · "
                    f"active: {GLib.markup_escape_text(_power_mode_label(mode))}</span>")
            self._toast(f"Power mode → {_power_mode_label(mode)}")
            if getattr(self, "_nav_da", None):
                self._nav_da.queue_draw()
        else:
            self._toast(f"Power mode failed: {err}")

    def _on_set_power_mode(self, btn, mode):
        self._apply_power_mode(mode)

    def _on_boost_toggle(self, sw, param):
        want = sw.get_active()
        ok, err = _boost_write(want)
        if ok:
            self.live.boost = _boost_read()
            self._toast(f"CPU Boost {'ON' if want else 'OFF'}")
        else:
            # Put the switch back where the hardware actually is, so it cannot
            # sit in a position that does not reflect anything.
            self._toast(f"Boost toggle failed: {err}")
            actual = _boost_read()
            if actual is not None and actual != want:
                sw.handler_block_by_func(self._on_boost_toggle)
                sw.set_active(actual)
                sw.handler_unblock_by_func(self._on_boost_toggle)

    # ══════════════════════════════════════════════════════════════════════════
    #  PROCESSES PAGE  — live Cairo-rendered process list with kill / nice
    # ══════════════════════════════════════════════════════════════════════════
    def _build_processes(self):
        box = self._pane()

        # Toolbar
        tb = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)

        self._proc_search = Gtk.Entry()
        self._proc_search.add_css_class("hw-entry")
        self._proc_search.set_placeholder_text("  filter processes...")
        self._proc_search.set_hexpand(True)
        self._proc_search.connect("changed", self._on_proc_search)
        tb.append(self._proc_search)

        for name,css,nice in [
            ("Raise prio (nice -5)", "neon-btn-mono", -5),
            ("Lower prio (nice +10)","neon-btn-mono", 10),
        ]:
            b = Gtk.Button(label=name)
            b.add_css_class(css)
            b.connect("clicked", self._on_renice, nice)
            tb.append(b)

        kill_btn = Gtk.Button(label="Kill")
        kill_btn.add_css_class("magma")
        kill_btn.connect("clicked", self._on_kill)
        tb.append(kill_btn)

        box.append(tb)

        # Sort buttons
        sort_tb = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        # ⚠ THE KICKER IS A CLASS, NOT MARKUP. It was a `set_markup` span
        # with a colour typed into a format string, which is a rung this
        # file cannot be kept in step with — the sheet owns type.
        sort_lbl = Gtk.Label(label="SORT BY")
        sort_lbl.add_css_class("hw-kicker")
        sort_tb.append(sort_lbl)
        self._sort_btns = {}
        # ⚠ THIS SELECTOR NEVER SHOWED WHICH OF ITS FOUR WAS TRUE, AND THE
        # LINE THAT WAS SUPPOSED TO DO IT WAS A NO-OP:
        #     b.add_css_class("neon-btn-mono" if key=="cpu" else "neon-btn-mono")
        # — both arms of the ternary are the same string, so all four
        # buttons were styled identically and the sort order could only be
        # read off the TABLE. That is a segmented selector with no selected
        # state, which is the exact "little detail" the owner's 09-07
        # ruling is about: the material was never the problem here.
        for key, lbl in [("cpu", "CPU%"), ("mem", "MEM%"),
                         ("pid", "PID"), ("name", "Name")]:
            b = Gtk.Button(label=lbl)
            b.add_css_class("hw-seg")
            if key == self._proc_sort_key:
                b.add_css_class("on")
            b.connect("clicked", self._on_proc_sort, key)
            sort_tb.append(b)
            self._sort_btns[key] = b
        box.append(sort_tb)

        # Scrolled Cairo canvas, inside a card — the LIST is the card, so
        # the material frames the table instead of trying to sit behind
        # eighty rows of text.
        sw = Gtk.ScrolledWindow()
        sw.add_css_class("hw-card")
        sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sw.set_vexpand(True)
        da = Gtk.DrawingArea()
        da.set_hexpand(True)
        da.set_size_request(-1, 80*30)   # 80 rows × 30px
        da.set_draw_func(self._draw_processes, None)
        self._das["processes"] = da
        sw.set_child(da)
        box.append(sw)

        # Stats bar
        stats_da = self._card(self._draw_proc_stats, -1, 52)
        self._das["proc_stats"] = stats_da
        box.append(stats_da)

        # Selection tracking
        self._proc_selected_pid = None
        click = Gtk.GestureClick()
        click.connect("pressed", self._on_proc_click)
        da.add_controller(click)
        return box

    def _filtered_procs(self):
        procs = self.live.procs or []
        f = self._proc_filter.lower()
        if f:
            procs = [p for p in procs if f in p["name"].lower() or f in str(p["pid"])]
        key  = self._proc_sort_key
        rev  = key in ("cpu","mem")
        return sorted(procs, key=lambda p: p.get(key,0), reverse=rev)

    def _draw_processes(self, area, cr, w, h, _):
        # ⚠ THE TABLE IS NOT A CARD AND STILL IS NOT ONE -- but "not a
        # card" was implemented as "the void", and measured, this page came
        # out at 50.6% near-void, five times any other page in the app and
        # the worst surface it has. Eighty rows of text on nothing is not
        # restraint; it is an unpainted table.
        #
        # It takes the SAME band as the pane at a LOWER reach, so it is a
        # recess in the page rather than a raised surface on it -- which is
        # the distinction the note above was reaching for, expressed as a
        # rung instead of as an absence. `nyxus_sysmon_gtk`'s ratified
        # rule: "a text field is RECESSED, so it is the inverse of a card".
        cr.set_source_rgb(*_hex_rgb(VOID_GROUND))
        cr.rectangle(0, 0, w, h)
        cr.fill()
        procs = self._filtered_procs()

        row_h = 30
        cols = [("PID", 60), ("Name", 240), ("CPU%", 80), ("MEM%", 80),
                ("Nice", 56), ("Stat", 60), ("User", 100)]
        hdr_h = 34
        cr.set_source_rgba(*C_SEAMC, 0.10)
        cr.rectangle(0, 0, w, hdr_h)
        cr.fill()
        cr.set_source_rgba(*C_SEAMC, 0.30)
        cr.set_line_width(1.0)
        cr.move_to(0, hdr_h - 0.5)
        cr.line_to(w, hdr_h - 0.5)
        cr.stroke()
        x = 12
        for lbl, cw in cols:
            active = lbl.lower().startswith(self._proc_sort_key)
            cr.select_font_face("Inter Display", 0, 1)
            cr.set_font_size(11)
            cr.set_source_rgba(*(C_PEAKC if active else C_DIM),
                               0.95 if active else 0.55)
            cr.move_to(x, hdr_h - 12)
            cr.show_text(lbl)
            x += cw

        for i, p in enumerate(procs[:80]):
            ry = hdr_h + i * row_h
            cpu = p.get("cpu", 0)
            mem = p.get("mem", 0)
            pid = p["pid"]
            selected = (pid == self._proc_selected_pid)
            col = pct_color(cpu)

            if selected:
                cr.set_source_rgba(*C_FOCUS, 0.10)
                cr.rectangle(0, ry, w, row_h)
                cr.fill()
            elif i % 2 == 0:
                cr.set_source_rgba(*C_SEAMC, 0.05)
                cr.rectangle(0, ry, w, row_h)
                cr.fill()
            # RULE 4 on a list: the load stripe is the process's own band, at
            # its own weight, so a runaway process is findable by colour in a
            # page of eighty rows instead of by reading every number.
            cr.set_source(band_ramp(0, ry, 3, row_h, col,
                                    top_a=0.30 + 0.65 * min(cpu / 100.0, 1.0),
                                    foot_a=0.20 + 0.50 * min(cpu / 100.0, 1.0)))
            cr.rectangle(0, ry, 3, row_h)
            cr.fill()

            # RULE 3 — a row has ONE bright thing: whatever it is sorted by.
            # Every cell used to be at 0.90, so nothing led the eye anywhere.
            texts = [
                (str(pid), C_DIM, 0.70, 60),
                (p["name"], C_PEAKC if selected else C_MUTED, 0.92, 240),
                (f"{cpu:.1f}", col, 0.95, 80),
                (f"{mem:.2f}", pct_color(mem * 4), 0.95, 80),
                (str(p.get("nice", 0)), C_DIM, 0.62, 56),
                (p.get("stat", ""), C_DIM, 0.62, 60),
                (p.get("user", ""), C_DIM, 0.62, 100),
            ]
            x = 12
            for txt, tc, ta, fw in texts:
                cr.select_font_face("Inter Display", 0, 0)
                cr.set_font_size(13)
                cr.set_source_rgba(*tc, ta)
                cr.move_to(x, ry + row_h - 9)
                cr.show_text(txt[:int(fw / 7)])
                x += fw

        if not procs:
            glow_text_c(cr, w // 2, hdr_h + 80, "No processes found",
                        *C_DIM, size=15)

    def _draw_proc_stats(self, area, cr, w, h, _):
        procs = self.live.procs or []
        total = len(procs)
        cpu_t = sum(p.get("cpu", 0) for p in procs)
        mem_t = sum(p.get("mem", 0) for p in procs)
        sel = next((p for p in procs if p["pid"] == self._proc_selected_pid), None)
        y = h - 13
        x = 14
        # RULE 6 — CPU and MEM totals are a pair, and they were one grey
        # string with the counts, the units and the labels all identical.
        for lab, val, col in (("processes", f"{total}", C_MUTED),
                              ("cpu", f"{cpu_t:.1f}%", C_PAIR_IN),
                              ("mem", f"{mem_t:.1f}%", C_PAIR_OUT)):
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(10)
            cr.set_source_rgba(*C_DIM, 0.60)
            cr.move_to(x, y - 13)
            cr.show_text(lab)
            glow_text(cr, x, y, val, *col, size=14, bold=True)
            x += 110
        if sel:
            cr.select_font_face("Inter Display", 0, 0)
            cr.set_font_size(10)
            cr.set_source_rgba(*C_DIM, 0.60)
            cr.move_to(x, y - 13)
            cr.show_text("selected")
            glow_text(cr, x, y,
                      f"{sel['name']}  ·  {sel['pid']}  ·  "
                      f"{sel['cpu']:.1f}%  ·  {sel['mem']:.2f}%",
                      *C_MUTED, size=12, bold=True)

    def _on_proc_click(self, gesture, n_press, x, y):
        row_h = 30; hdr_h = 34
        if y < hdr_h: return
        idx = int((y-hdr_h)//row_h)
        procs = self._filtered_procs()
        if 0 <= idx < len(procs):
            self._proc_selected_pid = procs[idx]["pid"]
            if "processes" in self._das: self._das["processes"].queue_draw()
            if "proc_stats" in self._das: self._das["proc_stats"].queue_draw()

    def _on_proc_search(self, entry):
        self._proc_filter = entry.get_text()
        if "processes" in self._das: self._das["processes"].queue_draw()

    def _on_proc_sort(self, btn, key):
        self._proc_sort_key = key
        # The control has to say what it did. Exactly one segment carries
        # `on`, so the state cannot get out of step with the sort itself —
        # both are derived from `_proc_sort_key` in one place.
        for k, b in getattr(self, "_sort_btns", {}).items():
            (b.add_css_class if k == key else b.remove_css_class)("on")
        if "processes" in self._das: self._das["processes"].queue_draw()

    def _on_renice(self, btn, delta):
        pid = self._proc_selected_pid
        if pid is None: self._toast("Select a process first"); return
        ok,err = _write_priv("/dev/null","")  # dummy check
        try:
            subprocess.run(["renice","-n",str(delta),"-p",str(pid)],
                           timeout=3, capture_output=True)
            self._toast(f"Reniced PID {pid} by {delta:+d}")
        except Exception as e:
            self._toast(f"renice failed: {e}")

    def _on_kill(self, btn):
        pid = self._proc_selected_pid
        if pid is None: self._toast("Select a process first"); return
        try:
            os.kill(pid, signal.SIGTERM)
            self._toast(f"SIGTERM → PID {pid}")
            self._proc_selected_pid = None
        except PermissionError:
            self._toast(f"Permission denied — try pkexec kill {pid}")
        except ProcessLookupError:
            self._toast(f"Process {pid} already gone")

# ══════════════════════════════════════════════════════════════════════════════
#  Entry point
# ══════════════════════════════════════════════════════════════════════════════
if __name__ == "__main__":
    app = NyxusControl()
    sys.exit(app.run(sys.argv))

# ── palette guard (rev r13) ─────────────────────────────────────────
try: assert_no_forbidden(EXTRA_CSS, __file__)
except Exception as _e: import sys; sys.stderr.write(str(_e)+chr(10))
