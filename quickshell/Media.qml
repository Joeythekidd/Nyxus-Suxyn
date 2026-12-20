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
// Pages live in MediaHome / MediaDetail / MediaGrid / MediaTracks / MediaNow /
// MediaTone / MediaSources; the transport is MediaDeck; dialogs MediaSheets;
// the small window MediaMini. Pure helpers: MediaLib.js.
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
                  ? qsTr("%1 songs · %2").arg(win.lib.trackCount || 0).arg(ML.fmtLong(win.lib.totalSec || 0))
                  : qsTr("Library")
    open: Bus.mediaOpen && !win.mini
    onDismissed: Bus.mediaOpen = false

    // ── SIZED FOR THE SCREEN IT IS ACTUALLY ON (TV: larger type and art) ──
    readonly property var scr: win.screen
    readonly property int scrW: scr && scr.width > 0 ? scr.width : 1920
    readonly property int scrH: scr && scr.height > 0 ? scr.height : 1200
    readonly property bool tv: scrW >= 2560
    readonly property real ui: tv ? Math.min(1.75, scrW / 2400) : 1.0
    implicitWidth: tv ? Math.round(scrW * 0.82) : 1180
    implicitHeight: tv ? Math.round(scrH * 0.84) : 760
    minimumSize: Qt.size(980, 640)

    // ══ LIBRARY ═════════════════════════════════════════════════════════════
    property var lib: ({})
    property bool loaded: false
    property bool loadTried: false        // the first scan has answered (even with an error): the "Reading…" state ends
    readonly property bool shown: win.loaded || win.loadTried
    property bool loading: false
    property var byPath: ({})
    readonly property var tracks: win.lib.tracks || []
    property var care: ({})
    property int nowTs: Math.floor(Date.now() / 1000)
    Timer { interval: 60000; running: win.visible; repeat: true; onTriggered: win.nowTs = Math.floor(Date.now() / 1000) }

    function io() { return Quickshell.shellPath("media-io.py"); }
    // One process per job, any number at once; each answers its own callback.
    Component {
        id: jobComp
        Process {
            id: job
            property var cb: null
            running: true
            stdout: StdioCollector {
                onStreamFinished: {
                    var j = null;
                    try { j = JSON.parse(String(this.text)); } catch (e) { j = null; }
                    if (job.cb) {
                        try { job.cb(j); } catch (e2) { console.log("Media: job callback: " + e2); }
                    }
                    win.jobsOn--;
                    job.destroy();
                }
            }
        }
    }
    property int jobsOn: 0
    // AppSlot: the mini player, a job still going, or a song loaded in our own player (playing, or paused with its queue)
    readonly property bool keepAlive: win.mini || win.jobsOn > 0 || win.enriching || win.viaIpc || win.isPlaying
    function run(args, cb) { win.jobsOn++; jobComp.createObject(win, { command: ["python3", win.io()].concat(args), cb: cb || null }); }

    function refresh() {
        if (win.loading) { win.reloadAgain = true; return; }
        win.loading = true;
        win.run(win.autoMixesKey === null ? ["list"] : ["list", "--auto-mixes=" + (win.autoMixesKey ? "on" : "off")], function (j) {
            win.loading = false;
            win.loadTried = true;
            if (j && j.tracks) {
                var m = {};
                for (var i = 0; i < j.tracks.length; i++) m[j.tracks[i].path] = j.tracks[i];
                win.byPath = m;
                win.lib = j;
                win.over = ({});
                win.loaded = true;
                if (j.pending > 0 && !win.enriching) win.enrich();
            }
            if (win.reloadAgain) { win.reloadAgain = false; win.refresh(); }
        });
    }
    property bool reloadAgain: false
    function sheetsRef() { return sheets; }
    property bool enriching: false
    function enrich() {
        win.enriching = true;
        win.run(["enrich"], function () { win.enriching = false; win.refresh(); });
    }
    function refreshCare() { win.run(["care"], function (j) { if (j) win.care = j; }); }
    Timer { id: refreshSoon; interval: 450; onTriggered: win.refresh() }

    // Optimistic hearts and stars: drawn at once, written in the background.
    property var over: ({})
    function lovedOf(t) { var o = win.over[t.path]; return o && o.loved !== undefined ? o.loved : !!t.loved; }
    function ratingOf(t) { var o = win.over[t.path]; return o && o.rating !== undefined ? o.rating : (t.rating || 0); }
    function _over(paths, patch) {
        var o = Object.assign({}, win.over);
        for (var i = 0; i < paths.length; i++) o[paths[i]] = Object.assign({}, o[paths[i]] || {}, patch);
        win.over = o;
    }
    function love(paths, on) {
        paths = win.list(paths);
        if (!paths.length) return;
        win._over(paths, { loved: on });
        win.run(["love", on ? "on" : "off"].concat(paths), function () { refreshSoon.restart(); });
        win.say(on ? (paths.length === 1 ? qsTr("Loved") : qsTr("Loved %1 songs").arg(paths.length))
                   : (paths.length === 1 ? qsTr("No longer loved") : qsTr("%1 songs no longer loved").arg(paths.length)));
    }
    function rate(paths, n) {
        paths = win.list(paths);
        if (!paths.length) return;
        win._over(paths, { rating: n });
        win.run(["rate", String(n)].concat(paths), function () { refreshSoon.restart(); });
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
        if (p !== "search" && win.query.length) { win.query = ""; searchField.text = ""; }
        if (p === "care") win.refreshCare();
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
        var al = win.lib.albums || [];
        for (var i = 0; i < al.length; i++) if (win.albumKey(al[i]) === key) return al[i];
        return null;
    }
    function findNamed(list, name) {
        list = list || [];
        for (var i = 0; i < list.length; i++) if (list[i].name === name) return list[i];
        return null;
    }
    function rowsOf(paths) {
        var out = [];
        paths = win.list(paths);
        for (var i = 0; i < paths.length; i++) {
            var t = win.byPath[paths[i]];
            out.push(t ? t : win.stubTrack(paths[i]));
        }
        return out;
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
    function setQuery(t) {
        if (t.length && win.page !== "search") { win.beforeSearch = { page: win.page, detail: win.detail }; win._set("search", {}); }
        win.query = t;
        if (!t.length && win.page === "search") win._set(win.beforeSearch.page, win.beforeSearch.detail);
    }
    property string songsSort: SettingsStore.stringValue("app_media_songs_sort", "title")
    property bool songsDesc: SettingsStore.boolValue("app_media_songs_desc", false)
    property string albumsSort: SettingsStore.stringValue("app_media_albums_sort", "title")
    property string artistsSort: SettingsStore.stringValue("app_media_artists_sort", "name")
    function setSongsSort(k) {
        if (win.songsSort === k) win.songsDesc = !win.songsDesc;
        else { win.songsSort = k; win.songsDesc = (k === "plays" || k === "added" || k === "rating" || k === "last" || k === "loved"); }
        SettingsStore.setValue("app_media_songs_sort", win.songsSort);
        SettingsStore.setValue("app_media_songs_desc", win.songsDesc);
    }
    readonly property var songsRows: ML.sorted(win.tracks, win.songsSort, win.songsDesc)
    readonly property var albumsShown: {
        var a = (win.lib.albums || []).slice(), k = win.albumsSort;
        a.sort(function (x, y) {
            if (k === "artist") return ML.fold(x.artist).localeCompare(ML.fold(y.artist)) || (x.year - y.year);
            if (k === "year") return (y.year || 0) - (x.year || 0) || ML.fold(x.title).localeCompare(ML.fold(y.title));
            if (k === "added") return (y.added || 0) - (x.added || 0);
            if (k === "plays") return (y.plays || 0) - (x.plays || 0);
            return ML.fold(x.title).localeCompare(ML.fold(y.title));
        });
        return a;
    }
    readonly property var artistsShown: {
        var a = (win.lib.artists || []).slice(), k = win.artistsSort;
        a.sort(function (x, y) {
            if (k === "count") return y.count - x.count;
            if (k === "plays") return (y.plays || 0) - (x.plays || 0);
            if (k === "added") return (y.added || 0) - (x.added || 0);
            return ML.fold(x.name).localeCompare(ML.fold(y.name));
        });
        return a;
    }
    readonly property var recentRows: ML.sorted(win.tracks, "added", true).slice(0, 400)
    readonly property var lovedRows: win.tracks.filter(function (t) { return win.lovedOf(t); })
    readonly property var keptRows: win.tracks.filter(function (t) { return t.kept; })
    readonly property var historyRows: {
        var h = win.lib.history || [], out = [];
        for (var i = 0; i < h.length; i++) {
            var t = win.byPath[h[i].path];
            if (t) out.push(Object.assign({}, t, { _when: h[i].t, path: t.path }));
        }
        return out;
    }
    readonly property var recentlyPlayedAlbums: {
        var seen = {}, out = [], h = win.lib.history || [];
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
        var pl = win.viaIpc ? (win.ipc.playlist || []) : (win.hasSession ? (win.ipc.session.paths || []) : []);
        return win.rowsOf(pl);
    }
    readonly property int qIndex: win.viaIpc ? (win.ipc.index || 0) : (win.hasSession ? (win.ipc.session.index || 0) : -1)
    readonly property var upNext: win.qrows.slice(Math.max(0, win.qIndex + 1))
    readonly property real queueLeft: {
        var s = 0;
        for (var i = 0; i < win.upNext.length; i++) s += win.upNext[i].duration || 0;
        return s + Math.max(0, win.lenSec - win.posSec);
    }

    Timer {
        id: statTimer
        running: win.visible || miniWin.visible
        interval: 1000; repeat: true; triggeredOnStart: true
        onTriggered: win.pollNow()
    }
    Timer { interval: 250; running: win.isPlaying && (win.visible || miniWin.visible); repeat: true; onTriggered: win.posTick = Date.now() }
    property bool polling: false
    property bool bridgeChecked: false
    function pollNow() {
        if (win.polling) return;
        win.polling = true;
        win.run(["status"].concat(win.bridgeChecked ? [] : ["full"]), function (j) {
            win.polling = false;
            if (!j) return;
            if (j.alive) win.bridgeChecked = true;
            var was = win.curPath;
            win.ipc = j;
            win.posBase = Number(j.pos || 0);
            win.posAt = Date.now();
            if (j.alive && j.volume !== undefined) win.cfgVolume = Number(j.volume);
            if (win.curPath !== was) win.loadLyrics();
        });
    }
    function ctl(args, after) {
        win.run(["ctl"].concat(args), function (j) {
            if (j && j.ok === false && j.error) win.say(String(j.error));
            if (after) after(j);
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
        win.run(["play", JSON.stringify({ paths: paths, start: start || 0, shuffle: shuf === undefined ? win.shuffle : shuf })],
                function (j) {
                    if (j && j.ok === false) win.say(String(j.error || qsTr("Could not play that.")));
                    win.bridgeChecked = true;
                    win.pollNow();
                });
    }
    function playRows(rows, i, from) { win.playPaths(win.list(rows).map(function (t) { return t.path; }), i, false, from); }
    function playCollection(kind, it, shuf) {
        win.playPaths(it.paths || [], 0, !!shuf, kind === "album" ? it.title : (it.name || ""));
    }
    function resume() {
        win.run(["play", JSON.stringify({ resume: true })], function () { win.pollNow(); });
    }
    function playNext(paths) {
        paths = win.list(paths);
        if (!paths.length) return;
        if (!win.viaIpc) { win.playPaths(paths, 0, false); return; }
        win.ctl(["insert-next"].concat(paths));
        win.say(paths.length === 1 ? qsTr("Playing next") : qsTr("%1 songs playing next").arg(paths.length));
    }
    function addToQueue(paths) {
        paths = win.list(paths);
        if (!paths.length) return;
        if (!win.viaIpc) { win.playPaths(paths, 0, false); return; }
        win.ctl(["append"].concat(paths));
        win.say(paths.length === 1 ? qsTr("Added to Up Next") : qsTr("Added %1 songs to Up Next").arg(paths.length));
    }
    function playQueueIndex(i) {
        if (win.viaIpc) win.ctl(["play-index", String(i)]);
        else if (win.hasSession) win.playPaths(win.ipc.session.paths, i, false);
    }
    function queueRemove(indices) {
        indices = indices.slice().sort(function (a, b) { return b - a; });
        for (var i = 0; i < indices.length; i++) win.ctl(["remove-index", String(indices[i])]);
        win.sel = ({});
    }
    function queueClear() { win.ctl(["clear"]); win.say(qsTr("Up Next cleared — the song playing keeps playing")); }
    function moveRow(mode, listName, from, to) {
        if (mode === "queue") win.ctl(["move", String(from), String(to)]);
        else if (mode === "playlist") win.run(["pl", "move", listName, String(from), String(to)], function () { win.refresh(); });
    }
    function toggle() {
        if (win.viaIpc) { win.ctl(["toggle"]); win.ipc = Object.assign({}, win.ipc, { paused: !win.ipc.paused }); win.posBase = win.posSec; win.posAt = Date.now(); return; }
        if (win.otherSource) { MediaSource.togglePlaying(); return; }
        if (win.hasSession) { win.resume(); return; }
        if (win.tracks.length) win.playPaths(win.songsRows.map(function (t) { return t.path; }), 0, true);
    }
    function next() {
        if (win.viaIpc) win.ctl(["next"]);
        else if (win.otherSource) MediaSource.next();
    }
    function prev() {
        // Like every desktop player: past three seconds, back to the start.
        if (win.viaIpc) { if (win.posSec > 3) win.seekTo(0); else win.ctl(["prev"]); }
        else if (win.otherSource) MediaSource.previous();
    }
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
        win.say(mode === "" ? qsTr("Sleep timer off")
              : mode === "time" ? qsTr("Music stops in %1 min").arg(minutes)
              : mode === "track" ? qsTr("Music stops after this song") : qsTr("Music stops when Up Next ends"));
    }
    function sleepNow() {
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
                if (win.curPath !== win.sleepTrack || (win.sleepLeft < 1.2 && win.lenSec > 0)) win.sleepNow();
            } else if (win.sleepMode === "queue") {
                win.sleepLeft = win.queueLeft;
                if (win.upNext.length === 0 && win.lenSec > 0 && win.lenSec - win.posSec < 1.2) win.sleepNow();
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
        win.run(["pl", "remove", name].concat(indices.map(String)), function () { win.sel = ({}); win.refresh(); });
        win.say(indices.length === 1 ? qsTr("Removed from “%1”").arg(name) : qsTr("Removed %1 songs from “%2”").arg(indices.length).arg(name));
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
        var rateItems = [];
        for (var s = 5; s >= 1; s--) (function (n) {
            rateItems.push({ label: "★★★★★".substring(0, n) + "☆☆☆☆☆".substring(0, 5 - n), check: one && win.ratingOf(t) === n,
                             action: function () { win.rate(paths, n); } });
        })(s);
        rateItems.push({ separator: true }, { label: qsTr("No rating"), action: function () { win.rate(paths, 0); } });
        var rows = [];
        if (ctx && ctx.mode === "queue") rows.push({ label: qsTr("Play now"), icon: "play", action: function () { win.playQueueIndex(ctx.index); } });
        else rows.push({ label: one ? qsTr("Play") : qsTr("Play %1 songs").arg(paths.length), icon: "play", hint: "Enter",
                         action: function () { win.playPaths(paths, 0, false); } });
        rows.push({ label: qsTr("Play next"), icon: "next", action: function () { win.playNext(paths); } },
                  { label: qsTr("Add to Up Next"), icon: "list", action: function () { win.addToQueue(paths); } },
                  { label: qsTr("Add to playlist"), icon: "plus", items: win.addToPlaylistItems(paths) },
                  { separator: true },
                  { label: allLoved ? qsTr("Unlove") : qsTr("Love"), icon: "heart", hint: "L", action: function () { win.love(paths, !allLoved); } },
                  { label: qsTr("Rating"), icon: "star", items: rateItems });
        if (one && !t.stream) {
            rows.push({ separator: true },
                      { label: qsTr("Go to album"), icon: "disk", enabled: !!t.album, action: function () { win.openAlbumOf(t); } },
                      { label: qsTr("Go to artist"), icon: "user", enabled: !!t.artist, action: function () { win.openArtist(t.artist); } },
                      { label: qsTr("Get info"), icon: "info", hint: "Ctrl+I", action: function () { sheets.showInfo(t.path); } });
        }
        if (ctx && ctx.mode === "playlist")
            rows.push({ separator: true }, { label: one ? qsTr("Remove from this playlist") : qsTr("Remove %1 from this playlist").arg(paths.length),
                                             icon: "minus", hint: "Del", danger: true, confirm: false, action: function () { win.plRemove(ctx.list, ctx.rows.length ? ctx.rows : [ctx.index]); } });
        if (ctx && ctx.mode === "queue")
            rows.push({ separator: true }, { label: qsTr("Remove from Up Next"), icon: "minus", hint: "Del", action: function () { win.queueRemove(ctx.rows.length ? ctx.rows : [ctx.index]); } });
        if (!t.stream)
            rows.push({ separator: true },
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
        if (kind === "album" || kind === "artist") rows.push({ label: qsTr("Love all"), icon: "heart", action: function () { win.love(paths, true); } });
        if (kind === "playlist")
            rows.push({ separator: true },
                      { label: qsTr("Rename…"), icon: "pen", action: function () { sheets.askName(qsTr("Rename playlist"), it.name, function (nm) { win.plRename(it.name, nm); }); } },
                      { label: qsTr("Duplicate"), icon: "copy", action: function () { win.plDup(it.name); } },
                      { label: qsTr("Export…"), icon: "save", action: function () { win.plExport(it.name); } },
                      { label: qsTr("Delete…"), icon: "trash", danger: true, confirm: false, action: function () { win.plDelete(it.name); } });
        if (kind === "smart")
            rows.push({ separator: true },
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
            { separator: true },
            { label: qsTr("Add a folder to the library…"), icon: "plus", action: function () { win.addLibraryFolder(); } },
            { label: qsTr("Import playlists…"), icon: "list", action: function () { win.plImport(); } },
            { label: qsTr("New playlist…"), icon: "plus", hint: "Ctrl+N", action: function () { sheets.askName(qsTr("New playlist"), qsTr("New Playlist"), function (nm) { win.plCreate(nm, [], true); }); } },
            { label: qsTr("New smart playlist…"), icon: "filter", hint: "Ctrl+Shift+N", action: function () { sheets.editSmart(null); } }
        ]);
    }
    function moreMenu(gx, gy) {
        win.menuAt(gx, gy, qsTr("Media"), [
            { label: qsTr("Rescan the library"), icon: "refresh", hint: "F5", action: function () { win.refresh(); win.say(qsTr("Looking through your music folders…")); } },
            { label: qsTr("Library folders & players…"), icon: "folder", action: function () { win.go("sources"); } },
            { label: qsTr("Library care"), icon: "heart", action: function () { win.go("care"); } },
            { label: qsTr("Sound & EQ"), icon: "sound", action: function () { win.go("sound"); } },
            { separator: true },
            { label: qsTr("Automatic mixes"), check: win.autoMixes, action: function () { win.setAutoMixes(!win.autoMixes); } },
            { label: qsTr("Mini player"), icon: "window", hint: "Ctrl+M", action: function () { win.setMini(true); } },
            { label: qsTr("Clear listening history…"), icon: "history", action: function () { win.clearHistory(); } },
            { separator: true },
            { label: qsTr("Keyboard shortcuts"), icon: "kb", hint: "?", action: function () { sheets.showKeys(); } }
        ]);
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
            win.run(["folders", "add", j.paths[0]], function (r) {
                if (r && r.ok) { win.say(qsTr("Added %1 to the library").arg(j.paths[0])); win.refresh(); }
                else if (r) win.say(String(r.error || ""));
            });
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
            win.refresh();
            win.say(qsTr("The library no longer lists %1").arg(path), function () { win.run(["folders", "add", path], function () { win.refresh(); }); });
        });
    }
    function showPaths(paths, title) { searchField.text = String(title || ""); win.setQuery(String(title || "")); }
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
                   body: qsTr("Recently Played starts empty. Play counts and ratings stay. The old history is kept in a dated file beside it, not erased."),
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
    property real eqBass: 0
    property real eqHeadroom: 0
    property var eqBands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property var eqPresets: ["Deep Bass", "Bass Max", "Club / Trap", "Balanced", "Vocal Clarity", "Podcast / Speech", "Late Night", "Flat"]
    property var eqLabels: ["31", "50", "80", "125", "250", "500", "2k", "4k", "8k", "16k"]
    property bool eqApplied: false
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
            if (!j) return;
            win.eqEnabled = j.enabled !== false;
            win.eqPreset = j.preset || "Deep Bass";
            if (j.bands && j.bands.length === 10) win.eqBands = j.bands;
            if (j.bass !== undefined) win.eqBass = Number(j.bass);
            if (j.headroom !== undefined) win.eqHeadroom = Number(j.headroom);
            if (j.labels && j.labels.length === 10) win.eqLabels = j.labels;
            if (j.presets && j.presets.length) win.eqPresets = j.presets;
            win.eqApplied = j.applied === true || j.onPlayer === true;
        });
    }
    function writeEq(applyPreset) {
        if (applyPreset) win.eqWantPreset = true;
        if (win.eqBusy) { win.eqDirty = true; return; }
        var ap = win.eqWantPreset;
        win.eqWantPreset = false;
        win.eqDirty = false;
        win.eqBusy = true;
        win.eqApplied = false;
        win.run(["eq-set", JSON.stringify({ enabled: win.eqEnabled, preset: win.eqPreset, bands: win.eqBands,
                                             bass: Math.round(win.eqBass), applyPreset: !!ap })], function (j) {
            win.eqBusy = false;
            if (j) {
                win.eqApplied = j.applied === true;
                if (j.headroom !== undefined) win.eqHeadroom = Number(j.headroom);
                if (j.applyPreset) {
                    if (j.bass !== undefined) win.eqBass = Number(j.bass);
                    if (j.bands && j.bands.length === 10) win.eqBands = j.bands;
                    if (j.preset) win.eqPreset = j.preset;
                }
                win.eeActive = "";
            }
            if (win.eqDirty) win.writeEq(false);
        });
    }
    Timer { id: eqDebounce; interval: 150; onTriggered: win.writeEq(false) }
    function applyPreset(name) { win.eqPreset = name; win.writeEq(true); }
    function setBass(v) { win.eqBass = Math.max(0, Math.min(100, Math.round(v))); eqDebounce.restart(); }
    function setBand(i, db) {
        var nx = win.eqBands.slice();
        nx[i] = Math.max(-12, Math.min(12, Math.round(db * 2) / 2));
        win.eqBands = nx;
        win.eqPreset = "Custom";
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
            if (j && j.ok) { win.eeActive = name; win.say(qsTr("Easy Effects: “%1” loaded").arg(name)); }
            else if (j) win.say(String(j.error || ""));
        });
    }

    // ══ TOAST (one line, optional Undo) ═════════════════════════════════════
    property string note: ""
    property var noteUndo: null
    function say(t, undo) { win.note = String(t || ""); win.noteUndo = undo || null; noteTimer.restart(); }
    Timer { id: noteTimer; interval: 4200; onTriggered: { win.note = ""; win.noteUndo = null; } }

    // ══ MINI PLAYER ═════════════════════════════════════════════════════════
    property bool mini: false
    function setMini(on) {
        win.mini = on;
        if (!on) Bus.mediaOpen = true;
    }
    property MediaMini miniWin: MediaMini { app: win }

    // ══ KEYBOARD ════════════════════════════════════════════════════════════
    function focusSearch() { searchField.inputItem.forceActiveFocus(); searchField.inputItem.selectAll(); }
    function takeKeys() { if (win.curTable) win.curTable.takeFocus(); else keyHost.forceActiveFocus(); }
    function onKey(ev) {
        var k = ev.key, m = ev.modifiers;
        var ctrl = (m & Qt.ControlModifier) !== 0, shift = (m & Qt.ShiftModifier) !== 0, alt = (m & Qt.AltModifier) !== 0;
        if (sheets.open) return false;
        if (k === Qt.Key_MediaTogglePlayPause || k === Qt.Key_MediaPlay || k === Qt.Key_MediaPause) { win.toggle(); return true; }
        if (k === Qt.Key_MediaNext) { win.next(); return true; }
        if (k === Qt.Key_MediaPrevious) { win.prev(); return true; }
        if (k === Qt.Key_MediaStop) { win.ctl(["stop"]); return true; }
        if (ctrl && k === Qt.Key_F) { win.focusSearch(); return true; }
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
        if (ctrl && k === Qt.Key_N) { sheets.askName(qsTr("New playlist"), qsTr("New Playlist"), function (nm) { win.plCreate(nm, [], true); }); return true; }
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
        if (k === Qt.Key_F5) { win.refresh(); return true; }
        if (k === Qt.Key_Slash) { win.focusSearch(); return true; }
        if (k === Qt.Key_F1 || k === Qt.Key_Question) { sheets.showKeys(); return true; }
        if (k === Qt.Key_Escape) {
            if (win.query.length) { searchField.text = ""; win.setQuery(""); return true; }
            if (Object.keys(win.sel).length) { win.sel = ({}); return true; }
            return false;
        }
        return false;
    }

    // ══ OPEN / IPC ══════════════════════════════════════════════════════════
    onOpenChanged: if (open) { if (!win.loaded) win.refresh(); else refreshSoon.restart(); win.pollNow(); win.loadPrefs(); }
    Component.onCompleted: { if (win.open) win.refresh(); }
    property string nowTab: "lyrics"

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
        function engage(): string { win._raiseFull(); win.refresh(); return "media"; }
        function at(key: string): string {
            win.mini = false;
            Bus.mediaOpen = true;
            if (key && key.length) win.go(key === "tone" ? "sound" : key);
            win.refresh();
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
        function search(q: string): string { searchField.text = q; win.setQuery(q); return String(win.page); }
        function answer(id: string): string { ask.pick(id); return ask.shown ? ask.title : "closed"; }
        function loop(): string { win.cycleLoop(); return "ok"; }
        function shuffle(on: string): string { win.setShuffle(on === "1"); return "ok"; }
    }

    // ══ LAYOUT ══════════════════════════════════════════════════════════════
    component Tool: AppGhost {
        id: tool
        property string tip: ""
        property string keys: ""
        compact: true
        HoverHandler { id: toolHov }
        SetTooltip { mx: Theme.mx
            visible: toolHov.hovered && tool.tip.length > 0 && tipDelay.done
            side: "below"
            text: tool.tip
            kbd: tool.keys
            x: Math.min(0, tool.width / 2 - 16)
            y: tool.height + 6
            z: 100
        }
        Timer { id: tipDelay; property bool done: false; interval: 550; running: toolHov.hovered; onTriggered: done = true }
        Connections { target: toolHov; function onHoveredChanged() { if (!toolHov.hovered) tipDelay.done = false; } }
    }
    component RailEntry: Item {
        id: re
        property string icon: ""
        property string label: ""
        property string count: ""
        property bool current: false
        property string dropName: ""          // a playlist that takes dropped songs
        signal tapped()
        signal menu(real gx, real gy)
        Layout.fillWidth: true
        implicitHeight: Theme.gramRowCompact + 4
        AppNav { anchors.fill: parent; icon: re.icon; label: re.label; count: re.count; current: re.current; onTapped: re.tapped() }
        Rectangle {
            anchors.fill: parent
            radius: Theme.r2
            color: "transparent"
            border.width: reDrop.containsDrag ? 2 : 0
            border.color: Theme.swaWeaveGlow
        }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: function (ep) { var g = re.mapToItem(null, ep.position.x, ep.position.y); re.menu(g.x, g.y); } }
        DropArea {
            id: reDrop
            anchors.fill: parent
            enabled: re.dropName.length > 0
            onEntered: function (d) { if (!d.hasUrls) d.accepted = false; }
            onDropped: function (d) {
                var ps = [];
                for (var i = 0; i < d.urls.length; i++) ps.push(win.uriPath(d.urls[i]));
                if (ps.length) { d.accept(Qt.CopyAction); win.plAdd(re.dropName, ps); }
            }
        }
    }

    ColumnLayout {
        id: keyHost
        anchors.fill: parent
        spacing: Theme.s4
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev); }

        // ── toolbar ──
        AppBar {
            id: bar
            Layout.fillWidth: true
            Tool { icon: "chevl"; tip: qsTr("Back"); keys: "Alt+←"; visible: true; opacity: win.backStack.length ? 1 : 0.35; onTapped: win.back() }
            Tool { icon: "chev"; tip: qsTr("Forward"); keys: "Alt+→"; opacity: win.fwdStack.length ? 1 : 0.35; onTapped: win.forward() }
            SetField {
                id: searchField
                Layout.preferredWidth: 280
                placeholder: qsTr("Search songs, albums, artists, playlists")
                FieldMenu { target: searchField.inputItem }
                onEdited: function (t) { win.setQuery(t); }
                onAccepted: {
                    var r = win.page === "search" && searchPage.item ? searchPage.item.firstSongs : [];
                    if (r && r.length) win.playRows(r, 0, "");
                    win.takeKeys();
                }
                Keys.onEscapePressed: { searchField.text = ""; win.setQuery(""); win.takeKeys(); }
            }
            AppDiv { visible: segSongs.visible || segAlbums.visible || segArtists.visible }
            AppSeg {
                id: segSongs
                visible: win.page === "songs" && bar.width > 900
                small: true
                options: [{ value: "title", label: qsTr("Title") }, { value: "artist", label: qsTr("Artist") }, { value: "album", label: qsTr("Album") },
                          { value: "added", label: qsTr("Added") }, { value: "plays", label: qsTr("Plays") }]
                value: win.songsSort
                onSelected: function (v) { win.setSongsSort(v); }
            }
            AppSeg {
                id: segAlbums
                visible: win.page === "albums" && bar.width > 900
                small: true
                options: [{ value: "title", label: qsTr("Title") }, { value: "artist", label: qsTr("Artist") }, { value: "year", label: qsTr("Year") },
                          { value: "added", label: qsTr("Added") }, { value: "plays", label: qsTr("Plays") }]
                value: win.albumsSort
                onSelected: function (v) { win.albumsSort = v; SettingsStore.setValue("app_media_albums_sort", v); }
            }
            AppSeg {
                id: segArtists
                visible: win.page === "artists" && bar.width > 900
                small: true
                options: [{ value: "name", label: qsTr("Name") }, { value: "count", label: qsTr("Songs") },
                          { value: "plays", label: qsTr("Plays") }, { value: "added", label: qsTr("Added") }]
                value: win.artistsSort
                onSelected: function (v) { win.artistsSort = v; SettingsStore.setValue("app_media_artists_sort", v); }
            }
            trailing: [
                Tool { icon: "swap"; mark: qsTr("Shuffle all"); tip: qsTr("Shuffle the whole library"); visible: win.tracks.length > 0
                       onTapped: win.playPaths(win.tracks.map(function (t) { return t.path; }), 0, true, qsTr("Library")) },
                AppDiv { },
                Tool { id: addBtn; icon: "plus"; tip: qsTr("Add music, a stream, a playlist"); onTapped: { var g = addBtn.mapToItem(null, 0, addBtn.height); win.addMenu(g.x, g.y); } },
                Tool { id: sleepBtn; icon: "sleep"; on: win.sleepMode !== ""; mark: win.sleepMode === "" ? "" : ML.fmtTime(win.sleepLeft)
                       tip: qsTr("Sleep timer"); onTapped: { var g = sleepBtn.mapToItem(null, 0, sleepBtn.height); win.sleepMenu(g.x, g.y); } },
                Tool { icon: "window"; tip: qsTr("Mini player"); keys: "Ctrl+M"; onTapped: win.setMini(true) },
                Tool { id: moreBtn; icon: "more"; tip: qsTr("More"); onTapped: { var g = moreBtn.mapToItem(null, 0, moreBtn.height); win.moreMenu(g.x, g.y); } }
            ]
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            AppRail {
                id: rail
                Layout.fillHeight: true
                RailEntry { icon: "home"; label: qsTr("Home"); current: win.page === "home"; onTapped: win.go("home") }
                RailEntry { icon: "music"; label: qsTr("Now Playing"); current: win.page === "now"; onTapped: win.go("now") }
                RailEntry { icon: "list"; label: qsTr("Up Next"); count: win.upNext.length ? String(win.upNext.length) : ""; current: win.page === "queue"; onTapped: win.go("queue") }
                AppNav { cap: qsTr("Library") }
                RailEntry { icon: "note"; label: qsTr("Songs"); count: String(win.lib.trackCount || 0); current: win.page === "songs"; onTapped: win.go("songs") }
                RailEntry { icon: "disk"; label: qsTr("Albums"); count: String(win.lib.albumCount || 0); current: win.page === "albums" || (win.page === "detail" && win.detail.kind === "album"); onTapped: win.go("albums") }
                RailEntry { icon: "user"; label: qsTr("Artists"); count: String(win.lib.artistCount || 0); current: win.page === "artists" || (win.page === "detail" && win.detail.kind === "artist"); onTapped: win.go("artists") }
                RailEntry { icon: "layers"; label: qsTr("Genres"); count: String(win.lib.genreCount || 0); current: win.page === "genres" || (win.page === "detail" && win.detail.kind === "genre"); onTapped: win.go("genres") }
                RailEntry { icon: "plus"; label: qsTr("Recently added"); current: win.page === "recent"; onTapped: win.go("recent") }
                RailEntry { icon: "history"; label: qsTr("Recently played"); count: win.historyRows.length ? String(win.historyRows.length) : ""; current: win.page === "history"; onTapped: win.go("history") }
                RailEntry { icon: "heart"; label: qsTr("Loved"); count: win.lovedRows.length ? String(win.lovedRows.length) : ""; current: win.page === "loved"; onTapped: win.go("loved") }
                RailEntry { visible: win.keptRows.length > 0; icon: "record"; label: qsTr("Kept from Tape"); count: String(win.keptRows.length); current: win.page === "kept"; onTapped: win.go("kept") }
                AppNav { cap: qsTr("Playlists") }
                RailEntry { icon: "grid"; label: qsTr("All playlists"); count: String(win.allPlaylists.length + (win.lib.autoMixesList || []).length); current: win.page === "playlists"; onTapped: win.go("playlists") }
                Repeater {
                    model: win.allPlaylists
                    delegate: RailEntry {
                        required property var modelData
                        readonly property bool smart: modelData.rules !== undefined
                        icon: smart ? "filter" : "list"
                        label: modelData.name
                        count: String(modelData.count)
                        dropName: smart ? "" : modelData.name
                        current: win.page === "detail" && win.detail.kind === (smart ? "smart" : "playlist") && win.detail.key === modelData.name
                        onTapped: win.openDetail(smart ? "smart" : "playlist", modelData.name)
                        onMenu: function (gx, gy) { win.collectionMenu(smart ? "smart" : "playlist", modelData, gx, gy); }
                    }
                }
                RailEntry { icon: "plus"; label: qsTr("New playlist…"); onTapped: sheets.askName(qsTr("New playlist"), qsTr("New Playlist"), function (nm) { win.plCreate(nm, [], true); }) }
                AppNav { cap: qsTr("More") }
                RailEntry { icon: "broadcast"; label: qsTr("Radio"); count: (win.lib.radio || []).length ? String(win.lib.radio.length) : ""; current: win.page === "radio"; onTapped: win.go("radio") }
                RailEntry { icon: "sound"; label: qsTr("Sound & EQ"); current: win.page === "sound"; onTapped: win.go("sound") }
                RailEntry { icon: "folder"; label: qsTr("Folders & players"); current: win.page === "sources"; onTapped: win.go("sources") }
                RailEntry { icon: "check-circle"; label: qsTr("Library care"); current: win.page === "care"; onTapped: win.go("care") }
                Item { Layout.preferredHeight: Theme.s6 }
            }

            // ── stage ──
            Item {
                id: stage
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: Theme.s6
                TapHandler { acceptedButtons: Qt.BackButton; onTapped: win.back() }
                TapHandler { acceptedButtons: Qt.ForwardButton; onTapped: win.forward() }

                PageLoader { anchors.fill: parent; active: !!win.visited.home; visible: win.shown && win.page === "home"; sourceComponent: MediaHome { app: win; mode: "home" } }
                PageLoader { id: searchPage; anchors.fill: parent; active: win.page === "search"; visible: active && win.shown; sourceComponent: MediaHome { app: win; mode: "search" } }
                PageLoader { anchors.fill: parent; active: ["songs", "recent", "loved", "history", "kept", "queue", "detail"].indexOf(win.page) >= 0; visible: active && win.shown
                         sourceComponent: MediaDetail { app: win } }
                PageLoader { anchors.fill: parent; active: ["albums", "artists", "genres", "playlists"].indexOf(win.page) >= 0; visible: active && win.shown
                         sourceComponent: MediaShelf { app: win } }
                PageLoader { anchors.fill: parent; active: !!win.visited.now; visible: win.page === "now"; sourceComponent: MediaNow { app: win } }
                PageLoader { anchors.fill: parent; active: win.page === "sound"; visible: active; sourceComponent: MediaTone { app: win } }
                PageLoader { anchors.fill: parent; active: ["radio", "sources", "care"].indexOf(win.page) >= 0; visible: active; sourceComponent: MediaSources { app: win } }

                // first open: say it is looking, never a blank stage
                Column {
                    visible: !win.shown
                    anchors.centerIn: parent
                    spacing: Theme.s4
                    MediaGlyph { anchors.horizontalCenter: parent.horizontalCenter; name: "note"; size: 36; color: Theme.soften(Theme.swaIcePrime, 0.7) }
                    Text { text: qsTr("Reading your music library…"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tHead; renderType: Theme.textCrisp }
                }
            }
        }

        MediaDeck { Layout.fillWidth: true; app: win }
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

    // toast
    Rectangle { property color swaInk: Theme.swaFill(Theme.swaElevated, 0.96); SwaPool {}
        id: toast
        visible: opacity > 0
        opacity: win.note.length ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 112
        z: 80
        width: toastRow.implicitWidth + 2 * Theme.s6
        height: 40
        radius: 20
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaElevated, 0.96)
        border.width: 1
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, Theme.aFocus)
        Row {
            id: toastRow
            anchors.centerIn: parent
            spacing: Theme.s5
            Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: win.note; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
            Text {
                visible: win.noteUndo !== null
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Undo")
                color: Theme.swaTealInk
                font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                renderType: Theme.textCrisp
                TapHandler { onTapped: { var u = win.noteUndo; win.note = ""; win.noteUndo = null; if (u) u(); } }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }
        }
    }

    MediaSheets { id: sheets; anchors.fill: parent; z: 85; app: win; onClosed: win.takeKeys() }
    AskSheet { id: ask; anchors.fill: parent; z: 90 }
}
