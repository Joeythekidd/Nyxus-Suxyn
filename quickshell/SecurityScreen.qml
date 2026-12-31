// Nyxus Suxyn — Ctrl+Alt+Delete: THE SECURITY SCREEN (power-1204, 2026-12-04).
//
// Windows' Ctrl+Alt+Delete screen, in the Nyxus glass: the desktop sinks away and one card offers
//   Lock · Switch user · Sign out · Change password · Task Manager
// with Cancel under it and the power button bottom-right (Sleep / Restart / Shut down). Everything that
// ends the session goes through the ONE session-end flow (Bus.requestSessionEnd -> SessionEnd.qml: the
// confirm card, then apps close so they can save). It replaces the old GTK nyxus-powermenu on this chord
// (that program is kept, untouched: nyxus-session-end falls back to it when the shell does not answer).
//
// Keyboard first: ↑/↓ (or Tab) move a copper focus ring, Enter/Space choose, ←/→ between Cancel and the
// power button, Esc closes the power list, then the password sheet, then the screen. Every row has a
// screen-reader name and description.
//
// Switch user: NOT available, and the row says why (no fake button): the login screen (greetd) runs one
// session at a time, so another account can only sign in after this one signs out.
// Change password: a sheet that runs passwd through its own PAM conversation (password-io.py: the answers
// go on stdin to a private pseudo-terminal, never argv or a log). Until main enables it
// (Settings key security_passwd_live = true) the row opens Settings ▸ Your account, the live, tested
// password page (pkexec chpasswd), so the row always does something real.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects

