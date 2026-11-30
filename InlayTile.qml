pragma ComponentBehavior: Bound
// Nyxus Suxyn — one bar tile as LAYERED GLASS, drawn inside the seam window.
//
// The stack is the widgets' own (WidgetGlass.qml): Pane floor, CutRect swell, GlassEdge, MirrorEdge, hairline
// outline — plus one layer the old etched gem could never have: the seam's REAL paint (the Swirl, same window,
// same frame) seen through the glass, blurred and bent toward the rim (shaders/inlay_glow.frag). The glyph is the
// house glyph in the look's ink, with a small glow of the app's tone when it runs or is hovered.
//
// This item has no input; the Top window (Bar.qml) still owns hover, clicks and captions.
import QtQuick
import QtQuick.Effects
import "SetIcons.js" as SetIcons

Item {
    id: t
    property string glyphName: ""
    property string markUrl: ""            // set instead of glyphName to show an image (the Start moon medallion)
    property color tone: Theme.lookPale
    property bool hot: false
    property bool on: false
    property real rv: 1                    // reveal 0..1
    property var paintTex: null            // ShaderEffectSource of the seam paint
    property real paintW: 1920
    property real paintH: 168
    property int size: 40
    property int rad: 11
    property real lift: 0
    property real px: 0                    // tile top-left in seam coordinates (for the paint lookup)
    property real py: 0
    default property alias extra: slot.data

    width: size; height: size
    opacity: rv
    visible: rv > 0.004
    transform: Translate { y: Math.round((1 - t.rv) * 8) - t.lift }

    // 1 · floor + swell: the widgets' own two body layers
    Pane { anchors.fill: parent; elevation: 1; fill: Theme.panelMid; radius: t.rad; focusLevel: t.hot ? 0.45 : 0 }
    CutRect {
        anchors.fill: parent; radius: t.rad
        gradTop: Theme.swellGroundTop; gradMid: Theme.swellGroundMid; gradFoot: Theme.swellGroundFoot
    }

    // 2 · the real paint, through the glass
    ShaderEffect {
        anchors.fill: parent
        visible: t.paintTex !== null && Prefs.swirlEnabled
        fragmentShader: Qt.resolvedUrl("shaders/inlay_glow.frag.qsb")
        property var uPaint: t.paintTex
        property vector2d uSize: Qt.vector2d(width, height)
        property vector4d uRect: Qt.vector4d(t.px / t.paintW, t.py / t.paintH,
                                             t.width / t.paintW, t.height / t.paintH)
        property vector3d uTone: Qt.vector3d(t.tone.r, t.tone.g, t.tone.b)
        property real uStrength: t.hot ? 2.2 : (t.on ? 1.7 : 1.4)
        property real uRadius: t.rad
        property real uHot: t.hot ? 1.0 : (t.on ? 0.6 : 0.0)
        Behavior on uStrength { NumberAnimation { duration: Theme.durQuick } }
    }

    // 3 · edges: light catching the rim, the mirrored inner edge, the hairline
    GlassEdge {
        anchors.fill: parent
        radiusTL: t.rad; radiusTR: t.rad; radiusBR: t.rad; radiusBL: t.rad
        body: 0; wash: 0; edging: t.hot ? 1.0 : 0.85
    }
    MirrorEdge {
        radiusTL: t.rad; radiusTR: t.rad; radiusBR: t.rad; radiusBL: t.rad
        depth: 8; strength: t.hot ? 0.62 : 0.46
    }
    CutRect {
        anchors.fill: parent; radius: t.rad; color: "transparent"
        borderWidth: Theme.lookOutlineW
        borderColor: Theme.soften(t.hot || t.on ? t.tone : Theme.lookSeam, t.hot ? 0.80 : (t.on ? 0.55 : (Theme.lookMagma ? 0.62 : 0.50)))
        Behavior on borderColor { ColorAnimation { duration: Theme.durQuick } }
    }

    // 4 · the mark: glow of its tone underneath, the house glyph on top
    Image {
        id: glyph
        anchors.centerIn: parent
        width: 26; height: 26
        sourceSize: Qt.size(104, 104)
        smooth: true; mipmap: true
        source: t.markUrl !== "" ? t.markUrl
              : (t.glyphName !== "" ? SetIcons.glyphEtchUrl(t.glyphName, Theme.lookPale, Theme.aGlyphFaint) : "")
        z: 2
    }
    MultiEffect {
        anchors.centerIn: parent; width: 36; height: 36
        source: glyph; autoPaddingEnabled: false; paddingRect: Qt.rect(5, 5, 5, 5)
        blurEnabled: true; blurMax: 14; blur: 0.7
        colorization: 1.0; colorizationColor: t.tone
        brightness: 0.35
        opacity: t.hot ? 0.80 : (t.on ? 0.50 : 0.0)
        Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
    }
    Item { id: slot; anchors.fill: parent }
}
