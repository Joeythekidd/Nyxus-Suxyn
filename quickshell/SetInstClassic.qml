// SetInstClassic — the hero instrument as it was before the Settings rebuild (2026-11-28), kept
// byte for byte under a new name. SetInstGeneric became a one-row section for the Settings pages;
// the first-party APPS still open on this instrument through AppInst.qml, and they are a later
// surface of the redesign with their own gate. Renaming it here is what lets Settings change
// without the fifteen apps changing with it.
import QtQuick
import QtQuick.Layouts

// SetInstGeneric — a page opens with an instrument in ~6 lines (2026-11-25).
//   SetInstGeneric {
//       label: qsTr("Battery"); status: qsTr("Charging"); level: 0
//       ringFrac: 0.64; ringValue: "64"; ringUnit: "%"
//       readouts: [{ label: "Draw", value: "12", unit: "W" }, ...]
//       pipFrac: 0.4
//   }
// Every part is optional. readouts: [{label, value, unit?, level?}] (1-4).
// spark: list of numbers for a SetSpark under the readouts. Extra QML
// children still land in the content column, after these parts.
SetInstrument {
    id: gi
    property var readouts: []
    property real pipFrac: -1          // < 0 = no pip bar
    property bool pipHot: false
    property string pipLeft: ""
    property string pipRight: ""
    property real ringFrac: -1         // < 0 = no ring
    property bool ringHot: false
    property string ringValue: ""
    property string ringUnit: ""
    property var spark: []
    property bool sparkHot: false

    RowLayout {
        Layout.fillWidth: true
        visible: gi.ringFrac >= 0 || gi.readouts.length > 0
        spacing: Theme.s8
        SetRing {
            visible: gi.ringFrac >= 0
            Layout.preferredWidth: size
            Layout.preferredHeight: size
            size: 96
            frac: gi.ringFrac; hot: gi.ringHot
            value: gi.ringValue; unit: gi.ringUnit
        }
        // readouts are separated by 1-hair vertical dividers, 16 px padding each side
        Flow {
            Layout.fillWidth: true
            spacing: 0
            Repeater {
                model: gi.readouts
                delegate: Row {
                    id: rcell
                    required property var modelData
                    required property int index
                    spacing: Theme.s6
                    rightPadding: Theme.s6
                    Rectangle {
                        visible: rcell.index > 0
                        width: Theme.hair; height: 48
                        color: FaceKit.instLineSoft
                    }
                    SetReadout {
                        label: rcell.modelData.label
                        value: rcell.modelData.value
                        unit: rcell.modelData.unit === undefined ? "" : rcell.modelData.unit
                        level: rcell.modelData.level === undefined ? 0 : rcell.modelData.level
                    }
                }
            }
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: gi.pipFrac >= 0
        spacing: Theme.s4
        SetPips { Layout.fillWidth: true; frac: gi.pipFrac; hot: gi.pipHot }
        RowLayout {
            Layout.fillWidth: true
            visible: gi.pipLeft !== "" || gi.pipRight !== ""
            Text { renderType: Theme.textCrisp; text: gi.pipLeft; font.family: FaceKit.fNum; font.pixelSize: Theme.instTLabel; color: FaceKit.instDim }
            Item { Layout.fillWidth: true }
            Text { renderType: Theme.textCrisp; text: gi.pipRight; font.family: FaceKit.fNum; font.pixelSize: Theme.instTLabel; color: FaceKit.instDim }
        }
    }
    SetSpark {
        Layout.fillWidth: true
        Layout.preferredHeight: 48
        visible: gi.spark.length >= 2
        values: gi.spark
        hot: gi.sparkHot
    }
}
