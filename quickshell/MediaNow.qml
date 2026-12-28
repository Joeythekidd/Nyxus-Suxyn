pragma ComponentBehavior: Bound
// MediaNow — Now Playing (app/media 2026-11-30; look of T-0258): the cover, or its record half out of the sleeve, large, with
// what comes next standing behind it, further back and darker; its name, its real spectrum (MediaViz reads Beat.spectrum, the
// same FFT the bar's beat uses, and goes still on silence) and the line of the song. At the right a panel with three tabs:
//   Up Next  the whole list: drag to reorder, take out, clear, save as a playlist.
//   Lyrics   synced lines follow the music; click a line to jump there.
//            Source order: the song's .lrc / .txt beside it, its LYRICS / USLT
//            tag, then the shell's online lyrics (Settings ▸ Appearance).
//   Details  format, plays, dates, path.
import Quickshell
import QtQuick
import QtQuick.Layouts
import "MediaLib.js" as ML
import "NyxOpen.js" as NyxOpen

Item {
    id: np
    property var app
    readonly property var a: np.app
    readonly property var t: np.a.curTrack
    readonly property bool hasSong: np.a.shownTitle.length > 0
    property var info: ({})
    property string infoPath: ""
    function loadInfo() {
        var p = np.a.curPath;
        if (!p || p.indexOf("://") > 0 || p === np.infoPath) return;
        np.infoPath = p;
        np.a.run(["info", p], function (j) { if (j && np.infoPath === p) np.info = j; });
    }
    Connections { target: np.a; function onCurPathChanged() { if (np.wantsInfo) np.loadInfo(); } }

    // ── craft v2: how good this file sounds, in one pill ──
    // The library knows the type, the bits and the rate; only a lossy file's bit rate, and what is inside an .m4a,
    // need a look at the file itself, so only those are read (once per song, and only while this page is up).
    readonly property bool wantsInfo: np.a.nowTab === "details" || (np.visible && np.needsLook(np.t))
    onWantsInfoChanged: if (np.wantsInfo) np.loadInfo()
    Component.onCompleted: if (np.wantsInfo) np.loadInfo()
    readonly property var quality: np.qualityOf(np.t, np.info && np.info.path === np.a.curPath ? np.info : null)

    // pure, the tests run these three under node
    function needsLook(t) {
        return !!t && !t.stream && ["mp3", "m4a", "aac", "ogg", "opus", "oga", "wma"].indexOf(String(t.format || "").toLowerCase()) >= 0;
    }
    // { label: "FLAC", note: "Lossless", tier: 2 }: tier 3 better than a CD, 2 lossless, 1 lossy, 0 nothing to say
    function qualityOf(t, info) {
        if (!t || t.stream || !t.format) return { label: "", note: "", tier: 0 };
        var f = String(t.format).toLowerCase(), au = info && info.audio || {}, codec = String(au.codec || "").toLowerCase();
        var name = { "aif": "AIFF", "wv": "WAVPACK", "oga": "OGG", "m4a": "AAC", "dsf": "DSD", "dff": "DSD" }[f] || f.toUpperCase();
        if (f === "dsf" || f === "dff") return { label: name, note: "Hi-Res", tier: 3 };
        if (codec.indexOf("alac") >= 0) { f = "alac"; name = "ALAC"; }
        else if (codec.indexOf("opus") >= 0) name = "OPUS";
        if (["flac", "alac", "wav", "aif", "aiff", "ape", "wv"].indexOf(f) >= 0) {
            var bits = Number(t.bits || au.bits) || 0, rate = Number(t.rate || au.rate) || 0, hi = bits > 16 || rate > 48000;
            return { label: name, note: hi ? "Hi-Res" : "Lossless", tier: hi ? 3 : 2 };
        }
        var kb = Math.round((Number(au.bitrate) || 0) / 1000);
        return { label: name, note: kb > 0 ? kb + " kbps" : "", tier: 1 };
    }
    // the words sung at `sec`: the last synced line that has begun ("" before the first one)
    function lineAt(rows, sec) {
        var s = "";
        for (var i = 0; i < (rows || []).length; i++) {
            if (Number(rows[i][0]) > sec) break;
            s = String(rows[i][1] || "");
        }
        return s.trim();
    }

    // play and pause are felt on the cover: it gives and comes back, and the mark shows for a moment
    readonly property bool playing: np.a.isPlaying
    onPlayingChanged: if (np.visible && np.hasSong && !Theme.stillMotion) { beatIn.restart(); }
    ParallelAnimation {
        id: beatIn
        SequentialAnimation {
            NumberAnimation { target: sleeve; property: "scale"; to: 0.98; duration: Theme.durInstant; easing.type: Easing.OutCubic }
            NumberAnimation { target: sleeve; property: "scale"; to: 1; duration: Theme.durRise; easing.type: Easing.OutBack }
        }
        SequentialAnimation {
            NumberAnimation { target: beatMark; property: "opacity"; to: 1; duration: Theme.durInstant }
            PauseAnimation { duration: Theme.durBase }
            NumberAnimation { target: beatMark; property: "opacity"; to: 0; duration: Theme.durSettle; easing.type: Easing.InOutQuad }
        }
        NumberAnimation { target: beatMark; property: "scale"; from: 0.8; to: 1.12; duration: Theme.durCeremony; easing.type: Easing.OutCubic }
    }

    // ── measures: everything follows from the room there is ──
    readonly property bool vinyl: np.a.nowLook === "vinyl"
    readonly property bool roomy: np.width >= 1400
    readonly property bool slim: np.leftW < 500 && np.height > np.leftW * 1.3       // half a screen: the cover takes the width, the name two lines
    readonly property int panelW: np.a.nowTab === "lyrics" ? Math.max(np.tabsW, Math.round(np.width * 0.38)) : np.tabsW
    readonly property int tabsW: np.roomy ? 384 : 324          // the three words stay where they are when the panel gets wider for the lyrics
    readonly property int edge: 26
    readonly property int leftW: Math.max(300, np.width - np.panelW - 24 - 30 - np.edge)
    readonly property int nameH: Math.round(np.height * (np.slim ? 0.15 : np.roomy ? 0.1 : 0.115)) + 74
    readonly property int vizH: np.a.viz === "off" || (np.a.viz === "ring" && np.vinyl) ? 0 : Math.round(Math.max(34, np.height * (np.slim ? 0.14 : 0.085)))
    readonly property int artSize: Math.max(180, Math.min(np.height - np.nameH - np.vizH - 34 - 44, np.leftW * (np.slim ? (np.vinyl ? 0.66 : 1) : np.vinyl ? 0.44 : 0.54)))
    readonly property int discD: Math.round(np.artSize * 0.97)
    readonly property int standW: np.artSize + (np.vinyl ? Math.round(np.discD * 0.5) : 0)
    readonly property int spare: Math.max(0, np.height - 8 - np.artSize - np.nameH - np.vizH - 34 - 16)      // shared out between the parts
    Binding { target: np.a; property: "nowMid"; value: np.edge + np.leftW / 2 }

    // ── the cover, or the record half out of it ──
    Item {
        id: sleeve
        x: np.edge; y: 8
        width: np.standW; height: np.artSize
        transformOrigin: Item.Center
        MediaViz {
            away: np.a.away
            visible: np.a.viz === "ring" && np.vinyl && np.hasSong
            anchors.centerIn: disc
            width: np.discD + 44; height: width
            mode: "ring"
            barCount: 96
            innerRadius: np.discD / 2 + 3
            spokeLength: 18
            tint: Theme.swaW
        }
        MediaDisc {
            id: disc
            visible: np.vinyl
            anchors.verticalCenter: parent.verticalCenter
            x: np.vinyl ? np.artSize - np.discD * 0.5 : np.artSize - np.discD
            Behavior on x { enabled: !Theme.stillMotion; NumberAnimation { duration: Theme.durSettle; easing.type: Easing.OutCubic } }
            width: np.discD; height: np.discD
            art: np.a.artNow; title: np.a.shownTitle; artist: np.a.shownSub
            turning: np.a.isPlaying && np.visible && !np.a.away
        }
        MediaCover {
            id: cover
            Accessible.role: Accessible.Graphic
            Accessible.name: np.hasSong ? qsTr("Cover of %1").arg(np.a.shownAlbum.length ? np.a.shownAlbum : np.a.shownTitle) : qsTr("Nothing playing")
            width: np.artSize; height: np.artSize
            art: np.a.artNow
            words: np.hasSong && width >= 84          // the line under it says already that nothing plays
            title: np.hasSong ? np.a.shownTitle : qsTr("Nothing playing")
            artist: np.a.shownSub
            hold: true
            lift: 1.2
            TapHandler { onDoubleTapped: np.a.toggle() }
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: function (ep) { if (np.t) { var g = cover.mapToItem(null, ep.position.x, ep.position.y); np.a.trackMenu([np.a.curPath], null, g.x, g.y); } } }
            Item {
                id: beatMark
                anchors.centerIn: parent
                width: 84; height: 84
                opacity: 0
                visible: opacity > 0
                Rectangle { anchors.fill: parent; radius: width / 2; antialiasing: true; color: Theme.soften(Theme.swaOnyx, 0.72) }
                MediaGlyph { anchors.centerIn: parent; name: np.a.isPlaying ? "play" : "pause"; size: 34; color: Theme.swaW }
            }
        }
    }

    // ── what comes next, further back with every one ──
    Item {
        id: fan
        x: np.edge + np.standW + 30
        y: sleeve.y
        width: Math.max(0, np.edge + np.leftW - x); height: np.artSize
        visible: np.a.upNext.length > 0 && width > 90
        readonly property var next: np.a.upNext.slice(0, 3)
        readonly property var first: fan.next.length ? fan.next[0] : null
        readonly property var part: [0.66, 0.5, 0.38]
        readonly property var step: [0, 0.475, 0.835]
        readonly property real k: { var n = fan.next.length; return n ? Math.min(np.artSize, (fan.width - 8) / (fan.step[n - 1] + fan.part[n - 1])) : 0; }
        Repeater {
            model: fan.next
            MediaCover {
                id: coming
                required property var modelData
                required property int index
                z: 3 - coming.index
                width: Math.round(fan.k * fan.part[coming.index]); height: width
                x: Math.round(fan.k * fan.step[coming.index]); y: fan.height - height
                art: String(coming.modelData.art || "")
                title: String(coming.modelData.title || ""); artist: String(coming.modelData.artist || "")
                shade: comeHov.hovered ? 0 : [0.12, 0.42, 0.62][coming.index]
                Behavior on shade { NumberAnimation { duration: Theme.durQuick } }
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Play %1").arg(coming.title)
                Accessible.onPressAction: np.a.playQueueIndex(np.a.qIndex + 1 + coming.index)
                HoverHandler { id: comeHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: np.a.playQueueIndex(np.a.qIndex + 1 + coming.index) }
            }
        }
        Column {
            width: parent.width
            y: Math.max(0, fan.height - Math.round(fan.k * fan.part[0]) - height - 16)
            spacing: Theme.s1
            Text { textFormat: Text.PlainText; text: qsTr("Next"); color: Theme.swaT2; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
            Text { width: parent.width; textFormat: Text.PlainText; text: fan.first ? String(fan.first.title || "") : ""; color: Theme.swaW; font.family: Theme.fUi; font.pixelSize: np.roomy ? Theme.tTitle : Theme.tHead; elide: Text.ElideRight; renderType: Theme.textCrisp }
            Text { width: parent.width; textFormat: Text.PlainText; text: fan.first ? String(fan.first.artist || "") : ""; color: Theme.swaT1; font.family: Theme.fUi; font.pixelSize: Theme.tBody; elide: Text.ElideRight; renderType: Theme.textCrisp }
        }
    }

    // ── its name ──
    Item {
        id: names
        x: np.edge; y: sleeve.y + np.artSize + 14 + np.spare * 0.4
        width: np.leftW; height: np.nameH
        Text {
            id: big
            width: parent.width - ownKeys.width - Theme.s6
            textFormat: Text.PlainText
            text: np.hasSong ? np.a.shownTitle : qsTr("Nothing playing")
            color: Theme.swaW
            font.family: Theme.fUiTitle; font.weight: Font.Light; font.letterSpacing: -1.2
            font.pixelSize: Math.round(Math.min(np.nameH - 74, 84 * np.a.ui) * 0.86)
            wrapMode: np.slim ? Text.WordWrap : Text.NoWrap; maximumLineCount: np.slim ? 2 : 1
            fontSizeMode: np.slim ? Text.Fit : Text.HorizontalFit; minimumPixelSize: Math.round(font.pixelSize * 0.62)
            height: np.nameH - 66
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight; renderType: Theme.textCrisp
            Accessible.role: Accessible.Heading
        }
        Row {
            id: ownKeys
            anchors.right: parent.right
            anchors.verticalCenter: big.verticalCenter
            visible: !!np.t && !np.t.stream
            readonly property bool on: np.t ? np.a.lovedOf(np.t) : false
            // a narrow window: like and add stand right below in the player, the name needs the room
            MediaKey { visible: np.leftW >= 500; box: 44; gsize: 24; glyph: ownKeys.on ? "heart-fill" : "heart"; tip: ownKeys.on ? qsTr("Unlike") : qsTr("Like"); kbd: "L"; onTapped: np.a.love([np.t.path], !ownKeys.on) }
            MediaKey { id: toList; visible: np.leftW >= 500; box: 44; gsize: 22; icon: "plus"; tip: qsTr("Add to playlist"); onTapped: { var g = toList.mapToItem(null, 0, toList.height); np.a.menuAt(g.x, g.y, qsTr("Add to playlist"), np.a.addToPlaylistItems([np.t.path])); } }
            MediaKey { id: songMore; box: 44; gsize: 22; glyph: "more"; tip: qsTr("More"); onTapped: { var g = songMore.mapToItem(null, 0, songMore.height); np.a.trackMenu([np.t.path], null, g.x, g.y); } }
        }
        Text {
            id: who
            y: big.height + 2
            width: Math.min(implicitWidth, parent.width)
            textFormat: Text.PlainText
            text: np.hasSong ? np.a.shownSub + (np.a.shownAlbum.length ? "  ·  " + np.a.shownAlbum : "") : np.a.tracks.length ? qsTr("Press play to shuffle your library") : qsTr("Add music to begin")
            readonly property bool goes: !!(np.t && np.t.album)
            color: whoHov.hovered && who.goes ? Theme.swaW : Theme.swaT1
            font.family: Theme.fUi; font.pixelSize: Theme.tHead + 1; font.underline: whoHov.hovered && who.goes
            elide: Text.ElideRight; renderType: Theme.textCrisp
            HoverHandler { id: whoHov; cursorShape: who.goes ? Qt.PointingHandCursor : Qt.ArrowCursor }
            TapHandler { enabled: who.goes; onTapped: np.a.openAlbumOf(np.t) }
        }
        Row {
            y: who.y + who.height + 6
            visible: !!np.t && !np.t.stream
            spacing: Theme.s5
            Row {
                anchors.verticalCenter: parent.verticalCenter
                Repeater {
                    model: 5
                    Item {
                        id: st
                        required property int index
                        width: 22; height: 24
                        readonly property bool lit: np.t && np.a.ratingOf(np.t) > st.index
                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("%1 of 5 stars").arg(st.index + 1)
                        Accessible.onPressAction: st.give()
                        function give() { np.a.rate([np.t.path], np.a.ratingOf(np.t) === st.index + 1 ? 0 : st.index + 1); }
                        MediaGlyph { anchors.centerIn: parent; name: st.lit ? "star-fill" : "star"; size: 16; color: st.lit || starHov.hovered ? Theme.swaW : Theme.swaT2 }
                        HoverHandler { id: starHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: st.give() }
                    }
                }
            }
            // how good this file is: "FLAC · Lossless · 44.1 kHz · 16-bit"; only what the file itself says
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: text.length > 0
                textFormat: Text.PlainText
                readonly property string note: np.quality.note === "Lossless" ? qsTr("Lossless") : np.quality.note === "Hi-Res" ? qsTr("Hi-Res") : np.quality.note
                text: np.t ? [np.quality.tier > 0 ? np.quality.label : "", np.quality.tier > 0 ? note : "",
                              np.t.rate ? (np.t.rate / 1000).toFixed(np.t.rate % 1000 ? 1 : 0) + " kHz" : "",
                              np.t.bits ? np.t.bits + "-bit" : "", np.t.plays ? (np.t.plays === 1 ? qsTr("1 play") : qsTr("%1 plays").arg(np.t.plays)) : ""].filter(function (x) { return !!x; }).join("  ·  ") : ""
                color: Theme.swaT1; font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody
                renderType: Theme.textCrisp
                Accessible.role: Accessible.StaticText
                Accessible.name: qsTr("Audio quality: %1 %2").arg(np.quality.label).arg(np.quality.note)
            }
        }
    }
    MediaViz {
        away: np.a.away
        x: np.edge; y: np.height - 34 - 12 - 12 - np.vizH        // clear of the line of the song under it
        width: np.leftW; height: np.vizH
        visible: np.vizH > 0 && np.hasSong
        mode: "bars"
        barCount: np.roomy ? 96 : 64
        tint: Theme.swaW
    }
    MediaSeek {
        app: np.a
        big: true
        wordsAt: function (sec) { return np.a.lyricSynced ? np.lineAt(np.a.lyricRows, sec) : ""; }
        x: np.edge; y: np.height - 34 - 12
        width: np.leftW; height: 34
    }

    // ── the panel ──
    Item {
        x: np.width - np.panelW - 24
        width: np.panelW; height: np.height - 14
        ColumnLayout {
            anchors.fill: parent
            spacing: Theme.s4
            MediaPills {
                Layout.leftMargin: np.panelW - np.tabsW
                options: [{ value: "next", label: qsTr("Up Next") }, { value: "lyrics", label: qsTr("Lyrics") }, { value: "details", label: qsTr("Details") }]
                value: np.a.nowTab
                onSelected: function (v) { np.a.nowTab = v; if (v === "details") np.loadInfo(); }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Rectangle { anchors.fill: parent; radius: Theme.r3; antialiasing: true; color: Theme.soften(Theme.swaOnyx, 0.55); border.width: 1; border.color: Theme.wineLine }

                // LYRICS
                Item {
                    anchors.fill: parent
                    anchors.margins: Theme.s6
                    visible: np.a.nowTab === "lyrics"
                    ListView {
                        id: lyr
                        anchors.fill: parent
                        visible: np.a.lyricRows.length > 0
                        clip: true
                        model: np.a.lyricRows
                        spacing: Theme.s3
                        boundsBehavior: Flickable.StopAtBounds
                        preferredHighlightBegin: height * 0.36
                        preferredHighlightEnd: height * 0.36 + 40
                        highlightRangeMode: np.a.lyricSynced && !lyrMouse.containsMouse ? ListView.ApplyRange : ListView.NoHighlightRange
                        highlightMoveDuration: 420
                        currentIndex: np.a.lyricIdx
                        header: Item { width: lyr.width; height: Theme.s6 }
                        footer: Item {
                            width: lyr.width; height: Math.max(Theme.s8, lyr.height * 0.4)
                            Text {
                                anchors.bottom: parent.bottom
                                textFormat: Text.PlainText
                                text: np.a.lyr.found ? qsTr("Lyrics from %1").arg(np.a.lyr.source === "tag" ? qsTr("the song's own tags") : np.a.lyr.source)
                                                     : qsTr("Lyrics from LRCLIB (online lyrics are on in Settings)")
                                color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                            }
                        }
                        delegate: Text {
                            id: line
                            required property var modelData
                            required property int index
                            readonly property bool cur: np.a.lyricSynced && line.index === np.a.lyricIdx
                            readonly property bool past: np.a.lyricSynced && line.index < np.a.lyricIdx
                            width: lyr.width
                            textFormat: Text.PlainText
                            text: String(line.modelData[1] || "") || " "
                            wrapMode: Text.WordWrap
                            color: line.cur ? Theme.swaTextValue : (lineHov.hovered && np.a.lyricSynced ? Theme.swaTextSoft
                                 : (np.a.lyricSynced ? (line.past ? Theme.soften(Theme.swaTextLabel, 0.6) : Theme.swaTextLabel) : Theme.swaTextSoft))
                            font.family: Theme.fUiTitle
                            font.pixelSize: Math.round((np.a.lyricSynced ? 22 : 17) * np.a.ui)
                            font.weight: line.cur ? Font.Bold : Font.DemiBold
                            scale: line.cur ? 1.0 : 0.97
                            transformOrigin: Item.Left
                            Behavior on scale { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: Theme.durBase } }
                            renderType: Theme.textCrisp
                            HoverHandler { id: lineHov; cursorShape: np.a.lyricSynced ? Qt.PointingHandCursor : Qt.ArrowCursor }
                            TapHandler { enabled: np.a.lyricSynced && line.modelData[0] >= 0; onTapped: np.a.seekTo(line.modelData[0]) }
                            Rectangle {
                                visible: line.cur
                                x: -Theme.s4; width: 3; radius: 1.5
                                height: parent.height
                                color: Theme.swaW
                            }
                        }
                        MouseArea { id: lyrMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                    }
                    Column {
                        visible: np.a.lyricRows.length === 0
                        anchors.centerIn: parent
                        width: Math.min(parent.width, 440)
                        spacing: Theme.s4
                        MediaGlyph { anchors.horizontalCenter: parent.horizontalCenter; name: "lyrics"; size: 40; color: Theme.soften(Theme.swaIcePrime, 0.7) }
                        Text {
                            width: parent.width; horizontalAlignment: Text.AlignHCenter
                            textFormat: Text.PlainText
                            text: !np.hasSong ? qsTr("Play something to see its words") : qsTr("No lyrics for this song")
                            color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold
                            wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                        }
                        Text {
                            width: parent.width; horizontalAlignment: Text.AlignHCenter
                            textFormat: Text.PlainText
                            text: qsTr("Media reads an .lrc or .txt file with the same name beside the song, and lyrics saved in the song's tags.")
                                  + (Prefs.lyricsOnline ? (np.a.lyricWhy.length ? "\n" + np.a.lyricWhy : "")
                                                        : "\n" + qsTr("Online synced lyrics (LRCLIB) are off — Settings ▸ Appearance ▸ Synced lyrics."))
                            color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                            wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                        }
                    }
                }

                // UP NEXT
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.s4
                    visible: np.a.nowTab === "next"
                    spacing: Theme.s2
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: Theme.s4
                        spacing: 0
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: np.a.upNext.length ? np.a.comingWords : np.a.elsewhere.length ? "" : np.hasSong ? qsTr("Nothing after this one") : ""
                            color: Theme.swaT1; font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; elide: Text.ElideRight; renderType: Theme.textCrisp
                        }
                        MediaKey { visible: np.a.qrows.length > 0; icon: "save"; gsize: 16; below: true; tipEnd: true; tip: qsTr("Save as a playlist"); onTapped: np.a.saveQueueAsPlaylist() }
                        MediaKey { visible: np.a.viaIpc && np.a.upNext.length > 0; icon: "x"; gsize: 16; below: true; tipEnd: true; tip: qsTr("Clear Up Next"); onTapped: np.a.queueClear() }
                    }
                    MediaTracks {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        app: np.a
                        mode: "queue"; tier: "big"; followNow: true
                        showHeader: false
                        sortable: false
                        cols: ["grip", "art", "title", "loved", "time"]
                        rows: np.a.qrows
                        emptyTitle: np.a.elsewhere.length ? np.a.elsewhereTitle : qsTr("Up Next is empty")
                        emptyBody: np.a.elsewhere.length ? np.a.elsewhereBody : qsTr("Play an album or playlist, or use Play next from any song's menu.")
                    }
                }

                // DETAILS
                Flickable {
                    anchors.fill: parent
                    anchors.margins: Theme.s6
                    visible: np.a.nowTab === "details"
                    clip: true
                    contentHeight: facts.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    GridLayout {
                        id: facts
                        width: parent.width
                        columns: 2
                        columnSpacing: Theme.s6
                        rowSpacing: Theme.s3
                        Repeater {
                            model: {
                                var t = np.t, i = np.info, au = i.audio || {}, out = [];
                                if (!t) return [];
                                function add(k, v) { if (v !== undefined && v !== null && String(v).length && v !== 0) out.push({ k: k, v: String(v) }); }
                                add(qsTr("Title"), t.title); add(qsTr("Artist"), t.artist); add(qsTr("Album"), t.album);
                                add(qsTr("Album artist"), t.albumArtist); add(qsTr("Genre"), t.genre); add(qsTr("Year"), t.year);
                                add(qsTr("Track"), t.track ? (t.disc > 1 ? t.disc + "-" : "") + t.track : "");
                                add(qsTr("Length"), t.duration ? ML.fmtTime(t.duration) : "");
                                add(qsTr("Format"), au.codec || String(t.format || "").toUpperCase());
                                add(qsTr("Bit rate"), au.bitrate ? Math.round(au.bitrate / 1000) + " kbps" : "");
                                add(qsTr("Sample rate"), au.rate ? (au.rate / 1000) + " kHz" : (t.rate ? (t.rate / 1000) + " kHz" : ""));
                                add(qsTr("Channels"), au.layout || (au.channels ? au.channels : ""));
                                add(qsTr("File size"), t.size ? ML.bytes(t.size) : "");
                                add(qsTr("Plays"), t.plays ? String(t.plays) : qsTr("not yet"));
                                add(qsTr("Skips"), t.skips);
                                add(qsTr("Last played"), t.last ? ML.ago(t.last, np.a.nowTs) : "");
                                add(qsTr("Added"), ML.dateStr(t.added));
                                add(qsTr("File"), t.path);
                                return out;
                            }
                            delegate: Item {
                                id: fact
                                required property var modelData
                                Layout.columnSpan: 2
                                Layout.fillWidth: true
                                implicitHeight: Math.max(fk.implicitHeight, fv.implicitHeight)
                                Text { id: fk; width: 120; textFormat: Text.PlainText; text: fact.modelData.k; color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                Text {
                                    id: fv
                                    x: 132; width: parent.width - 132
                                    textFormat: Text.PlainText
                                    text: fact.modelData.v
                                    color: Theme.swaTextValue; font.family: fact.modelData.k === qsTr("File") ? Theme.swaNum : Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody
                                    wrapMode: Text.WrapAnywhere; renderType: Theme.textCrisp
                                }
                            }
                        }
                        RowLayout {
                            Layout.columnSpan: 2
                            Layout.topMargin: Theme.s4
                            visible: !!np.t && !np.t.stream
                            spacing: Theme.s3
                            AppGhost { icon: "info"; mark: qsTr("Get info & edit…"); compact: true; onTapped: np.a.sheetsRef().showInfo(np.t.path) }
                            AppGhost { icon: "folder"; mark: qsTr("Show in Files"); compact: true; onTapped: Quickshell.execDetached(NyxOpen.open(String(np.t.path).replace(/\/[^/]*$/, ""))) }
                        }
                    }
                }
            }
        }
    }

}
