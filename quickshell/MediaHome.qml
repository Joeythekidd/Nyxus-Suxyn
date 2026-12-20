pragma ComponentBehavior: Bound
// MediaHome — Home and Search (app/media 2026-11-30).
//
// HOME fits one view (LAYOUT PRINCIPLES: no dead space, no scrolling at the
// default size): what is playing or where you left off, what the library
// holds, what you played lately, what arrived lately, your playlists.
// SEARCH answers every word against title, artist, album, album artist, genre
// and year, and shows songs, the best match, albums, artists and playlists.
import Quickshell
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
    readonly property var firstSongs: home.mode === "search" ? home.songHits : []
    readonly property var songHits: {
        if (home.mode !== "search" || !home.q.trim().length) return [];
        var out = [], t = home.a.tracks;
        for (var i = 0; i < t.length && out.length < 300; i++) if (ML.matches(t[i], home.q)) out.push(t[i]);
        return out;
    }
    readonly property var albumHits: home.mode !== "search" ? [] : (home.a.lib.albums || []).filter(function (x) { return ML.matchText(x.title + " " + x.artist + " " + (x.year || ""), home.q); }).slice(0, 24)
    readonly property var artistHits: home.mode !== "search" ? [] : (home.a.lib.artists || []).filter(function (x) { return ML.matchText(x.name + " " + x.genre, home.q); }).slice(0, 24)
    readonly property var listHits: {
        if (home.mode !== "search") return [];
        var out = [], all = home.a.allPlaylists.concat(home.a.lib.autoMixesList || []);
        for (var i = 0; i < all.length; i++) if (ML.matchText(all[i].name, home.q))
            out.push(Object.assign({ _kind: all[i].rules !== undefined ? "smart" : (all[i].auto ? "mix" : "playlist") }, all[i]));
        var g = home.a.lib.genres || [];
        for (var k = 0; k < g.length; k++) if (ML.matchText(g[k].name, home.q)) out.push(Object.assign({ _kind: "genre" }, g[k]));
        return out.slice(0, 24);
    }
    // Best match: the name itself matching beats a match through another field
    // (an album found only because its ARTIST matched is not the best answer).
    function score(name) {
        var n = ML.fold(name), q = ML.fold(home.q.trim());
        if (!q.length) return 0;
        if (n === q) return 4;
        if (n.indexOf(q) === 0) return 3;
        var words = n.split(/[^a-z0-9]+/);
        for (var i = 0; i < words.length; i++) if (words[i].indexOf(q) === 0) return 2;
        return n.indexOf(q) >= 0 ? 1.5 : 1;
    }
    readonly property var best: {
        var top = null, s = 0, i;
        for (i = 0; i < home.artistHits.length; i++) { var sa = home.score(home.artistHits[i].name) + 0.1; if (sa > s) { s = sa; top = { kind: "artist", it: home.artistHits[i] }; } }
        for (i = 0; i < home.albumHits.length; i++) { var sb = home.score(home.albumHits[i].title); if (sb > s) { s = sb; top = { kind: "album", it: home.albumHits[i] }; } }
        return top;
    }

    readonly property string greeting: {
        var h = new Date(home.a.nowTs * 1000).getHours();
        return h < 5 ? qsTr("Late night") : h < 12 ? qsTr("Good morning") : h < 18 ? qsTr("Good afternoon") : qsTr("Good evening");
    }

    component Cap: Text {
        color: Theme.swaTextLabel
        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; font.letterSpacing: 1.2
        font.capitalization: Font.AllUppercase
        renderType: Theme.textCrisp
    }
    component Chip: Item {
        id: chip
        property var it
        property string k: chip.it && chip.it._kind ? chip.it._kind : "playlist"
        implicitWidth: 220; implicitHeight: 56
        SwaSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 1; ground: Theme.swaElevated }
        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: chipHov.hovered; pressed: chipTap.pressed }
        Row {
            anchors.fill: parent; anchors.margins: Theme.s3
            spacing: Theme.s4
            MediaArt { bleed: Theme.mxBleed
                width: 40; height: 40
                anchors.verticalCenter: parent.verticalCenter
                art: chip.it ? (ML.arts(chip.it.art)[0] || "") : ""
                seed: chip.it ? chip.it.name : ""
                radius: Theme.r1
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: chip.width - 40 - 3 * Theme.s3 - Theme.s4
                Text { width: parent.width; textFormat: Text.PlainText; text: chip.it ? chip.it.name : ""; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; elide: Text.ElideRight; renderType: Theme.textCrisp }
                Text {
                    width: parent.width
                    text: chip.it ? ((chip.k === "smart" ? qsTr("Smart · ") : chip.k === "mix" ? qsTr("Mix · ") : chip.k === "genre" ? qsTr("Genre · ") : "") + qsTr("%1 songs").arg(chip.it.count)) : ""
                    color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; elide: Text.ElideRight; renderType: Theme.textCrisp
                }
            }
        }
        HoverHandler { id: chipHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: chipTap; onTapped: home.a.openCollection(chip.k, chip.it); onDoubleTapped: home.a.playCollection(chip.k, chip.it, false) }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: function (ep) { var g = chip.mapToItem(null, ep.position.x, ep.position.y); home.a.collectionMenu(chip.k, chip.it, g.x, g.y); } }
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
                ColumnLayout {
                    spacing: 2
                    Text { text: home.greeting; color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Math.round(Theme.tDisplay * home.a.ui); font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                    Text {
                        text: home.a.loaded ? qsTr("%1 songs · %2 albums · %3 artists · %4 of music").arg(home.a.lib.trackCount || 0).arg(home.a.lib.albumCount || 0)
                                              .arg(home.a.lib.artistCount || 0).arg(ML.fmtLong(home.a.lib.totalSec || 0)) : ""
                        color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp
                    }
                }
                Item { Layout.fillWidth: true }
                Text {
                    visible: home.a.enriching || (home.a.lib.pending || 0) > 0
                    text: qsTr("Reading song lengths in the background…")
                    color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
                }
            }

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
                        Layout.fillWidth: true
                        Layout.preferredHeight: 196
                        SwaSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 2; floorOn: true; ground: Theme.swaElevated }
                        Row {
                            id: nowTop
                            x: Theme.s5; y: Theme.s5
                            width: parent.width - 2 * Theme.s5
                            spacing: Theme.s5
                            MediaArt { bleed: Theme.mxBleed
                                width: 104; height: 104
                                art: home.a.artNow
                                seed: home.a.shownAlbum.length ? home.a.shownAlbum : (home.a.shownTitle || "nyxus")
                                glow: home.a.isPlaying
                                TapHandler { onTapped: home.a.go("now") }
                            }
                            Column {
                                width: parent.width - 104 - Theme.s5
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.s1
                                Text {
                                    text: home.a.viaIpc ? (home.a.isPlaying ? qsTr("NOW PLAYING") : qsTr("PAUSED"))
                                        : home.a.otherSource ? qsTr("PLAYING IN %1").arg(MediaSource.sourceLabel.toUpperCase())
                                        : home.a.hasSession ? qsTr("PICK UP WHERE YOU LEFT OFF") : qsTr("READY WHEN YOU ARE")
                                    color: home.a.isPlaying ? Theme.swaWeaveGlow : Theme.swaTextLabel
                                    font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; font.weight: Font.DemiBold; font.letterSpacing: 1.2
                                    width: parent.width; elide: Text.ElideRight
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    width: parent.width
                                    text: home.a.shownTitle.length ? home.a.shownTitle : qsTr("Nothing playing")
                                    color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.tHead + 2; font.weight: Font.DemiBold
                                    elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.WordWrap
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    width: parent.width
                                    text: home.a.shownSub.length ? home.a.shownSub : (home.a.tracks.length ? qsTr("Shuffle the library or pick an album") : qsTr("Add a music folder to begin"))
                                    color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody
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
                                text: lastRow.last ? qsTr("Last played  ·  %1 — %2  ·  %3").arg(lastRow.last.title).arg(lastRow.last.artist || qsTr("Unknown artist")).arg(ML.ago(lastRow.last._when, home.a.nowTs)) : ""
                                color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; elide: Text.ElideRight; renderType: Theme.textCrisp
                            }
                            HoverHandler { id: lastHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: rfTap1; onTapped: home.a.playRows(home.a.historyRows, 0, qsTr("Recently played")) }
                        }
                        // progress
                        MbBar {
                            visible: Theme.mxBleed && home.a.lenSec > 0
                            x: Theme.s5; y: nowTop.y + 104 + Theme.s4
                            width: parent.width - 2 * Theme.s5; height: 3
                            value: home.a.progress
                        }
                        Rectangle {
                            visible: !Theme.mxBleed && home.a.lenSec > 0
                            x: Theme.s5; y: nowTop.y + 104 + Theme.s4
                            width: parent.width - 2 * Theme.s5; height: 3; radius: 1.5
                            color: Theme.swaShelfDeep
                            Rectangle { width: parent.width * home.a.progress; height: parent.height; radius: 1.5; color: Theme.swaIcePrime }
                        }
                        Row {
                            x: Theme.s5
                            anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s4
                            spacing: Theme.s3
                            AppGhost {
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
                        Layout.preferredHeight: figGrid.implicitHeight
                        GridLayout {
                            id: figGrid
                            anchors.left: parent.left; anchors.right: parent.right
                            columns: 3
                            rowSpacing: Theme.s3; columnSpacing: Theme.s3
                            Repeater {
                                model: [
                                    { k: qsTr("Songs"), v: String(home.a.lib.trackCount || 0), go: "songs" },
                                    { k: qsTr("Albums"), v: String(home.a.lib.albumCount || 0), go: "albums" },
                                    { k: qsTr("Artists"), v: String(home.a.lib.artistCount || 0), go: "artists" },
                                    { k: qsTr("Loved"), v: String(home.a.lovedRows.length), go: "loved" },
                                    { k: qsTr("Plays"), v: String(home.a.lib.playsTotal || 0), go: "history" },
                                    { k: qsTr("Hours"), v: String(Math.round((home.a.lib.totalSec || 0) / 360) / 10), go: "songs" }
                                ]
                                delegate: Item {
                                    id: fig
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 58
                                    SwaSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 1; ground: Theme.swaElevated }
                                    HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: figHov.hovered }
                                    Column {
                                        anchors.left: parent.left; anchors.leftMargin: Theme.s4
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 1
                                        Text { text: fig.modelData.k; color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; font.capitalization: Font.AllUppercase; font.letterSpacing: 1; renderType: Theme.textCrisp }
                                        Text { text: fig.modelData.v; color: Theme.swaTextValue; font.family: Theme.swaNum; font.pixelSize: Theme.tTitle; font.weight: Theme.swaHeroW(Font.DemiBold); font.features: ({ "tnum": 1 }); renderType: Theme.textCrisp }
                                    }
                                    HoverHandler { id: figHov; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: home.a.go(fig.modelData.go) }
                                }
                            }
                        }
                    }

                    Cap { text: qsTr("Your playlists & mixes") }
                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: Theme.s3
                        boundsBehavior: Flickable.StopAtBounds
                        model: {
                            var out = [], i;
                            var pl = home.a.lib.playlists || [], sm = home.a.lib.smart || [], mx = home.a.lib.autoMixesList || [];
                            for (i = 0; i < pl.length; i++) out.push(Object.assign({ _kind: "playlist" }, pl[i]));
                            for (i = 0; i < sm.length; i++) out.push(Object.assign({ _kind: "smart" }, sm[i]));
                            for (i = 0; i < mx.length; i++) out.push(Object.assign({ _kind: "mix" }, mx[i]));
                            return out;
                        }
                        delegate: Chip { required property var modelData; width: ListView.view.width; it: modelData }
                    }
                }

                // ── right: shelves ──
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s3
                    RowLayout {
                        Layout.fillWidth: true
                        Cap { text: qsTr("Recently played") }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: qsTr("See all")
                            visible: home.a.historyRows.length > 0
                            color: seeHov.hovered ? Theme.swaTextValue : Theme.swaTealInk; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
                            HoverHandler { id: seeHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: home.a.go("history") }
                        }
                    }
                    MediaGrid {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 150
                        app: home.a; kind: "album"; singleRow: true
                        tile: Math.round(Math.min(132, Math.max(96, (height - 62) - Theme.s2)) * 1)
                        items: home.a.recentlyPlayedAlbums.length ? home.a.recentlyPlayedAlbums : (home.a.lib.albums || []).slice().sort(function (x, y) { return (y.plays || 0) - (x.plays || 0); }).slice(0, 12)
                        emptyTitle: qsTr("Nothing played yet")
                        emptyBody: qsTr("Albums you listen to land here.")
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Cap { text: qsTr("Recently added") }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: qsTr("See all")
                            color: seeHov2.hovered ? Theme.swaTextValue : Theme.swaTealInk; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
                            HoverHandler { id: seeHov2; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: home.a.go("recent") }
                        }
                    }
                    MediaGrid {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 150
                        app: home.a; kind: "album"; singleRow: true
                        tile: Math.round(Math.min(132, Math.max(96, (height - 62) - Theme.s2)))
                        items: (home.a.lib.albums || []).slice().sort(function (x, y) { return (y.added || 0) - (x.added || 0); }).slice(0, 12)
                        emptyTitle: qsTr("Your library is empty")
                        emptyBody: qsTr("Add a folder from the + button, or drop music on this window.")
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
                        text: qsTr("“%1”").arg(home.q)
                        color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold
                        elide: Text.ElideRight; Layout.maximumWidth: 360; renderType: Theme.textCrisp
                    }
                    Text {
                        text: home.songHits.length >= 300 ? qsTr("300+ songs") : qsTr("%1 songs").arg(home.songHits.length)
                        color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp
                    }
                    Item { Layout.fillWidth: true }
                    AppGhost { visible: home.songHits.length > 0; icon: "play"; mark: qsTr("Play results"); compact: true; onTapped: home.a.playRows(home.songHits, 0, "") }
                    AppGhost { visible: home.songHits.length > 0; icon: "plus"; mark: qsTr("Save as playlist"); compact: true
                               onTapped: home.a.sheetsRef().askName(qsTr("Save results as a playlist"), home.q, function (nm) { home.a.plCreate(nm, home.songHits.map(function (t) { return t.path; }), true); }) }
                }
                MediaTracks {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    app: home.a
                    mode: "search"
                    rows: home.songHits
                    cols: ["num", "art", "title", "artist", "album", "loved", "time"]
                    sortable: false
                    emptyTitle: qsTr("No songs match")
                    emptyBody: qsTr("Every word is looked for in the title, artist, album, genre and year.")
                }
            }
            ColumnLayout {
                Layout.preferredWidth: Math.round(330 * home.a.ui)
                Layout.maximumWidth: Math.round(330 * home.a.ui)
                Layout.fillHeight: true
                spacing: Theme.s3
                Cap { text: qsTr("Best match"); visible: home.best !== null }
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
                            art: home.best ? (home.best.it.art || "") : ""
                            seed: home.best ? (home.best.it.title || home.best.it.name) : ""
                            radius: home.best && home.best.kind === "artist" ? 44 : Theme.r2
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 88 - Theme.s5
                            spacing: Theme.s1
                            Text { text: home.best ? (home.best.kind === "artist" ? qsTr("ARTIST") : qsTr("ALBUM")) : ""; color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; font.letterSpacing: 1.2; renderType: Theme.textCrisp }
                            Text { width: parent.width; textFormat: Text.PlainText; text: home.best ? (home.best.it.title || home.best.it.name) : ""; color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold; elide: Text.ElideRight; renderType: Theme.textCrisp }
                            Text { width: parent.width; textFormat: Text.PlainText; text: home.best ? (home.best.kind === "artist" ? qsTr("%1 songs").arg(home.best.it.count) : home.best.it.artist) : ""; color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; elide: Text.ElideRight; renderType: Theme.textCrisp }
                        }
                    }
                    HoverHandler { id: bestHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: home.a.openCollection(home.best.kind, home.best.it); onDoubleTapped: home.a.playCollection(home.best.kind, home.best.it, false) }
                }
                Cap { text: qsTr("Albums · %1").arg(home.albumHits.length); visible: home.albumHits.length > 0 }
                MediaGrid {
                    visible: home.albumHits.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: 96 + 62
                    app: home.a; kind: "album"; tile: 96; singleRow: true
                    items: home.albumHits
                }
                Cap { text: qsTr("Artists · %1").arg(home.artistHits.length); visible: home.artistHits.length > 0 }
                MediaGrid {
                    visible: home.artistHits.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: 84 + 62
                    app: home.a; kind: "artist"; tile: 84; singleRow: true
                    items: home.artistHits
                }
                Cap { text: qsTr("Playlists & genres · %1").arg(home.listHits.length); visible: home.listHits.length > 0 }
                ListView {
                    visible: home.listHits.length > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true; spacing: Theme.s3
                    model: home.listHits
                    delegate: Chip { required property var modelData; width: ListView.view.width; it: modelData }
                }
                Item { Layout.fillHeight: true; visible: home.listHits.length === 0 }
            }
        }
    }
}
