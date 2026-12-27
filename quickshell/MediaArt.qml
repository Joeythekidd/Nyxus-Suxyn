// Nyxus Suxyn — one album cover, drawn properly, everywhere.
//
// TRK-4221. The owner: "it seems to be missing a lot of album art as well
// and it was supposed to have album art on every song".
//
// Two separate faults were behind that, and this file is the second half
// of the fix. The first half was in media-io.py: `_meta_from_path` set
// art to "" and then never looked for any, so of 2,371 tracks only 805
// carried a cover. Every one of those files had the art embedded in a
// FLAC PICTURE block the whole time -- 120 of 120 sampled -- and none of
// the 1,866 album folders held a sidecar image, so nothing but reading
// the picture block was ever going to work. That now runs at scan time
// and coverage measured 2,357 of 2,371.
//
// The second fault is here. Where art was absent, Media.qml drew a flat
// `Theme.elevated` rectangle -- an empty brown square, which on a shelf
// of eight reads as a broken app rather than an unillustrated album. The
// remaining 14 files genuinely have no embedded picture (checked one by
// one; they are the Planet Rock bonus beats and a handful of rips), so
// that state is real and permanent and has to be DESIGNED rather than
// left blank.
//
// So: a cover that is missing gets a generated sleeve whose hue comes
// from the album's own name. It is stable -- the same album is the same
// colour every time -- and it is distinguishable at a glance from its
// neighbours, which a row of identical brown squares never was.
pragma ComponentBehavior: Bound
import "files"
import QtQuick
import QtQuick.Effects

