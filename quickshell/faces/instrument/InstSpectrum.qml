import QtQuick
import "../.."

// InstSpectrum — the now-playing pip spectrum: `count` vertical 4-device-px
// pips-wide bars that rise from a baseline, drawn from Beat.spectrum. It binds
// to the spectrum ONLY while `active` (something is playing and the chip is
// shown); otherwise it holds flat pips and costs nothing.
Item {
    id: sp
    property bool active: false
    property int count: 24
    implicitHeight: 32
    readonly property var src: active ? Beat.spectrum : []
    readonly property real d: Theme.dpr
    readonly property real gap: Theme.px(2)

    Repeater {
        model: sp.count
        Item {
            id: bar
            required property int index
            readonly property real w: Math.max(2 / sp.d, (sp.width - (sp.count - 1) * sp.gap) / sp.count)
            readonly property real lv: {
                var s = sp.src;
                if (!s || s.length === 0) return 0;
                var a = Math.floor(index * s.length / sp.count);
                var b = Math.max(a + 1, Math.floor((index + 1) * s.length / sp.count));
                var m = 0;
                for (var i = a; i < b && i < s.length; ++i) m = Math.max(m, s[i]);
                return Math.max(0, Math.min(1, m));
            }
            x: Theme.px(index * (w + sp.gap)); width: Theme.px(w)
            height: sp.height
            // pip stack: 4 px pips with 2 px gaps rising to the level
            Repeater {
                model: Math.floor(sp.height / 6)
                Rectangle {
                    required property int index
                    width: bar.width; height: Theme.px(4)
                    y: bar.height - (index + 1) * 6 + 2
                    color: (index + 1) / Math.floor(sp.height / 6) <= bar.lv + 0.001 && bar.lv > 0
                           ? (index >= 4 ? FaceKit.instLit : FaceKit.instAcc) : FaceKit.instPipOff
                }
            }
        }
    }
}
