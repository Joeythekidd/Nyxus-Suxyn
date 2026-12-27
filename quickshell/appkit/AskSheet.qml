pragma ComponentBehavior: Bound
import ".."
import QtQuick
import QtQuick.Layouts

// AskSheet — the one "are you sure?" sheet for the app family (fix-apps 2026-11-27).
// A scrim plus a small etched card over the app's own window. It says WHAT will
// happen in plain words (title + body + optional detail line) and offers named
// choices, never "OK/Cancel". Esc or a click on the scrim always cancels;
// Enter takes `defaultId`. Nothing happens until a choice is made.
// A choice with `forever: true` deletes something that can not come back (T-0135): it is drawn as the
// dangerous one, asks for its second press, and Enter on the question never takes it, whatever `defaultId` says.
//
//   AskSheet { id: ask; anchors.fill: parent; z: 90 }
//   ask.show({ title: "End task?", body: "...", detail: "PID 123",
//              choices: [{ id: "term", label: "End task" }, { id: "kill", label: "Force quit" }],
//              defaultId: "term" }, function (id) { ... })   // id is "" on cancel
//
// A LONG TEXT TO READ (Q-032 fix round 1, D5: the AUR review sheet cut a PKGBUILD at 14 lines, so
// build() and package() were never on screen): pass `code` (shown WHOLE in a scrolling well, nothing
// elided), `codeNote` (one line pinned under the well: line count, fingerprint; never scrolls away),
// `codeMarks` ([{ label, line }]: buttons that jump to a line, e.g. build() / package()). A choice
// with `needsRead: true` stays disabled until EVERY line of the well has been on screen (or it fits whole):
// a jump button or End that skips the middle does not count, the skipped part still has to be scrolled through.
// PageUp / PageDown / Home / End scroll the well; the wheel and the rail work as everywhere.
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
    property string warn: ""            // optional second, louder warning line (Theme.swaDangerMi)
    property var choices: []
    property string defaultId: ""
    property var _cb: null
    property var _back: null
    property string cancelLabel: qsTr("Cancel")
    property string code: ""
    property string codeNote: ""
    property var codeMarks: []
    property bool codeRead: false
    property var _seen: []              // the parts of the well (content pixels, [top, bottom]) that have been on screen
    property int codeLine: -1           // the line the last jump went to (lit in the well)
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
        sh.code = spec.code || "";
        sh.codeNote = spec.codeNote || "";
        sh.codeMarks = spec.codeMarks || [];
        sh.codeRead = false;
        sh._seen = [];
        sh.codeLine = -1;
        codeFlick.contentY = 0;
        Qt.callLater(sh.checkRead);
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
    function needsRead(c) { return !!c && c.needsRead === true && sh.code.length > 0 && !sh.codeRead; }
    function checkRead() {
        if (sh.codeRead) return;
        if (!sh.code.length) { sh.codeRead = true; return; }
        if (codeFlick.height <= 0 || codeFlick.contentHeight <= 0) return;
        // add what is on screen now, merge, and see whether the whole script has been covered
        var s = sh._seen.concat([[codeFlick.contentY, codeFlick.contentY + codeFlick.height]]);
        s.sort(function (a, b) { return a[0] - b[0]; });
        var m = [];
        for (var i = 0; i < s.length; i++) {
            if (m.length && s[i][0] <= m[m.length - 1][1] + 1) m[m.length - 1][1] = Math.max(m[m.length - 1][1], s[i][1]);
            else m.push([s[i][0], s[i][1]]);
        }
        sh._seen = m;
        if (m[0][0] <= 1 && m[0][1] >= codeFlick.contentHeight - 2) sh.codeRead = true;
    }
    // the character offset where line `n` (1-based) starts
    function lineStart(n) {
        var at = 0;
        for (var i = 1; i < n; i++) {
            var nl = sh.code.indexOf("\n", at);
            if (nl < 0) break;
            at = nl + 1;
        }
        return at;
    }
    function codeJump(n) {
        var r = codeEdit.positionToRectangle(sh.lineStart(n));
        sh.codeLine = n;
        codeLit.y = r.y;
        codeLit.height = Math.max(r.height, 1);
        codeFlick.contentY = Math.max(0, Math.min(r.y - Theme.s4, codeFlick.contentHeight - codeFlick.height));
    }
    function codeScroll(dy) {
        codeFlick.contentY = Math.max(0, Math.min(codeFlick.contentY + dy, codeFlick.contentHeight - codeFlick.height));
    }
    function enter() {
        for (var i = 0; i < sh.choices.length; i++)
            if (sh.choices[i] && sh.choices[i].id === sh.defaultId && sh.choices[i].forever === true) return;
        if (sh.defaultId.length) sh.pick(sh.defaultId);
    }
    function pick(id) {
        // only one of the offered choices' exact ids confirms; anything else ("none", "cancel", null, a typo) cancels
        var ok = false;
        if (typeof id === "string" && id.length)
            for (var ci = 0; ci < sh.choices.length; ci++) if (sh.choices[ci] && sh.choices[ci].id === id) {
                if (sh.needsRead(sh.choices[ci])) return;   // not read to the end yet: the sheet stays
                ok = true; break;
            }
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
        anchors.fill: parent
        opacity: sh._p
        color: Theme.soften(Theme.swaVoid, 0.72)
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons     // no click of ANY button reaches the app behind
                    onClicked: function (m) { if (m.button === Qt.LeftButton) sh.pick(""); }
                    onWheel: function (w) { w.accepted = true; } }   // a modal question: the wheel must not scroll the app behind it
    }
    FocusScope {
        id: keyCatch
        anchors.fill: parent
        focus: sh.shown
        Keys.onEscapePressed: function (ev) { sh.pick(""); ev.accepted = true; }
        Keys.onReturnPressed: function (ev) { sh.enter(); ev.accepted = true; }
        Keys.onEnterPressed: function (ev) { sh.enter(); ev.accepted = true; }
        // Tab / Shift+Tab and the arrows walk the buttons, left to right as drawn (2026-12-01): a question whose
        // only way forward is a red choice (Delete, Force quit — no default on purpose) could not be answered from
        // the keyboard at all. A focused button takes Enter / Space itself; a red one still asks for the second press.
        Keys.onPressed: function (ev) {
            if (sh.code.length && (ev.key === Qt.Key_PageDown || ev.key === Qt.Key_PageUp || ev.key === Qt.Key_Home || ev.key === Qt.Key_End)) {
                var page = codeFlick.height - Theme.s8;
                if (ev.key === Qt.Key_PageDown) sh.codeScroll(page);
                else if (ev.key === Qt.Key_PageUp) sh.codeScroll(-page);
                else if (ev.key === Qt.Key_Home) sh.codeScroll(-codeFlick.contentHeight);
                else sh.codeScroll(codeFlick.contentHeight);
                ev.accepted = true;
                return;
            }
            if (ev.key === Qt.Key_Tab || ev.key === Qt.Key_Right || ev.key === Qt.Key_Down) sh.focusStep(1);
            else if (ev.key === Qt.Key_Backtab || ev.key === Qt.Key_Left || ev.key === Qt.Key_Up) sh.focusStep(-1);
            ev.accepted = true;                                 // a modal swallows every other key
        }
    Item {
        id: card
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (1 - sh._p) * Theme.openRisePx
        opacity: sh._p
        // a sheet with a script to read is wider: a PKGBUILD line is often a long URL or checksum
        width: Math.min(parent.width - 2 * Theme.s5, sh.code.length ? Math.round(Theme.wDialog * 1.6) : Theme.wDialog)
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
        MouseArea { anchors.fill: parent }
        AskFrame {
            id: asked
            x: card.edge; y: card.edge
            width: card.width - 2 * card.edge
            height: Math.max(0, btnRow.y - Theme.s4)
            question: sh.title
            more: sh.body.length > 0 || sh.detail.length > 0 || sh.code.length > 0 || sh.warn.length > 0
        }
        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: card.edge
            spacing: Theme.s4
            Item { visible: asked.on; Layout.preferredHeight: asked.inLine ? asked.inset - Theme.s2 : Theme.s3 }      // under the line
            Text { textFormat: Text.PlainText;
                visible: !asked.inLine
                Layout.leftMargin: card.side; Layout.rightMargin: card.side
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: sh.title
                color: Theme.swaTextValue
                font.family: Theme.fUi; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold
                wrapMode: Text.Wrap
            }
            Text { textFormat: Text.PlainText;
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                Layout.leftMargin: card.side; Layout.rightMargin: card.side
                visible: sh.body.length > 0
                text: sh.body
                color: Theme.swaTextSoft
                font.family: Theme.fUi; font.pixelSize: Theme.tBody
                wrapMode: Text.Wrap
            }
            Text { textFormat: Text.PlainText;
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                Layout.leftMargin: card.side; Layout.rightMargin: card.side
                visible: sh.detail.length > 0
                text: sh.detail
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                wrapMode: Text.Wrap
                maximumLineCount: 14
                elide: Text.ElideRight
            }
            // the whole text, scrolling inside a well; nothing is elided
            Flow {
                Layout.fillWidth: true
                Layout.leftMargin: card.side; Layout.rightMargin: card.side
                visible: sh.code.length > 0 && sh.codeMarks.length > 0
                spacing: Theme.s3
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("Jump to")
                    color: Theme.swaTextSoft
                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                    height: Theme.s8
                    verticalAlignment: Text.AlignVCenter
                }
                Repeater {
                    model: sh.codeMarks
                    SetButton {
                        required property var modelData
                        text: modelData.label
                        small: true; ghost: true
                        activeFocusOnTab: false
                        onClicked: { sh.codeJump(modelData.line); keyCatch.forceActiveFocus(); }

                    }
                }
            }
            RoseFace {
                plain: true; asWell: true
                id: codeWell
                Layout.fillWidth: true
                Layout.leftMargin: card.side; Layout.rightMargin: card.side
                visible: sh.code.length > 0
                Layout.preferredHeight: visible ? Math.min(codeEdit.implicitHeight + 2 * Theme.s3, Math.max(Theme.s9 * 4, Math.round(sh.height * 0.5))) : 0
                radius: Theme.r1
                color: Theme.soften(Theme.swaVoid, 0.34)
                border.width: 1
                border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                clip: true
                Flickable {
                    id: codeFlick
                    anchors.fill: parent
                    anchors.margins: Theme.s3
                    anchors.rightMargin: Theme.s5
                    contentWidth: width
                    contentHeight: codeEdit.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    onContentYChanged: sh.checkRead()
                    onHeightChanged: sh.checkRead()
                    onContentHeightChanged: { if (!sh.codeRead) sh._seen = []; sh.checkRead(); }   // re-wrapped: count again
                    Rectangle {
                        id: codeLit
                        width: codeFlick.width
                        visible: sh.codeLine > 0
                        color: Theme.soften(Theme.swaAccFill, 0.18)
                    }
                    TextEdit {
                        id: codeEdit
                        renderType: Theme.textCrisp
                        width: codeFlick.width
                        readOnly: true
                        selectByMouse: true
                        activeFocusOnPress: false
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.WrapAnywhere
                        text: sh.code
                        color: Theme.swaTextValue
                        selectionColor: Theme.soften(Theme.swaAccFill, 0.45)
                        selectedTextColor: Theme.swaTextValue
                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                        font.pixelSize: Theme.tCaption
                    }
                }
                ScrollRail { flick: codeFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                Layout.leftMargin: card.side; Layout.rightMargin: card.side
                visible: sh.code.length > 0 && sh.codeNote.length > 0
                textFormat: Text.PlainText
                text: sh.codeNote
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                wrapMode: Text.Wrap
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                Layout.leftMargin: card.side; Layout.rightMargin: card.side
                visible: sh.code.length > 0 && !sh.codeRead
                text: qsTr("Scroll through the whole script to continue (PageDown, the wheel or the rail): every line has to have been on screen.")

                color: Theme.swaTextSoft
                font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                wrapMode: Text.Wrap
            }
            Text { textFormat: Text.PlainText;
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                Layout.leftMargin: card.side; Layout.rightMargin: card.side
                visible: sh.warn.length > 0
                text: sh.warn
                color: Theme.swaDangerMi   // §9c3: follows the look; >= 4.5:1 on both floors
                font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Theme.wStrong
                wrapMode: Text.Wrap
            }
            Flow {
                id: btnRow
                Layout.fillWidth: true
                Layout.topMargin: asked.on ? Theme.s5 : Theme.s2          // the frame's own foot, and the gap under it
                spacing: Theme.s4
                layoutDirection: Qt.RightToLeft
                // right-to-left so the first choice sits at the right edge (the default action)
                Repeater {
                    model: sh.choices
                    SetButton {
                        required property var modelData
                        text: modelData.label
                        small: true
                        enabled: !sh.needsRead(modelData)  // a script to read: only once every line was on screen

                        danger: modelData.danger === true || modelData.forever === true   // only the dangerous choice is accented

                        // a safe choice is the plain button; the default (Enter) is still `defaultId`. T-0218: under the
                        // black glass the answer Enter gives is the white one, so a person sees what Enter will do
                        primary: Theme.mxBleed && modelData.id === sh.defaultId && !danger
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
