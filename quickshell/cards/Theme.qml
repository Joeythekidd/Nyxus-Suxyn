pragma Singleton
// Pokémon binder neon glass. Isolated from the shell Theme singleton —
// this file must stay under cards/ so it never overwrites ~/.config/quickshell/Theme.qml.
import Quickshell
import QtQuick

QtObject {
    id: theme

    readonly property color appBackground: "#0d1117"
    readonly property color cardBackground: Qt.rgba(0.08, 0.11, 0.16, 0.75)
    readonly property color neonCyan: "#00f0ff"
    readonly property color neonMagenta: "#ff007f"
    readonly property color neonAmber: "#ffb700"
    readonly property color textPrimary: "#f0f6fc"
    readonly property color textMuted: "#8b949e"
    readonly property color successGreen: "#00ff66"
    readonly property color dangerRed: "#ff3333"

    readonly property int radius: 12
    readonly property real borderW: 1.5

    readonly property string fontUi: "Inter"
    readonly property string fontMono: "JetBrainsMono Nerd Font"
}