Item {
    id: root

    // A path, or the URL a player hands over (file:, http(s):, data:). Empty
    // means "no art", which is a supported state, not an error.
    property string art: ""
    // Feeds the generated sleeve. Album name is the better key than the
    // track title: it keeps every track of one album on one colour.
    property string seed: ""
    property int radius: Theme.r2
    property color hairline: Theme.soften(Theme.seamInk, 0.45)
    // Off for the small shelf tiles, on for the hero. A blur pass per
    // tile across a Flow of eight is not worth what it buys at 168 px.
    property bool glow: false
    // 12-11 theme master: opt-in. A sleeve with no cover is a Body black tile (was a grey up to sRGB 46), its
    // edge the warm rim. Default false = every other caller unchanged.
    property bool mx: false
    // 12-11 black from the glass: opt-in. A sleeve with no cover is solid black (its pool and feather are the caller's),
    // its initial a quiet white hairline letter; no band, no rim. Default false = every other caller unchanged.
    property bool bleed: false
    // T-0147, things carry their own colour: opt-in. A cover IS its record, so its colour is READ from the picture that
    // is already on show (never chosen, the file is not opened twice) and is the same wherever that record is shown.
    // `tint` is that colour, `tinted` says one was read; a sleeve with no cover has none and keeps the white light.
    // `ownGlow` above 0 lays the cover's soft light in the glass under it. One small paint per cover, then nothing.
    property bool own: false
    property real ownGlow: 0
    property real ownReach: 2.2
    readonly property color tint: ownEye.tint
    readonly property bool tinted: root.ready && ownEye.known
    property string _shown: ""                // the address of the picture that is decoded and on show, "" while one loads
    function _note() { root._shown = img.status === Image.Ready ? String(img.source) : ""; }
    Connections {
        target: img
        function onSourceChanged() { Qt.callLater(root._note); }
        function onStatusChanged() { Qt.callLater(root._note); }
    }
    OwnKit.Own { id: ownEye; source: root.own ? root._shown : ""; picture: img }
    OwnKit.Light {
        visible: root.tinted && root.ownGlow > 0 && !Theme.mxBleed      // T-0218: no light is laid on the black glass
        anchors.centerIn: parent
        width: Math.round(Math.max(root.width, root.height) * root.ownReach)
        height: width
        tone: root.tint
        level: root.ownGlow
    }

    // Is a cover on screen? When the song changes, the old cover stays up until the new one is decoded (a few ms for a
    // file), so the sleeve never blinks between two songs. A slow download gets `patience`, then gives way to the sleeve:
    // any longer and the wrong cover under a new title is worse than none.
    readonly property bool ready: img.implicitWidth > 0 && (img.status === Image.Ready || (img.status === Image.Loading && !root._late))
    property bool _late: false
    Timer { id: patience; interval: 400; onTriggered: root._late = true }

    // In a path `%`, `#` and `?` are plain letters ("100% Hits", "Album #1"); left bare in a URL they cut the name short and
    // the cover never loads. Some players put such a raw path into their file: URL, so that is mended too. Every other URL
    // (http, https, data) is the player's own and goes through as it came.
    function _url(p) {
        p = p ? String(p) : "";
        if (p.charAt(0) === "/")
            return "file://" + p.replace(/[%#?]/g, encodeURIComponent);
        if (/^file:/i.test(p))
            return p.replace(/#/g, "%23").replace(/\?(?=.*\/)/g, "%3F");
        return p;
    }

    // djb2. Cheap, stable across runs, and spreads adjacent album names
    // (the "Greatest Hits" problem) onto genuinely different hues.
    function _hash(s) {
        var h = 5381;
        for (var i = 0; i < s.length; i++)
            h = ((h << 5) + h + s.charCodeAt(i)) | 0;
        return Math.abs(h);
    }

    readonly property int _h: _hash(seed.length ? seed : "nyxus")
    // Saturation and lightness stay in a narrow band on purpose. The hue
    // is free to be anything, but a generated sleeve that is brighter or
    // more saturated than the real covers beside it pulls the eye to the
    // one album we know least about.
    // 12-09 (the owner, head): near-neutral dark sleeves. Was sat .42/.46 -> saturated teal/green/magenta
    // squares = 'the whole app is teal'. Now a whisper of sat (.07) so albums still differ slightly, but
    // they read as dark glass with no colour, like the rest of the system.
    readonly property color _c1: Qt.hsla((_h % 360) / 360, 0.07, 0.17, 1)
    readonly property color _c2: Qt.hsla(((_h % 360) + 38) % 360 / 360, 0.08, 0.10, 1)

    readonly property string _initial: {
        // a file named "01 - Low Hum" is "L", not "0": a leading track number and its dash are not the name
        var s = (seed || "").replace(/^\s+/, ""), t = s.replace(/^[\d\s._\-–—()\[\]]+/, "");
        if (t.length) s = t;
        return s.length ? s.charAt(0).toUpperCase() : "\u266a";
    }

    Image {
        id: img
        anchors.fill: parent
        source: root._url(root.art)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        retainWhileLoading: true
        // Covers off a CD rip are routinely 1400px square. Decoding that
        // for a 168px tile costs ~70x the pixels for no visible gain, and
        // 2,371 of them is how a library grid starts to stutter.
        // One size for both sides: as two bindings, every step of a resize decoded the file twice. In device pixels, so a
        // cover is as sharp on a 1.25x screen as on a 1.0x one (Theme.dpr: a tile never carries a Screen attachment).
        sourceSize: {
            const px = Math.max(64, Math.ceil(Math.max(root.width, root.height) * Theme.dpr));
            return Qt.size(px, px);
        }
        visible: false
        onStatusChanged: {
            if (img.status === Image.Loading) {
                patience.restart();
                return;
            }
            patience.stop();
            root._late = false;
        }
    }

    // The rounded corners. The mask reaches MultiEffect through a ShaderEffectSource and never as `layer.enabled` on the
    // item (PRP-0141). A layer is a texture only once its own item is complete, and MultiEffect looks its mask up ONCE and
    // keeps the answer. Now Playing is built in slices (PageLoader), so a frame could be drawn between the two: the effect
    // then kept "no mask", cut the whole cover away for good, and the sleeve was already hidden. That was the empty big
    // cover. A ShaderEffectSource is a texture from the start, in whatever order things are finished.
    Item {
        id: mask
        anchors.fill: parent
        visible: false
        Rectangle {
            anchors.fill: parent
            radius: root.radius
            color: "black"
        }
    }
    ShaderEffectSource { id: maskTex; sourceItem: mask }

    // Drop shadow, built from stacked translucent rounded rings rather than
    // MultiEffect.
    //
    // MultiEffect derives its shadow from the SOURCE item's alpha and applies
    // the mask separately, so pointing it at the square Image drew the shadow
    // of a SQUARE behind the rounded cover -- the corners read as rounded and
    // square at once. Pointing it at a rounded black plate instead fixed the
    // corners but auto-padding then rescaled that plate to the padded rect,
    // leaving a hard 32px black slab down the side of the art.
    //
    // Rings have none of that behaviour: they are ordinary Rectangles, they
    // sit exactly where they are put, and `glow` is only ever true for the
    // single hero cover, so the cost is six borders on one item.
    Repeater {
        model: 6
        Rectangle {
            required property int index
            readonly property int grow: (index + 1) * 4
            visible: root.glow
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 5
            // parent is null for a moment while a list delegate holding this
            // cover is torn down (app/media 2026-11-30): no TypeError then.
            width: parent ? parent.width + grow : 0
            height: parent ? parent.height + grow : 0
            radius: root.radius + grow / 2
            color: "transparent"
            border.width: 4
            border.color: Qt.rgba(0, 0, 0, 0.17 * (1 - index / 6))
            antialiasing: true
        }
    }

    // The generated sleeve, for a song with no cover or one that will not
    // load. While a first cover is being decoded only its plate shows: the
    // letter would flash for a few frames on every tile and then be covered.
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        visible: !root.ready
        gradient: Gradient {
            GradientStop { position: 0.0; color: root.bleed ? (Theme.mbGlass ? "transparent" : Theme.mbK0) : root.mx ? Theme.mxBodyTop : root._c1 }
            GradientStop { position: 1.0; color: root.bleed ? (Theme.mbGlass ? "transparent" : Theme.mbK0) : root.mx ? Theme.mxBodyBot : root._c2 }
        }

        // A sleeve, not a swatch: a faint band across the lower third
        // reads as a spine and stops the square looking like a colour
        // picker swatch.
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Math.round(parent.height * 0.17)
            height: Math.max(1, Math.round(parent.height * 0.014))
            visible: !root.bleed
            color: root.mx ? Theme.mxA(Theme.mxWarm, Theme.mxLip) : Qt.rgba(1, 1, 1, 0.10)
        }

        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -Math.round(parent.height * 0.05)
            visible: img.status !== Image.Loading || root._late
            textFormat: Text.PlainText
            text: root._initial
            color: root.bleed ? Theme.mbT3 : root.mx ? Theme.mxA(Theme.mxT1, 0.14) : Qt.rgba(1, 1, 1, 0.20)
            font.family: root.bleed ? Theme.fUi : Theme.fUiTitle
            font.pixelSize: Math.round(parent.height * 0.46)
            font.weight: root.bleed ? Font.Thin : Font.DemiBold
        }
    }

    MultiEffect {
        anchors.fill: parent
        source: img
        visible: root.ready
        maskEnabled: true
        maskSource: maskTex
    }

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        visible: !root.bleed
        border.width: 1
        border.color: root.mx ? Theme.mxA(Theme.mxWarm, Theme.mxRimBot) : root.hairline
    }
}
