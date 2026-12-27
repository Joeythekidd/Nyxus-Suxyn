#!/usr/bin/env python3
"""T-0092, audit pack 3 (lock and power): B2, B3, E1, E2, F3, F4. The shipped lines are RUN here, not only looked at.

  B2  no `loginctl lock-session` is left as the way to lock: both keys, the lid and every Lock button run
      `nyxus-lock-guard --now`; the routes that remain are listed below with the reason. Sleep in the menus locks first.
      hypridle is started again when it dies, never twice, without LD_LIBRARY_PATH, and not after the compositor is gone.
  B3  one idle_inhibit rule, for real fullscreen (fullscreen_state_internal 2) and nothing else.
  E1  the beat daemon: off unless somebody chose it, cava only while a player is Playing, no process per frame.
  E2  the idle timers on battery, on mains and when nobody can tell; and Settings > Power (its own reader and writer, run
      in node) can change any timer without turning sleep on battery into sleep on mains.
  F3  Quiet Hours start and end on time: the real Sys.qml in the Qt 6 engine, with a clock the test sets.
  F4  automatic Do Not Disturb for `fullscreen` 0, 1, 2 and 3: the same real Sys.qml.
  Lint: Qt 6 qmllint on every QML file this pack touches.

Sealed: every program a shipped line calls is a stand-in in a scratch folder, and that folder is the whole PATH. Nothing here
can lock, sleep, change a screen or reach the session. F3, F4 and the lint are also run on the OLD lines, which must fail.

    python3 tests/test_audit_pack_lock_power.py            exit 0 = PASS
"""
import json
import os
import pathlib
import re
import shutil
import signal
import subprocess
import tempfile
import time
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
QS = ROOT / "quickshell"
QT6 = pathlib.Path("/usr/lib/qt6/bin")               # /usr/bin/qmllint and qmltestrunner are Qt 5's on Arch
TOUCHED_QML = ["PowerMenu.qml", "FlyCard.qml", "StartCard.qml", "SecurityScreen.qml", "start/StMasthead.qml", "Sys.qml"]
NOW = '["nyxus-lock-guard", "--now"]'

# Every other place that still asks logind to lock, and why it is not this pack's to change.
REMAINING = {
    "bin/nyxus-lock-guard": "the guard itself: --now asks that way first (the chime), and once more when no locker is installed",
    "bin/nyxus-voiced": "the voice command: hands off, the owner decides",
    "bin/nyxus-context-menu.sh": "the last branch, for a system without the guard",
    "rofi/apps-launcher.sh": "the old rofi launcher; no key or button opens it",
    "rofi/power.sh": "the old rofi power menu; no key or button opens it",
    "wlogout/layout": "the stock power menu; Super+Shift+E opens the Nyxus one",
    "libexec/nyxus-parental-helper": "a root helper that locks every session, from outside all of them",
}


def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


def qml_code(text):
    """QML or JS without its comments."""
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", line) for line in text.split("\n"))


def hypr_code(text):
    """A hyprlang file as the parser sees it: a single hash starts a comment anywhere, a doubled one is a hash."""
    out = []
    for line in text.split("\n"):
        line = re.sub(r"(?<!#)#(?!#).*$", "", line.replace("##", "\0")).replace("\0", "#")
        out.append(line.strip())
    return out


def wait_for(cond, secs=8.0):
    end = time.monotonic() + secs
    while time.monotonic() < end:
        if cond():
            return True
        time.sleep(0.02)
    return bool(cond())


class Box:
    """A scratch folder with stand-ins; `run` gives a command nothing but them (and the plain tools named in `tools`)."""

    def __init__(self, tools):
        self.dir = pathlib.Path(tempfile.mkdtemp(prefix="nyx-t0092-"))
        self.bin = self.dir / "bin"
        self.home = self.dir / "home"
        self.runtime = self.dir / "run"
        for d in (self.bin, self.home, self.runtime):
            d.mkdir()
        self.log = self.dir / "log"
        self.log.write_text("")
        for t in tools.split():
            real = next((p for p in ("/usr/bin/" + t, "/bin/" + t) if os.path.exists(p)), None)
            if real is None:
                raise unittest.SkipTest("not installed here: " + t)
            (self.bin / t).symlink_to(real)
        self.env = {"PATH": str(self.bin), "HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.runtime), "W": str(self.dir),
                    "WAYLAND_DISPLAY": "nyx-test-%d" % os.getpid(), "HYPRLAND_INSTANCE_SIGNATURE": "sig_%d" % os.getpid()}

    def stub(self, name, body, shell="/bin/bash"):
        p = self.bin / name
        p.write_text("#!%s\n%s\n" % (shell, body))
        p.chmod(0o755)

    def put(self, name, text=""):
        (self.dir / name).write_text(text)

    def lines(self):
        return self.log.read_text().split("\n")[:-1]

    def sh(self, line, timeout=20, **env):
        return subprocess.run(["/bin/sh", "-c", line], env={**self.env, **env}, capture_output=True, text=True, timeout=timeout)

    def popen(self, argv, **env):
        return subprocess.Popen(argv, env={**self.env, **env}, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)

    def close(self):
        shutil.rmtree(self.dir, ignore_errors=True)      # only what this Box made


