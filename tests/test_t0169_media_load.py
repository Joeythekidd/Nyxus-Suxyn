#!/usr/bin/env python3
"""T-0169: a library of 30,000 songs and a queue as long never hold the shell up.

What it was (30,000 songs, 1101b59d): the first answer with the queue in it kept the shell's one thread for 9.8 s, each listing of
the library for 2.6 s, and `enrich` wrote the whole library.json after every 150 songs at normal priority, for as long as it took.

The window's own functions run under node (the model of test_files_media_polish.py) and, for their speed, in a headless shell:
node's Map is quick, the shell's is not. The real media-io.py runs in a home of its own.
Run: python3 -B tests/test_t0169_media_load.py          T169_TREE=<checkout> tests another tree"""
import json
import os
import pathlib
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import unittest

sys.dont_write_bytecode = True
HERE = pathlib.Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent / "quickshell" / "tests")]
import test_files_media_polish as F  # noqa: E402
import test_t0136_shellrun as R  # noqa: E402

TREE = pathlib.Path(os.environ.get("T169_TREE") or HERE.parent).resolve()
F.QS = str(TREE / "quickshell")
R.QS = TREE / "quickshell"
PROBE = """#!/usr/bin/env python3
import json, os, subprocess, sys
with open(os.path.join(os.environ["HOME"], "probed"), "a") as fh:
    fh.write(json.dumps([os.nice(0), subprocess.run(["ionice", "-p", str(os.getppid())], capture_output=True, text=True).stdout.strip(), sys.argv[-1]]) + "\\n")
if "bad" in sys.argv[-1]: sys.exit(1)
print(json.dumps({"format": {"duration": "123.0", "tags": {}}, "streams": [{"codec_type": "audio", "sample_rate": "44100", "channels": 2}]}))
"""


SAVES = """import importlib.util, json, os, sys
s = importlib.util.spec_from_file_location("m", sys.argv[1]); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)
b = m.Bridge.__new__(m.Bridge); b.saved_list = ""; seen = []
def save(songs, at, pos):
    b.st = {"playlist": [{"filename": p} for p in songs], "playlist-pos": at}; b.cur_pos = pos; b.save_session(); seen.append(os.stat(m.SESSION).st_mtime_ns)
songs = ["/m/%05d.mp3" % i for i in range(30000)]
save(songs, 3, 5.0); save(songs, 12000, 61.5)
if "turn" in sys.argv: save(songs[::-1], 7, 1.0)
print(json.dumps([seen[0] == seen[1], len(set(seen))]))
"""


