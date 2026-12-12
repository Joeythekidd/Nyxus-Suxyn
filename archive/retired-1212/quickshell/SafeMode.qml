pragma Singleton
// Nyxus Suxyn — SafeMode: is this session the safe one?                         Q-035 rec-safe-mode
//
// The safe session is chosen BEFORE the compositor starts (nyxus-session-start), from one of:
//   · the session list at sign-in: "Nyxus Suxyn (safe mode)" (wayland-sessions/nyxus-safe.desktop)
//   · Settings ▸ Recovery ▸ "Start in safe mode at the next sign-in" (a one-time flag, used up at sign-in)
//   · holding Shift while the desktop starts after signing in (nyxus-safe-keycheck)
// nyxus-session-start then exports NYXUS_SAFE_MODE=1 (and NYXUS_SAFE_REASON) before Hyprland starts, so
// hyprland.conf skips the startup apps and the user's own binds/rules (hyprlang `# hyprlang if`), and
// this shell skips the desktop widgets, Station, the pointer trail, the user's own shortcuts and the
// crash-reopen offer. Nothing is changed on disk: the next normal sign-in is exactly as before.
import Quickshell
import QtQuick

Singleton {
    id: sm
    readonly property bool on: String(Quickshell.env("NYXUS_SAFE_MODE") || "") === "1"
    // "menu" | "settings" | "key" | "" — how it was chosen, for the banner's sentence
    readonly property string reason: String(Quickshell.env("NYXUS_SAFE_REASON") || "")
    readonly property string reasonText: sm.reason === "menu" ? qsTr("Chosen from the sign-in screen")
        : sm.reason === "settings" ? qsTr("Chosen in Settings for this sign-in")
        : sm.reason === "key" ? qsTr("Shift was held while the desktop started")
        : qsTr("Started in safe mode")
    // what safe mode leaves out, in the words the banner and Settings use
    readonly property var skipped: [qsTr("startup apps"), qsTr("desktop widgets"), qsTr("your own shortcuts and window rules"),
                                    qsTr("Station"), qsTr("reopening windows")]
    property bool bannerCollapsed: false
}
