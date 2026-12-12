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
    signal activated()

    Layout.fillWidth: true
    implicitHeight: 118
    implicitWidth: 220
    clip: true

    readonly property color iceHair: Theme.swaSeamInk
    readonly property bool hot: cardHov.hovered || card.selected

    HoverHandler { id: cardHov; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: card.activated() }

    scale: Theme.rose ? 1 : tap.pressed ? 0.985 : (cardHov.hovered ? 1.012 : 1.0)     // ROSE: a scaled plate blurs its 1 px rim
    Behavior on scale {
        NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
    }

    // v2 (2026-11-25): an etched tile (cut 12) with a caps label, a SetNum
    // value and a SetPips bar. Same API as before.
    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
        anchors.fill: parent
        cut: Theme.instChamferTile
        edge: card.hot ? FaceKit.instLine : FaceKit.instLineSoft
        fill: card.hot ? FaceKit.instWashHot : FaceKit.instWash
        on: card.selected                                   // ROSE: hover wakes the rim, only the chosen card is lit
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.s4
        spacing: Theme.s2

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: card.kicker
                color: FaceKit.instDim
                font.family: Theme.swaNum; font.features: Theme.swaTnum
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
                font.family: Theme.swaNum; font.features: Theme.swaTnum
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
            SetNum { family: Theme.swaTech; weight: Theme.swaHeroW(Font.DemiBold);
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
                font.family: Theme.swaNum; font.features: Theme.swaTnum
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
        }

        Item { Layout.fillHeight: true }
    }
}
