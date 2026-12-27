import ".."
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// PrintSheet — the ONE print dialog for the app family (audit batch 6, X1; 2026-12-02).
// Every app that shows a document, a picture or a calendar hosts one and calls open():
//
//   PrintSheet { id: prn; anchors.fill: parent; z: 91; onPrinted: function (msg) { win.say(msg); } }
//   prn.open({ kind: "file", path: "/home/me/a.pdf" })                       // pdf, image, text / markdown / code
//   prn.open({ kind: "text", title: "Shopping", text: "...", markdown: true })
//   prn.open({ kind: "note", title: "Trip", blocks: [{ t: "text", text: "..." }, { t: "image", path: "/..png" }] })
//   prn.open({ kind: "photos", title: "3 pictures", paths: ["/…/a.jpg", …], layout: "4x6" })   // print sizes, contact sheet
//   prn.open({ kind: "calendar", mode: "month|week|day|agenda", title: "...", weekdays: [...], days: [{label, inMonth, events:[{time,title,where}]}] })
//
// The sheet reads the printers CUPS knows (lpstat), what the chosen one offers (lpoptions -l: paper sizes,
// colour, two-sided), draws a preview of the page that will come out, and runs `lp` with exactly what was
// chosen. All the work is in print-io.py; this file is the face. With no printer installed (or no print
// service) it says so in words and offers the Printers page of Settings; Print stays off.
// Keyboard: Esc cancels, Enter prints (when no field is being typed in), Tab walks the controls.
Item {
    id: sh
    property bool shown: false
    property var src: ({})
    property string heading: ""

    // what the sheet has been told by the system
    property string svc: "loading"          // loading | ok | none | service | missing
    property string svcMsg: ""
    property var printers: []
    property string printer: ""
    property var caps: ({})
    property bool capsReady: false

    // what the person chose
    property int copies: 1
    property bool rangeAll: true
    property string rangeText: ""
    property string orient: "auto"
    property string paper: ""
    property string colour: "colour"
    property string sides: "one"
    property bool fit: true
    property string layout: "full"            // photos: full | 8x10 | 5x7 | 4x6 | 3.5x5 | wallet | contact
    readonly property bool isPhotos: !!(sh.src && sh.src.kind === "photos")

    // the preview
    property int pages: 1
    property int page: 1
    property string previewPath: ""
    property string previewErr: ""
    property bool previewBusy: false
    property real sheetW: 0
    property real sheetH: 0
    property string docKind: ""

    // result of Print
    property bool sending: false
    property string sendErr: ""
    signal printed(string message)
    signal cancelled()

    // for the proof in the test fence: the last command line the sheet ran, and a way to drive it from IPC
    property string lastCmd: ""

    function io() { return Quickshell.shellPath("print-io.py"); }

    visible: _p > 0.001
    enabled: sh.shown
    property real _p: shown ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: sh.shown ? Theme.curveRise : Theme.curveSink } }
    property var _back: null

    // ── the page range, validated ───────────────────────────────────
    readonly property bool rangeValid: {
        if (sh.rangeAll) return true;
        var t = sh.rangeText.replace(/\s+/g, "");
        if (!/^\d+(-\d+)?(,\d+(-\d+)?)*$/.test(t)) return false;
        var parts = t.split(",");
        for (var i = 0; i < parts.length; i++) {
            var ab = parts[i].split("-"), a = parseInt(ab[0]), b = ab.length > 1 ? parseInt(ab[1]) : a;
            if (a < 1 || b < a || b > sh.pages) return false;
        }
        return true;
    }
    readonly property int sheetsCount: {
        if (sh.rangeAll || !sh.rangeValid) return sh.pages;
        var n = 0, parts = sh.rangeText.replace(/\s+/g, "").split(",");
        for (var i = 0; i < parts.length; i++) {
            var ab = parts[i].split("-"), a = parseInt(ab[0]), b = ab.length > 1 ? parseInt(ab[1]) : a;
            n += b - a + 1;
        }
        return n;
    }
    readonly property bool canPrint: sh.svc === "ok" && sh.printer !== "" && sh.rangeValid && !sh.sending
                                     && sh.previewErr === "" && sh.capsReady
    readonly property bool isImage: sh.docKind === "image"

    function open(spec) {
        var s = spec || {};
        sh.src = s;
        sh.heading = s.title || (s.path ? String(s.path).split("/").pop() : "");
        sh.sendErr = ""; sh.sending = false; sh.previewErr = ""; sh.previewPath = "";
        sh.copies = 1; sh.rangeAll = true; sh.rangeText = ""; sh.page = 1; sh.pages = 1;
        sh.orient = "auto"; sh.fit = true; sh.docKind = ""; sh.layout = s.layout || "full";
        sh.svc = "loading"; sh.capsReady = false;
        if (!sh.shown) {
            var w = sh.Window.window;
            sh._back = w && w.activeFocusItem && w.activeFocusItem !== keyCatch ? w.activeFocusItem : null;
        }
        sh.shown = true;
        keyCatch.forceActiveFocus();
        procPrinters.running = false;
        procPrinters.command = ["python3", sh.io(), "printers"];
        procPrinters.running = true;
        sh.queueRender();
    }
    function close() {
        var back = sh._back;
        sh._back = null;
        sh.shown = false;
        try { if (back && back.visible && back.enabled) back.forceActiveFocus(); } catch (e) { }
    }
    function cancel() { sh.close(); sh.cancelled(); }

    function spec(extra) {
        var o = { src: sh.src, printer: sh.printer, copies: sh.copies, range: sh.rangeAll ? "" : sh.rangeText,
                  orient: sh.orient, paper: sh.paper || "Letter", colour: sh.colour, sides: sh.sides, fit: sh.fit,
                  page: sh.page, layout: sh.layout };
        if (extra) for (var k in extra) o[k] = extra[k];
        return o;
    }

    // ── running print-io.py ─────────────────────────────────────────
    // A helper that can not be started at all says so: Quickshell then only drops `running`, there is no `exited` and
    // no end of its output, so the sheet used to wait for ever (audit F7, 2026-12-21).
    component Helper: Process {
        id: hp
        property string input: ""           // what it gets on stdin (with stdinEnabled on: written once, then closed)
        property bool _up: false
        signal notStarted()
        onStarted: {
            hp._up = true;
            if (!hp.stdinEnabled) return;
            hp.write(hp.input);
            hp.input = "";
            hp.stdinEnabled = false;
        }
        onRunningChanged: {
            if (hp.running) return;
            const up = hp._up;
            hp._up = false;
            if (!up) hp.notStarted();
        }
    }
    // The spec holds the whole text of a letter or a note, and one argument of a command line can not be longer than
    // 128 KiB: a longer one and the helper never started. So it goes in on stdin. print-io.py takes it as its argument;
    // these lines put it there once Python runs, where that limit does not count. (-P: never import from the current folder.)
    readonly property string _feed: "import os, runpy, sys\n"
                                    + "io, verb = sys.argv[1:3]\n"
                                    + "sys.path.insert(0, os.path.dirname(io))\n"
                                    + "sys.argv = [io, verb, sys.stdin.buffer.read().decode('utf-8')]\n"
                                    + "runpy.run_path(io, run_name='__main__')\n"
    function runSpec(proc, verb) {
        proc.input = JSON.stringify(sh.spec());
        proc.stdinEnabled = true;
        proc.command = ["python3", "-P", "-c", sh._feed, sh.io(), verb];
        proc.running = true;
    }

    // ── printers, then what the chosen one can do ───────────────────
    Helper {
        id: procPrinters
        onNotStarted: { sh.svc = "service"; sh.svcMsg = qsTr("The print helper could not be started."); }
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = null; }
                if (!j || !j.ok) { sh.svc = "service"; sh.svcMsg = qsTr("The print service did not answer."); return; }
                sh.printers = j.printers || [];
                sh.svcMsg = j.message || "";
                if (j.state !== "ok") { sh.svc = j.state; return; }
                sh.svc = "ok";
                var last = j.last || {}, pick = "";
                for (var i = 0; i < sh.printers.length; i++) if (sh.printers[i].name === last.printer) pick = last.printer;
                if (pick === "") pick = j.default || (sh.printers.length ? sh.printers[0].name : "");
                if (last.colour) sh.colour = last.colour;
                if (last.sides) sh.sides = last.sides;
                sh.setPrinter(pick, last.paper || "");
            }
        }
    }
    property string _wantPaper: ""
    function setPrinter(name, wantPaper) {
        sh.printer = name;
        sh.capsReady = false;
        sh._wantPaper = wantPaper || sh.paper || "";
        procCaps.running = false;
        procCaps.command = ["python3", sh.io(), "caps", name];
        procCaps.running = true;
    }
    Helper {
        id: procCaps
        onNotStarted: { sh.caps = {}; sh.capsReady = true; sh.sendErr = qsTr("The print helper could not be started."); }
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = null; }
                if (!j || !j.ok) { sh.caps = {}; sh.capsReady = true; sh.sendErr = (j && j.error) || qsTr("That printer did not answer."); return; }
                sh.caps = j;
                sh.sendErr = "";
                var want = "", sizes = j.paper || [];
                for (var i = 0; i < sizes.length; i++) if (sizes[i].value === sh._wantPaper) want = sh._wantPaper;
                sh.paper = want !== "" ? want : (j.paperDefault || (sizes.length ? sizes[0].value : "Letter"));
                if (sh.colour === "grey" && !j.canGrey) sh.colour = "colour";
                if (sh.colour === "colour" && !j.canColour && j.canGrey) sh.colour = "grey";
                if (sh.sides !== "one" && !j.duplex) sh.sides = "one";
                sh.capsReady = true;
                sh.queueRender();
            }
        }
    }

    // ── the preview (debounced; one render at a time) ───────────────
    property bool _dirty: false
    function queueRender() { renderTimer.restart(); }
    Timer { id: renderTimer; interval: 120; onTriggered: sh.startRender() }
    function startRender() {
        if (!sh.shown) return;
        if (procRender.running) { sh._dirty = true; return; }
        sh._dirty = false;
        sh.previewBusy = true;
        sh.runSpec(procRender, "render");
    }
    Helper {
        id: procRender
        onNotStarted: {
            sh.previewBusy = false;
            if (sh._dirty) { sh.startRender(); return; }
            sh.previewErr = qsTr("The preview could not be drawn: the print helper could not be started.");
            sh.previewPath = "";
        }
        stdout: StdioCollector {
            onStreamFinished: {
                sh.previewBusy = false;
                var j = null;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = null; }
                if (sh._dirty) { sh.startRender(); return; }
                if (!j || !j.ok) { sh.previewErr = (j && j.error) || qsTr("The preview could not be drawn."); sh.previewPath = ""; return; }
                sh.previewErr = "";
                sh.previewPath = j.preview;
                sh.pages = j.pages;
                sh.page = j.page;
                sh.sheetW = j.sheetW; sh.sheetH = j.sheetH;
                sh.docKind = j.kind === "image" ? "image" : "pdf";
            }
        }
    }
    onOrientChanged: queueRender()
    onPaperChanged: queueRender()
    onColourChanged: queueRender()
    onFitChanged: queueRender()
    onLayoutChanged: { sh.page = 1; queueRender(); }
    onPageChanged: if (sh.shown && sh.previewPath !== "") queueRender()

    // ── Print ───────────────────────────────────────────────────────
    function doPrint() {
        if (!sh.canPrint) return;
        sh.sending = true;
        sh.sendErr = "";
        sh.runSpec(procPrint, "print");
    }
    Helper {
        id: procPrint
        onNotStarted: { sh.sending = false; sh.sendErr = qsTr("The document was not printed: the print helper could not be started."); }
        stdout: StdioCollector {
            onStreamFinished: {
                sh.sending = false;
                var j = null;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = null; }
                if (j && j.cmd) sh.lastCmd = j.cmd.join(" ");
                if (!j || !j.ok) { sh.sendErr = (j && j.error) || qsTr("The document could not be printed."); return; }
                var nm = sh.printer;
                for (var i = 0; i < sh.printers.length; i++) if (sh.printers[i].name === sh.printer) nm = sh.printers[i].desc;
                sh.close();
                sh.printed(qsTr("Sent to %1.").arg(nm));
            }
        }
    }

    // ── test hooks (IPC-free): the fence reads these through the shell's ipc ──
    function state() {
        return JSON.stringify({ shown: sh.shown, svc: sh.svc, printer: sh.printer, copies: sh.copies, range: sh.rangeAll ? "" : sh.rangeText,
                                orient: sh.orient, paper: sh.paper, colour: sh.colour, sides: sh.sides, pages: sh.pages, page: sh.page,
                                canPrint: sh.canPrint, err: sh.sendErr || sh.previewErr, lastCmd: sh.lastCmd,
                                layout: sh.layout, fit: sh.fit, kind: (sh.src && sh.src.kind) || "" });
    }

    // keep the keyboard inside the sheet: Tab must not walk into the app behind it
    Connections {
        target: sh.Window.window
        function onActiveFocusItemChanged() {
            var w = sh.Window.window;
            if (!sh.shown || !w || !w.activeFocusItem) return;
            var it = w.activeFocusItem;
            while (it) { if (it === keyCatch) return; it = it.parent; }
            keyCatch.forceActiveFocus();
        }
    }

    Rectangle {
        anchors.fill: parent
        opacity: sh._p
        color: Theme.soften(Theme.swaVoid, 0.72)
        MouseArea { anchors.fill: parent; onClicked: { } }
    }

    FocusScope {
        id: keyCatch
        anchors.fill: parent
        focus: sh.shown
        Keys.onEscapePressed: function (ev) { sh.cancel(); ev.accepted = true; }
        Keys.onReturnPressed: function (ev) { sh.doPrint(); ev.accepted = true; }
        Keys.onEnterPressed: function (ev) { sh.doPrint(); ev.accepted = true; }
        Keys.onPressed: function (ev) {
            if (ev.key === Qt.Key_PageDown || ev.key === Qt.Key_Right) { if (sh.page < sh.pages) sh.page++; ev.accepted = true; }
            else if (ev.key === Qt.Key_PageUp || ev.key === Qt.Key_Left) { if (sh.page > 1) sh.page--; ev.accepted = true; }
            else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_P) { sh.doPrint(); ev.accepted = true; }
        }

        Item {
            id: card
            anchors.centerIn: parent
            anchors.verticalCenterOffset: (1 - sh._p) * Theme.openRisePx
            opacity: sh._p
            width: Math.min(parent.width - 2 * Theme.s5, 780)
            height: Math.min(parent.height - 2 * Theme.s5, 560)
            StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; floorOn: true; floorAlpha: Theme.floorAlpha; seam: true }
            BoardFrame { anchors.fill: parent; anchors.margins: Theme.s4; pool: false }          // T-0218: the sheet's one wine line, inside its edge
            MouseArea { anchors.fill: parent }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.s6
                spacing: Theme.s5

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    NyxIcon { name: "printer"; size: 20; color: Theme.swaTextValue }
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Print")
                        color: Theme.swaTextValue
                        font.family: Theme.fUi; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: sh.heading
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi; font.pixelSize: Theme.tBody
                        elide: Text.ElideMiddle
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s6

                    // ── the preview ────────────────────────────────
                    ColumnLayout {
                        Layout.preferredWidth: 290
                        Layout.fillHeight: true
                        spacing: Theme.s4
                        Item {
                            id: pvArea
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            RoseFace {
                                plain: true; asWell: true
                                anchors.fill: parent
                                radius: Theme.r1
                                color: Theme.soften(Theme.swaVoid, 0.55)
                                border.width: 1
                                border.color: Theme.soften(Theme.swaSeamInk, Theme.aStrong)
                            }
                            Item {
                                id: paperBox
                                readonly property real ar: sh.sheetW > 0 && sh.sheetH > 0 ? sh.sheetW / sh.sheetH : 0.77
                                readonly property real maxW: pvArea.width - 2 * Theme.s5
                                readonly property real maxH: pvArea.height - 2 * Theme.s5
                                width: Math.min(maxW, maxH * ar)
                                height: width / ar
                                anchors.centerIn: parent
                                Rectangle { anchors.fill: parent; color: "#ffffff" }
                                Image {
                                    anchors.fill: parent
                                    source: sh.previewPath !== "" ? "file://" + sh.previewPath : ""
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    cache: false
                                    asynchronous: true
                                    opacity: sh.previewBusy ? 0.55 : 1.0
                                }
                                Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, 0.5) }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.centerIn: parent
                                width: parent.width - 2 * Theme.s6
                                visible: sh.previewErr !== ""
                                textFormat: Text.PlainText
                                text: sh.previewErr
                                color: Theme.swaDangerMi
                                wrapMode: Text.Wrap
                                horizontalAlignment: Text.AlignHCenter
                                font.family: Theme.fUi; font.pixelSize: Theme.tBody
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            SetButton { text: "‹"; small: true; ghost: true; enabled: sh.page > 1; onClicked: sh.page-- }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                textFormat: Text.PlainText
                                text: qsTr("Page %1 of %2").arg(sh.page).arg(sh.pages)
                                color: Theme.swaTextSoft
                                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel
                            }
                            SetButton { text: "›"; small: true; ghost: true; enabled: sh.page < sh.pages; onClicked: sh.page++ }
                        }
                    }

                    // ── the options ────────────────────────────────
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: Theme.s4

                        // no printer / no service / still looking
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: sh.svc !== "ok"
                            spacing: Theme.s5
                            Item { Layout.fillHeight: true }
                            NyxIcon { Layout.alignment: Qt.AlignHCenter; name: "printer"; size: 40; color: Theme.swaTextLabel }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                textFormat: Text.PlainText
                                text: sh.svc === "loading" ? qsTr("Looking for printers…")
                                    : sh.svc === "none" ? qsTr("No printer is installed")
                                    : sh.svc === "service" ? qsTr("The print service is not running")
                                    : qsTr("Printing is not set up")
                                color: Theme.swaTextValue
                                font.family: Theme.fUi; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                visible: sh.svc !== "loading"
                                wrapMode: Text.Wrap
                                textFormat: Text.PlainText
                                text: sh.svc === "none" ? qsTr("Add a printer in Settings and it will be here the next time you print. The preview on the left is what would come out.")
                                    : sh.svc === "service" ? qsTr("The system's print service (CUPS) did not answer. Start it, or add a printer in Settings, then try again.")
                                    : (sh.svcMsg !== "" ? sh.svcMsg : qsTr("This computer has no print software."))
                                color: Theme.swaTextSoft
                                font.family: Theme.fUi; font.pixelSize: Theme.tBody
                            }
                            SetButton {
                                Layout.alignment: Qt.AlignHCenter
                                visible: sh.svc !== "loading"
                                text: qsTr("Add a printer…")
                                small: true
                                onClicked: { sh.cancel(); Bus.openSettings("printers"); }
                            }
                            Item { Layout.fillHeight: true }
                        }

                        // printer
                        RowLayout {
                            visible: sh.svc === "ok"
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Text { Layout.preferredWidth: 96; renderType: Theme.textCrisp; text: qsTr("Printer"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                            SetChoice {
                                id: printerPick
                                Layout.fillWidth: true
                                segmentLimit: 0
                                defaultValue: sh.printer
                                options: {
                                    var o = [];
                                    for (var i = 0; i < sh.printers.length; i++) {
                                        var p = sh.printers[i];
                                        o.push({ value: p.name, label: p.desc,
                                                 sub: (p.default ? qsTr("Default · ") : "") + (!p.accepting ? qsTr("Not accepting jobs") : p.state === "paused" ? qsTr("Paused") : p.state === "busy" ? qsTr("Busy") : qsTr("Ready")) });
                                    }
                                    return o;
                                }
                                onChosen: function (v) { sh.setPrinter(String(v), sh.paper); }
                            }
                        }
                        // copies
                        RowLayout {
                            visible: sh.svc === "ok"
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Text { Layout.preferredWidth: 96; renderType: Theme.textCrisp; text: qsTr("Copies"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                            SetButton { text: "−"; small: true; ghost: true; enabled: sh.copies > 1; onClicked: sh.copies = Math.max(1, sh.copies - 1) }
                            SetField {
                                id: copiesField
                                Layout.fillWidth: false
                                Layout.preferredWidth: 64
                                numeric: true
                                maximumLength: 2
                                text: String(sh.copies)
                                onEdited: function (t) { var n = parseInt(t); if (!isNaN(n) && n >= 1) sh.copies = Math.min(99, n); }
                                inputItem.onActiveFocusChanged: if (!inputItem.activeFocus) text = String(sh.copies)
                            }
                            SetButton { text: "+"; small: true; ghost: true; enabled: sh.copies < 99; onClicked: sh.copies = Math.min(99, sh.copies + 1) }
                            Item { Layout.fillWidth: true }
                        }
                        // pages
                        RowLayout {
                            visible: sh.svc === "ok"
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Text { Layout.preferredWidth: 96; renderType: Theme.textCrisp; text: qsTr("Pages"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                            SetChoice {
                                segmentLimit: 3
                                defaultValue: sh.rangeAll ? "all" : "range"
                                options: [{ value: "all", label: qsTr("All") }, { value: "range", label: qsTr("Range") }]
                                onChosen: function (v) { sh.rangeAll = (v === "all"); if (!sh.rangeAll) rangeField.focusField(); }
                            }
                            SetField {
                                id: rangeField
                                Layout.fillWidth: true
                                visible: !sh.rangeAll
                                placeholder: qsTr("1-3, 5")
                                invalid: !sh.rangeAll && sh.rangeText !== "" && !sh.rangeValid
                                text: sh.rangeText
                                onEdited: function (t) { sh.rangeText = t; }
                            }
                            Item { Layout.fillWidth: true; visible: sh.rangeAll }
                        }
                        // photos: the print size, several to a sheet, or a contact sheet
                        RowLayout {
                            visible: sh.svc === "ok" && sh.isPhotos
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Text { Layout.preferredWidth: 96; renderType: Theme.textCrisp; text: qsTr("Layout"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                            SetChoice {
                                id: layoutPick
                                Layout.fillWidth: true
                                segmentLimit: 0
                                defaultValue: sh.layout
                                options: [{ value: "full", label: qsTr("Full page"), sub: qsTr("one picture a sheet") },
                                          { value: "8x10", label: qsTr("8 × 10 in"), sub: qsTr("20 × 25 cm") },
                                          { value: "5x7", label: qsTr("5 × 7 in"), sub: qsTr("13 × 18 cm") },
                                          { value: "4x6", label: qsTr("4 × 6 in"), sub: qsTr("10 × 15 cm") },
                                          { value: "3.5x5", label: qsTr("3.5 × 5 in"), sub: qsTr("9 × 13 cm") },
                                          { value: "wallet", label: qsTr("Wallet"), sub: qsTr("2.5 × 3.5 in") },
                                          { value: "contact", label: qsTr("Contact sheet"), sub: qsTr("small pictures with their names") }]
                                onChosen: function (v) { sh.layout = String(v); }
                            }
                        }
                        // orientation
                        RowLayout {
                            visible: sh.svc === "ok"
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Text { Layout.preferredWidth: 96; renderType: Theme.textCrisp; text: qsTr("Orientation"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                            SetChoice {
                                segmentLimit: 3
                                defaultValue: sh.orient
                                options: [{ value: "auto", label: qsTr("Auto") }, { value: "portrait", label: qsTr("Portrait") }, { value: "landscape", label: qsTr("Landscape") }]
                                onChosen: function (v) { sh.orient = String(v); }
                            }
                            Item { Layout.fillWidth: true }
                        }
                        // paper
                        RowLayout {
                            visible: sh.svc === "ok"
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Text { Layout.preferredWidth: 96; renderType: Theme.textCrisp; text: qsTr("Paper"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                            SetChoice {
                                id: paperPick
                                Layout.fillWidth: true
                                segmentLimit: 0
                                defaultValue: sh.paper
                                emptyText: qsTr("Printer default")
                                options: {
                                    var o = [], s = (sh.caps && sh.caps.paper) || [];
                                    for (var i = 0; i < s.length; i++) o.push({ value: s[i].value, label: s[i].label, sub: s[i].sub });
                                    return o;
                                }
                                onChosen: function (v) { sh.paper = String(v); }
                            }
                        }
                        // colour
                        RowLayout {
                            visible: sh.svc === "ok"
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Text { Layout.preferredWidth: 96; renderType: Theme.textCrisp; text: qsTr("Colour"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                            SetChoice {
                                enabled: !!(sh.caps && sh.caps.canColour && sh.caps.canGrey) || !(sh.caps && sh.caps.colourKey)
                                segmentLimit: 3
                                defaultValue: sh.colour
                                options: [{ value: "colour", label: qsTr("Colour") }, { value: "grey", label: qsTr("Greyscale") }]
                                onChosen: function (v) { sh.colour = String(v); }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                visible: !!(sh.caps && sh.caps.colourKey && !sh.caps.canColour)
                                text: qsTr("Black and white printer")
                                color: Theme.swaTextLabel
                                font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                            }
                            Item { Layout.fillWidth: true }
                        }
                        // two-sided (only where the printer offers it)
                        RowLayout {
                            visible: sh.svc === "ok" && !!(sh.caps && sh.caps.duplex)
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Text { Layout.preferredWidth: 96; renderType: Theme.textCrisp; text: qsTr("Two-sided"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                            SetChoice {
                                segmentLimit: 3
                                defaultValue: sh.sides
                                options: {
                                    var o = [{ value: "one", label: qsTr("Off") }], sd = (sh.caps && sh.caps.sides) || {};
                                    if (sd.long) o.push({ value: "long", label: qsTr("Long edge") });
                                    if (sd.short) o.push({ value: "short", label: qsTr("Short edge") });
                                    return o;
                                }
                                onChosen: function (v) { sh.sides = String(v); }
                            }
                            Item { Layout.fillWidth: true }
                        }
                        // fit (pictures and PDFs)
                        RowLayout {
                            visible: sh.svc === "ok" && (sh.docKind === "image" || (sh.isPhotos && sh.layout !== "contact") || (sh.src && sh.src.kind === "file" && String(sh.src.path || "").toLowerCase().slice(-4) === ".pdf"))
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Text { Layout.preferredWidth: 96; renderType: Theme.textCrisp; textFormat: Text.PlainText; text: sh.isPhotos ? qsTr("In the frame") : qsTr("Scale"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                            SetChoice {
                                segmentLimit: 3
                                defaultValue: sh.fit ? "fit" : "full"
                                options: sh.isPhotos ? [{ value: "fit", label: qsTr("Whole picture") }, { value: "full", label: qsTr("Fill (trim edges)") }]
                                                     : [{ value: "fit", label: qsTr("Fit to page") }, { value: "full", label: qsTr("Actual size") }]
                                onChosen: function (v) { sh.fit = (v === "fit"); }
                            }
                            Item { Layout.fillWidth: true }
                        }
                        Item { Layout.fillHeight: true; visible: sh.svc === "ok" }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: sh.sendErr !== "" ? sh.sendErr
                            : sh.sending ? qsTr("Sending to the printer…")
                            : (sh.svc === "ok" && !sh.rangeValid) ? qsTr("The page range is not valid. This document has %1 pages. Write it like 1-3, 5.").arg(sh.pages)
                            : sh.svc === "ok" ? (sh.sheetsCount === 1 ? qsTr("1 page") : qsTr("%1 pages").arg(sh.sheetsCount)) + (sh.copies > 1 ? qsTr(" × %1 copies").arg(sh.copies) : "")
                            : ""
                        color: (sh.sendErr !== "" || (sh.svc === "ok" && !sh.rangeValid)) ? Theme.swaDangerMi : Theme.swaTextSoft
                        font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    }
                    SetButton { text: qsTr("Cancel"); small: true; ghost: true; onClicked: sh.cancel() }
                    SetButton { text: qsTr("Print"); small: true; primary: true; enabled: sh.canPrint; busy: sh.sending; busyText: qsTr("Sending…"); onClicked: sh.doPrint() }
                }
            }
        }
    }
}
