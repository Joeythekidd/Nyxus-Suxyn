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
//
// REDESIGN BUILD PHASE 2026-11-28 — the card's material, shape and type only.
// No approved render exists for a dialog; it is built from the grammar (§8:
// dialogs are FLOATING — the token floor, floorOn, the one 0.90 floor;
// `wDialog` 440; r3; s6 card padding) and from the approved toast card it now
// matches: StartSlab instead of the etched, chamfered SetEtch plate, the toast's
// GlassEdge lip and outer rule, the title in the UI face. Every property,
// signal, key and click behaviour above is unchanged.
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
    Item {
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Theme.s8, Theme.wDialog)
        height: col.implicitHeight + 2 * Theme.s6
        StartSlab {
            anchors.fill: parent
            anchors.margins: 1
            cornerRadius: Theme.r3
            floorOn: true
            seam: true
        }
        GlassEdgeFine {
            anchors.fill: parent
            radiusTL: Theme.r3
            radiusTR: Theme.r3
            radiusBR: Theme.r3
            radiusBL: Theme.r3
            edging: 0.22
            body: 0
            wash: 0
            glaze: 0
            bleed: 0
        }
        SmoothRect {
            anchors.fill: parent
            radius: Theme.r3
            color: "transparent"
            border.width: 1
            border.color: Theme.soften(Theme.lookLayer[5], 0.72)
        }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }   // eat clicks

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: Theme.s6
            spacing: Theme.s4

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: sh.title
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tHead
                font.weight: Font.DemiBold
                wrapMode: Text.WordWrap
            }
            Text {
                renderType: Theme.textCrisp
                visible: sh.body.length > 0
                Layout.fillWidth: true
                text: sh.body
                color: Theme.textMuted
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
            // a Flow, right to left, so four buttons wrap instead of running out of the card;
            // the primary action is declared first and so sits at the right edge
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                spacing: Theme.s4
                layoutDirection: Qt.RightToLeft
                SetButton {
                    text: sh.primaryText
                    primary: true
                    onClicked: sh.accept()
                }
                SetButton {
                    visible: sh.secondaryText.length > 0
                    text: sh.secondaryText
                    ghost: true
                    onClicked: sh.secondary()
                }
                SetButton {
                    visible: sh.tertiaryText.length > 0
                    text: sh.tertiaryText
                    ghost: true
                    onClicked: sh.tertiary()
                }
                SetButton {
                    visible: sh.showCancel
                    text: sh.cancelText
                    ghost: true
                    onClicked: sh.cancelled()
                }
            }
        }
    }
}
