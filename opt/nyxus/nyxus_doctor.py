#!/usr/bin/env python3
"""
NYXUS doctor — health checks for the CURRENT stack (TRK-1231, 2026-08-22).

    nyxus doctor              every check, OK / WARN / FAIL, one-line fix each
    nyxus doctor --json       the same as JSON (Settings ▸ System ▸ Health)
    nyxus doctor --report     write ~/Downloads/nyxus-report-<date>.tar.gz
    nyxus doctor --fast       skip the slow checks (pacman -Qu)
    nyxus doctor --drift      the OTHER question — where this machine differs
                              from what the build ships (nyxus_doctor_drift.py;
                              --all / --fix / --home DIR are passed through)
    nyxus doctor --settings   a THIRD question — which settings differ from
                              shipped defaults, and which features that
                              switches off (nyxus_doctor_settings.py, TRK-3596;
                              --all / --home DIR are passed through)

What it checks, and why these and not the 2026-05 list:

  The previous doctor probed dunst, swww, rofi, the graffiti cache and a
  ~/.nyxus script set — a desktop this build stopped shipping on 2026-08-03
  (Quickshell, not eww; no dunst; no rofi; no swww). Every one of those rows
  was WARN on a healthy machine, which is a doctor nobody reads. This one
  asks the questions that decide whether the desktop WORKS today:

    portals      xdg-desktop-portal + the hyprland and gtk backends running,
                 a portals.conf present (file pickers, screen share, open-with)
    keyring      gnome-keyring-daemon running and org.freedesktop.secrets on
                 the session bus (browser / Wi-Fi passwords)
    polkit       an authentication agent running (the password dialog)
    cliphist     both wl-paste watchers (clipboard history, text + image)
    user units   every unit /etc/skel enables is enabled here and not failed —
                 the expected set is READ from the skel's *.wants/, never typed
    audio        pipewire + wireplumber active
    network      NetworkManager active, nmcli answers
    greetd       /etc/greetd/config.toml: a default_session whose command
                 exists, and no [initial_session] (gate 13q14's rule)
    shell        nyxus-shell-supervisor and the qs process alive
    compositor   hyprctl answers
    disk         / and $HOME free space
    restore-points on-disk restore points (nyxus-restore-point, fallback snapper)
    backup       off-disk backup status (nyxus-backup + legacy last.json stamps)
    snapper      a root config exists (rollback is possible)
    update-check what the self-check recorded after the last update; an
                 update that was rolled back is settled and never a FAIL
    time         NTP synchronised
    updates      pending pacman updates (skipped with --fast)
    chrome       nyxus_chrome.py present (apps draw styled)

Each check is (level, name, detail, fix). Exit 0 when nothing FAILs, 1 when
something does. Nothing here calls the network and nothing needs root —
WIP-254's rule stands: the doctor diagnoses THIS machine.

--report bundles: checks (json + text), `nyxus-status --json`, journal tail
for the nyxus-* user units and the current boot, a hardware summary,
/etc/nyxus-build + /etc/os-release, and ~/.config/nyxus/settings.json with
any key that looks like a secret replaced by "[stripped]".
"""
from __future__ import annotations
import argparse, glob, io, json, os, re, shutil, stat, subprocess, sys, tarfile, time
from datetime import datetime
from pathlib import Path

# WIP-675's rule, now that this file IMPORTS a sibling module: CPython drops
# __pycache__ beside the source it imports, `airootfs/` is copied wholesale
# into the image, and verify-profile 13q33 fails on stray bytecode. Running
# `--drift` out of the airootfs copy seeded exactly that, once, before this
# line existed. Set before any import of ours, or it is set too late.
sys.dont_write_bytecode = True

HOME = Path.home()
SKEL_UNITS = Path("/etc/skel/.config/systemd/user")
USER_UNITS = HOME / ".config/systemd/user"
SETTINGS_JSON = HOME / ".config/nyxus/settings.json"
UPDATE_VERDICT = Path("/var/lib/nyxus/update/last.json")    # written by nyxus-selfcheck
SYSTEM_BACKUP_STAMP = Path("/var/lib/nyxus/backup/last.json")
BACKUP_STALE_DAYS = 3                                       # matches bin/nyxus-backup MISSED_DAYS & Condition.qml

# Plain ANSI, no palette import: this prints to a terminal, the Health page
# paints the levels with Theme tokens, and a python file is not a place for
# a colour (13q4 / 13q11).
GREEN, YELLOW, RED, BOLD, DIM, RESET = ("\033[1;32m", "\033[1;33m", "\033[1;31m",
                                        "\033[1m", "\033[2m", "\033[0m")

results: list[dict] = []


def add(level: str, name: str, detail: str = "", fix: str = "",
        if_ignored: str = "", service: bool = False) -> None:
    results.append({
        "level": level, "name": name, "detail": detail, "fix": fix,
        "if_ignored": if_ignored, "service": bool(service),
    })


def have(cmd: str) -> bool:
    return shutil.which(cmd) is not None


def sh(cmd, timeout=6):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return r.returncode, (r.stdout or ""), (r.stderr or "")
    except FileNotFoundError:
        return 127, "", f"{cmd[0]}: not found"
    except subprocess.TimeoutExpired:
        return 124, "", f"{cmd[0]}: timed out"


def procs() -> list[tuple[int, str]]:
    uid = os.getuid()
    out = []
    for d in os.listdir("/proc"):
        if not d.isdigit():
            continue
        pid = int(d)
        try:
            if os.stat(f"/proc/{pid}").st_uid != uid:
                continue
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                cmd = f.read().replace(b"\0", b" ").decode(errors="replace").strip()
        except Exception:
            continue
        if cmd:
            out.append((pid, cmd))
    return out


_PROCS: list[tuple[int, str]] | None = None


def pgrep(rx: str) -> list[int]:
    global _PROCS
    if _PROCS is None:
        _PROCS = procs()
    r = re.compile(rx)
    me = os.getpid()
    return [pid for pid, cmd in _PROCS if pid != me and r.search(cmd)
            and not re.match(r"^(/bin/|/usr/bin/)?(sh|bash|dash) -c ", cmd)]


def user_unit_state(unit: str) -> tuple[str, str]:
    rc, out, _ = sh(["systemctl", "--user", "show", unit, "-p", "ActiveState,UnitFileState,LoadState"])
    d = dict(l.split("=", 1) for l in out.splitlines() if "=" in l)
    return d.get("ActiveState", "unknown"), d.get("UnitFileState", d.get("LoadState", "unknown"))


