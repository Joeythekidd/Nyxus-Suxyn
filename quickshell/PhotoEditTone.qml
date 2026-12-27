import QtQuick
import "PhotoEditMath.js" as M

// The Photos editor's Light and Colour as the preview shows them: shaders/viewer_adjust.frag with its numbers taken
// from the edit session. One place, so the stage, the histogram's small copy and anything else that shows the
// picture "as it stands" can never disagree about a number. `plain` gives the picture untouched but for `filt`
// (the filter swatches); `showClip` is the stage's own (burnt-out and crushed places painted in).
ShaderEffect {
    id: fx
    required property var ed
    property var source
    property bool plain: false
    property bool showClip: false
    property real filt: fx.ed ? fx.ed.filterCode : 0

    readonly property bool on: !fx.plain && !!fx.ed          // (the session is gone a moment before this is, when the window closes)
    property real bright: fx.on ? fx.ed.bright : 0
    property real contrast: fx.on ? fx.ed.contrast : 0
    property real sat: fx.on ? fx.ed.sat : 0
    property real warm: fx.on ? fx.ed.warm : 0
    property real expo: fx.on ? fx.ed.expo : 0
    property real hi: fx.on ? fx.ed.hi : 0
    property real sh: fx.on ? fx.ed.sh : 0
    property real whites: fx.on ? fx.ed.whites : 0
    property real blacks: fx.on ? fx.ed.blacks : 0
    property real vib: fx.on ? fx.ed.vib : 0
    property real tint: fx.on ? fx.ed.tint : 0
    property real bwOn: fx.on && fx.ed.bw ? 1 : 0
    property real splitBal: fx.on ? fx.ed.splitBal : 0
    property real warn: fx.showClip ? 1 : 0
    property vector4d split: fx.on ? Qt.vector4d(fx.ed.splitSH / 360, fx.ed.splitSS, fx.ed.splitHH / 360, fx.ed.splitHS) : Qt.vector4d(0, 0, 0, 0)
    readonly property var zero16: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property matrix4x4 curR: M.matrix(fx.on ? fx.ed.curveKnots.r : fx.zero16)
    property matrix4x4 curG: M.matrix(fx.on ? fx.ed.curveKnots.g : fx.zero16)
    property matrix4x4 curB: M.matrix(fx.on ? fx.ed.curveKnots.b : fx.zero16)
    property matrix4x4 hslHS: M.matrix(fx.on ? fx.ed.hslH.concat(fx.ed.hslS) : fx.zero16)
    property matrix4x4 hslLM: M.matrix(fx.on ? fx.ed.hslL.concat(fx.ed.bwMix) : fx.zero16)
    fragmentShader: Qt.resolvedUrl("shaders/viewer_adjust.frag.qsb")
}
