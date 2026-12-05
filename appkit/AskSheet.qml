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
        var bs = sh.buttons();                      // no button keeps the focus from the last question
        for (var i = 0; i < bs.length; i++) bs[i].focus = false;
        keyCatch.forceActiveFocus();
    }
    // the buttons as drawn, left to right: Cancel first, then the choices (the row is laid out right to left)
    function buttons() {
        var out = [];
        for (var i = btnRow.children.length - 1; i >= 0; i--) {
            var c = btnRow.children[i];
            if (c && c.visible && c.enabled && typeof c.press === "function") out.push(c);
        }
        return out;
    }
    function focusStep(d) {
        var b = sh.buttons(), at = -1;
        if (!b.length) return;
        for (var i = 0; i < b.length; i++) if (b[i].activeFocus) at = i;
        b[at < 0 ? (d > 0 ? 0 : b.length - 1) : (at + d + b.length) % b.length].forceActiveFocus();
    }
    function pick(id) {
        // only one of the offered choices' exact ids confirms; anything else ("none", "cancel", null, a typo) cancels
        var ok = false;
        if (typeof id === "string" && id.length)
            for (var ci = 0; ci < sh.choices.length; ci++) if (sh.choices[ci] && sh.choices[ci].id === id) { ok = true; break; }
        if (!ok) id = "";
        var cb = sh._cb, back = sh._back;
        sh._cb = null;
        sh._back = null;
        sh.shown = false;
        try { if (back && back.visible && back.enabled) back.forceActiveFocus(); } catch (e) { }
        sh.chosen(id);
        if (cb) cb(id);
    }

    Rectangle {
        Accessible.ignored: true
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
        // Tab / Shift+Tab and the arrows walk the buttons, left to right as drawn (2026-12-01): a question whose
        // only way forward is a red choice (Delete, Force quit — no default on purpose) could not be answered from
        // the keyboard at all. A focused button takes Enter / Space itself; a red one still asks for the second press.
        Keys.onPressed: function (ev) {
            if (ev.key === Qt.Key_Tab || ev.key === Qt.Key_Right || ev.key === Qt.Key_Down) sh.focusStep(1);
            else if (ev.key === Qt.Key_Backtab || ev.key === Qt.Key_Left || ev.key === Qt.Key_Up) sh.focusStep(-1);
            ev.accepted = true;                                 // a modal swallows every other key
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
        // copper accent (aud-M1): a hairline under the top edge of the question card; tokens only
        Rectangle {
            Accessible.ignored: true
            anchors { top: parent.top; topMargin: 1; horizontalCenter: parent.horizontalCenter }
            width: Math.round(parent.width / 3); height: 1
            color: Theme.soften(Theme.copper, 0.6)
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
                id: btnRow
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
                        // Tab stays INSIDE the question: a focused button would otherwise hand Tab to the window's
                        // own chain, and the keyboard would start working the app behind the sheet
                        Keys.onTabPressed: function (ev) { sh.focusStep(1); ev.accepted = true; }
                        Keys.onBacktabPressed: function (ev) { sh.focusStep(-1); ev.accepted = true; }
                    }
                }
                SetButton {
                    text: sh.cancelLabel; small: true; ghost: true
                    onClicked: sh.pick("")
                    Keys.onTabPressed: function (ev) { sh.focusStep(1); ev.accepted = true; }
                    Keys.onBacktabPressed: function (ev) { sh.focusStep(-1); ev.accepted = true; }
                }
            }
        }
    }
    }
}
