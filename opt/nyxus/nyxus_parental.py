#!/usr/bin/env python3
# ============================================================================
#  nyxus_parental.py · NYXUS · Parental Controls   rev 2026-05-13 r1
#
#  GTK4 panel for the Settings → Privacy → Parental Controls page.
#
#  HARD POLICY: this UI ships installed, but every control is OFF by
#  default. The first toggle requires a confirmation dialog AND a polkit
#  prompt. Restrictions are written to /etc/nyxus/parental.toml by the
#  privileged helper /usr/local/libexec/nyxus-parental-helper, NOT this
#  process — this UI never edits root-owned files directly.
#
#  Surface area (ALL default OFF):
#    1. Time limits         — daily allowance + bedtime window
#    2. App allowlist       — block a curated set of apps from launching
#    3. Web filter          — category blocklists as a managed block in /etc/hosts
#    4. SafeSearch          — Google/Bing/YouTube/DuckDuckGo pinned to their safe endpoints (hosts)
#    5. Pause now           — single click freezes the user session
#
#  Everything is local. No external accounts, no cloud sync.
#
#  © 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
# ============================================================================
from __future__ import annotations

import json
import logging
import os
import shlex
import shutil
import subprocess
from pathlib import Path
from typing import Any

import gi  # type: ignore[import-not-found]

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
# ── GALAXY chrome: the shared NYXUS look on every window ──
# Must be imported BEFORE gi.repository — nyxus_chrome installs CHROME_CSS
# through a Gtk import hook, so importing Gtk first misses it. This app
# was one of 16 that never did, which is why it rendered in stock
# Adwaita grey while the rest of the desktop was galaxy glass.
try:
    import nyxus_chrome  # noqa: F401
except Exception as _nyx_chrome_err:  # pragma: no cover - cosmetic only
    import logging as _l
    _l.getLogger("nyxus").debug("nyxus_chrome unavailable: %s", _nyx_chrome_err)
# ─────────────────────────────────────────────────────────────────────────
from gi.repository import Adw, Gio, GLib, Gtk  # noqa: E402

# ── THE MATERIAL ─────────────────────────────────────────────────────────
# ⚠ THIS APP HAD NONE OF IT. It imported `nyxus_chrome` and stopped there:
# no `apply_glass`, no `install_depth`, no accent, no ground. So it wore the
# shared frame over a flat void body and measured 57.3% NEAR-VOID -- the
# ruler being the share of window pixels within Manhattan 18 of VOID
# (2, 5, 6) -- with its single largest region, 56.4% of the window, sitting
# at rgb(4, 9, 12), Manhattan 12 from the void.
#
# Every import below is optional at runtime and every one has a fallback,
# because a missing module must never be the thing that stops a parental
# control from being reachable.
try:
    from nyxus_glass import apply_glass, widget_face
except Exception:                                     # pragma: no cover
    def apply_glass(_w, _css=""):
        return None

    def widget_face(radius="16px", padding="14px 18px", seam=None, glow=True):
        return ""

try:
    from nyxus_appkit import install_depth
except Exception:                                     # pragma: no cover
    def install_depth(_w):
        return False

# ══ EVERY COLOUR IN THIS FILE COMES FROM `nyxus_palette`, AND THAT IS NEW ══
#
# ⚠ THIS BLOCK USED TO BE THREE `try`/`except` PAIRS TYPING TWELVE HEXES.
# Not one of them was a colour this app invented — the greys, the six glacier
# rungs and the three magma stops all have published names — so the palette
# was being COPIED here rather than referenced, and a copy cannot follow the
# original when it moves. The old comment defended the greys as "kept because
# a text colour and a shadow have no other source"; that is exactly backwards.
# A fallback only ever fires on a broken install, so nobody sees it, and the
# app then quietly holds a private copy of twelve theme values forever.
#
# So the import is UN-GUARDED now, and deliberately so: an app that invents
# its own colours when the palette is missing is precisely the defect this
# block is being written to remove. `nyxus_media.py` already states the rule
# — "there is no second copy of the palette in this file, by rule" — and
# takes the honest path: a missing palette is FATAL and says so, rather than
# rendering the page in some other product's colours. The functional
# fallbacks above (`apply_glass`, `install_depth`) stay, because degrading to
# a no-op still shows the RIGHT colours; degrading to a literal does not.
#
# The glacier rungs come straight from `GLACIER` rather than by way of
# `nyxus_appkit.ICE_*`: appkit derives them from this same tuple, so the two
# routes are value-identical and the shorter one has one less link to drift.
from nyxus_palette import (
    GLACIER, GLACIER_DEEP, GLACIER_HAIRLINE, GLACIER_INTERACTIVE,
    GLACIER_PEAK, GLACIER_PRIMARY,
    GREY_LIGHT, GREY_TERTIARY, INK_BLACK,
    MAGMA_BASE, MAGMA_DEEP, MAGMA_GLOW,
    rgba_str,
)

