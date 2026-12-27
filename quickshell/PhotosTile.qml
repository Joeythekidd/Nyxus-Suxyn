import QtQuick

// One picture of the Photos grid. Drawing only: the grid's one mouse layer decides what a click does.
// The picture is content colour (never tinted); the interface around it - the selection ring and tick,
// the keyboard cursor, the favourite and video marks - takes Theme tokens.
//
// SCALE: a library of 60 000 pictures re-creates the visible tiles on every refresh, so a tile is only its
// picture (a hidden Image + one ShaderEffect) and a placeholder; every mark is made by a Loader only when the
// tile needs it (a clip, a favourite, a selection, the pointer, the keyboard, a file that cannot be read).
Item {
    id: t

    property string src: ""          // the thumbnail file (empty until it is made, "!" when it cannot be made)
    property real aspect: 1          // the picture's own w / h (for the placeholder only)
    property bool video: false
    property real duration: 0
    property bool fav: false
    property bool selected: false
    property bool hovered: false
    property bool cursor: false      // the keyboard's place
    property bool selecting: false   // Select mode: the tick circles show on every tile
    property bool showMarks: true
    property real radius: Theme.r2
    property bool contain: false
    property string label: ""        // the file name, for the screen reader

    Accessible.role: Accessible.Button
    Accessible.name: (t.label.length ? t.label : (t.video ? qsTr("Video") : qsTr("Photo")))
        + (t.video && t.label.length ? ", " + qsTr("video") + (t.duration > 0 ? " " + t.clock(t.duration) : "") : "")
        + (t.fav ? ", " + qsTr("favourite") : "") + (t.selected ? ", " + qsTr("selected") : "")
    Accessible.focusable: true
    Accessible.selectable: true
    Accessible.selected: t.selected

    readonly property bool bad: t.src === "!" || img.status === Image.Error
    readonly property bool ready: img.status === Image.Ready
    readonly property real inset: t.selected ? 6 : 0

    function clock(s) {
        s = Math.round(s || 0);
        var m = Math.floor(s / 60), r = s % 60;
        if (m >= 60) return Math.floor(m / 60) + ":" + ((m % 60) < 10 ? "0" : "") + (m % 60) + ":" + (r < 10 ? "0" : "") + r;
        return m + ":" + (r < 10 ? "0" : "") + r;
    }

    // the well while the thumbnail is on its way (interface surface, not a picture)
    Rectangle { property color swaInk: Theme.swaFill(Theme.swaWashInk, 0.05); SwaPool {}
        anchors.fill: parent
        anchors.margins: t.inset
        radius: t.radius
        visible: !t.ready
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWashInk, 0.05)
    }
    Image {
        id: img
        visible: false
        // S04-25: only an absolute path is a file; a bare name used to log "Cannot open: file://<name>.jpg"
        source: (t.src.length && t.src.charAt(0) === "/") ? "file://" + t.src : ""
        asynchronous: true
        cache: true
        smooth: true
        sourceSize: Qt.size(320, 320)
    }
    ShaderEffect {
        id: fx
        x: t.inset; y: t.inset
        width: t.width - 2 * t.inset
        height: t.height - 2 * t.inset
        visible: t.ready
        property var source: img
        property size size: Qt.size(width, height)
        property real radius: t.radius
        property real srcAspect: img.implicitHeight > 0 ? img.implicitWidth / img.implicitHeight : 1
        property real dim: 0
        property real fit: t.contain ? 1 : 0
        fragmentShader: Qt.resolvedUrl("shaders/photos_tile.frag.qsb")
    }

    // ── made only when needed ──
    Loader { anchors.fill: fx; active: t.hovered && !t.selected; sourceComponent: sheenC }
    Loader { anchors.fill: fx; active: t.showMarks && (t.video || t.fav) && t.ready; sourceComponent: marksC }
    Loader { anchors.fill: parent; active: t.bad; sourceComponent: badC }
    Loader { anchors.fill: parent; active: t.selected || t.selecting || t.hovered; sourceComponent: pickC }
    Loader { anchors.fill: parent; anchors.margins: -3; active: t.cursor; sourceComponent: cursorC }

    // hover sheen: a neutral lift, never a hue on the picture
    Component {
        id: sheenC
        SmoothRect { property color swaInk: Theme.swaFill(Theme.swaWashInk, 0.07); SwaPool {} radius: t.radius; color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWashInk, 0.07) }
    }
    // marks along the foot: video length, favourite
    Component {
        id: marksC
        Item {
            Rectangle {
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                height: Math.min(34, parent.height * 0.45)
                radius: t.radius
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 1.0; color: Theme.soften(Theme.swaVoid, 0.62) }
                }
            }
            Row {
                visible: t.video
                anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.margins: Theme.s3
                spacing: Theme.s1
                SetGlyph { mx: Theme.mx; name: "play"; size: 12; color: Theme.swaTextValue; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    visible: t.duration > 0
                    textFormat: Text.PlainText
                    text: t.clock(t.duration)
                    color: Theme.swaTextValue
                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                    font.pixelSize: Theme.tCaption
                    font.weight: Font.DemiBold
                    renderType: Theme.textCrisp
                }
            }
            SetGlyph { mx: Theme.mx
                visible: t.fav
                anchors.left: parent.left; anchors.bottom: parent.bottom
                anchors.margins: Theme.s3
                name: "heart"
                size: 14
                color: Theme.swaTextValue
            }
        }
    }
    // a file that cannot be previewed (damaged, or not really a picture)
    Component {
        id: badC
        Item {
            Column {
                anchors.centerIn: parent
                spacing: Theme.s2
                SetGlyph { mx: Theme.mx; anchors.horizontalCenter: parent.horizontalCenter; name: "warn"; size: Math.min(28, t.height * 0.3); color: Theme.swaTextLabel }
                Text {
                    visible: t.width > 96 && t.height > 80
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: qsTr("No preview")
                    color: Theme.swaTextLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    renderType: Theme.textCrisp
                }
            }
        }
    }
    // selection: a ring and a tick
    Component {
        id: pickC
        Item {
            SmoothRect {
                anchors.fill: parent
                visible: t.selected
                radius: t.radius + 3
                color: "transparent"
                border.width: 2
                border.color: Theme.mxBleed ? Theme.swaRing(Theme.swaAccInk) : Theme.swaAccInk
            }
            Rectangle { property color swaInk: t.selected ? Theme.swaAccInk : Theme.swaFill(Theme.swaVoid, 0.35); SwaPool {}
                x: parent.width - width - Theme.s3; y: Theme.s3
                width: 20; height: 20; radius: 10
                color: Theme.mxBleed ? "transparent" : t.selected ? Theme.swaAccInk : Theme.soften(Theme.swaVoid, 0.35)
                border.width: t.selected ? 0 : 1.5
                border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaTextValue, 0.9)
                SetGlyph { mx: Theme.mx; visible: t.selected; anchors.centerIn: parent; name: "check"; size: 12; color: Theme.swaVoid }
            }
        }
    }
    // the keyboard's place
    Component {
        id: cursorC
        SmoothRect {
            radius: t.radius + 3
            color: "transparent"
            border.width: Theme.focusRingW
            border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(Theme.swaRingInk, Theme.aFocus)) : Theme.soften(Theme.swaRingInk, Theme.aFocus)
        }
    }
}
