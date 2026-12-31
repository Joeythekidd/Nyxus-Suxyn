#!/usr/bin/env python3
"""measure.py - what the idle Nyxus desktop costs (T-0233, MSI test bench). Read-only, no root.

  measure.py [--seconds 15] [--label NAME]     one JSON line on stdout

CPU numbers are percent of ONE core, except total_pct (share of the whole processor, what a system monitor shows).
gpu_ms_s is busy milliseconds per second on the Intel render engine, from the kernel's own per-client counters.
"quiet" is false when the screen was off, the pointer moved, a window opened or closed, or the shell went to rest halfway:
throw that sample away. scene.away says which of the two states was measured.
"""
import argparse, collections, glob, json, os, re, subprocess, time

HZ = os.sysconf("SC_CLK_TCK")


def rd(p):
    try:
        with open(p) as f:
            return f.read()
    except OSError:
        return ""


def procs():
    out = {}
    for d in glob.glob("/proc/[0-9]*"):
        s = rd(d + "/stat")
        if not s:
            continue
        pid, rest = int(d[6:]), s[s.rindex(")") + 2:].split()
        out[pid] = {"comm": s[s.index("(") + 1:s.rindex(")")], "ppid": int(rest[1]), "own": int(rest[11]) + int(rest[12]),
                    "reaped": int(rest[13]) + int(rest[14]), "start": rest[19]}
    return out


def roles(ps):
    """pid -> role, for the processes that make up the desktop."""
    r = {}
    for pid, p in ps.items():
        if p["comm"] == "Hyprland":
            r[pid] = "hyprland"
        elif p["comm"] in ("qs", "quickshell"):
            a = rd("/proc/%d/cmdline" % pid)
            par = rd("/proc/%d/cmdline" % p["ppid"])         # the supervisor is a bash script: its comm is only "bash"
            r[pid] = "polkit" if "polkit-agent" in a else "shell" if "nyxus-shell-supervisor" in par else "lock"
    return r


def threads(pid):
    t = {}
    for d in glob.glob("/proc/%d/task/*" % pid):
        s = rd(d + "/stat")
        if s:
            rest = s[s.rindex(")") + 2:].split()
            t[d] = (s[s.index("(") + 1:s.rindex(")")], int(rest[11]) + int(rest[12]))
    return t


def wakes(pid):
    return sum(int(m) for d in glob.glob("/proc/%d/task/*/status" % pid)
               for m in re.findall(r"^voluntary_ctxt_switches:\s+(\d+)", rd(d), re.M))


def gpu(pid):
    seen = {}
    for f in glob.glob("/proc/%d/fdinfo/*" % pid):
        s = rd(f)
        c = re.search(r"drm-client-id:\s+(\d+)", s)
        e = re.search(r"drm-engine-render:\s+(\d+) ns", s)
        if c and e:
            seen[c.group(1)] = int(e.group(1))
    return sum(seen.values()) if seen else None


def mem(pid):
    s = rd("/proc/%d/smaps_rollup" % pid)
    return {k: round(int(v) / 1024) for k, v in re.findall(r"^(Pss|Pss_Anon|SwapPss):\s+(\d+) kB", s, re.M)}


def hypr(*a):
    try:
        return subprocess.run(["hyprctl", *a], capture_output=True, text=True, timeout=5).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return "?"


def away():
    """does the shell itself say nobody is there? (after 5 min it rests: another state, never to be compared with "in use")"""
    pid = next((p for p, r in roles(procs()).items() if r == "shell"), 0)
    try:
        out = subprocess.run(["qs", "ipc", "--pid", str(pid), "call", "away", "state"],
                             capture_output=True, text=True, timeout=5).stdout
        return json.loads(out[out.index("{"):])["away"]
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired):
        return "?"


def scene():
    return {"away": away(), "cursor": hypr("cursorpos"), "windows": hypr("clients").count("Window "),
            "dpms": [rd(f).strip() for f in glob.glob("/sys/class/drm/card*-eDP-1/dpms")]}


