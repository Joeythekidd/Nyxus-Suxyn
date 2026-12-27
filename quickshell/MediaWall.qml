pragma ComponentBehavior: Bound
// MediaWall: songs as a wall of covers, from edge to edge (T-0258). Only what is on screen exists: 30,000 songs cost some
// fifty covers, each read in the size it is shown in, and a cover that leaves at the top comes back at the bottom.
//
//   click a cover     play from here (the key on it says so)      click the words   choose it (Ctrl adds, Shift reaches)
//   middle button     play next                                   right button      its menu, for all that are chosen
//   drag              onto a playlist, into Up next, or out       ← ↑ → ↓ PgUp PgDn Home End  move, with Shift: choose
//   Enter  play       Ctrl+A  all       Esc  none                 a letter          to the first song with it, when sorted A-Z
import Quickshell
import QtQuick
import "MediaLib.js" as ML

Item {
    id: wall
    property var app
    property var rows: []
    property string from: ""                  // "Playing from …"
    readonly property string mode: "library"
    property string emptyTitle: qsTr("Nothing here yet")
    property string emptyBody: ""
    property string emptyAction: ""
    signal emptyActivated()
    property int cursor: -1
    readonly property alias view: gv
    readonly property real tall: Math.ceil(wall.rows.length / Math.max(1, wall.fit.cols)) * gv.cellHeight + gv.topMargin      // all of it, row by row
    readonly property int gap: 12
    readonly property var fit: ML.wallFit(Math.max(1, wall.width - 26 - 14), Math.round(156 * wall.app.ui), wall.gap)
    readonly property int textH: Math.ceil(Theme.tBody * 1.35 + Theme.tLabel * 1.35) + 12

    // ── what Media asks of the list that has the keyboard ──
    readonly property string sortKey: ""
    function selectedPaths() {
        var out = [], s = wall.app.sel;
        for (var i = 0; i < wall.rows.length; i++) if (s[wall.rows[i].path]) out.push(wall.rows[i].path);
        return out;
    }
    function takeFocus() { gv.forceActiveFocus(); wall.app.curTable = wall; }
    function pick(i, mods) {
        var got = ML.choose(wall.app.sel, wall.app.selAnchor, wall.rows.map(function (t) { return t.path; }), i, (mods & Qt.ShiftModifier) !== 0, (mods & Qt.ControlModifier) !== 0);
        wall.app.sel = got.sel;
        wall.app.selAnchor = got.anchor;
        wall.cursor = i;
    }
    function step(i, mods) {
        if (!wall.rows.length) return;
        i = Math.max(0, Math.min(wall.rows.length - 1, i));
        wall.pick(i, mods & Qt.ShiftModifier);
        gv.positionViewAtIndex(i, GridView.Contain);
    }
    function play(i) { if (i >= 0 && i < wall.rows.length) wall.app.playRows(wall.rows, i, wall.from); }
    function menu(i, gx, gy) {
        var p = wall.rows[i].path;
        if (!wall.app.sel[p]) wall.pick(i, 0);
        wall.app.trackMenu(wall.selectedPaths(), { mode: "library", rows: [], index: i }, gx, gy);
    }

    // a heart or a new listing hands over new rows of the same page: the wall stays where it is
    property real _y: 0
    property string _page: ""
    onRowsChanged: {
        var y = wall._y;
        if (wall.app.viewSig === wall._page) Qt.callLater(function () { gv.contentY = Math.max(gv.originY, Math.min(y, gv.originY + Math.max(0, gv.contentHeight - gv.height))); });
        else wall.cursor = -1;
        wall._page = wall.app.viewSig;
        if (wall.cursor >= wall.rows.length) wall.cursor = wall.rows.length - 1;
    }

    GridView {
        id: gv
        x: 26; width: wall.fit.cols * cellWidth; height: parent.height
        cellWidth: wall.fit.tile + wall.gap
        cellHeight: wall.fit.tile + wall.textH + wall.gap + 4
        model: wall.rows
        topMargin: 8; bottomMargin: 12
        cacheBuffer: cellHeight * 2
        reuseItems: true
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        activeFocusOnTab: true
        onContentYChanged: wall._y = gv.contentY
        onActiveFocusChanged: if (activeFocus) wall.app.curTable = wall
        Keys.onPressed: function (ev) {
            var c = wall.cursor < 0 ? 0 : wall.cursor, n = wall.fit.cols, page = n * Math.max(1, Math.floor(gv.height / gv.cellHeight)), to = -1;
            var ctrl = (ev.modifiers & Qt.ControlModifier) !== 0, alt = (ev.modifiers & Qt.AltModifier) !== 0;
            if (ctrl && ev.key === Qt.Key_A) {
                var all = {};
                for (var i = 0; i < wall.rows.length; i++) all[wall.rows[i].path] = true;
                wall.app.sel = all; ev.accepted = true; return;
            }
            if (ctrl || alt) return;
            if (ev.key === Qt.Key_Right) to = wall.cursor < 0 ? 0 : c + 1;
            else if (ev.key === Qt.Key_Left) to = c - 1;
            else if (ev.key === Qt.Key_Down) to = wall.cursor < 0 ? 0 : c + n;
            else if (ev.key === Qt.Key_Up) to = c - n;
            else if (ev.key === Qt.Key_PageDown) to = c + page;
            else if (ev.key === Qt.Key_PageUp) to = c - page;
            else if (ev.key === Qt.Key_Home) to = 0;
            else if (ev.key === Qt.Key_End) to = wall.rows.length - 1;
            else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { wall.play(wall.cursor < 0 ? 0 : wall.cursor); ev.accepted = true; return; }
            else if (ev.key === Qt.Key_Escape && Object.keys(wall.app.sel).length) { wall.app.sel = ({}); ev.accepted = true; return; }
            else if (ev.key === Qt.Key_Menu && wall.cursor >= 0) {
                var it = gv.itemAtIndex(wall.cursor), g = it ? it.mapToItem(null, 60, 60) : Qt.point(300, 200);
                wall.menu(wall.cursor, g.x, g.y); ev.accepted = true; return;
            }
            else return;
            wall.step(Math.max(0, to), ev.modifiers);
            ev.accepted = true;
        }

        delegate: Item {
            id: tile
            required property var modelData
            required property int index
            readonly property var t: tile.modelData
            readonly property bool chosen: wall.app.sel[tile.t.path] === true
            readonly property bool playing: wall.app.curPath === tile.t.path
            readonly property bool loved: wall.app.lovedOf(tile.t)
            readonly property bool hot: hov.hovered
            width: gv.cellWidth; height: gv.cellHeight
            Accessible.role: Accessible.ListItem
            Accessible.name: String(tile.t.title || "") + (tile.t.artist ? ", " + tile.t.artist : "") + (tile.playing ? ", " + qsTr("playing") : "")
            Accessible.selectable: true
            Accessible.selected: tile.chosen
            Accessible.focusable: true
            Accessible.onPressAction: wall.play(tile.index)

            Item {
                id: body
                width: wall.fit.tile; height: wall.fit.tile + wall.textH
                // chosen or playing: it lies on a darker piece of the glass; chosen has a white line round it
                Rectangle {
                    visible: tile.chosen || tile.playing || tile.hot
                    x: -6; y: -6; width: parent.width + 12; height: parent.height + 10
                    radius: Theme.r1
                    color: Theme.soften(Theme.swaOnyx, tile.chosen || tile.playing ? 0.62 : 0.4)
                    border.width: tile.chosen ? 1.5 : 0
                    border.color: Theme.swaRing(Theme.swaW)
                }
                MediaCover {
                    id: cover
                    width: wall.fit.tile; height: width
                    art: String(tile.t.art || "")
                    title: String(tile.t.title || ""); artist: String(tile.t.artist || "")
                    lift: 0.8
                    shade: coverTap.pressed ? 0.25 : 0
                }
                // the key says what a click on the cover does
                Rectangle {
                    visible: tile.hot || tile.playing
                    anchors.right: cover.right; anchors.bottom: cover.bottom; anchors.margins: Math.round(cover.width * 0.06)
                    width: Math.round(Math.max(34, cover.width * 0.23)); height: width; radius: width / 2
                    antialiasing: true
                    color: Theme.swaW
                    MediaGlyph { anchors.centerIn: parent; name: tile.playing && wall.app.isPlaying ? "pause" : "play"; size: Math.round(parent.width * 0.4); color: Theme.swaOnyx }
                }
                Item {
                    visible: tile.loved || tile.hot
                    x: 0; y: 0; width: 38; height: 38
                    Rectangle { anchors.centerIn: parent; width: 28; height: 28; radius: 14; antialiasing: true; color: Theme.soften(Theme.swaOnyx, heartHov.hovered ? 0.85 : 0.6) }
                    MediaGlyph { anchors.centerIn: parent; name: tile.loved ? "heart-fill" : "heart"; size: 15; color: Theme.swaW }
                    HoverHandler { id: heartHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { gesturePolicy: TapHandler.WithinBounds; onTapped: wall.app.love([tile.t.path], !tile.loved) }
                }
                Text {
                    id: ttl
                    y: wall.fit.tile + 9
                    width: parent.width
                    textFormat: Text.PlainText
                    text: String(tile.t.title || "")
                    color: Theme.swaW
                    font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: tile.playing ? Font.DemiBold : Font.Medium
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
                Text {
                    y: ttl.y + ttl.height + 1
                    width: parent.width
                    textFormat: Text.PlainText
                    text: tile.t.artist || qsTr("Unknown artist")
                    color: Theme.swaT2
                    font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
                HoverHandler { id: hov }
                Item {
                    id: carry
                    width: 1; height: 1
                    Drag.dragType: Drag.Automatic
                    Drag.supportedActions: Qt.CopyAction
                    Drag.proposedAction: Qt.CopyAction
                    Drag.active: mouse.drag.active
                    Drag.imageSource: tile.t.art ? ML.coverUrl(tile.t.art) : ""
                    // the list is made when a drag begins, not for every cover that passes by
                    property var paths: []
                    Drag.mimeData: ({ "text/uri-list": carry.paths.map(ML.fileUrl).join("\r\n") + "\r\n", "text/plain": carry.paths.join("\n") })
                    Drag.onDragStarted: wall.app.ownDrag = true
                    Drag.onDragFinished: { wall.app.ownDrag = false; carry.x = 0; carry.y = 0; }
                }
                MouseArea {
                    id: mouse
                    z: -1
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    drag.target: carry
                    drag.threshold: 10
                    cursorShape: Qt.PointingHandCursor
                    property bool onCover: false
                    onPressed: function (m) {
                        wall.takeFocus();
                        mouse.onCover = m.y < wall.fit.tile;
                        if (m.button === Qt.RightButton) { var g = mapToItem(null, m.x, m.y); wall.menu(tile.index, g.x, g.y); }
                        else if (m.button === Qt.MiddleButton) wall.app.playNext([tile.t.path]);
                        else carry.paths = tile.chosen ? wall.selectedPaths() : [tile.t.path];
                    }
                    onClicked: function (m) {
                        if (m.button !== Qt.LeftButton) return;
                        if (!mouse.onCover || m.modifiers & (Qt.ShiftModifier | Qt.ControlModifier)) wall.pick(tile.index, m.modifiers);
                        else if (tile.playing) wall.app.toggle();
                        else wall.play(tile.index);
                    }
                    onDoubleClicked: function (m) { if (m.button === Qt.LeftButton && !mouse.onCover) wall.play(tile.index); }
                }
                QtObject { id: coverTap; readonly property bool pressed: mouse.pressed && mouse.onCover && !mouse.drag.active }
                FocusRing { anchors.fill: parent; anchors.margins: -6; radius: Theme.r1; active: gv.activeFocus && wall.cursor === tile.index }
            }
        }
    }
    MediaBar { view: gv }

    Column {
        visible: wall.rows.length === 0
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Theme.s8, 440)
        spacing: Theme.s4
        EmptyArt { anchors.horizontalCenter: parent.horizontalCenter; name: "music" }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; textFormat: Text.PlainText; text: wall.emptyTitle; color: Theme.swaW; font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Font.Light; wrapMode: Text.WordWrap; renderType: Theme.textCrisp }
        Text { visible: text.length > 0; width: parent.width; horizontalAlignment: Text.AlignHCenter; textFormat: Text.PlainText; text: wall.emptyBody; color: Theme.swaT1; font.family: Theme.fUi; font.pixelSize: Theme.tBody; wrapMode: Text.WordWrap; renderType: Theme.textCrisp }
        AppGhost { visible: wall.emptyAction.length > 0; anchors.horizontalCenter: parent.horizontalCenter; mark: wall.emptyAction; onTapped: wall.emptyActivated() }
    }
}
