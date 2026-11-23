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
"""nyxus_settings_pages_personal — Settings pages, group 3 of the WIP-651
phase-1 carve: Personal, identity & the app roster.

Split out of nyxus_settings.py on 2026-08-15 (agent BK) per the carve in
docs/BRIEF_AGENT_BE_2026-08-15.md §4 and rebuilt kit-only per its §5
contract — every group is a `_KIT.KitGroup`, every curated pickable set a
`_KIT.CardGrid` of `_KIT.NamedCard`s, plain controls stay libadwaita rows.
Behaviour, preference keys, save paths, toasts and deep-links are the
originals, verbatim; only the construction calls changed.

Sections served here: welcome, loginscreen, plymouth, sounds,
accessibility, notifications, language, dock, wallpaper, themepacks,
clipboard, account, sync, backup, drop, parental, compositor,
livewallpaper, screenlock, idle — plus all 19 nyxapp_* sub-sections via
the one AppSettingsPage (deliberately the LAST class in this file; gate
13uq's one-store scan reads everything from that class definition to the
end of the file).

This module is a LIMB of nyxus_settings, not a peer — the same host
binding the group-1/group-2 modules use: nyxus_settings imports THIS
module exactly once, immediately before PAGE_CLASSES, after every shared
name below exists; when the host runs as a script the binding resolves
against sys.modules["__main__"], so the huge host file is never imported
twice (the double-import trap: a second SectionPage class hierarchy).
Do not run this module on its own.

Ships in BOTH trees byte-identical (the two-copy rule: edit the
nyxus-scripts copy, cp to airootfs/opt/nyxus, cmp; audit.sh item 15 walks
the union and fails on drift; build-iso.sh's `nyxus_*.py` glob stages it).
"""

from __future__ import annotations

import json
import os
import re
import shlex
import shutil
import subprocess
import sys as _sys
import textwrap
from datetime import datetime
from pathlib import Path
from typing import Callable, List, Optional, Tuple

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("Gdk", "4.0")
from gi.repository import Adw, Gdk, GLib, Gtk  # noqa: E402


def _host_module():
    """The module that owns the shared Settings machinery.

    Import order guarantees the names exist: nyxus_settings imports this
    module long after SectionPage and every helper below are defined.
    When Settings is launched as a script the host lives in sys.modules
    as "__main__", and importing "nyxus_settings" by name there would
    execute the whole host a second time — hence the lookup order.
    (Same binding as nyxus_settings_pages_devices/_system.)"""
    m = _sys.modules.get("nyxus_settings")
    if m is not None and hasattr(m, "SectionPage"):
        return m
    m = _sys.modules.get("__main__")
    if m is not None and hasattr(m, "SectionPage"):
        return m
    import nyxus_settings as m2
    return m2


def _undo_flow():
    """The WIP-730 undo flow, which lives ONCE in the system pages module.

    Updates and Backup are both homes for "undo the last update" — the
    first because that is where the thought happens, the second because
    that is where a person goes when something broke — and they must offer
    the same thing in the same words. So the implementation lives beside
    UpdatesPage and this module borrows it rather than keeping a second
    copy that could drift.

    Import order makes the lookup safe: nyxus_settings imports the system
    pages module strictly before this one. `None` is a degradation path,
    never a second implementation — the Backup page simply does not grow
    the group, exactly as it did before WIP-730.
    """
    m = _sys.modules.get("nyxus_settings_pages_system")
    if m is not None and hasattr(m, "undo_group"):
        return m
    return None


_S = _host_module()

# The shared machinery, bound once under the same names the code below
# used when it lived in nyxus_settings.py — the moved pages read
# byte-identically to their pre-split selves.
SectionPage            = _S.SectionPage
_KIT                   = _S._KIT
APP_PREFS_FILE         = _S.APP_PREFS_FILE
APP_SPECS              = _S.APP_SPECS
APP_UNIVERSAL_PREFS    = _S.APP_UNIVERSAL_PREFS
AS_ICON_DIR            = _S.AS_ICON_DIR
HAS_APP_PREFS          = _S.HAS_APP_PREFS
LIBEXEC                = _S.LIBEXEC
LOG_DIR                = _S.LOG_DIR
NYXAPP_PREFIX          = _S.NYXAPP_PREFIX
_clear_group           = _S._clear_group
_ime_running           = _S._ime_running
_no_scramble           = _S._no_scramble
_present_detail        = _S._present_detail
_selectable_wallpaper_slugs = _S._selectable_wallpaper_slugs
action_row             = _S.action_row
app_load_prefs         = _S.app_load_prefs
app_save_prefs         = _S.app_save_prefs
autostart_enabled      = _S.autostart_enabled
debounced              = _S.debounced
empty_row              = _S.empty_row
find_desktop_entry     = _S.find_desktop_entry
fire_and_forget        = _S.fire_and_forget
have                   = _S.have
hypridle_prefs         = _S.hypridle_prefs
install_packages       = _S.install_packages
kv_row                 = _S.kv_row
load_prefs             = _S.load_prefs
log                    = _S.log
open_terminal          = _S.open_terminal
privileged_status      = _S.privileged_status
regenerate_hypridle    = _S.regenerate_hypridle
run_privileged         = _S.run_privileged
save_prefs             = _S.save_prefs
set_autostart          = _S.set_autostart
sh                     = _S.sh
sh_async               = _S.sh_async
show_editor            = _S.show_editor
show_output            = _S.show_output
show_password_change   = _S.show_password_change
show_shell_change      = _S.show_shell_change
status_pill            = _S.status_pill

try:
    CFG_FILE = _S.CFG_FILE
except AttributeError:
    CFG_FILE = Path.home() / ".config" / "nyxus" / "settings.json"

_QH_DEFAULTS = {
    "quiet_hours": False,
    "quiet_from": "22:00",
    "quiet_to": "07:00",
    "alarms_always": False,
    "priority": ["Nyxus Clock"],
}
_QH_HELPER = Path.home() / ".local" / "bin" / "nyxus-quiet-hours"
_QH_UNIT = (Path.home() / ".config" / "systemd" / "user"
            / "nyxus-quiet-hours.service")
_QH_TIMER = (Path.home() / ".config" / "systemd" / "user"
             / "nyxus-quiet-hours.timer")
_QH_STATE = Path.home() / ".config" / "nyxus" / "quiet-hours.state"


def _qh_notif_prefs() -> dict:
    """Nested `notifications` dict only — never lock_* (WIP-419)."""
    raw = load_prefs().get("notifications")
    if not isinstance(raw, dict):
        raw = {}
    out = dict(_QH_DEFAULTS)
    if "quiet_hours" in raw:
        out["quiet_hours"] = bool(raw["quiet_hours"])
    for key in ("quiet_from", "quiet_to"):
        v = _qh_norm_hhmm(str(raw.get(key, out[key])))
        if v:
            out[key] = v
    if "alarms_always" in raw:
        out["alarms_always"] = bool(raw["alarms_always"])
    prio = raw.get("priority", out["priority"])
    if isinstance(prio, list):
        out["priority"] = [str(x).strip() for x in prio if str(x).strip()]
    elif isinstance(prio, str) and prio.strip():
        out["priority"] = [prio.strip()]
    else:
        out["priority"] = list(_QH_DEFAULTS["priority"])
    return out


def _qh_put_pref(key: str, value) -> None:
    prefs = load_prefs()
    block = _qh_notif_prefs()
    block[key] = value
    prefs["notifications"] = block
    save_prefs(prefs)


def _qh_norm_hhmm(text: str) -> str:
    m = re.fullmatch(r"\s*(\d{1,2}):(\d{2})\s*", text or "")
    if not m:
        return ""
    h, mi = int(m.group(1)), int(m.group(2))
    if not (0 <= h <= 23 and 0 <= mi <= 59):
        return ""
    return f"{h:02d}:{mi:02d}"


def _qh_in_window(now: datetime, start: str, end: str) -> bool:
    s = _qh_norm_hhmm(start)
    e = _qh_norm_hhmm(end)
    if not s or not e:
        return False
    cur = now.hour * 60 + now.minute
    a = int(s[:2]) * 60 + int(s[3:5])
    b = int(e[:2]) * 60 + int(e[3:5])
    if a == b:
        return False
    if a < b:
        return a <= cur < b
    return cur >= a or cur < b


def _qh_load_state() -> dict:
    try:
        st = json.loads(_QH_STATE.read_text(encoding="utf-8"))
        if isinstance(st, dict):
            st.setdefault("schedule_armed", False)
            st.setdefault("user_override", False)
            return st
    except Exception:
        pass
    return {"schedule_armed": False, "user_override": False}


def _qh_save_state(st: dict) -> None:
    try:
        _QH_STATE.parent.mkdir(parents=True, exist_ok=True)
        _QH_STATE.write_text(json.dumps(st, indent=2) + "\n",
                             encoding="utf-8")
    except OSError as e:
        log.warning("quiet-hours state: %s", e)


def _qh_detect_daemon() -> str:
    for proc in ("mako", "dunst", "swaync"):
        rc, out, _ = sh(["pgrep", "-x", proc], timeout=2)
        if rc == 0 and (out or "").strip():
            return proc
    for proc in ("mako", "dunst", "swaync"):
        if have(proc):
            return proc
    return ""


def _qh_dnd_get(daemon: str) -> bool:
    if daemon == "mako":
        rc, out, _ = sh(["makoctl", "mode"], timeout=2)
        return "do-not-disturb" in (out or "")
    if daemon == "dunst":
        rc, out, _ = sh(["dunstctl", "is-paused"], timeout=2)
        return "true" in (out or "").lower()
    if daemon == "swaync":
        rc, out, _ = sh(["swaync-client", "-D"], timeout=2)
        return "true" in (out or "").lower()
    return False


def _qh_dnd_set(daemon: str, on: bool) -> None:
    """Absolute DND set — never toggle (swaync -d is a toggle)."""
    if not daemon:
        return
    cur = _qh_dnd_get(daemon)
    if cur == bool(on):
        return
    if daemon == "mako":
        if on:
            sh(["makoctl", "mode", "-a", "do-not-disturb"], timeout=3)
        else:
            sh(["makoctl", "mode", "-r", "do-not-disturb"], timeout=3)
    elif daemon == "dunst":
        sh(["dunstctl", "set-paused", "true" if on else "false"], timeout=3)
    elif daemon == "swaync":
        sh(["swaync-client", "-d"], timeout=3)


def _qh_bypass_capability(daemon: str) -> dict:
    if daemon == "dunst":
        return {
            "can": True,
            "short": "dunst skip_pause",
            "subtitle": "dunst: skip_pause for named apps "
                        "(~/.config/dunst/nyxus-priority.conf; include "
                        "is added only if dunstrc already exists)",
        }
    if daemon == "mako":
        return {
            "can": True,
            "short": "mako criteria",
            "subtitle": "mako: criteria keep listed apps visible in "
                        "do-not-disturb (include file; honest if "
                        "this mako has no include=)",
        }
    if daemon == "swaync":
        return {
            "can": False,
            "short": "swaync cannot",
            "subtitle": "swaync has no per-app DND bypass — the list "
                        "is stored and is not applied",
        }
    return {
        "can": False,
        "short": "no daemon",
        "subtitle": "no notification daemon — list is stored; DND "
                    "apply waits until mako, dunst, or swaync runs",
    }


def _qh_install_units() -> str:
    """Write helper + systemd --user unit/timer into $HOME (night-light pattern)."""
    try:
        _QH_HELPER.parent.mkdir(parents=True, exist_ok=True)
        _QH_UNIT.parent.mkdir(parents=True, exist_ok=True)
    except OSError as e:
        return str(e)
    helper = textwrap.dedent(r'''
        #!/usr/bin/env python3
        """Nyxus quiet hours — apply DND schedule with Settings closed."""
        import json, os, re, subprocess
        from datetime import datetime
        from pathlib import Path

        PREFS = Path.home() / ".config" / "nyxus" / "settings.json"
        STATE = Path.home() / ".config" / "nyxus" / "quiet-hours.state"
        DUNST = Path.home() / ".config" / "dunst" / "nyxus-priority.conf"
        MAKO = Path.home() / ".config" / "mako" / "nyxus-priority"

        def sh(argv):
            try:
                p = subprocess.run(argv, capture_output=True, text=True, timeout=3)
                return p.returncode, p.stdout or ""
            except Exception:
                return 1, ""

        def load_block():
            try:
                raw = json.loads(PREFS.read_text(encoding="utf-8"))
            except Exception:
                return {}
            n = raw.get("notifications")
            return n if isinstance(n, dict) else {}

        def norm(text):
            m = re.fullmatch(r"\s*(\d{1,2}):(\d{2})\s*", text or "")
            if not m:
                return ""
            h, mi = int(m.group(1)), int(m.group(2))
            if not (0 <= h <= 23 and 0 <= mi <= 59):
                return ""
            return f"{h:02d}:{mi:02d}"

        def in_window(start, end):
            s, e = norm(start), norm(end)
            if not s or not e or s == e:
                return False
            now = datetime.now()
            cur = now.hour * 60 + now.minute
            a = int(s[:2]) * 60 + int(s[3:5])
            b = int(e[:2]) * 60 + int(e[3:5])
            if a < b:
                return a <= cur < b
            return cur >= a or cur < b

        def st_load():
            try:
                st = json.loads(STATE.read_text(encoding="utf-8"))
                if isinstance(st, dict):
                    return st
            except Exception:
                pass
            return {"schedule_armed": False, "user_override": False}

        def st_save(st):
            STATE.parent.mkdir(parents=True, exist_ok=True)
            STATE.write_text(json.dumps(st, indent=2) + "\n", encoding="utf-8")

        def daemon():
            for proc in ("mako", "dunst", "swaync"):
                rc, out = sh(["pgrep", "-x", proc])
                if rc == 0 and out.strip():
                    return proc
            return ""

        def dnd_get(d):
            if d == "mako":
                rc, out = sh(["makoctl", "mode"])
                return "do-not-disturb" in out
            if d == "dunst":
                rc, out = sh(["dunstctl", "is-paused"])
                return "true" in out.lower()
            if d == "swaync":
                rc, out = sh(["swaync-client", "-D"])
                return "true" in out.lower()
            return False

        def dnd_set(d, on):
            if not d or dnd_get(d) == bool(on):
                return
            if d == "mako":
                sh(["makoctl", "mode", "-a" if on else "-r", "do-not-disturb"])
            elif d == "dunst":
                sh(["dunstctl", "set-paused", "true" if on else "false"])
            elif d == "swaync":
                sh(["swaync-client", "-d"])

        def apply_bypass(n, d):
            names = n.get("priority")
            if names is None:
                names = ["Nyxus Clock"]
            elif not isinstance(names, list):
                names = [str(names).strip()] if str(names).strip() else ["Nyxus Clock"]
            names = [str(x).strip() for x in names if str(x).strip()]
            always = bool(n.get("alarms_always"))
            if d == "dunst":
                DUNST.parent.mkdir(parents=True, exist_ok=True)
                lines = ["# generated by nyxus-quiet-hours — do not edit\n"]
                if always:
                    for i, app in enumerate(names):
                        lines += [f"[nyxus_prio_{i}]\n",
                                  f"    appname = {app}\n",
                                  "    skip_pause = true\n\n"]
                DUNST.write_text("".join(lines), encoding="utf-8")
                rc_path = Path.home() / ".config" / "dunst" / "dunstrc"
                if rc_path.is_file():
                    text = rc_path.read_text(encoding="utf-8")
                    block = ("# BEGIN NYXUS-QUIET-HOURS\n"
                             f"include = {DUNST}\n"
                             "# END NYXUS-QUIET-HOURS\n")
                    if "# BEGIN NYXUS-QUIET-HOURS" in text:
                        text = re.sub(
                            r"# BEGIN NYXUS-QUIET-HOURS.*?# END NYXUS-QUIET-HOURS\n",
                            block, text, count=1, flags=re.S)
                    else:
                        text = text.rstrip() + "\n" + block
                    rc_path.write_text(text, encoding="utf-8")
                sh(["dunstctl", "reload"])
            elif d == "mako":
                MAKO.parent.mkdir(parents=True, exist_ok=True)
                lines = ["# generated by nyxus-quiet-hours — do not edit\n"]
                if always:
                    for app in names:
                        q = app.replace('"', '\\"')
                        lines += [f'[mode=do-not-disturb app-name="{q}"]\n',
                                  "invisible=0\n\n"]
                MAKO.write_text("".join(lines), encoding="utf-8")
                cfg = Path.home() / ".config" / "mako" / "config"
                if cfg.is_file():
                    text = cfg.read_text(encoding="utf-8")
                    block = ("# BEGIN NYXUS-QUIET-HOURS\n"
                             f"include={MAKO}\n"
                             "# END NYXUS-QUIET-HOURS\n")
                    if "# BEGIN NYXUS-QUIET-HOURS" in text:
                        text = re.sub(
                            r"# BEGIN NYXUS-QUIET-HOURS.*?# END NYXUS-QUIET-HOURS\n",
                            block, text, count=1, flags=re.S)
                    else:
                        text = text.rstrip() + "\n" + block
                    cfg.write_text(text, encoding="utf-8")
                sh(["makoctl", "reload"])

        def main():
            n = load_block()
            d = daemon()
            apply_bypass(n, d)
            st = st_load()
            enabled = bool(n.get("quiet_hours"))
            if not enabled:
                if st.get("schedule_armed"):
                    dnd_set(d, False)
                st["schedule_armed"] = False
                st["user_override"] = False
                st_save(st)
                return
            win = in_window(str(n.get("quiet_from", "22:00")),
                            str(n.get("quiet_to", "07:00")))
            if win:
                if not st.get("user_override"):
                    if not dnd_get(d):
                        dnd_set(d, True)
                        st["schedule_armed"] = True
                st_save(st)
                return
            st["user_override"] = False
            if st.get("schedule_armed"):
                dnd_set(d, False)
                st["schedule_armed"] = False
            st_save(st)

        if __name__ == "__main__":
            main()
    ''').lstrip()
    unit = textwrap.dedent(f"""\
        [Unit]
        Description=Nyxus quiet hours — apply Do Not Disturb schedule

        [Service]
        Type=oneshot
        ExecStart={_QH_HELPER}
        """)
    timer = textwrap.dedent("""\
        [Unit]
        Description=Nyxus quiet hours schedule

        [Timer]
        OnBootSec=30s
        OnUnitActiveSec=60s
        Persistent=true
        AccuracySec=15s

        [Install]
        WantedBy=timers.target
        """)
    try:
        _QH_HELPER.write_text(helper, encoding="utf-8")
        _QH_HELPER.chmod(0o755)
        _QH_UNIT.write_text(unit, encoding="utf-8")
        _QH_TIMER.write_text(timer, encoding="utf-8")
    except OSError as e:
        return str(e)
    sh(["systemctl", "--user", "daemon-reload"], timeout=4)
    return ""


