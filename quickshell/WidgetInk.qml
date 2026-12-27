import QtQuick

// The words of ONE piece of the widget column, where they stand straight on the wallpaper (WidgetOpen.qml).
// White as a rule. On a bright place of the wallpaper they are dark, in the wallpaper's own colour (WidgetGround.qml has
// the colours and makes the choice, WidgetPile.qml asks it when the column has come to rest). `veil` is the soft shade
// behind the words, for the places where neither reaches 4.5 to 1, and for a wallpaper that cannot be read.
QtObject {
    id: k
    property var ground: null                 // the WidgetGround
    property bool dark: false
    property real veil: 0                     // 0 none .. 1: how much of the shade's colour covers the wallpaper
    property bool moves: false                // the first choice is simply there; a later one is one fade
    property bool judged: false
    property real mix: k.dark ? 1 : 0
    property real veilNow: k.veil
    Behavior on mix { enabled: k.moves; NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
    Behavior on veilNow { enabled: k.moves; NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }

    readonly property bool flat: k.veil > 0   // with a shade behind them all words have the full strength of their colour
    readonly property color own0: k.ground ? k.ground.own0 : "#0C1722"
    readonly property color own2: k.ground ? k.ground.own2 : "#1D2F3F"
    readonly property color tint: k.ground ? k.ground.tint : "#14283A"
    function blend(a, b) {
        return k.mix <= 0 ? a : k.mix >= 1 ? b : Qt.rgba(a.r + (b.r - a.r) * k.mix, a.g + (b.g - a.g) * k.mix, a.b + (b.b - a.b) * k.mix, a.a + (b.a - a.a) * k.mix);
    }
    readonly property color c0: k.blend(Theme.mbW, k.own0)                              // the large words and figures
    readonly property color c1: k.blend(k.flat ? Theme.mbW : Theme.mbT1, k.own0)        // words
    readonly property color c2: k.blend(k.flat ? Theme.mbW : Theme.mbT2, k.flat ? k.own0 : k.own2)       // the quiet ones
    readonly property color wine: k.blend(Theme.wineGraph, Theme.wineLine)
    readonly property color onFill: k.mix < 0.5 ? "#0A070A" : "#FFFFFF"                 // a mark on something filled with c0
    function a(alpha) { return k.blend(Theme.mbA(alpha), Theme.soften(k.tint, Math.min(1, alpha * 1.15))); }
    // the shade: the wallpaper's own colour, dark under white words, light under dark ones
    readonly property color shade: k.ground ? (k.dark ? k.ground.shadeLight : k.ground.shadeDark) : "#14283A"
}
