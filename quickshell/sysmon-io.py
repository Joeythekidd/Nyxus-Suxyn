#!/usr/bin/env python3
"""System-monitor backend for Sysmon.qml — what the machine is *doing*.

This is the counterpart to `hardware-io.py` (what the machine *is*). It reads
`/proc` and `/sys` and reports load over time: CPU with its full breakdown and
per-core split, scheduler counters, pressure stall information, memory with
swap and zram, per-device disk throughput, per-interface network throughput,
GPU utilisation, thermals, and a process table you can act on.

── WHY IT KEEPS STATE ON DISK ──────────────────────────────────────────────
Quickshell spawns this fresh on every refresh, so nothing survives in memory
between samples. Throughput, CPU% and per-process CPU are all DELTAS — a rate
is meaningless without a previous reading and the interval between them. The
old backend solved that by sleeping 250 ms inside one call and diffing two
samples taken 250 ms apart; that made every rate a 250 ms burst rather than
the average over the refresh the graph actually plots, and it charged the GUI
a quarter-second stall on every tick.

Instead we persist the raw counters (plus a wall-clock stamp) to a small JSON
under $XDG_RUNTIME_DIR and diff the CURRENT reading against the LAST one, over
the REAL elapsed time. The graphs then show the true average over each refresh
interval, and a refresh costs one `/proc` sweep, not a sleep. Only when there
is no usable prior sample — first open, or a stale file after the window sat
closed — do we fall back to a single short double-sample so the first frame is
never empty. `dt` is clamped to [0.2 s, 60 s] so a clock jump cannot invent a
rate.

── HONESTY ─────────────────────────────────────────────────────────────────
Every source that can be absent degrades to a null/absent field, never a zero
that reads as real: no PSI on an old kernel, no GPU counter, per-process I/O
that the kernel refuses for other users' processes, inode counts a filesystem
(btrfs, vfat) does not keep. The UI is expected to render those as
"unavailable", not as a plausible-looking line it cannot actually read.
"""
from __future__ import annotations

import json
import os
import pwd
import signal
import sys
import time
from pathlib import Path

