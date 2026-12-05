pragma ComponentBehavior: Bound
// Luxury instrument card for glass apps. Pane + swell + GlassEdge body 0
// + glacier[4] seam. glacier[0] is hover rim only. Magma pip is rare.
import QtQuick
import QtQuick.Layouts

Item {
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: card.unit.length > 0 ? card.kicker + ", " + card.value + " " + card.unit : card.kicker + ", " + card.value
    Accessible.focusable: true
    Accessible.onPressAction: card.activated()
    Keys.onReturnPressed: function (e) { card.activated(); e.accepted = true; }
    Keys.onSpacePressed: function (e) { card.activated(); e.accepted = true; }
    FocusRing { anchors.fill: parent; radius: Theme.r2; active: parent.activeFocus }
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

    readonly property color iceHair: Theme.lookSeam
    readonly property bool hot: cardHov.hovered || card.selected

    HoverHandler { id: cardHov; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: card.activated() }

    // hover grows sharp (owner 12-04): this item keeps its layout size; `cardFace` below is its real, whole-pixel size
    property real hv: tap.pressed ? 0.985 : (cardHov.hovered ? 1.012 : 1.0)
    Behavior on hv {
        NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
    }

    Item {
        id: cardFace
        anchors.centerIn: parent
        width: Theme.grow(parent.width, card.hv); height: Theme.grow(parent.height, card.hv)
        clip: true
        // v2 (2026-11-25): an etched tile (cut 12) with a caps label, a SetNum
        // value and a SetPips bar. Same API as before.
        SetEtch {
            anchors.fill: parent
            cut: Theme.instChamferTile
            edge: card.hot ? FaceKit.instLine : FaceKit.instLineSoft
            fill: card.hot ? FaceKit.instWashHot : FaceKit.instWash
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
                    font.family: FaceKit.fNum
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
                    font.family: FaceKit.fNum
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
                SetNum {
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
                    font.family: FaceKit.fNum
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
}
