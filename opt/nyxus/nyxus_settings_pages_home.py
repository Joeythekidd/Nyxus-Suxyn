#!/usr/bin/env python3
# ╔══════════════════════════════════════════════════════════════════════╗
# ║  ⚠  RETIRED — THIS IS THE OLD GTK SETTINGS. DO NOT USE IT.           ║
# ║                                                                      ║
# ║  THE REAL SETTINGS IS THE GLASS QML ONE IN THE SHELL:                ║
# ║      shell/Settings.qml  +  38 shell/SetPage*.qml                    ║
# ║      opened by:  nyxus-settings   ->  qs ipc call qmlsettings engage ║
# ║      window class:  org.quickshell        (this app: io.nyxus.settings)
# ║                                                                      ║
# ║  Owner ruling 2026-08-19: "one glass Settings". `/usr/local/bin/     ║
# ║  nyxus-settings` records it and says "Do not fall back to GTK".      ║
# ║  Owner ruling 2026-09-07: hide it, label it, DO NOT DELETE IT — so   ║
# ║  that anyone who finds this file knows which one to use.             ║
# ║                                                                      ║
# ║  Nothing launches this: the .desktop entry, the Start menu and the   ║
# ║  side panel all go through the wrapper to the QML window. It is      ║
# ║  reachable only by running this path directly, which is how it got   ║
# ║  onto the owner's screen by mistake on 2026-09-07.                   ║
# ║                                                                      ║
# ║  ⚠ KEPT ON PURPOSE. It is ~30k lines with its page modules and its   ║
# ║  backends are still read for reference. Deleting it is the owner's   ║
# ║  call and he has explicitly declined it.                             ║
# ╚══════════════════════════════════════════════════════════════════════╝
"""nyxus_settings_pages_home — WIP-651 flagship: Settings HOME as a
glanceable dashboard.

The first thing a user sees in Settings stops being a plain grid of
category tiles and becomes the "everything is fine" surface: a top
status strip of kit NamedCards carrying REAL states — the protection
summary (the SAME reads HEMERA's ring uses, imported from
nyxus_settings_pages_system, never duplicated), the pending-updates
count (the existing auto-check read), the latest snapper restore point,
and a compact CPU/mem/disk vitals card — with the category navigation
below it, restyled as kit cards in the owner's gallery language.

The laws this surface lives under:

  * NO POLLING. Every state is a cheap one-shot read gathered off the
    GTK thread when the page maps; re-mapping Home (coming back from a
    category) refreshes it. There is no GLib.timeout_add in this file,
    and the gate that covers it greps for exactly that.
  * NO WRITES. Home is a glance surface. Every card's click is a
    deep-link through the existing registry navigation
    (win.navigate_to_section / win._enter_category — the same
    `nyxus-settings <key>` semantics); actions live on their pages.
  * HONEST UNKNOWNS. Any state that cannot be read says "unknown"
    (HEMERA's rule) — never a fake green, never an invented number.
  * KIT-ONLY construction (the §5 contract in
    docs/BRIEF_AGENT_BE_2026-08-15.md): PageScaffold + SectionHeader +
    CardGrid + NamedCard, colours only through the kit/palette ladder,
    no new CSS classes, no new hex literals.

Like the other pages modules this is a LIMB of nyxus_settings, not a
peer: it binds the host's shared machinery at import time and is
imported by SettingsWindow._build_home exactly once, at runtime, when
the host module is already alive in sys.modules. Ships in BOTH trees
byte-identical (the two-copy rule; audit item 15's union walk holds the
pair in lockstep).
"""

from __future__ import annotations

import os
import shutil
import sys as _sys
import threading
from pathlib import Path
from typing import Optional

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import GLib, Gtk  # noqa: E402


def _host_module():
    """The module that owns the shared Settings machinery — same lookup
    order as the other pages modules, for the same reason: when Settings
    runs as a script the host lives in sys.modules as "__main__", and
    importing "nyxus_settings" by name there would execute the whole
    host a second time."""
    m = _sys.modules.get("nyxus_settings")
    if m is not None and hasattr(m, "SectionPage"):
        return m
    m = _sys.modules.get("__main__")
    if m is not None and hasattr(m, "SectionPage"):
        return m
    import nyxus_settings as m2
    return m2


_S = _host_module()

_KIT        = _S._KIT
SECTIONS    = _S.SECTIONS
GLYPHS      = _S.GLYPHS
status_pill = _S.status_pill
log         = _S.log

