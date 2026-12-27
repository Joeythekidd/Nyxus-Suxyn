// Nyxus Suxyn — what is playing, on the lock screen. WIP-415.
//
// The owner's words: "if music is playing I wanted that too, and be able to
// skip song pause play etc without having to log in if I wanted it that way,
// so some type of setting for that."
//
// Two different things live in that sentence and this file keeps them apart,
// because they carry different risk:
//
//   SEEING what is playing      — shown whenever a player exists. He asked for
//                                 it plainly and it is the same fact the bar's
//                                 Crest already shows on the unlocked desktop.
//   CONTROLLING it pre-auth     — a SETTING, and it ships OFF.
//
// ── why the controls default to OFF, which is a decision, not a default ──
// A lock screen is the boundary between "someone is at this machine" and
// "someone is AUTHORISED at this machine". Media keys on a locked laptop mean
// anyone who walks past the desk can pause your call audio, skip your tracks,
// or work out what you are listening to by watching the title change. That is
// small, but it is a real reduction in what the lock is FOR, and the owner's
// own phrasing — "if I wanted it that way" — is a request for a choice, not a
// request for the permissive side of it. So the switch exists and it starts
// off. He turns it on once, deliberately, and then it is his decision rather
// than a thing he discovered had been true all along.
//
// The key is `lock_media_control`, read through `SettingsStore` — the SAME
// call `SetPageNotifications.qml` uses for the lock notification keys, so the
// settings page and the lock surface can never read different sources.
//
// ── no progress bar, on purpose ─────────────────────────────────────────
// MPRIS `position` does not free-run: something has to ask for it, which on a
// lock screen means a timer. `hyprlock.conf` carries a hard rule, learned by
// locking the owner out of his own machine on 2026-08-02, that nothing on a
// lock surface may poll faster than 1000 ms — and the honest reading of that
// history is that a lock screen should add polls only for facts it needs. A
// seek bar you cannot drag (the controls may be off) is decoration that costs
// a wakeup per second forever. Title, artist, art and the three buttons are
// the whole of what he asked for.
//
// ── art ─────────────────────────────────────────────────────────────────
// `trackArtUrl` is frequently empty, and a broken-image icon on a lock screen
// reads as a broken system (the same reasoning as the avatar disc in
// Lock.qml). So the art is a fallback glyph unless a real image loads.
//
// ── 2026-08-22, TRK-2601: the strip vanished while audio played ──────────
// Same root cause as the Crest. It was gated on `Sys.playerHasTrack`, which
// is false for a player publishing an empty `Metadata` dict — the measured
// chromium state, where `playerctl -l` names the player and `playerctl
// status` says `Playing` while `playerctl metadata` fails outright. So the
// locked machine was making noise with nothing on screen to say what, and —
// with the control switch on — no way to stop it. Now gated on
// `MediaSource.present`: a track to name, or sound to silence. An idle
// registered browser is still excluded, which is the WIP-640(b) fix.
//
// ── 2026-08-22, TRK-2605: the transport was four colour emoji ────────────
// U+23EE / U+23F8 / U+25B6 / U+23ED and a U+266A for the art fallback. Those
// are emoji-presentation codepoints: with a colour emoji font in the fallback
// chain the lock screen drew four colour pictograms, against the mockups'
// rule 4 ("No colour emoji anywhere in the chrome"), and without one they
// came out as tofu — on the surface you cannot get past to fix it. They are
// `MediaGlyph` now: 16-grid geometry, 1.4 stroke, colour from the call site.
pragma ComponentBehavior: Bound

import QtQuick

