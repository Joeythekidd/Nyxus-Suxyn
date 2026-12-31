#!/usr/bin/env python3
"""Live hardware I/O for Hardware.qml. Snapshot, procs, kill, profiles, RGB, power,
the device catalogue (devices), drivers/modules (drivers, module NAME), every sensor (sensors)
and the exported report (report txt|html|json|print [DIR|-])."""
from __future__ import annotations

import csv
import json
import os
import re
import shutil
import signal
import stat
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nyxus_safe as _safe  # noqa: E402  (a file that can not be read is never written over)

HOME = Path.home()
NYXUS = HOME / ".config" / "nyxus"
PROFILES = NYXUS / "hardware-profiles.json"
LEGACY_PROFILES = (
    NYXUS / "system_profiles.json",
    HOME / ".nyxus" / "system_profiles.json",
)

_BOOST_INVERTED = Path("/sys/devices/system/cpu/intel_pstate/no_turbo")
_BOOST_DIRECT = Path("/sys/devices/system/cpu/cpufreq/boost")

# LED colours by palette NAME. These are hardware state sent to OpenRGB,
# not chrome. Names match Theme tokens; White is true white as GTK did.
RGB_PALETTE = {
    "Ice":     "#7FE8FF",  # glacier[0]
    "Glacier": "#5CC6EA",  # tealGlow
    "Magma":   "#FF7847",  # magma[5]
    "Red":     "#FF2D55",  # Theme.danger
    "Gold":    "#D8A464",  # goldGlow
    "Green":   "#2CF597",  # Theme.ok
    "Azure":   "#52A0EA",  # azureGlow
    "Violet":  "#AA6ECE",  # violetGlow
    "Plum":    "#D765A2",  # plumGlow
    "White":   "#FFFFFF",
}

_PROFILE_TO_PPD = {
    "silent": "power-saver",
    "balanced": "balanced",
    "performance": "performance",
    "beast mode": "performance",
    "beast": "performance",
}

# CPU utilisation and per-interface throughput are DELTAS: they only mean
# anything measured against the previous reading. The helper is a fresh
# process on every poll, so a module global cannot carry that memory — the
# old `_CPU_PREV` was reset to None on each invocation, which is exactly why
# the CPU% card read a permanent 0. The previous counters live in a small
# runtime-scoped state file instead, so each poll differences against the
# one before it and reports a real number. XDG_RUNTIME_DIR is a tmpfs that
# the login session owns and clears at logout — the right home for a scratch
# counter that must not survive a reboot.
_STATE_DIR = Path(os.environ.get("XDG_RUNTIME_DIR") or (HOME / ".cache"))
_STATE = _STATE_DIR / "nyxus-hardware-io.json"


def _state_load() -> dict:
    try:
        return json.loads(_STATE.read_text())
    except (OSError, ValueError):
        return {}


def _state_save(st: dict) -> None:
    try:
        _STATE.write_text(json.dumps(st))
    except OSError:
        pass


def _read(p: Path) -> str:
    try:
        return p.read_text().strip()
    except OSError:
        return ""


def _read_int(p: Path):
    raw = _read(p)
    try:
        return int(raw)
    except ValueError:
        return None


def _out(obj) -> None:
    json.dump(obj, sys.stdout, separators=(",", ":"))
    sys.stdout.write("\n")


def _run(cmd, timeout=4, text=True):
    try:
        return subprocess.run(cmd, capture_output=True, text=text, timeout=timeout)
    except Exception:
        return None


# Root work goes to one root-owned program with fixed, checked verbs, one polkit action each
# (polkit/actions/com.nyxus.hwcaps.policy). Never a general tool such as a file writer: a
# program the user can edit must not choose what root does.
ADMIN_HELPER = "/usr/local/libexec/nyxus-hwcaps-root"
PKEXEC = "/usr/bin/pkexec"


def _admin_helper_ok() -> bool:
    """The helper is a regular file in a folder, both owned by root and writable by nobody else."""
    try:
        st = os.lstat(ADMIN_HELPER)
        dst = os.lstat(os.path.dirname(ADMIN_HELPER))
    except OSError:
        return False
    return (stat.S_ISREG(st.st_mode) and st.st_uid == 0 and not st.st_mode & 0o022
            and dst.st_uid == 0 and not dst.st_mode & 0o022 and os.path.exists(PKEXEC))


