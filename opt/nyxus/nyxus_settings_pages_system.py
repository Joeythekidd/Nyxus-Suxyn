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
"""nyxus_settings_pages_system — WIP-651 phase 1, group 2 (System & security).

The 13 System & security Settings pages — power, privacy, apps, storage,
updates, app_perms, security, secboot, vpn, doh, mac_random, firewall,
users — moved whole out of nyxus_settings.py (the owner-ordered big-file
split) and rebuilt on the ONE layout kit (nyxus_settings_kit): every
group is a KitGroup, every pickable set of alternatives is a CardGrid of
NamedCards with the ring on the current value, plain controls stay rows.
Behaviour is the part that did NOT move: every save path, pref key,
pkexec route, deep-link and no-terminal flow is the same code it was in
nyxus_settings.py, byte-preserved except for the construction calls.

The flagship is the Security page, rebuilt as HEMERA at the owner's
sign-off ("im good with what you just explained about the security page
so lets do it"): the identity header, one honest status ring computed
from the same backends the page already read, and named cards with real
state pills and one clear action each. No new daemons, no real-time
scanning beyond the pre-existing clamav-daemon toggle, no imports from
the NYXUS security stack (the fork boundary).

This module is a LIMB of nyxus_settings, not a peer. It binds the host's
shared machinery (SectionPage, the row helpers, sh/sh_async, prefs IO,
the show_* native flows, _clear_group, the _KIT symbol) below, at import
time. nyxus_settings imports THIS module exactly once, immediately
before PAGE_CLASSES — after every one of those names exists — and when
nyxus_settings runs as a script the binding resolves against
sys.modules["__main__"], so the 18k-line host is never imported twice
(the double-import trap: a second SectionPage class hierarchy and a
partially-initialised circular import).

Ships in BOTH trees byte-identical (the two-copy rule; audit item 15's
union walk holds the pair in lockstep, item 14 scans this file by name,
and the ~/.nyxus symlink farm picks it up from the same nyxus_*.py glob
as everything else).
"""

from __future__ import annotations

import json
import math
import os
import re
import shlex
import shutil
import sys as _sys
import textwrap
from datetime import datetime
from pathlib import Path
from typing import Callable, List, Optional, Tuple

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("Gdk", "4.0")
from gi.repository import Adw, Gdk, Gio, GLib, Gtk  # noqa: E402

# ── semantic colours for the HEMERA ring ─────────────────────────────
# Single source: nyxus_palette ← theme/accent.json. The fallbacks mirror
# the host module's own fallback blocks — every hex is a canon stop,
# because this file ships in airootfs and gate 13q11 scans it like
# everything else.
# ⚠ THE `except` THAT USED TO SIT HERE HELD FOUR HAND-TYPED HEXES, AND
# ELEVEN MORE WERE SCATTERED THROUGH THE PAGE CLASSES BELOW AS PRIVATE
# `_ICE_*` LADDERS. The comment above already described the intent
# correctly — "single source: nyxus_palette" — and then the file kept its
# own copy of the ladder anyway, which is how an app ends up looking
# themed while following nothing. All of it now resolves.
#
# No fallback: this module is imported BY nyxus_settings.py, which itself
# refuses to run without nyxus_glass, and nyxus_palette ships beside both.
# A fallback that cannot run is an unreviewed second copy of the palette.
from nyxus_palette import (  # type: ignore  # noqa: E402
    GREEN_OK, YELLOW_FIXED, RED_FIXED, CHROME_BORDER,
    GLACIER as _GLACIER, MAGMA_GLOW as _MAGMA_GLOW,
)

#: The glacier stops this file's pages draw with. Named once here so the
#: three page classes below cannot drift from each other — they carried
#: three separate transcriptions of the same three values.
_PAL_ICE_FOCUS = _GLACIER[0]
_PAL_ICE_HOVER = _GLACIER[5]
_PAL_ICE_SEAM = _GLACIER[4]

# The widget face (TRK-3371): swellGround ramp OVER the panelMid paint,
# glacier[4] seam. Imported so the default-app tiles cannot drift from the
# canonical recipe; the fallback is a transcription of
# nyxus_glass.widget_face(), same reason the palette fallbacks exist.
try:
    from nyxus_glass import widget_face  # type: ignore
except Exception:
    def widget_face(*_a, **_kw) -> str:                     # type: ignore
        # TRK-3372. This used to be a COPY of nyxus_glass.widget_face().
        # When the canonical recipe gained the opaque floor and the GlassEdge
        # cues, the copy did not move, and this app kept rendering the old
        # two-layer face — which is exactly how the owner caught Media.
        #
        # It is not restored, and it must not be: `nyxus_glass.py` installs
        # from the same source directory to the same /opt/nyxus/ as this file
        # (ship-manifest), so it is always beside us. If it is not importable
        # the install is broken, and a silently-stale face is worse than a
        # loud failure because it looks nearly right.
        raise RuntimeError(
            "nyxus_glass is not importable, so the canonical five-layer "
            "face cannot be built. Fix the install; do not reintroduce a "
            "second copy of the recipe (TRK-3372).")


def _host_module():
    """The module that owns the shared Settings machinery.

    Import order guarantees the names exist: nyxus_settings imports this
    module long after SectionPage and every helper below are defined.
    When Settings is launched as a script the host lives in sys.modules
    as "__main__", and importing "nyxus_settings" by name there would
    execute the whole host a second time — hence the lookup order."""
    m = _sys.modules.get("nyxus_settings")
    if m is not None and hasattr(m, "SectionPage"):
        return m
    m = _sys.modules.get("__main__")
    if m is not None and hasattr(m, "SectionPage"):
        return m
    # Cold path: some other tool imported us first. Importing the host
    # is correct there — it will NOT re-import this module's classes
    # (we are already in sys.modules, and it imports us by name).
    import nyxus_settings as m2
    return m2


_S = _host_module()

# The shared machinery, bound once under the same names the code below
# used when it lived in nyxus_settings.py — the moved pages read
# byte-identically to their pre-split selves.
SectionPage            = _S.SectionPage
SectionDef             = _S.SectionDef
_KIT                   = _S._KIT
log                    = _S.log
have                   = _S.have
sh                     = _S.sh
sh_async               = _S.sh_async
fire_and_forget        = _S.fire_and_forget
load_prefs             = _S.load_prefs
save_prefs             = _S.save_prefs
hypridle_prefs         = _S.hypridle_prefs
regenerate_hypridle    = _S.regenerate_hypridle
status_pill            = _S.status_pill
kv_row                 = _S.kv_row
action_row             = _S.action_row
empty_row              = _S.empty_row
empty_group            = _S.empty_group
debounced              = _S.debounced
show_output            = _S.show_output
show_editor            = _S.show_editor
show_password_change   = _S.show_password_change
show_set_user_password = _S.show_set_user_password
show_shell_change      = _S.show_shell_change
open_terminal          = _S.open_terminal
install_packages       = _S.install_packages
update_system          = _S.update_system
_clear_group           = _S._clear_group
_present_detail        = _S._present_detail


# ──────────────────────────────────────────────────────────────────────
# UNDO THE LAST UPDATE (WIP-730) — the precise tool, beside the sledge
#
# Backup's "Roll back" throws the whole system back to a moment in time
# and discards everything after it. What a person actually reaches for is
# narrower: "that last update broke my sound — undo THAT, and leave
# everything else I did today alone." `snapper undochange <pre>..<post>`
# reverts exactly the file differences of one transaction, and the engine
# that drives it is /usr/local/bin/nyxus-undo (single copy — usr/local/bin
# is the two-copy rule's one inversion, nyxus-hemera's precedent).
#
# ★ THIS FLOW LIVES HERE ONCE, and BackupPage in the personal pages module
#   imports it. Two surfaces, one implementation: a person who came to
#   Updates because an update broke something, and a person who came to
#   Backup looking for a restore point, must be offered the SAME thing in
#   the same words, and a second copy is how those two drift apart.
#
# ★ THE ORDER, which is the safety argument and which gate 13q40 reads as
#   line numbers rather than as this comment:
#
#     the entry row  →  the PREVIEW page (what would happen, in full)
#                    →  the CONFIRM dialog (one decision, destructive)
#                    →  _undo_apply, which has exactly ONE caller: the
#                       branch of that dialog's response handler testing
#                       the literal response id "undo".
#
#   `_undo_apply` is unreachable from the entry row and from the preview
#   at any depth. There is no path to an undo that does not pass through
#   a preview the person read and a confirm the person answered.
# ──────────────────────────────────────────────────────────────────────

UNDO_HELPER = "/usr/local/bin/nyxus-undo"


def undo_helper() -> str:
    """Where the engine is. The ABSOLUTE path first, always.

    On a shipped machine `/usr/local/bin/nyxus-undo` exists (profiledef
    gives it 0755 and build-iso's restore loop puts the committed copy
    back last), so the absolute branch is the only one ever taken there
    and nothing root runs is chosen by the user's PATH. The fallback
    exists so a developer tree — where the engine sits in the profile
    directory — can exercise the real flow; it is dev-host-only by
    construction, not a route that ships.
    """
    if Path(UNDO_HELPER).exists():
        return UNDO_HELPER
    return shutil.which("nyxus-undo") or UNDO_HELPER

# The response id the confirm dialog returns when the person says yes. It
# is a module constant because the gate asserts the one call to
# _undo_apply sits inside a branch testing THIS literal — a magic string
# typed twice is a guard that can be broken by fixing a typo.
UNDO_CONFIRM_RESPONSE = "undo"


def undo_check() -> dict:
    """The cheap capability read — no pkexec, no snapshot, no prompt.

    `nyxus-undo check` touches only findmnt, the presence of the snapper
    binary and whether /etc/snapper/configs has anything in it. That is
    safe to run on every page visit; the privileged preview is not, and is
    never run without the person asking for it.
    """
    helper = undo_helper()
    if not Path(helper).exists():
        return {"ok": False, "refusal": "no-helper",
                "headline": "The undo tool isn't installed.",
                "detail": "nyxus-undo ships with the NYXUS apps — "
                          "reinstall them to get precise undo back."}
    rc, out, err = sh([helper, "check", "--json"], timeout=15)
    try:
        return json.loads(out)
    except Exception:
        return {"ok": False, "refusal": "unreadable",
                "headline": "The undo tool did not answer.",
                "detail": (err or out or "no output").strip()[:200]}


def undo_group(page, *, note: str) -> object:
    """The entry surface, built the same way on both pages.

    Three shapes, and all three are real code paths rather than one row
    with its subtitle swapped: available → the action; refused → the
    engine's own sentence as an honest empty state; helper missing → the
    same, in its own words. Nothing here spins, and nothing here promises
    an undo that the engine has already said it cannot do.
    """
    grp = _KIT.KitGroup(title="Undo the last update", note=note)
    page.add_group(grp)
    state = undo_check()
    if state.get("ok"):
        grp.add(action_row(
            "See what the last update changed",
            "Names the update, when it ran, which packages and how many "
            "files — before anything happens",
            "See",
            lambda: open_undo_preview(page.win),
            css="nyx-pill-ok"))
    else:
        grp.add(empty_row(
            state.get("headline", "Undo isn't available on this system."),
            state.get("detail", "")))
    return grp


def _undo_preview_body(plan: dict, kernel_warning: bool) -> Gtk.Widget:
    """The preview, as facts. No spinner ends here and nothing is implied."""
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
    page = Adw.PreferencesPage()
    page.set_vexpand(True)
    box.append(page)

    c = plan.get("counts", {})
    head = Adw.PreferencesGroup(
        title=plan.get("label") or "the last package transaction",
        description="Restore points #%s → #%s · %s"
                    % (plan.get("pre"), plan.get("post"),
                       plan.get("when") or "time not recorded"))
    page.add(head)
    head.add(kv_row(
        "Files that would change back", str(plan.get("files", 0)),
        "%s restored to the older version · %s put back · %s removed again"
        % (c.get("modified", 0), c.get("deleted", 0), c.get("created", 0))))
    head.add(kv_row(
        "Packages in this update", str(plan.get("package_count", 0)),
        "everything you did after this update is left alone — this is not "
        "a rollback"))

    if kernel_warning:
        warn = Adw.PreferencesGroup(title="⚠ This update touched the kernel")
        page.add(warn)
        warn.add(kv_row(
            "The startup image will be rebuilt", "mkinitcpio -P",
            "putting an old kernel back without rebuilding it can leave a "
            "machine that will not start. That rebuild runs automatically "
            "after the undo, and this build refuses the undo outright "
            "when it cannot do it."))

    pkgs = plan.get("packages", [])
    if pkgs:
        pg = Adw.PreferencesGroup(
            title="What this update changed",
            description="Read from the pacman log, between the two snapshots")
        page.add(pg)
        for p in pkgs[:30]:
            pg.add(kv_row(p.get("name", "?"), p.get("versions", ""),
                          p.get("verb", "")))
        if len(pkgs) > 30:
            pg.add(kv_row("+ more",
                          "%d further packages" % (len(pkgs) - 30)))

    sample = plan.get("sample", [])
    if sample:
        fg = Adw.PreferencesGroup(
            title="Files, as a sample",
            description="The first %d of %d"
                        % (len(sample), plan.get("files", 0)))
        page.add(fg)
        for entry in sample:
            fg.add(kv_row(entry.get("path", ""),
                          {"+": "would be removed again",
                           "-": "would be put back",
                           "c": "would be restored"}.get(
                               entry.get("code", ""), "would change")))
    return box


def _undo_refusal_group(headline: str, detail: str) -> Gtk.Widget:
    """A refusal, said ONCE, with no action beside it.

    Not `empty_group`, which prints its text as the group title AND again
    as the row — fine for a four-word "nothing here", unreadable for two
    sentences explaining why a machine would not boot. Same fact-voice,
    same `empty_row`, one copy of the words.
    """
    grp = Adw.PreferencesGroup()
    grp.add(empty_row(headline, detail))
    return grp


def open_undo_preview(win) -> None:
    """Say what would happen, BEFORE it happens.

    The privileged read runs here and only here — the page never prompts
    for a password just for being opened. A refusal is rendered as the
    engine's own two sentences with NO action offered, because an action
    the engine has refused is a button that lies.
    """
    body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    spinner = Gtk.Spinner()
    spinner.start()
    waiting = Gtk.Label(label="reading the last update…")
    waiting.add_css_class("dim-label")
    bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
    bar.set_margin_top(24)
    bar.set_halign(Gtk.Align.CENTER)
    bar.append(spinner)
    bar.append(waiting)
    body.append(bar)
    slot = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    slot.set_vexpand(True)
    body.append(slot)

    act = Gtk.Button(label="Undo this update")
    act.add_css_class("destructive-action")
    act.set_valign(Gtk.Align.CENTER)
    act.set_visible(False)

    _present_detail(win, "Undo the last update", body,
                    subtitle="Nothing has happened yet",
                    header_end=[act])

    def _landed(result) -> None:
        rc, out, err = result
        spinner.stop()
        bar.set_visible(False)
        try:
            data = json.loads(out)
        except Exception:
            data = {}
        if not data:
            slot.append(_undo_refusal_group(
                "The undo tool did not answer.",
                (err or out or "no output").strip()[:300]
                or "Nothing was read, and nothing was changed."))
            return
        if data.get("refusal"):
            # An honest refusal: the reason, and no button. This is the
            # branch that must never grow an action — see gate 13q40.
            slot.append(_undo_refusal_group(
                data.get("headline", "Not possible here."),
                data.get("detail", "")))
            return
        plan = data.get("plan", {})
        kernel = bool(plan.get("kernel", {}).get("is_kernel"))
        slot.append(_undo_preview_body(plan, kernel))
        act.set_visible(True)
        act.connect("clicked", lambda _b: _undo_confirm(win, plan))

    sh_async(["pkexec", undo_helper(), "preview", "--json"], _landed,
             timeout=240)


def _undo_confirm(win, plan: dict) -> None:
    """One decision, in the words of what was just shown.

    The dialog restates the transaction rather than asking "are you sure?",
    because a person should be confirming a specific thing and not a mood.
    """
    kernel = bool(plan.get("kernel", {}).get("is_kernel"))
    body = ("This puts %d file%s back to how they were before “%s”.\n\n"
            "Everything you have done since that update is left alone — "
            "this is not a rollback. A restore point is taken first, so "
            "the undo can itself be undone."
            % (plan.get("files", 0),
               "" if plan.get("files", 0) == 1 else "s",
               plan.get("label") or "the last update"))
    if kernel:
        body += ("\n\nThis update touched the kernel. The startup image is "
                 "rebuilt afterwards; do not switch the machine off while "
                 "it runs.")
    dlg = Adw.MessageDialog(
        transient_for=win,
        heading="Undo this update?",
        body=body)
    dlg.add_response("cancel", "Cancel")
    dlg.add_response(UNDO_CONFIRM_RESPONSE, "Undo it")
    dlg.set_response_appearance(UNDO_CONFIRM_RESPONSE,
                                Adw.ResponseAppearance.DESTRUCTIVE)
    dlg.set_default_response("cancel")
    dlg.set_close_response("cancel")

    def _answered(_d, resp: str) -> None:
        if resp == UNDO_CONFIRM_RESPONSE:
            _undo_apply(win, plan)

    dlg.connect("response", _answered)
    dlg.present()


def _undo_apply(win, plan: dict) -> None:
    """Do it — the ONLY caller of the engine's apply, and it is reached
    only from the confirm dialog's own response branch.

    `--confirm` is passed here and nowhere else; the engine refuses without
    it (exit 17), so even a mis-wired button cannot revert anything. The
    engine then re-runs every guard against the system as it is now, takes
    the pre-undo restore point, and only then reverts — the page does not
    get to reorder that.
    """
    show_output(
        "Undo the last update",
        [undo_helper(), "apply", "--confirm"],
        win,
        subtitle="A restore point is taken first · asks for your password",
        privileged=True,
        timeout=1800)


# ──────────────────────────────────────────────────────────────────────
# POWER — battery, profiles (powerprofilesctl), CPU governor
# ──────────────────────────────────────────────────────────────────────
_UPOWER_STATE = {
    "charging": "Charging",
    "discharging": "Discharging",
    "fully-charged": "Full",
    "empty": "Empty",
    "pending-charge": "Waiting to charge",
    "pending-discharge": "Waiting to discharge",
    "unknown": "Unknown",
}


def _upower_scalar(raw):
    """Parse an upower field to float, or None when UPower said N/A."""
    if raw is None:
        return None
    s = str(raw).strip()
    if not s:
        return None
    low = s.lower().replace("%", "").strip()
    if low in ("n/a", "unknown", "(null)", "none"):
        return None
    try:
        v = float(low)
    except ValueError:
        return None
    if v < 0:
        return None
    return v


def _parse_upower_i(text: str) -> dict:
    """Battery fields GAP-913 shows. Stops at History so dump lines
    cannot become a UI."""
    out = {}
    for line in text.splitlines():
        stripped = line.strip()
        if stripped.lower().startswith("history ("):
            break
        if ":" not in line:
            continue
        key, val = line.split(":", 1)
        key = key.strip().lower()
        val = val.strip()
        if key in (
            "native-path", "vendor", "model", "state", "percentage",
            "capacity", "charge-cycles", "time to empty", "time to full",
            "charge-start-threshold", "charge-end-threshold",
            "charge-threshold-supported",
        ):
            out[key] = val
    return out


def _fmt_bat_pct(v) -> str:
    if v is None:
        return "Not reported"
    if abs(v - round(v)) < 0.05:
        return f"{int(round(v))}%"
    return f"{v:.1f}%"


def _upower_time(raw: str) -> str:
    if not raw:
        return ""
    s = raw.strip()
    t = s.lower()
    if t in ("unknown", "n/a", "(null)", ""):
        return ""
    if t.startswith("0 ") or t.startswith("0.0 "):
        return ""
    return s


