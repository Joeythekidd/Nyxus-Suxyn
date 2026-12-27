#!/usr/bin/env python3
"""T-0275: an account that used the Media before this one opens in it with everything in place, and can go back.

The files are laid down in the shapes that Media wrote them; the library is invented. Hearts, stars, plays, playlists, smart
playlists, history, corrections, the queue, the equalizer and the folders are compared before and after; no music file is touched.
Usage: python3 -I -B tests/test_t0275_media_upgrade.py [the quickshell folder]
"""
import json, os, pathlib, shutil, subprocess, sys, tempfile, unittest

TREE = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 and os.path.isdir(sys.argv[1]) else pathlib.Path(__file__).resolve().parent.parent).resolve()
T0 = 1_760_000_000


class Upgrade(unittest.TestCase):
    def setUp(self):
        self.tmp = pathlib.Path(tempfile.mkdtemp(prefix="mu-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.home, self.bin = self.tmp / "h", self.tmp / "b"
        self.data, self.music = self.home / ".local/share/nyxus/media", self.home / "Music"
        for d in (self.data / "mixes", self.data / "smart", self.music, self.home / ".cache/nyxus", self.home / ".config/nyxus", self.bin, self.tmp / "r"):
            d.mkdir(parents=True)
        for tool in ("pactl", "easyeffects", "mpv", "notify-send", "ffprobe", "ffmpeg"):
            (self.bin / tool).write_text("#!/bin/sh\nexit 1\n")
            (self.bin / tool).chmod(0o755)
        self.env = {"HOME": str(self.home), "PATH": "%s:/usr/bin" % self.bin, "XDG_RUNTIME_DIR": str(self.tmp / "r"), "LANG": "C.UTF-8", "TZ": "UTC"}
        self.songs = []
        for a, who in enumerate(("Lumo Vale", "Pine Harbour", "The Quiet Mill", "Ossa")):
            for n in range(12):
                p = self.music / who / ("Album %d" % a) / ("%s - Invented %d-%02d.mp3" % (who, a, n))
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_bytes(b"not music %d %d" % (a, n))
                self.songs.append(str(p))
        s = self.songs
        self.put("library.json", {p: {"mtime": int(os.stat(p).st_mtime), "size": os.stat(p).st_size, "title": pathlib.Path(p).stem, "artist": pathlib.Path(p).parts[-3], "album": pathlib.Path(p).parts[-2],
                                      "genre": "Folk", "art": "", "artv": 3, "duration": 200, "added": T0 + i, "format": "mp3", "metav": 1} for i, p in enumerate(s)})
        self.put("stats.json", {**{p: {"loved": True, "plays": i + 1, "last": T0 + i} for i, p in enumerate(s[:6])}, s[8]: {"rating": 4}, s[9]: {"edit": {"title": "My Own Title", "artist": "My Own Artist"}}, s[10]: {"skips": 3}})
        (self.data / "history.jsonl").write_text("".join(json.dumps({"t": T0 + 60 * i, "path": p, "secs": 180}) + "\n" for i, p in enumerate(s[:6])))
        self.put("session.json", {"paths": s[20:30], "index": 4, "pos": 61.5})
        self.put("smart/Much played.json", {"name": "Much played", "match": "all", "rules": [{"field": "plays", "op": "gt", "value": 3}], "sort": "plays", "limit": 25})
        self.put("radio.json", [{"name": "Invented Radio", "url": "http://radio.invalid/a", "genre": "Folk"}])
        (self.data / "mixes/Road Trip.m3u8").write_text("#EXTM3U\n#PLAYLIST:Road Trip\n" + "\n".join(s[10:16]) + "\n")
        (self.data / "mixes/Auto · Surprise Me.m3u8").write_text("#EXTM3U\n#PLAYLIST:Auto · Surprise Me\n" + "\n".join(s[:5]) + "\n")
        (self.home / ".config/nyxus/media.json").write_text(json.dumps({"folders": [str(self.music)], "volume": 70, "eq_enabled": True, "eq_preset": "Custom", "eq_bands": [1, 2, 3, 0, 0, 0, 0, 1, 2, 3], "eq_bass": 0}))

    def put(self, name, obj):
        (self.data / name).write_text(json.dumps(obj))

    def ask(self, *args):
        r = subprocess.run([sys.executable, "-I", "-B", str(TREE / "media-io.py"), *args], capture_output=True, text=True, env=self.env, cwd=self.home, timeout=120)
        self.assertNotIn("Traceback", r.stderr)
        return json.loads(r.stdout)

    def seen(self):
        o = self.ask("list", "names")
        by = {t["path"]: t for t in o["tracks"]}
        return {"songs": sorted(by), "hearts": sorted(p for p, t in by.items() if t["loved"]), "stars": {p: t["rating"] for p, t in by.items() if t["rating"]},
                "plays": {p: t["plays"] for p, t in by.items() if t["plays"]}, "skips": {p: t["skips"] for p, t in by.items() if t["skips"]}, "edits": [(t["title"], t["artist"]) for t in by.values() if t["edited"]],
                "lists": {m["name"]: m["paths"] for m in o["playlists"]}, "smart": {m["name"]: sorted(m["paths"]) for m in o["smart"]},
                "history": [h["path"] for h in o["history"]], "radio": [x["name"] for x in o["radio"]], "folders": o["folders"]}, o

    def test_everything_is_in_place(self):
        s, before = self.songs, {p: pathlib.Path(p).read_bytes() for p in self.songs}
        session, conf = (self.data / "session.json").read_bytes(), json.loads((self.home / ".config/nyxus/media.json").read_text())
        first, _ = self.seen()
        self.assertEqual(first, {"songs": sorted(s), "hearts": sorted(s[:6]), "stars": {s[8]: 4}, "plays": {p: i + 1 for i, p in enumerate(s[:6])}, "skips": {s[10]: 3}, "edits": [("My Own Title", "My Own Artist")],
                                 "lists": {"Road Trip": s[10:16]}, "smart": {"Much played": sorted(s[3:6])}, "history": first["history"], "radio": ["Invented Radio"], "folders": [str(self.music)]})
        self.assertEqual(sorted(first["history"]), sorted(s[:6]))
        got = self.ask("refresh", "quick")
        self.assertTrue(got["ok"], got)
        self.assertEqual([got["takeover"][k] for k in ("hearts", "plays", "playlists")], [0, 0, 0], "what is here already is not counted again")
        after, o = self.seen()
        self.assertEqual(after, first)
        self.assertTrue(o["autoMixesList"], "and there are mixes")
        self.assertTrue(all(m["line"] for m in o["autoMixesList"]), "each says why it is there")
        self.assertEqual((self.data / "session.json").read_bytes(), session, "the queue and the place in it")
        eq = self.ask("eq-get")
        self.assertEqual((eq["enabled"], eq["preset"], eq["bands"]), (True, "Custom", [1, 2, 3, 0, 0, 0, 0, 1, 2, 3]))
        self.assertEqual({k: json.loads((self.home / ".config/nyxus/media.json").read_text()).get(k) for k in conf}, conf)
        self.assertEqual({p: pathlib.Path(p).read_bytes() for p in s}, before, "no music file is touched")
        self.assertEqual(sorted(str(p) for p in self.music.rglob("*.mp3")), sorted(s))

    @unittest.skipIf(os.geteuid() == 0, "root writes everywhere")
    def test_what_could_not_be_saved_is_not_ok(self):
        """The settings folder cannot be written (or the disk is full): the equalizer's answer says so, and says it in words."""
        conf = self.home / ".config/nyxus"
        was = (conf / "media.json").read_bytes()
        conf.chmod(0o555)
        self.addCleanup(conf.chmod, 0o755)
        got = self.ask("eq-set", json.dumps({"preset": "Flat", "applyPreset": True}))
        self.assertEqual((got["ok"], got["applied"]), (False, False), got)
        self.assertTrue(got["error"])
        self.assertEqual((conf / "media.json").read_bytes(), was)
        conf.chmod(0o755)
        self.assertTrue(self.ask("eq-set", json.dumps({"preset": "Flat", "applyPreset": True}))["ok"])

    def test_a_music_folder_that_is_not_there(self):
        self.music.rename(self.home / "Away")
        o = self.ask("list", "names")
        self.assertEqual((o["folders"], o["folderCfg"]), ([], [str(self.music)]), "asked for, and not there")
        (self.home / "Away").rename(self.music)
        self.assertEqual(self.ask("list", "names")["folders"], [str(self.music)])

    def test_a_folder_that_went_is_not_a_folder_that_never_was(self):
        """`away` is for a drive that is not plugged in. A home that never had a ~/Music gets the friendly start."""
        conf, default = self.home / ".config/nyxus/media.json", self.music
        self.assertIs(self.ask("list")["away"], False)
        shown = self.ask("list", "--parts")
        default.rename(self.home / "Drive")
        for say in ("first", "again"):                      # the first listing files the songs as gone, the next one no longer has them
            o = self.ask("list", "--parts", "have=" + shown["sig"])
            rest = [json.loads(x)["rest"] for x in pathlib.Path(o["parts"]).read_text().splitlines() if '"rest"' in x]
            self.assertIs(rest[0]["away"], True, say)
        self.assertTrue(self.ask("list", "--parts", "have=" + o["sig"])["same"], "the page has that answer already")
        conf.write_text("{}")
        self.assertIs(self.ask("list")["away"], True, "nothing is saved, but there were songs in ~/Music")
        for p in (self.data / "library.json", self.data / "library-away.json"):
            p.unlink()
        self.assertIs(self.ask("list")["away"], False, "nothing saved and no song ever: it never was")
        default.symlink_to(self.home / "not plugged in")
        self.assertIs(self.ask("list")["away"], True, "~/Music is a link to a drive that is not there")
        default.unlink()
        conf.write_text(json.dumps({"folders": [str(self.home / "Drive 2")]}))
        self.assertIs(self.ask("list")["away"], True, "a folder that was chosen")
        (self.home / "Drive 2").symlink_to(self.home / "Drive")
        o = self.ask("list")
        self.assertEqual((o["away"], o["trackCount"]), (False, len(self.songs)))

    def test_the_way_back(self):
        """What the new one writes stays in the shapes the Media before it reads."""
        s = self.songs
        self.ask("refresh", "quick")
        self.ask("love", "on", s[30])
        self.ask("love", "off", s[0])
        self.ask("played", s[31], "150")
        self.ask("pl", "create", "Made Here", *s[1:4])
        stats = json.loads((self.data / "stats.json").read_text())
        self.assertTrue(all(isinstance(v, dict) for v in stats.values()))
        self.assertEqual([bool(stats[s[30]].get("loved")), bool(stats[s[0]].get("loved")), stats[s[31]]["plays"], stats[s[8]]["rating"]], [True, False, 1, 4])
        self.assertTrue(all(x["path"] and x["t"] and x["secs"] for x in map(json.loads, (self.data / "history.jsonl").read_text().splitlines())))
        lists = {p.name for p in (self.data / "mixes").glob("*.m3u8")}
        self.assertLessEqual({"Road Trip.m3u8", "Made Here.m3u8"}, lists)
        self.assertTrue(all(n.startswith("Auto · ") for n in lists - {"Road Trip.m3u8", "Made Here.m3u8"}), "a mix is known by its name")
        self.assertIn("Auto · Surprise Me.m3u8", {p.name for p in self.data.rglob("*.m3u8")}, "yesterday's mix is put aside, not deleted")


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0]], verbosity=1)
