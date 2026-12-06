// Nyxus Suxyn — one line of type on a themed widget face (widget themes,
// 2026-11-20). Positioned by BASELINE, the way the approved canvas mockup
// places every string, so a face can quote the mockup's numbers verbatim:
// `bx` is the anchor x (left edge, right edge or centre per `align`), `by`
// the baseline y.
import QtQuick

Text {
    renderType: Theme.textCrisp
    id: lab
    property real bx: 0
    property real by: 0
    property string align: "left"      // left | right | center
    property string fam: "ui"          // ui | num | tech
    property real px: 10
    property int w: 400
    property real track: 0
    property real maxW: 0              // > 0 elides past this width
    x: Math.round(align === "right" ? bx - width : align === "center" ? bx - width / 2 : bx)
    y: Math.round(by - baselineOffset)
    width: maxW > 0 ? Math.min(implicitWidth, maxW) : implicitWidth
    elide: maxW > 0 ? Text.ElideRight : Text.ElideNone
    color: FaceKit.text
    font.family: fam === "tech" ? FaceKit.fTech : fam === "num" ? FaceKit.fNum : FaceKit.fUi
    font.pixelSize: Math.max(1, Math.round(px))
    font.weight: w
    font.letterSpacing: track
    font.features: fam === "num" ? { "tnum": 1 } : ({})
    textFormat: Text.PlainText
}
