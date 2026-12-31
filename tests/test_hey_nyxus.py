#!/usr/bin/env python3
"""T-0337, Hey Nyxus: what the voice program does with a sentence. Typed text only: no microphone, no model, no sound,
and nothing is started. HOME and the XDG folders are throwaway ones."""
import contextlib, importlib.machinery, importlib.util, io, json, os, pathlib, shutil, subprocess, sys, tempfile, threading, time, unittest
from datetime import datetime
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parent.parent
BOX = tempfile.TemporaryDirectory()
for k, d in {"HOME": "", "XDG_CONFIG_HOME": ".config", "XDG_CACHE_HOME": ".cache", "XDG_DATA_HOME": "share", "XDG_RUNTIME_DIR": "run", "XDG_DATA_DIRS": "sys"}.items():
    os.environ[k] = os.path.join(BOX.name, d)
    os.makedirs(os.environ[k], exist_ok=True)
sys.dont_write_bytecode = True
_l = importlib.machinery.SourceFileLoader("voiced", str(ROOT / "bin/nyxus-voiced"))
h = importlib.util.module_from_spec(importlib.util.spec_from_loader("voiced", _l))
_l.exec_module(h)
NOW = datetime(2026, 12, 29, 17, 30)
APPS = {"files": "nyxus-files", "notes": "nyxus-notes", "spotify": "com.spotify.Client", "terminal": "com.mitchellh.ghostty", "viewer": "nyxus-viewer", "steam": "steam", "media": "nyxus-media", "firefox": "firefox", "visual studio code": "code"}


def j(t):
    return h.understand(t, NOW, APPS)


class Sentences(unittest.TestCase):
    def test_lengths(self):
        for t, s in {"set a timer for ten minutes": 600, "start a 5 minute timer": 300, "timer for an hour and a half": 5400, "set a timer for half an hour": 1800, "time me for ninety seconds": 90,
                     "set a timer for one hour and twenty five minutes": 5100, "two and a half minutes timer": 150, "set a timer for a minute": 60, "timer quarter of an hour": 900, "set a timer for 1 hour 20 minutes 5 seconds": 4805}.items():
            with self.subTest(t): self.assertEqual(j(t).run[-1], str(s))
        for t in ("set a timer", "set a timer for ninety hours"):
            with self.subTest(t): self.assertEqual(j(t).name, "again")
    def test_alarms(self):
        for t, w in {"wake me up at seven": "30 07:00", "set an alarm for six thirty am": "30 06:30", "set an alarm for 6 45 p.m.": "29 18:45", "wake me at half past six": "30 06:30", "set an alarm for quarter to eight": "29 19:45",
                     "alarm for seven oh five tomorrow": "30 07:05", "set an alarm for noon": "30 12:00", "set an alarm for eight": "29 20:00", "set an alarm for midnight": "30 00:00", "wake me up tomorrow at seven am": "30 07:00",
                     "set an alarm for five": "30 05:00", "set an alarm for nine tonight": "29 21:00"}.items():
            with self.subTest(t): self.assertEqual(datetime.fromtimestamp(int(j(t).run[-1])).strftime("%d %H:%M"), w)
        for t in ("set an alarm", "set an alarm for 25", "set an alarm for thirteen pm",
                  "set an alarm for 65 minutes to 8", "set an alarm for 10 minutes to 0", "set an alarm for 0 minutes to 8"):
            with self.subTest(t):
                self.assertIsNone(h.clock_time(t, NOW))
                self.assertEqual(j(t).name, "again")
    def test_open(self):
        for t, r in {"open files": "nyxus-files", "open up spotify": "com.spotify.Client", "open the terminal": "com.mitchellh.ghostty", "can you open my notes please": "nyxus-notes", "open music": "nyxus-media", "open photos": "nyxus-viewer", "open console": "com.mitchellh.ghostty",
                     "launch fire fox": "firefox", "open visual studio": "code", "open reddit": "https://reddit.com", "open reddit up": "https://reddit.com", "open read it": "https://reddit.com", "open you tube": "https://youtube.com", "go to github": "https://github.com"}.items():
            with self.subTest(t): self.assertEqual(j(t).run[-1], r)
        self.assertEqual(j("open flibbertigibbet").run, None)
        self.assertEqual(h.understand("open photo", NOW, {"photo booth": "a", "photo lab": "b"}).name, "again")
    def test_nothing_dangerous(self):
        for t in ("open reboot", "run poweroff", "open shutdown", "restart the computer", "shut down", "log out", "unlock the screen", "run rm", "open bash", "open sudo", "start dd", "open ../../bin/sh", "open steam; reboot"):
            with self.subTest(t): self.assertIsNone(j(t).run)
    def test_questions(self):
        for t, n in {"what time is it": "time", "what's the date": "date", "what day is it": "date", "are you healthy": "health", "check my system": "health", "run doctor": "health", "is my computer okay": "health", "any updates": "updates",
                     "how's my battery": "battery", "what's the weather": "weather", "is it cold outside": "weather", "what's on my calendar tomorrow": "agenda", "what's on today": "agenda", "mute": "mute", "unmute": "unmute"}.items():
            with self.subTest(t): self.assertEqual(getattr(j(t), "name", None), n)
        for t in ("volume up", "take a screenshot", "lock the screen", "workspace three", "i was talking about lunch"):
            with self.subTest(t): self.assertIsNone(j(t))


