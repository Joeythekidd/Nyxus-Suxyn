#!/usr/bin/env python3
"""
Nyxus Help — the book you can look a question up in, three weeks later.

WIP-461 / TRK-948 / TRK-958. This app is deliberately thin. The content
is the deliverable and it lives in `nyxus_help_content.py`; everything
here is a reader for it.

The signature object is an **open book**: two facing leaves around a
crease. Verso is the ice contents (grouped topics + search). Recto is
the page you read. That is not a settings list, not Notes' closed spine
(cylinder + index tabs), and not Reader's paper-on-a-void-desk.

Chrome is glacier ice (owner 2026-08-20), the same rungs Media locked.
Help has no destructive chrome, so no magma.

━━ WHAT IS REUSED RATHER THAN REBUILT ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Two things, both because the row that commissioned this app named them:

  * **Markdown → Pango** is `nyxus_notepad.md_to_pango`. Notepad has
    rendered the same subset since it shipped; a second renderer here would
    be a second set of rules for what a `**bold**` means, and this project
    has paid for "one fact, several copies" enough times already.
    Importing Notepad is safe: everything below its `if __name__ ==
    "__main__"` guard is definitions, so the import defines functions and
    does not open a window.
  * **The universal shortcut table** is `nyxus_appkit.UNIVERSAL` — the list
    AppKit itself binds in every app. The "How every NYXUS app behaves"
    topic carries a placeholder token and this module substitutes the real
    table at render time, so the book cannot fall out of step with the
    keys that are actually bound.

━━ HOW IT IS REACHED ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    nyxus-help                  the book, opened at the first topic
    nyxus-help <slug>           opened at that topic (deep link)
    nyxus-help --list           print every slug, one per line, and exit

`--list` exists so the deep-link vocabulary can be read without launching a
GTK application — a gate, a script or a person checking a link they are
about to add all want the same answer.

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import html
import logging
import math
import os
import sys

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gio, GLib, Gtk, Pango, PangoCairo  # noqa: E402

# The app layer ships beside this file on the ISO (/opt/nyxus) and is on
# sys.path already when run from a checkout. Both are tried, in that order.
for _d in (os.path.dirname(os.path.abspath(__file__)), "/opt/nyxus"):
    if _d not in sys.path:
        sys.path.insert(0, _d)

log = logging.getLogger("nyxus_help")

# ── the book ────────────────────────────────────────────────────────────
# Not guarded. Help without its content is not a degraded Help, it is an
# empty window with a sidebar, and failing loudly here is the honest
# outcome — the gate that pins the content would have to have been removed
# for this import to fail at all.
import nyxus_help_content as BOOK  # noqa: E402

from nyxus_glass import apply_glass, head_rule  # noqa: E402

# Glacier ice chrome (owner 2026-08-20). The rungs live in theme/accent.json
# `_paint_layers.glacier` and reach this file through `nyxus_palette`. Hover
# glacier[5], focus glacier[0]. Help has no destructive chrome, so no magma.
# `ICE_ELEVATED` is the leaf paper.

# ── THE SHARED MATERIAL, FOR THE CHROME AROUND THE BOOK ────────────────────
#
# ⚠ THE LEAF IS NOT TOUCHED BY ANY OF THIS, AND THAT IS DELIBERATE. On
# 2026-09-07 this seat routed `TopicRow`'s resting body through `draw_face`,
# photographed it against the pre-change binary on the owner's machine, and
# measured the contents rail PIXEL-IDENTICAL — 420 scanlines down one column,
# nothing differing by more than 4 of a possible 765. The rows already had a
# ground; the change was an inert second material path, and it was reverted.
# `LeafFace` — stacked outer leaves for thickness, an opaque ICE_ELEVATED
# body, a 14-step crease shade, a seam stroke and an ICE_PEAK crown on the top
# edge only — is among the deepest drawing in this build. A book page is not a
# card. Do not "fix" it.
#
# What the rail genuinely lacked was the thing Archive gained and the owner
# noticed the same night: A VALUE WITH A COLOUR BOUND TO IT. See `_body_share`.
try:
    from nyxus_appkit import (  # noqa: E402
        draw_face as _draw_face, load_colour as _load_colour,
        PAIR_IN as _PAIR_IN, PAIR_OUT as _PAIR_OUT,
    )
    _HAVE_FACE = True
except Exception:                                     # pragma: no cover
    _HAVE_FACE = False
    # The two directional rungs and the resting load colour, resolved from
    # the palette if it is there and only typed if it is not — one literal
    # doing the work of three, for the same reason as the block below.
    try:
        from nyxus_palette import TEAL_GLOW as _PAIR_IN
    except Exception:
        _PAIR_IN = "#5cc6ea"
    _PAIR_OUT = _PAIR_IN

    def _load_colour(_p):
        return _PAIR_IN

    def _draw_face(cr, x, y, w, h, *, radius=14.0, ground="elevated",
                   on="surface", seam=None, seam_alpha=0.90, crown=0.32,
                   tint=None, glaze=0.30):
        return None

try:
    from nyxus_palette import (
        WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, VOID, ELEVATED, GLACIER,
        FONT_UI, FONT_MONO, rgba_str, assert_no_forbidden, install_hud_css,
    )
    # ── THE ICE RUNGS ARE THE GLACIER LADDER, NOT A SECOND COPY OF IT ──
    # TRK-3935. The literals above were transcribed out of accent.json by
    # hand, which is how a palette becomes decorative: move
    # `GLACIER_PRIMARY` and this app stays on the old ladder, silently, for
    # as long as nobody photographs the two side by side. They are the
    # degrade path for a machine with no palette module now — the one case
    # where a literal is the only thing that can be written — and
    # `nyxus_palette` is the source whenever there is one.
    ICE_FOCUS = GLACIER[0]
    ICE_NAV = GLACIER[1]
    ICE_DEEP = GLACIER[3]
    ICE_SEAM = GLACIER[4]
    ICE_HOVER = GLACIER[5]
    ICE_PEAK = GLACIER[6]
    ICE_ELEVATED = ELEVATED
    ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)
except Exception:                                     # pragma: no cover
    # ⚠ THE ONLY PLACE IN THIS FILE A COLOUR MAY BE TYPED, AND IT IS A
    # SKELETON, NOT A COPY OF THE PALETTE. TRK-3935. These literals used to
    # sit at module level and BE this app's real source of colour, with
    # `nyxus_palette` merely agreeing with them — which is how a palette
    # becomes decorative and thirty apps drift apart one hex at a time.
    #
    # What is left is the handful of rungs a window cannot be drawn without.
    # The intermediate rungs are NOT re-typed: they collapse onto the
    # nearest rung that IS here, so a machine with no palette gets a flatter
    # window — the failure mode these files already name as the right one —
    # rather than a second, stale ladder that looks authoritative.
    ICE_FOCUS = "#7fe8ff"     # glacier[0]
    ICE_SEAM = "#4f7fa6"      # glacier[4]
    ICE_HOVER = "#b7e6f2"     # glacier[5]
    ICE_PEAK = "#eefcff"      # glacier[6]
    VOID = "#020506"
    ICE_NAV = ICE_DEEP = ICE_SEAM
    ICE_ELEVATED = VOID       # the leaf paper, flattened onto the ground
    ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)
    WHITE_OFF = ICE_PEAK
    GREY_LIGHT = ICE_HOVER
    GREY_TERTIARY = ICE_SEAM
    FONT_UI = "Inter"
    FONT_MONO = "JetBrains Mono"

    def rgba_str(h: str, a: float = 1.0) -> str:
        h = h.lstrip("#")
        return (f"rgba({int(h[0:2], 16)}, "
                f"{int(h[2:4], 16)}, "
                f"{int(h[4:6], 16)}, {a})")

    def assert_no_forbidden(text: str, source: str = "<inline>") -> None:
        return None

    def install_hud_css(css: str) -> bool:
        return False

GLib.set_application_name("Nyxus Help")
GLib.set_prgname("nyxus-help")

# ── the renderer, borrowed ──────────────────────────────────────────────
try:
    from nyxus_notepad import md_to_pango as _md_to_pango
    _RENDERER = "nyxus_notepad.md_to_pango"
except Exception as _e:                              # pragma: no cover
    # A reader that shows the raw Markdown is still a reader. Losing the
    # formatting is a bad day; losing the words would be a broken app.
    log.warning("md_to_pango unavailable (%s) — falling back to plain text", _e)

    def _md_to_pango(src: str) -> str:
        return html.escape(src, quote=False)

    _RENDERER = "plain-text fallback"


APP_ID = "io.nyxus.Help"

#: The page Help opens on when no topic was named on the command line.
#: Declared in nyxus_app_specs as `help.start_topic` and marked live —
#: gate 13uq holds this literal and that declaration to the same value, so
#: Settings can never show a default the app does not use.
DEFAULT_START_TITLE = "What am I looking at?"


def start_slug() -> str:
    """The topic to open on, from the user's preference.

    Stored as the topic TITLE rather than its slug, because the Settings
    control is a list of choices a person reads. A title that no longer
    exists — a topic renamed under a saved preference — falls back to the
    first page rather than opening an empty window.
    """
    try:
        from nyxus_appkit import pref
        want = pref("help", "start_topic", DEFAULT_START_TITLE)
    except Exception as e:                           # pragma: no cover
        log.warning("start_topic preference unreadable: %s", e)
        want = DEFAULT_START_TITLE
    for t in BOOK.TOPICS:
        if t.title == want:
            return t.slug
    return BOOK.TOPICS[0].slug


def topic_folio(topic) -> int:
    """1-based page number in the bound book, stable across search."""
    try:
        return list(BOOK.TOPICS).index(topic) + 1
    except ValueError:
        return 0


_SHARE_CACHE: dict = {}


def _body_share(topic) -> float:
    """Rule 4 · HELP'S HONEST MAGNITUDE: how long this page is to read.

    Archive binds colour to file size. The question this had to answer is what
    the equivalent VALUE is here, and the answer had to be something the
    content actually generates rather than a colour invented to satisfy a
    rule. Three candidates were considered against the data:

      · read / unread — `Topic` has no such field and nothing in the book
        records it (`__slots__` is slug, title, category, summary, keywords,
        body). Inventing a store for it would be a feature, not a depth pass.
      · search-match strength — real, but only while a search is running, and
        `search()` grades it in TWO steps (title hit before body hit), which
        is a PAIR, not a magnitude. It is rule 6's, and it is taken there.
      · LENGTH OF THE PAGE — real, continuous, different for every topic,
        generated by the book itself, and useful: it answers "is this a
        one-line answer or a wall of text" before you click.

    So the load rung here means READING WEIGHT, and it is the same sentence
    Archive's pill says about a member: this is the heavy one.

    Returned as a percent of the longest topic in the book, which is the
    denominator that makes the whole ladder visible — an absolute byte count
    would put every help page in the calm band and the colour would say
    nothing.
    """
    body = getattr(topic, "body", "") or ""
    if not _SHARE_CACHE:
        try:
            longest = max((len(t.body or "") for t in BOOK.TOPICS), default=0)
        except Exception:                             # pragma: no cover
            longest = 0
        _SHARE_CACHE["max"] = longest
    longest = _SHARE_CACHE.get("max", 0)
    if not longest:
        return 0.0
    return max(0.0, min(100.0, 100.0 * len(body) / longest))


def ice_rgba(h: str, a: float = 1.0) -> tuple[float, float, float, float]:
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0,
            int(h[2:4], 16) / 255.0,
            int(h[4:6], 16) / 255.0, a)


def _ice_css(angle: str = "135deg") -> str:
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"


def _leaf_path(cr, x: float, y: float, w: float, h: float, r: float,
               *, gutter_left: bool) -> None:
    """One open-book leaf: square on the crease, rounded on the outer edge.

    Recto (`gutter_left=True`) is bound on the left. Verso is bound on the
    right. That is the spread, not Notes' closed cylinder.
    """
    r = min(r, w / 2.0, h / 2.0)
    cr.new_path()
    if gutter_left:
        cr.move_to(x, y)
        cr.line_to(x + w - r, y)
        cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
        cr.line_to(x + w, y + h - r)
        cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
        cr.line_to(x, y + h)
        cr.close_path()
    else:
        cr.move_to(x + r, y)
        cr.line_to(x + w, y)
        cr.line_to(x + w, y + h)
        cr.line_to(x + r, y + h)
        cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
        cr.line_to(x, y + r)
        cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
        cr.close_path()


def _round_rect(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    r = min(r, w / 2.0, h / 2.0)
    cr.new_path()
    cr.move_to(x + r, y)
    cr.line_to(x + w - r, y)
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.line_to(x + w, y + h - r)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.line_to(x + r, y + h)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.line_to(x, y + r)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


# Class-only selectors (and descendant selectors with a space) on purpose.
# Item 22 ratchets NEW `button.*` / `window` / `headerbar` APPLICATION
# rules against gtk.css — Media learned this on TRK-937.
EXTRA_CSS = f"""
/* ⚠ NO DRAWN GROUND. TRK-3931. A `.help-desk` rule painted a derived
 * `nyxus_bench` field across this region to drive down a retired
 * near-void metric. The owner's ruling: the widgets' FLAT dark ground
 * IS the theme, one shared material, nobody paints a field. The region
 * now shows the shared glass and the colour lives in the controls. */
