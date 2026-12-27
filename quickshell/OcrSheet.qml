// Nyxus Suxyn — OCR SHEET. "Copy text from picture": a sheet that slides over an app, runs tesseract off the
// UI thread (ocr-io.py, 45 s timeout) on a picture, and shows what it read in an EDITABLE box with Copy.
//
//     OcrSheet { id: ocr }
//     ocr.open("/path/pic.png")                    the whole picture
//     ocr.open("/path/pic.png", "40,60 300x120")   one region, in the picture's own pixels
//
// Esc closes · Ctrl+Enter copies and closes · Ctrl+Shift+C copies everything. Used by the Screenshot editor and
// hub and by Clipboard picture items. Same card material as AppSheet.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

FocusScope {
    id: sh

    property bool shown: false
    property string path: ""
    property string region: ""
    property bool busy: false
    property string error: ""
    property string note: ""
    property string rawText: ""
    property bool joinLines: false
    property int words: 0
    property int conf: 0
    property int ms: 0
    property alias editor: ed
    readonly property string text: ed.text
    signal closed()
    signal copied(string text)

    anchors.fill: parent
    z: 1100
    visible: _p > 0.001
    enabled: sh.shown
    Accessible.role: Accessible.Dialog
    Accessible.name: qsTr("Text from the picture")
    property real _p: shown ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: sh.shown ? Theme.curveRise : Theme.curveSink } }

    function io() { return Quickshell.shellPath("ocr-io.py"); }

    function open(p, r) {
        sh.path = String(p || "");
        sh.region = String(r || "");
        sh.error = ""; sh.note = ""; sh.rawText = ""; ed.text = "";
        sh.words = 0; sh.conf = 0; sh.ms = 0;
        sh.shown = true;
        sh.scan();
        Qt.callLater(function () { sh.forceActiveFocus(); });
    }
    function scan() {
        if (sh.path === "") return;
        sh.busy = true; sh.error = "";
        run.done = function (j) {
            sh.busy = false;
            if (j.ok) { sh.rawText = j.text; sh.words = j.words; sh.conf = j.conf; sh.ms = j.ms; sh.apply(); }
            else sh.error = j.error || qsTr("Could not read any text.");
        };
        run.command = ["python3", sh.io(), "ocr", sh.path, sh.region];
        run.running = false;
        run.running = true;
    }
    // join lines: wrapped lines become one paragraph (blank lines keep paragraphs apart)
    function apply() {
        ed.text = sh.joinLines ? sh.rawText.replace(/\n+/g, " ") : sh.rawText;
    }
    function close() { sh.shown = false; sh.closed(); }
    function copyAll(thenClose) {
        var t = ed.selectedText.length > 0 && !thenClose ? ed.selectedText : ed.text;
        if (t.length === 0) return;
        cp.done = function (j) {
            sh.note = j.ok ? qsTr("Copied %1 characters").arg(t.length) : (j.error || qsTr("Copy failed"));
            if (j.ok) { sh.copied(t); if (thenClose) sh.close(); }
        };
        cp.command = ["python3", sh.io(), "copytext", t];
        cp.running = false;
        cp.running = true;
    }

    Process {
        id: run
        property var done: null
        stdout: StdioCollector {
            onStreamFinished: {
                var j;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false, error: qsTr("The reader did not answer.") }; }
                if (run.done) run.done(j);
            }
        }
    }
    Process {
        id: cp
        property var done: null
        stdout: StdioCollector {
            onStreamFinished: {
                var j;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false, error: qsTr("Copy failed") }; }
                if (cp.done) cp.done(j);
            }
        }
    }

    Keys.onEscapePressed: function (ev) { sh.close(); ev.accepted = true; }
    Keys.onPressed: function (ev) {
        if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && (ev.modifiers & Qt.ControlModifier)) { sh.copyAll(true); ev.accepted = true; }
        else if (ev.key === Qt.Key_C && (ev.modifiers & Qt.ControlModifier) && (ev.modifiers & Qt.ShiftModifier)) { sh.copyAll(true); ev.accepted = true; }
        else ev.accepted = ev.key !== Qt.Key_Tab;
    }

    Rectangle { anchors.fill: parent; radius: Theme.r1; opacity: sh._p; color: Theme.soften(Theme.swaVoid, 0.55) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: sh.close(); onWheel: function (w) { w.accepted = true; } }

    Item {
        id: card
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (1 - sh._p) * Theme.openRisePx
        opacity: sh._p
        width: Math.min(parent.width - 2 * Theme.s8, 620)
        height: Math.min(parent.height - 2 * Theme.s8, 460)
        StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; floorOn: true; floorAlpha: Theme.floorAlpha; seam: true }
        BoardFrame { anchors.fill: parent; anchors.margins: Theme.s4; pool: false }          // T-0218: the sheet's one wine line, inside its edge
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.s6
            spacing: Theme.s4

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                SetGlyph { mx: Theme.mx; name: "shot-ocr"; size: 18; color: Theme.swaWeave }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: qsTr("Text from the picture")
                    color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: !sh.busy && sh.error === ""
                    text: qsTr("%1 words  ·  %2% sure  ·  %3 ms").arg(sh.words).arg(sh.conf).arg(sh.ms)
                    color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                }
            }

            RoseFace {
                plain: true; asWell: true; roseRadius: Theme.rPlate; edgeInk: ed.activeFocus ? Theme.swaRingInk : "transparent"
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Theme.r2
                color: Theme.soften(Theme.swaVoid, 0.5)
                border.width: 1
                border.color: ed.activeFocus ? Theme.swaWeave : Theme.soften(Theme.swaWashInk, Theme.aWash)
                clip: true

                Flickable {
                    id: fl
                    anchors.fill: parent
                    anchors.margins: Theme.s4
                    contentWidth: width
                    contentHeight: ed.paintedHeight + Theme.s2
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    TextEdit {
                        id: ed
                        renderType: Theme.textCrisp
                        objectName: "ocrText"
                        width: fl.width - Theme.s4
                        wrapMode: TextEdit.Wrap
                        color: Theme.swaTextValue
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        selectByMouse: true
                        persistentSelection: true
                        readOnly: sh.busy
                        selectionColor: Theme.soften(Theme.swaWeave, 0.35)
                        Accessible.role: Accessible.EditableText
                        Accessible.name: qsTr("Recognised text")
                        onCursorRectangleChanged: {
                            var r = ed.cursorRectangle;
                            if (r.y < fl.contentY) fl.contentY = r.y;
                            else if (r.y + r.height > fl.contentY + fl.height) fl.contentY = r.y + r.height - fl.height;
                        }
                        Keys.onPressed: function (ev) {
                            if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && (ev.modifiers & Qt.ControlModifier)) { sh.copyAll(true); ev.accepted = true; }
                            else if (ev.key === Qt.Key_Escape) { sh.close(); ev.accepted = true; }
                        }
                    }
                }
                ScrollRail { flick: fl }

                Text {
                    renderType: Theme.textCrisp
                    anchors.centerIn: parent
                    width: parent.width - 2 * Theme.s8
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    visible: sh.busy || sh.error !== ""
                    text: sh.busy ? qsTr("Reading the picture…") : sh.error
                    color: sh.error !== "" ? Theme.swaDangerMi : Theme.swaTextSoft
                    font.family: Theme.fUi; font.pixelSize: Theme.tBody
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: sh.note !== "" ? sh.note : qsTr("Fix misread words, then copy.")
                    color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    elide: Text.ElideRight
                }
                SetButton {
                    small: true; ghost: true
                    text: sh.joinLines ? qsTr("Keep line breaks") : qsTr("Join lines")
                    onClicked: { sh.joinLines = !sh.joinLines; sh.apply(); }
                }
                SetButton { small: true; ghost: true; text: qsTr("Read again"); onClicked: sh.scan() }
                SetButton { text: qsTr("Close"); ghost: true; onClicked: sh.close() }
                SetButton { text: qsTr("Copy"); enabled: ed.text.length > 0; onClicked: sh.copyAll(false) }
            }
        }
    }
}
