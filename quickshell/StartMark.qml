// Nyxus Suxyn — StartMark: the Start button's mark (the owner 12-12: the NYXUS word in a wide tile "doesn't fit right there").
//
// A world with the light coming round its edge: the lock screen's Earth and the gauges' arcs, as one small sign.
// It is drawn by the same painter family as every gauge (MbPaint.eclipse: the same fade, the same tokens), so it is
// white light on the black tile and nothing else. `p` is how far round the light has come; the bar moves it:
// a third at rest, further under the pointer, all the way round while Start is open.
import QtQuick
import "MbPaint.js" as MbPaint

Canvas {
    id: mk
    property real p: Theme.startArcRest
    readonly property var bag: ({ limb: Theme.startLimbA, arc: Theme.mbArcFade, at: Theme.mbFadeAt })
    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
    canvasSize: Qt.size(Math.round(width * dpr), Math.round(height * dpr))
    renderTarget: Canvas.Image
    onPChanged: requestPaint()
    onBagChanged: requestPaint()
    onWidthChanged: requestPaint()
    onAvailableChanged: if (available) requestPaint()
    Component.onCompleted: requestPaint()
    onPaint: { var g = getContext("2d"); MbPaint.eclipse(g, Math.round(width * dpr), mk.p, mk.bag); }
}
