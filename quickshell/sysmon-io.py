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


_MEM = None     # `stream` only: the previous reading's counters, instead of a file written every 8 s


def _read_state() -> dict:
    if _MEM:
        return _MEM
    try:
        return json.loads(STATE.read_text())
    except (OSError, ValueError):
        return {}


def _write_state(state: dict) -> None:
    global _MEM
    if _MEM is not None:
        _MEM = state
        return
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
    extra = {
        # The breakdown every real monitor shows beside "used": what the kernel
        # has promised (commit), what it can take back (inactive / reclaimable
        # slab), and its own bookkeeping (page tables, unreclaimable slab).
        "committedKb": m.get("Committed_AS"),
        "commitLimitKb": m.get("CommitLimit"),
        "activeKb": m.get("Active"),
        "inactiveKb": m.get("Inactive"),
        "slabKb": m.get("Slab"),
        "sreclaimKb": m.get("SReclaimable"),
        "sunreclaimKb": m.get("SUnreclaim"),
        "pageTablesKb": m.get("PageTables"),
        "mappedKb": m.get("Mapped"),
        "anonKb": m.get("AnonPages"),
        "kernelStackKb": m.get("KernelStack"),
        "writebackKb": m.get("Writeback"),
        "hugeTotal": m.get("HugePages_Total"),
        "hugeFree": m.get("HugePages_Free"),
        "hugeSizeKb": m.get("Hugepagesize"),
    }
    return {
        **extra,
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
        # The whole-disk name the device lives on (nvme0n1p2 -> nvme0n1), so the
        # UI can tie a mount to its device's throughput row.
        base = os.path.basename(os.path.realpath(dev))
        parent = base
        try:
            sysp = Path("/sys/class/block") / base
            if (sysp / "partition").exists():
                parent = sysp.resolve().parent.name
        except OSError:
            pass
        row = {
            "mount": mount,
            "dev": dev,
            "disk": parent,
            "fstype": fstype,
            "totalKb": total // 1024,
            "usedKb": used // 1024,
            "freeKb": free // 1024,
            "readOnly": bool(st.f_flag & os.ST_RDONLY),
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


# ── GPU + thermals (raw sources verified on the reference laptop) ────────────────
def _pci_runtime(vendor: str):
    """runtime_status of the first display-class PCI device from `vendor`
    ("0x10de" NVIDIA). "suspended" means the card is powered down by runtime
    PM; anything that queries it (nvidia-smi included) wakes it up."""
    for d in sorted(Path("/sys/bus/pci/devices").glob("*")):
        try:
            if (d / "vendor").read_text().strip() != vendor:
                continue
            if not (d / "class").read_text().strip().startswith("0x03"):
                continue
        except OSError:
            continue
        return d.name, _rd_text(d / "power" / "runtime_status")
    return None, None


def _rd_text(p):
    try:
        return Path(p).read_text().strip()
    except OSError:
        return None


def _intel_engine_ns() -> dict:
    """{PCI slot: {"client engine": ns / engines of that class}} for every i915/xe client
    whose fdinfo we may read. That is this user's programs, the compositor and
    the shell among them; a client shared by several fds counts once."""
    out = {}
    for n in os.listdir("/proc"):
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


def _intel_gpus(prev_rc6: dict, now_t: float, prev_t: float, prev_eng=None):
    """Intel GPUs: busy % = the time the busiest engine worked, from the
    kernel's per-client engine counters (T-0326). It used to be the time NOT in
    RC6, but that is how long the GPU was AWAKE: short, frequent frames keep it
    awake and read as 100 % while the engines rest between them. That figure is
    still here, under its own name, awakePct. Both need two readings; the first
    sample after open says None rather than a guess."""
    out, rc6_now = [], {}
    prev_eng, eng_now = prev_eng or {}, None
    for card in sorted(Path("/sys/class/drm").glob("card[0-9]")):
        gt = card / "gt" / "gt0"
        if _rd_text(card / "device" / "vendor") != "0x8086" or not gt.is_dir():
            continue
        if eng_now is None:
            eng_now = _intel_engine_ns()
        slot = (card / "device").resolve().name
        rc6 = _rd_text(gt / "rc6_residency_ms")
        act = _rd_text(gt / "rps_act_freq_mhz")
        mx = _rd_text(gt / "rps_max_freq_mhz")
        rp0 = _rd_text(gt / "rps_RP0_freq_mhz")
        dt = now_t - prev_t
        busy = _engine_busy(prev_eng.get(slot), eng_now.get(slot), dt)
        reason = None
        if busy is None:
            reason = ("waiting for a second engine reading" if eng_now.get(slot)
                      else "no program here publishes its engine time")
        awake = None
        if rc6 is not None and rc6.isdigit():
            rc6_now[card.name] = int(rc6)
            prev = prev_rc6.get(card.name)
            if prev is not None and dt >= 0.2:
                awake = round(max(0.0, min(100.0, 100.0 * (1.0 - (int(rc6) - prev) / (dt * 1000.0)))), 1)
        out.append({
            "present": True, "vendor": "intel", "id": card.name,
            "name": "Intel integrated graphics",
            "utilPct": busy, "utilReason": reason,
            "utilNote": "time its busiest engine worked, for your own programs",
            "awakePct": awake,
            "clockMhz": float(act) if act and act.isdigit() else None,
            "clockReason": None if act else "rps_act_freq_mhz not readable",
            "maxClockMhz": float(rp0 or mx) if (rp0 or mx or "").isdigit() else None,
            "memUsedMb": None, "memTotalMb": None,
            "memUsedReason": "integrated graphics share system memory",
            "memTotalReason": "integrated graphics share system memory",
            "tempC": None, "tempReason": "the iGPU has no separate sensor (it shares the CPU package)",
            "powerW": None, "powerReason": "package power is root-only (RAPL)",
            "asleep": False,
        })
    return out, rc6_now, eng_now or {}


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
        slot, rt = _pci_runtime("0x10de")
        if rt == "suspended":
            # Powered down by runtime PM. Asking nvidia-smi would wake it (and
            # keep it awake while the window is open) just to report idle, so
            # report the true state instead: asleep, doing no work.
            return {
                "present": True, "vendor": "nvidia", "name": "NVIDIA GPU",
                "asleep": True, "slot": slot,
                "utilPct": 0.0, "utilNote": "asleep — powered down, no work running",
                "memUsedMb": None, "memUsedReason": "asleep (reading it would wake it)",
                "memTotalMb": None, "memTotalReason": "asleep (reading it would wake it)",
                "tempC": None, "tempReason": "asleep (reading it would wake it)",
                "powerW": 0.0, "powerReason": None,
                "powerLimitW": None, "powerLimitReason": "asleep (reading it would wake it)",
                "clockMhz": None, "clockReason": "asleep",
            }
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
                        "asleep": False,
                        "slot": slot,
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
                pass
        # The card is there (the driver is loaded) but gave no reading: keep it
        # on the page with the reason instead of making the GPU disappear.
        why = "nvidia-smi is not installed" if not smi else "nvidia-smi gave no reading"
        return {"present": True, "vendor": "nvidia", "name": "NVIDIA GPU", "asleep": False, "slot": slot,
                "unreadable": True, "utilPct": None, "utilReason": why,
                "memUsedMb": None, "memUsedReason": why, "memTotalMb": None, "memTotalReason": why,
                "tempC": None, "tempReason": why, "powerW": None, "powerReason": why,
                "powerLimitW": None, "powerLimitReason": why, "clockMhz": None, "clockReason": why}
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


def _fans() -> dict:
    """Every hwmon tachometer: rpm, the published maximum where there is one,
    and the chip's own label. A fan reading 0 rpm is a real reading (stopped,
    which laptops do at idle), so it is kept, not dropped."""
    fans = []
    for h in sorted(Path("/sys/class/hwmon").glob("hwmon*")):
        chip = _rd_text(h / "name") or "?"
        for f in sorted(h.glob("fan*_input"), key=lambda p: int("".join(c for c in p.name if c.isdigit()) or 0)):
            try:
                rpm = int(f.read_text().strip())
            except (OSError, ValueError):
                continue
            stem = f.name[:-len("_input")]
            label = _rd_text(h / (stem + "_label")) or ""
            mx = _rd_text(h / (stem + "_max"))
            fans.append({"chip": chip, "id": stem, "label": label,
                         "rpm": rpm, "maxRpm": int(mx) if mx and mx.isdigit() and int(mx) > 0 else None})
    return {"available": bool(fans), "fans": fans,
            "reason": None if fans else "no readable hwmon fan tachometers"}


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
            "cpuSecs": round(r["ticks"] / CLK_TCK, 1),
            "startEpoch": boot + r["starttime"] // CLK_TCK,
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
        # argv is read only for the rows that survive the cap (it was ~40% of
        # a full-table snapshot when read for every process first).
        for r in procs:
            r["cmd"] = _cmdline(r["pid"], r["name"])
        if not proc_rows:
            reasons["processes"] = "cannot read process rows from /proc"
    else:
        reasons["processes"] = "metrics mode omits the process table"

    # GPUs: the discrete card (nvidia/amd) as `gpu`, every GPU in `gpus`.
    gpu = _gpu()
    prev_t = float(prev.get("t") or 0.0)
    igpus, rc6_now, eng_now = _intel_gpus(prev.get("rc6", {}) if prev_t else {}, now["t"], prev_t or now["t"],
                                          prev.get("igpuEng", {}) if prev_t else {})
    gpus = ([gpu] if gpu.get("present") else []) + igpus
    if not gpu.get("present") and igpus:
        gpu = dict(igpus[0])

    # Package power from the RAPL energy counter, where the kernel lets a user
    # read it (many distros make it root-only since the PLATYPUS advisory).
    power = _power()
    pkg_w = None
    if power.get("raplUj") is not None and prev.get("raplUj") is not None and prev_t:
        d_uj = power["raplUj"] - prev["raplUj"]
        dts = now["t"] - prev_t
        if d_uj >= 0 and dts >= 0.2:
            pkg_w = round(d_uj / 1e6 / dts, 2)
    power["packageW"] = pkg_w

    # Persist counters for the next call's deltas.
    _write_state({
        "t": save["t"],
        "stat": save["stat"],
        "net": save["net"],
        "disk": save["disk"],
        "rc6": rc6_now,
        "igpuEng": eng_now,
        "raplUj": power.get("raplUj"),
        "procTicks": ({str(p): r["ticks"] for p, r in proc_rows.items()}
                      if want_procs else prev.get("procTicks", {})),
        "procIo": ({str(p): list(v) for p, v in io_now.items()}
                   if want_procs else prev.get("procIo", {})),
    })

    return {
        "ok": True,
        "host": os.uname().nodename,
        "user": _uname(os.getuid()),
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
        "gpu": gpu,
        "gpus": gpus,
        "temps": _temps(),
        "fans": _fans(),
        "power": power,
        "cpuInfo": _cpu_info(),
        "diskInfo": _disk_info(),
        "procs": procs,
    }


# ── actions ──────────────────────────────────────────────────────────────────
_SIGNALS = {"TERM": signal.SIGTERM, "KILL": signal.SIGKILL, "HUP": signal.SIGHUP,
            "STOP": signal.SIGSTOP, "CONT": signal.SIGCONT, "INT": signal.SIGINT}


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


# ── power, clocks, disk identity (point-in-time sysfs reads) ─────────────────
def _rd(path, default=None):
    try:
        return Path(path).read_text().strip()
    except OSError:
        return default


def _rdnum(path):
    v = _rd(path)
    try:
        return float(v) if v is not None else None
    except ValueError:
        return None


def _power() -> dict:
    """Battery + mains + (where readable) package power. Every field the
    firmware does not publish stays None with a reason, never a zero."""
    ps = Path("/sys/class/power_supply")
    bats, mains = [], []
    try:
        ents = sorted(ps.iterdir())
    except OSError:
        return {"available": False, "reason": "cannot read /sys/class/power_supply"}
    for d in ents:
        typ = _rd(d / "type")
        if typ == "Battery":
            vnow = _rdnum(d / "voltage_now")
            vmin = _rdnum(d / "voltage_min_design")
            cur = _rdnum(d / "current_now")
            pnow = _rdnum(d / "power_now")
            watts = None
            if pnow is not None and pnow > 0:
                watts = pnow / 1e6
            elif vnow is not None and cur is not None and cur > 0:
                watts = vnow * cur / 1e12
            # energy in uWh: native, else charge(uAh) x design/now voltage
            e_now, e_full, e_des = (_rdnum(d / "energy_now"), _rdnum(d / "energy_full"),
                                    _rdnum(d / "energy_full_design"))
            if e_now is None:
                v = vmin or vnow
                cn, cf, cd = (_rdnum(d / "charge_now"), _rdnum(d / "charge_full"),
                              _rdnum(d / "charge_full_design"))
                if v and cn is not None:
                    e_now = cn * v / 1e6
                    e_full = cf * v / 1e6 if cf is not None else None
                    e_des = cd * v / 1e6 if cd is not None else None
            status = _rd(d / "status") or "Unknown"
            cap = _rdnum(d / "capacity")
            eta = None
            if watts and watts > 0.5 and e_now is not None:
                if status == "Discharging":
                    eta = e_now / 1e6 / watts * 3600
                elif status == "Charging" and e_full is not None:
                    eta = max(0.0, e_full - e_now) / 1e6 / watts * 3600
            bats.append({
                "name": d.name, "status": status, "pct": cap,
                "watts": None if watts is None else round(watts, 2),
                "wattsReason": None if watts is not None else
                    ("battery is idle (no current flowing)" if status in ("Not charging", "Full")
                     else "firmware did not publish power or current"),
                "voltage": None if vnow is None else round(vnow / 1e6, 2),
                "energyWh": None if e_now is None else round(e_now / 1e6, 1),
                "fullWh": None if e_full is None else round(e_full / 1e6, 1),
                "designWh": None if e_des is None else round(e_des / 1e6, 1),
                "healthPct": (round(100.0 * e_full / e_des, 1)
                              if e_full and e_des else None),
                "cycles": _rdnum(d / "cycle_count"),
                "tech": _rd(d / "technology"), "model": _rd(d / "model_name"),
                "mfr": _rd(d / "manufacturer"),
                "etaSecs": None if eta is None else round(eta),
            })
        elif typ in ("Mains", "USB"):
            mains.append({"name": d.name, "online": _rd(d / "online") == "1"})
    # powerprofilesctl is itself a Python program (~150 ms of CPU); running it
    # on every refresh made the monitor a measurable load. Cache it for 30 s
    # beside the counter state; the firmware profile is a free sysfs read.
    profile = None
    cache = STATE.with_name("sysmon-ppd.json")
    try:
        c = json.loads(cache.read_text())
        if time.time() - float(c.get("t", 0)) < 30:
            profile = c.get("v")
        else:
            raise ValueError("stale")
    except (OSError, ValueError, TypeError):
        try:
            import shutil
            import subprocess
            ppc = shutil.which("powerprofilesctl")
            if ppc:
                r = subprocess.run([ppc, "get"], capture_output=True, text=True, timeout=2)
                if r.returncode == 0:
                    profile = r.stdout.strip() or None
        except (OSError, subprocess.SubprocessError):
            pass
        try:
            cache.write_text(json.dumps({"t": time.time(), "v": profile}))
        except OSError:
            pass
    platform_profile = _rd_text("/sys/firmware/acpi/platform_profile")
    # The package power cap a laptop's EC / a tuning service set (RAPL PL1),
    # in watts. Readable by users even where the energy counter is not.
    pl1 = _rdnum("/sys/class/powercap/intel-rapl:0/constraint_0_power_limit_uw")
    rapl = None
    rapl_reason = None
    try:
        rapl = int(Path("/sys/class/powercap/intel-rapl:0/energy_uj").read_text().strip())
    except (OSError, ValueError):
        rapl_reason = "package energy counter is root-only on this kernel"
    return {"available": True, "batteries": bats, "mains": mains,
            "onAc": any(m["online"] for m in mains) if mains else None,
            "profile": profile, "platformProfile": platform_profile,
            "pl1W": None if pl1 is None else round(pl1 / 1e6, 1),
            "raplUj": rapl, "raplReason": rapl_reason}


def _cpu_info() -> dict:
    model = None
    try:
        for line in Path("/proc/cpuinfo").read_text().splitlines():
            if line.startswith("model name"):
                model = line.split(":", 1)[1].strip()
                break
    except OSError:
        pass
    freqs = []
    for i in range(NCPU):
        v = _rdnum(f"/sys/devices/system/cpu/cpu{i}/cpufreq/scaling_cur_freq")
        freqs.append(None if v is None else round(v / 1000.0))
    base = "/sys/devices/system/cpu/cpu0/cpufreq/"
    sockets = set()
    for i in range(NCPU):
        v = _rd(f"/sys/devices/system/cpu/cpu{i}/topology/physical_package_id")
        if v is not None:
            sockets.add(v)
    cores = set()
    for i in range(NCPU):
        v = _rd(f"/sys/devices/system/cpu/cpu{i}/topology/core_id")
        if v is not None:
            cores.add((_rd(f"/sys/devices/system/cpu/cpu{i}/topology/physical_package_id"), v))
    maxf = _rdnum(base + "cpuinfo_max_freq")
    minf = _rdnum(base + "cpuinfo_min_freq")
    return {
        "model": model, "logical": NCPU, "physical": len(cores) or None,
        "sockets": len(sockets) or None,
        "freqMhz": freqs if any(f is not None for f in freqs) else None,
        "freqReason": None if any(f is not None for f in freqs) else "cpufreq is not exposed",
        "maxMhz": None if maxf is None else round(maxf / 1000.0),
        "minMhz": None if minf is None else round(minf / 1000.0),
        "governor": _rd(base + "scaling_governor"),
        "epp": _rd(base + "energy_performance_preference"),
        "driver": _rd(base + "scaling_driver"),
    }


def _disk_info() -> dict:
    out = {}
    try:
        names = sorted(p.name for p in Path("/sys/block").iterdir())
    except OSError:
        return out
    mounts = {}
    try:
        for line in Path("/proc/mounts").read_text().splitlines():
            f = line.split()
            if len(f) >= 2 and f[0].startswith("/dev/"):
                mounts.setdefault(os.path.basename(f[0]), []).append(f[1].replace("\\040", " "))
    except OSError:
        pass
    for n in names:
        if n.startswith(("loop", "ram", "dm-", "zram")):
            continue
        b = Path("/sys/block") / n
        size = _rdnum(b / "size")
        mnts = []
        for pn in [n] + [p.name for p in b.iterdir() if p.name.startswith(n)]:
            mnts += mounts.get(pn, [])
        out[n] = {
            "model": (_rd(b / "device/model") or "").strip() or None,
            "sizeKb": None if size is None else int(size * 512 // 1024),
            "rotational": _rd(b / "queue/rotational") == "1",
            "removable": _rd(b / "removable") == "1",
            "mounts": mnts,
        }
    return out


# ── per-process drill-down (on demand, one pid) ──────────────────────────────
def _status_fields(pid: int) -> dict:
    out = {}
    try:
        for line in Path(f"/proc/{pid}/status").read_text().splitlines():
            k, _, v = line.partition(":")
            out[k] = v.strip()
    except OSError:
        pass
    return out


def _kb(v):
    try:
        return int(str(v).split()[0])
    except (ValueError, IndexError):
        return None


def _sock_inodes(pid: int) -> set:
    inodes = set()
    try:
        for fd in os.listdir(f"/proc/{pid}/fd"):
            try:
                t = os.readlink(f"/proc/{pid}/fd/{fd}")
            except OSError:
                continue
            if t.startswith("socket:["):
                inodes.add(t[8:-1])
    except OSError:
        pass
    return inodes


_TCP_ST = {"01": "ESTABLISHED", "02": "SYN_SENT", "03": "SYN_RECV", "04": "FIN_WAIT1",
           "05": "FIN_WAIT2", "06": "TIME_WAIT", "07": "CLOSE", "08": "CLOSE_WAIT",
           "09": "LAST_ACK", "0A": "LISTEN", "0B": "CLOSING"}


def _hex_addr(h: str, v6: bool) -> str:
    import socket
    import struct
    ip, _, port = h.partition(":")
    try:
        p = int(port, 16)
        if not v6:
            a = socket.inet_ntoa(struct.pack("<I", int(ip, 16)))
        else:
            raw = bytes.fromhex(ip)
            a = socket.inet_ntop(socket.AF_INET6, b"".join(
                raw[i:i + 4][::-1] for i in range(0, 16, 4)))
        return f"{a}:{p}"
    except (ValueError, OSError, struct.error):
        return h


def _net_table():
    """inode -> row for every TCP/UDP socket the kernel will tell us about."""
    rows = {}
    for proto, f, v6 in (("tcp", "/proc/net/tcp", False), ("tcp6", "/proc/net/tcp6", True),
                         ("udp", "/proc/net/udp", False), ("udp6", "/proc/net/udp6", True)):
        try:
            lines = Path(f).read_text().splitlines()[1:]
        except OSError:
            continue
        for line in lines:
            c = line.split()
            if len(c) < 10:
                continue
            st = _TCP_ST.get(c[3], c[3]) if proto.startswith("tcp") else (
                "UNCONN" if c[3] == "07" else ("ESTABLISHED" if c[3] == "01" else c[3]))
            rows[c[9]] = {"proto": proto, "local": _hex_addr(c[1], v6),
                          "remote": _hex_addr(c[2], v6), "state": st,
                          "txq": int(c[4].split(":")[0], 16) if ":" in c[4] else 0,
                          "rxq": int(c[4].split(":")[1], 16) if ":" in c[4] else 0}
    return rows


def _detail(raw: str) -> dict:
    try:
        pid = int(raw)
    except (TypeError, ValueError):
        return {"ok": False, "error": "bad pid"}
    base = f"/proc/{pid}"
    if not os.path.isdir(base):
        return {"ok": False, "error": "gone"}
    d = {"ok": True, "pid": pid}
    reasons = {}

    def link(name):
        try:
            return os.readlink(f"{base}/{name}")
        except OSError as e:
            return None if e.errno != 13 else ""
    exe = link("exe")
    d["exe"] = exe if exe else None
    if exe is None:
        reasons["exe"] = "kernel thread (no executable)"
    elif exe == "":
        reasons["exe"] = "not readable (another user's process)"
    d["cwd"] = link("cwd") or None
    if not d["cwd"]:
        reasons["cwd"] = "working directory not readable"
    d["cmd"] = _cmdline(pid, "")
    d["exeDir"] = os.path.dirname(exe) if exe else None
    st = _status_fields(pid)
    d["name"] = st.get("Name") or _rd_text(f"{base}/comm")
    d["state"] = (st.get("State") or "").split(" ", 1)[-1].strip("()") or None
    try:
        uid = int((st.get("Uid") or "-1").split()[0])
    except ValueError:
        uid = -1
    d["user"] = _uname(uid)
    d["uid"] = uid
    try:
        s = Path(f"{base}/stat").read_text()
        rest = s[s.rindex(")") + 1:].split()
        d["cpuSecs"] = round((int(rest[11]) + int(rest[12])) / CLK_TCK, 1)
        d["startEpoch"] = _btime(0) + int(rest[19]) // CLK_TCK
    except (OSError, ValueError, IndexError):
        d["cpuSecs"] = None
        d["startEpoch"] = None
    try:
        io = {}
        for line in Path(f"{base}/io").read_text().splitlines():
            k, _, v = line.partition(":")
            io[k.strip()] = int(v)
        d["ioReadBytes"] = io.get("read_bytes")
        d["ioWriteBytes"] = io.get("write_bytes")
        d["ioRchar"] = io.get("rchar")
        d["ioWchar"] = io.get("wchar")
    except (OSError, ValueError):
        d["ioReadBytes"] = d["ioWriteBytes"] = None
        reasons["io"] = "I/O counters not readable (another user's process)"
    d["envCount"] = None
    try:
        d["envCount"] = Path(f"{base}/environ").read_bytes().count(b"\0")
    except OSError:
        pass
    d["ppid"] = int(st.get("PPid", 0) or 0)
    d["tgid"] = int(st.get("Tgid", pid) or pid)
    d["threads"] = int(st.get("Threads", 0) or 0)
    d["vszKb"] = _kb(st.get("VmSize"))
    d["rssKb"] = _kb(st.get("VmRSS"))
    d["swapKb"] = _kb(st.get("VmSwap"))
    d["peakKb"] = _kb(st.get("VmHWM"))
    d["volCtx"] = int(st.get("voluntary_ctxt_switches", 0) or 0)
    d["nonvolCtx"] = int(st.get("nonvoluntary_ctxt_switches", 0) or 0)
    try:
        d["ppidName"] = Path(f"/proc/{d['ppid']}/comm").read_text().strip() if d["ppid"] else None
    except OSError:
        d["ppidName"] = None
    # PSS from smaps_rollup where readable (own processes)
    pss = None
    try:
        for line in Path(f"{base}/smaps_rollup").read_text().splitlines():
            if line.startswith("Pss:"):
                pss = _kb(line.split(":", 1)[1])
                break
    except OSError:
        reasons["pss"] = "smaps_rollup not readable"
    d["pssKb"] = pss
    # cpu affinity + oom + ionice-ish
    try:
        aff = sorted(os.sched_getaffinity(pid))
        d["affinity"] = aff
    except OSError:
        d["affinity"] = None
        reasons["affinity"] = "affinity not readable"
    d["oomScore"] = _kb(_rd(f"{base}/oom_score"))
    d["nice"] = None
    try:
        d["nice"] = os.getpriority(os.PRIO_PROCESS, pid)
    except OSError:
        pass
    # cgroup -> systemd unit / scope
    unit = None
    try:
        for line in Path(f"{base}/cgroup").read_text().splitlines():
            path = line.rsplit(":", 1)[-1]
            parts = [x for x in path.split("/") if x]
            for x in reversed(parts):
                if x.endswith((".service", ".scope", ".slice")):
                    unit = x
                    break
            if unit:
                break
    except OSError:
        pass
    d["unit"] = unit
    # file descriptors (count + first N targets)
    fds, nfd = [], None
    try:
        names = os.listdir(f"{base}/fd")
        nfd = len(names)
        for fdn in sorted(names, key=lambda x: int(x) if x.isdigit() else 0)[:60]:
            try:
                t = os.readlink(f"{base}/fd/{fdn}")
            except OSError:
                continue
            fds.append({"fd": int(fdn) if fdn.isdigit() else -1, "target": t})
    except OSError:
        reasons["fds"] = "file descriptors not readable (another user's process)"
    d["fdCount"] = nfd
    d["fds"] = fds
    # sockets owned by this pid
    socks = []
    ino = _sock_inodes(pid)
    if ino:
        tbl = _net_table()
        for i in ino:
            if i in tbl:
                socks.append(tbl[i])
    d["sockets"] = socks
    # children
    kids = []
    try:
        for n in os.listdir("/proc"):
            if not n.isdigit():
                continue
            try:
                s = Path(f"/proc/{n}/stat").read_text()
                rest = s[s.rindex(")") + 1:].split()
                if int(rest[1]) == pid:
                    kids.append({"pid": int(n), "name": s[s.index("(") + 1:s.rindex(")")]})
            except (OSError, ValueError, IndexError):
                continue
    except OSError:
        pass
    d["children"] = kids[:40]
    d["reasons"] = reasons
    return d


def _drm_fdinfo() -> dict:
    """Per-process GPU engine time from /proc/<pid>/fdinfo (the kernel's DRM
    client stats: i915, xe, amdgpu, nouveau and recent nvidia-open all publish
    `drm-engine-<name>: <ns>`). Busy % = engine-ns delta over wall time, kept
    against the previous call in a small runtime file. Only processes whose fds
    we may read (your own) can be measured; others stay unattributed."""
    state_p = STATE.with_name("sysmon-drm.json")
    try:
        prev = json.loads(state_p.read_text())
    except (OSError, ValueError):
        prev = {}
    now_t = time.time()
    cur = {}           # "pid:client" -> {"ns": total, "pid": pid, "drv": driver}
    names = {}
    for n in os.listdir("/proc"):
        if not n.isdigit():
            continue
        fd_dir = f"/proc/{n}/fd"
        try:
            ents = os.scandir(fd_dir)
        except OSError:
            continue
        seen_clients = set()
        with ents:
            for e in ents:
                try:
                    t = os.readlink(e.path)
                except OSError:
                    continue
                if not t.startswith("/dev/dri/"):
                    continue
                try:
                    txt = Path(f"/proc/{n}/fdinfo/{e.name}").read_text()
                except OSError:
                    continue
                client, drv, ns = None, None, 0
                for line in txt.splitlines():
                    if line.startswith("drm-client-id:"):
                        client = line.split(":", 1)[1].strip()
                    elif line.startswith("drm-driver:"):
                        drv = line.split(":", 1)[1].strip()
                    elif line.startswith("drm-engine-") and not line.startswith("drm-engine-capacity"):
                        try:
                            ns += int(line.split(":", 1)[1].split()[0])
                        except (ValueError, IndexError):
                            pass
                if client is None or client in seen_clients:
                    continue
                seen_clients.add(client)
                key = f"{n}:{client}"
                cur[key] = {"ns": ns, "pid": int(n), "drv": drv}
        if seen_clients:
            try:
                names[int(n)] = Path(f"/proc/{n}/comm").read_text().strip()
            except OSError:
                names[int(n)] = "?"
    out = {}
    dt = now_t - float(prev.get("t", 0) or 0)
    pv = prev.get("c", {})
    for key, c in cur.items():
        p = pv.get(key)
        if p is None or dt < 0.2 or dt > 120:
            continue
        pct = max(0.0, (c["ns"] - p) / (dt * 1e9) * 100.0)
        row = out.setdefault(c["pid"], {"pid": c["pid"], "name": names.get(c["pid"], "?"),
                                        "pct": 0.0, "drivers": []})
        row["pct"] = round(min(100.0, row["pct"] + pct), 1)
        if c["drv"] and c["drv"] not in row["drivers"]:
            row["drivers"].append(c["drv"])
    try:
        state_p.write_text(json.dumps({"t": now_t, "c": {k: v["ns"] for k, v in cur.items()}}))
    except OSError:
        pass
    return {"rows": list(out.values()), "baseline": not pv, "clients": len(cur)}


def _gpuprocs() -> dict:
    import shutil
    import subprocess
    drm = _drm_fdinfo()
    smi = shutil.which("nvidia-smi")
    if not Path("/proc/driver/nvidia").exists() or not smi:
        return {"ok": True, "available": False, "reason": "no NVIDIA driver / nvidia-smi on this machine",
                "procs": [], "drm": drm}
    _slot, rt = _pci_runtime("0x10de")
    if rt == "suspended":
        return {"ok": True, "available": True, "asleep": True, "procs": [], "drm": drm,
                "reason": "the NVIDIA GPU is asleep: nothing is running on it"}
    procs = {}
    try:
        r = subprocess.run([smi, "pmon", "-c", "1"], capture_output=True, text=True, timeout=4)
        cols = []
        for line in r.stdout.splitlines():
            if line.startswith("#"):
                h = line.lstrip("#").split()
                if "pid" in h and "command" in h:
                    cols = h   # newer drivers add jpg/ofa columns before `command`
                continue
            if not line.strip():
                continue
            c = line.split()
            if len(c) < 9 or not c[1].isdigit():
                continue
            ci = cols.index("command") if cols else 8

            def n(v):
                try:
                    return float(v)
                except ValueError:
                    return None
            procs[int(c[1])] = {"pid": int(c[1]), "type": c[2], "sm": n(c[3]), "mem": n(c[4]),
                                "enc": n(c[5]), "dec": n(c[6]), "name": " ".join(c[ci:])}
        r2 = subprocess.run([smi, "--query-compute-apps=pid,used_memory", "--format=csv,noheader,nounits"],
                            capture_output=True, text=True, timeout=4)
        for line in r2.stdout.splitlines():
            c = [x.strip() for x in line.split(",")]
            if len(c) == 2 and c[0].isdigit() and int(c[0]) in procs:
                try:
                    procs[int(c[0])]["memMb"] = float(c[1])
                except ValueError:
                    pass
    except (OSError, subprocess.SubprocessError):
        return {"ok": True, "available": False, "reason": "nvidia-smi failed or timed out", "procs": [], "drm": drm}
    return {"ok": True, "available": True, "asleep": False, "procs": list(procs.values()), "drm": drm}


def _conns() -> dict:
    """Every socket with its owning process where the kernel lets us see it."""
    tbl = _net_table()
    owner = {}
    own_seen = 0
    readable = []
    try:
        for n in os.listdir("/proc"):
            if not n.isdigit():
                continue
            try:
                fds = os.listdir(f"/proc/{n}/fd")
            except OSError:
                continue
            own_seen += 1
            readable.append(int(n))
            name = None
            for fd in fds:
                try:
                    t = os.readlink(f"/proc/{n}/fd/{fd}")
                except OSError:
                    continue
                if t.startswith("socket:[") and t[8:-1] in tbl and t[8:-1] not in owner:
                    if name is None:
                        try:
                            name = Path(f"/proc/{n}/comm").read_text().strip()
                        except OSError:
                            name = "?"
                    owner[t[8:-1]] = (int(n), name)
    except OSError:
        pass
    rows = []
    for ino, r in tbl.items():
        if r["local"].startswith(("127.", "[::1]", "::1")) and r["state"] == "UNCONN":
            pass
        o = owner.get(ino)
        row = dict(r)
        row["pid"] = o[0] if o else None
        row["proc"] = o[1] if o else None
        rows.append(row)
    rows.sort(key=lambda r: (r["state"] != "ESTABLISHED", r["state"] != "LISTEN", r["proto"], r["local"]))
    by_pid = {}
    for r in rows:
        if r["pid"] is not None:
            by_pid[str(r["pid"])] = by_pid.get(str(r["pid"]), 0) + 1
    return {"ok": True, "rows": rows[:700], "total": len(rows), "byPid": by_pid, "readable": readable,
            "visibleProcs": own_seen,
            "ownerNote": "Owners are shown for your own processes; other users' sockets stay unattributed."}


# ── startup apps + services (read-mostly) ────────────────────────────────────
def _xdg_config_home() -> Path:
    return Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config"))


def _parse_desktop(path: Path) -> dict:
    d = {}
    in_entry = False
    try:
        for line in path.read_text(errors="replace").splitlines():
            line = line.strip()
            if line.startswith("["):
                in_entry = line == "[Desktop Entry]"
                continue
            if in_entry and "=" in line and not line.startswith("#"):
                k, _, v = line.partition("=")
                if k.strip() not in d:
                    d[k.strip()] = v.strip()
    except OSError:
        pass
    return d


def _startup() -> dict:
    dirs = []
    user_dir = _xdg_config_home() / "autostart"
    dirs.append(("user", user_dir))
    for sd in (os.environ.get("XDG_CONFIG_DIRS") or "/etc/xdg").split(":"):
        if sd:
            dirs.append(("system", Path(sd) / "autostart"))
    seen = {}
    # T-0246: an UNREADABLE folder is reported per scope, never passed off as
    # an empty one. A folder that does not exist is honestly empty.
    errors = {}
    for scope, d in dirs:
        try:
            files = [d / n for n in sorted(os.listdir(d)) if n.endswith(".desktop")]
        except FileNotFoundError:
            continue
        except OSError as e:
            msg = f"{d}: {e.strerror or e}"
            errors[scope] = (errors[scope] + "; " + msg) if scope in errors else msg
            continue
        for f in files:
            if f.name in seen:
                seen[f.name]["overrides"] = scope == "system"
                continue
            e = _parse_desktop(f)
            hidden = e.get("Hidden", "").lower() == "true" or \
                e.get("X-GNOME-Autostart-enabled", "").lower() == "false"
            seen[f.name] = {
                "file": f.name, "path": str(f), "scope": scope,
                "name": e.get("Name") or f.stem, "comment": e.get("Comment") or e.get("GenericName") or "",
                "exec": e.get("Exec", ""), "enabled": not hidden,
                "onlyShowIn": e.get("OnlyShowIn", ""), "notShowIn": e.get("NotShowIn", ""),
                "delay": e.get("X-GNOME-Autostart-Delay", ""),
                "editable": scope == "user",
            }
    rows = sorted(seen.values(), key=lambda r: (not r["enabled"], r["name"].lower()))
    # shape kept backward-compatible: the failure fields are additions
    return {"ok": True, "rows": rows, "userDir": str(user_dir),
            "scopeFails": errors or None,
            "reason": "; ".join(f"{k}: {v}" for k, v in errors.items()) if errors else None}


def _startup_toggle(fname: str, on: str) -> dict:
    """Enable/disable an autostart entry the way every desktop does: write a
    USER copy with Hidden=true (disable) or without it (enable). System files
    are never edited; nothing is deleted."""
    if not fname or "/" in fname or not fname.endswith(".desktop"):
        return {"ok": False, "error": "bad name"}
    udir = _xdg_config_home() / "autostart"
    target = udir / fname
    want = on.lower() in ("1", "on", "true", "yes")
    src = target if target.exists() else None
    if src is None:
        for sd in (os.environ.get("XDG_CONFIG_DIRS") or "/etc/xdg").split(":"):
            cand = Path(sd) / "autostart" / fname
            if cand.exists():
                src = cand
                break
    if src is None:
        return {"ok": False, "error": "not found"}
    try:
        udir.mkdir(parents=True, exist_ok=True)
        lines = src.read_text(errors="replace").splitlines()
        out, in_entry, done = [], False, False
        for ln in lines:
            s = ln.strip()
            if s.startswith("["):
                if in_entry and not done:
                    out.append("Hidden=" + ("false" if want else "true"))
                    done = True
                in_entry = s == "[Desktop Entry]"
                out.append(ln)
                continue
            if in_entry and s.partition("=")[0].strip() in ("Hidden", "X-GNOME-Autostart-enabled"):
                continue
            out.append(ln)
        if in_entry and not done:
            out.append("Hidden=" + ("false" if want else "true"))
        tmp = udir / (fname + ".tmp")
        tmp.write_text("\n".join(out) + "\n")
        os.replace(tmp, target)
    except OSError as e:
        return {"ok": False, "error": str(e)}
    return {"ok": True, "file": fname, "enabled": want}


def _services() -> dict:
    """Read-only unit census from systemctl. Never starts/stops anything."""
    import shutil
    import subprocess
    sc = shutil.which("systemctl")
    if not sc:
        return {"ok": True, "available": False, "reason": "systemctl not found", "rows": []}
    rows = []
    reasons = []
    scope_fail = {}        # T-0246: which scope failed, so the UI never shows it as empty
    for scope, extra in (("system", []), ("user", ["--user"])):
        try:
            r = subprocess.run([sc, *extra, "show", "--type=service", "--all",
                                "-p", "Id,Description,ActiveState,SubState,UnitFileState,MainPID,MemoryCurrent,Result"],
                               capture_output=True, text=True, timeout=6)
        except (OSError, subprocess.SubprocessError):
            reasons.append(f"{scope}: systemctl show failed")
            scope_fail[scope] = "systemctl show failed"
            continue
        if r.returncode != 0 and not r.stdout.strip():
            msg = r.stderr.strip()[:90] or "systemctl show failed"
            reasons.append(f"{scope}: {msg}")
            scope_fail[scope] = msg
            continue
        for block in r.stdout.split("\n\n"):
            kv = {}
            for line in block.splitlines():
                k, _, v = line.partition("=")
                kv[k] = v
            if not kv.get("Id"):
                continue
            if kv.get("ActiveState") == "inactive" and kv.get("UnitFileState") in ("", "static", "indirect", "disabled", "masked") \
                    and kv.get("Result", "success") == "success":
                continue
            mem = kv.get("MemoryCurrent", "")
            rows.append({
                "scope": scope, "name": kv["Id"], "desc": kv.get("Description", ""),
                "active": kv.get("ActiveState", ""), "sub": kv.get("SubState", ""),
                "enabled": kv.get("UnitFileState", ""), "pid": int(kv["MainPID"]) if kv.get("MainPID", "0").isdigit() and kv["MainPID"] != "0" else None,
                "memKb": int(mem) // 1024 if mem.isdigit() and int(mem) < 2 ** 60 else None,
                "result": kv.get("Result", ""),
            })
    rows.sort(key=lambda r: (r["active"] != "failed", r["active"] != "active", r["scope"], r["name"]))
    return {"ok": True, "available": bool(rows) or not reasons, "rows": rows,
            "reason": "; ".join(reasons) if reasons else None,
            "scopeFails": scope_fail or None}


def _affinity(raw_pid: str, cpulist: str) -> dict:
    try:
        pid = int(raw_pid)
        cpus = {int(x) for x in cpulist.split(",") if x != ""}
    except ValueError:
        return {"ok": False, "error": "bad args"}
    if pid <= 1 or not cpus or any(c < 0 or c >= NCPU for c in cpus):
        return {"ok": False, "error": "refused"}
    try:
        os.sched_setaffinity(pid, cpus)
    except ProcessLookupError:
        return {"ok": False, "error": "gone"}
    except PermissionError:
        return {"ok": False, "error": "denied"}
    except OSError as e:
        return {"ok": False, "error": str(e)}
    return {"ok": True, "pid": pid, "cpus": sorted(cpus)}


def _write_private(path: Path, text: str) -> None:
    """Exports hold command lines and paths: create them owner-only (0600), never overwrite."""
    fd = os.open(str(path), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(text)


def _export(kind: str, outdir: str) -> dict:
    """Write a full snapshot (system + process table) to a NEW timestamped file.
    Never overwrites. kind: json | csv (process table only)."""
    snap = _snapshot(want_procs=True, cap=100000)   # every process: no silent cap
    snap["power"] = _power()
    snap["exportedAt"] = time.strftime("%Y-%m-%dT%H:%M:%S%z")
    d = Path(outdir) if outdir else Path.home() / "Downloads"
    try:
        d.mkdir(parents=True, exist_ok=True)
    except OSError as e:
        return {"ok": False, "error": str(e)}
    stamp = time.strftime("%Y%m%d-%H%M%S")
    ext = "csv" if kind == "csv" else "json"
    path = d / f"system-monitor-{snap['host']}-{stamp}.{ext}"
    n = 1
    while path.exists():
        n += 1
        path = d / f"system-monitor-{snap['host']}-{stamp}-{n}.{ext}"
    try:
        if ext == "json":
            _write_private(path, json.dumps(snap, indent=2))
        else:
            import csv
            with open(os.open(str(path), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w", newline="") as f:
                w = csv.writer(f)
                cols = ["pid", "name", "user", "state", "cpu", "rssKb", "threads", "nice", "rBps", "wBps", "cpuSecs", "cmd"]
                w.writerow(cols)
                for p in snap["procs"]:
                    w.writerow([p.get(c, "") if p.get(c) is not None else "" for c in cols])
    except OSError as e:
        return {"ok": False, "error": str(e)}
    return {"ok": True, "path": str(path), "bytes": path.stat().st_size, "rows": len(snap["procs"])}


def _descendants(root: int) -> list:
    """Every descendant of `root`, deepest first (children before parents)."""
    kids = {}
    for n in os.listdir("/proc"):
        if not n.isdigit():
            continue
        try:
            s = Path(f"/proc/{n}/stat").read_text()
            ppid = int(s[s.rindex(")") + 1:].split()[1])
        except (OSError, ValueError, IndexError):
            continue
        kids.setdefault(ppid, []).append(int(n))
    order, stack = [], [(root, 0)]
    seen = set()
    while stack:
        pid, depth = stack.pop()
        if pid in seen:
            continue
        seen.add(pid)
        if pid != root:
            order.append((depth, pid))
        for c in kids.get(pid, []):
            stack.append((c, depth + 1))
    order.sort(key=lambda x: -x[0])
    return [p for _, p in order]


def _signal_tree(raw: str, name: str) -> dict:
    """End a process AND everything it started (Task Manager's "End process
    tree"): children first, deepest first, so a parent cannot respawn them,
    then the process itself. Refuses pid 1 and this helper's own ancestry."""
    try:
        root = int(raw)
    except (TypeError, ValueError):
        return {"ok": False, "error": "bad pid"}
    if root <= 1:
        return {"ok": False, "error": "refused"}
    me, anc = os.getpid(), set()
    p = me
    while p > 1:
        anc.add(p)
        try:
            s = Path(f"/proc/{p}/stat").read_text()
            p = int(s[s.rindex(")") + 1:].split()[1])
        except (OSError, ValueError, IndexError):
            break
    if root in anc:
        return {"ok": False, "error": "refused (this would end the monitor itself)"}
    sig = _SIGNALS.get((name or "TERM").upper())
    if sig is None:
        return {"ok": False, "error": "bad signal"}
    targets = [x for x in _descendants(root) if x not in anc] + [root]
    done, denied, gone = 0, 0, 0
    for pid in targets:
        try:
            os.kill(pid, sig)
            done += 1
        except ProcessLookupError:
            gone += 1
        except PermissionError:
            denied += 1
        except OSError:
            denied += 1
    if done == 0:
        return {"ok": False, "error": "denied" if denied else "gone", "count": len(targets)}
    return {"ok": True, "pid": root, "signal": name, "count": done,
            "denied": denied, "gone": gone}


def _ifaddrs() -> dict:
    """Addresses, MAC, MTU and state per interface. `ip -j addr` is one
    short spawn; it is only called while the Network page is open."""
    import shutil
    import subprocess
    out = {}
    ip = shutil.which("ip")
    if ip:
        try:
            r = subprocess.run([ip, "-j", "addr"], capture_output=True, text=True, timeout=3)
            for it in json.loads(r.stdout or "[]"):
                name = it.get("ifname")
                if not name or name == "lo":
                    continue
                v4 = [f"{a.get('local')}/{a.get('prefixlen')}" for a in it.get("addr_info", []) if a.get("family") == "inet"]
                v6 = [f"{a.get('local')}/{a.get('prefixlen')}" for a in it.get("addr_info", [])
                      if a.get("family") == "inet6" and a.get("scope") != "link"]
                ll = [a.get("local") for a in it.get("addr_info", []) if a.get("family") == "inet6" and a.get("scope") == "link"]
                out[name] = {"mac": it.get("address"), "mtu": it.get("mtu"),
                             "state": it.get("operstate"), "v4": v4, "v6": v6, "linkLocal": ll,
                             "type": it.get("link_type")}
        except (OSError, subprocess.SubprocessError, ValueError):
            pass
    if not out:
        for d in sorted(Path("/sys/class/net").glob("*")):
            if d.name == "lo":
                continue
            out[d.name] = {"mac": _rd_text(d / "address"), "mtu": _rdnum(d / "mtu"),
                           "state": _rd_text(d / "operstate"), "v4": [], "v6": [], "linkLocal": [],
                           "reason": "addresses need `ip` (iproute2)"}
    # Totals since boot + errors/drops, from /proc/net/dev (all columns).
    try:
        for line in Path("/proc/net/dev").read_text().splitlines()[2:]:
            nm, _, rest = line.partition(":")
            nm = nm.strip()
            if nm in out:
                c = rest.split()
                out[nm].update({"rxBytes": int(c[0]), "rxPackets": int(c[1]), "rxErrs": int(c[2]),
                                "rxDrop": int(c[3]), "txBytes": int(c[8]), "txPackets": int(c[9]),
                                "txErrs": int(c[10]), "txDrop": int(c[11])})
    except (OSError, ValueError, IndexError):
        pass
    for nm in out:
        d = Path("/sys/class/net") / nm
        out[nm]["virtual"] = not (d / "device").exists()
        out[nm]["driver"] = os.path.basename(os.path.realpath(d / "device" / "driver")) if (d / "device" / "driver").exists() else None
    return {"ok": True, "ifaces": out}


def _hypr_cmdline() -> str:
    for n in os.listdir("/proc"):
        if not n.isdigit():
            continue
        try:
            if Path(f"/proc/{n}/comm").read_text().strip() in ("Hyprland", ".Hyprland-wrapp"):
                return Path(f"/proc/{n}/cmdline").read_bytes().replace(b"\0", b" ").decode("utf-8", "replace")
        except OSError:
            continue
    return ""


def _lua_arg(s: str):
    """The string literal passed to nyx.autostart( ... ) — "..", '..' or [[..]]."""
    s = s.strip()
    if s.startswith("[["):
        end = s.find("]]", 2)
        return s[2:end] if end > 0 else None
    if s[:1] in ("'", '"'):
        q = s[0]
        i, buf = 1, []
        while i < len(s):
            ch = s[i]
            if ch == "\\" and i + 1 < len(s):
                buf.append(s[i + 1])
                i += 2
                continue
            if ch == q:
                return "".join(buf)
            buf.append(ch)
            i += 1
    return None


_SH_WORDS = {"sh", "bash", "-c", "exec", "command", "-v", "&&", "&", "||", "true", "false", "unset",
             "export", "for", "do", "done", "in", "if", "then", "fi", "while", "else", "env", "nohup",
             "setsid", "sleep", ":", "[", "]", "test", "echo", "pkill", "pgrep", "kill"}


def _program_of(cmd: str) -> str:
    """A friendly name for a session command: the first word that is a real
    program, skipping shell wrappers, loop variables, sleeps and redirections."""
    import re
    import shlex
    try:
        toks = shlex.split(cmd.replace(";", " ; "), posix=True)
    except ValueError:
        toks = cmd.split()
    flat = []
    for t in toks:  # unwrap `sh -c '...'` bodies
        flat += t.replace(";", " ; ").split() if " " in t else [t]
    skip_next = False
    for t in flat:
        if skip_next:
            skip_next = False
            continue
        if t == "for":
            skip_next = True
            continue
        t = re.sub(r"^\$\{?HOME\}?/|^~/", "", t.strip("\"'"))
        if re.match(r"^[A-Z_][A-Z0-9_]+$", t):     # an environment variable name (unset FOO)
            continue
        if (t in _SH_WORDS or not t or t.startswith(("$", "-", ">", "2>", "<")) or "=" in t
                or t.isdigit() or not re.match(r"^[\w./+-]{2,}$", t)):
            continue
        return os.path.basename(t)
    return cmd[:40]


def _session_startup() -> dict:
    """Programs the desktop session itself starts (Hyprland exec-once / the
    Lua nyx.autostart). READ-ONLY: these live in the compositor config, and a
    monitor must not rewrite it. Reports the file and line of each entry."""
    home = Path.home()
    hdir = Path(os.environ.get("XDG_CONFIG_HOME") or (home / ".config")) / "hypr"
    cmdline = _hypr_cmdline()
    rows, mode, files = [], None, []
    errors = []        # T-0246: a config that could not be read is reported, not an empty list
    lua_init = None
    if ".lua" in cmdline:
        for tok in cmdline.split():
            if tok.endswith(".lua"):
                lua_init = Path(os.path.expanduser(tok))
                break
    if lua_init is None and not cmdline and (hdir / "lua" / "init.lua").exists() and not (hdir / "hyprland.conf").exists():
        lua_init = hdir / "lua" / "init.lua"
    if lua_init is not None and lua_init.exists():
        mode = "lua"
        root = lua_init.parent
        files.append(lua_init)
        try:
            for line in lua_init.read_text(errors="replace").splitlines():
                t = line.strip()
                if t.startswith("--") or "require(" not in t:
                    continue
                mod = _lua_arg(t.split("require(", 1)[1])
                if mod:
                    f = root / (mod.replace(".", "/") + ".lua")
                    if f.exists():
                        files.append(f)
        except OSError as e:
            errors.append(f"{lua_init}: {e.strerror or e}")
        for f in files:
            try:
                lines = f.read_text(errors="replace").splitlines()
            except OSError as e:
                errors.append(f"{f}: {e.strerror or e}")
                continue
            for i, line in enumerate(lines, 1):
                t = line.strip()
                if t.startswith("--") or "nyx.autostart(" not in t or t.startswith("function"):
                    continue
                cmd = _lua_arg(t.split("nyx.autostart(", 1)[1])
                if cmd:
                    rows.append({"cmd": cmd.strip(), "file": str(f), "line": i})
    else:
        mode = "conf"
        seen = set()

        def walk(f: Path):
            if f in seen or not f.exists():
                return
            seen.add(f)
            files.append(f)
            try:
                lines = f.read_text(errors="replace").splitlines()
            except OSError as e:
                errors.append(f"{f}: {e.strerror or e}")
                return
            for i, line in enumerate(lines, 1):
                t = line.strip()
                if t.startswith("#"):
                    continue
                k, _, v = t.partition("=")
                k = k.strip()
                if k == "exec-once":
                    rows.append({"cmd": v.strip(), "file": str(f), "line": i})
                elif k == "source":
                    import glob
                    for g in sorted(glob.glob(os.path.expanduser(v.strip()))):
                        walk(Path(g))
        walk(hdir / "hyprland.conf")
    for r in rows:
        r["program"] = _program_of(r["cmd"])
    if not files:
        errors.append("no session config found (hyprland.conf or lua init)")
    # shape kept backward-compatible: `reason` is an addition
    return {"ok": True, "mode": mode, "running": bool(cmdline), "rows": rows,
            "files": [str(f) for f in files], "editable": False,
            "reason": "; ".join(errors) if errors else None,
            "note": "Set in the desktop session's own config; shown read-only."}


def _export_history(outdir: str) -> dict:
    """Write the CSV the UI pipes in (its in-memory graph history) to a NEW
    timestamped file. Never overwrites."""
    data = sys.stdin.read()
    if not data.strip():
        return {"ok": False, "error": "nothing to export"}
    d = Path(outdir) if outdir else Path.home() / "Downloads"
    try:
        d.mkdir(parents=True, exist_ok=True)
    except OSError as e:
        return {"ok": False, "error": str(e)}
    stamp = time.strftime("%Y%m%d-%H%M%S")
    host = os.uname().nodename
    path = d / f"system-monitor-history-{host}-{stamp}.csv"
    n = 1
    while path.exists():
        n += 1
        path = d / f"system-monitor-history-{host}-{stamp}-{n}.csv"
    try:
        _write_private(path, data)
    except OSError as e:
        return {"ok": False, "error": str(e)}
    return {"ok": True, "path": str(path), "bytes": path.stat().st_size, "rows": data.count("\n") - 1}


def _stream(every_ms: int, cap: int) -> int:
    """One full reading per line, every `every_ms`, from one process: the Vitals
    card's feed. A fresh `snapshot` process per reading spent most of its CPU on
    starting python. Ends when nobody reads the pipe any more."""
    global _MEM
    _MEM = {}
    due = time.monotonic()
    while True:
        line = json.dumps(_snapshot(want_procs=True, cap=cap))
        try:
            sys.stdout.write(line + "\n")
            sys.stdout.flush()
        except BrokenPipeError:
            os._exit(0)
        due = max(due + every_ms / 1000.0, time.monotonic())
        time.sleep(max(0.0, due - time.monotonic()))


def main() -> int:
    argv = sys.argv[1:]
    cmd = argv[0] if argv else "snapshot"

    if cmd == "stream":
        ms = int(argv[1]) if len(argv) > 1 and argv[1].isdigit() else 8000
        cap = int(argv[2]) if len(argv) > 2 and argv[2].isdigit() else 160
        return _stream(max(500, ms), max(20, min(600, cap)))

    # Preview-harness hook ONLY: the fenced render harness has no D-Bus (so no
    # systemctl) and no compositor config, so it replays a reading recorded on
    # the real machine. Never set on a live desktop.
    replay = os.environ.get("SYSMON_REPLAY_DIR") or ""
    if replay and cmd in ("services", "session"):
        f = Path(replay) / f"{cmd}.json"
        if f.exists():
            sys.stdout.write(f.read_text())
            return 0

    if cmd in ("kill", "signal"):  # `kill PID [SIG]` keeps the old IPC contract
        out = _signal(argv[1] if len(argv) > 1 else "",
                      argv[2] if len(argv) > 2 else "TERM")
    elif cmd == "renice":
        out = _renice(argv[1] if len(argv) > 1 else "",
                      argv[2] if len(argv) > 2 else "0")
    elif cmd == "detail":
        out = _detail(argv[1] if len(argv) > 1 else "")
    elif cmd == "gpuprocs":
        out = _gpuprocs()
    elif cmd == "conns":
        out = _conns()
    elif cmd == "startup":
        out = _startup()
    elif cmd == "startup-toggle":
        out = _startup_toggle(argv[1] if len(argv) > 1 else "", argv[2] if len(argv) > 2 else "")
    elif cmd == "services":
        out = _services()
    elif cmd == "affinity":
        out = _affinity(argv[1] if len(argv) > 1 else "", argv[2] if len(argv) > 2 else "")
    elif cmd == "export":
        out = _export(argv[1] if len(argv) > 1 else "json", argv[2] if len(argv) > 2 else "")
    elif cmd == "metrics":
        out = _snapshot(want_procs=False)
    elif cmd == "signal-tree":
        out = _signal_tree(argv[1] if len(argv) > 1 else "", argv[2] if len(argv) > 2 else "TERM")
    elif cmd == "export-history":
        out = _export_history(argv[1] if len(argv) > 1 else "")
    elif cmd == "ifaddrs":
        out = _ifaddrs()
    elif cmd == "session":
        out = _session_startup()
    else:  # "snapshot" / default → full reading with the process table
        cap = 160
        if len(argv) > 1 and argv[1] == "all":
            cap = 1 << 30           # tree view: every process, no cap
        elif len(argv) > 1 and argv[1].isdigit():
            cap = max(20, min(600, int(argv[1])))
        out = _snapshot(want_procs=True, cap=cap)

    json.dump(out, sys.stdout)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