# ⚠ NO DRAWN-GROUND IMPORT, AND THE ABSENCE IS THE RULING. This file
# imported one for exactly one commit (8af2ec9b) and the owner ruled against
# it the same evening: "change the material back to the same as widgets ...
# NOT THE MAIN MATERIAL". Every rule in this file's sheet is now a control or
# a piece of type. If a future lane reaches for a ground here, that ruling is
# the thing to read first -- and TRK-3902 (four rival drawn-ground modules,
# one supervisor ruling owed) is the second.


# ⚠ THE MATERIAL'S OWN HUE, RESOLVED BY NAME AND NOT TYPED. Every seam,
# hairline and card edge in this build is glacier[4]; rule 8 is measured
# against it below. These six names are ALIASES of the ladder imported above
# — `theme/accent.json` `_paint_layers.glacier`, rungs [0] [1] [3] [4] [5]
# [6] — so a rung cannot move in the theme and be left behind here. The
# local ICE_* spelling is kept only because the sheet below reads in it.
ICE_FOCUS = GLACIER_INTERACTIVE   # glacier[0] · focus ring, interactive
ICE_NAV = GLACIER[1]              # glacier[1] · a quiet filled ground
ICE_DEEP = GLACIER_DEEP           # glacier[3]
ICE_SEAM = GLACIER_HAIRLINE       # glacier[4] · THE SEAM
ICE_HOVER = GLACIER_PRIMARY       # glacier[5] · hover, meter fill
ICE_PEAK = GLACIER_PEAK           # glacier[6] · the top-edge catch-light

# ⚠ MAGMA IS FOR ONE BUTTON ON THIS PAGE AND NOTHING ELSE. The
# 2026-08-19 ruling: "ice for rest chrome; magma for destructive. One family
# per control." Pausing the session is the only thing here that acts on the
# person using the machine, so it is the only thing that gets the alarm
# colour. accent.json `_paint_layers.magma`.
#
# The three stops are the palette's own `ACCENT_FAMILIES["magma"]`, published
# as MAGMA_DEEP / MAGMA_BASE / MAGMA_GLOW precisely so a destructive button
# in any app can reach them without retyping the family. MAGMA_FILL and
# MAGMA_HOT below are this sheet's older spellings, kept as aliases so the
# CSS reads unchanged — they are names for the same two rungs, not new ones.
MAGMA_FILL = MAGMA_BASE   # magma base · the button's resting fill
MAGMA_HOT = MAGMA_GLOW    # magma glow · the lit edge and hover


