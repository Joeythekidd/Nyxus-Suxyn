pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Sound.   MODULE 5.
//
// PipeWire through Quickshell.Services.Pipewire. Nodes classified by
// media.class. PwObjectTracker is required or volume reads 0.
//
// DIRECTION A (Settings batch 1, 2026-11-28): one column of sections, every
// control inside its own row. What changed against the page before it:
//   · ONE "Output" section. The page drew two (the summary row, then the
//     devices), and the summary said "Output on · Microphone live" from Sys
//     while the device list below came from the raw node list and could say
//     "No output device found" at the same moment. The output rows now read
//     ONE source, the one the flyout's picker reads: Sys.audioSinks / Sys.sink
//     / Sys.playbackSink (the hardware sink behind Easy Effects). With no
//     device, the section is that one row and nothing else.
//   · The volume slider is the Volume row's own control (it was a second,
//     loose slider under a row that already showed the level). It runs to
//     100%: Sys.setVolume clamps there, so the "up to 150%" the old row
//     promised never reached the speakers.
//   · Inputs: the default microphone is chosen in one row, its level is one
//     row, and every microphone has its own row with an on / muted switch.
//   · Each app is one row with its level slider (right-click mutes it).
//   · The test buttons sit in rows under Interface sounds (they were loose
//     buttons under a second "System sounds" heading).
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Sound")
    blurb: qsTr("Output, input and the volume of each app.")

    // A command that fails says so in ONE banner at the top of the page, in the row family
    // (SetPage's own failure note is loose amber text above the first section; batch 1 retires it
    // on this page). The note clears itself when the same command next succeeds.
    property var problems: []
    function problem(code, msg) {
        if (code !== 0) {
            if (page.problems.indexOf(msg) < 0)
                page.problems = page.problems.concat([msg]);
        } else {
            page.problems = page.problems.filter(function (x) { return x !== msg; });
        }
    }
    SetBanner {
        visible: page.problems.length > 0
        text: page.problems.join(" · ")
    }

    // TRK-3435 — shipped-first PATH through `env`, so argv never crosses a
    // shell. Same form as Bar.qml's zone menu; HardwareCaps.qml carries the
    // ruling.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    function _label(n) {
        if (!n)
            return "";
        var p = n.properties || {};
        var app = p["application.name"] || p["node.nick"];
        if (app)
            return String(app);
        return String(n.description || n.nickname || n.name || "Audio");
    }

    function _nodeKey(n) {
        if (!n)
            return "";
        var p = n.properties || {};
        return String(n.name || p["node.name"] || n.id || page._label(n));
    }

    // ── INPUT: single source of truth from Sys (microphones + real mic apps) ─
    readonly property var sources: Sys.audioSources || []
    readonly property var recording: Sys.appInputStreams || []
    readonly property var defaultSource: Sys.source

    PwObjectTracker {
        objects: Sys.audioTestMode ? [] : (Pipewire.nodes ? Pipewire.nodes.values : [])
    }

    function _pctN(n) {
        if (!n || !n.audio)
            return 0;
        return Math.round(n.audio.volume * 100);
    }
    function _muted(n) { return !!(n && n.audio && n.audio.muted); }

    // ── OUTPUT: the one source (Sys, as the flyout's picker reads it) ─────
    readonly property var outputs: Sys.audioSinks || []
    readonly property bool hasOutput: page.outputs.length > 0 && Sys.playbackSink !== null
                                      && Sys.playbackSink !== undefined
    readonly property string outputName: Sys.sink ? Sys.sinkLabel(Sys.sink) : ""
    function _outputNames() { return page._outputOptions(); }
    function _outputOptions() {
        var out = [];
        for (let i = 0; i < page.outputs.length; ++i) {
            const l = Sys.sinkLabel(page.outputs[i]);
            if (l !== "")
                out.push({ value: l, label: l });
        }
        return out;
    }
    function _volumeGlyph(v, muted) {
        if (muted || v <= 0.001) return "sound-off";
        if (v < 0.34) return "sound-low";
        if (v < 0.67) return "sound-mid";
        return "sound-high";
    }

    // ── INPUT: deduplicated physical microphones from Sys ────────────────
    readonly property var sourceFaces: Sys.audioSources || []
    function _sourceOptions() {
        var out = [];
        for (let i = 0; i < page.sourceFaces.length; ++i) {
            const n = page.sourceFaces[i];
            const l = Sys.sourceLabel(n);
            const k = String(n.name || "");
            if (l !== "" && k !== "")
                out.push({ value: k, label: l });
        }
        return out;
    }

    // The plural said properly, never "1 apps".
    function _apps(n) { return n === 1 ? qsTr("1 app") : qsTr("%1 apps").arg(n); }

    LiveMark { id: muteMark; visible: false; actual: Sys.muted }

    // ══ settings-hub-1211 · THE HERO (black from the glass): the speaker, its level and what is coming out of it ══
    // The volume and mute live here, so the Output section below keeps only what is not already up here.
    property bool micTest: false
    Timer { interval: 15000; running: page.micTest; onTriggered: page.micTest = false }
    // what kind of thing the current output is, by the same words Sys.sinkLabel reads (and the device's own form
    // factor when PipeWire reports one): "headphones" | "monitor" (HDMI / DisplayPort) | "speaker"
    // the icon name BlueZ gives the device behind a Bluetooth output ("audio-headphones", "audio-card", ...), "" if none.
    // The output's node name carries the device's address: bluez_output.AA_BB_CC_DD_EE_FF.1
    function outBtIcon(n) {
        var m = /bluez_(?:output|sink)\.([0-9A-Fa-f]{2}(?:_[0-9A-Fa-f]{2}){5})/.exec(String(n && n.name || ""));
        if (!m) return "";
        var addr = m[1].replace(/_/g, ":").toUpperCase();
        var a = Sys.btAdapter, list = a && a.devices ? (a.devices.values || a.devices) : null;
        if (!list) return "";
        for (var i = 0; i < list.length; i++)
            if (String(list[i].address || "").toUpperCase() === addr) return String(list[i].icon || "");
        return "";
    }
    readonly property string outKind: page.hasOutput ? page.kindOf(Sys.playbackSink) : "speaker"
    // the output is chosen by picture (SetPick) while the list is short enough to stand in one row
    readonly property bool pickOut: Theme.mxBleed && page.hasOutput && page.outputs.length <= 6
    function _outputPicks() {
        var out = [], art = { headphones: "out-headphones", monitor: "out-display", speaker: "out-speaker" };
        for (let i = 0; i < page.outputs.length; ++i) {
            const l = Sys.sinkLabel(page.outputs[i]);
            if (l !== "") out.push({ value: l, label: l, art: art[page.kindOf(page.outputs[i])] });
        }
        return out;
    }
    function chooseOutput(v) {
        for (let i = 0; i < page.outputs.length; ++i)
            if (Sys.sinkLabel(page.outputs[i]) === String(v)) {
                Sys.setSink(page.outputs[i]);
                DiagnosticBus.append("wpctl: default sink " + String(v));
                return;
            }
    }
    function kindOf(n) {
        if (!n) return "speaker";
        var form = String((n.properties && n.properties["device.form-factor"]) || "").toLowerCase();
        var lab = (String(n.description || "") + " " + String(n.nickname || "") + " " + String(n.name || "")).toLowerCase();
        if (form === "headphone" || form === "headset" || form === "hands-free" || lab.indexOf("headphone") >= 0 || lab.indexOf("headset") >= 0 || lab.indexOf("earbud") >= 0)
            return "headphones";
        // a Bluetooth output rarely says what it is in its name ("WH-1000XM4"): ask the Bluetooth device it belongs to
        if (/headset|headphone/.test(page.outBtIcon(n))) return "headphones";
        if (lab.indexOf("hdmi") >= 0 || lab.indexOf("displayport") >= 0) return "monitor";
        return "speaker";
    }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            // sound-out-1212: the picture is the thing the sound really comes out of (headphones, a display, speakers)
            art: page.outKind; artState: ({ v: Math.round(Sys.volume * 100) / 100, vol: Math.round(Sys.volume * 100) / 100, on: page.hasOutput && !Sys.muted })
            title: page.hasOutput ? Sys.sinkLabel(Sys.playbackSink) : qsTr("No output device")
            status: !page.hasOutput ? qsTr("Silent") : Sys.muted ? qsTr("Muted") : (Sys.appStreams || []).length > 0 ? qsTr("Playing") : qsTr("Ready")
            statusTone: !page.hasOutput || Sys.muted ? "dim" : "ok"
            sub: !page.hasOutput ? qsTr("The sound service reports no speakers or headphones")
                 : (Sys.appStreams || []).length > 0 ? qsTr("From %1").arg((Sys.appStreams || []).map(function (n) { return Sys.streamLabel(n); }).filter(function (x, i, a) { return a.indexOf(x) === i; }).slice(0, 3).join(", "))
                 : page.outputs.length > 1 ? qsTr("%1 places sound can go · nothing is playing").arg(page.outputs.length) : qsTr("Nothing is playing")
            reads: [
                { label: qsTr("Output"), value: page.hasOutput ? String(Math.round(Sys.volume * 100)) : "", unit: "%", frac: page.hasOutput ? Sys.volume : 0, note: !page.hasOutput ? qsTr("no device") : Sys.muted ? qsTr("Muted, nothing plays") : Sys.volume >= 0.85 ? qsTr("Loud") : Sys.volume < 0.15 ? qsTr("Very quiet") : "" },
                { label: qsTr("Microphone"), value: page.defaultSource && page.defaultSource.audio && page.sources.length > 0 ? (page._muted(page.defaultSource) ? qsTr("Muted") : String(page._pctN(page.defaultSource))) : qsTr("None"),
                  unit: page.defaultSource && page.sources.length > 0 && !page._muted(page.defaultSource) ? "%" : "", frac: page.defaultSource && page.sources.length > 0 && !page._muted(page.defaultSource) ? Math.min(1, page._pctN(page.defaultSource) / 100) : -1,
                  note: page.recording.length > 0 ? qsTr("%1 listening").arg(page._apps(page.recording.length)) : page.sources.length > 0 ? qsTr("Nobody is listening") : qsTr("No microphone connected"), hot: page.recording.length > 0, hotText: qsTr("IN USE") },
                { label: qsTr("Playing"), value: String((Sys.appStreams || []).length), unit: (Sys.appStreams || []).length === 1 ? qsTr("app") : qsTr("apps"), note: (Sys.appStreams || []).length > 0 ? Sys.streamLabel(Sys.appStreams[0]) : qsTr("Nothing is playing") }
            ]
            live: ColumnLayout {
                visible: page.hasOutput
                Layout.fillWidth: true
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true; spacing: Theme.s4
                    SetButton { icon: Sys.muted ? "sound-off" : page._volumeGlyph(Sys.volume, false); tip: Sys.muted ? qsTr("Unmute") : qsTr("Mute"); onClicked: { muteMark.request(!Sys.muted); Sys.toggleMute(); } }
                    SetSlider { Layout.fillWidth: true; Layout.preferredWidth: 200; tone: page.tone; logAs: "sound_output_volume"; from: 0; to: 1; snap: 0.01; value: Sys.volume
                        format: function (v) { return Math.round(v * 100) + "%"; } onMoved: function (v) { Sys.setVolume(v); } }
                }
                SetMeter { Layout.fillWidth: true; node: Sys.audioTestMode ? null : Sys.playbackSink; live: page.hasOutput && !Sys.muted && (Sys.appStreams || []).length > 0 }
            }
            SetButton { visible: page.sources.length > 0; text: page.micTest ? qsTr("Stop the test") : qsTr("Test the microphone"); icon: "mic"; onClicked: page.micTest = !page.micTest }
            SetButton { text: qsTr("Bluetooth speakers"); icon: "bt"; onClicked: Bus.openSettings("bluetooth") }
        }
    }
    // the microphone test: it listens for 15 seconds, only when asked, and shows what it hears
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed && page.micTest; visible: active
        sourceComponent: SetCard {
            heading: qsTr("Microphone test")
            SetRow { icon: "mic"; title: qsTr("Say something"); sub: qsTr("The bar moves when %1 hears you. Nothing is recorded; the test ends by itself.").arg(page._label(page.defaultSource))
                SetMeter { width: 200; bars: 28; node: Sys.audioTestMode ? null : page.defaultSource; live: page.micTest } }
        }
    }

    // ══ settings-centrepieces-1212 · THE SPEAKER TEST ══
    // A short bell from the left, the right or both, through the current output. The sound is made on the spot
    // (a soft 660 Hz bell, 1.1 s, a quarter of full level) with one channel left silent, then played like any other sound.
    readonly property int outChannels: {
        var a = Sys.playbackSink && Sys.playbackSink.audio ? Sys.playbackSink.audio.channels : null;
        return a && a.length > 0 ? a.length : 2;
    }
    property string spkPlaying: ""
    readonly property string spkScript: [
        "import math, os, struct, subprocess, sys, wave",
        "w = sys.argv[1]",
        "d = os.environ.get('XDG_RUNTIME_DIR')",
        "if w not in ('left', 'right', 'both') or not d: sys.exit(2)",
        "p = os.path.join(d, 'nyxus-speaker-test-' + w + '.wav')",
        "r = 48000; b = bytearray()",
        "for i in range(int(r * 1.1)):",
        "    t = i / r; e = min(1.0, t / 0.01) * math.exp(-3.2 * t)",
        "    s = int(32767 * 0.25 * e * (math.sin(2 * math.pi * 660 * t) + 0.3 * math.sin(2 * math.pi * 1320 * t)) / 1.3)",
        "    b += struct.pack('<hh', 0 if w == 'right' else s, 0 if w == 'left' else s)",
        "f = wave.open(p, 'wb'); f.setnchannels(2); f.setsampwidth(2); f.setframerate(r); f.writeframes(bytes(b)); f.close()",
        "for c in (['paplay', p], ['pw-play', p]):",
        "    try:",
        "        if subprocess.call(c) == 0: sys.exit(0)",
        "    except OSError: pass",
        "sys.exit(1)"
    ].join("\n")
    function playSide(w) {
        if (chanTest.running || !page.hasOutput) return;
        page.spkPlaying = String(w);
        chanTest.command = ["env", page.execPath, "python3", "-c", page.spkScript, String(w)];
        chanTest.running = true;
        console.log("Sound: speaker test · " + String(w));
    }
    Process {
        id: chanTest
        running: false
        stderr: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() !== "")
                    console.warn("Sound: speaker test — " + String(this.text).trim());
            }
        }
        onExited: function (code) { page.spkPlaying = ""; page.problem(code, qsTr("Could not play the test sound.")); }
    }
    SetCard {
        visible: Theme.mxBleed
        heading: qsTr("Speaker test"); bare: true
        SetSpeakerStage {
            stereo: page.outChannels >= 2
            playing: page.spkPlaying
            hasOutput: page.hasOutput
            muted: Sys.muted
            volume: Sys.volume
            outputName: page.hasOutput ? Sys.sinkLabel(Sys.playbackSink) : ""
            node: Sys.audioTestMode ? null : Sys.playbackSink
            onPlay: function (which) { page.playSide(which); }
            onUnmute: { if (Sys.muted) { muteMark.request(false); Sys.toggleMute(); } }
        }
        // sound-balance-1212: lean the sound to one side (a speaker that sits further away, an ear that hears less)
        SetRow {
            visible: page.hasOutput && Sys.canBalance
            icon: "sound-high"
            title: qsTr("Balance")
            sub: Sys.balance === 0 ? qsTr("Centred · both sides play at the same level")
               : Sys.balance < 0 ? qsTr("Leaning left · the right side plays at %1%").arg(Math.round((1 + Sys.balance) * 100))
                                 : qsTr("Leaning right · the left side plays at %1%").arg(Math.round((1 - Sys.balance) * 100))
            // side by side: the way back to the centre stands to the left of the rail, never on it
            Row {
                spacing: Theme.s5
                SetButton { anchors.verticalCenter: parent.verticalCenter; visible: Sys.balance !== 0; small: true; ghost: true; text: qsTr("Centre"); onClicked: Sys.setBalance(0) }
                SetBalance { width: 240; value: Sys.balance; onMoved: function (b) { Sys.setBalance(b); } }
            }
        }
    }

    // ══ OUTPUT ═══════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Output")
        summary: !page.hasOutput ? "" : (Sys.muted ? qsTr("Muted") : qsTr("On"))
        summaryTone: Sys.muted ? "warn" : "ok"
        tone: page.tone
        note: page.hasOutput
              ? qsTr("The same output, volume and mute as the flyout.")
              : qsTr("No sound outputs were found at all. That is a problem with the sound service rather than a setting.")

        SetRow {
            visible: !page.hasOutput && !Theme.mxBleed
            icon: "sound-off"
            title: qsTr("No output device found")
            sub: qsTr("The sound service reports no speakers or headphones")
        }

        // sound-out-1212: the output is chosen by PICTURE: one tile per place the sound can go, drawn as what it is
        // (speakers, headphones, a display), the one in use lit and marked. Left / Right move the choice.
        Item {
            visible: page.pickOut
            Layout.fillWidth: true
            implicitHeight: outPick.implicitHeight + 2 * Theme.s5
            SetPick {
                id: outPick
                x: Theme.s5; y: Theme.s5
                tone: page.tone
                readonly property int n: Math.max(1, page.outputs.length)
                tileW: Math.max(84, Math.min(132, Math.floor((parent.width - 2 * Theme.s5 - (n - 1) * Theme.s4) / n)))
                options: page._outputPicks()
                value: page.outputName
                Accessible.name: qsTr("Output device")
                onChosen: function (v) {
                    page.chooseOutput(v);
                    // the tile that is lit is the output really in use, never just the one clicked
                    outPick.value = Qt.binding(function () { return page.outputName; });
                }
            }
        }
        SetRow {
            visible: page.hasOutput && !page.pickOut
            icon: "speaker"
            title: qsTr("Output device")
            sub: qsTr("Where sound plays")

            SetChoice {
                id: outChoice
                tone: page.tone
                segmentLimit: 0
                options: page._outputOptions()
                value: page.outputName
                // SetChoice.select() assigns `value`, which would sever the binding above; this keeps the
                // chip following the system default when it changes elsewhere or the device is unplugged.
                Binding { target: outChoice; property: "value"; value: page.outputName }
                onChosen: function (v) { page.chooseOutput(v); }
            }
        }

        SetRow {
            visible: page.hasOutput && !Theme.mxBleed
            icon: page._volumeGlyph(Sys.volume, Sys.muted)
            title: qsTr("Volume")
            sub: Sys.muted ? qsTr("Muted · the level comes back when you unmute")
                           : (Sys.playbackSink ? qsTr("On %1").arg(Sys.sinkLabel(Sys.playbackSink)) : "")

            SetSlider {
                width: 220
                tone: page.tone
                logAs: "sound_output_volume"
                from: 0; to: 1; snap: 0.01
                value: Sys.volume
                format: function (v) { return Math.round(v * 100) + "%"; }
                onMoved: function (v) { Sys.setVolume(v); }
            }
        }

        SetRow {
            visible: page.hasOutput && !Theme.mxBleed
            icon: Sys.muted ? "sound-off" : "sound-high"
            title: qsTr("Mute")
            sub: Sys.muted ? qsTr("On · nothing plays") : qsTr("Off · sound plays")

            SetSwitch {
                tone: page.tone
                checked: Sys.muted
                pending: muteMark.pending
                failed: muteMark.failed
                onToggled: function (v) {
                    muteMark.request(v);
                    Sys.toggleMute();
                    DiagnosticBus.logSwitch("mute", v);
                }
            }
        }
    }

    // ══ INPUT ════════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Input")
        summary: page.recording.length > 0 ? qsTr("%1 listening").arg(page._apps(page.recording.length)) : ""
        summaryTone: "warn"
        tone: page.tone
        note: qsTr("Every microphone, not only the default, so you can mute the one that hisses.")

        SetRow {
            visible: page.sources.length === 0
            icon: "mic-off"
            title: qsTr("No microphone found")
            sub: qsTr("No microphone or line-in is connected")
        }

        SetRow {
            visible: page.sourceFaces.length > 1
            icon: "mic"
            title: qsTr("Input device")
            sub: qsTr("The microphone apps use")

            SetChoice {
                id: inDevChoice
                tone: page.tone
                segmentLimit: 0
                options: page.sourceFaces.map(function (n) { return { value: page._nodeKey(n), label: page._label(n) }; })
                value: page._nodeKey(page.defaultSource)
                Binding { target: inDevChoice; property: "value"; value: page._nodeKey(page.defaultSource) }
                onChosen: function (v) {
                    for (let i = 0; i < page.sourceFaces.length; ++i)
                        if (page._nodeKey(page.sourceFaces[i]) === String(v)) {
                            Sys.setSource(page.sourceFaces[i]);
                            DiagnosticBus.append("wpctl: default source " + page._label(page.sourceFaces[i]));
                            return;
                        }
                }
            }
        }

        SetRow {
            visible: page.defaultSource !== null && page.defaultSource !== undefined
                     && !!page.defaultSource.audio && page.sources.length > 0
            icon: page._muted(page.defaultSource) ? "mic-off" : "mic"
            title: qsTr("Input level")
            sub: page.defaultSource ? qsTr("On %1").arg(page._label(page.defaultSource)) : ""

            SetSlider {
                width: 220
                tone: page.tone
                from: 0; to: 1.5; snap: 0.01
                value: page.defaultSource && page.defaultSource.audio ? page.defaultSource.audio.volume : 0
                format: function (v) { return Math.round(v * 100) + "%"; }
                onMoved: function (v) {
                    if (page.defaultSource && page.defaultSource.audio)
                        page.defaultSource.audio.volume = v;
                }
            }
        }

        // every microphone: on, or muted
        Repeater {
            model: page.sourceFaces
            delegate: SetRow {
                id: srcRow
                required property var modelData
                icon: page._muted(srcRow.modelData) ? "mic-off" : "mic"
                title: page._label(srcRow.modelData)
                sub: (srcRow.modelData === page.defaultSource ? qsTr("Default") + " · " : "")
                     + (page._muted(srcRow.modelData) ? qsTr("Muted") : qsTr("Live · level %1%").arg(page._pctN(srcRow.modelData)))

                SetSwitch {
                    tone: page.tone
                    checked: !page._muted(srcRow.modelData)
                    onToggled: function (v) {
                        if (srcRow.modelData.audio)
                            srcRow.modelData.audio.muted = !v;
                    }
                }
            }
        }
    }

    // ══ APPLICATIONS ═════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Applications")
        tone: page.tone
        note: qsTr("Each app keeps its own level. It is remembered, so ")
              + qsTr("turning one down here stays turned down the next time it runs.")

        SetRow {
            visible: (Sys.appStreams || []).length === 0
            icon: "media"
            title: qsTr("Nothing is playing")
            sub: qsTr("Apps appear here while they make sound")
        }

        Repeater {
            model: Sys.appStreams || []
            delegate: SetRow {
                id: appRow
                required property var modelData
                readonly property bool muted: !!(appRow.modelData.audio && appRow.modelData.audio.muted)
                readonly property string saved: Sys.appRouteFor(appRow.modelData)
                readonly property var savedSink: appRow.saved !== "" ? Sys.sinkByName(appRow.saved) : null
                icon: appRow.muted ? "sound-off" : "media"
                title: Sys.streamLabel(appRow.modelData)
                sub: appRow.muted ? qsTr("Muted · right-click to unmute")
                     : (appRow.saved !== "" && !appRow.savedSink ? qsTr("Output not connected · using default")
                        : (Sys.streamDetail(appRow.modelData) !== "" ? Sys.streamDetail(appRow.modelData)
                                                                      : qsTr("Playing")))
                menuRows: [{ label: appRow.muted ? qsTr("Unmute") : qsTr("Mute"),
                             action: function () { Sys.toggleStreamMute(appRow.modelData); } }]

                Row {
                    id: appCtl
                    spacing: Theme.s4
                    // Q-023 aud-devices: which output this app plays on, remembered by app name.
                    SetChoice {
                        id: routeChoice
                        visible: page.outputs.length > 1 || appRow.saved !== ""
                        anchors.verticalCenter: appCtl.verticalCenter
                        tone: page.tone
                        segmentLimit: 0
                        options: [{ value: "", label: qsTr("System default") }].concat(page._outputNames())
                        value: appRow.savedSink ? Sys.sinkLabel(appRow.savedSink) : ""
                        Binding { target: routeChoice; property: "value"; value: appRow.savedSink ? Sys.sinkLabel(appRow.savedSink) : "" }
                        onChosen: function (v) {
                            if (String(v) === "") { Sys.routeStream(appRow.modelData, null); return; }
                            for (let i = 0; i < page.outputs.length; ++i)
                                if (Sys.sinkLabel(page.outputs[i]) === String(v)) {
                                    Sys.routeStream(appRow.modelData, page.outputs[i]);
                                    DiagnosticBus.append("pw: " + Sys.streamLabel(appRow.modelData) + " -> " + String(v));
                                    return;
                                }
                        }
                    }
                    SetSlider {
                        anchors.verticalCenter: appCtl.verticalCenter
                        width: 200
                        tone: page.tone
                        from: 0; to: 1; snap: 0.01
                        value: appRow.modelData.audio ? appRow.modelData.audio.volume : 0
                        format: function (v) { return Math.round(v * 100) + "%"; }
                        onMoved: function (v) { Sys.setStreamVolume(appRow.modelData, v); }
                    }
                }
            }
        }
    }

    // ══ APPS USING THE MICROPHONE (P1-4) ═════════════════════════════════
    SetCard {
        heading: qsTr("Apps using the microphone")
        summary: page.recording.length > 0 ? qsTr("%1 listening").arg(page._apps(page.recording.length)) : ""
        summaryTone: "warn"
        tone: page.tone
        note: qsTr("Choose which microphone each app listens to and its input level. Choices are remembered the next time that app runs.")

        SetRow {
            visible: page.recording.length === 0
            icon: "mic"
            title: qsTr("Nothing is listening")
            sub: qsTr("Apps appear here while they use a microphone")
        }

        Repeater {
            model: page.recording
            delegate: SetRow {
                id: inRow
                required property var modelData
                readonly property bool muted: !!(inRow.modelData.audio && inRow.modelData.audio.muted)
                readonly property string saved: Sys.appInputRouteFor(inRow.modelData)
                readonly property var savedSource: inRow.saved !== "" ? Sys.sourceByName(inRow.saved) : null
                icon: inRow.muted ? "mic-off" : "mic"
                title: Sys.streamLabel(inRow.modelData)
                sub: inRow.muted ? qsTr("Muted · right-click to unmute")
                     : (inRow.saved !== "" && !inRow.savedSource ? qsTr("Microphone not connected · using default")
                        : (Sys.streamDetail(inRow.modelData) !== "" ? Sys.streamDetail(inRow.modelData)
                                                                    : qsTr("Listening")))
                menuRows: [{ label: inRow.muted ? qsTr("Unmute") : qsTr("Mute"),
                             action: function () { Sys.toggleStreamMute(inRow.modelData); } }]

                Row {
                    id: inCtl
                    spacing: Theme.s4
                    // P1-4: which microphone this app listens to, remembered by app name.
                    SetChoice {
                        id: inRouteChoice
                        visible: page.sourceFaces.length > 1 || inRow.saved !== ""
                        anchors.verticalCenter: inCtl.verticalCenter
                        tone: page.tone
                        segmentLimit: 0
                        options: [{ value: "", label: qsTr("System default") }].concat(page._sourceOptions())
                        value: inRow.savedSource ? String(inRow.savedSource.name || "") : ""
                        Binding { target: inRouteChoice; property: "value"; value: inRow.savedSource ? String(inRow.savedSource.name || "") : "" }
                        onChosen: function (v) {
                            const src = String(v) === "" ? null : Sys.sourceByName(String(v));
                            Sys.routeInputStream(inRow.modelData, src);
                            DiagnosticBus.append("pw-in: " + Sys.streamLabel(inRow.modelData) + " <- " + (src ? Sys.sourceLabel(src) : "default"));
                        }
                    }
                    SetSlider {
                        anchors.verticalCenter: inCtl.verticalCenter
                        width: 200
                        tone: page.tone
                        from: 0; to: 1; snap: 0.01
                        value: inRow.modelData.audio ? inRow.modelData.audio.volume : 0
                        format: function (v) { return Math.round(v * 100) + "%"; }
                        onMoved: function (v) { Sys.setStreamVolume(inRow.modelData, v); }
                    }
                }
            }
        }
    }

    // ══ INTERFACE SOUNDS (and their tests) ═══════════════════════════════
    SetCard {
        heading: qsTr("Interface sounds")
        tone: page.tone
        note: qsTr("Clicks, notifications, battery and USB sounds from the desktop. ")
              + qsTr("This does not change the volume of music or videos.")

        SetRow {
            icon: SettingsStore.boolValue("ui_sounds", true) ? "sound-high" : "sound-off"
            title: qsTr("System UI sounds")
            sub: qsTr("On plays desktop sounds · off keeps the desktop silent")
            SetSwitch { key: "ui_sounds"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            icon: "sound-mid"
            title: qsTr("UI volume")
            sub: qsTr("Separate from music and videos · 40% to start")
            available: SettingsStore.boolValue("ui_sounds", true)
            unavailableReason: qsTr("Turn on System UI sounds first")
            SetSlider {
                key: "ui_sound_volume"
                defaultValue: 0.40
                width: 220
                tone: page.tone
                from: 0; to: 1; snap: 0.05
                format: function (v) { return Math.round(v * 100) + "%"; }
            }
        }

        SetRow {
            icon: "mouse"
            title: qsTr("Press")
            sub: qsTr("Soft click when a control takes the press")
            available: SettingsStore.boolValue("ui_sounds", true)
            unavailableReason: qsTr("Turn on System UI sounds first")
            SetSwitch { key: "ui_sound_press"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            icon: "bell"
            title: qsTr("Notify")
            sub: qsTr("Chime for notifications and messages")
            available: SettingsStore.boolValue("ui_sounds", true)
            unavailableReason: qsTr("Turn on System UI sounds first")
            SetSwitch { key: "ui_sound_notify"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            icon: "screen"
            title: qsTr("Knock")
            sub: qsTr("Bump when something hits a screen edge")
            available: SettingsStore.boolValue("ui_sounds", true)
            unavailableReason: qsTr("Turn on System UI sounds first")
            SetSwitch { key: "ui_sound_knock"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            icon: "lock"
            title: qsTr("Lock")
            sub: qsTr("Plays when the screen locks and unlocks")
            available: SettingsStore.boolValue("ui_sounds", true)
            unavailableReason: qsTr("Turn on System UI sounds first")
            SetSwitch { key: "ui_sound_lock"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            icon: "play"
            title: qsTr("Test tone")
            sub: qsTr("Plays a short tune through the current output")
            SetButton {
                text: qsTr("Play")
                icon: "play"
                tone: page.tone
                busy: testSound.running
                busyText: qsTr("Playing…")
                visible: !previewAll.running
                onClicked: testSound.running = true
            }
        }

        SetRow {
            icon: "list"
            title: qsTr("Every desktop sound")
            sub: qsTr("Plays each one in turn")
            SetButton {
                text: qsTr("Play all")
                icon: "play"
                tone: page.tone
                busy: previewAll.running
                busyText: qsTr("Playing the sounds…")
                visible: !testSound.running
                onClicked: previewAll.running = true
            }
        }
    }

    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone
        note: qsTr("Other settings for connecting and using devices.")

        SetRow {
            title: qsTr("Wi-Fi")
            sub: qsTr("Scan, join and forget networks")
            navigates: true
            onActivated: Bus.openSettings("network")
        }
        SetRow {
            title: qsTr("Bluetooth")
            sub: qsTr("Pair headphones, speakers and other devices")
            navigates: true
            onActivated: Bus.openSettings("bluetooth")
        }
        SetRow {
            title: qsTr("Display")
            sub: qsTr("Screens and Night light")
            navigates: true
            onActivated: Bus.openSettings("display")
        }
        SetRow {
            title: qsTr("Printers & scanners")
            sub: qsTr("Add a printer and see what is printing")
            navigates: true
            onActivated: Bus.openSettings("printers")
        }
    }

    Process {
        id: testSound
        running: false
        command: ["env", page.execPath, "nyxus-sound", "theme-demo"]
        stderr: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() !== "")
                    console.warn("Sound: test tone — " + String(this.text).trim());
            }
        }
        onExited: function (code) { page.problem(code, qsTr("Could not play the sound theme demo.")); }
    }

    // Walks the user-override stereo dir (the live pack). nyxus-sound
    // list-events only sees /usr/share (root-owned, 24 names); paplay of
    // each wav is how Preview all hears the full ice-bell set, including
    // stems the dispatcher remaps (boot, lock, notification, …).
    Process {
        id: previewAll
        running: false
        command: ["sh", "-c",
            'd="${XDG_DATA_HOME:-$HOME/.local/share}/sounds/nyxus/stereo"; '
          + '[ -d "$d" ] || d="/usr/share/sounds/nyxus/stereo"; '
          + 'find "$d" -maxdepth 1 -type f -name "*.wav" -printf "%f\\n" '
          + '| sed "s/\\.wav$//" | sort -u '
          + '| grep -vE "^(desktop-login|desktop-logout|screenshot)$" '
          + '| while read -r evt; do '
          + 'paplay "$d/$evt.wav" >/dev/null 2>&1 || nyxus-sound --ui-gain 100 "$evt" || true; '
          + 'sleep 0.6; '
          + 'done']
    }

    // ── audit-0908 · TRK-3968 ───────────────────────────────────────────
    // Nine keys written here and no way back short of the whole-file reset,
    // which also takes the GTK control center's settings with it. `keys` is
    // exactly what this page writes; gate 13r81 checks both directions.
    // Nothing here needs the `cleared` hook — every one of these is read
    // straight out of the store by whatever plays the sound or the tape, so
    // removing the key IS the reset.
    //
    // `ui_sound_notify` is also listed by Notifications, on purpose. Both
    // pages offer that switch, so both must be able to clear it: the gate
    // requires a page to list every key it writes, and a key genuinely
    // belonging to two surfaces is not a duplicate to pick a winner for.
    SetResetRow {
        what: qsTr("Sound")
        keys: ["ui_sounds", "ui_sound_volume", "ui_sound_press",
               "ui_sound_notify", "ui_sound_knock", "ui_sound_lock",
               "audio_app_routes", "audio_app_input_routes"]
        onCleared: Sys.resetAppRoutes()
    }
}
