pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import QtQuick
import QtMultimedia
import QtQuick.Effects

// NYXUS ARCADE — the system wheel. docs/ARCADE-CENTER.md Phase 2.
//
// This replaces EmulationStation's carousel, and the reason it exists is in
// the doc: "ES is a borrowed frontend sitting on top of our sky. The look we
// want is Nyxus paint *as* the cabinet, not a theme XML inside a foreign
// window."
//
// Four things here that a theme XML cannot do, which is the whole argument
// for building it instead of installing it:
//
//   · The wheel is lit by the live shell. `Beat.kick` drives the bloom, so
//     the cabinet breathes with whatever is playing. A Batocera theme has no
//     access to the compositor's audio analyser because it is a separate
//     process that owns the whole screen.
//   · The floor reflection is a real mirrored layer with a gradient wash,
//     not a baked PNG, so it reflects the actual selected art at any size.
//   · Every measurement is a fraction of `wheel.height`. This is a ten-foot
//     surface and the owner's TV is 2160p; nothing here is a pixel constant
//     that assumes 1080.
//   · Counts are live from `arcade-io.py`, which knows the difference
//     between a game and a 3.4 GB No-Intro set. ES счит every file a game
//     and that is exactly why the cabinets read "1 game" before.
Item {
    id: wheel
    focus: visible

    property var systems: []
    property int index: 0
    property bool loaded: false
    property string error: ""

    readonly property var current: wheel.systems[wheel.index] || null

    signal systemChosen(string id)
    signal backRequested()

    // ── neon, by machine ────────────────────────────────────────────────
    // These are the owner's own numbers, from the creative brief in
    // ~/Projects/blast-from-the-past-web (attached_assets, "Creative
    // Direction — Exciting / Character / Per-System"): every console is its
    // own world, told apart by its own accent.
    //
    // Two are lifted off that table rather than copied: PSX is specified
    // "Sony blue #003791" and PS2 "#00439C", which are correct for a logo on
    // white and unreadable as a glowing rim on a #0A0018 field -- measured
    // 1.9:1 against the background, under the 3:1 a large-text rim needs.
    // Both are lightened along the same hue until they carry. Every other
    // value is the brief's.
    readonly property var neon: ({
        "nes":          ContentPalette.redNeon4,
        "snes":         ContentPalette.indigo,
        "genesis":      ContentPalette.blueNeon1,
        "n64":          ContentPalette.tealDeep,
        "gb":           ContentPalette.limeDusty,
        "gbc":          ContentPalette.violetLight2,
        "gba":          ContentPalette.blueLight,
        "mastersystem": ContentPalette.redNeon1,
        "gamegear":     ContentPalette.cyanNeon2,
        "ps1":          ContentPalette.blue2,
        "ps2":          ContentPalette.blue1,
        "arcade":       ContentPalette.yellowNeon2,
        "atari2600":    ContentPalette.orangeNeon2,
        "tg16":         ContentPalette.amberNeon2,
        "32x":          ContentPalette.redNeon3
    })

    // Deep space, from the brief's palette table.
    readonly property color bgBase: ContentPalette.violetNight16
    readonly property var titleSweep: [
        ContentPalette.pinkNeon, ContentPalette.violetNeon4, ContentPalette.blueNeon2, ContentPalette.greenNeon, ContentPalette.yellowNeon1, ContentPalette.red
    ]

    readonly property int totalGames: {
        var n = 0
        for (var i = 0; i < wheel.systems.length; i++)
            n += Number(wheel.systems[i].count) || 0
        return n
    }

    // Per-system scenery, from the owner's own Blast theme pack. Resolved
    // through Quickshell.env("HOME") rather than a literal /home/<user> path --
    // TRK-4121 caught exactly that hardcoded path in Floor3D, and a missing
    // Image source is not an error, so the failure would be silent scenery
    // that simply never appears on any other machine.
    readonly property string artRoot:
        "file://" + (Quickshell.env("HOME") || "")
        + "/.emulationstation/themes/blast-from-the-past/systems/"

    // Our ids are not the theme pack's folder names everywhere.
    function sceneFor(id) {
        var map = {
            "ps1": "psx", "32x": "sega32x", "mastersystem": "mastersystem",
            "tg16": "tg16", "arcade": "mame", "genesis": "genesis"
        }
        return wheel.artRoot + (map[id] || id) + "/bg.jpg"
    }

    function inkFor(id) {
        return wheel.neon[id] || ContentPalette.magentaNeon2
    }

    // Original controller silhouettes, tools/gen-controller-art.py. These are
    // drawn here rather than sourced: the theme pack ships no controller art
    // at all, and the owner's own brief rules out ripped vendor assets as
    // "cheap + copyright messy if shared publicly".
    function padFor(id) {
        return Qt.resolvedUrl("floor-art/controllers/" + id + ".svg")
    }

    // ----------------------------------------------------------------
    // Sound
    //
    // Two layers, because they answer two different questions. The click
    // says "the wheel moved" and has to be instant. The stinger says "you
    // are on the NES now" and must NOT fire while you are still scrolling
    // -- holding an arrow key across six machines would otherwise stack six
    // overlapping tunes and sound broken.
    //
    // The stingers are original, generated by tools/gen-system-stingers.py.
    // Real console boot jingles are copyrighted and are not an option, and
    // the theme pack cannot help: its music/menu/ folder is empty and
    // sounds/ holds only five shared effects.
    // ----------------------------------------------------------------
    readonly property string sfxRoot:
        "file://" + (Quickshell.env("HOME") || "")
        + "/.emulationstation/themes/blast-from-the-past/sounds/"

    property bool muted: false

    SoundEffect {
        id: clickSfx
        source: wheel.sfxRoot + "scroll.wav"
        volume: wheel.muted ? 0.0 : 0.35
    }

    SoundEffect {
        id: enterSfx
        source: wheel.sfxRoot + "select.wav"
        volume: wheel.muted ? 0.0 : 0.55
    }

    SoundEffect {
        id: stingerSfx
        // Bound to the selection, so landing on a machine has already
        // loaded the right file by the time the dwell timer fires.
        source: wheel.current
            ? Qt.resolvedUrl("audio/" + String(wheel.current.id) + ".wav")
            : ""
        volume: wheel.muted ? 0.0 : 0.62
    }

    Timer {
        id: dwell
        interval: 340
        onTriggered: {
            if (!wheel.muted && stingerSfx.status === SoundEffect.Ready)
                stingerSfx.play()
        }
    }

    // One entry point so every path that changes the selection -- keys,
    // clicks, flicks -- gets the same behaviour without repeating it.
    function announce() {
        stingerSfx.stop()
        dwell.restart()
        if (!wheel.muted)
            clickSfx.play()
    }

    onIndexChanged: wheel.announce()

    function artFor(id) {
        var map = {
            "nes": "nes.png", "snes": "snes.png", "genesis": "genesis.png",
            "n64": "n64.png", "gb": "gb.png", "gbc": "gbc.png",
            "gba": "gba.png", "mastersystem": "mastersystem.png",
            "gamegear": "gamegear.png", "ps1": "psx.png", "ps2": "ps2.png",
            "arcade": "mame.png", "atari2600": "atari2600.png",
            "tg16": "pcengine.png", "32x": "genesis.png"
        }
        return Qt.resolvedUrl("floor-art/" + (map[id] || "arcade.png"))
    }

    function ioPath() {
        var u = String(Qt.resolvedUrl("arcade-io.py"))
        return u.indexOf("file://") === 0 ? u.slice(7) : u
    }

    function step(d) {
        var n = wheel.systems.length
        if (n <= 0)
            return
        wheel.index = (wheel.index + d + n) % n
    }

    function openCurrent() {
        if (!wheel.current)
            return
        stingerSfx.stop()
        dwell.stop()
        if (!wheel.muted)
            enterSfx.play()
        wheel.systemChosen(String(wheel.current.id))
    }

    function reload() {
        scanner.running = true
    }

    Component.onCompleted: wheel.reload()

    Process {
        id: scanner
        command: ["python3", wheel.ioPath(), "systems"]
        stdout: StdioCollector {
            onStreamFinished: {
                var out = String(this.text || "").trim()
                if (!out) {
                    wheel.error = qsTr("no answer from the library")
                    wheel.loaded = true
                    return
                }
                try {
                    var d = JSON.parse(out)
                    wheel.systems = d.systems || []
                    wheel.error = d.ok ? "" : String(d.error || "scan failed")
                } catch (e) {
                    wheel.error = qsTr("unreadable library answer")
                }
                wheel.loaded = true
                if (wheel.index >= wheel.systems.length)
                    wheel.index = 0
            }
        }
    }

    Keys.onPressed: function (e) {
        if (e.key === Qt.Key_Left) { wheel.step(-1); e.accepted = true }
        else if (e.key === Qt.Key_Right) { wheel.step(1); e.accepted = true }
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
            wheel.openCurrent(); e.accepted = true
        } else if (e.key === Qt.Key_Escape || e.key === Qt.Key_Backspace) {
            wheel.backRequested(); e.accepted = true
        } else if (e.key === Qt.Key_F5) { wheel.reload(); e.accepted = true }
        else if (e.key === Qt.Key_M) {
            // A front-end that plays a tune every time you move needs an
            // off switch within reach, not buried in a settings page.
            wheel.muted = !wheel.muted
            if (wheel.muted) { stingerSfx.stop(); dwell.stop() }
            e.accepted = true
        }
    }

    // ── the room ────────────────────────────────────────────────────────
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: ContentPalette.violetNight15 }
            GradientStop { position: 0.55; color: wheel.bgBase }
            GradientStop { position: 1.0; color: ContentPalette.black12 }
        }
    }

    // ── per-system scenery ──────────────────────────────────────────────
    // Two Images that trade places, so moving along the wheel dissolves the
    // whole room into the next machine's world rather than cutting. This is
    // the brief's "when you enter a system, the whole screen transforms",
    // pulled forward onto the carousel itself so you see it while browsing.
    Item {
        anchors.fill: parent
        opacity: 0.55

        property int front: 0
        property string pending: wheel.current
                                 ? wheel.sceneFor(String(wheel.current.id)) : ""

        onPendingChanged: {
            if (!pending)
                return
            if (front === 0) {
                sceneB.source = pending
            } else {
                sceneA.source = pending
            }
        }

        Image {
            id: sceneA
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            opacity: parent.front === 0 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 420 } }
            onStatusChanged: if (status === Image.Ready && parent.front === 1)
                                 parent.front = 0
        }
        Image {
            id: sceneB
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            opacity: parent.front === 1 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 420 } }
            onStatusChanged: if (status === Image.Ready && parent.front === 0)
                                 parent.front = 1
        }

        Component.onCompleted: sceneA.source = pending
    }

    // Hold the scenery down so the wheel and the type keep their contrast.
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: ContentPalette.violetNightACC }
            GradientStop { position: 0.45; color: ContentPalette.violetNightA882 }
            GradientStop { position: 1.0; color: ContentPalette.violetNightAE6 }
        }
    }

    // The selected machine's colour washes the whole room, faintly. This is
    // what makes the wheel feel lit rather than drawn.
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop {
                position: 0.62
                color: Qt.rgba(wash.c.r, wash.c.g, wash.c.b,
                               0.10 + 0.05 * Beat.kick)
            }
            GradientStop { position: 1.0; color: "transparent" }
        }
        QtObject {
            id: wash
            readonly property color c: wheel.current
                ? wheel.inkFor(String(wheel.current.id)) : ContentPalette.magentaNeon2
        }
        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
    }

    // ── marquee ─────────────────────────────────────────────────────────
    // The brief asks for the title in "shifting rainbow gradient text
    // (lolcat / arcade marquee style) — slow animated color sweep, readable
    // on TV". A gradient cannot be applied to Text directly in QML, so the
    // sweep is built the way a real marquee is: the word is drawn once per
    // colour, each copy masked to a moving band by an OpacityMask-free
    // technique -- a row of clipped Items, each holding the full string at a
    // negative offset so the glyphs line up across the seams. The band
    // positions advance on one animation, so the colour crawls along the
    // letters instead of the whole word blinking.
    Item {
        id: title
        anchors.top: parent.top
        anchors.topMargin: Math.round(wheel.height * 0.055)
        anchors.horizontalCenter: parent.horizontalCenter
        width: titleMetrics.width
        height: titleMetrics.height

        property real sweep: 0
        NumberAnimation on sweep {
            from: 0; to: 1
            duration: 7000
            loops: Animation.Infinite
            running: wheel.visible
        }

        Text {
            renderType: Theme.textCrisp
            id: titleMetrics
            text: "\u2605  NYXUS ARCADE  \u2605"
            font.family: "Press Start 2P"
            font.pixelSize: Math.round(wheel.height * 0.040)
            font.letterSpacing: 4
            color: "transparent"
        }

        Repeater {
            model: 18
            Item {
                id: band
                required property int index
                readonly property real f: band.index / 18
                x: Math.round(title.width * band.f)
                width: Math.ceil(title.width / 18) + 1
                height: title.height
                clip: true
                Text {
                    renderType: Theme.textCrisp
                    x: -band.x
                    text: titleMetrics.text
                    font: titleMetrics.font
                    color: {
                        var n = wheel.titleSweep.length
                        var p = (band.f + title.sweep) * n
                        var i0 = ((Math.floor(p) % n) + n) % n
                        var i1 = (i0 + 1) % n
                        var t = p - Math.floor(p)
                        var a = Qt.color(wheel.titleSweep[i0])
                        var b = Qt.color(wheel.titleSweep[i1])
                        return Qt.rgba(a.r + (b.r - a.r) * t,
                                       a.g + (b.g - a.g) * t,
                                       a.b + (b.b - a.b) * t, 1)
                    }
                }
            }
        }
    }

    Item {
        id: marquee
        anchors.top: title.bottom
        anchors.topMargin: Math.round(wheel.height * 0.030)
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width
        height: Math.round(wheel.height * 0.10)

        Text {
            renderType: Theme.textCrisp
            id: marqueeText
            anchors.centerIn: parent
            text: wheel.current ? String(wheel.current.name).toUpperCase()
                                : qsTr("LOADING")
            color: ContentPalette.magentaPale1
            font.family: "Press Start 2P"
            font.pixelSize: Math.round(wheel.height * 0.030)
            font.letterSpacing: 6
        }
        // Neon tube bloom: the same glyphs, blurred by scale, behind.
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: marqueeText
            text: marqueeText.text
            color: wash.c
            font: marqueeText.font
            opacity: 0.55 + 0.30 * Beat.kick
            scale: 1.04 + 0.012 * Beat.kick
            z: -1
        }
    }

    // ── the wheel ───────────────────────────────────────────────────────
    PathView {
        id: view
        anchors.centerIn: parent
        anchors.verticalCenterOffset: Math.round(wheel.height * 0.06)
        width: parent.width
        height: Math.round(wheel.height * 0.52)

        model: wheel.systems
        currentIndex: wheel.index
        onCurrentIndexChanged: wheel.index = currentIndex

        pathItemCount: 7
        highlightRangeMode: PathView.StrictlyEnforceRange
        preferredHighlightBegin: 0.5
        preferredHighlightEnd: 0.5
        movementDirection: PathView.Shortest
        highlightMoveDuration: Theme.durBase
        interactive: false
        clip: false

        path: Path {
            startX: -view.width * 0.10
            startY: view.height * 0.5
            PathAttribute { name: "iScale"; value: 0.48 }
            PathAttribute { name: "iOpacity"; value: 0.0 }
            PathAttribute { name: "iZ"; value: 0 }
            PathLine { x: view.width * 0.24; y: view.height * 0.5 }
            PathAttribute { name: "iScale"; value: 0.66 }
            PathAttribute { name: "iOpacity"; value: 0.55 }
            PathAttribute { name: "iZ"; value: 1 }
            PathLine { x: view.width * 0.5; y: view.height * 0.5 }
            PathAttribute { name: "iScale"; value: 1.0 }
            PathAttribute { name: "iOpacity"; value: 1.0 }
            PathAttribute { name: "iZ"; value: 3 }
            PathLine { x: view.width * 0.76; y: view.height * 0.5 }
            PathAttribute { name: "iScale"; value: 0.66 }
            PathAttribute { name: "iOpacity"; value: 0.55 }
            PathAttribute { name: "iZ"; value: 1 }
            PathLine { x: view.width * 1.10; y: view.height * 0.5 }
            PathAttribute { name: "iScale"; value: 0.48 }
            PathAttribute { name: "iOpacity"; value: 0.0 }
            PathAttribute { name: "iZ"; value: 0 }
        }

        delegate: Item {
            id: cab
            required property var modelData
            required property int index

            readonly property bool sel: cab.index === wheel.index
            readonly property color ink: wheel.inkFor(String(cab.modelData.id))
            readonly property bool coreMissing: cab.modelData.corePath === null

            width: Math.round(view.height * 0.62)
            height: Math.round(view.height * 0.86)

            // pixel-lint: content — wheel depth: the centre cabinet rests at exactly 1, the side cabinets are the same art shown smaller (0.66, 0.48) along the path. Listed for the owner (PIXEL-PERFECT-LOG, section 22): arcade mode cannot be captured in the fence, so it is not rebuilt unseen
            scale: PathView.iScale === undefined ? 1 : PathView.iScale
            opacity: PathView.iOpacity === undefined ? 1 : PathView.iOpacity
            z: PathView.iZ === undefined ? 0 : PathView.iZ

            Column {
                anchors.fill: parent
                spacing: 0

                // The machine plate
                Item {
                    id: plate
                    width: parent.width
                    height: Math.round(cab.height * 0.62)

                    // A tight halo, not a cloud. The first pass bled the
                    // glow 10% of the plate height in every direction with a
                    // 0.16 radius blob, which is what reads as "cheap neon
                    // sticker" rather than a lit object: real light falls off
                    // fast and close. This one hugs the panel.
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -Math.round(plate.height * 0.035)
                        radius: Math.round(plate.height * 0.075)
                        color: "transparent"
                        border.width: Math.round(plate.height * 0.035)
                        border.color: cab.ink
                        opacity: cab.sel ? (0.22 + 0.10 * Beat.kick) : 0.0
                        Behavior on opacity {
                            NumberAnimation { duration: Theme.durQuick }
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: Math.round(plate.height * 0.055)
                        // A panel, with a top-lit face. Flat fill is the
                        // other half of the plastic look.
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: ContentPalette.violetDustyDark9 }
                            GradientStop { position: 0.55; color: ContentPalette.violetNight8 }
                            GradientStop { position: 1.0; color: ContentPalette.black4 }
                        }
                        border.width: cab.sel ? 2 : 1
                        border.color: cab.sel
                            ? cab.ink
                            : Qt.rgba(cab.ink.r, cab.ink.g, cab.ink.b, 0.22)
                        Behavior on border.color {
                            ColorAnimation { duration: Theme.durQuick }
                        }
                        clip: true

                        // The machine's controller, as scenery. It sits
                        // behind the logo and stays dim when the card is
                        // not selected, so it reads as texture on the
                        // shoulder cards and as a lit object on the one you
                        // are on -- extra art without another thing
                        // competing for the eye.
                        Image {
                            id: pad
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.px(-parent.height * 0.06)
                            width: Theme.px(parent.width * 0.86)
                            height: Theme.px(parent.height * 0.52)
                            source: wheel.padFor(String(cab.modelData.id))
                            fillMode: Image.PreserveAspectFit
                            // SVG rasterises at its declared size, so it has
                            // to be told the pixel size it will actually be
                            // drawn at or it comes out soft on a 4K panel.
                            sourceSize.width: Math.round(parent.width * 0.86)
                            smooth: true
                            asynchronous: true
                            // Drawn by the MultiEffect below, not directly.
                            visible: false
                        }

                        // Tint it to the machine's accent. A white pad on
                        // every card would undo the per-system colour the
                        // whole wheel is built on. MultiEffect colorises
                        // while keeping the silhouette's alpha, which a
                        // Rectangle over a ShaderEffectSource does not --
                        // that just paints a filled box.
                        MultiEffect {
                            anchors.fill: pad
                            source: pad
                            colorization: 1.0
                            colorizationColor: cab.sel ? cab.ink : ContentPalette.violetDusty1
                            opacity: cab.sel ? 0.42 : 0.13
                            Behavior on opacity {
                                NumberAnimation { duration: Theme.durBase }
                            }
                        }

                        Image {
                            id: logo
                            anchors.centerIn: parent
                            width: Theme.px(parent.width * 0.70)
                            height: Theme.px(parent.height * 0.58)
                            source: wheel.artFor(String(cab.modelData.id))
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                            asynchronous: true
                        }

                        // Glass sheen across the upper face. One diagonal
                        // highlight is the cheapest honest cue that a
                        // surface is a surface.
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            height: Theme.px(parent.height * 0.42)
                            rotation: -6
                            opacity: 0.30
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: ContentPalette.whiteA22 }
                                GradientStop { position: 1.0; color: ContentPalette.whiteA00 }
                            }
                        }
                    }
                }

                // Reflection — a real mirrored layer, washed out by the floor.
                Item {
                    width: parent.width
                    height: Math.round(cab.height * 0.20)
                    clip: true
                    opacity: cab.sel ? 0.34 : 0.16

                    Image {
                        width: logo.width
                        height: logo.height
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: -Math.round(logo.height * 0.18)
                        source: logo.source
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: true
                        asynchronous: true
                        transform: Scale {
                            origin.x: logo.width / 2
                            origin.y: logo.height / 2
                            yScale: -1
                        }
                    }
                    // Fade the reflection into the floor.
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: ContentPalette.violetNightA881 }
                            GradientStop { position: 1.0; color: ContentPalette.blackAFF }
                        }
                    }
                }

                Item { width: 1; height: Math.round(cab.height * 0.03) }

                Text {
                    renderType: Theme.textCrisp
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: String(cab.modelData.name).toUpperCase()
                    color: cab.sel ? ContentPalette.white2 : ContentPalette.violetDusty3
                    font.family: Theme.uiFont(Math.round(cab.height * 0.072))
                    font.pixelSize: Math.round(cab.height * 0.072)
                    font.weight: Theme.wTitle
                    font.letterSpacing: 5
                    Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                }

                Text {
                    renderType: Theme.textCrisp
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: {
                        var c = Number(cab.modelData.count) || 0
                        var sh = Number(cab.modelData.shelves) || 0
                        if (c > 0)
                            return String(c).replace(/\B(?=(\d{3})+(?!\d))/g, ",")
                                   + qsTr(" GAMES")
                        if (sh > 0)
                            return qsTr("SET NOT UNPACKED")
                        // A scan that ran out of budget is not an empty
                        // cabinet, and saying "EMPTY" for it is a lie the
                        // owner would have to go and disprove by hand. MAME
                        // read EMPTY here while holding 7,174 games, purely
                        // because 7,000 directory entries over sshfs took
                        // longer than the budget.
                        if (cab.modelData.truncated)
                            return qsTr("STILL COUNTING…")
                        return qsTr("EMPTY")
                    }
                    color: cab.sel ? cab.ink : ContentPalette.violetDustyDeep1
                    font.family: Theme.uiFont(Math.round(cab.height * 0.040))
                    font.pixelSize: Math.round(cab.height * 0.040)
                    font.letterSpacing: 3
                    Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                }

                Text {
                    renderType: Theme.textCrisp
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: cab.coreMissing
                    text: qsTr("CORE MISSING")
                    color: ContentPalette.redLight
                    font.family: Theme.uiFont(Math.round(cab.height * 0.034))
                    font.pixelSize: Math.round(cab.height * 0.034)
                    font.letterSpacing: 2
                }
            }

            TapHandler {
                onTapped: {
                    if (cab.index === wheel.index)
                        wheel.openCurrent()
                    else
                        wheel.index = cab.index
                }
            }
        }
    }

    // ── CRT ─────────────────────────────────────────────────────────────
    // A tiled 1x4 texture, not a thousand Rectangles: at 2160p a Repeater
    // scanline field is 540 items of overdraw for something a texture does
    // for free.
    Image {
        anchors.fill: parent
        source: Qt.resolvedUrl("floor-art/scanline.png")
        fillMode: Image.Tile
        opacity: 0.22
        z: 50
    }

    // Vignette, so the corners fall away like a tube.
    Rectangle {
        anchors.fill: parent
        z: 51
        gradient: Gradient {
            GradientStop { position: 0.0; color: ContentPalette.blackA66 }
            GradientStop { position: 0.35; color: "transparent" }
            GradientStop { position: 0.65; color: "transparent" }
            GradientStop { position: 1.0; color: ContentPalette.blackA88 }
        }
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Math.round(wheel.height * 0.045)
        z: 52
        spacing: Math.round(wheel.height * 0.018)

        // The brief's status line: "1,247 GAMES · 16 SYSTEMS".
        Text {
            renderType: Theme.textCrisp
            anchors.horizontalCenter: parent.horizontalCenter
            text: {
                if (!wheel.loaded) return qsTr("READING THE LIBRARY…")
                if (wheel.error) return wheel.error.toUpperCase()
                var g = wheel.totalGames
                var s = wheel.systems.length
                // Thousands separators: this reads from ten feet away and
                // "11934" does not.
                var gs = String(g).replace(/\B(?=(\d{3})+(?!\d))/g, ",")
                return gs + qsTr(" GAMES") + "  \u00b7  " + s + qsTr(" SYSTEMS")
            }
            color: ContentPalette.yellowNeon1
            font.family: Theme.uiFont(Math.round(wheel.height * 0.026))
            font.pixelSize: Math.round(wheel.height * 0.026)
            font.letterSpacing: 6
        }

        // Help bar, styled as a game HUD strip the way the brief asks.
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: hint.width + Math.round(wheel.height * 0.06)
            height: hint.height + Math.round(wheel.height * 0.026)
            radius: height / 2
            color: ContentPalette.violetNightA66
            border.width: 2
            border.color: ContentPalette.violetNeonA44

            Text {
                renderType: Theme.textCrisp
                id: hint
                anchors.centerIn: parent
                text: qsTr("←  →   MACHINE          ENTER   OPEN          ESC   BACK")
                color: ContentPalette.violetDustyLight2
                font.family: Theme.uiFont(Math.round(wheel.height * 0.020))
                font.pixelSize: Math.round(wheel.height * 0.020)
                font.letterSpacing: 5
            }
        }
    }
}
