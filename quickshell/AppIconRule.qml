// AppIconRule.qml: THE rule for how an APP's icon name becomes art on a chip (factored out of StartCard.AppIcon,
// [barart-1206]). Non-visual. The Start menu (AppIconChip) and the bar (BarInlay tiles + TileFall reflections)
// both read it, so one app looks the same everywhere.
//   icon -> src (LookIcons.path, "" when the theme has no such icon or the file would not load)
//   plated: the art is bare (a brand logo, a themed disc) so the chip draws its plate; the house nyxus-* icons
//           carry their own plate (ownPlate)
//   tone: the chip's top-rule accent (chromium plum glow, steam layer 4, everything else layer 0)
import QtQuick

QtObject {
    id: rule
    property string icon: ""
    readonly property var bareNyxus: ["nyxus-cards"]      // NYXUS-named, but bare artwork
    readonly property string found: LookIcons.path(rule.icon)
    // `dead` is SET by the Image (onLoadFailed), not read from it: binding src to the image status is a real loop
    // (src decides plated, plated decides the logo size, the size reloads the image). `found` changing clears it.
    property bool dead: false
    onFoundChanged: rule.dead = false
    readonly property string src: rule.dead ? "" : rule.found
    readonly property bool plated: rule.src !== "" && (String(rule.icon).indexOf("nyxus-") !== 0 || rule.bareNyxus.indexOf(String(rule.icon)) >= 0)
    readonly property bool ownPlate: rule.src !== "" && !rule.plated
    // polish-1207 C2 — PINNED, and it must stay pinned. This tone paints the plate behind an outside app's bare
    // logo, and `AppIconRule` is reachable from `Bar.qml`, so it is one of the very few places where a THEME
    // token escapes onto the bar. Giving `plumLit` its orchid stop back (which the rest of the system wants)
    // turned the Chromium launcher icon on the bar from blue-grey to pink — caught by a pixel diff of the bar
    // strip, before/after. the owner, 12-06 ~02:00: "bar is fine for now, it is getting redesigned anyways ...
    // no bar changes until the redesign." So this keeps the exact value plumLit had on 12-07 at a7ab95b4.
    // When the bar redesign happens, this goes back to reading the live token.
    readonly property color tone: rule.icon === "chromium" ? Theme.iconPlateChromium
        : rule.icon === "steam" ? Qt.color(Theme.lookLayer[4]) : Qt.color(Theme.lookLayer[0])
}
