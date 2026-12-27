#!/usr/bin/env python3
"""
NYXUS Reminders — tasks with due dates that actually notify you.

There was no reminders or tasks app of any kind. This one shares its store
with NYXUS Calendar (~/.config/nyxus/agenda.json), so anything with a date
shows up on the calendar and anything you add on the calendar shows up here.

A background check runs every 30 s, so a reminder fires whether or not this
window is open — the app is the editor, not the alarm.

2026-09-07 · TRK — the accent pass and the four features it was thin for.

  IDENTITY. Reminders is TEAL (`nyxus_palette.APP_ACCENTS`), the family
  Settings owns and every small time/system utility shares. The accent does
  NOT distinguish it from Clock, Calendar, Battery, NetUsage, Account,
  Updater or Clipboard — it distinguishes it from Files (azure), Notes
  (gold), Media (plum) and Monitor (indigo). Do not "fix" that sameness by
  inventing a hue.

  ⚠ AND THE ACCENT STOPS AT THE IDENTITY, because THIS APP IS FULL OF
  COLOUR THAT MEANS SOMETHING. `.chip.urgent` is overdue (RED_FIXED),
  `.chip.today` is GOLD_GLOW, `.chip.done` is GREEN_OK and `button.danger`
  deletes. Rule 4 outranks identity, so those four are left exactly as
  `nyxus_glass` declares them and the teal is spent on the five surfaces
  that answer "which app is this" instead: the kicker, the masthead, the
  ACTIVE FILTER (a standing choice — the thing an app accent is for), the
  focus ring, and the section bands. The section bands deliberately do NOT
  colour-code Overdue: the red already lives on the chip inside them, and a
  red band under a red chip would spend the alarm colour twice.

  DEPTH. The bands, the rows and the crown are three different rungs of the
  SAME teal, from `nyxus_palette.accent_depth("reminders")` — `panel` under
  a section head, the glass card for a row, `chosen` for the standing
  choice, `lit` for the one bright thing. Hue-locked by construction, so
  nothing here is a second hue (rule 8).

  FEATURES. Snooze (10 min / 1 hour / tomorrow), repeat (daily … yearly),
  Overdue/Today/Tomorrow/This week/Later/No date/Done grouping, and a real
  edit sheet (title, date, time, repeat, notes). See `_check_due` for the
  one subtle part: how snooze and repeat interact with the `notified` flag
  without either of them re-firing every 30 s.

© 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
"""
from __future__ import annotations

import os
import sys
from datetime import date, datetime, timedelta

import gi

gi.require_version("Gtk", "4.0")
from gi.repository import Gtk, GLib, Gio  # noqa: E402

# The SERVED module dir must win: a dev machine can carry a stale root
# /opt/nyxus install that would otherwise shadow every shared module
# (rose-era chrome included). On the image NYXUS_APP_DIR is unset and
# this is /opt/nyxus exactly as before.
sys.path.insert(0, os.environ.get("NYXUS_APP_DIR") or "/opt/nyxus")
import nyxus_agenda as _agenda  # noqa: E402  (its LAST_SAVE_ERROR)
import nyxus_safe as _safe  # noqa: E402
from nyxus_agenda import (  # noqa: E402
    REPEATS, add_item, delete_item, load_agenda, notify, occurrences,
    set_done, update_item,
)
from nyxus_glass import apply_glass, head_rule  # noqa: E402

# ── the palette, imported defensively ─────────────────────────────────────
# `accent_depth` is new (2026-09-07) and `app_accent` is only a month old, so
# both are imported inside a try: a window that opens in the system colour
# beats one that does not open, which is the same reasoning nyxus_sysmon_gtk
# and nyxus_clipboard already record for `app_accent`.
#
# ⚠ EVERY HEX BELOW IS A REAL `theme/accent.json` MEMBER. Nothing derived is
# written out as a literal anywhere in this file — see the docstring on the
# `accent_depth` fallback for why that rule exists and what gate enforces it.
# ⚠ THE GUARD IS NARROWED TO THE SYMBOLS IT IS ACTUALLY ABOUT (2026-09-07).
# It used to wrap the WHOLE palette import and restate six colours plus the
# whole accent ramp in its `except`, so this app carried a private #edf1ff
# and a private teal that no theme change could reach --
# `scripts/verify-widget-match.sh` item 4 counts exactly that, and it is a
# real cause of thirty windows drifting apart one hex at a time. The stated
# reason for the guard is "a host with an older nyxus_palette must still
# start this app", and that is only ever about a NEW name. Everything
# imported unconditionally below is as old as the file.
from nyxus_palette import (                            # noqa: E402
    WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, ELEVATED, VOID,
    FONT_UI, rgba_str,
    GLACIER_PEAK as ICE_PEAK,   # the pale catch-light every lit state wears
    GLACIER_PRIMARY,            # the rung a selected state washes in
)
import nyxus_palette as _pal                           # noqa: E402

# Gate helpers, not renderers. Without them the checks simply do not run;
# neither ever changes a pixel.
assert_no_forbidden = getattr(_pal, "assert_no_forbidden",
                              lambda text, source="<inline>": None)
install_hud_css = getattr(_pal, "install_hud_css", lambda css: False)


def _fallback_app_accent(app_id: str) -> dict:
    """What an app gets from a palette too old to know `app_accent`.

    The three canonical stops of this app's assigned family, READ OFF the
    palette's own tables rather than typed. If even those are missing the
    accent degrades to the glacier seam already on every card. A hex
    invented here would be a colour nobody can trace, which gate 13q11
    fails and is right to.
    """
    fam = getattr(_pal, "APP_ACCENTS", {}).get(app_id, "teal")
    ramp = getattr(_pal, "ACCENT_FAMILIES", {}).get(fam)
    if not ramp:
        seam = getattr(_pal, "GLACIER_HAIRLINE", ELEVATED)
        ramp = (seam, seam, seam)
    deep, base, glow = ramp[0], ramp[1], ramp[2]
    return {"family": fam, "deep": deep, "base": base, "glow": glow,
            "floor": rgba_str(deep, 0.18), "wash": rgba_str(base, 0.10),
            "edge": rgba_str(glow, 0.55)}


