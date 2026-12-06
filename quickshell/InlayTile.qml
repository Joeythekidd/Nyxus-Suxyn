pragma ComponentBehavior: Bound
// Nyxus Suxyn — one bar tile as LAYERED GLASS, drawn inside the seam window.
//
// Style (owner 2026-11-30, icon-style-ref): translucent glossy glass, a bright rim that runs COOL to WARM, the glyph
// lit from inside, cool + warm on every tile ("one roof"). Layers, bottom to top:
//   1 dark floor + the widgets' own Pane/CutRect swell (so it is the same glass as the rest of the system)
//   2 a translucent body tint: cool at the top, a little plum, warm copper at the foot
//   3 the seam's REAL paint seen through the glass (shaders/inlay_glow.frag) — this is why it lives in this window
//   4 GlassEdge + MirrorEdge (the stack's own light on the rim)
//   5 the rim light, cool to warm (shaders/inlay_rim.frag), brighter on hover
//   6 the glyph, house glyph lit cool-to-warm (shaders/inlay_glyph.frag) over a soft glow of itself
// This item has no input; the Top window (Bar.qml) still owns hover, clicks and captions.
import QtQuick
import QtQuick.Effects
import "SetIcons.js" as SetIcons

Item {
    id: t
    property string glyphName: ""
    property string markUrl: ""
    property color cool: Theme.tealGlow
    property color warm: Theme.copper       // burnt copper (Theme token)
    property color tone: cool
    property bool hot: false
    property bool on: false
    property real rv: 1
    property var paintTex: null
    property real paintFade: 1              // the paint's own fade (music up), applied to layer 3 only
    property real paintW: 1920
    property real paintH: 168
    property real px: 0
    property real py: 0
    property int size: 40
    property int rad: 11
    property int glyphPx: 26               // the glyph's box; a tile that grows on hover passes its hover size
    property real lift: 0
    default property alias extra: slot.data
    // Phase 10: with `bar_swirl_air` off (the default) or "open", the paint under the tiles is the plain bright
    // swirl, not the dark fog the tiles were tuned on ("fog" / "bar"). Added as light at full strength through a
    // translucent body, it bleached the tiles pale and the glyphs washed out (owner-visible on the Alienware sync
    // check). In those modes the glass gets a dark under-floor and the paint is let through at about a third,
    // so the tile reads as the same dark lit glass in every mode.
    readonly property bool brightPaint: Prefs.barSwirlAir !== "fog" && Prefs.barSwirlAir !== "bar"

    width: size; height: size
    opacity: rv
    visible: rv > 0.004
    transform: Translate { y: Math.round((1 - t.rv) * 8) - t.lift }

    // ── IDLE COST: THE STILL LAYERS ARE DRAWN ONCE (Q-002d, 2026-12-05) ───────────────────────────────────
    // These tiles sit in the bar seam's window, which draws a new picture for every fog step (~82 a second at
    // 165 Hz). Every one of those used to draw each tile as ~13 separate items (floor, pane, two gradients, glow,
    // glass edge x2, mirror, rim, glyph, glyph blur): ~80 of the seam's ~100 draws a frame (fence census). Only the
    // glow (layer 3) changes with the fog; the layers under it and over it are still. So each still group renders
    // into its own texture (an item layer: Qt re-renders it only when something inside changes) and is drawn as one
    // quad: 3 draws a tile instead of ~13.
    // The stack, its order and every layer in it are unchanged (decision #20, plum layered look): premultiplied
    // "over" is associative, so the cached group composites to the same picture (measured: see the Q-002d
    // hand-back). The cache is used only at rest (fully revealed, not hovered, not changing size): while the tile
    // reveals, is hovered or grows it draws layer by layer exactly as before. Whole device pixels only (a group
    // texture drawn at a fractional scale would be resampled).
    property bool cacheStill: true
    property bool still: true               // false while the host animates this tile's size
    property int overPad: 8                 // how far layer 6 reaches past the tile (the glyph's blur: 7 px)
    readonly property bool _cache: cacheStill && still && !hot && rv >= 0.999 && scale === 1
                                   && Theme.dpr === Math.round(Theme.dpr)

    Item {
        id: under
        anchors.fill: parent
        layer.enabled: t._cache
        layer.textureSize: Theme.texSize(width, height)
        // 0 · bright-paint modes only: the dark under-floor that keeps the glass from going milky
        SmoothRect {
            anchors.fill: parent; radius: t.rad
            visible: t.brightPaint
            color: Theme.soften(Theme.void_, 0.72)
        }
        // 1 · floor + swell
        Pane { anchors.fill: parent; elevation: 1; bloomAtRest: false; fill: Theme.panelMid; radius: t.rad; focusLevel: t.hot ? 0.45 : 0 }
        CutRect {
            anchors.fill: parent; radius: t.rad
            gradTop: Theme.swellGroundTop; gradMid: Theme.swellGroundMid; gradFoot: Theme.swellGroundFoot
        }
        // 2 · the translucent body: frosted tint, cool above, copper at the foot
        CutRect {
            anchors.fill: parent; radius: t.rad
            gradTop:  Qt.rgba(t.cool.r, t.cool.g, t.cool.b, t.hot ? 0.36 : 0.26)
            gradMid:  Qt.rgba(0.67, 0.31, 0.82, t.hot ? 0.18 : 0.12)
            gradFoot: Qt.rgba(t.warm.r, t.warm.g, t.warm.b, t.hot ? 0.38 : 0.26)
            gradMidPos: 0.55
        }
    }

    // 3 · the real paint, through the glass. It fades with the paint itself (`paintFade`, music mode): the shader
    // multiplies its added light by qt_Opacity, so this scales it exactly and the glass is clear at 0.
    ShaderEffect {
        anchors.fill: parent
        visible: t.paintTex !== null && Prefs.swirlEnabled
        opacity: t.paintFade
        fragmentShader: Qt.resolvedUrl("shaders/inlay_glow.frag.qsb")
        property var uPaint: t.paintTex
        property vector2d uSize: Qt.vector2d(width, height)
        property vector4d uRect: Qt.vector4d(t.px / t.paintW, t.py / t.paintH, t.width / t.paintW, t.height / t.paintH)
        property vector3d uTone: Qt.vector3d(t.tone.r, t.tone.g, t.tone.b)
        property real uStrength: t.brightPaint ? (t.hot ? 0.80 : (t.on ? 0.62 : 0.48))
                                               : (t.hot ? 2.2 : (t.on ? 1.7 : 1.4))
        property real uRadius: t.rad
        property real uHot: t.hot ? 1.0 : (t.on ? 0.6 : 0.0)
        Behavior on uStrength { NumberAnimation { duration: Theme.durQuick } }
    }

    // 4 · the stack's own edges
    // Layers 4-6 as one still group (see IDLE COST above). Layer 6 reaches past the tile (the glyph's blur, the Start
    // sigil's glow), so the group's texture carries `overPad` px of margin and its layers sit in `overBody`, which
    // is exactly the tile.
    Item {
        id: over
        anchors.fill: parent
        anchors.margins: -t.overPad
        layer.enabled: t._cache
        layer.textureSize: Theme.texSize(width, height)
        Item {
            id: overBody
            x: t.overPad; y: t.overPad; width: t.width; height: t.height
            GlassEdge {
                anchors.fill: parent
                radiusTL: t.rad; radiusTR: t.rad; radiusBR: t.rad; radiusBL: t.rad
                body: 0; wash: 0; edging: Theme.edgeG(t.hot ? 1.0 : 0.85)
            }
            MirrorEdge {
                radiusTL: t.rad; radiusTR: t.rad; radiusBR: t.rad; radiusBL: t.rad
                depth: 8; strength: t.hot ? 0.62 : 0.46
            }

            // 5 · the rim light, cool to warm
            ShaderEffect {
                anchors.fill: parent
                fragmentShader: Qt.resolvedUrl("shaders/inlay_rim.frag.qsb")
                property vector2d uSize: Qt.vector2d(width, height)
                property vector3d uCool: Qt.vector3d(t.cool.r, t.cool.g, t.cool.b)
                property vector3d uWarm: Qt.vector3d(t.warm.r, t.warm.g, t.warm.b)
                property real uRadius: t.rad
                property real uHot: t.hot ? 1.0 : (t.on ? 0.4 : 0.0)
                Behavior on uHot { NumberAnimation { duration: Theme.durQuick } }
            }

            // 6 · the glyph, lit from inside
            Image {
                id: glyph
                visible: false
                width: t.glyphPx; height: t.glyphPx
                // drawn from the vector at exactly the device pixels the lit glyph covers (was a 104 px bitmap, mipmapped down)
                sourceSize: Theme.iconTex(t.glyphPx)
                smooth: true
                source: t.markUrl !== "" ? t.markUrl
                      : (t.glyphName !== "" ? SetIcons.glyphEtchUrl(t.glyphName, Theme.etchInkHex, Theme.aGlyphFaint) : "")
            }
            ShaderEffect {
                id: glyphLit
                anchors.centerIn: parent
                width: t.glyphPx; height: t.glyphPx
                property var source: glyph
                property vector3d uCool: Qt.vector3d(t.cool.r, t.cool.g, t.cool.b)
                property vector3d uWarm: Qt.vector3d(t.warm.r, t.warm.g, t.warm.b)
                property real uGain: t.hot ? 1.5 : (t.on ? 1.35 : 1.25)
                fragmentShader: Qt.resolvedUrl("shaders/inlay_glyph.frag.qsb")
                z: 2
            }
            MultiEffect {
                anchors.centerIn: parent; width: t.glyphPx; height: t.glyphPx
                source: glyphLit; autoPaddingEnabled: false; paddingRect: Qt.rect(14, 14, 14, 14)
                blurEnabled: true; blurMax: 16; blur: 0.7
                brightness: 0.25
                opacity: (t.hot ? 0.80 : (t.on ? 0.60 : 0.40)) * (t.brightPaint ? 1.25 : 1.0)
                Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
            }
            Item { id: slot; anchors.fill: parent }
        }
    }
}
