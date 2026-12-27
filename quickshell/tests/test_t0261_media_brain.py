#!/usr/bin/env python3
"""The Media app's brain (T-0261): names read from file names, hearts and plays in one place, mixes, and the answers for the pages.

Every library here is invented, names and all. Each test has a HOME of its own; no sound, no network, no Easy Effects: what
answers in their place is a stand-in made here.      python3 -I -B tests/test_t0261_media_brain.py <shell folder>"""
import importlib.util, io as stdio, json, os, random, resource, shutil, socket, sqlite3, subprocess, sys, tempfile, threading, time, unittest

TREE = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 and os.path.isdir(sys.argv[1]) else os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
DAY = 86400
SYL = "ba ko ri lu mey tan vo shi dre qua nel fi zu pra gho wen dy ska thu oma".split()


def load(name):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), os.path.join(TREE, name + ".py"))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def word(i):
    """The i-th invented word: always the same one, never the same as another."""
    out = SYL[i % 20] + SYL[i // 20 % 20] + (SYL[i // 400 % 20] if i >= 400 else "") + (SYL[i // 8000 % 20] if i >= 8000 else "")
    return out.capitalize() + ("n" if i % 3 == 0 else "")


class Box(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="mb-")
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.home = os.path.join(self.tmp, "h")
        self.music = os.path.join(self.home, "Music")
        self.data = os.path.join(self.home, ".local/share/nyxus/media")
        self.cache = os.path.join(self.home, ".cache/nyxus")
        self.conf = os.path.join(self.home, ".config/nyxus")
        self.run_ = os.path.join(self.tmp, "r")
        self.bin = os.path.join(self.tmp, "b")
        for d in (self.music, self.data, self.cache, self.conf, self.run_, self.bin):
            os.makedirs(d)
        self.env = {"HOME": self.home, "PATH": self.bin + ":" + os.environ.get("PATH", "/usr/bin:/bin"), "XDG_RUNTIME_DIR": self.run_, "LANG": "C.UTF-8", "TZ": "UTC"}
        for tool in ("pactl", "easyeffects", "mpv", "notify-send"):
            self.tool(tool, "exit 1")

    def tool(self, name, body):
        p = os.path.join(self.bin, name)
        with open(p, "w") as f:
            f.write("#!/bin/sh\n" + body + "\n")
        os.chmod(p, 0o755)

    def ask(self, *args, code=0):
        r = subprocess.run([sys.executable, "-I", "-B", os.path.join(TREE, "media-io.py"), *args], capture_output=True, text=True, env=self.env, cwd=self.home, timeout=240)
        self.assertEqual(r.returncode, code, r.stderr[-2000:])
        self.assertNotIn("Traceback", r.stderr)
        return json.loads(r.stdout)

    def put(self, path, obj):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write(obj if isinstance(obj, str) else json.dumps(obj))

    def text(self, path):
        with open(path) as f:
            return f.read()

    def get(self, path):
        with open(path) as f:
            return json.load(f)

    def song(self, name, secs=200, added=None, folder="", **kw):
        p = os.path.join(self.music, folder, name)
        parts = p.split("/")
        stem, ext = os.path.splitext(name)
        return p, {"mtime": 1, "size": int(secs * 24000), "title": stem, "artist": parts[-3] if len(parts) > 2 else "", "album": parts[-2], "genre": "", "art": "",
                   "artv": 3, "duration": secs, "added": added or 1_700_000_000, "format": ext[1:], "metav": 1, **kw}

    def library(self, songs):
        self.put(self.data + "/library.json", dict(songs))

    def crowd(self, artists, each, genre=None, start=0, **kw):
        """`each` songs by each of so many invented artists; the genre is the artist's, as the lookup keeps it."""
        out, known = [], {}
        for a in range(start, start + artists):
            who = word(a) + " " + word(a + 7)
            if genre:
                known[who.casefold()] = genre
            for t in range(each):
                out.append(self.song(f"{who} - {word(5000 + a * 53 + t)} {word(t + 11)} (Official Audio) [{(a * 1000 + t):011d}].mp3", **kw))
        self.genres(known)
        return out

    def genres(self, known):
        p = self.cache + "/media-artist-genre.json"
        have = self.get(p) if os.path.exists(p) else {}
        self.put(p, {**have, **known})

    def inside(self, now=None):
        """media-io.py and its brain in this process, with a clock that can be set."""
        old = {k: os.environ.get(k) for k in ("HOME", "XDG_RUNTIME_DIR", "TZ", "PATH")}
        os.environ.update({k: self.env[k] for k in old})
        time.tzset()

        def back():
            for k, v in old.items():
                os.environ.pop(k, None) if v is None else os.environ.__setitem__(k, v)
            time.tzset()
        self.addCleanup(back)
        m = load("media-io")
        b = m._brain()
        if now:
            b.clock = lambda: now[0]

        def ask(*args):
            argv, out, sys.argv, sys.stdout = sys.argv, sys.stdout, ["media-io.py", *args], stdio.StringIO()
            nice, os.nice = os.nice, lambda n: 0
            disk, m._disk_class = m._disk_class, lambda c: None
            try:
                b.COMMANDS[args[0]]()
                return json.loads(sys.stdout.getvalue())
            finally:
                sys.argv, sys.stdout, os.nice, m._disk_class = argv, out, nice, disk
        return ask

    def space(self):
        con = sqlite3.connect(self.cache + "/media-index.db")
        rows = {r[0]: (set(json.loads(r[1])), r[2]) for r in con.execute("SELECT path, space, song FROM songs")}
        con.close()
        return rows

    def good_mix(self, paths, who):
        self.assertEqual(len(paths), len(set(paths)))
        songs = [who[p][1] for p in paths]
        self.assertEqual(len(songs), len(set(songs)), "a song stands in the mix twice")
        for i, p in enumerate(paths):
            for q in paths[i + 1:i + 6]:
                self.assertFalse(who[p][0] & who[q][0], f"the same artist within five songs: {p} and {q}")


class Names(unittest.TestCase):
    """What is certain is right; what is not is said to be so."""

    def read(self, *stems, known=()):
        n = load("media-names")
        split = [n.split(n.stem_id(s)[0]) for s in stems]
        book = n.Names(known)
        for x in split:
            book.learn(x)
        return [book.read(x) for x in split]

    def songs_of(self, artist):
        """Three more songs by the artist, so the library knows the name."""
        return [f"{artist} - Tilmo {x}" for x in ("Aru", "Benk", "Cavo")]

    def test_spellings(self):
        """(name, artist, title, guests)"""
        table = [
            ("Velmo Trask - Copper Rain (Official Music Video) [aB3_-xYz012]", "Velmo Trask", "Copper Rain", []),
            ("Velmo Trask – Copper Rain [Official Audio]", "Velmo Trask", "Copper Rain", []),
            ("VELMO TRASK — COPPER RAIN ft. Odda Finch (Lyrics)", "VELMO TRASK", "COPPER RAIN", ["Odda Finch"]),
            ("Velmo Trask - Copper Rain (feat. Odda Finch) [Visualizer] HD", "Velmo Trask", "Copper Rain", ["Odda Finch"]),
            ("Velmo Trask ft. Odda Finch - Copper Rain", "Velmo Trask", "Copper Rain", ["Odda Finch"]),
            ("Velmo Trask - Copper Rain ｜ Official Video ｜ 4K", "Velmo Trask", "Copper Rain", []),
            ("Velmo Trask - ＂Copper Rain＂ (Audio)", "Velmo Trask", "Copper Rain", []),
            ("Velmo Trask - Copper Rain (Live)", "Velmo Trask", "Copper Rain (Live)", []),
            ("Velmo Trask - Copper Rain (Clip Officiel)", "Velmo Trask", "Copper Rain", []),
            ("Velmo Trask - Copper Rain (Video Oficial)", "Velmo Trask", "Copper Rain", []),
            ("Velmo Trask - Copper Rain (Offizielles Video)", "Velmo Trask", "Copper Rain", []),
            ("Velmo Trask - Copper Rain (Official Audio) #newmusic #song", "Velmo Trask", "Copper Rain", []),
            ("Велмо Траск - Медный дождь (Официальное видео)", "Велмо Траск", "Медный дождь", []),
            ("ヴェルモ・トラスク - 銅の雨 (MV)", "ヴェルモ・トラスク", "銅の雨", []),
            ("벨모 - 구리 비 (Official Video)", "벨모", "구리 비", []),
            ("فيلمو - مطر النحاس (Official Audio)", "فيلمو", "مطر النحاس", []),
            ("वेलमो - तांबे की बारिश (Official Video)", "वेलमो", "तांबे की बारिश", []),
            ("Velmö Träsk - Żółty Deszcz (Oficjalny Audio)", "Velmö Träsk", "Żółty Deszcz", []),
        ]
        for name, artist, title, feats in table:
            with self.subTest(name):
                got = self.read(name, *self.songs_of(artist))[0]
                self.assertTrue(got["sure"], got)
                self.assertEqual((got["artist"], got["title"], got["feats"]), (artist, title, feats))

    def test_unsure_stays_unsure(self):
        for name in ("Copper Rain", "Track 07", "2026-04-11 21.03.55", "Some Evening - Slow Blues & Soul", "Copper Rain - Velmo Trask and a few more words of it",
                     "Voice Memo - 12", "", "- - -", "[Official Video]", "I Want You Here - Velmo Trask"):
            with self.subTest(name):
                got = self.read(name)[0]
                self.assertFalse(got["sure"], got)
                self.assertEqual(got["artist"], "")

    def test_turned_round(self):
        """Title first: only with a good reason."""
        got = self.read("Copper Rain (Official Audio) - Velmo Trask", *self.songs_of("Velmo Trask"))[0]
        self.assertEqual((got["artist"], got["title"], got["sure"]), ("Velmo Trask", "Copper Rain", True))

    def test_signs_mean_what_they_are(self):
        n = load("media-names")
        self.assertEqual(n.plain("A\u00a0B\u3000C\u2009D"), "A B C D")
        self.assertEqual(n.plain("it’s ＂so＂ ＆ a⧸b： c？"), 'it\'s "so" & a/b: c?')
        self.assertEqual(n.key("The Velmó Trásk!"), n.key("velmo trask"))

    def test_people(self):
        n = load("media-names")
        book = n.Names(["Velmo Trask", "Odda Finch", "Salt, Ember & Pine"])
        self.assertEqual(book.credits("Velmo Trask & Odda Finch"), ["Velmo Trask", "Odda Finch"])
        self.assertEqual(book.credits("Salt, Ember & Pine"), ["Salt, Ember & Pine"])

    def test_not_music(self):
        n = load("media-names")

        def kind(name, secs=200):
            x = n.split(name)
            return n.kind(x, n.Names([]).read(x), name, secs)[0]
        self.assertEqual(kind("How to mend a bicycle tyre at home, step by step"), "other")
        self.assertEqual(kind("Copper Rain", 20), "short")
        self.assertEqual(kind("Copper Rain", 4000), "long")
        self.assertEqual(kind("Copper Rain", 0), "song")
        self.assertEqual(kind("Velmo Trask type beat"), "beat")
        self.assertEqual(kind("Velmo Trask - Copper Rain (Official Audio)"), "song")

    def test_versions_and_doubles(self):
        n = load("media-names")
        plain, live, new = (n.song_keys(t) for t in ("Copper Rain", "Copper Rain (Live)", "Copper Rain (2019 Remaster)"))
        self.assertEqual(plain[0], live[0])
        self.assertNotEqual(plain[1], live[1])
        self.assertEqual(plain, new)

    def test_strange_names_do_not_break_it(self):
        n, rng = load("media-names"), random.Random(5)
        signs = "()[]{}|-–—\"'“”「」&,;:/#.ft feat by x \u202e\u0301é日م🎵$*_0123456789" + "\udcff"
        for _ in range(3000):
            x = n.split("".join(rng.choice(signs) for _ in range(rng.randrange(60))))
            got = n.Names([]).read(x)
            n.kind(x, got, "x", 100)
            n.song_keys(got["title"])
        t = time.monotonic()
        n.Names([]).read(n.split("(" * 4000 + "a - b" * 400))
        self.assertLess(time.monotonic() - t, 5)


class OldFaults(Box):
    """What the mixes were before: forty songs, one artist after the other, a song beside its double, small genres of their own."""

    def test_mixes_of_the_listing(self):
        n = 0
        for a in range(24):
            who = word(a) + " " + word(a + 7)
            self.genres({who.casefold(): "Hip-Hop" if a < 12 else "Rock" if a < 23 else "Metal"})
            for t in range(12 if a < 23 else 6):
                d = os.path.join(self.music, "NYXUS Keeps", who, "One")
                os.makedirs(d, exist_ok=True)
                with open(os.path.join(d, f"{word(5000 + a * 53 + t)} {word(t)}.mp3"), "wb") as f:
                    f.write(b"\0" * (300 + n))
                n += 1
        got = self.ask("list")
        mixes = {m["name"]: m for m in got["autoMixesList"]}
        hip = mixes["Auto · Hip-Hop"]
        self.assertGreaterEqual(hip["count"], 66, "144 songs by 12 people are there")
        self.assertIn("Auto · Rock & Metal", mixes)
        self.assertNotIn("Auto · Metal", mixes)
        artist = {t["path"]: t["artist"] for t in got["tracks"]}
        for m in mixes.values():
            for i, p in enumerate(m["paths"]):
                self.assertNotIn(artist[p], [artist[q] for q in m["paths"][i + 1:i + 6]], m["name"])
        self.assertTrue(all(os.path.exists(os.path.join(self.data, "mixes", f"{m}.m3u8")) for m in ("Auto · Hip-Hop", "Auto · Rock & Metal")))


class Mixes(Box):
    def big(self):
        now = 1_780_000_000
        songs = self.crowd(30, 12, "Hip-Hop") + self.crowd(14, 9, "Rock", start=100) + self.crowd(6, 6, "Metal", start=200) + self.crowd(20, 6, start=300)
        self.library(songs)
        return [now], [p for p, _ in songs]

    def test_rules(self):
        now, paths = self.big()
        self.put(self.data + "/stats.json", {p: {"loved": True} for p in paths[::11]})
        ask = self.inside(now)
        self.assertEqual(ask("refresh", "quick")["state"], "ready")
        who, cards = self.space(), ask("mixes")
        self.assertEqual(cards["state"], "ready")
        rows = {m["id"]: m for m in cards["rows"]}
        self.assertEqual(rows["genre-Hip-Hop"]["count"], 100)
        self.assertEqual(rows["genre-Rock+Metal"]["name"], "Rock & Metal")
        self.assertIn("surprise", rows)
        self.assertEqual(sum(i.startswith("artist-") for i in rows), 6)
        for i, m in rows.items():
            full = ask("mix", "show", i)
            self.good_mix(full["paths"], who)
            self.assertEqual(m["count"], len(full["paths"]))
            self.assertTrue(m["line"])
            self.assertLessEqual(m["count"], 100)
        you = ask("mix", "show", "foryou")["rows"]
        self.assertTrue(15 <= sum(not r["loved"] for r in you) * 100 // len(you), "one in five was never heard")
        metal = ask("mix", "show", "genre-Rock+Metal")["rows"]
        self.assertEqual({r["genre"] for r in metal}, {"Rock", "Metal"}, "both that are named are in it, and nothing else")
        self.assertTrue(all(w["say"] for w in cards["wait"]))

    def test_same_all_day_new_in_the_morning(self):
        now, _ = self.big()
        ask = self.inside(now)
        ask("refresh", "quick")
        first = self.get(self.data + "/mixes-today.json")
        now[0] += 3 * 3600
        ask("refresh", "quick")
        self.assertEqual(self.get(self.data + "/mixes-today.json"), first)
        now[0] += DAY
        ask("refresh", "quick")
        second = self.get(self.data + "/mixes-today.json")
        old = {m["id"]: m["paths"] for m in first["mixes"]}
        for m in second["mixes"]:
            if m["id"] in old:
                self.assertNotEqual(m["paths"], old[m["id"]])
                again = sum(p in set(old[m["id"]]) for p in m["paths"][:30])
                self.assertEqual(again, min(30, len(m["paths"])) - m["freshHead"])
        self.assertEqual(next(m for m in second["mixes"] if m["id"] == "genre-Hip-Hop")["freshHead"], 30)

    def test_clock_back(self):
        now, _ = self.big()
        ask = self.inside(now)
        ask("refresh", "quick")
        first = self.get(self.data + "/mixes-today.json")
        now[0] -= 20 * 3600
        ask("refresh", "quick")
        self.assertEqual(self.get(self.data + "/mixes-today.json"), first, "an hour or a day back is no new day")
        now[0] -= 40 * DAY
        self.assertEqual(ask("mixes")["state"], "old")
        ask("refresh", "quick")
        self.assertNotEqual(self.get(self.data + "/mixes-today.json")["day"], first["day"])
        self.assertEqual(ask("mixes")["state"], "ready")

    def test_a_night_is_one_day(self):
        now, _ = self.big()
        now[0] = 1_780_012_800 - 1_780_012_800 % DAY + 23 * 3600
        ask = self.inside(now)
        ask("refresh", "quick")
        now[0] += 3 * 3600
        self.assertEqual(ask("mixes")["state"], "ready", "2:00 AM still belongs to the evening")
        now[0] += 3 * 3600
        self.assertEqual(ask("mixes")["state"], "old")

    def test_again_and_keep(self):
        now, _ = self.big()
        ask = self.inside(now)
        ask("refresh", "quick")
        a = ask("mix", "show", "genre-Hip-Hop")
        kept = ask("mix", "keep", "genre-Hip-Hop")
        self.assertEqual((kept["ok"], kept["already"], kept["count"]), (True, False, 100))
        self.assertEqual(ask("mix", "keep", "genre-Hip-Hop")["name"], kept["name"], "the same mix is kept once")
        b = ask("mix", "again", "genre-Hip-Hop")
        self.assertEqual(b["count"], 100)
        self.assertFalse(set(a["paths"]) & set(b["paths"][:30]))
        self.good_mix(b["paths"], self.space())
        self.assertEqual(ask("mix", "show", "genre-Hip-Hop")["paths"], b["paths"])
        listed = self.ask("list", "--auto-mixes=on")
        self.assertEqual(next(p for p in listed["playlists"] if p["name"] == kept["name"])["paths"], a["paths"], "a kept mix does not change")
        self.assertEqual(ask("mix", "again", "nothing")["ok"], False)

    def test_size(self):
        now, _ = self.big()
        ask = self.inside(now)
        for want in (50, 150):
            self.put(self.conf + "/settings.json", {"app_media_mix_size": want})
            ask("refresh", "quick")
            self.assertEqual({m["id"]: m["count"] for m in ask("mixes")["rows"]}["surprise"], want)
        self.put(self.conf + "/settings.json", {"app_media_mix_size": "many"})
        self.assertTrue(ask("mixes")["refresh"])

    def test_doubles_skips_and_no_music(self):
        songs = self.crowd(20, 8, "Pop")
        first = os.path.basename(songs[0][0])
        twin, rec = self.song(first.replace("(Official Audio)", "(Official Video)").replace("[0", "[9"))
        talk = [self.song(f"How to mend a bicycle tyre at home part {i} [{i:011d}].mp3") for i in range(9)]
        self.library(songs + [(twin, rec)] + talk)
        said = songs[5][0]
        self.put(self.data + "/stats.json", {songs[9][0]: {"skips": 5}})
        ask = self.inside([1_780_000_000])
        self.assertTrue(ask("music", "off", said)["ok"])
        ask("refresh", "quick")
        skipped = 0
        for i in range(12):
            m = ask("mix", "again", "genre-Pop")
            self.assertNotIn(twin, m["paths"], "of two files of one song only the better one")
            self.assertNotIn(said, m["paths"])
            self.assertFalse({p for p, _ in talk} & set(m["paths"]))
            skipped += songs[9][0] in m["paths"][:40]
        self.assertLessEqual(skipped, 4, "a song that is skipped comes less often")
        rows = ask("songs", "notmusic")
        self.assertEqual(rows["total"], 10, "it is still in the library, and can be found")
        self.assertTrue(ask("music", "auto", said)["ok"])
        self.assertEqual(ask("songs", "notmusic")["total"], 9)

    def test_small_genre_says_its_number(self):
        self.library(self.crowd(8, 3, "Jazz"))
        ask = self.inside([1_780_000_000])
        ask("refresh", "quick")
        m = next(m for m in ask("mixes")["rows"] if m["id"].startswith("genre-"))
        self.assertLessEqual(m["count"], 24)
        self.assertEqual((m["wanted"], m["nums"]["n"]), (100, 24))
        self.assertTrue(all(r["genre"] == "Jazz" for r in ask("mix", "show", m["id"])["rows"]))

    def test_time_of_day(self):
        now, paths = self.big()
        noon = now[0] - now[0] % DAY + 12 * 3600
        lines = [json.dumps({"t": noon - (i // 10 + 1) * DAY + i, "path": paths[i % 60], "secs": 200}) for i in range(45)]
        self.put(self.data + "/history.jsonl", "\n".join(lines) + "\n")
        now[0] = noon
        ask = self.inside(now)
        ask("refresh", "quick")
        c = ask("mixes")
        m = next(m for m in c["rows"] if m["id"] == "time-afternoon")
        self.assertTrue(m["now"])
        self.assertEqual({w["id"]: w.get("have") for w in c["wait"]}["time-morning"], 0)

    def test_switched_off(self):
        self.big()
        self.put(self.conf + "/settings.json", {"app_media_auto_mixes": False})
        self.assertEqual(self.ask("refresh", "quick")["mixes"]["state"], "none")
        got = self.ask("mixes")
        self.assertTrue(got["off"])
        self.assertFalse(os.path.exists(self.data + "/mixes-today.json"))


class OwnThings(Box):
    """Hearts, plays and playlists from the older places, once, and nothing lost."""

    def setUp(self):
        super().setUp()
        self.songs = self.crowd(6, 4, "Pop")
        self.p = [p for p, _ in self.songs]
        self.library(self.songs)
        con = sqlite3.connect(self.data + "/library.db")
        con.executescript("CREATE TABLE loved(path TEXT PRIMARY KEY, loved_at INTEGER); CREATE TABLE plays(path TEXT, played_at INTEGER);"
                          "CREATE TABLE playlists(id INTEGER PRIMARY KEY, name TEXT, created_at INTEGER); CREATE TABLE playlist_items(playlist_id INT, pos INT, path TEXT);")
        con.execute("INSERT INTO loved VALUES(?,?)", (self.p[0], 1_770_000_000))
        con.executemany("INSERT INTO plays VALUES(?,?)", [(self.p[1], 1_770_000_000 + i * 1000) for i in range(3)])
        con.execute("INSERT INTO playlists VALUES(1,'Road',1)")
        con.executemany("INSERT INTO playlist_items VALUES(1,?,?)", enumerate(self.p[:3]))
        con.commit()
        con.close()
        self.phone = {"rev": 1, "data": {"v": 1, "favs": {self.p[2]: {"on": True, "at": 1_770_000_500_000}}, "hist": [
            {"path": self.p[3], "at": 1_770_100_000_000}, {"path": self.p[1], "at": 1_770_000_020_000}],
            "pls": {"x": {"id": "x", "name": "Phone list", "tracks": self.p[3:6]}, "y": {"id": "y", "name": "Gone", "tracks": self.p[:1], "deleted": True}}}}
        self.put(self.data + "/phone-music.json", self.phone)
        self.put(self.conf + "/media.json", {"loved": [self.p[4]], "volume": 60})
        self.put(self.data + "/stats.json", {self.p[5]: {"loved": True, "rating": 4, "plays": 2}})

    def stats(self):
        return self.get(self.data + "/stats.json")

    def history(self):
        with open(self.data + "/history.jsonl") as f:
            return [json.loads(x) for x in f]

    def test_once(self):
        got = self.ask("refresh", "quick")["takeover"]
        self.assertEqual((got["hearts"], got["plays"], got["playlists"], got["unread"]), (3, 4, 2, []))
        st = self.stats()
        self.assertEqual([bool(st.get(p, {}).get("loved")) for p in self.p[:6]], [True, False, True, False, True, True])
        self.assertEqual((st[self.p[1]]["plays"], st[self.p[3]]["plays"], st[self.p[5]]["plays"], st[self.p[5]]["rating"]), (3, 1, 2, 4))
        self.assertEqual(len(self.history()), 4, "the same listen in both places is one")
        for _ in range(2):
            again = self.ask("refresh", "quick")["takeover"]
            self.assertEqual((again["hearts"], again["plays"], again["playlists"]), (0, 0, 0))
        self.assertEqual(self.stats(), st)
        self.assertEqual(sorted(p["name"] for p in self.ask("list")["playlists"]), ["Phone list", "Road"])
        self.assertEqual(self.get(self.conf + "/media.json")["volume"], 60)

    def test_later_hearts_and_taken_off(self):
        self.ask("refresh", "quick")
        self.ask("love", "off", self.p[2])
        self.ask("refresh", "quick")
        self.assertFalse(self.stats().get(self.p[2], {}).get("loved"), "taken off here, it does not come back")
        self.phone["data"]["favs"].update({self.p[2]: {"on": True, "at": 1_790_000_000_000}, self.p[7]: {"on": True, "at": 1_790_000_000_000}})
        self.phone["data"]["hist"].append({"path": self.p[8], "at": 1_790_000_000_000})
        self.put(self.data + "/phone-music.json", self.phone)
        got = self.ask("refresh", "quick")["takeover"]
        self.assertEqual((got["hearts"], got["plays"]), (2, 1))
        self.phone["data"]["favs"][self.p[7]] = {"on": False, "at": 1_790_000_100_000}
        self.put(self.data + "/phone-music.json", self.phone)
        self.ask("refresh", "quick")
        self.assertFalse(self.stats().get(self.p[7], {}).get("loved"))

    def test_stopped_in_the_middle(self):
        """The history was written and the counts were not: the next run counts them, and writes no line twice."""
        before = self.text(self.data + "/stats.json")
        self.ask("refresh", "quick")
        want = self.stats()
        self.put(self.data + "/stats.json", before)
        self.ask("refresh", "quick")
        self.assertEqual(len(self.history()), 4)
        self.assertEqual({p: e.get("plays") for p, e in self.stats().items() if p != "__taken"}, {p: e.get("plays") for p, e in want.items() if p != "__taken"})

    def test_a_source_that_does_not_read(self):
        self.put(self.data + "/phone-music.json", "{\"rev\": 1, \"da")
        self.put(self.data + "/library.db", "this is no database at all, only some text that stands where one was")
        got = self.ask("refresh", "quick")["takeover"]
        self.assertEqual({x["from"] for x in got["unread"]}, {"player", "phone"})
        self.assertNotIn("phone", self.stats()["__taken"], "it is not marked as taken")
        self.put(self.data + "/phone-music.json", self.phone)
        self.assertEqual(self.ask("refresh", "quick")["takeover"]["plays"], 2)

    def test_the_listening_page_says_no_zero_seconds(self):
        self.ask("refresh", "quick")
        h = self.ask("heard")
        self.assertEqual((h["ok"], h["untimed"], h["total"]), (True, 4, 0))

    def test_a_heart_has_a_time(self):
        self.ask("love", "on", self.p[9])
        self.ask("love", "on", self.p[10])
        self.assertEqual(self.stats()[self.p[9]], {"loved": True}, "a heart looks as it did before")
        self.ask("refresh", "quick")
        got = self.ask("songs", "liked")
        self.assertEqual(set(r["path"] for r in got["rows"][:2]), {self.p[9], self.p[10]})
        self.assertTrue(all(r["loved"] for r in got["rows"]))


class Answers(Box):
    def test_nothing_there_yet(self):
        """No music at all: every part says so, none says 0 as if it had counted."""
        h = self.ask("home")
        self.assertEqual({h[k]["state"] for k in ("mixes", "recent", "top", "library")}, {"wait"})
        self.assertTrue(h["refresh"])
        self.assertEqual((h["liked"]["state"], h["played"]["state"], h["continue"]["state"]), ("none", "none", "none"))
        got = self.ask("refresh")
        self.assertEqual((got["ok"], got["songs"]), (True, 0))
        h = self.ask("home")
        self.assertEqual({h[k]["state"] for k in ("recent", "liked", "played")}, {"none"})
        self.assertTrue(all(h[k]["say"] for k in ("recent", "liked", "played")))
        self.assertEqual(self.ask("upnext")["state"], "none")
        self.assertEqual(self.ask("top", "week")["state"], "wait")

    def test_one_song(self):
        self.library([self.song("Velmo Trask - Copper Rain (Official Audio) [aB3_-xYz012].mp3")])
        self.assertEqual(self.ask("refresh", "quick")["songs"], 1)
        r = self.ask("songs", "recent")["rows"]
        self.assertEqual((len(r), r[0]["artist"], r[0]["title"]), (1, "Velmo Trask", "Copper Rain"))
        self.assertEqual(self.ask("mixes")["rows"], [])

    def test_correction_wins_and_stays(self):
        p, rec = self.song("Copper Rain - something else entirely [aB3_-xYz012].mp3")
        self.library([(p, rec)] + self.crowd(3, 4))
        self.ask("refresh", "quick")
        n = self.ask("name", p)
        self.assertEqual((n["sure"], n["artist"], n["title"]), (False, "", "Copper Rain - something else entirely"))
        self.assertTrue(n["offer"])
        self.ask("edit", p, json.dumps({"artist": "Velmo Trask", "title": "Copper Rain"}))
        for _ in range(2):
            row = self.ask("rows", p)["rows"][0]
            self.assertEqual((row["artist"], row["title"], row["sure"]), ("Velmo Trask", "Copper Rain", True))
            self.ask("refresh", "quick")
        self.assertEqual(self.ask("name", p)["how"], "hand")
        self.assertEqual(self.ask("songs", "artist", "velmo trask")["total"], 1)
        self.ask("edit", p, json.dumps({"artist": "", "title": ""}))
        self.assertFalse(self.ask("rows", p)["rows"][0]["sure"])

    def test_top_artists(self):
        songs = self.crowd(5, 4)
        kept = [self.song(f"{word(900 + i)} {word(3)}.flac", folder=f"NYXUS Keeps/{word(700)} Band/One") for i in range(3)]
        self.library(songs + kept)
        self.ask("refresh", "quick")
        t = self.ask("top", "week")
        self.assertEqual((t["state"], t["basis"], t["rows"][0]["kept"]), ("ready", "kept", 3))
        self.assertIn("kept", t["say"])
        now = int(time.time())
        lines = [{"t": now - 100 * i, "path": songs[i * 4][0], "secs": 100} for i in range(5)] + [{"t": now - 50, "path": songs[4][0], "secs": 9}, {"t": now - 20 * DAY, "path": songs[8][0], "secs": 9}]
        self.put(self.data + "/history.jsonl", "".join(json.dumps(x) + "\n" for x in lines))
        t = self.ask("top", "week")
        self.assertEqual((t["basis"], t["total"], t["rows"][0]["plays"], t["rows"][0]["artist"]), ("plays", 6, 2, word(1) + " " + word(8)))
        self.assertEqual(self.ask("top", "month")["total"], 7)

    def test_damaged_files(self):
        self.library(self.crowd(12, 10, "Pop"))
        self.ask("refresh", "quick")
        good = self.text(self.data + "/mixes-today.json")
        self.put(self.cache + "/media-index.db", "not a database")
        h = self.ask("home")
        self.assertEqual((h["recent"]["state"], h["refresh"]), ("wait", True))
        self.ask("refresh", "quick")
        self.assertEqual(self.ask("home")["recent"]["state"], "ready")
        self.put(self.data + "/history.jsonl", "nothing\nof this\n")
        self.assertEqual(self.ask("home")["played"]["state"], "unread")
        self.assertEqual(self.ask("top", "week")["state"], "unread")
        os.unlink(self.data + "/history.jsonl")
        self.put(self.data + "/session.json", "{")
        self.assertEqual(self.ask("home")["continue"]["state"], "unread")
        self.assertEqual(self.ask("upnext")["state"], "unread")
        for f in os.listdir(self.data):
            if f.startswith("mixes-today.json"):
                os.unlink(os.path.join(self.data, f))
        self.put(self.data + "/mixes-today.json", good[:len(good) // 2])
        self.assertEqual(self.ask("mixes")["state"], "unread")
        self.ask("refresh", "quick")
        self.assertEqual(self.ask("mixes")["state"], "ready")

    @unittest.skipIf(os.geteuid() == 0, "root reads everything")
    def test_marks_that_can_not_be_opened(self):
        songs = self.crowd(6, 5, "Pop")
        self.library(songs)
        self.ask("refresh", "quick")
        before = self.text(self.data + "/mixes-today.json")
        self.put(self.data + "/stats.json", {songs[0][0]: {"loved": True}})
        os.chmod(self.data + "/stats.json", 0)
        self.addCleanup(os.chmod, self.data + "/stats.json", 0o600)
        h = self.ask("home")
        self.assertEqual(h["liked"]["state"], "unread")
        self.assertIsNone(h["recent"]["rows"][0]["loved"])
        self.assertFalse(self.ask("refresh", "quick")["ok"])
        self.assertEqual(self.text(self.data + "/mixes-today.json"), before)

    def test_the_drive_is_away(self):
        far = os.path.join(self.tmp, "drive")
        os.makedirs(far)
        self.put(self.conf + "/media.json", {"folders": [far]})
        with open(os.path.join(far, "Velmo Trask - Copper Rain.mp3"), "wb") as f:
            f.write(b"\0" * 300)
        self.assertEqual(self.ask("refresh")["songs"], 1)
        lib = self.text(self.data + "/library.json")
        os.rename(far, far + "2")
        got = self.ask("refresh")
        self.assertEqual((got["state"], got["songs"]), ("old", 1))
        os.makedirs(far)                                 # the place is there, and nothing is mounted on it
        self.assertEqual((self.ask("refresh")["state"], self.text(self.data + "/library.json")), ("old", lib))
        self.assertEqual(self.ask("home")["library"]["state"], "old")

    def test_library_reads_and_writes_nothing(self):
        gone = os.path.join(self.tmp, "away")
        self.put(self.conf + "/media.json", {"folders": [self.music, gone]})
        self.library(self.crowd(4, 5, "Pop") + [(gone + "/a.mp3", {"size": 7, "duration": 0, "title": "a", "artist": ""})])
        self.ask("refresh", "quick")

        def state():
            return {os.path.join(d, f): os.stat(os.path.join(d, f)).st_mtime_ns for d, _, fs in os.walk(self.home) for f in fs if not f.endswith(".lock")}
        before = state()
        got = self.ask("library")
        self.assertEqual(state(), before)
        a, b = got["folders"]
        self.assertEqual((a["songs"], a["there"], b["songs"], b["there"], b["bytes"]), (20, True, 1, False, 7))
        self.assertEqual((got["songs"], got["unknownLengths"], got["names"]["artists"], got["names"]["withGenre"], got["state"]), (21, 1, 4, 4, "old"))
        os.unlink(self.data + "/library.json")
        self.put(self.data + "/library.json", "{{{")
        got = self.ask("library")
        self.assertEqual(got["state"], "unread")
        self.assertNotIn("songs", got)

    def test_brain_missing(self):
        """A half-installed app still plays and lists; what is missing is said."""
        tree = os.path.join(self.tmp, "t")
        os.makedirs(tree)
        for f in ("media-io.py", "nyxus_safe.py"):
            shutil.copy(os.path.join(TREE, f), tree)
        with open(os.path.join(self.music, "a.mp3"), "wb") as f:
            f.write(b"\0" * 300)
        for args, ok in ((("list",), None), (("home",), False)):
            r = subprocess.run([sys.executable, "-I", "-B", tree + "/media-io.py", *args], capture_output=True, text=True, env=self.env, timeout=60)
            j = json.loads(r.stdout)
            self.assertEqual(j.get("ok"), ok)
            if ok is None:
                self.assertEqual((j["trackCount"], j["autoMixesList"]), (1, []))
            else:
                self.assertIn("media-brain.py", j["error"])

    def test_odd_file_names(self):
        odd = [os.fsdecode(b"\xff\xfe bad bytes.mp3"), "x" * 240 + ".mp3", "'; DROP TABLE songs; --.mp3", "東京 - 雨.mp3", ".mp3", "%s {n} \\.mp3"]
        for f in odd:
            with open(os.path.join(self.music, f), "wb") as h:
                h.write(b"\0" * 300)
        self.assertEqual(self.ask("refresh")["songs"], 5, "a file that is only an ending has no ending")
        rows = self.ask("songs", "recent")["rows"]
        self.assertEqual({r["path"] for r in rows}, {os.path.join(self.music, f) for f in odd if f != ".mp3"})
        self.assertTrue(self.ask("list")["autoMixesList"])

    def test_covers(self):
        try:
            from PIL import Image
        except ImportError:
            self.skipTest("no Pillow here")
        art, bad = self.cache + "/a.png", self.cache + "/b.jpg"
        Image.new("RGB", (900, 900), (20, 90, 200)).save(art)
        self.put(bad, "no picture")
        songs = [self.song("A - b.mp3", art=art), self.song("C - d.mp3", art=bad), self.song("E - f.mp3")]
        self.library(songs)
        self.ask("refresh", "quick")
        p = [x for x, _ in songs]
        got = self.ask("covers", "100", *p)
        self.assertEqual((got["px"], got["todo"], got["covers"][p[0]], got["covers"][p[2]]["file"]), (128, 2, {"file": art, "made": False}, ""))
        got = self.ask("covers", "100", "make", *p)
        self.assertTrue(got["covers"][p[0]]["made"])
        with Image.open(got["covers"][p[0]]["file"]) as im:
            self.assertEqual(im.size, (128, 128))
        self.assertEqual(got["covers"][p[1]], {"file": bad, "made": False}, "a picture that does not open stays as it is")

    def test_more_like_this(self):
        a, b = self.crowd(8, 6, "Pop"), self.crowd(8, 6, "Jazz", start=50)
        self.library(a + b)
        self.ask("refresh", "quick")
        got = self.ask("more", a[0][0], "n=20")
        self.assertEqual({r["genre"] for r in got["rows"]}, {"Pop"})
        self.assertNotIn(a[0][0], got["paths"])


class Player(threading.Thread):
    """Answers on a socket: `reply(line)` gives the answer to one line, or None to say nothing."""

    def __init__(self, path, reply, once):
        super().__init__(daemon=True)
        self.s, self.reply, self.once = socket.socket(socket.AF_UNIX), reply, once
        self.seen = []
        self.s.bind(path)
        self.s.listen(64)
        self.start()

    def run(self):
        while True:
            try:
                c, _ = self.s.accept()
            except OSError:
                return
            threading.Thread(target=self.one, args=(c,), daemon=True).start()

    def one(self, c):
        buf = b""
        while True:
            try:
                got = c.recv(65536)
            except OSError:
                break
            if not got:
                break
            buf += got
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                self.seen.append(line.decode())
                r = self.reply(line.decode())
                if r is not None:
                    try:
                        c.sendall(r.encode() + b"\n")
                    except OSError:
                        break
        c.close()


class UpNext(Box):
    def player(self, props):
        def reply(line):
            m = json.loads(line)
            name = m["command"][1] if len(m["command"]) > 1 else ""
            return None if name in props.get("silent", ()) else json.dumps({"request_id": m.get("request_id"), "error": "success", "data": props.get(name)})
        p = Player(self.cache + "/media.sock", reply, False)
        self.addCleanup(p.s.close)
        return p

    def test_queue(self):
        songs = self.crowd(5, 4, "Pop")
        self.library(songs)
        self.ask("refresh", "quick")
        p = [x for x, _ in songs]
        self.ask("love", "on", p[3])
        queue = p[:6] + ["/nowhere/Else.mp3"]
        self.player({"playlist-pos": 2, "playlist": [{"filename": x, "id": i + 1} for i, x in enumerate(queue)], "pid": 77, "time-pos": 50, "duration": 200, "pause": False,
                     "loop-playlist": False, "loop-file": False})
        self.put(self.cache + "/media-source.json", {"kind": "mix", "id": "foryou", "name": "For you"})
        got = self.ask("upnext", "n=2")
        self.assertEqual((got["state"], got["index"], got["total"], got["left"], got["leftSecs"], got["unknownLengths"]), ("ready", 2, 7, 4, 750, 1))
        self.assertEqual((got["current"]["path"], got["next"]["path"], got["next"]["loved"], got["source"]["name"]), (p[2], p[3], True, "For you"))
        self.assertEqual([(r["place"], r["id"]) for r in got["rows"]], [(3, "77.4"), (4, "77.5")])
        self.assertEqual(self.ask("upnext", "from=0")["rows"][6]["title"], "Else")

    def test_a_player_without_an_answer_has_no_empty_queue(self):
        self.player({"playlist-pos": 0, "silent": ("playlist",)})
        got = self.ask("upnext")
        self.assertEqual((got["state"], got["busy"]), ("unread", True))
        self.assertNotIn("rows", got)

    def test_player_killed(self):
        songs = self.crowd(3, 4)
        self.library(songs)
        self.put(self.data + "/session.json", {"paths": [p for p, _ in songs], "index": 1, "pos": 12.5})
        s = socket.socket(socket.AF_UNIX)
        s.bind(self.cache + "/media.sock")               # the socket is there and nobody listens
        s.close()
        got = self.ask("upnext")
        self.assertEqual((got["state"], got["alive"], got["index"], got["left"], got["pos"]), ("ready", False, 1, 10, 12.5))
        c = self.ask("home")["continue"]
        self.assertEqual((c["state"], c["song"]["path"]), ("ready", songs[1][0]))


class Equalizer(Box):
    OWN = [4, 3, 2, 1, 0, 0, 1, 2, 3, 4]

    def setUp(self):
        super().setUp()
        self.put(self.conf + "/media.json", {"eq_preset": "Evening", "eq_bands": self.OWN, "eq_bass": 0, "eq_enabled": True, "eq_user_presets": {"Evening": self.OWN, "Broken": [1, 2]}})

    def cfg(self):
        return self.get(self.conf + "/media.json")

    def easy(self, values=None, loaded="nyxus-media-eq", silent=False):
        """A stand-in for Easy Effects: it keeps what is set, and answers what is asked."""
        v = dict(values or {})

        def reply(line):
            if silent:
                return None
            if line.startswith("set_property:"):
                v.__setitem__(*line.split(":", 1)[1].rsplit(":", 1))
                return None
            if line.startswith("get_property:"):
                return v.get(line.split(":", 1)[1], "error_no_property")
            return loaded if line == "get_last_loaded_preset:output" else None
        p = Player(self.run_ + "/EasyEffectsServer", reply, True)
        self.addCleanup(p.s.close)
        return v, p

    def bands(self, gains, head):
        f = [31, 50, 80, 125, 250, 500, 2000, 4000, 8000, 16000]
        o = "output:equalizer:0:"
        return {o + "bypass": "false", o + "inputGain": str(head), **{f"{o}left:band{i}Gain": str(g) for i, g in enumerate(gains)}, **{f"{o}left:band{i}Frequency": str(x) for i, x in enumerate(f)},
                "output:bass_enhancer:0:bypass": "true", "output:limiter:0:bypass": "false", "output:limiter:0:threshold": "-1.0"}

    def test_own_presets_are_offered(self):
        got = self.ask("eq-get")
        self.assertIn("Evening", got["presets"])
        self.assertNotIn("Broken", got["presets"])
        self.assertEqual([(p["name"], p["bands"]) for p in got["presetList"] if p["own"]], [("Evening", [float(x) for x in self.OWN])])
        self.assertEqual((got["preset"], got["based_on"], got["changed"], got["saved"]["preset"]), ("Evening", "Evening", False, "Evening"))
        for old in ("enabled", "bands", "bass", "enh", "headroom", "limiterGain", "protected", "freqs", "labels", "presetBass", "applied", "onPlayer"):
            self.assertIn(old, got)

    def test_by_hand_and_back(self):
        moved = [5] + self.OWN[1:]
        for _ in range(2):                               # two bands in a row: it still came from the same one
            got = self.ask("eq-set", json.dumps({"preset": "Custom", "bands": moved}))
            self.assertEqual((got["preset"], got["based_on"], got["changed"]), ("Custom", "Evening", True))
            moved = [6] + moved[1:]
        self.assertEqual(self.ask("eq-get")["based_on"], "Evening")
        got = self.ask("eq-set", json.dumps({"back": True}))
        self.assertEqual((got["ok"], got["preset"], got["changed"], got["bands"]), (True, "Evening", False, [float(x) for x in self.OWN]))
        self.assertEqual(self.cfg()["eq_user_presets"], {"Evening": self.OWN, "Broken": [1, 2]}, "own presets stay as they are")
        got = self.ask("eq-set", json.dumps({"preset": "Bass Max", "applyPreset": True}))
        self.assertEqual((got["based_on"], got["changed"], got["bass"]), ("Bass Max", False, 75))
        self.assertTrue(self.ask("eq-set", json.dumps({"preset": "Bass Max", "bands": got["bands"], "bass": 20}))["changed"])

    def test_saving_never_overwrites_unasked(self):
        new = [1] * 10
        got = self.ask("eq-preset", "save", "Evening", json.dumps({"bands": new}))
        self.assertEqual((got["ok"], got["exists"]), (False, True))
        self.assertEqual(self.cfg()["eq_user_presets"]["Evening"], self.OWN)
        self.assertFalse(self.ask("eq-preset", "save", "Deep Bass", "replace")["ok"])
        self.assertTrue(self.ask("eq-preset", "save", "Morning", json.dumps({"bands": new}))["ok"])
        self.assertTrue(self.ask("eq-preset", "save", "Evening", "replace", json.dumps({"bands": new}))["ok"])
        self.assertEqual((self.cfg()["eq_user_presets"]["Evening"], self.cfg()["eq_user_presets"]["Broken"]), (new, [1, 2]))

    def test_saved_is_not_heard(self):
        got = self.ask("eq-get")
        self.assertEqual((got["output"]["state"], got["loaded"]["state"], got["heard"]["state"], got["heard"]["same"]), ("unread", "none", "none", None))
        rules = self.home + "/.local/share/easyeffects/autoload/output/"
        self.put(rules + "a.json", {"device": "box_a", "device-profile": "phones", "preset-name": "one"})
        self.put(rules + "b.json", {"device": "box_a", "device-profile": "speaker", "preset-name": "two"})
        self.tool("pactl", "case \"$*\" in get-default-sink) echo box_a;; *) echo '[{\"name\":\"box_a\",\"description\":\"A box\",\"active_port\":\"speaker\"}]';; esac")
        v, _ = self.easy(self.bands([0] * 10, 0), loaded="two")
        got = self.ask("eq-get")
        self.assertEqual((got["output"]["name"], got["output"]["label"], got["rule"]["preset"]), ("box_a", "A box", "two"))
        self.assertEqual((got["loaded"]["preset"], got["loaded"]["ours"], got["heard"]["state"], got["heard"]["same"]), ("two", False, "ready", False))
        self.assertEqual(got["heard"]["bands"], [0.0] * 10)
        v.update(self.bands(self.OWN, -(max(self.OWN) + 1.0)))
        self.assertTrue(self.ask("eq-get")["heard"]["same"])
        v["output:equalizer:0:bypass"] = "true"
        self.assertFalse(self.ask("eq-get")["heard"]["same"])

    def test_no_answer_is_unread(self):
        self.easy(silent=True)
        got = self.ask("eq-get")
        self.assertEqual((got["loaded"]["state"], got["heard"]["state"], got["heard"]["same"]), ("unread", "unread", None))

    def test_headroom_and_limiter_stay(self):
        v, p = self.easy(self.bands([0] * 10, 0))
        for name in ("Evening", "Deep Bass", "Bass Max"):
            got = self.ask("eq-set", json.dumps({"preset": name, "applyPreset": True}))
            self.assertTrue(got["applied"])
            self.assertLessEqual(float(v["output:equalizer:0:inputGain"]), -max(float(v[f"output:equalizer:0:left:band{i}Gain"]) for i in range(10)) + 0.01)
            self.assertEqual(v["output:limiter:0:bypass"], "false")
            self.assertTrue(self.ask("eq-get")["heard"]["same"])


class AtOnce(Box):
    def test_two_calls_at_once(self):
        songs = self.crowd(12, 10, "Pop")
        self.library(songs)
        p = [x for x, _ in songs]
        self.ask("refresh", "quick")
        jobs = [["love", "on", p[i]] for i in range(12)] + [["refresh", "quick"]] * 4 + [["mix", "again", "genre-Pop"]] * 3 + [["mix", "keep", "surprise"]] * 3 + [["home"]] * 4 + [["music", "off", p[50]]]
        random.Random(3).shuffle(jobs)
        runs = [subprocess.Popen([sys.executable, "-I", "-B", os.path.join(TREE, "media-io.py"), *j], stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=self.env) for j in jobs]
        for j, r in zip(jobs, runs):
            out, err = r.communicate(timeout=200)
            self.assertEqual((r.returncode, err), (0, b""), j)
            json.loads(out)
        st = self.get(self.data + "/stats.json")
        self.assertEqual(sum(bool(e.get("loved")) for e in st.values()), 12)
        self.assertIs(st[p[50]]["music"], False)
        d = self.get(self.data + "/mixes-today.json")
        self.assertEqual(next(m for m in d["mixes"] if m["id"] == "genre-Pop")["gen"], 3)
        lists = [f for f in os.listdir(self.data + "/mixes") if f.startswith("Surprise me")]
        self.assertEqual(len(lists), 1, "kept three times at once, it is one playlist")
        self.assertEqual([f for f in os.listdir(self.data) + os.listdir(self.cache) if ".tmp" in f or "corrupt" in f], [])


class Thirty(Box):
    """30,000 songs: the first page under a second, and the memory it takes."""

    def test_speed(self):
        now = int(time.time())
        songs = self.crowd(1500, 16, "Hip-Hop", added=now - 5 * DAY) + self.crowd(400, 10, "Rock", start=2000) + [self.song(f"{word(i)} {word(i * 7 % 9000)} {word(i % 300)} [{i:011d}].mp3") for i in range(2000)]
        self.assertEqual(len(songs), 30000)
        self.library(songs)
        rng = random.Random(1)
        lines = "".join(json.dumps({"t": now - i * 900, "path": songs[rng.randrange(30000)][0], "secs": 200}) + "\n" for i in range(5000))
        self.put(self.data + "/history.jsonl", lines)
        t = time.monotonic()
        got = self.ask("refresh", "quick")
        whole = time.monotonic() - t
        self.assertEqual((got["songs"], got["mixes"]["state"]), (30000, "ready"))
        took = {}
        for a in (["home"], ["mixes"], ["top", "week"], ["songs", "recent", "n=100"], ["mix", "show", "surprise"], ["library"]):
            best = 99
            for _ in range(3):                           # the best of three: the machine may be busy with other work
                t = time.monotonic()
                self.ask(*a)
                best = min(best, time.monotonic() - t)
            took[" ".join(a)] = round(best, 2)
        peak = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss // 1024
        print(f"30,000 songs: refresh {whole:.1f} s, {took}, at most {peak} MB")
        self.assertLess(took["home"], 1.0)
        self.assertLess(max(took.values()), 2.0)
        self.assertLess(peak, 600)


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0]] + [a for a in sys.argv[1:] if not os.path.isdir(a)], verbosity=1)