# ══ B2 ════════════════════════════════════════════════════════════════════════════════════════════════════════════════
class B2_Lock(unittest.TestCase):
    def test_no_lock_button_only_asks(self):
        """The guard rail: a new `loginctl lock-session` anywhere in the shipped tree fails here."""
        ask = re.compile(r"""loginctl["'\s,]+lock-sessions?\b""")
        found = {}
        for top in "applications bin desktop etc hypr installer iso-builder libexec machines opt packaging polkit quickshell rofi share skel swaync systemd tools wlogout".split():
            for p in sorted((ROOT / top).rglob("*")):
                rel = p.relative_to(ROOT).as_posix()
                if not p.is_file() or p.is_symlink() or "/tests/" in rel or p.stat().st_size > 4_000_000:
                    continue
                raw = p.read_bytes()
                if b"lock-session" not in raw:
                    continue
                text = raw.decode("utf-8", "replace")
                if p.suffix in (".qml", ".js"):
                    lines = qml_code(text).split("\n")
                elif top == "hypr":
                    lines = hypr_code(text)
                else:
                    lines = [l for l in text.split("\n") if not l.lstrip().startswith("#")]
                hits = [l.strip() for l in lines if ask.search(l)]
                if rel == "quickshell/help-io.py":           # the pattern that NAMES a lock key in the shortcut list
                    hits = [h for h in hits if '"Lock the screen"' not in h]
                if hits:
                    found[rel] = hits
        self.assertEqual({k: v for k, v in found.items() if k not in REMAINING}, {}, "lock with `nyxus-lock-guard --now`, not with a bare `loginctl lock-session`")
        for rel in sorted(set(REMAINING) - set(found)):
            print("NOTE %s no longer asks logind to lock: take it off the list in this test" % rel)

    def test_keys_and_lid_run_the_guard(self):
        lines = hypr_code(read("hypr/hyprland.conf"))
        binds = {}
        for line in lines:
            m = re.match(r"(bind\w*)\s*=\s*([^,]*),\s*([^,]+?)\s*,\s*exec\s*,\s*(.*)$", line)
            if m and re.search(r"lock-guard|lock-session|hyprlock", m.group(4)):
                binds[(m.group(1), " ".join(m.group(2).split()), m.group(3))] = m.group(4).strip()
        self.assertEqual(binds, {("bind", "$mod", "L"): "nyxus-lock-guard --now",
                                 ("bind", "$mod CTRL ALT", "L"): "nyxus-lock-guard --now",
                                 ("bindl", "", "switch:on:Lid Switch"): "nyxus-lock-guard --now"})

    def test_every_lock_button_runs_the_guard(self):
        want = {"PowerMenu.qml": 1, "FlyCard.qml": 1, "StartCard.qml": 1, "SecurityScreen.qml": 1, "start/StMasthead.qml": 2}
        for name, n in want.items():
            code = qml_code((QS / name).read_text(encoding="utf-8"))
            self.assertEqual(code.count(NOW), n, name)
            self.assertNotRegex(code, r'"loginctl"|"hyprlock"', name)
        rows = qml_code((QS / "PowerMenu.qml").read_text()) + qml_code((QS / "FlyCard.qml").read_text())
        self.assertEqual(len(re.findall(r'\{ id: "lock",[^}]*cmd: \["nyxus-lock-guard", "--now"\] \}', rows)), 2)

    def test_every_sleep_button_locks_first(self):
        for name in ("PowerMenu.qml", "FlyCard.qml"):
            code = qml_code((QS / name).read_text(encoding="utf-8"))
            self.assertRegex(code, r'\{ id: "sleep",[^}]*cmd: Sys\.sleepCmd \}', name)
        self.assertIn('id === "sleep") { sec.close(); Quickshell.execDetached(Sys.sleepCmd); }', qml_code((QS / "SecurityScreen.qml").read_text()))
        for name in TOUCHED_QML:
            self.assertNotRegex(qml_code((QS / name).read_text(encoding="utf-8")), r'"systemctl",\s*"suspend"', name)


class B2_Sleep(unittest.TestCase):
    """Sys.sleepCmd, the argv Quickshell would start, with a guard that behaves in each of its ways."""

    def setUp(self):
        self.b = Box("sleep timeout touch cat")
        self.addCleanup(self.b.close)
        self.b.stub("hyprctl", '[ "$1" = locked ] || exit 3; [ -e "$W/locked" ] && echo true || echo false')
        self.b.stub("systemctl", 'echo "$* locked=$([ -e "$W/locked" ] && echo yes || echo no)" >> "$W/log"')
        self.b.stub("date", 'exec /usr/bin/date "$@"')
        block = re.search(r"readonly property var sleepCmd: \[(.*?)\]\s*\n", (QS / "Sys.qml").read_text(encoding="utf-8"), re.S)
        self.assertIsNotNone(block, "Sys.sleepCmd is gone")
        parts = [a if a else b for a, b in re.findall(r"\"([^\"\\]*)\"(?=\s*,)|'((?:[^'\\])*)'", block.group(1))]
        self.assertEqual(parts[:2], ["sh", "-c"])
        self.cmd = "".join(parts[2:])

    def go(self, guard):
        self.b.stub("nyxus-lock-guard", 'echo "guard $*" >> "$W/log"\n' + guard)
        t = time.monotonic()
        with open(self.b.dir / "err", "w") as err:            # a file, not a pipe: the guard may live on behind it
            p = subprocess.Popen(["/bin/sh", "-c", self.cmd], env=self.b.env, stdout=err, stderr=err, start_new_session=True)
            rc = p.wait(20)
        took = time.monotonic() - t
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        self.assertEqual((rc, (self.b.dir / "err").read_text()), (0, ""))
        return self.b.lines(), took

    def test_locked_before_it_sleeps(self):
        log, _ = self.go('sleep 0.4; touch "$W/locked"')
        self.assertEqual(log, ["guard --now", "suspend locked=yes"])

    def test_a_locker_that_stays_in_front_does_not_hold_sleep_up(self):
        log, took = self.go('touch "$W/locked"; sleep 5')         # hyprlock: runs until somebody unlocks
        self.assertEqual(log, ["guard --now", "suspend locked=yes"])
        self.assertLess(took, 3)

    def test_an_account_without_a_password_still_sleeps(self):
        log, took = self.go("exit 0")                             # the guard explains and refuses
        self.assertEqual(log, ["guard --now", "suspend locked=no"])
        self.assertLess(took, 3)

    def test_a_guard_that_hangs_cannot_keep_the_machine_awake(self):
        self.b.stub("date", 'n=$(cat "$W/n" 2>/dev/null || echo 0); echo $((n + 1)) > "$W/n"; echo $((1000 + n))')      # a second passes per look
        log, took = self.go("exec sleep 20")
        self.assertEqual(log[-1], "suspend locked=no")
        self.assertLess(took, 8)


