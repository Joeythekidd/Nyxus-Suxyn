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
            color: bHov.hovered ? Theme.soften(Theme.swaWashInk, 0.08) : "transparent"
        }
        MediaGlyph { anchors.centerIn: parent; name: b.glyph; size: b.gsize; color: b.lit ? Theme.swaTealInk : (bHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft) }
        Rectangle { visible: b.lit; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; width: 4; height: 4; radius: 2; color: Theme.swaTealInk }
        HoverHandler { id: bHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: rfTap1; onTapped: b.tapped() }
        SetTooltip { mx: Theme.mx; visible: bHov.hovered && b.tip.length > 0; side: "above"; text: b.tip; y: -height - 6; z: 100 }
    }

    SwaSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 2; floorOn: true; ground: Theme.swaElevated }

    // ── left: the song ──
    Row {
        id: left
        anchors.left: parent.left; anchors.leftMargin: Theme.s4
        anchors.verticalCenter: parent.verticalCenter
        width: deck.compact ? parent.width * 0.5 : Math.min(parent.width * 0.29, 330)
        spacing: Theme.s4
        MediaArt { bleed: Theme.mxBleed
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
                Rectangle { property color swaInk: Theme.swaFill(deck.a.otherSource ? Theme.swaPlumFill : Theme.swaTextLabel, 0.25); SwaPool {}
                    id: srcChip
                    visible: deck.a.otherSource || deck.a.hasSession
                    anchors.verticalCenter: parent.verticalCenter
                    height: 16; radius: 8
                    width: srcT.implicitWidth + 2 * Theme.s3
                    color: Theme.mxBleed ? "transparent" : Theme.soften(deck.a.otherSource ? Theme.swaPlumFill : Theme.swaTextLabel, 0.25)
                    Text { id: srcT; anchors.centerIn: parent; text: deck.a.otherSource ? MediaSource.sourceLabel : qsTr("Last session"); color: Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro; renderType: Theme.textCrisp }
                }
                Text {
                    width: parent.width - (srcChip.visible ? srcChip.width + Theme.s3 : 0)
                    text: deck.a.shownTitle.length ? deck.a.shownTitle : qsTr("Nothing playing")
                    color: deck.a.shownTitle.length ? Theme.swaTextValue : Theme.swaTextSoft
                    font.family: Theme.fUi; font.pixelSize: Theme.tBody + 1; font.weight: Font.DemiBold
                    elide: Text.ElideRight; renderType: Theme.textCrisp
                }
            }
            Text {
                width: parent.width
                text: deck.a.shownTitle.length ? (deck.a.shownSub + (deck.a.shownAlbum.length ? "  —  " + deck.a.shownAlbum : ""))
                                               : (deck.a.tracks.length ? qsTr("Press play to shuffle your library") : qsTr("Add music to begin"))
                color: subHov.hovered && deck.a.curTrack && deck.a.curTrack.artist ? Theme.swaTextValue : Theme.swaTextSoft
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
            MediaGlyph { anchors.centerIn: parent; name: heart.on ? "heart-fill" : "heart"; size: 17; color: heart.on ? Theme.swaWeave : (hHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft) }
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
                Accessible.role: Accessible.Button
                Accessible.name: (deck.a && deck.a.isPlaying) ? qsTr("Pause") : qsTr("Play")
                Accessible.onPressAction: deck.a.toggle()
                RoseFace { bare: Theme.mxBleed; SwaPlate { solid: true }
                    plain: true; roseRadius: height / 2; small: true; on: true; pressed: rfTap2.pressed; hot: playHov.hovered
                    anchors.fill: parent; radius: width / 2
                    color: playHov.hovered ? Theme.swaTealInk : Theme.soften(Theme.swaIcePrime, deck.a.isPlaying ? 0.95 : 0.85)
                    border.width: 1; border.color: Theme.soften(Theme.swaTextValue, 0.25)
                    Behavior on color { ColorAnimation { duration: Theme.durHover } }
                }
                MediaGlyph { anchors.centerIn: parent; anchors.horizontalCenterOffset: deck.a.isPlaying ? 0 : 1; name: deck.a.isPlaying ? "pause" : "play"; size: 18; color: Theme.mxBleed ? Theme.swaOnyx : Theme.rose ? Theme.swaRoseWhite : Theme.swaVoid }
                HoverHandler { id: playHov; cursorShape: Qt.PointingHandCursor }
                SetTooltip { mx: Theme.mx; visible: playHov.hovered; side: "above"; text: (deck.a && deck.a.isPlaying) ? qsTr("Pause") : qsTr("Play"); y: -height - 6; z: 100 }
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
                // black from the glass: the time under the pointer is read HERE, in the deck's own time label (lit while
                // it shows it), with its mark on the line. No floating bubble: it sat on top of the transport buttons.
                readonly property bool peek: Theme.mxBleed && seek.live && seekHov.hovered && !seek.dragging
                text: ML.fmtTime(seek.dragging ? seek.dragFrac * deck.a.lenSec : peek ? seekHov.hx * deck.a.lenSec : deck.a.posSec)
                color: seek.dragging || peek ? Theme.swaTextValue : Theme.swaTextLabel; font.family: Theme.swaNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }); renderType: Theme.textCrisp
            }
            Item {
                id: seek
                Layout.fillWidth: true
                Layout.preferredHeight: 18
                property bool dragging: false
                property real dragFrac: 0
                readonly property real frac: seek.dragging ? seek.dragFrac : deck.a.progress
                readonly property bool live: deck.a.lenSec > 0
                // black from the glass: the kit's own bar (one track, the light building to the playhead) in place of the
                // deck's private groove. The mark is the time under the pointer; the point grows when it is held.
                MbBar {
                    visible: Theme.mxBleed
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    value: seek.live ? seek.frac : 0
                    knob: seek.live
                    knobD: seek.dragging ? 14 : (seekHov.hovered ? 11 : 9)
                }
                // where the pointer is on the line: one short stroke of light, so the time in the label has a place
                Rectangle {
                    visible: Theme.mxBleed && seek.live && seekHov.hovered && !seek.dragging
                    x: Math.round(seekHov.hx * parent.width - width / 2)
                    anchors.verticalCenter: parent.verticalCenter
                    width: 2; height: 11; radius: 1
                    color: Theme.mbA(0.85)
                }
                Rectangle { property color swaInk: Theme.swaFill(Theme.swaWashInk, 0.10); SwaPool {}
                    id: track
                    visible: !Theme.mxBleed
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: seekHov.hovered || seek.dragging ? 6 : 4
                    radius: height / 2
                    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWashInk, 0.10)
                    Behavior on height { NumberAnimation { duration: Theme.durHover } }
                    Rectangle { property color swaInk: Theme.swaFill(Theme.swaWashInk, 0.12); SwaPool {}
                        visible: seekHov.hovered && seek.live && !seek.dragging
                        width: parent.width * seekHov.hx; height: parent.height; radius: parent.radius
                        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWashInk, 0.12)
                    }
                    Rectangle {
                        width: Math.max(parent.height, parent.width * seek.frac); height: parent.height; radius: parent.radius
                        visible: seek.live
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.soften(Theme.swaIcePrime, 0.85) }
                            GradientStop { position: 1; color: Theme.swaTealInk }
                        }
                    }
                }
                Rectangle {
                    visible: !Theme.mxBleed && seek.live && (seekHov.hovered || seek.dragging)
                    anchors.verticalCenter: parent.verticalCenter
                    x: Math.max(0, Math.min(parent.width - width, parent.width * seek.frac - width / 2))
                    width: 14; height: 14; radius: 7
                    color: Theme.swaTextValue
                    border.width: 2; border.color: Theme.mxBleed ? "transparent" : Theme.swaWeaveGlow
                }
                // the time under the pointer
                Rectangle { property color swaInk: Theme.swaFill(Theme.swaElevated, 0.97); SwaPool {}
                    visible: !Theme.mxBleed && seek.live && (seekHov.hovered || seek.dragging)
                    readonly property real f: seek.dragging ? seek.dragFrac : seekHov.hx
                    x: Math.max(-20, Math.min(parent.width - width + 20, parent.width * f - width / 2))
                    y: -height - 6
                    width: bubT.implicitWidth + 2 * Theme.s3; height: 22; radius: 6
                    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaElevated, 0.97)
                    border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, Theme.aFocus)
                    z: 20
                    Text { id: bubT; anchors.centerIn: parent; text: ML.fmtTime(parent.f * deck.a.lenSec); color: Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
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
                color: Theme.swaTextLabel; font.family: Theme.swaNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }); renderType: Theme.textCrisp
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
            SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: "headphones"; size: 16; color: outBtn.custom ? Theme.swaTealInk : (oHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft) }
            HoverHandler { id: oHov; cursorShape: Qt.PointingHandCursor }
            SetTooltip { mx: Theme.mx; visible: oHov.hovered; side: "above"; text: qsTr("Output device"); y: -height - 6; z: 100 }
            TapHandler { onTapped: { var g = outBtn.mapToItem(null, 0, 0); deck.a.deviceMenu(g.x, g.y - 8); } }
        }
        Item {
            id: muteBtn
            implicitWidth: 30; implicitHeight: 34
            Accessible.role: Accessible.Button
            Accessible.name: (deck.a && deck.a.muted) ? qsTr("Unmute") : qsTr("Mute")
            Accessible.onPressAction: deck.a.toggleMute()
            MediaGlyph {
                anchors.centerIn: parent
                name: deck.a.muted || deck.a.volume <= 0 ? "mute" : (deck.a.volume < 45 ? "vol-low" : "vol")
                size: 17
                color: deck.a.muted ? Theme.swaWeaveGlow : (mHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft)
            }
            HoverHandler { id: mHov; cursorShape: Qt.PointingHandCursor }
            SetTooltip { mx: Theme.mx; visible: mHov.hovered; side: "above"; text: (deck.a && deck.a.muted) ? qsTr("Unmute") : qsTr("Mute"); y: -height - 6; z: 100 }
            TapHandler { onTapped: deck.a.toggleMute() }
            WheelHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad; property real acc: 0; onWheel: function (w) { acc += w.angleDelta.y; if (Math.abs(acc) < 120) return; var up = acc > 0; acc = 0; deck.a.setVolume(deck.a.volume + (up ? 5 : -5)); } }
        }
        Item {
            id: vol
            width: 96; height: 34
            property bool dragging: false
            // black from the glass: the same bar as the seek line; muted = the light goes out, the point stays where it was
            MbBar {
                visible: Theme.mxBleed
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                value: deck.a.muted ? 0 : deck.a.volume / 100
                knob: !deck.a.muted || vHov.hovered || vol.dragging
                knobD: vol.dragging ? 14 : (vHov.hovered ? 11 : 9)
                opacity: deck.a.muted ? 0.6 : 1
            }
            Rectangle {
                visible: !Theme.mxBleed
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 4; radius: 2
                color: Theme.swaShelfDeep
                Rectangle { width: parent.width * Math.max(0, Math.min(1, deck.a.volume / 100)); height: parent.height; radius: 2; color: deck.a.muted ? Theme.swaTextLabel : Theme.swaIcePrime }
            }
            Rectangle {
                visible: !Theme.mxBleed && (vHov.hovered || vol.dragging)
                anchors.verticalCenter: parent.verticalCenter
                x: Math.max(0, Math.min(parent.width - width, parent.width * deck.a.volume / 100 - width / 2))
                width: 12; height: 12; radius: 6
                color: Theme.swaTextValue; border.width: 2; border.color: Theme.mxBleed ? "transparent" : Theme.swaWeaveGlow
            }
            Text {
                visible: vHov.hovered || vol.dragging
                anchors.horizontalCenter: parent.horizontalCenter
                y: -10
                text: Math.round(deck.a.volume) + "%"
                color: Theme.swaTextSoft; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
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
