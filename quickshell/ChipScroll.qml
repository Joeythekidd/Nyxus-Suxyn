// Nyxus Suxyn — edgeless scroll for the desktop widgets.
//
// Owner, 2026-11-27, about the scrolling in the widgets: "it looked like it was
// just there, nothing around it or a scroll bar ... like edgeless".
//
// So this is a bare Flickable that sits directly on the widget's glass:
//   · no rail, no frame, no well, no background of its own
//   · wheel and drag both move it; it stops at the ends (no bounce)
//   · it only takes the pointer when there is something to scroll
//   · where content is hidden past an edge, the content DISSOLVES over the last
//     `fadePx` pixels. That is a multiply on the content's own alpha
//     (shaders/edge_fade.frag), so nothing is painted over the glass: no band,
//     no colour change, no line where text is cut. At the very top the top edge
//     shows nothing; at the very bottom the bottom edge shows nothing.
//
// Cost. A list that fits is an ordinary Flickable: no layer, no shader. Only a
// list that overflows is drawn through one small layer, and Qt re-draws a layer
// only when what is inside it changes. Standing still it costs nothing.
//
// The same recipe as KCALB's sheet (a clipped Flickable inside the glass,
// StopAtBounds, interactive only when it overflows), plus the dissolve.
//
// Use: put it inside the card's own padding and give it a height. `chip` is the
// WidgetChip it lives in: while the pointer is over a list that can scroll, the
// card's drag-to-move stands down so a drag scrolls the list instead.
// (ScrollRail stays everywhere else in the shell; this is for the widgets.)
import QtQuick

Flickable {
    id: sc

    property int fadePx: 14
    property bool horizontal: false
    property var chip: null
    // One wheel notch on a horizontal strip moves this many pixels.
    property int wheelStep: 48

    readonly property real span: sc.horizontal ? sc.width : sc.height
    readonly property real extent: sc.horizontal ? sc.contentWidth : sc.contentHeight
    readonly property real offset: sc.horizontal ? sc.contentX : sc.contentY
    readonly property bool overflow: sc.extent > sc.span + 0.5
    readonly property bool moreBefore: sc.overflow && sc.offset > 0.5
    readonly property bool moreAfter: sc.overflow && sc.offset < sc.extent - sc.span - 0.5

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    boundsMovement: Flickable.StopAtBounds
    flickableDirection: sc.horizontal ? Flickable.HorizontalFlick : Flickable.VerticalFlick
    interactive: sc.overflow
    // Rest on whole pixels: a list parked on a half pixel is soft text.
    pixelAligned: true

    // 0..1, eased, so an edge melts in and out instead of popping.
    property real fadeBefore: sc.moreBefore ? 1 : 0
    property real fadeAfter: sc.moreAfter ? 1 : 0
    Behavior on fadeBefore { NumberAnimation { duration: Theme.durQuick } }
    Behavior on fadeAfter { NumberAnimation { duration: Theme.durQuick } }

    layer.enabled: sc.overflow
    layer.textureSize: Theme.texSize(width, height)
    layer.smooth: false
    layer.effect: ShaderEffect {
        property real before: sc.span > 0 ? sc.fadeBefore * sc.fadePx / sc.span : 0
        property real after: sc.span > 0 ? sc.fadeAfter * sc.fadePx / sc.span : 0
        property real horiz: sc.horizontal ? 1 : 0
        fragmentShader: Qt.resolvedUrl("shaders/edge_fade.frag.qsb")
    }

    // A strip that runs sideways still answers the ordinary (vertical) wheel.
    WheelHandler {
        enabled: sc.horizontal && sc.overflow
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: function (ev) {
            var d = ev.angleDelta.y !== 0 ? ev.angleDelta.y : ev.angleDelta.x;
            var to = Math.max(0, Math.min(sc.contentWidth - sc.width,
                                          (stripGlide.running ? stripGlide.to : sc.contentX)
                                          - d / 120 * sc.wheelStep));
            stripGlide.to = Math.round(to);
            stripGlide.restart();
        }
    }
    NumberAnimation {
        id: stripGlide
        target: sc
        property: "contentX"
        duration: Theme.durQuick
        easing.type: Easing.OutCubic
    }

    // The card's own drag-to-move stands down while the pointer is on a list
    // that can scroll, so the drag goes to the list.
    HoverHandler { id: over }
    Binding {
        target: sc.chip
        property: "scrollHold"
        value: true
        when: sc.chip !== null && sc.overflow && over.hovered
        restoreMode: Binding.RestoreBindingOrValue
    }
}
