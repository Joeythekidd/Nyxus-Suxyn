import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// − value + stepper bound to a numeric setting.
RowLayout {
    id: st
    property string label: ""
    property string sub: ""
    property string key: ""
    property real def: 0
    property real step: 5
    property real lo: 0
    property real hi: 100
    property string unit: ""
    readonly property real val: SettingsStore.numberValue(st.key, st.def)
    Layout.fillWidth: true
    spacing: Theme.s3
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0
        Text { textFormat: Text.PlainText; text: st.label; color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp; Layout.fillWidth: true }
        Text { visible: st.sub.length > 0; textFormat: Text.PlainText; text: st.sub; color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; renderType: Theme.textCrisp; Layout.fillWidth: true; elide: Text.ElideRight }
    }
    SmBtn { mark: "−"; onTapped: SettingsStore.setValue(st.key, Math.max(st.lo, st.val - st.step)) }
    Text {
        Layout.preferredWidth: 64
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: st.val + st.unit
        color: Theme.swaText
        font.family: Theme.swaNum; font.pixelSize: Theme.tBody; font.features: ({ "tnum": 1 })
        renderType: Theme.textCrisp
    }
    SmBtn { mark: "+"; onTapped: SettingsStore.setValue(st.key, Math.min(st.hi, st.val + st.step)) }
}
