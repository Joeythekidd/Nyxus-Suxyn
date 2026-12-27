#!/usr/bin/env python3
"""W3-13 (T-0106): one polkit action per hardware verb, and no general root tool in Hardware.

Run:  python3 tests/test_wave6c_hwcaps.py

Nothing here needs root, pkexec, D-Bus or a password. The root helper is imported and its ROOT constant is pointed at
a fake /sys in a scratch folder; `kill` is tried on this test's own children. pkexec is a stand-in that logs its
arguments. The owner script runs with --root on a scratch folder only.
"""
import contextlib
import hashlib
import importlib.machinery
import importlib.util
import io
import json
import os
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True      # importing the helper must not leave a __pycache__ in libexec
REPO = Path(__file__).resolve().parent.parent
HELPER = REPO / "libexec/nyxus-hwcaps-root"
POLICY = REPO / "polkit/actions/com.nyxus.hwcaps.policy"
HWIO = REPO / "quickshell/hardware-io.py"
USER = REPO / "bin/nyxus-hwcaps"
STAGE = REPO / "scripts/stage-wave6c-hwcaps.sh"
PROFILE = REPO / "iso-builder/profile/airootfs"
HELPER_PATH = "/usr/local/libexec/nyxus-hwcaps-root"
EXEC = "org.freedesktop.policykit.exec."
FREE = {"backlight", "kbd-led", "platform-profile", "fan"}
ASKS = {"governor", "epp", "battery-end", "fn-lock", "boost", "kill", "set"}
CPU = "sys/devices/system/cpu/"


def load(name, path):
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    mod = importlib.util.module_from_spec(importlib.util.spec_from_loader(name, loader))
    loader.exec_module(mod)
    return mod


def actions(path):
    """[{id, any, inactive, active, path, argv1}] of one policy file."""
    out = []
    for a in ET.parse(path).getroot().iter("action"):
        notes = {n.get("key"): (n.text or "").strip() for n in a.findall("annotate")}
        out.append({"id": a.get("id"), "any": a.findtext("defaults/allow_any"),
                    "inactive": a.findtext("defaults/allow_inactive"), "active": a.findtext("defaults/allow_active"),
                    "path": notes.get(EXEC + "path"), "argv1": notes.get(EXEC + "argv1")})
    return out


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


class Scratch(unittest.TestCase):
    def setUp(self):
        self.t = Path(tempfile.mkdtemp(prefix="w6c-hwcaps-")).resolve()
        self.addCleanup(shutil.rmtree, self.t)

    def node(self, rel, text):
        p = self.t / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text)
        return p


class Policy(unittest.TestCase):
    def test_every_policy_file_is_well_formed(self):
        files = sorted((REPO / "polkit").rglob("*.policy"))
        self.assertIn(POLICY, files)
        for f in files:
            with self.subTest(f=f.name):
                self.assertEqual(ET.parse(f).getroot().tag, "policyconfig")
                self.assertTrue(actions(f))

    def test_only_the_four_verbs_are_password_free(self):
        rows = actions(POLICY)
        self.assertEqual({r["argv1"] for r in rows if r["active"] == "yes"}, FREE)
        self.assertEqual({r["argv1"] for r in rows if r["active"] == "auth_admin"}, ASKS)
        self.assertEqual(len(rows), len(FREE | ASKS))       # nothing else, no doubles
        for r in rows:                                      # a remote or background session is always asked
            self.assertEqual((r["any"], r["inactive"]), ("auth_admin", "auth_admin"), r["id"])

    def test_every_action_is_tied_to_one_verb_of_the_helper(self):
        # one without argv1 matches every verb, so it could be picked instead of the verb's own action
        for r in actions(POLICY):
            self.assertEqual(r["path"], HELPER_PATH, r["id"])
            self.assertTrue(r["argv1"], r["id"])
            self.assertEqual(r["id"], "com.nyxus.hwcaps." + ("helper" if r["argv1"] == "set" else r["argv1"]))

    def test_no_other_policy_names_the_helper(self):
        for f in (REPO / "polkit").rglob("*.policy"):
            if f != POLICY:
                self.assertNotIn(HELPER_PATH, {r["path"] for r in actions(f)}, f.name)

    def test_actions_and_helper_verbs_are_the_same_list(self):
        self.assertEqual(set(load("w6c_verbs", HELPER).VERBS) | {"set"}, {r["argv1"] for r in actions(POLICY)})

    def test_iso_mirror_copies_match_when_there_are_any(self):
        for mirror, src in ((PROFILE / "usr/share/polkit-1/actions" / POLICY.name, POLICY),
                            (PROFILE / "usr/libexec/nyxus-hwcaps-root", HELPER),
                            (PROFILE / "usr/local/libexec/nyxus-hwcaps-root", HELPER)):
            if mirror.exists():
                self.assertEqual(mirror.read_bytes(), src.read_bytes(), str(mirror))


