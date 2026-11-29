// R4Sheet - HARNESS ONLY (lead/foundation-r3, round 4). The names round 4 changed or added, BEFORE (a0ce901:
// R4BaseGlyph with the a0ce901 libraries) and AFTER (SetGlyph, this branch) at 16 · 20 · 32, then AFTER at 48.
// PV_VIEW a: the palette / shield names and the first weight changes; b: the rest of the strokes brought to the
// tier weight. Flat Theme.surfaceBase ground. Render ice AND magma.
import QtQuick
import Quickshell
Item {
    id: k
    width: 1600; height: 1040
    readonly property var pageA: ["preferences-desktop-theme", "brush", "security-high", "shield", "security-medium", "security-low",
        "network-vpn", "network-wireless-encrypted", "wifi", "wifi-0", "wifi-2", "wifi-off", "drive-harddisk", "drive-removable-media"]
    readonly property var pageB: ["accessibility", "dialog-password-symbolic", "folder-documents-symbolic", "folder-pictures-symbolic",
        "folder-projects-symbolic", "network-wired", "network-wired-disconnected", "preferences-desktop-locale",
        "preferences-desktop-screensaver", "preferences-desktop-wallpaper", "system-lock-screen", "system-search",
        "tools-report-bug", "user-desktop-symbolic", "utilities-system-monitor", "weather-clear-night"]
    readonly property var names: (Quickshell.env("PV_VIEW") || "a") === "b" ? pageB : pageA
    Rectangle { anchors.fill: parent; color: Theme.surfaceBase }
    Text { x: 16; y: 8; color: Theme.textMuted; font.pixelSize: 13
        text: "R4Sheet " + ((Quickshell.env("PV_VIEW") || "a")) + "  look " + (Theme.lookMagma ? "magma" : "ice") + "   BEFORE a0ce901 16 · 20 · 32   |   AFTER round 4 16 · 20 · 32 · 48" }
    Grid {
        x: 16; y: 34; columns: 2; columnSpacing: 12; rowSpacing: 6
        Repeater {
            model: k.names
            Item {
                id: row
                required property string modelData
                width: 770; height: 116
                Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.soften(Theme.textDim, Theme.aRim) }
                Text { x: 10; y: 50; width: 220; text: row.modelData; color: Theme.textMuted; font.pixelSize: 12; elide: Text.ElideRight }
                R4BaseGlyph { x: 236; y: 50; name: row.modelData; size: 16 }
                R4BaseGlyph { x: 262; y: 48; name: row.modelData; size: 20 }
                R4BaseGlyph { x: 292; y: 42; name: row.modelData; size: 32 }
                Text { x: 236; y: 6; text: "before"; color: Theme.textDim; font.pixelSize: 10 }
                Rectangle { x: 340; y: 6; width: 1; height: 104; color: Theme.soften(Theme.textDim, Theme.aRim) }
                SetGlyph { x: 356; y: 50; name: row.modelData; size: 16 }
                SetGlyph { x: 382; y: 48; name: row.modelData; size: 20 }
                SetGlyph { x: 412; y: 42; name: row.modelData; size: 32 }
                SetGlyph { x: 462; y: 34; name: row.modelData; size: 48 }
                SetGlyph { x: 530; y: 18; name: row.modelData; size: 80 }
                Text { x: 356; y: 6; text: "after"; color: Theme.textDim; font.pixelSize: 10 }
            }
        }
    }
}