.help-kicker {{
    font-family: "{FONT_MONO}";
    font-size: 11px;
    font-weight: 700;
    color: {GREY_TERTIARY};
    letter-spacing: 0.28em;
}}
.help-wordmark {{
    font-family: "{FONT_UI}";
    font-size: 15px;
    font-weight: 700;
    color: {WHITE_OFF};
    letter-spacing: 0.04em;
}}
.headrule {{ background-image: {_ice_css("90deg")}; min-height: 2px; }}
.help-leaf-content {{
    background-color: transparent;
}}
.help-spread scrolledwindow {{
    background-color: transparent;
    border: none;
}}
.help-search {{
    margin: 8px 4px 6px 4px;
    background-color: {rgba_str(VOID, 0.40)};
    /* Structure recedes. The focus rule below already lifts this to the
       accent when it is the thing you are using, which is the whole point of
       having an accent. */
    border: 1px solid {rgba_str(ICE_SEAM, 0.45)};
    border-radius: 10px;
    color: {WHITE_OFF};
    min-height: 34px;
}}
.help-search:focus {{ border-color: {ICE_FOCUS}; }}
.help-cat {{
    /* A section LABEL, not a heading — it names a group and then gets out of
       the way. Glacier here put the rail's quietest text at the same weight
       as its loudest. */
    color: {GREY_TERTIARY};
    font-size: 11px;
    font-weight: bold;
    letter-spacing: 1px;
    padding: 12px 10px 2px 10px;
}}
.help-topics {{
    background-color: transparent;
}}
.help-topics row {{
    background-color: transparent;
    padding: 0;
    min-height: 0;
}}
.help-topics row:hover,
.help-topics row:selected,
.help-topics row:selected:hover {{
    background-color: transparent;
    box-shadow: none;
}}
.help-body {{
    color: {GREY_LIGHT};
    font-family: "{FONT_UI}";
    font-size: 14px;
}}
.help-empty {{
    color: {GREY_TERTIARY};
    font-size: 15px;
    padding: 18px 10px;
}}
"""

assert_no_forbidden(EXTRA_CSS, "nyxus_help.py EXTRA_CSS")


def appkit_shortcut_markdown() -> str:
    """AppKit's own universal table, as Markdown list items.

    Read from `nyxus_appkit.UNIVERSAL` — the list AppKit binds — so the
    page cannot claim a key that is not bound. If AppKit cannot be
    imported the topic says so rather than inventing four rows.
    """
    try:
        from nyxus_appkit import UNIVERSAL
    except Exception as e:                           # pragma: no cover
        log.warning("nyxus_appkit unavailable (%s)", e)
        return ("*(The shortcut table could not be read from AppKit on this "
                "system.)*")
    lines = []
    for _group, keys in UNIVERSAL:
        for k in keys:
            lines.append("* **%s** — %s" % (k.accel, k.what))
    return "\n".join(lines) if lines else \
        "*(AppKit declares no universal shortcuts on this system.)*"


_LIST_START = ("* ", "- ", "+ ")


def _reflow(src: str) -> str:
    """Join a paragraph's source lines into one, so the window wraps it.

    The book is authored at 72 columns because that is how a source file
    stays reviewable. `md_to_pango` renders line for line — Notepad's
    preview is a preview of a file, and preserving the author's line breaks
    is right there — so without this a 980px-wide Help window would show
    72-column text with a ragged edge and orphan words on their own line.
    Caught on the first headless proof round, on screen.

    Everything that is structural keeps its own line: headings, rules,
    blank lines, fenced code, block quotes, and the first line of each list
    item. A list item's continuation lines fold into the item, which is what
    an indented wrap in the source means.
    """
    out, buf = [], []
    fenced = False

    def flush():
        if buf:
            out.append(" ".join(buf))
            buf.clear()

    for raw in src.splitlines():
        stripped = raw.strip()
        if stripped.startswith("```"):
            flush()
            fenced = not fenced
            out.append(raw)
            continue
        if fenced:
            out.append(raw)
            continue
        if not stripped:
            flush()
            out.append("")
            continue
        if stripped.startswith("#") or stripped.startswith(">") \
                or set(stripped) <= set("-*_ ") and len(stripped) >= 3:
            flush()
            out.append(raw)
            continue
        is_item = stripped[:2] in _LIST_START or (
            stripped[:1].isdigit() and ". " in stripped[:4])
        if is_item:
            flush()
            buf.append(raw.rstrip())
            continue
        if buf and buf[0].strip()[:2] in _LIST_START:
            # A continuation of the list item above: keep the item's own
            # indent, drop the wrap's.
            buf.append(stripped)
            continue
        buf.append(stripped)
    flush()
    return "\n".join(out)


def render_body(topic) -> str:
    """A topic's Markdown, token-substituted, as Pango markup.

    The leading `# <title>` is dropped when it repeats the topic's own
    title, because the page already prints the title and its summary above
    this. The heading stays in the source on purpose — each body is
    self-contained Markdown, readable outside this app — and the first
    headless proof round is what caught the doubled heading on screen.
    """
    src = topic.body
    if BOOK.APPKIT_TOKEN in src:
        src = src.replace(BOOK.APPKIT_TOKEN, appkit_shortcut_markdown())
    head = "# %s" % topic.title
    if src.startswith(head):
        src = src[len(head):].lstrip("\n")
    return _md_to_pango(_reflow(src))


# ── THE LEAF'S OWN GEOMETRY, DECLARED ONCE ──────────────────────────────
# `_stack_leaf` puts the widget column ON TOP of the Cairo leaf, in one grid
# cell. Nothing in GTK makes the column avoid what the leaf paints, so the
# only thing keeping the two apart is the column's bottom margin — and the
# margin was a hand-picked number (22 on the verso, 28 on the recto) while
# the folio's band is computed from the font. They disagreed, so the last
# thing in the topic list was drawn straight through the folio: the shipped
# leaf renders "YOUR MACHINE" character-for-character over "CONTENTS"
# (docs proof render-scratch/help-before-crop.png).
#
# So the two numbers `LeafFace._draw` uses to place the folio live HERE, and
# both the drawing and the layout read them. A margin derived from the same
# constants as the paint cannot drift away from it.
LEAF_PAD = 6.0      # the leaf's inset inside its drawing area, every side
FOLIO_GAP = 10.0    # baseline gap between the folio and the leaf's bottom
FOLIO_CLEAR = 6.0   # breathing room between the folio and the content above

_FOLIO_BAND = 0


def folio_band() -> int:
    """Pixels a page must keep clear at its bottom for the folio.

    Measured, not guessed: the folio is FONT_MONO at 10pt, and its line
    height changes with the font actually installed. Falls back to a
    conservative 14px line if Pango cannot be reached before the first
    window is realised.
    """
    global _FOLIO_BAND
    if _FOLIO_BAND:
        return _FOLIO_BAND
    line = 14
    try:
        ctx = PangoCairo.FontMap.get_default().create_context()
        lay = Pango.Layout.new(ctx)
        d = Pango.FontDescription()
        d.set_family(FONT_MONO)
        d.set_size(int(10.0 * Pango.SCALE))
        lay.set_font_description(d)
        # Both folios in one measurement — "CONTENTS" on the verso and the
        # "n / 23" page count on the recto — so the band fits the taller.
        lay.set_text("CONTENTS 0 / 00", -1)
        line = max(line, lay.get_pixel_size()[1])
    except Exception:                                   # pragma: no cover
        pass
    _FOLIO_BAND = int(LEAF_PAD + FOLIO_GAP + line + FOLIO_CLEAR)
    return _FOLIO_BAND


def _stack_leaf(face: Gtk.Widget, content: Gtk.Widget) -> Gtk.Grid:
    """Cairo leaf behind the widgets. Opaque object, not a veil on top."""
    grid = Gtk.Grid()
    grid.add_css_class("help-leaf")
    grid.set_hexpand(True)
    grid.set_vexpand(True)
    for w in (face, content):
        w.set_hexpand(True)
        w.set_vexpand(True)
        w.set_halign(Gtk.Align.FILL)
        w.set_valign(Gtk.Align.FILL)
    grid.attach(face, 0, 0, 1, 1)
    grid.attach(content, 0, 0, 1, 1)
    return grid


class LeafFace(Gtk.DrawingArea):
    """One page of the open spread. Elevated paper, crease on the bind."""

    def __init__(self, side: str) -> None:
        super().__init__()
        self._side = side  # "verso" | "recto"
        self._folio = ""
        self.set_can_target(False)
        self.set_content_width(1)
        self.set_content_height(1)
        self.add_css_class("help-leaf-face")
        self.set_draw_func(self._draw)

    def set_folio(self, text: str) -> None:
        if text == self._folio:
            return
        self._folio = text
        self.queue_draw()

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 8 or height <= 8:
            return
        verso = self._side == "verso"
        outer, gutter = 8.0, 1.5
        if verso:
            x = outer
            w = max(16.0, width - outer - gutter)
        else:
            x = gutter
            w = max(16.0, width - outer - gutter)
        y, h = LEAF_PAD, max(16.0, height - 2.0 * LEAF_PAD)
        r = 11.0
        # Stacked leaves on the OUTER edge — thickness, not a second rail.
        for i, a in enumerate((0.28, 0.50)):
            d = (2 - i) * 2.4
            if verso:
                _leaf_path(cr, x - d, y + d * 0.18, w, h - d * 0.36, r,
                           gutter_left=False)
            else:
                _leaf_path(cr, x + d, y + d * 0.18, w, h - d * 0.36, r,
                           gutter_left=True)
            cr.set_line_width(1.0)
            cr.set_source_rgba(*ice_rgba(ICE_SEAM, a))
            cr.stroke()
        _leaf_path(cr, x, y, w, h, r, gutter_left=not verso)
        cr.set_source_rgba(*ice_rgba(ICE_ELEVATED, 1.0))
        cr.fill()
        # Crease shade — depth into the bind, not a full-surface wash.
        shade_w = min(28.0, w * 0.18)
        cr.save()
        _leaf_path(cr, x, y, w, h, r, gutter_left=not verso)
        cr.clip()
        steps = 14
        for i in range(steps):
            a = 0.38 * (1.0 - i / steps)
            if verso:
                cr.rectangle(x + w - shade_w + i * (shade_w / steps),
                             y, shade_w / steps + 0.6, h)
            else:
                cr.rectangle(x + i * (shade_w / steps),
                             y, shade_w / steps + 0.6, h)
            cr.set_source_rgba(*ice_rgba(VOID, a))
            cr.fill()
        cr.restore()
        _leaf_path(cr, x, y, w, h, r, gutter_left=not verso)
        cr.set_line_width(1.0)
        cr.set_source_rgba(*ice_rgba(ICE_SEAM, 0.90))
        cr.stroke()
        # Peak crown — the leaf's top edge catching light.
        cr.save()
        _leaf_path(cr, x, y, w, h, r, gutter_left=not verso)
        cr.clip()
        if verso:
            cr.move_to(x + r, y + 1.0)
            cr.line_to(x + w - 2.0, y + 1.0)
        else:
            cr.move_to(x + 2.0, y + 1.0)
            cr.line_to(x + w - r, y + 1.0)
        cr.set_line_width(1.0)
        cr.set_source_rgba(*ice_rgba(ICE_PEAK, 0.40))
        cr.stroke()
        cr.restore()
        if not self._folio:
            return
        layout = PangoCairo.create_layout(cr)
        desc = Pango.FontDescription()
        desc.set_family(FONT_MONO)
        desc.set_size(int(10.0 * Pango.SCALE))
        layout.set_font_description(desc)
        layout.set_text(self._folio, -1)
        tw, th = layout.get_pixel_size()
        if verso:
            tx = x + 14.0
        else:
            tx = x + w - tw - 16.0
        ty = y + h - th - FOLIO_GAP
        cr.set_source_rgba(*ice_rgba(ICE_SEAM, 0.95))
        cr.move_to(tx, ty)
        PangoCairo.show_layout(cr, layout)


class Gutter(Gtk.DrawingArea):
    """The open-book crease. A valley, not Notes' stitched cylinder."""

    def __init__(self) -> None:
        super().__init__()
        self.set_content_width(14)
        self.set_hexpand(False)
        self.set_vexpand(True)
        self.set_can_target(False)
        self.add_css_class("help-gutter")
        self.set_draw_func(self._draw)

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 0 or height <= 0:
            return
        cx = width / 2.0
        y0, y1 = 8.0, height - 8.0
        cr.rectangle(cx - 1.7, y0, 3.4, max(4.0, y1 - y0))
        cr.set_source_rgba(*ice_rgba(VOID, 1.0))
        cr.fill()
        cr.set_line_width(1.2)
        cr.set_source_rgba(*ice_rgba(ICE_SEAM, 0.90))
        cr.move_to(cx - 2.5, y0 + 2.0)
        cr.line_to(cx - 2.5, y1 - 2.0)
        cr.stroke()
        cr.move_to(cx + 2.5, y0 + 2.0)
        cr.line_to(cx + 2.5, y1 - 2.0)
        cr.stroke()
        cr.set_line_width(1.0)
        cr.set_source_rgba(*ice_rgba(ICE_PEAK, 0.22))
        cr.move_to(cx, y0 + 4.0)
        cr.line_to(cx, y1 - 4.0)
        cr.stroke()


