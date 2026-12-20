// REACTOR · a load ring: a 270° track from 135° and its lit segments (30).
import QtQuick
import "../.."

Item {
    id: lr
    property real cx: 0
    property real cy: 0
    property real r: 84
    property real lw: 10
    property real frac: 0
    property int lvl: 0
    FaceArc {
        cx: lr.cx; cy: lr.cy; r: lr.r; lw: lr.lw; a0: 135; sweep: 270; n: 0; frac: 0
        off: FaceKit.a(FaceKit.l4, 0.22)
    }
    FaceArc {
        cx: lr.cx; cy: lr.cy; r: lr.r; lw: lr.lw; a0: 135; sweep: 270; n: 30
        gapDeg: 1.6 / lr.r * 180 / Math.PI
        frac: lr.frac; on: FaceKit.tone(lr.lvl); off: "transparent"; glow: 0.22
    }
}
