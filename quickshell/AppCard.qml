pragma ComponentBehavior: Bound
// Luxury instrument card for glass apps. Pane + swell + GlassEdge body 0
// + glacier[4] seam. glacier[0] is hover rim only. Magma pip is rare.
import QtQuick
import QtQuick.Layouts

Item {
    id: card

    property string kicker: ""
    property string value: ""
    property string unit: ""
    property string telemetry: ""
    property string pipKind: "off"   // ice | amber | magma | off
    property bool live: false
    property bool selected: false
    property real fill: -1
    property bool usage: false       // T-0191: the fill says how much is used: the one meter fill, wine into copper (SetPips.usage)
    signal activated()

    Layout.fillWidth: true
    implicitHeight: 118
    implicitWidth: 220
    clip: true

    readonly property color iceHair: Theme.swaSeamInk
    readonly property bool hot: cardHov.hovered || card.selected

    HoverHandler { id: cardHov; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: card.activated() }

    scale: Theme.rose || card.framed ? 1 : tap.pressed ? 0.985 : (cardHov.hovered ? 1.012 : 1.0)     // ROSE: a scaled plate blurs its 1 px rim (and the Board's hairline)
    Behavior on scale {
        NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
    }

    // v2 (2026-11-25): an etched tile (cut 12) with a caps label, a SetNum
    // value and a SetPips bar. Same API as before.
    // T-0215: under the black glass the card is the Control Board's frame on the window's one glass: its name and its
    // telemetry stand in the line, and the line lifts for the card under the pointer and the chosen one.
    readonly property bool framed: Theme.mxBleed
    readonly property bool headed: card.framed && card.kicker.length > 0
    BoardFrame {
        id: cardFrame
        anchors.fill: parent
        title: card.kicker
        note: card.telemetry
        lit: card.hot
    }
    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
        visible: !card.framed
        anchors.fill: parent
        cut: Theme.instChamferTile
        edge: card.hot ? FaceKit.instLine : FaceKit.instLineSoft
        fill: card.hot ? FaceKit.instWashHot : FaceKit.instWash
        on: card.selected                                   // ROSE: hover wakes the rim, only the chosen card is lit
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.s4
        anchors.topMargin: card.headed ? 0 : Theme.s4
        spacing: Theme.s2

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: card.headed ? cardFrame.capH : -1
            opacity: card.framed ? 0 : 1          // the frame prints both; these keep the place and stay for a screen reader
            Text {
                Layout.fillWidth: true
                text: card.kicker
                color: FaceKit.instDim
                font.family: Theme.fUi; font.features: ({ "tnum": 1 })
                font.pixelSize: Theme.instTLabel
                font.weight: Font.DemiBold
                font.letterSpacing: 0.16 * Theme.instTLabel
                elide: Text.ElideRight
                renderType: Theme.textRender
            }
            Text {
                visible: card.telemetry.length > 0
                text: card.telemetry
                color: FaceKit.instMuted
                font.family: Theme.fUi; font.features: ({ "tnum": 1 })
                font.pixelSize: Theme.instTCap
                elide: Text.ElideRight
                Layout.maximumWidth: 88
                renderType: Theme.textRender
            }
        }

        Row {
            spacing: Theme.s2
            Layout.fillWidth: true
            clip: true
            SetNum { family: Theme.fUi; weight: Theme.swaHeroW(Font.DemiBold);
                id: valNum
                text: card.value
                size: Theme.instTNum
            }
            Text {
                visible: card.unit.length > 0
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.s1
                text: card.unit
                color: FaceKit.instDim
                font.family: Theme.fUi; font.features: ({ "tnum": 1 })
                font.pixelSize: Theme.instTCap
                font.weight: Font.Medium
                renderType: Theme.textRender
            }
        }

        SetPips {
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.instPipH
            visible: card.fill >= 0
            frac: Math.max(0, Math.min(1, card.fill))
            usage: card.usage
        }

        Item { Layout.fillHeight: true }
    }
}