CLK_TCK = os.sysconf("SC_CLK_TCK") or 100
PAGE_KB = max(1, (os.sysconf("SC_PAGE_SIZE") or 4096) // 1024)
SECTOR = 512  # /proc/diskstats and /sys counters are always 512-byte sectors
NCPU = os.cpu_count() or 1


# Volatile counters belong in the runtime dir; it is tmpfs and cleared on
# logout, which is exactly the lifetime a rate-history baseline should have.
# We never touch /tmp. Fall back to XDG_STATE_HOME then ~/.cache so the file
# is always writable somewhere the user owns.
def _state_path() -> Path:
    base = (os.environ.get("XDG_RUNTIME_DIR")
            or os.environ.get("XDG_STATE_HOME")
            or os.path.join(os.environ.get("HOME", "/root"), ".cache"))
    d = Path(base) / "nyxus"
    try:
        d.mkdir(parents=True, exist_ok=True)
    except OSError:
        return Path(base) / "nyxus-sysmon-state.json"
    return d / "sysmon-state.json"


STATE = _state_path()


def _read_state() -> dict:
    try:
        return json.loads(STATE.read_text())
    except (OSError, ValueError):
        return {}


def _write_state(state: dict) -> None:
    try:
        tmp = STATE.with_suffix(".tmp")
        tmp.write_text(json.dumps(state))
        os.replace(tmp, STATE)
    except OSError:
        pass


# ── raw counter readers ─────────────────────────────────────────────────────
def _read_stat() -> dict:
    """Aggregate + per-core jiffies, plus the scheduler counters, one read."""
    out = {"agg": None, "cores": [], "ctxt": 0, "intr": 0,
           "forks": 0, "running": 0, "blocked": 0}
    try:
        lines = Path("/proc/stat").read_text().splitlines()
    except OSError:
        return out
    for line in lines:
        parts = line.split()
        if not parts:
            continue
        tag = parts[0]
        if tag == "cpu" or (tag.startswith("cpu") and tag[3:].isdigit()):
            try:
                n = [int(x) for x in parts[1:]]
            except ValueError:
                continue
            # user nice system idle iowait irq softirq steal guest guest_nice
            n += [0] * (10 - len(n))
            if tag == "cpu":
                out["agg"] = n
            else:
                out["cores"].append(n)
        elif tag == "ctxt":
            out["ctxt"] = int(parts[1])
        elif tag == "intr":
            out["intr"] = int(parts[1])
        elif tag == "processes":
            out["forks"] = int(parts[1])
        elif tag == "procs_running":
            out["running"] = int(parts[1])
        elif tag == "procs_blocked":
            out["blocked"] = int(parts[1])
    return out


def _cpu_split(a: list, b: list) -> dict:
    """Percent breakdown of one cpu line's delta. Sums to ~100."""
    d = [max(0, b[i] - a[i]) for i in range(len(b))]
    total = sum(d)
    if total <= 0:
        return {"busy": 0.0}

    def pc(x):
        return round(100.0 * x / total, 1)

    idle = d[3] + d[4]  # idle + iowait
    return {
        "busy": round(100.0 * (total - idle) / total, 1),
        "user": pc(d[0]),
        "nice": pc(d[1]),
        "system": pc(d[2]),
        "idle": pc(d[3]),
        "iowait": pc(d[4]),
        "irq": pc(d[5] + d[6]),
        "steal": pc(d[7]),
    }


def _cpu_busy(a: list, b: list) -> float:
    d = [max(0, b[i] - a[i]) for i in range(len(b))]
    total = sum(d)
    if total <= 0:
        return 0.0
    idle = d[3] + d[4]
    return round(max(0.0, min(100.0, 100.0 * (total - idle) / total)), 1)


def _read_meminfo() -> dict:
    info = {}
    try:
        for line in Path("/proc/meminfo").read_text().splitlines():
            k, _, v = line.partition(":")
            info[k] = int(v.strip().split()[0])
    except (OSError, ValueError, IndexError):
        return {}
    return info


def _read_net_bytes() -> dict:
    ifaces = {}
    try:
        lines = Path("/proc/net/dev").read_text().splitlines()[2:]
    except OSError:
        return ifaces
    for line in lines:
        name, _, rest = line.partition(":")
        name = name.strip()
        if not rest or name == "lo":
            continue
        cols = rest.split()
        try:
            ifaces[name] = (int(cols[0]), int(cols[8]))  # rx_bytes, tx_bytes
        except (ValueError, IndexError):
            continue
    return ifaces


def _net_links() -> dict:
    """operstate / carrier / negotiated speed / medium, from /sys/class/net."""
    links = {}
    base = Path("/sys/class/net")
    try:
        entries = list(base.iterdir())
    except OSError:
        return links
    for d in entries:
        name = d.name
        if name == "lo":
            continue

        def rd(f):
            try:
                return (d / f).read_text().strip()
            except OSError:
                return ""

        wireless = (d / "wireless").is_dir()
        speed = rd("speed")
        speed_mbps = int(speed) if speed.lstrip("-").isdigit() and int(speed) > 0 else 0
        links[name] = {
            "up": rd("operstate") == "up",
            "carrier": rd("carrier") == "1",
            "speedMbps": speed_mbps,
            "speedReason": None if speed_mbps else ("sysfs speed is not exposed" if not speed else f"sysfs speed reports {speed}"),
            "kind": "wifi" if wireless else "wired",
        }
    return links


def _wifi_qual() -> dict:
    """Link quality out of 70 from /proc/net/wireless — a file, not an `iw`."""
    out = {}
    try:
        lines = Path("/proc/net/wireless").read_text().splitlines()[2:]
    except OSError:
        return out
    for line in lines:
        parts = line.split()
        if len(parts) < 3:
            continue
        name = parts[0].rstrip(":")
        try:
            out[name] = int(float(parts[2].rstrip(".")))
        except ValueError:
            continue
    return out


def _read_diskstats() -> dict:
    """Per whole-device (reads, sectors_read, writes, sectors_written, io_ms)."""
    out = {}
    try:
        lines = Path("/proc/diskstats").read_text().splitlines()
    except OSError:
        return out
    for line in lines:
        f = line.split()
        if len(f) < 14:
            continue
        name = f[2]
        # Whole disks only — a partition's parent already carries its traffic,
        # and dm/loop are backing files, not spindles worth a throughput row.
        if not (Path("/sys/block") / name).is_dir():
            continue
        if name.startswith(("loop", "ram", "dm-")):
            continue
        try:
            out[name] = (int(f[3]), int(f[5]), int(f[7]), int(f[9]), int(f[12]))
        except ValueError:
            continue
    return out


# ── point-in-time readers (no delta) ────────────────────────────────────────
def _mem() -> dict:
    m = _read_meminfo()
    if not m:
        return {
            "available": False,
            "reason": "cannot read /proc/meminfo",
            "totalKb": None,
            "availKb": None,
            "usedKb": None,
            "pct": None,
            "freeKb": None,
            "buffersKb": None,
            "cachedKb": None,
            "shmemKb": None,
            "dirtyKb": None,
            "swapTotalKb": None,
            "swapFreeKb": None,
            "swapUsedKb": None,
            "swapCachedKb": None,
            "swapPct": None,
        }
    total = m.get("MemTotal", 1) or 1
    avail = m.get("MemAvailable", 0)
    used = max(0, total - avail)
    swap_total = m.get("SwapTotal", 0)
    swap_free = m.get("SwapFree", 0)
    swap_used = max(0, swap_total - swap_free)
    return {
        "available": True,
        "totalKb": total,
        "availKb": avail,
        "usedKb": used,
        "pct": round(100.0 * used / total, 1),
        "freeKb": m.get("MemFree", 0),
        "buffersKb": m.get("Buffers", 0),
        "cachedKb": m.get("Cached", 0) + m.get("SReclaimable", 0),
        "shmemKb": m.get("Shmem", 0),
        "dirtyKb": m.get("Dirty", 0),
        "swapTotalKb": swap_total,
        "swapFreeKb": swap_free,
        "swapUsedKb": swap_used,
        "swapCachedKb": m.get("SwapCached", 0),
        "swapPct": round(100.0 * swap_used / swap_total, 1) if swap_total else 0.0,
        "swapReason": None if swap_total else "no swap configured",
    }


def _zram() -> dict:
    """Compressed-swap accounting from /sys/block/zram*, summed over devices."""
    devs = sorted(Path("/sys/block").glob("zram*"))
    if not devs:
        return {"present": False, "reason": "no /sys/block/zram* devices"}
    orig = compr = memused = disksize = 0
    algo = ""
    found = False
    for d in devs:
        try:
            stat = (d / "mm_stat").read_text().split()
            orig += int(stat[0])
            compr += int(stat[1])
            memused += int(stat[2])
            found = True
        except (OSError, ValueError, IndexError):
            continue
        try:
            disksize += int((d / "disksize").read_text().strip())
        except (OSError, ValueError):
            pass
        if not algo:
            try:
                raw = (d / "comp_algorithm").read_text()
                sel = [w.strip("[]") for w in raw.split() if w.startswith("[")]
                algo = sel[0] if sel else raw.split()[0]
            except (OSError, IndexError):
                pass
    if not found:
        return {"present": False, "reason": "zram devices expose no readable mm_stat"}
    ratio = round(orig / compr, 2) if compr else 0.0
    return {
        "present": True,
        "dataKb": orig // 1024,
        "comprKb": compr // 1024,
        "usedKb": memused // 1024,
        "disksizeKb": disksize // 1024,
        "ratio": ratio,
        "algo": algo,
    }


def _pressure():
    """PSI from /proc/pressure/*. Absent on kernels built without it."""
    out = {}
    base = Path("/proc/pressure")
    if not base.exists():
        return {"available": False, "reason": "/proc/pressure is not present"}
    for res in ("cpu", "memory", "io"):
        try:
            text = Path(f"/proc/pressure/{res}").read_text()
        except OSError:
            continue
        d = {}
        for line in text.splitlines():
            parts = line.split()
            if not parts:
                continue
            tag = parts[0]  # "some" | "full"
            for tok in parts[1:]:
                k, _, v = tok.partition("=")
                if k.startswith("avg"):
                    try:
                        d[f"{tag}{k[3:]}"] = float(v)
                    except ValueError:
                        pass
        if d:
            out[res] = d
    if not out:
        return {"available": False, "reason": "no readable /proc/pressure entries"}
    out["available"] = True
    return out


def _filesystems() -> list:
    """Real, writable mounts, deduped by backing device (btrfs subvolumes all
    share one device, so / stands in for @home, @log, @pkg …)."""
    seen = {}
    try:
        lines = Path("/proc/mounts").read_text().splitlines()
    except OSError:
        return []
    skip_fs = {"proc", "sysfs", "cgroup", "cgroup2", "devtmpfs", "tmpfs",
               "devpts", "mqueue", "hugetlbfs", "debugfs", "tracefs", "bpf",
               "securityfs", "pstore", "configfs", "fusectl", "autofs",
               "ramfs", "efivarfs", "binfmt_misc", "fuse.portal",
               "fuse.gvfsd-fuse", "overlay", "squashfs", "nsfs"}
    for line in lines:
        f = line.split()
        if len(f) < 3:
            continue
        dev, mount, fstype = f[0], f[1].replace("\\040", " "), f[2]
        if fstype in skip_fs or not dev.startswith("/dev"):
            continue
        try:
            st = os.statvfs(mount)
        except OSError:
            continue
        total = st.f_frsize * st.f_blocks
        if total <= 0:
            continue
        free = st.f_frsize * st.f_bavail
        used = max(0, total - free)
        # btrfs and vfat report f_files = 0: they keep no fixed inode table, so
        # an inode percentage there would be a fabrication. Only surface it
        # where the filesystem actually accounts inodes.
        inode_pct = None
        inode_reason = None
        if st.f_files > 0:
            iused = st.f_files - st.f_favail
            inode_pct = round(100.0 * iused / st.f_files, 1)
        else:
            inode_reason = f"{fstype} does not expose a fixed inode table"
        row = {
            "mount": mount,
            "dev": dev,
            "fstype": fstype,
            "totalKb": total // 1024,
            "usedKb": used // 1024,
            "pct": round(100.0 * used / total, 1),
            "inodePct": inode_pct,
            "inodeReason": inode_reason,
        }
        # Keep the shortest mount point for a shared device (/ over /var/log).
        prev = seen.get(dev)
        if prev is None or len(mount) < len(prev["mount"]):
            seen[dev] = row
    rows = list(seen.values())
    rows.sort(key=lambda r: r["mount"])
    return rows


def _tcp_conns():
    """Connection census from /proc/net/tcp{,6}. Cheap: two file reads."""
    est = listen = timewait = 0
    any_read = False
    for f in ("/proc/net/tcp", "/proc/net/tcp6"):
        try:
            lines = Path(f).read_text().splitlines()[1:]
        except OSError:
            continue
        any_read = True
        for line in lines:
            cols = line.split()
            if len(cols) < 4:
                continue
            st = cols[3]
            if st == "01":
                est += 1
            elif st == "0A":
                listen += 1
            elif st == "06":
                timewait += 1
    if not any_read:
        return {"available": False, "reason": "cannot read /proc/net/tcp or /proc/net/tcp6"}
    return {"available": True, "established": est, "listen": listen, "timewait": timewait}


# ── GPU + thermals (raw sources verified on gowski-alienware) ────────────────
def _gpu() -> dict:
    """NVIDIA via nvidia-smi; else AMD sysfs gpu_busy_percent; else absent.

    nvidia-smi is ~25 ms here, cheap enough for the refresh cadence, and only
    ever run while the window is open. A discrete NVIDIA and an AMD iGPU can
    both be present (this laptop has both); the discrete util is the number a
    monitor wants, so NVIDIA wins when it answers.
    """
    if Path("/proc/driver/nvidia").exists():
        import shutil
        import subprocess
        smi = shutil.which("nvidia-smi")
        if smi:
            try:
                q = ("utilization.gpu,memory.used,memory.total,temperature.gpu,"
                     "power.draw,power.limit,clocks.sm,name")
                r = subprocess.run(
                    [smi, f"--query-gpu={q}",
                     "--format=csv,noheader,nounits"],
                    capture_output=True, text=True, timeout=4)
                if r.returncode == 0 and r.stdout.strip():
                    c = [x.strip() for x in r.stdout.strip().splitlines()[0].split(",")]

                    def num(v):
                        try:
                            return float(v)
                        except ValueError:
                            return None
                    def reason(i, field):
                        if i >= len(c):
                            return f"nvidia-smi did not return {field}"
                        return None if num(c[i]) is not None else f"nvidia-smi reported {field} as {c[i]}"

                    return {
                        "present": True,
                        "vendor": "nvidia",
                        "name": c[7] if len(c) > 7 else "NVIDIA GPU",
                        "utilPct": num(c[0]),
                        "utilReason": reason(0, "utilization.gpu"),
                        "memUsedMb": num(c[1]),
                        "memUsedReason": reason(1, "memory.used"),
                        "memTotalMb": num(c[2]),
                        "memTotalReason": reason(2, "memory.total"),
                        "tempC": num(c[3]),
                        "tempReason": reason(3, "temperature.gpu"),
                        "powerW": num(c[4]),
                        "powerReason": reason(4, "power.draw"),
                        "powerLimitW": num(c[5]),
                        "powerLimitReason": reason(5, "power.limit"),
                        "clockMhz": num(c[6]),
                        "clockReason": reason(6, "clocks.sm"),
                    }
            except (OSError, subprocess.SubprocessError):
                return {"present": False, "reason": "nvidia-smi failed or timed out"}
        return {"present": False, "reason": "nvidia-smi unavailable"}
    for p in sorted(Path("/sys/class/drm").glob("card*/device/gpu_busy_percent")):
        try:
            util = int(p.read_text().strip())
        except (OSError, ValueError):
            continue
        return {"present": True, "vendor": "amd", "name": "AMD GPU",
                "utilPct": float(util), "memUsedMb": None, "memTotalMb": None,
                "memUsedReason": "amdgpu gpu_busy_percent does not expose VRAM usage",
                "memTotalReason": "amdgpu gpu_busy_percent does not expose VRAM total",
                "tempC": None, "tempReason": "amdgpu temperature is not exposed by gpu_busy_percent",
                "powerW": None, "powerReason": "amdgpu power is not exposed by gpu_busy_percent",
                "powerLimitW": None, "powerLimitReason": "amdgpu power limit is not exposed by gpu_busy_percent",
                "clockMhz": None, "clockReason": "amdgpu clock is not exposed by gpu_busy_percent"}
    return {"present": False, "reason": "no readable GPU utilisation counter"}


# Which hwmon chip carries the CPU's own die temperature, best-first.
_CPU_CHIPS = ("k10temp", "coretemp", "zenpower", "cpu_thermal")
_CPU_LABELS = ("Tctl", "Tdie", "Package id 0", "CPU")


def _temps() -> dict:
    """Curated thermals: a CPU number, and the hottest sensor, each honestly
    labelled with its origin chip. A flat sensor list rides along for detail."""
    cpu_c = None
    hottest = None
    sensors = []
    for h in sorted(Path("/sys/class/hwmon").glob("hwmon*")):
        try:
            chip = (h / "name").read_text().strip()
        except OSError:
            chip = "?"
        for t in sorted(h.glob("temp*_input")):
            try:
                milli = int(t.read_text().strip())
            except (OSError, ValueError):
                continue
            if not (15000 <= milli <= 130000):
                continue
            c = milli / 1000.0
            lbl_path = t.with_name(t.name.replace("_input", "_label"))
            label = ""
            try:
                label = lbl_path.read_text().strip()
            except OSError:
                pass
            sensors.append({"chip": chip, "label": label or t.stem, "c": round(c, 1)})
            if hottest is None or c > hottest["c"]:
                hottest = {"name": f"{chip} {label}".strip(), "c": round(c, 1)}
            if cpu_c is None and (chip in _CPU_CHIPS or label in _CPU_LABELS):
                cpu_c = round(c, 1)
    return {
        "cpuC": cpu_c,
        "cpuReason": None if cpu_c is not None else "no CPU die temperature sensor identified",
        "hottest": hottest,
        "hottestReason": None if hottest is not None else "no readable hwmon temperature sensors",
        "sensors": sensors,
        "available": len(sensors) > 0,
        "reason": None if sensors else "no readable hwmon temperature sensors",
    }


# ── processes ────────────────────────────────────────────────────────────────
_STATE_NAMES = {
    "R": "running", "S": "sleeping", "D": "disk", "Z": "zombie",
    "T": "stopped", "t": "traced", "I": "idle", "X": "dead", "K": "wakekill",
}


def _proc_raw():
    """pid → light row (name/ticks/rss/threads/state/uid), and pid → io bytes.

    stat + statm are read for every process (cheap: ~18 ms for ~460 here).
    /proc/pid/io is read too but the kernel denies it for other users, so it
    lands in `io` only where readable — the caller renders the rest as
    'unavailable', never as a zero.
    """
    rows = {}
    io = {}
    try:
        ents = os.listdir("/proc")
    except OSError:
        return rows, io
    for name in ents:
        if not name.isdigit():
            continue
        pid = int(name)
        base = "/proc/" + name
        try:
            with open(base + "/stat") as f:
                stat = f.read()
            comm = stat[stat.index("(") + 1:stat.rindex(")")]
            rest = stat[stat.rindex(")") + 1:].split()
            # After comm: state(0) ppid(1) ... utime(11) stime(12) ...
            # priority(15) nice(16) num_threads(17) ... starttime(19),
            # 0-indexed into `rest`.
            ticks = int(rest[11]) + int(rest[12])
            st = rest[0]
            ppid = int(rest[1])
            nice = int(rest[16])
            threads = int(rest[17])
            starttime = int(rest[19])
            with open(base + "/statm") as f:
                sm = f.read().split()
            rss_kb = int(sm[1]) * PAGE_KB
            shr_kb = int(sm[2]) * PAGE_KB
        except (OSError, IndexError, ValueError):
            continue
        try:
            uid = os.stat(base).st_uid
        except OSError:
            uid = -1
        rows[pid] = {
            "name": comm, "ticks": ticks, "rssKb": rss_kb, "shrKb": shr_kb,
            "threads": threads, "state": st, "starttime": starttime,
            "uid": uid, "nice": nice, "ppid": ppid,
        }
        try:
            with open(base + "/io") as f:
                rb = wb = 0
                for line in f:
                    if line.startswith("read_bytes:"):
                        rb = int(line.split()[1])
                    elif line.startswith("write_bytes:"):
                        wb = int(line.split()[1])
                io[pid] = (rb, wb)
        except OSError:
            pass
    return rows, io


_UID_CACHE: dict = {}


def _uname(uid: int) -> str:
    if uid < 0:
        return "?"
    if uid not in _UID_CACHE:
        try:
            _UID_CACHE[uid] = pwd.getpwuid(uid).pw_name
        except KeyError:
            _UID_CACHE[uid] = str(uid)
    return _UID_CACHE[uid]


def _cmdline(pid: int, fallback: str) -> str:
    try:
        raw = Path(f"/proc/{pid}/cmdline").read_bytes()
    except OSError:
        return fallback
    if not raw:
        return f"[{fallback}]"  # kernel thread — no argv, bracket like ps
    return raw.replace(b"\x00", b" ").decode("utf-8", "replace").strip()


def _procs(rows, prev_rows, io_now, io_prev, dt, boot):
    """Build the process table: CPU% over the real interval, RSS, threads,
    state, owner, per-process I/O rate where readable, command, start time."""
    out = []
    tick_secs = dt * CLK_TCK
    for pid, r in rows.items():
        prev = prev_rows.get(str(pid))
        if prev is None:
            prev = prev_rows.get(pid)
        cpu = 0.0
        if prev is not None and tick_secs > 0:
            d = r["ticks"] - prev
            if d > 0:
                cpu = 100.0 * d / tick_secs  # 100 == one core saturated
        rb = wb = None
        io_reason = None
        cur_io = io_now.get(pid)
        prv_io = io_prev.get(str(pid))
        if prv_io is None:
            prv_io = io_prev.get(pid)
        if cur_io is not None and prv_io is not None and dt > 0:
            rb = max(0.0, (cur_io[0] - prv_io[0]) / dt)
            wb = max(0.0, (cur_io[1] - prv_io[1]) / dt)
        elif cur_io is None:
            io_reason = f"/proc/{pid}/io is not readable"
        elif prv_io is None:
            io_reason = "waiting for previous /proc I/O sample"
        elif dt <= 0:
            io_reason = "sample interval unavailable"
        out.append({
            "pid": pid,
            "name": r["name"],
            "cpu": round(cpu, 1),
            "rssKb": r["rssKb"],
            "shrKb": r["shrKb"],
            "threads": r["threads"],
            "state": r["state"],
            "stateName": _STATE_NAMES.get(r["state"], r["state"]),
            "user": _uname(r["uid"]),
            "nice": r["nice"],
            "ppid": r["ppid"],
            "rBps": None if rb is None else round(rb),
            "wBps": None if wb is None else round(wb),
            "ioReason": io_reason,
            "startEpoch": boot + r["starttime"] // CLK_TCK,
            "cmd": _cmdline(pid, r["name"]),
        })
    return out


def _uptime():
    try:
        sec = int(float(Path("/proc/uptime").read_text().split()[0]))
    except (OSError, ValueError, IndexError):
        return "", 0
    d, rem = divmod(sec, 86400)
    h, rem = divmod(rem, 3600)
    m = rem // 60
    if d:
        return f"{d}d {h}h {m}m", sec
    if h:
        return f"{h}h {m}m", sec
    return f"{m}m", sec


def _loadavg() -> dict:
    try:
        parts = Path("/proc/loadavg").read_text().split()
        rq = parts[3].split("/")  # running/total
        return {"avg": [float(parts[0]), float(parts[1]), float(parts[2])],
                "running": int(rq[0]), "threads": int(rq[1])}
    except (OSError, ValueError, IndexError):
        try:
            a = os.getloadavg()
            return {"avg": [round(x, 2) for x in a], "running": None,
                    "threads": None, "reason": "/proc/loadavg unreadable; os.getloadavg has no run-queue counts"}
        except OSError:
            return {"avg": [], "running": None, "threads": None,
                    "reason": "cannot read /proc/loadavg or os.getloadavg"}


# ── the snapshot ─────────────────────────────────────────────────────────────
def _sample_counters() -> dict:
    """Everything a rate is computed from, plus a wall-clock stamp."""
    return {
        "t": time.time(),
        "stat": _read_stat(),
        "net": _read_net_bytes(),
        "disk": _read_diskstats(),
    }


def _rates(a_disk, b_disk, dt):
    devs = []
    r_total = w_total = 0.0
    for name, b in b_disk.items():
        prev = a_disk.get(name)
        if prev is None or dt <= 0:
            continue
        rb = max(0.0, (b[1] - prev[1]) * SECTOR / dt)
        wb = max(0.0, (b[3] - prev[3]) * SECTOR / dt)
        r_iops = max(0.0, (b[0] - prev[0]) / dt)
        w_iops = max(0.0, (b[2] - prev[2]) / dt)
        busy = max(0.0, min(100.0, (b[4] - prev[4]) / (dt * 1000.0) * 100.0))
        devs.append({"name": name, "rBps": round(rb), "wBps": round(wb),
                     "rIops": round(r_iops, 1), "wIops": round(w_iops, 1),
                     "busyPct": round(busy, 1)})
        r_total += rb
        w_total += wb
    devs.sort(key=lambda d: d["rBps"] + d["wBps"], reverse=True)
    return devs, round(r_total), round(w_total)


def _net_rates(a_net, b_net, dt, links, quals):
    ifaces = []
    rx_total = tx_total = 0.0
    for name, b in b_net.items():
        link = links.get(name, {})
        prev = a_net.get(name)
        rx = tx = 0.0
        if prev is not None and dt > 0:
            rx = max(0.0, (b[0] - prev[0]) / dt)
            tx = max(0.0, (b[1] - prev[1]) / dt)
        up = link.get("up", False)
        ifaces.append({
            "name": name,
            "kind": link.get("kind", "wired"),
            "up": up,
            "rxBps": round(rx),
            "txBps": round(tx),
            "rxTotal": b[0],
            "txTotal": b[1],
            "speedMbps": link.get("speedMbps", 0),
            "speedReason": link.get("speedReason"),
            "wifiQual": quals.get(name, -1),
        })
        # Loopback is already excluded; count real interface traffic only.
        if up or rx > 0 or tx > 0:
            rx_total += rx
            tx_total += tx
    # Busiest, but a carrier-up interface always sorts above a down one.
    ifaces.sort(key=lambda i: (i["up"], i["rxBps"] + i["txBps"]), reverse=True)
    return ifaces, round(rx_total), round(tx_total)


def _btime(fallback: int) -> int:
    try:
        for line in Path("/proc/stat").read_text().splitlines():
            if line.startswith("btime"):
                return int(line.split()[1])
    except (OSError, ValueError, IndexError):
        pass
    return fallback


def _cap_procs(procs: list, cap: int) -> list:
    """Return the heavy hitters, not all ~450 rows: the top `cap` by CPU, then
    top 40 by RSS merged in. That covers the two axes a monitor is sorted on
    (what is burning CPU, what is holding memory) while keeping the payload and
    the rendered row count bounded. The true total rides in `nproc`."""
    by_cpu = sorted(procs, key=lambda r: (r["cpu"], r["rssKb"]), reverse=True)
    top = by_cpu[:cap]
    have = {r["pid"] for r in top}
    for r in sorted(procs, key=lambda r: r["rssKb"], reverse=True)[:40]:
        if r["pid"] not in have:
            top.append(r)
            have.add(r["pid"])
    return top


def _snapshot(want_procs: bool, cap: int = 160) -> dict:
    prev = _read_state()
    now = _sample_counters()
    proc_rows, io_now = (_proc_raw() if want_procs else ({}, {}))

    dt = 0.0
    a = None
    if prev.get("t") and prev.get("stat", {}).get("agg"):
        dt = now["t"] - prev["t"]
        if 0.2 <= dt <= 60.0:
            a = prev

    if a is None:
        # Cold start / stale file: take a second reading a moment later so the
        # first frame carries real rates rather than zeros. This is the only
        # path that sleeps, and only the first time the window opens.
        time.sleep(0.25)
        b = _sample_counters()
        proc_rows2, io_now2 = (_proc_raw() if want_procs else ({}, {}))
        a_stat, b_stat = now["stat"], b["stat"]
        a_net, b_net = now["net"], b["net"]
        a_disk, b_disk = now["disk"], b["disk"]
        dt = max(0.2, b["t"] - now["t"])
        prev_ticks = {p: r["ticks"] for p, r in proc_rows.items()}
        prev_io = io_now
        proc_rows, io_now = proc_rows2, io_now2
        save = b
    else:
        a_stat, b_stat = a["stat"], now["stat"]
        a_net, b_net = a.get("net", {}), now["net"]
        a_disk, b_disk = a.get("disk", {}), now["disk"]
        prev_ticks = prev.get("procTicks", {})
        prev_io = prev.get("procIo", {})
        save = now

    reasons = {}

    # CPU aggregate + breakdown + per-core.
    if a_stat.get("agg") and b_stat.get("agg"):
        cpu_split = _cpu_split(a_stat["agg"], b_stat["agg"])
        cpu_available = True
    else:
        cpu_split = {"busy": None}
        cpu_available = False
        reasons["cpu"] = "cannot read aggregate CPU counters from /proc/stat"
    cpu_busy = cpu_split.get("busy") if cpu_available else None
    cores = []
    ca, cb = a_stat.get("cores", []), b_stat.get("cores", [])
    if ca and cb and len(ca) == len(cb):
        cores = [_cpu_busy(x, y) for x, y in zip(ca, cb)]
    else:
        reasons["cores"] = "cannot read matching per-core counters from /proc/stat"

    def per_sec(key):
        if not a_stat or not b_stat or dt <= 0:
            return None
        av, bv = a_stat.get(key, 0), b_stat.get(key, 0)
        return round(max(0, bv - av) / dt)

    load = _loadavg()
    if load.get("reason"):
        reasons["load"] = load["reason"]
    uptime_text, uptime_secs = _uptime()
    if not uptime_text:
        reasons["uptime"] = "cannot read /proc/uptime"
    boot = _btime(int(time.time() - uptime_secs))

    disk_devs, disk_r, disk_w = _rates(a_disk, b_disk, dt)
    if not b_disk:
        disk_r = disk_w = None
        reasons["diskRates"] = "cannot read whole-device counters from /proc/diskstats"
    links = _net_links()
    ifaces, rx_bps, tx_bps = _net_rates(a_net, b_net, dt, links, _wifi_qual())
    if not b_net:
        rx_bps = tx_bps = None
        reasons["netRates"] = "cannot read byte counters from /proc/net/dev"
    fs = _filesystems()
    primary_fs = min(fs, key=lambda r: len(r["mount"])) if fs else None
    if not primary_fs:
        reasons["filesystems"] = "no readable writable /dev-backed filesystems"

    procs = []
    if want_procs:
        procs = _procs(proc_rows, prev_ticks, io_now, prev_io, dt, boot)
        procs = _cap_procs(procs, cap)
        if not proc_rows:
            reasons["processes"] = "cannot read process rows from /proc"
    else:
        reasons["processes"] = "metrics mode omits the process table"

    # Persist counters for the next call's deltas.
    _write_state({
        "t": save["t"],
        "stat": save["stat"],
        "net": save["net"],
        "disk": save["disk"],
        "procTicks": ({str(p): r["ticks"] for p, r in proc_rows.items()}
                      if want_procs else prev.get("procTicks", {})),
        "procIo": ({str(p): list(v) for p, v in io_now.items()}
                   if want_procs else prev.get("procIo", {})),
    })

    return {
        "ok": True,
        "host": os.uname().nodename,
        "kernel": os.uname().release,
        "uptime": uptime_text,
        "uptimeSecs": uptime_secs,
        "dt": round(dt, 3),
        "ncpu": NCPU,
        "nproc": len(proc_rows) if want_procs else None,
        "reasons": reasons,
        "cpu": {
            "pct": cpu_busy,
            "available": cpu_available,
            "reason": reasons.get("cpu"),
            "split": cpu_split,
            "cores": cores,
            "load": load["avg"],
            "running": load["running"] if load["running"] is not None else b_stat.get("running"),
            "blocked": b_stat.get("blocked") if b_stat else None,
            "threads": load["threads"],
            "ctxtPerSec": per_sec("ctxt"),
            "intrPerSec": per_sec("intr"),
            "forkPerSec": per_sec("forks"),
        },
        "mem": {**_mem(), "zram": _zram()},
        "psi": _pressure(),
        "disk": {
            "devices": disk_devs,
            "rBps": disk_r,
            "wBps": disk_w,
            "fs": fs,
            "pct": primary_fs["pct"] if primary_fs else None,
            "usedKb": primary_fs["usedKb"] if primary_fs else None,
            "totalKb": primary_fs["totalKb"] if primary_fs else None,
            "reason": reasons.get("filesystems"),
            "ratesReason": reasons.get("diskRates"),
        },
        "net": {
            "ifaces": ifaces,
            "rxBps": rx_bps,
            "txBps": tx_bps,
            "conns": _tcp_conns(),
            "ratesReason": reasons.get("netRates"),
        },
        "gpu": _gpu(),
        "temps": _temps(),
        "procs": procs,
    }


# ── actions ──────────────────────────────────────────────────────────────────
_SIGNALS = {"TERM": signal.SIGTERM, "KILL": signal.SIGKILL, "HUP": signal.SIGHUP}


def _signal(raw: str, name: str) -> dict:
    try:
        pid = int(raw)
    except (TypeError, ValueError):
        return {"ok": False, "error": "bad pid"}
    if pid <= 1:
        return {"ok": False, "error": "refused"}
    sig = _SIGNALS.get((name or "TERM").upper())
    if sig is None:
        return {"ok": False, "error": "bad signal"}
    try:
        os.kill(pid, sig)
    except ProcessLookupError:
        return {"ok": False, "error": "gone"}
    except PermissionError:
        return {"ok": False, "error": "denied"}
    except OSError as e:
        return {"ok": False, "error": str(e)}
    return {"ok": True, "pid": pid, "signal": name}


def _renice(raw_pid: str, raw_nice: str) -> dict:
    try:
        pid = int(raw_pid)
        nice = int(raw_nice)
    except (TypeError, ValueError):
        return {"ok": False, "error": "bad args"}
    if pid <= 1:
        return {"ok": False, "error": "refused"}
    nice = max(-20, min(19, nice))
    try:
        os.setpriority(os.PRIO_PROCESS, pid, nice)
    except ProcessLookupError:
        return {"ok": False, "error": "gone"}
    except PermissionError:
        # Lowering niceness (raising priority) needs privilege; say so plainly.
        return {"ok": False, "error": "denied"}
    except OSError as e:
        return {"ok": False, "error": str(e)}
    return {"ok": True, "pid": pid, "nice": nice}


def main() -> int:
    argv = sys.argv[1:]
    cmd = argv[0] if argv else "snapshot"

    if cmd in ("kill", "signal"):  # `kill PID [SIG]` keeps the old IPC contract
        out = _signal(argv[1] if len(argv) > 1 else "",
                      argv[2] if len(argv) > 2 else "TERM")
    elif cmd == "renice":
        out = _renice(argv[1] if len(argv) > 1 else "",
                      argv[2] if len(argv) > 2 else "0")
    elif cmd == "metrics":
        out = _snapshot(want_procs=False)
    else:  # "snapshot" / default → full reading with the process table
        cap = 160
        if len(argv) > 1 and argv[1].isdigit():
            cap = max(20, min(600, int(argv[1])))
        out = _snapshot(want_procs=True, cap=cap)

    json.dump(out, sys.stdout)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
