// StarTrack — the password field's "constellation" echo. 2026-11-19.
//
// Owner: the random-letter echo (GlyphTrack) "was designed like that but I
// want to change it to something else ... something cool and different, so
// surprise me." Then, on the first cut: "keep it those stars ... make the
// stars look even better, more real, like the stars I made for the
// background on these machines."
//
// So each star follows the HEADLINER rules (shaders/headliner.frag, the
// owner's 2026-08-17 commission): a HARD point — no bloom, no halo, no
// diffraction spikes — near-white, small area, brightness varying per star,
// and a slow per-star twinkle with its own rate and phase (never a global
// pulse). The only things added for a password field: the points are a few
// pixels across so they read at arm's length, and a hairline "star chart"
// line joins each new star to the last, so a password draws a constellation.
//
// Wrong password: the constellation turns magma and shudders. Backspace puts
// the last star out.
//
// Same contract as GlyphTrack (count / glyphColor / glyphSize / alarmed). It
// only DRAWS — it learns nothing but the LENGTH, and every star's height,
// size, tint and twinkle are random per keystroke, never derived from the
// character typed.
pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: track

    property int count: 0
    property color glyphColor: Theme.text   // kept for the GlyphTrack contract
    property real glyphSize: 20
    property bool alarmed: false

    implicitHeight: glyphSize * 1.4

    readonly property color magma: Theme.paintLayers["magma"][5]
    readonly property color ice: Theme.paintLayers["glacier"][0]
    // Star temperatures: blue-white, white, white, warm white. Near-white
    // throughout (headliner property 4), the tint is a whisper.
    readonly property var _tints: ["#d6e8ff", "#ffffff", "#f4f8ff", "#fff1dc"]

    readonly property real unit: glyphSize / 22
    readonly property real pitch: count > 0
        ? Math.min(glyphSize * 1.55, width / count) : glyphSize

    // One record per star: { y: -1..1, r: radius px, b: brightness, tint, rate }
    property var _stars: []

    onCountChanged: {
        var st = track._stars.slice();
        while (st.length < track.count) {
            var prev = st.length ? st[st.length - 1].y : 0;
            var y;
            do { y = Math.random() * 2 - 1; } while (Math.abs(y - prev) < 0.35);
            var big = Math.random();
            st.push({
                y: y,
                // mostly small points, the odd brighter, larger one
                r: (big > 0.82 ? 3.3 : 2.2 + Math.random() * 0.7) * track.unit,
                b: 0.86 + 0.14 * Math.random(),
                tint: track._tints[Math.floor(Math.random() * track._tints.length)],
                rate: 1600 + Math.floor(Math.random() * 2300)
            });
        }
        st.length = Math.max(0, track.count);
        track._stars = st;
    }

    function px(i) { return i * pitch + pitch / 2; }
    function py(i) {
        var s = _stars[i];
        var amp = Math.max(0, height / 2 - glyphSize * 0.28);
        return height / 2 + (s ? s.y : 0) * amp;
    }

    onAlarmedChanged: if (alarmed) shudder.restart()
    SequentialAnimation {
        id: shudder
        NumberAnimation { target: field; property: "x"; to: -6; duration: 45 }
        NumberAnimation { target: field; property: "x"; to: 5;  duration: 60 }
        NumberAnimation { target: field; property: "x"; to: -3; duration: 60 }
        NumberAnimation { target: field; property: "x"; to: 0;  duration: 70 }
    }

    Item {
        id: field
        width: track.width
        height: track.height

        // ── star-chart lines: hairline, faint, drawn in ─────────────────
        Repeater {
            model: Math.max(0, track.count - 1)
            delegate: Rectangle {
                required property int index
                readonly property real x1: track.px(index)
                readonly property real y1: track.py(index)
                readonly property real x2: track.px(index + 1)
                readonly property real y2: track.py(index + 1)
                readonly property real len: Math.sqrt((x2 - x1) * (x2 - x1)
                                                      + (y2 - y1) * (y2 - y1))
                property real grow: 0
                x: x1
                y: y1 - height / 2
                height: 1
                width: len * grow
                antialiasing: true
                color: track.alarmed ? track.magma : track.ice
                opacity: track.alarmed ? 0.55 : 0.28
                transformOrigin: Item.Left
                rotation: Math.atan2(y2 - y1, x2 - x1) * 180 / Math.PI
                NumberAnimation on grow {
                    from: 0; to: 1; duration: 220
                    easing.type: Easing.OutCubic
                }
                Behavior on color { ColorAnimation { duration: 160 } }
            }
        }

        // ── the stars: hard points, each with its own twinkle ───────────
        Repeater {
            model: track.count
            delegate: Rectangle {
                id: star
                required property int index
                readonly property var rec: track._stars[index] || ({ r: 2, b: 1, tint: "#ffffff", rate: 2400 })
                width: rec.r * 2
                height: width
                radius: width / 2
                antialiasing: true
                x: track.px(index) - width / 2
                y: track.py(index) - height / 2
                color: track.alarmed ? track.magma : rec.tint
                Behavior on color { ColorAnimation { duration: 160 } }
                Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                // brightness × twinkle. The twinkle only dips (never above the
                // star's own brightness) and each star has its own period.
                property real tw: 1
                opacity: rec.b * tw
                SequentialAnimation on tw {
                    loops: Animation.Infinite
                    running: star.visible && !track.alarmed
                    PauseAnimation { duration: (star.index * 397) % 900 }
                    NumberAnimation { to: 0.72; duration: star.rec.rate * 0.5; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1.0;  duration: star.rec.rate * 0.5; easing.type: Easing.InOutSine }
                }

                // arrival: a point does not bloom — it simply appears, the way
                // a star comes out at dusk: from nothing to full in a breath.
                scale: 1
                NumberAnimation on scale {
                    from: 0.1; to: 1; duration: 180
                    easing.type: Easing.OutBack
                }
            }
        }
    }
}