class Program(unittest.TestCase):
    def setUp(self):
        self.cfg = {**h.load_config(), "_have": APPS}
        self.keep = h.out

    def tearDown(self):
        h.out = self.keep

    def test_a_timer_is_only_said_when_it_is_set(self):
        for answer, said in (("ok", "Timer set for 10 minutes."), ("", "I could not set that."), ("Function not found.", "I could not set that.")):
            with self.subTest(answer):
                h.out = lambda *a, **k: answer
                act, _ = h.build_action("set a timer for ten minutes", self.cfg)
                self.assertEqual((act["argv"], act["speak"], act["ask"]()), (None, "", said))

    def test_own_names_go_first(self):
        act, ok = h.build_action("open files", {**self.cfg, "_apps": {"files": "thunar"}})
        self.assertEqual((act["argv"], ok), (["thunar"], True))

    def test_listening_words_are_not_programs(self):
        for t, n in (("start listening", "wake"), ("go to sleep", "sleep"), ("stop listening", "sleep")):
            self.assertEqual(h.build_action(t, self.cfg)[0]["name"], n)

    def test_health_updates_weather_day(self):
        said = {}
        h.out = lambda *a, **k: said["x"]
        for x, f, w in (('{"checks": [{"level": "ok", "name": "a"}]}', h.health, "Everything looks good. I checked 1 thing."),
                        ('{"checks": [{"level": "warn", "name": "user-units"}, {"level": "ok", "name": "a"}]}', h.health, "One thing needs a look: user units."),
                        ("", h.health, "I could not run the check."), ('{"count": 0}', h.updates, "You are up to date."), ('{"count": 1}', h.updates, "1 update waiting. You can install them in Settings."),
                        ("not json", h.updates, "I could not check for updates."), ('{"ok": true, "empty": true}', h.weather, "I have no weather yet. Open Weather once to set your place."),
                        ('{"events": []}', lambda: h.agenda(NOW.date(), "today"), "Nothing on your calendar today."), ('{"events": [{"title": "Dentist"}]}', lambda: h.agenda(NOW.date(), "today"), "1 thing today. Dentist.")):
            with self.subTest(x):
                said["x"] = x
                self.assertEqual(f(), w)
        for at, start in (("2026-12-29T17:00", "It is 44"), ("2026-12-29T02:00", "Last time I checked it was 44")):
            said["x"] = '{"at": "%s", "now": {"temp": 44, "text": "Overcast"}}' % at
            self.assertTrue(h.weather(NOW).startswith(start))

    def test_a_new_program_is_known_at_once(self):
        d = pathlib.Path(os.environ["XDG_DATA_HOME"], "applications")
        d.mkdir(parents=True, exist_ok=True)
        self.assertNotIn("blue moon", h.apps())
        (d / "moon.desktop").write_text("[Desktop Entry]\nType=Application\nName=Blue Moon\nExec=moon %U\n")
        (d / "gone.desktop").write_text("[Desktop Entry]\nType=Application\nName=Gone\nNoDisplay=true\nExec=x\n")
        (d / "bad.desktop").write_text("no section")
        self.assertEqual(h.understand("open blue moon").run, ["gtk-launch", "moon"])
        self.assertNotIn("gone", h.apps())

    def test_stop_says_what_happened(self):
        for answer, said in (("dismissed 1\n", "Okay."), ("dismissed 0\n", "Nothing is ringing."), ("", "I could not reach the clock.")):
            with self.subTest(answer):
                h.out = lambda *a, **k: answer
                self.assertEqual(h.understand("stop the timer").ask(), said)

    def test_selftest(self):
        self.assertEqual(h.selftest(h.load_config()), 0)

    def test_simulate_execute_sleep_writes_asleep(self):
        nested = pathlib.Path(BOX.name, "sim-run-dir", "nyxus-voiced.mute")
        old_flag = h.MUTE_FLAG
        h.MUTE_FLAG = nested
        self.addCleanup(setattr, h, "MUTE_FLAG", old_flag)
        self.addCleanup(lambda: shutil.rmtree(nested.parent, ignore_errors=True))
        with mock.patch.object(h, "play_sound"), mock.patch.object(h, "speak"):
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(h.main(["--simulate", "nyxus go to sleep"]), 0)
            self.assertFalse(nested.exists())
            self.assertEqual(h._muted(), "")
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(h.main(["--simulate", "nyxus go to sleep", "--execute"]), 0)
            self.assertEqual(nested.read_text(), "asleep")
            self.assertEqual(h._muted(), "asleep")
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(h.main(["--simulate", "nyxus wake up", "--execute"]), 0)
            self.assertFalse(nested.exists())
            self.assertEqual(h._muted(), "")


