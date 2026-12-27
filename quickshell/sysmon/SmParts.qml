import ".."
import QtQuick
import "SmFit.js" as Fit

// A LINE MADE OF PARTS (T-0218), "every 2 s · 181 samples · 1 h kept": as many of them as it has room for (SmFit.js).
// `all` is what it says when it has the room, and the width it asks for is always that line's: what it tells now must
// not change what it asks for, or it and its layout would chase each other.
Item {
    id: pt
    property string all: ""
    property alias font: line.font
    property alias color: line.color
    property alias horizontalAlignment: line.horizontalAlignment
    readonly property alias text: line.text          // what it tells now
    implicitWidth: Math.ceil(ptM.advanceWidth(pt.all)) + 1
    implicitHeight: line.implicitHeight
    baselineOffset: line.baselineOffset
    FontMetrics { id: ptM; font: line.font }
    Text {
        id: line
        width: pt.width
        renderType: Theme.textCrisp; textFormat: Text.PlainText
        text: Fit.parts(pt.all, pt.width, ptM)
        elide: Text.ElideRight
    }
}
