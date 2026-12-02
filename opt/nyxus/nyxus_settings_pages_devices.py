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
# ──────────────────────────────────────────────────────────────────────
#  NYXUS · Settings — device & hardware pages (WIP-651 phase 1, group 1)
# ──────────────────────────────────────────────────────────────────────
"""The 14 device/hardware Settings pages, split out of nyxus_settings.py
and rebuilt on the WIP-651 layout kit in the same pass (the owner's
ruling: split + restyle in ONE pass, "all the same exact layout").

Sections served (registry, deep-links and PAGE_CLASSES stay in
nyxus_settings.py — this module only defines the classes):

    display · sound · keyboard · mouse · bluetooth · printers ·
    cameras_mics · controllers · color · network · gaming · record ·
    datetime · about

Every group is a _KIT.KitGroup; pickable visual sets are kit NamedCard
grids; plain controls stay Adw rows (the kit-usage contract in
docs/BRIEF_AGENT_BE_2026-08-15.md §5 — rows are the control language,
cards are the choice language). Behaviour, preference keys, save paths
and deep-links are byte-preserved from the pre-split page bodies except
for the group constructors and the owner-locked About redesign ("the
birth certificate").

HOST BINDING. This module is glue-bound to nyxus_settings.py, never a
second copy of it: the chassis (SectionPage), the layout kit handle
(_KIT, including its degradation stubs), and every shared helper are
taken from the running host module at import time. nyxus_settings runs
as __main__ via the nyxus-settings launcher, so the host is looked up
there first; when nyxus_settings is imported as a library (the proof
harness, tooling), the fallback import returns the partially
initialised module — this file is imported after everything it needs
is defined, so both routes see the same objects and the app never
executes twice.

Ships in BOTH trees byte-identical (two-copy rule; staged by the
existing nyxus_*.py glob in build-iso.sh, held in lockstep by
audit.sh item 15's union walk, scanned by its no-terminal and
network-fetch gates like every other app file).
"""

from __future__ import annotations

import json
import os
import re
import secrets
import shlex
import subprocess
import sys
import textwrap
from datetime import datetime
from pathlib import Path
from typing import Callable, List, Optional, Tuple

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("Gdk", "4.0")
from gi.repository import Adw, Gdk, GLib, Gtk  # noqa: E402

# ── host binding (see module docstring) ──────────────────────────────
_host = sys.modules.get("__main__")
if _host is None or getattr(_host, "APP_ID", "") != "io.nyxus.settings":
    import nyxus_settings as _host  # library mode; partial module is fine

SectionPage      = _host.SectionPage
_KIT             = _host._KIT
APP_REV          = _host.APP_REV
_HYPRLAND_CONF   = _host._HYPRLAND_CONF
_clear_group     = _host._clear_group
action_row       = _host.action_row
debounced        = _host.debounced
empty_row        = _host.empty_row
fire_and_forget  = _host.fire_and_forget
have             = _host.have
install_packages = _host.install_packages
kv_row           = _host.kv_row
load_prefs       = _host.load_prefs
log              = _host.log
open_terminal    = _host.open_terminal
parse_hypr_binds = _host.parse_hypr_binds
save_prefs       = _host.save_prefs
sh               = _host.sh
sh_async         = _host.sh_async
show_editor      = _host.show_editor
show_output      = _host.show_output
status_pill      = _host.status_pill


