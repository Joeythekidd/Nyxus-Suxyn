// ENGINEERING DECK · a run of seven-segment digits with an optional colon
// (mockup seg7Str()). `colonOn` is the blink state, decided by the caller
// off the 1 Hz clock — nothing here ticks.
import QtQuick
import "../.."

Item {
    id: run
    property string str: "88:88"
    property real dw: 40
    property real dh: 72
    property real th: 7
    property real gap: 9
    property color on: FaceKit.l6
    property color off: FaceKit.a(FaceKit.l4, 0.13)
    property bool colonOn: true
    readonly property var offs: {
        var o = [], cx = 0;
        for (var i = 0; i < str.length; i++) {
            o.push(cx);
            cx += str[i] === ":" ? th + gap + 2 : dw + gap;
        }
        o.push(cx);
        return o;
    }
    readonly property real advance: offs[offs.length - 1]   // == mockup `end - x`
    width: advance; height: dh
    Repeater {
        model: run.str.length
        Item {
            id: cell
            required property int index
            readonly property string c: run.str[index]
            x: run.offs[index]
            FaceSeg7 {
                visible: cell.c !== ":"
                ch: cell.c === ":" ? " " : cell.c
                width: run.dw; height: run.dh; th: run.th
                on: run.on; off: run.off
            }
            Rectangle {
                visible: cell.c === ":"
                x: 1; y: Theme.px(run.dh * 0.28); width: run.th; height: run.th
                color: run.colonOn ? run.on : run.off
            }
            Rectangle {
                visible: cell.c === ":"
                x: 1; y: Theme.px(run.dh * 0.66); width: run.th; height: run.th
                color: run.colonOn ? run.on : run.off
            }
        }
    }
}
