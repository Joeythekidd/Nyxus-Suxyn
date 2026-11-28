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

    // Moved here 2026-11-28 with the Desktop sky card, when the separate
    // wallpaper page was removed. The key is unchanged.
    readonly property string skyMode: SettingsStore.stringValue("sky_mode", "headliner")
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
    readonly property string lookSet: SettingsStore.stringValue("look_set", "ice") === "magma" ? "magma" : "ice"
    // TRK-3492 · PAINT STRENGTH. `swirl_intensity` is read by nine surfaces
    // (Bar, BarSeam, Spill, Frame, SidePanel x2, Launcher, PowerMenu,
    // SwirlChip) and the GTK Settings twin has shipped a slider for it since
    // nyxus_settings.py:4412 — but this page, the one the shell actually
    // opens, had no writer for it at all. Two shipped Settings apps
    // disagreeing about which knobs exist is the drift this pass closes.
    // Default MUST match Prefs.qml's adapter (1.0), same rule as controlPaint.
    readonly property real paintStrength: SettingsStore.numberValue("swirl_intensity", 1.0)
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
        note: qsTr("Two complete themes. ICE is glacier living paint, plum, and Starlight. MAGMA is magma-to-black dye, the same Starlight sky, and the lava world as its own layer — not a photo of the two flattened together.")
              + " " + qsTr("NYXUS is the default. This switch moves five things only: the mark on the bar, the lock fallback, the login screen, system sounds, and the password mask. Desktop paint and widgets are the Desktop theme below.")
              + " " + qsTr("Cut corners instead of round ones, the way the login card is. It applies to the shell\u2019s own PANELS \u2014 the surfaces things sit on. App windows keep their rounded corners: the compositor cannot draw a cut one (measured 2026-09-06). Switches, sliders, pills and rows stay round on purpose too \u2014 a cut corner means \u201cthis is a surface\u201d, a round one means \u201cthis is a control\u201d. Rounded is the shipped look and nothing changes until you pick Cut.")

        SetRow {
            title: qsTr("Theme")
            sub: page.lookSet === "magma" ? qsTr("Live magma + Starlight") : qsTr("Glacier + plum")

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
            title: qsTr("Mark")
            sub: page.markTheme === "alien" ? qsTr("The etched mark, and the Ocular")
                                            : qsTr("The medallion, and the Earth")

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
            title: qsTr("Panel corners")
            sub: page.panelChamfer > 0 ? qsTr("Machined, like the login card")
                                       : qsTr("The shipped look")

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
        note: qsTr("On the bar: swirls on/off, always vs hover, follow music, the visualizer, and lyrics. The filaments stay BQ. PAINT is pale glacier. BLACK SHADOW is the optional black-filament look. Rose, magma and violet are not a pick — magma is still destroy/record, violet is still unread/DND.")

        SetRow {
            title: qsTr("Living paint")
            sub: page.paintOn
                 ? qsTr("Swirls on the bar")
                 : qsTr("Off — no swirls on the bar")
            SetSwitch {
                tone: page.tone
                checked: page.paintOn
                onToggled: function (v) { SettingsStore.setValue("swirl_enabled", !page.paintOn); }
            }
        }

        SetRow {
            title: qsTr("Motion")
            sub: page.motion === "interactive"
                 ? qsTr("Only when the pointer is over the Line")
                 : qsTr("Motion even at rest")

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
        SetRow {
            title: qsTr("Paint strength")
            sub: page.paintStrength < 0.80 ? qsTr("Least paint per stroke")
                 : page.paintStrength < 1.20 ? qsTr("The strength the Line is tuned at")
                 : qsTr("Most paint — the dye reads heavier")

            // 13q19 greps `key:` on the writers it polices; key: "swirl_intensity"
            // is not one it forbids (that list is swirl_layer and the
            // retired pointer-trail picker).
            SetChoice {
                id: strengthChoice
                tone: page.tone
                enabled: page.paintOn
                value: page.paintStrength < 0.80 ? "soft"
                       : page.paintStrength < 1.20 ? "shipped" : "bold"
                options: [
                    { value: "soft",    label: qsTr("SOFT") },
                    { value: "shipped", label: qsTr("SHIPPED") },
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

        SetRow {
            title: qsTr("Filaments")
            sub: page.swirlMode === "shadow" || page.swirlMode === "shadow-rendered"
                 ? qsTr("Filaments go black and block a faint glow")
                 : page.swirlMode === "shadow-dim" ? qsTr("Same look, a little darker")
                 : page.swirlMode === "shadow-darkest" ? qsTr("The lowest of the four rungs")
                 : qsTr("Shipped — pale glacier filaments")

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
                title: qsTr("Sky")
                sub: page.skyMode === "headliner"
                     ? qsTr("Starlight — fibre stars, the one you use")
                     : page.skyMode === "layered"
                       ? qsTr("Layers — this still, cut so the chips sit in it")
                       : qsTr("Picture — the still, chosen in Wallpaper Studio")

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
            // have.
            SetRow {
                visible: Prefs.lookSet === "magma"
                title: qsTr("Lava planet")
                sub: Prefs.nearPlate
                     ? qsTr("The world sits over the stars. Turn it off for bare Starlight.")
                     : qsTr("Off — Starlight alone, nothing in front of it.")

                SetSwitch {
                    key: "magma_planet"
                    defaultValue: true
                    tone: page.tone
                }
            }
        }


    SetCard {
        heading: qsTr("Swirl preview")
        tone: page.tone
        // ── TRK-4161 · five buttons that did nothing under MAGMA ────────
        // Owner: "anything clicked on actually works and goes to what it
        // should go to". These five did not. Theme.paintRamp opens with
        // `if (lookMagma) return theme.lookLayer;` and never reads
        // Prefs.swirlPreview at all, so under MAGMA every dye here wrote
        // its key to settings.json, lit its own tile as SELECTED, and
        // changed not one pixel of paint.
        //
        // That is the worst shape a dead control can take: it looks like
        // it worked. The setting even survives a reboot, so the evidence
        // of the click persists while the effect never arrives.
        //
        // The MAGMA ramp is not an oversight to be undone — TRK-4138
        // measured and retuned its stops (stop 6 #ffb080 → #ffa85e) so
        // molten rock does not dim to khaki. MAGMA owns its dye on
        // purpose. So the honest fix is for this page to say so and stop
        // taking the click, rather than for MAGMA to start obeying a
        // picker built for the ICE paint.
        note: Theme.lookMagma
            ? qsTr("The MAGMA look brings its own ember dye, so these stay off while it is on. Switch back to ICE in Look to choose a swirl colour.")
            : qsTr("Look only. Tapping a colour turns PAINT on so you can see the dye. For widgets + stones + the bar on one page, open Layer lab from Personalization. Put GLACIER back when you are done.")

        SetRow {
            title: qsTr("Swirl colour")
            sub: page.swirlPreview === "rose" ? qsTr("Teal into plum")
                 : page.swirlPreview === "magma" ? qsTr("Ember / hot")
                 : page.swirlPreview === "violet" ? qsTr("Orchid / plum")
                 : page.swirlPreview === "wine" ? qsTr("New dusty rose")
                 : qsTr("House — pale ice")
            available: !Theme.lookMagma
            unavailableReason: qsTr("The MAGMA look brings its own ember dye, so these stay off while it is on. Switch back to ICE in Look to choose a swirl colour.")

            // Five dyes → SetChoice's menu form (over its four-segment limit).
            // Values are prefixed so no option is the bare "magma" (13q19).
            SetChoice {
                id: previewChoice
                tone: page.tone
                enabled: !Theme.lookMagma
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

        SetRow {
            title: qsTr("Layer lab")
            sub: qsTr("All layers on one page")
            navigates: true
            onActivated: Bus.openSettings("layerlab")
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
        note: qsTr("Toggles, switches and buttons can carry the same living paint the Line does. It is the same solver and the same colours, just a lot smaller. Big controls hold the picture well; a narrow switch track cannot fit a filament with dark either side of it, so if the small ones read as a smudge, this is the switch that turns them off.")

        SetRow {
            title: qsTr("Paint in controls")
            sub: page.controlPaint
                 ? qsTr("Toggles and buttons carry the paint")
                 : qsTr("Off — controls are chrome only, the Line is unchanged")
            SetSwitch {
                tone: page.tone
                checked: page.controlPaint
                onToggled: function (v) { SettingsStore.setValue("swirl_controls", !page.controlPaint); }
            }
        }

        // Speed, as three named stops rather than a slider. A slider invites
        // the question "what number is right", and the answer is a feel; the
        // stops are the three feels that are actually different at this size.
        SetRow {
            title: qsTr("Speed")
            sub: page.controlSpeed < 0.42 ? qsTr("Slowest — barely moves at rest")
                 : page.controlSpeed < 0.78 ? qsTr("Shipped — the Line's pace at this size")
                 : qsTr("Fastest — the Line's own numbers, unscaled")

            // Writes key: "swirl_control_speed".
            SetChoice {
                id: speedChoice
                tone: page.tone
                enabled: page.controlPaint
                value: page.controlSpeed < 0.42 ? "drift"
                       : page.controlSpeed < 0.78 ? "calm" : "lively"
                options: [
                    { value: "drift",  label: qsTr("DRIFT") },
                    { value: "calm",   label: qsTr("CALM") },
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

    // ══ MUSIC & VISUALISER ═════════════════════════════════════════════
    SetCard {
        heading: qsTr("Music & visualiser")
        tone: page.tone

        SetRow {
            title: qsTr("Follow music")
            sub: qsTr("Beat from the playing sink — window rims and filaments")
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
            title: qsTr("Music visualiser")
            sub: qsTr("The bar turns over into a full-width spectrum while audio is playing")
            available: page.musicOn
            unavailableReason: qsTr("Turn FOLLOW MUSIC on first — the visualizer is unavailable while that is off")
            SetSwitch {
                tone: page.tone
                checked: page.musicOn && page.spectrumOn
                onToggled: function (v) { SettingsStore.setValue("bar_spectrum", !page.spectrumOn); }
            }
        }
    }

    // ══ LYRICS & PLAYER CARD ═══════════════════════════════════════════
    SetCard {
        heading: qsTr("Lyrics & player card")
        tone: page.tone
        note: qsTr("When anything is playing (YouTube Music, Nyxus Media, a browser) a player card sits above the bar. The chevron docks it into the right of the bar, the same slot a notice uses. Click that line to raise the card. The clock stays the clock. Opening Media is a separate app.")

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
            title: qsTr("Synced lyrics")
            sub: page.lyricsOn
                 ? qsTr("On. The artist, title and length of what you are playing are sent to lrclib.net to look up timed lyrics. Nothing else is sent — no album, no account, no history — and each track is asked about once. Many tracks have no lyrics there; the bar simply stays as it is.")
                 : qsTr("Off — nothing leaves this machine. Turning it on sends the artist, title and length of what you are playing to lrclib.net to look up timed lyrics, and nothing else.")
            available: page.lyricsHelper === 1
            unavailableReason: page.lyricsHelper === 0
                               ? qsTr("The lyrics helper is not installed on this image")
                               : qsTr("…")
            SetSwitch {
                tone: page.tone
                checked: page.lyricsHelper === 1 && page.lyricsOn
                onToggled: function (v) { SettingsStore.setValue("lyrics_online", !page.lyricsOn); }
            }
        }

        SetRow {
            title: qsTr("Card on the bar")
            sub: qsTr("Player card above the Line while something is playing")
            SetSwitch {
                tone: page.tone
                checked: page.mediaPop
                onToggled: function (v) { SettingsStore.setValue("media_bar_pop", !page.mediaPop); }
            }
        }
    }

    // TRK-3424/TRK-3425: the sky and the Start style used to have FULL
    // pickers here AND on their own pages — the same key sold twice, and
    // this page's reset row reset settings that belong to Background and
    // Taskbar. One owner each now (Background owns `sky_mode`, it has the
    // stills; Taskbar owns `launcher_style`, Start lives on the Line), and
    // this page keeps honest link rows in their place.
    SetCard {
        heading: qsTr("Elsewhere")
        tone: page.tone
        note: qsTr("The desktop sky is picked on Background, beside the stills it shows. How Start opens is picked on Taskbar, where the Line is set.")

        SetRow {
            title: qsTr("Desktop sky")
            sub: page.sky === "headliner" ? qsTr("Starlight — the shipped ground")
                 : page.sky === "voyage" ? qsTr("Voyage — the 3D sky")
                 : page.sky === "layered" ? qsTr("Layers — the still, cut around the chips")
                 : qsTr("Picture — the still under Background")
            navigates: true
            onActivated: Bus.openSettings("wallpaper")
        }

        SetRow {
            title: qsTr("Start menu")
            sub: page.startStyle === "classic" ? qsTr("Classic — keeps the Atrium")
                                               : qsTr("Daily — the shipped layout")
            navigates: true
            onActivated: Bus.openSettings("dock")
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
        note: qsTr("Every settings card can explain itself. Off, a card shows one line and keeps the rest behind the ? beside its heading; on, every card on every page shows its full note at once.")

        SetRow {
            title: qsTr("Full help text")
            sub: Prefs.settingsHelp
                 ? qsTr("On — every card shows its whole note.")
                 : qsTr("One line per card. Tap ? beside a heading for the rest.")

            SetSwitch {
                key: "settings_help"
                defaultValue: false
                tone: page.tone
            }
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
               "swirl_intensity", "bar_spectrum", "lyrics_online",
               "swirl_controls", "swirl_control_speed",
               "media_bar_pop", "settings_help"]
        onCleared: {
            soundTheme.command = ["env", page.execPath, "nyxus-sound",
                                  "set-theme", "nyxus"];
            soundTheme.running = true;
        }
    }
}
