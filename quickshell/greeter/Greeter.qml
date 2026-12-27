pragma ComponentBehavior: Bound
// Nyxus Suxyn — THE GREETER. The screen before the desktop.
//
// ── WHY THIS EXISTS ──────────────────────────────────────────────────────────
// ReGreet is a GTK4 app, and `/etc/greetd/regreet.css` already documents the
// wall it hits (line 136): "NOTE FOR ANYONE ADDING A WORDMARK HERE: you cannot."
// GTK cannot place the mark, there is no compositor blur behind the greeter, so
// no real glass — the login could only ever approximate the desktop.
//
// This is the same kit the desktop is built from, so it does not approximate
// anything: the live Starlight sky as fallback, the build's glass, the same
// Theme tokens. What the owner sees before logging in is what he logs in to.
//
// ── THE HANDOFF, AND WHY AUTH AND START ARE SEPARATE ─────────────────────────
// greetd kills the greeter the instant `start_session` succeeds. If the two
// were one step the unlock fade would be killed halfway. So `nyxus-greet-auth`
// splits them: AUTH verifies and stops, this file fades the screen to black
// (400 ms), and only then does START fire (2026-12-02: the swirl is gone).
//
// ── SAFETY ───────────────────────────────────────────────────────────────────
// If this file fails to load, greetd's launcher falls through to ReGreet, then
// tuigreet, then agreety. A hang (black screen, no prompt) is the one case a
// fallback chain cannot catch, so `watchdog` exits non-zero only when the
// password field never appeared. A sitting login screen is the product.
import QtQuick
import QtQuick.Window
import QtQuick.Effects
import Quickshell
import Quickshell.Io

