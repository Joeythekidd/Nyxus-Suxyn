pragma ComponentBehavior: Bound
// MediaSongs: the pages that are simply songs (T-0258): Songs, Recently added, Recently played, Liked, Kept from Tape and a
// folder of your choice. A wall of covers, or the list with its columns; the key in the head goes from one to the other.
import QtQuick

Item {
    id: pg
    property var app
    readonly property var a: pg.app
    readonly property string kind: pg.a.page === "detail" ? "folder" : pg.a.page
    readonly property string dir: pg.kind === "folder" ? String(pg.a.detail.key || "") : ""

    // the list's own order, on the pages that have none of their own in the head
    property string sortKey: ""
    property bool sortDesc: false
    onKindChanged: pg._fresh()
    onDirChanged: pg._fresh()
    Component.onCompleted: pg._fresh()
    function _fresh() { pg.sortKey = ""; pg.sortDesc = false; Qt.callLater(pg.focusSongs); }
    signal keysWanted()
    function focusSongs() { if (pg.visible && !pg.a.searching()) pg.keysWanted(); }
    function requestSort(k) {
        if (pg.kind === "songs") { pg.a.setSongsSort(k); return; }
        if (pg.sortKey === k) pg.sortDesc = !pg.sortDesc;
        else { pg.sortKey = k; pg.sortDesc = pg.a.sortStartsDown(k) || k === "year"; }
    }
    readonly property var baseRows: {
        switch (pg.kind) {
        case "songs": return pg.a.songsRows;
        case "recent": return pg.a.recentRows;
        case "loved": return pg.a.lovedRows;
        case "kept": return pg.a.sortedRows(pg.a.keptRows, "added", true);
        case "history": return pg.a.historyRows;
        case "folder": return pg.a.folderRows(pg.dir);
        }
        return [];
    }
    readonly property var rows: pg.sortKey.length && pg.kind !== "songs" && pg.a.songsAsList ? pg.a.sortedRows(pg.baseRows, pg.sortKey, pg.sortDesc) : pg.baseRows
    readonly property var cols: ({ songs: ["num", "title", "artist", "album", "year", "plays", "rating", "loved", "time"],
                                   recent: ["num", "art", "title", "artist", "album", "added", "loved", "time"],
                                   kept: ["num", "art", "title", "artist", "added", "plays", "loved", "time"],
                                   loved: ["num", "art", "title", "artist", "album", "plays", "rating", "time"],
                                   history: ["num", "art", "title", "artist", "album", "when", "time"],
                                   folder: ["num", "art", "title", "artist", "album", "year", "loved", "time"] })[pg.kind] || ["num", "title", "time"]
    readonly property string emptyTitle: pg.kind === "loved" ? qsTr("No liked songs yet") : pg.kind === "history" ? qsTr("Nothing played yet")
        : pg.kind === "folder" ? qsTr("No song of your library is in this folder") : qsTr("No songs here")
    readonly property string emptyBody: pg.kind === "loved" ? qsTr("Press the heart on any song, or L while it plays.")
        : pg.kind === "history" ? qsTr("A song counts once it has played halfway, or for four minutes.")
        : pg.kind === "folder" ? pg.dir : ""
    readonly property string emptyAction: pg.kind === "folder" ? qsTr("Add it to the library") : ""

    readonly property bool begin: (pg.kind === "loved" || pg.kind === "history") && !pg.rows.length && pg.a.tracks.length > 0
    Loader {
        anchors.fill: parent
        active: pg.begin; visible: active
        sourceComponent: MediaBegin { app: pg.a; title: pg.emptyTitle; body: pg.emptyBody }
    }
    // a first few hearts or plays: they stand in their row, and the newest songs below them instead of nothing
    property real first: 0
    readonly property bool few: (pg.kind === "loved" || pg.kind === "history") && !pg.a.songsAsList && pg.rows.length > 0
                                && pg.a.tracks.length > pg.rows.length && pg.first > 0 && pg.height - pg.first >= 220
    Loader {
        y: pg.first; width: parent.width; height: parent.height - y
        active: pg.few; visible: active
        sourceComponent: MediaBegin { app: pg.a }
    }
    Loader {
        id: songs
        width: parent.width; height: pg.few ? pg.first : parent.height
        active: !pg.begin
        sourceComponent: pg.a.songsAsList ? listed : wall
        onLoaded: Qt.callLater(pg.focusSongs)
    }
    Component {
        id: wall
        MediaWall {
            id: wallView
            app: pg.a
            Binding { target: pg; property: "first"; value: wallView.tall; when: wallView.visible }
            Connections { target: pg; function onKeysWanted() { wallView.takeFocus(); } }
            rows: pg.rows
            from: pg.a.pageName
            emptyTitle: pg.emptyTitle; emptyBody: pg.emptyBody; emptyAction: pg.emptyAction
            onEmptyActivated: pg.a.addFolderPath(pg.dir)
        }
    }
    Component {
        id: listed
        Item {
            Connections { target: pg; function onKeysWanted() { table.takeFocus(); } }
            MediaTracks {
                id: table
                x: 26; width: parent.width - 26 - 24; height: parent.height - 16
                app: pg.a
                rows: pg.rows
                cols: pg.cols
                mode: pg.kind === "history" ? "history" : "library"
                sortable: pg.kind !== "history"
                sortKey: pg.kind === "songs" ? pg.a.songsSort : pg.sortKey
                sortDesc: pg.kind === "songs" ? pg.a.songsDesc : pg.sortDesc
                onSortRequested: function (k) { pg.requestSort(k); }
                emptyTitle: pg.emptyTitle; emptyBody: pg.emptyBody; emptyAction: pg.emptyAction
                onEmptyActivated: pg.a.addFolderPath(pg.dir)
            }
        }
    }
}
