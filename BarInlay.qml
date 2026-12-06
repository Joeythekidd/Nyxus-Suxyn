pragma ComponentBehavior: Bound
// Nyxus Suxyn — the bar's tiles, drawn INSIDE the seam window (owner 2026-11-30: real layered glass).
//
// WHY: the bar is two windows. BarSeam (Bottom) owns the living paint; Bar (Top) owned the icons, and a texture
// cannot cross windows, so the icons only ever FAKED being lit by the paint. Here the tiles live in the paint's own
// window: each is a glass stack with the real Swirl sampled through it (InlayTile). Bar.qml keeps every input,
// the captions, the wordmark (= Start) and the clock; it publishes where its row is through BarGeo.
//
// Setting `bar_inlay` = on (default) | off.
import QtQuick
import "SetIcons.js" as SetIcons

Item {
    id: inlay
    // The dock names apps by their desktop icon; the glass tile draws the HOUSE glyph for what the app is
    // (the same drawings the Start grid and Settings use), so the bar speaks one icon language.
    function glyphFor(e) { return SetIcons.dockGlyph(e); }
    property Item paintItem: null
    // 0..1: how much of the paint is on show (BarSeam fades it out while music is up). The tiles sample the paint
    // through `tex`, a texture, which does not carry the paint item's opacity, so it is handed over here.
    property real paintFade: 1
    // bottom-anchored: the window grows UPWARD with the open-top fog, the bar does not, so y is measured from the bottom
    readonly property real seamH: inlay.height
    readonly property real paintY: inlay.paintItem ? inlay.paintItem.y : 0
    readonly property real tileCy: seamH - (16 + Theme.barHeight / 2)   // the Start sigil's centre line (was seamH - 55: 13 px high)
    visible: BarGeo.on
    anchors.fill: parent

    ShaderEffectSource {
        id: tex
        sourceItem: inlay.paintItem
        visible: false
        live: true
        mipmap: true
        smooth: true
        hideSource: false
        recursive: false
    }

    Repeater {
        model: Tasks.entries
        delegate: InlayTile {
            id: tile
            required property var modelData
            required property int index
            readonly property color slotTone: Theme.lookMagma
                ? Theme.emberLaneAt((BarGeo.rowX - 0 + index * (Theme.dockSlot + Theme.s1) + Theme.dockSlot / 2) / Math.max(inlay.width, 1))
                : Theme.sweepAt((BarGeo.rowX + index * (Theme.dockSlot + Theme.s1) + Theme.dockSlot / 2) / Math.max(inlay.width, 1))
            readonly property real rvv: {
                var n = Math.max(1, Tasks.entries.length - 1);
                var k = Math.min(0.10, 0.5 / n);
                return Math.max(0, Math.min(1, BarGeo.reveal * (1 + k * n) - tile.index * k));
            }
            readonly property bool isHot: BarGeo.hover === tile.index
            x: BarGeo.rowX + tile.index * (Theme.dockSlot + Theme.s1) + (Theme.dockSlot - width) / 2
            y: inlay.tileCy - height / 2
            px: x
            py: y - inlay.paintY
            paintTex: tex
            paintFade: inlay.paintFade
            paintW: Math.max(1, inlay.paintItem ? inlay.paintItem.width : inlay.width)
            paintH: Math.max(1, inlay.paintItem ? inlay.paintItem.height : 168)
            glyphName: inlay.glyphFor(modelData)
            cool: slotTone
            tone: slotTone
            hot: isHot
            on: modelData.focused || modelData.running
            rv: rvv
            lift: isHot ? 3 : 0
            scale: isHot ? 1.08 : 1.0
            Behavior on scale { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint } }
        }
    }

    // Start: the NYXUS button, the SAME InlayTile as the launcher tiles, widened to fit the wordmark.
    // [barrefl2-1206] The wordmark text itself is drawn by Bar.qml (Top window) centred on this.
    InlayTile {
        id: start
        readonly property color slotTone: Theme.lookMagma
            ? Theme.emberLaneAt((BarGeo.sigilX + width / 2) / Math.max(inlay.width, 1))
            : Theme.sweepAt((BarGeo.sigilX + width / 2) / Math.max(inlay.width, 1))
        width: BarGeo.sigilW
        x: BarGeo.sigilX
        y: inlay.tileCy - height / 2
        px: x
        py: y - inlay.paintY
        paintTex: tex
        paintFade: inlay.paintFade
        paintW: Math.max(1, inlay.paintItem ? inlay.paintItem.width : inlay.width)
        paintH: Math.max(1, inlay.paintItem ? inlay.paintItem.height : 168)
        cool: slotTone
        tone: slotTone
        hot: BarGeo.sigilLit
        on: BarGeo.sigilEngaged
        rv: BarGeo.reveal
        lift: BarGeo.sigilLit ? 2 : 0
    }
}