Window {
    id: root

    visible: true
    visibility: Window.FullScreen
    color: "#000000"                       // true black: the headliner sky draws on it

    // ── whose name goes in the field ────────────────────────────── item 1 ──
    // This fell back to a hardcoded literal — the original author's own
    // account — so the greeter on a stranger's machine offered a name that did
    // not exist there. The launchers now resolve the real account and pass it
    // in; `userProbe` below is the belt-and-braces path for when this shell is
    // started directly with no environment set.
    //
    // Empty is a legitimate value: a freshly built ISO has no user yet, and an
    // empty field the person types into is strictly better than a wrong guess.
    property string username: Quickshell.env("NYXUS_GREET_USER") || ""
    // Newline-separated, best guess first. Kept for the name field's
    // completion and for a future picker; not required for login.
    property var knownUsers:
        (Quickshell.env("NYXUS_GREET_USERS") || "").split("\n").filter(function (n) {
            return n.length > 0;
        })
    // ── 12-11 BLACK FROM THE GLASS (sw-lock-1211) ────────────────────────────
    // A LOOK only, the same as the lock screen's: the card is the plum glass, black pools bleed out of it, white is the
    // only light. Nothing here is read by the sign-in, the fields, the focus, a timer or the hand-off.
    // Switch: one word in /var/lib/nyxus/theme_bleed ("false" = the look before, exactly). No file = on. The greeter
    // cannot read the owner's settings.json (0600 in a 0700 home), so it has its own world-readable word.
    // It is on only once the kit has really loaded, so a missing kit = the look before, never a broken login.
    readonly property string bleedWord: Quickshell.env("NYXUS_GREET_BLEED") || String(bleedFile.text() || "").trim()
    readonly property bool bleed: !/^(false|off|0|no)$/i.test(root.bleedWord) && kitProbe.status === Loader.Ready
    FileView { id: bleedFile; path: "/var/lib/nyxus/theme_bleed"; blockLoading: true; printErrors: false }
    Loader { id: kitProbe; source: Qt.resolvedUrl("greetbleed/MbPool.qml"); visible: false; asynchronous: false }
    readonly property color inkW:  "#FFFFFF"     // values, the light itself
    readonly property color ink1:  "#F5F2F4"     // body
    readonly property color ink2:  "#E2DCE0"     // labels
    readonly property color ink3:  "#C6BEC3"     // hints
    // login-one-surface-1213: the login card brought level with the lock screen as it is today (a LOOK only, like the rest
    // of this block): wrong = red on the REFUSED tag (the lock's Theme.lmBad), the field's rest hairline (the lock's
    // FieldRim values), and nothing drawn behind the planet mark (one glass surface: content is printed on the card).
    readonly property color inkBad: "#FF5C7A"    // wrong
    readonly property real rimRest: 0.42         // the field's hairline at rest, in white
    readonly property real rimHover: 0.66        // ... under the pointer
    // the card's glass: the lock card's deeper plum (measured off the live lock card: 17,9,17 at the head down to 5,2,6),
    // and its hairline rim all round in place of the single top highlight
    readonly property color glassHead: "#E0130A13"
    readonly property color glassMid:  "#E80B030A"
    readonly property color glassFoot: "#E8050207"
    readonly property real  glassRim:  0.22

    // 12-11 BLACK FROM THE GLASS (sw-lock-1211): one piece of the kit, loaded from greetbleed/. It is ALWAYS behind a
    // Loader: if a kit file is missing or broken the piece is simply not there and the login works as before.
    component Ink: Loader {
        id: ink
        property bool on: true
        property string file: "MbPool"
        property var set: ({})              // plain values for the piece
        property bool hover: false
        property bool focused: false
        property string words: ""           // MbHot
        property real value: 0              // MbBar
        active: ink.on
        visible: ink.on
        source: ink.on ? Qt.resolvedUrl("greetbleed/" + ink.file + ".qml") : ""
        onLoaded: {
            for (var k in ink.set) ink.item[k] = ink.set[k];
            if (ink.file === "MbPool") { ink.item.hover = Qt.binding(function () { return ink.hover; });
                                         ink.item.focused = Qt.binding(function () { return ink.focused; }); }
            else if (ink.file === "MbHot") ink.item.text = Qt.binding(function () { return ink.words; });
            else if (ink.file === "MbBar") ink.item.value = Qt.binding(function () { return ink.value; });
        }
    }

    readonly property color wineLine: "#8A2A58"  // the line's wine, a step up from the shell's own: here it lies on near-black
    component WineWin: Item {
        id: ww
        required property WineLine of
        clip: true
        Rectangle { x: -ww.x; y: -ww.y; width: ww.of.width; height: ww.of.height; radius: ww.of.radius; color: "transparent"
                    antialiasing: true; border.width: 1; border.color: ww.of.ink }
    }
    // one hairline round a card, open where its name stands: the same outline seen through three windows
    component WineLine: Item {
        id: wl
        property real radius: 11
        property string name: ""
        property color ink: "white"
        readonly property int from: 18
        readonly property int to: wl.from + Math.ceil(wlName.implicitWidth) + 14
        readonly property int head: 14
        WineWin { of: wl; width: wl.from; height: wl.head }
        WineWin { of: wl; x: wl.to; width: Math.max(0, wl.width - wl.to); height: wl.head }
        WineWin { of: wl; y: wl.head; width: wl.width; height: Math.max(0, wl.height - wl.head) }
        Text { id: wlName; x: wl.from + 7; y: Math.round(-implicitHeight / 2); text: wl.name; color: root.ink2
               font.family: "Inter"; font.pixelSize: 10; font.weight: Font.Medium; font.letterSpacing: 2.2; textFormat: Text.PlainText
               renderType: Text.NativeRendering }
    }

    readonly property string hostLabel:
        Quickshell.env("HOSTNAME") || Quickshell.env("HOST") || "nyxus suxyn"
    // Full path: greeter's PATH does not include /usr/local/libexec.
    readonly property string authBin:
        Quickshell.env("NYXUS_GREET_AUTH") || "/usr/local/libexec/nyxus-greet-auth"
    property string sessionCmd: "nyxus-session-start"
    property string status: ""
    property bool busy: false
    property bool unlocking: false
    property bool capsOn: false

    // ── THE CARD'S CHROME, AND THE ONE COLOUR THAT MUST NOT FOLLOW IT ───────
    // Routed through `color` properties rather than used raw because the
    // paintLayers values behind these tokens are STRINGS, and Theme.soften
    // reads .r off a string as undefined (Lock.qml TRK-3670).
    //
    // ── why these are Theme tokens now ───────────────────────── TRK-4139 ──
    // These read `Theme.paintLayers["glacier"][n]` until now, and the honest
    // version of this note is that that was NOT the obvious bug it looks
    // like. `paintLayers.glacier` is remapped wholesale to magma when MAGMA
    // is on (Theme.qml:450), so the card did already turn ember with the
    // look. It followed the theme. It just did it in one undifferentiated
    // voice, because one palette rung was being asked to be three things.
    //
    // The shell had already split those three jobs apart and the greeter,
    // being a hand-made fork at the time (see install-greeter.sh), never
    // received the split — the same way it never received MAGMA at all.
    // This is the last of that fork's debt. Each of these is now the same
    // token the desktop uses for the same job, so the login card cannot
    // drift from the session it opens into again:
    //
    //   seam        Theme.lookSeam              — as Media, SetSlab, Widgets
    //   focus ring  Theme.tokenAccentInteractive — as Hardware, Store chrome
    //   rest ring   Theme.tokenAccentHairline    — as Calculator's wells
    //
    // The seam is deliberately the one that goes PALE under MAGMA rather
    // than ember (lookSeam is iceLayer[5] there, TRK-4127). It is structure,
    // not paint: it says where the card ends. Ember structure on an ember
    // wall says nothing, and 88% of MAGMA's chromatic pixels were already
    // inside one red→rose arc before TRK-4139 started pulling them apart.
    // The look arrives instead through the two rings and through panelMid,
    // which is a warm near-black under MAGMA and a cold one under ICE.
    readonly property color lookSeamColor: Theme.lookSeam
    readonly property color lookPrimary:   Theme.tokenAccentInteractive
    readonly property color lookHairline:  Theme.tokenAccentHairline

    // THE NO. Always ember, in both looks, and deliberately not a look token.
    // Reading the "magma" key rather than "glacier" is what pins it: that key
    // is never remapped, so this stays #ff7847 under ICE and MAGMA alike.
    // It has to be fixed, because it is the only message on this screen a
    // person must not miss, and a refusal that is merely "the accent again"
    // is one a tired person at 3am will read straight past. Against the pale
    // seam it is the largest move on the card in either theme.
    readonly property color refuseColor: Theme.paintLayers["magma"][5]

    readonly property string greetTheme:
        (Quickshell.env("NYXUS_GREET_THEME") === "alien") ? "alien" : "nyxus"
    readonly property bool _alien: greetTheme === "alien"
    // ═════════════════════════════════════════════════════════════════════════
    // BOOT -> LOGIN, ONE FLOWING DESIGN (2026-12-02)
    // The Plymouth theme (boot/plymouth/nyxus-earth v6) and this screen share one
    // picture: starlight-headliner stars on true black, the black/silver Earth at
    // the foot, NYXUS + tagline.  Frame 0 of this screen IS the boot's last frame;
    // then the tagline fades out, NYXUS eases up, and the card fades in at centre.
    // Every asset below lives INSIDE the greeter tree (the greeter user cannot read
    // /home).  No new QML types: Image / AnimatedImage / Item / the shell's own
    // CutRect, GlassEdge and CrystalGem only.
    // ═════════════════════════════════════════════════════════════════════════
    // 0 = just started (boot's frame 0) · 1 = settled (card up, NYXUS risen)
    property bool settled: false
    Timer {
        running: true
        interval: 700
        onTriggered: root.settled = true
    }
    // house copper (content colour, not a look token): the thin accent etch
    readonly property color copper: "#D96B3C"
    // test hooks (fence only; unset in production): freeze the card entrance / a meteor
    readonly property real demoEnter: (Quickshell.env("NYXUS_GREET_ENTER_DEMO") || "") !== ""
                                      ? parseFloat(Quickshell.env("NYXUS_GREET_ENTER_DEMO")) : -1
    readonly property string demoMeteor: Quickshell.env("NYXUS_GREET_METEOR_DEMO") || ""

    // ── who: real first name from the account's GECOS field (/etc/passwd; never /home) ──
    property bool editingUser: false
    property bool showPw: false
    // the scene is up one frame after creation (the flight waits for it)
    property bool sceneReady: false
    Timer { running: true; interval: 32; onTriggered: root.sceneReady = true }
    property string realName: ""
    readonly property string displayName: {
        var n = realName !== "" ? realName : username;
        return n.length > 0 ? n.charAt(0).toUpperCase() + n.slice(1) : "";
    }
    onUsernameChanged: nameDebounce.restart()
    Timer { id: nameDebounce; interval: 250; onTriggered: { root.realName = ""; nameProbe.running = false; nameProbe.running = true; } }
    Process {
        id: nameProbe
        running: false
        command: ["sh", "-c", "getent passwd \"$1\" | cut -d: -f5 | cut -d, -f1 | cut -d' ' -f1", "sh", root.username]
        stdout: SplitParser { onRead: function (line) { root.realName = String(line).trim(); } }
    }
    function startSwitchUser() {
        root.editingUser = true;
        userField.text = "";
        userField.forceActiveFocus();
    }
    Component.onCompleted: nameDebounce.start()

    // scene = the boot's 1920x1200 canvas, scaled like Plymouth does (cover, centred)
    readonly property real sceneScale: Math.max(root.width / 1920, root.height / 1200)

    // ── THE SKY: the starlight headliner on true black, nothing else ─────────
    // ── SHOOTING STARS over the headliner (rare; shaders/shooting_star.frag) ─────────
    property real mpA: -1
    property real mpB: -1
    property vector4d mA0: Qt.vector4d(0, 0, 1, 0)
    property vector4d mA1: Qt.vector4d(0, 0, 0, 1)
    property vector4d mB0: Qt.vector4d(0, 0, 1, 0)
    property vector4d mB1: Qt.vector4d(0, 0, 0, 1)
    property real lastMeteorAng: -999
    function angDist(a, b) { var d = Math.abs(a - b) % 360; return d > 180 ? 360 - d : d; }
    // slot 0 = A, 1 = B.  depth 0 = far (short, thin, faint, quick) .. 1 = close (long, bright, soft tail)
    function launchMeteor(slot, angDeg, depth, frozenProg) {
        var s = Math.max(0.6, root.height / 1200);
        if (angDeg === undefined) {
            var tries = 0;
            do { angDeg = Math.random() * 360; tries++; }
            while (tries < 20 && (angDist(angDeg, lastMeteorAng) < 70
                                  || (slot === 1 && angDist(angDeg, mA0Ang) < 45)));
        }
        if (depth === undefined) depth = Math.random();
        if (slot === 0) mA0Ang = angDeg;
        lastMeteorAng = angDeg;
        var r = angDeg * Math.PI / 180, dx = Math.cos(r), dy = Math.sin(r);
        var travel = (140 + 520 * depth) * s, trail = (45 + 215 * depth) * s;
        var cx = root.width * (0.12 + 0.76 * Math.random()), cy = root.height * (0.08 + 0.60 * Math.random());
        var p0 = Qt.vector4d(cx - dx * travel / 2, cy - dy * travel / 2, dx, dy);
        var p1 = Qt.vector4d(travel, trail, 0.55 + 0.45 * depth, (0.75 + 1.05 * depth) * s);
        var life = 300 + 600 * depth;
        if (slot === 0) { mA0 = p0; mA1 = p1; animA.stop(); mpA = 0; if (frozenProg === undefined) { animA.duration = life; animA.restart(); } else mpA = frozenProg; }
        else { mB0 = p0; mB1 = p1; animB.stop(); mpB = 0; if (frozenProg === undefined) { animB.duration = life; animB.restart(); } else mpB = frozenProg; }
    }
    property real mA0Ang: -999
    NumberAnimation { id: animA; target: root; property: "mpA"; from: 0; to: 1; onFinished: root.mpA = -1 }
    NumberAnimation { id: animB; target: root; property: "mpB"; from: 0; to: 1; onFinished: root.mpB = -1 }
    Timer {
        id: meteorClock
        running: root.settled && !root.unlocking && root.demoMeteor === ""
        interval: 6500
        onTriggered: {
            root.launchMeteor(0);
            if (Math.random() < 0.2) pairClock.restart();
            interval = 20000 + Math.random() * 10000;
        }
    }
    Timer { id: pairClock; interval: 180 + Math.random() * 220; onTriggered: root.launchMeteor(1) }
    Timer {
        // fence demo: "ang,depth,prog[;ang,depth,prog]"
        running: root.demoMeteor !== "" && root.settled
        interval: 300
        onTriggered: {
            var parts = root.demoMeteor.split(";");
            for (var i = 0; i < parts.length && i < 2; i++) {
                var v = parts[i].split(",");
                root.launchMeteor(i, parseFloat(v[0]), parseFloat(v[1]), parseFloat(v[2]));
            }
        }
    }
    // the whole backdrop in ONE item: the card's frosted glass samples it
    Item {
        id: bgStack
        anchors.fill: parent
        HeadlinerSky {
            anchors.fill: parent
            active: !root.unlocking
            twinkling: true
            density: 1.0
            master: 1.0
        }

        ShaderEffect {
            anchors.fill: parent
            z: 0.5
            blending: true
            visible: root.mpA >= 0 || root.mpB >= 0
        opacity: root.unlocking ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 400 } }
            fragmentShader: Qt.resolvedUrl("shaders/shooting_star.frag.qsb")
            property vector4d uRes: Qt.vector4d(width, height, 0, 0)
            property vector4d uProg: Qt.vector4d(root.mpA, root.mpB, 0, 0)
            property vector4d uA0: root.mA0
            property vector4d uA1: root.mA1
            property vector4d uB0: root.mB0
            property vector4d uB1: root.mB1
        }

        Item {
            id: scene
            width: 1920
            height: 1200
            scale: root.sceneScale
            transformOrigin: Item.TopLeft
            x: (root.width - 1920 * root.sceneScale) / 2
            y: (root.height - 1200 * root.sceneScale) / 2
            z: 2

            // The Earth, silver, same loop as the boot (90 frames @ 25 fps, rows 820..1200,
            // rim already composited over the planet).  Frame 0 == the boot's frame 0.
            AnimatedImage {
                id: earth
                x: 0
                y: 820
                width: 1920
                height: 380
                source: Qt.resolvedUrl("earth.webp")
                cache: false
                asynchronous: false
                smooth: false
                playing: !root.unlocking
            }

            // NYXUS: exactly where the boot draws it (x 510, y 290), then eases up.
            Image {
                id: wordmark
                x: 510
                y: root.settled ? 100 : 290
                source: Qt.resolvedUrl("nyxus-wordmark.png")
                asynchronous: false
                cache: true
                smooth: true
                opacity: root.unlocking ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 400; easing.type: Easing.InOutQuad } }
                Behavior on y { NumberAnimation { duration: 560; easing.type: Easing.OutCubic } }
            }

            // the tagline: on screen at frame 0, then gone
            Image {
                id: tagline
                x: 260
                y: 434
                source: Qt.resolvedUrl("nyxus-tagline.png")
                asynchronous: false
                cache: true
                smooth: true
                opacity: root.settled ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 340; easing.type: Easing.InOutQuad } }
            }
        }

    }

    // Pointer hidden until the Earth is up.
    MouseArea {
        anchors.fill: parent
        z: 1
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        cursorShape: earth.status === Image.Ready ? Qt.ArrowCursor : Qt.BlankCursor
    }

    // ── the card · frosted glass, CENTRED, flies in from deep space ──────────────
    // Reference: tall portrait frosted card.  A REAL backdrop blur of the stars + Earth behind it
    // (ShaderEffectSource of bgStack -> MultiEffect blur), a slight white frost, an inner top highlight, a soft
    // drop shadow; neutral silver inside.  The house colours live ONLY in the thin gradient edge glow.
    Item {
        id: panel
        x: Math.round((parent.width - width) / 2)
        y: Math.round((parent.height - height) / 2)
        width: 288
        height: fieldsCol.implicitHeight
        z: 3
        opacity: root.unlocking ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }

        readonly property int pad: 36
        readonly property int cardR: 18

        // ── THE ENTRANCE ── flies in from deep space (no spin, ~0.8 s).  scale / opacity / y are ANIMATORS
        // (render thread, refresh rate, immune to the GUI thread decoding earth.webp).  The blur layer exists only
        // during the flight; on landing it is switched off, scale is exactly 1.0 and y exactly 0: the landed card
        // is the plain, unscaled, pixel-sharp item.
        readonly property real _e: root.demoEnter
        property bool flying: _e >= 0 ? _e < 1 : true
        property real blurAmt: _e >= 0 ? Math.max(0, 1 - _e * 1.25) : 1
        property bool landed: false
        readonly property bool go: root.settled && root.sceneReady && earth.status === Image.Ready && _e < 0 && !landed
        onGoChanged: if (go) flight.start()

        SequentialAnimation {
            id: flight
            PauseAnimation { duration: 120 }
            ParallelAnimation {
                ScaleAnimator { target: flyFx; from: 0.35; to: 1.012; duration: 700; easing.type: Easing.OutCubic }
                OpacityAnimator { target: flyFx; from: 0; to: 1; duration: 430; easing.type: Easing.OutCubic }
                YAnimator { target: flyFx; from: flyFx.y0 + 46; to: flyFx.y0; duration: 700; easing.type: Easing.OutCubic }
                NumberAnimation { target: panel; property: "blurAmt"; from: 1; to: 0; duration: 560; easing.type: Easing.OutCubic }
            }
            ScaleAnimator { target: flyFx; from: 1.012; to: 1.0; duration: 120; easing.type: Easing.InOutQuad }
            ScriptAction { script: { panel.flying = false; panel.landed = true; } }
            OpacityAnimator { target: glowEdge; from: 0; to: 0.9; duration: 140; easing.type: Easing.OutQuad }
            OpacityAnimator { target: glowEdge; from: 0.9; to: 0; duration: 520; easing.type: Easing.InOutQuad }
        }

        Item {
            id: flyer
            width: panel.width
            height: panel.height
            x: 0
            y: 0
            Item {
                id: plate
                anchors.fill: parent
                anchors.margins: -panel.pad

                // soft drop shadow (the black card is hidden under the opaque frosted glass)
                Rectangle { id: shRect; anchors.fill: parent; radius: panel.cardR; color: "black"; layer.enabled: true; visible: false }
                MultiEffect {
                    anchors.fill: parent
                    source: shRect
                    shadowEnabled: true
                    shadowColor: "#000000"
                    shadowBlur: 1.0
                    shadowOpacity: 0.55
                    shadowVerticalOffset: 14
                    shadowScale: 1.0
                    autoPaddingEnabled: false
                    opacity: 1
                }
                // the frosted backdrop: blurred sample of bgStack under the card, rounded
                ShaderEffectSource {
                    id: bgCap
                    sourceItem: bgStack
                    sourceRect: Qt.rect(panel.x - panel.pad, panel.y - panel.pad, plate.width, plate.height)
                    live: false
                    visible: false
                    smooth: true
                }
                Rectangle { id: glassMask; anchors.fill: parent; radius: panel.cardR; color: "black"; layer.enabled: true; visible: false }
                MultiEffect {
                    anchors.fill: parent
                    source: bgCap
                    blurEnabled: true
                    blurMax: 48
                    blur: 1.0
                    maskEnabled: true
                    maskSource: glassMask
                    autoPaddingEnabled: false
                }
                // frost: slight white tint, a little stronger toward the top
                Rectangle {
                    anchors.fill: parent
                    radius: panel.cardR
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: root.bleed ? root.glassHead : Qt.rgba(1, 1, 1, 0.24) }
                        GradientStop { position: 0.5; color: root.bleed ? root.glassMid : Qt.rgba(1, 1, 1, 0.16) }
                        GradientStop { position: 1.0; color: root.bleed ? root.glassFoot : Qt.rgba(1, 1, 1, 0.12) }
                    }
                }
                // login-one-surface-1213: the card's hairline rim (the lock card's), all round
                Rectangle { visible: root.bleed; anchors.fill: parent; radius: panel.cardR; color: "transparent"; antialiasing: true
                            border.width: 1; border.color: Qt.rgba(1, 1, 1, root.glassRim) }
                // the Control Board's wine line inside the card's edge, with its name in it: drawing only, plain Rectangles
                WineLine { visible: root.bleed; anchors.fill: parent; anchors.margins: 9; radius: panel.cardR - 7
                           name: qsTr("WELCOME"); ink: root.status === "bad" ? root.inkBad : root.wineLine }
                // inner top highlight (the look before; the rim above replaces it)
                Rectangle {
                    visible: !root.bleed
                    anchors.top: parent.top
                    anchors.topMargin: 1
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width - 2 * panel.cardR
                    height: 1
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.38) }
                        GradientStop { position: 1.0; color: "transparent" }
                    }
                }
                // the thin house-colour edge glow: plum -> violet -> ice -> burnt copper, ring-masked gradient
                Rectangle {
                    id: ringGrad
                    anchors.fill: parent
                    visible: false
                    layer.enabled: true
                    gradient: Gradient {
                        GradientStop { position: 0.00; color: Theme.plumGlow }
                        GradientStop { position: 0.33; color: Theme.violetGlow }
                        GradientStop { position: 0.66; color: Theme.lookPale }
                        GradientStop { position: 1.00; color: root.copper }
                    }
                }
                Rectangle {
                    id: ringMask
                    anchors.fill: parent
                    visible: false
                    radius: panel.cardR
                    color: "transparent"
                    border.width: 1.5
                    border.color: "black"
                    layer.enabled: true
                }
                MultiEffect {
                    anchors.fill: parent
                    source: ringGrad
                    maskEnabled: true
                    maskSource: ringMask
                    visible: !root.bleed
                    opacity: root.status === "bad" ? 0 : 0.65
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                }
                // the machine said no: ember edge
                Rectangle {
                    visible: !root.bleed
                    anchors.fill: parent
                    radius: panel.cardR
                    color: "transparent"
                    border.width: 1.5
                    border.color: root.refuseColor
                    opacity: root.status === "bad" ? 0.9 : 0
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                }
                // the edge light that catches as the card lands
                Rectangle {
                    id: glowEdge
                    anchors.fill: parent
                    radius: panel.cardR
                    color: "transparent"
                    border.width: 2
                    border.color: "#ffffff"
                    opacity: 0
                    visible: opacity > 0.01
                }
            }

            Column {
                id: fieldsCol
                width: parent.width
                spacing: 10

                Item { width: parent.width; height: 8 }
                // the mark: the Nyxus swirl (the owner, 2026-12-24, pointing at the ringed planet that stood here). That planet
                // is still drawn when the picture is not there, and in the other looks. In dots, as a new terminal shows it: his pick.
                Item {
                    width: parent.width
                    height: swirlMark.visible ? 72 : 52
                    // login-one-surface-1213: no dish behind the mark; it is printed on the card's one glass
                    Image {
                        id: swirlMark
                        visible: root.bleed && status === Image.Ready
                        anchors.centerIn: parent
                        width: 108; height: 60
                        source: Qt.resolvedUrl("nyxus-swirl.png")
                    }
                    Canvas {
                        visible: !swirlMark.visible
                        anchors.centerIn: parent
                        width: 44; height: 44
                        renderTarget: Canvas.Image
                        onPaint: {
                            var c = getContext("2d");
                            c.reset();
                            c.strokeStyle = root.bleed ? "#ffffff" : "#d4d7dc";
                            c.lineWidth = 1.5;
                            c.lineCap = "round";
                            c.beginPath(); c.arc(22, 22, 9.5, 0, 2 * Math.PI); c.stroke();
                            c.save(); c.translate(22, 22); c.rotate(-0.45); c.scale(1, 0.36);
                            c.beginPath(); c.arc(0, 0, 19, 0, Math.PI); c.restore(); c.stroke();     // front of the ring
                            c.save(); c.translate(22, 22); c.rotate(-0.45); c.scale(1, 0.36);
                            c.beginPath(); c.arc(0, 0, 19, Math.PI, Math.PI + 0.62); c.restore(); c.stroke();
                            c.save(); c.translate(22, 22); c.rotate(-0.45); c.scale(1, 0.36);
                            c.beginPath(); c.arc(0, 0, 19, 2 * Math.PI - 0.62, 2 * Math.PI); c.restore(); c.stroke();
                        }
                    }
                }

                Text {
                    renderType: root.bleed ? Text.NativeRendering : Text.QtRendering
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    readonly property int hr: root.bleed ? chromeUi.hourNow : 0
                    text: !root.bleed ? qsTr("WELCOME BACK")
                        : hr < 5 ? qsTr("GOOD NIGHT") : hr < 12 ? qsTr("GOOD MORNING")
                        : hr < 18 ? qsTr("GOOD AFTERNOON") : qsTr("GOOD EVENING")
                    color: root.bleed ? root.ink2 : Qt.rgba(1, 1, 1, 0.52)
                    font.family: Theme.fUi
                    font.pixelSize: Theme.typePx(11)
                    font.letterSpacing: 2.6
                }

                // the name: the user's real first name; "Switch user" turns it into an input
                Item {
                    id: nameWell
                    width: parent.width
                    height: 44

                    Text {
                        renderType: root.bleed ? Text.NativeRendering : Text.QtRendering
                        anchors.fill: parent
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        visible: !root.editingUser
                        text: root.displayName
                        textFormat: Text.PlainText
                        color: root.bleed ? root.inkW : "#f4f5f7"
                        font.family: Theme.fUi
                        font.pixelSize: Theme.typePx(root.bleed ? 34 : 30)
                        font.weight: root.bleed ? Font.Light : Font.Medium
                        elide: Text.ElideRight
                    }
                    Text {
                        renderType: root.bleed ? Text.NativeRendering : Text.QtRendering
                        anchors.fill: parent
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        visible: root.editingUser && userField.text.length === 0
                        text: qsTr("username")
                        color: root.bleed ? root.ink3 : Qt.rgba(1, 1, 1, 0.4)
                        font.family: Theme.fUi
                        font.pixelSize: Theme.typePx(18)
                    }
                    TextInput {
                        renderType: root.bleed ? TextInput.NativeRendering : TextInput.QtRendering
                        id: userField
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        visible: root.editingUser
                        horizontalAlignment: TextInput.AlignHCenter
                        verticalAlignment: TextInput.AlignVCenter
                        color: "#f4f5f7"
                        font.family: Theme.fUi
                        font.pixelSize: Theme.typePx(24)
                        selectByMouse: true
                        enabled: !root.busy && !root.unlocking
                        Component.onCompleted: text = root.username
                        onTextChanged: root.username = text
                        onAccepted: {
                            if (text.length > 0) root.editingUser = false;
                            if (pw.text.length === 0)
                                pw.forceActiveFocus();
                            else
                                root.submit();
                        }
                        Keys.onTabPressed: function (event) {
                            if (text.length > 0) root.editingUser = false;
                            pw.forceActiveFocus();
                            event.accepted = true;
                        }
                        Keys.onEscapePressed: {
                            if (root.knownUsers.length > 0) text = root.knownUsers[0];
                            root.editingUser = false;
                            pw.forceActiveFocus();
                        }
                        Keys.onPressed: function (event) {
                            root.capsOn = (event.modifiers & Qt.CapsLockModifier) !== 0;
                        }
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        width: parent.width * 0.5
                        height: 1
                        color: root.bleed ? root.inkW : Qt.rgba(1, 1, 1, 0.5)
                        opacity: root.editingUser ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 220 } }
                    }
                }

                Item { width: parent.width; height: 26 }

                Text {
                    renderType: root.bleed ? Text.NativeRendering : Text.QtRendering
                    width: parent.width
                    text: qsTr("Password")
                    color: root.bleed ? root.ink2 : Qt.rgba(1, 1, 1, 0.7)
                    font.family: Theme.fUi
                    font.pixelSize: Theme.typePx(12)
                    font.weight: Font.Medium
                }

                // password: lock icon · field · show/hide eye.  Shake lives on the wrapper.
                Item {
                    id: fieldWrap
                    width: parent.width
                    height: 50

                    Rectangle {
                        id: field
                        anchors.fill: parent
                        radius: 11
                        color: root.bleed ? "transparent" : Qt.rgba(1, 1, 1, 0.08)
                        border.width: root.bleed ? 0 : 1
                        border.color: root.status === "bad" ? root.refuseColor
                                    : (pw.activeFocus ? Qt.rgba(1, 1, 1, 0.45) : Qt.rgba(1, 1, 1, 0.14))
                        Behavior on border.color { ColorAnimation { duration: 160 } }

                        // the deepest pool on the card; the caret rings it in white
                        Ink { on: root.bleed; anchors.fill: parent; focused: pw.activeFocus; hover: fieldHover.hovered
                              set: ({ kind: "deep", radius: 12 }) }
                        // login-one-surface-1213: the field shows its shape at rest (steps aside for the white focus ring)
                        Rectangle { visible: root.bleed && !pw.activeFocus; anchors.fill: parent; radius: 12; color: "transparent"
                                    antialiasing: true; border.width: 1
                                    border.color: Qt.rgba(1, 1, 1, fieldHover.hovered ? root.rimHover : root.rimRest) }
                        HoverHandler { id: fieldHover; enabled: root.bleed }
                        Canvas {
                            id: lockIcon
                            x: 13; anchors.verticalCenter: parent.verticalCenter
                            width: 16; height: 16
                            onPaint: {
                                var c = getContext("2d"); c.reset();
                                c.strokeStyle = root.bleed ? "#ffffff" : "rgba(255,255,255,0.6)"; c.lineWidth = 1.3;
                                c.strokeRect(2.5, 7.5, 11, 7);
                                c.beginPath(); c.arc(8, 7.5, 3.6, Math.PI, 2 * Math.PI); c.stroke();
                            }
                        }

                        GlyphTrack {
                            visible: root._alien
                            anchors.left: lockIcon.right
                            anchors.right: eye.left
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            count: pw.text.length
                            alarmed: root.status === "bad"
                            glyphColor: Qt.rgba(1, 1, 1, 0.7)
                        }
                        TextInput {
                            renderType: root.bleed ? TextInput.NativeRendering : TextInput.QtRendering
                            id: pw
                            anchors.left: lockIcon.right
                            anchors.right: eye.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: 10
                            anchors.rightMargin: 6
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: root.showPw ? TextInput.Normal : TextInput.Password
                            passwordCharacter: "•"
                            color: root._alien ? "transparent" : root.bleed ? root.inkW : "#f4f5f7"
                            font.family: Theme.fUi
                            font.pixelSize: Theme.typePx(15)
                            selectByMouse: true
                            focus: true
                            enabled: !root.busy && !root.unlocking
                            onAccepted: root.submit()
                            onTextChanged: if (root.status === "bad") root.status = ""
                            Keys.onPressed: function (event) {
                                root.capsOn = (event.modifiers & Qt.CapsLockModifier) !== 0;
                            }
                        }
                        Text {
                            renderType: root.bleed ? Text.NativeRendering : Text.QtRendering
                            anchors.fill: pw
                            verticalAlignment: Text.AlignVCenter
                            visible: !root._alien && pw.text.length === 0
                            text: qsTr("Enter your password")
                            color: root.bleed ? root.ink3 : Qt.rgba(1, 1, 1, 0.34)
                            font.family: Theme.fUi
                            font.pixelSize: Theme.typePx(14)
                        }

                        // show / hide
                        Item {
                            id: eye
                            anchors.right: parent.right
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            width: 32; height: 32
                            Ink { on: root.bleed; anchors.fill: parent; hover: eyeHover.hovered; set: ({ kind: "none", radius: 10, feather: [3, 0, 0.9] }) }
                            Canvas {
                                id: eyeCanvas
                                anchors.centerIn: parent
                                width: 20; height: 14
                                property bool shown: root.showPw
                                onShownChanged: requestPaint()
                                onPaint: {
                                    var c = getContext("2d"); c.reset();
                                    c.strokeStyle = root.bleed ? (eyeHover.hovered || shown ? "#ffffff" : "#e2dce0")
                                                  : eyeHover.hovered ? "rgba(255,255,255,0.95)" : "rgba(255,255,255,0.6)";
                                    c.lineWidth = 1.3; c.lineCap = "round";
                                    c.beginPath(); c.moveTo(1, 7); c.quadraticCurveTo(10, -2.5, 19, 7);
                                    c.quadraticCurveTo(10, 16.5, 1, 7); c.stroke();
                                    c.beginPath(); c.arc(10, 7, 2.6, 0, 2 * Math.PI); c.stroke();
                                    if (!shown) { c.beginPath(); c.moveTo(3, 13); c.lineTo(17, 1); c.stroke(); }
                                }
                            }
                            HoverHandler { id: eyeHover; cursorShape: Qt.PointingHandCursor; onHoveredChanged: eyeCanvas.requestPaint() }
                            TapHandler { onTapped: root.showPw = !root.showPw }
                        }
                    }

                    SequentialAnimation {
                        id: shake
                        loops: 2
                        NumberAnimation { target: fieldWrap; property: "x"; to: 9;  duration: 45 }
                        NumberAnimation { target: fieldWrap; property: "x"; to: -9; duration: 90 }
                        NumberAnimation { target: fieldWrap; property: "x"; to: 0;  duration: 45 }
                    }
                }

                Text {
                    renderType: root.bleed ? Text.NativeRendering : Text.QtRendering
                    id: capsWarn
                    width: parent.width
                    height: 16
                    horizontalAlignment: Text.AlignHCenter
                    opacity: root.capsOn && !root.unlocking ? 1 : 0
                    text: qsTr("Caps Lock is on")
                    color: root.bleed ? root.inkW : "#f7a83b"
                    font.family: Theme.fUi
                    font.pixelSize: Theme.typePx(12)
                    Behavior on opacity { NumberAnimation { duration: 140 } }
                }

                Item { width: parent.width; height: 8 }
                // Sign in →  (white, dark text)
                Rectangle {
                    id: signIn
                    width: parent.width
                    height: 50
                    radius: 11
                    opacity: root.busy && !root.bleed ? 0.7 : 1
                    // armed = the ONE solid-white object; with nothing typed, or while it checks, a quiet pool
                    readonly property bool armed: pw.text.length > 0 && !root.busy
                    readonly property color solid: !signIn.armed ? "transparent" : signHover.hovered ? root.ink1 : root.inkW
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: root.bleed ? signIn.solid : signHover.hovered ? "#ffffff" : "#fafafa" }
                        GradientStop { position: 1.0; color: root.bleed ? signIn.solid : signHover.hovered ? "#e9eaec" : "#d9dbde" }
                    }
                    Ink { on: root.bleed && !signIn.armed; anchors.fill: parent; hover: signHover.hovered
                          set: ({ kind: "none", radius: 11, feather: [5, 0, 0.9] }) }   // login-one-surface-1213: no pool at rest, as the lock's Unlock
                    Text {
                        renderType: root.bleed ? Text.NativeRendering : Text.QtRendering
                        anchors.centerIn: parent
                        text: root.busy ? qsTr("Checking…") : qsTr("Sign in  →")
                        color: root.bleed ? (signIn.armed ? "#000000" : root.ink2) : "#14161a"
                        font.family: Theme.fUi
                        font.pixelSize: Theme.typePx(15)
                        font.weight: Font.Medium
                    }
                    HoverHandler { id: signHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: root.submit() }
                }

                // a refusal in words: the white tag, then what to do
                Item {
                    visible: root.bleed && root.status === "bad"
                    width: parent.width
                    height: subline.implicitHeight
                    Row {
                        anchors.centerIn: parent
                        spacing: 8
                        Ink { on: root.bleed; anchors.verticalCenter: parent.verticalCenter; file: "MbHot"; words: qsTr("REFUSED")
                              set: ({ color: root.inkBad }) }
                        Text {
                            renderType: root.bleed ? Text.NativeRendering : Text.QtRendering
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Not that one, try again")
                            color: root.inkW
                            font.family: Theme.fUi
                            font.pixelSize: Theme.typePx(12)
                        }
                    }
                }
                Text {
                    renderType: root.bleed ? Text.NativeRendering : Text.QtRendering
                    id: subline
                    visible: !(root.bleed && root.status === "bad")
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: root.bleed ? (root.busy ? qsTr("Checking your password") : pw.text.length > 0 ? qsTr("Press Enter to sign in") : root.hostLabel)
                        : root.status === "bad" ? qsTr("Not that one") : root.hostLabel
                    color: root.bleed ? root.ink3 : root.status === "bad" ? root.refuseColor : Qt.rgba(1, 1, 1, 0.38)
                    font.family: Theme.fUi
                    font.pixelSize: Theme.typePx(11)
                    font.letterSpacing: 1.4
                    Behavior on color { ColorAnimation { duration: 160 } }
                }
            }
        }

        // the flight: a snapshot of the card, softly blurred, flown in as one textured item (scale/opacity/y are
        // render-thread animators).  Removed on landing; the card underneath is then shown as plain pixel-sharp items.
        ShaderEffectSource {
            id: flySrc
            sourceItem: flyer
            sourceRect: Qt.rect(-panel.pad - 70, -panel.pad - 70, panel.width + 2 * panel.pad + 140, panel.height + 2 * panel.pad + 140)
            hideSource: panel.flying
            live: panel.flying
            visible: false
            smooth: true
        }
        MultiEffect {
            id: flyFx
            readonly property real y0: -panel.pad - 70
            x: -panel.pad - 70
            y: panel._e >= 0 ? y0 + 46 * (1 - Math.min(1, panel._e)) : y0 + 46
            width: panel.width + 2 * panel.pad + 140
            height: panel.height + 2 * panel.pad + 140
            transformOrigin: Item.Center
            scale: panel._e >= 0 ? 0.35 + 0.65 * Math.min(1, panel._e) : 0.35
            opacity: panel._e >= 0 ? Math.min(1, panel._e * 1.7) : 0
            visible: panel.flying
            source: flySrc
            blurEnabled: true
            blurMax: 40
            blur: panel.blurAmt
            autoPaddingEnabled: false
        }
    }

    Timer {
        running: root.sceneReady && !root.unlocking
        interval: 700
        repeat: true
        triggeredOnStart: true
        onTriggered: bgCap.scheduleUpdate()
    }

    // ── chrome: time/date bottom-left, Wi-Fi/battery/power bottom-right ──────
    GreeterChrome {
        anchors.fill: parent
        z: 4
        opacity: (root.settled && !root.unlocking) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: root.unlocking ? 400 : 520 } }
        id: chromeUi
        bleed: root.bleed
        sessions: root.sessions
        sessionCmd: root.sessionCmd
        onPickSession: function (exec) { root.sessionCmd = exec; }
        onSwitchUser: root.startSwitchUser()
        onPower: function (what) { power.command = ["systemctl", what]; power.running = true; }
    }


    // ── after the password: ONLY the UI fades (card, NYXUS, corners, shooting stars, 400 ms) ──
    // The stars and the silver Earth stay on screen: this frame is the desktop's first wallpaper
    // (stars-earth-still.png), so the hand-off never goes through black.
    onUnlockingChanged: if (unlocking) earth.currentFrame = 0

    Process { id: power; running: false }

    // ── belt and braces for the username ────────────────────────── item 1 ──
    // The launchers (nyxus-greeter, nyxus-greeter-qs) normally resolve this and
    // pass NYXUS_GREET_USER in. This probe covers the case where the shell is
    // started directly — by hand, or by a future launcher that forgets — so the
    // name field is never left blank when the machine plainly knows the answer.
    //
    // It prefers the shared resolver so the ordering rules live in one place,
    // and falls back to an inline scan of the account database if the resolver
    // is not installed. Runs only when the environment gave us nothing.
    Process {
        id: userProbe
        running: false
        command: ["sh", "-c",
            "for e in /usr/local/bin/nyxus-greet-users nyxus-greet-users; do " +
            "command -v \"$e\" >/dev/null 2>&1 && exec \"$e\"; done; " +
            "getent passwd | awk -F: '$3>=1000 && $3<60000 && " +
            "$7 !~ /(nologin|false|sync)$/ && $1 != \"greeter\" && " +
            "$1 != \"nobody\" {print $1}'"]
        stdout: SplitParser {
            onRead: function (line) {
                var s = String(line).trim();
                if (s === "")
                    return;
                if (root.knownUsers.indexOf(s) < 0)
                    root.knownUsers.push(s);
                // First line wins: the resolver already sorted best-first.
                if (root.username === "") {
                    root.username = s;
                    if (String(userField.text).length === 0)
                        userField.text = s;
                }
            }
        }
        Component.onCompleted: if (root.username === "") running = true
    }

    // ── the session picker ───────────────────────────────────────────────────
    // Hidden until a second session exists. The scan never writes sessionCmd
    // — only a click does.
    property var sessions: []
    Process {
        id: sessionScan
        running: true
        command: ["sh", "-c",
            "for f in /usr/share/wayland-sessions/*.desktop " +
            "/usr/share/xsessions/*.desktop; do [ -f \"$f\" ] || continue; " +
            "n=$(grep -m1 '^Name=' \"$f\" | cut -d= -f2-); " +
            "e=$(grep -m1 '^Exec=' \"$f\" | cut -d= -f2-); " +
            "[ -n \"$e\" ] && printf '%s\\t%s\\n' \"$n\" \"$e\"; done"]
        stdout: SplitParser {
            onRead: function (line) {
                var s = String(line).trim();
                if (s === "") return;
                var i = s.indexOf("\t");
                if (i < 1) return;
                var nm = s.substring(0, i).trim();
                var ex = s.substring(i + 1).trim();
                if (ex === "") return;
                var list = root.sessions.slice();
                list.push({ name: nm === "" ? ex : nm, exec: ex });
                root.sessions = list;
            }
        }
    }

    // ── the conversation ─────────────────────────────────────────────────────
    Process {
        id: auth
        running: true
        command: [root.authBin]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: function (line) {
                var s = String(line).trim();
                if (s === "OK") {
                    if (root.unlocking) return;      // START's OK — greetd takes over
                    root.busy = false;
                    root.beginUnlock();
                } else if (s.indexOf("FAIL") === 0) {
                    root.busy = false;
                    root.status = "bad";
                    pw.text = "";
                    shake.restart();
                } else if (s.indexOf("ERR") === 0) {
                    root.busy = false;
                    root.status = "bad";
                }
            }
        }
    }

    function submit() {
        if (root.busy || root.unlocking || pw.text.length === 0)
            return;
        var who = String(userField.text).trim();
        if (who.length === 0) {
            // Silently doing nothing here reads as a broken greeter. Since the
            // field can now legitimately start empty, say what is missing.
            root.status = qsTr("enter a username");
            userField.forceActiveFocus();
            return;
        }
        root.username = who;
        root.busy = true;
        root.status = "";
        auth.write("AUTH " + root.username + "\n" + pw.text + "\n");
        pw.text = "";
    }

    // ── the unlock ───────────────────────────────────────────────────────────
    // Ignite from the field, let the solver flood, and only hand off once the
    // screen is covered. `handoff` fires START; greetd then replaces us.
    function beginUnlock() {
        root.unlocking = true;
        handoff.start();
    }

    Timer {
        id: handoff
        interval: 420                       // the fade-to-black (400 ms) has finished by here
        onTriggered: auth.write("START " + root.sessionCmd + "\n")
    }

    // ── the watchdog ─────────────────────────────────────────────────────────
    // The fallback chain catches a greeter that EXITS. It cannot catch one that
    // hangs — a black screen with no prompt is the worst outcome. If the
    // password field is on screen, stay; exiting here used to swap a working
    // Quickshell login for radial/GTK after 90s.
    Timer {
        id: watchdog
        running: true
        interval: 90000
        onTriggered: {
            if (root.unlocking)
                return;
            if (pw.visible)
                return;
            Qt.exit(1);
        }
    }
}
