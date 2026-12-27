pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Personalization ▸ Fonts & text size: the FONT STUDIO (T-0081, 2026-12-21).
//
// ── one choice, one writer ──────────────────────────────────────────────
// The choices live in SettingsStore like every other setting, and `nyxus-fonts` carries them out:
//
//   fontconfig    ~/.config/fontconfig/conf.d/65-nyxus-fonts.conf: which fonts programs get, and how
//                 sharply every program draws them
//   GTK apps      gsettings org.gnome.desktop.interface; running apps follow at once
//   Qt apps       qt6ct.conf / qt5ct.conf, read when the app starts
//
// This page used to do that with a shell script of its own. Three faults went with it: the Qt step ended in
// an awk error nobody saw, a change made while the one before was being saved was dropped, and fonts.conf was
// written over whole, taking the shell's own crisp-text rule (Q-042) with it. fonts.conf is never written now.
//
// Theme resolves ui_font_family / ui_font_mono and scales its ladder from ui_font_size × font_scale (TRK-4210),
// so this window and the shell follow the family and size at once. HOW SHARP the shell draws is read when it
// starts, which is why the preset tiles show pictures drawn outside the shell, by the rules each preset writes.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Fonts & text size")
    blurb: qsTr("The typefaces the desktop uses, how big they are, and how sharply they are drawn.")

    // ══ THE CHOICES ════════════════════════════════════════════════════
    readonly property var fontKeys: ["ui_font_family", "ui_font_mono", "ui_font_display", "ui_font_size", "font_scale",
                                     "font_hinting", "font_hintstyle", "font_rgba", "font_lcdfilter"]
    readonly property string family: SettingsStore.stringValue("ui_font_family", "Inter")
    readonly property string mono:   SettingsStore.stringValue("ui_font_mono", "JetBrainsMono Nerd Font")
    readonly property string display: SettingsStore.stringValue("ui_font_display", "Inter Display")
    readonly property int    size:   SettingsStore.numberValue("ui_font_size", 11)
    // TRK-3463: `font_scale` is the one key for the scale, shared with Accessibility and Prefs.textScale.
    readonly property real   textScale: SettingsStore.numberValue("font_scale", 1.0)
    // `font_hinting` was an on/off switch. It is kept in step for anything that still reads it, and it decides
    // until a level has been picked.
    readonly property string hintstyle: {
        var s = SettingsStore.stringValue("font_hintstyle", "");
        if (["none", "hintslight", "hintmedium", "hintfull"].indexOf(s) >= 0) return s;
        return SettingsStore.boolValue("font_hinting", true) ? "hintslight" : "none";
    }
    readonly property string rgba:   SettingsStore.stringValue("font_rgba", "rgb")
    readonly property string lcdfilter: SettingsStore.stringValue("font_lcdfilter", "lcddefault")
    readonly property int    basePx: Math.round(page.size * 1.333 * page.textScale)
    // hinting this window can show at once, without the restart
    readonly property int    hintPref: page.hintstyle === "none" ? Font.PreferNoHinting
                                     : page.hintstyle === "hintfull" ? Font.PreferFullHinting : Font.PreferVerticalHinting

    // The same four recipes `nyxus-fonts apply --preset` knows (test_font_studio.py holds the two lists together).
    readonly property var presets: [
        { id: "retina4k", hint: "hintslight", rgba: "none", lcd: "lcddefault", name: qsTr("4K Retina Crisp"),
          about: qsTr("For 4K and other screens with very small pixels. Letters keep their true shape in clean black and white.") },
        { id: "tv32", hint: "hintfull", rgba: "none", lcd: "lcddefault", name: qsTr("32\" TV Sharp"),
          about: qsTr("For a TV or a large 1080p screen. Strokes sit on whole pixels, so text is solid and reads from further away.") },
        { id: "balanced", hint: "hintslight", rgba: "rgb", lcd: "lcddefault", name: qsTr("Balanced"),
          about: qsTr("For an ordinary monitor or laptop. Uses the three colour stripes in every pixel for finer edges.") },
        { id: "smooth", hint: "none", rgba: "rgb", lcd: "lcdlight", name: qsTr("Smooth"),
          about: qsTr("Soft and even, the way a Mac draws text. Letters are never bent to fit the pixels.") }
    ]
    readonly property string presetId: {
        var lcd = page.rgba === "none" ? "lcddefault" : page.lcdfilter;      // no subpixels: the filter does nothing
        for (let i = 0; i < page.presets.length; ++i) {
            let p = page.presets[i];
            if (p.hint === page.hintstyle && p.rgba === page.rgba && p.lcd === lcd) return p.id;
        }
        return "custom";
    }
    readonly property string presetName: {
        for (let i = 0; i < page.presets.length; ++i)
            if (page.presets[i].id === page.presetId) return page.presets[i].name;
        return qsTr("Custom");
    }
    function choosePreset(p) {
        SettingsStore.setValues({ font_hintstyle: p.hint, font_hinting: p.hint !== "none", font_rgba: p.rgba, font_lcdfilter: p.lcd });
    }

    // ══ THE TOOL ═══════════════════════════════════════════════════════
    readonly property string execPath: "PATH=" + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin") + ":" + Quickshell.env("PATH")
    property var families: []
    property var monoFamilies: []
    property var displayFamilies: []
    property var pairings: []
    property var moreFonts: []            // curated fonts the App Store has and this computer does not
    property bool probed: false
    property var live: null               // the last `nyxus-fonts status`: what programs really get, and the screens
    property bool foreign: false          // the fonts were changed with the command, not here
    property var samples: ({})            // preset id -> { file, width, height }
    property int sampleTake: 0
    property string applyNote: ""
    property string queued: ""

    function answer(text) {
        var v = null;
        try { v = JSON.parse(String(text)); } catch (e) { v = null; }
        return v;
    }
    function has(name) {
        for (let i = 0; i < page.families.length; ++i)
            if (page.families[i].value === name) return true;
        return !page.probed || page.listFailed;      // no list: nobody can say it is gone, so it is still sent
    }
    // A chosen font that has since been removed is left out, so it cannot hold up every other change.
    function fontArgs() {
        var out = [];
        if (page.has(page.family)) out.push("--ui=" + page.family);
        if (page.has(page.mono)) out.push("--mono=" + page.mono);
        if (page.has(page.display)) out.push("--display=" + page.display);
        return out;
    }

    // `apply` or `reset`. A change made while the one before is still being saved waits its turn.
    function send(verb) {
        page.foreign = false;
        if (applier.running) { page.queued = verb; return; }
        page.queued = "";
        var cmd = ["env", page.execPath, "nyxus-fonts", verb, "--apps", "--json"];
        if (verb === "apply")
            cmd = cmd.concat(page.fontArgs(), ["--size=" + page.size, "--scale=" + page.textScale.toFixed(2),
                "--hinting=" + page.hintstyle, "--subpixel=" + page.rgba, "--lcdfilter=" + page.lcdfilter]);
        applier.command = cmd;
        applier.running = true;
    }
    function apply() { page.send("apply"); }
    readonly property bool saving: applier.running || page.queued !== ""

    Process {
        id: applier
        running: false
        property bool answered: false
        onStarted: applier.answered = false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = page.answer(this.text);
                if (!v) return;
                applier.answered = true;
                page.applyNote = !v.ok ? qsTr("Not saved: %1").arg(String(v.error))
                    : v.warnings && v.warnings.length > 0 ? String(v.warnings[0]) : "";
            }
        }
        stderr: StdioCollector {
            onStreamFinished: { var m = String(this.text).trim(); if (m !== "") console.warn("Fonts: " + m); }
        }
        // a failure is said in the row it came from (audit P6)
        onExited: function (code) {
            if (code !== 0 && !applier.answered) page.applyNote = qsTr("Could not apply the font change");
        }
        onRunningChanged: {
            if (applier.running) return;
            if (page.queued !== "") { page.send(page.queued); return; }
            page.readStatus();
            page.drawSamples();
        }
    }

    Process {
        id: fontList
        running: false
        command: ["env", page.execPath, "nyxus-fonts", "list", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = page.answer(this.text);
                // T-0244: a dead list tool is not "0 fonts installed"
                if (!v || !v.ok) { page.listFailed = true; return; }
                page.listFailed = false;
                // best ones for the job first, then the rest of their kind, then everything else
                function options(role, onlyMono) {
                    var shelves = [[], [], []];
                    for (let i = 0; i < v.families.length; ++i) {
                        let f = v.families[i];
                        if (onlyMono && !f.monospace) continue;
                        let at = f.role !== role ? 2 : f.curated ? 0 : 1;
                        shelves[at].push({ value: f.name, label: f.name, sub: at === 0 ? qsTr("Recommended") : "" });
                    }
                    return shelves[0].concat(shelves[1], shelves[2]);
                }
                page.families = options("ui", false);
                page.monoFamilies = options("mono", true);
                page.displayFamilies = options("display", false);
                page.pairings = v.pairings.filter(function (p) { return p.installed; })
                    .concat(v.pairings.filter(function (p) { return !p.installed; }));
                page.moreFonts = v.curated.filter(function (c) { return !c.installed && c.package; });
            }
        }
        onExited: function (code) { if (code !== 0) page.listFailed = true; }
        onRunningChanged: if (!fontList.running) { page.probed = true; page.drawSamples(); }
    }
    property bool listFailed: false

    property bool reread: false
    function readStatus() { if (statusProc.running) page.reread = true; else statusProc.running = true; }
    Process {
        id: statusProc
        running: false
        onRunningChanged: if (!statusProc.running && page.reread) { page.reread = false; statusProc.running = true; }
        command: ["env", page.execPath, "nyxus-fonts", "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                var s = page.answer(this.text);
                if (!s || !s.ok) { page.live = null; page.foreign = false; return; }      // no answer: not the last one again
                page.live = s;
                page.foreign = s.source === "studio" && !applier.running && page.queued === ""
                    && (s.ui !== page.family || s.mono !== page.mono || s.display !== page.display || s.hinting !== page.hintstyle
                        || s.subpixel !== page.rgba || (page.rgba !== "none" && s.lcdfilter !== page.lcdfilter));
            }
        }
    }

    // The preset tiles' pictures: the interface font at its real size, once by the rules of each preset.
    property bool redraw: false
    property string drawnFor: ""          // the font and size they show; a preset click leaves both alone, so no blinking
    function drawSamples() {
        if (samplesProc.running) { page.redraw = true; return; }
        page.redraw = false;
        var px = Math.max(8, Math.min(60, Math.round(page.basePx * Theme.dpr)));
        if (page.drawnFor === page.family + "|" + px) return;
        page.drawnFor = page.family + "|" + px;
        samplesProc.command = ["env", page.execPath, "nyxus-fonts", "preview", "--all", "--json", "--px=" + px,
                               "--text=" + qsTr("Rag 0123 text")].concat(page.fontArgs());
        samplesProc.running = true;
    }
    Process {
        id: samplesProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = page.answer(this.text), out = {};
                if (v && v.ok)
                    for (let i = 0; i < v.samples.length; ++i) out[v.samples[i].id] = v.samples[i];
                if (Object.keys(out).length === 0) page.drawnFor = "";      // none came: try again next time
                page.sampleTake += 1;
                page.samples = out;
            }
        }
        onRunningChanged: if (!samplesProc.running && page.redraw) page.drawSamples()
    }

    Component.onCompleted: { fontList.running = true; statusProc.running = true; userFontProc.running = true; }
    // read again when the Settings window is shown again ("could not be read" stayed for as long as the page lived),
    // and what an earlier action had to say is over
    onReshown: {
        fontList.running = true;
        page.readStatus();
        userFontProc.running = true;
        if (!page.saving) page.applyNote = "";
        if (!installProc.running && !trashProc.running) page.fontNote = "";
        if (!shellRestart.running) page.shellNote = "";
    }

    // Nothing chosen here any more (Reset, or the last choice undone elsewhere) = back to the defaults.
    readonly property bool untouched: {
        var d = SettingsStore.doc;
        for (let i = 0; i < page.fontKeys.length; ++i)
            if (d && d[page.fontKeys[i]] !== undefined && d[page.fontKeys[i]] !== null) return false;
        return true;
    }
    Connections {
        target: SettingsStore
        function onCommitted(keys) {
            for (let i = 0; i < keys.length; ++i)
                if (page.fontKeys.indexOf(String(keys[i])) >= 0) { page.send(page.untouched ? "reset" : "apply"); return; }
        }
    }

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            art: "type"; artState: ({ face: page.family, v: Math.min(1, Theme.typeScale / 2) })
            title: page.family
            status: page.probed ? qsTr("%1 pt").arg(page.size) : qsTr("Reading"); statusTone: page.probed ? "ok" : "dim"
            sub: qsTr("The face of the desktop. Code and terminals are set in %1.").arg(page.mono)
            live: ColumnLayout { Layout.fillWidth: true; spacing: 2
                Text { Layout.fillWidth: true; textFormat: Text.PlainText; text: qsTr("The quick brown fox jumps over the lazy dog"); color: Theme.mbW; font.family: page.family; font.pixelSize: Theme.typePx(20); elide: Text.ElideRight; renderType: Theme.textCrisp }
                Text { Layout.fillWidth: true; textFormat: Text.PlainText; text: "0123456789  {}[]()  il1I O0  => != "; color: Theme.mbT2; font.family: page.mono; font.pixelSize: Theme.typePx(13); elide: Text.ElideRight; renderType: Theme.textCrisp } }
            note: page.applyNote
            reads: [
                page.listFailed ? { label: qsTr("Installed"), value: "—", note: qsTr("could not be read") }
                : { label: qsTr("Installed"), value: page.probed ? String(page.families.length) : "", note: page.probed ? qsTr("%1 of them for code").arg(page.monoFamilies.length) : qsTr("counting…") },
                { label: qsTr("Scale"), value: String(Math.round(Theme.typeScale * 100)), unit: "%", frac: Math.min(1, Theme.typeScale / 2), note: qsTr("everywhere at once") },
                { label: qsTr("Yours"), value: page.userFontsFailed ? "—" : page.userFontsRead ? String(page.userFonts.length) : "", note: page.userFontsFailed ? qsTr("not readable") : page.userFontsRead ? qsTr("added by you") : qsTr("Reading…") } ]
            SetButton { text: qsTr("Accessibility"); icon: "access"; onClicked: Bus.openSettings("access") }
            SetButton { text: qsTr("Appearance"); icon: "brush"; onClicked: Bus.openSettings("appearance") }
        }
    }

    // Only there when `nyxus-fonts` was used in a terminal and the two disagree: neither side is overruled in silence.
    SetCard {
        visible: page.foreign
        heading: qsTr("Changed in a terminal")
        SetRow {
            icon: "term"
            title: qsTr("Programs use other fonts than this page")
            sub: page.live ? qsTr("%1, %2 and %3").arg(page.live.ui).arg(page.live.mono).arg(page.live.display) : ""
            Row {
                spacing: Theme.s4
                SetButton {
                    text: qsTr("Use them here")
                    primary: true
                    onClicked: {
                        var s = page.live;
                        SettingsStore.setValues({ ui_font_family: s.ui, ui_font_mono: s.mono, ui_font_display: s.display,
                            font_hintstyle: s.hinting, font_hinting: s.hinting !== "none", font_rgba: s.subpixel, font_lcdfilter: s.lcdfilter });
                    }
                }
                SetButton { text: qsTr("Keep mine"); onClicked: page.apply() }
            }
        }
    }

    // ══ LIVE PREVIEW ═══════════════════════════════════════════════════
    // The three chosen fonts at the chosen size, set the way a real window sets them. It follows every change at
    // once, the hinting included.
    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property var timeParts: Qt.formatTime(clock.date, Prefs.timeFmt).split(" ")
    property string words: ""
    SetCard {
        heading: qsTr("Live preview"); bare: true
        summary: page.presetName
        Item {
            id: pv
            Layout.fillWidth: true
            implicitHeight: pvCol.implicitHeight + 2 * Theme.s5
            ColumnLayout {
                id: pvCol
                x: Theme.s6; y: Theme.s5
                width: pv.width - 2 * Theme.s6
                spacing: Theme.s6

                GridLayout {
                    Layout.fillWidth: true
                    columns: pv.width >= 620 ? 2 : 1
                    columnSpacing: Theme.s9; rowSpacing: Theme.s5
                    ColumnLayout {
                        Layout.alignment: Qt.AlignTop
                        spacing: Theme.s1
                        Row {
                            spacing: Theme.s4
                            Text { id: digits; textFormat: Text.PlainText; renderType: Theme.textCrisp; text: page.timeParts[0]; color: Theme.mbW
                                   font.family: page.display; font.pixelSize: page.basePx * 5; font.weight: Font.DemiBold; font.hintingPreference: page.hintPref }
                            Text { visible: page.timeParts.length > 1; anchors.baseline: digits.baseline; textFormat: Text.PlainText; renderType: Theme.textCrisp
                                   text: page.timeParts.length > 1 ? page.timeParts[1] : ""; color: Theme.mbT2
                                   font.family: page.display; font.pixelSize: Math.round(page.basePx * 1.6); font.hintingPreference: page.hintPref }
                        }
                        Text { textFormat: Text.PlainText; renderType: Theme.textCrisp; text: Qt.formatDate(clock.date, "dddd, MMMM d"); color: Theme.mbT1
                               font.family: page.display; font.pixelSize: Math.round(page.basePx * 1.25); font.hintingPreference: page.hintPref }
                        MbT { px: 10.5; tone: 3; text: page.display }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                        spacing: Theme.s4
                        Text { Layout.fillWidth: true; textFormat: Text.PlainText; renderType: Theme.textCrisp; color: Theme.mbW; elide: Text.ElideRight
                               text: page.words.trim() !== "" ? page.words : qsTr("Welcome back")
                               font.family: page.family; font.pixelSize: Math.round(page.basePx * 1.7); font.weight: Font.DemiBold; font.hintingPreference: page.hintPref }
                        Text { Layout.fillWidth: true; textFormat: Text.PlainText; renderType: Theme.textCrisp; color: Theme.mbT1
                               wrapMode: Text.WordWrap; maximumLineCount: 5; elide: Text.ElideRight; lineHeight: 1.3
                               text: page.words.trim() !== "" ? page.words
                                   : qsTr("Your backup finished at 9:41 and 1,208 photos are safe. Two updates are ready; they take about three minutes and nothing you have open will close.")
                               font.family: page.family; font.pixelSize: page.basePx; font.hintingPreference: page.hintPref }
                        MbT { px: 10.5; tone: 3; text: qsTr("%1 at %2 px").arg(page.family).arg(page.basePx) }
                    }
                }
                Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.mbA(0.07) }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s1
                    Repeater {
                        model: [ "def crisp(size: float) -> bool:", "    return size >= 0.85 and size != 0  # 0O 1lI |", "assert crisp(11.0), {\"font\": [\"ok\"]}" ]
                        Text { required property string modelData
                               Layout.fillWidth: true; textFormat: Text.PlainText; renderType: Theme.textCrisp; elide: Text.ElideRight
                               text: modelData; color: Theme.mbT1; font.family: page.mono; font.pixelSize: page.basePx; font.hintingPreference: page.hintPref }
                    }
                    MbT { px: 10.5; tone: 3; text: page.mono }
                }
                SetField {
                    Layout.fillWidth: false; Layout.preferredWidth: Math.min(420, pvCol.width)
                    maximumLength: 160
                    placeholder: qsTr("Type your own words to see them here")
                    onEdited: function (t) { page.words = t; }
                }
            }
        }
    }

    // ══ SHARPNESS ══════════════════════════════════════════════════════
    function suits(id) {
        var list = page.live ? page.live.screens : [], out = [];
        for (let i = 0; i < list.length; ++i)
            if (list[i].preset === id) out.push(qsTr("%1-inch").arg(Math.round(list[i].inches)));
        return out.length === 0 ? "" : qsTr("Best for your %1").arg(out.join(qsTr(" and ")));
    }
    SetCard {
        heading: qsTr("Sharpness"); bare: true
        Item {
            id: pw
            Layout.fillWidth: true
            implicitHeight: presetGrid.implicitHeight + presetFoot.implicitHeight + 3 * Theme.s4
            GridLayout {
                id: presetGrid
                x: Theme.s6; y: Theme.s4
                width: pw.width - 2 * Theme.s6
                columns: Theme.typeScale >= 1.5 || presetGrid.width < 620 ? 1 : 2
                columnSpacing: Theme.s4; rowSpacing: Theme.s4
                Repeater {
                    model: page.presets
                    Item {
                        id: pt
                        required property var modelData
                        readonly property bool on: page.presetId === pt.modelData.id
                        readonly property var sample: page.samples[pt.modelData.id] || null
                        readonly property string source: pt.sample ? "file://" + pt.sample.file + "?take=" + page.sampleTake : ""
                        readonly property string suited: page.suits(pt.modelData.id)
                        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true
                        implicitHeight: ptCol.implicitHeight + 2 * Theme.s5
                        activeFocusOnTab: true
                        Keys.onReturnPressed: page.choosePreset(pt.modelData)
                        Keys.onEnterPressed: page.choosePreset(pt.modelData)
                        Keys.onSpacePressed: page.choosePreset(pt.modelData)
                        MbPool { anchors.fill: parent; kind: "tile"; plain: true; radius: Theme.r1; wear: false; hover: pth.hovered && !pt.on }
                        Rectangle { anchors.fill: parent; radius: Theme.r1; color: "transparent"; antialiasing: true
                                    border.width: 1; border.color: Theme.mbA(pt.on ? 0.30 : 0.10) }
                        FocusRing { anchors.fill: parent; radius: Theme.r1; active: pt.activeFocus }      // T-0187: the one outline (was a brighter rim)
                        MbMark { on: pt.on; under: true }
                        ColumnLayout {
                            id: ptCol
                            x: Theme.s5; y: Theme.s5
                            width: pt.width - 2 * Theme.s5
                            spacing: Theme.s4
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s4
                                MbT { px: 14; tone: 0; text: String(pt.modelData.name) }
                                MbT { Layout.fillWidth: true; px: 10.5; tone: 1; text: pt.suited; elide: Text.ElideRight; horizontalAlignment: Text.AlignRight }
                            }
                            RowLayout {
                                visible: pt.sample !== null
                                Layout.fillWidth: true
                                spacing: Theme.s5
                                // the first letters, four times larger, every pixel a hard square
                                Item {
                                    Layout.preferredWidth: Math.min(Math.round(page.basePx * 7.6), Math.round(pt.width * 0.42))
                                    Layout.preferredHeight: loupe.height
                                    clip: true
                                    Image { id: loupe; cache: false; smooth: false; asynchronous: true; source: pt.source
                                            width: pt.sample ? pt.sample.width * 4 / Theme.dpr : 0; height: pt.sample ? pt.sample.height * 4 / Theme.dpr : 0 }
                                }
                                Item {
                                    Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter
                                    Layout.preferredHeight: actual.height
                                    clip: true
                                    Image { id: actual; cache: false; smooth: false; asynchronous: true; source: pt.source
                                            width: pt.sample ? pt.sample.width / Theme.dpr : 0; height: pt.sample ? pt.sample.height / Theme.dpr : 0 }
                                }
                            }
                            MbT { Layout.fillWidth: true; px: 12; tone: 2; wrapMode: Text.WordWrap; text: String(pt.modelData.about) }
                        }
                        HoverHandler { id: pth; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: page.choosePreset(pt.modelData) }
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: String(pt.modelData.name)
                        Accessible.description: String(pt.modelData.about)
                        Accessible.checkable: true
                        Accessible.checked: pt.on
                        Accessible.onPressAction: page.choosePreset(pt.modelData)
                    }
                }
            }
            MbT {
                id: presetFoot
                x: Theme.s6; y: presetGrid.y + presetGrid.height + Theme.s4
                width: pw.width - 2 * Theme.s6
                px: 11.5; tone: 2; wrapMode: Text.WordWrap
                text: Object.keys(page.samples).length > 0
                      ? qsTr("The pictures are drawn on this computer by the rules of each preset: four times larger, then at real size.")
                      : qsTr("No pictures: drawing them needs the pango-view tool.")
                visible: page.sampleTake > 0
            }
        }
    }

    // ══ PAIRINGS ═══════════════════════════════════════════════════════
    // Three fonts that belong together, in one click. One with a font missing says which, and cannot be picked.
    function choosePair(p) {
        if (p.installed) SettingsStore.setValues({ ui_font_family: p.ui, ui_font_mono: p.mono, ui_font_display: p.display });
    }
    SetCard {
        visible: page.pairings.length > 0
        heading: qsTr("Pairings"); bare: true
        Item {
            id: rw
            Layout.fillWidth: true
            implicitHeight: pairGrid.implicitHeight + 2 * Theme.s4
            GridLayout {
                id: pairGrid
                x: Theme.s6; y: Theme.s4
                width: rw.width - 2 * Theme.s6
                columns: Theme.typeScale >= 1.5 ? 1 : pairGrid.width >= 720 ? 3 : 2
                columnSpacing: Theme.s4; rowSpacing: Theme.s4
                Repeater {
                    model: page.pairings
                    Item {
                        id: pr
                        required property var modelData
                        readonly property bool ready: !!pr.modelData.installed
                        readonly property bool on: page.family === pr.modelData.ui && page.mono === pr.modelData.mono && page.display === pr.modelData.display
                        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true
                        implicitHeight: prCol.implicitHeight + 2 * Theme.s5
                        opacity: pr.ready ? 1 : 0.55
                        activeFocusOnTab: pr.ready
                        Keys.onReturnPressed: page.choosePair(pr.modelData)
                        Keys.onEnterPressed: page.choosePair(pr.modelData)
                        Keys.onSpacePressed: page.choosePair(pr.modelData)
                        MbPool { anchors.fill: parent; kind: "tile"; plain: true; radius: Theme.r1; wear: false; hover: prh.hovered && pr.ready && !pr.on }
                        Rectangle { anchors.fill: parent; radius: Theme.r1; color: "transparent"; antialiasing: true
                                    border.width: 1; border.color: Theme.mbA(pr.on ? 0.30 : 0.10) }
                        FocusRing { anchors.fill: parent; radius: Theme.r1; active: pr.activeFocus }      // T-0187: the one outline (was a brighter rim)
                        MbMark { on: pr.on; under: true }
                        ColumnLayout {
                            id: prCol
                            x: Theme.s5; y: Theme.s5
                            width: pr.width - 2 * Theme.s5
                            spacing: Theme.s2
                            MbT { px: 11.5; tone: 2; text: String(pr.modelData.name) }
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.minimumHeight: Theme.typePx(34); Layout.maximumHeight: Theme.typePx(34)     // every font measures differently; the tiles do not
                                spacing: Theme.s5
                                Text { textFormat: Text.PlainText; renderType: Theme.textCrisp; text: "Aa"; color: Theme.mbW
                                       font.family: String(pr.modelData.ui); font.pixelSize: Theme.typePx(24) }
                                Text { textFormat: Text.PlainText; renderType: Theme.textCrisp; text: "10:28"; color: Theme.mbW
                                       font.family: String(pr.modelData.display); font.pixelSize: Theme.typePx(24) }
                                Text { Layout.fillWidth: true; textFormat: Text.PlainText; renderType: Theme.textCrisp; text: "{ 0O } =>"; color: Theme.mbT1; elide: Text.ElideRight
                                       font.family: String(pr.modelData.mono); font.pixelSize: Theme.typePx(14) }
                            }
                            MbT { Layout.fillWidth: true; px: 10.5; tone: 3; elide: Text.ElideRight
                                  text: pr.ready ? qsTr("%1, %2, %3").arg(pr.modelData.ui).arg(pr.modelData.mono).arg(pr.modelData.display)
                                                 : qsTr("Needs %1").arg(pr.modelData.missing.join(", ")) }
                        }
                        HoverHandler { id: prh; enabled: pr.ready; cursorShape: Qt.PointingHandCursor }
                        TapHandler { enabled: pr.ready; onTapped: page.choosePair(pr.modelData) }
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: String(pr.modelData.name)
                        Accessible.checkable: true
                        Accessible.checked: pr.on
                        Accessible.onPressAction: page.choosePair(pr.modelData)
                    }
                }
            }
        }
    }

    // ══ settings-centrepieces-1212 · the specimen, and choosing a face by eye ══
    property string faceKind: "ui"          // which face the tiles choose: "ui" (interface) | "mono" (code) | "display" (clock)
    SetCard {
        visible: Theme.mxBleed
        heading: qsTr("Specimen"); bare: true
        SetTypeSpecimen {
            family: page.family; mono: page.mono
            basePx: page.basePx
        }
    }
    SetCard {
        visible: Theme.mxBleed && page.probed && page.families.length > 0
        heading: qsTr("Choose by eye"); bare: true
        SetChoice {
            Layout.leftMargin: Theme.s6
            options: [ { value: "ui", label: qsTr("Interface") }, { value: "mono", label: qsTr("Code") }, { value: "display", label: qsTr("Display") } ]
            defaultValue: "ui"
            onChosen: function (v) { page.faceKind = String(v); }
        }
        SetFacePick {
            key: page.faceKind === "mono" ? "ui_font_mono" : page.faceKind === "display" ? "ui_font_display" : "ui_font_family"
            defaultValue: page.faceKind === "mono" ? "JetBrainsMono Nerd Font" : page.faceKind === "display" ? "Inter Display" : "Inter"
            options: page.faceKind === "mono" ? page.monoFamilies : page.faceKind === "display" ? page.displayFamilies : page.families
            sample: page.faceKind === "mono" ? "0O 1lI {} => !=" : page.faceKind === "display" ? "10:28 345679" : "Aa Bb Cc 0123"
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("Type")
            tone: page.tone

            SetRow {
                icon: "type"
                minH: 70
                title: qsTr("%1 · %2 pt").arg(page.family).arg(page.size)
                sub: qsTr("Monospace %1 · scale %2%").arg(page.mono).arg(Math.round(page.textScale * 100))
            }
        } }

    // ══ TYPEFACE ═══════════════════════════════════════════════════════
    // Each family is ONE row with its picker in the row (audit fonts H2: the pickers sat under
    // the rows, outside them).
    SetCard {
        heading: qsTr("Typeface")
        tone: page.tone
        note: page.listFailed
              ? qsTr("The font list could not be read, so the pickers below can only show "
                     + "what is already chosen. Your fonts are untouched.")
              : page.probed && page.families.length === 0
              ? qsTr("No fonts were listed. That usually means the font tool is "
                     + "missing, not that the computer has no fonts.")
              : qsTr("Applies to apps straight away. Some apps pick it up "
                     + "the next time they start.")

        SetRow {
            icon: "type"
            title: qsTr("Interface")
            sub: qsTr("Menus, labels and buttons")

            SetChoice {
                key: "ui_font_family"
                defaultValue: "Inter"
                tone: page.tone
                segmentLimit: 0
                options: page.families
                emptyText: page.family
            }
        }

        SetRow {
            icon: "term"
            title: qsTr("Monospace")
            sub: qsTr("Terminals and code")

            SetChoice {
                key: "ui_font_mono"
                defaultValue: "JetBrainsMono Nerd Font"
                tone: page.tone
                segmentLimit: 0
                options: page.monoFamilies
                emptyText: page.mono
            }
        }

        SetRow {
            icon: "clock"
            title: qsTr("Display")
            sub: qsTr("Big titles and clock digits, in apps that ask for a display font")

            SetChoice {
                key: "ui_font_display"
                defaultValue: "Inter Display"
                tone: page.tone
                segmentLimit: 0
                options: page.displayFamilies
                emptyText: page.display
            }
        }
    }

    // ══ SIZE ═══════════════════════════════════════════════════════════
    // One row per value, its slider in the row (audit fonts H3: each value was a row with a
    // bar and a number AND a second free slider with the number again under it).
    SetCard {
        heading: qsTr("Size")
        tone: page.tone
        note: qsTr("Text size and scale do the same job from two directions: size is "
                   + "the basic point size, and scale enlarges text on the desktop and in apps. "
                   + "Change size first. Text size in Accessibility changes the same scale.")

        SetRow {
            icon: "type"
            title: qsTr("Text size")
            sub: qsTr("The basic size apps are asked to use")

            SetSlider {
                key: "ui_font_size"
                tone: page.tone
                from: 8; to: 20; snap: 1; defaultValue: 11
                suffix: " pt"
            }
        }

        SetRow {
            icon: "zoom"
            title: qsTr("Scale")
            sub: qsTr("Enlarges text and the space around it · the same as %1 dpi").arg(Math.round(96 * page.textScale))

            SetSlider {
                // TRK-3463: `font_scale`, at the schema's own legal range —
                // 0.8–2.0 here used to save values the migration then clamped.
                key: "font_scale"
                tone: page.tone
                from: 0.85; to: 1.40; snap: 0.05; defaultValue: 1.0
                format: function (v) { return Math.round(v * 100) + "%"; }
            }
        }

        // The sample is the row's own trailing item (audit fonts H4: it floated under the row),
        // drawn in the chosen family at the chosen size and scale.
        SetRow {
            icon: "eye"
            title: qsTr("Preview")
            sub: qsTr("%1 at %2 pt").arg(page.family).arg(page.size)

            Text {
                renderType: Theme.textCrisp
                width: Math.min(implicitWidth, 300)
                text: qsTr("The quick brown fox")
                color: Theme.swText
                elide: Text.ElideRight
                font.family: page.family
                font.pixelSize: page.basePx
            }
        }
    }

    // ══ RENDERING ══════════════════════════════════════════════════════
    // The presets' own three values, one row each (audit fonts H5 / M).
    SetCard {
        heading: qsTr("Rendering")
        tone: page.tone
        summary: page.presetName
        note: qsTr("For fine tuning. A preset above sets all three at once, for every app on this computer.")

        SetRow {
            icon: "grid"
            title: qsTr("Hinting")
            // (measured 12-21 on Inter, Inter Display and JetBrains Mono: Medium and Full are the same pixels with subpixels on)
            sub: page.hintstyle === "none" ? qsTr("Letters keep their exact shape")
                 : page.hintstyle === "hintslight" ? qsTr("Lines up the height of letters, leaves their width alone")
                 : page.hintstyle === "hintmedium" ? (page.rgba === "none" ? qsTr("Very close to Slight while subpixels are off")
                                                                           : qsTr("Looks the same as Full while subpixels are on"))
                 : page.rgba === "none" ? qsTr("Strokes sit on whole pixels") : qsTr("Works best with subpixels off")

            SetChoice {
                key: "font_hintstyle"
                defaultValue: page.hintstyle
                tone: page.tone
                options: [
                    { value: "none",       label: qsTr("None") },
                    { value: "hintslight", label: qsTr("Slight") },
                    { value: "hintmedium", label: qsTr("Medium") },
                    { value: "hintfull",   label: qsTr("Full") }
                ]
                onChosen: function (v) { SettingsStore.setValue("font_hinting", String(v) !== "none"); }
            }
        }

        SetRow {
            icon: "layers"
            title: qsTr("Subpixel antialiasing")
            sub: page.rgba === "bgr" ? qsTr("For screens with the colour stripes reversed")
                 : page.rgba === "none" ? qsTr("Off · no colour fringing")
                 : qsTr("Right for almost every screen")

            SetChoice {
                key: "font_rgba"
                defaultValue: "rgb"
                tone: page.tone
                options: [
                    { value: "rgb",  label: qsTr("RGB") },
                    { value: "bgr",  label: qsTr("BGR") },
                    { value: "none", label: qsTr("Off") }
                ]
            }
        }

        SetRow {
            visible: page.rgba !== "none"
            icon: "drop"
            title: qsTr("Colour filter")
            sub: page.lcdfilter === "lcdlight" ? qsTr("Crisper, with a little more colour at the edges")
                                               : qsTr("Evens out the colour at the edges of letters")

            SetChoice {
                key: "font_lcdfilter"
                defaultValue: "lcddefault"
                tone: page.tone
                options: [
                    { value: "lcddefault", label: qsTr("Normal") },
                    { value: "lcdlight",   label: qsTr("Light") }
                ]
            }
        }

        // "Apply" was a bare button under a "Re-apply" row (audit fonts H4); it is that row's control. The caption is
        // what fontconfig answers when it is asked, not what was sent to it.
        SetRow {
            icon: "refresh"
            title: qsTr("Apply again")
            sub: page.applyNote !== "" ? page.applyNote
                 : page.live && page.live.managed && page.live.matches ? qsTr("In use now · useful again after installing a new font")
                 : qsTr("Useful after installing a new font")

            SetButton {
                text: qsTr("Apply")
                tone: page.tone
                busy: page.saving
                onClicked: { fontList.running = true; page.apply(); }
            }
        }

        SetRow {
            icon: "win"
            title: qsTr("Bar, menus and this window")
            sub: page.shellNote !== "" ? page.shellNote
                 : qsTr("They take a new sharpness after a restart · apps stay open")

            SetButton {
                text: qsTr("Restart shell")
                confirmText: qsTr("Restart now")
                danger: true
                busy: shellRestart.running
                onClicked: { page.shellNote = ""; shellRestart.running = true; }
            }
        }
    }
    // The one safe way to restart it: the script refuses while the screen is locked.
    property string shellNote: ""
    Process {
        id: shellRestart
        running: false
        command: ["env", page.execPath, "nyxus-shell-restart"]
        onExited: function (code) { if (code !== 0) page.shellNote = qsTr("Not restarted: it is not safe at the moment. Try again in a minute."); }
    }

    // ══ TRK-4300 · INSTALL AND REMOVE FONTS ══════════════════════════════
    // "Install fonts" opens the shell's own file chooser (Files in pick mode,
    // the same `qs ipc call files pick` route nyxus-portal-filechooser uses),
    // copies the chosen .ttf/.otf/.ttc/.otc into ~/.local/share/fonts, runs
    // `fc-cache -f`, and then checks `fc-list` really lists each file before
    // saying so. Remove moves the file to the Trash with `gio trash` — never
    // rm — so a mistake is one Restore away. Only fonts in the user's own
    // font folders are listed; system fonts belong to their packages.
    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("settings-io.py")).replace(/^file:\/\//, ""))
    property var userFonts: []
    property bool userFontsRead: false
    property bool canTrash: true
    property bool canCache: true
    property string fontNote: ""
    property string trashing: ""
    property bool userFontsFailed: false

    Process {
        id: userFontProc
        running: false
        command: ["python3", page.io, "fonts-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.userFontsRead = true;
                // no list in the answer is a failed read ("Yours 0"), and says nothing about gio or fontconfig either
                page.userFontsFailed = !v || !v.ok || !Array.isArray(v.fonts);
                page.userFonts = page.userFontsFailed ? [] : v.fonts;
                if (page.userFontsFailed) return;
                page.canTrash = !!v.gio;
                page.canCache = !!(v.fcCache && v.fcScan);
            }
        }
        onExited: function (code) { if (code !== 0) { page.userFonts = []; page.userFontsRead = true; page.userFontsFailed = true; } }
    }

    Process {
        id: installProc
        running: false
        command: ["python3", page.io, "fonts-pick-install"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (!v) {
                    page.fontNote = qsTr("The install gave no readable answer.");
                } else if (v.cancelled) {
                    page.fontNote = "";
                } else {
                    let ins = v.installed || [], sk = v.skipped || [];
                    let parts = [];
                    if (ins.length)
                        parts.push(qsTr("Installed %1").arg(ins.map(function (f) { return f.family; }).join(", ")));
                    if (sk.length)
                        parts.push(qsTr("skipped %1").arg(sk.map(function (f) { return f.file + " (" + f.why + ")"; }).join(", ")));
                    if (!ins.length && !sk.length && v.error)
                        parts.push(String(v.error));
                    else if (v.error)
                        parts.push(String(v.error));
                    page.fontNote = parts.join(" · ");
                }
            }
        }
        onRunningChanged: {
            if (!installProc.running) {
                userFontProc.running = true;
                fontList.running = true;
            }
        }
        onExited: function (code) {
            if (code !== 0 && page.fontNote === "")
                page.fontNote = qsTr("Could not install that font");
        }
    }

    Process {
        id: trashProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.fontNote = v && v.ok ? qsTr("%1 moved to the Trash.").arg(String(v.file))
                              : qsTr("Not removed: %1").arg(v ? String(v.error || "") : "");
            }
        }
        onRunningChanged: {
            if (!trashProc.running) {
                page.trashing = "";
                userFontProc.running = true;
                fontList.running = true;
            }
        }
        onExited: function (code) {
            if (code !== 0 && page.fontNote === "")
                page.fontNote = qsTr("Could not move that font to the Trash");
        }
    }

    SetCard {
        heading: qsTr("Your fonts")
        tone: page.tone
        note: qsTr("Fonts you add yourself are available to every app straight away. Fonts that came with the system are not listed here.")

        // the result of an install or a removal is this row's caption (it was a title-only notice
        // row of its own: audit P12)
        SetRow {
            icon: "dl"
            title: qsTr("Install fonts")
            sub: page.fontNote !== "" ? page.fontNote
                                      : qsTr("Pick .ttf or .otf files · the originals are left where they are")
            available: page.canCache
            unavailableReason: qsTr("Needs the fontconfig package to pick up new fonts, which is missing")

            SetButton {
                text: qsTr("Choose files…")
                primary: true
                tone: page.tone
                busy: installProc.running
                busyText: qsTr("Waiting for your choice…")
                enabled: !installProc.running
                onClicked: { page.fontNote = ""; installProc.running = true; }
            }
        }

        // The list could not be read: said here, in the list's own place (it was amber text above
        // the first section, and this section went on to say "You have not added any fonts yet",
        // which the page could not know).
        SetRow {
            visible: page.userFontsFailed
            icon: "warn"
            title: qsTr("Your fonts could not be listed")
            sub: qsTr("The font list helper did not answer")
        }

        SetRow {
            visible: page.userFontsRead && !page.userFontsFailed && page.userFonts.length === 0
            icon: "type"
            title: qsTr("No fonts added yet")
            sub: qsTr("Fonts you install appear here")
        }

        Repeater {
            model: page.userFonts
            delegate: SetRow {
                id: uf
                required property var modelData
                icon: "type"
                title: uf.modelData.family + (uf.modelData.style !== "" ? " " + uf.modelData.style : "")
                sub: uf.modelData.file
                available: page.canTrash
                unavailableReason: qsTr("Needs the gio tool to move fonts to the Trash, which is missing")

                SetButton {
                    text: qsTr("Remove")
                    tone: page.tone
                    danger: true
                    confirmText: qsTr("Move to Trash")
                    busy: page.trashing === uf.modelData.path
                    enabled: !trashProc.running
                    onClicked: {
                        page.trashing = uf.modelData.path;
                        trashProc.command = ["python3", page.io, "fonts-trash", uf.modelData.path];
                        trashProc.running = true;
                    }
                }
            }
        }

        // the curated ones that are a click away in the App Store
        SetRow {
            visible: page.moreFonts.length > 0
            icon: "star"
            title: qsTr("More crisp fonts")
            sub: {
                var names = page.moreFonts.map(function (c) { return String(c.name); });
                return names.length <= 4 ? names.join(", ") : qsTr("%1 and %2 more").arg(names.slice(0, 4).join(", ")).arg(names.length - 4);
            }

            SetButton { text: qsTr("App Store"); tone: page.tone; onClicked: Bus.openStore() }
        }
    }

    // Back to how it came. Nothing is deleted: `nyxus-fonts reset` puts its two files aside as .bak, and tells GTK and
    // Qt apps the defaults again.
    SetResetRow {
        what: qsTr("to Nyxus defaults")
        keys: page.fontKeys
        onCleared: page.send("reset")
    }
}