class B2_Supervisor(unittest.TestCase):
    """The exec-once line that keeps hypridle running, as hyprlang hands it to the shell."""

    def setUp(self):
        self.b = Box("sh id grep env cat pidwait")
        self.addCleanup(self.b.close)
        lines = [l for l in hypr_code(read("hypr/hyprland.conf")) if re.match(r"exec-once\s*=", l) and "hypridle" in l]
        self.assertEqual(len(lines), 1, "one line starts hypridle")
        self.cmd = lines[0].split("=", 1)[1].strip()
        raw = next(l for l in read("hypr/hyprland.conf").split("\n") if l.startswith("exec-once") and "hypridle" in l)
        self.assertNotIn("#", raw, "hyprlang would cut the line there")
        self.assertEqual(re.findall(r"\$[A-Za-z_]\w*", raw), [], "hyprlang fills in $names itself: write ${name}")
        self.b.put("now", "1000")
        self.b.stub("date", 'cat "$W/now"')
        self.b.stub("sleep", 'echo "pause $1" >> "$W/log"')
        # lives as long as the next number in `runs` says; the compositor goes away when the list is used up
        self.b.stub("hypridle", '''read -r secs < "$W/runs"; echo "hypridle LD=[${LD_LIBRARY_PATH-unset}]" >> "$W/log"
{ read -r _; cat; } < "$W/runs" > "$W/left"; cat "$W/left" > "$W/runs"
echo $(( $(cat "$W/now") + secs )) > "$W/now"''')
        self.b.stub("hyprctl", '[ "$1" = instances ] || exit 3; echo "instance other_1_2:"; read -r l < "$W/runs"; [ -n "$l" ] && echo "instance ${HYPRLAND_INSTANCE_SIGNATURE}:"; exit 0')

    def run_line(self, runs, **env):
        self.b.put("runs", "\n".join(str(r) for r in runs) + "\n")
        r = self.b.sh(self.cmd, **env)
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        return self.b.lines()

    def test_started_again_without_the_library_path_until_the_compositor_goes(self):
        log = self.run_line([4000, 4000, 4000], LD_LIBRARY_PATH="/opt/pin/lib")
        self.assertEqual(log, ["hypridle LD=[unset]", "pause 3"] * 3)

    def test_login_gets_its_hypridle_whatever_the_compositor_answers(self):
        self.b.stub("hyprctl", "exit 1")
        self.assertEqual(self.run_line([4000, 4000]), ["hypridle LD=[unset]", "pause 3"])

    def test_one_that_dies_at_once_is_tried_slower_and_slower(self):
        log = self.run_line([0, 0, 0, 0, 0, 0, 500, 0])
        self.assertEqual([l for l in log if l.startswith("pause")], ["pause " + n for n in "6 12 24 48 60 60 3 6".split()])

    def test_the_one_settings_started_is_waited_for_not_doubled(self):
        self.b.put("runs", "4000\n")
        away = self.b.dir / "settings"
        away.mkdir()
        (away / "hypridle").write_text("#!/bin/bash\nwhile [ ! -e \"$W/end\" ]; do read -rt 0.05 <> <(:); done\n")
        (away / "hypridle").chmod(0o755)
        theirs = self.b.popen([str(away / "hypridle")])
        elsewhere = self.b.popen([str(away / "hypridle")], WAYLAND_DISPLAY="nyx-test-other", W=str(away))     # another session's: must not matter
        self.addCleanup(lambda: [os.killpg(p.pid, signal.SIGKILL) or p.wait() for p in (theirs, elsewhere) if p.poll() is None])
        self.assertTrue(wait_for(lambda: all(pathlib.Path("/proc/%d/comm" % p.pid).read_text() == "hypridle\n" for p in (theirs, elsewhere))))
        sup = self.b.popen(["/bin/sh", "-c", self.cmd])
        self.addCleanup(lambda: sup.poll() is None and (os.killpg(sup.pid, signal.SIGKILL), sup.wait()))
        time.sleep(0.8)
        self.assertEqual(self.b.lines(), [], "a second hypridle was started beside the one that runs")
        self.assertIsNone(sup.poll())
        self.b.put("end")
        theirs.wait(5)
        self.assertEqual(sup.wait(8), 0)
        self.assertEqual(self.b.lines(), ["pause 6", "hypridle LD=[unset]", "pause 3"])
        self.assertIsNone(elsewhere.poll())


# ══ B3 ════════════════════════════════════════════════════════════════════════════════════════════════════════════════
class B3_Inhibit(unittest.TestCase):
    def test_only_real_fullscreen_holds_the_idle_timers(self):
        rules = []
        for p in sorted((ROOT / "hypr").rglob("*.conf")):
            rules += [re.sub(r"\s+", " ", l) for l in hypr_code(p.read_text(encoding="utf-8")) if re.match(r"windowrule\w*\s*=.*idle_?inhibit", l)]
        self.assertEqual(rules, ["windowrule = idle_inhibit fullscreen, match:fullscreen_state_internal 2"])


