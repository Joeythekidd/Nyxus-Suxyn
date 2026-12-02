// Nyxus Suxyn — GRACEFUL SESSION END (audit G1, 2026-12-02).
//
// Before: Log out / Restart / Shut down ran `systemctl poweroff` (or Hyprland's exit) the instant the
// second press landed. Every open app was killed by SIGTERM with no chance to show its own "Save
// changes?" — the power menu even said so ("Unsaved work will be lost").
//
// Now (Windows' "these apps are preventing shutdown", macOS' "each app asks to save"):
//   1. Bus.sessionEnding() — every Nyxus app with a debounced write flushes NOW (Notes, Settings,
//      Calculator, Reader, sticky notes).
//   2. Every app window (Hyprland clients; the shell's own `org.quickshell` windows excepted — step 1
//      saved them) is asked to close ONCE: `closewindow address:…`, the same as its own ✕.
//   3. A card at the top of the screen lists what is still open while they close. A window that
//      appears now (an app's "Save changes?") is listed, never closed by us.
//   4. All gone -> the action runs. Still open after `session_close_wait` seconds (Settings key,
//      default 8) -> "N apps are still open — Waiting for X, it may have unsaved work", with
//      Cancel and "<Action> anyway" (a danger button: arms, then runs on the second press).
//      Clicking an app's row brings its window forward so you can answer it.
//   5. Nothing ever auto-forces. The card takes the keyboard only on demand, so an app's save dialog
//      can still be typed into.
// Esc = Cancel. F = "… anyway" (twice: the danger rule). Return/Space = the focused button.
//
// The card does not cover the desktop: the dialogs it is waiting for must stay visible and usable.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: se

    // idle | closing | blocked | going | stuck
    property string phase: "idle"
    property var req: null
    property var sent: ({})             // address -> true: windows already asked to close (never twice)
    property var apps: []               // [{ key, name, icon, cls, pid, windows: [{address, title}] }]
    property int firstCount: 0          // windows open when the end began
    property real startedAt: 0
    property real nowMs: 0
    property bool firstPoll: true
    readonly property int graceSecs: Math.max(2, Math.min(120, Number(SettingsStore.value("session_close_wait", 8)) || 8))
    readonly property int openWindows: {
        var n = 0;
        for (var i = 0; i < se.apps.length; i++) n += se.apps[i].windows.length;
        return n;
    }
    readonly property real waitFrac: se.phase === "closing"
        ? Math.max(0, Math.min(1, (se.nowMs - se.startedAt) / (se.graceSecs * 1000))) : 1
    readonly property string verb: se.req ? se.req.label : ""

    visible: se.phase !== "idle" || lingerT.running
    Timer { id: lingerT; interval: Theme.durSink + 80 }
    onPhaseChanged: if (se.phase === "idle") lingerT.restart()

    anchors { top: true; left: true; right: true }
    margins.top: Theme.s8
    implicitHeight: card.height + Theme.s8
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: se.phase === "idle" ? WlrKeyboardFocus.None : WlrKeyboardFocus.OnDemand
    WlrLayershell.namespace: "nyxus-session-end"
    mask: Region { item: card }

    // ── the flow ─────────────────────────────────────────────────────────
    Connections {
        target: Bus
        function onSessionEndReqChanged() { if (Bus.sessionEndReq) se.begin(Bus.sessionEndReq); }
    }

    function begin(r) {
        if (se.phase === "going") return;               // already on its way out
        se.req = r;
        se.sent = ({});
        se.apps = [];
        se.firstCount = 0;
        se.firstPoll = true;
        se.startedAt = Date.now();
        se.nowMs = se.startedAt;
        se.phase = "closing";
        console.info("[SessionEnd] " + r.id + ": flushing Nyxus apps, asking windows to close");
        Bus.sessionEnding();
        flushT.restart();
        se.poll();
        tick.start();
    }
    function cancel() {
        if (se.phase === "idle" || se.phase === "going") return;
        console.info("[SessionEnd] cancelled by the user; " + se.openWindows + " window(s) left open");
        tick.stop();
        se.phase = "idle";
        se.req = null;
        Bus.sessionEndReq = null;
    }
    function dismiss() {
        tick.stop();
        stuckT.stop();
        se.phase = "idle";
        se.req = null;
        Bus.sessionEndReq = null;
    }
    function go() {
        if (!se.req || se.phase === "going") return;
        tick.stop();
        se.phase = "going";
        console.info("[SessionEnd] " + se.req.id + ": running " + JSON.stringify(se.req.argv)
                     + (se.openWindows > 0 ? " (forced, " + se.openWindows + " window(s) still open)" : ""));
        Quickshell.execDetached(se.req.argv);
        stuckT.restart();
    }
    function focusApp(app) {
        if (!app || app.windows.length === 0) return;
        var w = app.windows[app.windows.length - 1];        // the newest window: a "Save changes?" sheet
        Quickshell.execDetached(HyprCompat.dispatchArgv("focuswindow address:" + w.address));
    }

    // the shell's own saves have a moment to land before anything ends
    Timer { id: flushT; interval: 700 }
    Timer {
        id: tick
        interval: 400
        repeat: true
        onTriggered: {
            se.nowMs = Date.now();
            if (!clientsProc.running) se.poll();
        }
    }
    // the action was sent but the session is still here (an inhibitor, polkit said no): say so
    Timer {
        id: stuckT
        interval: 15000
        onTriggered: if (se.phase === "going") se.phase = "stuck"
    }

    function poll() {
        clientsProc.running = false;
        clientsProc.running = true;
    }
    Process {
        id: clientsProc
        command: ["hyprctl", "-j", "clients"]
        stdout: StdioCollector { onStreamFinished: se.digest(String(this.text)) }
    }

    function nameFor(cls, title) {
        var de = cls ? DesktopEntries.heuristicLookup(cls) : null;
        if (de && de.name) return { name: String(de.name), icon: String(de.icon || "") };
        var base = String(cls || title || qsTr("App"));
        base = base.split(".").pop();
        return { name: base.charAt(0).toUpperCase() + base.slice(1), icon: "" };
    }

    function digest(raw) {
        if (se.phase !== "closing" && se.phase !== "blocked") return;
        var list = [];
        try { list = JSON.parse(raw); } catch (e) { list = []; }
        if (!Array.isArray(list)) list = [];
        var byKey = {}, order = [], toClose = [];
        for (var i = 0; i < list.length; i++) {
            var c = list[i] || {};
            var cls = String(c["class"] || c.initialClass || "");
            var addr = String(c.address || "");
            if (addr === "" || cls === "org.quickshell" || c.mapped === false) continue;
            if (se.firstPoll && !se.sent[addr]) toClose.push(addr);
            var key = cls + "|" + String(c.pid);
            if (!byKey[key]) {
                var nm = se.nameFor(cls, c.title);
                byKey[key] = { key: key, name: nm.name, icon: nm.icon, cls: cls, pid: c.pid, windows: [] };
                order.push(key);
            }
            byKey[key].windows.push({ address: addr, title: String(c.title || "") });
        }
        var out = [];
        for (var k = 0; k < order.length; k++) out.push(byKey[order[k]]);
        se.apps = out;
        if (se.firstPoll) {
            se.firstPoll = false;
            se.firstCount = se.openWindows;
            if (toClose.length > 0) {
                var parts = [];
                var s = se.sent;
                for (var j = 0; j < toClose.length; j++) {
                    parts.push("dispatch closewindow address:" + toClose[j]);
                    s[toClose[j]] = true;
                }
                se.sent = s;
                console.info("[SessionEnd] asked " + toClose.length + " window(s) to close");
                Quickshell.execDetached(HyprCompat.batchCommand(parts.join(" ; ")));
            }
        }
        if (out.length === 0) {
            if (flushT.running) return;     // the next tick proceeds once the shell's own saves are down
            se.go();
            return;
        }
        if (se.phase === "closing" && Date.now() - se.startedAt >= se.graceSecs * 1000) {
            se.phase = "blocked";
            console.info("[SessionEnd] still open after " + se.graceSecs + " s: "
                         + out.map(function (a) { return a.name; }).join(", "));
        }
    }

    // ── the card ─────────────────────────────────────────────────────────
    property real _p: (se.phase !== "idle") ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: se.phase !== "idle" ? Theme.curveRise : Theme.curveSink } }

    readonly property string titleText: {
        if (se.phase === "blocked")
            return se.apps.length === 1 ? qsTr("1 app is still open") : qsTr("%1 apps are still open").arg(se.apps.length);
        if (se.phase === "going") return se.req && se.req.id === "logout" ? qsTr("Logging out…")
                                      : se.req && (se.req.id === "restart" || se.req.id === "firmware") ? qsTr("Restarting…")
                                      : qsTr("Shutting down…");
        if (se.phase === "stuck") return qsTr("%1 did not start").arg(se.verb);
        return qsTr("Closing apps before you %1").arg(se.verb.toLowerCase());
    }
    readonly property string subText: {
        if (se.phase === "blocked")
            return qsTr("They may have unsaved work. Click one to switch to it, or %1 anyway — anything unsaved in them is lost.").arg(se.verb.toLowerCase());
        if (se.phase === "going") return qsTr("All apps are closed.");
        if (se.phase === "stuck") return qsTr("The system did not act on the request. Something may be holding it (an update, a copy), or permission was refused.");
        return se.openWindows === 0 ? qsTr("Saving Nyxus apps…")
             : se.openWindows === 1 ? qsTr("Asking 1 open window to close. If it asks to save, answer it.")
             : qsTr("Asking %1 open windows to close. If an app asks to save, answer it.").arg(se.openWindows);
    }

    FocusScope {
        id: card
        anchors.horizontalCenter: parent.horizontalCenter
        y: (1 - se._p) * -Theme.openRisePx
        opacity: se._p
        width: 500
        height: col.implicitHeight + 2 * Theme.s6
        focus: true
        Accessible.role: Accessible.Dialog
        Accessible.name: se.titleText
        Accessible.description: se.subText

        Keys.onEscapePressed: function (ev) { se.cancel(); ev.accepted = true; }
        Keys.onPressed: function (ev) {
            if (ev.key === Qt.Key_F && !ev.isAutoRepeat && (se.phase === "closing" || se.phase === "blocked")) {
                forceBtn.forceActiveFocus();
                forceBtn.press();
                ev.accepted = true;
            }
        }

        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            floorOn: true
            floorAlpha: Theme.floorAlpha
            seam: true
        }
        MouseArea { anchors.fill: parent; onPressed: card.forceActiveFocus() }

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s6 }
            spacing: Theme.s4

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5
                SetGlyph {
                    Layout.alignment: Qt.AlignTop
                    name: se.req && se.req.id === "logout" ? "logout" : (se.req && se.req.id !== "shutdown" ? "restart" : "power")
                    size: Theme.iconRow
                    color: se.phase === "blocked" || se.phase === "stuck" ? Theme.warn : Theme.textBase
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    Text {
                        renderType: Theme.textCrisp
                        text: (se.verb || qsTr("Power")).toUpperCase()
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Font.Medium
                        font.letterSpacing: Theme.trackMicro * 2
                        color: Theme.copper
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: se.titleText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tHead
                        font.weight: Font.DemiBold
                        color: Theme.text
                        wrapMode: Text.WordWrap
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: se.subText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        color: Theme.textMuted
                        wrapMode: Text.WordWrap
                    }
                }
            }

            // the wait, as a thin copper line that fills toward the "still open" question
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 2
                visible: se.phase === "closing"
                radius: 1
                color: Theme.soften(Theme.lookSeam, 0.35)
                Rectangle {
                    width: parent.width * se.waitFrac
                    height: parent.height
                    radius: 1
                    color: Theme.copper
                    Behavior on width { NumberAnimation { duration: 380 } }
                }
            }

            // the apps still open
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                visible: se.apps.length > 0 && (se.phase === "closing" || se.phase === "blocked")
                Repeater {
                    model: se.apps.slice(0, 6)
                    delegate: Item {
                        id: row
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 44
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("Switch to %1").arg(row.modelData.name)
                        Keys.onReturnPressed: se.focusApp(row.modelData)
                        Keys.onSpacePressed: se.focusApp(row.modelData)
                        readonly property bool askSave: row.modelData.windows.length > 1
                        SmoothRect {
                            anchors.fill: parent
                            radius: Theme.r2
                            color: rowHov.hovered || row.activeFocus ? Theme.soften(Theme.stateLayer[0], 0.10) : "transparent"
                            border.width: row.activeFocus ? Theme.focusW : 1
                            border.color: row.activeFocus ? Theme.copper : Theme.soften(Theme.lookSeam, rowHov.hovered ? 0.6 : 0.25)
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s4
                            anchors.rightMargin: Theme.s4
                            spacing: Theme.s4
                            Item {
                                Layout.preferredWidth: 24
                                Layout.preferredHeight: 24
                                Image {
                                    id: appIcon
                                    anchors.fill: parent
                                    source: row.modelData.icon !== "" ? Quickshell.iconPath(row.modelData.icon, true) : ""
                                    sourceSize: Qt.size(48, 48)
                                    visible: status === Image.Ready
                                    asynchronous: true
                                }
                                SetGlyph {
                                    anchors.centerIn: parent
                                    visible: appIcon.status !== Image.Ready
                                    name: "app"
                                    size: Theme.iconMenu
                                    color: Theme.textMuted
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: row.modelData.name
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    font.weight: Font.Medium
                                    color: Theme.text
                                    elide: Text.ElideRight
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: se.phase === "blocked"
                                          ? (row.askSave ? qsTr("Waiting for %1 — it is asking you something").arg(row.modelData.name)
                                                         : qsTr("Waiting for %1 — it may have unsaved work").arg(row.modelData.name))
                                          : (row.modelData.windows[row.modelData.windows.length - 1].title || qsTr("Closing…"))
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tLabel
                                    color: se.phase === "blocked" ? Theme.warn : Theme.textDim
                                    elide: Text.ElideRight
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                visible: row.modelData.windows.length > 1
                                text: qsTr("%1 windows").arg(row.modelData.windows.length)
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                color: Theme.textDim
                            }
                            SetGlyph { name: "right"; size: Theme.iconMenu; color: Theme.textDim; visible: rowHov.hovered || row.activeFocus }
                        }
                        HoverHandler { id: rowHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: se.focusApp(row.modelData) }
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: se.apps.length > 6
                    text: qsTr("and %1 more").arg(se.apps.length - 6)
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                    color: Theme.textDim
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                spacing: Theme.s4
                visible: se.phase !== "going"
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: se.phase === "stuck" ? "" : qsTr("ESC CANCEL · F %1 ANYWAY").arg(se.verb.toUpperCase())
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.letterSpacing: Theme.trackMicro
                    color: Theme.textDim
                    elide: Text.ElideRight
                }
                SetButton {
                    id: cancelBtn
                    text: se.phase === "stuck" ? qsTr("Close") : qsTr("Cancel")
                    visible: se.phase !== "going"
                    onClicked: se.phase === "stuck" ? se.dismiss() : se.cancel()
                }
                SetButton {
                    id: forceBtn
                    visible: se.phase === "closing" || se.phase === "blocked"
                    text: qsTr("%1 anyway").arg(se.verb)
                    confirmText: qsTr("Press again to %1").arg(se.verb.toLowerCase())
                    danger: true
                    onClicked: se.go()
                }
            }
        }
    }

    IpcHandler {
        target: "session"
        // `qs ipc call session state` -> "closing 2/3 apps=Firefox,Text Editor"
        function state(): string { return se.stateLine(); }
        function cancel(): string { se.cancel(); return se.phase; }
        // escape hatch (also after "going" when the system did not act): hide the card, forget the request
        function dismiss(): string { se.dismiss(); return se.phase; }
    }
    function stateLine() {
        return se.phase + " " + se.openWindows + "/" + se.firstCount + " apps="
             + se.apps.map(function (a) { return a.name; }).join(",");
    }
}