# ── checks ──────────────────────────────────────────────────────────────
def check_compositor() -> None:
    if not have("hyprctl"):
        add("fail", "compositor", "hyprctl is not on PATH",
            "install hyprland; this desktop is Hyprland")
        return
    rc, out, _ = sh(["hyprctl", "version"])
    if rc != 0:
        add("fail", "compositor", "Hyprland is not answering (no socket)",
            "log out and back in; if the greeter loops, pick Safe session")
        return
    first = (out.splitlines() or ["?"])[0].replace("Hyprland ", "").split(" built")[0]
    add("ok", "compositor", f"Hyprland {first}")


def check_shell() -> None:
    sup = pgrep(r"nyxus-shell-supervisor")
    qs = pgrep(r"(^|/)(qs|quickshell)(\s|$)")
    if qs and sup:
        add("ok", "shell", f"Quickshell pid {qs[0]} under the supervisor (pid {sup[0]})")
    elif qs:
        add("warn", "shell", f"Quickshell pid {qs[0]} is running WITHOUT the supervisor",
            "a crash will not be caught: log out and in, or run `nyxus-shell-supervisor qs`")
    else:
        add("fail", "shell", "no Quickshell process — no taskbar, no Start, no Settings",
            "run `nyxus-shell-supervisor qs` from a terminal (Super+Return) or log out and in")


def check_portals() -> None:
    main = pgrep(r"(^|/)xdg-desktop-portal(\s|$)")
    hl = pgrep(r"xdg-desktop-portal-hyprland")
    gtk = pgrep(r"xdg-desktop-portal-gtk")
    if main:
        add("ok", "portal", f"xdg-desktop-portal pid {main[0]}")
    else:
        add("fail", "portal", "xdg-desktop-portal is not running — file pickers, screen share and open-with will hang",
            "systemctl --user restart xdg-desktop-portal; check `dbus-update-activation-environment` ran at login")
    if hl:
        add("ok", "portal-hyprland", f"hyprland backend pid {hl[0]} (screenshot, screencast)")
    else:
        add("warn", "portal-hyprland", "xdg-desktop-portal-hyprland is not running — screen share and the screenshot portal fall back or fail",
            "systemctl --user restart xdg-desktop-portal-hyprland (it starts on first use; a WARN before any app asked is normal)")
    if gtk:
        add("ok", "portal-gtk", f"gtk backend pid {gtk[0]} (file chooser, open URI, settings)")
    else:
        add("warn", "portal-gtk", "xdg-desktop-portal-gtk is not running — file dialogs from portal apps will not appear",
            "systemctl --user restart xdg-desktop-portal-gtk (also activates on first use)")
    confs = []
    for d in (HOME / ".config/xdg-desktop-portal", Path("/etc/xdg/xdg-desktop-portal"),
              Path("/etc/xdg-desktop-portal"), Path("/usr/share/xdg-desktop-portal")):
        confs += glob.glob(str(d / "*portals.conf")) + glob.glob(str(d / "portals.conf"))
    confs = sorted(set(confs))
    if confs:
        add("ok", "portals.conf", "; ".join(confs))
    else:
        add("warn", "portals.conf", "no portals.conf anywhere — which backend serves which interface is the package default, not this build's",
            "ship /usr/share/xdg-desktop-portal/hyprland-portals.conf (TRK-1202) or write ~/.config/xdg-desktop-portal/portals.conf")


def check_keyring() -> None:
    kr = pgrep(r"gnome-keyring-daemon")
    if kr:
        add("ok", "keyring", f"gnome-keyring-daemon pid {kr[0]}")
    else:
        add("warn", "keyring", "gnome-keyring-daemon is not running — browsers and Wi-Fi will ask for passwords every time",
            "gnome-keyring-daemon --start --components=secrets (the session's exec-once does this)")
    if have("busctl"):
        rc, out, _ = sh(["busctl", "--user", "--no-pager", "list"])
        if rc == 0 and "org.freedesktop.secrets" in out:
            add("ok", "secret-service", "org.freedesktop.secrets is on the session bus")
        elif rc == 0:
            add("warn", "secret-service", "org.freedesktop.secrets is NOT on the session bus — apps cannot store secrets",
                "start the keyring, then `busctl --user list | grep secrets`")
        else:
            add("warn", "secret-service", "busctl could not list the session bus", "is DBUS_SESSION_BUS_ADDRESS set in this shell?")
    else:
        add("warn", "secret-service", "busctl missing — cannot see the bus", "install systemd (busctl)")


def check_polkit() -> None:
    agent = pgrep(r"hyprpolkitagent|polkit-gnome-authentication-agent|lxqt-policykit-agent|polkit-kde-authentication-agent")
    if agent:
        add("ok", "polkit-agent", f"authentication agent pid {agent[0]}")
    else:
        st, _ = user_unit_state("hyprpolkitagent.service")
        add("fail", "polkit-agent", f"no PolicyKit agent is running (hyprpolkitagent.service is {st}) — anything that needs root will fail silently",
            "systemctl --user start hyprpolkitagent.service")


def check_cliphist() -> None:
    # the session starts `wl-paste --watch nyxus-clipboard store` (conf.d/nyxus-services.conf); by hand it is `cliphist store`
    t = pgrep(r"wl-paste .*--type text .*(cliphist|nyxus-clipboard) store")
    i = pgrep(r"wl-paste .*--type image .*(cliphist|nyxus-clipboard) store")
    state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local" / "state")
    if t and i:
        add("ok", "cliphist", f"text watcher pid {t[0]}, image watcher pid {i[0]}")
    elif t or i:
        add("warn", "cliphist", f"only the {'text' if t else 'image'} watcher is running — history is half-kept",
            "nyxus-clipboard restart")
    elif (state / "nyxus" / "clipboard-paused").exists():
        add("ok", "cliphist", "paused: you switched clipboard history off in the Clipboard app or the side panel")
    else:
        add("warn", "cliphist", "no clipboard watcher — Super+V history will be empty", "nyxus-clipboard watch")


def expected_units() -> list[str]:
    """The units the skel enables: read from /etc/skel's *.wants/ symlinks."""
    out = set()
    for wants in glob.glob(str(SKEL_UNITS / "*.wants")):
        for p in glob.glob(os.path.join(wants, "nyxus-*")):
            out.add(os.path.basename(p))
    if not out:
        # A machine without a skel seed (a preview HOME, a developer box): fall
        # back to what this user's own wants/ links, so the check still reads
        # something rather than printing green on an empty set.
        for wants in glob.glob(str(USER_UNITS / "*.wants")):
            for p in glob.glob(os.path.join(wants, "nyxus-*")):
                out.add(os.path.basename(p))
    return sorted(out)