# The shared posture reads — the SAME functions the HEMERA ring uses
# (collect_ring_posture / ring_verdicts, module level in the system
# pages module). Imported, never copied: if this import fails the
# protection/updates/restore cards degrade to an honest "unknown", they
# never grow their own second copy of a read.
try:
    import nyxus_settings_pages_system as _SYS
except Exception:  # pragma: no cover — stale ~/.nyxus farm only
    _SYS = None


# ── vitals: cheap one-shot reads, no subprocess, no polling ──────────────
def read_vitals() -> dict:
    """CPU load, memory, disk — /proc and statvfs only, gathered once per
    page map. Anything unreadable stays None and is SHOWN as unknown."""
    v: dict = {"load1": None, "ncpu": None,
               "mem_used": None, "mem_total": None,
               "disk_used": None, "disk_total": None}
    try:
        v["load1"] = os.getloadavg()[0]
        v["ncpu"] = os.cpu_count()
    except Exception:
        pass
    try:
        info = {}
        for line in Path("/proc/meminfo").read_text().splitlines():
            k, _, rest = line.partition(":")
            info[k.strip()] = rest.strip()
        total = int(info["MemTotal"].split()[0]) * 1024
        avail = int(info["MemAvailable"].split()[0]) * 1024
        v["mem_total"] = total
        v["mem_used"] = max(0, total - avail)
    except Exception:
        pass
    try:
        du = shutil.disk_usage("/")
        v["disk_total"] = du.total
        v["disk_used"] = du.used
    except Exception:
        pass
    return v


def _gib(n: Optional[int]) -> str:
    return "?" if n is None else f"{n / (1024 ** 3):.1f}"


# ── previews (HEMERA's precedent: the host status_pill in the slot) ──────
def _pill_preview(label: str, kind: str) -> Gtk.Widget:
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    box.set_halign(Gtk.Align.CENTER)
    box.set_valign(Gtk.Align.CENTER)
    box.set_margin_top(14)
    box.set_margin_bottom(6)
    pill = status_pill(label, kind)
    pill.set_halign(Gtk.Align.CENTER)
    box.append(pill)
    return box


def _glyph_preview(glyph_key: str) -> Gtk.Widget:
    """A category card's face: its first section's glyph, large. Pango
    markup only — no new CSS, the ink colour is inherited."""
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    box.set_halign(Gtk.Align.CENTER)
    box.set_valign(Gtk.Align.CENTER)
    box.set_margin_top(16)
    box.set_margin_bottom(8)
    lbl = Gtk.Label()
    lbl.set_markup('<span size="22pt">%s</span>'
                   % GLib.markup_escape_text(GLYPHS.get(glyph_key, "◆")))
    box.append(lbl)
    return box