class PowerPage(SectionPage):
    """Battery, power profiles, CPU governor, idle/sleep timers, lid &
    button actions, and low-battery thresholds. All edits are real:
      · powerprofilesctl       — live profile switching
      · /sys/.../cpufreq/*     — pkexec write to all cores
      · ~/.config/hypr/hypridle.conf  — regenerated from prefs
      · /etc/systemd/logind.conf.d/00-nyxus-power.conf — pkexec
      · /etc/UPower/UPower.conf — pkexec, restart upower
      · ~/.config/systemd/user/nyxus-power-autoswitch.service — auto AC/bat
    Battery health / cycles / state / time come from `upower -i` off the
    GTK thread (GAP-913). Charge limit is displayed when UPower exposes
    it. msi-ec is never written — see docs/MSI_EC_OPT_IN_2026-08-12.md.
    """
    KEY = "power"
    LOGIND_OVERRIDE = "/etc/systemd/logind.conf.d/00-nyxus-power.conf"
    HYPRIDLE_CONF = str(Path.home() / ".config/hypr/hypridle.conf")
    LID_ACTIONS = ["suspend", "lock", "hibernate", "poweroff", "ignore"]
    POWER_KEY_ACTIONS = ["suspend", "poweroff", "reboot", "lock",
                         "hibernate", "ignore"]
    IDLE_ACTIONS = ["suspend", "poweroff", "hibernate", "lock", "ignore"]
    SLEEP_PRESETS = [0, 60, 120, 300, 600, 900, 1800, 3600, 7200]

    _ICE_FOCUS = _PAL_ICE_FOCUS
    _ICE_HOVER = _PAL_ICE_HOVER
    _ICE_SEAM = _PAL_ICE_SEAM
    _CSS_INSTALLED = False

    def build(self) -> None:
        self._bat_cache = None
        self._bat_error = ""
        self._bat_gen = 0
        self._bat_busy = False
        self._bat_expect: set = set()
        self._bat_pending: dict = {}
        self._ensure_pwr_css()
        self.bat_grp = _KIT.KitGroup(
            title="Battery",
            note="Health, cycles, and charge limit from UPower")
        self.add_group(self.bat_grp)
        self.prof_grp = _KIT.KitGroup(
            title="Power profile",
            note="Live switching via powerprofilesctl, plus optional "
                        "auto-switch on AC/battery")
        self.add_group(self.prof_grp)
        self.gov_grp = _KIT.KitGroup(
            title="CPU governor",
            note="Per-core scaling strategy from /sys/devices/system/cpu")
        self.add_group(self.gov_grp)
        self.sleep_grp = _KIT.KitGroup(
            title="Screen &amp; sleep",
            note="Idle timers (managed by hypridle). 'Never' = disabled.")
        self.add_group(self.sleep_grp)
        self.lid_grp = _KIT.KitGroup(
            title="Buttons &amp; lid",
            note="Logind actions (written to /etc/systemd/logind.conf.d/"
                        "00-nyxus-power.conf via admin prompt)")
        self.add_group(self.lid_grp)
        self.low_grp = _KIT.KitGroup(
            title="Low battery",
            note="UPower thresholds for warning + critical action")
        self.add_group(self.low_grp)
        tool_specs = [
            ("powertop", "Power-consumption report",
             "powertop --dump", True, 30),
            ("tlp-stat", "TLP power-management status",
             "tlp-stat -s", False, 15),
        ]
        present = [(b, d, c, p, t) for b, d, c, p, t in tool_specs if have(b)]
        if present:
            tools = _KIT.KitGroup(title="Tools")
            self.add_group(tools)
            for bin0, desc, cmd, priv, to in present:
                tools.add(action_row(
                    f"{bin0} report", desc, "Show",
                    lambda c=cmd, t=bin0, p=priv, x=to: show_output(
                        f"{t} report", c, self.win,
                        privileged=p, timeout=x)))

        self._render()
        self.add_pill(status_pill("live", "ok"))
        self.schedule_refresh(8000, self._tick)

    def _tick(self) -> bool:
        # Battery refresh is upower -e/-i via sh_async, not sysfs on
        # this thread. Freq is a tiny sysfs read and stays here.
        self._kick_battery()
        self._render_governor_freq()
        return True

    def _render(self) -> None:
        self._render_battery()
        self._kick_battery()
        self._render_profile()
        self._render_governor()
        self._render_sleep()
        self._render_lid()
        self._render_low_battery()

    # ────────────────────────────────────────────────────────────
    # Battery (GAP-913) — UPower off the GTK thread
    # ────────────────────────────────────────────────────────────
    def _ensure_pwr_css(self) -> None:
        if PowerPage._CSS_INSTALLED:
            return
        display = Gdk.Display.get_default()
        if display is None:
            return
        ice_h, ice_f, ice_s = (
            self._ICE_HOVER, self._ICE_FOCUS, self._ICE_SEAM)

        def _rgba(h: str, a: float) -> str:
            s = h.lstrip("#")
            return (f"rgba({int(s[0:2], 16)}, {int(s[2:4], 16)}, "
                    f"{int(s[4:6], 16)}, {a})")

        css = f"""
        .nyx-pwr-row {{
            border-color: {_rgba(ice_s, 0.55)};
        }}
        .nyx-pwr-row:hover {{
            border-color: {ice_h};
        }}
        .nyx-pwr-row:focus, .nyx-pwr-row:focus-within {{
            border-color: {ice_f};
        }}
        """
        prov = Gtk.CssProvider()
        prov.load_from_data(css.encode())
        Gtk.StyleContext.add_provider_for_display(
            display, prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 3)
        PowerPage._CSS_INSTALLED = True

    def _pwr_row(self, row: Adw.ActionRow) -> Adw.ActionRow:
        row.add_css_class("nyx-pwr-row")
        return row

    @staticmethod
    def _msi_charge_locked() -> bool:
        """True when a charge-limit WRITE would be an msi-ec / MSI EC
        poke. Read-only by WIP-542 + MSI_EC_OPT_IN. Never load the
        module to answer this — existence of the sysfs dir means the
        owner already loaded it outside this build."""
        if Path("/sys/devices/platform/msi-ec").exists():
            return True
        try:
            vendor = Path("/sys/class/dmi/id/sys_vendor").read_text().lower()
        except OSError:
            return False
        return "micro-star" in vendor or vendor.startswith("msi")

    def _kick_battery(self) -> None:
        if self._bat_busy:
            return
        if not have("upower"):
            self._bat_error = (
                "UPower is not installed — not a fake 100%")
            self._bat_cache = []
            self._render_battery()
            return
        self._bat_busy = True
        self._bat_gen += 1
        gen = self._bat_gen
        sh_async(
            ["upower", "-e"],
            lambda r, g=gen: self._on_upower_e(g, r),
            timeout=4)

    def _on_upower_e(self, gen: int, result) -> None:
        if gen != self._bat_gen:
            return
        rc, out, err = result
        if rc != 0:
            self._bat_busy = False
            self._bat_error = (
                "UPower did not answer — not a fake 100%")
            self._bat_cache = []
            self._render_battery()
            return
        paths = [
            ln.strip() for ln in out.splitlines()
            if "/battery_" in ln.strip()
        ]
        # DisplayDevice is a composite and is how a desktop shows 100%.
        # line_power is the adapter. Neither is a battery.
        if not paths:
            self._bat_busy = False
            self._bat_error = ""
            self._bat_cache = []
            self._render_battery()
            return
        self._bat_expect = set(paths)
        self._bat_pending = {}
        for path in paths:
            sh_async(
                ["upower", "-i", path],
                lambda r, p=path, g=gen: self._on_upower_i(g, p, r),
                timeout=4)

    def _on_upower_i(self, gen: int, path: str, result) -> None:
        if gen != self._bat_gen:
            return
        rc, out, _ = result
        parsed = _parse_upower_i(out) if rc == 0 and out.strip() else {}
        parsed["upower_path"] = path
        self._bat_pending[path] = parsed
        if set(self._bat_pending.keys()) < self._bat_expect:
            return
        self._bat_busy = False
        self._bat_error = ""
        self._bat_cache = [
            self._bat_pending[p] for p in sorted(self._bat_expect)
        ]
        self._render_battery()

    def _render_battery(self) -> None:
        _clear_group(self.bat_grp)
        if self._bat_cache is None:
            self.bat_grp.add(self._pwr_row(empty_row(
                "Reading battery…",
                "from UPower, off this thread — not a guess")))
            return
        if self._bat_error and not self._bat_cache:
            self.bat_grp.add(self._pwr_row(empty_row(
                "No battery reading",
                self._bat_error)))
            return
        if not self._bat_cache:
            self.bat_grp.add(self._pwr_row(empty_row(
                "No battery",
                "This machine is on AC only — a desktop, a VM, or the "
                "battery is not reporting. Not a fake 100%.")))
            return
        locked = self._msi_charge_locked()
        for bat in self._bat_cache:
            self._render_one_battery(bat, locked)

    def _render_one_battery(self, bat: dict, locked: bool) -> None:
        name = (bat.get("native-path") or "Battery").strip() or "Battery"
        model = (bat.get("model") or "").strip()
        vendor = (bat.get("vendor") or "").strip()
        state_raw = (bat.get("state") or "").strip().lower()
        state = _UPOWER_STATE.get(state_raw, state_raw.replace("-", " ").title()
                                  if state_raw else "Unknown")
        charge = _upower_scalar(bat.get("percentage"))
        health = _upower_scalar(bat.get("capacity"))
        cycles = _upower_scalar(bat.get("charge-cycles"))
        t_empty = _upower_time(bat.get("time to empty") or "")
        t_full = _upower_time(bat.get("time to full") or "")

        who = name
        if model:
            who = f"{name} · {model}"
        head = Adw.ActionRow(
            title=who,
            subtitle=(f"{vendor} · {state}" if vendor else state))
        self.bat_grp.add(self._pwr_row(head))

        self.bat_grp.add(self._pwr_row(kv_row(
            "Charge", _fmt_bat_pct(charge),
            "current level from UPower")))
        self.bat_grp.add(self._pwr_row(kv_row(
            "Health", _fmt_bat_pct(health),
            "full charge vs design capacity")))
        if cycles is None:
            cyc_s, cyc_sub = "Not reported", "this pack does not expose a cycle count"
        else:
            cyc_s = str(int(cycles))
            cyc_sub = "lower is better"
        self.bat_grp.add(self._pwr_row(kv_row(
            "Cycle count", cyc_s, cyc_sub)))
        self.bat_grp.add(self._pwr_row(kv_row(
            "State", state,
            "charging, discharging, or full")))

        if t_empty and state_raw == "discharging":
            self.bat_grp.add(self._pwr_row(kv_row(
                "Time remaining", t_empty,
                "until empty — estimate")))
        elif t_full and state_raw == "charging":
            self.bat_grp.add(self._pwr_row(kv_row(
                "Time remaining", t_full,
                "until full — estimate")))

        self._render_charge_limit(name, bat, locked)

    def _render_charge_limit(self, name: str, bat: dict,
                             locked: bool) -> None:
        supported = (bat.get("charge-threshold-supported") or "").strip().lower()
        end = _upower_scalar(bat.get("charge-end-threshold"))
        start = _upower_scalar(bat.get("charge-start-threshold"))
        if supported in ("no", "false") and end is None:
            return
        if end is None and start is None and supported not in ("yes", "true"):
            return

        if end is None:
            shown = "Not reported"
        elif end <= 0:
            shown = "Not reported"
        else:
            shown = _fmt_bat_pct(end)

        bits = []
        if end is not None and end > 0:
            bits.append(f"stop at { _fmt_bat_pct(end) }")
        if start is not None and start > 0:
            bits.append(f"resume at { _fmt_bat_pct(start) }")
        fact = ", ".join(bits) if bits else "UPower lists a charge threshold"

        if locked:
            sub = (
                f"{fact}. Read-only — writing the MSI embedded controller "
                "needs owner opt-in "
                "(docs/MSI_EC_OPT_IN_2026-08-12.md)")
            self.bat_grp.add(self._pwr_row(kv_row(
                f"{name} charge limit", shown, sub)))
            return

        sysfs = Path("/sys/class/power_supply") / name / (
            "charge_control_end_threshold")
        if sysfs.exists() and end is not None and end > 0:
            self._render_charge_limit_row(name, sysfs, int(round(end)))
            return
        self.bat_grp.add(self._pwr_row(kv_row(
            f"{name} charge limit", shown, fact)))

    def _render_charge_limit_row(self, name: str, ccet_path: Path,
                                 cur: int) -> None:
        """Writeable sysfs threshold on non-MSI hardware only.

        The apply path refuses msi-ec even if this row is reached by
        mistake. Never default a missing value to 100.
        """
        if self._msi_charge_locked() or "msi-ec" in str(ccet_path):
            self.bat_grp.add(self._pwr_row(kv_row(
                f"{name} charge limit", f"{cur}%",
                "Read-only — writing the MSI embedded controller "
                "needs owner opt-in "
                "(docs/MSI_EC_OPT_IN_2026-08-12.md)")))
            return
        row = Adw.ActionRow(
            title=f"{name} charge limit",
            subtitle=f"Stop charging at {cur}% (extends battery longevity)")
        scale = Gtk.Scale.new_with_range(
            Gtk.Orientation.HORIZONTAL, 50, 100, 5)
        scale.set_value(cur)
        scale.set_size_request(180, -1)
        scale.set_draw_value(True)
        scale.set_value_pos(Gtk.PositionType.RIGHT)

        def _apply(v, p=str(ccet_path)) -> None:
            if ("msi-ec" in p
                    or Path("/sys/devices/platform/msi-ec").exists()):
                self.toast("charge limit is read-only on this machine")
                return
            sh_async(
                ["pkexec", "sh", "-c", f"echo {int(v)} > {p}"],
                lambda r: self.toast(
                    f"charge limit → {int(v)}%" if r[0] == 0
                    else "needs admin / unsupported"),
                timeout=6)

        debounced(scale, _apply, 400)
        row.add_suffix(scale)
        self.bat_grp.add(self._pwr_row(row))

    # ────────────────────────────────────────────────────────────
    # Power profile + auto-switch
    # ────────────────────────────────────────────────────────────
    def _render_profile(self) -> None:
        _clear_group(self.prof_grp)
        if not have("powerprofilesctl"):
            self.prof_grp.add(empty_row(
                "powerprofilesctl not installed",
                "Install power-profiles-daemon"))
            return
        rc, out, _ = sh(["powerprofilesctl", "get"], timeout=3)
        cur = out.strip() if rc == 0 else "?"
        # Profile picker — kit NamedCards (WIP-651): one card per profile,
        # the machine name as the mono slug, the ring on the active one.
        # Same powerprofilesctl call, same re-render, as the old pill row.
        grid = _KIT.CardGrid(max_per_line=3, min_per_line=2)
        for p, label, note in (
            ("power-saver", "Power saver",
             "coolest and quietest · longest battery"),
            ("balanced", "Balanced",
             "the everyday default"),
            ("performance", "Performance",
             "fastest · uses the most power"),
        ):
            card = _KIT.NamedCard(label, note=note, slug=p, value=p)
            grid.add_card(card, lambda _b, p=p: sh_async(
                ["powerprofilesctl", "set", p],
                lambda r: (self.toast(
                    f"profile → {p}" if r[0] == 0 else "failed"),
                    self._render_profile()),
                timeout=3))
        grid.select_value(cur)
        self.prof_grp.add(_KIT.grid_row(grid))

        prefs = load_prefs()
        autosw = bool(prefs.get("power", {}).get("auto_profile", False))
        sw_row = Adw.ActionRow(
            title="Auto-switch on AC / battery",
            subtitle="performance on AC, power-saver on battery "
                     "(via systemd --user service)")
        sw = Gtk.Switch()
        sw.set_active(autosw)
        sw.set_valign(Gtk.Align.CENTER)
        sw.connect("notify::active", self._on_auto_profile_toggled)
        sw_row.add_suffix(sw)
        self.prof_grp.add(sw_row)

    def _on_auto_profile_toggled(self, sw, _p) -> None:
        prefs = load_prefs()
        prefs.setdefault("power", {})["auto_profile"] = sw.get_active()
        save_prefs(prefs)
        self._sync_auto_profile_hook()
        self.toast("auto-switch " + ("on" if sw.get_active() else "off"))

    def _sync_auto_profile_hook(self) -> None:
        unit_dir = Path.home() / ".config/systemd/user"
        unit_dir.mkdir(parents=True, exist_ok=True)
        unit = unit_dir / "nyxus-power-autoswitch.service"
        prefs = load_prefs()
        enabled = bool(prefs.get("power", {}).get("auto_profile", False))
        if enabled:
            unit.write_text(textwrap.dedent("""\
                [Unit]
                Description=NYXUS auto power profile switcher (AC/battery)
                After=graphical-session.target

                [Service]
                Type=simple
                ExecStart=/bin/sh -c 'while sleep 15; do ac=$(cat /sys/class/power_supply/A*/online 2>/dev/null | head -1); want=power-saver; [ "$ac" = "1" ] && want=performance; cur=$(powerprofilesctl get 2>/dev/null); [ -n "$cur" ] && [ "$cur" != "$want" ] && powerprofilesctl set "$want" 2>/dev/null || true; done'
                Restart=on-failure
                RestartSec=10

                [Install]
                WantedBy=default.target
                """))
            sh_async(
                ["systemctl", "--user", "daemon-reload"],
                lambda _r: sh_async(
                    ["systemctl", "--user", "enable", "--now",
                     "nyxus-power-autoswitch.service"],
                    None, timeout=4),
                timeout=4)
        else:
            sh_async(
                ["systemctl", "--user", "disable", "--now",
                 "nyxus-power-autoswitch.service"],
                lambda _r: None, timeout=4)
            try:
                unit.unlink()
            except FileNotFoundError:
                pass

    # ────────────────────────────────────────────────────────────
    # CPU governor
    # ────────────────────────────────────────────────────────────
    def _render_governor(self) -> None:
        _clear_group(self.gov_grp)
        gp = Path("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor")
        ap = Path("/sys/devices/system/cpu/cpu0/cpufreq/"
                  "scaling_available_governors")
        if not gp.exists():
            self.gov_grp.add(empty_row(
                "cpufreq not available",
                "This CPU/kernel does not expose scaling governors"))
            return
        try:
            cur = gp.read_text().strip()
            avail = ap.read_text().split() if ap.exists() else [cur]
        except Exception:
            cur, avail = "?", []
        self.gov_grp.add(Adw.ActionRow(
            title="Current governor", subtitle=cur))
        self._freq_row = Adw.ActionRow(
            title="cpu0 frequency", subtitle="reading…")
        self.gov_grp.add(self._freq_row)
        self._render_governor_freq()
        # Governor picker — kit NamedCards (WIP-651): one card per
        # available governor, the sysfs name as the mono slug, the ring
        # on the active one. Same pkexec all-cores write as before.
        grid = _KIT.CardGrid(max_per_line=4, min_per_line=2)
        for g in avail:
            card = _KIT.NamedCard(
                g.capitalize(), slug=g, value=g,
                note="active" if g == cur
                else "click to switch (requires admin)")
            grid.add_card(card, lambda _b, g=g: sh_async(
                ["pkexec", "sh", "-c",
                 f"for f in /sys/devices/system/cpu/cpu*/cpufreq/"
                 f"scaling_governor; do echo {g} > $f; done"],
                lambda r: (self.toast(
                    f"governor → {g}" if r[0] == 0 else "needs admin"),
                    self._render_governor()),
                timeout=10))
        grid.select_value(cur)
        self.gov_grp.add(_KIT.grid_row(grid))

    def _render_governor_freq(self) -> None:
        if not hasattr(self, "_freq_row"):
            return
        fp = Path("/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq")
        if fp.exists():
            try:
                f = int(fp.read_text().strip())
                self._freq_row.set_subtitle(f"{f//1000} MHz")
                return
            except Exception:
                pass
        self._freq_row.set_subtitle("unavailable")

    # ────────────────────────────────────────────────────────────
    # Screen & sleep (hypridle, NYXUS-managed)
    # ────────────────────────────────────────────────────────────
    def _hypridle_prefs(self) -> dict:
        return hypridle_prefs()

    def _render_sleep(self) -> None:
        _clear_group(self.sleep_grp)
        p = self._hypridle_prefs()

        # Screensaver on/off drives whether the idle-glass + urban-alien saver
        # stages are emitted at all. When off, "Dim screen after" becomes the
        # visible idle behaviour; when on, the saver stage does the dimming.
        saver_row = Adw.SwitchRow(
            title="Show the NYXUS screensaver when idle",
            subtitle="urban-alien saver over a dimmed screen "
                     "(off = just dim the screen)")
        saver_row.set_active(bool(int(p.get("saver_on", 1))))
        saver_row.connect("notify::active", self._on_saver_toggle)
        self.sleep_grp.add(saver_row)

        timers = [("saver_secs", "Show screensaver after",
                   "dim + the NYXUS screensaver")] if int(p.get("saver_on", 1)) \
            else [("dim_secs", "Dim screen after",
                   "lower brightness while still showing the screen")]
        timers += [
            ("lock_secs",        "Lock screen after",
             "show the lockscreen (you can keep working)"),
            ("screen_secs",      "Turn off screen after",
             "DPMS off — display sleeps but session continues"),
            ("suspend_secs",     "Suspend after (on battery)",
             "system suspends to RAM"),
            ("suspend_ac_secs",  "Suspend after (on AC)",
             "system suspends while plugged in"),
        ]
        for key, title, sub in timers:
            cur = int(p.get(key, 0))
            self.sleep_grp.add(self._duration_row(title, sub, cur, key))

    def _on_saver_toggle(self, row: Adw.SwitchRow, _ps) -> None:
        prefs = load_prefs()
        prefs.setdefault("power", {})["saver_on"] = 1 if row.get_active() else 0
        save_prefs(prefs)
        self._regenerate_hypridle()
        self._render_sleep()   # swap the saver-timer row for the dim-timer row

    def _duration_row(self, title: str, sub: str, cur_secs: int,
                      pref_key: str) -> Adw.ActionRow:
        row = Adw.ActionRow(title=title, subtitle=sub)
        try:
            idx = self.SLEEP_PRESETS.index(cur_secs)
        except ValueError:
            idx = min(range(len(self.SLEEP_PRESETS)),
                      key=lambda i: abs(self.SLEEP_PRESETS[i] - cur_secs))
        labels = [self._fmt_secs(s) for s in self.SLEEP_PRESETS]
        dd = Gtk.DropDown.new_from_strings(labels)
        dd.set_selected(idx)
        dd.set_valign(Gtk.Align.CENTER)
        dd.connect("notify::selected",
                   lambda d, _p, k=pref_key: self._on_duration_changed(d, k))
        row.add_suffix(dd)
        return row

    @staticmethod
    def _fmt_secs(s: int) -> str:
        if s == 0:
            return "Never"
        if s < 60:
            return f"{s}s"
        if s < 3600:
            return f"{s // 60} min"
        return f"{s // 3600} h"

    def _on_duration_changed(self, dd, pref_key: str) -> None:
        idx = dd.get_selected()
        if idx < 0 or idx >= len(self.SLEEP_PRESETS):
            return
        secs = self.SLEEP_PRESETS[idx]
        prefs = load_prefs()
        prefs.setdefault("power", {})[pref_key] = secs
        save_prefs(prefs)
        self._regenerate_hypridle()
        self.toast(f"{pref_key.replace('_', ' ')} → {self._fmt_secs(secs)}")

    def _regenerate_hypridle(self) -> None:
        """Rewrite hypridle.conf from prefs. Delegates to the shared writer so
        Settings ▸ Screensaver and Settings ▸ Power can never disagree."""
        if not regenerate_hypridle():
            self.toast("hypridle write failed")

    # ────────────────────────────────────────────────────────────
    # Buttons & lid (logind override)
    # ────────────────────────────────────────────────────────────
    def _logind_overrides(self) -> dict:
        try:
            txt = Path(self.LOGIND_OVERRIDE).read_text()
        except Exception:
            return {}
        out = {}
        for line in txt.splitlines():
            line = line.strip()
            if not line or line.startswith("#") or line.startswith("["):
                continue
            if "=" in line:
                k, v = line.split("=", 1)
                out[k.strip()] = v.strip()
        return out

    def _write_logind_overrides(self, updates: dict, on_done=None) -> None:
        cur = self._logind_overrides()
        cur.update(updates)
        cur = {k: v for k, v in cur.items() if v}  # strip empty → falls back
        body = ("# nyxus-managed: written by Settings → Power\n"
                "[Login]\n"
                + "\n".join(f"{k}={v}" for k, v in sorted(cur.items()))
                + "\n")
        cmd = ["pkexec", "sh", "-c",
               f"mkdir -p /etc/systemd/logind.conf.d && "
               f"cat > {self.LOGIND_OVERRIDE} <<'NYXUS_EOF'\n{body}NYXUS_EOF\n"
               f"systemctl kill -s HUP systemd-logind 2>/dev/null || true"]
        sh_async(cmd, on_done, timeout=8)

    def _render_lid(self) -> None:
        _clear_group(self.lid_grp)
        cur = self._logind_overrides()
        rows = (
            ("HandleLidSwitch", "When lid closes (on battery)",
             "system action when laptop lid is closed",
             self.LID_ACTIONS),
            ("HandleLidSwitchExternalPower", "When lid closes (on AC)",
             "system action when lid closed while plugged in",
             self.LID_ACTIONS),
            ("HandleLidSwitchDocked", "When lid closes (docked)",
             "system action when an external monitor is connected",
             self.LID_ACTIONS),
            ("HandlePowerKey", "Power button",
             "system action on a short press of the power key",
             self.POWER_KEY_ACTIONS),
            ("IdleAction", "After idle (logind fallback)",
             "fired only if hypridle isn't already handling it",
             self.IDLE_ACTIONS),
        )
        for key, title, sub, options in rows:
            current = cur.get(key, "")
            row = Adw.ActionRow(title=title, subtitle=sub)
            labels = ["(system default)"] + options
            dd = Gtk.DropDown.new_from_strings(labels)
            try:
                sel = labels.index(current) if current else 0
            except ValueError:
                sel = 0
            dd.set_selected(sel)
            dd.set_valign(Gtk.Align.CENTER)
            dd.connect(
                "notify::selected",
                lambda d, _p, k=key, ls=labels:
                    self._on_lid_changed(d, k, ls))
            row.add_suffix(dd)
            self.lid_grp.add(row)

        sec_row = Adw.ActionRow(
            title="Logind idle timeout",
            subtitle="when to fire the action above (e.g. 30min, 1h, 0 = off)")
        entry = Gtk.Entry()
        entry.set_text(cur.get("IdleActionSec", ""))
        entry.set_placeholder_text("e.g. 30min")
        entry.set_valign(Gtk.Align.CENTER)
        entry.set_size_request(120, -1)
        entry.connect("activate", self._on_idle_sec_set)
        sec_row.add_suffix(entry)
        self.lid_grp.add(sec_row)

    def _on_lid_changed(self, dd, key: str, labels: list) -> None:
        idx = dd.get_selected()
        val = labels[idx] if 0 <= idx < len(labels) else ""
        if val == "(system default)":
            val = ""
        self._write_logind_overrides(
            {key: val},
            lambda r: self.toast(
                f"{key} → {val or 'default'}" if r[0] == 0
                else "needs admin / write failed"))

    def _on_idle_sec_set(self, entry) -> None:
        val = entry.get_text().strip()
        self._write_logind_overrides(
            {"IdleActionSec": val},
            lambda r: self.toast(
                f"idle timeout → {val or 'default'}" if r[0] == 0
                else "needs admin / write failed"))

    # ────────────────────────────────────────────────────────────
    # Low battery (UPower)
    # ────────────────────────────────────────────────────────────
    def _render_low_battery(self) -> None:
        _clear_group(self.low_grp)
        if not have("upower"):
            self.low_grp.add(empty_row(
                "upower not installed",
                "Install upower for low-battery actions"))
            return
        prefs = load_prefs().get("power", {})
        thr = int(prefs.get("low_pct", 15))
        crit = int(prefs.get("crit_pct", 5))
        action = prefs.get("crit_action", "Suspend")

        thr_row = Adw.ActionRow(
            title="Warn at battery level",
            subtitle="show a notification when battery falls below this")
        scale = Gtk.Scale.new_with_range(
            Gtk.Orientation.HORIZONTAL, 5, 50, 5)
        scale.set_value(thr)
        scale.set_size_request(180, -1)
        scale.set_draw_value(True)
        scale.set_value_pos(Gtk.PositionType.RIGHT)
        debounced(scale,
                  lambda v: self._set_low_pref("low_pct", int(v)), 400)
        thr_row.add_suffix(scale)
        self.low_grp.add(thr_row)

        crit_row = Adw.ActionRow(
            title="Critical at battery level",
            subtitle="trigger action below when battery falls to this")
        cscale = Gtk.Scale.new_with_range(
            Gtk.Orientation.HORIZONTAL, 1, 20, 1)
        cscale.set_value(crit)
        cscale.set_size_request(180, -1)
        cscale.set_draw_value(True)
        cscale.set_value_pos(Gtk.PositionType.RIGHT)
        debounced(cscale,
                  lambda v: self._set_low_pref("crit_pct", int(v)), 400)
        crit_row.add_suffix(cscale)
        self.low_grp.add(crit_row)

        action_row_w = Adw.ActionRow(
            title="At critical level",
            subtitle="written to /etc/UPower/UPower.conf via admin prompt")
        opts = ["Suspend", "Hibernate", "PowerOff", "Ignore"]
        dd = Gtk.DropDown.new_from_strings(opts)
        try:
            dd.set_selected(opts.index(action))
        except ValueError:
            dd.set_selected(0)
        dd.set_valign(Gtk.Align.CENTER)
        dd.connect("notify::selected",
                   lambda d, _p, o=opts: self._on_crit_action(d, o))
        action_row_w.add_suffix(dd)
        self.low_grp.add(action_row_w)

    def _set_low_pref(self, key: str, val) -> None:
        prefs = load_prefs()
        prefs.setdefault("power", {})[key] = val
        save_prefs(prefs)
        self._sync_upower_conf()

    def _on_crit_action(self, dd, opts: list) -> None:
        idx = dd.get_selected()
        if 0 <= idx < len(opts):
            self._set_low_pref("crit_action", opts[idx])
            self.toast(f"critical action → {opts[idx]}")

    def _sync_upower_conf(self) -> None:
        prefs = load_prefs().get("power", {})
        thr = int(prefs.get("low_pct", 15))
        crit = int(prefs.get("crit_pct", 5))
        action = prefs.get("crit_action", "Suspend")
        body = textwrap.dedent(f"""\
            # nyxus-managed: written by Settings → Power
            [UPower]
            PercentageLow={thr}
            PercentageCritical={crit}
            PercentageAction={max(crit - 2, 1)}
            CriticalPowerAction={action}
            """)
        cmd = ["pkexec", "sh", "-c",
               f"cat > /etc/UPower/UPower.conf <<'NYXUS_EOF'\n{body}"
               f"NYXUS_EOF\nsystemctl restart upower 2>/dev/null || true"]
        sh_async(cmd, lambda r: self.toast(
            "UPower updated" if r[0] == 0
            else "UPower write failed (admin?)"), timeout=8)


# ──────────────────────────────────────────────────────────────────────
# PRIVACY — hardware presence, indicators, telemetry audit
# ──────────────────────────────────────────────────────────────────────
class PrivacyPage(SectionPage):
    """Capture hardware audit + live recording watch + location service
    control + recent-activity clearing + telemetry audit + NYXUS data
    transparency. All controls are real:
      · pkexec systemctl       — toggle/mask geoclue
      · ~/.local/share/recently-used.xbel — clear recent files
      · ~/.bash_history, ~/.zsh_history — clear shell history
      · ~/.cache/thumbnails/   — clear thumbnail cache
      · NYXUS prefs            — crash-report opt-in (own-controlled)
    """
    KEY = "privacy"

    def build(self) -> None:
        self.hw_grp = _KIT.KitGroup(
            title="Capture hardware",
            note="Devices that CAN see/hear you when an app uses them")
        self.add_group(self.hw_grp)
        self.active_grp = _KIT.KitGroup(
            title="Active right now",
            note="Apps currently holding a microphone or camera stream")
        self.add_group(self.active_grp)
        self.loc_grp = _KIT.KitGroup(
            title="Location services",
            note="GeoClue exposes location data to D-Bus consumers. "
                        "Mask to fully prevent it from ever starting.")
        self.add_group(self.loc_grp)
        self.activity_grp = _KIT.KitGroup(
            title="Activity &amp; history",
            note="Clear traces of what you've done on this system")
        self.add_group(self.activity_grp)
        self.idx_grp = _KIT.KitGroup(
            title="File indexing",
            note="Background indexers that catalog your files for search")
        self.add_group(self.idx_grp)
        self.tel_grp = _KIT.KitGroup(
            title="Telemetry &amp; opt-outs",
            note="NYXUS ships zero telemetry. These show third-party "
                        "env-var opt-outs.")
        self.add_group(self.tel_grp)
        self.data_grp = _KIT.KitGroup(
            title="NYXUS data",
            note="What NYXUS itself stores about you, and where")
        self.add_group(self.data_grp)

        self._render()
        self.schedule_refresh(5000, self._tick)

    def _tick(self) -> bool:
        # Capture watch + activity sizes change frequently.
        self._render_active()
        self._render_activity()
        return True

    def _render(self) -> None:
        self._render_hw()
        self._render_active()
        self._render_location()
        self._render_activity()
        self._render_indexing()
        self._render_telemetry()
        self._render_nyxus_data()
        self.clear_pills()
        cams_n = len(self._enumerate_cameras())
        mics_n = len(self._enumerate_microphones())
        self.add_pill(status_pill(f"{cams_n} cam · {mics_n} mic",
                                  "ok" if cams_n + mics_n > 0 else "warn"))

    # ── Hardware ─────────────────────────────────────────────
    def _enumerate_cameras(self) -> list:
        return sorted(Path("/dev").glob("video*"))

    def _enumerate_microphones(self) -> list:
        mics = []
        if have("pactl"):
            rc, out, _ = sh(["pactl", "list", "sources", "short"], timeout=3)
            for line in out.splitlines():
                parts = line.split("\t")
                if len(parts) >= 2 and ".monitor" not in parts[1]:
                    mics.append(parts[1])
        return mics

    def _render_hw(self) -> None:
        _clear_group(self.hw_grp)
        cams = self._enumerate_cameras()
        mics = self._enumerate_microphones()
        self.hw_grp.add(kv_row("Cameras",
                               f"{len(cams)} device(s)" if cams
                               else "none detected"))
        for c in cams:
            self.hw_grp.add(kv_row(f"  {c.name}", str(c)))
        self.hw_grp.add(kv_row("Microphones",
                               f"{len(mics)} input(s)" if mics
                               else "none detected"))
        for m in mics:
            self.hw_grp.add(kv_row("  source", m[:60]))

    # ── Active capture ───────────────────────────────────────
    def _render_active(self) -> None:
        _clear_group(self.active_grp)
        cams = self._enumerate_cameras()
        active_audio = set()
        active_video = []
        if have("pw-dump"):
            rc, out, _ = sh(["pw-dump"], timeout=4)
            try:
                data = json.loads(out) if out.strip() else []
                for node in data:
                    info = node.get("info", {}) or {}
                    props = info.get("props", {}) or {}
                    state = info.get("state", "")
                    media = props.get("media.class", "")
                    name = (props.get("application.name")
                            or props.get("node.name") or "")
                    if (state == "running" and name
                            and ("Stream/Input" in media)):
                        active_audio.add(name)
            except Exception:
                pass
        elif have("pw-cli"):
            rc, out, _ = sh(["pw-cli", "ls", "Node"], timeout=4)
            for m in re.finditer(
                    r'application\.name\s*=\s*"([^"]+)".*?'
                    r'media\.class\s*=\s*"Stream/Input/Audio"',
                    out, re.DOTALL):
                active_audio.add(m.group(1))
        if have("fuser"):
            for c in cams:
                rc, out, _ = sh(["fuser", str(c)], timeout=2)
                if rc == 0 and out.strip():
                    active_video.append(c.name)
        if active_video:
            for v in active_video:
                row = Adw.ActionRow(title=f"📹 {v}",
                                    subtitle="camera in use right now")
                row.add_css_class("nyx-warn-row")
                self.active_grp.add(row)
        if active_audio:
            for a in sorted(active_audio)[:15]:
                row = Adw.ActionRow(title=f"🎤 {a}",
                                    subtitle="audio input client")
                self.active_grp.add(row)
        if not active_video and not active_audio:
            self.active_grp.add(empty_row(
                "No active capture detected",
                "Nothing is recording you right now"))

    # ── Location ─────────────────────────────────────────────
    def _render_location(self) -> None:
        _clear_group(self.loc_grp)
        rc1, st_active, _   = sh(["systemctl", "is-active",
                                  "geoclue.service"], timeout=2)
        rc2, st_enabled, _  = sh(["systemctl", "is-enabled",
                                  "geoclue.service"], timeout=2)
        active = st_active.strip()
        enabled = st_enabled.strip()
        is_masked = (enabled == "masked")
        self.loc_grp.add(kv_row("Service status", active or "?"))
        self.loc_grp.add(kv_row("Boot state", enabled or "?"))

        master_row = Adw.ActionRow(
            title="Location services",
            subtitle="master switch — when off, no app can see your location")
        sw = Gtk.Switch()
        sw.set_valign(Gtk.Align.CENTER)
        sw.set_active(active == "active" and not is_masked)
        sw.connect("notify::active", self._on_location_toggled)
        master_row.add_suffix(sw)
        self.loc_grp.add(master_row)

        if is_masked:
            self.loc_grp.add(action_row(
                "Unmask geoclue",
                "Currently masked — even apps that ask cannot start it.",
                "Unmask",
                lambda: sh_async(
                    ["pkexec", "systemctl", "unmask", "geoclue.service"],
                    lambda r: (self.toast(
                        "unmasked" if r[0] == 0 else "needs admin"),
                        self._render_location()),
                    timeout=10)))
        else:
            self.loc_grp.add(action_row(
                "Mask geoclue (strongest)",
                "Prevents any app from ever starting the location service",
                "Mask",
                lambda: sh_async(
                    ["pkexec", "systemctl", "mask", "geoclue.service"],
                    lambda r: (self.toast(
                        "masked" if r[0] == 0 else "needs admin"),
                        self._render_location()),
                    timeout=10),
                css="nyx-pill-warn"))

    def _on_location_toggled(self, sw, _p) -> None:
        wanted = sw.get_active()
        cmd = ["pkexec", "systemctl",
               "enable" if wanted else "disable",
               "--now", "geoclue.service"]
        sh_async(cmd,
                 lambda r: (self.toast(
                     "location " + ("on" if wanted else "off")
                     if r[0] == 0 else "needs admin"),
                     self._render_location()),
                 timeout=10)

    # ── Activity & history ───────────────────────────────────
    def _render_activity(self) -> None:
        _clear_group(self.activity_grp)
        home = Path.home()

        # Recent files (GTK + Adw apps)
        xbel = home / ".local/share/recently-used.xbel"
        recent_n = 0
        if xbel.exists():
            try:
                recent_n = xbel.read_text(errors="ignore").count("<bookmark ")
            except Exception:
                pass
        recent_row = Adw.ActionRow(
            title="Recent files",
            subtitle=f"{recent_n} entries in recently-used.xbel")
        if recent_n > 0:
            btn = Gtk.Button(label="Clear")
            btn.add_css_class("nyx-pill-warn")
            btn.set_valign(Gtk.Align.CENTER)
            btn.connect("clicked", lambda _b: self._clear_path(
                xbel, "recent files cleared"))
            recent_row.add_suffix(btn)
        self.activity_grp.add(recent_row)

        # Shell history
        for hist_name, label in (("bash_history", "Bash history"),
                                 ("zsh_history",  "Zsh history"),
                                 ("python_history", "Python REPL history")):
            p = home / f".{hist_name}"
            if p.exists():
                try:
                    n = sum(1 for _ in p.open(errors="ignore"))
                except Exception:
                    n = 0
                row = Adw.ActionRow(
                    title=label, subtitle=f"{n} lines in ~/.{hist_name}")
                if n > 0:
                    btn = Gtk.Button(label="Clear")
                    btn.add_css_class("nyx-pill-warn")
                    btn.set_valign(Gtk.Align.CENTER)
                    btn.connect("clicked", lambda _b, pp=p, ll=label:
                                self._clear_path(pp, f"{ll.lower()} cleared"))
                    row.add_suffix(btn)
                self.activity_grp.add(row)

        # Thumbnail cache
        thumb = home / ".cache/thumbnails"
        thumb_size = self._dir_size(thumb)
        thumb_row = Adw.ActionRow(
            title="Thumbnail cache",
            subtitle=f"{self._fmt_bytes(thumb_size)} in ~/.cache/thumbnails")
        if thumb_size > 0:
            btn = Gtk.Button(label="Clear")
            btn.add_css_class("nyx-pill-warn")
            btn.set_valign(Gtk.Align.CENTER)
            btn.connect("clicked", lambda _b: self._clear_dir(
                thumb, "thumbnail cache cleared"))
            thumb_row.add_suffix(btn)
        self.activity_grp.add(thumb_row)

        # Trash
        trash = home / ".local/share/Trash/files"
        if trash.exists():
            try:
                n = len(list(trash.iterdir()))
            except Exception:
                n = 0
            trash_row = Adw.ActionRow(
                title="Trash", subtitle=f"{n} item(s)")
            if n > 0:
                btn = Gtk.Button(label="Empty")
                btn.add_css_class("nyx-pill-warn")
                btn.set_valign(Gtk.Align.CENTER)
                btn.connect("clicked", lambda _b: sh_async(
                    ["sh", "-c", "gio trash --empty 2>/dev/null || "
                     "rm -rf ~/.local/share/Trash/files/* "
                     "~/.local/share/Trash/info/*"],
                    lambda r: (self.toast("trash emptied"),
                               self._render_activity()),
                    timeout=10))
                trash_row.add_suffix(btn)
            self.activity_grp.add(trash_row)

    def _clear_path(self, p: Path, msg: str) -> None:
        try:
            p.write_text("")
            self.toast(msg)
            self._render_activity()
        except Exception as e:
            self.toast(f"failed: {e}")

    def _clear_dir(self, p: Path, msg: str) -> None:
        if not p.exists():
            return
        sh_async(
            ["sh", "-c", f"rm -rf {str(p)}/*"],
            lambda r: (self.toast(msg if r[0] == 0 else "failed"),
                       self._render_activity()),
            timeout=10)

    @staticmethod
    def _dir_size(p: Path) -> int:
        if not p.exists():
            return 0
        total = 0
        try:
            for f in p.rglob("*"):
                if f.is_file():
                    try:
                        total += f.stat().st_size
                    except Exception:
                        pass
        except Exception:
            pass
        return total

    @staticmethod
    def _fmt_bytes(n: int) -> str:
        for unit in ("B", "KB", "MB", "GB", "TB"):
            if n < 1024:
                return f"{n:.1f} {unit}" if unit != "B" else f"{n} B"
            n /= 1024
        return f"{n:.1f} PB"

    # ── File indexing ────────────────────────────────────────
    def _render_indexing(self) -> None:
        _clear_group(self.idx_grp)
        any_indexer = False
        if have("tracker3"):
            any_indexer = True
            rc, out, _ = sh(["tracker3", "status"], timeout=3)
            self.idx_grp.add(kv_row("Tracker", out.split("\n")[0][:60]
                                    if out.strip() else "running"))
            self.idx_grp.add(action_row(
                "Pause indexing",
                "Stops Tracker from scanning new files",
                "Pause",
                lambda: sh_async(
                    ["tracker3", "daemon", "--pause", "nyxus-settings"],
                    lambda r: self.toast("paused" if r[0] == 0
                                         else "failed"),
                    timeout=4)))
            self.idx_grp.add(action_row(
                "Reset Tracker database",
                "Wipes the index — Tracker re-scans from scratch",
                "Reset",
                lambda: sh_async(
                    ["tracker3", "reset", "--filesystem"],
                    lambda r: self.toast("reset" if r[0] == 0
                                         else "failed"),
                    timeout=15),
                css="nyx-pill-warn"))
        if have("baloo_file") or have("balooctl"):
            any_indexer = True
            rc, out, _ = sh(["balooctl", "status"], timeout=3)
            self.idx_grp.add(kv_row("Baloo", out.split("\n")[0][:60]
                                    if out.strip() else "present"))
            self.idx_grp.add(action_row(
                "Disable Baloo",
                "Stops KDE file indexer permanently",
                "Disable",
                lambda: sh_async(
                    ["balooctl", "disable"],
                    lambda r: self.toast("disabled" if r[0] == 0
                                         else "failed"),
                    timeout=4)))
        if not any_indexer:
            self.idx_grp.add(empty_row(
                "No file indexer installed",
                "NYXUS does not ship one by default — searches are live"))

    # ── Telemetry audit ──────────────────────────────────────
    def _render_telemetry(self) -> None:
        _clear_group(self.tel_grp)
        for var, on_val in (("DO_NOT_TRACK",                "1"),
                            ("DOTNET_CLI_TELEMETRY_OPTOUT", "1"),
                            ("HOMEBREW_NO_ANALYTICS",       "1"),
                            ("NEXT_TELEMETRY_DISABLED",     "1"),
                            ("GATSBY_TELEMETRY_DISABLED",   "1"),
                            ("VUE_CLI_TELEMETRY_DISABLED",  "1"),
                            ("AZURE_CORE_COLLECT_TELEMETRY","0"),
                            ("POWERSHELL_TELEMETRY_OPTOUT", "1")):
            v = os.environ.get(var, "")
            ok = (v == on_val)
            self.tel_grp.add(kv_row(
                var, "opted out ✓" if ok else f"unset ({v or '∅'})"))

        # NYXUS-managed: write a profile.d snippet that exports them all
        self.tel_grp.add(action_row(
            "Apply all opt-outs system-wide",
            "Writes /etc/profile.d/nyxus-no-telemetry.sh (admin prompt)",
            "Apply",
            lambda: self._apply_no_telemetry()))

    def _apply_no_telemetry(self) -> None:
        body = textwrap.dedent("""\
            # nyxus-managed: third-party telemetry opt-outs
            export DO_NOT_TRACK=1
            export DOTNET_CLI_TELEMETRY_OPTOUT=1
            export HOMEBREW_NO_ANALYTICS=1
            export NEXT_TELEMETRY_DISABLED=1
            export GATSBY_TELEMETRY_DISABLED=1
            export VUE_CLI_TELEMETRY_DISABLED=1
            export AZURE_CORE_COLLECT_TELEMETRY=0
            export POWERSHELL_TELEMETRY_OPTOUT=1
            """)
        sh_async(
            ["pkexec", "sh", "-c",
             "cat > /etc/profile.d/nyxus-no-telemetry.sh "
             "<<'NYXUS_EOF'\n" + body + "NYXUS_EOF\n"
             "chmod 0644 /etc/profile.d/nyxus-no-telemetry.sh"],
            lambda r: self.toast(
                "applied — log out and back in to take effect"
                if r[0] == 0 else "needs admin"),
            timeout=8)

    # ── NYXUS data transparency ──────────────────────────────
    def _render_nyxus_data(self) -> None:
        _clear_group(self.data_grp)
        # Confirm zero NYXUS analytics
        zero_row = Adw.ActionRow(
            title="NYXUS analytics",
            subtitle="NYXUS sends nothing about you to anyone, ever")
        zero = Gtk.Label(label="✓ none")
        zero.add_css_class("nyx-kv-value")
        zero_row.add_suffix(zero)
        self.data_grp.add(zero_row)

        # Where NYXUS stores its data
        data_dirs = [
            ("~/.config/nyxus",        "settings + per-app prefs"),
            ("~/.local/share/nyxus",   "stickies, notes, app data"),
            ("~/.cache/nyxus",         "thumbnails, runtime cache"),
        ]
        for path_s, desc in data_dirs:
            p = Path(path_s.replace("~", str(Path.home())))
            sz = self._dir_size(p) if p.exists() else 0
            row = Adw.ActionRow(
                title=path_s, subtitle=desc)
            val = Gtk.Label(label=self._fmt_bytes(sz)
                            if p.exists() else "(not created)")
            val.add_css_class("nyx-kv-value")
            row.add_suffix(val)
            if p.exists() and have("xdg-open"):
                btn = Gtk.Button(label="Open")
                btn.add_css_class("nyx-pill")
                btn.set_valign(Gtk.Align.CENTER)
                btn.connect("clicked", lambda _b, pp=p:
                            fire_and_forget(f"xdg-open {pp}"))
                row.add_suffix(btn)
            self.data_grp.add(row)

        # Crash reporter opt-in (NYXUS-controlled)
        prefs = load_prefs()
        crash_optin = bool(prefs.get("privacy", {}).get("crash_optin", False))
        crash_row = Adw.ActionRow(
            title="Send crash logs to me",
            subtitle="OFF by default. When ON, nyxus_error.py uploads "
                     "anonymized stack traces. Off = nothing leaves your "
                     "machine.")
        sw = Gtk.Switch()
        sw.set_valign(Gtk.Align.CENTER)
        sw.set_active(crash_optin)
        sw.connect("notify::active", self._on_crash_optin)
        crash_row.add_suffix(sw)
        self.data_grp.add(crash_row)
        # Quick launcher to the crash-report viewer UI
        self.data_grp.add(action_row(
            "Open crash report viewer",
            "List, inspect and submit captured coredumps "
            "(nyxus-crash-report)",
            "Open",
            lambda: fire_and_forget("nyxus-crash-report")))

    def _on_crash_optin(self, sw, _p) -> None:
        prefs = load_prefs()
        prefs.setdefault("privacy", {})["crash_optin"] = sw.get_active()
        save_prefs(prefs)
        self.toast("crash reports " + ("on" if sw.get_active() else "off"))


