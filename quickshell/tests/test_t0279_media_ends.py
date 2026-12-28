#!/usr/bin/env python3
"""T-0279, Media: the ends of the queue, with the real player.

  "JUST CANT SKIP"   Next on the last song goes on with more of the library at once, and so does the queue by itself; is there
                     nothing more, or is it switched off, the press is answered with a word. The same for Previous at the first.
  every way          the window (`media-io.py ctl next`) and the session bus (the bar, the media keys, the lock screen).
  play at the end    starts the song from its beginning.
  one player         no second one stays behind, also not one that hangs or has lost its socket.
  faults             a song whose file is gone, a drive that is gone and comes back.

mpv plays into nothing (--ao=null) in a home of its own, on a session bus of its own; the songs are made here.
Usage: python3 -I -B tests/test_t0279_media_ends.py [the quickshell folder]"""
import json, os, pathlib, shutil, socket, subprocess, sys, tempfile, time, unittest, wave

TREE = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 and os.path.isdir(sys.argv[1]) else pathlib.Path(__file__).resolve().parent.parent).resolve()
MISSING = [t for t in ("mpv", "dbus-daemon", "busctl") if not os.path.exists("/usr/bin/" + t)]
BUS, PLAYER = "org.mpris.MediaPlayer2.nyxus_media", "org.mpris.MediaPlayer2.Player"


def song(path, secs):
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1); w.setsampwidth(1); w.setframerate(8000)
        w.writeframes(bytes(128 + (i * 7 % 5) for i in range(int(8000 * secs))))
    return str(path)


