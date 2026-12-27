#!/usr/bin/env python3
"""nyxus-resume-check (S04-09 / resume-selfcheck): fake sleeps against a fake /sys + /proc and stub programs.

Sealed: the helper runs with NYXUS_RESUME_BIN = a stub directory ONLY (it never searches /usr/bin in that
mode), NYXUS_RESUME_ROOT = a fake root, NYXUS_RESUME_STATE = a temp state dir. Nothing real is read for the
checks and nothing real is ever switched or suspended.
"""
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "..", "bin", "nyxus-resume-check")
PY = sys.executable

STUB = r'''#!{py}
import json, os, sys, time
fx = json.load(open(os.environ["NYXUS_RESUME_FIXTURE"]))
name = os.path.basename(sys.argv[0]); a = sys.argv[1:]
# every call leaves its name: a test can then wait for the tool's first reading instead of guessing a time
with open(os.environ["NYXUS_RESUME_FIXTURE"] + ".calls", "a") as _calls: _calls.write(name + "\n")
if name == "bluetoothctl":
    if fx.get("bt_fail"): sys.exit(1)
    print("Controller FIXTURE-ADAPTER (public)\n\tPowered: %s" % ("yes" if fx.get("bt_powered") else "no"))
elif name == "pactl":
    if a[:1] == ["get-default-sink"]: print(fx.get("sink", ""))
    else:
        for i, s in enumerate(fx.get("sinks", [])): print("%d\t%s\tmodule\tformat\tRUNNING" % (i, s))
elif name == "hyprctl":
    if a[:1] == ["locked"]:
        if "hypr_locked" not in fx: sys.exit(1)
        print(fx["hypr_locked"])
    elif fx.get("hypr_fail"): sys.exit(1)
    else: print(json.dumps(fx.get("monitors", [])))
elif name == "qs":
    print(fx.get("lock", "open"))
elif name == "gdbus":
    root = os.environ.get("NYXUS_RESUME_FIXTURE") + ".root"
    print("/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)", flush=True)
    time.sleep(1.0)
    # the "sleep": clocks jump, kernel counts a success
    open(os.path.join(root, "clocks.json"), "w").write(json.dumps({{"real": 1800000000 + 600, "boot": 5000 + 600, "mono": 4000 + 2}}))
    open(os.path.join(root, "sys/power/suspend_stats/success"), "w").write("1\n")
    print("/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)", flush=True)
    time.sleep(120)
else:
    # stand-ins for privileged / radio tools: refuse loudly so a test that reaches one fails
    print("STUB REFUSED %s %s" % (name, a), file=sys.stderr); sys.exit(97)
'''
# A fake logind for the lock-before-sleep tests: says "going to sleep", raises the lock after `lock_after`
# seconds, then sleeps as soon as nothing holds it (the `held` file) or at `cap` seconds.
WATCH_GDBUS = r'''#!{py}
import json, os, time
held, fx, root, cap, lock_after = {held!r}, {fx!r}, {root!r}, {cap!r}, {lock_after!r}
def put(path, text):
    with open(path + ".n", "w") as f: f.write(text)
    os.replace(path + ".n", path)
for _ in range(20):
    if os.path.exists(held): break
    time.sleep(0.05)
t0 = time.monotonic(); up = False
print("/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)", flush=True)
time.sleep(0.2)
while time.monotonic() - t0 < cap:
    t = time.monotonic() - t0
    if lock_after is not None and not up and t > lock_after:
        d = json.load(open(fx)); d["hypr_locked"] = "true"; put(fx, json.dumps(d)); up = True
    put(root + "/clocks.json", json.dumps({{"real": 1800000000 + t, "boot": 5000 + t, "mono": 4000 + t}}))
    if not os.path.exists(held): break
    time.sleep(0.02)
put({slept!r}, str(time.monotonic() - t0))
put(root + "/clocks.json", json.dumps({{"real": 1800000600, "boot": 5600, "mono": 4020}}))
put(os.path.join(root, "sys/power/suspend_stats/success"), "1")
put(os.path.join(root, "sys/power/suspend_stats/last_hw_sleep"), str(575 * 10**6))
print("/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)", flush=True)
time.sleep(120)
'''
INHIBIT = r'''#!{py}
import os, signal, sys, time
assert "--what=sleep" in sys.argv and "--mode=delay" in sys.argv, sys.argv
def end(*a):
    try: os.unlink({held!r})
    except FileNotFoundError: pass
    os._exit(0)
signal.signal(signal.SIGTERM, end)
open({held!r}, "w").write("x")
while True: time.sleep(1)
'''
REFUSE = ["sudo", "pkexec", "run0", "doas", "paccache", "pacman", "systemctl", "flatpak", "paru", "yay",
          "grub-mkconfig", "firewall-cmd", "rfkill", "nmcli", "busctl", "loginctl"]