class NotificationsPage(SectionPage):
    KEY = "notifications"

    def _detect(self) -> str:
        for proc in ("mako", "dunst", "swaync"):
            rc, out, _ = sh(["pgrep", "-x", proc], timeout=2)
            if rc == 0 and out.strip():
                return proc
        for proc in ("mako", "dunst", "swaync"):
            if have(proc):
                return proc + ":installed"
        return ""

    def build(self) -> None:
        self.daemon_full = self._detect()
        self.daemon = self.daemon_full.split(":")[0] if self.daemon_full \
            else ""

        # Detection summary
        det = _KIT.KitGroup(title="Notification daemon")
        self.add_group(det)
        for name in ("mako", "dunst", "swaync"):
            rc, out, _ = sh(["pgrep", "-x", name], timeout=2)
            running = (rc == 0 and bool(out.strip()))
            installed = have(name) or have(name + "ctl") or \
                        (name == "swaync" and have("swaync-client"))
            mark = "running" if running else \
                   ("installed" if installed else "missing")
            row = kv_row(name, mark)
            det.add(row)

        if not self.daemon:
            warn = _KIT.KitGroup(
                title="No daemon active",
                note="Apps that send notifications via D-Bus will "
                            "fail silently until one is installed and "
                            "running. Install mako, dunst, or swaync.")
            self.add_group(warn)
            self._build_quiet_hours()
            self.add_pill(status_pill("inactive", "danger"))
            return

        # DND toggle
        dnd_grp = _KIT.KitGroup(
            title="Do Not Disturb",
            note="Silences popups system-wide")
        self.add_group(dnd_grp)
        dnd_on = self._dnd_state()
        sw = Adw.SwitchRow(title="Do Not Disturb",
                           subtitle=f"daemon: {self.daemon}")
        sw.set_active(dnd_on)
        sw.connect("notify::active", self._on_dnd)
        dnd_grp.add(sw)
        self._dnd_switch = sw

        # Quiet hours / alarms always / priority — GAP-917. Nested
        # `notifications` dict only; lock_* keys stay on ScreenLockPage
        # (WIP-419).
        self._build_quiet_hours()

        # External-device arrival notifications (USB drives, phones, …)
        ext_grp = _KIT.KitGroup(
            title="External devices",
            note="Toast when a USB drive, phone, or media is "
                        "plugged in or removed (nyxus-usb-watch user "
                        "systemd unit)")
        self.add_group(ext_grp)
        rc_a, _, _ = sh(
            ["systemctl", "--user", "is-active",
             "nyxus-usb-watch.service"], timeout=2)
        active = (rc_a == 0)
        usb_sw = Adw.SwitchRow(
            title="Notify on USB plug-in / removal",
            subtitle="active" if active
            else "inactive — no toast on plug events")
        usb_sw.set_active(active)
        usb_sw.connect("notify::active", self._on_usb_watch_toggle)
        ext_grp.add(usb_sw)

        # Quick controls
        qc = _KIT.KitGroup(title="Quick controls")
        self.add_group(qc)
        # Use sh_async so the UI never blocks waiting for the daemon.
        def _ctl(argv, toast_msg):
            sh_async(argv, lambda r: self.toast(toast_msg), timeout=4)

        if self.daemon == "mako":
            qc.add(action_row("Dismiss all", "makoctl dismiss --all",
                              "Dismiss",
                              lambda: _ctl(["makoctl", "dismiss", "--all"],
                                           "dismissed all"),
                              css="nyx-pill-warn"))
            qc.add(action_row("Dismiss latest", "makoctl dismiss",
                              "Dismiss",
                              lambda: _ctl(["makoctl", "dismiss"],
                                           "dismissed latest")))
            qc.add(action_row("Restore last", "makoctl restore",
                              "Restore",
                              lambda: _ctl(["makoctl", "restore"],
                                           "restored")))
            qc.add(action_row("Reload config", "makoctl reload",
                              "Reload",
                              lambda: _ctl(["makoctl", "reload"],
                                           "reloaded")))
        elif self.daemon == "dunst":
            qc.add(action_row("Close all", "dunstctl close-all", "Close",
                              lambda: _ctl(["dunstctl", "close-all"],
                                           "closed all"),
                              css="nyx-pill-warn"))
            qc.add(action_row("Close latest", "dunstctl close", "Close",
                              lambda: _ctl(["dunstctl", "close"],
                                           "closed latest")))
            qc.add(action_row("Show context menu", "dunstctl context",
                              "Open",
                              lambda: _ctl(["dunstctl", "context"],
                                           "context")))
        elif self.daemon == "swaync":
            qc.add(action_row("Toggle panel", "swaync-client -t", "Toggle",
                              lambda: _ctl(["swaync-client", "-t"],
                                           "toggled")))
            qc.add(action_row("Reload", "swaync-client -R", "Reload",
                              lambda: _ctl(["swaync-client", "-R"],
                                           "reloaded")))

        # History
        hist = _KIT.KitGroup(title="History")
        self.add_group(hist)
        if self.daemon == "dunst":
            rc, out, _ = sh(["dunstctl", "count", "history"], timeout=3)
            n = (out or "0").strip()
            hist.add(kv_row("Stored notifications", n))
            hist.add(action_row("Show history popup",
                                "dunstctl history-pop",
                                "Show",
                                lambda: sh_async(
                                    ["dunstctl", "history-pop"],
                                    None, timeout=3)))
        elif self.daemon == "mako":
            rc, out, _ = sh(["makoctl", "history"], timeout=3)
            try:
                arr = json.loads(out or "{}").get("data", [[]])[0]
            except Exception:
                arr = []
            hist.add(kv_row("Stored notifications", str(len(arr))))
            for n in arr[-5:]:
                summ = (n.get("summary", {}) or {}).get("data", "?")
                app  = (n.get("app-name", {}) or {}).get("data", "?")
                hist.add(kv_row(f"{app}", str(summ)[:60]))
        elif self.daemon == "swaync":
            # Real history dump via the swaync session-bus method
            # `org.erikreider.swaync.cc.GetHistory`. We invoke it with
            # `busctl --user --json=short` so the output is parseable
            # JSON (`busctl` is part of systemd, always present).
            # The reply has shape:
            #   {"type":"(aa{sv})","data":[[ {<sv map>}, ... ]]}
            # Each entry exposes summary/body/app-name/time as variants.
            rc, n_out, _ = sh(["swaync-client", "--count"], timeout=2)
            try:
                n = int((n_out or "0").strip())
            except ValueError:
                n = 0
            rc2, m_out, _ = sh(["swaync-client", "--get-dnd"], timeout=2)
            dnd_on = "true" in (m_out or "").lower()
            hist.add(kv_row("Pending notifications", str(n)))
            hist.add(kv_row("Do Not Disturb",
                            "ON — silenced" if dnd_on else "OFF"))
            entries = self._swaync_history()
            if entries:
                hist.add(kv_row("Stored in history", str(len(entries))))
                for e in entries[:8]:
                    app = e.get("app", "system")
                    summ = e.get("summary", "")[:60] or "(no summary)"
                    body = e.get("body", "")[:80]
                    sub = f"{app}" + (f"  ·  {body}" if body else "")
                    hist.add(kv_row(summ, sub))
            else:
                hist.add(empty_row(
                    "No history available",
                    "swaync stores nothing or busctl/jq missing"))
            hist.add(action_row(
                "Open notification panel",
                "Toggles the swaync slide-in panel",
                "Open",
                lambda: sh_async(["swaync-client", "-t", "-sw"],
                                 None, timeout=3)))
            hist.add(action_row(
                "Dismiss all notifications",
                "Clears every pending swaync entry",
                "Clear",
                lambda: sh_async(["swaync-client", "-C"],
                                 None, timeout=3)))
            hist.add(action_row(
                "Reload swaync config",
                "Re-reads ~/.config/swaync/config.json",
                "Reload",
                lambda: sh_async(["swaync-client", "-R"],
                                 None, timeout=3)))
        else:
            hist.add(empty_row(
                f"Notification daemon '{self.daemon}' not recognised",
                "Install dunst, mako, or swaync — NYXUS auto-detects"))

        self.add_pill(status_pill(self.daemon, "ok"))

    def _swaync_history(self) -> list[dict]:
        """Pull swaync's notification history off the session bus.

        Uses ``busctl --user --json=short call`` (systemd ships busctl
        everywhere, jq is required to parse). Returns a list of dicts
        ``{app, summary, body, time}`` newest-first, capped at 30. On
        any failure: log + return ``[]`` so the UI shows the empty
        state — never raises.
        """
        if not (have("busctl") and have("jq")):
            return []
        rc, out, err = sh(
            ["busctl", "--user", "--json=short", "call",
             "org.erikreider.swaync.cc", "/swaync",
             "org.erikreider.swaync.cc", "GetHistory"],
            timeout=3)
        if rc != 0 or not out:
            log.info("swaync GetHistory rc=%s err=%s", rc, (err or "")[:80])
            return []
        # busctl --json=short emits {"type":"(aa{sv})","data":[[ {sv...}, ... ]]}
        # Each entry's "value" field carries the variant payload.
        # `sh()` doesn't accept stdin; use subprocess directly so we
        # can pipe the busctl JSON straight into jq.
        jq_filter = (
            '(.data[0] // []) | map({'
            '  app:     ((.["app-name"]    // .app // {}).data // "system"),'
            '  summary: ((.summary         // {}).data // ""),'
            '  body:    (((.body           // {}).data // "")'
            '            | gsub("\\n"; " ") | .[0:160]),'
            '  time:    ((.time            // {}).data // 0)'
            '}) | sort_by(-.time) | .[0:30]'
        )
        try:
            cp = subprocess.run(
                ["jq", "-c", jq_filter],
                input=out, capture_output=True, text=True, timeout=3)
        except Exception as e:  # pylint: disable=broad-except
            log.warning("swaync history jq invoke: %s", e)
            return []
        if cp.returncode != 0 or not cp.stdout.strip():
            log.info("swaync history jq parse err=%s",
                     (cp.stderr or "")[:80])
            return []
        try:
            return json.loads(cp.stdout)
        except Exception as e:  # pylint: disable=broad-except
            log.warning("swaync history json decode: %s", e)
            return []

    def _dnd_state(self) -> bool:
        if self.daemon == "mako":
            rc, out, _ = sh(["makoctl", "mode"], timeout=2)
            return "do-not-disturb" in (out or "")
        if self.daemon == "dunst":
            rc, out, _ = sh(["dunstctl", "is-paused"], timeout=2)
            return "true" in (out or "").lower()
        if self.daemon == "swaync":
            rc, out, _ = sh(["swaync-client", "-D"], timeout=2)
            return "true" in (out or "").lower()
        return False

    def _on_dnd(self, sw, _pspec) -> None:
        on = sw.get_active()
        self._dnd_apply(on)
        # User owns DND now — the schedule must not fight this flip.
        self._qh_mark_user_override()
        self.toast(f"DND {'on' if on else 'off'}")

    def _dnd_apply(self, on: bool) -> None:
        """Set DND to an absolute state (not a toggle)."""
        daemon = getattr(self, "daemon", "") or _qh_detect_daemon()
        _qh_dnd_set(daemon, on)

    def _qh_mark_user_override(self) -> None:
        n = _qh_notif_prefs()
        st = _qh_load_state()
        if (n.get("quiet_hours") and _qh_in_window(
                datetime.now(), str(n["quiet_from"]), str(n["quiet_to"]))):
            # In-window flip of the main DND switch — schedule must not fight.
            st["user_override"] = True
            st["schedule_armed"] = False
        else:
            # Daytime / off-schedule DND is unrelated; do not block tonight.
            st["user_override"] = False
        _qh_save_state(st)

    def _build_quiet_hours(self) -> None:
        n = _qh_notif_prefs()
        cap = _qh_bypass_capability(getattr(self, "daemon", "") or "")
        note = (
            "Turns Do Not Disturb on during the window, even if "
            "Settings is closed. A systemd --user timer runs "
            "~/.local/bin/nyxus-quiet-hours every minute."
        )
        grp = _KIT.KitGroup(title="Quiet hours", note=note)
        self.add_group(grp)
        self._qh_css()

        qh = Adw.SwitchRow(
            title="Quiet hours",
            subtitle="Schedule Do Not Disturb for a daily window")
        qh.set_active(bool(n["quiet_hours"]))
        qh.connect("notify::active", self._on_qh_enable)
        grp.add(qh)

        from_row = Adw.EntryRow(title="From (HH:MM)")
        from_row.set_text(str(n["quiet_from"]))
        from_row.add_css_class("nyx-qh-entry")
        from_apply = Gtk.Button(label="Apply")
        from_apply.add_css_class("nyx-pill")
        from_apply.set_valign(Gtk.Align.CENTER)
        from_apply.connect(
            "clicked",
            lambda _b, r=from_row: self._on_qh_time("quiet_from", r))
        from_row.add_suffix(from_apply)
        grp.add(from_row)

        to_row = Adw.EntryRow(title="To (HH:MM)")
        to_row.set_text(str(n["quiet_to"]))
        to_row.add_css_class("nyx-qh-entry")
        to_apply = Gtk.Button(label="Apply")
        to_apply.add_css_class("nyx-pill")
        to_apply.set_valign(Gtk.Align.CENTER)
        to_apply.connect(
            "clicked",
            lambda _b, r=to_row: self._on_qh_time("quiet_to", r))
        to_row.add_suffix(to_apply)
        grp.add(to_row)

        al_sub = cap["subtitle"]
        al = Adw.SwitchRow(title="Alarms always", subtitle=al_sub)
        al.set_active(bool(n["alarms_always"]))
        al.connect("notify::active", self._on_qh_alarms)
        grp.add(al)

        prio = _KIT.KitGroup(
            title="Priority list",
            note="notify-send -a identities that should still "
                        "notify during DND. Default includes Nyxus Clock.")
        self.add_group(prio)
        self._qh_prio_grp = prio
        self._qh_rebuild_priority(n["priority"])

        self._qh_install_and_run()

    def _qh_css(self) -> None:
        if getattr(NotificationsPage, "_qh_css_done", False):
            return
        css = Gtk.CssProvider()
        css.load_from_data(b"""
.nyx-qh-entry:hover, .nyx-qh-entry entry:hover {
  border-color: #b7e6f2;
}
.nyx-qh-entry:focus, .nyx-qh-entry:focus-within, .nyx-qh-entry entry:focus {
  border-color: #7fe8ff;
}
.nyx-dnd-break {
  color: #aa6ece;
}
""")
        display = Gdk.Display.get_default()
        if display is not None:
            Gtk.StyleContext.add_provider_for_display(
                display, css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 50)
        NotificationsPage._qh_css_done = True

    def _qh_rebuild_priority(self, names: list) -> None:
        grp = getattr(self, "_qh_prio_grp", None)
        if grp is None:
            return
        _clear_group(grp)
        cap = _qh_bypass_capability(getattr(self, "daemon", "") or "")
        if not names:
            grp.add(empty_row(
                "No priority apps",
                "Nyxus Clock is the default — add it or another -a name"))
        for name in names:
            sub = ("breaks through DND — " + cap["short"]
                   if cap["can"] else
                   "stored; this daemon cannot exempt apps")
            row = Adw.ActionRow(title=name, subtitle=sub)
            if cap["can"]:
                row.add_css_class("nyx-dnd-break")
            rm = Gtk.Button(label="Remove")
            rm.add_css_class("nyx-pill")
            rm.set_valign(Gtk.Align.CENTER)
            rm.connect("clicked",
                       lambda _b, nm=name: self._on_qh_remove(nm))
            row.add_suffix(rm)
            grp.add(row)
        add_row = Adw.EntryRow(title="Add app or -a identity")
        add_row.add_css_class("nyx-qh-entry")
        add_btn = Gtk.Button(label="Add")
        add_btn.add_css_class("nyx-pill")
        add_btn.set_valign(Gtk.Align.CENTER)
        add_btn.connect("clicked",
                        lambda _b, r=add_row: self._on_qh_add(r))
        add_row.add_suffix(add_btn)
        add_row.connect("apply", lambda r: self._on_qh_add(r))
        grp.add(add_row)
        grp.add(action_row(
            "Clear list",
            "Remove every priority identity",
            "Clear",
            self._on_qh_clear,
            css="nyx-pill-warn"))

    def _on_qh_enable(self, sw, _pspec) -> None:
        _qh_put_pref("quiet_hours", bool(sw.get_active()))
        st = _qh_load_state()
        st["user_override"] = False
        _qh_save_state(st)
        self._qh_install_and_run()
        self.toast("quiet hours " + ("on" if sw.get_active() else "off"))

    def _on_qh_time(self, key: str, entry: Adw.EntryRow) -> None:
        v = _qh_norm_hhmm(entry.get_text())
        if not v:
            self.toast("use HH:MM (e.g. 22:00)")
            return
        entry.set_text(v)
        _qh_put_pref(key, v)
        st = _qh_load_state()
        st["user_override"] = False
        _qh_save_state(st)
        self._qh_install_and_run()
        self.toast(f"{key.replace('_', ' ')} {v}")

    def _on_qh_alarms(self, sw, _pspec) -> None:
        _qh_put_pref("alarms_always", bool(sw.get_active()))
        self._qh_install_and_run()
        self.toast("alarms always " + ("on" if sw.get_active() else "off"))

    def _on_qh_add(self, entry: Adw.EntryRow) -> None:
        name = (entry.get_text() or "").strip()
        if not name:
            self.toast("type an app name or notify -a identity")
            return
        n = _qh_notif_prefs()
        names = list(n["priority"])
        if name in names:
            self.toast("already on the list")
            return
        names.append(name)
        _qh_put_pref("priority", names)
        entry.set_text("")
        self._qh_rebuild_priority(names)
        self._qh_install_and_run()
        self.toast(f"added {name}")

    def _on_qh_remove(self, name: str) -> None:
        n = _qh_notif_prefs()
        names = [x for x in n["priority"] if x != name]
        _qh_put_pref("priority", names)
        self._qh_rebuild_priority(names)
        self._qh_install_and_run()
        self.toast(f"removed {name}")

    def _on_qh_clear(self) -> None:
        _qh_put_pref("priority", [])
        self._qh_rebuild_priority([])
        self._qh_install_and_run()
        self.toast("priority list cleared")

    def _qh_install_and_run(self) -> None:
        err = _qh_install_units()
        if err:
            self.toast(f"quiet hours install: {err}")
            return
        n = _qh_notif_prefs()
        if n["quiet_hours"]:
            sh_async(
                ["systemctl", "--user", "enable", "--now",
                 "nyxus-quiet-hours.timer"],
                None, timeout=8)
        else:
            sh_async(
                ["systemctl", "--user", "disable", "--now",
                 "nyxus-quiet-hours.timer"],
                None, timeout=8)
        if _QH_HELPER.is_file():
            sh([str(_QH_HELPER)], timeout=8)
            sw = getattr(self, "_dnd_switch", None)
            if sw is not None:
                try:
                    sw.handler_block_by_func(self._on_dnd)
                    sw.set_active(self._dnd_state())
                    sw.handler_unblock_by_func(self._on_dnd)
                except TypeError:
                    pass

    def _on_usb_watch_toggle(self, sw: Adw.SwitchRow,
                             _pspec: object) -> None:
        wanted = sw.get_active()
        verb = "enable --now" if wanted else "disable --now"
        sh_async(
            f"systemctl --user {verb} nyxus-usb-watch.service",
            lambda r: self.toast(
                "USB watcher " + ("on" if wanted else "off")
                if r[0] == 0
                else f"systemd failed: {(r[2] or '').strip()[:80]}"))


class AccessibilityPage(SectionPage):
    KEY = "accessibility"
    # GAP-950 / GAP-5, 2026-08-15. These tokens were `wvkbd` and `magnus`,
    # neither of which is packaged or packageable (both AUR-only), so the
    # keybind group could never match a bind and the tools list below could
    # never resolve a binary — the page rendered "not installed" forever
    # while `squeekboard` sat on the ISO doing nothing. `packages.x86_64`
    # ~285 says in its own words that squeekboard REPLACES wvkbd; this is
    # the half of that sentence that was never carried out.
    STANDARD_KEYBIND_TOKENS = ["orca", "squeekboard"]
    STANDARD_RESET_NS = ["font_scale"]
    STANDARD_ADVANCED = [
        ("Reset cursor size",
         "hyprctl keyword cursor:size 24",
         "Reset",
         lambda: sh_async(
             ["hyprctl", "keyword", "cursor:size", "24"],
             None, timeout=2)),
        ("Open ~/.config/autostart",
         "Manage every XDG autostart entry by hand",
         "Open",
         lambda: fire_and_forget(
             f"xdg-open {Path.home() / '.config/autostart'}")),
    ]

    def build(self) -> None:
        text = _KIT.KitGroup(
            title="Reading",
            note="Helps visibility on dense panels and small screens")
        self.add_group(text)

        # Text scale (delegates to Appearance — we mirror it here for
        # discoverability, just like macOS shows display zoom in two places)
        prefs = load_prefs()
        cur_scale = float(prefs.get("font_scale", 1.0))
        scale_row = Adw.ActionRow(
            title="Text scale",
            subtitle=f"current: {cur_scale:.2f}× — also editable in "
                     f"Appearance")
        sc = Gtk.Scale.new_with_range(
            Gtk.Orientation.HORIZONTAL, 0.8, 1.6, 0.05)
        sc.set_value(cur_scale)
        sc.set_size_request(220, -1)
        sc.set_draw_value(True)
        debounced(sc, lambda v: self._on_scale_value(v))
        scale_row.add_suffix(sc)
        text.add(scale_row)

        # Cursor size
        rc, out, _ = sh(["hyprctl", "getoption", "cursor:size", "-j"],
                        timeout=2) if have("hyprctl") else (1, "", "")
        try:
            cur_csz = int(json.loads(out or "{}").get("int", 24))
        except Exception:
            cur_csz = 24
        if have("hyprctl"):
            csz_row = Adw.ActionRow(title="Cursor size",
                                    subtitle=f"current: {cur_csz} px")
            csz = Gtk.Scale.new_with_range(
                Gtk.Orientation.HORIZONTAL, 16, 64, 2)
            csz.set_value(cur_csz)
            csz.set_size_request(220, -1)
            csz.set_draw_value(True)
            debounced(csz,
                      lambda v: sh_async(
                          ["hyprctl", "keyword", "cursor:size",
                           str(int(v))], None, timeout=2))
            csz_row.add_suffix(csz)
            text.add(csz_row)

        # Motion (mirrors Appearance toggle)
        motion = _KIT.KitGroup(
            title="Motion",
            note="Reduce or disable motion for vestibular comfort")
        self.add_group(motion)
        if have("hyprctl"):
            rc, out, _ = sh(["hyprctl", "getoption",
                             "animations:enabled", "-j"], timeout=2)
            try:
                anims_on = bool(json.loads(out or "{}").get("int", 1))
            except Exception:
                anims_on = True
            sw = Adw.SwitchRow(title="Animations enabled",
                               subtitle="Window open/close, workspace "
                                        "transitions, layer slides")
            sw.set_active(anims_on)
            sw.connect("notify::active",
                       lambda s, _p: sh_async(
                           ["hyprctl", "keyword", "animations:enabled",
                            "true" if s.get_active() else "false"],
                           lambda r: self.toast(
                               "applied" if r[0] == 0 else "failed"),
                           timeout=2))
            motion.add(sw)
        else:
            motion.add(empty_row("hyprctl not found",
                                  "Animation toggle requires Hyprland"))

        # High contrast — locked off per GALAXY contract
        contrast = _KIT.KitGroup(
            title="Contrast",
            note="Nyxus Suxyn locks the visual theme; system high "
                        "contrast is intentionally disabled. Use text "
                        "scale and cursor size instead.")
        self.add_group(contrast)
        contrast.add(kv_row("System theme", "Nyxus Suxyn (locked)"))

        # Pointers to assistive tools — launch on demand
        tools = _KIT.KitGroup(title="Assistive tools")
        self.add_group(tools)
        for label, bin_, sub in (
            ("On-screen keyboard (squeekboard)", "squeekboard",
             "Starts the keyboard; it rises when you tap into a text field"),
            ("Screen reader (orca)", "orca",
             "Reads the screen aloud and describes what is focused"),
        ):
            if have(bin_):
                tools.add(action_row(label, sub, "Launch",
                                      lambda b=bin_: fire_and_forget(b)))
            else:
                tools.add(empty_row(label, f"{bin_} not installed"))

        # ── the magnifier, said plainly instead of offered (GAP-5/GAP-950) ──
        # This row used to offer "Launch" for `magnus`, which is AUR-only and
        # therefore can never be present on an image built from the official
        # repositories — so the row was a permanent "magnus not installed",
        # i.e. the build advertising something it can never keep. There is no
        # repo equivalent (`packages.x86_64` ~291 records the same finding
        # against WIP-124). Saying so is the honest surface; a Launch button
        # for a binary that cannot exist is not.
        # `empty_row`, not `kv_row`: kv_row puts its text in a right-hand
        # value label sized for "GALAXY (locked)", and a sentence there is
        # both unreadable and — measured in the harness — invisible to
        # anything reading the row's subtitle. empty_row is the shipped shape
        # for "this is not here, and here is why".
        tools.add(empty_row(
            "Screen magnifier",
            "not available on this build — no screen magnifier exists in "
            "the Arch repositories this image is built from"))

        # Persistent autostart — the macOS / Windows pattern is "ON in
        # accessibility = ON every login". We wire this through the
        # standard XDG autostart mechanism (~/.config/autostart/*.desktop)
        # so it survives reboot AND reflects the system state on every
        # page open. NYXUS does not start an a11y daemon by default;
        # the user explicitly opts in here.
        autos = _KIT.KitGroup(
            title="Sign-in autostart",
            note="Start these helpers automatically on every login")
        self.add_group(autos)
        self._autostart_dir = Path.home() / ".config" / "autostart"
        # The magnifier row is gone rather than left to print "magnus not
        # installed" on every page open: an autostart switch for a binary
        # that cannot be installed is a switch that can never be turned on.
        for label, bin_, fname in (
            ("Auto-start screen reader (Orca)", "orca", "orca.desktop"),
            ("Auto-start on-screen keyboard", "squeekboard",
             "squeekboard.desktop"),
        ):
            if not have(bin_):
                autos.add(empty_row(label, f"{bin_} not installed"))
                continue
            sw_row = Adw.SwitchRow(title=label,
                                   subtitle=f"~/.config/autostart/{fname}")
            sw_row.set_active(self._autostart_present(fname))
            sw_row.connect(
                "notify::active",
                lambda s, _p, b=bin_, f=fname, lbl=label:
                    self._toggle_autostart(s, b, f, lbl))
            autos.add(sw_row)

        self.add_pill(status_pill("a11y", "ok"))

    # WIP-656 (2026-08-15, BO): moved home. This method sat at the tail
    # of AppPermissionsPage (a pre-split misplacement that rode into the
    # group-2 module), so the slider above raised AttributeError on
    # every drag — swallowed into log.warning by `debounced`'s except.
    # The page's own STANDARD_RESET_NS = ["font_scale"] always said this
    # class owns the key. Body verbatim from the stray copy.
    def _on_scale_value(self, raw: float) -> None:
        v = round(raw, 2)
        prefs = load_prefs()
        prefs["font_scale"] = v
        save_prefs(prefs)
        self.toast(f"text scale → {v:.2f}× (sign out to apply fully)")

    def _autostart_present(self, fname: str) -> bool:
        try:
            return (self._autostart_dir / fname).exists()
        except Exception:
            return False

    def _toggle_autostart(self, sw, exe: str, fname: str, label: str) -> None:
        """Write or remove an XDG autostart .desktop file. Always-on
        path — no helper required (lives in the user's own home)."""
        try:
            path = self._autostart_dir / fname
            if sw.get_active():
                self._autostart_dir.mkdir(parents=True, exist_ok=True)
                path.write_text(
                    f"[Desktop Entry]\nType=Application\nName={label}\n"
                    f"Exec={exe}\nX-GNOME-Autostart-enabled=true\n"
                    f"NoDisplay=false\nTerminal=false\n",
                    encoding="utf-8")
                self.toast(f"{label}: auto-start ON")
            else:
                if path.exists():
                    path.unlink()
                self.toast(f"{label}: auto-start OFF")
        except Exception as e:
            log.warning("autostart toggle failed: %s", e)
            self.toast(f"failed: {e}")


