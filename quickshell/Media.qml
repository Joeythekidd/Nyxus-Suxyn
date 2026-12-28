pragma ComponentBehavior: Bound
// Nyxus Suxyn — MEDIA, the music app (full rebuild, app/media 2026-11-30).
//
// What a real desktop player has, measured against Apple Music / iTunes,
// Rhythmbox / Lollypop / Elisa, the new Windows Media Player and Spotify's
// now-playing: a library you can browse by songs (sortable columns), albums
// (album pages in disc / track order), artists, genres; playlists you make,
// rename, reorder, import and export; smart playlists with rules; Up Next with
// play next / add to queue / drag to reorder; lyrics (synced, from the music's
// own .lrc and tags, plus the shell's online lyrics when that is switched on);
// a visualiser around the cover; the Sound page (EQ with the protected chain,
// Easy Effects system presets shown and switched, output device, ReplayGain,
// gapless, speed); radio streams; library folders and the other players on
// the system; ratings, hearts, play counts, history, recently added; Get Info
// with corrections Media keeps (the file is never rewritten); a sleep timer;
// a mini player; drag in and out; right-click everywhere; and a keyboard map.
//
// Playback is mpv on a private socket (media-io.py), and media-mpris.py puts
// that player on the session bus, so the bar's fog lyrics and beat, the docked
// Media pop, the lock screen, the flyout card and the media keys all see it.
//
// The frame (T-0258): MediaRail at the left with the library and Up next, MediaHead over the page, MediaDeck along the bottom,
// MediaGround the light of the playing cover behind it all. Pages live in MediaWall / MediaHome / MediaDetail / MediaGrid /
// MediaTracks / MediaNow / MediaTone / MediaSources / MediaEmpty; dialogs MediaSheets; the small window MediaMini. What a
// cover, a record and a key look like: MediaCover, MediaDisc, MediaKey, MediaPills, MediaSeek. Pure helpers: MediaLib.js.
import Quickshell
import Quickshell.Io
import "NyxOpen.js" as NyxOpen
import "MediaLib.js" as ML
import QtQuick
import QtQuick.Layouts
import "./appkit"