def w(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


class Rig:
    """A fake machine: Wi-Fi up, Bluetooth on, one sink, one lit internal screen, shell pid 4242, on battery."""

    def __init__(self, tmp):
        self.tmp = tmp
        self.root = os.path.join(tmp, "root")
        self.bin = os.path.join(tmp, "bin")
        self.state = os.path.join(tmp, "state")
        self.fx_path = os.path.join(tmp, "fx.json")
        os.symlink(self.root, self.fx_path + ".root")
        os.makedirs(self.bin)
        for name in ["bluetoothctl", "pactl", "hyprctl", "qs", "gdbus"] + REFUSE:
            path = os.path.join(self.bin, name)
            w(path, STUB.format(py=PY))
            os.chmod(path, 0o755)
        self.fx = {"bt_powered": True, "sink": "alsa_output.speakers", "sinks": ["alsa_output.speakers"],
                   "monitors": [{"name": "eDP-1", "disabled": False, "dpmsStatus": True}], "lock": "locked"}
        r = self.root
        w(r + "/proc/sys/kernel/random/boot_id", "boot-a\n")
        w(r + "/proc/4242/comm", "qs\n")
        w(r + "/proc/1/comm", "systemd\n")
        w(r + "/sys/class/net/wlan0/operstate", "up\n")
        os.makedirs(r + "/sys/class/net/wlan0/wireless")
        w(r + "/sys/class/net/lo/operstate", "unknown\n")
        os.makedirs(r + "/sys/class/bluetooth/hci0")
        w(r + "/sys/class/rfkill/rfkill0/type", "bluetooth\n")
        w(r + "/sys/class/rfkill/rfkill0/soft", "0\n")
        w(r + "/sys/class/rfkill/rfkill0/hard", "0\n")
        w(r + "/sys/class/drm/card1-eDP-1/status", "connected\n")
        w(r + "/sys/class/drm/card0-HDMI-A-1/status", "disconnected\n")
        w(r + "/sys/class/drm/card1-Writeback-1/status", "unknown\n")
        b = r + "/sys/class/power_supply/BAT0/"
        w(b + "capacity", "80\n"); w(b + "charge_now", "4000000\n"); w(b + "charge_full", "5000000\n")
        w(b + "status", "Discharging\n")
        w(r + "/sys/class/power_supply/AC/type", "Mains\n")
        w(r + "/sys/class/power_supply/AC/online", "0\n")
        s = r + "/sys/power/suspend_stats/"
        for k, v in {"success": "0", "fail": "0", "last_hw_sleep": "0", "last_failed_step": "",
                     "last_failed_dev": ""}.items():
            w(s + k, v + "\n")
        w(r + "/sys/power/mem_sleep", "[s2idle]\n")
        w(r + "/sys/class/wakeup/wakeup0/name", "PNP0C0D:00\n")
        w(r + "/sys/class/wakeup/wakeup0/wakeup_count", "3\n")
        w(r + "/sys/class/wakeup/wakeup1/name", "0000:05:00.3\n")
        w(r + "/sys/class/wakeup/wakeup1/wakeup_count", "7\n")
        w(r + "/sys/class/backlight/amdgpu_bl1/brightness", "180\n")
        self.clock(1800000000, 5000, 4000)
        self.save()

    def clock(self, real, boot, mono):
        w(self.root + "/clocks.json", json.dumps({"real": real, "boot": boot, "mono": mono}))

    def save(self):
        w(self.fx_path, json.dumps(self.fx))

    def set(self, rel, value):
        w(self.root + rel, str(value) + "\n")

    def env(self, settle="0"):
        return {"NYXUS_RESUME_ROOT": self.root, "NYXUS_RESUME_BIN": self.bin, "NYXUS_RESUME_STATE": self.state,
                "NYXUS_RESUME_SETTLE": settle, "NYXUS_RESUME_FIXTURE": self.fx_path,
                "PATH": self.bin, "HOME": self.tmp}

    def run(self, *args, settle="0", check=True):
        r = subprocess.run([PY, "-I", TOOL, *args], capture_output=True, text=True, env=self.env(settle),
                           timeout=60)
        if check and r.returncode != 0:
            raise AssertionError("exit %d: %s %s" % (r.returncode, r.stdout, r.stderr))
        self.assert_no_refused(r.stderr)
        return r

    @staticmethod
    def assert_no_refused(err):
        assert "STUB REFUSED" not in err, err

    def sleep_hour(self, drop_charge=25000, hw_us=3500 * 10**6):
        """One hour asleep: clocks jump, kernel success +1, deep-state time, battery drops, lid woke it."""
        self.clock(1800000000 + 3600, 5000 + 3600, 4000 + 5)
        self.set("/sys/power/suspend_stats/success", 1)
        self.set("/sys/power/suspend_stats/last_hw_sleep", hw_us)
        self.set("/sys/class/power_supply/BAT0/charge_now", 4000000 - drop_charge)
        self.set("/sys/class/power_supply/BAT0/capacity", 79)
        self.set("/sys/class/wakeup/wakeup0/wakeup_count", 4)

    def last(self):
        with open(os.path.join(self.state, "resume-last.json")) as f:
            return json.load(f)

    def lines(self):
        try:
            with open(os.path.join(self.state, "resume.jsonl")) as f:
                return [l for l in f.read().splitlines() if l.strip()]
        except FileNotFoundError:
            return []


class ResumeCheck(unittest.TestCase):
    def setUp(self):
        self._td = tempfile.TemporaryDirectory(prefix="resume-check-")
        self.rig = Rig(self._td.name)

    def tearDown(self):
        self._td.cleanup()

    def cycle(self, after=None, **kw):
        self.rig.run("--pre")
        self.rig.sleep_hour(**kw)
        if after:
            after(self.rig)
            self.rig.save()
        self.rig.run("--post")
        return self.rig.last()

    # ── the good case ──────────────────────────────────────────────────────────────────────────────────────
    def test_good_sleep(self):
        rec = self.cycle()
        self.assertTrue(rec["ok"], rec["problems"])
        self.assertEqual(rec["kind"], "sleep")
        self.assertAlmostEqual(rec["asleep_s"], 3595, delta=1)
        self.assertEqual(rec["woke_epoch"], 1800003600)
        self.assertEqual(rec["battery"]["drop_pct"], 0.5)
        self.assertAlmostEqual(rec["battery"]["per_hour"], 0.5, delta=0.02)
        self.assertGreater(rec["deep_sleep"]["share"], 0.95)
        self.assertEqual(rec["woken_by"], ["PNP0C0D:00"])
        self.assertTrue(rec["lock"]["locked"])
        self.assertEqual(rec["recent"], {"count": 1, "ok": 1})
        self.assertEqual(oct(os.stat(os.path.join(self.rig.state, "resume.jsonl")).st_mode & 0o777), "0o600")
        self.assertFalse(os.path.exists(os.path.join(self.rig.state, "resume-pre.json")))
        out = self.rig.run("--last").stdout
        self.assertIn("OK", out)
        self.assertIn("deep sleep 97 %", out)

    # ── each piece missing after wake ──────────────────────────────────────────────────────────────────────
    def expect_problem(self, after, needle, **kw):
        rec = self.cycle(after, **kw)
        self.assertFalse(rec["ok"])
        self.assertTrue(any(needle in p for p in rec["problems"]), rec["problems"])
        return rec

    def test_wifi_missing(self):
        rec = self.expect_problem(lambda r: r.set("/sys/class/net/wlan0/operstate", "down"), "Wi-Fi")
        self.assertEqual(rec["wifi"], {"before": True, "after": False})

    def test_bt_missing(self):
        self.expect_problem(lambda r: r.fx.update(bt_powered=False), "Bluetooth")

    def test_bt_tool_fails_radio_blocked(self):
        def f(r):
            r.fx.update(bt_fail=True)
            r.set("/sys/class/rfkill/rfkill0/soft", 1)
        self.expect_problem(f, "Bluetooth")

    def test_audio_missing(self):
        self.expect_problem(lambda r: r.fx.update(sink="auto_null", sinks=["auto_null"]), "sound")

    def test_screen_dark(self):
        def f(r):
            r.set("/sys/class/drm/card0-HDMI-A-1/status", "connected")
        self.expect_problem(f, "screen stayed dark")

    def test_lid_closed_panel_dark_is_fine(self):
        def f(r):
            w(r.root + "/proc/acpi/button/lid/LID0/state", "state:      closed\n")
            r.set("/sys/class/drm/card0-HDMI-A-1/status", "connected")
            r.fx.update(monitors=[{"name": "HDMI-A-1", "disabled": False, "dpmsStatus": True}])
        rec = self.cycle(f)
        self.assertTrue(rec["ok"], rec["problems"])
        self.assertEqual(rec["screens"], {"connected": 1, "lit": 1})

    def test_shell_restarted(self):
        def f(r):
            os.rename(r.root + "/proc/4242", r.root + "/proc/5151")
        rec = self.expect_problem(f, "shell restarted")
        self.assertTrue(rec["shell_restarted"])

    def test_woke_unlocked(self):
        self.expect_problem(lambda r: r.fx.update(lock="open"), "without the lock screen")

    def test_lock_unknown_is_note_not_problem(self):
        rec = self.cycle(lambda r: r.fx.update(lock=""))
        self.assertTrue(rec["ok"])
        self.assertTrue(any("lock screen" in n for n in rec["notes"]))

    def test_hyprlock_counts_as_locked(self):
        def f(r):
            r.fx.update(lock="open")
            w(r.root + "/proc/777/comm", "hyprlock\n")
        rec = self.cycle(f)
        self.assertEqual((rec["lock"]["locked"], rec["lock"]["by"]), (True, "hyprlock"))

    def test_hf1_bad_lock_answers_are_unknown(self):
        for word in ("Target not found.", "Function not found.", "No running instances found"):
            rec = self.cycle(lambda r, wd=word: r.fx.update(lock=wd))
            self.assertIsNone(rec["lock"]["locked"], word)
            self.assertTrue(any("lock screen" in n for n in rec["notes"]), word)

    def test_hf1_hyprctl_locked_answers_first(self):
        rec = self.cycle(lambda r: r.fx.update(lock="open", hypr_locked="true"))
        self.assertIs(rec["lock"]["locked"], True)
        rec = self.cycle(lambda r: r.fx.update(lock="locked", hypr_locked="false"))
        self.assertIs(rec["lock"]["locked"], False)

    def test_hf3_state_dir_cannot_be_made(self):
        blocker = os.path.join(self.rig.tmp, "blocker")
        w(blocker, "x")
        env = self.rig.env()
        env["NYXUS_RESUME_STATE"] = os.path.join(blocker, "sub")      # a file where a folder must go
        env["XDG_RUNTIME_DIR"] = os.path.join(self.rig.tmp, "run")
        os.makedirs(env["XDG_RUNTIME_DIR"])
        r = subprocess.run([PY, "-I", TOOL, "--last"], capture_output=True, text=True, env=env, timeout=30)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertNotIn("Traceback", r.stderr)
        proc = subprocess.Popen([PY, "-I", TOOL, "--watch"], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        try:
            time.sleep(2.0)
            self.assertIsNone(proc.poll(), "the watcher must keep running")
            self.assertTrue(os.path.exists(os.path.join(env["XDG_RUNTIME_DIR"], "nyxus-resume-check.lock")))
        finally:
            proc.send_signal(signal.SIGTERM)
            proc.communicate(timeout=10)

    def test_hf4_modes_are_tightened(self):
        os.makedirs(self.rig.state, mode=0o755)
        os.chmod(self.rig.state, 0o755)
        w(os.path.join(self.rig.state, "resume.jsonl"), "")
        os.chmod(os.path.join(self.rig.state, "resume.jsonl"), 0o644)
        self.cycle()
        self.assertEqual(os.stat(os.path.join(self.rig.state, "resume.jsonl")).st_mode & 0o777, 0o600)
        self.assertEqual(os.stat(self.rig.state).st_mode & 0o777, 0o700)

    def test_hf5_other_qs_and_zombies_are_ignored(self):
        def f(r):
            w(r.root + "/proc/100/comm", "qs\n")                       # lower pid, a one-shot ipc call ...
            w(r.root + "/proc/100/cmdline", "qs\0-p\0x.qml\0ipc\0call\0lock\0state\0")
            w(r.root + "/proc/101/comm", "qs\n")                       # ... and a zombie
            w(r.root + "/proc/101/stat", "101 (qs) Z 1 1 1 0\n")
        f(self.rig)
        self.rig.run("--pre")
        with open(os.path.join(self.rig.state, "resume-pre.json")) as fh:
            self.assertEqual(json.load(fh)["shell_pid"], 4242)       # not 100 (ipc call) and not 101 (zombie)
        self.rig.sleep_hour()
        shutil.rmtree(self.rig.root + "/proc/100")                    # the stranger ends during sleep
        self.rig.run("--post")
        self.assertFalse(self.rig.last()["shell_restarted"])

    def test_hf5_old_shell_gone_is_restart(self):
        def f(r):
            os.rename(r.root + "/proc/4242", r.root + "/proc/5151")
            w(r.root + "/proc/50/comm", "qs\n")
        self.expect_problem(f, "shell restarted")

    def test_hf6_screens_unchecked_is_a_note(self):
        rec = self.cycle(lambda r: r.fx.update(hypr_fail=True))
        self.assertTrue(any("Could not check the screens" in n for n in rec["notes"]), rec["notes"])

    def test_battery_drain(self):
        self.expect_problem(None, "Battery drained", drop_charge=150000)   # 3 %/h

    def test_shallow_sleep(self):
        self.expect_problem(None, "deep sleep", hw_us=600 * 10**6)

    def test_kernel_failure(self):
        def f(r):
            r.set("/sys/power/suspend_stats/success", 0)
            r.set("/sys/power/suspend_stats/fail", 1)
            r.set("/sys/power/suspend_stats/last_failed_step", "suspend")
            r.set("/sys/power/suspend_stats/last_failed_dev", "0000:01:00.0")
        rec = self.expect_problem(f, "Sleep failed at suspend (0000:01:00.0)")
        self.assertEqual(rec["kind"], "failed")

    def test_aborted(self):
        self.rig.run("--pre")
        self.rig.run("--post")
        rec = self.rig.last()
        self.assertEqual(rec["kind"], "aborted")
        self.assertFalse(rec["ok"])

    def test_wifi_was_off_before_is_fine(self):
        self.rig.set("/sys/class/net/wlan0/operstate", "down")
        rec = self.cycle()
        self.assertTrue(rec["ok"], rec["problems"])

    def test_no_battery_no_crash(self):
        os.rename(self.rig.root + "/sys/class/power_supply/BAT0", self.rig.root + "/sys/class/power_supply/x")
        rec = self.cycle()
        self.assertIsNone(rec["battery"])

    def test_missing_tools_degrade(self):
        for n in ("bluetoothctl", "pactl", "hyprctl", "qs"):
            os.rename(os.path.join(self.rig.bin, n), os.path.join(self.rig.bin, n + ".off"))
        rec = self.cycle()
        self.assertTrue(rec["ok"], rec["problems"])          # nothing known = nothing claimed broken
        self.assertIsNone(rec["lock"]["locked"])

    # ── restarts, kills, torn files ────────────────────────────────────────────────────────────────────────
    def test_lost_sleep_new_boot(self):
        self.rig.run("--pre")
        self.rig.set("/proc/sys/kernel/random/boot_id", "boot-b")
        self.rig.run("--catch-up")
        rec = self.rig.last()
        self.assertEqual(rec["kind"], "lost")
        self.assertTrue(any("restarted instead of waking" in p for p in rec["problems"]))

    def test_kill9_during_post_then_catch_up(self):
        self.rig.run("--pre")
        self.rig.sleep_hour()
        self.rig.set("/sys/class/net/wlan0/operstate", "down")   # makes --post wait (settle 30 s)
        proc = subprocess.Popen([PY, "-I", TOOL, "--post"], env=self.rig.env(settle="30"),
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        time.sleep(1.5)
        proc.send_signal(signal.SIGKILL)
        proc.communicate()
        self.assertEqual(self.rig.lines(), [])                      # nothing half-written
        self.assertTrue(os.path.exists(os.path.join(self.rig.state, "resume-pre.json")))
        self.rig.set("/sys/class/net/wlan0/operstate", "up")
        self.rig.run("--catch-up")
        rec = self.rig.last()
        self.assertTrue(rec["ok"], rec["problems"])
        self.assertTrue(any("Recorded late" in n for n in rec["notes"]))
        self.assertEqual(len(self.rig.lines()), 1)

    def test_catch_up_does_not_duplicate(self):
        self.cycle()
        used = os.path.join(self.rig.state, "resume-pre.json.used")
        os.rename(used, os.path.join(self.rig.state, "resume-pre.json"))   # as if killed before retiring
        self.rig.run("--catch-up")
        self.assertEqual(len(self.rig.lines()), 1)

    def test_catch_up_before_sleep_keeps_pre(self):
        self.rig.run("--pre")
        out = self.rig.run("--catch-up").stdout
        self.assertIn("nothing to finish", out)
        self.assertTrue(os.path.exists(os.path.join(self.rig.state, "resume-pre.json")))

    def test_torn_line_is_skipped(self):
        self.cycle()
        with open(os.path.join(self.rig.state, "resume.jsonl"), "a") as f:
            f.write('{"v":1,"kind":"sle')                          # killed mid-write
        out = self.rig.run("--last", "--json").stdout
        self.assertEqual(json.loads(out)["kind"], "sleep")

    def test_unwritable_state_does_not_crash_watch(self):
        self.rig.run("--pre")
        self.rig.sleep_hour()
        os.chmod(self.rig.state, 0o500)                             # catch-up cannot write its record
        try:
            env = self.rig.env(settle="0")
            proc = subprocess.Popen([PY, "-I", TOOL, "--watch"], env=env,
                                    stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            time.sleep(2.0)
            self.assertIsNone(proc.poll())                          # still watching
            proc.send_signal(signal.SIGTERM)
            out, err = proc.communicate(timeout=10)
            self.assertIn(b"catch-up failed", err)
        finally:
            os.chmod(self.rig.state, 0o700)

    def test_post_without_pre(self):
        r = self.rig.run("--post", check=False)
        self.assertEqual(r.returncode, 1)

    def test_recent_count(self):
        self.cycle()
        self.rig.run("--pre")
        self.rig.clock(1800000000 + 8000, 5000 + 8000, 4000 + 10)
        self.rig.set("/sys/power/suspend_stats/success", 2)
        self.rig.fx.update(lock="open"); self.rig.save()
        self.rig.run("--post")
        self.assertEqual(self.rig.last()["recent"], {"count": 2, "ok": 1})

    # ── the service path ───────────────────────────────────────────────────────────────────────────────────
    def test_watch_with_signals(self):
        proc = subprocess.Popen([PY, "-I", TOOL, "--watch"], env=self.rig.env(settle="0"),
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        try:
            # wait for BOTH halves of the record: the tool appends resume.jsonl first and writes resume-last.json
            # after it (fsync + a re-read), so under load the line can be there before the file (PRP-0062)
            last = os.path.join(self.rig.state, "resume-last.json")
            deadline = time.time() + 20
            while time.time() < deadline and not (self.rig.lines() and os.path.exists(last)):
                time.sleep(0.3)
            self.assertEqual(len(self.rig.lines()), 1)
            rec = self.rig.last()
            self.assertEqual(rec["kind"], "sleep")
            self.assertAlmostEqual(rec["asleep_s"], 598, delta=1)
            # a second watcher refuses (one per account)
            r = self.rig.run("--watch")
            self.assertIn("already watching", r.stderr)
        finally:
            proc.send_signal(signal.SIGKILL)                        # kill -9: the gdbus child must still end
            proc.communicate()
        deadline = time.time() + 5
        while time.time() < deadline and self.stub_children():
            time.sleep(0.2)
        self.assertEqual(self.stub_children(), [])

    def stub_children(self):
        """Processes running one of THIS test's stub programs (its own temp dir), if any are left."""
        out = []
        for d in os.listdir("/proc"):
            if d.isdigit():
                try:
                    with open("/proc/%s/cmdline" % d, "rb") as f:
                        if self.rig.bin.encode() in f.read():
                            out.append(int(d))
                except OSError:
                    pass
        return out

    def test_watch_without_gdbus_polls(self):
        os.rename(os.path.join(self.rig.bin, "gdbus"), os.path.join(self.rig.bin, "gdbus.off"))
        env = self.rig.env(settle="0")
        env["NYXUS_RESUME_TICK"] = "0.3"
        proc = subprocess.Popen([PY, "-I", TOOL, "--watch"], env=env,
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        try:
            # F-D5-05 / PRP-0081 (T-0050): wait for the watcher's FIRST reading, not for a fixed 1.5 s. Under load
            # the interpreter had not started reading yet when the clock jumped, so the watcher never saw a gap
            # and the test ended with 0 lines. A reading takes the clocks first and asks its programs afterwards
            # (snapshot() in the tool), and nothing asks a program before the poll loop's first reading: the
            # first name in the stand-ins' call record therefore means "the clocks have been read".
            calls = self.rig.fx_path + ".calls"
            deadline = time.time() + 60
            while time.time() < deadline and not (os.path.exists(calls) and os.path.getsize(calls) > 0):
                self.assertIsNone(proc.poll(), "the watcher ended before its first reading")
                time.sleep(0.05)
            self.assertTrue(os.path.exists(calls) and os.path.getsize(calls) > 0, "no first reading within 60 s")
            # poll mode never writes a before-half to disk (a restart must not mistake it for a lost sleep)
            self.assertFalse(os.path.exists(os.path.join(self.rig.state, "resume-pre.json")))
            self.rig.sleep_hour()
            deadline = time.time() + 15
            while time.time() < deadline and not self.rig.lines():
                time.sleep(0.2)
            self.assertEqual(len(self.rig.lines()), 1)
            self.assertAlmostEqual(self.rig.last()["asleep_s"], 3595, delta=1)
        finally:
            proc.send_signal(signal.SIGTERM)
            proc.communicate(timeout=10)
        self.assertEqual(proc.returncode, 0)                       # SIGTERM = clean stop
        # restart after a normal reboot: no false "lost" record
        self.rig.set("/proc/sys/kernel/random/boot_id", "boot-b")
        self.rig.run("--catch-up")
        self.assertEqual(len(self.rig.lines()), 1)

    def test_sealed_never_uses_system(self):
        os.rename(os.path.join(self.rig.bin, "pactl"), os.path.join(self.rig.bin, "pactl.off"))
        self.rig.run("--pre")
        with open(os.path.join(self.rig.state, "resume-pre.json")) as f:
            pre = json.load(f)
        self.assertFalse(pre["audio"]["known"])
        self.assertIn("pactl not found", pre["audio"]["why"])

    # ── HF7: a broken before-half ─────────────────────────────────────────────────────────────────────────
    def test_hf7_incomplete_pre_is_ignored(self):
        path = os.path.join(self.rig.state, "resume-pre.json")
        self.rig.run("--pre")
        with open(path) as f:
            good = json.load(f)
        for key in ("real", "boot", "mono", "wifi", "bt", "audio", "battery", "kernel", "wake"):
            for wrong in ("gone", None, [], "text", True):
                bad = dict(good)
                if wrong == "gone":
                    del bad[key]
                else:
                    bad[key] = wrong
                w(path, json.dumps(bad))
                r = self.rig.run("--catch-up")
                self.assertNotIn("Traceback", r.stderr, (key, wrong))
                self.assertIn("incomplete", r.stderr, (key, wrong))
                self.assertFalse(os.path.exists(path), "moved aside, not read again")
                self.assertTrue(os.path.exists(path + ".used"))
                w(path, json.dumps(bad))
                self.assertEqual(self.rig.run("--post", check=False).returncode, 1)
        self.assertEqual(self.rig.lines(), [])

    # ── was the lock up BEFORE the computer slept ─────────────────────────────────────────────────────────
    def watch_sleep(self, lock_after=None, cap=1.2, inhibit=True, hold="6", answer=True):
        """A fake logind: PrepareForSleep(true), then the computer sleeps when nothing holds it, or at `cap`."""
        held = os.path.join(self.rig.tmp, "held")
        slept = os.path.join(self.rig.tmp, "slept")
        gd = os.path.join(self.rig.bin, "gdbus")
        w(gd, WATCH_GDBUS.format(py=PY, held=held, fx=self.rig.fx_path, root=self.rig.root, cap=cap,
                                 lock_after=lock_after, slept=slept))
        os.chmod(gd, 0o755)
        if inhibit:
            inh = os.path.join(self.rig.bin, "systemd-inhibit")
            w(inh, INHIBIT.format(py=PY, held=held))
            os.chmod(inh, 0o755)
        if answer:
            self.rig.fx["hypr_locked"] = "false"
            self.rig.save()
        env = dict(self.rig.env(), NYXUS_RESUME_HOLD=hold)
        proc = subprocess.Popen([PY, "-I", TOOL, "--watch"], env=env, stderr=subprocess.PIPE, text=True)
        try:
            for _ in range(150):
                if self.rig.lines():
                    break
                time.sleep(0.1)
            self.assertTrue(self.rig.lines(), "no record")
            with open(slept) as f:
                self.slept_after = float(f.read())
            time.sleep(0.5)
            self.held_again = os.path.exists(held)
        finally:
            proc.terminate()
            err = proc.communicate(timeout=10)[1]
        self.rig.assert_no_refused(err)
        self.assertNotIn("Traceback", err)
        time.sleep(0.2)
        self.assertFalse(os.path.exists(held), "the hold outlived the checker")
        return self.rig.last()

    def test_lock_before_sleep_seen(self):
        rec = self.watch_sleep(lock_after=0.6, cap=8)
        self.assertTrue(rec["ok"], rec["problems"])
        self.assertIs(rec["lock"]["before_sleep"], True)
        self.assertGreater(self.slept_after, 0.55)          # it held sleep until the lock was up ...
        self.assertLess(self.slept_after, 3.0)              # ... and let go at once after that
        self.assertTrue(self.held_again, "the hold is taken again for the next sleep")

    def test_lock_never_up_before_sleep_is_a_problem(self):
        rec = self.watch_sleep(lock_after=None, cap=3.5)
        self.assertIs(rec["lock"]["before_sleep"], False)
        self.assertTrue(any("still not up" in p for p in rec["problems"]), rec["problems"])

    def test_hold_is_limited(self):
        rec = self.watch_sleep(lock_after=None, cap=20, hold="2.5")
        self.assertLess(self.slept_after, 5.0)
        self.assertFalse(rec["ok"])

    def test_no_hold_too_quick_to_tell_is_not_a_false_alarm(self):
        rec = self.watch_sleep(lock_after=None, cap=20, inhibit=False, hold="0")
        self.assertFalse(any("still not up" in p for p in rec["problems"]), rec["problems"])

    def test_lock_unknown_does_not_hold_sleep(self):
        self.rig.fx["lock"] = "Target not found."
        self.rig.save()
        rec = self.watch_sleep(lock_after=None, cap=20, answer=False)
        self.assertLess(self.slept_after, 3.0)
        self.assertIsNone(rec["lock"]["before_sleep"])

    # ── the overnight drain test ──────────────────────────────────────────────────────────────────────────
    def night(self, hours=8.0, pct_h=0.6, awake_h=0.05):
        self.assertEqual(self.rig.run("--drain-start").returncode, 0)
        self.rig.clock(1800000000 + hours * 3600, 5000 + hours * 3600, 4000 + awake_h * 3600)
        self.rig.set("/sys/class/power_supply/BAT0/charge_now", 4000000 - int(5000000 * pct_h * hours / 100))
        self.rig.set("/sys/class/power_supply/BAT0/capacity", 80 - round(pct_h * hours))

    def report(self):
        r = self.rig.run("--drain-report", "--json", check=False)
        return r.returncode, json.loads(r.stdout)

    def test_drain_pass_and_over(self):
        self.night(pct_h=0.6)
        rc, r = self.report()
        self.assertEqual((rc, r["verdict"]), (0, "pass"))
        self.assertAlmostEqual(r["per_hour"], 0.6, delta=0.01)
        self.assertAlmostEqual(r["asleep_hours"], 7.95, delta=0.01)
        self.assertIn("PASS", self.rig.run("--drain-report").stdout)
        self.rig.set("/sys/class/power_supply/BAT0/charge_now", 4000000 - int(5000000 * 1.4 * 8 / 100))
        rc, r = self.report()
        self.assertEqual((rc, r["verdict"]), (1, "over"))
        self.assertAlmostEqual(r["per_hour"], 1.4, delta=0.01)
        self.assertIn("OVER THE TARGET", self.rig.run("--drain-report", check=False).stdout)

    def test_drain_exactly_on_target_passes(self):
        self.night(pct_h=1.0)
        self.assertEqual(self.report()[0], 0)

    def test_drain_start_refuses_on_the_charger(self):
        self.rig.set("/sys/class/power_supply/AC/online", 1)
        self.assertEqual(self.rig.run("--drain-start", check=False).returncode, 3)
        self.assertFalse(os.path.exists(os.path.join(self.rig.state, "drain-start.json")))
        self.assertEqual(self.report()[0], 3)                     # and a report without a start says so

    def check_no_verdict(self, needle):
        rc, r = self.report()
        self.assertEqual((rc, r["verdict"]), (3, "none"))
        self.assertTrue(any(needle in x for x in r["why"]), r["why"])
        self.assertIn("NO RESULT", self.rig.run("--drain-report", check=False).stdout)

    def test_drain_too_short(self):
        self.night(hours=1.0, awake_h=0.0)
        self.check_no_verdict("at least 4 h")

    def test_drain_awake_for_part_of_it(self):
        self.night(awake_h=2.0)
        self.check_no_verdict("awake for")

    def test_drain_read_on_the_charger(self):
        self.night()
        self.rig.set("/sys/class/power_supply/AC/online", 1)
        self.check_no_verdict("plugged in now")

    def test_drain_charged_in_between(self):
        self.night()
        self.rig.set("/sys/class/power_supply/BAT0/charge_now", 4500000)
        self.check_no_verdict("went up")

    def test_drain_restarted(self):
        self.night()
        self.rig.set("/proc/sys/kernel/random/boot_id", "boot-b")
        self.rig.clock(1800000000 + 8 * 3600, 60, 60)
        self.check_no_verdict("restarted")

    def test_drain_battery_gone_or_start_torn(self):
        self.night()
        os.rename(self.rig.root + "/sys/class/power_supply/BAT0", self.rig.tmp + "/BAT0.gone")
        self.check_no_verdict("No battery")
        w(os.path.join(self.rig.state, "drain-start.json"), '{"v":1')
        self.check_no_verdict("No start was noted")

    def test_baseline_merge(self):
        sys.path.insert(0, os.path.dirname(TOOL))
        import importlib.machinery, importlib.util
        loader = importlib.machinery.SourceFileLoader("nrc", TOOL)
        spec = importlib.util.spec_from_loader("nrc", loader)
        m = importlib.util.module_from_spec(spec)
        loader.exec_module(m)
        base = {"mono": 100.0, "wifi": {"up": True}, "bt": {"present": True, "powered": True},
                "audio": {"real": True, "sink": "s"}}
        snap = {"mono": 150.0, "wifi": {"up": False}, "bt": {"present": True, "powered": True},
                "audio": {"real": True}}
        self.assertTrue(m.merge_baseline(dict(snap), base)["wifi"]["up"])
        snap["mono"] = 1000.0                                        # baseline too old: not used
        self.assertFalse(m.merge_baseline(dict(snap), base)["wifi"]["up"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