@unittest.skipIf(MISSING, "needs " + ", ".join(MISSING))
class Room(unittest.TestCase):
    def setUp(self):
        self.tmp = pathlib.Path(tempfile.mkdtemp(prefix="me-"))
        self.home, self.bin, self.music = self.tmp / "h", self.tmp / "b", self.tmp / "h/Music"
        for d in (self.home / ".cache/nyxus", self.home / ".config/nyxus", self.home / ".local/share/nyxus/media", self.bin, self.tmp / "r", self.music):
            d.mkdir(parents=True)
        (self.tmp / "r").chmod(0o700)
        for tool in ("pactl", "easyeffects", "ffprobe", "qs"):
            self.stub(tool, "exit 1")
        self.stub("notify-send", 'printf "%%s\\n" "${@: -1}" >> "%s/words"' % self.tmp)
        self.sock = self.home / ".cache/nyxus/media.sock"
        addr = "unix:path=%s/bus" % self.tmp
        self.env = {"HOME": str(self.home), "PATH": "%s:/usr/bin" % self.bin, "XDG_RUNTIME_DIR": str(self.tmp / "r"), "LANG": "C.UTF-8", "TZ": "UTC",
                    "NYXUS_MEDIA_AO": "null", "DBUS_SESSION_BUS_ADDRESS": addr}
        self.bus = subprocess.Popen(["dbus-daemon", "--session", "--nofork", "--address=" + addr], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.addCleanup(self.clear)
        self.until(lambda: (self.tmp / "bus").exists(), "the bus")

    def stub(self, name, body):
        (self.bin / name).write_text("#!/bin/bash\n" + body + "\n")
        (self.bin / name).chmod(0o755)

    def clear(self):
        """What was started here ends here: it is known by this test's own home in its command line."""
        self.bus.kill(); self.bus.wait()
        for pid in self.procs(""):
            try: os.kill(pid, 9)
            except OSError: pass

    def procs(self, what):
        out = []
        for ent in os.listdir("/proc"):
            if ent.isdigit() and int(ent) != os.getpid():
                try: argv = pathlib.Path("/proc", ent, "cmdline").read_bytes().decode("utf-8", "replace")
                except OSError: continue
                if str(self.tmp) + "/" in argv and what in argv and "dbus-daemon" not in argv: out.append(int(ent))
        return out

    def players(self):
        return self.procs("--input-ipc-server=")

    def io(self, *args, stdin=None):
        r = subprocess.run([sys.executable, "-I", "-B", str(TREE / "media-io.py"), *args], input=stdin, capture_output=True, text=True, env=self.env, cwd=self.tmp, timeout=60)
        self.assertNotIn("Traceback", r.stderr)
        return json.loads(r.stdout) if r.stdout else None

    def play(self, paths, start=0, **more):
        got = self.io("play", stdin=json.dumps({"paths": paths, "start": start, **more}))
        if got.get("ok"): self.until(lambda: self.on_bus() , "the player on the session bus", 10)
        return got

    def on_bus(self):
        return BUS in subprocess.run(["busctl", "--user", "list", "--acquired", "--no-legend"], capture_output=True, text=True, env=self.env).stdout

    def key(self, method, *args):
        """What the bar, the lock screen and `playerctl` (the media keys) do."""
        r = subprocess.run(["busctl", "--user", "call", BUS, "/org/mpris/MediaPlayer2", PLAYER, method, *args], capture_output=True, text=True, env=self.env, timeout=20)
        self.assertEqual(r.returncode, 0, r.stderr)

    def prop(self, name):
        return subprocess.run(["busctl", "--user", "get-property", BUS, "/org/mpris/MediaPlayer2", PLAYER, name], capture_output=True, text=True, env=self.env, timeout=20).stdout.strip()

    def ask(self, *names):
        with socket.socket(socket.AF_UNIX) as s:
            s.settimeout(5); s.connect(str(self.sock))
            f = s.makefile("rw")
            for i, n in enumerate(names):
                f.write(json.dumps({"command": ["get_property", n] if isinstance(n, str) else n, "request_id": i + 1}) + "\n")
            f.flush()
            out = {}
            while len(out) < len(names):
                m = json.loads(f.readline())
                if m.get("request_id"): out[m["request_id"]] = m.get("data")
            return [out[i + 1] for i in range(len(names))]

    def queue(self):
        return [e["filename"] for e in self.ask("playlist")[0]]

    def now(self):
        return self.ask("path")[0]

    def until(self, what, name, secs=8):
        end = time.monotonic() + secs
        while time.monotonic() < end:
            try:
                if what(): return
            except (OSError, ValueError): pass
            time.sleep(0.05)
        self.fail("not in %s s: %s" % (secs, name))

    def words(self):
        p = self.tmp / "words"
        return p.read_text().splitlines() if p.exists() else []

    def setting(self, on):
        (self.home / ".config/nyxus/settings.json").write_text(json.dumps({"app_media_keep_playing": on}))

    def library(self, n=6, secs=60):
        out = [song(self.music / ("Artist %d" % (i % 3)) / "Album" / ("Song %02d.wav" % i), secs) for i in range(n)]
        self.assertEqual(self.io("list")["trackCount"], n)
        return out


@unittest.skipIf(MISSING, "needs " + ", ".join(MISSING))
class Ends(Room):
    # ── Next at the last song ──
    def test_next_on_the_only_song_goes_on(self):
        s = self.library()
        ways = {"window": lambda: self.io("ctl", "next"), "bus": lambda: self.key("Next")}
        for worked_out in (False, True):
            if worked_out: self.assertTrue(self.io("refresh", "quick")["ok"])
            for name, press in ways.items():
                with self.subTest(name, mixes=worked_out):
                    self.play([s[0]])
                    self.assertEqual(self.prop("CanGoNext"), "b true", "the bar and the lock screen may press")
                    press()
                    self.until(lambda: self.now() and self.now() != s[0], "another song")
                    q = self.queue()
                    self.assertEqual((q[0], sorted(q)), (s[0], sorted(s)), "more of the library, nothing twice")
                    self.assertEqual(self.words(), [])
                    self.assertEqual(len(self.players()), 1)

    def test_a_library_of_short_pieces_goes_on_too(self):
        """Under a minute they are no songs for the mixes; as what comes next they are better than silence."""
        s = self.library(secs=40)
        self.io("refresh")
        self.play([s[0]])
        self.io("ctl", "next")
        self.until(lambda: self.now() not in (None, s[0]), "another song")

    def test_two_quick_presses_are_two_songs(self):
        s = self.library()
        self.play([s[0]])
        ps = [subprocess.Popen([sys.executable, "-I", "-B", str(TREE / "media-io.py"), "ctl", "next"], env=self.env, stdout=subprocess.DEVNULL) for _ in range(2)]
        for p in ps: p.wait(20)
        self.until(lambda: self.ask("playlist-pos")[0] == 2, "the second of the new songs")
        self.assertEqual(sorted(self.queue()), sorted(s))
        self.key("Previous"); self.key("Previous")
        self.until(lambda: self.now() == s[0], "and two back")

    def test_nothing_more_or_switched_off_says_so(self):
        s = self.library(3)
        for on, queue in ((True, s), (False, s[:1])):
            with self.subTest(keep_playing=on):
                self.setting(on)
                self.play(queue, len(queue) - 1)
                before = len(self.words())
                got = self.io("ctl", "next")
                self.assertEqual((got["ok"], got.get("said")), (True, "That was the last song."))
                self.key("Next")
                self.until(lambda: self.words()[before:] == ["That was the last song."], "a word for a press on the bar")
                self.assertEqual((self.now(), self.queue()), (queue[-1], queue), "and the song plays on")

    def test_every_mode_of_repeat(self):
        s = self.library(4)
        self.play(s[:2], 1)
        self.io("ctl", "loop", "all"); self.io("ctl", "next")
        self.until(lambda: self.now() == s[0], "round to the first")
        self.io("ctl", "prev")
        self.until(lambda: self.now() == s[1], "and back to the last")
        self.io("ctl", "loop", "one"); self.io("ctl", "next")
        self.until(lambda: self.now() in s[2:], "a press goes on although one song repeats")
        self.assertEqual(self.ask("loop-file")[0], "inf")

    def test_paused_stays_paused(self):
        s = self.library()
        self.play([s[0]]); self.io("ctl", "pause"); self.io("ctl", "next")
        self.until(lambda: self.now() != s[0], "the next song")
        self.assertTrue(self.ask("pause")[0], "as with every other Next")

    # ── Previous at the first ──
    def test_previous_on_the_first_song(self):
        s = self.library()
        self.play(s[:3])
        self.until(lambda: (self.ask("time-pos")[0] or 0) > 0.5, "it plays")
        got = self.io("ctl", "prev")
        self.assertEqual((got["ok"], got.get("said")), (True, "That is the first song."))
        self.assertEqual(self.prop("CanGoPrevious"), "b true")
        self.key("Previous")
        self.until(lambda: self.words() == ["That is the first song."], "a word for a press on the bar")
        self.assertEqual(self.now(), s[0]); self.assertLess(self.ask("time-pos")[0], 3)

    def test_previous_past_a_song_that_is_gone(self):
        s = self.library()
        self.play(s[:3], 2)
        os.rename(s[1], s[1] + ".away")
        self.key("Previous")
        self.until(lambda: self.now() == s[0], "the one before it")
        self.io("ctl", "next")
        self.until(lambda: self.now() == s[2], "and over it again, forward")

    # ── the queue ends by itself ──
    def short(self, n=5):
        return self.library(n, 4)

    def test_the_queue_ends_and_the_music_goes_on(self):
        s = self.short()
        self.play(s[:1])
        self.until(lambda: self.now() and self.now() != s[0], "more of the library", 10)
        self.assertEqual(sorted(self.queue()), sorted(s))
        self.until(lambda: self.ask("idle-active")[0], "until there is nothing more", 30)
        self.until(lambda: self.words() == ["That was the last song."], "and then it says so")

    def test_switched_off_it_ends(self):
        s = self.short()
        self.setting(False)
        self.play(s[:1])
        self.until(lambda: self.ask("idle-active")[0], "the end", 10)
        time.sleep(1.2)
        self.assertEqual((self.queue(), self.ask("idle-active")[0]), (s[:1], True))

    def test_a_sleep_timer_for_the_end_of_the_queue(self):
        s = self.short()
        self.play(s[:1])
        self.assertTrue(self.io("ctl", "hold", "on")["ok"])
        self.until(lambda: self.ask("idle-active")[0], "the end", 10)
        time.sleep(1.2)
        self.assertEqual(self.queue(), s[:1], "it stays quiet at night")

    # ── play after the end ──
    def test_play_after_the_end_starts_from_the_beginning(self):
        s = [song(self.music / "A" / "B" / ("S%d.wav" % i), 6) for i in range(2)]
        self.setting(False)
        for name, press in (("window", lambda: self.io("play", json.dumps({"resume": True}))), ("ctl", lambda: self.io("ctl", "toggle")), ("bus", lambda: self.key("PlayPause"))):
            with self.subTest(name):
                self.play(s, 1)
                self.until(lambda: self.ask("duration")[0], "it plays")
                self.ask(["seek", 5.6, "absolute"])
                self.until(lambda: self.ask("idle-active")[0], "the end")
                time.sleep(0.4)
                st = self.io("status")
                self.assertEqual([st["session"][k] for k in ("index", "pos", "path", "count")], [1, 0, s[1], 2], "the window can offer it")
                press()
                self.until(lambda: self.now() == s[1], "the song heard last")
                time.sleep(0.5)
                self.assertEqual(self.now(), s[1]); self.assertLess(self.ask("time-pos")[0], 3)

    def test_a_place_at_the_very_end_is_no_place(self):
        """The player was killed at the end of a song: what is stored says 5.5 of 6 seconds."""
        s = [song(self.music / "A" / "B" / "S.wav", 6)]
        for pos, near in ((5.5, 0), (3, 3)):
            (self.home / ".local/share/nyxus/media/session.json").write_text(json.dumps({"paths": s, "index": 0, "pos": pos}))
            self.assertTrue(self.io("play", json.dumps({"resume": True}))["ok"])
            time.sleep(0.6)
            self.assertEqual(self.now(), s[0]); self.assertTrue(near <= self.ask("time-pos")[0] < near + 2, (pos, self.ask("time-pos")))
            self.io("stop")

    def test_next_and_previous_while_no_player_runs(self):
        s = self.library()
        store = self.home / ".local/share/nyxus/media/session.json"
        for step, at, want in ((1, 0, {s[1]}), (1, 1, set(s[2:])), (-1, 1, {s[0]}), (-1, 0, {s[0]})):
            store.write_text(json.dumps({"paths": s[:2], "index": at, "pos": 40}))
            got = self.io("play", json.dumps({"resume": True, "step": step}))
            self.assertTrue(got["ok"])
            self.assertEqual(got.get("said"), "That is the first song." if (step, at) == (-1, 0) else None)
            self.until(lambda: self.now() in want, "%s from %s" % (step, at))
            self.assertLess(self.ask("time-pos")[0] or 0, 5)
            self.io("stop"); store.with_name("session-at.json").unlink(missing_ok=True)

    # ── one player ──
    def test_no_second_player_stays_behind(self):
        s = self.library()
        def hung():
            """A player for the same socket that does not listen there, and does not go when it is asked to."""
            (self.tmp / "x").mkdir(exist_ok=True)
            p = subprocess.Popen(["bash", "-c", 'trap "" TERM; while :; do sleep 0.2; done', "mpv", "--input-ipc-server=%s" % self.sock], env=self.env)
            self.addCleanup(p.wait); self.addCleanup(p.kill)
            return p
        first = hung()
        exe = self.bin / "fake"; exe.mkdir(); (exe / "mpv").symlink_to("/usr/bin/bash")
        first.kill()
        def orphan():
            p = subprocess.Popen([str(exe / "mpv"), "-c", 'trap "" TERM; while :; do sleep 0.2; done', "x", "--input-ipc-server=%s" % self.sock], env=self.env)
            self.addCleanup(p.wait); self.addCleanup(p.kill)
            time.sleep(0.3)
            return p
        a = orphan()
        self.play(s[:2])
        self.assertIsNotNone(a.poll(), "one from before is gone when the new one plays")
        b = orphan()
        self.play(s[2:4])
        self.assertIsNotNone(b.poll(), "and one that stands beside the player that answers")
        self.assertEqual(len(self.players()), 1); self.assertEqual(self.now(), s[2])

    def test_a_player_that_starts_slowly(self):
        """The second choice comes before the first player listens."""
        s = self.library()
        self.stub("mpv", 'sleep 2.5; exec /usr/bin/mpv "$@"')
        ps = []
        for i in range(2):
            ps.append(subprocess.Popen([sys.executable, "-I", "-B", str(TREE / "media-io.py"), "play", json.dumps({"paths": [s[i]]})], env=self.env, stdout=subprocess.DEVNULL))
            time.sleep(0.4)
        for p in ps: p.wait(30)
        self.until(lambda: self.now() == s[1], "the last choice")
        self.assertEqual(len(self.players()), 1)

    def test_a_player_that_can_not_start(self):
        s = self.library()
        self.stub("mpv", "exit 3")
        got = self.io("play", json.dumps({"paths": s}))
        self.assertFalse(got["ok"]); self.assertIn("player", got["error"])

    # ── what is gone ──
    def test_a_song_whose_file_is_gone(self):
        s = self.library()
        self.play(s[:3])
        os.unlink(s[1])
        self.key("Next")
        self.until(lambda: self.now() == s[2], "the one after it")
        self.until(lambda: self.words() == ["“Song 01” could not be played: its file is not there any more."], "and which one it was")
        self.play([s[1]])
        self.until(lambda: len(self.words()) == 2, "also when it is chosen alone")
        self.assertEqual(self.words()[0], self.words()[1])

    def test_the_drive_goes_and_comes_back(self):
        drive = self.tmp / "h/drive"
        self.music.rmdir(); self.music.symlink_to(drive)
        s = [song(drive / "Artist" / "Album" / ("Song %02d.wav" % i), 60) for i in range(8)]
        s = [p.replace(str(drive), str(self.music)) for p in s]
        self.io("list")
        self.play(s, 3)
        self.until(lambda: (self.ask("time-pos")[0] or 0) > 5, "it plays", 12)
        drive.rename(self.tmp / "h/away")
        self.key("Next")
        self.until(lambda: self.ask("idle-active")[0], "it rests")
        self.until(lambda: self.words() == ["The music is not there any more. Is its drive plugged in?"], "and says why")
        st = self.io("status")["session"]
        self.assertEqual((st["index"], st["count"]), (3, 8), "the place in the queue is kept"); self.assertGreater(st["pos"], 1)
        got = self.io("play", json.dumps({"resume": True}))
        self.assertEqual((got["ok"], got["error"]), (False, "The music is not there. Is its drive plugged in?"))
        (self.tmp / "h/away").rename(drive)
        self.key("Play")
        self.until(lambda: self.now() == s[3] and (self.ask("time-pos")[0] or 0) > 1, "it goes on where it was")

    # ── shuffle, and the volume of old ──
    def test_shuffle_keeps_every_song_ahead(self):
        s = self.library(12)
        self.play(s, 5)
        for _ in range(4):
            self.io("ctl", "shuffle", "on")
            self.assertEqual((self.ask("playlist-pos")[0], self.now(), sorted(self.queue())), (0, s[5], sorted(s)))
            self.io("ctl", "shuffle", "off")
            self.assertEqual((self.queue(), self.ask("playlist-pos")[0]), (s, 5))

    def test_a_volume_that_was_written_as_a_share(self):
        s = self.library()
        cfg = self.home / ".config/nyxus/media.json"
        for old, want in ((0.85, 85), (1.0, 100), (0.004, 1), (1, 1), (62, 62), (0, 80), ("x", 80), (None, 80), (400, 100)):
            cfg.write_text(json.dumps({"volume": old}))
            self.assertEqual(self.io("prefs")["volume"], want, old)
        cfg.write_text('{"volume": 0.85}')
        self.play(s[:1])
        self.assertEqual(self.ask("volume")[0], 85)


@unittest.skipIf(MISSING, "needs " + ", ".join(MISSING))
class Library(Room):
    """What is known is listed at once, the folders are gone through behind it, and nothing odd in them stops that."""
    def look(self):
        r = subprocess.run([sys.executable, "-I", "-B", str(TREE / "media-io.py"), "look"], capture_output=True, text=True, env=self.env, cwd=self.tmp, timeout=60)
        self.assertEqual((r.returncode, "Traceback" in r.stderr), (0, False), r.stderr)
        return [json.loads(x) for x in r.stdout.splitlines()]

    def test_what_is_known_is_listed_without_a_look_at_the_folders(self):
        s = self.library()
        song(self.music / "New" / "Album" / "New.wav", 60)
        self.assertEqual(self.io("list", "--known")["trackCount"], 6)
        said = self.look()
        self.assertEqual([said[-1][k] for k in ("ok", "changed", "songs")], [True, True, 7])
        self.assertTrue(any(x.get("read") for x in said[:-1]), said)
        self.assertEqual(self.io("list", "--known")["trackCount"], 7)
        self.assertEqual(self.look()[-1]["changed"], False, "nothing new: the window has nothing to list again")
        os.rename(s[0], self.tmp / "away.wav")
        self.assertEqual([self.look()[-1][k] for k in ("changed", "songs")], [True, 6])

    def test_a_pipe_is_no_song(self):
        self.library(2)
        os.mkfifo(self.music / "Artist 0" / "pipe.mp3")
        self.assertEqual(self.io("list")["trackCount"], 2)
        self.assertEqual(self.look()[-1]["songs"], 2)

    def test_bytes_that_are_no_text(self):
        self.library(3)
        data = self.home / ".local/share/nyxus/media"
        (data / "history.jsonl").write_bytes(b'{"path": "\xff\xfe", "ts": 1}\n\xff\xff\n')
        self.assertEqual(self.io("list")["trackCount"], 3)
        (data / "library.json").write_bytes(b'{"\xff\xfe": 1, ' + b"\xff" * 40)
        self.assertEqual(self.io("list")["trackCount"], 3, "read anew from the folders")
        (data / "library.json").write_bytes(b"\xff" * 40)
        self.io("care")

    def test_the_music_folder_of_another_language(self):
        for name in ("Musik", "M\u00fasica"):
            (self.home / ".config/user-dirs.dirs").write_text('# made by xdg-user-dirs-update\nXDG_MUSIC_DIR="$HOME/%s"\n' % name, encoding="utf-8")
            song(self.home / name / "A" / "B" / "One.wav", 60)
            got = self.io("list")
            self.assertEqual(got["trackCount"], 1, name)
            self.assertEqual((got["trackCount"], got["folderCfg"], got["ownFolder"]), (1, [str(self.home / name)], str(self.home / name)))
        (self.home / ".config/user-dirs.dirs").write_text('XDG_MUSIC_DIR="$HOME/"\n')
        self.assertEqual(self.io("list")["ownFolder"], str(self.music), "the home itself is no music folder")


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0], *sys.argv[2:]] if len(sys.argv) > 1 and os.path.isdir(sys.argv[1]) else sys.argv, verbosity=2)