def snap():
    ps = procs()
    ro = roles(ps)
    first = rd("/proc/stat").split("\n")
    cpu = [int(x) for x in first[0].split()[1:9]]
    rc6 = [int(rd(f) or 0) for f in glob.glob("/sys/class/drm/card*/gt/gt0/rc6_residency_ms")]
    return {"t": time.monotonic(), "ps": ps, "roles": ro, "busy": sum(cpu) - cpu[3] - cpu[4], "all": sum(cpu),
            "forks": int(re.search(r"^processes (\d+)", "\n".join(first), re.M).group(1)),
            "ctxt": {p: wakes(p) for p in ro}, "thr": {p: threads(p) for p in ro}, "gpu": {p: gpu(p) for p in ro},
            "rc6": rc6[0] if rc6 else None}


def owner(pid, ps, ro):
    """the desktop part a helper program belongs to"""
    n = 0
    while pid in ps and n < 30:
        if pid in ro:
            return ro[pid]
        pid, n = ps[pid]["ppid"], n + 1
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seconds", type=float, default=15)
    ap.add_argument("--label", default="")
    o = ap.parse_args()
    s0, a = scene(), snap()
    time.sleep(o.seconds)
    b, s1 = snap(), scene()
    dt = b["t"] - a["t"]
    cpu, helpers, other = collections.Counter(), collections.Counter(), collections.Counter()
    for pid, p in b["ps"].items():
        q = a["ps"].get(pid)
        same = q and q["start"] == p["start"]
        own = p["own"] - (q["own"] if same else 0)
        reaped = p["reaped"] - q["reaped"] if same else 0
        role = b["roles"].get(pid)
        if role:
            cpu[role] += own
            helpers[role] += reaped
        elif pid != os.getpid():
            w = owner(p["ppid"], b["ps"], b["roles"])
            if w and w != "hyprland":
                helpers[w] += own + reaped
            elif own:
                other[p["comm"]] += own
    pct = lambda ticks: round(ticks / HZ / dt * 100, 1)
    out = {"label": o.label, "at": time.strftime("%Y-%m-%d %I:%M:%S %p"), "seconds": round(dt, 1),
           "total_pct": round((b["busy"] - a["busy"]) / max(1, b["all"] - a["all"]) * 100, 2),
           "cpu": {k: pct(v) for k, v in cpu.items()}, "helpers": {k: pct(v) for k, v in helpers.items() if v},
           "other": {k: pct(v) for k, v in other.most_common(6)}, "forks_s": round((b["forks"] - a["forks"]) / dt, 1)}
    for name in ("wakes_s", "gpu_ms_s", "mem_mb"):
        out[name] = {}
    for pid, role in b["roles"].items():
        if pid not in a["roles"]:
            continue
        out["wakes_s"][role] = round((b["ctxt"][pid] - a["ctxt"][pid]) / dt)
        if a["gpu"][pid] is not None and b["gpu"][pid] is not None:
            out["gpu_ms_s"][role] = round((b["gpu"][pid] - a["gpu"][pid]) / 1e6 / dt, 1)
        out["mem_mb"][role] = mem(pid)
        if role == "shell":
            t = collections.Counter()
            for k, (n, v) in b["thr"][pid].items():
                t["main" if k.endswith("/%d" % pid) else n] += v - a["thr"][pid].get(k, (n, 0))[1]
            out["shell_threads"] = {k: pct(v) for k, v in t.most_common(8) if v}
    if a["rc6"] is not None:
        out["gpu_awake_pct"] = round(100 - (b["rc6"] - a["rc6"]) / dt / 10, 1)
    out["scene"] = s1
    out["quiet"] = s0 == s1 and "On" in s1["dpms"]
    print(json.dumps(out))


if __name__ == "__main__":
    main()
