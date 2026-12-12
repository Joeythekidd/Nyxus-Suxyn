// PhoneReading.qml — phone-hub-1211: one reading tile of the phone card (Battery / Storage / Last backup):
// a sunken well (MxWell) with a tracked-caps label, a quiet corner note and its content stacked under them.
import QtQuick
import QtQuick.Layouts

PhoneWell {
    id: rd
    property string label: ""
    property string corner: ""
    default property alias body: rcol.data
    Layout.fillWidth: true
    Layout.preferredWidth: 1
    Layout.preferredHeight: 128
    radius: Theme.r1
    RowLayout {
        x: Theme.s5; y: Theme.s5; width: rd.width - 2 * Theme.s5
        PhoneLabel { text: rd.label }
        Item { Layout.fillWidth: true }
        PhoneT { px: 10; tone: 3; text: rd.corner }
    }
    Column {
        id: rcol
        x: Theme.s5; y: Theme.s5 + 24; width: rd.width - 2 * Theme.s5
        spacing: Theme.s3
    }
}