class Helper(unittest.TestCase):
    def setUp(self):
        self.home = pathlib.Path(tempfile.mkdtemp(prefix="t169-"))
        self.addCleanup(shutil.rmtree, self.home, True)
        self.data, self.music = self.home / ".local/share/nyxus/media", self.home / "Music"
        for d in (self.data, self.music, self.home / "bin", self.home / ".cache/nyxus", self.home / ".config/nyxus"):
            d.mkdir(parents=True)
        (self.home / "bin/ffprobe").write_text(PROBE)
        (self.home / "bin/ffprobe").chmod(0o755)
        self.lib = self.data / "library.json"

    def io(self, *args, timeout=60):
        env = {"HOME": str(self.home), "PATH": "%s:%s" % (self.home / "bin", os.environ.get("PATH", "/usr/bin")), "LANG": "C.UTF-8",
               "PYTHONDONTWRITEBYTECODE": "1", "NYXUS_MEDIA_NO_MPRIS": "1", "XDG_RUNTIME_DIR": str(self.home)}
        r = subprocess.run([sys.executable, str(TREE / "quickshell/media-io.py"), *args], capture_output=True, text=True, env=env, timeout=timeout)
        self.assertTrue(r.stdout.strip(), r.stderr[-800:])
        return json.loads(r.stdout)

    def songs(self, n, name="song", folder=None, **more):
        """Files, and the records Media has of them: read before, but for `more`."""
        lib = json.loads(self.lib.read_text()) if self.lib.exists() else {}
        for i in range(n):
            p = (folder or self.music) / ("%s%03d.mp3" % (name, i))
            p.parent.mkdir(exist_ok=True)
            p.write_bytes(b"x")
            st = p.stat()
            e = {"title": "%s %d" % (name, i), "artist": "A%d" % (i % 3), "album": "B%d" % (i % 5), "genre": "G", "art": "", "artv": 3, "mtime": int(st.st_mtime),
                 "size": st.st_size, "added": 1700000000 + i, "track": i, "disc": 1, "year": 2000, "albumArtist": "", "format": "mp3", "duration": 60.0, "metav": 1}
            e.update(more)
            lib[str(p)] = {k: v for k, v in e.items() if v is not None}
        self.lib.write_text(json.dumps(lib))
        return lib

    def probed(self):
        f = self.home / "probed"
        return [json.loads(x) for x in f.read_text().splitlines()] if f.exists() else []

    def test_a_run_is_bounded_and_the_next_goes_on(self):
        self.songs(9, duration=None)
        first = self.io("enrich", "4")
        self.assertEqual((first["done"], first["left"]), (4, 5))
        self.assertEqual(self.io("enrich", "4")["left"], 1)
        self.assertEqual(self.io("enrich", "4")["left"], 0)
        names = [x[2] for x in self.probed()]
        self.assertEqual((len(names), len(set(names))), (9, 9), "each song is read once, whichever run it was in")
        self.assertEqual(self.io("enrich")["done"], 0)
        self.assertEqual(len(self.probed()), 9, "and never again")

    def test_a_run_ends_with_its_time(self):
        self.songs(9, duration=None)
        got = self.io("enrich", "2000", "0")
        self.assertLessEqual(got["done"], 1)
        self.assertGreaterEqual(got["left"], 8)

    def test_it_gives_way(self):
        self.songs(1, duration=None)
        self.io("enrich")
        nice, disk, _ = self.probed()[0]
        self.assertEqual(nice, 19)
        if shutil.which("ionice"):
            self.assertEqual(disk, "idle")

    def test_songs_that_can_not_be_read_are_not_asked_for_ever(self):
        self.songs(3, name="gone", duration=None)
        for p in self.music.glob("gone*"):
            p.unlink()
        got = self.io("enrich")
        self.assertEqual((got["done"], got["left"]), (0, 3), "no progress: the window does not start it again")

    def test_a_drive_that_was_away_is_not_read_again(self):
        disk = self.home / "Drive"
        self.songs(4, name="far", folder=disk, duration=77.0)
        (self.home / ".config/nyxus/media.json").write_text(json.dumps({"folders": [str(self.music), str(disk)]}))
        before = json.loads(self.lib.read_text())
        self.io("list")
        disk.rename(self.home / "unplugged")
        self.assertEqual(self.io("list")["trackCount"], 0)
        (self.home / "unplugged").rename(disk)
        self.assertEqual(self.io("list").get("pending"), 0)
        now = json.loads(self.lib.read_text())
        self.assertEqual({k: (v["duration"], v["added"]) for k, v in now.items()}, {k: (v["duration"], v["added"]) for k, v in before.items()})

    def test_looking_for_covers_again_keeps_the_length(self):
        self.songs(2, artv=2, duration=77.0)
        self.io("list")
        self.assertEqual([e.get("duration") for e in json.loads(self.lib.read_text()).values()], [77.0, 77.0])

    def test_a_listing_in_parts_is_the_listing(self):
        self.songs(40)
        self.io("list")
        whole, told = self.io("list"), self.io("list", "--parts")
        got = {}
        for line in pathlib.Path(told["parts"]).read_text().splitlines():
            part = json.loads(line)
            if "key" in part:
                got.setdefault(part["key"], []).extend(part["rows"])
            else:
                got.update(part.get("rest", {}))
        for k in ("now", "kept", "mixes"):
            whole.pop(k), got.pop(k, None)
        self.assertEqual(got, whole)
        self.assertTrue(self.io("list", "--parts", "have=" + told["sig"]).get("same"), "what the window has is not sent again")
        self.io("love", "on", next(iter(json.loads(self.lib.read_text()))))
        self.assertFalse(self.io("list", "--parts", "have=" + told["sig"]).get("same"), "a heart makes it another listing")

    def player(self, queue, silent=()):
        """A player on the socket that never answers for what is in `silent`. Gives the list of what it was asked."""
        asked, s = [], socket.socket(socket.AF_UNIX)
        s.bind(str(self.home / ".cache/nyxus/media.sock"))
        s.listen()
        self.addCleanup(s.close)

        def serve():
            while True:
                try:
                    c, _ = s.accept()
                except OSError:
                    return
                threading.Thread(target=talk, args=(c,), daemon=True).start()

        def talk(c):
            with c, c.makefile("r") as lines:
                for line in lines:
                    q = json.loads(line)
                    name = q["command"][1]
                    asked.append(name)
                    if name in silent:
                        continue
                    v = {"playlist": [{"filename": p, "id": i + 1} for i, p in enumerate(queue)], "playlist-count": len(queue), "playlist-pos": 0, "path": queue[0],
                         "pid": 7, "pause": False, "time-pos": 1.0, "duration": 60.0, "volume": 50, "speed": 1.0}.get(name)
                    try:
                        c.sendall((json.dumps({"request_id": q.get("request_id"), "error": "success", "data": v}) + "\n").encode())
                    except OSError:
                        return
        threading.Thread(target=serve, daemon=True).start()
        return asked

    def test_a_player_with_no_time_is_not_an_empty_queue(self):
        self.player(["/m/%d.mp3" % i for i in range(5)], silent=("playlist",))
        got = self.io("status")
        self.assertTrue(got.get("busy"), got)
        self.assertNotIn("playlist", got)

    def test_a_long_queue_is_there_after_a_restart(self):
        """The check's find: 5,000 of 30,000 songs were saved, with the place in all 30,000, and another song was resumed."""
        def bridge(*more):
            r = subprocess.run([sys.executable, "-c", SAVES, str(TREE / "quickshell/media-mpris.py"), *more], capture_output=True, text=True,
                               env=dict(os.environ, HOME=str(self.home), PYTHONDONTWRITEBYTECODE="1"))
            self.assertEqual(r.returncode, 0, r.stderr[-800:])
            return json.loads(r.stdout)

        self.assertEqual(bridge(), [True, 1], "the same songs: the long list is not written again")
        ses = self.io("status")["session"]
        self.assertEqual((ses["count"], ses["index"], ses["pos"], ses["path"]), (30000, 12000, 61.5, "/m/12000.mp3"))
        self.assertEqual(bridge("turn")[1], 2, "another order is another list")
        ses = self.io("status")["session"]
        self.assertEqual((ses["index"], ses["path"]), (7, "/m/29992.mp3"))
        (self.data / "session.json").write_text(json.dumps({"paths": ["/m/a.mp3", "/m/b.mp3"], "index": 1, "pos": 3.0}))
        ses = self.io("status")["session"]
        self.assertEqual((ses["path"], ses["pos"]), ("/m/b.mp3", 3.0), "a queue saved by 1.0 keeps its own place")

    def test_the_queue_is_not_fetched_each_second(self):
        asked = self.player(["/m/%d.mp3" % i for i in range(5)])
        sig = self.io("status")["queueSig"]
        del asked[:]
        got = self.io("status", "have=" + sig, "count=5")
        self.assertEqual((got["queueSig"], "playlist" in got, "playlist" in asked), (sig, False, False))
        self.io("status", "have=" + sig, "count=4")
        self.assertIn("playlist", asked, "another length is another queue: then it is looked through")


