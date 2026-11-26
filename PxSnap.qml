import QtQuick

// PxSnap — measures how far its PARENT's origin sits off the device-pixel
// grid and publishes the correction (`dx`, `dy`, in logical px). A Shape or
// Canvas drawn at a fractional device offset anti-aliases every edge; apply
//   transform: Translate { x: snap.dx; y: snap.dy }
// (or x:/y: when not anchored) to the drawing child. Re-measured whenever the
// geometry changes and after every animation tick, so a scrolled or laid-out
// part stays on the grid. Costs one mapToItem per frame while something moves.
Item {
    id: sn
    property real dx: 0
    property real dy: 0
    visible: false
    width: 0; height: 0

    function measure() {
        if (!parent || !parent.visible || parent.width <= 0) return;
        var p = sn.mapToItem(null, 0, 0);
        var nx = Theme.px(p.x) - p.x, ny = Theme.px(p.y) - p.y;
        if (Math.abs(nx) < 0.002) nx = 0;
        if (Math.abs(ny) < 0.002) ny = 0;
        if (nx !== dx) dx = nx;
        if (ny !== dy) dy = ny;
    }
    Component.onCompleted: Qt.callLater(measure)
    onParentChanged: Qt.callLater(measure)
    Connections {
        target: sn.parent
        function onWidthChanged() { Qt.callLater(sn.measure) }
        function onHeightChanged() { Qt.callLater(sn.measure) }
        function onVisibleChanged() { Qt.callLater(sn.measure) }
    }
    Connections {
        target: sn.Window.window
        ignoreUnknownSignals: true
        function onAfterAnimating() { sn.measure() }
    }
}