# ──────────────────────────────────────────────────────────────────────
# PARENTAL CONTROLS — bedtime nudge + web hostname blocklist.
#
# Hard contract (matches user prefs in replit.md):
#   · NEVER touches faillock/pam_tally/pam_faillock — bedtime is a
#     loginctl lock, not a lockout. The user can re-enter their
#     password at any time.
#   · OFF by default. The toggle row makes the helper write its first
#     hosts/timer entry. With no entries, the helper is a no-op.
#   · Every privileged action goes through nyxus-parental-helper via
#     pkexec; this Python file never edits /etc/hosts or
#     /etc/systemd/system itself.
# ──────────────────────────────────────────────────────────────────────
class ParentalControlsPage(SectionPage):
    STANDARD_KEYBIND_TOKENS = []
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("View blocklist (/etc/hosts.nyxus-parental)",
         "Inspect the appended host entries",
         "Show",
         lambda: show_output(
             "Parental blocklist",
             "cat /etc/hosts.nyxus-parental 2>/dev/null || "
             "echo '(no blocklist entries — toggle Web blocklist ON and add a host)'",
             None)),
        ("View bedtime timer status",
         "Whether the bedtime nudge timer is active",
         "Show",
         lambda: show_output(
             "Bedtime timer",
             "systemctl --user status nyxus-bedtime.timer "
             "2>/dev/null || echo '(bedtime timer inactive — enable Bedtime nudge first)'",
             None)),
        ("View parental helper log",
         "/var/log/nyxus-parental.log",
         "Show",
         lambda: show_output(
             "Parental helper log",
             "tail -n 200 /var/log/nyxus-parental.log 2>/dev/null || "
             "echo '(no parental helper log — helper has not run yet)'",
             None, privileged=True, timeout=20)),
    ]
    KEY = "parental"
    HELPER = "/usr/local/libexec/nyxus-parental-helper"

    def build(self) -> None:
        warn = _KIT.KitGroup(
            title="Parental Controls",
            note="Bedtime nudge + web hostname blocklist. "
                        "These are NUDGES — never account lockouts. "
                        "The user can always unlock with their password.")
        self.add_group(warn)
        warn.add(kv_row("Helper",
                        "installed" if Path(self.HELPER).exists()
                        else "not installed — see nyxus-parental-helper"))

        # ── Web blocklist ─────────────────────────────────────────────
        web = _KIT.KitGroup(
            title="Web blocklist",
            note="Resolves the host to 0.0.0.0 system-wide via "
                        "/etc/hosts. Browsers, apps, everything.")
        self.add_group(web)

        self._blocklist_group = web
        self._refresh_blocklist()

        add_row = Adw.ActionRow(title="Block a hostname",
                                subtitle="example: ads.example.com")
        self._block_entry = Gtk.Entry()
        self._block_entry.set_placeholder_text("hostname")
        self._block_entry.set_size_request(220, -1)
        add_row.add_suffix(self._block_entry)
        add_btn = Gtk.Button(label="Block")
        add_btn.add_css_class("suggested-action")
        add_btn.connect("clicked", lambda *_: self._add_block())
        add_row.add_suffix(add_btn)
        web.add(add_row)

        # ── Bedtime ───────────────────────────────────────────────────
        bed = _KIT.KitGroup(
            title="Bedtime",
            note="At the start time, the session locks. The user "
                        "can unlock with their password whenever.")
        self.add_group(bed)

        bed_row = Adw.ActionRow(
            title=f"Set bedtime for current user ({Path('~').expanduser().name})",
            subtitle="HH:MM start, HH:MM end (uses systemd timer)")
        self._bed_user = Gtk.Entry()
        self._bed_user.set_text(Path('~').expanduser().name)
        self._bed_user.set_size_request(120, -1)
        self._bed_user.set_placeholder_text("user")
        bed_row.add_suffix(self._bed_user)
        self._bed_start = Gtk.Entry()
        self._bed_start.set_size_request(80, -1)
        self._bed_start.set_placeholder_text("22:00")
        bed_row.add_suffix(self._bed_start)
        self._bed_end = Gtk.Entry()
        self._bed_end.set_size_request(80, -1)
        self._bed_end.set_placeholder_text("06:00")
        bed_row.add_suffix(self._bed_end)
        set_btn = Gtk.Button(label="Set")
        set_btn.add_css_class("suggested-action")
        set_btn.connect("clicked", lambda *_: self._set_bedtime())
        bed_row.add_suffix(set_btn)
        bed.add(bed_row)

        clear_row = Adw.ActionRow(
            title="Clear bedtime",
            subtitle="Disables the bedtime timer for this user")
        clear_btn = Gtk.Button(label="Clear")
        clear_btn.add_css_class("destructive-action")
        clear_btn.connect("clicked", lambda *_: self._clear_bedtime())
        clear_row.add_suffix(clear_btn)
        bed.add(clear_row)

        self.add_pill(status_pill("parental", "ok"))

    # Read directly from the public, world-readable blocklist file.
    # The helper writes it with mode 0644 so a plain read needs no
    # pkexec — that would gratuitously prompt for a password just to
    # display the page. ALL mutating actions still go through pkexec.
    BLOCKLIST_FILE = Path("/etc/hosts.d/nyxus-parental")

    def _refresh_blocklist(self) -> None:
        for r in getattr(self, "_dyn_block_rows", []):
            try: self._blocklist_group.remove(r)
            except Exception: pass
        self._dyn_block_rows = []

        hosts: list[str] = []
        try:
            if self.BLOCKLIST_FILE.exists():
                for ln in self.BLOCKLIST_FILE.read_text().splitlines():
                    ln = ln.strip()
                    if not ln or ln.startswith("#"): continue
                    parts = ln.split()
                    if len(parts) >= 2:
                        hosts.append(parts[1])
        except Exception as e:
            log.warning("blocklist read failed: %s", e)
        if not hosts:
            row = empty_row("No hosts blocked yet",
                            "Use the box below to add one")
            self._blocklist_group.add(row)
            self._dyn_block_rows.append(row)
            return
        for h in hosts:
            row = Adw.ActionRow(title=h, subtitle="0.0.0.0 → /etc/hosts")
            btn = Gtk.Button.new_from_icon_name("user-trash-symbolic")
            btn.add_css_class("flat")
            btn.connect("clicked",
                        lambda _b, hh=h: self._remove_block(hh))
            row.add_suffix(btn)
            self._blocklist_group.add(row)
            self._dyn_block_rows.append(row)

    def _add_block(self) -> None:
        h = (self._block_entry.get_text() or "").strip()
        if not h:
            self.toast("Enter a hostname first"); return
        sh_async(["pkexec", self.HELPER, "add-host-block", h],
                 lambda r: (self._block_entry.set_text(""),
                            self._refresh_blocklist(),
                            self.toast(
                                "blocked" if r[0] == 0
                                else f"failed: {r[2][:80]}")),
                 timeout=10)

    def _remove_block(self, h: str) -> None:
        sh_async(["pkexec", self.HELPER, "remove-host-block", h],
                 lambda r: (self._refresh_blocklist(),
                            self.toast(
                                "unblocked" if r[0] == 0
                                else f"failed: {r[2][:80]}")),
                 timeout=10)

    def _set_bedtime(self) -> None:
        u = (self._bed_user.get_text() or "").strip()
        s = (self._bed_start.get_text() or "").strip()
        e = (self._bed_end.get_text() or "").strip()
        if not (u and s and e):
            self.toast("Fill user, start, and end (HH:MM)"); return
        sh_async(["pkexec", self.HELPER, "set-bedtime", u, s, e],
                 lambda r: self.toast(
                     f"bedtime set for {u}: {s}–{e}" if r[0] == 0
                     else f"failed: {r[2][:80]}"),
                 timeout=10)

    def _clear_bedtime(self) -> None:
        u = (self._bed_user.get_text() or "").strip()
        if not u:
            self.toast("Enter the user to clear"); return
        sh_async(["pkexec", self.HELPER, "clear-bedtime", u],
                 lambda r: self.toast(
                     f"bedtime cleared for {u}" if r[0] == 0
                     else f"failed: {r[2][:80]}"),
                 timeout=10)


class AccountPage(SectionPage):
    """Your account — the most personal page in the OS (WIP-651
    flagship): an identity hero built from the machine's REAL state
    (the ~/.face photo large under the shell Launcher's circular-mask
    construction translated to GTK, the display name, the username, the
    honest admin pill), then the three sign-in methods as kit cards
    with live state pills — password via the caller's own `passwd -S`,
    fingerprint via the same fprintd read HEMERA and the lock pages
    use, face unlock with its lock-screen-only scope stated in the
    ruling's own words. Beneath the restyle nothing moved: the
    change-photo and change-name flows, the nyxus-account-helper pkexec
    routes, every deep-link and prefs key are the originals, verbatim.
    Other users stay the Users page's list — this page only links there
    (one source). All reads happen at render; nothing polls."""

    KEY = "account"
    STANDARD_KEYBIND_TOKENS = []
    STANDARD_RESET_NS = ["account"]
    HELPER = "nyxus-account-helper"

    # ── identity reads (always available) ─────────────────────────────
    @staticmethod
    def _me() -> str:
        try:
            return os.environ.get("USER") or Path.home().name
        except Exception:
            return "user"

    @classmethod
    def _entry(cls) -> dict:
        rc, out, _ = sh(["getent", "passwd", cls._me()], timeout=2)
        p = out.strip().split(":") if rc == 0 and out.strip() else []
        if len(p) < 7:
            return {}
        return {"name": p[0], "uid": p[2], "gecos": p[4],
                "home": p[5], "shell": p[6]}

    @classmethod
    def _groups(cls) -> List[str]:
        rc, out, _ = sh(["id", "-Gn", cls._me()], timeout=2)
        return out.split() if rc == 0 else []

    @classmethod
    def _display_name(cls) -> str:
        gecos = (cls._entry().get("gecos") or "").split(",")[0].strip()
        return gecos or cls._me()

    @classmethod
    def _avatar_path(cls) -> Optional[Path]:
        """Where this account's picture actually lives, in the order the
        rest of the system resolves it."""
        for cand in (AS_ICON_DIR / cls._me(), Path.home() / ".face"):
            try:
                if cand.is_file() and cand.stat().st_size > 0:
                    return cand
            except Exception:
                continue
        return None

    # ── page ──────────────────────────────────────────────────────────
    def build(self) -> None:
        self._usable, self._why = privileged_status(self.HELPER)

        self.hero_grp = _KIT.KitGroup(title="You")
        self.add_group(self.hero_grp)
        self.pic_grp = _KIT.KitGroup(
            title="Your picture",
            note="Shown on the login screen, in the Hub and anywhere "
                        "the system names you")
        self.add_group(self.pic_grp)
        self.name_grp = _KIT.KitGroup(
            title="Your name",
            note="Your display name — what people and apps call you, "
                        "as distinct from the username you log in with")
        self.add_group(self.name_grp)
        self.signin_grp = _KIT.KitGroup(
            title="Sign-in methods",
            note="How you prove it's you — each card shows its live "
                        "state")
        self.add_group(self.signin_grp)
        self.admin_grp = _KIT.KitGroup(
            title="Administrator access",
            note="Administrators can change system-wide settings and "
                        "install software. Membership of the wheel group is "
                        "what grants it.")
        self.add_group(self.admin_grp)
        self.related_grp = _KIT.KitGroup(
            title="Related settings",
            note="Other places that show or use your account")
        self.add_group(self.related_grp)

        self._render()

    def _render(self) -> None:
        self._render_hero()
        self._render_picture()
        self._render_name()
        self._render_signin()
        self._render_admin()
        self._render_related()
        self.clear_pills()
        self.add_pill(status_pill(
            "administrator" if "wheel" in self._groups() else "standard",
            "ok" if "wheel" in self._groups() else "warn"))

    # ── hero ──────────────────────────────────────────────────────────
    def _render_hero(self) -> None:
        """The identity hero — the person, large and real: the ~/.face
        photo (or the honest initial) under the circular mask, display
        name, username, admin state. The Change-photo button rides the
        SAME _pick_picture flow the picture group offers — one flow,
        two doors, nothing duplicated."""
        _clear_group(self.hero_grp)
        info = self._entry()
        me = self._me()
        is_admin = "wheel" in self._groups()

        hero = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        hero.set_margin_top(14)
        hero.set_margin_bottom(12)
        hero.append(self._avatar_widget(96))
        name_lbl = Gtk.Label(label=self._display_name())
        name_lbl.add_css_class("nyx-page-title")
        name_lbl.set_halign(Gtk.Align.CENTER)
        hero.append(name_lbl)
        sub = Gtk.Label(label=f"{me}  ·  uid {info.get('uid', '?')}")
        sub.add_css_class("nyx-page-sub")
        sub.set_halign(Gtk.Align.CENTER)
        hero.append(sub)
        pill = status_pill(
            "Administrator" if is_admin else "Standard user",
            "ok" if is_admin else "info")
        pill.set_halign(Gtk.Align.CENTER)
        hero.append(pill)
        change = Gtk.Button(label="Change photo…")
        change.add_css_class("nyx-pill")
        change.set_halign(Gtk.Align.CENTER)
        change.set_margin_top(4)
        change.connect("clicked", lambda _b: self._pick_picture())
        hero.append(change)
        row = Adw.PreferencesRow()
        row.set_activatable(False)
        row.set_selectable(False)
        row.set_child(hero)
        self.hero_grp.add(row)

        rc, host, _ = sh(["hostnamectl", "--static"], timeout=2)
        self.hero_grp.add(kv_row(
            "Signed in to", (host.strip() or "this machine")))
        self.hero_grp.add(kv_row("Home folder", info.get("home", "?")))

    def _avatar_widget(self, px: int) -> Gtk.Widget:
        """Round avatar, or an initial when no picture is set.

        The photo path is the shell Launcher's avatar construction
        translated to GTK — QML's PreserveAspectCrop + circular
        MultiEffect mask becomes cairo: scale the image to COVER a
        px×px square, clip to the inscribed circle. A DrawingArea has a
        fixed content size, so the circle can never stretch into an
        ellipse inside a row the way a free-sizing Picture can; the
        ring and ground stay the existing .nyx-avatar CSS."""
        path = self._avatar_path()
        if path is not None:
            try:
                from gi.repository import GdkPixbuf
                pb = GdkPixbuf.Pixbuf.new_from_file(str(path))
                if pb.get_width() <= 0 or pb.get_height() <= 0:
                    raise ValueError("empty image")
                area = Gtk.DrawingArea()
                area.set_content_width(px)
                area.set_content_height(px)
                area.add_css_class("nyx-avatar")
                area.set_valign(Gtk.Align.CENTER)
                area.set_halign(Gtk.Align.CENTER)

                def draw(_a, cr, w, h, pb=pb):
                    cr.arc(w / 2.0, h / 2.0, min(w, h) / 2.0,
                           0.0, 6.283185307179586)
                    cr.clip()
                    sw, sh = pb.get_width(), pb.get_height()
                    scale = max(w / sw, h / sh)   # cover, never letterbox
                    cr.translate((w - sw * scale) / 2.0,
                                 (h - sh * scale) / 2.0)
                    cr.scale(scale, scale)
                    Gdk.cairo_set_source_pixbuf(cr, pb, 0, 0)
                    cr.paint()

                area.set_draw_func(draw)
                return area
            except Exception as e:
                log.warning("avatar render %s: %s", path, e)
        initial = (self._display_name() or "?").strip()[:1].upper()
        lbl = Gtk.Label(label=initial or "?")
        lbl.set_size_request(px, px)
        lbl.add_css_class("nyx-avatar-initial")
        lbl.set_valign(Gtk.Align.CENTER)
        # CENTER, not the default FILL — inside a wide box the label
        # would stretch and the 999px radius turns it into a full-width
        # ellipse (photographed doing exactly that at 96px).
        lbl.set_halign(Gtk.Align.CENTER)
        return lbl

    # ── picture ───────────────────────────────────────────────────────
    def _render_picture(self) -> None:
        _clear_group(self.pic_grp)
        path = self._avatar_path()
        where = (str(path) if path is not None
                 else "no picture set — a letter is shown instead")
        row = Adw.ActionRow(title="Your picture", subtitle=where)
        row.add_prefix(self._avatar_widget(48))
        btn = Gtk.Button(label="Choose…")
        btn.add_css_class("nyx-pill")
        btn.set_valign(Gtk.Align.CENTER)
        btn.connect("clicked", lambda _b: self._pick_picture())
        row.add_suffix(btn)
        self.pic_grp.add(row)

        if path is not None:
            self.pic_grp.add(action_row(
                "Remove picture",
                "Go back to the plain initial",
                "Remove",
                self._remove_picture,
                css="nyx-pill-warn"))

        # Be explicit about the two-tier storage — the system-wide copy is
        # the one the greeter can read, and it is the one that needs root.
        if self._usable:
            self.pic_grp.add(kv_row(
                "Visible on the login screen",
                "yes — copied to the system icon folder",
                f"{AS_ICON_DIR}/{self._me()} (needs an admin password once)"))
        else:
            self.pic_grp.add(empty_row(
                "Login screen will keep the old picture",
                f"{self._why}. Your picture still changes everywhere "
                f"inside your session."))

    def _pick_picture(self) -> None:
        dlg = Gtk.FileChooserNative(
            title="Choose your account picture",
            transient_for=self.win,
            action=Gtk.FileChooserAction.OPEN,
            accept_label="Use", cancel_label="Cancel")
        flt = Gtk.FileFilter()
        flt.set_name("Images")
        for pat in ("png", "jpg", "jpeg", "webp", "bmp"):
            flt.add_pattern(f"*.{pat}")
            flt.add_pattern(f"*.{pat.upper()}")
        dlg.add_filter(flt)
        dlg.connect("response", self._on_picture_chosen)
        dlg.show()
        self._pic_dlg = dlg   # keep alive

    def _on_picture_chosen(self, dlg, resp) -> None:
        gfile = dlg.get_file() if resp == Gtk.ResponseType.ACCEPT else None
        dlg.destroy()
        if gfile is None:
            return
        src = gfile.get_path()
        if not src:
            return
        # 1. ~/.face — always works, no privilege, and is what most
        #    in-session surfaces read.
        face = Path.home() / ".face"
        try:
            shutil.copy2(src, face)
            face.chmod(0o644)
        except Exception as e:
            self.toast(f"could not set picture: {e}")
            return
        prefs = load_prefs()
        prefs.setdefault("account", {})["picture_source"] = src
        save_prefs(prefs)
        self.toast("picture updated")
        self._render()
        # 2. System-wide copy for the greeter. AccountsService only reads
        #    PNG reliably, and the helper enforces that, so convert first
        #    when we can rather than handing it a rejected .jpg.
        png = self._as_png(src)
        if png is None:
            self.toast("picture set for your session "
                       "(login screen needs a PNG)")
            return
        run_privileged(
            self.HELPER, ["set-avatar", self._me(), str(png)],
            self._on_avatar_privileged)

    @staticmethod
    def _as_png(src: str) -> Optional[Path]:
        """Return a PNG path for `src`, converting into the cache if the
        source is not already a PNG. None if we cannot produce one."""
        if src.lower().endswith(".png"):
            return Path(src)
        out = LOG_DIR / "account-picture.png"
        for cmd in (["magick", src, str(out)],
                    ["convert", src, str(out)],
                    ["ffmpeg", "-y", "-i", src, str(out)]):
            if not have(cmd[0]):
                continue
            if sh(cmd, timeout=15)[0] == 0 and out.is_file():
                return out
        return None

    def _on_avatar_privileged(self, ok: bool, msg: str) -> None:
        self.toast("picture set everywhere, including the login screen"
                   if ok else f"login-screen picture unchanged — {msg}")
        self._render_picture()

    def _remove_picture(self) -> None:
        try:
            face = Path.home() / ".face"
            if face.exists():
                face.unlink()
        except Exception as e:
            self.toast(f"could not remove: {e}")
            return
        prefs = load_prefs()
        prefs.get("account", {}).pop("picture_source", None)
        save_prefs(prefs)
        self.toast("picture removed")
        self._render()

    # ── display name ──────────────────────────────────────────────────
    def _render_name(self) -> None:
        _clear_group(self.name_grp)
        entry_row = Adw.EntryRow(title="Display name")
        entry_row.set_text(self._display_name())
        save = Gtk.Button(label="Save")
        save.add_css_class("nyx-pill-ok")
        save.set_valign(Gtk.Align.CENTER)
        save.set_sensitive(self._usable)
        save.connect("clicked",
                     lambda _b: self._save_name(entry_row.get_text().strip()))
        entry_row.add_suffix(save)
        self.name_grp.add(entry_row)
        self.name_grp.add(kv_row(
            "Username", self._me(),
            "Fixed — renaming a Linux account breaks file ownership. "
            "Create a second account under Users instead."))
        if not self._usable:
            self.name_grp.add(empty_row(
                "Display name is read-only right now", self._why))

    def _save_name(self, name: str) -> None:
        if not name:
            self.toast("name cannot be empty")
            return
        if ":" in name or "," in name:
            self.toast("name cannot contain ':' or ','")
            return
        self.toast("asking for administrator approval…")
        run_privileged(
            self.HELPER, ["set-name", self._me(), name],
            lambda ok, msg: (self.toast(
                f"display name → {name}" if ok
                else f"name unchanged — {msg}"), self._render()))

    # ── sign-in method reads (honest, unprivileged, render-time) ──────
    def _password_state(self) -> Tuple[str, str, str]:
        """(pill, kind, note). passwd is setuid, so `passwd -S` reports
        the caller's OWN status without privilege; anything it will not
        say is an honest unknown, never a guess."""
        rc, out, _ = sh(["passwd", "-S"], timeout=3)
        parts = out.split() if rc == 0 else []
        flag = parts[1] if len(parts) > 1 else ""
        # Notes stay SHORT on purpose: CardGrid is homogeneous, and an
        # ellipsizing label still reports its full text as natural
        # width — one long note widens every cell until the grid
        # collapses to one card per line (photographed).
        if flag == "P":
            return ("SET", "ok", "Protects login and sudo")
        if flag == "NP":
            return ("NOT SET", "danger", "No password — set one now")
        if flag == "L":
            return ("LOCKED", "warn", "Password sign-in locked")
        return ("UNKNOWN", "warn", "Needs privilege to read")

    def _fingerprint_state(self) -> Tuple[str, str, str]:
        """(pill, kind, note) — the same fprintd read HEMERA and the
        lock surfaces use; honest 'not available' when the stack is
        absent rather than a hopeful blank."""
        if not have("fprintd-list"):
            return ("N/A", "info", "Not available on this system")
        rc, out, _ = sh(["fprintd-list", self._me()], timeout=4)
        if rc == 0 and out and "#" in out:
            n = len([l for l in out.splitlines() if "#" in l])
            return ("ENROLLED", "ok",
                    f"{n} finger{'s' if n != 1 else ''} · login and sudo")
        if rc == 0 and out:
            return ("NONE", "warn", "Reader here · none enrolled")
        return ("NO READER", "info", "No fingerprint reader found")

    def _face_state(self) -> Tuple[str, str, str]:
        """(pill, kind, note). Face unlock's scope is a decision, not a
        capability gap — the card says so either way."""
        if have("howdy"):
            return ("LOCK ONLY", "info", "Lock screen, by decision")
        return ("NOT INSTALLED", "info", "Only ever the lock screen")

    # One pill riding in a sign-in card's preview slot — the HEMERA
    # protection-card construction, so the two card walls read as one
    # system.
    @staticmethod
    def _signin_pill(label: str, kind: str) -> Gtk.Widget:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        box.set_halign(Gtk.Align.CENTER)
        box.set_valign(Gtk.Align.CENTER)
        box.set_margin_top(14)
        box.set_margin_bottom(6)
        pill = status_pill(label, kind)
        pill.set_halign(Gtk.Align.CENTER)
        box.append(pill)
        return box

    # ── sign-in ───────────────────────────────────────────────────────
    def _render_signin(self) -> None:
        _clear_group(self.signin_grp)

        # The ways in, as kit cards with their REAL states — read fresh
        # at render, never polled. The password card's click is the
        # verbatim show_password_change route the old action row drove:
        # passwd is genuinely interactive (old password, twice-typed
        # new one) and the value only ever reaches passwd.
        grid = _KIT.CardGrid(max_per_line=3, min_per_line=2)
        p_pill, p_kind, p_note = self._password_state()
        grid.add_card(_KIT.NamedCard(
            "Password",
            note=p_note, slug="passwd",
            preview=self._signin_pill(p_pill, p_kind)),
            lambda _b: show_password_change(self.win))
        f_pill, f_kind, f_note = self._fingerprint_state()
        grid.add_card(_KIT.NamedCard(
            "Fingerprint",
            note=f_note, slug="fprintd",
            preview=self._signin_pill(f_pill, f_kind)),
            lambda _b: show_output(
                "Fingerprint enrolment",
                f"fprintd-list {self._me()}", self.win))
        w_pill, w_kind, w_note = self._face_state()
        grid.add_card(_KIT.NamedCard(
            "Face unlock",
            note=w_note, slug="howdy",
            preview=self._signin_pill(w_pill, w_kind)),
            lambda _b: self.win.navigate_to_section("screenlock"))
        self.signin_grp.add(_KIT.grid_row(grid))

        # The biometrics ruling in plain words, next to the cards it
        # governs — scope by decision, not omission.
        self.signin_grp.add(empty_row(
            "Why face unlock stops at the lock screen",
            "Fingerprint covers login and sudo. Face recognition is "
            "convenience-grade — it has been fooled with photographs — "
            "so it only ever unlocks the lock screen. A decision, not "
            "a missing feature."))

        info = self._entry()
        shell_row = Adw.ActionRow(
            title="Login shell", subtitle=info.get("shell", "?"))
        shell_btn = Gtk.Button(label="Change")
        shell_btn.add_css_class("nyx-pill")
        shell_btn.set_valign(Gtk.Align.CENTER)
        shell_btn.connect("clicked", lambda _b: show_shell_change(self.win))
        shell_row.add_suffix(shell_btn)
        self.signin_grp.add(shell_row)
        rc, out, _ = sh(["last", "-n", "2", "-w", self._me()], timeout=3)
        lines = [l for l in (out or "").splitlines() if l.strip()
                 and not l.startswith("wtmp")]
        if len(lines) > 1:
            self.signin_grp.add(kv_row(
                "Previous sign-in", " ".join(lines[1].split()[3:8])))
        rc, out, _ = sh(["loginctl", "list-sessions", "--no-legend"],
                        timeout=3)
        mine = [l for l in (out or "").splitlines() if self._me() in l]
        self.signin_grp.add(kv_row(
            "Active sessions", str(len(mine)) if mine else "1"))

    # ── administrator ─────────────────────────────────────────────────
    def _render_admin(self) -> None:
        _clear_group(self.admin_grp)
        groups = self._groups()
        is_admin = "wheel" in groups
        self.admin_grp.add(kv_row(
            "Account type",
            "Administrator" if is_admin else "Standard user",
            "You can make system-wide changes after confirming your password"
            if is_admin else
            "System-wide changes need an administrator's password"))
        rc, out, _ = sh(["getent", "group", "wheel"], timeout=2)
        parts = out.strip().split(":") if rc == 0 else []
        members = parts[3].split(",") if len(parts) >= 4 and parts[3] else []
        self.admin_grp.add(kv_row(
            "Administrators on this machine",
            ", ".join(members) if members else "(none)"))
        self.admin_grp.add(kv_row(
            "Your groups", " ".join(groups) if groups else "(none)"))
        # Self-demotion/promotion is deliberately NOT offered here: a user
        # removing their own last admin rights is unrecoverable without a
        # rescue boot. Users owns that, with the full picture in view.
        self.admin_grp.add(action_row(
            "Manage who is an administrator",
            "Add or remove other people's admin rights under Users",
            "Open Users",
            lambda: self.win.navigate_to_section("users")))

    # ── related ───────────────────────────────────────────────────────
    def _render_related(self) -> None:
        _clear_group(self.related_grp)
        for title, sub, key in (
            ("Other people", "Add, remove and manage other accounts",
             "users"),
            ("Login screen", "What the greeter shows before you sign in",
             "loginscreen"),
            ("NYXUS Account", "Optional cloud sync for your settings bundle",
             "sync"),
            ("Privacy &amp; Security", "What apps may see and do", "privacy"),
        ):
            self.related_grp.add(action_row(
                title, sub, "Open",
                lambda k=key: self.win.navigate_to_section(k)))

    def standard_advanced_rows(self):
        return [
            ("Where your picture is stored",
             f"~/.face for this session, {AS_ICON_DIR}/{self._me()} "
             f"for the login screen",
             "Open",
             lambda: fire_and_forget(f"xdg-open {Path.home()}")),
            ("Show raw account record",
             "getent passwd + id — exactly what the system knows",
             "Show",
             lambda: show_output(
                 "Account record",
                 f"getent passwd {self._me()}; echo; id", self.win)),
        ]


