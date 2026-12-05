// Nyxus Suxyn — ScreenFlash: a visual alert (set-coverage-1205).
//
// Settings ▸ Accessibility ▸ "Flash the screen for alerts" (key `a11y_flash_alerts`, default off): macOS's
// "Flash the screen when an alert sound occurs", Windows' "Flash my screen during audio notifications". When a
// notification or alert reaches the screen (Sys.visualAlert, the same place its chime is chosen) every screen
// gives one soft light pulse, so someone who cannot hear the chime still notices. It flashes whether or not the
// chime itself is on (a person who needs it usually has the sound off). Do Not Disturb, quiet hours and a
// blocked app stop it exactly as they stop the toast: it is called only after those checks pass.
//
// Nothing is mapped while it is idle: each screen's overlay exists only during the pulse, click-through
// (empty input region), keyboard never taken. Colour is a Theme token; with Reduce motion the pulse is a
// short steady glow instead of a fade.
//
// Test door: `qs ipc call screenflash test` asks for a pulse through the same gate (answers "off" while the
// setting is off, "flash" when it pulsed); `alertTest` posts a real Nyxus notification (Sys.announce: DND and
// quiet hours apply) so the whole path is exercised; `state` says whether a pulse is showing and how many have run.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

Scope {
    id: root

    readonly property bool wanted: SettingsStore.boolValue("a11y_flash_alerts", false)
    property bool showing: false
    property real level: 0
    property int pulses: 0          // how many pulses this session (the test door reports it)

    function pulse() {
        if (!root.wanted)
            return false;
        root.showing = true;
        root.pulses++;
        if (Theme.durBase <= 0) {          // Reduce motion: a short steady glow, no fade
            root.level = 0.22;
            steady.restart();
        } else {
            fade.restart();
        }
        return true;
    }

    Connections {
        target: Sys
        function onVisualAlert() { root.pulse(); }
    }

    SequentialAnimation {
        id: fade
        NumberAnimation { target: root; property: "level"; from: 0; to: 0.28; duration: Theme.durInstant; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "level"; to: 0; duration: Theme.durRise; easing.type: Easing.InQuad }
        ScriptAction { script: root.showing = false }
    }
    Timer {
        id: steady
        interval: 300   // Reduce-motion glow: a fixed hold on purpose (motion tokens are 0 then)
        onTriggered: { root.level = 0; root.showing = false; }
    }

    Variants {
        model: root.showing ? Quickshell.screens : []
        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "nyxus-screen-flash"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: "transparent"
            mask: Region {}
            Rectangle {
                anchors.fill: parent
                color: Theme.soften(Theme.text, root.level)
            }
        }
    }

    IpcHandler {
        target: "screenflash"
        function test(): string { return root.pulse() ? "flash" : "off"; }
        // the whole path: a real (quiet-hours-respecting) Nyxus notification, as a battery or Wi-Fi alert posts one
        function alertTest(): string {
            Sys.announce(qsTr("Screen flash"), qsTr("This is how an alert looks"), "Nyxus", "notification", false);
            return JSON.stringify({ wanted: root.wanted, pulses: root.pulses });
        }
        function state(): string { return JSON.stringify({ wanted: root.wanted, showing: root.showing, pulses: root.pulses }); }
    }
}
