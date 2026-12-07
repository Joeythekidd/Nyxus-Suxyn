pragma ComponentBehavior: Bound
// MediaDeck — the Media app's transport (app/media 2026-11-30).
// Left: what is playing (click the cover for Now Playing, right-click for the
// song menu, the heart loves it). Middle: shuffle · back · play · next ·
// repeat over the seek bar (hover shows the time under the pointer, drag to
// scrub, the wheel nudges five seconds). Right: lyrics, Up Next, the output
// device, mute and volume (the wheel works), the mini player.
// When another app is playing (a browser, Spotify) the deck drives THAT
// player and says so; with nothing playing it offers the last session.
import Quickshell
import QtQuick
import QtQuick.Layouts
import "MediaLib.js" as ML

Item {
    id: deck
    property var app
    property bool compact: false             // the mini player's layout
    readonly property var a: deck.app
    implicitHeight: deck.compact ? 60 : 84

    component Btn: Item {
        id: b
        property string glyph: "play"
        property real gsize: 16
        property bool lit: false
        property string tip: ""
        signal tapped()
        implicitWidth: 34; implicitHeight: 34
        RoseFace {
            plain: true; asRow: true; pressed: rfTap1.pressed; hot: bHov.hovered; roseRadius: 16
            anchors.centerIn: parent
            width: 32; height: 32; radius: 16
            color: bHov.hovered ? Theme.soften(Theme.washInk, 0.08) : "transparent"
        }
        MediaGlyph { anchors.centerIn: parent; name: b.glyph; size: b.gsize; color: b.lit ? Theme.tealInk : (bHov.hovered ? Theme.textValue : Theme.textSoft) }
        Rectangle { visible: b.lit; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; width: 4; height: 4; radius: 2; color: Theme.tealInk }
        HoverHandler { id: bHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: rfTap1; onTapped: b.tapped() }
        SetTooltip { visible: bHov.hovered && b.tip.length > 0; side: "above"; text: b.tip; y: -height - 6; z: 100 }
    }

    StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 2; floorOn: true; ground: Theme.elevated }

    // ── left: the song ──
    Row {
        id: left
        anchors.left: parent.left; anchors.leftMargin: Theme.s4
        anchors.verticalCenter: parent.verticalCenter
        width: deck.compact ? parent.width * 0.5 : Math.min(parent.width * 0.29, 330)
        spacing: Theme.s4
        MediaArt {
            id: art
            width: deck.compact ? 44 : 58; height: width
            anchors.verticalCenter: parent.verticalCenter
            art: deck.a.artNow
            seed: deck.a.shownAlbum.length ? deck.a.shownAlbum : (deck.a.shownTitle || "nyxus")
            radius: Theme.r1
            glow: deck.a.isPlaying
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: { if (deck.compact) deck.a.setMini(false); deck.a.go("now"); } }
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: function (ep) { if (deck.a.curTrack) { var g = art.mapToItem(null, ep.position.x, ep.position.y); deck.a.trackMenu([deck.a.curPath], null, g.x, g.y); } } }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: left.width - art.width - Theme.s4 - (heart.visible ? heart.width + Theme.s3 : 0)
            spacing: 2
            Row {
                spacing: Theme.s3
                width: parent.width
                Rectangle {
                    id: srcChip
                    visible: deck.a.otherSource || deck.a.hasSession
                    anchors.verticalCenter: parent.verticalCenter
                    height: 16; radius: 8
                    width: srcT.implicitWidth + 2 * Theme.s3
                    color: Theme.soften(deck.a.otherSource ? Theme.plumFill : Theme.textLabel, 0.25)
                    Text { id: srcT; anchors.centerIn: parent; text: deck.a.otherSource ? MediaSource.sourceLabel : qsTr("Last session"); color: Theme.textValue; font.family: Theme.fNum; font.pixelSize: Theme.tMicro; renderType: Theme.textCrisp }
                }
                Text {
                    width: parent.width - (srcChip.visible ? srcChip.width + Theme.s3 : 0)
                    text: deck.a.shownTitle.length ? deck.a.shownTitle : qsTr("Nothing playing")
                    color: deck.a.shownTitle.length ? Theme.textValue : Theme.textSoft
                    font.family: Theme.fUi; font.pixelSize: Theme.tBody + 1; font.weight: Font.DemiBold
                    elide: Text.ElideRight; renderType: Theme.textCrisp
                }
            }
            Text {
                width: parent.width
                text: deck.a.shownTitle.length ? (deck.a.shownSub + (deck.a.shownAlbum.length ? "  —  " + deck.a.shownAlbum : ""))
                                               : (deck.a.tracks.length ? qsTr("Press play to shuffle your library") : qsTr("Add music to begin"))
                color: subHov.hovered && deck.a.curTrack && deck.a.curTrack.artist ? Theme.textValue : Theme.textSoft
                font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                elide: Text.ElideRight; renderType: Theme.textCrisp
                HoverHandler { id: subHov; cursorShape: deck.a.curTrack && deck.a.curTrack.artist ? Qt.PointingHandCursor : Qt.ArrowCursor }
                TapHandler { enabled: !!(deck.a.curTrack && deck.a.curTrack.artist); onTapped: { if (deck.compact) deck.a.setMini(false); deck.a.openArtist(deck.a.curTrack.artist); } }
            }
        }
        Item {
            id: heart
            visible: !!deck.a.curTrack && !deck.a.curTrack.stream
            width: 28; height: 28
            anchors.verticalCenter: parent.verticalCenter
            readonly property bool on: deck.a.curTrack ? deck.a.lovedOf(deck.a.curTrack) : false
            MediaGlyph { anchors.centerIn: parent; name: heart.on ? "heart-fill" : "heart"; size: 17; color: heart.on ? Theme.weave : (hHov.hovered ? Theme.textValue : Theme.textSoft) }
            HoverHandler { id: hHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: deck.a.love([deck.a.curPath], !heart.on) }
        }
    }

    // ── middle: transport + seek ──
    Column {
        id: mid
        anchors.horizontalCenter: deck.compact ? undefined : parent.horizontalCenter
        anchors.right: deck.compact ? parent.right : undefined
        anchors.rightMargin: deck.compact ? Theme.s4 : 0
        anchors.verticalCenter: parent.verticalCenter
        width: deck.compact ? parent.width * 0.46 : Math.min(parent.width * 0.40, 520)
        spacing: deck.compact ? 0 : 2
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: deck.compact ? Theme.s2 : Theme.s4
            Btn { visible: !deck.compact; glyph: "shuffle"; lit: deck.a.shuffle; tip: deck.a.shuffle ? qsTr("Shuffle is on (S)") : qsTr("Shuffle (S)"); onTapped: deck.a.setShuffle(!deck.a.shuffle) }
            Btn { glyph: "prev"; tip: qsTr("Back — the start of this song, then the one before (Ctrl+←)"); onTapped: deck.a.prev() }
            Item {
                implicitWidth: 42; implicitHeight: 42
                RoseFace {
                    plain: true; roseRadius: height / 2; small: true; on: true; pressed: rfTap2.pressed; hot: playHov.hovered
                    anchors.fill: parent; radius: width / 2
                    color: playHov.hovered ? Theme.tealInk : Theme.soften(Theme.icePrime, deck.a.isPlaying ? 0.95 : 0.85)
                    border.width: 1; border.color: Theme.soften(Theme.textValue, 0.25)
                    Behavior on color { ColorAnimation { duration: Theme.durHover } }
                }
                MediaGlyph { anchors.centerIn: parent; anchors.horizontalCenterOffset: deck.a.isPlaying ? 0 : 1; name: deck.a.isPlaying ? "pause" : "play"; size: 18; color: Theme.rose ? Theme.roseWhite : Theme.void_ }
                HoverHandler { id: playHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: rfTap2; onTapped: deck.a.toggle() }
            }
            Btn { glyph: "next"; tip: qsTr("Next (Ctrl+→)"); onTapped: deck.a.next() }
            Btn {
                visible: !deck.compact
                glyph: deck.a.loopMode === "one" ? "repeat-one" : "repeat"
                lit: deck.a.loopMode !== "off"
                tip: deck.a.loopMode === "one" ? qsTr("Repeat this song (R)") : deck.a.loopMode === "all" ? qsTr("Repeat all (R)") : qsTr("Repeat (R)")
                onTapped: deck.a.cycleLoop()
            }
        }
        RowLayout {
            width: parent.width
            spacing: Theme.s3
            Text {
                Layout.preferredWidth: 42
                horizontalAlignment: Text.AlignRight
                text: ML.fmtTime(seek.dragging ? seek.dragFrac * deck.a.lenSec : deck.a.posSec)
                color: Theme.textLabel; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }); renderType: Theme.textCrisp
            }
            Item {
                id: seek
                Layout.fillWidth: true
                Layout.preferredHeight: 18
                property bool dragging: false
                property real dragFrac: 0
                readonly property real frac: seek.dragging ? seek.dragFrac : deck.a.progress
                readonly property bool live: deck.a.lenSec > 0
                Rectangle {
                    id: track
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: seekHov.hovered || seek.dragging ? 6 : 4
                    radius: height / 2
                    color: Theme.soften(Theme.washInk, 0.10)
                    Behavior on height { NumberAnimation { duration: Theme.durHover } }
                    Rectangle {
                        visible: seekHov.hovered && seek.live && !seek.dragging
                        width: parent.width * seekHov.hx; height: parent.height; radius: parent.radius
                        color: Theme.soften(Theme.washInk, 0.12)
                    }
                    Rectangle {
                        width: Math.max(parent.height, parent.width * seek.frac); height: parent.height; radius: parent.radius
                        visible: seek.live
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.soften(Theme.icePrime, 0.85) }
                            GradientStop { position: 1; color: Theme.tealInk }
                        }
                    }
                }
                Rectangle {
                    visible: seek.live && (seekHov.hovered || seek.dragging)
                    anchors.verticalCenter: parent.verticalCenter
                    x: Math.max(0, Math.min(parent.width - width, parent.width * seek.frac - width / 2))
                    width: 14; height: 14; radius: 7
                    color: Theme.textValue
                    border.width: 2; border.color: Theme.weaveGlow
                }
                // the time under the pointer
                Rectangle {
                    visible: seek.live && (seekHov.hovered || seek.dragging)
                    readonly property real f: seek.dragging ? seek.dragFrac : seekHov.hx
                    x: Math.max(-20, Math.min(parent.width - width + 20, parent.width * f - width / 2))
                    y: -height - 6
                    width: bubT.implicitWidth + 2 * Theme.s3; height: 22; radius: 6
                    color: Theme.soften(Theme.elevated, 0.97)
                    border.width: 1; border.color: Theme.soften(Theme.seamInk, Theme.aFocus)
                    z: 20
                    Text { id: bubT; anchors.centerIn: parent; text: ML.fmtTime(parent.f * deck.a.lenSec); color: Theme.textValue; font.family: Theme.fNum; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                }
                HoverHandler {
                    id: seekHov
                    property real hx: 0
                    cursorShape: seek.live ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onPointChanged: seekHov.hx = Math.max(0, Math.min(1, point.position.x / Math.max(1, seek.width)))
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: seek.live
                    preventStealing: true
                    function fr(mx) { return Math.max(0, Math.min(1, mx / Math.max(1, width))); }
                    onPressed: function (m) { seek.dragging = true; seek.dragFrac = fr(m.x); }
                    onPositionChanged: function (m) { if (pressed) seek.dragFrac = fr(m.x); }
                    onReleased: function (m) { seek.dragging = false; deck.a.seekFrac(fr(m.x)); }
                    onCanceled: seek.dragging = false
                    onWheel: function (w) { deck.a.seekBy(w.angleDelta.y > 0 ? 5 : -5); }
                }
            }
            Text {
                Layout.preferredWidth: 42
                text: deck.a.curTrack && deck.a.curTrack.stream ? qsTr("LIVE") : ML.fmtTime(deck.a.lenSec)
                color: Theme.textLabel; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }); renderType: Theme.textCrisp
            }
        }
    }

    // ── right: where it goes ──
    Row {
        id: right
        visible: !deck.compact
        anchors.right: parent.right; anchors.rightMargin: Theme.s4
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s2
        Btn { glyph: "lyrics"; lit: deck.a.page === "now" && deck.a.nowTab === "lyrics"; tip: qsTr("Lyrics (Ctrl+L)"); onTapped: { deck.a.nowTab = "lyrics"; deck.a.go("now"); } }
        Btn { glyph: "queue"; lit: deck.a.page === "queue"; tip: qsTr("Up Next (Ctrl+U)"); onTapped: deck.a.page === "queue" ? deck.a.back() : deck.a.go("queue") }
        Item {
            id: outBtn
            implicitWidth: 34; implicitHeight: 34
            readonly property bool custom: deck.a.device !== "auto" && deck.a.device.length > 0
            SetGlyph { anchors.centerIn: parent; name: "headphones"; size: 16; color: outBtn.custom ? Theme.tealInk : (oHov.hovered ? Theme.textValue : Theme.textSoft) }
            HoverHandler { id: oHov; cursorShape: Qt.PointingHandCursor }
            SetTooltip { visible: oHov.hovered; side: "above"; text: qsTr("Output device"); y: -height - 6; z: 100 }
            TapHandler { onTapped: { var g = outBtn.mapToItem(null, 0, 0); deck.a.deviceMenu(g.x, g.y - 8); } }
        }
        Item {
            id: muteBtn
            implicitWidth: 30; implicitHeight: 34
            MediaGlyph {
                anchors.centerIn: parent
                name: deck.a.muted || deck.a.volume <= 0 ? "mute" : (deck.a.volume < 45 ? "vol-low" : "vol")
                size: 17
                color: deck.a.muted ? Theme.weaveGlow : (mHov.hovered ? Theme.textValue : Theme.textSoft)
            }
            HoverHandler { id: mHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: deck.a.toggleMute() }
            WheelHandler { onWheel: function (w) { deck.a.setVolume(deck.a.volume + (w.angleDelta.y > 0 ? 5 : -5)); } }
        }
        Item {
            id: vol
            width: 96; height: 34
            property bool dragging: false
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 4; radius: 2
                color: Theme.shelfDeep
                Rectangle { width: parent.width * Math.max(0, Math.min(1, deck.a.volume / 100)); height: parent.height; radius: 2; color: deck.a.muted ? Theme.textLabel : Theme.icePrime }
            }
            Rectangle {
                visible: vHov.hovered || vol.dragging
                anchors.verticalCenter: parent.verticalCenter
                x: Math.max(0, Math.min(parent.width - width, parent.width * deck.a.volume / 100 - width / 2))
                width: 12; height: 12; radius: 6
                color: Theme.textValue; border.width: 2; border.color: Theme.weaveGlow
            }
            Text {
                visible: vHov.hovered || vol.dragging
                anchors.horizontalCenter: parent.horizontalCenter
                y: -10
                text: Math.round(deck.a.volume) + "%"
                color: Theme.textSoft; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
            }
            HoverHandler { id: vHov; cursorShape: Qt.PointingHandCursor }
            MouseArea {
                anchors.fill: parent
                preventStealing: true
                function v(mx) { return Math.max(0, Math.min(100, mx / Math.max(1, width) * 100)); }
                onPressed: function (m) { vol.dragging = true; deck.a.setVolume(v(m.x)); }
                onPositionChanged: function (m) { if (pressed) deck.a.setVolume(v(m.x)); }
                onReleased: vol.dragging = false
                onWheel: function (w) { deck.a.setVolume(deck.a.volume + (w.angleDelta.y > 0 ? 5 : -5)); }
            }
        }
        Btn { glyph: "mini"; tip: qsTr("Mini player (Ctrl+M)"); onTapped: deck.a.setMini(true) }
    }
}
