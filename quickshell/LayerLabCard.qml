pragma ComponentBehavior: Bound
// One dye on the layer lab: its row (name, what it is, Wear), then its specimen: the seven stops,
// a widget chip, a stone and a glass seam.
//
// BATCH 5 (2026-11-28, Direction A). The Wear control was a SetIceFace (a row card) squeezed into
// the specimen's RowLayout beside the swatches: a row is a fill-width card, so it took the line and
// lay over the "glass seam" sample (the six layout-audit faults, "glass se" showing). The dye is
// now ONE full-width row of its own, the way every Settings section opens, carrying ONE trailing
// item: the Wear button, or a "Wearing" chip on the dye that is on. The specimen under it is one
// picture on one card (the section draws it), with no row inside it.
import QtQuick
import QtQuick.Layouts

SetCard {
    id: card
    property string layerId: "glacier"
    property string layerLabel: ""
    property string layerNote: ""
    property var ramp: []
    property bool wearing: false

    signal wearRequested(string id)

    heading: card.layerLabel
    note: card.layerNote + (card.wearing ? qsTr("  ·  on the bar") : "")

    readonly property color pale: card.ramp.length > 5 ? card.ramp[5] : "#b7e6f2"
    readonly property color mid: card.ramp.length > 4 ? card.ramp[4] : "#4f7fa6"
    readonly property color dark: card.ramp.length > 1 ? card.ramp[1] : "#123a5e"
    readonly property color peak: card.ramp.length > 6 ? card.ramp[6] : "#eefcff"

    SetRow {
        icon: "drop"
        title: card.layerLabel
        sub: card.layerNote
        chip: card.wearing ? qsTr("Wearing") : ""
        chipTone: "ok"

        // a Loader, not `visible`: a hidden child still counts in the row's trailing width, which
        // pushed the "Wearing" chip off the row's right edge
        Loader {
            active: !card.wearing
            sourceComponent: SetButton {
                text: qsTr("Wear")
                icon: "brush"
                onClicked: card.wearRequested(card.layerId)
            }
        }
    }

    // the specimen: one picture, padded inside the card the section draws behind it
    Item {
        Layout.fillWidth: true
        implicitHeight: specimen.implicitHeight + 2 * Theme.s6

        ColumnLayout {
            id: specimen
            x: Theme.s6
            y: Theme.s6
            width: parent.width - 2 * Theme.s6
            spacing: Theme.s4

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                Repeater {
                    model: 7
                    Rectangle {
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: 6
                        color: card.ramp.length > index ? card.ramp[index] : "#123a5e"
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4

                Rectangle {
                    Layout.preferredWidth: 168
                    Layout.preferredHeight: 72
                    radius: Theme.r2
                    color: Qt.rgba(card.dark.r, card.dark.g, card.dark.b, 0.92)
                    border.width: 1
                    border.color: card.mid

                    Column {
                        anchors.centerIn: parent
                        spacing: 2
                        Text {
                            renderType: Theme.textCrisp
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "14:32"
                            color: card.pale
                            font.family: Theme.fTech
                            font.pixelSize: 26
                            font.weight: Font.DemiBold
                        }
                        // the caption in the dye's pale stop (it was the mid stop, which all but
                        // vanished on the dark tile)
                        Text {
                            renderType: Theme.textCrisp
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: qsTr("widget")
                            color: Qt.rgba(card.pale.r, card.pale.g, card.pale.b, 0.78)
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                        }
                    }
                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: 8
                        width: 8
                        height: 8
                        radius: 4
                        color: card.peak
                    }
                }

                CrystalGem {
                    visible: card.layerId !== "own"       // T-0209: the ice-blue stone is the older looks'
                    Layout.preferredWidth: 56
                    Layout.preferredHeight: 56
                    tint: card.pale
                    on: card.wearing
                    iconName: ""
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 56
                    radius: Theme.r2
                    color: "transparent"
                    border.width: 1
                    border.color: card.mid
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        text: qsTr("glass seam")
                        color: card.pale
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                    }
                }
            }
        }
    }
}