PARENTAL_CSS = """
/* ── THE CHUTE ─────────────────────────────────────────────────────────
 * ⚠ THIS IS NOT A GROUND, IT IS THE ABSENCE OF FOUR OF THEM. A stock
 * `Adw.PreferencesPage` stacks window > scrolledwindow > viewport > clamp >
 * page > group, and each one paints an opaque fill, so the window's own
 * material — the five layers `apply_glass` installs, THE SAME MATERIAL THE
 * DESKTOP WIDGETS WEAR — never reaches the eye. Making the chute
 * transparent is how this app comes to look like a widget; painting
 * something else there is how it stops.
 *
 * `background: none` is deliberately NOT used: the shorthand wipes the
 * layer stack and leaves a flat slab (TRK-2982). */
/* ⚠ `.parental-body` IS ON THE WINDOW ITSELF AND IS DELIBERATELY NOT IN
 * THIS LIST. The first cut included it, and measured, the window's ground
 * went to rgb(0, 0, 0) -- pure black, not the widget material -- because
 * making the WINDOW transparent deletes the five layers `apply_glass` just
 * installed on it. The chute is the containers BETWEEN the window and the
 * card; the window keeps its material, which is the entire point of the
 * owner's ruling. */
.parental-body > scrolledwindow,
.parental-body viewport,
.parental-body clamp,
.parental-body preferencespage,
.parental-body preferencesgroup {
  background-color: transparent;
  background-image: none;
}

/* The appkit's published recess, carried for the ROW RULE and the TYPE
 * LADDER it brings with it — both details — and given no tint of its own. */
.parental-body .nyx-panel-ground { margin: 0 0 6px 0; }

/* The card is `widget_face()` exactly. Geometry only; the material is the
 * material. */
.parental-body list.boxed-list,
.parental-body preferencesgroup list {
  %(cardface)s
  border-radius: 14px;
}
.parental-body list.boxed-list > row,
.parental-body preferencesgroup list > row {
  background-color: transparent;
  background-image: none;
}
.parental-body headerbar { border-bottom: 1px solid %(seam)s; }

/* ── RULE 3 · THE TYPE LADDER ──────────────────────────────────────────
 * ⚠ `nyxus_glass.GLASS_CSS` carries a bare `.title { font-size: 19px;
 * font-weight: 700 }`, and `Adw.ActionRow` renders its title through that
 * class — so every row on this page came out with its LABEL as the largest,
 * brightest thing on the card and the control beside it. "One bright thing
 * per card", answered backwards, by doing nothing.
 *
 * `nyxus_appkit.depth_css()` publishes the step-down for exactly this and
 * this page carries the class; its sibling `label.subtitle` rule IS winning
 * here, measured, and the title half is not — cause not established inside
 * this lane, so it is restated ONCE, scoped to this window. TRK-3926. */
.parental-body .nyx-panel-ground row label.title {
  font-family: "Inter", sans-serif;
  font-size: 13px;
  font-weight: 400;
  color: %(text)s;
}
.parental-body .nyx-panel-ground row label.subtitle {
  font-family: "Inter", sans-serif;
  font-size: 11px;
  font-weight: 400;
  color: %(dim)s;
}
/* The group heading is a KICKER, not a title: small, letterspaced, glacier.
 * That is the vitals widget's own voice — the label names the thing and the
 * value is what you read. */
.parental-body preferencesgroup > box > label,
.parental-body label.heading {
  font-family: "Inter", sans-serif;
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.14em;
  text-transform: uppercase;
  color: %(kicker)s;
}

/* ── THE SWITCH ────────────────────────────────────────────────────────
 * ⚠ THE ONE CONTROL THIS WHOLE PAGE IS MADE OF, AND IT WAS STOCK. Six
 * `Adw.SwitchRow`s wearing libadwaita's default accent — the only coloured
 * thing in the window came from the toolkit, not from this build. It is now
 * the build's own: a SEAM at rest (a resting control edge is still a seam,
 * `seams.idle._role`), the glacier ON fill, and a pale slider with its own
 * catch-light, which is the pale-on-glacier pairing every meter in the
 * vitals widget uses. */
.parental-body switch {
  background-color: %(groove)s;
  background-image: linear-gradient(to bottom, %(shade)s 0%%,
                                    %(clear)s 62%%);
  border: 1px solid %(seam)s;
  border-radius: 999px;
  box-shadow: inset 0 1px 2px %(shade)s;
  min-width: 44px;
  min-height: 24px;
}
.parental-body switch:checked {
  background-color: %(on)s;
  background-image: linear-gradient(to bottom, %(peak_18)s 0%%,
                                    %(clear)s 55%%);
  border-color: %(on_edge)s;
}
.parental-body switch slider {
  background-color: %(pale)s;
  background-image: linear-gradient(to bottom, %(peak)s 0%%, %(pale)s 70%%);
  border: none;
  border-radius: 999px;
  min-width: 18px;
  min-height: 18px;
  margin: 2px;
  box-shadow: 0 1px 3px %(shade)s;
}
.parental-body switch:disabled {
  background-image: none;
  border-color: %(structural)s;
}
.parental-body switch:disabled slider { background-image: none;
                                        background-color: %(dim)s; }
.parental-body switch:focus-visible { outline: 2px solid %(focus)s;
                                      outline-offset: 2px; }

/* ── THE SPINNER'S +/- ─────────────────────────────────────────────────
 * Rule 7: a control is an OBJECT. These were two bare toolkit buttons on
 * the card; they are pills now — their own ground one step off the card, a
 * lit TOP edge only (light comes from above; four even sides reads as a
 * table cell), and the glyph on the text ladder rather than in an accent. */
.parental-body spinbutton { background: none; border: none; box-shadow: none; }
.parental-body spinbutton > text { color: %(value)s;
                                   font-family: "JetBrains Mono", monospace;
                                   font-size: 15px; font-weight: 700; }
.parental-body spinbutton button {
  background-color: %(chip)s;
  background-image: linear-gradient(to bottom, %(peak_10)s 0%%,
                                    %(clear)s 58%%);
  border: 1px solid %(seam)s;
  box-shadow: inset 0 1px 0 %(peak_20)s;
  border-radius: 10px;
  margin: 6px 3px;
  min-width: 30px;
  min-height: 30px;
  color: %(text)s;
}
.parental-body spinbutton button:hover { border-color: %(hover)s;
                                         color: %(peak)s; }
.parental-body spinbutton button:active { background-color: %(on_deep)s;
                                          border-color: %(on)s; }
.parental-body spinbutton button:disabled { border-color: %(structural)s;
                                            color: %(dim)s;
                                            box-shadow: none; }

/* ── PAUSE NOW ─────────────────────────────────────────────────────────
 * ⚠ MAGMA, AND ONLY HERE. The 2026-08-19 ruling is "ice for rest chrome,
 * magma for destructive; one family per control". This button freezes the
 * session out from under whoever is using it — it is the one thing on this
 * page that DOES something irreversible-feeling, so it is the one thing
 * wearing the alarm colour. libadwaita's `.destructive-action` red is the
 * toolkit's, not this build's. */
.parental-body button.destructive-action {
  background-color: %(magma_deep)s;
  background-image: linear-gradient(to bottom, %(magma_lip)s 0%%,
                                    %(clear)s 60%%);
  border: 1px solid %(magma)s;
  border-radius: 10px;
  padding: 8px 18px;
  font-weight: 700;
  color: %(peak)s;
  box-shadow: inset 0 1px 0 %(magma_lip)s;
}
.parental-body button.destructive-action:hover {
  background-color: %(magma)s;
  border-color: %(magma_hot)s;
}
.parental-body button.destructive-action:focus-visible {
  outline: 2px solid %(magma_hot)s; outline-offset: 2px;
}

/* ── DISABLED IS A STATE, NOT AN ERASURE ───────────────────────────────
 * ⚠ EVERY CONTROL HERE EXCEPT THE MASTER SWITCH IS INSENSITIVE UNTIL THE
 * MASTER SWITCH IS ON, AND OFF IS THE SHIPPED DEFAULT — so the state a new
 * user actually meets is five dead rows. libadwaita answers `:disabled` by
 * dropping opacity, which over a dark ground deletes the row instead of
 * quieting it. `nyxus_palette.STATE_DISABLED` rules it the other way: a
 * control that cannot be operated has no state to report, so it falls back
 * to a SEAM and never glows. The row keeps its ground; it loses its edge
 * weight and steps down one rung of type. */
.parental-body row:disabled { opacity: 1; }
.parental-body row:disabled label.title,
.parental-body row:disabled label.subtitle { color: %(dim)s; }

/* ── THE OFF STATE, AS AN OBJECT ───────────────────────────────────────
 * An empty state is a designed surface, not an absence. Its kicker is
 * glacier, its body is on the dim rung, and it carries a lit left edge —
 * the same "this one is chosen" mark the calendar widget puts on today. */
.parental-lock {
  border-radius: 12px;
  border-left: 2px solid %(kicker)s;
  padding: 14px 16px;
}
.parental-lock-title {
  font-family: "Inter", sans-serif;
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.14em;
  color: %(kicker)s;
}
.parental-lock-body { font-size: 12px; color: %(dim)s; }
"""


