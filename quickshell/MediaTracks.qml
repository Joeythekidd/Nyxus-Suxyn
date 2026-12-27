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
    property int cursor: -1              // the marked row. -1: none; -2: none, its song is gone from the queue
    readonly property bool reorderable: tbl.mode === "playlist" || tbl.mode === "queue"
    // T-0258, Up next: "big" (Now Playing) and "small" (the rail) set the artist under the title beside a larger cover, and mark
    // the song that plays on its cover. "" is the table with its columns.
    property string tier: ""
    readonly property bool tiered: tbl.tier !== ""
    readonly property int coverD: tbl.tier === "big" ? 46 : tbl.tier === "small" ? 34 : 32
    readonly property int rowH: tbl.tier === "big" ? 60 : tbl.tier === "small" ? 46 : 40
    // the song that plays stays the first row on show, unless the pointer is on the list or a row is being moved
    property bool followNow: false
    readonly property bool held: overHov.hovered || lv.dragFrom >= 0
    function showNow() {
        if (!tbl.followNow || tbl.held || !tbl.rows.length) return;
        lv.positionViewAtIndex(Math.max(0, Math.min(tbl.rows.length - 1, tbl.app.qIndex)), ListView.Beginning);
    }
    HoverHandler { id: overHov; enabled: tbl.followNow }
    onHeldChanged: if (!tbl.held) backSoon.restart(); else backSoon.stop()
    Timer { id: backSoon; interval: 4000; onTriggered: tbl.showNow() }
    Connections { target: tbl.followNow ? tbl.app : null; function onQIndexChanged() { Qt.callLater(tbl.showNow); } }
    Component.onCompleted: if (tbl.followNow) Qt.callLater(tbl.showNow)
    readonly property alias view: lv

    // ── columns ─────────────────────────────────────────────────────────────
    readonly property var fixedW: ({ grip: tbl.tiered ? 14 : 22, num: 44, art: tbl.tiered ? tbl.coverD : 40, year: 56, genre: 120, plays: 56, rating: 86,
                                     loved: tbl.tiered ? 24 : 34, added: 104, last: 104, when: 104, time: tbl.tier === "small" ? 34 : tbl.tiered ? 40 : 60, format: 58 })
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
        var small = tbl.tier === "small", pad = small ? 4 : Theme.s4, gap = small ? 8 : tbl.tiered ? 10 : Theme.s5;
        var avail = Math.max(small ? 40 : 120, lv.width - 2 * pad - gap * Math.max(0, tbl.cols.length - 1) - fixed);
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
    // a row is built with what this table shows, and no more: a window full of rows is made in one go
    readonly property var numCols: ["year", "plays", "time", "format"].filter(function (k) { return tbl.cols.indexOf(k) >= 0; })
    readonly property var dayCols: ["added", "last", "when"].filter(function (k) { return tbl.cols.indexOf(k) >= 0; })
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
        if (!ix.length && tbl.cursor >= 0 && tbl.cursor < tbl.rows.length) ix = [tbl.cursor];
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
    // A row stays when the songs change and only shows another one: a list of rows given anew (each letter of a search, each new
    // listing) would throw all rows away and build them again, some 100 ms in which the window stands still.
    ListModel { id: slots; readonly property int most: 2000 }
    readonly property int _few: tbl.rows.length > slots.most ? 0 : tbl.rows.length
    on_FewChanged: {
        var n = tbl._few, more = [];
        if (n < slots.count) slots.remove(n, slots.count - n);
        for (var i = slots.count; i < n; i++) more.push({ on: true });
        if (more.length) slots.append(more);
    }
    readonly property var none: ({ path: "", title: "" })      // what a row shows for the moment in which its song is gone and the row is not yet
    property string _keepSig: ""
    onRowsChanged: {
        if (tbl.mode === "search") Qt.callLater(lv.positionViewAtBeginning);
        var sig = tbl.mode + "|" + tbl.listName + "|" + tbl.app.viewSig;
        if (sig === tbl._keepSig) {
            var y = tbl._keepY;
            Qt.callLater(function () { if (!tbl || !tbl.showNow || !lv) return; lv.contentY = Math.min(y, Math.max(0, lv.contentHeight - lv.height)); tbl.showNow(); });
        } else if (tbl.mode !== "queue") {
            tbl.cursor = -1;
        }
        tbl._keepSig = sig;
        if (tbl.mode !== "queue" && tbl.cursor >= tbl.rows.length) tbl.cursor = tbl.rows.length - 1;
    }

    // Up Next: new rows never take the mark away (above), it goes along with its song, or Enter and Delete would act on the one
    // that stands there now. Is the song gone, no row is marked (-2) and Enter does nothing, also when another copy of it is
    // still there; comes it back in while it is still selected, it is marked again. Taken out by hand, the next one is marked.
    property string goneSong: ""
    onModeChanged: tbl.cursor = -1       // one table serves many lists: a mark in one is none in the next
    function follow(move) {
        if (tbl.mode !== "queue") return;
        if (tbl.cursor >= 0) {
            var i = tbl.cursor, at = move.at[i] ?? -1;
            if (at < 0 && move.byHand(i)) at = move.at.slice(i).find(function (x) { return x >= 0; }) ?? tbl.rows.length - 1;
            if (at < 0) tbl.goneSong = move.paths[i] || "";
            tbl.cursor = at < 0 ? -2 : at;
        }
        var back = tbl.cursor === -2 && tbl.app.sel[tbl.goneSong] ? move.cameIn(tbl.goneSong) : -1;
        if (back >= 0) tbl.cursor = back;
    }
    Connections { target: tbl.app; function onQueueMoved(move) { tbl.follow(move); } }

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
                        textFormat: Text.PlainText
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
        model: tbl.rows.length > slots.most ? tbl.rows.length : slots
        cacheBuffer: tbl.mode === "search" ? 80 : 400
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: true
        activeFocusOnTab: true
        onContentYChanged: tbl._keepY = contentY
        onActiveFocusChanged: if (activeFocus) tbl.app.curTable = tbl     // with Tab too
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
            else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                let at = tbl.cursor !== -1 ? tbl.cursor : tbl.selectedRows()[0];
                // nothing marked: the top. But not for a song of the queue that was chosen and is gone: that would break off the one that plays.
                if (at === undefined) at = tbl.mode === "queue" && Object.keys(tbl.app.sel).length ? -1 : 0;
                tbl.activate(at);
                ev.accepted = true;
            }
            else if (ev.key === Qt.Key_Delete) { ev.accepted = tbl.removeSelected(); }
            else if (ctrl && ev.key === Qt.Key_A) { tbl.selectAll(); ev.accepted = true; }
            else if (ev.key === Qt.Key_Menu && tbl.cursor >= 0 && tbl.cursor < tbl.rows.length) {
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
            required property int index
            readonly property var t: tbl.rows[row.index] || tbl.none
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

            Rectangle { visible: tbl.tiered && row.playing; anchors.fill: parent; anchors.margins: 1; radius: Theme.r1; color: Theme.soften(Theme.swaOnyx, 0.55) }
            RoseFace {
                plain: true; asRow: true; on: row.chosen
                anchors.fill: parent
                anchors.leftMargin: 2; anchors.rightMargin: 2
                radius: Theme.r1
                color: row.chosen ? Theme.soften(Theme.swaIcePrime, 0.16)
                     : (row.index % 2 && !tbl.tiered ? Theme.soften(Theme.swaWashInk, 0.025) : "transparent")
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
                Loader {
                    active: tbl.has("grip"); anchors.centerIn: parent
                    sourceComponent: Column {
                    spacing: Theme.s1
                    opacity: rowHov.hovered || gripMouse.pressed ? 0.9 : 0.35
                    Repeater { model: 3; Rectangle { width: 10; height: 1.6; radius: 0.8; color: Theme.swaTextSoft } }
                    }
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
                Loader {
                    active: row.playing && tbl.has("num"); anchors.centerIn: parent
                    visible: row.playing && !rowHov.hovered
                    sourceComponent: Row {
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
                                running: !Prefs.reducedMotion && row.playing && tbl.app.isPlaying && tbl.visible && !tbl.app.away
                                loops: Animation.Infinite
                                NumberAnimation { to: 12 - bar.index * 2; duration: 260 + bar.index * 90; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 3 + bar.index; duration: 300 + bar.index * 70; easing.type: Easing.InOutSine }
                            }
                        }
                    }
                    }
                }
                Loader {
                    active: rowHov.hovered; anchors.centerIn: parent
                    sourceComponent: MediaGlyph {
                        name: row.playing && tbl.app.isPlaying ? "pause" : "play"
                        size: 14
                        color: playHit.hovered ? Theme.swaTealInk : Theme.swaTextValue
                    }
                }
                HoverHandler { id: playHit; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: {
                        if (row.playing) tbl.app.toggle();
                        else tbl.activate(row.index);
                    }
                }
            }

            MediaCover {
                id: rowArt
                visible: tbl.has("art")
                x: tbl.cx("art") + (tbl.tiered ? 0 : 2); width: tbl.coverD; height: tbl.coverD
                anchors.verticalCenter: parent.verticalCenter
                art: tbl.has("art") ? String(row.t.art || "") : ""
                title: String(row.t.title || ""); artist: String(row.t.artist || "")
                lift: 0
                shade: tbl.tiered && (row.playing || rowHov.hovered) ? 0.5 : 0
                Loader {
                    active: tbl.tiered && (row.playing || rowHov.hovered); anchors.centerIn: parent
                    sourceComponent: MediaGlyph {
                        name: row.playing && tbl.app.isPlaying && rowHov.hovered ? "pause" : "play"
                        size: Math.round(tbl.coverD * 0.42)
                        color: Theme.swaW
                    }
                }
                TapHandler { enabled: tbl.tiered; onTapped: { if (row.playing) tbl.app.toggle(); else tbl.activate(row.index); } }
            }

            Text {
                visible: tbl.has("title")
                x: tbl.cx("title"); width: tbl.cw("title")
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: tbl.tiered ? -Math.round(tbl.coverD * 0.2) : 0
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
                visible: tbl.tiered
                x: tbl.cx("title"); width: tbl.cw("title")
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: Math.round(tbl.coverD * 0.24)
                textFormat: Text.PlainText
                text: !tbl.tiered ? "" : row.t.artist || (row.t.stream ? qsTr("Radio") : qsTr("Unknown artist"))
                color: Theme.swaT2
                font.family: Theme.fUi; font.pixelSize: tbl.tier === "big" ? Theme.tLabel : Theme.tCaption
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            Text {
                visible: tbl.has("artist")
                x: tbl.cx("artist"); width: tbl.cw("artist")
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: !tbl.has("artist") ? "" : row.t.artist || qsTr("Unknown artist")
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
                text: !tbl.has("album") ? "" : row.t.album || qsTr("Unknown album")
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
                textFormat: Text.PlainText
                text: tbl.has("genre") && row.t.genre || ""
                color: Theme.swaTextSoft
                font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            Repeater {
                model: tbl.numCols
                delegate: Text {
                    id: numCell
                    required property string modelData
                    visible: tbl.has(numCell.modelData) && !(numCell.modelData === "time" && outBox.visible)
                    x: tbl.cx(numCell.modelData); width: tbl.cw(numCell.modelData)
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    horizontalAlignment: Text.AlignRight
                    textFormat: Text.PlainText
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
                model: tbl.dayCols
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
                    model: tbl.has("rating") ? 5 : 0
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
                Loader {
                    active: tbl.has("loved") && (row.loved || rowHov.hovered); anchors.centerIn: parent
                    sourceComponent: MediaGlyph {
                        name: row.loved ? "heart-fill" : "heart"
                        size: 15
                        color: row.loved ? Theme.swaWeave : (loveHov.hovered ? Theme.swaTextValue : Theme.swaTextLabel)
                    }
                }
                HoverHandler { id: loveHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: tbl.app.love([row.t.path], !row.loved) }
            }

            // Up next: out of it with one click, where the length stands otherwise
            Item {
                id: outBox
                visible: tbl.tiered && tbl.mode === "queue" && tbl.app.viaIpc && rowHov.hovered && !row.playing
                x: tbl.cx("time") + tbl.cw("time") - width + 6; width: 30; height: parent.height
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Take out of Up Next")
                Accessible.onPressAction: tbl.app.queueRemove([row.index])
                Rectangle { anchors.centerIn: parent; width: 26; height: 26; radius: 13; antialiasing: true; color: outHov.hovered ? Theme.soften(Theme.swaOnyx, 0.8) : "transparent" }
                Loader { active: outBox.visible; anchors.centerIn: parent; sourceComponent: SetGlyph { mx: Theme.mx; name: "x"; size: 13; plain: true; color: outHov.hovered ? Theme.swaW : Theme.swaT1 } }
                HoverHandler { id: outHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.WithinBounds; onTapped: tbl.app.queueRemove([row.index]) }
            }

            HoverHandler { id: rowHov }
            // Out to other apps and onto rail playlists, as file links.
            Item {
                id: dragProxy
                width: 1; height: 1
                property var paths: []         // made when the button goes down, not for every chosen row there is
                Drag.dragType: Drag.Automatic
                Drag.supportedActions: Qt.CopyAction
                Drag.proposedAction: Qt.CopyAction
                Drag.active: rowMouse.drag.active
                Drag.imageSource: rowMouse.pressed && row.t.art ? ML.coverUrl(row.t.art) : ""
                Drag.mimeData: ({
                    "text/uri-list": dragProxy.paths.filter(function (p) { return p.indexOf("://") < 0; }).map(ML.fileUrl).join("\r\n") + "\r\n",
                    "text/plain": dragProxy.paths.join("\n")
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
                    dragProxy.paths = row.chosen ? tbl.selectedPaths() : [row.t.path];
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
            textFormat: Text.PlainText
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
            textFormat: Text.PlainText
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
