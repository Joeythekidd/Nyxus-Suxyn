// Now Playing -- the player page.
//
// Cover mode puts the visualiser directly under the art; vinyl mode swaps the
// art for a turning record. Both sit on a blurred blow-up of the cover, which
// is why the page takes its colour from whatever is playing.

import QtQuick
import QtQuick.Effects
import Nyxus.Media
import Nyxus.UI

Item {
    id: root

    // Our own playback, queue, shuffle and repeat come straight from the
    // Playback singleton; `track` is still passed in because an external
    // player can stand in for it.
    property var track: null
    property bool loved: false
    property string presentation: "cover"      // cover | vinyl
    property string sidePanel: "queue"         // queue | lyrics

    // ── audio that is not ours ───────────────────────────────────────────
    // A browser tab is still "now playing" to the person looking at this
    // page. Showing a blank slate while music is audible was the whole of
    // the owner's "it isn't showing what I'm playing" report.
    property bool external: false
    property string sourceName: ""
    property real extPosition: 0
    property real extDuration: 0
    property bool extPlaying: false

    signal requestPlayPause()
    signal requestNext()
    signal requestPrev()
    signal toggleLove()
    readonly property bool queueDragging: nowQueue.dragging      // read by the test driver
    signal saveQueue()
    signal queueMenu(var entry, real x, real y)
    signal sleepMenu(real x, real y)
    signal speedMenu(real x, real y)

    readonly property bool playing: root.external ? root.extPlaying : Playback.playing
    readonly property real pos: root.external ? root.extPosition : Playback.position
    readonly property real dur: root.external ? root.extDuration : Playback.duration
    readonly property bool hasMedia: root.external || root.track !== null
    readonly property string artPath: track ? track.art : ""

    function _url(p) {
        if (!p || p.length === 0) return "";
        if (p.indexOf("file:") === 0 || p.indexOf("http") === 0) return p;
        return "file://" + p;
    }

    function clock(sec) {
        if (!sec || sec < 0 || isNaN(sec)) return "0:00";
        const m = Math.floor(sec / 60);
        const s = Math.floor(sec % 60);
        return m + ":" + (s < 10 ? "0" : "") + s;
    }

    // Facts about the thing that is actually playing, and nothing else. An
    // external player exposes no file on disk, so it contributes only what it
    // genuinely knows -- the strip gets shorter rather than being padded with
    // invented detail.
    readonly property var details: {
        var d = [];
        if (!root.hasMedia) return d;
        if (!root.external && root.track) {
            var p = root.track.path || "";
            var dot = p.lastIndexOf(".");
            if (dot > 0 && dot < p.length - 1)
                d.push(p.slice(dot + 1).toUpperCase());
        }
        if (root.dur > 0) d.push(root.clock(root.dur / 1000));
        if (!root.external && root.track && root.track.kept) d.push("KEPT");
        if (!root.external && root.loved) d.push("LOVED");
        if (!root.external && root.track && root.track.plays > 0)
            d.push(root.track.plays + (root.track.plays === 1 ? " PLAY" : " PLAYS"));
        return d;
    }

    // ── backdrop ─────────────────────────────────────────────────────────
    //
    // A blown-up cover blurred behind the card. The failure mode this guards
    // against: a cover with a bright area (a sky, a white sleeve) blurs into
    // a pale grey cloud, and because the card is only faint glass that cloud
    // shows straight through the empty right-hand side as a dirty smudge.
    // So the blow-up is pushed down in brightness and tinted toward the look
    // before the scrim goes over it -- it should read as coloured depth, not
    // as a recognisable photo lying behind the text.
    Image {
        id: bgSrc
        anchors.fill: parent
        source: root._url(root.artPath)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        visible: false
    }

    MultiEffect {
        anchors.fill: parent
        source: bgSrc
        blurEnabled: true
        blur: 1.0
        blurMax: 64
        saturation: 0.2
        brightness: -0.32
        contrast: -0.18
        colorization: 0.55
        colorizationColor: Theme.accent
        visible: bgSrc.status === Image.Ready
    }

    Rectangle {
        id: scrim
        anchors.fill: parent
        readonly property color base: Theme.look("#0a0706")
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(scrim.base.r, scrim.base.g, scrim.base.b, 0.88) }
            GradientStop { position: 1.0; color: Qt.rgba(scrim.base.r, scrim.base.g, scrim.base.b, 0.96) }
        }
    }

    // ── empty state ──────────────────────────────────────────────────────
    Column {
        anchors.centerIn: parent
        spacing: 8
        visible: !root.hasMedia
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Nothing playing"
            color: Theme.soften(Theme.accent, 0.55)
            font.family: Theme.fUiTitle
            font.pixelSize: 20
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Pick a track from your library"
            color: Theme.soften(Theme.accent, 0.3)
            font.family: Theme.fUiTitle
            font.pixelSize: 12
        }
    }

    // ── player card + upcoming list ──────────────────────────────────────
    Item {
        anchors.fill: parent
        anchors.margins: 18
        visible: root.hasMedia

        Item {
            id: playerSide
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: queueSide.visible ? queueSide.left : parent.right
            anchors.rightMargin: queueSide.visible ? 14 : 0

        // presentation toggle
        Row {
            id: modeRow
            anchors.top: parent.top
            // Lifted clear of the card. The card is centred in this Item and
            // its height was `parent.height - 54`, which put its top edge at
            // local y 27 -- one pixel INTO the 28px-tall toggle row. Raising
            // the row and offsetting the card opens a real 14px channel.
            anchors.topMargin: -14
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 4
            z: 3

            Repeater {
                model: [ { k: "cover", l: "Cover" }, { k: "vinyl", l: "Vinyl" } ]
                Rectangle {
                    id: modeChip
                    required property var modelData
                    readonly property bool active: root.presentation === modelData.k
                    width: modeLbl.width + 26
                    height: 28
                    radius: 14
                    color: active ? Theme.soften(Theme.accent, 0.22) : Qt.rgba(1, 1, 1, 0.06)
                    border.width: 1
                    border.color: active ? Theme.soften(Theme.accent, 0.45) : "transparent"
                    Text {
                        id: modeLbl
                        anchors.centerIn: parent
                        text: modeChip.modelData.l
                        color: modeChip.active ? Theme.white : Theme.look("#b9a49e")
                        font.family: Theme.fUiTitle
                        font.pixelSize: 11
                    }
                    TapHandler { onTapped: root.presentation = modeChip.modelData.k }
                }
            }
        }

        // ── the glass card ───────────────────────────────────────────────
        //
        // The card carries its own dark base rather than being a 5% white
        // film. At 5% the blurred cover behind it was effectively the card's
        // background, so the right-hand side -- which has no art over it --
        // picked up whatever the cover happened to be and washed out grey.
        // A base with real opacity means every surface on this page sits on
        // the same tone, and the blur reads as depth behind it.
        Rectangle {
            id: card
            readonly property color glass: Theme.look("#130d0c")
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 14
            // Caps raised from 900x470. The old ceiling left a small card
            // marooned in the middle of a maximised window with a wide band of
            // empty backdrop around it; the cover is square, so extra height
            // is what actually buys a bigger sleeve.
            width: Math.min(parent.width, 1180)
            height: Math.min(parent.height - 28, 600)
            radius: 26
            color: Qt.rgba(glass.r, glass.g, glass.b, 0.74)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.1)

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: parent.radius - 1
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.05) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                }
            }

            // ── left: art or vinyl, visualiser underneath ────────────────
            //
            // The art is SQUARE. Sleeve scans are square, so the stage is sized
            // from the space left after the visualiser rather than stretching
            // the cover to fill the card.
            Item {
                id: stage
                readonly property int vizHeight: 66
                // The gutter between the cover and the metadata column.
                readonly property int gutter: 40
                // Clamped by WIDTH as well as height. Derived from height
                // alone, a tall-but-narrow card grew a square cover wider
                // than the half it had to live in, and the sleeve ran
                // straight into the title and the seek bar.
                readonly property int artSize: Math.max(120, Math.min(
                    card.height - 60 - vizHeight - 10,
                    Math.round(card.width * 0.46)))

                x: 30
                y: 30
                width: artSize
                height: card.height - 60

                MediaArt {
                    id: cover
                    anchors.top: parent.top
                    width: stage.artSize
                    height: stage.artSize
                    art: root.artPath
                    seed: root.track ? root.track.album : ""
                    radius: 18
                    glow: root.playing
                    visible: root.presentation === "cover"
                }

                VinylDisc {
                    anchors.top: parent.top
                    width: stage.artSize
                    height: stage.artSize
                    art: root.artPath
                    seed: root.track ? root.track.album : ""
                    spinning: root.playing
                    visible: root.presentation === "vinyl"
                }

                // The visualiser the owner asked for: directly beneath the art.
                MediaViz {
                    anchors.bottom: parent.bottom
                    width: stage.artSize
                    height: stage.vizHeight
                    mode: "bars"
                    barCount: 40
                    intensity: 1.0
                    tint: Theme.accent
                }
            }

            // ── right: metadata + actions ────────────────────────────────
            Item {
                x: stage.x + stage.width + stage.gutter
                y: 34
                width: card.width - x - 30
                height: card.height - 68

                Column {
                    id: meta
                    width: parent.width - 52
                    spacing: 9
                    // Centred in the space above the seek bar. Left at the top
                    // it stranded ~140 px of empty card between the artist and
                    // the scrubber, which is the hole that made this column
                    // look unfinished next to the square cover.
                    y: Math.max(0, (seekCol.y - height) / 2)

                    Text {
                        text: "NOW PLAYING"
                        color: Theme.soften(Theme.accent, 0.6)
                        font.family: Theme.fUiTitle
                        font.pixelSize: 10
                        font.letterSpacing: 2.6
                        font.weight: Font.DemiBold
                    }

                    Text {
                        width: parent.width
                        text: root.track ? root.track.title : ""
                        color: Theme.white
                        font.family: Theme.fUiTitle
                        font.pixelSize: 31
                        font.weight: Font.DemiBold
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        text: root.track ? root.track.artist : ""
                        color: Theme.soften(Theme.accent, 0.85)
                        font.family: Theme.fUiTitle
                        font.pixelSize: 15
                        elide: Text.ElideRight
                    }

                    Row {
                        width: parent.width
                        spacing: 9

                        Text {
                            text: root.track
                                  ? root.track.album
                                    + (root.track.genre && root.track.genre !== ""
                                       ? "  \u00b7  " + root.track.genre : "")
                                  : ""
                            color: Qt.rgba(1, 1, 1, 0.42)
                            font.family: Theme.fUiTitle
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }

                        // Names the app the sound is actually coming from, so
                        // this page is never quietly reporting someone else's
                        // track as if it were the library's.
                        Rectangle {
                            visible: root.external && root.sourceName !== ""
                            anchors.verticalCenter: parent.verticalCenter
                            width: srcTag.width + 14
                            height: 18
                            radius: 9
                            color: Qt.rgba(1, 1, 1, 0.06)
                            border.width: 1
                            border.color: Theme.soften(Theme.accent, 0.4)
                            Text {
                                id: srcTag
                                anchors.centerIn: parent
                                text: root.sourceName
                                color: Theme.soften(Theme.accent, 0.9)
                                font.family: Theme.fUiTitle
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.8
                            }
                        }
                    }

                    // ── detail strip ─────────────────────────────────────
                    Row {
                        width: parent.width
                        spacing: 7
                        visible: root.details.length > 0

                        Repeater {
                            model: root.details
                            Rectangle {
                                id: dChip
                                required property string modelData
                                width: dTxt.width + 16
                                height: 20
                                radius: 6
                                color: Qt.rgba(1, 1, 1, 0.05)
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.09)
                                Text {
                                    id: dTxt
                                    anchors.centerIn: parent
                                    text: dChip.modelData
                                    color: Qt.rgba(1, 1, 1, 0.5)
                                    font.family: Theme.fUiTitle
                                    font.pixelSize: 10
                                    font.letterSpacing: 0.7
                                }
                            }
                        }
                    }

                }

                Column {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    spacing: 10

                    Rectangle {
                        width: 36
                        height: 36
                        radius: 18
                        color: root.loved ? Theme.soften(Theme.accent, 0.28)
                                          : (loveActHov.hovered ? Qt.rgba(1, 1, 1, 0.14)
                                                                : Qt.rgba(1, 1, 1, 0.07))
                        visible: !root.external && root.track
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Text {
                            anchors.centerIn: parent
                            text: root.loved ? "\u2665" : "\u2661"
                            color: root.loved ? Theme.accent : Theme.soften(Theme.accent, 0.85)
                            font.pixelSize: 16
                        }
                        HoverHandler { id: loveActHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: root.toggleLove() }
                    }

                    // Sleep timer: minutes left while it runs.
                    Rectangle {
                        id: npSleep
                        width: 36
                        height: 36
                        radius: 18
                        visible: !root.external && root.track
                        color: Playback.sleepActive ? Theme.soften(Theme.accent, 0.28)
                               : (npSleepHov.hovered ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07))
                        Text {
                            anchors.centerIn: parent
                            text: Playback.sleepActive && !Playback.sleepEndOfTrack
                                  ? Math.ceil(Playback.sleepRemaining / 60) + "m" : "\u263e"
                            color: Playback.sleepActive ? Theme.accent : Theme.soften(Theme.accent, 0.85)
                            font.family: Theme.fUiTitle
                            font.pixelSize: Playback.sleepActive && !Playback.sleepEndOfTrack ? 11 : 15
                            font.weight: Font.DemiBold
                        }
                        HoverHandler { id: npSleepHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            onTapped: {
                                const g = npSleep.mapToItem(root, 0, npSleep.height + 4);
                                root.sleepMenu(g.x - 190, g.y);
                            }
                        }
                    }

                    // Playback speed.
                    Rectangle {
                        id: npSpeed
                        width: 36
                        height: 36
                        radius: 18
                        visible: !root.external && root.track
                        readonly property bool off: Math.abs(Playback.rate - 1.0) > 0.01
                        color: off ? Theme.soften(Theme.accent, 0.28)
                               : (npSpeedHov.hovered ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07))
                        Text {
                            anchors.centerIn: parent
                            text: Playback.rate.toFixed(Playback.rate % 1 === 0 ? 0 : 2).replace(/0$/, "") + "\u00d7"
                            color: npSpeed.off ? Theme.accent : Theme.soften(Theme.accent, 0.85)
                            font.family: Theme.fUiTitle
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                        HoverHandler { id: npSpeedHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            onTapped: {
                                const g = npSpeed.mapToItem(root, 0, npSpeed.height + 4);
                                root.speedMenu(g.x - 190, g.y);
                            }
                        }
                    }
                }

                // ── seek ─────────────────────────────────────────────────
                Column {
                    id: seekCol
                    anchors.bottom: transport.top
                    anchors.bottomMargin: 20
                    width: parent.width
                    spacing: 7

                    Rectangle {
                        id: seekBar
                        width: parent.width
                        height: 5
                        radius: 3
                        color: Qt.rgba(1, 1, 1, 0.13)

                        readonly property real frac: npDrag.active ? npDrag.frac
                            : (root.dur > 0 ? Math.min(1, root.pos / root.dur) : 0)

                        Rectangle {
                            id: seekFill
                            width: seekBar.width * seekBar.frac
                            height: parent.height
                            radius: 3
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: Theme.soften(Theme.accent, 0.75) }
                                GradientStop { position: 1.0; color: Theme.accent }
                            }
                        }

                        Rectangle {
                            x: seekFill.width - width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            width: npDrag.active ? 16 : 13
                            height: width
                            radius: width / 2
                            color: Theme.white
                            border.width: 2
                            border.color: Theme.accent
                        }

                        // Taller than the 5px bar so it can actually be hit.
                        // Scrubbing an external player needs its track id and
                        // is not reliably supported, so it stays on ours.
                        Item {
                            id: npSeekHit
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: 22
                            enabled: !root.external
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                onTapped: function (pt) {
                                    Playback.setPosition(Playback.duration
                                        * Math.max(0, Math.min(1, pt.position.x / npSeekHit.width)));
                                }
                            }
                            DragHandler {
                                id: npDrag
                                target: null
                                yAxis.enabled: false
                                property real frac: 0
                                onCentroidChanged: if (active) frac = Math.max(0, Math.min(1, centroid.position.x / npSeekHit.width))
                                onActiveChanged: if (!active) Playback.setPosition(Playback.duration * frac)
                            }
                        }
                    }

                    Item {
                        width: parent.width
                        height: 14
                        Text {
                            text: root.clock((npDrag.active ? npDrag.frac * root.dur : root.pos) / 1000)
                            color: Qt.rgba(1, 1, 1, 0.5)
                            font.family: Theme.fUiTitle
                            font.pixelSize: 10
                        }
                        // Remaining, so "how long is left" needs no arithmetic.
                        Text {
                            anchors.right: parent.right
                            text: "-" + root.clock(Math.max(0, root.dur - (npDrag.active ? npDrag.frac * root.dur : root.pos)) / 1000)
                                  + "  \u00b7  " + root.clock(root.dur / 1000)
                            color: Qt.rgba(1, 1, 1, 0.5)
                            font.family: Theme.fUiTitle
                            font.pixelSize: 10
                        }
                    }
                }

                // ── transport ──────────────────────────────────────────
                Row {
                    id: transport
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    // Narrow card: drop the Shuffle/Repeat words (icons stay) so the row
                    // never spills left over the visualiser under the cover.
                    readonly property bool compact: parent.width < 400
                    spacing: compact ? 8 : 16
                    // Still wider than the column on the narrowest cards: scale down to fit.
                    scale: Math.min(1, parent.width / Math.max(1, implicitWidth))

                    // Shuffle MODE for the queue. Lit while on.
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: shuffleLbl.width + 36
                        height: 34
                        radius: 17
                        opacity: root.external ? 0.35 : 1
                        color: Playback.shuffle ? Theme.soften(Theme.accent, 0.25)
                                                : (npShufHov.hovered ? Qt.rgba(1, 1, 1, 0.12)
                                                                     : Qt.rgba(1, 1, 1, 0.06))
                        border.width: Playback.shuffle ? 1 : 0
                        border.color: Theme.soften(Theme.accent, 0.5)
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Row {
                            id: shuffleLbl
                            anchors.centerIn: parent
                            spacing: 7
                            Text {
                                text: "\u21c4"
                                color: Playback.shuffle ? Theme.accent : Qt.rgba(1, 1, 1, 0.7)
                                font.pixelSize: 14
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                visible: !transport.compact
                                text: "Shuffle"
                                color: Playback.shuffle ? Theme.white : Qt.rgba(1, 1, 1, 0.7)
                                font.family: Theme.fUiTitle
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.6
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                        HoverHandler { id: npShufHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { enabled: !root.external; onTapped: Playback.toggleShuffle() }
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 42; height: 42; radius: 21
                        color: prevHov.hovered ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07)
                        Text {
                            anchors.centerIn: parent
                            text: "\u25c0\u25c0"
                            color: Theme.white
                            font.pixelSize: 11
                        }
                        HoverHandler { id: prevHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: root.requestPrev() }
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 58; height: 58; radius: 29
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: Theme.soften(Theme.accent, 0.95) }
                            GradientStop { position: 1.0; color: Qt.darker(Theme.accent, 1.5) }
                        }
                        Text {
                            anchors.centerIn: parent
                            text: root.playing ? "\u275a\u275a" : "\u25b6"
                            color: Theme.look("#1a0f0c")
                            font.pixelSize: root.playing ? 17 : 19
                            font.weight: Font.Bold
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: root.requestPlayPause() }
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 42; height: 42; radius: 21
                        color: nextHov.hovered ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07)
                        Text {
                            anchors.centerIn: parent
                            text: "\u25b6\u25b6"
                            color: Theme.white
                            font.pixelSize: 11
                        }
                        HoverHandler { id: nextHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: root.requestNext() }
                    }

                    // Repeat: off -> all -> one. Labelled, because a lone
                    // arrow cannot say which of the three it is in.
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: repLbl.width + 30
                        height: 34
                        radius: 17
                        readonly property bool on: Playback.loop !== "None"
                        opacity: root.external ? 0.35 : 1
                        color: on ? Theme.soften(Theme.accent, 0.25)
                                  : (npRepHov.hovered ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.06))
                        border.width: on ? 1 : 0
                        border.color: Theme.soften(Theme.accent, 0.5)
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Row {
                            id: repLbl
                            anchors.centerIn: parent
                            spacing: 6
                            Text {
                                text: Playback.loop === "Track" ? "\u21bb\u00b9" : "\u21bb"
                                color: parent.parent.on ? Theme.accent : Qt.rgba(1, 1, 1, 0.7)
                                font.pixelSize: 14
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                visible: !transport.compact
                                text: Playback.loop === "Track" ? "One"
                                      : (Playback.loop === "Playlist" ? "All" : "Repeat")
                                color: parent.parent.on ? Theme.white : Qt.rgba(1, 1, 1, 0.7)
                                font.family: Theme.fUiTitle
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.6
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                        HoverHandler { id: npRepHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { enabled: !root.external; onTapped: Playback.cycleLoop() }
                    }
                }
            }
        }
        }

        Item {
            id: queueSide
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.min(372, Math.max(268, parent.width * 0.36))
            visible: !root.external && parent.width >= 540

            Rectangle {
                anchors.fill: parent
                radius: 18
                color: Qt.rgba(0, 0, 0, 0.28)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.08)
            }

            // Up next / lyrics tabs.
            Row {
                id: qTabs
                x: 12
                y: 10
                spacing: 4
                Repeater {
                    model: [ { k: "queue", l: Playback.shuffle ? "UP NEXT · SHUFFLE" : "UP NEXT" },
                             { k: "lyrics", l: "LYRICS" } ]
                    Rectangle {
                        id: tabChip
                        objectName: "tab-" + modelData.k
                        required property var modelData
                        readonly property bool active: root.sidePanel === modelData.k
                        width: tabLbl.width + 18
                        height: 24
                        radius: 12
                        color: active ? Theme.soften(Theme.accent, 0.18)
                                      : (tabHov.hovered ? Qt.rgba(1, 1, 1, 0.06) : "transparent")
                        Text {
                            id: tabLbl
                            anchors.centerIn: parent
                            text: tabChip.modelData.l
                            color: tabChip.active ? Theme.soften(Theme.accent, 0.95) : Qt.rgba(1, 1, 1, 0.4)
                            font.family: Theme.fUiTitle
                            font.pixelSize: 10
                            font.letterSpacing: 1.6
                            font.weight: Font.DemiBold
                        }
                        HoverHandler { id: tabHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: root.sidePanel = tabChip.modelData.k }
                    }
                }
            }

            // Queue actions: keep it as a playlist, or empty it (the playing song stays).
            Row {
                id: qActions
                anchors.verticalCenter: qTabs.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: 12
                spacing: 10
                visible: root.sidePanel === "queue" && Playback.count > 0
                Text {
                    objectName: "queueSave"
                    text: "SAVE"
                    color: qsHov.hovered ? Theme.accent : Qt.rgba(1, 1, 1, 0.45)
                    font.family: Theme.fUiTitle; font.pixelSize: 10; font.letterSpacing: 1.4; font.weight: Font.DemiBold
                    HoverHandler { id: qsHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: root.saveQueue() }
                }
                Text {
                    objectName: "queueClear"
                    visible: Playback.count > 1
                    text: "CLEAR"
                    color: qcHov.hovered ? Theme.accent : Qt.rgba(1, 1, 1, 0.45)
                    font.family: Theme.fUiTitle; font.pixelSize: 10; font.letterSpacing: 1.4; font.weight: Font.DemiBold
                    HoverHandler { id: qcHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: Playback.clearQueue() }
                }
            }

            Text {
                anchors.verticalCenter: qTabs.verticalCenter
                anchors.right: qActions.left
                anchors.rightMargin: 12
                readonly property int remaining: Math.max(0, Playback.count - Playback.currentIndex - 1)
                text: remaining + " coming"
                color: Qt.rgba(1, 1, 1, 0.32)
                font.family: Theme.fUiTitle
                font.pixelSize: 10
                visible: root.sidePanel === "queue" && remaining > 0
            }

            // ── the queue ──
            // Drag a row by its grip to reorder; x removes; right-click for
            // play next / move / playlists. Played rows stay above, dimmed.
            ListView {
                id: nowQueue
                visible: root.sidePanel === "queue"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: qTabs.bottom
                anchors.bottom: parent.bottom
                anchors.topMargin: 8
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 10
                clip: true
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                model: Playback.queue
                cacheBuffer: 0         // see the sidebar queue: no async buffer builds
                readonly property int rowStep: 58

                function follow() {
                    if (Playback.currentIndex >= 0 && !dragging)
                        positionViewAtIndex(Playback.currentIndex, ListView.Beginning);
                }
                property bool dragging: false
                Component.onCompleted: follow()
                onVisibleChanged: if (visible) follow()
                Connections {
                    target: Playback
                    function onCurrentIndexChanged() { nowQueue.follow(); }
                }

                displaced: Transition { NumberAnimation { properties: "y"; duration: 140 } }
                move: Transition { NumberAnimation { properties: "y"; duration: 140 } }

                delegate: Rectangle {
                    id: nqRow
                    objectName: "qrow" + index
                    required property int index
                    required property string path
                    required property string title
                    required property string artist
                    required property string album
                    required property string art
                    required property int duration
                    required property bool current
                    required property bool played
                    required property bool loved
                    width: nowQueue.width
                    height: 56
                    radius: 10
                    z: grip.active ? 10 : 0
                    opacity: played && !nqHov.hovered && !grip.active ? 0.45 : 1
                    border.width: grip.active ? 1 : 0
                    border.color: Theme.soften(Theme.accent, 0.6)
                    // Opaque while dragged, so the row it passes over never shows through its text.
                    color: grip.active ? Qt.tint(Theme.elevated, Theme.soften(Theme.accent, 0.28))
                           : current ? Theme.soften(Theme.accent, 0.16)
                           : (nqHov.hovered ? Qt.rgba(1, 1, 1, 0.06) : "transparent")
                    Behavior on color { ColorAnimation { duration: 110 } }
                    transform: Translate { y: grip.active ? grip.translation.y : 0 }

                    function entry() {
                        return { index: nqRow.index, inQueue: true, path: nqRow.path,
                                 title: nqRow.title, artist: nqRow.artist, album: nqRow.album,
                                 art: nqRow.art, current: nqRow.current, loved: nqRow.loved };
                    }

                    Item {
                        id: nqArt
                        anchors.verticalCenter: parent.verticalCenter
                        x: 8
                        width: 40
                        height: 40

                        MediaArt {
                            anchors.fill: parent
                            art: nqRow.art
                            seed: nqRow.album
                            radius: 6
                            visible: !nqRow.current
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: 6
                            visible: nqRow.current
                            color: Qt.rgba(0, 0, 0, 0.5)
                            border.width: 1
                            border.color: Theme.soften(Theme.accent, 0.45)
                            Text {
                                anchors.centerIn: parent
                                text: root.playing ? "\u{1f50a}" : "▶"
                                color: Theme.accent
                                font.pixelSize: 16
                            }
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        x: nqArt.x + nqArt.width + 10
                        width: parent.width - x - 58
                        spacing: 3

                        Text {
                            width: parent.width
                            text: nqRow.title
                            color: nqRow.current || nqHov.hovered ? Theme.white : Theme.look("#e8d6d0")
                            font.family: Theme.fUiTitle
                            font.pixelSize: 13
                            font.weight: nqRow.current ? Font.DemiBold : Font.Normal
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: nqRow.artist
                            color: nqRow.current ? Theme.soften(Theme.accent, 0.8) : Qt.rgba(1, 1, 1, 0.38)
                            font.family: Theme.fUiTitle
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        text: root.clock(nqRow.duration)
                        color: Qt.rgba(1, 1, 1, 0.4)
                        font.family: Theme.fUiTitle
                        font.pixelSize: 11
                        visible: nqRow.duration > 0 && !nqHov.hovered && !grip.active
                    }

                    // Grip: drag to reorder.
                    Item {
                        id: gripBox
                        objectName: "qgrip" + nqRow.index
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: nqX.left
                        width: 24
                        height: parent.height
                        visible: nqHov.hovered || grip.active
                        Text {
                            anchors.centerIn: parent
                            text: "≡"
                            color: gripHov.hovered || grip.active ? Theme.accent : Qt.rgba(1, 1, 1, 0.45)
                            font.pixelSize: 16
                        }
                        HoverHandler { id: gripHov; cursorShape: grip.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor }
                        DragHandler {
                            id: grip
                            target: null
                            acceptedButtons: Qt.LeftButton
                            xAxis.enabled: false
                            // translation can already be back at 0 when the release is reported,
                            // so the last value seen during the drag is the one that counts.
                            property real lastDy: 0
                            onTranslationChanged: if (active) lastDy = translation.y
                            onActiveChanged: {
                                nowQueue.dragging = active;
                                if (active) { lastDy = 0; return; }
                                const to = Math.max(0, Math.min(Playback.count - 1,
                                    nqRow.index + Math.round(lastDy / nowQueue.rowStep)));
                                if (to !== nqRow.index) Playback.moveItem(nqRow.index, to);
                            }
                        }
                    }

                    Item {
                        id: nqX
                        objectName: "qx" + nqRow.index
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        anchors.rightMargin: 4
                        width: 24
                        height: parent.height
                        visible: nqHov.hovered && !grip.active
                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            color: nqXHov.hovered ? Theme.accent : Qt.rgba(1, 1, 1, 0.45)
                            font.pixelSize: 13
                        }
                        HoverHandler { id: nqXHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: Playback.removeAt(nqRow.index) }
                    }

                    HoverHandler { id: nqHov }
                    // Nested handlers all see the tap; the row only plays
                    // when the tap was not on the grip or the x.
                    TapHandler {
                        onTapped: if (!nqXHov.hovered && !gripHov.hovered) Playback.playIndex(nqRow.index)
                    }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: function (pt) {
                            const g = nqRow.mapToItem(root, pt.position.x, pt.position.y);
                            root.queueMenu(nqRow.entry(), g.x, g.y);
                        }
                    }
                }
            }

            Text {
                visible: root.sidePanel === "queue" && Playback.count === 0
                anchors.centerIn: parent
                text: "Nothing queued"
                color: Qt.rgba(1, 1, 1, 0.3)
                font.family: Theme.fUiTitle
                font.pixelSize: 12
            }

            // ── lyrics ──
            // From a sidecar .lrc next to the file. Synced lines follow the
            // song and can be clicked to jump there.
            ListView {
                id: lyricList
                visible: root.sidePanel === "lyrics"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: qTabs.bottom
                anchors.bottom: parent.bottom
                anchors.margins: 14
                clip: true
                spacing: 6
                model: Playback.lyrics
                currentIndex: Playback.lyricsSynced ? Playback.lyricIndex : -1
                objectName: "lyricList"
                // The active line sits in the vertical middle. Half a page of space above the first
                // line and below the last lets even those two reach the middle.
                highlightRangeMode: Playback.lyricsSynced ? ListView.StrictlyEnforceRange : ListView.NoHighlightRange
                preferredHighlightBegin: height / 2 - 20
                preferredHighlightEnd: height / 2 + 20
                highlightMoveDuration: 320
                highlightMoveVelocity: -1
                header: Item { width: 1; height: Playback.lyricsSynced ? lyricList.height / 2 - 20 : 0 }
                footer: Item { width: 1; height: Playback.lyricsSynced ? lyricList.height / 2 - 20 : 0 }
                boundsBehavior: Flickable.StopAtBounds

                delegate: Text {
                    id: lyr
                    objectName: "lyricLine" + index
                    required property var modelData
                    required property int index
                    readonly property bool now: Playback.lyricsSynced && index === Playback.lyricIndex
                    width: lyricList.width
                    horizontalAlignment: Playback.lyricsSynced ? Text.AlignHCenter : Text.AlignLeft
                    text: modelData.text === "" ? "♪" : modelData.text
                    wrapMode: Text.WordWrap
                    color: now ? Theme.white
                         : (Playback.lyricsSynced && index < Playback.lyricIndex ? Qt.rgba(1, 1, 1, 0.3)
                                                                                 : Qt.rgba(1, 1, 1, 0.55))
                    font.family: Theme.fUiTitle
                    font.pixelSize: now ? 16 : 14
                    font.weight: now ? Font.DemiBold : Font.Normal
                    Behavior on color { ColorAnimation { duration: 160 } }
                    HoverHandler { cursorShape: lyr.modelData.time >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    TapHandler {
                        onTapped: if (lyr.modelData.time >= 0) Playback.setPosition(lyr.modelData.time)
                    }
                }
            }

            Column {
                visible: root.sidePanel === "lyrics" && Playback.lyrics.length === 0
                anchors.centerIn: parent
                width: parent.width - 40
                spacing: 6
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: "No lyrics for this song"
                    color: Qt.rgba(1, 1, 1, 0.45)
                    font.family: Theme.fUiTitle
                    font.pixelSize: 13
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: "Put a .lrc file next to it with the same name"
                    color: Qt.rgba(1, 1, 1, 0.28)
                    font.family: Theme.fUiTitle
                    font.pixelSize: 11
                }
            }
        }
    }
}
