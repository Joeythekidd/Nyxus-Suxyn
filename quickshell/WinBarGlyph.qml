// Nyxus Suxyn — the LIVE MARK under a bare window title.   P1-T9 (T-0031), 2026-12-18
//
// A bare title strip (WinBars.qml) can say two more things, and only while they are true:
//   sound   a white hairline under the title: this window's program is playing sound right now
//   wants   a white dot beside it: this window asked for attention and has not been looked at since
// WinBars decides both (it reads PipeWire and the compositor); this file only draws them.
//
// At rest it draws NOTHING (the owner, 12-18: the strip is bare) and is not even visible to the scene. Nothing
// here moves on its own: each shape fades in and out once, and the dot breathes three times when it arrives and
// then holds still. Under Reduce motion it does not breathe at all. So a window that plays for an hour costs no
// frame after the first quarter second.
//
// White is the only light. Like the title and the glyphs of the strip, each shape lies on a copy of itself in the
// void's ink, one pixel out each way, so it still reads over a light window; over the dark desktop that copy
// cannot be seen. It takes no pointer and owns no timer.
import QtQuick

Item {
    id: g

    property bool sound: false
    property bool wants: false
    property real span: 0           // the title group's width: the hairline is as wide, within lineMin..lineMax
    property real dpr: 1            // the scale of the screen it is on (WinBars passes Theme.dprFor of its screen)
    property bool dim: false        // an unfocused window's hairline is as quiet as its title
    property bool still: Prefs.reducedMotion

    readonly property bool on: g.sound || g.wants
    readonly property bool winBarGlyph: true    // a tag: lets a test find these among a strip's children
    property string addr: ""       // the window it belongs to (for the same reader)
    readonly property int lineMin: Theme.s8
    readonly property int lineMax: 4 * Theme.s10
    readonly property real lineW: Math.max(g.lineMin, Math.min(g.lineMax, Math.round(g.span)))
    // 1.5 px where the screen's grid has it (3 device pixels at 2x); otherwise the whole pixel below. Never half a row.
    readonly property real lineH: Math.max(1, Math.floor(1.5 * g.dpr)) / g.dpr
    readonly property int dotD: Theme.s2
    readonly property int breaths: 3
    function snap(v) { return Math.round(v * g.dpr) / g.dpr; }
    // read-outs (what is on screen right now), for `winbar`-style checks and the tests
    readonly property real lineShown: line.opacity
    readonly property real dotShown: dot.opacity
    readonly property real dotX: dot.x
    readonly property real lineX: line.x
    readonly property bool breathing: breathe.running

    width: g.lineW + 2 * (g.dotD + Theme.s2)
    height: g.dotD + 2
    visible: line.opacity > 0 || dot.opacity > 0

    // ── sound: the hairline ───────────────────────────────────────────────
    Item {
        id: line
        x: g.snap((g.width - g.lineW) / 2)
        y: g.snap((g.height - g.lineH) / 2)
        width: g.lineW
        height: g.lineH
        opacity: g.sound ? (g.dim ? Theme.aInactive : 1) : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
        Rectangle { x: -1; y: -1; width: parent.width + 2; height: parent.height + 2; color: Theme.keepVoid_ }
        Rectangle { anchors.fill: parent; color: FaceKit.text }
    }

    // ── wants: the dot (at the hairline's left end, or alone under the middle of the title) ──
    Item {
        id: dot
        x: g.snap(g.sound ? line.x - Theme.s2 - g.dotD : (g.width - g.dotD) / 2)
        y: g.snap((g.height - g.dotD) / 2)
        width: g.dotD
        height: g.dotD
        opacity: g.wants ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
        Rectangle { x: -1; y: -1; width: parent.width + 2; height: parent.height + 2; radius: width / 2; color: Theme.keepVoid_ }
        Rectangle { id: dotInk; anchors.fill: parent; radius: width / 2; color: FaceKit.text }
    }

    // Three slow breaths when a window starts asking, then still. Never while idle, never under Reduce motion.
    SequentialAnimation {
        id: breathe
        loops: g.breaths
        NumberAnimation { target: dotInk; property: "opacity"; to: Theme.aRule; duration: Theme.durSettle; easing.type: Easing.InOutSine }
        NumberAnimation { target: dotInk; property: "opacity"; to: 1; duration: Theme.durSettle; easing.type: Easing.InOutSine }
        onStopped: dotInk.opacity = 1
    }
    onWantsChanged: {
        if (g.wants && !g.still) breathe.restart();
        else breathe.stop();
    }
}
