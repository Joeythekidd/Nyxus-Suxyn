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

    implicitWidth: b.mark.length ? Math.max(b.size, markText.implicitWidth + 2 * Theme.s4) : b.size
    implicitHeight: b.size
    width: implicitWidth
    height: implicitHeight
    readonly property color ink: b.on ? (b.warm ? Theme.gold : Theme.accent) : Theme.text

    SmoothRect {
        anchors.fill: parent
        radius: height / 2
        color: b.on ? Theme.soften(b.warm ? Theme.gold : Theme.accent, 0.18) : "transparent"
    }
    HoverWash {
        anchors.fill: parent
        radius: height / 2
        hovered: hh.hovered
        pressed: tap.pressed
    }
    SetGlyph {
        visible: b.icon.length > 0 && !b.mark.length
        anchors.centerIn: parent
        name: b.icon.length ? b.icon : "gear"
        size: 18
        color: b.ink
    }
    Text {
        id: markText
        visible: b.mark.length > 0
        anchors.centerIn: parent
        text: b.mark
        color: b.ink
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
        font.weight: Font.DemiBold
        renderType: Theme.textCrisp
    }
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    TapHandler {
        id: tap
        onTapped: b.tapped()
        onPressedChanged: b.pressedChanged2(tap.pressed)
    }
    // the name, above the button after a short hover
    Rectangle {
        id: tipBox
        visible: b.tip.length > 0 && tipTimer.shown
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.top
        anchors.bottomMargin: Theme.s3
        width: tipLabel.implicitWidth + 2 * Theme.s4
        height: tipLabel.implicitHeight + 2 * Theme.s2
        radius: Theme.r1
        z: 50
        color: Theme.soften(Theme.void_, 0.92)
        border.width: Theme.hair
        border.color: Theme.soften(Theme.lookSeam, 0.7)
        Text {
            id: tipLabel
            anchors.centerIn: parent
            text: b.tip
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption + 1
            renderType: Theme.textCrisp
        }
    }
    Timer {
        id: tipTimer
        property bool shown: false
        interval: 550
        running: hh.hovered && !tipTimer.shown
        onTriggered: tipTimer.shown = true
    }
    Connections { target: hh; function onHoveredChanged() { if (!hh.hovered) tipTimer.shown = false; } }
}