AppWindow {
    id: win

    titleText: qsTr("Media")
    iconName: "nyxus-media"
    subtitleText: win.loaded
                  ? !win.tracks.length && win.lookWords.length ? win.lookWords : win.lib.away === true ? qsTr("Your music folder is not there")
                  : ML.many(win.lib.trackCount, qsTr("1 song"), qsTr("%1 songs")) + (win.lookWords.length ? "  ·  " + win.lookWords : win.lib.totalSec > 0 ? "  ·  " + ML.fmtLong(win.lib.totalSec) : "")
                  : qsTr("Library")
    open: Bus.mediaOpen && !win.mini
    onDismissed: Bus.mediaOpen = false

    // ── SIZED FOR THE SCREEN IT IS ACTUALLY ON (TV: larger type and art) ──
    readonly property var scr: win.screen
    readonly property int scrW: scr && scr.width > 0 ? scr.width : 1920
    readonly property int scrH: scr && scr.height > 0 ? scr.height : 1200
    readonly property bool tv: scrW >= 2560
    readonly property real ui: tv ? Math.min(1.75, scrW / 2400) : 1.0
    implicitWidth: tv ? Math.round(scrW * 0.82) : Math.max(1180, Math.min(1480, scrW - 200))
    implicitHeight: tv ? Math.round(scrH * 0.84) : Math.max(720, Math.min(920, scrH - 180))
    minimumSize: Qt.size(980, 640)

    // ══ LIBRARY ═════════════════════════════════════════════════════════════
    property var lib: ({})
    property bool loaded: false
    property bool loadTried: false        // the first scan has answered (even with an error): the "Reading…" state ends
    readonly property bool shown: (win.loaded || win.loadTried) && !(win.looking && !win.tracks.length)      // nothing known yet: it is being read
    property bool loading: false
    property var byPath: ({})
    readonly property var tracks: win.lib.tracks || []
    property var care: ({})
    property int nowTs: Math.floor(Date.now() / 1000)
    Timer { interval: 60000; running: win.visible; repeat: true; onTriggered: win.nowTs = Math.floor(Date.now() / 1000) }

    function io() { return Quickshell.shellPath("media-io.py"); }
    // One process per job, any number at once; each answers its own callback, once: with what the helper said, or with null when
    // it said nothing. A job that cannot even start has no output and no exit, only `running` going off. `input` is what the
    // helper reads on stdin: one argument may hold 128 KiB, and a play queue is longer than that.
    Component {
        id: jobComp
        Process {
            id: job
            property var cb: null
            property string input: ""
            property bool answered: false
            function answer(j) {
                if (job.answered) return;
                job.answered = true;
                if (job.cb) {
                    try { job.cb(j); } catch (e2) { console.log("Media: job callback: " + e2); }
                }
                win.jobsOn--;
                job.destroy();
            }
            running: true
            stdinEnabled: job.input.length > 0
            onStarted: if (job.input.length) { job.write(job.input); job.stdinEnabled = false; }
            onRunningChanged: if (!job.running) job.answer(null)
            stdout: StdioCollector {
                onStreamFinished: {
                    var j = null;
                    try { j = JSON.parse(String(this.text)); } catch (e) { j = null; }
                    // a list or a heart that was not saved is said here, whoever asked (the sentence names the file)
                    if (j && j.ok === false && j.error && ["pl", "smart", "radio", "folders", "love", "rate", "edit"].indexOf(job.command[2]) >= 0)
                        win.say(String(j.error));
                    job.answer(j);
                }
            }
        }
    }
    property int jobsOn: 0
    // AppSlot: the mini player, a job still going, or a song loaded in our own player (playing, or paused with its queue)
    readonly property bool keepAlive: win.mini || win.jobsOn > 0 || win.looking || win.enriching || win.viaIpc || win.isPlaying
    function run(args, cb, input) { win.jobsOn++; jobComp.createObject(win, { command: ["python3", win.io()].concat(args), cb: cb || null, input: input || "" }); }
    // Jobs that must not overtake each other stand in line: "player" is what goes into the play queue, "marks" is hearts and
    // stars. The next one starts when the one before it has answered. `then` may make jobs of that answer: they go first.
    property var lines: ({ player: [], marks: [] })
    function runInLine(line, args, cb, input, then) {
        var q = win.lines[line];
        q.push({ args: args, cb: cb, input: input, then: then });
        if (q.length === 1) win._nextInLine(q);
    }
    function _nextInLine(q) {
        var it = q[0];
        win.run(it.args, function (j) {
            q.shift();
            if (it.then) q.unshift.apply(q, it.then(j));
            if (q.length) win._nextInLine(q);
            if (it.cb) it.cb(j);
        }, it.input);
    }
    function forgetWaiting(line) { win.lines[line].splice(1); }        // the first one is under way
    // Songs that go in as arguments go in parts: `most` at a time, and never near the 2 MB a command line may have.
    function parts(paths, most) {
        var out = [], room = 0;
        for (var i = 0; i < paths.length; i++) {
            if (!out.length || out[out.length - 1].length >= most || room < paths[i].length) { out.push([]); room = 200000; }
            out[out.length - 1].push(paths[i]);
            room -= paths[i].length;
        }
        return out;
    }

    function mixWords() { return win.autoMixesKey === null ? [] : ["--auto-mixes=" + (win.autoMixesKey ? "on" : "off")]; }
    // What the helper works out beside the listing: artist and title out of the file names, hearts and plays of an older player
    // (once), the day's mixes. In the background, and only when the songs, the day or the switch for mixes are others than the
    // last time: a heart is no reason. When it is done the library is listed with it.
    property bool working: false
    property string workedKey: ""
    function workOut() {
        if (!win.loaded || win.working || win.looking || win.enriching || workLater.running) return;       // when the lengths are in, it is listed again
        var key = [win.lib.trackCount, win.lib.totalSec, (win.lib.folders || []).join("|"), win.autoMixesKey, new Date(win.nowTs * 1000).toDateString()].join(" ");
        if (key === win.workedKey) return;
        win.working = true;
        win.run(["refresh", "quick"].concat(win.mixWords()), function (j) {
            win.working = false;
            if (j && j.busy) { workLater.restart(); return; }                               // another one is at it: its work is shown when it is done
            win.workedKey = key;
            if (j && j.ok) win.refresh();
        });
    }
    Timer { id: workLater; interval: 4000; onTriggered: win.workOut() }
    // THE LIBRARY AS IT WAS READ LAST IS THERE AT ONCE (T-0279), and the folders are gone through behind it: 33,000 songs on a
    // slow drive took three and a half minutes, with "0 songs" on the page for as long. refresh() lists what is known, look()
    // brings that up to date; it says how far it is, and what it found is listed when there was something new.
    property bool looking: false
    property int lookedAt: 0               // so many songs so far
    property bool lookAgain: false
    property var lookSaid: null            // its last word: null when it broke off
    readonly property string lookWords: !win.looking ? "" : win.lookedAt > 0 ? qsTr("Reading your music: %1").arg(ML.many(win.lookedAt, qsTr("1 song"), qsTr("%1 songs"))) : qsTr("Reading your music")
    function look() {
        if (win.loaded && win.away) { win.lookLater = true; return; }      // hidden: when somebody can see it (`seen`)
        if (win.looking) { win.lookAgain = true; return; }
        win.lookedAt = 0;
        win.lookSaid = null;
        win.looking = true;
        lookIn.running = true;
    }
    property bool lookLater: false
    Process {
        id: lookIn
        property bool slotIgnore: false
        command: ["python3", win.io(), "look"]
        stdout: SplitParser {
            onRead: function (line) {
                var j = null;
                try { j = JSON.parse(line); } catch (e) { return; }
                if (j.read !== undefined) { win.lookedAt = j.read; if (j.kept) win.refresh(); }
                else win.lookSaid = j;
            }
        }
        onRunningChanged: if (!lookIn.running && win.looking) win._looked(win.lookSaid)
    }
    function _looked(j) {
        win.looking = false;
        if (!j || !j.ok) win.say(j && j.error ? String(j.error) : qsTr("Your music folders could not be read to the end. This is the library as it was."));
        if (win.lookAgain) { win.lookAgain = false; win.look(); return; }
        if (!win.loaded || (j && j.changed)) { win.refresh(); return; }
        win.enrich(win.lib.pending || 0);
        win.careToo();
        win.workOut();
    }
    function listAndLook() { if (win.loaded) lookSoon.restart(); else { win.refresh(); win.look(); } }
    function rescan() { win.say(qsTr("Looking through your music folders…")); win.look(); }
    function refresh() {
        if (win.loading) { win.reloadAgain = true; return; }
        win.loading = true;
        var from = win.marksWritten;
        // hidden: it is listed when somebody can see it (`seen`)
        if (win.loaded && win.away) { win.loading = false; win.listLater = true; return; }
        var ask = ["list", "names", "--known"].concat(win.mixWords());
        win.run(win.inParts ? ask.concat("--parts", "have=" + win.listSig) : ask, function (j) {
            if (j && j.parts) { win.parting = { from: from, sig: String(j.sig || "") }; partsIn.command = ["cat", String(j.parts)]; partsIn.running = true; return; }
            win.loading = false;
            win.loadTried = true;
            if (j && j.same) {
                win.marks = win.marks.filter(function (k) { return k.n > from; });
                win.enrich(j.pending);
                if (j.notices && j.notices.length) win.showNotices(j.notices);
                win.workOut();
            }
            win.careToo();
            if (j && j.tracks) {
                var m = {}, over = {};
                for (var i = 0; i < j.tracks.length; i++) m[j.tracks[i].path] = j.tracks[i];
                for (var p in win.over) if (!m[p]) over[p] = win.over[p];         // a song from outside the library: nothing else knows
                // a heart or star written after this listing began may be missing from it
                win.marks = win.marks.filter(function (k) { return k.n > from; });
                over = win._put(win.marks, m, over);
                win.byPath = m;
                win.lib = j;
                win.over = over;
                win.loaded = true;
                win.marks.forEach(function (k) { k.asked = false; });             // nor do its smart playlists know of it
                if (win.marks.length) smartSoon.restart();
                if (j.pending > 0 && !win.enriching) win.enrich(j.pending);
                if (j.notices && j.notices.length) win.showNotices(j.notices);
            }
            if (win.reloadAgain) { win.reloadAgain = false; win.refresh(); }
        });
    }
    property bool reloadAgain: false

    // A LIBRARY IN PARTS (T-0169). 30,000 songs are 19 MB in one answer: reading it, then sorting it for the lists, held the whole
    // shell for 2.6 s, after every listing. So the helper writes lines of some 100 KB, and they are read, put together and sorted
    // in slices of a few ms. The bindings see one new library at the end. A listing that is the same as the last is not sent at all.
    readonly property bool inParts: true
    property string listSig: ""            // what we have; "" when a heart or star is only in this window so far
    property bool listLater: false
    property var parting: null
    property var partLines: []
    Process {
        id: partsIn
        property bool slotIgnore: false
        stdout: SplitParser { onRead: function (line) { win.partLines.push(line); } }
        onRunningChanged: if (!partsIn.running && win.parting) win.slices(win._assemble(win.parting), function () { win._listed(); })
    }
    // Runs a generator a few ms at a time, one after the other in the order they came.
    property var sliced: []
    function slices(gen, then) { win.sliced.push({ gen: gen, then: then || null }); sliceTimer.start(); }
    Timer {
        id: sliceTimer
        interval: 4; repeat: true
        onTriggered: {
            var it = win.sliced[0], end = Date.now() + 8, s = { done: true };
            if (!it) { sliceTimer.stop(); return; }
            try { do s = it.gen.next(); while (!s.done && Date.now() < end); } catch (e) { console.log("Media: a slice: " + e); s = { done: true }; }
            if (!s.done) return;
            win.sliced.splice(win.sliced.indexOf(it), 1);
            if (it.then) it.then();
        }
    }
    function* _assemble(what) {
        var j = {}, m = {}, lines = win.partLines, whole = false;
        win.partLines = [];
        for (var i = 0; i < lines.length; i++) {
            var part = JSON.parse(lines[i]);
            lines[i] = "";
            yield;
            if (part.end) whole = true;
            else if (part.key === undefined) Object.assign(j, part.rest);
            else {
                var into = j[part.key] || (j[part.key] = []);
                for (var k = 0; k < part.rows.length; k++) {
                    into.push(part.rows[k]);
                    if (part.key === "tracks") m[part.rows[k].path] = part.rows[k];
                }
            }
            yield;
        }
        if (!whole || !j.tracks) return;                                   // cut off: what we have stays
        win.sorts.ready = yield* win.sortSteps(j.tracks, [{ key: win.songsByMark ? "album" : win.songsSort, desc: !win.songsByMark && win.songsDesc }, { key: "added", desc: true }]);
        var key = win.albumsSort, order = win.albumOrderBy(key), albums = j.albums || [];
        win.sorts.albums = { all: albums, key: key, out: yield* win._merge(albums.slice(), function (x, y) { return order(x, y) < 0; }) };
        yield* win.rowSteps(win.qPaths, m);
        function over() {
            var o = {};
            for (var p in win.over) if (!m[p]) o[p] = win.over[p];         // a song from outside the library: nothing else knows
            return win._put(win.marks.filter(function (x) { return x.n > what.from; }), m, o);
        }
        over();                                                            // marks written since, into the new records
        yield;
        win.byPath = m;
        win.sorts.rows = null;
        yield;
        win.marks = win.marks.filter(function (x) { return x.n > what.from; });
        var o = over();
        win.lib = j;
        if (Object.keys(o).length || Object.keys(win.over).length) win.over = o;
        win.listSig = win.marks.length ? "" : what.sig;
        win.loaded = true;
        win.sorts.ready = [];
        win.sorts.albums = null;
        win.marks.forEach(function (x) { x.asked = false; });
        if (win.marks.length) smartSoon.restart();
        if (j.notices && j.notices.length) win.showNotices(j.notices);
        win.enrich(j.pending);
    }
    function _listed() {
        win.parting = null;
        win.partLines = [];
        win.loading = false;
        win.loadTried = true;
        win.careToo();
        win.workOut();
        if (win.reloadAgain) { win.reloadAgain = false; win.refresh(); }
    }
    // SORTING IN SLICES (T-0169). 30,000 songs by title kept the whole shell waiting for 1.6 s: ML.cmp() folds and compares four texts
    // each time. Here every different text gets its place in the alphabet once, and songs are compared by numbers. The order is
    // ML.cmp()'s. As a generator it stops every few hundred steps, so it is done between two frames; sortedRows() runs it through.
    function* _merge(a, less) {
        var b = a.slice(), n = a.length, step = 0;
        for (var w = 1; w < n; w *= 2) {
            for (var lo = 0; lo < n; lo += 2 * w) {
                var mid = Math.min(lo + w, n), hi = Math.min(lo + 2 * w, n), i = lo, j = mid;
                for (var k = lo; k < hi; k++) {
                    b[k] = i < mid && (j >= hi || !less(a[j], a[i])) ? a[i++] : a[j++];
                    if ((++step & 255) === 0) yield;
                }
            }
            var t = a; a = b; b = t;
        }
        return a;
    }
    function* _each(rows, make) {
        var out = [];
        for (var i = 0; i < rows.length; i++) { out.push(make(rows[i], i)); if ((i & 1023) === 1023) yield; }
        return out;
    }
    function* _places(rows, field) {
        var seen = Object.create(null), all = [], out = [], i, x;
        for (i = 0; i < rows.length; i++) {
            x = ML.fold(rows[i][field]);
            out.push(x);
            if (seen[x] === undefined) { seen[x] = 0; all.push(x); }
            if ((i & 255) === 255) yield;
        }
        all = yield* win._merge(all, function (p, q) { return p.localeCompare(q) < 0; });
        for (i = 0; i < all.length; i++) {
            seen[all[i]] = i > 0 && all[i - 1].localeCompare(all[i]) === 0 ? seen[all[i - 1]] : i;
            if ((i & 255) === 255) yield;
        }
        for (i = 0; i < out.length; i++) { out[i] = seen[out[i]]; if ((i & 1023) === 1023) yield; }
        return out;
    }
    // The rows in order for each of `wants` ({ key, desc }): a list of { rows, key, desc, out }.
    function* sortSteps(rows, wants) {
        var texts = ["title", "artist", "album", "genre", "format"], of = {}, done = [], disc = yield* win._each(rows, function (t) { return (t.disc || 1) * 1000 + (t.track || 999); });
        yield;
        for (var w = 0; w < wants.length; w++) {
            var key = wants[w].key, main = null, need = key === "title" ? ["title"] : ["title", "album"];
            if (texts.indexOf(key) >= 0 && need.indexOf(key) < 0) need.push(key);
            for (var f = 0; f < need.length; f++) if (!of[need[f]]) of[need[f]] = yield* win._places(rows, need[f]);
            if (texts.indexOf(key) >= 0) main = of[key];
            else if (key === "track") main = disc;
            else if (key === "loved") main = yield* win._each(rows, function (t) { return t.loved ? 1 : 0; });
            else if (["year", "plays", "rating", "added", "last", "duration"].indexOf(key) >= 0) main = yield* win._each(rows, function (t) { return t[key] || 0; });
            else main = yield* win._each(rows, function () { return 0; });
            yield;
            var album = of.album, title = of.title, down = wants[w].desc ? -1 : 1, plain = key === "title";
            var at = yield* win._merge(yield* win._each(rows, function (t, i) { return i; }), function (x, y) {
                var r = main[x] - main[y];
                if (r === 0 && !plain) { r = album[x] - album[y]; if (r === 0) r = disc[x] - disc[y]; if (r === 0) r = title[x] - title[y]; }
                return r * down < 0;
            });
            yield;
            done.push({ rows: rows, key: key, desc: !!wants[w].desc, out: yield* win._each(at, function (i) { return rows[i]; }) });
            yield;
        }
        return done;
    }
    // Orders that were worked out in slices, for the bindings that ask for them in the next moment. Not a property of its own:
    // a list that read it would be sorted again each time it changes.
    readonly property var sorts: ({ ready: [], rows: null, albums: null, move: null })
    function sortedRows(rows, key, desc) {
        if (!key || key === "none") return rows;
        var ready = win.sorts.ready;
        for (var i = 0; i < ready.length; i++)
            if (ready[i].rows === rows && ready[i].key === key && ready[i].desc === !!desc) return ready[i].out.slice();
        var g = win.sortSteps(rows, [{ key: key, desc: desc }]), s = g.next();
        while (!s.done) s = g.next();
        return s.value[0].out;
    }

    // Can anybody see it? Minimised, on another desktop, or with every screen off (T-0297), Qt still calls the window visible.
    property bool away: win.awayHidden
    readonly property bool awayHidden: {
        if (PowerState.allScreensOff) return true;
        var h = win.hyprTop;
        if (!h || !h.workspace) return false;
        var n = String(h.workspace.name || "");
        return n.indexOf("special:minimized") === 0 || (h.workspace.active === false && n.indexOf("special") !== 0);
    }
    readonly property bool seen: (win.visible && !win.away) || (miniWin.visible && !PowerState.allScreensOff)
    readonly property bool anyUp: win.visible || miniWin.visible        // a sleep timer needs the clock whichever of the two is up
    onSeenChanged: {
        if (!win.seen) return;
        win.pollNow();
        if (win.listLater) { win.listLater = false; win.refresh(); }
        if (win.lookLater) { win.lookLater = false; win.look(); }
    }

    // Hearts, stars or play counts that were damaged and set aside: said once, until the person has seen it.
    property bool noticesShown: false
    function showNotices(rows) {
        if (ask.shown || win.noticesShown) return;
        win.noticesShown = true;                // "later" is the next time Media starts, not the next listing
        ask.show({ title: qsTr("A saved file was damaged"), body: rows.map(function (r) { return r.text; }).join("\n\n"),
                   choices: [{ id: "ok", label: qsTr("Got it") }], defaultId: "ok", cancelLabel: qsTr("Remind me later") },
                 function (id) { if (id === "ok") win.run(["ack-notices"].concat(rows.map(function (r) { return r.file; }))); });
    }
    function sheetsRef() { return sheets; }
    property bool enriching: false
    // Lengths the songs do not say themselves are read in short runs with a pause in between, and listed when all are in, or
    // after ten minutes. A run that got nowhere (files that can not be read) is not tried again for the same songs.
    property int stuckAt: -1
    property double readSince: 0
    function enrich(pending) {
        if (!(pending > 0) || win.looking || win.enriching || moreSoon.running || pending === win.stuckAt) return;
        win.readSince = Date.now();
        win._more();
    }
    function _more() {
        win.enriching = true;
        win.run(["enrich"], function (j) {
            var left = j ? (j.left || 0) : 0, moved = !!j && (j.done || 0) > 0;
            if (!moved) win.stuckAt = left;
            if (moved && left > 0) moreSoon.restart();
            else win.enriching = false;
            if (moved && (left === 0 || Date.now() - win.readSince > 600000)) { win.readSince = Date.now(); win.refresh(); }
        });
    }
    Timer { id: moreSoon; interval: 20000; onTriggered: if (win.enriching) win._more() }
    property int careAsked: 0
    function refreshCare() { var n = ++win.careAsked; win.run(["care"], function (j) { if (n === win.careAsked) win.care = j || ({}); }); }      // the last one asked counts
    function careToo() { if (win.page === "care" || win.page === "sources") win.refreshCare(); }        // after every listing: its figures stand beside the songs
    Timer { id: refreshSoon; interval: 450; onTriggered: win.refresh() }
    Timer { id: lookSoon; interval: 450; onTriggered: win.look() }

    // Hearts and stars: drawn at once, written in the background, and put into the library at hand. It is not listed again for
    // them: at 10,000 songs that walked every folder and then held the whole shell for a second and a half.
    property var over: ({})                // path -> what was given since the last listing (the `t` of a row is a copy)
    property var marks: []                 // the same in order, { n, paths, patch, asked }, until a listing is sure to have them
    property int markN: 0
    property int marksWritten: 0           // every mark up to this one is on disk
    function lovedOf(t) { var o = win.over[t.path]; return o && o.loved !== undefined ? o.loved : !!t.loved; }
    function ratingOf(t) { var o = win.over[t.path]; return o && o.rating !== undefined ? o.rating : (t.rating || 0); }
    function _put(marks, records, over) {
        var o = Object.assign({}, over);
        marks.forEach(function (k) {
            k.paths.forEach(function (p) {
                if (records[p]) Object.assign(records[p], k.patch);
                o[p] = Object.assign({}, o[p], k.patch);
            });
        });
        return o;
    }
    function _mark(paths, patch, args) {
        var k = { n: ++win.markN, paths: paths, patch: patch }, left = 0, bad = false, told = false;
        var was = paths.map(function (p) { var t = win.byPath[p] || { path: p }; return { loved: win.lovedOf(t), rating: win.ratingOf(t) }; });
        win.marks.push(k);
        win.listSig = "";                      // what we show is no longer what was listed
        win.over = win._put([k], win.byPath, win.over);
        if (patch[win.songsSort] !== undefined) win.dealt++;
        if (win.curTable && patch[win.curTable.sortKey] !== undefined) win.handed++;
        smartSoon.restart();
        win.parts(paths, 1e9).forEach(function (part) {
            left++;
            win.runInLine("marks", args.concat(part), function (j) {
                if (!j || !j.ok) bad = true;
                if (j && j.error) { told = true; win.say(String(j.error)); }
                if (--left) return;
                win.marksWritten = k.n;
                if (!bad) return;
                // not written: taken back at once, whether or not a listing can be had, then what is on the disk is shown
                win.marks = win.marks.filter(function (x) { return x !== k; });
                paths.forEach(function (p, i) {
                    var back = {};
                    for (var key in patch) if (!win.marks.some(function (x) { return x.n > k.n && x.patch[key] !== undefined && x.paths.indexOf(p) >= 0; })) back[key] = was[i][key];
                    win.over = win._put([{ paths: [p], patch: back }], win.byPath, win.over);
                });
                if (patch[win.songsSort] !== undefined) win.dealt++;
                if (win.curTable && patch[win.curTable.sortKey] !== undefined) win.handed++;
                win.marks.forEach(function (x) { x.asked = false; });
                if (!told) win.say(patch.rating !== undefined ? qsTr("The stars could not be saved.") : qsTr("That could not be saved. Your liked songs are as they were."));
                win.refresh();
            });
        });
    }
    function love(paths, on) {
        paths = win.list(paths);
        if (!paths.length) return;
        win._mark(paths, { loved: on }, ["love", on ? "on" : "off"]);
        win.say(on ? (paths.length === 1 ? qsTr("Liked") : qsTr("Liked %1 songs").arg(paths.length))
                   : (paths.length === 1 ? qsTr("No longer liked") : qsTr("%1 songs no longer liked").arg(paths.length)));
    }
    function rate(paths, n) {
        paths = win.list(paths);
        if (!paths.length) return;
        win._mark(paths, { rating: n }, ["rate", String(n)]);
    }
    // The smart playlists that ask for hearts or stars, a moment after the last one was given.
    Timer { id: smartSoon; interval: 120; onTriggered: win.smartAgain() }
    function smartAgain() {
        var asked = {}, changed = false;
        win.marks.forEach(function (k) {
            if (!k.asked) k.paths.forEach(function (p) { asked[p] = true; });
            k.asked = true;
        });
        var all = (win.lib.smart || []).map(function (d) {
            if (d.sort !== "rating" && !d.rules.some(function (r) { return r && (r.field === "loved" || r.field === "rating"); })) return d;
            var ps = win.smartPaths(d, asked), art = [];
            if (ps.join("\n") === d.paths.join("\n")) return d;
            changed = true;
            for (var i = 0; i < ps.length && i < 40 && art.length < 4; i++) {
                var a = win.byPath[ps[i]].art;
                if (a && art.indexOf(a) < 0) art.push(a);
            }
            return Object.assign({}, d, { paths: ps, count: ps.length, art: art });
        });
        if (changed) win.lib = Object.assign({}, win.lib, { smart: all });
    }
    // What one of them holds now, as the next listing will have it (media-io.py, _smart_eval). Only the songs just marked are
    // asked again. A full playlist is worked out anew when one of its own songs may have to make room for one beyond its limit.
    function smartPaths(d, asked) {
        var now = Math.floor(Date.now() / 1000), by = d.sort || "added", had = {}, anew = false;
        function low(x) { x = String(x || "").toLowerCase(); return /[ßς]/.test(x) ? x.replace(/ß/g, "ss").replace(/ς/g, "σ") : x; }
        var hits = d.rules.filter(function (r) { return r && ML.FIELDS.some(function (f) { return f.value === r.field; }); }).map(function (r) {
            var kind = ML.fieldKind(r.field), v = low(r.value);
            var q = kind === "date" ? { field: r.field, op: r.op, value: parseInt(r.value, 10) } : r;
            if (kind !== "text") return function (t) { return ML.ruleMatch(t, q, now); };
            return function (t) {                                         // ML.ruleMatch reads é as e; the helper does not
                var x = low(t[r.field]);
                return ({ is: x === v, isnot: x !== v, contains: x.indexOf(v) >= 0, notcontains: x.indexOf(v) < 0, starts: x.indexOf(v) === 0 })[r.op] === true;
            };
        });
        function fits(t) {
            function hit(h) { return h(t); }
            return !hits.length || (d.match === "any" ? hits.some(hit) : hits.every(hit));
        }
        function key(t) {
            if (by === "random") return had[t.path] || 1e9;               // shuffled: the order it has, new songs last
            if (["added", "last", "plays", "rating", "year"].indexOf(by) >= 0) return -(t[by] || 0);
            return ["title", "artist", "album"].indexOf(by) >= 0 ? low(t[by]) : 0;
        }
        d.paths.forEach(function (p, i) { had[p] = i + 1; });
        if (d.limit > 0 && d.paths.length >= d.limit)
            for (var p in asked) if (had[p] && (by === "rating" || !fits(win.byPath[p]))) { anew = true; break; }
        // equal songs stay in the library's order; this engine's sort does not see to that itself
        var rows = win.tracks.filter(function (t) { return anew || asked[t.path] ? fits(t) : had[t.path] > 0; })
                             .map(function (t, i) { return { path: t.path, i: i, key: key(t) }; })
                             .sort(function (x, y) { return x.key < y.key ? -1 : x.key > y.key ? 1 : x.i - y.i; });
        return (d.limit > 0 ? rows.slice(0, d.limit) : rows).map(function (x) { return x.path; });
    }

    // ══ NAVIGATION ══════════════════════════════════════════════════════════
    // page: home songs albums artists genres playlists recent loved history kept
    //       now queue radio sources sound care detail search
    property string page: "home"
    property var detail: ({})              // { kind, key } for page "detail"
    readonly property string viewSig: win.page + "|" + (win.detail.kind || "") + "|" + (win.detail.key || "")
    property var backStack: []
    property var fwdStack: []
    property var visited: ({ home: true })
    function _push() {
        var b = win.backStack.slice();
        b.push({ page: win.page, detail: win.detail });
        if (b.length > 60) b.shift();
        win.backStack = b;
        win.fwdStack = [];
    }
    function go(p) {
        if (p === win.page && p !== "detail") return;
        win._push();
        win._set(p, {});
    }
    function _set(p, d) {
        win.page = p;
        win.detail = d || {};
        var v = Object.assign({}, win.visited); v[p] = true; win.visited = v;
        win.sel = ({});
        win.selAnchor = -1;
        if (p !== "search" && win.query.length) { win.query = ""; head.field.text = ""; }
        if (p === "care" || p === "sources") win.refreshCare();
        if (p === "sound") { win.loadEq(); win.loadDevices(); win.loadPresets(); win.loadPrefs(); }
    }
    function back() {
        if (!win.backStack.length) return;
        var b = win.backStack.slice(), it = b.pop();
        win.backStack = b;
        var f = win.fwdStack.slice(); f.push({ page: win.page, detail: win.detail }); win.fwdStack = f;
        win._set(it.page, it.detail);
    }
    function forward() {
        if (!win.fwdStack.length) return;
        var f = win.fwdStack.slice(), it = f.pop();
        win.fwdStack = f;
        var b = win.backStack.slice(); b.push({ page: win.page, detail: win.detail }); win.backStack = b;
        win._set(it.page, it.detail);
    }
    function openDetail(kind, key) {
        win._push();
        win._set("detail", { kind: kind, key: key });
    }
    // is this page one of that kind ("album", "folder", …)?
    function inside(kind) { return win.page === "detail" && win.detail.kind === kind; }
    function albumKey(a) { return (a.title || "") + "␟" + (a.artist || ""); }
    function openCollection(kind, it) {
        if (kind === "album") win.openDetail("album", win.albumKey(it));
        else win.openDetail(kind, it.name);
    }
    function openArtist(name) { if (name) win.openDetail("artist", name); }
    function openGenre(name) { if (name) win.openDetail("genre", name); }
    function openAlbumOf(t) {
        var aa = (t.albumArtist || t.artist || "").trim();
        var al = win.lib.albums || [];
        for (var i = 0; i < al.length; i++)
            if (al[i].title.toLowerCase() === String(t.album || "Unknown album").toLowerCase()
                    && al[i].artist.toLowerCase() === aa.toLowerCase()) { win.openDetail("album", win.albumKey(al[i])); return; }
        for (var k = 0; k < al.length; k++)
            if (al[k].paths.indexOf(t.path) >= 0) { win.openDetail("album", win.albumKey(al[k])); return; }
    }
    function findAlbum(key) {
        var al = win.libAlbums;
        for (var i = 0; i < al.length; i++) if (win.albumKey(al[i]) === key) return al[i];
        return null;
    }
    function findNamed(list, name) {
        list = list || [];
        for (var i = 0; i < list.length; i++) if (list[i].name === name) return list[i];
        return null;
    }
    // A page sorts the rows it gets from here. When it sorts them by hearts or stars and one is given, they are handed over anew.
    property int handed: 0
    function rowsOf(paths) {
        var out = [];
        var made = win.handed >= 0 ? win.sorts.rows : null;
        if (made && made.paths === paths && made.by === win.byPath) return made.out.slice();
        paths = win.list(paths);
        var by = win.byPath;                   // read once: the engine looks it up on the window each time
        for (var i = 0; i < paths.length; i++) {
            var t = by[paths[i]];
            out.push(t ? t : win.stubTrack(paths[i]));
        }
        return out;
    }
    // The same in slices, for the moment a long queue or library is taken over.
    function* rowSteps(paths, by) {
        var out = [];
        for (var i = 0; i < paths.length; i++) {
            var t = by[paths[i]];
            out.push(t ? t : win.stubTrack(paths[i]));
            if ((i & 1023) === 1023) yield;
        }
        win.sorts.rows = { paths: paths, by: by, out: out };
    }
    function stubTrack(p) {
        var nm = String(p).split("/").pop().replace(/\.[^.]+$/, "");
        var stream = String(p).indexOf("://") > 0;
        return { path: p, title: stream ? win.stationName(p) : nm, artist: "", album: "", duration: 0, art: "", stream: stream };
    }
    function stationName(url) {
        var r = win.lib.radio || [];
        for (var i = 0; i < r.length; i++) if (r[i].url === url) return r[i].name;
        return url;
    }

    // ══ SELECTION / SEARCH / SORT ═══════════════════════════════════════════
    property var sel: ({})
    property int selAnchor: -1
    property var curTable: null
    property bool ownDrag: false
    property string query: ""
    // Esc / clearing the field goes back to exactly where the search began
    // (a playlist page included), not to Home.
    property var beforeSearch: ({ page: "home", detail: {} })
    readonly property MediaFinder finder: MediaFinder { app: win; onFound: if (win.playFound) { win.playFound = false; win.playBest(); } }
    property bool playFound: false            // Enter came before the answer was there: the best hit plays when it is
    function setQuery(t) {
        if (t.length && win.page !== "search") { win.beforeSearch = { page: win.page, detail: win.detail }; win._set("search", {}); }
        win.playFound = false;
        win.query = t;
        if (!t.length && win.page === "search") win._set(win.beforeSearch.page, win.beforeSearch.detail);
    }
    property string songsSort: SettingsStore.stringValue("app_media_songs_sort", "title")
    property bool songsDesc: SettingsStore.boolValue("app_media_songs_desc", false)
    property string albumsSort: SettingsStore.stringValue("app_media_albums_sort", "title")
    property string artistsSort: SettingsStore.stringValue("app_media_artists_sort", "name")
    function sortStartsDown(k) { return ["plays", "added", "rating", "last", "loved"].indexOf(k) >= 0; }
    function setSongsSort(k) {
        var desc = win.songsSort === k ? !win.songsDesc : win.sortStartsDown(k);
        var set = function () {
            win.songsSort = k;
            win.songsDesc = desc;
            win.sorts.ready = [];
            SettingsStore.setValue("app_media_songs_sort", win.songsSort);
            SettingsStore.setValue("app_media_songs_desc", win.songsDesc);
        };
        var mark = k === "loved" || k === "rating";
        if (win.tracks.length < 2000) { set(); return; }
        // desc is set second: both orders are ready, so neither step has to sort
        win.slices((function* () {
            win.sorts.ready = yield* win.sortSteps(win.tracks, mark ? [{ key: "album", desc: false }] : [{ key: k, desc: desc }, { key: k, desc: win.songsDesc }].slice(0, desc === win.songsDesc ? 1 : 2));
        })(), set);
    }
    // By hearts or stars, equal songs stand in album order. That order is sorted once, and a heart or star only deals the songs
    // out over it again (3 ms for 10,000 songs; sorting them takes a second).
    property int dealt: 0
    readonly property bool songsByMark: win.songsSort === "loved" || win.songsSort === "rating"
    readonly property var albumOrder: win.songsByMark ? win.sortedRows(win.tracks, "album", false) : []
    readonly property var songsRows: {
        if (!win.songsByMark) return win.sortedRows(win.tracks, win.songsSort, win.songsDesc);
        var piles = [[], [], [], [], [], []], loved = win.songsSort === "loved";
        if (win.dealt >= 0) win.albumOrder.forEach(function (t) { piles[loved ? (t.loved ? 1 : 0) : Math.max(0, Math.min(5, t.rating || 0))].push(t); });
        var out = [].concat.apply([], piles);
        return win.songsDesc ? out.reverse() : out;
    }
    // The parts of the library the long lists below are made of. They stay the same arrays when only a smart playlist changes,
    // and nothing is sorted again then.
    readonly property var libAlbums: win.lib.albums || []
    readonly property var libArtists: win.lib.artists || []
    readonly property var libHistory: win.lib.history || []
    function albumOrderBy(k) {
        return function (x, y) {
            if (k === "artist") return ML.fold(x.artist).localeCompare(ML.fold(y.artist)) || (x.year - y.year);
            if (k === "year") return (y.year || 0) - (x.year || 0) || ML.fold(x.title).localeCompare(ML.fold(y.title));
            if (k === "added") return (y.added || 0) - (x.added || 0);
            if (k === "plays") return (y.plays || 0) - (x.plays || 0);
            return ML.fold(x.title).localeCompare(ML.fold(y.title));
        };
    }
    readonly property var albumsShown: {
        var made = win.sorts.albums, all = win.libAlbums, k = win.albumsSort;
        if (made && made.all === all && made.key === k) return made.out.slice();
        return all.slice().sort(win.albumOrderBy(k));
    }
    readonly property var artistsShown: {
        var a = win.libArtists.slice(), k = win.artistsSort;
        a.sort(function (x, y) {
            if (k === "count") return y.count - x.count;
            if (k === "plays") return (y.plays || 0) - (x.plays || 0);
            if (k === "added") return (y.added || 0) - (x.added || 0);
            return ML.fold(x.name).localeCompare(ML.fold(y.name));
        });
        return a;
    }
    readonly property var newest: win.sortedRows(win.tracks, "added", true).slice(0, 400)
    readonly property var recentRows: win.handed >= 0 ? win.newest.slice() : []
    readonly property var lovedRows: {
        var over = win.over;                   // lovedOf(), with `over` read once and not for each of 30,000 songs
        return win.tracks.filter(function (t) { var o = over[t.path]; return o && o.loved !== undefined ? o.loved : !!t.loved; });
    }
    readonly property var keptRows: win.handed >= 0 ? win.tracks.filter(function (t) { return t.kept; }) : []
    readonly property var historyRows: {
        var h = win.libHistory, out = [];
        for (var i = 0; i < h.length; i++) {
            var t = win.byPath[h[i].path];
            if (t) out.push(Object.assign({}, t, { _when: h[i].t, path: t.path }));
        }
        return out;
    }
    readonly property var recentlyPlayedAlbums: {
        var seen = {}, out = [], h = win.libHistory;
        for (var i = 0; i < h.length && out.length < 12; i++) {
            var t = win.byPath[h[i].path];
            if (!t) continue;
            var k = (t.album || "") + "␟" + (t.albumArtist || t.artist || "");
            if (seen[k]) continue;
            seen[k] = true;
            var a = win.findAlbum(k);
            if (a) out.push(a);
        }
        return out;
    }
    // the songs of a folder, as its records stand in it
    function folderRows(dir) { return win.sortedRows(win.tracks.filter(function (t) { return ML.inFolder(t.path, dir); }), "album", false); }
    readonly property var allPlaylists: (win.lib.smart || []).concat(win.lib.playlists || [])

    // ══ PLAYER ══════════════════════════════════════════════════════════════
    // Our own player (mpv over its socket) first; another MPRIS player
    // (a browser, Spotify) when ours is not playing — that is the multi-source
    // half: the deck drives whatever is playing on the machine.
    property var ipc: ({ alive: false })
    readonly property bool viaIpc: win.ipc.alive === true && win.ipc.idle !== true && (win.ipc.count || 0) > 0
    readonly property bool otherSource: !win.viaIpc && MediaSource.hasPlayer && MediaSource.sourceLabel !== "Media"
    readonly property bool hasSession: !win.viaIpc && !win.otherSource && !!(win.ipc.session && win.ipc.session.count > 0)
    readonly property bool isPlaying: win.viaIpc ? !win.ipc.paused : (win.otherSource ? MediaSource.playing : false)
    property real posBase: 0
    property real posAt: 0
    property real posTick: 0
    readonly property real posSec: {
        var t = win.posTick;   // re-evaluate on the local clock
        if (win.viaIpc) return win.ipc.paused ? win.posBase : Math.min(win.lenSec || 1e9, win.posBase + (Date.now() - win.posAt) / 1000 * (win.ipc.speed || 1));
        if (win.otherSource) return MediaSource.positionSec();
        if (win.hasSession) return win.ipc.session.pos || 0;
        return 0;
    }
    readonly property real lenSec: win.viaIpc ? Number(win.ipc.dur || 0)
                                 : (win.otherSource ? MediaSource.lengthSec
                                 : (win.hasSession && win.sessionTrack ? (win.sessionTrack.duration || 0) : 0))
    readonly property real progress: win.lenSec > 0 ? Math.max(0, Math.min(1, win.posSec / win.lenSec)) : 0
    readonly property string curPath: win.viaIpc ? String(win.ipc.path || "") : (win.hasSession ? String(win.ipc.session.path || "") : "")
    readonly property var sessionTrack: win.hasSession ? (win.byPath[win.ipc.session.path] || null) : null
    readonly property var curTrack: win.curPath.length ? (win.byPath[win.curPath] || win.stubTrack(win.curPath)) : null
    readonly property string shownTitle: win.curTrack ? (win.curTrack.stream && win.ipc.title ? String(win.ipc.title) : win.curTrack.title)
                                       : (win.otherSource ? MediaSource.displayTitle : "")
    readonly property string shownSub: win.curTrack ? (win.curTrack.stream ? win.stationName(win.curPath) : (win.curTrack.artist || ""))
                                     : (win.otherSource ? MediaSource.displaySubtitle : "")
    readonly property string shownAlbum: win.curTrack ? (win.curTrack.album || "") : (win.otherSource ? MediaSource.album : "")
    readonly property string artNow: win.curTrack ? (win.curTrack.art || "") : (win.otherSource ? MediaSource.artUrl : "")
    readonly property real volume: win.viaIpc ? Number(win.ipc.volume || 0) : win.cfgVolume
    property real cfgVolume: 80
    readonly property bool muted: win.viaIpc && win.ipc.mute === true
    readonly property string loopMode: win.viaIpc ? String(win.ipc.loop || "off") : (win.otherSource ? MediaSource.repeatMode.toLowerCase() : "off")
    property bool shuffle: SettingsStore.boolValue("app_media_shuffle", false)
    readonly property real speed: win.viaIpc ? Number(win.ipc.speed || 1) : 1
    readonly property var qrows: {
        return win.rowsOf(win.viaIpc || win.hasSession ? win.qPaths : []);
    }
    // The songs of the queue, all of them: the helper names them again only when they are not the ones we have (qSig).
    // qIds is the player's own name for each place (none for a saved session): it tells two copies of one song apart.
    property var qPaths: []
    property var qIds: []
    property string qSig: ""
    property var qMarked: ({ paths: [], ids: [] })     // the last list that had songs: the rows marked in Up Next are rows of it
    property var byHand: []                            // songs that were taken out in this window, by name
    signal queueMoved(var move)                        // to every table that shows Up Next, also one on a page that is hidden
    function takeQueue(j) {
        var q = j.alive ? j : (j.session || {}), songs = j.alive ? q.playlist : q.paths;
        if (songs) {
            var now = { paths: songs, ids: q.ids || [] };
            win.qPaths = now.paths;
            win.qIds = now.ids;
            if (songs.length) {                // none for a moment (the player starts anew): the marks wait for the next list
                var made = win.sorts.move;
                var move = made && made.was === win.qMarked && made.hand === win.byHand && made.paths === songs ? made.out : win.queueMove(win.qMarked, now);
                win.qMarked = now;
                win.byHand = win.byHand.filter(function (n) { return (now.ids.length ? now.ids : now.paths).indexOf(n) >= 0; });
                if (win.curTable && win.curTable.mode === "queue" && win.selAnchor >= 0) win.selAnchor = move.at[win.selAnchor] ?? -1;
                win.queueMoved(move);
            }
        }
        win.qSig = songs || win.qSig === q.queueSig ? String(q.queueSig || "") : "";      // not the ones we have: ask for them all
    }
    readonly property int qIndex: win.viaIpc ? (win.ipc.index || 0) : (win.hasSession ? (win.ipc.session.index || 0) : -1)
    // Another player tells what it plays and nothing of what comes after it (MPRIS has no word for that): say so, not "empty".
    readonly property string elsewhere: win.otherSource ? MediaSource.sourceLabel : ""
    readonly property string elsewhereTitle: qsTr("Playing in %1").arg(win.elsewhere)
    readonly property string elsewhereBody: qsTr("What comes next is decided there. Play something from your library, and Up Next shows it here.")
    readonly property var upNext: win.qrows.slice(Math.max(0, win.qIndex + 1))
    readonly property real upNextSec: {
        var s = 0, next = win.upNext;
        for (var i = 0; i < next.length; i++) s += next[i].duration || 0;
        return s;
    }
    readonly property real queueLeft: win.upNextSec + Math.max(0, win.lenSec - win.posSec)
    // while lengths are still being read a sum would be too small: then only the number of songs is said
    function timed(rows) { return !(win.enriching || (win.lib.pending || 0) > 0) || rows.every(function (t) { return t.duration > 0; }); }
    readonly property string comingWords: qsTr("%1 coming").arg(ML.count(win.upNext.length)) + (win.timed(win.upNext) ? "  ·  " + ML.fmtLong(win.queueLeft) : "")

    Timer {
        id: statTimer
        // Hidden, only what plays is asked about, and rarely: a sleep timer needs the clock. What else starts or stops is heard
        // from the session bus (below).
        running: win.seen || (win.anyUp && (win.viaIpc && win.isPlaying || win.sleepMode !== ""))
        interval: win.sleepMode !== "" || (win.seen && win.viaIpc && win.isPlaying) ? 1000 : (win.seen ? 3000 : 10000)
        repeat: true; triggeredOnStart: true
        onTriggered: win.pollNow(true)
    }
    Connections {
        target: MediaSource
        function onPlayingChanged() { if (win.visible || miniWin.visible) win.pollNow(); }
        function onHasPlayerChanged() { if (win.visible || miniWin.visible) win.pollNow(); }
    }
    Timer { interval: 250; running: win.isPlaying && (win.seen || (win.anyUp && win.sleepMode !== "")); repeat: true; onTriggered: win.posTick = Date.now() }
    property bool polling: false
    property bool bridgeChecked: false
    // `light`: the timer asks. The whole queue is looked through once in 15 times then, or when its length has changed.
    function pollNow(light) {
        if (win.polling) { if (light !== true) win.pollAgain = true; return; }     // something was changed: that answer may be older
        win.polling = true;
        win.fullPoll = light === true ? (win.fullPoll + 1) % 15 : 0;
        win.run(["status"].concat(win.bridgeChecked ? [] : ["full"], win.qSig.length ? ["have=" + win.qSig] : [],
                                  win.fullPoll && win.viaIpc && win.qSig.length ? ["count=" + win.qPaths.length] : []), function (j) {
            var songs = j ? (j.alive ? j.playlist : (j.session || {}).paths) : null;
            if (!songs || songs.length < 2000) { win._polled(j); return; }
            // a long list: its text was read in this turn of the loop, the rest is made ready in slices and then taken over
            win.sliced.unshift({ gen: win._pollSteps(j, songs), then: function () { win.polling = false; } });
            sliceTimer.start();
        });
    }
    property int fullPoll: 0
    property bool pollAgain: false        // the whole queue was wanted (a shuffle, a next) while a question was under way
    onPollingChanged: if (!win.polling && win.pollAgain) { win.pollAgain = false; Qt.callLater(win.pollNow); }
    function* _pollSteps(j, songs) {
        yield;
        yield* win.rowSteps(songs, win.byPath);
        yield;
        var was = win.qMarked, hand = win.byHand, now = { paths: songs, ids: (j.alive ? j.ids : j.session.ids) || [] };
        win.sorts.move = { was: was, hand: hand, paths: songs, out: win.queueMove(was, now) };
        yield;
        win._polled(j);
        win.sorts.rows = null;
        win.sorts.move = null;
    }
    function _polled(j) {
        win.polling = false;
        if (!j || j.busy) {                   // the player had no time to answer: what we have stays
            if (win.fullPoll === 0) win.fullPoll = 14;     // and the whole queue is still to be asked for: the timer does it next
            return;
        }
        if (j.alive) win.bridgeChecked = true;
        var was = win.curPath;
        // the last song has just ended, and it is to end there
        if (win.viaIpc && !win.ipc.paused && j.alive && j.idle && j.count > 0 && !win.keepPlaying && win.sleepMode === "") win.say(qsTr("That was the last song."));
        win.takeQueue(j);
        win.ipc = j;
        win.posBase = Number(j.pos || 0);
        win.posAt = Date.now();
        if (j.alive && j.volume !== undefined) win.cfgVolume = Number(j.volume);
        if (win.curPath !== was) win.loadLyrics();
    }
    // Cap concurrent ctl helper processes and coalesce waiting commands by op so a held key or blocked lock
    // never spawns unbounded python3 helpers while guaranteeing the latest command runs when a slot frees.
    property int ctlInFlight: 0
    readonly property int ctlMaxInFlight: 3
    property var ctlQueue: []
    function _ctlKey(args) {
        var op = args && args.length ? String(args[0]) : "";
        if (op === "seek-abs" || op === "seek") return "seek";
        if (op === "vol" || op === "volume") return "volume";
        return op;
    }
    function _ctlStart(item) {
        win.ctlInFlight++;
        win.run(["ctl"].concat(item.args), function (j) {
            win.ctlInFlight = Math.max(0, win.ctlInFlight - 1);
            try {
                win.sayOf(j);
                if (item.after) item.after(j);
                win.pollNow();
            } finally {
                win._ctlPump();
            }
        });
    }
    function _ctlPump() {
        while (win.ctlInFlight < win.ctlMaxInFlight && win.ctlQueue.length > 0) {
            win._ctlStart(win.ctlQueue.shift());
        }
    }
    function ctl(args, after) {
        var item = { key: win._ctlKey(args), args: Array.prototype.slice.call(args || []), after: after || null };
        if (win.ctlInFlight < win.ctlMaxInFlight) {
            win._ctlStart(item);
            return;
        }
        var q = win.ctlQueue;
        for (var i = 0; i < q.length; i++) {
            if (q[i].key === item.key) { q.splice(i, 1); break; }
        }
        q.push(item);
    }
    // what the helper has to say about a press: why it could not, or that this was the last song
    function sayOf(j) { if (j && (j.said || j.ok === false && j.error)) win.say(String(j.said || j.error)); }

    // What names songs by their place in the queue waits for what is changing the queue already. By then they may stand
    // somewhere else than in the list they were chosen from (`was`; the one on screen when it is left out): the player is
    // asked for its list first, and `make` gives the helper's jobs for the places where the songs `rows` are now (-1: gone).
    // `named` is a place as the helper takes it, with the player's name for it: is it another song by then, nothing is done.
    function ctlAtRows(rows, was, make) {
        was = was || { paths: win.qPaths, ids: win.qIds, sig: win.qSig };
        var done = function (j) {
            if (j && j.ok === false && j.error) win.say(String(j.error));
            win.pollNow();
        };
        win.runInLine("player", ["status"].concat(was.sig.length ? ["have=" + was.sig] : []), null, "", function (j) {
            if (!j) return [];                 // no word of where they are: better none than the wrong one
            var now = j.alive && j.playlist ? { paths: j.playlist, ids: j.ids || [] } : was;    // no list: it is the one we had
            var named = function (i) { return now.ids.length ? i + "@" + now.ids[i] : String(i); };
            return make(now === was ? rows : win.placesNow(rows, was, now), named).map(function (args) { return { args: ["ctl"].concat(args), cb: done }; });
        });
    }
    // What became of the rows of the list `was`: `at` is where each of them is in the list `now` (-1: gone), `paths` what they
    // were, `byHand` tells whether a row was taken out in this window, `cameIn` where a song stands that was not in `was`.
    function queueMove(was, now) {
        var had = Object.create(null), names = was.ids.length ? was.ids : was.paths, out = win.byHand;
        was.ids.forEach(function (id) { had[id] = true; });
        // all songs have new names (another player, the same list loaded again): then they are known by their paths
        if (!now.ids.some(function (id) { return had[id] === true; })) was = { paths: was.paths, ids: [] };
        var at = win.placesNow(was.paths.map(function (p, i) { return i; }), was, now), old = {};
        at.forEach(function (i) { old[i] = true; });
        return { at: at, paths: was.paths, byHand: function (r) { return out.indexOf(names[r]) >= 0; },
                 cameIn: function (path) { return now.paths.findIndex(function (p, i) { return p === path && !old[i]; }); } };
    }
    // Where the songs at `rows` of the list `was` are in the list `now`, by the player's names for them. A saved session has
    // none. Then what the two have in common at the start and at the end stays in step, and in between a song is known by its path.
    // No Map and no Set: this engine looks through them from the start each time, and 30,000 songs took it ten seconds (T-0169).
    function placesNow(rows, was, now) {
        var byId = was.ids.length > 0 && now.ids.length > 0;
        was = byId ? was.ids : was.paths;
        now = byId ? now.ids : now.paths;
        var most = Math.min(was.length, now.length), head = 0, tail = 0, more = now.length - was.length, mid = Object.create(null), at = {};
        while (head < most && was[head] === now[head]) head++;
        while (tail < most - head && was[was.length - 1 - tail] === now[now.length - 1 - tail]) tail++;
        for (var i = head; i < now.length - tail; i++) {
            if (mid[now[i]] === undefined) mid[now[i]] = { rows: [i], next: 0 };
            else mid[now[i]].rows.push(i);
        }
        for (i = head; i < was.length - tail; i++) {
            var left = mid[was[i]];
            if (left && left.next < left.rows.length) at[i] = left.rows[left.next++];
        }
        return rows.map(function (r) { return r < 0 ? -1 : r < head ? r : (r >= was.length - tail ? r + more : (at[r] !== undefined ? at[r] : -1)); });
    }

    // The last word on the queue: what still waits to go in is dropped, and this comes after the part under way. A song that
    // went in after a stop would start the player again.
    function ctlLast(op) {
        win.forgetWaiting("player");
        win.runInLine("player", ["ctl", op], function (j) {
            if (j && j.ok === false && j.error) win.say(String(j.error));
            win.pollNow();
        });
    }

    // Play a list. `from` names the playlist it came from, for "Playing from".
    property string playingFrom: ""
    // Lists that came through a view model are Qt sequences, not JS Arrays.
    function list(x) { return x ? Array.prototype.slice.call(x) : []; }
    function playPaths(paths, start, shuf, from) {
        paths = win.list(paths).filter(function (p) { return !!p; });
        if (!paths.length) return;
        win.playingFrom = from || "";
        win.forgetWaiting("player");           // what was still on its way into the old queue
        // on stdin: as an argument, a queue of some 1,500 songs is too long and the helper does not even start
        win.runInLine("player", ["play"], function (j) {
            if (!j || j.ok === false) win.say(String((j && j.error) || qsTr("Could not play that.")));
            else win.sayOf(j);
            win.bridgeChecked = true;
            win.pollNow();
        }, JSON.stringify({ paths: paths, start: start || 0, shuffle: shuf === undefined ? win.shuffle : shuf }));
    }
    // Songs into the queue that is playing. The player answers every song, and past some 280 in one go its answers fill the
    // line and the rest is lost: 200 at a time, one part after the other. "Play next" starts with the last part, since each
    // lands right behind the song that plays.
    function queueSongs(how, paths) {
        var ps = win.parts(paths, 200), left = ps.length, took = 0, why = "";
        if (how === "insert-next") ps.reverse();
        ps.forEach(function (part) {
            win.runInLine("player", ["ctl", how].concat(part), function (j) {
                if (j && j.ok) took++;
                else if (j && j.error) why = String(j.error);
                if (--left) return;
                if (!took && why.length) win.say(why);
                win.pollNow();
            });
        });
    }
    function playRows(rows, i, from) { win.playPaths(win.list(rows).map(function (t) { return t.path; }), i, false, from); }
    function playCollection(kind, it, shuf) {
        win.playPaths(it.paths || [], 0, !!shuf, kind === "album" ? it.title : (it.name || ""));
    }
    // the queue as it was left; `step`: 1 the song after that, -1 the one before
    function resume(step) {
        win.runInLine("player", ["play", JSON.stringify({ resume: true, step: step || 0 })], function (j) {
            if (!j) win.say(qsTr("Could not play that."));
            win.sayOf(j);
            win.pollNow();
        });
    }
    function playNext(paths) {
        paths = win.list(paths);
        if (!paths.length) return;
        if (!win.viaIpc) { win.playPaths(paths, 0, false); return; }
        win.queueSongs("insert-next", paths);
        win.say(paths.length === 1 ? qsTr("Playing next") : qsTr("%1 songs playing next").arg(paths.length));
    }
    function addToQueue(paths) {
        paths = win.list(paths);
        if (!paths.length) return;
        if (!win.viaIpc) { win.playPaths(paths, 0, false); return; }
        win.queueSongs("append", paths);
        win.say(paths.length === 1 ? qsTr("Added to Up Next") : qsTr("Added %1 songs to Up Next").arg(paths.length));
    }
    // `was`: the list the rows were chosen from, when that was a while ago (a menu that stood open)
    function playQueueIndex(i, was) {
        if (win.viaIpc) win.ctlAtRows([i], was, function (at, named) { return at[0] < 0 ? [] : [["play-index", named(at[0])]]; });
        else if (win.hasSession) {
            if (was) i = win.placesNow([i], was, { paths: win.qPaths, ids: win.qIds })[0];
            if (i >= 0) win.playPaths(win.qPaths, i, false);
        }
    }
    function queueRemove(indices, was) {
        // The last one first, and one part after the other: a song that goes moves up all that come after it, so a removal
        // that overtakes another one takes the wrong song.
        const list = was || { paths: win.qPaths, ids: win.qIds }, names = list.ids.length ? list.ids : list.paths;
        win.byHand = win.byHand.concat(win.list(indices).map(function (i) { return names[i]; }));
        const gone = win.list(indices).slice().sort(function (a, b) { return a - b; }).map(function (i) { return { at: i, path: list.paths[i] }; });
        win.ctlAtRows(win.list(indices), was, function (at, named) {
            at = at.filter(function (i) { return i >= 0; }).sort(function (a, b) { return b - a; }).map(named);
            return win.parts(at, 200).map(function (part) { return ["remove-index"].concat(part); });
        });
        win.sel = ({});
        win.say(gone.length === 1 ? qsTr("Taken out of Up Next") : qsTr("%1 songs taken out of Up Next").arg(gone.length), function () { win.queueBack(gone); });
    }
    // Undo of that: the songs go in at the end and from there to their places, the first one first, so each finds its place free.
    // Is something else at the end by then, they stay there: better behind than in the place of another song.
    function queueBack(gone) {
        win.queueSongs("append", gone.map(function (g) { return g.path; }));
        win.runInLine("player", ["status"], function () { win.pollNow(); }, "", function (j) {
            var now = j && j.alive && j.playlist ? j.playlist : [], first = now.length - gone.length;
            if (first < 0 || gone.some(function (g, k) { return now[first + k] !== g.path; })) return [];
            return gone.map(function (g, k) { return { from: first + k, to: g.at }; }).filter(function (m) { return m.to < m.from; })
                       .map(function (m) { return { args: ["ctl", "move", String(m.from), String(m.to)] }; });
        });
    }
    function queueClear() {
        const had = win.list(win.qPaths), at = win.qIndex;
        win.ctlLast("clear");
        win.say(qsTr("Up Next cleared — the song playing keeps playing"), had.length > 1 ? function () { win.queueRefill(had, at); } : null);
    }
    // Undo of that: everything goes in behind the song that plays, and then that song goes to its place among them.
    function queueRefill(had, at) {
        win.queueSongs("append", had.slice(0, at).concat(had.slice(at + 1)));
        if (at > 0) win.runInLine("player", ["status"], function () { win.pollNow(); }, "", function (j) {
            return j && j.alive && j.playlist && j.playlist.length === had.length && j.playlist[0] === had[at] ? [{ args: ["ctl", "move", "0", String(at)] }] : [];
        });
    }
    function moveRow(mode, listName, from, to) {
        if (mode === "queue") {
            var rows = [from];                 // and what it was dropped at; is that one gone, the next one on the way back
            for (var i = to; i !== from; i += from < to ? -1 : 1) rows.push(i);
            win.ctlAtRows(rows, null, function (at, named) {
                var a = at[0], b = at.slice(1).filter(function (x) { return x >= 0; })[0];
                if (a < 0 || b === undefined) return [];
                if (from < to && a > b) b++;   // dropped behind that one: behind it still
                if (from > to && a < b) b--;   // dropped before it
                return a === b ? [] : [["move", named(a), named(b)]];
            });
        }
        else if (mode === "playlist") win.run(["pl", "move", listName, String(from), String(to)], function () { win.refresh(); });
    }
    function toggle() {
        if (win.viaIpc) { win.ctl(["toggle"]); win.ipc = Object.assign({}, win.ipc, { paused: !win.ipc.paused }); win.posBase = win.posSec; win.posAt = Date.now(); return; }
        if (win.otherSource) { MediaSource.togglePlaying(); return; }
        if (win.hasSession) { win.resume(); return; }
        if (win.tracks.length) win.playPaths(win.songsRows.map(function (t) { return t.path; }), 0, true);
        else win.say(qsTr("There is no music to play yet."));
    }
    // No press is without an answer. At the ends of the queue the helper knows what to do, for every way to press it: it goes on
    // with more of the library (the switch "Keep playing"), or it says that this was the last song.
    function next() {
        if (win.otherSource) { if (MediaSource.canGoNext) MediaSource.next(); else win.say(qsTr("%1 has nothing to go on to.").arg(MediaSource.sourceLabel)); }
        else if (win.hasSession && !win.ipc.alive) win.resume(1);
        else win.ctl(["next"]);
    }
    function prev() {
        // Like every desktop player: past three seconds, back to the start.
        if (win.otherSource) { if (MediaSource.canGoPrevious) MediaSource.previous(); else win.say(qsTr("%1 has nothing to go back to.").arg(MediaSource.sourceLabel)); }
        else if (win.viaIpc && win.posSec > 3) win.seekTo(0);
        else if (win.hasSession && !win.ipc.alive) win.resume(-1);
        else win.ctl(["prev"]);
    }
    readonly property bool keepPlaying: SettingsStore.boolValue("app_media_keep_playing", true)
    function seekTo(sec) {
        if (win.viaIpc) {
            win.ctl(["seek-abs", String(Math.max(0, sec))]);
            win.posBase = Math.max(0, sec); win.posAt = Date.now();
        } else if (win.otherSource && win.lenSec > 0) MediaSource.seekFraction(sec / win.lenSec);
    }
    function seekFrac(f) { if (win.lenSec > 0) win.seekTo(Math.max(0, Math.min(1, f)) * win.lenSec); }
    function seekBy(sec) { if (win.lenSec > 0) win.seekTo(Math.max(0, Math.min(win.lenSec - 1, win.posSec + sec))); }
    function setVolume(v) {
        v = Math.max(0, Math.min(100, Math.round(v)));
        win.cfgVolume = v;
        if (win.viaIpc) { win.ipc = Object.assign({}, win.ipc, { volume: v }); volDebounce.restart(); }
    }
    Timer { id: volDebounce; interval: 120; onTriggered: win.ctl(["volume", String(Math.round(win.cfgVolume))]) }
    function toggleMute() { if (win.viaIpc) { win.ctl(["mute-set", win.muted ? "off" : "on"]); win.ipc = Object.assign({}, win.ipc, { mute: !win.muted }); } }
    function cycleLoop() {
        var m = win.loopMode;
        var nx = m === "off" ? "all" : (m === "all" ? "one" : "off");
        if (win.viaIpc) { win.ctl(["loop", nx]); win.ipc = Object.assign({}, win.ipc, { loop: nx }); }
        else if (win.otherSource) MediaSource.cycleRepeat();
    }
    function setShuffle(on) {
        win.shuffle = on;
        SettingsStore.setValue("app_media_shuffle", on);
        if (win.viaIpc) win.ctl(["shuffle", on ? "on" : "off"]);
    }
    function setSpeed(v) { win.ctl(["speed", String(v)]); }

    // ── lyrics: the music's own (.lrc / tags) first, the shell's online ones second
    property var lyr: ({ found: false, lines: [], synced: false, source: "" })
    property string lyrPath: ""
    function loadLyrics() {
        var p = win.curPath;
        win.lyrPath = p;
        if (!p || p.indexOf("://") > 0) { win.lyr = { found: false, lines: [], synced: false, source: "" }; return; }
        win.run(["lyrics", p], function (j) { if (win.lyrPath === p && j) win.lyr = j; });
    }
    readonly property bool onlineLyrics: !win.lyr.found && MediaSource.lyricLines && MediaSource.lyricLines.length > 0
                                         && MediaSource.title === win.shownTitle
    readonly property var lyricRows: win.lyr.found ? win.lyr.lines
                                   : (win.onlineLyrics ? MediaSource.lyricLines.map(function (l) { return [l[0], String(l[2] || "")]; }) : [])
    readonly property bool lyricSynced: win.lyr.found ? win.lyr.synced : win.onlineLyrics
    readonly property int lyricIdx: {
        if (!win.lyricSynced) return -1;
        var rows = win.lyricRows, p = win.posSec + 0.25, idx = -1;
        for (var i = 0; i < rows.length; i++) { if (rows[i][0] <= p) idx = i; else break; }
        return idx;
    }
    readonly property string lyricWhy: win.lyr.found ? "" : (MediaSource.lyricNote || "")

    // ── sleep timer ─────────────────────────────────────────────────────────
    property string sleepMode: ""          // "" | time | track | queue
    property real sleepAt: 0
    property string sleepTrack: ""
    property real sleepLeft: 0
    property real fadeFrom: -1
    function setSleep(mode, minutes) {
        win.sleepMode = mode;
        win.sleepAt = mode === "time" ? Date.now() + minutes * 60000 : 0;
        win.sleepTrack = mode === "track" ? win.curPath : "";
        win.holdEnd(mode === "track" || mode === "queue");
        win.say(mode === "" ? qsTr("Sleep timer off")
              : mode === "time" ? qsTr("Music stops in %1 min").arg(minutes)
              : mode === "track" ? qsTr("Music stops after this song") : qsTr("Music stops when Up Next ends"));
    }
    // the music does not go on by itself after the last song while somebody wants to fall asleep to it
    function holdEnd(on) { win.run(["ctl", "hold", on ? "on" : "off"]); }
    function sleepNow() {
        win.holdEnd(false);
        win.ctl(["pause"]);
        if (win.fadeFrom >= 0) { var v = win.fadeFrom; win.fadeFrom = -1; Qt.callLater(function () { win.ctl(["volume", String(v)]); }); }
        win.sleepMode = "";
        win.say(qsTr("Sleep timer: music paused"));
    }
    Timer {
        interval: 1000; repeat: true
        running: win.sleepMode !== ""
        onTriggered: {
            if (win.sleepMode === "time") {
                win.sleepLeft = Math.max(0, (win.sleepAt - Date.now()) / 1000);
                // the last ten seconds fade out instead of cutting
                if (win.sleepLeft <= 10 && win.viaIpc) {
                    if (win.fadeFrom < 0) win.fadeFrom = win.volume;
                    win.ctl(["volume", String(Math.round(win.fadeFrom * win.sleepLeft / 10))]);
                }
                if (win.sleepLeft <= 0) win.sleepNow();
            } else if (win.sleepMode === "track") {
                win.sleepLeft = Math.max(0, win.lenSec - win.posSec);
                if (win.ipc.idle === true || win.curPath !== win.sleepTrack || (win.sleepLeft < 1.2 && win.lenSec > 0)) win.sleepNow();
            } else if (win.sleepMode === "queue") {
                win.sleepLeft = win.queueLeft;
                // by the count: the helper names the first 800 songs of a queue, and a longer one does not end there
                if (win.ipc.idle === true) win.sleepNow();
                else if ((win.viaIpc ? win.qIndex + 1 >= win.ipc.count : win.upNext.length === 0) && win.lenSec > 0 && win.lenSec - win.posSec < 1.2) win.sleepNow();
            }
        }
    }
    function sleepMenu(gx, gy) {
        win.menuAt(gx, gy, qsTr("Sleep timer"), [
            { label: qsTr("15 minutes"), action: function () { win.setSleep("time", 15); } },
            { label: qsTr("30 minutes"), action: function () { win.setSleep("time", 30); } },
            { label: qsTr("45 minutes"), action: function () { win.setSleep("time", 45); } },
            { label: qsTr("1 hour"), action: function () { win.setSleep("time", 60); } },
            { label: qsTr("90 minutes"), action: function () { win.setSleep("time", 90); } },
            { separator: true },
            { label: qsTr("End of this song"), check: win.sleepMode === "track", action: function () { win.setSleep("track", 0); } },
            { label: qsTr("End of Up Next"), check: win.sleepMode === "queue", action: function () { win.setSleep("queue", 0); } },
            { separator: true },
            { label: qsTr("Turn off"), enabled: win.sleepMode !== "", action: function () { win.setSleep("", 0); } }
        ]);
    }

    // ══ THE FRAME ═══════════════════════════════════════════════════════════
    // Folders on the side: any folder can be put there. Kept in the settings, and only as a way to it: the folder is not touched.
    readonly property var pins: win.list(SettingsStore.value("app_media_pins", [])).map(String)
    readonly property var pinCounts: {
        var out = {}, all = win.tracks;
        win.pins.forEach(function (dir) { out[dir] = all.reduce(function (n, t) { return n + (ML.inFolder(t.path, dir) ? 1 : 0); }, 0); });
        return out;
    }
    function setPins(list) { SettingsStore.setValue("app_media_pins", list); }
    function pinFolder(dir) {
        dir = String(dir || "").replace(/\/+$/, "");
        if (!dir.length) return;
        if (win.pins.indexOf(dir) < 0) win.setPins(win.pins.concat([dir]));
        win.openDetail("folder", dir);
    }
    function pickPin() { win.run(["pick", "library"], function (j) { if (j && j.paths && j.paths.length) win.pinFolder(j.paths[0]); }); }
    function unpin(dir) {
        var was = win.pins;
        win.setPins(was.filter(function (x) { return x !== dir; }));
        if (win.inside("folder") && win.detail.key === dir) win.go("songs");
        win.say(qsTr("“%1” is off the side").arg(ML.lastPart(dir)), function () { win.setPins(was); });
    }
    function pinMenu(dir, gx, gy) {
        var paths = win.folderRows(dir).map(function (t) { return t.path; }), at = win.pins.indexOf(dir), some = paths.length > 0;
        var shift = function (d) { var l = win.pins.slice(); l.splice(at + d, 0, l.splice(at, 1)[0]); win.setPins(l); };
        win.menuAt(gx, gy, ML.lastPart(dir), [
            { label: qsTr("Play"), icon: "play", enabled: some, action: function () { win.playPaths(paths, 0, false, ML.lastPart(dir)); } },
            { label: qsTr("Shuffle"), icon: "swap", enabled: some, action: function () { win.playPaths(paths, 0, true, ML.lastPart(dir)); } },
            { label: qsTr("Play next"), icon: "next", enabled: some, action: function () { win.playNext(paths); } },
            { label: qsTr("Add to playlist"), icon: "plus", enabled: some, items: win.addToPlaylistItems(paths) },
            { separator: true },
            { label: qsTr("Move up"), icon: "up", enabled: at > 0, action: function () { shift(-1); } },
            { label: qsTr("Move down"), icon: "down", enabled: at < win.pins.length - 1, action: function () { shift(1); } },
            { label: qsTr("Show in Files"), icon: "folder", action: function () { Quickshell.execDetached(NyxOpen.open(dir)); } },
            { label: qsTr("Take off the side"), icon: "minus", action: function () { win.unpin(dir); } }
        ]);
    }
    // Pages of songs are a wall of covers, or the list with its columns.
    readonly property bool wallable: win.tracks.length > 0 && (["songs", "recent", "loved", "kept", "history"].indexOf(win.page) >= 0 || win.inside("folder"))
    property bool songsAsList: SettingsStore.stringValue("app_media_songs_view", "covers") === "list"
    function setSongsAsList(on) { win.songsAsList = on; SettingsStore.setValue("app_media_songs_view", on ? "list" : "covers"); }
    property string nowLook: SettingsStore.stringValue("app_media_now_look", "cover")
    function setNowLook(v) { win.nowLook = v; SettingsStore.setValue("app_media_now_look", v); }
    property string viz: SettingsStore.stringValue("app_media_viz", "bars")
    function setViz(v) { win.viz = v; SettingsStore.setValue("app_media_viz", v); if (v === "ring") win.setNowLook("vinyl"); }
    property real nowMid: 0                    // where the cover of Now Playing has its middle: Cover / Vinyl stands over it
    // everything on this page, in the order it stands there
    function pagePaths() {
        var it = { albums: win.albumsShown, artists: win.artistsShown, genres: win.lib.genres }[win.page];
        if (it) return [].concat.apply([], win.list(it).map(function (x) { return win.list(x.paths); }));
        var rows = win.inside("folder") ? win.folderRows(win.detail.key)
                 : ({ songs: win.songsRows, recent: win.recentRows, loved: win.lovedRows, kept: win.keptRows, history: win.historyRows })[win.page];
        return win.list(rows).map(function (t) { return t.path; });
    }
    function playPage(shuf) { win.playPaths(win.pagePaths(), 0, shuf, head.title); }
    readonly property string pageName: head.title
    function searching() { return head.field.inputItem.activeFocus; }      // a page that is built while you type leaves you the keys
    // Enter in the search: the best answer plays
    function playBest() {
        if (win.page === "search" && win.finder.busy) { win.playFound = true; return; }
        var r = win.page !== "search" ? [] : win.finder.hits.songs.length ? win.finder.hits.songs : win.finder.near.songs;
        if (r.length) win.playRows(r, 0, "");
        win.takeKeys();
    }
    function newPlaylist() { sheets.askName(qsTr("New playlist"), qsTr("New Playlist"), function (nm) { win.plCreate(nm, [], true); }); }
    // Media opens at the page it was left at; a search is not a place to come back to.
    property bool placed: false
    function _place() {
        if (win.placed) return;
        win.placed = true;
        var at = SettingsStore.value("app_media_place", null);
        if (win.page !== "home" || !at || !at.page || at.page === "home" || at.page === "search") return;
        win._set(String(at.page), at.kind ? { kind: String(at.kind), key: String(at.key || "") } : {});
    }
    onViewSigChanged: if (win.placed && win.page !== "search") placeSoon.restart()
    Timer { id: placeSoon; interval: 1500; onTriggered: if (win.page !== "search") SettingsStore.setValue("app_media_place", { page: win.page, kind: win.detail.kind || "", key: win.detail.key || "" }) }

    // ══ PLAYLISTS ═══════════════════════════════════════════════════════════
    function plAdd(name, paths) {
        paths = win.list(paths);
        win.run(["pl", "add", name].concat(paths), function (j) {
            if (j && j.ok) win.say(j.added ? qsTr("Added %1 to “%2”").arg(j.added === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(j.added)).arg(name)
                                           : qsTr("Already in “%1”").arg(name));
            win.refresh();
        });
    }
    function plRemove(name, indices) {
        var it = win.findNamed(win.lib.playlists, name), had = it ? win.list(it.paths) : [];
        var fits = had.length > 0 && had.reduce(function (n, p) { return n + p.length; }, 0) < 400000;      // what one command line takes, also in another script
        win.run(["pl", "remove", name].concat(indices.map(String)), function () { win.sel = ({}); win.refresh(); });
        win.say(indices.length === 1 ? qsTr("Removed from “%1”").arg(name) : qsTr("Removed %1 songs from “%2”").arg(indices.length).arg(name),
                fits ? function () { win.run(["pl", "set", name].concat(had), function () { win.refresh(); }); } : null);
    }
    function plCreate(name, paths, open) {
        win.run(["pl", "create", name].concat(paths || []), function (j) {
            if (j && j.ok) {
                win.say(qsTr("Made “%1”").arg(j.name));
                win.refresh();
                if (open) win.openDetail("playlist", j.name);
            }
        });
    }
    function plRename(old, nm) {
        win.run(["pl", "rename", old, nm], function (j) {
            if (j && j.ok) { win.refresh(); if (win.detail.kind === "playlist" && win.detail.key === old) win.detail = { kind: "playlist", key: j.name }; }
        });
    }
    function plDelete(name) {
        ask.show({ title: qsTr("Delete “%1”?").arg(name),
                   body: qsTr("The playlist goes; the songs in it stay in your library and on disk. You can undo this right after."),
                   choices: [{ id: "go", label: qsTr("Delete playlist"), danger: true }], defaultId: "", cancelLabel: qsTr("Keep it") },
                 function (id) {
                     if (id !== "go") return;
                     win.run(["pl", "delete", name], function (j) {
                         if (j && j.ok) {
                             if (win.page === "detail" && win.detail.key === name) win.back();
                             win.refresh();
                             win.say(qsTr("Deleted “%1”").arg(name), function () { win.run(["pl", "restore", name], function () { win.refresh(); }); });
                         }
                     });
                 });
    }
    function plDup(name) { win.run(["pl", "dup", name], function (j) { if (j && j.ok) { win.say(qsTr("Made “%1”").arg(j.name)); win.refresh(); } }); }
    function plExport(name) {
        win.run(["pick", "save", name], function (j) {
            if (!j || !j.paths || !j.paths.length) return;
            win.run(["pl", "export", name, j.paths[0]], function (r) { if (r && r.ok) win.say(qsTr("Saved to %1").arg(r.path)); });
        });
    }
    function plImport() {
        win.run(["pick", "playlist"], function (j) {
            if (!j || !j.paths || !j.paths.length) return;
            win.run(["pl", "import"].concat(j.paths), function (r) {
                if (r && r.ok) { win.refresh(); win.say(qsTr("Imported %1 playlist(s)").arg(r.imported.length)); }
            });
        });
    }
    function smartDelete(name) {
        ask.show({ title: qsTr("Delete the smart playlist “%1”?").arg(name),
                   body: qsTr("Only its rules go. No song is touched."),
                   choices: [{ id: "go", label: qsTr("Delete"), danger: true }], defaultId: "", cancelLabel: qsTr("Keep it") },
                 function (id) {
                     if (id !== "go") return;
                     win.run(["smart", "delete", name], function () {
                         if (win.page === "detail" && win.detail.key === name) win.back();
                         win.refresh();
                         win.say(qsTr("Deleted “%1”").arg(name), function () { win.run(["smart", "restore", name], function () { win.refresh(); }); });
                     });
                 });
    }
    function saveQueueAsPlaylist() {
        sheets.askName(qsTr("Save Up Next as a playlist"), qsTr("Up Next"), function (nm) {
            win.plCreate(nm, win.qrows.map(function (t) { return t.path; }).filter(function (p) { return p.indexOf("://") < 0; }), true);
        });
    }

    // ══ MENUS ═══════════════════════════════════════════════════════════════
    function menuAt(gx, gy, title, rows, icon) { Menu.openAtPointer(rows, null, title || "", win.x + gx, win.y + gy, icon || ""); }
    function addToPlaylistItems(paths) {
        var items = [{ label: qsTr("New playlist…"), icon: "plus", action: function () {
            sheets.askName(qsTr("New playlist"), qsTr("New Playlist"), function (nm) { win.plCreate(nm, paths, false); });
        } }];
        var pl = win.lib.playlists || [];
        if (pl.length) items.push({ separator: true });
        for (var i = 0; i < pl.length; i++) {
            (function (n) { items.push({ label: n, icon: "list", action: function () { win.plAdd(n, paths); } }); })(pl[i].name);
        }
        return items;
    }
    function trackMenu(paths, ctx, gx, gy) {
        paths = win.list(paths);
        if (!paths.length) return;
        var t = win.byPath[paths[0]] || win.stubTrack(paths[0]);
        var one = paths.length === 1;
        var allLoved = paths.every(function (p) { var x = win.byPath[p]; return x && win.lovedOf(x); });
        var was = { paths: win.qPaths, ids: win.qIds, sig: win.qSig };       // the rows are those of this list; it may change while the menu is open
        var rateItems = [];
        for (var s = 5; s >= 1; s--) (function (n) {
            rateItems.push({ label: "★★★★★".substring(0, n) + "☆☆☆☆☆".substring(0, 5 - n), check: one && win.ratingOf(t) === n,
                             action: function () { win.rate(paths, n); } });
        })(s);
        rateItems.push({ separator: true }, { label: qsTr("No rating"), action: function () { win.rate(paths, 0); } });
        var rows = [];
        if (ctx && ctx.mode === "queue") rows.push({ label: qsTr("Play now"), icon: "play", action: function () { win.playQueueIndex(ctx.index, was); } });
        else rows.push({ label: one ? qsTr("Play") : qsTr("Play %1 songs").arg(paths.length), icon: "play", hint: "Enter",
                         action: function () { win.playPaths(paths, 0, false); } });
        rows.push({ label: qsTr("Play next"), icon: "next", action: function () { win.playNext(paths); } },
                  { label: qsTr("Add to Up Next"), icon: "list", action: function () { win.addToQueue(paths); } },
                  { label: qsTr("Add to playlist"), icon: "plus", items: win.addToPlaylistItems(paths) },
                  { separator: true },
                  { label: allLoved ? qsTr("Unlike") : qsTr("Like"), icon: "heart", hint: "L", action: function () { win.love(paths, !allLoved); } },
                  { label: qsTr("Rating"), icon: "star", items: rateItems });
        if (one && !t.stream) {
            rows.push({ separator: true, label: qsTr("Go to") },
                      { label: qsTr("Go to album"), icon: "disk", enabled: !!t.album, action: function () { win.openAlbumOf(t); } },
                      { label: qsTr("Go to artist"), icon: "user", enabled: !!t.artist, action: function () { win.openArtist(t.artist); } },
                      { label: qsTr("Get info"), icon: "info", hint: "Ctrl+I", action: function () { sheets.showInfo(t.path); } });
        }
        if (ctx && ctx.mode === "playlist")
            rows.push({ separator: true }, { label: one ? qsTr("Remove from this playlist") : qsTr("Remove %1 from this playlist").arg(paths.length),
                                             icon: "minus", hint: "Del", danger: true, confirm: false, action: function () { win.plRemove(ctx.list, ctx.rows.length ? ctx.rows : [ctx.index]); } });
        if (ctx && ctx.mode === "queue")
            rows.push({ separator: true }, { label: qsTr("Remove from Up Next"), icon: "minus", hint: "Del", action: function () { win.queueRemove(ctx.rows.length ? ctx.rows : [ctx.index], was); } });
        if (!t.stream)
            rows.push({ separator: true, label: qsTr("File") },
                      { label: qsTr("Show in Files"), icon: "folder", enabled: one, action: function () { Quickshell.execDetached(NyxOpen.open(String(t.path).replace(/\/[^/]*$/, ""))); } },
                      { label: one ? qsTr("Copy file path") : qsTr("Copy %1 file paths").arg(paths.length), icon: "copy", action: function () { win.copyText(paths.join("\n")); } });
        win.menuAt(gx, gy, one ? t.title : qsTr("%1 songs").arg(paths.length), rows);
    }
    function collectionMenu(kind, it, gx, gy) {
        var paths = win.list(it.paths);
        var rows = [
            { label: qsTr("Play"), icon: "play", action: function () { win.playCollection(kind, it, false); } },
            { label: qsTr("Shuffle"), icon: "swap", action: function () { win.playCollection(kind, it, true); } },
            { label: qsTr("Play next"), icon: "next", action: function () { win.playNext(paths); } },
            { label: qsTr("Add to Up Next"), icon: "list", action: function () { win.addToQueue(paths); } },
            { label: qsTr("Add to playlist"), icon: "plus", items: win.addToPlaylistItems(paths) },
            { separator: true },
            { label: qsTr("Open"), icon: "chev", action: function () { win.openCollection(kind, it); } }
        ];
        if (kind === "album" && it.artist) rows.push({ label: qsTr("Go to artist"), icon: "user", action: function () { win.openArtist(it.artist); } });
        if (kind === "album" || kind === "artist") rows.push({ label: qsTr("Like all"), icon: "heart", action: function () { win.love(paths, true); } });
        if (kind === "playlist")
            rows.push({ separator: true, label: qsTr("This playlist") },
                      { label: qsTr("Rename…"), icon: "pen", action: function () { sheets.askName(qsTr("Rename playlist"), it.name, function (nm) { win.plRename(it.name, nm); }); } },
                      { label: qsTr("Duplicate"), icon: "copy", action: function () { win.plDup(it.name); } },
                      { label: qsTr("Export…"), icon: "save", action: function () { win.plExport(it.name); } },
                      { label: qsTr("Delete…"), icon: "trash", danger: true, confirm: false, action: function () { win.plDelete(it.name); } });
        if (kind === "smart")
            rows.push({ separator: true, label: qsTr("This playlist") },
                      { label: qsTr("Edit rules…"), icon: "filter", action: function () { sheets.editSmart(it); } },
                      { label: qsTr("Save as a normal playlist"), icon: "save", action: function () { win.plCreate(it.name + " (snapshot)", paths, false); } },
                      { label: qsTr("Delete…"), icon: "trash", danger: true, confirm: false, action: function () { win.smartDelete(it.name); } });
        if (kind === "mix")
            rows.push({ separator: true }, { label: qsTr("Save as a playlist"), icon: "save", action: function () { win.plCreate(String(it.name).replace(/^Auto · /, ""), paths, false); } });
        win.menuAt(gx, gy, kind === "album" ? it.title : it.name, rows);
    }
    function addMenu(gx, gy) {
        win.menuAt(gx, gy, qsTr("Add music"), [
            { label: qsTr("Play files…"), icon: "note", hint: "Ctrl+O", action: function () { win.pick("files"); } },
            { label: qsTr("Play a folder…"), icon: "folder", hint: "Ctrl+Shift+O", action: function () { win.pick("folder"); } },
            { label: qsTr("Play a stream address…"), icon: "broadcast", action: function () { sheets.askStation(true); } },
            { separator: true, label: qsTr("Library") },
            { label: qsTr("Add a folder to the library…"), icon: "plus", action: function () { win.addLibraryFolder(); } },
            { label: qsTr("Pin a folder to the side…"), icon: "folder", action: function () { win.pickPin(); } },
            { label: qsTr("Import playlists…"), icon: "list", action: function () { win.plImport(); } },
            { label: qsTr("New playlist…"), icon: "plus", hint: "Ctrl+N", action: function () { win.newPlaylist(); } },
            { label: qsTr("New smart playlist…"), icon: "filter", hint: "Ctrl+Shift+N", action: function () { sheets.editSmart(null); } }
        ]);
    }
    function moreMenu(gx, gy) {
        var spectrum = function (v, label) { return { label: label, check: win.viz === v, action: function () { win.setViz(v); } }; };
        var own = win.wallable && win.page !== "songs" ? win.pagePaths().filter(function (p) { return p.indexOf("://") < 0; }) : [];
        var first = own.length ? [{ label: qsTr("Save this page as a playlist…"), icon: "save", action: function () {
            sheets.askName(qsTr("Save as a playlist"), head.title, function (nm) { win.plCreate(nm, own, true); }); } }, { separator: true }] : [];
        if (win.fwdStack.length) first.unshift({ label: qsTr("Forward"), icon: "chev", hint: "Alt+→", action: function () { win.forward(); } }, { separator: true });
        win.menuAt(gx, gy, qsTr("Media"), first.concat([
            { label: qsTr("Rescan the library"), icon: "refresh", hint: "F5", action: function () { win.rescan(); } },
            { label: qsTr("Library folders & players…"), icon: "folder", action: function () { win.go("sources"); } },
            { label: qsTr("Library care"), icon: "heart", action: function () { win.go("care"); } },
            { label: qsTr("Equalizer"), icon: "sound", action: function () { win.go("sound"); } },
            { separator: true },
            { label: qsTr("Spectrum on Now Playing"), icon: "sound", items: [spectrum("bars", qsTr("Bars under the cover")), spectrum("ring", qsTr("Ring round the record")), spectrum("off", qsTr("Off"))] },
            { label: qsTr("Keep playing after the last song"), check: win.keepPlaying, action: function () { SettingsStore.setValue("app_media_keep_playing", !win.keepPlaying); } },
            { label: qsTr("Automatic mixes"), check: win.autoMixes, action: function () { win.setAutoMixes(!win.autoMixes); } },
            { label: qsTr("Mini player"), icon: "window", hint: "Ctrl+M", action: function () { win.setMini(true); } },
            { label: qsTr("Clear listening history…"), icon: "history", action: function () { win.clearHistory(); } },
            { separator: true },
            { label: qsTr("Keyboard shortcuts"), icon: "kb", hint: "?", action: function () { sheets.showKeys(); } }
        ]));
    }

    function pick(kind) {
        win.run(["pick", kind], function (j) {
            if (j && j.ok === false) { win.say(String(j.error || "")); return; }
            if (j && j.paths && j.paths.length) win.addPaths(j.paths, true);
        });
    }
    // Files or folders from a picker or a drop: play them now, or (with
    // something already playing) put them in Up Next.
    function addPaths(paths, playNow) {
        win.run(["scan"].concat(paths), function (j) {
            var files = (j && j.files) || [];
            if (!files.length) { win.say(qsTr("No music files found there.")); return; }
            if (win.viaIpc && !playNow) win.addToQueue(files);
            else win.playPaths(files, 0, false);
        });
    }
    function addLibraryFolder() {
        win.run(["pick", "library"], function (j) {
            if (!j || !j.paths || !j.paths.length) return;
            win.addFolderPath(j.paths[0]);
        });
    }
    function addFolderPath(dir) {
        win.run(["folders", "add", dir], function (r) {
            if (r && r.ok) { win.say(qsTr("Added %1 to the library").arg(dir)); win.look(); }
            else if (r) win.say(String(r.error || ""));
        });
    }
    function removeStation(st) {
        win.run(["radio", "remove", st.url], function () {
            win.refresh();
            win.say(qsTr("Removed “%1”").arg(st.name), function () { win.run(["radio", "add", st.name, st.url, st.genre || ""], function () { win.refresh(); }); });
        });
    }
    // Only stops Media listing the folder; nothing on disk changes. Undo puts it back.
    function removeFolder(path) {
        win.run(["folders", "remove", path], function () {
            win.look();
            win.say(qsTr("The library no longer lists %1").arg(path), function () { win.run(["folders", "add", path], function () { win.look(); }); });
        });
    }
    function showPaths(paths, title) { head.field.text = String(title || ""); win.setQuery(String(title || "")); }
    // ONE source of truth (audit m-3): the settings key `app_media_auto_mixes`, shared with Settings > Apps > Media.
    // A key that was never set falls back to what the library reports (the old media.json flag).
    readonly property var autoMixesKey: SettingsStore.value("app_media_auto_mixes", null)
    property bool autoMixes: win.autoMixesKey === null ? win.lib.autoMixes !== false : !!win.autoMixesKey
    onAutoMixesChanged: if (win.loaded) refreshSoon.restart()
    function setAutoMixes(on) {
        if (!on) {
            ask.show({ title: qsTr("Turn off automatic mixes?"),
                       body: qsTr("The mixes Media made for you (named \"Auto · …\") will be removed from your mixes list. Your music files are not touched. Turning this back on makes them again."),
                       choices: [{ id: "go", label: qsTr("Turn off and remove them"), danger: true }], defaultId: "", cancelLabel: qsTr("Keep them") },
                     function (id) { if (id === "go") { SettingsStore.setValue("app_media_auto_mixes", false); win.run(["auto", "off"], function () { win.refresh(); }); } });
            return;
        }
        SettingsStore.setValue("app_media_auto_mixes", true);
        win.run(["auto", "on"], function () { win.refresh(); });
    }
    function clearHistory() {
        ask.show({ title: qsTr("Clear your listening history?"),
                   body: qsTr("Recently Played and play counts start empty. Hearts and ratings stay. The old history is kept in a dated file beside it, not erased."),
                   choices: [{ id: "go", label: qsTr("Clear history"), danger: true }], defaultId: "", cancelLabel: qsTr("Keep it") },
                 function (id) { if (id === "go") win.run(["history-clear"], function () { win.refresh(); win.say(qsTr("History cleared")); }); });
    }
    function uriPath(u) {
        var t = String(u);
        if (t.indexOf("file://") === 0) t = decodeURIComponent(t.substring(7));
        return t;
    }
    function copyText(t) {
        copyProc.text = String(t);
        copyProc.running = false;
        copyProc.running = true;
        win.say(qsTr("Copied"));
    }
    Process {
        id: copyProc
        property string text: ""
        command: ["wl-copy"]
        stdinEnabled: true
        onStarted: { copyProc.write(copyProc.text); copyProc.stdinEnabled = false; }
        onExited: copyProc.stdinEnabled = true
    }

    // ══ SOUND (EQ: the protected chain, unchanged in behaviour) ═════════════
    property bool eqEnabled: true
    property string eqPreset: "Deep Bass"
    property string eqSure: "Deep Bass"         // the name of the curve that is on the page
    property string eqAsked: ""
    property real eqBass: 0
    property real eqHeadroom: 0
    property var eqBands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property var eqPresets: ["Deep Bass", "Bass Max", "Club / Trap", "Balanced", "Vocal Clarity", "Podcast / Speech", "Late Night", "Flat"]
    property var eqLabels: ["31", "50", "80", "125", "250", "500", "2k", "4k", "8k", "16k"]
    property var eqHeard: ({ state: "" })       // what the sound goes through now, as the helper read it back
    property string eqFailed: ""               // "silent": no answer to the last change · "unsaved" · "loose": in the sound, but not saved
    property string eqOutput: ""
    property string eqOther: ""                 // another preset Easy Effects has loaded
    property bool eqDirty: false
    property bool eqWantPreset: false
    property bool eqBusy: false
    property var devices: []
    property string device: "auto"
    property var eePresets: []
    property bool eeRunning: false
    property string eeActive: ""
    function loadEq() {
        win.run(["eq-get"], function (j) {
            if (!j) { win._heard({ heard: { state: "lost" } }); return; }
            win.eqFailed = "";                                                             // what is on the page now is what is saved
            win.eqEnabled = j.enabled !== false;
            win.eqPreset = win.eqSure = j.preset || "Deep Bass";
            if (j.bands && j.bands.length === 10) win.eqBands = j.bands;
            if (j.bass !== undefined) win.eqBass = Number(j.bass);
            if (j.headroom !== undefined) win.eqHeadroom = Number(j.headroom);
            if (j.labels && j.labels.length === 10) win.eqLabels = j.labels;
            if (j.presets && j.presets.length) win.eqPresets = j.presets;
            win._heard(j);
        });
    }
    function _heard(j) {
        win.eqHeard = j.heard || { state: "" };
        win.eqOutput = j.output && j.output.state === "ready" ? String(j.output.label || "") : "";
        win.eqOther = j.loaded && j.loaded.state === "ready" && j.loaded.ours !== true ? String(j.loaded.preset) : "";
    }
    function askHeard() { win.run(["eq-get"], function (j) { if (!win.eqBusy) win._heard(j || { heard: { state: "lost" } }); }); }
    // the line over the curve says what is heard, and only what is known
    readonly property string eqSays: {
        var h = win.eqHeard, on = win.eqEnabled;
        if (win.eqBusy) return qsTr("Applying…");
        if (win.eqFailed === "silent") return qsTr("Could not be applied");
        if (win.eqFailed === "unsaved") return qsTr("Could not be saved");
        if (win.eqFailed === "loose") return qsTr("Applied, but could not be saved");
        if (h.state === "") return "";
        if (h.state === "lost") return qsTr("What is heard now could not be read");
        if (h.state === "none") return on ? qsTr("Saved, heard when a song plays") : qsTr("Switched off");
        if (h.state !== "ready") return qsTr("Saved. What is heard now could not be read");
        if (h.by === "easyeffects" && win.viaIpc && win.device !== "auto" && win.device.length) return qsTr("Not heard: this output goes past Easy Effects");
        if (h.same !== true) return win.eqOther.length ? qsTr("Heard now: Easy Effects preset “%1”").arg(win.eqOther) : qsTr("Saved, but something else is heard now");
        if (!on) return qsTr("Switched off");
        return h.by === "player" ? qsTr("Heard now, in the music of this app") : win.eqOutput.length ? qsTr("Heard now on %1").arg(win.eqOutput) : qsTr("Heard now, in all sound");
    }
    onViaIpcChanged: if (win.page === "sound") eqAgain.restart()
    onDeviceChanged: if (win.page === "sound") eqAgain.restart()
    Timer { id: eqAgain; interval: 1200; onTriggered: win.askHeard() }
    function writeEq(applyPreset) {
        if (applyPreset) win.eqWantPreset = true;
        if (win.eqBusy) { win.eqDirty = true; return; }
        var ap = win.eqWantPreset;
        win.eqWantPreset = false;
        win.eqDirty = false;
        win.eqBusy = true;
        if (ap) win.eqAsked = win.eqPreset;
        win.run(["eq-set", JSON.stringify({ enabled: win.eqEnabled, preset: win.eqPreset, bands: win.eqBands,
                                             bass: Math.round(win.eqBass), applyPreset: !!ap })], function (j) {
            win.eqBusy = false;
            win.eqFailed = !j ? "silent" : j.error || j.ok === false ? (j.applied ? "loose" : "unsaved") : "";
            // pressed again meanwhile: what is on the page is newer than this answer, and it goes out next
            var newer = win.eqDirty || eqDebounce.running;
            if (!j) win._heard({ heard: { state: "lost" } });
            if (!j && ap && !newer) {             // no answer at all: the curve is the old one, and so is its name
                win.eqPreset = win.eqSure;
                win.say(qsTr("“%1” could not be applied. The sound is as it was.").arg(win.eqAsked));
            }
            if (j) {
                if (j.headroom !== undefined) win.eqHeadroom = Number(j.headroom);
                if (j.applyPreset && !newer) {
                    if (j.bass !== undefined) win.eqBass = Number(j.bass);
                    if (j.bands && j.bands.length === 10) win.eqBands = j.bands;
                    if (j.preset) win.eqPreset = win.eqSure = j.preset;
                }
                win.eeActive = "";
            }
            if (win.eqDirty) win.writeEq(false);
            else win.askHeard();
        });
    }
    Timer { id: eqDebounce; interval: 150; onTriggered: win.writeEq(false) }
    function applyPreset(name) { win.eqPreset = name; win.writeEq(true); }
    function setBass(v) { win.eqBass = Math.max(0, Math.min(100, Math.round(v))); eqDebounce.restart(); }
    function setBand(i, db) {
        var nx = win.eqBands.slice();
        nx[i] = Math.max(-12, Math.min(12, Math.round(db * 2) / 2));
        win.eqBands = nx;
        win.eqPreset = win.eqSure = "Custom";
        eqDebounce.restart();
    }
    function loadDevices() { win.run(["devices"], function (j) { if (j && j.ok) { win.devices = j.devices || []; win.device = j.current || "auto"; } }); }
    function setDevice(name) { win.device = name; win.ctl(["device", name]); }
    // The device list is read first, then the menu opens with it (no
    // placeholder row that does nothing).
    function deviceMenu(gx, gy) {
        win.run(["devices"], function (j) {
            if (j && j.ok) { win.devices = j.devices || []; win.device = j.current || "auto"; }
            var custom = win.device !== "auto" && win.device.length > 0;
            var rows = [{ label: qsTr("System output (keeps Sound & EQ)"), icon: "sound", check: !custom, action: function () { win.setDevice("auto"); } }];
            for (var i = 0; i < win.devices.length; i++) {
                if (win.devices[i].name === "auto") continue;
                (function (d) { rows.push({ label: d.description || d.name, check: win.device === d.name, action: function () { win.setDevice(d.name); } }); })(win.devices[i]);
            }
            rows.push({ separator: true }, { label: qsTr("Sound & EQ…"), icon: "sound", action: function () { win.go("sound"); } });
            win.menuAt(gx, gy, qsTr("Play through"), rows);
        });
    }
    property var prefs: ({ speed: 1, device: "auto", replaygain: "no", gapless: true })
    function loadPrefs() { win.run(["prefs"], function (j) { if (j) { win.prefs = j; win.device = j.device || "auto"; if (!win.viaIpc) win.cfgVolume = j.volume || 80; } }); }
    function loadPresets() { win.run(["ee-presets"], function (j) { if (j && j.ok) { win.eePresets = j.presets || []; win.eeRunning = !!j.running; win.eeActive = j.active || ""; } }); }
    function loadSystemPreset(name) {
        win.run(["ee-load", name], function (j) {
            if (j && j.ok) { win.eeActive = name; win.say(qsTr("Easy Effects: “%1” loaded").arg(name)); win.askHeard(); }
            else if (j) win.say(String(j.error || ""));
        });
    }

    // ══ TOAST (one line, optional Undo) ═════════════════════════════════════
    property string note: ""
    property var noteUndo: null
    function say(t, undo) { win.note = String(t || ""); win.noteUndo = undo || null; noteTimer.restart(); }
    function takeBack() { var u = win.noteUndo; win.note = ""; win.noteUndo = null; if (u) u(); }
    // it stays longer while there is something to take back, and as long as the pointer is on it
    Timer { id: noteTimer; interval: win.noteUndo ? 9000 : 4200; running: win.note.length > 0 && !toastHov.hovered; onTriggered: { win.note = ""; win.noteUndo = null; } }

    // ══ MINI PLAYER ═════════════════════════════════════════════════════════
    property bool mini: false
    function setMini(on) {
        win.mini = on;
        if (!on) Bus.mediaOpen = true;
    }
    property MediaMini miniWin: MediaMini { app: win }

    // ══ KEYBOARD ════════════════════════════════════════════════════════════
    function focusSearch() { head.field.inputItem.forceActiveFocus(); head.field.inputItem.selectAll(); }
    function takeKeys() { if (win.curTable) win.curTable.takeFocus(); else slot.forceActiveFocus(); }
    function onKey(ev) {
        var k = ev.key, m = ev.modifiers;
        var ctrl = (m & Qt.ControlModifier) !== 0, shift = (m & Qt.ShiftModifier) !== 0, alt = (m & Qt.AltModifier) !== 0;
        if (sheets.open) return false;
        if (k === Qt.Key_MediaTogglePlayPause || k === Qt.Key_MediaPlay || k === Qt.Key_MediaPause) { win.toggle(); return true; }
        if (k === Qt.Key_MediaNext) { win.next(); return true; }
        if (k === Qt.Key_MediaPrevious) { win.prev(); return true; }
        if (k === Qt.Key_MediaStop) { win.ctlLast("stop"); return true; }
        if (ctrl && k === Qt.Key_F) { win.focusSearch(); return true; }
        if (ctrl && k === Qt.Key_Z && win.noteUndo) { win.takeBack(); return true; }
        if (ctrl && k === Qt.Key_Right) { win.next(); return true; }
        if (ctrl && k === Qt.Key_Left) { win.prev(); return true; }
        if (ctrl && k === Qt.Key_Up) { win.setVolume(win.volume + 5); return true; }
        if (ctrl && k === Qt.Key_Down) { win.setVolume(win.volume - 5); return true; }
        if (ctrl && k === Qt.Key_L) { win.go("now"); win.nowTab = "lyrics"; return true; }
        if (ctrl && k === Qt.Key_U) { win.go("queue"); return true; }
        if (ctrl && k === Qt.Key_I) {
            var ps = win.curTable ? win.curTable.selectedPaths() : [];
            sheets.showInfo(ps.length ? ps[0] : win.curPath);
            return true;
        }
        if (ctrl && shift && k === Qt.Key_N) { sheets.editSmart(null); return true; }
        if (ctrl && k === Qt.Key_N) { win.newPlaylist(); return true; }
        if (ctrl && shift && k === Qt.Key_O) { win.pick("folder"); return true; }
        if (ctrl && k === Qt.Key_O) { win.pick("files"); return true; }
        if (ctrl && k === Qt.Key_M) { win.setMini(true); return true; }
        if (ctrl && k >= Qt.Key_1 && k <= Qt.Key_9) {
            win.go(["home", "songs", "albums", "artists", "genres", "now", "queue", "sound", "sources"][k - Qt.Key_1]);
            return true;
        }
        if ((alt && k === Qt.Key_Left) || k === Qt.Key_Back) { win.back(); return true; }
        if ((alt && k === Qt.Key_Right) || k === Qt.Key_Forward) { win.forward(); return true; }
        if (ctrl || alt) return false;
        if (k === Qt.Key_Space) { win.toggle(); return true; }
        if (k === Qt.Key_Right) { win.seekBy(shift ? 30 : 5); return true; }
        if (k === Qt.Key_Left) { win.seekBy(shift ? -30 : -5); return true; }
        if (k === Qt.Key_Backspace) { win.back(); return true; }
        if (k === Qt.Key_M) { win.toggleMute(); return true; }
        if (k === Qt.Key_S) { win.setShuffle(!win.shuffle); win.say(win.shuffle ? qsTr("Shuffle on") : qsTr("Shuffle off")); return true; }
        if (k === Qt.Key_R) { win.cycleLoop(); return true; }
        if (k === Qt.Key_L && win.curTrack && !win.curTrack.stream) { win.love([win.curPath], !win.lovedOf(win.curTrack)); return true; }
        if (k === Qt.Key_Plus || k === Qt.Key_Equal) { win.setVolume(win.volume + 5); return true; }
        if (k === Qt.Key_Minus) { win.setVolume(win.volume - 5); return true; }
        if (k === Qt.Key_F5) { win.rescan(); return true; }
        if (k === Qt.Key_Slash) { win.focusSearch(); return true; }
        if (k === Qt.Key_F1 || k === Qt.Key_Question) { sheets.showKeys(); return true; }
        if (k === Qt.Key_Escape) {
            if (win.query.length) { head.field.text = ""; win.setQuery(""); return true; }
            if (Object.keys(win.sel).length) { win.sel = ({}); return true; }
            return false;
        }
        return false;
    }

    // ══ OPEN / IPC ══════════════════════════════════════════════════════════
    onOpenChanged: if (open) { win._place(); win.listAndLook(); win.pollNow(); win.loadPrefs(); }
    Component.onCompleted: { slot.parent.Layout.margins = 0; slot.parent.clip = false; slot.parent.z = -1; if (win.open) { win._place(); win.listAndLook(); } }
    property string nowTab: "next"

    function _raiseFull() {
        var wasOpen = win.open && win.visible;
        win.mini = false;
        Bus.mediaOpen = true;
        if (wasOpen && win.hyprAddress !== "") {
            var addr = win.hyprAddress.indexOf("0x") === 0 ? win.hyprAddress : ("0x" + win.hyprAddress);
            HyprCompat.dispatch("focuswindow address:" + addr);
        }
    }
    Connections {
        target: Bus
        function onMediaRequested() { win._raiseFull(); }
        // Any writer of Bus.mediaOpen = false (toggleMedia, a close elsewhere) while in the mini player:
        // leave mini mode too, so keepAlive lets go and the next open is the full window.
        function onMediaOpenChanged() { if (!Bus.mediaOpen && win.mini) win.mini = false; }
    }

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "media"
        function ready(): string { return "ready"; }
        function engage(): string { win._raiseFull(); lookSoon.restart(); return "media"; }
        function at(key: string): string {
            win.mini = false;
            Bus.mediaOpen = true;
            if (key && key.length) win.go(key === "tone" ? "sound" : key);
            lookSoon.restart();
            return key || "media";
        }
        function dismiss(): string { Bus.mediaOpen = false; win.mini = false; return "hidden"; }
        function mini(on: string): string { win.setMini(on !== "0"); return win.mini ? "mini" : "full"; }
        // test hooks
        function state(): string {
            return JSON.stringify({ page: win.page, detail: win.detail, via: win.viaIpc, playing: win.isPlaying, pos: Math.round(win.posSec),
                                    len: Math.round(win.lenSec), vol: win.volume, loop: win.loopMode, title: win.shownTitle, q: win.qrows.length,
                                    sel: Object.keys(win.sel).length, note: win.note, sleep: win.sleepMode, tracks: win.tracks.length,
                                    ask: ask.shown ? ask.title : "", sheet: sheets.open ? sheets.which : "" });
        }
        function seek(f: string): string { win.seekFrac(Number(f)); return "ok"; }
        function volume(v: string): string { win.setVolume(Number(v)); return "ok"; }
        function add(paths: string): string { win.addPaths(paths.split("|"), false); return "adding"; }
        function drop(paths: string): string { win.addPaths(paths.split("|").map(win.uriPath), false); return "dropped"; }
        function play(paths: string): string { win.playPaths(paths.split("|"), 0, false); return "playing"; }
        function go(p: string): string { win.go(p); return win.page; }
        function search(q: string): string { head.field.text = q; win.setQuery(q); return String(win.page); }
        function answer(id: string): string { ask.pick(id); return ask.shown ? ask.title : "closed"; }
        function loop(): string { win.cycleLoop(); return "ok"; }
        function shuffle(on: string): string { win.setShuffle(on === "1"); return "ok"; }
    }

    // ══ LAYOUT ══════════════════════════════════════════════════════════════
    Item {
        id: slot
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev); }

        // The light goes behind the title bar too: the window is one piece.
        MediaGround {
            id: ground
            z: -1
            readonly property real over: slot.parent ? slot.parent.y : 0
            y: -over; width: parent.width; height: parent.height + over
            art: win.artNow
            at: win.page === "now" && slot.width > 0 ? Qt.point((stage.x + win.nowMid) / slot.width, 0.42) : Qt.point(0.42, 0.24)
            power: win.page === "now" ? 0.85 : win.page === "sound" ? 0.4 : 0.62
            Behavior on power { NumberAnimation { duration: Theme.durSettle } }
        }
        MediaRail {
            id: rail
            width: Math.round((slot.width >= 1500 ? 236 : 208) * win.ui); height: parent.height - deck.height
            app: win
        }

        // ── stage ──
        Item {
            id: stage
            x: rail.width
            width: parent.width - x; height: rail.height
            TapHandler { acceptedButtons: Qt.BackButton; onTapped: win.back() }
            TapHandler { acceptedButtons: Qt.ForwardButton; onTapped: win.forward() }
            readonly property bool empty: win.shown && !win.tracks.length && ["sources", "radio", "care", "sound", "search", "queue"].indexOf(win.page) < 0
                                          && !(win.page === "playlists" && win.allPlaylists.length)
                                          && !(win.page === "now" && win.curTrack)

            component Page: PageLoader {        // built a few ms a frame, and shown when it is whole: nothing arrives piece by piece
                id: pg
                opacity: pg.status === Loader.Ready ? 1 : 0
                Behavior on opacity { enabled: pg.status === Loader.Ready; NumberAnimation { duration: Theme.durOpen } }
            }
            Item {
                id: pages
                y: head.height
                width: parent.width; height: parent.height - y
                visible: !stage.empty
                Item {                             // a page with its own margins stands in here
                    id: inset
                    x: 26; width: parent.width - 26 - 24; height: parent.height - 16
                    Page { anchors.fill: parent; active: !!win.visited.home; visible: win.shown && win.page === "home"; sourceComponent: MediaHome { app: win; mode: "home" } }
                    Page { anchors.fill: parent; active: win.page === "search"; visible: active && win.shown; sourceComponent: MediaHome { app: win; mode: "search" } }
                    Page { anchors.fill: parent; active: win.page === "queue" || win.page === "detail" && !win.wallable; visible: active && win.shown
                             sourceComponent: MediaDetail { app: win } }
                    Page { anchors.fill: parent; active: win.page === "sound"; visible: active; sourceComponent: MediaTone { app: win } }
                    Page { anchors.fill: parent; active: ["radio", "sources", "care"].indexOf(win.page) >= 0; visible: active; sourceComponent: MediaSources { app: win } }
                }
                Page { anchors.fill: parent; active: ["songs", "recent", "loved", "history", "kept"].indexOf(win.page) >= 0 || win.inside("folder"); visible: active && win.shown
                         sourceComponent: MediaSongs { app: win } }
                Page { anchors.fill: parent; active: ["albums", "artists", "genres", "playlists"].indexOf(win.page) >= 0; visible: active && win.shown
                         sourceComponent: MediaShelf { app: win } }
                Page { anchors.fill: parent; active: !!win.visited.now; visible: win.page === "now"; sourceComponent: MediaNow { app: win } }

                // first open: say it is looking, never a blank stage
                Column {
                    visible: !win.shown && win.page !== "now"
                    anchors.centerIn: parent
                    spacing: Theme.s5
                    MediaCover { anchors.horizontalCenter: parent.horizontalCenter; width: 120; height: 120; title: qsTr("Your music"); words: false }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: win.lookWords.length ? win.lookWords : qsTr("Reading your music"); color: Theme.swaT1; font.family: Theme.fUi; font.pixelSize: Theme.tHead; renderType: Theme.textCrisp }
                }
            }
            MediaHead { id: head; width: parent.width; app: win }
            PageLoader { anchors.fill: parent; anchors.topMargin: head.height; active: stage.empty; visible: active; sourceComponent: MediaEmpty { app: win } }
        }
        MediaDeck { id: deck; y: parent.height - height; width: parent.width; app: win }
    }

    // Drop music anywhere: plays it, or (while something plays) adds it to Up Next.
    DropArea {
        anchors.fill: parent
        z: -1
        enabled: !win.ownDrag
        onEntered: function (d) { if (!d.hasUrls) d.accepted = false; }
        onDropped: function (d) {
            var ps = [];
            for (var i = 0; i < d.urls.length; i++) ps.push(win.uriPath(d.urls[i]));
            if (ps.length) { d.accept(Qt.CopyAction); win.addPaths(ps, false); }
        }
    }

    // what just happened, and the way back
    Rectangle {
        id: toast
        visible: opacity > 0
        opacity: win.note.length ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: deck.height + 14
        z: 80
        width: Math.min(parent.width - 60, toastRow.implicitWidth + 2 * Theme.s7)
        height: 42
        radius: 21
        antialiasing: true
        color: Theme.soften(Theme.swaOnyx, 0.94)
        border.width: 1
        border.color: Theme.wineLine
        Accessible.role: Accessible.AlertMessage
        Accessible.name: win.note
        HoverHandler { id: toastHov }
        Row {
            id: toastRow
            anchors.centerIn: parent
            spacing: Theme.s6
            Text { width: Math.min(implicitWidth, toast.parent.width - 60 - 2 * Theme.s7 - (undoT.visible ? undoT.width + Theme.s6 : 0)); elide: Text.ElideRight
                   anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: win.note; color: Theme.swaW; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
            Text {
                id: undoT
                visible: win.noteUndo !== null
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Undo")
                color: Theme.swaW
                font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.Bold; font.underline: undoHov.hovered
                renderType: Theme.textCrisp
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Undo")
                Accessible.onPressAction: win.takeBack()
                TapHandler { onTapped: win.takeBack() }
                HoverHandler { id: undoHov; cursorShape: Qt.PointingHandCursor }
            }
        }
    }

    MediaSheets { id: sheets; anchors.fill: parent; z: 85; app: win; onClosed: win.takeKeys() }
    AskSheet { id: ask; anchors.fill: parent; z: 90 }
}
