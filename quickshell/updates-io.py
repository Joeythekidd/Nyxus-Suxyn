#!/usr/bin/env python3
"""updates-io.py — read-only helpers for the "finish updating" surfaces (Q-036).

  restartneeded   does this machine need a restart to finish an update?
                  kernel: the running kernel's module directory is gone (a newer one was installed)
                  nvidia: the loaded NVIDIA module differs from the installed driver package
                  core:   glibc / systemd / mesa / qt6-base was upgraded after the machine booted
  notes           the last update in plain words, grouped system / drivers / apps
  cadence         when this machine checks for and installs updates (read from the timers)

Nothing here writes, elevates or restarts anything. Every system path can be pointed at a fixture
(tests, the fence): NYXUS_UPD_RELEASE, NYXUS_UPD_MODULES, NYXUS_UPD_NVRM, NYXUS_UPD_PKGS (a file of
"name version" lines used instead of `pacman -Q`), NYXUS_UPD_BTIME, NYXUS_UPD_PACLOG,
NYXUS_UPD_SYSTEMCTL. Output is one JSON document on stdout.
"""
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

HERE = Path(__file__).resolve().parent
PACLOG = os.environ.get("NYXUS_UPD_PACLOG", "/var/log/pacman.log")

CORE = [  # package regex -> (kind label shown to the person)
    (re.compile(r"^glibc$"), "the system core"),
    (re.compile(r"^systemd$"), "the system core"),
    (re.compile(r"^(lib32-)?mesa$"), "the graphics stack"),
    (re.compile(r"^qt6-base$"), "the Qt toolkit"),
]
NVIDIA_PKGS = ("nvidia-utils", "nvidia-open-dkms", "nvidia-dkms", "nvidia-open", "nvidia")


def _run(argv, timeout=15):
    try:
        return subprocess.run(argv, capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.SubprocessError):
        return None


def _ver(v: str) -> str:
    """'1:620.85.02-1' -> '620.85.02' (epoch and pkgrel dropped)."""
    v = (v or "").strip().split(":")[-1]
    m = re.match(r"^(\d+(?:\.\d+)*)", v)
    return m.group(1) if m else v


def _pkg_version(name: str):
    fake = os.environ.get("NYXUS_UPD_PKGS")
    if fake:
        try:
            for line in Path(fake).read_text().splitlines():
                p = line.split()
                if len(p) >= 2 and p[0] == name:
                    return p[1]
        except OSError:
            pass
        return None
    r = _run(["pacman", "-Q", name])
    if r and r.returncode == 0:
        p = r.stdout.split()
        return p[1] if len(p) > 1 else None
    return None


def _btime() -> float:
    v = os.environ.get("NYXUS_UPD_BTIME")
    if v:
        return float(v)
    try:
        for line in Path("/proc/stat").read_text().splitlines():
            if line.startswith("btime "):
                return float(line.split()[1])
    except OSError:
        pass
    return 0.0


def _ts(s: str) -> float:
    try:
        return datetime.fromisoformat(s).timestamp()
    except ValueError:
        pass
    try:
        return datetime.strptime(s, "%Y-%m-%dT%H:%M:%S%z").timestamp()
    except ValueError:
        pass
    try:
        return datetime.strptime(s[:19], "%Y-%m-%dT%H:%M:%S").timestamp()
    except ValueError:
        return 0.0


def _join(items):
    items = list(items)
    if len(items) <= 1:
        return "".join(items)
    return ", ".join(items[:-1]) + " and " + items[-1]