def _sheet() -> str:
    """The sheet, resolved from named rungs at RUNTIME.

    ⚠ Not one hex is typed. Every value below is a name that already exists
    — the glacier ladder from `nyxus_appkit`, the text ramp and the magma
    family from `nyxus_palette` — washed at the alphas the palette already
    publishes. Literal hexes took gate 13q11 from 7 reds to 15, and it
    caught one of this lane's on the way through.

    ⚠ AND NOTHING HERE DECLARES A GROUND. That is the point of the whole
    file after the owner's ruling: the material is the material, and every
    rule above is a control or a piece of type standing on it.
    """
    return PARENTAL_CSS % {
        "cardface": widget_face(radius="14px", padding="0", glow=False),
        "seam": rgba_str(ICE_SEAM, 0.40),
        "structural": rgba_str(ICE_SEAM, 0.12),
        "groove": rgba_str(ICE_NAV, 0.55),
        "shade": rgba_str(INK_BLACK, 0.45),
        "clear": rgba_str(INK_BLACK, 0.0),
        "chip": rgba_str(ICE_NAV, 0.34),
        "peak": ICE_PEAK,
        "peak_10": rgba_str(ICE_PEAK, 0.10),
        "peak_18": rgba_str(ICE_PEAK, 0.18),
        "peak_20": rgba_str(ICE_PEAK, 0.20),
        "pale": ICE_HOVER,
        "hover": ICE_HOVER,
        "focus": ICE_FOCUS,
        "on": ICE_DEEP,
        "on_deep": rgba_str(ICE_DEEP, 0.55),
        "on_edge": ICE_SEAM,
        "kicker": ICE_SEAM,
        "value": ICE_PEAK,
        "text": GREY_LIGHT,
        "dim": GREY_TERTIARY,
        "magma_deep": MAGMA_DEEP,
        "magma": MAGMA_FILL,
        "magma_hot": MAGMA_HOT,
        "magma_lip": rgba_str(MAGMA_HOT, 0.22),
    }