class Helper(Scratch):
    def setUp(self):
        super().setUp()
        self.h = load("w6c_helper", HELPER)
        self.h.ROOT = str(self.t)
        self.addCleanup(os.umask, os.umask(0o022))
        self.gov = [self.node(CPU + "cpu%d/cpufreq/scaling_governor" % n, "powersave") for n in (0, 1)]
        self.epp = self.node(CPU + "cpu0/cpufreq/energy_performance_preference", "power")
        self.node(CPU + "cpu0/cpufreq/scaling_available_governors", "performance powersave\n")
        self.node(CPU + "cpu0/cpufreq/energy_performance_available_preferences", "power performance\n")
        self.node("sys/firmware/acpi/platform_profile_choices", "quiet balanced\n")
        self.prof = self.node("sys/firmware/acpi/platform_profile", "quiet")
        self.node("sys/class/backlight/x/max_brightness", "200")
        self.light = self.node("sys/class/backlight/x/brightness", "7")
        self.node("sys/class/leds/x::kbd_backlight/max_brightness", "3")
        self.kbd = self.node("sys/class/leds/x::kbd_backlight/brightness", "0")
        self.bat = self.node("sys/class/power_supply/BAT0/charge_control_end_threshold", "100")
        self.pwm_en = self.node("sys/class/hwmon/hwmon0/pwm1_enable", "2")
        self.pwm = self.node("sys/class/hwmon/hwmon0/pwm1", "0")
        self.boost = self.node(CPU + "cpufreq/boost", "1")

    def call(self, *argv):
        err = io.StringIO()
        with mock.patch.object(sys, "argv", ["nyxus-hwcaps-root", *argv]), contextlib.redirect_stderr(err):
            try:
                rc = self.h.main()
            except SystemExit as e:
                rc = e.code
        return rc, err.getvalue()

    def tree(self):
        return {str(p): p.read_bytes() for p in self.t.rglob("*") if p.is_file()}

    def test_root_is_fixed_and_no_environment(self):
        src = HELPER.read_text()
        self.assertTrue(src.startswith("#!/usr/bin/python3 -I\n"))
        self.assertIn('\nROOT = ""\n', src)
        for bad in ("os.environ", "getenv", "sys.path", "subprocess", "os.system", "os.exec", "eval("):
            self.assertNotIn(bad, src)

    def test_each_verb_writes_its_own_node(self):
        for verb, value, node, want in (("backlight", "50", self.light, "100"), ("kbd-led", "100", self.kbd, "3"),
                                        ("platform-profile", "balanced", self.prof, "balanced"),
                                        ("governor", "performance", self.gov[1], "performance"),
                                        ("epp", "performance", self.epp, "performance"),
                                        ("battery-end", "80", self.bat, "80"), ("boost", "0", self.boost, "0"),
                                        ("fan", "max", self.pwm, "255")):
            with self.subTest(verb=verb):
                before = self.tree()
                self.assertEqual(self.call(verb, value), (0, ""))
                self.assertEqual(node.read_text(), want)
                changed = {k for k, v in self.tree().items() if before.get(k) != v}
                also = {"governor": {str(g) for g in self.gov},
                        "fan": {str(self.pwm_en), str(self.t / "run/nyxus/fan-steps.json")}}.get(verb, set())
                self.assertEqual(changed, {str(node)} | also)

    def test_boost_is_inverted_on_intel_pstate_and_that_node_wins(self):
        turbo = self.node(CPU + "intel_pstate/no_turbo", "0")
        self.assertEqual(self.call("boost", "0")[0], 0)
        self.assertEqual((turbo.read_text(), self.boost.read_text()), ("1", "1"))
        self.assertEqual(self.call("boost", "1")[0], 0)
        self.assertEqual(turbo.read_text(), "0")

    def test_boost_absent(self):
        self.boost.unlink()
        self.assertEqual(self.call("boost", "1")[0], 1)
        self.assertFalse(self.boost.exists())               # never created

    def test_hostile_values_are_refused_and_nothing_changes(self):
        common = ["", " ", "../../etc/passwd", "/etc/passwd", "1;id", "$(id)", "`id`", "1\n", "1\n2", "1\0", "-1", "+1",
                  "0x10", "\uff15\uff10", "\u0665\u0660", "x" * 65, "1 2", "--help", "\udcff", "1\x1b[0m", "nan", "1e1"]
        before = self.tree()
        for verb in self.h.VERBS:
            for v in common + {"battery-end": ["19", "101", "050"], "fan": ["0", "127", "off", "50"],
                               "boost": ["2", "on", "01"], "governor": ["performance powersave", "userspace"],
                               "platform-profile": ["performance", "quiet balanced"]}.get(verb, []):
                with self.subTest(verb=verb, v=v):
                    self.assertEqual(self.call(verb, v)[0], 2)
        self.assertEqual(self.tree(), before)

    def test_bad_argument_shapes(self):
        before = self.tree()
        for argv in ([], ["backlight"], ["backlight", "50", "x"], ["nonsense", "1"], ["BACKLIGHT", "50"],
                     ["../backlight", "50"], ["set"], ["set", "backlight"], ["set", "set", "1"], ["get", "backlight", "5"],
                     ["set", "backlight", "50", "x"], ["backlight", "governor", "performance"], ["tee", "/etc/passwd"]):
            with self.subTest(argv=argv):
                self.assertEqual(self.call(*argv)[0], 2)
        self.assertEqual(self.tree(), before)

    def test_old_spelling_covers_the_old_verbs_only(self):
        self.assertEqual(self.call("set", "governor", "performance")[0], 0)
        self.assertEqual(self.gov[0].read_text(), "performance")
        for verb, value in (("boost", "0"), ("kill", "2:1")):
            self.assertEqual(self.call("set", verb, value)[0], 2)
        self.assertEqual(self.boost.read_text(), "1")

    def test_a_node_that_leads_out_of_sys_is_refused(self):
        victim = self.node("etc/victim", "keep")
        for verb, value, node in (("backlight", "50", self.light), ("boost", "0", self.boost),
                                  ("platform-profile", "balanced", self.prof), ("battery-end", "80", self.bat)):
            node.unlink()
            node.symlink_to(victim)
            with self.subTest(verb=verb):
                self.assertEqual(self.call(verb, value)[0], 2)
                self.assertEqual(victim.read_text(), "keep")

    def test_fan_cache_never_follows_what_a_user_planted(self):
        victim = self.node("etc/victim", "keep")
        cache = self.t / "run/nyxus/fan-steps.json"
        cache.parent.mkdir(parents=True)
        for plant in (cache, Path(str(cache) + ".new")):    # a link in a folder others can write
            cache.parent.chmod(0o777)
            plant.symlink_to(victim)
            self.assertEqual(self.call("fan", "low")[0], 0)
            self.assertEqual((victim.read_text(), self.pwm.read_text()), ("keep", "128"))
            cache.parent.chmod(0o755)                       # and in one they can not
            self.assertEqual(self.call("fan", "low")[0], 0)
            self.assertEqual(victim.read_text(), "keep")
            plant.unlink()
        cache.parent.rmdir()
        cache.parent.symlink_to(victim.parent)              # the folder itself is a link
        self.assertEqual(self.call("fan", "low")[0], 0)
        self.assertEqual(sorted(p.name for p in victim.parent.iterdir()), ["victim"])

    def test_callers_umask_does_not_open_the_fan_cache(self):
        os.umask(0)
        self.assertEqual(self.call("fan", "low")[0], 0)
        cache = self.t / "run/nyxus/fan-steps.json"
        self.assertEqual(stat.S_IMODE(cache.parent.stat().st_mode), 0o755)
        self.assertEqual(stat.S_IMODE(cache.stat().st_mode), 0o644)
        self.assertTrue(json.loads(cache.read_text()))

    # ---- kill, on this test's own children ----
    def child(self):
        p = subprocess.Popen(["sleep", "60"])
        self.addCleanup(p.wait)
        self.addCleanup(p.kill)
        return p, self.h.proc_stat(p.pid)[1]

    def test_kill_ends_the_chosen_process(self):
        p, start = self.child()
        self.assertEqual(self.call("kill", "%d:%d" % (p.pid, start)), (0, ""))
        self.assertEqual(p.wait(10), -signal.SIGTERM)

    def test_kill_leaves_a_reused_pid_alone(self):
        p, start = self.child()
        rc, err = self.call("kill", "%d:%d" % (p.pid, start + 1))
        self.assertEqual((rc, "not the one that was chosen" in err), (1, True))
        self.assertIsNone(p.poll())

    def test_kill_refuses_init_itself_and_its_caller(self):
        with mock.patch.object(self.h.signal, "pidfd_send_signal") as send:
            for pid in (1, os.getpid(), os.getppid()):
                self.assertEqual(self.call("kill", "%d:%d" % (pid, self.h.proc_stat(pid)[1]))[0], 2)
            send.assert_not_called()

    def test_kill_refuses_a_kernel_thread(self):
        p, start = self.child()
        with mock.patch.object(self.h, "proc_stat", return_value=(self.h.PF_KTHREAD, start)):
            self.assertEqual(self.call("kill", "%d:%d" % (p.pid, start))[0], 2)
        self.assertIsNone(p.poll())

    def test_kill_value_shapes(self):
        p, start = self.child()
        with mock.patch.object(self.h.signal, "pidfd_send_signal") as send:
            for v in (str(p.pid), "%d:" % p.pid, ":%d" % start, "-%d:%d" % (p.pid, start), "0:%d" % start, "0%d:%d" % (p.pid, start),
                      "%d:%d:9" % (p.pid, start), "%d:-1" % p.pid, "%d %d" % (p.pid, start), "-1:0", "%d:%d," % (p.pid, start)):
                with self.subTest(v=v):
                    self.assertEqual(self.call("kill", v)[0], 2)
            self.assertEqual(self.call("kill", "9999999999:1")[0], 1)       # no such process
            send.assert_not_called()


