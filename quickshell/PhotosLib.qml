pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import QtQuick

// The Photos library's DATA: what section is open, the pictures in it, the counts for the rail, albums,
// folders, people, places, Recently Deleted, the lazy thumbnails, and the selection. Everything comes from
// photos-io.py (one process per question, answers that arrive late for an old question are dropped).
// No pixels here: PhotosLibrary.qml draws it.
//
// An item is the array photos-io.py `list` returns:
//   [0 path, 1 taken (epoch s), 2 w, 3 h, 4 kind "photo"|"video", 5 duration s, 6 thumb file, 7 favourite 0|1,
//    8 town, 9 country, 10 lat, 11 lon, 12 bytes]
Item {
    id: lib
    visible: false

    // ── what is shown ──
    property string section: "all"        // all fav recent videos screens pano edited hidden dupes
                                          // album folder person place | albums folders people places trash
    property var arg: ({})                // album {album,name} · folder {folder,name} · person {person,name} · place {place,country}
    property string query: ""
    property string zoom: "days"          // years | months | days | all   (timeline sections)
    property int tile: 150                // the tile edge the grid aims for (the slider)
    readonly property bool gridSection: ["albums", "folders", "people", "places", "trash"].indexOf(lib.section) < 0
    readonly property bool timeline: lib.gridSection && ["all", "fav", "recent", "videos", "screens", "pano", "edited", "hidden"].indexOf(lib.section) >= 0

    // ── data ──
    property var items: []
    property var months: []               // years / months covers
    property var counts: ({})
    property var albums: []
    property var folders: []
    property var people: []
    property bool peopleAvailable: false
    property var places: []
    property var countries: []
    property var trash: []
    property var onThisDay: []
    property var thumbs: ({})             // path -> thumbnail file, made on demand
    property string thumbDir: ""          // where the thumbnails are (an item carries only the file's name)
    property var config: ({})
    property bool loading: false
    property bool loaded: false           // the first answer is in (until then the grid shows "Looking…")
    property bool scanning: false
    property int scanDone: 0
    property int scanTotal: 0
    property int scanFound: 0
    property bool importing: false
    property int importDone: 0
    property int importTotal: 0
    property string importName: ""
    property var sources: []              // cameras / phones / cards with a DCIM folder

    // ── selection (paths) ──
    property var sel: ({})
    property int selCount: 0
    property string anchorPath: ""        // where a Shift-range starts
    property bool selecting: false        // the Select button: a click ticks instead of opening

    signal notice(string text)
    signal noticeUndo(string text, var run)     // a notice with an Undo button (the window shows it a little longer)
    signal noticeSoft(string text)              // background news (a rescan): never pushes an Undo notice away
    // T-0229 (PRP-0443): a section's own call came back, with its list or without one. The library waits on this, not
    // on the list changing, so a helper that fails (or is not there) ends the wait instead of leaving "Reading…" up.
    signal answered(string section)
    onAnswered: function (s) { if (s === lib.section) lib.asking = false; }
    property bool listFailed: false              // the open grid's own list (Recently Deleted's too)
    property bool monthsFailed: false            // the cards of Years and Months, a call of their own
    property bool memoriesFailed: false          // "On this day", another one
    readonly property bool carded: lib.timeline && (lib.zoom === "years" || lib.zoom === "months")
    // is there anything to see in the grid, and was the last read of it a bad one
    readonly property bool hasView: lib.carded ? lib.months.length > 0 : lib.items.length > 0
    readonly property bool viewFailed: lib.section === "trash" ? lib.trashFailed : lib.listFailed || lib.carded && lib.monthsFailed
    readonly property bool viewOld: lib.section === "trash" ? lib.trashFailed : lib.carded ? lib.monthsFailed : lib.listFailed
    // nothing to see YET: an answer is still on its way (only asked where there is nothing on screen)
    readonly property bool viewComing: !lib.loaded || lib.loading || lib.carded && !lib.monthsFailed && (lib.monthsLoading || lib._monthsOf !== lib.question)
    readonly property bool busy: lib.loading || lib.monthsLoading || lib.asking        // a read is under way
    property bool asking: false                  // the same for the albums, folders, people, places and the bin
    readonly property bool memories: lib.section === "all" && !lib.query.length && lib.zoom === "days"
    // T-0229 r4: failure is remembered PER SECTION. One global flag let a good folders read
    // erase a failed people read, and the page then claimed knowledge it did not have.
    property bool albumsFailed: false
    property bool foldersFailed: false
    property bool peopleFailed: false
    property bool placesFailed: false
    property bool trashFailed: false
    signal opened(var paths, int index)   // the viewer is asked to show `paths` from `index`
    signal changed()                      // something on disk / in the index changed (the viewer re-reads)

    readonly property string home: Quickshell.env("HOME") || ""
    function io() { return Quickshell.shellPath("photos-io.py"); }

    // ── titles ──
    readonly property var sectionNames: ({
        all: qsTr("Library"), fav: qsTr("Favourites"), recent: qsTr("Recently Added"), videos: qsTr("Videos"),
        screens: qsTr("Screenshots"), pano: qsTr("Panoramas"), edited: qsTr("Edited"), hidden: qsTr("Hidden"),
        dupes: qsTr("Duplicates"), albums: qsTr("Albums"), folders: qsTr("Folders"), people: qsTr("People"),
        places: qsTr("Places"), trash: qsTr("Recently Deleted")
    })
    readonly property string title: {
        if (lib.section === "album" || lib.section === "folder" || lib.section === "person") return lib.arg.name || "";
        if (lib.section === "place") return lib.arg.place || lib.arg.country || qsTr("Place");
        if (lib.query.length && lib.section === "all") return qsTr("Search");
        return lib.sectionNames[lib.section] || qsTr("Library");
    }

    // ── one process per question ──
    Component {
        id: jobC
        Process {
            id: job
            property var done: null
            property var line: null
            property bool raw: false             // hand each line over unparsed (the caller parses it later)
            property int seq: 0
            running: false
            stdout: SplitParser {
                onRead: function (data) {
                    if (job.raw) { job.line(data); return; }
                    if (!job.line) { job._buf += data + "\n"; return; }
                    try { job.line(JSON.parse(data)); } catch (e) { }
                }
            }
            property string _buf: ""
            stderr: StdioCollector { id: errOut }
            onExited: function (code) {
                if (code !== 0) console.warn("[Photos] " + job.command[2] + " stderr: " + String(errOut.text).trim().split("\n").slice(-2).join(" | "));
                var j = null;
                if (!job.line) {
                    try { j = JSON.parse(job._buf); } catch (e) { j = null; }
                } else {
                    j = { ok: code === 0 };
                }
                if (code !== 0 && !job.line) console.warn("[Photos] " + job.command[2] + " exited " + code);
                if (job.done) {
                    try { job.done(j); } catch (e2) { console.warn("[Photos] " + e2); }
                }
                Qt.callLater(job.destroy);
            }
        }
    }
    // call(args, done(json))             one JSON document back
    // stream(args, line(json), done())   one callback per line, then done
    // the heavy commands run at the lowest CPU priority and in the idle I/O class (photos-io.py also lowers
    // itself, so a command started any other way is just as polite)
    readonly property var heavy: ["scan", "thumbs", "avatars", "import", "export", "poster", "dupes"]
    function argv(args) {
        var base = ["python3", lib.io()];
        if (lib.heavy.indexOf(args[0]) >= 0) base = ["nice", "-n", "19", "ionice", "-c", "3"].concat(base);
        return base.concat(args);
    }
    function call(args, done) {
        var p = jobC.createObject(lib, { command: lib.argv(args), done: done || null });
        p.running = true;
        return p;
    }
    function stream(args, line, done) {
        var p = jobC.createObject(lib, { command: lib.argv(args), line: line, done: done || null });
        p.running = true;
        return p;
    }

    // ── loading ──
    property int listSeq: 0
    function query_() {
        var q = { section: lib.section };
        for (var k in lib.arg) q[k] = lib.arg[k];
        if (lib.query.length) q.q = lib.query;
        return q;
    }
    // What a grid shows belongs to ONE question (section, search). Only a good answer changes it: the same question asked
    // again keeps its last good answer when the read fails, and says so; another question never shows it (T-0229).
    property string _itemsOf: ""          // the question `items` answers
    property string _monthsOf: ""         // the question `months` answers
    property string _memoriesOf: ""       // the day `onThisDay` is about
    property bool monthsLoading: false
    readonly property string question: JSON.stringify([lib.section, lib.arg, lib.query])
    readonly property bool current: lib._itemsOf === lib.question
    function reload() {
        // a failure stands until a good answer of the same call: a second try that is still under way has proved nothing
        lib.refreshCounts();
        if (!lib.gridSection) {
            ++lib.listSeq;                // a list that is still on its way is not for this page
            lib.loading = lib.monthsLoading = false;
            lib.asking = true;
        }
        if (lib.section === "albums") { lib.loadAlbums(); return; }
        if (lib.section === "folders") { lib.loadFolders(); return; }
        if (lib.section === "people") { lib.loadPeople(); return; }
        if (lib.section === "places") { lib.loadPlaces(); return; }
        if (lib.section === "trash") { lib.loadTrash(); return; }
        var seq = ++lib.listSeq, asked = lib.question;
        lib.asking = false;
        lib.loading = true;
        var q = lib.query_();
        q.chunk = 4000;
        lib._raw = [];
        lib._chunks = [];
        lib._rawDone = false;
        lib._rawGood = lib._rawBad = lib._rawEnd = false;
        lib._parseSeq = seq;
        var p = jobC.createObject(lib, { command: lib.argv(["list", JSON.stringify(q)]), raw: true,
            line: function (data) { if (seq === lib.listSeq) { lib._raw.push(data); parseT.start(); } },
            done: function (j) { if (seq === lib.listSeq) { lib._rawDone = true; lib._rawGood = !!(j && j.ok); parseT.start(); } } });
        p.running = true;
        lib.monthsLoading = lib.carded;
        if (lib.carded) {
            lib.call(["years", JSON.stringify(q)], function (j) {
                if (seq !== lib.listSeq) return;
                lib.monthsLoading = false;
                lib.monthsFailed = !(j && j.ok);
                if (j && j.ok) { lib.months = j.months || []; lib._monthsOf = asked; }
                else if (lib._monthsOf !== asked) lib.months = [];
            });
        }
        if (lib.section === "all" && !lib.query.length) {
            var day = new Date().toDateString();
            lib.call(["onthisday"], function (j) {
                lib.memoriesFailed = !(j && j.ok);
                if (j && j.ok) { lib.onThisDay = j.years || []; lib._memoriesOf = day; }
                else if (lib._memoriesOf !== day) lib.onThisDay = [];         // yesterday's row is not about this day
            });
        }
    }
    // the list arrives in lines of a few thousand pictures; ONE line is parsed per turn of the event loop
    property var _raw: []
    property var _chunks: []
    property bool _rawDone: false
    property bool _rawGood: false
    property int _parseSeq: 0
    property bool _rawBad: false
    property bool _rawEnd: false
    property int _headVideos: 0
    property int listVideos: 0
    readonly property bool prof: (Quickshell.env("PHOTOS_PROFILE") || "") === "1"      // timing lines, off unless asked
    Timer { id: parseT; interval: 0; onTriggered: lib._parseOne() }
    function _parseOne() {
        if (lib._parseSeq !== lib.listSeq) return;
        if (lib._raw.length) {
            var j = null, tp = Date.now();
            try { j = JSON.parse(lib._raw.shift()); } catch (e) { j = null; }
            if (lib.prof) console.log("[Photos] parse chunk " + (Date.now() - tp) + " ms");
            if (j && j.items) lib._chunks.push(j.items);
            else if (j && j.head) { if (j.thumbDir) lib.thumbDir = j.thumbDir; lib._headVideos = j.videos || 0; }
            else if (!(j && j.end)) lib._rawBad = true;            // not a line of a list: the answer is not a whole one
            if (j && j.end) lib._rawEnd = true;
            if (lib._raw.length || lib._rawDone) parseT.start();
            return;
        }
        if (!lib._rawDone) return;
        lib._rawDone = false;
        lib.loading = false;
        lib.loaded = true;
        // a whole list starts with its head and ends with its end. Anything less changes nothing on screen
        lib.listFailed = !lib._rawGood || lib._rawBad || !lib._rawEnd;
        if (lib.listFailed) {
            lib._chunks = [];
            if (!lib.current) { lib.items = []; lib.listVideos = 0; lib._itemsOf = lib.question; }
            lib.pruneSel();
            return;
        }
        var t1 = Date.now();
        var all = lib._chunks.length === 1 ? lib._chunks[0] : Array.prototype.concat.apply([], lib._chunks);
        var t2 = Date.now();
        lib._chunks = [];
        lib.listVideos = lib._headVideos;
        lib._itemsOf = lib.question;
        lib.items = all;
        var t3 = Date.now();
        lib.pruneSel();
        if (lib.prof) console.log("[Photos] concat " + (t2 - t1) + " ms, assign+bindings " + (t3 - t2) + " ms");
    }
    function refreshCounts() {
        lib.call(["counts"], function (j) { if (j && j.ok) lib.counts = j; });
        if (lib.section !== "albums") lib.call(["albums"], function (j) { if (j && j.ok) { lib.albums = j.albums; lib.albumsFailed = false; } });
    }
    function loadAlbums() { lib.call(["albums"], function (j) { lib.loaded = true; lib.albumsFailed = !(j && j.ok); if (j && j.ok) lib.albums = j.albums; lib.answered("albums"); }); }
    function loadFolders() { lib.call(["folders"], function (j) { lib.loaded = true; lib.foldersFailed = !(j && j.ok); if (j && j.ok) lib.folders = j.folders; lib.answered("folders"); }); }
    function loadPlaces() {
        lib.call(["places"], function (j) {
            lib.loaded = true;
            lib.placesFailed = !(j && j.ok);
            if (j && j.ok) { lib.places = j.places; lib.countries = j.countries; }
            lib.answered("places");
        });
    }
    // Recently Deleted reuses the grid: each Trash entry as a library item, [17] its Trash id, [18] where it was
    function loadTrash() {
        var seq = lib.listSeq;
        lib.call(["trashlist"], function (j) {
            if (seq !== lib.listSeq || lib.section !== "trash") return;       // the page was left: the bin is not its list
            lib.loaded = true;
            lib.trashFailed = !(j && j.ok);
            lib._itemsOf = lib.question;
            if (j && j.ok) lib.trash = j.items || [];   // a dead or bad answer keeps the bin we had
            lib.items = lib.trash.map(function (t) { return [t.stored, t.when, 0, 0, t.kind, 0, t.th, 0, "", "", null, null, 0, 0, 0, 0, 0, t.id, t.orig, t.ago]; });
            lib.listVideos = lib.trash.filter(function (t) { return t.kind === "video"; }).length;
            lib.pruneSel();
            lib.answered("trash");
        });
    }
    property bool showHiddenPeople: false
    function personPref(id, act, arg, note) {
        var a = ["personpref", String(id), act]; if (arg !== undefined) a.push(String(arg));
        lib.call(a, function (j) {
            if (j && j.ok === false) { lib.notice(j.error); return; }
            if (note) lib.notice(note);
            lib.loadPeople();
        });
    }
    function setAlbumCover(albumId, path) {
        lib.call(["album", "cover", String(albumId), path], function () {
            lib.notice(qsTr("Album cover changed."));
            if (lib.section === "albums") lib.loadAlbums();
        });
    }
    function loadPeople() {
        lib.call(lib.showHiddenPeople ? ["people", "hidden"] : ["people"], function (j) {
            lib.loaded = true;
            lib.peopleFailed = !(j && j.ok);
            // a failed read says nothing about face data or the faces themselves:
            // the helper answers a broken library with ok:false AND people:[], and
            // an empty list is truthy, so only a good answer may touch either —
            // a good empty answer still clears
            if (j && j.ok) {
                lib.peopleAvailable = !!j.available;
                lib.people = j.people || [];
            }
            lib.answered("people");
            var missing = false;
            for (var i = 0; i < lib.people.length; i++) if (!lib.people[i].avatar) missing = true;
            if (missing) lib.stream(["avatars"], function (a) {
                if (a.id === undefined || !a.avatar) return;
                var ps = lib.people.slice();
                for (var k = 0; k < ps.length; k++) if (ps[k].id === a.id) { ps[k] = Object.assign({}, ps[k], { avatar: a.avatar }); }
                lib.people = ps;
            });
        });
    }
    // ── the scan: incremental (photos-io.py skips unchanged folders), newest first, PAUSED while the window
    // is closed or hidden (SIGSTOP / SIGCONT to the indexer), the grid refreshed progressively but calmly
    // (when the first pictures are in, then every 20 s, then at the end) so a 60 000-picture first run never
    // re-lays the grid hundreds of times ──
    property var _scanJob: null
    property bool scanPaused: false
    property bool scanShown: false          // the indicator: only for a scan that takes a while
    property real lastScan: 0
    property bool _firstShown: false
    function scan(full) {
        if (lib.scanning) { if (lib.scanPaused) lib.resume(); return; }
        lib.scanning = true;
        lib.scanPaused = false;
        lib._firstShown = false;
        lib.scanDone = 0; lib.scanTotal = 0; lib.scanFound = 0;
        scanShowT.restart();
        if (lib.items.length === 0) lib.scanShown = true;     // an empty grid: say at once that pictures are being added
        lib._scanJob = lib.stream(full ? ["scan", "--full"] : ["scan"], function (j) {
            if (j.phase === "walk") lib.scanFound = j.found;
            else if (j.phase === "index") {
                lib.scanDone = j.done; lib.scanTotal = j.total;
                if (j.found !== undefined) lib.scanFound = j.found;
            } else if (j.phase === "committed") {
                // pictures are in the index: show the first ones at once, then refresh calmly
                if (!lib._firstShown) { lib._firstShown = true; lib.reload(); }
                if (!liveReloadT.running) liveReloadT.start();
            } else if (j.ok) {
                if (j.added || j.removed) lib.noticeSoft(j.added && j.removed ? qsTr("%1 new, %2 gone").arg(j.added).arg(j.removed)
                                                    : j.added ? qsTr("%1 new pictures").arg(j.added) : qsTr("%1 pictures are gone").arg(j.removed));
            }
        }, function () {
            lib.scanning = false; lib.scanPaused = false; lib.scanShown = false; lib._scanJob = null;
            lib.lastScan = Date.now();
            lib.dirty = false;
            liveReloadT.stop(); scanShowT.stop();
            lib.reload();
            // then, still in the background, which pictures are true duplicates (content, not just size)
            lib.call(["dupes"], function (j) { if (j && j.ok) lib.refreshCounts(); });
        });
    }
    function pause() {
        if (lib.scanning && !lib.scanPaused && lib._scanJob) { lib._scanJob.signal(19); lib.scanPaused = true; }   // SIGSTOP
        lib.paused = true;
    }
    function resume() {
        lib.paused = false;
        if (lib.scanning && lib.scanPaused && lib._scanJob) { lib._scanJob.signal(18); lib.scanPaused = false; }    // SIGCONT
        if (lib._wantN > 0) wantTimer.restart();
        if (lib.dirty && !lib.scanning) watchDebounce.restart();
    }
    property bool paused: false             // the window is closed / hidden: no new background work starts
    // ── keeping the library current while the shell runs: an inotify watch on the library folders (debounced:
    // a burst of files, e.g. a camera import, is ONE scan a couple of seconds after the last file lands) and a
    // light rescan now and then (the scan reads only folders whose time changed, so it is cheap). Pictures
    // are only ever read. While the window is closed / hidden nothing new starts: the change is remembered
    // (`dirty`) and picked up when Photos opens. ──
    property bool dirty: false
    readonly property var watchRoots: (lib.config && lib.config.config && lib.config.config.roots) || []
    property bool watchOn: lib.watchRoots.length > 0
    // (re)start the watch whenever the list of folders is known or changes
    property string _watching: ""
    function startWatch() {
        var key = lib.watchRoots.join("\n");
        if (key === lib._watching && watcher.running) return;
        lib._watching = key;
        if (watcher.running) watcher.running = false;
        if (!lib.watchRoots.length) return;
        watcher.command = ["setpriv", "--pdeathsig", "TERM", "nice", "-n", "19", "inotifywait", "-m", "-r", "-q", "-e", "create,close_write,moved_to,moved_from,delete",
                           "--format", "%e|%w%f"].concat(lib.watchRoots);
        watcher.running = true;
    }
    onWatchRootsChanged: Qt.callLater(lib.startWatch)
    function _changed() {
        lib.dirty = true;
        if (!lib.paused) watchDebounce.restart();
    }
    Timer { id: watchDebounce; interval: 2500; onTriggered: if (lib.dirty && !lib.paused) lib.scan(false) }
    Timer {
        id: periodicT; interval: 600000; repeat: true; running: lib.watchOn
        onTriggered: { if (lib.paused) lib.dirty = true; else if (!lib.scanning) lib.scan(false); }
    }
    Process {
        id: watcher
        property bool slotIgnore: true         // AppSlot may let Viewer go while this file watcher runs (it starts again with the app)
        running: false
        stdout: SplitParser {
            onRead: function (data) {
                var f = String(data).split("|").slice(1).join("|").toLowerCase();
                // a hidden folder or file below a library folder (.thumbnails, .trash…) is not a picture
                var rel = f; for (var i = 0; i < lib.watchRoots.length; i++) if (f.indexOf(lib.watchRoots[i].toLowerCase() + "/") === 0) rel = f.slice(lib.watchRoots[i].length);
                if (rel.indexOf("/.") >= 0) return;
                if (/\.(png|jpe?g|gif|bmp|webp|tiff?|avif|heic|heif|jxl|mp4|mov|m4v|mkv|webm|avi|3gp)$/.test(f) || f.charAt(f.length - 1) === "/" || String(data).indexOf("ISDIR") >= 0)
                    lib._changed();
            }
        }
        stderr: StdioCollector { id: watchErr }
        onExited: function (code) { console.warn("[Photos] watch ended (" + code + "): " + String(watchErr.text).trim().slice(0, 200)); if (lib.watchOn) watchRestart.restart(); }
    }
    // the watch ended (a folder went away, too many watches): try again in a minute; the periodic rescan covers the gap
    Timer { id: watchRestart; interval: 60000; onTriggered: { if (lib.watchOn && !watcher.running) lib.startWatch(); } }
    Timer { id: scanShowT; interval: 1500; onTriggered: if (lib.scanning && lib.scanTotal > 0) lib.scanShown = true }
    Timer { id: liveReloadT; interval: 15000; onTriggered: if (lib.scanning && !lib.scanPaused) lib.reload() }
    // ask the backend for the newest state without the reload's cost when it changes nothing
    // another page: what the grid held, and what went wrong with it, is not this page's
    function forget() {
        lib.items = [];
        lib.months = [];
        lib.listVideos = 0;
        lib._itemsOf = lib._monthsOf = "";
        lib.listFailed = lib.monthsFailed = lib.trashFailed = false;
    }
    function open(section, arg) {
        lib.section = section;
        lib.arg = arg || ({});
        lib.forget();
        lib.clearSel();
        lib.selecting = false;
        lib.reload();
    }
    function search(text) {
        lib.query = String(text || "").trim();
        if (!lib.gridSection) { lib.section = "all"; lib.arg = ({}); lib.forget(); }
        // the pictures of the last search stay until the answer is in (the head says "Looking…"), its month cards do not
        if (lib._monthsOf !== lib.question) { lib.months = []; lib.monthsFailed = false; }
        lib.clearSel();
        lib.reload();
    }

    // ── lazy thumbnails: tiles ask, a short timer gathers the asks into one process ──
    property var _want: ({})
    property int _wantN: 0
    property bool _thumbBusy: false
    property var _got: ({})
    function thumb(it) {
        var p = it[0];
        var t = it[6];
        return lib.thumbs[p] || (t ? (t.charAt(0) === "/" ? t : (lib.thumbDir.length ? lib.thumbDir + t + ".jpg" : "")) : "");
    }
    function need(path) {
        if (!path || lib.thumbs[path] || lib._want[path]) return;
        lib._want[path] = true;
        lib._wantN++;
        wantTimer.restart();
    }
    Timer {
        id: wantTimer
        interval: 40
        onTriggered: lib._flushWant()
    }
    Timer {
        id: gotTimer
        interval: 90
        onTriggered: {
            var m = Object.assign({}, lib.thumbs);
            for (var k in lib._got) m[k] = lib._got[k];
            lib._got = ({});
            lib.thumbs = m;
        }
    }
    function _flushWant() {
        if (lib._thumbBusy || lib._wantN === 0 || lib.paused) return;
        var paths = [];
        for (var k in lib._want) { if (lib._want[k] === true) { paths.push(k); lib._want[k] = 1; } if (paths.length >= 48) break; }
        if (!paths.length) { lib._wantN = 0; return; }
        lib._wantN = Math.max(0, lib._wantN - paths.length);
        lib._thumbBusy = true;
        lib.stream(["thumbs"].concat(paths), function (j) {
            if (j.path && j.th) { lib._got[j.path] = j.th; gotTimer.start(); }
            else if (j.path && j.bad) { lib._got[j.path] = "!"; gotTimer.start(); }
        }, function () { lib._thumbBusy = false; if (lib._wantN > 0) wantTimer.restart(); });
    }

    // ── selection ──
    function isSel(path) { return lib.sel[path] === true; }
    function setSel(paths, on) {
        var m = Object.assign({}, lib.sel), n = lib.selCount;
        for (var i = 0; i < paths.length; i++) {
            var was = m[paths[i]] === true;
            if (on && !was) { m[paths[i]] = true; n++; }
            else if (!on && was) { delete m[paths[i]]; n--; }
        }
        lib.sel = m;
        lib.selCount = n;
    }
    function toggleSel(path) { lib.setSel([path], !lib.isSel(path)); lib.anchorPath = path; }
    function onlySel(path) { lib.sel = ({}); lib.selCount = 0; lib.setSel([path], true); lib.anchorPath = path; }
    function clearSel() { lib.sel = ({}); lib.selCount = 0; lib.anchorPath = ""; }
    function selectAll() {
        var a = [];
        for (var i = 0; i < lib.items.length; i++) a.push(lib.items[i][0]);
        lib.sel = ({}); lib.selCount = 0;
        lib.setSel(a, true);
    }
    function rangeTo(path) {
        var a = lib.indexOf(lib.anchorPath), b = lib.indexOf(path);
        if (a < 0) { lib.toggleSel(path); return; }
        var lo = Math.min(a, b), hi = Math.max(a, b), ps = [];
        for (var i = lo; i <= hi; i++) ps.push(lib.items[i][0]);
        lib.setSel(ps, true);
    }
    function selected() {
        // in the order of the grid
        var out = [];
        for (var i = 0; i < lib.items.length; i++) if (lib.sel[lib.items[i][0]] === true) out.push(lib.items[i][0]);
        return out;
    }
    function pruneSel() {
        if (!lib.selCount) return;
        var keep = ({}), n = 0;
        for (var i = 0; i < lib.items.length; i++) if (lib.sel[lib.items[i][0]] === true) { keep[lib.items[i][0]] = true; n++; }
        lib.sel = keep; lib.selCount = n;
    }
    function indexOf(path) {
        for (var i = 0; i < lib.items.length; i++) if (lib.items[i][0] === path) return i;
        return -1;
    }
    function itemOf(path) { var i = lib.indexOf(path); return i >= 0 ? lib.items[i] : null; }
    function paths() { var a = []; for (var i = 0; i < lib.items.length; i++) a.push(lib.items[i][0]); return a; }

    // ── actions (each answers with a short notice and re-reads what changed) ──
    function openAt(index) {
        if (index < 0 || index >= lib.items.length) return;
        lib.opened(lib.paths(), index);
    }
    function favourite(paths, on) {
        if (!paths.length) return;
        lib.call(["fav", on ? "1" : "0"].concat(paths), function () {
            var m = lib.items.slice(), set = ({});
            for (var i = 0; i < paths.length; i++) set[paths[i]] = true;
            for (var k = 0; k < m.length; k++) if (set[m[k][0]]) { m[k] = m[k].slice(); m[k][7] = on ? 1 : 0; }
            lib.items = m;
            lib.notice(on ? (paths.length === 1 ? qsTr("Added to Favourites") : qsTr("%1 added to Favourites").arg(paths.length))
                          : (paths.length === 1 ? qsTr("Removed from Favourites") : qsTr("%1 removed from Favourites").arg(paths.length)));
            if (lib.section === "fav") lib.reload(); else lib.refreshCounts();
            lib.changed();
        });
    }
    function allFav(paths) {
        for (var i = 0; i < paths.length; i++) { var it = lib.itemOf(paths[i]); if (!it || !it[7]) return false; }
        return paths.length > 0;
    }
    function hide(paths, on) {
        if (!paths.length) return;
        lib.call(["hide", on ? "1" : "0"].concat(paths), function () {
            lib.notice(on ? qsTr("Hidden. They are in Utilities ▸ Hidden.") : qsTr("Shown in the library again"));
            lib.clearSel();
            lib.reload();
        });
    }
    function trashPaths(paths) {
        if (!paths.length) return;
        lib.call(["trash"].concat(paths), function (j) {
            var n = j && j.moved ? j.moved.length : 0, f = j && j.failed ? j.failed.length : 0;
            var ids = j && j.ids ? j.ids : [];
            var msg = f ? qsTr("Moved %1 to Recently Deleted, %2 could not be moved").arg(n).arg(f)
                        : (n === 1 ? qsTr("Moved to Recently Deleted") : qsTr("Moved %1 to Recently Deleted").arg(n));
            if (ids.length) lib.noticeUndo(msg, function () { lib.restore(ids); });
            else lib.notice(msg);
            lib.clearSel();
            lib.reload();
            lib.changed();
        });
    }
    // Why the helper left entries of Recently Deleted alone ("left": one word each, photos-io.py says which), in plain words: one
    // picture gets a sentence, several get the reasons with their numbers: "2 (drive or folder not there), 1 (not enough room)".
    readonly property var leftOne: ({
        away: qsTr("the drive or folder it came from is not there"), room: qsTr("not enough room where it came from"),
        denied: qsTr("no permission to change its folder"), changed: qsTr("it has changed or is gone from the Trash"),
        bin: qsTr("Recently Deleted could not be read"), failed: qsTr("the disk gave an error")
    })
    readonly property var leftMany: ({
        away: qsTr("drive or folder not there"), room: qsTr("not enough room"), denied: qsTr("no permission"),
        changed: qsTr("changed or gone"), bin: qsTr("Recently Deleted could not be read"), failed: qsTr("disk error")
    })
    function whyLeft(left) {
        var n = ({}), out = [];
        for (var i = 0; i < left.length; i++) { var w = lib.leftMany[left[i].why] ? left[i].why : "failed"; n[w] = (n[w] || 0) + 1; }
        for (var k in lib.leftMany) if (n[k]) out.push(qsTr("%1 (%2)").arg(n[k]).arg(lib.leftMany[k]));
        return out.join(", ");
    }
    function restore(ids, then) {
        if (!ids.length) return;
        lib.call(["restore"].concat(ids), function (j) {
            lib.notice(!j ? qsTr("Nothing was put back: the photo helper stopped")
                     : j.left.length === 1 && ids.length === 1 ? qsTr("Not put back: %1").arg(lib.leftOne[j.left[0].why] || lib.leftOne.failed)
                     : j.left.length ? (j.restored ? qsTr("Put back %1. Left alone: %2").arg(j.restored) : qsTr("Nothing was put back. Left alone: %1")).arg(lib.whyLeft(j.left))
                     : j.restored === 1 ? qsTr("Put back") : qsTr("Put back %1").arg(j.restored));
            lib.clearSel();
            lib.reload();
            lib.changed();
            if (then) then(j && j.paths ? j.paths : []);
        });
    }
    function purge(ids) {
        lib.call(["purge"].concat(ids), function (j) {
            lib.notice(!j ? qsTr("The photo helper stopped. Look again to see what is still here.")
                     : j.left.length === 1 && ids.length === 1 ? qsTr("Not deleted: %1").arg(lib.leftOne[j.left[0].why] || lib.leftOne.failed)
                     : j.left.length ? (j.purged ? qsTr("Deleted %1 for good. Left alone: %2").arg(j.purged) : qsTr("Nothing was deleted. Left alone: %1")).arg(lib.whyLeft(j.left))
                     : qsTr("Deleted %1 for good").arg(j.purged));
            lib.clearSel();
            lib.reload();
        });
    }
    function addToAlbum(id, name, paths) {
        lib.call(["album", "add", String(id)].concat(paths), function () {
            lib.notice(paths.length === 1 ? qsTr("Added to “%1”").arg(name) : qsTr("%1 added to “%2”").arg(paths.length).arg(name));
            lib.refreshCounts();
            if (lib.section === "album" && lib.arg.album === id) lib.reload();
        });
    }
    function newAlbum(name, paths, then) {
        lib.call(["album", "create", name].concat(paths || []), function (j) {
            if (!j || !j.ok) return;
            lib.notice(paths && paths.length ? qsTr("Made “%1” with %2").arg(j.name).arg(paths.length) : qsTr("Made “%1”").arg(j.name));
            lib.refreshCounts();
            if (lib.section === "albums") lib.loadAlbums();
            if (then) then(j);
        });
    }
    function removeFromAlbum(paths) {
        if (lib.section !== "album" || !paths.length) return;
        lib.call(["album", "remove", String(lib.arg.album)].concat(paths), function () {
            lib.notice(qsTr("Removed from “%1”. The pictures are still in the library.").arg(lib.arg.name));
            lib.clearSel();
            lib.reload();
        });
    }
    function renameAlbum(id, name) {
        lib.call(["album", "rename", String(id), name], function (j) {
            if (j && j.ok === false) { lib.notice(j.error); return; }
            if (lib.section === "album" && lib.arg.album === id) lib.arg = { album: id, name: name };
            lib.refreshCounts();
            if (lib.section === "albums") lib.loadAlbums();
        });
    }
    function deleteAlbum(id, name) {
        lib.call(["album", "delete", String(id)], function () {
            lib.notice(qsTr("Album “%1” deleted. Its pictures are still in the library.").arg(name));
            if (lib.section === "album" && lib.arg.album === id) lib.open("albums");
            else { lib.refreshCounts(); if (lib.section === "albums") lib.loadAlbums(); }
        });
    }
    function share(paths) {
        if (!paths.length) return;
        lib.call(["share"].concat(paths), function (j) {
            lib.notice(j && j.ok ? (paths.length === 1 ? qsTr("Copied — paste it anywhere") : qsTr("%1 copied — paste them in Files or a chat").arg(paths.length))
                                 : qsTr("Could not copy"));
        });
    }
    // phones that can take a file (KDE Connect), refreshed whenever a Share menu opens
    property var phones: []
    property int phonesOffline: 0
    property string phoneErr: ""
    Timer { interval: 1500; running: true; onTriggered: lib.loadPhones() }
    function loadPhones() {
        if (!SettingsStore.boolValue("phone_link_enabled", false)) {     // Q-014: asking KDE Connect would start it
            lib.phones = []; lib.phonesOffline = 0; lib.phoneErr = "";
            return;
        }
        lib.call(["phones"], function (j) {
            lib.phones = (j && j.phones) ? j.phones : [];
            lib.phonesOffline = (j && j.pairedOffline) || 0;
            lib.phoneErr = (j && j.error) || "";
        });
    }
    function sendToPhone(dev, name, paths) {
        lib.notice(qsTr("Sending to %1…").arg(name));
        lib.call(["sendphone", dev].concat(paths), function (j) {
            lib.notice(j && j.ok ? (paths.length === 1 ? qsTr("Sent to %1").arg(name) : qsTr("%1 pictures sent to %2").arg(paths.length).arg(name))
                                 : qsTr("Could not send to %1 — is the phone awake and nearby?").arg(name));
        });
    }
    function wallpaper(path) {
        lib.call(["wallpaper", path], function (j) { lib.notice(j && j.ok ? qsTr("Wallpaper set") : qsTr("The wallpaper could not be changed")); });
    }
    function importFrom(src) {
        if (lib.importing || !src) return;
        lib.importing = true;
        lib.importDone = 0; lib.importTotal = 0; lib.importName = "";
        var last = null, why = "";
        lib.stream(["import", src], function (j) {
            if (j.error) why = j.error;
            if (j.total !== undefined && j.ok === undefined) { lib.importDone = j.done; lib.importTotal = j.total; lib.importName = j.name || ""; }
            if (j.ok !== undefined && j.copied !== undefined) last = j;
        }, function () {
            lib.importing = false;
            if (why) lib.notice(why);
            else if (last) lib.notice(last.copied ? qsTr("Imported %1%2").arg(last.copied).arg(last.skipped ? qsTr(" · %1 already in the library").arg(last.skipped) : "")
                                             : (last.skipped ? qsTr("Nothing new: all %1 are already in the library").arg(last.skipped) : qsTr("Nothing to import there")));
            else lib.notice(qsTr("The import did not finish"));
            lib.reload();
            lib.changed();
        });
    }
    function pickAndImport() {
        lib.call(["pickdir", qsTr("Import pictures from")], function (j) { if (j && j.ok && j.path) lib.importFrom(j.path); });
    }
    function findSources() { lib.call(["sources"], function (j) { lib.sources = (j && j.sources) ? j.sources : []; }); }
    function exportTo(paths, mode, edge) {
        if (!paths.length) return;
        lib.call(["pickdir", qsTr("Export to")], function (d) {
            if (!d || !d.ok || !d.path) return;
            var last = null;
            lib.notice(qsTr("Exporting %1…").arg(paths.length));
            lib.stream(["export", JSON.stringify({ dest: d.path, mode: mode, edge: edge || 0 })].concat(paths),
                       function (j) { if (j.exported !== undefined) last = j; },
                       function () { lib.notice(last ? qsTr("Exported %1 to %2").arg(last.exported).arg(last.into) : qsTr("The export did not finish")); });
        });
    }
    function describe(path, text) { lib.call(["describe", path, text], function () { lib.notice(qsTr("Caption saved")); }); }
    function link(copy, orig) { lib.call(["link", copy, orig], function () { lib.refreshCounts(); }); }
    function loadConfig() { lib.call(["config"], function (j) { if (j && j.ok) lib.config = j; }); }
    // the view (Years / Months / Days / All) and the tile size are remembered between sessions
    property bool _prefsIn: false
    Component.onCompleted: lib.call(["config"], function (j) {
        if (j && j.ok) {
            lib.config = j;
            var c = j.config || {};
            if (["years", "months", "days", "all"].indexOf(c.zoom) >= 0) lib.zoom = c.zoom;
            if (c.tile >= 80 && c.tile <= 320) lib.tile = c.tile;
        }
        lib._prefsIn = true;
        if (lib.listSeq > 0 && lib.timeline && lib.zoom !== "days") lib.reload();       // asked before the view was known: ask again for it
    })
    onZoomChanged: if (lib._prefsIn) lib.call(["config", "set", "zoom", lib.zoom], null)
    onTileChanged: if (lib._prefsIn) prefT.restart()
    Timer { id: prefT; interval: 400; onTriggered: lib.call(["config", "set", "tile", String(lib.tile)], null) }
    function addRoot() {
        lib.call(["pickdir", qsTr("Add a folder to the library")], function (d) {
            if (!d || !d.ok || !d.path) return;
            lib.call(["config", "addroot", d.path], lib.rootsChanged_);
        });
    }
    function removeRoot(path) { lib.call(["config", "delroot", path], lib.rootsChanged_); }
    function rootsChanged_(j) {
        if (j && j.ok) { lib.config = j; lib.scan(); }
        else lib.notice(j && j.error ? j.error : qsTr("The library folders could not be changed"));
    }
}
