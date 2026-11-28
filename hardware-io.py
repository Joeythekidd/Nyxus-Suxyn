#!/usr/bin/env python3
"""Live hardware I/O for Hardware.qml. Snapshot, procs, kill, profiles, RGB, power."""
from __future__ import annotations

import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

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


def _write_priv(path: Path, value: str) -> tuple[bool, str]:
    # Root write: only inside /sys, and the helper programs are named by absolute
    # path (a bare "tee"/"pkexec" would be looked up in the caller's PATH, whose
    # first entry is a folder the user can write).
    real = os.path.realpath(str(path))
    if not real.startswith("/sys/"):
        return False, "refusing a privileged write outside /sys: " + real
    try:
        path.write_text(value + "\n")
        return True, ""
    except PermissionError:
        try:
            r = subprocess.run(
                ["/usr/bin/pkexec", "/usr/bin/tee", real],
                input=(value + "\n").encode(),
                capture_output=True,
                timeout=20,
            )
            if r.returncode == 0:
                return True, ""
            err = (r.stderr or b"").decode().strip() or "pkexec tee failed"
            return False, err
        except Exception as e:
            return False, str(e)
    except Exception as e:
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
    return _write_priv(path, val)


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


def _gpu_nvidia() -> dict | None:
    if not shutil.which("nvidia-smi"):
        return None
    r = _run(
        ["nvidia-smi",
         "--query-gpu=name,temperature.gpu,power.draw,power.limit,"
         "memory.used,memory.total,utilization.gpu,clocks.gr,clocks.mem,"
         "pstate,fan.speed",
         "--format=csv,noheader,nounits"],
        timeout=4,
    )
    if not (r and r.returncode == 0 and (r.stdout or "").strip()):
        return None
    p = [x.strip() for x in r.stdout.strip().split(",")]
    if len(p) < 7:
        return None

    def _f(s):
        try:
            return float(s)
        except ValueError:
            return None

    return {
        "detected": True,
        "vendor": "nvidia",
        "name": p[0],
        "temp": _f(p[1]),
        "power_draw": _f(p[2]),
        "power_limit": _f(p[3]),
        "mem_used": _f(p[4]),
        "mem_total": _f(p[5]),
        "util": _f(p[6]),
        "sclk_mhz": _f(p[7]) if len(p) > 7 else None,
        "mclk_mhz": _f(p[8]) if len(p) > 8 else None,
        "pstate": p[9] if len(p) > 9 else "",
    }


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


def _gpus() -> list:
    """Every GPU the machine actually has, in one list. On a hybrid laptop
    that is two entries — the integrated amdgpu that draws /sys telemetry and
    the discrete NVIDIA that answers nvidia-smi — and the page shows both
    rather than pretending there is one."""
    out = []
    for card in sorted(Path("/sys/class/drm").glob("card[0-9]")):
        dev = card / "device"
        driver = ""
        drv_link = dev / "driver"
        if drv_link.is_symlink():
            driver = os.path.basename(os.readlink(drv_link))
        vendor_id = _read(dev / "vendor")
        device_id = _read(dev / "device")
        entry = {
            "detected": True,
            "card": card.name,
            "driver": driver,
            "vendor_id": vendor_id,
            "device_id": device_id,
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
                "name": "AMD Radeon (integrated)",
                "util": float(busy) if busy is not None else None,
                "mem_used": vram_used / (1024 * 1024) if vram_used is not None else None,
                "mem_total": vram_total / (1024 * 1024) if vram_total is not None else None,
                "temp": _gpu_amd_temp(card.name),
                "sclk_mhz": sclk,
                "power_draw": None,
            })
            out.append(entry)
        elif driver == "nvidia":
            nv = _gpu_nvidia()
            if nv:
                nv["card"] = card.name
                nv["vendor_id"] = vendor_id
                nv["device_id"] = device_id
                out.append(nv)
            else:
                entry.update({"vendor": "nvidia",
                              "name": "NVIDIA (driver telemetry unavailable)"})
                out.append(entry)
        else:
            entry.update({"vendor": "other", "name": driver or "GPU"})
            out.append(entry)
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


def _kill(pid: int) -> dict:
    if pid <= 1:
        return {"ok": False, "error": "refusing to signal PID %d" % pid}
    if pid == os.getpid():
        return {"ok": False, "error": "refusing to kill the helper"}
    try:
        os.kill(pid, signal.SIGTERM)
        return {"ok": True, "pid": pid, "signal": "SIGTERM"}
    except PermissionError:
        r = _run(["/usr/bin/pkexec", "/usr/bin/kill", "-TERM", str(pid)], timeout=12)
        if r and r.returncode == 0:
            return {"ok": True, "pid": pid, "signal": "SIGTERM", "elevated": True}
        err = (r.stderr or "").strip() if r else "permission denied"
        return {"ok": False, "error": err or "permission denied"}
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


def _load_profiles() -> list:
    if PROFILES.exists():
        try:
            data = json.loads(PROFILES.read_text())
            if isinstance(data, list) and data:
                return data
        except Exception:
            pass
    for legacy in LEGACY_PROFILES:
        if legacy.exists():
            try:
                data = json.loads(legacy.read_text())
                if isinstance(data, list) and data:
                    _save_profiles(data)
                    return data
            except Exception:
                pass
    ps = _default_profiles()
    _save_profiles(ps)
    return ps


def _save_profiles(ps: list) -> None:
    NYXUS.mkdir(parents=True, exist_ok=True)
    PROFILES.write_text(json.dumps(ps, indent=2) + "\n")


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
        ok, werr = _write_priv(pp, mode)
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
    base = Path("/sys/devices/system/cpu/cpu0/cache")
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
                "target": target,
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
    }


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
        ps = _load_profiles()
        if sub == "list":
            _out({"ok": True, "profiles": ps, "path": str(PROFILES)})
            return 0
        if sub == "apply":
            key = argv[3] if len(argv) > 3 else ""
            p, idx = _find_profile(ps, key)
            if p is None:
                _out({"ok": False, "error": "no such profile", "profiles": ps})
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
            ps.append({"name": "New Profile", "governor": "", "boost": True,
                       "fan_pwm_pct": 50, "fan_mode": "low", "description": "Custom"})
            _save_profiles(ps)
            _out({"ok": True, "profiles": ps, "index": len(ps) - 1})
            return 0
        if sub == "delete":
            key = argv[3] if len(argv) > 3 else ""
            p, idx = _find_profile(ps, key)
            if p is None:
                _out({"ok": False, "error": "no such profile"})
                return 1
            if len(ps) <= 1:
                _out({"ok": False, "error": "keep at least one profile"})
                return 1
            gone = ps.pop(idx)
            _save_profiles(ps)
            _out({"ok": True, "deleted": gone.get("name"), "profiles": ps})
            return 0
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
            _save_profiles(doc)
            _out({"ok": True, "profiles": doc})
            return 0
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
    _out({"ok": False, "error": "unknown command"})
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
