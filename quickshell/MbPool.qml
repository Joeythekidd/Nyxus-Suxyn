// MbPool.qml - BLACK FROM THE GLASS kit: a pool of black that bleeds out of the glass. A solid fill plus a soft feather
// of the SAME colour outward, so the shape has NO EDGE: no rim, no lip, no highlight, no shadow of another colour.
//   kind "tile"  a tile pool (#030203): a world-clock tile, a gauge tile, a consumer tile, a row
//   kind "deep"  the deep pool (#000): the clock face, a graph bed, the core bed - it can sit inside a tile pool
//   kind "dish"  a round deep pool inside a tile (the gauge dish); give it radius = width / 2
//   kind "soft"  a small quiet pool (#060506)
//   kind "chip"  a small deep chip inside a pool (an icon's disc, a key)
//   kind "none"  no pool at rest: only `hover` draws one (a key or a row that answers the pointer)
// `hover` = under the pointer / chosen: the pool goes to pure black and spreads (the spec's hover), eased over
// Theme.mbHoverMs (0 under Reduce motion). `focused` = keyboard focus: a 1.5 px white ring, 3 px off.
// The feather is one RectangularShadow (the spec's CSS box-shadow `0 0 B S colour`: spread S, blur Theme.mbBlurK x B):
// static, nothing per frame, no layer.
// BLACK GLASS (Theme.mbGlass, settings theme_black_glass, default on): the pool is drawn by MbGlass instead - a body of
// thick dark glass made of Onyx and Jet only, with the same feather, its own edge melting into it. "tile" and "soft"
// are BODIES (a Jet face, a dark rim, a deeper core); "deep", "dish", "chip", "none" and any pool under the pointer,
// pressed or chosen are RECESSES (an Onyx core, where a reading sits). The kinds, the properties and the feathers are
// the same, so a caller changes nothing. One static shader per pool: no layer, no blur of what is behind, no clock.
// `pressed` = held down: the deepest pool, settled 1 px in. `sink` (0 body .. 1 recess) and `inset` (px) follow the
// kind and the state by themselves; a caller may bind them (a body that must read as a bed, or the other way).
// States: rest / `hover` (deepens and spreads) / `pressed` / `focused` (white ring) / `strength` < 1 (disabled: lower,
// never grey) / chosen = `hover: true` plus the caller's white point (MbDot).
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

