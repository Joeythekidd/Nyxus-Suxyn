// MONOLITH · a rail cell (mockup cell()): a micro tag, a mono value and an
// optional 2 px bar. Card coordinates: x, y are the cell's top-left.
import QtQuick
import "../.."

Item {
    id: c
    property real w: 144
    property string tag: ""
    property string val: ""
    property real frac: -1          // < 0: no bar
    property int lv: 0
    property real valSize: 12
    width: w; height: 32
    FaceLabel {
        bx: 0; by: 9; text: c.tag
        fam: "tech"; px: 6.8; w: 700; track: 1.5
        color: c.lv ? FaceKit.peak(c.lv) : FaceKit.dim
    }
    FaceLabel {
        bx: 0; by: 24; text: c.val; maxW: c.w
        fam: "num"; px: c.valSize; w: 600
        color: c.lv ? FaceKit.peak(c.lv) : FaceKit.text
    }
    Rectangle {
        visible: c.frac >= 0
        y: 29; width: c.w; height: 2
        color: FaceKit.a(FaceKit.l4, 0.22)
        Rectangle {
            width: parent.width * Math.max(0, Math.min(1, c.frac)); height: 2
            color: FaceKit.tone(c.lv)
        }
    }
}
