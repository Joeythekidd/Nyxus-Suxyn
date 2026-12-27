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
// optional password field. Esc = Cancel, Enter = the primary button, unless that
// one is dangerous (T-0141): then Enter on the question does nothing. Tab and the
// arrows walk the buttons, and there Enter is that button's own (a red one asks
// for its second press), as in appkit/AskSheet. The sheet takes the keyboard
// while it is up (nothing behind it reacts) and says `closed()` when it goes
// away so the app can take its keys back.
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
    property bool primaryDanger: false      // the primary action destroys something: danger variant
    property bool secondaryDanger: false
    readonly property string value: pw.text
    property alias passwordBox: pw

    signal primary()
    signal secondary()
    signal tertiary()
    signal cancelled()
    signal closed()

    anchors.fill: parent
    // B7: a modal sheet is a dialog: "<title>, dialog" and its text as the description
    Accessible.role: Accessible.Dialog
    Accessible.name: sh.title
    Accessible.description: sh.body
    visible: _p > 0.001
    enabled: sh.shown     // a closing sheet takes no input while it fades
    z: 1000
    property real _p: shown ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: sh.shown ? Theme.curveRise : Theme.curveSink } }

    onShownChanged: {
        if (sh.shown) {
            pw.text = "";
            sh.buttons(true).forEach(function (b) { b.focus = false; b._armed = false; });     // nothing left over from the last question
            pw.inputItem.focus = sh.password;
            Qt.callLater(function () {
                if (sh.password) pw.focusField();
                else sh.forceActiveFocus();
            });
        } else {
            sh.closed();
        }
    }

    // Q-001g: a window closed by the compositor (Super+Q) while it asks this question comes straight back
    // (AppWindow's kept-open re-show) with a NEW surface, and the keyboard did not reach the sheet any more:
    // Escape / Return did nothing (fence run q001g-G2). Whenever the window becomes active again while the
    // question is up, the question takes the keys back, as a modal dialog does on Windows and macOS.
    function takeKeysBack() {
        if (!sh.shown) return;
        if (sh.password) pw.focusField();
        else sh.forceActiveFocus();
    }
    Window.onActiveChanged: if (Window.active && sh.shown) Qt.callLater(sh.takeKeysBack)

    // Return in the field fires twice (the field's accepted, then the sheet's own Return key, because the
    // field lets the key go on): one press, one primary
    property bool _accepting: false
    function accept() {
        if (sh._accepting) return;
        sh._accepting = true;
        Qt.callLater(function () { sh._accepting = false; });
        sh.primary();
    }

    // Enter on the question itself (or in its field), not on a button: never a yes to something dangerous
    function enter() { if (!sh.primaryDanger) sh.accept(); }
    // the buttons as drawn, left to right (all: also those that can not be pressed now)
    function buttons(all) { return [cancelBtn, thirdBtn, secondBtn, firstBtn].filter(function (b) { return all || (b.visible && b.enabled); }); }
    function focusStep(d) {
        var stops = (sh.password ? [pw.inputItem] : []).concat(sh.buttons());
        var at = stops.findIndex(function (s) { return s.activeFocus; });
        if (stops.length) stops[at < 0 ? (d > 0 ? 0 : stops.length - 1) : (at + d + stops.length) % stops.length].forceActiveFocus();
    }

    Keys.onEscapePressed: function (ev) { sh.cancelled(); ev.accepted = true; }
    Keys.onReturnPressed: function (ev) { sh.enter(); ev.accepted = true; }
    Keys.onEnterPressed: function (ev) { sh.enter(); ev.accepted = true; }
    Keys.onPressed: function (ev) {
        var typing = pw.inputItem.activeFocus;      // in the field the arrows are the caret's
        if (ev.key === Qt.Key_Tab || (!typing && (ev.key === Qt.Key_Right || ev.key === Qt.Key_Down))) sh.focusStep(1);
        else if (ev.key === Qt.Key_Backtab || (!typing && (ev.key === Qt.Key_Left || ev.key === Qt.Key_Up))) sh.focusStep(-1);
        ev.accepted = true;                         // modal: no other key goes through to the app underneath
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.r1
        opacity: sh._p
        color: Theme.soften(Theme.swaVoid, 0.55)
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
        anchors.verticalCenterOffset: (1 - sh._p) * Theme.openRisePx
        opacity: sh._p
        width: Math.min(parent.width - 2 * Theme.s8, Theme.wDialog)
        height: col.implicitHeight + 2 * card.edge
        // T-0218: under the black glass the question stands in the Board's frame and the answers under it (AskFrame.qml)
        readonly property int edge: asked.on ? Theme.s5 : Theme.s6
        readonly property int side: asked.on ? Theme.s6 : 0          // the words' own margin inside the frame
        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            floorOn: true
            floorAlpha: Theme.floorAlpha   // floating: the one 0.95 token floor
            seam: true
        }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }   // eat clicks

        AskFrame {
            id: asked
            x: card.edge; y: card.edge
            width: card.width - 2 * card.edge
            height: Math.max(0, btnRow.y - Theme.s4)
            question: sh.title
            more: sh.body.length > 0 || sh.password
        }
        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: card.edge
            spacing: Theme.s4

            Item { visible: asked.on; Layout.preferredHeight: asked.inLine ? asked.inset - Theme.s2 : Theme.s3 }      // under the line
            Text {
                visible: !asked.inLine
                Layout.leftMargin: card.side; Layout.rightMargin: card.side
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: sh.title
                color: Theme.swaTextValue
                font.family: Theme.fUi
                font.pixelSize: Theme.tHead
                font.weight: Font.DemiBold
                wrapMode: Text.WordWrap
            }
            Text {
                renderType: Theme.textCrisp
                visible: sh.body.length > 0
                Layout.leftMargin: card.side; Layout.rightMargin: card.side
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: sh.body
                color: Theme.swaTextSoft
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                wrapMode: Text.WordWrap
            }
            SetField {
                id: pw
                visible: sh.password
                Layout.leftMargin: card.side; Layout.rightMargin: card.side
                Layout.fillWidth: true
                placeholder: sh.passwordLabel
                onAccepted: sh.enter()
                Component.onCompleted: { pw.inputItem.echoMode = TextInput.Password; pw.inputItem.KeyNavigation.tab = cancelBtn; }
            }
            RowLayout {
                id: btnRow
                Layout.fillWidth: true
                Layout.topMargin: asked.on ? Theme.s5 : Theme.s2          // the frame's own foot, and the gap under it
                spacing: Theme.s4
                Item { Layout.fillWidth: true }
                SetButton {
                    id: cancelBtn
                    KeyNavigation.tab: thirdBtn         // a ring: Tab never leaves the question (one that is not shown is passed over)
                    visible: sh.showCancel
                    text: sh.cancelText
                    ghost: true
                    onClicked: sh.cancelled()
                }
                SetButton {
                    id: thirdBtn
                    KeyNavigation.tab: secondBtn
                    visible: sh.tertiaryText.length > 0
                    text: sh.tertiaryText
                    ghost: true
                    onClicked: sh.tertiary()
                }
                SetButton {
                    id: secondBtn
                    KeyNavigation.tab: firstBtn
                    visible: sh.secondaryText.length > 0
                    text: sh.secondaryText
                    danger: sh.secondaryDanger
                    onClicked: sh.secondary()
                }
                SetButton {
                    id: firstBtn
                    KeyNavigation.tab: pw.inputItem
                    text: sh.primaryText
                    danger: sh.primaryDanger
                    primary: Theme.mxBleed && !sh.primaryDanger          // T-0218: the answer Enter gives is the white one
                    onClicked: sh.accept()
                }
            }
        }
    }
}