# ──────────────────────────────────────────────────────────────────────
# APPS — installed count, default mime apps, autostart
# ──────────────────────────────────────────────────────────────────────
class AppsPage(SectionPage):
    STANDARD_KEYBIND_TOKENS = ["rofi", "drun", "nyxus-store",
                                "nyxus_launcher"]
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("Open user .desktop folder",
         "~/.local/share/applications/",
         "Open",
         lambda: fire_and_forget(
             "xdg-open ~/.local/share/applications")),
        ("Rebuild xdg-mime cache",
         "update-desktop-database ~/.local/share/applications",
         "Rebuild",
         lambda: sh_async(
             ["update-desktop-database",
              str(Path.home() / ".local/share/applications")],
             lambda r: None, timeout=6)),
    ]
    """Installed GUI apps + default-app picker + autostart + Flatpak.
    All controls are real:
      · pkexec pacman -Rns <pkg>     — uninstall native apps
      · flatpak uninstall <ref>      — uninstall flatpaks
      · xdg-mime default <d> <mime>  — set per-mime default app
      · ~/.config/autostart/*.desktop — add/remove startup entries
    """
    KEY = "apps"

    # Glacier ice for the default-apps tiles (GAP-916). Same rungs as the
    # dressed GTK apps — theme/accent.json `_paint_layers.glacier`, so
    # 13q11 accepts them. Hover glacier[5], focus glacier[0].
    _ICE_FOCUS = _PAL_ICE_FOCUS
    _ICE_HOVER = _PAL_ICE_HOVER
    _ICE_SEAM = _PAL_ICE_SEAM

    # One tile per kind a person recognises. Image owns png+jpeg; Audio
    # owns flac+mpeg. Changing a tile still runs xdg-mime default for
    # every MIME in the tuple so mimeapps.list stays complete.
    DEFAULT_APP_TILES = [
        ("Web browser",  ("x-scheme-handler/https",), "web-browser"),
        ("Email",        ("x-scheme-handler/mailto",), "mail-unread"),
        ("Terminal",     ("x-scheme-handler/terminal",), "utilities-terminal"),
        ("Plain text",   ("text/plain",), "text-x-generic"),
        ("PDF",          ("application/pdf",), "application-pdf"),
        ("Image",        ("image/png", "image/jpeg"), "image-x-generic"),
        ("Audio",        ("audio/flac", "audio/mpeg"), "audio-x-generic"),
        ("Video",        ("video/mp4",), "video-x-generic"),
        ("Archive",      ("application/zip",), "package-x-generic"),
        ("File manager", ("inode/directory",), "folder"),
    ]

    _DEF_TILE_CSS_INSTALLED = False

    def standard_advanced_rows(self):
        rows = list(self.STANDARD_ADVANCED)
        rows.append((
            "Show current defaults",
            "Which app opens the web, mail, pictures, and the rest",
            "Show",
            self._show_current_defaults))
        return rows

    def build(self) -> None:
        self.cnt_grp = _KIT.KitGroup(title="Installed packages")
        self.add_group(self.cnt_grp)

        self.def_grp = _KIT.KitGroup(
            title="Default apps",
            note="Pick which app opens the web, mail, pictures, and the rest")
        self.add_group(self.def_grp)

        self.installed_grp = _KIT.KitGroup(
            title="GUI applications",
            note="Apps with a .desktop entry — Launch or Uninstall any")
        self.add_group(self.installed_grp)

        self.flatpak_grp = _KIT.KitGroup(
            title="Flatpak",
            note="Sandboxed apps installed via Flatpak")
        self.add_group(self.flatpak_grp)

        self.auto_grp = _KIT.KitGroup(
            title="Run at login",
            note="Anything here starts when you log in "
                        "(~/.config/autostart/)")
        self.add_group(self.auto_grp)

        self._desktop_index = self._build_desktop_index()
        self._render()
        self.schedule_refresh(20000, self._tick)

    def _tick(self) -> bool:
        # Refresh package counts and any user changes; the heavy desktop
        # index only re-reads if a file was added/removed.
        new_idx = self._build_desktop_index()
        if {p for _, p, _, _ in new_idx} != \
                {p for _, p, _, _ in self._desktop_index}:
            self._desktop_index = new_idx
            self._render_installed()
        self._render_counts()
        self._render_autostart()
        return True

    def _render(self) -> None:
        self._render_counts()
        self._render_defaults()
        self._render_installed()
        self._render_flatpak()
        self._render_autostart()
        self.clear_pills()
        n = len(self._desktop_index)
        self.add_pill(status_pill(f"{n} apps", "ok"))

    # ── Counts ───────────────────────────────────────────────
    def _render_counts(self) -> None:
        _clear_group(self.cnt_grp)
        if not have("pacman"):
            self.cnt_grp.add(empty_row("pacman not available", ""))
            return
        rc, out, _ = sh(["pacman", "-Qq"], timeout=4)
        n_total = len(out.splitlines()) if rc == 0 else 0
        rc, out, _ = sh(["pacman", "-Qqe"], timeout=4)
        n_explicit = len(out.splitlines()) if rc == 0 else 0
        rc, out, _ = sh(["pacman", "-Qqm"], timeout=4)
        n_foreign = len(out.splitlines()) if rc == 0 else 0
        self.cnt_grp.add(kv_row("Total", str(n_total)))
        self.cnt_grp.add(kv_row("Explicitly installed", str(n_explicit)))
        self.cnt_grp.add(kv_row("Foreign / AUR / local", str(n_foreign)))
        if have("flatpak"):
            rc, out, _ = sh(["flatpak", "list", "--app", "--columns=name"],
                            timeout=4)
            n_fp = len([l for l in out.splitlines() if l.strip()]) - 1
            self.cnt_grp.add(kv_row("Flatpak apps", str(max(n_fp, 0))))

    # ── Default apps ─────────────────────────────────────────
    def _render_defaults(self) -> None:
        _clear_group(self.def_grp)
        if not have("xdg-mime"):
            self.def_grp.add(empty_row("xdg-mime not installed",
                                       "Install xdg-utils"))
            return
        self._ensure_def_tile_css()
        # Kit CardGrid is a FlowBox that already sits in a KitGroup via
        # grid_row — same slot the power/governor pickers use. Tiles are
        # boxes with a dropdown, not NamedCards (a Button wrapping a
        # DropDown steals the click).
        grid = _KIT.CardGrid(max_per_line=2, min_per_line=2)
        for title, mimes, fallback in self.DEFAULT_APP_TILES:
            grid.append(self._make_default_tile(title, mimes, fallback))
        self.def_grp.add(_KIT.grid_row(grid))

    def _ensure_def_tile_css(self) -> None:
        if AppsPage._DEF_TILE_CSS_INSTALLED:
            return
        display = Gdk.Display.get_default()
        if display is None:
            return
        ice_h, ice_f, ice_s = (
            self._ICE_HOVER, self._ICE_FOCUS, self._ICE_SEAM)

        def _rgba(h: str, a: float) -> str:
            s = h.lstrip("#")
            return (f"rgba({int(s[0:2], 16)}, {int(s[2:4], 16)}, "
                    f"{int(s[4:6], 16)}, {a})")

        # widget_face, glow=False: the tiles sit two-up in a CardGrid and
        # a per-tile outer glow doubles into a smear (TRK-3371). Hover
        # keeps its ice wash, laid OVER the stack rather than replacing it.
        css = f"""
        .nyx-def-tile {{{widget_face(radius="14px", padding="10px 12px",
                                     glow=False)}
            min-width: 220px;
        }}
        .nyx-def-tile:hover {{
            border-color: {ice_h};
            background-image:
                linear-gradient(to bottom,
                    {_rgba(ice_h, 0.10)}, {_rgba(ice_h, 0.10)}),
                linear-gradient(to bottom,
                    rgba(2, 4, 5, 0.84) 0%,
                    rgba(1, 3, 4, 0.89) 50%,
                    rgba(1, 2, 4, 0.93) 100%),
                linear-gradient(to bottom,
                    rgba(3, 7, 9, 0.34), rgba(3, 7, 9, 0.34));
        }}
        .nyx-def-tile:focus-within {{
            border-color: {ice_f};
        }}
        .nyx-def-title {{
            font-weight: 700;
            font-size: 13px;
        }}
        .nyx-def-app {{
            font-size: 11px;
            opacity: 0.85;
        }}
        """
        prov = Gtk.CssProvider()
        prov.load_from_data(css.encode())
        Gtk.StyleContext.add_provider_for_display(
            display, prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 3)
        AppsPage._DEF_TILE_CSS_INSTALLED = True

    def _desktop_path(self, desktop_id: str) -> Optional[Path]:
        if not desktop_id:
            return None
        name = desktop_id if desktop_id.endswith(".desktop") else (
            desktop_id + ".desktop")
        for base in ("/usr/share/applications",
                     str(Path.home() / ".local/share/applications")):
            p = Path(base) / name
            if p.is_file():
                return p
        return None

    def _human_name(self, desktop_id: str) -> str:
        """Display Name of a .desktop, never the MIME or the filename."""
        if not desktop_id:
            return "None"
        path = self._desktop_path(desktop_id)
        if path is not None:
            try:
                info = Gio.DesktopAppInfo.new_from_filename(str(path))
                if info is not None:
                    n = info.get_display_name() or info.get_name()
                    if n:
                        return n
            except Exception:
                pass
            try:
                for ln in path.read_text(errors="ignore").splitlines():
                    if ln.startswith("Name="):
                        n = ln.split("=", 1)[1].strip()
                        if n:
                            return n
            except Exception:
                pass
        return Path(desktop_id).stem

    def _paint_icon(self, img: Gtk.Image, desktop_id: str,
                    fallback: str) -> None:
        path = self._desktop_path(desktop_id)
        if path is not None:
            try:
                info = Gio.DesktopAppInfo.new_from_filename(str(path))
                if info is not None:
                    gicon = info.get_icon()
                    if gicon is not None:
                        img.set_from_gicon(gicon)
                        return
            except Exception:
                pass
            try:
                for ln in path.read_text(errors="ignore").splitlines():
                    if ln.startswith("Icon="):
                        icon = ln.split("=", 1)[1].strip()
                        if not icon:
                            break
                        if icon.startswith("/"):
                            img.set_from_file(icon)
                        else:
                            img.set_from_icon_name(icon)
                        return
            except Exception:
                pass
        img.set_from_icon_name(fallback)

    def _handlers_for_mimes(self, mimes: Tuple[str, ...]) -> list:
        seen = {}
        for mime in mimes:
            for name, desk in self._find_handlers(mime):
                if desk not in seen:
                    seen[desk] = name
        out = [(name, desk) for desk, name in seen.items()]
        out.sort()
        return out

    def _query_default(self, mime: str) -> str:
        rc, cur_out, _ = sh(["xdg-mime", "query", "default", mime],
                            timeout=2)
        return cur_out.strip() if rc == 0 else ""

    def _make_default_tile(self, title: str, mimes: Tuple[str, ...],
                           fallback: str) -> Gtk.Widget:
        handlers = self._handlers_for_mimes(mimes)
        cur = self._query_default(mimes[0])
        if cur and cur not in [d for _, d in handlers]:
            handlers = [(self._human_name(cur), cur), *handlers]
        app_name = self._human_name(cur) if cur else "None"

        tile = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        tile.add_css_class("nyx-def-tile")
        tile.set_hexpand(True)

        img = Gtk.Image()
        img.set_pixel_size(40)
        img.set_valign(Gtk.Align.START)
        self._paint_icon(img, cur, fallback)
        tile.append(img)

        col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        col.set_hexpand(True)
        title_lbl = Gtk.Label(label=title, xalign=0)
        title_lbl.add_css_class("nyx-def-title")
        title_lbl.set_wrap(True)
        col.append(title_lbl)
        app_lbl = Gtk.Label(label=app_name, xalign=0)
        app_lbl.add_css_class("nyx-def-app")
        app_lbl.set_wrap(True)
        col.append(app_lbl)

        if not handlers:
            miss = Gtk.Label(label="No app available", xalign=0)
            miss.add_css_class("dim-label")
            col.append(miss)
            tile.append(col)
            return tile

        labels = [name for name, _ in handlers]
        files = [d for _, d in handlers]
        try:
            sel = files.index(cur)
        except ValueError:
            sel = 0
        dd = Gtk.DropDown.new_from_strings(labels)
        dd.set_selected(sel)
        dd.set_valign(Gtk.Align.CENTER)
        dd.set_hexpand(True)
        dd.connect(
            "notify::selected",
            lambda d, _p, ms=mimes, fs=files, ls=labels, cat=title,
                   al=app_lbl, im=img, fb=fallback:
                self._on_default_changed(d, ms, fs, ls, cat, al, im, fb))
        col.append(dd)
        tile.append(col)
        return tile

    def _show_current_defaults(self) -> None:
        """Native list of human category → current app. Not cat."""
        lst = Gtk.ListBox()
        lst.set_selection_mode(Gtk.SelectionMode.NONE)
        lst.add_css_class("boxed-list")
        lst.set_margin_top(12)
        lst.set_margin_bottom(12)
        lst.set_margin_start(16)
        lst.set_margin_end(16)
        for title, mimes, fallback in self.DEFAULT_APP_TILES:
            cur = self._query_default(mimes[0]) if have("xdg-mime") else ""
            row = Adw.ActionRow(
                title=title,
                subtitle=self._human_name(cur) if cur else "None")
            img = Gtk.Image()
            img.set_pixel_size(28)
            self._paint_icon(img, cur, fallback)
            row.add_prefix(img)
            lst.append(row)
        sc = Gtk.ScrolledWindow()
        sc.set_vexpand(True)
        sc.set_child(lst)
        _present_detail(
            self.win, "Current defaults", sc,
            subtitle="Which app opens each kind of file")

    def _find_handlers(self, mime: str) -> list:
        """Return [(human_name, desktop_filename), ...] handling `mime`."""
        out = []
        seen = set()
        for base in ("/usr/share/applications",
                     str(Path.home() / ".local/share/applications")):
            p = Path(base)
            if not p.exists():
                continue
            for f in p.glob("*.desktop"):
                if f.name in seen:
                    continue
                try:
                    txt = f.read_text(errors="ignore")
                except Exception:
                    continue
                if "MimeType=" not in txt:
                    continue
                mt_line = next((l for l in txt.splitlines()
                                if l.startswith("MimeType=")), "")
                if mime not in mt_line:
                    continue
                if "NoDisplay=true" in txt or "Hidden=true" in txt:
                    continue
                name = ""
                for ln in txt.splitlines():
                    if ln.startswith("Name="):
                        name = ln.split("=", 1)[1].strip()
                        break
                if name:
                    out.append((name, f.name))
                    seen.add(f.name)
        out.sort()
        return out

    def _on_default_changed(self, dd, mimes: Tuple[str, ...],
                            files: list, labels: list, category: str,
                            app_lbl: Gtk.Label, img: Gtk.Image,
                            fallback: str) -> None:
        idx = dd.get_selected()
        if not (0 <= idx < len(files)):
            return
        desktop = files[idx]
        name = labels[idx]
        pending = list(mimes)

        def _next(last_rc: int) -> None:
            if last_rc != 0:
                self.toast("failed")
                return
            if not pending:
                app_lbl.set_label(name)
                self._paint_icon(img, desktop, fallback)
                self.toast(f"{name} → default for {category}")
                return
            mime = pending.pop(0)
            sh_async(
                ["xdg-mime", "default", desktop, mime],
                lambda r: _next(r[0]),
                timeout=4)

        _next(0)

    # ── Installed apps with uninstall ────────────────────────
    def _build_desktop_index(self) -> list:
        """Return [(name, desktop_path, exec, owning_pkg), ...]
        sorted alphabetically. Excludes NoDisplay/Hidden entries."""
        items = []
        seen = set()
        for base in ("/usr/share/applications",
                     str(Path.home() / ".local/share/applications")):
            p = Path(base)
            if not p.exists():
                continue
            for f in sorted(p.glob("*.desktop")):
                if f.name in seen:
                    continue
                try:
                    txt = f.read_text(errors="ignore")
                except Exception:
                    continue
                if "NoDisplay=true" in txt or "Hidden=true" in txt:
                    continue
                if "Type=Application" not in txt:
                    continue
                name = ""
                exec_s = ""
                for ln in txt.splitlines():
                    if ln.startswith("Name=") and not name:
                        name = ln.split("=", 1)[1].strip()
                    elif ln.startswith("Exec=") and not exec_s:
                        exec_s = ln.split("=", 1)[1].strip()
                if not name:
                    continue
                items.append((name, str(f), exec_s, ""))
                seen.add(f.name)
        items.sort(key=lambda t: t[0].lower())
        return items

    def _pkg_owner(self, path: str) -> str:
        if not have("pacman"):
            return ""
        rc, out, _ = sh(["pacman", "-Qoq", path], timeout=2)
        if rc == 0 and out.strip():
            return out.strip().split("\n")[0]
        return ""

    def _render_installed(self) -> None:
        _clear_group(self.installed_grp)
        # Search filter
        search_row = Adw.ActionRow(
            title="Search",
            subtitle="filter the list below by app name")
        entry = Gtk.Entry()
        entry.set_placeholder_text("type to filter…")
        entry.set_size_request(220, -1)
        entry.set_valign(Gtk.Align.CENTER)
        entry.connect("changed", self._on_app_filter_changed)
        search_row.add_suffix(entry)
        self.installed_grp.add(search_row)

        # Build rows (cap to 200 visible, search to find more)
        self._app_rows = []
        for (name, path, exec_s, _) in self._desktop_index[:200]:
            row = Adw.ActionRow(title=name, subtitle=Path(path).name)
            if exec_s:
                btn_l = Gtk.Button(label="Launch")
                btn_l.add_css_class("nyx-pill")
                btn_l.set_valign(Gtk.Align.CENTER)
                btn_l.connect(
                    "clicked",
                    lambda _b, e=exec_s: fire_and_forget(
                        "gtk-launch " + Path(path).stem
                        if have("gtk-launch")
                        else re.sub(r"%[fFuUdDnNickvm]", "", e).strip()))
                row.add_suffix(btn_l)
            btn_u = Gtk.Button(label="Uninstall")
            btn_u.add_css_class("nyx-pill-warn")
            btn_u.set_valign(Gtk.Align.CENTER)
            btn_u.connect(
                "clicked",
                lambda _b, n=name, p=path: self._uninstall_app(n, p))
            row.add_suffix(btn_u)
            self.installed_grp.add(row)
            self._app_rows.append((name.lower(), row))

        if len(self._desktop_index) > 200:
            self.installed_grp.add(empty_row(
                f"+ {len(self._desktop_index) - 200} more",
                "use the search field above to find specific apps"))

    def _on_app_filter_changed(self, entry) -> None:
        q = entry.get_text().strip().lower()
        for name_low, row in getattr(self, "_app_rows", []):
            row.set_visible(not q or q in name_low)

    def _uninstall_app(self, name: str, desktop_path: str) -> None:
        owner = self._pkg_owner(desktop_path)
        if not owner:
            self.toast(f"{name}: no pacman package owns this .desktop")
            return
        # Confirmation dialog
        dlg = Adw.MessageDialog(
            transient_for=self.win,
            heading=f"Uninstall {name}?",
            body=f"This will run:\n  pkexec pacman -Rns {owner}\n\n"
                 "Dependencies that nothing else needs will also be "
                 "removed.")
        dlg.add_response("cancel", "Cancel")
        dlg.add_response("ok", "Uninstall")
        dlg.set_response_appearance("ok", Adw.ResponseAppearance.DESTRUCTIVE)
        dlg.set_default_response("cancel")
        dlg.connect("response", lambda d, resp, p=owner, n=name:
                    self._do_uninstall(resp, p, n))
        dlg.present()

    def _do_uninstall(self, resp: str, pkg: str, name: str) -> None:
        if resp != "ok":
            return
        sh_async(
            ["pkexec", "pacman", "-Rns", "--noconfirm", pkg],
            lambda r: (self.toast(
                f"{name} uninstalled" if r[0] == 0
                else f"failed: {r[2][:80] if r[2] else 'admin denied'}"),
                self._render()),
            timeout=60)

    # ── Flatpak ──────────────────────────────────────────────
    def _render_flatpak(self) -> None:
        _clear_group(self.flatpak_grp)
        if not have("flatpak"):
            self.flatpak_grp.add(empty_row(
                "Flatpak not installed",
                "Install flatpak to manage sandboxed apps"))
            return
        rc, out, _ = sh(
            ["flatpak", "list", "--app",
             "--columns=name,application,version"],
            timeout=5)
        lines = [l for l in out.splitlines() if l.strip()]
        # Skip header
        if lines and lines[0].lower().startswith("name"):
            lines = lines[1:]
        if not lines:
            self.flatpak_grp.add(empty_row(
                "No Flatpak apps installed", ""))
            return
        for ln in lines[:50]:
            parts = ln.split("\t") if "\t" in ln else ln.split(None, 2)
            name = parts[0] if parts else ln
            ref = parts[1] if len(parts) >= 2 else ""
            ver = parts[2] if len(parts) >= 3 else ""
            row = Adw.ActionRow(
                title=name, subtitle=f"{ref}  ·  {ver}" if ver else ref)
            if ref:
                btn = Gtk.Button(label="Uninstall")
                btn.add_css_class("nyx-pill-warn")
                btn.set_valign(Gtk.Align.CENTER)
                btn.connect(
                    "clicked",
                    lambda _b, r=ref, n=name:
                        self._uninstall_flatpak(n, r))
                row.add_suffix(btn)
            self.flatpak_grp.add(row)

    def _uninstall_flatpak(self, name: str, ref: str) -> None:
        dlg = Adw.MessageDialog(
            transient_for=self.win,
            heading=f"Uninstall Flatpak: {name}?",
            body=f"This will run:\n  flatpak uninstall -y {ref}")
        dlg.add_response("cancel", "Cancel")
        dlg.add_response("ok", "Uninstall")
        dlg.set_response_appearance("ok", Adw.ResponseAppearance.DESTRUCTIVE)
        dlg.connect("response", lambda d, resp, r=ref, n=name:
                    self._do_uninstall_flatpak(resp, r, n))
        dlg.present()

    def _do_uninstall_flatpak(self, resp: str, ref: str, name: str) -> None:
        if resp != "ok":
            return
        sh_async(
            ["flatpak", "uninstall", "-y", ref],
            lambda r: (self.toast(
                f"{name} uninstalled" if r[0] == 0 else "failed"),
                self._render()),
            timeout=120)

    # ── Autostart ────────────────────────────────────────────
    def _render_autostart(self) -> None:
        _clear_group(self.auto_grp)
        as_dir = Path.home() / ".config" / "autostart"
        items = sorted(as_dir.glob("*.desktop")) if as_dir.exists() else []

        # Add new — picker over installed apps
        add_row = Adw.ActionRow(
            title="Add an app to startup",
            subtitle="pick any installed app to launch at login")
        if self._desktop_index:
            names = [n for n, _, _, _ in self._desktop_index[:300]]
            paths = [p for _, p, _, _ in self._desktop_index[:300]]
            dd = Gtk.DropDown.new_from_strings(["(select)"] + names)
            dd.set_valign(Gtk.Align.CENTER)
            dd.connect(
                "notify::selected",
                lambda d, _p, ps=paths, ns=names:
                    self._on_autostart_add(d, ps, ns))
            add_row.add_suffix(dd)
        self.auto_grp.add(add_row)

        if not items:
            self.auto_grp.add(empty_row(
                "No autostart entries",
                "Pick an app above to add one"))
            return

        for it in items:
            try:
                txt = it.read_text(errors="ignore")
            except Exception:
                txt = ""
            display = it.stem
            for ln in txt.splitlines():
                if ln.startswith("Name="):
                    display = ln.split("=", 1)[1].strip()
                    break
            row = Adw.ActionRow(title=display, subtitle=str(it))
            btn = Gtk.Button(label="Remove")
            btn.add_css_class("nyx-pill-warn")
            btn.set_valign(Gtk.Align.CENTER)
            btn.connect(
                "clicked",
                lambda _b, p=it, n=display:
                    self._remove_autostart(p, n))
            row.add_suffix(btn)
            self.auto_grp.add(row)

    def _on_autostart_add(self, dd, paths: list, names: list) -> None:
        idx = dd.get_selected()
        if idx <= 0:  # 0 = "(select)"
            return
        i = idx - 1
        if not (0 <= i < len(paths)):
            return
        src = Path(paths[i])
        as_dir = Path.home() / ".config" / "autostart"
        as_dir.mkdir(parents=True, exist_ok=True)
        dst = as_dir / src.name
        try:
            shutil.copy2(src, dst)
            self.toast(f"{names[i]} added to startup")
            self._render_autostart()
        except Exception as e:
            self.toast(f"failed: {e}")
        dd.set_selected(0)

    def _remove_autostart(self, path: Path, display: str) -> None:
        try:
            path.unlink()
            self.toast(f"{display} removed from startup")
            self._render_autostart()
        except Exception as e:
            self.toast(f"failed: {e}")


