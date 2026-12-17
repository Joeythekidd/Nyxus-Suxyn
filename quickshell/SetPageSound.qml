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
//   · The tape's choices always show their current value (they fall back to
//     the shipped default when Prefs has not answered).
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

    function _class(n) {
        if (!n || !n.properties)
            return "";
        var c = n.properties["media.class"];
        return c === undefined ? "" : String(c);
    }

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

    readonly property var _all: Pipewire.nodes ? Pipewire.nodes.values : []

    function _filter(cls) {
        var out = [];
        for (var i = 0; i < page._all.length; ++i) {
            var n = page._all[i];
            if (!n || !n.audio)
                continue;
            if (page._class(n) === cls && String(n.name || "") !== "quickshell-peak-monitor")      // (the meters on this page are not an app listening)
                out.push(n);
        }
        return out;
    }

    readonly property var sources: page._filter("Audio/Source")
    readonly property var recording: page._filter("Stream/Input/Audio")
    readonly property var defaultSource: Pipewire.defaultAudioSource

    PwObjectTracker {
        objects: Pipewire.nodes ? Pipewire.nodes.values : []
    }

    function _pctN(n) {
        if (!n || !n.audio)
            return 0;
        return Math.round(n.audio.volume * 100);
    }
    function _muted(n) { return !!(n && n.audio && n.audio.muted); }

    // ── PARTY SPEAKERS (Joseph 2026-12-02) ── the "Party (JBL + HomePod)" output (pipewire.conf.d/60-nyxus-party.conf)
    // plays to every Bluetooth + AirPlay speaker at once; each member keeps its own level here so they can be balanced.
    readonly property var partyMembers: {
        var out = [], party = false;
        for (var i = 0; i < page._all.length; ++i) {
            var n = page._all[i];
            if (!n || !n.audio) continue;
            var nm = String(n.name || "");
            if (nm === "nyxus_party") party = true;
            else if (page._class(n) === "Audio/Sink" && (nm.indexOf("bluez_output") === 0 || nm.indexOf("raop_sink") === 0))
                out.push(n);
        }
        return party ? out : [];
    }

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

    // ── INPUT: the raw source list (Sys has no list of microphones) ──────
    function _sourceFaces() {
        var seen = {}, out = [];
        var sorted = page.sources.slice().sort(function (a, b) {
            if ((a === page.defaultSource) !== (b === page.defaultSource))
                return a === page.defaultSource ? -1 : 1;
            return 0;
        });
        for (let i = 0; i < sorted.length; ++i) {
            const l = page._label(sorted[i]);
            if (l === "" || seen[l]) continue;
            seen[l] = true;
            out.push(sorted[i]);
        }
        return out;
    }
    readonly property var sourceFaces: page._sourceFaces()

    // The plural said properly, never "1 apps".
    function _apps(n) { return n === 1 ? qsTr("1 app") : qsTr("%1 apps").arg(n); }

    LiveMark { id: muteMark; visible: false; actual: Sys.muted }
    LiveMark { id: tapeMark; visible: false; actual: TapeState.armed }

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
                SetMeter { width: 200; bars: 28; node: page.defaultSource; live: page.micTest } }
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

    // ══ PARTY SPEAKERS ═══════════════════════════════════════════════════
    SetCard {
        visible: page.partyMembers.length > 0
        heading: qsTr("Party speakers")
        tone: page.tone
        note: qsTr("Pick \"Party (JBL + HomePod)\" as the output to play on all of them at once, kept in time automatically. Balance each speaker here; the main volume moves them all together.")

        Repeater {
            model: page.partyMembers
            delegate: SetRow {
                id: pRow
                required property var modelData
                readonly property bool airplay: String(pRow.modelData.name || "").indexOf("raop_sink") === 0
                icon: "speaker"
                title: page._label(pRow.modelData)
                sub: (pRow.airplay ? qsTr("AirPlay") : qsTr("Bluetooth")) + " · " + qsTr("level %1%").arg(page._pctN(pRow.modelData))

                SetSlider {
                    width: 220
                    tone: page.tone
                    from: 0; to: 1; snap: 0.01
                    value: pRow.modelData.audio ? pRow.modelData.audio.volume : 0
                    format: function (v) { return Math.round(v * 100) + "%"; }
                    onMoved: function (v) { if (pRow.modelData.audio) pRow.modelData.audio.volume = v; }
                }
            }
        }
    }

    // ══ HOMEPOD VOICE ════════════════════════════════════════════════════
    // nyxus-homepod-voice (systemd --user): desktop alerts spoken on the AirPlay HomePod (Joseph 2026-12-02).
    SetCard {
        heading: qsTr("HomePod voice")
        tone: page.tone
        // m-24: an optional add-on. The card shows only where `nyxus-homepod-voice` is installed.
        visible: page.hpVoiceHave
        note: qsTr("Your alerts are read out on the HomePod by the Nyxus voice, made on this laptop. Music on the HomePod dips while it talks.")

        SetRow {
            icon: "speaker"
            title: qsTr("Speak my alerts")
            sub: SettingsStore.boolValue("homepod_voice_on", true)
                 ? qsTr("On · low-priority alerts and music cards stay silent")
                 : qsTr("Off · alerts only show on screen")
            SetSwitch {
                tone: page.tone
                checked: SettingsStore.boolValue("homepod_voice_on", true)
                onToggled: function (v) { SettingsStore.setValue("homepod_voice_on", v); }
            }
        }

        SetRow {
            icon: "bell"
            title: qsTr("Only important alerts")
            sub: SettingsStore.boolValue("homepod_voice_important", true)
                 ? qsTr("On · health, security, updates, battery, failures, reminders, email")
                 : qsTr("Off · every alert except low-priority ones and music cards")
            SetSwitch {
                tone: page.tone
                checked: SettingsStore.boolValue("homepod_voice_important", true)
                onToggled: function (v) { SettingsStore.setValue("homepod_voice_important", v); }
            }
        }

        SetRow {
            icon: "sound-high"
            title: qsTr("Voice volume")
            sub: qsTr("How loud the voice is on the HomePod")
            SetSlider {
                width: 220
                tone: page.tone
                from: 0.1; to: 1; snap: 0.05
                value: SettingsStore.numberValue("homepod_voice_volume", 0.40)
                format: function (v) { return Math.round(v * 100) + "%"; }
                onMoved: function (v) { SettingsStore.setValue("homepod_voice_volume", v); }
            }
        }

        SetRow {
            icon: "moon"
            title: qsTr("Quiet at night")
            sub: SettingsStore.boolValue("homepod_voice_night", false)
                 ? qsTr("On · 10 PM to 8 AM only urgent alerts speak")
                 : qsTr("Off · speaks around the clock")
            SetSwitch {
                tone: page.tone
                checked: SettingsStore.boolValue("homepod_voice_night", false)
                onToggled: function (v) { SettingsStore.setValue("homepod_voice_night", v); }
            }
        }

        SetRow {
            icon: "list"
            title: qsTr("Read the details")
            sub: qsTr("Off reads just the title (\"3 new emails\"); on also reads what is under it")
            SetSwitch {
                tone: page.tone
                checked: SettingsStore.boolValue("homepod_voice_detail", false)
                onToggled: function (v) { SettingsStore.setValue("homepod_voice_detail", v); }
            }
        }

        // homepod-rows-1213: which voice, and when it keeps quiet
        SetRow {
            icon: "mic"
            title: qsTr("Voice")
            sub: qsTr("Which voice speaks on the HomePod")
            SetChoice {
                tone: page.tone
                key: "homepod_voice_name"
                defaultValue: "ryan"
                options: [
                    { label: qsTr("Ryan"), value: "ryan" },
                    { label: qsTr("John"), value: "en_US-john-medium" },
                    { label: qsTr("Bryce"), value: "en_US-bryce-medium" },
                    { label: qsTr("Norman"), value: "en_US-norman-medium" },
                    { label: qsTr("Kusal (calmer pace)"), value: "kusal" },
                    { label: qsTr("Joe"), value: "joe" },
                    { label: qsTr("HFC"), value: "hfc" },
                    { label: qsTr("Lessac"), value: "lessac" }
                ]
            }
        }

        SetRow {
            icon: "music"
            title: qsTr("Stay quiet while music plays")
            sub: qsTr("Only urgent alerts speak while music is playing on the HomePod")
            SetSwitch {
                tone: page.tone
                checked: SettingsStore.boolValue("homepod_voice_music_quiet", true)
                onToggled: function (v) { SettingsStore.setValue("homepod_voice_music_quiet", v); }
            }
        }

        SetRow {
            icon: "play"
            title: qsTr("Test the voice")
            sub: qsTr("Says a line on the HomePod now")
            SetButton {
                text: qsTr("Test")
                icon: "play"
                tone: page.tone
                busy: hpVoiceTest.running
                busyText: qsTr("Speaking…")
                onClicked: hpVoiceTest.running = true
            }
        }
    }

    // ══ HOMEPOD VOICE: PERSONALITY (voice-set-1213) ══════════════════════
    // The performing voice (nyxus-voice-x) and what it may joke about (nyxus_roasts / nyxus_aware). Every key is read
    // by nyxus-homepod-voice when it builds its next line: no restart. Urgent alerts never use any of this.
    SetCard {
        heading: qsTr("Personality")
        tone: page.tone
        visible: page.hpVoiceHave
        summary: page.hpSmart ? qsTr("Smart-ass") : qsTr("Plain")
        note: qsTr("How the voice talks to you when it is not an alert. Urgent alerts are always plain and quick. Everything is made on this laptop; nothing it sees or says is saved or sent anywhere.")

        SetRow {
            icon: "star"
            title: qsTr("Attitude")
            sub: qsTr("Smart-ass gives you a hard time about the time, the weather and what you are doing. Plain just says it.")
            SetChoice {
                tone: page.tone
                key: "homepod_voice_persona"
                defaultValue: "smartass"
                options: [ { label: qsTr("Smart-ass"), value: "smartass" }, { label: qsTr("Plain"), value: "plain" } ]
            }
        }

        SetRow {
            icon: "sound-high"
            title: qsTr("Performing voice")
            sub: qsTr("Laughs, sighs and sings for real; the first line after a quiet spell takes a few seconds")
            SetChoice {
                tone: page.tone
                key: "homepod_voice_engine"
                defaultValue: "expressive"
                options: [ { label: qsTr("Performing"), value: "expressive" }, { label: qsTr("Classic"), value: "piper" } ]
            }
        }

        SetRow {
            visible: SettingsStore.stringValue("homepod_voice_engine", "expressive") !== "piper"
            icon: "mic"
            title: qsTr("Performer")
            sub: qsTr("Copies of real recorded voices; Surprise me switches between Stock and Indian by the day")
            SetChoice {
                tone: page.tone
                key: "homepod_voice_x_voice"
                defaultValue: "surprise"
                options: [
                    { label: qsTr("Surprise me"), value: "surprise" },
                    { label: qsTr("Stock"), value: "builtin" },
                    { label: qsTr("American 1"), value: "r-rms" },
                    { label: qsTr("American 1, deeper"), value: "r-rms-deep" },
                    { label: qsTr("American 2"), value: "r-bdl" },
                    { label: qsTr("American 2, deeper"), value: "r-bdl-deep" },
                    { label: qsTr("Canadian"), value: "r-jmk" },
                    { label: qsTr("Scottish"), value: "r-awb" },
                    { label: qsTr("Indian"), value: "r-ksp" }
                ]
            }
        }

        SetRow {
            visible: page.hpSmart
            icon: "bell"
            title: qsTr("Swearing")
            sub: SettingsStore.boolValue("homepod_voice_swear", true)
                 ? qsTr("Roasts, joke reactions and sing-alongs with the gloves off")
                 : qsTr("Keeps it clean")
            SetSwitch {
                tone: page.tone
                checked: SettingsStore.boolValue("homepod_voice_swear", true)
                onToggled: function (v) { SettingsStore.setValue("homepod_voice_swear", v); }
            }
        }

        SetRow {
            visible: page.hpSmart
            icon: "screen"
            title: qsTr("What it may mention")
            sub: qsTr("Passwords, banking, mail, private chats and private windows are never read")
            SetChoice {
                tone: page.tone
                key: "homepod_voice_aware"
                defaultValue: "all"
                options: [
                    { label: qsTr("App only"), value: "app" },
                    { label: qsTr("Names"), value: "media" },
                    { label: qsTr("Everything"), value: "all" }
                ]
            }
        }
    }

    // ══ HOMEPOD VOICE: WHAT IT SAYS (homepod-rows-1213) ══════════════════
    // The things the voice says on its own, switched by picture (SetTopicBoard). Under the other look: plain rows.
    SetCard {
        heading: qsTr("What it says")
        tone: page.tone
        visible: page.hpVoiceHave
        summary: qsTr("%1 of %2 on").arg(page._hpOn(page.hpSays)).arg(page.hpSays.length)
        note: qsTr("Jokes are unrated and never repeat until the whole bank has been used. Check-ins and sing-alongs follow \"What it may mention\" above.")

        Item {
            visible: Theme.mxBleed
            Layout.fillWidth: true
            implicitHeight: hpSaysBoard.implicitHeight + 2 * Theme.s5
            SetTopicBoard {
                id: hpSaysBoard
                x: Theme.s5; y: Theme.s5
                width: parent.width - 2 * Theme.s5
                items: page.hpSays
            }
        }
        Repeater {
            model: Theme.mxBleed ? [] : page.hpSays
            SetRow {
                id: hpSaysRow
                required property var modelData
                icon: "bell"
                title: modelData.title
                sub: modelData.sub
                SetSwitch {
                    tone: page.tone
                    checked: SettingsStore.boolValue(hpSaysRow.modelData.key, true)
                    onToggled: function (v) { SettingsStore.setValue(hpSaysRow.modelData.key, v); }
                }
            }
        }

        SetRow {
            visible: SettingsStore.boolValue("homepod_voice_jokes", true)
            icon: "star"
            title: qsTr("Jokes per hour")
            sub: qsTr("About how many, at most one line every 5 minutes")
            SetChoice {
                tone: page.tone
                key: "homepod_voice_jokes_per_hour"
                defaultValue: 3
                options: [ { label: qsTr("1"), value: 1 }, { label: qsTr("2"), value: 2 }, { label: qsTr("3"), value: 3 }, { label: qsTr("4"), value: 4 }, { label: qsTr("6"), value: 6 } ]
            }
        }

        SetRow {
            icon: "star"
            title: qsTr("Tell me a joke")
            sub: qsTr("One now, on the HomePod")
            Row {
            spacing: 8
            SetButton {
                text: qsTr("Any")
                tone: page.tone
                busy: hpJoke.running && hpJoke.kind === "any"
                busyText: qsTr("Telling…")
                onClicked: { hpJoke.kind = "any"; hpJoke.running = true; }
            }
            SetButton {
                text: qsTr("Dark")
                tone: page.tone
                busy: hpJoke.running && hpJoke.kind === "dark"
                busyText: qsTr("Telling…")
                onClicked: { hpJoke.kind = "dark"; hpJoke.running = true; }
            }
            SetButton {
                text: qsTr("Dirty")
                tone: page.tone
                busy: hpJoke.running && hpJoke.kind === "dirty"
                busyText: qsTr("Telling…")
                onClicked: { hpJoke.kind = "dirty"; hpJoke.running = true; }
            }
            }
        }
    }

    // ══ HOMEPOD VOICE: SYSTEM EVENTS (homepod-rows-1213) ═════════════════
    SetCard {
        heading: qsTr("System events")
        tone: page.tone
        visible: page.hpVoiceHave
        summary: page.hpSystemOn ? qsTr("%1 of %2 on").arg(page._hpOn(page.hpSystem)).arg(page.hpSystem.length) : qsTr("Off")
        note: page.hpSystemOn ? qsTr("Short and useful, spoken once when it happens.")
                              : qsTr("System events is off under What it says, so none of these speak.")

        Item {
            visible: Theme.mxBleed
            Layout.fillWidth: true
            implicitHeight: hpSystemBoard.implicitHeight + 2 * Theme.s5
            SetTopicBoard {
                id: hpSystemBoard
                x: Theme.s5; y: Theme.s5
                width: parent.width - 2 * Theme.s5
                items: page.hpSystem
                live: page.hpSystemOn
            }
        }
        Repeater {
            model: Theme.mxBleed ? [] : page.hpSystem
            SetRow {
                id: hpSystemRow
                required property var modelData
                icon: "bell"
                title: modelData.title
                sub: modelData.sub
                SetSwitch {
                    tone: page.tone
                    enabled: page.hpSystemOn
                    checked: SettingsStore.boolValue(hpSystemRow.modelData.key, true)
                    onToggled: function (v) { SettingsStore.setValue(hpSystemRow.modelData.key, v); }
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
                tone: page.tone
                segmentLimit: 0
                options: page.sourceFaces.map(function (n) { return { value: page._nodeKey(n), label: page._label(n) }; })
                value: page._nodeKey(page.defaultSource)
                onChosen: function (v) {
                    for (let i = 0; i < page.sourceFaces.length; ++i)
                        if (page._nodeKey(page.sourceFaces[i]) === String(v)) {
                            Pipewire.preferredDefaultAudioSource = page.sourceFaces[i];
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

        SetRow {
            visible: page.recording.length > 0
            icon: "mic"
            title: page.recording.length === 1 ? qsTr("1 app is listening")
                                               : qsTr("%1 are listening").arg(page._apps(page.recording.length))
            sub: {
                var names = [];
                for (var i = 0; i < page.recording.length; ++i)
                    names.push(page._label(page.recording[i]));
                return names.join(", ");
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

    // ══ TRK-3821 · THE TAPE ═══════════════════════════════════════════════
    // The bar's now-playing zone menu arms it too; this is the SAME state and
    // the SAME command, not a second copy of it. Both surfaces READ
    // ~/.config/nyxus/tape.json (TapeState.qml) and both surfaces WRITE by
    // spawning `nyxus-tape --toggle`, whose daemon is the file's single
    // writer. One state, one writer, two surfaces, and no way to disagree.
    //
    // ⚠ The switch is in DRIVEN mode (no `key:`), bound to TapeState.armed —
    // a fact the daemon publishes, re-derived against its recorded pid. So a
    // daemon killed by a reboot or an OOM cannot leave this showing ON, and
    // per SetSwitch's TRK-3462 contract we act in onToggled and let the bound
    // visual follow the real state. It does not move when arming failed.
    SetCard {
        heading: qsTr("Keep the songs I play")
        tone: page.tone
        note: qsTr("Turn this on and every song that plays through from its start is kept into "
                 + "your own library — the sound, the artist, the title, the album, the cover "
                 + "and the synced words, as files you own and can play with the power off. It "
                 + "records this machine's own output, in real time: a four-minute song takes "
                 + "four minutes. Nothing runs at all while it is off.")

        SetRow {
            icon: "record"
            title: qsTr("Keep songs while they play")
            sub: TapeState.armed
                 ? (TapeState.waitingForNextTrack
                    ? (TapeState.have.length ? qsTr("On · already saved: %1").arg(TapeState.have)
                                             : qsTr("On · starts with the next song"))
                    : qsTr("On · keeping: %1").arg(TapeState.taping))
                 : qsTr("Off · nothing is being recorded")
            available: page.tapeOk
            unavailableReason: qsTr("Needs the parec, playerctl and ffmpeg tools, which are missing")

            SetSwitch {
                checked: TapeState.armed
                tone: page.tone
                pending: tapeMark.pending
                failed: tapeMark.failed
                // ⚠ --toggle, never --arm/--disarm: the daemon decides which
                // way it goes from the state IT published, so a surface that
                // is momentarily stale cannot drive it into the wrong state.
                onToggled: function (v) {
                    tapeMark.request(v);
                    tapeToggle.running = true;
                }
            }
        }

        // ⚠ Arming mid-song deliberately does NOT keep that song — by the time
        // you press the button the song is half over, and a half-track is the
        // pile of fragments the button exists to prevent. The switch's own
        // `sub` above says so; a second row repeating it was one row too many.
        SetRow {
            icon: "music"
            title: qsTr("Kept so far")
            valueText: TapeState.kept > 0 ? String(TapeState.kept) : qsTr("None yet")
            sub: TapeState.last !== "" ? qsTr("Last: %1").arg(TapeState.last)
                                       : qsTr("Kept songs open in Media")
            navigates: true
            onActivated: openKeeps.running = true
        }

        // ── the options. Ordinary settings, written by Settings, unlike the
        //    transient armed-ness above. TapeState.qml's header says why.
        SetRow {
            icon: "headphones"
            title: qsTr("Which sound to keep")
            sub: qsTr("Effects stay out of the music only")

            SetChoice {
                key: "tape_source"
                defaultValue: "player"
                value: Prefs.tapeSource || "player"
                // ⚠ Must stay in step with Prefs.tapeSource's accepted list.
                options: [
                    { label: qsTr("The music only"),  value: "player" },
                    { label: qsTr("All of my audio"), value: "output" }
                ]
                tone: page.tone
                onChosen: function (v) { SettingsStore.setValue("tape_source", v); }
            }
        }

        SetRow {
            icon: "save"
            title: qsTr("File format")
            sub: qsTr("Lossless avoids a second round of loss")

            SetChoice {
                key: "tape_format"
                defaultValue: "flac"
                value: Prefs.tapeFormat || "flac"
                options: [
                    { label: qsTr("Lossless (FLAC)"), value: "flac" },
                    { label: qsTr("Smaller (MP3)"),   value: "mp3" }
                ]
                tone: page.tone
                onChosen: function (v) { SettingsStore.setValue("tape_format", v); }
            }
        }

        // ⚠ THE ADVERT FLOOR, and it is honest about what it cannot do.
        // Nothing the player publishes separates a long advert from a short
        // song, so this length floor is the bound. Measured on this machine:
        // the adverts ran 15.0 s and 36.3 s. The control shows the value, so
        // the row carries no second copy of it (it printed "undefined
        // seconds" whenever Prefs had not answered).
        SetRow {
            icon: "clock"
            title: qsTr("Ignore anything shorter than")
            sub: qsTr("Adverts are short, so they are not kept")

            SetChoice {
                key: "tape_min_seconds"
                defaultValue: 60
                value: Number(Prefs.tapeMinSeconds) > 0 ? Number(Prefs.tapeMinSeconds) : 60
                options: [
                    { label: qsTr("45 s"), value: 45 },
                    { label: qsTr("60 s"), value: 60 },
                    { label: qsTr("90 s"), value: 90 }
                ]
                tone: page.tone
                onChosen: function (v) { SettingsStore.setValue("tape_min_seconds", v); }
            }
        }

        SetRow {
            icon: "media"
            title: qsTr("Open my kept songs")
            sub: qsTr("In Media, under Kept · grouped by artist and album")
            navigates: true
            onActivated: Bus.openMedia()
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

    // ══ TRK-3821 · the tape's plumbing ════════════════════════════════════
    // ⚠ NOT A DEAD ROW. `tapeOk` is probed from the tool itself rather than
    // assumed, so if an image ever ships without parec/playerctl/ffmpeg the
    // switch's row is hidden instead of silently doing nothing.
    property bool tapeOk: true

    Process {
        id: tapeProbe
        running: true
        command: ["env", page.execPath, "nyxus-tape", "--probe"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(String(this.text));
                    page.tapeOk = d.ok === true;
                } catch (e) {
                    // A tool that is not there at all cannot answer. Treat an
                    // unparseable probe as "cannot", never as "fine".
                    page.tapeOk = false;
                }
            }
        }
    }

    Process {
        id: tapeToggle
        running: false
        command: ["env", page.execPath, "nyxus-tape", "--toggle"]   // TRK-3435
        // Nothing to read back: the daemon republishes tape.json and
        // TapeState's FileView drives every bound surface from that.
        onExited: function (code) {
            if (code !== 0)
                tapeMark.fail();
        }
    }

    Process {
        id: openKeeps
        running: false
        // ⚠ NO ARGUMENT. `nyxus_media.py`'s do_command_line treats every
        // argument as a PATH TO PLAY, so a `--kept` flag would be handed to
        // play_paths as a filename. The Media app is being rewritten by the
        // graffiti lane; when it grows a real flag for the kept collection
        // this is the one line that changes.
        command: ["env", page.execPath, "nyxus-media"]   // TRK-3435
        onExited: function (code) { page.problem(code, qsTr("Could not open the media keeps.")); }
    }

    property bool hpVoiceHave: false
    readonly property bool hpSmart: SettingsStore.stringValue("homepod_voice_persona", "smartass") !== "plain"
    // homepod-rows-1213: what the voice says on its own (SetTopicBoard items; key = the setting, art = a SetHeroArt kind)
    readonly property var hpSays: [
        { key: "homepod_voice_hourly", def: true, art: "clock", title: qsTr("Every hour"),
          sub: qsTr("The time, the weather where you are right now, and how many emails came in") },
        { key: "homepod_voice_briefing", def: true, art: "weather", title: qsTr("Morning and evening"),
          sub: qsTr("A short briefing the first time you are at the computer each morning, and a wrap-up in the evening") },
        { key: "homepod_voice_jokes", def: true, art: "note", title: qsTr("Jokes"),
          sub: qsTr("A few an hour while you are at the computer, from NYX's 155,000-joke bank: dark, dirty, all kinds") },
        { key: "homepod_voice_checkins", def: true, art: "person", title: qsTr("Check-ins"),
          sub: qsTr("Every 30 to 60 minutes while you are at the computer: a short \"what are you up to\" and the time of night") },
        { key: "homepod_voice_sing", def: true, art: "mic", title: qsTr("Sing-alongs"),
          sub: qsTr("Now and then it sings a piece of the song playing on this laptop, badly, and cracks up") },
        { key: "homepod_voice_polish", def: true, art: "globe", title: qsTr("A bit of Polish"),
          sub: qsTr("Here and there it says something in Polish, or yells about what you are doing, laughs, and will not tell you what it meant") },
        { key: "homepod_voice_system", def: true, art: "pulse", title: qsTr("System events"),
          sub: qsTr("Wi-Fi, Bluetooth, storage, updates, a restart needed, heat: pick which in the card below") }
    ]
    readonly property var hpSystem: [
        { key: "homepod_voice_wifi", def: true, art: "wifi", title: qsTr("Wi-Fi"),
          sub: qsTr("\"Wi-Fi connected to your network\" when it connects or comes back") },
        { key: "homepod_voice_bluetooth", def: true, art: "bluetooth", title: qsTr("Bluetooth"),
          sub: qsTr("\"JBL connected\" when a device connects or leaves") },
        { key: "homepod_voice_disk", def: true, art: "disk", title: qsTr("Storage"),
          sub: qsTr("Warns at 90 percent, again at 95, then not for 12 hours") },
        { key: "homepod_voice_updates", def: true, art: "update", title: qsTr("Updates waiting"),
          sub: qsTr("How many system and Flatpak updates are waiting, once a day") },
        { key: "homepod_voice_reboot", def: true, art: "reset", title: qsTr("Restart needed"),
          sub: qsTr("When the running kernel is older than the installed one, or a core library was updated") },
        { key: "homepod_voice_heat", def: true, art: "chip", title: qsTr("Heat"),
          sub: qsTr("Only when truly unusual: hot with nothing running, a throttle, or the hard limit") }
    ]
    readonly property bool hpSystemOn: SettingsStore.boolValue("homepod_voice_system", true)
    function _hpOn(items) {
        var n = 0;
        for (var i = 0; i < items.length; ++i) if (SettingsStore.boolValue(items[i].key, true)) n++;
        return n;
    }
    Process {
        id: hpVoiceProbe
        running: true
        command: ["env", page.execPath, "sh", "-c", "command -v nyxus-homepod-voice"]
        stdout: StdioCollector {
            onStreamFinished: page.hpVoiceHave = String(this.text).trim() !== ""
        }
    }

    Process {
        id: hpJoke
        property string kind: "any"
        running: false
        command: ["env", page.execPath, "nyxus-homepod-voice", "joke", hpJoke.kind]
    }

    Process {
        id: hpVoiceTest
        running: false
        command: ["env", page.execPath, "nyxus-homepod-voice", "test"]
        stderr: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() !== "")
                    console.warn("Sound: HomePod voice test — " + String(this.text).trim());
            }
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
               "tape_source", "tape_format", "tape_min_seconds", "audio_app_routes"]
        onCleared: Sys.resetAppRoutes()
    }
}
