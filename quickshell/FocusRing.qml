pragma ComponentBehavior: Bound
// FocusRing — THE KEYBOARD FOCUS OUTLINE. One stroke for every input, button, tab and row (T-0187; owner, 2026-12-24:
// "use one consistent keyboard focus outline across all inputs, buttons, tabs, and rows").
//
// Place it over the control (anchors.fill) with `active: control.activeFocus`; it fades in and out over Theme.durQuick.
//
//   black from the glass (Theme.mxBleed, the look in use): ONE ring of white, `stroke` px wide. No second ring, no
//       halo, no colour: white is the one ink that is easy to see on near-black glass. It stands on the control's own
//       rim, or `gap` px outside it. A control drawn as a pool (MbPool) has a feathered edge and no rim, so the pool
//       stands the ring 3 px clear of itself; that is the only use of `gap` (where there is room: see ROOM).
//   the older looks: a thin lit ring (1 device-snapped px) plus a faint outer ring; rose: one copper ring just outside.
//
// THE ONE PLACE. MbPool (`focused:`) and RoseRing draw their ring by loading this part, and a control with a ring of its
// own making is refused by tests/test_t0187_polish_layout.py. A control is ringed when it HAS the keyboard: a tap
// handler gives a button no focus, so the ring does not appear under the mouse (a text field takes the keyboard on a
// click, and shows it).
//
// ROOM. A ring that stands outside its control is cut by whatever clips that control: the edge of a scrolling list, of
// a window's content, of the window itself. So a ring with a `gap` looks first (`cut`): with less than its own reach
// (+ half a pixel for the soft edge) clear on any side, at any clipping item up to the window, it stands on the
// control's own rim instead. The ring is whole either way; a control with room keeps it 3 px clear.
// `tight` is a binding: it reads the place and size of every item above the ring, so it is worked out again when a
// page is laid out, a window resized or a list scrolled, and only while the ring shows (no timer, nothing per frame).
//
// Nothing is built until the ring shows: a page of a hundred controls carries a hundred empty Items, not a hundred rings.
import QtQuick

Item {
    id: fr
    property bool active: false
    property real radius: Theme.r1
    property real gap: 0                          // black glass: how far outside the control the ring stands
    readonly property real stroke: 1.5            // black glass: the ring's width
    readonly property real reach: fr.gap > 0 ? fr.gap + fr.stroke : 0
    readonly property real out: fr.tight ? 0 : fr.reach
    readonly property bool tight: fr.visible && fr.reach > 0 && fr.cut()      // no room outside the control (see ROOM); held while it fades
    // a control with a WHITE face (a main button) gives the ink of its own label here: on its rim a white ring would
    // not show, so with no room the ring is drawn in that ink, 2 px inside the face
    property color faceInk: "transparent"
    readonly property bool inked: fr.tight && fr.faceInk.a > 0
    function cut(): bool {
        var need = fr.reach + 0.5, x = fr.x, y = fr.y, it;
        for (it = fr.parent; it; it = it.parent) {
            // (the last item is the window: it clips too; an item drawn through a layer is cut at its bounds like a clipping one)
            if ((it.clip || it.layer.enabled || !it.parent)
                && (x < need || y < need || it.width - x - fr.width < need || it.height - y - fr.height < need)) return true;
            x += it.x; y += it.y;
        }
        return false;
    }
    property real _a: active ? 1 : 0
    Behavior on _a { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }
    visible: _a > 0.001
    opacity: _a
    // black from the glass: the one white ring
    Loader { active: Theme.mxBleed && fr.visible; visible: active; anchors.fill: parent; anchors.margins: fr.inked ? 2 : -fr.out
        sourceComponent: Rectangle {
            radius: fr.inked ? Math.max(0, fr.radius - 2) : fr.radius + fr.out
            antialiasing: true
            color: "transparent"
            border.width: fr.stroke
            border.color: fr.inked ? fr.faceInk : Theme.mbW
        } }
    // the older looks
    Loader { active: !Theme.rose && !Theme.mxBleed && fr.visible; visible: active; anchors.fill: parent; anchors.margins: -Theme.focusRingGap
        sourceComponent: SmoothRect {
            radius: fr.radius + Theme.focusRingGap
            color: "transparent"
            border.width: Theme.focusRingW
            border.color: Theme.focusRingHalo
        } }
    Loader { active: !Theme.mxBleed && fr.visible; visible: active; anchors.fill: parent
        anchors.margins: Theme.rose ? -2 : 0          // ROSE: one copper ring, just outside the rim
        sourceComponent: SmoothRect {
            radius: fr.radius + (Theme.rose ? 2 : 0)
            color: "transparent"
            border.width: Theme.rose ? 2 : Theme.focusRingW
            border.color: Theme.rose ? Theme.ringInk : Theme.focusRing
        } }
}
