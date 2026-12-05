// Nyxus Suxyn — the weather condition glyph for themed faces (widget
// themes, 2026-11-20), in the shell's line language: sun, crescent moon,
// cloud (with a sun or moon behind it), rain, snow. `sky` is FaceKit.wxSky()
// of the cache's `cond`. The outline is a fixed path; only the rain / snow
// particles move, by position off the face's ambient clock.
import QtQuick
import QtQuick.Shapes

Item {
    id: gl
    property real cx: 0
    property real cy: 0
    property real s: 26
    property string sky: "clear"
    property bool night: false
    property color color: FaceKit.text
    property real t: 0
    // true: the cloud outline only — no sun / moon behind it, no rain or
    // snow (a face that draws its own weather around a bare cloud).
    property bool bare: false
    readonly property real lw: Math.max(1.5, s / 18)

    function norm(v) { var T = Math.PI * 2; return ((v % T) + T) % T; }
    // The mockup's crescent(): outer disc less an offset inner disc.
    function crescent(x, y, r) {
        var ox = r * 0.55, oy = -r * 0.35, r2 = r * 0.85, d = Math.hypot(ox, oy);
        var a = (r * r - r2 * r2 + d * d) / (2 * d), h = Math.sqrt(Math.max(0, r * r - a * a));
        var ux = ox / d, uy = oy / d, mx = x + ux * a, my = y + uy * a;
        var p1 = [mx - uy * h, my + ux * h], p2 = [mx + uy * h, my - ux * h];
        var th = Math.atan2(-uy, -ux);
        var a1 = Math.atan2(p1[1] - y, p1[0] - x), a2 = Math.atan2(p2[1] - y, p2[0] - x);
        var b1 = Math.atan2(p1[1] - (y + oy), p1[0] - (x + ox)), b2 = Math.atan2(p2[1] - (y + oy), p2[0] - (x + ox));
        var ccw1 = !(gl.norm(th - a1) <= gl.norm(a2 - a1));
        var ccw2 = !(gl.norm(th - b2) <= gl.norm(b1 - b2));
        var deg = 180 / Math.PI;
        return {
            x: x, y: y, r: r, a1: a1 * deg, s1: (ccw1 ? -gl.norm(a1 - a2) : gl.norm(a2 - a1)) * deg,
            ix: x + ox, iy: y + oy, r2: r2, b2: b2 * deg, s2: (ccw2 ? -gl.norm(b2 - b1) : gl.norm(b1 - b2)) * deg
        };
    }
    readonly property bool clear: sky === "clear"
    readonly property var moonBig: crescent(cx, cy, s * 0.36)
    readonly property var moonSmall: crescent(cx + s * 0.18, cy - s * 0.16, s * 0.2)

    Shape {
        preferredRendererType: Shape.CurveRenderer
        // clear day: disc + 8 rays
        ShapePath {
            strokeColor: gl.clear && !gl.night ? gl.color : "transparent"
            strokeWidth: gl.lw; fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: gl.cx; centerY: gl.cy; radiusX: gl.s * 0.2; radiusY: gl.s * 0.2; startAngle: 0; sweepAngle: 360 }
        }
        ShapePath {
            strokeColor: gl.clear && !gl.night ? gl.color : "transparent"
            strokeWidth: gl.lw; fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathSvg {
                path: {
                    var p = "";
                    for (var i = 0; i < 8; i++) {
                        var a = i * Math.PI / 4;
                        p += "M " + (gl.cx + Math.cos(a) * gl.s * 0.32) + " " + (gl.cy + Math.sin(a) * gl.s * 0.32)
                           + " L " + (gl.cx + Math.cos(a) * gl.s * 0.44) + " " + (gl.cy + Math.sin(a) * gl.s * 0.44) + " ";
                    }
                    return p;
                }
            }
        }
        // clear night: crescent
        ShapePath {
            strokeColor: gl.clear && gl.night ? gl.color : "transparent"
            strokeWidth: gl.lw; fillColor: "transparent"; joinStyle: ShapePath.RoundJoin
            PathAngleArc { centerX: gl.moonBig.x; centerY: gl.moonBig.y; radiusX: gl.moonBig.r; radiusY: gl.moonBig.r; startAngle: gl.moonBig.a1; sweepAngle: gl.moonBig.s1 }
            PathAngleArc { moveToStart: false; centerX: gl.moonBig.ix; centerY: gl.moonBig.iy; radiusX: gl.moonBig.r2; radiusY: gl.moonBig.r2; startAngle: gl.moonBig.b2; sweepAngle: gl.moonBig.s2 }
        }
        // cloudy: a sun (day) or crescent (night) peeking behind
        ShapePath {
            strokeColor: gl.sky === "cloudy" && !gl.night && !gl.bare ? gl.color : "transparent"
            strokeWidth: gl.lw; fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: gl.cx + gl.s * 0.2; centerY: gl.cy - gl.s * 0.16; radiusX: gl.s * 0.15; radiusY: gl.s * 0.15; startAngle: 162; sweepAngle: 216 }
        }
        ShapePath {
            strokeColor: gl.sky === "cloudy" && gl.night && !gl.bare ? gl.color : "transparent"
            strokeWidth: gl.lw; fillColor: "transparent"; joinStyle: ShapePath.RoundJoin
            PathAngleArc { centerX: gl.moonSmall.x; centerY: gl.moonSmall.y; radiusX: gl.moonSmall.r; radiusY: gl.moonSmall.r; startAngle: gl.moonSmall.a1; sweepAngle: gl.moonSmall.s1 }
            PathAngleArc { moveToStart: false; centerX: gl.moonSmall.ix; centerY: gl.moonSmall.iy; radiusX: gl.moonSmall.r2; radiusY: gl.moonSmall.r2; startAngle: gl.moonSmall.b2; sweepAngle: gl.moonSmall.s2 }
        }
        // the cloud
        ShapePath {
            strokeColor: !gl.clear ? gl.color : "transparent"
            strokeWidth: gl.lw; fillColor: "transparent"
            capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
            startX: gl.cx - gl.s * 0.42; startY: gl.cy + gl.s * 0.18
            PathAngleArc { moveToStart: false; centerX: gl.cx - gl.s * 0.22; centerY: gl.cy + gl.s * 0.02; radiusX: gl.s * 0.2; radiusY: gl.s * 0.2; startAngle: 135; sweepAngle: 135 }
            PathAngleArc { moveToStart: false; centerX: gl.cx + gl.s * 0.04; centerY: gl.cy - gl.s * 0.08; radiusX: gl.s * 0.26; radiusY: gl.s * 0.26; startAngle: 198; sweepAngle: 153 }
            PathAngleArc { moveToStart: false; centerX: gl.cx + gl.s * 0.28; centerY: gl.cy + gl.s * 0.06; radiusX: gl.s * 0.16; radiusY: gl.s * 0.16; startAngle: 270; sweepAngle: 162 }
            PathLine { x: gl.cx - gl.s * 0.42; y: gl.cy + gl.s * 0.18 }
        }
    }
    // rain: three short strokes falling
    Repeater {
        model: gl.sky === "rain" && !gl.bare ? 3 : 0
        Rectangle {
            required property int index
            readonly property real o: ((gl.t * 1.4 + index * 0.33) % 1) * gl.s * 0.18
            width: gl.lw; height: Theme.px(gl.s * 0.11); radius: width / 2
            color: gl.color
            rotation: 26
            x: Theme.px(gl.cx - gl.s * 0.2 + index * gl.s * 0.2 - o * 0.3 - gl.s * 0.025 - width / 2)
            y: Theme.px(gl.cy + gl.s * 0.28 + o)
        }
    }
    // snow: three flakes drifting down
    Repeater {
        model: gl.sky === "snow" && !gl.bare ? 3 : 0
        Rectangle {
            required property int index
            readonly property real o: ((gl.t * 0.6 + index * 0.33) % 1) * gl.s * 0.16
            width: Theme.px(Math.max(2, gl.s * 0.07)); height: width; radius: width / 2
            color: gl.color
            x: Theme.px(gl.cx - gl.s * 0.2 + index * gl.s * 0.2 - width / 2)
            y: Theme.px(gl.cy + gl.s * 0.32 + o - height / 2)
        }
    }
}
