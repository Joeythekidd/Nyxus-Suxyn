#!/usr/bin/env python3
"""Nyxus Suxyn — the vitals sampler behind Sys.qml, as ONE long-lived process (Q-002, 2026-12-12).

Sys.qml used to start `sh -c '<awk, df, cat, basename x ~60>'` for every sample: ~160 ms of CPU every 2 s
(8 % of a core) to read a few dozen small files. This prints the SAME lines from one process (~12 ms a sample,
most of it the dell_smm driver itself), so the parser and everything drawn from it are unchanged.

stdin   one command per line:  `full 2000` | `core 5000`   (what to read, every how many ms)
        A command takes effect at once and samples at once (the old timers' triggeredOnStart).
        End of input = the shell is gone: exit.
stdout  one block per sample, then a line with a single `.`:
  0  cpu jiffies: busy total          5  millidegrees: hottest cpu gpu mem case
  1  kB: MemTotal MemAvailable SwapTotal SwapFree
  2  uptime s                         6  links: n up iface Mb/s wired|wifi wifi-quality
  3  root fs kB: used total           7  (full) nv|amd|igpu ...  or none
  4  bytes rx+tx                      8  (full) fans: n max cpu gpu fan-max

An NVIDIA card that runtime PM has powered down is reported as what it is, 0 % busy, WITHOUT asking nvidia-smi:
asking opens the device and wakes the card.

A laptop can have two graphics chips. gpu_pick() names ONE of them, and the busy figure (line 7) and the gpu
temperature (line 5) are both that chip's. 0 = its temperature is not known here: the card is asleep, or only
nvidia-smi knows it and this is a `core` sample, which never asks. Another chip's heat never stands in for it.
"""
import os
import re
import select
import shutil
import subprocess
import sys
import time
from glob import glob

NV_PROC = "/proc/driver/nvidia"