def check_user_units() -> None:
    exp = expected_units()
    if not exp:
        add("warn", "user-units", "no nyxus-* unit is enabled by /etc/skel or ~/.config — nothing to compare against",
            "on an installed system /etc/skel/.config/systemd/user/*.wants/ lists them")
        return
    bad = []
    off = []
    for u in exp:
        st, en = user_unit_state(u)
        if st == "failed":
            bad.append(u)
        elif en in ("disabled", "masked", "not-found"):
            off.append(f"{u} ({en})")
    if bad:
        add("fail", "user-units", f"{len(bad)} failed: {', '.join(bad)}",
            f"journalctl --user -u {bad[0]} -n 50; then systemctl --user restart {bad[0]}")
    elif off:
        add("warn", "user-units", f"{len(exp)} expected; off: {', '.join(off)}",
            "Settings ▸ System ▸ Health has the switches, or `nyxus status --on <unit>`")
    else:
        add("ok", "user-units", f"all {len(exp)} units the build enables are enabled and not failed")


def check_audio() -> None:
    pw, _ = user_unit_state("pipewire.service")
    wp, _ = user_unit_state("wireplumber.service")
    if pw == "active" and wp == "active":
        add("ok", "audio", "pipewire + wireplumber active")
    else:
        add("fail" if pw != "active" else "warn", "audio",
            f"pipewire {pw}, wireplumber {wp}",
            "systemctl --user restart pipewire wireplumber pipewire-pulse")


def check_network() -> None:
    rc, out, _ = sh(["systemctl", "is-active", "NetworkManager"])
    st = out.strip() or "unknown"
    if st == "active":
        rc2, out2, _ = sh(["nmcli", "-t", "-f", "STATE,CONNECTIVITY", "general"]) if have("nmcli") else (1, "", "")
        add("ok", "network", "NetworkManager active" + (f" · {out2.strip()}" if rc2 == 0 and out2.strip() else ""))
    else:
        add("fail", "network", f"NetworkManager is {st} — Wi-Fi and Ethernet have no manager",
            "sudo systemctl enable --now NetworkManager",
            if_ignored="nothing on this machine will reach the internet until a manager is running",
            service=True)


def check_greetd() -> None:
    cfg = Path("/etc/greetd/config.toml")
    if not cfg.is_file():
        add("warn", "greetd", "/etc/greetd/config.toml is missing (a preview session, or not this build's login path)",
            "the build ships it; on an install `pacman -Qo /etc/greetd/config.toml`")
        return
    try:
        txt = cfg.read_text(errors="ignore")
    except Exception as e:
        add("warn", "greetd", f"config.toml unreadable ({e})", "sudo chmod 644 /etc/greetd/config.toml")
        return
    body = "\n".join(l for l in txt.splitlines() if not l.lstrip().startswith("#"))
    problems = []
    if "[default_session]" not in body:
        problems.append("no [default_session]")
    m = re.search(r'^\s*command\s*=\s*"([^"]+)"', body, re.M)
    if not m:
        problems.append("no command= under default_session")
    else:
        exe = m.group(1).split()[0]
        if not (Path(exe).is_file() or shutil.which(exe)):
            problems.append(f"command {exe} does not exist")
    if re.search(r"^\s*\[initial_session\]", body, re.M):
        problems.append("[initial_session] present — the greeter is bypassed (13q14)")
    if problems:
        add("fail", "greetd", "; ".join(problems), "fix /etc/greetd/config.toml — see the comment block in the shipped file")
    else:
        add("ok", "greetd", f"default_session → {m.group(1)}; no initial_session")


def check_disk() -> None:
    for label, p in (("/", Path("/")), ("home", HOME)):
        try:
            st = os.statvfs(p)
        except Exception:
            continue
        free = st.f_bavail * st.f_frsize
        total = st.f_blocks * st.f_frsize or 1
        pct = 100.0 * free / total
        gib = free / 2**30
        det = f"{gib:.1f} GiB free ({pct:.0f}%) on {p}"
        if pct < 2 or gib < 0.5:
            add("fail", f"disk {label}", det,
                "free space now: empty Trash, `nyxus-trash-tidy`, `sudo pacman -Sc`, snapper cleanup",
                if_ignored="updates, snapshots and logs will fail; the session can freeze when / fills",
                service=True)
        elif pct < 10 or gib < 2:
            add("warn", f"disk {label}", det,
                "Settings ▸ Storage; `sudo pacman -Sc`; `snapper cleanup number`",
                if_ignored="the disk will keep filling until writes fail; tidy now while there is room",
                service=True)
        else:
            add("ok", f"disk {label}", det)


def check_snapper() -> None:
    cfgs = glob.glob("/etc/snapper/configs/*")
    if cfgs:
        add("ok", "snapper", "configs: " + ", ".join(os.path.basename(c) for c in cfgs))
    elif have("snapper"):
        add("warn", "snapper", "snapper is installed but has no config — no rollback before updates",
            "sudo snapper -c root create-config /  (the installer does this on btrfs)",
            if_ignored="a bad update cannot be rolled back from a snapshot",
            service=True)
    else:
        add("warn", "snapper", "snapper is not installed — no snapshots, no rollback",
            "sudo pacman -S snapper snap-pac",
            if_ignored="a bad update cannot be rolled back from a snapshot",
            service=True)


def check_time() -> None:
    if not have("timedatectl"):
        add("warn", "time-sync", "timedatectl missing", "")
        return
    rc, out, _ = sh(["timedatectl", "show", "-p", "NTPSynchronized", "-p", "NTP", "--value"])
    vals = [v.strip() for v in out.splitlines()]
    synced = "yes" in vals
    ntp_on = len(vals) > 1 and vals[1] == "yes"
    if synced:
        add("ok", "time-sync", "clock is NTP-synchronised")
    elif ntp_on:
        add("warn", "time-sync", "NTP is on but the clock has not synchronised yet", "wait for a network; `timedatectl timesync-status`")
    else:
        add("warn", "time-sync", "NTP is off — the clock will drift and TLS will start failing",
            "sudo timedatectl set-ntp true",
            if_ignored="HTTPS and package signatures start failing as the clock drifts",
            service=True)


def check_pacman(fast: bool) -> None:
    if not have("pacman"):
        return
    rc, out, _ = sh(["pacman", "-Q"])
    n = len(out.splitlines()) if rc == 0 else 0
    if fast:
        add("ok", "packages", f"{n:,} installed (update check skipped: --fast)")
        return
    rc, out, _ = sh(["pacman", "-Qu"], timeout=15)
    upd = len(out.splitlines()) if rc == 0 and out else 0
    if upd > 50:
        add("warn", "packages", f"{n:,} installed, {upd} updates waiting",
            "Settings ▸ Updates, or `sudo pacman -Syu`",
            if_ignored="security fixes stay unapplied; the longer the queue, the worse the next upgrade",
            service=True)
    else:
        add("ok", "packages", f"{n:,} installed, {upd} updates waiting")


