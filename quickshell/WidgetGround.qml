pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

// WHAT LIES UNDER THE WIDGETS: how bright the wallpaper is at each place of the strip the widget column stands on, and
// its colour. A small copy of the picture is read ONCE when the wallpaper, the screen or the kind of background changes.
// No timer, no helper program.
//
//   kind   "reading"   the picture is being read: whatever is on show stays as it is
//          "dark"      the shell's own star skies (Starlight, Starlight Voyage) with no picture over them
//          "read"      `at` and `judge` know every place of the strip
//          "unknown"   no picture, or one that cannot be read: the worst is assumed
Item {
    id: gr
    property bool on: true
    // the screen, and the strip of it that is read (x and width, from top to bottom), in px of the screen
    property real screenW: Prefs.deskScreen ? Prefs.deskScreen.width : 0
    property real screenH: Prefs.deskScreen ? Prefs.deskScreen.height : 0
    property real stripX: 0
    property real stripW: 0
    property string kind: "reading"
    property int reads: 0                      // how often a picture was read (for the tests)
    signal turned()                            // there is something new to go by

    width: 1; height: 1
    clip: true
    opacity: 0
    enabled: false

    // ── which picture is on the screen: the same choice shell.qml makes for its background windows ──
    readonly property bool living: SettingsStore.boolValue("living_wallpaper", false)
    readonly property bool planet: Prefs.lookSet === "magma" && Prefs.layeredWallFg !== "" && Prefs.nearPlate
    readonly property bool layered: Prefs.skyWantsLayered && Prefs.layeredWallBg !== ""
    readonly property bool plain: gr.living || (Prefs.skyWantsWallpaper && !gr.planet)
    readonly property string far: gr.layered && (gr.living || !gr.planet) ? Prefs.layeredWallBg : gr.plain && !gr.layered ? gr.wallUrl : ""
    readonly property string near: gr.layered || gr.planet ? Prefs.layeredWallFg : ""
    readonly property bool wantsPicture: gr.plain || gr.layered
    property string wallUrl: ""
    property bool confRead: false
    readonly property string plan: !gr.on || !SettingsStore.loaded || !gr.confRead || gr.screenW < 2 || gr.screenH < 2 || gr.stripW < 2 ? ""
        : [gr.wantsPicture ? "p" : "s", gr.far, gr.near, Math.round(gr.screenW), Math.round(gr.screenH), Math.round(gr.stripX), Math.round(gr.stripW)].join("|")
    onPlanChanged: gr.begin()
    Component.onCompleted: gr.begin()

    FileView {
        id: conf
        path: (Quickshell.env("HOME") || "") + "/.config/nyxus/wallpaper.conf"
        watchChanges: true
        printErrors: false
        onFileChanged: conf.reload()
        onLoaded: {
            var m = /^WALLPAPER_PATH="?([^"\n]*)"?\s*$/m.exec(conf.text());
            var p = m ? m[1] : "", u = p.length < 2 ? "" : p.indexOf("file:") === 0 ? p : "file://" + p.split("/").map(encodeURIComponent).join("/");
            var same = u === gr.wallUrl && gr.confRead;
            gr.wallUrl = u;
            gr.confRead = true;
            if (same && gr.plain) gr.begin();                          // the same name can hold a new picture
        }
        onLoadFailed: { gr.wallUrl = ""; gr.confRead = true; }
    }

    property bool want: false
    property var held: []                                              // the pictures the reader holds on to until it has read them
    readonly property int cell: 4                                     // one reading for 4 x 4 px of the screen
    function begin() {
        gr.want = false;
        gr.held.forEach(function (u) { reader.unloadImage(u); });
        gr.held = [];
        if (gr.plan === "") { gr.kind = "reading"; return; }
        if (gr.far === "" && (gr.wantsPicture || gr.near === "")) { gr.kind = gr.wantsPicture ? "unknown" : "dark"; gr.turned(); return; }
        gr.kind = "reading";
        gr.want = true;
        gr.held = [gr.far, gr.near].filter(function (u) { return u !== ""; });
        gr.held.forEach(function (u) { reader.loadImage(u, Qt.size(Math.ceil(gr.screenW / gr.cell), 0)); });   // small already on loading
        gr.look();
    }
    function look() {
        if (!gr.want) return;
        if (gr.held.some(function (u) { return reader.isImageError(u); })) { gr.want = false; gr.kind = "unknown"; gr.turned(); return; }
        if (gr.here()) reader.requestPaint();
    }
    function here() { return gr.held.every(function (u) { return reader.isImageLoaded(u); }); }
    property var lum: []
    property int cols: 0
    property int rows: 0
    Canvas {
        id: reader
        width: Math.max(1, Math.ceil(gr.stripW / gr.cell)); height: Math.max(1, Math.ceil(gr.screenH / gr.cell))
        onImageLoaded: Qt.callLater(gr.look)                          // also said of a picture that cannot be read
        onPaint: {
            if (!gr.want || !gr.here()) return;                       // a canvas also paints by itself, when it gets its size
            var w = reader.width, h = reader.height, ctx = getContext("2d");
            ctx.fillStyle = "#000000";
            ctx.fillRect(0, 0, w, h);
            gr.held.forEach(function (u) {                            // laid over the whole screen and cut, as the desktop does it
                var im = ctx.createImageData(String(u));
                if (!im || im.width < 1 || im.height < 1) return;
                var s = Math.max(gr.screenW / im.width, gr.screenH / im.height), iw = im.width * s, ih = im.height * s;
                ctx.drawImage(u, ((gr.screenW - iw) / 2 - gr.stripX) / gr.cell, (gr.screenH - ih) / 2 / gr.cell, iw / gr.cell, ih / gr.cell);
            });
            gr.take(ctx.getImageData(0, 0, w, h).data, w, h);
            gr.held.forEach(function (u) { reader.unloadImage(u); });
            gr.held = [];
        }
    }

    // ── the readings ──
    property real hue: 0.58
    property real sat: 0.48
    function linear(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }
    function lumOf(c) { return 0.2126 * gr.linear(c.r) + 0.7152 * gr.linear(c.g) + 0.0722 * gr.linear(c.b); }
    function take(px, w, h) {
        var t = [], i, n = w * h, out = new Array(n), r = 0, g = 0, b = 0, m = 0, ar = 0, ag = 0, ab = 0;
        for (i = 0; i < 256; i++) t.push(gr.linear(i / 255));
        for (i = 0; i < n; i++) {
            var R = px[4 * i], G = px[4 * i + 1], B = px[4 * i + 2], l = 0.2126 * t[R] + 0.7152 * t[G] + 0.0722 * t[B];
            out[i] = l;
            ar += R; ag += G; ab += B;
            if (l > 0.18) { r += R; g += G; b += B; m++; }            // the colour of the bright places: that is where the words turn dark
        }
        if (m < n / 50) { r = ar; g = ag; b = ab; m = n; }
        var c = Qt.rgba(r / m / 255, g / m / 255, b / m / 255, 1);
        gr.hue = c.hslHue < 0 ? 0 : c.hslHue;
        gr.sat = c.hslHue < 0 ? 0 : c.hslSaturation;
        gr.lum = out; gr.cols = w; gr.rows = h;
        gr.want = false;
        gr.reads++;
        gr.kind = "read";
        gr.turned();
    }
    readonly property color own0: Qt.hsla(gr.hue, Math.min(0.48, gr.sat), 0.09, 1)
    readonly property color own2: Qt.hsla(gr.hue, Math.min(0.37, gr.sat * 0.8), 0.18, 1)
    readonly property color tint: Qt.hsla(gr.hue, Math.min(0.48, gr.sat), 0.15, 1)
    readonly property color shadeDark: Qt.hsla(gr.hue, Math.min(0.48, gr.sat), 0.09, 1)
    readonly property color shadeLight: Qt.hsla(gr.hue, Math.min(0.30, gr.sat), 0.94, 1)

    // The darkest and the brightest spot under a rectangle of the screen (one cell in 40 may be out of line: a single star).
    function at(x, y, w, h) {
        if (gr.kind !== "read" || gr.cols < 1) return { lo: 0, hi: 1 };
        x -= gr.stripX + 2; y -= 2; w += 4; h += 4;                      // what is close round the letters counts as well
        var x0 = Math.max(0, Math.min(gr.cols - 1, Math.floor(x / gr.cell))), x1 = Math.max(x0, Math.min(gr.cols - 1, Math.ceil((x + w) / gr.cell) - 1));
        var y0 = Math.max(0, Math.min(gr.rows - 1, Math.floor(y / gr.cell))), y1 = Math.max(y0, Math.min(gr.rows - 1, Math.ceil((y + h) / gr.cell) - 1)), v = [];
        for (var j = y0; j <= y1; j++) for (var i = x0; i <= x1; i++) v.push(gr.lum[j * gr.cols + i]);
        v.sort(function (a, b) { return a - b; });
        return { lo: v[Math.floor((v.length - 1) * 0.025)], hi: v[Math.ceil((v.length - 1) * 0.975)] };
    }

    // ── the choice, for the words of one piece: [{x, y, w, h, tone}] in px of the screen, tone 0 1 2 as in WidgetInk ──
    readonly property var whites: [gr.lumOf(Theme.mbW), gr.lumOf(Theme.mbT1), gr.lumOf(Theme.mbT2)]
    readonly property var darks: [gr.lumOf(gr.own0), gr.lumOf(gr.own0), gr.lumOf(gr.own2)]
    readonly property real enough: 4.5
    function judge(words, isDark) {
        if (gr.kind === "dark" || words.length === 0) return { dark: false, veil: 0, contrast: 21 };
        if (gr.kind !== "read") return { dark: false, veil: gr.veilFor(false, 1), contrast: 1 };
        var white = 21, dark = 21, hi = 0, lo = 1;
        for (var i = 0; i < words.length; i++) {
            var q = words[i], s = gr.at(q.x, q.y, q.w, q.h);
            white = Math.min(white, (gr.whites[q.tone] + 0.05) / (s.hi + 0.05));
            dark = Math.min(dark, (s.lo + 0.05) / (gr.darks[q.tone] + 0.05));
            hi = Math.max(hi, s.hi); lo = Math.min(lo, s.lo);
        }
        // the present words stay as long as they can be read
        var now = isDark ? dark : white, other = isDark ? white : dark, d = now < gr.enough && other > now ? !isDark : isDark, c = d ? dark : white;
        return { dark: d, veil: c >= gr.enough ? 0 : gr.veilFor(d, d ? lo : hi), contrast: c };
    }
    // How much of the shade is needed so that the worst spot carries the words at 4.5 to 1 (a little more is asked for:
    // the shade is soft, and the copy that is read is smaller than the picture).
    function grey(l) { return l <= 0.0031308 ? l * 12.92 : 1.055 * Math.pow(l, 1 / 2.4) - 0.055; }
    function veilFor(isDark, worst) {
        var s = gr.grey(worst), t = gr.grey(gr.lumOf(isDark ? gr.shadeLight : gr.shadeDark)), goal = 5.8;
        var to = gr.grey(isDark ? goal * (gr.darks[0] + 0.05) - 0.05 : (gr.whites[0] + 0.05) / goal - 0.05);
        return Math.max(0, Math.min(0.92, Math.abs(t - s) < 0.01 ? 0 : (to - s) / (t - s)));
    }
}