class Callers(Scratch):
    def setUp(self):
        super().setUp()
        with mock.patch.dict(os.environ, {"HOME": str(self.t), "XDG_RUNTIME_DIR": str(self.t)}):
            self.m = load("w6c_hwio", HWIO)
        self.log = self.t / "pkexec.log"
        self.stub(0)
        self.m.PKEXEC = str(self.t / "pkexec")
        self.m._admin_helper_ok = lambda: True

    def stub(self, rc, err=""):
        p = self.t / "pkexec"
        p.write_text("#!/bin/sh\necho \"$@\" >> '%s'\nprintf '%%s' '%s' >&2\nexit %d\n" % (self.log, err, rc))
        p.chmod(0o755)

    def calls(self):
        return self.log.read_text().splitlines() if self.log.exists() else []

    def test_no_general_root_tool_in_hardware_io(self):
        src = HWIO.read_text()
        self.assertIsNone(re.search(r"pkexec[\"',\s]+(/usr)?(/s?bin/)?(tee|kill)\b", src))
        self.assertNotRegex(src, r"[\"'](/usr/bin/|/bin/)?tee[\"']")
        self.assertNotRegex(src, r"[\"'](/usr/bin/|/bin/)?kill[\"']\s*,\s*[\"']-")
        # the only thing pkexec is ever given is the helper
        self.assertEqual(re.findall(r"\[PKEXEC,\s*(\w+)", src), ["ADMIN_HELPER"])
        self.assertEqual(src.count("/usr/bin/pkexec"), 1)
        self.assertIn('ADMIN_HELPER = "%s"' % HELPER_PATH, src)

    def test_boost_and_profile_go_through_their_verbs(self):
        with mock.patch.object(Path, "write_text", side_effect=PermissionError):
            for path, on in ((self.m._BOOST_INVERTED, True), (self.m._BOOST_DIRECT, False)):
                with mock.patch.object(self.m, "_boost_iface", return_value=(path, path == self.m._BOOST_INVERTED)):
                    self.assertEqual(self.m._boost_write(on), (True, ""))
            self.assertEqual(self.m._write_priv(Path("/sys/firmware/acpi/platform_profile"), "quiet",
                                                "platform-profile", "quiet"), (True, ""))
        # the verb takes on/off, never the kernel's own (inverted) number
        self.assertEqual(self.calls(), [HELPER_PATH + " boost 1", HELPER_PATH + " boost 0",
                                        HELPER_PATH + " platform-profile quiet"])

    def test_write_outside_sys_is_refused(self):
        f = self.t / "file"
        self.assertFalse(self.m._write_priv(f, "x", "boost", "1")[0])
        self.assertFalse(f.exists())
        self.assertEqual(self.calls(), [])

    def test_kill_of_another_users_process_pins_the_start_time(self):
        p = subprocess.Popen(["sleep", "60"])
        self.addCleanup(p.wait)
        self.addCleanup(p.kill)
        with mock.patch.object(self.m.os, "kill", side_effect=PermissionError):
            r = self.m._kill(p.pid)
            self.assertEqual((r["ok"], r.get("elevated")), (True, True))
            with mock.patch.object(self.m, "_start_time", return_value=""):
                self.assertFalse(self.m._kill(p.pid)["ok"])
        start = load("w6c_h2", HELPER).proc_stat(p.pid)[1]
        self.assertEqual(self.calls(), ["%s kill %d:%d" % (HELPER_PATH, p.pid, start)])
        self.assertIsNone(p.poll())

    def test_own_process_needs_no_root(self):
        p = subprocess.Popen(["sleep", "60"])
        self.addCleanup(p.wait)
        self.addCleanup(p.kill)
        self.assertTrue(self.m._kill(p.pid)["ok"])
        self.assertEqual(p.wait(10), -signal.SIGTERM)
        self.assertEqual(self.calls(), [])

    def test_failures_are_reported(self):
        for rc, err, want in ((126, "", "not authorised"), (127, "Error executing command as another user: Not authorized", "not authorised"),
                              (2, "nyxus-hwcaps: usage: nyxus-hwcaps-root set <target> <value>", "too old"),
                              (1, "nyxus-hwcaps: no CPU boost control on this kernel", "no CPU boost control")):
            self.stub(rc, err)
            ok, msg = self.m._root_verb("boost", "1")
            self.assertEqual((ok, want in msg), (False, True), msg)
        self.m._admin_helper_ok = lambda: False
        n = len(self.calls())
        self.assertIn("not installed", self.m._root_verb("boost", "1")[1])
        self.assertEqual(len(self.calls()), n)              # nothing was run

    def test_nyxus_hwcaps_puts_the_verb_first(self):
        src = USER.read_text()
        self.assertIn("subprocess.call([PKEXEC, ADMIN_HELPER, target, str(value)])", src)
        self.assertNotIn('ADMIN_HELPER, "set"', src)


