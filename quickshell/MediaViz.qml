// Nyxus Suxyn — the music visualiser.
//
// TRK-4221. The owner, twice: "you still never did that music visualizer
// on the app either that i asked for last night".
//
// WHAT THIS IS DRIVEN BY, and why that matters.
//
// `Beat.spectrum` is 64 log-spaced bars, 0..1, low frequency first, from
// a real FFT that `nyxus-beat-engine` already computes for its onset
// detector and folds onto a frame that was crossing the pipe anyway. No
// second process, no second FFT, no timer pretending to be audio. That
// is the whole reason this app is worth having over a stock player: it
// is looking at the actual signal.
//
// THE RULING THIS FILE OBEYS. Beat.qml, from the owner on 2026-08-19:
// "Idle is genuinely still ... nothing in this file or in the engine can
// synthesise a bar." So when `Beat.spectrum` is empty -- and it is EMPTY
// on silence, not 64 zeros -- this goes to a flat resting line and stays
// there. It does not idle-animate, it does not breathe, it does not fake
// a waveform out of a sine. A visualiser that moves when nothing is
// playing is lying about the only thing it exists to report.
//
// Length is read, never assumed: the engine sends 64, the cava fallback
// sends 12, and both have to draw.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

Item {
    id: viz

    // "bars"  — grounded mirrored spectrum, for the shelf and the now-bar
    // "ring"  — radial spokes, for wrapping the now-playing cover
    property string mode: "bars"
    property int barCount: 56
    property real gap: 0.34            // share of each slot given to air
    property bool showPeaks: true
    property real floorLevel: 0.012    // resting height, so silence is a line
    // Follows the active look. `magmaEmber` is marked "never remapped" in
    // Theme.qml, so it cannot be the default here; `plum` is the look-aware
    // accent and is the very same #ff7847 under MAGMA, so this changes nothing
    // for a magma user and stops the bars being ember on the ICE look.
    property color tint: Theme.swaPlumFill
    property real intensity: 1.0

    // Ring-only.
    property real innerRadius: Math.min(width, height) * 0.34
    property real spokeLength: Math.min(width, height) * 0.13

    // Reduce motion: the resting line, exactly as silence draws it (the bar's own spectrum does the same).
    readonly property bool live: !Theme.stillMotion && !!Beat.spectrum && Beat.spectrum.length > 0

    // ── smoothing ────────────────────────────────────────────────────
    // The engine's own noise_reduction already tames the raw FFT, but it
    // updates at 46.88 Hz and the panel paints at 60+. Stepping straight
    // to the newest value gives a visible stutter, so each bar chases its
    // target with a fast attack and a slow release -- the same asymmetry
    // a hardware level meter has, and for the same reason: a transient
    // must arrive instantly or the kick looks late, while a decay that
    // snaps looks like dropped frames.
    property var _lvl: []
    property var _peak: []
    readonly property real _attack: 0.55
    readonly property real _release: 0.13
    // craft v2: a cap is a held reading, not a second bar. It stays where the loudest frame put it for a third of a
    // second, then falls the way a thing falls: slowly at first, faster the longer it has been falling.
    property var _hold: []             // ticks each cap still waits
    property var _drop: []             // each cap's falling speed, per tick
    readonly property int  _holdTicks: 20
    readonly property real _gravity: 0.0009
    readonly property real _dropMax: 0.030

    function _at(i) {
        var a = viz._lvl;
        return (i < a.length) ? a[i] : 0;
    }
    function _peakAt(i) {
        var a = viz._peak;
        return (i < a.length) ? a[i] : 0;
    }

    // A heat ramp, low frequency at the bottom of the fire. This is the
    // MAGMA look doing real work: position in the ramp IS frequency, so
    // the colour is information and not decoration.
    // The heat ramp: quiet bars sit deep in the tint, loud ones burn out
    // toward white. It is BUILT FROM `tint` rather than hardcoded, because a
    // fixed ember ramp left the visualiser the one part of the app that
    // ignored the look -- orange bars under an ice/plum shell. Under MAGMA
    // the tint IS the ember, so that look is unchanged.
    function ramp(t) {
        var u = Math.max(0, Math.min(1, t));
        var c = viz.tint;
        if (u < 0.5) {
            // Darken toward the low end so the floor of the graph still
            // reads as the tint instead of washing out to grey.
            var k = 0.45 + 0.55 * (u * 2);
            return Qt.rgba(c.r * k, c.g * k, c.b * k, 1);
        }
        var lift = (u - 0.5) * 2 * 0.88;
        return Qt.rgba(c.r + (1 - c.r) * lift,
                       c.g + (1 - c.g) * lift,
                       c.b + (1 - c.b) * lift, 1);
    }

    Timer {
        // 60 Hz. Cheap: this touches two plain JS arrays and assigns one
        // property; the Repeater bindings do the rest.
        // PERF 2026-11-19: was `running: viz.visible`, which is true inside
        // the Media window even while that window is CLOSED (an Item's
        // `visible` does not know its window is unmapped), and stayed true in
        // silence, so this ran at 60 Hz forever and every bar delegate re-ran
        // its bindings each tick. Now: only while the window is on screen,
        // and in silence only until every bar and cap has settled to rest.
        running: viz._onScreen && (viz.live || !viz._settled)
        interval: 16
        repeat: true
        onTriggered: {
            var src = viz.live ? Beat.spectrum : [];
            var n = viz.barCount;
            var cur = viz._lvl.slice();
            var pk = viz._peak.slice(), hold = viz._hold, drop = viz._drop;   // hold / drop: nothing binds to them
            while (cur.length < n) cur.push(0);
            while (pk.length < n) pk.push(0);
            while (hold.length < n) { hold.push(0); drop.push(0); }

            var have = src.length;
            for (var i = 0; i < n; i++) {
                var target = 0;
                if (have > 0) {
                    // Resample whatever width the engine sent onto our bar
                    // count, averaging rather than picking, so a 12-bar
                    // cava fallback does not draw as 12 steps with gaps.
                    var lo = Math.floor(i * have / n);
                    var hi = Math.max(lo + 1, Math.floor((i + 1) * have / n));
                    var acc = 0;
                    for (var j = lo; j < hi && j < have; j++)
                        acc += Number(src[j]) || 0;
                    target = acc / Math.max(1, hi - lo);
                    // A little extra reach at the top end: air sits far
                    // below bass in any real mix and would otherwise draw
                    // as a permanently flat right-hand third.
                    target *= 1.0 + 0.55 * (i / n);
                    target = Math.max(0, Math.min(1, target * viz.intensity));
                }
                var k = target > cur[i] ? viz._attack : viz._release;
                cur[i] = cur[i] + (target - cur[i]) * k;
                if (cur[i] >= pk[i]) { pk[i] = cur[i]; hold[i] = viz._holdTicks; drop[i] = 0; }
                else if (hold[i] > 0) hold[i]--;
                else {
                    drop[i] = Math.min(viz._dropMax, drop[i] + viz._gravity);
                    pk[i] = Math.max(cur[i], pk[i] - drop[i]);
                }
            }
            viz._lvl = cur;
            viz._peak = pk;
            if (!viz.live) {
                // At rest once every bar is below a pixel of the resting
                // stub and every peak cap has fallen (caps only draw while
                // live anyway). Nothing on screen differs from here on.
                var mx = 0;
                for (var q = 0; q < n; q++) mx = Math.max(mx, cur[q], pk[q]);
                if (mx < 0.004)
                    viz._settled = true;
            }
        }
    }
    property bool away: false             // the window is minimised or on another desktop: Qt does not know
    readonly property bool _onScreen: viz.visible && !viz.away && viz.Window.window !== null
                                      && viz.Window.window.visible
    property bool _settled: false
    onLiveChanged: if (live) _settled = false
    on_OnScreenChanged: {
        // Reopened: start from rest, as a fresh window would.
        if (!_onScreen) { _lvl = []; _peak = []; _hold = []; _drop = []; _settled = false; }
    }

    // ── BARS ─────────────────────────────────────────────────────────
    Item {
        anchors.fill: parent
        visible: viz.mode === "bars"

        Repeater {
            model: viz.mode === "bars" ? viz.barCount : 0
            delegate: Item {
                required property int index
                readonly property real slot: viz.width / viz.barCount
                readonly property real lvl: viz._at(index)
                x: index * slot
                width: slot
                height: viz.height

                // the light the bar throws on the glass round it: wider than the bar, and only while it sounds
                Rectangle {
                    visible: viz.live && parent.lvl > 0.02
                    anchors.horizontalCenter: bar.horizontalCenter
                    anchors.bottom: parent.bottom
                    width: bar.width * 2.4; radius: width / 2
                    height: bar.height + bar.width * 0.7
                    color: bar.color
                    opacity: 0.05 + 0.13 * parent.lvl
                }
                Rectangle {
                    id: bar
                    width: Math.max(2, parent.slot * (1 - viz.gap))
                    x: (parent.width - width) / 2
                    radius: width / 2
                    // Never zero: a bar that vanishes leaves a gap-toothed
                    // baseline. At rest every bar is the same short stub,
                    // which reads as "armed and quiet".
                    height: Math.max(viz.height * viz.floorLevel,
                                     parent.lvl * viz.height * 0.88)
                    anchors.bottom: parent.bottom
                    color: viz.ramp(parent.index / viz.barCount)
                    // lit at the tip, sinking into the black at the root
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.lighter(bar.color, 1.18) }
                        GradientStop { position: 1; color: Theme.soften(bar.color, 0.45) }
                    }
                    opacity: viz.live ? 0.92 : 0.40
                    Behavior on opacity { NumberAnimation { duration: Theme.durRise } }
                }

                // Peak-hold cap. Floats where the loudest recent frame
                // reached and sinks slowly, so a transient leaves a mark
                // you can actually read instead of a flicker.
                Rectangle {
                    visible: viz.showPeaks && viz.live
                             && parent.lvl > 0.02
                    width: bar.width
                    x: bar.x
                    height: 2
                    radius: 1
                    antialiasing: true        // it lands between pixels on the way down: no stepping
                    color: Qt.lighter(bar.color, 1.5)
                    opacity: 0.45 + 0.5 * Math.min(1, viz._peakAt(parent.index) * 1.6)
                    y: viz.height - Math.max(viz.height * viz.floorLevel,
                                             viz._peakAt(parent.index) * viz.height * 0.88) - height
                }
            }
        }

        // The edge of the black glass the bars stand on: one hairline of light, out to nothing at both ends.
        Rectangle {
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.bottom
            height: 1
            opacity: viz.live ? 0.5 : 0.2
            Behavior on opacity { NumberAnimation { duration: Theme.durRise } }
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.soften(viz.tint, 0) }
                GradientStop { position: 0.5; color: viz.tint }
                GradientStop { position: 1; color: Theme.soften(viz.tint, 0) }
            }
        }
        // Reflection. A second, inverted, faded copy under the baseline —
        // the bars read as standing ON something rather than floating.
        Item {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.bottom
            height: parent.height * 0.34
            clip: true
            opacity: 0.26
            Repeater {
                model: viz.mode === "bars" ? viz.barCount : 0
                delegate: Rectangle {
                    required property int index
                    readonly property real slot: viz.width / viz.barCount
                    width: Math.max(2, slot * (1 - viz.gap))
                    x: index * slot + (slot - width) / 2
                    y: 0
                    radius: width / 2
                    height: Math.max(viz.height * viz.floorLevel,
                                     viz._at(index) * viz.height * 0.88) * 0.5
                    color: viz.ramp(index / viz.barCount)
                }
            }
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: fadeMask
            }
        }
        Item {
            id: fadeMask
            width: viz.width
            height: viz.height * 0.34
            visible: false
            layer.enabled: true
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "black" }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }
        }
    }

    // ── RING ─────────────────────────────────────────────────────────
    // Spokes around the now-playing cover. Same data, same smoothing;
    // the cover becomes the hub of its own spectrum.
    Item {
        anchors.fill: parent
        visible: viz.mode === "ring"

        Repeater {
            model: viz.mode === "ring" ? viz.barCount : 0
            delegate: Item {
                required property int index
                anchors.centerIn: parent
                width: 1
                height: 1
                // Mirrored: the spectrum runs up one side and back down
                // the other, so bass meets bass at the bottom and the
                // figure is symmetric however the music moves.
                readonly property int half: Math.floor(viz.barCount / 2)
                readonly property int fold: index < half ? index : (viz.barCount - 1 - index)
                readonly property int src: fold * 2 < viz.barCount ? fold * 2 : viz.barCount - 1
                readonly property real lvl: viz._at(src)
                readonly property real pk: viz._peakAt(src)

                // the spoke's own light, and its held reading: the same pair the bars have
                Rectangle {
                    visible: viz.live && parent.lvl > 0.02
                    width: spoke.width * 2.4; radius: width / 2
                    height: spoke.height + spoke.width
                    x: -width / 2
                    y: -viz.innerRadius - spoke.height - spoke.width / 2
                    color: spoke.color
                    opacity: 0.05 + 0.13 * parent.lvl
                }
                Rectangle {
                    visible: viz.showPeaks && viz.live && parent.lvl > 0.02
                    width: spoke.width; height: 2; radius: 1
                    antialiasing: true
                    x: -width / 2
                    y: -viz.innerRadius - Math.max(3, parent.pk * viz.spokeLength * 3.2) - 4
                    color: Qt.lighter(spoke.color, 1.5)
                    opacity: 0.4 + 0.5 * Math.min(1, parent.pk * 1.6)
                }
                Rectangle {
                    id: spoke
                    width: Math.max(2, (2 * Math.PI * viz.innerRadius / viz.barCount) * 0.52)
                    radius: width / 2
                    height: Math.max(3, parent.lvl * viz.spokeLength * 3.2)
                    color: viz.ramp(parent.fold / (viz.barCount / 2))
                    opacity: viz.live ? 0.95 : 0.35
                    Behavior on opacity { NumberAnimation { duration: Theme.durRise } }
                    x: -width / 2
                    y: -viz.innerRadius - height
                }
                transform: Rotation {
                    origin.x: 0
                    origin.y: 0
                    angle: index * 360 / viz.barCount
                }
            }
        }
    }
}
