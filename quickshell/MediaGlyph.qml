pragma ComponentBehavior: Bound
// Nyxus Suxyn — the media icon family. TRK-2605.
//
// The 2026-08-22 mockups set the rule: "One icon family. 16px grid, 1.4
// stroke, round caps, drawn as inline SVG and inheriting `currentColor`. No
// colour emoji anywhere in the chrome — a desaturated emoji is not an icon
// set." (design/mockups-0822/README.md, rule 4.)
//
// Both media surfaces broke it in different ways. `LockMedia.qml` drew its
// transport with the literal characters U+23EE / U+23F8 / U+25B6 / U+23ED and
// a U+266A for the art fallback: those are EMOJI-PRESENTATION codepoints, so
// on a machine with a colour emoji font in the fallback chain the lock screen
// rendered four colour pictograms where the design says monochrome icons —
// and on one without, they came out as tofu. `MediaCrest.qml` drew its
// transport from Nerd Font private-use codepoints, which is monochrome and
// consistent but is a SECOND family, sized on the font's own grid rather than
// the 16px one, and cannot take a 1.4 stroke.
//
// This is the one family, as geometry: a 16-unit box scaled to `size`, paths
// stroked at 1.4 with round caps and joins, everything painted in `color` so
// it inherits from the call site the way `currentColor` does.
//
// Solid shapes (the play triangle, the pause bars, the skip wedges) are
// FILLED rather than stroked — a stroked triangle at 16px reads as an outline
// arrow, not a play button, and every reference set in the mockup draws
// transport as solid.
import QtQuick
import QtQuick.Shapes