app_accent = getattr(_pal, "app_accent", _fallback_app_accent)


def _fallback_accent_depth(app_id: str) -> dict:
    """The ladder, COLLAPSED TO THE THREE CANONICAL STOPS.

    ⚠ IT DOES NOT RESTATE THE DERIVED RUNGS, and that is the whole point. A
    derived rung is by construction NOT a `theme/accent.json` member — that
    is what "make a new colour" means — so typing one here would put an
    untraceable hex in the shipped tree, which is what gate 13q11 is red on
    across several other apps. Re-deriving them locally is no better: it
    would be a SECOND COPY of `_DEPTH_OFFSETS`, and a second copy of a rule
    is how the rules drift (CLAUDE.md says so in one line).

    So without the newer palette this app degrades to the three-stop ramp it
    has always had and loses only the two intermediate rungs. A flatter
    window is the right failure; a new hex nobody can trace is not.
    """
    a = app_accent(app_id)
    deep, base, glow = a["deep"], a["base"], a["glow"]
    return {"family": a["family"],
            "ground": deep, "panel": deep, "card": deep,
            "chosen": base, "lit": glow,
            "floor": a["floor"], "wash": a["wash"], "edge": a["edge"]}


accent_depth = getattr(_pal, "accent_depth", _fallback_accent_depth)


# P1-T1c (2026-12-18): this app wears the glass, not a hue of its own. What the
# palette hands out is passed through `nyxus_appkit.on_glass` (same brightness,
# hue out). Without the kit the app keeps the palette's colours and still runs.
try:
    from nyxus_appkit import on_glass as _on_glass      # noqa: E402
except Exception:                                       # pragma: no cover
    def _on_glass(value):
        return value

ACCENT = _on_glass(app_accent("reminders"))
LADDER = _on_glass(accent_depth("reminders"))
A_PANEL = LADDER["panel"]      # a region OF the window: the section bands
A_CHOSEN = LADDER["chosen"]    # the standing choice: the active filter
A_LIT = LADDER["lit"]          # the one bright rung: kicker, crown, focus
A_EDGE = ACCENT["edge"]        # the ready-made lit edge at 0.55
A_CARD = LADDER["card"]        # the rung a row stands at, one over the band

# ── THE SHARED MATERIAL, and the ONE helper that composes it ──────────────
# `nyxus_glass.glass_stack()` is the canonical five-layer face. `over=` is
# the parameter that exists for tinting it -- its own docstring says "state
# LAYERS ON the material, it never replaces it" -- and it is the only legal
# way to lift a surface off the material without inventing a second one.
# TRK-3275/3371 removed a hand-rolled background-color + gradient from Media
# for exactly that reason; this file must not grow one.
try:
    from nyxus_glass import glass_stack                # noqa: E402
except Exception:                                      # pragma: no cover
    def glass_stack(over=()):
        return ""


def _wash(hex_colour: str, a: float) -> str:
    """One flat colour as the full-height gradient `over` expects."""
    c = rgba_str(hex_colour, a)
    return f"linear-gradient(to bottom, {c}, {c})"


def face(radius: str = "12px", padding: str = "10px 14px", over=(),
         seam: str = None) -> str:
    """`glass_stack()` with a tint layered on, as CSS declarations.

    The seam and the ring are DERIVED from this app's own ladder rather than
    typed: a computed rgba of a palette member is traceable, a literal is
    not (gate 13q11).
    """
    edge = seam or rgba_str(A_CARD, 0.55)
    return f"""{glass_stack(over=over)}
    border: 1px solid {edge};
    border-radius: {radius};
    padding: {padding};
    box-shadow: 0 0 0 1px {rgba_str(A_CARD, 0.14)};"""


# ── THE DRAWN GROUND ──────────────────────────────────────────────────────
# ⚠ MEASURED, 2026-09-07: with his real (empty) store this window was 66.6%
# near-void -- the share of pixels within Manhattan distance 18 of `void`
# (2, 5, 6) -- and three flat regions accounted for 50.3% of it on their own.
# The empty state was a single dim sentence on 55% of the window.
#
# `nyxus_field` draws the field the window stands on: opaque, cached, on the
# void->elevated ladder, carrying NO accent -- teal_glow is this app's
# identity AND `nyxus_appkit.LOAD_CALM`, 0.0 deg apart, and rule 4 (meaning)
# outranks identity.
#
# ⚠ AND IT IS `nyxus_field`, NOT `nyxus_ground`. Two other lanes created
# their own `nyxus_ground.py` at that path during this session, each with a
# different public API, and its band derives from the app accent -- for the
# teal family that lands a ground BRIGHTER than `elevated`, so a card would
# be darker than the ground it stands on, which is DESIGN_DEPTH rule 1
# backwards. This module is the one measured against the ruler above.
#
# The fallback plate is deliberately NOT a bare label: a dim sentence on an
# empty region IS the defect being fixed here, so the degraded path still
# has to be an object.
try:
    # ⚠ THE FIELD PAINTER IS NOT IMPORTED HERE ANY MORE (2026-09-07).
    # Brief §7.1: `glass_stack()` already reproduces the widget ground
    # exactly, and the field painted a LIGHTER one underneath it. The
    # call is gone; so is the import, because an imported painter is one
    # edit away from being a called painter and that is how four rival
    # ground modules happened. `empty_plate` stays -- it is a bounded
    # empty-state object that stands ON the ground, not a ground.
    from nyxus_field import empty_plate               # noqa: E402
except Exception:                                    # pragma: no cover

    def empty_plate(*, icon="\u25c7", title, action_label="", on_action=None):
        plate = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        plate.add_css_class("rem-plate")
        plate.set_halign(Gtk.Align.CENTER)
        plate.set_valign(Gtk.Align.CENTER)
        plate.set_margin_top(28)
        plate.set_margin_bottom(28)
        gl = Gtk.Label(label=icon)
        gl.add_css_class("rem-plateicon")
        plate.append(gl)
        tl = Gtk.Label(label=title)
        tl.set_wrap(True)
        tl.set_justify(Gtk.Justification.CENTER)
        tl.add_css_class("rem-platetitle")
        plate.append(tl)
        if action_label and on_action is not None:
            b = Gtk.Button(label=action_label)
            b.add_css_class("rem-act")
            b.set_halign(Gtk.Align.CENTER)
            b.connect("clicked", lambda *_: on_action())
            plate.append(b)
        return plate


