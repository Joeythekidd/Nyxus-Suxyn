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

SetPage {
    id: page
    property var entry: null
    title: qsTr("Appearance")
    blurb: qsTr("Bar swirls, hover, the music visualizer, lyrics, and the player card.")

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
    // the near plate (Lava planet): the switch and its caption read this ONE value (they read two:
    // the caption Prefs.nearPlate, the switch the store, and could disagree)
    readonly property bool planetOn: SettingsStore.boolValue("magma_planet", true)
    readonly property bool helpOn: SettingsStore.boolValue("settings_help", false)
    // TRK-3492 · PAINT STRENGTH. `swirl_intensity` is read by nine surfaces
    // (Bar, BarSeam, Spill, Frame, SidePanel x2, Launcher, PowerMenu,
    // SwirlChip) and the GTK Settings twin has shipped a slider for it since
    // nyxus_settings.py:4412 — but this page, the one the shell actually
    // opens, had no writer for it at all. Two shipped Settings apps
    // disagreeing about which knobs exist is the drift this pass closes.
    // Default MUST match Prefs.qml's adapter (1.0), same rule as controlPaint.
    readonly property real paintStrength: SettingsStore.numberValue("swirl_intensity", 1.0)
    // Swirl speed of the living-fog bar. Default MUST match Prefs.qml's adapter (1.0).
    readonly property real fogSpeed: SettingsStore.numberValue("bar_fog_speed", 1.0)
    // Q-002b · pause when away. Default MUST match Prefs.qml's adapter (true).
    readonly property bool awayPause: SettingsStore.boolValue("bar_fog_away_pause", true)
    // TRK-3361/3312 · the control paint. Defaults here MUST match Prefs.qml's
    // adapter defaults, or the page reads OFF on a fresh HOME while the shell
    // paints — the page and the shell are two readers of one file.
    readonly property bool controlPaint: SettingsStore.boolValue("swirl_controls", false)
    readonly property real controlSpeed: SettingsStore.numberValue("swirl_control_speed", 0.55)
    readonly property string sky: SettingsStore.stringValue("sky_mode", "headliner")
    readonly property string startStyle: SettingsStore.stringValue("launcher_style", "daily")

    // ── THE THEME ──────────────────────────────────────────────
    // Owner, 2026-09-06: both themes ship in one build — "like a dark theme
    // light theme type deal". This is the ONE control for that, and NYXUS is
    // the default, so an unset key and a fresh install both land neutral.
    //
    // Default MUST match Prefs.qml's adapter ("nyxus"), the standing rule at
    // the top of this file: the page and the shell are two readers of one
    // file, and a disagreeing default reads ALIEN here while the bar wears
    // the medallion.
    readonly property string markTheme: SettingsStore.stringValue("mark_theme", "nyxus")
    // Default MUST match Prefs.qml's adapter (0), same rule as the others.
    readonly property int panelChamfer: SettingsStore.numberValue("panel_chamfer", 0)
    readonly property string ghosttyThemeWriter: {
        const u = String(Qt.resolvedUrl("../ghostty/nyxus-ghostty-theme"));
        return u.indexOf("file://") === 0 ? u.slice(7) : u;
    }

    // TRK-4219: Ghostty is not QML and cannot bind to Prefs.lookSet. The
    // static config includes a generated override, so every Settings writer
    // that changes look_set also asks the terminal generator to refresh it.
    function writeGhosttyLook(look) {
        ghosttyTheme.command = [ghosttyThemeWriter, look];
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

    // Sound follows the theme AS A SIDE EFFECT, so there is no second toggle
    // to forget. `nyxus-sound set-theme` writes gsettings per-user — no
    // pkexec, so this cannot prompt and cannot fail closed on a locked seat.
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

    Component.onCompleted: lyricsProbe.running = true

    // ⚠ The four OTHER manifest items need no code here and that is the
    // design: the Sigil, the lock scene's fallback, the greeter subject and
    // the password mask are all BINDINGS on `Prefs.markTheme`, so they follow
    // this key the moment it lands. Sound is the only one that is not a
    // binding — it is a process against another daemon's state — which is
    // exactly why it is the only thing this function has to do by hand.
    function applyTheme(name) {
        if (name === page.markTheme)
            return;
        SettingsStore.setValue("mark_theme", name);
        soundTheme.command = ["env", page.execPath, "nyxus-sound", "set-theme",
                              name === "alien" ? "nyxus-alien" : "nyxus"];
        soundTheme.running = true;
    }

    // ══ LOOK ═══════════════════════════════════════════════════════════
    // Theme, mark and panel corners — the three whole-shell pickers. Each
    // was a pair of stones; each is now one segmented choice.
    SetInstLook {}

    SetCard {
        heading: qsTr("Look")
        tone: page.tone
        brief: qsTr("Two complete themes, the mark, and the corners of the shell's panels.")
        note: qsTr("Two complete themes. ICE is glacier living paint, plum, and Starlight. MAGMA is magma-to-black dye, the same Starlight sky, and the lava world as its own layer · not a photo of the two flattened together.")
              + " " + qsTr("NYXUS is the default. This switch moves five things only: the mark on the bar, the lock fallback, the login screen, system sounds, and the password mask. Desktop paint and widgets are the Desktop theme below.")
              + " " + qsTr("Cut corners instead of round ones, the way the login card is. It applies to the desktop\u2019s own panels, the surfaces things sit on. App windows keep their rounded corners because the compositor cannot draw cut ones. Switches, sliders and rows stay round on purpose: a cut corner means a surface, a round one means a control. Rounded is the standard look and nothing changes until you pick Cut.")

        SetRow {
            // each look its own glyph: molten (fire) for MAGMA, a snowflake for ICE
            icon: page.lookSet === "magma" ? "fire" : "flake"
            title: qsTr("Theme")
            sub: page.lookSet === "magma" ? qsTr("Hot magma colours and the Starlight sky") : qsTr("Cool glacier and plum")

            // Writes key: "look_set" (plus the four keys each look carries)
            // and refreshes Ghostty — exactly what the two stones did.
            SetChoice {
                id: lookChoice
                tone: page.tone
                value: page.lookSet === "magma" ? "look-magma" : "look-ice"
                options: [
                    { value: "look-ice",   label: qsTr("ICE") },
                    { value: "look-magma", label: qsTr("MAGMA") }
                ]
                onChosen: function (v) {
                    lookChoice.value = Qt.binding(function () {
                        return page.lookSet === "magma" ? "look-magma" : "look-ice";
                    });
                    if (v === "look-ice") {
                        SettingsStore.setValues({
                            look_set: "ice",
                            swirl_preview: "glacier",
                            swirl_mode: "paint",
                            sky_mode: "headliner",
                            layered_wall_base: ""
                        });
                        page.writeGhosttyLook("ice");
                    } else if (v === "look-magma") {
                        const home = Quickshell.env("HOME") || "";
                        // TRK-4164 — this named `suxyn-magma-open`, and the repo
                        // carries only `suxyn-magma-open-fg.png`: the `-bg` half
                        // was never committed. It worked here because THIS machine
                        // had both halves staged from before, so the miss could
                        // only ever have shown up on somebody else's first boot,
                        // as a layered wall with no ground. The two stems are
                        // byte-identical anyway (md5 matched on both halves), so
                        // `-open` was a second name for `-world` and not a second
                        // picture. Naming the complete, committed, picker-listed
                        // stem fixes the missing half, drops a 1.1 MB duplicate,
                        // and makes the wall this button applies one the Background
                        // page can actually show as selected — `-open` was in no
                        // keepSlugs list, so wearing it left the grid with nothing
                        // marked.
                        SettingsStore.setValues({
                            look_set: "magma",
                            swirl_preview: "glacier",
                            swirl_mode: "paint",
                            sky_mode: "headliner",
                            layered_wall_base: home + "/.local/share/nyxus/walls/suxyn-magma-world"
                        });
                        page.writeGhosttyLook("magma");
                        // 2026-11-20: the pair is not always under
                        // ~/.local/share (MSI keeps it in ~/.config/hypr/walls,
                        // the image ships /usr/share/backgrounds/nyxus). Point
                        // the base at whichever directory really has both halves.
                        page.resolveMagmaWall();
                    }
                }
            }
        }

        SetRow {
            icon: "star"
            title: qsTr("Mark")
            sub: page.markTheme === "alien" ? qsTr("The etched mark and the Ocular")
                                            : qsTr("The medallion and the Earth")

            // 13q19 greps `key: "mark_theme"` — this choice writes that key,
            // through applyTheme() so the sound theme follows.
            SetChoice {
                id: markChoice
                tone: page.tone
                value: page.markTheme
                options: [
                    { value: "nyxus", label: qsTr("NYXUS") },
                    { value: "alien", label: qsTr("ALIEN") }
                ]
                onChosen: function (v) {
                    markChoice.value = Qt.binding(function () { return page.markTheme; });
                    page.applyTheme(v);
                }
            }
        }

        SetRow {
            icon: "win"
            title: qsTr("Panel corners")
            sub: page.panelChamfer > 0 ? qsTr("Machined, like the login card")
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
        note: qsTr("Swirls on the bar: on or off, always or on hover, following music, the visualiser and lyrics. PAINT is the look's own colour: pale glacier on ICE, ember on MAGMA. BLACK SHADOW is the optional black-filament look.")
              + " " + (Theme.lookMagma
                       ? qsTr("The MAGMA look brings its own ember colours, so the swirl colour is not offered while it is on. Switch back to ICE in Look to choose one.")
                       : qsTr("Swirl colour is a preview: picking a colour turns PAINT on so you can see it. Put GLACIER back when you are done."))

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
                 : page.paintStrength < 1.20 ? qsTr("The standard amount of paint")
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
                 : qsTr("The standard speed")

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
            // PAINT is the look's own paint: pale glacier on ICE, ember on MAGMA (Theme.paintRamp
            // returns the look's layer under MAGMA), so the caption names the active look's colours
            sub: page.swirlMode === "shadow" || page.swirlMode === "shadow-rendered"
                 ? qsTr("Black filaments with a faint glow")
                 : page.swirlMode === "shadow-dim" ? qsTr("Same look, a little darker")
                 : page.swirlMode === "shadow-darkest" ? qsTr("The darkest setting")
                 : Theme.lookMagma ? qsTr("Ember filaments in the look's own colours")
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
        // It is the colour of the paint above, so it sits with it; Layer lab is
        // in "Also on this machine" at the foot.
        SetRow {
            icon: "picker"
            title: qsTr("Swirl colour")
            sub: page.swirlPreview === "rose" ? qsTr("Teal into plum")
                 : page.swirlPreview === "magma" ? qsTr("Ember and hot orange")
                 : page.swirlPreview === "violet" ? qsTr("Orchid and plum")
                 : page.swirlPreview === "wine" ? qsTr("Dusty rose")
                 : qsTr("The standard pale ice")
            available: !Theme.lookMagma
            unavailableReason: qsTr("The MAGMA look has its own colours · switch back to ICE in Look to choose")

            // Five dyes → SetChoice's menu form (over its four-segment limit).
            // Values are prefixed so no option is the bare "magma" (13q19).
            SetChoice {
                id: previewChoice
                tone: page.tone
                value: Theme.lookMagma ? "" : "dye-" + page.swirlPreview
                options: [
                    { value: "dye-glacier", label: qsTr("GLACIER") },
                    { value: "dye-rose",    label: qsTr("ROSE") },
                    { value: "dye-magma",   label: qsTr("MAGMA") },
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

        // ══ DESKTOP SKY ════════════════════════════════════════════════════
        // Moved here 2026-11-28 from the separate wallpaper page, which was
        // removed. These two controls existed ONLY there, so removing that
        // page without moving them would have deleted working features.
        // Picking the actual picture is Wallpaper Studio's job.
        SetCard {
            heading: qsTr("Desktop sky")
            tone: page.tone

            SetRow {
                icon: "img"
                title: qsTr("Sky")
                sub: page.sky === "headliner"
                     ? qsTr("Starlight · a sky of fine stars")
                     : page.sky === "layered"
                       ? qsTr("Layers · the picture, cut so widgets sit in it")
                       : qsTr("Picture · chosen in Wallpaper Studio")

                SetChoice {
                    key: "sky_mode"
                    defaultValue: "headliner"
                    tone: page.tone
                    options: [
                        { value: "headliner", label: qsTr("Starlight") },
                        { value: "wallpaper", label: qsTr("Picture") },
                        { value: "layered", label: qsTr("Layers") }
                    ]
                }
            }

            // TRK-4165 — THE NEAR PLATE SWITCH. Only shown under MAGMA,
            // because that is the only look that mounts a near plate over
            // Starlight; on ICE the key reads true and does nothing, and a
            // switch that does nothing is what this page is audited to not
            // have. The caption and the switch read ONE value (page.planetOn):
            // they read two and showed the switch ON over "Off · just the
            // Starlight sky" (audit 2026-11-28, appearance H2).
            SetRow {
                available: page.lookSet === "magma"
                icon: "globe"
                title: qsTr("Lava planet")
                sub: page.planetOn
                     ? qsTr("On · the planet sits in front of the stars")
                     : qsTr("Off · just the Starlight sky")

                // key-bound: it reads SettingsStore.boolValue("magma_planet", true), the
                // same read as page.planetOn, so switch and caption cannot disagree
                SetSwitch {
                    key: "magma_planet"
                    defaultValue: true
                    tone: page.tone
                }
            }
        }

    // ── TRK-3361/3312 · the control paint, its own card ──────────────────
    // Deliberately NOT rows on the Living paint card above. That card is the
    // Line, and folding these into it would make "turn the swirls down"
    // ambiguous about which surface it meant — which is the confusion this
    // split exists to remove. The master switch still lives up there: with
    // LIVING PAINT off, nothing here paints regardless (SwirlChip._paintOn).
    SetCard {
        heading: qsTr("Paint in controls")
        tone: page.tone
        note: qsTr("Toggles, switches and buttons can carry the same living paint as the bar, just a lot smaller. Big controls hold the picture well; a narrow switch is too small for it, so if the small ones look like a smudge, this switch turns them off.")

        SetRow {
            icon: "pen"
            title: qsTr("Paint in controls")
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
            available: page.controlPaint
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
            sub: qsTr("Window edges and filaments move to the beat")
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
        // scales how strongly they are drawn. 100% is the look as it was; the default is a touch stronger.
        SetRow {
            icon: "eye"
            title: qsTr("Visualizer strength")
            sub: qsTr("How boldly the spectrum is drawn - 100% is the original look")
            available: page.musicOn && page.spectrumOn
            unavailableReason: qsTr("Turn on the music visualiser first")
            SetSlider {
                key: "bar_viz_strength"
                tone: page.tone
                from: 0.5; to: 2.0; snap: 0.05; defaultValue: 1.35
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
                from: 0.8; to: 3.0; snap: 0.1; defaultValue: 1.8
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
    // Taskbar. One owner each now (Background owns `sky_mode`, it has the
    // stills; Taskbar owns `launcher_style`, Start lives on the Line), and
    // this page keeps honest link rows in their place.
    // Redesign 2026-11-28: the one cross-link block every page names the same way (audit P17:
    // "Elsewhere", "Related", "Devices" ... were four names for it). Layer lab moved here from the
    // retired "Swirl preview" section.
    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone
        note: qsTr("How Start opens is picked on Taskbar, where the bar is set. Layer lab shows every paint layer on one page.")

        SetRow {
            icon: "apps"
            title: qsTr("Start menu")
            sub: page.startStyle === "classic" ? qsTr("Classic layout · set on Taskbar")
                                               : qsTr("Daily layout · set on Taskbar")
            navigates: true
            onActivated: Bus.openSettings("dock")
        }

        SetRow {
            icon: "flask"
            title: qsTr("Layer lab")
            sub: qsTr("All paint layers on one page")
            navigates: true
            onActivated: Bus.openSettings("layerlab")
        }
    }

    // TRK-1261 — every key this page writes, and ONLY this page's keys:
    // `sky_mode` and `launcher_style` left with their pickers (TRK-3424/25).
    // ⚠ `mark_theme` IS IN THIS LIST NOW, AND THE `onCleared` HANDLER IS WHY.
    // TRK-3746. It was excluded until 2026-09-06 for a real reason, recorded
    // here at the time: SetResetRow did exactly one thing —
    // `SettingsStore.clearValues(keys)` — with no completion signal, so a reset
    // that removed the key flipped the mark, the lock fallback, the greeter and
    // the mask back to NYXUS while `nyxus-sound` kept playing the ALIEN set.
    // A desync with no control anywhere that fixed it, because the only writer
    // of the sound theme is `applyTheme()`.
    //
    // That reason was about a missing HOOK, not about the theme, and the answer
    // to a missing hook is the hook. `SetResetRow.cleared()` now fires after
    // the clear, so the row can finish the job — and "Reset Appearance" stops
    // quietly leaving the most visible thing on the page exactly as it was,
    // which is what a reset that does not reset looks like to the owner.
    //
    // ⚠ `applyTheme("nyxus")` cannot be the handler: its first line returns
    // when the theme already reads as nyxus, which after the clear it does.
    // The sound side effect has to be re-asserted directly.
    //
    // `launcher_style` and `sky_mode` stay out on their own reasoning — they
    // belong to their pickers (TRK-3424/25), not to this page.
    SetResetRow {
        what: qsTr("Appearance")
        keys: ["panel_chamfer", "mark_theme", "look_set",
               "swirl_enabled", "swirl_motion", "swirl_music", "swirl_mode",
               "swirl_intensity", "bar_spectrum", "bar_viz_strength", "bar_viz_size", "lyrics_online",
               "swirl_controls", "swirl_control_speed", "bar_fog_away_pause",
               "media_bar_pop", "settings_help"]
        onCleared: {
            soundTheme.command = ["env", page.execPath, "nyxus-sound",
                                  "set-theme", "nyxus"];
            soundTheme.running = true;
        }
    }
}
