// Nyxus Suxyn — NYXUS ARCADE, the marquee rack.
//
// The owner's reference is a rack of lit marquee signs with a real cabinet
// standing next to it, and it is a better idea than the coverflow wheel it
// replaces for one concrete reason: a horizontal wheel can only ever show
// about five machines, and three of those are turned away from you. A
// vertical rack shows nine at once, all facing front, all readable -- which
// matters at 3840x2160 across a room, where the wheel was spending most of
// its pixels on cards you could not read.
//
// Left: the rack. Right: one cabinet, showing the machine you are on.
//
// The cabinet is the part the wheel never had. Every theme in the owner's
// reference set -- the CRT diorama, the comic panels, the classic list --
// puts game art on a *screen inside the scene* rather than flat on the
// background. That is what makes those themes read as a place instead of a
// menu, so it is what this does.
import Quickshell
import QtQuick
import QtQuick.Effects
import QtMultimedia

Item {
    id: rack
    focus: visible

    property int index: 0
    property bool muted: false

    readonly property var systems: ArcadeLibrary.systems
    readonly property var current: rack.systems[rack.index] || null
    readonly property color ink:
        rack.current ? ArcadeLibrary.inkFor(String(rack.current.id))
                     : ArcadeLibrary.fallbackInk

    // TRK-4218: shell.log/checklist found the arcade room frozen in ICE
    // purples at :119/:278/:1040/:1086 and through the rack/cabinet
    // gradients. The left side of every branch below is the shipped ICE byte;
    // the MAGMA side is drawn only from ruled Theme tokens, never fresh hexes
    // and never by remapping magmaEmber.
    readonly property color roomTop: Theme.lookMagma ? Theme.void_ : ContentPalette.violetNight11
    readonly property color roomBottom: Theme.lookMagma ? Theme.plumBody : ContentPalette.black13
    readonly property color floorMid: Theme.lookMagma ? Theme.surface : ContentPalette.violetNight13
    readonly property color floorFoot: Theme.lookMagma ? Theme.void_ : ContentPalette.black10
    readonly property color metalTop: Theme.lookMagma ? Theme.elevated : ContentPalette.violetDustyDark4
    readonly property color metalMid: Theme.lookMagma ? Theme.surface : ContentPalette.violetDustyNight1
    readonly property color metalFoot: Theme.lookMagma ? Theme.void_ : ContentPalette.violetNight9
    readonly property color metalBorder: Theme.lookMagma ? Theme.lookWidgetBorder : ContentPalette.violetDustyDark1
    readonly property color shellTop: Theme.lookMagma ? Theme.elevated : ContentPalette.violetDustyDark2
    readonly property color shellMid: Theme.lookMagma ? Theme.surface : ContentPalette.violetNight2
    readonly property color shellFoot: Theme.lookMagma ? Theme.void_ : ContentPalette.violetNight12
    readonly property color shellBorder: Theme.lookMagma ? Theme.lookWidgetBorder : ContentPalette.violetDustyDark5
    readonly property color deepPanel: Theme.lookMagma ? Theme.surface : ContentPalette.violetNight3
    readonly property color deepPanelBorder: Theme.lookMagma ? Theme.lookWidgetBorder : ContentPalette.violetDustyDark3
    readonly property color brightText: Theme.lookMagma ? Theme.text : ContentPalette.white2
    readonly property color softText: Theme.lookMagma ? Theme.textMuted : ContentPalette.violetPale
    readonly property color dimText: Theme.lookMagma ? Theme.textDim : ContentPalette.violetDusty2
    readonly property color markText: Theme.lookMagma ? Theme.textDim : ContentPalette.violetDustyDeep3
    readonly property color arcadeGold: Theme.lookMagma ? Theme.magmaGold : ContentPalette.yellowNeon1
    readonly property color bulbWarm: Theme.lookMagma ? Theme.goldGlow : ContentPalette.yellowPale1
    readonly property color neckSideMid: Theme.lookMagma ? rack.shellMid : ContentPalette.violetNight1
    readonly property color neckSideLow: Theme.lookMagma ? rack.metalFoot : ContentPalette.violetNight6
    readonly property color neckSideFoot: Theme.lookMagma ? rack.floorFoot : ContentPalette.black5
    readonly property color panelFoot: Theme.lookMagma ? rack.shellMid : ContentPalette.violetNight4
    readonly property color lipFoot: Theme.lookMagma ? rack.deepPanel : ContentPalette.violetDustyDark10
    readonly property color bodyTop: Theme.lookMagma ? rack.metalMid : ContentPalette.violetDustyDark6
    readonly property color bodyMid: Theme.lookMagma ? rack.deepPanel : ContentPalette.violetNight5
    readonly property color bodyLow: Theme.lookMagma ? rack.metalFoot : ContentPalette.violetNight10
    readonly property color bodyFoot: Theme.lookMagma ? rack.floorFoot : ContentPalette.black7
    readonly property color coinDoor: Theme.lookMagma ? rack.deepPanel : ContentPalette.indigoNight
    readonly property color coinText: Theme.lookMagma ? rack.dimText : ContentPalette.violetDustyDeep2
    readonly property color listenDotHot: Theme.lookMagma ? Theme.success.bright : ContentPalette.greenNeon
    readonly property color listenTextHot: Theme.lookMagma ? Theme.success.bright : ContentPalette.greenLight2
    readonly property color listenTextIdle: Theme.lookMagma ? rack.dimText : ContentPalette.violetDusty4
    readonly property color shortcutValueText: Theme.lookMagma ? rack.softText : ContentPalette.violetLight1

    signal systemChosen(string id)
    signal backRequested()

    // ── sound ───────────────────────────────────────────────────────────
    // Two layers, because they answer two different questions. The click
    // says "the rack moved" and has to be instant. The stinger says "you are
    // on the NES now" and must NOT fire while you are still scrolling --
    // holding an arrow key down the rack would otherwise stack nine
    // overlapping tunes and sound broken.
    SoundEffect {
        id: clickSfx
        source: ArcadeLibrary.sfxRoot + "scroll.wav"
        volume: rack.muted ? 0.0 : 0.35
    }

    SoundEffect {
        id: enterSfx
        source: ArcadeLibrary.sfxRoot + "select.wav"
        volume: rack.muted ? 0.0 : 0.55
    }

    SoundEffect {
        id: stingerSfx
        source: rack.current
            ? ArcadeLibrary.stingerFor(String(rack.current.id)) : ""
        volume: rack.muted ? 0.0 : 0.62
    }

    Timer {
        id: dwell
        interval: 340
        onTriggered: {
            if (!rack.muted && stingerSfx.status === SoundEffect.Ready)
                stingerSfx.play()
        }
    }

    function step(d) {
        var n = rack.systems.length
        if (n <= 0)
            return
        rack.index = (rack.index + d + n) % n
    }

    function openCurrent() {
        if (!rack.current)
            return
        stingerSfx.stop()
        dwell.stop()
        if (!rack.muted)
            enterSfx.play()
        rack.systemChosen(String(rack.current.id))
    }

    onIndexChanged: {
        stingerSfx.stop()
        dwell.restart()
        if (!rack.muted)
            clickSfx.play()
        signs.currentIndex = rack.index
    }

    Keys.onPressed: function (e) {
        if (e.key === Qt.Key_Up) { rack.step(-1); e.accepted = true }
        else if (e.key === Qt.Key_Down) { rack.step(1); e.accepted = true }
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
            rack.openCurrent(); e.accepted = true
        } else if (e.key === Qt.Key_Escape || e.key === Qt.Key_Backspace) {
            rack.backRequested(); e.accepted = true
        } else if (e.key === Qt.Key_F5) {
            ArcadeLibrary.reload(); e.accepted = true
        } else if (e.key === Qt.Key_M) {
            // A front-end that plays a tune every time you move needs an off
            // switch within reach, not buried in a settings page.
            rack.muted = !rack.muted
            if (rack.muted) { stingerSfx.stop(); dwell.stop() }
            e.accepted = true
        }
    }

    // ── the room ────────────────────────────────────────────────────────
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: rack.roomTop }
            GradientStop { position: 0.45; color: ArcadeLibrary.bgBase }
            GradientStop { position: 1.0; color: rack.roomBottom }
        }
    }

    // The wall behind the rack picks up the selected machine's colour, very
    // faintly. This is the cheapest way to make the whole screen change
    // character per system without repainting every element, and it is what
    // the brief means by "the whole screen transforms".
    Rectangle {
        anchors.fill: parent
        opacity: 0.16
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(
                rack.ink.r, rack.ink.g, rack.ink.b, 0.55) }
            GradientStop { position: 0.55; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(
                rack.ink.r, rack.ink.g, rack.ink.b, 0.30) }
        }
        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
    }

    // Floor. A horizon line is what stops the signs from looking like they
    // are floating in a void.
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Theme.px(parent.height * 0.20)
        gradient: Gradient {
            GradientStop { position: 0.0; color: ContentPalette.blackA00 }
            GradientStop { position: 0.35; color: rack.floorMid }
            GradientStop { position: 1.0; color: rack.floorFoot }
        }
    }

    // ── title ───────────────────────────────────────────────────────────
    Item {
        id: header
        // Above the rack: the rack's frame is a large rotated rectangle and
        // painted over the left half of the title.
        z: 10
        anchors.top: parent.top
        anchors.topMargin: Math.round(rack.height * 0.045)
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width
        height: titleText.height

        Text {
            renderType: Theme.textCrisp
            id: titleText
            anchors.horizontalCenter: parent.horizontalCenter
            text: "NYXUS ARCADE"
            font.family: "Press Start 2P"
            font.pixelSize: Math.round(rack.height * 0.042)
            font.letterSpacing: 6
            color: rack.brightText
            // Drawn only as the shape the colour bands are clipped to.
            visible: false
        }

        // A rainbow sweep, done as clipped bands each drawing the whole
        // string at a negative offset. A gradient cannot be applied to text
        // directly, and per-letter colouring breaks the letter spacing.
        Item {
            anchors.centerIn: parent
            width: titleText.width
            height: titleText.height
            Repeater {
                model: 18
                Item {
                    property real f: index / 17
                    x: Math.round(titleText.width * (index / 18))
                    width: Math.ceil(titleText.width / 18) + 1
                    height: titleText.height
                    clip: true
                    Text {
                        renderType: Theme.textCrisp
                        x: -parent.x
                        text: titleText.text
                        font: titleText.font
                        color: {
                            var sw = ArcadeLibrary.titleSweep
                            var p = (parent.f * sw.length + sweep.phase)
                                    % sw.length
                            return sw[Math.floor(p) % sw.length]
                        }
                    }
                }
            }
        }

        QtObject {
            id: sweep
            property real phase: 0
        }

        NumberAnimation {
            target: sweep
            property: "phase"
            from: 0
            to: ArcadeLibrary.titleSweep.length
            duration: 6000
            loops: Animation.Infinite
            running: rack.visible
        }
    }

    // ── the rack of signs ───────────────────────────────────────────────
    Item {
        id: rackRegion
        // An empty rack and a cabinet with a blank screen and a fallback
        // magenta marquee is what this drew for the entire cold scan. That
        // does not read as "loading", it reads as broken.
        visible: ArcadeLibrary.systems.length > 0
        anchors.left: parent.left
        anchors.leftMargin: Math.round(rack.width * 0.055)
        anchors.top: header.bottom
        anchors.topMargin: Math.round(rack.height * 0.045)
        anchors.bottom: hud.top
        anchors.bottomMargin: Math.round(rack.height * 0.045)
        width: Math.round(rack.width * 0.36)

        Item {
            id: rackBox
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width

            // Only as tall as the signs it holds. Anchoring this to the full
            // region left a rack four times the height of its six signs,
            // which read as a big empty cabinet with the contents fallen to
            // the bottom.
            readonly property int rowH:
                signs.signHeight + signs.spacing
            height: Math.min(
                parent.height,
                Math.max(signs.signHeight,
                         ArcadeLibrary.systems.length * rowH - signs.spacing))

            // The rack leans away from you. Qt Quick's Rotation applies a
            // real perspective projection, so this foreshortens the signs
            // rather than just squashing them.
            //
            // The pivot has to be the centre. Pivoting on the left edge
            // swings the far edge of the rack right across the screen -- it
            // covered the title and ran off the top corner.
            transform: Rotation {
                origin.x: rackBox.width / 2
                origin.y: rackBox.height / 2
                axis { x: 0; y: 1; z: 0 }
                angle: -11
            }

            // The frame the signs sit in.
            Rectangle {
                anchors.fill: parent
                anchors.margins: -Math.round(rack.height * 0.016)
                radius: Math.round(rack.height * 0.012)
                color: rack.shellFoot
                border.width: 2
                border.color: rack.shellBorder
            }

        ListView {
            id: signs
            anchors.fill: parent
            clip: true
            model: ArcadeLibrary.systems
            currentIndex: rack.index
            spacing: Math.round(rack.height * 0.012)
            // Pull the selection toward the middle, but ApplyRange, never
            // StrictlyEnforceRange. Strict mode centres the current item
            // even when the whole rack already fits on screen, so selecting
            // the first machine scrolled three empty rows into view above it
            // and pushed the last two signs off the bottom. ApplyRange
            // honours the list's own bounds.
            preferredHighlightBegin: height / 2 - signHeight / 2
            preferredHighlightEnd: height / 2 + signHeight / 2
            highlightRangeMode: ListView.ApplyRange
            highlightMoveDuration: 220
            interactive: false

            readonly property int signHeight:
                Math.round(rack.height * 0.098)

            delegate: Item {
                id: sign
                required property var modelData
                required property int index

                width: signs.width
                height: signs.signHeight

                readonly property bool sel: sign.index === rack.index
                readonly property color ink:
                    ArcadeLibrary.inkFor(String(sign.modelData.id))
                readonly property var sty:
                    ArcadeLibrary.styleFor(String(sign.modelData.id))

                // The selected sign steps forward out of the rack, and
                // leans a little further on each kick.
                x: sign.sel
                    ? Math.round(signs.width * (0.045 + 0.018 * Beat.kick))
                    : 0
                Behavior on x { NumberAnimation { duration: Theme.durBase
                                                  easing.type: Easing.OutCubic } }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (rack.index === sign.index)
                            rack.openCurrent()
                        else
                            rack.index = sign.index
                    }
                }

                // Glow, tight to the sign. Real light falls off fast; a wide
                // soft blob is what reads as a sticker rather than a tube.
                Rectangle {
                    anchors.fill: signFace
                    anchors.margins: -Math.round(sign.height * 0.09)
                    radius: Math.round(sign.height * 0.22)
                    color: "transparent"
                    border.width: Math.round(sign.height * 0.09)
                    border.color: sign.ink
                    // Rides the bass when there is any, so the rack glows in
                    // time with the room.
                    opacity: sign.sel ? (0.24 + 0.34 * Beat.bass) : 0.0
                    Behavior on opacity {
                        NumberAnimation { duration: Theme.durQuick }
                    }
                }

                // The metal bracket the sign is bolted into.
                Rectangle {
                    anchors.fill: parent
                    radius: Math.round(sign.height * 0.16)
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: rack.metalTop }
                        GradientStop { position: 0.5; color: rack.metalMid }
                        GradientStop { position: 1.0; color: rack.metalFoot }
                    }
                    border.width: 1
                    border.color: rack.metalBorder
                }

                // The lit panel.
                Rectangle {
                    id: signFace
                    anchors.fill: parent
                    anchors.margins: Math.round(sign.height * 0.10)
                    radius: Math.round(sign.height * 0.11)
                    gradient: Gradient {
                        // An unlit sign is still a painted sign. The first
                        // pass took these down to Qt.darker(ink, 4.6), which
                        // drained the rack to six near-identical grey bars
                        // and threw away the per-machine colour the whole
                        // thing is built on. Unselected now reads as "lamp
                        // off", not "no sign".
                        GradientStop {
                            position: 0.0
                            color: sign.sel
                                ? Qt.lighter(sign.ink, 1.35)
                                : Qt.darker(sign.ink, 1.45)
                        }
                        GradientStop {
                            position: 0.52
                            color: sign.sel
                                ? sign.ink : Qt.darker(sign.ink, 1.85)
                        }
                        GradientStop {
                            position: 1.0
                            color: sign.sel
                                ? Qt.darker(sign.ink, 1.5)
                                : Qt.darker(sign.ink, 2.6)
                        }
                    }
                    border.width: sign.sel ? 2 : 1
                    border.color: sign.sel
                        ? Qt.lighter(sign.ink, 1.6)
                        : Qt.rgba(sign.ink.r, sign.ink.g, sign.ink.b, 0.30)
                    clip: true

                    // Bulbs around the edge, like a real marquee. Only on
                    // the lit sign -- on nine signs at once it would be
                    // noise.
                    // Bulbs around the edge, chasing the *actual* bar the
                    // music is in -- Beat.barPos is a tracked downbeat, not
                    // a decorative timer. This is the whole argument for
                    // this front-end existing: an EmulationStation theme is
                    // a static XML description and structurally cannot know
                    // what is playing. When nothing is playing they fall
                    // back to a slow idle chase so the sign is never dead.
                    Repeater {
                        model: sign.sel ? 14 : 0
                        Rectangle {
                            width: Math.round(sign.height * 0.052)
                            height: width
                            radius: width / 2
                            color: Beat.hot && Beat.locked && (index % 4) === Beat.barPos
                                ? rack.brightText : rack.bulbWarm
                            opacity: Beat.hot
                                ? (((index % 4) === Beat.barPos ? 0.55 : 0.12)
                                   + 0.45 * Beat.kick)
                                : 0.55 + 0.45 * Math.abs(
                                    Math.sin(sweep.phase * 2.2 + index * 0.8))
                            x: Math.round(
                                signFace.width * (0.035 + 0.93 * (index % 7) / 6)
                                - width / 2)
                            y: index < 7
                                ? Math.round(signFace.height * 0.14)
                                : Math.round(signFace.height * 0.86 - height)
                        }
                    }

                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        text: String(sign.modelData.name).toUpperCase()
                        color: sign.sel ? rack.brightText : rack.softText
                        // Each machine in its own lettering. Six signs in
                        // one typeface differing only in hue is a colour
                        // picker, not a rack.
                        font.family: sign.sty.f
                        font.italic: sign.sty.i
                        font.pixelSize: Math.round(
                            sign.height * 0.30 * sign.sty.k)
                        font.letterSpacing: sign.sty.s
                        style: sign.sel ? Text.Outline : Text.Normal
                        styleColor: Qt.darker(sign.ink, 2.2)
                        Behavior on color {
                            ColorAnimation { duration: Theme.durQuick }
                        }
                    }

                    // Sheen. One diagonal highlight is the cheapest honest
                    // cue that a surface is a surface.
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: Theme.px(parent.height * 0.44)
                        rotation: -3
                        opacity: sign.sel ? 0.28 : 0.10
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: ContentPalette.whiteA38 }
                            GradientStop { position: 1.0; color: ContentPalette.whiteA00 }
                        }
                    }
                }
            }
        }
        }
    }
    // ── the cabinet ─────────────────────────────────────────────────────
    //
    // A real cabinet, not a rounded rectangle with bands across it. The
    // first pass was the latter and it read as a phone standing on a shelf:
    // constant width top to bottom, every element the same corner radius,
    // no depth anywhere.
    //
    // What actually makes the silhouette recognisable, in order of how much
    // each one carries:
    //   - the marquee overhangs the body, and is lit from inside
    //   - the screen is sunk into a deep bezel, not printed on the front
    //   - the control panel juts toward you and is genuinely angled, done
    //     with an x-axis Rotation so it foreshortens rather than being a
    //     trapezoid drawn by hand
    //   - the body steps in below the panel, then out again at the kick
    //   - it sits on the floor, with a contact shadow and a reflection
    Item {
        id: cab
        visible: ArcadeLibrary.systems.length > 0
        anchors.right: parent.right
        anchors.rightMargin: Math.round(rack.width * 0.065)
        anchors.top: header.bottom
        anchors.topMargin: Math.round(rack.height * 0.030)
        anchors.bottom: hud.top
        anchors.bottomMargin: Math.round(rack.height * 0.020)
        width: Math.round(rack.width * 0.40)

        readonly property var sty:
            rack.current ? ArcadeLibrary.styleFor(String(rack.current.id))
                         : ({ f: "Righteous", s: 5, k: 1.0, i: false })

        // Availability, above the cabinet, the way the reference has it.
        Text {
            renderType: Theme.textCrisp
            id: avail
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            text: ArcadeLibrary.subtitleFor(rack.current).replace(
                      " GAMES", " GAMES AVAILABLE")
            color: rack.arcadeGold
            font.family: Theme.uiFont(Math.round(rack.height * 0.022))
            font.pixelSize: Math.round(rack.height * 0.022)
            font.letterSpacing: 5
        }

        Item {
            id: body
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: avail.bottom
            anchors.topMargin: Math.round(rack.height * 0.018)
            anchors.bottom: parent.bottom
            width: Math.min(parent.width, Math.round(parent.height * 0.62))

            readonly property int unit: Math.round(body.height / 100)
            readonly property color ink: rack.ink

            // Widths of each stage of the silhouette, as fractions of the
            // widest part. A cabinet is not one column.
            readonly property real wMarquee: 1.00
            readonly property real wNeck: 0.90
            readonly property real wPanel: 0.985
            readonly property real wBase: 0.86

            function px(f) { return Math.round(body.width * f) }

            // Contact shadow. Without this the cabinet floats.
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.px(-body.unit * 1.2)
                width: Theme.px(body.px(body.wBase * 1.12))
                height: Theme.px(body.unit * 3.2)
                radius: height / 2
                color: ContentPalette.black14
                opacity: 0.75
            }

            // Ambient bounce on the wall behind, in the machine's colour.
            Rectangle {
                anchors.centerIn: parent
                width: Theme.px(parent.width * 1.35)
                height: Theme.px(parent.height * 1.06)
                radius: width * 0.5
                opacity: 0.10 + 0.05 * Beat.kick
                gradient: Gradient {
                    GradientStop {
                        position: 0.0
                        color: Qt.rgba(body.ink.r, body.ink.g, body.ink.b, 0.55)
                    }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                width: parent.width
                spacing: 0

                // ── marquee ──────────────────────────────────────────────
                // Overhangs the neck below it and is lit from inside, which
                // is the single most recognisable thing about a cabinet.
                Item {
                    id: marquee
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: body.px(body.wMarquee)
                    height: Math.round(body.height * 0.125)

                    // Spill onto the wall above.
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: Theme.px(-body.unit * 2.2)
                        radius: body.unit * 2
                        color: "transparent"
                        border.width: Theme.strokeW(body.unit * 2.2)
                        border.color: body.ink
                        opacity: 0.28 + 0.10 * Beat.kick
                    }

                    // The hood the marquee sits in.
                    Rectangle {
                        anchors.fill: parent
                        radius: body.unit
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: rack.shellTop }
                            GradientStop { position: 0.18; color: rack.shellMid }
                            GradientStop { position: 1.0; color: rack.shellFoot }
                        }
                        border.width: 1
                        border.color: rack.metalBorder
                    }

                    // The lit panel.
                    Rectangle {
                        id: marqueeFace
                        anchors.fill: parent
                        anchors.margins: Theme.px(body.unit * 0.9)
                        radius: body.unit * 0.7
                        gradient: Gradient {
                            GradientStop {
                                position: 0.0
                                color: Qt.lighter(body.ink, 1.45)
                            }
                            GradientStop { position: 0.5; color: body.ink }
                            GradientStop {
                                position: 1.0; color: Qt.darker(body.ink, 1.7)
                            }
                        }
                        border.width: 1
                        border.color: Qt.lighter(body.ink, 1.8)
                        clip: true

                        Text {
                            renderType: Theme.textCrisp
                            anchors.centerIn: parent
                            text: rack.current
                                ? String(rack.current.name).toUpperCase() : ""
                            color: rack.brightText
                            font.family: cab.sty.f
                            font.italic: cab.sty.i
                            font.pixelSize: Math.round(
                                parent.height * 0.40 * cab.sty.k)
                            font.letterSpacing: cab.sty.s
                            style: Text.Outline
                            styleColor: Qt.darker(body.ink, 2.8)
                        }

                        // Fluorescent tube wash across the top of the panel.
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            height: Theme.px(parent.height * 0.5)
                            opacity: 0.34
                            gradient: Gradient {
                                GradientStop {
                                    position: 0.0; color: ContentPalette.whiteA4D
                                }
                                GradientStop {
                                    position: 1.0; color: ContentPalette.whiteA00
                                }
                            }
                        }
                    }
                }

                // ── neck and screen ──────────────────────────────────────
                Item {
                    id: neck
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: body.px(body.wNeck)
                    height: Math.round(body.height * 0.455)

                    // The cabinet's own sides, stepped in from the marquee.
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: rack.shellBorder }
                            GradientStop { position: 0.10; color: rack.neckSideMid }
                            GradientStop { position: 0.90; color: rack.neckSideLow }
                            GradientStop { position: 1.0; color: rack.neckSideFoot }
                        }
                    }

                    // Side art, a stripe of the machine's colour down each
                    // flank -- real cabinets are covered in it, and it is
                    // what stops the sides reading as bare chipboard.
                    Repeater {
                        model: 2
                        Rectangle {
                            width: Theme.px(body.unit * 1.6)
                            height: parent.height
                            x: Theme.px(index === 0
                                ? body.unit * 1.2
                                : parent.width - body.unit * 2.8)
                            gradient: Gradient {
                                GradientStop {
                                    position: 0.0
                                    color: Qt.rgba(body.ink.r, body.ink.g,
                                                   body.ink.b, 0.55)
                                }
                                GradientStop {
                                    position: 1.0
                                    color: Qt.rgba(body.ink.r, body.ink.g,
                                                   body.ink.b, 0.05)
                                }
                            }
                        }
                    }

                    // The bezel. Deep, dark, and inset -- the screen is a
                    // hole in the cabinet, not a picture on its face.
                    Rectangle {
                        id: bezel
                        anchors.centerIn: parent
                        width: parent.width - body.unit * 9
                        height: parent.height - body.unit * 7
                        radius: body.unit * 0.8
                        color: Theme.lookMagma ? Theme.void_ : ContentPalette.black11
                        border.width: Theme.strokeW(body.unit * 1.5)
                        border.color: Theme.lookMagma ? Theme.lookWidgetBorder : ContentPalette.violetNight8
                        clip: true

                        // Two images crossfading, so changing machine does
                        // not flash black between them.
                        Image {
                            id: shotA
                            anchors.fill: parent
                            anchors.margins: Theme.px(body.unit * 0.8)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            opacity: 0
                            Behavior on opacity {
                                NumberAnimation { duration: 280 }
                            }
                        }

                        Image {
                            id: shotB
                            anchors.fill: parent
                            anchors.margins: Theme.px(body.unit * 0.8)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            opacity: 0
                            Behavior on opacity {
                                NumberAnimation { duration: 280 }
                            }
                        }

                        QtObject {
                            id: shot
                            property bool useA: true
                        }

                        Connections {
                            target: rack
                            function onCurrentChanged() { screenSwap.run() }
                        }

                        QtObject {
                            id: screenSwap
                            function run() {
                                if (!rack.current)
                                    return
                                var src = ArcadeLibrary.sceneFor(
                                            String(rack.current.id))
                                if (shot.useA) {
                                    shotB.source = src
                                    shotB.opacity = 1
                                    shotA.opacity = 0
                                } else {
                                    shotA.source = src
                                    shotA.opacity = 1
                                    shotB.opacity = 0
                                }
                                shot.useA = !shot.useA
                            }
                        }

                        // The machine's name on its own screen, in its own
                        // lettering. The pack's bg.jpg is scenery, and is
                        // deliberately near-empty in the middle because in
                        // EmulationStation a game list sits on top of it --
                        // on a bare cabinet screen that reads as a machine
                        // that failed to switch on.
                        Column {
                            anchors.centerIn: parent
                            spacing: Theme.px(body.unit * 1.5)

                            Text {
                                renderType: Theme.textCrisp
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: rack.current
                                    ? String(rack.current.name).toUpperCase()
                                    : ""
                                color: rack.brightText
                                font.family: cab.sty.f
                                font.italic: cab.sty.i
                                font.pixelSize: Math.round(
                                    bezel.height * 0.17 * cab.sty.k)
                                font.letterSpacing: cab.sty.s + 2
                                style: Text.Outline
                                styleColor: Qt.darker(body.ink, 3.0)
                            }

                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Theme.px(bezel.width * 0.42)
                                height: Theme.px(Math.max(2, body.unit * 0.5))
                                radius: height / 2
                                color: body.ink
                            }

                            Text {
                                renderType: Theme.textCrisp
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: qsTr("PRESS ENTER TO PLAY")
                                color: Qt.lighter(body.ink, 1.5)
                                font.family: Theme.uiFont(Math.round(bezel.height * 0.055))
                                font.pixelSize: Math.round(bezel.height * 0.055)
                                font.letterSpacing: 4
                                opacity: 0.55 + 0.45 * Math.abs(
                                    Math.sin(sweep.phase * 1.6))
                            }
                        }

                        // Scanlines and a curved-glass vignette. A flat
                        // bright rectangle does not read as a CRT.
                        Image {
                            anchors.fill: parent
                            source: Qt.resolvedUrl("floor-art/scanline.png")
                            fillMode: Image.Tile
                            // The CRT's own shimmer tracks the top end, so
                            // cymbals and chip noise show up on the glass.
                            opacity: 0.26 + 0.14 * Beat.air
                            smooth: false
                        }

                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: ContentPalette.blackA7A }
                                GradientStop { position: 0.30; color: ContentPalette.blackA00 }
                                GradientStop { position: 0.72; color: ContentPalette.blackA00 }
                                GradientStop { position: 1.0; color: ContentPalette.blackA96 }
                            }
                        }

                        // Glass. One diagonal highlight is the cheapest
                        // honest cue that there is something in front of the
                        // picture.
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            height: Theme.px(parent.height * 0.40)
                            rotation: -4
                            opacity: 0.13
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: ContentPalette.whiteA4D }
                                GradientStop { position: 1.0; color: ContentPalette.whiteA00 }
                            }
                        }
                    }
                }

                // ── control panel ────────────────────────────────────────
                // Genuinely rotated about the x axis rather than drawn as a
                // trapezoid, so the pad on it foreshortens with the surface
                // and the whole thing reads as a plane leaning toward you.
                Item {
                    id: panelBox
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: body.px(body.wPanel)
                    // Only as tall as the panel actually paints. Rotating
                    // about x foreshortens it to height*cos(angle), so
                    // reserving the untilted height left an empty band
                    // between the screen and the controls.
                    height: Math.round(body.height * 0.150 * panelBox.squash)

                    readonly property real tilt: 52
                    readonly property real squash:
                        Math.cos(panelBox.tilt * Math.PI / 180)

                    Item {
                        id: panel
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: Math.round(parent.height / panelBox.squash)
                        transform: Rotation {
                            origin.x: panel.width / 2
                            origin.y: panel.height
                            axis { x: 1; y: 0; z: 0 }
                            angle: panelBox.tilt
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: body.unit * 0.8
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: rack.metalBorder }
                                GradientStop { position: 0.35; color: rack.shellBorder }
                                GradientStop { position: 1.0; color: rack.panelFoot }
                            }
                            border.width: 1
                            border.color: Qt.rgba(body.ink.r, body.ink.g,
                                                  body.ink.b, 0.40)
                        }

                        Image {
                            id: pad
                            anchors.centerIn: parent
                            width: Theme.px(parent.width * 0.60)
                            height: Theme.px(parent.height * 0.92)
                            source: rack.current
                                ? ArcadeLibrary.padFor(String(rack.current.id))
                                : ""
                            fillMode: Image.PreserveAspectFit
                            // SVG rasterises at its declared size, so it has
                            // to be told the pixel size it will actually be
                            // drawn at or it comes out soft on a 4K panel.
                            sourceSize.width: Math.round(parent.width * 0.60)
                            asynchronous: true
                            // Drawn by the MultiEffect below, not directly.
                            visible: false
                        }

                        // MultiEffect colourises while keeping the
                        // silhouette's alpha, which a Rectangle over a
                        // ShaderEffectSource does not -- that just paints a
                        // filled box.
                        MultiEffect {
                            anchors.fill: pad
                            source: pad
                            colorization: 1.0
                            colorizationColor: Qt.lighter(body.ink, 1.25)
                            opacity: 0.92
                        }
                    }

                    // The lip of the panel, catching light from the screen
                    // above. This is the edge that sells the angle.
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: Theme.px(body.unit * 1.4)
                        radius: height / 2
                        gradient: Gradient {
                            GradientStop {
                                position: 0.0
                                color: Qt.lighter(body.ink, 1.3)
                            }
                            GradientStop { position: 1.0; color: rack.lipFoot }
                        }
                        opacity: 0.65
                    }
                }

                // ── body and kick plate ──────────────────────────────────
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: body.px(body.wBase)
                    height: Math.round(body.height * 0.245)

                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: rack.bodyTop }
                            GradientStop { position: 0.12; color: rack.bodyMid }
                            GradientStop { position: 0.88; color: rack.bodyLow }
                            GradientStop { position: 1.0; color: rack.bodyFoot }
                        }
                    }

                    // Coin door.
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.topMargin: body.unit * 2
                        width: Theme.px(parent.width * 0.52)
                        height: Theme.px(parent.height * 0.44)
                        radius: body.unit * 0.6
                        color: rack.coinDoor
                        border.width: 1
                        border.color: rack.deepPanelBorder

                        Row {
                            anchors.centerIn: parent
                            spacing: body.unit * 4
                            Repeater {
                                model: 2
                                Rectangle {
                                    width: body.unit * 4
                                    height: Theme.px(body.unit * 1.1)
                                    radius: height / 2
                                    color: Qt.rgba(body.ink.r, body.ink.g,
                                                   body.ink.b, 0.55)
                                }
                            }
                        }

                        Text {
                            renderType: Theme.textCrisp
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: body.unit
                            text: qsTr("INSERT COIN")
                            color: rack.coinText
                            font.family: Theme.uiFont(Math.round(body.height * 0.021))
                            font.pixelSize: Math.round(body.height * 0.021)
                            font.letterSpacing: 3
                        }
                    }

                    // Kick plate, stepped back under the machine.
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        width: Theme.px(parent.width * 0.94)
                        height: Theme.px(parent.height * 0.26)
                        color: Theme.lookMagma ? Theme.void_ : ContentPalette.black9
                        border.width: 1
                        border.color: Theme.lookMagma ? Theme.lookWidgetBorder : ContentPalette.violetDustyDark7

                        Text {
                            renderType: Theme.textCrisp
                            anchors.centerIn: parent
                            text: "NYXUS SUXYN"
                            color: rack.markText
                            font.family: Theme.uiFont(Math.round(body.height * 0.020))
                            font.pixelSize: Math.round(body.height * 0.020)
                            font.letterSpacing: 5
                        }
                    }
                }
            }
        }
    }

    // ── loading / empty ─────────────────────────────────────────────────
    Text {
        renderType: Theme.textCrisp
        anchors.centerIn: parent
        visible: ArcadeLibrary.systems.length === 0
        text: ArcadeLibrary.loaded
            ? (ArcadeLibrary.error || qsTr("NO MACHINES FOUND"))
            : qsTr("READING THE LIBRARY…")
        color: rack.arcadeGold
        font.family: Theme.uiFont(Math.round(rack.height * 0.026))
        font.pixelSize: Math.round(rack.height * 0.026)
        font.letterSpacing: 6
    }

    // ── hud ─────────────────────────────────────────────────────────────
    Item {
        id: hud
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Math.round(rack.height * 0.030)
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width
        height: Math.round(rack.height * 0.120)

        Text {
            renderType: Theme.textCrisp
            id: counter
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            text: String(ArcadeLibrary.totalGames).replace(
                      /\B(?=(\d{3})+(?!\d))/g, ",")
                  + qsTr(" GAMES") + "  ·  "
                  + ArcadeLibrary.systems.length + qsTr(" SYSTEMS")
            color: rack.arcadeGold
            font.family: Theme.uiFont(Math.round(rack.height * 0.026))
            font.pixelSize: Math.round(rack.height * 0.026)
            font.letterSpacing: 6
            visible: ArcadeLibrary.systems.length > 0
        }

        // Proof, on screen, that the room is reacting to real audio rather
        // than to a sine wave. If this says LISTENING and the bulbs are
        // chasing, that is the machine's own audio bus driving the scene --
        // which is the one thing a Batocera theme cannot do at all.
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: counter.bottom
            anchors.topMargin: Math.round(rack.height * 0.006)
            spacing: Math.round(rack.width * 0.008)
            visible: ArcadeLibrary.systems.length > 0 && !ArcadeLibrary.stale

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.round(rack.height * 0.010)
                height: width
                radius: width / 2
                color: Beat.hot ? rack.listenDotHot : rack.markText
                opacity: Beat.hot ? (0.45 + 0.55 * Beat.kick) : 1.0
            }

            Text {
                renderType: Theme.textCrisp
                text: Beat.hot
                    ? (Beat.locked
                        ? qsTr("LISTENING · ") + Math.round(Beat.bpm)
                          + qsTr(" BPM")
                        : qsTr("LISTENING"))
                    : qsTr("SILENT")
                color: Beat.hot ? rack.listenTextHot : rack.listenTextIdle
                font.family: Theme.uiFont(Math.round(rack.height * 0.016))
                font.pixelSize: Math.round(rack.height * 0.016)
                font.letterSpacing: 4
            }
        }

        // Stale counts are presented as stale. The alternative is showing a
        // cached number as though it were current, which is the same class
        // of lie as saying EMPTY for a system that merely timed out.
        Text {
            renderType: Theme.textCrisp
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: counter.bottom
            anchors.topMargin: Math.round(rack.height * 0.004)
            visible: ArcadeLibrary.stale && !ArcadeLibrary.loaded
            text: qsTr("LAST KNOWN · RECOUNTING…")
            color: rack.dimText
            font.family: Theme.uiFont(Math.round(rack.height * 0.016))
            font.pixelSize: Math.round(rack.height * 0.016)
            font.letterSpacing: 4
        }

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: counter.bottom
            anchors.topMargin: Math.round(rack.height * 0.034)
            width: bar.width + Math.round(rack.width * 0.05)
            height: Math.round(rack.height * 0.040)
            radius: height / 2
            color: rack.deepPanel
            border.width: 1
            border.color: rack.deepPanelBorder

            Row {
                id: bar
                anchors.centerIn: parent
                spacing: Math.round(rack.width * 0.022)

                Repeater {
                    model: [
                        { k: "↑ ↓", v: qsTr("MACHINE") },
                        { k: "ENTER", v: qsTr("OPEN") },
                        { k: "M", v: rack.muted ? qsTr("SOUND ON")
                                                : qsTr("MUTE") },
                        { k: "ESC", v: qsTr("BACK") }
                    ]
                    Row {
                        spacing: Math.round(rack.width * 0.005)
                        Text {
                            renderType: Theme.textCrisp
                            text: modelData.k
                            color: rack.dimText
                            font.family: Theme.uiFont(Math.round(rack.height * 0.020))
                            font.pixelSize: Math.round(rack.height * 0.020)
                            font.letterSpacing: 3
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: modelData.v
                            color: rack.shortcutValueText
                            font.family: Theme.uiFont(Math.round(rack.height * 0.020))
                            font.pixelSize: Math.round(rack.height * 0.020)
                            font.letterSpacing: 5
                        }
                    }
                }
            }
        }
    }

    Component.onCompleted: {
        if (ArcadeLibrary.loaded)
            screenSwap.run()
    }

    Connections {
        target: ArcadeLibrary
        function onLoadedChanged() {
            if (ArcadeLibrary.loaded)
                screenSwap.run()
        }
    }
}