class BackupPage(SectionPage):
    """The trustworthy timeline (WIP-651 flagship): restore points as a
    vertical kit timeline — newest first, each with its date, an honest
    trigger label (before update / after update / scheduled / manual,
    read from what snapper itself recorded) and its one-click Roll back
    — plus a "take a restore point now" primary action, and an honest
    empty state on non-btrfs / no-config systems instead of a blank
    pane. Beneath the restyle nothing moved: Suxyn packages snapper
    (Timeshift stays the optional fallback), the list read and the
    create / restore routes go through nyxus-backup-helper (pkexec),
    byte-for-byte the calls this page always made. Reads happen at
    build only — no polling timers.
    """
    KEY = "backup"

    # The trigger, from what the engine itself recorded: snap-pac writes
    # pre/post pacman pairs, the updater writes pre-update-<stamp>, the
    # timeline timer writes cleanup=timeline, our helper writes the
    # user's own comment (manual-<stamp> from the Settings button).
    @staticmethod
    def _trigger_label(kind: str, desc: str, cleanup: str = "") -> str:
        d = (desc or "").strip().lower()
        if "pre-update" in d or kind == "pre":
            return "before update"
        if kind == "post":
            return "after update"
        if cleanup.strip().lower() == "timeline" or d == "timeline":
            return "scheduled"
        if d.startswith("manual"):
            return "manual"
        return (desc or "").strip() or "manual"

    def build(self) -> None:
        has_snapper = have("snapper")
        has_timeshift = have("timeshift")
        _, root_fs, _ = sh(["findmnt", "-no", "FSTYPE", "/"], timeout=3)
        root_fs = (root_fs or "").strip()

        if not has_snapper and not has_timeshift:
            # The honest empty state — a fact, not a blank pane
            # (nyxus_appkit.empty_state's voice; WIP-327's lesson).
            grp = _KIT.KitGroup(
                title="Restore points",
                note="Suxyn ships snapper for Btrfs restore points.")
            self.add_group(grp)
            if root_fs != "btrfs":
                grp.add(empty_row(
                    "Restore points need the btrfs install — this "
                    "system doesn't have them.",
                    f"the root filesystem is {root_fs or 'unknown'}; "
                    "snapshots and one-click rollback come with the "
                    "btrfs layout Suxyn installs by default"))
            else:
                grp.add(empty_row(
                    "No snapshot engine installed yet.",
                    "The filesystem is ready — install snapper to turn "
                    "restore points on."))
                grp.add(action_row(
                    "Install snapper",
                    "Installs snapper (asks for your password)",
                    "Install",
                    lambda: install_packages(self.win, "snapper", "snapper")))
            self.add_pill(status_pill("missing", "danger"))
            return

        # ── WIP-730 · the precise tool, ABOVE the restore points ─────────
        # A person who came here to roll back has usually only broken one
        # thing, and a rollback would also throw away everything they did
        # afterwards. So the narrow tool is offered first and the timeline
        # second; the flow itself lives once, in the system pages module
        # beside the Updates page that is its other home.
        _undo = _undo_flow()
        if _undo is not None:
            _undo.undo_group(
                self,
                note="Reverts one update's files and nothing else. A "
                     "restore point below undoes EVERYTHING since it — "
                     "this undoes only the update.")

        engine = "snapper" if has_snapper else "timeshift"
        snaps = _KIT.KitGroup(
            title="Restore points",
            note=f"Snapshots via {engine} — the system as it was, "
                        "one click back")
        self.add_group(snaps)

        helper = "/usr/local/libexec/nyxus-backup-helper"
        if Path(helper).exists() and have("pkexec"):
            rc, out, err = sh(["pkexec", helper, "list"], timeout=20)
        elif has_snapper:
            rc, out, err = sh(["snapper", "list"], timeout=12)
        else:
            rc, out, err = sh(["pkexec", "timeshift", "--list"], timeout=12)

        count = 0
        read_ok = (rc == 0)
        # (id, date, trigger, desc) — snapper's list order is oldest
        # first; the timeline below reverses it.
        snap_rows: list[tuple[str, str, str, str]] = []
        if not read_ok:
            if root_fs != "btrfs":
                snaps.add(empty_row(
                    "Restore points need the btrfs install — this "
                    "system doesn't have them.",
                    f"the root filesystem is {root_fs or 'unknown'} · "
                    "list read: "
                    + (err or "pkexec denied or helper failed").strip()[:90]))
            else:
                snaps.add(empty_row(
                    "Could not read snapshot list",
                    (err or "pkexec denied or helper failed").strip()
                    + " — open the full Backup app to retry"))
        else:
            latest = "—"
            for line in (out or "").splitlines():
                line_s = line.strip()
                # snapper table: " 42 | single | ..."
                m_sp = re.match(r"^(\d+)\s*\|", line_s)
                # timeshift: "1  >  2026-05-13_07-30-01  D  ..."
                m_ts = re.match(r"^(\d+)\s*[>\s]\s*(\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2})\s+([A-Z])", line_s)
                if m_sp:
                    sid = m_sp.group(1)
                    parts = [p.strip() for p in line_s.split("|")]
                    kind = parts[1] if len(parts) > 1 else ""
                    when = parts[3] if len(parts) > 3 else ""
                    cleanup = parts[5] if len(parts) > 5 else ""
                    desc = parts[6] if len(parts) > 6 else ""
                    snap_rows.append((
                        sid, when or f"#{sid}",
                        self._trigger_label(kind, desc, cleanup), desc))
                    count += 1
                    latest = (desc or when or f"#{sid}").strip() or f"#{sid}"
                elif m_ts:
                    name = m_ts.group(2)
                    tag = m_ts.group(3)
                    # timeshift tags: O = on-demand; B/H/D/W/M = the
                    # scheduled ladder.
                    trig = "manual" if tag == "O" else "scheduled"
                    snap_rows.append(
                        (name, name.replace("_", " "), trig, ""))
                    count += 1
                    latest = name.replace("_", " ")
            snaps.add(kv_row("Engine", engine))
            snaps.add(kv_row("Total snapshots", str(count)))
            snaps.add(kv_row("Most recent", latest))
            if count == 0:
                snaps.add(empty_row(
                    "No restore points yet.",
                    "The first one is taken automatically before the "
                    "next update — or take one now."))

        # The one primary action, on the same privileged route as ever.
        snaps.add(action_row(
            "Take a restore point now",
            "Snapshot via the privileged helper (asks for password)",
            "Take now",
            lambda: self._create_now(),
            css="nyx-pill-ok"))

        if snap_rows:
            scrub = _KIT.KitGroup(
                title="Timeline",
                note="Newest first · Rollback undoes a bad update. "
                            "Confirm twice — this reboots into the "
                            "chosen snapshot.")
            self.add_group(scrub)
            VISIBLE = 12
            newest_first = list(reversed(snap_rows))
            for n, (sid, when, trig, desc) in enumerate(
                    newest_first[:VISIBLE], start=1):
                sub = f"id {sid}" + (f" · {desc}"
                                     if desc and desc != trig else "")
                row = Adw.ActionRow(title=f"{when} · {trig}", subtitle=sub)
                row.add_prefix(_KIT.NumberChip(n))
                btn = Gtk.Button(label="Roll back")
                btn.add_css_class("destructive-action")
                btn.connect(
                    "clicked",
                    lambda _b, i=sid: self._confirm_rollback(i))
                row.add_suffix(btn)
                row.set_activatable(False)
                scrub.add(row)
            if len(snap_rows) > VISIBLE:
                scrub.add(kv_row(
                    "And more…",
                    f"{len(snap_rows) - VISIBLE} older — open Backup app"))

        tools = _KIT.KitGroup(title="Tools")
        self.add_group(tools)
        tools.add(action_row(
            "Open NYXUS Backup",
            "Create a restore point before risky changes",
            "Open",
            lambda: fire_and_forget("nyxus-backup"),
            css="nyx-pill-ok"))
        tools.add(action_row(
            "Updates",
            "Check for packages, then come back here if something breaks",
            "Open",
            lambda: self._jump_to("updates")))

        self.add_pill(status_pill(
            f"{count} snapshot{'s' if count != 1 else ''}" if read_ok else "unread",
            "ok" if read_ok and count > 0 else ("warn" if read_ok else "danger")))

    # `_jump_to` lives on the SectionPage chassis in nyxus_settings.py —
    # this page inherits it, and the "Updates" row above resolves by plain
    # inheritance. The local mirror that used to sit here was BM's fix for
    # WIP-655 landing in parallel with BO's chassis hoist; once both were on
    # main it was a shadowing duplicate byte-for-byte identical to the one it
    # shadowed, and BO deliberately left the removal to the supervisor rather
    # than reach into a live lane. Folded 2026-08-15 (BU) — one copy, and
    # `audit.sh` item 12 asserts the chassis one is inside `class SectionPage`
    # so it cannot silently go missing again.

    def _create_now(self) -> None:
        helper = "/usr/local/libexec/nyxus-backup-helper"
        comment = f"manual-{datetime.now().strftime('%Y%m%d-%H%M%S')}"
        if Path(helper).exists():
            cmd = f"{helper} create {shlex.quote(comment)}"
        elif have("snapper"):
            cmd = f"snapper create -d {shlex.quote(comment)}"
        else:
            cmd = (f"timeshift --create --comments {shlex.quote(comment)} "
                   f"--tags D")
        show_output("Create snapshot", cmd, self.win,
                    subtitle="Asks for administrator approval",
                    privileged=True, timeout=120)

    def _confirm_rollback(self, snap_id: str) -> None:
        dlg = Adw.MessageDialog(
            transient_for=self.win,
            heading="Roll back to this snapshot?",
            body=f"This restores snapshot {snap_id} and typically requires "
                 "a reboot. Unsaved work will be lost.")
        dlg.add_response("cancel", "Cancel")
        dlg.add_response("ok", "Roll back")
        dlg.set_response_appearance("ok", Adw.ResponseAppearance.DESTRUCTIVE)
        dlg.connect("response", lambda d, r: self._do_rollback(snap_id) if r == "ok" else None)
        dlg.present()

    def _do_rollback(self, snap_id: str) -> None:
        helper = "/usr/local/libexec/nyxus-backup-helper"
        if Path(helper).exists():
            cmd = f"{helper} restore {shlex.quote(snap_id)}"
        elif have("snapper") and snap_id.isdigit():
            cmd = f"snapper rollback {shlex.quote(snap_id)}"
        else:
            cmd = (f"timeshift --restore --snapshot {shlex.quote(snap_id)} "
                   f"--skip-grub --yes")
        show_output("Roll back snapshot", cmd, self.win,
                    subtitle="Asks for admin approval; a reboot may be needed",
                    privileged=True, timeout=300)


# ──────────────────────────────────────────────────────────────────────
# SYNC — NYXUS Account opt-in sync (wallpaper / theme / settings)
# ──────────────────────────────────────────────────────────────────────
class SyncPage(SectionPage):
    """Front-end for nyxus_account: configure endpoint + token, view
    last sync timestamp, trigger push/pull. All sync is user-initiated;
    auto-pull at login is intentionally disabled (data-loss risk).
    """
    KEY = "sync"
    CFG = Path.home() / ".config" / "nyxus" / "account.json"

    def build(self) -> None:
        cfg = {}
        cfg_err = None
        if self.CFG.exists():
            try:
                cfg = json.loads(self.CFG.read_text())
            except Exception as e:
                cfg_err = str(e)
                log.warning("account.json read: %s", e)

        # Connection — key is `url` (matches nyxus_account.py CLI/UI)
        conn = _KIT.KitGroup(
            title="Connection",
            note="Sync server endpoint &amp; access token (chmod 600)")
        self.add_group(conn)
        if cfg_err:
            conn.add(empty_row("Could not read account.json", cfg_err))
        url = cfg.get("url", "")
        conn.add(kv_row("Endpoint URL", url or "(not set)"))
        token = cfg.get("token", "")
        conn.add(kv_row("Token",
                        "•" * 12 if token else "(not set)"))
        conn.add(kv_row("Last sync",
                        cfg.get("last_sync", "never")))

        # Operations
        ops = _KIT.KitGroup(
            title="Operations",
            note="All sync is user-initiated — automatic pulls are "
                        "disabled to prevent overwriting local prefs")
        self.add_group(ops)
        ops.add(action_row(
            "Open NYXUS Account",
            "Configure endpoint + token, push/pull from the full UI",
            "Open",
            lambda: fire_and_forget("nyxus-account"),
            css="nyx-pill-ok"))
        ops.add(action_row(
            "Push now",
            "Bundle wallpaper + theme + settings and upload",
            "Push",
            lambda: fire_and_forget("nyxus-account --push")))
        ops.add(action_row(
            "Pull now",
            "Download remote bundle and apply locally",
            "Pull",
            lambda: fire_and_forget("nyxus-account --pull")))
        ops.add(action_row(
            "Reload status",
            "Re-read ~/.config/nyxus/account.json",
            "Reload",
            self.rebuild))
        ops.add(action_row(
            "Edit account.json",
            str(self.CFG),
            "Edit",
            lambda: show_editor(str(self.CFG), self.win,
                                title="account.json")))

        # Scope
        scope = _KIT.KitGroup(
            title="Sync scope",
            note="What gets included in the bundle (allow-list, "
                        "locked for safety)")
        self.add_group(scope)
        for item in (
            "Accent colour (~/.config/nyxus/accent.conf)",
            "Sound prefs (~/.config/nyxus/sound.conf)",
            "Desktop layout (~/.config/nyxus/desktop.conf)",
            "GTK 3 settings (~/.config/gtk-3.0/settings.ini)",
            "GTK 4 settings (~/.config/gtk-4.0/settings.ini)",
            "Active wallpaper symlink",
        ):
            scope.add(kv_row(item, "included"))

        self.add_pill(status_pill(
            "configured" if url else "not set up",
            "ok" if url else "warn"))


# ──────────────────────────────────────────────────────────────────────
# DROP — KDE Connect rebranded as NYXUS Drop (file & text share)
# ──────────────────────────────────────────────────────────────────────
class DropPage(SectionPage):
    """Surfaces KDE Connect device list, daemon status, and launches the
    full nyxus_drop UI for sending files / text to nearby devices.
    """
    KEY = "drop"

    def build(self) -> None:
        if not have("kdeconnect-cli"):
            grp = _KIT.KitGroup(
                title="KDE Connect not installed",
                note="NYXUS Drop is built on KDE Connect. Install it "
                            "below to share files and text with nearby "
                            "devices.")
            self.add_group(grp)
            grp.add(action_row(
                "Install KDE Connect",
                "Installs KDE Connect (asks for your password)",
                "Install",
                lambda: install_packages(self.win, "KDE Connect",
                                         "kdeconnect")))
            self.add_pill(status_pill("missing", "danger"))
            return

        # Daemon status
        status = _KIT.KitGroup(
            title="Daemon",
            note="kdeconnectd handles discovery and pairing")
        self.add_group(status)
        rc, out, _ = sh(["pgrep", "-x", "kdeconnectd"], timeout=2)
        running = (rc == 0 and out.strip())
        status.add(kv_row("kdeconnectd",
                          "running" if running else "stopped"))
        if not running:
            status.add(action_row(
                "Start kdeconnectd",
                "systemctl --user start kdeconnectd",
                "Start",
                lambda: sh_async(
                    ["systemctl", "--user", "start", "kdeconnectd"],
                    lambda r: (self.toast(
                        "started" if r[0] == 0 else "start failed"),
                               self.rebuild()),
                    timeout=6),
                css="nyx-pill-ok"))
        else:
            status.add(action_row(
                "Stop kdeconnectd",
                "systemctl --user stop kdeconnectd",
                "Stop",
                lambda: sh_async(
                    ["systemctl", "--user", "stop", "kdeconnectd"],
                    lambda r: (self.toast(
                        "stopped" if r[0] == 0 else "stop failed"),
                               self.rebuild()),
                    timeout=6),
                css="nyx-pill-warn"))
        status.add(action_row(
            "List available (unpaired) devices",
            "kdeconnect-cli --list-available",
            "Show",
            lambda: show_output(
                "Available devices",
                "kdeconnect-cli --list-available; echo; "
                "echo 'Pair with: kdeconnect-cli -d <id> --pair'",
                self.win)))

        # Devices
        dev_grp = _KIT.KitGroup(
            title="Devices",
            note="Paired and reachable devices on this network")
        self.add_group(dev_grp)
        rc, out, _ = sh(["kdeconnect-cli", "--list-devices"], timeout=4)
        devices = []
        if rc == 0 and out:
            for line in out.splitlines():
                line = line.strip()
                if line.startswith("- "):
                    devices.append(line[2:])
        if devices:
            for d in devices:
                dev_grp.add(kv_row(d, ""))
        else:
            dev_grp.add(empty_row(
                "No devices found",
                "Install KDE Connect on your phone and pair it"))

        # Tools
        tools = _KIT.KitGroup(
            title="Tools",
            note="Send files &amp; text · keybind Super + Ctrl + D")
        self.add_group(tools)
        tools.add(action_row(
            "Open NYXUS Drop",
            "Send files &amp; text to paired devices from the full UI",
            "Open",
            lambda: fire_and_forget("nyxus-drop"),
            css="nyx-pill-ok"))
        tools.add(action_row(
            "Refresh devices",
            "Re-poll kdeconnect-cli --refresh",
            "Refresh",
            lambda: sh_async(
                ["kdeconnect-cli", "--refresh"],
                lambda r: self.toast(
                    "refreshed" if r[0] == 0 else "refresh failed"),
                timeout=4)))

        self.add_pill(status_pill(
            f"{len(devices)} dev" if devices else "0 dev",
            "ok" if devices else "warn"))


class LanguagePage(SectionPage):
    STANDARD_KEYBIND_TOKENS = []
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("Edit /etc/locale.conf",
         "System-wide locale — saving asks for an admin password",
         "Edit",
         lambda: show_editor("/etc/locale.conf", None, title="locale.conf")),
        ("Regenerate locales",
         "Rebuilds enabled locales — asks for your password once",
         "Run",
         lambda: show_output("Regenerate locales", ["locale-gen"], None,
                             privileged=True, timeout=300)),
        ("Show available locales",
         "Every locale installed on this system",
         "Show",
         lambda: show_output("Available locales", "locale -a", None)),
    ]
    KEY = "language"

    # Friendly labels for the short codes the gettext shim reports.
    _LANG_LABELS = {
        "en": "English",
        "es": "Español (Spanish)",
        "fr": "Français (French)",
        "de": "Deutsch (German)",
        "it": "Italiano (Italian)",
        "pt": "Português (Portuguese)",
        "ja": "日本語 (Japanese)",
        "zh": "中文 (Chinese)",
        "ru": "Русский (Russian)",
        "ar": "العربية (Arabic)",
    }

    def build(self) -> None:
        # Lazy import — keep the shim optional so settings still loads
        # if someone deletes the locale tree.
        try:
            import nyxus_i18n as i18n  # noqa: WPS433 (runtime import OK)
        except Exception as e:  # pylint: disable=broad-except
            grp = _KIT.KitGroup(title="i18n shim missing")
            grp.add(empty_row("i18n shim missing",
                              f"nyxus_i18n.py failed to import: {e}"))
            self.add_group(grp)
            self.add_pill(status_pill("i18n", "warn"))
            return

        cur_lang = i18n.current_language()
        # Live selection — read by the system-apply button at click
        # time, not at build time, so the user's freshly-picked combo
        # value is always what gets written to /etc/locale.conf.
        self._selected_lang = cur_lang
        self._i18n = i18n

        # ── Status group ───────────────────────────────────────
        st = _KIT.KitGroup(
            title="Current",
            note="Reads from $NYXUS_LANG → user override → "
                        "$LANGUAGE → $LANG → fallback 'en'.")
        self.add_group(st)
        st.add(kv_row("Active language",
                      self._LANG_LABELS.get(cur_lang, cur_lang)))

        # System-wide LANG (read-only display, edit via pkexec below)
        sys_lang = self._read_system_lang()
        st.add(kv_row("System language",
                      sys_lang or "(not set yet)"))

        # ── Picker ─────────────────────────────────────────────
        pick = _KIT.KitGroup(
            title="Display language",
            note="Applied at next sign-in. Sign out &amp; back in "
                        "to see translated UI everywhere.")
        self.add_group(pick)

        codes = i18n.available_locales()
        if cur_lang not in codes:
            codes = sorted(set(codes) | {cur_lang})
        labels = [self._LANG_LABELS.get(c, c) for c in codes]

        combo_row = Adw.ComboRow(
            title="Language",
            subtitle="Persisted to ~/.config/nyxus/locale.conf")
        sl = Gtk.StringList()
        for lbl in labels:
            sl.append(lbl)
        combo_row.set_model(sl)
        try:
            combo_row.set_selected(codes.index(cur_lang))
        except ValueError:
            combo_row.set_selected(0)
        # Re-entrancy guard so the initial set_selected above doesn't
        # immediately rewrite the user conf with the same value.
        combo_row._nyxus_armed = False  # type: ignore[attr-defined]

        def _on_selected(row, _pspec, codes=codes):
            if not getattr(row, "_nyxus_armed", False):
                row._nyxus_armed = True  # type: ignore[attr-defined]
                return
            idx = row.get_selected()
            if idx < 0 or idx >= len(codes):
                return
            new_code = codes[idx]
            try:
                i18n.write_user_locale(new_code)
                self._selected_lang = new_code
                self.toast(
                    f"language → {new_code} · sign out to apply")
            except Exception as e:  # pylint: disable=broad-except
                log.exception("write user locale: %s", e)
                self.toast(f"failed to save language: {e}")
        combo_row.connect("notify::selected", _on_selected)
        # Mark armed AFTER connecting so the very first signal (which
        # GTK fires when the model is bound) is ignored.
        GLib.idle_add(
            lambda r=combo_row: (setattr(r, "_nyxus_armed", True), False)[1])
        pick.add(combo_row)

        # ── System-wide apply ──────────────────────────────────
        sysg = _KIT.KitGroup(
            title="System-wide (login screen + non-NYXUS apps)",
            note="Writes /etc/locale.conf via pkexec. Affects "
                        "every user on this machine — admin password "
                        "required.")
        self.add_group(sysg)
        sysg.add(action_row(
            "Apply current pick to /etc/locale.conf",
            "LANG=<lang>.UTF-8 (one line)",
            "Apply",
            # Read self._selected_lang at CLICK time, not build time,
            # so the user's freshly-picked combo value is what's
            # written. (Capturing cur_lang in the closure would write
            # the page-load value forever.)
            lambda: self._apply_system_lang(self._selected_lang)))

        # ── Typing in other scripts (WIP-118) ──────────────────
        # The build shipped noto-fonts-cjk for a long time, so Chinese,
        # Japanese and Korean RENDERED perfectly — and there was no input
        # method at all, so none of it could be TYPED. That asymmetry is
        # worse than shipping neither: the system looks like it supports
        # those languages right up until someone tries to write in one.
        #
        # This group is here rather than under Keyboard because a person
        # looking for "how do I type Japanese" opens Language, not Keyboard.
        # It belongs next to the display-language picker for the same reason
        # the clock format belongs next to the clock.
        #
        # Presence is REPORTED, not assumed. The Accessibility page is the
        # reason: it offered to launch `magnus` and `wvkbd` for months, and
        # neither was packaged or packageable, so both rows were permanent
        # "not installed" text. A button that does nothing is worse than a
        # row that says why — that page now says why (GAP-950, 2026-08-15).
        ime = _KIT.KitGroup(
            title="Input method",
            note="Type in Chinese, Japanese, Korean and other "
                        "scripts. Switch with Ctrl+Space once an input "
                        "method is added.")
        self.add_group(ime)

        _ime_bin = shutil.which("fcitx5")
        _ime_cfg = shutil.which("fcitx5-configtool")
        ime.add(kv_row(
            "Input method daemon",
            "fcitx5 — running" if _ime_running()
            else ("fcitx5 — installed, starts at sign-in" if _ime_bin
                  else "not installed")))
        if _ime_cfg:
            ime.add(action_row(
                "Add or remove input methods",
                "Opens the fcitx5 configuration tool",
                "Configure",
                lambda: fire_and_forget("fcitx5-configtool")))
        else:
            ime.add(kv_row(
                "Add or remove input methods",
                "fcitx5-configtool is not installed"))

        # ── Translator tools ───────────────────────────────────
        tools = _KIT.KitGroup(
            title="Translator tools",
            note="Re-extract template strings or compile .po → "
                        ".mo after editing translations.")
        self.add_group(tools)
        # `ldir` was referenced here and never defined anywhere in this file —
        # a NameError on every visit to this page, hidden by a caller's bare
        # except, so the Translator tools simply never appeared. Found by
        # gate 13uk on 2026-08-11. The surviving branch is what the code
        # already meant: locale/ ships beside this app in /opt/nyxus.
        scripts_dir = Path(__file__).resolve().parent
        ex = scripts_dir / "locale" / "extract.sh"
        co = scripts_dir / "locale" / "compile.sh"
        tools.add(action_row(
            "Extract strings → nyxus.pot",
            str(ex),
            "Run",
            lambda p=ex: open_terminal(f"bash {p}", self.win)))
        tools.add(action_row(
            "Compile *.po → *.mo",
            str(co),
            "Run",
            lambda p=co: open_terminal(f"bash {p}", self.win)))

        self.add_pill(status_pill("i18n", "ok"))

    def _read_system_lang(self) -> str:
        try:
            for ln in Path("/etc/locale.conf") \
                    .read_text(encoding="utf-8").splitlines():
                ln = ln.strip()
                if ln.startswith("LANG="):
                    return ln.split("=", 1)[1].strip().strip('"')
        except Exception:  # pylint: disable=broad-except
            pass
        return ""

    def _apply_system_lang(self, code: str) -> None:
        # Whitelist the code: lowercase letters, optional underscore +
        # uppercase letters. Refuses anything that could shell-escape.
        import re as _re
        short = (code or "en").split("_")[0].lower()
        if not _re.fullmatch(r"[a-z]{2,3}", short):
            self.toast(f"refusing odd lang code: {short[:8]!r}")
            return
        lang = f"{short}_{short.upper()}.UTF-8" if short != "en" \
            else "en_US.UTF-8"
        body = f"LANG={lang}\n"
        cmd = ["pkexec", "sh", "-c",
               f"printf %s {shlex.quote(body)} > /etc/locale.conf"]

        def done(r):
            if r[0] == 0:
                self.toast(f"system locale → {lang} · reboot to apply")
            else:
                msg = (r[2] or "")[:120] or "admin denied"
                self.toast(f"failed: {msg}")
        sh_async(cmd, done, timeout=10)



