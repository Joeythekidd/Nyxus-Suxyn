#!/usr/bin/env python3
"""T-0279, Media: the real window, the real player (into nothing) and the real bridge to the session bus, in a sealed room.

What the owner met: Next on a queue of one song did nothing and said nothing; the first opening showed 0 songs for minutes although
the library was known; and the smaller faults of that evening. Each is walked through as a person does it.
Usage: python3 -I -B tests/test_t0279_media_window.py [the quickshell folder]          T279_PICS=<folder> keeps pictures"""
import atexit, json, os, pathlib, shutil, subprocess, sys, tempfile, wave

HERE = pathlib.Path(__file__).resolve().parent
QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 and os.path.isdir(sys.argv[1]) else HERE.parent).resolve()
sys.path.insert(0, str(HERE))
import t0265_room  # noqa: E402
PICS = os.environ.get("T279_PICS", "")
BAD = []


def ok(good, what, more=""):
    print(("  ok   " if good else "  FAIL ") + what + ("" if good or more == "" else ": " + str(more)[:400]))
    if not good: BAD.append(what)


def song(path, secs, **tags):
    """Silence of so many seconds; with tags (artist, title, album) as FLAC, whose tags the helper reads itself."""
    path.parent.mkdir(parents=True, exist_ok=True)
    if tags:
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "anullsrc=r=8000:cl=mono", "-t", str(secs)] + [x for k, v in tags.items() for x in ("-metadata", "%s=%s" % (k, v))] + [str(path)],
                       check=True, stdin=subprocess.DEVNULL)
        return str(path)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1); w.setsampwidth(1); w.setframerate(2000); w.writeframes(b"\x80" * 2000 * secs)
    return str(path)


# The drive is slow: whoever walks the music folder needs `walk` seconds for it. `look` counts meanwhile, as it does on such a drive.
PY = t0265_room.PY.replace("exec /usr/bin/python3", """w=$(cat "$ST/walk" 2>/dev/null || echo 0)
if [ "$w" != 0 ]; then case " $* " in
  *" look "*) for i in 1 2 3 4; do echo "{\\"read\\": $((i * 3111))}"; sleep "$(awk "BEGIN{print $w/4}")"; done ;;
  *" list "*) case " $* " in *" --known "*) ;; *) sleep "$w" ;; esac ;;
esac; fi
exec /usr/bin/python3""")