# ──────────────────────────────────────────────────────────────────────
# STORAGE — df / lsblk / smartctl, pacman cache, journal
# ──────────────────────────────────────────────────────────────────────
def _mount_label(target: str) -> str:
    """The human name for a mount point, not the kernel's path to it.

    The owner, 2026-08-16, looking at his own Storage page: "where it says
    like the file name i dont like that either", alongside six references
    (Finder, the Windows 11 search pane, a media player) that share exactly
    one habit -- the thing's NAME leads, and the machine's address for it is
    demoted or absent.

    A path is how the kernel refers to a filesystem. It is not what the disk
    is called. Removable media already carry the owner's own name for the
    volume as the last path component, so that is used verbatim rather than
    invented.

    An unrecognised mount keeps its path. That is deliberate: for a mount
    with no conventional name the path IS the only true name it has, and a
    bare basename ("efivars") would be a worse label than the honest one, not
    a better one. Add to `known` rather than widening the fallback.
    """
    known = {
        "/":         "This system",
        "/boot":     "Boot",
        "/boot/efi": "Boot",
        "/home":     "Home",
        "/var":      "System data",
    }
    if target in known:
        return known[target]
    for prefix in ("/run/media/", "/media/", "/mnt/"):
        if target.startswith(prefix):
            return target.rsplit("/", 1)[-1] or target
    return target


def _disk_label(model: str, name: str) -> str:
    """The drive's product name, with the vendor's underscores relaxed.

    lsblk reports MODEL as the firmware wrote it -- `Micron_2400_MTFDKBA1T0QFM`.
    Underscores are how a field with no spaces allowed carries spaces; turning
    them back is presentation, not invention. A drive that reports no model at
    all (zram, loop, some USB bridges) falls back to its device node, because
    an empty title is worse than a technical one.
    """
    clean = model.replace("_", " ").strip()
    return clean or f"/dev/{name}"