Item {
    id: media

    // The lock passes this down rather than reading it here, so the whole
    // surface animates on one signal.
    property bool active: false

    // 12-11 BLACK FROM THE GLASS (sw-lock-1211): Theme.mxBleed. The art in a deep bed, the title large, the source and
    // the album in words, the light building along the track to its white point, elapsed and what is left, and ONE
    // solid-white play / pause. What may be controlled before the password is not touched. false = exactly as before.
    readonly property bool bleed: Theme.mxBleed

    // Is there anything to show at all? The lock reads this to decide whether
    // to give the strip any height — a media card that says "nothing playing"
    // is clutter on a screen whose job is to be read at a glance.
    // WIP-640(b). `hasPlayer` is only "an MPRIS app is registered" — an idle
    // browser or player registers with no track, and the strip then claimed
    // the lock screen's height to say "Unknown track". `playerHasTrack` is
    // the "is there anything to show" question this comment already asks,
    // and it is what the supervisor's 2026-08-12 ruling in Sys.qml says to
    // gate existence on.
    readonly property bool hasMedia: MediaSource.present

    // THE SECURITY SWITCH. Default false. See the header.
    readonly property bool controlsAllowed:
        SettingsStore.boolValue("lock_media_control", false)

    readonly property string title:  MediaSource.displayTitle
    readonly property string artist: MediaSource.displaySubtitle
    readonly property bool playing: MediaSource.playing

    // ── 2026-11-19: a lock-sized MediaCrest ─────────────────────────────
    // Owner: the old strip was "way longer and looks out of place"; then,
    // pointing at the desktop player (MediaCrest): "I want something like
    // this at the login but make sure it fits and looks good."
    // So: the login card's width and x (Lock.qml), LockNotes' material
    // (SetSlab level 1 — no magenta bloom, opaque floor), and the Crest's
    // shape: big art, source chip, large title, a progress line, and a
    // round primary play/pause.
    //
    // The progress line polls at 1000 ms, the lock-surface floor in
    // hyprlock.conf, and only while locked AND playing. Seeking is a tap,
    // gated by the same lock_media_control switch as the buttons.
    implicitHeight: Theme.s6 * 2 + top.height + Theme.s5 + prog.height
                    + (buttons.visible ? Theme.s4 + buttons.height : 0)

    readonly property int rad: Theme.r2
    property real pos: 0

    // Flip-card front face (2026-11-19): ask Lock.qml to turn to the login.
    signal unlockRequested()
    readonly property real len: MediaSource.lengthSec
    readonly property bool showProgress:
        MediaSource.positionSupported && len > 0

    function fmt(sec) {
        sec = Math.max(0, Math.floor(sec));
        const m = Math.floor(sec / 60), r = sec % 60;
        return m + ":" + (r < 10 ? "0" : "") + r;
    }

    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: media.active && media.visible && media.showProgress
        onTriggered: media.pos = MediaSource.positionSec()
    }
    Connections {
        target: MediaSource
        function onTitleChanged() { media.pos = MediaSource.positionSec(); }
        function onPlayingChanged() { media.pos = MediaSource.positionSec(); }
    }

    SetSlab {
        anchors.fill: parent
        cornerRadius: media.rad
        level: 1
        seam: true
    }

    // T-0218: the wine line of the card's other face (Lock.qml), so that the turn keeps it. Loaded by URL, as there.
    Loader {
        active: media.bleed
        source: Qt.resolvedUrl("BoardFrame.qml")
        enabled: false
        anchors.fill: parent
        anchors.margins: 7
        onLoaded: { item.radius = media.rad - 6; item.pool = false; }
    }

    // Tap anywhere on the card that is not a control → flip to the login.
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: media.unlockRequested()
    }

    // UNLOCK pill, top-right: the obvious way to the password.
    Rectangle {
        id: unlockPill
        z: 3
        anchors { top: parent.top; right: parent.right
                  topMargin: Theme.s5; rightMargin: Theme.s5 }
        height: 24
        width: unlockText.implicitWidth + Theme.s5 * 2
        radius: 12
        color: media.bleed ? "transparent" : Theme.soften(Theme.tealGlow, pillArea.containsMouse ? 0.24 : 0.10)
        border.width: media.bleed ? 0 : 1
        border.color: Theme.soften(Theme.tealGlow, 0.45)
        Behavior on color { ColorAnimation { duration: 120 } }
        MbPool { visible: media.bleed; anchors.fill: parent; kind: "chip"; radius: 12; hover: pillArea.containsMouse }
        Text {
            renderType: media.bleed ? Theme.textCrisp : Text.QtRendering
            id: unlockText
            anchors.centerIn: parent
            text: qsTr("UNLOCK")
            color: media.bleed ? Theme.mbW : Theme.keepText
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Font.Medium
            font.letterSpacing: Theme.trackMicro
        }
        MouseArea {
            id: pillArea
            anchors.fill: parent
            anchors.margins: -Theme.s2
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: media.unlockRequested()
        }
    }

    Column {
        id: col
        anchors {
            left: parent.left
            right: parent.right
            verticalCenter: parent.verticalCenter
            margins: Theme.s6
        }
        spacing: 0

        // ── art + what it is ─────────────────────────────────────────────
        Row {
            id: top
            width: parent.width
            height: artBox.height
            spacing: Theme.s6

            Item {
                id: artBox
                width: 92
                height: 92

                MbPool { visible: media.bleed; anchors.fill: parent; kind: "deep"; radius: 12; wear: false }
                Rectangle {
                    visible: !media.bleed
                    anchors.fill: parent
                    radius: 12
                    color: Theme.soften(Theme.keepVoid_, 0.6)
                    border.width: 1
                    border.color: Theme.soften(Theme.keepText, 0.14)
                }
                MediaGlyph {
                    anchors.centerIn: parent
                    visible: art.status !== Image.Ready
                    name: "note"
                    size: 28
                    color: media.bleed ? Theme.mbW : Theme.keepTextDim
                }
                Image {
                    id: art
                    anchors.fill: parent
                    anchors.margins: 2
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    visible: status === Image.Ready
                    source: MediaSource.artUrl
                    sourceSize.width: 184
                    sourceSize.height: 184
                    layer.enabled: false
                }
            }

            Column {
                width: top.width - artBox.width - top.spacing
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s3

                // chips: where it comes from, and whether it is going
                Row {
                    spacing: Theme.s3
                    // Clear of the UNLOCK pill in the corner.
                    width: parent.width - unlockPill.width - Theme.s3
                    clip: true
                    // BLACK FROM THE GLASS: the source and the state in one quiet line, the point solid while it plays
                    Row {
                        visible: media.bleed
                        height: 20
                        spacing: 7
                        MbDot { anchors.verticalCenter: parent.verticalCenter; hollow: !media.playing }
                        MbT {
                            anchors.verticalCenter: parent.verticalCenter
                            text: media.playing ? qsTr("Playing") : qsTr("Paused")
                            px: 10.5; tone: 1
                        }
                        MbT {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: MediaSource.sourceLabel !== ""
                            text: MediaSource.sourceLabel
                            px: 10.5; tone: 3
                        }
                    }
                    Rectangle {
                        visible: !media.bleed && MediaSource.sourceLabel !== ""
                        height: 20
                        width: srcText.implicitWidth + Theme.s5 * 2
                        radius: 10
                        color: Theme.soften(Theme.tealGlow, 0.12)
                        border.width: 1
                        border.color: Theme.soften(Theme.tealGlow, 0.30)
                        Text {
                            id: srcText
                            anchors.centerIn: parent
                            text: MediaSource.sourceLabel
                            textFormat: Text.PlainText
                            color: Theme.textMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            font.weight: Font.Medium
                            font.letterSpacing: 0.4
                        }
                    }
                    Rectangle {
                        visible: !media.bleed
                        height: 20
                        width: stateRow.implicitWidth + Theme.s5 * 2
                        radius: 10
                        color: Theme.soften(Theme.keepText, 0.06)
                        Row {
                            id: stateRow
                            anchors.centerIn: parent
                            spacing: Theme.s3
                            Rectangle {
                                width: 6; height: 6; radius: 3
                                anchors.verticalCenter: parent.verticalCenter
                                color: media.playing ? Theme.tealGlow : Theme.keepTextDim
                            }
                            Text {
                                text: media.playing ? qsTr("PLAYING") : qsTr("PAUSED")
                                color: Theme.keepTextDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.letterSpacing: Theme.trackMicro
                            }
                        }
                    }
                }
                Text {
                    renderType: media.bleed ? Theme.textCrisp : Text.QtRendering
                    width: parent.width
                    text: media.title
                    textFormat: Text.PlainText
                    color: media.bleed ? Theme.mbW : Theme.keepText
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tBody + 5
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    renderType: media.bleed ? Theme.textCrisp : Text.QtRendering
                    width: parent.width
                    visible: text !== ""
                    text: media.artist
                    textFormat: Text.PlainText
                    color: media.bleed ? Theme.mbT1 : Theme.textMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption + 1
                    elide: Text.ElideRight
                }
                MbT {
                    visible: media.bleed && text !== "" && text !== media.title
                    width: parent.width
                    text: MediaSource.album
                    px: 10.5; tone: 3
                    elide: Text.ElideRight
                }
            }
        }

        Item { width: 1; height: Theme.s5 }

        // ── where in the track ───────────────────────────────────────────
        Item {
            id: prog
            width: parent.width
            height: media.showProgress ? 16 : 0
            visible: media.showProgress

            readonly property real frac: media.len > 0
                ? Math.max(0, Math.min(1, media.pos / media.len)) : 0

            Text {
                renderType: media.bleed ? Theme.textCrisp : Text.QtRendering
                id: tL
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: media.fmt(media.pos)
                color: media.bleed ? Theme.mbW : Theme.keepTextDim
                font.family: media.bleed ? Theme.fUi : Theme.fMono !== undefined ? Theme.fMono : Theme.fUi
                font.features: media.bleed ? ({ "tnum": 1 }) : ({})
                font.pixelSize: Theme.tMicro
            }
            Text {
                renderType: media.bleed ? Theme.textCrisp : Text.QtRendering
                id: tR
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: media.bleed ? "-" + media.fmt(media.len - Math.min(media.len, Math.floor(media.pos)))
                                  : media.fmt(media.len)
                color: media.bleed ? Theme.mbT2 : Theme.keepTextDim
                font.family: tL.font.family
                font.features: tL.font.features
                font.pixelSize: Theme.tMicro
            }
            Item {
                id: track
                anchors {
                    left: tL.right; right: tR.left
                    leftMargin: Theme.s4; rightMargin: Theme.s4
                    verticalCenter: parent.verticalCenter
                }
                height: 12
                MbBar {
                    visible: media.bleed
                    anchors.fill: parent
                    fillW: bEase.w
                    knob: true
                    trackH: 3
                    // the same 900 ms glide as before; still under Reduce motion
                    QtObject {
                        id: bEase
                        property real w: media.bleed ? track.width * prog.frac : 0
                        Behavior on w { enabled: media.bleed && !Theme.stillMotion; NumberAnimation { duration: 900 } }
                    }
                }
                Rectangle {
                    visible: !media.bleed
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width; height: 3; radius: 1.5
                    color: Theme.soften(Theme.keepText, 0.12)
                }
                Rectangle {
                    visible: !media.bleed
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width * prog.frac; height: 3; radius: 1.5
                    color: Theme.tealGlow
                    Behavior on width { NumberAnimation { duration: 900 } }
                }
                Rectangle {
                    visible: !media.bleed
                    width: 10; height: 10; radius: 5
                    anchors.verticalCenter: parent.verticalCenter
                    x: parent.width * prog.frac - width / 2
                    color: Theme.tealGlow
                    Behavior on x { NumberAnimation { duration: 900 } }
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -Theme.s2
                    enabled: media.controlsAllowed && MediaSource.canSeek
                    visible: enabled
                    cursorShape: Qt.PointingHandCursor
                    onClicked: (m) => {
                        MediaSource.seekFraction(m.x / width);
                        media.pos = Math.max(0, Math.min(1, m.x / width)) * media.len;
                    }
                }
            }
        }

        Item { width: 1; height: buttons.visible ? Theme.s4 : 0 }

        // ── the controls, only if he asked for them ──────────────────────
        // `visible: false` AND no live MouseArea when the setting is off: a
        // hidden-but-live tap target on a lock screen would be the exact
        // hole the setting exists to close.
        Row {
            id: buttons
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.s8
            visible: media.controlsAllowed
            height: visible ? 48 : 0

            Repeater {
                model: ["prev", "toggle", "next"]
                delegate: Item {
                    id: btn
                    required property string modelData
                    readonly property bool isToggle: modelData === "toggle"
                    readonly property bool can: modelData === "prev"
                        ? MediaSource.canGoPrevious
                        : modelData === "next" ? MediaSource.canGoNext : true
                    width: isToggle ? 48 : 34
                    height: width
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: can ? 1 : 0.35

                    // BLACK FROM THE GLASS: play / pause is the one solid-white object; the others are pools
                    MbPool {
                        visible: media.bleed && !btn.isToggle
                        anchors.fill: parent
                        kind: "chip"; radius: width / 2
                        hover: area.containsMouse
                    }
                    Rectangle {
                        visible: media.bleed && btn.isToggle
                        anchors.fill: parent
                        anchors.margins: area.pressed ? 1 : 0
                        radius: width / 2
                        antialiasing: true
                        color: area.pressed ? Theme.mbT2 : area.containsMouse ? Theme.mbT1 : Theme.mbW
                        Behavior on color { enabled: Theme.mbHoverMs > 0; ColorAnimation { duration: Theme.mbHoverMs } }
                    }
                    Rectangle {
                        visible: !media.bleed
                        anchors.fill: parent
                        radius: width / 2
                        color: btn.isToggle
                            ? Theme.soften(Theme.tealGlow,
                                           area.containsMouse ? 0.26 : 0.12)
                            : Theme.soften(Theme.keepText,
                                           area.containsMouse ? 0.10 : 0)
                        border.width: btn.isToggle ? 1.5 : 0
                        border.color: Theme.soften(Theme.tealGlow, 0.55)
                        Behavior on color { ColorAnimation { duration: 120 } }
                    }
                    MediaGlyph {
                        anchors.centerIn: parent
                        name: btn.isToggle ? (media.playing ? "pause" : "play")
                                           : btn.modelData
                        size: btn.isToggle ? 18 : 15
                        color: media.bleed ? (btn.isToggle ? Theme.mbK0 : Theme.mbW)
                            : area.containsMouse || btn.isToggle
                            ? Theme.keepText : Theme.textMuted
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: media.controlsAllowed && btn.can
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (btn.modelData === "prev") MediaSource.previous();
                            else if (btn.modelData === "next") MediaSource.next();
                            else MediaSource.togglePlaying();
                        }
                    }
                }
            }
        }
    }
}