class FakeEar:
    """Stands in for the speech model: feed() is given the words it would have made of the sound."""
    def __init__(self, words): self.words, self.resets = json.loads(words), 0
    def AcceptWaveform(self, data): self.text = data; return True
    def Result(self): return json.dumps({"text": self.text})
    def Reset(self): self.resets += 1


class Listening(unittest.TestCase):
    KNOWN = set("open git hub you tube net flix the files read it music player".split())

    def setUp(self):
        self.t, self.got, self.keep = 100.0, [], (h.play_sound, list(h.SPEAKING))
        h.play_sound = lambda *a: None
        h.MUTE_FLAG.unlink(missing_ok=True)
        self.cfg = {**h.load_config(), "_apps": {}}
        self.ear = h.Ear(self.cfg, FakeEar, lambda w: w in self.KNOWN, self.answer, clock=lambda: self.t)
        self.ear.listed.add("open files")

    def tearDown(self):
        h.play_sound, h.SPEAKING[:] = self.keep
        h.MUTE_FLAG.unlink(missing_ok=True)

    def answer(self, cmd):
        self.got.append(cmd)
        act = h.build_action(cmd, {**self.cfg, "_have": APPS})[0]
        return act and act["name"]

    def said(self, *texts):
        self.got.clear()
        for t in texts:
            self.ear.feed(t)
        return list(self.got)

    def test_only_with_the_name(self):
        for t, w in {"hey nexus what time is it": ["what time is it"], "hey nix us open files": ["open files"], "a hey nixes mute": ["mute"], "hey nexus un mute": ["unmute"], "hey nexus on mute": ["unmute"], "hey nexus set battery": ["battery"],
                     "what time is it": [], "nexus what time is it": [], "hey nick is that you a screenshot": [], "hey alexa what time is it": [], "hey lexus mute": [], "": [], "[unk]": []}.items():
            with self.subTest(t): self.assertEqual(self.said(t), w)

    def test_a_known_word_in_talk_is_no_command(self):
        for t in ("hey nexus at you a screenshot", "hey nexus the weather for today m tomorrow", "hey nexus [unk] lock it", "hey nexus open [unk]", "hey nexus it rain", "hey nexus wake me set go"):
            with self.subTest(t): self.assertEqual(self.said(t), [])

    def test_morning_or_evening_is_asked_not_guessed(self):
        self.assertEqual(self.said("hey nexus set an alarm for seven are m"), ["set an alarm for seven a m"])
        self.assertEqual(self.said("hey nexus set an alarm for seven m", "seven p m"), ["set an alarm", "set an alarm for seven p m"])
        self.assertEqual(self.said("hey nexus wake me up eight thirty"), ["wake me up at eight thirty"])

    def test_name_first_command_later(self):
        self.assertEqual(self.said("hey nexus", "volume up"), ["volume up"])
        self.assertEqual(self.said("volume up"), [])
        self.said("hey nexus")
        self.t += h.Ear.OPEN + 1
        self.assertEqual(self.said("volume up"), [])

    def test_question_and_answer(self):
        self.assertEqual(self.said("hey nexus set a timer", "ten minutes"), ["set a timer", "set a timer for ten minutes"])
        self.assertEqual(self.said("ten minutes"), [])

    def test_it_does_not_hear_itself(self):
        class Voice:
            done = None
            def poll(self): return self.done
        v = Voice()
        self.said("hey nexus")
        h.SPEAKING.append(v)
        self.t += 60
        self.assertEqual(self.said("hey nexus mute", "mute"), [])
        self.assertEqual(self.ear.rec.resets, 1)
        v.done = 0
        self.assertEqual(self.said("volume up"), ["volume up"])      # the time to answer starts when it stops talking

    def test_speaking_prune_and_append_thread_safe(self):
        in_prune = threading.Event()

        class SlowDone:
            def poll(self):
                in_prune.set()
                time.sleep(0.02)
                return 0

        class LiveVoice:
            def poll(self):
                return None

        live = LiveVoice()
        with h.SPEAKING_LOCK:
            h.SPEAKING[:] = [SlowDone()]

        errors = []

        def run_feed():
            try:
                self.ear.feed("hey nexus mute")
            except Exception as exc:
                errors.append(exc)

        def run_spawn():
            try:
                self.assertTrue(in_prune.wait(2.0))
                h._spawn(["true"], h.SPEAKING)
            except Exception as exc:
                errors.append(exc)

        with mock.patch.object(h.subprocess, "Popen", return_value=live):
            t_feed = threading.Thread(target=run_feed)
            t_spawn = threading.Thread(target=run_spawn)
            t_feed.start()
            t_spawn.start()
            t_feed.join(5.0)
            t_spawn.join(5.0)
            self.assertFalse(t_feed.is_alive())
            self.assertFalse(t_spawn.is_alive())
        self.assertEqual(errors, [])
        with h.SPEAKING_LOCK:
            self.assertEqual(h.SPEAKING, [live])
        # Ear must still stay shut while the newly spawned handle is live.
        self.assertEqual(self.said("hey nexus mute"), [])

        # Concurrent stress loop covering both _spawn and _spawn_shell with Ear.feed.
        survivor = LiveVoice()
        with h.SPEAKING_LOCK:
            h.SPEAKING[:] = [survivor]

        class ShortVoice:
            def __init__(self): self.calls = 0
            def poll(self):
                self.calls += 1
                return None if self.calls < 2 else 0

        def writer():
            try:
                for i in range(120):
                    if i % 2 == 0:
                        h._spawn(["true"], h.SPEAKING)
                    else:
                        h._spawn_shell("true", h.SPEAKING)
            except Exception as exc:
                errors.append(exc)

        def reader():
            try:
                for _ in range(120):
                    self.ear.feed("hey nexus mute")
            except Exception as exc:
                errors.append(exc)

        with mock.patch.object(h.subprocess, "Popen", side_effect=lambda *a, **k: ShortVoice()):
            tw = threading.Thread(target=writer)
            tr = threading.Thread(target=reader)
            tw.start()
            tr.start()
            tw.join(5.0)
            tr.join(5.0)
            self.assertFalse(tw.is_alive())
            self.assertFalse(tr.is_alive())
        self.assertEqual(errors, [])
        with h.SPEAKING_LOCK:
            self.assertIn(survivor, h.SPEAKING)
            h.SPEAKING.clear()

    def test_muted_and_asleep(self):
        h.MUTE_FLAG.write_text("")
        self.assertEqual(self.said("hey nexus mute", "hey nexus wake up"), [])
        h.MUTE_FLAG.write_text("asleep")
        self.assertEqual(self.said("hey nexus mute", "hey nexus", "wake up", "hey nexus wake up"), ["wake up"])
        last = {}
        h._dispatch_transcript("nyxus go to sleep", {**self.cfg, "feedback": "none"}, last)
        self.assertEqual(h._muted(), "asleep")
        h._dispatch_transcript("nyxus wake up", {**self.cfg, "feedback": "none"}, last)
        self.assertEqual(h._muted(), "")

    def test_names_in_words_the_model_has(self):
        for n, w in {"github": "git hub", "youtube": "you tube", "vlc": "v l c", "ghostty": None, "music player": "music player"}.items():
            with self.subTest(n): self.assertEqual(h.spoken(n, self.KNOWN.__contains__), w)
        say, deaf = h.phrases(["github", "ghostty"], self.KNOWN.__contains__)
        self.assertTrue({"open git hub", "launch git hub", "hey nexus", "hey nexus open git hub", "[unk]"} <= set(say))
        self.assertEqual(deaf, ["ghostty"])

    def test_a_new_program_can_be_said_at_once(self):
        d = pathlib.Path(os.environ["XDG_DATA_HOME"], "applications")
        d.mkdir(parents=True, exist_ok=True)
        self.KNOWN |= {"paper", "boat"}
        old = self.ear.rec
        (d / "boat.desktop").write_text("[Desktop Entry]\nType=Application\nName=Paperboat\nExec=boat\n")
        os.utime(d, ns=(1, 1))
        self.said("[unk]")
        self.assertIs(self.ear.rec, old)                               # not looked at more than every five seconds
        self.t += 6
        self.said("[unk]")
        self.assertIn("open paper boat", self.ear.rec.words)

    def test_talk_is_not_written_down(self):
        lines, keep = [], h._log
        h._log = lines.append
        self.addCleanup(setattr, h, "_log", keep)
        self.said("my secret is", "hey nexus my secret is [unk]")
        self.assertNotIn("secret", " ".join(lines))


