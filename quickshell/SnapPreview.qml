// Nyxus Suxyn — the SNAP PREVIEW.   audit batch 3 · A6 · 2026-12-02
// While a window is dragged to a screen edge (or a layout cell is pointed at), this shows where it will land:
// an ice-glass ghost that grows from the window to the zone, with thin copper corners. One per screen; the
// surface only exists while a preview is up, it never takes the pointer or the keyboard.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: root
    property string _screenName: ""
    function _syncScreenName() {
        var name = root.screen ? String(root.screen.name || "") : "";
        if (root._screenName !== name)
            root._screenName = name;
    }
    Component.onCompleted: root._syncScreenName()
    onScreenChanged: root._syncScreenName()

    readonly property var pv: WinCtl.preview
    readonly property bool mine: root.pv !== null && root._screenName !== "" && root.pv.mon === root._screenName
    readonly property var mon: {
        if (root._screenName === "")
            return null;
        for (var i = 0; i < WinCtl.mons.length; i++)
            if (WinCtl.mons[i].name === root._screenName) return WinCtl.mons[i];
        return null;
    }

    visible: root.mine || fade.running || ghost.opacity > 0.01
    color: "transparent"
    exclusiveZone: 0
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nyxus-snap"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors { left: true; right: true; top: true; bottom: true }
    mask: Region {}

    readonly property int inset: 6
    property bool glide: false
    onPvChanged: {
        var p = root.pv;
        // (not `root.mine`: this handler can run before that binding has caught up with the new preview)
        var here = p !== null && root._screenName !== "" && p.mon === root._screenName;
        if (!here) { root.glide = false; return; }
        var ox = root.mon ? root.mon.x : 0, oy = root.mon ? root.mon.y : 0;
        if (!root.glide && p.from) {
            // first sight of this drag: start on the window itself, then grow to the zone
            ghost.x = p.from.x - ox; ghost.y = p.from.y - oy; ghost.width = p.from.w; ghost.height = p.from.h;
        }
        root.glide = true;
        ghost.x = p.x - ox + root.inset; ghost.y = p.y - oy + root.inset;
        ghost.width = p.w - 2 * root.inset; ghost.height = p.h - 2 * root.inset;
    }

    Item {
        id: ghost
        opacity: root.mine ? 1 : 0
        Behavior on opacity { NumberAnimation { id: fade; duration: Theme.durQuick } }
        Behavior on x { enabled: root.glide; NumberAnimation { duration: Theme.durOpen; easing.type: Easing.OutCubic } }
        Behavior on y { enabled: root.glide; NumberAnimation { duration: Theme.durOpen; easing.type: Easing.OutCubic } }
        Behavior on width { enabled: root.glide; NumberAnimation { duration: Theme.durOpen; easing.type: Easing.OutCubic } }
        Behavior on height { enabled: root.glide; NumberAnimation { duration: Theme.durOpen; easing.type: Easing.OutCubic } }

        // ice glass: a pale wash, a brighter rim, a faint inner seam
        RimLight { mx: Theme.mx; visible: Theme.rose; anchors.fill: parent; radius: Theme.rPlate; body: false; hot: true; still: true; ignite: false; litHover: 0.34 }
        Rectangle {
            visible: !Theme.rose
            anchors.fill: parent
            radius: Theme.r3
            antialiasing: true
            color: Theme.soften(Theme.paleInk, 0.16)
            border.width: 1
            border.color: Theme.soften(Theme.paleInk, 0.78)
        }
        Rectangle {
            visible: !Theme.rose
            anchors.fill: parent
            anchors.margins: 5
            radius: Theme.r3 - 5
            antialiasing: true
            color: "transparent"
            border.width: 1
            border.color: Theme.soften(Theme.seamInk, 0.55)
        }
        // copper weave: four thin corner marks
        Repeater {
            model: 4
            delegate: Item {
                id: corner
                required property int index
                readonly property bool atRight: corner.index % 2 === 1
                readonly property bool atBottom: corner.index >= 2
                readonly property int arm: Math.max(14, Math.min(34, Math.min(ghost.width, ghost.height) / 6))
                x: corner.atRight ? ghost.width - corner.arm - 12 : 12
                y: corner.atBottom ? ghost.height - corner.arm - 12 : 12
                width: corner.arm; height: corner.arm
                Rectangle {
                    width: corner.arm; height: 1
                    y: corner.atBottom ? corner.arm - 1 : 0
                    color: Theme.soften(Theme.weave, 0.9)
                }
                Rectangle {
                    width: 1; height: corner.arm
                    x: corner.atRight ? corner.arm - 1 : 0
                    color: Theme.soften(Theme.weave, 0.9)
                }
            }
        }
    }
}
