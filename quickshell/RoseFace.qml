// RoseFace.qml - ONE face, two materials (rose-wide-1206, decision #97). A drop-in for the SmoothRect (or, `plain`,
// the Rectangle) a control used to wear:
//   Theme.rose off   the same SmoothRect / Rectangle with the same `color`, `radius` and `border`: today's look
//   Theme.rose on    the ROSE plate (RimLight): bind `hot`, `on`, `pressed`; `color` and `border` are not read
// Only ONE of the two exists at a time. Children sit on top, as they did on the SmoothRect. A press sinks the whole
// plate 1 px, content included (`sink`). Nothing runs per frame (RimLight: Behaviors on state changes only).
import QtQuick

Item {
    id: f
    // today's face
    property real radius: Theme.r1
    property color color: "transparent"
    readonly property SmoothBorder border: SmoothBorder {}
    property bool plain: false
    // the ROSE plate (RimLight's own words)
    property bool on: false
    property bool hot: false
    property bool pressed: false
    property bool still: false
    property bool heat: false
    property bool small: false
    property bool carved: false
    property bool inkBody: true
    property bool ignite: true
    property bool sink: true
    property real spillA: 1
    property real roseRadius: Theme.rIn
    property real rimRest: f.heat ? 0.62 : Theme.rimRest
    property real litHover: f.heat ? 0.55 : Theme.litHover
    property real rimFloor: 0
    property bool bleedPool: false         // 12-11 sw-shell: a flat chip / button (plain) is a pool under bleed: nothing at rest, a pool under the pointer, the deepest pool when on
    property bool bare: false              // 12-11 black-from-the-glass: the caller draws this control's pools itself (children still show)
    property bool raised: false            // 12-11 three blacks: the plate rests on RAISED (a button), not BODY

    // The shell builds every app window at start-up. The faces (either look) are made the first time they can be SEEN (the item
    // and its window are both up) and then kept: thousands of plates for windows nobody opened cost 200 MB.
    readonly property bool _onScreen: f.visible && f.Window.window !== null && f.Window.window.visible
    property bool _made: false
    on_OnScreenChanged: if (f._onScreen && !f._made) FacePace.make(f)      // many at once: a few ms per frame (settings-freeze-1212)

    transform: Translate { y: Theme.rose && f.sink && !f.asField && f.pressed && !f.still ? 1 : 0 }
    // asWell: a surface that HOLDS data (a list, a page, a log): the carved well, light pooled on its floor
    property bool asWell: false
    // one-surface-1212: a data well is a SURFACE inside a panel, so on the one-surface glass it is not drawn (its list, page or
    // log is printed on the panel's glass). `wellKeep: true` = this well is the black behind a PICTURE (a photo, a map, a page
    // preview): content black, which stays.
    property bool wellKeep: false
    property real poolA: 0.45
    // asField: a box you type in: the same well with a rim that wakes; `edgeInk` is its focus / error / chosen line
    property bool asField: false
    property color edgeInk: "transparent"
    property int edgeInkW: 1
    // asRow: a list row. Nothing at rest; hover = the lavender wash and the rim (HoverWash); chosen = the rim
    // and `rowLit` of the light, so the small print on the row still reads
    property bool asRow: false
    property bool rowMarker: true           // the chosen row's thin ice marker on its left edge
    property real rowLit: 0.50
    property bool _woke: false
    onHotChanged: if (f.hot) f._woke = true
    onOnChanged: if (f.on) f._woke = true
    Component.onCompleted: {
        if (f.hot || f.on) f._woke = true;
        if (f._onScreen) f._made = true;
    }
    // ONE loader holds whichever face is worn
    Loader {
        anchors.fill: parent
        active: f._made && !f.bare && (!Theme.rose || !f.asRow || f._woke || f._bleedFace)       // a rose row has nothing until it is first touched
        sourceComponent: f._bleedFace ? bleedFace : !Theme.rose ? (f.plain ? plainFace : smoothFace) : f.asRow ? rowFace : f.asWell ? wellFace : (f.carved || f.asField) ? inputFace : plateFace
    }
    Loader {
        anchors.fill: parent
        active: Theme.rose && f._made && !f.bare && !f._bleedFace && f.edgeInk.a > 0 && !f.asRow
        sourceComponent: edgeFace
    }
    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed): a data well, a field or a list row is a black pool (no rim, no hairline,
    // no carved lip): a well / field = the deep pool (hover deepens, a field's focus = a 1.5 px white ring), a row = nothing
    // at rest, a pool under the pointer, the deepest pool when chosen. Everything else keeps its own face.
    readonly property bool _bleedFace: Theme.mxBleed && (f.asWell || f.asField || f.asRow || f.carved || (f.bleedPool && f.plain))
    Component { id: bleedFace
        MbPool { readonly property bool chip: f.bleedPool && f.plain && !f.asRow && !f.asWell && !f.asField && !f.carved
            kind: (f.asRow || chip) ? (f.on ? "deep" : "none") : "deep"; radius: f.radius > 0 ? f.radius : f.roseRadius
            plain: f.asWell && !f.asField && !f.asRow && !f.carved && !f.wellKeep
            wear: f.asWell; feather: f.asWell ? null : Theme.mbRow
            hover: (f.asRow || chip) ? (f.hot && !f.on) : (f.hot && !f.asWell); focused: f.asField && f.edgeInk.a > 0 }
    }
    // field-rest-edge-1212: a box you type in shows its shape at REST: a white hairline (Theme.fieldRimRest), more under the
    // pointer, and none while the focus / error / chosen line (`edgeInk`) is drawn - that ring is the field's focus look, unchanged.
    Loader { active: f._bleedFace && f.asField && !f.bare && f.edgeInk.a <= 0; visible: active; anchors.fill: parent
        sourceComponent: FieldRim { radius: f.radius > 0 ? f.radius : f.roseRadius; hot: f.hot; focused: false } }
    Component { id: smoothFace
        SmoothRect { radius: f.radius; color: f.color; border.width: f.border.width; border.color: f.border.color } }
    Component { id: plainFace
        Rectangle { radius: f.radius; color: f.color; border.width: f.border.width; border.color: f.border.color } }
    Component { id: wellFace
        RoseWell { mx: Theme.mx; radius: f.roseRadius; poolA: f.poolA } }
    // Midnight Ink: a list / menu row is a tile row: hover brightens it to matteControlHover (no rim, no glow); the chosen row is
    // the same brighter tile with a thin ice marker on its left edge
    Component { id: rowFace
        Item {
            Rectangle { anchors.fill: parent; radius: f.roseRadius; antialiasing: true
                color: Theme.matteControlHover
                border.width: Theme.threeBlacks ? 1 : 0          // 12-11 three blacks: Raised + its graphite hairline
                border.color: f.on && !f.rowMarker ? Theme.tbOnFlat : Theme.tbEdgeRaised
                opacity: f.on ? 1 : (f.hot ? (f.pressed ? 0.7 : 1) : 0)
                Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                LitRim { mx: Theme.mx; visible: Theme.threeBlacks && Theme.litRims && f.on && !f.rowMarker; anchors.fill: parent; radius: f.roseRadius; on: true; hot: f.hot } }
            Rectangle { visible: f.on && f.rowMarker; x: 0; y: Math.min(8, parent.height / 4); width: 2; height: parent.height - 2 * y; radius: 1
                color: Theme.threeBlacks ? Theme.tbOnMark : Theme.accentIceDim }
        } }
    // Midnight Ink: what you type in or toggle is a small matte well; the caret / hover wakes its quiet ice edge
    // polish-1207 P1: a field / carved control is CONTROL-sized, so it takes the mock's `--hairStrong` edge
    // (`.field`, `.cb`, `.radio`); the big data wells keep `--hair`. Before this a Filter box read as empty space.
    Component { id: inputFace
        MatteWell { mx: Theme.mx; radius: f.roseRadius; grain: false; strong: true; ringed: f.hot && !f.asField; focused: f.asField && f.hot } }
    Component { id: plateFace
        RimLight { mx: Theme.mx
            radius: f.roseRadius
            on: f.on; hot: f.hot; pressed: f.pressed; still: f.still; heat: f.heat
            small: f.small || f.asField; well: f.carved || f.asField; body: f.inkBody; ignite: f.ignite; spill: f.asField ? 0 : f.spillA
            rimRest: f.rimRest; litHover: f.asField ? 0 : f.litHover; rimFloor: f.asField ? 0.34 : f.rimFloor
            raised: f.raised
        } }
    Component { id: edgeFace
        SmoothRect { radius: f.roseRadius; color: "transparent"; border.width: f.edgeInkW; border.color: f.edgeInk } }
}
