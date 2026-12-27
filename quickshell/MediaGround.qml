pragma ComponentBehavior: Bound
// MediaGround: the light the playing cover throws on the glass behind the Media app (T-0258). It reaches every edge of the
// window, is brightest where `at` says, and goes over from one song to the next.
//
// It is made once per song, small (a 24th of the window), and stretched: the blur never runs over the whole screen, and a
// window that rests costs nothing.
import QtQuick
import QtQuick.Effects
import "MediaLib.js" as ML

Item {
    id: gr
    property string art: ""
    property point at: Qt.point(0.3, 0.3)     // where the cover stands, as a share of the window
    property real power: 0.7
    readonly property bool on: gr.art !== "" && !Theme.highContrast
    property bool _second: false
    property string _a: ""
    property string _b: ""
    onArtChanged: gr._take()
    Component.onCompleted: gr._take()
    function _take() {
        if (gr.art === (gr._second ? gr._b : gr._a)) return;
        if (gr._second) gr._a = gr.art; else gr._b = gr.art;
        gr._second = !gr._second;
    }

    component Light: Item {
        id: li
        property string art: ""
        property bool up: false
        anchors.fill: parent
        opacity: li.up && pic.status === Image.Ready ? gr.power : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.durSettle; easing.type: Easing.InOutQuad } }
        Item {
            id: small
            width: Math.max(8, Math.round(gr.width / 24)); height: Math.max(8, Math.round(gr.height / 24))
            layer.enabled: true
            layer.smooth: true
            layer.live: li.visible
            transform: Scale { xScale: gr.width / small.width; yScale: gr.height / small.height }
            Image {
                id: pic
                width: 32; height: 32
                visible: false
                source: ML.coverUrl(li.art)
                sourceSize: Qt.size(32, 32)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
            MultiEffect {
                x: -small.width * 0.12; y: -small.height * 0.12
                width: small.width * 1.24; height: small.height * 1.24
                source: pic
                autoPaddingEnabled: false
                blurEnabled: true; blur: 1; blurMax: 24; blurMultiplier: 0.6
                saturation: 0.2
            }
        }
    }
    Light { art: gr._a; up: gr.on && !gr._second }
    Light { art: gr._b; up: gr.on && gr._second }

    // It falls off with distance, and the lower part of the window is the darker one. Beside the cover it is held down so far
    // that white words keep their contrast on the whitest cover there is.
    Canvas {
        id: fall
        visible: gr.on
        width: Math.max(1, Math.ceil(gr.width / 4)); height: Math.max(1, Math.ceil(gr.height / 4))
        transform: Scale { xScale: gr.width / fall.width; yScale: gr.height / fall.height }
        smooth: true
        renderStrategy: Canvas.Cooperative
        property point p: gr.at
        onPChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var c = getContext("2d"), w = width, h = height, d = Theme.swaOnyx;
            function ink(a) { return Qt.rgba(d.r, d.g, d.b, a); }
            c.reset();
            var r = c.createRadialGradient(fall.p.x * w, fall.p.y * h, 2, fall.p.x * w, fall.p.y * h, Math.max(w, h) * 0.95);
            r.addColorStop(0, ink(0.14)); r.addColorStop(0.2, ink(0.42)); r.addColorStop(0.6, ink(0.68)); r.addColorStop(1, ink(0.86));
            c.fillStyle = r; c.fillRect(0, 0, w, h);
            var l = c.createLinearGradient(0, 0, 0, h);
            l.addColorStop(0, ink(0.14)); l.addColorStop(0.45, ink(0.06)); l.addColorStop(1, ink(0.55));
            c.fillStyle = l; c.fillRect(0, 0, w, h);
        }
    }
}
