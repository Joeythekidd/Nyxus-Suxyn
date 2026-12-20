pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "CalcEngine.js" as Eng
import "CalcGraph.js" as G

// CalcGraph — the Calculator's Graph mode (audit S3): plot up to five functions of x on one plane.
//
// Maths: every formula is compiled by CalcEngine.compile (the keypad's own parser, a variable x added; no eval) and
// sampled every 2 px, so a redraw costs a few hundred evaluations. Zeros and f = g crossings come from the same
// samples (sign change, then bisection; asymptotes are rejected). Angles are radians here, as on any graphing tool.
// View: centre (cx, cy) and ONE scale (ppu = pixels per unit) so circles stay circles; the grid and its labels
// re-pick a 1-2-5 step at every zoom.
// Pointer: drag pans, wheel / pinch zooms about the cursor, hover traces (x, f(x)) on the nearest curve and snaps
// to a root / crossing; double-click or Home resets; right-click copies the traced point.
// Keys (plot focused): arrows pan (Shift = far), + / - zoom, Home or 0 reset, T trace on/off, with trace on
// Left / Right walk x and Up / Down change curve, 1-5 show or hide f1-f5, R roots, N new function, F focus the
// formulas, Ctrl+C copy the traced point.
Item {
    id: g

    readonly property int maxFns: 5
    // one accent family for the curves (Theme tokens: they follow the look)
    readonly property var palette: [Theme.swaTealGlow, Theme.swaWeaveGlow, Theme.swaPlumLit, Theme.swaAmberGlow, Theme.swaVioletLit]
    property var fns: [{ t: "sin(x)", on: true, ci: 0 }, { t: "", on: true, ci: 1 }]
    property int fnCount: 2
    property var comp: []                       // compiled formulas, parallel to fns
    property real cx: 0
    property real cy: 0
    property real ppu: 40
    property bool traceOn: false
    property real traceX: 0
    property int traceI: 0
    property bool showRoots: true
    property bool dragging: false
    property string readout: ""
    property var feats: []                      // roots / crossings in view: { x, y, a, b } (b = -1 for a zero of a)
    property var snapped: null
    readonly property real pw: plot.width
    readonly property real ph: plot.height
    signal copyRequested(string text)
    signal changed()

    // ── the model ───────────────────────────────────────────────────────────
    function sub(i) { return "f" + String.fromCharCode(0x2080 + i + 1); }
    function recompile() {
        var c = [];
        for (var i = 0; i < g.fns.length; i++) c.push(Eng.compile(g.fns[i].t, { degrees: false }));
        g.comp = c;
        g.paintSoon();
    }
    function usable(i) { return i >= 0 && i < g.comp.length && g.comp[i].ok && g.fns[i].on; }
    function setText(i, t) { g.fns[i].t = t; g.recompile(); g.changed(); }
    function toggle(i) {
        if (i < 0 || i >= g.fns.length) return;
        g.fns[i].on = !g.fns[i].on; g.fnsChanged(); g.paintSoon(); g.updateReadout(); g.changed();
    }
    function addFn(t) {
        if (g.fns.length >= g.maxFns) return -1;
        var used = {}, i;
        for (i = 0; i < g.fns.length; i++) used[g.fns[i].ci] = true;
        var ci = 0; while (used[ci]) ci++;
        var a = g.fns.slice(); a.push({ t: t || "", on: true, ci: ci });
        g.fns = a; g.fnCount = a.length; g.recompile(); g.changed();
        return a.length - 1;
    }
    function removeFn(i) {
        if (g.fns.length <= 1) { g.setText(0, ""); g.fnsChanged(); return; }
        var a = g.fns.slice(); a.splice(i, 1);
        g.fns = a; g.fnCount = a.length; g.recompile(); g.traceI = Math.min(g.traceI, a.length - 1); g.changed();
    }
    function focusPlot() { plot.forceActiveFocus(); }
    function focusField(i) { var it = rep.itemAt(i); if (it) it.field.focusField(); }
    function dump() { return { fns: g.fns.map(function (f) { return { t: f.t, on: f.on, ci: f.ci }; }), cx: g.cx, cy: g.cy, ppu: g.ppu, roots: g.showRoots }; }
    function load(d) {
        if (!d || typeof d !== "object") return;
        if (Array.isArray(d.fns) && d.fns.length > 0) {
            var a = [];
            for (var i = 0; i < d.fns.length && i < g.maxFns; i++) {
                var f = d.fns[i];
                if (f && typeof f.t === "string") a.push({ t: f.t.slice(0, 200), on: f.on !== false, ci: (Number(f.ci) | 0) % g.palette.length });
            }
            if (a.length) { g.fns = a; g.fnCount = a.length; }
        }
        if (isFinite(d.cx) && isFinite(d.cy) && isFinite(d.ppu) && d.ppu > 1e-6 && d.ppu < 1e9) { g.cx = d.cx; g.cy = d.cy; g.ppu = d.ppu; }
        if (typeof d.roots === "boolean") g.showRoots = d.roots;
        g.recompile();
    }

    // ── geometry ────────────────────────────────────────────────────────────
    function toX(x) { return g.pw / 2 + (x - g.cx) * g.ppu; }
    function toY(y) { return g.ph / 2 - (y - g.cy) * g.ppu; }
    function fromX(px) { return g.cx + (px - g.pw / 2) / g.ppu; }
    function fromY(py) { return g.cy - (py - g.ph / 2) / g.ppu; }
    function zoomAt(factor, px, py) {
        var np = Math.max(1e-4, Math.min(1e7, g.ppu * factor));
        if (np === g.ppu) return;
        var mx = g.fromX(px), my = g.fromY(py);
        g.ppu = np;
        g.cx = mx - (px - g.pw / 2) / np;
        g.cy = my + (py - g.ph / 2) / np;
        g.viewMoved();
    }
    function panBy(dxPx, dyPx) { g.cx -= dxPx / g.ppu; g.cy += dyPx / g.ppu; g.viewMoved(); }
    function home() { g.cx = 0; g.cy = 0; g.ppu = 40; g.viewMoved(); }
    function viewMoved() { g.paintSoon(); g.updateReadout(); saveTick.restart(); }
    Timer { id: saveTick; interval: 600; onTriggered: g.changed() }
    function paintSoon() { cv.requestPaint(); }

    // ── trace ───────────────────────────────────────────────────────────────
    function valueAt(i, x) { var y = g.comp[i].f(x); return isFinite(y) ? y : NaN; }
    function nearestCurve(px, py) {
        var best = -1, bd = 1e18, x = g.fromX(px);
        for (var i = 0; i < g.fns.length; i++) {
            if (!g.usable(i)) continue;
            var y = g.valueAt(i, x);
            var d = isNaN(y) ? 1e17 : Math.abs(g.toY(y) - py);
            if (d < bd) { bd = d; best = i; }
        }
        return best;
    }
    function hover(px, py) {
        if (g.dragging) return;
        g.traceOn = true;
        var n = G.nearest(g.feats, px, py, 9, g.toX, g.toY);
        g.snapped = n;
        g.traceX = n ? n.x : g.fromX(px);
        var i = n ? n.a : g.nearestCurve(px, py);
        if (i >= 0) g.traceI = i;
        g.updateReadout(); g.paintSoon();
    }
    function stepTrace(dir, big) {
        if (!g.traceOn) { g.traceOn = true; g.traceX = g.cx; }
        g.snapped = null;
        g.traceX += dir * (big ? 10 : 1) * 2 / g.ppu;
        // keep the traced x on screen
        if (g.toX(g.traceX) < 8 || g.toX(g.traceX) > g.pw - 8) g.cx += dir * (big ? 10 : 1) * 2 / g.ppu;
        g.updateReadout(); g.paintSoon();
    }
    function cycleCurve(dir) {
        var n = g.fns.length, i = g.traceI;
        for (var k = 0; k < n; k++) { i = (i + dir + n) % n; if (g.usable(i)) { g.traceI = i; break; } }
        g.snapped = null; g.updateReadout(); g.paintSoon();
    }
    function traceText() {
        var s = g.snapped, st = G.niceStep(g.pw / g.ppu, 8) / 100;
        if (s) {
            if (s.b < 0) return qsTr("Zero of %1  ·  x = %2").arg(g.sub(s.a)).arg(G.fmtVal(s.x));
            return qsTr("%1 = %2  ·  x = %3,  y = %4").arg(g.sub(s.a)).arg(g.sub(s.b)).arg(G.fmtVal(s.x)).arg(G.fmtVal(s.y));
        }
        if (!g.usable(g.traceI)) return "";
        var y = g.valueAt(g.traceI, g.traceX);
        return isNaN(y) ? qsTr("%1  undefined at x = %2").arg(g.sub(g.traceI)).arg(G.fmtVal(g.traceX))
                        : qsTr("%1(%2) = %3").arg(g.sub(g.traceI)).arg(G.fmtVal(g.traceX)).arg(G.fmtVal(y));
    }
    function updateReadout() {
        if (g.traceOn) { g.readout = g.traceText(); return; }
        var hw = g.pw / 2 / g.ppu, hh = g.ph / 2 / g.ppu;
        g.readout = qsTr("x  %1 … %2    y  %3 … %4").arg(G.fmtVal(g.cx - hw)).arg(G.fmtVal(g.cx + hw)).arg(G.fmtVal(g.cy - hh)).arg(G.fmtVal(g.cy + hh));
    }
    function copyTrace() {
        var y = g.usable(g.traceI) ? g.valueAt(g.traceI, g.traceX) : NaN;
        if (!g.traceOn || isNaN(y)) return false;
        g.copyRequested(G.fmtVal(g.traceX) + ", " + G.fmtVal(y));
        return true;
    }
    function state() {
        var ok = g.comp.map(function (c, i) { return g.sub(i) + (c.ok ? "" : "!") + (g.fns[i].on ? "" : "(off)") + "=" + g.fns[i].t; });
        return JSON.stringify({ fns: ok, view: [Number(g.cx.toFixed(4)), Number(g.cy.toFixed(4)), Number(g.ppu.toFixed(4))], trace: g.traceOn ? g.traceText() : "",
                                feats: g.feats.map(function (f) { return (f.b < 0 ? "root" : "x") + g.sub(f.a) + (f.b < 0 ? "" : g.sub(f.b)) + "@" + G.fmtVal(f.x); }).slice(0, 12), readout: g.readout });
    }

    onFnsChanged: g.paintSoon()
    onWidthChanged: g.paintSoon()
    onHeightChanged: g.paintSoon()
    onShowRootsChanged: { g.paintSoon(); g.changed(); }
    Component.onCompleted: { g.recompile(); g.updateReadout(); }

    // ── layout ──────────────────────────────────────────────────────────────
    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s3

        // the formulas
        Repeater {
            id: rep
            model: g.fnCount
            delegate: ColumnLayout {
                id: row
                required property int index
                readonly property var fn: g.fns[row.index] || ({ t: "", on: true, ci: 0 })
                readonly property var cc: g.comp[row.index] || ({ ok: true, error: "" })
                readonly property color tone: g.palette[row.fn.ci % g.palette.length]
                property alias field: fld
                Layout.fillWidth: true
                spacing: 2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    // the curve's swatch: click (or press its number) to hide / show it
                    Item {
                        Layout.preferredWidth: 30; Layout.preferredHeight: Theme.instBtnH
                        Rectangle {
                            anchors.centerIn: parent; width: 14; height: 14; radius: 7
                            color: row.fn.on ? row.tone : "transparent"
                            border.width: 2; border.color: Theme.mxBleed ? "transparent" : row.tone
                            opacity: row.fn.on ? 1 : Theme.rose ? 0.74 : 0.55
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: -1
                            textFormat: Text.PlainText
                            text: g.sub(row.index); color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: g.toggle(row.index) }
                    }
                    SetField {
                        id: fld
                        numeric: true
                        placeholder: row.index === 0 ? qsTr("f(x) =  e.g. sin(x), x² − 2, 1/x") : qsTr("another function of x")
                        invalid: !row.cc.ok && !row.cc.empty && row.fn.t !== ""
                        text: row.fn.t
                        onEdited: function (t) { g.setText(row.index, t); }
                        onAccepted: g.focusPlot()
                    }
                    SetButton { icon: "x"; small: true; ghost: true; tip: qsTr("Remove this function"); onClicked: g.removeFn(row.index) }
                }
                Text {
                    Layout.fillWidth: true; Layout.leftMargin: 30 + Theme.s3
                    visible: fld.invalid
                    textFormat: Text.PlainText
                    text: row.cc.error; color: Theme.swaDangerMi; elide: Text.ElideRight
                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                }
            }
        }

        // tools
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            SetButton { text: qsTr("Add"); icon: "plus"; small: true; ghost: true; enabled: g.fns.length < g.maxFns; onClicked: { var i = g.addFn(""); Qt.callLater(function () { g.focusField(i); }); } }
            Item { Layout.fillWidth: true }
            SetButton { text: qsTr("Zeros"); small: true; ghost: true; checked: g.showRoots; tip: qsTr("Mark where curves cross the axis and each other (R)"); onClicked: g.showRoots = !g.showRoots }
            SetButton { icon: "minus"; small: true; ghost: true; tip: qsTr("Zoom out ( − )"); onClicked: g.zoomAt(1 / 1.4, g.pw / 2, g.ph / 2) }
            SetButton { icon: "plus"; small: true; ghost: true; tip: qsTr("Zoom in ( + )"); onClicked: g.zoomAt(1.4, g.pw / 2, g.ph / 2) }
            SetButton { icon: "home"; small: true; ghost: true; tip: qsTr("Reset the view (Home)"); onClicked: g.home() }
        }

        // the plane
        Item {
            id: frame
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 180

            SwaSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 1 }

            Item {
                id: plot
                anchors.fill: parent
                anchors.margins: 2
                focus: true
                activeFocusOnTab: true
                clip: true

                Canvas {
                    id: cv
                    anchors.fill: parent
                    renderTarget: Canvas.FramebufferObject
                    renderStrategy: Canvas.Cooperative
                    onPaint: g.draw(cv.getContext("2d"))
                }

                // a focus ring that is a hairline, not a halo
                Rectangle {
                    anchors.fill: parent; radius: Theme.r2 - 2; color: "transparent"
                    border.width: 1; border.color: Theme.mxBleed ? Theme.swaRing(Theme.swaAccInk) : Theme.swaAccInk; opacity: plot.activeFocus ? 0.55 : 0
                }

                MouseArea {
                    id: ma
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: g.dragging ? Qt.ClosedHandCursor : Qt.CrossCursor
                    property real lx: 0
                    property real ly: 0
                    property real moved: 0
                    onPressed: function (e) {
                        plot.forceActiveFocus();
                        if (e.button === Qt.RightButton) { g.hover(e.x, e.y); g.copyTrace(); return; }
                        lx = e.x; ly = e.y; moved = 0; g.dragging = true;
                    }
                    onPositionChanged: function (e) {
                        if (ma.pressed && (ma.pressedButtons & Qt.LeftButton)) {
                            g.panBy(e.x - lx, e.y - ly); moved += Math.abs(e.x - lx) + Math.abs(e.y - ly);
                            lx = e.x; ly = e.y;
                        } else g.hover(e.x, e.y);
                    }
                    onReleased: g.dragging = false
                    onCanceled: g.dragging = false
                    onDoubleClicked: function (e) { if (e.button === Qt.LeftButton) g.home(); }
                    onExited: { g.traceOn = false; g.snapped = null; g.updateReadout(); g.paintSoon(); }
                    onWheel: function (e) {
                        var steps = e.angleDelta.y / 120;
                        if (steps === 0) return;
                        if (e.modifiers & Qt.ShiftModifier) g.panBy(e.angleDelta.y / 2, 0);
                        else g.zoomAt(Math.pow(1.18, steps), e.x, e.y);
                        e.accepted = true;
                    }
                }
                PinchHandler {
                    id: pinch
                    target: null
                    property real startPpu: 40
                    onActiveChanged: if (active) startPpu = g.ppu
                    onActiveScaleChanged: if (active) g.zoomAt(pinch.startPpu * pinch.activeScale / g.ppu, pinch.centroid.position.x, pinch.centroid.position.y)
                }

                Keys.onPressed: function (e) {
                    var ctrl = (e.modifiers & Qt.ControlModifier) !== 0, shift = (e.modifiers & Qt.ShiftModifier) !== 0;
                    if (ctrl) {
                        if (e.key === Qt.Key_C && g.traceOn) { g.copyTrace(); e.accepted = true; }
                        return;
                    }
                    var far = shift ? 5 : 1, pan = 40 * far;
                    switch (e.key) {
                    case Qt.Key_Left: if (g.traceOn) g.stepTrace(-1, shift); else g.panBy(pan, 0); break;
                    case Qt.Key_Right: if (g.traceOn) g.stepTrace(1, shift); else g.panBy(-pan, 0); break;
                    case Qt.Key_Up: if (g.traceOn) g.cycleCurve(-1); else g.panBy(0, pan); break;
                    case Qt.Key_Down: if (g.traceOn) g.cycleCurve(1); else g.panBy(0, -pan); break;
                    case Qt.Key_Plus: case Qt.Key_Equal: g.zoomAt(1.4, g.pw / 2, g.ph / 2); break;
                    case Qt.Key_Minus: case Qt.Key_Underscore: g.zoomAt(1 / 1.4, g.pw / 2, g.ph / 2); break;
                    case Qt.Key_Home: case Qt.Key_0: g.home(); break;
                    case Qt.Key_T:
                        g.traceOn = !g.traceOn; g.snapped = null;
                        if (g.traceOn) { g.traceX = g.cx; if (!g.usable(g.traceI)) g.cycleCurve(1); }
                        g.updateReadout(); g.paintSoon(); break;
                    case Qt.Key_Escape: if (g.traceOn) { g.traceOn = false; g.snapped = null; g.updateReadout(); g.paintSoon(); } else return; break;
                    case Qt.Key_R: g.showRoots = !g.showRoots; break;
                    case Qt.Key_N: { var i = g.addFn(""); if (i >= 0) Qt.callLater(function () { g.focusField(i); }); break; }
                    case Qt.Key_F: g.focusField(0); break;
                    default:
                        if (e.key >= Qt.Key_1 && e.key <= Qt.Key_5) { g.toggle(e.key - Qt.Key_1); break; }
                        return;
                    }
                    e.accepted = true;
                }
            }
        }

        // readout
        Text {
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.tBody + 8
            textFormat: Text.PlainText
            text: g.readout
            elide: Text.ElideRight
            color: g.traceOn ? Theme.swaTextValue : Theme.swaTextSoft
            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    // ── drawing ─────────────────────────────────────────────────────────────
    function rgba(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }
    function draw(ctx) {
        var w = g.pw, h = g.ph;
        if (w < 10 || h < 10) return;
        ctx.reset();
        ctx.save();
        ctx.beginPath(); ctx.roundedRect(0, 0, w, h, Theme.r2 - 2, Theme.r2 - 2); ctx.clip();
        ctx.clearRect(0, 0, w, h);
        var ppu = g.ppu, x0 = g.fromX(0), yTop = g.fromY(0), yBot = g.fromY(h);
        var step = G.niceStep(Math.max(w, h) / ppu, Math.max(4, Math.max(w, h) / 90));
        var minor = step / 5;
        var font = '10px "' + Theme.fNum + '"';
        var gridMinor = g.rgba(Theme.swaTextValue, 0.05), gridMajor = g.rgba(Theme.swaTextValue, 0.12), axisCol = g.rgba(Theme.swaTextValue, 0.55);
        var i, v, p;

        // minor lines only while there is room (>= 9 px apart)
        if (minor * ppu >= 9) {
            ctx.beginPath(); ctx.strokeStyle = gridMinor; ctx.lineWidth = 1;
            for (v = Math.ceil(x0 / minor) * minor; v <= g.fromX(w); v += minor) { p = Math.round(g.toX(v)) + 0.5; ctx.moveTo(p, 0); ctx.lineTo(p, h); }
            for (v = Math.ceil(yBot / minor) * minor; v <= yTop; v += minor) { p = Math.round(g.toY(v)) + 0.5; ctx.moveTo(0, p); ctx.lineTo(w, p); }
            ctx.stroke();
        }
        ctx.beginPath(); ctx.strokeStyle = gridMajor; ctx.lineWidth = 1;
        for (v = Math.ceil(x0 / step) * step; v <= g.fromX(w); v += step) { p = Math.round(g.toX(v)) + 0.5; ctx.moveTo(p, 0); ctx.lineTo(p, h); }
        for (v = Math.ceil(yBot / step) * step; v <= yTop; v += step) { p = Math.round(g.toY(v)) + 0.5; ctx.moveTo(0, p); ctx.lineTo(w, p); }
        ctx.stroke();

        // axes (pinned to the edge when the origin is off screen) and their numbers
        var ax = Math.max(0, Math.min(w - 1, Math.round(g.toX(0)))) + 0.5, ay = Math.max(0, Math.min(h - 1, Math.round(g.toY(0)))) + 0.5;
        ctx.beginPath(); ctx.strokeStyle = axisCol; ctx.lineWidth = 1;
        ctx.moveTo(ax, 0); ctx.lineTo(ax, h); ctx.moveTo(0, ay); ctx.lineTo(w, ay); ctx.stroke();
        ctx.font = font; ctx.fillStyle = g.rgba(Theme.swaTextSoft, 0.95);
        ctx.textBaseline = "top"; ctx.textAlign = "center";
        var ly = Math.min(h - 14, ay + 4);
        for (v = Math.ceil(x0 / step) * step; v <= g.fromX(w); v += step) {
            if (Math.abs(v) < step / 1e6) continue;
            var tx = g.toX(v);
            if (tx > 14 && tx < w - 14) ctx.fillText(G.fmt(v, step), tx, ly);
        }
        ctx.textAlign = ax > w - 40 ? "right" : "left"; ctx.textBaseline = "middle";
        var lx = ax > w - 40 ? ax - 5 : ax + 5;
        for (v = Math.ceil(yBot / step) * step; v <= yTop; v += step) {
            if (Math.abs(v) < step / 1e6) continue;
            var ty = g.toY(v);
            if (ty > 8 && ty < h - 8) ctx.fillText(G.fmt(v, step), lx, ty);
        }
        ctx.textAlign = "left"; ctx.textBaseline = "top";
        if (ax > 18 && ax < w - 18 && ay > 8 && ay < h - 16) ctx.fillText("0", ax + 4, ay + 4);

        // the curves
        var STEP = 2, n = Math.floor(w / STEP) + 1, ys = [], all = [];
        ctx.lineJoin = "round"; ctx.lineCap = "round";
        for (i = 0; i < g.fns.length; i++) {
            if (!g.usable(i)) { ys.push(null); continue; }
            var s = G.sample(g.comp[i].f, x0, ppu, w, STEP);
            ys.push(s);
            var tone = g.palette[g.fns[i].ci % g.palette.length];
            ctx.beginPath(); ctx.strokeStyle = tone; ctx.lineWidth = (g.traceOn && g.traceI === i) ? 2.6 : 2;
            var pen = false, k, py, prev = NaN;
            for (k = 0; k < n; k++) {
                var y = s[k];
                if (isNaN(y)) { pen = false; prev = NaN; continue; }
                py = Math.max(-1e4, Math.min(1e4, g.toY(y)));
                if (pen && G.isBreak(prev, y, h, ppu)) pen = false;
                if (!pen) { ctx.moveTo(k * STEP, py); pen = true; } else ctx.lineTo(k * STEP, py);
                prev = y;
            }
            ctx.stroke();
        }

        // zeros and crossings
        var feats = [];
        if (g.showRoots) {
            for (i = 0; i < g.fns.length; i++) {
                if (!ys[i]) continue;
                var zs = G.crossings(g.comp[i].f, null, ys[i], null, x0, ppu, STEP);
                for (k = 0; k < zs.length; k++) feats.push({ x: zs[k], y: 0, a: i, b: -1 });
                for (var j = i + 1; j < g.fns.length; j++) {
                    if (!ys[j]) continue;
                    var cs = G.crossings(g.comp[i].f, g.comp[j].f, ys[i], ys[j], x0, ppu, STEP);
                    for (k = 0; k < cs.length; k++) feats.push({ x: cs[k], y: g.comp[i].f(cs[k]), a: i, b: j });
                }
            }
        }
        g.feats = feats;
        for (i = 0; i < feats.length; i++) {
            var f = feats[i], fx = g.toX(f.x), fy = g.toY(f.y);
            if (fx < -6 || fx > w + 6 || fy < -6 || fy > h + 6) continue;
            ctx.beginPath(); ctx.arc(fx, fy, f.b < 0 ? 4 : 4.5, 0, Math.PI * 2);
            ctx.fillStyle = g.rgba(Theme.swaSurface, 0.85); ctx.fill();
            ctx.lineWidth = 1.6; ctx.strokeStyle = f.b < 0 ? g.palette[g.fns[f.a].ci % g.palette.length] : Theme.swaWeave; ctx.stroke();
        }

        // the trace
        if (g.traceOn && g.usable(g.traceI)) {
            var txp = g.toX(g.traceX), yv = g.valueAt(g.traceI, g.traceX);
            ctx.beginPath(); ctx.strokeStyle = g.rgba(Theme.swaWeaveGlow, 0.5); ctx.lineWidth = 1; ctx.setLineDash([4, 4]);
            ctx.moveTo(Math.round(txp) + 0.5, 0); ctx.lineTo(Math.round(txp) + 0.5, h);
            if (!isNaN(yv)) { var typ = g.toY(yv); ctx.moveTo(0, Math.round(typ) + 0.5); ctx.lineTo(w, Math.round(typ) + 0.5); }
            ctx.stroke(); ctx.setLineDash([]);
            if (!isNaN(yv)) {
                var dy = g.toY(yv);
                ctx.beginPath(); ctx.arc(txp, dy, 5.5, 0, Math.PI * 2);
                ctx.fillStyle = g.palette[g.fns[g.traceI].ci % g.palette.length]; ctx.fill();
                ctx.lineWidth = 2; ctx.strokeStyle = Theme.swaWeaveGlow; ctx.stroke();
                // a small tag beside the dot
                var tag = "(" + G.fmtVal(g.traceX) + ", " + G.fmtVal(yv) + ")";
                ctx.font = font; var tw = ctx.measureText(tag).width + 12;
                var bx = txp + 10 + tw > w - 4 ? txp - 10 - tw : txp + 10, by = Math.max(4, Math.min(h - 24, dy - 26));
                ctx.fillStyle = g.rgba(Theme.swaSurface, 0.82);
                ctx.fillRect(bx, by, tw, 18);
                ctx.strokeStyle = g.rgba(Theme.swaWeave, 0.7); ctx.lineWidth = 1; ctx.strokeRect(bx + 0.5, by + 0.5, tw - 1, 17);
                ctx.fillStyle = Theme.swaTextValue; ctx.textBaseline = "middle"; ctx.textAlign = "left"; ctx.fillText(tag, bx + 6, by + 9);
            }
        }
        ctx.restore();
    }
}
