pragma ComponentBehavior: Bound
// MediaNow — Now Playing (app/media 2026-11-30): the cover inside its own
// spectrum (MediaViz reads Beat.spectrum, the same FFT the bar's beat uses,
// and goes still on silence), the song's facts, and a panel with three tabs:
//   Lyrics   synced lines follow the music; click a line to jump there.
//            Source order: the song's .lrc / .txt beside it, its LYRICS / USLT
//            tag, then the shell's online lyrics (Settings ▸ Appearance).
//   Up Next  what plays after this, click to jump.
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
    property string viz: SettingsStore.stringValue("app_media_viz", "ring")
    readonly property bool hasSong: np.a.shownTitle.length > 0
    property var info: ({})
    property string infoPath: ""
    function loadInfo() {
        var p = np.a.curPath;
        if (!p || p.indexOf("://") > 0 || p === np.infoPath) return;
        np.infoPath = p;
        np.a.run(["info", p], function (j) { if (j && np.infoPath === p) np.info = j; });
    }
    Connections { target: np.a; function onCurPathChanged() { if (np.a.nowTab === "details") np.loadInfo(); } }

    readonly property int artSize: Math.max(220, Math.min(np.height - 150, np.width * 0.42, Math.round(380 * np.a.ui)))

    RowLayout {
        anchors.fill: parent
        spacing: Theme.s8

        // ── the cover and its facts ──
        ColumnLayout {
            Layout.preferredWidth: np.artSize + 40
            Layout.maximumWidth: np.artSize + 40
            Layout.fillHeight: true
            spacing: Theme.s3

            Item {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: np.artSize + 40
                Layout.preferredHeight: np.artSize + 40
                MediaViz {
                    anchors.fill: parent
                    visible: np.viz === "ring" && np.hasSong
                    mode: "ring"
                    barCount: 96
                    innerRadius: np.artSize / 2 + 4
                    spokeLength: 18
                    tint: Theme.plum
                }
                MediaArt {
                    anchors.centerIn: parent
                    width: np.artSize; height: np.artSize
                    art: np.a.artNow
                    seed: np.a.shownAlbum.length ? np.a.shownAlbum : (np.a.shownTitle || "nyxus")
                    radius: Theme.r3
                    glow: np.a.isPlaying
                    TapHandler { onDoubleTapped: np.a.toggle() }
                }
                MediaViz {
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 46
                    visible: np.viz === "bars" && np.hasSong
                    mode: "bars"
                    barCount: 48
                    tint: Theme.tokenAccentPrimary
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Text {
                        Layout.fillWidth: true
                        text: np.hasSong ? np.a.shownTitle : qsTr("Nothing playing")
                        color: Theme.text; font.family: Theme.uiFont(Math.round(Theme.tTitle * 1.2 * np.a.ui)); font.pixelSize: Math.round(Theme.tTitle * 1.2 * np.a.ui); font.weight: Font.DemiBold
                        elide: Text.ElideRight; renderType: Theme.textCrisp
                    }
                    Text {
                        Layout.fillWidth: true
                        text: np.a.shownSub + (np.a.shownAlbum.length ? "  —  " + np.a.shownAlbum : "")
                        color: subHov.hovered && np.t && np.t.artist ? Theme.text : Theme.textMuted
                        font.family: Theme.fUi; font.pixelSize: Theme.tHead
                        elide: Text.ElideRight; renderType: Theme.textCrisp
                        HoverHandler { id: subHov; cursorShape: np.t && np.t.artist ? Qt.PointingHandCursor : Qt.ArrowCursor }
                        TapHandler { enabled: !!(np.t && np.t.album); onTapped: np.a.openAlbumOf(np.t) }
                    }
                }
                Item {
                    visible: !!np.t && !np.t.stream
                    implicitWidth: 30; implicitHeight: 30
                    MediaGlyph {
                        anchors.centerIn: parent
                        name: np.t && np.a.lovedOf(np.t) ? "heart-fill" : "heart"
                        size: 20
                        color: np.t && np.a.lovedOf(np.t) ? Theme.copper : Theme.textMuted
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: np.a.love([np.t.path], !np.a.lovedOf(np.t)) }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                visible: !!np.t && !np.t.stream
                spacing: Theme.s4
                Row {
                    spacing: 2
                    Repeater {
                        model: 5
                        Item {
                            id: st
                            required property int index
                            width: 18; height: 18
                            readonly property bool lit: np.t && np.a.ratingOf(np.t) > st.index
                            MediaGlyph { anchors.centerIn: parent; name: st.lit ? "star-fill" : "star"; size: 15; color: st.lit ? Theme.copperGlow : Theme.soften(Theme.textDim, 0.6) }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: np.a.rate([np.t.path], np.a.ratingOf(np.t) === st.index + 1 ? 0 : st.index + 1) }
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: np.t ? [String(np.t.format || "").toUpperCase(), np.t.rate ? (np.t.rate / 1000).toFixed(np.t.rate % 1000 ? 2 : 1) + " kHz" : "",
                                  np.t.bits ? np.t.bits + "-bit" : "", np.t.plays ? qsTr("%1 plays").arg(np.t.plays) : ""].filter(function (x) { return !!x; }).join("  ·  ") : ""
                    color: Theme.textDim; font.family: Theme.fNum; font.pixelSize: Theme.tLabel
                    elide: Text.ElideRight; horizontalAlignment: Text.AlignRight; renderType: Theme.textCrisp
                }
            }
            Text {
                Layout.fillWidth: true
                visible: np.a.playingFrom.length > 0 && np.a.viaIpc
                text: qsTr("Playing from %1").arg(np.a.playingFrom)
                color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; elide: Text.ElideRight; renderType: Theme.textCrisp
            }
            Item { Layout.fillHeight: true }
        }

        // ── the panel ──
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4
            RowLayout {
                Layout.fillWidth: true
                AppSeg {
                    small: true
                    options: [{ value: "lyrics", label: qsTr("Lyrics") }, { value: "next", label: qsTr("Up Next") }, { value: "details", label: qsTr("Details") }]
                    value: np.a.nowTab
                    onSelected: function (v) { np.a.nowTab = v; if (v === "details") np.loadInfo(); }
                }
                Item { Layout.fillWidth: true }
                Text { text: qsTr("Visualiser"); color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                AppSeg {
                    small: true
                    options: [{ value: "ring", label: qsTr("Ring") }, { value: "bars", label: qsTr("Bars") }, { value: "off", label: qsTr("Off") }]
                    value: np.viz
                    onSelected: function (v) { np.viz = v; SettingsStore.setValue("app_media_viz", v); }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 1; floorOn: true; ground: Theme.elevated }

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
                            width: lyr.width; height: Theme.px(Math.max(Theme.s8, lyr.height * 0.4))
                            Text {
                                anchors.bottom: parent.bottom
                                text: np.a.lyr.found ? qsTr("Lyrics from %1").arg(np.a.lyr.source === "tag" ? qsTr("the song's own tags") : np.a.lyr.source)
                                                     : qsTr("Lyrics from LRCLIB (online lyrics are on in Settings)")
                                color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                            }
                        }
                        delegate: Text {
                            id: line
                            required property var modelData
                            required property int index
                            readonly property bool cur: np.a.lyricSynced && line.index === np.a.lyricIdx
                            readonly property bool past: np.a.lyricSynced && line.index < np.a.lyricIdx
                            width: lyr.width
                            text: String(line.modelData[1] || "") || " "
                            wrapMode: Text.WordWrap
                            color: line.cur ? Theme.text : (lineHov.hovered && np.a.lyricSynced ? Theme.textMuted
                                 : (np.a.lyricSynced ? (line.past ? Theme.soften(Theme.textDim, 0.6) : Theme.textDim) : Theme.textMuted))
                            font.family: Theme.uiFont(Math.round((np.a.lyricSynced ? 22 : 17) * np.a.ui))
                            // the lines that are not being sung sit a touch smaller: a real font size in whole
                            // pixels, not a scaled picture of the line (that was soft for every resting line)
                            property real hv: line.cur ? 1.0 : 0.97
                            Behavior on hv { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                            font.pixelSize: Math.round((np.a.lyricSynced ? 22 : 17) * np.a.ui * hv)
                            font.weight: line.cur ? Font.Bold : Font.DemiBold
                            Behavior on color { ColorAnimation { duration: 240 } }
                            renderType: Theme.textCrisp
                            HoverHandler { id: lineHov; cursorShape: np.a.lyricSynced ? Qt.PointingHandCursor : Qt.ArrowCursor }
                            TapHandler { enabled: np.a.lyricSynced && line.modelData[0] >= 0; onTapped: np.a.seekTo(line.modelData[0]) }
                            Rectangle {
                                visible: line.cur
                                x: -Theme.s4; width: 3; radius: 1.5
                                height: parent.height
                                color: Theme.copperGlow
                            }
                        }
                        MouseArea { id: lyrMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                    }
                    Column {
                        visible: np.a.lyricRows.length === 0
                        anchors.centerIn: parent
                        width: Math.min(parent.width, 440)
                        spacing: Theme.s4
                        MediaGlyph { anchors.horizontalCenter: parent.horizontalCenter; name: "lyrics"; size: 40; color: Theme.soften(Theme.tokenAccentPrimary, 0.7) }
                        Text {
                            width: parent.width; horizontalAlignment: Text.AlignHCenter
                            text: !np.hasSong ? qsTr("Play something to see its words") : qsTr("No lyrics for this song")
                            color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold
                            wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                        }
                        Text {
                            width: parent.width; horizontalAlignment: Text.AlignHCenter
                            text: qsTr("Media reads an .lrc or .txt file with the same name beside the song, and lyrics saved in the song's tags.")
                                  + (Prefs.lyricsOnline ? (np.a.lyricWhy.length ? "\n" + np.a.lyricWhy : "")
                                                        : "\n" + qsTr("Online synced lyrics (LRCLIB) are off — Settings ▸ Appearance ▸ Synced lyrics."))
                            color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                            wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                        }
                    }
                }

                // UP NEXT
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.s5
                    visible: np.a.nowTab === "next"
                    spacing: Theme.s3
                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: np.a.upNext.length ? qsTr("%1 songs · %2 left").arg(np.a.upNext.length).arg(ML.fmtLong(np.a.queueLeft)) : qsTr("Nothing after this one")
                               color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                        Item { Layout.fillWidth: true }
                        AppGhost { icon: "list"; mark: qsTr("Open Up Next"); compact: true; onTapped: np.a.go("queue") }
                    }
                    MediaTracks {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        app: np.a
                        mode: "queue"
                        showHeader: false
                        sortable: false
                        cols: ["num", "art", "title", "artist", "time"]
                        rows: np.a.qrows
                        emptyTitle: qsTr("Up Next is empty")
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
                                Text { id: fk; width: 120; text: fact.modelData.k; color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                Text {
                                    id: fv
                                    x: 132; width: parent.width - 132
                                    text: fact.modelData.v
                                    color: Theme.text; font.family: fact.modelData.k === qsTr("File") ? Theme.fNum : Theme.fUi; font.pixelSize: Theme.tBody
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
