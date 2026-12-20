// SOFT SHADOW (perf-memory-1212, 2026-12-13). Qt's RectangularShadow without its leak: same shader, same numbers, same pixels.
//
// WHY. Qt 6.12.1 never frees the shader item a RectangularShadow builds inside itself: when the shadow is destroyed that item
// stays for the life of the shell (create and destroy 5,000 of them: 22.6 MB, every other effect 8 to 9 MB). Every app window
// and Settings page that closed left its pools' shadows behind, about 90 a round of ten windows, and those crumbs kept
// half-empty memory pages alive: +55 MB in twelve rounds. Here the shader item is an ordinary child and goes with its parent.
//
// HOW. The shader is Qt's own, from the same library; what Qt works out in C++ stands below. Checked against Qt's numbers for
// 4,000 random sizes, radii, blurs and spreads: all equal. Not carried over, nothing here uses them: `offset`, `cached`,
// `material`, a radius per corner. When a later Qt frees its item, RectangularShadow can simply stand here again.
import QtQuick
import QtQuick.Effects                       // the library that holds the shader

Item {
    id: sh
    property color color: "black"
    property real blur: 10
    property real radius: 0
    property real spread: 0

    readonly property real _b: Math.max(0, sh.blur)
    readonly property real _r: Math.max(0, sh.radius)
    readonly property real _pad: sh.spread + sh._b
    readonly property real _soft: sh._r > 0 ? 1 : 0
    // a corner smaller than the spread grows less than the sides do (the CSS box-shadow rule)
    readonly property real _grow: sh._r < sh.spread ? sh.spread * (1 + Math.pow(sh._r / sh.spread - 1, 3)) : sh.spread

    ShaderEffect {
        z: -1
        x: -sh._pad; y: -sh._pad
        width: sh.width + 2 * sh._pad; height: sh.height + 2 * sh._pad
        property color color: sh.color
        property vector3d iResolution: Qt.vector3d(width, height, 1)
        property point rectSize: Qt.point(sh.width / 2 + sh.spread - 0.8 * sh._b - sh._soft, sh.height / 2 + sh.spread - 0.8 * sh._b - sh._soft)
        property real radius: Math.min(Math.max(sh._r + sh._grow, 0.75 * sh._b), Math.min(sh.width, sh.height) / 2 + 2 * sh.spread) - 0.75 * sh._b
        property real blur: 2.1 * sh._b + sh._soft
        vertexShader: "qrc:/data/shaders/rectangularshadow.vert.qsb"
        fragmentShader: "qrc:/data/shaders/rectangularshadow.frag.qsb"
    }
}
