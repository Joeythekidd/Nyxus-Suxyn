// Nyxus Suxyn: THE NETWORK PASSWORD SHEET (audit F8, T-0108).
//
// NetworkManager asks a "secret agent" when it needs a password it does not have. The shell had none, so a VPN with a
// password could not connect and a changed Wi-Fi password could only be fixed by forgetting the network. nm-agent.py
// is that agent (it holds NetworkManager's question open, never prints a password); this file is the sheet it asks with.
//
// What it asks for: a Wi-Fi password, an Enterprise (802.1X) login on Wi-Fi or cable, VPN passwords (also one-time
// codes, certificate and proxy passwords), a mobile broadband or DSL password. One field for each thing asked.
// Keyboard: Enter = connect (or the next empty field), Tab = next field, Esc = cancel. Several questions queue.
// It takes the keyboard only when the person started the connection; for an automatic one it waits to be clicked, so
// what somebody is typing elsewhere never lands in a password box.
//
// SWITCH: the setting `nm_password_agent` (on unless stored false).  qs ipc call netpass enable | disable | state
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: na

    readonly property bool wanted: SettingsStore.loaded && SettingsStore.boolValue("nm_password_agent", true)
    property bool agentRegistered: false
    property bool nmUp: false

    function send(o) { if (proc.running) proc.write(JSON.stringify(o) + "\n"); }
    function stateLine() {
        if (!na.wanted) return "off";
        if (!proc.running) return "on starting";
        return "on " + (na.agentRegistered ? "registered" : na.nmUp ? "unregistered" : "waiting-for-networkmanager")
             + (na.reqs.length > 0 ? " open:" + na.reqs.length : "");
    }

    Process {
        id: proc
        command: ["python3", "-u", Quickshell.shellPath("nm-agent.py")]
        running: na.wanted
        stdinEnabled: true
        stdout: SplitParser { onRead: function (line) { na.onLine(String(line)); } }
        stderr: SplitParser { onRead: function (line) { console.warn("[NmAgent] " + line); } }
        onRunningChanged: {
            if (proc.running) return;
            na.agentRegistered = false;
            na.nmUp = false;
            na.reqs = [];
            if (na.wanted) respawn.restart();
        }
    }
    Timer { id: respawn; interval: 5000; onTriggered: if (na.wanted && !proc.running) proc.running = true }

    // ── the questions, oldest first ──────────────────────────────────────
    property var reqs: []
    readonly property var cur: na.reqs.length > 0 ? na.reqs[0] : null
    readonly property int curId: na.cur ? na.cur.id : -1
    readonly property bool open: na.cur !== null
    property var values: ({})            // what is typed, by key; emptied with the question
    property string badKey: ""
    property string badWhy: ""
    property bool reveal: false
    property bool sent: false
    property real nowMs: 0

    function onLine(line) {
        var e;
        try { e = JSON.parse(line); } catch (x) { return; }
        if (e.ev === "status") {
            na.agentRegistered = e.registered === true;
            na.nmUp = e.nm === true;
        } else if (e.ev === "request") {
            e.t0 = Date.now();
            na.reqs = na.reqs.concat([e]);
        } else if (e.ev === "refused" && e.id === na.curId) {
            na.sent = false;
            na.badKey = String(e.key || "");
            na.badWhy = String(e.why || "");
            na.focusKey(na.badKey);
        } else if (e.ev === "done")
            na.reqs = na.reqs.filter(function (r) { return r.id !== e.id; });
    }
    onCurIdChanged: {
        na.values = ({}); na.badKey = ""; na.badWhy = ""; na.reveal = false; na.sent = false;
        na.nowMs = Date.now();
        if (na.open) { Qt.callLater(na.focusFirst); focusT.restart(); }
    }
    Timer { id: focusT; interval: 160; onTriggered: na.focusFirst() }        // the window maps a moment later
    Timer { interval: 500; repeat: true; running: na.open; onTriggered: na.nowMs = Date.now() }

    property var inputs: ({})            // key -> its TextInput, kept by the fields themselves
    function fieldAt(i) { return na.inputs[na.cur.fields[i].key] || null; }
    function focusFirst() { if (na.open) { var f = na.fieldAt(0); if (f) f.forceActiveFocus(); else card.forceActiveFocus(); } }
    function focusKey(k) {
        var f = na.inputs[k];
        if (f) { f.forceActiveFocus(); f.selectAll(); }
    }
    function accept() {
        if (!na.cur || na.sent) return;
        for (var i = 0; i < na.cur.fields.length; i++) {
            var k = na.cur.fields[i].key;
            if (!na.values[k]) {
                // Enter in the first of two fields goes on to the second; only a second Enter there complains
                var f = na.fieldAt(i);
                if (f && !f.activeFocus) { f.forceActiveFocus(); return; }
                na.badKey = k; na.badWhy = "empty";
                return;
            }
        }
        na.sent = true;
        na.send({ cmd: "answer", id: na.cur.id, values: na.values });
    }
    function reject() { if (na.cur) na.send({ cmd: "reject", id: na.cur.id }); }

    // ── the words ────────────────────────────────────────────────────────
    readonly property string kind: na.cur ? String(na.cur.kind) : ""
    readonly property string net: na.cur ? (String(na.cur.name) || qsTr("this network")) : ""
    readonly property real secsLeft: na.cur ? Math.max(0, na.cur.timeout - (na.nowMs - na.cur.t0) / 1000) : 0
    readonly property string askedBy: (na.kind === "vpn" ? qsTr("VPN · SIGN-IN") : qsTr("NETWORK · PASSWORD"))
                                      + (na.reqs.length > 1 ? "  ·  1 / " + na.reqs.length : "")
    readonly property string titleText: !na.cur ? ""
        : na.cur.again ? qsTr("%1 did not accept that").arg(na.net)
        : na.kind === "vpn" ? qsTr("Sign in to %1").arg(na.net) : qsTr("Connect to %1").arg(na.net)
    readonly property string bodyText: {
        if (!na.cur) return "";
        if (na.cur.message) return String(na.cur.message);
        var who = na.cur.user ? qsTr(" You are signing in as %1.").arg(String(na.cur.user)) : "";
        if (na.cur.again)
            return (na.kind === "wifi" ? qsTr("The saved password is wrong, or it was changed. Type the current one.")
                                       : qsTr("Check what you typed and try again.")) + who;
        switch (na.kind) {
        case "wifi": return qsTr("This Wi-Fi network needs its password.");
        case "enterprise": return qsTr("This Wi-Fi network needs your own sign-in.") + who;
        case "wired": return qsTr("This cable network needs your sign-in.") + who;
        case "vpn": return na.cur.user ? qsTr("This VPN needs your password.") + who
                                       : qsTr("This VPN needs your password. If it also needs a user name, add it in Settings › Network.");
        }
        return qsTr("This connection needs a password.");
    }
    readonly property string rememberText: !na.cur ? ""
        : na.cur.remember === "profile" ? qsTr("It is saved with this connection.")
        : na.cur.remember === "keyring" ? qsTr("It is saved in your keyring.") : qsTr("It is not saved. You are asked each time.")
    function labelOf(l) {
        switch (l) {
        case "wifi": return qsTr("Wi-Fi password");
        case "wep": return qsTr("WEP key");
        case "keypass": return qsTr("Private key password");
        case "certpass": return qsTr("Certificate password");
        case "group": return qsTr("Group password");
        case "pin": return qsTr("PIN");
        case "proxy": return qsTr("Proxy password");
        case "code": return qsTr("Code");
        case "wgkey": return qsTr("WireGuard private key");
        }
        return qsTr("Password");
    }
    readonly property string badText: na.badWhy === "" ? "" : na.badWhy === "short"
        ? (na.kind === "wifi" ? qsTr("A Wi-Fi password has at least 8 characters.") : qsTr("That is too short."))
        : na.badWhy === "long" ? qsTr("That is too long.") : qsTr("Type it first.")

    // ── the window ───────────────────────────────────────────────────────
    visible: na.open || lingerT.running
    Timer { id: lingerT; interval: Theme.durSink + 80 }
    onOpenChanged: { if (!na.open) lingerT.restart(); }
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: !na.open ? WlrKeyboardFocus.None : na.cur.started ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
    WlrLayershell.namespace: "nyxus-netpass"
    mask: Region { width: na.open ? na.width : 0; height: na.open ? na.height : 0 }

    property real _p: na.open ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: na.open ? Theme.curveRise : Theme.curveSink } }

    Rectangle { anchors.fill: parent; color: Theme.soften(Theme.void_, 0.62); opacity: na._p }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: function (w) { w.accepted = true; } }

    FocusScope {
        id: card
        focus: true
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (1 - na._p) * Theme.openRisePx
        opacity: na._p
        width: 500
        height: col.implicitHeight + 2 * Theme.s7 + card.brow
        readonly property int brow: Theme.mxBleed ? Theme.s6 : 0          // T-0218: room for the Board's line, with what asks set into it
        Accessible.role: Accessible.Dialog
        Accessible.name: na.titleText
        Accessible.description: na.bodyText
        Keys.onEscapePressed: function (ev) { na.reject(); ev.accepted = true; }
        Keys.onReturnPressed: function (ev) { na.accept(); ev.accepted = true; }
        Keys.onEnterPressed: function (ev) { na.accept(); ev.accepted = true; }

        StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; floorOn: true; floorAlpha: Theme.floorAlpha; seam: true }
        BoardFrame { anchors.fill: parent; anchors.margins: Theme.s4; capH: 20; title: na.askedBy }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: na.focusFirst() }

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s7; topMargin: Theme.s7 + card.brow }
            spacing: Theme.s5

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5
                Item {
                    Layout.alignment: Qt.AlignTop
                    implicitWidth: Theme.iconRow; implicitHeight: Theme.iconRow
                    // T-0171: the network that asks is drawn as what it is. A wrong password keeps the warning mark.
                    LookIcons.Art {
                        id: naArt
                        visible: naArt.drawn
                        anchors.centerIn: parent
                        size: Theme.iconRow; bare: true
                        name: na.cur && na.cur.again ? "" : na.kind === "wifi" || na.kind === "enterprise" ? "network-wireless" : na.kind === "vpn" ? "network-vpn" : ""
                    }
                    SetGlyph { mx: Theme.mx
                        visible: !naArt.drawn
                        name: na.kind === "wifi" || na.kind === "enterprise" ? "wifi" : na.kind === "vpn" ? "key" : "globe"
                        size: Theme.iconRow
                        color: na.cur && na.cur.again ? Theme.swWarn : Theme.swBase
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    Text {
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        visible: !Theme.mxBleed          // on the black glass it stands in the frame's line
                        text: na.askedBy
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Font.Medium
                        font.letterSpacing: Theme.trackMicro * 2
                        color: Theme.mxBleed ? Theme.mbT3 : Theme.weave
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText            // a network chooses its own name
                        text: na.titleText
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tTitle
                        font.weight: Font.Light
                        color: Theme.swText
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: na.bodyText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        color: Theme.swBody
                        wrapMode: Text.Wrap
                        maximumLineCount: 6
                        elide: Text.ElideRight
                    }
                }
            }

            Repeater {
                model: na.cur ? na.cur.fields : []
                delegate: ColumnLayout {
                    id: fd
                    required property var modelData
                    required property int index
                    readonly property bool bad: na.badKey === fd.modelData.key && na.badWhy !== ""
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    Text {
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: na.labelOf(fd.modelData.label)
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        color: Theme.swLabel
                    }
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 40
                        RoseFace {
                            anchors.fill: parent
                            asField: true; hot: inp.activeFocus; edgeInkW: 2
                            edgeInk: fd.bad ? Theme.dangerMi : inp.activeFocus ? Theme.ringInk : "transparent"
                            radius: Theme.r1
                            color: Theme.soften(Theme.void_, Theme.aBorder)
                            border.width: inp.activeFocus ? 2 : 1
                            border.color: fd.bad ? Theme.dangerMi : inp.activeFocus ? Theme.soften(Theme.ringInk, Theme.aFocus)
                                        : Theme.soften(Theme.seamInk, Theme.aStrong)
                        }
                        TextInput {
                            id: inp
                            Component.onCompleted: na.inputs[fd.modelData.key] = inp
                            Component.onDestruction: if (na.inputs[fd.modelData.key] === inp) delete na.inputs[fd.modelData.key]
                            renderType: Theme.textCrisp
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s5
                            anchors.rightMargin: Theme.s5
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: na.reveal || fd.modelData.echo ? TextInput.Normal : TextInput.Password
                            inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                            maximumLength: 1024
                            enabled: !na.sent
                            color: Theme.swText
                            selectionColor: Theme.soften(Theme.iceInk, 0.45)
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            clip: true
                            selectByMouse: true
                            activeFocusOnTab: true
                            onTextEdited: {
                                var v = Object.assign({}, na.values);
                                v[fd.modelData.key] = inp.text;
                                na.values = v;
                                if (fd.bad) { na.badKey = ""; na.badWhy = ""; }
                            }
                            Accessible.role: Accessible.EditableText
                            Accessible.name: na.labelOf(fd.modelData.label)
                            Accessible.passwordEdit: echoMode === TextInput.Password
                            onAccepted: na.accept()
                            Keys.onEscapePressed: function (ev) { na.reject(); ev.accepted = true; }
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        visible: fd.bad
                        textFormat: Text.PlainText
                        text: na.badText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        color: Theme.dangerMi
                        wrapMode: Text.Wrap
                    }
                }
            }

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: na.secsLeft > 0 && na.secsLeft <= 20 ? qsTr("Answer within %1 s").arg(Math.ceil(na.secsLeft)) : na.rememberText
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                color: na.secsLeft > 0 && na.secsLeft <= 20 ? Theme.swWarn : Theme.swLabel
                wrapMode: Text.Wrap
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                spacing: Theme.s4
                SetButton {
                    text: na.reveal ? qsTr("Hide") : qsTr("Show")
                    icon: na.reveal ? "eye-off" : "eye"
                    onClicked: na.reveal = !na.reveal
                }
                Item { Layout.fillWidth: true }
                SetButton { text: qsTr("Cancel"); onClicked: na.reject() }
                SetButton {
                    primary: true
                    busy: na.sent
                    text: na.kind === "vpn" ? qsTr("Sign in") : qsTr("Connect")
                    onClicked: na.accept()
                }
            }
        }
    }

    IpcHandler {
        target: "netpass"
        // off | on starting | on waiting-for-networkmanager | on registered [open:N] | on unregistered
        function state(): string { return na.stateLine(); }
        function enable(): string { SettingsStore.setValue("nm_password_agent", true); return "on"; }
        function disable(): string { SettingsStore.setValue("nm_password_agent", false); return "off"; }
        // what the sheet shows: kind|network|field keys|problem. Never what was typed.
        function sheet(): string {
            return na.cur ? [na.kind, na.net, na.cur.fields.map(function (f) { return f.key; }).join(","), na.badWhy].join("|") : "closed";
        }
    }
}
