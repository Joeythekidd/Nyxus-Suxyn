import ".."
import QtQuick
import QtQuick.Layouts

// AskSheet — the one "are you sure?" sheet for the app family (fix-apps 2026-11-27).
// A scrim plus a small etched card over the app's own window. It says WHAT will
// happen in plain words (title + body + optional detail line) and offers named
// choices, never "OK/Cancel". Esc or a click on the scrim always cancels;
// Enter takes `defaultId`. Nothing happens until a choice is made.
//
//   AskSheet { id: ask; anchors.fill: parent; z: 90 }
//   ask.show({ title: "End task?", body: "...", detail: "PID 123",
//              choices: [{ id: "term", label: "End task" }, { id: "kill", label: "Force quit" }],
//              defaultId: "term" }, function (id) { ... })   // id is "" on cancel
Item {
    id: sh
    property bool shown: false
    property string title: ""
    property string body: ""
    property string detail: ""
    property string warn: ""            // optional second, louder warning line (magma)
    property var choices: []
    property string defaultId: ""
    property var _cb: null
    property string cancelLabel: qsTr("Cancel")
    signal chosen(string id)

    visible: sh.shown
    enabled: sh.shown

    function show(spec, cb) {
        sh.title = spec.title || "";
        sh.body = spec.body || "";
        sh.detail = spec.detail || "";
        sh.warn = spec.warn || "";
        sh.choices = spec.choices || [];
        sh.defaultId = spec.defaultId || "";
        sh.cancelLabel = spec.cancelLabel || qsTr("Cancel");
        sh._cb = cb || null;
        sh.shown = true;
        keyCatch.forceActiveFocus();
    }
    function pick(id) {
        var cb = sh._cb;
        sh._cb = null;
        sh.shown = false;
        sh.chosen(id);
        if (cb) cb(id);
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.soften(Theme.void_, 0.72)
        MouseArea { anchors.fill: parent; onClicked: sh.pick("") }
    }
    FocusScope {
        id: keyCatch
        anchors.fill: parent
        focus: sh.shown
        Keys.onEscapePressed: function (ev) { sh.pick(""); ev.accepted = true; }
        Keys.onReturnPressed: function (ev) { if (sh.defaultId.length) sh.pick(sh.defaultId); ev.accepted = true; }
        Keys.onEnterPressed: function (ev) { if (sh.defaultId.length) sh.pick(sh.defaultId); ev.accepted = true; }
        Keys.onPressed: function (ev) { ev.accepted = true; }   // a modal swallows every other key
    }
    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Theme.s5, 460)
        height: col.implicitHeight + 2 * Theme.s5
        color: "transparent"
        SetEtch { anchors.fill: parent; cut: Theme.instChamfer; fill: Theme.elevated; edge: FaceKit.instLine }
        MouseArea { anchors.fill: parent }
        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: Theme.s5
            spacing: Theme.s3
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: sh.title
                color: Theme.text
                font.family: Theme.fUiTitle; font.pixelSize: Theme.tHead; font.weight: Theme.wTitle
                wrapMode: Text.Wrap
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: sh.body.length > 0
                text: sh.body
                color: FaceKit.instMuted
                font.family: Theme.fUi; font.pixelSize: Theme.tBody
                wrapMode: Text.Wrap
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: sh.detail.length > 0
                text: sh.detail
                color: Theme.text
                font.family: Theme.fNum; font.pixelSize: Theme.tCaption
                wrapMode: Text.Wrap
                maximumLineCount: 14
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: sh.warn.length > 0
                text: sh.warn
                color: Theme.paintLayers.magma[0]
                font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Theme.wStrong
                wrapMode: Text.Wrap
            }
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                spacing: Theme.s2
                layoutDirection: Qt.RightToLeft
                // right-to-left so the first choice sits at the right edge (the default action)
                Repeater {
                    model: sh.choices
                    SetButton {
                        required property var modelData
                        text: modelData.label
                        small: true
                        primary: modelData.id === sh.defaultId
                        ghost: modelData.id !== sh.defaultId
                        onClicked: sh.pick(modelData.id)
                    }
                }
                SetButton { text: sh.cancelLabel; small: true; ghost: true; onClicked: sh.pick("") }
            }
        }
    }
}
