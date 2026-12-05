#!/usr/bin/env python3
"""power-usage-io.py — Settings > Power: battery use per app, and what keeps the laptop awake (Q-031).

Windows (Settings > System > Power & battery > Battery usage) and macOS (Battery > last 24 hours / 10 days) both
answer "which apps used my battery". This is the Nyxus answer, measured, not guessed:

  sample   every 5 minutes (the shell's PowerUsage timer): CPU time each app used since the last sample, read from
           /proc/<pid>/stat (no root, no GPU, nothing woken). A process is credited to its APP: the ancestor that the
           desktop session started (a terminal's compilers count for the terminal, the shell's helpers for the
           shell). Processes owned by other users are grouped as system services. The machine's draw over the same
           window comes from the battery (power_now, or current_now x voltage_now) while unplugged; plugged in there
           is no battery reading, so only the share is recorded. One JSON line per sample, kept 8 days.
  report   [--hours 24|168] — per app: share of CPU time, estimated battery energy (draw x share, on battery only),
           minutes active; plus how much of the window was actually measured.
  awake    what is holding the machine awake right now: logind inhibitors in words, Keep awake, the discrete GPU's
           power state (sysfs only — NEVER nvidia-smi, which would wake it) and which of your processes hold it,
           and a driver update that needs a restart.

Data: $XDG_STATE_HOME/nyxus/power-usage/ (default ~/.local/state). Nothing leaves the machine.
Test hooks: NYXUS_POWER_PROC (a fake /proc root), NYXUS_POWER_SYS (a fake /sys root), NYXUS_POWER_NOW (epoch).
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

PROC = Path(os.environ.get("NYXUS_POWER_PROC", "/proc"))
SYS = Path(os.environ.get("NYXUS_POWER_SYS", "/sys"))
TICK = os.sysconf("SC_CLK_TCK") if hasattr(os, "sysconf") else 100
KEEP_SECS = 8 * 86400
MAX_APPS = 40


def _now() -> float:
    v = os.environ.get("NYXUS_POWER_NOW")
    return float(v) if v else time.time()


def _state_dir() -> Path:
    base = os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local", "state")
    d = Path(base) / "nyxus" / "power-usage"
    # Q-031 r1 (D4): eight days of which app ran when (and every PID) is nobody else's business. The folder is
    # 0700 (an existing one is tightened) and every file in it is written 0600 (umask 077 for this process).
    d.parent.mkdir(parents=True, exist_ok=True)
    d.mkdir(mode=0o700, exist_ok=True)
    os.chmod(d, 0o700)
    for f in d.iterdir():
        try:
            if f.is_file() and not f.is_symlink() and (f.stat().st_mode & 0o077):
                os.chmod(f, 0o600)
        except OSError:
            pass
    return d


def _read(p: Path) -> str | None:
    try:
        return p.read_text().strip()
    except OSError:
        return None


# ── processes ──────────────────────────────────────────────────────────────────────────────────────────────────
# Friendly names for the processes whose comm says nothing to a person.
FRIENDLY = {
    "qs": "Nyxus shell", "quickshell": "Nyxus shell", "Hyprland": "Desktop (Hyprland)",
    "Xwayland": "Desktop (Hyprland)", "ghostty": "Terminal", "firefox": "Firefox", "chromium": "Chromium",
    "easyeffects": "EasyEffects", "pipewire": "Sound (PipeWire)", "wireplumber": "Sound (PipeWire)",
    "pipewire-pulse": "Sound (PipeWire)", "hypridle": "Desktop (Hyprland)", "hyprpolkitagent": "Desktop (Hyprland)",
    "steam": "Steam", "code": "Code", "thunderbird": "Thunderbird",
    # scripts, named by _cmd_name from their command line (Q-031 r1: the shell runs under its supervisor)
    "nyxus-shell-supervisor": "Nyxus shell", "nyxus-desktop": "Desktop icons", "nyxus_desktop.py": "Desktop icons",
}
# Session roots: a process whose parent is one of these is an "app" in its own right.
ROOT_COMMS = {"Hyprland", "systemd", "sway", "cage", "uwsm", "Hyprland-wrapped"}


def _stat(pid: str) -> dict | None:
    s = _read(PROC / pid / "stat")
    if not s:
        return None
    try:
        r = s.rindex(")")
        comm = s[s.index("(") + 1:r]
        f = s[r + 2:].split()
        # after ")": state(0) ppid(1) ... utime(11) stime(12) ... starttime(19)
        return {"pid": int(pid), "comm": comm, "ppid": int(f[1]), "ticks": int(f[11]) + int(f[12]),
                "start": int(f[19])}
    except (ValueError, IndexError):
        return None


def _uid(pid: str) -> int | None:
    st = _read(PROC / pid / "status")
    if not st:
        return None
    for line in st.splitlines():
        if line.startswith("Uid:"):
            try:
                return int(line.split()[1])
            except (IndexError, ValueError):
                return None
    return None


def _cmd_name(pid: int, comm: str) -> str:
    """python3/sh are not names: take the script's file name from the command line."""
    if comm not in ("python3", "python", "sh", "bash", "node", "perl"):
        return comm
    try:
        raw = (PROC / str(pid) / "cmdline").read_bytes().split(b"\0")
    except OSError:
        return comm
    for a in raw[1:4]:
        a = a.decode(errors="replace")
        if a and not a.startswith("-"):
            return os.path.basename(a)
    return comm