@F.needs_node
class Window(F.MediaWindow):
    FUNCS = F.MediaWindow.FUNCS + tuple(n for n in ("_assemble", "_listed", "rowSteps", "rowsOf", "stubTrack", "stationName", "albumOrderBy", "slices", "enrich", "_more")
                                        if re.search(r"function\*? %s\(" % n, F.read("Media.qml")))
    NAMES = F.Marks.NAMES
    MODEL = F.MediaWindow.MODEL + """
        const all = g => { let s = g.next(), n = 1; while (!s.done) { s = g.next(); n++; } return n; };
        Object.assign(win, { qPaths: [], albumsSort: "title", listSig: "", loaded: false, away: false, listLater: false, stuckAt: -1, readSince: 0,
            showNotices() {}, parting: null, partLines: [], sliced: [], enrich });
        const moreSoon = { running: false, restart() { this.running = true; } };
        const lines = tracks => [JSON.stringify({ key: "tracks", rows: tracks.slice(0, 9) }), JSON.stringify({ key: "tracks", rows: tracks.slice(9) }),
                                 JSON.stringify({ key: "albums", rows: [] }), JSON.stringify({ rest: { smart: [], pending: 0 } }), '{"end": true}'];
    """

    def test_a_library_in_parts_with_a_heart_given_meanwhile(self):
        lib = [dict(t, loved=False) for t in F.Marks.library(self, 20)]
        got = self.run_js("""win.partLines = lines(T0); win.byPath = {}; library(T); const p = T[7].path, g = win._assemble({ from: 0, sig: "s1" });
            g.next(); g.next(); win.love([p], true); all(g); const out = [win.lib.tracks.length, win.byPath[p].loved, win.lovedOf(win.byPath[p]), win.marks.length, win.listSig, win.loaded];
            finishAll(); win.partLines = lines(T0); all(win._assemble({ from: win.markN, sig: "s2" })); out.push(win.byPath[p].loved, win.marks.length, win.listSig);
            win.partLines = lines(T0).slice(0, 2); const had = win.lib; all(win._assemble({ from: 9, sig: "s3" })); out.push(win.lib === had, win.listSig); show(out);""",
                          T=lib, T0=[dict(t) for t in lib])
        self.assertEqual(got[:6], [20, True, True, 1, "", True], "the heart is in the new records, and this listing is not said to be what we have")
        self.assertEqual(got[6:9], [False, 0, "s2"], "a listing begun after it has the say")
        self.assertEqual(got[9:], [True, "s2"], "a listing that was cut off changes nothing")

    def test_the_order_is_the_old_one(self):
        rows = F.Marks.library(self, 400)
        for i, t in enumerate(rows):
            t.update(title=["É", "e", "öl", "", "(x"][i % 5] + str(i * 7919 % 61), genre="g%d" % (i % 4))
        bad = self.run_js("""library(T); const bad = [];
            for (const key of ["title", "artist", "album", "genre", "year", "plays", "rating", "added", "last", "duration", "loved", "format", "track"]) for (const desc of [false, true]) {
                const got = win.sortedRows(T, key, desc); if (new Set(got).size !== T.length) bad.push(key);
                for (let i = 1; i < got.length; i++) { const c = ML.cmp(got[i - 1], got[i], key); if (desc ? c < 0 : c > 0) { bad.push([key, desc, i]); break; } } }
            show(bad);""", T=rows)
        self.assertEqual(bad, [])

    def test_reading_is_never_an_endless_circle(self):
        got = self.run_js("""library(T); const asked = () => jobs.map(j => j.command[2]), say = (job, x) => { job.says(JSON.stringify(x)); job.ends(); }, out = [];
            win.enrich(5); say(jobs[0], { ok: true, done: 3, left: 2 }); out.push(asked().join(), moreSoon.running, win.enriching);
            moreSoon.running = false; win._more(); say(jobs[1], { ok: true, done: 0, left: 2 }); out.push(asked().join(), moreSoon.running, win.enriching);
            win.enrich(2); out.push(asked().join()); show(out);""", T=F.Marks.library(self, 5))
        self.assertEqual(got, ["enrich", True, True, "enrich,enrich", False, False, "enrich,enrich"])


