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
//
// REDESIGN BUILD PHASE 2026-11-28 — the card's material, shape and type only
// (no approved render of a dialog exists): the canonical floating glass
// (StartSlab, floorOn, the one 0.90 floor) at r3 instead of the etched,
// chamfered SetEtch plate; the approved toast's GlassEdge lip and outer rule;
// `wDialog` 440; s6 padding; the title in the UI face. Behaviour unchanged.
Item {
    id: sh
    property bool shown: false
    property string title: ""
    property string body: ""
    property string detail: ""
    property string warn: ""            // optional second, louder warning line (Theme.danger)
    property var choices: []
    property string defaultId: ""
    property var _cb: null
    property var _back: null
    property string cancelLabel: qsTr("Cancel")
    signal chosen(string id)

    property real _p: shown ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: sh.shown ? Theme.curveRise : Theme.curveSink } }
    visible: _p > 0.001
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
        // what had the keyboard when the question came up (2026-12-01): it gets it back with the answer.
        // Before, the keyboard stayed with the hidden sheet: after "Keep running" in Monitor the list no longer
        // answered Delete or the arrows until it was clicked again (found by real keys in the test fence).
        if (!sh.shown) {
            var w = sh.Window.window;
            sh._back = w && w.activeFocusItem && w.activeFocusItem !== keyCatch ? w.activeFocusItem : null;
        }
        sh.shown = true;
        keyCatch.forceActiveFocus();
    }
    function pick(id) {
        var cb = sh._cb, back = sh._back;
        sh._cb = null;
        sh._back = null;
        sh.shown = false;
        try { if (back && back.visible && back.enabled) back.forceActiveFocus(); } catch (e) { }
        sh.chosen(id);
        if (cb) cb(id);
    }

    Rectangle {
        anchors.fill: parent
        opacity: sh._p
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
    Item {
        id: card
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (1 - sh._p) * Theme.openRisePx
        opacity: sh._p
        width: Math.min(parent.width - 2 * Theme.s5, Theme.wDialog)
        height: col.implicitHeight + 2 * Theme.s6
        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            floorOn: true
            floorAlpha: Theme.floorAlpha   // floating: the one 0.95 token floor
            seam: true
        }
        MouseArea { anchors.fill: parent }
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
                font.family: Theme.fUi; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold
                wrapMode: Text.Wrap
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: sh.body.length > 0
                text: sh.body
                color: Theme.textMuted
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
                color: Theme.danger   // §9c3: follows the look; >= 4.5:1 on both floors
                font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Theme.wStrong
                wrapMode: Text.Wrap
            }
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                spacing: Theme.s4
                layoutDirection: Qt.RightToLeft
                // right-to-left so the first choice sits at the right edge (the default action)
                Repeater {
                    model: sh.choices
                    SetButton {
                        required property var modelData
                        text: modelData.label
                        small: true
                        danger: modelData.danger === true   // only the dangerous choice is accented
                        // a safe choice is the plain button; the default (Enter) is still `defaultId`
                        onClicked: sh.pick(modelData.id)
                    }
                }
                SetButton { text: sh.cancelLabel; small: true; ghost: true; onClicked: sh.pick("") }
            }
        }
    }
}
