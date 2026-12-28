// MailSetupSide: beside the set-up's form (T-0264): every provider as a door to its own sign-in, as tall as the form.
//   app   the Mail window     setup   the form (MailSetup)
pragma ComponentBehavior: Bound
import ".."
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: side
    property var app: null
    property var setup: null
    spacing: Theme.s4
    AppCap { Layout.fillWidth: true; ruled: true; label: qsTr("Or start with your provider") }
    MailProviders { Layout.fillWidth: true; Layout.fillHeight: true; app: side.app; current: side.setup && side.setup.step === "signin" ? side.setup.provider : ""; onPicked: function (pid) { if (side.setup.busy) return; side.setup.found = null; side.setup.usePreset(pid); } }
}