def _empty_plate(**kw):
    return empty_plate(**kw)


GLib.set_application_name("Nyxus Reminders")
GLib.set_prgname("nyxus-reminders")

#: Offered on the snooze popover. Minutes, or the sentinel for "tomorrow
#: morning". Every one of them does something — there are no dead entries.
SNOOZE_CHOICES = (("10 minutes", 10), ("1 hour", 60), ("Tomorrow 09:00", -1))

#: Repeat labels for the pickers. Order matches `nyxus_agenda.REPEATS`, and
#: it is asserted below rather than trusted: the store owns that tuple.
REPEAT_LABELS = ("Does not repeat", "Every day", "Every week",
                 "Every month", "Every year")
assert len(REPEAT_LABELS) == len(REPEATS), \
    "REPEAT_LABELS is out of step with nyxus_agenda.REPEATS"

#: The buckets a reminder can land in, in the order they are drawn.
BUCKETS = (("overdue", "Overdue"), ("today", "Today"),
           ("tomorrow", "Tomorrow"), ("week", "This week"),
           ("later", "Later"), ("nodate", "No date"), ("done", "Done"))


# ══════════════════════════════════════════════════════════════════════
#  PURE LOGIC — no GTK below this line until the window class. Everything
#  here is importable and testable without a display, which is how the
#  firing behaviour was proven rather than assumed.
# ══════════════════════════════════════════════════════════════════════
def parse_dt(stamp):
    """ISO-8601 -> datetime, or None. Never raises: agenda.json is
    hand-editable and one bad stamp must not empty the list."""
    if not stamp:
        return None
    try:
        return datetime.fromisoformat(stamp)
    except (ValueError, TypeError):
        return None


def repeat_of(it: dict) -> str:
    """The item's recurrence, or "" for a one-off. Unknown values read as
    one-off rather than raising — the store is shared with Calendar."""
    r = (it.get("repeat") or "none").lower()
    return r if (r in REPEATS and r != "none") else ""


def _occ(it: dict, start: date, end: date) -> list:
    try:
        return occurrences(it, start, end)
    except Exception:
        return []


def current_occurrence(it: dict, now: datetime):
    """The most recent occurrence at or before `now`, or None.

    This is what a repeating reminder fires FOR, and it is why a repeat does
    not need the `notified` flag: the flag is a boolean and a repeat needs to
    remember WHICH occurrence it already announced.
    """
    base = parse_dt(it.get("due"))
    if base is None or base > now:
        return None
    if not repeat_of(it):
        return base
    past = [o for o in _occ(it, base.date(), now.date()) if o <= now]
    return past[-1] if past else None


def next_occurrence(it: dict, now: datetime):
    """The first occurrence strictly after `now`, or None.

    A repeating reminder whose base date is two years old is NOT overdue,
    and before this existed it displayed as permanently overdue because the
    row read `due` straight out of the store.
    """
    base = parse_dt(it.get("due"))
    if base is None:
        return None
    if not repeat_of(it):
        return base if base > now else None
    # 430 days covers a yearly repeat plus the month-clamp slack.
    fut = [o for o in _occ(it, now.date(), (now + timedelta(days=430)).date())
           if o > now]
    return fut[0] if fut else None


def display_when(it: dict, now: datetime):
    """The datetime this row should SHOW, which is not always `due`.

    Snoozed → the snooze time (that is when it will speak next).
    Repeating → the next occurrence, falling back to the most recent one.
    Otherwise → `due`.
    """
    snz = parse_dt(it.get("snooze_until"))
    if snz is not None and snz > now:
        return snz
    if repeat_of(it):
        return next_occurrence(it, now) or current_occurrence(it, now)
    return parse_dt(it.get("due"))


def bucket_of(it: dict, now: datetime) -> str:
    """Which section head this item is drawn under."""
    if it.get("done"):
        return "done"
    when = display_when(it, now)
    if when is None:
        return "nodate"
    if when < now:
        return "overdue"
    days = (when.date() - now.date()).days
    if days <= 0:
        return "today"
    if days == 1:
        return "tomorrow"
    if days <= 7:
        return "week"
    return "later"


def snooze_target(now: datetime, minutes: int) -> datetime:
    """When a snooze lands. `-1` is the "tomorrow morning" sentinel."""
    if minutes < 0:
        d = now.date() + timedelta(days=1)
        return datetime(d.year, d.month, d.day, 9, 0)
    return (now + timedelta(minutes=minutes)).replace(second=0, microsecond=0)


def due_patch(it: dict, now: datetime) -> dict:
    """The store fields to write when this item has just been announced.

    ⚠ THIS IS THE SUBTLE PART AND IT IS WHY IT IS A FUNCTION. `_check_due`
    used to mark `notified: True` for everything, which is correct for a
    one-off and WRONG for a repeat — a repeat marked notified never speaks
    again, and a repeat that clears the flag speaks every 30 seconds. So a
    one-off still uses the boolean (Calendar's `set_done` writes it too, and
    that must keep working) and a repeat records WHICH occurrence it
    announced. Neither path can re-fire: the one-off because the flag is now
    set, the repeat because `last_fired` equals the occurrence it just read.
    """
    patch = {}
    if it.get("snooze_until"):
        patch["snooze_until"] = None
    if repeat_of(it):
        cur = current_occurrence(it, now)
        patch["last_fired"] = cur.isoformat(timespec="minutes") if cur else None
    else:
        patch["notified"] = True
    return patch


def should_fire(it: dict, now: datetime) -> bool:
    """Whether this item is owed a notification right now.

    Pure, so the 30 s loop can be replayed in a test at any clock time.
    """
    if it.get("kind") != "reminder" or it.get("done") or not it.get("due"):
        return False
    snz = parse_dt(it.get("snooze_until"))
    if snz is not None:
        return now >= snz
    if repeat_of(it):
        cur = current_occurrence(it, now)
        if cur is None:
            return False
        return it.get("last_fired") != cur.isoformat(timespec="minutes")
    if it.get("notified"):
        return False
    return parse_dt(it["due"]) <= now