def _stor_rgb(h: str):
    s = (h or "").lstrip("#")
    if len(s) != 6:
        return (0.5, 0.5, 0.5)
    return tuple(int(s[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


class _StorageBar(Gtk.DrawingArea):
    """One stacked reading: Apps / Photos / System / Other.

    Fills are glacier members only. glacier[4] #4f7fa6 is a seam, so it
    is not a segment fill. Track is glacier[2]; the four slices are
    glacier[0]/[5]/[3]/[1].
    """

    ORDER = ("apps", "photos", "system", "other")
    COLORS = {
        "apps": _GLACIER[0],
        "photos": _GLACIER[5],
        "system": _GLACIER[3],
        "other": _GLACIER[1],
    }
    TRACK = _GLACIER[2]

    def __init__(self) -> None:
        super().__init__()
        self._sizes = {k: 0 for k in self.ORDER}
        self.set_content_height(18)
        self.set_hexpand(True)
        self.set_draw_func(self._draw)

    def set_sizes(self, sizes: dict) -> None:
        self._sizes = {k: max(0, int(sizes.get(k) or 0)) for k in self.ORDER}
        self.queue_draw()

    def _draw(self, _area, cr, w: int, h: int) -> None:
        r, g, b = _stor_rgb(self.TRACK)
        cr.set_source_rgb(r, g, b)
        cr.rectangle(0, 0, w, h)
        cr.fill()
        total = sum(self._sizes.values())
        if total <= 0 or w <= 0:
            return
        x = 0.0
        for key in self.ORDER:
            frac = self._sizes[key] / total
            seg = w * frac
            if seg < 0.5:
                continue
            r, g, b = _stor_rgb(self.COLORS[key])
            cr.set_source_rgb(r, g, b)
            cr.rectangle(x, 0, seg, h)
            cr.fill()
            x += seg


class StoragePage(SectionPage):
    STANDARD_KEYBIND_TOKENS = ["nautilus", "nyxus-files", "thunar"]
    STANDARD_RESET_NS = []
    # The old "du -h -d1 ~ | sort | head" Advanced row is gone — the
    # native bar on this page is that reading. Vacuum / paccache /
    # orphans stay privileged show_output (already a native page, not
    # a spawned terminal).
    STANDARD_ADVANCED = [
        ("Vacuum systemd journal (>30 days)",
         "Frees space by trimming system logs older than 30 days",
         "Vacuum",
         lambda: show_output(
             "Vacuum systemd journal",
             "journalctl --vacuum-time=30d", None,
             subtitle="Asks for administrator approval",
             privileged=True, timeout=60)),
        ("Clean pacman cache",
         "Keeps the last 3 versions of each package, deletes the rest",
         "Clean",
         lambda: show_output(
             "Clean pacman cache",
             "paccache -r 2>/dev/null || "
             "echo 'install pacman-contrib for paccache'", None,
             subtitle="Asks for administrator approval",
             privileged=True, timeout=120)),
        ("Clean orphan packages",
         "Removes packages nothing else needs any more",
         "Clean",
         lambda: show_output(
             "Clean orphan packages",
             "ORPHANS=$(pacman -Qtdq); "
             "if [ -n \"$ORPHANS\" ]; then pacman -Rns --noconfirm $ORPHANS; "
             "else echo 'no orphans'; fi", None,
             subtitle="Asks for administrator approval",
             privileged=True, timeout=120)),
    ]
    """Mounts + block devices + SMART + category bar + cleanup +
    largest-files finder. All real:
      · df / lsblk / smartctl       — read-only system data
      · du -sb on home subfolders   — category bar (off the GTK thread)
      · paccache, journalctl vacuum, gio trash — cleanup
    This page does not exec baobab. The bar is computed in-process.
    """
    KEY = "storage"

    _ICE_FOCUS = _PAL_ICE_FOCUS
    _ICE_HOVER = _PAL_ICE_HOVER
    _ICE_SEAM = _PAL_ICE_SEAM
    _MAGMA = _MAGMA_GLOW
    _CSS_INSTALLED = False

    # label, relpath, blurb, bucket, delete_kind (cache/trash or None)
    HOME_FOLDERS = [
        ("Documents", "Documents", "your documents", "other", None),
        ("Downloads", "Downloads", "downloaded files", "other", None),
        ("Pictures", "Pictures", "images", "photos", None),
        ("Videos", "Videos", "videos", "photos", None),
        ("Music", "Music", "audio files", "other", None),
        ("Desktop", "Desktop", "desktop items", "other", None),
        ("App data", ".local/share", "user-installed app data", "apps", None),
        ("Cache", ".cache", "browser and app caches", "other", "cache"),
        ("Config", ".config", "settings and preferences", "other", None),
        ("Trash", ".local/share/Trash", "files marked for deletion",
         "other", "trash"),
    ]

    BUCKETS = (
        ("apps", "Apps", "Folders in ~/.local/share (Trash is under Other)"),
        ("photos", "Photos", "Pictures and Videos"),
        ("system", "System", "OS and packages on / — not a home folder"),
        ("other", "Other", "Documents, Downloads, Cache, Trash, and the rest"),
    )

    _SAFE_DELETE = {
        "cache": (
            "Clear user cache?",
            "Deletes the contents of ~/.cache. Apps rebuild what they "
            "need. Documents and pictures are not touched.",
            ["sh", "-c", "rm -rf ~/.cache/*"],
            "cache cleared",
        ),
        "trash": (
            "Empty trash?",
            "Permanently deletes everything in the trash. This cannot "
            "be undone.",
            ["sh", "-c",
             "gio trash --empty 2>/dev/null || "
             "rm -rf ~/.local/share/Trash/files/* "
             "~/.local/share/Trash/info/* 2>/dev/null"],
            "trash emptied",
        ),
    }

    def build(self) -> None:
        self._ensure_stor_css()
        self.break_grp = _KIT.KitGroup(
            title="This volume",
            note="Apps, photos, system, and the rest — sized in the "
                 "background, not a full-disk scan")
        self.add_group(self.break_grp)
        self.mounts_grp = _KIT.KitGroup(
            title="Mounts",
            note="Filesystem usage from df (tmpfs/devfs hidden)")
        self.add_group(self.mounts_grp)
        self.disks_grp = _KIT.KitGroup(
            title="Block devices",
            note="Physical disks from lsblk")
        self.add_group(self.disks_grp)
        self.smart_grp = _KIT.KitGroup(
            title="SMART health",
            note="Requires smartmontools (and admin for full data)")
        self.add_group(self.smart_grp)
        self.clean_grp = _KIT.KitGroup(
            title="Cleanup",
            note="Targeted reclaims that won't affect your work")
        self.add_group(self.clean_grp)
        self.large_grp = _KIT.KitGroup(
            title="Largest files in your home",
            note="Computed on demand — may take a few seconds")
        self.add_group(self.large_grp)

        self._home_cache: dict = {}  # folder -> (size, mtime)
        self._df_cache: dict = {}
        self._apps_gen = 0
        self._render()
        self.add_pill(status_pill("live", "ok"))
        self.schedule_refresh(20000, self._tick)

    def _tick(self) -> bool:
        self._render_mounts()
        self._refresh_home_sizes()
        return True

    def _render(self) -> None:
        self._render_mounts()
        self._render_disks_and_smart()
        self._render_breakdown()
        self._render_cleanup()
        self._render_largest()
        self._refresh_home_sizes()

    def _ensure_stor_css(self) -> None:
        if StoragePage._CSS_INSTALLED:
            return
        display = Gdk.Display.get_default()
        if display is None:
            return
        ice_h, ice_f, ice_s, mag = (
            self._ICE_HOVER, self._ICE_FOCUS, self._ICE_SEAM, self._MAGMA)

        def _rgba(h: str, a: float) -> str:
            s = h.lstrip("#")
            return (f"rgba({int(s[0:2], 16)}, {int(s[2:4], 16)}, "
                    f"{int(s[4:6], 16)}, {a})")

        css = f"""
        .nyx-stor-card {{
            border-color: {_rgba(ice_s, 0.55)};
        }}
        .nyx-stor-card:hover {{
            border-color: {ice_h};
        }}
        .nyx-stor-card:focus {{
            border-color: {ice_f};
        }}
        .nyx-stor-note {{
            font-size: 11px;
            opacity: 0.85;
        }}
        .nyx-stor-del {{
            color: {mag};
            border: 1px solid {_rgba(mag, 0.55)};
            border-radius: 999px;
            padding: 2px 10px;
        }}
        .nyx-stor-del:hover {{
            border-color: {mag};
            background-color: {_rgba(mag, 0.12)};
        }}
        .nyx-stor-del:focus {{
            border-color: {mag};
        }}
        .nyx-stor-open:hover {{
            border-color: {ice_h};
        }}
        .nyx-stor-open:focus {{
            border-color: {ice_f};
        }}
        """
        prov = Gtk.CssProvider()
        prov.load_from_data(css.encode())
        Gtk.StyleContext.add_provider_for_display(
            display, prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 3)
        StoragePage._CSS_INSTALLED = True

    @staticmethod
    def _open_path(path) -> None:
        """Open a folder in the default handler. Gio first; xdg-open argv
        fallback. Never a shell, never /."""
        p = Path(path)
        if not p.exists():
            return
        resolved = str(p.resolve()) if p.exists() else str(p)
        if resolved == "/":
            return
        try:
            Gio.AppInfo.launch_default_for_uri(p.as_uri(), None)
            return
        except Exception:
            pass
        fire_and_forget(["xdg-open", str(p)])

    def _chip_preview(self, color: str) -> Gtk.Widget:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        box.set_halign(Gtk.Align.CENTER)
        box.set_valign(Gtk.Align.CENTER)
        box.set_margin_top(12)
        box.set_margin_bottom(4)
        da = Gtk.DrawingArea()
        da.set_content_width(72)
        da.set_content_height(8)

        def _draw(_a, cr, w, h, c=color):
            r, g, b = _stor_rgb(c)
            cr.set_source_rgb(r, g, b)
            cr.rectangle(0, 0, w, h)
            cr.fill()

        da.set_draw_func(_draw)
        box.append(da)
        return box

    # ── Category bar ─────────────────────────────────────────
    def _render_breakdown(self) -> None:
        _clear_group(self.break_grp)
        sizes = self._bucket_bytes()
        bar = _StorageBar()
        bar.set_sizes(sizes)
        bar_row = Adw.PreferencesRow()
        bar_row.set_activatable(False)
        bar_row.set_selectable(False)
        wrap = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        wrap.set_margin_start(12)
        wrap.set_margin_end(12)
        wrap.set_margin_top(10)
        wrap.set_margin_bottom(6)
        wrap.append(bar)
        note = Gtk.Label(xalign=0)
        note.add_css_class("nyx-stor-note")
        note.set_wrap(True)
        df = self._df_cache
        if df.get("size"):
            used = self._fmt_bytes(df.get("used"))
            total = self._fmt_bytes(df.get("size"))
            free = self._fmt_bytes(df.get("avail"))
            note.set_label(f"{used} used of {total}  ·  {free} free")
        else:
            note.set_label("Measuring the system volume…")
        wrap.append(note)
        bar_row.set_child(wrap)
        self.break_grp.add(bar_row)

        grid = _KIT.CardGrid(max_per_line=4, min_per_line=2)
        for key, title, blurb in self.BUCKETS:
            pending = self._bucket_pending(key)
            n = sizes.get(key, 0)
            if pending:
                shown = "computing…"
            else:
                shown = self._fmt_bytes(n)
            card = _KIT.NamedCard(
                title,
                note=shown,
                slug=blurb,
                value=key,
                preview=self._chip_preview(_StorageBar.COLORS[key]))
            card.add_css_class("nyx-stor-card")
            grid.add_card(card, on_click=lambda _c, k=key: self._open_bucket(k))
        self.break_grp.add(_KIT.grid_row(grid))

    def _sz(self, rel: str):
        v = self._home_cache.get(rel, (None, 0))[0]
        return None if v is None else int(v)

    def _sz0(self, rel: str) -> int:
        v = self._sz(rel)
        return 0 if v is None else v

    def _bucket_bytes(self) -> dict:
        share = self._sz0(".local/share")
        trash = self._sz0(".local/share/Trash")
        apps = max(0, share - trash)
        photos = self._sz0("Pictures") + self._sz0("Videos")
        other = (
            self._sz0("Documents") + self._sz0("Downloads")
            + self._sz0("Music") + self._sz0("Desktop")
            + self._sz0(".cache") + self._sz0(".config") + trash)
        df_used = self._df_cache.get("used")
        accounted = apps + photos + other
        if df_used is None:
            system = 0
        elif self._df_cache.get("home_on_root", True):
            system = max(0, int(df_used) - accounted)
        else:
            system = int(df_used)
        return {
            "apps": apps, "photos": photos,
            "system": system, "other": other,
        }

    def _bucket_pending(self, key: str) -> bool:
        if key == "system":
            return "used" not in self._df_cache
        rels = {
            "apps": (".local/share",),
            "photos": ("Pictures", "Videos"),
            "other": ("Documents", "Downloads", "Music", "Desktop",
                      ".cache", ".config", ".local/share/Trash"),
        }
        home = Path.home()
        for rel in rels.get(key, ()):
            if (home / rel).exists() and rel not in self._home_cache:
                return True
        return False

    def _refresh_home_sizes(self) -> None:
        home = Path.home()
        for _label, sub_path, _blurb, _bucket, _kind in self.HOME_FOLDERS:
            p = home / sub_path
            if not p.exists():
                continue
            sh_async(
                ["du", "-sb", str(p)],
                lambda r, sp=sub_path: self._on_home_size(sp, r),
                timeout=60)
        sh_async(
            ["df", "-B1", "--output=used,size,avail,target", "/"],
            self._on_df, timeout=4)

    def _on_home_size(self, sub_path: str, result) -> None:
        rc, out, _ = result
        if rc != 0 or not out.strip():
            return
        try:
            size = int(out.split()[0])
        except Exception:
            return
        self._home_cache[sub_path] = (size, 0)
        self._render_breakdown()

    def _on_df(self, result) -> None:
        rc, out, _ = result
        if rc != 0 or not out.strip():
            return
        lines = [ln for ln in out.splitlines() if ln.strip()]
        if len(lines) < 2:
            return
        parts = lines[1].split()
        if len(parts) < 4:
            return
        try:
            used, size, avail = int(parts[0]), int(parts[1]), int(parts[2])
        except ValueError:
            return
        home = Path.home()
        try:
            same = os.stat("/").st_dev == os.stat(home).st_dev
        except OSError:
            same = True
        self._df_cache = {
            "used": used, "size": size, "avail": avail,
            "target": parts[3], "home_on_root": same,
        }
        self._render_breakdown()

    def _open_bucket(self, key: str) -> None:
        if key == "apps":
            self._show_apps_detail()
        elif key == "photos":
            self._show_folder_detail(
                "Photos",
                [row for row in self.HOME_FOLDERS if row[3] == "photos"],
                open_rel="Pictures")
        elif key == "other":
            self._show_folder_detail(
                "Other",
                [row for row in self.HOME_FOLDERS if row[3] == "other"],
                open_rel="")
        elif key == "system":
            self._show_system_detail()

    def _show_folder_detail(self, title: str, rows: list,
                            open_rel: str) -> None:
        lst = Gtk.ListBox()
        lst.set_selection_mode(Gtk.SelectionMode.NONE)
        lst.add_css_class("boxed-list")
        lst.set_margin_top(12)
        lst.set_margin_bottom(12)
        lst.set_margin_start(16)
        lst.set_margin_end(16)
        home = Path.home()
        if open_rel == "":
            open_path = home
        else:
            open_path = home / open_rel
        if open_path.exists() and str(open_path.resolve()) != "/":
            head = Adw.ActionRow(
                title="Open this folder",
                subtitle=str(open_path).replace(str(home), "~"))
            btn = Gtk.Button(label="Open")
            btn.add_css_class("nyx-pill")
            btn.add_css_class("nyx-stor-open")
            btn.set_valign(Gtk.Align.CENTER)
            btn.connect("clicked",
                        lambda _b, p=open_path: self._open_path(p))
            head.add_suffix(btn)
            lst.append(head)
        for label, rel, blurb, _bucket, kind in rows:
            p = home / rel
            row = Adw.ActionRow(
                title=label, subtitle=f"~/{rel}  ·  {blurb}")
            if not p.exists():
                row.add_suffix(Gtk.Label(label="(none)"))
                lst.append(row)
                continue
            size = self._sz(rel)
            val = Gtk.Label(label=self._fmt_bytes(size)
                            if size is not None else "computing…")
            val.add_css_class("nyx-kv-value")
            val.set_valign(Gtk.Align.CENTER)
            row.add_suffix(val)
            ob = Gtk.Button(label="Open")
            ob.add_css_class("nyx-pill")
            ob.add_css_class("nyx-stor-open")
            ob.set_valign(Gtk.Align.CENTER)
            ob.connect("clicked", lambda _b, pp=p: self._open_path(pp))
            row.add_suffix(ob)
            if kind in self._SAFE_DELETE:
                db = Gtk.Button(label="Delete from here")
                db.add_css_class("nyx-stor-del")
                db.set_valign(Gtk.Align.CENTER)
                db.connect("clicked",
                           lambda _b, k=kind: self._confirm_safe_delete(k))
                row.add_suffix(db)
            lst.append(row)
        sc = Gtk.ScrolledWindow()
        sc.set_vexpand(True)
        sc.set_child(lst)
        can_wipe = any(r[4] in self._SAFE_DELETE for r in rows)
        _present_detail(
            self.win, title, sc,
            subtitle=("Open a folder · Cache and Trash can be emptied"
                      if can_wipe else "Open a folder"))

    def _show_apps_detail(self) -> None:
        share = Path.home() / ".local/share"
        lst = Gtk.ListBox()
        lst.set_selection_mode(Gtk.SelectionMode.NONE)
        lst.add_css_class("boxed-list")
        lst.set_margin_top(12)
        lst.set_margin_bottom(12)
        lst.set_margin_start(16)
        lst.set_margin_end(16)
        head = Adw.ActionRow(
            title="Open app data folder",
            subtitle="~/.local/share")
        if share.exists():
            btn = Gtk.Button(label="Open")
            btn.add_css_class("nyx-pill")
            btn.add_css_class("nyx-stor-open")
            btn.set_valign(Gtk.Align.CENTER)
            btn.connect("clicked", lambda _b, p=share: self._open_path(p))
            head.add_suffix(btn)
        lst.append(head)
        wait = Adw.ActionRow(
            title="Per-app sizes",
            subtitle="Largest folders directly under ~/.local/share")
        wait.add_suffix(Gtk.Label(label="computing…"))
        lst.append(wait)
        sc = Gtk.ScrolledWindow()
        sc.set_vexpand(True)
        sc.set_child(lst)
        _present_detail(
            self.win, "Apps", sc,
            subtitle="User app data — not package sizes from pacman")
        self._apps_gen += 1
        gen = self._apps_gen
        if not share.exists():
            wait.set_subtitle("No ~/.local/share on this account")
            return
        sh_async(
            ["du", "-sb", "--max-depth=1", str(share)],
            lambda r, g=gen, box=lst, placeholder=wait:
                self._on_apps_du(r, g, box, placeholder),
            timeout=60)

    def _on_apps_du(self, result, gen: int, lst, placeholder) -> None:
        if gen != self._apps_gen:
            return
        rc, out, _ = result
        share = str(Path.home() / ".local/share")
        items = []
        if rc == 0 and out.strip():
            for line in out.splitlines():
                parts = line.split(None, 1)
                if len(parts) != 2:
                    continue
                try:
                    n = int(parts[0])
                except ValueError:
                    continue
                path = parts[1].rstrip("/")
                if path == share.rstrip("/"):
                    continue
                name = Path(path).name
                if name in ("Trash", "trash"):
                    continue
                items.append((n, path, name))
        items.sort(key=lambda t: t[0], reverse=True)
        items = items[:20]
        try:
            lst.remove(placeholder)
        except Exception:
            return
        if not items:
            lst.append(empty_row("No app folders found",
                                 "Nothing under ~/.local/share yet"))
            return
        home = str(Path.home())
        for n, path, name in items:
            row = Adw.ActionRow(
                title=name,
                subtitle=path.replace(home, "~"))
            val = Gtk.Label(label=self._fmt_bytes(n))
            val.add_css_class("nyx-kv-value")
            val.set_valign(Gtk.Align.CENTER)
            row.add_suffix(val)
            ob = Gtk.Button(label="Open")
            ob.add_css_class("nyx-pill")
            ob.add_css_class("nyx-stor-open")
            ob.set_valign(Gtk.Align.CENTER)
            ob.connect("clicked",
                       lambda _b, p=path: self._open_path(p))
            row.add_suffix(ob)
            lst.append(row)

    def _show_system_detail(self) -> None:
        lst = Gtk.ListBox()
        lst.set_selection_mode(Gtk.SelectionMode.NONE)
        lst.add_css_class("boxed-list")
        lst.set_margin_top(12)
        lst.set_margin_bottom(12)
        lst.set_margin_start(16)
        lst.set_margin_end(16)
        df = self._df_cache
        if not df.get("size"):
            lst.append(empty_row(
                "System volume not measured yet",
                "Sizes arrive from df off the UI thread"))
        else:
            lst.append(kv_row("Mount", str(df.get("target") or "/")))
            lst.append(kv_row("Used", self._fmt_bytes(df.get("used"))))
            lst.append(kv_row("Size", self._fmt_bytes(df.get("size"))))
            lst.append(kv_row("Free", self._fmt_bytes(df.get("avail"))))
            sys_n = self._bucket_bytes().get("system", 0)
            if df.get("home_on_root"):
                blurb = (
                    "OS, packages, and anything on / that is not in the "
                    "home folders this page measures. Not a second copy "
                    "of Documents or Pictures.")
            else:
                blurb = (
                    "Used space on / — your home folder lives on a "
                    "different volume, so it is not subtracted here.")
            row = Adw.ActionRow(title="In the System slice", subtitle=blurb)
            val = Gtk.Label(label=self._fmt_bytes(sys_n))
            val.add_css_class("nyx-kv-value")
            row.add_suffix(val)
            lst.append(row)
        sc = Gtk.ScrolledWindow()
        sc.set_vexpand(True)
        sc.set_child(lst)
        _present_detail(
            self.win, "System", sc,
            subtitle="From df of / — this page does not open /")

    def _confirm_safe_delete(self, kind: str) -> None:
        spec = self._SAFE_DELETE.get(kind)
        if spec is None:
            return
        heading, body, cmd, done = spec
        dlg = Adw.MessageDialog(
            transient_for=self.win,
            heading=heading,
            body=body)
        dlg.add_response("cancel", "Cancel")
        dlg.add_response("delete", "Delete")
        dlg.set_response_appearance(
            "delete", Adw.ResponseAppearance.DESTRUCTIVE)
        dlg.set_default_response("cancel")
        dlg.set_close_response("cancel")
        dlg.connect(
            "response",
            lambda _d, resp, c=cmd, m=done: self._safe_delete_do(resp, c, m))
        dlg.present()

    def _safe_delete_do(self, resp: str, cmd, done: str) -> None:
        if resp != "delete":
            return
        self._do_cleanup(cmd, done)

    @staticmethod
    def _fmt_bytes(n) -> str:
        if n is None:
            return "—"
        n = float(n)
        for unit in ("B", "KB", "MB", "GB", "TB"):
            if n < 1024:
                return f"{int(n)} {unit}" if unit == "B" else f"{n:.1f} {unit}"
            n /= 1024
        return f"{n:.1f} PB"

    # ── Mounts ───────────────────────────────────────────────
    def _render_mounts(self) -> None:
        _clear_group(self.mounts_grp)
        rc, out, _ = sh(
            ["df", "-h", "--output=target,fstype,size,used,avail,pcent",
             "-x", "tmpfs", "-x", "devtmpfs", "-x", "squashfs",
             "-x", "overlay", "-x", "efivarfs"], timeout=4)
        lines = out.splitlines()[1:] if out else []
        if not lines:
            self.mounts_grp.add(empty_row("No mounts found", ""))
            return
        # ONE CARD PER FILESYSTEM, AND THE DIAL IS THE READING.
        #
        # This was a stack of `Adw.ActionRow`s carrying a `Gtk.LevelBar` and a
        # pill. The owner, 2026-08-16, sent fourteen references about this
        # exact page -- the IQON dashboard, the Steam client, Finder, three
        # glassmorphism kits -- and every one of them gives a reading a TILE
        # with a DIAL rather than a line with a bar.
        #
        # `WIP-735` built that dial for Home. This imports the same widget
        # rather than growing a second one, so the build has ONE gauge and its
        # honest-unknown rule is enforced in one place: a filesystem whose
        # percentage `df` could not parse passes `None`, which draws the track
        # alone in grey, because an empty dial and a dial reading 0% are
        # pixel-identical and "0% used" is a reassuring thing to show someone
        # whose disk you actually failed to read.
        #
        # THE FILESYSTEM TYPE MOVES TO THE SLUG. `ext4`/`vfat` is true and
        # occasionally wanted, but it is not what the person came to find out;
        # the kit already reserves a small mono line for exactly this class of
        # fact. Free space leads the note for the same reason -- it is the
        # number someone opens this page to read.
        grid = _KIT.CardGrid(max_per_line=3, min_per_line=2)
        for ln in lines[:20]:
            cols = ln.split()
            if len(cols) < 6:
                continue
            target, fs, size, used, avail, pcent = cols[:6]
            try:
                pct = float(pcent.rstrip("%"))
            except ValueError:
                pct = None          # NOT 0 — see the note above
            tag = ("ok" if pct is None or pct < 75.0
                   else ("warn" if pct < 90.0 else "danger"))
            grid.add_card(_KIT.NamedCard(
                _mount_label(target),
                note=f"{avail} free of {size}",
                slug=fs,
                preview=_KIT.gauge_preview(
                    pct, "?" if pct is None else f"{pct:.0f}%", tag)))
        self.mounts_grp.add(_KIT.grid_row(grid))

    # ── Disks + SMART ────────────────────────────────────────
    def _render_disks_and_smart(self) -> None:
        _clear_group(self.disks_grp)
        _clear_group(self.smart_grp)
        # MODEL LAST, and that ordering is load-bearing. `NAME,SIZE,MODEL,ROTA`
        # with a `split(None, 3)` mis-sliced every row, because a model name
        # contains spaces: `Micron 2400 MTFDKBA1T0QFM` put its second word into
        # the ROTA slot, and a device with NO model (zram) slid ROTA into the
        # model slot -- which is why the owner's screenshot showed /dev/sda as
        # "Type-C" and /dev/zram0 as "0". Only the final field may contain
        # spaces, so MODEL goes last and the split limit covers the rest.
        rc, out, _ = sh(
            ["lsblk", "-d", "-o", "NAME,SIZE,ROTA,TYPE,MODEL", "-n"],
            timeout=3)
        lines = out.splitlines() if out else []
        if not lines:
            self.disks_grp.add(empty_row("No block devices found", ""))
        disk_names = []
        for ln in lines:
            parts = ln.split(None, 4)
            if len(parts) < 4:
                continue
            name, size, rota, dtype = parts[:4]
            model = parts[4] if len(parts) >= 5 else ""
            # zram is compressed RAM. It reports TYPE=disk with an EMPTY model,
            # so the type column cannot filter it out and the name has to. This
            # group's own note says "physical disks"; zram is not one, and its
            # blank model is what used to leave a row reading just "0".
            if name.startswith(("zram", "loop", "sr")):
                continue
            if dtype.strip() != "disk":
                continue
            kind = "HDD" if rota.strip() == "1" else "SSD"
            self.disks_grp.add(kv_row(
                _disk_label(model, name), f"{size} · {kind}",
                subtitle=f"/dev/{name}"))
            disk_names.append(name)

        if not have("smartctl"):
            self.smart_grp.add(empty_row(
                "smartctl not installed",
                "Install smartmontools to view SMART status"))
            return
        if not disk_names:
            self.smart_grp.add(empty_row("No disks to query", ""))
            return
        for name in disk_names:
            dev = f"/dev/{name}"
            rc, out, _ = sh(["smartctl", "-H", dev], timeout=4)
            status = ""
            for line in out.splitlines():
                if "overall-health" in line.lower():
                    status = line.split(":", 1)[-1].strip()
                    break
            if not status:
                status = "needs admin (try: sudo smartctl -H /dev/X)"
                tag = "warn"
            elif "PASSED" in status.upper():
                tag = "ok"
            else:
                tag = "danger"
            row = Adw.ActionRow(title=dev, subtitle=status)
            row.add_suffix(status_pill(
                "PASS" if "PASSED" in status.upper()
                else ("?" if "admin" in status else "FAIL"),
                tag))
            self.smart_grp.add(row)

    # ── Cleanup ──────────────────────────────────────────────
    def _render_cleanup(self) -> None:
        _clear_group(self.clean_grp)
        # Trash empty
        trash = Path.home() / ".local/share/Trash/files"
        n_trash = 0
        if trash.exists():
            try:
                n_trash = len(list(trash.iterdir()))
            except Exception:
                pass
        self.clean_grp.add(action_row(
            "Empty trash",
            (f"{n_trash} item ready to delete" if n_trash == 1
             else f"{n_trash} items ready to delete") if n_trash > 0
            else "Nothing in the trash",
            "Empty",
            lambda: self._confirm_safe_delete("trash"),
            css="nyx-stor-del" if n_trash else "nyx-pill"))

        # ~/.cache total
        cache = Path.home() / ".cache"
        cache_size = self._home_cache.get(".cache", (None, 0))[0]
        self.clean_grp.add(action_row(
            "Clear user cache",
            "Everything your apps have cached  ·  "
            + (self._fmt_bytes(cache_size) if cache_size is not None
               else "size pending"),
            "Clear",
            lambda: self._confirm_safe_delete("cache"),
            css="nyx-stor-del"))

        # Browser caches
        # The subtitle says what clearing this COSTS you, not where the bytes
        # live. The glob was both unreadable and untrue to the widget: it
        # overflowed the card in the owner's screenshot, so the one row that
        # most needed reassurance ("will this log me out?") was the one whose
        # text ran off the edge. The label is now spelled out per row rather
        # than built as f"Clear {name} cache", which is what produced the
        # "Clear Thumbnail cache cache" the owner also caught.
        for label, blurb, paths in (
            ("Firefox cache",
             "Saved pages and images. Firefox re-downloads what it needs.",
             "~/.cache/mozilla/firefox/*/cache2 "
             "~/.cache/mozilla/firefox/*/startupCache"),
            ("Chromium / Chrome cache",
             "Saved pages and images. Rebuilt as you browse.",
             "~/.cache/chromium/Default/Cache "
             "~/.cache/google-chrome/Default/Cache"),
            ("Brave cache",
             "Saved pages and images. Rebuilt as you browse.",
             "~/.cache/BraveSoftware/Brave-Browser/Default/Cache"),
            ("Thumbnail cache",
             "Preview pictures for your files. Rebuilt when you open a folder.",
             "~/.cache/thumbnails"),
        ):
            self.clean_grp.add(action_row(
                f"Clear {label}",
                blurb,
                "Clear",
                lambda p=paths, n=label: self._do_cleanup(
                    ["sh", "-c", f"rm -rf {p}"],
                    f"{n} cleared")))

        # paccache
        if have("paccache"):
            self.clean_grp.add(action_row(
                "Trim pacman cache (keep latest 2 versions)",
                "Keeps the two newest versions of every installed package.",
                "Trim",
                lambda: sh_async(
                    ["pkexec", "paccache", "-rk2"],
                    lambda r: (self.toast(
                        "trimmed" if r[0] == 0 else "needs admin"),
                        self._render_mounts()),
                    timeout=60),
                css="nyx-pill-warn"))
        else:
            self.clean_grp.add(empty_row(
                "paccache not installed",
                "Install pacman-contrib to enable cache trimming"))

        # journal
        self.clean_grp.add(action_row(
            "Trim system logs",
            "Keeps the last seven days. Older entries are removed.",
            "Vacuum",
            lambda: sh_async(
                ["pkexec", "journalctl", "--vacuum-time=7d"],
                lambda r: (self.toast(
                    "vacuumed" if r[0] == 0 else "needs admin"),
                    self._render_mounts()),
                timeout=60),
            css="nyx-pill-warn"))

        # Flatpak unused
        if have("flatpak"):
            self.clean_grp.add(action_row(
                "Remove unused Flatpak runtimes",
                "Shared components no installed app still needs.",
                "Remove",
                lambda: sh_async(
                    ["flatpak", "uninstall", "--unused", "-y"],
                    lambda r: self.toast(
                        "unused removed" if r[0] == 0 else "failed"),
                    timeout=120)))


    def _do_cleanup(self, cmd, success_msg: str) -> None:
        sh_async(cmd, lambda r: (
            self.toast(success_msg if r[0] == 0 else "failed"),
            self._render_cleanup(),
            self._refresh_home_sizes(),
        ), timeout=30)

    # ── Largest files in $HOME ───────────────────────────────
    def _render_largest(self) -> None:
        _clear_group(self.large_grp)
        self.large_grp.add(action_row(
            "Find the 20 largest files in your home",
            "uses find — typically completes in a few seconds",
            "Scan",
            lambda: self._scan_largest()))
        # Render previous results, if any
        for size, path in getattr(self, "_largest_cache", []):
            row = Adw.ActionRow(
                title=Path(path).name,
                subtitle=str(path).replace(str(Path.home()), "~"))
            val = Gtk.Label(label=self._fmt_bytes(size))
            val.add_css_class("nyx-kv-value")
            row.add_suffix(val)
            btn = Gtk.Button(label="Open folder")
            btn.add_css_class("nyx-pill")
            btn.add_css_class("nyx-stor-open")
            btn.set_valign(Gtk.Align.CENTER)
            btn.connect("clicked",
                        lambda _b, p=path:
                            self._open_path(Path(p).parent))
            row.add_suffix(btn)
            self.large_grp.add(row)

    def _scan_largest(self) -> None:
        self.toast("scanning…")
        sh_async(
            ["sh", "-c",
             "find ~ -xdev -type f -not -path '*/.cache/*' "
             "-not -path '*/node_modules/*' "
             "-not -path '*/.local/share/Trash/*' "
             "-printf '%s\\t%p\\n' 2>/dev/null | sort -rn | head -20"],
            self._on_largest_done, timeout=90)

    def _on_largest_done(self, result) -> None:
        rc, out, _ = result
        if rc != 0:
            self.toast("scan failed")
            return
        items = []
        for line in out.splitlines():
            try:
                size_s, path = line.split("\t", 1)
                items.append((int(size_s), path))
            except Exception:
                continue
        self._largest_cache = items
        self._render_largest()
        self.toast(f"found {len(items)} files")


# ──────────────────────────────────────────────────────────────────────
# UPDATES — checkupdates, AUR helpers
# ──────────────────────────────────────────────────────────────────────
def _kernel_key(v: str) -> str:
    """Canonical form for comparing an installed kernel version to `uname -r`.

    WIP-657. The same kernel is spelled two ways on a stock Arch machine:

        pacman -Q linux   →  7.1.3.arch1-2      (dot before the patch marker)
        uname -r          →  7.1.3-arch1-2      (dash)

    and `uname` additionally appends the FLAVOUR of a non-default package as
    a trailing tag that the package version never carries (`6.6.30-1-lts`
    against `6.6.30-1`). Flattening every separator to one character and
    dropping that tag makes the two spellings the same string when — and
    only when — they are the same kernel. Deliberately a pure function: it
    is the thing worth testing, and it has no business touching the page.
    """
    v = (v or "").strip()
    v = re.sub(r"-(lts|zen|hardened|rt|rt-lts|xanmod)$", "", v)
    return re.sub(r"[._-]+", "-", v)


class UpdatesPage(SectionPage):
    """The calm one-decision page (WIP-651 flagship): a headline state
    card (up to date / N waiting, stamped when the check landed), the
    auto-snapshot promise stated plainly (claimed only as far as the
    snap-pac/snapper wiring really goes), ONE primary action — Review &
    install, the same streamed no-terminal pacman flow — and the quiet
    pacman-log history strip. No polling: the old 60 s timer is gone,
    reads ride page map only.

    Beneath the restyle: repo + AUR pending updates, reboot status,
    mirror refresh, auto-check timer, channel selector, last-upgrade
    timestamp. All real:
      · checkupdates / paru -Qua / yay -Qua  — pending lists
      · /var/log/pacman.log                  — last-upgrade time
      · pkexec reflector                     — mirror refresh
      · ~/.config/systemd/user/nyxus-update-check.{service,timer} — auto
      · pkexec sed on /etc/pacman.conf       — channel toggle
    """
    KEY = "updates"

    REFLECTOR_COUNTRIES = ["United States", "United Kingdom", "Germany",
                           "France", "Netherlands", "Canada", "Japan",
                           "Australia", "Singapore", "Brazil"]
    AUTOCHECK_INTERVALS = [
        ("Off",       0),
        ("Hourly",    3600),
        ("Every 6h",  21600),
        ("Daily",     86400),
        ("Weekly",    604800),
    ]

    def build(self) -> None:
        # ── WIP-651 flagship: the calm one-decision headline ──────────
        # One state card (up to date / N waiting, with the moment the
        # check landed), the auto-snapshot promise stated plainly, and
        # ONE primary action — Review & install — driving the exact
        # streamed pacman flow this page always used (update_system →
        # nyxus-pkg-helper, a native dialog, never a terminal). The
        # pending lists below the card ARE the review.
        self._pending_repo: object = "wait"   # "wait" | int | None
        self._pending_aur: object = "wait"
        self.state_grp = _KIT.KitGroup(
            title="Updates",
            note="One decision: review what's waiting, then install")
        self.add_group(self.state_grp)

        self._hl_count = Gtk.Label(label="…")
        self._hl_count.add_css_class("nyx-page-title")
        self._hl_word = Gtk.Label(label="checking for updates")
        self._hl_word.add_css_class("nyx-page-sub")
        self._hl_checked = Gtk.Label(label="")
        self._hl_checked.add_css_class("nyx-page-sub")
        hl_btn = Gtk.Button(label="Review & install")
        hl_btn.add_css_class("suggested-action")
        hl_btn.set_halign(Gtk.Align.CENTER)
        hl_btn.set_margin_top(8)
        hl_btn.connect("clicked", lambda _b: update_system(self.win))
        hl_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        hl_box.set_halign(Gtk.Align.CENTER)
        hl_box.set_margin_top(12)
        hl_box.set_margin_bottom(12)
        for w in (self._hl_count, self._hl_word, self._hl_checked, hl_btn):
            w.set_halign(Gtk.Align.CENTER)
            hl_box.append(w)
        hl_row = Adw.PreferencesRow()
        hl_row.set_activatable(False)
        hl_row.set_selectable(False)
        hl_row.set_child(hl_box)
        self.state_grp.add(hl_row)

        # The auto-snapshot promise — stated only as far as the wiring
        # really goes. snap-pac's pacman hooks snapshot before every
        # transaction WHEN a snapper config exists, and the btrfs
        # install is what creates one (GAP-1); the graphical updater
        # additionally takes its own pre-update-<stamp> point. On a
        # system without that wiring the card says so instead.
        snap_cfg_dir = Path("/etc/snapper/configs")
        try:
            snap_configured = snap_cfg_dir.is_dir() and any(
                snap_cfg_dir.iterdir())
        except Exception:
            snap_configured = None  # unreadable without privilege
        _, root_fs, _ = sh(["findmnt", "-no", "FSTYPE", "/"], timeout=3)
        root_fs = (root_fs or "").strip()
        if snap_configured:
            self.state_grp.add(kv_row(
                "A restore point is taken before every update",
                "automatic",
                "snap-pac snapshots the system before pacman changes it; "
                "roll back any time from Backup"))
        elif root_fs == "btrfs":
            self.state_grp.add(kv_row(
                "A restore point is taken before every update",
                "needs snapper",
                "the filesystem is ready — snap-pac snapshots "
                "automatically once a snapper config exists"))
        else:
            self.state_grp.add(kv_row(
                "Restore points ride every update on the btrfs install",
                "not here",
                f"this system runs {root_fs or 'an unknown filesystem'} "
                "without them — updates apply directly"))

        self.repo_grp = _KIT.KitGroup(
            title="Official repositories",
            note="Pending updates from pacman (via checkupdates — "
                        "no root required)")
        self.add_group(self.repo_grp)
        self.aur_grp = _KIT.KitGroup(
            title="AUR / foreign packages",
            note="Pending updates for AUR packages")
        self.add_group(self.aur_grp)
        self.rb_grp = _KIT.KitGroup(title="Reboot status")
        self.add_group(self.rb_grp)
        self.history_grp = _KIT.KitGroup(
            title="Update history",
            note="From /var/log/pacman.log")
        self.add_group(self.history_grp)
        self.auto_grp = _KIT.KitGroup(
            title="Auto-check schedule",
            note="Background check via systemd --user timer")
        self.add_group(self.auto_grp)
        self.mirror_grp = _KIT.KitGroup(
            title="Mirrors",
            note="Refresh /etc/pacman.d/mirrorlist via reflector "
                        "(admin prompt)")
        self.add_group(self.mirror_grp)
        self.channel_grp = _KIT.KitGroup(
            title="Update channel",
            note="Stable (default) or include [testing] / "
                        "[community-testing] (faster updates, more risk)")
        self.add_group(self.channel_grp)
        tools = _KIT.KitGroup(title="Tools")
        self.add_group(tools)
        tools.add(action_row(
            "Open NYXUS Updater",
            "Graphical update center (repos + AUR + flatpak), "
            "keybind Super + Ctrl + U",
            "Open",
            lambda: fire_and_forget("nyxus-updater"),
            css="nyx-pill-ok"))
        tools.add(action_row(
            "Run full system upgrade",
            "Snapshots first when snapper is available, then upgrades "
            "(asks for your password)",
            "Run",
            lambda: update_system(self.win)))

        # ── WIP-730 · the PRECISE tool, placed ahead of the sledgehammer ──
        # This is where the thought happens: a person is on the Updates
        # page because an update broke something, and "undo the last
        # update" is an Updates-page sentence, not a Backup-page one. The
        # restore-point list below stays exactly where it was — it is the
        # bigger hammer, and it is offered second on purpose.
        undo_group(
            self,
            note="Reverts just that one update's files. Everything you "
                 "have done since is left alone — this is not a rollback.")

        # One-click path back when an update breaks the machine.
        rollback = _KIT.KitGroup(
            title="If undoing the last update isn't enough",
            note="Suxyn keeps snapper restore points. Roll back "
                        "from Backup — no terminal required.")
        self.add_group(rollback)
        rollback.add(action_row(
            "Open Backup → restore points",
            "Pick a snapshot and roll back",
            "Open",
            lambda: self._jump_to("backup"),
            css="nyx-pill-ok"))
        rollback.add(action_row(
            "Create a restore point now",
            "Do this before a big upgrade",
            "Create",
            lambda: self._jump_to("backup")))

        for helper in ("paru", "yay"):
            if have(helper):
                tools.add(action_row(
                    f"AUR upgrade ({helper})",
                    f"{helper} -Syu — includes AUR &amp; repos",
                    "Run",
                    lambda h=helper:
                        update_system(self.win)))

        self._render()
        # WIP-651 flagship: no polling. The old 60 s schedule_refresh is
        # gone — reads ride the page becoming visible instead (the same
        # no-poll law 13q22 holds the swirl chips to). build() itself
        # just read everything, so the first map after construction is
        # skipped; every later visit re-reads repo/AUR/history once.
        self._built_fresh = True
        self.connect("map", self._on_map)

    # The rollback rows above call self._jump_to. Historically the method
    # only existed on AboutPage (every other caller AttributeError'd —
    # WIP-655); BJ gave this page a verbatim mirror mid-split, and the
    # WIP-655 close (2026-08-15, BO) hoisted the one copy onto the
    # SectionPage chassis in nyxus_settings.py, where every page now
    # inherits it. The mirror is folded into the inherited copy.

    def _on_map(self, *_a) -> None:
        if self._built_fresh:
            self._built_fresh = False
            return
        self._tick()

    def _tick(self) -> bool:
        self._render_repo()
        self._render_aur()
        self._render_history()
        return True

    # ── the headline state, computed from the same async results the
    #    pending lists render — never a second read ────────────────────
    def _update_headline(self) -> None:
        r, a = self._pending_repo, self._pending_aur
        if r == "wait" or a == "wait":
            return  # still checking; the arriving result re-calls
        self._hl_checked.set_text(
            "checked " + datetime.now().strftime("%H:%M"))
        known = [x for x in (r, a) if isinstance(x, int)]
        self.clear_pills()
        if not known:
            self._hl_count.set_text("?")
            self._hl_word.set_text(
                "can't check — install pacman-contrib")
            self.add_pill(status_pill("unknown", "warn"))
            return
        total = sum(known)
        if total == 0:
            self._hl_count.set_text("✓")
            self._hl_word.set_text("up to date")
            self.add_pill(status_pill("up to date", "ok"))
        else:
            self._hl_count.set_text(str(total))
            self._hl_word.set_text(
                "update waiting" if total == 1 else "updates waiting")
            self.add_pill(status_pill(f"{total} waiting", "warn"))

    def _render(self) -> None:
        self._render_repo()
        self._render_aur()
        self._render_reboot()
        self._render_history()
        self._render_autocheck()
        self._render_mirrors()
        self._render_channel()

    # ── Repo + AUR ───────────────────────────────────────────
    def _render_repo(self) -> None:
        _clear_group(self.repo_grp)
        self._pending_repo = "wait"
        if not have("checkupdates"):
            self.repo_grp.add(empty_row(
                "checkupdates not installed",
                "Install pacman-contrib to query pending updates without "
                "needing root"))
            self._pending_repo = None
            self._update_headline()
            return
        self.repo_grp.add(kv_row("Status", "checking…"))
        sh_async(["checkupdates"], self._on_repo, timeout=30)

    def _on_repo(self, result) -> None:
        rc, out, _ = result
        _clear_group(self.repo_grp)
        if rc == 2:
            self.repo_grp.add(kv_row("Status", "up to date ✓"))
            self._pending_repo = 0
            self._update_headline()
            return
        lines = [l for l in out.splitlines() if l.strip()]
        n = len(lines)
        # rc 0 = a real list; anything else (rc 1: no network, db locked)
        # is "unknown", never counted as zero — the headline stays honest.
        self._pending_repo = n if rc == 0 else None
        self._update_headline()
        self.repo_grp.add(kv_row(
            "Pending", str(n),
            "click 'Review &amp; install' above to apply"))
        for line in lines[:25]:
            parts = line.split()
            if len(parts) >= 4:
                self.repo_grp.add(kv_row(
                    parts[0], f"{parts[1]} → {parts[3]}"))
        if n > 25:
            self.repo_grp.add(kv_row(
                "+ more", f"{n - 25} additional packages"))
        # Persist last-checked timestamp
        try:
            (Path.home() / ".config/nyxus").mkdir(parents=True, exist_ok=True)
            (Path.home() / ".config/nyxus/last_update_check").write_text(
                datetime.now().isoformat())
        except Exception:
            pass

    def _render_aur(self) -> None:
        _clear_group(self.aur_grp)
        self._pending_aur = "wait"
        helper = "paru" if have("paru") else ("yay" if have("yay") else "")
        if not helper:
            self.aur_grp.add(empty_row(
                "No AUR helper installed",
                "Install paru or yay to track AUR updates"))
            # No helper = nothing AUR-tracked on this system; the repo
            # count alone is the whole truth of the headline.
            self._pending_aur = 0
            self._update_headline()
            return
        self.aur_grp.add(kv_row("Status", "checking…"))
        sh_async([helper, "-Qua"], self._on_aur, timeout=60)

    def _on_aur(self, result) -> None:
        rc, out, _ = result
        _clear_group(self.aur_grp)
        lines = [l for l in out.splitlines() if l.strip()]
        if not lines:
            self.aur_grp.add(kv_row("Status", "up to date ✓"))
            self._pending_aur = 0
            self._update_headline()
            return
        self._pending_aur = len(lines)
        self._update_headline()
        self.aur_grp.add(kv_row("Pending", str(len(lines))))
        for line in lines[:25]:
            parts = line.split()
            if len(parts) >= 4:
                self.aur_grp.add(kv_row(
                    parts[0], f"{parts[1]} → {parts[3]}"))

    # ── Reboot status ────────────────────────────────────────
    def _render_reboot(self) -> None:
        _clear_group(self.rb_grp)
        running_kernel = sh(["uname", "-r"], timeout=2)[1].strip()
        rc_k, ik, _ = sh(["pacman", "-Q", "linux"], timeout=2)
        installed_kernel = ik.strip().split(" ")[-1] if ik else "?"
        # WIP-657. This was `installed_kernel.split("-")[0] in running_kernel`,
        # which on stock Arch compares two strings that CANNOT match: pacman
        # prints `7.1.3.arch1-2` (the arch patch marker joined with a DOT) and
        # `uname -r` prints `7.1.3-arch1-2` (a DASH), so the test was
        # "7.1.3.arch1" in "7.1.3-arch1-2" → always False. The page therefore
        # showed the destructive-adjacent "⚠ Reboot recommended · kernel
        # differs from running" on EVERY visit, on a machine running exactly
        # the kernel it has installed — the standing-false-warning class, and
        # the fastest way to teach a user to ignore a real warning.
        kernel_known = rc_k == 0 and installed_kernel not in ("", "?")
        kernel_match = kernel_known and (
            _kernel_key(installed_kernel) == _kernel_key(running_kernel))
        self.rb_grp.add(kv_row("Running kernel", running_kernel))
        self.rb_grp.add(kv_row("Installed kernel", installed_kernel))

        # Check critical packages: systemd, glibc — mtime > boot time?
        rc, btime, _ = sh(
            ["sh", "-c", "stat -c %Y /proc/1"], timeout=2)
        try:
            boot_ts = int(btime.strip())
        except Exception:
            boot_ts = 0
        critical_changed = []
        for pkg in ("systemd", "glibc", "linux", "linux-zen", "linux-lts"):
            rc, mt, _ = sh(
                ["sh", "-c",
                 f"stat -c %Y /var/lib/pacman/local/{pkg}-* 2>/dev/null "
                 "| sort -n | tail -1"], timeout=2)
            try:
                ts = int(mt.strip())
                if ts > boot_ts:
                    critical_changed.append(pkg)
            except Exception:
                continue

        # An UNREADABLE kernel state is not a reason to offer a reboot. If
        # `pacman -Q linux` did not answer (a linux-zen/-lts-only machine, or
        # a pacman that failed), we do not know whether the running kernel is
        # the installed one — and HEMERA's rule applies in both directions:
        # unknown is never green, and it is never a red alarm either. The
        # critical-package mtime half below is unaffected and still stands on
        # its own (WIP-657 says so explicitly).
        needs_reboot = (kernel_known and not kernel_match) or bool(critical_changed)
        if needs_reboot:
            why = []
            if kernel_known and not kernel_match:
                why.append("kernel differs from running")
            if critical_changed:
                why.append("upgraded since boot: "
                          + ", ".join(critical_changed))
            row = Adw.ActionRow(
                title="⚠ Reboot recommended",
                subtitle=" · ".join(why))
            btn = Gtk.Button(label="Reboot now")
            btn.add_css_class("nyx-pill-warn")
            btn.set_valign(Gtk.Align.CENTER)
            btn.connect("clicked", lambda _b: self._confirm_reboot())
            row.add_suffix(btn)
            self.rb_grp.add(row)
        elif kernel_known:
            self.rb_grp.add(kv_row(
                "Status", "running kernel matches installed ✓"))
        else:
            self.rb_grp.add(kv_row(
                "Status", "installed kernel unknown",
                "pacman -Q linux did not answer — this build may be running "
                "a different kernel package"))

    def _confirm_reboot(self) -> None:
        dlg = Adw.MessageDialog(
            transient_for=self.win,
            heading="Reboot now?",
            body="All unsaved work will be lost. Continue?")
        dlg.add_response("cancel", "Cancel")
        dlg.add_response("ok", "Reboot")
        dlg.set_response_appearance("ok", Adw.ResponseAppearance.DESTRUCTIVE)
        dlg.connect("response", lambda d, resp:
                    sh_async(["systemctl", "reboot"], None, timeout=4)
                    if resp == "ok" else None)
        dlg.present()

    # ── History ──────────────────────────────────────────────
    def _render_history(self) -> None:
        _clear_group(self.history_grp)
        log_p = Path("/var/log/pacman.log")
        if not log_p.exists():
            self.history_grp.add(empty_row(
                "No pacman log found",
                "/var/log/pacman.log is missing"))
            return
        # Last upgrade timestamp
        rc, out, _ = sh(
            ["sh", "-c",
             "grep -E 'starting full system upgrade' "
             "/var/log/pacman.log | tail -1"], timeout=4)
        last_full = out.strip()
        m = re.match(r"^\[([^\]]+)\]", last_full)
        if m:
            self.history_grp.add(kv_row(
                "Last full upgrade", m.group(1)))
        else:
            self.history_grp.add(kv_row(
                "Last full upgrade", "(no record)"))

        # Last 5 upgrades
        rc, out, _ = sh(
            ["sh", "-c",
             "grep -E '\\[ALPM\\] upgraded' /var/log/pacman.log "
             "| tail -5"], timeout=4)
        for line in out.splitlines():
            mm = re.match(
                r"^\[([^\]]+)\].*upgraded\s+(\S+)\s+\(([^)]+)\)", line)
            if mm:
                self.history_grp.add(kv_row(
                    mm.group(2), mm.group(3),
                    subtitle=mm.group(1)))

        # Last-checked
        check_p = Path.home() / ".config/nyxus/last_update_check"
        if check_p.exists():
            try:
                self.history_grp.add(kv_row(
                    "Last checked (NYXUS)",
                    check_p.read_text().strip()[:19]))
            except Exception:
                pass

    # ── Auto-check timer ─────────────────────────────────────
    def _render_autocheck(self) -> None:
        _clear_group(self.auto_grp)
        prefs = load_prefs().get("updates", {})
        cur = int(prefs.get("autocheck_secs", 0))
        labels = [n for n, _ in self.AUTOCHECK_INTERVALS]
        secs   = [s for _, s in self.AUTOCHECK_INTERVALS]
        try:
            sel = secs.index(cur)
        except ValueError:
            sel = 0
        row = Adw.ActionRow(
            title="Check for updates automatically",
            subtitle="runs `checkupdates` and writes the count to "
                     "~/.config/nyxus/pending_count")
        dd = Gtk.DropDown.new_from_strings(labels)
        dd.set_selected(sel)
        dd.set_valign(Gtk.Align.CENTER)
        dd.connect("notify::selected",
                   lambda d, _p, ss=secs: self._on_autocheck_changed(d, ss))
        row.add_suffix(dd)
        self.auto_grp.add(row)

    def _on_autocheck_changed(self, dd, secs_list: list) -> None:
        idx = dd.get_selected()
        if not (0 <= idx < len(secs_list)):
            return
        secs = secs_list[idx]
        prefs = load_prefs()
        prefs.setdefault("updates", {})["autocheck_secs"] = secs
        save_prefs(prefs)
        self._sync_autocheck_unit(secs)
        self.toast("auto-check " + ("off" if secs == 0
                   else f"every {secs}s"))

    def _sync_autocheck_unit(self, secs: int) -> None:
        unit_dir = Path.home() / ".config/systemd/user"
        unit_dir.mkdir(parents=True, exist_ok=True)
        svc = unit_dir / "nyxus-update-check.service"
        tmr = unit_dir / "nyxus-update-check.timer"
        if secs <= 0:
            sh_async(
                ["systemctl", "--user", "disable", "--now",
                 "nyxus-update-check.timer"],
                None, timeout=4)
            for p in (svc, tmr):
                try:
                    p.unlink()
                except FileNotFoundError:
                    pass
            return
        svc.write_text(textwrap.dedent("""\
            [Unit]
            Description=NYXUS pending-updates check

            [Service]
            Type=oneshot
            ExecStart=/bin/sh -c 'mkdir -p ~/.config/nyxus && checkupdates 2>/dev/null | wc -l > ~/.config/nyxus/pending_count; date -Iseconds > ~/.config/nyxus/last_update_check'
            """))
        tmr.write_text(textwrap.dedent(f"""\
            [Unit]
            Description=NYXUS pending-updates check (every {secs}s)

            [Timer]
            OnBootSec=2min
            OnUnitActiveSec={secs}s
            Persistent=true

            [Install]
            WantedBy=timers.target
            """))
        sh_async(
            ["systemctl", "--user", "daemon-reload"],
            lambda _r: sh_async(
                ["systemctl", "--user", "enable", "--now",
                 "nyxus-update-check.timer"],
                None, timeout=4),
            timeout=4)

    # ── Mirrors ──────────────────────────────────────────────
    def _render_mirrors(self) -> None:
        _clear_group(self.mirror_grp)
        if not have("reflector"):
            self.mirror_grp.add(action_row(
                "Install reflector",
                "Refreshes your mirror list by speed and freshness",
                "Install",
                lambda: install_packages(self.win, "reflector", "reflector"),
                css="nyx-pill-ok"))
            return
        prefs = load_prefs().get("updates", {})
        country = prefs.get("mirror_country", "United States")
        row = Adw.ActionRow(
            title="Mirror country",
            subtitle="reflector picks the fastest N mirrors in this country")
        dd = Gtk.DropDown.new_from_strings(self.REFLECTOR_COUNTRIES)
        try:
            dd.set_selected(self.REFLECTOR_COUNTRIES.index(country))
        except ValueError:
            dd.set_selected(0)
        dd.set_valign(Gtk.Align.CENTER)
        dd.connect("notify::selected",
                   lambda d, _p: self._on_country_changed(d))
        row.add_suffix(dd)
        self.mirror_grp.add(row)

        self.mirror_grp.add(action_row(
            "Refresh mirror list now",
            f"reflector --country '{country}' --age 6 --sort rate "
            "--save /etc/pacman.d/mirrorlist",
            "Refresh",
            lambda c=country: sh_async(
                ["pkexec", "sh", "-c",
                 f"reflector --country '{c}' --age 6 --sort rate "
                 f"--save /etc/pacman.d/mirrorlist && pacman -Syy"],
                lambda r: self.toast(
                    "mirrors refreshed" if r[0] == 0 else "needs admin"),
                timeout=120),
            css="nyx-pill"))

    def _on_country_changed(self, dd) -> None:
        idx = dd.get_selected()
        if not (0 <= idx < len(self.REFLECTOR_COUNTRIES)):
            return
        country = self.REFLECTOR_COUNTRIES[idx]
        prefs = load_prefs()
        prefs.setdefault("updates", {})["mirror_country"] = country
        save_prefs(prefs)
        self.toast(f"mirror country → {country}")
        self._render_mirrors()

    # ── Channel selector (stable / testing) ──────────────────
    def _render_channel(self) -> None:
        _clear_group(self.channel_grp)
        try:
            txt = Path("/etc/pacman.conf").read_text(errors="ignore")
        except Exception:
            self.channel_grp.add(empty_row(
                "/etc/pacman.conf not readable", ""))
            return
        # Parse: a [testing] section with uncommented Include = ... = enabled
        testing_on = re.search(
            r"^\s*\[testing\]\s*\n([^\[]*?)Include\s*=",
            txt, re.MULTILINE) is not None
        comm_testing_on = re.search(
            r"^\s*\[community-testing\]\s*\n([^\[]*?)Include\s*=",
            txt, re.MULTILINE) is not None

        for label, section, current in (
            ("[testing]",           "testing",           testing_on),
            ("[community-testing]", "community-testing", comm_testing_on),
        ):
            row = Adw.ActionRow(
                title=label,
                subtitle="WARNING: enabling brings unstable packages — "
                         "may break your system")
            sw = Gtk.Switch()
            sw.set_valign(Gtk.Align.CENTER)
            sw.set_active(current)
            sw.connect("notify::active",
                       lambda s, _p, sec=section:
                           self._on_channel_toggled(s, sec))
            row.add_suffix(sw)
            self.channel_grp.add(row)

    def _on_channel_toggled(self, sw, section: str) -> None:
        on = sw.get_active()
        # Idempotent: enable = uncomment [section] + Include line
        # disable = comment them out
        if on:
            # Enable: uncomment if commented, else append a fresh block
            cmd = f"""set -e
if grep -qE '^\\s*#\\s*\\[{section}\\]' /etc/pacman.conf; then
  sed -i -E '/^#\\s*\\[{section}\\]/,/^#\\s*Include/ s/^#//' /etc/pacman.conf
elif ! grep -qE '^\\s*\\[{section}\\]' /etc/pacman.conf; then
  printf '\\n[{section}]\\nInclude = /etc/pacman.d/mirrorlist\\n' >> /etc/pacman.conf
fi
pacman -Syy
"""
        else:
            cmd = (
                f"sed -i -E '/^\\[{section}\\]/,/^Include/ "
                f"s/^([^#].*)/#\\1/' /etc/pacman.conf && pacman -Syy")
        sh_async(
            ["pkexec", "sh", "-c", cmd],
            lambda r: (self.toast(
                f"{section} " + ("enabled" if on else "disabled")
                if r[0] == 0 else "needs admin / failed"),
                self._render_channel()),
            timeout=60)


# ──────────────────────────────────────────────────────────────────────
# APP PERMISSIONS — per-Flatpak sandbox overrides.
#
# Real reads/writes via `flatpak override --show <app>` and
# `flatpak override --user <app> --(no-)talk-name=…` etc. Lists every
# installed Flatpak app, exposes the four most-asked toggles
# (camera, microphone, network, full filesystem). For deeper control
# the user can launch `flatseal` from the same page.
# ──────────────────────────────────────────────────────────────────────
class AppPermissionsPage(SectionPage):
    KEY = "app_perms"
    STANDARD_KEYBIND_TOKENS = []  # no natural keybinds
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("Reset ALL flatpak overrides",
         "Wipes every per-app permission override globally",
         "Reset all",
         lambda: sh_async(
             ["bash", "-lc",
              "rm -rf ~/.local/share/flatpak/overrides/*"],
             None, timeout=4)),
        ("Open overrides folder",
         "~/.local/share/flatpak/overrides/",
         "Open",
         lambda: fire_and_forget(
             "xdg-open ~/.local/share/flatpak/overrides")),
        ("Install Flatseal",
         "Full GUI for every Flatpak permission (community standard)",
         "Install",
         lambda: show_output(
             "Install Flatseal",
             "flatpak install -y flathub com.github.tchx84.Flatseal", None,
             subtitle="Downloading from Flathub…", timeout=600)),
    ]

    # Permission table — the four most-asked Flatpak sandbox toggles.
    # Each entry maps the user-facing label to:
    #   · ini_key + ini_val  — the canonical INI form printed by
    #     `flatpak override --user --show` (e.g. `filesystems=!host`).
    #   · cli_grant          — flag to RESTORE access (positive).
    #   · cli_revoke         — flag to REVOKE access (the `--no…`
    #     form). Using these explicit canonical flags is far more
    #     robust than the previous string-substitution hack.
    PERMS = (
        # label,        subtitle,                  ini_key,      ini_val,     cli_grant,                 cli_revoke
        ("Camera",      "Webcam (v4l2)",           "devices",    "all",       "--device=all",            "--nodevice=all"),
        ("Microphone",  "Audio capture",           "sockets",    "pulseaudio", "--socket=pulseaudio",     "--nosocket=pulseaudio"),
        ("Network",     "Outbound network",        "shared",     "network",   "--share=network",         "--unshare=network"),
        ("Full filesystem", "Read/write /home AND /", "filesystems", "host",   "--filesystem=host",       "--nofilesystem=host"),
    )

    def build(self) -> None:
        if not have("flatpak"):
            self.add_group(empty_group(
                "flatpak not installed",
                "Install flatpak to manage app permissions"))
            self.add_pill(status_pill("flatpak", "warn"))
            return

        head = _KIT.KitGroup(
            title="Sandboxed apps",
            note="Per-app permissions for installed Flatpaks. "
                        "Toggles below write to the user override store "
                        "(~/.local/share/flatpak/overrides/<app>).")
        self.add_group(head)
        rc, out, _ = sh(["flatpak", "list", "--app",
                         "--columns=application,name"], timeout=5)
        apps: list[tuple[str, str]] = []
        for ln in (out or "").splitlines():
            ln = ln.strip()
            if not ln: continue
            parts = ln.split("\t")
            if len(parts) >= 2:
                apps.append((parts[0].strip(), parts[1].strip()))
            else:
                apps.append((parts[0], parts[0]))
        if not apps:
            self.add_group(empty_group(
                "No Flatpak apps installed",
                "Install some from the Software Store first"))
            self.add_pill(status_pill("flatpak", "ok"))
            return

        # Quick-launch row for the gold-standard GUI (Flatseal). Open
        # via xdg-open so we don't care which command name distros use.
        if have("flatseal") or have("com.github.tchx84.Flatseal"):
            head.add(action_row(
                "Open Flatseal",
                "Full GUI for every Flatpak permission",
                "Launch",
                lambda: fire_and_forget(
                    "flatseal" if have("flatseal")
                    else "com.github.tchx84.Flatseal")))
        else:
            head.add(empty_row(
                "Install Flatseal for advanced permissions",
                "flatpak install flathub com.github.tchx84.Flatseal"))

        for app_id, app_name in apps[:30]:  # cap to keep page snappy
            grp = _KIT.KitGroup(title=app_name,
                                       note=app_id)
            self.add_group(grp)
            rc2, ov, _ = sh(
                ["flatpak", "override", "--user", "--show", app_id],
                timeout=3)
            ov_text = ov or ""
            for label, sub, ini_key, ini_val, grant, revoke in self.PERMS:
                negated = self._is_perm_blocked(ov_text, ini_key, ini_val)
                sw = Adw.SwitchRow(title=label, subtitle=sub)
                # Programmatic-set guard: when the rollback path flips
                # the switch back to its real value after a failed
                # `flatpak override`, we MUST NOT re-fire the toggle
                # handler — otherwise we infinite-loop the failing
                # command. Plain attribute on the widget; checked at
                # the top of _toggle_perm.
                sw._nyxus_suppress = False
                sw.set_active(not negated)
                sw.connect(
                    "notify::active",
                    lambda s, _p, a=app_id, g=grant, rv=revoke, lbl=label:
                        self._toggle_perm(s, a, g, rv, lbl))
                grp.add(sw)

        self.add_pill(status_pill("flatpak", "ok"))

    def _is_perm_blocked(self, ov_text: str, ini_key: str,
                         ini_val: str) -> bool:
        """Detect a revocation in the INI text printed by
        `flatpak override --user --show`. Lines look like:
            shared=network;
            sockets=!pulseaudio;wayland;
        We split each `key=…` line on `;`, strip, and check for the
        canonical negated form `!ini_val`."""
        for ln in ov_text.splitlines():
            ln = ln.strip()
            if "=" not in ln or not ln.startswith(ini_key + "="):
                continue
            vals = [v.strip() for v in ln.split("=", 1)[1].split(";")]
            if f"!{ini_val}" in vals:
                return True
        return False

    def _toggle_perm(self, sw, app_id: str, grant: str,
                     revoke: str, label: str) -> None:
        """Apply a single override. Fail-loud: the toast reflects the
        REAL exit code from flatpak, not just the user's intent."""
        # Re-entrancy guard. The rollback path below flips the switch
        # programmatically; we must skip the resulting notify::active
        # so we don't loop the failing command forever. Lambdas can't
        # be unblocked via handler_block_by_func, so we use a flag.
        if getattr(sw, "_nyxus_suppress", False):
            return
        active = sw.get_active()
        flag = grant if active else revoke
        cmd = ["flatpak", "override", "--user", flag, app_id]

        def done(result: tuple) -> None:
            rc, _out, err = result
            if rc == 0:
                self.toast(f"{label}: {'ON' if active else 'OFF'}")
            else:
                msg = (err or "flatpak override failed")[:140]
                log.warning("flatpak override failed for %s: %s",
                            app_id, msg)
                # Revert the switch to match reality without re-firing
                # the handler.
                sw._nyxus_suppress = True
                try:
                    sw.set_active(not active)
                finally:
                    sw._nyxus_suppress = False
                self.toast(f"{label}: failed — {msg}")
        sh_async(cmd, done, timeout=8)

    # WIP-656 (2026-08-15, BO): `_on_scale_value` sat here, at the tail
    # of AppPermissionsPage — a pre-split misplacement; this page has no
    # scale slider and never called it. Its only caller is
    # AccessibilityPage's "Text scale" slider, so the method moved to
    # that class in nyxus_settings_pages_personal.py. Before the move
    # the slider's debounced commit raised AttributeError on every drag,
    # swallowed into log.warning by `debounced` — the false-quiet class.


# ──────────────────────────────────────────────────────────────────────
# USERS — current user, groups, password change
# ──────────────────────────────────────────────────────────────────────
class UsersPage(SectionPage):
    STANDARD_KEYBIND_TOKENS = []
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("Change password",
         "Change your account password in a native form",
         "Change",
         lambda: show_password_change(None)),
        ("Show all groups for current user",
         "Every group your account belongs to",
         "Show",
         lambda: show_output("Your groups", "groups; echo; id", None)),
        ("Show all system accounts (read-only)",
         "Every account the system knows about",
         "Show",
         lambda: show_output("System accounts", "cat /etc/passwd", None)),
    ]
    """Local account management. All real:
      · pkexec useradd / userdel / passwd / chfn / gpasswd
      · ~/.face                — avatar (symlink for accountsservice)
      · /var/lib/AccountsService/users/<u>  — Icon= line
      · loginctl list-sessions  — active sessions
    """
    KEY = "users"

    def build(self) -> None:
        self.cur_grp = _KIT.KitGroup(title="Current account")
        self.add_group(self.cur_grp)
        self.others_grp = _KIT.KitGroup(
            title="Other accounts",
            note="Local accounts with UID ≥ 1000")
        self.add_group(self.others_grp)
        self.add_grp = _KIT.KitGroup(
            title="Add a new account",
            note="Creates the home directory, sets the password, "
                        "optionally grants sudo via the wheel group")
        self.add_group(self.add_grp)
        self.sudoers_grp = _KIT.KitGroup(
            title="Sudo rules",
            note="Members of the wheel group can run sudo")
        self.add_group(self.sudoers_grp)
        self.sessions_grp = _KIT.KitGroup(title="Active sessions")
        self.add_group(self.sessions_grp)

        self._render()
        self.schedule_refresh(15000, self._tick)

    def _tick(self) -> bool:
        self._render_sessions()
        return True

    def _render(self) -> None:
        self._render_current()
        self._render_others()
        self._render_add()
        self._render_sudoers()
        self._render_sessions()
        self.clear_pills()
        rc, user, _ = sh(["whoami"], timeout=2)
        self.add_pill(status_pill(user.strip(), "ok"))

    # ── Helpers ──────────────────────────────────────────────
    @staticmethod
    def _whoami() -> str:
        rc, u, _ = sh(["whoami"], timeout=2)
        return u.strip()

    @staticmethod
    def _passwd_entry(user: str) -> dict:
        rc, fn, _ = sh(["getent", "passwd", user], timeout=2)
        if rc != 0 or not fn.strip():
            return {}
        p = fn.strip().split(":")
        if len(p) < 7:
            return {}
        return {"name": p[0], "uid": p[2], "gid": p[3],
                "gecos": p[4], "home": p[5], "shell": p[6]}

    @staticmethod
    def _user_groups(user: str) -> list:
        rc, out, _ = sh(["id", "-Gn", user], timeout=2)
        return out.strip().split() if rc == 0 else []

    @staticmethod
    def _list_real_users() -> list:
        rc, out, _ = sh(["getent", "passwd"], timeout=3)
        users = []
        for line in out.splitlines():
            p = line.split(":")
            if len(p) < 7:
                continue
            try:
                uid = int(p[2])
            except ValueError:
                continue
            if uid >= 1000 and p[0] != "nobody":
                users.append((p[0], p[2], p[4] or "", p[6]))
        return sorted(users)

    # ── Current account ──────────────────────────────────────
    def _render_current(self) -> None:
        _clear_group(self.cur_grp)
        user = self._whoami()
        info = self._passwd_entry(user)
        groups = self._user_groups(user)
        is_admin = "wheel" in groups

        self.cur_grp.add(kv_row("Username", user))
        if info:
            self.cur_grp.add(kv_row("UID", info["uid"]))
            self.cur_grp.add(kv_row("Home", info["home"]))
            self.cur_grp.add(kv_row("Shell", info["shell"]))
        self.cur_grp.add(kv_row(
            "Account type", "Administrator" if is_admin else "Standard",
            "wheel group" if is_admin else "no sudo access"))
        self.cur_grp.add(kv_row(
            "Groups", " ".join(groups) if groups else "(none)"))

        # Full name (GECOS) editor — pkexec chfn
        gecos_row = Adw.ActionRow(
            title="Display name",
            subtitle="shown in greeters, file managers, etc.")
        entry = Gtk.Entry()
        entry.set_text(info.get("gecos", "").split(",")[0])
        entry.set_size_request(220, -1)
        entry.set_valign(Gtk.Align.CENTER)
        entry.connect("activate", lambda e, u=user:
                      self._set_gecos(u, e.get_text().strip()))
        gecos_row.add_suffix(entry)
        self.cur_grp.add(gecos_row)

        # Password
        self.cur_grp.add(action_row(
            "Change my password",
            "Change your account password",
            "Change",
            lambda: show_password_change(self.win)))

        # Avatar
        face = Path.home() / ".face"
        face_row = Adw.ActionRow(
            title="Avatar",
            subtitle=str(face) + (
                "  ·  set ✓" if face.exists() else "  ·  not set"))
        btn = Gtk.Button(label="Choose…")
        btn.add_css_class("nyx-pill")
        btn.set_valign(Gtk.Align.CENTER)
        btn.connect("clicked", lambda _b: self._pick_avatar())
        face_row.add_suffix(btn)
        self.cur_grp.add(face_row)

        # Shell editor
        self.cur_grp.add(action_row(
            "Change my shell",
            "Pick your login shell",
            "Edit",
            lambda: show_shell_change(self.win)))

    def _set_gecos(self, user: str, full_name: str) -> None:
        sh_async(
            ["pkexec", "chfn", "-f", full_name, user],
            lambda r: (self.toast(
                f"name → {full_name}" if r[0] == 0 else "needs admin"),
                self._render_current()),
            timeout=10)

    def _pick_avatar(self) -> None:
        dlg = Gtk.FileChooserNative(
            title="Pick an avatar image",
            transient_for=self.win,
            action=Gtk.FileChooserAction.OPEN,
            accept_label="Use",
            cancel_label="Cancel")
        flt = Gtk.FileFilter()
        flt.set_name("Images")
        for p in ("png", "jpg", "jpeg", "webp"):
            flt.add_pattern(f"*.{p}")
        dlg.add_filter(flt)
        dlg.connect("response", self._on_avatar_picked)
        dlg.show()
        # Keep ref so it isn't GC'd
        self._avatar_dlg = dlg

    def _on_avatar_picked(self, dlg, resp) -> None:
        if resp != Gtk.ResponseType.ACCEPT:
            dlg.destroy()
            return
        f = dlg.get_file()
        dlg.destroy()
        if not f:
            return
        src = f.get_path()
        face = Path.home() / ".face"
        try:
            shutil.copy2(src, face)
            face.chmod(0o644)
            self.toast(f"avatar → {face.name}")
            # Also update accountsservice if available
            user = self._whoami()
            asu = Path(f"/var/lib/AccountsService/users/{user}")
            if asu.parent.exists():
                sh_async(
                    ["pkexec", "sh", "-c",
                     f"mkdir -p /var/lib/AccountsService/users && "
                     f"printf '[User]\\nIcon={face}\\n' > "
                     f"/var/lib/AccountsService/users/{user}"],
                    lambda r: None, timeout=6)
            self._render_current()
        except Exception as e:
            self.toast(f"failed: {e}")

    # ── Other accounts ───────────────────────────────────────
    def _render_others(self) -> None:
        _clear_group(self.others_grp)
        me = self._whoami()
        others = [u for u in self._list_real_users() if u[0] != me]
        if not others:
            self.others_grp.add(empty_row(
                "No other user accounts",
                "This system has only your account"))
            return
        for name, uid, gecos, shell in others[:30]:
            groups = self._user_groups(name)
            is_admin = "wheel" in groups
            row = Adw.ActionRow(
                title=name + (f"  ·  {gecos}" if gecos else ""),
                subtitle=f"uid {uid}  ·  {shell}  ·  "
                         f"{'Administrator' if is_admin else 'Standard'}")

            # Toggle admin
            admin_btn = Gtk.Button(
                label="Demote" if is_admin else "Make admin")
            admin_btn.add_css_class(
                "nyx-pill-warn" if is_admin else "nyx-pill")
            admin_btn.set_valign(Gtk.Align.CENTER)
            admin_btn.connect(
                "clicked",
                lambda _b, u=name, on=not is_admin:
                    self._toggle_admin(u, on))
            row.add_suffix(admin_btn)

            # Reset password
            pwd_btn = Gtk.Button(label="Set password")
            pwd_btn.add_css_class("nyx-pill")
            pwd_btn.set_valign(Gtk.Align.CENTER)
            pwd_btn.connect(
                "clicked",
                lambda _b, u=name: show_set_user_password(self.win, u))
            row.add_suffix(pwd_btn)

            # Delete
            del_btn = Gtk.Button(label="Delete")
            del_btn.add_css_class("nyx-pill-warn")
            del_btn.set_valign(Gtk.Align.CENTER)
            del_btn.connect(
                "clicked",
                lambda _b, u=name: self._confirm_delete_user(u))
            row.add_suffix(del_btn)

            self.others_grp.add(row)

    def _toggle_admin(self, user: str, on: bool) -> None:
        cmd = (["pkexec", "gpasswd", "-a", user, "wheel"] if on
               else ["pkexec", "gpasswd", "-d", user, "wheel"])
        sh_async(
            cmd,
            lambda r: (self.toast(
                f"{user} {'now admin' if on else 'demoted'}"
                if r[0] == 0 else "failed"),
                self._render_others()),
            timeout=10)

    def _confirm_delete_user(self, user: str) -> None:
        dlg = Adw.MessageDialog(
            transient_for=self.win,
            heading=f"Delete user {user}?",
            body=f"This will run:\n  pkexec userdel -r {user}\n\n"
                 f"The home directory /home/{user} and all its contents "
                 f"will be permanently deleted. This cannot be undone.")
        dlg.add_response("cancel", "Cancel")
        dlg.add_response("ok", "Delete")
        dlg.set_response_appearance("ok", Adw.ResponseAppearance.DESTRUCTIVE)
        dlg.set_default_response("cancel")
        dlg.connect("response",
                    lambda d, resp, u=user: self._do_delete_user(resp, u))
        dlg.present()

    def _do_delete_user(self, resp: str, user: str) -> None:
        if resp != "ok":
            return
        sh_async(
            ["pkexec", "userdel", "-r", user],
            lambda r: (self.toast(
                f"{user} deleted" if r[0] == 0
                else f"failed: {r[2][:80] if r[2] else 'admin denied'}"),
                self._render_others()),
            timeout=30)

    # ── Add new user ─────────────────────────────────────────
    def _render_add(self) -> None:
        _clear_group(self.add_grp)
        u_row = Adw.ActionRow(title="Username",
                              subtitle="lowercase, no spaces")
        u_entry = Gtk.Entry()
        u_entry.set_size_request(180, -1)
        u_entry.set_valign(Gtk.Align.CENTER)
        u_row.add_suffix(u_entry)
        self.add_grp.add(u_row)
        self._add_username = u_entry

        f_row = Adw.ActionRow(title="Full name (optional)",
                              subtitle="display name shown in greeters")
        f_entry = Gtk.Entry()
        f_entry.set_size_request(220, -1)
        f_entry.set_valign(Gtk.Align.CENTER)
        f_row.add_suffix(f_entry)
        self.add_grp.add(f_row)
        self._add_fullname = f_entry

        a_row = Adw.ActionRow(
            title="Grant administrator (sudo) access",
            subtitle="adds the new user to the wheel group")
        a_sw = Gtk.Switch()
        a_sw.set_valign(Gtk.Align.CENTER)
        a_row.add_suffix(a_sw)
        self.add_grp.add(a_row)
        self._add_admin = a_sw

        action = Adw.ActionRow(
            title="Create account",
            subtitle="you'll be prompted for an admin password to confirm")
        btn = Gtk.Button(label="Create")
        btn.add_css_class("nyx-pill-ok")
        btn.set_valign(Gtk.Align.CENTER)
        btn.connect("clicked", lambda _b: self._create_user())
        action.add_suffix(btn)
        self.add_grp.add(action)

    def _create_user(self) -> None:
        user = self._add_username.get_text().strip()
        fullname = self._add_fullname.get_text().strip()
        admin = self._add_admin.get_active()
        if not re.fullmatch(r"[a-z_][a-z0-9_-]{0,31}", user):
            self.toast("invalid username")
            return
        # Build the create-and-set-password command.
        # We can't take a password input safely here, so we drop the user
        # straight into a terminal for `passwd` after creation.
        groups = "wheel,audio,video,input,storage" if admin \
            else "audio,video,input,storage"
        cmd = (f"useradd -m -G {groups} -s /bin/bash "
               f"-c {shlex.quote(fullname or user)} {user}")
        sh_async(
            ["pkexec", "sh", "-c", cmd],
            lambda r: self._on_user_created(r, user),
            timeout=20)

    def _on_user_created(self, result, user: str) -> None:
        rc, out, err = result
        if rc != 0:
            self.toast(f"create failed: {(err or out)[:80]}")
            return
        self.toast(f"{user} created — set a password")
        show_set_user_password(self.win, user)
        self._render_others()
        self._add_username.set_text("")
        self._add_fullname.set_text("")
        self._add_admin.set_active(False)

    # ── Sudoers ──────────────────────────────────────────────
    def _render_sudoers(self) -> None:
        _clear_group(self.sudoers_grp)
        rc, out, _ = sh(["getent", "group", "wheel"], timeout=2)
        members = []
        if rc == 0 and out.strip():
            parts = out.strip().split(":")
            if len(parts) >= 4 and parts[3]:
                members = parts[3].split(",")
        if members:
            self.sudoers_grp.add(kv_row(
                "wheel members", ", ".join(members),
                "these users can run sudo"))
        else:
            self.sudoers_grp.add(kv_row(
                "wheel members", "(none)",
                "no user has sudo access"))
        self.sudoers_grp.add(action_row(
            "Edit /etc/sudoers safely",
            "Native editor — syntax-checked with visudo before it saves",
            "Edit",
            lambda: show_editor("/etc/sudoers", self.win,
                                title="sudoers", validate_sudoers=True),
            css="nyx-pill-warn"))

    # ── Sessions ─────────────────────────────────────────────
    def _render_sessions(self) -> None:
        _clear_group(self.sessions_grp)
        rc, out, _ = sh(["loginctl", "list-sessions", "--no-legend"],
                        timeout=3)
        rows = [l for l in out.splitlines() if l.strip()]
        if not rows:
            self.sessions_grp.add(empty_row(
                "No active sessions reported", ""))
            return
        for r in rows[:12]:
            parts = r.split()
            if len(parts) >= 4:
                self.sessions_grp.add(kv_row(
                    parts[2],
                    f"session {parts[0]}  ·  seat {parts[3]}"))


# ──────────────────────────────────────────────────────────────────────
# SECURITY — HEMERA. Owner-approved rebuild (WIP-651 group 2, 2026-08-15:
# "im good with what you just explained about the security page so lets
# do it"). Nyx's daughter, Day: the identity header, ONE honest status
# ring computed from four real states (firewall, AppArmor, snapshot
# recency, update recency — the same backends this page already read),
# then kit NamedCards with real state pills and one clear action each.
#
# What did NOT change: every pkexec route, install path, toggle handler
# and deep-link of the old dashboard survives below, verbatim — the
# firewall and real-time-protection switches, the clamscan quick scan,
# freshclam, show_password_change, and the navigate_to_section links to
# firewall / screenlock / users / secboot / app_perms / privacy. No new
# daemons, no real-time scanning beyond the pre-existing clamav-daemon
# toggle, and no NYXUS-security-stack imports (the fork boundary).
# Deeper scan/notify/quarantine work is the Hemera-Scan spec row's, not
# this page's.
#
# WIP-664 (2026-08-15, BY) added the surface for the engine BX built:
# the quarantine decisions, the scan, the definition state and the
# protection history. Every one of them is a question put to
# /usr/local/bin/nyxus-hemera and an answer rendered — see hemera_json
# below.
# ──────────────────────────────────────────────────────────────────────

# The scan engine (WIP-654). It is the ONE place the scan, the vault and
# the safety argument live; this page is a window onto it.
HEMERA_BIN = "nyxus-hemera"


def hemera_json(args: List[str], timeout: int = 8):
    """Ask the Hemera engine one question and decode its answer.

    **The page calls the CLI; it never reimplements it.** Quarantine
    ordering, the byte-for-byte proof before an original is removed, and
    what "clean" is allowed to mean all live in `nyxus-hemera` and are
    pinned there by gate 13q29. A second copy of any of that reasoning in
    Python would be a second thing to keep true — the exact shape of rot
    this repo has paid for before (`WIP-531`, one value in six files).

    Returns None when the engine is absent, times out, or answers with
    something that is not JSON. Every caller renders that as an honest
    "could not be read", never as a blank pane and never as a green.
    """
    if not have(HEMERA_BIN):
        return None
    rc, out, _ = sh([HEMERA_BIN, *args], timeout=timeout)
    if rc != 0 or not out:
        return None
    try:
        return json.loads(out)
    except ValueError:
        return None


def collect_ring_posture() -> dict:
    """The four watched protections — firewall, AppArmor, snapshot
    recency, update recency — read from the same backends the old
    dashboard used. ONE copy, shared on purpose (WIP-651): SecurityPage's
    _collect starts here for the HEMERA ring, and the Settings Home
    dashboard (nyxus_settings_pages_home) imports this pair for its
    protection-summary card — never a second copy of a read, so the two
    surfaces can never disagree about the same machine. Subprocess-only,
    never touches GTK, never prompts for privilege; what it cannot read
    it reports honestly (snap_known False, days None) rather than
    guessing."""
    d: dict = {}
    if have("firewall-cmd") or have("firewalld"):
        d["fw_backend"] = "firewalld"
        _, s, _ = run(["systemctl", "is-active", "firewalld"], timeout=3)
        d["fw_active"] = (s == "active")
    elif have("ufw"):
        d["fw_backend"] = "ufw"
        _, s, _ = run(["ufw", "status"], timeout=4)
        d["fw_active"] = ("Status: active" in s)
    else:
        d["fw_backend"] = None
        d["fw_active"] = False

    # AppArmor — the System Shield. Kernel-side truth from sysfs
    # (no privilege needed), service state as the detail.
    aa_param = Path("/sys/module/apparmor/parameters/enabled")
    try:
        d["apparmor"] = aa_param.read_text().strip() == "Y"
    except Exception:
        d["apparmor"] = False
    _, s, _ = run(["systemctl", "is-active", "apparmor"], timeout=2)
    d["apparmor_svc"] = s or "unknown"

    # Snapshot recency — snapper without privilege where it allows
    # it, and an HONEST "unknown" where it does not. Never a pkexec
    # prompt on a page load.
    d["snap_latest"] = None
    d["snap_known"] = False
    rc, s, _ = run(["snapper", "--no-headers", "-c", "root",
                    "list", "--columns", "number,date"], timeout=5)
    if rc == 0:
        d["snap_known"] = True
        lines = [l.strip() for l in s.splitlines() if l.strip()]
        # Row 0 is snapper's "current" pseudo-snapshot with no date.
        dated = [l for l in lines if "-" in l]
        if dated:
            d["snap_latest"] = dated[-1]

    # Update recency — the last full system upgrade, from the
    # world-readable pacman log, plus the auto-check pending count.
    d["last_upgrade"] = None
    d["upgrade_days"] = None
    rc, s, _ = run(["sh", "-c",
                    "grep -E 'starting full system upgrade' "
                    "/var/log/pacman.log 2>/dev/null | tail -1"],
                   timeout=4)
    m = re.match(r"^\[([^\]]+)\]", s.strip()) if s else None
    if m:
        d["last_upgrade"] = m.group(1)
        try:
            ts = datetime.fromisoformat(m.group(1)[:19]).timestamp()
            d["upgrade_days"] = max(
                0, int((datetime.now().timestamp() - ts) // 86400))
        except Exception:
            pass
    d["pending"] = None
    try:
        pc = Path.home() / ".config/nyxus/pending_count"
        if pc.exists():
            d["pending"] = int(pc.read_text().strip() or 0)
    except Exception:
        pass

    # ── Hemera's own posture (WIP-666) ────────────────────────────────
    # Added as another INPUT to the shared read rather than special-cased
    # onto one surface, because that is the contract gate 13wh pins: one
    # read, two surfaces, and the Settings Home protection card and the
    # HEMERA ring can never disagree about the same machine. One extra
    # subprocess, and it only stats the vault directory.
    #
    # What cannot be read stays None, and ring_verdicts below turns that
    # into a NOT-green — never a green. HEMERA's standing rule.
    d["hemera_status"] = None
    d["hemera_awaiting"] = None
    d["hemera_last_scan"] = None
    d["hemera_scan_days"] = None
    st = hemera_json(["status", "--json"])
    if isinstance(st, dict):
        d["hemera_status"] = st
        vault = st.get("vault") or {}
        try:
            d["hemera_awaiting"] = int(vault.get("awaiting_decision"))
        except (TypeError, ValueError):
            d["hemera_awaiting"] = None
        last = st.get("last_scan") or {}
        if last:
            d["hemera_last_scan"] = last
        fin = last.get("finished")
        # "error" is not a scan that happened — the engine records it when
        # nothing could be examined at all (no definitions, no scanner), and
        # counting it as recency would be the same lie as reporting "clean".
        if (isinstance(fin, int) and fin > 0
                and last.get("result") in ("clean", "partial", "findings")):
            d["hemera_scan_days"] = max(
                0, int((datetime.now().timestamp() - fin) // 86400))
    return d


def ring_verdicts(d: dict) -> dict:
    """The ring states, computed honestly from collect_ring_posture's
    dict. Shared with the Home dashboard the same way — one verdict rule,
    two surfaces.

    Six of them since WIP-666: the original four protections, plus the two
    Hemera made readable. Both new ones follow the rule the other four
    follow — an unreadable state is not a green."""
    v = {}
    v["firewall"] = bool(d.get("fw_active"))
    v["apparmor"] = bool(d.get("apparmor"))
    # Snapshots count only when we could actually read them.
    v["snapshots"] = bool(d.get("snap_known") and d.get("snap_latest"))
    days = d.get("upgrade_days")
    v["updates"] = (days is not None and days <= 14)
    # A scan that happened recently. The weekly timer makes 14 days one
    # missed week of slack, the same allowance updates gets.
    sdays = d.get("hemera_scan_days")
    v["scan"] = (sdays is not None and sdays <= 14)
    # The one state in this ring that needs a HUMAN rather than a service:
    # something is isolated and waiting for Restore / Delete / Keep. It is
    # green only when the count is a readable zero.
    v["quarantine"] = (d.get("hemera_awaiting") == 0)
    return v


class _HemeraRing(Gtk.DrawingArea):
    """The ONE status ring. It says how many of the four watched
    protections are standing, and nothing else — no invented score, no
    weighting. Drawn by cairo from palette semantic stops (GREEN_OK when
    all four stand, YELLOW_FIXED when some do, RED_FIXED when none do;
    the track is the plum rim family, CHROME_BORDER)."""

    def __init__(self, size: int = 132) -> None:
        super().__init__()
        self._ok = 0
        self._total = 4
        self.set_content_width(size)
        self.set_content_height(size)
        self.set_draw_func(self._draw)

    def set_state(self, ok: int, total: int) -> None:
        self._ok = max(0, int(ok))
        self._total = max(1, int(total))
        self.queue_draw()

    @staticmethod
    def _rgb(hex_color: str):
        s = hex_color.lstrip("#")
        return tuple(int(s[i:i + 2], 16) / 255.0 for i in (0, 2, 4))

    def _draw(self, _area, cr, w: int, h: int) -> None:
        cx, cy = w / 2.0, h / 2.0
        radius = min(w, h) / 2.0 - 9.0
        frac = self._ok / self._total
        colour = (GREEN_OK if self._ok == self._total
                  else (RED_FIXED if self._ok == 0 else YELLOW_FIXED))
        cr.set_line_width(8.0)
        cr.set_line_cap(1)  # cairo.LINE_CAP_ROUND
        # Track — the plum rim, dimmed.
        r, g, b = self._rgb(CHROME_BORDER)
        cr.set_source_rgba(r, g, b, 0.35)
        cr.arc(cx, cy, radius, 0, 2 * math.pi)
        cr.stroke()
        # The honest arc: exactly ok/total of the circle, from 12 o'clock.
        if frac > 0:
            r, g, b = self._rgb(colour)
            cr.set_source_rgb(r, g, b)
            start = -math.pi / 2
            cr.arc(cx, cy, radius, start, start + 2 * math.pi * frac)
            cr.stroke()


class SecurityPage(SectionPage):
    """HEMERA — Day, watching over the system while you're awake.

    The glance surface: one ring over four real states, then a card per
    protection with its live state pill and one clear action. The
    management depth stays where it always was — the Firewall, Secure
    Boot, Users, Screen Lock, App Permissions and Privacy pages — and
    every card's action is the same route the old dashboard used.

    Reads:  firewalld/ufw state, AppArmor sysfs, snapper list (degrades
            honestly to "unknown" without privilege), /var/log/pacman.log,
            clamav database mtimes, bootctl, /sys/class/tpm, lsblk (LUKS),
            journalctl, fprintd-list, groups.
    Writes: only through pkexec on an explicit user action — enable the
            firewall, toggle the AV daemon, or install a missing engine.
    """
    KEY = "security"
    STANDARD_KEYBIND_TOKENS: Optional[List[str]] = []
    STANDARD_RESET_NS: List[str] = []

    # The states the ring counts. Order is the display order. The last two
    # arrived with WIP-666 — Hemera's scan recency, and whether a
    # quarantined file is waiting for the person's decision.
    RING_STATES = ("firewall", "apparmor", "snapshots", "updates",
                   "scan", "quarantine")

    # One display name per ring state, used by the ring's own verdict line.
    # Derived from, never duplicated beside, RING_STATES.
    RING_NAMES = {"firewall": "firewall", "apparmor": "System Shield",
                  "snapshots": "restore points", "updates": "updates",
                  "scan": "recent scan", "quarantine": "quarantine decisions"}

    def build(self) -> None:
        # ── HEMERA — identity + the one ring ──────────────────────────
        self.hemera_grp = _KIT.KitGroup(
            title="HEMERA",
            note="Nyx's daughter — Day, watching over the system while "
                 "you're awake")
        self.add_group(self.hemera_grp)

        self._ring = _HemeraRing(132)
        self._ring.set_halign(Gtk.Align.CENTER)
        self._ring.set_valign(Gtk.Align.CENTER)
        ring_count = Gtk.Label(label="…")
        ring_count.add_css_class("nyx-page-title")
        ring_word = Gtk.Label(label="checking")
        ring_word.add_css_class("nyx-page-sub")
        centre = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        centre.set_halign(Gtk.Align.CENTER)
        centre.set_valign(Gtk.Align.CENTER)
        centre.append(ring_count)
        centre.append(ring_word)
        overlay = Gtk.Overlay()
        overlay.set_child(self._ring)
        overlay.add_overlay(centre)
        overlay.set_halign(Gtk.Align.CENTER)
        verdict = Gtk.Label(label="Reading the system…")
        verdict.add_css_class("nyx-page-sub")
        verdict.set_halign(Gtk.Align.CENTER)
        ring_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        ring_box.set_margin_top(10)
        ring_box.set_margin_bottom(10)
        ring_box.append(overlay)
        ring_box.append(verdict)
        ring_row = Adw.PreferencesRow()
        ring_row.set_activatable(False)
        ring_row.set_selectable(False)
        ring_row.set_child(ring_box)
        self.hemera_grp.add(ring_row)
        self._ring_count_lbl = ring_count
        self._ring_word_lbl = ring_word
        self._ring_verdict_lbl = verdict

        # ── QUARANTINE — the decision only a person can make ───────────
        # First after the ring on purpose (WIP-664). Before this group
        # existed the engine isolated a finding correctly and the person
        # was never asked: the promise was kept and never kept VISIBLY.
        # When the vault is empty this is one calm line; when it is not,
        # the choice is the first thing on the page.
        self.vault_grp = _KIT.KitGroup(
            title="Quarantine — your decision",
            note="Isolated, exec permissions stripped · nothing is ever "
                 "deleted unless you choose Delete")
        self.add_group(self.vault_grp)

        # ── the scan itself, and what it needs to work ─────────────────
        self.scan_grp = _KIT.KitGroup(
            title="Hemera Scan",
            note="On-demand scanning, the weekly check, and the "
                 "definitions a scan needs to find anything")
        self.add_group(self.scan_grp)

        # ── the protection cards ──────────────────────────────────────
        self.cards_grp = _KIT.KitGroup(
            title="Protection at a glance",
            note="Each card shows its live state · click for the one "
                 "thing it does")
        self.add_group(self.cards_grp)

        # ── what has happened, in order ────────────────────────────────
        self.hist_grp = _KIT.KitGroup(
            title="Protection history",
            note="Every scan, and every decision you made · newest first")
        self.add_group(self.hist_grp)

        # ── preserved controls (the old dashboard's switches + scans) ─
        self.controls_grp = _KIT.KitGroup(
            title="Protection controls",
            note="The switches — everything asks before it changes "
                 "anything")
        self.add_group(self.controls_grp)

        self.acct_grp = _KIT.KitGroup(
            title="Account protection",
            note="How you sign in and who has administrator rights.")
        self.add_group(self.acct_grp)

        self.appctl_grp = _KIT.KitGroup(
            title="App &amp; browser control",
            note="Sandbox permissions for installed applications.")
        self.add_group(self.appctl_grp)

        self.add_pill(status_pill("live", "ok"))
        self._render_async()

    # ── probe (off the GTK thread) ─────────────────────────────────────
    def _render_async(self) -> None:
        import threading
        def worker():
            data = self._collect()
            GLib.idle_add(self._fill, data)
        threading.Thread(target=worker, daemon=True).start()

    def _collect(self) -> dict:
        """Gather live posture. Subprocess-only, never touches GTK.

        Starts from the SHARED four-protection read (collect_ring_posture,
        module level above — the same call the Home dashboard makes), then
        adds the depth only this page shows."""
        d: dict = collect_ring_posture()

        # ── Hemera, read once per page map (WIP-664) ──────────────────
        # Four machine-readable reads off the GTK thread with the rest of
        # the probe. There is NO timer here and there is none anywhere on
        # this page: a fresh read happens when the page is built or
        # rebuilt, when Refresh is pressed, and in each action's own
        # completion callback. That is BM's precedent and the no-poll law.
        d["hemera_present"] = have(HEMERA_BIN)
        # collect_ring_posture already made the status read; reuse it
        # rather than asking the same question twice.
        d["hemera_vault"] = hemera_json(["vault", "list", "--json"])
        d["hemera_history"] = hemera_json(
            ["history", "--json", "--limit", "60"])
        d["hemera_defs"] = hemera_json(["defs", "--json"])

        d["av_installed"] = have("clamscan")
        d["av_active"] = False
        for svc in ("clamav-daemon.service", "clamav-daemon", "clamd@scan"):
            _, s, _ = run(["systemctl", "is-active", svc], timeout=2)
            if s == "active":
                d["av_active"] = True
                break
        # Definition freshness is ONE read, not two (WIP-664). This page
        # used to walk /var/lib/clamav itself and compute an age beside the
        # engine's own `defs --json`, which does exactly that and knows the
        # difference between "0 days old" and "never downloaded". Two
        # answers to one question is how they start disagreeing; the walk
        # is gone and `hemera_defs` above is the answer.

        # Snapshot recency — snapper without privilege where it allows
        # it, and an HONEST "unknown" where it does not. Never a pkexec
        # prompt on a page load.
        d["snap_latest"] = None
        d["snap_known"] = False
        rc, s, _ = run(["snapper", "--no-headers", "-c", "root",
                        "list", "--columns", "number,date"], timeout=5)
        if rc == 0:
            d["snap_known"] = True
            lines = [l.strip() for l in s.splitlines() if l.strip()]
            # Row 0 is snapper's "current" pseudo-snapshot with no date.
            dated = [l for l in lines if "-" in l]
            if dated:
                d["snap_latest"] = dated[-1]

        # Update recency — the last full system upgrade, from the
        # world-readable pacman log, plus the auto-check pending count.
        d["last_upgrade"] = None
        d["upgrade_days"] = None
        rc, s, _ = run(["sh", "-c",
                        "grep -E 'starting full system upgrade' "
                        "/var/log/pacman.log 2>/dev/null | tail -1"],
                       timeout=4)
        m = re.match(r"^\[([^\]]+)\]", s.strip()) if s else None
        if m:
            d["last_upgrade"] = m.group(1)
            try:
                ts = datetime.fromisoformat(m.group(1)[:19]).timestamp()
                d["upgrade_days"] = max(
                    0, int((datetime.now().timestamp() - ts) // 86400))
            except Exception:
                pass
        d["pending"] = None
        try:
            pc = Path.home() / ".config/nyxus/pending_count"
            if pc.exists():
                d["pending"] = int(pc.read_text().strip() or 0)
        except Exception:
            pass

        _, s, _ = run(["bootctl", "status"], timeout=3)
        if "Secure Boot: enabled" in s:
            d["secure_boot"] = ("ok", "On")
        elif "Secure Boot: disabled" in s:
            d["secure_boot"] = ("warn", "Off (set in firmware)")
        else:
            d["secure_boot"] = ("warn", "Unknown")

        d["tpm"] = Path("/sys/class/tpm/tpm0").exists()

        _, s, _ = run(["lsblk", "-rno", "FSTYPE"], timeout=3)
        d["luks"] = sum(1 for l in s.splitlines()
                        if l.strip() == "crypto_LUKS")

        _, s, _ = run(["journalctl", "-n", "50", "--no-pager",
                       "-g", "Failed password|authentication failure"],
                      timeout=4)
        d["failed"] = len([l for l in s.splitlines() if l.strip()]) if s else 0

        import getpass
        user = getpass.getuser()
        _, s, _ = run(["id", "-nG", user], timeout=2)
        groups = s.split()
        d["user"] = user
        d["admin"] = ("wheel" in groups or "sudo" in groups)

        # Sign-in hardware — fingerprint enrolment (fprintd), face (Howdy
        # is lock-screen-only convenience per the biometrics ruling).
        d["fprint"] = None
        if have("fprintd-list"):
            rc, s, _ = run(["fprintd-list", user], timeout=4)
            if rc == 0 and s:
                d["fprint"] = ("enrolled" if "#" in s else "none enrolled")
            else:
                d["fprint"] = "no reader"
        d["howdy"] = have("howdy")
        return d

    # ── the four ring states, computed honestly ────────────────────────
    # Delegates to the module-level ring_verdicts — the ONE verdict rule,
    # shared with the Home dashboard (WIP-651). Kept as a method so every
    # existing self._ring_verdicts(d) call reads unchanged.
    @staticmethod
    def _ring_verdicts(d: dict) -> dict:
        return ring_verdicts(d)

    # ── fill (GTK thread) ──────────────────────────────────────────────
    def _fill(self, d: dict) -> bool:
        self._fill_ring(d)
        self._fill_vault(d)
        self._fill_scan(d)
        self._fill_cards(d)
        self._fill_history(d)
        self._fill_controls(d)
        self._fill_account(d)
        self._fill_appctl(d)
        return False

    def _refresh(self, *_a) -> None:
        self.rebuild()

    def _fill_ring(self, d: dict) -> None:
        v = self._ring_verdicts(d)
        ok = sum(1 for k in self.RING_STATES if v.get(k))
        total = len(self.RING_STATES)
        self._ring.set_state(ok, total)
        self._ring_count_lbl.set_text(f"{ok}/{total}")
        self._ring_word_lbl.set_text(
            "standing" if ok == total else "watched")
        names = self.RING_NAMES
        lagging = [names[k] for k in self.RING_STATES if not v.get(k)]
        if not lagging:
            # Written from RING_STATES rather than spelled out, so adding a
            # state can never leave the sentence saying "four" forever.
            self._ring_verdict_lbl.set_text(
                f"All {total} protections are standing — "
                + " · ".join(names[k] for k in self.RING_STATES))
        else:
            self._ring_verdict_lbl.set_text(
                "Needs attention: " + " · ".join(lagging))

    # ══════════════════════════════════════════════════════════════════
    # HEMERA SCAN — the surface for the engine (WIP-664, on WIP-654).
    #
    # Everything below asks /usr/local/bin/nyxus-hemera and renders the
    # answer. Not one line of it decides what is safe, moves a byte, or
    # reproduces the engine's ordering: the safety argument lives in one
    # file and gate 13q29 pins it there. What THIS code owes the person is
    # the part the engine cannot do — showing them what was isolated and
    # asking which of the three things they want done with it.
    # ══════════════════════════════════════════════════════════════════

    @staticmethod
    def _when(ts, fmt: str = "%Y-%m-%d %H:%M") -> str:
        """A unix stamp as a person reads it, or an honest 'unknown'."""
        try:
            return datetime.fromtimestamp(int(ts)).strftime(fmt)
        except (TypeError, ValueError, OSError, OverflowError):
            return "unknown"

    @staticmethod
    def _short_path(p: str) -> str:
        """$HOME as `~`. Shortening, never truncating — the row still names
        the real directory, and the full path is the row's tooltip."""
        try:
            home = str(Path.home())
        except Exception:
            return p
        return "~" + p[len(home):] if home and p.startswith(home) else p

    # ── the vault ─────────────────────────────────────────────────────
    def _fill_vault(self, d: dict) -> None:
        """One row per vault item — EVERY item, not a page of them and not
        only the undecided ones. The vault is the record of what happened
        to a file as well as the queue of what has not been decided, and a
        list that quietly drops rows is how a person loses track of their
        own data."""
        _clear_group(self.vault_grp)
        if not d.get("hemera_present"):
            self.vault_grp.add(empty_row(
                "Hemera Scan is not installed",
                "The scan engine did not ship with this build, so nothing "
                "can be isolated and there is nothing to decide"))
            return
        items = d.get("hemera_vault")
        if items is None:
            self.vault_grp.add(empty_row(
                "The vault could not be read",
                "Hemera is installed but did not answer — the quarantine "
                "state is unknown, not empty"))
            return
        if not items:
            self.vault_grp.add(empty_row(
                "Nothing is in quarantine",
                "Anything Hemera isolates waits here for you, with its "
                "bytes intact, until you choose"))
            return
        # Newest first. The engine lists by id, which sorts oldest-first —
        # BM's backup-timeline lesson, in a second place.
        for m in sorted(items, key=lambda x: x.get("quarantined_at") or 0,
                        reverse=True):
            self.vault_grp.add(self._vault_row(m))

    # The three choices, and what each one honestly is.
    _VAULT_PILL = {"quarantined": ("WAITING", "warn"),
                   "kept": ("KEPT", "info"),
                   "restored": ("RESTORED", "ok"),
                   "deleted": ("DELETED", "info")}

    def _vault_row(self, m: dict) -> Adw.ActionRow:
        """One quarantined file: what it was, when, and — while the choice
        is still open — the three things that can be done with it.

        Nothing is pre-selected and there is no bulk action. Restore and
        Keep are safe. Delete is the only one that destroys anything, so
        it is the only one that asks first (`_vault_delete_confirm`)."""
        state = str(m.get("state", "unknown"))
        origin = str(m.get("origin", ""))
        name = Path(origin).name or origin or str(m.get("id", "?"))
        detail = [str(m.get("signature") or "unknown signature"),
                  "isolated " + self._when(m.get("quarantined_at")),
                  self._short_path(origin) or "origin unknown"]
        row = Adw.ActionRow(title=name, subtitle="  ·  ".join(detail))
        # The full, unabbreviated path is always one hover away — the
        # subtitle abbreviates $HOME so the row stays two lines instead of
        # five, and abbreviating is not the same as hiding.
        row.set_tooltip_text(origin)
        try:
            row.set_subtitle_lines(2)
        except AttributeError:  # libadwaita < 1.3
            pass
        label, kind = self._VAULT_PILL.get(state, (state.upper(), "warn"))
        pill = status_pill(label, kind)
        pill.set_valign(Gtk.Align.CENTER)
        row.add_suffix(pill)
        if state not in ("quarantined", "kept"):
            # A decision already made. The row still shows — this is the
            # record — but there is nothing left to choose.
            return row
        for text, handler, css in (
                ("Restore", self._vault_restore, "nyx-pill"),
                ("Keep", self._vault_keep, "nyx-pill"),
                ("Delete", self._vault_delete_confirm, "destructive-action")):
            btn = Gtk.Button(label=text)
            btn.add_css_class(css)
            btn.set_valign(Gtk.Align.CENTER)
            btn.connect("clicked",
                        lambda _b, h=handler, mm=m: h(mm))
            row.add_suffix(btn)
        return row

    def _vault_action(self, verb: str, item_id: str, done: str) -> None:
        """The ONE route from this page into the vault: the engine's own
        subcommand, run asynchronously, with the page refreshed by this
        action's own completion — never by a timer."""
        sh_async([HEMERA_BIN, "vault", verb, str(item_id)],
                 lambda r: (self.toast(
                     done if r[0] == 0
                     else ((r[2] or "").strip()[:110]
                           or f"Hemera could not {verb} that item")),
                     self._refresh()), timeout=120)

    def _vault_restore(self, m: dict) -> None:
        self._vault_action("restore", m.get("id", ""),
                           "Restored to where it came from")

    def _vault_keep(self, m: dict) -> None:
        self._vault_action("keep", m.get("id", ""),
                           "Kept in the vault — nothing was deleted")

    def _vault_delete_confirm(self, m: dict) -> None:
        """Delete asks first, always.

        This is the only action on this page that destroys anything, and
        the only way to reach `vault delete` from the UI: the button is
        wired HERE, to the dialog — never to the doer. Cancel is the
        default and the close response, so dismissing the dialog any way
        at all leaves the file exactly where the engine put it."""
        origin = str(m.get("origin", "")) or str(m.get("id", ""))
        dlg = Adw.MessageDialog(
            transient_for=self.win,
            heading="Delete this file permanently?",
            body=(f"{origin}\n\nHemera holds the only copy. Deleting it "
                  "cannot be undone.\n\nKeep leaves it locked in the "
                  "vault, and Restore puts it back where it came from — "
                  "both are reversible; this is not."))
        dlg.add_response("cancel", "Cancel")
        dlg.add_response("delete", "Delete permanently")
        dlg.set_response_appearance("delete",
                                    Adw.ResponseAppearance.DESTRUCTIVE)
        dlg.set_default_response("cancel")
        dlg.set_close_response("cancel")
        dlg.connect("response",
                    lambda _d, resp, mm=m: self._vault_delete_do(resp, mm))
        dlg.present()

    def _vault_delete_do(self, resp: str, m: dict) -> None:
        # Gate 13q30 asserts this guard, and asserts that the literal
        # "delete" reaches _vault_action from nowhere else in the file: the
        # destroy path is reachable only through the person's own answer to
        # the dialog above.
        if resp != "delete":
            return
        self._vault_action("delete", m.get("id", ""), "Deleted permanently")

    # ── the scan, and the definitions it needs ────────────────────────
    def _fill_scan(self, d: dict) -> None:
        _clear_group(self.scan_grp)
        if not d.get("hemera_present"):
            self.scan_grp.add(empty_row(
                "Hemera Scan is not installed",
                "nyxus-hemera did not ship with this build"))
            return

        # Definition state. A scanner with no definitions is not a weak
        # scanner, it is a scanner that cannot find anything at all, and
        # this is the one place on the page where a reassuring word would
        # be an outright lie.
        info = d.get("hemera_defs")
        if not isinstance(info, dict):
            self.scan_grp.add(empty_row(
                "Definition state could not be read",
                "Hemera did not answer — treat this as unknown, not as "
                "up to date"))
        else:
            present = bool(info.get("present"))
            if present:
                days = info.get("days")
                files = info.get("files")
                self.scan_grp.add(action_row(
                    "Virus definitions",
                    (f"{days} day(s) old" if days is not None
                     else "age unknown")
                    + (f" · {files} file(s)" if files else ""),
                    "Update", lambda: self._defs_update()))
            else:
                self.scan_grp.add(action_row(
                    "No virus definitions yet",
                    "A scan cannot find anything until these are "
                    "downloaded. It is a few hundred megabytes, once, "
                    "and it is your choice when.",
                    "Download", lambda: self._defs_update()))

        # Last scan — the plain answer to "when did this machine last look".
        last = d.get("hemera_last_scan") or {}
        if not last:
            self.scan_grp.add(kv_row(
                "Last scan", "never",
                "The weekly check runs on its own once this machine has "
                "been up for a week"))
        else:
            result = str(last.get("result", "unknown"))
            words = {"clean": "no threats found",
                     "findings": "threats found and isolated",
                     "partial": "no threats found, some items unreadable",
                     "error": "the scan could not run"}.get(result, result)
            files = last.get("files")
            self.scan_grp.add(kv_row(
                "Last scan",
                self._when(last.get("finished")),
                f"{last.get('kind', 'scan')} · {words}"
                + (f" · {files} file(s)" if files else "")))

        # The page's one primary action.
        self.scan_grp.add(action_row(
            "Quick scan",
            "Check Downloads, Desktop and temporary files now",
            "Scan", lambda: self._scan("quick")))
        self.scan_grp.add(action_row(
            "Full scan",
            "Check your whole home folder — this takes a while",
            "Scan", lambda: self._scan("full")))
        self.scan_grp.add(action_row(
            "Refresh",
            "Re-read Hemera's state — this page never polls in the "
            "background",
            "Refresh", lambda: self._refresh()))

    def _scan(self, kind: str) -> None:
        """Start a scan through the engine and let the engine talk.

        Asynchronous, and deliberately not a live output dump: Hemera
        already narrates itself at three notification volumes (quiet on
        start, normal on a clean finish, CRITICAL on a finding), and the
        page's own vault and history groups are refreshed by this call's
        completion — the action's own callback, not a timer."""
        self.toast("Hemera is scanning… you will be told when it finishes")
        sh_async([HEMERA_BIN, "scan", kind], self._scan_done, timeout=3600)

    def _scan_done(self, r) -> None:
        rc, out, err = r
        if rc == 0:
            self.toast((out or "Scan complete").strip().splitlines()[0][:110])
        elif rc == 1:
            self.toast("Threats found and isolated — your decision is "
                       "waiting in Quarantine")
        else:
            self.toast((err or "").strip().splitlines()[0][:110]
                       if err else "The scan could not run")
        self._refresh()

    def _defs_update(self) -> None:
        """Start the definition download.

        BZ owns the MECHANISM (`WIP-665`; the owner ruled a PROMPTED
        first-boot download rather than a silent one). This page owns
        rendering the state and offering the action, and the contract
        assumed here is `nyxus-hemera defs update`. If the engine on this
        image does not know that subcommand yet, argparse says so and
        `_defs_update_done` falls back to the route this page has always
        had — so the button is never dead in either world, and the two
        lanes reconcile without a flag day."""
        self.toast("Downloading virus definitions… this can take a while")
        sh_async([HEMERA_BIN, "defs", "update"], self._defs_update_done,
                 timeout=1800)

    def _defs_update_done(self, r) -> None:
        rc, _out, err = r
        if rc == 0:
            self.toast("Virus definitions updated")
            self._refresh()
            return
        low = (err or "").lower()
        if "invalid choice" in low or "unrecognized argument" in low:
            # This image predates BZ's mechanism. The pre-existing route —
            # freshclam under pkexec, exactly as this page always ran it —
            # still works, so use it rather than showing a dead button.
            show_output("Update virus definitions", ["freshclam"],
                        self.win, privileged=True, timeout=1800)
            return
        self.toast((err or "").strip().splitlines()[0][:110] if err
                   else "Definitions could not be updated")
        self._refresh()

    # ── the protection history ────────────────────────────────────────
    _HIST_WORDS = {
        "scan-start": "Scan started",
        "scan-complete": "Scan finished",
        "scan-error": "Scan could not run",
        "quarantine": "Isolated into the vault",
        "quarantine-failed": "Could not isolate — left in place",
        "restore": "Restored by you",
        "delete": "Deleted by you",
        "keep": "Kept in the vault by you",
    }

    def _fill_history(self, d: dict) -> None:
        _clear_group(self.hist_grp)
        if not d.get("hemera_present"):
            self.hist_grp.add(empty_row(
                "No protection history",
                "The scan engine did not ship with this build"))
            return
        rows = d.get("hemera_history")
        if rows is None:
            self.hist_grp.add(empty_row(
                "The history could not be read",
                "Hemera did not answer — unknown, not empty"))
            return
        if not rows:
            self.hist_grp.add(empty_row(
                "Nothing has happened yet",
                "Every scan and every decision you make is recorded here"))
            return
        for r in list(reversed(rows))[:25]:
            event = str(r.get("event", ""))
            detail = (r.get("origin") or r.get("kind")
                      or r.get("reason") or "")
            row = kv_row(self._HIST_WORDS.get(event, event),
                         self._when(r.get("ts")),
                         self._short_path(str(detail))[:110])
            # One line each: a history is scanned, not read, and a wrapped
            # absolute path turns twenty-five entries into a wall.
            try:
                row.set_subtitle_lines(1)
            except AttributeError:  # libadwaita < 1.3
                pass
            row.set_tooltip_text(str(detail))
            self.hist_grp.add(row)

    # One pill riding in a card's preview slot.
    @staticmethod
    def _card_pill(label: str, kind: str) -> Gtk.Widget:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        box.set_halign(Gtk.Align.CENTER)
        box.set_valign(Gtk.Align.CENTER)
        box.set_margin_top(14)
        box.set_margin_bottom(6)
        pill = status_pill(label, kind)
        pill.set_halign(Gtk.Align.CENTER)
        box.append(pill)
        return box

    def _fill_cards(self, d: dict) -> None:
        v = self._ring_verdicts(d)
        grid = _KIT.CardGrid(max_per_line=4, min_per_line=2)

        # 1 · Firewall
        fw_on = bool(d.get("fw_active"))
        backend = d.get("fw_backend") or "not installed"
        grid.add_card(_KIT.NamedCard(
            "Firewall",
            note=("Blocking unsolicited inbound" if fw_on
                  else "Off — inbound is open"),
            slug=backend,
            preview=self._card_pill("ON" if fw_on else "OFF",
                                    "ok" if fw_on else "warn")),
            lambda _b: self.win.navigate_to_section("firewall"))

        # 2 · System Shield (AppArmor)
        aa = bool(d.get("apparmor"))
        grid.add_card(_KIT.NamedCard(
            "System Shield",
            note=("Confining apps (AppArmor)" if aa
                  else "AppArmor is not active"),
            slug="apparmor",
            preview=self._card_pill("ON" if aa else "OFF",
                                    "ok" if aa else "warn")),
            lambda _b: show_output(
                "System Shield — AppArmor status",
                "aa-status 2>/dev/null || aa-enabled 2>/dev/null || "
                "cat /sys/module/apparmor/parameters/enabled",
                self.win, privileged=True, timeout=20))

        # 3 · Virus & threat — the card is now Hemera's, and its click runs
        #     the ENGINE (WIP-664). The old route ran `clamscan -r -i
        #     --bell` through show_output: it dumped raw scanner output into
        #     a window, found things, and then did nothing with them — the
        #     file stayed on disk. That was a pre-existing defect, not a
        #     regression, and repointing it means a threat found through
        #     this door is isolated exactly like one found through the new
        #     one. The route survives; what it calls changed.
        av = bool(d.get("av_installed"))
        info = d.get("hemera_defs") if isinstance(
            d.get("hemera_defs"), dict) else None
        awaiting = d.get("hemera_awaiting")
        if awaiting:
            # Anything waiting for a person outranks every other thing this
            # card could say.
            av_note = (f"{awaiting} item(s) isolated — waiting for your "
                       "decision")
            av_pill, av_kind = str(awaiting), "danger"
        elif not av:
            av_note = "Engine not installed"
            av_pill, av_kind = "NONE", "warn"
        elif info is None:
            av_note = "Definition state could not be read"
            av_pill, av_kind = "?", "warn"
        elif not info.get("present"):
            av_note = "No definitions yet — a scan cannot find anything"
            av_pill, av_kind = "NONE", "warn"
        else:
            defs = info.get("days")
            av_note = (f"Definitions {defs} day(s) old" if defs
                       else "Definitions fresh today")
            av_pill = "FRESH" if (defs or 0) <= 7 else f"{defs}d"
            av_kind = "ok" if (defs or 0) <= 7 else "warn"
        grid.add_card(_KIT.NamedCard(
            "Virus & threat",
            note=av_note, slug="hemera",
            preview=self._card_pill(av_pill, av_kind)),
            (lambda _b: self._scan("quick")) if d.get("hemera_present")
            else (lambda _b: install_packages(
                self.win, "ClamAV", "clamav")))

        # 4 · Updates
        days = d.get("upgrade_days")
        pending = d.get("pending")
        up_ok = bool(v.get("updates"))
        up_note = ("Last full upgrade "
                   + (f"{days} day(s) ago" if days is not None
                      else "date unknown"))
        if pending is not None:
            up_note += f" · {pending} pending"
        grid.add_card(_KIT.NamedCard(
            "Updates",
            note=up_note + " · a snapshot rides every upgrade",
            slug="pacman",
            preview=self._card_pill(
                (str(pending) if pending else "OK") if up_ok
                else (f"{days}d" if days is not None else "?"),
                "ok" if up_ok else "warn")),
            lambda _b: self.win.navigate_to_section("updates"))

        # 5 · Restore points
        snap = d.get("snap_latest")
        known = bool(d.get("snap_known"))
        grid.add_card(_KIT.NamedCard(
            "Restore points",
            note=(f"Latest: {snap[:34]}" if snap
                  else ("No snapshots yet" if known
                        else "State needs Backup to read")),
            slug="snapper",
            preview=self._card_pill(
                "OK" if snap else ("NONE" if known else "?"),
                "ok" if snap else "warn")),
            lambda _b: self.win.navigate_to_section("backup"))

        # 6 · Screen lock & sign-in
        fp = d.get("fprint")
        fp_note = {None: "No fingerprint service",
                   "no reader": "No fingerprint reader",
                   "none enrolled": "Fingerprint reader · none enrolled",
                   "enrolled": "Fingerprint enrolled"}.get(fp, str(fp))
        if d.get("howdy"):
            fp_note += " · face unlock (lock screen)"
        grid.add_card(_KIT.NamedCard(
            "Screen lock & sign-in",
            note=fp_note, slug="hyprlock",
            preview=self._card_pill(
                "SET" if fp == "enrolled" else "PWD",
                "ok")),
            lambda _b: self.win.navigate_to_section("screenlock"))

        # 7 · Device security
        sb_kind, sb_text = d.get("secure_boot", ("warn", "Unknown"))
        tpm = bool(d.get("tpm"))
        grid.add_card(_KIT.NamedCard(
            "Device security",
            note=f"Secure Boot: {sb_text} · TPM "
                 + ("present" if tpm else "not detected"),
            slug="secboot",
            preview=self._card_pill(
                "ON" if sb_kind == "ok" else "OFF",
                sb_kind)),
            lambda _b: self.win.navigate_to_section("secboot"))

        # 8 · Data protection
        luks = int(d.get("luks", 0))
        failed = int(d.get("failed", 0))
        grid.add_card(_KIT.NamedCard(
            "Data protection",
            note=(f"{luks} encrypted volume(s)" if luks
                  else "No encrypted volumes")
                 + f" · {failed} failed sign-in(s)",
            slug="luks",
            preview=self._card_pill(
                "ON" if luks else "OFF",
                "ok" if luks else "warn")),
            lambda _b: show_output(
                "Data protection — volumes",
                "lsblk -o NAME,FSTYPE,SIZE,MOUNTPOINT", self.win))

        self.cards_grp.add(_KIT.grid_row(grid))

    # ── preserved controls — the old dashboard's exact routes ─────────
    def _fill_controls(self, d: dict) -> None:
        backend = d.get("fw_backend")
        if backend is None:
            row = Adw.ActionRow(
                title="Firewall not installed",
                subtitle="Install firewalld to block inbound connections")
            btn = Gtk.Button(label="Install")
            btn.add_css_class("suggested-action")
            btn.set_valign(Gtk.Align.CENTER)
            btn.connect("clicked", lambda *_: install_packages(
                self.win, "firewalld", "firewalld"))
            row.add_suffix(btn)
            self.controls_grp.add(row)
        else:
            active = bool(d.get("fw_active"))
            row = Adw.ActionRow(
                title="Firewall",
                subtitle=(f"Protecting this PC ({backend})" if active
                          else f"Off — turn on to block inbound ({backend})"))
            row.add_suffix(status_pill("ON" if active else "OFF",
                                       "ok" if active else "warn"))
            sw = Gtk.Switch()
            sw.set_valign(Gtk.Align.CENTER)
            sw.set_active(active)
            sw.connect("notify::active", lambda s, _p:
                       self._toggle_firewall(backend, s.get_active()))
            row.add_suffix(sw)
            self.controls_grp.add(row)
            if backend == "firewalld":
                self.controls_grp.add(action_row(
                    "Firewall zones &amp; rules",
                    "Open the full firewall settings",
                    "Manage",
                    lambda: self.win.navigate_to_section("firewall")))

        if not d.get("av_installed"):
            row = Adw.ActionRow(
                title="Antivirus engine not installed",
                subtitle="Install ClamAV for on-demand and real-time scans")
            btn = Gtk.Button(label="Install")
            btn.add_css_class("suggested-action")
            btn.set_valign(Gtk.Align.CENTER)
            btn.connect("clicked", lambda *_: install_packages(
                self.win, "ClamAV", "clamav"))
            row.add_suffix(btn)
            self.controls_grp.add(row)
            return
        active = bool(d.get("av_active"))
        row = Adw.ActionRow(
            title="Real-time protection",
            subtitle=("Scanning files as they change" if active
                      else "Off — scans run on demand only"))
        row.add_suffix(status_pill("ON" if active else "OFF",
                                   "ok" if active else "warn"))
        sw = Gtk.Switch()
        sw.set_valign(Gtk.Align.CENTER)
        sw.set_active(active)
        sw.connect("notify::active", lambda s, _p:
                   self._toggle_av(s.get_active()))
        row.add_suffix(sw)
        self.controls_grp.add(row)
        # The "Quick scan" and "Update virus definitions" rows that used to
        # sit here have MOVED, not vanished — both live in the Hemera Scan
        # group above, beside the state each one acts on, and both now go
        # through the engine (WIP-664). One scan action and one definitions
        # action on this page, each in one place.

    def _toggle_firewall(self, backend: str, on: bool) -> None:
        if backend == "firewalld":
            verb = ["enable", "--now"] if on else ["disable", "--now"]
            cmd = ["pkexec", "systemctl", *verb, "firewalld"]
        else:
            cmd = (["pkexec", "ufw", "--force", "enable"] if on
                   else ["pkexec", "ufw", "disable"])
        sh_async(cmd, lambda r: (
            self.toast("Firewall " + ("turned on" if on else "turned off")
                       if r[0] == 0 else "needs administrator approval"),
            self._refresh()), timeout=30)

    def _toggle_av(self, on: bool) -> None:
        verb = ["enable", "--now"] if on else ["disable", "--now"]
        sh_async(["pkexec", "systemctl", *verb, "clamav-daemon"],
                 lambda r: (
                     self.toast("Real-time protection "
                                + ("on" if on else "off")
                                if r[0] == 0
                                else "needs administrator approval"),
                     self._refresh()), timeout=30)

    def _fill_account(self, d: dict) -> None:
        admin = bool(d.get("admin"))
        user = d.get("user", "you")
        row = Adw.ActionRow(
            title="This account",
            subtitle=(f"{user} · administrator" if admin
                      else f"{user} · standard user"))
        row.add_suffix(status_pill("ADMIN" if admin else "STANDARD",
                                   "warn" if admin else "ok"))
        self.acct_grp.add(row)
        self.acct_grp.add(action_row(
            "Change your password", "Set a new sign-in password", "Change",
            lambda: show_password_change(self.win)))
        self.acct_grp.add(action_row(
            "Sign-in &amp; lock screen",
            "Require your password after the screen locks", "Open",
            lambda: self.win.navigate_to_section("screenlock")))
        self.acct_grp.add(action_row(
            "Manage users", "Add or remove accounts, grant admin", "Open",
            lambda: self.win.navigate_to_section("users")))

    def _fill_appctl(self, d: dict) -> None:
        self.appctl_grp.add(action_row(
            "App permissions",
            "Control camera, microphone, location and filesystem access "
            "per app", "Open",
            lambda: self.win.navigate_to_section("app_perms")))
        self.appctl_grp.add(action_row(
            "Privacy indicators",
            "See which apps use the camera, mic or location", "Open",
            lambda: self.win.navigate_to_section("privacy")))


# Tiny helper used above — wraps subprocess for the page's posture probe.
def run(cmd, timeout: int = 5):
    try:
        import subprocess as _sp
        p = _sp.run(cmd, capture_output=True, text=True, timeout=timeout)
        return p.returncode, (p.stdout or "").strip(), (p.stderr or "").strip()
    except FileNotFoundError:
        return 127, "", f"not found: {cmd[0]}"
    except Exception as e:  # pylint: disable=broad-except
        return 1, "", str(e)


class SecBootPage(SectionPage):
    STANDARD_KEYBIND_TOKENS = []
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("sbctl status",
         "Full Secure Boot setup state",
         "Show",
         lambda: show_output(
             "sbctl status",
             "sbctl status 2>/dev/null || echo 'sbctl not installed'",
             None, privileged=True, timeout=15)),
        ("List EFI variables",
         "ls /sys/firmware/efi/efivars",
         "Show",
         lambda: show_output(
             "EFI variables",
             "ls /sys/firmware/efi/efivars 2>/dev/null || "
             "echo '(not booted via UEFI)'", None)),
        ("TPM2 quote PCR 0-7",
         "tpm2_pcrread sha256:0,1,2,3,4,5,6,7",
         "Read",
         lambda: show_output(
             "TPM2 PCR 0-7",
             "tpm2_pcrread sha256:0,1,2,3,4,5,6,7 "
             "2>/dev/null || echo 'tpm2-tools not installed'", None)),
    ]
    """Secure Boot + TPM2 status + sbctl enrollment."""
    KEY = "secboot"

    def build(self) -> None:
        st = _KIT.KitGroup(
            title="Firmware status",
            note="Reads sbctl status + tpm2_pcrread (sha256 0,7)")
        self.add_group(st)
        if not have("nyxus-secboot"):
            st.add(empty_row("nyxus-secboot missing",
                             "Reinstall nyxus-scripts package"))
            self.add_pill(status_pill("n/a", "warn")); return
        rc, out, _ = sh(["nyxus-secboot", "--json"], timeout=4)
        data = {}
        if rc == 0 and out:
            try: data = json.loads(out)
            except Exception: data = {}
        for k, label in (
            ("secure_boot", "Secure Boot"),
            ("setup_mode",  "Setup Mode"),
            ("enrolled",    "sbctl enrolled"),
            ("tpm_present", "TPM 2.0 chip"),
            ("pcr0",        "PCR 0 (firmware)"),
            ("pcr7",        "PCR 7 (Secure Boot policy)"),
        ):
            st.add(kv_row(label, str(data.get(k, "?"))))

        # Operations
        if have("sbctl"):
            ops = _KIT.KitGroup(
                title="sbctl operations",
                note="Create + enrol Secure Boot keys, sign installed "
                            "binaries. Reboot into firmware setup AFTER "
                            "enrolling.")
            self.add_group(ops)
            ops.add(action_row(
                "Enrol Secure Boot keys (with Microsoft)",
                "sbctl create-keys + enroll-keys --microsoft + sign-all",
                "Enrol",
                lambda: show_output(
                    "Enrol Secure Boot keys",
                    "nyxus-secboot --enroll", self.win, timeout=120),
                css="nyx-pill-ok"))
            ops.add(action_row(
                "Re-sign installed binaries",
                "sbctl sign-all (run after kernel/UKI updates)",
                "Sign",
                lambda: show_output(
                    "Re-sign installed binaries",
                    "nyxus-secboot --sign-all", self.win, timeout=120)))

        # TPM
        if have("tpm2_pcrread"):
            tp = _KIT.KitGroup(title="TPM tools")
            self.add_group(tp)
            tp.add(action_row(
                "Read PCR0/PCR7 (sha256)",
                "tpm2_pcrread sha256:0,7",
                "Read",
                lambda: show_output(
                    "TPM PCR read",
                    "nyxus-secboot --tpm-test", self.win, timeout=30)))

        sb = data.get("secure_boot", "unknown")
        self.add_pill(status_pill(
            sb,
            "ok" if sb == "enabled"
            else ("warn" if sb == "disabled" else "danger")))


class VpnPage(SectionPage):
    STANDARD_KEYBIND_TOKENS = ["nm-applet"]
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("Open NetworkManager applet",
         "Tray icon + connection picker",
         "Open",
         lambda: fire_and_forget("nm-applet")),
        ("List all connections",
         "nmcli connection show",
         "Show",
         lambda: open_terminal("nmcli connection show", None)),
    ]
    """WireGuard + OpenVPN via NetworkManager + nmcli."""
    KEY = "vpn"

    def _pick_and_import(self, kind: str) -> None:
        """Native file picker → nyxus-vpn import (no copy/paste terminal)."""
        dialog = Gtk.FileDialog(title=f"Import {kind.upper()} config")
        filters = Gtk.FileFilter()
        if kind == "ovpn":
            filters.set_name("OpenVPN (.ovpn)")
            filters.add_pattern("*.ovpn")
        else:
            filters.set_name("WireGuard (.conf)")
            filters.add_pattern("*.conf")
        store = Gio.ListStore.new(Gtk.FileFilter)
        store.append(filters)
        dialog.set_filters(store)

        def _done(dlg, result, _k=kind):
            try:
                f = dlg.open_finish(result)
            except Exception:
                return
            if f is None:
                return
            path = f.get_path()
            if not path:
                return
            flag = "--import-ovpn" if _k == "ovpn" else "--import-wg"
            if not have("nyxus-vpn"):
                self.toast("nyxus-vpn helper missing")
                return
            sh_async(
                ["nyxus-vpn", flag, path],
                lambda r: (self.toast(
                    "imported" if r[0] == 0 else "import failed"),
                           self.rebuild()),
                timeout=30)
        parent = self.get_root() if hasattr(self, "get_root") else None
        dialog.open(parent, None, _done)

    def build(self) -> None:
        if not have("nmcli"):
            grp = _KIT.KitGroup(title="NetworkManager required")
            self.add_group(grp)
            grp.add(empty_row(
                "NetworkManager is not available",
                "VPN needs NetworkManager (nmcli) on this system"))
            self.add_pill(status_pill("missing", "danger")); return

        conn = _KIT.KitGroup(
            title="VPN connections",
            note="Connect, disconnect, or import a config")
        self.add_group(conn)
        rc, out, _ = sh(["nyxus-vpn", "--json"], timeout=4) \
            if have("nyxus-vpn") else (1, "", "")
        rows = []
        if rc == 0 and out:
            try: rows = json.loads(out)
            except Exception: rows = []
        if rows:
            for r in rows:
                name  = r.get("name", "?")
                typ   = r.get("type", "?")
                state = r.get("state", "down")
                up = state and state not in ("", "down", "deactivated")
                row = action_row(
                    name,
                    f"{typ} · {state or 'down'}",
                    "Disconnect" if up else "Connect",
                    (lambda n=name: sh_async(["nyxus-vpn", "--down", n],
                        lambda r, x=n: (self.toast(
                            f"disconnected {x}" if r[0] == 0 else "disconnect failed"),
                            self.rebuild()),
                        timeout=15)) if up
                    else (lambda n=name: sh_async(["nyxus-vpn", "--up", n],
                        lambda r, x=n: (self.toast(
                            f"connected {x}" if r[0] == 0 else "connect failed"),
                            self.rebuild()),
                        timeout=20)),
                    css=("nyx-pill-ok" if up else ""))
                conn.add(row)
        else:
            conn.add(empty_row(
                "No VPN connections yet",
                "Import an OpenVPN or WireGuard config below"))

        imp = _KIT.KitGroup(
            title="Import",
            note="Add a VPN from a config file on disk")
        self.add_group(imp)
        if have("nyxus-vpn"):
            imp.add(action_row(
                "Import OpenVPN",
                "Choose a .ovpn file",
                "Choose file",
                lambda: self._pick_and_import("ovpn")))
            imp.add(action_row(
                "Import WireGuard",
                "Choose a .conf file",
                "Choose file",
                lambda: self._pick_and_import("wg")))
        else:
            imp.add(empty_row(
                "Import helper missing",
                "nyxus-vpn is not installed — reconnect after an update"))

        self.add_pill(status_pill(
            f"{len(rows)} connection" + ("" if len(rows) == 1 else "s"),
            "ok" if rows else "warn"))


class DohPage(SectionPage):
    STANDARD_KEYBIND_TOKENS = []
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("View /etc/resolv.conf",
         "Active DNS resolver state",
         "Show",
         lambda: show_output("resolv.conf", "cat /etc/resolv.conf", None)),
        ("Edit dnscrypt-proxy.toml",
         "/etc/dnscrypt-proxy/dnscrypt-proxy.toml — saving asks for admin",
         "Edit",
         lambda: show_editor(
             "/etc/dnscrypt-proxy/dnscrypt-proxy.toml", None,
             title="dnscrypt-proxy.toml")),
        ("Test DNS resolution",
         "dig +short cloudflare.com",
         "Test",
         lambda: show_output(
             "DNS resolution test",
             "dig +short cloudflare.com 2>/dev/null || host cloudflare.com",
             None)),
    ]
    """DNS-over-HTTPS toggle (off / cloudflare / quad9)."""
    KEY = "doh"

    def build(self) -> None:
        if not have("dnscrypt-proxy") or not have("nyxus-doh"):
            grp = _KIT.KitGroup(title="dnscrypt-proxy missing")
            self.add_group(grp)
            grp.add(action_row(
                "Install dnscrypt-proxy",
                "Encrypted DNS — installs dnscrypt-proxy",
                "Install",
                lambda: install_packages(
                    self.win, "dnscrypt-proxy", "dnscrypt-proxy")))
            self.add_pill(status_pill("missing", "danger"))
            return

        rc, out, _ = sh(["nyxus-doh", "--json"], timeout=3)
        data = {}
        if rc == 0 and out:
            try: data = json.loads(out)
            except Exception: data = {}
        mode = data.get("mode", "off")

        st = _KIT.KitGroup(title="Status")
        self.add_group(st)
        st.add(kv_row("Mode", mode))
        st.add(kv_row("dnscrypt-proxy",
                      data.get("service", "inactive")))
        st.add(kv_row("NM override",
                      "present" if data.get("override_present") else "none"))

        sw = _KIT.KitGroup(
            title="Resolver",
            note="dnscrypt-proxy listens on 127.0.0.53; "
                        "NetworkManager override pins all interfaces to it")
        self.add_group(sw)
        # Resolver picker — kit NamedCards (WIP-651): one card per mode,
        # the nyxus-doh mode key as the mono slug, the ring on the active
        # one. Same `nyxus-doh --set` route; the ring follows a
        # successful switch the way the old ACTIVE tag followed a
        # rebuild.
        grid = _KIT.CardGrid(max_per_line=3, min_per_line=1)
        for m, label, sub in (
            ("off",
             "Off (system DNS)",
             "Whatever DHCP / systemd-resolved hands out"),
            ("cloudflare",
             "Cloudflare 1.1.1.1 (DoH)",
             "Privacy-first, no logging, fast"),
            ("quad9",
             "Quad9 9.9.9.9 (DoH + DNSSEC)",
             "Malware-blocking + DNSSEC validation"),
        ):
            card = _KIT.NamedCard(label, note=sub, slug=m, value=m)
            grid.add_card(card, lambda _b, mn=m, g=grid: sh_async(
                ["nyxus-doh", "--set", mn],
                lambda r, x=mn: (self.toast(
                    f"DoH → {x}" if r[0] == 0 else "switch failed"),
                    g.select_value(x) if r[0] == 0 else None),
                timeout=20))
        grid.select_value(mode)
        sw.add(_KIT.grid_row(grid))

        self.add_pill(status_pill(mode, "ok" if mode != "off" else "warn"))


class MacRandomPage(SectionPage):
    """MAC address randomization (off / per-scan / always)."""
    KEY = "mac_random"
    STANDARD_KEYBIND_TOKENS = []
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("View NM conf.d snippet",
         "/etc/NetworkManager/conf.d/99-nyxus-mac.conf",
         "Show",
         lambda: show_output(
             "MAC override snippet",
             "cat /etc/NetworkManager/conf.d/99-nyxus-mac.conf "
             "2>/dev/null || echo '(no override active)'", None)),
        ("Show current link MACs",
         "Per-interface hardware addresses",
         "Show",
         lambda: show_output("Link MACs", "ip -br link", None)),
        ("Restart NetworkManager",
         "Apply MAC policy changes immediately",
         "Restart",
         lambda: show_output(
             "Restart NetworkManager",
             "systemctl restart NetworkManager", None,
             subtitle="Asks for administrator approval",
             privileged=True, timeout=30)),
    ]

    def build(self) -> None:
        if not have("nmcli") or not have("nyxus-mac-randomize"):
            grp = _KIT.KitGroup(title="Required tools missing")
            self.add_group(grp)
            grp.add(empty_row("nmcli + nyxus-mac-randomize",
                              "Install NetworkManager + reinstall nyxus-scripts"))
            self.add_pill(status_pill("n/a", "warn")); return

        rc, out, _ = sh(["nyxus-mac-randomize", "--json"], timeout=3)
        data = {}
        if rc == 0 and out:
            try: data = json.loads(out)
            except Exception: data = {}
        mode = data.get("mode", "off")

        st = _KIT.KitGroup(
            title="Status",
            note="NetworkManager wifi.cloned-mac-address policy")
        self.add_group(st)
        st.add(kv_row("Mode", mode))
        st.add(kv_row("Override",
                      "present" if data.get("override_present") else "none"))
        for ifc in (data.get("interfaces") or [])[:8]:
            st.add(kv_row(ifc.get("name","?"), ifc.get("mac","?")))

        sw = _KIT.KitGroup(
            title="Mode",
            note="Per-scan rotates only during scans (recommended); "
                        "Always assigns a fresh MAC on every association")
        self.add_group(sw)
        # Mode picker — kit NamedCards (WIP-651): one card per policy,
        # the nyxus-mac-randomize mode key as the mono slug, the ring on
        # the active one. Same `--set` route; the ring follows a
        # successful switch.
        grid = _KIT.CardGrid(max_per_line=3, min_per_line=1)
        for m, label, sub in (
            ("off",     "Off (real hardware MAC)",
                "Use the permanent factory MAC"),
            ("perscan", "Per-scan (stable per SSID)",
                "Random MAC during scans, stable per network"),
            ("always",  "Always (new MAC per connection)",
                "New random MAC every association · highest privacy"),
        ):
            card = _KIT.NamedCard(label, note=sub, slug=m, value=m)
            grid.add_card(card, lambda _b, mn=m, g=grid: sh_async(
                ["nyxus-mac-randomize", "--set", mn],
                lambda r, x=mn: (self.toast(
                    f"MAC → {x}" if r[0] == 0 else "switch failed"),
                    g.select_value(x) if r[0] == 0 else None),
                timeout=15))
        grid.select_value(mode)
        sw.add(_KIT.grid_row(grid))

        if have("macchanger"):
            once = _KIT.KitGroup(
                title="One-shot",
                note="Force a single random MAC for a specific iface "
                            "via macchanger (admin password required)")
            self.add_group(once)
            for ifc in (data.get("interfaces") or [])[:6]:
                name = ifc.get("name", "")
                if not name: continue
                once.add(action_row(
                    f"Randomize {name} now",
                    "macchanger -r " + name,
                    "Run",
                    lambda n=name: sh_async(
                        ["nyxus-mac-randomize", "--once", n],
                        lambda r, x=n: self.toast(
                            f"randomized {x}" if r[0] == 0 else "failed"),
                        timeout=10)))

        self.add_pill(status_pill(mode, "ok" if mode != "off" else "warn"))


class FirewallPage(SectionPage):
    """firewalld system firewall (distinct from the USB Firewall page)."""
    KEY = "firewall"
    STANDARD_KEYBIND_TOKENS = []
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("Inspect zones + rules", "Every active firewalld zone and rule",
         "Show",
         lambda: show_output(
             "Firewall zones + rules", "firewall-cmd --list-all", None,
             privileged=True, timeout=15)),
    ]

    def build(self) -> None:
        g = _KIT.KitGroup(
            title="System firewall",
            note="firewalld — the network firewall. USB device policy "
                        "lives under the separate USB Firewall page.")
        self.add_group(g)
        active = False
        if not have("firewall-cmd"):
            g.add(action_row(
                "Install firewalld",
                "The system network firewall",
                "Install",
                lambda: install_packages(self.win, "firewalld", "firewalld"),
                css="nyx-pill-ok"))
        else:
            rc, _, _ = sh(["systemctl", "is-active", "firewalld"], timeout=2)
            active = (rc == 0)
            g.add(kv_row("firewalld", "active" if active else "inactive"))
            zone = "?"
            rcz, outz, _ = sh(["firewall-cmd", "--get-default-zone"], timeout=2)
            if rcz == 0 and outz:
                zone = outz.strip()
            g.add(kv_row("Default zone", zone))
            if active:
                g.add(action_row(
                    "Disable firewall",
                    "Stop firewalld and remove it from startup", "Disable",
                    lambda: sh_async(
                        ["pkexec", "systemctl", "disable", "--now",
                         "firewalld"],
                        lambda r: (self.toast(
                            "firewall off" if r[0] == 0
                            else "needs administrator approval"),
                            self.rebuild()),
                        timeout=30),
                    css="nyx-pill-warn"))
            else:
                g.add(action_row(
                    "Enable firewall",
                    "Start firewalld now and on every boot", "Enable",
                    lambda: sh_async(
                        ["pkexec", "systemctl", "enable", "--now",
                         "firewalld"],
                        lambda r: (self.toast(
                            "firewall on" if r[0] == 0
                            else "needs administrator approval"),
                            self.rebuild()),
                        timeout=30),
                    css="nyx-pill-ok"))
        self.add_pill(status_pill(
            "on" if active else "off", "ok" if active else "warn"))