class DockPage(SectionPage):
    """The taskbar is drawn by the Quickshell shell, not by a dock daemon.

    ⚠ THIS PAGE NO LONGER CONFIGURES ANYTHING, AND SAYING SO IS THE POINT.

    It used to edit `~/.config/nyxus/dock.toml` and call `nyxus-dock
    reload`. Both ends of that are gone: `WIP-367` removed the five orphan
    daemons on 2026-08-12, `nyxus_dockd.py` and `nyxus-dock` with them,
    after it was proved they had never resolved at `/opt/nyxus` on any ISO.
    The shipped `dock.toml` said as much in its own header — "the daemon
    that reads this file is NOT started ... the bar is the Quickshell
    Horizon, not a dock" — and kept itself alive on the reasoning that
    Settings ▸ Dock still edited it. With the writer gone the file has
    neither a reader nor a writer, so it goes too.

    Two things this page did that were worse than useless:

      · its autostart switch wrote an entry running
        `python3 /opt/nyxus/nyxus_dockd.py`, a path no ISO has ever had —
        a switch a user could flip that pointed at nothing;
      · it wrote a `[dock]` table while the shipped file used `[general]`,
        so the two never agreed on the schema either.

    THE PAGE IS KEPT, EMPTY OF CONTROLS, ON PURPOSE. Four shell surfaces
    deep-link to this section — `Bar.qml` offers it twice as "Shelf
    settings…", `SettingsCatalog.qml` lists it as "Taskbar", and
    `SetPagePending.qml` names it — and those are DATA. Deleting the
    section key would leave four menu entries pointing at nothing, which
    gate `13pr5` exists to prevent and which, before `WIP-388`, killed the
    whole app rather than falling back to Home.

    So: the entry still opens, and it tells the truth about where taskbar
    settings actually live. Replacing it with real Quickshell-backed
    controls is shell work and is filed, not done here.
    """

    KEY = "dock"
    # No binds belong to a daemon that no longer exists. [] renders the
    # honest "no feature-specific keybinds" row rather than eight unrelated
    # ones.
    STANDARD_KEYBIND_TOKENS: Optional[List[str]] = []
    # Nothing is stored for this page any more, which is exactly what the
    # Reset group is designed to say when a page owns no state.
    STANDARD_RESET_NS: List[str] = []

    def build(self) -> None:
        grp = _KIT.KitGroup(
            title="The taskbar is part of the shell",
            note="NYXUS draws its taskbar in the Quickshell desktop "
                        "shell, not in a separate dock program. There is "
                        "nothing on this page to configure yet.")
        grp.add(empty_row(
            "Configured by the shell",
            "Right-click the taskbar itself for its menu"))
        self.add_group(grp)

        hist = _KIT.KitGroup(
            title="What changed",
            note="Recorded here because this page used to have "
                        "controls, and a page that quietly empties out reads "
                        "as broken rather than finished.")
        hist.add(kv_row(
            "Dock daemon",
            "removed 2026-08-12",
            "nyxus-dockd shipped and started at every login but was never "
            "installed where its unit looked for it, so it could not run "
            "on any ISO (WIP-367)"))
        hist.add(kv_row(
            "This page's settings file",
            "removed with it",
            "~/.config/nyxus/dock.toml had no reader once the daemon went, "
            "and this page was its only writer"))
        self.add_group(hist)
        self.add_pill(status_pill("shell", "ok"))

class WallpaperStudioPage(SectionPage):
    """Browse, preview, and apply NYXUS wallpapers (system + user packs)."""
    KEY = "wallpaper"
    STANDARD_KEYBIND_TOKENS = ["set-wallpaper", "wallpaper_studio"]
    STANDARD_RESET_NS = ["wallpaper"]

    SYS_DIR = Path("/usr/share/backgrounds/nyxus")
    USR_DIR = Path.home() / ".local" / "share" / "backgrounds" / "nyxus"
    CONF = Path.home() / ".config" / "nyxus" / "wallpaper.conf"

    def _list_walls(self) -> list[Path]:
        out: list[Path] = []
        sys_slugs = _selectable_wallpaper_slugs()  # WIP-566
        for d in (self.SYS_DIR, self.USR_DIR):
            if not d.exists(): continue
            try:
                for p in sorted(d.iterdir()):
                    if p.suffix.lower() not in (".jpg", ".jpeg", ".png", ".webp"):
                        continue
                    if d is self.SYS_DIR and sys_slugs is not None \
                            and p.stem not in sys_slugs:
                        continue
                    out.append(p)
            except Exception as e:
                log.warning("walls list %s: %s", d, e)
        return out

    def _current(self) -> str:
        if not self.CONF.exists(): return ""
        try:
            for ln in self.CONF.read_text().splitlines():
                if ln.startswith("WALLPAPER="):
                    return ln.split("=", 1)[1].strip().strip('"')
        except Exception:
            pass
        return ""

    def _manifest_names(self) -> dict:
        """slug → display name from the shipped manifest.tsv (gate 13c
        holds file↔manifest 1:1). A missing or unreadable manifest
        degrades to the humanised-stem fallback at the call site —
        never an empty gallery."""
        out: dict = {}
        try:
            for ln in (self.SYS_DIR / "manifest.tsv").read_text(
                    encoding="utf-8").splitlines():
                ln = ln.strip()
                if not ln or ln.startswith("#"):
                    continue
                slug, _, disp = ln.partition("\t")
                if slug.strip() and disp.strip():
                    out[slug.strip()] = disp.strip()
        except Exception as e:
            log.warning("wall manifest read: %s", e)
        return out

    def build(self) -> None:
        # General
        gen = _KIT.KitGroup(
            title="General",
            note="Active wallpaper and search paths")
        self.add_group(gen)
        cur = self._current() or "(none)"
        gen.add(kv_row("Active wallpaper", cur))
        gen.add(kv_row("System pack",
                       str(self.SYS_DIR) if self.SYS_DIR.exists() else "(missing)"))
        gen.add(kv_row("User pack",
                       str(self.USR_DIR) if self.USR_DIR.exists() else "(none)"))

        # ── Desktop ground (WIP-555) ────────────────────────────────────
        # shell/shell.qml's `voyageSky` (Starlight Voyage, the 3D shader
        # sky) stays the owner's own call and is untouched by this switch —
        # see shell.qml's own comment. What was actually missing is REACH:
        # a sky is a Bottom-layer surface and the wallpaper is one layer
        # further down on Background, so with a sky selected, every wall
        # below could be "applied" and nothing on screen ever changed. This
        # is the live, reversible way off whichever sky — `save_prefs()` IS
        # the apply, `shell/Prefs.qml` watches this same settings.json, same
        # contract as the Starlight-2D/living-paint switches lower on this
        # page.
        ground = _KIT.KitGroup(
            title="Desktop ground",
            note="What the Bottom layer shows — the live shader "
                        "sky, or the wallpaper below")
        self.add_group(ground)
        sky_row = Adw.SwitchRow(
            title="Live shader sky",
            subtitle="Off shows the wallpaper applied below instead")
        sky_row.set_active(
            load_prefs().get("sky_mode", "headliner") != "wallpaper")
        sky_row.connect("notify::active", self._on_sky_mode)
        ground.add(sky_row)

        # ── The gallery (WIP-650, owner-ruled) ──────────────────────────
        # The named-card layout he approved on the review pages — numbered
        # cards in a grid, bold display name from manifest.tsv, a one-line
        # note, the slug in small mono over the plum-rim footer, the kit
        # ring on the current wall. The listing is _list_walls() verbatim:
        # the rotation-filtered scan (WIP-566 / gate 13wp), never a
        # hardcoded set — the curated rotation is what appears here, and
        # clicking a card is the same _apply() save path as before.
        walls = self._list_walls()
        names = self._manifest_names()
        cur_wall = self._current()
        cur_stem = Path(cur_wall).stem if cur_wall else ""
        pick = _KIT.KitGroup(
            title="Wallpapers",
            note=f"{len(walls)} wallpapers — click a card to apply it")
        self.add_group(pick)
        if not walls:
            pick.add(empty_row("No wallpapers found",
                               "Drop images into ~/.local/share/backgrounds/nyxus/"))
        else:
            grid = _KIT.CardGrid(max_per_line=4, min_per_line=2)
            self._wall_grid = grid
            for i, p in enumerate(walls[:30], start=1):
                pic = Gtk.Picture.new_for_filename(str(p))
                pic.set_content_fit(Gtk.ContentFit.COVER)
                pic.set_size_request(180, 110)
                card = _KIT.NamedCard(
                    names.get(p.stem,
                              p.stem.replace("-", " ")
                              .replace("_", " ").title()),
                    note=("Your image" if p.parent == self.USR_DIR
                          else "System pack"),
                    slug=p.stem, value=str(p), preview=pic, number=i)
                card.set_selected(bool(cur_stem) and p.stem == cur_stem)
                grid.add_card(card,
                              lambda _b, pp=p: self._on_card(pp))
            pick.add(_KIT.grid_row(grid))

        # Behavior
        beh = _KIT.KitGroup(
            title="Behavior",
            note="Per-workspace wallpaper, slideshow")
        self.add_group(beh)
        prefs = load_prefs().get("wallpaper", {})
        sw_per = Adw.SwitchRow(
            title="Per-workspace wallpaper",
            subtitle="Use nyxus-workspace-wallpaperd to switch on workspace change")
        sw_per.set_active(bool(prefs.get("per_workspace", False)))
        sw_per.connect("notify::active",
                       lambda s, _p: self._set_pref("per_workspace",
                                                    s.get_active()))
        beh.add(sw_per)
        sw_ss = Adw.SwitchRow(
            title="Slideshow",
            subtitle="Rotate wallpaper on a timer (uses User pack)")
        sw_ss.set_active(bool(prefs.get("slideshow", False)))
        sw_ss.connect("notify::active",
                      lambda s, _p: self._set_pref("slideshow",
                                                   s.get_active()))
        beh.add(sw_ss)
        # Slideshow interval
        iv_row = Adw.ActionRow(
            title="Slideshow interval",
            subtitle=f"current: {int(prefs.get('slideshow_min', 30))} min")
        iv = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 1, 240, 1)
        iv.set_value(int(prefs.get("slideshow_min", 30)))
        iv.set_size_request(220, -1); iv.set_draw_value(True)
        debounced(iv, lambda v: self._set_pref("slideshow_min", int(v)))
        iv_row.add_suffix(iv)
        beh.add(iv_row)

        # Tools
        tools = _KIT.KitGroup(title="Tools")
        self.add_group(tools)
        if Path("/opt/nyxus/nyxus_wallpaper_studio.py").exists():
            tools.add(action_row(
                "Open full Wallpaper Studio",
                "Grid view with previews and import",
                "Open",
                lambda: fire_and_forget(
                    "python3 /opt/nyxus/nyxus_wallpaper_studio.py")))
        tools.add(action_row(
            "Open user wallpapers folder",
            "Add your own — drop images here",
            "Open",
            lambda: (self.USR_DIR.mkdir(parents=True, exist_ok=True),
                     fire_and_forget(f"xdg-open {self.USR_DIR}"))[1]))

        self.add_pill(status_pill(
            f"{len(walls)} found", "ok" if walls else "warn"))

    # Caller-less since the WIP-650 gallery conversion — the per-row Apply
    # button was the old picker's surface. Kept defined for the record,
    # like the anchor kept _accent_chip_class (BE's §5 contract: legacy
    # helpers are not deleted without a row).
    def _apply_btn(self, path: Path) -> Gtk.Button:
        btn = Gtk.Button(label="Apply")
        btn.add_css_class("nyx-pill")
        btn.set_valign(Gtk.Align.CENTER)
        btn.connect("clicked", lambda _b: self._apply(path))
        return btn

    def _on_card(self, path: Path) -> None:
        """Card click: the original _apply() save path, then the kit ring
        follows the choice — the card ring is the one selection language."""
        self._apply(path)
        grid = getattr(self, "_wall_grid", None)
        if grid is not None:
            grid.select_value(str(path))

    def _apply(self, path: Path) -> None:
        if not have("nyxus-set-wallpaper"):
            self.toast("nyxus-set-wallpaper missing"); return
        # WIP-555 — clicking Apply is the owner asking to SEE this wallpaper,
        # so it is also the moment reach actually has to happen: hand the
        # Bottom layer back from whichever sky is on. Top-level key, not
        # nested under "wallpaper" — shell/Prefs.qml reads flat top-level
        # settings.json keys, same as swirl_enabled/starlight_enabled above.
        top = load_prefs()
        top["sky_mode"] = "wallpaper"
        save_prefs(top)
        sh_async(["nyxus-set-wallpaper", str(path)],
                 lambda r: self.toast(
                     f"applied: {path.stem}" if r[0] == 0
                     else "apply failed"),
                 timeout=6)

    def _on_sky_mode(self, row: Adw.SwitchRow, _ps) -> None:
        top = load_prefs()
        top["sky_mode"] = "headliner" if row.get_active() else "wallpaper"
        save_prefs(top)
        self.toast("live shader sky" if row.get_active()
                   else "showing wallpaper")

    def _set_pref(self, k: str, v) -> None:
        cur = load_prefs()
        cur.setdefault("wallpaper", {})[k] = v
        save_prefs(cur)
        self.toast(f"wallpaper.{k} → {v}")

    def standard_advanced_rows(self):
        return [
            ("Edit wallpaper.conf",
             str(self.CONF),
             "Open",
             lambda: fire_and_forget(f"xdg-open {self.CONF}")),
            ("Reload swaybg",
             "Restart the swaybg autostart helper",
             "Reload",
             lambda: sh_async(
                 ["bash", "-lc",
                  "pkill swaybg; nyxus-wallpaper-autostart &"],
                 lambda r: self.toast("reloaded"), timeout=3)),
        ]


class ThemePacksPage(SectionPage):
    """GALAXY (prism) — the only selectable pack. Locked accent.json."""
    KEY = "themepacks"
    STANDARD_KEYBIND_TOKENS = ["apply-accent"]
    STANDARD_RESET_NS = ["themepack"]

    # prism-only — inferno/oceanic/forest/monochrome/dark_mirror removed.
    PACKS = (
        ("prism", "Nyxus Suxyn (ice)",
            "#521e72", "#ae206c",
            "Violet primary + magenta secondary — the locked Nyxus Suxyn look"),
    )
    _LEGACY_PACK_IDS = frozenset({
        "dark_mirror", "inferno", "oceanic", "forest", "monochrome",
    })

    def build(self) -> None:
        prefs = load_prefs().get("themepack", {})
        active = prefs.get("active", "prism")
        if active in self._LEGACY_PACK_IDS or active not in {p[0] for p in self.PACKS}:
            active = "prism"

        gen = _KIT.KitGroup(
            title="General",
            note="Locked Nyxus Suxyn pack — applied via nyxus-apply-accent prism")
        self.add_group(gen)
        gen.add(kv_row("Active pack",
                       next((lbl for k, lbl, *_ in self.PACKS if k == active),
                            active)))

        # Appearance — pack picker (single locked entry), as a kit card
        # grid (WIP-651 §5 pattern 2): the pack is a named, curated,
        # colour-previewed choice — the swatch is the preview, the two hex
        # stops the mono slug, the kit ring the active state. Clicking a
        # card is the same _apply_pack() save path as the old Apply row.
        pick = _KIT.KitGroup(
            title="Appearance",
            note="Re-apply the global Nyxus Suxyn accent + GTK theme + EWW palette")
        self.add_group(pick)
        grid = _KIT.CardGrid(max_per_line=4, min_per_line=2)
        for pid, lbl, primary, secondary, desc in self.PACKS:
            card = _KIT.NamedCard(
                lbl, note=desc, slug=f"{primary} / {secondary}",
                value=pid, preview=_KIT.ColorSwatch(primary, 108, 56))
            card.set_selected(pid == active)
            grid.add_card(card,
                          lambda _b, i=pid, p=primary, s=secondary:
                          self._apply_pack(i, p, s))
        pick.add(_KIT.grid_row(grid))

        # Behavior
        beh = _KIT.KitGroup(
            title="Behavior",
            note="Glow, grain overlay, animation intensity")
        self.add_group(beh)
        sw_glow = Adw.SwitchRow(
            title="Glow effects",
            subtitle="Soft accent glow on focused windows / dock items")
        sw_glow.set_active(bool(prefs.get("glow", True)))
        sw_glow.connect("notify::active",
                        lambda s, _p: self._set("glow", s.get_active()))
        beh.add(sw_glow)
        sw_grain = Adw.SwitchRow(
            title="Film grain overlay",
            subtitle="Subtle texture across the desktop (ice signature)")
        sw_grain.set_active(bool(prefs.get("grain", True)))
        sw_grain.connect("notify::active",
                         lambda s, _p: self._set("grain", s.get_active()))
        beh.add(sw_grain)
        # Animation intensity
        ai_row = Adw.ActionRow(
            title="Animation intensity",
            subtitle=f"current: {prefs.get('anim_intensity', 1.0):.2f}× "
                     f"(0 = none, 2 = exaggerated)")
        ai = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0.0, 2.0, 0.1)
        ai.set_value(float(prefs.get("anim_intensity", 1.0)))
        ai.set_size_request(220, -1); ai.set_draw_value(True)
        debounced(ai,
                  lambda v: self._set("anim_intensity", round(v, 2)))
        ai_row.add_suffix(ai)
        beh.add(ai_row)

        pack_lbl = next((lbl for k, lbl, *_ in self.PACKS if k == active),
                        active)
        self.add_pill(status_pill(pack_lbl, "ok"))

    def _apply_pack(self, pid: str, primary: str, secondary: str) -> None:
        cur = load_prefs()
        cur.setdefault("themepack", {})["active"] = pid
        cur["themepack"]["primary"] = primary
        cur["themepack"]["secondary"] = secondary
        save_prefs(cur)
        if have("nyxus-apply-accent"):
            # apply-accent takes a preset name from accent.json (prism-only).
            sh_async(
                ["nyxus-apply-accent", "prism"],
                lambda r: (self.toast(
                    f"applied {pid}" if r[0] == 0 else "apply failed"),
                           self.rebuild()),
                timeout=8)
        else:
            self.toast("nyxus-apply-accent missing — saved only")
            self.rebuild()

    def _set(self, k: str, v) -> None:
        cur = load_prefs()
        cur.setdefault("themepack", {})[k] = v
        save_prefs(cur)
        self.toast(f"themepack.{k} → {v}")

    def _custom_accent(self) -> None:
        content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        grp = _KIT.KitGroup(
            title="Custom accent",
            note="Feed nyxus-apply-accent two hex colours "
                        "(for example #ae206c)")
        grp.set_margin_top(14)
        grp.set_margin_start(14)
        grp.set_margin_end(14)
        content.append(grp)
        e_pri = Adw.EntryRow(title="Primary hex")
        e_sec = Adw.EntryRow(title="Secondary hex")
        e_pri.set_text("#")
        e_sec.set_text("#")
        grp.add(e_pri)
        grp.add(e_sec)
        status = Gtk.Label(xalign=0)
        status.add_css_class("dim-label")
        status.set_margin_start(18)
        content.append(status)
        apply = Gtk.Button(label="Apply accent")
        apply.add_css_class("suggested-action")
        apply.set_halign(Gtk.Align.END)
        apply.set_margin_end(14)
        apply.set_margin_bottom(14)
        content.append(apply)

        def _go(*_a):
            pri, sec = e_pri.get_text().strip(), e_sec.get_text().strip()
            if not (len(pri) >= 4 and pri.startswith("#")
                    and len(sec) >= 4 and sec.startswith("#")):
                status.set_text("Both values must be hex, like #ae206c.")
                return
            status.set_text("Applying…")
            apply.set_sensitive(False)
            sh_async(
                ["nyxus-apply-accent", pri, sec],
                lambda r: (status.set_text(
                    "✓ accent applied" if r[0] == 0 else "apply failed"),
                    apply.set_sensitive(True)),
                timeout=30)

        apply.connect("clicked", _go)
        _present_detail(self.win, "Custom accent", content)

    def standard_advanced_rows(self):
        return [
            ("Custom accent hex",
             "Bypass packs and feed nyxus-apply-accent any 2 hex values",
             "Set",
             lambda: self._custom_accent()),
            ("View nyxus-apply-accent help",
             "Show every flag the helper supports",
             "Show",
             lambda: show_output(
                 "nyxus-apply-accent help",
                 "nyxus-apply-accent --help 2>&1", self.win)),
        ]


