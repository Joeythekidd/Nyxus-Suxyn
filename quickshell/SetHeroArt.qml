// SetHeroArt.qml - settings-hub-1211: a drawn thing on a hero's plinth (SetHeroArt.js has one drawing per kind).
// Static: it paints when its kind, size or live state changes and never on a clock. Black from the glass only
// (Theme.mxBleed); the pages build it inside SetHero, which exists only under that look.
import QtQuick
import "SetHeroArt.js" as Art

Canvas {
    id: a
    property string kind: "laptop"
    property var state_: ({})                    // { v: 0..1, on: bool, n: count, hot: bool }
    readonly property string key: a.kind + JSON.stringify(a.state_ || {}) + a.width + "x" + a.height + Theme.rdArtFace + Theme.rdArtFloor + Theme.rdArtGamma
    // asked for once per turn of the loop, and again until it has really been painted: a paint asked for while the page is
    // still being laid out can be lost, and the plinth then stays empty (fence r4, the Sound page). Once painted it rests.
    property bool _done: false
    onKeyChanged: { a._done = false; Qt.callLater(a.requestPaint); }
    onAvailableChanged: if (a.available) a.requestPaint()
    onPainted: a._done = true
    Timer { repeat: true; running: a.visible && a.available && !a._done; interval: 400; onTriggered: a.requestPaint() }
    antialiasing: true
    Accessible.ignored: true
    onPaint: {
        var c = a.getContext("2d");
        Art.paint(c, a.width, a.height, a.kind, { jet: String(Theme.rdArtFace), onyx: String(Theme.rdArtFloor), gamma: Theme.rdArtGamma, e1: Theme.rdArtEdgeMid, e2: Theme.rdArtEdgeEnd, minPx: Theme.rdArtMinPx }, a.state_);
    }
}