def check_chrome() -> None:
    for d in (Path(os.environ.get("NYXUS_APP_DIR", "/opt/nyxus")), Path("/opt/nyxus"), HOME / ".nyxus"):
        p = d / "nyxus_chrome.py"
        if p.is_file() and p.stat().st_size > 1024:
            add("ok", "app chrome", f"nyxus_chrome.py present · {p}")
            return
    add("fail", "app chrome", "nyxus_chrome.py not found in /opt/nyxus or ~/.nyxus — apps fall back to unstyled windows",
        "run `nyxus-recover reinstall` to restore /opt/nyxus — `nyxus-bootstrap` reseeds ~/.nyxus")


def check_memory() -> None:
    """RAM pressure from /proc/meminfo. Missing file is unavailable, never 0%."""
    p = Path("/proc/meminfo")
    if not p.is_file():
        add("warn", "memory", "unavailable — /proc/meminfo unreadable",
            "", if_ignored="", service=True)
        return
    d = {}
    for line in p.read_text().splitlines():
        bits = line.split()
        if len(bits) >= 2:
            d[bits[0].rstrip(":")] = int(bits[1])
    total = d.get("MemTotal") or 0
    avail = d.get("MemAvailable")
    if total <= 0 or avail is None:
        add("warn", "memory", "unavailable — MemTotal/MemAvailable missing",
            "", service=True)
        return
    used_pct = 100.0 * (total - avail) / total
    det = f"{avail / 1024:.0f} MiB available of {total / 1024:.0f} MiB ({used_pct:.0f}% in use)"
    psi = Path("/proc/pressure/memory")
    some = ""
    if psi.is_file():
        try:
            first = psi.read_text().splitlines()[0]
            m = re.search(r"avg10=([0-9.]+)", first)
            if m:
                some = f" · PSI avg10 {m.group(1)}"
        except Exception:
            pass
    if used_pct >= 95 or (avail < 128 * 1024 and total > 256 * 1024):
        add("fail", "memory", det + some,
            "close heavy apps; Settings ▸ Health for what is using RAM",
            if_ignored="the kernel will start killing processes (the shell can vanish under OOM)",
            service=True)
    elif used_pct >= 85:
        add("warn", "memory", det + some,
            "close unused windows before opening more",
            if_ignored="the next large app may stall or get killed",
            service=True)
    else:
        add("ok", "memory", det + some)


def check_nic() -> None:
    """Carrier from sysfs operstate. No ifaces → unavailable, not '0 down'."""
    n = 0
    up = 0
    names = []
    for d in sorted(Path("/sys/class/net").glob("*")):
        name = d.name
        if name == "lo" or name.startswith(("veth", "docker", "br-", "virbr")):
            continue
        n += 1
        try:
            st = (d / "operstate").read_text().strip()
        except Exception:
            st = "unknown"
        names.append(f"{name}={st}")
        if st == "up":
            up += 1
    if n == 0:
        add("warn", "nic", "unavailable — no non-loopback interface in sysfs",
            "", service=True)
        return
    det = f"{up}/{n} up · " + ", ".join(names)
    if up == 0:
        add("fail", "nic", det,
            "plug Ethernet or enable Wi-Fi in Settings ▸ Network",
            if_ignored="updates, portals that need the net, and time-sync stay stuck",
            service=True)
    else:
        add("ok", "nic", det)


def check_thermal() -> None:
    hottest = None
    src = ""
    for f in glob.glob("/sys/class/hwmon/hwmon*/temp*_input"):
        try:
            v = int(Path(f).read_text().strip())
        except Exception:
            continue
        if 15000 <= v <= 120000 and (hottest is None or v > hottest):
            hottest = v
            src = f
    if hottest is None:
        add("warn", "thermal", "unavailable — no readable hwmon temp*_input in 15–120 °C",
            "", service=True)
        return
    c = round(hottest / 1000)
    det = f"{c} °C hottest ({src})"
    if c >= 95:
        add("fail", "thermal", det,
            "let the machine cool; check fans in System Monitor",
            if_ignored="the CPU will throttle, then shut down to protect itself",
            service=True)
    elif c >= 80:
        add("warn", "thermal", det,
            "keep vents clear; System Monitor shows the trend",
            if_ignored="sustained heat shortens hardware life and drops clocks",
            service=True)
    else:
        add("ok", "thermal", det)


def check_smart() -> None:
    if not have("smartctl"):
        add("warn", "smart", "unavailable — smartctl is not on PATH",
            "install smartmontools if you want disk SMART on this page",
            service=True)
        return
    rc, out, err = sh(["smartctl", "--scan-open"], timeout=8)
    if rc != 0 and not out.strip():
        add("warn", "smart", "unavailable — smartctl --scan-open did not list a disk"
            + (f" ({err.strip().splitlines()[0]})" if err.strip() else ""),
            "root is often required for SMART; this doctor stays unprivileged",
            service=True)
        return
    lines = [l for l in out.splitlines() if l.strip() and not l.strip().startswith("#")]
    if not lines:
        add("warn", "smart", "unavailable — no devices from smartctl --scan-open",
            "", service=True)
        return
    failed = []
    ok_n = 0
    skipped = 0
    for line in lines[:8]:
        dev = line.split()[0]
        r2, o2, e2 = sh(["smartctl", "-H", "--nocheck=standby", dev], timeout=8)
        blob = (o2 + e2).lower()
        if "permission denied" in blob or r2 in (1, 2) and "unable to" in blob:
            skipped += 1
            continue
        if "passed" in blob:
            ok_n += 1
        elif "failed" in blob or "failing" in blob:
            failed.append(dev)
        else:
            skipped += 1
    if failed:
        add("fail", "smart", "FAILED: " + ", ".join(failed),
            "copy off this disk now; do not wait for a bake",
            if_ignored="the disk can die without another warning",
            service=True)
    elif ok_n:
        extra = f" · {skipped} unread (need root or sleeping)" if skipped else ""
        add("ok", "smart", f"{ok_n} disk(s) reported PASSED{extra}")
    else:
        add("warn", "smart",
            f"unavailable — {len(lines)} device(s) listed, none readable without root",
            "run `sudo smartctl -H <disk>` in a terminal if you need the health bit",
            service=True)


_PERM_ERR_MARKERS = (
    "no permissions", "permission denied", "operation not permitted",
    "access denied", "eacces", "eperm",
)


def _is_perm_error(text: str) -> bool:
    low = (text or "").lower()
    return any(m in low for m in _PERM_ERR_MARKERS)


def _parse_when_ts(when) -> float | None:
    if isinstance(when, (int, float)) and not isinstance(when, bool):
        return float(when) if when > 0 else None
    s = str(when or "").strip()
    if not s:
        return None
    if re.fullmatch(r"\d+(?:\.\d+)?", s):
        val = float(s)
        return val if val > 0 else None
    try:
        return datetime.fromisoformat(s).timestamp()
    except (ValueError, OSError, OverflowError):
        return None


