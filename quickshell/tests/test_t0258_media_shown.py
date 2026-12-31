#!/usr/bin/env python3
"""T-0258: the frame of Media, judged by what is SHOWN: the rail with its counts and Up next, the wall of covers, the
player along the bottom, Now Playing, the empty library.

Media.qml runs whole in a headless cage with its own media-io.py, in a home made here: 36 short silent files by invented
artists, and the fence's stand-in player (a queue and a clock, no sound). Red on ship 930e5987: there is no wall there.

    python3 quickshell/tests/test_t0258_media_shown.py [QUICKSHELL_DIR]        T258_PICS=DIR keeps a picture of each step"""
import fcntl, json, os, pathlib, shutil, subprocess, sys, tempfile, wave

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
if (QS / "quickshell/Media.qml").is_file(): QS = QS / "quickshell"          # the runner gives the root of the tree
HERE = pathlib.Path(__file__).resolve().parents[1]
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0258-", dir=BASE))
PICS = os.environ.get("T258_PICS", "")

PROBE = r"""import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: top
    property var steps: STEPS
    property int at: -1
    property int waited: 0
    property bool done: false
    Media { id: m }
    Component.onCompleted: Bus.mediaOpen = true
    // everything that can be seen: words, the names of keys (they are pictures with a name for the screen reader), covers
    function walk(it, out) {
        if (!it || it.visible === false || it.opacity === 0) return;
        if (it.text !== undefined && String(it.text) !== "") out.words.push(String(it.text));
        const kind = String(it).split("_QMLTYPE")[0].split("(")[0];
        if (/^Media(Rail|Head|Deck|Wall|Songs|Now|Detail|Disc|Cover|Tracks|Key|Pills|Seek|Empty|Grid)$/.test(kind)) {
            const p = it.mapToItem(null, 0, 0);
            out.parts.push([kind, Math.round(p.x), Math.round(p.y), Math.round(it.width), Math.round(it.height), String(it.tip || it.title || it.word || "")]);
        }
        for (let i = 0; i < it.children.length; ++i) walk(it.children[i], out);
    }
    function body() { let p = null; for (let i = 0; i < m.data.length; ++i) if (m.data[i] && m.data[i].children !== undefined && !p) p = m.data[i]; while (p && p.parent) p = p.parent; return p; }
    // a shell command in the scratch home, and what is done when it is through, however long it took
    property var next: null
    Process { id: hand; onExited: { const f = top.next; top.next = null; f(); } }
    function sh(c, then) { top.next = then; hand.command = ["sh", "-c", c]; hand.running = true; }
    function other() { m.applyPreset(m.eqPreset === "Flat" ? "Balanced" : "Flat"); }
    // a page of a collection as wide as half a screen leaves it, laid over the window: cage shows a window in one size only
    property var half: null
    Component { id: halfPage; MediaDetail { app: m; z: 99; width: 690; height: 960 } }
    function narrow(kind, key) { m.openDetail(kind, key); if (top.half) top.half.destroy(); top.half = halfPage.createObject(top.body()); }
    Process { id: cam; property string to: ""; command: ["grim", to] }
    Timer {
        interval: 250; running: true; repeat: true
        onTriggered: {
            top.waited++;
            if (top.at < 0) { if (READY || top.waited > 120) { top.at = 0; top.waited = 0; if (top.steps.length) top.steps[0][1](); } return; }
            if (!top.done) {
                // a step is looked at when what it asked for is there, 20 s at most: how fast this computer paints is not the question
                const out = { words: [], parts: [] };
                top.walk(top.body(), out);
                const own = { words: [], parts: [] };
                if (top.half) top.walk(top.half, own);
                const has = (w) => out.words.some((x) => x.indexOf(w) >= 0), kind = (k) => out.parts.some((x) => x[0] === k);
                if (top.waited < 3 || (top.waited < 80 && !top.steps[top.at][2](has, kind))) return;
                console.log("SHOWN\u001f" + JSON.stringify({ step: top.steps[top.at][0], ticks: top.waited, page: m.page, words: out.words, parts: out.parts, playing: m.isPlaying, cur: m.curPath, half: own.parts, songs: m.tracks.length, care: m.care.total === undefined ? -1 : m.care.total, eq: m.eqSays, queue: m.qrows.length, w: m.width, h: m.height }));
                if ("PICS") { cam.to = "PICS/" + top.steps[top.at][0] + ".png"; cam.running = true; }
                top.done = true;
                return;
            }
            if (cam.running) return;
            top.done = false;
            top.at++; top.waited = 0;
            if (top.at >= top.steps.length) { Qt.quit(); return; }
            top.steps[top.at][1]();
        }
    }
}
"""
ARTISTS = (("The Demo Band", "First Light"), ("Harbor Radio", "Tidewater"), ("Mira Lane", "Paper Houses"), ("North Pier", "Low Season"))
NAMES = ("Night Drive", "Paper Planes", "Harbour", "Soft Machines", "Seven Miles", "Glasshouse", "Afterglow", "Lanterns", "Signal")
# what this test must not reach, whatever the shell asks for
DEAD = ("easyeffects wpctl pactl pw-dump pw-cli pw-link pw-metadata systemctl busctl gdbus dbus-send notify-send xdg-open gsettings loginctl "
        "hyprctl curl wget nyxus-sound pkexec sudo").split()