class TopicRow(Gtk.ListBoxRow):
    """One contents line — title, dotted leader, folio. Not a settings row."""

    def __init__(self, topic, needle: str = "") -> None:
        super().__init__()
        self.topic = topic
        # Rule 6 · the search grades a hit in TWO steps and the list threw the
        # grade away. `search()` sorts title matches ahead of body matches for
        # exactly the reason its docstring gives — someone typing "wallpaper"
        # wants the wallpaper page, not the four pages that mention one — and
        # then every row looked identical, so the ranking was invisible and you
        # had to trust the order. A title hit and a body-only hit are the
        # crate's dirs-and-files: paired opposites, one family, two rungs.
        self._needle = (needle or "").strip().lower()
        self.add_css_class("help-topic")
        area = Gtk.DrawingArea()
        area.set_can_target(False)
        area.set_content_height(46)
        area.set_hexpand(True)
        area.set_draw_func(self._draw)
        self._area = area
        self.set_child(area)
        self.connect("state-flags-changed", lambda *_a: self._area.queue_draw())

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 8 or height <= 8:
            return
        flags = self.get_state_flags()
        selected = bool(self.is_selected()
                        or flags & Gtk.StateFlags.SELECTED)
        hover = bool(flags & Gtk.StateFlags.PRELIGHT)
        kbd = bool(flags & Gtk.StateFlags.FOCUSED)
        pad = 2.0
        if selected:
            _round_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, 7.0)
            cr.set_source_rgba(*ice_rgba(ICE_FOCUS, 0.14))
            cr.fill()
            _round_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, 7.0)
            cr.set_line_width(1.6 if kbd else 1.2)
            cr.set_source_rgba(*ice_rgba(ICE_FOCUS, 0.95))
            cr.stroke()
        elif hover or kbd:
            _round_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, 7.0)
            if hover:
                cr.set_source_rgba(*ice_rgba(ICE_HOVER, 0.10))
                cr.fill()
            _round_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, 7.0)
            cr.set_line_width(1.6 if kbd else 1.0)
            cr.set_source_rgba(*ice_rgba(ICE_FOCUS if kbd else ICE_HOVER, 0.95))
            cr.stroke()
        folio = "%d" % topic_folio(self.topic)
        fl = PangoCairo.create_layout(cr)
        fd = Pango.FontDescription()
        fd.set_family(FONT_MONO)
        fd.set_size(int(10.0 * Pango.SCALE))
        fl.set_font_description(fd)
        fl.set_text(folio, -1)
        fw, fh = fl.get_pixel_size()
        # The pill's box is measured HERE, before the title and the dotted
        # leader are laid out, because both of them are clipped to the space
        # left of it. Computing it after the leader is what made the first
        # draft run the dots underneath the badge.
        pill_w = fw + 20.0
        pill_x = width - 12.0 - pill_w
        # ⚠ ONE BRIGHT THING PER LIST. Unselected titles were ICE_HOVER —
        # glacier — so all twenty-three rows were the accent at once and the
        # accent said nothing. Titles are TEXT, so they take the text ladder;
        # only the selected row keeps the accent, which is what makes it read
        # as selected instead of as one more teal line among many.
        title_h = ICE_PEAK if selected else WHITE_OFF
        tl = PangoCairo.create_layout(cr)
        td = Pango.FontDescription()
        td.set_family(FONT_UI)
        td.set_weight(Pango.Weight.BOLD if selected else Pango.Weight.SEMIBOLD)
        td.set_size(int(12.5 * Pango.SCALE))
        tl.set_font_description(td)
        tl.set_ellipsize(Pango.EllipsizeMode.END)
        left = 10.0
        folio_x = (pill_x + 10.0) if _HAVE_FACE else (width - fw - 12.0)
        leader_stop = (pill_x if _HAVE_FACE else folio_x) - 8.0
        tl.set_width(int(max(40.0, leader_stop - left - 18.0) * Pango.SCALE))
        tl.set_text(self.topic.title, -1)
        tw, th = tl.get_pixel_size()
        sl = PangoCairo.create_layout(cr)
        sd = Pango.FontDescription()
        sd.set_family(FONT_UI)
        sd.set_size(int(10.5 * Pango.SCALE))
        sl.set_font_description(sd)
        sl.set_ellipsize(Pango.EllipsizeMode.END)
        sl.set_width(int(max(40.0, leader_stop - left - 8.0) * Pango.SCALE))
        sl.set_text(self.topic.summary, -1)
        ty = 6.0
        cr.set_source_rgba(*ice_rgba(title_h, 1.0))
        cr.move_to(left, ty)
        PangoCairo.show_layout(cr, tl)
        # Dotted leader — a contents page, not a breadcrumb pip.
        dot_y = ty + th * 0.62
        dot_x = left + tw + 6.0
        while dot_x < leader_stop:
            cr.arc(dot_x, dot_y, 0.85, 0, 2 * math.pi)
            cr.set_source_rgba(*ice_rgba(ICE_SEAM, 0.70))
            cr.fill()
            dot_x += 5.0
        # ── THE FOLIO IS AN OBJECT NOW, AND IT CARRIES A VALUE ────────────
        #
        # Rules 4, 5 and 7 at once, and the same three the owner picked out of
        # Archive the same night ("colors on key places"). It was a bare
        # GREY_TERTIARY digit painted onto the leaf: no ground, no light, and
        # saying only what the sort order already said.
        #
        #   rule 7 · its own ground, one rung OFF the leaf. `surface` under
        #            the leaf's `elevated`, so it reads as a recess milled
        #            into the paper — the same direction as Archive's size
        #            pill, because two badges in one build must be one object.
        #   rule 4 · filled at `load_colour(_body_share(topic))`, so a long
        #            page runs warm and you know the weight of a topic before
        #            you open it.
        #   rule 5 · that fill is a METER, not a wash: it stops at the page's
        #            share of the longest topic, so the pill is also a little
        #            bar chart of the book.
        #
        # ⚠ The DIGIT stays on the text ladder. The pill is the loud element;
        # the number inside it is an index and must not shout (rule 3, and the
        # note above about twenty-three rows all wearing the accent at once).
        share = _body_share(self.topic)
        load = _load_colour(share)
        pill_w = fw + 20.0
        pill_h = min(height - 10.0, fh + 9.0)
        pill_x = width - 12.0 - pill_w
        pill_y = ty + max(0.0, (th - pill_h) / 2.0)
        if _HAVE_FACE and pill_h > 6.0 and pill_w > 10.0:
            prad = pill_h / 2.0
            # Rule 6 · during a search the seam grades the hit: a TITLE match
            # takes PAIR_IN, a body-only match PAIR_OUT. Not during idle
            # browsing, where there is no relevance to report and a graded
            # seam would be decoration.
            if self._needle and self._needle in (self.topic.title or "").lower():
                pseam, pseam_a = _PAIR_IN, 0.95
            elif self._needle:
                pseam, pseam_a = _PAIR_OUT, 0.80
            else:
                pseam, pseam_a = (ICE_FOCUS, 0.95) if selected else (ICE_SEAM, 0.55)
            _draw_face(cr, pill_x, pill_y, pill_w, pill_h, radius=prad,
                       ground="surface", on="elevated",
                       seam=pseam, seam_alpha=pseam_a,
                       crown=0.42 if selected else 0.22, glaze=0.16)
            if share > 0.0:
                cr.save()
                _round_rect(cr, pill_x, pill_y, pill_w, pill_h, prad)
                cr.clip()
                cr.set_source_rgba(*ice_rgba(load, 0.30))
                cr.rectangle(pill_x, pill_y, pill_w * (share / 100.0), pill_h)
                cr.fill()
                cr.restore()
            folio_x = pill_x + 10.0
        cr.set_source_rgba(*ice_rgba(ICE_FOCUS if selected else GREY_TERTIARY,
                                     1.0 if selected else 0.78))
        cr.move_to(folio_x, ty + max(0.0, (th - fh) / 2.0))
        PangoCairo.show_layout(cr, fl)
        cr.set_source_rgba(*ice_rgba(GREY_TERTIARY, 1.0))
        cr.move_to(left, ty + th + 2.0)
        PangoCairo.show_layout(cr, sl)