# ══ E1 ════════════════════════════════════════════════════════════════════════════════════════════════════════════════
class E1_Beat(unittest.TestCase):
    def setUp(self):
        self.b = Box("bash sh env cat rm awk grep pkill jq nohup mkdir sleep tail")
        for n in ("nyxus-beat", "nyxus-beatd"):
            (self.b.bin / n).symlink_to(ROOT / "bin" / n)
        cfg = self.b.home / ".config/nyxus"
        cfg.mkdir(parents=True)
        self.conf = cfg / "cava-beat.conf"
        shutil.copy(ROOT / "skel/nyxus/cava-beat.conf", self.conf)
        self.pidfile = self.b.runtime / "nyxus-beatd.pid"
        self.b.stub("pgrep", "exit 1")            # nyxus-beat sweeps by name: it must never see a real daemon from here
        self.b.stub("notify-send", "exit 0")
        self.b.stub("date", 'echo date >> "$W/forks"; exec /usr/bin/date "$@"')
        self.b.stub("hyprctl", 'case "$1" in getoption) echo \'{"custom":"ff112233 ff445566 270deg"}\' ;; keyword) echo "$3" >> "$W/border" ;; esac')
        self.b.stub("cava", 'echo $$ > "$W/cava.pid"; cp() { cat "$1" > "$W/cava.conf"; }; cp "$2"; i=0\n'
                            'while :; do i=$((i + 1)); if [ $((i % 8)) -eq 0 ]; then echo "90;90;5;5;5;5;5;5;"; else echo "5;5;5;5;5;5;5;5;"; fi || exit 0; sleep 0.03; done')
        self.b.stub("playerctl", 'case " $* " in *" --follow "*) exec tail -n +1 -f "$W/feed" ;; *) cat "$W/players" ;; esac')
        self.b.put("feed")
        self.b.put("border")
        self.players()
        self.addCleanup(self.b.close)
        self.addCleanup(self.stop)

    def stop(self):
        if self.pidfile.exists():
            self.beat("off")

    def players(self, *states):
        self.b.put("players", "".join(s + "\n" for s in states))
        with open(self.b.dir / "feed", "a") as f:
            f.write("\n".join(states) + "\n")

    def beat(self, verb):
        r = subprocess.run([str(self.b.bin / "nyxus-beat"), verb], env=self.b.env, capture_output=True, text=True, timeout=15)
        self.assertEqual((r.returncode, r.stderr), (0, ""), verb)
        return r.stdout.strip()

    @staticmethod
    def alive(path):
        try:
            os.kill(int(path.read_text()), 0)
            return True
        except (OSError, ValueError):
            return False

    def cava(self):
        return self.alive(self.b.dir / "cava.pid")

    def border(self):
        return (self.b.dir / "border").read_text().split("\n")[:-1]

    def test_the_files(self):
        for n in ("nyxus-beat", "nyxus-beatd"):
            r = subprocess.run(["/bin/bash", "-n", str(ROOT / "bin" / n)], capture_output=True, text=True)
            self.assertEqual((r.returncode, r.stderr), (0, ""), n)
            self.assertNotRegex(read("bin/" + n), r"\$\(\s*date\b|`\s*date\b", n)
        self.assertRegex(read("bin/nyxus-beatd"), r"now=\$\(\( \$\{EPOCHREALTIME//\[!0-9\]/\} / 1000 \)\)")
        self.assertIn("sleep_timer = 5", read("bin/nyxus-beatd"))

    def test_the_clock_is_milliseconds_in_every_locale(self):
        line = re.search(r"now=\$\(\(.*\)\)", read("bin/nyxus-beatd")).group(0)
        for stamp in ("1766300000.123456", "1766300000,123456"):
            r = subprocess.run(["/bin/bash", "-c", "unset EPOCHREALTIME; EPOCHREALTIME=%s; %s; echo $now" % (stamp, line)], capture_output=True, text=True)
            self.assertEqual((r.stdout.strip(), r.stderr), ("1766300000123", ""))

    def test_nobody_gets_it_unasked_and_a_choice_is_kept(self):
        self.beat("restore")
        time.sleep(0.3)
        self.assertFalse(self.pidfile.exists(), "a fresh install started the daemon")
        self.assertEqual(self.beat("status"), "off")
        self.beat("on")
        self.assertTrue(wait_for(self.pidfile.exists))
        self.beat("off")
        self.beat("restore")
        time.sleep(0.3)
        self.assertFalse(self.pidfile.exists(), "a remembered `off` was not honoured")
        (self.b.home / ".local/state/nyxus/beat-border").write_text("on\n")
        self.beat("restore")
        self.assertTrue(wait_for(self.pidfile.exists), "a remembered `on` was not honoured")

    def test_cava_runs_only_while_something_plays(self):
        self.beat("on")
        self.assertTrue(wait_for(self.pidfile.exists))
        self.players("Paused")
        time.sleep(0.6)
        self.assertFalse((self.b.dir / "cava.pid").exists(), "cava runs although nothing plays")
        self.assertEqual(self.beat("status"), "on")
        self.players("Paused", "Playing")
        self.assertTrue(wait_for(self.cava), "a player plays and cava does not run")
        self.assertTrue(wait_for(lambda: len(self.border()) >= 3), "no beat reached the border")
        self.assertRegex(self.border()[-1], r"^0xff112233 0xff445566 \d+deg$")
        self.assertRegex((self.b.dir / "cava.conf").read_text(), r"(?m)^\[general\]\nsleep_timer = 5$")
        self.assertNotIn("sleep_timer", self.conf.read_text(), "the person's own config was edited")
        self.players("Paused", "Paused")
        self.assertTrue(wait_for(lambda: not self.cava()), "everything is paused and cava still runs")
        n = len(self.border())
        time.sleep(0.5)
        self.assertEqual(len(self.border()), n)
        self.players("Playing")
        self.assertTrue(wait_for(self.cava), "it did not start again")
        self.assertTrue(wait_for(lambda: len(self.border()) > n + 1))
        self.players()                                                             # the last player is closed while it plays
        self.assertTrue(wait_for(lambda: not self.cava()), "no player is left and cava still runs")
        self.assertEqual(self.beat("off"), "beat: off")
        self.assertEqual(self.border()[-1], "0xff112233 0xff445566 270deg", "`off` came back before the border did")
        self.assertEqual(list(self.b.runtime.iterdir()), [])
        self.assertFalse((self.b.dir / "forks").exists(), "a `date` process was started")

    def test_off_while_it_plays_leaves_nothing_behind(self):
        self.players("Playing")
        self.beat("on")
        self.assertTrue(wait_for(self.cava))
        pid = int(self.pidfile.read_text())
        self.beat("off")
        self.assertFalse(os.path.exists("/proc/%d" % pid), "the daemon outlived `off`")
        self.assertEqual(self.border()[-1], "0xff112233 0xff445566 270deg")
        self.assertTrue(wait_for(lambda: not self.cava(), 2))

    def test_without_playerctl_cava_rests_by_itself_and_an_own_timer_is_kept(self):
        (self.b.bin / "playerctl").unlink()
        self.conf.write_text(self.conf.read_text().replace("[general]", "[general]\nsleep_timer = 20"))
        self.beat("on")
        self.assertTrue(wait_for(lambda: len(self.border()) >= 1))
        self.assertEqual(re.findall(r"(?m)^sleep_timer.*$", (self.b.dir / "cava.conf").read_text()), ["sleep_timer = 20"])