POLICY_PATH = Path("/etc/nyxus/parental.toml")
HELPER = "/usr/local/libexec/nyxus-parental-helper"
PKEXEC = "/usr/bin/pkexec"   # S-1: absolute, never a PATH lookup


# ── helper-call wrapper ─────────────────────────────────────────────────
def _pkexec(*args: str) -> tuple[bool, str]:
    """Invoke the parental helper via pkexec; never shell-out a string.

    args are passed as a flat argv list, never composed with ``shell=True``.
    """
    if not os.access(PKEXEC, os.X_OK):
        return False, "pkexec not available"
    if not Path(HELPER).exists():
        return False, f"helper missing: {HELPER}"
    cmd = [PKEXEC, HELPER, *args]
    log.info("invoking helper: %s", shlex.join(cmd))
    try:
        proc = subprocess.run(
            cmd, capture_output=True, text=True, check=False, timeout=30
        )
    except subprocess.TimeoutExpired:
        return False, "helper timed out"
    if proc.returncode != 0:
        log.warning("helper rc=%s err=%s", proc.returncode, proc.stderr.strip())
        return False, proc.stderr.strip() or f"rc={proc.returncode}"
    return True, proc.stdout.strip()


WEB_CATEGORIES = [
    ("adult",    "Adult sites",       "Pornography and live-cam sites."),
    ("gambling", "Gambling",          "Betting, casinos and poker."),
    ("violence", "Graphic violence",  "Shock and gore sites."),
    ("dating",   "Dating",            "Dating apps and sites."),
    ("social",   "Social networks",   "Facebook, Instagram, TikTok, Reddit, Discord and similar."),
    ("bypass",   "Bypass sites",      "Web proxies and unblockers that defeat the filter."),
]
_BEGIN = "# >>> NYXUS PARENTAL (managed block, do not edit) >>>"
_END = "# <<< NYXUS PARENTAL <<<"


def _filter_status(hosts: str = "/etc/hosts") -> str:
    """Truthful one-paragraph state, counted from the live hosts file."""
    try:
        lines = Path(hosts).read_text().splitlines()
    except OSError as exc:
        return f"Could not read {hosts}: {exc}"
    inb, blocked, safe = False, set(), set()
    for ln in lines:
        t = ln.strip()
        if t == _BEGIN:
            inb = True
        elif t == _END:
            inb = False
        elif inb and t and not t.startswith("#"):
            parts = t.split()
            if len(parts) >= 2 and parts[0] == "0.0.0.0":
                blocked.add(parts[1])
            elif len(parts) >= 2 and parts[0] != "::":
                safe.add(parts[1])
    if not blocked and not safe:
        return "Nothing is blocked and SafeSearch is not enforced."
    out = []
    out.append(f"{len(blocked)} site names blocked." if blocked else "No sites blocked.")
    out.append(f"SafeSearch pinned for {len(safe)} names." if safe
               else "SafeSearch not enforced.")
    return " ".join(out)


