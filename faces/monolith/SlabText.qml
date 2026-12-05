// MONOLITH · the sculpted slab numeral (widget themes, 2026-11-20). The
// mockup's slabText(): Orbitron 900 with a 4-step extrusion (void / limb
// copies offset down-right), a vertical gradient face (L6 → L5 → L4, or the
// warn / hot rungs), faint scanlines, and a light scan sweeping down.
//
// The gradient face is a layer masked by the glyphs (MultiEffect). The mask
// and the face are retained textures: they re-render when the TEXT changes,
// and the face layer re-renders per ambient tick only while the scan is
// moving (motion on). Positioned by baseline like FaceLabel: `bx` is the
// left edge, `by` the baseline, both in the parent's coordinates.
//
// Children placed inside a SlabText are ETCHED into the face (clipped to the
// glyphs) and use the PARENT's coordinate space — the vitals card cuts its
// live trace across the number this way.
import QtQuick
import QtQuick.Effects
import "../.."

Item {
    id: st
    property string text: ""
    property real bx: 0
    property real by: 0
    property real px: 96
    property real maxW: 0          // > 0: shrink to fit (then elide at minPx)
    property real minPx: 12
    property int lvl: 0
    property real t: 0
    property bool motion: false
    property real scan: 30
    default property alias etch: etchHost.data

    readonly property int pad: 10
    TextMetrics {
        id: full
        font.family: FaceKit.fTech
        font.weight: 900
        font.pixelSize: Math.round(st.px)
        text: st.text
    }
    readonly property int fitPx: st.maxW > 0 && full.advanceWidth > st.maxW
                                 ? Math.max(st.minPx, Math.floor(st.px * st.maxW / full.advanceWidth))
                                 : Math.round(st.px)
    TextMetrics {
        id: fitted
        font.family: FaceKit.fTech
        font.weight: 900
        font.pixelSize: st.fitPx
        text: st.text
        elide: st.maxW > 0 ? Text.ElideRight : Text.ElideNone
        elideWidth: st.maxW > 0 ? st.maxW : 100000
    }
    readonly property string shown: fitted.elidedText
    readonly property real textW: glyph.implicitWidth
    readonly property real asc: st.fitPx * 0.8

    x: bx - pad
    y: by - glyph.baselineOffset - pad
    width: glyph.implicitWidth + 2 * pad + 6
    height: glyph.implicitHeight + 2 * pad + 6

    component Glyphs: Text {
        renderType: Theme.textCrisp
        text: st.shown
        font.family: FaceKit.fTech
        font.weight: 900
        font.pixelSize: st.fitPx
        textFormat: Text.PlainText
    }

    // extrusion, back to front
    Repeater {
        model: [4, 3, 2, 1]
        Glyphs {
            required property int modelData
            x: Theme.px(st.pad + modelData * 0.8)
            y: st.pad + modelData
            color: FaceKit.a(modelData > 2 ? FaceKit.void_ : FaceKit.limb, 0.95)
        }
    }
    Glyphs { id: glyph; x: st.pad; y: st.pad; visible: false; color: "white" }

    Item {
        id: mask
        anchors.fill: parent
        layer.enabled: true
        layer.textureSize: Theme.texSize(width, height)
        visible: false
        Glyphs { x: st.pad; y: st.pad; color: "white" }
    }

    Item {
        id: faceLayer
        anchors.fill: parent
        layer.enabled: true
        layer.textureSize: Theme.texSize(width, height)
        visible: false
        readonly property real gTop: st.pad + glyph.baselineOffset - st.asc
        readonly property real gBot: st.pad + glyph.baselineOffset
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: Math.max(0, faceLayer.gTop / faceLayer.height); color: FaceKit.l6 }
                GradientStop { position: Math.max(0, (faceLayer.gTop + faceLayer.gBot) / 2 / faceLayer.height)
                               color: st.lvl ? FaceKit.peak(st.lvl) : FaceKit.l5 }
                GradientStop { position: Math.min(1, faceLayer.gBot / faceLayer.height)
                               color: st.lvl ? FaceKit.tone(st.lvl) : FaceKit.l4 }
            }
        }
        // the etch: callers' children, in the parent's coordinates
        Item {
            id: etchHost
            x: -st.x; y: -st.y
            width: st.parent ? st.parent.width : 0
            height: st.parent ? st.parent.height : 0
        }
        // scanlines
        Repeater {
            model: Math.ceil(faceLayer.height / 3)
            Rectangle {
                required property int index
                y: index * 3; width: faceLayer.width; height: 1
                color: FaceKit.a(FaceKit.void_, 0.12)
            }
        }
        // the light scan
        Rectangle {
            visible: st.motion
            width: faceLayer.width; height: 28
            y: ((st.t * st.scan) % (faceLayer.height + 50)) - 25 - 14
            gradient: Gradient {
                GradientStop { position: 0.0; color: FaceKit.a(FaceKit.white, 0) }
                GradientStop { position: 0.5; color: FaceKit.a(FaceKit.white, 0.32) }
                GradientStop { position: 1.0; color: FaceKit.a(FaceKit.white, 0) }
            }
        }
    }

    MultiEffect {
        anchors.fill: parent
        source: faceLayer
        maskEnabled: true
        maskSource: mask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
    }
}
