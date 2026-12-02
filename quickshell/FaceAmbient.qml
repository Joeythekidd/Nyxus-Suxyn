// Nyxus Suxyn — the ambient clock for a themed widget face (widget themes,
// 2026-11-20).
//
// ONE per face, and the only per-frame source a face may have. `t` is
// seconds of ambient time and advances at no more than 30 fps: the
// FrameAnimation sees every vsync but publishes `t` only once at least
// 1/30 s has gathered, so on the frames between nothing is dirty and the
// render thread aborts the frame ("no changes"). Faces spend `t` on
// transforms / opacity / a shader uniform — never on a Canvas repaint or a
// path rebuild — so a published tick is a sync of a few properties.
//
// `active` is the host chip's gate: ambient motion on, reduced motion off,
// chip shown, session unlocked. Off, the animation is not running at all
// and `t` holds still (a face then redraws only when a value changes).
import QtQuick

FrameAnimation {
    id: amb
    property bool active: false
    property real t: 0
    property real _acc: 0
    running: amb.active && !Bus.shellIdle
    onTriggered: {
        amb._acc += Math.min(0.1, amb.frameTime);
        if (amb._acc >= 0.0325) {
            amb.t += amb._acc;
            amb._acc = 0;
        }
    }
}
