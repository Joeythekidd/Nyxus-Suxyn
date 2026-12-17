// MxShadow.qml - THEME MASTER kit: the soft shadow a black casts onto what it sits on. Painted ONCE per size on a
// Canvas (a real blur, no layer, no shader, nothing at idle) and drawn UNDER its surface, which hides the part
// beneath itself.
//   kind "tile"    a Body tile:  0 12px 22px -12px rgba(0,0,0,.95)  +  0 2px 5px rgba(0,0,0,.55)   (falls below it)
//   kind "raised"  a control:    0 3px 7px rgba(0,0,0,.70)
// Put it FIRST in the surface (before the fill) and give it the surface's size and radius.
import QtQuick

Canvas {
    id: sh
    property real bw: 0
    property real bh: 0
    property real radius: 10
    property string kind: "tile"
    property real cutTL: 0                       // 2a: an etched plate's 45 degree cuts (SetEtch through RimLight); 0 = the rounded shape
    property real cutBR: 0
    readonly property int pad: sh.kind === "raised" ? 12 : 36
    readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
    x: -pad; y: -pad
    width: Math.ceil(sh.bw) + 2 * pad; height: Math.ceil(sh.bh) + 2 * pad
    visible: sh.bw > 4 && sh.bh > 4
    canvasSize: Qt.size(width, height)
    renderTarget: Canvas.Image
    // settings-freeze-1212: paint only while SHOWN. The blur is software QPainter work on the GUI thread, and under
    // the black glass every MxRaised/MxTile keeps its shadow hidden (visible: !bleed) - it still painted on every
    // create and every size step, 3-4 s of frozen shell when Settings opened. A hidden shadow now paints the moment
    // it is shown, at its size then.
    function _ask() { if (sh.visible) sh.requestPaint(); }
    onVisibleChanged: sh._ask()
    onDprChanged: sh._ask()           // canvasSize is in item units: the Canvas applies the screen's scale itself (times dpr tore it on a live change)
    onBwChanged: sh._ask()
    onBhChanged: sh._ask()
    onRadiusChanged: sh._ask()
    onKindChanged: sh._ask()
    onCutTLChanged: sh._ask()
    onCutBRChanged: sh._ask()
    onAvailableChanged: if (available) sh._ask()
    Component.onCompleted: sh._ask()
    function rr(g, x, y, w, h, r) {
        if (sh.cutTL > 0 || sh.cutBR > 0) {
            var a = Math.max(0, Math.min(sh.cutTL, w / 2, h / 2)), b = Math.max(0, Math.min(sh.cutBR, w / 2, h / 2));
            g.beginPath(); g.moveTo(x + a, y); g.lineTo(x + w, y); g.lineTo(x + w, y + h - b); g.lineTo(x + w - b, y + h);
            g.lineTo(x, y + h); g.lineTo(x, y + a); g.closePath();
            return;
        }
        r = Math.max(0, Math.min(r, w / 2, h / 2));
        g.beginPath(); g.moveTo(x + r, y); g.lineTo(x + w - r, y); g.arcTo(x + w, y, x + w, y + r, r);
        g.lineTo(x + w, y + h - r); g.arcTo(x + w, y + h, x + w - r, y + h, r);
        g.lineTo(x + r, y + h); g.arcTo(x, y + h, x, y + h - r, r);
        g.lineTo(x, y + r); g.arcTo(x, y, x + r, y, r); g.closePath();
    }
    onPaint: {
        var g = getContext("2d"); g.reset();
        // the Canvas also repaints ITSELF on every resize (Qt does, not this file): a hidden shadow draws nothing
        if (!sh.visible || sh.bw <= 4 || sh.bh <= 4) return;
        var p = sh.pad, k = sh.dpr;
        var ink = Theme.mxShade; function sc(a) { return "rgba(" + Math.round(ink.r * 255) + "," + Math.round(ink.g * 255) + "," + Math.round(ink.b * 255) + "," + a + ")"; }
        g.fillStyle = sc(1);
        if (sh.kind === "raised") {
            g.shadowColor = sc(0.70); g.shadowBlur = 7 * k; g.shadowOffsetX = 0; g.shadowOffsetY = 3 * k;
            sh.rr(g, p + 0.5, p + 0.5, sh.bw - 1, sh.bh - 1, sh.radius); g.fill();
            return;
        }
        // the long fall: the shape drawn 12 px in on every side, so nothing leaks past the tile's flanks
        var s = Math.min(12, sh.bw / 2 - 2, sh.bh / 2 - 2);
        g.shadowColor = sc(0.95); g.shadowBlur = 22 * k; g.shadowOffsetX = 0; g.shadowOffsetY = 12 * k;
        sh.rr(g, p + s, p + s, sh.bw - 2 * s, sh.bh - 2 * s, Math.max(0, sh.radius - s)); g.fill();
        // the contact shadow
        g.shadowColor = sc(0.55); g.shadowBlur = 5 * k; g.shadowOffsetY = 2 * k;
        sh.rr(g, p + 0.5, p + 0.5, sh.bw - 1, sh.bh - 1, sh.radius); g.fill();
    }
}
