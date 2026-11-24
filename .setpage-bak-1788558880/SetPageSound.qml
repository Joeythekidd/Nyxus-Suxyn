pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Sound.   MODULE 5.
//
// PipeWire through Quickshell.Services.Pipewire. Nodes classified by
// media.class. PwObjectTracker is required or volume reads 0.
//
// Output / input / application instruments, not a labelled spreadsheet.
// Magma stays off (nothing here destroys).
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Sound")
    blurb: qsTr("Output, input, per-application volume. Tap a stone for the default — no terminal.")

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

    function _detail(n) {
        var p = (n && n.properties) || {};
        var m = p["media.name"];
        if (!m)
            return "";
        var s = String(m);
        var low = s.toLowerCase();
        if (low === "playback" || low === "capture" || low === "audio stream"
                || low === page._label(n).toLowerCase())
            return "";
        return s;
    }

    readonly property var _all: Pipewire.nodes ? Pipewire.nodes.values : []

    function _filter(cls) {
        var out = [];
        for (var i = 0; i < page._all.length; ++i) {
            var n = page._all[i];
            if (!n || !n.audio)
                continue;
            if (page._class(n) === cls)
                out.push(n);
        }
        return out;
    }

    readonly property var sinks:   page._filter("Audio/Sink")
    readonly property var sources: page._filter("Audio/Source")
    readonly property var playing: page._filter("Stream/Output/Audio")
    readonly property var recording: page._filter("Stream/Input/Audio")

    readonly property var defaultSink: Pipewire.defaultAudioSink
    readonly property var defaultSource: Pipewire.defaultAudioSource

    PwObjectTracker {
        objects: Pipewire.nodes ? Pipewire.nodes.values : []
    }

    function _pct(v) { return Math.round(v * 100) + "%"; }
    function _pctN(n) {
        if (!n || !n.audio)
            return 0;
        return Math.round(n.audio.volume * 100);
    }
    function _fill(n) { return Math.min(100, page._pctN(n)); }

    // Unique devices, same collapse as the bar picker. Returns nodes so a
    // tap can write preferredDefaultAudioSink directly.
    function _deviceFaces(list, current) {
        var sorted = list.slice().sort(function (a, b) {
            if ((a === current) !== (b === current))
                return a === current ? -1 : 1;
            return 0;
        });
        var seen = {};
        var out = [];
        for (var i = 0; i < sorted.length; ++i) {
            var n = sorted[i];
            var label = page._label(n);
            if (label === "" || seen[label])
                continue;
            seen[label] = true;
            out.push(n);
        }
        return out;
    }

    readonly property var sinkFaces: page._deviceFaces(page.sinks, page.defaultSink)
    readonly property var sourceFaces: page._deviceFaces(page.sources, page.defaultSource)

    SetCard {
        heading: qsTr("Output")
        tone: page.tone
        note: page.sinks.length === 0
              ? "PipeWire is reporting no output devices at all. That is a "
                + "service problem rather than a settings one — check that "
                + "wireplumber is running."
              : "Tap a stone to make it the default output — no terminal. The lens is live volume."

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            visible: page.sinkFaces.length > 0

            Repeater {
                model: page.sinkFaces
                delegate: SetIceFace {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.leftMargin: 0
                    Layout.rightMargin: 0
                    compact: true
                    kicker: modelData === page.defaultSink ? "DEFAULT" : qsTr("OUTPUT")
                    caption: page._label(modelData)
                    selected: modelData === page.defaultSink
                    interactive: true
                    onActivated: Pipewire.preferredDefaultAudioSink = modelData
                }
            }
        }

        SetIceFace {
            visible: page.sinks.length === 0
            compact: true
            kicker: qsTr("OUTPUT")
            caption: qsTr("No output device found")
        }

        SetIceFace {
            visible: Sys.playbackSink !== null && Sys.playbackSink.audio !== null
            kicker: qsTr("VOLUME")
            reading: page._pct(Sys.volume)
            caption: Sys.playbackSink ? page._label(Sys.playbackSink) : ""
            detail: Sys.muted
                    ? "Muted" : "To 150% — quiet laptop speakers on a loud video"
            fillPct: page._fill(Sys.playbackSink)
            selected: Sys.muted
        }

        SetSlider {
            visible: Sys.playbackSink !== null && Sys.playbackSink.audio !== null
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            tone: page.tone
            from: 0; to: 1.5; snap: 0.01
            value: Sys.volume
            format: function (v) { return Math.round(v * 100) + "%"; }
            onMoved: function (v) { Sys.setVolume(v); }
        }

        SetIceFace {
            visible: page.defaultSink !== null && page.defaultSink.audio !== null
            compact: true
            kicker: qsTr("MUTE")
            caption: Sys.muted ? qsTr("Silent") : qsTr("Open")
            selected: Sys.muted
            interactive: true
            onActivated: Sys.toggleMute()
        }
    }

    SetCard {
        heading: qsTr("Interface sounds")
        tone: page.tone
        note: qsTr("Clicks, notifications, battery, and USB from the shell. ")
              + "This fader does not move YouTube or the output device."

        SetRow {
            glyph: ""
            title: qsTr("System UI sounds")
            sub: qsTr("On plays the build's glass events. Off is silent in the shell.")
            SetSwitch { key: "ui_sounds"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            glyph: ""
            title: qsTr("UI volume")
            sub: qsTr("Separate from media. Default 40%.")
            available: SettingsStore.boolValue("ui_sounds", true)
            unavailableReason: qsTr("Interface sounds are off")
            SetSlider {
                key: "ui_sound_volume"
                defaultValue: 0.40
                width: 250
                tone: page.tone
                from: 0; to: 1; snap: 0.05
                format: function (v) { return Math.round(v * 100) + "%"; }
            }
        }

        SetRow {
            glyph: ""
            title: qsTr("Press")
            sub: qsTr("Soft click when a control takes the press")
            available: SettingsStore.boolValue("ui_sounds", true)
            unavailableReason: qsTr("Interface sounds are off")
            SetSwitch { key: "ui_sound_press"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            glyph: ""
            title: qsTr("Notify")
            sub: qsTr("Toast and message chime")
            available: SettingsStore.boolValue("ui_sounds", true)
            unavailableReason: qsTr("Interface sounds are off")
            SetSwitch { key: "ui_sound_notify"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            glyph: ""
            title: qsTr("Knock")
            sub: qsTr("Bump when something hits a screen edge")
            available: SettingsStore.boolValue("ui_sounds", true)
            unavailableReason: qsTr("Interface sounds are off")
            SetSwitch { key: "ui_sound_knock"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            glyph: ""
            title: qsTr("Lock")
            sub: qsTr("Lock and unlock from the shell. Session bind still chimes.")
            available: SettingsStore.boolValue("ui_sounds", true)
            unavailableReason: qsTr("Interface sounds are off")
            SetSwitch { key: "ui_sound_lock"; defaultValue: true; tone: page.tone }
        }
    }

    SetCard {
        heading: qsTr("Applications")
        tone: page.tone
        note: qsTr("Each application keeps its own level. PipeWire remembers it, so ")
              + "turning one down here stays turned down the next time it runs."

        SetIceFace {
            visible: page.playing.length === 0
            compact: true
            kicker: qsTr("PLAYING")
            caption: qsTr("Nothing is playing")
            detail: qsTr("Applications appear here while they make sound.")
        }

        Repeater {
            model: page.playing
            delegate: ColumnLayout {
                id: playCol
                required property var modelData
                Layout.fillWidth: true
                spacing: Theme.s2

                SetIceFace {
                    Layout.fillWidth: true
                    compact: true
                    kicker: playCol.modelData.audio && playCol.modelData.audio.muted
                            ? "MUTED" : "APP"
                    reading: page._pctN(playCol.modelData) + "%"
                    caption: page._label(playCol.modelData)
                    detail: page._detail(playCol.modelData)
                    fillPct: page._fill(playCol.modelData)
                    selected: !!(playCol.modelData.audio && playCol.modelData.audio.muted)
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s4
                    Layout.rightMargin: Theme.s4
                    spacing: Theme.s3

                    SetSlider {
                        Layout.fillWidth: true
                        tone: page.tone
                        from: 0; to: 1; snap: 0.01
                        value: playCol.modelData.audio
                               ? playCol.modelData.audio.volume : 0
                        format: function (v) { return Math.round(v * 100) + "%"; }
                        onMoved: function (v) {
                            if (playCol.modelData.audio)
                                playCol.modelData.audio.volume = v;
                        }
                    }

                    SetSwitch {
                        tone: page.tone
                        checked: playCol.modelData.audio
                                 ? playCol.modelData.audio.muted : false
                        onToggled: function (v) {
                            if (playCol.modelData.audio)
                                playCol.modelData.audio.muted = v;
                        }
                    }
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Input")
        tone: page.tone
        note: qsTr("Every microphone, not only the default — the one you are not using is the one that is hissing.")

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            visible: page.sourceFaces.length > 0

            Repeater {
                model: page.sourceFaces
                delegate: SetIceFace {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.leftMargin: 0
                    Layout.rightMargin: 0
                    compact: true
                    kicker: modelData === page.defaultSource ? "DEFAULT" : qsTr("MIC")
                    caption: page._label(modelData)
                    selected: modelData === page.defaultSource
                    interactive: true
                    onActivated: Pipewire.preferredDefaultAudioSource = modelData
                }
            }
        }

        Repeater {
            model: page.sources
            delegate: ColumnLayout {
                id: srcCol
                required property var modelData
                Layout.fillWidth: true
                spacing: Theme.s2

                SetIceFace {
                    Layout.fillWidth: true
                    compact: true
                    kicker: srcCol.modelData === page.defaultSource ? qsTr("DEFAULT MIC") : qsTr("MIC")
                    reading: page._pctN(srcCol.modelData) + "%"
                    caption: page._label(srcCol.modelData)
                    detail: (srcCol.modelData.audio && srcCol.modelData.audio.muted)
                            ? "Muted" : ""
                    fillPct: page._fill(srcCol.modelData)
                    selected: srcCol.modelData === page.defaultSource
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s4
                    Layout.rightMargin: Theme.s4
                    spacing: Theme.s3

                    SetSlider {
                        Layout.fillWidth: true
                        tone: page.tone
                        from: 0; to: 1.5; snap: 0.01
                        value: srcCol.modelData.audio
                               ? srcCol.modelData.audio.volume : 0
                        format: function (v) { return Math.round(v * 100) + "%"; }
                        onMoved: function (v) {
                            if (srcCol.modelData.audio)
                                srcCol.modelData.audio.volume = v;
                        }
                    }

                    SetSwitch {
                        tone: page.tone
                        checked: srcCol.modelData.audio
                                 ? srcCol.modelData.audio.muted : false
                        onToggled: function (v) {
                            if (srcCol.modelData.audio)
                                srcCol.modelData.audio.muted = v;
                        }
                    }
                }
            }
        }

        SetIceFace {
            visible: page.sources.length === 0
            compact: true
            kicker: qsTr("MIC")
            caption: qsTr("No microphone or line-in found")
        }

        SetIceFace {
            visible: page.recording.length > 0
            compact: true
            kicker: qsTr("LISTENING")
            reading: String(page.recording.length)
            caption: page.recording.length === 1
                     ? "1 application is listening"
                     : page.recording.length + " applications are listening"
            detail: {
                var names = [];
                for (var i = 0; i < page.recording.length; ++i)
                    names.push(page._label(page.recording[i]));
                return names.join(", ");
            }
        }
    }

    SetCard {
        heading: qsTr("System sounds")
        tone: page.tone
        note: qsTr("Interface sounds above are the live pack. This leftover is saved, not applied, and there is no Sound Pack page under Personalization.")

        SetRow {
            title: qsTr("GTK sound pack")
            available: false
            unavailableReason: qsTr("Not wired. Interface sounds above are the live pack.")
        }

        SetButton {
            Layout.leftMargin: Theme.s4
            text: qsTr("Play a test tone")
            glyph: ""
            tone: page.tone
            busy: testSound.running
            onClicked: testSound.running = true
        }
    }

    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone
        note: qsTr("Wi-Fi, Bluetooth, displays, printers — the same Devices story.")

        SetRow {
            title: qsTr("Wi-Fi")
            sub: qsTr("Scan, join, forget")
            navigates: true
            onActivated: Bus.openSettings("network")
        }
        SetRow {
            title: qsTr("Bluetooth")
            navigates: true
            onActivated: Bus.openSettings("bluetooth")
        }
        SetRow {
            title: qsTr("Display")
            sub: qsTr("Monitors and Night Light")
            navigates: true
            onActivated: Bus.openSettings("display")
        }
        SetRow {
            title: qsTr("Printers & scanners")
            navigates: true
            onActivated: Bus.openSettings("printers")
        }
    }

    Process {
        id: testSound
        running: false
        command: ["sh", "-c",
            'for f in /usr/share/sounds/nyxus/notification.ogg '
          + '/usr/share/sounds/nyxus/notification.wav '
          + '/usr/share/sounds/freedesktop/stereo/message.oga; do '
          + '[ -r "$f" ] && exec paplay "$f"; done; '
          + 'echo "no system sound file found" >&2; exit 1']
        stderr: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() !== "")
                    console.warn("Sound: test tone — " + String(this.text).trim());
            }
        }
    }
}
