// WatchDial.qml - the Clock widget's ANALOG face (clock-dial-1211; owner 12-11 3:50 AM: "an old-school round clock with
// really, really nice detail"). A black dial under the sapphire crystal, drawn like a luxury watch:
//   the case     a stepped polished bezel (outer chamfer faces the light, inner chamfer faces away), a dark rehaut
//   the dial     a very fine sunburst on the three-blacks ground (two lit lobes on the light's axis, never above ~20 sRGB),
//                a flat printed minute track (minute, five-minute and half-minute ticks) inside a hairline
//   the indices  applied faceted batons (double at 12): four bevels shaded by how each faces the light, a lume inlay,
//                a short shadow on the dial
//   at 3         the date in a bevelled window (its wheel recessed under the dial)
//   at 9         a 24-hour day / night sub-dial: noon at the top, the daylight arc from sunrise to sunset in gold,
//                one small hand that turns once a day (this is where AM / PM is read)
//   at 6         the moon, in its real phase for the date, in a recessed night sky
//   the hands    dauphine hour and minute hands (two polished facets: the lit one and the dark one swap as the hand
//                turns under the light), a lume slot, a counterweighted gold seconds hand, a domed centre cap, and a
//                shadow under each
//   the lume     hands and indices carry a warm lume that charges after sunset (`night`, from today's sunrise / sunset)
//   the crystal  CrystalCover (the kit: lit rim, edge bloom, hair bevel) cut round, with one warm prism glint on the rim
// One light, top-left. Colours from Theme (watch*). Everything is laid out on a 236 px dial and scaled (`u`).
//
// CHEAP: the dial, the indices and the sub-dials are ONE Canvas painted when its inputs change (the size, the day, the
// moon, sunrise / sunset, the night step) - never per frame. The hands are vector Shapes that only ROTATE; the hour and
// minute hands move once a second, the seconds hand 8 times a second (`beat`, the default: the beat of a 28,800 vph
// movement, which is how a mechanical watch sweeps), 24 times a second (`sweep`, a glide) or once a second (`tick`). Nothing runs while `running` is false (the card is hidden or the desk is locked); while the desk is `idle`
// the sweep rests and the hands tick once a second, so a glance still reads the right time.
// Reduce motion = the seconds hand ticks once a second. Reduce transparency = the crystal is its rim alone.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes

Item {
    id: wd
    property bool running: true                // the card is on screen and the desk is unlocked; false = nothing runs at all
    property bool idle: false                  // nobody has touched the machine for a while: the sweep rests, the hands tick on
    property string seconds: "beat"            // "beat" | "sweep" | "tick" | "off"
    property var daylight: null                // { riseMin, setMin }: minutes after local midnight (null = a plain 6:30 / 19:00 day)
    property real freezeMs: -1                 // checks only: a fixed moment (ms since the epoch); -1 = the real clock
    implicitWidth: 236
    implicitHeight: 236

    readonly property real d: Math.min(wd.width, wd.height)
    readonly property real rad: wd.d / 2
    readonly property real u: wd.rad / 118       // the design is drawn at R = 118
    readonly property int pad: Math.ceil(6 * wd.u)   // room round the case for its shadow

    // ── the time ────────────────────────────────────────────────────────────────────────────────────────────────────
    property real nowMs: Date.now()
    readonly property real tSec: Math.floor(wd.nowMs / 1000)
    readonly property var at: new Date(wd.tSec * 1000)             // remade once a second
    readonly property int hh: wd.at.getHours()
    readonly property int mm: wd.at.getMinutes()
    readonly property int ss: wd.at.getSeconds()
    readonly property int dayNum: wd.at.getDate()
    readonly property int minOfDay: wd.hh * 60 + wd.mm
    readonly property real hourAng: ((wd.hh % 12) + wd.mm / 60 + wd.ss / 3600) * 30
    readonly property real minAng: (wd.mm + wd.ss / 60) * 6
    readonly property real secFrac: wd.mode === "sweep" ? (wd.nowMs % 1000) / 1000
                                  : wd.mode === "beat" ? Math.floor((wd.nowMs % 1000) * Theme.watchBeatHz / 1000) / Theme.watchBeatHz : 0
    readonly property real secAng: (wd.ss + wd.secFrac) * 6
    readonly property real dayAng: wd.minOfDay / 1440 * 360 + 180   // the 24 h hand: noon at the top

    readonly property bool showSeconds: wd.seconds !== "off"
    // what drives the hands right now: "stop" (nothing runs), "tick" (1 / s), "beat" (8 / s), "sweep" (24 / s)
    readonly property string mode: !wd.running || wd.freezeMs >= 0 ? "stop"
                                 : (Theme.stillMotion || wd.idle || wd.seconds === "off" || wd.seconds === "tick") ? "tick"
                                 : wd.seconds === "sweep" ? "sweep" : "beat"
    function sync() { wd.nowMs = wd.freezeMs >= 0 ? wd.freezeMs : Date.now(); }
    onFreezeMsChanged: wd.sync()
    onModeChanged: wd.sync()
    Component.onCompleted: wd.sync()
    FrameAnimation { running: wd.mode === "sweep" && Theme.watchSweepHz <= 0; onTriggered: wd.sync() }
    Timer {
        running: wd.mode === "beat" || (wd.mode === "sweep" && Theme.watchSweepHz > 0)
        repeat: true
        interval: Math.max(8, Math.round(1000 / (wd.mode === "beat" ? Theme.watchBeatHz : Math.max(1, Theme.watchSweepHz))))
        onTriggered: wd.sync()
    }
    Timer {
        id: tickT
        running: wd.mode === "tick"
        repeat: true; triggeredOnStart: true; interval: 1000
        onTriggered: { wd.sync(); tickT.interval = 1000 - (Date.now() % 1000) + 4; }   // lands just after each second
    }

    // ── night: 0 by day, 1 after dusk; 50 minutes of twilight round sunrise and sunset, in sixteenths ─────────────────
    readonly property real riseMin: wd.daylight && wd.daylight.riseMin !== undefined ? wd.daylight.riseMin : 390
    readonly property real setMin: wd.daylight && wd.daylight.setMin !== undefined ? wd.daylight.setMin : 1140
    readonly property real night: {
        var up = Math.min((wd.minOfDay - (wd.riseMin - 25)) / 50, ((wd.setMin + 25) - wd.minOfDay) / 50);
        return Math.round((1 - Math.max(0, Math.min(1, up))) * 16) / 16;
    }
    // ── the moon: its age in the synodic month, from the date (new moon 2000-01-06 18:14 UTC) ──────────────────────────
    readonly property real moonTurn: {
        var syn = 29.530588853, age = ((wd.tSec * 1000 - Date.UTC(2000, 0, 6, 18, 14)) / 86400000) % syn;
        if (age < 0) age += syn;
        return Math.round(age / syn * 240) / 240;                  // 0 new, .5 full; repainted ~8 times a day
    }

    // how a polished facet reads under the one light: `nx, ny` is its normal on screen (y down)
    // (polished metal: the swing from lit to dark is steeper than a matte surface's, hence the 1.5)
    function lit(nx, ny) { return Math.pow(Math.max(0, Math.min(1, 0.5 - 0.5 * 1.5 * 0.7071 * (nx + ny))), 1.25); }
    // a hand's facet: side -1 = the one on its left, +1 = on its right; `deg` = where the hand points (clockwise from 12)
    function facetInk(side, deg) {
        var a = Math.round(deg / 2) * 2 * Math.PI / 180;
        return Theme.mix(Theme.watchFacetDark, Theme.watchFacetLit, wd.lit(side * Math.cos(a), side * Math.sin(a)));
    }
    readonly property color lumeInk: Theme.mix(Theme.watchLume, Theme.watchLumeGlow, wd.night)
    // 12-11 THEME MASTER (opt-in; default false = unchanged): the seconds hand and the day arc are drawn in the ONE
    // light (Theme.mxL: gold, or cream when Settings > Appearance > Light says so). The dial, bezel and hands already
    // are the three blacks' materials (every ground <= sRGB 16, polished facets, cream print).
    property bool mx: false
    readonly property color secondInk: wd.mx ? Theme.mxL : Theme.watchSecond
    readonly property color secondDarkInk: wd.mx ? Theme.mxL2 : Theme.watchSecondDark

    // ══ the case, the dial, the indices, the sub-dials: painted once per change ═══════════════════════════════════════
    Canvas {
        id: face
        x: -wd.pad; y: -wd.pad
        width: Math.ceil(wd.d) + 2 * wd.pad; height: width
        renderTarget: Canvas.Image
        readonly property string key: [wd.d, wd.night, wd.moonTurn, wd.riseMin, wd.setMin, wd.daylight !== null, wd.secondInk].join("|")
        onKeyChanged: requestPaint()
        onAvailableChanged: if (available) requestPaint()
        Component.onCompleted: requestPaint()
        onPaint: {
            var g = getContext("2d");
            g.reset();
            if (wd.rad < 20) return;
            var TAU = 2 * Math.PI, n = wd.night, amb = 1 - 0.30 * n, LIGHT = 0.75 * Math.PI;   // the light: top-left
            function css(c, a) { return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + (a === undefined ? c.a : a) + ")"; }
            function mixc(a, b, t) { return css(Theme.mix(a, b, t)); }
            function shade(a) { return css(Theme.watchShadow, a); }                   // a shadow: the token's black at this strength
            function steel(t) { t *= amb; return t < 0.5 ? mixc(Theme.watchSteelDark, Theme.watchSteelMid, t * 2) : mixc(Theme.watchSteelMid, Theme.watchSteelLit, (t - 0.5) * 2); }
            function conic(cx, cy, rot, stops, ink) {
                var cg = g.createConicalGradient(cx, cy, rot);
                for (var i = 0; i < stops.length; i++) cg.addColorStop(stops[i][0], ink(stops[i][1]));
                return cg;
            }
            function ring(r0, r1, fill) {                                             // an annulus, as one wide stroke
                g.beginPath(); g.arc(0, 0, (r0 + r1) / 2, 0, TAU, false); g.closePath();
                g.strokeStyle = fill; g.lineWidth = r1 - r0; g.stroke();
            }
            function disc(cx, cy, r, fill) { g.beginPath(); g.arc(cx, cy, r, 0, TAU, false); g.closePath(); g.fillStyle = fill; g.fill(); }
            function circle(cx, cy, r, stroke, w) { g.beginPath(); g.arc(cx, cy, r, 0, TAU, false); g.closePath(); g.strokeStyle = stroke; g.lineWidth = w; g.stroke(); }
            function P(x, y, a) { var c = Math.cos(a), s = Math.sin(a); return [x * c - y * s, x * s + y * c]; }   // local (up = -y) turned clockwise by a
            function poly(pts, fill, dx, dy) {
                g.beginPath();
                for (var i = 0; i < pts.length; i++) { if (i === 0) g.moveTo(pts[i][0] + (dx || 0), pts[i][1] + (dy || 0)); else g.lineTo(pts[i][0] + (dx || 0), pts[i][1] + (dy || 0)); }
                g.closePath(); g.fillStyle = fill; g.fill();
            }
            function facet(nx, ny, a) { var v = P(nx, ny, a); return mixc(Theme.watchFacetDark, Theme.watchFacetLit, wd.lit(v[0], v[1]) * (1 - 0.18 * n)); }
            var cream = Theme.watchPrint, lume = css(wd.lumeInk);

            g.save();
            g.translate(wd.pad + wd.rad, wd.pad + wd.rad);
            g.scale(wd.u, wd.u);

            // the case's shadow on the glass card (down-right)
            var cs = g.createRadialGradient(1.2, 2.2, 114, 1.2, 2.2, 123);
            cs.addColorStop(0, shade(0.55)); cs.addColorStop(0.45, shade(0.30)); cs.addColorStop(1, shade(0));
            disc(1.2, 2.2, 123, cs);

            // ── the bezel: outer chamfer (faces the light), ridge, inner chamfer (faces away), then the rehaut ──
            ring(113.4, 118, conic(0, 0, LIGHT, [[0, 1], [0.028, 0.80], [0.07, 0.44], [0.15, 0.10], [0.26, 0.20], [0.33, 0.05], [0.45, 0.26],
                                                [0.50, 0.58], [0.55, 0.26], [0.66, 0.05], [0.74, 0.15], [0.85, 0.10], [0.93, 0.44], [0.972, 0.80], [1, 1]], steel));
            ring(110, 113.4, conic(0, 0, LIGHT + Math.PI, [[0, 0.62], [0.05, 0.34], [0.16, 0.07], [0.40, 0.03], [0.50, 0.16], [0.60, 0.03], [0.84, 0.07], [0.95, 0.34], [1, 0.62]], steel));
            var rg = g.createLinearGradient(-83, -83, 83, 83);
            rg.addColorStop(0, css(Theme.watchSteelLit, 0.70 * amb)); rg.addColorStop(0.42, css(Theme.watchSteelLit, 0.05)); rg.addColorStop(1, css(Theme.watchSteelLit, 0.22 * amb));
            circle(0, 0, 113.4, rg, 0.6);                                               // the ridge between the two chamfers
            var og = g.createLinearGradient(-83, -83, 83, 83);
            og.addColorStop(0, css(Theme.watchSteelLit, 0.50 * amb)); og.addColorStop(0.5, css(Theme.watchSteelLit, 0.06)); og.addColorStop(1, shade(0.5));
            circle(0, 0, 117.6, og, 0.8);                                               // the case's outer edge
            ring(106.5, 110, conic(0, 0, LIGHT + Math.PI, [[0, 0.30], [0.08, 0.12], [0.22, 0.02], [0.78, 0.02], [0.92, 0.12], [1, 0.30]], steel));   // rehaut: its far lip lit

            // ── the dial ──
            g.save();
            g.beginPath(); g.arc(0, 0, 106.5, 0, TAU, false); g.closePath(); g.clip();
            function ground(t) { return mixc(Theme.watchDialDeep, Theme.watchDialLift, t * amb); }
            disc(0, 0, 107, conic(0, 0, LIGHT, [[0, 1], [0.045, 0.74], [0.11, 0.30], [0.25, 0], [0.39, 0.30], [0.455, 0.62], [0.5, 0.84],
                                               [0.545, 0.62], [0.61, 0.30], [0.75, 0], [0.89, 0.30], [0.955, 0.74], [1, 1]], ground));
            // the brushing: 360 hair rays, each a touch lighter or darker than the ground
            g.lineCap = "butt"; g.lineWidth = 0.45;
            for (var i = 0; i < 360; i++) {
                var h = Math.sin(i * 12.9898 + 4.1) * 43758.5453; h = h - Math.floor(h);
                var ra = (i + h * 0.6) * TAU / 360, cx = Math.sin(ra), cy = -Math.cos(ra);
                g.strokeStyle = h > 0.5 ? css(cream, (h - 0.5) * 0.065 * amb) : shade((0.5 - h) * 0.55);
                g.beginPath(); g.moveTo(cx * 5, cy * 5); g.lineTo(cx * 97.5, cy * 97.5); g.stroke();
            }
            var vg = g.createRadialGradient(0, 0, 40, 0, 0, 100);
            vg.addColorStop(0, shade(0)); vg.addColorStop(1, shade(0.30));
            disc(0, 0, 98, vg);
            // the minute track: a flat ring inside a printed hairline
            ring(97.5, 107, css(Theme.watchTrack));
            circle(0, 0, 97.5, css(cream, 0.24 * amb + 0.06), 0.6);
            for (i = 0; i < 120; i++) {
                var ta = i * TAU / 120, sx = Math.sin(ta), sy = -Math.cos(ta), five = i % 10 === 0, whole = i % 2 === 0;
                var t0 = five ? 99.4 : (whole ? 100.8 : 103.3);
                g.strokeStyle = css(cream, five ? 0.96 : (whole ? 0.82 : 0.42)); g.lineWidth = five ? 1.5 : (whole ? 1.0 : 0.6);
                g.beginPath(); g.moveTo(sx * t0, sy * t0); g.lineTo(sx * 105.4, sy * 105.4); g.stroke();
            }

            // a recess cut into the dial: a Deep floor with fine concentric azurage, shade under its near lip, light on its far lip
            function recess(cx, cy, r, azure) {
                disc(cx, cy, r, css(Theme.watchTrack));
                if (azure) for (var rr = 2.2; rr < r - 1; rr += 1.7) circle(cx, cy, rr, css(cream, 0.050 * amb), 0.5);
            }
            function recessLip(cx, cy, r) {
                g.save(); g.beginPath(); g.arc(cx, cy, r, 0, TAU, false); g.closePath(); g.clip();
                var sg = g.createRadialGradient(cx + 1.3, cy + 2.0, Math.max(0, r - 6), cx + 1.3, cy + 2.0, r + 1.6);
                sg.addColorStop(0, shade(0)); sg.addColorStop(1, shade(0.85));
                disc(cx, cy, r + 1, sg);
                g.restore();
                circle(cx, cy, r, conic(cx, cy, LIGHT + Math.PI, [[0, 0.46], [0.09, 0.26], [0.24, 0.08], [0.5, 0.10], [0.76, 0.08], [0.91, 0.26], [1, 0.46]],
                                        function (t) { return css(Theme.watchSteelLit, t * amb); }), 1);
            }

            // ── at 9: the 24 hours. Noon at the top, midnight at the foot; the daylight arc from sunrise to sunset ──
            var dx = -50, dr = 23;
            recess(dx, 0, dr, true);
            for (i = 0; i < 24; i++) {
                var da = i * TAU / 24, qx = Math.sin(da), qy = -Math.cos(da), six = i % 6 === 0;
                g.strokeStyle = css(cream, six ? 0.90 : 0.46); g.lineWidth = six ? 0.9 : 0.55;
                g.beginPath(); g.moveTo(dx + qx * (six ? 18.6 : 19.7), qy * (six ? 18.6 : 19.7)); g.lineTo(dx + qx * 21.5, qy * 21.5); g.stroke();
            }
            var a0 = wd.riseMin / 1440 * TAU + Math.PI / 2, a1 = wd.setMin / 1440 * TAU + Math.PI / 2;   // canvas angles: a clock angle less a quarter turn
            g.lineCap = "round";
            g.beginPath(); g.arc(dx, 0, 16.2, a1, a0 + TAU, false); g.strokeStyle = css(cream, 0.20); g.lineWidth = 0.7; g.stroke();      // the night
            g.beginPath(); g.arc(dx, 0, 16.2, a0, a1, false); g.strokeStyle = css(wd.secondInk, 0.95); g.lineWidth = 1.7; g.stroke();   // the day
            g.lineCap = "butt";
            recessLip(dx, 0, dr);

            // ── at 6: the moon in tonight's phase, in a recessed sky ──
            var my = 50, mr = 21, mR = 11.6, turn = wd.moonTurn, phi = turn * TAU, waxing = turn < 0.5;
            recess(0, my, mr, false);
            var stars = [[-14, -9, 0.6, 0.95], [-16.5, 4, 0.45, 0.7], [-10, 14.5, 0.55, 0.85], [13, -12, 0.55, 0.9], [16.5, 3, 0.45, 0.7], [10, 15, 0.6, 0.8],
                         [-4, -17, 0.45, 0.7], [3, 18, 0.4, 0.6], [17, -6, 0.4, 0.55], [-18, -3, 0.35, 0.55]];
            for (i = 0; i < stars.length; i++) disc(stars[i][0], my + stars[i][1], stars[i][2], css(cream, stars[i][3]));
            var kk = (1 - Math.cos(phi)) / 2;                                           // how much of the disc is lit
            var mh = g.createRadialGradient(0, my, mR * 0.9, 0, my, mR * 1.75);
            mh.addColorStop(0, css(Theme.watchLumeGlow, 0.16 * kk)); mh.addColorStop(1, css(Theme.watchLumeGlow, 0));
            disc(0, my, mR * 1.75, mh);
            disc(0, my, mR, css(Theme.watchMoonShade));
            if (kk > 0.004) {
                var tc = Math.cos(waxing ? phi : TAU - phi), sgn = waxing ? 1 : -1;
                g.save();
                g.beginPath();
                g.moveTo(0, my - mR);
                g.arc(0, my, mR, -Math.PI / 2, Math.PI / 2, !waxing);                   // the lit limb
                for (var s = 1; s <= 28; s++) { var yy = mR - s * (2 * mR / 28); g.lineTo(sgn * mR * tc * Math.sqrt(Math.max(0, 1 - (yy / mR) * (yy / mR))), my + yy); }   // the terminator
                g.closePath(); g.clip();
                var mg = g.createRadialGradient(-2.2, my - 2.6, 1, 0, my, mR);
                mg.addColorStop(0, css(Theme.watchFacetLit)); mg.addColorStop(0.7, css(Theme.watchMoon)); mg.addColorStop(1, css(Theme.watchMoonMare));
                disc(0, my, mR + 1, mg);
                var mare = css(Theme.watchMoonMare, 0.55);
                g.fillStyle = mare;
                g.beginPath(); g.ellipse(-6.4, my - 6.2, 6.6, 5.2); g.fill();
                g.beginPath(); g.ellipse(-1.2, my - 2.4, 5.4, 4.2); g.fill();
                g.beginPath(); g.ellipse(-5.6, my + 1.6, 4.2, 5.0); g.fill();
                g.beginPath(); g.ellipse(2.6, my + 3.4, 3.4, 2.8); g.fill();
                g.restore();
            }
            circle(0, my, mR, css(cream, 0.24), 0.5);
            recessLip(0, my, mr);

            // ── at 3: the date window. The wheel sits under the dial: shade from the top and left edges of the cut ──
            var wx0 = 68, wx1 = 92, wy = 7.6;
            g.fillStyle = css(Theme.watchWheel); g.fillRect(wx0, -wy, wx1 - wx0, 2 * wy);
            var ws = g.createLinearGradient(0, -wy, 0, -wy + 4.5); ws.addColorStop(0, shade(0.9)); ws.addColorStop(1, shade(0));
            g.fillStyle = ws; g.fillRect(wx0, -wy, wx1 - wx0, 4.5);
            var wl = g.createLinearGradient(wx0, 0, wx0 + 3.5, 0); wl.addColorStop(0, shade(0.8)); wl.addColorStop(1, shade(0));
            g.fillStyle = wl; g.fillRect(wx0, -wy, 3.5, 2 * wy);

            // the bezel's own shade on the dial, deepest under the lit (top-left) side
            var bs = g.createRadialGradient(1.8, 2.8, 97, 1.8, 2.8, 110);
            bs.addColorStop(0, shade(0)); bs.addColorStop(1, shade(0.72));
            disc(0, 0, 107, bs);
            g.restore();
            circle(0, 0, 106.5, css(cream, 0.10 * amb), 0.5);

            // the window's applied frame: four bevels, the top and left ones facing the light
            var fo = 2.2, F0 = [wx0 - fo, -wy - fo], F1 = [wx1 + fo, -wy - fo], F2 = [wx1 + fo, wy + fo], F3 = [wx0 - fo, wy + fo];
            var I0 = [wx0, -wy], I1 = [wx1, -wy], I2 = [wx1, wy], I3 = [wx0, wy];
            poly([F0, F1, F2, F3, F0, I0, I3, I2, I1, I0], css(Theme.watchShadow), 1.0, 1.6);
            poly([F0, F1, I1, I0], facet(0, -1, 0)); poly([F1, F2, I2, I1], facet(1, 0, 0));
            poly([F2, F3, I3, I2], facet(0, 1, 0));  poly([F3, F0, I0, I3], facet(-1, 0, 0));

            // ── the applied indices: faceted batons, a lume inlay, a short shadow. Double at 12, none at 3 (the date) ──
            function baton(a, xo, hw, r0, r1) {
                var c = Math.min(1.5, hw * 0.44);
                var A = P(xo - hw, -r1, a), B = P(xo + hw, -r1, a), C = P(xo + hw, -r0, a), D = P(xo - hw, -r0, a);
                var a2 = P(xo - hw + c, -r1 + c, a), b2 = P(xo + hw - c, -r1 + c, a), c2 = P(xo + hw - c, -r0 - c, a), d2 = P(xo - hw + c, -r0 - c, a);
                poly([A, B, C, D], css(Theme.watchShadow), 1.1, 1.7);
                if (n > 0) {                                                            // the lume's glow after dusk
                    g.lineJoin = "round";
                    g.beginPath(); g.moveTo(A[0], A[1]); g.lineTo(B[0], B[1]); g.lineTo(C[0], C[1]); g.lineTo(D[0], D[1]); g.closePath();
                    g.strokeStyle = css(Theme.watchLumeGlow, 0.075 * n); g.lineWidth = 7; g.stroke();
                    g.strokeStyle = css(Theme.watchLumeGlow, 0.13 * n); g.lineWidth = 3.2; g.stroke();
                }
                poly([A, B, C, D], facet(0, -1, a));
                poly([A, B, b2, a2], facet(0, -1, a)); poly([B, C, c2, b2], facet(1, 0, a));
                poly([C, D, d2, c2], facet(0, 1, a));  poly([D, A, a2, d2], facet(-1, 0, a));
                poly([a2, b2, c2, d2], lume);
            }
            for (i = 0; i < 12; i++) {
                if (i === 3) continue;
                var ia = i * TAU / 12;
                if (i === 0) { baton(ia, -3.5, 2.6, 77, 95); baton(ia, 3.5, 2.6, 77, 95); }
                else baton(ia, 0, 3.1, (i === 6 || i === 9) ? 79 : 77, 95);
            }
            g.restore();
        }
    }

    // ── what is printed on the dial (native text, on whole pixels) ──────────────────────────────────────────────────
    component Print: Text {
        property real cx: 0                     // centre, in dial units from the dial's centre
        property real cy: 0
        x: Math.round(wd.rad + cx * wd.u - width / 2)
        y: Math.round(wd.rad + cy * wd.u - height / 2)
        textFormat: Text.PlainText
        renderType: Theme.textCrisp
        color: Theme.watchPrint
        font.family: Theme.fUi
    }
    Print {
        cx: 1.7; cy: -46                        // the tracking trails the last letter
        visible: wd.u >= 0.6
        text: "NYXUS"; opacity: 0.94
        font.family: "Michroma"; font.pixelSize: Math.max(7, Math.round(8.5 * wd.u)); font.letterSpacing: 3.4 * wd.u
    }
    Print {
        cx: 80; cy: 0.4
        visible: wd.u >= 0.7
        text: String(wd.dayNum)
        font.family: Theme.fUiTitle; font.pixelSize: Math.max(9, Math.round(12.5 * wd.u)); font.weight: Font.DemiBold; font.features: { "tnum": 1 }
    }
    Repeater {
        model: [{ t: "12", x: 0, y: -10.4 }, { t: "18", x: 10.2, y: 0 }, { t: "24", x: 0, y: 10.6 }, { t: "6", x: -10.6, y: 0 }]
        delegate: Print {
            required property var modelData
            visible: wd.u >= 0.95
            cx: -50 + modelData.x; cy: modelData.y
            text: modelData.t; opacity: 0.72
            font.family: Theme.fNum; font.pixelSize: Math.max(6, Math.round(6.4 * wd.u)); font.weight: Font.DemiBold
        }
    }

    // ══ the hands: vector, laid out on a 208-unit square whose centre is the dial's centre; they only rotate ═════════
    component Arm: Shape {                      // one turning layer
        x: wd.rad - 104; y: wd.rad - 104; width: 208; height: 208
        scale: wd.u; transformOrigin: Item.Center
        preferredRendererType: Shape.CurveRenderer
    }
    component BladeShade: Arm {                 // the shadow a dauphine hand casts on the dial
        id: bs
        property real len: 60
        property real hw: 5
        property real tail: 12
        readonly property real sh: bs.len * 0.17      // the shoulders: where the blade is widest
        ShapePath {
            strokeColor: "transparent"; fillColor: Theme.watchShadow
            PathPolyline { path: [Qt.point(104, 104 - bs.len), Qt.point(104 + bs.hw, 104 - bs.sh), Qt.point(104, 104 + bs.tail), Qt.point(104 - bs.hw, 104 - bs.sh), Qt.point(104, 104 - bs.len)] }
        }
    }
    component Blade: Arm {                      // a dauphine hand: the left facet, the right facet, the lume slot
        id: bl
        property real len: 60
        property real hw: 5
        property real tail: 12
        property real slot0: 16                 // the lume slot, from / to (units from the centre), and its half width
        property real slot1: 46
        property real slotHw: 1.15
        readonly property real sh: bl.len * 0.17      // the shoulders: where the blade is widest
        ShapePath {
            // the whole kite in the left facet's ink; the right facet lies on top of its half, so the ridge between the
            // two is a blend of the two facets and never lets the dial show through as a dark hairline
            strokeColor: "transparent"; fillColor: wd.facetInk(-1, bl.rotation)
            PathPolyline { path: [Qt.point(104, 104 - bl.len), Qt.point(104 + bl.hw, 104 - bl.sh), Qt.point(104, 104 + bl.tail), Qt.point(104 - bl.hw, 104 - bl.sh), Qt.point(104, 104 - bl.len)] }
        }
        ShapePath {
            strokeColor: "transparent"; fillColor: wd.facetInk(1, bl.rotation)
            PathPolyline { path: [Qt.point(104, 104 - bl.len), Qt.point(104 + bl.hw, 104 - bl.sh), Qt.point(104, 104 + bl.tail), Qt.point(104, 104 - bl.len)] }
        }
        ShapePath {                             // the lume's glow after dusk: two soft passes under the slot
            strokeColor: Theme.soften(Theme.watchLumeGlow, 0.10 * wd.night); strokeWidth: 7; capStyle: ShapePath.RoundCap; fillColor: "transparent"
            startX: 104; startY: 104 - bl.slot0
            PathLine { x: 104; y: 104 - bl.slot1 }
        }
        ShapePath {
            strokeColor: Theme.soften(Theme.watchLumeGlow, 0.20 * wd.night); strokeWidth: 4; capStyle: ShapePath.RoundCap; fillColor: "transparent"
            startX: 104; startY: 104 - bl.slot0
            PathLine { x: 104; y: 104 - bl.slot1 }
        }
        ShapePath {
            strokeColor: wd.lumeInk; strokeWidth: 2 * bl.slotHw; capStyle: ShapePath.RoundCap; fillColor: "transparent"
            startX: 104; startY: 104 - bl.slot0
            PathLine { x: 104; y: 104 - bl.slot1 }
        }
    }

    // the 24 h hand in its sub-dial (turns once a day)
    Shape {
        x: wd.rad - 50 * wd.u - 24; y: wd.rad - 24; width: 48; height: 48
        scale: wd.u; transformOrigin: Item.Center
        rotation: wd.dayAng
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"; fillColor: Theme.watchFacetLit
            PathPolyline { path: [Qt.point(24, 24 - 17.6), Qt.point(25.5, 24), Qt.point(24, 24 + 4.2), Qt.point(22.5, 24), Qt.point(24, 24 - 16.4)] }
        }
        ShapePath {
            strokeColor: Theme.watchSteelDark; strokeWidth: 0.5; fillColor: wd.secondInk
            PathAngleArc { centerX: 24; centerY: 24; radiusX: 1.9; radiusY: 1.9; startAngle: 0; sweepAngle: 360 }
        }
    }

    // shadows first (they fall on the dial, down-right; the higher the hand, the further its shadow)
    BladeShade { len: 60; hw: 6.6; tail: 9; rotation: wd.hourAng; x: wd.rad - 104 + 1.0 * wd.u; y: wd.rad - 104 + 1.7 * wd.u }
    BladeShade { len: 92; hw: 5.2; tail: 10; rotation: wd.minAng; x: wd.rad - 104 + 1.6 * wd.u; y: wd.rad - 104 + 2.6 * wd.u }

    Blade { id: hourHand; len: 60; hw: 6.6; tail: 9; slot0: 15; slot1: 43; slotHw: 1.3; rotation: wd.hourAng }
    Blade { id: minHand; len: 92; hw: 5.2; tail: 10; slot0: 20; slot1: 70; slotHw: 1.1; rotation: wd.minAng }
    // the cannon pinion's polished cap over the two hands
    Arm {
        ShapePath {
            strokeColor: Theme.watchSteelDark; strokeWidth: 0.6
            fillGradient: RadialGradient {
                centerX: 102.4; centerY: 102.2; focalX: 102.4; focalY: 102.2; centerRadius: 7.2
                GradientStop { position: 0.0; color: Theme.watchFacetLit }
                GradientStop { position: 0.45; color: Theme.watchFacetDark }
                GradientStop { position: 1.0; color: Theme.watchSteelMid } }
            PathAngleArc { centerX: 104; centerY: 104; radiusX: 5.4; radiusY: 5.4; startAngle: 0; sweepAngle: 360 }
        }
    }
    // the seconds hand: a gold needle with its counterweight, on its own hub, and its shadow (it rides above the other
    // two, so its shadow falls on them as well). Plain vector items that only rotate. (Measured 12-11: giving them their
    // own clip node or their own layer saves nothing - the cost of a step is the column's window drawing one more frame.)
    Item {
        id: secLayer
        visible: wd.showSeconds
        x: -wd.pad; y: -wd.pad; width: wd.d + 2 * wd.pad; height: wd.d + 2 * wd.pad
        Item {
            x: wd.pad; y: wd.pad
            Arm {
                rotation: wd.secAng; x: wd.rad - 104 + 2.2 * wd.u; y: wd.rad - 104 + 3.6 * wd.u
                ShapePath {
                    strokeColor: "transparent"; fillColor: Theme.soften(Theme.watchShadow, Theme.watchShadow.a * 0.8)
                    PathPolyline { path: [Qt.point(103.55, 104 - 99), Qt.point(104.45, 104 - 99), Qt.point(104.8, 104 + 22), Qt.point(103.2, 104 + 22), Qt.point(103.55, 104 - 99)] }
                }
                ShapePath {
                    strokeColor: "transparent"; fillColor: Theme.soften(Theme.watchShadow, Theme.watchShadow.a * 0.8)
                    PathAngleArc { centerX: 104; centerY: 104 + 27; radiusX: 3.6; radiusY: 3.6; startAngle: 0; sweepAngle: 360 }
                }
            }
            Arm {
                id: secHand
                rotation: wd.secAng
                ShapePath {
                    strokeColor: "transparent"; fillColor: wd.secondInk
                    PathPolyline { path: [Qt.point(103.6, 104 - 99), Qt.point(104.4, 104 - 99), Qt.point(104.75, 104 + 23), Qt.point(103.25, 104 + 23), Qt.point(103.6, 104 - 99)] }
                }
                ShapePath {
                    strokeColor: wd.secondDarkInk; strokeWidth: 0.5; fillColor: wd.secondInk
                    PathAngleArc { centerX: 104; centerY: 104 + 27; radiusX: 3.5; radiusY: 3.5; startAngle: 0; sweepAngle: 360 }
                }
                ShapePath {
                    strokeColor: wd.secondDarkInk; strokeWidth: 0.5; fillColor: wd.secondInk
                    PathAngleArc { centerX: 104; centerY: 104; radiusX: 3.1; radiusY: 3.1; startAngle: 0; sweepAngle: 360 }
                }
            }
        }
    }
    Arm {
        ShapePath {
            strokeColor: "transparent"; fillColor: wd.showSeconds ? Theme.watchSteelDark : Theme.watchSteelMid
            PathAngleArc { centerX: 104; centerY: 104; radiusX: 1.15; radiusY: 1.15; startAngle: 0; sweepAngle: 360 }
        }
    }

    // ══ the crystal: the kit's cover cut round, inside the bezel; one warm prism glint on its rim near the light ══════
    Item {
        id: glass
        readonly property real r: 110 * wd.u
        x: wd.rad - r; y: wd.rad - r; width: 2 * r; height: 2 * r
        CrystalCover { mx: Theme.mx; anchors.fill: parent; radius: glass.r; sweepX: 0.30; sweepDepth: 0.16 }
        Shape {
            visible: Theme.crystalCover && !Theme.reducedTransparency
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath { strokeColor: Theme.coverPrismCopper; strokeWidth: 1; fillColor: "transparent"; capStyle: ShapePath.FlatCap
                PathAngleArc { centerX: glass.r; centerY: glass.r; radiusX: glass.r - 0.5; radiusY: glass.r - 0.5; startAngle: 238; sweepAngle: 7 } }
            ShapePath { strokeColor: Theme.coverPrismAmber; strokeWidth: 1; fillColor: "transparent"; capStyle: ShapePath.FlatCap
                PathAngleArc { centerX: glass.r; centerY: glass.r; radiusX: glass.r - 0.5; radiusY: glass.r - 0.5; startAngle: 245; sweepAngle: 7 } }
            ShapePath { strokeColor: Theme.coverPrismStraw; strokeWidth: 1; fillColor: "transparent"; capStyle: ShapePath.FlatCap
                PathAngleArc { centerX: glass.r; centerY: glass.r; radiusX: glass.r - 0.5; radiusY: glass.r - 0.5; startAngle: 252; sweepAngle: 6 } }
        }
        // no crystal over anything (crystalCover off): the dial still gets a plain rim
        LitRim { mx: Theme.mx; visible: !Theme.crystalCover; anchors.fill: parent; radius: glass.r }
    }
}
