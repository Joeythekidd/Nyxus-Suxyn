// SwaPool.qml - BLACK FROM THE GLASS in the apps (sw-apps-1211): the fill of a Rectangle / SmoothRect, drawn as a pool.
// First child of a plate in an app file: the plate itself goes clear under Theme.mxBleed and this draws its fill behind its
// content. The plate says what it wants in `swaInk` (Theme.swaFill: Jet at rest, Onyx when it deepens, clear = nothing):
//   a dark ink  -> an MbPool: no edge, feathered, "tile" (Jet) or "deep" (Onyx), so wear and the black glass reach it
//   a light ink -> the solid light it is (the one solid-white object, a badge, a fill that has reached its reading)
//   clear       -> nothing at all, and nothing is ever made until the plate first asks for a fill
// theme_bleed false: an empty Loader (the plate paints itself exactly as before).
import QtQuick

Loader {
    id: sp
    property color ink: sp.parent && sp.parent.swaInk !== undefined ? sp.parent.swaInk : "transparent"
    readonly property real cornerR: sp.parent && sp.parent.radius !== undefined ? sp.parent.radius : 0
    readonly property bool lit: sp.ink.a > 0.02 && 0.2126 * sp.ink.r + 0.7152 * sp.ink.g + 0.0722 * sp.ink.b > 0.35
    readonly property bool dark: sp.ink.a > 0.02 && !sp.lit
    property bool sheet: false                // a panel that floats over the page: the glass itself (StartSlab), never a see-through pool
    property bool worn: true                  // false where the plate was opaque and covers something: no glass patches in it
    property bool _woke: false
    onInkChanged: if (sp.ink.a > 0.02) sp._woke = true
    Component.onCompleted: if (sp.ink.a > 0.02) sp._woke = true
    anchors.fill: parent
    z: -1
    active: Theme.mxBleed && sp._woke
    sourceComponent: Item {
        readonly property bool big: sp.height >= 64 && sp.width >= 120
        MbPool {
            anchors.fill: parent
            visible: !sp.sheet
            kind: !sp.dark ? "none" : sp.ink.r < 0.036 ? "deep" : "tile"
            plain: parent.big      // one-surface-1212: a big plate is a card (a surface inside the window): nothing at rest; a small one is a control and keeps its body
            radius: Math.max(sp.cornerR, parent.big ? 12 : Math.min(8, sp.height / 2))
            reading: false
            wear: parent.big && sp.worn
            feather: parent.big ? null : Theme.mbRow
        }
        Loader { active: sp.sheet; anchors.fill: parent; sourceComponent: StartSlab { cornerRadius: Math.min(sp.cornerR, sp.height / 2); floorOn: true; floorAlpha: 1 } }
        Rectangle { visible: sp.lit; anchors.fill: parent; radius: sp.cornerR; antialiasing: true; color: sp.ink }
    }
}
