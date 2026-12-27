pragma ComponentBehavior: Bound
// MediaGrid — the Media app's cover shelf (app/media 2026-11-30): albums,
// artists (round), genres and playlists (a four-cover collage, because a mix
// is not one album). GridView, so a 1,800-album library costs one screen.
//
//   click        open it                  double-click   play it
//   ▶ on hover   play it                  right-click    its menu (play next, add to a playlist, …)
//   drag it      out as file links / onto a rail playlist
//   drop songs   onto a playlist tile to add them
import Quickshell
import QtQuick
import "MediaLib.js" as ML

Item {
    id: grid

    property var app
    property var items: []
    property string kind: "album"        // album | artist | genre | playlist | smart | mix
    property int tile: 168
    property bool singleRow: false       // a shelf on Home: one row, no scrolling
    // T-0258: a page of covers goes from edge to edge: as many as fit, each as large as the room allows
    property int margin: 0
    readonly property int gap: 16
    readonly property var fit: ML.wallFit(Math.max(1, grid.width - grid.margin - (grid.margin > 0 ? 14 : 0)), grid.tile, grid.gap)
    // a shelf shows whole covers only: as many as reach the right edge, none cut through
    readonly property int across: Math.max(1, Math.ceil((grid.width + Theme.s5) / (grid.tile + Theme.s5) - 0.06))     // a hair larger rather than one more and all small
    readonly property int side: grid.singleRow ? Math.max(48, Math.min(grid.tile + 6, Math.floor((grid.width + Theme.s5) / grid.across) - Theme.s5)) : grid.fit.tile
    property string emptyTitle: qsTr("Nothing here yet")
    property string emptyBody: ""
    property int cursor: -1
    readonly property alias view: gv

    function kindOf(it) { return it && it._kind ? it._kind : grid.kind; }
    function subOf(it) {
        var kind = grid.kindOf(it);
        var songs = ML.many(it.count, qsTr("1 song"), qsTr("%1 songs"));
        if (kind === "album" && grid.nameless(it)) return songs;
        if (kind === "album") return (it.artist || qsTr("Unknown artist")) + (it.year ? "  ·  " + it.year : "");
        if (kind === "artist") return (it.albumCount > 0 ? ML.many(it.albumCount, qsTr("1 album"), qsTr("%1 albums")) + "  ·  " : "") + songs;
        if (kind === "genre") return songs + "  ·  " + ML.many(it.artistCount, qsTr("1 artist"), qsTr("%1 artists"));
        if (kind === "smart") return qsTr("Smart") + "  ·  " + songs;
        if (kind === "mix") return qsTr("Mix") + "  ·  " + songs;
        return songs + "  ·  " + ML.fmtLong(it.dur || 0);
    }
    // songs that name no album stand under their artist, not under a row of covers that all say the same
    function nameless(it) { return grid.kindOf(it) === "album" && it.title === "Unknown album"; }
    function titleOf(it) { return grid.nameless(it) ? it.artist || qsTr("Unknown artist") : ML.shownName(it, grid.kindOf(it)); }
    function open(it) { grid.app.openCollection(grid.kindOf(it), it); }
    function takeFocus() { gv.forceActiveFocus(); grid.app.curTable = null; }

    GridView {
        id: gv
        x: grid.margin
        width: grid.singleRow ? parent.width : grid.fit.cols * cellWidth
        height: parent.height
        clip: true
        reuseItems: true
        model: grid.items
        readonly property int cols: grid.fit.cols
        // A shelf (singleRow) is one horizontal strip that scrolls sideways,
        // like Apple Music's rows; a page is a wrapping grid.
        snapMode: grid.singleRow ? GridView.SnapToRow : GridView.NoSnap
        flow: grid.singleRow ? GridView.FlowTopToBottom : GridView.FlowLeftToRight
        cellWidth: grid.side + (grid.singleRow ? Theme.s5 : grid.gap)
        cellHeight: grid.side + 62
        topMargin: grid.singleRow ? 0 : Theme.s3; bottomMargin: grid.singleRow ? 0 : Theme.s5
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 600
        activeFocusOnTab: true
        Keys.onPressed: function (ev) {
            var n = grid.items.length;
            if (!n) return;
            var c = grid.cursor < 0 ? 0 : grid.cursor;
            var step = grid.singleRow ? 1 : gv.cols;
            if (ev.key === Qt.Key_Right) c = Math.min(n - 1, c + 1);
            else if (ev.key === Qt.Key_Left) c = Math.max(0, c - 1);
            else if (ev.key === Qt.Key_Down && !grid.singleRow) c = Math.min(n - 1, c + step);
            else if (ev.key === Qt.Key_Up && !grid.singleRow) c = Math.max(0, c - step);
            else if (ev.key === Qt.Key_Home) c = 0;
            else if (ev.key === Qt.Key_End) c = n - 1;
            else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { grid.open(grid.items[c]); ev.accepted = true; return; }
            else return;
            grid.cursor = c;
            gv.positionViewAtIndex(c, GridView.Contain);
            ev.accepted = true;
        }

        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            readonly property var it: cell.modelData
            readonly property string k: grid.kindOf(cell.it)
            readonly property bool round: cell.k === "artist"
            readonly property var arts: ML.arts(cell.it.art)
            readonly property bool collage: !cell.round && typeof cell.it.art !== "string" && cell.arts.length >= 4
            readonly property bool dropOk: cell.k === "playlist"
            width: gv.cellWidth
            height: gv.cellHeight
            Accessible.role: Accessible.Button
            Accessible.name: String(grid.titleOf(cell.it) || "") + (cell.it.artist && !grid.nameless(cell.it) ? ", " + cell.it.artist : "")
            Accessible.focusable: true
            Accessible.onPressAction: grid.open(cell.it)

            Item {
                id: face
                width: grid.side; height: grid.side
                y: Theme.s2
                scale: tileHov.hovered ? 1.02 : 1.0
                Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }

                MediaCover {
                    anchors.fill: parent
                    art: cell.arts.length ? cell.arts[0] : ""
                    four: cell.collage ? cell.arts : []
                    title: String(grid.titleOf(cell.it) || ""); artist: grid.nameless(cell.it) ? "" : String(cell.it.artist || "")
                    round: cell.round
                    lift: tileHov.hovered ? 1.3 : 0.8          // under the pointer it comes off the glass
                }
                // kind badge for smart / mix
                Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.72); SwaPool {}
                    visible: cell.k === "smart" || cell.k === "mix"
                    x: Theme.s3; y: Theme.s3
                    width: badgeRow.implicitWidth + 2 * Theme.s3; height: 22; radius: 11
                    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.72)
                    border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, Theme.aRule)
                    Row {
                        id: badgeRow
                        anchors.centerIn: parent
                        spacing: Theme.s2
                        SetGlyph { mx: Theme.mx; anchors.verticalCenter: parent.verticalCenter; name: cell.k === "smart" ? "filter" : "layers"; size: 12; color: Theme.swaTealInk }
                        Text { textFormat: Text.PlainText; text: cell.k === "smart" ? qsTr("Smart") : qsTr("Mix"); color: Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
                    }
                }
                // ▶ on hover
                Rectangle {
                    id: playBtn
                    visible: tileHov.hovered || dropArea.containsDrag
                    Accessible.role: Accessible.Button
                    Accessible.name: (cell.it && grid.titleOf(cell.it)) ? qsTr("Play %1").arg(String(grid.titleOf(cell.it))) : qsTr("Play")
                    Accessible.onPressAction: grid.app.playCollection(cell.k, cell.it, false)
                    width: Math.round(Math.max(34, face.width * 0.23)); height: width; radius: width / 2
                    anchors.right: parent.right; anchors.bottom: parent.bottom
                    anchors.margins: Math.round(face.width * (cell.round ? 0.09 : 0.06))
                    antialiasing: true
                    color: Theme.swaW
                    scale: playTap.pressed ? 0.95 : playHov.hovered ? 1.06 : 1
                    Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                    MediaGlyph { anchors.centerIn: parent; name: "play"; size: Math.round(parent.width * 0.4); color: Theme.swaOnyx }
                    HoverHandler { id: playHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: playTap; onTapped: grid.app.playCollection(cell.k, cell.it, false) }
                }
                Rectangle {
                    anchors.fill: parent
                    radius: cell.round ? width / 2 : 2
                    color: "transparent"
                    border.width: dropArea.containsDrag ? 2 : (grid.cursor === cell.index && gv.activeFocus ? 2 : 0)
                    border.color: Theme.mxBleed ? Theme.swaRing(dropArea.containsDrag ? Theme.swaWeaveGlow : Theme.swaIceInk) : dropArea.containsDrag ? Theme.swaWeaveGlow : Theme.swaIceInk
                }
            }
            Text {
                id: ttl
                anchors.top: face.bottom; anchors.topMargin: Theme.s4
                width: grid.side
                horizontalAlignment: cell.round ? Text.AlignHCenter : Text.AlignLeft
                textFormat: Text.PlainText
                text: grid.titleOf(cell.it)
                color: Theme.swaTextValue
                font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            Text {
                anchors.top: ttl.bottom; anchors.topMargin: 2
                width: grid.side
                horizontalAlignment: ttl.horizontalAlignment
                textFormat: Text.PlainText
                text: grid.subOf(cell.it)
                color: Theme.swaTextSoft
                font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }

            HoverHandler { id: tileHov; cursorShape: Qt.PointingHandCursor }
            Item {
                id: dragProxy
                width: 1; height: 1
                Drag.dragType: Drag.Automatic
                Drag.supportedActions: Qt.CopyAction
                Drag.active: tileMouse.drag.active
                Drag.imageSource: cell.arts.length ? ML.coverUrl(cell.arts[0]) : ""
                Drag.mimeData: ({ "text/uri-list": (cell.it.paths || []).filter(function (p) { return p.indexOf("://") < 0; })
                                                   .map(ML.fileUrl).join("\r\n") + "\r\n" })
                Drag.onDragStarted: grid.app.ownDrag = true
                Drag.onDragFinished: { grid.app.ownDrag = false; dragProxy.x = 0; dragProxy.y = 0; }
            }
            MouseArea {
                id: tileMouse
                anchors.fill: parent
                z: -1
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                drag.target: dragProxy
                drag.threshold: 10
                onPressed: function (m) {
                    grid.takeFocus();
                    grid.cursor = cell.index;
                    if (m.button === Qt.RightButton) {
                        var g = mapToItem(null, m.x, m.y);
                        grid.app.collectionMenu(cell.k, cell.it, g.x, g.y);
                    } else if (m.button === Qt.MiddleButton) {
                        grid.app.playNext(cell.it.paths || []);
                    }
                }
                onClicked: function (m) { if (m.button === Qt.LeftButton) grid.open(cell.it); }
                onDoubleClicked: function (m) { if (m.button === Qt.LeftButton) grid.app.playCollection(cell.k, cell.it, false); }
            }
            DropArea {
                id: dropArea
                anchors.fill: face
                enabled: cell.dropOk
                onEntered: function (d) { if (!d.hasUrls) d.accepted = false; }
                onDropped: function (d) {
                    var ps = [];
                    for (var i = 0; i < d.urls.length; i++) ps.push(grid.app.uriPath(d.urls[i]));
                    if (ps.length) { d.accept(Qt.CopyAction); grid.app.plAdd(cell.it.name, ps); }
                }
            }
        }
    }

    Column {
        visible: grid.items.length === 0
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Theme.s8, 420)
        spacing: Theme.s3
        EmptyArt { visible: Theme.mxBleed; anchors.horizontalCenter: parent.horizontalCenter; name: "music" }       // 12-12 the empty-state picture family
        MediaGlyph { visible: !Theme.mxBleed; anchors.horizontalCenter: parent.horizontalCenter; name: "note"; size: 36; color: Theme.soften(Theme.swaIcePrime, 0.7) }
        Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: grid.emptyTitle
            color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold
            wrapMode: Text.WordWrap; renderType: Theme.textCrisp
        }
        Text {
            visible: text.length > 0
            width: parent.width; horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: grid.emptyBody
            color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody
            wrapMode: Text.WordWrap; renderType: Theme.textCrisp
        }
    }
    MediaBar { visible: !grid.singleRow && room > 1; view: gv }
}