# ══════════════════════════════════════════════════════════════════════
#  THE SHEET. Class-only and descendant selectors on purpose — audit item
#  22 ratchets NEW `button.*` / `window` / `headerbar` rules, and this app
#  had no stylesheet at all before today, so every rule here is new.
#
#  ⚠ `.title` IS NOT TOUCHED. It is the shared row-title class as well as a
#  page heading, so the masthead gets its own `.rem-wordmark` instead of a
#  repaint that would have reached every row in the list.
# ══════════════════════════════════════════════════════════════════════
EXTRA_CSS = f"""
/* The one word that says which app this is — the only place the accent is
   worn as a VALUE rather than as a wash. `lit` is the one rung the ladder
   allows to be bright. */
.rem-wordmark {{
    font-family: "Inter Display", "{FONT_UI}", sans-serif;
    font-size: 20px;
    font-weight: 600;
    color: {WHITE_OFF};
}}
/* The masthead band. A wash that FADES OUT, with no ground of its own, so it
   adds to the five-layer material `apply_glass` painted rather than covering
   it — the exact defect nyxus_clipboard records for `.clip-desk`. */
.rem-mast {{
    background-image: linear-gradient(to bottom,
        {rgba_str(A_PANEL, 0.55)} 0%, {rgba_str(A_PANEL, 0.0)} 100%);
    box-shadow: inset 0 1px 0 {rgba_str(A_LIT, 0.28)};
    border-radius: 12px 12px 0 0;
    padding: 8px 12px 10px 12px;
}}
/* THE STANDING CHOICE. Which filter is on is a decision the user made and
   left made — not keyboard focus, not hover — and that is precisely what an
   app accent is for. `chosen` is the ladder rung named for it. Resting state
   is left to `button.ghost`; only the chosen one is painted. */
/* ⚠ 2026-09-07 -- CHECKED IS A FILLED BODY WITH VOID TYPE ON IT, and the
   owner's own screenshots are the argument. `45.png` and `46.png` are two
   photographs of exactly this construction -- an accent wash at 0.30 over
   the material, accent type on top -- and both were sent as COMPLAINTS: at
   the size of a pill, next to two unselected neighbours that are also dark
   pills, a 30% wash is a hint, not a state. `49.png` is the one he sent as
   the pattern to spread, and its `ALL 732` is a SOLID with dark type.

   The wash is still the right idea for a ROW (a row is large, and a solid
   row would be a bar of paint). It is the wrong idea for a control the
   size of a word. */
.rem-filter {{
    background: transparent;
    background-image: none;
    color: {GREY_TERTIARY};
    box-shadow: none;
    transition: background-color 120ms ease, color 120ms ease,
                border-color 120ms ease;
}}
/* Hover raises the ALPHA of the rung checked fills -- it does not move to a
   second hue. `WidgetChip`'s only state does exactly this (seam 0.45 ->
   0.85 plus light) and it is the widgets' whole principle for states. */
.rem-filter:hover {{
    background-color: {rgba_str(GLACIER_PRIMARY, 0.08)};
    border-color: {rgba_str(GLACIER_PRIMARY, 0.55)};
    color: {ICE_PEAK};
}}
/* ⚠ AND MY FIRST FIX OVERSHOT IN THE OTHER DIRECTION. It poured `chosen`
   solid with VOID type, which reads as the loudest object in the window --
   a different design language rather than a quieter version of the same
   one. §7.4, measured: `WidgetChip` has no latched state, and its only
   state raises the ALPHA OF THE SAME RUNG rather than jumping hue. And
   `49.png` is not a fill either -- `ALL 732` is a DARK pill with a glacier
   ring and glacier type, on the same near-black as its neighbours.

   Selected is therefore a LAYER ON THE MATERIAL: a low-alpha glacier wash,
   the seam raised to near-solid, the type at the peak. Nothing poured. */
.rem-filter:checked {{
    background-color: {rgba_str(GLACIER_PRIMARY, 0.14)};
    background-image: none;
    border-color: {rgba_str(GLACIER_PRIMARY, 0.85)};
    color: {ICE_PEAK};
    font-weight: 700;
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.20)};
}}
.rem-filter:checked:hover {{
    background-color: {rgba_str(GLACIER_PRIMARY, 0.20)};
}}
/* The focus ring, in the app's own hue.
   ⚠ CLASS-SCOPED, NOT a bare `entry:focus`. Audit item 22 resolves ONE
   provider priority per FILE, so a bare element selector in an app sheet is
   judged against the skel gtk.css at 800 even when the sheet carrying it
   loads above 800 — nyxus_clock lost a correct rule that way tonight. A
   class the app puts on its own inputs is both more specific and outside
   that question. Restated in full rather than patched: a partial
   restatement silently drops the inset lip glass declares. */
.rem-input:focus {{
    border-color: {A_LIT};
    box-shadow:
        inset 0 1px 0 {rgba_str(A_LIT, 0.42)},
        inset 0 3px 0 {rgba_str(A_CHOSEN, 0.18)},
        0 0 0 2px {A_EDGE};
}}
/* SECTION BANDS — `panel`, one rung under the cards standing on them, so the
   list has three grounds (window material, band, card) instead of one flat
   sorted run.
   ⚠ THE BANDS ARE ALL ONE COLOUR ON PURPOSE, INCLUDING "Overdue". The red
   lives on the chip inside the row (RED_FIXED, rule 4). Painting the band
   red as well would spend the alarm colour twice for one fact and would put
   the loudest thing in the window on a heading rather than on the item. */
.rem-section {{
    background-image: linear-gradient(to bottom,
        {rgba_str(A_PANEL, 0.62)} 0%, {rgba_str(A_PANEL, 0.0)} 100%);
    box-shadow: inset 0 1px 0 {rgba_str(A_LIT, 0.16)};
    border-radius: 10px;
    padding: 5px 10px 6px 10px;
    margin-top: 10px;
}}
.rem-sectlabel {{
    font-family: "{FONT_UI}";
    font-size: 11px;
    font-weight: 700;
    color: {GREY_LIGHT};
    letter-spacing: 0.16em;
}}
/* ⚠ A COUNT IS A CHIP, NOT A SECOND LINE OF GREY (2026-09-07, `47.png`).
   This was mono type in GREY_TERTIARY sitting beside a section label in
   GREY_LIGHT: two greys one rung apart, which at 11px is one grey. The
   owner's netusage rows are the model he sent as close-to-right, and what
   makes them read is that the three things are three DIFFERENT KINDS of
   object -- a label, a value, and an outlined pill -- not three weights of
   the same one. An outlined pill also stops the number colliding with the
   label when a section has 12 items instead of 2. */
.rem-sectcount {{
    background-color: rgba(7, 6, 9, 0.46);
    background-image: linear-gradient(to bottom,
        {rgba_str(ICE_PEAK, 0.10)} 0%, {rgba_str(VOID, 0.0)} 55%);
    border: 1px solid {rgba_str(A_CARD, 0.55)};
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.18)};
    border-radius: 999px;
    padding: 0 9px;
    min-width: 14px;
    font-family: "{FONT_UI}", sans-serif; font-feature-settings: "tnum";
    font-size: 10px;
    font-weight: 700;
    color: {GREY_LIGHT};
}}
/* Notes on an item: a third line under the title, quieter than both. */
.rem-note {{
    font-family: "{FONT_UI}";
    font-size: 11px;
    color: {GREY_TERTIARY};
}}
/* Row controls. A pill with an ALPHA seam — alpha means seam, solid means
   state (audit item 23), so a resting edge in the accent family is legal
   and does not read as a lit control. */
.rem-act {{
    background: transparent;
    color: {GREY_LIGHT};
    border: 1px solid {rgba_str(A_LIT, 0.26)};
    border-radius: 999px;
    padding: 4px 12px;
    font-size: 11px;
}}
.rem-act:hover {{
    border-color: {A_LIT};
    color: {A_LIT};
    background: rgba(7, 6, 9, 0.46);
}}
/* ⚠ THE CHIPS BELOW ARE THE ONLY TWO ADDED, AND NEITHER IS A MEANING.
   `.chip.urgent` / `.chip.today` / `.chip.done` carry overdue / today / done
   and are left exactly as nyxus_glass declares them. A repeat and a snooze
   are metadata about the SAME item, so they wear the identity instead — and
   they differ from each other in KIND (outline vs ground) rather than in
   hue, so one rung of separation is enough to tell them apart. */
.chip.repeat {{ border-color: {A_LIT}; color: {A_LIT}; }}
.chip.snoozed {{
    background-image: linear-gradient(to bottom,
        {rgba_str(A_CHOSEN, 0.26)} 0%, {rgba_str(A_CHOSEN, 0.10)} 100%);
    border-color: {A_EDGE};
    color: {A_LIT};
}}
/* ⚠ A LIST IS NOT A CARD, AND THE WINDOW IS NOT A LID.
   `.rem-rowlist` is the SPACE the rows sit in, so the drawn ground shows
   through it and the region below a short list is the field rather than a
   slab. Transparent is stated on the listbox AND on its rows because GTK's
   stock sheet grounds both, and the one left opaque is the one that paints
   over the field.
   The scroller and its viewport are in the same rule for the same reason:
   `scrolledwindow` carries a background in the stock sheet, and it is the
   single largest widget in this window. */
.rem-rowlist,
.rem-rowlist > row,
.rem-rowlist row,
.rem-desk scrolledwindow,
.rem-desk viewport {{
    background-color: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
}}
/* Each reminder, as an OBJECT. It wore `.card` -- `widget_face()` -- and
   that is why the list read as void: `glass_stack()` paints
   rgba(2,4,5,0.84)..rgba(1,2,4,0.93) OVER its own `elevated` background, so
   a card composites down to about (3, 7, 8) whatever rung it names. At
   40 px that is a dark object with a lit edge; at 716 px across it is a void
   sheet. The fix is not a second material -- it is the SAME `glass_stack()`
   with a `card`-rung wash passed through `over`, which is the parameter
   that exists for exactly this. */
.rem-row {{{face(radius="12px", padding="10px 14px",
                 over=[_wash(A_CARD, 0.30)])}
    border-top: 1px solid {rgba_str(A_LIT, 0.16)};
}}
/* AN EMPTY STATE IS AN OBJECT. This app's empty state was the single worst
   region in the batch: one dim sentence on 55% of the window. A plate is a
   thing with a shape, standing on the ground, in the same material as a
   row and one rung quieter. */
.rem-plate {{{face(radius="16px", padding="22px 28px",
                   over=[_wash(A_PANEL, 0.26)])}
    border-top: 1px solid {rgba_str(A_LIT, 0.14)};
}}
.rem-plateicon {{ font-size: 26px; color: {rgba_str(A_LIT, 0.72)}; }}
.rem-platetitle {{
    font-family: "{FONT_UI}";
    font-size: 13px;
    color: {GREY_LIGHT};
}}
.rem-sheetlabel {{
    font-family: "{FONT_UI}";
    font-size: 11px;
    font-weight: 700;
    color: {GREY_LIGHT};
    letter-spacing: 0.12em;
}}
"""
assert_no_forbidden(EXTRA_CSS, "nyxus_reminders.EXTRA_CSS")