def rd(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except (OSError, ValueError):
        return ""


def num(s):
    """The shell's integer tests: a reading that is not an integer counts as 0."""
    try:
        return int(s)
    except ValueError:
        return 0


def digits(s):
    return re.sub(r"[^0-9]", "", s)


def cpu_line():
    for line in rd("/proc/stat").splitlines():
        if line.startswith("cpu "):
            v = [int(x) for x in line.split()[1:8]]
            return f"{v[0] + v[1] + v[2] + v[4] + v[5] + v[6]} {sum(v)}"
    return "0 0"


def mem_line():
    m = {}
    for line in rd("/proc/meminfo").splitlines():
        k, _, v = line.partition(":")
        if k in ("MemTotal", "MemAvailable", "SwapTotal", "SwapFree"):
            m[k] = v.split()[0]
    return " ".join(m.get(k, "0") for k in ("MemTotal", "MemAvailable", "SwapTotal", "SwapFree"))


def disk_line():
    try:
        s = os.statvfs("/")
    except OSError:
        return "0 0"
    return f"{-(-(s.f_blocks - s.f_bfree) * s.f_frsize // 1024)} {-(-s.f_blocks * s.f_frsize // 1024)}"


def net_bytes():
    total = 0
    for line in rd_raw("/proc/net/dev").splitlines():
        if ":" not in line:
            continue
        p = re.split(r"[: ]+", line)       # the same fields awk -F'[: ]+' gave
        if len(p) < 3 or re.match(r"(lo|veth|virbr|docker|br-)", p[1]):
            continue
        total += num(p[2]) + (num(p[10]) if len(p) > 10 else 0)
    return str(total)


def rd_raw(path):
    try:
        with open(path) as f:
            return f.read()
    except OSError:
        return ""


def one_card():
    return len([c for c in glob("/sys/class/drm/card*") if re.fullmatch(r"card[0-9]+", os.path.basename(c))]) < 2


def temps(seen, kind, dev, asleep, nv_deg):
    """kind and dev: gpu_pick()'s chip. asleep: it is powered down. nv_deg: what nvidia-smi just said, 0 = not asked."""
    hot = 0
    for f in sorted(glob("/sys/class/hwmon/hwmon*/temp*_input")):
        v = seen[f] = num(rd(f))
        if 15000 <= v <= 120000 and v > hot:
            hot = v
    cpu = mem = amb = board = 0
    amd = {}                               # each amdgpu chip's own sensor, by its device folder
    for d in sorted(glob("/sys/class/hwmon/hwmon*")):
        name = rd(d + "/name")
        one = seen.get(d + "/temp1_input", 0)
        if name == "k10temp":
            cpu = one
        elif name == "amdgpu":
            amd[os.path.realpath(d + "/device")] = one
        elif name == "spd5118":
            mem = max(mem, one)
        elif name in ("dell_smm", "coretemp"):
            for t in sorted(k for k in seen if k.startswith(d + "/")):
                label = rd(t[:-6] + "_label")
                if name == "coretemp":
                    if label == "Package id 0" and cpu == 0:
                        cpu = seen[t]
                elif label == "CPU" and cpu == 0:
                    cpu = seen[t]
                elif label == "GPU" and board == 0:
                    board = seen[t]        # the mainboard's own sensor, at the separate card if there is one
                elif label == "Ambient":
                    amb = seen[t]
    if kind == "nv":
        gpu = 0 if asleep else nv_deg * 1000 or board
    else:
        gpu = amd.get(os.path.realpath(dev), 0) if kind == "amd" else 0
        if gpu == 0 and one_card():        # with a single chip there is nothing to mix up
            gpu = max(amd.values(), default=0) or board
    return f"{hot} {cpu} {gpu} {mem} {amb}"


def links():
    n = up = spd = 0
    ifn = knd = "-"
    for d in sorted(glob("/sys/class/net/*")):
        b = os.path.basename(d)
        if b == "lo" or b.startswith(("veth", "docker", "br-", "virbr")):
            continue
        n += 1
        up += rd(d + "/operstate") == "up"
        # only physical links count; a wired one wins over Wi-Fi
        if os.path.exists(d + "/device") and rd(d + "/carrier") == "1":
            k = "wifi" if os.path.isdir(d + "/wireless") else "wired"
            if ifn == "-" or (knd == "wifi" and k == "wired"):
                ifn, knd, spd = b, k, digits(rd(d + "/speed")) or 0
    wq = -1
    rows = rd_raw("/proc/net/wireless").splitlines()
    if len(rows) > 2 and len(rows[2].split()) > 2:
        wq = rows[2].split()[2].replace(".", "")
    return f"{n} {up} {ifn} {spd} {knd} {wq}"


def nv_suspended():
    for d in glob("/sys/bus/pci/devices/*"):
        if rd(d + "/vendor") == "0x10de" and rd(d + "/class").startswith("0x03"):
            return rd(d + "/power/runtime_status") == "suspended"
    return False


def gpu_pick():
    """The one graphics chip this sample is about: (nv|amd|igpu|none, its device folder, its line 7). Files only."""
    if os.path.isdir(NV_PROC) and shutil.which("nvidia-smi"):
        return "nv", "", ""
    for p in sorted(glob("/sys/class/drm/card*/device/gpu_busy_percent")):
        v = rd(p)
        if v:
            return "amd", os.path.dirname(p), "amd " + v
    for card in sorted(glob("/sys/class/drm/card*")):
        a, m = rd(card + "/gt/gt0/rps_act_freq_mhz"), num(rd(card + "/gt/gt0/rps_max_freq_mhz"))
        if a and m > 0:
            return "igpu", card + "/device", f"igpu {num(a) * 100 // m} {a}"
    return "none", "", "none"


def nv_ask():
    """Line 7 and the degrees from ONE nvidia-smi call. Only for a card that is awake."""
    try:
        r = subprocess.run(["nvidia-smi", "--query-gpu=utilization.gpu,temperature.gpu",
                            "--format=csv,noheader,nounits"],
                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=4)
    except (OSError, subprocess.SubprocessError):
        return "none", 0
    c = (r.stdout.splitlines() or [""])[0].split(",")
    u = digits(c[0])
    t = num(digits(c[1].split(".")[0])) if len(c) > 1 else 0   # "52.06" is 52 degrees
    return (f"nv {u} {t}", t) if u else ("none", t)


def fans():
    n = top = cf = gf = fmax = 0
    for d in sorted(glob("/sys/class/hwmon/hwmon*")):
        for f in sorted(glob(d + "/fan*_input")):
            n += 1
            v = num(rd(f))
            top = max(top, v)
            fmax = max(fmax, num(rd(f[:-6] + "_max")))
            label = rd(f[:-6] + "_label")
            if "rocessor" in label or "CPU" in label:
                cf = v
            elif "ideo" in label or "GPU" in label or "raphic" in label:
                gf = v
            elif v > 0:
                if cf == 0:
                    cf = v
                elif gf == 0:
                    gf = v
    return f"{n} {top} {cf} {gf} {fmax}"


def sample(full):
    out = [cpu_line(), mem_line(), digits(rd("/proc/uptime").split(".")[0]) or "0", disk_line(), net_bytes()]
    kind, dev, line = gpu_pick()
    asleep, deg = kind == "nv" and nv_suspended(), 0
    if asleep:
        line = "nv 0 0"
    elif kind == "nv" and full:
        line, deg = nv_ask()
    out += [temps({}, kind, dev, asleep, deg), links()]
    if full:
        out += [line, fans()]
    return "\n".join(out) + "\n"


def main():
    if len(sys.argv) > 1 and sys.argv[1] == "once":
        sys.stdout.write(sample(sys.argv[2:3] != ["core"]))
        return 0
    full, every, due = True, 0.0, None
    buf = b""
    while True:
        wait = None if due is None else max(0.0, due - time.monotonic())
        if select.select([0], [], [], wait)[0]:
            got = os.read(0, 4096)
            if not got:
                return 0
            buf += got
            *lines, buf = buf.split(b"\n")
            for line in lines:
                p = line.decode("ascii", "replace").split()
                if len(p) == 2 and p[0] in ("full", "core") and p[1].isdigit():
                    full, every, due = p[0] == "full", max(0.5, int(p[1]) / 1000), time.monotonic()
            continue
        if due is None:
            continue
        sys.stdout.write(sample(full) + ".\n")
        sys.stdout.flush()
        due = max(due + every, time.monotonic())


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (BrokenPipeError, KeyboardInterrupt):
        os._exit(0)