Item {
    id: p
    property string kind: "tile"
    property real radius: 14
    property bool hover: false
    property bool focused: false
    property bool pressed: false
    property real strength: 1                    // scales the pool's opacity as a whole (a faded / disabled thing)
    default property alias content: inner.data
    readonly property real _r: Math.max(0, Math.min(p.radius, Math.min(p.width, p.height) / 2))
    property var feather: null                   // a caller's own [blur, spread, alpha] (a pool in a tight list: Theme.mbRow)
    // richglass-1212: `plain` = this pool only stands behind a reading or a glyph. On the rich glass it is not drawn at rest (it
    // showed as a ghost box); under the pointer, pressed or chosen it is the plum lift. A tile, chip or dish is plain unless told.
    // one-surface-1212 (the owner 12-12, "one glass surface per panel"): the same holds on EVERY glass under Theme.oneSurface. A
    // plain pool is a SURFACE inside a panel (a section, a row, a tile, a bed, a dish, a glyph's disc): at rest it is not drawn,
    // so its content is printed on the panel's one glass. `plain: false` is for a CONTROL's own body (a button, a field, a
    // switch) and for a chosen state: those are content and keep their look.
    property bool plain: p.kind === "tile" || p.kind === "chip" || p.kind === "dish"
    readonly property bool _rich: Theme.glassRich && Theme.mbGlass
    readonly property bool _bare: p.plain && (p._rich || Theme.oneSurface)
    readonly property bool _on: p.hover || p.pressed || (p.kind !== "none" && !p._bare)
    readonly property real _rest: p._rich && p.kind === "soft" && !p.hover && !p.pressed ? 0.55 : 1     // a resting button: half the lift
    // WORN (Theme.mbWear 1-3): the fill AND its feather are drawn into one layer, and that layer's alpha is thinned
    // in soft seeded patches (shaders/mbwear.frag) so the real glass shows through - one mask over both, so no darker
    // ring is left round a lighter middle. Static: the layer is redrawn only when the pool changes. At wear 0 there is
    // no layer and no texture: the pool is drawn exactly as before.
    property bool wear: true                     // false: this pool never wears
    property bool reading: p.kind === "deep" || p.kind === "dish"   // it holds a reading: wear only at its outer rim
    property int seed: 0                         // its own pattern; 0 = from where it stands in the tree (the same every launch)
    readonly property int _wl: p.wear && !p._rich && p._on && p.width > 0 && p.height > 0 ? Theme.mbWear : 0
    readonly property int _pad: Theme.mbWearPad
    property int _seed: 0
    // settings-freeze-1212: the walk up the tree runs only for a pool that can wear
    property bool _ready: false
    property bool _seeded: false
    readonly property bool _wears: p.wear && !p._rich && Theme.mbWear > 0
    Component.onCompleted: { p._wake(false); p._ready = true; if (p._wears) p._plant(); }
    on_WearsChanged: if (p._ready && p._wears && !p._seeded) p._plant()
    onSeedChanged: if (p._seeded) p._plant()
    function _plant() {
        p._seeded = true;
        if (p.seed !== 0) { p._seed = p.seed; return; }
        // where it stands: its place among its siblings, and its parents' places, ten levels up (no geometry: a
        // layout that shifts must not move the pattern)
        var h = 17, it = p;
        for (var d = 0; d < 10 && it && it.parent; d++) {
            if (it.parent.seedPass === 1 && it.parent.parent) it = it.parent;          // a Loader standing where its item stood
            var ch = it.parent.children, ix = 0;
            if (it.seedSlot !== undefined) ix = it.seedSlot;
            else for (var i = 0; i < ch.length; i++) if (ch[i] === it) { ix = i; break; }
            h = (h * 31 + ix * 7 + 3) % 65521;
            it = it.parent;
            if (it.parent && it.parent.seedPass === 2) it = it.parent.parent;      // CardLoader: its Item and itself do not count
        }
        p._seed = h + 1;
    }
    // sink 0 = a body .. 1 = a recess; inset = px drawn in (a caller may bind them)
    property real sink: (p.hover || p.pressed || p.kind === "deep" || p.kind === "dish" || p.kind === "chip" || p.kind === "none") ? 1 : 0
    property real inset: p.pressed ? 1 : 0

    // settings-freeze-1212 (the owner 12-12, "instant"): THE INK IS BUILT WHEN IT IS FIRST DRAWN. A pool that draws nothing at
    // rest (a plain tile on the one glass, kind "none") is two items and no shader, no feather, no image, no animation: a
    // Settings page held 250 of them. The first time it is asked to draw (the pointer, a press, a choice) its ink is built
    // AT REST and then told the state, so it eases in exactly as it did when it stood there hidden.
    property bool _late: false                   // the ink was asked for after the pool was made: it starts at rest and eases in
    property bool _inked: false                  // once drawn it stays (it eases out again, and the next hover costs nothing)
    on_OnChanged: p._wake(p._ready)
    onStrengthChanged: p._wake(false)            // (a pool held at strength 0 is not drawn either: the switch's own pill covers it)
    function _wake(late: bool) { if (p._on && p.strength > 0 && !p._inked) { p._late = late; p._inked = true; } }
    // keyboard focus: THE one outline (FocusRing.qml), 3 px clear of the pool's feathered edge. Built only while focused.
    Loader { active: p.focused; visible: active; anchors.fill: parent
        sourceComponent: FocusRing { active: true; radius: p._r; gap: 3 } }
    // `seedSlot`: a pool's wear pattern is seeded from each item's place among its siblings. `inner` was the fourth item before
    // settings-freeze-1212, and the pattern of a pool inside a pool must not change.
    Item { id: inner; readonly property int seedSlot: 3; anchors.fill: parent }
    // the ink itself, under the content (in High contrast with the outline over it: `hcInk`)
    Loader {
        id: inkLoad
        z: -1
        anchors.fill: parent
        active: p._inked || p._rim
        sourceComponent: Theme.highContrast ? hcInk : Theme.mbGlass ? glassInk : flatInk
        onLoaded: p._go(item)
    }
    function _go(ink) { ink.live = true; }
    // T-0209: HIGH CONTRAST draws an outline round every tile and control (the look itself has no edges): a grey line at rest,
    // white under the pointer, pressed or chosen. A pool that only stands behind a glyph ("chip", "dish", "none") has none at rest.
    // Only High contrast builds it: everywhere else a pool is born without it (scripts/check-freeze.py, rule 4).
    readonly property bool _rim: Theme.highContrast && p.strength > 0 && (p.hover || p.pressed || p.kind === "tile" || p.kind === "soft" || p.kind === "deep")
    Component {
        id: hcInk
        Item {
            property bool live: false            // (the ink in it goes live by itself)
            Loader { anchors.fill: parent; active: p._inked; sourceComponent: Theme.mbGlass ? glassInk : flatInk; onLoaded: p._go(item) }
            Rectangle {
                id: hcRim
                readonly property int out: p.plain && p.width < 110 ? 3 : 0      // a narrow tile's line stands clear of its words, which may run to its edge; a wide one stays inside what may clip it
                visible: p._rim
                anchors.fill: parent; anchors.margins: -hcRim.out
                color: "transparent"; radius: p._r + (p._r > 0 ? hcRim.out : 0); antialiasing: true; border.width: p.hover || p.pressed ? 2 : 1
                border.color: p.hover || p.pressed ? Theme.mbW : p.plain ? Theme.hcLine : Theme.hcEdge
            }
        }
    }
    // what the ink goes to: the pool's own state, or (until a late ink has been built: `live` false) the pool at rest
    function _fOf(hot: bool): var {
        return p.feather ? p.feather : hot ? Theme.mbHover
             : p.kind === "deep" ? Theme.mbDeepF
             : p.kind === "dish" ? Theme.mbDish
             : p.kind === "soft" ? Theme.mbSoft
             : p.kind === "chip" ? Theme.mbChip : Theme.mbTile;
    }
    // BLACK GLASS: the pool as a body of glass (one static shader over the pool and its feather; no layer)
    Component {
        id: glassInk
        Item {
            id: gk
            property bool live: !p._late
            readonly property var f: p._fOf(gk.live && (p.hover || p.pressed))
            property real blurB: gk.f[0]
            property real spreadS: gk.f[1]
            property real featherA: gk.live && p._on ? gk.f[2] * p._rest : 0
            property real bodyA: gk.live && p._on ? p._rest : 0
            property real sink: gk.live ? p.sink : (p.kind === "tile" || p.kind === "soft") ? 0 : 1
            property real inset: gk.live ? p.inset : 0
            Behavior on blurB { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
            Behavior on spreadS { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
            Behavior on featherA { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
            Behavior on bodyA { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
            Behavior on sink { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
            Behavior on inset { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutQuad } }
            Image { id: glassNoise; visible: false; source: Qt.resolvedUrl("textures/mbwear-noise.png") }
            MbGlass {
                anchors.fill: parent
                radius: p._r; sink: gk.sink; inset: gk.inset
                bodyA: gk.bodyA * p.strength; featherA: gk.featherA * p.strength
                blurB: gk.blurB; spreadS: gk.spreadS
                wearLevel: p._wl; reading: p.reading; seed: p._seed; grain: glassNoise
            }
        }
    }
    // without the black glass: the flat fill and its feather, worn through one layer
    Component {
        id: flatInk
        Item {
            id: fk
            property bool live: !p._late
            readonly property var f: p._fOf(fk.live && (p.hover || p.pressed))
            property real blurB: fk.f[0]
            property real spreadS: fk.f[1]
            property real featherA: fk.live && p._on ? fk.f[2] * p._rest : 0
            property real bodyA: fk.live && p._on ? p._rest : 0
            property color fill: fk.live && (p.hover || p.pressed) ? Theme.mbK0 : p.kind === "tile" ? Theme.mbK1 : p.kind === "soft" ? Theme.mbK2 : Theme.mbK0
            Behavior on fill { enabled: Theme.mbHoverMs > 0; ColorAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
            Behavior on blurB { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
            Behavior on spreadS { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
            Behavior on featherA { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
            Behavior on bodyA { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
            Image { id: wearNoise; visible: false; source: p._wl > 0 ? Qt.resolvedUrl("textures/mbwear-noise.png") : "" }
            Item {
                id: ink
                x: -p._pad; y: -p._pad; width: p.width + 2 * p._pad; height: p.height + 2 * p._pad
                layer.enabled: p._wl > 0
                layer.smooth: true
                layer.effect: ShaderEffect {
                    property var grain: wearNoise
                    property real e0: Theme.mbWearEdge[p._wl]
                    property real base: p.reading ? 0 : Theme.mbWearBase[p._wl]
                    property real cut: Theme.mbWearCut[p._wl]
                    property real depth: Theme.mbWearDepth[p._wl]
                    property real rim: p.reading ? 1 : 0
                    property real pad: p._pad
                    property vector2d size: Qt.vector2d(ink.width, ink.height)
                    property vector2d seed: Qt.vector2d((p._seed * 37) % 256, (p._seed * 101 + 59) % 256)
                    fragmentShader: Qt.resolvedUrl("shaders/mbwear.frag.qsb")
                }
                RectangularShadow {
                    visible: fk.featherA * p.strength > 0.004 && p.width > 0 && p.height > 0
                    x: p._pad; y: p._pad; width: p.width; height: p.height
                    radius: p._r
                    spread: fk.spreadS + fk.blurB * Theme.mbSpreadK
                    blur: fk.blurB * Theme.mbBlurK
                    color: Qt.rgba(fk.fill.r, fk.fill.g, fk.fill.b, fk.featherA * p.strength)
                }
                Rectangle { visible: fk.bodyA * p.strength > 0.004; x: p._pad; y: p._pad; width: p.width; height: p.height; radius: p._r; antialiasing: true
                    color: Qt.rgba(fk.fill.r, fk.fill.g, fk.fill.b, fk.bodyA * p.strength) }
            }
        }
    }
}
