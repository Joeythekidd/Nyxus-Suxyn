pragma ComponentBehavior: Bound
// Nyxus Suxyn — a PINNED picture: a screenshot kept on top of everything, to compare against or copy from.
// Drag it anywhere, scroll to resize, right-click for opacity, double-click or the × to put it away.
// The face is ShotPinCard; this window gives it a place, a size, and the layer above every other window.
import Quickshell
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: pin

    property string path: ""
    property int startX: 96
    property int startY: 96
    property real zoom: 1
    property real fade: 1
    signal unpinned()
    signal annotate(string path)
    signal copyRequested(string path)

    property int px: pin.startX
    property int py: pin.startY

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nyxus-screenshot-pin"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; left: true }
    margins { top: pin.py; left: pin.px }
    color: "transparent"
    implicitWidth: Math.max(48, Math.round(card.natW * card.fitK * pin.zoom))
    implicitHeight: Math.max(36, Math.round(card.natH * card.fitK * pin.zoom))

    ShotPinCard {
        id: card
        anchors.fill: parent
        path: pin.path
        fade: pin.fade
        zoom: pin.zoom
        onDragged: function (dx, dy) {
            pin.px = Math.max(0, Math.round(pin.px + dx));
            pin.py = Math.max(0, Math.round(pin.py + dy));
        }
        onZoomed: function (f) { pin.zoom = Math.max(0.25, Math.min(5, pin.zoom * f)); }
        onFaded: function (v) { pin.fade = v; }
        onActualSize: pin.zoom = 1 / card.fitK
        onUnpinned: pin.unpinned()
        onAnnotate: function (p) { pin.annotate(p); }
        onCopyRequested: function (p) { pin.copyRequested(p); }
    }
}
