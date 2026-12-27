// Nyxus Suxyn — THE PASSWORD PROMPT (polkit authentication agent, audit B1, 2026-12-02).
//
// Every "this needs your password" in the system (Settings' root helpers, Store, Hardware, udisks,
// systemd, pkexec in a terminal) used to be the stock hyprpolkitagent window. This is the Nyxus one,
// on Quickshell's own polkit agent (Quickshell.Services.Polkit, qs 0.3.2): the shell registers as
// the session's authentication agent, polkitd hands it each request as an AuthFlow, the password
// goes straight to PAM through AuthFlow.submit(). This file never stores or logs a response.
//
// What it shows (UAC / the macOS auth sheet):
//   - WHO is asking: the app (from /proc for pkexec, else the system part the action belongs to:
//     polkit-io.py) and polkit's own message;
//   - WHAT will run: the program (pkexec's command line, or the action's exec.path);
//   - as WHOM: the admin account's picture + real name; a chooser when polkit offers several;
//   - the password field (masked, a show toggle, Caps Lock warning), a wrong-password shake with the
//     attempt count, PAM's own messages (fingerprint prompts, "account locked");
//   - Show details: action id, program, requested-by (pid), vendor, policy file;
//   - Cancel / Authenticate. Enter = Authenticate, Esc = Cancel, Alt+D = details, Tab walks it all.
//
// ITS OWN PROCESS (acc-polkit, 2026-12-05): the agent never lives in the main shell. A busy or
// restarting shell must never swallow an admin request, so the prompt runs as a small second
// Quickshell instance, `qs -p <shell dir>/polkit-agent.qml` (standalone: true), started and watched by
// scripts/nyxus-polkit-agent-start: if it does not register, stops answering IPC, or exits, the
// launcher ends it and starts the stock hyprpolkitagent, so the session is never without a prompt.
// The main shell loads no copy of this sheet; without `standalone: true` it never registers.
// The live switch (exec-once) is an owner-present step with a one-step undo
// (`nyxus-polkit-agent-start --stock`).
//
// States: asking → (wrong password, retry) → approved | cancelled (Esc / Cancel) | timed out (no
// typing for 2 minutes: the request is cancelled, nothing changes) | withdrawn (the app or polkitd
// gave up). A second request that arrives while one is open or closing takes over cleanly.
//
// `qs ipc call polkit demo <settings|pkexec|multi|otp|info|timeout>` opens the sheet on a stand-in
// flow (password "nyxus") so the surface can be seen and driven without polkitd (the fence has no
// bus); a demo while another is open is queued, like polkitd queues real requests.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Polkit
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: pk

    // ── the agent ────────────────────────────────────────────────────────
    // standalone = the polkit-agent.qml process; only that one registers with polkitd.
    // NYXUS_POLKIT_TEST=1 (fence / tests): the process runs demos only and reports "test".
    property bool standalone: false
    readonly property bool testMode: Quickshell.env("NYXUS_POLKIT_TEST") === "1"
    readonly property bool agentWanted: pk.standalone && !pk.testMode
    property string agentNote: ""           // "unregistered" when polkitd refused us (the launcher falls back)
    LazyLoader {
        id: agentLoader
        active: pk.agentWanted
        PolkitAgent {}
    }
    readonly property var agent: agentLoader.item
    readonly property var realFlow: pk.agent && pk.agent.isActive ? pk.agent.flow : null
    property var demoFlow: null
    readonly property var flow: pk.demoFlow !== null ? pk.demoFlow : pk.realFlow

    // registration watch: the launcher (scripts/nyxus-polkit-agent-start) reads state() and brings
    // the stock agent back when this says anything but "registered" — this only reports it
    Timer {
        id: regCheck
        interval: 4000
        onTriggered: {
            if (pk.agentWanted && pk.agent && !pk.agent.isRegistered) {
                pk.agentNote = "unregistered";
                console.warn("[PolkitSheet] the Nyxus agent did not register with polkitd; the launcher will start the stock agent");
            } else if (pk.agent && pk.agent.isRegistered) {
                pk.agentNote = "";
                console.info("[PolkitSheet] Nyxus polkit agent registered");
            }
        }
    }
    onAgentChanged: if (pk.agent) regCheck.restart()

    function stateLine() {
        var s = pk.testMode && pk.standalone ? "test"
              : !pk.agentWanted ? "off"
              : (pk.agent ? (pk.agent.isRegistered ? "registered" : "unregistered") : "starting");
        if (pk.flow) s += " active:" + pk.vActionId + " attempts=" + pk.attempts + (pk.busy ? " busy" : "");
        else if (pk.open) s += " closing:" + pk.outcome;
        if (pk.demoQueue.length > 0) s += " queued=" + pk.demoQueue.length;
        if (pk.lastOutcome !== "") s += " last:" + pk.lastOutcome;
        return s;
    }

    // ── the request on screen (a snapshot, so a finishing flow can fade out intact) ─────
    property bool open: false
    property string vMessage: ""
    property string vActionId: ""
    property string vApp: ""
    // T-0171: the picture of who asks. The app by its name (one app of that name, or none), else the picture the request itself names.
    readonly property string askIcon: {
        var ic = pk.vApp !== "" ? LookIcons.appIconOf(DesktopEntries.applications.values, "", pk.vApp) : "";
        if (ic === "" && pk.flow) ic = String(pk.flow.iconName || "");
        if (ic === "" || !LookIcons.colour) return "";
        var own = LookIcons.own(ic);
        if (own !== "") return own;
        if (ic.charAt(0) === "/") return "file://" + ic;
        var p = Quickshell.iconPath(ic, true);
        return p ? String(p) : "";
    }
    property string vProgram: ""
    property var vFacts: ({})
    property var vIdents: []          // [{ obj, name, isGroup }]
    property int attempts: 0
    property bool busy: false
    property bool showDetails: false
    property bool reveal: false
    property string outcome: ""       // "" | ok | cancel | timeout | withdrawn
    property string lastOutcome: ""   // the previous request's outcome (state() / tests)
    property int idleTimeoutMs: 120000  // no typing for this long while asking = timed out (nothing changes)
    property string whoName: ""
    property string whoReal: ""
    property string whoAvatar: ""

    readonly property var selIdent: pk.flow && pk.flow.selectedIdentity ? pk.flow.selectedIdentity : null
    readonly property string selName: pk.selIdent ? String(pk.selIdent.displayName || "") : ""
    readonly property bool needsResponse: pk.flow ? pk.flow.isResponseRequired === true : false
    readonly property string promptText: {
        var p = pk.flow ? String(pk.flow.inputPrompt || "") : "";
        p = p.replace(/[:：]\s*$/, "").trim();
        return p === "" || /^password$/i.test(p) ? qsTr("Password") : p;
    }
    readonly property bool echoVisible: pk.flow ? pk.flow.responseVisible === true : false
    readonly property string pamMsg: pk.flow ? String(pk.flow.supplementaryMessage || "") : ""
    readonly property bool pamErr: pk.flow ? pk.flow.supplementaryIsError === true : false

    onFlowChanged: {
        if (pk.flow) {
            // a request that arrives while the last one is still closing takes the sheet over cleanly
            okT.stop();
            endT.stop();
            if (pk.open && pk.outcome !== "") pk.lastOutcome = pk.outcome;
            pk.vMessage = String(pk.flow.message || "");
            pk.vActionId = String(pk.flow.actionId || "");
            pk.vApp = "";
            pk.vProgram = pk.programFromMessage(pk.vMessage);
            pk.vFacts = ({});
            var ids = [], src = pk.flow.identities || [];
            for (var i = 0; i < src.length; i++)
                ids.push({ obj: src[i], name: String(src[i].displayName || ""), isGroup: src[i].isGroup === true });
            pk.vIdents = ids;
            pk.attempts = 0;
            pk.busy = false;
            pk.showDetails = false;
            pk.reveal = false;
            pk.outcome = "";
            pk.open = true;
            pass.text = "";
            idleT.interval = pk.flow.idleMs > 0 ? pk.flow.idleMs : pk.idleTimeoutMs;
            idleT.restart();
            infoProc.command = ["python3", pk.io(), "info", pk.vActionId, pk.vMessage];
            infoProc.running = false;
            infoProc.running = true;
            Qt.callLater(pk.focusField);
            if (pk.capsPath === "") findCaps.running = true;
        } else if (pk.open) {
            pk.finish();
        }
    }
    property string vSelName: ""      // snapshot: the card still names the account after the flow has gone
    onSelNameChanged: {
        if (pk.selName === "") return;
        pk.vSelName = pk.selName;
        whoProc.command = ["python3", pk.io(), "who", pk.selName];
        whoProc.running = false;
        whoProc.running = true;
    }

    // pkexec's own message names the program: "… needed to run `/usr/bin/x -y' as the super user"
    function programFromMessage(m) {
        var r = /[`'‘“]([^`'’”]+)['’”]\s+as\b/.exec(String(m));
        return r ? r[1] : "";
    }
    function io() { return Quickshell.shellPath("polkit-io.py"); }
    function focusField() { if (pk.open) pass.forceActiveFocus(); }

    Process {
        id: infoProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var v = JSON.parse(String(this.text));
                    pk.vApp = String(v.app || "");
                    pk.vProgram = String(v.program || "") || pk.programFromMessage(pk.vMessage);
                    pk.vFacts = v;
                } catch (e) {}
            }
        }
    }
    Process {
        id: whoProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var v = JSON.parse(String(this.text));
                    pk.whoName = String(v.name || "");
                    pk.whoReal = String(v.real || "");
                    pk.whoAvatar = String(v.avatar || "");
                } catch (e) {}
            }
        }
    }

    function submit() {
        if (!pk.flow || pk.busy || !pk.needsResponse) return;
        pk.busy = true;
        var v = pass.text;
        pass.text = "";
        pk.flow.submit(v);
    }
    function cancel() { pk.endRequest("cancel"); }
    // why: "cancel" (Esc / Cancel) or "timeout" (idle). Cancels the flow; polkitd answers the app "no".
    function endRequest(why) {
        idleT.stop();
        pass.text = "";
        if (!pk.flow) { pk.outcome = why; pk.finish(); return; }
        pk.outcome = why;
        pk.flow.cancelAuthenticationRequest();
        if (pk.demoFlow) pk.demoFlow = null;      // (a real flow leaves by itself once polkitd hears the cancel)
    }
    function finish() {
        pk.busy = false;
        idleT.stop();
        pass.text = "";                           // the typed text never outlives the request
        if (pk.outcome === "") pk.outcome = "withdrawn";
        pk.lastOutcome = pk.outcome;
        if (pk.outcome === "ok") okT.restart();
        else if (pk.outcome === "timeout" || pk.outcome === "withdrawn") endT.restart();
        else pk.open = false;
    }
    Timer { id: okT; interval: 420; onTriggered: pk.open = false }
    // timed out / withdrawn: the card says so for a moment, then closes
    Timer { id: endT; interval: 1800; onTriggered: pk.open = false }
    // no typing while the sheet asks → time out (UAC-style: an unattended prompt does not wait forever)
    Timer {
        id: idleT
        interval: pk.idleTimeoutMs
        onTriggered: {
            if (pk.busy) { idleT.restart(); return; }          // PAM is still checking: not idle
            if (pk.flow && pk.outcome === "") pk.endRequest("timeout");
        }
    }
    function poke() { if (pk.flow && pk.outcome === "") idleT.restart(); }

    // the flow's own events
    Connections {
        target: pk.flow
        ignoreUnknownSignals: true
        function onAuthenticationFailed() {
            pk.attempts += 1;
            pk.busy = false;
            pk.poke();
            if (!Theme.stillMotion) shake.restart();
            Qt.callLater(pk.focusField);
        }
        function onAuthenticationSucceeded() { pk.outcome = "ok"; pk.busy = false; }
        // polkitd (or the app that asked) gave up without us cancelling = withdrawn
        function onAuthenticationRequestCancelled() { if (pk.outcome === "") pk.outcome = "withdrawn"; }
        function onIsResponseRequiredChanged() {
            if (pk.flow && pk.flow.isResponseRequired) { pk.busy = false; Qt.callLater(pk.focusField); }
        }
        function onIsCompletedChanged() {
            if (pk.flow && pk.flow.isCompleted) {
                if (pk.flow.isSuccessful) pk.outcome = "ok";
                if (pk.demoFlow) { pk.demoFlow = null; }
                if (pk.demoQueue.length > 0) nextDemoT.restart();
            }
        }
    }

    // ── caps lock: the keyboard LED in sysfs (the lock screen's way: a file, no subprocess per second) ──
    property string capsPath: ""
    property bool demoCaps: false
    readonly property bool capsOn: pk.demoCaps || capsFile.text().trim() === "1"
    Process {
        id: findCaps
        command: ["sh", "-c", "ls -1 /sys/class/leds/*capslock/brightness 2>/dev/null | head -1"]
        stdout: StdioCollector { onStreamFinished: pk.capsPath = String(this.text).trim() }
    }
    FileView { id: capsFile; path: pk.capsPath; blockLoading: false; printErrors: false }
    Timer { running: pk.open && pk.capsPath !== ""; interval: 500; repeat: true; onTriggered: capsFile.reload() }

    // ── the stand-in flow (demo / fence) ─────────────────────────────────
    component FakeIdentity: QtObject {
        property string displayName: ""
        property bool isGroup: false
    }
    component FakeFlow: QtObject {
        id: ff
        property string message: ""
        property string iconName: ""
        property string actionId: ""
        property string cookie: "demo"
        property var identities: []
        property var selectedIdentity: null
        property bool isResponseRequired: true
        property string inputPrompt: "Password: "
        property bool responseVisible: false
        property string supplementaryMessage: ""
        property bool supplementaryIsError: false
        property bool isCompleted: false
        property bool isSuccessful: false
        property bool isCancelled: false
        property bool failed: false
        property string secret: "nyxus"
        property string pending: ""
        property int idleMs: 0             // demo "timeout": a short idle limit so the state can be seen
        signal authenticationSucceeded()
        signal authenticationFailed()
        signal authenticationRequestCancelled()
        function submit(v) {
            ff.isResponseRequired = false;
            ff.failed = false;
            ff.supplementaryMessage = "";
            ff.pending = v;
            ff.verifyT.start();
        }
        function cancelAuthenticationRequest() {
            ff.isCancelled = true;
            ff.authenticationRequestCancelled();
            ff.isCompleted = true;
        }
        property Timer verifyT: Timer {
            interval: 900
            onTriggered: {
                if (ff.pending === ff.secret) {
                    ff.isSuccessful = true;
                    ff.authenticationSucceeded();
                    ff.isCompleted = true;
                } else {
                    ff.failed = true;
                    ff.authenticationFailed();
                    ff.isResponseRequired = true;
                }
                ff.pending = "";
            }
        }
    }
    Component { id: fakeFlowC; FakeFlow {} }
    Component { id: fakeIdC; FakeIdentity {} }

    // demos asked for while one is open wait their turn (polkitd queues real requests the same way)
    property var demoQueue: []
    Timer {
        id: nextDemoT
        interval: 250
        onTriggered: {
            if (pk.demoFlow !== null || pk.demoQueue.length === 0) return;
            var q = pk.demoQueue.slice();
            var k = q.shift();
            pk.demoQueue = q;
            pk.startDemo(k);
        }
    }
    function demo(kind) {
        if (pk.demoFlow !== null || pk.realFlow !== null || okT.running || endT.running) {
            var q = pk.demoQueue.slice();
            q.push(kind || "settings");
            pk.demoQueue = q;
            if (pk.demoFlow === null && pk.realFlow === null) nextDemoT.restart();
            return "queued " + (kind || "settings") + " (" + q.length + " waiting)";
        }
        return pk.startDemo(kind);
    }
    function startDemo(kind) {
        var me = Quickshell.env("USER") || "user";
        var ids = [fakeIdC.createObject(pk, { displayName: me })];
        var o = { identities: ids, selectedIdentity: ids[0] };
        if (kind === "pkexec") {
            o.actionId = "org.freedesktop.policykit.exec";
            o.message = "Authentication is needed to run `/usr/bin/pacman -Syu' as the super user";
        } else if (kind === "multi") {
            ids.push(fakeIdC.createObject(pk, { displayName: "root" }));
            o.identities = ids;
            o.actionId = "org.freedesktop.udisks2.filesystem-mount-system";
            o.message = "Authentication is required to mount Samsung T7 (/dev/sdb1)";
        } else if (kind === "otp") {
            o.actionId = "com.nyxus.settings.secure";
            o.message = "Authentication is required to change the firewall and security settings of this machine.";
            o.inputPrompt = "Verification code: ";
            o.responseVisible = true;
        } else if (kind === "timeout") {
            o.actionId = "org.freedesktop.timedate1.set-time";
            o.message = "Authentication is required to set the system time.";
            o.idleMs = 4000;
        } else if (kind === "info") {
            o.actionId = "org.freedesktop.systemd1.manage-units";
            o.message = "Authentication is required to restart 'bluetooth.service'.";
            o.isResponseRequired = false;
            o.supplementaryMessage = "Place your finger on the fingerprint reader";
        } else {
            o.actionId = "com.nyxus.settings.secure";
            o.message = "Authentication is required to change the firewall and security settings of this machine.";
        }
        pk.demoFlow = fakeFlowC.createObject(pk, o);
        return "demo " + (kind || "settings");
    }

    // ── the window ───────────────────────────────────────────────────────
    visible: pk.open || lingerT.running
    Timer { id: lingerT; interval: Theme.durSink + 80 }
    onOpenChanged: if (!pk.open) lingerT.restart()
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: pk.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "nyxus-polkit"
    mask: Region { width: pk.open ? pk.width : 0; height: pk.open ? pk.height : 0 }

    property real _p: pk.open ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: pk.open ? Theme.curveRise : Theme.curveSink } }

    // the secure-desktop dim: everything else steps back while the system asks for a password
    Rectangle {
        anchors.fill: parent
        color: Theme.soften(Theme.void_, 0.74)
        opacity: pk._p
    }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: function (w) { w.accepted = true; } }

    readonly property string titleText: pk.outcome === "ok" ? qsTr("Approved")
        : pk.outcome === "timeout" ? qsTr("Timed out")
        : pk.outcome === "withdrawn" ? qsTr("Request withdrawn")
        : pk.vApp !== "" ? qsTr("Allow %1 to make changes?").arg(pk.vApp)
        : qsTr("Allow this app to make changes?")

    FocusScope {
        id: card
        focus: true
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (1 - pk._p) * Theme.openRisePx
        opacity: pk._p
        width: 520
        height: col.implicitHeight + 2 * Theme.s7 + card.brow
        readonly property int brow: Theme.mxBleed ? Theme.s6 : 0          // T-0218: room for the Board's line, with what asks set into it
        property real shakeX: 0
        transform: Translate { x: card.shakeX }
        Accessible.role: Accessible.Dialog
        Accessible.name: pk.titleText
        Accessible.description: pk.vMessage

        SequentialAnimation {
            id: shake
            NumberAnimation { target: card; property: "shakeX"; to: -14; duration: 50 }
            NumberAnimation { target: card; property: "shakeX"; to: 12; duration: 70 }
            NumberAnimation { target: card; property: "shakeX"; to: -8; duration: 60 }
            NumberAnimation { target: card; property: "shakeX"; to: 5; duration: 60 }
            NumberAnimation { target: card; property: "shakeX"; to: 0; duration: 60 }
        }

        Keys.onEscapePressed: function (ev) { pk.cancel(); ev.accepted = true; }
        Keys.onReturnPressed: function (ev) { pk.submit(); ev.accepted = true; }
        Keys.onEnterPressed: function (ev) { pk.submit(); ev.accepted = true; }
        Keys.onPressed: function (ev) {
            pk.poke();
            if (ev.key === Qt.Key_D && (ev.modifiers & Qt.AltModifier)) { pk.showDetails = !pk.showDetails; ev.accepted = true; }
        }

        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            floorOn: true
            floorAlpha: Theme.floorAlpha
            seam: true
        }
        BoardFrame { anchors.fill: parent; anchors.margins: Theme.s4; capH: 20; title: qsTr("ADMINISTRATOR PERMISSION") }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: { pk.poke(); pk.focusField(); } }

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s7; topMargin: Theme.s7 + card.brow }
            spacing: Theme.s5

            // the ask
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5
                // 12-11 black from the glass: the theme's shield art is gold-ringed; under bleed it is a deep pool chip with a white lock
                Item { visible: Theme.mxBleed; Layout.alignment: Qt.AlignTop
                    Layout.preferredWidth: 36; Layout.preferredHeight: 36
                    readonly property bool asked: pk.outcome !== "ok"
                    LookIcons.Art { id: askArt; visible: askArt.drawn; anchors.fill: parent; size: 36; source: parent.asked ? pk.askIcon : "" }
                    MbPool { visible: !askArt.drawn; anchors.fill: parent; kind: "chip"; radius: 18; reading: false; wear: false }
                    LookIcons.Sign { id: askSign; visible: askSign.drawn && !askArt.drawn; anchors.centerIn: parent; name: parent.asked ? "security-high" : ""; box: Theme.iconSmallMax; ink: Theme.mbW }
                    SetGlyph { mx: Theme.mx; visible: !askArt.drawn && !askSign.drawn; anchors.centerIn: parent; name: pk.outcome === "ok" ? "check" : "lock"; size: Theme.iconSmallMax; color: Theme.mbW }
                }
                LookIcons.Art { id: askArt2; visible: askArt2.drawn; Layout.alignment: Qt.AlignTop; size: Theme.iconRow; source: !Theme.mxBleed && pk.outcome !== "ok" ? pk.askIcon : "" }
                Loader { active: !Theme.mxBleed && !askArt2.drawn; visible: active; Layout.alignment: Qt.AlignTop
                    sourceComponent: SetGlyph { mx: Theme.mx
                        name: pk.outcome === "ok" ? "shieldok" : "shield"
                        accent: Theme.swText
                        size: Theme.iconRow
                        color: pk.outcome === "ok" ? Theme.swOk : Theme.swText
                    } }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    Text {
                        renderType: Theme.textCrisp
                        visible: !Theme.mxBleed          // on the black glass it stands in the frame's line
                        text: qsTr("ADMINISTRATOR PERMISSION")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Font.Medium
                        font.letterSpacing: Theme.trackMicro * 2
                        color: Theme.swWeave
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: pk.titleText
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tTitle
                        font.weight: Font.Light
                        color: Theme.swText
                        wrapMode: Text.WordWrap
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: pk.outcome === "timeout" ? qsTr("Nobody answered for a while, so the request was cancelled. Nothing was changed.")
                            : pk.outcome === "withdrawn" ? qsTr("The app stopped asking. Nothing was changed.")
                            : pk.vMessage
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        color: Theme.swBody
                        wrapMode: Text.WordWrap
                    }
                }
            }

            // what will run
            RoseFace {
                plain: true; asWell: true
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                visible: pk.vProgram !== ""
                radius: Theme.r1
                color: Theme.soften(Theme.void_, 0.45)
                border.width: 1
                border.color: Theme.swSoft(Theme.seamInk, 0.35)
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s4
                    anchors.rightMargin: Theme.s4
                    spacing: Theme.s4
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("RUNS")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.letterSpacing: Theme.trackMicro
                        color: Theme.swLabel
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: pk.vProgram
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tLabel
                        color: Theme.swText
                        elide: Text.ElideMiddle
                    }
                }
            }

            // as whom
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5
                SetAvatar {
                    size: 44
                    source: pk.whoAvatar
                    initials: (pk.whoReal || pk.vSelName || "?").charAt(0).toUpperCase()
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: pk.whoReal !== "" ? pk.whoReal.charAt(0).toUpperCase() + pk.whoReal.slice(1) : pk.vSelName
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tHead
                        font.weight: Font.DemiBold
                        color: Theme.swText
                        elide: Text.ElideRight
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: pk.vSelName + " · " + qsTr("Administrator")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        color: Theme.swLabel
                        elide: Text.ElideRight
                    }
                }
            }
            // more than one account can approve: choose which
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s3
                visible: pk.vIdents.length > 1
                Repeater {
                    model: pk.vIdents
                    delegate: SetButton {
                        required property var modelData
                        small: true
                        text: qsTr("Use %1").arg(modelData.name)
                        checked: pk.selIdent === modelData.obj
                        onClicked: { if (pk.flow) pk.flow.selectedIdentity = modelData.obj; pk.focusField(); }
                    }
                }
            }

            // the password (no context menu: a password is never copied out of this field)
            Item {
                id: fieldBox
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                visible: (pk.needsResponse || pk.busy) && pk.outcome === ""
                RoseFace {
                    asField: true; hot: pass.activeFocus; edgeInkW: 2; edgeInk: pk.attempts > 0 && pass.text === "" && !pk.busy ? Theme.swDanger : pass.activeFocus ? (Theme.mxBleed ? Theme.mbW : Theme.ringInk) : "transparent"
                    anchors.fill: parent
                    radius: Theme.r1
                    color: Theme.soften(Theme.void_, Theme.aBorder)
                    border.width: pass.activeFocus || pk.attempts > 0 ? 2 : 1
                    border.color: pk.attempts > 0 && pass.text === "" && !pk.busy ? Theme.swDanger
                                : pass.activeFocus ? Theme.soften((Theme.mxBleed ? Theme.mbW : Theme.ringInk), Theme.aFocus)
                                : Theme.swSoft(Theme.seamInk, Theme.aStrong)
                }
                Text {
                    renderType: Theme.textCrisp
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.s5
                    anchors.verticalCenter: parent.verticalCenter
                    visible: pass.text === ""
                    textFormat: Text.PlainText
                    text: pk.busy ? qsTr("Checking…") : pk.promptText
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    color: Theme.swLabel
                }
                TextInput {
                    id: pass
                    renderType: Theme.textCrisp
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s5
                    anchors.rightMargin: 40
                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: pk.echoVisible || pk.reveal ? TextInput.Normal : TextInput.Password
                    passwordCharacter: "•"
                    enabled: !pk.busy
                    activeFocusOnTab: true
                    color: Theme.swText
                    selectionColor: Theme.soften((Theme.mxBleed ? Theme.mbW : Theme.iceInk), 0.45)
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    font.letterSpacing: echoMode === TextInput.Password ? 2 : 0
                    clip: true
                    Accessible.role: Accessible.EditableText
                    Accessible.name: pk.promptText
                    Accessible.passwordEdit: echoMode === TextInput.Password
                    onAccepted: pk.submit()
                    onTextChanged: pk.poke()
                    // Alt+D must not type a "d" into the password; a password is never copied or cut out
                    // of this field, even while it is shown
                    Keys.onPressed: function (ev) {
                        if (ev.key === Qt.Key_D && (ev.modifiers & Qt.AltModifier)) { pk.showDetails = !pk.showDetails; ev.accepted = true; }
                        else if (ev.matches(StandardKey.Copy) || ev.matches(StandardKey.Cut)) ev.accepted = true;
                    }
                }
                // show / hide the typed password (mouse, or Tab to it and Space / Enter)
                Item {
                    id: eyeTog
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 40
                    height: 40
                    visible: !pk.echoVisible
                    activeFocusOnTab: true
                    Keys.onSpacePressed: function (ev) { pk.reveal = !pk.reveal; ev.accepted = true; }
                    Keys.onReturnPressed: function (ev) { pk.reveal = !pk.reveal; ev.accepted = true; }
                    Keys.onEnterPressed: function (ev) { pk.reveal = !pk.reveal; ev.accepted = true; }
                    SmoothRect {
                        anchors.fill: parent
                        anchors.margins: Theme.s2
                        radius: Theme.r1
                        color: "transparent"
                        border.width: eyeTog.activeFocus ? Theme.focusW : 0
                        border.color: Theme.copper
                    }
                    SetGlyph { mx: Theme.mx
                        anchors.centerIn: parent
                        name: pk.reveal ? "eye-off" : "eye"
                        size: Theme.iconMenu
                        color: eyeHov.hovered ? Theme.swBase : Theme.swLabel
                    }
                    HoverHandler { id: eyeHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { pk.reveal = !pk.reveal; pk.focusField(); } }
                    Accessible.role: Accessible.Button
                    Accessible.name: pk.reveal ? qsTr("Hide password") : qsTr("Show password")
                }
            }

            // the lines under the field: caps lock, the wrong password, PAM's own words
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                visible: pk.outcome === "" && (pk.capsOn || pk.attempts > 0 || pk.pamMsg !== "")
                RowLayout {
                    visible: pk.capsOn && !pk.echoVisible
                    spacing: Theme.s3
                    SetGlyph { mx: Theme.mx; name: "keyboard"; size: Theme.iconMenu; color: Theme.swWarn }
                    Text { renderType: Theme.textCrisp; text: qsTr("Caps Lock is on"); font.family: Theme.fUi; font.pixelSize: Theme.tLabel; color: Theme.swWarn }
                }
                RowLayout {
                    visible: pk.attempts > 0
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    SetGlyph { mx: Theme.mx; name: "x-circle"; size: Theme.iconMenu; color: Theme.swDanger }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: (pk.attempts === 1 ? qsTr("That password is not right. Try again.")
                                                 : qsTr("That password is not right (%1 tries).").arg(pk.attempts))
                              + (pk.attempts >= 3 ? " " + qsTr("Too many wrong tries can lock the account for a few minutes.") : "")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        color: Theme.swDanger
                        wrapMode: Text.WordWrap
                    }
                }
                RowLayout {
                    visible: pk.pamMsg !== ""
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    SetGlyph { mx: Theme.mx; name: pk.pamErr ? "x-circle" : "info"; size: Theme.iconMenu; color: pk.pamErr ? Theme.swDanger : Theme.swBody }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: pk.pamMsg
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        color: pk.pamErr ? Theme.swDanger : Theme.swBody
                        wrapMode: Text.WordWrap
                    }
                }
            }

            // details
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                visible: pk.showDetails
                Repeater {
                    model: {
                        var f = pk.vFacts || {}, a = f.action || {}, r = f.requester || {};
                        var rows = [[qsTr("Action"), pk.vActionId]];
                        if (a.description) rows.push([qsTr("What it is"), a.description]);
                        if (r.command_line) rows.push([qsTr("Program"), r.command_line]);
                        else if (a.exec_path) rows.push([qsTr("Program"), a.exec_path]);
                        if (r.parent_name) rows.push([qsTr("Requested by"), r.parent_name + "  (pid " + r.parent_pid + ")"]);
                        if (a.vendor) rows.push([qsTr("Vendor"), a.vendor]);
                        if (a.policy_file) rows.push([qsTr("Policy"), a.policy_file]);
                        return rows;
                    }
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Text {
                            renderType: Theme.textCrisp
                            Layout.preferredWidth: 110
                            textFormat: Text.PlainText
                            text: modelData[0]
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            color: Theme.swLabel
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: modelData[1]
                            font.family: modelData[0] === qsTr("Program") || modelData[0] === qsTr("Action") ? Theme.fNum : Theme.fUi
                            font.pixelSize: Theme.tLabel
                            color: Theme.swBody
                            wrapMode: Text.WrapAnywhere
                            textFormat: Text.PlainText
                        }
                    }
                }
            }

            // the buttons (gone once the request has an answer)
            RowLayout {
                visible: pk.outcome === ""
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                spacing: Theme.s4
                Item {
                    id: detTog
                    Layout.preferredHeight: 32
                    Layout.preferredWidth: detRow.implicitWidth + Theme.s4
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: pk.showDetails ? qsTr("Hide details") : qsTr("Show details")
                    Keys.onSpacePressed: function (ev) { pk.showDetails = !pk.showDetails; ev.accepted = true; }
                    Keys.onReturnPressed: function (ev) { pk.showDetails = !pk.showDetails; ev.accepted = true; }
                    Keys.onEnterPressed: function (ev) { pk.showDetails = !pk.showDetails; ev.accepted = true; }
                    SmoothRect {
                        anchors.fill: parent
                        radius: Theme.r1
                        color: "transparent"
                        border.width: detTog.activeFocus ? Theme.focusW : 0
                        border.color: Theme.swWeave
                    }
                    RowLayout {
                        id: detRow
                        anchors.centerIn: parent
                        spacing: Theme.s2
                        SetGlyph { mx: Theme.mx; name: pk.showDetails ? "chevu" : "right"; size: 12; color: Theme.swBody }
                        Text {
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: pk.showDetails ? qsTr("Hide details") : qsTr("Show details")
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            color: detHov.hovered ? Theme.swText : Theme.swBody
                        }
                    }
                    HoverHandler { id: detHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: pk.showDetails = !pk.showDetails }
                }
                Item { Layout.fillWidth: true }
                SetButton {
                    text: qsTr("Cancel")
                    onClicked: pk.cancel()
                }
                SetButton {
                    text: qsTr("Authenticate")
                    busy: pk.busy
                    busyText: qsTr("Checking…")
                    doneText: qsTr("Authenticate")     // SetButton shows doneText after busy: a FAILED try must not read "Approved"
                    enabled: pk.needsResponse || pk.busy
                    onClicked: pk.submit()
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                visible: pk.outcome === ""
                text: qsTr("ENTER AUTHENTICATE · ESC CANCEL · ALT+D DETAILS")
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.letterSpacing: Theme.trackMicro
                color: Theme.swLabel
            }
        }
    }

    IpcHandler {
        target: "polkit"
        // registered | unregistered | starting | off  [+ fallback] [+ active:<action> attempts=N]
        function state(): string { return pk.stateLine(); }
        // the switch moved to scripts/nyxus-polkit-agent-start (own process + watchdog; --stock = undo)
        function takeover(): string { return "moved: run nyxus-polkit-agent-start (the prompt runs in its own process)"; }
        function release(): string { return "moved: run nyxus-polkit-agent-start --stock"; }
        // m-19: harness verbs draw a real-looking password sheet on demand, so they answer only when
        // Settings > About > Developer options is on (settings key developer_mode, off on a normal install).
        function demo(kind: string): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; return pk.demo(kind); }
        function demoCaps(on: string): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; pk.demoCaps = on === "on"; return pk.demoCaps ? "caps on" : "caps off"; }
        function details(): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; pk.showDetails = !pk.showDetails; return pk.showDetails ? "shown" : "hidden"; }
        function dismiss(): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; pk.cancel(); return "dismissed"; }
        // demo only: the asking app gives up (polkitd cancels the request) = the "withdrawn" state
        function withdraw(): string {
            if (!pk.demoFlow) return "no demo request";
            pk.demoFlow.cancelAuthenticationRequest();
            return "withdrawn";
        }
    }
}