class CategoryRow(Gtk.ListBoxRow):
    """A non-selectable heading between groups of topics."""

    def __init__(self, name: str) -> None:
        super().__init__()
        self.topic = None
        self._name = name.upper()
        self.set_activatable(False)
        self.set_selectable(False)
        # ── THE SECTION DIVIDER, WHICH DID NOT EXIST ──────────────────────
        # This was a bare uppercase label and nothing else, so the book's
        # sections were separated by whitespace alone: on the leaf, "START
        # HERE" and "EVERYDAY" sat at the same value as the twenty-three rows
        # under them, and the rail had no visible structure between the search
        # box and the bottom of the list. A heading is not a card and must not
        # become one — it gets a RULE, which is what a printed contents page
        # actually uses: a lit hairline with a peak crown running out from the
        # label to the leaf's edge, drawn ABOVE the text baseline so it reads
        # as a divider rather than an underline.
        area = Gtk.DrawingArea()
        area.set_can_target(False)
        area.set_content_height(30)
        area.set_hexpand(True)
        area.set_draw_func(self._draw)
        self.set_child(area)
        return

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 8 or height <= 8:
            return
        lay = PangoCairo.create_layout(cr)
        d = Pango.FontDescription()
        d.set_family(FONT_MONO)
        d.set_weight(Pango.Weight.BOLD)
        d.set_size(int(9.5 * Pango.SCALE))
        lay.set_font_description(d)
        lay.set_text(self._name, -1)
        lw, lh = lay.get_pixel_size()
        left = 10.0
        base = height - lh - 5.0
        cr.set_source_rgba(*ice_rgba(ICE_HOVER, 0.92))
        cr.move_to(left, base)
        PangoCairo.show_layout(cr, lay)
        # The rule: seam under a peak highlight, the two-line edge that makes
        # the shell's panes read as objects, at the smallest scale it works.
        x0 = left + lw + 8.0
        x1 = width - 8.0
        if x1 > x0 + 6.0:
            y = base + lh * 0.52
            cr.set_line_width(1.0)
            cr.set_source_rgba(*ice_rgba(ICE_SEAM, 0.55))
            cr.move_to(x0, y)
            cr.line_to(x1, y)
            cr.stroke()
            cr.set_source_rgba(*ice_rgba(ICE_PEAK, 0.10))
            cr.move_to(x0, y - 1.0)
            cr.line_to(x1, y - 1.0)
            cr.stroke()


