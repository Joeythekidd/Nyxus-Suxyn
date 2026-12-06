// copied unchanged from the round-2 verifier (verify2-work/scenes), to re-run its cases at the new head
// V2Fam - VERIFIER L1 ROUND 2 HARNESS ONLY. Each state family side by side at 16, 20 and 32 (one cell per name:
// 16 | 20 | 32, name under it), then the same family again at 16 px ONLY with no labels (the right-hand strip).
// PV_VIEW = a | b picks the half. Flat Theme.surfaceBase ground.
import QtQuick
import Quickshell
Item {
    id: k
    width: 1600; height: 1040
    readonly property string half: Quickshell.env("PV_VIEW") || "a"
    readonly property var famA: [
        ["Wi-Fi", ["wifi-0", "wifi-1", "wifi-2", "wifi-3", "wifi-4", "wifi-off", "wifi", "wifi-lock"]],
        ["Wi-Fi (freedesktop)", ["network-wireless-signal-none-symbolic", "network-wireless-signal-weak-symbolic", "network-wireless-signal-ok-symbolic", "network-wireless-signal-good-symbolic", "network-wireless-signal-excellent-symbolic", "network-wireless"]],
        ["Volume + mic", ["vol-muted", "vol-low", "vol-mid", "vol-high", "sound", "mic", "mic-off", "headphones"]],
        ["Weather", ["weather-clear-symbolic", "weather-clear-night-symbolic", "weather-few-clouds-symbolic", "weather-few-clouds-night-symbolic", "weather-overcast-symbolic", "weather-fog-symbolic", "weather-showers-scattered-symbolic", "weather-showers-symbolic"]],
        ["Weather 2", ["weather-snow-symbolic", "weather-storm-symbolic", "weather-windy-symbolic", "weather-severe-alert-symbolic", "snow", "cloud", "rain", "sun"]],
        ["Night / power", ["night", "moon", "sleep", "suspend", "hibernate", "shutdown", "power", "logout"]],
        ["Restart / refresh", ["restart", "reboot", "refresh", "view-refresh-symbolic", "system-reboot-symbolic", "undo", "history", "sync"]]
    ]
    readonly property var famB: [
        ["Tiers", ["Projects", "Desktop", "preferences-system-symbolic", "gear", "drive", "paste", "image", "Pictures"]],
        ["Ambiguous 1", ["picker", "x-office-document-symbolic", "x-office-spreadsheet-symbolic", "x-office-presentation-symbolic", "weather-fog-symbolic", "weather-snow-symbolic", "weather-few-clouds-night-symbolic", "sun"]],
        ["Ambiguous 2", ["audio-card-symbolic", "chevd", "app", "window", "card", "down", "focus-windows-symbolic", "applications-multimedia-symbolic"]],
        ["Cog vs sun", ["preferences-system-symbolic", "gear", "preferences-system", "sun", "bright", "brightness", "weather-clear-symbolic", "display"]],
        ["Toggles", ["bt", "bt-off", "bell", "dnd", "airplane", "awake", "vpn", "screen"]],
        ["Places", ["Home", "Downloads", "Documents", "Pictures", "Music", "Videos", "Projects", "Desktop"]],
        ["Files", ["folder-symbolic", "image-x-generic-symbolic", "audio-x-generic-symbolic", "video-x-generic-symbolic", "package-x-generic-symbolic", "text-x-generic-symbolic", "x-office-document-symbolic", "x-office-spreadsheet-symbolic"]]
    ]
    readonly property var fams: half === "a" ? famA : famB
    Rectangle { anchors.fill: parent; color: Theme.surfaceBase }
    Text { renderType: Theme.textCrisp; x: 12; y: 6; color: Theme.textMuted; font.pixelSize: Theme.typePx(12)
        text: "V2Fam " + k.half + "  look " + (Theme.lookMagma ? "magma" : "ice") + "   each cell: 16 · 20 · 32 | right strip: the family at 16 px, no labels" }
    Column {
        x: 12; y: 28; spacing: 8
        Repeater {
            model: k.fams
            Row {
                id: fr
                required property var modelData
                spacing: 6
                Text { renderType: Theme.textCrisp; width: 90; text: fr.modelData[0]; color: Theme.textMuted; font.pixelSize: Theme.typePx(11); wrapMode: Text.WordWrap }
                Repeater {
                    model: fr.modelData[1]
                    Item {
                        required property string modelData
                        width: 128; height: 120
                        Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.soften(Theme.textDim, Theme.aRim) }
                        SetGlyph { x: 8; y: 20; name: parent.modelData; size: 16 }
                        SetGlyph { x: 32; y: 18; name: parent.modelData; size: 20 }
                        SetGlyph { x: 62; y: 12; name: parent.modelData; size: 32 }
                        Text { renderType: Theme.textCrisp; x: 4; y: 62; width: 120; height: 54; wrapMode: Text.WrapAnywhere; text: parent.modelData; color: Theme.textDim; font.pixelSize: Theme.typePx(10) }
                    }
                }
                Item { width: 24; height: 1 }
                Rectangle {
                    width: 8 * 26 + 12; height: 40; color: Theme.surfaceBase; border.width: 1; border.color: Theme.soften(Theme.textDim, Theme.aRim)
                    Row { x: 6; y: 12; spacing: 10
                        Repeater { model: fr.modelData[1]; SetGlyph { required property string modelData; name: modelData; size: 16 } } }
                }
            }
        }
    }
}
