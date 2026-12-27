"""W2-34 / T-0118: Game Mode saves what it changes and puts exactly that back.

PATH is sealed: hyprctl, powerprofilesctl and qs are stand-ins that keep their state in files, so no
test can reach the real compositor or change the machine's power profile.

Plain unittest: scripts/run-tests.sh runs this file with `python3 -I -B`, and pytest collects it too.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SCRIPT = REPO / "bin/nyxus-gamemode"
RULES = REPO / "hypr/conf.d/nyxus-gamemode.conf"

BLUR = "decoration:blur:enabled"
FROST = "decoration:blur:ignore_opacity"
TOOLS = ("bash", "cat", "date", "dirname", "flock", "grep", "mkdir", "mv", "rm", "sed")

USER_OPTIONS = {
    "animations:enabled": 1,
    BLUR: 0,
    FROST: 1,
    "decoration:shadow:enabled": 1,
    "general:allow_tearing": 0,
    "misc:vrr": 0,
}
GAME_OPTIONS = {
    "animations:enabled": 0,
    BLUR: 0,
    FROST: 1,
    "decoration:shadow:enabled": 0,
    "general:allow_tearing": 1,
    "misc:vrr": 2,
}

FAKE_HYPRCTL = r'''
import json, os, sys
from pathlib import Path
fake = Path(os.environ["FAKE"])
args = sys.argv[1:]
with (fake / "calls").open("a") as log:
    log.write("hyprctl " + " ".join(args) + "\n")
if (fake / "hypr_down").exists():
    print("Couldn't connect to the socket. (4)")
    sys.exit(4)
options = json.loads((fake / "options.json").read_text())
if args[:2] == ["-j", "getoption"]:
    name = args[2]
    if name not in options or name in os.environ.get("FAKE_UNREADABLE", "").split():
        print("no such option")
        sys.exit(0)
    if (fake / "bool_json").exists() and name != "misc:vrr":
        print(json.dumps({"option": name, "bool": bool(options[name]), "set": True}))
    else:
        print(json.dumps({"option": name, "int": options[name], "set": True}))
elif args[:1] == ["--batch"]:
    for command in args[1].split(";"):
        _, name, value = command.split(None, 2)
        if name != "source":
            options[name] = int({"true": 1, "false": 0}.get(value.strip(), value))
        print("ok")
    (fake / "options.json").write_text(json.dumps(options))
'''

FAKE_PPCTL = r'''
import os, sys
from pathlib import Path
fake = Path(os.environ["FAKE"])
with (fake / "calls").open("a") as log:
    log.write("powerprofilesctl " + " ".join(sys.argv[1:]) + "\n")
if (fake / "ppd_down").exists():
    print("Failed to communicate with power-profiles-daemon", file=sys.stderr)
    sys.exit(1)
if sys.argv[1] == "get":
    print((fake / "profile").read_text())
elif sys.argv[1] == "set":
    if (fake / "ppd_refuses").exists():
        print("not allowed", file=sys.stderr)
        sys.exit(1)
    (fake / "profile").write_text(sys.argv[2])
'''

FAKE_QS = r'''
import os, sys
from pathlib import Path
fake = Path(os.environ["FAKE"])
if (fake / "shell_down").exists():
    print("No running instances", file=sys.stderr)
    sys.exit(1)
state = fake / "shell_game"
action = sys.argv[-1]
current = state.read_text() if state.exists() else "off"
if action in ("on", "off"):
    current = action
    state.write_text(current)
print(current)
'''


class Box:
    def __init__(self, root: Path):
        self.fake = root / "fake"
        self.bin = root / "bin"
        self.home = root / "home"
        for d in (self.fake, self.bin, self.home):
            d.mkdir()
        for tool in TOOLS:
            found = shutil.which(tool, path="/usr/bin:/bin")
            if found:
                (self.bin / tool).symlink_to(found)
        for name, body in (("hyprctl", FAKE_HYPRCTL), ("powerprofilesctl", FAKE_PPCTL), ("qs", FAKE_QS)):
            stub = self.bin / name
            stub.write_text(f"#!{sys.executable}\n{body}")
            stub.chmod(0o755)
        self.options(**{})
        self.profile("balanced")
        self.env = {
            "PATH": str(self.bin),
            "HOME": str(self.home),
            "FAKE": str(self.fake),
            "NYXUS_QS": str(self.bin / "qs"),
            "XDG_RUNTIME_DIR": str(root / "run"),
            "XDG_CACHE_HOME": str(root / "cache"),
            "XDG_STATE_HOME": str(root / "state"),
            "XDG_CONFIG_HOME": str(root / "config"),
            "HYPRLAND_INSTANCE_SIGNATURE": "session-one",
        }
        self.save = root / "state/nyxus/gamemode.restore"
        self.log = root / "cache/nyxus/gamemode.log"
        self.conf = root / "config/hypr"

    def options(self, _all=None, **changes):
        path = self.fake / "options.json"
        values = json.loads(path.read_text()) if path.exists() else dict(USER_OPTIONS)
        values.update(_all or {})
        values.update(changes)
        path.write_text(json.dumps(values))

    def read(self):
        return json.loads((self.fake / "options.json").read_text())

    def profile(self, value=None):
        if value is not None:
            (self.fake / "profile").write_text(value)
        return (self.fake / "profile").read_text()

    def flag(self, name, present=True):
        if present:
            (self.fake / name).touch()
        else:
            (self.fake / name).unlink(missing_ok=True)

    def calls(self):
        path = self.fake / "calls"
        return path.read_text() if path.exists() else ""

    def forget_calls(self):
        (self.fake / "calls").unlink(missing_ok=True)

    def run(self, *args, **env):
        result = subprocess.run([str(self.bin / "bash"), str(SCRIPT), *args], env={**self.env, **env},
                                capture_output=True, text=True, timeout=60)
        return result

    def ok(self, *args, **env):
        result = self.run(*args, **env)
        assert result.returncode == 0, result.stderr
        return result


class Case(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)


class BoxCase(Case):
    def setUp(self):
        super().setUp()
        self.box = Box(self.tmp)


class EnterAndExit(BoxCase):
    def test_on_applies_game_values_and_performance(self):
        self.box.ok("on")
        self.assertEqual(self.box.read(), GAME_OPTIONS)
        self.assertEqual(self.box.profile(), "performance")

    def test_off_restores_the_users_vrr_and_profile(self):
        for vrr in (0, 1, 2):
            for profile in ("balanced", "power-saver", "performance"):
                with self.subTest(vrr=vrr, profile=profile):
                    self.box.options(**{"misc:vrr": vrr})
                    self.box.profile(profile)
                    self.box.ok("on")
                    self.assertEqual(self.box.read()["misc:vrr"], 2, "fullscreen-only VRR while the game runs")
                    self.box.ok("off")
                    self.assertEqual(self.box.read(), {**USER_OPTIONS, "misc:vrr": vrr})
                    self.assertEqual(self.box.profile(), profile)
                    self.assertFalse(self.box.save.exists())

    def test_off_restores_what_the_user_had_not_fixed_defaults(self):
        mine = {"animations:enabled": 0, "decoration:shadow:enabled": 0, "general:allow_tearing": 1}
        self.box.options(mine)
        self.box.ok("on")
        self.box.ok("off")
        self.assertEqual(self.box.read(), {**USER_OPTIONS, **mine})

    def test_blur_is_never_switched_on_when_it_was_off(self):
        for action in ("on", "off", "toggle", "toggle"):
            self.box.ok(action)
        self.assertNotRegex(self.box.calls(), r"blur:enabled (1|true)")
        self.assertEqual(self.box.read()[BLUR], 0)

    def test_blur_the_user_had_on_with_frost_comes_back(self):
        self.box.options(**{BLUR: 1, FROST: 0})
        self.box.ok("on")
        self.assertEqual(self.box.read()[BLUR], 0)
        self.box.ok("off")
        self.assertEqual(self.box.read()[BLUR], 1)

    def test_blur_stays_off_if_frost_was_switched_off_during_the_game(self):
        self.box.options(**{BLUR: 1, FROST: 0})
        self.box.ok("on")
        self.box.options(**{FROST: 1})   # Settings: Frost off (HyprApply writes blur off, ignore_opacity on)
        self.box.ok("off")
        self.assertEqual(self.box.read()[BLUR], 0)

    def test_vfr_is_never_touched_and_cpupower_is_gone(self):
        self.box.ok("on")
        self.box.ok("off")
        self.assertNotIn("vfr", self.box.calls())
        code = "\n".join(l for l in SCRIPT.read_text().splitlines() if not l.lstrip().startswith("#"))
        self.assertNotIn("cpupower", code)
        self.assertNotIn("vfr", code)


class RunTwiceAndMidGameChanges(BoxCase):
    def test_on_twice_still_restores_the_original_values(self):
        self.box.options(**{"misc:vrr": 1})
        self.box.ok("on")
        self.box.ok("on")
        self.box.ok("off")
        self.assertEqual(self.box.read(), {**USER_OPTIONS, "misc:vrr": 1})
        self.assertEqual(self.box.profile(), "balanced")

    def test_a_change_made_during_the_game_is_kept(self):
        self.box.options(**{"misc:vrr": 2})
        self.box.ok("on")
        self.box.options(**{"misc:vrr": 1, "animations:enabled": 1})
        self.box.profile("power-saver")
        self.box.ok("off")
        self.assertEqual(self.box.read()["misc:vrr"], 1)
        self.assertEqual(self.box.read()["animations:enabled"], 1)
        self.assertEqual(self.box.profile(), "power-saver")

    def test_on_again_after_a_mid_game_change_saves_the_newer_value(self):
        self.box.ok("on")
        self.box.options(**{"misc:vrr": 1})   # e.g. Settings, after DND off had ended the mode in the shell
        self.box.ok("on")
        self.assertEqual(self.box.read()["misc:vrr"], 2)
        self.box.ok("off")
        self.assertEqual(self.box.read()["misc:vrr"], 1)

    def test_off_with_nothing_saved_changes_nothing(self):
        self.box.profile("performance")
        self.box.ok("off")
        self.assertEqual(self.box.read(), USER_OPTIONS)
        self.assertNotIn("--batch", self.box.calls())
        self.assertNotIn("powerprofilesctl set", self.box.calls())

    def test_a_second_off_changes_nothing(self):
        self.box.ok("on")
        self.box.ok("off")
        self.box.forget_calls()
        self.box.ok("off")
        self.assertNotIn("--batch", self.box.calls())
        self.assertNotIn("powerprofilesctl", self.box.calls())


class RebootMissingToolsFailures(BoxCase):
    def test_after_a_reboot_only_the_power_profile_is_restored(self):
        self.box.options(**{"misc:vrr": 1})
        self.box.ok("on")
        self.box.options(dict(USER_OPTIONS))   # new compositor, started from the config
        self.box.forget_calls()
        self.box.ok("off", HYPRLAND_INSTANCE_SIGNATURE="session-two")
        self.assertNotIn("--batch", self.box.calls())
        self.assertEqual(self.box.read(), USER_OPTIONS)
        self.assertEqual(self.box.profile(), "balanced")

    def test_on_after_a_reboot_keeps_the_real_profile_and_takes_fresh_options(self):
        self.box.options(**{"misc:vrr": 1})
        self.box.ok("on")
        self.box.options(dict(USER_OPTIONS))   # profile is still "performance": the daemon remembers it
        self.box.ok("on", HYPRLAND_INSTANCE_SIGNATURE="session-two")
        self.box.ok("off", HYPRLAND_INSTANCE_SIGNATURE="session-two")
        self.assertEqual(self.box.read(), USER_OPTIONS)
        self.assertEqual(self.box.profile(), "balanced")

    def test_an_option_that_cannot_be_read_is_left_alone(self):
        self.box.ok("on", FAKE_UNREADABLE="misc:vrr")
        self.assertEqual(self.box.read()["misc:vrr"], 0)
        self.assertNotIn("keyword misc:vrr", self.box.calls())
        self.assertEqual(self.box.read()["animations:enabled"], 0)

    def test_bool_answers_from_newer_hyprland_are_understood(self):
        self.box.flag("bool_json")
        self.box.ok("on")
        self.assertEqual(self.box.read(), GAME_OPTIONS)
        self.box.ok("off")
        self.assertEqual(self.box.read(), USER_OPTIONS)

    def test_compositor_unreachable_on_exit_keeps_the_save_for_a_retry(self):
        self.box.ok("on")
        self.box.flag("hypr_down")
        self.box.ok("off")
        self.assertTrue(self.box.save.exists())
        self.assertEqual(self.box.profile(), "balanced")
        self.box.flag("hypr_down", False)
        self.box.ok("off")
        self.assertEqual(self.box.read(), USER_OPTIONS)
        self.assertFalse(self.box.save.exists())

    def test_off_from_outside_the_session_keeps_the_compositor_values(self):
        self.box.ok("on")
        self.box.ok("off", HYPRLAND_INSTANCE_SIGNATURE="")   # a TTY: no compositor to talk to
        self.assertEqual(self.box.profile(), "balanced")
        self.assertTrue(self.box.save.exists())
        self.box.ok("off")
        self.assertEqual(self.box.read(), USER_OPTIONS)
        self.assertFalse(self.box.save.exists())

    def test_refused_profile_restore_keeps_the_save_for_a_retry(self):
        self.box.ok("on")
        self.box.flag("ppd_refuses")
        self.box.ok("off")
        self.assertTrue(self.box.save.exists())
        self.assertEqual(self.box.profile(), "performance")
        self.box.flag("ppd_refuses", False)
        self.box.ok("off")
        self.assertEqual(self.box.profile(), "balanced")
        self.assertFalse(self.box.save.exists())

    def without_power_profiles(self):
        self.box.ok("on")
        self.assertEqual(self.box.read(), GAME_OPTIONS)
        self.box.ok("off")
        self.assertEqual(self.box.read(), USER_OPTIONS)
        self.assertIn("power-profiles-daemon not available", self.box.log.read_text())
        self.assertNotIn("powerprofilesctl set", self.box.calls())

    def test_power_profiles_daemon_not_installed(self):
        (self.box.bin / "powerprofilesctl").unlink()
        self.without_power_profiles()

    def test_power_profiles_daemon_down(self):
        self.box.flag("ppd_down")
        self.without_power_profiles()


class ShellAndCommandLine(BoxCase):
    def status(self):
        return self.box.ok("status").stdout.strip()

    def test_toggle_and_status_follow_the_shell(self):
        self.assertEqual(self.status(), "off")
        self.box.ok("toggle")
        self.assertEqual(self.status(), "on")
        self.box.ok("toggle")
        self.assertEqual(self.status(), "off")

    def test_shell_down_is_said_and_the_tuning_still_round_trips(self):
        self.box.flag("shell_down")
        self.assertIn("not silenced", self.box.ok("on").stderr)
        self.assertEqual(self.status(), "on")
        self.box.ok("toggle")
        self.assertEqual(self.box.read(), USER_OPTIONS)
        self.assertEqual(self.box.profile(), "balanced")

    def test_bad_argument_exits_2(self):
        self.assertEqual(self.box.run("bogus").returncode, 2)

    def installed_rules(self):
        installed = self.box.conf / "conf.d/nyxus-gamemode.conf"
        installed.parent.mkdir(parents=True)
        installed.write_text(RULES.read_text())
        return installed

    def test_rules_are_loaded_when_game_mode_starts(self):
        installed = self.installed_rules()
        self.box.ok("on")
        self.assertIn(f"keyword source {installed}", self.box.calls())

    def test_rules_are_not_loaded_twice_when_hyprland_conf_has_them(self):
        self.installed_rules()
        (self.box.conf / "hyprland.conf").write_text("source = ~/.config/hypr/conf.d/nyxus-gamemode.conf\n")
        self.box.ok("on")
        self.assertNotIn("keyword source", self.box.calls())


# -- window rules ------------------------------------------------------------

def rules():
    found = []
    for line in RULES.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        match = re.fullmatch(r"windowrule = (\S+) (on|off), match:class (\S+?)(?:, match:title (\S+))?", line)
        assert match, f"not a window rule: {line}"
        found.append(match.groups())
    return found


def effects(window_class, title=""):
    return {(effect, value) for effect, value, cls, ttl in rules()
            if re.search(cls, window_class) and (ttl is None or re.search(ttl, title))}


def hyprlang_hyprland():
    """A Hyprland that still reads hyprland.conf (0.53 to 0.56), or None."""
    binary = shutil.which("Hyprland")
    if not binary:
        return None
    version = subprocess.run([binary, "--version"], capture_output=True, text=True, timeout=30).stdout
    return binary if re.search(r"Hyprland 0\.5[3-6]\.", version) else None


class WindowRules(Case):
    def test_games_may_tear(self):
        for window_class in ("steam_app_570", "gamescope", "Game-Win64.exe"):
            with self.subTest(window_class):
                self.assertIn(("immediate", "on"), effects(window_class))

    def test_ordinary_windows_may_not_tear(self):
        for window_class in ("steam", "firefox", "org.quickshell", "com.mitchellh.ghostty"):
            with self.subTest(window_class):
                self.assertNotIn(("immediate", "on"), effects(window_class))

    def test_steam_toasts_take_no_focus_and_are_not_centred(self):
        toast = effects("steam", "notificationtoasts_1_desktop")
        self.assertLessEqual({("no_focus", "on"), ("no_initial_focus", "on"), ("center", "off")}, toast)
        self.assertEqual(effects("steam", "Friends List"), set())

    def test_hyprland_itself_accepts_the_rules(self):
        binary = hyprlang_hyprland()
        if not binary:
            self.skipTest("no Hyprland 0.53-0.56 on PATH")
        (self.tmp / "run").mkdir(mode=0o700)
        conf = self.tmp / "check.conf"
        conf.write_text(f"source = {RULES}\n")
        env = {"PATH": os.environ["PATH"], "HOME": str(self.tmp), "XDG_RUNTIME_DIR": str(self.tmp / "run")}
        result = subprocess.run([binary, "--verify-config", "-c", str(conf)], env=env,
                                capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout[-2000:])
        self.assertIn("config ok", result.stdout)


if __name__ == "__main__":
    unittest.main()