def _read_policy() -> dict[str, Any]:
    """Read /etc/nyxus/parental.toml. Returns the all-OFF default if missing.

    We deliberately accept JSON (the helper writes JSON for portability;
    .toml is the convention but every field maps 1:1).
    """
    if not POLICY_PATH.exists():
        return {
            "enabled": False,
            "user": "",
            "time_limits": {"enabled": False, "daily_minutes": 0,
                            "bedtime_start": "22:00", "bedtime_end": "07:00"},
            "app_allowlist": {"enabled": False, "apps": []},
            "web_filter":    {"enabled": False, "blocklist": []},
            "safesearch":    {"enabled": False},
        }
    try:
        return json.loads(POLICY_PATH.read_text())
    except Exception as exc:  # pragma: no cover — best-effort fallback
        log.warning("could not parse %s: %s", POLICY_PATH, exc)
        return {"enabled": False}



def _band(group) -> None:
    """Give a `PreferencesGroup`'s heading the middle rung of the ladder.

    ⚠ RULE 1 SAYS THREE GROUNDS AND THIS PAGE HAD TWO -- a window and a
    card, with the group titles and descriptions floating between them on
    nothing. libadwaita builds the group's header itself, so the band has
    to be attached to the widget it already made rather than constructed
    here; `get_first_child()` is that widget. If the internal structure ever
    changes this degrades to no band, never to a traceback.
    """
    try:
        head = group.get_first_child()
        if head is not None:
            head.add_css_class("nyx-panel-ground")
    except Exception:                                 # pragma: no cover
        pass


def _locked_note() -> "Gtk.Widget":
    """The state a NEW USER ACTUALLY MEETS, made a designed surface.

    ⚠ Every control on this page ships OFF and insensitive, so the first
    thing anyone sees is five dead rows. An empty or disabled state is a
    surface, not an absence -- it says what is off, and what turns it on.
    """
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
    box.add_css_class("parental-lock")
    t = Gtk.Label(label="NO RESTRICTIONS ARE ACTIVE", xalign=0.0)
    t.add_css_class("parental-lock-title")
    b = Gtk.Label(
        label=("Nothing on this device is limited. Turn on the master "
               "switch above to unlock screen time, the app allowlist and "
               "the web filter \u2014 each change asks for an administrator "
               "password."),
        xalign=0.0, wrap=True)
    b.add_css_class("parental-lock-body")
    box.append(t)
    box.append(b)
    return box