def real(tool):
    # the pattern of test_t0146_settings_stages: walk PATH past the runner's TRIPWIRE stand-ins
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


def boot(name, steps, music=True, folder=True, loose=(), dies=False):
    tree = RUN / ("tree-" + name); tree.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - . | (cd %s && tar -xf -)" % tree, shell=True, cwd=QS, check=True)
    js = "[" + ", ".join('["%s", function () { %s }, function (has, kind) { return %s; }]' % x for x in steps) + "]"
    ready = "m.loaded && m.songsRows.length > 0" if (music and not (dies and (SHORT / "mute").exists())) else "(m.loaded || m.loadTried && !m.loading) && !m.looking"
    (tree / "qs-probe-t0258.qml").write_text(PROBE.replace("STEPS", js).replace("PICS", PICS).replace("READY", ready))
    if dies:        # the helper answers nothing at all while the file SHORT/mute is there
        (tree / "media-io.py").rename(tree / "media-io-real.py")
        (tree / "media-io.py").write_text("import os, sys\nif os.path.exists(%r): sys.exit(1)\nos.execv(sys.executable, [sys.executable, '-I', '-B', %r, *sys.argv[1:]])\n" % (str(SHORT / "mute"), str(tree / "media-io-real.py")))
    h, r, stubs = SHORT / ("h" + name), SHORT / name, RUN / ("bin-" + name)
    for d in (h / ".config/nyxus", h / ".local/share", h / ".local/state/nyxus", h / ".cache", h / "Music", stubs):
        d.mkdir(parents=True)
    if not folder: (h / "Music").rmdir()
    r.mkdir(); r.chmod(0o700)
    (h / ".config/nyxus/settings.json").write_text('{"schema_version":5,"look_set":"ice","reduced_motion":true}')
    for x in DEAD:
        (stubs / x).write_text("#!/bin/sh\nexit 1\n"); (stubs / x).chmod(0o755)
    shutil.copy(HERE / "scripts/fence/standins/mpv", stubs / "mpv"); (stubs / "mpv").chmod(0o755)
    if music:
        for artist, album in ARTISTS:
            d = h / "Music" / artist / album; d.mkdir(parents=True)
            for n, title in enumerate(NAMES, 1):
                with wave.open(str(d / ("%02d %s.wav" % (n, title))), "wb") as w:
                    w.setnchannels(1); w.setsampwidth(1); w.setframerate(2000); w.writeframes(b"\x80" * 2000 * (30 + n))
    for x in loose:         # songs as they come from the net: no folder, no tag, everything in the name
        with wave.open(str(h / "Music" / (x + ".wav")), "wb") as w:
            w.setnchannels(1); w.setsampwidth(1); w.setframerate(2000); w.writeframes(b"\x80" * 60000)
    env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": str(stubs) + ":/usr/bin", "HOME": str(h), "XDG_RUNTIME_DIR": str(r), "TMPDIR": str(RUN),
           "PYTHONDONTWRITEBYTECODE": "1", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus",
           "NYXUS_MEDIA_NO_MPRIS": "1", "NYXUS_MEDIA_AO": "null", "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland", "NYXUS_LANG": "en"}
    lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK", str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
    lockp.parent.mkdir(parents=True, exist_ok=True)
    with open(lockp, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        p = subprocess.run(["timeout", "-k", "5", "200", real("cage") or "cage", "--", real("qs") or real("quickshell"), "-p", str(tree / "qs-probe-t0258.qml")], env=env, capture_output=True, text=True)
    log = p.stdout + p.stderr
    if os.environ.get("T258_LOG"): pathlib.Path(os.environ["T258_LOG"] + "-" + name).write_text(log)
    rows = [json.loads(l.split("SHOWN\u001f", 1)[1].split("\x1b")[0]) for l in log.splitlines() if "SHOWN\u001f" in l]
    return {x["step"]: x for x in rows}, log


# the player's socket is in the home: a path of 107 letters at most. In the fence of run-tests.sh /tmp is read-only and /run is its own.
SHORT = pathlib.Path(tempfile.mkdtemp(prefix="t258-", dir=next(d for d in ("/tmp", "/run") if os.access(d, os.W_OK))))
BAD = []
def ok(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond: BAD.append(what)


NONE = {"ticks": 99, "half": [], "songs": 0, "care": -1, "eq": "", "words": [], "parts": [], "page": "", "playing": False, "queue": 0, "cur": "", "w": 0, "h": 0}
def part(s, kind): return [p for p in s["parts"] if p[0] == kind]
def says(s, *w): return all(any(x in y for y in s["words"]) for x in w)


def NOWW(got, q): return got.get(q, NONE)["w"]


def main():
    # two runs: no single one of them gets long on a computer without a graphics card
    got, log = boot("wall", (("songs", 'm.go("songs")', 'kind("MediaWall") && has("Night Drive")'),
                             ("play", 'm.playRows(m.songsRows, 2, "Songs")', 'm.qrows.length === 36 && m.isPlaying && has("33 coming")'),
                             ("list", "m.setSongsAsList(true)", 'kind("MediaTracks")'), ("covers", "m.setSongsAsList(false)", 'kind("MediaWall")'),
                             ("albums", 'm.go("albums")', 'has("First Light") && has("Tidewater") && has("Paper Houses") && has("Low Season")')))
    more, log2 = boot("now", (("now", 'm.playRows(m.songsRows, 2, "Songs"); m.go("now")', 'kind("MediaNow") && m.qrows.length === 36 && has("33 coming") && has("Lyrics")'),
                              ("vinyl", 'm.setNowLook("vinyl")', 'kind("MediaDisc")'), ("home", 'm.go("home")', 'has("Recently added")'),
                              ("out", "m.queueRemove([3])", 'm.qrows.length === 35 && has("Undo")'), ("undo", "m.takeBack()", "m.qrows.length === 36"),
                              ("lyrics", 'm.go("now"); m.nowTab = "lyrics"', 'kind("MediaNow") && has("No lyrics for this song")'),
                              ("few", 'm.love([m.songsRows[4].path], true); m.go("loved")', 'has("Newest songs") && has("1 song")')))
    got.update(more); log += log2
    ok(len(got) == 12, "Media runs through its twelve steps (%s)" % ", ".join(got))
    errs = sorted({l.strip()[-220:] for l in log.splitlines() if ("Media" in l and (".qml" in l or ".js" in l)) and ("Error" in l or "Unable" in l or "loop" in l or "undefined" in l)})
    ok(not errs, "no binding error in any Media file" + ("" if not errs else ": " + " | ".join(errs[:6])))
    s = got.get("songs", NONE)
    rail, deck, wall, covers = part(s, "MediaRail"), part(s, "MediaDeck"), part(s, "MediaWall"), part(s, "MediaCover")
    ok(rail and deck and wall, "Songs: the rail, the wall of covers and the player are on the window")
    ok(says(s, "Songs", "Albums", "Artists", "Liked", "36"), "the rail names the places and counts the songs")
    ok(bool(deck) and deck[0][1] <= 1 and deck[0][3] >= s["w"] - 2 and s["h"] - deck[0][2] - deck[0][4] <= 1, "the player runs along the whole bottom: %s of %d x %d" % (deck, s["w"], s["h"]))
    if rail and wall:
        gone = deck[0][1] + deck[0][3] - wall[0][1] - wall[0][3] if deck else -1
        ok(wall[0][1] == rail[0][1] + rail[0][3] and gone == 0, "the wall fills everything beside the rail")
        inwall = [c for c in covers if c[1] >= wall[0][1] and wall[0][2] <= c[2] < deck[0][2]]
        row = [c for c in inwall if c[2] == min(x[2] for x in inwall)] if inwall else []
        right = max([c[1] + c[3] for c in row] or [0])
        ok(len(row) >= 4 and s["w"] - right <= 40, "a row of covers goes from the rail to the edge (%d covers, %d px left over)" % (len(row), s["w"] - right))
    p = got.get("play", NONE)
    ok(p["queue"] == 36 and p["cur"].endswith(".wav") and says(p, "Up Next", "33 coming"), "a song plays: Up next holds the whole list and is on show under the rail")
    ok(any(k[5].startswith("Pause") for k in part(p, "MediaKey")) and part(p, "MediaSeek"), "the player shows Pause and where the song is")
    ok(part(got.get("list", NONE), "MediaTracks") and not part(got.get("list", NONE), "MediaWall") and part(got.get("covers", NONE), "MediaWall"), "covers and list, and back")
    ok(says(got.get("albums", NONE), "First Light", "Tidewater", "Paper Houses", "Low Season"), "Albums names every album")
    n, v = got.get("now", NONE), got.get("vinyl", NONE)
    big = max([c[3] for c in part(n, "MediaCover")] or [0])
    ok(part(n, "MediaNow") and n["queue"] == 36 and big >= 0.4 * part(n, "MediaNow")[0][4] and says(n, "Up Next", "Lyrics", "Details"),
       "Now Playing: the cover large (%d px), full queue (%d), Up Next, Lyrics and Details beside it" % (big, n["queue"]))
    ok(bool(part(v, "MediaDisc")), "Vinyl: the record comes out of its sleeve")
    ok(part(got.get("home", NONE), "MediaDeck") and part(got.get("home", NONE), "MediaRail"), "Home stands in the same frame")
    o, u = got.get("out", NONE), got.get("undo", NONE)
    ok(o["queue"] == 35 and says(o, "Taken out of Up Next", "Undo"), "a song taken out says so and offers Undo (%d)" % o["queue"])
    ok(u["queue"] == 36, "Undo puts it back (%d)" % u["queue"])
    # T-0275: the panel gets wider for the lyrics; the three words over it do not run away from the hand
    ta, tb = [[k[1:3] for k in part(got.get(q, NONE), "MediaPills") if k[1] > 0.5 * NOWW(got, q)] for q in ("now", "lyrics")]
    ok(ta and ta == tb, "Up Next, Lyrics and Details stay in their place when Lyrics is chosen: %s, %s" % (ta, tb))
    ok(len(part(got.get("few", NONE), "MediaWall")) == 2, "one liked song: it stands there, and the newest songs under it")

    # searching and where it leads
    got, log = boot("find", (("exact", 'm.setQuery("tidewater")', 'has("Best match") && has("Play results") && has("Glasshouse")'),
                             ("near", 'm.setQuery("lantrens")', 'has("No exact match") && has("Lanterns")'),
                             ("enter", 'm.setQuery("glasshuose"); m.playBest()', 'm.isPlaying && m.curPath.indexOf("Glasshouse") >= 0'),
                             ("artist", 'm.openArtist("Harbor Radio")', 'has("Tidewater") && has("Shuffle") && has("9 songs")'),
                             ("home", 'm.go("home")', 'has("Recently added")')))
    ok(len(got) == 5, "Search, an artist and Home run through (%s)" % ", ".join(got))
    errs = sorted({l.strip()[-220:] for l in log.splitlines() if ("Media" in l and (".qml" in l or ".js" in l)) and ("Error" in l or "Unable" in l or "loop" in l or "undefined" in l)})
    ok(not errs, "no binding error in them" + ("" if not errs else ": " + " | ".join(errs[:6])))
    x, n, t = got.get("exact", NONE), got.get("near", NONE), got.get("enter", NONE)
    ok(says(x, "Best match", "Harbor Radio", "Tidewater", "9 songs") and not says(x, "Close to what you typed"), "an album typed right: its nine songs and the album as the best match, and nothing is called close")
    ok(says(n, "No exact match", "Close to what you typed", "Lanterns") and not says(n, "Play results"), "a slip of the hand: the songs are there, and called close to what was typed")
    ok("Glasshouse" in t["cur"] and t["playing"], "Enter plays the best hit, also when it comes before the answer does")
    ok(says(got.get("artist", NONE), "Harbor Radio", "1 album", "9 songs"), "the artist's page counts one album as one")
    h = got.get("home", NONE)
    cut = [(g[1:4], c[1:4]) for g in part(h, "MediaGrid") for c in part(h, "MediaCover") if g[2] <= c[2] < g[2] + g[4] and c[1] >= g[1] and c[1] < g[1] + g[3] < c[1] + c[3] - 1]
    ok(part(h, "MediaGrid") and not cut, "no cover on Home is cut through by the edge: %s" % cut[:2])

    # T-0275: every page says things once, and only what is true
    got, log = boot("pages", (("liked", 'm.go("loved")', 'has("No liked songs yet") && has("Copper Sky")'), ("heard", 'm.go("history")', 'has("Nothing played yet") && has("Copper Sky")'),
                              ("next", 'm.go("queue")', 'has("Up Next is empty") && has("Copper Sky")'), ("lists", 'm.go("playlists")', 'has("New smart playlist")'),
                              ("artists", 'm.go("artists")', 'has("Nova Kettle")'), ("albums", 'm.go("albums")', 'has("Nova Kettle") && has("Low Season")'),
                              ("genres", 'm.go("genres")', 'kind("MediaTracks")'), ("radio", 'm.go("radio")', 'has("Add a station")'),
                              ("sources", 'm.go("sources")', 'has("Without cover art")'), ("sound", 'm.go("sound")', 'has("Saved, heard when a song plays")'),
                              ("curve", "m.eqBands = [12, 12, 12, 12, 0, 0, 0, 0, 0, 0]", 'has("+24")')), loose=("Nova Kettle - Copper Sky (Official Video) [abc123XYZ_-]",))
    ok(len(got) == 11, "Liked, Recently played, Up Next, Playlists, Artists, Albums, Genres, Radio, Folders & players and the equalizer run through (%s)" % ", ".join(got))
    errs = sorted({l.strip()[-220:] for l in log.splitlines() if ("Media" in l and (".qml" in l or ".js" in l)) and ("Error" in l or "Unable" in l or "loop" in l or "undefined" in l)})
    ok(not errs, "no binding error in them" + ("" if not errs else ": " + " | ".join(errs[:6])))
    ok(all(part(got.get(k, NONE), "MediaWall") and says(got.get(k, NONE), w) for k, w in (("liked", "No liked songs yet"), ("heard", "Nothing played yet"), ("next", "Up Next is empty"))),
       "a page with nothing of its own yet says what it is for, and shows the newest songs instead of an empty page")
    ar, al, ra = got.get("artists", NONE), got.get("albums", NONE), got.get("radio", NONE)
    ok(says(ar, "Nova Kettle", "1 album") and not says(ar, "0 albums"), "an artist without an album is not said to have 0 albums")
    ok(says(al, "Nova Kettle") and al["words"].count("Unknown album") <= 1, "songs that name no album stand under their artist, not under a cover called Unknown album")
    ok(ra["words"].count("Radio") <= 2, "Radio is named in the rail and over the page, and not once more")
    ok(part(got.get("genres", NONE), "MediaTracks"), "a page of few covers goes on with their songs")
    ok(says(got.get("sources", NONE), "Library folders", "Players on this computer", "Without cover art"), "Folders & players shows the state of the library too")

    # T-0275, the check of 74bd5269: a page never gets wider than its window; the figures belong to the listing; the line over the curve is true
    got, log = boot("half", (("play", 'for (let i = 0; i < 14; i++) m.run(["played", m.songsRows[i * i * 3 % 36].path, "150"]); m.playRows(m.songsRows, 2, "Songs")', "m.isPlaying && m.viaIpc && m.jobsOn === 0"),
                             ("album", 'top.narrow("album", m.albumKey(m.lib.albums[0]))', 'has("Like all")'), ("artist", 'top.narrow("artist", "Harbor Radio")', 'has("Like all")'),
                             ("lists", 'm.plCreate("Evening Walk", [m.songsRows[0].path, m.songsRows[1].path], false); m.run(["smart", "save", JSON.stringify({ name: "Heard", match: "all", rules: [{ field: "plays", op: "gt", value: 0 }], sort: "plays" })], function () { m.workedKey = ""; m.refresh(); })',
                              "m.lib.playlists.length === 1 && m.lib.smart.length === 1"),
                             ("playlist", 'top.narrow("playlist", "Evening Walk")', 'has("Rename")'), ("smart", 'top.narrow("smart", "Heard")', 'has("Edit rules")'),
                             ("mix", 'm.lib = Object.assign({}, m.lib, { autoMixesList: [{ name: "Auto · Made Up", auto: true, count: 9, art: "", line: "Nine songs that were made up for this test and a line that is long enough", paths: m.songsRows.slice(0, 9).map((t) => t.path) }] }); top.narrow("mix", "Auto · Made Up")',
                              'has("Made Up") && has("Save as playlist")')))
    for k, last in (("album", "Like all"), ("artist", "Like all"), ("playlist", "Rename"), ("smart", "Edit rules"), ("mix", "Save as playlist")):
        own = got.get(k, NONE)["half"]; keys = [p for p in own if p[0] == "MediaKey"]
        over = [(p[5] or p[0], p[1] + p[3]) for p in own if p[0] in ("MediaKey", "MediaTracks") and p[1] + p[3] > 691]
        ok(got.get(k, NONE)["ticks"] < 80 and any(p[5] == last for p in keys) and any(p[5] == "More" for p in keys) and not over, "half a screen, %s: every key and the list stay inside the page %s" % (k, over[:4]))

    dead = str(SHORT / "mute")
    got, log = boot("later", (("sources", 'm.go("sources")', "m.care.total === 36"), ("more", 'top.sh("mkdir $HOME/Music/New; for n in 1 2 3; do cp $HOME/Music/*/Tidewater/0$n*.wav $HOME/Music/New/; done", m.look)', "m.tracks.length === 39 && m.care.total === 39"),
                              ("before", 'm.go("sound")', "m.eqSays.length > 0"), ("play", 'm.playRows(m.songsRows, 2, "Songs")', "m.isPlaying"),
                              ("silent", 'top.sh("touch %s", top.other)' % dead, 'm.eqSays.indexOf("Could not") === 0'), ("again", 'top.sh("rm %s", top.other)' % dead, 'm.eqSays.indexOf("Could not") < 0 && !m.eqBusy && m.eqSays.length > 0'),
                              ("shut", 'top.sh("chmod 555 $HOME/.config/nyxus", top.other)', 'm.eqSays.indexOf("could not be saved") > 0 || m.eqSays.indexOf("Could not be saved") === 0'),
                              ("open", 'top.sh("chmod 755 $HOME/.config/nyxus", top.other)', 'm.eqSays.indexOf("not be saved") < 0 && !m.eqBusy'),
                              ("away", 'm.go("home"); top.sh("mv $HOME/Music $HOME/Away", m.look)', 'has("Your music folder is not there") && has("Try again")'), ("gone", 'm.go("sources")', 'has("Not found")'),
                              ("back", 'top.sh("mv $HOME/Away $HOME/Music", m.look)', "m.tracks.length === 39 && m.care.total === 39")), dies=True)
    ok(len(got) == 11, "the runs with a helper that dies, a shut settings folder and a folder that goes away (%s)" % ", ".join(got))
    a, b = got.get("more", NONE), got.get("back", NONE)
    ok(a["songs"] == a["care"] == 39 and b["songs"] == b["care"] == 39, "Folders & players: the figures are those of the listing beside them (%s of %s, %s of %s)" % (a["care"], a["songs"], b["care"], b["songs"]))
    e = {k: got.get(k, NONE)["eq"] for k in ("silent", "again", "shut", "open")}
    ok(e["silent"] == "Could not be applied" and "Could not" not in e["again"], "no answer from the helper: the equalizer does not say Heard now (%s, then %s)" % (e["silent"], e["again"]))
    ok("not be saved" in e["shut"] and "not be saved" not in e["open"], "a settings folder that cannot be written: the equalizer does not say Saved (%s, then %s)" % (e["shut"], e["open"]))
    ok(says(got.get("away", NONE), "Your music folder is not there", "Try again") and says(got.get("gone", NONE), "Not found") and not says(got.get("away", NONE), "No songs in"), "a music folder that is not there is said to be not there, not empty")
    ok("is not a function" not in log, "no call into a list that is gone")
    (SHORT / "mute").touch()
    got, log = boot("dead", (("sources", 'm.go("sources")', 'has("Could not be read")'),), dies=True)
    s = got.get("sources", NONE)
    ok(says(s, "Could not be read") and "0" not in s["words"] and "0 B" not in s["words"], "a library that could not be read has no figures, and no zero either")
    (SHORT / "mute").unlink()

    got, log = boot("empty", (("songs", 'm.go("songs")', 'kind("MediaEmpty")'),), music=False)
    e = got.get("songs", NONE)
    ok(part(e, "MediaEmpty") and says(e, "Add music folder"), "a new user without music sees what this is and one clear key: Add music folder")
    got, log = boot("never", (("home", 'm.go("home")', 'kind("MediaEmpty") && has("Your music goes here")'),), music=False, folder=False)
    e = got.get("home", NONE)
    ok(says(e, "Your music goes here", "Add music folder") and not says(e, "not there") and not says(e, "Try again") and not says(e, "drive"), "a home that never had a Music folder: the friendly start, no word of a lost drive")
    print("test_t0258_media_shown: %s" % ("PASS" if not BAD else "FAIL %d: %s" % (len(BAD), " | ".join(BAD)[:900])))
    if not os.environ.get("KEEP"): shutil.rmtree(RUN, ignore_errors=True); shutil.rmtree(SHORT, ignore_errors=True)
    return 1 if BAD else 0


if __name__ == "__main__":
    sys.exit(main())