# ══════════════════════════════════════════════════════════════════════
#  THE EDIT SHEET
# ══════════════════════════════════════════════════════════════════════
class EditSheet(Gtk.Window):
    """Change an existing reminder. Before this the ONLY way to fix a typo
    or move a time was to delete the item and retype it."""

    def __init__(self, parent, it: dict, on_saved):
        super().__init__(title="Edit reminder", transient_for=parent,
                         modal=True)
        self.set_default_size(430, 0)
        self._it, self._on_saved = it, on_saved

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.set_margin_top(14); box.set_margin_bottom(14)
        box.set_margin_start(16); box.set_margin_end(16)
        self.set_child(box)

        def labelled(text, widget):
            lab = Gtk.Label(label=text, xalign=0)
            lab.add_css_class("rem-sheetlabel")
            box.append(lab); box.append(widget)

        self.title = Gtk.Entry(text=it.get("title", ""))
        self.title.add_css_class("rem-input")
        labelled("WHAT", self.title)

        when = parse_dt(it.get("due"))
        row = Gtk.Box(spacing=8)
        self.day = Gtk.Entry(placeholder_text="YYYY-MM-DD")
        self.day.add_css_class("rem-input")
        self.day.set_hexpand(True)
        self.time = Gtk.Entry(placeholder_text="HH:MM")
        self.time.add_css_class("rem-input")
        self.time.set_max_width_chars(7)
        if when:
            self.day.set_text(when.date().isoformat())
            self.time.set_text(when.strftime("%H:%M"))
        row.append(self.day); row.append(self.time)
        labelled("WHEN — leave the date empty for no date", row)

        self.repeat = Gtk.DropDown.new_from_strings(list(REPEAT_LABELS))
        cur = (it.get("repeat") or "none").lower()
        self.repeat.set_selected(REPEATS.index(cur) if cur in REPEATS else 0)
        labelled("REPEAT", self.repeat)

        self.notes = Gtk.TextView()
        self.notes.add_css_class("rem-input")
        self.notes.set_size_request(-1, 76)
        self.notes.get_buffer().set_text(it.get("notes", "") or "")
        labelled("NOTES", self.notes)
        self.err = Gtk.Label(label="", xalign=0, wrap=True, visible=False)
        self.err.add_css_class("rem-note")
        box.append(self.err)

        foot = Gtk.Box(spacing=8, halign=Gtk.Align.END)
        foot.set_margin_top(4)
        cancel = Gtk.Button(label="Cancel"); cancel.add_css_class("ghost")
        cancel.connect("clicked", lambda *_: self.close())
        save = Gtk.Button(label="Save"); save.add_css_class("primary")
        save.connect("clicked", self._save)
        foot.append(cancel); foot.append(save)
        box.append(foot)

    def _save(self, *_):
        title = self.title.get_text().strip()
        if not title:
            self.close()
            return
        due = None
        day = self.day.get_text().strip()
        if day:
            try:
                d = date.fromisoformat(day)
            except ValueError:
                d = date.today()
            hhmm = self.time.get_text().strip() or "09:00"
            try:
                h, m = (int(x) for x in hhmm.split(":", 1))
                h, m = max(0, min(23, h)), max(0, min(59, m))
            except ValueError:
                h, m = 9, 0
            due = datetime(d.year, d.month, d.day, h,
                           m).isoformat(timespec="minutes")
        buf = self.notes.get_buffer()
        notes = buf.get_text(buf.get_start_iter(), buf.get_end_iter(), False)
        rep = REPEATS[self.repeat.get_selected()]

        patch = {"title": title, "due": due, "notes": notes, "repeat": rep}
        # A moved time must be able to speak again. Clearing the trackers is
        # correct precisely BECAUSE the time changed: `should_fire` will
        # re-evaluate against the new stamp rather than against a stale one.
        #
        # ⚠ AND `snooze_until` BELONGS INSIDE THIS BRANCH, NOT ABOVE IT.
        # It was unconditional, so **editing only the notes of a snoozed
        # reminder cancelled the snooze** and the reminder spoke again
        # immediately — the user fixed a typo and got shouted at for it.
        # Caught by `docs/proof/teal-apps-0907/test_reminders_save.py` case 5,
        # written because the lane that built this sheet named the save path
        # as its own weakest link and said it had never re-read the store.
        #
        # The discriminator is WHAT THE SNOOZE WAS FOR. "Remind me again in
        # ten minutes" is a statement about a particular time; if that time
        # moves, the snooze is about a moment that no longer exists and must
        # go (case 6 asserts it still does). If the time does not move, the
        # snooze is still exactly as true as it was, and a title or a note is
        # none of its business.
        if due != self._it.get("due") or rep != (self._it.get("repeat")
                                                 or "none"):
            patch["notified"] = False
            patch["last_fired"] = None
            patch["snooze_until"] = None
        err = update_item(self._it["id"], **patch)
        if err:                                  # the sheet stays, with what was typed
            self.err.set_text("Not saved. " + err[:1].upper() + err[1:] + ".")
            self.err.set_visible(True)
            return
        self.close()
        self._on_saved()


