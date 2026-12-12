pragma ComponentBehavior: Bound
import QtQuick

// The crop overlay: sits exactly over the straightened picture (it takes that frame's size) and edits
// `ed.cropX/Y/W/H` (fractions of it). Drag inside to move, drag a corner bracket or an edge bar to resize;
// with a ratio chosen the shape holds while you drag. One MouseArea does it all so a drag that leaves the
// handle keeps going. Everything is drawn on whole device pixels.
Item {
    id: crop

    required property var ed
    property real pxW: 0                       // the frame in image pixels, for the size read-out
    property real pxH: 0
    readonly property real frameAspect: crop.pxH > 0 ? crop.pxW / crop.pxH : 1
    readonly property real minPx: 28
    property bool locked: crop.ed.ratio !== "free"

    function snap(v) { return Math.round(v * Theme.dpr) / Theme.dpr; }
    readonly property real cl: crop.snap(crop.ed.cropX * crop.width)
    readonly property real ct: crop.snap(crop.ed.cropY * crop.height)
    readonly property real cr: crop.snap((crop.ed.cropX + crop.ed.cropW) * crop.width)
    readonly property real cb: crop.snap((crop.ed.cropY + crop.ed.cropH) * crop.height)

    // ── what is outside the crop is dimmed (picture content is judged on black: content colour) ──
    readonly property color dim: Theme.soften(Theme.swaVoid, 0.62)
    Rectangle { x: 0; y: 0; width: crop.width; height: crop.ct; color: crop.dim }
    Rectangle { x: 0; y: crop.cb; width: crop.width; height: crop.height - crop.cb; color: crop.dim }
    Rectangle { x: 0; y: crop.ct; width: crop.cl; height: crop.cb - crop.ct; color: crop.dim }
    Rectangle { x: crop.cr; y: crop.ct; width: crop.width - crop.cr; height: crop.cb - crop.ct; color: crop.dim }

    // the crop's own edge and the rule of thirds
    Rectangle {
        x: crop.cl; y: crop.ct; width: crop.cr - crop.cl; height: crop.cb - crop.ct
        color: "transparent"
        border.width: Theme.hair
        border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(Theme.swaTextValue, 0.9)) : Theme.soften(Theme.swaTextValue, 0.9)
    }
    Repeater {
        model: 2
        delegate: Item {
            required property int index
            Rectangle {
                x: crop.snap(crop.cl + (crop.cr - crop.cl) * (parent.index + 1) / 3)
                y: crop.ct; width: Theme.hair; height: crop.cb - crop.ct
                color: Theme.soften(Theme.swaTextValue, 0.30)
            }
            Rectangle {
                x: crop.cl; y: crop.snap(crop.ct + (crop.cb - crop.ct) * (parent.index + 1) / 3)
                width: crop.cr - crop.cl; height: Theme.hair
                color: Theme.soften(Theme.swaTextValue, 0.30)
            }
        }
    }

    // corner brackets: two 3 px bars each, 16 px long
    readonly property int bw: 3
    readonly property int bl: 16
    Repeater {
        model: [{ left: true, top: true }, { left: false, top: true },
                { left: true, top: false }, { left: false, top: false }]
        delegate: Item {
            id: br
            required property var modelData
            x: br.modelData.left ? crop.cl - crop.bw : crop.cr - crop.bl + crop.bw
            y: br.modelData.top ? crop.ct - crop.bw : crop.cb - crop.bl + crop.bw
            width: crop.bl; height: crop.bl
            Rectangle {
                x: 0; y: br.modelData.top ? 0 : br.height - crop.bw
                width: br.width; height: crop.bw
                color: Theme.swaTextValue
            }
            Rectangle {
                x: br.modelData.left ? 0 : br.width - crop.bw; y: 0
                width: crop.bw; height: br.height
                color: Theme.swaTextValue
            }
        }
    }
    // edge bars, centred on each side
    Rectangle { x: crop.snap((crop.cl + crop.cr) / 2 - 10); y: crop.ct - crop.bw; width: 20; height: crop.bw; color: Theme.swaTextValue }
    Rectangle { x: crop.snap((crop.cl + crop.cr) / 2 - 10); y: crop.cb; width: 20; height: crop.bw; color: Theme.swaTextValue }
    Rectangle { x: crop.cl - crop.bw; y: crop.snap((crop.ct + crop.cb) / 2 - 10); width: crop.bw; height: 20; color: Theme.swaTextValue }
    Rectangle { x: crop.cr; y: crop.snap((crop.ct + crop.cb) / 2 - 10); width: crop.bw; height: 20; color: Theme.swaTextValue }

    // size read-out
    Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.78); SwaPool {}
        readonly property string txt: Math.round(crop.ed.cropW * crop.pxW) + " × " + Math.round(crop.ed.cropH * crop.pxH)
        visible: crop.ed.cropped && (crop.cr - crop.cl) > 96 && (crop.cb - crop.ct) > 56
        x: crop.snap((crop.cl + crop.cr) / 2 - width / 2)
        y: crop.cb - height - Theme.s4
        width: readout.implicitWidth + 2 * Theme.s4
        height: readout.implicitHeight + Theme.s2 * 2
        radius: Theme.r1
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.78)
        Text {
            id: readout
            anchors.centerIn: parent
            text: parent.txt
            color: Theme.swaTextValue
            font.family: Theme.swaNum
            font.pixelSize: Theme.tLabel
            font.features: ({ "tnum": 1 })
            renderType: Theme.textCrisp
        }
    }

    // ── the drag ──
    property string grab: ""
    property real gx: 0                        // the press point, in px
    property real gy: 0
    property real l0: 0                        // the crop as it was at the press, in px
    property real t0: 0
    property real r0: 0
    property real b0: 0

    function hit(px, py) {
        var tol = 14;
        var inL = Math.abs(px - crop.cl) <= tol, inR = Math.abs(px - crop.cr) <= tol;
        var inT = Math.abs(py - crop.ct) <= tol, inB = Math.abs(py - crop.cb) <= tol;
        var inX = px > crop.cl - tol && px < crop.cr + tol, inY = py > crop.ct - tol && py < crop.cb + tol;
        if (inT && inL) return "nw";
        if (inT && inR) return "ne";
        if (inB && inL) return "sw";
        if (inB && inR) return "se";
        if (inT && inX) return "n";
        if (inB && inX) return "s";
        if (inL && inY) return "w";
        if (inR && inY) return "e";
        if (px > crop.cl && px < crop.cr && py > crop.ct && py < crop.cb) return "move";
        return "";
    }
    function cursorFor(g) {
        switch (g) {
        case "nw": case "se": return Qt.SizeFDiagCursor;
        case "ne": case "sw": return Qt.SizeBDiagCursor;
        case "n": case "s": return Qt.SizeVerCursor;
        case "w": case "e": return Qt.SizeHorCursor;
        case "move": return Qt.SizeAllCursor;
        }
        return Qt.ArrowCursor;
    }
    function put(l, t, r, b) {
        var W = crop.width, H = crop.height;
        crop.ed.cropX = Math.max(0, Math.min(1, l / W));
        crop.ed.cropY = Math.max(0, Math.min(1, t / H));
        crop.ed.cropW = Math.max(0.0001, Math.min(1 - crop.ed.cropX, (r - l) / W));
        crop.ed.cropH = Math.max(0.0001, Math.min(1 - crop.ed.cropY, (b - t) / H));
    }
    function drag(px, py) {
        var W = crop.width, H = crop.height, g = crop.grab, m = crop.minPx;
        var dx = px - crop.gx, dy = py - crop.gy;
        var l = crop.l0, t = crop.t0, r = crop.r0, b = crop.b0;
        var rr = crop.ed.ratioValue(crop.frameAspect);          // w / h in PIXELS (frame fractions scale by the frame)
        if (g === "move") {
            var w = r - l, h = b - t;
            l = Math.max(0, Math.min(W - w, l + dx)); t = Math.max(0, Math.min(H - h, t + dy));
            crop.put(l, t, l + w, t + h);
            return;
        }
        var west = g.indexOf("w") >= 0, east = g.indexOf("e") >= 0, north = g.indexOf("n") >= 0, south = g.indexOf("s") >= 0;
        if (rr <= 0) {                                           // free
            if (west) l = Math.max(0, Math.min(r - m, l + dx));
            if (east) r = Math.min(W, Math.max(l + m, r + dx));
            if (north) t = Math.max(0, Math.min(b - m, t + dy));
            if (south) b = Math.min(H, Math.max(t + m, b + dy));
            crop.put(l, t, r, b);
            return;
        }
        // locked ratio: the frame is shown at one scale, so the crop's on-screen w / h is its pixel ratio `rr`
        var sr = rr;
        var fx = west ? r : l, fy = north ? b : t;                // the fixed corner / edge
        if ((north || south) && !(west || east)) {                // top / bottom edge: height leads, width follows about the centre
            var cx = (l + r) / 2;
            var nh = south ? Math.max(m, Math.min(H - t, (b + dy) - t)) : Math.max(m, Math.min(b, b - (t + dy)));
            var nw = nh * sr;
            var maxw = 2 * Math.min(cx, W - cx);
            if (nw > maxw) { nw = maxw; nh = nw / sr; }
            crop.put(cx - nw / 2, south ? t : b - nh, cx + nw / 2, south ? t + nh : b);
            return;
        }
        if ((west || east) && !(north || south)) {                // left / right edge: width leads, height follows
            var cy = (t + b) / 2;
            var w2 = east ? Math.max(m, Math.min(W - l, (r + dx) - l)) : Math.max(m, Math.min(r, r - (l + dx)));
            var h2 = w2 / sr;
            var maxh = 2 * Math.min(cy, H - cy);
            if (h2 > maxh) { h2 = maxh; w2 = h2 * sr; }
            crop.put(east ? l : r - w2, cy - h2 / 2, east ? l + w2 : r, cy + h2 / 2);
            return;
        }
        // a corner: the opposite corner stays put, the pointer picks the size
        var mx = (west ? l : r) + dx, my = (north ? t : b) + dy;
        var w3 = Math.abs(mx - fx), h3 = Math.abs(my - fy);
        if (w3 / Math.max(1, h3) > sr) w3 = h3 * sr; else h3 = w3 / sr;
        var availW = west ? fx : W - fx, availH = north ? fy : H - fy;
        if (w3 > availW) { w3 = availW; h3 = w3 / sr; }
        if (h3 > availH) { h3 = availH; w3 = h3 * sr; }
        if (w3 < m) { w3 = m; h3 = w3 / sr; }
        if (h3 < m / sr) { h3 = m / sr; w3 = h3 * sr; }
        crop.put(west ? fx - w3 : fx, north ? fy - h3 : fy, west ? fx : fx + w3, north ? fy : fy + h3);
    }

    MouseArea {
        id: area
        anchors.fill: parent
        anchors.margins: -14                                      // the brackets stand half outside the picture
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        preventStealing: true
        cursorShape: crop.cursorFor(crop.grab !== "" ? crop.grab : crop.hit(area.mouseX - 14, area.mouseY - 14))
        onPressed: function (m) {
            var px = m.x - 14, py = m.y - 14;
            var g = crop.hit(px, py);
            if (g === "") return;
            crop.grab = g; crop.gx = px; crop.gy = py;
            crop.l0 = crop.cl; crop.t0 = crop.ct; crop.r0 = crop.cr; crop.b0 = crop.cb;
        }
        onPositionChanged: function (m) { if (crop.grab !== "") crop.drag(m.x - 14, m.y - 14); }
        onReleased: crop.grab = ""
        onCanceled: crop.grab = ""
    }
}