class ClipboardPage(SectionPage):
    """Clipboard manager (cliphist + wl-clipboard)."""
    KEY = "clipboard"
    STANDARD_KEYBIND_TOKENS = ["cliphist", "nyxus-clipboard", "wl-paste"]
    STANDARD_RESET_NS = ["clipboard"]

    DB = Path.home() / ".local/share/cliphist/db"

    def _entries(self) -> int:
        if not self.DB.exists(): return 0
        if not have("cliphist"): return 0
        rc, out, _ = sh(["bash", "-lc", "cliphist list | wc -l"],
                        timeout=3)
        try: return int(out.strip())
        except Exception: return 0

    def _is_listening(self) -> bool:
        rc, _, _ = sh(["pgrep", "-f", "wl-paste --watch"], timeout=2)
        return rc == 0

    def build(self) -> None:
        if not have("cliphist") or not have("wl-paste"):
            grp = _KIT.KitGroup(title="Required tools missing")
            grp.add(empty_row(
                "cliphist + wl-clipboard",
                "Install both: pacman -S cliphist wl-clipboard"))
            self.add_group(grp)
            self.add_pill(status_pill("missing", "warn")); return

        prefs = load_prefs().get("clipboard", {})

        # General
        gen = _KIT.KitGroup(
            title="General",
            note="Watcher daemon and history database")
        self.add_group(gen)
        listening = self._is_listening()
        gen.add(kv_row("Watcher",
                       "running" if listening else "stopped"))
        gen.add(kv_row("History entries", str(self._entries())))
        gen.add(kv_row("Database", str(self.DB)))
        sw_en = Adw.SwitchRow(
            title="Enable clipboard history",
            subtitle="Start wl-paste --watch on login")
        sw_en.set_active(bool(prefs.get("enabled", True)))
        sw_en.connect("notify::active",
                      lambda s, _p: self._toggle_enabled(s.get_active()))
        gen.add(sw_en)

        # Appearance — picker theme passes through to rofi
        app = _KIT.KitGroup(
            title="Appearance",
            note="Picker style when invoked by hotkey")
        self.add_group(app)
        ts_row = Adw.ComboRow(
            title="Picker theme",
            subtitle="Rofi theme used by nyxus-clipboard pick")
        ts_model = Gtk.StringList()
        for t in ("nyxus", "startmenu", "minimal"):
            ts_model.append(t)
        ts_row.set_model(ts_model)
        cur_t = str(prefs.get("picker_theme", "nyxus"))
        try:
            ts_row.set_selected(["nyxus", "startmenu", "minimal"].index(cur_t))
        except ValueError:
            ts_row.set_selected(0)
        ts_row.connect(
            "notify::selected",
            lambda r, _p: self._set(
                "picker_theme",
                ["nyxus", "startmenu", "minimal"][r.get_selected()]))
        app.add(ts_row)

        # Behavior
        beh = _KIT.KitGroup(
            title="Behavior",
            note="History size, persistence, secrets filter")
        self.add_group(beh)
        # Max entries
        me_row = Adw.ActionRow(
            title="Max history entries",
            subtitle=f"current: {int(prefs.get('max_entries', 200))} "
                     f"(cliphist trims older)")
        me = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 50, 1000, 50)
        me.set_value(int(prefs.get("max_entries", 200)))
        me.set_size_request(220, -1); me.set_draw_value(True)
        debounced(me, lambda v: self._set("max_entries", int(v)))
        me_row.add_suffix(me)
        beh.add(me_row)
        # Max bytes
        mb_row = Adw.ActionRow(
            title="Max entry size (KB)",
            subtitle=f"current: {int(prefs.get('max_kb', 64))} KB "
                     f"(passed to cliphist --max-dedupe-search)")
        mb = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 4, 4096, 4)
        mb.set_value(int(prefs.get("max_kb", 64)))
        mb.set_size_request(220, -1); mb.set_draw_value(True)
        debounced(mb, lambda v: self._set("max_kb", int(v)))
        mb_row.add_suffix(mb)
        beh.add(mb_row)
        # Secrets filter
        sw_sec = Adw.SwitchRow(
            title="Skip password-like entries",
            subtitle="Drop entries marked x-kde-passwordManagerHint or "
                     "shorter than 6 chars containing only mixed-case+digits")
        sw_sec.set_active(bool(prefs.get("skip_secrets", True)))
        sw_sec.connect("notify::active",
                       lambda s, _p: self._set("skip_secrets",
                                                s.get_active()))
        beh.add(sw_sec)
        # Persist across reboots
        sw_pe = Adw.SwitchRow(
            title="Persist history across reboots",
            subtitle="Off = wipe ~/.local/share/cliphist/db at logout")
        sw_pe.set_active(bool(prefs.get("persist", True)))
        sw_pe.connect("notify::active",
                      lambda s, _p: self._set("persist", s.get_active()))
        beh.add(sw_pe)

        # Tools
        tools = _KIT.KitGroup(title="Tools")
        self.add_group(tools)
        tools.add(action_row(
            "Open picker now",
            "Show clipboard history in a rofi menu",
            "Open",
            # shell=True: the fallback branch is a four-stage cliphist
            # pipeline. Both branches are literal constants.
            lambda: fire_and_forget(
                "nyxus-clipboard pick" if have("nyxus-clipboard")
                else "cliphist list | rofi -dmenu | cliphist decode | wl-copy",
                shell=True)))
        tools.add(action_row(
            "Wipe history",
            "Empty the cliphist database (cannot be undone)",
            "Wipe",
            lambda: sh_async(
                ["bash", "-lc", "cliphist wipe"],
                lambda r: (self.toast(
                    "wiped" if r[0] == 0 else "wipe failed"),
                           self.rebuild()),
                timeout=4),
            css="nyx-pill-warn"))
        tools.add(action_row(
            "Restart watcher",
            "Kill + respawn wl-paste --watch cliphist store",
            "Restart",
            lambda: self._restart_watcher()))

        self.add_pill(status_pill(
            f"{self._entries()} entries",
            "ok" if listening else "warn"))

    def _toggle_enabled(self, on: bool) -> None:
        self._set("enabled", on)
        if on:
            self._restart_watcher()
        else:
            sh_async(["pkill", "-f", "wl-paste --watch"], None, timeout=2)
            self.toast("watcher stopped")

    def _restart_watcher(self) -> None:
        sh_async(
            ["bash", "-lc",
             "pkill -f 'wl-paste --watch'; "
             "nohup wl-paste --type text --watch cliphist store "
             ">/dev/null 2>&1 & "
             "nohup wl-paste --type image --watch cliphist store "
             ">/dev/null 2>&1 &"],
            lambda r: (self.toast("watcher restarted"), self.rebuild()),
            timeout=4)

    def _set(self, k: str, v) -> None:
        cur = load_prefs()
        cur.setdefault("clipboard", {})[k] = v
        save_prefs(cur)
        self.toast(f"clipboard.{k} → {v}")

    def standard_extra_reset(self) -> None:
        try:
            if self.DB.exists():
                sh(["cliphist", "wipe"], timeout=3)
        except Exception as e:
            log.warning("clipboard reset: %s", e)

    def standard_advanced_rows(self):
        return [
            ("Open database file",
             str(self.DB),
             "Open",
             lambda: fire_and_forget(f"xdg-open {self.DB}")),
            ("Show last 20 entries (terminal)",
             "Inspect raw cliphist entries",
             "Show",
             lambda: open_terminal(
                 "cliphist list | head -n 20", self.win)),
        ]


class WelcomePage(SectionPage):
    """First-run onboarding wizard — polished control panel.

    Canonical done marker: ~/.nyxus/welcome-done (wizard + launcher).
    Legacy twin          : ~/.config/nyxus/welcome.done (cleared/written
                           in lockstep so older hyprland one-shots stay sane).
    Autostart            : ~/.config/autostart/nyxus-welcome.desktop
    """
    KEY = "welcome"
    STANDARD_KEYBIND_TOKENS = ["nyxus-welcome"]
    STANDARD_RESET_NS = ["welcome"]

    DONE = Path.home() / ".nyxus" / "welcome-done"
    DONE_LEGACY = Path.home() / ".config" / "nyxus" / "welcome.done"
    AUTOSTART = Path.home() / ".config" / "autostart" / "nyxus-welcome.desktop"
    LOG = Path.home() / ".cache" / "nyxus" / "welcome.log"

    # Real wizard steps (must match nyxus_welcome.py STEPS ids).
    # hello + ready are always shown — skipping them would break the flow.
    SKIPPABLE = (
        ("region",     "Skip region &amp; language"),
        ("network",    "Skip network setup"),
        ("account",    "Skip account setup"),
        ("appearance", "Skip appearance (theme &amp; wallpaper)"),
        ("privacy",    "Skip privacy choices"),
        ("updates",    "Skip update notices"),
    )

    def _is_done(self) -> bool:
        return self.DONE.exists() or self.DONE_LEGACY.exists()

    def _autostart_armed(self) -> bool:
        return self.AUTOSTART.exists()

    def _set_pref(self, key: str, value) -> None:
        prefs = load_prefs()
        prefs.setdefault("welcome", {})[key] = value
        save_prefs(prefs)

    def _arm_autostart(self) -> None:
        try:
            self.AUTOSTART.parent.mkdir(parents=True, exist_ok=True)
            self.AUTOSTART.write_text(
                "[Desktop Entry]\n"
                "Type=Application\n"
                "Name=NYXUS Welcome\n"
                "Exec=env NYXUS_WELCOME_FORCE=1 nyxus-welcome\n"
                "X-GNOME-Autostart-enabled=true\n"
                "NoDisplay=true\n")
            self._set_pref("autostart", True)
        except Exception as e:
            log.warning("welcome arm autostart: %s", e)

    def _disarm_autostart(self) -> None:
        try:
            if self.AUTOSTART.exists():
                self.AUTOSTART.unlink()
        except Exception as e:
            log.warning("welcome disarm: %s", e)
        self._set_pref("autostart", False)

    def _force_run(self) -> None:
        # Prefer launcher; fall back to python module. Force env bypasses
        # the done marker (launcher does not understand --force).
        cmd = None
        if have("nyxus-welcome"):
            cmd = "NYXUS_WELCOME_FORCE=1 nyxus-welcome"
        elif Path.home().joinpath(".nyxus/nyxus_welcome.py").exists():
            cmd = ("NYXUS_WELCOME_FORCE=1 python3 "
                   f"{Path.home() / '.nyxus/nyxus_welcome.py'}")
        elif Path("/opt/nyxus/nyxus_welcome.py").exists():
            cmd = "NYXUS_WELCOME_FORCE=1 python3 /opt/nyxus/nyxus_welcome.py"
        if not cmd:
            self.toast("welcome wizard not installed")
            return
        fire_and_forget(cmd)
        self.toast("opening setup wizard")

    def _write_done_markers(self) -> None:
        payload = json.dumps({
            "version": "settings-mark",
            "completed_at": datetime.utcnow().strftime("%Y-%m-%dT%H:%M:%SZ"),
        }, indent=2)
        for path in (self.DONE, self.DONE_LEGACY):
            try:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(payload)
            except Exception as e:
                log.warning("welcome mark-done %s: %s", path, e)

    def _clear_done_markers(self) -> None:
        for path in (self.DONE, self.DONE_LEGACY):
            try:
                if path.exists():
                    path.unlink()
            except Exception as e:
                log.warning("welcome clear %s: %s", path, e)

    def _mark_done(self) -> None:
        self._write_done_markers()
        self._disarm_autostart()
        self.toast("wizard marked complete")
        self.rebuild()

    def standard_extra_reset(self) -> None:
        self._clear_done_markers()
        self._arm_autostart()

    def build(self) -> None:
        prefs = load_prefs().get("welcome", {})
        wizard_ok = (
            have("nyxus-welcome")
            or Path.home().joinpath(".nyxus/nyxus_welcome.py").exists()
            or Path("/opt/nyxus/nyxus_welcome.py").exists()
        )

        # Status — human labels only (no binary/impl/logo path dumps)
        gen = _KIT.KitGroup(
            title="Status",
            note="First-run onboarding for new NYXUS installs")
        self.add_group(gen)

        done = self._is_done()
        gen.add(kv_row(
            "Setup complete",
            ("Yes · " + self._done_summary()) if done else "Not yet"))
        gen.add(kv_row(
            "Show on next login",
            "Yes" if self._autostart_armed() else "No"))

        run_row = Adw.ActionRow(
            title="Open setup wizard",
            subtitle="Walk through region, network, account, look, and privacy")
        run_btn = Gtk.Button(label="Launch")
        run_btn.add_css_class("suggested-action")
        run_btn.set_valign(Gtk.Align.CENTER)
        run_btn.set_sensitive(wizard_ok)
        run_btn.connect("clicked", lambda _b: self._force_run())
        run_row.add_suffix(run_btn)
        gen.add(run_row)

        if done:
            redo = Adw.ActionRow(
                title="Run setup again",
                subtitle="Clears completion and opens the wizard now")
            redo_btn = Gtk.Button(label="Reset & launch")
            redo_btn.set_valign(Gtk.Align.CENTER)
            redo_btn.set_sensitive(wizard_ok)
            redo_btn.connect(
                "clicked",
                lambda _b: (self._clear_done_markers(),
                            self._force_run(),
                            self.rebuild()))
            redo.add_suffix(redo_btn)
            gen.add(redo)

        if not wizard_ok:
            self.add_pill(status_pill("missing", "warn"))
        elif done:
            self.add_pill(status_pill("complete", "ok"))
        else:
            self.add_pill(status_pill("pending", "warn"))

        # Behavior — only switches that the wizard actually reads
        beh = _KIT.KitGroup(
            title="Behavior",
            note="When the wizard runs and which steps it includes")
        self.add_group(beh)

        sw_auto = Adw.SwitchRow(
            title="Offer setup on next login",
            subtitle="Until you finish the wizard, open it automatically "
                     "after sign-in")
        sw_auto.set_active(self._autostart_armed())
        sw_auto.connect(
            "notify::active",
            lambda s, _p: (self._arm_autostart() if s.get_active()
                           else self._disarm_autostart()))
        beh.add(sw_auto)

        # Migrate legacy fake skip keys (profile/theme/dock/…) away silently
        skip = [s for s in prefs.get("skip_pages", [])
                if s in {k for k, _ in self.SKIPPABLE}]
        if skip != prefs.get("skip_pages", []):
            self._set_pref("skip_pages", skip)

        for pid, lbl in self.SKIPPABLE:
            sw = Adw.SwitchRow(
                title=lbl,
                subtitle="Wizard jumps past this step when you launch it")
            sw.set_active(pid in skip)
            sw.connect(
                "notify::active",
                lambda s, _p, k=pid: self._toggle_skip(k, s.get_active()))
            beh.add(sw)

        done_grp = _KIT.KitGroup(
            title="Completion",
            note="Mark finished without walking through the wizard")
        self.add_group(done_grp)
        done_grp.add(action_row(
            "Mark setup complete",
            "Stops first-login prompts; you can still launch the wizard above",
            "Mark done",
            self._mark_done,
            css="nyx-pill"))

    def _done_summary(self) -> str:
        for path in (self.DONE, self.DONE_LEGACY):
            try:
                if not path.exists():
                    continue
                d = json.loads(path.read_text() or "{}")
                ts = d.get("completed_at")
                if ts:
                    return str(ts)[:19].replace("T", " ")
            except Exception:
                continue
        return "completed"

    def _toggle_skip(self, page_id: str, on: bool) -> None:
        prefs = load_prefs()
        skip = list(prefs.get("welcome", {}).get("skip_pages", []))
        # Keep only real step ids
        allowed = {k for k, _ in self.SKIPPABLE}
        skip = [s for s in skip if s in allowed]
        if on and page_id not in skip:
            skip.append(page_id)
        if not on and page_id in skip:
            skip.remove(page_id)
        prefs.setdefault("welcome", {})["skip_pages"] = skip
        save_prefs(prefs)
        self.toast("wizard steps updated")

    @property
    def STANDARD_ADVANCED(self):
        return [
            ("Force open wizard",
             "Ignores completion and launches immediately",
             "Launch",
             self._force_run),
            ("Clear completion markers",
             "Forget that setup finished (both marker locations)",
             "Clear",
             lambda: (self._clear_done_markers(), self.rebuild())),
            ("View welcome log",
             "Recent wizard output",
             "Tail",
             lambda: open_terminal(
                 f"tail -n 200 {self.LOG} 2>/dev/null || "
                 f"echo 'no log yet'", self.win)),
        ]


class LoginScreenPage(SectionPage):
    """SDDM (login screen / greeter) configuration.

    Backed by /usr/local/bin/nyxus-loginscreen which wraps every write
    in pkexec (policy: com.nyxus.loginscreen.policy). Reads are local.

    Conf file        : /etc/sddm.conf.d/nyxus.conf
    Active theme dir : /usr/share/sddm/themes/<name>/
    Background image : /usr/share/sddm/themes/nyxus/background.png
    Background pack  : /usr/share/sddm/themes/nyxus/backgrounds/*.png
    Defaults file    : /usr/share/nyxus/sddm.defaults.conf
    """
    KEY = "loginscreen"
    STANDARD_KEYBIND_TOKENS = ["nyxus-loginscreen", "sddm"]
    STANDARD_RESET_NS = ["loginscreen"]

    HELPER = "nyxus-loginscreen"
    THEME_ROOT = Path("/usr/share/sddm/themes")
    ACTIVE_THEME_DIR = Path("/usr/share/sddm/themes/nyxus")
    CONF = Path("/etc/sddm.conf.d/nyxus.conf")
    LOG = Path.home() / ".cache/nyxus/loginscreen.log"

    # ── helpers ───────────────────────────────────────────────────────
    def _status(self) -> dict:
        if not have(self.HELPER):
            return {}
        rc, out, _ = sh([self.HELPER, "status"], timeout=4)
        if rc != 0:
            return {}
        try:
            return json.loads(out)
        except Exception:
            return {}

    def _list_backgrounds(self) -> List[str]:
        if not have(self.HELPER):
            return []
        rc, out, _ = sh([self.HELPER, "list-backgrounds"], timeout=4)
        return [l.strip() for l in (out or "").splitlines() if l.strip()] \
            if rc == 0 else []

    def _list_themes(self) -> List[str]:
        if not have(self.HELPER):
            return []
        rc, out, _ = sh([self.HELPER, "list-themes"], timeout=4)
        return [l.strip() for l in (out or "").splitlines() if l.strip()] \
            if rc == 0 else []

    def _list_users(self) -> List[str]:
        # Real human users (UID >= 1000) excluding nobody/sddm.
        try:
            import pwd
            return sorted({
                p.pw_name for p in pwd.getpwall()
                if 1000 <= p.pw_uid < 65000
                and p.pw_name not in ("nobody", "sddm")})
        except Exception:
            return []

    def _list_sessions(self) -> List[str]:
        out: List[str] = []
        for d in ("/usr/share/wayland-sessions",
                  "/usr/share/xsessions"):
            p = Path(d)
            if p.exists():
                out.extend(sorted(f.name for f in p.iterdir()
                                  if f.suffix == ".desktop"))
        return out

    def _async_apply(self, args: List[str], success: str) -> None:
        sh_async(
            [self.HELPER, *args],
            lambda res: self.toast(
                success if res[0] == 0
                else f"login screen: failed (rc={res[0]})"),
            timeout=20)

    def standard_extra_reset(self) -> None:
        # Restore shipped sddm defaults
        if have(self.HELPER):
            self._async_apply(["reset"], "login screen reset")

    # ── greeter detection ─────────────────────────────────────────────
    # This page used to assume SDDM. The SHIPPED system boots greetd (see
    # iso-builder + nyxus-greeter); SDDM survives only on boxes installed
    # before that switch. Driving the wrong one is why every control here
    # was dead on a fresh install: the settings applied cleanly to a
    # display manager that was not running the login screen.
    GREETD_HELPER = "nyxus-loginconfig-helper"
    GREETD_CONF = Path("/etc/nyxus/login-screen.conf")

    def _active_greeter(self) -> str:
        """Which display manager actually renders the login screen."""
        for unit, name in (("greetd", "greetd"), ("sddm", "sddm")):
            rc, out, _ = sh(["systemctl", "is-enabled", unit], timeout=3)
            if rc == 0 and (out or "").strip() == "enabled":
                return name
        return "none"

    def _contract(self) -> dict:
        """Current login-screen contract. Reads never need privilege."""
        helper = LIBEXEC / self.GREETD_HELPER
        if not helper.exists():
            return {}
        rc, out, _ = sh([str(helper), "show"], timeout=4)
        if rc != 0:
            return {}
        vals = {}
        for line in (out or "").splitlines():
            if "=" in line:
                k, _, v = line.partition("=")
                vals[k.strip()] = v.strip()
        return vals

    def _write_contract(self, pairs: List[str], success: str) -> None:
        """One pkexec for the whole page, not one per control."""
        run_privileged(
            self.GREETD_HELPER, ["set-many", *pairs],
            lambda ok, msg: self.toast(success if ok else f"login screen: {msg}"))

    def _build_greetd_group(self, greeter: str) -> None:
        """What the greetd greeter shows before sign-in.

        Every control writes /etc/nyxus/login-screen.conf through
        nyxus-loginconfig-helper, and nyxus-greeter reads it back. If the
        helper is not installed the group says so rather than presenting
        switches that quietly change nothing.
        """
        helper = LIBEXEC / self.GREETD_HELPER
        if not helper.exists():
            if greeter != "greetd":
                return
            grp = _KIT.KitGroup(title="Login screen")
            grp.add(empty_row(
                "nyxus-loginconfig-helper not installed",
                f"greetd is the active greeter, but the helper that writes "
                f"{self.GREETD_CONF} is missing, so nothing here could be "
                f"saved. Expected at {helper}."))
            self.add_group(grp)
            self.add_pill(status_pill("helper missing", "warn"))
            return

        cur = self._contract()
        on = lambda k, d="0": (cur.get(k, d) or d) == "1"

        grp = _KIT.KitGroup(
            title="Login screen",
            note=("What the greeter shows before you sign in. "
                         f"Applies to greetd — {'active' if greeter == 'greetd' else 'NOT the active greeter on this machine'}."))
        self.add_group(grp)

        if greeter != "greetd":
            grp.add(empty_row(
                f"Heads up: {greeter} is what runs here",
                "These settings are written for greetd, which the shipped "
                "system uses. They will take effect on an installed NYXUS, "
                "not on this machine's current login."))

        self._r_clock = Adw.SwitchRow(
            title="Show the clock",
            subtitle="Time on the login screen")
        self._r_clock.set_active(on("NYXUS_LOGIN_SHOW_CLOCK", "1"))
        grp.add(self._r_clock)

        self._r_fmt = Adw.ComboRow(title="Clock format",
                                   subtitle="How the time is written")
        fmts = [("%H:%M", "24-hour (18:30)"),
                ("%I:%M %p", "12-hour (06:30 PM)"),
                ("%H:%M:%S", "24-hour with seconds")]
        mdl = Gtk.StringList()
        for _, label in fmts:
            mdl.append(label)
        self._r_fmt.set_model(mdl)
        self._fmt_values = [f for f, _ in fmts]
        try:
            self._r_fmt.set_selected(
                self._fmt_values.index(cur.get("NYXUS_LOGIN_CLOCK_FORMAT", "%H:%M")))
        except ValueError:
            self._r_fmt.set_selected(0)
        grp.add(self._r_fmt)

        self._r_greet = Adw.EntryRow(title="Greeting")
        self._r_greet.set_text(cur.get("NYXUS_LOGIN_GREETING", "welcome back"))
        grp.add(self._r_greet)

        self._r_user = Adw.SwitchRow(
            title="Show your name",
            subtitle="Greet you by name instead of just the prompt")
        self._r_user.set_active(on("NYXUS_LOGIN_SHOW_USERNAME", "1"))
        grp.add(self._r_user)

        self._r_admin = Adw.SwitchRow(
            title="Show administrator badge",
            subtitle="Mark accounts that can administer this machine")
        self._r_admin.set_active(on("NYXUS_LOGIN_SHOW_ADMIN_BADGE"))
        grp.add(self._r_admin)

        wgrp = _KIT.KitGroup(
            title="Weather on the login screen",
            note="Uses the location you set in Settings > Date & Time.")
        self.add_group(wgrp)

        self._r_weather = Adw.SwitchRow(title="Show weather")
        self._r_weather.set_active(on("NYXUS_LOGIN_SHOW_WEATHER"))
        wgrp.add(self._r_weather)

        self._r_loc = Adw.EntryRow(title="Location")
        self._r_loc.set_text(cur.get("NYXUS_LOGIN_WEATHER_LOCATION", ""))
        wgrp.add(self._r_loc)

        self._r_units = Adw.ComboRow(title="Units")
        umdl = Gtk.StringList()
        umdl.append("Fahrenheit")
        umdl.append("Celsius")
        self._r_units.set_model(umdl)
        self._r_units.set_selected(
            0 if cur.get("NYXUS_LOGIN_WEATHER_UNITS", "F") == "F" else 1)
        wgrp.add(self._r_units)

        act = _KIT.KitGroup()
        self.add_group(act)
        row = Adw.ActionRow(
            title="Apply login screen settings",
            subtitle=f"Writes {self.GREETD_CONF} — asks for your password once")
        btn = Gtk.Button(label="Apply")
        btn.set_valign(Gtk.Align.CENTER)
        btn.add_css_class("suggested-action")
        btn.connect("clicked", lambda *_: self._apply_contract())
        row.add_suffix(btn)
        row.set_activatable_widget(btn)
        act.add(row)

        if self.GREETD_CONF.exists():
            act.add(kv_row("Contract file", str(self.GREETD_CONF)))

    def _apply_contract(self) -> None:
        pairs = [
            "NYXUS_LOGIN_SHOW_CLOCK", "1" if self._r_clock.get_active() else "0",
            "NYXUS_LOGIN_CLOCK_FORMAT", self._fmt_values[self._r_fmt.get_selected()],
            "NYXUS_LOGIN_GREETING", self._r_greet.get_text().strip(),
            "NYXUS_LOGIN_SHOW_USERNAME", "1" if self._r_user.get_active() else "0",
            "NYXUS_LOGIN_SHOW_ADMIN_BADGE", "1" if self._r_admin.get_active() else "0",
            "NYXUS_LOGIN_SHOW_WEATHER", "1" if self._r_weather.get_active() else "0",
            "NYXUS_LOGIN_WEATHER_LOCATION", self._r_loc.get_text().strip(),
            "NYXUS_LOGIN_WEATHER_UNITS",
            "F" if self._r_units.get_selected() == 0 else "C",
        ]
        self._write_contract(pairs, "login screen updated")

    # ── page build ────────────────────────────────────────────────────
    def build(self) -> None:
        greeter = self._active_greeter()
        self._build_greetd_group(greeter)
        if greeter == "sddm":
            self._build_sddm(greeter)
        elif not (LIBEXEC / self.GREETD_HELPER).exists():
            grp = _KIT.KitGroup(title="No login screen backend")
            grp.add(empty_row(
                "Neither greetd nor SDDM is enabled",
                "Nothing on this system renders a graphical login, so "
                "there is nothing to configure here."))
            self.add_group(grp)
            self.add_pill(status_pill("no greeter", "warn"))

    def _build_sddm(self, greeter: str = "sddm") -> None:
        if not have(self.HELPER):
            grp = _KIT.KitGroup(title="Login screen helper missing")
            grp.add(empty_row(
                "nyxus-loginscreen not installed",
                "Expected at /usr/local/bin/nyxus-loginscreen — this is "
                "shipped by the iso-builder profile."))
            self.add_group(grp)
            self.add_pill(status_pill("missing", "warn"))
            return

        st = self._status()
        themes = self._list_themes()
        users = self._list_users()
        sessions = self._list_sessions()

        # General — status only (no filesystem path dumps)
        gen = _KIT.KitGroup(
            title="General",
            note="What runs at boot, who logs in, what session")
        self.add_group(gen)
        gen.add(kv_row("Active theme", st.get("theme", "?")))
        alo = st.get("autologin_user") or ""
        gen.add(kv_row(
            "Autologin",
            alo if alo and alo != "none" else "Off (password prompt)"))
        gen.add(kv_row(
            "Default session",
            st.get("autologin_session") or st.get("session") or "—"))

        # Theme picker
        if themes:
            tr = Adw.ComboRow(title="Greeter theme",
                              subtitle="Sets [Theme] Current=…")
            mdl = Gtk.StringList()
            for t in themes:
                mdl.append(t)
            tr.set_model(mdl)
            try:
                tr.set_selected(themes.index(st.get("theme", "nyxus")))
            except ValueError:
                tr.set_selected(0)
            tr.connect(
                "notify::selected",
                lambda r, _p: self._async_apply(
                    ["set-theme", themes[r.get_selected()]],
                    f"theme → {themes[r.get_selected()]}"))
            gen.add(tr)

        # Autologin
        if users:
            choices = ["(prompt for password)"] + users
            ar = Adw.ComboRow(title="Autologin user",
                              subtitle="Skip the password prompt for one user")
            mdl = Gtk.StringList()
            for c in choices:
                mdl.append(c)
            ar.set_model(mdl)
            cur = st.get("autologin_user", "")
            try:
                ar.set_selected(choices.index(cur)
                                if cur in users else 0)
            except ValueError:
                ar.set_selected(0)
            def _on_alo(r, _p):
                idx = r.get_selected()
                if idx == 0:
                    self._async_apply(
                        ["set-autologin", "none"],
                        "autologin disabled")
                else:
                    self._async_apply(
                        ["set-autologin", choices[idx]],
                        f"autologin → {choices[idx]}")
            ar.connect("notify::selected", _on_alo)
            gen.add(ar)

        if sessions:
            sr = Adw.ComboRow(title="Default session",
                              subtitle="Used by autologin and remembered for users")
            mdl = Gtk.StringList()
            for s in sessions:
                mdl.append(s)
            sr.set_model(mdl)
            try:
                sr.set_selected(sessions.index(
                    st.get("autologin_session", "hyprland.desktop")))
            except ValueError:
                sr.set_selected(0)
            sr.connect(
                "notify::selected",
                lambda r, _p: self._async_apply(
                    ["set-session", sessions[r.get_selected()]],
                    f"session → {sessions[r.get_selected()]}"))
            gen.add(sr)

        # Appearance
        app = _KIT.KitGroup(
            title="Appearance",
            note="Background, font, cursor")
        self.add_group(app)
        # Background
        bgs = self._list_backgrounds()
        active_bg = st.get("active_background", "")
        bg_row = Adw.ComboRow(
            title="Background",
            subtitle="Pick from the shipped pack — copies into "
                     "background.png via pkexec")
        if bgs:
            mdl = Gtk.StringList()
            labels = [Path(b).name for b in bgs]
            for lb in labels:
                mdl.append(lb)
            bg_row.set_model(mdl)
            try:
                bg_row.set_selected(
                    [Path(b).resolve() for b in bgs].index(
                        Path(active_bg).resolve()) if active_bg
                    else 0)
            except ValueError:
                bg_row.set_selected(0)
            bg_row.connect(
                "notify::selected",
                lambda r, _p: self._async_apply(
                    ["set-background", bgs[r.get_selected()]],
                    f"background → {labels[r.get_selected()]}"))
            app.add(bg_row)
        else:
            app.add(empty_row(
                "No background pack found",
                "Add images to the login theme backgrounds folder, then reopen"))
        # Font
        font_row = Adw.EntryRow(title="Greeter font")
        font_row.set_text(st.get("font", "Inter"))
        font_btn = Gtk.Button(label="Save")
        font_btn.add_css_class("suggested-action")
        font_btn.set_valign(Gtk.Align.CENTER)
        font_btn.connect(
            "clicked",
            lambda _b: self._async_apply(
                ["set-font", font_row.get_text().strip() or "Inter"],
                "font saved"))
        font_row.add_suffix(font_btn)
        app.add(font_row)
        # Cursor theme
        cur_row = Adw.EntryRow(title="Cursor theme")
        cur_row.set_text(st.get("cursor_theme", "NYXUS-Aurora"))
        cur_btn = Gtk.Button(label="Save")
        cur_btn.add_css_class("suggested-action")
        cur_btn.set_valign(Gtk.Align.CENTER)
        cur_btn.connect(
            "clicked",
            lambda _b: self._async_apply(
                ["set-cursor-theme",
                 cur_row.get_text().strip() or "NYXUS-Aurora"],
                "cursor theme saved"))
        cur_row.add_suffix(cur_btn)
        app.add(cur_row)

        # Behavior
        beh = _KIT.KitGroup(
            title="Behavior",
            note="What the greeter remembers and how it behaves")
        self.add_group(beh)
        sw_remember = Adw.SwitchRow(
            title="Remember last user and session",
            subtitle="Keeps RememberLastUser=true / RememberLastSession=true")
        sw_remember.set_active(
            str(st.get("remember_user", "true")).lower() == "true")
        sw_remember.connect(
            "notify::active",
            lambda s, _p: self._async_apply(
                ["set-remember", "on" if s.get_active() else "off"],
                "remember updated"))
        beh.add(sw_remember)

        nl_row = Adw.ComboRow(title="Numlock at greeter",
                              subtitle="On / Off / leave alone")
        nl_choices = ["none", "on", "off"]
        mdl = Gtk.StringList()
        for x in nl_choices:
            mdl.append(x)
        nl_row.set_model(mdl)
        try:
            nl_row.set_selected(nl_choices.index(
                str(st.get("numlock", "none"))))
        except ValueError:
            nl_row.set_selected(0)
        nl_row.connect(
            "notify::selected",
            lambda r, _p: self._async_apply(
                ["set-numlock", nl_choices[r.get_selected()]],
                f"numlock → {nl_choices[r.get_selected()]}"))
        beh.add(nl_row)

        # Test button
        test_row = Adw.ActionRow(
            title="Preview the greeter (test mode)",
            subtitle="Renders sddm-greeter --test-mode against the "
                     "current theme. Close the preview window when done.")
        tbtn = Gtk.Button(label="Preview")
        tbtn.set_valign(Gtk.Align.CENTER)
        tbtn.connect(
            "clicked",
            lambda _b: sh_async([self.HELPER, "test"]))
        test_row.add_suffix(tbtn)
        beh.add(test_row)

        # Keybinds + Reset + Advanced auto-injected by SectionPage footer.

    @property
    def STANDARD_ADVANCED(self):
        return [
            ("Edit raw sddm.conf.d snippet",
             f"Open {self.CONF} in your terminal editor (sudoedit)",
             "Open",
             lambda: open_terminal(
                 f"sudoedit {self.CONF}", self.win)),
            ("Open theme directory",
             f"{self.ACTIVE_THEME_DIR} (Main.qml + backgrounds/)",
             "Open",
             lambda: fire_and_forget(
                 f"xdg-open {self.ACTIVE_THEME_DIR}")),
            ("Restart SDDM service",
             "Logs everyone out and restarts the greeter",
             "Restart",
             lambda: fire_and_forget(
                 "pkexec systemctl restart sddm")),
            ("Show full status (JSON)",
             "Dump current parsed configuration to a terminal",
             "Show",
             lambda: open_terminal(
                 f"{self.HELPER} status | less", self.win)),
            ("Restore shipped defaults",
             "Same as the Reset button below — kept here for discoverability",
             "Reset",
             lambda: (self.standard_extra_reset(), self.rebuild())),
        ]