# ──────────────────────────────────────────────────────────────────────
# DISPLAY — hyprctl monitors, nyxus-brightness, gammastep / hyprsunset
# ──────────────────────────────────────────────────────────────────────
class DisplayPage(SectionPage):
    KEY = "display"

    def build(self) -> None:
        # Monitors
        self.mon_grp = _KIT.KitGroup(title="Monitors")
        self.add_group(self.mon_grp)
        # Brightness (per /sys/class/backlight)
        self.bri_grp = _KIT.KitGroup(
            title="Brightness",
            note="Backlights detected under /sys/class/backlight")
        self.add_group(self.bri_grp)
        # Night light
        self.nl_grp = _KIT.KitGroup(
            title="Night Light",
            note="Off / Always / Sunset / Custom hours. Writes "
                 "~/.config/nyxus/nightlight.conf and a user unit so "
                 "wlsunset keeps running after Settings closes")
        self.add_group(self.nl_grp)

        # Colour profiles (GAP-918) — picker of ICC files already on
        # disk, per connector. Not a second Night Light page.
        self.icc_grp = _KIT.KitGroup(
            title="Colour profiles",
            note="ICC files already on this machine, one choice per "
                 "display. colord is not packaged here; the choice is "
                 "applied through colormgr when that binary exists")
        self.add_group(self.icc_grp)

        # Arrangement memory (WIP-503)
        self.arr_grp = _KIT.KitGroup(
            title="Remembered arrangements",
            note="Save how the screens are laid out right now, and get "
                        "it back automatically next time they are plugged "
                        "in")
        self.add_group(self.arr_grp)

        # Tools
        tools = _KIT.KitGroup(title="Tools")
        self.add_group(tools)
        if have("wlr-randr"):
            tools.add(action_row("Open wlr-randr",
                                 "Inspect outputs in a terminal",
                                 "Launch",
                                 lambda: show_output(
                                     "Display outputs", "wlr-randr",
                                     self.win)))
        if have("nwg-displays"):
            tools.add(action_row("Open nwg-displays",
                                 "GUI multi-monitor arranger",
                                 "Launch",
                                 lambda: fire_and_forget("nwg-displays")))
        if not have("wlr-randr") and not have("nwg-displays"):
            tools.add(empty_row("No external display tool installed",
                                "Install wlr-randr or nwg-displays for "
                                "advanced arrangement"))

        self._render_monitors()
        self._render_brightness()
        self._render_nightlight()
        self._render_icc()
        self._render_arrangements()
        self.add_pill(status_pill("live", "ok"))
        self.schedule_refresh(10000, self._tick)

    def _tick(self) -> bool:
        self._render_monitors()
        self._render_brightness()
        return True

    def _render_monitors(self) -> None:
        _clear_group(self.mon_grp)
        if not have("hyprctl"):
            self.mon_grp.add(empty_row(
                "hyprctl not found",
                "This page expects Hyprland. Install hyprland to manage "
                "monitors."))
            return
        rc, out, _ = sh(["hyprctl", "monitors", "-j"], timeout=3)
        try:
            mons = json.loads(out) if rc == 0 else []
        except Exception:
            mons = []
        if not mons:
            self.mon_grp.add(empty_row("No monitors reported",
                                        "hyprctl returned an empty list"))
            return

        # Make sure hyprland.conf sources our override file so changes
        # made here survive a logout / reboot.
        self._ensure_monitor_source_line()

        scales = ["1.00", "1.25", "1.50", "1.75", "2.00"]
        rots   = ["0°", "90°", "180°", "270°"]

        for m in mons:
            name = m.get("name", "?")
            desc = m.get("description", "")
            cur_w = int(m.get("width", 0) or 0)
            cur_h = int(m.get("height", 0) or 0)
            cur_hz = float(m.get("refreshRate", 0) or 0)
            cur_scale = float(m.get("scale", 1.0) or 1.0)
            cur_t = int(m.get("transform", 0) or 0)
            sub = (f"{cur_w}×{cur_h} @ {cur_hz:.0f}Hz · "
                   f"scale {cur_scale:.2f} · transform {cur_t}")
            if desc:
                sub = f"{desc} · {sub}"

            row = Adw.ExpanderRow(title=name, subtitle=sub)
            if m.get("focused"):
                tag = Gtk.Label(label="primary")
                tag.add_css_class("nyx-pill-ok")
                row.add_suffix(tag)

            # Scale
            sc_combo = Adw.ComboRow(
                title="Scale",
                subtitle="HiDPI scaling factor")
            sc_combo.set_model(Gtk.StringList.new(scales))
            sc_idx = 0
            for i, s in enumerate(scales):
                if abs(float(s) - cur_scale) < 0.005:
                    sc_idx = i
                    break
            sc_combo.set_selected(sc_idx)
            sc_combo.connect(
                "notify::selected",
                lambda c, _p, mn=name: self._apply_monitor(
                    mn, scale=float(scales[c.get_selected()])))
            row.add_row(sc_combo)

            # Rotation
            rt_combo = Adw.ComboRow(
                title="Rotation",
                subtitle="Counterclockwise from landscape")
            rt_combo.set_model(Gtk.StringList.new(rots))
            rt_combo.set_selected(cur_t if 0 <= cur_t <= 3 else 0)
            rt_combo.connect(
                "notify::selected",
                lambda c, _p, mn=name: self._apply_monitor(
                    mn, transform=c.get_selected()))
            row.add_row(rt_combo)

            self.mon_grp.add(row)

    # ── Multi-monitor helpers ───────────────────────────────────────
    def _apply_monitor(self, name: str, *,
                       scale: Optional[float] = None,
                       transform: Optional[int] = None) -> None:
        """Apply a per-monitor change live via hyprctl AND persist it
        to ~/.config/hypr/nyxus-monitors.conf so it survives reboot."""
        rc, out, _ = sh(["hyprctl", "monitors", "-j"], timeout=2)
        try:
            mons = json.loads(out)
        except Exception:
            mons = []
        cur = next((m for m in mons if m.get("name") == name), None)
        if cur is None:
            self.toast(f"monitor {name} not found")
            return
        w  = int(cur.get("width", 0) or 0)
        h  = int(cur.get("height", 0) or 0)
        hz = float(cur.get("refreshRate", 60) or 60)
        x  = int(cur.get("x", 0) or 0)
        y  = int(cur.get("y", 0) or 0)
        s  = float(scale) if scale is not None \
             else float(cur.get("scale", 1.0) or 1.0)
        t  = int(transform) if transform is not None \
             else int(cur.get("transform", 0) or 0)

        spec = (f"{name},{w}x{h}@{hz:.2f},{x}x{y},{s:.2f},"
                f"transform,{t}")
        rc2, _, err = sh(["hyprctl", "keyword", "monitor", spec],
                         timeout=3)
        if rc2 != 0:
            self.toast(f"hyprctl failed: {(err or '').strip()[:60]}")
            return
        self._persist_monitor_override(name, spec)
        self.toast(f"{name}: applied & saved")

    def _persist_monitor_override(self, name: str, spec: str) -> None:
        """Write/replace 'monitor = <spec>' for `name` in
        ~/.config/hypr/nyxus-monitors.conf atomically."""
        p = Path.home() / ".config" / "hypr" / "nyxus-monitors.conf"
        try:
            p.parent.mkdir(parents=True, exist_ok=True)
        except OSError as e:
            log.warning("mkdir hypr: %s", e)
            self.toast(f"persist mkdir failed: {e}")
            return
        keep: List[str] = []
        if p.exists():
            try:
                for ln in p.read_text(encoding="utf-8").splitlines():
                    s = ln.strip()
                    if s.startswith("monitor") and "=" in s:
                        body = s.split("=", 1)[1].strip()
                        if body.split(",", 1)[0].strip() == name:
                            continue  # drop existing override for this
                    keep.append(ln)
            except OSError as e:
                log.warning("read nyxus-monitors.conf: %s", e)
        keep.append(f"monitor = {spec}")
        try:
            tmp = p.with_suffix(".conf.tmp")
            tmp.write_text("\n".join(keep) + "\n", encoding="utf-8")
            os.replace(tmp, p)
        except OSError as e:
            log.warning("write nyxus-monitors.conf: %s", e)
            self.toast(f"persist write failed: {e}")

    def _ensure_monitor_source_line(self) -> None:
        """Append 'source = ./nyxus-monitors.conf' to hyprland.conf if
        missing. Idempotent — safe to call every render. Fails loud
        via toast on read/write errors so persistence problems are
        explicit rather than silent."""
        hp = _HYPRLAND_CONF
        if not hp.exists():
            self.toast(
                "hyprland.conf missing — overrides won't persist "
                "until Hyprland is configured")
            return
        try:
            text = hp.read_text(encoding="utf-8")
        except OSError as e:
            log.warning("read hyprland.conf: %s", e)
            self.toast(f"can't read hyprland.conf: {e}")
            return
        if "nyxus-monitors.conf" in text:
            return
        try:
            with open(hp, "a", encoding="utf-8") as fh:
                fh.write("\n# nyxus monitor overrides "
                         "(auto-managed by Settings)\n"
                         "source = ./nyxus-monitors.conf\n")
        except OSError as e:
            log.warning("append source line: %s", e)
            self.toast(
                f"can't persist to hyprland.conf: {e} — "
                "monitor changes won't survive reboot")

    # ── Remembered arrangements · kanshi (WIP-503) ────────────────────
    #
    # ★ WHY THIS EXISTS SEPARATELY FROM THE MONITOR ROWS ABOVE
    #
    #   Those rows already persist ONE arrangement, to
    #   ~/.config/hypr/nyxus-monitors.conf, and that works. What it cannot
    #   do is remember TWO — the laptop on its own and the laptop in the
    #   dock — and switch between them when the cable goes in. That is
    #   profiles, and profiles are what kanshi does.
    #
    # ★ WHY WIP-503 HELD THIS FOR MONTHS, AND WHAT UNBLOCKED IT
    #
    #   kanshi ships no systemd unit, no D-Bus service and no default
    #   config, so the row's ruling was that package + autostart + a
    #   "Remember this arrangement" action must land TOGETHER or not at
    #   all — a bare package would do nothing twice over. The autostart
    #   half was the blocker: hyprland.conf's exec-once is
    #   supervisor-exclusive and dex --autostart is another lane.
    #
    #   CC's WIP-529 work on 2026-08-15 established a third route that is
    #   nobody else's file: a user unit wanting default.target with a
    #   committed wants-symlink in the skel. nyxus-kanshi.service is that,
    #   and it carries ConditionPathExists on the config below — so on a
    #   machine where this button was never pressed, kanshi is installed,
    #   enabled, and never starts. The single-arrangement path above is
    #   untouched for everyone who never docks.
    #
    # ★ AND THE CONFIG IS GENERATED, NEVER ASKED FOR
    #
    #   kanshi's config names specific outputs, so it cannot be written
    #   ahead of a bake and it must not be a text box. Every line below is
    #   produced from `hyprctl monitors -j` — the outputs as they are
    #   arranged on the screen the person is looking at, at the moment they
    #   press the button.

    KANSHI_CONF = (Path.home() / ".config" / "kanshi" / "config")

    @staticmethod
    def _kanshi_profile_name(mons: list) -> str:
        """A deterministic name from the output set.

        Deterministic on purpose: press the button twice on the same set of
        screens and the second save REPLACES the first instead of quietly
        adding a duplicate profile that kanshi would then have to choose
        between. Sorted, so the name does not depend on enumeration order.
        """
        names = sorted(str(m.get("name", "?")) for m in mons)
        return "nyxus-" + "-".join(n.replace(" ", "_") for n in names)

    def _kanshi_read_profiles(self) -> list:
        """Profile names already in the config, in file order."""
        try:
            text = self.KANSHI_CONF.read_text(encoding="utf-8")
        except OSError:
            return []
        out = []
        for ln in text.splitlines():
            s = ln.strip()
            if s.startswith("profile ") and s.endswith("{"):
                nm = s[len("profile "):-1].strip()
                if nm:
                    out.append(nm)
        return out

    def _render_arrangements(self) -> None:
        _clear_group(self.arr_grp)
        if not have("kanshi"):
            self.arr_grp.add(empty_row(
                "kanshi is not installed",
                "Install kanshi to remember more than one screen "
                "arrangement."))
            return
        if not have("hyprctl"):
            self.arr_grp.add(empty_row(
                "hyprctl not found",
                "The current arrangement cannot be read, so there is "
                "nothing to remember."))
            return

        profiles = self._kanshi_read_profiles()
        rc, out, _ = sh(["systemctl", "--user", "is-active",
                         "nyxus-kanshi.service"], timeout=3)
        state = (out or "").strip() or "unknown"
        if profiles:
            self.arr_grp.add(kv_row(
                "Saved arrangements",
                f"{len(profiles)}",
                subtitle=", ".join(profiles[:4])
                         + ("…" if len(profiles) > 4 else "")))
            # The unit's real state, reported rather than assumed. kanshi
            # refuses to start on a config it cannot parse, so "failed"
            # here is the honest way a bad profile becomes visible instead
            # of a button that appeared to work and did nothing.
            self.arr_grp.add(kv_row(
                "Applying them automatically",
                {"active": "yes — kanshi is running",
                 "inactive": "no — kanshi is not running",
                 "failed": "NO — kanshi rejected the saved config"}
                .get(state, state)))
        else:
            self.arr_grp.add(empty_row(
                "Nothing remembered yet",
                "Arrange the screens the way you want them, then press "
                "Remember. Plug the same screens in again later and this "
                "layout comes back on its own."))

        self.arr_grp.add(action_row(
            "Remember this arrangement",
            "Saves the screens exactly as they are laid out right now",
            "Remember",
            self._kanshi_remember,
            css="nyx-pill-ok"))
        if profiles:
            self.arr_grp.add(action_row(
                "Forget all remembered arrangements",
                "Deletes ~/.config/kanshi/config and stops kanshi. The "
                "single arrangement saved above is not affected.",
                "Forget",
                self._kanshi_forget,
                css="nyx-pill-warn"))

    def _kanshi_remember(self) -> None:
        rc, out, _ = sh(["hyprctl", "monitors", "-j"], timeout=4)
        try:
            mons = json.loads(out) if rc == 0 else []
        except Exception:
            mons = []
        if not mons:
            self.toast("no monitors reported — nothing to remember")
            return

        name = self._kanshi_profile_name(mons)
        lines = [
            "# NYXUS · remembered screen arrangements.",
            "# Written by Settings ▸ Displays ▸ Remember this arrangement.",
            "# Generated from the live outputs — do not hand-edit unless "
            "you mean to;",
            "# pressing Remember again for the same set of screens "
            "replaces its profile.",
            "#",
            "# Outputs are matched by CONNECTOR NAME (eDP-1, DP-2, ...) "
            "rather than by",
            "# make/model/serial. The connector is always present, which "
            "make/model/serial",
            "# is not — this machine's own panel reports an empty serial "
            "— and an",
            "# identifier that is sometimes blank is a profile that "
            "sometimes matches",
            "# nothing, silently. The trade-off is real and is stated "
            "here rather than",
            "# hidden: the same dock plugged into a different port may "
            "enumerate as a",
            "# different connector, and then this profile will not match "
            "it. Press",
            "# Remember again in that situation and a second profile is "
            "saved for it.",
            "",
        ]
        existing = self._kanshi_read_profiles()
        kept: list = []
        if self.KANSHI_CONF.exists() and existing:
            try:
                blob = self.KANSHI_CONF.read_text(encoding="utf-8")
            except OSError:
                blob = ""
            keep_block: list = []
            depth = 0
            skipping = False
            for ln in blob.splitlines():
                s = ln.strip()
                if depth == 0 and s.startswith("profile ") and s.endswith("{"):
                    skipping = (s[len("profile "):-1].strip() == name)
                    depth = 1
                    if not skipping:
                        keep_block.append(ln)
                    continue
                if depth:
                    if not skipping:
                        keep_block.append(ln)
                    if s == "}":
                        depth = 0
                        skipping = False
                    continue
            kept = keep_block
        if kept:
            lines.extend(kept)
            lines.append("")

        lines.append(f"profile {name} {{")
        for m in mons:
            conn = str(m.get("name", ""))
            if not conn:
                continue
            w = int(m.get("width", 0) or 0)
            h = int(m.get("height", 0) or 0)
            hz = float(m.get("refreshRate", 60) or 60)
            x = int(m.get("x", 0) or 0)
            y = int(m.get("y", 0) or 0)
            sc = float(m.get("scale", 1.0) or 1.0)
            t = int(m.get("transform", 0) or 0)
            parts = [f'    output "{conn}" enable',
                     f"mode {w}x{h}@{hz:.3f}Hz",
                     f"position {x},{y}",
                     f"scale {sc:.6g}"]
            if t in (1, 2, 3):
                parts.append(f"transform {t * 90}")
            desc = (m.get("description") or "").strip()
            line = " ".join(parts)
            if desc:
                # The human-readable identity of the screen, as a comment,
                # so a person opening this file knows which one "DP-2" is.
                line += f"    # {desc}"
            lines.append(line)
        lines.append("}")

        try:
            self.KANSHI_CONF.parent.mkdir(parents=True, exist_ok=True)
            tmp = self.KANSHI_CONF.with_suffix(".tmp")
            tmp.write_text("\n".join(lines) + "\n", encoding="utf-8")
            os.replace(tmp, self.KANSHI_CONF)
        except OSError as e:
            log.warning("write kanshi config: %s", e)
            self.toast(f"could not save: {e}")
            return

        # Start (or restart) the unit and REPORT WHAT IT DID. A button that
        # writes a file and says "saved" is the failure mode this build has
        # been bitten by repeatedly; kanshi exits non-zero on a config it
        # cannot parse, so the unit's own state is the honest answer.
        sh_async(
            ["systemctl", "--user", "restart", "nyxus-kanshi.service"],
            lambda r: self._kanshi_after_restart(name, r), timeout=15)

    def _kanshi_after_restart(self, name: str, r) -> None:
        rc2, out2, _ = sh(["systemctl", "--user", "is-active",
                           "nyxus-kanshi.service"], timeout=4)
        st = (out2 or "").strip()
        if st == "active":
            self.toast(f"remembered as {name} — it will come back on its own")
        elif st == "failed":
            self.toast("saved, but kanshi rejected the config — "
                       "the arrangement will NOT come back")
        else:
            self.toast(f"saved as {name}; kanshi is {st or 'not running'}")
        self._render_arrangements()

    def _kanshi_forget(self) -> None:
        try:
            if self.KANSHI_CONF.exists():
                self.KANSHI_CONF.unlink()
        except OSError as e:
            self.toast(f"could not remove: {e}")
            return
        # With the config gone the unit's ConditionPathExists no longer
        # holds, so stopping it is enough — it will not come back at the
        # next login and nothing needs disabling.
        sh_async(["systemctl", "--user", "stop", "nyxus-kanshi.service"],
                 lambda r: (self.toast("arrangements forgotten"),
                            self._render_arrangements()),
                 timeout=10)

    def _brightness_bin(self) -> Optional[str]:
        """The Display writer. PATH first, then the bake-winner path."""
        if have("nyxus-brightness"):
            return "nyxus-brightness"
        fallback = Path("/usr/local/bin/nyxus-brightness")
        if fallback.is_file() and os.access(fallback, os.X_OK):
            return str(fallback)
        return None

    def _render_brightness(self) -> None:
        # Each labelled row pins THAT sysfs name through nyxus-brightness
        # (`get -d name` / `set -d name`). Dropping -d would write the
        # helper's largest-max pick from a slider titled with a different
        # node (TRK-980 / TRK-1503). Percent is read via the helper too:
        # get -d NAME and set -d NAME both address $SYS/NAME — the same
        # files brightnessctl is told to use — and share the helper's
        # rounding, so the subtitle cannot desync from a write.
        _clear_group(self.bri_grp)
        backlights = sorted(Path("/sys/class/backlight").glob("*")) \
            if Path("/sys/class/backlight").exists() else []
        if not backlights:
            self.bri_grp.add(empty_row(
                "No backlight device found",
                "Desktops without a panel backlight have no software "
                "brightness control"))
            return
        helper = self._brightness_bin()
        if helper is None:
            self.bri_grp.add(empty_row(
                "nyxus-brightness not installed",
                "This page drives each labelled backlight through "
                "nyxus-brightness (with that row's device name). It is "
                "missing from PATH and /usr/local/bin."))
            return
        n = 0
        for bl in backlights:
            name = bl.name
            rc, out, _err = sh([helper, "get", "-d", name], timeout=3)
            if rc != 0:
                continue
            try:
                pct = int(out.strip().split()[0])
            except (ValueError, IndexError):
                continue
            try:
                mx = int((bl / "max_brightness").read_text().strip())
                sub = f"{pct}% of {mx}"
            except Exception:
                sub = f"{pct}%"
            row = Adw.ActionRow(title=name, subtitle=sub)
            scale = Gtk.Scale.new_with_range(
                Gtk.Orientation.HORIZONTAL, 5, 100, 5)
            scale.set_value(pct)
            scale.set_size_request(220, -1)
            scale.set_draw_value(False)
            debounced(scale,
                      lambda v, name=name, helper=helper: sh_async(
                          [helper, "set", "-d", name, str(int(v))],
                          None, timeout=3))
            row.add_suffix(scale)
            self.bri_grp.add(row)
            n += 1
        if n == 0:
            self.bri_grp.add(empty_row(
                "No usable panel backlight",
                "nyxus-brightness refused every sysfs node (a missing "
                "or max≤1 device fails the same way as no backlight, "
                "and never silently retargets another node)"))

    # ── Night light scheduler (Tier 3 #16) ────────────────────────────
    NL_CONF = Path.home() / ".config" / "nyxus" / "nightlight.conf"
    NL_UNIT = (Path.home() / ".config" / "systemd" / "user"
               / "nyxus-nightlight.service")
    NL_HELPER = Path.home() / ".local" / "bin" / "nyxus-nightlight.sh"

    NL_MODES = ("off", "always", "sunset", "custom")
    NL_MODE_LABELS = (
        "Off",
        "Always on",
        "Sunset → sunrise (latitude/longitude)",
        "Custom hours (HH:MM → HH:MM)",
    )

    def _nl_read_conf(self) -> dict:
        defaults = {
            "mode": "off", "temp_day": "6500", "temp_night": "4000",
            "start": "20:00", "stop": "06:00", "lat": "", "lon": "",
        }
        if not self.NL_CONF.exists():
            return defaults
        try:
            for raw in self.NL_CONF.read_text(encoding="utf-8").splitlines():
                s = raw.strip()
                if not s or s.startswith("#") or "=" not in s:
                    continue
                k, _, v = s.partition("=")
                defaults[k.strip().lower()] = v.strip()
        except OSError as e:
            log.warning("read %s: %s", self.NL_CONF, e)
        return defaults

    def _nl_write_conf(self, cfg: dict) -> bool:
        try:
            self.NL_CONF.parent.mkdir(parents=True, exist_ok=True)
            tmp = self.NL_CONF.with_suffix(".conf.tmp")
            body = "# Written by nyxus_settings — Night Light\n" + \
                "".join(f"{k}={cfg[k]}\n" for k in (
                    "mode", "temp_day", "temp_night",
                    "start", "stop", "lat", "lon"))
            tmp.write_text(body, encoding="utf-8")
            os.replace(tmp, self.NL_CONF)
            return True
        except OSError as e:
            log.warning("write %s: %s", self.NL_CONF, e)
            self.toast(f"can't save night-light config: {e}")
            return False

    def _nl_active(self) -> bool:
        rc, out, _ = sh(["systemctl", "--user", "is-active",
                         "nyxus-nightlight.service"], timeout=2)
        return rc == 0 and out.strip() == "active"

    def _render_nightlight(self) -> None:
        _clear_group(self.nl_grp)
        any_installed = any(have(x) for x in
                            ("hyprsunset", "gammastep", "wlsunset"))
        if not any_installed:
            self.nl_grp.add(empty_row(
                "No night-light backend installed",
                "Install wlsunset (recommended), hyprsunset, or "
                "gammastep — then return here."))
            return

        cfg = self._nl_read_conf()
        active = self._nl_active()

        # Mode picker
        mode_combo = Adw.ComboRow(
            title="Schedule",
            subtitle=("running via systemd --user"
                      if active else "service stopped"))
        mode_combo.set_model(Gtk.StringList.new(list(self.NL_MODE_LABELS)))
        try:
            mode_combo.set_selected(self.NL_MODES.index(cfg["mode"]))
        except (ValueError, KeyError):
            mode_combo.set_selected(0)
        mode_combo.connect("notify::selected", self._on_nl_mode)
        self.nl_grp.add(mode_combo)

        # Temperature pair
        temp_row = Adw.ActionRow(
            title="Color temperature",
            subtitle="Day · Night (Kelvin) — wlsunset interpolates "
                     "between them at sunset/sunrise")
        for key, lo, hi, step in (("temp_day",   4500, 6700, 100),
                                  ("temp_night", 2500, 5500, 100)):
            try:
                val = int(cfg.get(key, "6500" if key == "temp_day"
                                  else "4000"))
            except ValueError:
                val = 6500 if key == "temp_day" else 4000
            sb = Gtk.SpinButton.new_with_range(lo, hi, step)
            sb.set_value(val)
            sb.set_size_request(110, -1)
            sb.set_valign(Gtk.Align.CENTER)
            sb.set_tooltip_text("Day temperature (K)"
                                if key == "temp_day"
                                else "Night temperature (K)")
            sb.connect("value-changed",
                       lambda spin, k=key: self._on_nl_temp(k, spin))
            temp_row.add_suffix(sb)
        self.nl_grp.add(temp_row)

        if cfg["mode"] == "custom":
            start_row = Adw.EntryRow(title="Start (HH:MM)")
            start_row.set_text(cfg.get("start", "20:00"))
            self._wire_nl_time_entry(start_row, "start")
            self.nl_grp.add(start_row)
            stop_row = Adw.EntryRow(title="Stop (HH:MM)")
            stop_row.set_text(cfg.get("stop", "06:00"))
            self._wire_nl_time_entry(stop_row, "stop")
            self.nl_grp.add(stop_row)
        elif cfg["mode"] == "sunset":
            lat_row = Adw.EntryRow(title="Latitude")
            lat_row.set_text(cfg.get("lat", ""))
            self._wire_nl_geo_entry(lat_row, "lat")
            self.nl_grp.add(lat_row)
            lon_row = Adw.EntryRow(title="Longitude")
            lon_row.set_text(cfg.get("lon", ""))
            self._wire_nl_geo_entry(lon_row, "lon")
            self.nl_grp.add(lon_row)

        # Status pill on the page
        if active:
            self.add_pill(status_pill("night light", "ok"))

    def _wire_nl_time_entry(self, row: Adw.EntryRow, key: str) -> None:
        btn = Gtk.Button(label="Apply")
        btn.set_valign(Gtk.Align.CENTER)
        btn.connect("clicked",
                    lambda _b, r=row, k=key:
                        self._on_nl_time(k, r))
        row.add_suffix(btn)

    def _wire_nl_geo_entry(self, row: Adw.EntryRow, key: str) -> None:
        btn = Gtk.Button(label="Apply")
        btn.set_valign(Gtk.Align.CENTER)
        btn.connect("clicked",
                    lambda _b, r=row, k=key:
                        self._on_nl_geo(k, r))
        row.add_suffix(btn)

    def _on_nl_mode(self, combo: Adw.ComboRow, _pspec) -> None:
        idx = int(combo.get_selected())
        if idx < 0 or idx >= len(self.NL_MODES):
            return
        cfg = self._nl_read_conf()
        cfg["mode"] = self.NL_MODES[idx]
        if not self._nl_write_conf(cfg):
            return
        self._nl_install_unit()
        self._nl_apply_mode(cfg["mode"])

    def _on_nl_temp(self, key: str, spin: Gtk.SpinButton) -> None:
        cfg = self._nl_read_conf()
        cfg[key] = str(int(spin.get_value()))
        if not self._nl_write_conf(cfg):
            return
        if cfg["mode"] != "off":
            self._nl_apply_mode(cfg["mode"])

    def _on_nl_time(self, key: str, entry: Adw.EntryRow) -> None:
        v = entry.get_text().strip()
        if not re.fullmatch(r"\d{1,2}:\d{2}", v):
            self.toast(f"{key}: use HH:MM (e.g. 20:00)")
            return
        h, m = v.split(":")
        if not (0 <= int(h) <= 23 and 0 <= int(m) <= 59):
            self.toast(f"{key}: out-of-range time")
            return
        cfg = self._nl_read_conf()
        cfg[key] = f"{int(h):02d}:{int(m):02d}"
        if not self._nl_write_conf(cfg):
            return
        self._nl_apply_mode(cfg["mode"])

    def _on_nl_geo(self, key: str, entry: Adw.EntryRow) -> None:
        v = entry.get_text().strip()
        try:
            num = float(v)
        except ValueError:
            self.toast(f"{key}: must be a number")
            return
        if key == "lat" and not (-90.0 <= num <= 90.0):
            self.toast("latitude must be between −90 and +90")
            return
        if key == "lon" and not (-180.0 <= num <= 180.0):
            self.toast("longitude must be between −180 and +180")
            return
        cfg = self._nl_read_conf()
        cfg[key] = f"{num}"
        if not self._nl_write_conf(cfg):
            return
        self._nl_apply_mode(cfg["mode"])

    def _nl_install_unit(self) -> None:
        """Drop the systemd --user unit + helper script into ~/.local
        and ~/.config so we own them user-side (no pkexec)."""
        try:
            self.NL_HELPER.parent.mkdir(parents=True, exist_ok=True)
            self.NL_UNIT.parent.mkdir(parents=True, exist_ok=True)
        except OSError as e:
            log.warning("nightlight mkdir: %s", e)
            self.toast(f"can't create unit dirs: {e}")
            return
        # The helper + unit are shipped via the artifact download
        # endpoint at install time, but we re-write them here too so
        # Settings can self-heal a broken install.
        helper_body = textwrap.dedent("""\
            #!/usr/bin/env bash
            # Self-healing stub — see /usr/share/nyxus/nyxus-nightlight.sh
            # for the canonical version installed by the OS package.
            CONF="$HOME/.config/nyxus/nightlight.conf"
            [ -f "$CONF" ] || exit 0
            mode=$(awk -F= '/^mode=/ {gsub(/[[:space:]]/, "", $2); print $2}' "$CONF")
            for proc in wlsunset hyprsunset gammastep; do
              pkill -x "$proc" >/dev/null 2>&1 || true
            done
            [ "$mode" = "off" ] && exit 0
            if command -v wlsunset >/dev/null 2>&1; then
              t_d=$(awk -F= '/^temp_day=/ {print $2}' "$CONF")
              t_n=$(awk -F= '/^temp_night=/ {print $2}' "$CONF")
              case "$mode" in
                always)
                  t="${t_n:-4000}"
                  exec wlsunset -T "$((t + 100))" -t "$t" -S 00:00 -s 23:59 ;;
                custom)
                  s=$(awk -F= '/^start=/ {print $2}' "$CONF")
                  e=$(awk -F= '/^stop=/  {print $2}' "$CONF")
                  exec wlsunset -T "${t_d:-6500}" -t "${t_n:-4000}" -S "$s" -s "$e" ;;
                sunset)
                  la=$(awk -F= '/^lat=/ {print $2}' "$CONF")
                  lo=$(awk -F= '/^lon=/ {print $2}' "$CONF")
                  exec wlsunset -T "${t_d:-6500}" -t "${t_n:-4000}" -l "$la" -L "$lo" ;;
              esac
            fi
            exit 1
            """)
        unit_body = textwrap.dedent(f"""\
            [Unit]
            Description=NYXUS Night Light scheduler
            After=graphical-session.target
            PartOf=graphical-session.target

            [Service]
            Type=simple
            ExecStart={self.NL_HELPER}
            Restart=on-failure
            RestartSec=5s

            [Install]
            WantedBy=graphical-session.target
            """)
        try:
            self.NL_HELPER.write_text(helper_body, encoding="utf-8")
            self.NL_HELPER.chmod(0o755)
            self.NL_UNIT.write_text(unit_body, encoding="utf-8")
        except OSError as e:
            log.warning("nightlight write: %s", e)
            self.toast(f"can't write night-light files: {e}")
            return
        sh_async(["systemctl", "--user", "daemon-reload"], None,
                 timeout=4)

    def _nl_apply_mode(self, mode: str) -> None:
        if mode == "off":
            sh_async(
                ["systemctl", "--user", "disable", "--now",
                 "nyxus-nightlight.service"],
                lambda r: self.toast(
                    "night light off" if r[0] == 0
                    else f"disable failed: {(r[2] or '')[:60]}"),
                timeout=8)
        else:
            sh_async(
                ["systemctl", "--user", "enable", "--now",
                 "nyxus-nightlight.service"],
                lambda r: (
                    self.toast(f"night light · {mode}") if r[0] == 0
                    else self.toast(
                        f"enable failed: {(r[2] or '')[:60]}")),
                timeout=8)
        # Schedule a re-render so the status pill / mode subtitle
        # reflects the new service state.
        GLib.timeout_add(1500, lambda: (self._render_nightlight(),
                                        False)[1])

    # ── Colour profiles (GAP-918) ──────────────────────────────────
    #
    # Picker of ICC files already on the machine, one ComboRow per
    # hyprctl connector. colord / colormgr / dispwin / gcm are NOT in
    # packages.x86_64. Apply uses colormgr when that binary is present
    # (ColorPage's existing argv). Otherwise the choice is persisted
    # and the subtitle states the limit. Do not exec a GNOME colour UI.

    ICC_CONF = Path.home() / ".config" / "nyxus" / "display-icc.json"
    ICC_ROOTS = (
        Path("/usr/share/color/icc"),
        Path.home() / ".local" / "share" / "icc",
    )

    def _icc_read(self) -> dict:
        if not self.ICC_CONF.exists():
            return {}
        try:
            raw = json.loads(self.ICC_CONF.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as e:
            log.warning("read %s: %s", self.ICC_CONF, e)
            return {}
        if not isinstance(raw, dict):
            return {}
        out = {}
        for k, v in raw.items():
            if not isinstance(k, str) or k.startswith("_"):
                continue
            if isinstance(v, str):
                out[k] = v
        return out

    def _icc_write(self, mapping: dict) -> bool:
        try:
            self.ICC_CONF.parent.mkdir(parents=True, exist_ok=True)
            tmp = self.ICC_CONF.with_suffix(".json.tmp")
            tmp.write_text(
                json.dumps(mapping, indent=2, sort_keys=True) + "\n",
                encoding="utf-8")
            os.replace(tmp, self.ICC_CONF)
            return True
        except OSError as e:
            log.warning("write %s: %s", self.ICC_CONF, e)
            self.toast(f"can't save colour-profile choice: {e}")
            return False

    def _icc_scan(self) -> list:
        """[(label, path), ...] of .icc/.icm already on disk. Cap 80."""
        seen = set()
        out = []
        for root in self.ICC_ROOTS:
            try:
                if not root.is_dir():
                    continue
                paths = root.rglob("*")
            except OSError:
                continue
            for p in paths:
                try:
                    if not p.is_file():
                        continue
                except OSError:
                    continue
                if p.suffix.lower() not in (".icc", ".icm"):
                    continue
                try:
                    key = str(p.resolve())
                except OSError:
                    key = str(p)
                if key in seen:
                    continue
                seen.add(key)
                parent = p.parent.name
                label = f"{p.stem} ({parent})" if parent else p.stem
                out.append((label, key))
                if len(out) >= 80:
                    out.sort(key=lambda x: x[0].lower())
                    return out
        out.sort(key=lambda x: x[0].lower())
        return out

    def _render_icc(self) -> None:
        _clear_group(self.icc_grp)
        self._icc_ready = False
        profiles = self._icc_scan()
        saved = self._icc_read()
        engine = "colormgr" if have("colormgr") else ""

        if engine:
            self.icc_grp.add(kv_row(
                "Apply path", "colormgr",
                "colord is on this machine — picking a profile "
                "imports it and makes it the default for that display"))
        else:
            self.icc_grp.add(kv_row(
                "Apply path", "remembered only",
                "this image does not ship colord (colormgr) or Argyll "
                "(dispwin). The choice is saved to ~/.config/nyxus/"
                "display-icc.json and will load if colormgr appears"))

        mons = []
        if have("hyprctl"):
            rc, out, _ = sh(["hyprctl", "monitors", "-j"], timeout=3)
            try:
                mons = json.loads(out) if rc == 0 else []
            except Exception:
                mons = []
        if not mons:
            self.icc_grp.add(empty_row(
                "No displays reported",
                "hyprctl monitors is empty, so there is nowhere to "
                "hang a per-screen profile"))
        else:
            if not profiles:
                self.icc_grp.add(empty_row(
                    "No ICC profiles on this machine",
                    "/usr/share/color/icc and ~/.local/share/icc have "
                    "no .icc/.icm files. Drop one into the user folder, "
                    "then Refresh."))
            labels = ["Default (no profile)"] + [p[0] for p in profiles]
            paths = [""] + [p[1] for p in profiles]
            for m in mons:
                name = str(m.get("name", "") or "?")
                cur = saved.get(name, "")
                idx = paths.index(cur) if cur in paths else 0
                if cur and idx == 0:
                    sub = (f"remembered {Path(cur).name} — file is gone")
                elif engine:
                    sub = ("colord will load this profile"
                           if idx else "no profile assigned")
                else:
                    sub = ("remembered — not loaded (no colormgr)"
                           if idx else "no profile assigned")
                row = Adw.ComboRow(title=name, subtitle=sub)
                row.set_model(Gtk.StringList.new(labels))
                row.set_selected(idx)
                row.connect(
                    "notify::selected",
                    lambda c, _p, mn=name, ps=paths:
                        self._on_icc_selected(c, mn, ps))
                self.icc_grp.add(row)

        def _open_icc_dir() -> None:
            folder = Path.home() / ".local" / "share" / "icc"
            try:
                folder.mkdir(parents=True, exist_ok=True)
            except OSError as e:
                self.toast(f"can't create {folder}: {e}")
                return
            fire_and_forget(["xdg-open", str(folder)])

        self.icc_grp.add(action_row(
            "Open user ICC folder",
            "~/.local/share/icc — drop an .icc here, then pick it above",
            "Open",
            _open_icc_dir))
        self.icc_grp.add(action_row(
            "Refresh profile list",
            "Re-scan /usr/share/color/icc and ~/.local/share/icc",
            "Refresh",
            self._render_icc))
        if engine:
            self.icc_grp.add(action_row(
                "Import via Color profiles",
                "colormgr import + per-device assign on the Color page",
                "Open",
                lambda: self._jump_to("color")))
        self._icc_ready = True

    def _on_icc_selected(self, combo: Adw.ComboRow, name: str,
                         paths: list) -> None:
        if not getattr(self, "_icc_ready", False):
            return
        idx = int(combo.get_selected())
        if idx < 0 or idx >= len(paths):
            return
        path = paths[idx]
        if self._icc_read().get(name, "") == path:
            return
        self._icc_choose(name, path)

    def _icc_choose(self, name: str, path: str) -> None:
        mapping = self._icc_read()
        if path:
            mapping[name] = path
        else:
            mapping.pop(name, None)
        if not self._icc_write(mapping):
            return
        if not path:
            self.toast(f"{name}: colour profile cleared (remembered)")
            return
        if not have("colormgr"):
            self.toast(
                f"{name}: remembered {Path(path).name} — this image "
                "does not ship colord, so the profile is not loaded")
            return
        sh_async(
            ["colormgr", "import-profile", path],
            lambda r, mn=name, p=path: self._icc_after_import(mn, p, r),
            timeout=15)

    def _icc_after_import(self, name: str, path: str, result) -> bool:
        rc, out, err = result
        prof = ""
        if rc == 0:
            for ln in (out or "").splitlines():
                s = ln.strip()
                if s.lower().startswith("object path"):
                    prof = s.split(":", 1)[1].strip()
                    break
        if not prof:
            rc2, out2, err2 = sh(["colormgr", "get-profiles"], timeout=4)
            if rc2 != 0:
                self.toast(
                    f"remembered {Path(path).name}; colormgr import "
                    f"failed: {(err or err2 or 'see log')[:60]}")
                return False
            needle = Path(path).name
            for block in self._icc_parse_blocks(out2):
                fname = block.get("Filename", "")
                if fname.endswith(needle):
                    prof = block.get("Object Path", "")
                    break
        if not prof:
            self.toast(
                f"remembered {Path(path).name}; colormgr did not "
                "return a profile path")
            return False
        sh_async(
            ["colormgr", "get-devices-by-kind", "display"],
            lambda r, mn=name, pr=prof, p=path:
                self._icc_after_devices(mn, pr, p, r),
            timeout=4)
        return False

    def _icc_after_devices(self, name: str, prof: str, path: str,
                           result) -> bool:
        rc, out, err = result
        if rc != 0:
            self.toast(
                f"remembered {Path(path).name}; colormgr device list "
                f"failed: {(err or 'see log')[:60]}")
            return False
        dev = ""
        needle = name.lower()
        for block in self._icc_parse_blocks(out or ""):
            blob = " ".join(str(v) for v in block.values()).lower()
            if needle and needle in blob:
                dev = block.get("Object Path", "")
                if dev:
                    break
        if not dev:
            self.toast(
                f"{name}: remembered {Path(path).name} — colord does "
                "not know this connector yet")
            return False
        sh_async(
            ["colormgr", "device-add-profile", dev, prof],
            lambda r, d=dev, pr=prof, p=path, mn=name:
                self._icc_after_add(mn, d, pr, p, r),
            timeout=5)
        return False

    def _icc_after_add(self, name: str, dev: str, prof: str, path: str,
                       result) -> bool:
        rc, _out, err = result
        if rc != 0:
            log.warning("colormgr device-add-profile %s %s: %s",
                        dev, prof, err)
        sh_async(
            ["colormgr", "device-make-profile-default", dev, prof],
            lambda r, mn=name, p=path:
                self._icc_after_default(mn, p, r),
            timeout=5)
        return False

    def _icc_after_default(self, name: str, path: str, result) -> bool:
        rc, _out, err = result
        if rc == 0:
            self.toast(f"{name}: assigned {Path(path).name}")
        else:
            self.toast(
                f"{name}: remembered {Path(path).name}; colord "
                f"assign failed: {(err or 'see log')[:60]}")
        return False

    @staticmethod
    def _icc_parse_blocks(text: str) -> List[dict]:
        out: List[dict] = []
        cur: dict = {}
        for ln in text.splitlines():
            s = ln.strip()
            if not s:
                if cur:
                    out.append(cur)
                    cur = {}
                continue
            if ":" in s:
                k, v = s.split(":", 1)
                cur[k.strip()] = v.strip()
        if cur:
            out.append(cur)
        return out


# ──────────────────────────────────────────────────────────────────────
# SOUND — pactl (PipeWire/Pulse), per-sink volume + mute, default switcher
# ──────────────────────────────────────────────────────────────────────
class SoundPage(SectionPage):
    KEY = "sound"

    def build(self) -> None:
        self.server_grp = _KIT.KitGroup(title="Audio server")
        self.add_group(self.server_grp)
        self.out_grp = _KIT.KitGroup(
            title="Outputs",
            note="Sliders adjust volume; switches mute the device")
        self.add_group(self.out_grp)
        self.in_grp  = _KIT.KitGroup(title="Inputs")
        self.add_group(self.in_grp)
        tools = _KIT.KitGroup(title="Tools")
        self.add_group(tools)
        if have("pavucontrol"):
            tools.add(action_row("Open pavucontrol",
                                 "Per-application mixer &amp; routing",
                                 "Launch",
                                 lambda: fire_and_forget("pavucontrol")))
        if have("easyeffects"):
            tools.add(action_row("Open EasyEffects",
                                 "EQ, compressor, noise reduction",
                                 "Launch",
                                 lambda: fire_and_forget("easyeffects")))
        tools.add(action_row(
            "Restart audio stack",
            "systemctl --user restart pipewire pipewire-pulse wireplumber",
            "Restart",
            lambda: sh_async(
                ["systemctl", "--user", "restart",
                 "pipewire", "pipewire-pulse", "wireplumber"],
                lambda r: self.toast("audio restarted" if r[0] == 0
                                     else "restart failed"),
                timeout=10),
            css="nyx-pill-warn"))

        # ── NYXUS sound theme (system chimes via nyxus-sound.sh) ──
        # Built once in build() — must NEVER be appended in _render_*
        # because those run on a 6s polling tick and would duplicate the
        # group on every refresh. State source of truth is
        # ~/.config/nyxus/sound.conf (key `enabled=0|1`), owned by the
        # nyxus-sound.sh dispatcher itself.
        theme = _KIT.KitGroup(
            title="NYXUS sound theme",
            note="System chimes for login, notifications, errors, "
                        "lock, and more (via nyxus-sound.sh)")
        self.add_group(theme)

        sound_conf = (Path.home() / ".config" / "nyxus" / "sound.conf")
        cur_enabled = True
        try:
            if sound_conf.exists():
                for line in sound_conf.read_text().splitlines():
                    if line.startswith("enabled="):
                        cur_enabled = line.split("=", 1)[1].strip() != "0"
                        break
        except Exception as e:
            log.warning("read sound.conf: %s", e)

        mute_row = Adw.SwitchRow(
            title="Mute system chimes",
            subtitle="Calls nyxus-sound.sh --enable/--disable; state lives "
                     "in ~/.config/nyxus/sound.conf")
        # Switch is ON when chimes are muted (i.e. enabled=0)
        mute_row.set_active(not cur_enabled)

        def _on_mute(sw, _p):
            flag = "--disable" if sw.get_active() else "--enable"
            sh_async(
                ["nyxus-sound.sh", flag],
                lambda r: self.toast(
                    "system chimes "
                    + ("muted" if sw.get_active() else "on")
                    if r[0] == 0
                    else f"sound toggle failed: {r[2].strip()}"),
                timeout=3)
        mute_row.connect("notify::active", _on_mute)
        theme.add(mute_row)

        for label, event in (
            ("Test login chime",        "login"),
            ("Test notification chime", "notification"),
            ("Test error chime",        "error"),
            ("Test lock chime",         "lock"),
        ):
            theme.add(action_row(
                label, f"Plays the '{event}' event",
                "Play",
                lambda e=event: fire_and_forget(f"nyxus-sound.sh {e}")))

        # ── EasyEffects EQ preset switcher (Tier A · 2026-05-14) ────
        # Reads /etc/skel/.config/easyeffects/output/*.json (shipped) +
        # ~/.config/easyeffects/output/*.json (user-added). Activating
        # a preset calls `easyeffects -l <name>` which is the documented
        # CLI for live preset load. State source of truth is the
        # EasyEffects daemon itself; we only display + dispatch.
        eq = _KIT.KitGroup(
            title="Audio EQ presets",
            note="Live preset switcher for EasyEffects (output bus). "
                        "Requires the easyeffects --gapplication-service "
                        "autostart in hyprland.conf.")
        self.add_group(eq)
        if not have("easyeffects"):
            eq.add(action_row(
                "Install EasyEffects",
                "System-wide audio equaliser and effects (output bus)",
                "Install",
                lambda: install_packages(self.win, "EasyEffects",
                                         "easyeffects", "lsp-plugins-lv2"),
                css="nyx-pill-ok"))
        else:
            preset_dirs = [
                Path("/etc/skel/.config/easyeffects/output"),
                Path.home() / ".config" / "easyeffects" / "output",
            ]
            seen: dict[str, Path] = {}
            for d in preset_dirs:
                if d.is_dir():
                    for p in sorted(d.glob("*.json")):
                        seen.setdefault(p.stem, p)
            if not seen:
                eq.add(empty_row(
                    "No presets found",
                    "Add JSON presets to ~/.config/easyeffects/output/"))
            else:
                for name in sorted(seen):
                    eq.add(action_row(
                        name.replace("-", " "),
                        f"Load via `easyeffects -l {name}`",
                        "Apply",
                        lambda n=name: sh_async(
                            ["easyeffects", "-l", n],
                            lambda r, nm=n: self.toast(
                                f"applied {nm}" if r[0] == 0
                                else f"apply failed: {nm}"),
                            timeout=4)))
            eq.add(action_row(
                "Open EasyEffects",
                "Full UI for editing + saving presets",
                "Launch",
                lambda: fire_and_forget("easyeffects")))

        self._render_all()
        self.add_pill(status_pill("live", "ok"))
        self.schedule_refresh(6000, self._tick)

    def _tick(self) -> bool:
        self._render_all()
        return True

    def _render_all(self) -> None:
        self._render_server()
        self._render_devices("sinks", self.out_grp, "set-sink-volume",
                             "set-sink-mute", "set-default-sink")
        self._render_devices("sources", self.in_grp, "set-source-volume",
                             "set-source-mute", "set-default-source")

    def _render_server(self) -> None:
        _clear_group(self.server_grp)
        if not have("pactl"):
            self.server_grp.add(empty_row(
                "pactl not installed",
                "Install pipewire-pulse or pulseaudio-utils"))
            return
        rc, out, _ = sh(["pactl", "info"], timeout=3)
        info = {}
        for line in out.splitlines():
            if ":" in line:
                k, v = line.split(":", 1)
                info[k.strip()] = v.strip()
        name = info.get("Server Name", "(no audio server)")
        backend = "PipeWire" if "PipeWire" in name else \
                  ("PulseAudio" if "PulseAudio" in name else "?")
        self.server_grp.add(kv_row("Backend", backend))
        self.server_grp.add(kv_row("Server", name))
        self.server_grp.add(kv_row("Default sink",
                                   info.get("Default Sink", "?")))
        self.server_grp.add(kv_row("Default source",
                                   info.get("Default Source", "?")))

    def _render_devices(self, kind: str, grp: Adw.PreferencesGroup,
                        vol_cmd: str, mute_cmd: str, default_cmd: str) -> None:
        _clear_group(grp)
        if not have("pactl"):
            grp.add(empty_row("pactl not installed", ""))
            return
        rc, out, _ = sh(["pactl", "list", kind, "short"], timeout=3)
        if rc != 0 or not out.strip():
            grp.add(empty_row(f"No {kind[:-1]} devices found", ""))
            return
        # Default device id
        rc2, defout, _ = sh(["pactl", "get-default-" + kind[:-1]], timeout=2)
        default_id = defout.strip() if rc2 == 0 else ""

        rc3, full, _ = sh(["pactl", "list", kind], timeout=4)
        # Parse description, mute, volume per device id
        devices = {}
        cur = None
        for line in full.splitlines():
            m = re.match(r"^\s*Name:\s+(.+)$", line)
            if m and not line.startswith("\t\t"):
                cur = m.group(1)
                devices[cur] = {"desc": cur, "mute": False, "vol": 0}
                continue
            if cur is None:
                continue
            md = re.match(r"^\s*Description:\s+(.+)$", line)
            if md:
                devices[cur]["desc"] = md.group(1)
            mm = re.match(r"^\s*Mute:\s+(yes|no)", line)
            if mm:
                devices[cur]["mute"] = (mm.group(1) == "yes")
            mv = re.match(r"^\s*Volume:.*?(\d+)%", line)
            if mv:
                devices[cur]["vol"] = int(mv.group(1))

        for did, d in devices.items():
            is_default = (did == default_id)
            sub = "default device" if is_default else did[:60]
            row = Adw.ActionRow(title=d["desc"], subtitle=sub)
            # Volume slider
            scale = Gtk.Scale.new_with_range(
                Gtk.Orientation.HORIZONTAL, 0, 150, 5)
            scale.set_value(min(d["vol"], 150))
            scale.set_size_request(180, -1)
            scale.set_draw_value(False)
            debounced(scale,
                      lambda v, i=did, c=vol_cmd: sh_async(
                          ["pactl", c, i, f"{int(v)}%"],
                          None, timeout=3))
            row.add_suffix(scale)
            # Mute switch
            mute = Gtk.Switch()
            mute.set_active(not d["mute"])  # active = unmuted (sound on)
            mute.set_valign(Gtk.Align.CENTER)
            mute.set_tooltip_text("toggle audio")
            mute.connect("notify::active",
                         lambda sw, _p, i=did, c=mute_cmd: sh_async(
                             ["pactl", c, i,
                              "0" if sw.get_active() else "1"],
                             None, timeout=3))
            row.add_suffix(mute)
            # Set-default button (if not current default)
            if not is_default:
                btn = Gtk.Button(label="Default")
                btn.add_css_class("nyx-pill")
                btn.set_valign(Gtk.Align.CENTER)
                btn.connect("clicked",
                            lambda _b, i=did, c=default_cmd: (
                                sh_async(["pactl", c, i],
                                         lambda r: self.toast(
                                             "default set" if r[0] == 0
                                             else "failed"),
                                         timeout=3)))
                row.add_suffix(btn)
            grp.add(row)



# ──────────────────────────────────────────────────────────────────────
# DATE & TIME — timedatectl, world clock
# ──────────────────────────────────────────────────────────────────────
class DateTimePage(SectionPage):
    KEY = "datetime"

    def build(self) -> None:
        rc, out, _ = sh(["timedatectl"], timeout=3)
        info = {}
        for line in out.splitlines():
            if ":" in line:
                k, v = line.split(":", 1)
                info[k.strip()] = v.strip()

        sys_grp = _KIT.KitGroup(title="System time")
        self.add_group(sys_grp)
        for label, key in (("Local time",     "Local time"),
                           ("Universal time", "Universal time"),
                           ("RTC time",       "RTC time"),
                           ("Time zone",      "Time zone")):
            sys_grp.add(kv_row(label, info.get(key, "?")))

        # NTP toggle
        ntp_on = info.get("System clock synchronized", "").lower() == "yes"
        ntp_sw = Adw.SwitchRow(
            title="Network time (NTP)",
            subtitle="Auto-sync the system clock from internet time servers")
        ntp_sw.set_active(ntp_on)
        ntp_sw.connect("notify::active", self._on_ntp)
        sys_grp.add(ntp_sw)

        # RTC mode
        rtc_local = info.get("RTC in local TZ", "no").lower() == "yes"
        rtc_sw = Adw.SwitchRow(
            title="RTC stored in local time",
            subtitle="Off = UTC (recommended for Linux-only systems)")
        rtc_sw.set_active(rtc_local)
        rtc_sw.connect("notify::active", self._on_rtc_local)
        sys_grp.add(rtc_sw)

        # Sync now
        sys_grp.add(action_row(
            "Resync clock now",
            "Restart the time service to force an NTP sync",
            "Sync",
            lambda: sh_async(
                ["pkexec", "systemctl", "restart", "systemd-timesyncd"],
                lambda r: self.toast("resynced" if r[0] == 0
                                     else "needs sudo / not installed"),
                timeout=10)))

        # ── Automatic time zone (WIP-722) ─────────────────────────
        #
        # ⛔ OPT-IN, AND DEFAULT OFF. This reads the person's LOCATION.
        #    Windows and macOS both do it without asking; this build's
        #    posture is honest-and-asked, so the switch starts off and the
        #    manual picker below — which works, and which is what everyone
        #    gets by default — is left exactly as it was. The two are not
        #    alternatives to each other: the manual picker always wins,
        #    because a person who typed a zone has said something the
        #    machine has no business overruling.
        auto_grp = _KIT.KitGroup(
            title="Automatic time zone",
            note="Off by default. Turning it on lets this machine "
                        "read its location to work out the time zone")
        self.add_group(auto_grp)
        self._auto_grp = auto_grp
        self._render_autotz()

        # Timezone picker
        tz_grp = _KIT.KitGroup(title="Time zone")
        self.add_group(tz_grp)
        rc, tzs_out, _ = sh(["timedatectl", "list-timezones"], timeout=4)
        zones = tzs_out.splitlines() if rc == 0 else []
        if zones:
            sl = Gtk.StringList.new(zones)
            combo = Adw.ComboRow(title="Time zone")
            combo.set_subtitle(f"{len(zones)} zones available")
            combo.set_model(sl)
            cur_tz = info.get("Time zone", "").split(" ")[0]
            try:
                combo.set_selected(zones.index(cur_tz))
            except (ValueError, AttributeError):
                pass
            tz_grp.add(combo)
            tz_grp.add(action_row(
                "Apply selected zone",
                "Requires sudo",
                "Apply",
                lambda c=combo, z=zones: sh_async(
                    ["pkexec", "timedatectl", "set-timezone",
                     z[c.get_selected()]],
                    lambda r: self.toast(
                        f"tz → {z[c.get_selected()]}"
                        if r[0] == 0 else "needs sudo"),
                    timeout=10),
                css="nyx-pill-ok"))
        else:
            tz_grp.add(empty_row("Timezone list unavailable",
                                  "timedatectl list-timezones returned "
                                  "empty"))

        # World clock
        wc = _KIT.KitGroup(title="World clock")
        self.add_group(wc)
        for label, tz in (("New York", "America/New_York"),
                          ("London",   "Europe/London"),
                          ("Berlin",   "Europe/Berlin"),
                          ("Tokyo",    "Asia/Tokyo"),
                          ("Sydney",   "Australia/Sydney")):
            rc, t, _ = sh(["env", f"TZ={tz}", "date", "+%a %H:%M:%S"],
                          timeout=2)
            wc.add(kv_row(label, t.strip() or "?", subtitle=tz))

        self.add_pill(status_pill("ntp" if ntp_on else "manual",
                                  "ok" if ntp_on else "warn"))

    # ── Automatic time zone (WIP-722 / GAP-936) ───────────────────────
    #
    # Every read and write goes through nyxus-autotz, which is where the
    # honesty lives: it refuses to resolve unless the opt-in marker exists,
    # it says "couldn't determine location" rather than guessing, and it
    # names its own method as coarse. This page is a face for that engine
    # and adds no policy of its own — a second copy of the rule is how the
    # rules drift.

    _AUTOTZ = "nyxus-autotz"

    def _autotz_status(self) -> dict:
        if not have(self._AUTOTZ):
            return {}
        rc, out, _ = sh([self._AUTOTZ, "status", "--json"], timeout=6)
        try:
            d = json.loads(out or "{}")
        except Exception:
            return {}
        return d if isinstance(d, dict) else {}

    def _render_autotz(self) -> None:
        grp = self._auto_grp
        _clear_group(grp)
        st = self._autotz_status()
        if not st:
            grp.add(empty_row(
                "Automatic time zone is not available",
                "nyxus-autotz could not be run on this system."))
            return

        on = bool(st.get("enabled"))
        sw = Adw.SwitchRow(
            title="Set time zone automatically",
            subtitle=("Reads this machine's location through the system "
                      "location service and picks the nearest time zone. "
                      "Needs an administrator password to turn on or off, "
                      "because the clock belongs to the whole machine."))
        sw.set_active(on)
        sw.connect("notify::active", self._on_autotz_toggled)
        grp.add(sw)

        if on:
            grp.add(action_row(
                "Check my location now",
                "Works out the zone again and applies it if it changed",
                "Check",
                self._autotz_apply_now))
            # How it decided, in the open. A coarse method that shows its
            # working can be argued with; one that only prints an answer
            # cannot, and this one CAN be wrong near a boundary.
            grp.add(action_row(
                "Where does it think I am?",
                "Resolves and shows the zone WITHOUT changing the clock",
                "Show",
                self._autotz_dry_run))
        else:
            grp.add(empty_row(
                "Nothing is reading your location",
                "The time zone below is whatever you set by hand, and "
                "nothing on this machine will change it."))

    def _on_autotz_toggled(self, sw, _p) -> None:
        wanted = sw.get_active()
        # pkexec, matching every other write on this page. The marker is a
        # system file on purpose: one clock, one machine, so a per-user
        # switch would let one account silently move another's meetings.
        sh_async(
            ["pkexec", self._AUTOTZ, "enable" if wanted else "disable"],
            lambda r: (self.toast(
                ("automatic time zone on" if wanted
                 else "automatic time zone off")
                if r[0] == 0 else "needs admin — nothing changed"),
                self._render_autotz(),
                self._autotz_apply_now() if (wanted and r[0] == 0) else None),
            timeout=20)

    def _autotz_apply_now(self) -> None:
        # --force because the person is standing right here having just
        # pressed a control they can see. The marker guard exists to stop
        # a machine reading its location UNASKED; this is the asking.
        sh_async(
            ["pkexec", self._AUTOTZ, "apply", "--force", "--json"],
            self._autotz_report, timeout=60)

    def _autotz_dry_run(self) -> None:
        sh_async([self._AUTOTZ, "resolve", "--json"],
                 self._autotz_report, timeout=60)

    def _autotz_report(self, r) -> None:
        rc, out = r[0], (r[1] if len(r) > 1 else "")
        try:
            d = json.loads(out or "{}")
        except Exception:
            d = {}
        if not d.get("ok"):
            # ⛔ NEVER "done" ON A FAILURE. The row's own words: if it
            #    cannot work out where the machine is, say so, change
            #    nothing, and leave the manual zone alone.
            reason = d.get("reason") or "couldn't determine location"
            detail = d.get("detail") or ""
            self.toast(f"{reason}{' — ' + detail if detail else ''}"[:160])
            return
        zone = d.get("zone", "?")
        km = d.get("km_to_zone_city")
        up = d.get("runner_up") or ""
        near = f" · next nearest {up}" if up else ""
        if d.get("changed"):
            self.toast(f"time zone set to {zone} "
                       f"({km} km from that zone's city{near})")
        else:
            self.toast(f"{zone} — already correct "
                       f"({km} km from that zone's city{near})")

    def _on_ntp(self, sw, _pspec) -> None:
        sh_async(["pkexec", "timedatectl", "set-ntp",
                  "true" if sw.get_active() else "false"],
                 lambda r: self.toast("NTP changed" if r[0] == 0
                                      else "needs sudo"),
                 timeout=10)

    def _on_rtc_local(self, sw, _pspec) -> None:
        sh_async(["pkexec", "timedatectl", "set-local-rtc",
                  "1" if sw.get_active() else "0"],
                 lambda r: self.toast("RTC mode changed" if r[0] == 0
                                      else "needs sudo"),
                 timeout=10)


# ──────────────────────────────────────────────────────────────────────
# COLOR — colord (`colormgr`) ICC profile import & per-display assign
# ──────────────────────────────────────────────────────────────────────
class ColorPage(SectionPage):
    """Color profile management via colord (`colormgr` CLI).

    Real reads (get-devices-by-kind display, get-profiles), real writes
    (import-profile, device-add-profile, device-make-profile-default).
    Profiles persist in ~/.local/share/icc/ via colord, no behind-the-
    back file edits.
    """
    KEY = "color"

    def build(self) -> None:
        intro = _KIT.KitGroup(
            title="Color management",
            note="ICC profiles via colord — applied at session "
                        "start by colord-session.")
        self.add_group(intro)
        if not have("colormgr"):
            intro.add(empty_row(
                "colord is not on this image",
                "Settings ▸ Display ▸ Colour profiles lists ICC files "
                "in /usr/share/color/icc and ~/.local/share/icc and "
                "remembers a choice per screen. This build does not "
                "ship colord, so nothing on this page can load a "
                "profile into the session."))
            intro.add(action_row(
                "Open Display (colour profiles)",
                "Per-screen ICC picker lives next to Night Light",
                "Open",
                lambda: self._jump_to("display")))
            self.add_pill(status_pill("colord missing", "warn"))
            return

        self.dev_group = _KIT.KitGroup(
            title="Display devices",
            note="Each detected display can hold an assigned ICC "
                        "profile.")
        self.add_group(self.dev_group)

        self.prof_group = _KIT.KitGroup(
            title="Imported profiles",
            note="ICC files registered with colord on this user.")
        self.add_group(self.prof_group)

        acts = _KIT.KitGroup(
            title="Actions",
            note="Import an ICC, open the profile folder, or jump "
                        "to Display night-light controls")
        self.add_group(acts)
        acts.add(action_row(
            "Import ICC profile…",
            "Pick an .icc/.icm file to register with colord",
            "Import",
            lambda: self._import_icc(),
            css="nyx-pill-ok"))
        acts.add(action_row(
            "Open user ICC folder",
            "~/.local/share/icc",
            "Open",
            lambda: fire_and_forget(
                "xdg-open ~/.local/share/icc")))
        acts.add(action_row(
            "Open Display (night light)",
            "Warm-shift / night light lives under Display",
            "Open",
            lambda: self._jump_to("display")))

        self._render()
        self.schedule_refresh(15000, self._tick)

    def _tick(self) -> bool:
        self._render()
        return True

    def _track(self, grp: Adw.PreferencesGroup, row: Gtk.Widget) -> None:
        grp.add(row)
        if not hasattr(grp, "_rows"):
            grp._rows = []  # type: ignore[attr-defined]
        grp._rows.append(row)  # type: ignore[attr-defined]

    def _import_icc(self) -> None:
        dlg = Gtk.FileChooserNative(
            title="Choose an ICC/ICM colour profile",
            transient_for=self.win,
            action=Gtk.FileChooserAction.OPEN,
            accept_label="Import", cancel_label="Cancel")
        flt = Gtk.FileFilter()
        flt.set_name("Colour profiles")
        for pat in ("icc", "icm", "ICC", "ICM"):
            flt.add_pattern(f"*.{pat}")
        dlg.add_filter(flt)
        dlg.connect("response", self._on_icc_chosen)
        dlg.show()
        self._icc_dlg = dlg  # keep alive

    def _on_icc_chosen(self, dlg, resp) -> None:
        gfile = dlg.get_file() if resp == Gtk.ResponseType.ACCEPT else None
        dlg.destroy()
        if gfile is None:
            return
        path = gfile.get_path()
        if not path:
            return
        sh_async(
            ["colormgr", "import-profile", path],
            lambda r: (self.toast(
                "profile imported" if r[0] == 0 else "import failed"),
                self._render()),
            timeout=15)

    def _clear(self, grp: Adw.PreferencesGroup) -> None:
        for row in getattr(grp, "_rows", []):
            grp.remove(row)
        grp._rows = []  # type: ignore[attr-defined]

    @staticmethod
    def _parse_blocks(text: str) -> List[dict]:
        out: List[dict] = []
        cur: dict = {}
        for ln in text.splitlines():
            s = ln.strip()
            if not s:
                if cur:
                    out.append(cur)
                    cur = {}
                continue
            if ":" in s:
                k, v = s.split(":", 1)
                cur[k.strip()] = v.strip()
        if cur:
            out.append(cur)
        return out

    def _list_devices(self) -> List[dict]:
        rc, out, err = sh(["colormgr", "get-devices-by-kind", "display"],
                          timeout=4)
        if rc != 0:
            log.warning("colormgr get-devices-by-kind display rc=%d "
                        "err=%r", rc, err)
            self.toast(f"colormgr device list failed: "
                       f"{(err or 'see log')[:60]}")
            return []
        return self._parse_blocks(out)

    def _list_profiles(self) -> List[dict]:
        rc, out, err = sh(["colormgr", "get-profiles"], timeout=4)
        if rc != 0:
            log.warning("colormgr get-profiles rc=%d err=%r", rc, err)
            self.toast(f"colormgr profile list failed: "
                       f"{(err or 'see log')[:60]}")
            return []
        return self._parse_blocks(out)

    def _render(self) -> None:
        self._clear(self.dev_group)
        self._clear(self.prof_group)
        self.clear_pills()

        devs = self._list_devices()
        if not devs:
            self._track(self.dev_group, empty_row(
                "No color-managed displays detected",
                "Make sure colord.service is running and the session is "
                "registered with colord."))
            self.add_pill(status_pill("0 devices", "warn"))
        else:
            self.add_pill(status_pill(
                f"{len(devs)} display(s)", "ok"))
            for d in devs:
                obj = d.get("Object Path", "")
                model = (d.get("Model") or d.get("Device ID")
                         or "Display")
                cur_prof = (d.get("Default Profile")
                            or d.get("Profile") or "")
                cur_label = (Path(cur_prof).name
                             if cur_prof else "(no profile assigned)")
                row = Adw.ActionRow(title=model,
                                    subtitle=f"profile · {cur_label}")
                btn = Gtk.Button(label="Import & assign ICC")
                btn.set_valign(Gtk.Align.CENTER)
                btn.connect("clicked",
                            lambda _b, dp=obj: self._pick_icc(dp))
                row.add_suffix(btn)
                self._track(self.dev_group, row)

        profs = self._list_profiles()
        if not profs:
            self._track(self.prof_group, empty_row(
                "No imported profiles",
                "Use Import &amp; assign ICC on a display to add a "
                "profile."))
        else:
            for p in profs[:24]:
                title = (p.get("Title") or p.get("Profile ID")
                         or "(profile)")
                fname = Path(p.get("Filename", "")).name
                sub = fname or p.get("Profile ID", "") or "(no path)"
                self._track(self.prof_group, Adw.ActionRow(
                    title=title, subtitle=sub))

    def _pick_icc(self, dev_path: str) -> None:
        if not dev_path:
            self.toast("device path missing — refresh and try again")
            return
        dlg = Gtk.FileChooserNative(
            title="Pick an ICC profile",
            transient_for=self.win,
            action=Gtk.FileChooserAction.OPEN,
            accept_label="Import",
            cancel_label="Cancel")
        flt = Gtk.FileFilter()
        flt.set_name("ICC profiles")
        flt.add_pattern("*.icc")
        flt.add_pattern("*.icm")
        flt.add_pattern("*.ICC")
        flt.add_pattern("*.ICM")
        dlg.add_filter(flt)
        dlg.connect("response",
                    lambda d, r: self._on_icc_picked(d, r, dev_path))
        dlg.show()
        self._icc_dlg = dlg

    def _on_icc_picked(self, dlg, resp, dev_path: str) -> None:
        if resp != Gtk.ResponseType.ACCEPT:
            dlg.destroy()
            self._icc_dlg = None
            return
        f = dlg.get_file()
        dlg.destroy()
        self._icc_dlg = None
        if not f:
            return
        path = f.get_path()
        if not path:
            self.toast("could not resolve picked file")
            return
        rc, out, err = sh(["colormgr", "import-profile", path], timeout=10)
        if rc != 0:
            self.toast(f"import failed: {(err or 'see log')[:80]}")
            log.warning("colormgr import-profile %s: %s", path, err)
            return
        prof_path = ""
        for ln in out.splitlines():
            s = ln.strip()
            if s.lower().startswith("object path"):
                prof_path = s.split(":", 1)[1].strip()
                break
        if not prof_path:
            for p in self._list_profiles():
                if p.get("Filename", "").endswith(Path(path).name):
                    prof_path = p.get("Object Path", "")
                    break
        if not prof_path:
            self.toast("imported, but couldn't locate profile path")
            log.warning("colormgr import succeeded but Object Path "
                        "missing in stdout=%r", out)
            self._render()
            return
        rc1, _, e1 = sh(["colormgr", "device-add-profile",
                         dev_path, prof_path], timeout=5)
        rc2, _, e2 = sh(["colormgr", "device-make-profile-default",
                         dev_path, prof_path], timeout=5)
        if rc1 == 0 and rc2 == 0:
            self.toast(f"assigned {Path(path).name}")
        else:
            err_msg = (e1 or e2 or "see log").strip()
            self.toast(f"assign failed: {err_msg[:80]}")
            log.warning(
                "colormgr add/make-default failed dev=%s prof=%s "
                "rc=(%d,%d) err=(%r,%r)",
                dev_path, prof_path, rc1, rc2, e1, e2)
        self._render()


class KeyboardPage(SectionPage):
    KEY = "keyboard"

    def build(self) -> None:
        layout_grp = _KIT.KitGroup(
            title="Layout",
            note="Live values from hyprctl getoption input:kb_*")
        self.add_group(layout_grp)
        if not have("hyprctl"):
            layout_grp.add(empty_row(
                "hyprctl not found",
                "This page expects Hyprland"))
            self.add_pill(status_pill("no hypr", "danger"))
            return
        for label, opt in (("Layout",   "input:kb_layout"),
                           ("Variant",  "input:kb_variant"),
                           ("Model",    "input:kb_model"),
                           ("Options",  "input:kb_options"),
                           ("Rules",    "input:kb_rules")):
            rc, out, _ = sh(["hyprctl", "getoption", opt, "-j"], timeout=2)
            try:
                val = json.loads(out or "{}").get("str", "") or "(default)"
            except Exception:
                val = "?"
            layout_grp.add(kv_row(label, val))

        # Repeat rate
        rep = _KIT.KitGroup(
            title="Key repeat",
            note="Repeat rate (per second) and delay before repeat "
                        "kicks in")
        self.add_group(rep)
        rc, out, _ = sh(["hyprctl", "getoption", "input:repeat_rate", "-j"],
                        timeout=2)
        try:
            cur_rate = int(json.loads(out or "{}").get("int", 25))
        except Exception:
            cur_rate = 25
        rate_row = Adw.ActionRow(title="Repeat rate",
                                 subtitle=f"current: {cur_rate}/sec")
        rate_scale = Gtk.Scale.new_with_range(
            Gtk.Orientation.HORIZONTAL, 5, 80, 1)
        rate_scale.set_value(cur_rate)
        rate_scale.set_size_request(220, -1)
        rate_scale.set_draw_value(True)
        debounced(rate_scale,
                  lambda v: sh_async(
                      ["hyprctl", "keyword", "input:repeat_rate",
                       str(int(v))], None, timeout=2))
        rate_row.add_suffix(rate_scale)
        rep.add(rate_row)

        rc, out, _ = sh(["hyprctl", "getoption", "input:repeat_delay", "-j"],
                        timeout=2)
        try:
            cur_delay = int(json.loads(out or "{}").get("int", 600))
        except Exception:
            cur_delay = 600
        delay_row = Adw.ActionRow(title="Repeat delay (ms)",
                                  subtitle=f"current: {cur_delay} ms")
        delay_scale = Gtk.Scale.new_with_range(
            Gtk.Orientation.HORIZONTAL, 100, 2000, 50)
        delay_scale.set_value(cur_delay)
        delay_scale.set_size_request(220, -1)
        delay_scale.set_draw_value(True)
        debounced(delay_scale,
                  lambda v: sh_async(
                      ["hyprctl", "keyword", "input:repeat_delay",
                       str(int(v))], None, timeout=2))
        delay_row.add_suffix(delay_scale)
        rep.add(delay_row)

        # Numlock on boot
        nl = _KIT.KitGroup(title="Modifier behaviour")
        self.add_group(nl)
        rc, out, _ = sh(["hyprctl", "getoption", "input:numlock_by_default",
                         "-j"], timeout=2)
        try:
            nl_on = bool(json.loads(out or "{}").get("int", 0))
        except Exception:
            nl_on = False
        nl_sw = Adw.SwitchRow(title="Numlock on by default",
                              subtitle="Hyprland sets numlock at session "
                                       "start")
        nl_sw.set_active(nl_on)
        nl_sw.connect("notify::active",
                      lambda sw, _p: sh_async(
                          ["hyprctl", "keyword",
                           "input:numlock_by_default",
                           "true" if sw.get_active() else "false"],
                          lambda r: self.toast(
                              "applied" if r[0] == 0 else "failed"),
                          timeout=2))
        nl.add(nl_sw)

        # ── Compose key + layout switcher (writes input:kb_options) ──
        # Persists via ~/.config/hypr/nyxus-input.conf with auto-source
        # so settings survive a reboot. Compose and grp tokens are
        # mutated independently — toggling one never disturbs the other.
        sw_grp = _KIT.KitGroup(
            title="Compose &amp; layout switcher",
            note="Token edits to input:kb_options "
                        "(persisted to nyxus-input.conf)")
        self.add_group(sw_grp)

        # Canonical local state so back-to-back combo changes don't
        # race on stale hyprctl reads (architect r10b3 fix).
        self._kb_csv = self._kb_options_csv()
        compose_now = self._token_with_prefix(self._kb_csv,
                                              "compose:") or ""
        grp_now = self._token_with_prefix(self._kb_csv, "grp:") or ""

        compose_choices: List[Tuple[str, str]] = [
            ("(off)",       ""),
            ("Right Alt",   "compose:ralt"),
            ("Right Ctrl",  "compose:rctrl"),
            ("Right Win",   "compose:rwin"),
            ("Menu key",    "compose:menu"),
            ("Caps Lock",   "compose:caps"),
        ]
        compose_row = Adw.ComboRow(
            title="Compose key",
            subtitle="Type accented &amp; special characters with a "
                     "two-key sequence")
        compose_model = Gtk.StringList()
        for label, _ in compose_choices:
            compose_model.append(label)
        compose_row.set_model(compose_model)
        try:
            compose_idx = next(i for i, (_, t)
                               in enumerate(compose_choices)
                               if t == compose_now)
        except StopIteration:
            compose_idx = 0
        compose_row.set_selected(compose_idx)
        compose_row.connect(
            "notify::selected",
            lambda r, _p, choices=compose_choices: self._apply_kb_token(
                "compose:", choices[r.get_selected()][1]))
        sw_grp.add(compose_row)

        grp_choices: List[Tuple[str, str]] = [
            ("(off)",          ""),
            ("Alt + Shift",    "grp:alt_shift_toggle"),
            ("Ctrl + Shift",   "grp:ctrl_shift_toggle"),
            ("Win + Space",    "grp:win_space_toggle"),
            ("Caps Lock",      "grp:caps_toggle"),
        ]
        grp_row = Adw.ComboRow(
            title="Layout switcher shortcut",
            subtitle="Cycle between active xkb layouts "
                     "(set kb_layout to a CSV like 'us,de' first)")
        grp_model = Gtk.StringList()
        for label, _ in grp_choices:
            grp_model.append(label)
        grp_row.set_model(grp_model)
        try:
            grp_idx = next(i for i, (_, t)
                           in enumerate(grp_choices)
                           if t == grp_now)
        except StopIteration:
            grp_idx = 0
        grp_row.set_selected(grp_idx)
        grp_row.connect(
            "notify::selected",
            lambda r, _p, choices=grp_choices: self._apply_kb_token(
                "grp:", choices[r.get_selected()][1]))
        sw_grp.add(grp_row)

        # Cheatsheet jump
        ext = _KIT.KitGroup(title="Shortcuts")
        self.add_group(ext)
        # WIP-125. This button ran `eww open --toggle hotkey-cheatsheet`, and
        # eww is the RETIRED shell — not packaged in this build — so it did
        # nothing at all. Its own comment claimed that window was "what Super+/
        # opens", and hyprland.conf records that being fixed when eww was cut
        # on 2026-08-03: the chord now runs ~/.config/rofi/cheatsheet.sh, which
        # reads the live bind tree.
        #
        # So the keybind was corrected and SETTINGS WAS NOT. The same defect in
        # two places, one fixed, and the surviving half then pointed at by a
        # comment asserting it was fine. That is why this row exists: the fix
        # is one line, and the reason it lasted five months is a sentence.
        ext.add(action_row(
            "Open keyboard cheatsheet",
            "Full list of system &amp; Hyprland shortcuts",
            "Open",
            lambda: fire_and_forget(
                os.path.expanduser("~/.config/rofi/cheatsheet.sh"))))

        # ── The shortcut reference (WIP-725) ──────────────────────
        #
        # ★ WHAT WAS HERE BEFORE, AND WHY IT HAD TO GO
        #
        #   Three groups: one live-parsed (and only for labels matching a
        #   hard-coded whitelist), and TWENTY-FOUR ROWS HAND-TYPED. The
        #   hand-typed ones had drifted, and this was measured against the
        #   shipped etc/skel/.config/hypr/hyprland.conf on 2026-08-16, not
        #   guessed:
        #
        #     "Toggle floating   Super + Shift + T"  → Super + V floats;
        #                                              Super + Shift + T is
        #                                              the text lens
        #     "Focus l/r/u/d     Super + arrows"     → Super + arrows SNAP
        #                                              windows; focus is
        #                                              Super + H/K/;
        #     "Move window       Super+Shift+arrows" → Super + Alt + Shift
        #     "Resize window     Super+Ctrl+arrows"  → Super + Alt + Ctrl
        #     "Power menu        Super + Escape"     → Super + X
        #     "Start menu        Super + D"          → Super + Shift + D
        #                                              (Super+D is a
        #                                              peek/opacity toggle)
        #     "Wi-Fi popup       Super + W"          → bound to NOTHING
        #     "Mixer             Super + M"          → bound to NOTHING
        #     "Calendar          Super + C"          → bound to NOTHING
        #     "Bluetooth         Super+Shift+B"      → bound to NOTHING
        #     "Dashboard         Super + `"          → bound to NOTHING
        #
        #   …and the group's own subtitle advertised "EWW panels", eww
        #   being the shell this project DELETED on 2026-08-03 (363 files,
        #   56 MB, "do not reintroduce"). Meanwhile roughly thirty real
        #   bindings — the browser, the snap grid, the group commands, the
        #   zoom lens, gamemode, focus mode, the media keys — appeared
        #   nowhere at all.
        #
        #   A shortcut list that is wrong teaches the person that the map
        #   is wrong, and then they stop reading it. CE's WIP-677 note says
        #   the same thing about the translation card. So NOTHING in this
        #   section is typed: every row below is READ out of the config
        #   that actually ships, keycaps are RENDERED from the (mods, key)
        #   the file spells, and gate 13q39 fails the build if the parse
        #   stops finding the bindings this page claims to describe.
        #
        # ★ AND IT ADMITS ITS GAPS RATHER THAN CURATING THEM AWAY
        #
        #   The only hand-written thing here is a describer: a mapping from
        #   a dispatcher (or an exec'd binary) to plain words. When it does
        #   not recognise something the row is still shown, carrying the
        #   raw action. An incomplete list that says so beats a tidy one
        #   that hides things — and it is the only version that cannot
        #   silently omit a binding somebody adds tomorrow.

        self._shortcut_groups = []
        binds, sources, err = self._read_binds()
        if err:
            g = _KIT.KitGroup(title="Keyboard shortcuts")
            self.add_group(g)
            g.add(empty_row(
                "The shortcut list could not be read",
                err + " — rather than print a list that might be wrong, "
                      "this page prints nothing."))
        else:
            for title, note, rows in self._group_binds(binds):
                g = _KIT.KitGroup(title=title, note=note)
                self.add_group(g)
                for chord, what in rows:
                    g.add(kv_row(what, chord))
            src = _KIT.KitGroup(
                title="Where this list comes from",
                note="Read from the configuration that is actually "
                            "loaded — never from a list kept by hand")
            self.add_group(src)
            src.add(kv_row("Bindings found", str(len(binds))))
            for s in sources:
                src.add(kv_row("Read from", s))
            # Files that exist and are NOT read are worth naming: safe mode
            # is a deliberate example (conf.d/nyxus-safemode.conf is
            # intentionally never sourced), and someone comparing this list
            # against the directory listing deserves to know why.
            src.add(kv_row(
                "Not included",
                "files hyprland.conf does not source",
                subtitle="conf.d/nyxus-safemode.conf ships on purpose "
                         "unsourced, so its bindings are not active and "
                         "are not listed"))

        self.add_pill(status_pill("hypr", "ok"))

    # ══ the shortcut reference: parse, render, group (WIP-725) ════════
    #
    # This is a SECOND parser and that is deliberate, so say why. The host
    # module's parse_hypr_binds() flattens a binding into one display
    # string and looks its label up in a table (_BIND_LABELS) whose entries
    # name programs this build no longer binds — nyxus-clipboard,
    # nyxus-updater, hyprshot, firefox. It also reads only the top-level
    # file. For a page whose entire promise is "this is what your keys
    # actually do", neither is good enough: keycaps have to be rendered
    # from (mods, key) the way CE's WIP-677 card does it, and every sourced
    # drop-in has to be followed. parse_hypr_binds() is left exactly as it
    # is for its existing caller; a row is filed against its stale table.

    #: hyprland spells some keys the way xkb does, not the way they are
    #: printed on the key. Only these need a face. Same idea, and the same
    #: reason, as keycap()'s _KEY_FACE in nyxus_welcome.py.
    _KEY_FACE = {
        "slash": "/", "apostrophe": "'", "semicolon": ";",
        "bracketleft": "[", "bracketright": "]", "grave": "`",
        "minus": "-", "equal": "=", "comma": ",", "period": ".",
        "backslash": "\\", "space": "Space", "return": "Return",
        "mouse_down": "Wheel down", "mouse_up": "Wheel up",
        "mouse:272": "Left mouse", "mouse:273": "Right mouse",
        "mouse:274": "Middle mouse",
    }

    _MOD_FACE = {"SUPER": "Super", "SHIFT": "Shift", "CTRL": "Ctrl",
                 "CONTROL": "Ctrl", "ALT": "Alt", "MOD1": "Alt",
                 "MOD4": "Super", "CAPS": "CapsLock"}

    @classmethod
    def _keycap(cls, mods: str, key: str) -> str:
        """Render one binding as the text a person reads.

        The visible string is derived HERE and nowhere else, from the
        (mods, key) the config spells — which is the whole anti-rot
        mechanism. Nothing in this page may print a chord that no line in
        the config produced.
        """
        parts = [cls._MOD_FACE.get(m.upper(), m.capitalize())
                 for m in mods.split() if m.strip()]
        k = key.strip()
        parts.append(cls._KEY_FACE.get(k, cls._KEY_FACE.get(k.lower(), k)))
        return " + ".join(parts)

    #: Built-in dispatchers → plain words. `{}` takes the argument.
    _DISPATCH_WORDS = {
        "killactive": "Close the active window",
        "exit": "Log out of the session",
        "togglefloating": "Float or unfloat the active window",
        "fullscreen": "Fullscreen the active window",
        "fakefullscreen": "Fullscreen without telling the app",
        "pseudo": "Pseudo-tile the active window",
        "centerwindow": "Centre the active window",
        "togglesplit": "Flip the split direction",
        "layoutmsg": "Layout: {}",
        "workspace": "Go to workspace {}",
        "movetoworkspace": "Move this window to workspace {}",
        "movetoworkspacesilent": "Send this window to workspace {} quietly",
        "togglespecialworkspace": "Show or hide the scratchpad",
        "movefocus": "Move the focus {}",
        "movewindow": "Move the window {}",
        "resizeactive": "Resize the active window",
        "resizewindow": "Resize the window with the mouse",
        "cyclenext": "Switch to the next window",
        "togglegroup": "Group or ungroup these windows",
        "moveoutofgroup": "Take this window out of its group",
        "changegroupactive": "Next or previous window in the group",
        "swapwindow": "Swap this window with the one {}",
        "pin": "Keep this window on every workspace",
    }

    #: Directions, as hyprland spells them.
    _DIR_WORDS = {"l": "left", "r": "right", "u": "up", "d": "down",
                  "left": "left", "right": "right", "up": "up",
                  "down": "down", "f": "forward", "b": "back",
                  "prev": "backwards", "e+1": "forwards",
                  "e-1": "backwards", "previous": "you were last on"}

    #: exec'd programs → plain words. The KEY is the basename the config
    #: actually runs; anything not here still gets a row, showing the
    #: command, because omitting it would be the curated lie this whole
    #: section exists to remove.
    _EXEC_WORDS = {
        "kitty": "Open a terminal", "foot": "Open a terminal",
        "alacritty": "Open a terminal",
        "chromium": "Open the web browser", "firefox": "Open the web browser",
        "nyxus-files": "Open Files", "nautilus": "Open Files",
        "nyxus-screenshot": "Screenshot", "nyxus-settings": "Open Settings",
        "nyxus-doctor": "Open Doctor (diagnostics)",
        "nyxus-sound": "System sounds",
        "nyxus-snap-window": "Snap the window",
        "nyxus-freeform": "Free-form window mode",
        "nyxus-gamemode": "Game mode", "nyxus-focusmode": "Focus mode",
        "nyxus-live-wallpaper": "Live wallpaper",
        "nyxus-wall-next": "Next wallpaper",
        "nyxus-accent-from-wallpaper": "Recolour the theme from the wallpaper",
        "nyxus-shader": "Next desktop shader",
        "nyxus-dream": "Open Dream",
        # ⚠ NO bare "nyxus" entry. `qs ipc call nyxus launcher` passes
        # the word `nyxus` as an ARGUMENT, so a per-binary word for it
        # captured six shell bindings and rendered all of them as "NYXUS".
        # The one genuine use of the `nyxus` launcher is keyed with its
        # verb in _EXEC_ARG_WORDS instead.
        "wlogout": "Log out, restart or shut down",
        "loginctl": "Lock the screen",
        "rofi": "Run a command", "wofi": "Run a command",
        "wpctl": "Volume", "playerctl": "Media",
        "brightnessctl": "Screen brightness",
        "hyprpicker": "Pick a colour from the screen",
        "cheatsheet.sh": "Show the shortcut cheat sheet",
        "nyxus-galaxy-pulse.sh": "Galaxy pulse effect",
        "nyxus-lens.sh": "Zoom the screen",
        "nyxus-pulse.sh": "Pulse effect",
        "systemctl": "Power",
        "qs": "",   # resolved from the IPC verb instead — see below
    }

    #: `qs ipc call nyxus <verb>` is how this build reaches its own shell,
    #: so the verb is the meaning, not the binary.
    _QS_WORDS = {
        "launcher": "Open the Launcher",
        "taskview": "Task view — every open window",
        "flyout": "Quick settings and notifications",
        "power": "Power menu",
    }

    #: Tokens that are shell scaffolding, never the thing being run. The
    #: first pass had a shorter list and it showed: the shipped terminal
    #: bind is `sh -c '(command -v kitty >/dev/null && exec kitty) || ...'`
    #: and the page rendered it as "Run (command".
    _SKIP_TOKENS = frozenset((
        "sh", "-c", "bash", "env", "exec", "python3", "pkexec", "sudo",
        "command", "-v", "if", "then", "else", "elif", "fi", "do", "done",
        "export", "true", "false", "test", "echo", "rm", "-f", "touch",
        "&&", "||", ";", "&", "hyprctl", "notify-send"))

    #: Some binaries do several jobs and the argument is which one. Keyed
    #: on (basename, first meaningful argument). Anything not listed falls
    #: through to the plain per-binary word, which still beats a raw
    #: command line — and a binary listed here with an UNLISTED argument
    #: also falls through rather than disappearing.
    _EXEC_ARG_WORDS = {
        ("nyxus-screenshot", "region"): "Screenshot part of the screen",
        ("nyxus-screenshot", "fullscreen"): "Screenshot the whole screen",
        ("nyxus-screenshot", "window"): "Screenshot one window",
        ("nyxus-screenshot", "video-toggle"): "Start or stop recording",
        ("nyxus-screenshot", "video"): "Record the screen",
        # Both spellings, because hyprland.conf reaches the lens two
        # ways: `nyxus-lens text` on PATH and
        # `~/.config/hypr/scripts/nyxus-lens.sh in` by path. The basename
        # is what this table is keyed on, so both have to be here — and a
        # key that stops matching simply falls through to the per-binary
        # word rather than losing the row.
        ("nyxus-lens", "in"): "Zoom in", ("nyxus-lens", "out"): "Zoom out",
        ("nyxus-lens", "reset"): "Reset the zoom",
        ("nyxus-lens", "text"): "Magnify text under the pointer",
        ("nyxus-lens.sh", "in"): "Zoom in",
        ("nyxus-lens.sh", "out"): "Zoom out",
        ("nyxus-lens.sh", "reset"): "Reset the zoom",
        ("nyxus-lens.sh", "text"): "Magnify text under the pointer",
        ("nyxus-pulse.sh", "toggle"): "Turn the pulse effect on or off",
        ("nyxus-snap-window", "left"): "Snap the window to the left",
        ("nyxus-snap-window", "right"): "Snap the window to the right",
        ("nyxus-snap-window", "up"): "Snap the window to the top",
        ("nyxus-snap-window", "down"): "Snap the window to the bottom",
        ("nyxus-snap-window", "tl"): "Snap to the top-left quarter",
        ("nyxus-snap-window", "tr"): "Snap to the top-right quarter",
        ("nyxus-snap-window", "bl"): "Snap to the bottom-left quarter",
        ("nyxus-snap-window", "br"): "Snap to the bottom-right quarter",
        ("nyxus", "wallpaper_studio"): "Open Wallpaper Studio",
        ("playerctl", "play-pause"): "Play or pause",
        ("playerctl", "next"): "Next track",
        ("playerctl", "previous"): "Previous track",
        ("loginctl", "lock-session"): "Lock the screen",
        ("systemctl", "reboot"): "Restart the machine",
        ("systemctl", "poweroff"): "Shut down",
        ("nyxus-settings", "security"): "Open Settings ▸ Security",
    }

    #: Matched against the whole command line, and only after every
    #: other route has failed. Each needle is a string that appears in the
    #: shipped config today; if the binding goes, so does the row.
    _ARGS_HINTS = (
        ("nyxus-peek.state", "Peek — make windows see-through briefly"),
        ("hyprctl reload", "Reload the desktop configuration"),
    )

    @staticmethod
    def _volume_words(args: str) -> str:
        a = args.lower()
        if "set-mute" in a and "source" in a:
            return "Mute or unmute the microphone"
        if "set-mute" in a:
            return "Mute or unmute the sound"
        if "%+" in a:
            return "Volume up"
        if "%-" in a:
            return "Volume down"
        return "Volume"

    @staticmethod
    def _brightness_words(args: str) -> str:
        if "%+" in args:
            return "Screen brighter"
        if "%-" in args:
            return "Screen dimmer"
        return "Screen brightness"

    @classmethod
    def _exec_tokens(cls, args: str) -> list:
        """Command-line words with shell punctuation and assignments gone.

        Not a shell parser and not pretending to be one. It is a filter
        that throws away the things that are definitely not a program name,
        so that what is left has a chance of being one.
        """
        out = []
        for raw in args.replace(";", " ").split():
            t = raw.strip("'\"()`{}$[]")
            if not t or t.startswith("-") or t.startswith(">") \
                    or t.startswith("2>") or "=" in t:
                continue
            # A program name starts with a letter, digit, dot or slash and
            # is more than one character. Without this, `[` from a shell
            # test survived the strip above and the page rendered
            # "Run [" for the desktop-peek binding.
            # `~` belongs here: hyprland.conf runs six bindings as
            # ~/.config/... and patch3's first version of this line
            # discarded all of them, after which the ARGUMENT ("in",
            # "out", "reset") was the first token left that looked like a
            # program and the page said "Run in".
            if len(t) < 2 or not (t[0].isalnum() or t[0] in "./_~"):
                continue
            out.append(t)
        return out

    def _read_binds(self):
        """[(mods, key, dispatcher, args, flags)], [files read], error.

        Follows `source =` from the top-level config, which is the reason
        conf.d/nyxus-safemode.conf is correctly absent: that file ships
        deliberately unsourced, its bindings are NOT active, and a glob
        over conf.d/ would have listed six shortcuts that do nothing.
        """
        top = _HYPRLAND_CONF
        if not top.exists():
            return [], [], f"{top} does not exist"
        seen_files: list = []
        binds: list = []
        variables = {}
        bind_re = re.compile(
            r"^\s*(bind[lernmtiop]*)\s*=\s*([^,]*),\s*([^,]+?)\s*,"
            r"\s*([^,]+?)\s*(?:,\s*(.*))?$")
        var_re = re.compile(r"^\s*(\$[A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+?)\s*$")
        src_re = re.compile(r"^\s*source\s*=\s*(.+?)\s*$")

        def resolve(raw: str, rel_to: Path) -> Path:
            raw = raw.strip().strip('"').strip("'")
            if raw.startswith("~"):
                return Path(os.path.expanduser(raw))
            if raw.startswith("/"):
                return Path(raw)
            return (rel_to.parent / raw).resolve()

        def walk(path: Path, depth: int = 0) -> None:
            if depth > 8 or str(path) in seen_files:
                return
            try:
                text = path.read_text(encoding="utf-8", errors="replace")
            except OSError:
                return
            seen_files.append(str(path))
            for raw_line in text.splitlines():
                # A '#' anywhere in a hyprland line starts a comment,
                # including inside quotes — HANDOFF records an exec-once
                # that lost its arguments to exactly this. So the comment
                # strip has to happen the same way hyprland does it, and a
                # bind whose command contains a '#' is truncated for us as
                # it is for the compositor.
                line = raw_line.split("#", 1)[0].rstrip()
                if not line.strip():
                    continue
                mv = var_re.match(line)
                if mv and not line.lstrip().startswith("bind"):
                    variables[mv.group(1)] = mv.group(2)
                    continue
                ms = src_re.match(line)
                if ms:
                    walk(resolve(ms.group(1), path), depth + 1)
                    continue
                mb = bind_re.match(line)
                if not mb:
                    continue
                flags, mods, key, disp, args = mb.groups()
                mods = " ".join(mods.split())
                for var, val in variables.items():
                    mods = mods.replace(var, val)
                binds.append((mods, key.strip(), disp.strip(),
                              (args or "").strip(), flags))

        walk(top)
        if not binds:
            return [], seen_files, (
                f"{top} was read but declares no key bindings")
        return binds, seen_files, ""

    @classmethod
    def _describe(cls, disp: str, args: str) -> str:
        """Plain words for one binding, or the raw action if unknown.

        ⛔ THIS FUNCTION NEVER RETURNS EMPTY. A binding it cannot describe
           still produces a row saying what the config runs. The honesty
           rule for this page is that an admitted gap beats a hidden one.
        """
        d = disp.strip()
        a = args.strip()
        if d != "exec":
            words = cls._DISPATCH_WORDS.get(d)
            if words is None:
                return f"{d} {a}".strip()
            if "{}" in words:
                first = a.split()[0].lower() if a else ""
                if first.startswith("special"):
                    # `movetoworkspace special:magic` is the scratchpad, and
                    # "workspace special:magic" is not a phrase anybody
                    # outside this config would recognise.
                    return ("Move this window to the scratchpad"
                            if d.startswith("movetoworkspace")
                            else "Show or hide the scratchpad")
                arg = cls._DIR_WORDS.get(first, a) if a else ""
                return words.format(arg).strip()
            return words
        # exec. The order of the three passes below is the whole fix
        # from the second patch: the FIRST pass looks for a nyxus-* program
        # anywhere in the line, because `alacritty -e nyxus-doctor` is a
        # Doctor binding and not a terminal binding, and because
        # `sh -c '(command -v kitty ...) || exec foot'` buries the real
        # program four tokens deep behind shell scaffolding.
        toks = cls._exec_tokens(a)
        bases = [os.path.basename(t) for t in toks]
        bases = [b for b in bases if b and b not in cls._SKIP_TOKENS]

        def arg_after(base: str) -> str:
            for i, b in enumerate(bases):
                if b == base and i + 1 < len(bases):
                    return bases[i + 1]
            return ""

        def described(base: str) -> str:
            special = cls._EXEC_ARG_WORDS.get((base, arg_after(base)))
            if special:
                return special
            if base == "wpctl":
                return cls._volume_words(a)
            if base == "brightnessctl":
                return cls._brightness_words(a)
            return cls._EXEC_WORDS.get(base) or ""

        # 1 · the shell IPC verb. FIRST, because `qs ipc call nyxus
        #     launcher` contains the word `nyxus` and any rule that looks
        #     for this build's own programs before the verb will match it
        #     and describe the Launcher as "NYXUS". It did.
        if "qs" in bases:
            for v in toks:
                if v in cls._QS_WORDS:
                    return cls._QS_WORDS[v]
        # 2 · this build's own programs win over whatever launches them,
        #     because `alacritty -e nyxus-doctor` is a Doctor binding.
        for b in bases:
            if b.startswith("nyxus") and described(b):
                return described(b)
        # 3 · anything else we have words for.
        for b in bases:
            w = described(b)
            if w:
                return w
        # 4 · A few bindings are inline shell that names no program at
        #     all — the desktop peek writes a state file and calls
        #     hyprctl. The hint is still READ from the command line rather
        #     than attached to a chord, so it cannot outlive the binding.
        for needle, words in cls._ARGS_HINTS:
            if needle in a:
                return words
        # 5 · Nothing recognised. Say what runs anyway — the honesty rule
        #     for this page is that an admitted gap beats a hidden one, and
        #     a row that vanishes is the hidden kind.
        for b in bases:
            if b.startswith("nyxus"):
                return f"Run {b}"
        if bases:
            return f"Run {bases[0]}"
        return f"Run: {a[:60]}" if a else d

    #: (group title, note, predicate over (mods, key, disp, args, flags))
    #: Order is the order they appear on the page.
    @classmethod
    def _bucket(cls, mods: str, key: str, disp: str, args: str) -> str:
        k = key.lower()
        d = disp.lower()
        if k.startswith("xf86audio") or d == "exec" and (
                "playerctl" in args or "wpctl" in args):
            return "media"
        if k.startswith("xf86monbrightness") or "brightnessctl" in args:
            return "media"
        if "screenshot" in args:
            return "shot"
        if d in ("workspace", "movetoworkspace", "movetoworkspacesilent",
                 "togglespecialworkspace"):
            return "ws"
        if d in ("killactive", "togglefloating", "fullscreen", "pseudo",
                 "centerwindow", "layoutmsg", "movefocus", "movewindow",
                 "resizeactive", "resizewindow", "cyclenext", "togglegroup",
                 "moveoutofgroup", "changegroupactive", "swapwindow",
                 "pin", "fakefullscreen"):
            return "win"
        if "nyxus-snap-window" in args or "nyxus-freeform" in args:
            return "win"
        if d == "exit" or "loginctl" in args or "wlogout" in args \
                or "systemctl" in args or "nyxus-settings" in args \
                or "nyxus-doctor" in args or "qs ipc call nyxus power" in args:
            return "sys"
        # This build binds an unusual number of appearance controls — the
        # zoom lens, the shaders, the wallpaper cycle, the pulses. Left in
        # "Launching" they buried the six bindings a person is actually
        # hunting for on that group.
        if any(t in args for t in (
                "nyxus-lens", "nyxus-shader", "nyxus-wall", "nyxus-pulse",
                "nyxus-galaxy-pulse", "nyxus-accent-from-wallpaper",
                "nyxus-live-wallpaper", "nyxus-tint", "nyxus-spray",
                "nyxus-beat", "nyxus-living", "nyxus-dream",
                "wallpaper_studio", "hyprpicker", "nyxus-peek")):
            return "look"
        return "app"

    _BUCKETS = [
        ("app", "Launching", "Opening the things you use"),
        ("win", "Windows", "Moving, sizing and closing what is on screen"),
        ("ws", "Workspaces", "Switching between desks"),
        ("shot", "Screenshots &amp; recording", "Capturing the screen"),
        ("media", "Media, volume &amp; brightness",
         "The keys along the top of the keyboard"),
        ("look", "Appearance &amp; effects",
         "Wallpaper, zoom, shaders and the desktop's own tricks"),
        ("sys", "System &amp; session",
         "Locking, logging out, settings and diagnostics"),
    ]

    def _group_binds(self, binds):
        """[(title, note, [(chord, description)])] in page order."""
        buckets = {name: [] for name, _t, _n in self._BUCKETS}
        for mods, key, disp, args, _flags in binds:
            chord = self._keycap(mods, key)
            what = self._describe(disp, args)
            buckets[self._bucket(mods, key, disp, args)].append((chord, what))
        out = []
        for name, title, note in self._BUCKETS:
            rows = buckets[name]
            if not rows:
                continue
            # Collapse the ten workspace binds into a readable pair rather
            # than twenty near-identical rows, WITHOUT hand-typing either:
            # the range comes from the rows that were actually parsed.
            if name == "ws":
                rows = self._collapse_runs(rows)
            out.append((title, f"{note} · {len(rows)} shown", rows))
        return out

    @staticmethod
    def _collapse_runs(rows):
        """Fold 'Go to workspace 1..10' into one row, from real data."""
        by_what = {}
        order = []
        for chord, what in rows:
            stem = re.sub(r"\s*\d+$", "", what)
            if stem not in by_what:
                by_what[stem] = []
                order.append(stem)
            by_what[stem].append((chord, what))
        out = []
        for stem in order:
            items = by_what[stem]
            if len(items) < 3:
                out.extend(items)
                continue
            keys = [c.rsplit("+", 1)[-1].strip() for c, _w in items]
            prefix = items[0][0].rsplit("+", 1)[0].strip()
            out.append((f"{prefix} + {keys[0]}…{keys[-1]}",
                        f"{stem} 1–{len(items)}"))
        return out

    # ── kb_options helpers (used by Compose + grp comboboxes) ─────────
    def _kb_options_csv(self) -> str:
        rc, out, _ = sh(["hyprctl", "getoption", "input:kb_options",
                         "-j"], timeout=2)
        try:
            return (json.loads(out or "{}").get("str", "") or "").strip()
        except Exception:
            return ""

    @staticmethod
    def _token_with_prefix(csv: str, prefix: str) -> Optional[str]:
        for tok in (t.strip() for t in csv.split(",")):
            if tok and tok.startswith(prefix):
                return tok
        return None

    def _apply_kb_token(self, family_prefix: str, new_token: str) -> None:
        # Use canonical local state (set in build) instead of re-reading
        # hyprctl every call — fixes race when user toggles compose +
        # grp back-to-back before the previous async apply lands.
        cur = getattr(self, "_kb_csv", None)
        if cur is None:
            cur = self._kb_options_csv()
        keep = [t.strip() for t in cur.split(",")
                if t.strip() and not t.strip().startswith(family_prefix)]
        if new_token:
            keep.append(new_token)
        csv = ",".join(keep)
        # Update canonical state synchronously so a follow-up toggle
        # composes against the up-to-date CSV, not a stale read.
        self._kb_csv = csv
        sh_async(
            ["hyprctl", "keyword", "input:kb_options", csv],
            lambda r: self.toast(
                "applied" if r[0] == 0 else "apply failed"),
            timeout=2)
        self._persist_kb_options(csv)
        self._ensure_input_source_line()

    def _persist_kb_options(self, csv: str) -> None:
        p = Path.home() / ".config" / "hypr" / "nyxus-input.conf"
        try:
            p.parent.mkdir(parents=True, exist_ok=True)
        except OSError as e:
            log.warning("mkdir hypr: %s", e)
            self.toast(f"persist mkdir failed: {e}")
            return
        body = ("# Auto-managed by NYXUS Settings — Keyboard page.\n"
                "input {\n"
                f"    kb_options = {csv}\n"
                "}\n")
        try:
            tmp = p.with_suffix(".conf.tmp")
            tmp.write_text(body, encoding="utf-8")
            os.replace(tmp, p)
        except OSError as e:
            log.warning("write nyxus-input.conf: %s", e)
            self.toast(f"persist write failed: {e}")

    def _ensure_input_source_line(self) -> None:
        hp = _HYPRLAND_CONF
        if not hp.exists():
            self.toast("hyprland.conf missing — kb_options won't persist")
            return
        try:
            text = hp.read_text(encoding="utf-8")
        except OSError as e:
            log.warning("read hyprland.conf: %s", e)
            self.toast(f"can't read hyprland.conf: {e}")
            return
        if "nyxus-input.conf" in text:
            return
        try:
            with open(hp, "a", encoding="utf-8") as fh:
                fh.write("\n# nyxus input overrides "
                         "(auto-managed by Settings)\n"
                         "source = ./nyxus-input.conf\n")
        except OSError as e:
            log.warning("append input source line: %s", e)
            self.toast(
                f"can't persist to hyprland.conf: {e} — "
                "keyboard options won't survive reboot")

    # NB: the parsed-shortcut table below is unaffected by the helpers
    # above — they only mutate kb_options tokens, never bind lines.


# ──────────────────────────────────────────────────────────────────────
# MOUSE — hyprctl input devices, sensitivity, natural scroll, tap-to-click
# ──────────────────────────────────────────────────────────────────────
class MousePage(SectionPage):
    KEY = "mouse"

    def build(self) -> None:
        if not have("hyprctl"):
            grp = _KIT.KitGroup(title="Pointer devices")
            self.add_group(grp)
            grp.add(empty_row("hyprctl not found",
                              "This page expects Hyprland"))
            self.add_pill(status_pill("no hypr", "danger"))
            return

        # Sensitivity (global input:sensitivity)
        sens_grp = _KIT.KitGroup(
            title="Pointer",
            note="Sensitivity is a multiplier from -1.0 (slow) to "
                        "+1.0 (fast)")
        self.add_group(sens_grp)
        rc, out, _ = sh(["hyprctl", "getoption", "input:sensitivity", "-j"],
                        timeout=2)
        try:
            cur = float(json.loads(out or "{}").get("float", 0.0))
        except Exception:
            cur = 0.0
        sens_row = Adw.ActionRow(title="Sensitivity",
                                 subtitle=f"current: {cur:+.2f}")
        scale = Gtk.Scale.new_with_range(
            Gtk.Orientation.HORIZONTAL, -1.0, 1.0, 0.05)
        scale.set_value(cur)
        scale.set_size_request(240, -1)
        scale.set_draw_value(True)
        debounced(scale,
                  lambda v: sh_async(
                      ["hyprctl", "keyword", "input:sensitivity",
                       f"{v:.2f}"], None, timeout=2))
        sens_row.add_suffix(scale)
        sens_grp.add(sens_row)

        # Accel profile
        rc, out, _ = sh(["hyprctl", "getoption",
                         "input:accel_profile", "-j"], timeout=2)
        try:
            cur_p = json.loads(out or "{}").get("str", "") or "default"
        except Exception:
            cur_p = "default"
        sl = Gtk.StringList.new(["", "flat", "adaptive"])
        prof = Adw.ComboRow(
            title="Acceleration profile",
            subtitle="empty = libinput default · flat = no accel · "
                     "adaptive = libinput accel")
        prof.set_model(sl)
        idx = {"": 0, "flat": 1, "adaptive": 2}.get(
            cur_p if cur_p in ("flat", "adaptive") else "", 0)
        prof.set_selected(idx)
        prof.connect("notify::selected",
                     lambda c, _p: sh_async(
                         ["hyprctl", "keyword", "input:accel_profile",
                          ["", "flat", "adaptive"][c.get_selected()]],
                         None, timeout=2))
        sens_grp.add(prof)

        # Natural scroll (mouse + touchpad have separate options)
        scroll_grp = _KIT.KitGroup(title="Scrolling")
        self.add_group(scroll_grp)
        for label, key in (("Mouse natural scroll",     "input:natural_scroll"),
                           ("Touchpad natural scroll",
                            "input:touchpad:natural_scroll")):
            rc, out, _ = sh(["hyprctl", "getoption", key, "-j"], timeout=2)
            try:
                v = bool(json.loads(out or "{}").get("int", 0))
            except Exception:
                v = False
            sw = Adw.SwitchRow(title=label, subtitle=key)
            sw.set_active(v)
            sw.connect("notify::active",
                       lambda s, _p, k=key: sh_async(
                           ["hyprctl", "keyword", k,
                            "true" if s.get_active() else "false"],
                           None, timeout=2))
            scroll_grp.add(sw)

        # Touchpad
        tp_grp = _KIT.KitGroup(title="Touchpad")
        self.add_group(tp_grp)
        for label, key in (
                ("Tap to click",        "input:touchpad:tap-to-click"),
                ("Two-finger scroll",   "input:touchpad:scroll_factor"),
                ("Disable while typing","input:touchpad:disable_while_typing"),
                ("Drag lock",           "input:touchpad:drag_lock")):
            rc, out, _ = sh(["hyprctl", "getoption", key, "-j"], timeout=2)
            j = {}
            try:
                j = json.loads(out or "{}")
            except Exception:
                pass
            if "int" in j:
                v = bool(j.get("int", 0))
                sw = Adw.SwitchRow(title=label, subtitle=key)
                sw.set_active(v)
                sw.connect("notify::active",
                           lambda s, _p, k=key: sh_async(
                               ["hyprctl", "keyword", k,
                                "true" if s.get_active() else "false"],
                               None, timeout=2))
                tp_grp.add(sw)
            else:
                tp_grp.add(kv_row(label,
                                  str(j.get("float", j.get("str", "?")))))

        # Live device list
        dev_grp = _KIT.KitGroup(
            title="Detected devices",
            note="From hyprctl devices -j")
        self.add_group(dev_grp)
        rc, out, _ = sh(["hyprctl", "devices", "-j"], timeout=3)
        try:
            d = json.loads(out)
        except Exception:
            d = {}
        for kind in ("mice", "touchpads"):
            for dev in d.get(kind, []) or []:
                dev_grp.add(kv_row(dev.get("name", "?"), kind[:-1]))
        if not d.get("mice") and not d.get("touchpads"):
            dev_grp.add(empty_row("No mice or touchpads reported", ""))
        self.add_pill(status_pill("hypr", "ok"))

        # ── Touchpad gestures (libinput-gestures) ────────────────────
        gst_grp = _KIT.KitGroup(
            title="Touchpad gestures",
            note="3- &amp; 4-finger swipes powered by "
                        "libinput-gestures (user systemd unit)")
        self.add_group(gst_grp)
        if not have("libinput-gestures"):
            gst_grp.add(empty_row(
                "libinput-gestures not installed",
                "Install libinput-gestures to enable swipe gestures."))
        else:
            rc_a, _, _ = sh(
                ["systemctl", "--user", "is-active",
                 "libinput-gestures.service"], timeout=2)
            active = (rc_a == 0)
            sw = Adw.SwitchRow(
                title="Enable swipe gestures",
                subtitle="3-finger L/R = workspace · 4-finger up = "
                         "fullscreen · 4-finger down = toggle floating")
            sw.set_active(active)
            sw.connect("notify::active", self._on_gestures_toggle)
            gst_grp.add(sw)
            gst_grp.add(action_row(
                "Reset to NYXUS defaults",
                "~/.config/libinput-gestures.conf",
                "Reset",
                lambda: self._write_gestures_conf()))

    def _on_gestures_toggle(self, sw: Adw.SwitchRow,
                            _pspec: object) -> None:
        wanted = sw.get_active()
        # Make sure a config file exists before enabling, else the
        # service will fail with no gestures defined.
        cfg = Path.home() / ".config" / "libinput-gestures.conf"
        if wanted and not cfg.exists():
            self._write_gestures_conf(silent=True)
        verb = "enable --now" if wanted \
               else "disable --now"
        sh_async(
            f"systemctl --user {verb} libinput-gestures.service",
            lambda r: self.toast(
                "gestures " + ("on" if wanted else "off")
                if r[0] == 0
                else f"systemd failed: {(r[2] or '').strip()[:60]}"))

    def _write_gestures_conf(self, *, silent: bool = False) -> None:
        cfg = Path.home() / ".config" / "libinput-gestures.conf"
        try:
            cfg.parent.mkdir(parents=True, exist_ok=True)
            cfg.write_text(
                "# nyxus libinput-gestures defaults — "
                "edit freely, keep header to mark as managed\n"
                "gesture swipe left  3 hyprctl dispatch workspace +1\n"
                "gesture swipe right 3 hyprctl dispatch workspace -1\n"
                "gesture swipe up    4 hyprctl dispatch fullscreen 0\n"
                "gesture swipe down  4 hyprctl dispatch togglefloating\n"
                "gesture pinch in    2 hyprctl dispatch killactive\n",
                encoding="utf-8")
            if not silent:
                self.toast("gestures config reset")
        except OSError as e:
            log.warning("write gestures conf: %s", e)
            if not silent:
                self.toast(f"write failed: {e}")



# ──────────────────────────────────────────────────────────────────────
# Tier-1: NETWORK
# ──────────────────────────────────────────────────────────────────────
def nmcli_terse_fields(line: str) -> list[str]:
    """Split one line of `nmcli -t` (terse) output into its fields.

    WIP-649 (credit: BN's fix in nyxus_welcome.py, 2026-08-15) —
    replicated locally because the wizard is a different module and
    importing it from Settings would run a second GTK app's module
    body. Keep the BODY byte-in-sync with the wizard's copy.

    nmcli's terse mode separates fields with ':' and escapes a literal
    ':' inside a value as '\\:' and a literal '\\' as '\\\\' (nmcli(1),
    --terse). A naive split(":") shifts any colon SSID into the SIGNAL
    column — a real AP named "…: home edition 2.4" reproduced that on
    this machine and killed the whole wizard at construction. This
    parser honours the escapes and unescapes the values.
    """
    fields: list[str] = []
    cur: list[str] = []
    it = iter(line)
    for ch in it:
        if ch == "\\":
            cur.append(next(it, ""))
        elif ch == ":":
            fields.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    fields.append("".join(cur))
    return fields


class NetworkPage(SectionPage):
    KEY = "network"

    def build(self) -> None:
        if not have("nmcli"):
            # Honest degradation (WIP-651 flagship): plain words, never
            # a blank pane. Same strings as before, plus the state said
            # the way a person would say it.
            grp = _KIT.KitGroup(title="NetworkManager not available")
            grp.add(Adw.ActionRow(
                title="This page can't manage the network on this system",
                subtitle="NetworkManager isn't running here, so there is "
                         "nothing to show — not a fault in your network."))
            grp.add(Adw.ActionRow(
                title="nmcli not installed",
                subtitle="Install networkmanager to manage Wi-Fi from here."))
            self.add_group(grp)
            self.add_pill(status_pill("nmcli missing", "danger"))
            return

        # ── WIP-651 flagship: the "am I connected, to what, is it
        #    safe" headline ─────────────────────────────────────────────
        self.status_group = _KIT.KitGroup(
            title="Connection",
            note="Am I connected, to what — and is it safe")
        self.add_group(self.status_group)

        # ── Wi-Fi ─────────────────────────────────────────────────────
        self.wifi_group = _KIT.KitGroup(title="Wi-Fi")
        self.add_group(self.wifi_group)

        # ── Known networks ────────────────────────────────────────────
        self.known_group = _KIT.KitGroup(
            title="Known networks",
            note="Networks this machine has saved — connect or forget")
        self.add_group(self.known_group)

        # ── Mobile hotspot ────────────────────────────────────────────
        self.hotspot_group = _KIT.KitGroup(
            title="Mobile hotspot",
            note="Share this machine's connection over Wi-Fi")
        self.add_group(self.hotspot_group)

        # ── Ethernet ──────────────────────────────────────────────────
        self.eth_group = _KIT.KitGroup(title="Ethernet")
        self.add_group(self.eth_group)

        # ── VPN ───────────────────────────────────────────────────────
        self.vpn_group = _KIT.KitGroup(title="VPN connections")
        self.add_group(self.vpn_group)

        # ── DNS ───────────────────────────────────────────────────────
        self.dns_group = _KIT.KitGroup(title="DNS")
        self.add_group(self.dns_group)

        # ── DNS-over-TLS (Tier 2 #13) ─────────────────────────────────
        self.doh_group = _KIT.KitGroup(
            title="Encrypted DNS",
            note="Tunnel DNS lookups through TLS via systemd-"
                        "resolved (drop-in at /etc/systemd/resolved."
                        "conf.d/nyxus-doh.conf).")
        self.add_group(self.doh_group)

        # ── Proxy (Tier 2 #12) ────────────────────────────────────────
        self.proxy_group = _KIT.KitGroup(
            title="System proxy",
            note="GNOME desktop proxy (org.gnome.system.proxy). "
                        "Apps that honour libproxy/glib-networking will "
                        "use these settings automatically.")
        self.add_group(self.proxy_group)

        # ── Firewall surface (Tier 2 #14) ─────────────────────────────
        self.fw_group = _KIT.KitGroup(
            title="Firewall",
            note="Mirror of the UFW rule set; managed by the "
                        "Security Center for full editing.")
        self.add_group(self.fw_group)

        # ── Captive portal (WIP-720) ──────────────────────────────────
        # Placed high on the page in the render order below rather than
        # here, because when it has something to say it is the single most
        # urgent thing on the screen: the network is not carrying traffic
        # and the person is looking at this page to find out why.
        self.portal_group = _KIT.KitGroup(
            title="Network sign-in",
            note="Hotel, airport and cafe Wi-Fi make you sign in on a "
                        "web page before anything works")
        self.add_group(self.portal_group)

        # Lazy state holders for proxy/doh combos so we don't fight the
        # user mid-edit. Filled by _render_proxy/_render_doh on first
        # paint and updated only when the live system value diverges.
        self._proxy_mode_lock = False
        self._doh_lock = False

        self._render()
        # WIP-651 flagship: no polling. The old 8 s schedule_refresh is
        # gone (BM's Updates precedent) — reads ride the page becoming
        # visible plus the explicit Refresh row, and every action's own
        # callback already re-renders. build() just read everything, so
        # the first map after construction is skipped.
        self._built_fresh = True
        self.connect("map", self._on_map)

    # ── re-read on page map only (the no-poll law) ────────────────────
    def _on_map(self, *_a) -> None:
        if self._built_fresh:
            self._built_fresh = False
            return
        self._render()

    def _clear_group(self, grp: Adw.PreferencesGroup) -> None:
        # Adw.PreferencesGroup doesn't expose remove(); the supported way is
        # to track and dispose rows. We manage rows in _rows lists per group.
        for row in getattr(grp, "_rows", []):
            grp.remove(row)
        grp._rows = []  # type: ignore[attr-defined]

    def _track(self, grp: Adw.PreferencesGroup, row: Gtk.Widget) -> None:
        grp.add(row)
        if not hasattr(grp, "_rows"):
            grp._rows = []  # type: ignore[attr-defined]
        grp._rows.append(row)  # type: ignore[attr-defined]

    def _render(self) -> None:
        for g in (self.status_group, self.wifi_group, self.known_group,
                  self.hotspot_group, self.eth_group,
                  self.vpn_group, self.dns_group, self.doh_group,
                  self.proxy_group, self.fw_group, self.portal_group):
            self._clear_group(g)
        self.clear_pills()

        # ── the reads, gathered first (every nmcli -t line goes through
        #    the WIP-649 escape-aware parser — no naive ':' split) ──────
        rc, out, _ = sh("nmcli radio wifi")
        wifi_on = "enabled" in out

        # Active connection summary — one read, three consumers: the
        # headline, the wifi ring, and the VPN half of the safety line.
        rc, act_out, _ = sh("nmcli -t -f NAME,TYPE,DEVICE connection show --active")
        active_conns: list = []          # (name, type, device)
        if rc == 0:
            for line in act_out.splitlines():
                p = nmcli_terse_fields(line)
                if len(p) >= 3:
                    active_conns.append((p[0], p[1], p[2]))
        active_wifi = ""
        wifi_dev = ""
        eth_name, eth_dev = "", ""
        for name, typ, dev in active_conns:
            if typ in ("802-11-wireless", "wifi") and not active_wifi:
                active_wifi, wifi_dev = name, dev
            elif typ in ("802-3-ethernet", "ethernet") and not eth_name:
                eth_name, eth_dev = name, dev
        vpn_up = [n for n, t, _d in active_conns
                  if t in ("vpn", "wireguard")]

        # Available networks
        rc, scan_out, _ = sh("nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY dev wifi")
        seen = set()
        nets = []
        if rc == 0:
            for line in scan_out.splitlines():
                parts = nmcli_terse_fields(line)
                if len(parts) < 4:
                    continue
                inuse, ssid, sig, sec = parts[0], parts[1], parts[2], parts[3] or "open"
                if not ssid or ssid in seen:
                    continue
                seen.add(ssid)
                try:
                    nets.append((inuse.strip() == "*", ssid, int(sig or "0"), sec))
                except ValueError:
                    nets.append((inuse.strip() == "*", ssid, 0, sec))
        nets.sort(key=lambda n: (-1 if n[0] else 0, -n[2]))
        inuse_ssid = next((s for a, s, _g, _c in nets if a), "")

        # Saved connections — one listing serves the known-networks
        # cards AND the VPN section below (it always read exactly this).
        rc, conn_out, _ = sh("nmcli -t -f NAME,TYPE,STATE connection")
        conn_rows: list = []             # (name, type, state)
        if rc == 0:
            for line in conn_out.splitlines():
                p = nmcli_terse_fields(line)
                if len(p) >= 3:
                    conn_rows.append((p[0], p[1], p[2]))
        known_wifi = [(n, st) for n, t, st in conn_rows
                      if t in ("802-11-wireless", "wifi")]

        # ── headline: am I connected, to what, is it safe ─────────────
        self._render_headline(wifi_on, active_wifi, wifi_dev,
                              eth_name, eth_dev, nets, vpn_up)

        # Header pill — the same three-state truth as always.
        if active_wifi:
            self.add_pill(status_pill(f"on  {active_wifi}", "ok"))
        elif wifi_on:
            self.add_pill(status_pill("on  unconnected", "warn"))
        else:
            self.add_pill(status_pill("off", "warn"))

        # ── Wi-Fi: radio, then the networks as kit cards ──────────────
        radio = Adw.SwitchRow(title="Wi-Fi", subtitle="Toggle the wireless radio")
        radio.set_active(wifi_on)
        radio.connect("notify::active", self._on_radio_toggle)
        self._track(self.wifi_group, radio)

        if not nets:
            # §9 empty state
            row = Adw.ActionRow(title="No networks in range",
                                subtitle="Try moving closer to a router or pressing Scan.")
            self._track(self.wifi_group, row)
        else:
            # WIP-651 flagship: available networks as kit NamedCards —
            # signal in the note, a secured/open pill in the preview
            # slot, the kit ring on the network in use. Clicking a card
            # runs the SAME _connect_wifi handler the old Connect
            # button ran (byte-preserved below).
            grid = _KIT.CardGrid(max_per_line=4, min_per_line=2)
            for active, ssid, sig, sec in nets[:12]:
                secured = sec.lower() not in ("", "open", "--")
                bars = self._signal_glyph(sig)
                card = _KIT.NamedCard(
                    ssid,
                    note=f"{bars}  {sig}% signal",
                    slug=(sec if secured else "open"),
                    value=ssid,
                    preview=self._pill_slot(
                        "secured" if secured else "open",
                        "ok" if secured else "warn"))
                if active:
                    grid.add_card(card,
                                  lambda _b, s=ssid:
                                  self.toast(f"already connected to {s}"))
                else:
                    grid.add_card(card,
                                  lambda _b, s=ssid, sc=sec:
                                  self._connect_wifi(s, sc))
            grid.select_value(inuse_ssid or active_wifi)
            self._track(self.wifi_group, _KIT.grid_row(grid))

        scan_row = Adw.ActionRow(title="Rescan",
                                 subtitle="Force a new wireless scan")
        scan_btn = Gtk.Button(label="Scan now")
        scan_btn.set_valign(Gtk.Align.CENTER)
        scan_btn.connect("clicked", self._on_scan)
        scan_row.add_suffix(scan_btn)
        self._track(self.wifi_group, scan_row)

        # ── Known networks — saved profiles as kit cards ──────────────
        if not known_wifi:
            self._track(self.known_group, Adw.ActionRow(
                title="No saved networks",
                subtitle="Join a network once and it will appear here."))
        else:
            in_range = {s: g for _a, s, g, _c in nets}
            kgrid = _KIT.CardGrid(max_per_line=4, min_per_line=2)
            for name, st in known_wifi[:16]:
                if "activated" in st:
                    note, pl, pk = "connected now", "connected", "ok"
                elif name in in_range:
                    note = f"in range · {in_range[name]}% signal"
                    pl, pk = "in range", "ok"
                else:
                    note, pl, pk = "saved · not in range", "saved", "info"
                card = _KIT.NamedCard(name, note=note, slug="saved",
                                      value=name,
                                      preview=self._pill_slot(pl, pk))
                kgrid.add_card(card,
                               lambda _b, n=name: self._known_dialog(n))
            kgrid.select_value(active_wifi)
            self._track(self.known_group, _KIT.grid_row(kgrid))

        # Mobile hotspot
        self._render_hotspot()

        # Ethernet
        rc, dev_out, _ = sh("nmcli -t -f DEVICE,TYPE,STATE device")
        eth_seen = False
        for line in dev_out.splitlines():
            parts = nmcli_terse_fields(line)   # WIP-649 escape-aware
            if len(parts) >= 3 and parts[1] == "ethernet":
                eth_seen = True
                state = parts[2]
                kind = "ok" if state == "connected" else "warn"
                row = Adw.ActionRow(title=parts[0], subtitle=f"state · {state}")
                row.add_suffix(status_pill(state, kind))
                self._track(self.eth_group, row)
        if not eth_seen:
            row = Adw.ActionRow(title="No Ethernet interfaces",
                                subtitle="Plug in an Ethernet cable to see this section populate.")
            self._track(self.eth_group, row)

        # VPN — from the saved-connection listing gathered above (the
        # exact read this section always made, parsed escape-aware).
        any_vpn = False
        for parts in conn_rows:
            if parts[1] in ("vpn", "wireguard"):
                any_vpn = True
                name = parts[0]
                active = "activated" in parts[2]
                row = Adw.ActionRow(title=name, subtitle=parts[1])
                row.add_suffix(status_pill(
                    "connected" if active else "off",
                    "ok" if active else "warn"))
                btn = Gtk.Button(label="Disconnect" if active else "Connect")
                if active:
                    btn.add_css_class("destructive-action")
                btn.set_valign(Gtk.Align.CENTER)
                btn.connect("clicked",
                            lambda _b, n=name, up=not active: self._toggle_vpn(n, up))
                row.add_suffix(btn)
                self._track(self.vpn_group, row)
        if not any_vpn:
            # §9 empty state
            row = Adw.ActionRow(
                title="No VPN connections configured",
                subtitle="Add one with nmcli connection add type wireguard …")
            self._track(self.vpn_group, row)

        # DNS
        rc, dns_out, _ = sh("resolvectl status", timeout=2)
        active_dns = ""
        for line in dns_out.splitlines():
            ln = line.strip()
            if ln.startswith("Current DNS Server:"):
                active_dns = ln.split(":", 1)[1].strip()
                break
            if ln.startswith("DNS Servers:") and not active_dns:
                active_dns = ln.split(":", 1)[1].strip()
        row = Adw.ActionRow(title="Active DNS server",
                            subtitle=active_dns or "unknown")
        self._track(self.dns_group, row)
        ping_row = Adw.ActionRow(title="Connectivity test",
                                 subtitle="Pings 1.1.1.1 three times")
        ping_btn = Gtk.Button(label="Run ping")
        ping_btn.set_valign(Gtk.Align.CENTER)
        ping_btn.connect("clicked", self._on_ping)
        ping_row.add_suffix(ping_btn)
        self._track(self.dns_group, ping_row)

        # Tier 2 #13 / #12 / #14
        self._render_doh()
        self._render_proxy()
        self._render_firewall()
        # WIP-720
        self._render_portal()

    # ── Captive portal (WIP-720) ──────────────────────────────────────
    #
    # ★ THE PREMISE THIS ROW WAS DISPATCHED WITH WAS HALF WRONG, AND THE
    #   CORRECTION IS THE USEFUL PART.
    #
    #   "No connectivity checking" was the brief. In fact the
    #   `networkmanager` package ships
    #   /usr/lib/NetworkManager/conf.d/20-connectivity.conf pointing at
    #   http://ping.archlinux.org/nm-check.txt, and NetworkManager's
    #   `enabled` default is true — so every Suxyn ISO has been making that
    #   request every five minutes since the first bake. Measured on the
    #   build host, not recalled: ConnectivityCheckEnabled true,
    #   ConnectivityCheckUri set, Connectivity 4 (FULL).
    #
    #   So what was missing was never the check. It was (a) anything at all
    #   that USED its answer, and (b) any way for the person to know the
    #   request existed or to stop it. This card is both halves, and
    #   etc/NetworkManager/conf.d/99-nyxus.conf is where the traffic is
    #   written down in plain words.
    #
    # Everything here reads nyxus-portal-watch --json rather than parsing
    # nmcli's prose: nmcli's state words are localised and this build ships
    # an i18n shim, so a parser over them is a bug waiting for a
    # translation. The D-Bus integer is the same in every language.

    _PORTAL_TOOL = "nyxus-portal-watch"

    def _portal_read(self) -> dict:
        if not have(self._PORTAL_TOOL):
            return {}
        rc, out, _ = sh([self._PORTAL_TOOL, "--json"], timeout=6)
        try:
            d = json.loads(out or "{}")
        except Exception:
            return {}
        return d if isinstance(d, dict) else {}

    def _render_portal(self) -> None:
        # Clears its OWN group. _render() clears every group before calling
        # the sub-renders, but the connectivity switch's callback calls
        # this one directly — and down that path the card painted a second
        # copy of itself on top of the first, stale state and all, every
        # time the switch was flipped. A render that depends on its caller
        # having tidied up is a render with one correct caller.
        self._clear_group(self.portal_group)
        info = self._portal_read()
        if not info:
            self._track(self.portal_group, empty_row(
                "Sign-in detection is not available",
                "nyxus-portal-watch could not be run, so this machine "
                "cannot tell you when a network wants you to log in."))
            return
        if not info.get("reachable"):
            self._track(self.portal_group, empty_row(
                "NetworkManager is not reachable",
                "Nothing here can report on the connection."))
            return

        portal = bool(info.get("portal"))
        check_on = bool(info.get("check_enabled"))
        uri = info.get("check_uri") or ""

        if portal:
            # THE reason this card exists. Loud, first, and with the
            # button — the same words as the desktop notification, so a
            # person who dismissed the notice and came looking finds the
            # thing they half-remember rather than a different phrase.
            row = Adw.ActionRow(
                title="Sign in to this network",
                subtitle="This Wi-Fi is connected but will not carry "
                         "traffic until you sign in on its web page.")
            row.add_css_class("nyx-warn-row")
            btn = Gtk.Button(label="Sign in")
            btn.add_css_class("nyx-pill-ok")
            btn.set_valign(Gtk.Align.CENTER)
            btn.connect("clicked", lambda _b: sh_async(
                [self._PORTAL_TOOL, "--open"],
                lambda r: self.toast("opening the sign-in page"
                                     if r[0] == 0
                                     else "nothing here can open a web page"),
                timeout=8))
            row.add_suffix(btn)
            self._track(self.portal_group, row)
        elif check_on:
            self._track(self.portal_group, kv_row(
                "This network", info.get("state") or "?",
                subtitle="No sign-in page is being demanded right now"))
        else:
            self._track(self.portal_group, empty_row(
                "Sign-in detection is off",
                "Nothing is checking, so nothing will tell you when a "
                "network needs you to log in. The switch below turns it "
                "back on."))

        # ── the disclosure, and the off switch beside it ──────────────
        #
        # The Privacy page's promise is "NYXUS sends nothing about you to
        # anyone, ever", and that promise is kept — this is NetworkManager's
        # traffic, not ours, and it predates this feature. But a build that
        # makes that promise owes the person the rest of the sentence, so
        # the request is described here in the same words the config file
        # uses, next to the control that stops it.
        sw = Adw.SwitchRow(
            title="Check whether a network needs a sign-in",
            subtitle=(f"Asks {uri or 'a check address'} for one short line "
                      f"of text every 5 minutes. Nothing is uploaded and "
                      f"nothing identifies you beyond the IP address any "
                      f"web server sees. Turning this off also turns off "
                      f"the sign-in notification."))
        sw.set_active(check_on)
        sw.connect("notify::active", self._on_portal_check_toggled)
        self._track(self.portal_group, sw)

    def _on_portal_check_toggled(self, sw, _p) -> None:
        # NetworkManager's own D-Bus property, set through nmcli's general
        # interface. No password: polkit already grants
        # org.freedesktop.NetworkManager.enable-disable-connectivity-check
        # to a local active session, verified with `nmcli general
        # permissions` on the build host. NM persists the value in
        # /var/lib/NetworkManager/NetworkManager-intern.conf, so it
        # survives a reboot without this page writing a system file.
        wanted = sw.get_active()
        sh_async(
            ["gdbus", "call", "--system",
             "--dest", "org.freedesktop.NetworkManager",
             "--object-path", "/org/freedesktop/NetworkManager",
             "--method", "org.freedesktop.DBus.Properties.Set",
             "org.freedesktop.NetworkManager",
             "ConnectivityCheckEnabled",
             "<%s>" % ("true" if wanted else "false")],
            lambda r: (self.toast(
                ("sign-in detection on" if wanted else
                 "sign-in detection off — nothing will check this network")
                if r[0] == 0 else "NetworkManager refused the change"),
                self._render_portal()),
            timeout=8)

    # ── helpers ───────────────────────────────────────────────────────
    @staticmethod
    def _signal_glyph(sig: int) -> str:
        # Five steps: 0–20 / 21–40 / 41–60 / 61–80 / 81–100
        bars = ["▁", "▂", "▄", "▆", "█"]
        idx = min(4, max(0, sig // 20))
        return "".join(b if i <= idx else "·" for i, b in enumerate(bars))

    @staticmethod
    def _pill_slot(label: str, kind: str) -> Gtk.Widget:
        """A status pill centred in a NamedCard's preview slot — the
        HEMERA / Home-dashboard precedent (the host status_pill in the
        slot; never a custom-drawn preview)."""
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        box.set_halign(Gtk.Align.CENTER)
        box.set_valign(Gtk.Align.CENTER)
        box.set_margin_top(14)
        box.set_margin_bottom(6)
        pill = status_pill(label, kind)
        pill.set_halign(Gtk.Align.CENTER)
        box.append(pill)
        return box

    def _iface_ip(self, dev: str) -> str:
        """The device's IPv4 address, from the same nmcli surface the
        rest of the page reads. Empty string when it can't be read —
        the headline then simply omits the IP line."""
        if not dev:
            return ""
        rc, out, _ = sh(["nmcli", "-t", "-f", "IP4.ADDRESS",
                         "device", "show", dev], timeout=3)
        if rc != 0:
            return ""
        for line in out.splitlines():
            p = nmcli_terse_fields(line)   # WIP-649 escape-aware
            if len(p) >= 2 and p[0].startswith("IP4.ADDRESS") and p[1]:
                return p[1].split("/")[0]
        return ""

    def _doh_summary(self) -> Optional[str]:
        """The Encrypted-DNS half of the safety line. Prefers the read
        the Settings ▸ Encrypted DNS section owns (`nyxus-doh --json`,
        DohPage's source of truth), falls back to this page's own
        resolved drop-in read, and returns None when neither can be
        read — the headline then says "unknown", never a fake state."""
        if have("nyxus-doh"):
            rc, out, _ = sh(["nyxus-doh", "--json"], timeout=3)
            if rc == 0 and out:
                try:
                    mode = json.loads(out).get("mode")
                except Exception:
                    mode = None
                if isinstance(mode, str) and mode:
                    return mode
        return self._doh_current()   # 'off' | preset key | None

    def _render_headline(self, wifi_on: bool, active_wifi: str,
                         wifi_dev: str, eth_name: str, eth_dev: str,
                         nets: list, vpn_up: list) -> None:
        """The flagship glance: connected / to what / is it safe."""
        # ── what am I connected to ────────────────────────────────────
        ip = ""
        if active_wifi:
            # The in-use scan row can lose its '*' to the band-dedup
            # (first-seen SSID wins) — fall back to the active
            # connection's own SSID in the scan list.
            sig = next((g for a, _s, g, _c in nets if a), None)
            if sig is None:
                sig = next((g for _a, s2, g, _c in nets
                            if s2 == active_wifi), None)
            big, kind = "Connected", "ok"
            what = f"Wi-Fi · {active_wifi}"
            if sig is not None:
                what += f" · signal {sig}%"
            if wifi_dev:
                what += f" · {wifi_dev}"
            ip = self._iface_ip(wifi_dev)
        elif eth_name:
            big, kind = "Connected", "ok"
            what = "Wired · " + eth_name
            if eth_dev:
                what += f" · {eth_dev}"
            ip = self._iface_ip(eth_dev)
        elif not wifi_on:
            big, kind = "Not connected", "warn"
            what = "Wi-Fi is off and no wired link is up"
        else:
            big, kind = "Not connected", "warn"
            what = "Wi-Fi is on but not joined to any network"

        head = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        head.set_halign(Gtk.Align.CENTER)
        head.set_margin_top(12)
        head.set_margin_bottom(12)
        big_l = Gtk.Label(label=big)
        big_l.add_css_class("nyx-page-title")
        what_l = Gtk.Label(label=what)
        what_l.add_css_class("nyx-page-sub")
        for w in (big_l, what_l):
            w.set_halign(Gtk.Align.CENTER)
            head.append(w)
        if ip:
            ip_l = Gtk.Label(label=f"IP address {ip}")
            ip_l.add_css_class("nyx-page-sub")
            ip_l.set_halign(Gtk.Align.CENTER)
            head.append(ip_l)
        hl_row = Adw.PreferencesRow()
        hl_row.set_activatable(False)
        hl_row.set_selectable(False)
        hl_row.set_child(head)
        self._track(self.status_group, hl_row)

        # ── is it safe: VPN + Encrypted DNS, each deep-linking to the
        #    section that owns the control ──────────────────────────────
        if vpn_up:
            vpn_sub = "protected — traffic rides " + ", ".join(vpn_up[:3])
            vpn_pill, vpn_kind = "on", "ok"
        else:
            vpn_sub = "off — traffic leaves this machine directly"
            vpn_pill, vpn_kind = "off", "info"
        vrow = Adw.ActionRow(title="VPN", subtitle=vpn_sub)
        vrow.add_suffix(status_pill(vpn_pill, vpn_kind))
        vbtn = Gtk.Button(label="Open")
        vbtn.set_valign(Gtk.Align.CENTER)
        vbtn.connect("clicked", lambda *_: self._jump_to("vpn"))
        vrow.add_suffix(vbtn)
        self._track(self.status_group, vrow)

        doh = self._doh_summary()
        if doh is None:
            doh_sub = "unknown — encrypted-DNS state could not be read"
            doh_pill, doh_kind = "?", "warn"
        elif doh == "off":
            doh_sub = "off — DNS lookups travel unencrypted"
            doh_pill, doh_kind = "off", "info"
        else:
            doh_sub = f"on — lookups encrypted via {doh}"
            doh_pill, doh_kind = "on", "ok"
        drow = Adw.ActionRow(title="Encrypted DNS", subtitle=doh_sub)
        drow.add_suffix(status_pill(doh_pill, doh_kind))
        dbtn = Gtk.Button(label="Open")
        dbtn.set_valign(Gtk.Align.CENTER)
        dbtn.connect("clicked", lambda *_: self._jump_to("doh"))
        drow.add_suffix(dbtn)
        self._track(self.status_group, drow)

        # Explicit refresh — with the poll gone, this and re-entering
        # the page are the two ways state re-reads (plus every action's
        # own callback, unchanged).
        self._track(self.status_group, action_row(
            "Refresh",
            "Re-read the connection state now",
            "Refresh",
            lambda: self._render()))

    def _known_dialog(self, name: str) -> None:
        """A saved network's card was clicked: offer Connect / Forget.
        List-form nmcli only — NetworkManager allows arbitrary
        characters in connection names (the _toggle_vpn rule)."""
        dlg = Adw.MessageDialog.new(
            self.win, name,
            "Saved network — connect to it, or forget it so this "
            "machine stops joining it automatically.")
        dlg.add_response("cancel", "Cancel")
        dlg.add_response("connect", "Connect")
        dlg.add_response("forget", "Forget")
        dlg.set_response_appearance("forget",
                                    Adw.ResponseAppearance.DESTRUCTIVE)
        dlg.set_default_response("connect")
        dlg.set_close_response("cancel")

        def on_resp(_d, resp):
            if resp == "connect":
                # The saved profile carries its own secrets — bring it
                # up by name; no password prompt needed here.
                sh_async(["nmcli", "connection", "up", name],
                         lambda r: (self.toast(
                             f"connected to {name}" if r[0] == 0
                             else f"connect failed: {(r[2] or 'see log')[:60]}"),
                             self._render()),
                         timeout=20)
            elif resp == "forget":
                sh_async(["nmcli", "connection", "delete", name],
                         lambda r: (self.toast(
                             f"forgot {name}" if r[0] == 0
                             else f"forget failed: {(r[2] or 'see log')[:60]}"),
                             self._render()),
                         timeout=10)
        dlg.connect("response", on_resp)
        dlg.present()

    def _on_radio_toggle(self, row: Adw.SwitchRow, _pspec) -> None:
        on = row.get_active()
        sh_async(f"nmcli radio wifi {'on' if on else 'off'}",
                 lambda r: (self.toast(f"wifi {'on' if on else 'off'}"),
                            self._render()))

    def _on_scan(self, _btn: Gtk.Button) -> None:
        sh_async("nmcli dev wifi rescan",
                 lambda r: (self.toast("scanned"), self._render()),
                 timeout=10)

    def _connect_wifi(self, ssid: str, sec: str) -> None:
        secured = sec.lower() not in ("", "open", "--")
        if not secured:
            # List form — never f-string the SSID into a shell command;
            # an SSID like "; reboot ;" would otherwise execute.
            sh_async(["nmcli", "dev", "wifi", "connect", ssid],
                     lambda r: (self.toast(
                         f"connected to {ssid}" if r[0] == 0
                         else f"connect failed: {r[2][:60]}"),
                         self._render()),
                     timeout=20)
            return
        # Password prompt
        dlg = Adw.MessageDialog.new(self.win, f"Connect to {ssid}",
                                    "Enter the network password.")
        entry = Gtk.PasswordEntry()
        entry.set_show_peek_icon(True)
        entry.set_margin_top(8)
        entry.set_margin_bottom(8)
        entry.set_margin_start(8)
        entry.set_margin_end(8)
        dlg.set_extra_child(entry)
        dlg.add_response("cancel", "Cancel")
        dlg.add_response("connect", "Connect")
        dlg.set_response_appearance("connect",
                                    Adw.ResponseAppearance.SUGGESTED)
        dlg.set_default_response("connect")
        dlg.set_close_response("cancel")

        def on_resp(_d, resp):
            if resp != "connect":
                return
            pw = entry.get_text()
            # S-10: the password goes to nmcli on stdin (--ask), never on the command line,
            # where any local user can read it from /proc/<pid>/cmdline while it runs.
            def _join() -> None:
                try:
                    p = subprocess.run(
                        ["nmcli", "--ask", "dev", "wifi", "connect", ssid] if pw
                        else ["nmcli", "dev", "wifi", "connect", ssid],
                        input=(pw + "\n") if pw else None, text=True,
                        capture_output=True, timeout=20)
                    r = (p.returncode, p.stdout, p.stderr)
                except Exception as e:
                    r = (1, "", str(e))
                GLib.idle_add(lambda: (
                    self.toast(f"connected to {ssid}" if r[0] == 0
                               else f"connect failed: {r[2][:80]}"),
                    self._render(), False)[-1])
            import threading
            threading.Thread(target=_join, daemon=True).start()
        dlg.connect("response", on_resp)
        dlg.present()

    def _toggle_vpn(self, name: str, up: bool) -> None:
        action = "up" if up else "down"
        # List-form: NetworkManager allows arbitrary characters in
        # connection names; shell-quoting would be unsafe.
        sh_async(["nmcli", "connection", action, name],
                 lambda r: (self.toast(f"{name} {action}"
                                       if r[0] == 0
                                       else f"{action} failed"),
                            self._render()))

    def _on_ping(self, _btn: Gtk.Button) -> None:
        sh_async("ping -c 3 -W 2 1.1.1.1",
                 lambda r: self.toast(
                     "internet reachable" if r[0] == 0
                     else "ping failed — no internet"),
                 timeout=10)

    # ── Hotspot helpers ───────────────────────────────────────────────
    HOTSPOT_CONN = "Hotspot"

    def _wifi_device(self) -> str:
        rc, dev_out, err = sh("nmcli -t -f DEVICE,TYPE device")
        if rc != 0:
            log.warning("nmcli device enum rc=%d err=%r", rc, err)
            self.toast(f"hotspot device probe failed: "
                       f"{(err or 'see log')[:60]}")
            return ""
        for ln in dev_out.splitlines():
            p = nmcli_terse_fields(ln)   # WIP-649 escape-aware
            if len(p) >= 2 and p[1] == "wifi":
                return p[0]
        return ""

    def _hotspot_active(self, dev: str) -> bool:
        rc, out, err = sh(["nmcli", "-t", "-f",
                           "NAME,DEVICE,TYPE",
                           "connection", "show", "--active"])
        if rc != 0:
            log.warning("nmcli connection show --active rc=%d err=%r",
                        rc, err)
            self.toast(f"hotspot state probe failed: "
                       f"{(err or 'see log')[:60]}")
            return False
        for ln in out.splitlines():
            p = nmcli_terse_fields(ln)   # WIP-649 escape-aware
            if len(p) >= 3 and p[1] == dev and p[2] in (
                    "802-11-wireless", "wifi"):
                rc2, mout, _ = sh(["nmcli", "-t", "-f",
                                   "802-11-wireless.mode",
                                   "connection", "show", p[0]])
                if rc2 == 0 and "ap" in mout.lower():
                    return True
        return False

    def _hotspot_creds(self) -> Tuple[str, str]:
        rc, out, err = sh([
            "nmcli", "-s", "-t", "-f",
            "802-11-wireless.ssid,802-11-wireless-security.psk",
            "connection", "show", self.HOTSPOT_CONN])
        ssid, pwd = "", ""
        if rc != 0:
            # Connection may simply not exist yet — that's an expected
            # cold-start state, not a hard failure. Only log; don't
            # toast (would spam on every render before first hotspot).
            log.info("nmcli show %s rc=%d err=%r (likely "
                     "first-run, no Hotspot connection yet)",
                     self.HOTSPOT_CONN, rc, err)
            return ssid, pwd
        for ln in out.splitlines():
            # WIP-649 escape-aware: an SSID (or PSK) may legally
            # contain ':' and nmcli escapes it in terse output.
            p = nmcli_terse_fields(ln)
            if len(p) >= 2 and p[0] == "802-11-wireless.ssid":
                ssid = p[1]
            elif len(p) >= 2 and p[0] == "802-11-wireless-security.psk":
                pwd = p[1]
        return ssid, pwd

    def _render_hotspot(self) -> None:
        if not have("nmcli"):
            return
        dev = self._wifi_device()
        if not dev:
            row = Adw.ActionRow(
                title="No Wi-Fi adapter for hotspot",
                subtitle="Plug in a USB Wi-Fi adapter to share Internet "
                         "from Ethernet over Wi-Fi.")
            self._track(self.hotspot_group, row)
            return

        active = self._hotspot_active(dev)
        sw = Adw.SwitchRow(
            title=f"Mobile hotspot on {dev}",
            subtitle="Generates a random SSID + WPA2 password the first "
                     "time it's enabled (saved by NetworkManager).")
        sw.set_active(bool(active))
        sw.connect("notify::active",
                   lambda r, _p, d=dev: self._on_hotspot_toggle(r, d))
        self._track(self.hotspot_group, sw)

        if not active:
            return

        self.add_pill(status_pill("hotspot on", "ok"))
        ssid, pwd = self._hotspot_creds()
        if ssid:
            self._track(self.hotspot_group,
                        Adw.ActionRow(title="SSID", subtitle=ssid))
        if pwd:
            pwd_row = Adw.ActionRow(title="Password", subtitle=pwd)
            cpy = Gtk.Button(label="Copy")
            cpy.set_valign(Gtk.Align.CENTER)
            cpy.connect("clicked",
                        lambda _b, t=pwd: self._copy_hotspot_pw(t))
            pwd_row.add_suffix(cpy)
            self._track(self.hotspot_group, pwd_row)

        rc, sta, _ = sh(["iw", "dev", dev, "station", "dump"],
                        timeout=2)
        n = sta.count("Station ") if rc == 0 else 0
        self._track(self.hotspot_group, Adw.ActionRow(
            title="Connected clients",
            subtitle=f"{n} connected"))

    def _on_hotspot_toggle(self,
                           row: Adw.SwitchRow,
                           dev: str) -> None:
        on = row.get_active()
        if on:
            ssid_existing, pwd_existing = self._hotspot_creds()
            ssid = ssid_existing or f"NYXUS-{secrets.token_hex(2).upper()}"
            pwd = pwd_existing or secrets.token_urlsafe(10)
            # S-10: nmcli has no stdin form for `hotspot`, so start it with a
            # generated password and set the chosen one through the nmcli
            # editor on stdin: the password is never in any argv.
            script = (
                'IFS= read -r p || p=""; nm=$2; '
                'nmcli -w 30 device wifi hotspot ifname "$1" con-name "$2" ssid "$3" || exit $?; '
                '[ -n "$p" ] || exit 0; '
                'printf "set wifi-sec.psk %s\\nsave persistent\\nquit\\n" "$p" | '
                'nmcli connection edit id "$nm" >/dev/null || '
                '{ echo "could not set the hotspot password" >&2; exit 1; }; '
                'exec nmcli -w 30 connection up id "$nm"')

            def _start() -> None:
                try:
                    p = subprocess.run(
                        ["sh", "-c", script, "sh", dev, self.HOTSPOT_CONN, ssid],
                        input=pwd + "\n", text=True,
                        capture_output=True, timeout=60)
                    r = (p.returncode, p.stdout, p.stderr)
                except Exception as e:
                    r = (1, "", str(e))
                GLib.idle_add(lambda: (
                    self.toast(f"hotspot up · {ssid}" if r[0] == 0
                               else f"hotspot failed: {(r[2] or 'see log')[:80]}"),
                    self._render(), False)[-1])
            import threading
            threading.Thread(target=_start, daemon=True).start()
        else:
            sh_async(
                ["nmcli", "connection", "down", self.HOTSPOT_CONN],
                lambda r: (self.toast(
                    "hotspot stopped" if r[0] == 0
                    else f"stop failed: "
                         f"{(r[2] or 'see log')[:60]}"),
                    self._render()),
                timeout=10)

    def _copy_hotspot_pw(self, pw: str) -> None:
        if have("wl-copy"):
            try:
                proc = subprocess.Popen(
                    ["wl-copy"], stdin=subprocess.PIPE,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL)
                proc.communicate(pw.encode("utf-8"), timeout=2)
                self.toast("password copied")
            except (OSError, subprocess.SubprocessError) as e:
                log.warning("wl-copy hotspot pw: %s", e)
                self.toast(f"copy failed: {e}")
        else:
            self.toast("wl-copy not installed — can't copy")

    # ── DoH / Encrypted DNS (Tier 2 #13) ──────────────────────────────
    DOH_DROPIN = Path("/etc/systemd/resolved.conf.d/nyxus-doh.conf")
    DOH_PRESETS = (
        ("off",        "Off — system default", "", ""),
        ("cloudflare", "Cloudflare (1.1.1.1)",
         "1.1.1.1#cloudflare-dns.com 1.0.0.1#cloudflare-dns.com",
         "2606:4700:4700::1111#cloudflare-dns.com"),
        ("quad9",      "Quad9 (9.9.9.9 — malware-blocking)",
         "9.9.9.9#dns.quad9.net 149.112.112.112#dns.quad9.net",
         "2620:fe::fe#dns.quad9.net"),
        ("google",     "Google (8.8.8.8)",
         "8.8.8.8#dns.google 8.8.4.4#dns.google",
         "2001:4860:4860::8888#dns.google"),
    )

    def _doh_current(self) -> Optional[str]:
        """Return preset key currently written into the drop-in.

        Returns 'off' if the file is genuinely absent (FileNotFoundError),
        a real preset key if matched, or None if the file exists but
        couldn't be read — that distinction lets the renderer show a
        degraded-state row instead of falsely reporting 'Off'.
        """
        try:
            txt = self.DOH_DROPIN.read_text(encoding="utf-8")
        except FileNotFoundError:
            return "off"
        except OSError as e:
            log.warning("read %s: %s", self.DOH_DROPIN, e)
            return None
        for key, _label, v4, _v6 in self.DOH_PRESETS:
            if key == "off" or not v4:
                continue
            first_ip = v4.split()[0].split("#")[0]
            if first_ip in txt:
                return key
        return "off"

    def _render_doh(self) -> None:
        if not have("resolvectl"):
            row = Adw.ActionRow(
                title="systemd-resolved not installed",
                subtitle="Install systemd-resolved to enable encrypted "
                         "DNS over TLS.")
            self._track(self.doh_group, row)
            return
        rc, rout, _ = sh(["resolvectl", "status"], timeout=2)
        dot_state = "unknown"
        if rc == 0:
            for ln in rout.splitlines():
                s = ln.strip()
                if s.startswith("DNSOverTLS setting:"):
                    dot_state = s.split(":", 1)[1].strip() or "no"
                    break
            else:
                dot_state = "no"
        cur = self._doh_current()
        if cur is None:
            row = Adw.ActionRow(
                title="Encrypted DNS state unavailable",
                subtitle=f"Could not read {self.DOH_DROPIN} — see "
                         "~/.cache/nyxus/settings.log")
            self._track(self.doh_group, row)
            return
        keys = [p[0] for p in self.DOH_PRESETS]
        labels = [p[1] for p in self.DOH_PRESETS]
        combo = Adw.ComboRow(
            title="Encrypted DNS provider",
            subtitle=f"DNSOverTLS={dot_state}  ·  drop-in: "
                     f"{self.DOH_DROPIN.name}")
        model = Gtk.StringList()
        for lab in labels:
            model.append(lab)
        combo.set_model(model)
        try:
            combo.set_selected(keys.index(cur))
        except ValueError:
            combo.set_selected(0)
        # Disable while an apply is in flight so we cannot enqueue a
        # second pkexec write before the first completes.
        combo.set_sensitive(not self._doh_lock)
        combo.connect("notify::selected", self._on_doh_picked)
        self._track(self.doh_group, combo)
        if dot_state in ("yes", "opportunistic"):
            self.add_pill(status_pill("doh on", "ok"))

    def _on_doh_picked(self, combo: Adw.ComboRow, _pspec) -> None:
        # Hard lock: even if a stale signal slips through after the
        # widget is desensitised, refuse to enqueue a second writer.
        if self._doh_lock:
            return
        idx = int(combo.get_selected())
        if idx < 0 or idx >= len(self.DOH_PRESETS):
            return
        key, label, v4, v6 = self.DOH_PRESETS[idx]
        if key == "off":
            cmd = ["pkexec", "sh", "-c",
                   f"rm -f {shlex.quote(str(self.DOH_DROPIN))} && "
                   "systemctl restart systemd-resolved"]
        else:
            body = (
                "# Written by nyxus_settings — Encrypted DNS preset: "
                f"{key}\n"
                "[Resolve]\n"
                f"DNS={v4}\n"
                f"FallbackDNS={v6}\n"
                "DNSOverTLS=yes\n"
                "DNSSEC=allow-downgrade\n"
                "Cache=yes\n")
            cmd = ["pkexec", "sh", "-c",
                   f"mkdir -p {shlex.quote(str(self.DOH_DROPIN.parent))} && "
                   f"printf %s {shlex.quote(body)} > "
                   f"{shlex.quote(str(self.DOH_DROPIN))} && "
                   "systemctl restart systemd-resolved"]
        self._doh_lock = True

        def done(r):
            self._doh_lock = False
            if r[0] == 0:
                self.toast(f"DNS · {label}")
            else:
                self.toast(f"DoH apply failed: {(r[2] or 'see log')[:80]}")
                log.warning("DoH apply rc=%d err=%s", r[0], r[2])
            self._render()
        sh_async(cmd, done, timeout=12)

    # ── System proxy (Tier 2 #12) ─────────────────────────────────────
    PROXY_MODES = ("none", "manual", "auto")
    PROXY_MODE_LABELS = ("Off", "Manual host:port", "Automatic (PAC URL)")
    PROXY_PROTOS = ("http", "https", "ftp", "socks")

    def _gset_get(self, schema: str, key: str) -> Optional[str]:
        """Return the gsettings string value, or None on read failure.

        Empty-string is a legitimate value (e.g. cleared host); failure
        must be distinguishable so the renderer can show an honest
        degraded-state row instead of pretending the value is empty.
        """
        rc, out, err = sh(["gsettings", "get", schema, key], timeout=2)
        if rc != 0:
            log.warning("gsettings get %s %s rc=%d err=%r",
                        schema, key, rc, err)
            return None
        return out.strip().strip("'").strip('"')

    def _proxy_mode(self) -> Optional[str]:
        m = self._gset_get("org.gnome.system.proxy", "mode")
        if m is None:
            return None
        return m if m in self.PROXY_MODES else "none"

    def _proxy_field(self, proto: str) -> Tuple[str, int]:
        host = self._gset_get(f"org.gnome.system.proxy.{proto}", "host")
        port_raw = self._gset_get(
            f"org.gnome.system.proxy.{proto}", "port")
        # Treat read failures as empty for individual field rendering;
        # the mode-level read already gates whether we even render
        # these rows, so a per-field failure here is non-fatal.
        if host is None:
            host = ""
        try:
            port = int(port_raw or "0")
        except (ValueError, TypeError):
            port = 0
        return host, port

    def _render_proxy(self) -> None:
        if not have("gsettings"):
            row = Adw.ActionRow(
                title="gsettings not installed",
                subtitle="Install glib2 / dconf to manage the system "
                         "proxy.")
            self._track(self.proxy_group, row)
            return
        mode = self._proxy_mode()
        if mode is None:
            row = Adw.ActionRow(
                title="Proxy state unavailable",
                subtitle="Could not read org.gnome.system.proxy — see "
                         "~/.cache/nyxus/settings.log")
            self._track(self.proxy_group, row)
            return
        combo = Adw.ComboRow(
            title="Proxy mode",
            subtitle="Off · Manual host/port · Automatic PAC URL")
        model = Gtk.StringList()
        for lab in self.PROXY_MODE_LABELS:
            model.append(lab)
        combo.set_model(model)
        try:
            combo.set_selected(self.PROXY_MODES.index(mode))
        except ValueError:
            combo.set_selected(0)
        # Same belt-and-braces approach as DoH: desensitise the widget
        # while an apply is in flight, then refuse stale signals in the
        # handler itself (see _on_proxy_mode).
        combo.set_sensitive(not self._proxy_mode_lock)
        combo.connect("notify::selected", self._on_proxy_mode)
        self._track(self.proxy_group, combo)

        if mode == "manual":
            for proto in self.PROXY_PROTOS:
                host, port = self._proxy_field(proto)
                ent = Adw.EntryRow(title=proto.upper())
                ent.set_text(f"{host}:{port}" if host else "")
                btn = Gtk.Button(label="Apply")
                btn.set_valign(Gtk.Align.CENTER)
                btn.connect(
                    "clicked",
                    lambda _b, p=proto, e=ent:
                        self._apply_proxy_field(p, e))
                ent.add_suffix(btn)
                self._track(self.proxy_group, ent)
            self.add_pill(status_pill("proxy manual", "ok"))
        elif mode == "auto":
            url = self._gset_get("org.gnome.system.proxy",
                                 "autoconfig-url") or ""
            ent = Adw.EntryRow(title="PAC URL")
            ent.set_text(url)
            btn = Gtk.Button(label="Apply")
            btn.set_valign(Gtk.Align.CENTER)
            btn.connect("clicked",
                        lambda _b, e=ent: self._apply_proxy_pac(e))
            ent.add_suffix(btn)
            self._track(self.proxy_group, ent)
            self.add_pill(status_pill("proxy auto", "ok"))

    def _on_proxy_mode(self, combo: Adw.ComboRow, _pspec) -> None:
        # Hard lock first — drop any stale signal that may have slipped
        # through before the widget was desensitised on the next render.
        if self._proxy_mode_lock:
            return
        idx = int(combo.get_selected())
        if idx < 0 or idx >= len(self.PROXY_MODES):
            return
        mode = self.PROXY_MODES[idx]
        self._proxy_mode_lock = True
        combo.set_sensitive(False)

        def done(r):
            self._proxy_mode_lock = False
            if r[0] == 0:
                self.toast(f"proxy · {self.PROXY_MODE_LABELS[idx]}")
            else:
                self.toast(f"proxy mode failed: "
                           f"{(r[2] or 'see log')[:60]}")
                log.warning("gsettings set proxy mode rc=%d err=%s",
                            r[0], r[2])
            self._render()
        sh_async(
            ["gsettings", "set", "org.gnome.system.proxy", "mode", mode],
            done, timeout=4)

    def _apply_proxy_field(self, proto: str,
                           entry: Adw.EntryRow) -> None:
        text = entry.get_text().strip()
        host, port = "", 0
        if text:
            if ":" not in text:
                self.toast(f"{proto.upper()}: use host:port "
                           "(e.g. proxy.local:8080)")
                return
            h, _, p = text.rpartition(":")
            host = h.strip()
            try:
                port = int(p.strip())
            except ValueError:
                self.toast(f"{proto.upper()}: port must be a number")
                return
            if not (1 <= port <= 65535):
                self.toast(f"{proto.upper()}: port out of range "
                           "(1–65535)")
                return
        schema = f"org.gnome.system.proxy.{proto}"

        def step2(r1):
            if r1[0] != 0:
                self.toast(f"{proto.upper()} host failed: "
                           f"{(r1[2] or 'see log')[:60]}")
                log.warning("gsettings set %s host rc=%d err=%s",
                            schema, r1[0], r1[2])
                return

            def done(r2):
                if r2[0] == 0:
                    self.toast(f"{proto.upper()} → {host}:{port}"
                               if host
                               else f"{proto.upper()} cleared")
                else:
                    self.toast(f"{proto.upper()} port failed: "
                               f"{(r2[2] or 'see log')[:60]}")
                    log.warning("gsettings set %s port rc=%d err=%s",
                                schema, r2[0], r2[2])
                self._render()
            sh_async(["gsettings", "set", schema, "port", str(port)],
                     done, timeout=4)
        sh_async(["gsettings", "set", schema, "host", host],
                 step2, timeout=4)

    def _apply_proxy_pac(self, entry: Adw.EntryRow) -> None:
        url = entry.get_text().strip()

        def done(r):
            if r[0] == 0:
                self.toast(f"PAC → {url}" if url else "PAC cleared")
            else:
                self.toast(f"PAC apply failed: "
                           f"{(r[2] or 'see log')[:60]}")
                log.warning("gsettings set autoconfig-url rc=%d err=%s",
                            r[0], r[2])
            self._render()
        sh_async(["gsettings", "set", "org.gnome.system.proxy",
                  "autoconfig-url", url], done, timeout=4)

    # ── Firewall surface (Tier 2 #14) ─────────────────────────────────
    def _render_firewall(self) -> None:
        if not have("ufw"):
            row = Adw.ActionRow(
                title="ufw not installed",
                subtitle="Install ufw, or use the full firewall stack "
                         "in the Security Center.")
            btn = Gtk.Button(label="Open Security Center")
            btn.set_valign(Gtk.Align.CENTER)
            btn.connect(
                "clicked",
                lambda *_: fire_and_forget("nyxus-security"))
            row.add_suffix(btn)
            self._track(self.fw_group, row)
            return

        # ufw status normally needs root; if our user can read it
        # passwordless via polkit/sudoers we'll see it, otherwise
        # rc!=0 and we degrade to a safe summary.
        rc, sout, err = sh(["ufw", "status", "verbose"], timeout=3)
        if rc == 0:
            active = "Status: active" in sout
            deny_in = "deny (incoming" in sout
            sw = Adw.SwitchRow(
                title="UFW firewall",
                subtitle=("active · deny inbound"
                          if (active and deny_in)
                          else "active · permissive"
                          if active
                          else "inactive"))
            sw.set_active(active)
            sw.connect("notify::active", self._on_fw_toggle)
            self._track(self.fw_group, sw)

            if active:
                n_rules = sum(
                    1 for ln in sout.splitlines()
                    if (" ALLOW " in ln or " DENY " in ln
                        or " REJECT " in ln or " LIMIT " in ln))
                self._track(self.fw_group, Adw.ActionRow(
                    title="Active rules",
                    subtitle=f"{n_rules} rule(s) — open Security "
                             "Center to edit"))
            self.add_pill(status_pill(
                "fw on" if active else "fw off",
                "ok" if active else "warn"))
        else:
            # Read denied — surface honestly instead of pretending.
            log.info("ufw status rc=%d err=%r (likely needs polkit)",
                     rc, err)
            row = Adw.ActionRow(
                title="UFW status unavailable",
                subtitle="Toggle requires admin authentication; open "
                         "Security Center for the full firewall view.")
            self._track(self.fw_group, row)

        # Always offer the deep link.
        link = Adw.ActionRow(
            title="Open Security Center",
            subtitle="Edit rules, profiles, and view live blocks")
        btn = Gtk.Button(label="Open")
        btn.set_valign(Gtk.Align.CENTER)
        btn.connect("clicked",
                    lambda *_: fire_and_forget("nyxus-security"))
        link.add_suffix(btn)
        self._track(self.fw_group, link)

    def _on_fw_toggle(self, row: Adw.SwitchRow, _pspec) -> None:
        on = row.get_active()
        cmd = ["pkexec", "ufw", "enable" if on else "disable"]

        def done(r):
            if r[0] == 0:
                self.toast(f"firewall {'enabled' if on else 'disabled'}")
            else:
                self.toast(f"firewall toggle failed: "
                           f"{(r[2] or 'see log')[:60]}")
                log.warning("ufw toggle rc=%d err=%s", r[0], r[2])
            self._render()
        sh_async(cmd, done, timeout=10)


# ──────────────────────────────────────────────────────────────────────
# Tier-1: BLUETOOTH
# ──────────────────────────────────────────────────────────────────────
class BluetoothPage(SectionPage):
    KEY = "bluetooth"

    # [] on purpose (WIP-136): with the None default this page showed the
    # first eight nyxus keybinds — none of them Bluetooth's — under a blurb
    # about editing hyprland.conf that belongs on the Keyboard page. There
    # are no Bluetooth keybinds in the shipped config (the only candidate
    # is a commented-out eww bind), so this is a pure status page and the
    # footer's fallback row correctly points at Keyboard instead.
    STANDARD_KEYBIND_TOKENS: List[str] = []

    def build(self) -> None:
        if not have("bluetoothctl"):
            grp = _KIT.KitGroup(title="bluetoothctl not installed")
            grp.add(Adw.ActionRow(
                title="Bluetooth tools missing",
                subtitle="Install bluez and bluez-utils to manage Bluetooth."))
            self.add_group(grp)
            self.add_pill(status_pill("bluez missing", "danger"))
            return

        self.power_group = _KIT.KitGroup(title="Adapter")
        self.add_group(self.power_group)

        self.dev_group = _KIT.KitGroup(
            title="Devices",
            note="Paired and discovered devices")
        self.add_group(self.dev_group)

        self._render()
        self.schedule_refresh(6000, self._tick)

    def _tick(self) -> bool:
        self._render()
        return True

    def _track(self, grp: Adw.PreferencesGroup, row: Gtk.Widget) -> None:
        grp.add(row)
        if not hasattr(grp, "_rows"):
            grp._rows = []  # type: ignore[attr-defined]
        grp._rows.append(row)  # type: ignore[attr-defined]

    def _clear(self, grp: Adw.PreferencesGroup) -> None:
        for row in getattr(grp, "_rows", []):
            grp.remove(row)
        grp._rows = []  # type: ignore[attr-defined]

    def _render(self) -> None:
        for g in (self.power_group, self.dev_group):
            self._clear(g)
        self.clear_pills()

        # Service status
        _, svc, _ = sh("systemctl is-active bluetooth.service")
        svc_active = svc.strip() == "active"

        # Powered state
        _, show, _ = sh("bluetoothctl show")
        powered = "Powered: yes" in show

        if not svc_active:
            self.add_pill(status_pill("service off", "warn"))
        elif powered:
            self.add_pill(status_pill("on", "ok"))
        else:
            self.add_pill(status_pill("off", "warn"))

        if not svc_active:
            row = Adw.ActionRow(title="bluetooth.service is not running",
                                subtitle="Start it to scan for devices")
            btn = Gtk.Button(label="Start service")
            btn.add_css_class("nyx-primary")
            btn.set_valign(Gtk.Align.CENTER)
            btn.connect("clicked", lambda _b: sh_async(
                "pkexec systemctl start bluetooth",
                lambda r: (self.toast(
                    "bluetooth started" if r[0] == 0
                    else "auth required or failed"),
                    self._render())))
            row.add_suffix(btn)
            self._track(self.power_group, row)
            return

        # Power toggle
        pwr_row = Adw.SwitchRow(title="Power",
                                subtitle="Bluetooth adapter on/off")
        pwr_row.set_active(powered)
        pwr_row.connect("notify::active", self._on_power)
        self._track(self.power_group, pwr_row)

        # Discoverable + scan
        discoverable = "Discoverable: yes" in show
        disc_row = Adw.SwitchRow(title="Discoverable",
                                 subtitle="Allow other devices to find this computer")
        disc_row.set_active(discoverable)
        disc_row.set_sensitive(powered)
        disc_row.connect("notify::active", self._on_discoverable)
        self._track(self.power_group, disc_row)

        scan_row = Adw.ActionRow(title="Scan for new devices",
                                 subtitle="Runs bluetoothctl scan for 10 seconds")
        scan_btn = Gtk.Button(label="Scan")
        scan_btn.set_valign(Gtk.Align.CENTER)
        scan_btn.set_sensitive(powered)
        scan_btn.connect("clicked", self._on_scan)
        scan_row.add_suffix(scan_btn)
        self._track(self.power_group, scan_row)

        if not powered:
            row = Adw.ActionRow(title="Adapter is off",
                                subtitle="Turn power on to see devices.")
            self._track(self.dev_group, row)
            return

        # Devices: paired first, then discovered
        _, paired_out, _ = sh("bluetoothctl devices Paired")
        _, all_out,    _ = sh("bluetoothctl devices")
        paired_macs = {ln.split()[1] for ln in paired_out.splitlines()
                       if ln.startswith("Device ") and len(ln.split()) >= 3}
        seen = set()
        devices: List[Tuple[str, str, bool, bool]] = []  # mac, name, paired, connected
        for ln in (paired_out.splitlines() + all_out.splitlines()):
            parts = ln.split(maxsplit=2)
            if len(parts) < 3 or parts[0] != "Device":
                continue
            mac, name = parts[1], parts[2]
            if mac in seen:
                continue
            seen.add(mac)
            paired = mac in paired_macs
            _, info, _ = sh(f"bluetoothctl info {mac}", timeout=2)
            connected = "Connected: yes" in info
            devices.append((mac, name, paired, connected))

        if not devices:
            # §9 empty state
            row = Adw.ActionRow(title="No devices found",
                                subtitle="Press Scan, then put your device in pairing mode.")
            self._track(self.dev_group, row)
            return

        for mac, name, paired, connected in devices[:12]:
            sub_bits = []
            if paired:    sub_bits.append("paired")
            if connected: sub_bits.append("connected")
            sub_bits.append(mac)
            row = Adw.ActionRow(title=name, subtitle=" · ".join(sub_bits))
            if connected:
                row.add_suffix(status_pill("active", "ok"))

            actions = Gtk.Box(spacing=6)
            actions.set_valign(Gtk.Align.CENTER)
            if connected:
                btn = Gtk.Button(label="Disconnect")
                btn.add_css_class("destructive-action")
                btn.connect("clicked",
                            lambda _b, m=mac: self._do(
                                ["bluetoothctl", "disconnect", m],
                                "disconnected"))
                actions.append(btn)
            elif paired:
                btn = Gtk.Button(label="Connect")
                btn.add_css_class("nyx-primary")
                btn.connect("clicked",
                            lambda _b, m=mac: self._do(
                                ["bluetoothctl", "connect", m],
                                "connecting"))
                actions.append(btn)
            else:
                btn = Gtk.Button(label="Pair")
                btn.add_css_class("nyx-primary")
                btn.connect("clicked",
                            lambda _b, m=mac: self._do_pair(m))
                actions.append(btn)

            if paired:
                rmv = Gtk.Button(label="Forget")
                rmv.connect("clicked",
                            lambda _b, m=mac: self._do(
                                ["bluetoothctl", "remove", m],
                                "forgotten"))
                actions.append(rmv)

            row.add_suffix(actions)
            self._track(self.dev_group, row)

    def _do(self, cmd, label: str) -> None:
        # Accept either a list or string; list-form preferred for safety
        # against MAC addresses or device names with shell metacharacters.
        sh_async(cmd, lambda r: (self.toast(
            f"{label}: ok" if r[0] == 0 else f"{label}: failed"),
            self._render()), timeout=12)

    def _do_pair(self, mac: str) -> None:
        # Pair, then on success trust. Two list-form calls beats
        # `pair && trust` in a shell string.
        sh_async(["bluetoothctl", "pair", mac],
                 lambda r: (sh_async(["bluetoothctl", "trust", mac], None,
                                     timeout=5)
                            if r[0] == 0 else None,
                            self.toast("paired" if r[0] == 0
                                       else "pair failed"),
                            self._render()),
                 timeout=20)

    def _on_power(self, row: Adw.SwitchRow, _pspec) -> None:
        on = row.get_active()
        self._do(["bluetoothctl", "power", "on" if on else "off"],
                 f"power {'on' if on else 'off'}")

    def _on_discoverable(self, row: Adw.SwitchRow, _pspec) -> None:
        on = row.get_active()
        self._do(["bluetoothctl", "discoverable",
                  "on" if on else "off"],
                 "discoverable")

    def _on_scan(self, _btn: Gtk.Button) -> None:
        # Scan in background for 10 s, then re-render.
        sh_async(["bluetoothctl", "--timeout", "10", "scan", "on"],
                 lambda r: (self.toast("scan complete"), self._render()),
                 timeout=15)
        self.toast("scanning…")


# ──────────────────────────────────────────────────────────────────────
# PRINTERS & SCANNERS — CUPS (this banner said ABOUT pre-split; the
# Printers/Cameras/Controllers pages were inserted under it later and
# the label was corrected in the WIP-651 move)
# ──────────────────────────────────────────────────────────────────────
class PrintersPage(SectionPage):
    """Printers & Scanners — CUPS-backed queue manager.

    Reads via lpstat / lpinfo, writes via lpadmin + cupsenable/cupsdisable
    behind pkexec. Service status pill mirrors cups.service.
    """
    KEY = "printers"

    def build(self) -> None:
        if not have("lpstat"):
            grp = _KIT.KitGroup(title="CUPS not installed")
            grp.add(empty_row(
                "Printing tools missing",
                "Install cups + cups-pk-helper to manage printers."))
            self.add_group(grp)
            self.add_pill(status_pill("cups missing", "danger"))
            return

        self.svc_grp = _KIT.KitGroup(title="Print service")
        self.add_group(self.svc_grp)

        self.dev_grp = _KIT.KitGroup(
            title="Printers",
            note="Configured CUPS print queues")
        self.add_group(self.dev_grp)

        tools = _KIT.KitGroup(title="Tools")
        self.add_group(tools)
        if have("system-config-printer"):
            tools.add(action_row(
                "Add a printer",
                "Open the system printer configuration dialog",
                "Open",
                lambda: subprocess.Popen(["system-config-printer"])))
        tools.add(action_row(
            "Open CUPS web admin",
            "http://localhost:631 (browser)",
            "Open",
            lambda: subprocess.Popen(["xdg-open",
                                      "http://localhost:631"])))

        self._render()
        self.schedule_refresh(8000, self._tick)

    def _tick(self) -> bool:
        self._render()
        return True

    def _track(self, grp: Adw.PreferencesGroup, row: Gtk.Widget) -> None:
        grp.add(row)
        if not hasattr(grp, "_rows"):
            grp._rows = []  # type: ignore[attr-defined]
        grp._rows.append(row)  # type: ignore[attr-defined]

    def _clear(self, grp: Adw.PreferencesGroup) -> None:
        for row in getattr(grp, "_rows", []):
            grp.remove(row)
        grp._rows = []  # type: ignore[attr-defined]

    def _render(self) -> None:
        for g in (self.svc_grp, self.dev_grp):
            self._clear(g)
        self.clear_pills()

        _, svc, _ = sh("systemctl is-active cups.service")
        active = svc.strip() == "active"

        if active:
            self.add_pill(status_pill("on", "ok"))
        else:
            self.add_pill(status_pill("service off", "warn"))

        svc_row = Adw.ActionRow(
            title="cups.service",
            subtitle="active" if active
            else "inactive — print queue offline")
        verb = "stop" if active else "start"
        btn = Gtk.Button(label="Stop" if active else "Start")
        if not active:
            btn.add_css_class("nyx-primary")
        btn.set_valign(Gtk.Align.CENTER)
        btn.connect("clicked", lambda _b: sh_async(
            f"pkexec systemctl {verb} cups.service",
            lambda r: (self.toast(
                f"cups {verb}ed" if r[0] == 0
                else "auth required or failed"),
                self._render())))
        svc_row.add_suffix(btn)
        self._track(self.svc_grp, svc_row)

        if not active:
            row = empty_row(
                "No queues available",
                "Start cups.service to manage printers.")
            self._track(self.dev_grp, row)
            return

        # Default printer
        _, def_out, _ = sh("lpstat -d")
        default = ""
        if ":" in def_out:
            tail = def_out.split(":", 1)[1].strip()
            if not tail.lower().startswith("no system"):
                default = tail

        # Queue list
        _, plist, _ = sh("lpstat -p")
        if not plist.strip():
            row = empty_row(
                "No printers configured",
                "Click 'Add a printer' to set one up.")
            self._track(self.dev_grp, row)
            return

        for line in plist.splitlines():
            if not line.startswith("printer "):
                continue
            parts = line.split()
            if len(parts) < 2:
                continue
            name = parts[1]
            if "is idle" in line:
                state = "idle"
            elif "now printing" in line:
                state = "printing"
            elif "disabled" in line:
                state = "stopped"
            else:
                state = "?"
            is_default = (name == default)
            sub_bits = [state]
            if is_default:
                sub_bits.append("default")
            row = Adw.ActionRow(title=name,
                                subtitle=" · ".join(sub_bits))

            if not is_default:
                d = Gtk.Button(label="Set default")
                d.set_valign(Gtk.Align.CENTER)
                d.connect("clicked", lambda _b, n=name: sh_async(
                    f"pkexec lpadmin -d {shlex.quote(n)}",
                    lambda r, nm=n: (self.toast(
                        f"default → {nm}" if r[0] == 0
                        else "auth required or failed"),
                        self._render())))
                row.add_suffix(d)

            t = Gtk.Button(label="Test")
            t.set_valign(Gtk.Align.CENTER)
            t.connect("clicked", lambda _b, n=name: sh_async(
                f"lp -d {shlex.quote(n)} "
                f"/usr/share/cups/data/testprint",
                lambda r: self.toast(
                    "test page sent" if r[0] == 0
                    else "send failed — check queue")))
            row.add_suffix(t)

            paused = (state == "stopped")
            cmd = "cupsenable" if paused else "cupsdisable"
            p = Gtk.Button(label="Resume" if paused else "Pause")
            p.set_valign(Gtk.Align.CENTER)
            p.connect("clicked", lambda _b, n=name, c=cmd: sh_async(
                f"pkexec {c} {shlex.quote(n)}",
                lambda r, nm=n, was_paused=paused: (self.toast(
                    f"{nm} {'resumed' if was_paused else 'paused'}"
                    if r[0] == 0 else "auth required or failed"),
                    self._render())))
            row.add_suffix(p)

            x = Gtk.Button(label="Remove")
            x.add_css_class("destructive-action")
            x.set_valign(Gtk.Align.CENTER)
            x.connect("clicked", lambda _b, n=name: sh_async(
                f"pkexec lpadmin -x {shlex.quote(n)}",
                lambda r, nm=n: (self.toast(
                    f"removed {nm}" if r[0] == 0
                    else "auth required or failed"),
                    self._render())))
            row.add_suffix(x)

            self._track(self.dev_grp, row)


class CamerasMicsPage(SectionPage):
    """Camera & Microphone — enumerates capture devices and offers
    real, non-mock test launchers (cheese, pavucontrol level meter,
    pw-cli mic check). Reads /dev/video*, v4l2-ctl, pactl/pw-cli.
    No persistence required — purely a discovery + test surface."""
    KEY = "cameras_mics"

    def build(self) -> None:
        self.cam_grp = _KIT.KitGroup(
            title="Cameras",
            note="Video capture devices reported by the kernel "
                        "(/dev/video*) — names from v4l2-ctl when present")
        self.add_group(self.cam_grp)

        self.mic_grp = _KIT.KitGroup(
            title="Microphones",
            note="Audio sources reported by PipeWire / PulseAudio")
        self.add_group(self.mic_grp)

        priv = _KIT.KitGroup(
            title="Privacy",
            note="Quick mute / unmute for capture devices. "
                        "Per-app Flatpak camera/mic policy lives under "
                        "App Permissions.")
        self.add_group(priv)
        if have("pactl"):
            priv.add(action_row(
                "Mute all microphones",
                "pactl set-source-mute @DEFAULT_SOURCE@ 1",
                "Mute",
                lambda: sh_async(
                    ["pactl", "set-source-mute", "@DEFAULT_SOURCE@", "1"],
                    lambda r: self.toast(
                        "mics muted" if r[0] == 0 else "mute failed"),
                    timeout=4),
                css="nyx-pill-warn"))
            priv.add(action_row(
                "Unmute default microphone",
                "pactl set-source-mute @DEFAULT_SOURCE@ 0",
                "Unmute",
                lambda: sh_async(
                    ["pactl", "set-source-mute", "@DEFAULT_SOURCE@", "0"],
                    lambda r: self.toast(
                        "mic unmuted" if r[0] == 0 else "unmute failed"),
                    timeout=4),
                css="nyx-pill-ok"))
        else:
            priv.add(empty_row(
                "pactl not available",
                "PipeWire/PulseAudio tools required for mute controls"))
        if have("flatpak"):
            priv.add(action_row(
                "Open App Permissions",
                "Per-Flatpak camera / microphone toggles",
                "Open",
                lambda: self._jump_to("app_perms")))

        tools = _KIT.KitGroup(title="Tests")
        self.add_group(tools)
        if have("cheese"):
            tools.add(action_row(
                "Open Camera viewer",
                "Live preview using cheese",
                "Open",
                lambda: subprocess.Popen(["cheese"])))
        elif have("guvcview"):
            tools.add(action_row(
                "Open Camera viewer",
                "Live preview using guvcview",
                "Open",
                lambda: subprocess.Popen(["guvcview"])))
        else:
            tools.add(empty_row(
                "No camera viewer installed",
                "Install 'cheese' or 'guvcview' to preview cameras."))
        if have("pavucontrol"):
            tools.add(action_row(
                "Open Audio mixer (level meters)",
                "Watch microphone input levels in pavucontrol",
                "Open",
                lambda: subprocess.Popen(["pavucontrol", "-t", "4"])))

        self._render()
        self.schedule_refresh(8000, self._tick)

    def _tick(self) -> bool:
        self._render()
        return True

    def _track(self, grp: Adw.PreferencesGroup, row: Gtk.Widget) -> None:
        grp.add(row)
        if not hasattr(grp, "_rows"):
            grp._rows = []  # type: ignore[attr-defined]
        grp._rows.append(row)  # type: ignore[attr-defined]

    def _clear(self, grp: Adw.PreferencesGroup) -> None:
        for row in getattr(grp, "_rows", []):
            grp.remove(row)
        grp._rows = []  # type: ignore[attr-defined]

    def _render(self) -> None:
        for g in (self.cam_grp, self.mic_grp):
            self._clear(g)
        self.clear_pills()

        # Cameras
        try:
            vids = sorted(p for p in os.listdir("/dev")
                          if p.startswith("video") and p[5:].isdigit())
        except FileNotFoundError:
            vids = []
        cam_count = 0
        for node in vids:
            path = f"/dev/{node}"
            name = node
            if have("v4l2-ctl"):
                rc, out, _ = sh(["v4l2-ctl", "-d", path,
                                 "--info"], timeout=2)
                for ln in (out or "").splitlines():
                    if "Card type" in ln:
                        name = ln.split(":", 1)[1].strip() or name
                        break
            row = Adw.ActionRow(title=name, subtitle=path)
            self._track(self.cam_grp, row)
            cam_count += 1
        if cam_count == 0:
            self._track(self.cam_grp,
                        empty_row("No cameras detected",
                                  "Plug in a webcam to see it here."))

        # Microphones — prefer pw-cli if present, fall back to pactl
        mic_count = 0
        if have("pactl"):
            rc, out, _ = sh(["pactl", "list", "short", "sources"],
                            timeout=3)
            for ln in (out or "").splitlines():
                parts = ln.split()
                if len(parts) < 2:
                    continue
                name = parts[1]
                # Skip monitor sources (loopback of outputs)
                if name.endswith(".monitor"):
                    continue
                row = Adw.ActionRow(title=name.split(".")[-1] or name,
                                    subtitle=name)
                self._track(self.mic_grp, row)
                mic_count += 1
        if mic_count == 0:
            self._track(self.mic_grp,
                        empty_row("No microphones detected",
                                  "Connect a mic or check audio service."))

        if cam_count + mic_count > 0:
            self.add_pill(status_pill(
                f"{cam_count} cam · {mic_count} mic", "ok"))
        else:
            self.add_pill(status_pill("none", "warn"))


class ControllersPage(SectionPage):
    """Game Controllers — enumerates joystick devices (/dev/input/js*),
    surfaces evtest/jstest as real test launchers, and links to the
    in-browser HTML5 gamepad tester for users without those CLI tools.
    Read-only by design — controllers self-configure via udev."""
    KEY = "controllers"

    def build(self) -> None:
        self.dev_grp = _KIT.KitGroup(
            title="Connected controllers",
            note="Joystick / gamepad devices reported by the kernel")
        self.add_group(self.dev_grp)

        tools = _KIT.KitGroup(title="Tests")
        self.add_group(tools)
        if have("jstest-gtk"):
            tools.add(action_row(
                "Open jstest-gtk",
                "Graphical joystick test tool",
                "Open",
                lambda: subprocess.Popen(["jstest-gtk"])))
        elif have("jstest"):
            tools.add(action_row(
                "Test first controller",
                "5-second axis &amp; button sample (js0)",
                "Test",
                lambda: show_output(
                    "Controller test — js0",
                    "timeout 5 jstest --normal /dev/input/js0",
                    self.win,
                    subtitle="Move the sticks and press buttons for 5s")))
        if have("evtest"):
            tools.add(action_row(
                "List input event devices",
                "Every /dev/input/event* node and its capabilities",
                "Show",
                lambda: show_output(
                    "Input event devices",
                    "cat /proc/bus/input/devices",
                    self.win)))
        tools.add(action_row(
            "Open browser gamepad tester",
            "https://hardwaretester.com/gamepad",
            "Open",
            lambda: subprocess.Popen(
                ["xdg-open", "https://hardwaretester.com/gamepad"])))

        self._render()
        self.schedule_refresh(6000, self._tick)

    def _tick(self) -> bool:
        self._render()
        return True

    def _track(self, grp: Adw.PreferencesGroup, row: Gtk.Widget) -> None:
        grp.add(row)
        if not hasattr(grp, "_rows"):
            grp._rows = []  # type: ignore[attr-defined]
        grp._rows.append(row)  # type: ignore[attr-defined]

    def _clear(self, grp: Adw.PreferencesGroup) -> None:
        for row in getattr(grp, "_rows", []):
            grp.remove(row)
        grp._rows = []  # type: ignore[attr-defined]

    def _render(self) -> None:
        self._clear(self.dev_grp)
        self.clear_pills()

        try:
            js_nodes = sorted(
                p for p in os.listdir("/dev/input")
                if p.startswith("js") and p[2:].isdigit())
        except FileNotFoundError:
            js_nodes = []

        if not js_nodes:
            self._track(self.dev_grp, empty_row(
                "No controllers connected",
                "Plug in a gamepad — it should appear here within a few "
                "seconds."))
            self.add_pill(status_pill("none", "warn"))
            return

        for node in js_nodes:
            name = node
            sysname_path = f"/sys/class/input/{node}/device/name"
            try:
                with open(sysname_path, "r", encoding="utf-8") as fh:
                    n = fh.read().strip()
                    if n:
                        name = n
            except OSError:
                pass
            path = f"/dev/input/{node}"
            row = Adw.ActionRow(title=name, subtitle=path)
            if have("jstest"):
                btn = Gtk.Button(label="Test")
                btn.add_css_class("nyx-pill")
                btn.set_valign(Gtk.Align.CENTER)
                btn.connect(
                    "clicked",
                    lambda _b, pth=path: show_output(
                        f"Controller test — {pth}",
                        f"timeout 5 jstest --normal {shlex.quote(pth)}",
                        self.win,
                        subtitle="Move the sticks and press buttons for 5s"))
                row.add_suffix(btn)
            self._track(self.dev_grp, row)

        self.add_pill(status_pill(f"{len(js_nodes)} connected", "ok"))


# ──────────────────────────────────────────────────────────────────────
# ABOUT — "the birth certificate" (owner-locked design, WIP-651)
# ──────────────────────────────────────────────────────────────────────
class AboutPage(SectionPage):
    """Branded system summary. All real reads:
      · /etc/os-release · /etc/nyxus-release · /proc/cpuinfo · /proc/meminfo
      · hostnamectl · uname · uptime -p
      · ip -4/-6/link · ip route (default route → primary IP/MAC)
      · bootctl status / efibootmgr / ls /sys/firmware/efi
      · readlink /proc/1/exe → init system
      · $XDG_SESSION_TYPE  $XDG_CURRENT_DESKTOP
      · lspci -nn (GPU)  ·  df -h / (root disk)
    Plus: the birth-certificate cards (owner-locked design), Copy
    Report, jump to Updates."""
    KEY = "about"

    def build(self) -> None:
        self._reset_groups()
        self._render()

    def _reset_groups(self) -> None:
        # THE BIRTH CERTIFICATE — the owner's locked design for this
        # page ("i love how you said birth certificate… thats actually
        # really good in my eyes for the about"): About opens by
        # presenting the family on kit cards under the page's sweep
        # rule — Nyxus Suxyn, born of Nyx; the Aether kernel line;
        # Hemera watching the day; the bake stamp as the date of birth
        # — every name's meaning stated, every value a real read.
        self.brand_grp = _KIT.KitGroup(
            title="Birth certificate",
            note="The family this system is born of — the names, and "
                 "what they mean")
        self.add_group(self.brand_grp)
        # System
        self.sys_grp = _KIT.KitGroup(title="System")
        self.add_group(self.sys_grp)
        # Hardware
        self.hw_grp = _KIT.KitGroup(title="Hardware")
        self.add_group(self.hw_grp)
        # Network
        self.net_grp = _KIT.KitGroup(
            title="Network",
            note="Primary route (where default traffic goes)")
        self.add_group(self.net_grp)
        # Boot / session
        self.boot_grp = _KIT.KitGroup(
            title="Boot &amp; session",
            note="Firmware, bootloader, init, and session type")
        self.add_group(self.boot_grp)
        # Actions
        self.actions_grp = _KIT.KitGroup(title="Support")
        self.add_group(self.actions_grp)
        # Credits
        self.credits_grp = _KIT.KitGroup(title="Nyxus Suxyn")
        self.add_group(self.credits_grp)

    def _render(self) -> None:
        # The birth certificate — the family, on numbered kit cards.
        # Values are real reads (version, running kernel, bake stamp);
        # the meanings are the family's, stated in one line each.
        _clear_group(self.brand_grp)
        nyx_ver = self._read_nyx_version()
        _, ker, _ = sh(["uname", "-r"])
        bake_stamp = "(not present — live/dev)"
        bake_path = Path("/etc/nyxus-build")
        if bake_path.exists():
            try:
                bake_stamp = bake_path.read_text().strip().splitlines()[0][:72]
            except Exception:
                bake_stamp = "(unreadable)"
        cert = _KIT.CardGrid(max_per_line=2, min_per_line=1)
        for num, name, meaning, slug in (
            (1, "Nyxus Suxyn",
             "Born of Nyx, the night herself — Suxyn is her name, "
             "mirrored",
             nyx_ver),
            (2, "Aether",
             "The kernel line — Nyx's son, the bright upper air; "
             "running now:",
             ker.strip() or "(unknown)"),
            (3, "Hemera",
             "Nyx's daughter, the day — the quiet guard that watches "
             "while you work",
             ""),
            (4, "Date of birth",
             "The moment this build was baked — the ISO's own stamp",
             bake_stamp),
        ):
            cert.add_card(_KIT.NamedCard(
                name, note=meaning, slug=slug, value=name, number=num))
        self.brand_grp.add(_KIT.grid_row(cert))

        # System
        _clear_group(self.sys_grp)
        _, host, _ = sh("hostnamectl --static")
        _, up, _   = sh(["uptime", "-p"])
        os_info = self._os_release()
        for title, value in (
            ("Distribution",  os_info.get("PRETTY_NAME", "(n/a)")),
            ("Nyxus Suxyn version", nyx_ver),
            ("Build ID",      os_info.get("BUILD_ID", "(n/a)")),
            ("Bake stamp",    bake_stamp),
            ("Variant",       os_info.get("VARIANT", "(n/a)")),
            ("Hostname",      host.strip() or "(unset)"),
            ("Kernel",        ker.strip() or "(unknown)"),
            ("Architecture",  os.uname().machine),
            ("Uptime",        up.strip() or "(unknown)"),
        ):
            r = Adw.ActionRow(title=title)
            r.add_suffix(self._mono(value))
            self.sys_grp.add(r)

        # Hardware
        _clear_group(self.hw_grp)
        for title, value in (
            ("Processor", self._cpu_model()),
            ("CPU cores", self._cpu_cores()),
            ("Memory",    self._ram_total()),
            ("Graphics",  self._gpu_model()),
            ("Root disk", self._root_disk()),
        ):
            r = Adw.ActionRow(title=title)
            r.add_suffix(self._mono(value))
            self.hw_grp.add(r)

        # Network
        _clear_group(self.net_grp)
        iface, ipv4, mac, gateway = self._primary_route()
        ipv6 = self._primary_ipv6(iface)
        if iface:
            for title, value in (
                ("Interface",    iface),
                ("IPv4 address", ipv4 or "(none)"),
                ("IPv6 address", ipv6 or "(none)"),
                ("MAC address",  mac or "(unknown)"),
                ("Gateway",      gateway or "(none)"),
            ):
                r = Adw.ActionRow(title=title)
                r.add_suffix(self._mono(value))
                self.net_grp.add(r)
        else:
            self.net_grp.add(empty_row(
                "No active network",
                "No default route detected — connect to a network first"))

        # Boot & session
        _clear_group(self.boot_grp)
        for title, value in (
            ("Firmware",     self._firmware()),
            ("Bootloader",   self._bootloader()),
            ("Init system",  self._init_system()),
            ("Session type", os.environ.get("XDG_SESSION_TYPE", "(unknown)")),
            ("Desktop",      os.environ.get("XDG_CURRENT_DESKTOP",
                                            "Hyprland")),
            ("Display",      os.environ.get("WAYLAND_DISPLAY",
                                            os.environ.get("DISPLAY",
                                                           "(none)"))),
        ):
            r = Adw.ActionRow(title=title)
            r.add_suffix(self._mono(value))
            self.boot_grp.add(r)

        # Actions
        _clear_group(self.actions_grp)
        self.actions_grp.add(action_row(
            "Copy system report",
            "Copies a full plain-text report to the clipboard for support",
            "Copy",
            self._copy_report))
        self.actions_grp.add(action_row(
            "Check for updates",
            "Opens the Updates section",
            "Open",
            lambda: self._jump_to("updates")))
        self.actions_grp.add(action_row(
            "Open documentation",
            "Opens Nyxus Help, the handbook this build ships",
            "Open",
            lambda: sh_async(
                ["nyxus-help"],
                lambda r: None, timeout=5)))

        # Credits
        _clear_group(self.credits_grp)
        cr = Adw.ActionRow(
            title="Designed and built by Joseph A. Sierengowski",
            subtitle="© 2026  ·  Horizon glass, ice accent")
        self.credits_grp.add(cr)

        self.clear_pills()
        self.add_pill(status_pill(APP_REV, "ok"))

    # ── Helpers ───────────────────────────────────────────────────────
    @staticmethod
    def _mono(text: str) -> Gtk.Label:
        lbl = Gtk.Label(label=text)
        lbl.add_css_class("nyx-pill")
        lbl.set_selectable(True)
        return lbl

    @staticmethod
    def _os_release() -> dict:
        info: dict = {}
        try:
            for ln in Path("/etc/os-release").read_text().splitlines():
                if "=" in ln:
                    k, v = ln.split("=", 1)
                    info[k] = v.strip().strip('"')
        except Exception:
            pass
        return info

    @staticmethod
    def _read_nyx_version() -> str:
        for p in (Path("/etc/nyxus-release"), Path("/etc/os-release")):
            if not p.exists():
                continue
            try:
                for ln in p.read_text().splitlines():
                    if ln.startswith("NYXUS_VERSION="):
                        return ln.split("=", 1)[1].strip().strip('"')
            except Exception:
                continue
        return APP_REV

    @staticmethod
    def _cpu_model() -> str:
        try:
            for ln in Path("/proc/cpuinfo").read_text().splitlines():
                if ln.startswith("model name"):
                    return ln.split(":", 1)[1].strip()
        except Exception:
            pass
        return "(unknown)"

    @staticmethod
    def _cpu_cores() -> str:
        try:
            cores = sum(1 for ln in Path("/proc/cpuinfo")
                        .read_text().splitlines()
                        if ln.startswith("processor"))
            return f"{cores} threads"
        except Exception:
            return "(unknown)"

    @staticmethod
    def _ram_total() -> str:
        try:
            for ln in Path("/proc/meminfo").read_text().splitlines():
                if ln.startswith("MemTotal:"):
                    kb = int(ln.split()[1])
                    return f"{kb / 1024 / 1024:.1f} GiB"
        except Exception:
            pass
        return "(unknown)"

    @staticmethod
    def _gpu_model() -> str:
        if not have("lspci"):
            return "(lspci missing)"
        _, out, _ = sh(["lspci", "-nn"])
        gpus = []
        for ln in out.splitlines():
            if any(k in ln for k in ("VGA", "3D controller",
                                     "Display controller")):
                if ":" in ln:
                    gpus.append(ln.split(":", 2)[-1].strip())
        return "  ·  ".join(gpus) if gpus else "(unknown)"

    @staticmethod
    def _root_disk() -> str:
        _, out, _ = sh(["df", "-h", "/"])
        lines = out.strip().splitlines()
        if len(lines) >= 2:
            p = lines[1].split()
            if len(p) >= 5:
                return f"{p[2]} used of {p[1]}  ({p[4]} full)"
        return "(unknown)"

    @staticmethod
    def _primary_route() -> Tuple[str, str, str, str]:
        """Return (iface, ipv4, mac, gateway) for the default route."""
        if not have("ip"):
            return ("", "", "", "")
        _, route, _ = sh(["ip", "-4", "route", "show", "default"])
        iface = ""
        gw = ""
        for tok in route.split():
            if tok == "dev":
                pass
        parts = route.split()
        for i, tok in enumerate(parts):
            if tok == "dev" and i + 1 < len(parts):
                iface = parts[i + 1]
            if tok == "via" and i + 1 < len(parts):
                gw = parts[i + 1]
        if not iface:
            return ("", "", "", "")
        # IPv4 of that interface
        _, ipo, _ = sh(["ip", "-4", "-o", "addr", "show", "dev", iface])
        ipv4 = ""
        for ln in ipo.splitlines():
            m = re.search(r"inet\s+(\d+\.\d+\.\d+\.\d+)", ln)
            if m:
                ipv4 = m.group(1)
                break
        # MAC of that interface
        _, lk, _ = sh(["ip", "-o", "link", "show", "dev", iface])
        mac = ""
        m = re.search(r"link/\w+\s+([0-9a-f:]{17})", lk)
        if m:
            mac = m.group(1)
        return (iface, ipv4, mac, gw)

    @staticmethod
    def _primary_ipv6(iface: str) -> str:
        if not iface or not have("ip"):
            return ""
        _, ipo, _ = sh(["ip", "-6", "-o", "addr", "show", "dev",
                        iface, "scope", "global"])
        for ln in ipo.splitlines():
            m = re.search(r"inet6\s+([0-9a-f:]+)", ln)
            if m:
                return m.group(1)
        return ""

    @staticmethod
    def _firmware() -> str:
        if Path("/sys/firmware/efi").exists():
            return "UEFI"
        return "Legacy BIOS"

    @staticmethod
    def _bootloader() -> str:
        # systemd-boot first
        if have("bootctl"):
            _, out, _ = sh(["bootctl", "status"], timeout=2)
            for ln in out.splitlines():
                ln = ln.strip()
                if ln.lower().startswith("product:"):
                    return ln.split(":", 1)[1].strip()
        # GRUB
        for p in (Path("/boot/grub/grub.cfg"),
                  Path("/boot/grub2/grub.cfg")):
            if p.exists():
                return "GRUB"
        # rEFInd
        if Path("/boot/EFI/refind").exists() or \
           Path("/boot/efi/EFI/refind").exists():
            return "rEFInd"
        # systemd-boot (loader entries present)
        if Path("/boot/loader/entries").exists():
            return "systemd-boot"
        return "(unknown)"

    @staticmethod
    def _init_system() -> str:
        try:
            tgt = os.readlink("/proc/1/exe")
            base = os.path.basename(tgt)
            if "systemd" in tgt:
                _, ver, _ = sh(["systemctl", "--version"], timeout=2)
                first = ver.splitlines()[0] if ver else "systemd"
                return first.strip()
            return base
        except Exception:
            return "(unknown)"

    # ── Actions ───────────────────────────────────────────────────────
    def _build_report(self) -> str:
        nyx_ver = self._read_nyx_version()
        os_info = self._os_release()
        _, host, _ = sh("hostnamectl --static")
        _, ker, _  = sh(["uname", "-r"])
        _, up, _   = sh(["uptime", "-p"])
        iface, ipv4, mac, gw = self._primary_route()
        ipv6 = self._primary_ipv6(iface)
        lines = [
            "═══════════════════════════════════════════════",
            f"  Nyxus Suxyn — system report  ·  {datetime.now():%Y-%m-%d %H:%M}",
            "═══════════════════════════════════════════════",
            "",
            "[ System ]",
            f"  Distribution : {os_info.get('PRETTY_NAME', '(n/a)')}",
            f"  Nyxus Suxyn  : {nyx_ver}",
            f"  Build ID     : {os_info.get('BUILD_ID', '(n/a)')}",
            f"  Variant      : {os_info.get('VARIANT', '(n/a)')}",
            f"  Hostname     : {host.strip() or '(unset)'}",
            f"  Kernel       : {ker.strip() or '(unknown)'}",
            f"  Architecture : {os.uname().machine}",
            f"  Uptime       : {up.strip() or '(unknown)'}",
            "",
            "[ Hardware ]",
            f"  CPU          : {self._cpu_model()}",
            f"  Cores        : {self._cpu_cores()}",
            f"  RAM          : {self._ram_total()}",
            f"  GPU          : {self._gpu_model()}",
            f"  Root disk    : {self._root_disk()}",
            "",
            "[ Network ]",
            f"  Interface    : {iface or '(none)'}",
            f"  IPv4         : {ipv4 or '(none)'}",
            f"  IPv6         : {ipv6 or '(none)'}",
            f"  MAC          : {mac or '(unknown)'}",
            f"  Gateway      : {gw or '(none)'}",
            "",
            "[ Boot & session ]",
            f"  Firmware     : {self._firmware()}",
            f"  Bootloader   : {self._bootloader()}",
            f"  Init         : {self._init_system()}",
            f"  Session      : {os.environ.get('XDG_SESSION_TYPE', '?')}",
            f"  Desktop      : {os.environ.get('XDG_CURRENT_DESKTOP', 'Hyprland')}",
            "",
            "═══════════════════════════════════════════════",
        ]
        return "\n".join(lines)

    def _copy_report(self) -> None:
        report = self._build_report()
        try:
            disp = Gdk.Display.get_default()
            cb = disp.get_clipboard()
            cb.set(report)
            self.toast(f"copied {len(report)} chars to clipboard")
        except Exception as e:
            # Fallback: wl-copy / xclip
            if have("wl-copy"):
                p = subprocess.Popen(["wl-copy"], stdin=subprocess.PIPE)
                p.communicate(report.encode())
                self.toast("copied via wl-copy")
            elif have("xclip"):
                p = subprocess.Popen(
                    ["xclip", "-selection", "clipboard"],
                    stdin=subprocess.PIPE)
                p.communicate(report.encode())
                self.toast("copied via xclip")
            else:
                self.toast(f"clipboard failed: {e}")

    # WIP-655 (2026-08-15, BO): _jump_to, born here on AboutPage, now
    # lives on the SectionPage chassis in nyxus_settings.py — one copy,
    # inherited by every page, so ColorPage/CamerasMicsPage's "Open …"
    # buttons in this module finally resolve.




# ──────────────────────────────────────────────────────────────────────
# GAMING — Steam + Proton-GE + GameMode + MangoHud + Gamescope
# ──────────────────────────────────────────────────────────────────────
class GamingPage(SectionPage):
    STANDARD_KEYBIND_TOKENS = ["steam", "mangohud", "gamemode"]
    STANDARD_RESET_NS = ["gaming"]
    STANDARD_ADVANCED = [
        ("Open Steam",
         "Launch Steam (if installed)",
         "Open",
         lambda: fire_and_forget("steam")),
        ("Run protontricks",
         "Per-game Wine configuration (GUI)",
         "Open",
         lambda: fire_and_forget("protontricks")),
        ("Test MangoHud overlay",
         "Runs a 6-second glxgears sample with the overlay",
         "Test",
         lambda: show_output("MangoHud overlay test",
                             "timeout 6 mangohud glxgears", None,
                             subtitle="A test window runs for 6 seconds")),
    ]
    """Steam + Proton-GE + GameMode + MangoHud."""
    KEY = "gaming"

    def build(self) -> None:
        # Stack
        stack = _KIT.KitGroup(title="Gaming stack")
        self.add_group(stack)
        for t in ("steam", "gamemoded", "mangohud", "gamescope"):
            stack.add(kv_row(t,
                             "installed" if have(t) else "missing"))

        # Steam
        steam_grp = _KIT.KitGroup(title="Steam")
        self.add_group(steam_grp)
        if have("steam"):
            steam_grp.add(action_row(
                "Open Steam",
                "Launches the Steam client",
                "Launch",
                lambda: fire_and_forget("steam")))
        else:
            steam_grp.add(action_row(
                "Install Steam",
                "Valve's game store (needs the multilib repository)",
                "Install",
                lambda: install_packages(self.win, "Steam", "steam"),
                css="nyx-pill-ok"))

        # Proton-GE
        ge_grp = _KIT.KitGroup(
            title="Proton-GE",
            note="GloriousEggroll's Proton fork. Installs into "
                        "~/.steam/root/compatibilitytools.d/")
        self.add_group(ge_grp)
        # TRK-1257 — nyxus-protonup (the GitHub Proton-GE downloader) is
        # retired with Steam's move to the Store shelf (TRK-1252). What is
        # already installed is still listed; getting more is Steam's own
        # compatibility-tool flow or protonup-qt from the Store.
        installed = []
        ge_dir = Path.home() / ".steam/root/compatibilitytools.d"
        if ge_dir.is_dir():
            installed = sorted(p.name for p in ge_dir.iterdir() if p.is_dir())
        if installed:
            for v in installed:
                ge_grp.add(kv_row(v, "installed"))
        else:
            ge_grp.add(empty_row(
                "No Proton-GE versions installed",
                "Steam is a Store install; add Proton-GE with protonup-qt "
                "from the Store or Steam's compatibility tools"))

        # GameMode
        gm = _KIT.KitGroup(
            title="GameMode",
            note="Asks the system to boost CPU/GPU while a game runs "
                        "(gamemoded user service + gamemoderun wrapper)")
        self.add_group(gm)
        if have("gamemoded") or have("gamemode"):
            rc, out, _ = sh(["systemctl", "--user", "is-active",
                             "gamemoded.service"], timeout=3)
            active = (rc == 0 and (out or "").strip() == "active")
            gm.add(kv_row("gamemoded", "active" if active else "inactive"))
            gm.add(action_row(
                "Enable GameMode daemon",
                "systemctl --user enable --now gamemoded",
                "Enable",
                lambda: sh_async(
                    ["systemctl", "--user", "enable", "--now",
                     "gamemoded.service"],
                    lambda r: (self.toast(
                        "gamemoded ON" if r[0] == 0 else "enable failed"),
                               self.rebuild()),
                    timeout=8),
                css="nyx-pill-ok"))
            gm.add(action_row(
                "Disable GameMode daemon",
                "systemctl --user disable --now gamemoded",
                "Disable",
                lambda: sh_async(
                    ["systemctl", "--user", "disable", "--now",
                     "gamemoded.service"],
                    lambda r: (self.toast(
                        "gamemoded OFF" if r[0] == 0 else "disable failed"),
                               self.rebuild()),
                    timeout=8),
                css="nyx-pill-warn"))
            prefs = load_prefs()
            gprefs = prefs.setdefault("gaming", {})
            wrap = Adw.SwitchRow(
                title="Prefer gamemoderun",
                subtitle="Remember preference for launchers that honour "
                         "settings.json · gaming.prefer_gamemoderun")
            wrap.set_active(bool(gprefs.get("prefer_gamemoderun", False)))
            wrap.connect(
                "notify::active",
                lambda s, _p: self._gaming_pref(
                    "prefer_gamemoderun", s.get_active()))
            gm.add(wrap)
        else:
            gm.add(action_row(
                "Install GameMode",
                "Boosts CPU/GPU while a game runs",
                "Install",
                lambda: install_packages(self.win, "GameMode",
                                         "gamemode", "lib32-gamemode"),
                css="nyx-pill-ok"))

        # MangoHud
        mh = _KIT.KitGroup(
            title="MangoHud",
            note="Vulkan/OpenGL FPS overlay · config in "
                        "~/.config/MangoHud/MangoHud.conf")
        self.add_group(mh)
        if have("mangohud"):
            prefs = load_prefs()
            gprefs = prefs.setdefault("gaming", {})
            sw = Adw.SwitchRow(
                title="Enable MangoHud by default",
                subtitle="Sets MANGOHUD=1 in settings.json for wrappers "
                         "that read gaming.mangohud")
            sw.set_active(bool(gprefs.get("mangohud", False)))
            sw.connect(
                "notify::active",
                lambda s, _p: self._gaming_pref("mangohud", s.get_active()))
            mh.add(sw)
            mh_conf = Path.home() / ".config/MangoHud/MangoHud.conf"
            mh.add(kv_row("Config",
                          "present" if mh_conf.exists() else "default"))
            mh.add(action_row(
                "Edit MangoHud.conf",
                str(mh_conf),
                "Edit",
                lambda: show_editor(
                    str(Path.home() / ".config/MangoHud/MangoHud.conf"),
                    self.win, title="MangoHud.conf")))
            mh.add(action_row(
                "Test overlay (glxgears)",
                "Runs a 6-second glxgears sample with the overlay",
                "Test",
                lambda: show_output(
                    "MangoHud overlay test",
                    "timeout 6 mangohud glxgears",
                    self.win,
                    subtitle="A test window runs for 6 seconds")))
        else:
            mh.add(action_row(
                "Install MangoHud",
                "Vulkan/OpenGL FPS and system overlay",
                "Install",
                lambda: install_packages(self.win, "MangoHud",
                                         "mangohud", "lib32-mangohud"),
                css="nyx-pill-ok"))

        # Gamescope
        gs = _KIT.KitGroup(
            title="Gamescope",
            note="Nested Wayland compositor for micro-stutter-free "
                        "fullscreen gaming")
        self.add_group(gs)
        if have("gamescope"):
            gs.add(action_row(
                "Test gamescope (glxgears)",
                "Runs a 6-second sample inside gamescope",
                "Test",
                lambda: show_output(
                    "Gamescope test",
                    "timeout 6 gamescope -W 1280 -H 720 -- glxgears",
                    self.win,
                    subtitle="A test window runs for 6 seconds")))
            gs.add(action_row(
                "Show gamescope help",
                "Command-line options for gamescope",
                "Show",
                lambda: show_output(
                    "Gamescope help", "gamescope --help", self.win)))
        else:
            gs.add(action_row(
                "Install Gamescope",
                "Micro-stutter-free fullscreen gaming",
                "Install",
                lambda: install_packages(self.win, "Gamescope", "gamescope"),
                css="nyx-pill-ok"))

        self.add_pill(status_pill(
            "ready" if have("steam") else "needs steam",
            "ok" if have("steam") else "warn"))

    def _gaming_pref(self, key: str, value: bool) -> None:
        prefs = load_prefs()
        prefs.setdefault("gaming", {})[key] = bool(value)
        save_prefs(prefs)
        self.toast(f"gaming.{key} → {'ON' if value else 'OFF'}")


# ──────────────────────────────────────────────────────────────────────
# SCREEN RECORDER — wf-recorder defaults
# ──────────────────────────────────────────────────────────────────────
class ScreenRecorderPage(SectionPage):
    """wf-recorder defaults: codec, audio, region, output dir."""
    KEY = "record"
    STANDARD_KEYBIND_TOKENS = ["wf-recorder", "nyxus-record", "grim"]
    STANDARD_RESET_NS = ["record"]

    def build(self) -> None:
        if not have("wf-recorder"):
            grp = _KIT.KitGroup(title="wf-recorder not installed")
            grp.add(empty_row("Install wf-recorder",
                              "pacman -S wf-recorder"))
            self.add_group(grp)
            self.add_pill(status_pill("missing", "warn")); return

        prefs = load_prefs().get("record", {})
        out_dir = Path(prefs.get("out_dir",
                                 str(Path.home() / "Videos" / "NYXUS")))

        # General
        gen = _KIT.KitGroup(
            title="General",
            note="Output folder and default file name pattern")
        self.add_group(gen)
        gen.add(kv_row("Output folder", str(out_dir)))
        gen.add(action_row(
            "Choose output folder",
            "Pick a different directory for recordings",
            "Pick",
            lambda: self._pick_dir()))

        # Appearance — overlay during recording
        app = _KIT.KitGroup(
            title="Appearance",
            note="Visual feedback while recording")
        self.add_group(app)
        sw_in = Adw.SwitchRow(
            title="Show recording indicator",
            subtitle="Red dot in the bar while wf-recorder is running")
        sw_in.set_active(bool(prefs.get("indicator", True)))
        sw_in.connect("notify::active",
                      lambda s, _p: self._set("indicator", s.get_active()))
        app.add(sw_in)
        sw_cur = Adw.SwitchRow(
            title="Capture cursor",
            subtitle="Include the mouse pointer in the recording")
        sw_cur.set_active(bool(prefs.get("cursor", True)))
        sw_cur.connect("notify::active",
                       lambda s, _p: self._set("cursor", s.get_active()))
        app.add(sw_cur)

        # Behavior
        beh = _KIT.KitGroup(
            title="Behavior",
            note="Codec, audio, framerate, default region")
        self.add_group(beh)
        # Codec
        codec_row = Adw.ComboRow(
            title="Codec",
            subtitle="Container is .mp4 unless you pick webm")
        codec_model = Gtk.StringList()
        codecs = ("h264", "h265", "vp9", "av1")
        for c in codecs:
            codec_model.append(c)
        codec_row.set_model(codec_model)
        cur_c = str(prefs.get("codec", "h264"))
        try:
            codec_row.set_selected(codecs.index(cur_c))
        except ValueError:
            codec_row.set_selected(0)
        codec_row.connect(
            "notify::selected",
            lambda r, _p: self._set("codec", codecs[r.get_selected()]))
        beh.add(codec_row)
        # Audio
        sw_au = Adw.SwitchRow(
            title="Record audio",
            subtitle="Include the default PipeWire monitor source")
        sw_au.set_active(bool(prefs.get("audio", False)))
        sw_au.connect("notify::active",
                      lambda s, _p: self._set("audio", s.get_active()))
        beh.add(sw_au)
        # Framerate
        fr_row = Adw.ActionRow(
            title="Frame rate",
            subtitle=f"current: {int(prefs.get('fps', 60))} fps")
        fr = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 15, 120, 5)
        fr.set_value(int(prefs.get("fps", 60)))
        fr.set_size_request(220, -1); fr.set_draw_value(True)
        debounced(fr, lambda v: self._set("fps", int(v)))
        fr_row.add_suffix(fr)
        beh.add(fr_row)
        # Default region
        reg_row = Adw.ComboRow(
            title="Default region",
            subtitle="What to capture if no region is passed on the CLI")
        reg_model = Gtk.StringList()
        regs = ("full", "select", "active")
        for r_ in regs:
            reg_model.append(r_)
        reg_row.set_model(reg_model)
        cur_r = str(prefs.get("region", "select"))
        try:
            reg_row.set_selected(regs.index(cur_r))
        except ValueError:
            reg_row.set_selected(1)
        reg_row.connect(
            "notify::selected",
            lambda r, _p: self._set("region", regs[r.get_selected()]))
        beh.add(reg_row)

        # Tools
        tools = _KIT.KitGroup(title="Tools")
        self.add_group(tools)
        tools.add(action_row(
            "Start recording now",
            "Uses your defaults above",
            "Start",
            lambda: fire_and_forget(
                "nyxus-record start" if have("nyxus-record")
                else "wf-recorder")))
        tools.add(action_row(
            "Stop recording",
            "Send SIGINT to active wf-recorder",
            "Stop",
            lambda: sh_async(
                ["pkill", "-INT", "wf-recorder"],
                lambda r: self.toast(
                    "stopped" if r[0] == 0 else "no recording active"),
                timeout=2)))
        tools.add(action_row(
            "Open output folder",
            str(out_dir),
            "Open",
            lambda: (out_dir.mkdir(parents=True, exist_ok=True),
                     fire_and_forget(f"xdg-open {out_dir}"))[1]))

        self.add_pill(status_pill("ready", "ok"))

    def _pick_dir(self) -> None:
        # Prefer modern Gtk.FileDialog (GTK 4.10+), fall back to native
        # chooser on older GTK4 builds, then to a terminal prompt.
        try:
            if hasattr(Gtk, "FileDialog"):
                dlg = Gtk.FileDialog()
                dlg.set_title("Pick output folder")
                def _done(d, res):
                    try:
                        f = d.select_folder_finish(res)
                        if f:
                            self._set("out_dir", f.get_path())
                            self.rebuild()
                    except Exception as e:
                        log.warning("file dialog: %s", e)
                dlg.select_folder(self.win, None, _done)
                return
            if hasattr(Gtk, "FileChooserNative"):
                ch = Gtk.FileChooserNative.new(
                    "Pick output folder", self.win,
                    Gtk.FileChooserAction.SELECT_FOLDER,
                    "_Pick", "_Cancel")
                def _resp(c, rid):
                    try:
                        if rid == Gtk.ResponseType.ACCEPT:
                            f = c.get_file()
                            if f:
                                self._set("out_dir", f.get_path())
                                self.rebuild()
                    finally:
                        c.destroy()
                ch.connect("response", _resp)
                ch.show()
                return
        except Exception as e:
            log.warning("file picker: %s", e)
            self.toast("could not open a folder picker")

    def _set(self, k: str, v) -> None:
        cur = load_prefs()
        cur.setdefault("record", {})[k] = v
        save_prefs(cur)
        self.toast(f"record.{k} → {v}")

    def standard_advanced_rows(self):
        return [
            ("Show wf-recorder help",
             "All available flags",
             "Show",
             lambda: open_terminal(
                 "wf-recorder --help 2>&1 | less", self.win)),
            ("List PipeWire audio sources",
             "Pick a specific source for the --audio flag",
             "List",
             lambda: open_terminal(
                 "pactl list short sources", self.win)),
        ]
