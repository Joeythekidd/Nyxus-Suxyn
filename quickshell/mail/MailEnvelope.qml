// MailEnvelope: the thing itself in thin lines: an open envelope with its letter, and what is known about the mail told at
// its own places on it, each on a hairline (T-0264). Wine for the paper, white for the letter when something is unread.
//   notes   [{ value, word }] up to four, from the top down      lit   the letter is white
pragma ComponentBehavior: Bound
import ".."
import QtQuick
import QtQuick.Shapes

Item {
    id: ev
    property var notes: []
    property bool lit: false
    readonly property bool bare: ev.notes.length > 0 && ev.width < 280           // too narrow for both: the words alone
    readonly property real textW: ev.bare ? ev.width : ev.notes.length ? Math.min(ev.width * 0.5, 210) : 0
    readonly property real drawW: Math.max(60, Math.min(ev.width - ev.textW - (ev.notes.length ? 34 : 0), ev.height * 1.32))
    readonly property real drawH: ev.drawW / 1.32
    readonly property real x0: ev.notes.length ? 0 : (ev.width - ev.drawW) / 2
    readonly property real y0: (ev.height - ev.drawH) / 2
    readonly property real tx: ev.bare ? 0 : ev.notes.length ? Math.min(ev.width - ev.textW, ev.x0 + ev.drawW + Math.max(34, (ev.width - ev.drawW - ev.textW) * 0.6)) : ev.width
    // where a note's line ends on the drawing, and at what height its words stand
    readonly property var spots: [[0.80, 0.24], [0.70, 0.40], [0.90, 0.62], [0.72, 0.90]]
    function p(x, y) { return Qt.point(ev.x0 + x * ev.drawW, ev.y0 + y * ev.drawH); }
    readonly property real noteH: Math.min(ev.height, Math.max(ev.drawH * 1.1, ev.notes.length * 36))
    function rowY(i) { return (ev.height - ev.noteH) / 2 + ev.noteH * (i + 0.5) / Math.max(1, ev.notes.length); }

    component Line: ShapePath {
        id: ln
        property var pts: []
        strokeWidth: 1.25; strokeColor: Theme.wineGraph; fillColor: "transparent"
        joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
        PathPolyline { path: ln.pts }
    }
    Shape {
        visible: !ev.bare
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        // the flap stands behind the letter: its line stops where the letter begins; then the pocket and its folds
        Line { pts: [ev.p(0.05, 0.43), ev.p(0.17, 0.3207)] }
        Line { pts: [ev.p(0.3354, 0.17), ev.p(0.50, 0.02), ev.p(0.6646, 0.17)] }
        Line { pts: [ev.p(0.83, 0.3207), ev.p(0.95, 0.43)] }
        Line { pts: [ev.p(0.05, 0.43), ev.p(0.05, 0.99), ev.p(0.95, 0.99), ev.p(0.95, 0.43)] }
        Line { pts: [ev.p(0.05, 0.43), ev.p(0.50, 0.75), ev.p(0.95, 0.43)] }
        Line { strokeColor: Theme.wineLine; pts: [ev.p(0.05, 0.99), ev.p(0.405, 0.682)] }
        Line { strokeColor: Theme.wineLine; pts: [ev.p(0.95, 0.99), ev.p(0.595, 0.682)] }
        // the letter
        Line { strokeColor: ev.lit ? Theme.swaTextValue : Theme.swaTextSoft; pts: [ev.p(0.17, 0.515), ev.p(0.17, 0.17), ev.p(0.83, 0.17), ev.p(0.83, 0.515)] }
        Line { strokeColor: Theme.swaTextSoft; strokeWidth: 1; pts: [ev.p(0.25, 0.28), ev.p(0.52, 0.28)] }
        Line { strokeColor: Theme.swaTextLabel; strokeWidth: 1; pts: [ev.p(0.25, 0.37), ev.p(0.64, 0.37)] }
        Line { strokeColor: Theme.swaTextLabel; strokeWidth: 1; pts: [ev.p(0.25, 0.46), ev.p(0.60, 0.46)] }
    }
    Repeater {
        model: ev.notes
        Item {
            id: nt
            required property var modelData
            required property int index
            readonly property point from: ev.p(ev.spots[nt.index][0], ev.spots[nt.index][1])
            readonly property real wy: ev.rowY(nt.index)
            anchors.fill: parent
            Shape {
                visible: !ev.bare
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeWidth: Theme.hair; strokeColor: Theme.swaTextLabel; fillColor: "transparent"
                    startX: nt.from.x; startY: nt.from.y
                    PathLine { x: Math.max(ev.x0 + ev.drawW + 8, nt.from.x); y: nt.wy }
                    PathLine { x: ev.tx - Theme.s4; y: nt.wy }
                }
            }
            Rectangle { visible: !ev.bare; x: nt.from.x - 2.5; y: nt.from.y - 2.5; width: 5; height: 5; radius: 2.5; antialiasing: true; color: Theme.swaTextValue }
            MailText { id: nv; x: ev.tx; y: nt.wy - height / 2; text: nt.modelData.value; color: Theme.swaTextValue; font.family: Theme.swaNum; font.pixelSize: Theme.tTitle; font.weight: Theme.swaHeroW(Font.DemiBold); elide: Text.ElideNone }
            MailText { x: nv.x + nv.width + Theme.s3; y: nt.wy - height / 2; width: Math.max(0, ev.width - x); text: nt.modelData.word }
        }
    }
}
