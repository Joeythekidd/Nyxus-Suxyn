// SetHeroArt.qml - settings-hub-1211: a drawn thing on a hero's plinth, a room's tile or a device's card (SetHeroArt.js has
// one drawing per kind). Static: it paints when its kind, size or live state changes and never on a clock. Black from
// the glass only (Theme.mxBleed); the pages build it inside SetHero, which exists only under that look.
import QtQuick
import "SetHeroArt.js" as Art
import "SetThings.js" as SetThings

Canvas {
    id: a
    property string kind: "laptop"
    property var state_: ({})                    // { v: 0..1, on: bool, n: count, hot: bool }
    // T-0184: ONE family. Every drawing stands on the app icons' own glass tile (art-plate.svg: the plate of the theme's
    // files, part for part) as a glyph of their make: white and silver, colour only where it says something
    // (SetHeroArt.js, the first part). So a picture drawn for Settings and an app's icon beside it are one set.
    //   - An app of the system is its own icon, as the theme's file draws it: that file is a tile already and never
    //     gets a second one. (Not a device's file: those keep their plum, and a thing here shows its live state.)
    //   - "White app icons": the same tiles and glyphs with no colour at all, the apps' too.
    //   - The Magma look keeps the house line drawing it had (the second part of SetHeroArt.js), on no tile.
    readonly property bool tile: !Theme.lookMagma
    readonly property string realName: LookIcons.colour ? SetThings.art(a.kind, a.state_) : ""
    readonly property string realSrc: a.realName.indexOf("nyxus-") === 0 ? LookIcons.own(a.realName) : ""
    readonly property bool real: a.realSrc !== ""
    readonly property bool plate: a.tile && !a.real
    // what a guard's colour says (whole, off or partly on, not read yet): asked of the one map, painted by the drawing
    readonly property string toneName: a.tile && LookIcons.colour ? SetThings.artInk(a.kind, a.state_) : ""
    readonly property int side: Math.round(Math.min(a.width, a.height))
    // the tile: a file of the shell, read as the page is built, so it is there in the first frame (the glyph is painted on it)
    Image {
        visible: a.plate
        z: -1
        anchors.centerIn: parent
        width: a.side; height: a.side
        source: a.plate ? "art-plate.svg" : ""
        sourceSize: Qt.size(Math.round(a.side * Theme.dpr), Math.round(a.side * Theme.dpr))
        smooth: true; mipmap: true
    }
    Image {
        visible: a.real
        anchors.centerIn: parent
        width: a.side; height: a.side
        source: a.realSrc
        sourceSize: Qt.size(Math.round(a.side * Theme.dpr), Math.round(a.side * Theme.dpr))
        fillMode: Image.PreserveAspectFit
        smooth: true; mipmap: true
    }
    readonly property string key: a.kind + JSON.stringify(a.state_ || {}) + a.width + "x" + a.height + a.real + a.tile + LookIcons.colour + a.toneName + Theme.rdArtFace + Theme.rdArtFloor + Theme.rdArtGamma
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
        if (a.real) { c.reset(); return; }
        if (a.tile) { Art.paintTile(c, a.width, a.height, a.kind, { mono: !LookIcons.colour, accent: a.toneName }, a.state_); return; }
        Art.paint(c, a.width, a.height, a.kind, { jet: String(Theme.rdArtFace), onyx: String(Theme.rdArtFloor), gamma: Theme.rdArtGamma, e1: Theme.rdArtEdgeMid, e2: Theme.rdArtEdgeEnd, minPx: Theme.rdArtMinPx }, a.state_);
    }
}
