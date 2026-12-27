pragma ComponentBehavior: Bound
// Nyxus Suxyn — the bar's tiles, drawn INSIDE the seam window (owner 2026-11-30: real layered glass).
//
// WHY: the bar is two windows. BarSeam (Bottom) owns the living paint; Bar (Top) owned the icons, and a texture
// cannot cross windows, so the icons only ever FAKED being lit by the paint. Here the tiles live in the paint's own
// window: each is the flat IconChip (the one icon look, decision #95). Bar.qml keeps every input,
// the captions, the wordmark (= Start) and the clock; it publishes where its row is through BarGeo.
//
// Setting `bar_inlay` = on (default) | off.
import QtQuick
import "SetIcons.js" as SetIcons

Item {
    id: inlay
    // The dock names apps by their desktop icon; the chip draws the HOUSE glyph for what the app is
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

    Repeater {
        model: Tasks.entries.length
        delegate: MatteTile {
            id: tile
            required property int index
            readonly property var modelData: Tasks.entries[tile.index] || Tasks.noEntry
            readonly property real rvv: {
                var n = Math.max(1, Tasks.entries.length - 1);
                var k = Math.min(0.10, 0.5 / n);
                return Math.max(0, Math.min(1, BarGeo.reveal * (1 + k * n) - tile.index * k));
            }
            readonly property bool isHot: BarGeo.hover === tile.index
            size: 40
            x: BarGeo.rowX + tile.index * (Theme.dockSlot + Theme.s1) + (Theme.dockSlot - width) / 2
            y: inlay.tileCy - height / 2
            // [barart-1206] the Start menu's own icon rule (AppIconRule): the app's real art, plate and accent;
            // only an entry with NO icon falls back to the house glyph
            icon: String(modelData.icon || "")
            name: String(modelData.name || "")
            // T-0185: in the dock an app is its bare sign, no tile (MatteTile `bare`); Magma's dock is what it was
            bare: !Theme.lookMagma
            lit: tile.isHot
            // Midnight Ink: the Start pinned tile (MatteTile); an entry with NO icon wears the house glyph on the plate
            SetGlyph { visible: tile.icon === ""; anchors.centerIn: parent; name: tile.icon === "" ? inlay.glyphFor(tile.modelData) : "gear"; size: Theme.iconMenu; color: Theme.matteInks[0] }
            opacity: rvv
            visible: rvv > 0.004
            transform: Translate { y: Math.round((1 - tile.rvv) * 8) - (tile.isHot ? 3 : 0) }
            scale: isHot ? 1.08 : 1.0
            Behavior on scale { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint } }
        }
    }

    // Start: the NYXUS button, the SAME IconChip as the launcher tiles, widened to fit the wordmark.
    // [barrefl2-1206] The wordmark text itself is drawn by Bar.qml (Top window) centred on this.
    IconChip {
        id: start
        matte: true
        size: BarGeo.sigilH
        inset: 0
        width: BarGeo.sigilW
        x: BarGeo.sigilX
        y: inlay.tileCy - height / 2
        hot: BarGeo.sigilLit
        // 12-11 the owner: "when i click the start menu button it turns teal the edge does" - the lit edge
        // follows the theme master's light; master off = today's glacier edge. Only the HOT edge reads
        // `tone` (FlatInset litColor), so the resting button is unchanged.
        // 12-12 the owner: lit Start edge = the widgets' dark edge, not a coloured light
        tone: Theme.mxBleed ? Qt.rgba(0.23, 0.23, 0.25, 1) : Theme.mx ? Theme.mxL : Qt.color(Theme.lookLayer[0])
        opacity: BarGeo.reveal
        visible: BarGeo.reveal > 0.004
        transform: Translate { y: Math.round((1 - BarGeo.reveal) * 8) - (BarGeo.sigilLit ? 2 : 0) }
    }
}
