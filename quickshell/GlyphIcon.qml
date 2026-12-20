import QtQuick
import "NyxIcons.js" as Icons
import "SetIcons.js" as SetIcons

// GlyphIcon — the SYSTEM tier (owner rules 9c2 / 9d, 2026-11-28). No plate, no tile.
//   GlyphIcon { name: "wifi"; size: 16 }
//     name   a NyxIcons glyph (Icons.names(); unknown -> "gear"). Outline only, zero fills.
//     size   px. <= 20: the RING-LESS glyph alone (crisp, pixel-hinted by NyxIcon).
//            >  20: the full DISC: dark ground + ring + the same glyph.
//     color  ink; default follows the look (Theme.swaTealGlow: copper in magma, glacier in ice).
//     ring   false to force the ring-less glyph at any size.
// Wraps NyxIcon (the one stroke set); there is no second set.
Item {
    id: gi
    property string name: "gear"
    property real size: 16
    property color color: Theme.swaTealGlow
    property bool ring: size > 20
    readonly property bool disc: gi.ring && gi.size > 20

    width: size; height: size
    implicitWidth: size; implicitHeight: size

    readonly property int gpx: gi.disc ? Math.max(12, 2 * Math.round(gi.size * 0.5 / 2)) : Math.round(gi.size)

    SmoothRect { property color swaInk: Theme.swaFill(Theme.swaVoidBase, Theme.aStrong); SwaPool {}
        visible: gi.disc
        anchors.fill: parent
        radius: gi.size / 2
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoidBase, Theme.aStrong)
    }
    // ring: the look's own ramp, drawn at device resolution. Stop POSITIONS from SetIcons.ringStops, the same
    // list the Settings / widget discs use (Glacier: a visible cyan arc at the top left; Magma: unchanged)
    Canvas {
        id: ring
        visible: gi.disc
        anchors.fill: parent
        canvasSize: Qt.size(gi.size, gi.size)
        renderTarget: Canvas.Image
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var d = Theme.dpr, S = gi.size * d, w = Math.max(2, Math.round(1.5 * d));
            ctx.scale(1 / d, 1 / d);
            var g = ctx.createLinearGradient(0, 0, S, S), rs = SetIcons.ringStops(Theme.lookMagma);
            g.addColorStop(rs[0], Theme.swaTealGlow);
            g.addColorStop(rs[1], Theme.swaIndigoLit);
            g.addColorStop(rs[2], Theme.swaVioletLit);
            g.addColorStop(rs[3], Theme.swaPlumLit);
            g.addColorStop(rs[4], Theme.swaPlumFill);
            ctx.strokeStyle = g;
            ctx.lineWidth = w;
            ctx.beginPath();
            ctx.arc(S / 2, S / 2, S / 2 - w / 2, 0, Math.PI * 2, false);
            ctx.stroke();
        }
        Connections { target: Theme; function onLookMagmaChanged() { ring.requestPaint() } }
        Component.onCompleted: ring.requestPaint()
        onWidthChanged: ring.requestPaint()
    }
    NyxIcon {
        name: Icons.has(gi.name) ? gi.name : "gear"
        size: gi.gpx
        color: gi.disc ? Theme.swaTextBase : gi.color
        x: Math.round((gi.size - gi.gpx) / 2)
        y: Math.round((gi.size - gi.gpx) / 2)
    }
}
