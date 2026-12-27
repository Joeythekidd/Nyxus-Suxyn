pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Personalization ▸ Appearance.
// Writes settings.json keys Prefs.qml already reads. Does not edit Swirl.qml
// or shaders (BQ). launcher_style is Start; living-paint toggles are the
// keys the bar already honours.
//
// Four-chip colour-layer picker stays retired — no swirl_layer, no
// rose/magma/violet chips.
//
// TRK-4300 (2026-11-20): the thirty SetIceFace stones became standard
// SetCard/SetRow rows (SetChoice / SetSwitch), the same shape as every other
// page. Every key, handler and side effect is the stone's, moved verbatim
// into onChosen/onToggled; every `selected:` became the control's value.
// Driven SetChoice re-binds its value after a pick (SetChoice.select()
// assigns, which would otherwise freeze it — the SetPagePower idiom).
// No option value is the bare string "magma": 13q19 forbids value magma.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

SetPage {
    id: page
    property var entry: null
    title: qsTr("Appearance")
    blurb: qsTr("Bar swirls, hover, the music visualizer, lyrics, and the player card.")
    ownStage: true

    readonly property bool paintOn: SettingsStore.boolValue("swirl_enabled", true)
    readonly property string motion: SettingsStore.stringValue("swirl_motion", "ambient")
    readonly property bool musicOn: SettingsStore.boolValue("swirl_music", true)
    // TRK-3711 · default MUST match Prefs.qml's adapter (true), the standing
    // rule on this page: the page and the shell are two readers of one file,
    // and a disagreeing default reads OFF here while the bar turns over.
    readonly property bool spectrumOn: SettingsStore.boolValue("bar_spectrum", true)
    readonly property bool mediaPop: SettingsStore.boolValue("media_bar_pop", true)
    // TRK-3812 · SYNCED LYRICS. Default MUST match Prefs.qml's adapter
    // (false), the standing rule at the top of this file — and here it is
    // more than a display bug: a page that read ON while the shell read OFF
    // would be telling the owner he had consented to something he had not.
    readonly property bool lyricsOn: SettingsStore.boolValue("lyrics_online", false)
    // Three states, never two — HardwareCaps.qml's rule, and NEVER A DEAD
    // TOGGLE. -1 unknown (the probe has not answered yet), 0 the helper is
    // not installed on this image, 1 it is here and can be used.
    //   ⚠ "available" deliberately does NOT mean "lrclib.net answered". The
    //   only way to learn that is to ask it, and asking before consent is
    //   the exact thing this switch exists to prevent. So the probe reads
    //   the disk and nothing else, and the caption never promises a hit —
    //   LRCLIB's catalogue is far smaller than YouTube Music's and "no
    //   lyrics" is the ordinary outcome, not a fault.
    property int lyricsHelper: -1
    readonly property string swirlMode: SettingsStore.stringValue("swirl_mode", "paint")
    readonly property string swirlPreview: SettingsStore.stringValue("swirl_preview", "glacier")
    // THE ACTIVE LOOK, from the one place the whole shell reads it (Prefs.lookSet, which Theme.lookMagma
    // is). It was read from the settings file here, a second reader of the same fact: the page could then
    // show ICE selected on a window drawn in MAGMA (audit 2026-11-28, appearance H1), e.g. when the
    // greeter's NYXUS_LOOK or a stand-in store answered differently from the file.
    readonly property string lookSet: Prefs.lookSet === "magma" ? "magma" : "ice"
    readonly property bool helpOn: SettingsStore.boolValue("settings_help", false)
    // TRK-3492 · PAINT STRENGTH. `swirl_intensity` is read by nine surfaces
    // (Bar, BarSeam, Spill, Frame, SidePanel x2, Launcher, PowerMenu,
    // SwirlChip) and the GTK Settings twin has shipped a slider for it since
    // nyxus_settings.py:4412 — but this page, the one the shell actually
    // opens, had no writer for it at all. Two shipped Settings apps
    // disagreeing about which knobs exist is the drift this pass closes.
    // Default MUST match Prefs.qml's adapter (1.4), same rule as controlPaint.
    readonly property real paintStrength: SettingsStore.numberValue("swirl_intensity", 1.4)
    // Swirl speed of the living-fog bar. Default MUST match Prefs.qml's adapter (0.4).
    readonly property real fogSpeed: SettingsStore.numberValue("bar_fog_speed", 0.4)
    // Q-002b · pause when away. Default MUST match Prefs.qml's adapter (true).
    readonly property bool awayPause: SettingsStore.boolValue("bar_fog_away_pause", true)
    // TRK-3361/3312 · the control paint. Defaults here MUST match Prefs.qml's
    // adapter defaults, or the page reads OFF on a fresh HOME while the shell
    // paints — the page and the shell are two readers of one file.
    readonly property bool controlPaint: SettingsStore.boolValue("swirl_controls", false)
    readonly property real controlSpeed: SettingsStore.numberValue("swirl_control_speed", 0.55)
    // ROSE (decision #97). Default MUST match Prefs.qml's adapter (true).
    readonly property bool roseOn: SettingsStore.boolValue("material_rose", true)
    // T-0122 (settings truth): what a control can still change under the look that is on. A row whose answer is "nothing"
    // is not shown (grammar 9c); its key, its writer and its place in Reset stay. tests/test_settings_truth_audit.py
    // holds each of these to the shell file it describes.
    //   lookColoursOff   Black from the glass draws the paint with its hue taken out (Theme.sbMonoPlum / sbMono), and the
    //                    Rose material brings its own ramp: Theme.paintRamp never reaches the picked swirl colour
    //   controlsPainted  "Paint in controls" is drawn by SwirlChip, which only a Pane with `livingPaint: true` loads, and
    //                    nothing in the shell asks for one any more. Turn this on with the first surface that does.
    readonly property bool lookColoursOff: Theme.mxBleed || Theme.rose
    readonly property bool controlsPainted: false
    readonly property string sky: SettingsStore.stringValue("sky_mode", "headliner")

    // Default MUST match Prefs.qml's adapter (0), same rule as the others.
    readonly property int panelChamfer: SettingsStore.numberValue("panel_chamfer", 0)
    // F-D3-09 (T-0049): the writer was found with Qt.resolvedUrl("../ghostty/nyxus-ghostty-theme"). Quickshell
    // answers qrc:/qs-blackhole for any URL that climbs out of the shell folder, so that string was the command,
    // the process could not start, and a process that never starts has no exit: the terminal kept the old
    // look's colours and the message below could never show. Plain paths now: beside the shell folder (a
    // checkout, ~/.config), then the user's own config folder.
    readonly property string ghosttyDir: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/ghostty"
    readonly property var ghosttyThemeWriters: [Quickshell.shellDir + "/../ghostty/nyxus-ghostty-theme",
                                                ghosttyDir + "/nyxus-ghostty-theme"]
    // `sh` always starts, so every outcome has an exit code: the first writer found runs and its code counts;
    // no writer while this user has a Ghostty config to keep in step is 127 (the message shows); no Ghostty
    // config at all is 0 (an install without the Nyxus terminal has nothing to update).
    readonly property string ghosttyThemeRun: 'look="$1"; cfg="$2"; shift 2; '
        + 'for w in "$@"; do [ -x "$w" ] && exec "$w" "$look"; done; '
        + '[ -e "$cfg" ] || exit 0; echo "nyxus-ghostty-theme: no writer in: $*" >&2; exit 127'

    // TRK-4219: Ghostty is not QML and cannot bind to Prefs.lookSet. The
    // static config includes a generated override, so every Settings writer
    // that changes look_set also asks the terminal generator to refresh it.
    function writeGhosttyLook(look) {
        ghosttyTheme.command = ["sh", "-c", ghosttyThemeRun, "sh", look, ghosttyDir + "/config"].concat(ghosttyThemeWriters);
        ghosttyTheme.running = false;
        ghosttyTheme.running = true;
    }
    Process { id: ghosttyTheme; onExited: function (code) { page.track(code, qsTr("Could not update the terminal colours to match the look.")); } }

    function resolveMagmaWall() {
        magmaWallProbe.running = false;
        magmaWallProbe.running = true;
    }
    Process {
        id: magmaWallProbe
        command: ["sh", "-c", 'for d in "$HOME/.local/share/nyxus/walls" "$HOME/.config/hypr/walls" /usr/share/backgrounds/nyxus; do '
            + 'if [ -f "$d/suxyn-magma-world-bg.png" ] && [ -f "$d/suxyn-magma-world-fg.png" ]; then echo "$d/suxyn-magma-world"; exit 0; fi; done']
        stdout: StdioCollector {
            onStreamFinished: {
                var base = String(this.text).trim();
                if (base.length > 1 && SettingsStore.value("look_set", "") === "magma")
                    SettingsStore.setValues({ layered_wall_base: base });
            }
        }
    }

    // TRK-3435 shipped-first PATH via `env`, never a shell. Ruling:
    // SetPageBackup.qml. Same form as SetPageScreenlock.qml:18.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    // "Reset Appearance" puts the NYXUS system sounds back too (see the reset row at the foot of this file).
    // `nyxus-sound set-theme` writes gsettings per-user — no pkexec, so this cannot prompt and cannot fail closed
    // on a locked seat.
    Process {
        id: soundTheme
        running: false
        onExited: function (code) { page.track(code, qsTr("Could not switch the sound theme.")); }
    }

    // TRK-3812 · the lyrics helper probe. One shot, when the page opens, and
    // never again — `--probe` makes NO network request by design (see
    // `lyricsHelper` above). An exit code that is not 0, or a body that does
    // not parse, both mean "not installed", because an answer we cannot read
    // is not an answer.
    Process {
        id: lyricsProbe
        running: false
        command: ["env", page.execPath, "nyxus-lyrics", "--probe"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(String(this.text));
                    page.lyricsHelper = (d && d.v === 1) ? 1 : 0;
                } catch (e) {
                    page.lyricsHelper = 0;
                }
            }
        }
        onExited: function (code) {
            if (code !== 0)
                page.lyricsHelper = 0;
        }
    }

    // The terminal's look file is generated when this page opens, so a terminal that has never seen a look
    // switch still gets the current look's colours (audit m-11). The generator skips the write when the file
    // already says the same thing.
    Component.onCompleted: { lyricsProbe.running = true; page.writeGhosttyLook(page.lookSet === "magma" ? "magma" : "ice"); }

    // ══ THE PREVIEW STAGE (T-0109): what the page opens on ═══════════════════════════════════
    // A small desktop, drawn from the LIVE tokens and this page's own choices, so it changes the moment a setting does:
    // the sky behind (Starlight, Layers or a picture), a panel with the corners the shell's panels have (rounded or cut),
    // a switch and a reading in the light the look uses now (the accent, hot and error colours of Status colours), and
    // the bar with the mark and its paint (swirls, shadow filaments or still). Beside it the look's
    // name and its choices as chips. A chip is a real key: it writes the SAME key through the SAME writer as its row
    // further down (accent_tone, panel_chamfer, swirl_enabled), so the row, the chip and
    // the preview can never disagree. Sky opens Wallpaper, where the sky is chosen. Nothing here animates by itself.
    readonly property var accentNames: ({ white: qsTr("WHITE"), wine: qsTr("WINE") })
    readonly property string stageAccent: Prefs.lightMeaning ? Prefs.accentTone : "white"
    readonly property bool stageShadow: page.swirlMode.indexOf("shadow") === 0
    readonly property string stageSky: page.sky === "headliner" ? qsTr("Starlight") : page.sky === "layered" ? qsTr("Layers") : qsTr("Picture")
    function stageNextAccent() {
        var order = ["white", "wine"];
        SettingsStore.setValue("accent_tone", order[(order.indexOf(Prefs.accentTone) + 1) % order.length]);
    }
    // a choice as a chip: what it is in small capitals, what it is set to beside it, and a point of light where the
    // choice IS a light. It lights under the pointer and the keyboard focus and gives under the press.
    component LookChip: Item {
        id: lc
        property string label: ""
        property string value: ""
        property bool dot: false
        property color light: Theme.swHint
        signal tapped()
        readonly property bool lit: lcHov.hovered || lc.activeFocus
        implicitWidth: lcRow.implicitWidth + 2 * Theme.s5
        implicitHeight: lcRow.implicitHeight + 2 * Theme.s3
        activeFocusOnTab: true
        scale: lcTap.pressed ? 0.985 : 1
        Accessible.role: Accessible.Button
        Accessible.name: lc.label + " " + lc.value
        Accessible.focusable: true
        Accessible.onPressAction: lc.tapped()
        Keys.onPressed: function (ev) {
            if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { lc.tapped(); ev.accepted = true; }
        }
        Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Theme.soften(Theme.swText, lcTap.pressed ? 0.14 : lc.lit ? 0.09 : 0.04)
            border.width: 1
            border.color: Theme.soften(Theme.swaPlumLit, lc.lit ? 0.66 : 0.28)
            Behavior on color { ColorAnimation { duration: Theme.durHover } }
        }
        Row {
            id: lcRow
            anchors.centerIn: parent
            spacing: Theme.s3
            Rectangle {
                visible: lc.dot
                anchors.verticalCenter: parent.verticalCenter
                width: 6; height: 6; radius: 3
                color: lc.light
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: lc.label
                color: Theme.swHint
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Theme.wStrong
                font.letterSpacing: Theme.trackMicro
                font.capitalization: Font.AllUppercase
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: lc.value
                color: Theme.swText
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                font.weight: Theme.wStrong
            }
        }
        HoverHandler { id: lcHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: lcTap; onTapped: lc.tapped() }
        FocusRing { anchors.fill: parent; active: lc.activeFocus; radius: lc.height / 2 }
    }
    Item {
        id: previewStage
        Layout.fillWidth: true
        implicitHeight: Math.max(lookPreview.height, stageWords.implicitHeight) + 2 * Theme.s6
        Accessible.role: Accessible.Grouping
        Accessible.name: qsTr("Look")

        // the plum hairline over the stage: it fades out before the corners
        Rectangle {
            id: previewHair
            x: Theme.s5
            width: parent.width - 2 * Theme.s5
            height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                GradientStop { position: 0.5; color: Theme.soften(Theme.swaPlumLit, 0.78) }
                GradientStop { position: 1.0; color: Theme.soften(Theme.swaPlumLit, 0) }
            }
        }

        // ── the small desktop ──
        Item {
            id: lookPreview
            x: Theme.s5
            y: Theme.s6
            width: Math.min(248, Math.round(previewStage.width * 0.4))
            height: Math.round(width * 0.56)
            Accessible.role: Accessible.Graphic
            Accessible.name: qsTr("Look") + " " + page.stageSky

            // the sky: a wash of the look's velvet plum inside a hairline (a picture of a screen, not a surface)
            Rectangle {
                id: previewSky
                anchors.fill: parent
                radius: Theme.r1
                color: Theme.soften(Theme.mxBleed ? Theme.wineLine : Theme.sbPlum, page.sky === "headliner" ? 0.30 : 0.18)   // T-0191: the wine (red ahead of blue); it was the violet plum 76,12,92
                border.width: 1
                border.color: Theme.soften(Theme.swaPlumLit, 0.36)
                Behavior on color { ColorAnimation { duration: Theme.durSettle } }
            }
            // Starlight: fine stars, each in its own fixed place
            Repeater {
                model: page.sky === "headliner" ? 18 : 0
                delegate: Rectangle {
                    id: star
                    required property int index
                    x: Math.round(Theme.s3 + ((star.index * 53) % 97) / 97 * (lookPreview.width - 2 * Theme.s3))
                    y: Math.round(Theme.s3 + ((star.index * 31) % 41) / 41 * (lookPreview.height * 0.62))
                    width: star.index % 5 === 0 ? 2 : 1
                    height: width
                    radius: width / 2
                    color: Theme.soften(Theme.swText, 0.30 + (star.index % 4) * 0.14)
                }
            }
            // Layers: the picture cut in bands; Picture: one plain frame mark
            Repeater {
                model: page.sky === "layered" ? 3 : 0
                delegate: Rectangle {
                    id: band
                    required property int index
                    x: 1
                    y: Math.round(lookPreview.height * (0.18 + band.index * 0.2))
                    width: lookPreview.width - 2
                    height: Math.round(lookPreview.height * 0.2)
                    color: Theme.soften(Theme.swaPlumLit, 0.05 + band.index * 0.05)
                }
            }
            Item {
                id: previewPicture
                visible: page.sky !== "headliner" && page.sky !== "layered"
                anchors.right: parent.right; anchors.rightMargin: Theme.s4
                y: Theme.s4
                width: Theme.s7; height: Theme.s6
                Rectangle { anchors.fill: parent; radius: 2; color: Theme.soften(Theme.swText, 0); border.width: 1; border.color: Theme.soften(Theme.swText, 0.55) }
                Rectangle { x: Theme.s2; y: Theme.s2; width: 4; height: 4; radius: 2; color: Theme.soften(Theme.swText, 0.7) }
                Rectangle { x: Theme.s2; y: parent.height - Theme.s2 - 1; width: parent.width - 2 * Theme.s2; height: 1; color: Theme.soften(Theme.swText, 0.55) }
            }

            // the panel: rounded, or cut the way the shell's panels are cut
            Item {
                id: previewPanel
                x: Theme.s5
                y: Theme.s5
                width: Math.round(lookPreview.width * 0.56)
                height: Math.round(lookPreview.height * 0.5)
                Rectangle {
                    visible: page.panelChamfer <= 0
                    anchors.fill: parent
                    radius: Theme.r1
                    color: Theme.soften(Theme.swText, 0.06)
                    border.width: 1
                    border.color: Theme.soften(Theme.swText, 0.34)
                }
                // cut: the top-left and bottom-right corners at 45 degrees, as the panels are (a line drawing: the kit's
                // etched plate is a surface of its own under the rose material, and this is only a picture of one)
                Shape {
                    id: previewCut
                    readonly property real c: Theme.instChamfer
                    visible: page.panelChamfer > 0
                    anchors.fill: parent
                    ShapePath {
                        strokeWidth: 1
                        strokeColor: Theme.soften(Theme.swText, 0.34)
                        fillColor: Theme.soften(Theme.swText, 0.06)
                        startX: previewCut.c + 0.5; startY: 0.5
                        PathLine { x: previewCut.width - 0.5; y: 0.5 }
                        PathLine { x: previewCut.width - 0.5; y: previewCut.height - previewCut.c - 0.5 }
                        PathLine { x: previewCut.width - previewCut.c - 0.5; y: previewCut.height - 0.5 }
                        PathLine { x: 0.5; y: previewCut.height - 0.5 }
                        PathLine { x: 0.5; y: previewCut.c + 0.5 }
                        PathLine { x: previewCut.c + 0.5; y: 0.5 }
                    }
                }
                Column {
                    x: Theme.s4
                    y: Theme.s4
                    width: parent.width - 2 * Theme.s4
                    spacing: Theme.s3
                    // a setting that is on: the switch wears the accent
                    Item {
                        width: parent.width; height: Theme.s4
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Math.round(parent.width * 0.42); height: 2; radius: 1; color: Theme.soften(Theme.swText, 0.62) }
                        Rectangle {
                            id: previewSwitch
                            anchors.right: parent.right
                            width: Theme.s6; height: Theme.s4; radius: height / 2
                            color: Theme.soften(Theme.swOk, 0.22)
                            border.width: 1
                            border.color: Theme.swOk
                            Rectangle { anchors.right: parent.right; anchors.rightMargin: 1; anchors.verticalCenter: parent.verticalCenter; width: Theme.s3; height: Theme.s3; radius: width / 2; color: Theme.swOk }
                        }
                    }
                    // a reading: white is the light
                    Item {
                        width: parent.width; height: Theme.s2
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 2; radius: 1; color: Theme.soften(Theme.swText, 0.16) }
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Math.round(parent.width * 0.64); height: 2; radius: 1; color: Theme.swText }
                    }
                    // what the three status lights look like now: on, hot, wrong
                    Row {
                        id: previewLights
                        spacing: Theme.s3
                        Rectangle { width: 5; height: 5; radius: 3; color: Theme.swOk }
                        Rectangle { width: 5; height: 5; radius: 3; color: Theme.swWarn }
                        Rectangle { width: 5; height: 5; radius: 3; color: Theme.swDanger }
                    }
                }
            }

            // the bar: its mark, and the paint (swirls, shadow filaments, a spectrum with music, or still)
            Item {
                id: previewBar
                x: Theme.s4
                width: parent.width - 2 * Theme.s4
                height: Theme.s6
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.s3
                Rectangle { width: parent.width; height: 1; color: Theme.soften(Theme.swText, 0.22) }
                // the mark: the medallion
                Rectangle {
                    id: previewMark
                    x: Theme.s1
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.s4; height: Theme.s4
                    radius: width / 2
                    color: Theme.soften(Theme.swText, 0)
                    border.width: 1
                    border.color: Theme.swText
                }
                Repeater {
                    model: page.paintOn ? 22 : 0
                    delegate: Rectangle {
                        id: filament
                        required property int index
                        readonly property real wave: 0.5 + 0.5 * Math.sin(filament.index * 1.7) * Math.cos(filament.index * 0.6)
                        x: Math.round(Theme.s6 + filament.index * (previewBar.width - Theme.s6 - 2) / 22)
                        width: 2
                        height: Math.max(2, Math.round((previewBar.height - Theme.s2) * filament.wave
                                                       * (page.musicOn && page.spectrumOn ? 1 : 0.6)))
                        anchors.bottom: parent.bottom
                        radius: 1
                        color: page.stageShadow ? Theme.soften(Theme.swHint, 0.55)
                                                : Theme.soften(Theme.swLight, Math.max(0.3, Math.min(1, 0.62 * page.paintStrength)))
                    }
                }
                Rectangle {
                    visible: !page.paintOn
                    x: Theme.s6
                    width: parent.width - Theme.s6
                    height: 1
                    anchors.bottom: parent.bottom
                    color: Theme.soften(Theme.swText, 0.4)
                }
            }
        }

        // ── the look's name and its choices ──
        ColumnLayout {
            id: stageWords
            anchors.left: lookPreview.right
            anchors.leftMargin: Theme.s7
            anchors.right: parent.right
            anchors.rightMargin: Theme.s5
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.s4
            Text {
                Layout.fillWidth: true
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: qsTr("Look")
                color: Theme.swHint
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Theme.wStrong
                font.letterSpacing: Theme.trackMicro
                font.capitalization: Font.AllUppercase
            }
            Text {
                id: stageLookName
                Layout.fillWidth: true
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: Theme.mxBleed ? qsTr("Black from the glass")
                    : page.lookSet === "magma" ? qsTr("An older look is on · one tap returns to the standard look")
                    : qsTr("Glacier · the one look")
                color: Theme.swText
                font.family: Theme.fUiTitle
                font.pixelSize: Theme.tTitle
                font.weight: Font.Light
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
            Flow {
                id: stageChips
                Layout.fillWidth: true
                spacing: Theme.s3
                LookChip {
                    id: chipAccent
                    visible: Theme.mxBleed && Prefs.lightMeaning
                    label: qsTr("Accent")
                    value: page.accentNames[page.stageAccent]
                    dot: true
                    light: Theme.lmLive
                    onTapped: page.stageNextAccent()
                }
                LookChip {
                    id: chipCorners
                    label: qsTr("Panel corners")
                    value: page.panelChamfer > 0 ? qsTr("CUT") : qsTr("ROUNDED")
                    onTapped: SettingsStore.setValue("panel_chamfer", page.panelChamfer > 0 ? 0 : 18)
                }
                LookChip {
                    id: chipBar
                    label: qsTr("Bar")
                    value: page.paintOn ? qsTr("Swirls") : qsTr("Still")
                    onTapped: SettingsStore.setValue("swirl_enabled", !page.paintOn)
                }
                LookChip {
                    id: chipSky
                    label: qsTr("Sky")
                    value: page.stageSky
                    onTapped: Bus.openSettings("wallpaper")
                }
            }
        }
    }

    // ══ LOOK ═══════════════════════════════════════════════════════════
    // Theme and panel corners — the whole-shell pickers. Each was a pair of
    // stones; each is now one segmented choice.
    // ══ settings-hub-1211 · THE HERO (black from the glass): the desktop as it looks now ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            art: "look"
            title: qsTr("Black from the glass")
            status: qsTr("In use")
            sub: Theme.lmHue ? qsTr("Black pools bleed out of the glass and white is the light. One accent marks what is on, a warm colour means hot, red means something is wrong.")
                            : Theme.lm ? qsTr("Black pools bleed out of the glass and white is the light. A warm colour means hot, red means something is wrong.")
                            : qsTr("Black pools bleed out of the glass, and white is the only light.")
            reads: [
                { label: qsTr("Blacks"), value: Theme.mbGlass ? qsTr("Onyx + Jet") : qsTr("Flat"), note: Theme.mbGlass ? qsTr("built as real black glass") : qsTr("solid pools, no depth") },
                { label: qsTr("Worn spots"), value: Prefs.reducedTransparency ? qsTr("None") : [qsTr("None"), qsTr("A little"), qsTr("Some"), qsTr("A lot")][Math.max(0, Math.min(3, Prefs.themeWear))], pips: 3, pipsOn: Prefs.reducedTransparency ? 0 : Math.max(0, Math.min(3, Prefs.themeWear)), note: Prefs.reducedTransparency ? qsTr("off: Reduce transparency") : qsTr("where the glass shows") },
                { label: qsTr("Sky"), value: page.sky === "headliner" ? qsTr("Starlight") : page.sky === "layered" ? qsTr("Layers") : qsTr("Picture"), note: qsTr("behind your windows"), go: function () { Bus.openSettings("wallpaper"); } },
                { label: qsTr("Bar"), value: page.paintOn ? qsTr("Swirls") : qsTr("Still"), note: page.paintOn ? (page.motion === "interactive" ? qsTr("move when you point") : qsTr("always moving")) : qsTr("no living paint") } ]
            SetButton { text: qsTr("Wallpaper"); icon: "img"; onClicked: Bus.openSettings("wallpaper") }
            SetButton { text: qsTr("Fonts & text size"); icon: "type"; onClicked: Bus.openSettings("fonts") }
            SetButton { text: qsTr("Desktop widgets"); icon: "clock"; onClicked: Bus.openSettings("widgets") }
        }
    }
    // the look's own two dials (until now they were settings-file keys only)
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetCard {
            heading: qsTr("Black from the glass")
            SetRow { icon: "layers"; title: qsTr("Black glass"); sub: Prefs.themeBlackGlass ? qsTr("On · every black has depth, like thick dark glass") : qsTr("Off · flat black, lighter on the graphics chip")
                SetSwitch { tone: page.tone; checked: Prefs.themeBlackGlass; onToggled: function (v) { SettingsStore.setValue("theme_black_glass", v); } } }
            SetRow { icon: "drop"; title: qsTr("Worn spots"); sub: Prefs.reducedTransparency ? qsTr("Held at none while Reduce transparency is on") : qsTr("How much wine glass shows through the black; never behind a reading")
                SetChoice { tone: page.tone; value: String(Prefs.themeWear); options: [{ value: "0", label: qsTr("None") }, { value: "1", label: qsTr("Little") }, { value: "2", label: qsTr("Some") }, { value: "3", label: qsTr("A lot") }]
                    onChosen: function (v) { SettingsStore.setValue("theme_wear", parseInt(v, 10)); } } }
            SetRow { icon: "star"; title: qsTr("White app icons"); sub: Prefs.iconsWhite ? qsTr("On · other programs' icons are drawn in white") : qsTr("Off · other programs keep their own icon colours")
                SetSwitch { tone: page.tone; checked: Prefs.iconsWhite; onToggled: function (v) { SettingsStore.setValue("icons_white", v); } } }
        }
    }

    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true
        sourceComponent: SetInstLook { } }

    SetCard {
        heading: qsTr("Look")
        tone: page.tone
        brief: qsTr("The look and the corners of the shell's panels.")
        note: (Theme.mxBleed ? qsTr("One look for the whole system: black from the glass, with white as the light and a little dark wine.")
                             : qsTr("One look for the whole system: glacier living paint, plum glass and Starlight, with a warm light for what is active or selected."))
              + " " + qsTr("Panel corners can be cut instead of round. It applies to the desktop\u2019s own panels, the surfaces things sit on. Switches, sliders and rows stay round on purpose: a cut corner means a surface, a round one means a control. Rounded is the standard look and nothing changes until you pick Cut.")

        // ONE LOOK (decision #19, AUD-028). Glacier is the only look offered. The magma
        // look stays in the code, parked: nothing here lets you pick it. The row is a plain readout
        // (no choice, nothing to write). Only a machine that is ALREADY wearing magma (an old
        // settings file) gets one button, to come home; it is the same write the ICE stone made.
        // T-0122: under Black from the glass the readout still said GLACIER, a look that is not the one on screen. The
        // card above names the look, so the row is only here for an older look that needs its way home.
        SetRow {
            icon: "flake"
            title: qsTr("Theme")
            visible: page.lookSet === "magma" || !Theme.mxBleed
            sub: page.lookSet === "magma" ? qsTr("An older look is on · one tap returns to the standard look")
                                           : qsTr("Glacier · the one look")
            SetButton {
                visible: page.lookSet === "magma"
                text: qsTr("Return to the standard look")
                tone: page.tone
                primary: true
                onClicked: {
                    SettingsStore.setValues({
                        look_set: "ice",
                        swirl_preview: "glacier",
                        swirl_mode: "paint",
                        sky_mode: "headliner",
                        layered_wall_base: ""
                    });
                    page.writeGhosttyLook("ice");
                }
            }
            Text {
                visible: page.lookSet !== "magma"
                renderType: Theme.textCrisp
                text: qsTr("GLACIER")
                color: Theme.mxBleed ? Theme.mbT2 : Theme.accInk
                font.family: Theme.fUi
                font.pixelSize: Theme.instTCap
                font.weight: Font.DemiBold
                font.letterSpacing: 1.4
            }
        }

        SetRow {
            icon: "drop"
            title: qsTr("Rose material")
            visible: !Theme.mxBleed       // one look (12-12): a switch back to an older look is not offered while the one look is on; the setting stays
            sub: page.roseOn ? qsTr("Controls are lit from below, in the colours of the rose")
                             : qsTr("Off \u00b7 the earlier glass look")
            SetSwitch {
                tone: page.tone
                checked: page.roseOn
                onToggled: function (v) { SettingsStore.setValue("material_rose", !page.roseOn); }
            }
        }

        // 2e (12-11): the theme master gets its own switch. It was only the settings key theme_master (the one-step
        // rollback), so turning the look on or off meant editing a file; a look you can wear needs a place in Settings.
        // The bar, lock and login screen never change with it.
        SetRow {
            icon: "layers"
            title: qsTr("Theme master")
            visible: !Theme.mxBleed       // one look (12-12): as above
            sub: Prefs.themeMaster ? qsTr("On \u00b7 three blacks, soft white type and one light")
                                   : qsTr("Off \u00b7 the look before the master")
            SetSwitch {
                tone: page.tone
                checked: Prefs.themeMaster
                onToggled: function (v) { SettingsStore.setValue("theme_master", !Prefs.themeMaster); }
            }
        }

        // theme-master-1211: the ONE light every reading is drawn in (ring arcs, bars, graph tips, lamps, the seconds).
        // One token swap (Theme.mxL / mxL2 / mxLcore); nothing else changes.
        SetRow {
            icon: "sun"
            title: qsTr("Light")
            sub: Prefs.themeMaster ? qsTr("The colour every reading glows in") : qsTr("Used by the theme master \u00b7 turn it on above")
            visible: available && !Theme.mxBleed      // black from the glass has one light, white: this choice would do nothing
            available: Prefs.themeMaster
            unavailableReason: qsTr("Turn on the theme master to choose its light")
            SetChoice {
                key: "light_tone"
                defaultValue: "gold"
                options: [{ value: "gold", label: qsTr("GOLD") },
                          { value: "cream", label: qsTr("CREAM") }]
                tone: page.tone
            }
        }

        // light-meaning-1212 (the owner 12-12): the ONE accent. It marks what is on, chosen, connected or playing, and nothing
        // else: words and readings stay white. One token (Theme.lmLive). WHITE = no accent, the look as it was before.
        SetRow {
            icon: "drop"
            title: qsTr("Accent")
            sub: Prefs.lightMeaning ? qsTr("The colour of what is on, chosen or playing") : qsTr("Off \u00b7 states are shown in white")
            visible: Theme.mxBleed
            available: Prefs.lightMeaning
            unavailableReason: qsTr("Turn on status colours below to choose an accent")
            SetChoice {
                key: "accent_tone"
                // F-D3-01 (T-0049): this said "ice" while the shell's default is "white" (Prefs.qml: the
                // adapter's accent_tone and Prefs.accentTone's fallback), so a fresh install and a Reset
                // showed ICE chosen under a white desktop. tests/test_t0049_d3_static.py holds
                // every page default to the adapter's.
                defaultValue: "white"
                // T-0209: the shell's reading of the key, not the raw one: cyan, orchid and copper are gone from the
                // look, and a file that still says one of them runs on white, so White is what is chosen here.
                value: Prefs.accentTone
                options: [{ value: "white", label: qsTr("WHITE") },
                          { value: "wine", label: qsTr("WINE") }]
                tone: page.tone
            }
        }

        // the one switch behind all of it: off = white for on, hot and error alike, exactly as before 12-12
        SetRow {
            icon: "gauge"
            title: qsTr("Status colours")
            sub: qsTr("An accent for what is on, a warm colour for hot, red for errors")
            visible: Theme.mxBleed
            SetSwitch {
                tone: page.tone
                checked: Prefs.lightMeaning
                onToggled: function (v) { SettingsStore.setValue("light_meaning", !Prefs.lightMeaning); }
            }
        }

        SetRow {
            icon: "win"
            title: qsTr("Panel corners")
            sub: page.panelChamfer > 0 ? qsTr("Cut at an angle")
                                       : qsTr("Soft rounded corners")

            // 13q19 greps `key: "panel_chamfer"` — this choice writes it.
            SetChoice {
                id: chamferChoice
                tone: page.tone
                value: page.panelChamfer > 0 ? "cut" : "rounded"
                options: [
                    { value: "rounded", label: qsTr("ROUNDED") },
                    { value: "cut",     label: qsTr("CUT") }
                ]
                onChosen: function (v) {
                    chamferChoice.value = Qt.binding(function () {
                        return page.panelChamfer > 0 ? "cut" : "rounded";
                    });
                    if (v === "rounded")
                        SettingsStore.setValue("panel_chamfer", 0);
                    // 18, because that is the cut the card he approved actually
                    // used (greeter-nyxus-mockup.html, --chamfer:18px) rather
                    // than a number picked here. Prefs clamps 0..32 regardless.
                    else if (v === "cut")
                        SettingsStore.setValue("panel_chamfer", 18);
                }
            }
        }
    }

    // ══ LIVING PAINT ═══════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Living paint")
        tone: page.tone
        note: qsTr("Swirls on the bar: on or off, always or on hover, how strong and how fast. PAINT is the look's own colours. BLACK SHADOW is the optional black-filament look.")
              + (Theme.lookMagma || page.lookColoursOff ? ""
                 : " " + qsTr("Swirl colour is a preview: picking a colour turns PAINT on so you can see it. Put GLACIER back when you are done."))

        SetRow {
            icon: "drop"
            title: qsTr("Living paint")
            sub: page.paintOn
                 ? qsTr("Swirls on the bar")
                 : qsTr("Off · no swirls on the bar")
            SetSwitch {
                tone: page.tone
                checked: page.paintOn
                onToggled: function (v) { SettingsStore.setValue("swirl_enabled", !page.paintOn); }
            }
        }

        SetRow {
            icon: "wind"
            title: qsTr("Motion")
            sub: page.motion === "interactive"
                 ? qsTr("Only when the pointer is over the bar")
                 : qsTr("Always moving, even at rest")

            // 13q19 greps `key: "swirl_motion"` — this choice writes that key.
            SetChoice {
                id: motionChoice
                tone: page.tone
                value: page.motion
                options: [
                    { value: "ambient",     label: qsTr("ALWAYS") },
                    { value: "interactive", label: qsTr("ON HOVER") }
                ]
                onChosen: function (v) {
                    motionChoice.value = Qt.binding(function () { return page.motion; });
                    if (v === "ambient")
                        SettingsStore.setValue("swirl_motion", "ambient");
                    else if (v === "interactive")
                        SettingsStore.setValue("swirl_motion", "interactive");
                }
            }
        }

        // Strength, as three named stops for the same reason DRIFT/CALM/
        // LIVELY are stops and not a slider: the honest answer to "what
        // number is right" is a feel, not a figure. The GTK twin's slider
        // runs 0.40-1.60 (nyxus_settings.py:4384); these three sit inside
        // that range so a value set in either app reads back sensibly in
        // the other. Bands, not equality, so a slider-set 0.75 still lights
        // a stop instead of leaving all three dark.
        // Not shown while Living paint is off (grammar 9c: what cannot act is not shown; it was a
        // greyed choice with no reason on it). It comes back the moment the paint is turned on.
        SetRow {
            icon: "gauge"
            title: qsTr("Paint strength")
            available: page.paintOn
            sub: page.paintStrength < 0.80 ? qsTr("Least paint")
                 : page.paintStrength < 1.20 ? qsTr("Medium")
                 : qsTr("Most paint · heavier colour")

            // 13q19 greps `key:` on the writers it polices; key: "swirl_intensity"
            // is not one it forbids (that list is swirl_layer and the
            // retired pointer-trail picker).
            SetChoice {
                id: strengthChoice
                tone: page.tone
                value: page.paintStrength < 0.80 ? "soft"
                       : page.paintStrength < 1.20 ? "shipped" : "bold"
                options: [
                    { value: "soft",    label: qsTr("SOFT") },
                    { value: "shipped", label: qsTr("STANDARD") },
                    { value: "bold",    label: qsTr("BOLD") }
                ]
                onChosen: function (v) {
                    strengthChoice.value = Qt.binding(function () {
                        return page.paintStrength < 0.80 ? "soft"
                             : page.paintStrength < 1.20 ? "shipped" : "bold";
                    });
                    if (v === "soft")
                        SettingsStore.setValue("swirl_intensity", 0.60);
                    else if (v === "shipped")
                        SettingsStore.setValue("swirl_intensity", 1.0);
                    else if (v === "bold")
                        SettingsStore.setValue("swirl_intensity", 1.40);
                }
            }
        }

        // Swirl speed (owner 2026-12-01: "slow the swirls down"). `bar_fog_speed` scales the living
        // fog's simulated time (Swirl.timeScale through Prefs.barFogSpeed): same picture, slower drift.
        SetRow {
            icon: "gauge"
            title: qsTr("Swirl speed")
            available: page.paintOn
            sub: page.fogSpeed < 0.50 ? qsTr("Slow, drifting")
                 : page.fogSpeed < 0.85 ? qsTr("Gentle")
                 : qsTr("Quick")

            SetChoice {
                id: fogSpeedChoice
                tone: page.tone
                value: page.fogSpeed < 0.50 ? "slow" : page.fogSpeed < 0.85 ? "gentle" : "standard"
                options: [
                    { value: "slow",     label: qsTr("SLOW") },
                    { value: "gentle",   label: qsTr("GENTLE") },
                    { value: "standard", label: qsTr("STANDARD") }
                ]
                onChosen: function (v) {
                    fogSpeedChoice.value = Qt.binding(function () {
                        return page.fogSpeed < 0.50 ? "slow" : page.fogSpeed < 0.85 ? "gentle" : "standard";
                    });
                    SettingsStore.setValue("bar_fog_speed", v === "slow" ? 0.4 : v === "gentle" ? 0.65 : 1.0);
                }
            }
        }

        // Q-002b (owner, decision #28). The fog holds still on the frame it is showing after 5 minutes with no
        // keyboard or mouse input and no music playing (AwayWatch: the same rule the window glow uses; a video
        // that keeps the screen awake counts as being there), and carries on from that frame the moment you
        // are back. While it is held it costs nothing. Writes key: "bar_fog_away_pause" (default true).
        SetRow {
            icon: "sleep"
            title: qsTr("Pause the bar animation when you're away")
            available: page.paintOn
            sub: page.awayPause
                 ? qsTr("Holds still after 5 minutes with no input or music, and carries on when you're back")
                 : qsTr("Off · the swirls keep moving while you're away")
            SetSwitch {
                tone: page.tone
                checked: page.awayPause
                onToggled: function (v) { SettingsStore.setValue("bar_fog_away_pause", !page.awayPause); }
            }
        }

        SetRow {
            icon: "layers"
            title: qsTr("Filaments")
            // PAINT is the look's own paint: black with two thin wine threads under Black from the glass (Theme.sbThread*),
            // ember on MAGMA, the rose ramp under Rose, else pale glacier. The caption names what is on the bar
            sub: page.swirlMode === "shadow" || page.swirlMode === "shadow-rendered"
                 ? qsTr("Black filaments with a faint glow")
                 : page.swirlMode === "shadow-dim" ? qsTr("Same look, a little darker")
                 : page.swirlMode === "shadow-darkest" ? qsTr("The darkest setting")
                 : Theme.lookMagma ? qsTr("Ember filaments in the look's own colours")
                 : Theme.mxBleed ? qsTr("Black smoke with a little dark wine")
                 : page.lookColoursOff ? qsTr("Filaments in the look's own colours")
                 : qsTr("Pale glacier filaments")

            // Writer for Prefs.swirlMode, key: "swirl_mode". 13q19 greps motion,
            // forbids swirl_layer / value magma, and forbids a pointer-trail picker.
            SetChoice {
                id: modeChoice
                tone: page.tone
                value: page.swirlMode === "shadow-rendered" ? "shadow" : page.swirlMode
                options: [
                    { value: "paint",          label: qsTr("PAINT") },
                    { value: "shadow",         label: qsTr("BLACK SHADOW") },
                    { value: "shadow-dim",     label: qsTr("DIMMER") },
                    { value: "shadow-darkest", label: qsTr("DARKEST") }
                ]
                onChosen: function (v) {
                    modeChoice.value = Qt.binding(function () {
                        return page.swirlMode === "shadow-rendered" ? "shadow" : page.swirlMode;
                    });
                    if (v === "paint")
                        SettingsStore.setValue("swirl_mode", "paint");
                    else if (v === "shadow")
                        SettingsStore.setValue("swirl_mode", "shadow");
                    else if (v === "shadow-dim")
                        SettingsStore.setValue("swirl_mode", "shadow-dim");
                    else if (v === "shadow-darkest")
                        SettingsStore.setValue("swirl_mode", "shadow-darkest");
                }
            }
        }

        // ── TRK-4161 · the swirl colour, which does nothing under MAGMA ───
        // Owner: "anything clicked on actually works and goes to what it
        // should go to". Theme.paintRamp opens with `if (lookMagma) return
        // theme.lookLayer;` and never reads Prefs.swirlPreview, so under MAGMA
        // a dye written here changed not one pixel of paint while lighting its
        // own option as SELECTED: the worst shape a dead control can take. The
        // MAGMA ramp is deliberate (TRK-4138 retuned its stops), so the row is
        // not shown while MAGMA is on; the card's note says why.
        // Redesign 2026-11-28: this row was the whole of a "Swirl preview"
        // section, which under MAGMA then held only the Layer lab link (audit L).
        // It is the colour of the paint above, so it sits with it.
        SetRow {
            icon: "picker"
            title: qsTr("Swirl colour")
            sub: page.swirlPreview === "rose" ? qsTr("Teal into plum")
                 : page.swirlPreview === "magma" ? qsTr("Ember and hot orange")
                 : page.swirlPreview === "violet" ? qsTr("Orchid and plum")
                 : page.swirlPreview === "wine" ? qsTr("Dusty rose")
                 : qsTr("The standard pale ice")
            // T-0122: the same is true under Black from the glass and under Rose (page.lookColoursOff)
            available: !Theme.lookMagma && !page.lookColoursOff
            unavailableReason: qsTr("The look that is on brings its own swirl colours")

            // Five dyes → SetChoice's menu form (over its four-segment limit).
            // Values are prefixed so no option is the bare "magma" (13q19).
            SetChoice {
                id: previewChoice
                tone: page.tone
                value: Theme.lookMagma ? "" : "dye-" + page.swirlPreview
                options: [
                    { value: "dye-glacier", label: qsTr("GLACIER") },
                    { value: "dye-rose",    label: qsTr("ROSE") },
                    { value: "dye-magma",   label: qsTr("EMBER") },
                    { value: "dye-violet",  label: qsTr("VIOLET") },
                    { value: "dye-wine",    label: qsTr("WINE") }
                ]
                onChosen: function (v) {
                    previewChoice.value = Qt.binding(function () {
                        return Theme.lookMagma ? "" : "dye-" + page.swirlPreview;
                    });
                    if (Theme.lookMagma)
                        return;
                    if (v === "dye-glacier") {
                        SettingsStore.setValue("swirl_preview", "glacier");
                    } else if (v === "dye-rose") {
                        SettingsStore.setValue("swirl_preview", "rose");
                        SettingsStore.setValue("swirl_mode", "paint");
                    } else if (v === "dye-magma") {
                        SettingsStore.setValue("swirl_preview", "magma");
                        SettingsStore.setValue("swirl_mode", "paint");
                    } else if (v === "dye-violet") {
                        SettingsStore.setValue("swirl_preview", "violet");
                        SettingsStore.setValue("swirl_mode", "paint");
                    } else if (v === "dye-wine") {
                        SettingsStore.setValue("swirl_preview", "wine");
                        SettingsStore.setValue("swirl_mode", "paint");
                    }
                }
            }
        }
    }

    // ── TRK-3361/3312 · the control paint, its own card ──────────────────
    // Deliberately NOT rows on the Living paint card above. That card is the
    // Line, and folding these into it would make "turn the swirls down"
    // ambiguous about which surface it meant — which is the confusion this
    // split exists to remove. The master switch still lives up there: with
    // LIVING PAINT off, nothing here paints regardless (SwirlChip._paintOn).
    // T-0122: not shown while no surface draws it (page.controlsPainted; a card with no row to offer hides itself):
    // both rows wrote keys that changed nothing.
    SetCard {
        heading: qsTr("Paint in controls")
        tone: page.tone
        note: qsTr("Toggles, switches and buttons can carry the same living paint as the bar, just a lot smaller. Big controls hold the picture well; a narrow switch is too small for it, so if the small ones look like a smudge, this switch turns them off.")

        SetRow {
            icon: "pen"
            title: qsTr("Paint in controls")
            available: page.controlsPainted
            unavailableReason: qsTr("No control draws the paint")
            sub: page.controlPaint
                 ? qsTr("Toggles and buttons carry the paint")
                 : qsTr("Off · controls stay plain, the bar is unchanged")
            SetSwitch {
                tone: page.tone
                checked: page.controlPaint
                onToggled: function (v) { SettingsStore.setValue("swirl_controls", !page.controlPaint); }
            }
        }

        // Speed, as three named stops rather than a slider. A slider invites
        // the question "what number is right", and the answer is a feel; the
        // stops are the three feels that are actually different at this size.
        // Not shown while Paint in controls is off (grammar 9c; it was a greyed choice
        // with no reason on it, audit 2026-11-28 appearance H3).
        SetRow {
            icon: "bolt"
            title: qsTr("Speed")
            available: page.controlsPainted && page.controlPaint
            sub: page.controlSpeed < 0.42 ? qsTr("Slowest · barely moves at rest")
                 : page.controlSpeed < 0.78 ? qsTr("Standard · a calm, steady pace")
                 : qsTr("Fastest · same pace as the bar")

            // Writes key: "swirl_control_speed".
            SetChoice {
                id: speedChoice
                tone: page.tone
                value: page.controlSpeed < 0.42 ? "drift"
                       : page.controlSpeed < 0.78 ? "calm" : "lively"
                options: [
                    { value: "drift",  label: qsTr("SLOW") },
                    { value: "calm",   label: qsTr("STEADY") },
                    { value: "lively", label: qsTr("LIVELY") }
                ]
                onChosen: function (v) {
                    speedChoice.value = Qt.binding(function () {
                        return page.controlSpeed < 0.42 ? "drift"
                             : page.controlSpeed < 0.78 ? "calm" : "lively";
                    });
                    if (v === "drift")
                        SettingsStore.setValue("swirl_control_speed", 0.30);
                    else if (v === "calm")
                        SettingsStore.setValue("swirl_control_speed", 0.55);
                    else if (v === "lively")
                        SettingsStore.setValue("swirl_control_speed", 1.0);
                }
            }
        }
    }

    // ══ MUSIC AND VISUALISER ═══════════════════════════════════════════
    SetCard {
        heading: qsTr("Music and visualiser")
        tone: page.tone

        SetRow {
            icon: "music"
            title: qsTr("Follow music")
            sub: qsTr("The bar's swirls and filaments and the music visualiser move to the beat")
            SetSwitch {
                tone: page.tone
                checked: page.musicOn
                onToggled: function (v) { SettingsStore.setValue("swirl_music", !page.musicOn); }
            }
        }

        // TRK-3711 · THE MUSIC VISUALISER. Owner 2026-09-01, having seen it:
        // "yes it will need its own setting."
        //
        // Directly under FOLLOW MUSIC and dependent on it: the row is
        // `available` only while `musicOn`, so with the parent off this
        // switch cannot be pressed and the row says why.
        // `_tokens.edges.state.disabled._rule` — "a control that cannot be
        // operated has no state to report" — is exactly this case, and
        // SetRow's unavailable state honours it. Writes key: "bar_spectrum".
        SetRow {
            icon: "sound-high"
            title: qsTr("Music visualiser")
            sub: qsTr("The bar becomes a full-width spectrum while audio plays")
            available: page.musicOn
            unavailableReason: qsTr("Turn on Follow music first")
            SetSwitch {
                tone: page.tone
                checked: page.musicOn && page.spectrumOn
                onToggled: function (v) { SettingsStore.setValue("bar_spectrum", !page.spectrumOn); }
            }
        }

        // Owner 2026-12-02: "make the visualizer be seen more". Same lines, colours and motion; this only
        // scales how strongly they are drawn. 100% is the look as it was; the default is 180%.
        SetRow {
            icon: "eye"
            title: qsTr("Visualizer strength")
            sub: qsTr("How boldly the spectrum is drawn - 100% is the original look")
            available: page.musicOn && page.spectrumOn
            unavailableReason: qsTr("Turn on the music visualiser first")
            SetSlider {
                key: "bar_viz_strength"
                tone: page.tone
                from: 0.5; to: 2.0; snap: 0.05; defaultValue: 1.5
                format: function (v) { return Math.round(v * 100) + "%"; }
            }
        }

        // Owner 2026-12-02: "it's far away and needs to be brought in close". Wider strokes that reach higher;
        // same colours and motion. 1.0x is the original hairline field.
        SetRow {
            icon: "layers"
            title: qsTr("Visualizer size")
            sub: qsTr("How close the spectrum feels - wider strokes that reach higher")
            available: page.musicOn && page.spectrumOn
            unavailableReason: qsTr("Turn on the music visualiser first")
            SetSlider {
                key: "bar_viz_size"
                tone: page.tone
                from: 0.8; to: 3.0; snap: 0.1; defaultValue: 1.6
                format: function (v) { return v.toFixed(1) + "x"; }
            }
        }
    }

    // ══ LYRICS AND PLAYER CARD ═════════════════════════════════════════
    SetCard {
        heading: qsTr("Lyrics and player card")
        tone: page.tone
        note: qsTr("When anything is playing (YouTube Music, Nyxus Media, a browser) a player card sits above the bar. The chevron docks it into the right of the bar, the same place a notice uses. Click that line to raise the card. The clock stays the clock. Opening Media is a separate app. Synced lyrics send only the artist, title and length of the playing track to lrclib.net, and each track is asked about once.")

        // TRK-3812 · SYNCED LYRICS — the one control in this build that lets
        // anything leave the machine, so the sub IS the consent and it
        // names the site. That is why this sub is the one on the page that
        // is allowed to run past one line: the full consent text stays.
        // It is not under FOLLOW MUSIC because it does not depend on it —
        // lyrics come from the track's NAME, not from the sink.
        //
        // ⚠ NEVER A DEAD TOGGLE (the standing mandate). Three states:
        // unavailable when the helper is not on this image, "…" while the
        // probe has not answered, ON/OFF once it has — and the switch can
        // only be pressed in the last case. Writes key: "lyrics_online".
        SetRow {
            icon: "doc"
            title: qsTr("Synced lyrics")
            sub: page.lyricsOn
                 ? qsTr("On · the song and artist are sent to lrclib.net")
                 : qsTr("Off · nothing leaves this computer")
            available: page.lyricsHelper === 1
            unavailableReason: page.lyricsHelper === 0
                               ? qsTr("Lyrics need a helper that is not installed")
                               : qsTr("…")
            SetSwitch {
                tone: page.tone
                checked: page.lyricsHelper === 1 && page.lyricsOn
                onToggled: function (v) { SettingsStore.setValue("lyrics_online", !page.lyricsOn); }
            }
        }

        SetRow {
            icon: "media"
            title: qsTr("Card on the bar")
            sub: qsTr("A player card above the bar while something plays")
            SetSwitch {
                tone: page.tone
                checked: page.mediaPop
                onToggled: function (v) { SettingsStore.setValue("media_bar_pop", !page.mediaPop); }
            }
        }
    }

    // TRK-4170 — the only control over how much of ITSELF this window says.
    //
    // Owner: "i dont remember all the texts under everything i thought i got
    // rid of that and made it look more professnla". He was right that it was
    // too much and wrong that a switch existed — there wasn't one, so 103
    // cards showed their whole note forever. `SetCard` now shows one sentence
    // and hangs the rest off a `?` beside the heading. This row is the way
    // back for anyone who wants all of it at once, and it lives on Appearance
    // because how dense a window reads IS an appearance decision.
    SetCard {
        heading: qsTr("Help text")
        tone: page.tone
        note: qsTr("Every settings card can explain itself. Off, a card shows one line and keeps the rest behind the ? beside its heading; on, every card shows its full note at once.")

        // caption and switch read the same store value (the caption read Prefs, the switch the
        // store); the Off caption was cut to "One line per card · tap" at its "?" (audit L)
        SetRow {
            icon: "help"
            title: qsTr("Full help text")
            sub: page.helpOn
                 ? qsTr("On · every section shows its whole note")
                 : qsTr("Off · sections show their settings only")

            SetSwitch {
                key: "settings_help"
                defaultValue: false
                tone: page.tone
            }
        }
    }

    // TRK-3424/TRK-3425: the sky and the Start style used to have FULL
    // pickers here AND on their own pages — the same key sold twice, and
    // this page's reset row reset settings that belong to Background and
    // Taskbar. One owner each now (Wallpaper owns `sky_mode`, it has the
    // stills; Taskbar owns `launcher_style`, Start lives on the Line), and
    // this page keeps honest link rows in their place.
    // Redesign 2026-11-28: the one cross-link block every page names the same way (audit P17:
    // "Elsewhere", "Related", "Devices" ... were four names for it).
    // P1-T2 (2026-12-18): the Layer lab row is gone from here. It is a developer bench (SettingsCatalog lists it under
    // "Test benches", `dev: true`), so it is reached from Developer mode only, never from a page everyone opens.
    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone
        note: qsTr("How Start opens is picked on Taskbar, where the bar is set.")

        SetRow {
            icon: "img"
            title: qsTr("Desktop sky")
            sub: qsTr("%1 · set on Wallpaper").arg(page.stageSky)
            navigates: true
            onActivated: Bus.openSettings("wallpaper")
        }

        SetRow {
            icon: "apps"
            title: qsTr("Start menu")
            sub: qsTr("Its button is set on Taskbar")
            navigates: true
            onActivated: Bus.openSettings("dock")
        }
    }

    // TRK-1261 — every key this page writes, and ONLY this page's keys:
    // `sky_mode` and `launcher_style` left with their pickers (TRK-3424/25).
    // T-0207: `mark_theme` left the list with its row. There is one mark now, so an older file that still names another
    // one has nothing here to reset. The sounds that went with the mark are still put back by `onCleared`.
    //
    // `launcher_style` and `sky_mode` stay out on their own reasoning — they
    // belong to their pickers (TRK-3424/25), not to this page.
    //
    // 12-18 (PRP-0052): the list was older than the 12-12 look, so the page's headline controls could not be
    // reset: Black glass, Worn spots, White app icons, Accent, Status colours, Swirl speed and Swirl colour.
    // Change one of those alone and no Reset section appeared; reset the page and they stayed.
    // The second block is those seven. (`theme_master` and `light_tone` are rows the one look hides; they are
    // not offered here, so they are not reset from here.)
    SetResetRow {
        what: qsTr("Appearance")
        keys: ["material_rose", "panel_chamfer", "look_set",
               "swirl_enabled", "swirl_motion", "swirl_music", "swirl_mode",
               "swirl_intensity", "bar_spectrum", "bar_viz_strength", "bar_viz_size", "lyrics_online",
               "swirl_controls", "swirl_control_speed", "bar_fog_away_pause",
               "media_bar_pop", "settings_help",
               "theme_black_glass", "theme_wear", "icons_white", "accent_tone", "light_meaning",
               "bar_fog_speed", "swirl_preview"]
        onCleared: {
            soundTheme.command = ["env", page.execPath, "nyxus-sound",
                                  "set-theme", "nyxus"];
            soundTheme.running = true;
        }
    }
}
