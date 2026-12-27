// LockQuick.qml - the two OPTIONAL ways past the lock screen: a PIN and a fingerprint (T-0056).
//
// The password is not here and does not need this file. Lock.qml loads it by URL: when it is missing or broken, when
// its PAM files or the root helper are not installed, when fprintd hangs or there is no reader, the lock is the plain
// password lock. Each way has a PamContext of its own, so neither can hold up the password.
//
// This file cannot unlock anything. It emits answered(PamResult.Success) and Lock.qml decides.
// Nothing here runs on a short timer (the 2026-08-02 rule): one probe when the screen locks, one when a pause ends.
import QtQuick
import Quickshell.Io
import Quickshell.Services.Pam

Item {
    id: quick

    property bool up: false                 // the screen is locked (Lock.qml)
    property string userName: ""

    signal answered(result: var)            // only ever PamResult.Success
    signal pinEnded(text: string)           // the PIN did not unlock; text says why

    // ── PIN ──────────────────────────────────────────────────────────────
    property bool pinUsable: false          // set, not paused, still tied to today's password
    property int pinMin: 6
    property int pinMax: 12
    property string pinNote: ""             // why a PIN that is set cannot be used now
    property string _pin: ""
    property string _word: ""
    readonly property bool pinBusy: quick._pin !== ""

    // ── fingerprint ──────────────────────────────────────────────────────
    property bool fingerReady: false        // a reader with a saved finger
    property string fingerNote: ""
    property int _quickFails: 0
    property double _since: 0

    onUpChanged: {
        quick._stop();
        if (quick.up) probe.running = true;
    }

    function _stop(): void {
        quick.dropPin();
        rearm.stop();
        pauseEnds.stop();
        probe.running = false;
        if (fingerPam.active) fingerPam.abort();
        quick.pinUsable = false;
        quick.pinNote = "";
        quick.fingerReady = false;
        quick.fingerNote = "";
        quick._quickFails = 0;
    }

    function howLong(secs: int): string {
        const m = Math.max(1, Math.ceil(secs / 60));
        return m === 1 ? qsTr("1 minute") : m < 120 ? qsTr("%1 minutes").arg(m) : qsTr("%1 hours").arg(Math.ceil(m / 60));
    }
    function _pause(secs: int): void {
        quick.pinUsable = false;
        quick.pinNote = qsTr("PIN paused for %1 · use your password").arg(quick.howLong(secs));
        pauseEnds.interval = Math.min(secs + 1, 86400) * 1000;
        pauseEnds.restart();
    }
    function _pinOff(text: string): void {
        quick.pinUsable = false;
        quick.pinNote = text;
    }

    // ── what is there ────────────────────────────────────────────────────
    // Every file is checked first: pkexec without our policy would ask for an administrator behind the lock.
    // The PIN line is printed before fprintd is asked, and both have a limit.
    Process {
        id: probe
        command: ["/usr/bin/sh", "-c",
            'export LC_ALL=C; h=/usr/local/libexec/nyxus-pin-helper\n'
          + '[ -x "$h" ] && [ -r /usr/share/polkit-1/actions/com.nyxus.pin.policy ] || exit 0\n'
          + '[ -r /etc/pam.d/nyxus-pin ] && printf "pin\\t%s\\n" "$(timeout -k 1 10 /usr/bin/pkexec --disable-internal-agent "$h" status)"\n'
          + '[ -r /etc/pam.d/nyxus-fingerprint ] && command -v fprintd-list >/dev/null || exit 0\n'
          + 'timeout -k 1 10 fprintd-list "$1" 2>&1 | grep -Eq "^[[:space:]]*-[[:space:]]*#" && printf "finger\\t1\\n"\n'
          + 'exit 0\n', "lock-quick", quick.userName]
        stdout: SplitParser {
            onRead: (line) => {
                if (!quick.up) return;
                if (line.startsWith("pin\t")) quick._status(line.slice(4));
                else if (line === "finger\t1" && !quick.fingerReady) {
                    quick.fingerReady = true;
                    quick._listen();
                }
            }
        }
    }
    function _status(text: string): void {
        let s = null;
        try { s = JSON.parse(text); } catch (e) { return; }
        if (!s || s.set !== true) return;
        if (s.min > 0 && s.max >= s.min) { quick.pinMin = s.min; quick.pinMax = s.max; }
        if (s.ready === true) { quick.pinNote = ""; quick.pinUsable = true; }
        else if (s.paused > 0) quick._pause(s.paused);
        else quick._pinOff(s.why === "password"
            ? qsTr("Your password changed, so the PIN is off · use your password")
            : qsTr("The PIN cannot be used now · use your password"));
    }
    Timer { id: pauseEnds; onTriggered: if (quick.up) probe.running = true }

    // ── the PIN check ────────────────────────────────────────────────────
    function tryPin(pin: string): bool {
        if (!quick.up || !quick.pinUsable || quick.pinBusy || pinPam.active || pin === "") return false;
        quick._word = "";
        quick._pin = pin;
        if (pinPam.start()) { pinLimit.restart(); return true; }
        quick.dropPin();
        quick._pinOff(qsTr("The PIN cannot be used now · use your password"));
        return false;
    }
    // Give up on a running check: its answer no longer counts.
    function dropPin(): void {
        pinLimit.stop();
        quick._pin = "";
        if (pinPam.active) pinPam.abort();
    }
    function _pinFailed(): void {
        const w = quick._word.trim().split(" ");
        const n = parseInt(w[1]);
        quick.dropPin();
        if (w[0] === "refused" && n > 0) {
            quick.pinEnded(n === 1 ? qsTr("wrong PIN · 1 try left") : qsTr("wrong PIN · %1 tries left").arg(n));
            return;
        }
        if (w[0] === "paused" && n > 0) quick._pause(n);
        else quick._pinOff(qsTr("The PIN cannot be used now · use your password"));
        quick.pinEnded(quick.pinNote);
    }
    PamContext {
        id: pinPam
        configDirectory: "/etc/pam.d"
        config: "nyxus-pin"
        user: quick.userName
        onPamMessage: {
            if (pinPam.responseRequired) pinPam.respond(quick._pin);
            else quick._word = pinPam.message;
        }
        onCompleted: (result) => {
            if (!quick.pinBusy) return;             // given up on already
            if (result === PamResult.Success) { quick.dropPin(); quick.answered(result); }
            else quick._pinFailed();
        }
        onError: if (quick.pinBusy) quick._pinFailed()
    }
    Timer { id: pinLimit; interval: 10000; onTriggered: { quick._word = ""; quick._pinFailed(); } }

    // ── the fingerprint ──────────────────────────────────────────────────
    function _listen(): void {
        if (!quick.up || !quick.fingerReady || fingerPam.active) return;
        quick._since = Date.now();
        if (!fingerPam.start()) quick._fingerStopped();
    }
    function _fingerStopped(): void {
        // A reader that went away (sleep, unplugged) gets three more chances, further apart each time.
        quick.fingerNote = "";
        if (!quick.up) return;
        quick._quickFails = Date.now() - quick._since > 60000 ? 1 : quick._quickFails + 1;
        if (quick._quickFails > 3) { quick.fingerReady = false; return; }
        rearm.interval = 3000 * Math.pow(3, quick._quickFails - 1);     // 3 s, 9 s, 27 s
        rearm.restart();
    }
    Timer { id: rearm; onTriggered: quick._listen() }
    PamContext {
        id: fingerPam
        configDirectory: "/etc/pam.d"
        config: "nyxus-fingerprint"
        user: quick.userName
        onPamMessage: {
            // It never asks for text. If a changed file does, that is not a fingerprint: stop.
            if (fingerPam.responseRequired) { quick.fingerReady = false; quick.fingerNote = ""; fingerPam.abort(); }
            else if (quick.up) quick.fingerNote = fingerPam.message;
        }
        onCompleted: (result) => {
            if (!quick.up) return;
            if (result === PamResult.Success) { quick.fingerNote = ""; quick.answered(result); }
            else if (result === PamResult.MaxTries) {
                quick.fingerReady = false;
                quick.fingerNote = qsTr("Fingerprint is off until the next lock");
            } else quick._fingerStopped();
        }
        onError: quick._fingerStopped()
    }
}
