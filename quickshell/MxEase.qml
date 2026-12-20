// MxEase.qml - THEME MASTER kit: a reading's value, eased to its new figure in a FEW STEPS and then at rest.
//
// A `Behavior { NumberAnimation }` on a reading redraws the whole window on every display frame for as long as it runs
// (640 ms on a 60 to 165 Hz panel = 40 to 100 frames), and the Vitals readings change with every sample - so while the
// column is shown the shell was drawing at near full frame rate, all day, to move three arcs a degree or two. This
// eases the same distance in `steps` frames (8 x 50 ms by default, ease-out) and, when the change is too small to see
// (`eps`: under about one degree of a ring), in a single frame. Timers of the same interval started in the same turn
// fire together, so every reading that changed with one sample shares its frames.
//
//   MxEase { id: ez; to: <the reading> }   ...   value: ez.value
//
// Reduce motion (Theme.stillMotion): always a single frame. Nothing runs while the value is at rest.
import QtQuick

Timer {
    id: e
    property real to: 0
    property real value: 0
    property int steps: Theme.mxEaseSteps
    property real eps: 0.004
    property real _from: 0
    property int _n: 0
    property bool _ready: false
    interval: Theme.mxEaseMs; repeat: true
    onToChanged: {
        if (!e._ready) return;
        if (Theme.stillMotion || e.steps <= 1 || Math.abs(e.to - e.value) < e.eps) { e.stop(); e.value = e.to; return; }
        e._from = e.value; e._n = 0; e.restart();
    }
    onTriggered: {
        e._n++;
        var u = e._n / e.steps, k = 1 - (1 - u) * (1 - u) * (1 - u);
        if (e._n >= e.steps) { e.value = e.to; e.stop(); } else e.value = e._from + (e.to - e._from) * k;
    }
    Component.onCompleted: { e.value = e.to; e._ready = true; }
}
