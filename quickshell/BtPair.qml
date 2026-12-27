// Nyxus Suxyn — BLUETOOTH PAIRING SHEET (audit B2, 2026-12-02).
//
// Until now the shell had no Bluetooth agent: a device that needs "does 123456 match?" or a PIN
// simply failed, or blueman's stock window popped up. This is the sheet, plus the agent behind it:
// bt-agent.py registers with BlueZ as org.bluez.Agent1 (default agent, capability KeyboardDisplay)
// and talks to this file in JSON lines over its stdin/stdout. Each BlueZ question is held (the D-Bus
// reply waits) until the person answers here, or BlueZ's own timeout runs out (-> Rejected).
//
// What the sheet shows (the Windows "Add a device" / macOS pairing sheets):
//   confirm          "Pair with this device?  Does 123456 match the code on it?"      Pair / Cancel
//   pin              legacy PIN entry (1-16 characters; the usual 0000 / 1234 hint)    Pair / Cancel
//   passkey          6-digit entry, one cell per digit                                  Pair / Cancel
//   authorize        "This device wants to pair"                                       Allow / Deny
//   service          "This device wants to use <audio playback>"                       Allow / Deny
//   display_passkey  "Type this code on this device" - digits light up as typed         Close
//   display_pin      "Enter this PIN on this device"                                    Close
//   and the end states: paired / allowed, denied, timed out, cancelled by the device.
// A device picks its own name, and anybody in radio range can be a device. So the name NEVER stands inside one of our
// sentences (T-0143): it stands alone in the DEVICE row, in a box it cannot paint out of, beside the real address.
// Keyboard: Enter = the primary button, Esc = Cancel/Deny, digits type into the cells, Backspace.
// A countdown bar shows how long BlueZ will wait. Several requests queue; the sheet says "1 of 2".
//
// SWITCH (main applies, the owner present): the setting `bt_pair_agent`. Off = nothing runs, BlueZ has no
// Nyxus agent. ON is the default: a key that is not in the file reads as on (see `wanted`).
//   qs ipc call btpair enable | disable | state          scripts/nyxus-btpair-switch on|off|state wraps it
// The process only starts when the machine has a Bluetooth adapter (or NYXUS_BT_AGENT_BUS is set, for
// tests: then it talks to that PRIVATE bus and never to the real one).
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: bp

    // ── the switch ───────────────────────────────────────────────────────
    // ON unless the person switched it off. F-D3-03 / PRP-0073 (T-0049): the fallback was `false` and a timer
    // WROTE `true` once, at the start of a shell whose settings file held nothing but its schema version.
    // "Reset all settings" takes the key out again while that timer has already run, so the prompt went
    // off and stayed off (also at the next start, once any other setting was in the file): pairing a device
    // that shows a code then failed with no sign of why. A default is what an absent key reads as, so
    // nothing has to be written and no reset can lose it. Off is only ever the stored `false`.
    // (`loaded` first: until the file has been read an absent key and a stored `false` look the same, and the
    // agent must not start for a moment on a machine where it is switched off.)
    readonly property bool wanted: SettingsStore.loaded && SettingsStore.boolValue("bt_pair_agent", true)
    readonly property string testBus: Quickshell.env("NYXUS_BT_AGENT_BUS") || ""
    readonly property bool hasBt: bp.testBus !== "" || Sys.btAdapter !== null
    readonly property bool agentUp: bp.wanted && bp.hasBt
    property bool agentRegistered: false
    property bool bluezUp: false

    function agentPath() { return Quickshell.shellPath("bt-agent.py"); }
    function send(o) { if (proc.running) proc.write(JSON.stringify(o) + "\n"); }
    function stateLine() {
        if (!bp.wanted) return "off";
        if (!bp.hasBt) return "on no-adapter";
        if (!proc.running) return "on starting";
        return "on " + (bp.agentRegistered ? "registered" : (bp.bluezUp ? "unregistered" : "waiting-for-bluez"))
             + (bp.reqs.length > 0 ? " open:" + bp.reqs.length : "");
    }

    Process {
        id: proc
        command: ["python3", "-u", bp.agentPath()]
        running: bp.agentUp
        stdinEnabled: true
        stdout: SplitParser { onRead: function (line) { bp.onLine(String(line)); } }
        stderr: SplitParser { onRead: function (line) { console.warn("[BtPair] " + line); } }
        onRunningChanged: {
            if (!proc.running) {
                bp.agentRegistered = false;
                bp.bluezUp = false;
                bp.reqs = [];
                if (bp.agentUp) respawn.restart();
            }
        }
    }
    // a crashed agent comes back (backoff), a switched-off one stays off
    Timer { id: respawn; interval: 5000; onTriggered: if (bp.agentUp && !proc.running) proc.running = true }

    // ── the requests ─────────────────────────────────────────────────────
    property var reqs: []                 // [{ id, kind, name, address, icon, code, service, serviceName, entered,
                                          //    timeout, t0, result, ... }] oldest first
    property real nowMs: Date.now()
    readonly property var cur: bp.reqs.length > 0 ? bp.reqs[0] : null
    readonly property bool open: bp.cur !== null
    property string typed: ""             // the PIN / passkey being entered
    property string entryError: ""
    property bool demo: false

    // new objects each time: `cur` must change identity or the card's bindings never see the new value
    function touch() { bp.reqs = bp.reqs.map(function (r) { return Object.assign({}, r); }); }
    function find(id) {
        for (var i = 0; i < bp.reqs.length; i++) if (bp.reqs[i].id === id) return bp.reqs[i];
        return null;
    }
    function onLine(line) {
        var e;
        try { e = JSON.parse(line); } catch (x) { return; }
        if (e.ev === "status") {
            bp.agentRegistered = e.registered === true;
            bp.bluezUp = e.bluez === true;
        } else if (e.ev === "request") {
            e.t0 = Date.now();
            e.result = "";
            e.entered = e.entered || 0;
            e.endAt = 0;
            e.serviceName = e.service_name || "";
            e.name = bp.oneLine(e.name);
            var list = bp.reqs.slice();
            list.push(e);
            bp.reqs = list;
            if (list.length === 1) bp.resetEntry();
        } else if (e.ev === "progress") {
            var p = bp.find(e.id);
            if (p) { p.entered = e.entered; bp.touch(); }
        } else if (e.ev === "done") {
            bp.finishReq(e.id, e.result);
        } else if (e.ev === "cancel") {
            var c = bp.find(e.id);
            if (c && c.result === "") { c.result = "cancelled"; bp.touch(); }
        } else if (e.ev === "released") {
            bp.agentRegistered = false;
        }
    }
    // The agent hands over a cleaned name (clean_name in bt-agent.py). This is the second wall, for a name that got
    // past it: no controls, no line breaks, no direction marks, nothing invisible, no endless text. "" = no name.
    function oneLine(t) {
        var s = String(t || "").replace(/(?:[\u0000-\u0020\u007f-\u00a0\u00ad\u034f\u061c\u115f\u1160\u180b-\u180f\u2000-\u200b\u200e\u200f\u2028-\u202f\u205f-\u206f\u2800\u3000\u3164\ufeff\uffa0\ufff0-\ufffb]|\ud80d[\udc41\udc42]|\udb40[\udc00-\udfff])+/g, " ").trim();
        if (!/[^\s\u200c\u200d]/.test(s)) return "";
        // whole characters: a flag, or one character (two halves above U+FFFF) with its accents, skin tone and joined emoji
        var c = s.match(/(?:\ud83c[\udde6-\uddff]){2}|(?:[\ud800-\udbff][\udc00-\udfff]|[^])(?:[\u0300-\u036f\u0483-\u0489\u1ab0-\u1aff\u1dc0-\u1dff\u20d0-\u20ff\ufe00-\ufe0f]|\ud83c[\udffb-\udfff]|\u200d(?:[\ud800-\udbff][\udc00-\udfff]|[^]))*/g);
        return c.length > 60 ? c.slice(0, 59).join("").trim() + "…" : s;
    }
    function resetEntry() { bp.typed = ""; bp.entryError = ""; Qt.callLater(bp.focusEntry); focusT.restart(); }
    // the window maps a moment after the request arrives: ask for the keys again once it has
    Timer { id: focusT; interval: 160; onTriggered: bp.focusEntry() }
    function focusEntry() {
        if (!bp.open) return;
        if (entry.visible) entry.forceActiveFocus(); else card.forceActiveFocus();
    }
    function finishReq(id, result) {
        var r = bp.find(id);
        if (!r) return;
        if (r.result === "dismissed") { r.endAt = 1; bp.touch(); endT.restart(); return; }      // our own Close
        if (r.result === "cancelled" && result === "cancelled") { /* keep: the card says why */ }
        else r.result = result;
        r.endAt = Date.now();
        bp.touch();
        endT.restart();
    }
    // a finished request lingers so the answer is SEEN, then the next one comes up
    Timer {
        id: endT
        interval: 250
        repeat: true
        onTriggered: {
            var keep = [], now = Date.now(), changed = false;
            for (var i = 0; i < bp.reqs.length; i++) {
                var r = bp.reqs[i];
                var hold = r.result === "accepted" ? 900 : r.result === "paired" ? 1600 : r.result === "rejected" ? 600 : 3200;
                if (r.endAt && now - r.endAt > hold) { changed = true; continue; }
                keep.push(r);
            }
            if (changed) { bp.reqs = keep; bp.resetEntry(); }
            var any = false;
            for (var j = 0; j < keep.length; j++) if (keep[j].endAt) any = true;
            if (!any) endT.stop();
        }
    }
    Timer { interval: 250; repeat: true; running: bp.open; onTriggered: bp.nowMs = Date.now() }

    // ── derived, for the card ────────────────────────────────────────────
    readonly property string kind: bp.cur ? bp.cur.kind : ""
    readonly property string dev: bp.cur ? bp.cur.name : ""          // the stranger's words: for the DEVICE row only
    readonly property string res: bp.cur ? bp.cur.result : ""
    readonly property bool live: bp.cur !== null && bp.res === ""
    readonly property bool isDisplay: bp.kind === "display_passkey" || bp.kind === "display_pin"
    readonly property bool isEntry: bp.kind === "pin" || bp.kind === "passkey"
    readonly property bool isAllow: bp.kind === "authorize" || bp.kind === "service"
    readonly property real secsLeft: bp.cur ? Math.max(0, bp.cur.timeout - (bp.nowMs - bp.cur.t0) / 1000) : 0
    readonly property real frac: bp.cur && bp.cur.timeout > 0 ? bp.secsLeft / bp.cur.timeout : 0
    readonly property string glyph: {
        var i = bp.cur ? String(bp.cur.icon || "") : "";
        if (i.indexOf("headphone") >= 0 || i.indexOf("headset") >= 0) return "headphones";
        if (i.indexOf("keyboard") >= 0) return "keyboard";
        if (i.indexOf("mouse") >= 0) return "mouse";
        if (i.indexOf("phone") >= 0) return "phone";
        if (i.indexOf("audio") >= 0 || i.indexOf("speaker") >= 0) return "speaker";
        return "bt";                  // SetGlyph has no "bluetooth": it drew a gear (S04-02)
    }
    readonly property string eyebrow: bp.isAllow && bp.kind === "service" ? qsTr("BLUETOOTH · ACCESS")
        : bp.isAllow ? qsTr("BLUETOOTH · PAIRING REQUEST") : qsTr("BLUETOOTH · PAIRING")
    readonly property string titleText: {
        if (bp.res === "paired") return qsTr("This device is paired");
        if (bp.res === "accepted") return bp.isAllow ? qsTr("Allowed") : qsTr("Pairing with this device…");
        if (bp.res === "rejected") return bp.isAllow ? qsTr("Denied") : qsTr("Pairing cancelled");
        if (bp.res === "timeout") return qsTr("No answer — timed out");
        if (bp.res === "cancelled") return qsTr("This device stopped pairing");
        if (bp.res === "replaced") return qsTr("Pairing continues…");
        switch (bp.kind) {
        case "confirm": return qsTr("Pair with this device?");
        case "pin": return qsTr("Enter the PIN for this device");
        case "passkey": return qsTr("Enter the passkey for this device");
        case "authorize": return qsTr("This device wants to pair");
        case "service": return qsTr("This device wants to use %1").arg(bp.cur && bp.cur.serviceName !== "" ? bp.cur.serviceName : qsTr("a Bluetooth service"));
        case "display_passkey": return qsTr("Type this code on this device");
        case "display_pin": return qsTr("Enter this PIN on this device");
        }
        return "";
    }
    readonly property string bodyText: {
        if (bp.res === "timeout") return qsTr("No answer came in time, so nothing was paired. Start pairing again on the device.");
        if (bp.res === "cancelled") return qsTr("Nothing was paired. Start again from the device or from Settings › Bluetooth.");
        if (bp.res === "rejected") return bp.isAllow ? qsTr("This device was not allowed.") : qsTr("Nothing was paired.");
        if (bp.res === "accepted") return qsTr("Finishing up with the device.");
        if (bp.res === "paired") return qsTr("It is ready to use and will reconnect by itself.");
        switch (bp.kind) {
        case "confirm": return qsTr("Does this code match the one shown on this device? Only pair if it does.");
        case "pin": return qsTr("Type the PIN printed on the device or in its manual. Older devices often use 0000 or 1234.");
        case "passkey": return qsTr("Type the 6-digit code that this device is showing.");
        case "authorize": return qsTr("Allow this device to pair with this computer? Only say yes if you just started pairing from it.");
        case "service": return qsTr("Allow it to connect? You can change this later in Settings › Bluetooth.");
        case "display_passkey": return qsTr("Type these digits on its keyboard, then press Enter on it.");
        case "display_pin": return qsTr("Type this PIN on the device, then confirm there.");
        }
        return "";
    }

    // ── answers ──────────────────────────────────────────────────────────
    function accept() {
        if (!bp.live || !bp.cur) return;
        var k = bp.kind;
        if (k === "confirm" || bp.isAllow) { bp.send({ cmd: "accept", id: bp.cur.id }); return; }
        if (k === "pin") {
            if (bp.typed.length < 1) { bp.entryError = qsTr("Type the PIN first."); return; }
            bp.send({ cmd: "pin", id: bp.cur.id, value: bp.typed });
        } else if (k === "passkey") {
            if (bp.typed.length !== 6) { bp.entryError = qsTr("A passkey is exactly 6 digits."); return; }
            bp.send({ cmd: "passkey", id: bp.cur.id, value: parseInt(bp.typed, 10) });
        } else if (bp.isDisplay) bp.dismiss();
    }
    function reject() {
        if (!bp.cur) return;
        if (!bp.live) { bp.skip(); return; }
        if (bp.isDisplay) { bp.dismiss(); return; }
        bp.send({ cmd: "reject", id: bp.cur.id });
    }
    function dismiss() {
        if (!bp.cur) return;
        bp.send({ cmd: "dismiss", id: bp.cur.id });
        bp.cur.result = "dismissed";
        bp.skip();
    }
    // close a finished card now (Esc / Close on the end states)
    function skip() {
        if (!bp.cur) return;
        bp.cur.endAt = 1;
        bp.touch();
        endT.restart();
    }

    // ── the window ───────────────────────────────────────────────────────
    visible: bp.open || lingerT.running
    Timer { id: lingerT; interval: Theme.durSink + 80 }
    onOpenChanged: { if (!bp.open) lingerT.restart(); }
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: bp.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "nyxus-btpair"
    mask: Region { width: bp.open ? bp.width : 0; height: bp.open ? bp.height : 0 }

    property real _p: bp.open ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: bp.open ? Theme.curveRise : Theme.curveSink } }

    Rectangle {
        anchors.fill: parent
        color: Theme.soften(Theme.void_, 0.62)
        opacity: bp._p
    }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: function (w) { w.accepted = true; } }

    FocusScope {
        id: card
        focus: true
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (1 - bp._p) * Theme.openRisePx
        opacity: bp._p
        width: 500
        height: col.height + 2 * Theme.s7
        Accessible.role: Accessible.Dialog
        Accessible.name: bp.titleText
        Accessible.description: bp.bodyText

        Keys.onEscapePressed: function (ev) { bp.reject(); ev.accepted = true; }
        Keys.onReturnPressed: function (ev) { if (bp.live) bp.accept(); else bp.skip(); ev.accepted = true; }
        Keys.onEnterPressed: function (ev) { if (bp.live) bp.accept(); else bp.skip(); ev.accepted = true; }
        Keys.onPressed: function (ev) {
            // digits typed anywhere on an entry sheet go to the cells
            if (bp.live && bp.isEntry && ev.text !== "" && !(ev.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
                bp.typeChar(ev.text);
                ev.accepted = true;
            } else if (bp.live && bp.isEntry && ev.key === Qt.Key_Backspace) {
                bp.typed = bp.typed.slice(0, -1);
                ev.accepted = true;
            } else if (bp.live && bp.kind === "confirm" && (ev.key === Qt.Key_Y)) { bp.accept(); ev.accepted = true; }
            else if (bp.live && bp.kind === "confirm" && (ev.key === Qt.Key_N)) { bp.reject(); ev.accepted = true; }
        }

        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            floorOn: true
            floorAlpha: Theme.floorAlpha
            seam: true
        }
        BoardFrame { anchors.fill: parent; anchors.margins: Theme.s4; pool: false }          // T-0218: the sheet's one wine line, inside its edge
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: bp.focusEntry() }

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s7 }
            spacing: Theme.s5
            // never past the screen: on a very low one the words at the top give way, not the code or the buttons
            height: Math.min(implicitHeight, bp.height - 2 * Theme.s7 - 2 * Theme.s5)

            RowLayout {
                Layout.fillWidth: true
                Layout.minimumHeight: 0
                clip: height < implicitHeight
                spacing: Theme.s5
                SetGlyph { mx: Theme.mx
                    Layout.alignment: Qt.AlignTop
                    name: bp.res === "accepted" || bp.res === "paired" ? "check" : bp.glyph
                    size: Theme.iconRow
                    color: bp.res === "accepted" || bp.res === "paired" ? Theme.okMi : (bp.res === "timeout" || bp.res === "rejected" || bp.res === "cancelled") ? Theme.swWarn : Theme.swBase
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    Text {
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: bp.eyebrow + (bp.reqs.length > 1 ? "  ·  1 / " + bp.reqs.length : "")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Font.Medium
                        font.letterSpacing: Theme.trackMicro * 2
                        // btpair-light-1213: under the black look the eyebrow is a hint in white light, not warm graphite
                        color: Theme.mxBleed ? Theme.mbT3 : Theme.weave
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: bp.titleText
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tTitle
                        font.weight: Font.Light
                        color: Theme.swText
                        wrapMode: Text.Wrap
                        maximumLineCount: 6
                        elide: Text.ElideRight
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: bp.bodyText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        color: Theme.swBody
                        wrapMode: Text.Wrap
                        maximumLineCount: 6
                        elide: Text.ElideRight
                    }
                }
            }

            // the device line: who is asking, from where
            RoseFace {
                plain: true; asWell: true
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                radius: Theme.r1
                color: Theme.soften(Theme.void_, 0.45)
                border.width: 1
                border.color: Theme.soften(Theme.seamInk, 0.35)
                visible: bp.cur !== null
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s4
                    anchors.rightMargin: Theme.s4
                    spacing: Theme.s4
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("DEVICE")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.letterSpacing: Theme.trackMicro
                        color: Theme.swLabel
                    }
                    // the name it gives itself: one line in a box of its own. Tall letters and piled accents end at the
                    // box, and nothing outside it is laid out from what the name measures.
                    Item {
                        id: nameBox
                        objectName: "btpair-name"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.topMargin: 1
                        Layout.bottomMargin: 1
                        clip: true
                        Text {
                            renderType: Theme.textCrisp
                            width: parent.width
                            y: Math.ceil((parent.height - height) / 2)          // on a whole pixel, level with its label
                            horizontalAlignment: Text.AlignLeft
                            textFormat: Text.PlainText
                            text: bp.dev !== "" ? bp.dev : qsTr("No name")
                            maximumLineCount: 1
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            color: bp.dev !== "" ? Theme.swText : Theme.swHint
                            elide: Text.ElideRight
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: bp.cur ? bp.cur.address : ""
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tLabel
                        color: Theme.swLabel
                    }
                }
            }

            // the digits: the code to compare / type, or the cells being typed into
            Item {
                id: digits
                Layout.fillWidth: true
                Layout.preferredHeight: 64
                visible: bp.live && (bp.kind === "confirm" || bp.kind === "display_passkey" || bp.kind === "display_pin" || bp.kind === "passkey")
                readonly property string shown: bp.kind === "passkey" ? bp.typed : (bp.cur && bp.cur.code ? String(bp.cur.code) : "")
                readonly property int n: bp.kind === "display_pin" ? Math.max(shown.length, 4) : 6
                Row {
                    anchors.centerIn: parent
                    spacing: Theme.s3
                    Repeater {
                        model: digits.n
                        delegate: RoseFace {
                            plain: true; asField: true; on: done; edgeInk: caret ? Theme.ringInk : "transparent"; edgeInkW: 2
                            id: cell
                            required property int index
                            readonly property bool filled: index < digits.shown.length
                            readonly property bool done: bp.kind === "display_passkey" && bp.cur && index < bp.cur.entered
                            readonly property bool caret: bp.kind === "passkey" && index === digits.shown.length
                            width: 54
                            height: 64
                            radius: Theme.r1
                            color: done ? Theme.soften(Theme.weave, 0.22) : Theme.soften(Theme.void_, Theme.aBorder)
                            border.width: caret ? 2 : 1
                            border.color: caret ? Theme.soften(Theme.ringInk, Theme.aFocus)
                                        : done ? Theme.weave : Theme.soften(Theme.seamInk, Theme.aStrong)
                            Text {
                                anchors.centerIn: parent
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: cell.filled ? digits.shown.charAt(cell.index) : ""
                                font.family: Theme.fUi; font.features: ({ "tnum": 1 })
                                font.pixelSize: 32
                                font.weight: Font.Light
                                color: cell.done ? Theme.weave : Theme.swText
                            }
                        }
                    }
                }
            }
            // typed-progress line for the type-it-on-the-keyboard sheet
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                visible: bp.live && bp.kind === "display_passkey"
                textFormat: Text.PlainText
                text: bp.cur ? (bp.cur.entered >= 6 ? qsTr("All 6 digits typed — press Enter on the device")
                                                    : qsTr("%1 of 6 typed").arg(bp.cur.entered)) : ""
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                color: bp.cur && bp.cur.entered >= 6 ? Theme.okMi : Theme.swBody
            }

            // legacy PIN: any 1-16 characters
            Item {
                id: pinBox
                Layout.fillWidth: true
                Layout.preferredHeight: bp.kind === "pin" ? 40 : 0
                visible: bp.live && bp.isEntry          // the passkey cells are fed by this same (invisible-height) field
                RoseFace {
                    asField: true; hot: entry.activeFocus; edgeInkW: 2; edgeInk: bp.entryError !== "" ? Theme.dangerMi : entry.activeFocus ? Theme.ringInk : "transparent"
                    visible: bp.kind === "pin"
                    anchors.fill: parent
                    radius: Theme.r1
                    color: Theme.soften(Theme.void_, Theme.aBorder)
                    border.width: entry.activeFocus ? 2 : 1
                    border.color: bp.entryError !== "" ? Theme.dangerMi
                                : entry.activeFocus ? Theme.soften(Theme.ringInk, Theme.aFocus)
                                : Theme.soften(Theme.seamInk, Theme.aStrong)
                }
                Text {
                    renderType: Theme.textCrisp
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.s5
                    anchors.verticalCenter: parent.verticalCenter
                    visible: entry.text === "" && bp.kind === "pin"
                    text: qsTr("PIN (1–16 characters)")
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    color: Theme.swLabel
                }
                TextInput {
                    id: entry
                    renderType: Theme.textCrisp
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s5
                    anchors.rightMargin: Theme.s5
                    verticalAlignment: TextInput.AlignVCenter
                    maximumLength: bp.kind === "passkey" ? 6 : 16
                    validator: RegularExpressionValidator { regularExpression: bp.kind === "passkey" ? /[0-9]*/ : /.*/ }
                    opacity: bp.kind === "pin" ? 1 : 0
                    color: Theme.swText
                    selectionColor: Theme.soften(Theme.iceInk, 0.45)
                    font.family: Theme.fUi; font.features: ({ "tnum": 1 })
                    font.pixelSize: Theme.tBody
                    font.letterSpacing: 2
                    clip: true
                    activeFocusOnTab: true
                    text: bp.typed
                    onTextChanged: if (bp.typed !== text) { bp.typed = text; bp.entryError = ""; }
                    Accessible.role: Accessible.EditableText
                    Accessible.name: qsTr("PIN")
                    onAccepted: bp.accept()
                    Keys.onEscapePressed: function (ev) { bp.reject(); ev.accepted = true; }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                visible: bp.entryError !== "" && bp.live
                SetGlyph { mx: Theme.mx; name: "x-circle"; size: Theme.iconMenu; color: Theme.dangerMi }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: bp.entryError
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                    color: Theme.dangerMi
                    wrapMode: Text.WordWrap
                }
            }

            // BlueZ's own patience: the bar shrinks, the last 10 s go warm
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                visible: bp.live && !bp.isDisplay
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 3
                    radius: 1.5
                    color: Theme.mxBleed ? Theme.mbTrk : Theme.soften(Theme.seamInk, 0.25)
                    Rectangle {
                        height: parent.height
                        radius: 1.5
                        width: parent.width * bp.frac
                        // the time left is white light on the track; the last ten seconds run hot
                        color: bp.secsLeft <= 10 ? Theme.swWarn : Theme.mxBleed ? Theme.mbW : Theme.weave
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    textFormat: Text.PlainText
                    text: qsTr("Answer within %1 s").arg(Math.ceil(bp.secsLeft))
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.letterSpacing: Theme.trackMicro
                    color: bp.secsLeft <= 10 ? Theme.swWarn : Theme.swLabel
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                spacing: Theme.s4
                Item { Layout.fillWidth: true }
                SetButton {
                    text: !bp.live ? qsTr("Close")
                        : bp.isDisplay ? qsTr("Close")
                        : bp.isAllow ? qsTr("Deny") : qsTr("Cancel")
                    onClicked: bp.reject()
                }
                SetButton {
                    visible: bp.live && !bp.isDisplay
                    primary: true
                    text: bp.kind === "confirm" ? qsTr("Pair") : bp.isAllow ? qsTr("Allow") : qsTr("Pair")
                    onClicked: bp.accept()
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: !bp.live ? qsTr("ENTER OR ESC CLOSE")
                    : bp.isDisplay ? qsTr("ESC CLOSE")
                    : bp.isEntry ? qsTr("TYPE THE CODE · ENTER PAIR · ESC CANCEL")
                    : bp.kind === "confirm" ? qsTr("ENTER OR Y PAIR · ESC OR N CANCEL")
                    : qsTr("ENTER ALLOW · ESC DENY")
                wrapMode: Text.Wrap          // at the largest text the longest hint is wider than the card
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.letterSpacing: Theme.trackMicro
                color: Theme.swLabel
            }
        }
    }

    function typeChar(t) {
        if (bp.kind === "passkey") {
            if (/^[0-9]$/.test(t) && bp.typed.length < 6) { bp.typed += t; bp.entryError = ""; }
        } else if (bp.kind === "pin") {
            if (bp.typed.length < 16 && t.length === 1 && t >= " ") { bp.typed += t; bp.entryError = ""; }
        }
    }

    IpcHandler {
        target: "btpair"
        // off | on no-adapter | on starting | on waiting-for-bluez | on registered [open:N] | on unregistered
        function state(): string { return bp.stateLine(); }
        function enable(): string { SettingsStore.setValue("bt_pair_agent", true); return "on"; }
        function disable(): string { SettingsStore.setValue("bt_pair_agent", false); return "off"; }
        // what the card shows now: kind|result|typed — the fence reads this, a person never needs to
        function sheet(): string { return bp.cur ? bp.kind + "|" + bp.res + "|" + bp.typed + "|" + bp.cur.entered : "closed"; }
    }
}
