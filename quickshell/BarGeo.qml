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
    property bool nyxHere: false     // BarSeam: Nyx's eyes are in the smoke (T-0352); the bar then keeps its smoke face up
    property real flipAngle: 0       // Bar: the shared 0..180 turn of the bar's two faces (the analyser, in BarSeam, rides it)
    property var keepOut: []         // Bar: chromeKeepOut, scene-x spans the analyser's lyric phrases keep clear of
    property bool underRun: false    // Bar: its paint `line` is running (scrim/haze strength), for BarUnderlay
    property var underHazes: []      // Bar: [[x, width]] of the haze behind each control, for BarUnderlay
    property var underPools: []      // Bar: [[x, width, strength, tone]] of the open-menu Pools, for BarUnderlay
    property int hover: -1           // Bar `row.hoverIndex`
    property real sigilX: 20         // Start mark left edge
    property real sigilW: 100        // Start button width
    property int sigilH: 40          // Start button height (the app tiles' 40, or Theme.startTile for the drawn mark)
    property bool sigilLit: false
    property bool sigilEngaged: false
    // The widget column (Widgets.qml, Bottom layer under the seam), so the fog can stand back from its cards.
    property var colScreen: null     // the screen the column is on
    property bool colOn: false       // visible, with cards in it
    property real colW: 0            // its width
    property real colRight: 0        // gap from the screen's right edge
    property real colBottom: 0       // bottom of the cards, in px ABOVE the screen bottom
}
