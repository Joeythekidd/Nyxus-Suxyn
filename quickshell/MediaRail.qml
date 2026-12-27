pragma ComponentBehavior: Bound
// MediaRail: the side of the Media app (T-0258): the library with its counts, the folders you pinned and your playlists, and
// under them, always there while something is queued, what comes next. A playlist takes songs that are dropped on it.
import Quickshell
import QtQuick
import QtQuick.Layouts
import "MediaLib.js" as ML

Item {
    id: rail
    property var app
    readonly property var a: rail.app
    // not twice on one window: where the page itself shows the list, the places have the room
    readonly property bool queued: rail.a.qrows.length > 0 && rail.a.page !== "queue" && !(rail.a.page === "now" && rail.a.nowTab === "next")
    // the library keeps its room; Up next gets what is left, and never less than three songs
    readonly property int nextH: !rail.queued ? 0 : Math.max(188, Math.min(rail.height * 0.5, rail.height - nav.contentHeight - Theme.s4))
    function n(x) { return x > 0 ? ML.count(x) : ""; }

    Rectangle { anchors.fill: parent; color: Theme.soften(Theme.swaOnyx, 0.5) }
    Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: Theme.wineLine }

    component Entry: Item {
        id: en
        property string icon: ""
        property string label: ""
        property string count: ""
        property bool current: false
        property string dropName: ""          // a playlist that takes dropped songs
        property bool dropNext: false         // or Up next
        signal tapped()
        signal menu(real gx, real gy)
        Layout.fillWidth: true
        implicitHeight: 36
        AppNav { anchors.fill: parent; icon: en.icon; label: en.label; count: en.count; current: en.current; onTapped: en.tapped() }
        Rectangle { anchors.fill: parent; radius: Theme.r1; color: "transparent"; border.width: drop.containsDrag ? 2 : 0; border.color: Theme.swaRing(Theme.swaW) }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: function (ep) { var g = en.mapToItem(null, ep.position.x, ep.position.y); en.menu(g.x, g.y); } }
        DropArea {
            id: drop
            anchors.fill: parent
            enabled: en.dropName.length > 0
            onEntered: function (d) { if (!d.hasUrls) d.accepted = false; }
            onDropped: function (d) {
                var ps = [];
                for (var i = 0; i < d.urls.length; i++) ps.push(rail.a.uriPath(d.urls[i]));
                if (ps.length) { d.accept(Qt.CopyAction); rail.a.plAdd(en.dropName, ps); }
            }
        }
    }

    Flickable {
        id: nav
        x: Theme.s4; y: Theme.s4
        width: parent.width - 2 * x
        height: parent.height - rail.nextH - 2 * y
        clip: true
        contentHeight: col.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: col
            width: nav.width
            spacing: 0
            Entry { icon: "home"; label: qsTr("Home"); current: rail.a.page === "home"; onTapped: rail.a.go("home") }
            Entry { icon: "note"; label: qsTr("Songs"); count: rail.n(rail.a.lib.trackCount); current: rail.a.page === "songs"; onTapped: rail.a.go("songs") }
            Entry { icon: "user"; label: qsTr("Artists"); count: rail.n(rail.a.lib.artistCount); current: rail.a.page === "artists" || rail.a.inside("artist"); onTapped: rail.a.go("artists") }
            Entry { icon: "disk"; label: qsTr("Albums"); count: rail.n(rail.a.lib.albumCount); current: rail.a.page === "albums" || rail.a.inside("album"); onTapped: rail.a.go("albums") }
            Entry { icon: "layers"; label: qsTr("Genres"); count: rail.n(rail.a.lib.genreCount); current: rail.a.page === "genres" || rail.a.inside("genre"); onTapped: rail.a.go("genres") }
            Entry { icon: "heart"; label: qsTr("Liked"); count: rail.n(rail.a.lovedRows.length); current: rail.a.page === "loved"; onTapped: rail.a.go("loved") }
            Entry { visible: rail.a.keptRows.length > 0; icon: "record"; label: qsTr("Kept from Tape"); count: rail.n(rail.a.keptRows.length); current: rail.a.page === "kept"; onTapped: rail.a.go("kept") }
            Entry { icon: "plus"; label: qsTr("Recently added"); current: rail.a.page === "recent"; onTapped: rail.a.go("recent") }
            Entry { icon: "history"; label: qsTr("Recently played"); count: rail.n(rail.a.historyRows.length); current: rail.a.page === "history"; onTapped: rail.a.go("history") }
            Entry { icon: "broadcast"; label: qsTr("Radio"); count: rail.n((rail.a.lib.radio || []).length); current: rail.a.page === "radio"; onTapped: rail.a.go("radio") }
            Entry { icon: "play"; label: qsTr("Now Playing"); current: rail.a.page === "now"; onTapped: rail.a.go("now") }
            Entry { icon: "sound"; label: qsTr("Equalizer"); current: rail.a.page === "sound"; onTapped: rail.a.go("sound") }
            Repeater {
                model: rail.a.pins
                delegate: Entry {
                    id: pin
                    required property string modelData
                    icon: "folder"
                    label: ML.lastPart(pin.modelData)
                    count: rail.n(rail.a.pinCounts[pin.modelData])
                    current: rail.a.inside("folder") && rail.a.detail.key === pin.modelData
                    onTapped: rail.a.openDetail("folder", pin.modelData)
                    onMenu: function (gx, gy) { rail.a.pinMenu(pin.modelData, gx, gy); }
                }
            }
            Entry { icon: "grid"; label: qsTr("Playlists"); count: rail.n(rail.a.allPlaylists.length + (rail.a.lib.autoMixesList || []).length); current: rail.a.page === "playlists" || rail.a.inside("mix"); onTapped: rail.a.go("playlists") }
            Repeater {
                model: rail.a.allPlaylists
                delegate: Entry {
                    id: pl
                    required property var modelData
                    readonly property string kind: pl.modelData.rules !== undefined ? "smart" : "playlist"
                    icon: pl.kind === "smart" ? "filter" : "list"
                    label: pl.modelData.name
                    count: ML.count(pl.modelData.count)
                    dropName: pl.kind === "smart" ? "" : pl.modelData.name
                    current: rail.a.inside(pl.kind) && rail.a.detail.key === pl.modelData.name
                    onTapped: rail.a.openDetail(pl.kind, pl.modelData.name)
                    onMenu: function (gx, gy) { rail.a.collectionMenu(pl.kind, pl.modelData, gx, gy); }
                }
            }
            Entry { icon: "plus"; label: qsTr("New playlist…"); onTapped: rail.a.newPlaylist() }
            Entry { icon: "folder"; label: qsTr("Folders & players"); current: rail.a.page === "sources" || rail.a.page === "care"; onTapped: rail.a.go("sources") }
        }
    }
    // more below: the list fades instead of being cut
    Rectangle {
        visible: nav.contentHeight - nav.contentY > nav.height + 2
        y: nav.y + nav.height - height; width: parent.width - 1; height: 22
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.soften(Theme.swaOnyx, 0) }
            GradientStop { position: 1; color: Theme.soften(Theme.swaOnyx, 0.75) }
        }
    }

    Item {
        id: next
        visible: rail.queued
        y: parent.height - rail.nextH
        width: parent.width - 1; height: rail.nextH
        Rectangle { x: 20; width: parent.width - 40; height: 1; color: Theme.wineLine }
        Item {
            x: 20; y: 6; width: parent.width - 40; height: 30
            activeFocusOnTab: true
            Keys.onReturnPressed: rail.a.go("queue")
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Up Next")
            Accessible.onPressAction: rail.a.go("queue")
            FocusRing { anchors.fill: parent; radius: Theme.r1; active: parent.activeFocus }
            Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: qsTr("Up Next"); color: nextHov.hovered ? Theme.swaW : Theme.swaT1; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
            Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: qsTr("%1 coming").arg(ML.count(rail.a.upNext.length)); color: Theme.swaT2; font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
            HoverHandler { id: nextHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: rail.a.go("queue") }
        }
        MediaTracks {
            x: Theme.s4; y: 38
            width: parent.width - x - 18; height: parent.height - y      // the times end where the counts above them end
            app: rail.a
            mode: "queue"; tier: "small"; followNow: true
            showHeader: false; sortable: false
            cols: ["art", "title", "time"]
            rows: rail.a.qrows
        }
        DropArea {
            anchors.fill: parent
            enabled: true
            onEntered: function (d) { if (!d.hasUrls) d.accepted = false; }
            onDropped: function (d) {
                var ps = [];
                for (var i = 0; i < d.urls.length; i++) ps.push(rail.a.uriPath(d.urls[i]));
                if (ps.length) { d.accept(Qt.CopyAction); rail.a.addPaths(ps, false); }
            }
            Rectangle { anchors.fill: parent; anchors.margins: Theme.s2; visible: parent.containsDrag; radius: Theme.r1; color: "transparent"; border.width: 2; border.color: Theme.swaRing(Theme.swaW) }
        }
    }
}
