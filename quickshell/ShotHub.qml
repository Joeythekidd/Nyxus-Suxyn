pragma ComponentBehavior: Bound
// Nyxus Suxyn — SCREENSHOT. The capture hub: region · window · screen · last region · text (OCR) · colour,
// a delay timer with an on-screen countdown, what happens after (copy / open the editor), screen recording,
// the library of shots with per-shot actions (annotate, Viewer, copy, copy path, pin, share, Trash), and the
// options behind it (folder, filename template, format, pointer, sound). The editor is ShotEditor.qml.
//
// Kit: AppSeg (pages, the delay, what happens after, filters), AppGhost + AppBar (the action bar), AppCap,
// SetRow / SetCard (the shell's own row and section), AppSheet (the one confirm). 560 x 480 is the window.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "NyxOpen.js" as NyxOpen
import "ShotDoc.js" as Doc
import "./storekit"

AppWindow {
    id: hub

    titleText: qsTr("Screenshot")
    iconName: "nyxus-screenshot"
    subtitleText: qsTr("Region · window · screen")
    open: Bus.screenshotOpen
    onDismissed: Bus.screenshotOpen = false
    implicitWidth: 560
    implicitHeight: 480
    minimumSize: Qt.size(480, 400)

    signal annotateRequested(string path)
    signal pinRequested(string path)
    signal viewerRequested(string path)

    // ── preferences (~/.config/nyxus/screenshot.json; screenshot-io.py reads the same file) ──
    readonly property string home: Quickshell.env("HOME") || ""
    readonly property var defaults: ({
        delay: 0, edit: false, copy: true, cursor: false, sound: false, format: "png",
        template: "nyxus-%Y%m%d-%H%M%S",
        folder: hub.home + "/Pictures/Screenshots", share: hub.home + "/Pictures/Shared"
    })
    property var p: hub.defaults
    function pref(k) { return hub.p[k] !== undefined ? hub.p[k] : hub.defaults[k]; }
    function setPref(k, v) {
        var n = {};
        for (var a in hub.p) n[a] = hub.p[a];
        n[k] = v;
        hub.p = n;
        Quickshell.execDetached(["python3", Quickshell.shellPath("screenshot-io.py"), "setpref", k, JSON.stringify(v)]);
        if (k === "folder" || k === "format") hub.refresh();
    }
    FileView {
        id: prefFile
        path: hub.home + "/.config/nyxus/screenshot.json"
        blockLoading: true
        printErrors: false
        atomicWrites: true
        watchChanges: true
        onFileChanged: prefFile.reload()
        onLoaded: {
            try {
                var j = JSON.parse(prefFile.text()), n = {};
                for (var a in hub.defaults) n[a] = hub.defaults[a];
                for (var b in j) n[b] = j[b];
                hub.p = n;
            } catch (e) { }
        }
    }
    readonly property int delay: hub.pref("delay")
    readonly property bool narrow: hub.width < 520

    // ── the library ─────────────────────────────────────────────────
    property var shots: []
    property int libCount: 0
    property int libToday: 0
    property real libBytes: 0
    property string libDir: ""
    property string selPath: ""
    property string status: ""
    property string page: "capture"
    property string scope: "today"
    property string askTrash: ""
    readonly property var latest: hub.shots.length > 0 ? hub.shots[0] : null
    readonly property var selShot: {
        for (var i = 0; i < hub.shots.length; i++) if (hub.shots[i].path === hub.selPath) return hub.shots[i];
        return null;
    }
    readonly property var view: {
        var today = Qt.formatDate(new Date(), "yyyy-MM-dd"), out = [];
        for (var i = 0; i < hub.shots.length; i++)
            if (hub.scope === "all" || hub.shots[i].day === today) out.push(hub.shots[i]);
        return out;
    }
    readonly property real viewBytes: {
        var b = 0;
        for (var i = 0; i < hub.view.length; i++) b += hub.view[i].bytes;
        return b;
    }
    readonly property var groups: {
        var g = [], idx = {};
        for (var i = 0; i < hub.view.length; i++) {
            var d = hub.view[i].day;
            if (idx[d] === undefined) { idx[d] = g.length; g.push({ day: d, label: hub.dayLabel(d), shots: [] }); }
            g[idx[d]].shots.push(hub.view[i]);
        }
        return g;
    }

    function io() { return Quickshell.shellPath("screenshot-io.py"); }   // the running tree, wherever it is installed
    function refresh() { recProc.running = false; recProc.running = true; }
    onOpenChanged: if (open) hub.refresh(); else uiLinger.restart()

    function dayLabel(d) {
        var t = new Date(), y = new Date(t.getTime() - 86400000);
        if (d === Qt.formatDate(t, "yyyy-MM-dd")) return qsTr("Today");
        if (d === Qt.formatDate(y, "yyyy-MM-dd")) return qsTr("Yesterday");
        var p = d.split("-");
        return Qt.formatDate(new Date(+p[0], +p[1] - 1, +p[2]), "dddd d MMMM");
    }
    function human(b) {
        if (b < 1024) return b + " B";
        if (b < 1048576) return Math.round(b / 1024) + " KB";
        if (b < 1073741824) return (b / 1048576).toFixed(1) + " MB";
        return (b / 1073741824).toFixed(1) + " GB";
    }
    function ago(mt) {
        var s = Math.max(0, Math.round(Date.now() / 1000 - mt));
        if (s < 60) return qsTr("just now");
        if (s < 3600) return qsTr("%1 min ago").arg(Math.round(s / 60));
        if (s < 86400) return qsTr("%1 h ago").arg(Math.round(s / 3600));
        return qsTr("%1 d ago").arg(Math.round(s / 86400));
    }
    function dims(s) { return s.w > 0 ? s.w + " × " + s.h : ""; }
    function info(s) {
        var a = [];
        if (hub.dims(s) !== "") a.push(hub.dims(s));
        a.push(hub.human(s.bytes));
        a.push(hub.ago(s.mtime));
        return a.join("  ·  ");
    }
    function nextName() {
        var t = Doc.fmtTemplate(hub.pref("template") || hub.defaults.template, new Date(), "region", hub.libToday + 1);
        return t + (hub.pref("format") === "jpg" ? ".jpg" : ".png");
    }

    // ── capturing ───────────────────────────────────────────────────
    property string pending: ""
    property bool counting: false
    property int remaining: 0
    property int total: 0
    readonly property var modeNames: ({
        region: qsTr("Region"), window: qsTr("Window"), fullscreen: qsTr("Screen"),
        lastregion: qsTr("Last region"), text: qsTr("Text"), eyedrop: qsTr("Colour"), scroll: qsTr("Scrolling")
    })
    readonly property bool busy: hub.pending.length > 0

    function shoot(mode, secs) {
        if (hub.busy) return;
        var d = secs === undefined ? hub.delay : secs;
        hub.pending = mode;
        hub.status = "";
        Bus.screenshotOpen = false;
        if (d > 0) {
            hub.remaining = d; hub.total = d; hub.counting = true;
            tick.restart();
        } else hideTimer.restart();
    }
    function cancelPending() {
        tick.stop(); hideTimer.stop();
        hub.counting = false; hub.pending = "";
        hub.status = qsTr("Cancelled.");
        Bus.screenshotOpen = true;
    }
    Timer {
        id: tick
        interval: 1000
        repeat: true
        onTriggered: {
            hub.remaining--;
            if (hub.remaining <= 0) { tick.stop(); hub.counting = false; hideTimer.restart(); }
        }
    }
    Timer {
        id: hideTimer
        interval: 220
        onTriggered: {
            if (hub.pending === "scroll") {
                scrollProc.command = ["python3", hub.io(), "scroll"].concat(hub.scrollRegion !== "" ? [hub.scrollRegion] : []);
                hub.scrollRegion = "";
                scrollProc.running = false;
                scrollProc.running = true;
                return;
            }
            capProc.command = ["python3", hub.io(), hub.pending === "eyedrop" ? "eyedrop" : hub.pending];
            capProc.running = false;
            capProc.running = true;
        }
    }
    function rec(kind) {
        recCmd.command = ["python3", hub.io(), "record", kind];
        recCmd.running = false;
        recCmd.running = true;
        if (kind === "stop") hub.status = qsTr("Recording stop sent.");
        else { Bus.screenshotOpen = false; hub.status = qsTr("Recording…"); }
    }

    Process {
        id: recProc
        running: false
        command: ["python3", hub.io(), "recents", "120", "all"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    hub.shots = j.shots || [];
                    hub.libCount = j.count || 0;
                    hub.libToday = j.today || 0;
                    hub.libBytes = j.bytes || 0;
                    hub.libDir = j.dir || "";
                } catch (e) { }
            }
        }
    }
    Process {
        id: capProc
        running: false
        command: ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                var j = {};
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false, error: qsTr("Capture did not finish.") }; }
                hub.capDone(j);
            }
        }
    }
    // the scrolling capture streams {"progress":…} lines and ends with the result
    property bool scrolling: false
    property var scrollInfo: ({ frames: 0, height: 0, region: "" })
    property string scrollRegion: ""
    function ocrOpen(path) { Bus.screenshotOpen = true; hub.ocr(path); }
    function scrollStop() { Quickshell.execDetached(["python3", hub.io(), "scrollstop"]); hub.status = qsTr("Stitching…"); }
    Process {
        id: scrollProc
        running: false
        command: ["true"]
        stdout: SplitParser {
            onRead: function (line) {
                var j;
                try { j = JSON.parse(line); } catch (e) { return; }
                if (j.progress) { hub.scrolling = true; hub.scrollInfo = j.progress; if (j.progress.region) hub.scrollGeom = j.progress.region; }
                else { hub.scrolling = false; hub.capDone(j); }
            }
        }
        onExited: if (hub.scrolling) { hub.scrolling = false; hub.pending = ""; Bus.screenshotOpen = true; }
    }
    property string scrollGeom: ""
    function capDone(j) {
        var mode = hub.pending;
        hub.pending = "";
        if (j.ok && j.path) {
            hub.status = qsTr("Saved %1").arg(j.path.replace(/^.*\//, "")) + (j.frames ? qsTr("  ·  %1 frames, %2 px tall").arg(j.frames).arg(j.h) : "") + (hub.pref("copy") ? qsTr("  ·  copied") : "");
            hub.selPath = j.path;
            hub.refresh();
            if (hub.pref("edit")) { hub.annotateRequested(j.path); return; }
        } else if (j.ok && j.ocrPath) {
            hub.status = qsTr("Reading the text…");
            Bus.screenshotOpen = true;
            hub.ocr(j.ocrPath);
            return;
        } else if (j.ok && j.text !== undefined) {
            hub.status = qsTr("Copied %1 characters of text").arg(j.chars);
        } else if (j.ok && j.color) {
            hub.status = qsTr("Colour %1 copied").arg(j.color);
        } else if (j.error === "cancelled") hub.status = qsTr("Cancelled.");
        else hub.status = j.error || qsTr("Capture did not finish.");
        Bus.screenshotOpen = true;
        hub.refresh();
    }
    Process { id: recCmd; running: false; command: ["true"] }

    Py { id: pyA }
    Py { id: pyB }
    component Py: Process {
        id: py
        property var done: null
        stdout: StdioCollector {
            onStreamFinished: {
                var j;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false, error: "no answer" }; }
                if (py.done) py.done(j);
            }
        }
        function call(args, cb) {
            py.done = cb;
            py.command = ["python3", hub.io()].concat(args);
            py.running = false;
            py.running = true;
        }
    }

    // ── per-shot actions ────────────────────────────────────────────
    function copyShot(s) { pyA.call(["copy", s.path], function (j) { hub.status = j.ok ? qsTr("Copied %1 to the clipboard").arg(s.name) : j.error; }); }
    function copyPath(s) { pyA.call(["copytext", s.path], function (j) { hub.status = j.ok ? qsTr("Path copied") : j.error; }); }
    function shareShot(s) { pyB.call(["share", s.path], function (j) { hub.status = j.ok ? qsTr("Copied to %1").arg(j.dir) : j.error; }); }
    function trashShot(path) {
        pyB.call(["trash", path], function (j) {
            hub.status = j.ok ? qsTr("Moved to the Trash") : j.error;
            if (hub.selPath === path) hub.selPath = "";
            hub.refresh();
        });
    }
    function reveal(path) { Quickshell.execDetached(NyxOpen.open(path.replace(/\/[^\/]*$/, ""))); }
    function shotEntries(s) {
        return [
            { label: qsTr("Annotate"), icon: "pen", hint: "Enter", action: function () { hub.annotateRequested(s.path); } },
            { label: qsTr("Open in Photos"), icon: "img", hint: "Space", action: function () { hub.viewerRequested(s.path); } },
            { separator: true },
            { label: qsTr("Copy image"), icon: "copy", hint: "Ctrl+C", action: function () { hub.copyShot(s); } },
            { label: qsTr("Copy text from the picture"), icon: "shot-ocr", action: function () { hub.ocr(s.path); } },
            { label: qsTr("Copy path"), icon: "clip", hint: "Ctrl+Shift+C", action: function () { hub.copyPath(s); } },
            { label: qsTr("Pin to screen"), icon: "shot-pin", action: function () { hub.pinRequested(s.path); } },
            { label: qsTr("Share to folder"), icon: "share", action: function () { hub.shareShot(s); } },
            { label: qsTr("Show in Files"), icon: "folder", action: function () { hub.reveal(s.path); } },
            { label: qsTr("Set as wallpaper"), icon: "img", action: function () { Quickshell.execDetached(["nyxus-context-menu.sh", "act", "wallpaper", s.path]); hub.status = qsTr("Wallpaper set"); } },
            { separator: true },
            { label: qsTr("Move to Trash"), icon: "trash", hint: "Del", danger: true, confirm: false, why: "asks-itself", action: function () { hub.askTrash = s.path; } }
        ];
    }

    // ── Phase 10: the keyboard, everywhere in the hub ─────────────────
    // Capture page: R region · W window · S screen · L last region · T copy text · P scrolling page · C colour.
    // Recents: arrows move (three across), Home/End, Enter annotates, Space opens in Photos, Ctrl+C copies the
    // image, Ctrl+Shift+C the path, Delete asks to trash, Menu / Shift+F10 the shot's menu. Ctrl+1..3 pages.
    function moveSel(d) {
        var v = hub.view;
        if (!v.length) return;
        var i = -1;
        for (var k = 0; k < v.length; k++) if (v[k].path === hub.selPath) { i = k; break; }
        i = i < 0 ? 0 : Math.max(0, Math.min(v.length - 1, i + d));
        hub.selPath = v[i].path;
    }
    function onKey(ev) {
        var k = ev.key, ctrl = ev.modifiers & Qt.ControlModifier, shift = ev.modifiers & Qt.ShiftModifier;
        if (ctrl && k >= Qt.Key_1 && k <= Qt.Key_3) { hub.page = ["capture", "recents", "options"][k - Qt.Key_1]; return true; }
        if (hub.page === "capture" && !ctrl && !hub.busy) {
            var m = { "R": "region", "W": "window", "S": "fullscreen", "L": "lastregion", "T": "text", "C": "eyedrop", "P": "scroll" }[String(ev.text || "").toUpperCase()];
            if (m) { hub.shoot(m); return true; }
        }
        if (hub.page !== "recents") return false;
        var s = hub.selShot;
        if (k === Qt.Key_Right) { hub.moveSel(1); return true; }
        if (k === Qt.Key_Left) { hub.moveSel(-1); return true; }
        if (k === Qt.Key_Down) { hub.moveSel(3); return true; }
        if (k === Qt.Key_Up) { hub.moveSel(-3); return true; }
        if (k === Qt.Key_Home) { hub.moveSel(-1e6); return true; }
        if (k === Qt.Key_End) { hub.moveSel(1e6); return true; }
        if (!s) return false;
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { hub.annotateRequested(s.path); return true; }
        if (k === Qt.Key_Space) { hub.viewerRequested(s.path); return true; }
        if (ctrl && shift && k === Qt.Key_C) { hub.copyPath(s); return true; }
        if (ctrl && k === Qt.Key_C) { hub.copyShot(s); return true; }
        if (k === Qt.Key_Delete) { hub.askTrash = s.path; return true; }
        if (k === Qt.Key_Menu || (k === Qt.Key_F10 && shift)) { Menu.openAtPointer(hub.shotEntries(s), null, s.name, 0, 0); return true; }
        return false;
    }
    function takeKeys() { if (ui.item) ui.item.keys(); }
    function fileUri(p) { return "file://" + encodeURI(String(p)).replace(/#/g, "%23").replace(/\?/g, "%3F"); }

    // ══════════════════════════════════════════════════════════════
    component ModeTile: Item {
        id: mt
        property string mode: ""
        property string glyph: ""
        property string label: ""
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.preferredHeight: 76
        opacity: hub.busy ? 0.5 : 1
        RoseFace {
            asWell: true; roseRadius: Theme.rPlate
            id: face
            anchors.fill: parent
            radius: Theme.r2
            color: Theme.soften(Theme.swaWashInk, Theme.aFaint)
            border.width: Theme.hair
            border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
            HoverWash { rose: Theme.rose; anchors.fill: parent; radius: face.radius; hovered: mtHov.hovered; pressed: mtTap.pressed }
        }
        Column {
            x: Math.round((parent.width - width) / 2)
            y: Math.round((parent.height - height) / 2)
            spacing: Theme.s3
            SetGlyph { plain: Theme.mxBleed; mx: Theme.mx
                anchors.horizontalCenter: parent.horizontalCenter
                name: mt.glyph
                size: 32
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                textFormat: Text.PlainText
                text: mt.label
                color: Theme.swaTextValue
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                font.weight: Font.Medium
                renderType: Theme.textCrisp
            }
        }
        HoverHandler { id: mtHov; enabled: !hub.busy; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: mtTap; enabled: !hub.busy; onTapped: hub.shoot(mt.mode) }
    }

    component MiniTile: Item {
        id: mn
        property string mode: ""
        property string glyph: ""
        property string label: ""
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.preferredHeight: Theme.instBtnH
        opacity: hub.busy ? 0.5 : 1
        RoseFace { bare: Theme.mxBleed; SwaPlate {}
            pressed: rfTap1.pressed; hot: mnHov.hovered
            id: mface
            anchors.fill: parent
            radius: Theme.r1
            color: Theme.soften(Theme.swaTextLabel, mnHov.hovered ? Theme.aRim : 0.08)
            border.width: Theme.hair
            border.color: Theme.soften(Theme.swaSeamInk, mnHov.hovered ? Theme.aFocus : 0.6)
        }
        Row {
            x: Math.round((parent.width - width) / 2)
            y: Math.round((parent.height - height) / 2)
            spacing: Theme.s3
            SetGlyph { mx: Theme.mx; anchors.verticalCenter: parent.verticalCenter; name: mn.glyph; size: 16; color: mnHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: mn.label
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                font.weight: Font.Medium
                renderType: Theme.textCrisp
            }
        }
        HoverHandler { id: mnHov; enabled: !hub.busy; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: rfTap1; enabled: !hub.busy; onTapped: hub.shoot(mn.mode) }
    }

    component Cell: Item {
        id: cell
        property var s: null
        readonly property bool on: hub.selPath === cell.s.path
        readonly property real thumbH: Math.round(width * 0.58)
        implicitHeight: cell.thumbH + Theme.s3 + Theme.tCaption + Theme.s4 + 4
        // T-0145: a capture's own colour, read from the thumbnail that is on show, as a soft light in the glass under it
        AppStage.Own { id: cellOwn; source: hub.fileUri(cell.s.path); picture: cellImg }
        AppStage.Light {
            visible: cellOwn.known && !Theme.mxBleed      // T-0218: nothing is laid over the glass
            x: Math.round(-cell.width * 0.2); y: Math.round(-cell.thumbH * 0.35)
            width: Math.round(cell.width * 1.4); height: Math.round(cell.thumbH * 1.7)
            tone: cellOwn.tint
            level: cell.on || cHov.hovered ? 0.56 : 0.42
        }
        SmoothRect {
            id: tface
            x: 0
            y: 0
            width: cell.width
            height: cell.thumbH
            radius: Theme.r1
            color: Theme.swaVoid
            border.width: cell.on ? 2 : Theme.hair
            border.color: Theme.mxBleed ? (cell.on ? Theme.wineGraph : "transparent") : cell.on ? Theme.swaWeave : Theme.soften(Theme.swaWashInk, Theme.aWash)   // copper weave: the chosen capture's edge
            clip: true
            Image {
                id: cellImg
                anchors.fill: parent
                anchors.margins: cell.on ? 2 : 0
                source: "file://" + cell.s.path
                sourceSize.width: 360
                sourceSize.height: 240
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
            }
            HoverWash { rose: Theme.rose; anchors.fill: parent; radius: tface.radius; hovered: cHov.hovered; pressed: cTap.pressed }
        }
        Text {
            x: 0
            y: cell.thumbH + Theme.s3
            width: cell.width
            text: Qt.formatTime(new Date(cell.s.mtime * 1000), Prefs.timeFmt) + (hub.dims(cell.s) !== "" ? "   " + hub.dims(cell.s) : "")
            color: cell.on ? Theme.swaTextValue : Theme.swaTextSoft
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tCaption + 1
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
        HoverHandler { id: cHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: cTap; onTapped: { hub.selPath = cell.s.path; hub.takeKeys(); } onDoubleTapped: hub.annotateRequested(cell.s.path) }
        // drag the picture OUT — into a chat, a browser, Files, the desktop (text/uri-list), Phase 10
        Item {
            id: cDrag
            width: 1; height: 1
            Drag.dragType: Drag.Automatic
            Drag.supportedActions: Qt.CopyAction
            Drag.proposedAction: Qt.CopyAction
            Drag.active: cDragH.active
            Drag.imageSource: "file://" + cell.s.path
            Drag.mimeData: ({ "text/uri-list": hub.fileUri(cell.s.path) + "\r\n" })
            Drag.onDragFinished: { cDrag.x = 0; cDrag.y = 0; }
        }
        DragHandler { id: cDragH; target: cDrag; dragThreshold: 10; onActiveChanged: if (active) hub.selPath = cell.s.path }
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: { hub.selPath = cell.s.path; Menu.openAtPointer(hub.shotEntries(cell.s), null, cell.s.name, 0, 0); }
        }
    }

    // ── the window's content ─────────────────────────────────────────
    // Built when the window opens and let go half a minute after it closes: the hotkeys need only what stands above, and these
    // 5,000 objects stood there from login to log out (perf-memory-1212). `ocr()` waits until it is there.
    property var ocrAsked: null
    function ocr(path) { hub.ocrAsked = path; hub.ocrGo(); }
    function ocrGo() { if (hub.ocrAsked !== null && ui.item) { var p = hub.ocrAsked; hub.ocrAsked = null; ui.item.ocr(p); } }
    Timer { id: uiLinger; interval: 30000 }
    PageLoader {
        id: ui
        seedPass: 2
        anchors.fill: parent
        focus: true
        active: hub.open || uiLinger.running || hub.busy
        onLoaded: { ui.item.keys(); hub.ocrGo(); }
        sourceComponent: Item {
            function keys() { keyHost.forceActiveFocus(); }
            function ocr(path) { ocrSheet.open(path, ""); }
            ColumnLayout {
                id: keyHost
                anchors.fill: parent
                spacing: Theme.s4
                focus: true
                Keys.onPressed: function (ev) { ev.accepted = hub.onKey(ev); }

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.instBtnH
                    AppSeg {
                        x: Math.round((parent.width - width) / 2)
                        options: [{ value: "capture", label: qsTr("Capture") },
                                  { value: "recents", label: qsTr("Recents") + (hub.libToday > 0 ? "  " + hub.libToday : "") },
                                  { value: "options", label: qsTr("Options") }]
                        value: hub.page
                        onSelected: function (v) { hub.page = v; }
                    }
                }

                StackLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    currentIndex: hub.page === "capture" ? 0 : hub.page === "recents" ? 1 : 2

                    // ── CAPTURE ─────────────────────────────────────────────
                    Item {
                        Flickable {
                            id: capFlick
                            anchors.fill: parent
                            anchors.rightMargin: capFlick.contentHeight > capFlick.height + 1 ? Theme.s4 : 0
                            clip: true
                            contentWidth: width
                            contentHeight: capCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: capCol
                                width: capFlick.width
                                spacing: Theme.s4

                                SetRow {
                                    id: head
                                    readonly property bool rec: RecordWatch.active
                                    title: hub.counting ? qsTr("%1 in %2…").arg(hub.modeNames[hub.pending] || "").arg(hub.remaining)
                                         : hub.busy ? qsTr("Waiting for your %1…").arg((hub.modeNames[hub.pending] || "").toLowerCase())
                                         : head.rec ? qsTr("Recording the screen") : qsTr("Ready to capture")
                                    sub: hub.status !== "" ? hub.status
                                       : hub.latest ? qsTr("Latest  ·  %1").arg(hub.info(hub.latest))
                                       : qsTr("Pictures go to %1").arg(hub.pref("folder").replace(hub.home, "~"))
                                    chip: hub.counting ? qsTr("Counting") : hub.busy ? qsTr("Armed") : head.rec ? qsTr("Recording") : qsTr("Ready")
                                    chipTone: hub.counting || hub.busy ? "warn" : head.rec ? "hot" : "ok"
                                    lead: [
                                        Rectangle {
                                            id: lth
                                            anchors.fill: parent
                                            radius: Theme.r1
                                            color: Theme.swaVoid
                                            border.width: Theme.hair
                                            border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                                            clip: true
                                            Image {
                                                anchors.fill: parent
                                                source: hub.latest ? "file://" + hub.latest.path : ""
                                                sourceSize.width: 128
                                                sourceSize.height: 96
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                visible: hub.latest !== null
                                            }
                                            SetGlyph { mx: Theme.mx
                                                visible: hub.latest === null
                                                anchors.centerIn: parent
                                                name: "cam"
                                                size: 16
                                            }
                                        }
                                    ]
                                    AppGhost {
                                        visible: hub.latest !== null && !hub.busy
                                        text: qsTr("Annotate")
                                        icon: "pen"
                                        ghost: true
                                        onClicked: hub.annotateRequested(hub.latest.path)
                                    }
                                    AppGhost {
                                        visible: hub.busy
                                        text: qsTr("Cancel")
                                        ghost: true
                                        danger: true
                                        onClicked: hub.cancelPending()
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s4
                                    ModeTile { mode: "region"; glyph: "shot-region"; label: qsTr("Region") }
                                    ModeTile { mode: "window"; glyph: "win"; label: qsTr("Window") }
                                    ModeTile { mode: "fullscreen"; glyph: "display"; label: qsTr("Screen") }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s4
                                    MiniTile { mode: "lastregion"; glyph: "shot-lastregion"; label: qsTr("Last region") }
                                    MiniTile { mode: "text"; glyph: "shot-ocr"; label: qsTr("Copy text") }
                                    MiniTile { mode: "scroll"; glyph: "shot-scroll"; label: qsTr("Scrolling") }
                                    MiniTile { mode: "eyedrop"; glyph: "brush"; label: qsTr("Colour") }
                                }

                                SetRow {
                                    title: qsTr("Delay")
                                    icon: "clock"
                                    AppSeg {
                                        options: [{ value: 0, label: qsTr("Off") }, { value: 3, label: "3 s" }, { value: 5, label: "5 s" }, { value: 10, label: "10 s" }]
                                        value: hub.delay
                                        onSelected: function (v) { hub.setPref("delay", v); }
                                    }
                                }
                                SetRow {
                                    title: qsTr("After a capture")
                                    icon: "img"
                                    AppSeg {
                                        options: [{ value: false, label: qsTr("Save and copy") }, { value: true, label: qsTr("Open editor") }]
                                        value: hub.pref("edit")
                                        onSelected: function (v) { hub.setPref("edit", v); }
                                    }
                                }
                                SetRow {
                                    title: qsTr("Record")
                                    icon: "play"
                                    Row {
                                        spacing: Theme.s3
                                        AppGhost { text: qsTr("Region"); ghost: true; onClicked: hub.rec("region") }
                                        AppGhost { text: qsTr("Window"); ghost: true; onClicked: hub.rec("window") }
                                        AppGhost { text: qsTr("Screen"); ghost: true; onClicked: hub.rec("fullscreen") }
                                        AppGhost { text: qsTr("Stop"); icon: "pause"; danger: true; enabled: RecordWatch.active; onClicked: hub.rec("stop") }
                                    }
                                }
                            }
                        }
                        ScrollRail {
                            flick: capFlick
                            visible: capFlick.contentHeight > capFlick.height + 1
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                        }
                    }

                    // ── RECENTS ─────────────────────────────────────────────
                    Item {
                      ColumnLayout {
                        anchors.fill: parent
                        spacing: Theme.s4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s5
                            AppSeg {
                                options: [{ value: "today", label: qsTr("Today") }, { value: "all", label: qsTr("All") }]
                                value: hub.scope
                                onSelected: function (v) { hub.scope = v; }
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: qsTr("%1 shots").arg(hub.view.length) + "  ·  " + hub.human(hub.viewBytes)
                                      + (hub.scope === "today" && hub.libCount > hub.view.length ? "  ·  " + qsTr("%1 in all").arg(hub.libCount) : "")
                                color: Theme.swaTextSoft
                                font.family: Theme.swaNum
                                font.pixelSize: Theme.tLabel
                                font.features: ({ "tnum": 1 })
                                renderType: Theme.textCrisp
                            }
                            AppGhost {
                                icon: "folder"
                                ghost: true
                                text: qsTr("Folder")
                                onClicked: Quickshell.execDetached(NyxOpen.open(hub.libDir))
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Flickable {
                                id: libFlick
                                anchors.fill: parent
                                anchors.rightMargin: libFlick.contentHeight > libFlick.height + 1 ? Theme.s5 : 0
                                clip: true
                                contentWidth: width
                                contentHeight: libCol.implicitHeight
                                boundsBehavior: Flickable.StopAtBounds
                                visible: hub.view.length > 0
                                Column {
                                    id: libCol
                                    width: libFlick.width
                                    spacing: Theme.s4
                                    Repeater {
                                        model: hub.groups
                                        delegate: Column {
                                            id: grp
                                            required property var modelData
                                            width: libCol.width
                                            spacing: Theme.s3
                                            AppCap { label: grp.modelData.label; width: parent.width; ruled: true }
                                            Flow {
                                                id: flow
                                                width: parent.width
                                                spacing: Theme.s4
                                                readonly property real cw: Math.floor((width - 2 * Theme.s4) / 3)
                                                Repeater {
                                                    model: grp.modelData.shots
                                                    delegate: Cell {
                                                        required property var modelData
                                                        s: modelData
                                                        width: flow.cw
                                                        height: implicitHeight
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            SetEmpty {
                                visible: hub.view.length === 0
                                anchors.fill: parent
                                icon: "cam"
                                title: hub.scope === "today" ? qsTr("No shots today") : qsTr("No shots yet")
                                text: qsTr("Pick a mode on the Capture page, or press Print.")
                            }
                            ScrollRail {
                                flick: libFlick
                                visible: hub.view.length > 0 && libFlick.contentHeight > libFlick.height + 1
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                            }
                        }

                        AppBar {
                            minH: Theme.gramRowBase
                            AppGhost {
                                text: qsTr("Annotate")
                                icon: "pen"
                                primary: true
                                enabled: hub.selShot !== null
                                onClicked: hub.annotateRequested(hub.selShot.path)
                            }
                            AppGhost { text: hub.narrow ? "" : qsTr("Copy"); icon: "copy"; ghost: true; enabled: hub.selShot !== null; onClicked: hub.copyShot(hub.selShot) }
                            AppGhost { text: hub.narrow ? "" : qsTr("Pin"); icon: "shot-pin"; ghost: true; enabled: hub.selShot !== null; onClicked: hub.pinRequested(hub.selShot.path) }
                            AppGhost { text: hub.narrow ? "" : qsTr("Share"); icon: "share"; ghost: true; enabled: hub.selShot !== null; onClicked: hub.shareShot(hub.selShot) }
                            trailing: [
                                AppGhost { icon: "more"; ghost: true; enabled: hub.selShot !== null
                                    onClicked: Menu.openAtPointer(hub.shotEntries(hub.selShot), null, hub.selShot.name, 0, 0) }
                            ]
                        }
                    }
                    }

                    // ── OPTIONS ─────────────────────────────────────────────
                    Item {
                        Flickable {
                            id: optFlick
                            anchors.fill: parent
                            anchors.rightMargin: Theme.s4
                            clip: true
                            contentWidth: width
                            contentHeight: optCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: optCol
                                width: optFlick.width
                                spacing: Theme.s6

                                SetCard {
                                    Layout.fillWidth: true
                                    heading: qsTr("Saving")
                                    SetRow {
                                        title: qsTr("Save to")
                                        icon: "folder"
                                        SetField {
                                            width: 232
                                            text: hub.pref("folder").replace(hub.home, "~")
                                            onAccepted: hub.setPref("folder", text.replace(/^~/, hub.home))
                                        }
                                    }
                                    SetRow {
                                        title: qsTr("File name")
                                        sub: qsTr("Next: %1").arg(hub.nextName())
                                        icon: "type"
                                        SetField {
                                            width: 232
                                            text: hub.pref("template")
                                            onAccepted: hub.setPref("template", text)
                                        }
                                    }
                                    SetRow {
                                        title: qsTr("Format")
                                        icon: "img"
                                        AppSeg {
                                            options: [{ value: "png", label: "PNG" }, { value: "jpg", label: "JPG" }]
                                            value: hub.pref("format")
                                            onSelected: function (v) { hub.setPref("format", v); }
                                        }
                                    }
                                    SetRow {
                                        title: qsTr("Quick-share folder")
                                        sub: qsTr("Share copies a shot here")
                                        icon: "share"
                                        SetField {
                                            width: 232
                                            text: hub.pref("share").replace(hub.home, "~")
                                            onAccepted: hub.setPref("share", text.replace(/^~/, hub.home))
                                        }
                                    }
                                }
                                SetCard {
                                    Layout.fillWidth: true
                                    heading: qsTr("When you capture")
                                    SetRow {
                                        title: qsTr("Copy to the clipboard")
                                        icon: "clip"
                                        SetSwitch { checked: hub.pref("copy"); onToggled: function (v) { hub.setPref("copy", v); } }
                                    }
                                    SetRow {
                                        title: qsTr("Open the editor afterwards")
                                        icon: "pen"
                                        SetSwitch { checked: hub.pref("edit"); onToggled: function (v) { hub.setPref("edit", v); } }
                                    }
                                    SetRow {
                                        title: qsTr("Include the pointer")
                                        icon: "mouse"
                                        SetSwitch { checked: hub.pref("cursor"); onToggled: function (v) { hub.setPref("cursor", v); } }
                                    }
                                    SetRow {
                                        title: qsTr("Shutter sound")
                                        sub: qsTr("Off unless you want it")
                                        icon: "sound"
                                        SetSwitch { checked: hub.pref("sound"); onToggled: function (v) { hub.setPref("sound", v); } }
                                    }
                                }
                            }
                        }
                        ScrollRail {
                            flick: optFlick
                            visible: optFlick.contentHeight > optFlick.height + 1
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                        }
                    }
                }
            }

            OcrSheet { id: ocrSheet; onCopied: hub.status = qsTr("Copied the text"); onClosed: keyHost.forceActiveFocus() }
            AppSheet {
                shown: hub.askTrash !== ""
                title: qsTr("Move to the Trash?")
                body: qsTr("“%1” will go to the Trash. You can put it back from there.").arg(hub.askTrash.replace(/^.*\//, ""))
                primaryText: qsTr("Move to Trash")
                primaryDanger: true
                onPrimary: { var p = hub.askTrash; hub.askTrash = ""; hub.trashShot(p); }
                onCancelled: hub.askTrash = ""
            }
        }
    }
}
