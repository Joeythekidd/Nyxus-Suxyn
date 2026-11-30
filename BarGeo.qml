pragma Singleton
// Nyxus Suxyn — where the bar's icon row is, published by Bar.qml (Top window) so BarInlay.qml can draw the
// layered-glass tiles INSIDE the seam window (Bottom window, where the real paint lives). Both windows are one
// process; this is the only thing that crosses them. Positions are window x (both windows span the screen).
import QtQuick

QtObject {
    property bool on: false          // the inlay is live (setting bar_inlay != off)
    property real reveal: 1
    property real rowX: 0            // Bar `row` x
    property int hover: -1           // Bar `row.hoverIndex`
    property real sigilX: 20         // Start mark left edge
    property bool sigilLit: false
    property bool sigilEngaged: false
}
