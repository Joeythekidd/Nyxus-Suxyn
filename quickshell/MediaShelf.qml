pragma ComponentBehavior: Bound
// MediaShelf — the Albums, Artists, Genres and All playlists pages (app/media
// 2026-11-30): a heading that says what is here, then the cover grid. Sorting
// lives in the toolbar (AppSeg), like Reader's shelf.
import QtQuick
import QtQuick.Layouts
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
    onPgChanged: Qt.callLater(function () { if (shelf.visible && shelfGrid) shelfGrid.takeFocus(); })
    Component.onCompleted: Qt.callLater(function () { if (shelfGrid) shelfGrid.takeFocus(); })
    readonly property var allPaths: {
        var out = [];
        for (var i = 0; i < shelf.items.length; i++) out = out.concat(shelf.items[i].paths || []);
        return out;
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s5
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s5
            ColumnLayout {
                spacing: 2
                Text {
                    text: shelf.pg === "albums" ? qsTr("Albums") : shelf.pg === "artists" ? qsTr("Artists")
                        : shelf.pg === "genres" ? qsTr("Genres") : qsTr("Playlists")
                    color: Theme.swaTextValue
                    font.family: Theme.fUiTitle; font.pixelSize: Math.round(Theme.tDisplay * shelf.app.ui); font.weight: Font.DemiBold
                    renderType: Theme.textCrisp
                }
                Text {
                    textFormat: Text.PlainText
                    text: shelf.pg === "albums" ? qsTr("%1 albums · %2 songs · %3").arg(shelf.items.length).arg(shelf.app.lib.trackCount || 0).arg(ML.fmtLong(shelf.app.lib.totalSec || 0))
                        : shelf.pg === "artists" ? qsTr("%1 artists · sorted by %2").arg(shelf.items.length).arg(({ name: qsTr("name"), count: qsTr("songs"), plays: qsTr("plays"), added: qsTr("date added") })[shelf.app.artistsSort] || "")
                        : shelf.pg === "genres" ? qsTr("%1 genres · files without a genre tag are filed by their artist, then Untagged").arg(shelf.items.length)
                        : qsTr("%1 yours · %2 smart · %3 auto mixes, rebuilt daily").arg((shelf.app.lib.playlists || []).length).arg((shelf.app.lib.smart || []).length).arg((shelf.app.lib.autoMixesList || []).length)
                    color: Theme.swaTextSoft
                    font.family: Theme.fUi; font.pixelSize: Theme.tBody
                    renderType: Theme.textCrisp
                }
            }
            Item { Layout.fillWidth: true }
            AppGhost { compact: true; visible: shelf.pg === "playlists"; icon: "plus"; mark: qsTr("New playlist")
                       onTapped: shelf.app.sheetsRef().askName(qsTr("New playlist"), qsTr("New Playlist"), function (nm) { shelf.app.plCreate(nm, [], true); }) }
            AppGhost { compact: true; visible: shelf.pg === "playlists"; icon: "filter"; mark: qsTr("New smart playlist"); onTapped: shelf.app.sheetsRef().editSmart(null) }
            AppGhost { compact: true; visible: shelf.pg === "playlists"; icon: "list"; mark: qsTr("Import…"); onTapped: shelf.app.plImport() }
            AppGhost { compact: true; visible: shelf.pg !== "playlists" && shelf.allPaths.length > 0; icon: "play"; mark: qsTr("Play all")
                       onTapped: shelf.app.playPaths(shelf.allPaths, 0, false, "") }
            AppGhost { compact: true; visible: shelf.pg !== "playlists" && shelf.allPaths.length > 0; icon: "swap"; mark: qsTr("Shuffle")
                       onTapped: shelf.app.playPaths(shelf.allPaths, 0, true, "") }
        }
        MediaGrid {
            id: shelfGrid
            Layout.fillWidth: true
            Layout.fillHeight: true
            app: shelf.app
            items: shelf.items
            kind: shelf.pg === "albums" ? "album" : shelf.pg === "artists" ? "artist" : shelf.pg === "genres" ? "genre" : "playlist"
            tile: Math.round((shelf.pg === "genres" ? 150 : 156) * shelf.app.ui)
            emptyTitle: shelf.pg === "playlists" ? qsTr("No playlists yet") : qsTr("Your library is empty")
            emptyBody: shelf.pg === "playlists" ? qsTr("Make one with New playlist, or a smart one that fills itself from rules.")
                                                : qsTr("Add a music folder from the + button, or drop music files on this window.")
        }
    }
}
