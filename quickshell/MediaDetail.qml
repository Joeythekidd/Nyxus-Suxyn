pragma ComponentBehavior: Bound
// MediaDetail — every page that is a LIST OF SONGS (app/media 2026-11-30):
// Songs, Recently added, Recently played, Loved, Kept, Up Next; and every
// collection page: an album (disc / track order, compilations show each
// song's artist), an artist (their albums, then their songs), a genre (its
// artists, then its songs), a playlist (drag the grip to reorder, Delete
// removes), a smart playlist (its rules), an auto mix.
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
    function focusTable() { Qt.callLater(function () { if (det.visible && table) table.takeFocus(); }); }
    onKindChanged: { det.sortKey = ""; det.sortDesc = false; det.focusTable(); }
    onKeyChanged: { det.sortKey = ""; det.sortDesc = false; det.focusTable(); }
    Component.onCompleted: det.focusTable()
    function requestSort(k) {
        if (det.kind === "songs") { det.a.setSongsSort(k); return; }
        if (det.sortKey === k) det.sortDesc = !det.sortDesc;
        else { det.sortKey = k; det.sortDesc = (k === "plays" || k === "added" || k === "rating" || k === "last" || k === "loved" || k === "year"); }
    }

    readonly property var baseRows: {
        switch (det.kind) {
        case "songs": return det.a.songsRows;
        case "recent": return det.a.recentRows;
        case "loved": return det.a.lovedRows;
        case "kept": return ML.sorted(det.a.keptRows, "added", true);
        case "history": return det.a.historyRows;
        case "queue": return det.a.qrows;
        }
        if (!det.coll) return [];
        var rows = det.a.rowsOf(det.coll.paths || []);
        if (det.kind === "artist") {
            rows = rows.slice().sort(function (x, y) {
                return (y.year || 0) - (x.year || 0) || ML.fold(x.album).localeCompare(ML.fold(y.album)) || ML.cmp(x, y, "track");
            });
        }
        return rows;
    }
    readonly property var rows: (det.sortKey.length && det.kind !== "songs" && det.kind !== "playlist" && det.kind !== "queue")
                                ? ML.sorted(det.baseRows, det.sortKey, det.sortDesc) : det.baseRows
    readonly property real totalSec: {
        var s = 0;
        for (var i = 0; i < det.rows.length; i++) s += det.rows[i].duration || 0;
        return s;
    }
    readonly property var paths: det.rows.map(function (t) { return t.path; })

    readonly property var cols: {
        switch (det.kind) {
        case "songs": return ["num", "title", "artist", "album", "year", "plays", "rating", "loved", "time"];
        case "recent": return ["num", "art", "title", "artist", "album", "added", "loved", "time"];
        case "kept": return ["num", "art", "title", "artist", "added", "plays", "loved", "time"];
        case "loved": return ["num", "art", "title", "artist", "album", "plays", "rating", "time"];
        case "history": return ["num", "art", "title", "artist", "album", "when", "time"];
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
        case "songs": return qsTr("Songs");
        case "recent": return qsTr("Recently added");
        case "loved": return qsTr("Loved");
        case "kept": return qsTr("Kept from Tape");
        case "history": return qsTr("Recently played");
        case "queue": return qsTr("Up Next");
        }
        if (!det.coll) return det.key;
        return det.kind === "album" ? det.coll.title : String(det.coll.name).replace(/^Auto · /, "");
    }
    readonly property string meta: {
        var n = det.rows.length;
        var base = (n === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(n)) + (det.totalSec > 0 ? "  ·  " + ML.fmtLong(det.totalSec) : "");
        if (det.kind === "queue") {
            return det.a.viaIpc ? qsTr("%1 after this one · %2 left").arg(det.a.upNext.length).arg(ML.fmtLong(det.a.queueLeft))
                                : (det.a.hasSession ? qsTr("Your last session — press Play to pick up where you left off") : qsTr("Nothing queued"));
        }
        if (!det.coll) return base;
        if (det.kind === "album") return [det.coll.artist || qsTr("Unknown artist"), det.coll.year || "", det.coll.genre || "", base].filter(function (x) { return x !== "" && x !== 0; }).join("  ·  ");
        if (det.kind === "artist") return [det.coll.genre, qsTr("%1 albums").arg(det.coll.albumCount), base, det.coll.plays ? qsTr("%1 plays").arg(det.coll.plays) : ""].filter(function (x) { return !!x; }).join("  ·  ");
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
        if (det.kind === "mix") return qsTr("Made by Media from your library, reshuffled every day. Save it to keep this order.");
        if (det.kind === "queue") return qsTr("Drag the grip to reorder · Delete removes from Up Next (never from your disk) · drop music here to add it");
        if (det.kind === "history") return qsTr("A song counts once it has played halfway (or four minutes). Shorter listens count as skips.");
        if (det.kind === "songs") return qsTr("Click a column to sort · Ctrl/Shift-click to pick several · drag songs onto a playlist in the rail");
        return "";
    }
    readonly property var artArt: {
        if (det.coll) return ML.arts(det.coll.art)[0] || "";
        for (var i = 0; i < Math.min(det.rows.length, 30); i++) if (det.rows[i].art) return det.rows[i].art;
        return "";
    }
    // An album page ends on the artist's other albums (Apple Music does the same).
    readonly property var moreBy: {
        if (det.kind !== "album" || !det.coll || !det.coll.artist) return [];
        var me = det.a.albumKey(det.coll);
        return (det.a.lib.albums || []).filter(function (x) { return x.artist === det.coll.artist && det.a.albumKey(x) !== me; })
                                       .sort(function (x, y) { return (y.year || 0) - (x.year || 0); });
    }
    readonly property bool isCollection: det.pg === "detail"
    readonly property bool collage: det.coll !== null && typeof det.coll.art !== "string" && ML.arts(det.coll.art).length >= 4
    readonly property int heroArt: det.isCollection ? Math.round(148 * det.a.ui) : 0

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s4

        // ── header ──
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s6
            Item {
                visible: det.isCollection
                Layout.preferredWidth: det.heroArt
                Layout.preferredHeight: det.heroArt
                MediaArt { bleed: Theme.mxBleed
                    anchors.fill: parent
                    visible: !det.collage
                    art: det.artArt
                    seed: det.title + "•" + (det.coll ? (det.coll.artist || det.kind) : det.kind)
                    radius: det.kind === "artist" ? width / 2 : Theme.r3
                    glow: true
                }
                Grid {
                    visible: det.collage
                    anchors.fill: parent
                    columns: 2
                    layer.enabled: visible
                    Repeater {
                        model: det.collage ? ML.arts(det.coll.art).slice(0, 4) : []
                        Image { required property var modelData; width: det.heroArt / 2; height: det.heroArt / 2; source: ML.artUrl(modelData); fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(200, 200); asynchronous: true }
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s1
                Text {
                    visible: det.kicker.length > 0
                    text: det.kicker
                    color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; font.weight: Font.DemiBold; font.letterSpacing: 1.4
                    renderType: Theme.textCrisp
                }
                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: det.title
                    color: Theme.swaTextValue
                    font.family: Theme.fUiTitle; font.pixelSize: Math.round((det.isCollection ? 30 : Theme.tDisplay) * det.a.ui); font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
                Text {
                    Layout.fillWidth: true
                    text: det.meta
                    color: metaHov.hovered && det.kind === "album" ? Theme.swaTextValue : Theme.swaTextSoft
                    font.family: Theme.fUi; font.pixelSize: Theme.tBody
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                    HoverHandler { id: metaHov; cursorShape: det.kind === "album" ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    TapHandler { enabled: det.kind === "album" && det.coll !== null && !!det.coll.artist; onTapped: det.a.openArtist(det.coll.artist) }
                }
                Text {
                    visible: det.blurb.length > 0
                    Layout.fillWidth: true
                    text: det.blurb
                    color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
                Flow {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s3
                    spacing: Theme.s3
                    AppGhost {
                        visible: det.kind !== "queue" && det.rows.length > 0
                        icon: "play"; mark: qsTr("Play"); compact: true
                        onTapped: det.a.playRows(det.rows, 0, det.kind === "playlist" ? det.key : det.title)
                    }
                    AppGhost {
                        visible: det.kind !== "queue" && det.rows.length > 1
                        icon: "swap"; mark: qsTr("Shuffle"); compact: true
                        onTapped: det.a.playPaths(det.paths, 0, true, det.title)
                    }
                    AppGhost {
                        visible: det.kind === "queue" && (det.a.viaIpc || det.a.hasSession)
                        icon: det.a.isPlaying ? "pause" : "play"; mark: det.a.isPlaying ? qsTr("Pause") : (det.a.hasSession ? qsTr("Resume") : qsTr("Play")); compact: true
                        onTapped: det.a.toggle()
                    }
                    AppGhost {
                        visible: det.kind !== "queue" && det.rows.length > 0 && det.a.viaIpc
                        icon: "next"; mark: qsTr("Play next"); compact: true
                        onTapped: det.a.playNext(det.paths)
                    }
                    AppGhost {
                        visible: det.kind !== "queue" && det.rows.length > 0 && det.a.viaIpc
                        icon: "list"; mark: qsTr("Add to Up Next"); compact: true
                        onTapped: det.a.addToQueue(det.paths)
                    }
                    AppGhost {
                        visible: (det.kind === "album" || det.kind === "artist") && det.rows.length > 0
                        icon: "heart"; mark: qsTr("Love all"); compact: true
                        onTapped: det.a.love(det.paths, true)
                    }
                    AppGhost {
                        visible: det.kind === "queue" && det.a.viaIpc && det.a.upNext.length > 0
                        icon: "x"; mark: qsTr("Clear"); compact: true
                        onTapped: det.a.queueClear()
                    }
                    AppGhost {
                        visible: (det.kind === "queue" || det.kind === "smart" || det.kind === "mix" || det.kind === "loved" || det.kind === "history") && det.rows.length > 0
                        icon: "save"; mark: qsTr("Save as playlist"); compact: true
                        onTapped: {
                            if (det.kind === "queue") det.a.saveQueueAsPlaylist();
                            else det.a.sheetsRef().askName(qsTr("Save as a playlist"), det.title, function (nm) { det.a.plCreate(nm, det.paths.filter(function (p) { return p.indexOf("://") < 0; }), true); });
                        }
                    }
                    AppGhost {
                        visible: det.kind === "smart" && det.coll !== null
                        icon: "filter"; mark: qsTr("Edit rules"); compact: true
                        onTapped: det.a.sheetsRef().editSmart(det.coll)
                    }
                    AppGhost {
                        visible: det.kind === "playlist" && det.coll !== null
                        icon: "pen"; mark: qsTr("Rename"); compact: true
                        onTapped: det.a.sheetsRef().askName(qsTr("Rename playlist"), det.key, function (nm) { det.a.plRename(det.key, nm); })
                    }
                    AppGhost {
                        visible: det.kind === "history" && det.rows.length > 0
                        icon: "history"; mark: qsTr("Clear history…"); compact: true
                        onTapped: det.a.clearHistory()
                    }
                    AppGhost {
                        id: moreBtn
                        visible: det.coll !== null
                        icon: "more"; compact: true
                        onTapped: { var g = moreBtn.mapToItem(null, 0, moreBtn.height); det.a.collectionMenu(det.kind, det.coll, g.x, g.y); }
                    }
                }
            }
        }

        // artist: their albums · genre: its artists
        MediaGrid {
            visible: det.kind === "artist" && det.coll !== null
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? 112 + 62 : 0
            app: det.a; kind: "album"; tile: 112; singleRow: true
            items: det.kind === "artist" && det.coll ? (det.a.lib.albums || []).filter(function (x) {
                for (var i = 0; i < x.paths.length; i++) { var t = det.a.byPath[x.paths[i]]; if (t && t.artist === det.coll.name) return true; }
                return false;
            }).sort(function (x, y) { return (y.year || 0) - (x.year || 0); }) : []
        }
        Flow {
            visible: det.kind === "genre" && det.coll !== null && (det.coll.artists || []).length > 0
            Layout.fillWidth: true
            spacing: Theme.s3
            Repeater {
                model: det.kind === "genre" && det.coll ? (det.coll.artists || []).slice(0, 18) : []
                delegate: RoseFace { bare: Theme.mxBleed; SwaPlate {}
                    plain: true; roseRadius: height / 2; small: true; pressed: rfTap1.pressed; hot: acHov.hovered
                    id: ac
                    required property var modelData
                    height: 28; radius: 14
                    width: acT.implicitWidth + 2 * Theme.s5
                    color: acHov.hovered ? Theme.soften(Theme.swaIcePrime, 0.22) : Theme.soften(Theme.swaWashDim, 0.08)
                    border.width: 1; border.color: Theme.soften(Theme.swaSeamInk, 0.6)
                    Text { id: acT; anchors.centerIn: parent; text: ac.modelData; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                    HoverHandler { id: acHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap1; onTapped: det.a.openArtist(ac.modelData) }
                }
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
            mode: det.kind === "album" ? "album" : det.kind === "playlist" ? "playlist" : det.kind === "queue" ? "queue"
                : det.kind === "history" ? "history" : "library"
            listName: det.kind === "playlist" ? det.key : ""
            sortable: det.kind !== "playlist" && det.kind !== "queue" && det.kind !== "history"
            sortKey: det.kind === "songs" ? det.a.songsSort : (det.sortKey.length ? det.sortKey : (det.kind === "album" ? "track" : ""))
            sortDesc: det.kind === "songs" ? det.a.songsDesc : det.sortDesc
            onSortRequested: function (k) { det.requestSort(k); }
            emptyTitle: det.kind === "queue" ? qsTr("Up Next is empty") : det.kind === "loved" ? qsTr("No loved songs yet")
                      : det.kind === "history" ? qsTr("Nothing played yet") : det.kind === "playlist" ? qsTr("This playlist is empty")
                      : det.kind === "smart" ? qsTr("No song matches these rules yet")
                      : !det.a.tracks.length ? qsTr("Your library is empty") : qsTr("No songs here")
            emptyBody: det.kind === "queue" ? qsTr("Play an album or playlist, or use Play next / Add to Up Next from any song's menu.")
                     : det.kind === "loved" ? qsTr("Press the heart on any song, or L while it plays.")
                     : det.kind === "playlist" ? qsTr("Drag songs onto this playlist in the rail, or use Add to playlist from any song's menu.")
                     : det.kind === "smart" ? qsTr("The playlist fills itself as soon as songs match.")
                     : !det.a.tracks.length ? qsTr("Media lists the music in ~/Music and any folder you add. Drop music files on this window to play them now.") : ""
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
        // An album page ends on the artist's other albums (Apple Music does the same).
        ColumnLayout {
            visible: det.moreBy.length > 0 && det.width > 760
            Layout.preferredWidth: 230
            Layout.maximumWidth: 230
            Layout.fillHeight: true
            spacing: Theme.s3
            AppCap { label: qsTr("More by %1").arg(det.coll ? det.coll.artist : "") }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: Theme.s2
                model: det.moreBy
                delegate: Item {
                    id: mb
                    required property var modelData
                    width: ListView.view.width
                    height: 64
                    HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: mbHov.hovered }
                    MediaArt { bleed: Theme.mxBleed
                        id: mbArt
                        x: Theme.s2; anchors.verticalCenter: parent.verticalCenter
                        width: 52; height: 52
                        art: mb.modelData.art || ""
                        seed: mb.modelData.title + "\u2022" + mb.modelData.artist
                        radius: Theme.r1
                    }
                    Column {
                        anchors.left: mbArt.right; anchors.leftMargin: Theme.s4
                        anchors.right: parent.right; anchors.rightMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                        Text { width: parent.width; textFormat: Text.PlainText; text: mb.modelData.title; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; elide: Text.ElideRight; renderType: Theme.textCrisp }
                        Text { width: parent.width; text: (mb.modelData.year ? mb.modelData.year + "  ·  " : "") + (mb.modelData.count === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(mb.modelData.count)); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; elide: Text.ElideRight; renderType: Theme.textCrisp }
                    }
                    HoverHandler { id: mbHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: det.a.openCollection("album", mb.modelData); onDoubleTapped: det.a.playCollection("album", mb.modelData, false) }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: function (ep) { var g = mb.mapToItem(null, ep.position.x, ep.position.y); det.a.collectionMenu("album", mb.modelData, g.x, g.y); } }
                }
            }
            Text {
                text: qsTr("Go to artist")
                color: goArtHov.hovered ? Theme.swaTextValue : Theme.swaTealInk; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
                HoverHandler { id: goArtHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: det.a.openArtist(det.coll.artist) }
            }
        }
        }
    }
}
