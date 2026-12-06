pragma ComponentBehavior: Bound
// Nyxus Suxyn — the bar's tiles, drawn INSIDE the seam window (owner 2026-11-30: real layered glass).
//
// WHY: the bar is two windows. BarSeam (Bottom) owns the living paint; Bar (Top) owned the icons, and a texture
// cannot cross windows, so the icons only ever FAKED being lit by the paint. Here the tiles live in the paint's own
// window: each is a glass stack with the real Swirl sampled through it (InlayTile). Bar.qml keeps every input,
// the captions, the running pips, the wordmark and the clock; it publishes where its row is through BarGeo.
//
// Setting `bar_inlay` = on (default) | off. `bar_sigil` = alien (default) | moon.
import QtQuick
import "SetIcons.js" as SetIcons

Item {
    id: inlay
    // The dock names apps by their desktop icon; the glass tile draws the HOUSE glyph for what the app is
    // (the same drawings the Start grid and Settings use), so the bar speaks one icon language.
    function glyphFor(e) {
        var k = String(e.key || "").toLowerCase(), i = String(e.icon || "").toLowerCase(), n = String(e.name || "").toLowerCase();
        var m = { browser: "globe", files: "folder", terminal: "term", media: "media", settings: "gear" };
        if (m[k]) return m[k];
        var h = i + " " + k + " " + n;
        var rules = [["term", "term"], ["konsole", "term"], ["kitty", "term"], ["chrom", "globe"], ["firefox", "globe"], ["browser", "globe"],
                     ["kate", "doc"], ["gedit", "doc"], ["edit", "doc"], ["code", "code"], ["music", "music"], ["spotify", "music"],
                     ["mail", "mail"], ["thunderbird", "mail"], ["calc", "calc"], ["calendar", "cal"], ["photo", "img"], ["image", "img"],
                     ["video", "video"], ["mpv", "video"], ["vlc", "video"], ["file", "folder"], ["thunar", "folder"], ["setting", "gear"],
                     ["steam", "pad"], ["game", "pad"], ["note", "note"]];
        for (var j = 0; j < rules.length; j++) if (h.indexOf(rules[j][0]) >= 0) return rules[j][1];
        return SetIcons.resolve(e.icon).known ? SetIcons.resolve(e.icon).glyph : "apps";
    }
    property Item paintItem: null
    // 0..1: how much of the paint is on show (BarSeam fades it out while music is up). The tiles sample the paint
    // through `tex`, a texture, which does not carry the paint item's opacity, so it is handed over here.
    property real paintFade: 1
    readonly property string sigilKind: SettingsStore.stringValue("bar_sigil", "alien")
    // bottom-anchored: the window grows UPWARD with the open-top fog, the bar does not, so y is measured from the bottom
    readonly property real seamH: inlay.height
    readonly property real paintY: inlay.paintItem ? inlay.paintItem.y : 0
    readonly property real tileCy: seamH - (16 + Theme.barHeight / 2)   // the Start sigil's centre line (was seamH - 55: 13 px high)
    visible: BarGeo.on
    anchors.fill: parent

    ShaderEffectSource {   // pixel-lint: soft — the swirl paint, sampled by the inlay shader: intentionally soft smoke, not shown 1:1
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
            x: Theme.px(BarGeo.rowX + tile.index * (Theme.dockSlot + Theme.s1) + (Theme.dockSlot - width) / 2)
            y: Theme.px(inlay.tileCy - height / 2)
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
            // hover grows sharp: the tile's real size in whole pixels, the glyph drawn again at its size
            property real hv: isHot ? 1.08 : 1.0
            Behavior on hv { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint } }
            size: Theme.grow(40, hv)
            glyphPx: Theme.grow(26, hv)
            still: hv === 1.0                   // Q-002d: the still-layer cache only while the tile is not growing
        }
    }

    // Start
    InlayTile {
        id: start
        size: 46; rad: 13
        x: Theme.px(BarGeo.sigilX + 14 - width / 2)
        y: Theme.px(inlay.seamH - (16 + Theme.barHeight / 2) - height / 2)
        px: x; py: y
        paintTex: tex
        paintFade: inlay.paintFade
        paintW: Math.max(1, inlay.paintItem ? inlay.paintItem.width : inlay.width)
        paintH: Math.max(1, inlay.paintItem ? inlay.paintItem.height : 168)
        cool: Theme.tealGlow
        tone: Theme.tealGlow
        hot: BarGeo.sigilLit
        on: BarGeo.sigilEngaged
        rv: BarGeo.reveal
        lift: BarGeo.sigilLit ? 2 : 0
        overPad: 22                             // Q-002d: the sigil's glow reaches 21 px past the tile
        SigilMark {
            anchors.centerIn: parent
            width: 36; height: 36
            kind: inlay.sigilKind
            lit: BarGeo.sigilLit
            engaged: BarGeo.sigilEngaged
        }
    }
}
