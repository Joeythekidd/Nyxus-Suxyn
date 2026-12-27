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
// PHASE B (2026-12-02). This is now the player's OWN copy. It used to be a
// symlink into the live shell tree, so shell edits changed the player with no
// rebuild (the 11-27 crisp-text change arrived as 480 warnings a session).
// What changed in it:
//   - Covers come through image://nyxuscover (coverprovider.cpp): generated
//     once at 160 / 512 px or original, shrunk with a smoothing filter on a
//     worker thread and drawn 1:1, so small tiles are sharp instead of a big
//     cover squeezed by the GPU.
//   - Rounded corners are cut by one fragment shader on the image texture
//     (shaders/roundedcover.frag). The old way was an offscreen layer for the
//     mask plus a MultiEffect pass, per tile, even for tiles with no art.
//   - The glow rings are only created for the one cover that glows.
pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    // Filesystem path or a file:// URL. Empty means "no art", which is a
    // supported state, not an error.
    property string art: ""
    // Feeds the generated sleeve. Album name is the better key than the
    // track title: it keeps every track of one album on one colour.
    property string seed: ""
    property int radius: Theme.r2
    property color hairline: Theme.soften(Theme.lookSeam, 0.45)
    // Off for the small shelf tiles, on for the hero.
    property bool glow: false

    readonly property bool ready: img.status === Image.Ready

    function _src(p) {
        if (!p || p.length === 0)
            return "";
        if (p.indexOf("http") === 0 || p.indexOf("image:") === 0 || p.indexOf("qrc:") === 0)
            return p;
        var path = p.indexOf("file://") === 0 ? decodeURIComponent(p.substring(7)) : p;
        return "image://nyxuscover/" + encodeURIComponent(path);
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
    readonly property color _c1: Qt.hsla((_h % 360) / 360, 0.42, 0.34, 1)
    readonly property color _c2: Qt.hsla(((_h % 360) + 38) % 360 / 360, 0.46, 0.17, 1)

    readonly property string _initial: {
        var s = (seed || "").replace(/^\s+/, "");
        return s.length ? s.charAt(0).toUpperCase() : "\u266a";
    }

    // The software scene graph (no GPU) cannot run shaders; there the cover
    // is drawn as a plain image with square corners rather than not at all.
    readonly property bool _shader: GraphicsInfo.api !== GraphicsInfo.Software

    Image {
        id: img
        anchors.fill: parent
        source: root._src(root.art)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        smooth: true
        // Asked for at the size it is drawn; the provider picks the tier
        // (160 / 512 / original) and returns exactly this size.
        sourceSize.width: Math.max(64, Math.ceil(root.width))
        sourceSize.height: Math.max(64, Math.ceil(root.height))
        visible: root.ready && !root._shader
    }

    // Drop shadow, built from stacked translucent rounded rings rather than
    // MultiEffect: ordinary Rectangles that sit exactly where they are put.
    // Only ever created for the single hero cover that glows.
    Loader {
        anchors.fill: parent
        active: root.glow
        sourceComponent: Item {
            Repeater {
                model: 6
                Rectangle {
                    required property int index
                    readonly property int grow: (index + 1) * 4
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 5
                    width: parent.width + grow
                    height: parent.height + grow
                    radius: root.radius + grow / 2
                    color: "transparent"
                    border.width: 4
                    border.color: Qt.rgba(0, 0, 0, 0.17 * (1 - index / 6))
                    antialiasing: true
                }
            }
        }
    }

    // The generated sleeve. Sits underneath, so a cover that is still
    // decoding shows this rather than a hole -- asynchronous Image means
    // there IS a frame where nothing has arrived yet.
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        visible: !root.ready
        gradient: Gradient {
            GradientStop { position: 0.0; color: root._c1 }
            GradientStop { position: 1.0; color: root._c2 }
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
            color: Qt.rgba(1, 1, 1, 0.10)
        }

        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -Math.round(parent.height * 0.05)
            text: root._initial
            color: Qt.rgba(1, 1, 1, 0.20)
            font.family: Theme.fUiTitle
            font.pixelSize: Math.round(parent.height * 0.46)
            font.weight: Font.DemiBold
        }
    }

    // The cover itself: aspect-cropped and corner-cut in one pass.
    ShaderEffect {
        anchors.fill: parent
        visible: root.ready && root._shader
        // qt_TexCoord0 must run 0..1 over the tile for the corner maths, so
        // an atlased cover is handed over as its own texture.
        supportsAtlasTextures: false
        property variant source: img
        property size itemSize: Qt.size(width, height)
        property real radius: root.radius
        readonly property real _ia: img.implicitHeight > 0 ? img.implicitWidth / img.implicitHeight : 1
        readonly property real _ta: height > 0 ? width / height : 1
        // PreserveAspectCrop, done in texture space: keep the centre.
        property vector4d crop: _ia > _ta
            ? Qt.vector4d((1 - _ta / _ia) / 2, 0, _ta / _ia, 1)
            : Qt.vector4d(0, (1 - _ia / _ta) / 2, 1, _ia / _ta)
        fragmentShader: "qrc:/qt/qml/Nyxus/UI/shaders/roundedcover.frag.qsb"
    }

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        border.width: 1
        border.color: root.hairline
    }
}