def _fmt_age(age_sec: float | None) -> str:
    if age_sec is None or age_sec < 0:
        return ""
    if age_sec < 60:
        return "just now"
    if age_sec < 3600:
        return f"{int(age_sec // 60)}m ago"
    if age_sec < 86400:
        return f"{int(age_sec // 3600)}h ago"
    days = int(age_sec // 86400)
    return "1 day ago" if days == 1 else f"{days} days ago"


def _parse_snapper_rows(out: str) -> list[str]:
    lines = out.splitlines()
    start = 2
    for idx, ln in enumerate(lines[:4]):
        if re.match(r"^\s*-+\+-+", ln):
            start = idx + 1
            break
    rows = []
    for ln in lines[start:]:
        s = ln.strip()
        if not s:
            continue
        first_col = s.split("|", 1)[0].strip()
        if first_col == "0":
            continue
        rows.append(s)
    return rows


def check_restore_points() -> None:
    """On-disk restore points (local rollback). Prefers nyxus-restore-point (no root)."""
    if have("nyxus-restore-point"):
        rc, out, err = sh(["nyxus-restore-point", "list", "--json"], timeout=8)
        data = None
        if out.strip():
            try:
                parsed = json.loads(out)
                if isinstance(parsed, dict):
                    data = parsed
            except ValueError:
                data = None
        if data is not None:
            points = [p for p in (data.get("points") or []) if isinstance(p, dict)]
            root_err = str(data.get("root_error") or "").strip()
            ok_flag = data.get("ok")
            if ok_flag is False or (rc != 0 and not points):
                why = root_err or ((err or out).strip().splitlines() or [f"exit {rc}"])[0][:120]
                extra = f" ({len(points)} home point(s) visible)" if points else ""
                if _is_perm_error(why):
                    add("warn", "restore-points",
                        f"unavailable — could not look at restore points without root ({why}){extra}",
                        "run `nyxus-restore-point doctor` or check permissions on /.snapshots",
                        service=True)
                else:
                    add("warn", "restore-points",
                        f"unavailable — could not look at restore points ({why}){extra}",
                        "Settings ▸ Recovery or run `nyxus-restore-point doctor`",
                        service=True)
                return
            if points:
                root_pts = [p for p in points if p.get("config") == "root"]
                home_pts = [p for p in points if p.get("config") == "home"]
                newest = max(points, key=lambda p: (int(p.get("ts") or 0), int(p.get("num") or 0)))
                ts = _parse_when_ts(newest.get("ts"))
                if ts is None:
                    ts = _parse_when_ts(newest.get("date"))
                age = _fmt_age(time.time() - ts) if ts is not None else ""
                date_s = str(newest.get("date") or "").strip()
                latest = f"{date_s} ({age})" if (date_s and age) else (date_s or age)
                if root_pts and home_pts:
                    count_s = f"{len(points)} restore points ({len(root_pts)} system, {len(home_pts)} home)"
                elif root_pts:
                    count_s = f"{len(root_pts)} system restore point" + ("" if len(root_pts) == 1 else "s")
                elif home_pts:
                    count_s = f"{len(home_pts)} home restore point" + ("" if len(home_pts) == 1 else "s")
                else:
                    count_s = f"{len(points)} restore point" + ("" if len(points) == 1 else "s")
                detail = f"{count_s} · latest {latest}" if latest else count_s
                add("ok", "restore-points", detail)
                return
            add("warn", "restore-points", "0 on-disk restore points recorded",
                "Settings ▸ Recovery or run `nyxus-restore-point create`",
                if_ignored="a bad update has no local restore point to roll back to",
                service=True)
            return
        blob = (err or out).strip()
        why = (blob.splitlines() or [f"exit {rc}"])[0][:120]
        if _is_perm_error(out + "\n" + err):
            add("warn", "restore-points",
                f"unavailable — could not look at restore points without root ({why})",
                "run `nyxus-restore-point doctor` or check permissions on /.snapshots",
                service=True)
        else:
            add("warn", "restore-points",
                f"unavailable — could not look at restore points ({why})",
                "run `nyxus-restore-point doctor` to check the recovery setup",
                service=True)
        return

    if have("snapper"):
        rc, out, err = sh(["snapper", "list"], timeout=8)
        if rc == 0:
            rows = _parse_snapper_rows(out)
            if rows:
                add("ok", "restore-points",
                    f"{len(rows)} on-disk snapshot(s) via snapper · last: {rows[-1][:80]}")
            else:
                add("warn", "restore-points", "0 on-disk restore points listed by snapper",
                    "Settings ▸ Recovery or create a snapshot before updating",
                    if_ignored="a bad update has no local restore point to roll back to",
                    service=True)
            return
        blob = (err or out).strip()
        why = (blob.splitlines() or [f"exit {rc}"])[0][:120]
        if _is_perm_error(out + "\n" + err):
            add("warn", "restore-points",
                f"unavailable — could not look without root (snapper: {why})",
                "install nyxus-restore-point (reads /.snapshots without root) or run `sudo snapper list`",
                service=True)
        else:
            add("warn", "restore-points",
                f"unavailable — could not look via snapper ({why})",
                "Settings ▸ Recovery or check snapper configuration",
                service=True)
        return

    add("warn", "restore-points",
        "unavailable — neither nyxus-restore-point nor snapper is on PATH",
        "Settings ▸ Recovery or install nyxus-tools / snapper for on-disk restore points",
        service=True)


def _report_backup_run(last_run: dict, timer_enabled: bool | None) -> None:
    ok_val = last_run.get("ok")
    when = str(last_run.get("when") or "").strip()
    tlist = [str(x) for x in (last_run.get("targets") or []) if x]
    where = f" → {', '.join(tlist)}" if tlist else ""
    if ok_val is False or last_run.get("failed"):
        at = f" · {when}" if when else ""
        add("fail", "backup", f"last off-disk backup failed{at}{where}",
            "Settings ▸ Backup or `nyxus-backup status` to inspect the failure",
            if_ignored="your files are not being backed up off this disk",
            service=True)
        return
    ts = _parse_when_ts(when)
    age_sec = (time.time() - ts) if ts is not None else None
    age_str = _fmt_age(age_sec)
    age_note = f" ({age_str})" if age_str else ""
    timer_off = timer_enabled is False
    timer_note = (" · daily timer is off" if timer_off
                  else (" · daily timer on" if timer_enabled is True else ""))
    det = f"last off-disk backup {when or 'ok'}{age_note}{where}{timer_note}"
    if age_sec is not None and age_sec >= BACKUP_STALE_DAYS * 86400:
        fix = ("Settings ▸ Backup or `nyxus-backup run`"
               + ("; enable schedule with `nyxus-backup schedule on`" if timer_off else ""))
        add("warn", "backup", det, fix,
            if_ignored="changes since the last backup are only on this disk",
            service=True)
    elif timer_off:
        add("warn", "backup", det,
            "turn on automatic backups in Settings ▸ Backup or `nyxus-backup schedule on`",
            service=False)
    else:
        add("ok", "backup", det)


def _report_legacy_stamps(stamp_ok: list[tuple[Path, str, float | None]]) -> None:
    parsed = [(p, w, ts) for p, w, ts in stamp_ok if ts is not None]
    if parsed:
        p, w, ts = max(parsed, key=lambda item: item[2])
        age_sec = time.time() - ts
        age_str = _fmt_age(age_sec)
        age_note = f" ({age_str})" if age_str else ""
        if age_sec >= BACKUP_STALE_DAYS * 86400:
            add("warn", "backup", f"{p.name}={w}{age_note} (stale off-disk backup)",
                "Settings ▸ Backup or run a fresh off-disk backup",
                if_ignored="changes since the last backup are only on this disk",
                service=True)
            return
        add("ok", "backup",
            "; ".join(f"{q.name}={ww or 'present'}" for q, ww, _ in stamp_ok) + age_note)
        return
    add("ok", "backup", "; ".join(f"{q.name}={ww or 'present'}" for q, ww, _ in stamp_ok))


def check_off_disk_backup() -> None:
    """Off-disk backup status from nyxus-backup and legacy backup last.json stamps."""
    stamp_ok: list[tuple[Path, str, float | None]] = []
    stamp_perm_err: list[tuple[Path, str]] = []
    stamp_parse_err: list[tuple[Path, str]] = []
    for p in (HOME / ".local/state/nyxus/backup-last.json", SYSTEM_BACKUP_STAMP):
        try:
            st_info = os.stat(p)
        except PermissionError as e:
            stamp_perm_err.append((p, e.strerror or "Permission denied"))
            continue
        except OSError:
            continue
        if not stat.S_ISREG(st_info.st_mode):
            continue
        try:
            data = json.loads(p.read_text(encoding="utf-8", errors="replace"))
        except PermissionError as e:
            stamp_perm_err.append((p, e.strerror or "Permission denied"))
            continue
        except (OSError, ValueError) as e:
            stamp_parse_err.append((p, str(e)))
            continue
        if not isinstance(data, dict):
            stamp_parse_err.append((p, "unexpected JSON shape"))
            continue
        ok_val = data.get("ok")
        when = str(data.get("when") or data.get("finished") or data.get("ts") or "").strip()
        if ok_val is False or data.get("failed"):
            add("fail", "backup", f"{p} reports failure" + (f" · {when}" if when else ""),
                "Settings ▸ Backup; read the last.json detail",
                if_ignored="off-disk backups are failing; your files are not backed up off this disk",
                service=True)
            return
        stamp_ok.append((p, when, _parse_when_ts(when)))

    if have("nyxus-backup"):
        rc, out, err = sh(["nyxus-backup", "status", "--json"], timeout=8)
        st = None
        if rc == 0 and out.strip():
            try:
                parsed = json.loads(out)
                if isinstance(parsed, dict):
                    st = parsed
            except ValueError:
                st = None
        if st is not None:
            last_run = st.get("last_run") if isinstance(st.get("last_run"), dict) else None
            targets = st.get("targets") if isinstance(st.get("targets"), list) else []
            schedule = st.get("schedule") if isinstance(st.get("schedule"), dict) else {}
            timer_enabled = schedule.get("enabled") if isinstance(schedule.get("enabled"), bool) else None
            if last_run is not None:
                _report_backup_run(last_run, timer_enabled)
                return
            if targets:
                tnames = [str(t.get("name")) for t in targets if isinstance(t, dict) and t.get("name")]
                named = f" ({', '.join(tnames)})" if tnames else ""
                t_off = " · daily timer is off" if timer_enabled is False else ""
                plural = "" if len(targets) == 1 else "s"
                add("warn", "backup",
                    f"{len(targets)} backup destination{plural} configured{named}, no off-disk backup has run yet{t_off}",
                    "Settings ▸ Backup or `nyxus-backup run`",
                    if_ignored="nothing is saved off this disk yet",
                    service=True)
                return
            for key in ("state", "config"):
                raw_path = st.get(key)
                if not isinstance(raw_path, str) or not raw_path:
                    continue
                cand = Path(raw_path)
                try:
                    c_stat = os.stat(cand)
                    if stat.S_ISREG(c_stat.st_mode):
                        with cand.open("rb"):
                            pass
                except PermissionError as e:
                    add("warn", "backup",
                        f"unavailable — could not look at off-disk backup {key} without permission ({cand}: {e.strerror or 'Permission denied'})",
                        "check file permissions on your backup config and state files",
                        service=True)
                    return
                except OSError:
                    pass
            if stamp_ok:
                _report_legacy_stamps(stamp_ok)
                return
            if stamp_perm_err:
                p, why = stamp_perm_err[0]
                add("warn", "backup",
                    f"unavailable — could not look at backup stamp without permission ({p}: {why})",
                    "check permissions on the backup stamp file",
                    service=True)
                return
            add("warn", "backup", "no off-disk backup destination configured yet",
                "Settings ▸ Backup to add a drive, USB stick, or SSH target",
                service=False)
            return
        blob = (err or out).strip()
        why = (blob.splitlines() or [f"exit {rc}"])[0][:120]
        if _is_perm_error(out + "\n" + err):
            add("warn", "backup",
                f"unavailable — could not look at off-disk backup status without permission ({why})",
                "check permissions on ~/.config/nyxus and ~/.local/state/nyxus",
                service=True)
            return
        if stamp_ok:
            _report_legacy_stamps(stamp_ok)
            return
        add("warn", "backup",
            f"unavailable — could not look at off-disk backup status ({why})",
            "Settings ▸ Backup or run `nyxus-backup status`",
            service=True)
        return

    state_file = HOME / ".local/state/nyxus/backup.json"
    try:
        sf_stat = os.stat(state_file)
    except PermissionError as e:
        add("warn", "backup",
            f"unavailable — could not look at {state_file} without permission ({e.strerror or 'Permission denied'})",
            "check permissions on ~/.local/state/nyxus/backup.json",
            service=True)
        return
    except OSError:
        sf_stat = None
    if sf_stat is not None and stat.S_ISREG(sf_stat.st_mode):
        try:
            sdata = json.loads(state_file.read_text(encoding="utf-8", errors="replace"))
        except PermissionError as e:
            add("warn", "backup",
                f"unavailable — could not look at {state_file} without permission ({e.strerror or 'Permission denied'})",
                "check permissions on ~/.local/state/nyxus/backup.json",
                service=True)
            return
        except (OSError, ValueError) as e:
            stamp_parse_err.append((state_file, str(e)))
            sdata = None
        if isinstance(sdata, dict) and isinstance(sdata.get("last_run"), dict):
            _report_backup_run(sdata["last_run"], None)
            return

    if stamp_ok:
        _report_legacy_stamps(stamp_ok)
        return
    if stamp_perm_err:
        p, why = stamp_perm_err[0]
        add("warn", "backup",
            f"unavailable — could not look at backup stamp without permission ({p}: {why})",
            "check permissions on the backup stamp file",
            service=True)
        return
    if stamp_parse_err:
        p, why = stamp_parse_err[0]
        add("warn", "backup",
            f"unavailable — could not read backup stamp ({p}: {why})",
            "Settings ▸ Backup; check the backup state file",
            service=True)
        return
    add("warn", "backup",
        "unavailable — nyxus-backup is not on PATH and no backup stamp file was found",
        "Settings ▸ Backup to set up off-disk backups",
        service=True)


def check_backup() -> None:
    """On-disk restore points and off-disk backups, checked and reported separately."""
    check_restore_points()
    check_off_disk_backup()


def check_update_verdict() -> None:
    """What the self-check recorded after the last update. It is about that update, never about backups.

    The sentry says a service-facing FAIL again every two hours, so only one state may be one: the
    update left a computer that may not start again, and it has not been undone yet. An update that was
    rolled back is settled. Any other failed check was already said once, at the next login and with
    the way back (nyxus-selfcheck --notify); here it stays readable without nagging.
    """
    if not UPDATE_VERDICT.is_file():
        return                                  # no update since the install: nothing to say
    try:
        data = json.loads(UPDATE_VERDICT.read_text())
        ok, when = data.get("ok"), data.get("when") or ""
        failed = [str(c.get("msg") or c.get("id")) for c in data.get("checks") or []
                  if c.get("status") == "fail"]
    except (OSError, ValueError, AttributeError) as e:
        add("warn", "update-check", f"unavailable — {UPDATE_VERDICT} could not be read ({e})")
        return
    at = f" · {when}" if when else ""
    if data.get("rolled_back"):
        add("ok", "update-check", "the last update was undone" + (
            f" · {data['rolled_back_when']}" if data.get("rolled_back_when") else at))
    elif ok:
        add("ok", "update-check", f"everything passed after the last update{at}")
    elif data.get("boot_critical"):
        add("fail", "update-check",
            f"after the last update this computer may not start again: {(failed or ['no detail'])[0]}{at}",
            "Settings ▸ Updates: undo the last update before you restart",
            if_ignored="the next restart can stop before the desktop",
            service=True)
    else:
        add("warn", "update-check",
            f"after the last update: {(failed or ['a check failed'])[0]}{at}",
            "Settings ▸ Updates shows the details and can undo the update")


def check_updates_age() -> None:
    """Days since last pacman upgrade, from the log — not a made-up count."""
    log = Path("/var/log/pacman.log")
    if not log.is_file():
        add("warn", "updates-age", "unavailable — /var/log/pacman.log missing",
            "", service=True)
        return
    last = None
    try:
        for line in log.read_text(errors="replace").splitlines():
            if "running 'pacman -Syu" in line or "running 'pacman -S -y -u" in line \
                    or re.search(r"\[ALPM\] transaction completed", line):
                m = re.match(r"\[(\d{4}-\d{2}-\d{2}T[\d:+-]+)\]", line) \
                    or re.match(r"\[(\d{4}-\d{2}-\d{2} [\d:]+)\]", line)
                if m:
                    last = m.group(1)
    except Exception as e:
        add("warn", "updates-age", f"unavailable — could not read pacman.log ({e})",
            "", service=True)
        return
    if not last:
        add("warn", "updates-age", "unavailable — no upgrade line in pacman.log",
            "", service=True)
        return
    # Parse only the date prefix we know we matched.
    day = last[:10]
    try:
        y, mo, d = (int(x) for x in day.split("-"))
        then = time.mktime((y, mo, d, 0, 0, 0, 0, 0, -1))
        days = int((time.time() - then) / 86400)
    except Exception:
        add("ok", "updates-age", f"last recorded activity {last}")
        return
    det = f"last pacman activity {day} ({days} day(s) ago)"
    if days >= 30:
        add("warn", "updates-age", det,
            "Settings ▸ Updates (full check is `nyxus doctor` without --fast)",
            if_ignored="unpatched holes accumulate; a 30-day queue is a harder upgrade",
            service=True)
    else:
        add("ok", "updates-age", det)


def run_checks(fast: bool) -> None:
    check_compositor()
    check_shell()
    check_portals()
    check_keyring()
    check_polkit()
    check_cliphist()
    check_user_units()
    check_audio()
    check_network()
    check_nic()
    check_greetd()
    check_disk()
    check_memory()
    check_thermal()
    check_smart()
    check_backup()
    check_update_verdict()
    check_snapper()
    check_time()
    check_updates_age()
    check_pacman(fast)
    check_chrome()


# ── output ──────────────────────────────────────────────────────────────
def summary() -> dict:
    return {
        "ok": sum(1 for r in results if r["level"] == "ok"),
        "warn": sum(1 for r in results if r["level"] == "warn"),
        "fail": sum(1 for r in results if r["level"] == "fail"),
    }


def as_json() -> dict:
    s = summary()
    return {"generated": time.strftime("%Y-%m-%dT%H:%M:%S"), "host": os.uname().nodename,
            "summary": s, "exit": 1 if s["fail"] else 0, "checks": results}


def as_text(color: bool) -> str:
    def c(s, code):
        return f"{code}{s}{RESET}" if color else s
    buf = io.StringIO()
    w = buf.write
    w("\n" + c("  NYXUS DOCTOR — health of this machine", BOLD) + "\n\n")
    for r in results:
        mark = {"ok": c("OK  ", GREEN), "warn": c("WARN", YELLOW)}.get(r["level"], c("FAIL", RED))
        w(f"  {mark}  {r['name']:<16} {r['detail']}\n")
        if r["fix"] and r["level"] != "ok":
            w(f"        {c('fix: ' + r['fix'], DIM)}\n")
        if r.get("if_ignored") and r["level"] != "ok":
            w(f"        {c('if you wait: ' + r['if_ignored'], DIM)}\n")
    s = summary()
    w("\n  " + c(f"{s['ok']} OK", GREEN) + "   " + c(f"{s['warn']} WARN", YELLOW)
      + "   " + c(f"{s['fail']} FAIL", RED) + "\n")
    if s["fail"]:
        w(c("  something is broken — the FAIL rows above say what and how.\n", RED))
    elif s["warn"]:
        w(c("  working, with notes — nothing above stops the desktop.\n", YELLOW))
    else:
        w(c("  everything the desktop leans on is up.\n", GREEN))
    w("\n")
    return buf.getvalue()


# ── --report ────────────────────────────────────────────────────────────
SECRET_KEY_RX = re.compile(r"pass|passwd|token|secret|psk|credential|apikey|api_key|private|cookie", re.I)


def strip_secrets(obj):
    if isinstance(obj, dict):
        return {k: ("[stripped]" if SECRET_KEY_RX.search(str(k)) else strip_secrets(v)) for k, v in obj.items()}
    if isinstance(obj, list):
        return [strip_secrets(v) for v in obj]
    return obj


def write_report() -> Path:
    stamp = time.strftime("%Y%m%d-%H%M")
    out_dir = HOME / "Downloads"
    out_dir.mkdir(parents=True, exist_ok=True)
    out = out_dir / f"nyxus-report-{stamp}.tar.gz"
    top = f"nyxus-report-{stamp}"

    def add_bytes(tar, name, data: bytes):
        ti = tarfile.TarInfo(f"{top}/{name}")
        ti.size = len(data)
        ti.mtime = int(time.time())
        tar.addfile(ti, io.BytesIO(data))

    def cmd_text(cmd, timeout=20):
        rc, o, e = sh(cmd, timeout=timeout)
        return (o + (("\n[stderr]\n" + e) if e.strip() else "")).encode()

    with tarfile.open(out, "w:gz") as tar:
        add_bytes(tar, "checks.json", json.dumps(as_json(), indent=2).encode())
        add_bytes(tar, "checks.txt", as_text(False).encode())
        status_bin = shutil.which("nyxus-status") or "/usr/local/bin/nyxus-status"
        if os.path.exists(status_bin):
            add_bytes(tar, "status.json", cmd_text(["python3", status_bin, "--json", "--no-cpu"]))
        # journal: the nyxus-* user units, then the current boot tail
        units = sorted({os.path.basename(p) for d in (USER_UNITS, SKEL_UNITS)
                        for p in glob.glob(str(d / "nyxus-*.service"))})
        jcmd = ["journalctl", "--user", "--no-pager", "-n", "400", "-o", "short-iso"]
        for u in units:
            jcmd += ["-u", u]
        add_bytes(tar, "journal-nyxus-units.txt", cmd_text(jcmd))
        add_bytes(tar, "journal-user-boot.txt", cmd_text(["journalctl", "--user", "-b", "--no-pager", "-n", "300", "-o", "short-iso"]))
        add_bytes(tar, "journal-system-boot-errors.txt", cmd_text(["journalctl", "-b", "-p", "err", "--no-pager", "-n", "200", "-o", "short-iso"]))
        hw = b""
        for cmd in (["uname", "-a"], ["hostnamectl"], ["lscpu"], ["free", "-h"], ["df", "-h"],
                    ["lspci"], ["lsusb"], ["hyprctl", "version"], ["hyprctl", "monitors"], ["qs", "--version"]):
            if have(cmd[0]):
                hw += f"$ {' '.join(cmd)}\n".encode() + cmd_text(cmd) + b"\n"
        add_bytes(tar, "hardware.txt", hw)
        for f in ("/etc/nyxus-build", "/etc/os-release"):
            try:
                add_bytes(tar, os.path.basename(f), Path(f).read_bytes())
            except Exception:
                pass
        if SETTINGS_JSON.is_file():
            try:
                data = json.loads(SETTINGS_JSON.read_text())
                add_bytes(tar, "settings.json", json.dumps(strip_secrets(data), indent=2).encode())
            except Exception as e:
                add_bytes(tar, "settings.json.error", str(e).encode())
        # the shell's own log, if quickshell left one for this user
        for log in sorted(glob.glob(f"/run/user/{os.getuid()}/quickshell/by-id/*/log.log"))[-1:]:
            try:
                with open(log, "rb") as f:
                    f.seek(0, 2)
                    size = f.tell()
                    f.seek(max(0, size - 64 * 1024))
                    add_bytes(tar, "quickshell-log-tail.txt", f.read())
            except Exception:
                pass
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description="NYXUS doctor — health of the current stack")
    ap.add_argument("--json", action="store_true", help="machine-readable JSON")
    ap.add_argument("--report", action="store_true", help="write ~/Downloads/nyxus-report-<date>.tar.gz")
    ap.add_argument("--fast", action="store_true", help="skip the slow checks (pacman -Qu)")
    ap.add_argument("--no-color", action="store_true")
    # ── the drift half ──────────────────────────────────────
    # The checks above answer "is the desktop working NOW". They cannot answer
    # "is this machine the machine we ship", which is a different question with
    # a different (and much slower) evidence base: the package manifest, the
    # ship manifest, and git history. It lives in its own module and its own
    # flag so the everyday `nyxus doctor` stays fast, and so a machine with no
    # build tree still gets the health report it can answer.
    ap.add_argument("--drift", action="store_true",
                    help="instead of the health checks, report where this machine "
                         "differs from what the build ships")
    # ── the settings half ────────────────────────────────────
    # Neither the checks above nor --drift ever open settings.json. TRK-3596:
    # a whole seat-night spent on vanished bar swirls, and the cause was one
    # key in the store (swirl_enabled: false) that nothing in this build could
    # surface. This answers "which settings differ from shipped defaults, and
    # which features that switches off" — see nyxus_doctor_settings.py's
    # header for why the defaults are PARSED from shell/Prefs.qml at runtime
    # rather than written here.
    ap.add_argument("--settings", action="store_true",
                    help="instead of the health checks, report which settings "
                         "differ from shipped defaults and which features "
                         "that switches off")
    a, rest = ap.parse_known_args()
    if a.drift:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import nyxus_doctor_drift
        argv = rest + (["--json"] if a.json else []) + (["--no-color"] if a.no_color else [])
        return nyxus_doctor_drift.run(argv)
    if a.settings:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import nyxus_doctor_settings
        argv = rest + (["--json"] if a.json else []) + (["--no-color"] if a.no_color else [])
        return nyxus_doctor_settings.run(argv)
    if rest:
        ap.error("unrecognized arguments: " + " ".join(rest))

    run_checks(fast=a.fast)

    if a.report:
        p = write_report()
        if a.json:
            d = as_json(); d["report"] = str(p)
            print(json.dumps(d, indent=2))
        else:
            print(as_text(not a.no_color and sys.stdout.isatty()), end="")
            print(f"  report written: {p}\n")
        return 1 if summary()["fail"] else 0

    if a.json:
        print(json.dumps(as_json(), indent=2))
    else:
        print(as_text(not a.no_color and sys.stdout.isatty()), end="")
    return 1 if summary()["fail"] else 0


if __name__ == "__main__":
    sys.exit(main())
