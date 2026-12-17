// Nyxus Suxyn — EmptyArt: one picture from the empty-state family (one-surface, 12-12).
//
// "Nothing here yet" used to be a small chip with an icon in it. Each kind now has a small drawn picture, all in
// one hand (EmptyArt.js: thin white lines, a shelf that fades out, one point of light). `name` is a picture's name
// or the icon name a page already gives its empty state; `has` is false when the family has no picture for it, and
// the caller keeps its chip. `bad` turns the point of light the failing tone: the picture stays white.
// Painted once, repainted only when the picture, the size or the tone changes. Nothing moves.
import QtQuick
import "EmptyArt.js" as EA
import "MbPaint.js" as MbPaint

Item {
    id: ea
    property string name: ""
    property bool bad: false
    property real size: 160                              // drawn width; the board is 160 x 96
    readonly property string picture: EA.pick(ea.name)
    readonly property bool has: ea.picture !== ""

    implicitWidth: ea.size
    implicitHeight: Math.round(ea.size * EA.H / EA.W)

    Canvas {
        id: cv
        anchors.fill: parent
        visible: ea.has
        readonly property string pic: ea.picture
        readonly property color light: ea.bad ? Theme.lmBad : Theme.mbW
        readonly property color line: Theme.mbW
        onPicChanged: requestPaint()
        onLightChanged: requestPaint()
        onLineChanged: requestPaint()
        onWidthChanged: requestPaint()
        onPaint: {
            const g = getContext("2d");
            g.reset();
            if (!cv.pic.length || width < 8) return;
            const c = cv.line;
            EA.paint(g, cv.pic, width, function (a) { return MbPaint.css(c, a); }, MbPaint.css(cv.light, 1));
        }
    }
}
