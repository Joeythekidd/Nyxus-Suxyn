pragma Singleton
// Nyxus Suxyn — where the bar's icon row is, published by Bar.qml (Top window) so BarInlay.qml can draw the
// layered-glass tiles INSIDE the seam window (Bottom window, where the real paint lives). Both windows are one
// process; this is the only thing that crosses them. Positions are window x (both windows span the screen).
import QtQuick

QtObject {
    property bool on: false          // the inlay is live (setting bar_inlay != off)
    property real reveal: 1
    property real rowX: 0            // Bar `row` x
    property bool fogShown: true     // BarSeam: the fog is more than half faded in (music mode fades it out)
    property real freeX0: 0          // Bar: the widest stretch of the bar with no chrome in it (scene x);
    property real freeX1: 0          //      the in-fog lyric line (FogMusic, BarSeam's window) sits there
    property int hover: -1           // Bar `row.hoverIndex`
    property real sigilX: 20         // Start mark left edge
    property bool sigilLit: false
    property bool sigilEngaged: false
    // The widget column (Widgets.qml, Bottom layer under the seam), so the fog can stand back from its cards.
    property var colScreen: null     // the screen the column is on
    property bool colOn: false       // visible, with cards in it
    property real colW: 0            // its width
    property real colRight: 0        // gap from the screen's right edge
    property real colBottom: 0       // bottom of the cards, in px ABOVE the screen bottom
}
