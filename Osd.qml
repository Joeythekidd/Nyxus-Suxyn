// Nyxus Suxyn — the OSD. Volume, mute, mic mute, brightness — on screen.
//
// ── B2-c 2026-08-17 · THIS SURFACE DID NOT EXIST ───────────────────────────
//
// The OSD is named in three places as something this build has: rev 3 §4.12
// ("Volume/brightness OSD uses the §4.6 meter, centered, auto-dismiss 1800ms"),
// §6's toolkit map ("Quickshell / QML | bar, flyouts, OSD, notifications"), and
// §1.1's surface table ("Bar, popup, flyout, notification, OSD"). It was in the
// build once — as eww — and `hyprland.conf` records exactly how it left:
//
//     "The four volume/mic binds were casualties of the eww excision: each
//      chained `&& ~/.config/eww/scripts/osd-show.sh …`, and the [suxyn] pass
//      commented the WHOLE bind instead of amputating the dead OSD tail — so on
//      the owner's first hardware boot the volume keys did nothing (2026-08-08
//      finding). Restored with the working half."
//
// "The working half" is the half that changes the volume. The half that TELLS
// YOU it changed was never rebuilt, so since 2026-08-03 the volume and
// brightness keys have moved the system silently — no meter, no number, no
// indication that the key did anything at all.
//
// ── WHY THIS NEEDS NO CONFIG EDIT (ISO downloaders get it) ────────────────
//
// The keys already call `wpctl` / `brightnessctl` (both packaged). Re-chaining
// them onto a show command would mean editing `hyprland.conf` (two copies, not
// this lane) and putting the OSD's correctness in a different file from the
// OSD. Not necessary:
//
//   · VOLUME / OUTPUT MUTE — `Sys.volume` / `Sys.muted` are live Pipewire
//     bindings. `wpctl` changes the node; this surface reads the node.
//   · MIC MUTE — `Pipewire.defaultAudioSource`, same live model, same bind
//     (`wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle`).
//   · BRIGHTNESS — sysfs does not reliably inotify. Events come from
//     `udevadm monitor --subsystem-match=backlight` (UsbWatch's shape: a
//     blocking stream, not a poll). Then one `nyxus-brightness get`
//     (TRK-1321: reads go through the same device the helper writes,
//     never a bare `brightnessctl get`/`max` against brightnessctl's own
//     first-found pick). No backlight (a desktop) → the monitor never
//     starts. `nyxus-brightness` and `udevadm` are on the ISO; nothing
//     extra to download.
//
// Owner 2026-08-19: keep the bar's short notification flash; do NOT add ten
// more bar flashes. This overlay is the volume/brightness/mic feedback, like
// Windows, centred. Bar.qml is BQ and is not opened.
//
// ⚠ "centred" above was SUPERSEDED on 2026-09-14 — see the TRK-4133 block on
// the anchors below. "like Windows" was superseded again on 2026-09-16: the
// metered kinds now stand UP rather than lying sideways (TRK-4210, on `card`).
// The rest of that instruction stands: this is still the one overlay, and the
// bar still does not grow more flashes.
//
// Both looks get this identically. Nothing here hard-codes a colour — every
// tone is a Theme token that already branches on `Theme.lookMagma`, and the
// 09-16 change is geometry only, so ice and magma render the same card.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Quickshell.Io
import QtQuick

