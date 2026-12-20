// SmoothRect — drop-in for `Rectangle { radius / top*Radius; color; border.width; border.color }` whose edge
// is ANALYTIC (signed distance, shaders/smooth.frag) with exactly ONE DEVICE PIXEL of anti-aliasing (fwidth).
// Why: Qt strokes a Rectangle border as a triangle strip; a 1 px rule on a rounded corner steps and dots
// (the critical toast's inset rule). The existing CutRect/swell.frag path is analytic too, but its AA ramp is
// one ITEM pixel wide, i.e. 2 device px at 2x, which softens a 1 px rule. This one ramps over a device pixel,
// so a rule that lands on whole device pixels is razor sharp and its arcs get true coverage.
// Pixel snapping: x/y/width/height are snapped to whole device pixels (snap()) so a 1 logical px rule is
// 2 device px on an integer boundary at 2x, never a half pixel. The border is drawn INSIDE the bounds (like Rectangle).
// Ported from the approved preview (redesign build phase, 2026-11-28) with its shader, unchanged.
// It is a NEW component: nothing that existed before reads it, so no other surface moves.
import QtQuick

Item {
    id: sr
    property real radius: 0
    property real topLeftRadius: radius
    property real topRightRadius: radius
    property real bottomRightRadius: radius
    property real bottomLeftRadius: radius
    property color color: "transparent"
    readonly property SmoothBorder border: SmoothBorder {}
    readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
    function snap(v) { return Math.round(v * sr.dpr) / sr.dpr }
    ShaderEffect {
        x: 0; y: 0
        width: sr.snap(sr.width); height: sr.snap(sr.height)
        blending: true
        fragmentShader: Qt.resolvedUrl("shaders/smooth.frag.qsb")
        property vector2d size: Qt.vector2d(width, height)
        property vector4d radii: Qt.vector4d(sr.topLeftRadius, sr.topRightRadius, sr.bottomRightRadius, sr.bottomLeftRadius)
        property real strokeW: sr.border.width
        property color fillCol: sr.color
        property color strokeCol: sr.border.color
    }
}