class HelpWindow(Adw.ApplicationWindow):

    def __init__(self, app: Adw.Application, open_at: str = "") -> None:
        super().__init__(application=app, title="Nyxus Help")
        self.set_default_size(1020, 720)

        self._rows = []

        # ── verso: contents of the open book ──
        self.verso_face = LeafFace("verso")
        self.verso_face.set_folio("CONTENTS")

        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        brand.set_margin_top(6)
        brand.set_margin_start(4)
        brand.set_margin_end(4)
        kicker = Gtk.Label(label="HELP", xalign=0.0)
        kicker.add_css_class("help-kicker")
        kicker.add_css_class("nyx-no-scramble")
        word = Gtk.Label(label="Nyxus Suxyn", xalign=0.0)
        word.add_css_class("help-wordmark")
        word.add_css_class("nyx-no-scramble")
        brand.append(kicker)
        brand.append(word)

        self.search = Gtk.SearchEntry()
        self.search.set_placeholder_text("Find a topic")
        self.search.add_css_class("help-search")
        self.search.connect("search-changed", self._on_search)

        self.list = Gtk.ListBox()
        self.list.add_css_class("help-topics")
        self.list.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self.list.set_show_separators(False)
        self.list.connect("row-selected", self._on_row)
        side_scroll = Gtk.ScrolledWindow(vexpand=True)
        side_scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        side_scroll.set_child(self.list)

        verso_col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        verso_col.add_css_class("help-leaf-content")
        verso_col.set_margin_top(10)
        # Derived, never typed: 22 here ended 7px INSIDE the folio's band and
        # the topic list painted over "CONTENTS". See folio_band().
        verso_col.set_margin_bottom(folio_band())
        verso_col.set_margin_start(16)
        verso_col.set_margin_end(10)
        verso_col.append(brand)
        verso_col.append(self.search)
        verso_col.append(side_scroll)
        verso = _stack_leaf(self.verso_face, verso_col)
        verso.set_hexpand(False)
        verso.set_size_request(304, -1)

        # ── recto: the page you read ──
        self.recto_face = LeafFace("recto")

        self.page = Gtk.Label(xalign=0.0, yalign=0.0)
        self.page.set_use_markup(True)
        self.page.set_wrap(True)
        self.page.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
        self.page.set_selectable(True)
        self.page.add_css_class("help-body")

        clamp = Adw.Clamp(maximum_size=620, tightening_threshold=480)
        clamp.set_margin_top(8)
        clamp.set_margin_bottom(8)
        clamp.set_margin_start(6)
        clamp.set_margin_end(6)
        clamp.set_child(self.page)

        self.page_scroll = Gtk.ScrolledWindow(hexpand=True, vexpand=True)
        self.page_scroll.set_policy(Gtk.PolicyType.NEVER,
                                    Gtk.PolicyType.AUTOMATIC)
        self.page_scroll.set_child(clamp)

        recto_col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        recto_col.add_css_class("help-leaf-content")
        recto_col.set_margin_top(16)
        # Same band on the recto, where the folio is the "n / 23" page count.
        # 28 cleared it by 1px at this font — a tie, not a margin.
        recto_col.set_margin_bottom(folio_band())
        recto_col.set_margin_start(18)
        recto_col.set_margin_end(20)
        recto_col.append(self.page_scroll)
        recto = _stack_leaf(self.recto_face, recto_col)

        spread = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=0)
        spread.add_css_class("help-spread")
        spread.set_vexpand(True)
        spread.set_margin_top(8)
        spread.set_margin_bottom(10)
        spread.set_margin_start(10)
        spread.set_margin_end(10)
        spread.append(verso)
        spread.append(Gutter())
        spread.append(recto)

        desk = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        desk.add_css_class("help-desk")
        desk.append(head_rule())
        desk.append(spread)

        header = Adw.HeaderBar()
        self.title_lbl = Adw.WindowTitle(title="Nyxus Help",
                                         subtitle="Nyxus Suxyn")
        header.set_title_widget(self.title_lbl)

        shell = Adw.ToolbarView()
        shell.add_top_bar(header)
        shell.set_content(desk)
        self.set_content(shell)

        self._fill("")
        self.open_topic(open_at or start_slug())

    # ── the sidebar list ──
    def _fill(self, needle: str) -> None:
        """Rebuild the sidebar for `needle` ("" = everything, grouped)."""
        while True:
            row = self.list.get_row_at_index(0)
            if row is None:
                break
            self.list.remove(row)
        self._rows = []

        if needle.strip():
            hits = BOOK.search(needle)
            for t in hits:
                r = TopicRow(t, needle)
                self.list.append(r)
                self._rows.append(r)
            if not hits:
                empty = Gtk.ListBoxRow()
                empty.set_activatable(False)
                empty.set_selectable(False)
                lbl = Gtk.Label(label="Nothing matches that.", xalign=0.0)
                lbl.add_css_class("help-empty")
                empty.set_child(lbl)
                self.list.append(empty)
            return

        for cat in BOOK.CATEGORIES:
            topics = BOOK.topics_in(cat)
            if not topics:
                continue
            self.list.append(CategoryRow(cat))
            for t in topics:
                r = TopicRow(t)
                self.list.append(r)
                self._rows.append(r)

    def _on_search(self, entry) -> None:
        self._fill(entry.get_text() or "")
        # Show the first hit straight away: a search that changes only the
        # list leaves the reader with a stale page beside a fresh list.
        if self._rows:
            self.list.select_row(self._rows[0])

    def _on_row(self, _list, row) -> None:
        topic = getattr(row, "topic", None)
        if topic is not None:
            self._show(topic)

    # ── the page ──
    def _show(self, topic) -> None:
        lead = ('<span size="x-large" weight="bold" foreground="%s">%s</span>\n'
                '<span size="small" foreground="%s">%s</span>\n\n'
                % (ICE_PEAK, html.escape(topic.title, quote=False),
                   GREY_TERTIARY, html.escape(topic.summary, quote=False)))
        try:
            body = render_body(topic)
        except Exception as e:
            log.warning("rendering %s failed: %s", topic.slug, e)
            body = html.escape(topic.body, quote=False)
        self.page.set_markup(lead + body)
        self.title_lbl.set_title(topic.title)
        self.title_lbl.set_subtitle("Nyxus Suxyn")
        n = topic_folio(topic)
        self.recto_face.set_folio("%d / %d" % (n, len(BOOK.TOPICS)))
        try:
            self.page_scroll.get_vadjustment().set_value(0)
        except Exception:
            pass

    def open_topic(self, slug: str) -> bool:
        """Select and show `slug`. False if there is no such topic."""
        topic = BOOK.topic_for(slug)
        if topic is None:
            return False
        for r in self._rows:
            if r.topic is topic:
                self.list.select_row(r)
                return True
        # Not in the visible list (a search is filtering it out): show the
        # page anyway rather than refusing a link that names a real topic.
        self._show(topic)
        return True