def restartneeded() -> dict:
    reasons = []
    # 1. kernel: the running kernel's modules are gone => a newer kernel replaced it
    rel = os.environ.get("NYXUS_UPD_RELEASE") or os.uname().release
    mods = Path(os.environ.get("NYXUS_UPD_MODULES", "/usr/lib/modules"))
    if mods.is_dir() and not (mods / rel / "modules.dep").exists():
        newer = sorted((d.name for d in mods.iterdir() if (d / "modules.dep").exists() and "arch" in d.name),
                       key=lambda s: [int(x) if x.isdigit() else x for x in re.split(r"[.\-]", s)])
        reasons.append({"kind": "kernel", "what": "the kernel", "running": rel, "installed": newer[-1] if newer else ""})
    # 2. NVIDIA: loaded module vs installed driver package
    nvrm = Path(os.environ.get("NYXUS_UPD_NVRM", "/proc/driver/nvidia/version"))
    try:
        m = re.search(r"Kernel Module.*?\s(\d+\.\d+(?:\.\d+)*)\s", nvrm.read_text(errors="replace"))
    except OSError:
        m = None
    if m:
        running = m.group(1)
        inst = ""
        for name in NVIDIA_PKGS:
            v = _pkg_version(name)
            if v:
                inst = _ver(v)
                break
        if inst and inst != running:
            reasons.append({"kind": "nvidia", "what": "the NVIDIA graphics driver", "running": running, "installed": inst})
    # 3. core libraries upgraded while this boot was running
    bt = _btime()
    seen = {}
    try:
        for line in Path(PACLOG).read_text(errors="replace").splitlines():
            a = re.match(r"^\[(\S+)\] \[ALPM\] upgraded (\S+) \((.*?) -> (.*?)\)$", line)
            if not a or _ts(a.group(1)) <= bt:
                continue
            for rx, label in CORE:
                if rx.match(a.group(2)):
                    seen[a.group(2)] = {"kind": "core", "what": label, "package": a.group(2),
                                        "running": a.group(3), "installed": a.group(4)}
    except OSError:
        pass
    done = {r["what"] for r in reasons}
    for pkg, r in sorted(seen.items()):
        if r["what"] not in done:
            done.add(r["what"])
        reasons.append(r)
    # one line per kind of thing (core packages share a label)
    labels = []
    for r in reasons:
        if r["what"] not in labels:
            labels.append(r["what"])
    sig = "|".join("%s:%s" % (r["kind"], r.get("installed") or r.get("package", "")) for r in reasons)
    return {"ok": True, "needed": bool(reasons), "shell_only": bool(reasons) and all(r.get("package") == "qt6-base" for r in reasons), "reasons": reasons, "what": _join(labels), "sig": sig,
            "boot": _btime(), "checked": time.time()}


