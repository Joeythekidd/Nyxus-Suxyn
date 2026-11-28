// Nyxus Suxyn — APP SHEET. The small "are you sure / which one / password"
// card that slides over an app's content: the same dim veil, etched card and
// buttons Files uses for its sheets (Files.qml "THE SHEET"), as a component so
// Viewer, Reader and Archive ask the same way.
//
//     AppSheet {
//         shown: win.askTrash
//         title: qsTr("Move to the Trash?")
//         body: qsTr("“%1” will go to the Trash. You can put it back from there.")
//         primaryText: qsTr("Move to Trash")
//         onPrimary: win.doTrash()
//         onCancelled: win.askTrash = false
//     }
//
// Up to three action buttons (primary, secondary, tertiary) plus Cancel; an
// optional password field. Esc = Cancel, Enter = the primary button. The sheet
// takes the keyboard while it is up (nothing behind it reacts) and says
// `closed()` when it goes away so the app can take its keys back.
import QtQuick
import QtQuick.Layouts

FocusScope {
    id: sh

    property bool shown: false
    property string title: ""
    property string body: ""
    property bool password: false
    property string passwordLabel: qsTr("Password")
    property string primaryText: qsTr("OK")
    property string secondaryText: ""
    property string tertiaryText: ""
    property string cancelText: qsTr("Cancel")
    property bool showCancel: true
    readonly property string value: pw.text
    property alias passwordBox: pw

    signal primary()
    signal secondary()
    signal tertiary()
    signal cancelled()
    signal closed()

    anchors.fill: parent
    visible: sh.shown
    z: 1000

    onShownChanged: {
        if (sh.shown) {
            pw.text = "";
            Qt.callLater(function () {
                if (sh.password) pw.focusField();
                else sh.forceActiveFocus();
            });
        } else {
            sh.closed();
        }
    }

    function accept() { sh.primary(); }

    Keys.onEscapePressed: function (ev) { sh.cancelled(); ev.accepted = true; }
    Keys.onReturnPressed: function (ev) { sh.accept(); ev.accepted = true; }
    Keys.onEnterPressed: function (ev) { sh.accept(); ev.accepted = true; }
    // modal: no other key goes through to the app underneath
    Keys.onPressed: function (ev) { ev.accepted = true; }

    Rectangle {
        anchors.fill: parent
        radius: Theme.r1
        color: Theme.soften(Theme.void_, 0.55)
    }
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onClicked: sh.cancelled()
        onWheel: function (w) { w.accepted = true; }
    }
    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 460)
        height: col.implicitHeight + 2 * Theme.s7
        radius: 0
        color: "transparent"
        SetEtch {
            anchors.fill: parent
            cut: Theme.instChamfer
            fill: Theme.elevated
            edge: FaceKit.instLine
        }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }   // eat clicks

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: Theme.s7
            spacing: Theme.s5

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: sh.title
                color: Theme.text
                font.family: Theme.fUiTitle
                font.pixelSize: Theme.tHead
                font.weight: Font.DemiBold
                wrapMode: Text.WordWrap
            }
            Text {
                renderType: Theme.textCrisp
                visible: sh.body.length > 0
                Layout.fillWidth: true
                text: sh.body
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                wrapMode: Text.WordWrap
            }
            SetField {
                id: pw
                visible: sh.password
                Layout.fillWidth: true
                placeholder: sh.passwordLabel
                onAccepted: sh.accept()
                Component.onCompleted: pw.inputItem.echoMode = TextInput.Password
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                Item { Layout.fillWidth: true }
                SetButton {
                    visible: sh.showCancel
                    text: sh.cancelText
                    ghost: true
                    onClicked: sh.cancelled()
                }
                SetButton {
                    visible: sh.tertiaryText.length > 0
                    text: sh.tertiaryText
                    ghost: true
                    onClicked: sh.tertiary()
                }
                SetButton {
                    visible: sh.secondaryText.length > 0
                    text: sh.secondaryText
                    ghost: true
                    onClicked: sh.secondary()
                }
                SetButton {
                    text: sh.primaryText
                    primary: true
                    onClicked: sh.accept()
                }
            }
        }
    }
}
