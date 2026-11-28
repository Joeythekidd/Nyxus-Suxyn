import QtQuick
import Quickshell
PreviewKit {
    name: "PowerCard"
    sceneW: 900; sceneH: 700
    PowerCard { id: pc; anchors.centerIn: parent; shown: true
        actions: [
            { id: "lock", label: "Lock", icon: "lock", sub: "Lock the screen", confirm: false },
            { id: "sleep", label: "Sleep", icon: "sleep", sub: "Suspend to memory", confirm: false },
            { id: "logout", label: "Log out", icon: "logout", sub: "End this session", confirm: true },
            { id: "restart", label: "Restart", icon: "restart", sub: "Close everything and restart", confirm: true },
            { id: "shutdown", label: "Shut down", icon: "shutdown", sub: "Close everything and power off", confirm: true } ]
        Component.onCompleted: if ((Quickshell.env("PV_VIEW")||"") === "ask") { pc.kb = 3; pc.pending = 3; } }
}
