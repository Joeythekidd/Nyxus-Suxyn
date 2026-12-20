pragma ComponentBehavior: Bound
// MediaTracks — the Media app's song table (app/media 2026-11-30).
//
// One table for every list of songs the app shows: all songs, an album, an
// artist, a genre, a playlist (reorderable), a smart playlist, the queue
// (reorderable), the history, search results. It is a ListView, so a
// 4,400-song library costs only the rows on screen.
//
//   click            select (Ctrl adds, Shift extends)        double-click / Enter  play from here
//   middle-click     play next                                right-click / Menu    the song menu
//   drag a row       out to Files / a chat as file links, or onto a playlist in the rail
//   drag the grip    reorder (playlists and the queue)        Delete               remove (same two)
//   ↑ ↓ PgUp PgDn Home End  move · Shift extends · Ctrl+A all · Esc clears
//   header click     sort by that column, again to reverse
import Quickshell
import QtQuick
import "MediaLib.js" as ML

Item {
    id: tbl

    property var app
    property var rows: []
    property var cols: ["num", "title", "artist", "album", "year", "plays", "loved", "time"]
    property string mode: "library"      // library | album | playlist | queue | history | search
    property string listName: ""
    property string sortKey: ""
    property bool sortDesc: false
    property bool sortable: true
    property bool showHeader: true
    property string emptyTitle: qsTr("Nothing here yet")
    property string emptyBody: ""
    property string emptyAction: ""
    signal emptyActivated()
    signal sortRequested(string key)
    property int cursor: -1
    readonly property bool reorderable: tbl.mode === "playlist" || tbl.mode === "queue"
    readonly property int rowH: 40
    readonly property alias view: lv

    // ── columns ─────────────────────────────────────────────────────────────
    readonly property var fixedW: ({ grip: 22, num: 44, art: 40, year: 56, genre: 120, plays: 56, rating: 86,
                                     loved: 34, added: 104, last: 104, when: 104, time: 60, format: 58 })
    readonly property var flexW: ({ title: 1.5, artist: 1.0, album: 1.0 })
    readonly property var colTitle: ({ num: "#", title: qsTr("Title"), artist: qsTr("Artist"), album: qsTr("Album"),
                                       year: qsTr("Year"), genre: qsTr("Genre"), plays: qsTr("Plays"), rating: qsTr("Rating"),
                                       loved: "", added: qsTr("Added"), last: qsTr("Last played"), when: qsTr("Played"),
                                       time: qsTr("Time"), format: qsTr("Type"), grip: "", art: "" })
    readonly property var sortFor: ({ num: tbl.mode === "album" ? "track" : "", title: "title", artist: "artist", album: "album",
                                      year: "year", genre: "genre", plays: "plays", rating: "rating", loved: "loved",
                                      added: "added", last: "last", time: "duration", format: "format" })
    readonly property var lay: {
        var fixed = 0, flex = 0, i, k;
        for (i = 0; i < tbl.cols.length; i++) {
            k = tbl.cols[i];
            if (tbl.fixedW[k] !== undefined) fixed += tbl.fixedW[k];
            else flex += (tbl.flexW[k] || 1);
        }
        var pad = Theme.s4, gap = Theme.s5;
        var avail = Math.max(120, lv.width - 2 * pad - gap * Math.max(0, tbl.cols.length - 1) - fixed);
        var out = {}, x = pad;
        for (i = 0; i < tbl.cols.length; i++) {
            k = tbl.cols[i];
            var w = tbl.fixedW[k] !== undefined ? tbl.fixedW[k] : Math.floor(avail * (tbl.flexW[k] || 1) / Math.max(0.1, flex));
            out[k] = { x: x, w: w };
            x += w + gap;
        }
        return out;
    }
    function has(k) { return tbl.lay[k] !== undefined; }
    function cx(k) { return tbl.lay[k] ? tbl.lay[k].x : 0; }
    function cw(k) { return tbl.lay[k] ? tbl.lay[k].w : 0; }

    // ── selection ───────────────────────────────────────────────────────────
    function selectedRows() {
        var out = [];
        for (var i = 0; i < tbl.rows.length; i++) if (tbl.app.sel[tbl.rows[i].path]) out.push(i);
        return out;
    }
    function selectedPaths() {
        var ix = tbl.selectedRows();
        return ix.map(function (i) { return tbl.rows[i].path; });
    }
    function clickRow(i, mods) {
        var p = tbl.rows[i].path;
        var s;
        if (mods & Qt.ShiftModifier && tbl.app.selAnchor >= 0 && tbl.app.selAnchor < tbl.rows.length) {
            s = (mods & Qt.ControlModifier) ? Object.assign({}, tbl.app.sel) : {};
            var a = Math.min(tbl.app.selAnchor, i), b = Math.max(tbl.app.selAnchor, i);
            for (var k = a; k <= b; k++) s[tbl.rows[k].path] = true;
            tbl.app.sel = s;
        } else if (mods & Qt.ControlModifier) {
            s = Object.assign({}, tbl.app.sel);
            if (s[p]) delete s[p]; else s[p] = true;
            tbl.app.sel = s;
            tbl.app.selAnchor = i;
        } else {
            s = {};
            s[p] = true;
            tbl.app.sel = s;
            tbl.app.selAnchor = i;
        }
        tbl.cursor = i;
    }
    function selectAll() {
        var s = {};
        for (var i = 0; i < tbl.rows.length; i++) s[tbl.rows[i].path] = true;
        tbl.app.sel = s;
    }
    function moveCursor(d, extend) {
        if (!tbl.rows.length) return;
        var i = Math.max(0, Math.min(tbl.rows.length - 1, (tbl.cursor < 0 ? (d > 0 ? -1 : tbl.rows.length) : tbl.cursor) + d));
        tbl.clickRow(i, extend ? Qt.ShiftModifier : 0);
        lv.positionViewAtIndex(i, ListView.Contain);
    }
    function activate(i) {
        if (i < 0 || i >= tbl.rows.length) return;
        if (tbl.mode === "queue") tbl.app.playQueueIndex(i);
        else tbl.app.playRows(tbl.rows, i, tbl.mode === "playlist" ? tbl.listName : "");
    }
    function removeSelected() {
        var ix = tbl.selectedRows();
        if (!ix.length && tbl.cursor >= 0) ix = [tbl.cursor];
        if (!ix.length) return false;
        if (tbl.mode === "playlist") { tbl.app.plRemove(tbl.listName, ix); return true; }
        if (tbl.mode === "queue") { tbl.app.queueRemove(ix); return true; }
        return false;
    }
    function openMenu(i, gx, gy) {
        var p = tbl.rows[i].path;
        if (!tbl.app.sel[p]) tbl.clickRow(i, 0);
        var paths = tbl.selectedPaths();
        tbl.app.trackMenu(paths.length ? paths : [p], { mode: tbl.mode, list: tbl.listName, rows: tbl.selectedRows(), index: i }, gx, gy);
    }
    function takeFocus() { lv.forceActiveFocus(); tbl.app.curTable = tbl; }

    // Scroll position survives a refresh of the same list (a heart, a rating,
    // the library re-listing under it).
    property real _keepY: 0
    property string _keepSig: ""
    onRowsChanged: {
        var sig = tbl.mode + "|" + tbl.listName + "|" + tbl.app.viewSig;
        if (sig === tbl._keepSig) {
            var y = tbl._keepY;
            Qt.callLater(function () { lv.contentY = Math.min(y, Math.max(0, lv.contentHeight - lv.height)); });
        } else {
            tbl.cursor = -1;
        }
        tbl._keepSig = sig;
        if (tbl.cursor >= tbl.rows.length) tbl.cursor = tbl.rows.length - 1;
    }

    // ── header ──────────────────────────────────────────────────────────────
    Item {
        id: head
        visible: tbl.showHeader && tbl.rows.length > 0
        width: parent.width
        height: visible ? 30 : 0
        Repeater {
            model: tbl.cols
            delegate: Item {
                id: hc
                required property string modelData
                readonly property string sk: tbl.sortFor[hc.modelData] || ""
                readonly property bool active: tbl.sortable && hc.sk.length > 0 && tbl.sortKey === hc.sk
                x: tbl.cx(hc.modelData)
                width: tbl.cw(hc.modelData)
                height: head.height
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: (hc.modelData === "time" || hc.modelData === "plays" || hc.modelData === "year") ? parent.right : undefined
                    spacing: Theme.s2
                    Text {
                        text: tbl.colTitle[hc.modelData] || ""
                        color: hc.active ? Theme.swaTextValue : Theme.swaTextLabel
                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                        font.pixelSize: Theme.tLabel
                        font.weight: hc.active ? Font.DemiBold : Font.Normal
                        font.letterSpacing: 0.6
                        renderType: Theme.textCrisp
                    }
                    SetGlyph { mx: Theme.mx
                        visible: hc.active
                        anchors.verticalCenter: parent.verticalCenter
                        name: tbl.sortDesc ? "chevd" : "chevu"
                        size: 10
                        color: Theme.swaTextSoft
                    }
                }
                HoverHandler { id: hh; cursorShape: tbl.sortable && hc.sk.length ? Qt.PointingHandCursor : Qt.ArrowCursor }
                TapHandler { enabled: tbl.sortable && hc.sk.length > 0; onTapped: tbl.sortRequested(hc.sk) }
                Rectangle {
                    visible: hh.hovered && tbl.sortable && hc.sk.length > 0
                    anchors.bottom: parent.bottom
                    width: parent.width; height: 1
                    color: Theme.swaSeam(Theme.aFocus)
                }
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width; height: 1
            color: Theme.swaSeam(Theme.aRule)
        }
    }

    // ── rows ────────────────────────────────────────────────────────────────
    ListView {
        id: lv
        anchors.top: head.bottom
        anchors.topMargin: head.visible ? Theme.s1 : 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        clip: true
        model: tbl.rows
        cacheBuffer: 400
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: true
        activeFocusOnTab: true
        onContentYChanged: tbl._keepY = contentY
        Keys.onPressed: function (ev) {
            var shift = (ev.modifiers & Qt.ShiftModifier) !== 0;
            var ctrl = (ev.modifiers & Qt.ControlModifier) !== 0;
            var page = Math.max(1, Math.floor(lv.height / tbl.rowH) - 1);
            if (ev.key === Qt.Key_Down) { tbl.moveCursor(1, shift); ev.accepted = true; }
            else if (ev.key === Qt.Key_Up) { tbl.moveCursor(-1, shift); ev.accepted = true; }
            else if (ev.key === Qt.Key_PageDown) { tbl.moveCursor(page, shift); ev.accepted = true; }
            else if (ev.key === Qt.Key_PageUp) { tbl.moveCursor(-page, shift); ev.accepted = true; }
            else if (ev.key === Qt.Key_Home && !ctrl) { tbl.cursor = -1; tbl.moveCursor(1, shift); ev.accepted = true; }
            else if (ev.key === Qt.Key_End && !ctrl) { tbl.cursor = tbl.rows.length; tbl.moveCursor(-1, shift); ev.accepted = true; }
            else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { tbl.activate(tbl.cursor >= 0 ? tbl.cursor : (tbl.selectedRows()[0] || 0)); ev.accepted = true; }
            else if (ev.key === Qt.Key_Delete) { ev.accepted = tbl.removeSelected(); }
            else if (ctrl && ev.key === Qt.Key_A) { tbl.selectAll(); ev.accepted = true; }
            else if (ev.key === Qt.Key_Menu && tbl.cursor >= 0) {
                var it = lv.itemAtIndex(tbl.cursor);
                var g = it ? it.mapToItem(null, 60, tbl.rowH) : Qt.point(80, 80);
                tbl.openMenu(tbl.cursor, g.x, g.y);
                ev.accepted = true;
            }
            else if (ev.key === Qt.Key_Escape && Object.keys(tbl.app.sel).length) { tbl.app.sel = ({}); ev.accepted = true; }
        }

        // reorder: where the grip would drop the row
        property int dropAt: -1
        property int dragFrom: -1

        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property var t: row.modelData
            readonly property bool chosen: tbl.app.sel[row.t.path] === true
            readonly property bool playing: tbl.mode === "queue" ? (tbl.app.viaIpc && tbl.app.ipc.index === row.index)
                                                                : tbl.app.curPath === row.t.path
            readonly property bool loved: tbl.app.lovedOf(row.t)
            readonly property int rating: tbl.app.ratingOf(row.t)
            width: lv.width
            height: tbl.rowH
            Accessible.role: Accessible.ListItem
            Accessible.name: String(row.t.title || row.t.name || "") + (row.t.artist ? ", " + row.t.artist : "")
                + (row.playing ? ", " + qsTr("playing") : "")
            Accessible.selectable: true
            Accessible.selected: row.chosen
            Accessible.focusable: true

            RoseFace {
                plain: true; asRow: true; on: row.chosen
                anchors.fill: parent
                anchors.leftMargin: 2; anchors.rightMargin: 2
                radius: Theme.r1
                color: row.chosen ? Theme.soften(Theme.swaIcePrime, 0.16)
                     : (row.index % 2 ? Theme.soften(Theme.swaWashInk, 0.025) : "transparent")
                border.width: row.chosen ? 1 : 0
                border.color: Theme.soften(Theme.swaIcePrime, 0.35)
            }
            HoverWash { rose: Theme.rose; anchors.fill: parent; anchors.leftMargin: 2; anchors.rightMargin: 2; radius: Theme.rose ? Theme.rIn : Theme.r1; hovered: rowHov.hovered && !row.chosen; pressed: rowMouse.pressed }
            FocusRing { anchors.fill: parent; radius: Theme.rose ? Theme.rIn : Theme.r1; active: lv.activeFocus && tbl.cursor === row.index }
            Rectangle {
                visible: lv.dropAt === row.index || (lv.dropAt === tbl.rows.length && row.index === tbl.rows.length - 1)
                width: parent.width - 8; x: 4; height: 2; radius: 1
                y: lv.dropAt === row.index ? -1 : parent.height - 1
                color: Theme.swaWeaveGlow
                z: 5
            }

            // grip (reorder)
            Item {
                visible: tbl.has("grip")
                x: tbl.cx("grip"); width: tbl.cw("grip"); height: parent.height
                Column {
                    anchors.centerIn: parent
                    spacing: Theme.s1
                    opacity: rowHov.hovered || gripMouse.pressed ? 0.9 : 0.35
                    Repeater { model: 3; Rectangle { width: 10; height: 1.6; radius: 0.8; color: Theme.swaTextSoft } }
                }
                MouseArea {
                    id: gripMouse
                    anchors.fill: parent
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    preventStealing: true
                    onPressed: { lv.dragFrom = row.index; lv.dropAt = row.index; tbl.takeFocus(); }
                    onPositionChanged: function (m) {
                        var p = mapToItem(lv.contentItem, m.x, m.y);
                        lv.dropAt = Math.max(0, Math.min(tbl.rows.length, Math.round(p.y / tbl.rowH)));
                        if (p.y - lv.contentY < 24) lv.contentY = Math.max(0, lv.contentY - 12);
                        else if (p.y - lv.contentY > lv.height - 24) lv.contentY = Math.min(Math.max(0, lv.contentHeight - lv.height), lv.contentY + 12);
                    }
                    onReleased: {
                        var from = lv.dragFrom, to = lv.dropAt;
                        lv.dragFrom = -1; lv.dropAt = -1;
                        if (from < 0 || to < 0) return;
                        if (to > from) to = to - 1;
                        if (to !== from) tbl.app.moveRow(tbl.mode, tbl.listName, from, to);
                    }
                    onCanceled: { lv.dragFrom = -1; lv.dropAt = -1; }
                }
            }

            // # / track number / playing bars / hover play
            Item {
                visible: tbl.has("num")
                x: tbl.cx("num"); width: tbl.cw("num"); height: parent.height
                Text {
                    anchors.centerIn: parent
                    visible: !row.playing
                    opacity: rowHov.hovered ? 0 : 1
                    textFormat: Text.PlainText
                    text: tbl.mode === "album" ? (row.t.track > 0 ? String(row.t.track) : "–") : String(row.index + 1)
                    color: Theme.swaTextLabel
                    font.family: Theme.swaNum
                    font.pixelSize: Theme.tLabel
                    font.features: ({ "tnum": 1 })
                    renderType: Theme.textCrisp
                }
                Row {
                    anchors.centerIn: parent
                    visible: row.playing && !rowHov.hovered
                    height: 14
                    spacing: 2
                    Repeater {
                        model: 3
                        Rectangle {
                            id: bar
                            required property int index
                            y: 14 - height
                            width: 3; radius: 1
                            color: Theme.swaWeaveGlow
                            height: 4
                            SequentialAnimation on height {
                                running: !Prefs.reducedMotion && row.playing && tbl.app.isPlaying && tbl.visible
                                loops: Animation.Infinite
                                NumberAnimation { to: 12 - bar.index * 2; duration: 260 + bar.index * 90; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 3 + bar.index; duration: 300 + bar.index * 70; easing.type: Easing.InOutSine }
                            }
                        }
                    }
                }
                MediaGlyph {
                    anchors.centerIn: parent
                    visible: rowHov.hovered
                    name: row.playing && tbl.app.isPlaying ? "pause" : "play"
                    size: 14
                    color: playHit.hovered ? Theme.swaTealInk : Theme.swaTextValue
                }
                HoverHandler { id: playHit; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: {
                        if (row.playing) tbl.app.toggle();
                        else tbl.activate(row.index);
                    }
                }
            }

            Image {
                visible: tbl.has("art")
                x: tbl.cx("art") + 2; width: 32; height: 32
                anchors.verticalCenter: parent.verticalCenter
                source: tbl.has("art") ? ML.artUrl(row.t.art) : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize: Qt.size(64, 64)
                Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, Theme.aRule); radius: 3 }
            }

            Text {
                visible: tbl.has("title")
                x: tbl.cx("title"); width: tbl.cw("title")
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: row.t.title + (row.t.edited ? "  ·" : "")
                color: row.playing ? Theme.swaTealInk : Theme.swaTextValue
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                font.weight: row.playing ? Font.DemiBold : Font.Medium
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            Text {
                visible: tbl.has("artist")
                x: tbl.cx("artist"); width: tbl.cw("artist")
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: row.t.artist || qsTr("Unknown artist")
                color: artHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                font.underline: artHov.hovered && !!row.t.artist
                elide: Text.ElideRight
                renderType: Theme.textCrisp
                HoverHandler { id: artHov; cursorShape: row.t.artist ? Qt.PointingHandCursor : Qt.ArrowCursor }
                TapHandler { enabled: !!row.t.artist; onTapped: tbl.app.openArtist(row.t.artist) }
            }
            Text {
                visible: tbl.has("album")
                x: tbl.cx("album"); width: tbl.cw("album")
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: row.t.album || qsTr("Unknown album")
                color: albHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                font.underline: albHov.hovered && !!row.t.album
                elide: Text.ElideRight
                renderType: Theme.textCrisp
                HoverHandler { id: albHov; cursorShape: row.t.album ? Qt.PointingHandCursor : Qt.ArrowCursor }
                TapHandler { enabled: !!row.t.album; onTapped: tbl.app.openAlbumOf(row.t) }
            }
            Text {
                visible: tbl.has("genre")
                x: tbl.cx("genre"); width: tbl.cw("genre")
                anchors.verticalCenter: parent.verticalCenter
                text: row.t.genre || ""
                color: Theme.swaTextSoft
                font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            Repeater {
                model: ["year", "plays", "time", "format"]
                delegate: Text {
                    id: numCell
                    required property string modelData
                    visible: tbl.has(numCell.modelData)
                    x: tbl.cx(numCell.modelData); width: tbl.cw(numCell.modelData)
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    horizontalAlignment: Text.AlignRight
                    text: numCell.modelData === "year" ? (row.t.year > 0 ? String(row.t.year) : "")
                        : numCell.modelData === "plays" ? (row.t.plays > 0 ? String(row.t.plays) : "")
                        : numCell.modelData === "format" ? String(row.t.format || "").toUpperCase()
                        : (row.t.duration > 0 ? ML.fmtTime(row.t.duration) : (row.t.stream ? "LIVE" : "–:––"))
                    color: Theme.swaTextLabel
                    font.family: Theme.swaNum
                    font.pixelSize: Theme.tLabel
                    font.features: ({ "tnum": 1 })
                    renderType: Theme.textCrisp
                }
            }
            Repeater {
                model: ["added", "last", "when"]
                delegate: Text {
                    id: dCell
                    required property string modelData
                    visible: tbl.has(dCell.modelData)
                    x: tbl.cx(dCell.modelData); width: tbl.cw(dCell.modelData)
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    textFormat: Text.PlainText
                    text: dCell.modelData === "added" ? ML.dateStr(row.t.added)
                        : dCell.modelData === "last" ? ML.ago(row.t.last, tbl.app.nowTs)
                        : ML.ago(row.t._when || 0, tbl.app.nowTs)
                    color: Theme.swaTextLabel
                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                    font.pixelSize: Theme.tLabel
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
            }
            // rating: five stars, click to set, click the same star to clear
            Row {
                visible: tbl.has("rating")
                x: tbl.cx("rating")
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1
                Repeater {
                    model: 5
                    Item {
                        id: star
                        required property int index
                        width: 16; height: 16
                        readonly property bool lit: row.rating > star.index
                        MediaGlyph {
                            anchors.centerIn: parent
                            name: star.lit ? "star-fill" : "star"
                            size: 13
                            color: star.lit ? Theme.swaWeaveGlow : Theme.soften(Theme.swaTextLabel, rowHov.hovered ? 0.9 : 0.35)
                        }
                        TapHandler { onTapped: tbl.app.rate([row.t.path], row.rating === star.index + 1 ? 0 : star.index + 1) }
                    }
                }
            }
            Item {
                visible: tbl.has("loved")
                x: tbl.cx("loved"); width: tbl.cw("loved"); height: parent.height
                MediaGlyph {
                    anchors.centerIn: parent
                    visible: row.loved || rowHov.hovered
                    name: row.loved ? "heart-fill" : "heart"
                    size: 15
                    color: row.loved ? Theme.swaWeave : (loveHov.hovered ? Theme.swaTextValue : Theme.swaTextLabel)
                }
                HoverHandler { id: loveHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: tbl.app.love([row.t.path], !row.loved) }
            }

            HoverHandler { id: rowHov }
            // Out to other apps and onto rail playlists, as file links.
            Item {
                id: dragProxy
                width: 1; height: 1
                Drag.dragType: Drag.Automatic
                Drag.supportedActions: Qt.CopyAction
                Drag.proposedAction: Qt.CopyAction
                Drag.active: rowMouse.drag.active
                Drag.imageSource: row.t.art ? ML.artUrl(row.t.art) : ""
                Drag.mimeData: ({
                    "text/uri-list": (row.chosen ? tbl.selectedPaths() : [row.t.path])
                                     .filter(function (p) { return p.indexOf("://") < 0; })
                                     .map(function (p) { return "file://" + encodeURI(p); }).join("\r\n") + "\r\n",
                    "text/plain": (row.chosen ? tbl.selectedPaths() : [row.t.path]).join("\n")
                })
                Drag.onDragStarted: tbl.app.ownDrag = true
                Drag.onDragFinished: { tbl.app.ownDrag = false; dragProxy.x = 0; dragProxy.y = 0; }
            }
            MouseArea {
                id: rowMouse
                anchors.fill: parent
                z: -1
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                drag.target: dragProxy
                drag.threshold: 10
                property bool deferCollapse: false
                onPressed: function (m) {
                    tbl.takeFocus();
                    deferCollapse = false;
                    if (m.button === Qt.RightButton) {
                        var g = mapToItem(null, m.x, m.y);
                        tbl.openMenu(row.index, g.x, g.y);
                        return;
                    }
                    if (m.button === Qt.MiddleButton) { tbl.app.playNext([row.t.path]); return; }
                    if (row.chosen && !(m.modifiers & (Qt.ShiftModifier | Qt.ControlModifier))) { deferCollapse = true; tbl.cursor = row.index; }
                    else tbl.clickRow(row.index, m.modifiers);
                }
                onClicked: function (m) {
                    if (m.button === Qt.LeftButton && deferCollapse) tbl.clickRow(row.index, 0);
                }
                onDoubleClicked: function (m) { if (m.button === Qt.LeftButton) tbl.activate(row.index); }
            }
        }

        // bottom fade so the last row does not end on a hard cut under the deck
        footer: Item { width: lv.width; height: Theme.s6 }
    }

    // ── empty ───────────────────────────────────────────────────────────────
    Column {
        visible: tbl.rows.length === 0
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Theme.s8, 420)
        spacing: Theme.s4
        EmptyArt { visible: Theme.mxBleed; anchors.horizontalCenter: parent.horizontalCenter; name: "music" }       // 12-12 the empty-state picture family
        MediaGlyph { visible: !Theme.mxBleed; anchors.horizontalCenter: parent.horizontalCenter; name: "note"; size: 40; color: Theme.soften(Theme.swaIcePrime, 0.7) }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: tbl.emptyTitle
            color: Theme.swaTextValue
            font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold
            wrapMode: Text.WordWrap
            renderType: Theme.textCrisp
        }
        Text {
            visible: text.length > 0
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: tbl.emptyBody
            color: Theme.swaTextSoft
            font.family: Theme.fUi; font.pixelSize: Theme.tBody
            wrapMode: Text.WordWrap
            renderType: Theme.textCrisp
        }
        AppGhost {
            visible: tbl.emptyAction.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            mark: tbl.emptyAction
            onTapped: tbl.emptyActivated()
        }
    }
}