# ══════════════════════════════════════════════════════════════════════
class Reminders(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Reminders")
        self.set_default_size(760, 680)
        self.filter = "open"

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        root.add_css_class("rem-desk")
        # ⚠ THE GROUND, and exactly one per window. See the import block for
        # the measurement this answers: 66.6% of this window sat within
        # Manhattan distance 18 of `void`, and the recess cues on the parts
        # that were "designed" were all correct and all irrelevant at that
        # size -- an inset lip is a few hundred pixels and a 34% void wash
        # over a near-void window is the window.
        # ⚠ NO DRAWN GROUND HERE, AND ITS REMOVAL IS THE FIX
        # (2026-09-07, brief §7.1). This wrapped the content in a field,
        # which puts a lighter Cairo field UNDER the window content to
        # lower a "near-void %" metric that has since been retired. The
        # owner's ruling: the main material goes back to the widgets'
        # -- and `glass_stack()` already IS that material, measured
        # layer for layer. The field was the only thing making this
        # window lighter than his vitals widget. The colour it was
        # standing in for now lives where he asked for it: on the small
        # controls, as label / value / chip.
        self.set_child(root)
        root.append(head_rule())

        mast = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        mast.add_css_class("rem-mast")
        mast.set_margin_start(16); mast.set_margin_end(16)
        mast.set_margin_top(10)
        word = Gtk.Label(label="Reminders", xalign=0)
        word.add_css_class("rem-wordmark")
        word.add_css_class("nyx-no-scramble")
        mast.append(word)
        root.append(mast)

        head = Gtk.Box(spacing=8)
        head.set_margin_top(10); head.set_margin_start(22)
        head.set_margin_end(22); head.set_margin_bottom(6)
        self.status = Gtk.Label(label="", xalign=0)
        self.status.add_css_class("subtle")
        self.status.set_hexpand(True)
        self.status.set_valign(Gtk.Align.CENTER)
        head.append(self.status)
        for key, lbl in (("open", "Open"), ("today", "Today"), ("all", "All")):
            b = Gtk.ToggleButton(label=lbl)
            b.add_css_class("ghost")
            b.add_css_class("rem-filter")
            b.set_active(key == "open")
            b.connect("toggled", self._set_filter, key)
            head.append(b)
            setattr(self, f"_btn_{key}", b)
        root.append(head)

        # why something was not saved, or why there is no list (T-0141, PRP-0346)
        self.trouble = Gtk.Label(label="", xalign=0, wrap=True, visible=False)
        self.trouble.add_css_class("title")
        self.trouble.set_margin_start(22); self.trouble.set_margin_end(22)
        self.trouble.set_margin_bottom(8)
        self._unsaved = ""
        root.append(self.trouble)

        # ── add row ──────────────────────────────────────────────────
        add = Gtk.Box(spacing=8)
        add.set_margin_start(22); add.set_margin_end(22); add.set_margin_bottom(10)
        self.entry = Gtk.Entry(placeholder_text="What needs doing?")
        self.entry.add_css_class("rem-input")
        self.entry.set_hexpand(True)
        self.entry.connect("activate", self._add)
        self.when = Gtk.DropDown.new_from_strings(
            ["No date", "Today", "Tomorrow", "In a week"])
        self.when.set_selected(0)
        self.at = Gtk.Entry(placeholder_text="09:00"); self.at.set_max_width_chars(7)
        self.at.add_css_class("rem-input")
        self.rep = Gtk.DropDown.new_from_strings(list(REPEAT_LABELS))
        self.rep.set_selected(0)
        b = Gtk.Button(label="Add"); b.add_css_class("primary")
        b.connect("clicked", self._add)
        for w in (self.entry, self.when, self.at, self.rep, b):
            add.append(w)
        root.append(add)

        self.list = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE)
        # NOT `.card`, and not a card anywhere up the tree either: the list
        # is the space, the rows are the objects.
        self.list.add_css_class("rem-rowlist")
        self.list.set_margin_start(22); self.list.set_margin_end(22)
        sc = Gtk.ScrolledWindow(vexpand=True); sc.set_child(self.list)
        root.append(sc)

        self.foot = Gtk.Label(label="", xalign=0)
        self.foot.add_css_class("subtle")
        self.foot.set_margin_start(22); self.foot.set_margin_bottom(12)
        root.append(self.foot)

        self._rebuild()
        GLib.timeout_add_seconds(30, self._check_due)

    # ── data ─────────────────────────────────────────────────────────
    def _set_filter(self, btn, key):
        if not btn.get_active():
            return
        for k in ("open", "today", "all"):
            if k != key:
                getattr(self, f"_btn_{k}").set_active(False)
        self.filter = key
        self._rebuild()

    def _add(self, *_):
        text = self.entry.get_text().strip()
        if not text:
            return
        due = None
        sel = self.when.get_selected()
        if sel:
            d = date.today() + timedelta(days={1: 0, 2: 1, 3: 7}[sel])
            hhmm = (self.at.get_text().strip() or "09:00")
            try:
                h, m = (int(x) for x in hhmm.split(":", 1))
                h, m = max(0, min(23, h)), max(0, min(59, m))
            except ValueError:
                h, m = 9, 0
            due = datetime(d.year, d.month, d.day, h, m).isoformat(timespec="minutes")
        rep = REPEATS[self.rep.get_selected()]
        # A repeat with no date is not a repeat, so the picker is not allowed
        # to write one — a stored recurrence that can never resolve is exactly
        # the dead control this build bans.
        add_item(kind="reminder", title=text, due=due,
                 repeat=rep if due else "none")
        if not self._saved(_agenda.LAST_SAVE_ERROR):
            return                               # what was typed stays in the field
        self.entry.set_text(""); self.at.set_text("")
        self.when.set_selected(0); self.rep.set_selected(0)
        self._rebuild()

    def _saved(self, err) -> bool:
        """After every change: the list again, and in words when the change was not saved."""
        self._unsaved = "Not saved. " + err[:1].upper() + err[1:] + "." if err else ""
        self._rebuild()
        return not err

    def _visible(self, items, now):
        today = now.date().isoformat()
        if self.filter == "open":
            return [i for i in items if not i.get("done")]
        if self.filter == "today":
            out = []
            for i in items:
                if i.get("done"):
                    continue
                w = display_when(i, now)
                if w is not None and (w.date().isoformat() <= today):
                    out.append(i)
            return out
        return items

    def _rebuild(self):
        while (c := self.list.get_first_child()):
            self.list.remove(c)
        now = datetime.now()
        allitems = [i for i in load_agenda() if i.get("kind") == "reminder"]
        items = self._visible(allitems, now)
        # A list that can not be read is no empty list.
        unread = _safe.unreadable(_agenda.STORE)
        self.trouble.set_text(self._unsaved or unread)
        self.trouble.set_visible(bool(self._unsaved or unread))

        # Grouped, then sorted WITHIN a group by the time it will next speak.
        # A flat sorted list was the whole complaint: everything looked the
        # same weight whether it was two hours late or three weeks away.
        groups = {}
        for it in items:
            groups.setdefault(bucket_of(it, now), []).append(it)
        for key, rows in groups.items():
            rows.sort(key=lambda i: (display_when(i, now) or datetime.max))

        drawn = 0
        for key, label in BUCKETS:
            rows = groups.get(key)
            if not rows:
                continue
            self.list.append(self._section(label, len(rows)))
            for it in rows:
                self.list.append(self._row(it, now))
                drawn += 1

        if not drawn:
            # The copy already read as a fact rather than an apology, so it
            # is kept verbatim and only the SHAPE changes: a plate on the
            # ground instead of one dim line on 55% of the window.
            self.list.append(_empty_plate(
                icon="\u25f7",
                title="Your reminders can not be shown now." if unread
                else "Nothing here. Add something above."))

        total = len(allitems)
        done = len([i for i in allitems if i.get("done")])
        over = len([i for i in allitems if bucket_of(i, now) == "overdue"])
        self.status.set_text(f"{total - done} open · {done} done"
                             + (f" · {over} overdue" if over else ""))
        self.foot.set_text(
            "A background check runs every 30 seconds, so a reminder fires "
            "whether or not this window is open.")

    def _section(self, label, count):
        box = Gtk.Box(spacing=8)
        box.add_css_class("rem-section")
        lab = Gtk.Label(label=label.upper(), xalign=0)
        lab.add_css_class("rem-sectlabel")
        lab.set_hexpand(True)
        num = Gtk.Label(label=str(count))
        num.add_css_class("rem-sectcount")
        box.append(lab); box.append(num)
        return box

    def _row(self, it, now):
        row = Gtk.Box(spacing=12)
        row.add_css_class("rem-row")
        row.set_margin_top(5); row.set_margin_bottom(5)

        chk = Gtk.CheckButton(active=bool(it.get("done")), valign=Gtk.Align.CENTER)
        chk.connect("toggled", self._toggle, it)
        row.append(chk)

        col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=3)
        col.set_hexpand(True)
        title = Gtk.Label(xalign=0)
        title.set_wrap(True)
        title.add_css_class("subtitle" if it.get("done") else "title")
        raw = GLib.markup_escape_text(it.get("title", ""))
        title.set_markup(f"<s>{raw}</s>" if it.get("done") else raw)
        col.append(title)

        chips = Gtk.Box(spacing=6)
        when = display_when(it, now)
        snoozed = parse_dt(it.get("snooze_until"))
        snoozed = snoozed if (snoozed and snoozed > now) else None
        if when:
            chip = Gtk.Label(label=when.strftime("%a %d %b · %H:%M"))
            chip.add_css_class("chip")
            # ⚠ `add_css_class("")` — which is what this line used to do for
            # a plain future item — is not a no-op, it is an empty class name.
            if it.get("done"):
                chip.add_css_class("done")
            elif snoozed:
                chip.add_css_class("snoozed")
            elif when < now:
                chip.add_css_class("urgent")
            elif when.date() == now.date():
                chip.add_css_class("today")
            chips.append(chip)
        if snoozed:
            s = Gtk.Label(label="snoozed")
            s.add_css_class("chip"); s.add_css_class("snoozed")
            chips.append(s)
        rep = repeat_of(it)
        if rep:
            r = Gtk.Label(label=REPEAT_LABELS[REPEATS.index(rep)].lower())
            r.add_css_class("chip"); r.add_css_class("repeat")
            chips.append(r)
        if chips.get_first_child():
            chips.set_halign(Gtk.Align.START)
            col.append(chips)

        note = (it.get("notes") or "").strip()
        if note:
            n = Gtk.Label(label=note.splitlines()[0][:120], xalign=0)
            n.add_css_class("rem-note")
            col.append(n)
        row.append(col)

        acts = Gtk.Box(spacing=6, valign=Gtk.Align.CENTER)
        if it.get("due") and not it.get("done"):
            acts.append(self._snooze_button(it))
        ed = Gtk.Button(label="Edit"); ed.add_css_class("rem-act")
        ed.connect("clicked", self._edit, it)
        acts.append(ed)
        rm = Gtk.Button(label="Delete"); rm.add_css_class("danger")
        rm.connect("clicked", self._delete, it)
        acts.append(rm)
        row.append(acts)
        return row

    def _snooze_button(self, it):
        """Snooze, with real choices. Every entry writes a real time — there
        is no "later" that does nothing."""
        mb = Gtk.MenuButton(label="Snooze")
        mb.add_css_class("rem-act")
        pop = Gtk.Popover()
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        box.set_margin_top(6); box.set_margin_bottom(6)
        box.set_margin_start(6); box.set_margin_end(6)
        for label, mins in SNOOZE_CHOICES:
            b = Gtk.Button(label=label)
            b.add_css_class("ghost")
            b.connect("clicked", self._snooze, it, mins, pop)
            box.append(b)
        pop.set_child(box)
        mb.set_popover(pop)
        return mb

    def _snooze(self, _b, it, mins, pop):
        when = snooze_target(datetime.now(), mins)
        # `notified` is cleared for the same reason the sheet clears it: the
        # item has a NEW time to speak at, and leaving the flag set is how a
        # snooze becomes a mute.
        err = update_item(it["id"],
                          snooze_until=when.isoformat(timespec="minutes"),
                          notified=False)
        pop.popdown()
        self._saved(err)

    def _edit(self, _b, it):
        EditSheet(self, it, lambda: self._saved("")).present()

    def _toggle(self, btn, it):
        err = set_done(it["id"], btn.get_active())
        if not err and not btn.get_active():
            # Re-opening a finished task must let it speak again; `set_done`
            # sets `notified` on the way IN and nothing cleared it on the way
            # out, so an un-ticked overdue reminder was silently muted.
            err = update_item(it["id"], notified=False)
        self._saved(err)

    def _delete(self, _b, it):
        self._saved(delete_item(it["id"]))

    # ── the part that makes it useful ────────────────────────────────
    def _check_due(self):
        """Fire anything owed. See `due_patch` for why a repeat and a one-off
        are tracked differently — one boolean cannot remember which
        occurrence of a daily reminder has already been announced."""
        now = datetime.now()
        fired, err = 0, ""
        for it in load_agenda():
            if not should_fire(it, now):
                continue
            notify("Reminder", it.get("title", ""))
            err = update_item(it["id"], **due_patch(it, now)) or err
            fired += 1
        if fired:
            self._saved(err)
        return True


class App(Gtk.Application):
    def __init__(self):
        super().__init__(application_id="io.nyxus.Reminders",
                         flags=Gio.ApplicationFlags.FLAGS_NONE)

    def do_activate(self):
        win = Reminders(self)
        apply_glass(win, EXTRA_CSS)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(win, page_key="reminders")
        except Exception:
            pass
        # apply_glass is USER+1 with glass+extra; install_chrome is USER and
        # would flatten the accent, so the sheet is re-laid one rung above
        # chrome (the Media TRK-937 lesson, as nyxus_clipboard does).
        install_hud_css(EXTRA_CSS)
        try:
            from nyxus_appkit import install_appkit, Keys
            install_appkit(win, "Reminders", shortcuts=[
                ("Reminders", [
                    Keys("Enter", "Add what is typed in the box"),
                    Keys("Ctrl+W", "Close"),
                ]),
            ])
        except Exception:
            pass
        win.present()


if __name__ == "__main__":
    sys.exit(App().run(sys.argv))
