pragma ComponentBehavior: Bound
// MediaDisc: the record (T-0258). The grooves and the gleam are painted once for a size; what turns is the label, as on a real
// one: a round of even grooves looks the same however far it has turned. 33 1/3 rounds a minute, only while the music plays,
// this page is on screen and motion is wanted.
import QtQuick
import QtQuick.Effects
import "MediaLib.js" as ML

Item {
    id: disc
    property string art: ""
    property string title: ""
    property string artist: ""
    property bool turning: false
    readonly property bool goes: disc.turning && disc.visible && !Theme.stillMotion
    // it goes on from where it stood
    function _go() {
        if (!disc.goes) { spin.stop(); return; }
        spin.from = label.rotation % 360;
        spin.to = spin.from + 360;
        spin.restart();
    }
    onGoesChanged: disc._go()
    Component.onCompleted: disc._go()

    SoftShadow { x: Math.round(disc.width * 0.02); y: Math.round(disc.width * 0.042); width: disc.width; height: disc.height; radius: width / 2; blur: Math.min(56, disc.width * 0.09); color: Theme.soften(Theme.swaOnyx, 0.85) }
    Canvas {
        id: face
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        antialiasing: true
        onWidthChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()      // what is asked of it while it is hidden is not painted
        onAvailableChanged: requestPaint()
        onPaint: {
            var c = getContext("2d"), R = width / 2, k, round = 2 * Math.PI, w = Theme.swaW, d = Theme.swaOnyx;
            c.reset();
            if (R < 8) return;
            function light(a) { return Qt.rgba(w.r, w.g, w.b, a); }
            function dark(a) { return Qt.rgba(d.r, d.g, d.b, a); }
            c.translate(R, R);
            c.beginPath(); c.arc(0, 0, R - 1, 0, round); c.fillStyle = Qt.rgba(d.r + 0.022, d.g + 0.02, d.b + 0.022, 1); c.fill();
            // the gleam: two wedges of light, one across from the other
            var g = c.createConicalGradient(0, 0, -0.62);
            [[0, 0], [0.05, 0.28], [0.10, 0.05], [0.16, 0], [0.42, 0], [0.50, 0.19], [0.56, 0.03], [0.64, 0], [1, 0]].forEach(function (s) { g.addColorStop(s[0], light(s[1])); });
            c.beginPath(); c.arc(0, 0, R * 0.975, 0, round); c.arc(0, 0, R * 0.36, 0, round, true); c.fillStyle = g; c.fill();
            for (k = R * 0.37; k < R * 0.965; k += 2.1) {
                var gap = [0.52, 0.68, 0.83].some(function (at) { return Math.abs(k / R - at) < 0.006; });       // the quiet ring between two songs
                c.beginPath(); c.arc(0, 0, k, 0, round);
                c.lineWidth = gap ? 2.6 : 0.8;
                c.strokeStyle = dark(gap ? 0.95 : 0.42 + 0.22 * Math.sin(k * 1.7));
                c.stroke();
            }
            var e = c.createLinearGradient(-R, -R, R, R);
            e.addColorStop(0, light(0.55)); e.addColorStop(0.5, light(0.08)); e.addColorStop(1, light(0.22));
            c.beginPath(); c.arc(0, 0, R - 1.5, 0, round); c.lineWidth = 1.5; c.strokeStyle = e; c.stroke();
        }
    }
    MediaCover {
        id: label
        anchors.centerIn: parent
        width: Math.round(disc.width * 0.345); height: width
        round: true; lift: 0; hold: true
        art: disc.art; title: disc.title; artist: disc.artist
        RotationAnimator { id: spin; target: label; duration: 1800; loops: Animation.Infinite }
    }
    Rectangle { anchors.centerIn: parent; width: Math.max(6, Math.round(disc.width * 0.026)); height: width; radius: width / 2; antialiasing: true; color: Theme.swaOnyx; border.width: 1; border.color: Theme.soften(Theme.swaW, 0.5) }
}