def _cio():
    spec = importlib.util.spec_from_file_location("condition_io", str(HERE / "condition-io.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


DRIVERS = re.compile(r"^(nvidia.*|lib32-nvidia.*|(lib32-)?mesa.*|(lib32-)?vulkan-.*|linux-firmware.*|.*-ucode|libva.*|xf86-video-.*)$")
SYSTEM = re.compile(r"^(linux(-lts|-zen|-hardened)?(-headers)?|glibc|systemd.*|qt6-.*|hyprland.*|quickshell.*|pipewire.*|"
                    r"wireplumber|pacman.*|nyxus.*|gcc-libs|openssl|bash|coreutils|util-linux.*|dbus.*|grub|mkinitcpio.*|"
                    r"polkit|glib2|xorg-xwayland|wayland.*|networkmanager|bluez.*|filesystem|base)$")
PLAIN = [
    (re.compile(r"^linux(-lts|-zen|-hardened)?$"), "the core of the system; needs a restart"),
    (re.compile(r"^nvidia.*|^lib32-nvidia.*"), "NVIDIA graphics driver; needs a restart"),
    (re.compile(r"^(lib32-)?mesa$"), "graphics libraries; open programs keep the old ones until restarted"),
    (re.compile(r"^(glibc|systemd)$"), "system core; needs a restart"),
    (re.compile(r"^qt6-base$"), "the toolkit the desktop is built on"),
    (re.compile(r"^(linux-firmware.*|.*-ucode)$"), "hardware firmware; applied at the next start"),
    (re.compile(r"^(pipewire|wireplumber)$"), "sound system"),
    (re.compile(r"^(firefox|chromium|thunderbird)$"), "web or mail app; reopen it to use the new version"),
    (re.compile(r"^nyxus.*"), "Nyxus itself"),
]


def _plain(name: str) -> str:
    for rx, text in PLAIN:
        if rx.match(name):
            return text
    return ""


def notes() -> dict:
    try:
        r = _cio().lastupdate(PACLOG)
    except Exception as e:  # noqa: BLE001 - reported, not hidden
        return {"ok": False, "error": "could not read the update record: %s" % e}
    if not r.get("ok"):
        return {"ok": False, "error": r.get("error", "no update record")}
    if not r.get("found"):
        return {"ok": True, "found": False}
    groups = {"system": [], "drivers": [], "apps": []}
    for p in sorted(r["packages"], key=lambda x: x["name"]):
        key = "drivers" if DRIVERS.match(p["name"]) else "system" if SYSTEM.match(p["name"]) else "apps"
        groups[key].append({"name": p["name"], "from": p["from"], "to": p["to"], "plain": _plain(p["name"])})
    titles = {"system": "System", "drivers": "Drivers", "apps": "Apps"}
    out = [{"key": k, "title": titles[k], "count": len(groups[k]), "items": groups[k]}
           for k in ("system", "drivers", "apps") if groups[k]]
    parts = ["%d %s" % (g["count"], g["title"].lower()) for g in out]
    return {"ok": True, "found": True, "when": r["when"], "count": r["count"], "groups": out,
            "summary": _join(parts), "restart_needed": r.get("restart_needed", False)}


def _calendar_label(raw: str) -> str:
    m = re.match(r"^\*-\*-\*\s+(\d{2}:\d{2})(?::\d{2})?$", raw.strip())
    if m:
        return "daily around " + m.group(1)
    if raw.strip() in ("daily",):
        return "daily"
    m = re.match(r"^\*-\*-\*\s+\*/(\d+):00(?::\d{2})?$", raw.strip())
    if m:
        return "every %s hours" % m.group(1)
    return "on the schedule " + raw.strip() if raw.strip() else ""


def cadence() -> dict:
    sc = os.environ.get("NYXUS_UPD_SYSTEMCTL") or shutil.which("systemctl") or "systemctl"
    # install timer (system)
    r = _run([sc, "show", "nyxus-autoupdate.timer", "-p", "UnitFileState", "-p", "ActiveState", "-p", "TimersCalendar"], 8)
    inst = {}
    if r and r.returncode == 0:
        for line in r.stdout.splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                inst[k] = v
    cal = ""
    m = re.search(r"OnCalendar=([^;}]+)", inst.get("TimersCalendar", ""))
    if m:
        cal = _calendar_label(m.group(1))
    enabled = inst.get("UnitFileState", "") == "enabled" and inst.get("ActiveState", "") == "active"
    # check timer (user)
    r2 = _run([sc, "--user", "show", "nyxus-update-check.timer", "-p", "UnitFileState", "-p", "TimersMonotonic"], 8)
    chk = {}
    if r2 and r2.returncode == 0:
        for line in r2.stdout.splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                chk[k] = chk.get(k, "") + " " + v
    every = ""
    m2 = re.search(r"OnUnitActiveUSec=(\S+)", chk.get("TimersMonotonic", ""))
    if m2:
        every = "every " + re.sub(r"^(\d+)h$", lambda x: x.group(1) + (" hour" if x.group(1) == "1" else " hours"), m2.group(1))
    check_on = chk.get("UnitFileState", "").strip() == "enabled"
    return {"ok": r is not None and r.returncode == 0, "install_enabled": enabled, "install": cal if enabled else "",
            "check_enabled": check_on, "check": every if check_on else ""}


def main(argv):
    verb = argv[1] if len(argv) > 1 else ""
    fn = {"restartneeded": restartneeded, "notes": notes, "cadence": cadence}.get(verb)
    if not fn:
        print(json.dumps({"ok": False, "error": "usage: updates-io.py restartneeded|notes|cadence"}))
        return 2
    print(json.dumps(fn()))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