ENTRY = """import Quickshell
import QtQuick
ShellRoot {
    id: r
    function say(o) { console.log("T0136 " + JSON.stringify(o)); }
    property int asked: 0
    Media { id: m; visible: true }
    Timer { interval: 3000; running: true; onTriggered: {
        var was = { paths: [], ids: [] }, now = { paths: [], ids: [] };
        for (var i = 0; i < 30000; i++) { var p = "/m/" + (i * 7919 % 30000) + ".mp3"; was.paths.push(p); now.paths.push("/m/" + (i * 104729 % 30000) + ".mp3"); }
        var t0 = Date.now(), at = m.queueMove(was, now).at, ms = Date.now() - t0, wrong = 0;
        for (i = 0; i < at.length; i++) if (now.paths[at[i]] !== was.paths[i]) wrong++;
        r.say({ step: "move", ms: ms, wrong: wrong });
        m.away = true; count.start();
    } }
    Timer { id: count; interval: 500; onTriggered: { r.asked = m.polls0; rest.start(); } }
    Timer { id: rest; interval: 12000; onTriggered: { r.say({ step: "hidden", asked: m.polls0 - r.asked });
        r.asked = m.polls0; m.polling = true; m.pollNow(true); m.polling = false; again.start(); } }
    Timer { id: again; interval: 300; onTriggered: {
        var light = m.polls0 - r.asked; r.asked = m.polls0; m.polling = true; m.pollNow(); m.pollNow(); m.polling = false; wanted.light = light; wanted.start(); } }
    Timer { id: wanted; property int light: 0; interval: 300; onTriggered: {
        var full = m.polls0 - r.asked; m.fullPoll = 0; m._polled({ alive: true, busy: true });
        r.say({ step: "again", light: light, full: full, next: (m.fullPoll + 1) % 15 });
        r.asked = m.polls0; m.away = false; back.start(); } }
    Timer { id: back; interval: 1500; onTriggered: { r.say({ step: "back", asked: m.polls0 - r.asked }); Qt.quit(); } }
}"""


def counted(s):
    a = re.search(r"    function pollNow\((light)?\) \{\n", s)
    return s[:a.start()] + "    property int polls0: 0\n" + a.group(0) + "        win.polls0++;\n" + s[a.end():]


class Shell(unittest.TestCase):
    def test_a_long_queue_and_a_hidden_window(self):
        out, errs, log = R.run(ENTRY, patch={"Media.qml": counted}, seconds=60, env={"NYXUS_MEDIA_NO_MPRIS": "1"})
        if out is None:
            self.skipTest(errs)
        self.assertIn("move", out, errs or log[-1500:])
        self.assertEqual(out["move"]["wrong"], 0)
        self.assertLess(out["move"]["ms"], 1000, "30,000 songs that all changed places (9 s with the shell's own Map)")
        self.assertIn("hidden", out, errs or log[-1500:])
        self.assertEqual(out["hidden"]["asked"], 0, "nothing plays and nobody can see it: nothing is asked")
        self.assertEqual((out["again"]["light"], out["again"]["full"]), (1, 3), "a shuffle done while a question is under way: the queue is asked for once more")
        self.assertEqual(out["again"]["next"], 0, "a player with no time: the next question of the timer is for the whole queue")
        self.assertGreater(out["back"]["asked"], 0, "seen again, it asks at once")


if __name__ == "__main__":
    unittest.main()