# ══ E2 ════════════════════════════════════════════════════════════════════════════════════════════════════════════════
def idle_config(text, env):
    """hypridle.conf as hypridle reads it: ($names filled in) → (general, [listener ...])."""
    names, general, listeners, cur = dict(env), {}, [], None
    for line in hypr_code(text):
        if re.match(r"\$\w+\s*=", line):
            k, v = line[1:].split("=", 1)
            names[k.strip()] = v.strip()
            continue
        for k in sorted(names, key=len, reverse=True):
            line = line.replace("$" + k, names[k])
        if re.match(r"\w+\s*\{$", line):
            cur = {}
            if line.startswith("listener"):
                listeners.append(cur)
            else:
                general = cur
        elif line == "}":
            cur = None
        elif cur is not None and "=" in line:
            k, v = line.split("=", 1)
            cur[k.strip()] = v.strip()
    return general, listeners


def managed(text, block):
    """What the page's own script does with its new block: everything between the markers is replaced, nothing else."""
    lines = text.split("\n")
    a = next(i for i, l in enumerate(lines) if "NYXUS-IDLE-MANAGED:BEGIN" in l)
    b = next(i for i, l in enumerate(lines) if "NYXUS-IDLE-MANAGED:END" in l)
    return "\n".join(lines[:a] + block.rstrip("\n").split("\n") + lines[b + 1:])


class E2_Idle(unittest.TestCase):
    CONF = "hypr/hypridle.conf"

    def setUp(self):
        self.b = Box("sh grep")
        self.addCleanup(self.b.close)
        for n in ("hyprctl", "systemctl"):
            self.b.stub(n, 'echo "%s $*" >> "$W/log"' % n)
        self.b.stub("systemd-ac-power", '[ "$1" = --verbose ] || exit 3; cat() { read -r l < "$W/ac"; echo "$l"; }; cat; [ "$l" = yes ]')

    def idle(self, power, text=None):
        """Let the whole idle time pass on one power source → {second: what happened}."""
        text = read(self.CONF) if text is None else text
        cfg = self.b.home / ".config/hypr/hypridle.conf"
        cfg.parent.mkdir(parents=True, exist_ok=True)
        cfg.write_text(text)
        self.b.put("ac", power + "\n")
        if power == "missing":
            (self.b.bin / "systemd-ac-power").unlink(missing_ok=True)
        done = {}
        for l in sorted(idle_config(text, self.b.env)[1], key=lambda l: int(l["timeout"])):
            self.b.put("log")
            self.b.sh(l["on-timeout"])
            what = {"off" if "dpms off" in x else "sleep" if "suspend" in x else x for x in self.b.lines() if "hl.dsp" not in x}
            done.setdefault(int(l["timeout"]), set()).update(what)
        return {t: "+".join(sorted(w)) for t, w in done.items() if w}

    def test_battery_and_mains(self):
        self.assertEqual(self.idle("no"), {300: "off", 600: "off", 1200: "sleep"})
        self.assertEqual(self.idle("yes"), {600: "off"})

    def test_when_nobody_can_tell_it_is_mains(self):
        self.assertEqual(self.idle("maybe"), {600: "off"})
        self.assertEqual(self.idle("missing"), {600: "off"})

    def test_sleep_never_asks_for_a_password_and_locks_first(self):
        general, listeners = idle_config(read(self.CONF), self.b.env)
        asleep = [l["on-timeout"] for l in listeners if "suspend" in l["on-timeout"]]
        self.assertEqual(len(asleep), 1)
        self.assertIn("systemctl --no-ask-password suspend", asleep[0])
        self.assertIn("nyxus-lock-guard", general["before_sleep_cmd"])
        self.assertEqual(general["inhibit_sleep"], "3")

    def test_inhibitors_are_respected(self):
        general, listeners = idle_config(read(self.CONF), self.b.env)
        self.assertEqual(general["ignore_dbus_inhibit"], "false")
        for k in ("ignore_systemd_inhibit", "ignore_wayland_inhibit"):
            self.assertIn(general.get(k, "false"), ("false", "0"))
        self.assertEqual([l for l in listeners if "ignore_inhibit" in l], [])

    def test_the_screen_comes_back(self):
        self.b.stub("hyprctl", 'echo "hyprctl $*" >> "$W/log"; [ "$1" = monitors ] && read -r l < "$W/screens" && echo "$l"; exit 0')
        dark = [l for l in idle_config(read(self.CONF), self.b.env)[1] if "dpms off" in l["on-timeout"]]
        self.assertEqual([l["timeout"] for l in dark], ["300", "600"])
        for screens, battery_rule in (('[{"name": "A", "dpmsStatus": true}, {"name": "B", "dpmsStatus": false}]', True),
                                      ('[{"name": "A", "dpmsStatus": true}, {"name": "B", "dpmsStatus": true}]', False)):      # five idle minutes on mains
            self.b.put("screens", screens + "\n")
            for l, want in zip(dark, (battery_rule, True)):
                self.b.put("log")
                self.b.sh(l["on-resume"])
                self.assertEqual("hyprctl dispatch dpms on" in self.b.lines(), want, (l["timeout"], screens))

    # ── Settings > Power ───────────────────────────────────────────────────────────────────────────────────────────
    def page(self, text, change=None):
        """SetPagePower.qml's own reader, and the block its own writer makes for one change, run in node."""
        node = shutil.which("node", path="/usr/bin:/usr/local/bin")
        if not node:
            raise unittest.SkipTest("node is not installed")
        src = (QS / "SetPagePower.qml").read_text(encoding="utf-8")

        def func(name):
            i = src.index("    function %s(" % name)
            return src[i:src.index("\n    }\n", i) + 6].strip()
        js = ("String.prototype.arg = function (a) { return this.replace(/%%\\d/, String(a)); }; const qsTr = s => s;\n"
              "const page = { idleWant: null, idleWriteError: false };\n%s\n%s\n"
              "const [text, change] = JSON.parse(require('fs').readFileSync(0, 'utf8'));\n"
              "parseHypridle('RUNNING\\nHASBACKLIGHT\\nFILE\\n' + text);\n"
              "const v = { dim: page.idleDimSecs, dpms: page.idleDpmsSecs, suspend: page.idleSuspendSecs };\n"
              "const manual = [page.idleUnmanagedDim, page.idleUnmanagedDpms, page.idleUnmanagedSuspend];\n"
              "console.log(JSON.stringify({ v: v, manual: manual, block: hypridleManagedBlock(Object.assign({}, v, change || {})) }));"
              % (func("parseHypridle"), func("hypridleManagedBlock")))
        r = subprocess.run([node, "-e", js], input=json.dumps([text, change]), capture_output=True, text=True, timeout=30)
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        return json.loads(r.stdout)

    def test_the_settings_page_still_reads_and_owns_its_three_timers(self):
        p = self.page(read(self.CONF))
        self.assertEqual(p["v"], {"dim": 300, "dpms": 600, "suspend": 0})
        self.assertEqual(p["manual"], [False, False, False], "a row of the page is locked as `set manually`")

    def test_changing_a_timer_there_never_puts_a_machine_on_mains_to_sleep(self):
        text = read(self.CONF)
        for change in ({"dim": 120}, {"dpms": 1800}):
            after = managed(text, self.page(text, change)["block"])
            off = change.get("dpms", 600)
            self.assertEqual(self.idle("yes", after), {off: "off"}, change)
            self.assertEqual(self.idle("no", after), {300: "off", off: "off", 1200: "sleep"}, change)
            self.assertEqual(self.page(after)["v"], {"dim": 300, "dpms": 600, "suspend": 0, **change})

    def test_what_the_person_picks_there_wins(self):
        text = read(self.CONF)
        after = managed(text, self.page(text, {"suspend": 2700})["block"])
        self.assertEqual(self.idle("no", after), {300: "off", 600: "off", 2700: "sleep"})
        self.assertEqual(self.idle("yes", after), {600: "off", 2700: "sleep"})
        after = managed(text, self.page(text, {"dpms": 0})["block"])
        self.assertEqual(self.idle("no", after), {1200: "sleep"}, "Turn screen off: Off")