PanelWindow {
    id: root

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nyxus-osd"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    // ── WHERE THIS SITS ───────────────────────────────────────── TRK-4133 ──
    // Owner, 2026-09-14: "instead of that popping up dead center could we make
    // it show at one of the far edges to the left or right on the screen so
    // its not dead center and so its not like any other system".
    //
    // The header above still says "like Windows, centred" — that was the 08-19
    // instruction and it has now been superseded. Centre survives as a choice,
    // not as the default: it is the one placement every other desktop already
    // uses, and it parks the card over the middle of whatever you are looking
    // at, which is the worst available spot for something that fires while you
    // are working.
    //
    // A layer-shell surface with NO anchors is centred by the compositor, which
    // is how this got centred without anyone writing "centre" anywhere. Anchor
    // one edge and it pins there, still centred on the other axis — so `left`
    // alone gives left edge, vertically centred, which is exactly the ask.
    //
    // ⚠ Anchoring BOTH left and right would stretch the surface across the
    // whole screen instead of pinning it, and `card` is `centerIn: parent` —
    // it would land dead centre again, which is the thing being fixed.
    readonly property string place: Prefs.osdPosition
    anchors.left: root.place === "left"
    anchors.right: root.place === "right"
    margins.left: root.place === "left" ? Theme.osdEdgeGap : 0
    margins.right: root.place === "right" ? Theme.osdEdgeGap : 0

    // TRK-2912: the window is the card plus its bloom, not a second fixed box
    // that would keep the old frame around a smaller card. `card` is
    // `centerIn: parent` and never reads either of these back — see the note
    // on `card.width`/`card.height`.
    implicitWidth: card.width + Theme.bloomPad * 2
    implicitHeight: card.height + Theme.bloomPad * 2

    property bool shown: false
    property real _lastVol: -1
    // `message` is the pushed kind — everything else here is read from a live
    // model, so those three never need telling. See the header.
    property string kind: "volume"   // volume | brightness | mic | message
    property string msgGlyph: ""
    property string msgText: ""
    property real lastTickMs: 0
    property bool _alive: true
    property bool _destroying: false

    readonly property color markOn: Theme.stateLayer[5]
    readonly property color markHot: Theme.paintLayers.magma[5]
    readonly property color iceSeam: Theme.lookSeam

    visible: root.shown || fadeAnim.running
    mask: Region {
        item: root.shown ? card : null
    }

    // ── the way in ──────────────────────────────────────────────────────
    // `qs ipc call osd show "<glyph>" "<text>"`. Void, one line, no return —
    // the same shape every other IpcHandler in this shell uses, and the reason
    // Perf.qml gives for it (no timing hook to hang on) holds here too.
    IpcHandler {
        target: "osd"

        function show(glyph: string, text: string): void {
            root.msgGlyph = glyph || "";
            root.msgText = text || "";
            root.flash("message");
        }

        // Caps Lock. Compositors do not announce the lock state, so a key
        // bind calls this after Caps_Lock is pressed (see
        // handover/hypr-binds-proposed.conf). The keyboard's own LED is the
        // truth, and it settles a few ms after the key, hence the short wait.
        function capslock(): void {
            root.capsCheck();
        }
        // For tests and scripts: say a state without reading the LED.
        function capsshow(on: bool): void {
            root.showCaps(on);
        }
    }

    function capsCheck() {
        capsWait.restart();
    }
    function showCaps(on) {
        root.msgGlyph = "\uf062";
        root.msgText = on ? qsTr("Caps Lock on") : qsTr("Caps Lock off");
        root.flash("message");
    }
    Timer {
        id: capsWait
        interval: 70
        onTriggered: {
            capsRead.running = false;
            capsRead.running = true;
        }
    }
    Process {
        id: capsRead
        command: ["sh", "-c", "cat /sys/class/leds/*::capslock/brightness 2>/dev/null | head -n1"]
        stdout: StdioCollector {
            onStreamFinished: {
                const t = String(this.text).trim();
                if (t === "")
                    return;                  // no LED to read: say nothing
                root.showCaps(parseInt(t) > 0);
            }
        }
    }

    property bool armed: false
    Timer {
        interval: Theme.durSettle
        running: true
        onTriggered: root.armed = true
    }

    Connections {
        target: Sys
        function onVolumeChanged() {
            // Playback / cava jitter was retriggering this forever, so the
            // left-edge OSD never dismissed and ate clicks after a toast.
            if (Math.abs(Sys.volume - root._lastVol) < 0.008)
                return;
            root._lastVol = Sys.volume;
            root.flash("volume");
        }
        function onMutedChanged()  { root.flash("volume"); }
    }

    function flash(k) {
        if (!root.armed)
            return;
        if (k)
            root.kind = k;
        root.shown = true;
        dismiss.restart();
        // Volume keys repeat. One tick per burst, not one per PipeWire
        // update — the sample is ~0.1 s and stacking it is a rattle.
        if (root.kind === "volume" || root.kind === "mic") {
            var now = Date.now();
            if (now - root.lastTickMs > 180)
                root.lastTickMs = now;
        }
    }

    Timer {
        id: dismiss
        interval: 1800
        onTriggered: root.shown = false
    }

    // ── mic (live Pipewire source, same as Sys.volume for the sink) ──
    readonly property var mic: Pipewire.defaultAudioSource
    readonly property bool micMuted: (root.mic && root.mic.audio)
                                     ? root.mic.audio.muted : false
    property bool micSeen: false
    PwObjectTracker { objects: root.mic ? [root.mic] : [] }
    onMicMutedChanged: {
        if (!root.micSeen) {
            root.micSeen = true;
            return;
        }
        root.flash("mic");
    }

    // ── brightness (udev events → one nyxus-brightness read; no poll) ──
    // TRK-1321: `probe`/`get` come from the ONE helper (TRK-980) so this
    // meter always names the same device the writer picks (the largest
    // -max backlight-class node), never brightnessctl's own first-found
    // pick via a bare `brightnessctl get`/`max`.
    property string backlight: ""
    property real bright: 0
    property bool brightKnown: false
    property bool blDirty: false

    Process {
        id: blFind
        running: root._alive
        command: ["nyxus-brightness", "probe"]
        stdout: StdioCollector {
            onStreamFinished: {
                var parts = this.text.trim().split(/\s+/);
                root.backlight = (parts.length > 0 && parts[0] !== "")
                    ? parts[0] : "";
            }
        }
    }

    Process {
        id: blMon
        running: root._alive && root.backlight !== ""
        // setpriv --pdeathsig: the kernel ends this helper when the shell that started it goes away
        // (without it every shell restart left one behind; 25 had piled up by 2026-11-27).
        command: ["setpriv", "--pdeathsig", "TERM", "stdbuf", "-oL", "udevadm", "monitor", "--udev",
                  "--subsystem-match=backlight"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function (line) {
                if (line.indexOf("backlight") < 0)
                    return;
                if (blRead.running)
                    root.blDirty = true;
                else
                    blRead.running = true;
            }
        }
    }

    Process {
        id: blRead
        running: false
        command: ["nyxus-brightness", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                var n = parseInt(this.text.trim());
                if (isNaN(n))
                    return;
                var v = Math.max(0, Math.min(1, n / 100));
                var known = root.brightKnown;
                var was = root.bright;
                root.bright = v;
                root.brightKnown = true;
                if (known && Math.abs(was - v) > 0.004)
                    root.flash("brightness");
            }
        }
        onExited: function (exitCode, exitStatus) {
            if (root._destroying)
                return;
            blRead.running = false;
            if (root.blDirty) {
                root.blDirty = false;
                blRead.running = true;
            }
        }
    }

    onBacklightChanged: if (root._alive && root.backlight !== "")
                            blRead.running = true

    Component.onDestruction: {
        root._destroying = true;
        root._alive = false;
        dismiss.stop();
        blFind.running = false;
        blMon.running = false;
        blRead.running = false;
    }

    // A message has no quantity. The meter is hidden for it rather than
    // parked at zero, which would read as "off" instead of "not applicable".
    readonly property real meterValue: root.kind === "message"
        ? 0
        : root.kind === "brightness"
        ? root.bright
        : (root.kind === "mic"
           ? (root.micMuted ? 0 : 1)
           : (Sys.muted ? 0 : Math.max(0, Math.min(1, Sys.volume))))

    readonly property string glyphText: {
        if (root.kind === "message")
            return root.msgGlyph;
        if (root.kind === "brightness")
            return "";
        if (root.kind === "mic")
            return root.micMuted ? "" : "";
        return Sys.muted ? "" : (Sys.volume > 0.5 ? ""
                                : (Sys.volume > 0 ? "" : ""));
    }

    readonly property string readoutText: {
        if (root.kind === "message")
            return "";
        if (root.kind === "brightness")
            return Math.round(root.bright * 100) + "%";
        if (root.kind === "mic")
            return root.micMuted ? "OFF" : "ON";
        return Sys.muted ? "—" : Math.round(Sys.volume * 100) + "%";
    }

    // ⚠ The kind's *word* is no longer drawn — see the note beside `track`.
    // The glyph carries the kind now.

    readonly property bool silenced: (root.kind === "volume" && Sys.muted)
                                  || (root.kind === "mic" && root.micMuted)
    readonly property string pipKind: root.kind === "message" ? "off"
                                    : (root.silenced ? "magma" : "ice")
    readonly property bool pipPulse: root.shown && root.silenced

    Item {
        id: card
        anchors.centerIn: parent
        // ── THE CARD STANDS UP ─────────────────────────────────── TRK-4210 ──
        // Owner, 2026-09-16: "instead of it showing up and going sideways can
        // we make the pop up up and down".
        //
        // The three metered kinds were a 260-wide pill with the meter running
        // left-to-right along its foot. That shape fought the TRK-4133 edge
        // placement above: a wide pill pinned to a vertical edge is the one
        // orientation that reaches furthest into the screen while hugging the
        // least of the edge it is anchored to. Standing it up — 76 × 260 —
        // makes the card the same shape as the edge it lives on, and makes the
        // meter climb the way the key does.
        //
        // 76 and 260 are the old 260 and (roughly) its layout height swapped:
        // fixed either way, so the frame never breathes while the value moves.
        //
        // A MESSAGE IS NOT METERED and keeps the sideways layout. It is sized
        // by its sentence to a ceiling it elides past; a sentence has no
        // vertical reading, and standing the one kind that is actually words on
        // end would make it the hardest thing here to read.
        //
        // Text metrics and constants only — nothing below reads this item's own
        // width or height back.
        width: root.kind === "message"
               ? Math.max(260, Math.min(460, 22 + Theme.s5
                                             + msgLabel.implicitWidth
                                             + 2 * Theme.s6))
               : 76
        height: root.kind === "message"
                ? Math.max(msgGlyph.implicitHeight, msgLabel.implicitHeight)
                  + 2 * Theme.s6
                : 260
        clip: true
        transformOrigin: Item.Center

        readonly property int rad: Theme.r3

        Rectangle {
            anchors.fill: parent
            radius: card.rad
            color: Theme.elevated
            antialiasing: true
        }
        Pane {
            // Direction A floor mode "token" (owner-approved option a): every
            // FLOATING surface sits on the one floor token. This surface had none,
            // so app windows read straight through it.
            SurfaceFloor { cornerRadius: Theme.r3 }

            anchors.fill: parent
            elevation: 2
            bloomAtRest: false
            fill: Theme.panelMid
            radius: card.rad
            focusLevel: root.shown ? 0.42 : 0.12
            live: root.shown && root.kind !== "message" ? 1 : 0

            Rectangle {
                anchors.fill: parent
                radius: card.rad
                gradient: Gradient {
                    GradientStop { position: 0.00; color: Theme.swellGroundTop }
                    GradientStop { position: 0.50; color: Theme.swellGroundMid }
                    GradientStop { position: 1.00; color: Theme.swellGroundFoot }
                }
            }
            GlassEdge {
                anchors.fill: parent
                radiusTL: card.rad
                radiusTR: card.rad
                radiusBR: card.rad
                radiusBL: card.rad
                edging: 0.35
                body: 0
                wash: 0
                glaze: 0
                bleed: 0
            }
            Rectangle {
                anchors.fill: parent
                radius: card.rad
                color: "transparent"
                border.width: 1
                border.color: Theme.soften(root.iceSeam, 0.55)
                antialiasing: true
            }
        }

        opacity: root.shown ? 1 : 0
        scale: root.shown ? 1 : 0.92
        Behavior on opacity {
            NumberAnimation {
                id: fadeAnim
                duration: Theme.durRise
                easing.type: Easing.OutQuint
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: Theme.durRise
                easing.type: Easing.OutQuint
            }
        }

        // ── the metered kinds: volume, brightness, mic ──────────────────
        // Glyph on top, the meter climbing beneath it, the number at the foot.
        Item {
            visible: root.kind !== "message"
            anchors.fill: parent
            anchors.margins: Theme.s6

            Item {
                id: mark
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: 22
                height: 22

                Text {
                    renderType: Theme.textCrisp
                    id: glyph
                    anchors.fill: parent
                    text: root.glyphText
                    color: root.silenced ? root.markHot : Theme.text
                    font.family: Theme.fIcon
                    font.pixelSize: 16
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                StatusPip {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: -1
                    kind: root.pipKind
                    pulse: root.pipPulse
                }
            }

            // The foot. Anchored first in reading order because `track` spans
            // the gap between this and `mark` — it reads both, neither reads
            // it, so there is no cycle.
            Text {
                renderType: Theme.textCrisp
                id: readout
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                text: root.readoutText
                color: root.silenced ? root.markHot : Theme.textMuted
                font.family: Theme.fNum
                font.pixelSize: Theme.tCaption
                font.features: ({ "tnum": 1 })
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                clip: true
            }

            // ⚠ The kicker ("VOLUME" / "BRIGHTNESS" / "MICROPHONE") did not
            // survive the turn to vertical: at 44 px of inner width the word
            // would elide to nothing legible, and standing it on end to fit
            // would cost more than it tells you. The glyph already names the
            // kind, and mic reads ON/OFF where the other two read a percent —
            // so the three are still told apart at a glance.
            Rectangle {
                id: track
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: mark.bottom
                anchors.topMargin: Theme.s5
                anchors.bottom: readout.top
                anchors.bottomMargin: Theme.s4
                width: 6
                radius: 3
                color: Theme.soften(Theme.void_, 0.50)
                clip: true
                border.width: 1
                border.color: Theme.soften(root.iceSeam, 0.40)
                antialiasing: true

                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: parent.height * root.meterValue
                    radius: track.radius
                    color: root.markOn
                    Behavior on height {
                        NumberAnimation {
                            duration: Theme.durBase
                            easing.type: Easing.OutQuint
                        }
                    }
                }
            }
        }

        // ── a message: still sideways, because it is a sentence ─────────
        Item {
            visible: root.kind === "message"
            anchors.fill: parent
            anchors.margins: Theme.s6

            Text {
                renderType: Theme.textCrisp
                id: msgGlyph
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 22
                height: 22
                text: root.msgGlyph
                color: Theme.text
                font.family: Theme.fIcon
                font.pixelSize: 16
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }

            Text {
                renderType: Theme.textCrisp
                id: msgLabel
                anchors.left: msgGlyph.right
                anchors.leftMargin: Theme.s5
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.msgText
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
                clip: true
                verticalAlignment: Text.AlignVCenter
            }
        }
    }
}
