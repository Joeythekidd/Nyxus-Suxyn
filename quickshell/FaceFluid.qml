// Nyxus Suxyn — a Cryo Bank fluid vessel (widget themes, 2026-11-20).
// The mockup's fluidV / fluidH as ONE ShaderEffect (shaders/face_fluid.frag):
// glass body, fluid to `level`, a wave surface, swirl glows, bubbles, a
// meniscus, rim and highlight. `t` comes from the face's ambient clock and
// is the only per-frame input; with motion off the surface simply holds.
// `lv` (0 calm / 1 warn / 2 hot) turns the fluid to the warn or hot rung.
import QtQuick

ShaderEffect {
    id: fx
    property real level: 0
    property real t: 0
    property real seed: 1
    property real radius: 10
    property bool horizontal: false
    property int lv: 0
    property int bubbles: 0
    property real amp: horizontal ? 2.2 : Math.min(2.2, width / 12)
    // Override any of these for a special vessel (the day bubbles, the note band).
    property color fluidTop: FaceKit.a(FaceKit.peak(lv), 0.95)
    property color fluidMid: FaceKit.a(FaceKit.tone(lv), 0.85)
    property color fluidDeep: lv ? FaceKit.a(FaceKit.mix(FaceKit.tone(lv), FaceKit.void_, 0.72), 0.95)
                            : FaceKit.a(FaceKit.deep, 0.95)
    property color swirlA: FaceKit.a(lv ? FaceKit.peak(lv) : FaceKit.l6, 0.30)
    property color swirlB: FaceKit.a(lv ? FaceKit.peak(lv) : FaceKit.l0, 0.30)
    property color bg: FaceKit.a(FaceKit.void_, 0.55)
    property color glass: FaceKit.a(FaceKit.l5, 0.45)
    property real highlight: horizontal ? 0.16 : (width > 10 ? 0.18 : 0)
    property real rimW: 1

    fragmentShader: Qt.resolvedUrl("shaders/face_fluid.frag.qsb")
    blending: true
    property vector4d geom: Qt.vector4d(width, height, radius, horizontal ? 1 : 0)
    property vector4d flow: Qt.vector4d(Math.max(0, Math.min(1, level)), t, seed, amp)
    property color colTop: fluidTop
    property color colMid: fluidMid
    property color colDeep: fluidDeep
    property color colSwirlA: swirlA
    property color colSwirlB: swirlB
    property color colBg: bg
    property color colGlass: glass
    property vector4d extra: Qt.vector4d(bubbles, highlight, rimW, 0)
}