class PlymouthPage(SectionPage):
    """Plymouth boot splash configuration.

    Backed by /usr/local/bin/nyxus-plymouth. Theme switches and
    initramfs regen require pkexec (com.nyxus.plymouth.policy).

    Theme dir: /usr/share/plymouth/themes/<name>/
    Conf:      /etc/plymouth/plymouthd.conf
    Hook in:   /etc/mkinitcpio.conf (HOOKS=… udev plymouth …)
    """
    KEY = "plymouth"
    STANDARD_KEYBIND_TOKENS = ["nyxus-plymouth", "plymouth"]
    STANDARD_RESET_NS = ["plymouth"]

    HELPER = "nyxus-plymouth"
    THEMES_DIR = Path("/usr/share/plymouth/themes")
    DEFAULT_THEME = "nyxus"
    MKINITCPIO_CONF = Path("/etc/mkinitcpio.conf")

    # ── helpers ───────────────────────────────────────────────────────
    def _status(self) -> dict:
        if not have(self.HELPER):
            return {}
        rc, out, _ = sh([self.HELPER, "status"], timeout=4)
        if rc != 0:
            return {}
        try:
            return json.loads(out)
        except Exception:
            return {}

    def _list_themes(self) -> List[str]:
        if not have(self.HELPER):
            return []
        rc, out, _ = sh([self.HELPER, "list"], timeout=4)
        return [l.strip() for l in (out or "").splitlines() if l.strip()] \
            if rc == 0 else []

    def _async_apply(self, args: List[str], success: str) -> None:
        sh_async(
            [self.HELPER, *args],
            lambda res: self.toast(
                success if res[0] == 0
                else f"plymouth: failed (rc={res[0]})"),
            timeout=120)  # mkinitcpio -P can take a while

    def standard_extra_reset(self) -> None:
        if have(self.HELPER):
            self._async_apply(
                ["reset"],
                "boot splash reset to Nyxus Suxyn")

    # ── page build ────────────────────────────────────────────────────
    def build(self) -> None:
        if not have(self.HELPER):
            grp = _KIT.KitGroup(title="Plymouth helper missing")
            grp.add(empty_row(
                "nyxus-plymouth not installed",
                "Expected at /usr/local/bin/nyxus-plymouth — "
                "shipped by the iso-builder profile."))
            self.add_group(grp)
            self.add_pill(status_pill("missing", "warn"))
            return

        st = self._status()
        themes = self._list_themes() or [self.DEFAULT_THEME]
        cur = st.get("current_theme", self.DEFAULT_THEME)

        # General
        gen = _KIT.KitGroup(
            title="General",
            note="What plays at boot, before the login screen")
        self.add_group(gen)
        gen.add(kv_row("Active theme", cur))
        gen.add(kv_row(
            "Plymouth at boot",
            "On" if st.get("plymouth_hook_present") else "Off"))

        # Theme picker
        tr = Adw.ComboRow(
            title="Boot splash theme",
            subtitle="Switching the theme regenerates the initramfs "
                     "(takes ~10 s). Requires admin password.")
        mdl = Gtk.StringList()
        for t in themes:
            mdl.append(t)
        tr.set_model(mdl)
        try:
            tr.set_selected(themes.index(cur))
        except ValueError:
            tr.set_selected(0)

        def _on_theme(r, _p):
            picked = themes[r.get_selected()]
            if picked == cur:
                return
            self._async_apply(
                ["set-theme", picked],
                f"theme → {picked} (initramfs regenerated)")
        tr.connect("notify::selected", _on_theme)
        gen.add(tr)

        # Appearance — actionable branding, not hex/path dumps
        app = _KIT.KitGroup(
            title="Appearance",
            note="Nyxus Suxyn boot splash — replace the logo if you want")
        self.add_group(app)
        app.add(action_row(
            "Replace splash logo",
            "Opens the theme folder — drop a square PNG named logo.png, "
            "then regenerate initramfs below",
            "Open folder",
            lambda: fire_and_forget(
                f"xdg-open {self.THEMES_DIR / self.DEFAULT_THEME}")))

        # Behavior
        beh = _KIT.KitGroup(
            title="Behavior",
            note="Initramfs hook + manual actions")
        self.add_group(beh)

        sw_hook = Adw.SwitchRow(
            title="Enable Plymouth at boot",
            subtitle="Adds the plymouth hook so the splash renders before login")
        sw_hook.set_active(bool(st.get("plymouth_hook_present")))

        def _on_hook(s, _p):
            cmd = ["ensure-hook"] if s.get_active() else ["remove-hook"]
            msg = ("hook added — regenerating initramfs"
                   if s.get_active() else
                   "hook removed — regenerating initramfs")
            self._async_apply(cmd, msg)
            # follow up with regen
            sh_async([self.HELPER, "regen"],
                     lambda r: self.toast(
                         "initramfs regenerated"
                         if r[0] == 0 else
                         f"initramfs regen failed (rc={r[0]})"),
                     timeout=180)
        sw_hook.connect("notify::active", _on_hook)
        beh.add(sw_hook)

        regen_row = Adw.ActionRow(
            title="Regenerate initramfs",
            subtitle="Applies splash/logo changes to every installed kernel")
        rbtn = Gtk.Button(label="Run")
        rbtn.set_valign(Gtk.Align.CENTER)
        rbtn.connect(
            "clicked",
            lambda _b: self._async_apply(
                ["regen"], "initramfs regenerated"))
        regen_row.add_suffix(rbtn)
        beh.add(regen_row)

        test_row = Adw.ActionRow(
            title="Preview the splash",
            subtitle="Renders the boot splash on tty7 for 4 s "
                     "(switch back with Ctrl+Alt+F1)")
        tbtn = Gtk.Button(label="Preview")
        tbtn.set_valign(Gtk.Align.CENTER)
        tbtn.connect(
            "clicked",
            lambda _b: sh_async([self.HELPER, "test"]))
        test_row.add_suffix(tbtn)
        beh.add(test_row)

        # Keybinds + Reset + Advanced auto-injected by SectionPage footer.

    @property
    def STANDARD_ADVANCED(self):
        return [
            ("Open theme directory",
             f"{self.THEMES_DIR / self.DEFAULT_THEME} (script + assets)",
             "Open",
             lambda: fire_and_forget(
                 f"xdg-open {self.THEMES_DIR / self.DEFAULT_THEME}")),
            ("Edit mkinitcpio.conf",
             f"{self.MKINITCPIO_CONF} (controls boot HOOKS)",
             "Open",
             lambda: open_terminal(
                 f"sudoedit {self.MKINITCPIO_CONF}", self.win)),
            ("Show full status (JSON)",
             "Dump current parsed config",
             "Show",
             lambda: open_terminal(
                 f"{self.HELPER} status | less", self.win)),
            ("Manually regenerate initramfs",
             "Same as the button above — kept here for discoverability",
             "Run",
             lambda: self._async_apply(
                 ["regen"], "initramfs regenerated")),
            ("Restore shipped defaults",
             "Reset theme to Nyxus Suxyn, ensure hook, regen initramfs",
             "Reset",
             lambda: (self.standard_extra_reset(), self.rebuild())),
        ]


class SoundsPage(SectionPage):
    """NYXUS sound theme — alerts, system events, per-event mute.

    Backed by /usr/local/bin/nyxus-sound. Per-user actions go through
    gsettings (no privilege). Setting NYXUS as the system-wide default
    requires pkexec (com.nyxus.sound.policy).

    Theme dir : /usr/share/sounds/nyxus/
    Events dir: /usr/share/sounds/nyxus/stereo/
    Override  : ~/.local/share/sounds/nyxus/stereo/<event>.disabled
    """
    KEY = "sounds"
    STANDARD_KEYBIND_TOKENS = ["nyxus-sound", "canberra"]
    STANDARD_RESET_NS = ["sounds"]

    HELPER = "nyxus-sound"
    THEME_ROOT = Path("/usr/share/sounds")
    NYXUS_DIR = Path("/usr/share/sounds/nyxus")
    EVENTS_DIR = Path("/usr/share/sounds/nyxus/stereo")

    EVENT_LABELS = {
        "service-login":       ("Login",            "Plays after the desktop session starts"),
        "service-logout":      ("Logout",           "Plays just before the session ends"),
        "screen-locked":       ("Screen lock",      "Plays when the session is locked"),
        "screen-unlocked":     ("Screen unlock",    "Plays when the session is unlocked"),
        "message":             ("New message",      "Chat / mail notifications"),
        "complete":            ("Task complete",    "Long-running operations finishing"),
        "dialog-error":        ("Error",            "Modal error dialogs"),
        "dialog-warning":      ("Warning",          "Modal warnings"),
        "dialog-information":  ("Info",             "Soft informational chime"),
        "audio-volume-change": ("Volume tick",      "60ms tick on volume key press"),
        "power-plug":          ("Plug in",          "Charger connected"),
        "power-unplug":        ("Plug out",         "Charger disconnected"),
        "device-added":        ("Device added",     "USB / bluetooth attached"),
        "device-removed":      ("Device removed",   "USB / bluetooth detached"),
        "bell-terminal":       ("Terminal bell",    "Short wood-block tick"),
    }

    # ── helpers ──────────────────────────────────────────────────────
    def _status(self) -> dict:
        if not have(self.HELPER):
            return {}
        rc, out, _ = sh([self.HELPER, "status"], timeout=4)
        if rc != 0:
            return {}
        try:
            return json.loads(out)
        except Exception:
            return {}

    def _list_themes(self) -> List[str]:
        if not have(self.HELPER):
            return []
        rc, out, _ = sh([self.HELPER, "list"], timeout=4)
        return [l.strip() for l in (out or "").splitlines() if l.strip()] \
            if rc == 0 else []

    def _get_volume(self) -> int:
        try:
            return int(
                (Path.home() / ".config/nyxus/sound-volume")
                .read_text().strip())
        except Exception:
            return 80

    def _async(self, args: List[str], success: str) -> None:
        sh_async(
            [self.HELPER, *args],
            lambda res: self.toast(
                success if res[0] == 0
                else f"sounds: failed (rc={res[0]})"),
            timeout=15)

    def standard_extra_reset(self) -> None:
        if have(self.HELPER):
            self._async(["reset"], "sound settings reset")

    # ── page build ───────────────────────────────────────────────────
    def build(self) -> None:
        if not have(self.HELPER):
            grp = _KIT.KitGroup(title="Sound helper missing")
            grp.add(empty_row(
                "nyxus-sound not installed",
                "Expected at /usr/local/bin/nyxus-sound — shipped by "
                "the iso-builder profile."))
            self.add_group(grp)
            self.add_pill(status_pill("missing", "warn"))
            return

        st = self._status()
        events = st.get("events", [])
        themes = self._list_themes() or ["nyxus", "freedesktop"]
        cur_theme = st.get("current_theme", "nyxus")
        vol = self._get_volume()

        # General
        gen = _KIT.KitGroup(
            title="General",
            note="Pick a sound theme and play a quick test")
        self.add_group(gen)
        gen.add(kv_row("Active theme", cur_theme))
        gen.add(kv_row("Event sounds", str(len(events))))

        tr = Adw.ComboRow(
            title="Sound theme",
            subtitle="Per-user (gsettings org.gnome.desktop.sound)")
        mdl = Gtk.StringList()
        for t in themes:
            mdl.append(t)
        tr.set_model(mdl)
        try:
            tr.set_selected(themes.index(cur_theme))
        except ValueError:
            tr.set_selected(0)
        tr.connect(
            "notify::selected",
            lambda r, _p: self._async(
                ["set-theme", themes[r.get_selected()]],
                f"theme → {themes[r.get_selected()]}"))
        gen.add(tr)

        test_row = Adw.ActionRow(
            title="Play test sound",
            subtitle="Plays the login chime (service-login)")
        tbtn = Gtk.Button(label="Play")
        tbtn.add_css_class("suggested-action")
        tbtn.set_valign(Gtk.Align.CENTER)
        tbtn.connect("clicked",
                     lambda _b: sh_async([self.HELPER, "test"]))
        test_row.add_suffix(tbtn)
        gen.add(test_row)

        prev_row = Adw.ActionRow(
            title="Preview every event",
            subtitle="Plays all 15 events with a 600 ms gap "
                     "(~5 seconds total)")
        pbtn = Gtk.Button(label="Play all")
        pbtn.set_valign(Gtk.Align.CENTER)
        pbtn.connect("clicked",
                     lambda _b: sh_async([self.HELPER, "preview-all"]))
        prev_row.add_suffix(pbtn)
        gen.add(prev_row)

        sysd_row = Adw.ActionRow(
            title="Make NYXUS the system-wide default",
            subtitle="Writes /etc/dconf/db/local.d/00-nyxus-sound "
                     "(requires admin password)")
        sbtn = Gtk.Button(label="Apply")
        sbtn.set_valign(Gtk.Align.CENTER)
        sbtn.connect(
            "clicked",
            lambda _b: self._async(
                ["set-system-default"],
                "system-wide default applied"))
        sysd_row.add_suffix(sbtn)
        gen.add(sysd_row)

        # Appearance — volume / mute master
        app = _KIT.KitGroup(
            title="Appearance",
            note="How loud and how present sounds feel in NYXUS")
        self.add_group(app)
        vol_row = Adw.ActionRow(
            title="Playback volume",
            subtitle=(
                f"Currently {vol}% — applies when sounds are played "
                "through nyxus-sound (paplay scaled). App-triggered "
                "canberra sounds inherit your per-stream volume."))
        scale = Gtk.Scale.new_with_range(
            Gtk.Orientation.HORIZONTAL, 0, 100, 5)
        scale.set_value(vol)
        scale.set_size_request(220, -1)
        scale.set_draw_value(True)
        scale.set_value_pos(Gtk.PositionType.RIGHT)
        scale.set_valign(Gtk.Align.CENTER)

        # GTK4-safe debounced commit: every drag tick fires
        # "value-changed", we coalesce into a single helper call after
        # 350ms of quiet so we don't spam paplay/gsettings.
        self._vol_commit_id = 0

        def _commit_vol():
            v = int(scale.get_value())
            self._async(["set-volume", str(v)], f"volume → {v}%")
            self._vol_commit_id = 0
            return GLib.SOURCE_REMOVE

        def _on_vol_changed(_s):
            if self._vol_commit_id:
                GLib.source_remove(self._vol_commit_id)
            self._vol_commit_id = GLib.timeout_add(350, _commit_vol)

        scale.connect("value-changed", _on_vol_changed)
        vol_row.add_suffix(scale)
        app.add(vol_row)

        mute_row = Adw.SwitchRow(
            title="Mute all NYXUS event sounds",
            subtitle="Disables every event in this theme via per-user "
                     ".disabled overrides — leaves system theme intact")
        # If any user-side .disabled exists, treat as muted.
        any_disabled = any(e.get("disabled") for e in events)
        mute_row.set_active(any_disabled and len(events) > 0)
        mute_row.connect(
            "notify::active",
            lambda s, _p: (
                self._async(["mute-events"], "all events muted")
                if s.get_active() else
                self._async(["unmute-events"], "all events unmuted")))
        app.add(mute_row)

        # Behavior — per-event toggles, organised in a single group
        beh = _KIT.KitGroup(
            title="Behavior",
            note="Toggle individual events. "
                        "Click the speaker to preview.")
        self.add_group(beh)
        # Stable presentation order matching EVENT_LABELS dict
        for evt_key in self.EVENT_LABELS:
            label, desc = self.EVENT_LABELS[evt_key]
            ev_state = next(
                (e for e in events if e.get("event") == evt_key),
                {"event": evt_key, "disabled": False})
            row = Adw.SwitchRow(
                title=label,
                subtitle=f"{desc} — {evt_key}.wav")
            row.set_active(not ev_state.get("disabled", False))
            row.connect(
                "notify::active",
                lambda s, _p, k=evt_key: self._async(
                    ["enable-event" if s.get_active()
                     else "disable-event", k],
                    f"{k} {'enabled' if s.get_active() else 'disabled'}"))
            play_btn = Gtk.Button.new_from_icon_name(
                "media-playback-start-symbolic")
            play_btn.set_valign(Gtk.Align.CENTER)
            play_btn.add_css_class("flat")
            play_btn.set_tooltip_text(f"Play {label}")
            play_btn.connect(
                "clicked",
                lambda _b, k=evt_key: sh_async([self.HELPER, "play", k]))
            row.add_suffix(play_btn)
            beh.add(row)

        # Footer (Keybinds + Reset + Advanced) auto-injected.

    @property
    def STANDARD_ADVANCED(self):
        return [
            ("Open the events directory",
             f"{self.EVENTS_DIR} (system-wide WAV files)",
             "Open",
             lambda: fire_and_forget(
                 f"xdg-open {self.EVENTS_DIR}")),
            ("Open user override directory",
             "~/.local/share/sounds/nyxus/stereo/ "
             "(per-user .disabled markers)",
             "Open",
             lambda: fire_and_forget(
                 "xdg-open "
                 f"{Path.home()}/.local/share/sounds/nyxus/stereo")),
            ("Show full status (JSON)",
             "Dump current sound state for debugging",
             "Show",
             lambda: open_terminal(
                 f"{self.HELPER} status | less", self.win)),
            ("Re-cache canberra sounds",
             "Force libcanberra to rescan the theme directory",
             "Run",
             # shell=True: needs `~` and two `$(...)` substitutions. Literal
             # constant — nothing from the UI is interpolated into it.
             lambda: fire_and_forget(
                 "rm -rf ~/.cache/event-sound-cache.tdb."
                 "$(uname -m).$(echo $LANG)", shell=True)),
            ("Make NYXUS system-wide default",
             "Same as the Apply button above — kept here for discoverability",
             "Apply",
             lambda: self._async(
                 ["set-system-default"],
                 "system-wide default applied")),
            ("Restore shipped defaults",
             "Theme=NYXUS, volume=80, all events enabled",
             "Reset",
             lambda: (self.standard_extra_reset(), self.rebuild())),
        ]


