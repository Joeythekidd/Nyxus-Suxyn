pragma ComponentBehavior: Bound
// MediaDetail — Up Next, and the page of one COLLECTION (app/media 2026-11-30; look of T-0258):
// an album (disc / track order, compilations show each song's artist), an
// artist (their albums, then their songs, the most played first), a genre (its
// artists, then its songs; beside both, where to go from here), a playlist (drag the grip to reorder, Delete removes), a smart
// playlist (its rules), an auto mix. Pages that are simply songs: MediaSongs.
import Quickshell
import QtQuick
import QtQuick.Layouts
import "MediaLib.js" as ML

Item {
    id: det
    property var app
    readonly property var a: det.app
    readonly property string pg: det.a.page
    readonly property string kind: det.pg === "detail" ? (det.a.detail.kind || "") : det.pg
    readonly property string key: det.a.detail.key || ""

    // the collection this page is about (null for library lists)
    readonly property var coll: {
        if (det.pg !== "detail") return null;
        if (det.kind === "album") return det.a.findAlbum(det.key);
        if (det.kind === "artist") return det.a.findNamed(det.a.lib.artists, det.key);
        if (det.kind === "genre") return det.a.findNamed(det.a.lib.genres, det.key);
        if (det.kind === "playlist") return det.a.findNamed(det.a.lib.playlists, det.key);
        if (det.kind === "smart") return det.a.findNamed(det.a.lib.smart, det.key);
        if (det.kind === "mix") return det.a.findNamed(det.a.lib.autoMixesList, det.key);
        return null;
    }
    readonly property bool compilation: det.kind === "album" && det.coll !== null && (function () {
        var r = det.baseRows, first = r.length ? r[0].artist : "";
        for (var i = 1; i < r.length; i++) if (r[i].artist !== first) return true;
        return false;
    })()

    // local sort per page (library lists and collections other than playlists)
    property string sortKey: ""
    property bool sortDesc: false
    // Arriving on a list page puts the keyboard on the song table (↑↓ Enter Delete).
    function focusTable() { Qt.callLater(function () { if (det.visible && table && !det.a.searching()) table.takeFocus(); }); }
    onKindChanged: { det.sortKey = ""; det.sortDesc = false; det.focusTable(); }
    onKeyChanged: { det.sortKey = ""; det.sortDesc = false; det.focusTable(); }
    Component.onCompleted: det.focusTable()
    function requestSort(k) {
        if (det.sortKey === k) det.sortDesc = !det.sortDesc;
        else { det.sortKey = k; det.sortDesc = det.a.sortStartsDown(k) || k === "year"; }
    }

    readonly property var baseRows: {
        switch (det.kind) {
        case "queue": return det.a.qrows;
        }
        if (!det.coll) return [];
        var rows = det.a.rowsOf(det.coll.paths || []);
        if (det.kind === "artist") {
            rows = rows.slice().sort(function (x, y) {           // what you play most first, then the newest albums
                return (y.plays || 0) - (x.plays || 0) || (y.year || 0) - (x.year || 0) || ML.fold(x.album).localeCompare(ML.fold(y.album)) || ML.cmp(x, y, "track");
            });
        }
        return rows;
    }
    readonly property var rows: (det.sortKey.length && det.kind !== "playlist" && det.kind !== "queue")
                                ? det.a.sortedRows(det.baseRows, det.sortKey, det.sortDesc) : det.baseRows
    readonly property real totalSec: {
        var s = 0;
        for (var i = 0; i < det.rows.length; i++) s += det.rows[i].duration || 0;
        return s;
    }
    readonly property var paths: det.rows.map(function (t) { return t.path; })

    readonly property var cols: {
        switch (det.kind) {
        case "queue": return ["grip", "num", "art", "title", "artist", "album", "loved", "time"];
        case "album": return det.compilation ? ["num", "title", "artist", "plays", "rating", "loved", "time"]
                                             : ["num", "title", "plays", "rating", "loved", "time"];
        case "artist": return ["num", "art", "title", "album", "year", "plays", "loved", "time"];
        case "genre": return ["num", "art", "title", "artist", "album", "year", "loved", "time"];
        case "playlist": return ["grip", "num", "art", "title", "artist", "album", "loved", "time"];
        default: return ["num", "art", "title", "artist", "album", "plays", "loved", "time"];
        }
    }
    readonly property string kicker: ({ album: qsTr("ALBUM"), artist: qsTr("ARTIST"), genre: qsTr("GENRE"), playlist: qsTr("PLAYLIST"),
                                        smart: qsTr("SMART PLAYLIST"), mix: qsTr("AUTO MIX") })[det.kind] || ""
    readonly property string title: {
        switch (det.kind) {
        case "queue": return qsTr("Up Next");
        }
        if (!det.coll) return det.key;
        return ML.shownName(det.coll, det.kind);
    }
    readonly property string meta: {
        var n = det.rows.length;
        var base = (n === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(n)) + (det.totalSec > 0 && det.a.timed(det.rows) ? "  ·  " + ML.fmtLong(det.totalSec) : "");
        if (det.kind === "queue") {
            return det.a.viaIpc ? ""          // the head of the page says how many are coming, and for how long
                                : (det.a.hasSession ? qsTr("Your last session — press Play to pick up where you left off") : det.a.elsewhere.length ? det.a.elsewhereTitle : qsTr("Nothing queued"));
        }
        if (!det.coll) return base;
        if (det.kind === "album") return [det.coll.artist || qsTr("Unknown artist"), det.coll.year || "", det.coll.genre || "", base].filter(function (x) { return x !== "" && x !== 0; }).join("  ·  ");
        if (det.kind === "artist") return [det.coll.genre, !det.coll.albumCount ? "" : det.coll.albumCount === 1 ? qsTr("1 album") : qsTr("%1 albums").arg(det.coll.albumCount), base, det.coll.plays ? ML.many(det.coll.plays, qsTr("1 play"), qsTr("%1 plays")) : ""].filter(function (x) { return !!x; }).join("  ·  ");
        if (det.kind === "genre") return (det.coll.artistCount === 1 ? qsTr("1 artist") : qsTr("%1 artists").arg(det.coll.artistCount)) + "  ·  " + base;
        return base;
    }
    readonly property string blurb: {
        if (det.kind === "playlist") return qsTr("Drag the grip to reorder · Delete removes a song from this playlist · drop songs here to add them");
        if (det.kind === "smart" && det.coll) {
            var r = (det.coll.rules || []).map(ML.ruleText);
            return (r.length ? (det.coll.match === "any" ? qsTr("Any of: ") : qsTr("All of: ")) + r.join(" · ") : qsTr("Every song"))
                 + (det.coll.limit ? qsTr("  ·  at most %1").arg(det.coll.limit) : "");
        }
        if (det.kind === "mix") return (det.coll && det.coll.line ? det.coll.line + "  ·  " : "") + qsTr("New every morning. Save it to keep this one.");
        if (det.kind === "queue") return qsTr("Drag the grip to reorder · Delete removes from Up Next (never from your disk) · drop music here to add it");
        return "";
    }
    readonly property var artArt: {
        if (det.coll) return ML.arts(det.coll.art)[0] || "";
        for (var i = 0; i < Math.min(det.rows.length, 30); i++) if (det.rows[i].art) return det.rows[i].art;
        return "";
    }
    // ── beside the songs: where to go from here, out of the library itself ──
    // album: the artist's other albums, then albums of the same genre · playlist, mix: the artists in it · artist: songs of others with this name in the title, artists of the same genre · genre: its newest songs
    readonly property var aside: {
        var out = [], all, me, i, c = det.coll;
        function put(head, kind, rows) { for (var n = 0; n < rows.length; n++) out.push({ head: head, kind: kind, it: rows[n] }); }
        if (!c) return out;
        if (det.kind === "album" && c.artist) {
            me = det.a.albumKey(c);
            put(qsTr("More by %1").arg(c.artist), "album", (det.a.lib.albums || []).filter(function (x) { return x.artist === c.artist && det.a.albumKey(x) !== me; })
                                                               .sort(function (x, y) { return (y.year || 0) - (x.year || 0); }));
            if (c.genre) {
                all = (det.a.lib.albums || []).filter(function (x) { return x.genre === c.genre && x.artist !== c.artist; });
                all.sort(function (x, y) { return (y.plays || 0) - (x.plays || 0) || Math.abs((x.year || 0) - (c.year || 0)) - Math.abs((y.year || 0) - (c.year || 0)); });
                put(qsTr("More %1").arg(c.genre), "album", all.slice(0, 12));
            }
        } else if (det.kind === "playlist" || det.kind === "smart" || det.kind === "mix") {
            var many = {}, r = det.baseRows;
            for (i = 0; i < r.length; i++) { me = r[i].albumArtist || r[i].artist || ""; if (me) many[me] = (many[me] || 0) + 1; }
            all = (det.a.lib.artists || []).filter(function (x) { return many[x.name] > 0; }).map(function (x) { return Object.assign({}, x, { count: many[x.name] }); });
            all.sort(function (x, y) { return y.count - x.count || (x.name < y.name ? -1 : 1); });
            if (all.length > 1) put(qsTr("Artists in it"), "artist", all.slice(0, 40));
        } else if (det.kind === "artist") {
            put(qsTr("In other songs"), "song", det.named);
            if (c.genre) {
                all = (det.a.lib.artists || []).filter(function (x) { return x.genre === c.genre && x.name !== c.name; });
                all.sort(function (x, y) { return (y.plays || 0) - (x.plays || 0) || (y.count || 0) - (x.count || 0); });
                put(qsTr("More %1").arg(c.genre), "artist", all.slice(0, 12));
            }
        } else if (det.kind === "genre") {
            put(qsTr("Newest in %1").arg(c.name), "song", det.baseRows.slice().sort(function (x, y) { return (y.added || 0) - (x.added || 0); }).slice(0, 12));
        }
        return out;
    }
    // Songs by others whose title holds this artist's name ("... feat. X", "X remix"): looked for in slices, like a search.
    property var named: []
    property var _run: null
    readonly property string _who: det.kind === "artist" && det.coll ? String(det.coll.name) : ""
    on_WhoChanged: det._lookNamed()
    function _lookNamed() {
        det.named = []; det._run = null;
        if (ML.plain(det._who).length < 3) return;            // "U2" or "M" would find half the library
        det._run = ML.begin([{ rows: det.a.tracks, idx: det.a.finder.idx.songs, most: 100, few: 0 }], det._who);
    }
    Timer {
        interval: 16; repeat: true; running: det._run !== null
        onTriggered: {
            if (!ML.step(det._run, 5)) return;
            var who = " " + ML.plain(det._who) + " ", hits = det._run.parts[0].hits;
            det._run = null;
            det.named = hits.filter(function (t) { return t.artist !== det._who && t.albumArtist !== det._who && (" " + ML.plain(t.title) + " ").indexOf(who) >= 0; }).slice(0, 12);
        }
    }
    readonly property bool isCollection: det.pg === "detail"
    readonly property bool collage: det.coll !== null && typeof det.coll.art !== "string" && ML.arts(det.coll.art).length >= 4
    readonly property bool low: det.height < 520            // a low window: the head and the shelf give way, the songs keep their rows
    readonly property int heroArt: det.isCollection ? Math.round(Math.max(det.low ? 104 : 132, Math.min(232, det.height * 0.26)) * det.a.ui) : 0
    readonly property int shelf: det.low ? 58 : 112

    readonly property bool begin: det.kind === "queue" && !det.rows.length && !det.a.hasSession && det.a.tracks.length > 0
    Loader {
        x: -26; width: parent.width + 50; height: parent.height + 16       // from edge to edge, as the other walls
        active: det.begin; visible: active
        sourceComponent: MediaBegin { app: det.a; title: det.a.elsewhere.length ? det.a.elsewhereTitle : qsTr("Up Next is empty"); body: det.a.elsewhere.length ? det.a.elsewhereBody : qsTr("Play an album or playlist, or use Play next / Add to Up Next from any song's menu.") }
    }
    ColumnLayout {
        anchors.fill: parent
        visible: !det.begin
        spacing: Theme.s4

        // ── header ──
        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: Theme.s4
            spacing: Theme.s8 + Theme.s2
            MediaCover {
                visible: det.isCollection
                Layout.preferredWidth: det.heroArt
                Layout.preferredHeight: det.heroArt
                art: det.artArt
                four: det.collage ? ML.arts(det.coll.art) : []
                title: det.title
                artist: det.coll ? String(det.coll.artist || "") : ""
                round: det.kind === "artist"
                hold: true
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                Text {
                    visible: det.kicker.length > 0
                    textFormat: Text.PlainText
                    text: det.kicker
                    color: Theme.swaT2; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold
                    renderType: Theme.textCrisp
                }
                Text {
                    visible: det.isCollection
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: det.title
                    color: Theme.swaW
                    font.family: Theme.fUiTitle; font.weight: Font.Light; font.letterSpacing: -1
                    font.pixelSize: Math.round(Math.max(34, det.heroArt * (det.title.length > 26 ? 0.21 : 0.27)))
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                    Accessible.role: Accessible.Heading
                }
                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    visible: text.length > 0
                    text: det.meta
                    color: metaHov.hovered && det.kind === "album" ? Theme.swaW : Theme.swaT1
                    font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody + 1
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                    HoverHandler { id: metaHov; cursorShape: det.kind === "album" ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    TapHandler { enabled: det.kind === "album" && det.coll !== null && !!det.coll.artist; onTapped: det.a.openArtist(det.coll.artist) }
                }
                Text {
                    visible: det.blurb.length > 0
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: det.blurb
                    color: Theme.swaT2; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
                RowLayout {
                    id: acts
                    Layout.fillWidth: true
                    readonly property bool some: det.rows.length > 0
                    readonly property bool queue: det.kind === "queue"
                    Layout.topMargin: Theme.s4
                    spacing: Theme.s3
                    MediaKey {
                        Layout.alignment: Qt.AlignTop
                        visible: acts.queue ? det.a.viaIpc || det.a.hasSession : acts.some
                        solid: true; box: 46; gsize: 18
                        glyph: acts.queue && det.a.isPlaying ? "pause" : "play"
                        tip: !acts.queue ? qsTr("Play") : det.a.isPlaying ? qsTr("Pause") : det.a.hasSession ? qsTr("Resume") : qsTr("Play")
                        onTapped: { if (acts.queue) det.a.toggle(); else det.a.playRows(det.rows, 0, det.title); }
                    }
                    // a narrow window: a second line, never a page wider than the window
                    Flow {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.topMargin: 5
                        Layout.leftMargin: Theme.s2
                        spacing: Theme.s3
                        MediaKey { visible: !acts.queue && det.rows.length > 1; glyph: "shuffle"; word: qsTr("Shuffle"); onTapped: det.a.playPaths(det.paths, 0, true, det.title) }
                        MediaKey { visible: !acts.queue && acts.some && det.a.viaIpc; glyph: "next"; word: qsTr("Play next"); onTapped: det.a.playNext(det.paths) }
                        MediaKey { visible: !acts.queue && acts.some && det.a.viaIpc; icon: "list"; word: qsTr("Add to Up Next"); onTapped: det.a.addToQueue(det.paths) }
                        MediaKey {
                            readonly property bool all: det.rows.every(function (t) { return det.a.lovedOf(t); })
                            visible: (det.kind === "album" || det.kind === "artist") && acts.some
                            glyph: all ? "heart-fill" : "heart"; word: all ? qsTr("Liked") : qsTr("Like all")
                            onTapped: det.a.love(det.paths, !all)
                        }
                        MediaKey {
                            visible: (acts.queue || det.kind === "smart" || det.kind === "mix") && acts.some
                            icon: "save"; word: qsTr("Save as playlist")
                            onTapped: {
                                if (acts.queue) det.a.saveQueueAsPlaylist();
                                else det.a.sheetsRef().askName(qsTr("Save as a playlist"), det.title, function (nm) { det.a.plCreate(nm, det.paths.filter(function (p) { return p.indexOf("://") < 0; }), true); });
                            }
                        }
                        MediaKey { visible: acts.queue && det.a.viaIpc && det.a.upNext.length > 0; icon: "x"; word: qsTr("Clear"); onTapped: det.a.queueClear() }
                        MediaKey { visible: det.kind === "smart" && det.coll !== null; icon: "filter"; word: qsTr("Edit rules"); onTapped: det.a.sheetsRef().editSmart(det.coll) }
                        MediaKey {
                            visible: det.kind === "playlist" && det.coll !== null
                            icon: "pen"; word: qsTr("Rename")
                            onTapped: det.a.sheetsRef().askName(qsTr("Rename playlist"), det.key, function (nm) { det.a.plRename(det.key, nm); })
                        }
                        MediaKey {
                            id: moreBtn
                            visible: det.coll !== null
                            glyph: "more"; tip: qsTr("More")
                            onTapped: { var g = moreBtn.mapToItem(null, 0, moreBtn.height); det.a.collectionMenu(det.kind, det.coll, g.x, g.y); }
                        }
                    }
                }
            }
        }

        // artist: their albums · genre: its artists, the most played first
        MediaGrid {
            visible: det.kind === "artist" && det.coll !== null
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? det.shelf + 62 : 0
            app: det.a; kind: "album"; tile: det.shelf; singleRow: true
            items: det.kind === "artist" && det.coll ? (det.a.lib.albums || []).filter(function (x) {
                for (var i = 0; i < x.paths.length; i++) { var t = det.a.byPath[x.paths[i]]; if (t && t.artist === det.coll.name) return true; }
                return false;
            }).sort(function (x, y) { return (y.year || 0) - (x.year || 0); }) : []
        }
        MediaGrid {
            visible: det.kind === "genre" && items.length > 0
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? det.shelf + 62 : 0
            app: det.a; kind: "artist"; tile: det.shelf; singleRow: true
            items: {
                if (det.kind !== "genre" || !det.coll) return [];
                var on = ({}), names = det.coll.artists || [];
                for (var i = 0; i < names.length; i++) on[names[i]] = true;
                return (det.a.lib.artists || []).filter(function (x) { return on[x.name] === true; })
                       .sort(function (x, y) { return (y.plays || 0) - (x.plays || 0) || (y.count || 0) - (x.count || 0); });
            }
        }

        RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Theme.s6
        MediaTracks {
            id: table
            Layout.fillWidth: true
            Layout.fillHeight: true
            app: det.a
            rows: det.rows
            cols: det.cols
            mode: ["album", "playlist", "queue"].indexOf(det.kind) >= 0 ? det.kind : "library"
            listName: det.kind === "playlist" ? det.key : ""
            sortable: det.kind !== "playlist" && det.kind !== "queue"
            sortKey: det.sortKey.length ? det.sortKey : (det.kind === "album" ? "track" : "")
            sortDesc: det.sortDesc
            onSortRequested: function (k) { det.requestSort(k); }
            emptyTitle: det.kind === "queue" ? (det.a.elsewhere.length ? det.a.elsewhereTitle : qsTr("Up Next is empty")) : det.kind === "playlist" ? qsTr("This playlist is empty")
                      : det.kind === "smart" ? qsTr("No song matches these rules yet")
                      : !det.a.tracks.length ? qsTr("Your library is empty") : qsTr("No songs here")
            emptyBody: det.kind === "queue" ? (det.a.elsewhere.length ? det.a.elsewhereBody : qsTr("Play an album or playlist, or use Play next / Add to Up Next from any song's menu."))
                     : det.kind === "playlist" ? qsTr("Drag songs onto this playlist in the rail, or use Add to playlist from any song's menu.")
                     : det.kind === "smart" ? qsTr("The playlist fills itself as soon as songs match.")
                     : !det.a.tracks.length ? qsTr("Media lists the music in your music folder and any folder you add. Drop music files on this window to play them now.") : ""
            emptyAction: det.kind === "queue" && det.a.tracks.length ? qsTr("Shuffle the library") : (det.kind === "smart" ? qsTr("Edit rules")
                       : (!det.a.tracks.length && det.kind !== "playlist" && det.kind !== "queue" ? qsTr("Add a music folder…") : ""))
            onEmptyActivated: {
                if (!det.a.tracks.length && det.kind !== "queue" && det.kind !== "smart") det.a.addLibraryFolder();
                else if (det.kind === "queue") det.a.playPaths(det.a.tracks.map(function (t) { return t.path; }), 0, true, "");
                else if (det.kind === "smart") det.a.sheetsRef().editSmart(det.coll);
            }
            // queue + playlist pages take dropped music themselves
            DropArea {
                anchors.fill: parent
                enabled: (det.kind === "playlist" || det.kind === "queue") && !det.a.ownDrag
                onEntered: function (d) { if (!d.hasUrls) d.accepted = false; }
                onDropped: function (d) {
                    var ps = [];
                    for (var i = 0; i < d.urls.length; i++) ps.push(det.a.uriPath(d.urls[i]));
                    if (!ps.length) return;
                    d.accept(Qt.CopyAction);
                    if (det.kind === "playlist") det.a.plAdd(det.key, ps);
                    else det.a.addPaths(ps, false);
                }
            }
        }
        ColumnLayout {
            visible: det.aside.length > 0 && det.width > 760
            Layout.preferredWidth: 250
            Layout.maximumWidth: 250
            Layout.fillHeight: true
            spacing: Theme.s3
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: det.aside
                delegate: Item {
                    id: mb
                    required property var modelData
                    required property int index
                    readonly property var it: mb.modelData.it
                    readonly property string kind: mb.modelData.kind
                    readonly property bool first: mb.index === 0 || det.aside[mb.index - 1].head !== mb.modelData.head
                    readonly property string name: String((mb.kind === "artist" ? mb.it.name : mb.it.title) || "")
                    readonly property string sub: mb.kind === "song" ? String(mb.it.artist || "")
                                                : (mb.kind === "album" && mb.it.year ? mb.it.year + "  ·  " : "") + (mb.it.count === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(mb.it.count))
                    function use() { if (mb.kind === "song") det.a.playPaths([mb.it.path], 0, false, det.title); else det.a.openCollection(mb.kind, mb.it); }
                    width: ListView.view.width
                    height: body.y + 64
                    AppCap { visible: mb.first; y: mb.index ? Theme.s5 : 0; width: parent.width; ruled: true; label: mb.modelData.head }
                    Item {
                        id: body
                        y: mb.first ? (mb.index ? Theme.s5 : 0) + 28 : 0
                        width: parent.width; height: 64
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: mb.name + ", " + mb.sub
                        Accessible.onPressAction: mb.use()
                        Keys.onReturnPressed: mb.use()
                        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: mbHov.hovered; pressed: mbTap.pressed }
                        FocusRing { anchors.fill: parent; radius: Theme.r2; active: body.activeFocus }
                        MediaCover {
                            id: mbArt
                            x: Theme.s2; anchors.verticalCenter: parent.verticalCenter
                            width: 52; height: 52
                            art: ML.arts(mb.it.art)[0] || ""
                            title: mb.name; artist: mb.sub
                            round: mb.kind === "artist"
                            words: false
                            lift: 0.5
                        }
                        Column {
                            anchors.left: mbArt.right; anchors.leftMargin: Theme.s4
                            anchors.right: parent.right; anchors.rightMargin: Theme.s2
                            anchors.verticalCenter: parent.verticalCenter
                            Text { width: parent.width; textFormat: Text.PlainText; text: mb.name; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; elide: Text.ElideRight; renderType: Theme.textCrisp }
                            Text { width: parent.width; textFormat: Text.PlainText; text: mb.sub; color: Theme.swaTextSoft; font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; elide: Text.ElideRight; renderType: Theme.textCrisp }
                        }
                        HoverHandler { id: mbHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { id: mbTap; onTapped: mb.use(); onDoubleTapped: if (mb.kind !== "song") det.a.playCollection(mb.kind, mb.it, false) }
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            onTapped: function (ep) {
                                var g = body.mapToItem(null, ep.position.x, ep.position.y);
                                if (mb.kind === "song") det.a.trackMenu([mb.it.path], {}, g.x, g.y); else det.a.collectionMenu(mb.kind, mb.it, g.x, g.y);
                            }
                        }
                    }
                }
            }
            Text {
                visible: det.kind === "album"
                text: qsTr("Go to artist")
                color: goArtHov.hovered ? Theme.swaTextValue : Theme.swaTealInk; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
                HoverHandler { id: goArtHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: det.a.openArtist(det.coll.artist) }
            }
        }
        }
    }
}
