pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Personalization ▸ Appearance.
// Writes settings.json keys Prefs.qml already reads. Does not edit Swirl.qml
// or shaders (BQ). launcher_style is Start; living-paint toggles are the
// keys the bar already honours.
//
// Ice stones, not a labelled spreadsheet. Four-chip colour-layer picker
// stays retired — no swirl_layer, no rose/magma/violet chips.
import Quickshell
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Appearance")
    blurb: qsTr("Living paint, motion, and the player card on the bar.")

    readonly property bool paintOn: SettingsStore.boolValue("swirl_enabled", true)
    readonly property string motion: SettingsStore.stringValue("swirl_motion", "ambient")
    readonly property bool musicOn: SettingsStore.boolValue("swirl_music", true)
    // TRK-3711 · default MUST match Prefs.qml's adapter (true), the standing
    // rule on this page: the page and the shell are two readers of one file,
    // and a disagreeing default reads OFF here while the bar turns over.
    readonly property bool spectrumOn: SettingsStore.boolValue("bar_spectrum", true)
    readonly property bool mediaPop: SettingsStore.boolValue("media_bar_pop", true)
    readonly property string swirlMode: SettingsStore.stringValue("swirl_mode", "paint")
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

    SetCard {
        heading: qsTr("Living paint")
        tone: page.tone
        note: qsTr("The bar filaments stay BQ. These keys are the ones Prefs already feeds that chain. One dye: ice plus the wallpaper purple. Rose, magma and violet are not a pick — magma is still destroy/record, violet is still unread/DND. PAINT is shipped. BLACK SHADOW is the optional black-filament look.")

        SetIceFace {
            kicker: qsTr("LIVING PAINT")
            reading: page.paintOn ? qsTr("ON") : qsTr("OFF")
            caption: page.paintOn
                     ? "Filaments on the Line"
                     : "Off — the Line is still ice chrome"
            selected: page.paintOn
            interactive: true
            onActivated: SettingsStore.setValue("swirl_enabled", !page.paintOn)
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                // 13q19 greps `key: "swirl_motion"` — the stones write that key.
                property string key: "swirl_motion"
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("ALWAYS")
                caption: qsTr("Motion even at rest")
                selected: page.motion === "ambient"
                interactive: true
                onActivated: SettingsStore.setValue("swirl_motion", "ambient")
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("ON HOVER")
                caption: qsTr("Only when the pointer is over the Line")
                selected: page.motion === "interactive"
                interactive: true
                onActivated: SettingsStore.setValue("swirl_motion", "interactive")
            }
        }

        SetIceFace {
            compact: true
            kicker: qsTr("FOLLOW MUSIC")
            reading: page.musicOn ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Beat from the playing sink — window rims and filaments")
            selected: page.musicOn
            interactive: true
            onActivated: SettingsStore.setValue("swirl_music", !page.musicOn)
        }

        // TRK-3711 · THE MUSIC VISUALISER. Owner 2026-09-01, having seen it:
        // "yes it will need its own setting."
        //
        // Directly under FOLLOW MUSIC and INDENTED BY ITS DEPENDENCE, not by
        // a Layout margin: `interactive` follows `musicOn`, so with the
        // parent off this stone cannot be pressed and its caption says why.
        // `_tokens.edges.state.disabled._rule` — "a control that cannot be
        // operated has no state to report" — is exactly this case, and
        // SetIceFace already honours it.
        SetIceFace {
            property string key: "bar_spectrum"
            compact: true
            kicker: qsTr("MUSIC VISUALISER")
            reading: page.musicOn ? (page.spectrumOn ? qsTr("ON") : qsTr("OFF"))
                                  : qsTr("UNAVAILABLE")
            caption: page.musicOn
                     ? qsTr("The bar turns over into a full-width spectrum while audio is playing")
                     : qsTr("Needs FOLLOW MUSIC — nothing is listening to the sink")
            selected: page.musicOn && page.spectrumOn
            interactive: page.musicOn
            onActivated: SettingsStore.setValue("bar_spectrum", !page.spectrumOn)
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                // Writer for Prefs.swirlMode. 13q19 greps motion, forbids
                // swirl_layer / value magma, and forbids a pointer-trail picker.
                property string key: "swirl_mode"
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("PAINT")
                caption: qsTr("Shipped — ice and purple filaments")
                selected: page.swirlMode === "paint"
                interactive: true
                onActivated: SettingsStore.setValue("swirl_mode", "paint")
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("BLACK SHADOW")
                caption: qsTr("Filaments go black and block a faint glow")
                selected: page.swirlMode === "shadow"
                        || page.swirlMode === "shadow-rendered"
                interactive: true
                onActivated: SettingsStore.setValue("swirl_mode", "shadow")
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("DIMMER")
                caption: qsTr("Same look, a little darker")
                selected: page.swirlMode === "shadow-dim"
                interactive: true
                onActivated: SettingsStore.setValue("swirl_mode", "shadow-dim")
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("DARKEST")
                caption: qsTr("The lowest of the four rungs")
                selected: page.swirlMode === "shadow-darkest"
                interactive: true
                onActivated: SettingsStore.setValue("swirl_mode", "shadow-darkest")
            }
        }

        // Strength, as three named stops for the same reason DRIFT/CALM/
        // LIVELY are stops and not a slider: the honest answer to "what
        // number is right" is a feel, not a figure. The GTK twin's slider
        // runs 0.40-1.60 (nyxus_settings.py:4384); these three sit inside
        // that range so a value set in either app reads back sensibly in
        // the other. Bands, not equality, so a slider-set 0.75 still lights
        // a stone instead of leaving all three dark.
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                // 13q19 greps `key:` on the writers it polices; this key is
                // not one it forbids (that list is swirl_layer and the
                // retired pointer-trail picker).
                property string key: "swirl_intensity"
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                enabled: page.paintOn
                kicker: qsTr("SOFT")
                caption: qsTr("Least paint per stroke")
                selected: page.paintStrength < 0.80
                interactive: true
                onActivated: SettingsStore.setValue("swirl_intensity", 0.60)
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                enabled: page.paintOn
                kicker: qsTr("SHIPPED")
                caption: qsTr("The strength the Line is tuned at")
                selected: page.paintStrength >= 0.80 && page.paintStrength < 1.20
                interactive: true
                onActivated: SettingsStore.setValue("swirl_intensity", 1.0)
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                enabled: page.paintOn
                kicker: qsTr("BOLD")
                caption: qsTr("Most paint — the dye reads heavier")
                selected: page.paintStrength >= 1.20
                interactive: true
                onActivated: SettingsStore.setValue("swirl_intensity", 1.40)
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
        note: qsTr("Toggles, switches and buttons can carry the same living paint the Line does. It is the same solver and the same colours, just a lot smaller. Big controls hold the picture well; a narrow switch track cannot fit a filament with dark either side of it, so if the small ones read as a smudge, this is the switch that turns them off.")

        SetIceFace {
            kicker: qsTr("PAINT IN CONTROLS")
            reading: page.controlPaint ? qsTr("ON") : qsTr("OFF")
            caption: page.controlPaint
                     ? qsTr("Toggles and buttons carry the paint")
                     : qsTr("Off — controls are chrome only, the Line is unchanged")
            selected: page.controlPaint
            interactive: true
            onActivated: SettingsStore.setValue("swirl_controls", !page.controlPaint)
        }

        // Speed, as three named stops rather than a slider. A slider invites
        // the question "what number is right", and the answer is a feel; the
        // stops are the three feels that are actually different at this size.
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                property string key: "swirl_control_speed"
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                enabled: page.controlPaint
                kicker: qsTr("DRIFT")
                caption: qsTr("Slowest — barely moves at rest")
                selected: page.controlSpeed < 0.42
                interactive: true
                onActivated: SettingsStore.setValue("swirl_control_speed", 0.30)
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                enabled: page.controlPaint
                kicker: qsTr("CALM")
                caption: qsTr("Shipped — the Line's pace at this size")
                selected: page.controlSpeed >= 0.42 && page.controlSpeed < 0.78
                interactive: true
                onActivated: SettingsStore.setValue("swirl_control_speed", 0.55)
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                enabled: page.controlPaint
                kicker: qsTr("LIVELY")
                caption: qsTr("Fastest — the Line's own numbers, unscaled")
                selected: page.controlSpeed >= 0.78
                interactive: true
                onActivated: SettingsStore.setValue("swirl_control_speed", 1.0)
            }
        }
    }

    SetCard {
        heading: qsTr("Now playing")
        tone: page.tone
        note: qsTr("When anything is playing (YouTube Music, Nyxus Media, a browser) a player card sits above the bar. The chevron docks it into the right of the bar, the same slot a notice uses. Click that line to raise the card. The clock stays the clock. Opening Media is a separate app.")

        SetIceFace {
            kicker: qsTr("CARD ON THE BAR")
            reading: page.mediaPop ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Player card above the Line while something is playing")
            selected: page.mediaPop
            interactive: true
            onActivated: SettingsStore.setValue("media_bar_pop", !page.mediaPop)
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

    // TRK-1261 — every key this page writes, and ONLY this page's keys:
    // `sky_mode` and `launcher_style` left with their pickers (TRK-3424/25).
    SetResetRow {
        what: qsTr("Appearance")
        keys: ["swirl_enabled", "swirl_motion", "swirl_music", "swirl_mode",
               "swirl_intensity", "bar_spectrum",
               "swirl_controls", "swirl_control_speed",
               "media_bar_pop"]
    }
}
