// A mapped, input-transparent surface owns the Wayland idle inhibitor.
// The supervisor's socket controls its lifetime, including supervisor death.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    PanelWindow {
        id: surface
        implicitWidth: 1
        implicitHeight: 1
        anchors { top: true; left: true }
        color: "transparent"
        mask: Region {}
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "nyxus-installer-awake"

        IdleInhibitor { window: surface; enabled: true }
    }

    Socket {
        id: owner
        path: Quickshell.env("NYXUS_INSTALLER_SOCKET")
        connected: true
        property bool wasConnected: false
        onConnectionStateChanged: {
            if (connected) wasConnected = true;
            else if (wasConnected) Qt.quit();
        }
        onError: Qt.quit()
    }

    // Wait for mapping before allowing the installer to start. This also
    // leaves one event-loop roundtrip for the idle-inhibit request to flush.
    Timer {
        interval: 100
        running: owner.connected && surface.backingWindowVisible
        onTriggered: owner.write("ready\n")
    }
}