class HelpApp(Adw.Application):

    def __init__(self, open_at: str = "") -> None:
        super().__init__(application_id=APP_ID,
                         flags=Gio.ApplicationFlags.FLAGS_NONE)
        self._start = open_at
        self._win = None

    def do_activate(self) -> None:
        if self._win is not None:
            self._win.present()
            return
        win = HelpWindow(self, self._start)
        apply_glass(win, EXTRA_CSS)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(win, page_key="help")
        except Exception as e:
            log.warning("install_chrome: %s", e)   # chrome is polish
        # apply_glass is USER+1 with glass+extra; install_chrome is USER
        # and would flatten ice, so install_hud_css re-lays EXTRA_CSS
        # one rung above chrome (Media TRK-937 / Files TRK-939).
        install_hud_css(EXTRA_CSS)
        self._win = win
        win.present()


def main(argv) -> int:
    args = [a for a in argv[1:] if a]
    if args and args[0] in ("--list", "-l"):
        for t in BOOK.TOPICS:
            print(t.slug)
        return 0
    slug = ""
    for a in args:
        if not a.startswith("-"):
            slug = a
            break
    if slug and BOOK.topic_for(slug) is None:
        print("nyxus-help: no such topic %r — try --list" % slug,
              file=sys.stderr)
        return 2
    return HelpApp(slug).run([argv[0]])


if __name__ == "__main__":
    sys.exit(main(sys.argv))
