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
    ownStage: true

    // ══ THE LEVEL STAGE (T-0109): what the page opens on ═════════════════════════════════════
    // The level set large, the thing the sound comes out of, and a ladder of ticks that IS the volume: drag along it, or
    // Left / Right with the keys; the round key (or Space on the ladder) mutes. Printed on the window's own glass under a
    // plum hairline. It owns no state: the figure and the ladder read Sys.volume / Sys.muted, and they write through the
    // same two calls the slider and the mute button below use (Sys.setVolume, muteMark + Sys.toggleMute).
    readonly property real stageLevel: page.hasOutput ? Math.max(0, Math.min(1, Sys.volume)) : 0
    readonly property int stagePlaying: (Sys.appStreams || []).length
    function stageSet(v) {
        if (page.hasOutput)
            Sys.setVolume(Math.round(Math.max(0, Math.min(1, v)) * 100) / 100);
    }
    function stageMute() {
        if (!page.hasOutput)
            return;
        muteMark.request(!Sys.muted);
        Sys.toggleMute();
    }
    // a micro-pill: a point of light and a word, printed on the glass (no pool of its own)
    component StagePill: Rectangle {
        id: sp
        property string word: ""
        property color light: Theme.swHint
        property bool hollow: false
        implicitWidth: spRow.implicitWidth + 2 * Theme.s4
        implicitHeight: spRow.implicitHeight + 2 * Theme.s2
        radius: height / 2
        color: Theme.soften(Theme.swText, 0.05)
        border.width: 1
        border.color: Theme.soften(Theme.swaPlumLit, 0.28)
        Accessible.role: Accessible.StaticText
        Accessible.name: sp.word
        Row {
            id: spRow
            anchors.centerIn: parent
            spacing: Theme.s3
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 6; height: 6; radius: 3
                color: Theme.soften(sp.light, sp.hollow ? 0 : 1)
                border.width: sp.hollow ? 1 : 0
                border.color: sp.light
            }
            Text {
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: sp.word
                color: Theme.swBody
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                font.weight: Theme.wStrong
            }
        }
    }
    Item {
        id: levelStage
        readonly property bool live: page.hasOutput && !Sys.muted
        Layout.fillWidth: true
        // T-0229: on the black glass the stage wears the Board's frame, like the hero's ledger under it and every section
        // of the page (T-0218 framed the ledger and left the stage bare); the brow keeps the figure clear of the line
        readonly property int brow: Theme.mxBleed ? Theme.s5 : 0
        implicitHeight: stageRow.implicitHeight + 2 * Theme.s6 + levelStage.brow
        Accessible.role: Accessible.Grouping
        Accessible.name: qsTr("Output")
        HoverHandler { id: levelHov }
        BoardFrame { anchors.fill: parent; capH: 20; title: qsTranslate("SetHero", "Overview"); lit: levelHov.hovered }

        // the plum hairline over the stage: it fades out before the corners, and dims while nothing can sound
        // (the old look's line; on the black glass the frame's line stands in its place)
        Rectangle {
            id: stageHair
            visible: !Theme.mxBleed
            x: Theme.s5
            width: parent.width - 2 * Theme.s5
            height: 1
            opacity: levelStage.live ? 1 : 0.5
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                GradientStop { position: 0.5; color: Theme.soften(Theme.swaPlumLit, 0.78) }
                GradientStop { position: 1.0; color: Theme.soften(Theme.swaPlumLit, 0) }
            }
            Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        }
        RowLayout {
            id: stageRow
            x: Theme.s5
            y: Theme.s6 + levelStage.brow
            width: parent.width - 2 * Theme.s5
            spacing: Theme.s7

            // the level, set large: a figure only when there is an output to read it from
            Row {
                id: stageFigure
                Layout.alignment: Qt.AlignVCenter
                Layout.minimumWidth: Math.ceil(Theme.tJumbo * 1.9)
                spacing: Theme.s1
                opacity: levelStage.live ? 1 : 0.55
                Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                Text {
                    id: stageNumber
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: page.hasOutput ? String(Math.round(page.stageLevel * 100)) : "—"
                    color: Theme.swText
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tJumbo
                    font.weight: Font.Light
                    font.features: ({ "tnum": 1 })
                }
                Text {
                    anchors.baseline: stageNumber.baseline
                    visible: page.hasOutput
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: "%"
                    color: Theme.swLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tTitle
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: Theme.s4

                // what the sound comes out of
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    SetGlyph {          // the kit's own glyph, so the speaker here is the speaker of the rows below
                        Layout.alignment: Qt.AlignVCenter
                        mx: Theme.mx; plain: true
                        name: page._volumeGlyph(page.stageLevel, Sys.muted || !page.hasOutput)
                        size: 16
                        color: Sys.muted ? (levelStage.live ? Theme.swText : Theme.swHint) : !levelStage.live ? Theme.swHint : Theme.swText
                    }
                    Text {
                        id: stageName
                        Layout.fillWidth: true
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: page.hasOutput ? Sys.sinkLabel(Sys.playbackSink) : qsTr("No output device")
                        color: Theme.swText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        font.weight: Theme.wStrong
                        elide: Text.ElideRight
                    }
                }

                // the ladder: one tick per step, lit up to the level, the last lit tick in the accent
                Item {
                    id: stageLadder
                    readonly property int steps: Math.max(12, Math.min(48, Math.floor(width / 9)))
                    readonly property int lit: Math.round(page.stageLevel * stageLadder.steps)
                    Layout.fillWidth: true
                    implicitHeight: Theme.s10
                    activeFocusOnTab: page.hasOutput
                    Accessible.role: Accessible.Slider
                    Accessible.name: qsTr("Volume")
                    Accessible.description: Math.round(page.stageLevel * 100) + "%"
                    Accessible.focusable: page.hasOutput
                    Accessible.onIncreaseAction: page.stageSet(page.stageLevel + 0.02)
                    Accessible.onDecreaseAction: page.stageSet(page.stageLevel - 0.02)
                    Keys.onPressed: function (ev) {
                        if (ev.key === Qt.Key_Right || ev.key === Qt.Key_Plus) { page.stageSet(page.stageLevel + 0.02); ev.accepted = true; }
                        else if (ev.key === Qt.Key_Left || ev.key === Qt.Key_Minus) { page.stageSet(page.stageLevel - 0.02); ev.accepted = true; }
                        else if (ev.key === Qt.Key_Space || ev.key === Qt.Key_M) { page.stageMute(); ev.accepted = true; }
                    }
                    Repeater {
                        model: stageLadder.steps
                        delegate: Rectangle {
                            id: tick
                            required property int index
                            readonly property bool on: tick.index < stageLadder.lit
                            readonly property bool tip: tick.index === stageLadder.lit - 1
                            x: Math.round(tick.index * stageLadder.width / stageLadder.steps)
                            width: Math.max(2, Math.floor(stageLadder.width / stageLadder.steps) - 4)
                            height: Math.round(Theme.s4 + (stageLadder.height - Theme.s4) * (tick.index + 1) / stageLadder.steps)
                            anchors.bottom: parent.bottom
                            radius: 1
                            color: !tick.on ? Theme.soften(Theme.swText, ladderHov.hovered || stageLadder.activeFocus ? 0.26 : 0.14)
                                 : !levelStage.live ? Theme.swHint
                                 : tick.tip ? Theme.swOk : Theme.swText
                        }
                    }
                    HoverHandler { id: ladderHov; enabled: page.hasOutput; cursorShape: Qt.PointingHandCursor }
                    MouseArea {
                        id: ladderDrag
                        anchors.fill: parent
                        enabled: page.hasOutput
                        preventStealing: true
                        onPressed: function (m) { stageLadder.forceActiveFocus(); page.stageSet(m.x / width); }
                        onPositionChanged: function (m) { if (ladderDrag.pressed) page.stageSet(m.x / width); }
                    }
                    FocusRing { anchors.fill: parent; anchors.margins: -Theme.s2; active: stageLadder.activeFocus; radius: Theme.r1 }
                }

                // the small things: its state, who is playing, how loud, and whether anything is listening
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    StagePill {
                        word: !page.hasOutput ? qsTr("Silent") : Sys.muted ? qsTr("Muted") : page.stagePlaying > 0 ? qsTr("Playing") : qsTr("Ready")
                        light: levelStage.live ? Theme.swOk : Theme.swHint
                        hollow: !levelStage.live
                    }
                    StagePill {
                        visible: page.stagePlaying > 0
                        word: page._apps(page.stagePlaying)
                        light: Theme.swLabel
                    }
                    StagePill {
                        visible: levelStage.live && (page.stageLevel >= 0.85 || page.stageLevel < 0.15)
                        word: page.stageLevel >= 0.85 ? qsTr("Loud") : qsTr("Very quiet")
                        light: page.stageLevel >= 0.85 ? Theme.swWarn : Theme.swHint
                    }
                    StagePill {
                        visible: page.recording.length > 0
                        word: qsTr("%1 listening").arg(page._apps(page.recording.length))
                        light: Theme.swWarn
                    }
                }
            }

            // the mute key: round, gives under the press, and shows the request while the system answers
            Item {
                id: stageMuteKey
                visible: page.hasOutput
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: Theme.s12
                Layout.preferredHeight: Theme.s12
                activeFocusOnTab: true
                opacity: muteMark.pending ? 0.6 : 1
                scale: muteTap.pressed ? 0.985 : 1
                Accessible.role: Accessible.Button
                Accessible.name: Sys.muted ? qsTr("Unmute") : qsTr("Mute")
                Accessible.focusable: true
                Accessible.onPressAction: page.stageMute()
                Keys.onPressed: function (ev) {
                    if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { page.stageMute(); ev.accepted = true; }
                }
                Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }
                Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: Theme.soften(Theme.swText, muteTap.pressed ? 0.16 : muteHov.hovered ? 0.10 : Sys.muted ? 0.07 : 0.03)
                    border.width: 1
                    border.color: Theme.soften(Theme.swaPlumLit, muteHov.hovered || Sys.muted ? 0.62 : 0.30)
                    Behavior on color { ColorAnimation { duration: Theme.durHover } }
                }
                SetGlyph {
                    anchors.centerIn: parent
                    mx: Theme.mx; plain: true
                    name: Sys.muted ? "sound-off" : page._volumeGlyph(page.stageLevel, false)
                    size: 18
                    color: (Sys.muted ? Theme.swLabel : Theme.swText)
                }
                HoverHandler { id: muteHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: muteTap; onTapped: page.stageMute() }
                FocusRing { anchors.fill: parent; active: stageMuteKey.activeFocus; radius: stageMuteKey.width / 2 }
            }
        }
    }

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
    // T-0166: the icon of the app a stream belongs to: the one the stream names, else its program's or its name's desktop entry
    function streamIcon(n) {
        var p = (n && n.properties) || ({});
        var named = String(p["application.icon-name"] || "");
        if (named !== "" && LookIcons.path(named) !== "") return named;
        return page.appIconFor(p["application.process.binary"]) || page.appIconFor(p["application.name"]);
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
                lead: SetAppIcon { icon: page.streamIcon(appRow.modelData); name: Sys.streamLabel(appRow.modelData); size: 32 }      // T-0166: the app's own icon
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
                lead: SetAppIcon { icon: page.streamIcon(inRow.modelData); name: Sys.streamLabel(inRow.modelData); size: 32 }      // T-0166: the app's own icon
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
        note: qsTr("The sounds for notifications and for plugging in the charger. ")
              + qsTr("This does not change the volume of music or videos.")

        SetRow {
            icon: SettingsStore.boolValue("ui_sounds", true) ? "sound-high" : "sound-off"
            title: qsTr("System UI sounds")
            sub: qsTr("Off silences those · alarms, sign-in and lock sounds still play")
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
            // T-0122: hidden (grammar 9c). Nothing plays a press sound, and the edge and lock sounds are started outside
            // Sys.playSound, which is what reads these three switches. The keys stay, and stay in the Reset list.
            available: false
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
            // T-0122: hidden, see Press
            available: false
            SetSwitch { key: "ui_sound_knock"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            icon: "lock"
            title: qsTr("Lock")
            sub: qsTr("Plays when the screen locks and unlocks")
            // T-0122: hidden, see Press
            available: false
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
