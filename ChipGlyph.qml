// Nyxus Suxyn — the desktop widgets' line glyphs.
//
// One small family for the classic widgets: the weather signs and the handful of
// marks the cards need (alert, day, pin, tick, plus, close, chevrons). Same
// language as MediaGlyph.qml (the transport the classic widgets already wear):
// outline geometry, round caps, round joins, one colour, drawn by the curve
// renderer. It replaces the Nerd Font weather character that used to ride inside
// the temperature string, and the `‹ ›` text arrows on the calendar.
//
// DRAWN ON THE PIXEL GRID. Every glyph is designed on a 16 x 16 grid with a
// stroke one unit wide, and every straight run sits on a half unit (x.5 / y.5).
// The glyph is drawn at a whole multiple of that grid only (`step` 1 = 16 px,
// 2 = 32 px), so a straight stroke always covers whole pixels: no grey fringe on
// horizontals and verticals, at either size. Nothing is scaled after it is drawn.
//
//   weather   clear-day  clear-night  partly-day  partly-night  clouds  fog
//             drizzle  rain  heavyrain  sleet  snow  storm  wind
//   marks     alert  due  pin  check  plus  close
//             chevronDown  chevronUp  chevronLeft  chevronRight
//
// `weather(kind, day)` maps a forecast kind to a glyph name.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes

Item {
    id: glyph

    property string name: "clouds"
    // 1 = 16 px, 2 = 32 px. Whole steps only: that is what keeps it sharp.
    property int step: 1
    property color color: "white"

    readonly property int size: 16 * Math.max(1, glyph.step)
    implicitWidth: glyph.size
    implicitHeight: glyph.size
    width: glyph.size
    height: glyph.size

    function weather(kind, day) {
        if (kind === "clear") return day ? "clear-day" : "clear-night";
        if (kind === "partly") return day ? "partly-day" : "partly-night";
        return kind;
    }

    // ── geometry, in grid units ─────────────────────────────────────────
    // A path is a list of commands: ["M",x,y] ["L",x,y] ["H",x] ["V",y]
    // ["A",r,largeArc,sweep,x,y] ["Z"]. `emit` writes it out in device pixels.
    function emit(cmds) {
        var k = Math.max(1, glyph.step), s = "";
        for (var i = 0; i < cmds.length; i++) {
            var c = cmds[i];
            switch (c[0]) {
            case "M": case "L": s += c[0] + " " + (c[1] * k) + " " + (c[2] * k) + " "; break;
            case "H": case "V": s += c[0] + " " + (c[1] * k) + " "; break;
            case "A": s += "A " + (c[1] * k) + " " + (c[1] * k) + " 0 " + c[2] + " " + c[3] + " "
                           + (c[4] * k) + " " + (c[5] * k) + " "; break;
            case "Z": s += "Z "; break;
            }
        }
        return s;
    }
    // A cloud whose flat base sits on y = `base` (a half unit) and whose left,
    // right and top extremes land on half units too: 11 wide, 8 tall.
    function cloud(left, base) {
        return [["M", left + 9, base - 5], ["H", left + 8.37],
                ["A", 4, 1, 0, left + 4.5, base], ["H", left + 9],
                ["A", 2.5, 0, 0, left + 9, base - 5], ["Z"]];
    }
    function dot(x, y) { return [["M", x - 0.01, y], ["L", x + 0.01, y]]; }
    function flake(x, y) {
        return [["M", x - 1, y], ["L", x + 1, y], ["M", x, y - 1], ["L", x, y + 1]];
    }
    function join() {
        var out = [];
        for (var i = 0; i < arguments.length; i++) out = out.concat(arguments[i]);
        return out;
    }

    function shape(n) {
        switch (n) {
        case "clear-day":
            return glyph.join(
                [["M", 4.5, 7.5], ["A", 3, 1, 0, 10.5, 7.5], ["A", 3, 1, 0, 4.5, 7.5], ["Z"]],
                [["M", 7.5, 0.5], ["V", 1.5], ["M", 7.5, 13.5], ["V", 14.5],
                 ["M", 0.5, 7.5], ["H", 1.5], ["M", 13.5, 7.5], ["H", 14.5],
                 ["M", 2.5, 2.5], ["L", 3.2, 3.2], ["M", 11.8, 11.8], ["L", 12.5, 12.5],
                 ["M", 2.5, 12.5], ["L", 3.2, 11.8], ["M", 11.8, 3.2], ["L", 12.5, 2.5]]);
        case "clear-night":
            return [["M", 12.9, 8.4], ["A", 5.4, 1, 1, 7.0, 2.5], ["A", 4.2, 0, 0, 12.9, 8.4], ["Z"]];
        case "partly-day":
            // a small sun behind the cloud's shoulder
            return glyph.join(
                [["M", 4.03, 7.52], ["A", 2.5, 1, 1, 8.0, 5.53],
                 ["M", 5.5, 0.5], ["V", 1.5], ["M", 0.5, 5.5], ["H", 1.5],
                 ["M", 2.0, 2.0], ["L", 2.6, 2.6], ["M", 9.0, 2.0], ["L", 8.4, 2.6]],
                glyph.cloud(3, 13.5));
        case "partly-night":
            return glyph.join(
                [["M", 7.4, 4.2], ["A", 2.9, 1, 1, 4.3, 1.0], ["A", 2.35, 0, 0, 7.4, 4.2], ["Z"]],
                glyph.cloud(3, 13.5));
        case "clouds":
            return glyph.cloud(2, 11.5);
        case "fog":
            return glyph.join(glyph.cloud(2, 9.5),
                [["M", 2.5, 12.5], ["H", 12.5], ["M", 4.5, 14.5], ["H", 10.5]]);
        case "drizzle":
            return glyph.join(glyph.cloud(2, 9.5),
                [["M", 5.0, 12.0], ["L", 4.5, 13.0], ["M", 8.0, 13.0], ["L", 7.5, 14.0],
                 ["M", 11.0, 12.0], ["L", 10.5, 13.0]]);
        case "rain":
            return glyph.join(glyph.cloud(2, 9.5),
                [["M", 5.3, 11.8], ["L", 4.2, 14.4], ["M", 8.3, 11.8], ["L", 7.2, 14.4],
                 ["M", 11.3, 11.8], ["L", 10.2, 14.4]]);
        case "heavyrain":
            return glyph.join(glyph.cloud(2, 9.5),
                [["M", 4.3, 11.8], ["L", 3.2, 14.6], ["M", 6.9, 11.8], ["L", 5.8, 14.6],
                 ["M", 9.5, 11.8], ["L", 8.4, 14.6], ["M", 12.1, 11.8], ["L", 11.0, 14.6]]);
        case "sleet":
            return glyph.join(glyph.cloud(2, 9.5),
                [["M", 5.0, 11.8], ["L", 3.9, 14.4]], glyph.flake(7.5, 13.5),
                [["M", 11.6, 11.8], ["L", 10.5, 14.4]]);
        case "snow":
            return glyph.join(glyph.cloud(2, 9.5),
                glyph.flake(4.5, 12.5), glyph.flake(10.5, 12.5), glyph.flake(7.5, 14.5));
        case "storm":
            return glyph.join(glyph.cloud(2, 9.5),
                [["M", 8.5, 10.6], ["L", 6.2, 12.9], ["H", 8.8], ["L", 6.6, 15.2]]);
        case "wind":
            return [["M", 1.5, 4.5], ["H", 7.5], ["A", 1.5, 1, 0, 6.0, 3.0],
                    ["M", 1.5, 7.5], ["H", 12.0], ["A", 2, 1, 0, 10.0, 5.5],
                    ["M", 1.5, 10.5], ["H", 9.0], ["A", 1.5, 1, 1, 7.5, 12.0]];
        case "alert":
            return glyph.join([["M", 7.5, 2.0], ["L", 13.5, 12.5], ["H", 1.5], ["Z"],
                               ["M", 7.5, 5.5], ["V", 8.5]], glyph.dot(7.5, 10.5));
        case "due":
            return [["M", 2.5, 3.5], ["H", 12.5], ["V", 12.5], ["H", 2.5], ["Z"],
                    ["M", 2.5, 6.5], ["H", 12.5],
                    ["M", 5.5, 1.5], ["V", 4.5], ["M", 9.5, 1.5], ["V", 4.5]];
        case "pin":
            return [["M", 5.5, 2.5], ["H", 9.5], ["L", 9.0, 6.0], ["L", 11.5, 8.5], ["H", 3.5],
                    ["L", 6.0, 6.0], ["Z"], ["M", 7.5, 8.5], ["V", 13.0]];
        case "check":
            return [["M", 3.5, 8.0], ["L", 6.5, 11.0], ["L", 12.0, 4.5]];
        case "plus":
            return [["M", 7.5, 3.5], ["V", 11.5], ["M", 3.5, 7.5], ["H", 11.5]];
        case "close":
            return [["M", 4.5, 4.5], ["L", 10.5, 10.5], ["M", 10.5, 4.5], ["L", 4.5, 10.5]];
        case "chevronDown":
            return [["M", 4.5, 6.0], ["L", 7.5, 9.0], ["L", 10.5, 6.0]];
        case "chevronUp":
            return [["M", 4.5, 9.0], ["L", 7.5, 6.0], ["L", 10.5, 9.0]];
        case "chevronLeft":
            return [["M", 9.0, 4.5], ["L", 6.0, 7.5], ["L", 9.0, 10.5]];
        case "chevronRight":
            return [["M", 6.0, 4.5], ["L", 9.0, 7.5], ["L", 6.0, 10.5]];
        }
        return [];
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        antialiasing: true

        ShapePath {
            strokeColor: glyph.color
            fillColor: "transparent"
            strokeWidth: Math.max(1, glyph.step)
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: glyph.emit(glyph.shape(glyph.name)) }
        }
    }
}