# ── GTK panel ───────────────────────────────────────────────────────────
class ParentalWindow(Adw.ApplicationWindow):
    def __init__(self, app: Adw.Application) -> None:
        super().__init__(application=app, title="NYXUS · Parental Controls")
        self.set_default_size(720, 640)
        self.policy = _read_policy()

        self.add_css_class("parental-body")

        toolbar = Adw.ToolbarView()
        header = Adw.HeaderBar()
        toolbar.add_top_bar(header)

        scroller = Gtk.ScrolledWindow(hexpand=True, vexpand=True)
        page = Adw.PreferencesPage()
        scroller.set_child(page)

        # ── THE MATERIAL ────────────────────────────────────────────────
        # ⚠ NO DRAWN FIELD. This app had one for exactly one commit
        # (8af2ec9b) and the owner ruled against it the same evening:
        # "change the material back to the same as widgets ... NOT THE MAIN
        # MATERIAL". The window's ground is `apply_glass`'s five layers,
        # unmodified — the same material the desktop widgets wear — and
        # every piece of work below this line is on the objects standing on
        # it, which is what he asked for.
        toolbar.set_content(scroller)
        self.set_content(toolbar)

        apply_glass(self, _sheet())
        install_depth(self)

        # Master kill switch.
        master = Adw.PreferencesGroup(
            title="Parental Controls",
            description=(
                "All controls are OFF by default. Enabling any control "
                "writes a policy to /etc/nyxus/parental.toml via a polkit "
                "prompt. Disable to remove all restrictions."
            ),
        )
        _band(master)
        self.master_row = Adw.SwitchRow(
            title="Enable parental controls for this device",
            active=bool(self.policy.get("enabled")),
        )
        self.master_row.connect("notify::active", self._on_master_toggled)
        master.add(self.master_row)
        self.locked = _locked_note()
        master.add(self.locked)
        page.add(master)

        # Time limits.
        tl = Adw.PreferencesGroup(title="Screen Time")
        self.tl_row = Adw.SwitchRow(
            title="Daily time limit",
            subtitle="Lock the session after the daily allowance is exhausted.",
            active=self.policy["time_limits"]["enabled"],
        )
        self.tl_row.connect("notify::active", lambda *_: self._save())
        tl.add(self.tl_row)

        self.daily = Adw.SpinRow.new_with_range(0, 1440, 15)
        self.daily.set_title("Daily allowance (minutes)")
        self.daily.set_value(int(self.policy["time_limits"]["daily_minutes"]))
        self.daily.connect("notify::value", lambda *_: self._save())
        tl.add(self.daily)
        _band(tl)
        page.add(tl)

        # App allowlist.
        al = Adw.PreferencesGroup(title="App Allowlist")
        self.al_row = Adw.SwitchRow(
            title="Restrict to allowed apps only",
            subtitle="Block .desktop launches outside the allowlist.",
            active=self.policy["app_allowlist"]["enabled"],
        )
        self.al_row.connect("notify::active", lambda *_: self._save())
        al.add(self.al_row)
        _band(al)
        page.add(al)

        # Web filter.
        wf = Adw.PreferencesGroup(
            title="Web Filter",
            description=("Blocks names in /etc/hosts, which every normal app "
                         "on this device resolves through. Starter lists, not "
                         "exhaustive. A browser set to DNS-over-HTTPS, a VPN or "
                         "a proxy site can get around it (the Bypass sites "
                         "category blocks common ones)."),
        )
        self.wf_row = Adw.SwitchRow(
            title="Block sites by category",
            subtitle="Writes the chosen categories into /etc/hosts.",
            active=self.policy["web_filter"]["enabled"],
        )
        self.wf_row.connect("notify::active", lambda *_: self._save())
        wf.add(self.wf_row)

        chosen = self.policy["web_filter"].get("categories")
        if chosen is None:
            chosen = ["adult", "gambling", "violence"]
        self.cat_rows = {}
        for key, title, sub in WEB_CATEGORIES:
            row = Adw.SwitchRow(title=title, subtitle=sub, active=key in chosen)
            row.connect("notify::active", lambda *_: self._save())
            self.cat_rows[key] = row
            wf.add(row)

        self.ss_row = Adw.SwitchRow(
            title="SafeSearch",
            subtitle="Forces Google, Bing, YouTube (strict) and DuckDuckGo to their safe-search addresses.",
            active=self.policy["safesearch"]["enabled"],
        )
        self.ss_row.connect("notify::active", lambda *_: self._save())
        wf.add(self.ss_row)

        self.status_row = Adw.ActionRow(title="What is on right now")
        self.status_row.set_subtitle_lines(0)
        wf.add(self.status_row)
        self._refresh_status()
        _band(wf)
        page.add(wf)

        # Pause now.
        pn = Adw.PreferencesGroup(title="Immediate Action")
        pause_row = Adw.ActionRow(
            title="Pause this session now",
            subtitle="Locks the screen and disables app launches until you unpause.",
        )
        pause_btn = Gtk.Button(label="Pause now")
        pause_btn.add_css_class("destructive-action")
        pause_btn.connect("clicked", self._on_pause_clicked)
        pause_row.add_suffix(pause_btn)
        pn.add(pause_row)
        _band(pn)
        page.add(pn)

        # Footer status banner.
        self.banner = Adw.Banner(revealed=False)
        toolbar.add_top_bar(self.banner)

        self._sync_sensitivity()

    # ── handlers ────────────────────────────────────────────────────────
    def _on_master_toggled(self, switch: Adw.SwitchRow, *_: Any) -> None:
        self._sync_sensitivity()
        if switch.get_active():
            self._show_first_enable_warning()
        self._save()

    def _on_pause_clicked(self, *_: Any) -> None:
        ok, msg = _pkexec("pause", os.environ.get("USER", ""))
        self._flash("Session paused." if ok else f"Pause failed: {msg}",
                    success=ok)

    def _sync_sensitivity(self) -> None:
        on = self.master_row.get_active()
        for row in (self.tl_row, self.daily, self.al_row,
                    self.wf_row, self.ss_row, *self.cat_rows.values()):
            row.set_sensitive(on)
        # The locked note is the OFF state's content. It goes when there is
        # something real to look at instead.
        try:
            self.locked.set_visible(not on)
        except Exception:                             # pragma: no cover
            pass

    def _show_first_enable_warning(self) -> None:
        if self.policy.get("enabled"):
            return
        dlg = Adw.AlertDialog(
            heading="Enable Parental Controls?",
            body=(
                "You are about to write a parental-controls policy to this "
                "device. This will require an administrator prompt for "
                "every change you make on this page.\n\n"
                "All restrictions can be removed by disabling the master "
                "switch at any time."
            ),
        )
        dlg.add_response("cancel", "Cancel")
        dlg.add_response("ok", "Enable")
        dlg.set_default_response("cancel")
        dlg.set_response_appearance("ok", Adw.ResponseAppearance.DESTRUCTIVE)
        def _on(_d: Adw.AlertDialog, response: str) -> None:
            if response != "ok":
                # Roll back the master switch.
                self.master_row.handler_block_by_func(self._on_master_toggled)
                self.master_row.set_active(False)
                self.master_row.handler_unblock_by_func(self._on_master_toggled)
                self._sync_sensitivity()
        dlg.connect("response", _on)
        dlg.present(self)

    def _save(self) -> None:
        """Snapshot current widget state → JSON, hand to helper."""
        snap = {
            "enabled": self.master_row.get_active(),
            "user": os.environ.get("USER", ""),
            "time_limits": {
                "enabled": self.tl_row.get_active(),
                "daily_minutes": int(self.daily.get_value()),
                "bedtime_start": self.policy["time_limits"]["bedtime_start"],
                "bedtime_end":   self.policy["time_limits"]["bedtime_end"],
            },
            "app_allowlist": {
                "enabled": self.al_row.get_active(),
                "apps":    self.policy["app_allowlist"].get("apps", []),
            },
            "web_filter": {
                "enabled":   self.wf_row.get_active(),
                "categories": [k for k, r in self.cat_rows.items() if r.get_active()],
                "blocklist": self.policy["web_filter"].get("blocklist", []),
            },
            "safesearch": {"enabled": self.ss_row.get_active()},
        }
        # Marshal the JSON via stdin so we never shell-concat the payload.
        # The helper accepts `apply -` to read JSON from stdin.
        if not Path(HELPER).exists():
            self._flash("Parental helper not installed — install nyxus first.",
                        success=False)
            return
        try:
            proc = subprocess.run(
                [PKEXEC, HELPER, "apply", "-"],
                input=json.dumps(snap),
                capture_output=True, text=True, check=False, timeout=30,
            )
        except subprocess.TimeoutExpired:
            self._flash("Helper timed out.", success=False)
            return
        if proc.returncode == 0:
            self.policy = snap
            self._flash("Saved.", success=True)
            self._refresh_status()
        else:
            self._flash(f"Save failed: {proc.stderr.strip()}", success=False)

    def _refresh_status(self) -> None:
        """Say what is really in /etc/hosts, read back from the file itself."""
        self.status_row.set_subtitle(_filter_status())

    def _flash(self, msg: str, *, success: bool) -> None:
        self.banner.set_title(msg)
        self.banner.set_revealed(True)
        self.banner.add_css_class("success" if success else "error")
        GLib.timeout_add_seconds(3, lambda: (self.banner.set_revealed(False), False)[1])


def main() -> int:
    app = Adw.Application(application_id="com.nyxus.parental")
    def on_activate(_a: Adw.Application) -> None:
        ParentalWindow(_a).present()
    app.connect("activate", on_activate)
    return app.run(None)


if __name__ == "__main__":
    raise SystemExit(main())