class Room(t0265_room.Room):
    def __init__(self, **kw):
        short = next(d for d in ("/tmp", "/run") if os.access(d, os.W_OK))        # the player's socket has a path of 107 letters at most
        was, os.environ["TMPDIR"] = os.environ.get("TMPDIR"), tempfile.mkdtemp(prefix="t9-", dir=short)
        self.short = pathlib.Path(os.environ["TMPDIR"])
        try:
            super().__init__(QS, app="Media", opened="Bus.mediaOpen = true", **kw)
        finally:
            os.environ.pop("TMPDIR") if was is None else os.environ.update(TMPDIR=was)
        (self.bin / "python3").write_text(PY)
        for t in ("mpv", "ffprobe", "ionice", "nice", "tar"):
            if os.path.exists("/usr/bin/" + t): (self.bin / t).symlink_to("/usr/bin/" + t)
        (self.bin / "notify-send").write_text('#!/bin/bash\nprintf "%s\\n" "${@: -1}" >> "$ST/words"\n')
        for t in ("pactl", "easyeffects"):
            (self.bin / t).write_text("#!/bin/sh\nexit 1\n"); (self.bin / t).chmod(0o755)
        self.music, self.data = self.home / "Music", self.home / ".local/share/nyxus/media"
        for d in (self.data, self.home / ".cache/nyxus"): d.mkdir(parents=True)
        addr = "unix:path=%s/bus" % self.run_dir
        self.env.update(NYXUS_MEDIA_AO="null", DBUS_SESSION_BUS_ADDRESS=addr)
        atexit.register(self.close)          # also when a statement here trips: no player stays behind
        self.bus = subprocess.Popen(["dbus-daemon", "--session", "--nofork", "--address=" + addr], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def list(self, *more):
        r = self.helper("media-io.py", "list", *more)
        assert r.returncode == 0, r.stderr
        return json.loads(r.stdout)

    def words(self):
        p = self.st / "words"
        return p.read_text().splitlines() if p.exists() else []

    def close(self):
        atexit.unregister(self.close)
        self.bus.kill(); self.bus.wait()
        for ent in os.listdir("/proc"):
            if ent.isdigit() and int(ent) != os.getpid():
                try:
                    if str(self.run_dir) + "/" in pathlib.Path("/proc", ent, "cmdline").read_bytes().decode("utf-8", "replace"): os.kill(int(ent), 9)
                except OSError: pass
        if not os.environ.get("T279_KEEP"): shutil.rmtree(self.short, ignore_errors=True)


def pic(name): return {"shot": os.path.join(PICS, name + ".png")} if PICS else {}


def looks(*sizes):
    """for the eye only, with T279_PICS: the main pages at each size"""
    return [{"n": "%s-%s" % (page, size), "js": "win.note = ''; win.go('%s')" % page, "hold": 1100, "size": size, **pic("%s-%s" % (page, size))}
            for size in sizes for page in ("home", "songs", "now", "queue", "sources")] if PICS else []


def finish(room, said, steps, what):
    ok(room.done() and len(said) == len(steps), "%s: every step is walked through (%d of %d)" % (what, len(said), len(steps)), room.log[-600:] if not said else "")
    errs = sorted({e.strip()[-200:] for e in room.errors() if "Media" in e or "JSERR" in e})
    ok(not errs, what + ": no error in a Media file", errs[:4])
    if os.environ.get("T279_LOG"): pathlib.Path(os.environ["T279_LOG"] + "-" + what.split()[0] + ".log").write_text(room.log)
    return lambda n: {"texts": [], "got": None, "met": False, "ms": 0, **said.get(n, {})}


def ends():
    room = Room()
    one = song(room.music / "Lone Harbor" / "Single" / "01 Only Song.flac", 120, artist="Lone Harbor", title="Only Song", album="Single")
    for a, t in (("Mira Lane", "Paper"), ("North Pier", "Season")):
        for i in range(1, 5): song(room.music / a / "Album" / ("%02d %s %d.flac" % (i, t, i)), 120, artist=a, title="%s %d" % (t, i), album="Album")
    room.list(); room.helper("media-io.py", "refresh")
    now = "win.curPath.split('/').pop().slice(3)"
    steps = [
        {"n": "artist", "until": "win.loaded && win.tracks.length === 9", "js": "win.openArtist('Lone Harbor')", "get": "(win.lib.artists || []).map(function (a) { return a.name; })"},
        {"n": "one", "js": "win.playCollection('artist', win.findNamed(win.lib.artists, 'Lone Harbor'), false)", "until": "win.viaIpc && win.isPlaying", "get": "[win.qrows.length, %s]" % now},
        {"n": "next", "js": "win.next()", "until": "%s !== 'Only Song.flac' && win.qrows.length === 9" % now, "most": 6000, "get": "[win.qrows.length, %s, win.isPlaying, win.note]" % now},
        {"n": "off", "js": "SettingsStore.setValue('app_media_keep_playing', false); win.playPaths([%s], 0, false)" % json.dumps(one), "until": "%s === 'Only Song.flac' && win.qrows.length === 1" % now},
        {"n": "last", "hold": 700, "js": "win.next()", "until": "win.note.length > 0", "most": 5000, "get": "[win.note, %s, win.isPlaying]" % now},
        {"n": "first", "js": "win.note = ''; win.prev()", "until": "win.note.length > 0", "most": 5000, "get": "[win.note, %s, win.isPlaying]" % now},
        {"n": "ended", "js": "win.seekTo(119.2)", "until": "win.ipc.idle === true && win.hasSession", "most": 9000, "get": "[win.note, %s, Math.round(win.posSec), win.isPlaying, win.shownTitle]" % now, **pic("ended")},
        {"n": "again", "js": "win.toggle()", "hold": 1500, "until": "win.viaIpc && win.isPlaying", "most": 6000, "get": "[%s, win.posSec]" % now},
        {"n": "switch", "js": "SettingsStore.setValue('app_media_keep_playing', true)", "hold": 1500},
        {"n": "on", "js": "win.seekTo(119.2)", "hold": 600, "until": "win.viaIpc && %s !== 'Only Song.flac'" % now, "most": 9000, "get": "[%s, win.isPlaying, win.qrows.length]" % now},
        {"n": "sleep", "js": "win.setSleep('queue', 0); win.playPaths([%s], 0, false)" % json.dumps(one), "hold": 1500, "until": "win.isPlaying && %s === 'Only Song.flac' && win.qrows.length === 1" % now},
        {"n": "asleep", "js": "win.seekTo(117)", "hold": 5500, "until": "true", "get": "[win.sleepMode, win.isPlaying, win.qrows.length]"},
    ]
    said = room.run(steps)
    at = finish(room, said, steps, "Ends of the queue")
    ok(at("one")["got"] == [1, "Only Song.flac"], "an artist with one song makes a queue of one", at("one")["got"])
    g = at("next")["got"]
    ok(at("next")["met"] and g[0] == 9 and g[2], "Next goes on with more of the library", g)
    ok(at("last")["got"] == ["That was the last song.", "Only Song.flac", True], "switched off, it says so and the song plays on", at("last")["got"])
    ok(at("first")["got"] == ["That is the first song.", "Only Song.flac", True], "Previous at the first song says so", at("first")["got"])
    ok(at("ended")["got"] == ["That was the last song.", "Only Song.flac", 0, False, "Only Song"], "the queue has ended: it says so, and the song stands ready from its start", at("ended")["got"])
    g = at("again")["got"]
    ok(at("again")["met"] and g[0] == "Only Song.flac" and g[1] < 6, "play starts it from the beginning", g)
    g = at("on")["got"]
    ok(at("on")["met"] and g[1] and g[2] == 9, "switched on, it goes on by itself", g)
    ok(at("asleep")["got"] == ["", False, 1], "the sleep timer for the end of Up Next: it stays quiet", at("asleep")["got"])
    room.close()


def early():
    room = Room()
    for i in range(12): song(room.music / ("Artist %d" % (i % 4)) / "Album" / ("Known %02d.wav" % i), 30)
    room.list()
    (room.st / "walk").write_text("8")
    new = song(room.st / "New One.wav", 30)
    steps = [
        {"n": "known", "until": "win.tracks.length === 12", "most": 6000, "get": "[win.tracks.length, win.shown, win.subtitleText]", **pic("reading")},
        {"n": "count", "until": "win.looking && win.lookedAt === 6222", "most": 9000, "get": "win.subtitleText"},
        {"n": "plays", "js": "win.playPaths([win.tracks[0].path], 0, false)", "until": "win.isPlaying", "most": 6000, "get": "win.looking"},
        {"n": "new", "sh": "mkdir -p '%s/New Artist/A'; cp '%s' '%s/New Artist/A/'" % (room.music, new, room.music), "until": "win.tracks.length === 13", "most": 15000, "get": "[win.tracks.length, win.looking]"},
    ]
    said = room.run(steps)
    at = finish(room, said, steps, "First opening")
    ok(at("known")["met"] and at("known")["ms"] < 5000, "the songs known from the last time are there while the slow drive is read", (at("known")["ms"], at("known")["got"]))
    ok(at("count")["met"] and at("count")["got"] == "12 songs  ·  Reading your music: 6,222 songs", "and it says so, with a count", at("count")["got"])
    ok(at("plays")["got"] is True, "a song can be played meanwhile")
    ok(at("new")["got"] == [13, False], "what was found is listed at the end", at("new")["got"])
    room.close()
    room = Room()
    for i in range(3): song(room.music / "Artist" / "Album" / ("New %d.wav" % i), 30)
    (room.st / "walk").write_text("6")
    steps = [{"n": "none", "until": "win.looking && win.lookedAt === 3111", "most": 8000, "get": "[win.shown, win.lookWords]", **pic("first-reading")},
             {"n": "all", "until": "win.tracks.length === 3", "most": 15000, "get": "win.shown"}]
    said = room.run(steps)
    at = finish(room, said, steps, "Very first")
    ok(at("none")["got"] == [False, "Reading your music: 3,111 songs"] and "Reading your music: 3,111 songs" in at("none")["texts"] and not any("Your music goes here" in t for t in at("none")["texts"]),
       "a library that was never read: it is being read, not empty", at("none"))
    ok(at("all")["got"] is True, "and then it is there")
    room.close()


OTHER = """import sys
from gi.repository import Gio, GLib
x = '<node><interface name="org.mpris.MediaPlayer2"><property name="Identity" type="s" access="read"/><property name="DesktopEntry" type="s" access="read"/></interface>'
x += '<interface name="org.mpris.MediaPlayer2.Player"><method name="PlayPause"/><method name="Next"/><method name="Previous"/><property name="PlaybackStatus" type="s" access="read"/>'
x += ''.join('<property name="%s" type="b" access="read"/>' % n for n in ("CanGoNext", "CanGoPrevious", "CanPlay", "CanPause", "CanSeek", "CanControl")) + '<property name="Metadata" type="a{sv}" access="read"/></interface></node>'
meta = GLib.Variant("a{sv}", {"mpris:trackid": GLib.Variant("o", "/x/1"), "xesam:title": GLib.Variant("s", "A Film"), "xesam:artist": GLib.Variant("as", ["Somebody Friendly, A Second One, & Clementine Dougherty With A Few More Friends"])})
def get(c, w, p, i, n):
    return {"Identity": GLib.Variant("s", "Mozilla Firefox"), "DesktopEntry": GLib.Variant("s", "firefox"), "PlaybackStatus": GLib.Variant("s", "Playing"), "Metadata": meta}.get(n, GLib.Variant("b", n in ("CanPlay", "CanPause", "CanControl")))
def up(c, n):
    for i in Gio.DBusNodeInfo.new_for_xml(x).interfaces: c.register_object("/org/mpris/MediaPlayer2", i, lambda *a: a[-1].return_value(None), get, None)
Gio.bus_own_name(Gio.BusType.SESSION, "org.mpris.MediaPlayer2.firefox.instance1", 0, up, None, None)
GLib.timeout_add_seconds(int(sys.argv[1]), sys.exit)
GLib.MainLoop().run()
"""


# the words in the player along the bottom: [text, from, to, top, bottom]
SPOTS = """(function () { var out = [], H = win.contentItem.height; root.walk(function (it) {
    if (typeof it.text !== "string" || !it.text.trim().length || it.contentWidth === undefined) return;
    var p = it.mapToItem(win.contentItem, 0, 0);
    if (p.y > H - 104) out.push([it.text, p.x, p.x + Math.min(it.width, it.contentWidth), p.y, p.y + it.height]); }); return out; })()"""


# the words that do not fit where they stand
CUT = """(function () { var out = []; root.walk(function (it) { if (typeof it.text === "string" && it.truncated === true) out.push(it.text); }); return out; })()"""
# the titles of the songs in the table: [text, cut?, stands whole above the player?]
TITLES = """(function () { var out = [], H = win.contentItem.height; root.walk(function (it) {
    if (typeof it.text !== "string" || it.text.indexOf("Harbour ") !== 0 && it.text.indexOf("Seven ") !== 0 || it.text === "Harbour Album" || it.contentWidth === undefined) return;
    var p = it.mapToItem(win.contentItem, 0, 0);
    out.push([it.text, it.truncated === true, p.y + it.height < H - 104 - 8]); }); return out; })()"""


def rest():
    room = Room()
    f = room.tree / "media-io.py"                 # the helper answers nothing at all while the file `dead` is there, and an equalizer change slowly
    f.rename(room.tree / "media-io-real.py")
    f.write_text("""import os, sys, time
if os.path.exists(%r): sys.exit(1)
if sys.argv[1:2] == ["eq-set"]: time.sleep(0.7)
os.execv(sys.executable, [sys.executable, "-I", "-B", %r, *sys.argv[1:]])
""" % (str(room.st / "dead"), str(room.tree / "media-io-real.py")))
    for n, t in enumerate(("Harbour Lights and a Very Long Name", "Harbour Walls", "Seven Harbours", "Harbour Bells at Night"), 1):
        song(room.music / "Lone Harbor" / "Harbour Album" / ("%02d %s.flac" % (n, t)), 120, artist="Lone Harbor", title=t, album="Harbour Album")
    long = song(room.music / "Long" / "Names" / "01 Middle.flac", 120, artist="Somebody Friendly, A Second One, & Clementine Dougherty", title="A Song With Quite A Long Name As Well", album="Names")
    room.list(); room.helper("media-io-real.py", "refresh")
    (room.st / "other.py").write_text(OTHER)
    love = "win.tracks[0]"
    steps = [
        {"n": "hours", "js": "win.go('home'); win.lib = Object.assign({}, win.lib, { totalSec: 0, pending: 5 })", "until": "win.tracks.length === 5", "hold": 200},
        {"n": "back", "js": "win.listSig = ''; win.refresh()", "hold": 900, "until": "win.lib.totalSec > 0"},
        {"n": "presets", "js": "win.go('sound'); win.loadEq()", "hold": 900, "until": "win.eqHeard.state !== ''"},
        {"n": "quick", "js": "win.applyPreset('Balanced'); win.applyPreset('Club / Trap'); win.applyPreset('Vocal Clarity')", "hold": 300, "until": "!win.eqBusy && !win.eqDirty", "most": 9000,
         "get": "[win.eqPreset, JSON.stringify(win.eqBands)]"},
        {"n": "saved", "js": "win.loadEq()", "hold": 1200, "until": "true", "get": "[win.eqPreset, JSON.stringify(win.eqBands)]"},
        {"n": "deadeq", "sh": "touch '%s/dead'" % room.st, "js": "win.applyPreset('Flat')", "hold": 400, "until": "!win.eqBusy", "get": "[win.eqPreset, JSON.stringify(win.eqBands), win.note]"},
        {"n": "deadlike", "js": "win.go('songs'); win.love([%s.path], true)" % love, "hold": 900, "until": "win.jobsOn === 0", "get": "[win.lovedOf(%s), win.lovedRows.length, win.note]" % love},
        {"n": "livelike", "sh": "mv '%s/dead' '%s/alive'" % (room.st, room.st), "js": "win.love([%s.path], true)" % love, "hold": 900, "until": "win.jobsOn === 0", "get": "[win.lovedOf(%s), win.lovedRows.length]" % love},
        {"n": "search", "js": "win.go('search'); win.setQuery('harbour')", "until": "has('Harbour Lights and a Very Long Name') && has('Best match')", "most": 5000, "hold": 900, "size": "966x676", "get": TITLES, **pic("search-960")},
        {"n": "artist", "js": "win.findNamed(win.lib.artists, 'Lone Harbor').plays = 1; win.openArtist('Lone Harbor')", "hold": 900, "until": "true", "size": "986x676", "get": TITLES, **pic("artist-980")},
        {"n": "care", "js": "win.go('care')", "hold": 900, "until": "win.care.total === 5 && has('Songs') && has('Length unknown')"},
        {"n": "lengths", "js": "win.go('home'); win.enriching = true", "hold": 900, "until": "true", "size": "986x676", "get": CUT},
        {"n": "sources", "js": "win.go('sources')", "hold": 900, "until": "true", "size": "1186x796", **pic("sources-1180")},
        {"n": "deck", "js": "win.enriching = false; win.go('songs'); win.playPaths([%s], 0, false)" % json.dumps(long), "until": "win.isPlaying && win.lenSec > 0", "hold": 900, "size": "1186x796", "get": SPOTS, **pic("deck-1180")},
        *looks("986x676", "1186x796", "1926x1116"),
        {"n": "stop", "js": "win.ctl(['stop'])", "hold": 1500, "until": "!win.isPlaying"},
        {"n": "other", "sh": "python3 '%s/other.py' 25 & disown" % room.st, "js": "win.go('now'); win.nowTab = 'next'", "until": "win.otherSource", "most": 9000, "hold": 900, "size": "1286x756", **pic("other-now")},
        {"n": "otherq", "js": "win.go('queue')", "hold": 700, "until": "true", **pic("other-queue")},
        {"n": "otherdeck", "js": "win.go('songs')", "hold": 900, "until": "true", "size": "1186x796", "get": SPOTS, **pic("other-deck-1180")},
        {"n": "othernext", "js": "win.note = ''; win.next()", "until": "win.note.length > 0", "most": 3000, "get": "win.note"},
        {"n": "gone", "sh": "mv '%s' '%s/unplugged'" % (room.music, room.st), "js": "win.go('home'); (win.rescan || win.refresh)()", "until": "win.lib.away === true", "most": 9000, "hold": 600, **pic("gone-home")},
        {"n": "goneread", "js": "win.enriching = true", "hold": 300, "until": "true"},
        {"n": "gonecare", "js": "win.enriching = false; win.go('care')", "hold": 900, "until": "true", **pic("gone-care")},
    ]
    said = room.run(steps, 400)
    at = finish(room, said, steps, "Rest of the list")
    t = lambda n: at(n)["texts"]
    after = lambda n, w: t(n)[t(n).index(w) + 1] if w in t(n)[:-1] else None
    ok(after("hours", "Hours") == "–", "Home: lengths that are not read yet are not 0 hours", after("hours", "Hours"))
    q, s = at("quick")["got"], at("saved")["got"]
    ok(q and q[0] == "Vocal Clarity" and q == s, "three quick presets: the last one wins, on the page and in what is saved", (q, s))
    d = at("deadeq")["got"]
    ok(d and d[:2] == q and "could not be applied" in d[2], "a preset that did not get through: the name stays with its curve, and it is said", d)
    d = at("deadlike")["got"]
    ok(d and d[:2] == [False, 0] and "could not be saved" in d[2], "a heart that was not saved is not counted, and it is said", d)
    ok(at("livelike")["got"] == [True, 1], "and the next one is", at("livelike")["got"])
    d = at("search")["got"] or []
    ok(["Harbour Bells at Night", False] in [x[:2] for x in d], "Search at 960: a title of usual length is not cut", d)
    d = at("artist")["got"] or []
    ok(len([x for x in d if x[2]]) >= 2, "an artist's page at 980 x 640 has room for songs under the albums", d)
    ok(any("1 play" in w for w in t("artist")) and not any("1 plays" in w for w in t("artist")), "played once is 1 play", [w for w in t("artist") if "play" in w])
    ok(any("Reading song lengths" in w for w in t("lengths")) and not any("Reading song" in w for w in at("lengths")["got"]), "Home at 980: the word about the lengths is whole", at("lengths")["got"])
    ok("Kept from Tape" not in t("care") and after("care", "Songs") and "Length unknown" in t("care"), "Library care does not name songs of a tool that nobody here has")
    ok(not any("Up Next is empty" in w or "Nothing after" in w or w == "Nothing queued" for w in t("other") + t("otherq")) and any("What comes next is decided there" in w for w in t("other")) and any("What comes next is decided there" in w for w in t("otherq")),
       "a film in the browser: Up Next says that this is decided there", (t("other")[-12:], t("otherq")[-12:]))
    ok("nothing to go on to" in str(at("othernext")["got"]), "and Next says that it has nothing to go on to", at("othernext")["got"])
    ok(t("goneread") and not any("Reading song lengths" in w for w in t("goneread")) and "Your music folder is not there" in t("gone"), "the folder is gone: Home says that, and not that it reads lengths", t("gone")[-14:])
    ok("Your music folder is not there" in t("gonecare") and "No songs yet" not in t("gonecare") and "0 B" not in t("gonecare"), "and so does Library care", t("gonecare")[-24:])
    for name, what in (("deck", "Media itself"), ("otherdeck", "the browser")):
        d = at(name)["got"] or []
        over = [(a[0], b[0]) for i, a in enumerate(d) for b in d[:i] if a[1] < b[2] - 1 and b[1] < a[2] - 1 and a[3] < b[4] - 1 and b[3] < a[4] - 1]
        ok(any("Clementine" in x[0] for x in d) and any(x[0][:2] == "0:" for x in d) and not over, "the player at 1180, %s: a long artist name ends before the time" % what, over or d)
    room.close()


def large():
    """Large text in a small window, as somebody has it who sets it so in Accessibility: a shorter word instead of a cut one."""
    room = Room()
    song(room.music / "A" / "B" / "01 X.flac", 120, artist="A", title="X", album="B")
    f = room.home / ".config/nyxus/settings.json"
    f.write_text(json.dumps({**json.loads(f.read_text()), "font_scale": 1.3}))
    care_geo = """(function () {
        var W = win.contentItem.width, out = [];
        root.walk(function (it) {
            if (typeof it.text !== "string" || it.contentWidth === undefined) return;
            var t = it.text.trim();
            if (!t) return;
            var p = it.mapToItem(win.contentItem, 0, 0);
            var w = it.elide !== Text.ElideNone ? Math.min(it.width, it.contentWidth) : it.contentWidth;
            out.push([t, Math.round(p.x), Math.round(p.x + w), Math.round(p.y), Math.round(p.y + it.height), W]);
        });
        return out;
    })()"""
    steps = [
        {"n": "sources", "js": "win.go('sources'); win.enriching = true", "hold": 900, "until": "true", "size": "986x676", "get": CUT, **pic("sources-large-text")},
        {"n": "caregeo", "hold": 200, "until": "true", "get": care_geo},
    ]
    at = finish(room, room.run(steps), steps, "Large text")
    t = at("sources")["texts"]
    ok(any(w.startswith("Players") for w in t) and any(w.startswith("Reading") for w in t) and not any(w.startswith(("Players", "Reading", "Library")) for w in at("sources")["got"] or []),
       "Folders & players: the names of the cards and what stands beside them are whole", at("sources")["got"])
    geo = at("caregeo")["got"] or []
    miss = [g for g in geo if g[0].lower() == "missing artist or album"]
    unk = [g for g in geo if g[0].lower() == "length unknown"]
    over = [(a, b) for a in miss for b in unk if a[1] < b[2] - 1 and b[1] < a[2] - 1 and a[3] < b[4] - 1 and b[3] < a[4] - 1]
    overflow = [g for g in miss if g[2] > g[5] - 4]
    ok(bool(miss) and bool(unk) and not over and not overflow,
       "PRP-0515: CareBox 'Missing artist or album' never collides with 'Length unknown' or right edge at Large text",
       (miss, unk, over, overflow))
    room.close()


def main():
    missing = [t for t in ("qs", "cage", "wlr-randr", "grim") if not t0265_room.REAL[t]] + [t for t in ("mpv", "dbus-daemon", "ffmpeg") if not os.path.exists("/usr/bin/" + t)]
    if missing: print("SKIP: needs " + ", ".join(missing)); return 0
    only = [a for a in sys.argv[1:] if not os.path.isdir(a)]
    for part in (ends, early, rest, large):
        if not only or part.__name__ in only: part()
    print("%d failed" % len(BAD) if BAD else "all good")
    return 1 if BAD else 0


if __name__ == "__main__":
    sys.exit(main())
