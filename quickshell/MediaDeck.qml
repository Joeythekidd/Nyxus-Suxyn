pragma ComponentBehavior: Bound
// MediaDeck: the player along the bottom of the Media app, on every page (T-0258).
// Left: what is playing (the cover opens Now Playing, the right button its menu), the heart, add to a playlist. Middle:
// shuffle, back, play, next, repeat. The line of the song stands beside them on a wide window and under them on a narrow
// one; on Now Playing the page has a larger one. Right: lyrics, sleep timer, speed, output, volume, mini player.
// When another app is playing (a browser, Spotify) the deck drives THAT player and says so; with nothing playing it offers
// the last session. `compact` is the mini player's.
import QtQuick
import "MediaLib.js" as ML

Item {
    id: deck
    property var app
    property bool compact: false
    readonly property var a: deck.app
    readonly property bool wide: !deck.compact && deck.width >= 1560
    readonly property bool lines2: !deck.compact && !deck.wide && deck.a.page !== "now"      // the song's line stands under the keys
    readonly property int edge: deck.compact ? Theme.s4 : 24
    implicitHeight: deck.compact ? 64 : 104

    Rectangle { visible: !deck.compact; anchors.fill: parent; color: Theme.soften(Theme.swaOnyx, 0.66) }
    Rectangle { visible: !deck.compact; width: parent.width; height: 1; color: Theme.wineLine }

    // ── left: the song ──
    Item {
        id: songSide
        x: deck.edge
        width: deck.compact ? parent.width * 0.5 : Math.max(180, (line.visible && deck.lines2 ? Math.min(mid.x, line.x) : mid.x) - x - 20)      // it ends before the keys, and before the time under them
        height: parent.height
        MediaCover {
            id: art
            anchors.verticalCenter: parent.verticalCenter
            width: deck.compact ? 44 : 68; height: width
            art: deck.a.artNow
            title: deck.a.shownTitle
            artist: deck.a.shownSub
            hold: true
            words: false
            lift: deck.compact ? 0 : 1
            scale: artTap.pressed ? 0.97 : artHov.hovered ? 1.03 : 1
            Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Now Playing")
            Accessible.onPressAction: deck._open()
            HoverHandler { id: artHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: artTap; onTapped: deck._open() }
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: function (ep) { if (deck.a.curTrack) { var g = art.mapToItem(null, ep.position.x, ep.position.y); deck.a.trackMenu([deck.a.curPath], null, g.x, g.y); } } }
        }
        Column {
            id: words
            anchors.verticalCenter: parent.verticalCenter
            x: art.width + (deck.compact ? Theme.s4 : 16)
            readonly property real room: songSide.width - x - (own.visible ? own.width + Theme.s4 : 0)
            width: Math.max(0, Math.min(room, Math.ceil(Math.max(ttlW.advanceWidth, subW.advanceWidth, from.visible ? fromW.advanceWidth : 0)) + 2))
            spacing: Theme.s1
            // measured beside the texts: a cut text's own width follows the width it is given, and that went round in a circle
            TextMetrics { id: ttlW; font: ttl.font; text: ttl.text }
            TextMetrics { id: subW; font: sub.font; text: sub.text }
            TextMetrics { id: fromW; font: from.font; text: from.text }
            Text {
                id: from
                visible: deck.a.otherSource || deck.a.hasSession
                width: parent.width
                textFormat: Text.PlainText
                text: deck.a.otherSource ? MediaSource.sourceLabel : qsTr("Last session")
                color: Theme.swaT2
                font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight; renderType: Theme.textCrisp
            }
            Text {
                id: ttl
                width: parent.width
                textFormat: Text.PlainText
                text: deck.a.shownTitle.length ? deck.a.shownTitle : qsTr("Nothing playing")
                color: Theme.swaW
                font.family: Theme.fUi; font.pixelSize: deck.compact ? Theme.tBody + 1 : Theme.tHead + 1; font.weight: Font.DemiBold
                elide: Text.ElideRight; renderType: Theme.textCrisp
            }
            Text {
                id: sub
                readonly property bool goes: !!(deck.a.curTrack && deck.a.curTrack.artist)
                width: parent.width
                textFormat: Text.PlainText
                text: deck.a.shownTitle.length ? deck.a.shownSub : (deck.a.tracks.length ? qsTr("Press play to shuffle your library") : deck.a.looking ? qsTr("Reading your music") : qsTr("Add music to begin"))
                color: subHov.hovered && sub.goes ? Theme.swaW : Theme.swaT1
                font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.underline: subHov.hovered && sub.goes
                elide: Text.ElideRight; renderType: Theme.textCrisp
                HoverHandler { id: subHov; cursorShape: sub.goes ? Qt.PointingHandCursor : Qt.ArrowCursor }
                TapHandler { enabled: sub.goes; onTapped: { if (deck.compact) deck.a.setMini(false); deck.a.openArtist(deck.a.curTrack.artist); } }
            }
        }
        Row {
            id: own
            visible: !!deck.a.curTrack && !deck.a.curTrack.stream
            anchors.verticalCenter: parent.verticalCenter
            x: words.x + words.width + (deck.compact ? Theme.s2 : Theme.s5)
            readonly property bool on: deck.a.curTrack ? deck.a.lovedOf(deck.a.curTrack) : false
            MediaKey { glyph: own.on ? "heart-fill" : "heart"; box: deck.compact ? 30 : 36; tip: own.on ? qsTr("Unlike") : qsTr("Like"); kbd: "L"; onTapped: deck.a.love([deck.a.curPath], !own.on) }
            MediaKey {
                id: plus
                visible: !deck.compact
                icon: "plus"; tip: qsTr("Add to playlist")
                onTapped: { var g = plus.mapToItem(null, 0, 0); deck.a.menuAt(g.x, g.y - 8, qsTr("Add to playlist"), deck.a.addToPlaylistItems([deck.a.curPath])); }
            }
        }
    }
    function _open() { if (deck.compact) deck.a.setMini(false); deck.a.go("now"); }

    // ── middle: the keys ──
    Row {
        id: mid
        x: deck.compact ? parent.width - width - deck.edge : Math.round((parent.width - width) / 2)
        y: deck.lines2 ? 12 : Math.round((parent.height - height) / 2)
        spacing: deck.compact ? Theme.s2 : Theme.s5
        readonly property int big: deck.compact ? 40 : deck.lines2 ? 48 : 58
        MediaKey { visible: !deck.compact; anchors.verticalCenter: parent.verticalCenter; glyph: "shuffle"; lit: deck.a.shuffle; tip: deck.a.shuffle ? qsTr("Shuffle is on") : qsTr("Shuffle"); kbd: "S"; onTapped: deck.a.setShuffle(!deck.a.shuffle) }
        MediaKey { anchors.verticalCenter: parent.verticalCenter; glyph: "prev"; gsize: 20; tip: qsTr("Back: the start of this song, then the one before"); kbd: "Ctrl+←"; onTapped: deck.a.prev() }
        MediaKey { solid: true; box: mid.big; gsize: Math.round(mid.big * 0.4); glyph: deck.a.isPlaying ? "pause" : "play"; tip: deck.a.isPlaying ? qsTr("Pause") : qsTr("Play"); kbd: "Space"; onTapped: deck.a.toggle() }
        MediaKey { anchors.verticalCenter: parent.verticalCenter; glyph: "next"; gsize: 20; tip: qsTr("Next"); kbd: "Ctrl+→"; onTapped: deck.a.next() }
        MediaKey {
            visible: !deck.compact
            anchors.verticalCenter: parent.verticalCenter
            glyph: deck.a.loopMode === "one" ? "repeat-one" : "repeat"
            lit: deck.a.loopMode !== "off"
            tip: deck.a.loopMode === "one" ? qsTr("Repeat this song") : deck.a.loopMode === "all" ? qsTr("Repeat all") : qsTr("Repeat")
            kbd: "R"
            onTapped: deck.a.cycleLoop()
        }
    }
    MediaSeek {
        id: line
        app: deck.a
        visible: !deck.compact && deck.a.page !== "now"
        x: deck.wide ? mid.x + mid.width + 28 : Math.round((parent.width - width) / 2)
        y: deck.wide ? Math.round((parent.height - height) / 2) : 68
        width: deck.wide ? soundSide.x - 28 - (mid.x + mid.width + 28) : Math.min(620, deck.width - 2 * (deck.width - soundSide.x) - 24)
    }

    // ── right: how it sounds, and where ──
    Row {
        id: soundSide
        visible: !deck.compact
        x: parent.width - width - deck.edge + 8
        anchors.verticalCenter: parent.verticalCenter
        MediaKey { glyph: "lyrics"; lit: deck.a.page === "now" && deck.a.nowTab === "lyrics"; tip: qsTr("Lyrics"); kbd: "Ctrl+L"; onTapped: { deck.a.nowTab = "lyrics"; deck.a.go("now"); } }
        MediaKey {
            id: sleep
            icon: "sleep"; lit: deck.a.sleepMode !== ""
            word: deck.a.sleepMode === "" ? "" : ML.fmtTime(deck.a.sleepLeft)
            tip: qsTr("Sleep timer")
            onTapped: { var g = sleep.mapToItem(null, 0, 0); deck.a.sleepMenu(g.x, g.y - 8); }
        }
        MediaKey {
            id: speed
            visible: !deck.a.otherSource
            word: Number(deck.a.speed).toString() + "×"
            lit: Math.abs(deck.a.speed - 1) > 0.001
            tip: qsTr("Speed")
            onTapped: { var g = speed.mapToItem(null, 0, 0); deck.a.speedMenu(g.x, g.y - 8); }
        }
        MediaKey {
            id: out
            icon: "headphones"; lit: deck.a.device !== "auto" && deck.a.device.length > 0
            tip: qsTr("Output device")
            onTapped: { var g = out.mapToItem(null, 0, 0); deck.a.deviceMenu(g.x, g.y - 8); }
        }
        MediaKey {
            glyph: deck.a.muted || deck.a.volume <= 0 ? "mute" : (deck.a.volume < 45 ? "vol-low" : "vol")
            tip: deck.a.muted ? qsTr("Unmute") : qsTr("Mute"); kbd: "M"
            onTapped: deck.a.toggleMute()
            WheelHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad; property real acc: 0; onWheel: function (w) { acc += w.angleDelta.y; if (Math.abs(acc) < 120) return; var up = acc > 0; acc = 0; deck.a.setVolume(deck.a.volume + (up ? 5 : -5)); } }
        }
        Item {
            id: vol
            width: deck.wide ? 132 : 88; height: 36
            property bool dragging: false
            Accessible.role: Accessible.Slider
            Accessible.name: qsTr("Volume")
            Accessible.description: Math.round(deck.a.volume) + "%"
            MbBar {
                x: Theme.s3; width: parent.width - 2 * x
                anchors.verticalCenter: parent.verticalCenter
                track: Theme.soften(Theme.swaW, 0.2)
                trackH: 3
                value: deck.a.muted ? 0 : deck.a.volume / 100
                knob: !deck.a.muted || vHov.hovered || vol.dragging
                knobD: vol.dragging ? 15 : (vHov.hovered ? 13 : 9)
            }
            Text {
                visible: vHov.hovered || vol.dragging
                anchors.horizontalCenter: parent.horizontalCenter
                y: -8
                textFormat: Text.PlainText
                text: Math.round(deck.a.volume) + "%"
                color: Theme.swaT1; font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
            }
            HoverHandler { id: vHov; cursorShape: Qt.PointingHandCursor }
            MouseArea {
                anchors.fill: parent
                preventStealing: true
                function v(mx) { return Math.max(0, Math.min(100, (mx - Theme.s3) / Math.max(1, width - 2 * Theme.s3) * 100)); }
                onPressed: function (m) { vol.dragging = true; deck.a.setVolume(v(m.x)); }
                onPositionChanged: function (m) { if (pressed) deck.a.setVolume(v(m.x)); }
                onReleased: vol.dragging = false
                onCanceled: vol.dragging = false
                onWheel: function (w) { deck.a.setVolume(deck.a.volume + (w.angleDelta.y > 0 ? 5 : -5)); }
            }
        }
        MediaKey { glyph: "mini"; tipEnd: true; tip: qsTr("Mini player"); kbd: "Ctrl+M"; onTapped: deck.a.setMini(true) }
    }
}
