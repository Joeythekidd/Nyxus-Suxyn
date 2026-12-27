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
//
// ══ REDESIGN BUILD PHASE, 2026-11-28 — the port ════════════════════════════
// Order of work item 7: "OSDs above the bar, never over it". The card is now
// OsdCard.qml (the approved family: the toast's floating glass, the flyout's
// slider row, a drawn house glyph, the value in the mono face) and it sits
// ABOVE THE BOTTOM BAR, on the same baseline as the toast cards, at the
// left / centre / right that Settings ▸ Notifications still chooses. Lying
// along the bar it now lives over, it is a row again rather than a column —
// TRK-4210's own reasoning ("the same shape as the edge it lives on") applied
// to the new edge. Everything this file READS (Pipewire, the backlight, Caps
// Lock, the IPC doors) is unchanged. There was no approved render of the OSD.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick
import "SetIcons.js" as SetIcons
import "OsdMap.js" as OsdMap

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

    // ── ABOVE THE BAR, NEVER OVER IT ───────────────────── 2026-11-28 ──
    // Anchored to the bottom edge with the toasts' own margin, so the WINDOW
    // ends `s5` above the bar's top edge (the bar is `chromeH` tall and takes
    // that as its exclusive zone) and the CARD sits `bloomPad` further up —
    // the exact baseline the toast cards use. On the MSI (1080 tall): bar top
    // 1080 - 84 = 996; window bottom 1080 - (84 + 12) = 984; card bottom
    // 984 - 24 = 960, 36 px clear of the bar. No placement can put it over
    // the bar: the margin is measured from the screen edge
    // (ExclusionMode.Ignore), not from whatever else reserved space.
    // Horizontal placement is unchanged: Settings' left / centre / right
    // (`left` alone anchored = bottom-left; nothing anchored sideways =
    // bottom-centre).
    anchors.bottom: true
    margins.bottom: Theme.chromeH + Theme.s5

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

    readonly property color markOn: Theme.litState[5]
    readonly property color markHot: Theme.dangerMi
    readonly property color iceSeam: Theme.seamInk

    visible: root.shown || card.fading
    mask: Region {
        item: root.shown ? card : null
    }

    // ── the way in ──────────────────────────────────────────────────────
    // `qs ipc call osd say "<glyph>" "<text>"`. Void, one line, no return —
    // the same shape every other IpcHandler in this shell uses, and the reason
    // Perf.qml gives for it (no timing hook to hang on) holds here too.
    //
    // `say`, not `show`: `qs ipc call osd show …` never arrives, because
    // `show` is also a sub-command of `qs ipc`. The command line takes the
    // word for itself and refuses the glyph and the text ("The following
    // arguments were not expected", exit 109; with no argument at all it
    // prints this handler's function list and exits 0, measured in
    // Screensaver.qml, 2026-08-17). `show` stays for
    // `qs ipc call osd -- show …`, which does arrive
    // (tests/test_t0050_live.py runs all three).
    IpcHandler {
        id: osdIpc
        target: "osd"

        function say(glyph: string, text: string): void { show(glyph, text); }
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

        // ── more cards (audit F1) — each is called by a key bind (handover/osd-binds-proposed.conf) ──
        // Num Lock: the keyboard's LED is the truth, as for Caps Lock.
        function numlock(): void { numWait.restart(); }
        function numshow(on: bool): void { root.msgGlyph = "kb"; root.msgText = on ? qsTr("Num Lock on") : qsTr("Num Lock off"); root.flash("message"); }
        // The keyboard layout after a layout switch: "English (US)", "Polski" …
        function layout(): void { layWait.restart(); }
        function layoutshow(name: string): void { root.msgGlyph = "kb"; root.msgText = name; root.flash("message"); }
        // Keyboard backlight, read from the LED class (a percentage of its maximum).
        function kbdlight(): void { kbdWait.restart(); }
        function kbdshow(pct: int): void { root.msgGlyph = "sun"; root.msgText = pct <= 0 ? qsTr("Keyboard backlight off") : qsTr("Keyboard backlight %1%").arg(pct); root.flash("message"); }
        // The track a media key (next / previous / play-pause) landed on.
        function track(): void { trkWait.restart(); }
        function trackshow(glyph: string, text: string): void { root.msgGlyph = glyph || "music"; root.msgText = text; root.flash("message"); }
    }
    Timer { id: numWait; interval: 70; onTriggered: { numRead.running = false; numRead.running = true; } }
    Process {
        id: numRead
        command: ["sh", "-c", "cat /sys/class/leds/*::numlock/brightness"]
        stdout: StdioCollector { onStreamFinished: { const on = root.ledOn(this.text); if (on >= 0) osdIpc.numshow(on === 1); } }
    }
    Timer { id: layWait; interval: 120; onTriggered: { layRead.running = false; layRead.running = true; } }
    Process {
        id: layRead
        command: ["sh", "-c", "hyprctl devices -j"]
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null, name = "";
                try { j = JSON.parse(String(this.text)); } catch (e) { j = null; }
                var kb = j && j.keyboards ? j.keyboards : [];
                for (var i = 0; i < kb.length; i++) if (kb[i].main) name = String(kb[i].active_keymap || "");
                if (name === "" && kb.length) name = String(kb[0].active_keymap || "");
                if (name !== "") osdIpc.layoutshow(name);
            }
        }
    }
    Timer { id: kbdWait; interval: 90; onTriggered: { kbdRead.running = false; kbdRead.running = true; } }
    Process {
        id: kbdRead
        command: ["sh", "-c", "for d in /sys/class/leds/*kbd_backlight*; do [ -r \"$d/brightness\" ] && echo \"$(cat $d/brightness) $(cat $d/max_brightness)\" && break; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = String(this.text).trim().split(" ");
                if (p.length < 2 || !(parseInt(p[1]) > 0)) return;       // no keyboard backlight on this machine: say nothing
                osdIpc.kbdshow(Math.round(100 * parseInt(p[0]) / parseInt(p[1])));
            }
        }
    }
    Timer { id: trkWait; interval: 350; onTriggered: { trkRead.running = false; trkRead.running = true; } }
    Process {
        id: trkRead
        command: ["playerctl", "metadata", "--format", "{{status}}|{{artist}}|{{title}}"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = String(this.text).trim().split("|");
                if (p.length < 3 || p[2] === "") return;
                osdIpc.trackshow(p[0] === "Paused" ? "pause" : "play", (p[1] !== "" ? p[1] + " \u2014 " : "") + p[2]);
            }
        }
    }

    function capsCheck() {
        capsWait.restart();
    }
    // What the lock lights say, one line per keyboard: 1 = on, 0 = off, -1 = there is no light to read.
    // On when ANY keyboard's light is on. It read only the first line before, and with a second keyboard
    // (a dock, a wireless receiver) the first one listed can be a light nothing drives, which always says 0.
    function ledOn(text) {
        var rows = String(text === undefined || text === null ? "" : text).split("\n"), seen = false, on = false;
        for (var i = 0; i < rows.length; i++) {
            var t = rows[i].trim();
            if (t === "" || isNaN(parseInt(t))) continue;
            seen = true;
            if (parseInt(t) > 0) on = true;
        }
        return !seen ? -1 : on ? 1 : 0;
    }
    function showCaps(on) {
        // the keyboard glyph: a bare up-arrow read as a typed "↑" beside the text (the verifier's
        // round-1 point), and it is not a Caps Lock mark anyone would recognise
        root.msgGlyph = "kb";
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
        command: ["sh", "-c", "cat /sys/class/leds/*::capslock/brightness 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const on = root.ledOn(this.text);
                if (on < 0)
                    return;                  // no LED to read: say nothing
                root.showCaps(on === 1);
            }
        }
    }

    // a layout switch announces itself: no key bind needed (Hyprland sends `activelayout>>keyboard,layout`)
    // ONLY A CHANGE IS SAID (owner, live, 2026-12-18). Hyprland sends that event again, with the same layout,
    // every time an input device wakes or is plugged in, and each one put "KEYBOARD · English (US)" on the bar.
    // So the layout each keyboard was last heard with is kept, and a keyboard is announced only when its
    // layout is not the one it had. A keyboard heard for the first time says nothing: that is a device
    // arriving, not a switch. `layouts` is filled once at the start (below), so the first real switch is said.
    property var layouts: ({})
    property int layoutsSaid: 0                    // read-out: how many layout notes were really shown
    function layoutHeard(dev, nm) {
        dev = String(dev || ""); nm = String(nm || "");
        if (nm === "") return false;
        var prev = root.layouts[dev];
        root.layouts[dev] = nm;
        if (prev === undefined || prev === nm || !root.armed) return false;
        root.layoutsSaid += 1;
        osdIpc.layoutshow(nm);
        return true;
    }
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            if (ev.name !== "activelayout") return;
            var i = String(ev.data).indexOf(",");
            if (i >= 0) root.layoutHeard(String(ev.data).substring(0, i), String(ev.data).substring(i + 1));
            else root.layoutHeard("", String(ev.data));
        }
    }
    // the layouts as they are when the shell starts: asked once, and only where there is a Hyprland to ask
    Process {
        id: laySeed
        running: (Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || "") !== ""
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = null; }
                var kb = j && j.keyboards ? j.keyboards : [];
                for (var i = 0; i < kb.length; i++)
                    if (root.layouts[String(kb[i].name || "")] === undefined)        // first heard = learned, never said
                        root.layoutHeard(String(kb[i].name || ""), String(kb[i].active_keymap || ""));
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
        // T-0030: a power-mode change is a hardware reading too. It never had a card and still has none:
        // it is said only on the bar's stage (switch off, or no bar in view: nothing new appears). Not in
        // the first seconds of a session, when the mode is merely being read for the first time.
        function onPowerProfileChanged() {
            if (!root.micArmed || !Prefs.stageLive)
                return;
            var p = String(Sys.powerProfile || "");
            if (p === "")
                return;
            root.msgGlyph = "power";
            root.msgText = p === "power-saver" ? qsTr("Power saver")
                         : p === "performance" ? qsTr("Performance") : qsTr("Balanced");
            root.flash("message");
        }
    }

    function flash(k) {
        if (!root.armed)
            return;
        if (k)
            root.kind = k;
        // T-0030: with a bar in view the reading goes on the bar's stage and no card opens.
        if (Prefs.stageLive) {
            root.shown = false;
            dismiss.stop();
            Prefs.stageOsd(root.stageLabel(), root.stageText(), root.stageLevel());
            return;
        }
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

    // ── what the bar's stage is told (T-0030) ───────────────────────────────
    // The same readings the card shows, as words: a short label, the value, and a level for the hairline
    // (below 0 = this reading has no level, e.g. Caps Lock).
    function stageLabel() {
        if (root.kind === "volume") return qsTr("VOLUME");
        if (root.kind === "brightness") return qsTr("BRIGHTNESS");
        if (root.kind === "mic") return qsTr("MICROPHONE");
        var g = String(root.msgGlyph || "");
        if (g === "kb") return qsTr("KEYBOARD");
        if (g === "sun") return qsTr("KEYBOARD LIGHT");
        if (g === "play" || g === "pause" || g === "music") return qsTr("MEDIA");
        if (g === "power") return qsTr("POWER MODE");
        return qsTr("SYSTEM");
    }
    function stageText() {
        if (root.kind === "message") return String(root.msgText || "");
        if (root.kind === "mic") return root.micMuted ? qsTr("Muted") : qsTr("On");
        if (root.kind === "volume" && Sys.muted) return qsTr("Muted");
        return root.readoutText;
    }
    function stageLevel() {
        if (root.kind === "volume" || root.kind === "brightness")
            return root.meterValue;
        return -1;
    }

    Timer {
        id: dismiss
        interval: 1800
        onTriggered: { root.shown = false; }
    }

    // ── mic (live Pipewire source, same as Sys.volume for the sink) ──
    readonly property var mic: Pipewire.defaultAudioSource
    readonly property bool micMuted: (root.mic && root.mic.audio)
                                     ? root.mic.audio.muted : false
    // 2026-12-12: the mic reads "unmuted" until PipeWire hands over the real (saved) state, so a mic
    // that was already muted at logout flashed the "silenced" card a second after login. State
    // changes in the first seconds after the shell starts are the restore, not a key press.
    property bool micArmed: false
    Timer { interval: 6000; running: true; onTriggered: root.micArmed = true }
    PwObjectTracker { objects: root.mic ? [root.mic] : [] }
    onMicMutedChanged: {
        if (!root.micArmed)
            return;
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

    // The house glyph for the kind (drawn by OsdGlyph; never an icon-font
    // character). A message's glyph arrives over IPC: a house glyph name is
    // used as given, a legacy Font Awesome character is drawn as its house twin
    // (SetIcons.faGlyph, the same map Settings uses), anything else is "info".
    readonly property string glyphName: {
        if (root.kind === "message") {
            var g = String(root.msgGlyph || "");
            if (g.length > 1)
                return g;
            return SetIcons.faGlyph(g) || "info";
        }
        return OsdMap.glyph(root.kind, Sys.muted, Sys.volume, root.micMuted, root.bright);
    }

    readonly property string readoutText: OsdMap.readout(root.kind, Sys.muted, Sys.volume, root.micMuted, root.bright)

    // The kind's *word* is not drawn (since the 09-16 vertical card): the
    // glyph carries the kind, and mic reads ON/OFF where the other two read a
    // percent, so the three are told apart at a glance.

    readonly property bool silenced: OsdMap.silenced(root.kind, Sys.muted, root.micMuted)
    // (The status pip that sat on the glyph's corner is gone: on a 16 px drawn
    // glyph it covered a third of it, and the ember glyph, the struck-through
    // glyph, the empty meter and the readout already say "silenced".)

    OsdCard {
        id: card
        anchors.centerIn: parent
        kind: root.kind
        value: root.meterValue
        readout: root.readoutText
        glyph: root.glyphName
        device: root.kind === "brightness" ? qsTr("Built-in display") : root.kind === "mic" ? (root.mic && (root.mic.description || root.mic.nickname) ? String(root.mic.description || root.mic.nickname) : "") : Sys.sinkLabel(Sys.sink)
        message: root.msgText
        silenced: root.silenced
        shown: root.shown
        still: Prefs.reducedMotion
    }
}