class HomeDashboard(Gtk.ScrolledWindow):
    """Level 1. Built once per window; the status strip re-reads on every
    map (one-shot, threaded, idle-filled) — never on a timer."""

    def __init__(self, win) -> None:
        super().__init__()
        self.win = win
        self._busy = False
        self.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.set_vexpand(True)

        sc = _KIT.PageScaffold()
        sc.add_header(
            "NYXUS Settings",
            "Everything at a glance — pick a category, or just start "
            "typing to search")

        # ── the status strip (real states land via _fill) ────────────
        self._strip_slot = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self._strip_slot.append(self._build_strip(None))
        sc.add(self._strip_slot)

        # ── the categories, in the gallery language ──────────────────
        sc.add_header(
            "Categories",
            "Every page, grouped the way the sidebar groups them")
        sc.add(self._build_categories())

        self.set_child(sc)
        # Refresh on (re)map only — the no-poll law. Mapping fires when
        # Home first shows and every time the user comes back to it.
        self.connect("map", self._on_map)

    # ── the status strip ─────────────────────────────────────────────
    def _build_strip(self, data: Optional[dict]) -> Gtk.Widget:
        """Four NamedCards. data=None renders the honest 'reading…'
        state; a filled dict renders what was actually read."""
        # Three per line, not four: the strip carries SIX cards since the
        # single "Vitals" card became Processor / Memory / Storage, and
        # 3+3 is a grid where 4+2 is a row with a gap in it.
        grid = _KIT.CardGrid(max_per_line=3, min_per_line=2)

        posture = (data or {}).get("posture")
        verdicts = (data or {}).get("verdicts")
        vitals = (data or {}).get("vitals")
        reading = data is None

        # 1 · Protection — the HEMERA summary.
        if reading:
            p_note, p_pill, p_kind = "Reading the system…", "…", "info"
        elif not verdicts:
            p_note, p_pill, p_kind = \
                "unknown — protection state could not be read", "?", "warn"
        else:
            ok = sum(1 for x in verdicts.values() if x)
            total = len(verdicts)
            # The last two arrived with WIP-666 — Hemera's scan recency and
            # whether a quarantined file is waiting for the person. The
            # count and the total are already derived from `verdicts`, so
            # this map is the only thing a new state needs here.
            names = {"firewall": "firewall", "apparmor": "System Shield",
                     "snapshots": "restore points", "updates": "updates",
                     "scan": "recent scan",
                     "quarantine": "quarantine decisions"}
            lagging = [names.get(k, k) for k, x in verdicts.items() if not x]
            p_note = ("All protections standing" if not lagging
                      else "Needs attention: " + " · ".join(lagging))
            p_pill = f"{ok}/{total}"
            p_kind = ("ok" if not lagging
                      else ("danger" if ok == 0 else "warn"))
        grid.add_card(_KIT.NamedCard(
            "Protection", note=p_note, slug="hemera",
            preview=_pill_preview(p_pill, p_kind)),
            lambda _b: self.win.navigate_to_section("security"))

        # 2 · Updates — the existing auto-check count + upgrade recency.
        if reading:
            u_note, u_pill, u_kind = "Reading the system…", "…", "info"
        elif posture is None:
            u_note, u_pill, u_kind = \
                "unknown — update state could not be read", "?", "warn"
        else:
            pending = posture.get("pending")
            days = posture.get("upgrade_days")
            fresh = bool((verdicts or {}).get("updates"))
            last = ("last full upgrade "
                    + (f"{days} day(s) ago" if days is not None
                       else "unknown"))
            if pending is None:
                u_note = "pending count unknown · " + last
                u_pill, u_kind = "?", ("ok" if fresh else "warn")
            else:
                u_note = f"{pending} pending · " + last
                u_pill = str(pending) if pending else "0"
                u_kind = "ok" if fresh else "warn"
        grid.add_card(_KIT.NamedCard(
            "Updates", note=u_note, slug="pacman",
            preview=_pill_preview(u_pill, u_kind)),
            lambda _b: self.win.navigate_to_section("updates"))

        # 3 · Restore points — the snapper read Backup relies on.
        if reading:
            r_note, r_pill, r_kind = "Reading the system…", "…", "info"
        elif posture is None:
            r_note, r_pill, r_kind = \
                "unknown — snapshot state could not be read", "?", "warn"
        else:
            snap = posture.get("snap_latest")
            known = bool(posture.get("snap_known"))
            if snap:
                r_note, r_pill, r_kind = f"Latest: {snap[:34]}", "OK", "ok"
            elif known:
                r_note, r_pill, r_kind = "No snapshots yet", "NONE", "warn"
            else:
                r_note, r_pill, r_kind = \
                    "unknown — state needs Backup to read", "?", "warn"
        grid.add_card(_KIT.NamedCard(
            "Restore points", note=r_note, slug="snapper",
            preview=_pill_preview(r_pill, r_kind)),
            lambda _b: self.win.navigate_to_section("backup"))

        # 4·5·6 · Processor, Memory, Storage — one reading, one tile, one
        # dial each.
        #
        # This WAS a single "Vitals" card whose note read
        #   "load 0.42 / 8 cores · mem 5.2 of 15.4 GiB · disk 78% used"
        # — three readings crammed into one ellipsised line, which is the
        # same complaint the owner made about the Storage page on
        # 2026-08-16, and the fourteen references he sent to explain what
        # he wanted (the IQON dashboard, the Steam client) give every
        # reading its own tile and its own dial without exception.
        #
        # NOTHING NEW IS READ. `read_vitals()` already gathered all three
        # once per page map; this only stops throwing two of them away
        # into a shared string. The no-polling rule is untouched.
        def _band(p: float) -> str:
            return "ok" if p < 70.0 else ("warn" if p < 90.0 else "danger")

        def _face(p: Optional[float]) -> str:
            # "…" while reading and "?" when the read FAILED are different
            # facts and must not share a face — one resolves on its own and
            # the other never will.
            return "…" if reading else ("?" if p is None else f"{p:.0f}%")

        # Processor — load1 against the CORE COUNT, because a load average
        # on its own means nothing: 1.00 is 12% of an eight-core machine
        # and 100% of a single-core one. `read_vitals` already pairs them.
        c_pct: Optional[float] = None
        c_note = ("Reading the system…" if reading
                  else "unknown — load average could not be read")
        if not reading and vitals and vitals.get("load1") is not None \
                and vitals.get("ncpu"):
            c_pct = vitals["load1"] * 100.0 / vitals["ncpu"]
            c_note = (f"load {vitals['load1']:.2f} across "
                      f"{vitals['ncpu']} cores")
        grid.add_card(_KIT.NamedCard(
            "Processor", note=c_note, slug="load average",
            preview=_KIT.gauge_preview(
                c_pct, _face(c_pct),
                "info" if c_pct is None else _band(c_pct))),
            lambda _b: self.win.navigate_to_section("power"))

        # Memory — MemAvailable, not MemFree, which is what read_vitals
        # already subtracts. Cache counted as "used" would show a healthy
        # Linux box at 95% and send someone hunting a problem they do not
        # have.
        m_pct: Optional[float] = None
        m_note = ("Reading the system…" if reading
                  else "unknown — memory could not be read")
        if not reading and vitals and vitals.get("mem_total"):
            m_pct = vitals["mem_used"] * 100.0 / vitals["mem_total"]
            m_note = (f"{_gib(vitals['mem_used'])} of "
                      f"{_gib(vitals['mem_total'])} GiB in use")
        grid.add_card(_KIT.NamedCard(
            "Memory", note=m_note, slug="in use",
            preview=_KIT.gauge_preview(
                m_pct, _face(m_pct),
                "info" if m_pct is None else _band(m_pct))),
            lambda _b: self.win.navigate_to_section("about"))

        # Storage — the root filesystem, and the note leads with FREE
        # space because that is the number a person is actually looking
        # for when they open this card.
        d_pct: Optional[float] = None
        d_note = ("Reading the system…" if reading
                  else "unknown — disk usage could not be read")
        if not reading and vitals and vitals.get("disk_total"):
            d_pct = vitals["disk_used"] * 100.0 / vitals["disk_total"]
            d_note = (f"{_gib(vitals['disk_total'] - vitals['disk_used'])}"
                      f" GiB free of {_gib(vitals['disk_total'])}")
        grid.add_card(_KIT.NamedCard(
            "Storage", note=d_note, slug="this system",
            preview=_KIT.gauge_preview(
                d_pct, _face(d_pct),
                "info" if d_pct is None else _band(d_pct))),
            lambda _b: self.win.navigate_to_section("storage"))

        return grid

    # ── the category cards ───────────────────────────────────────────
    def _build_categories(self) -> Gtk.Widget:
        """DERIVED from SECTIONS like the tile grid always was — never a
        hardcoded list — so a section added to a new category appears
        here without anyone remembering to update Home. Clicking enters
        the category exactly as before (win._enter_category)."""
        grid = _KIT.CardGrid(max_per_line=3, min_per_line=2)
        cats: list = []
        first_glyph: dict = {}
        titles: dict = {}
        for sec in SECTIONS:
            cat = sec.category or "Other"
            if cat not in titles:
                cats.append(cat)
                titles[cat] = []
                first_glyph[cat] = sec.glyph
            titles[cat].append(sec.title)
        for cat in cats:
            note = " · ".join(titles[cat][:3])
            if len(titles[cat]) > 3:
                note += " …"
            grid.add_card(_KIT.NamedCard(
                cat, note=note,
                slug=f"{len(titles[cat])} pages",
                preview=_glyph_preview(first_glyph[cat])),
                lambda _b, c=cat: self.win._enter_category(c))
        return grid

    # ── one-shot refresh on map ──────────────────────────────────────
    def _on_map(self, *_a) -> None:
        if self._busy:
            return
        self._busy = True

        def worker():
            data: dict = {"posture": None, "verdicts": None}
            try:
                if _SYS is not None:
                    data["posture"] = _SYS.collect_ring_posture()
                    data["verdicts"] = _SYS.ring_verdicts(data["posture"])
            except Exception as e:  # pragma: no cover
                log.warning("home posture read: %s", e)
            try:
                data["vitals"] = read_vitals()
            except Exception:  # pragma: no cover
                data["vitals"] = None
            GLib.idle_add(self._fill, data)

        threading.Thread(target=worker, daemon=True).start()

    def _fill(self, data: dict) -> bool:
        old = self._strip_slot.get_first_child()
        if old is not None:
            self._strip_slot.remove(old)
        self._strip_slot.append(self._build_strip(data))
        self._busy = False
        return False


def build_home(win) -> Gtk.Widget:
    """The one entry point SettingsWindow._build_home calls."""
    return HomeDashboard(win)
