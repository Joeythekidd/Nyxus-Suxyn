// IconTiers - HARNESS ONLY (lane 1). The three icon tiers drawn ONLY through the shared components,
// on the approved glass (StartSlab), as the surfaces use them:
//   SMALL (<= 20): SetGlyph at 16 (a menu, a flyout control) and 20 (a compact row), in ink, muted,
//                  accent and status inks, and the level / off glyphs
//   DISC  (> 20):  SetGlyph at 22 (Settings index) and 32 (Settings row), drawn and generated
//   APP:           SetAppIcon at 40 (a pinned tile) and 32 (a list row, a toast): house icon,
//                  outside logo on the drawn plate, an app with no icon (letter plate), a file mark
import QtQuick
import Quickshell
import QtQuick.Layouts

PreviewKit {
    id: kit
    name: "IconTiers - SetGlyph (small, disc) and SetAppIcon (app) on the approved glass"
    component Label: Text { renderType: Theme.textCrisp; color: Theme.textMuted; font.family: Theme.fNum; font.pixelSize: Theme.tLabel; font.letterSpacing: Theme.trackLabel }
    component Cap: Text { renderType: Theme.textCrisp; color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
    StartSlab {
        x: 40; y: 30; width: 1520; height: 930; cornerRadius: Theme.r3; level: 1; floorOn: true; ground: Theme.elevated
        Column {
            x: Theme.s8; y: Theme.s8; spacing: Theme.s6
            Label { renderType: Theme.textCrisp; text: "SMALL TIER  ·  SetGlyph size 16  ·  ink Theme.textBase" }
            Row { spacing: Theme.s6
                Repeater { model: ["wifi", "wifi-2", "wifi-0", "wifi-off", "bt", "bt-off", "bell", "dnd", "night", "vol-high", "vol-low", "vol-muted",
                                   "mic", "mic-off", "airplane", "vpn", "bright", "awake", "play", "pause", "prev", "next", "record", "stop",
                                   "headphones", "speaker", "pad", "screen", "window", "picker", "lock", "sleep", "restart", "shutdown", "logout", "hibernate"]
                    SetGlyph { required property string modelData; name: modelData; size: 16 } } }
            Row { spacing: Theme.s6
                Repeater { model: ["Home", "Downloads", "Documents", "Pictures", "Projects", "Desktop", "Music", "Videos", "folder-symbolic",
                                   "image-x-generic-symbolic", "audio-x-generic-symbolic", "video-x-generic-symbolic", "package-x-generic-symbolic",
                                   "x-office-document-symbolic", "text-x-generic-symbolic", "document-open-symbolic", "document-open-with-symbolic",
                                   "view-pin-symbolic", "list-add-symbolic", "edit-paste-symbolic", "utilities-terminal-symbolic", "dialog-password-symbolic",
                                   "weather-clear-symbolic", "weather-few-clouds-symbolic", "weather-overcast-symbolic", "weather-fog-symbolic",
                                   "weather-showers-symbolic", "weather-snow-symbolic", "weather-storm-symbolic", "weather-windy-symbolic",
                                   "weather-severe-alert-symbolic", "profile-power-saver", "profile-balanced", "profile-performance", "eject", "check"]
                    SetGlyph { required property string modelData; name: modelData; size: 16 } } }
            Label { renderType: Theme.textCrisp; text: "SMALL TIER  ·  inks: textMuted · textDim · accent · tealGlow · ok · warn · danger   (two-tone drawn glyphs go one colour)" }
            Row { spacing: Theme.s8
                Repeater { model: [Theme.textMuted, Theme.textDim, Theme.accent, Theme.tealGlow, Theme.ok, Theme.warn, Theme.danger]
                    Row { required property color modelData; spacing: Theme.s4
                        SetGlyph { name: "wifi"; size: 16; color: modelData }
                        SetGlyph { name: "document-open-with-symbolic"; size: 16; color: modelData }
                        SetGlyph { name: "bell"; size: 16; color: modelData }
                        SetGlyph { name: "trash"; size: 16; color: modelData } } } }
            Label { renderType: Theme.textCrisp; text: "SMALL TIER  ·  size 20 (the largest ring-less size)" }
            Row { spacing: Theme.s6
                Repeater { model: ["go-home", "applications-all", "folder", "user-home-symbolic", "wifi", "bt", "gear", "search", "power", "mic", "sound", "img"]
                    SetGlyph { required property string modelData; name: modelData; size: 20 } } }
            Label { renderType: Theme.textCrisp; text: "DISC TIER  ·  size 22 (Settings index) and 32 (Settings rows): ground, the look's ring, the outline glyph" }
            Row { spacing: Theme.s6
                Repeater { model: ["go-home", "preferences-system", "preferences-system-bluetooth", "nyxus-netusage", "preferences-desktop-theme", "applications-all",
                                   "user-info", "preferences-desktop-locale", "accessibility", "security-high", "system-software-update", "help-about"]
                    SetGlyph { required property string modelData; name: modelData; size: 22 } } }
            Row { spacing: Theme.s6
                Repeater { model: ["go-home", "computer-laptop", "security-high", "drive-harddisk", "system-software-update", "network-wireless",
                                   "preferences-system-bluetooth", "mic", "headphones", "folder-documents-symbolic", "weather-storm-symbolic", "flake", "logout", "gauge", "film", "picker"]
                    SetGlyph { required property string modelData; name: modelData; size: 32 } } }
            Label { renderType: Theme.textCrisp; text: "APP TIER  ·  SetAppIcon 40 and 32: house icon (by look) · outside logo on the drawn plate · no icon (letter plate) · a file mark" }
            Row { spacing: Theme.s8
                Repeater { model: [["nyxus-files", "Files"], ["nyxus-settings", "Settings"], ["nyxus-calendar", "Calendar"], ["nyxus-calculator", "Calculator"],
                                   ["chromium", "Chromium"], ["audacious", "Audacious"], ["google-chrome", "Chrome"], ["", "Nothing Here"], ["no-such-icon-xyz", "Broken Link"]]
                    Column { required property var modelData; spacing: Theme.s2
                        SetAppIcon { icon: modelData[0]; name: modelData[1]; size: 40 }
                        SetAppIcon { icon: modelData[0]; name: modelData[1]; size: 32 }
                        Cap { text: modelData[1] } } }
                Column { spacing: Theme.s2
                    SetAppIcon { mark: "M"; size: 40 }
                    SetAppIcon { mark: "{"; size: 32 }
                    Cap { text: "file marks" } }
            }
        }
    }
    Timer { interval: 2000; running: true; onTriggered: { console.log("PV-API hasThemeIcon=" + (typeof Quickshell.hasThemeIcon) + " v=" + (typeof Quickshell.hasThemeIcon === "function" ? Quickshell.hasThemeIcon("no-such-icon-xyz") + "/" + Quickshell.hasThemeIcon("nyxus-files") : "-") + " fb=" + Quickshell.iconPath("no-such-icon-xyz", "") + " chk=" + Quickshell.iconPath("no-such-icon-xyz", true) + " chkok=" + Quickshell.iconPath("firefox", true)); console.log("PV-PATH missing=" + LookIcons.path("no-such-icon-xyz") + " empty=" + LookIcons.path("") + " files=" + LookIcons.path("nyxus-files")); } }
    Timer { interval: 2100; running: true; onTriggered: console.log("PV-TOKEN look " + (Theme.lookMagma ? "magma" : "ice") + " textBase " + Theme.textBase + " plateTop " + Theme.plateTop + " plateMid " + Theme.plateMid + " plateFoot " + Theme.plateFoot + " plateEdge " + Theme.plateEdge) }
}
