// OwnKit.qml (T-0147): the kit Files, Media, the Text Editor, Help and Condition share for their centre-pieces.
// It lives in files/ because a new file beside the apps would need a line in the shell's type list; the five apps
// import this folder and write OwnKit.Own, OwnKit.Light, OwnKit.Mark, OwnKit.Hairline, OwnKit.Plate, OwnKit.Share.
//
// THINGS CARRY THEIR OWN COLOUR (the owner, Dec 23). A folder, a kind of file, a drive, an app, a record's cover: each
// IS something, and its picture already has a colour. `Own` READS that colour from the picture and never chooses it,
// so the same thing has the same colour wherever it is shown; `Light` is its soft light in the glass; `Mark` is the
// thing's picture from the icon set with both; `Share` is a line cut into parts, each part in the colour of its thing.
// The glass, the text, the buttons and the status colours are not touched by any of this.
import ".."
import QtQuick
import "OwnKitSeen.js" as Seen

Item {
    id: kit

    // ══ OWN ══════════════════════════════════════════════════════════════════════════════════════
    //   source   the picture: a file's address or an icon-set address (LookIcons.path(name)). Never fetched from a network.
    //   tint     the colour read, lifted to a light that shows on black glass. Until it is read, and for a picture
    //            with no colour in it, this is `rest`: the white light.
    //   known    a colour was read
    // How it reads (the same reading as the Settings pages' marks and the Store's, so a thing has one colour in all of
    // them): the picture is drawn once, 24 dots square, and the dots vote by hue (strong, bright dots near the middle
    // count most). A house icon stands on a plum plate with a violet breath under it; that breath is the plate's, so
    // when the picture holds a second hue of some weight, that one is the thing's own.
    // One small paint per picture in the whole shell (OwnKitSeen.js remembers it), then nothing: no clock, no eye left.
    component Own: Item {
        id: own
        property string source: ""
        // a picture that is already on show (an Image): it is read from there, at the size it was loaded for, and the
        // file is not opened a second time at its full size. `source` is then only the name it is remembered by.
        property Image picture: null
        readonly property bool pictureReady: own.picture !== null && own.picture.status === Image.Ready
        onPictureReadyChanged: own.read()
        property color rest: Theme.swaW
        property color tint: own.rest
        property bool known: false
        readonly property int dots: 24
        readonly property string addr: {
            var s = String(own.source || "");
            if (s.charAt(0) === "/") return "file://" + s;
            return s.indexOf("file:") === 0 || s.indexOf("image:") === 0 || s.indexOf("qrc:") === 0 ? s : "";
        }
        width: own.dots
        height: own.dots
        opacity: 0                               // it is a reader, not a picture
        Accessible.ignored: true
        function take(c) {
            if (String(c) === "") { own.known = false; own.tint = Qt.binding(function () { return own.rest; }); }
            else { own.tint = c; own.known = true; }
        }
        function read() {
            eye.active = false;
            if (own.addr === "") { own.take(""); return; }
            if (Seen.has(own.addr)) { own.take(Seen.get(own.addr)); return; }
            own.take("");
            if (own.picture !== null && !own.pictureReady) return;       // it is read when the picture has arrived
            eye.active = true;
        }
        function done(c) { Seen.put(own.addr, c); own.take(c); eye.active = false; }
        onAddrChanged: own.read()
        Component.onCompleted: own.read()
        Loader {
            id: eye
            active: false
            sourceComponent: Canvas {
                id: ownEye
                readonly property string src: own.addr
                width: own.dots
                height: own.dots
                function look() {
                    if (ownEye.src === "" || !ownEye.available) return;
                    if (own.picture !== null) { ownEye.requestPaint(); return; }
                    if (ownEye.isImageLoaded(ownEye.src)) ownEye.requestPaint();
                    else if (ownEye.isImageError(ownEye.src)) Qt.callLater(own.done, "");
                    else ownEye.loadImage(ownEye.src);
                }
                onAvailableChanged: ownEye.look()
                Component.onCompleted: ownEye.look()
                onImageLoaded: ownEye.look()
                onPaint: {
                    const src = ownEye.src, n = own.dots, bins = 24;
                    const pic = own.picture;
                    if (src === "" || (pic === null ? !ownEye.isImageLoaded(src) : !own.pictureReady))
                        return;
                    const c = ownEye.getContext("2d");
                    c.clearRect(0, 0, n, n);
                    c.drawImage(pic === null ? src : pic, 0, 0, n, n);
                    const d = c.getImageData(0, 0, n, n).data, mid = (n - 1) / 2;
                    const w = [], sr = [], sg = [], sb = [];
                    let i, x, y, total = 0;
                    for (i = 0; i < bins; i++) { w.push(0); sr.push(0); sg.push(0); sb.push(0); }
                    for (y = 0; y < n; y++) {
                        for (x = 0; x < n; x++) {
                            const o = 4 * (y * n + x), a = d[o + 3] / 255;
                            if (a < 0.375)
                                continue;
                            const r = d[o] / 255, g = d[o + 1] / 255, b = d[o + 2] / 255;
                            const hi = Math.max(r, g, b), span = hi - Math.min(r, g, b), sat = hi > 0 ? span / hi : 0;
                            if (sat < 0.22 || hi < 0.22)
                                continue;
                            let hue = hi === r ? ((g - b) / span) % 6 : hi === g ? (b - r) / span + 2 : (r - g) / span + 4;
                            if (hue < 0) hue += 6;
                            const k = sat * sat * hi * a * (1.6 - Math.max(Math.abs(x - mid), Math.abs(y - mid)) / mid);
                            const at = Math.floor(hue / 6 * bins) % bins;
                            w[at] += k; sr[at] += k * r; sg[at] += k * g; sb[at] += k * b; total += k;
                        }
                    }
                    if (total < 0.5) {              // a picture with no colour: the white light stays
                        Qt.callLater(own.done, "");
                        return;
                    }
                    const near = function (j) { return w[(j + bins - 1) % bins] + w[j] + w[(j + 1) % bins]; };
                    const plate = function (j) { const deg = (j + 0.5) * 360 / bins; return deg >= 248 && deg <= 292; };
                    let best = 0, other = -1;
                    for (i = 1; i < bins; i++) if (near(i) > near(best)) best = i;
                    if (plate(best)) {
                        for (i = 0; i < bins; i++)
                            if (!plate(i) && !plate((i + 1) % bins) && !plate((i + bins - 1) % bins) && (other < 0 || near(i) > near(other))) other = i;
                        if (other >= 0 && near(other) >= 0.035 * near(best)) best = other;
                    }
                    let r = 0, g = 0, b = 0;
                    for (i = -1; i <= 1; i++) { const j = (best + bins + i) % bins; r += sr[j]; g += sg[j]; b += sb[j]; }
                    const k = near(best);
                    r /= k; g /= k; b /= k;
                    const hi = Math.max(r, g, b), span = hi - Math.min(r, g, b);
                    if (span <= 0) {
                        Qt.callLater(own.done, "");
                        return;
                    }
                    let hue = hi === r ? ((g - b) / span) % 6 : hi === g ? (b - r) / span + 2 : (r - g) / span + 4;
                    if (hue < 0) hue += 6;
                    // lifted to a light: the hue is the thing's, the strength is what reads on black glass
                    Qt.callLater(own.done, String(Qt.hsva(hue / 6, Math.min(0.78, Math.max(0.40, span / hi)), Math.max(0.90, hi), 1)));
                }
            }
        }
    }

    // ══ LIGHT ════════════════════════════════════════════════════════════════════════════════════
    // A thing's soft light in the glass: all light at its middle, gone at its edge. `tone` is the thing's own colour
    // (Own.tint). Still, one shape, no shader; under Reduce transparency it is not drawn.
    component Light: MxGlow {
        property real level: 0.30
        peak: Theme.mxGlowA > 0 ? level : 0
        Accessible.ignored: true
    }

    // ══ MARK ═════════════════════════════════════════════════════════════════════════════════════
    // A thing in its own colour: its picture from the icon set, as it is drawn there (a folder, a sheet, a drive or an
    // app on its plate), and its soft light in the glass behind it. `tint` is that colour, for a bar, a point or a line
    // that belongs to the same thing. A name the icon set does not draw gets `glyph` in the white light: a thing with
    // no picture is not given a colour.
    component Mark: Item {
        id: mark
        property string icon: ""                // an icon-set name: an app's, a device's, a place's, a kind of file's
        property string name: ""                // what a screen reader calls it ("" = it is told by the text beside it)
        property string glyph: ""               // the line mark that stands in when the set has no picture
        property int size: 44
        property real reach: 2.6                // how far the light goes, in marks
        property real glow: 0.30
        // the whole picture as the set draws it; "" on a look that keeps its own drawings (then the app plate, or the glyph)
        readonly property string art: mark.icon === "" ? "" : LookIcons.own(mark.icon)
        readonly property string found: mark.art !== "" ? mark.art : (mark.icon === "" ? "" : LookIcons.path(mark.icon))
        readonly property bool drawn: mark.art !== "" && markArt.status !== Image.Error
        readonly property color tint: markOwn.tint
        readonly property bool known: markOwn.known
        readonly property rect spot: LookIcons.fit(mark.art, mark.size)
        implicitWidth: mark.size
        implicitHeight: mark.size
        Accessible.role: Accessible.Graphic
        Accessible.name: mark.name
        Accessible.ignored: mark.name === ""
        Own { id: markOwn; source: mark.found }
        Light {
            visible: markOwn.known && mark.glow > 0 && !Theme.mxBleed          // T-0218: no light is laid on the black glass
            anchors.centerIn: parent
            width: Math.round(mark.size * mark.reach)
            height: width
            tone: markOwn.tint
            level: mark.glow
        }
        Image {
            id: markArt
            visible: mark.drawn
            x: mark.spot.x; y: mark.spot.y; width: mark.spot.width; height: mark.spot.height
            source: mark.art
            sourceSize: Qt.size(Math.round(mark.spot.width * Theme.dpr), Math.round(mark.spot.height * Theme.dpr))
            asynchronous: false
            smooth: true
        }
        Loader {
            id: markApp
            // SetAppIcon has a property called `mark` of its own, so the three values are handed over under other names
            readonly property int px: mark.size
            readonly property string iconName: mark.icon
            readonly property string appName: mark.name
            active: !mark.drawn && mark.found !== ""
            anchors.centerIn: parent
            sourceComponent: SetAppIcon { size: markApp.px; icon: markApp.iconName; name: markApp.appName }
        }
        SetGlyph {
            visible: !mark.drawn && mark.found === ""
            mx: Theme.mx
            anchors.centerIn: parent
            name: mark.glyph !== "" ? mark.glyph : "box"
            size: Math.round(mark.size * 0.62)
            color: Theme.swaTextSoft
        }
    }

    // ══ SHARE ════════════════════════════════════════════════════════════════════════════════════
    // One line cut into parts: what a whole is made of. `parts` is [{ n, icon }] or [{ n, source }] (n = how much;
    // icon = the icon-set name of the thing it stands for, source = its own picture): each part is drawn in the colour
    // read from that picture, a part with no picture in the white light. A part is never thinner than a point, the
    // gaps are the glass. Still: nothing moves.
    // `metered` (T-0218): the icon set is drawn in one ink, so no colour is read and every part would be the same white: such
    // parts take their places on the system's one meter run instead, copper for the first and toward its wine for the last.
    component Share: Item {
        id: sh
        property var parts: []
        property real thick: 4
        property bool metered: false
        readonly property real total: { var t = 0; for (var i = 0; i < sh.parts.length; i++) t += Math.max(0, Number(sh.parts[i].n) || 0); return t; }
        implicitHeight: sh.thick
        Accessible.ignored: true
        Row {
            anchors.fill: parent
            spacing: 2
            Repeater {
                model: sh.total > 0 ? sh.parts : []
                Rectangle {
                    id: seg
                    required property var modelData
                    required property int index
                    readonly property string icon: String(seg.modelData.icon || "")
                    width: Math.max(sh.thick, Math.round((sh.width - 2 * (sh.parts.length - 1)) * (Number(seg.modelData.n) || 0) / sh.total))
                    height: sh.thick
                    radius: sh.thick / 2
                    color: segOwn.known ? segOwn.tint : !sh.metered ? Theme.mbA(0.5)
                         : Theme.mix(Theme.meterCopper, Theme.meterWine, 0.7 * seg.index / Math.max(1, sh.parts.length - 1))
                    Own { id: segOwn; source: seg.icon !== "" ? (LookIcons.own(seg.icon) !== "" ? LookIcons.own(seg.icon) : LookIcons.path(seg.icon)) : String(seg.modelData.source || "") }
                }
            }
        }
    }

    // ══ HAIRLINE ═════════════════════════════════════════════════════════════════════════════════
    // The light along the top edge of a stage: velvet where it starts, the white light past the middle, gone before
    // the corner. It wakes under the pointer or the keyboard (`lit`) and burns under the press.
    component Hairline: Rectangle {
        id: hl
        property bool lit: false
        property bool pressed: false
        property real inset: Theme.r2
        x: hl.inset
        width: parent ? parent.width - 2 * hl.inset : 0
        height: 1
        opacity: hl.pressed ? 1 : (hl.lit ? 0.9 : 0.5)
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, 0) }
            GradientStop { position: 0.3; color: Theme.soften(Theme.swaPlumLit, 0.7) }
            GradientStop { position: 0.6; color: Theme.mbA(0.5) }
            GradientStop { position: 1.0; color: Theme.mbA(0) }
        }
        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        Accessible.ignored: true
    }

    // ══ PLATE ════════════════════════════════════════════════════════════════════════════════════
    // The one glass surface of a stage: the window's own dark glass a step deeper, a hair of light on its edge and
    // the hairline along its top. What stands on it is the caller's.
    component Plate: Item {
        id: plate
        property bool lit: false
        property bool pressed: false
        property real depth: 0.34
        property real radius: Theme.r2
        // T-0218: on the black glass a stage is the glass as it is, with the Board's line round it and its name in the line
        property string title: ""
        property string note: ""
        readonly property int inset: board.on ? board.inset : 0
        BoardFrame { id: board; anchors.fill: parent; title: plate.title; note: plate.note; lit: plate.lit }
        RoseFace {
            visible: !Theme.mxBleed
            asWell: true; roseRadius: Theme.rPlate
            anchors.fill: parent
            radius: plate.radius
            color: Theme.soften(Theme.swaVoid, plate.lit ? plate.depth + 0.08 : plate.depth)
            border.width: Theme.hair
            border.color: Theme.soften(Theme.swaWashInk, plate.lit ? 2 * Theme.aWash : Theme.aWash)
        }
        Hairline { visible: !Theme.mxBleed; lit: plate.lit; pressed: plate.pressed; inset: plate.radius }
    }
}
