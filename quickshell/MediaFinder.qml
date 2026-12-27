// MediaFinder.qml: Media's search (T-0258). A few ms per frame over songs, albums, artists, playlists and genres; a new letter drops
// the search before it. What was found stays on show until the new answer is there. `hits` are exact; `near` are close to what was
// typed (a letter wrong, missing, too many or swapped) and are only looked for where there are few exact ones.
import QtQuick
import "MediaLib.js" as ML

QtObject {
    id: finder
    property var app
    readonly property string q: finder.app ? finder.app.query : ""
    readonly property bool on: finder.q.trim().length > 0
    property bool busy: false
    property bool nearDone: true
    readonly property var nothing: ({ songs: [], albums: [], artists: [], lists: [] })
    property var hits: finder.nothing
    property var near: finder.nothing
    signal found()                              // the whole answer to what is typed now is there

    readonly property var songs: finder.app ? finder.app.tracks : []
    readonly property var albums: finder.app && finder.app.lib.albums || []
    readonly property var artists: finder.app && finder.app.lib.artists || []
    readonly property var lists: {
        if (!finder.on) return [];
        var out = [], i, all = finder.app.allPlaylists, mx = finder.app.lib.autoMixesList || [], g = finder.app.lib.genres || [];
        for (i = 0; i < all.length; i++) out.push(Object.assign({ _kind: all[i].rules !== undefined ? "smart" : "playlist" }, all[i]));
        for (i = 0; i < mx.length; i++) out.push(Object.assign({ _kind: "mix" }, mx[i]));
        for (i = 0; i < g.length; i++) out.push(Object.assign({ _kind: "genre" }, g[i]));
        return out;
    }
    readonly property var idx: ({ songs: [], albums: [], artists: [], lists: [] })      // the folded words, kept from search to search
    property var run: null
    property var rest: null
    property int warmAt: -1

    onQChanged: finder.look()
    onSongsChanged: { finder.look(); finder.quiet.restart(); }
    onAlbumsChanged: finder.look()
    onArtistsChanged: finder.look()
    onListsChanged: finder.look()

    function look() {
        if (!finder.on) { finder.run = null; finder.rest = null; finder.busy = false; finder.nearDone = true; finder.hits = finder.nothing; finder.near = finder.nothing; return; }
        finder.warmAt = -1;
        finder.run = ML.begin([{ rows: finder.songs, idx: finder.idx.songs, most: 300, few: 5 }, { rows: finder.albums, idx: finder.idx.albums, most: 24, few: 1 },
                               { rows: finder.artists, idx: finder.idx.artists, most: 24, few: 1 }, { rows: finder.lists, idx: finder.idx.lists, most: 24, few: 1 }], finder.q);
        finder.busy = true; finder.nearDone = false; finder.rest = null;
        Qt.callLater(finder.turn);              // most answers are there within the first turns: not a frame is waited
    }
    function turn() {
        if (!finder.run) return;
        if (finder.rest) {                      // the second half of an answer: what stands beside the songs
            finder.hits = finder.rest.hits; finder.near = finder.rest.near; finder.rest = null;
        } else {
            if (!ML.step(finder.run, 8)) return;
            // the songs in this frame, all else in the next: both at once are more than one frame can take
            var h = finder._take("hits"), n = finder.run.done ? finder._take("near") : finder.nothing;
            finder.hits = Object.assign({}, finder.hits, { songs: h.songs });
            finder.near = Object.assign({}, finder.near, { songs: n.songs });
            finder.rest = { hits: h, near: n };
            return;
        }
        if (!finder.run.done) return;
        finder.nearDone = true; finder.busy = false; finder.run = null;
        finder.found();
    }
    // The words of a new listing are made ready once the window has been quiet for a moment, before the first letter.
    property Timer quiet: Timer { interval: 1500; onTriggered: if (!finder.app.away) finder.soon() }
    // The hand goes to the search field: the songs' words are made ready meanwhile. Nothing is done if nobody searches.
    function soon() { if (!finder.busy && finder.idx.songs.length < finder.songs.length && finder.warmAt < 0) finder.warmAt = finder.idx.songs.length; }
    function _take(what) { var p = finder.run.parts; return { songs: p[0][what], albums: p[1][what], artists: p[2][what], lists: p[3][what] }; }

    property Timer tick: Timer {
        interval: 8; repeat: true
        running: finder.busy || finder.warmAt >= 0
        onTriggered: {
            if (!finder.run || !finder.busy) { finder.warmAt = ML.foldSome(finder.idx.songs, finder.songs, finder.warmAt, 6); return; }
            finder.turn();
        }
    }
}
