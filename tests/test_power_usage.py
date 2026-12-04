#!/usr/bin/env python3
"""python3 -I tests/test_power_usage.py — power-usage-io.py on a fake /proc and /sys (Q-031, pow-app-usage).

Builds a tiny process tree (compositor -> terminal -> compiler, compositor -> shell -> helper, a root service),
takes two samples five minutes apart while discharging at 12 W, and checks who is credited with what."""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
IO = HERE / "power-usage-io.py"
ME = os.getuid()
fails = 0


def check(cond, msg):
    global fails
    if not cond:
        fails += 1
        print("FAIL", msg)


def proc(root, pid, comm, ppid, ticks, start, uid=ME, cmd=None):
    d = root / str(pid)
    d.mkdir(parents=True, exist_ok=True)
    # pid (comm) state ppid pgrp session tty tpgid flags minflt cminflt majflt cmajflt utime stime cutime cstime
    # prio nice threads itreal starttime ...
    f = ["S", str(ppid)] + ["0"] * 9 + [str(ticks), "0"] + ["0"] * 6 + [str(start)] + ["0"] * 10
    (d / "stat").write_text(f"{pid} ({comm}) " + " ".join(f) + "\n")
    (d / "status").write_text(f"Name:\t{comm}\nUid:\t{uid}\t{uid}\t{uid}\t{uid}\n")
    (d / "cmdline").write_bytes(b"\0".join(x.encode() for x in (cmd or [comm])) + b"\0")
    (d / "fd").mkdir(exist_ok=True)


def run(env, *args):
    r = subprocess.run([sys.executable, "-I", str(IO), *args], capture_output=True, text=True, env=env, timeout=30)
    check(r.returncode == 0, f"{args} exit {r.returncode}: {r.stderr}")
    return json.loads(r.stdout)


with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as td:
    td = Path(td)
    P, S, ST = td / "proc", td / "sys", td / "state"
    bat = S / "class" / "power_supply" / "BAT0"
    ac = S / "class" / "power_supply" / "AC"
    for d, kv in ((bat, {"type": "Battery", "present": "1", "status": "Discharging", "power_now": "12000000"}),
                  (ac, {"type": "Mains", "online": "0"})):
        d.mkdir(parents=True)
        for k, v in kv.items():
            (d / k).write_text(v + "\n")
    P.mkdir()
    (P / "uptime").write_text("1000.00 900.00\n")
    (P / "stat").write_text("cpu  1000 0 500 90000 100 0 0 0 0 0\n")
    proc(P, 1, "systemd", 0, 50, 1, uid=0)
    proc(P, 100, "Hyprland", 1, 400, 100)
    proc(P, 200, "ghostty", 100, 100, 200)
    proc(P, 201, "zsh", 200, 10, 210)
    proc(P, 300, "qs", 100, 300, 300)
    proc(P, 301, "python3", 300, 20, 310, cmd=["python3", "/x/sysmon-io.py", "snapshot"])
    proc(P, 400, "jett-daemon", 1, 100, 400, uid=0)
    env = dict(os.environ, NYXUS_POWER_PROC=str(P), NYXUS_POWER_SYS=str(S), XDG_STATE_HOME=str(ST),
               NYXUS_POWER_NOW="1000000")
    out = run(env, "sample")
    check(out.get("baseline") is True, "first sample is the baseline")

    # five minutes later: the compiler was born and ran, the shell and the terminal worked, a service ran
    (P / "uptime").write_text("1300.00 1100.00\n")
    (P / "stat").write_text("cpu  1700 0 800 99000 100 0 0 0 0 0\n")   # busy +1000 ticks
    proc(P, 200, "ghostty", 100, 150, 200)                                # +50
    proc(P, 202, "cc1", 201, 400, 1000 * 100 + 50)                        # born after the last sample: +400
    proc(P, 300, "qs", 100, 400, 300)                                     # +100
    proc(P, 301, "python3", 300, 70, 310, cmd=["python3", "/x/sysmon-io.py", "snapshot"])   # +50
    proc(P, 400, "jett-daemon", 1, 300, 400, uid=0)                       # +200
    proc(P, 100, "Hyprland", 1, 500, 100)                                 # +100
    env["NYXUS_POWER_NOW"] = str(1000000 + 300)
    out = run(env, "sample")
    check(out.get("baseline") is False and out.get("busy") == 1000, f"second sample measured: {out}")

    rep = run(env, "report", "--hours", "24")
    apps = {a["name"]: a for a in rep["apps"]}
    check(apps.get("Terminal", {}).get("ticks") == 450, f"terminal credited with its compiler: {apps.get('Terminal')}")
    check(apps.get("Nyxus shell", {}).get("ticks") == 150, f"shell + its helper: {apps.get('Nyxus shell')}")
    check(apps.get("jett-daemon", {}).get("kind") == "system", "root service listed as system")
    check(apps.get("Desktop (Hyprland)", {}).get("ticks") == 100, "compositor")
    check(rep["battery_mins"] == 5 and abs(rep["battery_wh"] - 1.0) < 0.01, f"12 W x 5 min = 1 Wh: {rep}")
    check(abs(apps["Terminal"]["wh"] - 0.45) < 0.01, f"terminal 45 % of 1 Wh: {apps['Terminal']['wh']}")
    check(rep["apps"][0]["name"] == "Terminal", "sorted by energy")
    check(rep["avg_watts"] == 12.0, f"average draw {rep['avg_watts']}")

    # plugged in: share recorded, no energy invented
    (bat / "status").write_text("Charging\n")
    (ac / "online").write_text("1\n")
    (P / "stat").write_text("cpu  1800 0 800 99900 100 0 0 0 0 0\n")
    proc(P, 300, "qs", 100, 500, 300)
    env["NYXUS_POWER_NOW"] = str(1000000 + 600)
    run(env, "sample")
    rep2 = run(env, "report", "--hours", "24")
    check(rep2["battery_wh"] == rep["battery_wh"], "plugged-in interval adds no battery energy")
    check(rep2["covered_mins"] == 10, f"two intervals measured: {rep2['covered_mins']}")

    # a gap of more than an hour (asleep) is not an interval
    env["NYXUS_POWER_NOW"] = str(1000000 + 600 + 7200)
    out = run(env, "sample")
    check(out.get("baseline") is True and out.get("gap") == 7200, f"sleep gap: {out}")

    # the window: a 1-hour report two hours later sees nothing
    env["NYXUS_POWER_NOW"] = str(1000000 + 600 + 7200 + 10)
    rep3 = run(env, "report", "--hours", "1")
    check(rep3["apps"] == [] and rep3["covered_mins"] == 0, "old samples fall out of a short window")

    # awake on the fake tree: no NVIDIA card, battery read, never crashes without logind
    aw = run(env, "awake")
    check(aw["dgpu"] == {"present": False}, f"no NVIDIA card in the fake sys: {aw['dgpu']}")
    check(aw["battery"]["present"] is True, "battery present")

print(f"power_usage: {'FAILED ' + str(fails) if fails else 'all checks OK'}")
sys.exit(1 if fails else 0)