@unittest.skipUnless(shutil.which("qs"), "needs Quickshell")
class Store(unittest.TestCase):
    """The real Reminders.qml in a shell of its own: no window, a throwaway home and runtime folder, silent stand-ins for Sys and Prefs."""

    def test_timer_and_alarm_reach_the_store(self):
        box = pathlib.Path(self.enterContext(tempfile.TemporaryDirectory(prefix="hn-")))
        tree = box / "shell"
        tree.mkdir()
        (box / "run").mkdir(mode=0o700)
        for f in [ROOT / "quickshell" / n for n in ("Reminders.qml", "clock-io.py", "calendar-io.py")] + sorted((ROOT / "quickshell").glob("nyxus_*.py")):
            shutil.copy(f, tree)
        (tree / "Sys.qml").write_text("pragma Singleton\nimport Quickshell\nSingleton { function announce() {} function playSound() {} function ringAlarm() {} }\n")
        (tree / "Prefs.qml").write_text("pragma Singleton\nimport Quickshell\nSingleton { property string timeFmt: \"12\" }\n")
        (tree / "shell.qml").write_text("import Quickshell\nShellRoot { property var keep: Reminders.items }\n")
        env = {"HOME": str(box), "XDG_RUNTIME_DIR": str(box / "run"), "PATH": os.environ["PATH"], "LANG": "C.UTF-8", "QT_QPA_PLATFORM": "offscreen", "PYTHONDONTWRITEBYTECODE": "1"}
        log = open(box / "log", "w+")
        self.addCleanup(log.close)
        shell = subprocess.Popen(["qs", "-p", str(tree)], env=env, stdout=log, stderr=log)
        self.addCleanup(shell.wait, 10)
        self.addCleanup(shell.terminate)

        def call(*a):
            return subprocess.run(["qs", "ipc", "-p", str(tree), "call", "reminders", *a], env=env, capture_output=True, text=True, timeout=10).stdout.strip()

        end = time.time() + 15
        while call("ringing") != "0" and time.time() < end:
            time.sleep(0.2)
        now = time.time()
        got = [call("timer", "600"), call("alarm", str(int(now) + 7200)), call("timer", "0"), call("timer", "90000"), call("alarm", str(int(now) - 60)), call("dismiss")]
        log.seek(0)
        self.assertEqual(got, ["ok", "ok", "not set", "not set", "not set", "dismissed 0"], log.read()[-1500:])
        f, items = box / ".local/state/nyxus/reminders.json", []
        while len(items) < 2 and time.time() < now + 10:
            time.sleep(0.2)
            items = json.loads(f.read_text()) if f.exists() else []
            items = items.get("items", []) if isinstance(items, dict) else items
        self.assertEqual([(i["kind"], i["text"], i["done"], i["recur"]) for i in items], [("timer", "Timer", False, "none"), ("alarm", "Alarm", False, "none")])
        self.assertAlmostEqual(items[0]["ts"] / 1000, now + 600, delta=5)
        self.assertEqual(items[1]["ts"], (int(now) + 7200) * 1000)


if __name__ == "__main__":
    unittest.main(buffer=True)
