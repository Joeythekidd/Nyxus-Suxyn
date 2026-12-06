pragma Singleton
// Nyxus Suxyn — HDMI PORT WATCH.   Q-031d (follows Q-031c, option A)
//
// Q-031c starts Hyprland on the integrated GPU only, so the NVIDIA card can sleep. The HDMI port of this
// laptop is wired to the NVIDIA card, so a screen plugged in AFTER that login stays dark until the next
// sign-in. This file does the two honest things about it:
//
//   1. THE TOAST   In a session that really started pinned (the Q-031c markers: NYXUS_IGPU_ENV=1 and
//      AQ_DRM_DEVICES set), a screen appearing on a port of the NVIDIA card gives one sticky card:
//      "This screen needs a fresh sign-in" / "Sign out to use the HDMI screen" with a Sign out button.
//      The button goes through Bus.requestSessionEnd("logout") — the normal confirm / close-apps flow of
//      SessionEnd.qml, never an instant logout. One card per plug; unplugging re-arms it.
//   2. THE SWITCH  Settings > Display > "Keep the HDMI port ready" (default off). On = the NEXT login starts
//      unpinned (the NVIDIA card stays awake, HDMI works at once). It is the Q-031c user switch (the word
//      `off` in ~/.config/nyxus/compositor-gpu); scripts/nyxus-hdmi-ready writes it. No root, no setting key.
//
// Cost: nothing at all unless the session is pinned. Pinned: one tiny shell script every 5 s that reads the
// cached sysfs connector status (it never wakes the card). `ready` is read once at start and after each write.
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: hw

    readonly property string script: Quickshell.shellPath("scripts/nyxus-hdmi-ready")
    // the Q-031c markers: set by the launcher only when it really pinned this session
    readonly property bool pinned: Quickshell.env("NYXUS_IGPU_ENV") === "1" && (Quickshell.env("AQ_DRM_DEVICES") || "") !== ""
    // true = the NEXT login starts unpinned ("Keep the HDMI port ready" is on)
    property bool ready: false
    property bool readyKnown: false
    property bool busy: false
    property string error: ""
    // screens on the NVIDIA card's ports right now, e.g. ["HDMI-A-1"]
    property var ports: []
    property bool hasHdmi: false           // an HDMI port on an NVIDIA card exists on this machine
    property int toasts: 0                 // cards shown this session (fence proof)
    property string lastToast: ""

    function start() { if (!hw.readyKnown) hw.readStatus(); if (hw.pinned) poll.start(); }

    function readStatus() { statusProc.command = ["sh", hw.script, "status"]; statusProc.running = true; }

    // Settings page switch: v = keep the port ready (next login unpinned)
    function setReady(v) {
        if (hw.busy) return;
        hw.busy = true; hw.error = "";
        writeProc.command = ["sh", hw.script, v ? "on" : "off"];
        writeProc.running = true;
    }

    // 12-05: signing out alone does nothing while the next login is still pinned (the card came back
    // after a re-login). The button first turns "Keep the HDMI port ready" on, then signs out.
    function signOut() {
        if (!hw.ready) { pendingSignOut = true; hw.setReady(true); return; }
        Bus.requestSessionEnd("logout");
    }
    property bool pendingSignOut: false

    function _portsChanged(list) {
        var was = hw.ports;
        hw.ports = list;
        if (!hw.pinned) return;
        var fresh = list.filter(function (p) { return was.indexOf(p) < 0; });
        if (fresh.length === 0) return;
        hw.toasts++;
        hw.lastToast = fresh[0];
        Bus.announceWith(qsTr("This screen needs a fresh sign-in"), qsTr("Sign out once to use it. The next sign-in keeps the HDMI port on (change this in Settings > Display)."),
            "Display", "notification",
            [ { text: qsTr("Sign out"), invoke: function () { hw.signOut(); } } ], true, false);
    }

    Timer {
        id: poll
        interval: 5000; repeat: true; running: false; triggeredOnStart: true
        onTriggered: if (!portsProc.running) { portsProc.command = ["sh", hw.script, "ports"]; portsProc.running = true; }
    }
    Process {
        id: portsProc
        stdout: StdioCollector {
            onStreamFinished: hw._portsChanged(String(this.text).split("\n").map(function (s) { return s.trim(); })
                                                .filter(function (s) { return s !== ""; }).sort())
        }
    }
    Process {
        id: statusProc
        stdout: StdioCollector {
            onStreamFinished: { var t = String(this.text).trim().split(/\s+/); hw.ready = (t[0] === "ready"); hw.readyKnown = (t[0] === "ready" || t[0] === "pinned"); hw.hasHdmi = (t[1] === "hdmi"); }
        }
    }
    Process {
        id: writeProc
        stderr: StdioCollector { id: wErr }
        onExited: function (code) {
            hw.busy = false;
            if (code !== 0) hw.error = String(wErr.text).trim() || qsTr("Could not save this choice");
            hw.readStatus();
            if (hw.pendingSignOut) {
                hw.pendingSignOut = false;
                if (code === 0) Bus.requestSessionEnd("logout");
                else Bus.announceWith(qsTr("The HDMI port could not be kept on"), hw.error, "Display", "notification", [], false, false);
            }
        }
    }

    IpcHandler {
        target: "hdmiready"
        function state(): string { return JSON.stringify({ pinned: hw.pinned, ready: hw.ready, known: hw.readyKnown, hdmi: hw.hasHdmi, ports: hw.ports, toasts: hw.toasts, last: hw.lastToast, busy: hw.busy, error: hw.error }); }
        function set(v: string): string { hw.setReady(v === "on" || v === "true"); return "ok"; }
    }
}