# ══ F3 + F4 ═══════════════════════════════════════════════════════════════════════════════════════════════════════════
MODULES = {
    "Quickshell": {
        "singleton Quickshell": """QtObject {
            property var calls: []; property var procs: []; property var clocks: []
            function env(n) { return ""; } function shellPath(p) { return p; } function execDetached(c) { calls = calls.concat([c]); } }""",
        "Singleton": "QtObject { default property list<QtObject> kids }",
        "LazyLoader": "QtObject { property bool active: false; property var item: null; default property Component body }",
        # the real one: `date` / `hours` / `minutes` change once a minute, and not at all while `enabled` is false
        "SystemClock": """QtObject { enum Enum { Hours, Minutes, Seconds }
            property bool enabled: true; property int precision: 2; property int hours: 3; property int minutes: 33; property date date: new Date(2026, 0, 1, hours, minutes)
            Component.onCompleted: Quickshell.clocks = Quickshell.clocks.concat([this]) }""",
    },
    "Quickshell.Io": {
        "Process": """QtObject { property bool running: false; property var command: []; property var environment: ({}); property bool stdinEnabled: false
            property var stdout: null; property var stderr: null; signal started(); signal exited(int exitCode, int exitStatus); function write(s) { } function signal(n) { }
            onRunningChanged: if (running) Quickshell.procs = Quickshell.procs.concat([this]) }""",
        "StdioCollector": 'QtObject { property string text: ""; property bool waitForEnd: true; signal streamFinished() }',
        "SplitParser": 'QtObject { property string splitMarker: ""; signal read(string data) }',
        "FileView": """QtObject { property string path: ""; property bool watchChanges: false; property bool printErrors: true; property bool blockLoading: false; property bool atomicWrites: true
            property bool preload: true; property bool blockWrites: false; property bool blockAllReads: false
            signal loaded(); signal loadFailed(int error); signal fileChanged(); signal saved(); signal saveFailed(int error)
            function text() { return ""; } function setText(t) { } function reload() { } function waitForJob() { } }""",
        "IpcHandler": 'QtObject { property string target: ""; property bool enabled: true }',
    },
    "Quickshell.Hyprland": {"singleton Hyprland": "QtObject { signal rawEvent(var event) }"},
    "Quickshell.Services.UPower": {
        "singleton UPower": "QtObject { property var displayDevice: null }", "singleton PowerProfiles": "QtObject { property int profile: 1 }",
        "PowerProfile": "QtObject { enum Enum { PowerSaver, Balanced, Performance } }",
        "UPowerDeviceState": "QtObject { enum Enum { Unknown, Charging, Discharging, Empty, FullyCharged, PendingCharge, PendingDischarge } }"},
    "Quickshell.Services.Pipewire": {
        "singleton Pipewire": "QtObject { property var defaultAudioSink: null; property var defaultAudioSource: null; property var preferredDefaultAudioSink: null; property var preferredDefaultAudioSource: null; property var nodes: ({ values: [] }) }",
        "PwObjectTracker": "QtObject { property var objects: [] }"},
    "Quickshell.Services.Mpris": {"singleton Mpris": "QtObject { property var players: ({ values: [] }) }"},
    "Quickshell.Services.Notifications": {
        "NotificationServer": "QtObject { property bool keepOnReload; property bool bodySupported; property bool imageSupported; property bool actionsSupported; property bool actionIconsSupported; property bool inlineReplySupported; property var trackedNotifications: null; signal notification(var n) }",
        "NotificationUrgency": "QtObject { enum Enum { Low, Normal, Critical } }"},
    "Quickshell.Networking": {
        "singleton Networking": "QtObject { property var devices: ({ values: [] }); property bool wifiEnabled: false }",
        "DeviceType": "QtObject { enum Enum { None, Wifi, Wired } }", "WifiSecurityType": "QtObject { enum Enum { Open, Wpa } }"},
    "Quickshell.Bluetooth": {
        "singleton Bluetooth": "QtObject { property var defaultAdapter: null }",
        "BluetoothDeviceState": "QtObject { enum Enum { Disconnected, Connected, Disconnecting, Connecting } }"},
}
SIBLINGS = {
    "SettingsStore": """QtObject { property var store: ({}); property bool loaded: true
        function value(k, d) { return store[k] === undefined ? d : store[k]; } function boolValue(k, d) { return !!value(k, d); } function stringValue(k, d) { return String(value(k, d)); }
        function setValue(k, v) { var s = Object.assign({}, store); s[k] = v; store = s; } function clearValue(k) { var s = Object.assign({}, store); delete s[k]; store = s; } }""",
    "Prefs": "QtObject { property bool uiSounds: false; property real uiSoundVolume: 0; property bool uiSoundPress; property bool uiSoundNotify; property bool uiSoundKnock; property bool uiSoundLock; property bool qualityTierSet }",
    "AwayWatch": "QtObject { property bool away: false }",
    "BtScan": "QtObject { property var scanning: false; property var wanted: ({}); function drop() { } function failOf() { return \"\"; } function hold() { } function noteLinked() { } function op() { } function opOf() { return \"\"; } function rescan() { } function rssi() { return 0; } function wasLinked() { return false; } }",
}
TESTS = r"""import QtQuick
import QtTest
import Quickshell
import Quickshell.Hyprland
import "../shell"

Item {
    SignalSpy { id: hold; target: Sys; signalName: "holdToastsChanged" }
    SignalSpy { id: shown; target: Sys; signalName: "notified" }
    function quiet(on, from, to, more) { SettingsStore.setValue("notifications", Object.assign({ quiet_hours: on, quiet_from: from, quiet_to: to }, more || {})); }
    // a minute passes: like the real clock, it only moves while it is switched on. Nothing else in the shell changes.
    function tick(h, m) { var c = Quickshell.clocks[0]; if (!c.enabled) return; if (c.hours !== h) c.hours = h; if (c.minutes !== m) c.minutes = m; }
    function front(v) {       // what `hyprctl activewindow -j` says about the window in front
        Quickshell.procs = [];
        Sys.checkFullscreen();
        var p = Quickshell.procs.filter(function (q) { return q.command.join(" ") === "hyprctl activewindow -j"; })[0];
        p.stdout.text = v; p.stdout.streamFinished(); p.running = false;
        return Sys.autoDnd;
    }

    TestCase {
        name: "F3"
        function init() { SettingsStore.store = {}; Sys.dnd = false; Sys.autoDnd = false; hold.clear(); shown.clear(); }
        function test_1_the_clock_sleeps_while_quiet_hours_are_off() {
            compare(Quickshell.clocks.length, 1, "Sys has one clock");
            compare(Quickshell.clocks[0].precision, SystemClock.Minutes, "once a minute, on the minute");
            compare(Quickshell.clocks[0].enabled, false);
            quiet(true, "22:00", "07:00"); compare(Quickshell.clocks[0].enabled, true);
            quiet(false, "22:00", "07:00"); compare(Quickshell.clocks[0].enabled, false); compare(Sys.holdToasts, false);
        }
        function test_2_over_midnight() {
            quiet(true, "22:00", "07:00"); tick(21, 59); compare(Sys.holdToasts, false); hold.clear();
            tick(22, 0); compare(Sys.holdToasts, true, "22:00: they start"); compare(hold.count, 1);
            tick(23, 59); tick(0, 0); tick(6, 59); compare(Sys.holdToasts, true); compare(hold.count, 1, "steady all night");
            tick(7, 0); compare(Sys.holdToasts, false, "07:00: they end"); compare(hold.count, 2);
        }
        function test_3_in_one_day() {
            quiet(true, "13:00", "14:30"); tick(12, 59); compare(Sys.holdToasts, false);
            tick(13, 0); compare(Sys.holdToasts, true); tick(14, 29); compare(Sys.holdToasts, true); tick(14, 30); compare(Sys.holdToasts, false);
        }
        function test_4_odd_times() {
            tick(23, 0);
            quiet(true, "22:00", "22:00"); tick(22, 0); compare(Sys.holdToasts, false, "no length");
            quiet(true, "25:00", "07:00"); tick(23, 0); compare(Sys.holdToasts, false, "not a time");
            quiet(true, undefined, undefined); compare(Sys.holdToasts, true, "22:00 to 07:00 unless told otherwise");
        }
        function test_5_a_notice_waits_only_inside() {
            quiet(true, "22:00", "07:00"); tick(21, 59); Sys.announce("a", "", "", "notification", false); compare(shown.count, 1);
            tick(22, 0); Sys.announce("b", "", "", "notification", false); compare(shown.count, 1, "held");
            tick(7, 0); Sys.announce("c", "", "", "notification", false); compare(shown.count, 2);
            quiet(true, "22:00", "07:00", { alarms_always: true }); tick(22, 0); Sys.announce("d", "", "", "alert", false); compare(shown.count, 3, "an alarm still comes");
        }
        function test_6_do_not_disturb_is_separate() {
            quiet(true, "22:00", "07:00"); tick(23, 0); Sys.dnd = true; tick(7, 0); compare(Sys.holdToasts, true, "switched on by hand: it stays"); Sys.dnd = false; compare(Sys.holdToasts, false);
        }
    }
    TestCase {
        name: "F4"
        function init() { SettingsStore.store = {}; Sys.dnd = false; Sys.autoDnd = false; }
        function test_1_values_data() { return [ { tag: "0", want: false }, { tag: "1", want: false }, { tag: "2", want: true }, { tag: "3", want: true } ]; }
        function test_1_values(d) { compare(front('{"address": "0x1", "fullscreen": ' + d.tag + ', "fullscreenClient": 0}'), d.want); compare(Sys.holdToasts, d.want); }
        function test_2_no_window() { front('{"fullscreen": 2}'); compare(front("{}"), false); front('{"fullscreen": 2}'); compare(front("no"), false); }
        function test_3_switched_off() { front('{"fullscreen": 2}'); SettingsStore.setValue("notify_auto_dnd", false); compare(Sys.holdToasts, false); }
        function test_4_it_asks_when_a_window_changes() { Quickshell.procs = []; Hyprland.rawEvent({ name: "fullscreen" }); compare(Quickshell.procs.length, 0); wait(600); compare(Quickshell.procs.length, 1); }
    }
}
"""


