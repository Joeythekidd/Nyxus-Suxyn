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
    readonly property var _f: p.feather ? p.feather : (p.hover || p.pressed) ? Theme.mbHover
                            : p.kind === "deep" ? Theme.mbDeepF
                            : p.kind === "dish" ? Theme.mbDish
                            : p.kind === "soft" ? Theme.mbSoft
                            : p.kind === "chip" ? Theme.mbChip : Theme.mbTile
    readonly property color _fill: (p.hover || p.pressed) ? Theme.mbK0
                                 : p.kind === "tile" ? Theme.mbK1
                                 : p.kind === "soft" ? Theme.mbK2 : Theme.mbK0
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
    property color fill: p._fill
    property real blurB: p._f[0]
    property real spreadS: p._f[1]
    readonly property real _rest: p._rich && p.kind === "soft" && !p.hover && !p.pressed ? 0.55 : 1     // a resting button: half the lift
    property real featherA: p._on ? p._f[2] * p._rest : 0
    property real bodyA: p._on ? p._rest : 0
    Behavior on fill { enabled: Theme.mbHoverMs > 0; ColorAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
    Behavior on blurB { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
    Behavior on spreadS { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
    Behavior on featherA { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
    Behavior on bodyA { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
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
    Component.onCompleted: {
        if (p.seed !== 0) { p._seed = p.seed; return; }
        // where it stands: its place among its siblings, and its parents' places, ten levels up (no geometry: a
        // layout that shifts must not move the pattern)
        var h = 17, it = p;
        for (var d = 0; d < 10 && it && it.parent; d++) {
            var ch = it.parent.children, ix = 0;
            for (var i = 0; i < ch.length; i++) if (ch[i] === it) { ix = i; break; }
            h = (h * 31 + ix * 7 + 3) % 65521;
            it = it.parent;
        }
        p._seed = h + 1;
    }
    Image { id: wearNoise; visible: false; source: p._wl > 0 || Theme.mbGlass ? Qt.resolvedUrl("textures/mbwear-noise.png") : "" }
    // BLACK GLASS: the pool as a body of glass (one static shader over the pool and its feather; no layer)
    property real sink: (p.hover || p.pressed || p.kind === "deep" || p.kind === "dish" || p.kind === "chip" || p.kind === "none") ? 1 : 0
    property real inset: p.pressed ? 1 : 0
    Behavior on sink { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
    Behavior on inset { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutQuad } }
    Item {
        id: ink
        visible: !Theme.mbGlass
        x: -p._pad; y: -p._pad; width: p.width + 2 * p._pad; height: p.height + 2 * p._pad
        layer.enabled: p._wl > 0 && !Theme.mbGlass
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
            visible: p.featherA * p.strength > 0.004 && p.width > 0 && p.height > 0
            x: p._pad; y: p._pad; width: p.width; height: p.height
            radius: p._r
            spread: p.spreadS + p.blurB * Theme.mbSpreadK
            blur: p.blurB * Theme.mbBlurK
            color: Qt.rgba(p.fill.r, p.fill.g, p.fill.b, p.featherA * p.strength)
        }
        Rectangle { visible: p.bodyA * p.strength > 0.004; x: p._pad; y: p._pad; width: p.width; height: p.height; radius: p._r; antialiasing: true
            color: Qt.rgba(p.fill.r, p.fill.g, p.fill.b, p.bodyA * p.strength) }
    }
    // keyboard focus: outline 1.5px solid #fff, offset 3px
    Rectangle { visible: p.focused; anchors.fill: parent; anchors.margins: -4.5; radius: p._r + 4.5; antialiasing: true
        color: "transparent"; border.width: 1.5; border.color: Theme.mbW }
    Item { id: inner; anchors.fill: parent }
    // the glass itself. Declared LAST and drawn first (z -1): a pool's wear pattern is seeded from each item's place
    // among its siblings, so nothing may be added in front of `inner` (a pool inside a pool would get another pattern)
    Loader {
        z: -1
        anchors.fill: parent
        active: Theme.mbGlass
        sourceComponent: MbGlass {
            radius: p._r; sink: p.sink; inset: p.inset
            bodyA: p.bodyA * p.strength; featherA: p.featherA * p.strength
            blurB: p.blurB; spreadS: p.spreadS
            wearLevel: p._wl; reading: p.reading; seed: p._seed; grain: wearNoise
        }
    }
}
