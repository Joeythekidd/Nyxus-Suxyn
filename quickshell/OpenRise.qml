// Nyxus Suxyn — THE OPEN MOTION for a pop-up that used to simply appear (one-surface-1212; the owner 12-12).
//
// The clock pop-up, the emoji picker and the USB dock were mapped with no motion at all, while menus, dialogs and
// toasts fade up and rise. This is that same motion (Theme.openMs / Theme.curveRise) for a window whose `visible`
// is bound straight to its open flag: when the window appears, `t` runs 0 -> 1 once.
//
// Use, on the panel's sheet:
//     OpenRise { id: rise; open: root.visible }
//     StartSlab { opacity: rise.t; transform: Translate { y: rise.lift } ... }
// It rests at t = 1, so if it never runs (Reduce motion, motion scale 0, or anything going wrong) the panel is simply
// shown, exactly as before. Closing stays instant: the window unmaps on the same frame its flag drops.
import QtQuick

Item {
    id: r
    visible: false
    property bool open: false
    property real t: 1
    readonly property real lift: Math.round((1 - r.t) * Theme.openRiseBy)
    onOpenChanged: {
        if (r.open && !Prefs.reducedMotion && Theme.openMs(true) > 0) anim.restart();
        else { anim.stop(); r.t = 1; }
    }
    NumberAnimation { id: anim; target: r; property: "t"; from: 0; to: 1
        duration: Theme.openMs(true); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveRise }
}
