import QtQuick

// A round glass button for Photos' floating capsules: a glyph (or a short mark), lit when `on`, the shared
// hover wash, and a tooltip that names it after a short hover.
Item {
    id: b
    property string icon: ""
    property string mark: ""
    property string tip: ""
    property bool on: false
    property bool warm: false             // copper/gold for warm states (a favourite)
    property int size: 36
    signal tapped()
    signal pressedChanged2(bool down)

    opacity: b.enabled ? 1 : 0.35
    property bool primary: false          // the one verb of a bar (Save a copy): filled
    implicitWidth: b.mark.length ? Math.max(b.size, face.implicitWidth + 2 * Theme.s4) : b.size
    implicitHeight: b.size
    width: implicitWidth
    height: implicitHeight
    readonly property color ink: Theme.mxBleed ? (b.primary ? Theme.swaOnyx : Theme.swaW) : Theme.rose ? (b.primary || b.on ? Theme.swaRoseWhite : Theme.swaTextValue) : b.primary ? Theme.swaVoid : (b.on ? (b.warm ? Theme.swaWeaveGlow : Theme.swaAccInk) : Theme.swaTextValue)

    RoseFace { bare: Theme.mxBleed; SwaPlate { solid: b.primary }
        visible: !Theme.rose || b.primary || b.on
        small: true; roseRadius: height / 2; on: b.primary || b.on; hot: hh.hovered; pressed: tap.pressed; spillA: 0.6
        anchors.fill: parent
        radius: height / 2
        color: b.primary ? Theme.swaAccInk : (b.on ? Theme.soften(b.warm ? Theme.swaWeave : Theme.swaAccInk, 0.2) : "transparent")
    }
    HoverWash {
        rose: Theme.rose
        anchors.fill: parent
        radius: height / 2
        hovered: hh.hovered
        pressed: tap.pressed
    }
    Row {
        id: face
        anchors.centerIn: parent
        spacing: Theme.s2
        SetGlyph { mx: Theme.mx
            visible: b.icon.length > 0
            anchors.verticalCenter: parent.verticalCenter
            name: b.icon.length ? b.icon : "gear"
            size: 18
            color: b.ink
        }
        Text {
            visible: b.mark.length > 0
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: b.mark
            color: b.ink
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            font.weight: Font.DemiBold
            renderType: Theme.textCrisp
        }
    }
    // keyboard (M-40): reachable with Tab, Space / Enter press it, a ring shows where it is
    Accessible.role: Accessible.Button
    Accessible.name: b.mark.length > 0 ? b.mark : b.tip
    Accessible.focusable: true
    Accessible.onPressAction: b.tapped()
    activeFocusOnTab: b.enabled
    Keys.onSpacePressed: b.tapped()
    Keys.onReturnPressed: b.tapped()
    Keys.onEnterPressed: b.tapped()
    FocusRing { anchors.fill: parent; radius: height / 2; active: b.activeFocus }
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    TapHandler {
        id: tap
        onTapped: b.tapped()
        onPressedChanged: b.pressedChanged2(tap.pressed)
    }
    function tipRoomAbove() {
        var room = b.mapToItem(null, 0, 0).y;
        for (var p = b.parent; p; p = p.parent) {
            if (p.clip) room = Math.min(room, b.mapToItem(p, 0, 0).y);
        }
        return room;
    }
    // the name, above the button after a short hover (or below when headroom above is clipped)
    Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.92); SwaPool {}
        id: tipBox
        visible: b.tip.length > 0 && tipTimer.shown
        anchors.horizontalCenter: parent.horizontalCenter
        y: tipTimer.below ? b.height + Theme.s3 : -(tipBox.height + Theme.s3)
        width: tipLabel.implicitWidth + 2 * Theme.s4
        height: tipLabel.implicitHeight + 2 * Theme.s2
        radius: Theme.r1
        z: 50
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.92)
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, 0.7)
        Text {
            id: tipLabel
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: b.tip
            color: Theme.swaTextValue
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption + 1
            renderType: Theme.textCrisp
        }
    }
    Timer {
        id: tipTimer
        property bool shown: false
        property bool below: false
        interval: 550
        running: hh.hovered && !tipTimer.shown
        onTriggered: {
            tipTimer.below = b.tipRoomAbove() < tipBox.height + Theme.s3 + Theme.s2;
            tipTimer.shown = true;
        }
    }
    Connections { target: hh; function onHoveredChanged() { if (!hh.hovered) tipTimer.shown = false; } }
}