class CompositorPage(SectionPage):
    """Hyprland compositor — live reload + per-shard editing."""
    KEY = "compositor"
    STANDARD_KEYBIND_TOKENS = ["killactive", "fullscreen", "togglefloating",
                               "pseudo", "togglesplit"]
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("Edit hyprland.conf", "Main compositor config", "Edit",
         lambda: show_editor("~/.config/hypr/hyprland.conf", None,
                             title="hyprland.conf")),
        ("Reload Hyprland", "hyprctl reload", "Reload",
         lambda: fire_and_forget("hyprctl reload")),
        ("List config errors", "hyprctl configerrors", "Show",
         lambda: show_output(
             "Hyprland config errors", "hyprctl configerrors", None)),
    ]

    def build(self) -> None:
        st = _KIT.KitGroup(title="Compositor")
        self.add_group(st)
        ver = "not running"
        if have("hyprctl"):
            rc, out, _ = sh(["hyprctl", "version"], timeout=2)
            if rc == 0 and out:
                ver = out.splitlines()[0].strip()
        st.add(kv_row("Hyprland", ver))
        if have("hyprctl"):
            st.add(action_row(
                "Reload configuration",
                "Apply edits to hyprland.conf without logging out",
                "Reload",
                lambda: (fire_and_forget("hyprctl reload"),
                         self.toast("hyprctl reload sent")),
                css="nyx-pill-ok"))

        shards = _KIT.KitGroup(
            title="Config shards",
            note="Sourced by hyprland.conf from ~/.config/hypr/conf.d/")
        self.add_group(shards)
        confd = Path.home() / ".config/hypr/conf.d"
        listed = sorted(confd.glob("nyxus-hyprland-*.conf")) if confd.is_dir() else []
        if not listed:
            shards.add(empty_row("No shards found",
                                 "~/.config/hypr/conf.d/ is empty"))
        for p in listed:
            shards.add(action_row(
                p.name, "Edit this shard", "Open",
                lambda pp=p: open_terminal(f"${{EDITOR:-nano}} {pp}", None)))
        self.add_pill(status_pill("live" if have("hyprctl") else "offline",
                                  "ok" if have("hyprctl") else "warn"))


class LiveWallpaperPage(SectionPage):
    """mpvpaper-based living wallpaper toggle."""
    KEY = "livewallpaper"
    STANDARD_KEYBIND_TOKENS = []
    STANDARD_RESET_NS = ["livewallpaper"]
    STANDARD_ADVANCED = [
        ("Edit wallpaper.conf", "Default wall + mode", "Open",
         lambda: open_terminal(
             "${EDITOR:-nano} ~/.config/nyxus/wallpaper.conf", None)),
    ]

    def build(self) -> None:
        g = _KIT.KitGroup(
            title="Living wallpaper",
            note="Animated wallpaper via mpvpaper. Falls back to the "
                        "static alien wall when off.")
        self.add_group(g)
        if not have("nyxus-live-wallpaper"):
            g.add(empty_row("nyxus-live-wallpaper missing",
                            "Reinstall the nyxus-scripts package"))
        else:
            g.add(action_row(
                "Enable living wallpaper",
                "Start the animated background",
                "Enable",
                lambda: (fire_and_forget("nyxus-live-wallpaper off 2>/dev/null || true"),
                         self.toast("living wallpaper on")),
                css="nyx-pill-ok"))
            g.add(action_row(
                "Static wallpaper",
                "Stop animation; use the static alien wall",
                "Static",
                # shell=True: `||` fallback with a redirect. Literal.
                lambda: (fire_and_forget(
                    "nyxus-live-wallpaper off 2>/dev/null || "
                    "nyxus-wallpaper-autostart", shell=True),
                    self.toast("static wallpaper"))))
        self.add_pill(status_pill(
            "mpvpaper" if have("mpvpaper") else "static", "ok"))


class ScreenLockPage(SectionPage):
    """Hyprland lock screen (hyprlock) + idle-to-lock config."""
    KEY = "screenlock"
    STANDARD_KEYBIND_TOKENS = ["hyprlock", "lock-session", "loginctl"]
    STANDARD_RESET_NS = ["screenlock"]
    STANDARD_ADVANCED = [
        ("Edit hyprlock.conf", "Lock-screen layout + wallpaper", "Open",
         lambda: open_terminal(
             "${EDITOR:-nano} ~/.config/hypr/hyprlock.conf", None)),
        ("Edit hypridle.conf", "Idle → lock/suspend timings", "Open",
         lambda: open_terminal(
             "${EDITOR:-nano} ~/.config/hypr/hypridle.conf", None)),
    ]

    def build(self) -> None:
        g = _KIT.KitGroup(title="Lock screen")
        self.add_group(g)
        g.add(kv_row("hyprlock",
                     "installed" if have("hyprlock") else "missing"))
        g.add(kv_row("hypridle",
                     "installed" if have("hypridle") else "missing"))
        # `nyxus-lock-guard`, not `loginctl lock-session`. logind's route only
        # reaches the guard by way of hypridle's lock_cmd, so this button was
        # guarded only while hypridle happened to be running — and this page is
        # the one place that shows you hypridle STOPPED. Calling the guard
        # directly makes every lock route in the build literally guarded, which
        # is what WIP-114 asked for.
        if have("nyxus-lock-guard"):
            g.add(action_row(
                "Lock now", "nyxus-lock-guard", "Lock",
                lambda: fire_and_forget("nyxus-lock-guard"),
                css="nyx-pill-ok"))
        elif have("loginctl"):
            g.add(action_row(
                "Lock now", "loginctl lock-session", "Lock",
                lambda: fire_and_forget("loginctl lock-session"),
                css="nyx-pill-ok"))

        # ── While locked (WIP-419) ────────────────────────────────────────
        # Live Settings is GTK (`WIP-599`). QML `SetPageScreenlock.qml` already
        # writes these three top-level keys; LockNotes / LockMedia already
        # read them. This page is what Super+comma actually opens. Same keys,
        # same defaults. Do not nest under "screenlock" — Prefs.qml / the
        # store are flat.
        vis = _KIT.KitGroup(
            title="While locked",
            note="The same toasts as the desktop. Hiding contents still "
                 "shows that something arrived and which application it "
                 "came from. Media control is off by default — anyone at "
                 "a locked laptop can then pause or skip without the "
                 "password.")
        self.add_group(vis)
        _lp = load_prefs()

        def _lock_bool(key, default):
            v = _lp.get(key, default)
            return v is True or v == "true" or v == 1

        self._lock_notes = Adw.SwitchRow(
            title="Show notifications while locked",
            subtitle="Same toasts as the unlocked desktop")
        self._lock_notes.set_active(_lock_bool("lock_notifications", True))
        self._lock_notes.connect("notify::active", self._on_lock_notes)
        vis.add(self._lock_notes)

        self._lock_hide = Adw.SwitchRow(
            title="Hide their contents",
            subtitle="Shows that something arrived and which application "
                     "it came from, without the message itself")
        self._lock_hide.set_active(
            _lock_bool("lock_notifications_hide_body", False))
        self._lock_hide.set_sensitive(self._lock_notes.get_active())
        self._lock_hide.connect("notify::active", self._on_lock_hide)
        vis.add(self._lock_hide)

        self._lock_media = Adw.SwitchRow(
            title="Control music without unlocking",
            subtitle="Play, pause and skip from the lock screen")
        self._lock_media.set_active(
            _lock_bool("lock_media_control", False))
        self._lock_media.connect("notify::active", self._on_lock_media)
        vis.add(self._lock_media)

        # ── Living sky (weather) — WIP-147 (2026-08-08) ────────────────────
        # The lock screen paints live weather as its background (rain, sun,
        # snow, day/night) via nyxus-lock-weather, which reads
        # ~/.config/nyxus/weather.conf. Every feature gets a real setting
        # (the settings mandate), so this is that surface.
        _wconf = os.path.expanduser("~/.config/nyxus/weather.conf")

        def _read_wconf():
            loc, units = "", "C"
            try:
                for line in open(_wconf):
                    t = line.strip()
                    if t.startswith("NYX_WEATHER_LOC="):
                        loc = t.split("=", 1)[1].strip().strip('"')
                    elif t.startswith("NYX_WEATHER_UNITS="):
                        units = (t.split("=", 1)[1].strip().strip('"') or "C")
            except Exception:
                pass
            return loc, units

        def _write_wconf(loc, units):
            try:
                os.makedirs(os.path.dirname(_wconf), exist_ok=True)
                with open(_wconf, "w") as f:
                    f.write("# NYXUS living-sky lock weather (Settings)\n")
                    if loc:
                        f.write('NYX_WEATHER_LOC="%s"\n' % loc)
                    f.write("NYX_WEATHER_UNITS=%s\n" % units)
                fire_and_forget("nyxus-lock-weather update")
            except Exception as e:
                log.warning("weather.conf write: %s", e)

        lg = _KIT.KitGroup(
            title="Living sky",
            note="The lock screen shows live weather as its background "
                        "— rain, sun, snow, day and night.")
        self.add_group(lg)
        _loc, _units = _read_wconf()
        _locrow = Adw.EntryRow(title="Location")
        _locrow.set_text(_loc)
        lg.add(_locrow)
        _unitrow = Adw.ComboRow(title="Temperature units")
        _unitrow.set_model(Gtk.StringList.new(
            ["Celsius (°C)", "Fahrenheit (°F)"]))
        _unitrow.set_selected(1 if _units.upper().startswith("F") else 0)
        lg.add(_unitrow)

        def _save_weather(*_a):
            _write_wconf(_locrow.get_text().strip(),
                         "F" if _unitrow.get_selected() == 1 else "C")
        _locrow.connect("apply", _save_weather)
        _unitrow.connect("notify::selected", _save_weather)
        lg.add(action_row(
            "Refresh weather now",
            "Fetch the latest conditions for the lock screen", "Refresh",
            lambda: fire_and_forget("nyxus-lock-weather update")))

        self.add_pill(status_pill(
            "ready" if have("hyprlock") else "no hyprlock",
            "ok" if have("hyprlock") else "warn"))

    def _set_lock_key(self, key: str, value: bool) -> None:
        prefs = load_prefs()
        prefs[key] = bool(value)
        save_prefs(prefs)

    def _on_lock_notes(self, row: Adw.SwitchRow, _ps) -> None:
        on = bool(row.get_active())
        self._set_lock_key("lock_notifications", on)
        self._lock_hide.set_sensitive(on)

    def _on_lock_hide(self, row: Adw.SwitchRow, _ps) -> None:
        self._set_lock_key(
            "lock_notifications_hide_body", bool(row.get_active()))

    def _on_lock_media(self, row: Adw.SwitchRow, _ps) -> None:
        self._set_lock_key("lock_media_control", bool(row.get_active()))


class IdleSaverPage(SectionPage):
    """Screensaver preview + idle daemon status."""
    KEY = "idle"
    STANDARD_KEYBIND_TOKENS = []
    STANDARD_RESET_NS = ["idle"]
    STANDARD_ADVANCED = [
        ("Restart hypridle", "Reload the idle pipeline", "Restart",
         # shell=True: `;` plus a backgrounded subshell. Literal constant.
         lambda: fire_and_forget("pkill -x hypridle; (hypridle &)",
                                 shell=True)),
    ]

    # Timing choices offered for "Show screensaver after".
    _SAVER_CHOICES = [(60, "1 minute"), (120, "2 minutes"),
                      (300, "5 minutes"), (600, "10 minutes"),
                      (900, "15 minutes")]

    def build(self) -> None:
        p = hypridle_prefs()

        g = _KIT.KitGroup(
            title="Screensaver",
            note="Idle pipeline: dim → screensaver → lock → suspend "
                        "(hypridle).")
        self.add_group(g)

        rc, _, _ = sh(["pgrep", "-x", "hypridle"], timeout=2)
        armed = (rc == 0)
        g.add(kv_row("hypridle", "running" if armed else "stopped"))

        if have("nyxus-screensaver"):
            # The real control: on/off + when. Writes the shared hypridle prefs
            # and regenerates the conf through the same writer Power uses, so
            # the two pages can never disagree.
            self._saver = Adw.SwitchRow(
                title="Show the NYXUS screensaver when idle",
                subtitle="urban-alien saver over a dimmed screen")
            self._saver.set_active(bool(int(p.get("saver_on", 1))))
            self._saver.connect("notify::active", self._on_toggle)
            g.add(self._saver)

            self._after = Adw.ComboRow(
                title="Show screensaver after",
                subtitle="idle time before it appears")
            mdl = Gtk.StringList()
            for _, lbl in self._SAVER_CHOICES:
                mdl.append(lbl)
            self._after.set_model(mdl)
            cur = int(p.get("saver_secs", 300))
            idx = next((i for i, (s, _) in enumerate(self._SAVER_CHOICES)
                        if s == cur), 2)
            self._after.set_selected(idx)
            self._after.set_sensitive(bool(int(p.get("saver_on", 1))))
            self._after.connect("notify::selected", self._on_after)
            g.add(self._after)

            g.add(action_row(
                "Preview screensaver",
                "Launch the NYXUS screensaver now",
                "Preview",
                lambda: fire_and_forget("nyxus-screensaver"),
                css="nyx-pill-ok"))
        else:
            g.add(empty_row("nyxus-screensaver missing",
                            "Reinstall the nyxus-scripts package"))

        self.add_pill(status_pill("idle-armed" if armed else "no idle",
                                  "ok" if armed else "warn"))

    def _on_toggle(self, row: Adw.SwitchRow, _ps) -> None:
        prefs = load_prefs()
        prefs.setdefault("power", {})["saver_on"] = 1 if row.get_active() else 0
        save_prefs(prefs)
        if regenerate_hypridle():
            self._after.set_sensitive(row.get_active())
            self.toast("screensaver " + ("on" if row.get_active() else "off"))
        else:
            self.toast("could not update hypridle")

    def _on_after(self, row: Adw.ComboRow, _ps) -> None:
        secs = self._SAVER_CHOICES[row.get_selected()][0]
        prefs = load_prefs()
        prefs.setdefault("power", {})["saver_secs"] = secs
        save_prefs(prefs)
        self.toast("screensaver delay saved"
                   if regenerate_hypridle() else "could not update hypridle")


class AppSettingsPage(SectionPage):
    """One roster app's sub-section (SPEC §3.2).

    ONE class serves all nineteen: SectionPage is handed its SectionDef,
    so the page reads `section.key` ("app_calculator") and looks the rest
    up in nyxus_app_specs. Nineteen near-identical subclasses would be
    nineteen places to forget the same fix.

    Every control writes through on change. A preferences pane with an
    Apply button you can walk away from is a pane that lies about the
    state of the machine, and §3.2's own definition-of-done forbids
    "unmapped toggles".
    """

    STANDARD_KEYBIND_TOKENS: Optional[List[str]] = []
    STANDARD_RESET_NS: List[str] = []      # this page's store is app-prefs
    STANDARD_ADVANCED: List[Tuple[str, str, str, Callable[[], None]]] = []

    # ── identity ──────────────────────────────────────────────────────
    @property
    def app(self):
        """The AppSpec for this page, or None if the registry is absent."""
        if APP_SPECS is None:
            return None
        return APP_SPECS.app_for(self.section.key[len(NYXAPP_PREFIX):])

    @property
    def app_key(self) -> str:
        return self.section.key[len(NYXAPP_PREFIX):]

    # ── the store ─────────────────────────────────────────────────────
    def _values(self) -> dict:
        """Defaults, overlaid with whatever is actually stored.

        A settings file written by an older build must never leave a key
        unset — that is a KeyError in the middle of a redraw, and it is
        why the defaults go down first.
        """
        vals: dict = {}
        app = self.app
        if app is not None:
            vals.update(APP_SPECS.defaults_for(self.app_key))
        for _section, items in APP_UNIVERSAL_PREFS:
            for key, _label, _kind, default, _extra in items:
                vals[key] = default
        vals.update(app_load_prefs(self.app_key))
        return vals

    def _commit(self, key: str, value) -> None:
        vals = self._values()
        vals[key] = value
        app_save_prefs(self.app_key, vals)

    # ── rendering ─────────────────────────────────────────────────────
    def build(self) -> None:
        app = self.app
        if app is None or not HAS_APP_PREFS:
            grp = _KIT.KitGroup(
                title="Unavailable",
                note="nyxus_app_specs or nyxus_appkit could not be "
                            "imported, so this app's preferences cannot be "
                            "read or written. Nothing has been changed.")
            grp.add(empty_row(
                "The shared preference hook is missing",
                "Both are shipped in /opt/nyxus; check the install"))
            self.add_group(grp)
            return

        # Surface the Hyprland binds that actually launch THIS app, rather
        # than the empty "no feature-specific keybinds" row. Set on the
        # instance because SectionPage reads these class attributes in
        # _append_standard_footer, which runs immediately after build().
        # Three tokens because the Exec lines do not follow one rule —
        # `nyxus-calculator` but `nyxus files`.
        self.STANDARD_KEYBIND_TOKENS = [
            f"nyxus-{self.app_key}",
            f"nyxus {self.app_key}",
            app.title.lower(),
        ]

        values = self._values()

        # The app's own preferences, exactly as its own panel renders them.
        for section, items in app.spec:
            self.add_group(self._render_section(section, items, values))

        # The universal block — SPEC §3.2's "background permissions and
        # startup behaviour", which is the same four for every app and so
        # is declared once, in nyxus_appkit.UNIVERSAL_PREFS.
        for section, items in APP_UNIVERSAL_PREFS:
            self.add_group(self._render_section(
                section, items, values, universal=True))

        self.add_group(self._render_provenance())

    def _render_section(self, section: str, items, values: dict,
                        universal: bool = False) -> Adw.PreferencesGroup:
        desc = ("Applies to this app wherever it is launched from"
                if not universal else
                "How this app behaves in the background and at login")
        grp = _KIT.KitGroup(title=section, note=desc)
        for key, label, kind, default, extra in items:
            cur = values.get(key, default)
            if key == "autostart":
                row = self._autostart_row(label)
            elif kind == "bool":
                row = self._bool_row(key, label, bool(cur))
            elif kind == "int":
                row = self._int_row(key, label, cur, default, extra)
            elif kind == "choice":
                row = self._choice_row(key, label, cur, default, extra)
            else:
                row = self._text_row(key, label, cur)
            grp.add(row)
        return grp

    def _bool_row(self, key: str, label: str, cur: bool) -> Adw.SwitchRow:
        row = Adw.SwitchRow(title=label)
        row.set_active(cur)
        row.connect("notify::active",
                    lambda r, _p, k=key: self._commit(k, r.get_active()))
        return row

    def _int_row(self, key: str, label: str, cur, default,
                 extra) -> Adw.ActionRow:
        lo, hi, step = extra or (0, 100, 1)
        row = Adw.ActionRow(title=label)
        sb = Gtk.SpinButton.new_with_range(lo, hi, step)
        try:
            sb.set_value(float(cur if cur is not None else default))
        except (TypeError, ValueError):
            sb.set_value(float(default))
        sb.set_size_request(120, -1)
        sb.set_valign(Gtk.Align.CENTER)
        sb.connect("value-changed",
                   lambda s, k=key: self._commit(k, int(s.get_value())))
        row.add_suffix(sb)
        row.set_activatable_widget(sb)
        _no_scramble(sb)
        return row

    def _choice_row(self, key: str, label: str, cur, default,
                    extra) -> Adw.ComboRow:
        opts = list(extra or [])
        row = Adw.ComboRow(title=label)
        row.set_model(Gtk.StringList.new(opts))
        want = cur if cur in opts else default
        if want in opts:
            row.set_selected(opts.index(want))
        row.connect(
            "notify::selected",
            lambda r, _p, k=key, o=opts: self._commit(
                k, o[r.get_selected()] if 0 <= r.get_selected() < len(o)
                else o[0]))
        _no_scramble(row)
        return row

    def _text_row(self, key: str, label: str, cur) -> Adw.EntryRow:
        row = Adw.EntryRow(title=label)
        row.set_text(str(cur or ""))
        row.connect("changed",
                    lambda r, k=key: self._commit(k, r.get_text()))
        _no_scramble(row)
        return row

    def _autostart_row(self, label: str) -> Adw.SwitchRow:
        """Autostart is the one universal preference with a file behind it.

        The switch shows DISK truth — whether ~/.config/autostart actually
        holds an entry — because that file is what the session reads at
        login. Toggling writes both the file and the preference, and if
        the file write fails the switch goes back, so it can never show a
        state the machine is not in.
        """
        app = self.app
        title = app.title if app is not None else self.section.title
        row = Adw.SwitchRow(title=label)
        on_disk = autostart_enabled(self.app_key)
        row.set_active(on_disk)
        if on_disk != bool(self._values().get("autostart", False)):
            # Disk wins, and the stored preference is corrected so the
            # app's own panel agrees with this page on the next open.
            self._commit("autostart", on_disk)

        def _toggled(r, _p) -> None:
            want = r.get_active()
            ok, msg = set_autostart(self.app_key, title, want)
            if ok:
                self._commit("autostart", want)
                self.toast(f"{title}: {msg}")
            else:
                self.toast(f"{title}: {msg}")
                r.handler_block_by_func(_toggled)
                r.set_active(not want)
                r.handler_unblock_by_func(_toggled)

        row.connect("notify::active", _toggled)
        return row

    def _render_provenance(self) -> Adw.PreferencesGroup:
        """Say where these values live and who else reads them.

        AGENTS.md: a passing gate is not a running system. Somebody
        debugging "I changed it and nothing happened" should be able to
        read the file path off the page rather than guess it.
        """
        app = self.app
        grp = _KIT.KitGroup(
            title="Where these live",
            note="This page and the app's own settings panel "
                        "(Ctrl+, inside the app) are two views of one "
                        "file. Change a value in either and the other "
                        "shows it.")
        grp.add(kv_row("Preferences file", str(APP_PREFS_FILE),
                       f"Stored under the key “{self.app_key}”"))
        entry = find_desktop_entry(app.title) if app is not None else None
        grp.add(kv_row(
            "Launcher entry",
            str(entry) if entry is not None else "not found",
            "Copied into ~/.config/autostart when autostart is on"))
        return grp

    def standard_extra_reset(self) -> None:
        """Reset for this page means this app's block, and its autostart
        entry — not the Settings prefs file that make_reset_group wipes.
        Overriding this (rather than declaring STANDARD_RESET_NS) is what
        makes the Reset group appear and act on the right store."""
        app = self.app
        title = app.title if app is not None else self.section.title
        app_save_prefs(self.app_key, {})
        set_autostart(self.app_key, title, False)

    def standard_advanced_rows(self):
        rows: List[Tuple[str, str, str, Callable[[], None]]] = [
            ("Open the app's own settings panel",
             "Every NYXUS app has the same panel on Ctrl+, — it reads and "
             "writes exactly these values",
             "How", lambda: self.toast(
                 "Open the app, then press Ctrl+, (Calendar and Notes use "
                 "their own panel on the same keys)")),
            ("Reveal the preferences file",
             str(APP_PREFS_FILE),
             "Copy path", lambda: self._copy_path(str(APP_PREFS_FILE))),
        ]
        return rows

    def _copy_path(self, text: str) -> None:
        try:
            Gdk.Display.get_default().get_clipboard().set(text)
            self.toast("path copied")
        except Exception as e:
            log.warning("copy path: %s", e)
            self.toast("could not copy the path")
