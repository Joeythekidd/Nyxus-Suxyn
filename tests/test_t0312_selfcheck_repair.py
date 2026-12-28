#!/usr/bin/env python3
"""T-0312 (PRP-0548): nyxus-selfcheck --notify calm repair-in-progress notice
and hidden rollback while /run/nyxus-kernel-repair exists.

Runs the real bin/nyxus-selfcheck --notify with a stand-in notify-send,
scratch state dir, and temporary NYXUS_SELFCHECK_REPAIR_MARK directory.
Run: python3 -B tests/test_t0312_selfcheck_repair.py   (exit 0 = PASS)
"""
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True

REPO = pathlib.Path(__file__).resolve().parent.parent
SELFCHECK = REPO / "bin/nyxus-selfcheck"

bad = 0


def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond:
        bad += 1


def write_verdict(state_dir, *, is_ok, boot_critical=False, when="2026-12-27T10:00:00+00:00", fails=0, rolled_back=False):
    state_dir.mkdir(parents=True, exist_ok=True)
    data = {
        "schema": 1,
        "when": when,
        "source": "hook",
        "ok": is_ok,
        "boot_critical": boot_critical,
        "fails": fails,
        "warns": 0,
        "checks": [],
        "pre_snapshot": None,
        "post_snapshot": None,
        "rolled_back": rolled_back,
        "rollback": "nyxus-update --rollback",
    }
    tmp = state_dir / ".last.json.tmp"
    tmp.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    tmp.replace(state_dir / "last.json")


def make_env(tmp, *, repair_mark, max_wait="10", rollback_action=""):
    home = tmp / "home"
    cache = tmp / "cache"
    state_dir = tmp / "state"
    home.mkdir(parents=True, exist_ok=True)
    cache.mkdir(parents=True, exist_ok=True)
    state_dir.mkdir(parents=True, exist_ok=True)

    log_file = tmp / "notify.jsonl"
    ns_stub = tmp / "notify-send-stub"
    ns_stub.write_text(
        f"#!{sys.executable}\n"
        "import json, os, sys\n"
        f"with open({str(log_file)!r}, 'a', encoding='utf-8') as fh:\n"
        "    fh.write(json.dumps(sys.argv[1:]) + '\\n')\n"
        "action = os.environ.get('STUB_NOTIFY_ACTION', '')\n"
        "if action and '-A' in sys.argv[1:]:\n"
        "    print(action)\n",
        encoding="utf-8",
    )
    ns_stub.chmod(0o755)

    rb_log = tmp / "rollback.log"
    rb_stub = tmp / "rollback-stub"
    rb_stub.write_text(
        "#!/usr/bin/env bash\n"
        f"printf '%s\\n' \"$*\" >> {str(rb_log)!r}\n"
        "echo 'rollback ok'\n",
        encoding="utf-8",
    )
    rb_stub.chmod(0o755)

    env = os.environ.copy()
    env.update(
        HOME=str(home),
        XDG_CACHE_HOME=str(cache),
        NYXUS_SELFCHECK_STATE_DIR=str(state_dir),
        NYXUS_SELFCHECK_NOTIFY_SEND=str(ns_stub),
        NYXUS_SELFCHECK_BUS_WAIT="0",
        NYXUS_SELFCHECK_ROLLBACK_CMD=str(rb_stub),
        NYXUS_SELFCHECK_REPAIR_MARK=str(repair_mark),
        NYXUS_SELFCHECK_REPAIR_POLL="0.05",
        NYXUS_SELFCHECK_REPAIR_MAX_WAIT=str(max_wait),
        STUB_NOTIFY_ACTION=rollback_action,
    )
    return env, state_dir, log_file, rb_log


def read_calls(log_file):
    if not log_file.exists():
        return []
    return [json.loads(line) for line in log_file.read_text(encoding="utf-8").splitlines() if line.strip()]