def snapshot() -> dict:
    """Every process: ticks, start, uid, and the app it belongs to."""
    me = os.getuid()
    procs = {}
    for n in os.listdir(PROC):
        if not n.isdigit():
            continue
        s = _stat(n)
        if s is None:
            continue
        s["uid"] = _uid(n)
        procs[s["pid"]] = s
    apps = {}
    for pid, s in procs.items():
        # walk up to the session root; the child of the root is the app
        cur, seen = s, 0
        while seen < 64:
            parent = procs.get(cur["ppid"])
            if parent is None or parent["pid"] <= 1 or parent["comm"] in ROOT_COMMS:
                break
            if parent["uid"] != cur["uid"]:
                break
            cur, seen = parent, seen + 1
        if s["uid"] == me:
            name = FRIENDLY.get(cur["comm"]) or _cmd_name(cur["pid"], cur["comm"])
            name = FRIENDLY.get(name, name)
            kind = "app"
        else:
            name = FRIENDLY.get(s["comm"]) or s["comm"]
            kind = "system"
        apps[pid] = (name, kind)
    return {"procs": procs, "apps": apps}


def _total_ticks() -> int | None:
    s = _read(PROC / "stat")
    if not s:
        return None
    for line in s.splitlines():
        if line.startswith("cpu "):
            f = [int(x) for x in line.split()[1:]]
            # busy = everything but idle(3) and iowait(4); guest is already inside user
            return sum(f[:8]) - f[3] - f[4]
    return None


def battery() -> dict:
    """{'present', 'on_battery', 'watts'} from /sys/class/power_supply; watts only while discharging."""
    out = {"present": False, "on_battery": False, "watts": None}
    root = SYS / "class" / "power_supply"
    try:
        ents = sorted(root.iterdir())
    except OSError:
        return out
    ac_online = None
    for d in ents:
        t = _read(d / "type")
        if t == "Mains":
            v = _read(d / "online")
            if v is not None:
                ac_online = (ac_online or False) or v == "1"
        elif t == "Battery" and _read(d / "present") != "0" and not out["present"]:
            out["present"] = True
            status = _read(d / "status") or ""
            out["status"] = status
            discharging = status == "Discharging"
            out["on_battery"] = discharging
            w = None
            pn = _read(d / "power_now")
            if pn and pn.lstrip("-").isdigit():
                w = abs(int(pn)) / 1e6
            else:
                cn, vn = _read(d / "current_now"), _read(d / "voltage_now")
                if cn and vn and cn.lstrip("-").isdigit() and vn.isdigit():
                    w = abs(int(cn)) * int(vn) / 1e12
            out["watts"] = round(w, 2) if (w is not None and discharging) else None
    if ac_online is not None and out["present"]:
        out["on_battery"] = out["on_battery"] or not ac_online
    return out


def cmd_sample() -> dict:
    d = _state_dir()
    sp, hp = d / "last.json", d / "history.jsonl"
    now = _now()
    snap = snapshot()
    total = _total_ticks()
    bat = battery()
    try:
        prev = json.loads(sp.read_text())
    except (OSError, ValueError):
        prev = None
    cur = {str(p): [s["ticks"], s["start"]] for p, s in snap["procs"].items()}
    state = {"t": now, "total": total, "procs": cur, "watts": bat["watts"]}
    tmp = sp.with_suffix(".tmp")
    tmp.write_text(json.dumps(state))
    os.replace(tmp, sp)
    if not prev or total is None or prev.get("total") is None:
        return {"ok": True, "baseline": True}
    dt = now - float(prev.get("t", now))
    if dt <= 0 or dt > 3600:
        # asleep, or the shell was down for an hour: that gap is not one interval
        return {"ok": True, "baseline": True, "gap": round(dt)}
    # boot time in ticks to recognise processes born since the last sample
    prev_t = float(prev["t"])
    uptime = _read(PROC / "uptime")
    born_after = None
    if uptime:
        try:
            boot = now - float(uptime.split()[0])
            born_after = (prev_t - boot) * TICK
        except ValueError:
            born_after = None
    pp = prev.get("procs", {})
    used = {}
    kinds = {}
    for pid, s in snap["procs"].items():
        old = pp.get(str(pid))
        if old and old[1] == s["start"]:
            delta = s["ticks"] - old[0]
        elif born_after is not None and s["start"] >= born_after:
            delta = s["ticks"]
        else:
            continue
        if delta <= 0:
            continue
        name, kind = snap["apps"][pid]
        used[name] = used.get(name, 0) + delta
        kinds[name] = kind
    busy = max(0, total - int(prev["total"]))
    attributed = sum(used.values())
    top = sorted(used.items(), key=lambda kv: -kv[1])[:MAX_APPS]
    w0, w1 = prev.get("watts"), bat["watts"]
    watts = None if (w0 is None or w1 is None) else round((w0 + w1) / 2, 2)
    rec = {"t": round(now), "dt": round(dt, 1), "bat": bool(bat["on_battery"]), "w": watts,
           "busy": busy, "apps": {k: [v, kinds[k][0]] for k, v in top}}
    if busy > attributed:
        rec["ended"] = busy - attributed      # processes that came and went between samples
    with hp.open("a") as f:
        f.write(json.dumps(rec, separators=(",", ":")) + "\n")
    _prune(hp, now)
    return {"ok": True, "baseline": False, "apps": len(top), "busy": busy}