class F3_F4_Sys(unittest.TestCase):
    """The real Sys.qml. Its neighbours and the Quickshell modules are stand-ins; the clock is the test's."""

    def engine(self, change=lambda s: s):
        runner = QT6 / "qmltestrunner"
        if not runner.exists():
            raise unittest.SkipTest("Qt 6 qmltestrunner is not installed")
        t = pathlib.Path(tempfile.mkdtemp(prefix="nyx-t0092-qml-"))
        self.addCleanup(shutil.rmtree, t, True)
        for mod, types in MODULES.items():
            d = t / "imports" / mod.replace(".", "/")
            d.mkdir(parents=True, exist_ok=True)
            qmldir = ["module " + mod]
            for name, body in types.items():
                single, name = name.startswith("singleton "), name.split()[-1]
                (d / (name + ".qml")).write_text(("pragma Singleton\n" if single else "") + "import QtQuick\n" + ("" if name == "Quickshell" else "import Quickshell\n") + body + "\n")
                qmldir.append("%s%s 1.0 %s.qml" % ("singleton " if single else "", name, name))
            (d / "qmldir").write_text("\n".join(qmldir) + "\n")
        shell = t / "shell"
        shell.mkdir()
        for name, body in SIBLINGS.items():
            (shell / (name + ".qml")).write_text("pragma Singleton\nimport QtQuick\n" + body + "\n")
        (shell / "Sys.qml").write_text(change((QS / "Sys.qml").read_text(encoding="utf-8")), encoding="utf-8")
        for js in ("HealthGate.js", "BtModel.js", "NotifyRules.js"):
            shutil.copy(QS / js, shell / js)
        (shell / "qmldir").write_text("".join("singleton %s 1.0 %s.qml\n" % (n, n) for n in [*SIBLINGS, "Sys"]))
        (t / "tests").mkdir()
        (t / "tests/tst_sys.qml").write_text(TESTS)
        env = {"PATH": "/nonexistent", "HOME": str(t), "XDG_RUNTIME_DIR": str(t), "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software", "QML_DISABLE_DISK_CACHE": "1", "LANG": "C.UTF-8"}
        r = subprocess.run([str(runner), "-import", str(t / "imports"), "-input", str(t / "tests")], env=env, capture_output=True, text=True, timeout=90)
        out = r.stdout + r.stderr
        return r.returncode, {m.group(2): m.group(1) for m in re.finditer(r"(?m)^(PASS|FAIL!)\s+: qmltestrunner::(\w+::\w+(?:\([^)]*\))?)", out)}, out

    def test_as_shipped(self):
        rc, res, out = self.engine()
        self.assertEqual((rc, [k for k, v in res.items() if v != "PASS"]), (0, []), out[-4000:])
        for want in ("F3::test_2_over_midnight()", "F3::test_3_in_one_day()", "F3::test_5_a_notice_waits_only_inside()", *("F4::test_1_values(%d)" % n for n in range(4))):
            self.assertEqual(res.get(want), "PASS", "did not run: " + want)

    def test_the_old_lines_fail(self):
        def old(s):
            for new, was in (("var cur = quietClock.hours * 60 + quietClock.minutes;", "var now = new Date(); var cur = now.getHours() * 60 + now.getMinutes();"),
                             ("(Number(j.fullscreen) & 2) !== 0", "Number(j.fullscreen) > 0")):
                self.assertEqual(s.count(new), 1, new)
                s = s.replace(new, was)
            return s
        rc, res, out = self.engine(old)
        self.assertNotEqual(rc, 0)
        self.assertEqual({k: res.get(k) for k in ("F3::test_2_over_midnight()", "F4::test_1_values(0)", "F4::test_1_values(1)", "F4::test_1_values(2)")},
                         {"F3::test_2_over_midnight()": "FAIL!", "F4::test_1_values(0)": "PASS", "F4::test_1_values(1)": "FAIL!", "F4::test_1_values(2)": "PASS"}, out[-3000:])


# ══ lint ══════════════════════════════════════════════════════════════════════════════════════════════════════════════
class Lint(unittest.TestCase):
    def lint(self, path):
        exe = QT6 / "qmllint"
        if not exe.exists():
            raise unittest.SkipTest("Qt 6 qmllint is not installed")
        r = subprocess.run([str(exe), "-I", "/usr/lib/qt6/qml", str(path)], cwd=QS, capture_output=True, text=True, timeout=120)
        return r.returncode, [l for l in (r.stdout + r.stderr).split("\n") if l.startswith("Error") or "[syntax" in l]

    def test_touched_qml(self):
        for name in TOUCHED_QML:
            self.assertEqual(self.lint(QS / name), (0, []), name)

    def test_the_lint_can_fail(self):
        with tempfile.TemporaryDirectory(prefix="nyx-t0092-") as t:
            p = pathlib.Path(t) / "Bad.qml"
            p.write_text("import QtQuick\nItem { x: 1\n")
            rc, errors = self.lint(p)
            self.assertTrue(rc != 0 and errors, (rc, errors))


if __name__ == "__main__":
    unittest.main(verbosity=2)
