pragma ComponentBehavior: Bound
// MediaShelf — the Albums, Artists, Genres and All playlists pages (app/media
// 2026-11-30): the covers from edge to edge. Name, count,
// order, Play all and Shuffle all stand in the head (MediaHead).
import QtQuick
import "MediaLib.js" as ML

Item {
    id: shelf
    property var app
    readonly property string pg: shelf.app.page

    readonly property var items: {
        if (shelf.pg === "albums") return shelf.app.albumsShown;
        if (shelf.pg === "artists") return shelf.app.artistsShown;
        if (shelf.pg === "genres") return (shelf.app.lib.genres || []);
        var out = [], i;
        var pl = shelf.app.lib.playlists || [], sm = shelf.app.lib.smart || [], mx = shelf.app.lib.autoMixesList || [];
        for (i = 0; i < pl.length; i++) out.push(Object.assign({ _kind: "playlist" }, pl[i]));
        for (i = 0; i < sm.length; i++) out.push(Object.assign({ _kind: "smart" }, sm[i]));
        for (i = 0; i < mx.length; i++) out.push(Object.assign({ _kind: "mix" }, mx[i]));
        return out;
    }
    // Arriving on a grid page puts the keyboard on the grid (arrows move, Enter opens).
    onPgChanged: Qt.callLater(function () { if (shelf.visible && shelfGrid && !shelf.app.searching()) shelfGrid.takeFocus(); })
    Component.onCompleted: Qt.callLater(function () { if (shelfGrid && !shelf.app.searching()) shelfGrid.takeFocus(); })

    // playlists: what can be made, in one line over them
    Row {
        id: make
        visible: shelf.pg === "playlists"
        x: 26; height: visible ? 44 : 0
        spacing: Theme.s4
        AppGhost { anchors.verticalCenter: parent.verticalCenter; compact: true; icon: "plus"; mark: qsTr("New playlist"); onTapped: shelf.app.newPlaylist() }
        AppGhost { anchors.verticalCenter: parent.verticalCenter; compact: true; icon: "filter"; mark: qsTr("New smart playlist"); onTapped: shelf.app.sheetsRef().editSmart(null) }
        AppGhost { anchors.verticalCenter: parent.verticalCenter; compact: true; icon: "list"; mark: qsTr("Import…"); onTapped: shelf.app.plImport() }
    }
    // few covers: their songs stand under them, cover by cover, instead of an empty page
    readonly property real room: shelf.height - make.height
    readonly property real tall: Math.ceil(shelf.items.length / shelfGrid.fit.cols) * (shelfGrid.side + 62) + Theme.s3 + Theme.s5
    readonly property bool under: shelf.items.length > 0 && shelf.room - shelf.tall >= 170
    readonly property bool lists: shelf.pg === "playlists"          // of the playlists, the songs of the first
    AppCap {
        id: whose
        visible: shelf.under && shelf.lists
        x: 26; y: make.height + shelf.tall; width: parent.width - 26 - 24
        ruled: true
        label: visible ? ML.shownName(shelf.items[0], shelf.items[0]._kind) : ""
    }
    MediaTracks {
        visible: shelf.under
        x: 26; y: make.height + shelf.tall + (whose.visible ? whose.height + Theme.s2 : 0)
        width: parent.width - 26 - 24; height: shelf.under ? parent.height - y - 16 : 0
        app: shelf.app
        rows: shelf.under ? shelf.app.rowsOf(shelf.lists ? shelf.items[0].paths || [] : [].concat.apply([], shelf.items.map(function (x) { return x.paths || []; }))) : []
        cols: shelf.pg === "genres" ? ["num", "art", "title", "artist", "genre", "loved", "time"] : ["num", "art", "title", "artist", "album", "loved", "time"]
        sortable: false
    }
    MediaGrid {
        id: shelfGrid
        y: make.height
        width: parent.width; height: shelf.under ? shelf.tall : shelf.room
        margin: 26
        app: shelf.app
        items: shelf.items
        kind: shelf.pg === "albums" ? "album" : shelf.pg === "artists" ? "artist" : shelf.pg === "genres" ? "genre" : "playlist"
        tile: Math.round((shelf.pg === "artists" ? 164 : 176) * shelf.app.ui)
        emptyTitle: shelf.pg === "playlists" ? qsTr("No playlists yet") : qsTr("Nothing here yet")
        emptyBody: shelf.pg === "playlists" ? qsTr("Make one with New playlist, or a smart one that fills itself from rules.") : ""
    }
}