def wait_for_calls(log_file, count, timeout=5.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        calls = read_calls(log_file)
        if len(calls) >= count:
            return calls
        time.sleep(0.02)
    return read_calls(log_file)


def has_rollback_action(argv):
    return "-A" in argv or any("rollback" in a.lower() for a in argv)


def urgency_of(argv):
    for i, arg in enumerate(argv):
        if arg in ("-u", "--urgency") and i + 1 < len(argv):
            return argv[i + 1]
        if arg.startswith("--urgency="):
            return arg.split("=", 1)[1]
    return "normal"


# ── 0. Static guard: checks /run/nyxus-kernel-repair, never /boot/nyxus-kernel-busy ──
src = SELFCHECK.read_text(encoding="utf-8")
ok("/run/nyxus-kernel-repair" in src, "default repair marker is /run/nyxus-kernel-repair")
ok("nyxus-kernel-busy" not in src, "never checks /boot/nyxus-kernel-busy/*")

# ── 1. Marker absent: existing good/bad behavior 100% unchanged ──────────────────────
with tempfile.TemporaryDirectory() as td:
    tmp = pathlib.Path(td)
    mark = tmp / "nyxus-kernel-repair"  # absent
    env, state_dir, log_file, rb_log = make_env(tmp, repair_mark=mark)

    write_verdict(state_dir, is_ok=True)
    r = subprocess.run([str(SELFCHECK), "--notify"], env=env, capture_output=True, text=True, timeout=10)
    ok(r.returncode == 0 and read_calls(log_file) == [], "marker absent + ok last.json: exits 0, no toast")

    write_verdict(state_dir, is_ok=False, boot_critical=False, when="2026-12-27T11:00:00+00:00", fails=1)
    r = subprocess.run([str(SELFCHECK), "--notify"], env=env, capture_output=True, text=True, timeout=10)
    calls = read_calls(log_file)
    ok(
        r.returncode == 0
        and len(calls) == 1
        and urgency_of(calls[0]) == "critical"
        and has_rollback_action(calls[0])
        and "An update did not pass its self-check" in calls[0],
        f"marker absent + bad non-critical last.json: shows critical warning with rollback button ({calls})",
    )

    # Second run with same non-critical verdict stays suppressed by selfcheck-notified
    r2 = subprocess.run([str(SELFCHECK), "--notify"], env=env, capture_output=True, text=True, timeout=10)
    ok(r2.returncode == 0 and len(read_calls(log_file)) == 1, "marker absent + repeated non-critical verdict: suppressed once-per-verdict")

    # Boot-critical verdict + rollback click runs rollback command as before
    log_file.unlink()
    env_rb, _, _, _ = make_env(tmp, repair_mark=mark, rollback_action="rollback")
    write_verdict(state_dir, is_ok=False, boot_critical=True, when="2026-12-27T11:05:00+00:00", fails=2)
    r3 = subprocess.run([str(SELFCHECK), "--notify"], env=env_rb, capture_output=True, text=True, timeout=10)
    calls3 = read_calls(log_file)
    ok(
        r3.returncode == 0
        and len(calls3) == 2
        and "The last update may stop this machine booting" in calls3[0]
        and has_rollback_action(calls3[0])
        and "Update rolled back" in calls3[1]
        and rb_log.exists()
        and "--yes" in rb_log.read_text(encoding="utf-8"),
        f"marker absent + boot-critical + rollback click: unchanged warning and rollback ({calls3})",
    )

# ── 2. Marker present + stale bad last.json -> marker removed + good last.json ───────
with tempfile.TemporaryDirectory() as td:
    tmp = pathlib.Path(td)
    mark = tmp / "nyxus-kernel-repair"
    mark.mkdir()  # RuntimeDirectory= creates a directory
    env, state_dir, log_file, rb_log = make_env(tmp, repair_mark=mark, max_wait="10")
    write_verdict(state_dir, is_ok=False, boot_critical=True, when="2026-12-27T12:00:00+00:00", fails=2)

    proc = subprocess.Popen([str(SELFCHECK), "--notify"], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        calls = wait_for_calls(log_file, 1, timeout=5.0)
        ok(len(calls) == 1, f"marker present: sends immediate calm notice ({len(calls)} call(s))")
        if calls:
            c0 = calls[0]
            ok(
                "Your last update was cut off" in c0
                and "Nyxus is repairing it. You can keep working. Please leave the computer on until it is done." in c0
                and urgency_of(c0) != "critical"
                and not has_rollback_action(c0),
                f"calm repair notice has exact title/body, non-critical urgency, and NO rollback button ({c0})",
            )
        time.sleep(0.15)
        ok(proc.poll() is None and len(read_calls(log_file)) == 1, "waits silently while repair marker still exists")

        # Repair finishes: writes good last.json, then systemd removes RuntimeDirectory
        write_verdict(state_dir, is_ok=True, boot_critical=False, when="2026-12-27T12:02:00+00:00", fails=0)
        mark.rmdir()

        out, err = proc.communicate(timeout=5.0)
        calls = read_calls(log_file)
        ok(
            proc.returncode == 0
            and len(calls) == 2
            and "The repair is done." in calls[1]
            and urgency_of(calls[1]) != "critical"
            and not has_rollback_action(calls[1])
            and not rb_log.exists(),
            f"marker removed + ok last.json: notifies 'The repair is done.' with no rollback button ({calls}, rc={proc.returncode}, err={err})",
        )
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()

# ── 3. Marker present with NO initial last.json -> marker removed + good last.json ───
with tempfile.TemporaryDirectory() as td:
    tmp = pathlib.Path(td)
    mark = tmp / "nyxus-kernel-repair"
    mark.mkdir()
    env, state_dir, log_file, _ = make_env(tmp, repair_mark=mark, max_wait="10")
    # Note: last.json does NOT exist at startup!

    proc = subprocess.Popen([str(SELFCHECK), "--notify"], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        calls = wait_for_calls(log_file, 1, timeout=5.0)
        ok(len(calls) == 1 and "Your last update was cut off" in calls[0], "marker present before last.json exists: still shows calm repair notice")
        write_verdict(state_dir, is_ok=True, when="2026-12-27T12:10:00+00:00", fails=0)
        mark.rmdir()
        proc.communicate(timeout=5.0)
        calls = read_calls(log_file)
        ok(
            proc.returncode == 0 and len(calls) == 2 and "The repair is done." in calls[1] and not has_rollback_action(calls[1]),
            f"marker present with no initial last.json -> ok after repair: shows done notice ({calls})",
        )
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()

# ── 4. Marker present -> removed with BAD last.json: falls through to rollback warning ─
with tempfile.TemporaryDirectory() as td:
    tmp = pathlib.Path(td)
    mark = tmp / "nyxus-kernel-repair"
    mark.mkdir()
    env, state_dir, log_file, _ = make_env(tmp, repair_mark=mark, max_wait="10")
    write_verdict(state_dir, is_ok=False, boot_critical=True, when="2026-12-27T13:00:00+00:00", fails=2)

    proc = subprocess.Popen([str(SELFCHECK), "--notify"], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        calls = wait_for_calls(log_file, 1, timeout=5.0)
        ok(
            len(calls) == 1 and "Your last update was cut off" in calls[0] and not has_rollback_action(calls[0]),
            f"marker present (will fail): first shows calm notice with no rollback ({calls})",
        )
        # Repair finishes, but verdict is still bad
        write_verdict(state_dir, is_ok=False, boot_critical=True, when="2026-12-27T13:02:00+00:00", fails=1)
        mark.rmdir()

        proc.communicate(timeout=5.0)
        calls = read_calls(log_file)
        ok(
            proc.returncode == 0
            and len(calls) == 2
            and "The last update may stop this machine booting" in calls[1]
            and urgency_of(calls[1]) == "critical"
            and has_rollback_action(calls[1]),
            f"marker removed + still bad last.json: falls through to warning + rollback button ({calls})",
        )
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()

# ── 5. Timeout guard when marker stays stuck ─────────────────────────────────────────
with tempfile.TemporaryDirectory() as td:
    tmp = pathlib.Path(td)
    mark = tmp / "nyxus-kernel-repair"
    mark.mkdir()
    env, state_dir, log_file, rb_log = make_env(tmp, repair_mark=mark, max_wait="0.25")
    write_verdict(state_dir, is_ok=False, boot_critical=True, when="2026-12-27T14:00:00+00:00", fails=3)

    t0 = time.monotonic()
    r = subprocess.run([str(SELFCHECK), "--notify"], env=env, capture_output=True, text=True, timeout=5.0)
    elapsed = time.monotonic() - t0
    calls = read_calls(log_file)
    ok(
        r.returncode == 0
        and 0.15 <= elapsed < 3.0
        and len(calls) == 1
        and "Your last update was cut off" in calls[0]
        and not has_rollback_action(calls[0])
        and not rb_log.exists(),
        f"stuck marker timeout guard: exits 0 in {elapsed:.2f}s without hanging or showing stale rollback/done ({calls})",
    )

print("\ntest_t0312_selfcheck_repair: %s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
