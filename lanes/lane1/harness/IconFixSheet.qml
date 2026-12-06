// IconFixSheet - HARNESS ONLY (lane 1, round 2). Every name the round-1 verifier failed (3b, 3c, 7b), each row:
//   name | BEFORE (52b399f: OldGlyph) 16 20 32 | AFTER (this tree: SetGlyph) 16 20 32
// on a flat Theme.surfaceBase ground. PV_VIEW = a | b selects which half of the list.
// OldGlyph is the round-1 SetGlyph with the round-1 SetIcons / SetDiscArt (harness copies, Old*.js).
import QtQuick
import Quickshell
import "SetIcons.js" as NewIcons
import "OldIcons.js" as OldIcons

PreviewKit {
    id: kit
    name: "IconFixSheet - before (52b399f) | after, 16 / 20 / 32"
    readonly property string half: Quickshell.env("PV_VIEW") || "a"
    readonly property var all: [
        ["wifi-0", "wifi-1", "wifi-2", "wifi-3", "wifi-4", "wifi-off", "wifi", "wifi-lock"],
        ["vol-muted", "vol-low", "vol-mid", "vol-high", "mic", "mic-off", "f130", "f028"],
        ["night", "sleep", "suspend", "hibernate", "restart", "refresh", "shutdown", "logout"],
        ["weather-clear-night-symbolic", "weather-few-clouds-night-symbolic", "weather-fog-symbolic", "weather-showers-scattered-symbolic",
         "weather-showers-symbolic", "weather-snow-symbolic", "weather-storm-symbolic", "weather-overcast-symbolic"],
        ["Projects", "Desktop", "preferences-system-symbolic", "gear", "drive", "paste", "image", "Pictures"],
        ["picker", "x-office-document-symbolic", "x-office-spreadsheet-symbolic", "x-office-presentation-symbolic", "audio-card-symbolic", "app", "window", "chevd"],
        ["airplane", "awake", "bt", "folder-symbolic", "Home", "Documents", "Downloads", "preferences-desktop-theme"],
        ["f072", "f0c5", "f2ea", "f070", "f0e8", "f02e", "f135", "f0c7"],
        ["f0c3", "f05e", "f15b", "f3c5", "f519", "f1e6", "f200", "f1c0"],
        ["f119", "f1da", "f03d", "f2dc", "f15c", "f624", "f109", "f233"]
    ]
    readonly property var rows: half === "a" ? all.slice(0, 5) : all.slice(5)
    function fa(n) { return n.length === 4 && /^f[0-9a-f]{3}$/.test(n) ? String.fromCharCode(parseInt(n, 16)) : ""; }
    Rectangle { x: 0; y: 0; width: kit.sceneW; height: kit.sceneH; color: Theme.surfaceBase }
    Column {
        x: 16; y: 12; spacing: 6
        Text { renderType: Theme.textCrisp; color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
            text: "each cell: BEFORE 16 · 20 · 32   |   AFTER 16 · 20 · 32     (fXXX = a Font Awesome code point a page passes as glyph:)" }
        Repeater {
            model: kit.rows
            Column {
                required property var modelData
                spacing: 2
                Row {
                    spacing: 6
                    Repeater {
                        model: modelData
                        Item {
                            required property string modelData
                            readonly property string nm: kit.fa(modelData) !== "" ? NewIcons.faGlyph(kit.fa(modelData)) : modelData
                            readonly property string om: kit.fa(modelData) !== "" ? OldIcons.faGlyph(kit.fa(modelData)) : modelData
                            width: 190; height: 70
                            Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.soften(Theme.lookSeam, Theme.aRule); radius: 4 }
                            Row { x: 6; y: 6; spacing: 4
                                OldGlyph { name: om; size: 16; anchors.verticalCenter: parent.verticalCenter }
                                OldGlyph { name: om; size: 20; anchors.verticalCenter: parent.verticalCenter }
                                OldGlyph { name: om; size: 32; anchors.verticalCenter: parent.verticalCenter }
                                Rectangle { width: 1; height: 34; color: Theme.soften(Theme.textDim, Theme.aRule) }
                                SetGlyph { name: nm; size: 16; anchors.verticalCenter: parent.verticalCenter }
                                SetGlyph { name: nm; size: 20; anchors.verticalCenter: parent.verticalCenter }
                                SetGlyph { name: nm; size: 32; anchors.verticalCenter: parent.verticalCenter } }
                            Text { renderType: Theme.textCrisp; x: 6; y: 48; width: 180; elide: Text.ElideRight; color: Theme.textBase; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                text: modelData + (nm !== modelData ? " " + om + " → " + nm : "") }
                        }
                    }
                }
            }
        }
    }
}
