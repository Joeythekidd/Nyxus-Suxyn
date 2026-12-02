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
// were one step the unlock swirl would be killed halfway. So `nyxus-greet-auth`
// splits them: AUTH verifies and stops, this file plays the transition, and
// only when the swirl has covered the screen does START fire. The desktop shell
// comes up already covered by its own swirl, which then dissipates — so the two
// processes hand off underneath a single continuous animation and the user
// never sees the seam.
//
// ── SAFETY ───────────────────────────────────────────────────────────────────
// If this file fails to load, greetd's launcher falls through to ReGreet, then
// tuigreet, then agreety. A hang (black screen, no prompt) is the one case a
// fallback chain cannot catch, so `watchdog` exits non-zero only when the
// password field never appeared. A sitting login screen is the product.
import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io

Window {
    id: root

    visible: true
    visibility: Window.FullScreen
    color: "#020506"                       // Theme.void_ — the ground under everything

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

    // ── THE SKY · the layer under everything ─────────────────────────────────
    // Live, procedural, and theme-aware, so there is always something real
    // behind the wall rather than void if a file is unreadable.
    HeadlinerSky {
        anchors.fill: parent
        active: !root.unlocking
        twinkling: true
        density: 1.0
        master: 1.0
    }

    // ── THE LAYERED WALL ───────────────────────────── owner, TRK-4157 ───────
    // "for the greeter when changing it to quickshell i want the background
    //  image designed by layers so everythin g matches"
    //
    // This used to be ONE flat photograph — a greyscale milky way with a
    // vortex at the foot of it — and that is precisely why the login screen
    // could never match anything. A greyscale file has no opinion about the
    // theme. He could switch the whole system to MAGMA and the first screen
    // he saw would still be the same grey picture it was under ICE, because
    // there was nothing in it that could respond.
    //
    // So the greeter now draws the SAME two-half layered wall the desktop
    // draws, out of the same art, chosen by the same flag:
    //
    //     <base>-bg.png   opaque FAR half   — sky, depth, the horizon
    //     <base>-fg.png   alpha  NEAR half  — the ground you stand on
    //
    // Two files and not one because the pair is what makes it a wall instead
    // of a picture: the card sits BETWEEN them, so the near half overlaps the
    // bottom of the login card and the screen reads as somewhere you are
    // standing rather than something you are looking at. Naming a prefix once
    // (see Prefs.layeredWallHalf, which this deliberately mirrors) is also
    // what stops the two halves being configured out of register.
    //
    // ⚠ The art is STAGED, not referenced where the desktop keeps it. greetd
    // runs this as the `greeter` user, which cannot read /home/gowski — a path
    // into his home would resolve to nothing here and the wall would silently
    // fall back to the photograph. scripts/install-greeter.sh copies both
    // pairs into walls/ beside this file, and that is the only reason these
    // are relative URLs.
    //
    // Chosen by Theme.lookMagma, measured rather than picked. Mean colour of
    // the lit pixels of each far half, R−B:
    //     suxyn-nebula-veil   −19.3   cool      → ICE
    //     suxyn-magma-world   +77.0   ember     → MAGMA   (near half)
    // The MAGMA pair here is byte-identical to the `suxyn-magma-open` he is
    // actually running; the two names are one set of files.
    readonly property string wallBase: Theme.lookMagma ? "suxyn-magma-world"
                                                       : "suxyn-nebula-veil"

    // The photograph is now the LAST resort rather than the first, which is
    // the whole inversion. It is still bundled: if the staged art is missing
    // the owner gets a picture, never a black screen. /etc/greetd is the seed
    // copy; the regreet cache is last because the GTK lane may overwrite it
    // with GRUB starlight. lock-still.png is a different picture — not this.
    readonly property var bgCandidates: [
        Qt.resolvedUrl("login-still.png"),
        "file:///etc/greetd/nyxus-login-bg.png",
        "file:///var/cache/regreet/nyxus-login-bg.png"
    ]
    property int bgIndex: 0
    // ── THE FAR HALF IS NOT A PHOTOGRAPH UNDER MAGMA ─── owner, TRK-4199 ────
    // He sent the greeter back with one line: "wrong background for the stars
    // use the same ine thats my background now not the haz or fog look".
    //
    // He was right, and the rule he was invoking is one already written down
    // in this build — `shell.qml:83`, on the desktop's own sky gate:
    //
    //     "MAGMA world: Starlight (Headliner) is the stars. The lava planet
    //      is only the near plate. Never a photo of stars, never a flattened
    //      composite of the two."
    //
    // The greeter was doing exactly the thing that sentence forbids. Both
    // surfaces name the same art (`suxyn-magma-world`, confirmed by md5 —
    // this is one set of files, not two) and both instantiate the same
    // `HeadlinerSky`, so the intent was already shared. The divergence was
    // purely in the STACK: the desktop draws Headliner as its sky and hangs
    // only `-fg.png` in front of it, while this file also drew `-bg.png` —
    // an OPAQUE 2.5 MB photograph of a nebula — full-screen on top of the
    // live starfield. HeadlinerSky was running the whole time and never
    // showed a single pixel. That is the haze he could see: a flat printed
    // sky with fog in it, sitting where his sharp procedural points belong.
    //
    // Measured, not inferred: `grep` for every consumer of the -bg half
    // outside this directory returns only `SkyBehind.qml` and `shell.qml`,
    // and both reach it through `Prefs.skyWantsLayered`/`layeredSky` — the
    // ICE lane. Nothing on the MAGMA desktop draws a -bg photo at all.
    //
    // So the suppression is MAGMA-only, and deliberately so. Under ICE the
    // far half is `suxyn-nebula-veil-bg.png` and the ICE desktop genuinely
    // does draw it (shell.qml:375) — that theme's sky IS a photograph, and
    // removing it there would be inventing a second bug to match the first.
    // This mirrors the desktop's own `layeredSky` / `magmaPlanet` split line
    // for line rather than introducing a new idea.
    readonly property bool wallSkyIsPhoto: !Theme.lookMagma

    // True once the wall is up. This used to key off the FAR half, which no
    // longer exists under MAGMA — leaving it alone would have held `wallFg`
    // and the cursor off forever and handed the whole screen to the fallback
    // photograph, which is the failure this change exists to remove. It now
    // asks whichever half is actually the bottom of the stack in this theme.
    // The photograph is still only asked to draw when this is false, so two
    // backgrounds are never on screen at once.
    readonly property bool wallReady: wallSkyIsPhoto
                                      ? wallBg.status === Image.Ready
                                      : wallFg.status === Image.Ready

    // Hide the pointer until SOMETHING is up. cage has no hide-until-first-
    // frame flag; a blank cursor on the first buffer is the remaining trick.
    MouseArea {
        anchors.fill: parent
        z: 1
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        cursorShape: (root.wallReady || loginBg.status === Image.Ready)
                     ? Qt.ArrowCursor : Qt.BlankCursor
    }

    // FAR half — opaque, the sky and the horizon.
    Image {
        id: wallBg
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
        cache: true
        smooth: true
        // Not merely hidden under MAGMA — not LOADED. This is `asynchronous:
        // false` (deliberately: the far half must be on the first frame or
        // the greeter flashes), so leaving the source set would force a
        // blocking 2.5 MB decode on startup for a picture that is never put
        // on screen. An empty source is the only way to actually skip it.
        source: root.wallSkyIsPhoto
                ? Qt.resolvedUrl("walls/" + root.wallBase + "-bg.png")
                : ""
        visible: status === Image.Ready && root.wallSkyIsPhoto
        opacity: root.unlocking ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 380 } }
    }

    // NEAR half — alpha, the ground. Declared after the far half because Qt
    // paints siblings in order and the ground is in front of the sky.
    Image {
        id: wallFg
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        smooth: true
        source: Qt.resolvedUrl("walls/" + root.wallBase + "-fg.png")
        visible: status === Image.Ready && root.wallReady
        opacity: root.unlocking ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 380 } }
    }

    Image {
        id: loginBg
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
        cache: true
        smooth: true
        source: root.bgCandidates[root.bgIndex]
        visible: status === Image.Ready && !root.wallReady
        opacity: root.unlocking ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 380 } }
        onStatusChanged: {
            if (status === Image.Error
                && root.bgIndex + 1 < root.bgCandidates.length)
                root.bgIndex++;
        }
    }

    // ── slow motion IN the photograph ────────────────────────────────────────
    // UV warp of the BOTTOM vortex only. The still Image stays on screen
    // underneath; this pass writes premultiplied alpha equal to the mask, so
    // every pixel outside the Earth is the file, bit for bit.
    //
    // Swirl dye is NOT used here. Over greyscale it read as a clouded film
    // (opacity had to be forced to 0). The fluid stays on the unlock handoff
    // below, where it is supposed to cover the screen.
    //
    // ⚠ BELONGS TO THE PHOTOGRAPH, AND ONLY TO IT. u_vortex hard-codes an
    // ellipse at (0.50, 0.89) because that is where the Earth sits in
    // login-still.png; the layered wall has different art in that rectangle,
    // so running this over it would twist an arbitrary patch of someone
    // else's picture. It is therefore gated on the fallback actually being
    // the thing on screen, which is `!wallReady` — the same condition
    // loginBg draws on.
    ShaderEffect {
        id: vortexFx
        anchors.fill: parent
        visible: loginBg.status === Image.Ready && !root.wallReady && !root.unlocking
        blending: true
        fragmentShader: Qt.resolvedUrl("shaders/login_vortex.frag.qsb")
        property variant src: loginBg
        property vector2d u_resolution: Qt.vector2d(width, height)
        // Centre of the hole, ellipse covering the Earth disk, not the sky.
        property vector4d u_vortex: Qt.vector4d(0.50, 0.89, 0.56, 0.30)
        // t seconds · y-fade 0.66→0.78 (milky way is ~0.25–0.55) · 0.014 rad/s
        property vector4d u_time: Qt.vector4d(vortexClock.t, 0.66, 0.78, 0.014)
        opacity: root.unlocking ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 380 } }
    }
    // 20 Hz is enough for a 10-minute revolution. A FrameAnimation would
    // pin Qt's global animation driver at the panel rate for one slow twist.
    Timer {
        id: vortexClock
        running: vortexFx.visible
        interval: 50
        repeat: true
        property real t: 0
        onTriggered: vortexClock.t += interval / 1000.0
    }

    // ── the input ────────────────────────────────────────────────────────────
    // BOXED glass card, parked in the dark sky ABOVE the milky way. The
    // vortex lives in the bottom third; a card on the Earth is the lock
    // screen lesson (owner 2026-08-23: "the login card and what not are on
    // the earth image") and is not repeated here.
    Item {
        id: panel
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(parent.height * 0.08)
        width: Math.min(340, parent.width * 0.28)
        height: fieldsCol.implicitHeight
        z: 3
        opacity: root.unlocking ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }

        readonly property int cardCut: 0
        readonly property int cardR: Theme.r2
        readonly property int pad: 20

        // ── THE CARD · widget glass, not a strip ─────────────────────────
        // Desktop WidgetChip recipe (Widgets.qml TRK-3042 / TRK-3056):
        //   swellGround well  →  panelMid paint  →  GlassEdge body 0
        // plus a glacier[4] 1 px seam. No teal fill. No purple haze.
        // Chamfer stays 0 — owner 2026-09-07: "dont do the edges like that".
        Item {
            id: plate
            anchors.fill: parent
            anchors.margins: -panel.pad

            CutRect {
                anchors.fill: parent
                radius: panel.cardR
                chamfer: panel.cardCut
                gradTop:  Theme.swellGroundTop
                gradMid:  Theme.swellGroundMid
                gradFoot: Theme.swellGroundFoot
            }
            CutRect {
                anchors.fill: parent
                radius: panel.cardR
                chamfer: panel.cardCut
                color: Theme.panelMid
            }
            GlassEdge {
                anchors.fill: parent
                radiusTL: panel.cardR; radiusTR: panel.cardR
                radiusBR: panel.cardR; radiusBL: panel.cardR
                body: 0
                wash: 0
                bleed: 0
                edging: 0.85
            }
            // The card's seam. Pale under MAGMA on purpose — see lookSeamColor.
            // Ember only when the machine says no.
            CutRect {
                anchors.fill: parent
                radius: panel.cardR
                chamfer: panel.cardCut
                color: "transparent"
                borderWidth: 1
                borderColor: root.status === "bad" ? root.refuseColor
                                                   : Theme.soften(root.lookSeamColor, 0.85)
                Behavior on borderColor { ColorAnimation { duration: 160 } }
            }
        }

        Column {
            id: fieldsCol
            width: parent.width
            spacing: 10

            // Name.
            Rectangle {
                id: nameWell
                width: parent.width
                height: 44
                radius: 11
                color: Theme.soften(Theme.void_, 0.62)
                border.width: 1
                border.color: userField.activeFocus ? root.lookPrimary
                            : Theme.soften(root.lookHairline, 0.35)
                Behavior on border.color { ColorAnimation { duration: 160 } }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: parent.radius
                    anchors.rightMargin: parent.radius
                    anchors.topMargin: 1
                    height: 1
                    color: Qt.rgba(0, 0, 0, 0.42)
                }

                Text {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    verticalAlignment: Text.AlignVCenter
                    visible: userField.text.length === 0 && !userField.activeFocus
                    text: qsTr("name")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.typePx(13)
                    font.letterSpacing: 1.4
                }
                TextInput {
                    id: userField
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.typePx(14)
                    font.letterSpacing: 1.2
                    selectByMouse: true
                    enabled: !root.busy && !root.unlocking
                    Component.onCompleted: text = root.username
                    onTextChanged: root.username = text
                    onAccepted: {
                        if (pw.text.length === 0)
                            pw.forceActiveFocus();
                        else
                            root.submit();
                    }
                    Keys.onTabPressed: function (event) {
                        pw.forceActiveFocus();
                        event.accepted = true;
                    }
                    Keys.onPressed: function (event) {
                        root.capsOn = (event.modifiers & Qt.CapsLockModifier) !== 0;
                    }
                }
            }

            // Password. Shake lives on this wrapper — the well itself is
            // x/y laid out, so animating anchors.horizontalCenterOffset
            // (the previous field) was a no-op.
            Item {
                id: fieldWrap
                width: parent.width
                height: 44

                Rectangle {
                    id: field
                    anchors.fill: parent
                    radius: 11
                    color: Theme.soften(Theme.void_, 0.62)
                    border.width: 1
                    border.color: root.status === "bad" ? root.refuseColor
                                : (pw.activeFocus ? root.lookPrimary
                                                  : Theme.soften(root.lookHairline, 0.35))
                    Behavior on border.color { ColorAnimation { duration: 160 } }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: parent.radius
                        anchors.rightMargin: parent.radius
                        anchors.topMargin: 1
                        height: 1
                        color: Qt.rgba(0, 0, 0, 0.42)
                    }
                    // Focus cue is a 1 px glacier[4] underline, never a fill.
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: parent.width * 0.18
                        anchors.rightMargin: parent.width * 0.18
                        anchors.bottomMargin: 1
                        height: 1
                        color: root.status === "bad" ? root.refuseColor : root.lookPrimary
                        opacity: root.status === "bad" ? 0.85
                               : (pw.activeFocus ? 0.70 : 0.0)
                        Behavior on opacity { NumberAnimation { duration: 220 } }
                        Behavior on color { ColorAnimation { duration: 160 } }
                    }

                    GlyphTrack {
                        visible: root._alien
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        count: pw.text.length
                        alarmed: root.status === "bad"
                        glyphColor: pw.activeFocus ? root.lookPrimary : root.lookHairline
                    }

                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        verticalAlignment: Text.AlignVCenter
                        visible: !root._alien && pw.text.length === 0 && !pw.activeFocus
                        text: qsTr("password")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.typePx(13)
                        font.letterSpacing: 1.4
                    }
                    TextInput {
                        id: pw
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        verticalAlignment: TextInput.AlignVCenter
                        echoMode: TextInput.Password
                        passwordCharacter: "•"
                        color: root._alien ? "transparent" : Theme.text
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
                id: subline
                width: parent.width
                elide: Text.ElideRight
                text: root.busy ? qsTr("Checking…")
                     : root.status === "bad" ? qsTr("Not that one")
                     : root.hostLabel
                color: root.status === "bad" ? root.refuseColor : Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.typePx(11)
                font.letterSpacing: 1.6
                Behavior on color { ColorAnimation { duration: 160 } }
            }
        }
    }

    Text {
        id: capsWarn
        anchors.horizontalCenter: parent.horizontalCenter
        y: panel.y + panel.height + panel.pad + 10
        z: 3
        visible: root.capsOn && !root.unlocking
        text: qsTr("Caps Lock is on")
        color: "#f7a83b"
        font.family: Theme.fUi
        font.pixelSize: Theme.typePx(13)
    }

    // ── the swirl ────────────────────────────────────────────────────────────
    // Unlock handoff only. Opaque flood, then START. Not the photo drift.
    Swirl {
        id: swirl
        anchors.fill: parent
        z: 50
        opaque: true
        interactive: false
        cornerRadius: 0
        intensity: 1.0
        opacity: 0
        visible: opacity > 0.001
        Behavior on opacity { NumberAnimation { duration: 520; easing.type: Easing.InOutCubic } }
    }

    // ── chrome ───────────────────────────────────────────────────────────────
    GreeterChrome {
        anchors.fill: parent
        z: 4
        opacity: root.unlocking ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 380 } }
        onPower: function (what) { power.command = ["systemctl", what]; power.running = true; }
    }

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

    Row {
        id: sessionRow
        anchors.horizontalCenter: parent.horizontalCenter
        y: panel.y + panel.height + panel.pad + 28
        spacing: 18
        z: 3
        visible: root.sessions.length > 1 && !root.unlocking
        opacity: visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 220 } }

        Repeater {
            model: root.sessions
            delegate: Text {
                required property var modelData
                readonly property bool picked:
                    root.sessionCmd === modelData.exec
                text: modelData.name
                color: picked ? root.lookPrimary : Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.typePx(12)
                font.letterSpacing: 1.6
                Behavior on color { ColorAnimation { duration: 160 } }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -8
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.sessionCmd = parent.modelData.exec
                }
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
        swirl.opacity = 1;
        swirl.ignite();
        swirl.dropAt(0.5, 0.55, 1.0, 0.0, -1.0);
        swirl.dropAt(0.32, 0.5, 0.8, -0.6, -0.4);
        swirl.dropAt(0.68, 0.5, 0.8, 0.6, -0.4);
        handoff.start();
    }

    Timer {
        id: handoff
        interval: 900                       // swirl has covered by here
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
