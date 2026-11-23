// REACTOR · a labelled 48-segment bar (Storage / Battery), with the charging
// shimmer: a light band sliding inside the lit run, by x off the ambient
// clock (no repaint).
import QtQuick
import "../.."

Item {
    id: br
    property real by: 450
    property string label: ""
    property string readout: ""
    property real frac: 0
    property int lvl: 0
    property bool shimmer: false
    property real t: 0
    FaceLabel { bx: 22; by: br.by; text: br.label; fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 1.6 }
    FaceLabel {
        bx: 326; by: br.by; align: "right"; maxW: 230
        text: br.readout; fam: "num"; px: 10
        color: br.lvl ? FaceKit.peak(br.lvl) : FaceKit.l5
    }
    RxSegBar {
        x: 22; y: br.by + 7; width: 304; height: 7
        n: 48; frac: br.frac
        on: FaceKit.tone(br.lvl); off: FaceKit.a(FaceKit.l4, 0.18)
    }
    Item {
        visible: br.shimmer
        x: 22; y: br.by + 7; width: 304 * FaceKit.clamp(br.frac); height: 7
        clip: true
        Rectangle {
            width: 40; height: 7
            x: ((br.t * 60) % (parent.width + 40)) - 40
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: FaceKit.a(FaceKit.l6, 0) }
                GradientStop { position: 0.5; color: FaceKit.a(FaceKit.l6, 0.7) }
                GradientStop { position: 1.0; color: FaceKit.a(FaceKit.l6, 0) }
            }
        }
    }
}