def _prune(hp: Path, now: float) -> None:
    """Drop samples older than 8 days, at most once a day (the first line tells)."""
    try:
        with hp.open() as f:
            first = json.loads(f.readline() or "{}")
    except (OSError, ValueError):
        return
    if now - float(first.get("t", now)) < KEEP_SECS + 86400:
        return
    keep = []
    with hp.open() as f:
        for line in f:
            try:
                if now - float(json.loads(line).get("t", 0)) <= KEEP_SECS:
                    keep.append(line)
            except ValueError:
                continue
    tmp = hp.with_suffix(".tmp")
    tmp.write_text("".join(keep))
    os.replace(tmp, hp)


def cmd_report(hours: float) -> dict:
    hp = _state_dir() / "history.jsonl"
    now = _now()
    since = now - hours * 3600
    apps = {}
    covered = bat_secs = 0.0
    wh_total = 0.0
    busy_total = 0
    first = None
    try:
        lines = hp.read_text().splitlines()
    except OSError:
        lines = []
    for line in lines:
        try:
            r = json.loads(line)
        except ValueError:
            continue
        if float(r.get("t", 0)) < since:
            continue
        first = r["t"] if first is None else min(first, r["t"])
        dt = float(r.get("dt", 0))
        covered += dt
        busy = int(r.get("busy", 0)) or 1
        busy_total += int(r.get("busy", 0))
        wh = None
        if r.get("bat") and r.get("w") is not None:
            bat_secs += dt
            wh = float(r["w"]) * dt / 3600.0
            wh_total += wh
        for name, (ticks, kind) in r.get("apps", {}).items():
            a = apps.setdefault(name, {"name": name, "kind": "system" if kind == "s" else "app", "ticks": 0,
                                       "wh": 0.0, "active_secs": 0.0})
            a["ticks"] += ticks
            a["active_secs"] += dt
            if wh is not None:
                a["wh"] += wh * ticks / busy
    rows = sorted(apps.values(), key=lambda a: (-a["wh"], -a["ticks"]))
    for a in rows:
        a["share"] = round(100.0 * a["ticks"] / busy_total, 1) if busy_total else 0.0
        a["wh"] = round(a["wh"], 2)
        a["cpu_mins"] = round(a["ticks"] / TICK / 60.0, 1)
        a["active_mins"] = round(a["active_secs"] / 60.0)
        del a["active_secs"]
    return {"ok": True, "hours": hours, "since": first, "covered_mins": round(covered / 60.0),
            "battery_mins": round(bat_secs / 60.0), "battery_wh": round(wh_total, 1),
            "avg_watts": round(wh_total * 3600.0 / bat_secs, 1) if bat_secs else None,
            "apps": rows[:25], "samples": len(lines)}


# ── awake ──────────────────────────────────────────────────────────────────────────────────────────────────────
WHAT_WORDS = {"sleep": "sleep", "idle": "the screen turning off", "shutdown": "shutting down",
              "handle-power-key": "the power button", "handle-lid-switch": "the lid",
              "handle-suspend-key": "the sleep key", "handle-hibernate-key": "the hibernate key"}


