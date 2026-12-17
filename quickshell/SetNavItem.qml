// Nyxus Suxyn — one Settings SIDEBAR entry (TRK-4300, OS-style frame).
// Icon + label; selected = ice wash + pip, the same recipe SetRow uses for
// hover, so it follows both looks without a colour of its own.
import QtQuick
import QtQuick.Layouts

Item {
    id: nav
    property string glyph: ""
    property string title: ""
    property bool selected: false
    property bool focusRing: false
    property bool muted: false
    property string trail: ""          // e.g. chevron for a collapsed group
    property int badge: 0
    signal activated()

    readonly property color iceWash: Theme.paintLayers.glacier[3]
    readonly property color icePip: Theme.mix(Qt.color(Theme.stateLayer[0]), Theme.swTealGlow, 0.30)

    Layout.fillWidth: true
    implicitHeight: 38

    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed): selected = the deepest pool + a 5 px white point on the right; hover = the
    // pool answers (deepens + spreads); focus = a 1.5 px white ring; icon and label are plum-white, white when chosen.
    readonly property bool bleed: Theme.mxBleed
    MbPool { visible: nav.bleed; anchors.fill: parent; kind: nav.selected ? "deep" : "none"; radius: 12; wear: false
        feather: nav.selected ? [14, 6, 1] : Theme.mbHover; hover: hov.hovered && !nav.selected; focused: nav.activeFocus }
    MbMark { visible: nav.bleed; on: nav.selected }
    // Midnight Ink: the selected item is a brighter matte tile with a thin ice marker on its left edge
    Loader { active: !nav.bleed && Theme.rose && nav.selected; visible: active; anchors.fill: parent
        sourceComponent: SmoothRect { radius: Theme.rPlate      // C1: analytic edge
            color: Theme.matteControlHover; border.width: 1; border.color: Theme.threeBlacks ? Theme.tbEdgeRaised : Theme.matteHairline
            Rectangle { x: 0; y: 9; width: 2; height: parent.height - 18; radius: 1; color: Theme.threeBlacks ? Theme.tbOnMark : Theme.accentIceDim } } }   // 12-11: chosen = Raised + the cream mark
    Loader { active: Theme.rose && !nav.bleed; visible: active; anchors.fill: parent
        sourceComponent: HoverWash { rose: Theme.rose; radius: Theme.rPlate; hovered: hov.hovered && !nav.selected } }
    Loader { active: !nav.bleed && !Theme.rose && (nav.selected || hov.hovered); visible: active; anchors.fill: parent
        sourceComponent: Rectangle {
            radius: Theme.r1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.soften(nav.iceWash, nav.selected ? 0.42 : 0.22) }
                GradientStop { position: 1.0; color: Theme.soften(nav.iceWash, nav.selected ? 0.16 : 0.04) }
            }
            border.width: nav.selected ? 1 : 0
            border.color: Theme.soften(Theme.uiSeam, 0.35)
        } }

    Rectangle {
        visible: nav.selected && !Theme.rose && !nav.bleed
        width: 3
        height: 18
        radius: 1.5
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.weave
    }

    Rectangle {
        anchors.fill: parent
        visible: nav.focusRing && !nav.bleed
        radius: Theme.r1
        color: "transparent"
        border.width: 1
        border.color: Theme.rose ? Theme.ringInk : Theme.soften(Theme.tokenAccentInteractive, 0.7)
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.s5
        anchors.rightMargin: Theme.s4
        spacing: Theme.s5

        Text {
            renderType: Theme.textCrisp
            Layout.preferredWidth: 20
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: nav.glyph
            font.family: Theme.fIcon
            font.pixelSize: Theme.tBody
            font.weight: Font.Black
            color: nav.bleed ? (nav.selected || hov.hovered ? Theme.mbW : nav.muted ? Theme.mbT3 : Theme.mbT2)
                 : nav.selected ? Theme.icePeak
                 : nav.muted ? Theme.textLabel : Theme.textSoft
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: nav.title
            elide: Text.ElideRight
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            font.weight: nav.selected ? Font.DemiBold : Font.Normal
            color: nav.bleed ? (nav.selected || hov.hovered ? Theme.mbW : nav.muted ? Theme.mbT3 : Theme.mbT1)
                 : nav.selected ? Theme.textValue : nav.muted ? Theme.textLabel : Theme.textSoft
        }
        Rectangle {
            visible: nav.badge > 0
            implicitWidth: Math.max(20, badgeText.implicitWidth + 10)
            implicitHeight: 18
            radius: 9
            color: nav.bleed ? Theme.mbW : Theme.rose ? Theme.roseBadgeInk : Theme.soften(Theme.tokenAccentInteractive, 0.22)
            border.width: nav.bleed ? 0 : 1
            border.color: Theme.rose ? Theme.soften(Theme.roseBlush, 0.55) : Theme.soften(Theme.tokenAccentInteractive, 0.6)
            Text {
                renderType: Theme.textCrisp
                id: badgeText
                anchors.centerIn: parent
                text: nav.badge
                font.family: Theme.fNum
                font.pixelSize: Theme.tMicro
                color: nav.bleed ? Theme.mbK0 : Theme.textValue
            }
        }
        Text {
            renderType: Theme.textCrisp
            visible: nav.trail !== ""
            text: nav.trail
            font.family: Theme.fIcon
            font.pixelSize: Theme.tCaption
            font.weight: Font.Black
            color: nav.bleed ? Theme.mbT3 : Theme.textLabel
        }
    }

    // B7: keyboard + screen reader
    activeFocusOnTab: nav.enabled && nav.visible
    Accessible.role: Accessible.Button
    Accessible.name: nav.title
    Accessible.focusable: true
    Accessible.onPressAction: nav.activated()
    Keys.onReturnPressed: nav.activated()
    Keys.onEnterPressed: nav.activated()
    Keys.onSpacePressed: nav.activated()
    Loader { active: nav.activeFocus && !nav.bleed; visible: active; anchors.fill: parent
        sourceComponent: SmoothRect {
            radius: Theme.r2; color: "transparent"
            border.width: Theme.focusW; border.color: Theme.rose ? Theme.ringInk : Theme.soften(Theme.tokenAccentInteractive, Theme.focusA)
        } }
    HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: nav.activated() }
}