def _root_verb(verb: str, value: str, timeout: int = 20) -> tuple[bool, str]:
    if not _admin_helper_ok():
        return False, "the administrator helper for hardware settings is not installed, so nothing was changed"
    try:
        r = subprocess.run([PKEXEC, ADMIN_HELPER, verb, value], capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return False, "no answer to the password prompt, so nothing was changed"
    except OSError as e:
        return False, str(e)
    if r.returncode == 0:
        return True, ""
    if r.returncode in (126, 127) and "nyxus-hwcaps:" not in r.stderr:
        return False, "not authorised, so nothing was changed"
    if "usage:" in r.stderr:            # an installed helper from before this verb existed
        return False, "the installed administrator helper is too old for this, so nothing was changed"
    return False, r.stderr.strip().removeprefix("nyxus-hwcaps: ") or "the administrator helper failed"


def _write_priv(path: Path, raw: str, verb: str, value: str) -> tuple[bool, str]:
    """Write a /sys node directly when this user may, else ask the root helper for `verb value`."""
    real = os.path.realpath(str(path))
    if not real.startswith("/sys/"):
        return False, "refusing a hardware write outside /sys: " + real
    try:
        path.write_text(raw + "\n")
        return True, ""
    except PermissionError:
        return _root_verb(verb, value)
    except OSError as e:
        return False, str(e)


def _temps() -> list:
    out = []
    root = Path("/sys/class/hwmon")
    if not root.is_dir():
        return out
    for hw in sorted(root.iterdir()):
        name = _read(hw / "name") or hw.name
        for inp in sorted(hw.glob("temp*_input")):
            raw = _read(inp)
            try:
                c = int(raw) / 1000.0
            except ValueError:
                continue
            label = _read(Path(str(inp).replace("_input", "_label"))) or inp.name
            crit = _read_int(Path(str(inp).replace("_input", "_crit")))
            mx = _read_int(Path(str(inp).replace("_input", "_max")))
            row = {"name": f"{name}/{label}", "c": round(c, 1)}
            # Some NVMe controllers park a sentinel in temp*_max/_crit — e.g.
            # 65261850 millidegrees — to mean "no threshold", not a real 65261 °C
            # limit. A number that large rendered as a temperature is the kind
            # of plausible-looking lie this app must never show, so anything
            # outside a physical range for silicon is dropped rather than drawn.
            if crit is not None and -40.0 <= crit / 1000.0 <= 150.0:
                row["crit"] = crit / 1000.0
            if mx is not None and -40.0 <= mx / 1000.0 <= 150.0:
                row["max"] = mx / 1000.0
            out.append(row)
    out.sort(key=lambda x: x["c"], reverse=True)
    return out[:24]


def _fans() -> list:
    out = []
    root = Path("/sys/class/hwmon")
    if not root.is_dir():
        return out
    for hw in sorted(root.iterdir()):
        name = _read(hw / "name") or hw.name
        for inp in sorted(hw.glob("fan*_input")):
            raw = _read(inp)
            try:
                rpm = int(raw)
            except ValueError:
                continue
            label = _read(Path(str(inp).replace("_input", "_label"))) or inp.name
            mn = _read_int(Path(str(inp).replace("_input", "_min")))
            mx = _read_int(Path(str(inp).replace("_input", "_max")))
            row = {"name": f"{name}/{label}", "rpm": rpm}
            if mn is not None:
                row["min"] = mn
            if mx is not None:
                row["max"] = mx
            out.append(row)
    out.sort(key=lambda x: x["rpm"], reverse=True)
    return out[:8]


def _pwm() -> list:
    out = []
    root = Path("/sys/class/hwmon")
    if not root.is_dir():
        return out
    for hw in sorted(root.iterdir()):
        name = _read(hw / "name") or hw.name
        for p in sorted(hw.glob("pwm[0-9]")):
            if p.name.endswith("_enable"):
                continue
            val = _read_int(p)
            en = _read_int(Path(str(p) + "_enable"))
            out.append({
                "name": f"{name}/{p.name}",
                "value": val,
                "enable": en,
                "path": str(p),
            })
    return out


def _mem() -> dict:
    info = {}
    try:
        for line in Path("/proc/meminfo").read_text().splitlines():
            k, v = line.split(":", 1)
            info[k] = int(v.strip().split()[0]) * 1024
    except OSError:
        return {"total": 0, "used": 0, "pct": 0}
    total = info.get("MemTotal", 0)
    avail = info.get("MemAvailable", 0)
    used = total - avail
    pct = round(100.0 * used / total, 1) if total else 0
    cached = info.get("Cached", 0) + info.get("SReclaimable", 0)
    swap_total = info.get("SwapTotal", 0)
    swap_free = info.get("SwapFree", 0)
    swap_used = swap_total - swap_free
    return {
        "total": total,
        "used": used,
        "available": avail,
        "cached": cached,
        "buffers": info.get("Buffers", 0),
        "shmem": info.get("Shmem", 0),
        "pct": pct,
        "swap": {
            "total": swap_total,
            "used": swap_used,
            "free": swap_free,
            "pct": round(100.0 * swap_used / swap_total, 1) if swap_total else 0,
            "devices": _swaps(),
        },
    }


def _swaps() -> list:
    """Each active swap area, with zram named as such and its compressor read
    from /sys — a zram swap and a swapfile are very different animals and the
    page should not blur them into one bar."""
    out = []
    try:
        lines = Path("/proc/swaps").read_text().splitlines()[1:]
    except OSError:
        return out
    for line in lines:
        parts = line.split()
        if len(parts) < 5:
            continue
        name = parts[0]
        row = {
            "name": name,
            "type": parts[1],
            "total": int(parts[2]) * 1024,
            "used": int(parts[3]) * 1024,
            "prio": int(parts[4]),
            "kind": "file",
        }
        if "zram" in name:
            row["kind"] = "zram"
            dev = Path("/sys/block") / os.path.basename(name)
            comp = _read(dev / "comp_algorithm")
            if comp:
                m = re.search(r"\[([^\]]+)\]", comp)
                row["comp"] = m.group(1) if m else comp.split()[0]
        elif parts[1] == "partition":
            row["kind"] = "partition"
        out.append(row)
    return out


def _cpu_times() -> tuple[int, int]:
    try:
        nums = [int(x) for x in Path("/proc/stat").read_text().splitlines()[0].split()[1:]]
    except (OSError, ValueError):
        return 0, 1
    idle = nums[3] + (nums[4] if len(nums) > 4 else 0)
    return idle, sum(nums)


def _cpu(state: dict) -> dict:
    try:
        load = list(os.getloadavg())
    except OSError:
        load = [0, 0, 0]
    n = os.cpu_count() or 1
    idle, total = _cpu_times()
    prev = state.get("cpu")
    pct = None
    if prev and len(prev) == 2 and total > prev[1]:
        di = idle - prev[0]
        dt = total - prev[1]
        if dt > 0:
            pct = max(0.0, min(100.0, (1.0 - di / dt) * 100.0))
    if pct is None:
        # No usable previous sample (first poll after the state file was
        # cleared). Rather than emit a fake 0, take a short in-process
        # second sample so even the first reading is real.
        time.sleep(0.12)
        idle2, total2 = _cpu_times()
        dt = total2 - total
        if dt > 0:
            pct = max(0.0, min(100.0, (1.0 - (idle2 - idle) / dt) * 100.0))
        idle, total = idle2, total2
    state["cpu"] = [idle, total]

    freqs = []
    for p in sorted(Path("/sys/devices/system/cpu").glob("cpu[0-9]*/cpufreq/scaling_cur_freq")):
        try:
            mhz = int(p.read_text().strip()) / 1000.0
        except (OSError, ValueError):
            continue
        cpu = p.parent.parent.name
        # cpuN sorts as strings, so cpu10 lands before cpu2; carry the index
        # so the page can lay cores out in numeric order.
        try:
            idx = int(cpu[3:])
        except ValueError:
            idx = 0
        freqs.append({"cpu": cpu, "i": idx, "mhz": round(mhz)})
    freqs.sort(key=lambda f: f["i"])
    mhzs = [f["mhz"] for f in freqs]
    freq = None
    if mhzs:
        freq = {
            "min": min(mhzs),
            "avg": round(sum(mhzs) / len(mhzs)),
            "max": max(mhzs),
        }
    base = _read_int(Path("/sys/devices/system/cpu/cpu0/cpufreq/base_frequency"))
    hw_max = _read_int(Path("/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq"))
    hw_min = _read_int(Path("/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_min_freq"))
    gov = _read(Path("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor"))
    govs = _read(Path("/sys/devices/system/cpu/cpu0/cpufreq/scaling_available_governors")).split()
    epp = _read(Path("/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference"))
    driver = _read(Path("/sys/devices/system/cpu/cpu0/cpufreq/scaling_driver"))
    return {
        "load": load,
        "n": n,
        "pct": round(pct, 1) if pct is not None else None,
        "cores": freqs,
        "freq": freq,
        "base_mhz": round(base / 1000) if base else None,
        "hw_max_mhz": round(hw_max / 1000) if hw_max else None,
        "hw_min_mhz": round(hw_min / 1000) if hw_min else None,
        "governor": gov,
        "governors": govs,
        "epp": epp,
        "driver": driver,
    }


def _boost_iface():
    if _BOOST_INVERTED.exists():
        return _BOOST_INVERTED, True
    if _BOOST_DIRECT.exists():
        return _BOOST_DIRECT, False
    return None, False


def _boost_read():
    path, inverted = _boost_iface()
    if path is None:
        return None
    raw = _read(path)
    if raw not in ("0", "1"):
        return None
    return (raw == "0") if inverted else (raw == "1")


def _boost_write(on: bool) -> tuple[bool, str]:
    path, inverted = _boost_iface()
    if path is None:
        return False, "no CPU boost control on this kernel"
    val = ("0" if on else "1") if inverted else ("1" if on else "0")
    return _write_priv(path, val, "boost", "1" if on else "0")


def _ac_online() -> bool | None:
    root = Path("/sys/class/power_supply")
    if not root.is_dir():
        return None
    seen = False
    for p in sorted(root.iterdir()):
        if _read(p / "type") == "Mains":
            seen = True
            if _read_int(p / "online") == 1:
                return True
    return False if seen else None


def _batt() -> dict:
    root = Path("/sys/class/power_supply")
    if not root.is_dir():
        return {"present": False}
    bat = None
    for name in ("BAT0", "BAT1"):
        if (root / name).is_dir():
            bat = root / name
            break
    if bat is None:
        for p in sorted(root.iterdir()):
            if _read(p / "type") == "Battery":
                bat = p
                break
    if bat is None:
        return {"present": False, "ac": _ac_online()}

    def _uah(*names):
        for nm in names:
            v = _read_int(bat / nm)
            if v is not None:
                return v
        return None

    status = _read(bat / "status")
    cap = _read_int(bat / "capacity")
    ac = _ac_online()
    # Both energy_* (µWh) and charge_* (µAh) families exist depending on the
    # driver; take whichever the firmware exposes and normalise to watt-hours
    # for display, using the pack voltage when only the charge family is here.
    e_full = _read_int(bat / "energy_full")
    e_full_design = _read_int(bat / "energy_full_design")
    e_now = _read_int(bat / "energy_now")
    p_now = _read_int(bat / "power_now")
    volt = _read_int(bat / "voltage_now")
    cur = _read_int(bat / "current_now")
    c_full = _read_int(bat / "charge_full")
    c_full_design = _read_int(bat / "charge_full_design")
    c_now = _read_int(bat / "charge_now")
    v_design = _read_int(bat / "voltage_min_design") or volt

    def _wh(energy_uwh, charge_uah):
        if energy_uwh is not None:
            return energy_uwh / 1e6
        # Charge (µAh) becomes watt-hours against the pack's DESIGN voltage,
        # which is the convention upower uses — multiplying by the live
        # terminal voltage instead inflates a full pack by ~10%.
        if charge_uah is not None and v_design:
            return charge_uah * (v_design / 1e6) / 1e6
        return None

    full_wh = _wh(e_full, c_full)
    design_wh = _wh(e_full_design, c_full_design)
    now_wh = _wh(e_now, c_now)
    # Power draw: energy family gives power_now directly; charge family gives
    # current, which becomes watts against the live voltage.
    power_w = None
    if p_now is not None:
        power_w = p_now / 1e6
    elif cur is not None and volt:
        power_w = (cur / 1e6) * (volt / 1e6)

    health = None
    if full_wh and design_wh:
        health = round(100.0 * full_wh / design_wh, 1)

    # Estimated time is only honest while genuinely charging or discharging and
    # actually drawing/adding power. "Full"/"Not charging" get no clock at all.
    time_min = None
    time_kind = None
    if power_w and power_w > 0.5 and now_wh is not None:
        st = (status or "").lower()
        if st == "discharging":
            time_min = round(now_wh / power_w * 60)
            time_kind = "empty"
        elif st == "charging" and full_wh:
            time_min = round(max(0.0, full_wh - now_wh) / power_w * 60)
            time_kind = "full"

    return {
        "present": True,
        "pct": cap,
        "status": status,
        "name": bat.name,
        "manufacturer": _read(bat / "manufacturer"),
        "model": _read(bat / "model_name"),
        "technology": _read(bat / "technology"),
        "cycle_count": _read_int(bat / "cycle_count"),
        "full_wh": round(full_wh, 1) if full_wh else None,
        "design_wh": round(design_wh, 1) if design_wh else None,
        "now_wh": round(now_wh, 1) if now_wh else None,
        "health_pct": health,
        "power_w": round(power_w, 2) if power_w is not None else None,
        "voltage_v": round(volt / 1e6, 2) if volt else None,
        "time_min": time_min,
        "time_kind": time_kind,
        "ac": ac,
    }


def _ppd() -> dict:
    r = _run(["powerprofilesctl", "get"], timeout=2)
    active = (r.stdout or "").strip() if r and r.returncode == 0 else ""
    modes = []
    via = ""
    r2 = _run(["powerprofilesctl", "list"], timeout=3)
    if r2 and r2.returncode == 0:
        for line in (r2.stdout or "").splitlines():
            m = re.match(r"^(\*)?\s*([a-z][a-z0-9_-]*):\s*$", line)
            if m:
                modes.append(m.group(2))
                if m.group(1) == "*":
                    active = m.group(2)
        if modes:
            via = "power-profiles-daemon"
    pp = Path("/sys/firmware/acpi/platform_profile")
    choices = _read(Path("/sys/firmware/acpi/platform_profile_choices")).split()
    current = _read(pp)
    if not via and current and choices:
        via = "platform_profile"
        modes = choices
        active = current
    return {
        "active": active,
        "modes": modes,
        "via": via,
        "backed": bool(modes),
        "platform": current,
        "platform_choices": choices,
    }


_NVIDIA_SMI_QUERY = (
    "pci.bus_id,name,temperature.gpu,power.draw,power.limit,"
    "memory.used,memory.total,utilization.gpu,clocks.gr,clocks.mem,"
    "pstate,fan.speed"
)
_PCI_BUS_RE = re.compile(r"^(?:([0-9a-f]+):)?([0-9a-f]{1,2}):([0-9a-f]{1,2})\.([0-9a-f])$")
_NVIDIA_SENTINELS = frozenset({"[n/a]", "[not supported]", "n/a", "not supported"})


def _norm_pci_bus_id(slot: str | None) -> str:
    """Normalise a PCI bus ID (e.g. nvidia-smi '00000000:01:00.0' or sysfs '0000:01:00.0')
    to canonical lowercase 'dddd:bb:dd.f', or '' if not a PCI bus ID."""
    if not slot:
        return ""
    m = _PCI_BUS_RE.match(str(slot).strip().lower())
    if not m:
        return ""
    dom, bus, dev, fn = m.groups()
    dom_i = int(dom, 16) if dom else 0
    return f"{dom_i:04x}:{int(bus, 16):02x}:{int(dev, 16):02x}.{int(fn, 16):x}"


def _parse_nvidia_line(line: str) -> tuple[str, dict] | None:
    try:
        parsed_rows = list(csv.reader([line], skipinitialspace=True))
    except csv.Error:
        return None
    if not parsed_rows:
        return None
    p = [x.strip() for x in parsed_rows[0]]
    if len(p) < 7:
        return None
    bus_id = _norm_pci_bus_id(p[0])
    if bus_id or (len(p) >= 8 and (not p[0] or p[0].lower() in _NVIDIA_SENTINELS)):
        rest = p[1:]
    else:
        rest = p
    if len(rest) < 7:
        return None
    if len(rest) >= 11:
        # 10 fixed trailing metric columns (temp..fan.speed); rejoin any unquoted commas in GPU name.
        raw_name = ", ".join(rest[:-10])
        metrics = rest[-10:]
    else:
        raw_name = rest[0]
        metrics = rest[1:]
    name = None if (not raw_name or raw_name.lower() in _NVIDIA_SENTINELS) else raw_name

    def _f(s):
        try:
            return float(s)
        except ValueError:
            return None

    raw_pstate = metrics[8] if len(metrics) > 8 else ""
    pstate = "" if raw_pstate.lower() in _NVIDIA_SENTINELS else raw_pstate

    return bus_id, {
        "detected": True,
        "vendor": "nvidia",
        "name": name,
        "temp": _f(metrics[0]),
        "power_draw": _f(metrics[1]),
        "power_limit": _f(metrics[2]),
        "mem_used": _f(metrics[3]),
        "mem_total": _f(metrics[4]),
        "util": _f(metrics[5]),
        "sclk_mhz": _f(metrics[6]) if len(metrics) > 6 else None,
        "mclk_mhz": _f(metrics[7]) if len(metrics) > 7 else None,
        "pstate": pstate,
    }


def _gpu_nvidia_rows(slot: str | None = None) -> list[tuple[str, dict]]:
    if not shutil.which("nvidia-smi"):
        return []
    cmd = ["nvidia-smi"]
    if slot:
        cmd.extend(["-i", _norm_pci_bus_id(slot) or str(slot).strip()])
    cmd.extend([
        f"--query-gpu={_NVIDIA_SMI_QUERY}",
        "--format=csv,noheader,nounits",
    ])
    r = _run(cmd, timeout=4)
    if not (r and r.returncode == 0 and (r.stdout or "").strip()):
        return []
    rows = []
    for line in r.stdout.splitlines():
        line = line.strip()
        if not line:
            continue
        parsed = _parse_nvidia_line(line)
        if parsed is not None:
            rows.append(parsed)
    return rows


def _match_nvidia_row(
    rows: list[tuple[str, dict]],
    slot: str | None = None,
    *,
    allow_unkeyed_fallback: bool = True,
) -> dict | None:
    if not rows:
        return None
    if not slot:
        return rows[0][1]
    want = _norm_pci_bus_id(slot)
    if want:
        for bus_id, row in rows:
            if bus_id == want:
                return row
    if allow_unkeyed_fallback and len(rows) == 1 and (not want or not rows[0][0]):
        return rows[0][1]
    return None


def _gpu_nvidia(slot: str | None = None) -> dict | None:
    return _match_nvidia_row(_gpu_nvidia_rows(slot=slot), slot=slot)


def _hwmon_temp(dev: Path) -> float | None:
    """Read the first temperature hwmon hanging off a /sys device, tolerating
    both layouts the kernel uses: amdgpu registers `device/hwmon/hwmonN`, the
    NVMe class registers `device/hwmonN` directly."""
    for pat in ("hwmon/hwmon*/temp1_input", "hwmon*/temp1_input"):
        for node in sorted(dev.glob(pat)):
            v = _read_int(node)
            if v is not None:
                return round(v / 1000.0, 1)
    return None


def _gpu_amd_temp(pciname: str) -> float | None:
    """The amdgpu edge temperature lives on a hwmon node hung off the PCI
    device, not in the DRM tree. Walk to it rather than guess a hwmonN index
    that renumbers between boots."""
    return _hwmon_temp(Path("/sys/class/drm") / pciname / "device")


_GPU_CACHE = Path.home() / ".cache" / "nyxus" / "hardware-gpu.json"


def _gpu_cache_load() -> dict:
    try:
        return json.loads(_GPU_CACHE.read_text())
    except (OSError, ValueError):
        return {}


def _gpu_cache_save(c: dict) -> None:
    try:
        _GPU_CACHE.parent.mkdir(parents=True, exist_ok=True)
        tmp = _GPU_CACHE.with_suffix(".tmp")
        tmp.write_text(json.dumps(c))
        tmp.replace(_GPU_CACHE)
    except OSError:
        pass


def _pci_name(slot: str) -> str:
    """lspci's name for one slot, once (cached): the poll never runs lspci."""
    r = _run(["lspci", "-mm", "-s", slot], timeout=3) if shutil.which("lspci") else None
    m = re.findall(r'"([^"]*)"', (r.stdout if r else "") or "")
    return (m[2] if len(m) > 2 else "").strip()


def _intel_engine_ns() -> dict:
    """{PCI slot: {"client engine": ns / engines of that class}} for every i915/xe client
    whose fdinfo we may read. A client shared by several fds counts once."""
    out = {}
    try:
        pids = os.listdir("/proc")
    except OSError:
        return out
    for n in pids:
        if not n.isdigit():
            continue
        try:
            ents = os.scandir(f"/proc/{n}/fd")
        except OSError:
            continue
        with ents:
            for e in ents:
                try:
                    if not os.readlink(e.path).startswith("/dev/dri/"):
                        continue
                    txt = Path(f"/proc/{n}/fdinfo/{e.name}").read_text()
                except OSError:
                    continue
                f = {k.strip(): v.strip() for k, _, v in (ln.partition(":") for ln in txt.splitlines())}
                slot, client = f.get("drm-pdev"), f.get("drm-client-id")
                if f.get("drm-driver") not in ("i915", "xe") or not slot or not client:
                    continue
                row = out.setdefault(slot, {})
                for k, v in f.items():
                    if not k.startswith("drm-engine-") or k.startswith("drm-engine-capacity-"):
                        continue
                    eng = k[len("drm-engine-"):]
                    try:
                        cap = max(1, int(f.get("drm-engine-capacity-" + eng, "1").split()[0]))
                        row[f"{client} {eng}"] = int(v.split()[0]) / cap
                    except (ValueError, IndexError):
                        continue
    return out


def _engine_busy(prev: dict, cur: dict, dt: float):
    """Busy % of the busiest engine class between two readings of one GPU, or
    None without a pair. A client that is new since then has no first reading
    and is left out, not guessed."""
    if not prev or not cur or dt < 0.2:
        return None
    tot = {}
    for key, ns in cur.items():
        if key in prev:
            eng = key.split(" ", 1)[1]
            tot[eng] = tot.get(eng, 0.0) + max(0.0, ns - prev[key])
    if not tot:
        return None
    return round(min(100.0, max(tot.values()) / (dt * 1e9) * 100.0), 1)


def _gpus() -> list:
    """Every GPU the machine actually has, in one list. On a hybrid laptop that is two
    entries. A discrete GPU that the kernel has put to sleep (runtime PM "suspended",
    D3cold) is NOT queried: nvidia-smi would wake it and keep it awake every poll.
    It is reported as sleeping with what is known without waking it."""
    out = []
    cache = _gpu_cache_load()
    changed = False
    now = time.time()
    eng_now = None
    awake_nv = []
    any_sleeping_nv = False
    for card in sorted(Path("/sys/class/drm").glob("card[0-9]")):
        dev = card / "device"
        slot = os.path.basename(os.path.realpath(dev))
        driver = ""
        drv_link = dev / "driver"
        if drv_link.is_symlink():
            driver = os.path.basename(os.readlink(drv_link))
        vendor_id = _read(dev / "vendor")
        device_id = _read(dev / "device")
        c = cache.setdefault(slot, {})
        if not c.get("name"):
            c["name"] = _pci_name(slot)
            changed = True
        cs, cw = _read(dev / "current_link_speed"), _read(dev / "current_link_width")
        ms, mw = _read(dev / "max_link_speed"), _read(dev / "max_link_width")
        link = ("%s ×%s" % (cs.replace(" PCIe", ""), cw)) if cs and cw and cw != "0" and "Unknown" not in cs else ""
        if link and ms and (ms != cs or mw != cw):
            link += "  (max %s ×%s)" % (ms.replace(" PCIe", ""), mw)
        rt = _read(dev / "power" / "runtime_status")
        entry = {
            "detected": True, "card": card.name, "slot": slot, "driver": driver,
            "vendor_id": vendor_id, "device_id": device_id, "name": c.get("name") or driver or "GPU",
            "runtime": rt, "dstate": _read(dev / "power_state"), "link": link,
            "sleeping": rt == "suspended",
        }
        if driver == "amdgpu":
            busy = _read_int(dev / "gpu_busy_percent")
            vram_used = _read_int(dev / "mem_info_vram_used")
            vram_total = _read_int(dev / "mem_info_vram_total")
            sclk = None
            for line in _read(dev / "pp_dpm_sclk").splitlines():
                if line.strip().endswith("*"):
                    m = re.search(r"(\d+)\s*Mhz", line, re.IGNORECASE)
                    if m:
                        sclk = int(m.group(1))
            entry.update({
                "vendor": "amd",
                "util": float(busy) if busy is not None else None,
                "mem_used": vram_used / (1024 * 1024) if vram_used is not None else None,
                "mem_total": vram_total / (1024 * 1024) if vram_total is not None else None,
                "temp": _gpu_amd_temp(card.name),
                "sclk_mhz": sclk,
                "power_draw": None,
            })
        elif driver in ("i915", "xe"):
            # busy % = the time the busiest engine worked, from per-client DRM fdinfo
            # counters (T-0326 / PRP-0574). RC6 non-residency is awake time, not busy
            # time, and is kept separately as awakePct. Never fall back to awakePct.
            if eng_now is None:
                eng_now = _intel_engine_ns()
            slot_eng = eng_now.get(slot)
            prev_eng = c.get("eng")
            util = None
            if (isinstance(prev_eng, (list, tuple)) and len(prev_eng) == 2
                    and isinstance(prev_eng[0], (int, float)) and isinstance(prev_eng[1], dict)):
                util = _engine_busy(prev_eng[1], slot_eng, now - prev_eng[0])
            if slot_eng:
                c["eng"] = [now, slot_eng]
                changed = True
            rc6p = None
            for cand in (card / "gt" / "gt0" / "rc6_residency_ms", card / "power" / "rc6_residency_ms"):
                if cand.exists():
                    rc6p = cand
                    break
            awake_pct = None
            rc6 = _read_int(rc6p) if rc6p else None
            if rc6 is not None:
                prev = c.get("rc6")
                if prev and (now - prev[0]) >= 0.2 and rc6 >= prev[1]:
                    idle = (rc6 - prev[1]) / ((now - prev[0]) * 1000.0)
                    awake_pct = round(max(0.0, min(1.0, 1.0 - idle)) * 100, 1)
                c["rc6"] = [now, rc6]
                changed = True
            entry.update({"vendor": "intel", "util": util, "awakePct": awake_pct,
                          "sclk_mhz": _read_int(card / "gt_act_freq_mhz"),
                          "sclk_max_mhz": _read_int(card / "gt_max_freq_mhz") or _read_int(card / "gt_RP0_freq_mhz"),
                          "sclk_min_mhz": _read_int(card / "gt_min_freq_mhz"),
                          "temp": None, "power_draw": None})
        elif driver == "nvidia":
            entry["vendor"] = "nvidia"
            entry["driver_version"] = _read(Path("/sys/module/nvidia/version"))
            info = ""
            for f in Path("/proc/driver/nvidia/gpus").glob("*/information"):
                if slot.lower() in str(f).lower():
                    info = _read(f)
            m = re.search(r"Video BIOS:\s*(\S+)", info)
            if m:
                entry["vbios"] = m.group(1)
            m = re.search(r"Model:\s*(.+)", info)
            if m:
                entry["name"] = m.group(1).strip()
            if entry["sleeping"]:
                any_sleeping_nv = True
                if entry.get("mem_total") is None and c.get("mem_total"):
                    entry["mem_total_seen"] = c["mem_total"]
            else:
                awake_nv.append((entry, c))
        else:
            entry.update({"vendor": "other"})
        out.append(entry)
    if awake_nv:
        # Query once for all awake NVIDIA cards when none are sleeping; if another NVIDIA card is
        # runtime-suspended, pass -i <slot> per awake card so nvidia-smi never wakes the sleeping GPU.
        all_rows = None if any_sleeping_nv else _gpu_nvidia_rows()
        single_awake = len(awake_nv) == 1
        for entry, c in awake_nv:
            if any_sleeping_nv:
                nv = _gpu_nvidia(entry["slot"])
            else:
                nv = _match_nvidia_row(all_rows, entry["slot"], allow_unkeyed_fallback=single_awake)
            if nv:
                entry.update({k: v for k, v in nv.items() if v is not None})
                if nv.get("mem_total"):
                    c["mem_total"] = nv["mem_total"]
                    changed = True
                c["name"] = nv.get("name") or c.get("name")
            if entry.get("mem_total") is None and c.get("mem_total"):
                entry["mem_total_seen"] = c["mem_total"]
    if changed:
        _gpu_cache_save(cache)
    return out


def _iface_type(path: Path, name: str) -> str:
    if (path / "wireless").is_dir() or (path / "phy80211").is_dir():
        return "wifi"
    if name.startswith(("tailscale", "wg", "tun", "tap")):
        return "vpn"
    if name.startswith(("veth", "docker", "br-", "virbr")):
        return "virtual"
    typ = _read_int(path / "type")
    if typ == 1:
        return "ethernet"
    return "other"


def _wifi(dev: str) -> dict:
    """Signal, band and negotiated bitrates from `iw` — the numbers a person
    actually needs to answer 'is my wifi any good right now'. Absent iw, the
    block is simply omitted rather than faked from the /sys link bit."""
    if not shutil.which("iw"):
        return {}
    r = _run(["iw", "dev", dev, "link"], timeout=3)
    if not (r and r.returncode == 0):
        return {}
    text = r.stdout or ""
    if "Not connected" in text:
        return {"connected": False}
    info = {"connected": True}
    m = re.search(r"SSID:\s*(.+)", text)
    if m:
        info["ssid"] = m.group(1).strip()
    m = re.search(r"signal:\s*(-?\d+)\s*dBm", text)
    if m:
        info["signal_dbm"] = int(m.group(1))
    m = re.search(r"freq:\s*([\d.]+)", text)
    if m:
        info["freq_mhz"] = round(float(m.group(1)))
    m = re.search(r"tx bitrate:\s*([\d.]+)\s*MBit/s", text)
    if m:
        info["tx_mbit"] = round(float(m.group(1)))
    m = re.search(r"rx bitrate:\s*([\d.]+)\s*MBit/s", text)
    if m:
        info["rx_mbit"] = round(float(m.group(1)))
    return info


def _net(state: dict) -> list:
    out = []
    root = Path("/sys/class/net")
    if not root.is_dir():
        return out
    addr_map = _addr_map()
    prev = state.get("net") or {}
    now_ctr = {}
    now_t = time.time()
    dt = now_t - state.get("net_ts", 0)
    if dt <= 0 or dt > 30:
        dt = 0  # first sample or stale — no honest rate to report yet
    for path in sorted(root.iterdir()):
        name = path.name
        if name == "lo":
            continue
        kind = _iface_type(path, name)
        rx = _read_int(path / "statistics/rx_bytes")
        tx = _read_int(path / "statistics/tx_bytes")
        if rx is not None and tx is not None:
            now_ctr[name] = [rx, tx]
        rx_rate = tx_rate = None
        rate_reason = ""
        if rx is None or tx is None:
            rate_reason = "sysfs byte counters unavailable"
        elif dt and name in prev and len(prev[name]) == 2:
            rx_rate = max(0.0, (rx - prev[name][0]) / dt)
            tx_rate = max(0.0, (tx - prev[name][1]) / dt)
        else:
            rate_reason = "waiting for second sample"
        speed = _read_int(path / "speed")
        row = {
            "name": name,
            "kind": kind,
            "state": _read(path / "operstate"),
            "mac": _read(path / "address"),
            "mtu": _read_int(path / "mtu"),
            "speed_mbps": speed if (speed and speed > 0) else None,
            "rx_bytes": rx,
            "tx_bytes": tx,
            "rx_rate": rx_rate,
            "tx_rate": tx_rate,
            "rate_reason": rate_reason,
            "addrs": addr_map.get(name, []),
        }
        if kind == "wifi":
            w = _wifi(name)
            if w:
                row["wifi"] = w
        out.append(row)
    state["net"] = now_ctr
    state["net_ts"] = now_t
    # Connected interfaces first, then by name, so the one carrying traffic is
    # at the top where it belongs.
    out.sort(key=lambda r: (r["state"] != "up", r["kind"] == "vpn", r["name"]))
    return out


def _addr_map() -> dict:
    """One `ip -o addr` for the whole box rather than a subprocess per NIC on
    every 2 s poll. Link-local IPv6 is dropped — it is noise for a status
    panel and never the address a person is looking for."""
    out = {}
    r = _run(["ip", "-o", "addr", "show"], timeout=3)
    if not (r and r.returncode == 0):
        return out
    for line in (r.stdout or "").splitlines():
        parts = line.split()
        if len(parts) < 4:
            continue
        iface = parts[1]
        m = re.match(r"(inet6?)$", parts[2])
        if not m:
            continue
        addr = parts[3]
        if addr.startswith("fe80"):
            continue
        out.setdefault(iface, []).append(addr)
    return out


def _machine() -> dict:
    dmi = Path("/sys/class/dmi/id")
    return {
        "vendor": _read(dmi / "sys_vendor"),
        "product": _read(dmi / "product_name"),
        "board": _read(dmi / "board_name"),
        "bios": _read(dmi / "bios_version"),
        "host": os.uname().nodename,
    }


def _uptime() -> dict:
    try:
        sec = float(Path("/proc/uptime").read_text().split()[0])
    except (OSError, ValueError):
        return {"s": 0, "text": ""}
    s = int(sec)
    d, rem = divmod(s, 86400)
    hh, rem2 = divmod(rem, 3600)
    mm, _ss = divmod(rem2, 60)
    text = f"{d}d {hh:02d}h {mm:02d}m" if d else f"{hh:02d}h {mm:02d}m"
    return {"s": s, "text": text}


def snapshot() -> dict:
    state = _state_load()
    temps = _temps()
    fans = _fans()
    pwm = _pwm()
    cpu = _cpu(state)
    mem = _mem()
    batt = _batt()
    power = _ppd()
    gpus = _gpus()
    net = _net(state)
    _state_save(state)
    boost = _boost_read()
    # A discrete GPU (or the busiest one) is the headline for the Overview
    # card; keep a single `gpu` alongside the full list so the summary has one
    # thing to point at without having to reduce the list itself.
    primary = None
    for g in gpus:
        if g.get("vendor") == "nvidia":
            primary = g
            break
    if primary is None and gpus:
        primary = max(gpus, key=lambda g: (g.get("util") or 0))
    return {
        "ok": True,
        "temps": temps,
        "hot": temps[0] if temps else None,
        "fans": fans,
        "loud": fans[0] if fans else None,
        "pwm": pwm,
        "has_pwm": any(True for _ in pwm),
        "mem": mem,
        "cpu": cpu,
        "batt": batt,
        "boost": boost,
        "power": power,
        "profile": power.get("active") or "",
        "gpu": primary or {"detected": False},
        "gpus": gpus,
        "net": net,
        "machine": _machine(),
        "host": os.uname().nodename,
        "uptime": _uptime(),
        "caps": {
            "fans": len(fans) > 0,
            "temps": len(temps) > 0,
            "pwm": len(pwm) > 0,
            "boost": boost is not None,
            "power": bool(power.get("backed")),
        },
        "rgb_binary": bool(shutil.which("openrgb")),
    }


def _procs() -> list:
    r = _run(["ps", "-eo", "pid,comm,pcpu,rss,user", "--sort=-pcpu", "--no-headers"], timeout=3)
    rows = []
    if r and r.returncode == 0:
        for line in (r.stdout or "").splitlines()[:80]:
            parts = line.split(None, 4)
            if len(parts) < 4:
                continue
            try:
                rows.append({
                    "pid": int(parts[0]),
                    "name": parts[1][:40],
                    "cpu": float(parts[2]),
                    "rss": int(parts[3]) * 1024,
                    "user": parts[4][:16] if len(parts) > 4 else "",
                })
            except ValueError:
                continue
        return rows
    for p in Path("/proc").iterdir():
        if not p.name.isdigit():
            continue
        try:
            stat = (p / "stat").read_text()
            comm = stat.split("(")[1].rsplit(")", 1)[0]
            status = (p / "status").read_text()
            rss = 0
            if "VmRSS:" in status:
                rss = int(status.split("VmRSS:")[1].split()[0]) * 1024
        except (OSError, IndexError, ValueError):
            continue
        rows.append({"pid": int(p.name), "name": comm, "cpu": 0.0, "rss": rss, "user": ""})
    rows.sort(key=lambda x: x["rss"], reverse=True)
    return rows[:80]


def _start_time(pid: int) -> str:
    """The kernel's start time of a process: with the PID it names one process for good."""
    try:
        return (Path("/proc") / str(pid) / "stat").read_text().rsplit(")", 1)[1].split()[19]
    except (OSError, IndexError):
        return ""


def _kill(pid: int) -> dict:
    if pid <= 1:
        return {"ok": False, "error": "refusing to signal PID %d" % pid}
    if pid == os.getpid():
        return {"ok": False, "error": "refusing to kill the helper"}
    start = _start_time(pid)        # read before the prompt, checked again by the root helper
    try:
        os.kill(pid, signal.SIGTERM)
        return {"ok": True, "pid": pid, "signal": "SIGTERM"}
    except PermissionError:
        if not start:
            return {"ok": False, "error": "process %d could not be identified, so it was left alone" % pid}
        ok, err = _root_verb("kill", "%d:%s" % (pid, start))
        if ok:
            return {"ok": True, "pid": pid, "signal": "SIGTERM", "elevated": True}
        return {"ok": False, "error": err}
    except ProcessLookupError:
        return {"ok": False, "error": "process %d already gone" % pid}
    except Exception as e:
        return {"ok": False, "error": str(e)}


def _default_profiles() -> list:
    return [
        {"name": "Silent", "governor": "powersave", "boost": False,
         "fan_pwm_pct": 20, "fan_mode": "low",
         "description": "Quiet & cool — minimal fan noise"},
        {"name": "Balanced", "governor": "schedutil", "boost": True,
         "fan_pwm_pct": 50, "fan_mode": "low",
         "description": "Smart everyday performance"},
        {"name": "Performance", "governor": "performance", "boost": True,
         "fan_pwm_pct": 80, "fan_mode": "max",
         "description": "Full speed for demanding tasks"},
        {"name": "Beast Mode", "governor": "performance", "boost": True,
         "fan_pwm_pct": 100, "fan_mode": "max",
         "description": "Maximum everything — hold on"},
    ]


def _is_list(d) -> bool:
    return isinstance(d, list)


def _load_profiles(change: bool = False) -> list:
    """The profiles; the starting set when none are saved yet. Looking writes nothing (T-0151): it replaced a damaged
    file by the starting set. `change`: a save follows, so a damaged file is set aside now, and a copy is kept of one
    with entries that are no profiles."""
    note = ""
    for f in (PROFILES, *LEGACY_PROFILES):
        data, said = _safe.read_json(f, validate=_is_list, look=not change or f != PROFILES)
        good = [p for p in data or [] if isinstance(p, dict)]
        if f == PROFILES:
            note = _safe.keep_copy(f) if change and good != (data or []) else said
            if change and note:
                _safe.tell("Hardware", note)
            if _safe.unreadable(f):
                return []
        if good:
            return good
    return _default_profiles()


def _save_profiles(ps: list) -> str:
    """"" or why it was not saved."""
    return _safe.write_json(PROFILES, ps, indent=2, validate=_is_list)


def _change_profiles(fn) -> int:
    """Read, change, save, answer. fn(profiles) -> (the list to save or None, the answer)."""
    with _safe.locked(PROFILES):
        ps = _load_profiles(change=True)
        err = _safe.unreadable(PROFILES)
        if not err:
            new, answer = fn(ps)
            if new is None:
                _out(answer)
                return 1
            err = _save_profiles(new)
    _out({"ok": False, "error": err} if err else answer)
    return 1 if err else 0


def _find_profile(ps: list, key: str):
    key = (key or "").strip()
    if not key:
        return None, -1
    if key.isdigit():
        i = int(key)
        if 0 <= i < len(ps):
            return ps[i], i
    low = key.lower()
    for i, p in enumerate(ps):
        if str(p.get("name", "")).lower() == low:
            return p, i
    return None, -1


def _rgb_probe() -> dict:
    which = _run(["which", "openrgb"], timeout=1)
    if not which or which.returncode != 0:
        return {"backed": False, "binary": False, "devices": [], "n": 0}
    r = _run(["openrgb", "--list-devices"], timeout=6)
    out = ""
    if r:
        out = (r.stdout or "") + (r.stderr or "")
    devices = []
    for m in re.finditer(r"^(\d+):\s+(.+)$", out, re.MULTILINE):
        devices.append({"id": int(m.group(1)), "name": m.group(2).strip()})
    return {
        "backed": len(devices) > 0,
        "binary": True,
        "devices": devices,
        "n": len(devices),
        "names": list(RGB_PALETTE.keys()),
        "colors": RGB_PALETTE,          # what each name sends to the lamp: the page paints its swatches in these
    }


def _rgb_set(name: str) -> dict:
    probe = _rgb_probe()
    if not probe.get("backed"):
        return {"ok": False, "error": "OpenRGB found no controllable devices", "rgb": probe}
    key = (name or "").strip()
    hex_col = RGB_PALETTE.get(key) or RGB_PALETTE.get(key.title())
    if not hex_col:
        return {"ok": False, "error": "unknown palette name", "names": list(RGB_PALETTE.keys())}
    r = _run(["openrgb", "--mode", "static", "--color", hex_col.lstrip("#")], timeout=8)
    if r and r.returncode == 0:
        return {"ok": True, "name": key, "hex": hex_col, "rgb": probe}
    err = (r.stderr or r.stdout or "openrgb failed").strip() if r else "openrgb failed"
    return {"ok": False, "error": err, "name": key, "hex": hex_col, "rgb": probe}


def _rgb_mode(mode: str) -> dict:
    probe = _rgb_probe()
    if not probe.get("backed"):
        return {"ok": False, "error": "OpenRGB found no controllable devices", "rgb": probe}
    mode = (mode or "static").strip().lower()
    cmd = ["openrgb", "--mode", mode]
    r = _run(cmd, timeout=8)
    if r and r.returncode == 0:
        return {"ok": True, "mode": mode, "rgb": probe}
    err = (r.stderr or r.stdout or "openrgb failed").strip() if r else "openrgb failed"
    return {"ok": False, "error": err, "mode": mode, "rgb": probe}


def _power_set(mode: str) -> dict:
    mode = (mode or "").strip()
    if not mode:
        return {"ok": False, "error": "no power mode given"}
    r = _run(["powerprofilesctl", "set", mode], timeout=5)
    if r and r.returncode == 0:
        return {"ok": True, "active": mode, "power": _ppd()}
    err = (r.stderr or "powerprofilesctl failed").strip() if r else "powerprofilesctl not available"
    pp = Path("/sys/firmware/acpi/platform_profile")
    if pp.exists():
        ok, werr = _write_priv(pp, mode, "platform-profile", mode)
        if ok:
            return {"ok": True, "active": mode, "power": _ppd(), "via": "platform_profile"}
        err = werr or err
    return {"ok": False, "error": err, "power": _ppd()}


def _chassis_name(code: str) -> str:
    # SMBIOS chassis type codes (subset that matters on consumer machines).
    table = {
        "3": "Desktop", "4": "Low-profile desktop", "5": "Pizza box",
        "6": "Mini tower", "7": "Tower", "8": "Portable", "9": "Laptop",
        "10": "Notebook", "11": "Handheld", "13": "All-in-one",
        "14": "Subnotebook", "15": "Space-saving", "16": "Lunch box",
        "17": "Main server", "18": "Expansion", "23": "Rack mount",
        "30": "Tablet", "31": "Convertible", "32": "Detachable",
    }
    return table.get(str(code or "").strip(), "")


def _secure_boot() -> bool | None:
    """The SecureBoot EFI variable is 4 attribute bytes then one value byte.
    Read the raw node rather than shelling to a helper that may not be here;
    on a legacy-boot machine the variable is absent and the answer is None,
    not False — 'no UEFI' and 'Secure Boot off' are different facts."""
    guid = "8be4df61-93ca-11d2-aa0d-00e098032b8c"
    node = Path(f"/sys/firmware/efi/efivars/SecureBoot-{guid}")
    try:
        data = node.read_bytes()
    except OSError:
        return None
    if len(data) >= 5:
        return data[4] == 1
    return None


def _tpm() -> dict:
    root = Path("/sys/class/tpm")
    if not root.is_dir():
        return {"present": False}
    for t in sorted(root.iterdir()):
        ver = _read(t / "tpm_version_major")
        return {"present": True, "version": ver or "?"}
    return {"present": False}


def _inv_firmware() -> dict:
    dmi = Path("/sys/class/dmi/id")
    efi = Path("/sys/firmware/efi").is_dir()
    return {
        "vendor": _read(dmi / "sys_vendor"),
        "product": _read(dmi / "product_name"),
        "family": _read(dmi / "product_family"),
        "serial_present": (dmi / "product_serial").exists(),
        "board_vendor": _read(dmi / "board_vendor"),
        "board": _read(dmi / "board_name"),
        "bios_vendor": _read(dmi / "bios_vendor"),
        "bios_version": _read(dmi / "bios_version"),
        "bios_date": _read(dmi / "bios_date"),
        "chassis": _chassis_name(_read(dmi / "chassis_type")),
        "boot_mode": "UEFI" if efi else "Legacy BIOS",
        "secure_boot": _secure_boot(),
        "tpm": _tpm(),
        "kernel": os.uname().release,
        "arch": os.uname().machine,
        "host": os.uname().nodename,
    }


_CPU_FLAGS_OF_INTEREST = [
    ("svm", "AMD-V"), ("vmx", "VT-x"), ("aes", "AES-NI"),
    ("sha_ni", "SHA"), ("avx", "AVX"), ("avx2", "AVX2"),
    ("avx512f", "AVX-512"), ("sse4_2", "SSE4.2"), ("rdrand", "RDRAND"),
]


def _cache_bytes(sz: str) -> int:
    sz = (sz or "").strip().upper()
    m = re.match(r"([\d.]+)\s*([KMG]?)", sz)
    if not m:
        return 0
    n = float(m.group(1))
    return int(n * {"": 1, "K": 1024, "M": 1024 ** 2, "G": 1024 ** 3}[m.group(2)])


def _inv_cpu() -> dict:
    cpuinfo = {}
    try:
        for line in Path("/proc/cpuinfo").read_text().splitlines():
            if ":" in line:
                k, v = line.split(":", 1)
                cpuinfo.setdefault(k.strip(), v.strip())
    except OSError:
        pass
    flags = set(cpuinfo.get("flags", "").split())
    feats = [{"flag": f, "label": lab, "on": f in flags} for f, lab in _CPU_FLAGS_OF_INTEREST]

    # Cache sizes and shared_cpu topology come straight from /sys, summed the
    # way lscpu does: per-level total plus instance count.
    caches = {}
    levels = {}
    for idx in sorted(Path("/sys/devices/system/cpu").glob("cpu[0-9]*/cache/index*")):
        lvl = _read(idx / "level")
        typ = _read(idx / "type")
        sz = _read(idx / "size")
        shared = _read(idx / "shared_cpu_list")
        if not lvl:
            continue
        key = f"L{lvl}{'i' if typ == 'Instruction' else ('d' if typ == 'Data' else '')}"
        levels.setdefault(key, {})[shared] = _cache_bytes(sz)
    for key, groups in levels.items():
        caches[key] = {"total": sum(groups.values()), "instances": len(groups)}

    def _lscpu():
        if not shutil.which("lscpu"):
            return {}
        r = _run(["lscpu", "-J"], timeout=4)
        if not (r and r.returncode == 0):
            return {}
        try:
            doc = json.loads(r.stdout)
        except ValueError:
            return {}
        flat = {}

        def walk(items):
            for it in items:
                flat[it.get("field", "").rstrip(":")] = it.get("data", "")
                if it.get("children"):
                    walk(it["children"])
        walk(doc.get("lscpu", []))
        return flat

    ls = _lscpu()

    def _int(v):
        try:
            return int(float(v))
        except (TypeError, ValueError):
            return None

    return {
        "model": cpuinfo.get("model name") or ls.get("Model name") or "",
        "vendor": cpuinfo.get("vendor_id") or ls.get("Vendor ID") or "",
        "arch": os.uname().machine,
        "family": cpuinfo.get("cpu family") or ls.get("CPU family") or "",
        "microcode": cpuinfo.get("microcode") or "",
        "sockets": _int(ls.get("Socket(s)")) or 1,
        "cores": _int(ls.get("Core(s) per socket")),
        "threads": os.cpu_count() or 1,
        "threads_per_core": _int(ls.get("Thread(s) per core")),
        "virt": ls.get("Virtualization") or "",
        "cache": caches,
        "features": feats,
    }


def _inv_gpu_caps() -> dict:
    caps = {"gl_renderer": "", "gl_version": "", "session": "",
            "vulkan": [], "vaapi_driver": "", "vaapi_profiles": 0}
    if shutil.which("glxinfo"):
        r = _run(["glxinfo", "-B"], timeout=6)
        if r and r.returncode == 0:
            for line in (r.stdout or "").splitlines():
                if "OpenGL renderer string:" in line:
                    caps["gl_renderer"] = line.split(":", 1)[1].strip()
                    caps["session"] = caps["gl_renderer"]
                elif "OpenGL version string:" in line:
                    caps["gl_version"] = line.split(":", 1)[1].strip()
    if shutil.which("vulkaninfo"):
        r = _run(["vulkaninfo", "--summary"], timeout=6)
        if r and r.returncode == 0:
            dev = None
            for line in (r.stdout or "").splitlines():
                # Each device is a `GPUn:` block; that header is the only
                # reliable delimiter, because the fields inside arrive in the
                # order apiVersion, deviceType, deviceName — the type lands
                # BEFORE the name, so keying records off the name scrambles
                # which type belongs to which GPU.
                if re.match(r"\s*GPU\d+:", line):
                    if dev and dev.get("name"):
                        caps["vulkan"].append(dev)
                    dev = {}
                    continue
                if dev is None:
                    continue
                m = re.search(r"deviceName\s*=\s*(.+)", line)
                if m:
                    dev["name"] = m.group(1).strip()
                m = re.search(r"driverInfo\s*=\s*(.+)", line)
                if m:
                    dev["driver"] = m.group(1).strip()
                m = re.search(r"deviceType\s*=\s*PHYSICAL_DEVICE_TYPE_(\w+)", line)
                if m:
                    dev["type"] = m.group(1).replace("_GPU", "").title()
                m = re.search(r"apiVersion\s*=\s*(\S+)", line)
                if m:
                    dev["api"] = m.group(1).strip()
            if dev and dev.get("name"):
                caps["vulkan"].append(dev)
    if shutil.which("vainfo"):
        r = _run(["vainfo"], timeout=6)
        if r and r.returncode == 0:
            text = (r.stdout or "") + (r.stderr or "")
            m = re.search(r"Driver version:\s*(.+)", text)
            if m:
                caps["vaapi_driver"] = m.group(1).strip()
            caps["vaapi_profiles"] = len(re.findall(r"VAProfile", text))
    # A short vendor tag from the live OpenGL renderer so the page can mark
    # which card in the GPU list is actually driving this session.
    low = caps["gl_renderer"].lower()
    if "nvidia" in low:
        caps["session_vendor"] = "nvidia"
    elif "amd" in low or "radeon" in low:
        caps["session_vendor"] = "amd"
    elif "intel" in low:
        caps["session_vendor"] = "intel"
    else:
        caps["session_vendor"] = ""
    return caps


def _smart(dev: str) -> dict:
    """A best-effort SMART read. smartctl needs root for the ATA/NVMe pass-
    through, so without privilege this returns {available: false} with the
    reason — the page then says 'needs elevated access' rather than drawing a
    blank health that reads as 'unknown = fine'."""
    if not shutil.which("smartctl"):
        return {"available": False, "reason": "smartctl not installed"}
    r = _run(["smartctl", "-j", "-H", "-A", dev], timeout=6)
    if not r:
        return {"available": False, "reason": "smartctl did not run"}
    try:
        doc = json.loads(r.stdout)
    except ValueError:
        return {"available": False, "reason": "smartctl gave no JSON"}
    msgs = doc.get("smartctl", {}).get("messages", [])
    for m in msgs:
        if "Permission denied" in m.get("string", ""):
            return {"available": False, "reason": "needs elevated access"}
    out = {"available": True}
    health = doc.get("smart_status", {})
    if "passed" in health:
        out["healthy"] = bool(health["passed"])
    poh = doc.get("power_on_time", {}).get("hours")
    if poh is not None:
        out["power_on_hours"] = poh
    pc = doc.get("power_cycle_count")
    if pc is not None:
        out["power_cycles"] = pc
    # NVMe wear and spare live under nvme_smart_health_information_log.
    nv = doc.get("nvme_smart_health_information_log", {})
    if nv:
        if "percentage_used" in nv:
            out["wear_pct"] = nv["percentage_used"]
        if "available_spare" in nv:
            out["spare_pct"] = nv["available_spare"]
        if "data_units_written" in nv:
            out["written_bytes"] = nv["data_units_written"] * 512 * 1000
    # SATA SSD wear is a vendor attribute; read the common one if present.
    for a in doc.get("ata_smart_attributes", {}).get("table", []):
        if a.get("id") == 177 or "Wear" in a.get("name", ""):
            out["wear_pct"] = 100 - a.get("value", 100)
    return out


def _disks_under(src: str, fstype: str = "", sysfs: Path = Path("/sys")) -> list:
    """The drives a mounted volume lies on, as the kernel links them: ["sdb"]. A partition stands in its drive's folder;
    what is made of others (encryption, LVM, RAID) names them in slaves/, and they are followed down to the drives; a
    btrfs names every device it is spread over. Links and names of sysfs only: no other program, no drive is woken.
    One link that cannot be read makes the whole answer [], for half of it could name one drive where there are two."""
    top = os.path.basename(os.path.realpath(src))
    names = [top] if top else []
    if fstype == "btrfs":
        names = next((m for m in ([d.name for d in _ls(p)] for p in sysfs.glob("fs/btrfs/*/devices")) if top in m), [])
    found, todo = set(), [(n, 0) for n in names]
    while todo:
        name, depth = todo.pop()
        link = sysfs / "class/block" / name
        if depth > 8 or not link.exists():
            return []
        node = Path(os.path.realpath(link))
        if (node / "partition").exists():
            node = node.parent
        under = _ls(node / "slaves")
        if under:
            todo += [(u.name, depth + 1) for u in under]
        elif (node / "device").exists():
            found.add(node.name)
        else:
            return []
    return sorted(found)


def _inv_storage() -> dict:
    disks = []
    for blk in sorted(Path("/sys/block").glob("*")):
        name = blk.name
        if name.startswith(("zram", "loop", "ram", "dm-", "md")):
            continue
        dev = blk / "device"
        if not dev.exists():
            continue
        model = _read(dev / "model") or _read(blk / "device/model") or ""
        size_sectors = _read_int(blk / "size")
        rota = _read_int(blk / "queue/rotational")
        # Transport: nvme by name; USB is whatever sits on a usb* bus in the
        # resolved device path (a fixed USB disk is not "removable", so the
        # removable flag alone misses it); everything else is treated as SATA.
        if name.startswith("nvme"):
            tran = "nvme"
        else:
            real = os.path.realpath(blk)
            if "/usb" in real:
                tran = "usb"
            elif _read_int(blk / "removable") == 1:
                tran = "removable"
            else:
                tran = "sata"
        temp = _hwmon_temp(dev)
        disks.append({
            "name": name,
            "model": model.strip(),
            "size": size_sectors * 512 if size_sectors is not None else None,
            "tran": tran,
            "rotational": bool(rota) if rota is not None else None,
            "temp": temp,
            "smart": _smart(f"/dev/{name}"),
        })

    mounts = []
    seen = set()
    r = _run(["findmnt", "-rnb", "-o", "SOURCE,FSTYPE,SIZE,USED,AVAIL,TARGET",
              "-t", "btrfs,ext4,ext3,xfs,vfat,f2fs,exfat,ntfs,ntfs3"], timeout=4)
    if r and r.returncode == 0:
        for line in (r.stdout or "").splitlines():
            parts = line.split()
            if len(parts) < 6:
                continue
            src, fstype, size, used, avail, target = parts[:6]
            # Btrfs subvolumes are all the same filesystem wearing different
            # `dev[/@subvol]` names and identical size/used — collapse them to
            # one bar (the first, which findmnt lists as the root) so a single
            # disk is not drawn as eight identical meters.
            base = src.split("[", 1)[0]
            if base in seen:
                continue
            seen.add(base)
            try:
                sz, us, av = int(size), int(used), int(avail)
            except ValueError:
                continue
            mounts.append({
                "src": base, "fstype": fstype, "size": sz, "used": us,
                "avail": av, "pct": round(100.0 * us / sz, 1) if sz else 0,
                "target": target, "disks": _disks_under(base, fstype),
            })
    return {"disks": disks, "mounts": mounts}


def _inv_pci() -> list:
    if not shutil.which("lspci"):
        return []
    r = _run(["lspci", "-mm"], timeout=4)
    if not (r and r.returncode == 0):
        return []
    out = []
    for line in (r.stdout or "").splitlines():
        # -mm quotes each field: slot "Class" "Vendor" "Device" ...
        fields = re.findall(r'"([^"]*)"|(\S+)', line)
        vals = [a or b for a, b in fields]
        if len(vals) < 4:
            continue
        out.append({"slot": vals[0], "cls": vals[1],
                    "vendor": vals[2], "device": vals[3]})
    return out


def _inv_usb() -> list:
    out = []
    root = Path("/sys/bus/usb/devices")
    if not root.is_dir():
        return out
    for d in sorted(root.iterdir()):
        product = _read(d / "product")
        if not product:
            continue
        # Skip the root hubs the kernel names after itself; they are the
        # controller, not a device someone plugged in.
        manuf = _read(d / "manufacturer") or ""
        if "Linux" in manuf and "root hub" in product.lower():
            continue
        if product.startswith("xHCI Host Controller"):
            continue
        speed = _read_int(d / "speed")
        out.append({"product": product.strip(),
                    "manufacturer": manuf.strip(),
                    "speed_mbps": speed})
    return out


def _inv_displays() -> list:
    if not shutil.which("hyprctl"):
        return []
    r = _run(["hyprctl", "-j", "monitors"], timeout=3)
    if not (r and r.returncode == 0):
        return []
    try:
        mons = json.loads(r.stdout)
    except ValueError:
        return []
    out = []
    for m in mons:
        make = m.get("make", "")
        model = m.get("model", "")
        desc = " ".join(x for x in (make, model) if x).strip() or m.get("description", "")
        out.append({
            "name": m.get("name", ""),
            "desc": desc,
            "width": m.get("width"),
            "height": m.get("height"),
            "refresh": round(m.get("refreshRate", 0), 2),
            "scale": m.get("scale"),
            "focused": m.get("focused", False),
        })
    return out


def _inv_inputs() -> list:
    names = []
    try:
        text = Path("/proc/bus/input/devices").read_text()
    except OSError:
        return names
    for m in re.finditer(r'N: Name="([^"]+)"', text):
        nm = m.group(1)
        if nm not in names:
            names.append(nm)
    return names


def inventory() -> dict:
    """The static, expensive half of the picture — everything that does not
    move second to second and that leans on external tools. The page fetches
    this ONCE when it opens (and on an explicit re-scan), never on the live
    poll, so glxinfo and lspci do not run four times a minute."""
    return {
        "ok": True,
        "firmware": _inv_firmware(),
        "cpu": _inv_cpu(),
        "gpu_caps": _inv_gpu_caps(),
        "storage": _inv_storage(),
        "pci": _inv_pci(),
        "usb": _inv_usb(),
        "displays": _inv_displays(),
        "inputs": _inv_inputs(),
        "kernel": _kernel_state(),
        "printer": _printer().get("default", ""),
    }

# ── DEEP (2026-12-01): every component, its driver, every sensor, a report ──
# Everything below is READ-ONLY: sysfs/procfs reads plus lspci/lsusb/udevadm
# for names. Nothing is opened as a device, nothing is written except the
# report file the person asked for (a NEW file, never an overwrite). Serial
# numbers, MAC addresses and asset tags are never collected, so an exported
# report can be shared without leaking them.

_PCI_CAT = {
    "00": "system", "01": "storage", "02": "net", "03": "display", "04": "audio",
    "05": "system", "06": "system", "07": "system", "08": "system", "09": "input",
    "0a": "system", "0b": "cpu", "0c": "system", "0d": "net", "0e": "system",
    "0f": "net", "10": "system", "11": "system", "12": "system", "13": "system",
}
_USB_CLASS = {
    "00": "Per-interface", "01": "Audio", "02": "Communications", "03": "Human interface",
    "05": "Physical", "06": "Imaging", "07": "Printer", "08": "Mass storage", "09": "Hub",
    "0a": "CDC data", "0b": "Smart card", "0d": "Content security", "0e": "Video",
    "0f": "Personal healthcare", "10": "Audio/Video", "11": "Billboard", "12": "USB-C bridge",
    "dc": "Diagnostic", "e0": "Wireless", "ef": "Miscellaneous", "fe": "Application specific",
    "ff": "Vendor specific",
}
_INPUT_BUS = {"0001": "PCI", "0003": "USB", "0005": "Bluetooth", "0006": "Virtual", "0010": "ISA",
              "0011": "PS/2 (i8042)", "0018": "I²C", "0019": "Host (ACPI)", "001c": "SPI"}
_TAINT = [
    ("P", "proprietary module loaded"), ("F", "module force-loaded"), ("S", "SMP-unsafe CPU"),
    ("R", "module force-unloaded"), ("M", "machine-check exception"), ("B", "bad memory page"),
    ("U", "taint requested by user space"), ("D", "kernel oops"), ("A", "ACPI table overridden"),
    ("W", "kernel warning issued"), ("C", "staging driver loaded"), ("I", "firmware bug workaround"),
    ("O", "out-of-tree module loaded"), ("E", "unsigned module loaded"), ("L", "soft lockup"),
    ("K", "live-patched"), ("X", "auxiliary taint"), ("T", "struct randomisation"), ("N", "test taint"),
]


def _ls(p: Path) -> list:
    """sorted(p.iterdir()) that never raises: sysfs has nodes that answer EIO (e.g. a module's
    drivers/ with a dangling link), and one bad node must not blank the whole view."""
    try:
        return sorted(p.iterdir())
    except OSError:
        return []


def _lnk(p: Path) -> str:
    """Basename a symlink points at, '' when absent."""
    try:
        return os.path.basename(os.readlink(p))
    except OSError:
        return ""


def _hexid(p: Path) -> str:
    s = _read(p).lower()
    return s[2:] if s.startswith("0x") else s


def _drv_module(dev: Path) -> tuple[str, str]:
    """(driver, module) bound to a sysfs device. A driver with no module link is built into the kernel."""
    drv = _lnk(dev / "driver")
    if not drv:
        return "", ""
    mod = _lnk(dev / "driver" / "module")
    return drv, (mod or "built-in")


def _pm(dev: Path) -> str:
    st = _read(dev / "power" / "runtime_status")
    return {"active": "active", "suspended": "suspended (saving power)", "unsupported": "always on"}.get(st, st)


def _lspci_names() -> dict:
    out = {}
    if not shutil.which("lspci"):
        return out
    r = _run(["lspci", "-vmmnnD"], timeout=6)
    if not (r and r.returncode == 0):
        return out
    cur = {}
    for line in (r.stdout or "").splitlines() + [""]:
        if not line.strip():
            if cur.get("Slot"):
                out[cur["Slot"]] = cur
            cur = {}
            continue
        k, _, v = line.partition(":")
        cur[k.strip()] = re.sub(r"\s*\[[0-9a-fA-F]{4}\]$", "", v.strip())
    return out


def _lsusb_names() -> dict:
    out = {}
    if not shutil.which("lsusb"):
        return out
    r = _run(["lsusb"], timeout=4)
    for line in ((r.stdout if r else "") or "").splitlines():
        m = re.match(r"Bus \d+ Device \d+: ID ([0-9a-f]{4}:[0-9a-f]{4})\s*(.*)$", line)
        if m:
            out[m.group(1)] = m.group(2).strip()
    return out


def _dev(cat, name, vendor="", bus="", addr="", ids="", driver="", module="", path="", problem="", props=None, kind=""):
    return {"cat": cat, "name": name or "Unknown device", "vendor": vendor or "", "bus": bus, "addr": addr,
            "ids": ids, "driver": driver, "module": module, "path": path, "problem": problem,
            "kind": kind, "props": [p for p in (props or []) if p and p[1] not in (None, "")]}


def _owner(real: str, index: list) -> int:
    """Index of the catalogued device whose sysfs path is the longest prefix of `real`."""
    best, blen = -1, 0
    for i, d in enumerate(index):
        p = d.get("_real", "")
        if p and (real == p or real.startswith(p + "/")) and len(p) > blen:
            best, blen = i, len(p)
    return best


def _edid_monitor(blob: bytes) -> dict:
    if len(blob) < 128 or blob[:8] != b"\x00\xff\xff\xff\xff\xff\xff\x00":
        return {}
    w = (blob[8] << 8) | blob[9]
    mfg = "".join(chr(((w >> s) & 0x1F) + 64) for s in (10, 5, 0))
    name = ""
    for off in (54, 72, 90, 108):
        d = blob[off:off + 18]
        if d[0:3] == b"\x00\x00\x00" and d[3] == 0xFC:
            name = d[5:18].split(b"\n")[0].decode("ascii", "replace").strip()
    cm_w, cm_h = blob[21], blob[22]
    diag = round(((cm_w ** 2 + cm_h ** 2) ** 0.5) / 2.54, 1) if cm_w and cm_h else None
    year = 1990 + blob[17] if blob[17] else None
    return {"mfg": mfg, "name": name, "w_cm": cm_w, "h_cm": cm_h, "diag_in": diag, "year": year,
            "edid": "%d.%d" % (blob[18], blob[19])}


def _inv_devices() -> dict:
    """The Device-Manager picture: every device once, grouped by what it does, each with
    its driver, kernel module, IDs, bus address and the properties a person would check."""
    devs: list = []
    names = _lspci_names()
    root = Path("/sys/bus/pci/devices")
    for d in _ls(root):
        slot = d.name
        nm = names.get(slot, {})
        cls = _hexid(d / "class")
        code = cls[:4]
        cat = _PCI_CAT.get(cls[:2], "system")
        if code == "0c03":
            cat = "usb"
        drv, mod = _drv_module(d)
        vid, pid = _hexid(d / "vendor"), _hexid(d / "device")
        sv, sd = _hexid(d / "subsystem_vendor"), _hexid(d / "subsystem_device")
        link = ""
        cs, cw = _read(d / "current_link_speed"), _read(d / "current_link_width")
        ms, mw = _read(d / "max_link_speed"), _read(d / "max_link_width")
        if cs and cw and cw != "0" and "Unknown" not in cs:
            link = "%s ×%s" % (cs.replace(" PCIe", ""), cw)
            if ms and mw and (ms != cs or mw != cw):
                link += "  (max %s ×%s)" % (ms.replace(" PCIe", ""), mw)
        props = [
            ["Device", nm.get("Device", "")], ["Vendor", nm.get("Vendor", "")],
            ["Class", "%s [%s]" % (nm.get("Class", ""), code)],
            ["Subsystem", " ".join(x for x in (nm.get("SVendor", ""), nm.get("SDevice", "")) if x)],
            ["PCI ID", "%s:%s" % (vid, pid)], ["Subsystem ID", "%s:%s" % (sv, sd) if sv else ""],
            ["Revision", _hexid(d / "revision")], ["Bus address", slot],
            ["Driver", drv or "none"], ["Kernel module", mod],
            ["PCIe link", link], ["Power state", _read(d / "power_state")], ["Runtime power", _pm(d)],
            ["IRQ", _read(d / "irq") if _read(d / "irq") not in ("", "0") else ""],
            ["IOMMU group", _lnk(d / "iommu_group")],
        ]
        problem = ""
        if not drv and code not in ("0600",) and cls[:2] not in ("06",):
            problem = "No driver is bound to this device. It may be unused, or unsupported by this kernel."
        e = _dev(cat, nm.get("Device", "") or ("PCI device " + slot), nm.get("Vendor", ""), "PCI", slot,
                 "%s:%s" % (vid, pid), drv, mod, str(d), problem, props, nm.get("Class", ""))
        e["_real"] = os.path.realpath(d)
        devs.append(e)

    usbn = _lsusb_names()
    root = Path("/sys/bus/usb/devices")
    for d in _ls(root):
        if ":" in d.name or not (d / "idVendor").exists():
            continue
        vid, pid = _hexid(d / "idVendor"), _hexid(d / "idProduct")
        ids = "%s:%s" % (vid, pid)
        hub_root = d.name.startswith("usb")
        product = _read(d / "product") or usbn.get(ids, "")
        manuf = _read(d / "manufacturer")
        if hub_root:
            ver = _read(d / "version").strip()
            product = "USB %s root hub (bus %s)" % (ver, _read(d / "busnum"))
        ifaces, drivers, classes = [], [], []
        for it in sorted(root.glob(d.name + ":*")):
            ic = _hexid(it / "bInterfaceClass")
            idrv, imod = _drv_module(it)
            ifaces.append("%s %s → %s" % (it.name.split(":")[-1], _USB_CLASS.get(ic, ic), idrv or "no driver"))
            classes.append(ic)
            if idrv and idrv not in drivers:
                drivers.append(idrv)
        cat = "usb"
        if "0e" in classes:
            cat = "camera"
        elif "e0" in classes or "btusb" in drivers:
            cat = "bluetooth"
        elif "01" in classes and "snd-usb-audio" in drivers:
            cat = "audio"
        mods = []
        for it in sorted(root.glob(d.name + ":*")):
            m = _drv_module(it)[1]
            if m and m not in mods:
                mods.append(m)
        speed = _read_int(d / "speed")
        mp = _read(d / "bMaxPower")
        problem = ""
        if not hub_root and ifaces and not drivers:
            problem = "No driver is bound to any of this device's interfaces."
        props = [
            ["Product", product], ["Manufacturer", manuf], ["USB ID", ids],
            ["Class", _USB_CLASS.get(_hexid(d / "bDeviceClass"), "")],
            ["USB version", _read(d / "version").strip()], ["Speed", ("%s Mb/s" % speed) if speed else ""],
            ["Bus / device", "%s / %s" % (_read(d / "busnum"), _read(d / "devnum"))], ["Port path", d.name],
            ["Max power", mp], ["Removable", _read(d / "removable")],
            ["Interfaces", "; ".join(ifaces)], ["Driver", ", ".join(drivers) or ("hub" if hub_root else "none")],
            ["Kernel module", ", ".join(mods)], ["Runtime power", _pm(d)],
        ]
        e = _dev(cat, product or ("USB device " + ids), manuf or usbn.get(ids, ""), "USB", d.name, ids,
                 ", ".join(drivers) or ("hub" if hub_root else ""), ", ".join(mods), str(d), problem, props,
                 "Root hub" if hub_root else _USB_CLASS.get(classes[0], "") if classes else "")
        e["_real"] = os.path.realpath(d)
        devs.append(e)

    # Sound: ALSA cards, their codecs and endpoints, folded onto the controller they belong to.
    pcm = _read(Path("/proc/asound/pcm")).splitlines()
    for c in sorted(Path("/sys/class/sound").glob("card[0-9]*")):
        n = c.name[4:]
        a = Path("/proc/asound") / c.name
        idn = _read(a / "id")
        cards = _read(Path("/proc/asound/cards"))
        longname = ""
        m = re.search(r"^\s*%s \[[^\]]*\]: ([^\n]*)\n\s*([^\n]*)" % n, cards, re.M)
        if m:
            longname = m.group(1).split(" - ")[-1].strip()
        codecs = []
        for cf in sorted(a.glob("codec#*")):
            t = _read(cf)
            cm = re.search(r"^Codec: (.*)$", t, re.M)
            vm = re.search(r"^Vendor Id: (0x[0-9a-f]+)", t, re.M)
            if cm:
                codecs.append(cm.group(1).strip() + ((" (" + vm.group(1) + ")") if vm else ""))
        play, cap = [], []
        for line in pcm:
            if line.startswith("%02d-" % int(n)):
                parts = [x.strip() for x in line.split(":")]
                label = parts[1] if len(parts) > 1 else ""
                if "playback" in line:
                    play.append(label)
                if "capture" in line:
                    cap.append(label)
        extra = [["ALSA card", "%s · %s" % (n, idn)], ["Card name", longname],
                 ["Codecs", "; ".join(codecs)], ["Playback endpoints", ", ".join(play)],
                 ["Capture endpoints", ", ".join(cap)]]
        i = _owner(os.path.realpath(c / "device"), devs)
        if i >= 0:
            devs[i]["props"] += [p for p in extra if p[1]]
            devs[i]["cat"] = "audio"
        else:
            drv, mod = _drv_module(c / "device")
            devs.append(_dev("audio", longname or idn, "", "Sound", c.name, "", drv, mod, str(c), "", extra, "Sound card"))

    # Cameras: the V4L nodes each camera exposes (one per stream: colour, IR, metadata).
    for v in sorted(Path("/sys/class/video4linux").glob("video*")):
        i = _owner(os.path.realpath(v / "device"), devs)
        nm = _read(v / "name")
        if i >= 0:
            devs[i]["cat"] = "camera"
            devs[i]["props"].append(["Video node", "/dev/%s · %s" % (v.name, nm)])
            if "IR" in nm.split():
                if not any(p[0] == "Infrared (face sign-in)" for p in devs[i]["props"]):
                    devs[i]["props"].append(["Infrared (face sign-in)", "yes"])
    # Bluetooth controllers.
    for h in sorted(Path("/sys/class/bluetooth").glob("hci[0-9]*")):
        i = _owner(os.path.realpath(h / "device"), devs)
        if i >= 0:
            devs[i]["cat"] = "bluetooth"
            devs[i]["props"].append(["Controller", h.name])
    # Network interfaces onto their adapters.
    for nif in _ls(Path("/sys/class/net")):
        if not (nif / "device").exists():
            continue
        i = _owner(os.path.realpath(nif / "device"), devs)
        if i < 0:
            continue
        wifi = (nif / "wireless").exists() or (nif / "phy80211").exists()
        sp = _read_int(nif / "speed")
        devs[i]["cat"] = "net"
        devs[i]["props"].append(["Interface", "%s · %s · %s%s" % (
            nif.name, "Wi-Fi" if wifi else "Ethernet", _read(nif / "operstate"),
            (" · %s Mb/s" % sp) if sp and sp > 0 else "")])

    # Displays: DRM connectors and the monitor on each one, from its EDID (no compositor needed).
    for con in sorted(Path("/sys/class/drm").glob("card*-*")):
        st = _read(con / "status")
        card = con.name.split("-", 1)[0]
        cname = con.name.split("-", 1)[1]
        gi = _owner(os.path.realpath(Path("/sys/class/drm") / card / "device"), devs)
        if gi >= 0:
            devs[gi]["props"].append(["Output " + cname, st + ((" · " + _read(con / "enabled")) if st == "connected" else "")])
        if st != "connected":
            continue
        try:
            blob = (con / "edid").read_bytes()
        except OSError:
            blob = b""
        mon = _edid_monitor(blob)
        modes = _read(con / "modes").splitlines()
        props = [["Connector", cname], ["Graphics card", devs[gi]["name"] if gi >= 0 else card],
                 ["Native mode", modes[0] if modes else ""], ["Modes offered", str(len(modes)) if modes else ""],
                 ["Maker code", mon.get("mfg", "")], ["Model", mon.get("name", "")],
                 ["Size", ("%d × %d cm · %s″" % (mon["w_cm"], mon["h_cm"], mon["diag_in"])) if mon.get("diag_in") else ""],
                 ["Made", str(mon.get("year") or "")], ["EDID version", mon.get("edid", "")]]
        devs.append(_dev("monitor", mon.get("name") or ("Built-in display" if cname.startswith("eDP") else cname),
                         mon.get("mfg", ""), "DRM", con.name, "", devs[gi]["driver"] if gi >= 0 else "",
                         devs[gi]["module"] if gi >= 0 else "", str(con), "", props,
                         "Built-in panel" if cname.startswith("eDP") else "External monitor"))

    # Disks (block level), each with its controller's driver.
    for b in _ls(Path("/sys/block")):
        if re.match(r"^(loop|ram|zram|dm-|md|sr|fd)", b.name) or not (b / "device").exists():
            continue
        dv = b / "device"
        sectors = _read_int(b / "size") or 0
        model = (_read(dv / "model") or "").strip()
        vend = (_read(dv / "vendor") or "").strip()
        rot = _read(b / "queue" / "rotational") == "1"
        sch = re.search(r"\[([^\]]+)\]", _read(b / "queue" / "scheduler"))
        parts = len([p for p in _ls(b) if p.name.startswith(b.name)])
        real = os.path.realpath(dv)
        tran = "NVMe" if b.name.startswith("nvme") else ("USB" if "/usb" in real else ("SD/MMC" if b.name.startswith("mmc") else "SATA/SCSI"))
        drv, mod = _drv_module(dv)
        if not drv and b.name.startswith("nvme"):
            drv, mod = _drv_module(dv.parent) if (dv.parent / "driver").exists() else ("nvme", "nvme")
        props = [["Model", model], ["Vendor", vend], ["Capacity", "%.1f GB" % (sectors * 512 / 1e9) if sectors else "no media"],
                 ["Connection", tran], ["Media", "spinning disk" if rot else "solid state"],
                 ["Firmware", _read(dv / "firmware_rev") or _read(dv / "rev")],
                 ["Logical / physical block", "%s / %s bytes" % (_read(b / "queue" / "logical_block_size"), _read(b / "queue" / "physical_block_size"))],
                 ["I/O scheduler", sch.group(1) if sch else ""], ["Partitions", str(parts)],
                 ["Removable", "yes" if _read(b / "removable") == "1" else "no"], ["Device node", "/dev/" + b.name],
                 ["Driver", drv]]
        devs.append(_dev("storage", model or b.name, vend, tran, b.name, "", drv, mod, str(b), "", props, "Disk drive"))

    # Input devices from the kernel's own list.
    try:
        blocks = Path("/proc/bus/input/devices").read_text().strip().split("\n\n")
    except OSError:
        blocks = []
    for blk in blocks:
        f = {}
        for line in blk.splitlines():
            k, _, v = line.partition(": ")
            f.setdefault(k.strip(), []).append(v)
        nm = re.search(r'Name="([^"]*)"', blk)
        nm = nm.group(1) if nm else "Input device"
        bus = re.search(r"Bus=([0-9a-f]+) Vendor=([0-9a-f]+) Product=([0-9a-f]+)", blk)
        handlers = (f.get("H", [""])[0].replace("Handlers=", "")).split()
        ev = re.search(r"B: EV=([0-9a-f]+)", blk)
        evb = int(ev.group(1), 16) if ev else 0
        low = nm.lower()
        if "touchpad" in low or "trackpad" in low:
            kind = "Touchpad"
        elif "kbd" in handlers and ("keyboard" in low or evb & 0x100000):
            kind = "Keyboard"
        elif any(h.startswith("mouse") for h in handlers):
            kind = "Mouse / pointer"
        elif "lid" in low or "switch" in low or (evb & 0x20 and not evb & 0x2):
            kind = "Switch"
        elif "button" in low:
            kind = "Button"
        elif "hdmi" in low or "headphone" in low or "mic" in low or "jack" in low:
            kind = "Audio jack"
        elif "hotkey" in low or "video bus" in low or "wmi" in low:
            kind = "Hotkeys"
        elif "kbd" in handlers:
            kind = "Keys"
        else:
            kind = "Input"
        sysfs = re.search(r"S: Sysfs=(\S+)", blk)
        spath = Path("/sys" + sysfs.group(1)) if sysfs else None
        drv, mod = _drv_module(spath / "device") if spath else ("", "")
        ids = ("%s:%s" % (bus.group(2), bus.group(3))) if bus else ""
        props = [["Name", nm], ["Kind", kind], ["Bus", _INPUT_BUS.get(bus.group(1), bus.group(1)) if bus else ""],
                 ["ID", ids], ["Event handlers", " ".join(handlers)],
                 ["Physical path", (f.get("P", [""])[0].replace("Phys=", ""))], ["Driver", drv], ["Kernel module", mod]]
        devs.append(_dev("input", nm, "", _INPUT_BUS.get(bus.group(1), "") if bus else "", (spath.name if spath else ""),
                         ids, drv, mod, str(spath or ""), "", props, kind))

    # Power supplies: batteries, the charger, USB-C ports.
    for ps in _ls(Path("/sys/class/power_supply")):
        typ = _read(ps / "type")
        drv, mod = _drv_module(ps / "device")
        def wh(k):
            v = _read_int(ps / k)
            return v / 1e6 if v is not None else None
        efd, ef = wh("energy_full_design"), wh("energy_full")
        if efd is None:
            cfd, cf, vmin = _read_int(ps / "charge_full_design"), _read_int(ps / "charge_full"), _read_int(ps / "voltage_min_design")
            if cfd and vmin:
                efd = cfd * vmin / 1e12
                ef = (cf or 0) * vmin / 1e12
        props = [["Type", typ], ["Manufacturer", _read(ps / "manufacturer")], ["Model", _read(ps / "model_name")],
                 ["Technology", _read(ps / "technology")], ["Status", _read(ps / "status")],
                 ["Charge", (_read(ps / "capacity") + " %") if _read(ps / "capacity") else ""],
                 ["Design capacity", ("%.1f Wh" % efd) if efd else ""], ["Full-charge capacity", ("%.1f Wh" % ef) if ef else ""],
                 ["Health", ("%.0f %%" % (100 * ef / efd)) if (ef and efd) else ""],
                 ["Charge cycles", _read(ps / "cycle_count") if _read(ps / "cycle_count") not in ("", "0") else ""],
                 ["Design voltage", ("%.2f V" % (_read_int(ps / "voltage_min_design") / 1e6)) if _read_int(ps / "voltage_min_design") else ""],
                 ["Plugged in", {"1": "yes", "0": "no"}.get(_read(ps / "online"), "")],
                 ["USB-C mode", _read(ps / "usb_type")], ["Driver", drv]]
        label = {"Battery": "Battery " + ps.name, "Mains": "AC adapter", "USB": "USB-C power port " + ps.name.split("-")[-1]}.get(typ, ps.name)
        if typ == "Battery" and _read(ps / "model_name"):
            label = "%s %s" % (_read(ps / "manufacturer"), _read(ps / "model_name"))
        devs.append(_dev("power", label.strip(), _read(ps / "manufacturer"), "ACPI" if typ != "USB" else "USB-C", ps.name, "",
                         drv, mod, str(ps), "", props, typ))

    # Sensor chips.
    for hw in _ls(Path("/sys/class/hwmon")):
        kinds = {}
        for f in _ls(hw):
            m = re.match(r"^(temp|fan|in|curr|power|energy|freq|humidity)\d+_input$", f.name)
            if m:
                kinds[m.group(1)] = kinds.get(m.group(1), 0) + 1
        drv, mod = _drv_module(hw / "device") if (hw / "device").exists() else ("", "")
        nm = _read(hw / "name") or hw.name
        props = [["Chip", nm], ["Channels", ", ".join("%d %s" % (v, {"temp": "temperature", "in": "voltage", "curr": "current"}.get(k, k)) for k, v in sorted(kinds.items()))],
                 ["Driver", drv or nm], ["Kernel module", mod], ["Node", hw.name]]
        devs.append(_dev("sensors", nm, "", "hwmon", hw.name, "", drv or nm, mod, str(hw), "", props, "Sensor chip"))

    # Memory modules (SMBIOS via udev; serial numbers deliberately left out).
    mem = _memory_modules()
    for mm in mem.get("modules", []):
        if not mm.get("size"):
            devs.append(_dev("memory", "Empty slot " + (mm.get("locator") or ""), "", "SMBIOS", mm.get("locator", ""), "",
                             "", "", "", "", [["Slot", mm.get("locator", "")], ["Bank", mm.get("bank", "")]], "Empty slot"))
            continue
        props = [["Slot", mm.get("locator", "")], ["Bank", mm.get("bank", "")], ["Size", "%d GB" % (mm["size"] // (1 << 30))],
                 ["Type", " ".join(x for x in (mm.get("type", ""), mm.get("type_detail", "")) if x)],
                 ["Speed", ("%s MT/s" % mm["speed"]) if mm.get("speed") else ""],
                 ["Configured speed", ("%s MT/s" % mm["configured_speed"]) if mm.get("configured_speed") else ""],
                 ["Manufacturer", mm.get("manufacturer", "")], ["Part number", mm.get("part", "")],
                 ["Form factor", mm.get("form_factor", "")], ["Rank", mm.get("rank", "")],
                 ["Data width", ("%s bit" % mm["data_width"]) if mm.get("data_width") else ""]]
        devs.append(_dev("memory", "%d GB %s %s" % (mm["size"] // (1 << 30), mm.get("type", ""), mm.get("form_factor", "")),
                         mm.get("manufacturer", ""), "SMBIOS", mm.get("locator", ""), "", "", "", "", "", props, "Memory module"))

    # Processor package and the CPU's own drivers.
    cpu = _inv_cpu()
    cpuf = Path("/sys/devices/system/cpu")
    devs.append(_dev("cpu", cpu.get("model", "Processor"), cpu.get("vendor", ""), "CPU", "package 0", "",
                     _read(cpuf / "cpufreq" / "policy0" / "scaling_driver"), "built-in", str(cpuf), "", [
                         ["Model", cpu.get("model", "")], ["Cores / threads", "%s / %s" % (cpu.get("cores", ""), cpu.get("threads", ""))],
                         ["Microcode", cpu.get("microcode", "")], ["Frequency driver", _read(cpuf / "cpufreq" / "policy0" / "scaling_driver")],
                         ["Idle driver", _read(cpuf / "cpuidle" / "current_driver")], ["Idle governor", _read(cpuf / "cpuidle" / "current_governor_ro") or _read(cpuf / "cpuidle" / "current_governor")],
                         ["Virtualisation", cpu.get("virt", "")]], "Processor"))

    # Firmware & security: what msinfo32 puts in its summary.
    fw = _inv_firmware()
    tpm = Path("/sys/class/tpm/tpm0")
    vul = []
    for v in _ls(cpuf / "vulnerabilities"):
        vul.append([v.name.replace("_", " "), _read(v)])
    iommu = [x.name for x in _ls(Path("/sys/class/iommu"))]
    acpi = [x.name for x in _ls(Path("/sys/firmware/acpi/tables")) if x.is_file()]
    devs.append(_dev("firmware", "System firmware (%s)" % (fw.get("boot_mode") or "BIOS"), fw.get("bios_vendor", ""), "Firmware", "", "",
                     "", "", "/sys/firmware", "", [
                         ["Firmware vendor", fw.get("bios_vendor", "")], ["Version", fw.get("bios_version", "")], ["Date", fw.get("bios_date", "")],
                         ["Firmware release", _read(Path("/sys/class/dmi/id/bios_release"))],
                         ["Embedded controller", _read(Path("/sys/class/dmi/id/ec_firmware_release"))],
                         ["Boot mode", fw.get("boot_mode", "")],
                         ["UEFI width", (_read(Path("/sys/firmware/efi/fw_platform_size")) + "-bit") if _read(Path("/sys/firmware/efi/fw_platform_size")) else ""],
                         ["Secure Boot", {True: "on", False: "off"}.get(fw.get("secure_boot"), "unknown")],
                         ["ACPI tables", "%d (%s)" % (len(acpi), ", ".join(acpi[:14]) + ("…" if len(acpi) > 14 else "")) if acpi else ""]],
                     "Firmware"))
    if tpm.exists():
        drv, mod = _drv_module(tpm / "device")
        devs.append(_dev("firmware", "Trusted Platform Module %s.0" % (_read(tpm / "tpm_version_major") or "?"), "", "TPM", "tpm0", "",
                         drv, mod, str(tpm), "", [["Version", _read(tpm / "tpm_version_major")], ["Driver", drv],
                                                  ["Description", _read(tpm / "device" / "description")]], "Security chip"))
    devs.append(_dev("firmware", "CPU security mitigations", "", "Kernel", "", "", "", "", str(cpuf / "vulnerabilities"),
                     "" if not any(x[1].lower().startswith("vulnerable") for x in vul) else "The kernel reports at least one CPU vulnerability as not mitigated.",
                     vul + [["IOMMU (DMA protection)", ("on · " + ", ".join(iommu)) if iommu else "off"]], "Security"))

    # Platform devices that have a driver: the firmware-described pieces (hotkeys, EC, RAPL…).
    plat = Path("/sys/bus/platform/devices")
    for d in _ls(plat):
        drv, mod = _drv_module(d)
        if not drv or drv in ("serial8250", "alarmtimer"):
            continue
        desc = _read(d / "firmware_node" / "description") or _read(d / "firmware_node" / "path")
        devs.append(_dev("system", d.name.split(".")[0].replace("_", " "), "", "Platform", d.name, _read(d / "firmware_node" / "hid"),
                         drv, mod, str(d), "", [["Device", d.name], ["Firmware node", desc], ["ACPI ID", _read(d / "firmware_node" / "hid")],
                                               ["Driver", drv], ["Kernel module", mod], ["Runtime power", _pm(d)]], "Platform device"))

    for e in devs:
        e.pop("_real", None)
    return {"ok": True, "devices": devs, "memory": mem,
            "problems": sum(1 for e in devs if e.get("problem"))}


def _memory_modules() -> dict:
    out = {"modules": []}
    if not shutil.which("udevadm"):
        return out
    r = _run(["udevadm", "info", "--query=property", "--path=/devices/virtual/dmi/id"], timeout=4)
    props = {}
    for line in ((r.stdout if r else "") or "").splitlines():
        k, _, v = line.partition("=")
        props[k] = v.strip()
    out["max_capacity"] = int(props.get("MEMORY_ARRAY_MAX_CAPACITY", "0") or 0)
    out["slots"] = int(props.get("MEMORY_ARRAY_NUM_DEVICES", "0") or 0)
    out["ecc"] = props.get("MEMORY_ARRAY_EC_TYPE", "")
    out["location"] = props.get("MEMORY_ARRAY_LOCATION", "")
    i = 0
    while ("MEMORY_DEVICE_%d_LOCATOR" % i) in props or ("MEMORY_DEVICE_%d_SIZE" % i) in props:
        g = lambda k: props.get("MEMORY_DEVICE_%d_%s" % (i, k), "")
        sz = g("SIZE")
        out["modules"].append({
            "locator": g("LOCATOR"), "bank": g("BANK_LOCATOR"), "size": int(sz) if sz.isdigit() else 0,
            "type": g("TYPE"), "type_detail": g("TYPE_DETAIL"), "speed": g("SPEED_MTS"),
            "configured_speed": g("CONFIGURED_SPEED_MTS"), "manufacturer": g("MANUFACTURER"),
            "part": g("PART_NUMBER").strip(), "form_factor": g("FORM_FACTOR"), "rank": g("RANK"),
            "data_width": g("DATA_WIDTH"),
        })
        i += 1
    if not out["slots"]:
        out["slots"] = len(out["modules"])
    return out


def _kernel_state() -> dict:
    rel = os.uname().release
    mods = Path("/usr/lib/modules")
    tree = (mods / rel / "modules.dep").exists()
    installed = []
    for d in _ls(mods):
        if (d / "vmlinuz").exists() and d.name != rel:
            installed.append(d.name)
    raw = _read_int(Path("/proc/sys/kernel/tainted")) or 0
    flags = [{"bit": i, "flag": f, "what": w} for i, (f, w) in enumerate(_TAINT) if raw >> i & 1]
    osr = {}
    for line in _read(Path("/etc/os-release")).splitlines():
        k, _, v = line.partition("=")
        osr[k] = v.strip().strip('"')
    return {"os": osr.get("PRETTY_NAME") or osr.get("NAME", ""), "os_id": osr.get("ID", ""),
            "running": rel, "module_tree": tree, "other_kernels": installed,
            "pending": (installed[-1] if (installed and not tree) else ""),
            "tainted": raw, "taint": flags, "cmdline": _read(Path("/proc/cmdline"))}


def _drivers() -> dict:
    """Every loaded kernel module and every built-in driver, with what each one drives."""
    ks = _kernel_state()
    catalogue = _inv_devices()["devices"]
    by_mod, by_drv = {}, {}
    for d in catalogue:
        for m in [x.strip() for x in str(d.get("module", "")).split(",") if x.strip()]:
            by_mod.setdefault(m, []).append(d["name"])
        for x in [y.strip() for y in str(d.get("driver", "")).split(",") if y.strip()]:
            by_drv.setdefault(x, []).append(d["name"])
    mods = []
    try:
        lines = Path("/proc/modules").read_text().splitlines()
    except OSError:
        lines = []
    for line in lines:
        p = line.split()
        if len(p) < 4:
            continue
        name, size, refs, deps = p[0], int(p[1]), int(p[2]), p[3]
        sm = Path("/sys/module") / name
        drvs = [x.name for x in _ls(sm / "drivers")]
        devices = list(dict.fromkeys(by_mod.get(name, []) + [n for dname in drvs for n in by_drv.get(dname.split(":", 1)[-1], [])]))
        mods.append({"name": name, "size": size, "refs": refs,
                     "used_by": [x for x in deps.split(",") if x and x != "-"],
                     "state": p[4] if len(p) > 4 else "", "version": _read(sm / "version"),
                     "taint": _read(sm / "taint"), "drivers": drvs, "devices": devices,
                     "params": len(_ls(sm / "parameters"))})
    builtin = []
    for bus in _ls(Path("/sys/bus")):
        for dr in _ls(bus / "drivers"):
            if (dr / "module").exists():
                continue
            bound = [x.name for x in _ls(dr) if x.is_symlink() and x.name != "module"]
            if bound:
                builtin.append({"name": dr.name, "bus": bus.name, "bound": len(bound),
                                "devices": by_drv.get(dr.name, [])[:12]})
    return {"ok": True, "kernel": ks, "modules": mods, "builtin": builtin,
            "total_size": sum(m["size"] for m in mods)}


def _module_info(name: str) -> dict:
    if not re.match(r"^[A-Za-z0-9_\-]+$", name or ""):
        return {"ok": False, "error": "bad module name"}
    ks = _kernel_state()
    sm = Path("/sys/module") / name
    info = {"ok": True, "name": name, "fields": [], "params": [], "source": ""}
    cmd = None
    if shutil.which("modinfo"):
        if ks["module_tree"]:
            cmd, info["source"] = ["modinfo", name], "running kernel"
        elif ks["pending"]:
            cmd, info["source"] = ["modinfo", "-k", ks["pending"], name], "installed kernel " + ks["pending"]
    pdesc = {}
    if cmd:
        r = _run(cmd, timeout=4)
        if r and r.returncode == 0:
            seen = {}
            for line in (r.stdout or "").splitlines():
                if line[:1] in (" ", "\t"):
                    continue      # continuation of a multi-line value (signature bytes)
                k, _, v = line.partition(":")
                k, v = k.strip(), v.strip()
                if k == "parm":
                    pk, _, pv = v.partition(":")
                    pdesc[pk.strip()] = pv.strip()
                    continue
                if k in ("alias", "sig_key", "signature", "sig_hashalgo", "sig_id", "srcversion", "retpoline", "name", "import_ns"):
                    seen[k] = seen.get(k, 0) + 1
                    continue
                label = {"filename": "file", "license": "licence", "depends": "depends on", "intree": "part of the kernel",
                         "vermagic": "built for", "signer": "signed by", "softdep": "soft dependencies",
                         "firmware": "firmware file"}.get(k, k)
                if k == "intree":
                    v = "yes" if v == "Y" else "no (third-party)"
                if k == "depends":
                    v = ", ".join(x for x in v.split(",") if x) or "nothing"
                info["fields"].append([label, v])
            if seen.get("alias"):
                info["fields"].append(["hardware it matches", "%d device IDs" % seen["alias"]])
    if (sm / "version").exists():
        info["fields"].append(["loaded version", _read(sm / "version")])
    if (sm / "srcversion").exists():
        info["fields"].append(["source hash", _read(sm / "srcversion")])
    if (sm / "taint").exists() and _read(sm / "taint"):
        info["fields"].append(["taints kernel", _read(sm / "taint")])
    if (sm / "coresize").exists():
        info["fields"].append(["size in memory", "%d KB" % ((_read_int(sm / "coresize") or 0) // 1024)])
    if (sm / "refcnt").exists():
        info["fields"].append(["references", _read(sm / "refcnt")])
    if (sm / "holders").is_dir():
        h = [x.name for x in _ls(sm / "holders")]
        if h:
            info["fields"].append(["used by", ", ".join(h)])
    pd = sm / "parameters"
    for p in _ls(pd):
        try:
            val = p.read_text().strip()
        except PermissionError:
            val = "(administrator only)"
        except OSError:
            val = ""
        info["params"].append([p.name, val, pdesc.get(p.name, "")])
    for k, v in pdesc.items():
        if not any(x[0] == k for x in info["params"]):
            info["params"].append([k, "(not exposed)", v])
    if not cmd and not ks["module_tree"]:
        info["note"] = "Module files for the running kernel are not on disk, so only live details are shown."
    return info


_SENS_KIND = {"temp": ("°C", 1000.0), "fan": ("RPM", 1.0), "in": ("V", 1000.0), "curr": ("A", 1000.0),
              "power": ("W", 1e6), "energy": ("J", 1e6), "freq": ("MHz", 1e6), "humidity": ("%", 1000.0)}


def _sensors_all() -> dict:
    chips = []
    root = Path("/sys/class/hwmon")
    for hw in sorted(_ls(root), key=lambda p: int(re.sub(r"\D", "", p.name) or 0)) if root.is_dir() else []:
        nm = _read(hw / "name") or hw.name
        drv = _lnk(hw / "device" / "driver") if (hw / "device").exists() else ""
        chans = []
        files = {f.name for f in _ls(hw)}
        for fn in sorted(files):
            m = re.match(r"^(temp|fan|in|curr|power|energy|freq|humidity)(\d+)_(input|average)$", fn)
            if not m or (m.group(3) == "average" and ("%s%s_input" % (m.group(1), m.group(2))) in files):
                continue
            kind, idx = m.group(1), m.group(2)
            unit, div = _SENS_KIND[kind]
            raw = _read_int(hw / fn)
            if raw is None:
                continue
            base = "%s%s_" % (kind, idx)
            def lim(sfx):
                v = _read_int(hw / (base + sfx))
                if v is None:
                    return None
                x = v / div
                if kind == "temp" and not (-60.0 <= x <= 160.0):
                    return None
                return round(x, 3)
            val = round(raw / div, 3)
            if kind == "temp" and not (-60.0 <= val <= 160.0):
                continue
            chans.append({"id": "%s/%s%s" % (hw.name, kind, idx), "kind": kind, "unit": unit,
                          "label": _read(hw / (base + "label")) or ("%s %s" % ({"temp": "Temperature", "fan": "Fan", "in": "Voltage", "curr": "Current", "power": "Power", "energy": "Energy", "freq": "Frequency", "humidity": "Humidity"}[kind], idx)),
                          "value": val, "min": lim("min"), "max": lim("max"), "crit": lim("crit"),
                          "lcrit": lim("lcrit"), "lowest": lim("lowest"), "highest": lim("highest"),
                          "alarm": _read(hw / (base + "alarm")) == "1"})
        for fn in sorted(files):
            m = re.match(r"^pwm(\d+)$", fn)
            if m:
                v = _read_int(hw / fn)
                if v is not None:
                    chans.append({"id": "%s/pwm%s" % (hw.name, m.group(1)), "kind": "pwm", "unit": "%",
                                  "label": "Fan drive %s" % m.group(1), "value": round(v / 2.55, 1),
                                  "min": None, "max": None, "crit": None, "lcrit": None, "lowest": None, "highest": None,
                                  "alarm": False, "mode": _read(hw / ("pwm%s_enable" % m.group(1)))})
        if chans:
            chips.append({"chip": nm, "node": hw.name, "driver": drv or nm, "channels": chans})
    ec = Path("/sys/devices/platform/msi-ec")
    ec_state = None
    if ec.is_dir():
        chans = []
        for part, who in (("cpu", "CPU"), ("gpu", "GPU")):
            t = _read_int(ec / part / "realtime_temperature")
            if t is not None:
                chans.append({"id": "msi-ec/%s-temp" % part, "kind": "temp", "unit": "°C", "label": who + " (embedded controller)",
                              "value": float(t), "min": None, "max": None, "crit": None, "lcrit": None, "lowest": None, "highest": None, "alarm": False})
            f = _read_int(ec / part / "realtime_fan_speed")
            if f is not None:
                chans.append({"id": "msi-ec/%s-fan" % part, "kind": "pwm", "unit": "%", "label": who + " fan speed",
                              "value": float(f), "min": None, "max": None, "crit": None, "lcrit": None, "lowest": None, "highest": None, "alarm": False})
        if chans:
            sub = " · ".join(x for x in ("fans " + _read(ec / "fan_mode") if _read(ec / "fan_mode") else "",
                                         "shift " + _read(ec / "shift_mode") if _read(ec / "shift_mode") else "",
                                         "cooler boost " + _read(ec / "cooler_boost") if _read(ec / "cooler_boost") else "",
                                         "EC " + _read(ec / "fw_version") if _read(ec / "fw_version") else "") if x)
            chips.append({"chip": "msi-ec", "node": "embedded controller", "driver": "msi-ec" + (" · " + sub if sub else ""), "channels": chans})
        ec_state = {"fan_mode": _read(ec / "fan_mode"), "shift_mode": _read(ec / "shift_mode"),
                    "cooler_boost": _read(ec / "cooler_boost"), "fw_version": _read(ec / "fw_version")}
    else:
        ec_state = None
    zones = []
    for z in sorted(Path("/sys/class/thermal").glob("thermal_zone*"), key=lambda p: int(re.sub(r"\D", "", p.name) or 0)):
        t = _read_int(z / "temp")
        if t is None:
            continue
        trips = []
        for tp in sorted(z.glob("trip_point_*_type")):
            tt = _read_int(Path(str(tp).replace("_type", "_temp")))
            if tt is not None and -60000 <= tt <= 160000:
                trips.append({"type": _read(tp), "c": tt / 1000.0})
        zones.append({"zone": z.name, "type": _read(z / "type"), "c": t / 1000.0, "policy": _read(z / "policy"),
                      "mode": _read(z / "mode"), "trips": trips})
    cooling = []
    for c in sorted(Path("/sys/class/thermal").glob("cooling_device*"), key=lambda p: int(re.sub(r"\D", "", p.name) or 0)):
        cooling.append({"dev": c.name, "type": _read(c / "type"), "cur": _read_int(c / "cur_state"), "max": _read_int(c / "max_state")})
    return {"ok": True, "t": time.time(), "chips": chips, "zones": zones, "cooling": cooling, "ec": ec_state}


def _printer() -> dict:
    if not shutil.which("lpstat"):
        return {"ok": True, "default": ""}
    r = _run(["lpstat", "-d"], timeout=3)
    m = re.search(r"destination: (\S+)", (r.stdout if r else "") or "")
    return {"ok": True, "default": m.group(1) if m else ""}


def _report_doc() -> dict:
    snap = snapshot()
    inv = inventory()
    dv = _inv_devices()
    return {"generated": time.strftime("%Y-%m-%d %H:%M:%S %Z"), "host": snap.get("host") or os.uname().nodename,
            "snapshot": snap, "inventory": inv, "devices": dv["devices"], "memory_modules": dv["memory"],
            "problems": dv["problems"], "drivers": _drivers(), "sensors": _sensors_all()}


_CAT_TITLE = [("cpu", "Processors"), ("display", "Display adapters"), ("monitor", "Monitors"), ("audio", "Sound"),
              ("net", "Network adapters"), ("storage", "Storage"), ("usb", "USB"), ("input", "Input devices"),
              ("camera", "Cameras"), ("bluetooth", "Bluetooth"), ("power", "Batteries & power"),
              ("memory", "Memory modules"), ("sensors", "Sensor chips"), ("firmware", "Firmware & security"),
              ("system", "System devices")]


def _report_text(doc: dict) -> str:
    L = []
    def h(t):
        L.append("")
        L.append(t.upper())
        L.append("=" * len(t))
    def kv(k, v, ind=2):
        if v in (None, "", [], {}):
            return
        L.append("%s%-28s %s" % (" " * ind, str(k) + ":", v))
    inv, snap, fw = doc["inventory"], doc["snapshot"], doc["inventory"].get("firmware", {})
    L.append("HARDWARE REPORT — %s" % doc["host"])
    L.append("Generated %s by Nyxus Hardware" % doc["generated"])
    h("System summary")
    kv("Model", " ".join(x for x in (fw.get("vendor"), fw.get("product")) if x))
    kv("Board", fw.get("board"))
    kv("Chassis", fw.get("chassis"))
    kv("Processor", inv.get("cpu", {}).get("model"))
    kv("Cores / threads", "%s / %s" % (inv.get("cpu", {}).get("cores"), inv.get("cpu", {}).get("threads")))
    mem = snap.get("mem", {}) or {}
    if mem.get("total"):
        kv("Memory", "%.1f GiB" % (mem["total"] / 1073741824))
    for g in [d for d in doc["devices"] if d["cat"] == "display"]:
        kv("Graphics", "%s (%s)" % (g["name"], g.get("driver") or "no driver"))
    for g in [d for d in doc["devices"] if d["cat"] == "monitor"]:
        nat = [v for k, v in g["props"] if k == "Native mode"]
        kv("Display", g["name"] + ((" · " + nat[0]) if nat else ""))
    kv("Firmware", "%s %s (%s)" % (fw.get("bios_vendor", ""), fw.get("bios_version", ""), fw.get("bios_date", "")))
    kv("Boot", "%s · Secure Boot %s · TPM %s" % (fw.get("boot_mode", ""), {True: "on", False: "off"}.get(fw.get("secure_boot"), "unknown"),
                                                  ("v" + str((fw.get("tpm") or {}).get("version"))) if (fw.get("tpm") or {}).get("present") else "absent"))
    ks = doc["drivers"]["kernel"]
    kv("Kernel", ks["running"] + ("  (update installed: %s — restart to use it)" % ks["pending"] if ks.get("pending") else ""))
    kv("Kernel taint", ", ".join("%s %s" % (t["flag"], t["what"]) for t in ks["taint"]) or "none")
    kv("Uptime", (snap.get("uptime") or {}).get("text"))
    kv("Devices with problems", str(doc["problems"]))
    for key, title in _CAT_TITLE:
        rows = [d for d in doc["devices"] if d["cat"] == key]
        if not rows:
            continue
        h("%s (%d)" % (title, len(rows)))
        for d in rows:
            L.append("  " + d["name"] + (("  — " + d["vendor"]) if d.get("vendor") and d["vendor"] not in d["name"] else ""))
            if d.get("problem"):
                L.append("    ! " + d["problem"])
            for k, v in d["props"]:
                if k in ("Device", "Name", "Product", "Model") and v == d["name"]:
                    continue
                kv(k, v, 4)
    h("Sensors")
    for c in doc["sensors"]["chips"]:
        L.append("  %s (%s)" % (c["chip"], c["driver"]))
        for ch in c["channels"]:
            lim = []
            for k in ("max", "crit"):
                if ch.get(k) is not None:
                    lim.append("%s %s" % (k, ch[k]))
            kv(ch["label"], "%s %s%s" % (ch["value"], ch["unit"], ("   (" + ", ".join(lim) + ")") if lim else ""), 4)
    for z in doc["sensors"]["zones"]:
        kv("zone %s (%s)" % (z["zone"].replace("thermal_zone", ""), z["type"]), "%.1f °C" % z["c"])
    h("Kernel modules (%d loaded, %.1f MB)" % (len(doc["drivers"]["modules"]), doc["drivers"]["total_size"] / 1e6))
    for mo in sorted(doc["drivers"]["modules"], key=lambda x: x["name"]):
        L.append("  %-26s %8d KB  used by %-3d %s" % (mo["name"], mo["size"] // 1024, mo["refs"],
                                                   ("drives: " + "; ".join(mo["devices"][:3])) if mo["devices"] else ""))
    h("Storage volumes")
    for mt in inv.get("storage", {}).get("mounts", []):
        kv(mt.get("target"), "%s %s · %.1f of %.1f GB used (%s%%)" % (mt.get("src"), mt.get("fstype"), (mt.get("used") or 0) / 1e9, (mt.get("size") or 0) / 1e9, mt.get("pct")))
    L.append("")
    L.append("Serial numbers, MAC addresses and asset tags are deliberately not included.")
    return "\n".join(L) + "\n"


def _report_html(doc: dict) -> str:
    import html as _h
    e = _h.escape
    txt = []
    inv, fw = doc["inventory"], doc["inventory"].get("firmware", {})
    css = ("body{font:14px/1.45 Inter,system-ui,sans-serif;background:#07080d;color:#e6eef5;margin:0;padding:32px 40px}"
           "h1{font-weight:600;margin:0 0 4px}h2{font-size:13px;letter-spacing:.12em;text-transform:uppercase;color:#20BBED;margin:28px 0 8px}"
           ".sub{color:#8a96a8}table{border-collapse:collapse;width:100%;margin:4px 0 12px}td{padding:3px 10px;border-bottom:1px solid #1a1f2b;vertical-align:top}"
           "td:first-child{color:#8a96a8;width:30%}.dev{margin:10px 0 2px;font-weight:600}.warn{color:#F2955F}"
           "nav a{color:#E69BF0;margin-right:12px;text-decoration:none}code{font-family:'JetBrains Mono',monospace;font-size:12px}")
    txt.append("<!doctype html><html><head><meta charset='utf-8'><title>Hardware report — %s</title><style>%s</style></head><body>" % (e(doc["host"]), css))
    txt.append("<h1>Hardware report — %s</h1><div class='sub'>Generated %s by Nyxus Hardware · %d devices · %d with problems</div>" % (
        e(doc["host"]), e(doc["generated"]), len(doc["devices"]), doc["problems"]))
    txt.append("<nav>" + "".join("<a href='#%s'>%s</a>" % (k, e(t)) for k, t in _CAT_TITLE if any(d["cat"] == k for d in doc["devices"])) +
               "<a href='#sensors'>Sensors</a><a href='#modules'>Kernel modules</a></nav>")
    ks = doc["drivers"]["kernel"]
    summ = [["Model", "%s %s" % (fw.get("vendor", ""), fw.get("product", ""))], ["Processor", inv.get("cpu", {}).get("model", "")],
            ["Firmware", "%s %s (%s)" % (fw.get("bios_vendor", ""), fw.get("bios_version", ""), fw.get("bios_date", ""))],
            ["Boot", "%s · Secure Boot %s" % (fw.get("boot_mode", ""), {True: "on", False: "off"}.get(fw.get("secure_boot"), "unknown"))],
            ["Kernel", ks["running"] + (" (update installed: %s)" % ks["pending"] if ks.get("pending") else "")],
            ["Kernel taint", ", ".join(t["what"] for t in ks["taint"]) or "none"]]
    txt.append("<h2>System summary</h2><table>" + "".join("<tr><td>%s</td><td>%s</td></tr>" % (e(k), e(str(v))) for k, v in summ) + "</table>")
    for key, title in _CAT_TITLE:
        rows = [d for d in doc["devices"] if d["cat"] == key]
        if not rows:
            continue
        txt.append("<h2 id='%s'>%s (%d)</h2>" % (key, e(title), len(rows)))
        for d in rows:
            txt.append("<div class='dev'>%s</div>" % e(d["name"]))
            if d.get("problem"):
                txt.append("<div class='warn'>%s</div>" % e(d["problem"]))
            txt.append("<table>" + "".join("<tr><td>%s</td><td>%s</td></tr>" % (e(k), e(str(v))) for k, v in d["props"]) + "</table>")
    txt.append("<h2 id='sensors'>Sensors</h2>")
    for c in doc["sensors"]["chips"]:
        txt.append("<div class='dev'>%s <span class='sub'>%s</span></div><table>" % (e(c["chip"]), e(c["driver"])))
        for ch in c["channels"]:
            txt.append("<tr><td>%s</td><td>%s %s</td></tr>" % (e(ch["label"]), ch["value"], e(ch["unit"])))
        txt.append("</table>")
    txt.append("<h2 id='modules'>Kernel modules (%d)</h2><table>" % len(doc["drivers"]["modules"]))
    for mo in sorted(doc["drivers"]["modules"], key=lambda x: x["name"]):
        txt.append("<tr><td><code>%s</code></td><td>%d KB · used by %d%s</td></tr>" % (
            e(mo["name"]), mo["size"] // 1024, mo["refs"], (" · " + e("; ".join(mo["devices"][:3]))) if mo["devices"] else ""))
    txt.append("</table><p class='sub'>Serial numbers, MAC addresses and asset tags are deliberately not included.</p></body></html>")
    return "\n".join(txt)


def _report(fmt: str, outdir: str) -> dict:
    doc = _report_doc()
    fmt = fmt if fmt in ("txt", "html", "json") else "txt"
    body = _report_text(doc) if fmt == "txt" else (_report_html(doc) if fmt == "html" else json.dumps(doc, indent=2, default=str))
    if outdir == "-":
        sys.stdout.write(body)
        return {}
    d = Path(outdir) if outdir else Path.home() / "Downloads"
    try:
        d.mkdir(parents=True, exist_ok=True)
    except OSError as e:
        return {"ok": False, "error": str(e)}
    stamp = time.strftime("%Y%m%d-%H%M%S")
    host = re.sub(r"[^A-Za-z0-9_.-]", "-", doc["host"])
    path = d / ("hardware-report-%s-%s.%s" % (host, stamp, fmt))
    n = 1
    while path.exists():
        n += 1
        path = d / ("hardware-report-%s-%s-%d.%s" % (host, stamp, n, fmt))
    try:
        with open(path, "x") as f:
            f.write(body)
    except OSError as e:
        return {"ok": False, "error": str(e)}
    return {"ok": True, "path": str(path), "bytes": path.stat().st_size, "format": fmt}


def _report_print() -> dict:
    pr = _printer()
    if not pr.get("default"):
        return {"ok": False, "error": "No default printer is set."}
    cache = Path.home() / ".cache" / "nyxus"
    cache.mkdir(parents=True, exist_ok=True)
    f = cache / "hardware-report-print.txt"
    f.write_text(_report_text(_report_doc()))
    r = _run(["lp", "-t", "Hardware report", str(f)], timeout=15)
    if r and r.returncode == 0:
        return {"ok": True, "printer": pr["default"], "job": (r.stdout or "").strip()}
    return {"ok": False, "error": ((r.stderr if r else "") or "lp failed").strip()}


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else "snapshot"
    if cmd in ("snapshot", "snap"):
        _out(snapshot())
        return 0
    if cmd in ("inventory", "inv"):
        _out(inventory())
        return 0
    if cmd in ("procs", "ps"):
        rows = _procs()
        _out({"ok": True, "procs": rows, "n": len(rows)})
        return 0
    if cmd == "kill":
        if len(argv) < 3:
            _out({"ok": False, "error": "kill needs a PID"})
            return 1
        try:
            pid = int(argv[2])
        except ValueError:
            _out({"ok": False, "error": "PID is not a number"})
            return 1
        _out(_kill(pid))
        return 0
    if cmd in ("profiles", "profile"):
        sub = argv[2] if len(argv) > 2 else "list"
        ps = _load_profiles() if sub in ("list", "apply") else []
        if sub == "list":
            why = _safe.unreadable(PROFILES)
            if why:
                _safe.tell("Hardware", why)
            _out({"ok": not why, "error": why, "profiles": ps, "path": str(PROFILES)})
            return 0
        if sub == "apply":
            key = argv[3] if len(argv) > 3 else ""
            p, idx = _find_profile(ps, key)
            if p is None:
                _out({"ok": False, "error": _safe.unreadable(PROFILES) or "no such profile", "profiles": ps})
                return 1
            notes = []
            name = str(p.get("name") or "").strip().lower()
            target = _PROFILE_TO_PPD.get(name)
            if target:
                res = _power_set(target)
                notes.append("power " + ("→ " + target if res.get("ok") else "failed"))
            if "boost" in p:
                ok, err = _boost_write(bool(p.get("boost")))
                notes.append("boost " + ("on" if p.get("boost") else "off") if ok else ("boost: " + err))
            _out({"ok": True, "applied": p.get("name"), "index": idx, "profile": p, "notes": notes,
                  "governor": p.get("governor"), "fan_mode": p.get("fan_mode"),
                  "fan_pwm_pct": p.get("fan_pwm_pct"), "boost": p.get("boost")})
            return 0
        if sub == "new":
            def add(ps):
                ps.append({"name": "New Profile", "governor": "", "boost": True,
                           "fan_pwm_pct": 50, "fan_mode": "low", "description": "Custom"})
                return ps, {"ok": True, "profiles": ps, "index": len(ps) - 1}
            return _change_profiles(add)
        if sub == "delete":
            def take(ps):
                p, idx = _find_profile(ps, argv[3] if len(argv) > 3 else "")
                if p is None:
                    return None, {"ok": False, "error": "no such profile"}
                if len(ps) <= 1:
                    return None, {"ok": False, "error": "keep at least one profile"}
                gone = ps.pop(idx)
                return ps, {"ok": True, "deleted": gone.get("name"), "profiles": ps}
            return _change_profiles(take)
        if sub == "save":
            raw = argv[3] if len(argv) > 3 else sys.stdin.read()
            try:
                doc = json.loads(raw)
            except json.JSONDecodeError as e:
                _out({"ok": False, "error": "bad JSON: %s" % e})
                return 1
            if not isinstance(doc, list):
                _out({"ok": False, "error": "profiles document must be a list"})
                return 1
            return _change_profiles(lambda _ps: (doc, {"ok": True, "profiles": doc}))
        _out({"ok": False, "error": "profiles subcommand unknown"})
        return 1
    if cmd == "rgb":
        sub = argv[2] if len(argv) > 2 else "list"
        if sub == "list":
            probe = _rgb_probe()
            probe["ok"] = True
            _out(probe)
            return 0
        if sub == "set":
            _out(_rgb_set(argv[3] if len(argv) > 3 else ""))
            return 0
        if sub == "mode":
            _out(_rgb_mode(argv[4] if len(argv) > 4 else (argv[3] if len(argv) > 3 else "static")))
            return 0
        _out({"ok": False, "error": "rgb subcommand unknown"})
        return 1
    if cmd == "power":
        sub = argv[2] if len(argv) > 2 else "get"
        if sub == "get":
            p = _ppd()
            p["ok"] = True
            _out(p)
            return 0
        if sub == "set":
            _out(_power_set(argv[3] if len(argv) > 3 else ""))
            return 0
        _out({"ok": False, "error": "power subcommand unknown"})
        return 1
    if cmd == "boost":
        sub = argv[2] if len(argv) > 2 else "get"
        if sub == "get":
            _out({"ok": True, "boost": _boost_read()})
            return 0
        if sub == "set":
            raw = (argv[3] if len(argv) > 3 else "").strip().lower()
            on = raw in ("1", "on", "true", "yes")
            ok, err = _boost_write(on)
            _out({"ok": ok, "boost": _boost_read(), "error": err})
            return 0 if ok else 1
        _out({"ok": False, "error": "boost subcommand unknown"})
        return 1
    if cmd == "devices":
        _out(_inv_devices())
        return 0
    if cmd == "drivers":
        _out(_drivers())
        return 0
    if cmd == "module":
        _out(_module_info(argv[2] if len(argv) > 2 else ""))
        return 0
    if cmd == "sensors":
        _out(_sensors_all())
        return 0
    if cmd == "printer":
        _out(_printer())
        return 0
    if cmd == "report":
        fmt = argv[2] if len(argv) > 2 else "txt"
        if fmt == "print":
            _out(_report_print())
            return 0
        res = _report(fmt, argv[3] if len(argv) > 3 else "")
        if res:
            _out(res)
        return 0
    _out({"ok": False, "error": "unknown command"})
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
