pragma ComponentBehavior: Bound
// Nyxus Suxyn — ARCHIVE. GTK layout (crate slats on a bench), widget
// glass. bsdtar, same extract-to-named-folder rule. Magma pip on
// ARCHIVE only — Extract is not halt. Tape/Media untouched.
import Quickshell
import Quickshell.Io
import "NyxOpen.js" as NyxOpen
import QtQuick
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Archive")
    iconName: "nyxus-archive"
    subtitleText: win.archName.length ? win.archName : qsTr("No archive on the bench")
    open: Bus.archiveOpen
    onDismissed: Bus.archiveOpen = false
    implicitWidth: 880
    implicitHeight: 620
    minimumSize: Qt.size(640, 420)

    property string archPath: ""
    property string archName: ""
    property string cwd: ""
    property string filter: ""
    property string sort: "name"
    property var entries: []
    property int packed: 0
    property int total: 0
    property string status: qsTr("Open an archive to see what is inside it.")
    property string busy: ""
    property string pw: ""                  // password for this archive, in memory only
    property bool locked: false
    property var picked: []                 // members chosen in the list ([] = everything)
    property int cur: -1                    // keyboard row
    property string sheetMode: ""           // "" | "pw" | "clash"
    property var pend: ({})                 // the unpack waiting for an answer
    property var clash: ({})
    readonly property bool keysActive: keyHost.activeFocus
    property alias filterBox: filt
    property alias rowsRep: rows
    property alias theSheet: sheet

    readonly property color ice: Theme.tokenAccentPrimary
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property color magma: Theme.paintLayers.magma[5]
    readonly property string crumb: win.cwd.length ? ("/" + win.cwd) : "/"

    function io() { return (Quickshell.env("HOME") || "") + "/.config/quickshell/archive-io.py"; }
    function takeKeys() { keyHost.forceActiveFocus(); }
    function load(p, dir) {
        if (!p || !p.length) return;
        win.pendingOpen = p;
        listProc.command = ["python3", win.io(), "list", p, dir || "", win.filter, win.sort];
        listProc.running = false;
        listProc.running = true;
    }
    function isPicked(member) { return win.picked.indexOf(member) >= 0; }
    // ── Redesign build phase, INTERACTION_GAPS §3: Ctrl-click toggles one, Shift-click and
    // Shift+arrows take the range from where you started (`anchor`), a drag on the empty part of
    // the list draws a band, Ctrl+C copies the chosen names, right-click opens a menu, an archive
    // dropped on the window opens. ──
    property int anchor: -1
    function pickRange(i) {
        if (i < 0 || i >= win.entries.length) return;
        var a = win.anchor >= 0 && win.anchor < win.entries.length ? win.anchor : (win.cur >= 0 ? win.cur : i);
        var lo = Math.min(a, i), hi = Math.max(a, i), out = [];
        for (var k = lo; k <= hi; k++) out.push(win.entries[k].member);
        win.anchor = a;
        win.cur = i;
        win.picked = out;
        win.ensureVisible(i);
    }
    function clickRow(i, mods) {
        if (mods & Qt.ShiftModifier) win.pickRange(i);
        else if (mods & Qt.ControlModifier) { win.pickRow(i, true); win.anchor = i; }
        else win.pickRow(i, false);
    }
    function bandSelect(y1, y2, base) {
        var out = base.slice(), first = -1;
        for (var i = 0; i < win.entries.length; i++) {
            var it = rows.itemAt(i);
            if (!it) continue;
            var top = it.mapToItem(fl.contentItem, 0, 0).y;
            if (y2 < top || y1 > top + it.height) continue;
            if (out.indexOf(win.entries[i].member) < 0) out.push(win.entries[i].member);
            if (first < 0) first = i;
            win.cur = i;
        }
        win.picked = out;
        if (first >= 0) win.anchor = first;
    }
    function chosenNames() {
        var out = [];
        for (var i = 0; i < win.entries.length; i++)
            if (win.isPicked(win.entries[i].member)) out.push(win.entries[i].member);
        return out;
    }
    function copyChosen() {
        var n = win.chosenNames();
        if (!n.length) return;
        Quickshell.execDetached(["wl-copy", "--", n.join("\n")]);
        win.status = n.length === 1 ? qsTr("Copied the name of 1 item") : qsTr("Copied the names of %1 items").arg(n.length);
    }
    // the rows of the right-click menu; only what can act right now is listed
    function rowMenu(i) {
        var rowsOut = [];
        if (i >= 0 && i < win.entries.length && !win.isPicked(win.entries[i].member)) win.pickRow(i, false);
        var n = win.picked.length;
        var ent = (i >= 0 && i < win.entries.length) ? win.entries[i] : null;
        if (ent && ent.dir && n <= 1)
            rowsOut.push({ label: qsTr("Open"), icon: "folder", action: function () { win.openEntry(ent); } });
        if (win.hasArch && win.idle) {
            if (n > 0)
                rowsOut.push({ label: n === 1 ? qsTr("Extract this") : qsTr("Extract these %1").arg(n), icon: "dl",
                               action: function () { win.startUnpack("fresh", "", "ask"); } });
            rowsOut.push({ label: qsTr("Extract everything"), icon: "box",
                           action: function () { win.picked = []; win.startUnpack("fresh", "", "ask"); } });
            rowsOut.push({ label: qsTr("Extract to a folder…"), icon: "home", action: function () { win.pickDest(); } });
        }
        if (n > 0) {
            rowsOut.push({ separator: true });
            rowsOut.push({ label: n === 1 ? qsTr("Copy name") : qsTr("Copy %1 names").arg(n), icon: "clip", hint: "Ctrl+C",
                           action: function () { win.copyChosen(); } });
        }
        if (win.archPath.length) {
            if (n === 0) rowsOut.push({ separator: true });
            rowsOut.push({ label: qsTr("Copy the archive's path"), icon: "code",
                           action: function () { Quickshell.execDetached(["wl-copy", "--", win.archPath]); } });
            if (win.entries.length > 0 && n < win.entries.length)
                rowsOut.push({ label: qsTr("Select all"), icon: "check", hint: "Ctrl+A", action: function () { win.pickAll(); } });
        }
        return rowsOut;
    }
    function openRowMenu(i) {
        var r = win.rowMenu(i);
        if (r.length > 0) Menu.openAtPointer(r, null, win.archPath.length ? win.archPath.substring(win.archPath.lastIndexOf("/") + 1) : qsTr("Archive"), 0, 0);
    }
    function pickRow(i, add) {
        if (i < 0 || i >= win.entries.length) return;
        win.cur = i;
        if (!add) win.anchor = i;
        var m = win.entries[i].member;
        if (add) {
            var a = win.picked.slice();
            var at = a.indexOf(m);
            if (at >= 0) a.splice(at, 1); else a.push(m);
            win.picked = a;
        } else
            win.picked = [m];
        win.ensureVisible(i);
    }
    function pickAll() {
        var a = [];
        for (var i = 0; i < win.entries.length; i++) a.push(win.entries[i].member);
        win.picked = a;
        if (win.cur < 0 && a.length) win.cur = 0;
    }
    function ensureVisible(i) {
        var it = rows.itemAt(i);
        if (!it) return;
        var y = it.mapToItem(fl.contentItem, 0, 0).y;
        if (y < fl.contentY) fl.contentY = y;
        else if (y + it.height > fl.contentY + fl.height) fl.contentY = y + it.height - fl.height;
    }
    function moveRow(d, extend) {
        if (!win.entries.length) return;
        var n = Math.max(0, Math.min(win.entries.length - 1, (win.cur < 0 ? (d > 0 ? 0 : win.entries.length - 1) : win.cur + d)));
        if (extend) win.pickRange(n);
        else win.pickRow(n, false);
    }
    function sayAnswer(j, fallback) {
        win.status = (j && j.error) ? j.error : fallback;
    }
    function startUnpack(kind, dest, policy) {
        if (!win.archPath.length) return;
        win.pend = { "kind": kind, "dest": dest || "", "policy": policy || "ask" };
        win.busy = qsTr("Extracting…");
        var cmd = ["python3", win.io(), "extract", win.archPath, kind, dest || "", policy || "ask"];
        exProc.command = cmd.concat(win.picked.filter(function (m) { return m.length > 0; }));
        exProc.running = false;
        exProc.running = true;
    }
    function pickDest() {
        destProc.running = false;
        destProc.running = true;
    }
    function openEntryAt(i) {
        if (i >= 0 && i < win.entries.length) win.openEntry(win.entries[i]);
    }
    function askPassword(wrong) {
        win.sheetMode = "pw";
        win.status = wrong ? qsTr("That password did not work.") : qsTr("This archive is locked with a password.");
    }
    function answerPassword() {
        win.pw = sheet.value;
        win.sheetMode = "";
        if (win.pend && win.pend.kind) win.startUnpack(win.pend.kind, win.pend.dest, win.pend.policy);
        else win.load(win.pendingOpen, win.cwd);
    }
    property string pendingOpen: ""
    // One place for every key. Returns true when the key was used.
    function onKey(key, mods) {
        var ctrl = (mods & Qt.ControlModifier) !== 0;
        var shift = (mods & Qt.ShiftModifier) !== 0;
        if (mods & Qt.AltModifier) {
            if (key === Qt.Key_Left || key === Qt.Key_Up) { win.goUp(); return true; }
            return false;
        }
        if (filt.editing) {
            if (key === Qt.Key_Escape) { filt.text = ""; win.filter = ""; if (win.archPath.length) win.load(win.archPath, win.cwd); win.takeKeys(); return true; }
            if (key === Qt.Key_Down) { win.takeKeys(); win.moveRow(1); return true; }
            return false;
        }
        switch (key) {
        case Qt.Key_Down: win.moveRow(1, shift); return true;
        case Qt.Key_Up: win.moveRow(-1, shift); return true;
        case Qt.Key_PageDown: win.moveRow(8, shift); return true;
        case Qt.Key_PageUp: win.moveRow(-8, shift); return true;
        case Qt.Key_Home: if (shift) win.pickRange(0); else win.pickRow(0, false); return true;
        case Qt.Key_End: if (shift) win.pickRange(win.entries.length - 1); else win.pickRow(win.entries.length - 1, false); return true;
        case Qt.Key_C:
            if (ctrl && win.picked.length) { win.copyChosen(); return true; }
            return false;
        case Qt.Key_Menu:
            win.openRowMenu(win.cur); return true;
        case Qt.Key_Space:
            if (win.cur >= 0) { win.pickRow(win.cur, true); return true; }
            return false;
        case Qt.Key_Backspace:
            win.goUp(); return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (!win.hasArch || !win.idle) return false;
            if (win.cur >= 0 && win.cur < win.entries.length && win.entries[win.cur].dir && win.picked.length <= 1) {
                win.openEntryAt(win.cur);
            } else
                win.startUnpack("fresh", "", "ask");
            return true;
        case Qt.Key_A:
            if (ctrl) { win.pickAll(); return true; }
            return false;
        case Qt.Key_F:
            if (ctrl) { filt.focusField(); return true; }
            return false;
        case Qt.Key_O:
            if (ctrl) { win.pick(); return true; }
            return false;
        case Qt.Key_E:
            if (ctrl && win.hasArch && win.idle) { win.startUnpack("fresh", "", "ask"); return true; }
            return false;
        }
        return false;
    }
    function pick() {
        pickProc.running = false;
        pickProc.running = true;
    }
    function goUp() {
        if (!win.cwd.length) return;
        var i = win.cwd.lastIndexOf("/");
        win.cwd = i <= 0 ? "" : win.cwd.substring(0, i);
        win.picked = [];
        win.cur = -1;
        win.load(win.archPath, win.cwd);
    }
    function openEntry(ent) {
        if (!ent) return;
        if (ent.dir) {
            win.cwd = ent.member;
            win.picked = [];
            win.cur = -1;
            win.load(win.archPath, win.cwd);
        }
    }
    function extractHere() { win.startUnpack("fresh", "", "ask"); }
    function createArchive() {
        win.busy = qsTr("Compressing…");
        mkProc.running = false;
        mkProc.running = true;
    }
    function sizeText(n) {
        if (!n) return "—";
        if (n < 1024) return n + " B";
        if (n < 1024 * 1024) return Math.round(n / 1024) + " KiB";
        return (n / (1024 * 1024)).toFixed(1) + " MiB";
    }

    onOpenChanged: {
        if (open) Qt.callLater(win.takeKeys);
        if (open && win.archPath.length === 0)
            win.status = qsTr("Open an archive to see what is inside it.");
    }
    onVisibleChanged: if (visible) Qt.callLater(win.takeKeys)

    IpcHandler {
        target: "archive"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.archiveOpen = true; return "archive"; }
        function at(path: string): string {
            Bus.archiveOpen = true;
            Quickshell.execDetached(NyxOpen.note(path));   // Start ▸ RECENT: this app opened it
            win.cwd = "";
            win.pw = "";
            win.pendingOpen = path;
            win.sheetMode = "";
            win.pend = ({});
            win.picked = [];
            win.cur = -1;
            win.load(path, "");
            Qt.callLater(win.takeKeys);
            return path;
        }
        function dismiss(): string { Bus.archiveOpen = false; return "hidden"; }

        // ── scripting doors (redesign build phase): read the list and drive the same functions the
        // pointer and keys call, so the app can be checked without injecting input.
        function state(): string {
            return JSON.stringify({ open: Bus.archiveOpen, archive: win.archPath, cwd: win.cwd, entries: win.entries.length,
                                    cur: win.cur, anchor: win.anchor, picked: win.picked, status: win.status, busy: win.busy });
        }
        function click(i: int, mods: string): string {
            var m = 0;
            if (mods.indexOf("ctrl") >= 0) m |= Qt.ControlModifier;
            if (mods.indexOf("shift") >= 0) m |= Qt.ShiftModifier;
            win.clickRow(i, m); return "clicked";
        }
        function key(name: string, mods: string): string {
            var map = { "Down": Qt.Key_Down, "Up": Qt.Key_Up, "Home": Qt.Key_Home, "End": Qt.Key_End, "A": Qt.Key_A, "C": Qt.Key_C,
                        "Space": Qt.Key_Space, "Backspace": Qt.Key_Backspace };
            if (map[name] === undefined) return "unknown key";
            var m = 0;
            if (mods.indexOf("ctrl") >= 0) m |= Qt.ControlModifier;
            if (mods.indexOf("shift") >= 0) m |= Qt.ShiftModifier;
            return win.onKey(map[name], m) ? "handled" : "not handled";
        }
        function menu(i: int): string {
            var r = win.rowMenu(i), out = [];
            for (var k = 0; k < r.length; k++) out.push(r[k].separator ? "|" : String(r[k].label));
            return out.join(" / ");
        }
        function band(y1: real, y2: real): string { win.bandSelect(y1, y2, []); return "banded"; }
        // what a double-click on a FOLDER row does (a double-click on a file extracts; not offered here)
        function open(i: int): string {
            if (i < 0 || i >= win.entries.length || !win.entries[i].dir) return "not a folder";
            win.openEntryAt(i); return "opened";
        }
    }

    Process {
        id: listProc
        running: false
        command: ["python3", win.io(), "pick"]
        environment: ({ "NYXUS_ARCH_PW": win.pw })
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (!j.ok) {
                        if (j.password) { win.pend = ({}); win.askPassword(!!j.wrong); return; }
                        win.status = j.error || qsTr("This file is damaged, or it is not an archive Archive can open.");
                        return;
                    }
                    win.sheetMode = "";
                    win.locked = !!j.locked;
                    win.archPath = j.path;
                    win.archName = j.name;
                    win.packed = j.bytes || 0;
                    win.total = j.count || 0;
                    win.cwd = j.cwd || "";
                    win.entries = j.entries || [];
                    win.status = win.archName + "  ·  " + win.sizeText(win.packed)
                                 + "  ·  " + qsTr("%1 items").arg(win.total)
                                 + (win.locked ? "  ·  " + qsTr("locked with a password") : "");
                } catch (e) { win.status = qsTr("This archive could not be read."); }
            }
        }
    }
    Process {
        id: pickProc
        running: false
        command: ["python3", win.io(), "pick"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok) {
                        win.pw = "";
                        win.pend = ({});
                        win.picked = [];
                        win.cur = -1;
                        win.locked = !!j.locked;
                        win.archPath = j.path;
                        win.archName = j.name;
                        win.packed = j.bytes || 0;
                        win.total = j.count || 0;
                        win.cwd = "";
                        win.entries = j.entries || [];
                        win.status = win.archName + "  ·  " + win.sizeText(win.packed)
                                     + (win.locked ? "  ·  " + qsTr("locked with a password") : "");
                    } else if (j.password) {
                        win.pendingOpen = j.path || "";
                        win.pend = ({});
                        win.askPassword(!!j.wrong);
                    } else if (j.error)
                        win.status = j.error;
                } catch (e) { }
            }
        }
    }
    Process {
        id: mkProc
        running: false
        command: ["python3", win.io(), "compress"]
        stdout: StdioCollector {
            onStreamFinished: {
                win.busy = "";
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.cancelled) return;
                    if (j.ok) {
                        win.status = qsTr("Created %1").arg(j.path);
                        win.load(j.path, "");
                    } else
                        win.status = j.error || qsTr("The archive could not be made.");
                } catch (e) { win.status = qsTr("The archive could not be made."); }
            }
        }
    }
    Process {
        id: exProc
        running: false
        command: ["python3", win.io(), "pick"]
        environment: ({ "NYXUS_ARCH_PW": win.pw })
        stdout: StdioCollector {
            onStreamFinished: {
                win.busy = "";
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok) {
                        win.pend = ({});
                        var name = String(j.dest).split("/").pop();
                        var bits = [];
                        if (j.skipped) bits.push(qsTr("%1 skipped").arg(j.skipped));
                        if (j.renamed) bits.push(qsTr("%1 kept as a copy").arg(j.renamed));
                        if (j.replaced) bits.push(qsTr("%1 replaced").arg(j.replaced));
                        win.status = qsTr("Unpacked into “%1”").arg(name) + (bits.length ? "  ·  " + bits.join(", ") : "");
                    } else if (j.clash) {
                        win.clash = j;
                        win.sheetMode = "clash";
                    } else if (j.password) {
                        win.askPassword(!!j.wrong);
                    } else {
                        win.pend = ({});
                        win.status = j.error || qsTr("This archive could not be unpacked.");
                    }
                } catch (e) { win.status = qsTr("This archive could not be unpacked."); }
            }
        }
    }
    Process {
        id: destProc
        running: false
        command: ["python3", win.io(), "pickdest"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok && j.path) win.startUnpack("into", j.path, "ask");
                } catch (e) { }
            }
        }
    }

    readonly property bool hasArch: win.archPath.length > 0
    readonly property bool idle: win.busy.length === 0

    ColumnLayout {
        id: keyHost
        anchors.fill: parent
        spacing: Theme.s4
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers); }

        AppInst {
            Layout.fillWidth: true
            label: qsTr("Archive")
            status: win.busy.length ? win.busy : (win.hasArch ? qsTr("Ready") : qsTr("Empty"))
            level: win.busy.length ? 1 : (win.hasArch ? 0 : -1)
            live: win.hasArch ? win.sizeText(win.packed) : ""
            readouts: win.hasArch
                ? [{ label: qsTr("Items"), value: String(win.total) },
                   { label: win.picked.length ? qsTr("Chosen") : qsTr("Shown"), value: String(win.picked.length || win.entries.length) },
                   { label: qsTr("Packed"), value: win.sizeText(win.packed) }]
                : [{ label: qsTr("Items"), value: "—" }, { label: qsTr("Packed"), value: "—" }]
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            SetButton { icon: "up"; small: true; ghost: true; enabled: win.cwd.length > 0; onClicked: win.goUp() }
            Text {
                renderType: Theme.textCrisp
                Layout.preferredWidth: 140
                text: win.crumb
                color: FaceKit.text
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTCap
                elide: Text.ElideLeft
            }
            SetField {
                id: filt
                Layout.fillWidth: true
                placeholder: qsTr("Filter this archive")
                onEdited: function (t) {
                    win.filter = t;
                    win.picked = [];
                    win.cur = -1;
                    if (win.archPath.length) win.load(win.archPath, win.cwd);
                }
                onAccepted: win.takeKeys()
            }
            SetButton { text: qsTr("Open"); icon: "folder"; small: true; onClicked: win.pick() }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            SetEmpty {
                visible: !win.hasArch
                anchors.fill: parent
                anchors.topMargin: Theme.s4
                anchors.bottomMargin: Theme.s4
                icon: "box"
                title: qsTr("No archive on the bench")
                text: win.status
                SetButton { text: qsTr("Open"); primary: true; icon: "folder"; onClicked: win.pick() }
            }
            // an archive dropped on the window opens here (from Files, the desktop, a browser download)
            DropArea {
                anchors.fill: parent
                keys: ["text/uri-list"]
                onDropped: function (drop) {
                    var u = drop.urls && drop.urls.length ? String(drop.urls[0]) : "";
                    if (u.indexOf("file://") !== 0) return;
                    var pth = decodeURIComponent(u.substring(7));
                    Quickshell.execDetached(NyxOpen.note(pth));
                    win.cwd = ""; win.pw = ""; win.pendingOpen = pth; win.sheetMode = ""; win.pend = ({});
                    win.picked = []; win.cur = -1; win.anchor = -1;
                    win.load(pth, "");
                    Qt.callLater(win.takeKeys);
                    drop.accept(Qt.CopyAction);
                }
            }
            Flickable {
                id: fl
                visible: win.hasArch
                anchors.fill: parent
                anchors.rightMargin: Theme.s4
                clip: true
                contentWidth: width
                contentHeight: plate.height
                boundsBehavior: Flickable.StopAtBounds
                // the list scrolls by the wheel and its rail; a mouse drag is for the band below
                interactive: false
                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: function (ev) {
                        var dy = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 120 * 66;
                        fl.contentY = Math.max(0, Math.min(Math.max(0, fl.contentHeight - fl.height), fl.contentY - dy));
                    }
                }
                // Empty space under the rows: a click clears the choice, a drag draws a band that
                // chooses what it touches (Ctrl / Shift add to the choice), right-click is the menu.
                MouseArea {
                    id: listBg
                    width: fl.width
                    height: Math.max(fl.height, fl.contentHeight)
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    property real ay: 0
                    property real by: 0
                    property real ax: 0
                    property real bx: 0
                    property bool banding: false
                    property var base: []
                    onPressed: function (mouse) {
                        win.takeKeys();
                        var held = (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) !== 0;
                        if (mouse.button === Qt.RightButton) { win.openRowMenu(-1); return; }
                        if (!held) win.picked = [];
                        listBg.base = held ? win.picked.slice() : [];
                        listBg.ax = listBg.bx = mouse.x; listBg.ay = listBg.by = mouse.y;
                        listBg.banding = false;
                    }
                    onPositionChanged: function (mouse) {
                        if (!(mouse.buttons & Qt.LeftButton)) return;
                        listBg.bx = Math.max(0, Math.min(fl.width, mouse.x));
                        listBg.by = Math.max(0, Math.min(listBg.height, mouse.y));
                        if (!listBg.banding && (Math.abs(listBg.bx - listBg.ax) > 4 || Math.abs(listBg.by - listBg.ay) > 4))
                            listBg.banding = true;
                        if (listBg.banding)
                            win.bandSelect(Math.min(listBg.ay, listBg.by), Math.max(listBg.ay, listBg.by), listBg.base);
                    }
                    onReleased: listBg.banding = false
                    onCanceled: listBg.banding = false
                }
                Rectangle {
                    z: 20
                    visible: listBg.banding
                    x: Math.min(listBg.ax, listBg.bx); y: Math.min(listBg.ay, listBg.by)
                    width: Math.abs(listBg.bx - listBg.ax); height: Math.abs(listBg.by - listBg.ay)
                    radius: Theme.r1
                    color: Theme.soften(Theme.accent, 0.14)
                    border.width: 1; border.color: Theme.soften(Theme.accent, 0.7)
                }
                AppPlate {
                    id: plate
                    width: parent.width
                    Repeater {
                        id: rows
                        model: win.entries
                        delegate: AppRow {
                            required property var modelData
                            required property int index
                            icon: modelData.dir ? "folder" : "note"
                            title: modelData.name
                            value: modelData.dir ? "" : win.sizeText(modelData.size)
                            last: index === win.entries.length - 1
                            elideMiddle: true
                            selected: win.isPicked(modelData.member)
                            onTappedWith: function (mods) { win.clickRow(index, mods); win.takeKeys(); }
                            // a folder opens; a file is extracted (it did nothing)
                            onDoubleTapped: {
                                if (modelData.dir) win.openEntry(modelData);
                                else if (win.hasArch && win.idle) { win.pickRow(index, false); win.startUnpack("fresh", "", "ask"); }
                            }
                            onContextRequested: { win.takeKeys(); win.openRowMenu(index); }
                        }
                    }
                }
            }
            ScrollRail {
                flick: fl
                visible: win.hasArch
                anchors.right: parent.right
                anchors.top: parent.top; anchors.bottom: parent.bottom
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            SetButton { text: win.picked.length ? qsTr("Extract chosen") : qsTr("Extract here"); primary: true; icon: "up"
                enabled: win.hasArch && win.idle; onClicked: win.extractHere() }
            SetButton { text: win.busy.length ? win.busy : qsTr("Extract to…"); ghost: true
                enabled: win.hasArch && win.idle; onClicked: win.pickDest() }
            SetButton { text: qsTr("Create archive…"); ghost: true; icon: "plus"
                enabled: win.idle; onClicked: win.createArchive() }
            Item { Layout.fillWidth: true }
        }

        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: win.status
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.instTCap
            elide: Text.ElideMiddle
        }
    }

    AppSheet {
        id: sheet
        shown: win.sheetMode.length > 0
        password: win.sheetMode === "pw"
        title: win.sheetMode === "pw" ? qsTr("This archive needs a password")
                                       : qsTr("Some files are already there")
        body: win.sheetMode === "pw"
              ? (win.pw.length ? qsTr("That password did not work. Try again.")
                               : qsTr("Type the password to open “%1”.").arg(win.archName))
              : ((win.clash.count || 0) === 1
                    ? qsTr("A file named “%1” is already in “%2”. What should happen to it?")
                          .arg((win.clash.names || [""])[0]).arg(String(win.clash.dest || "").split("/").pop())
                    : qsTr("%1 files in “%2” already have the same name, for example “%3”. What should happen to them?")
                          .arg(win.clash.count || 0).arg(String(win.clash.dest || "").split("/").pop())
                          .arg((win.clash.names || [""])[0]))
        primaryText: win.sheetMode === "pw" ? qsTr("Unlock") : qsTr("Keep both")
        secondaryText: win.sheetMode === "clash" ? qsTr("Replace") : ""
        secondaryDanger: true
        tertiaryText: win.sheetMode === "clash" ? qsTr("Skip") : ""
        onPrimary: {
            if (win.sheetMode === "pw") win.answerPassword();
            else { win.sheetMode = ""; win.startUnpack("into", win.pend.dest, "both"); }
        }
        onSecondary: { win.sheetMode = ""; win.startUnpack("into", win.pend.dest, "replace"); }
        onTertiary: { win.sheetMode = ""; win.startUnpack("into", win.pend.dest, "skip"); }
        onCancelled: { if (win.sheetMode === "pw") win.pw = ""; win.sheetMode = ""; win.pend = ({}); win.status = qsTr("Nothing was unpacked."); }
        onClosed: win.takeKeys()
    }
}
