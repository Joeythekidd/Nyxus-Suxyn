pragma ComponentBehavior: Bound
// MediaHome — Home and Search (app/media 2026-11-30).
//
// HOME fits one view (LAYOUT PRINCIPLES: no dead space, no scrolling at the
// default size): what is playing or where you left off, what the library
// holds, what you played lately, what arrived lately, your playlists.
// SEARCH answers every word against title, artist, album, album artist, genre
// and year, and shows songs, the best match, albums, artists and playlists.
import Quickshell
import "files"
import QtQuick
import QtQuick.Layouts
import "MediaLib.js" as ML

Item {
    id: home
    property var app
    property string mode: "home"          // home | search
    readonly property var a: home.app

    // ── search ──
    readonly property string q: home.a.query
    // Exact hits, or, for a kind without any, those close to what was typed (and then it says so).
    readonly property var hits: home.a.finder.hits
    readonly property var near: home.a.finder.near
    readonly property var songHits: home.hits.songs
    readonly property bool albumsNear: !home.hits.albums.length
    readonly property bool artistsNear: !home.hits.artists.length
    readonly property bool listsNear: !home.hits.lists.length
    readonly property var albumHits: home.albumsNear ? home.near.albums : home.hits.albums
    readonly property var artistHits: home.artistsNear ? home.near.artists : home.hits.artists
    readonly property var listHits: home.listsNear ? home.near.lists : home.hits.lists
    // Best match: the name itself matching beats a match through another field
    // (an album found only because its ARTIST matched is not the best answer).
    function score(name) {
        var n = ML.plain(name), q = ML.plain(home.q);
        if (!q.length) return 0;
        if (n === q) return 4;
        if (n.indexOf(q) === 0) return 3;
        var words = n.split(" ");
        for (var i = 0; i < words.length; i++) if (words[i].indexOf(q) === 0) return 2;
        return n.indexOf(q) >= 0 ? 1.5 : 1;
    }
    readonly property bool tight: home.width < 900             // half a screen: the songs keep the room for their titles
    readonly property int sideW: Math.round(home.tight ? home.width * 0.3 : 330 * home.a.ui)
    readonly property var songCols: home.tight ? ["art", "title", "artist", "loved", "time"] : ["num", "art", "title", "artist", "album", "loved", "time"]
    readonly property bool bestNear: home.artistsNear && home.albumsNear
    readonly property var best: {
        var top = null, s = 0, i;
        if (home.bestNear) return home.artistHits.length ? { kind: "artist", it: home.artistHits[0] } : home.albumHits.length ? { kind: "album", it: home.albumHits[0] } : null;
        function look(rows, near, kind, more) {
            for (i = 0; !near && i < rows.length; i++) {
                var k = rows[i]._kind || kind, v = home.score(ML.shownName(rows[i], k));      // found through another field alone, it is an answer, but not the best one
                if (v > 0 && v + more > s) { s = v + more; top = { kind: k, it: rows[i] }; }
            }
        }
        look(home.artistHits, home.artistsNear, "artist", 0.2);
        look(home.listHits, home.listsNear, "playlist", 0.1);
        look(home.albumHits, home.albumsNear, "album", 0);
        return top;
    }
    // beside the songs: the albums, artists and lists that answer, each kind under its heading
    readonly property var sideRows: {
        var out = [];
        function add(rows, kind, near, name, count) {
            if (!rows.length) return;
            out.push({ cap: near ? name : count });
            for (var i = 0; i < rows.length; i++) out.push(rows[i]._kind ? rows[i] : Object.assign({ _kind: kind }, rows[i]));
        }
        add(home.albumHits, "album", home.albumsNear, qsTr("Albums · close to what you typed"), qsTr("Albums · %1").arg(home.albumHits.length));
        add(home.artistHits, "artist", home.artistsNear, qsTr("Artists · close to what you typed"), qsTr("Artists · %1").arg(home.artistHits.length));
        add(home.listHits, "playlist", home.listsNear, qsTr("Playlists & genres · close to what you typed"), qsTr("Playlists & genres · %1").arg(home.listHits.length));
        return out;
    }
    // no length is known yet: that is not "0 hours"; some are still to be read: at least so many
    readonly property string hours: {
        var l = home.a.lib, s = l.totalSec || 0;
        if (!s) return l.trackCount ? "–" : "0";
        return Math.max(0.1, Math.round(s / 360) / 10) + ((l.pending || 0) > 0 ? "+" : "");
    }
    // the artists you play most; before anything was played, those with the most songs
    readonly property var topArtists: home.mode !== "home" ? [] : (home.a.lib.artists || []).slice()
        .sort(function (x, y) { return (y.plays || 0) - (x.plays || 0) || (y.count || 0) - (x.count || 0); }).slice(0, 12)

    component Cap: Text {
        textFormat: Text.PlainText
        color: Theme.swaTextLabel
        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; font.letterSpacing: 1.2
        font.capitalization: Font.AllUppercase
        renderType: Theme.textCrisp
    }
    component HeroTime: Text {
        textFormat: Text.PlainText
        color: Theme.swaTextLabel
        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
        renderType: Theme.textCrisp
    }
    component Chip: Item {
        id: chip
        property var it
        property string k: chip.it && chip.it._kind ? chip.it._kind : "playlist"
        property bool chosen: false          // the keyboard stands on it
        readonly property string sub: {
            var it = chip.it;
            if (!it) return "";
            if (chip.k === "album") return (it.artist || qsTr("Unknown artist")) + (it.year ? "  ·  " + it.year : "");
            var n = it.count === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(ML.count(it.count || 0));
            return (chip.k === "smart" ? qsTr("Smart · ") : chip.k === "mix" ? qsTr("Mix · ") : chip.k === "genre" ? qsTr("Genre · ") : "") + n;
        }
        Accessible.role: Accessible.Button
        Accessible.name: chip.it ? ML.shownName(chip.it, chip.k) + ", " + chip.sub : ""
        Accessible.onPressAction: home.a.openCollection(chip.k, chip.it)
        implicitWidth: 220; implicitHeight: 56
        SwaSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 1; ground: Theme.swaElevated }
        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: chipHov.hovered; pressed: chipTap.pressed }
        FocusRing { anchors.fill: parent; radius: Theme.r2; active: chip.chosen }
        Row {
            anchors.fill: parent; anchors.margins: Theme.s3
            spacing: Theme.s4
            MediaCover {
                width: 40; height: 40
                anchors.verticalCenter: parent.verticalCenter
                art: chip.it ? (ML.arts(chip.it.art)[0] || "") : ""
                title: chip.it ? ML.shownName(chip.it, chip.k) : ""
                round: chip.k === "artist"
                lift: 0
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: chip.width - 40 - 3 * Theme.s3 - Theme.s4
                Text { width: parent.width; textFormat: Text.PlainText; text: chip.it ? ML.shownName(chip.it, chip.k) : ""; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; elide: Text.ElideRight; renderType: Theme.textCrisp }
                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: chip.sub
                    color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; elide: Text.ElideRight; renderType: Theme.textCrisp
                }
            }
        }
        HoverHandler { id: chipHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: chipTap; onTapped: home.a.openCollection(chip.k, chip.it); onDoubleTapped: home.a.playCollection(chip.k, chip.it, false) }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: function (ep) { var g = chip.mapToItem(null, ep.position.x, ep.position.y); home.a.collectionMenu(chip.k, chip.it, g.x, g.y); } }
    }

    readonly property bool lists: home.height >= 450       // in a very low window they stay in the rail only, instead of going under the player
    // Albums, artists, playlists as rows, with small headings between them where the rows carry one ({ cap }). It ends with a whole row.
    component Rows: Item {
        id: rowsBox
        property var rows: []
        ListModel { id: rowsKept }           // the rows stay and only show another thing (as in MediaTracks)
        readonly property int _n: rowsBox.rows.length
        on_NChanged: {
            if (rowsBox._n < rowsKept.count) rowsKept.remove(rowsBox._n, rowsKept.count - rowsBox._n);
            for (var i = rowsKept.count; i < rowsBox._n; i++) rowsKept.append({ on: true });
        }
        onRowsChanged: { rowsView.currentIndex = -1; if (rowsBox.heads) Qt.callLater(rowsView.positionViewAtBeginning); }
        property bool heads: false           // rows of two heights: the end is not rounded
        ListView {
            id: rowsView
            readonly property int one: 56 + spacing
            model: rowsKept
            cacheBuffer: 60
            width: parent.width
            height: rowsBox.heads ? parent.height : Math.max(56, Math.floor((parent.height + spacing) / one) * one - spacing)
            clip: true; spacing: Theme.s3
            boundsBehavior: Flickable.StopAtBounds
            snapMode: rowsBox.heads ? ListView.NoSnap : ListView.SnapToItem
            activeFocusOnTab: count > 0
            currentIndex: -1
            onActiveFocusChanged: if (activeFocus && currentIndex < 0) walk(1)
            function walk(by) {
                var i = currentIndex + by;
                while (i >= 0 && i < count && rowsBox.rows[i].cap) i += by;
                if (i >= 0 && i < count) { currentIndex = i; positionViewAtIndex(i, ListView.Contain); }
            }
            Keys.onUpPressed: walk(-1)
            Keys.onDownPressed: walk(1)
            Keys.onReturnPressed: { var it = rowsBox.rows[currentIndex]; if (it) home.a.openCollection(it._kind, it); }
            Keys.onEnterPressed: { var it = rowsBox.rows[currentIndex]; if (it) home.a.openCollection(it._kind, it); }
            delegate: Item {
                id: slot
                required property int index
                readonly property var modelData: rowsBox.rows[slot.index] || ({ cap: "" })
                readonly property bool head: slot.modelData.cap !== undefined
                width: ListView.view.width; height: slot.head ? 30 : 56
                Cap { visible: slot.head; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s1; width: parent.width; elide: Text.ElideRight; text: slot.head ? slot.modelData.cap : "" }
                Chip { anchors.fill: parent; visible: !slot.head; it: slot.head ? null : slot.modelData; chosen: rowsView.activeFocus && rowsView.currentIndex === slot.index }
            }
        }
        MediaBar { visible: room > 1; view: rowsView }
    }

    // ══ HOME ════════════════════════════════════════════════════════════════
    Item {
        anchors.fill: parent
        visible: home.mode === "home"

        ColumnLayout {
            anchors.fill: parent
            spacing: Theme.s5

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s7

                // ── left: now / resume, figures, playlists ──
                ColumnLayout {
                    Layout.preferredWidth: Math.round(310 * home.a.ui)
                    Layout.maximumWidth: Math.round(310 * home.a.ui)
                    Layout.fillHeight: true
                    spacing: Theme.s5

                    Item {
                        id: nowCard
                        readonly property int timeW: home.a.lenSec >= 3600 ? 56 : 42     // room for "1:02:45" / "12:45"
                        Layout.fillWidth: true
                        Layout.preferredHeight: 196 + nowPlate.inset
                        // T-0147: the page's centre-piece. One sheet of the window's glass a step deeper, the record on
                        // it in its own colour: the cover's light is read from the cover and lies in the glass under it.
                        // A library with nothing in it says so here first, and what to do about it.
                        readonly property bool bare: home.a.loaded && !home.a.tracks.length && !home.a.viaIpc && !home.a.otherSource && !home.a.hasSession
                        readonly property string kicker: home.a.viaIpc ? (home.a.isPlaying ? qsTr("NOW PLAYING") : qsTr("PAUSED"))
                                        : home.a.otherSource ? qsTr("PLAYING IN %1").arg(MediaSource.sourceLabel.toUpperCase())
                                        : home.a.hasSession ? qsTr("PICK UP WHERE YOU LEFT OFF") : nowCard.bare ? qsTr("NOTHING TO PLAY") : qsTr("READY WHEN YOU ARE")
                        readonly property string bareWhere: {
                            var f = home.a.lib.folderCfg || [];
                            if (f.length !== 1) return "";
                            var parts = String(f[0]).split("/").filter(function (x) { return x.length > 0; });
                            return parts.length ? parts[parts.length - 1] : "";
                        }
                        OwnKit.Plate { id: nowPlate; anchors.fill: parent; radius: Theme.r3; lit: heroHov.hovered; title: nowCard.kicker }
                        HoverHandler { id: heroHov }
                        Row {
                            id: nowTop
                            x: Theme.s5; y: Theme.s5 + nowPlate.inset
                            width: parent.width - 2 * Theme.s5
                            spacing: Theme.s5
                            MediaCover {
                                id: heroCover
                                width: 104; height: 104
                                scale: heroTap.pressed ? 0.985 : artHov.hovered ? 1.04 : 1
                                Behavior on scale { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                                art: home.a.artNow
                                title: home.a.shownAlbum.length ? home.a.shownAlbum : home.a.shownTitle
                                artist: home.a.shownSub
                                words: false
                                hold: true
                                HoverHandler { id: artHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { id: heroTap; onTapped: home.a.go("now") }
                            }
                            Column {
                                width: parent.width - 104 - Theme.s5
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.s2
                                Text {
                                    visible: !Theme.mxBleed          // on the black glass it stands in the frame's line
                                    textFormat: Text.PlainText
                                    text: nowCard.kicker
                                    color: home.a.isPlaying ? Theme.swaWeaveGlow : Theme.swaTextLabel
                                    font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; font.weight: Font.DemiBold; font.letterSpacing: 1.2
                                    width: parent.width; elide: Text.ElideRight
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    width: parent.width
                                    textFormat: Text.PlainText
                                    text: home.a.shownTitle.length ? home.a.shownTitle : nowCard.bare ? qsTr("No music found") : qsTr("Nothing playing")
                                    color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold
                                    lineHeight: 0.96
                                    elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.WordWrap
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    width: parent.width
                                    textFormat: Text.PlainText
                                    text: home.a.shownSub.length ? home.a.shownSub : home.a.tracks.length ? qsTr("Shuffle the library or pick an album")
                                        : !nowCard.bare ? qsTr("Add a music folder to begin")
                                        : nowCard.bareWhere.length ? qsTr("No songs in %1. Add the folder that holds your music.").arg(nowCard.bareWhere)
                                        : qsTr("No songs in your music folders. Add the folder that holds your music.")
                                    color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                    wrapMode: home.a.shownTitle.length ? Text.NoWrap : Text.WordWrap; maximumLineCount: nowCard.bare ? 3 : home.a.shownTitle.length ? 1 : 2
                                    elide: Text.ElideRight; renderType: Theme.textCrisp
                                }
                            }
                        }
                        // idle: the last thing you listened to, to pick it back up
                        Item {
                            id: lastRow
                            readonly property var last: (!home.a.viaIpc && !home.a.otherSource && !home.a.hasSession && home.a.historyRows.length) ? home.a.historyRows[0] : null
                            visible: lastRow.last !== null
                            x: Theme.s5; y: nowTop.y + 104 + Theme.s4
                            width: parent.width - 2 * Theme.s5; height: 30
                            RoseFace { plain: true; asRow: true; pressed: rfTap1.pressed; hot: lastHov.hovered; anchors.fill: parent; radius: Theme.r1; color: lastHov.hovered ? Theme.soften(Theme.swaWashInk, 0.06) : "transparent" }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width
                                textFormat: Text.PlainText
                                leftPadding: 14 + Theme.s4
                                text: lastRow.last ? qsTr("Last played  ·  %1 — %2  ·  %3").arg(lastRow.last.title).arg(lastRow.last.artist || qsTr("Unknown artist")).arg(ML.ago(lastRow.last._when, home.a.nowTs)) : ""
                                color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; elide: Text.ElideRight; renderType: Theme.textCrisp
                            }
                            // the row is a way back in, so it wears the mark for it
                            MediaGlyph {
                                x: Theme.s1 + (lastHov.hovered ? 2 : 0)
                                Behavior on x { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                                anchors.verticalCenter: parent.verticalCenter
                                name: "play"; size: 12; color: lastHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft
                            }
                            HoverHandler { id: lastHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: rfTap1; onTapped: home.a.playRows(home.a.historyRows, 0, qsTr("Recently played")) }
                        }
                        // progress: how far in, the line, how long
                        HeroTime { id: t0; visible: home.a.lenSec > 0; x: Theme.s5; y: nowTop.y + 104 + Theme.s4 + 1.5 - height / 2; text: ML.fmtTime(home.a.posSec) }
                        HeroTime { visible: home.a.lenSec > 0; x: parent.width - Theme.s5 - width; y: t0.y; text: ML.fmtTime(home.a.lenSec) }
                        MbBar {
                            visible: Theme.mxBleed && home.a.lenSec > 0
                            x: Theme.s5 + nowCard.timeW; y: nowTop.y + 104 + Theme.s4
                            width: parent.width - 2 * x; height: 3
                            value: home.a.progress
                        }
                        Rectangle {
                            visible: !Theme.mxBleed && home.a.lenSec > 0
                            x: Theme.s5 + nowCard.timeW; y: nowTop.y + 104 + Theme.s4
                            width: parent.width - 2 * x; height: 3; radius: 1.5
                            color: Theme.swaShelfDeep
                            Rectangle { width: parent.width * home.a.progress; height: parent.height; radius: 1.5; color: Theme.swaIcePrime }
                        }
                        Row {
                            x: Theme.s5
                            anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s4
                            spacing: Theme.s3
                            AppGhost { visible: nowCard.bare; icon: "plus"; mark: qsTr("Add a music folder…"); compact: true; onTapped: home.a.addLibraryFolder() }
                            AppGhost {
                                visible: !nowCard.bare
                                icon: home.a.isPlaying ? "pause" : "play"
                                mark: home.a.isPlaying ? qsTr("Pause") : (home.a.hasSession ? qsTr("Resume") : (home.a.viaIpc || home.a.otherSource ? qsTr("Play") : qsTr("Shuffle all")))
                                compact: true
                                onTapped: home.a.toggle()
                            }
                            AppGhost { visible: home.a.viaIpc; icon: "next"; mark: qsTr("Next"); compact: true; onTapped: home.a.next() }
                            AppGhost { visible: home.a.viaIpc || home.a.hasSession; icon: "list"; mark: qsTr("Up Next · %1").arg(home.a.upNext.length); compact: true; onTapped: home.a.go("queue") }
                        }
                    }

                    // the figures
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: !home.lists
                        Layout.preferredHeight: figGrid.implicitHeight + (figFrame.on ? figFrame.inset + Theme.s4 : 0)
                        BoardFrame { id: figFrame; anchors.fill: parent; pool: false; title: qsTr("Your library") }
                        GridLayout {
                            id: figGrid
                            y: figFrame.on ? figFrame.inset : 0
                            anchors.left: parent.left; anchors.right: parent.right
                            anchors.leftMargin: figFrame.on ? Theme.s3 : 0; anchors.rightMargin: anchors.leftMargin
                            columns: 3
                            rowSpacing: Theme.s3; columnSpacing: Theme.s3
                            Repeater {
                                model: [
                                    { k: qsTr("Songs"), v: String(home.a.lib.trackCount || 0), go: "songs" },
                                    { k: qsTr("Albums"), v: String(home.a.lib.albumCount || 0), go: "albums" },
                                    { k: qsTr("Artists"), v: String(home.a.lib.artistCount || 0), go: "artists" },
                                    { k: qsTr("Liked"), v: String(home.a.lovedRows.length), go: "loved" },
                                    { k: qsTr("Plays"), v: String(home.a.lib.playsTotal || 0), go: "history" },
                                    { k: qsTr("Hours"), v: home.hours, go: "songs" }
                                ]
                                delegate: Item {
                                    id: fig
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 58
                                    SwaSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 1; ground: Theme.swaElevated }
                                    HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: figHov.hovered; pressed: figTap.pressed }
                                    Column {
                                        anchors.left: parent.left; anchors.leftMargin: Theme.s4
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.verticalCenterOffset: figTap.pressed ? 0 : figHov.hovered ? -2 : 0
                                        Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                                        spacing: 1
                                        Text { textFormat: Text.PlainText; text: fig.modelData.k; color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; font.capitalization: Font.AllUppercase; font.letterSpacing: 1; renderType: Theme.textCrisp }
                                        Text { textFormat: Text.PlainText; text: fig.modelData.v; color: Theme.swaTextValue; font.family: Theme.swaNum; font.pixelSize: Theme.tTitle; font.weight: Theme.swaHeroW(Font.DemiBold); font.features: ({ "tnum": 1 }); renderType: Theme.textCrisp }
                                    }
                                    HoverHandler { id: figHov; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { id: figTap; onTapped: home.a.go(fig.modelData.go) }
                                }
                            }
                        }
                    }

                    RowLayout {
                        visible: home.lists
                        Layout.fillWidth: true
                        spacing: 0
                        Cap { text: qsTr("Your playlists & mixes") }
                        BoardRule { Layout.fillWidth: true }
                    }
                    Rows {
                        visible: home.lists
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        rows: {
                            var out = [], i;
                            var pl = home.a.lib.playlists || [], sm = home.a.lib.smart || [], mx = home.a.lib.autoMixesList || [];
                            for (i = 0; i < pl.length; i++) out.push(Object.assign({ _kind: "playlist" }, pl[i]));
                            for (i = 0; i < sm.length; i++) out.push(Object.assign({ _kind: "smart" }, sm[i]));
                            for (i = 0; i < mx.length; i++) out.push(Object.assign({ _kind: "mix" }, mx[i]));
                            return out;
                        }
                    }
                }

                // ── right: shelves ──
                ColumnLayout {
                    id: shelves
                    // T-0258: a tall window has room for a third row; two rows with bands of nothing between them is no use of it
                    readonly property int tile: Math.round(Math.min(240, Math.max(96, Math.min(shelf1.height, shelf2.height, shelves.three ? shelf3.height : 999) - 62 - Theme.s2)))     // one size in every row
                    readonly property bool three: height >= 720 && home.topArtists.length > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s3
                    RowLayout {
                        Layout.fillWidth: true
                        Cap { text: home.a.recentlyPlayedAlbums.length ? qsTr("Recently played") : qsTr("Albums") }
                        BoardRule { Layout.fillWidth: true; fade: home.a.historyRows.length === 0 }
                        Text {
                            text: qsTr("See all")
                            visible: home.a.historyRows.length > 0
                            color: seeHov.hovered ? Theme.swaTextValue : Theme.swaTealInk; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
                            HoverHandler { id: seeHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: home.a.go("history") }
                        }
                    }
                    MediaGrid {
                        id: shelf1
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 150
                        app: home.a; kind: "album"; singleRow: true
                        tile: shelves.tile
                        items: home.a.recentlyPlayedAlbums.length ? home.a.recentlyPlayedAlbums : (home.a.lib.albums || []).filter(function (x) { return x.title !== "Unknown album"; }).slice(0, 12)      // nothing played yet: the library's own order, next to what is new
                        emptyTitle: qsTr("Nothing played yet")
                        emptyBody: qsTr("Albums you listen to land here.")
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Cap { text: qsTr("Recently added") }
                        BoardRule { Layout.fillWidth: true; fade: false }
                        Text {
                            text: qsTr("See all")
                            color: seeHov2.hovered ? Theme.swaTextValue : Theme.swaTealInk; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
                            HoverHandler { id: seeHov2; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: home.a.go("recent") }
                        }
                    }
                    MediaGrid {
                        id: shelf2
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 150
                        app: home.a; kind: "album"; singleRow: true
                        tile: shelves.tile
                        items: (home.a.lib.albums || []).slice().sort(function (x, y) { return (y.added || 0) - (x.added || 0); }).slice(0, 12)
                        emptyTitle: qsTr("Your library is empty")
                        emptyBody: qsTr("Add a folder from the + button, or drop music on this window.")
                    }
                    RowLayout {
                        visible: shelves.three
                        Layout.fillWidth: true
                        Cap { text: home.topArtists.length && home.topArtists[0].plays > 0 ? qsTr("Top artists") : qsTr("Artists") }
                        BoardRule { Layout.fillWidth: true; fade: false }
                        Text {
                            text: qsTr("See all")
                            color: seeHov3.hovered ? Theme.swaTextValue : Theme.swaTealInk; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
                            HoverHandler { id: seeHov3; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: home.a.go("artists") }
                        }
                    }
                    MediaGrid {
                        id: shelf3
                        visible: shelves.three
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 150
                        app: home.a; kind: "artist"; singleRow: true
                        tile: shelves.tile
                        items: shelves.three ? home.topArtists : []
                    }
                }
            }
        }
    }

    // ══ SEARCH ══════════════════════════════════════════════════════════════
    Item {
        anchors.fill: parent
        visible: home.mode === "search"
        RowLayout {
            anchors.fill: parent
            spacing: Theme.s7
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s3
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        textFormat: Text.PlainText
                        text: qsTr("“%1”").arg(home.q)
                        color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold
                        elide: Text.ElideRight; Layout.maximumWidth: 360; renderType: Theme.textCrisp
                    }
                    Text {
                        textFormat: Text.PlainText
                        text: home.songHits.length >= 300 ? qsTr("300+ songs") : home.songHits.length === 1 ? qsTr("1 song") : home.songHits.length ? qsTr("%1 songs").arg(home.songHits.length)
                            : home.a.finder.busy ? "" : home.near.songs.length ? qsTr("No exact match") : ""
                        color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp
                    }
                    Item { Layout.fillWidth: true }
                    AppGhost { visible: home.songHits.length > 0; icon: "play"; mark: qsTr("Play results"); compact: true; onTapped: home.a.playRows(home.songHits, 0, "") }
                    AppGhost { visible: home.songHits.length > 0; icon: "plus"; mark: qsTr("Save as playlist"); compact: true
                               onTapped: home.a.sheetsRef().askName(qsTr("Save results as a playlist"), home.q, function (nm) { home.a.plCreate(nm, home.songHits.map(function (t) { return t.path; }), true); }) }
                }
                MediaTracks {
                    id: exact
                    // few exact hits: the table is as tall as they are, and what is close to the words stands under it
                    readonly property bool few: home.near.songs.length > 0
                    visible: !exact.few || home.songHits.length > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: !exact.few
                    Layout.preferredHeight: exact.few ? 32 + exact.rowH * home.songHits.length + Theme.s3 : -1
                    app: home.a
                    mode: "search"
                    rows: home.songHits
                    cols: home.songCols
                    sortable: false
                    emptyTitle: home.a.finder.busy ? "" : qsTr("No songs match")
                    emptyBody: home.a.finder.busy ? "" : qsTr("Every word is looked for in the title, artist, album, genre and year.")
                }
                Cap { visible: exact.few; text: qsTr("Close to what you typed"); Layout.topMargin: home.songHits.length ? Theme.s5 : 0 }
                MediaTracks {
                    visible: exact.few
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    app: home.a
                    mode: "search"
                    rows: home.near.songs
                    showHeader: home.songHits.length === 0
                    cols: home.songCols
                    sortable: false
                }
            }
            ColumnLayout {
                visible: home.best !== null || home.sideRows.length > 0      // songs alone take the whole width
                Layout.preferredWidth: home.sideW
                Layout.maximumWidth: home.sideW
                Layout.fillHeight: true
                spacing: Theme.s3
                Cap { text: home.bestNear ? qsTr("Close to what you typed") : qsTr("Best match"); visible: home.best !== null }
                Item {
                    visible: home.best !== null
                    Layout.fillWidth: true
                    Layout.preferredHeight: 120
                    SwaSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 2; ground: Theme.swaElevated }
                    HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r3; hovered: bestHov.hovered }
                    Row {
                        anchors.fill: parent; anchors.margins: Theme.s4
                        spacing: Theme.s5
                        MediaArt { bleed: Theme.mxBleed
                            width: 88; height: 88
                            anchors.verticalCenter: parent.verticalCenter
                            art: home.best ? (ML.arts(home.best.it.art)[0] || "") : ""
                            seed: home.best ? ML.shownName(home.best.it, home.best.kind) : ""
                            radius: home.best && home.best.kind === "artist" ? 44 : Theme.r2
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 88 - Theme.s5
                            spacing: Theme.s1
                            Text { textFormat: Text.PlainText; text: home.best ? ({ artist: qsTr("ARTIST"), album: qsTr("ALBUM"), genre: qsTr("GENRE"), mix: qsTr("MIX"), smart: qsTr("SMART PLAYLIST") })[home.best.kind] || qsTr("PLAYLIST") : ""; color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; font.letterSpacing: 1.2; renderType: Theme.textCrisp }
                            Text { width: parent.width; textFormat: Text.PlainText; text: home.best ? ML.shownName(home.best.it, home.best.kind) : ""; color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold; elide: Text.ElideRight; renderType: Theme.textCrisp }
                            Text { width: parent.width; textFormat: Text.PlainText; text: home.best ? (home.best.kind === "album" ? home.best.it.artist : home.best.it.count === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(ML.count(home.best.it.count || 0))) : ""; color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; elide: Text.ElideRight; renderType: Theme.textCrisp }
                        }
                    }
                    HoverHandler { id: bestHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: home.a.openCollection(home.best.kind, home.best.it); onDoubleTapped: home.a.playCollection(home.best.kind, home.best.it, false) }
                }
                Rows {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    heads: true
                    rows: home.sideRows
                }
            }
        }
    }
}
