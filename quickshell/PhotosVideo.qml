pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtMultimedia

// A clip in Photos: the video on true black (content colour), and a glass transport that floats at the
// foot while the pointer is near: play / pause, the time, a scrubber that shows where you are hovering,
// back / forward 10 s, a frame at a time while paused, speed, loop, and the volume. Keys (the viewer
// passes them on): Space or K play / pause, J / L back / forward 10 s, , and . a frame, M mute,
// Up / Down volume, Home / End the start / end.
Item {
    id: v

    property string source: ""          // a path
    property var lib: null              // PhotosLib, for the poster frame
    property string poster: ""
    property bool active: true          // false: stop (the viewer moved on)
    property bool chrome: true          // the transport is shown (the viewer's controls are)
    property bool autoPlay: true
    property real volume: 0.8
    property bool muted: false
    property bool loop: false
    property real rate: 1.0
    property real footRoom: 0             // room the viewer's filmstrip takes under the transport
    signal doubleTapped()
    readonly property bool playing: player.playbackState === MediaPlayer.PlayingState
    readonly property real dur: player.duration / 1000
    readonly property real pos: player.position / 1000
    readonly property string error: player.errorString
    readonly property bool hasVideo: player.hasVideo
    readonly property int status: player.mediaStatus
    readonly property size natural: player.metaData && player.metaData.value(MediaMetaData.Resolution) ? player.metaData.value(MediaMetaData.Resolution) : Qt.size(0, 0)
    signal ended()

    function clock(s) {
        s = Math.max(0, Math.floor(s || 0));
        var h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60;
        return (h ? h + ":" + (m < 10 ? "0" : "") : "") + m + ":" + (r < 10 ? "0" : "") + r;
    }
    function toggle() { if (v.playing) player.pause(); else { if (player.position >= player.duration - 50) player.position = 0; player.play(); } }
    function seek(s) { player.position = Math.max(0, Math.min(player.duration, s * 1000)); }
    function skip(d) { v.seek(v.pos + d); }
    function frame(d) { player.pause(); player.position = Math.max(0, Math.min(player.duration, player.position + d * 33)); }
    function nudgeVolume(d) { v.muted = false; v.volume = Math.max(0, Math.min(1, v.volume + d)); }
    function key(k, mods) {
        switch (k) {
        case Qt.Key_Space: case Qt.Key_K: v.toggle(); return true;
        case Qt.Key_J: v.skip(-10); return true;
        case Qt.Key_L: v.skip(10); return true;
        case Qt.Key_Comma: v.frame(-1); return true;
        case Qt.Key_Period: v.frame(1); return true;
        case Qt.Key_M: v.muted = !v.muted; return true;
        case Qt.Key_Up: v.nudgeVolume(0.05); return true;
        case Qt.Key_Down: v.nudgeVolume(-0.05); return true;
        case Qt.Key_Home: v.seek(0); return true;
        case Qt.Key_End: v.seek(v.dur); return true;
        }
        return false;
    }

    onActiveChanged: {
        if (!v.active) player.stop();
        else if (v.source.length && v.autoPlay && !v.playing) player.play();
    }
    onSourceChanged: {
        player.stop();
        v.poster = "";
        player.source = v.source.length ? "file://" + encodeURI(v.source).replace(/#/g, "%23").replace(/\?/g, "%3F") : "";
        if (v.source.length && v.lib) {
            var want = v.source;
            v.lib.call(["poster", want], function (j) { if (j && j.ok && want === v.source) v.poster = j.poster; });
        }
        if (v.source.length && v.autoPlay && v.active) player.play();
    }

    Rectangle { anchors.fill: parent; color: Theme.swaVoid; radius: Theme.r2 }    // true black behind video
    MediaPlayer {
        id: player
        videoOutput: out
        audioOutput: AudioOutput { volume: v.volume; muted: v.muted }
        playbackRate: v.rate
        loops: v.loop ? MediaPlayer.Infinite : 1
        onMediaStatusChanged: if (player.mediaStatus === MediaPlayer.EndOfMedia) v.ended()
    }
    // the first frame, full size, while the clip is at its start (not yet played) or has ended
    Image {
        anchors.fill: parent
        visible: v.poster.length > 0 && (!v.playing && (player.position < 60 || player.mediaStatus === MediaPlayer.EndOfMedia))
        source: v.poster.length ? "file://" + v.poster : ""
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
    }
    VideoOutput {
        id: out
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectFit
    }
    // a click on the picture plays / pauses (a double click is the viewer's full screen: the single click
    // waits out the double-click interval so a double click does not also pause)
    TapHandler {
        onTapped: tapWait.restart()
        onDoubleTapped: { tapWait.stop(); v.doubleTapped(); }
    }
    Timer { id: tapWait; interval: 260; onTriggered: v.toggle() }

    // the big play mark while paused
    Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.55); SwaPool {}
        visible: !v.playing && v.error.length === 0 && v.source.length > 0
        anchors.centerIn: parent
        width: 76; height: 76; radius: 38
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.55)
        border.width: 1
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaTextValue, 0.7)
        SetGlyph { plain: Theme.mxBleed; mx: Theme.mx; anchors.centerIn: parent; anchors.horizontalCenterOffset: 3; name: "play"; size: 30; color: Theme.swaTextValue }
    }
    SetEmpty {
        visible: v.error.length > 0
        anchors.centerIn: parent
        width: Math.min(420, parent.width - 48)
        icon: "video"
        title: qsTr("This clip cannot be played")
        text: v.error
    }

    // ── the transport ──
    PhotosGlass {
        id: bar
        visible: v.chrome && v.source.length > 0 && v.error.length === 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.s5 + v.footRoom
        width: Math.min(parent.width - 2 * Theme.s5, 760)
        height: 52
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.s3
            anchors.rightMargin: Theme.s4
            spacing: Theme.s1
            PhotosBtn { icon: v.playing ? "pause" : "play"; tip: v.playing ? qsTr("Pause (Space)") : qsTr("Play (Space)"); onTapped: v.toggle() }
            PhotosBtn { mark: "−10"; size: 34; tip: qsTr("Back 10 seconds (J)"); onTapped: v.skip(-10) }
            PhotosBtn { mark: "+10"; size: 34; tip: qsTr("Forward 10 seconds (L)"); onTapped: v.skip(10) }
            Text {
                textFormat: Text.PlainText
                text: v.clock(v.pos)
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
                Layout.leftMargin: Theme.s2
            }
            // the scrubber
            Item {
                id: scr
                Layout.fillWidth: true
                Layout.fillHeight: true
                readonly property real f: v.dur > 0 ? v.pos / v.dur : 0
                Rectangle {
                    id: groove
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: scrMa.containsMouse || scrMa.pressed ? 6 : 4
                    radius: 3
                    color: Theme.soften(Theme.swaWashInk, 0.16)
                    Rectangle { width: parent.width * scr.f; height: parent.height; radius: 3; color: Theme.swaAccInk }
                }
                Rectangle {
                    visible: scrMa.containsMouse || scrMa.pressed
                    x: scr.width * scr.f - 7
                    anchors.verticalCenter: parent.verticalCenter
                    width: 14; height: 14; radius: 7
                    color: Theme.swaTextValue
                }
                Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.92); SwaPool {}
                    visible: scrMa.containsMouse
                    x: Math.max(0, Math.min(scr.width - width, scrMa.mouseX - width / 2))
                    y: -height - 4
                    width: hoverT.implicitWidth + 12; height: hoverT.implicitHeight + 6; radius: Theme.r1
                    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.92)
                    Text {
                        id: hoverT
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: v.clock(v.dur * Math.max(0, Math.min(1, scrMa.mouseX / Math.max(1, scr.width))))
                        color: Theme.swaTextValue
                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                        font.pixelSize: Theme.tCaption
                        renderType: Theme.textCrisp
                    }
                }
                MouseArea {
                    id: scrMa
                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: function (m) { v.seek(v.dur * Math.max(0, Math.min(1, m.x / width))); }
                    onPositionChanged: function (m) { if (pressed) v.seek(v.dur * Math.max(0, Math.min(1, m.x / width))); }
                    onWheel: function (w) { v.skip(w.angleDelta.y > 0 ? 5 : -5); }
                }
            }
            Text {
                textFormat: Text.PlainText
                text: v.clock(v.dur)
                color: Theme.swaTextSoft
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
                Layout.rightMargin: Theme.s2
            }
            PhotosBtn {
                id: rateBtn
                mark: (v.rate === 1 ? "1" : String(v.rate)) + "×"
                size: 34
                on: v.rate !== 1
                tip: qsTr("Speed")
                onTapped: {
                    var p = rateBtn.mapToItem(null, 0, -8);
                    var rows = [];
                    var rs = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2];
                    for (var i = 0; i < rs.length; i++)
                        rows.push({ label: rs[i] + "×", check: v.rate === rs[i], action: (function (r) { return function () { v.rate = r; }; })(rs[i]) });
                    Menu.openAtPointer(rows, null, qsTr("Speed"), p.x, p.y);
                }
            }
            PhotosBtn { icon: "refresh"; size: 34; on: v.loop; tip: v.loop ? qsTr("Loop is on") : qsTr("Loop"); onTapped: v.loop = !v.loop }
            PhotosBtn {
                icon: v.muted || v.volume === 0 ? "sound-off" : (v.volume < 0.4 ? "sound-low" : "sound-high")
                size: 34
                tip: v.muted ? qsTr("Sound off (M)") : qsTr("Mute (M)")
                onTapped: v.muted = !v.muted
            }
            // the volume, a short groove beside the speaker
            Item {
                Layout.preferredWidth: 72
                Layout.fillHeight: true
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width; height: 4; radius: 2
                    color: Theme.soften(Theme.swaWashInk, 0.16)
                    Rectangle { width: parent.width * (v.muted ? 0 : v.volume); height: parent.height; radius: 2; color: Theme.swaTextValue }
                }
                MouseArea {
                    anchors.fill: parent
                    preventStealing: true
                    onPressed: function (m) { v.muted = false; v.volume = Math.max(0, Math.min(1, m.x / width)); }
                    onPositionChanged: function (m) { if (pressed) v.volume = Math.max(0, Math.min(1, m.x / width)); }
                    onWheel: function (w) { v.nudgeVolume(w.angleDelta.y > 0 ? 0.05 : -0.05); }
                }
            }
        }
    }
}