Item {
    id: glyph

    // prev · play · pause · next · chevronDown · more · note
    // + (app/media) shuffle · repeat · repeat-one · heart · heart-fill · star · star-fill
    //   vol · vol-low · mute · queue · lyrics · mini · expand
    property string name: "play"
    property real size: 16
    property color color: "white"
    property real stroke: 1.4

    implicitWidth: glyph.size
    implicitHeight: glyph.size
    width: implicitWidth
    height: implicitHeight

    readonly property real u: glyph.size / 16

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        antialiasing: true

        // ── stroked paths ────────────────────────────────────────────────
        ShapePath {
            strokeColor: glyph.color
            fillColor: "transparent"
            strokeWidth: glyph.stroke * glyph.u
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg {
                path: {
                    const u = glyph.u;
                    function p(s) {
                        // Scale a 16-grid path string by `u`.
                        return s.replace(/-?\d+(\.\d+)?/g, function (m) {
                            return (parseFloat(m) * u).toFixed(3);
                        });
                    }
                    switch (glyph.name) {
                    case "prev":
                        return p("M 4.2 3.6 L 4.2 12.4");
                    case "next":
                        return p("M 11.8 3.6 L 11.8 12.4");
                    case "chevronDown":
                        return p("M 4.2 6.4 L 8 10.2 L 11.8 6.4");
                    case "more":
                        return p("M 3.4 8 L 3.4 8 M 8 8 L 8 8 M 12.6 8 L 12.6 8");
                    case "note":
                        return p("M 6.2 12.2 L 6.2 3.6 L 12.4 2.4 L 12.4 10.6");
                    // ── app/media 2026-11-30: the full player's transport and
                    // library marks, same 16 grid, same 1.4 stroke. Additive
                    // cases only; the five above are unchanged.
                    case "shuffle":
                        return p("M 2.4 4.6 L 4.8 4.6 C 7.9 4.6 8.1 11.4 11.2 11.4 L 13.4 11.4 "
                               + "M 2.4 11.4 L 4.8 11.4 C 7.9 11.4 8.1 4.6 11.2 4.6 L 13.4 4.6 "
                               + "M 11.7 2.9 L 13.4 4.6 L 11.7 6.3 M 11.7 9.7 L 13.4 11.4 L 11.7 13.1");
                    case "repeat":
                        return p("M 2.8 7.4 L 2.8 6.2 C 2.8 5.2 3.5 4.5 4.5 4.5 L 12.6 4.5 M 10.9 2.8 L 12.6 4.5 L 10.9 6.2 "
                               + "M 13.2 8.6 L 13.2 9.8 C 13.2 10.8 12.5 11.5 11.5 11.5 L 3.4 11.5 M 5.1 9.8 L 3.4 11.5 L 5.1 13.2");
                    case "repeat-one":
                        return p("M 2.8 7.4 L 2.8 6.2 C 2.8 5.2 3.5 4.5 4.5 4.5 L 12.6 4.5 M 10.9 2.8 L 12.6 4.5 L 10.9 6.2 "
                               + "M 13.2 8.6 L 13.2 9.8 C 13.2 10.8 12.5 11.5 11.5 11.5 L 3.4 11.5 M 5.1 9.8 L 3.4 11.5 L 5.1 13.2 "
                               + "M 7.3 7.1 L 8.3 6.4 L 8.3 9.7");
                    case "heart":
                        return p("M 8 13.2 C 3.1 9.8 1.8 7.6 1.8 5.7 C 1.8 3.9 3.2 2.6 4.9 2.6 C 6.3 2.6 7.4 3.4 8 4.6 "
                               + "C 8.6 3.4 9.7 2.6 11.1 2.6 C 12.8 2.6 14.2 3.9 14.2 5.7 C 14.2 7.6 12.9 9.8 8 13.2 Z");
                    case "star":
                        return p("M 8 1.9 L 9.8 5.7 L 14 6.2 L 10.9 9.1 L 11.7 13.3 L 8 11.2 L 4.3 13.3 L 5.1 9.1 L 2 6.2 L 6.2 5.7 Z");
                    case "vol":
                        return p("M 2.4 6.1 L 4.9 6.1 L 8.2 3.3 L 8.2 12.7 L 4.9 9.9 L 2.4 9.9 Z "
                               + "M 10.4 5.9 C 11.4 7.1 11.4 8.9 10.4 10.1 M 12.2 4.1 C 14.3 6.4 14.3 9.6 12.2 11.9");
                    case "vol-low":
                        return p("M 2.4 6.1 L 4.9 6.1 L 8.2 3.3 L 8.2 12.7 L 4.9 9.9 L 2.4 9.9 Z "
                               + "M 10.4 5.9 C 11.4 7.1 11.4 8.9 10.4 10.1");
                    case "mute":
                        return p("M 2.4 6.1 L 4.9 6.1 L 8.2 3.3 L 8.2 12.7 L 4.9 9.9 L 2.4 9.9 Z "
                               + "M 10.6 6.2 L 13.8 9.8 M 13.8 6.2 L 10.6 9.8");
                    case "queue":
                        return p("M 2.4 4.2 L 13.6 4.2 M 2.4 8 L 13.6 8 M 2.4 11.8 L 8.6 11.8");
                    case "lyrics":
                        return p("M 3.2 3.2 L 12.8 3.2 C 13.5 3.2 14 3.7 14 4.4 L 14 9.6 C 14 10.3 13.5 10.8 12.8 10.8 "
                               + "L 7.2 10.8 L 4.4 13.2 L 4.4 10.8 L 3.2 10.8 C 2.5 10.8 2 10.3 2 9.6 L 2 4.4 C 2 3.7 2.5 3.2 3.2 3.2 Z "
                               + "M 4.8 5.9 L 11.2 5.9 M 4.8 8.1 L 9.4 8.1");
                    case "mini":
                        return p("M 2 3.4 L 14 3.4 L 14 12.6 L 2 12.6 Z");
                    case "expand":
                        return p("M 9.4 2.4 L 13.6 2.4 L 13.6 6.6 M 13.6 2.4 L 9.2 6.8 M 6.6 13.6 L 2.4 13.6 L 2.4 9.4 M 2.4 13.6 L 6.8 9.2");
                    }
                    return "";
                }
            }
        }

        // The three dots of `more` need real caps; a zero-length segment is
        // not guaranteed to paint one on every renderer, so they are drawn.
        ShapePath {
            strokeColor: "transparent"
            fillColor: glyph.name === "more" ? glyph.color : "transparent"
            PathSvg {
                path: {
                    if (glyph.name !== "more")
                        return "";
                    const u = glyph.u;
                    const r = 1.05 * u;
                    let d = "";
                    const xs = [3.4, 8, 12.6];
                    for (let i = 0; i < xs.length; i++) {
                        const cx = xs[i] * u;
                        const cy = 8 * u;
                        d += "M " + (cx - r) + " " + cy
                           + " a " + r + " " + r + " 0 1 0 " + (r * 2) + " 0"
                           + " a " + r + " " + r + " 0 1 0 " + (-r * 2) + " 0 ";
                    }
                    return d;
                }
            }
        }

        // ── filled shapes ────────────────────────────────────────────────
        ShapePath {
            strokeColor: "transparent"
            fillColor: glyph.color
            PathSvg {
                path: {
                    const u = glyph.u;
                    function p(s) {
                        return s.replace(/-?\d+(\.\d+)?/g, function (m) {
                            return (parseFloat(m) * u).toFixed(3);
                        });
                    }
                    switch (glyph.name) {
                    case "play":
                        return p("M 5.2 3.4 L 13 8 L 5.2 12.6 Z");
                    case "pause":
                        return p("M 5.4 3.6 L 7.2 3.6 L 7.2 12.4 L 5.4 12.4 Z "
                               + "M 8.8 3.6 L 10.6 3.6 L 10.6 12.4 L 8.8 12.4 Z");
                    case "prev":
                        return p("M 12.4 3.6 L 12.4 12.4 L 5.6 8 Z");
                    case "next":
                        return p("M 3.6 3.6 L 3.6 12.4 L 10.4 8 Z");
                    case "note":
                        // app/media 2026-11-30: built by hand, because p() also scaled the
                        // arc FLAGS ("0 1 0" -> "0 2.5 0" at size 40), which is not a valid
                        // path, so the note heads vanished at every size but 16.
                        return "M " + (6.2 * u) + " " + (9.4 * u) + " a " + (2.1 * u) + " " + (1.7 * u) + " 0 1 0 " + (0.02 * u) + " 0 Z "
                             + "M " + (12.4 * u) + " " + (8.0 * u) + " a " + (1.7 * u) + " " + (1.4 * u) + " 0 1 0 " + (0.02 * u) + " 0 Z";
                    case "heart-fill":
                        return p("M 8 13.2 C 3.1 9.8 1.8 7.6 1.8 5.7 C 1.8 3.9 3.2 2.6 4.9 2.6 C 6.3 2.6 7.4 3.4 8 4.6 "
                               + "C 8.6 3.4 9.7 2.6 11.1 2.6 C 12.8 2.6 14.2 3.9 14.2 5.7 C 14.2 7.6 12.9 9.8 8 13.2 Z");
                    case "star-fill":
                        return p("M 8 1.9 L 9.8 5.7 L 14 6.2 L 10.9 9.1 L 11.7 13.3 L 8 11.2 L 4.3 13.3 L 5.1 9.1 L 2 6.2 L 6.2 5.7 Z");
                    case "mini":
                        return p("M 8.4 7.6 L 12.4 7.6 L 12.4 11 L 8.4 11 Z");
                    case "queue":
                        return p("M 10.6 9.6 L 14.2 11.8 L 10.6 14 Z");
                    }
                    return "";
                }
            }
        }
    }
}