PanelWindow {
    id: sec

    visible: Bus.securityOpen || lingerT.running
    Timer { id: lingerT; interval: Theme.durSink + 80 }
    Connections {
        target: Bus
        function onSecurityOpenChanged() {
            if (Bus.securityOpen) sec.reset();
            else {
                sec.readRound++;
                shieldProc.running = false;
                lingerT.restart();
            }
        }
    }
    Component.onCompleted: if (Bus.securityOpen) sec.reset()
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: Bus.securityOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "nyxus-security"
    mask: Region { width: Bus.securityOpen ? sec.width : 0; height: Bus.securityOpen ? sec.height : 0 }

    // ── what is on the card ──────────────────────────────────────────────
    readonly property bool passwdLive: SettingsStore.value("security_passwd_live", false) === true
    readonly property var rows: [
        { id: "lock",     label: qsTr("Lock"),            icon: "lock",   hint: qsTr("Super+L"),
          desc: qsTr("Locks the screen. Your apps keep running.") },
        { id: "switch",   label: qsTr("Switch user"),     icon: "user",   disabled: true,
          desc: qsTr("Not available here: the login screen runs one session at a time. Sign out, then sign in as the other account.") },
        { id: "signout",  label: qsTr("Log out"),        icon: "logout", hint: qsTr("Super+Shift+M"),
          desc: qsTr("Asks your apps to close so they can save, then signs you out.") },
        { id: "password", label: qsTr("Change password"), icon: "key",
          desc: qsTr("The password you sign in and unlock with.") },
        { id: "taskmgr",  label: qsTr("Task Manager"),    icon: "utilities-system-monitor", hint: qsTr("Ctrl+Shift+Esc"),
          desc: qsTr("See what is running, and end an app that is stuck.") }
    ]
    readonly property var order: ["lock", "signout", "password", "taskmgr", "cancel", "power"].concat(sec.shieldShown ? ["shield"] : [])   // keyboard order (Switch user is not available)

    // T-0073: beside the list, how well this computer is protected right now: the score and the twelve layers, read by
    // `nyxus-shield` each time the screen opens (it only reads). Choosing it opens Settings ▸ Security, where every layer
    // says why and what to do. Without the tool, or without the room, the card is the list alone, as before.
    property var shield: ({})
    readonly property bool shieldShown: sec.view === "list" && Number(sec.shield.schema || 0) === 1 && (sec.shield.layers || []).length > 0
                                        && sec.width >= 1100 && Theme.typeScale < 1.5
    readonly property int listW: 460
    readonly property int shieldW: 380
    // T-0218: under the black glass the card's two halves stand in the Control Board's frames (BoardFrame.qml), side by side
    // on one band, on the glass that was always there. `edge`: from the slab's edge to a frame, and between the two.
    readonly property bool framed: Theme.mxBleed
    readonly property int edge: Theme.s5
    readonly property int listTop: sec.framed ? sec.edge + Theme.lhLabel + Theme.s3 : Theme.s6
    readonly property int listFoot: sec.framed ? sec.edge + Theme.s4 : Theme.s6
    readonly property color lineInk: Theme.soften(Theme.wineLine, Theme.boardLineA)
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
    readonly property var shieldCmd: ["env", sec.execPath, "nyxus-shield", "status", "--json"]
    readonly property var guardianCmd: ["env", sec.execPath, "nyxus-shieldd", "status", "--json"]
    property int readRound: 0
    property var guardian: ({})
    property bool guardianRead: false
    property bool guardianFailed: false
    readonly property bool guardianRunning: sec.guardianRead && ((sec.guardian.daemon || {}).running === true)
    readonly property var guardianAlerts: {
        if (!sec.guardianRead) return [];
        var a = sec.guardian.alerts;
        if (a && typeof a !== "string" && a.length !== undefined) return a;
        var o = sec.guardian.open_alerts;
        return (o && typeof o !== "string" && o.length !== undefined) ? o : [];
    }
    readonly property int guardianOpenCount: {
        if (!sec.guardianRead) return 0;
        var c = sec.guardian.counts || ({});
        return c.open !== undefined ? Number(c.open) : sec.guardianAlerts.length;
    }
    readonly property int guardianCriticalCount: {
        if (!sec.guardianRead) return 0;
        var c = sec.guardian.counts || ({});
        if (c.critical !== undefined) return Number(c.critical);
        var n = 0;
        for (var i = 0; i < sec.guardianAlerts.length; ++i)
            if (sec.guardianAlerts[i] && sec.guardianAlerts[i].severity === "critical") n++;
        return n;
    }
    readonly property string guardianHeadline: {
        if (!sec.guardianRead)
            return sec.guardianFailed ? qsTr("Guardian is not running") : "";
        var h = String(sec.guardian.headline || "").trim();
        if (!sec.guardianRunning) {
            if (sec.guardianOpenCount > 0)
                return h !== "" ? qsTr("Guardian not running · %1").arg(h)
                                : qsTr("Guardian not running · %1 open").arg(sec.guardianOpenCount);
            return qsTr("Guardian is not running");
        }
        if (h !== "") return qsTr("Guardian · %1").arg(h);
        return sec.guardianOpenCount === 0
            ? qsTr("Guardian · Nothing new")
            : qsTr("Guardian · %1 open").arg(sec.guardianOpenCount);
    }
    Process {
        id: shieldProc
        property int round: -1
        property string phase: "guardian"
        property bool gotOut: false
        property bool gotExit: false
        property int exitCode: -1
        property bool advanced: false
        command: sec.guardianCmd
        function startPhase(which, r) {
            shieldProc.running = false;
            shieldProc.round = r;
            shieldProc.phase = which;
            shieldProc.gotOut = false;
            shieldProc.gotExit = false;
            shieldProc.exitCode = -1;
            shieldProc.advanced = false;
            shieldProc.command = which === "guardian" ? sec.guardianCmd : sec.shieldCmd;
            shieldProc.running = true;
        }
        function finishPhase() {
            if (shieldProc.round !== sec.readRound || shieldProc.advanced) return;
            if (!shieldProc.gotExit) return;
            if (shieldProc.exitCode === 0 && !shieldProc.gotOut) return;
            shieldProc.advanced = true;
            if (shieldProc.phase === "guardian") {
                var gj = null;
                try { if (shieldProc.exitCode === 0) gj = JSON.parse(String(shieldOut.text || "")); } catch (e) { gj = null; }
                if (gj && typeof gj === "object" && Number(gj.schema || 0) === 1) {
                    sec.guardian = gj;
                    sec.guardianRead = true;
                    sec.guardianFailed = false;
                } else {
                    sec.guardian = ({});
                    sec.guardianRead = false;
                    sec.guardianFailed = true;
                }
                var nextRound = sec.readRound;
                Qt.callLater(function () {
                    if (sec.readRound === nextRound && Bus.securityOpen) shieldProc.startPhase("shield", nextRound);
                });
            } else {
                var sj = null;
                try { if (shieldProc.exitCode === 0) sj = JSON.parse(String(shieldOut.text || "")); } catch (e) { sj = null; }
                sec.shield = sj && typeof sj === "object" ? sj : ({});
            }
        }
        stdout: StdioCollector {
            id: shieldOut
            onStreamFinished: {
                if (shieldProc.round !== sec.readRound) return;
                shieldProc.gotOut = true;
                shieldProc.finishPhase();
            }
        }
        onExited: function (code) {
            if (shieldProc.round !== sec.readRound) return;
            shieldProc.gotExit = true;
            shieldProc.exitCode = code;
            shieldProc.finishPhase();
        }
    }
    readonly property var powerRows: [
        { id: "sleep",    label: qsTr("Sleep"),     icon: "sleep" },
        { id: "restart",  label: qsTr("Restart"),   icon: "restart" },
        { id: "shutdown", label: qsTr("Shut down"), icon: "power" }
    ]

    property string view: "list"            // list | password
    property string kbId: "lock"
    property bool powerOpen: false
    property int powerKb: 0
    function reset() {
        sec.view = "list";
        sec.kbId = "lock";
        sec.powerOpen = false;
        sec.powerKb = 0;
        sec.pwClear();
        sec.pwNote = "";
        sec.pwOk = false;
        sec.readRound++;
        sec.guardian = ({});
        sec.guardianRead = false;
        sec.guardianFailed = false;
        Qt.callLater(function () { keyItem.forceActiveFocus(); });
        if (!nameProc.running && sec.fullName === "") nameProc.running = true;
        shieldProc.startPhase("guardian", sec.readRound);
    }
    function close() { Bus.securityOpen = false; }

    function act(id) {
        if (id === "lock") { sec.close(); Quickshell.execDetached(["nyxus-lock-guard", "--now"]); }
        else if (id === "signout") { sec.close(); Bus.requestSessionEnd("logout"); }
        else if (id === "password") {
            if (sec.passwdLive) { sec.view = "password"; Qt.callLater(function () { pwCur.focusField(); }); }
            else { sec.close(); Bus.openSettings("account"); }
        }
        else if (id === "taskmgr") { sec.close(); Bus.openSysmon(); }
        else if (id === "cancel") sec.close();
        else if (id === "shield") { sec.close(); Bus.openSettings("security"); }
        else if (id === "power") { sec.powerOpen = !sec.powerOpen; sec.powerKb = 0; }
        else if (id === "sleep") { sec.close(); Quickshell.execDetached(Sys.sleepCmd); }
        else if (id === "restart" || id === "shutdown") { sec.close(); Bus.requestSessionEnd(id); }
    }
    function step(dir) {
        var i = sec.order.indexOf(sec.kbId);
        sec.kbId = sec.order[(i + dir + sec.order.length) % sec.order.length];
    }

    // ── who is signed in ─────────────────────────────────────────────────
    readonly property string login: Quickshell.env("USER") || ""
    property string fullName: ""
    Process {
        id: nameProc
        command: ["getent", "passwd", sec.login]
        stdout: StdioCollector {
            onStreamFinished: {
                var f = String(this.text).split(":");
                var g = f.length > 4 ? f[4].split(",")[0].trim() : "";
                sec.fullName = g !== "" ? g : sec.login;
            }
        }
    }

    // ── change password (password-io.py) ────────────────────────────────
    property bool pwBusy: pwProc.running
    property string pwNote: ""
    property bool pwOk: false
    readonly property string pwProblem: {
        var a = pwNew.text, b = pwAgain.text;
        if (pwCur.text === "") return qsTr("Type your current password.");
        if (a === "" || b === "") return qsTr("Type the new password twice.");
        if (a !== b) return qsTr("The two new passwords do not match.");
        if (a === pwCur.text) return qsTr("The new password must be different from the old one.");
        return "";
    }
    function pwClear() { pwCur.text = ""; pwNew.text = ""; pwAgain.text = ""; }
    function pwBack() { sec.view = "list"; sec.pwClear(); sec.kbId = "password"; keyItem.forceActiveFocus(); }
    function pwSubmit() {
        if (sec.pwBusy) return;
        if (sec.pwOk) { sec.pwBack(); return; }       // after "Password changed", Enter = Done
        if (sec.pwProblem !== "") { sec.pwNote = sec.pwProblem; sec.pwOk = false; return; }
        pwProc.payload = pwCur.text + "\n" + pwNew.text + "\n" + pwAgain.text + "\n";
        sec.pwClear();                              // the fields never keep a password once it is sent
        sec.pwNote = "";
        pwProc.running = true;
    }
    Process {
        id: pwProc
        property string payload: ""
        command: ["python3", "-I", Quickshell.shellPath("password-io.py")]
        stdinEnabled: true
        onStarted: { pwProc.write(pwProc.payload); pwProc.payload = ""; pwProc.stdinEnabled = false; }
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text).trim()); } catch (e) { j = null; }
                sec.pwOk = !!(j && j.ok);
                sec.pwNote = j ? String(j.message) : qsTr("The password helper gave no answer. Nothing was changed.");
                console.info("[Security] change password: " + (sec.pwOk ? "changed" : "not changed"));   // never the message itself
                pwProc.stdinEnabled = true;
                if (!sec.pwOk) Qt.callLater(function () { pwCur.focusField(); });
            }
        }
    }

    // ── the screen ───────────────────────────────────────────────────────
    property real _p: Bus.securityOpen ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durRise; easing.type: Easing.Bezier; easing.bezierCurve: Bus.securityOpen ? Theme.curveRise : Theme.curveSink } }

    Rectangle {
        anchors.fill: parent
        color: Theme.soften(Theme.void_, 0.93)
        opacity: sec._p
    }
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 200
        opacity: sec._p
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.6; color: Theme.soften(Theme.void_, 0.75) }
            GradientStop { position: 1.0; color: Theme.void_ }
        }
    }
    // the horizon seam, low and faint: the same line as the taskbar, so the screen reads as Nyxus
    Rectangle {
        anchors { left: parent.left; right: parent.right }
        y: parent.height * 0.82
        height: 1
        opacity: sec._p * 0.8
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.00; color: "transparent" }
            GradientStop { position: 0.30; color: sec.framed ? sec.lineInk : Theme.soften(Theme.seamInk, 0.6) }
            GradientStop { position: 0.50; color: sec.framed ? sec.lineInk : Theme.soften(Theme.weave, 0.55) }
            GradientStop { position: 0.70; color: sec.framed ? sec.lineInk : Theme.soften(Theme.seamInk, 0.6) }
            GradientStop { position: 1.00; color: "transparent" }
        }
    }
    MouseArea { anchors.fill: parent; onClicked: { if (sec.powerOpen) sec.powerOpen = false; } }   // a click on the dark does not close it (Windows: Cancel does)

    Item {
        id: keyItem
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (ev) {
            if (ev.isAutoRepeat && (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space)) { ev.accepted = true; return; }
            if (ev.key === Qt.Key_Escape) {
                if (sec.powerOpen) sec.powerOpen = false;
                else if (sec.view === "password") sec.pwBack();
                else sec.close();
                ev.accepted = true;
                return;
            }
            if (sec.view !== "list") return;
            if (sec.powerOpen) {
                if (ev.key === Qt.Key_Up || ev.key === Qt.Key_Backtab) sec.powerKb = (sec.powerKb + 2) % 3;
                else if (ev.key === Qt.Key_Down || ev.key === Qt.Key_Tab) sec.powerKb = (sec.powerKb + 1) % 3;
                else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) sec.act(sec.powerRows[sec.powerKb].id);
                else if (ev.key === Qt.Key_Left) sec.powerOpen = false;
                else return;
                ev.accepted = true;
                return;
            }
            if (ev.key === Qt.Key_Down || ev.key === Qt.Key_Tab) sec.step(1);
            else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_Backtab) sec.step(-1);
            else if (ev.key === Qt.Key_Right) sec.kbId = "power";
            else if (ev.key === Qt.Key_Left) sec.kbId = sec.kbId === "power" ? "cancel" : sec.kbId;
            else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) sec.act(sec.kbId);
            else return;
            ev.accepted = true;
        }
    }

    // who is signed in
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: card.top
        anchors.bottomMargin: Theme.s9
        spacing: Theme.s4
        opacity: sec._p
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 72; height: 72
            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: sec.framed ? "transparent" : Theme.soften(Theme.litState[0], 0.10)
                border.width: sec.framed ? Theme.hair : 1
                border.color: sec.framed ? sec.lineInk : Theme.soften(Theme.weave, 0.7)
                Text {
                    anchors.centerIn: parent
                    visible: face.status !== Image.Ready
                    textFormat: Text.PlainText
                    text: String(sec.fullName || sec.login).charAt(0).toUpperCase()
                    color: Theme.swText
                    font.family: Theme.fUi; font.weight: Font.DemiBold; font.pixelSize: Theme.tDisplay
                    renderType: Theme.textCrisp
                }
            }
            Image {
                id: face
                anchors.fill: parent
                anchors.margins: 3
                source: Sys.hasFace ? ("file://" + Sys.facePath) : ""
                sourceSize: Qt.size(144, 144)
                fillMode: Image.PreserveAspectCrop
                cache: false
                visible: false
            }
            MultiEffect { anchors.fill: face; source: face; visible: face.status === Image.Ready
                maskEnabled: true; maskSource: faceMask }
            Item { id: faceMask; anchors.fill: face; layer.enabled: true; visible: false
                Rectangle { anchors.fill: parent; radius: width / 2; color: "black" } }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: sec.fullName || sec.login
            color: Theme.swText
            font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.Light; font.letterSpacing: Theme.trackTitle
            renderType: Theme.textCrisp
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("SIGNED IN AS %1").arg(sec.login.toUpperCase())
            color: Theme.swLabel
            font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.letterSpacing: Theme.trackMicro * 2
            renderType: Theme.textCrisp
        }
    }

    // ── the card ─────────────────────────────────────────────────────────
    FocusScope {
        id: card
        anchors.centerIn: parent
        anchors.verticalCenterOffset: Theme.s8 + (1 - sec._p) * Theme.openRisePx * 2
        width: sec.listW + (sec.shieldShown ? sec.shieldW : 0)
        Behavior on width { enabled: !Theme.stillMotion; NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
        height: sec.view === "list" ? sec.listTop + listCol.implicitHeight + sec.listFoot : pwCol.implicitHeight + 2 * pwCol.anchors.margins
        opacity: sec._p
        Behavior on height { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
        Accessible.role: Accessible.Dialog
        Accessible.name: qsTr("Security options")
        // the password sheet's fields hold the focus: Esc goes back to the list from there
        Keys.onEscapePressed: function (ev) {
            if (sec.view === "password") sec.pwBack();
            else sec.close();
            ev.accepted = true;
        }

        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            floorOn: true
            floorAlpha: Theme.floorAlpha
            seam: true
        }

        // the list, in its frame (which gives half a gap to the protection column when that stands beside it)
        BoardFrame {
            visible: sec.view === "list"
            x: sec.edge; y: sec.edge
            width: sec.listW - 2 * sec.edge + Math.round(shieldCol.shown * sec.edge / 2)
            height: Math.max(0, card.height - 2 * sec.edge)
            title: qsTr("Security options")
        }
        ColumnLayout {
            id: listCol
            visible: sec.view === "list"
            anchors { left: parent.left; top: parent.top; leftMargin: sec.framed ? sec.edge + Theme.s4 : Theme.s6; topMargin: sec.listTop }
            width: sec.framed ? sec.listW - 2 * (sec.edge + Theme.s4) + Math.round(shieldCol.shown * sec.edge / 2) : sec.listW - 2 * Theme.s6
            spacing: Theme.s2
            Repeater {
                model: sec.rows
                delegate: Item {
                    id: row
                    required property var modelData
                    readonly property bool off: row.modelData.disabled === true
                    readonly property bool kb: sec.kbId === row.modelData.id && !sec.powerOpen
                    Layout.fillWidth: true
                    Layout.preferredHeight: (row.off ? 70 : 58) - (sec.framed ? Theme.s1 : 0)          // the frame's name takes a line: the card stays clear of the horizon
                    Accessible.role: Accessible.Button
                    Accessible.name: row.modelData.label + (row.off ? " — " + qsTr("not available") : "")
                    Accessible.description: row.modelData.desc
                    Accessible.focusable: !row.off
                    Accessible.onPressAction: if (!row.off) sec.act(row.modelData.id)
                    RoseFace {
                        asRow: true; pressed: rfTap1.pressed; hot: !row.off && (rh.hovered || row.kb); edgeInk: row.kb ? Theme.weave : "transparent"; edgeInkW: Theme.focusW
                        anchors.fill: parent
                        radius: Theme.r2
                        color: !row.off && (rh.hovered || row.kb) ? Theme.soften(Theme.litState[0], 0.10) : "transparent"
                        border.width: row.kb ? Theme.focusW : 1
                        border.color: row.kb ? Theme.weave : Theme.soften(Theme.seamInk, !row.off && rh.hovered ? 0.6 : 0.0)
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        spacing: Theme.s5
                        SetGlyph { mx: Theme.mx
                            name: row.modelData.icon
                            size: Theme.iconRow
                            color: row.off ? Theme.swLabel : (rh.hovered || row.kb ? Theme.swText : Theme.swBody)
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: row.modelData.label
                                color: row.off ? Theme.swLabel : Theme.swText
                                font.family: Theme.fUi; font.pixelSize: Theme.tHead; font.weight: Font.Medium
                                renderType: Theme.textCrisp
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: row.off
                                text: row.modelData.desc
                                color: Theme.swLabel
                                font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                wrapMode: Text.WordWrap
                                renderType: Theme.textCrisp
                            }
                        }
                        Text {
                            visible: !!row.modelData.hint
                            textFormat: Text.PlainText
                            text: row.modelData.hint || ""
                            color: Theme.swLabel
                            font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.letterSpacing: Theme.trackMicro
                            renderType: Theme.textCrisp
                        }
                    }
                    HoverHandler { id: rh; enabled: !row.off; cursorShape: Qt.PointingHandCursor
                        onHoveredChanged: if (hovered) { sec.kbId = row.modelData.id; sec.powerOpen = false; } }
                    TapHandler { id: rfTap1; enabled: !row.off; onTapped: sec.act(row.modelData.id) }
                    HoverHandler { id: offHov; enabled: row.off }
                    SetTooltip { mx: Theme.mx; visible: row.off && offHov.hovered; side: "right"; x: row.width + 10; y: (row.height - height) / 2; z: 100
                        text: qsTr("The login screen holds one session at a time") }
                }
            }
        }

        // the protection column, printed on the same card
        Item {
            id: shieldCol
            readonly property bool kb: sec.kbId === "shield" && !sec.powerOpen
            property real shown: sec.shieldShown ? 1 : 0
            Behavior on shown { enabled: !Theme.stillMotion; NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
            visible: shieldCol.shown > 0 && sec.view === "list"
            opacity: shieldCol.shown
            x: sec.framed ? sec.listW + sec.edge / 2 : sec.listW; y: sec.framed ? sec.edge : Theme.s6
            width: sec.framed ? sec.shieldW - sec.edge * 1.5 : sec.shieldW - Theme.s6
            height: sec.framed ? Math.max(0, card.height - 2 * sec.edge) : listCol.implicitHeight
            Accessible.role: Accessible.Button
            Accessible.name: Number(sec.shield.score || 0) + " / 100, " + String(sec.shield.headline || "")
            Accessible.focusable: true
            Accessible.onPressAction: sec.act("shield")
            // the frame answers the pointer and the keyboard itself, and its line takes the failing colour while a layer is open
            BoardFrame {
                anchors.fill: parent
                title: qsTr("Protection")
                lit: shHov.hovered || shieldCol.kb
                level: Number((sec.shield.counts || {}).EXPOSED || 0) > 0 ? 2 : 0
            }
            RoseFace {
                visible: !sec.framed
                asRow: true; pressed: shTap.pressed; hot: shHov.hovered || shieldCol.kb; edgeInk: shieldCol.kb ? Theme.weave : "transparent"; edgeInkW: Theme.focusW
                anchors.fill: parent
                radius: Theme.r2
                color: shHov.hovered || shieldCol.kb ? Theme.soften(Theme.litState[0], 0.10) : "transparent"
                border.width: shieldCol.kb ? Theme.focusW : 1
                border.color: shieldCol.kb ? Theme.weave : Theme.soften(Theme.seamInk, shHov.hovered ? 0.6 : 0.0)
            }
            HoverHandler { id: shHov; cursorShape: Qt.PointingHandCursor
                onHoveredChanged: if (hovered) { sec.kbId = "shield"; sec.powerOpen = false; } }
            TapHandler { id: shTap; onTapped: sec.act("shield") }
            ColumnLayout {
                anchors { fill: parent; margins: Theme.s5; topMargin: sec.framed ? sec.listTop - sec.edge : Theme.s5; leftMargin: sec.framed ? Theme.s6 : Theme.s5 }
                spacing: Theme.s5
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s6
                    SetRing {
                        size: 112
                        frac: shieldCol.shown * Number(sec.shield.score || 0) / 100
                        hot: Number((sec.shield.counts || {}).EXPOSED || 0) > 0
                        value: String(Number(sec.shield.score || 0))
                        unit: String(sec.shield.grade || "")
                    }
                    MbT { Layout.fillWidth: true; px: 15; tone: 0; font.weight: Font.Medium; text: String(sec.shield.headline || ""); wrapMode: Text.WordWrap; maximumLineCount: 4; elide: Text.ElideRight }
                }
                GridLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    columns: 2; columnSpacing: Theme.s5; rowSpacing: sec.framed ? Theme.s5 : Theme.s2          // twelve layers fill what the ring leaves
                    Repeater {
                        model: sec.shield.layers || []
                        delegate: RowLayout {
                            id: sl
                            required property var modelData
                            Layout.fillWidth: true; Layout.preferredWidth: 1
                            spacing: Theme.s3
                            MbDot { tone: sl.modelData.status === "EXPOSED" ? "bad" : sl.modelData.status === "WARN" ? "hot" : "live"; Layout.alignment: Qt.AlignVCenter }
                            MbT { Layout.fillWidth: true; px: 11.5; tone: sl.modelData.status === "HARDENED" ? 1 : 0; text: String(sl.modelData.title); elide: Text.ElideRight }
                        }
                    }
                }
            }
        }

        // change password: what is asked stands in the frame's line, the answers under the frame (AskFrame.qml)
        AskFrame {
            id: pwFrame
            visible: sec.view === "password"
            x: sec.edge; y: sec.edge
            width: card.width - 2 * sec.edge
            height: Math.max(0, pwCol.anchors.margins + pwBtns.y - Theme.s4 - sec.edge)
            question: qsTr("Change password")
            more: true
        }
        ColumnLayout {
            id: pwCol
            readonly property int side: sec.framed ? Theme.s6 : 0          // the fields' own margin inside the frame
            visible: sec.view === "password"
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: sec.framed ? sec.edge : Theme.s6 }
            spacing: Theme.s4
            Keys.onReturnPressed: function (ev) { sec.pwSubmit(); ev.accepted = true; }
            Keys.onEnterPressed: function (ev) { sec.pwSubmit(); ev.accepted = true; }
            RowLayout {
                Layout.leftMargin: pwCol.side; Layout.rightMargin: pwCol.side
                Layout.topMargin: pwFrame.inLine ? pwFrame.inset + Theme.s2 : sec.framed ? Theme.s5 : 0
                spacing: Theme.s5
                SetGlyph { mx: Theme.mx; name: "key"; size: Theme.iconRow; color: Theme.swBase }
                ColumnLayout {
                    spacing: 0
                    Text { visible: !pwFrame.inLine; text: qsTr("Change password"); color: Theme.swText; font.family: Theme.fUi; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                    Text { text: qsTr("For %1 · used to sign in and unlock").arg(sec.login); color: Theme.textSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                }
            }
            Text { Layout.leftMargin: pwCol.side; Layout.rightMargin: pwCol.side; text: qsTr("Current password"); color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
            SetField { id: pwCur; Layout.leftMargin: pwCol.side; Layout.rightMargin: pwCol.side; onAccepted: sec.pwSubmit(); onTextChanged: if (text !== "") { sec.pwNote = ""; sec.pwOk = false; } Layout.fillWidth: true; placeholder: qsTr("Current password")
                Component.onCompleted: inputItem.echoMode = TextInput.Password
                Accessible.name: qsTr("Current password") }
            Text { Layout.leftMargin: pwCol.side; Layout.rightMargin: pwCol.side; text: qsTr("New password"); color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
            SetField { id: pwNew; Layout.leftMargin: pwCol.side; Layout.rightMargin: pwCol.side; onAccepted: sec.pwSubmit(); onTextChanged: if (text !== "") { sec.pwNote = ""; sec.pwOk = false; } Layout.fillWidth: true; placeholder: qsTr("New password")
                Component.onCompleted: inputItem.echoMode = TextInput.Password
                Accessible.name: qsTr("New password") }
            SetField { id: pwAgain; Layout.leftMargin: pwCol.side; Layout.rightMargin: pwCol.side; onAccepted: sec.pwSubmit(); onTextChanged: if (text !== "") { sec.pwNote = ""; sec.pwOk = false; } Layout.fillWidth: true; placeholder: qsTr("Type it again")
                invalid: pwAgain.text !== "" && pwAgain.text !== pwNew.text
                Component.onCompleted: inputItem.echoMode = TextInput.Password
                Accessible.name: qsTr("New password again") }
            Text {
                Layout.leftMargin: pwCol.side; Layout.rightMargin: pwCol.side
                Layout.fillWidth: true
                visible: text !== ""
                textFormat: Text.PlainText
                text: sec.pwBusy ? qsTr("Changing…")
                    : sec.pwNote !== "" ? sec.pwNote
                    : (pwAgain.text !== "" && pwAgain.text !== pwNew.text) ? qsTr("The two new passwords do not match.") : ""
                color: sec.pwOk ? Theme.okMi : (sec.pwBusy ? Theme.swBody : Theme.swWarn)
                font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                wrapMode: Text.WordWrap
                renderType: Theme.textCrisp
            }
            RowLayout {
                id: pwBtns
                Layout.topMargin: sec.framed ? Theme.s6 : 0          // the frame's own foot, and the gap under it
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    Layout.fillWidth: true
                    text: qsTr("ENTER CHANGE · ESC BACK")
                    color: Theme.swLabel
                    font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.letterSpacing: Theme.trackMicro
                    renderType: Theme.textCrisp
                }
                SetButton { text: sec.pwOk ? qsTr("Done") : qsTr("Back"); onClicked: sec.pwBack() }
                SetButton { visible: !sec.pwOk; primary: true; busy: sec.pwBusy; busyText: qsTr("Changing…"); text: qsTr("Change password"); onClicked: sec.pwSubmit() }
            }
        }
    }

    // Cancel, under the card
    Item {
        id: cancelBtn
        readonly property bool kb: sec.kbId === "cancel" && !sec.powerOpen && sec.view === "list"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: card.bottom
        anchors.topMargin: Theme.s8
        width: 160; height: 44
        visible: sec.view === "list"
        opacity: sec._p
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Cancel")
        Accessible.onPressAction: sec.close()
        RoseFace {
            roseRadius: height / 2; small: true; hot: ch.hovered || cancelBtn.kb; pressed: cancelTap.pressed; edgeInk: cancelBtn.kb ? Theme.weave : "transparent"; edgeInkW: Theme.focusW
            anchors.fill: parent
            radius: height / 2
            color: ch.hovered || cancelBtn.kb ? Theme.soften(Theme.litState[0], 0.12) : Theme.soften(Theme.litState[0], 0.05)
            border.width: cancelBtn.kb ? Theme.focusW : 1
            border.color: cancelBtn.kb ? Theme.weave : Theme.soften(Theme.seamInk, 0.6)
        }
        Rectangle { visible: sec.framed && !cancelBtn.kb; anchors.fill: parent; radius: height / 2; antialiasing: true; color: "transparent"; border.width: Theme.hair; border.color: sec.lineInk }
        Text { anchors.centerIn: parent; text: qsTr("Cancel"); color: Theme.swText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.Medium; renderType: Theme.textCrisp }
        HoverHandler { id: ch; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) sec.kbId = "cancel" }
        TapHandler { id: cancelTap; onTapped: sec.close() }
    }

    // T-0340: concise live guardian headline under Cancel (non-blocking, opens Settings ▸ Security)
    Item {
        id: guardianStrip
        objectName: "guardian-status"
        visible: sec.view === "list" && sec.guardianHeadline !== ""
        opacity: sec._p
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: cancelBtn.bottom
        anchors.topMargin: Theme.s5
        width: Math.min(parent.width - 2 * Theme.s9, guardianRow.implicitWidth + 2 * Theme.s4)
        height: guardianRow.implicitHeight + 2 * Theme.s2
        Accessible.role: Accessible.Button
        Accessible.name: sec.guardianHeadline
        Accessible.description: qsTr("Open Security settings")
        Accessible.onPressAction: sec.act("shield")
        RowLayout {
            id: guardianRow
            anchors.centerIn: parent
            width: Math.min(implicitWidth, Math.max(0, guardianStrip.width - 2 * Theme.s4))
            spacing: Theme.s3
            MbDot {
                Layout.alignment: Qt.AlignVCenter
                hollow: !sec.guardianRunning
                tone: sec.guardianCriticalCount > 0 ? "bad"
                    : sec.guardianOpenCount > 0 ? "hot"
                    : "live"
            }
            Text {
                objectName: "guardian-status-text"
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: sec.guardianHeadline
                color: gh.hovered ? Theme.swText : (sec.guardianOpenCount > 0 ? Theme.swBody : Theme.swLabel)
                font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                elide: Text.ElideRight
                maximumLineCount: 1
                renderType: Theme.textCrisp
            }
        }
        HoverHandler { id: gh; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: sec.act("shield") }
    }

    // keyboard line, bottom-left
    Text {
        anchors { left: parent.left; bottom: parent.bottom; margins: Theme.s9 }
        opacity: sec._p
        text: sec.view === "password" ? "" : qsTr("↑ ↓ MOVE · ENTER CHOOSE · ESC CANCEL")
        color: Theme.swLabel
        font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.letterSpacing: Theme.trackMicro
        renderType: Theme.textCrisp
    }

    // ── the power button, bottom-right, and its list ─────────────────────
    Item {
        id: powerBtn
        readonly property bool kb: sec.kbId === "power" && sec.view === "list"
        anchors { right: parent.right; bottom: parent.bottom; margins: Theme.s9 }
        width: 56; height: 56
        visible: sec.view === "list"
        opacity: sec._p
        Accessible.role: Accessible.ButtonMenu
        Accessible.name: qsTr("Power")
        Accessible.description: qsTr("Sleep, restart or shut down")
        Accessible.onPressAction: sec.act("power")
        RoseFace {
            roseRadius: height / 2; small: true; pressed: rfTap2.pressed; hot: ph.hovered || powerBtn.kb || sec.powerOpen; heat: true; edgeInk: powerBtn.kb || sec.powerOpen ? Theme.weave : "transparent"; edgeInkW: powerBtn.kb ? Theme.focusW : 1
            anchors.fill: parent
            radius: width / 2
            color: ph.hovered || powerBtn.kb || sec.powerOpen ? Theme.soften(Theme.litState[0], 0.14) : Theme.soften(Theme.litState[0], 0.05)
            border.width: powerBtn.kb ? Theme.focusW : 1
            border.color: powerBtn.kb || sec.powerOpen ? Theme.weave : Theme.soften(Theme.seamInk, 0.6)
        }
        Rectangle { visible: sec.framed && !powerBtn.kb && !sec.powerOpen; anchors.fill: parent; radius: height / 2; antialiasing: true; color: "transparent"; border.width: Theme.hair; border.color: sec.lineInk }
        SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: "power"; size: Theme.iconRow; color: Theme.swText }
        HoverHandler { id: ph; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) sec.kbId = "power" }
        TapHandler { id: rfTap2; onTapped: sec.act("power") }
    }
    Item {
        id: powerList
        visible: sec.powerOpen && sec.view === "list"
        anchors { right: powerBtn.right; bottom: powerBtn.top; bottomMargin: Theme.s4 }
        width: 220
        height: plCol.y + plCol.implicitHeight + (sec.framed ? Theme.s4 + Theme.s3 : Theme.s3)
        Accessible.role: Accessible.PopupMenu
        Accessible.name: qsTr("Power")
        StartSlab { anchors.fill: parent; cornerRadius: Theme.r2; floorOn: true; floorAlpha: Theme.floorAlpha; seam: true }
        BoardFrame { anchors { fill: parent; margins: Theme.s4 } title: qsTr("Power") }
        Column {
            id: plCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: sec.framed ? Theme.s4 + Theme.s3 : Theme.s3; topMargin: sec.framed ? Theme.s4 + Theme.lhLabel + Theme.s2 : Theme.s3 }
            spacing: Theme.s1
            Repeater {
                model: sec.powerRows
                delegate: Item {
                    id: pr
                    required property var modelData
                    required property int index
                    readonly property bool kb: sec.powerKb === pr.index
                    width: parent.width
                    height: 44
                    Accessible.role: Accessible.MenuItem
                    Accessible.name: pr.modelData.label
                    Accessible.onPressAction: sec.act(pr.modelData.id)
                    RoseFace {
                        asRow: true; pressed: rfTap3.pressed; hot: prh.hovered || pr.kb; edgeInk: pr.kb ? Theme.weave : "transparent"; edgeInkW: Theme.focusW
                        anchors.fill: parent
                        radius: Theme.r1
                        color: prh.hovered || pr.kb ? Theme.soften(Theme.litState[0], 0.12) : "transparent"
                        border.width: pr.kb ? Theme.focusW : 0
                        border.color: Theme.weave
                    }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        x: Theme.s4
                        spacing: Theme.s4
                        SetGlyph { mx: Theme.mx; anchors.verticalCenter: parent.verticalCenter; name: pr.modelData.icon; size: Theme.iconMenu; color: Theme.swText }
                        Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: pr.modelData.label; color: Theme.textValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                    }
                    HoverHandler { id: prh; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) sec.powerKb = pr.index }
                    TapHandler { id: rfTap3; onTapped: sec.act(pr.modelData.id) }
                }
            }
        }
    }

    IpcHandler {
        target: "security"
        // `qs ipc call security open` (Ctrl+Alt+Delete -> nyxus-session-end security)
        function open(): string { Bus.openSecurity(); return "open"; }
        function close(): string { Bus.securityOpen = false; return "closed"; }
        // main's live hookup for Change password (lockout-class): true = the in-screen PAM sheet,
        // false (default) = the row opens Settings ▸ Your account
        function passwdLive(on: bool): string { SettingsStore.setValue("security_passwd_live", on); return on ? "live" : "settings"; }
        function state(): string {
            return (Bus.securityOpen ? "open" : "closed") + " view=" + sec.view + " focus=" + sec.kbId
                 + (sec.powerOpen ? " power=" + sec.powerRows[sec.powerKb].id : "")
                 + " passwd=" + (sec.passwdLive ? "live" : "settings") + (sec.pwBusy ? " busy" : "")
                 + (sec.view === "password" ? " ok=" + sec.pwOk : "");
        }
    }
}