def inhibitors() -> dict:
    exe = shutil.which("systemd-inhibit")
    if not exe:
        return {"ok": False, "reason": "systemd-inhibit is not installed", "rows": []}
    try:
        r = subprocess.run([exe, "--list", "--no-pager", "--json=short"], capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError) as e:
        return {"ok": False, "reason": f"could not ask logind: {e}", "rows": []}
    if r.returncode != 0:
        last = (r.stderr or "").strip().splitlines()
        return {"ok": False, "reason": last[-1] if last else "logind did not answer", "rows": []}
    try:
        raw = json.loads(r.stdout or "[]")
    except ValueError:
        return {"ok": False, "reason": "logind's answer could not be read", "rows": []}
    rows = []
    for x in raw:
        what = [w for w in str(x.get("what", "")).split(":") if w]
        rows.append({"who": x.get("who") or x.get("comm") or "?", "why": x.get("why") or "",
                     "what": what, "words": [WHAT_WORDS.get(w, w) for w in what],
                     "mode": x.get("mode", ""), "pid": x.get("pid"), "user": x.get("user", "")})
    # blockers first; delay locks only hold sleep for a moment and are listed after
    rows.sort(key=lambda r: (r["mode"] != "block", r["who"].lower()))
    return {"ok": True, "rows": rows}


def dgpu() -> dict:
    """The NVIDIA card's power state from sysfs alone. nvidia-smi is never run: it would wake a sleeping card."""
    pci = SYS / "bus" / "pci" / "devices"
    slot = None
    try:
        for d in sorted(pci.iterdir()):
            if _read(d / "vendor") == "0x10de" and (_read(d / "class") or "").startswith("0x03"):
                slot = d
                break
    except OSError:
        return {"present": False}
    if slot is None:
        return {"present": False}
    out = {"present": True, "slot": slot.name, "runtime_status": _read(slot / "power" / "runtime_status"),
           "control": _read(slot / "power" / "control"), "driver": None, "rtd3": None,
           "module_version": _read(SYS / "module" / "nvidia" / "version"), "userspace_version": None,
           "holders": [], "unreadable": 0}
    drv = slot / "driver"
    if drv.exists():
        out["driver"] = os.path.basename(os.path.realpath(drv))
    for f in sorted(Path("/proc/driver/nvidia/gpus").glob("*/power")) if PROC == Path("/proc") else []:
        t = _read(f) or ""
        for line in t.splitlines():
            if line.strip().startswith("Runtime D3 status:"):
                out["rtd3"] = line.split(":", 1)[1].strip()
    # the user-space driver version, from the library's file name (nothing executed)
    for lib in sorted(Path("/usr/lib").glob("libnvidia-ml.so.*.*")):
        v = lib.name.split("libnvidia-ml.so.", 1)[1]
        if v.count(".") >= 1:
            out["userspace_version"] = v
    out["restart_needed"] = bool(out["module_version"] and out["userspace_version"]
                                 and out["module_version"] != out["userspace_version"])
    # who holds /dev/nvidia*: own processes only (other users' fd tables are closed to us — counted, not guessed)
    me = os.getuid()
    holders = {}
    for n in os.listdir(PROC):
        if not n.isdigit():
            continue
        try:
            fds = os.listdir(PROC / n / "fd")
        except PermissionError:
            # another user's process (a system service); kernel threads have no command line and no files
            if _uid(n) not in (None, me) and (_read(PROC / n / "cmdline") or ""):
                out["unreadable"] += 1
            continue
        except OSError:
            continue
        kinds = set()
        for fd in fds:
            try:
                t = os.readlink(PROC / n / "fd" / fd)
            except OSError:
                continue
            if t.startswith("/dev/nvidia"):
                kinds.add("compute" if "uvm" in t else "display" if "modeset" in t else "graphics")
        if kinds:
            s = _stat(n)
            comm = s["comm"] if s else "?"
            name = FRIENDLY.get(comm) or _cmd_name(int(n), comm)
            h = holders.setdefault(name, {"name": name, "pids": [], "uses": set()})
            h["pids"].append(int(n))
            h["uses"] |= kinds
    out["holders"] = [{"name": h["name"], "pids": h["pids"], "uses": sorted(h["uses"])} for h in holders.values()]
    return out


def cmd_awake() -> dict:
    inh = inhibitors()
    return {"ok": True, "inhibitors": inh, "dgpu": dgpu(), "battery": battery()}


def main(argv: list[str]) -> int:
    os.umask(0o077)            # Q-031 r1 (D4): last.json, history.jsonl and their .tmp files are born 0600
    cmd = argv[1] if len(argv) > 1 else ""
    try:
        if cmd == "sample":
            out = cmd_sample()
        elif cmd == "report":
            hours = 24.0
            if "--hours" in argv:
                hours = float(argv[argv.index("--hours") + 1])
            out = cmd_report(max(1.0, min(hours, 192.0)))
        elif cmd == "awake":
            out = cmd_awake()
        else:
            print("usage: power-usage-io.py sample | report [--hours N] | awake", file=sys.stderr)
            return 2
    except Exception as e:  # the page shows the reason instead of an empty card
        out = {"ok": False, "reason": f"{type(e).__name__}: {e}"}
    print(json.dumps(out))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