class Stage(Scratch):
    """The owner script, on scratch roots only."""
    def setUp(self):
        super().setUp()
        self.items = [m.split("|") for m in re.findall(r'^  "([^"]+\|[^"]+)"$', STAGE.read_text(), re.M)]
        self.root = self.t / "root"
        # a copy of the build whose "previous version" pins are three made-up files, so no git history is needed
        self.src = self.t / "src"
        text = STAGE.read_text()
        for src, dst, mode, _new, old in self.items:
            p = self.root / dst[1:]
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text("previous " + src)
            p.chmod(int(mode, 8))
            text = text.replace(old, sha(p))
            (self.src / src).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(REPO / src, self.src / src)
        self.script = self.src / "scripts/stage.sh"
        self.script.parent.mkdir()
        self.script.write_text(text)

    def run_stage(self, *args, script=None):
        return subprocess.run(["bash", str(script or self.script), *args, "--root", str(self.root)],
                              capture_output=True, text=True, timeout=60)

    def installed(self):
        return {dst: sha(self.root / dst[1:]) for _s, dst, *_ in self.items}

    def files(self):
        return {str(p): p.read_bytes() for p in self.t.rglob("*") if p.is_file()}

    def test_pins_are_the_files_in_this_build(self):
        self.assertEqual([i[0] for i in self.items],
                         ["libexec/nyxus-hwcaps-root", "polkit/actions/com.nyxus.hwcaps.policy", "bin/nyxus-hwcaps"])
        for src, _dst, _mode, new, _old in self.items:
            self.assertEqual(sha(REPO / src), new, src + ": re-pin scripts/stage-wave6c-hwcaps.sh")
        self.assertTrue(os.access(STAGE, os.X_OK))
        self.assertNotRegex(STAGE.read_text(), r"(?m)^\s*(sudo|pkexec|systemctl)\b")

    def test_dry_run_of_the_real_script(self):
        for src, dst, *_ in self.items:
            shutil.copy(REPO / src, self.root / dst[1:])
        before = self.files()
        r = self.run_stage("--dry-run", script=STAGE)
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        self.assertIn("nothing to do", r.stdout)
        self.assertEqual(self.files(), before)

    def test_dry_run_shows_the_plan_and_changes_nothing(self):
        before = self.files()
        for args in (["--dry-run"], []):
            r = self.run_stage(*args)
            self.assertEqual((r.returncode, r.stderr), (0, ""))
            self.assertEqual(r.stdout.count("would back up and replace"), 3)
            self.assertEqual(self.files(), before)

    def test_apply_then_undo(self):
        old = self.installed()
        r = self.run_stage("--apply")
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        self.assertEqual(self.installed(), {i[1]: i[3] for i in self.items})
        for _s, dst, mode, *_ in self.items:
            self.assertEqual(stat.S_IMODE((self.root / dst[1:]).stat().st_mode), int(mode, 8))
        self.assertIn("nothing to do", self.run_stage("--apply").stdout)
        r = self.run_stage("--undo")
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        self.assertEqual(self.installed(), old)
        self.assertIn("nothing to do", self.run_stage("--undo").stdout)
        self.assertEqual(len(list((self.root / "var/lib/nyxus/owner-steps").glob("*.undone-*/backup"))), 1)
        self.assertEqual(self.run_stage("--apply").returncode, 0)       # and it can be applied again

    def test_unknown_live_file_tampered_source_and_links_are_refused(self):
        helper = self.root / self.items[0][1][1:]
        good = helper.read_text()

        def refused(mode="--apply"):
            before = self.files()
            r = self.run_stage(mode)
            self.assertEqual(r.returncode, 3, r.stdout + r.stderr)
            self.assertEqual(self.files(), before)
        helper.write_text("edited by hand")
        refused()
        refused("--undo")
        helper.unlink()
        refused()
        helper.symlink_to(self.src / "libexec/nyxus-hwcaps-root")
        refused()
        helper.unlink()
        helper.write_text(good)
        with open(self.src / "bin/nyxus-hwcaps", "a") as f:
            f.write("# tampered\n")
        refused()

    @unittest.skipIf(os.geteuid() == 0, "root ignores folder permissions")
    def test_a_failed_step_puts_everything_back(self):
        old = self.installed()
        d = self.root / "usr/local/bin"
        d.chmod(0o555)
        self.addCleanup(d.chmod, 0o755)
        r = self.run_stage("--apply")
        self.assertEqual(r.returncode, 4, r.stdout + r.stderr)
        self.assertEqual(self.installed(), old)

    def test_usage(self):
        for args in (["--apply", "--undo"], ["--nope"], ["--dry-run", "--dry-run"]):
            self.assertEqual(self.run_stage(*args).returncode, 2)
        r = subprocess.run(["bash", str(self.script), "--dry-run", "--root", "/"], capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, 2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
