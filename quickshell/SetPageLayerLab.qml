pragma ComponentBehavior: Bound
// Layer lab — one page to look at every swirl dye on widgets, glass, and
// the living paint. Preview only. Glacier stays the house until you tap Wear.
import QtQuick
import QtQuick.Layouts
import Quickshell          // Quickshell.shellDir / env: where the terminal-colours writer is (F-D3-09)
import Quickshell.Io

SetPage {
    id: page
    property var entry: null
    title: qsTr("Layer lab")
    // T-0122: Black from the glass and Rose paint the bar and the widgets themselves (Theme.paintRamp, BarSeam), so a dye
    // worn there is saved and changes nothing on screen. The page says so instead of asking to watch the bar.
    readonly property bool lookOwnsPaint: !Theme.lookMagma && (Theme.mxBleed || Theme.rose)
    blurb: page.lookOwnsPaint
           ? qsTr("The seven shades of the living paint, from black to white with a little dark wine, on a widget and a seam.")
           : qsTr("The same seven shades in different colours. Watch the bar and a widget together. Wear one to try it; Glacier puts the standard colours back.")

    // ── TRK-4161 · which card reads as WORN ─────────────────────────────
    // This was `Prefs.swirlPreview` alone, and on this machine that key sat
    // at "glacier" while look_set sat at "magma" — so the page insisted the
    // house ice dye was being worn while the entire desktop behind it was
    // ember. The keys had drifted apart because, before the fix in wear()
    // above, three of the five Wear buttons moved one without the other.
    //
    // MAGMA overrides the dye in Theme.paintRamp, so when it is on, the
    // worn dye IS magma no matter what the preview key remembers. Deriving
    // it here rather than repairing settings.json means every machine that
    // already drifted comes back into agreement on next launch, without a
    // migration.
    // T-0209: the one look's own seven shades: black to white, with its two wines between. While it is on, this is the only
    // card; the older dyes show again only on a machine that still wears an older look, where one of them is the way home.
    readonly property var ownRamp: [Theme.wineGraph, Theme.sbOnyx, Theme.poolGlass, Theme.wineLine, Theme.hcLine, Theme.mbT1, Theme.mbW]
    readonly property var ownPaint: [Theme.poolGlass, Theme.sbOnyx, Theme.sbOnyx, Theme.poolGlass, Theme.hcLine, Theme.mbT1, Theme.mbW]      // the moving strip lifts its shades: it starts from the deeper wine
    readonly property string wearing: Theme.lookMagma ? "magma" : Prefs.swirlPreview
    // T-0052 (Head #722): the word shown for a dye. The stored ids stay ("magma"); the card for it is headed Ember,
    // and the hero used to print the id itself ("Wearing Magma").
    function dyeName(id) {
        return id === "glacier" ? qsTr("Glacier") : id === "rose" ? qsTr("Rose") : id === "magma" ? qsTr("Ember")
             : id === "violet" ? qsTr("Violet") : id === "wine" ? qsTr("Wine") : id.charAt(0).toUpperCase() + id.slice(1);
    }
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

    // TRK-4219: Layer Lab is the other look_set writer. Keep Ghostty's
    // generated override in step with the same ICE/MAGMA choice this page
    // writes for the shell.
    function writeGhosttyLook(look) {
        ghosttyTheme.command = ["sh", "-c", ghosttyThemeRun, "sh", look, ghosttyDir + "/config"].concat(ghosttyThemeWriters);
        ghosttyTheme.running = false;
        ghosttyTheme.running = true;
    }
    Process { id: ghosttyTheme; onExited: function (code) { page.track(code, qsTr("Could not update the terminal colours to match the look.")); } }

    // rampOf paints the PREVIEW cards — each one captioned with the dye it
    // claims to show. So glacier resolves to paintPaleIce, which is built
    // from iceLayer and never remapped, rather than paintPaleGlacier, which
    // is magma when MAGMA is on. The live-paint strip above deliberately
    // does the opposite and reads Theme.paintRamp (TRK-4161).
    function rampOf(id) {
        if (id === "wine")
            return Theme.paintPaleWine;
        if (id === "rose" || id === "magma" || id === "violet")
            return Theme.paleFromLayer(id);
        return Theme.paintPaleIce;
    }

    // ── TRK-4161 · wearing a dye has to actually put it on ──────────────
    // Owner: "anything clicked on actually works and goes to what it should
    // go to." Two of the three ways to leave this function were broken.
    //
    // Theme.paintRamp opens with `if (lookMagma) return theme.paintEmberGlow;`
    // and never consults Prefs.swirlPreview. Glacier and Magma were fine
    // here because they already moved look_set themselves. Rose, Violet and
    // Wine did not — so wearing one while MAGMA was on wrote the key, lit
    // the card, and left the bar exactly as ember as it was.
    //
    // Those three dyes only exist as pale ICE ladders (paleFromLayer walks
    // the glacier-family stops; paintPaleWine is hand-written ice-side art).
    // There is no MAGMA form of Wine to fall back to. So wearing one means
    // ICE, the same way wearing Magma means MAGMA — stated here rather than
    // left for the ramp to silently ignore.
    function wear(id) {
        SettingsStore.setValue("swirl_preview", id);
        if (id === "magma") {
            SettingsStore.setValue("look_set", "magma");
            page.writeGhosttyLook("magma");
        } else {
            SettingsStore.setValue("look_set", "ice");
            page.writeGhosttyLook("ice");
        }
        if (id !== "glacier")
            SettingsStore.setValue("swirl_mode", "paint");
    }

    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        art: "layers"
        label: qsTr("Ladder")
        icon: "layers"
        status: qsTr("Wearing %1").arg(page.lookOwnsPaint ? qsTr("Black and wine") : page.dyeName(page.wearing))
        level: 0
        live: qsTr("seven shades")
        readouts: [
            { label: qsTr("Dye"), value: page.lookOwnsPaint ? qsTr("Black and wine") : page.dyeName(page.wearing) },
            { label: qsTr("Stops"), value: String(Theme.paintRamp.length) },
            { label: qsTr("Look"), value: Theme.mxBleed && !Theme.lookMagma ? qsTr("Black from the glass") : Theme.lookMagma ? qsTr("Ember") : qsTr("Glacier") }
        ]
    }

    SetCard {
        heading: page.lookOwnsPaint ? qsTr("Living paint") : qsTr("On the bar now")
        tone: page.tone
        note: page.lookOwnsPaint ? qsTr("A sample of the living paint. The bar draws its own.")
              : qsTr("The strip shows the living paint in this colour. Wearing Ember also switches the whole look. Wearing Glacier puts the standard colours back.")

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 96
            radius: Theme.r2
            // BATCH 5 (2026-11-28): the strip rendered blown out, almost all white (yellow on Magma,
            // pale blue on Glacier; audit H). It ran the Swirl at the PANEL preset (exposure 2.05, full
            // dye gain, full opacity) and added that light onto a lit ramp stop, so it saturated. The
            // bar's paint is BarSeam's Swirl, which runs a much quieter display stage (exposure 0.92 on
            // Magma, 1.15 on Glacier, its own dye gain, bloom and curl) at 0.85 / 0.45 opacity over
            // dark glass. The strip now uses BarSeam's colour-branch values (BarSeam.qml, the live
            // seam; occluder off), so "On the bar now" shows what the bar shows.
            color: Theme.voidBase
            border.width: Theme.mxBleed ? 0 : 1
            border.color: Theme.soften(Theme.lookSeam, Theme.aRule)
            clip: true

            // Reads Theme.paintRamp, not rampOf(wearing). This card is headed
            // "On the bar now", and paintRamp is what the bar is painting —
            // rampOf() is what the dye WOULD be if the look allowed it. Under
            // MAGMA those two disagreed, so the one card whose whole job is
            // to show the truth was the one showing a colour that was not on
            // screen anywhere. Same value under ICE, where they agree.
            Swirl {
                anchors.fill: parent
                anchors.margins: 1
                cornerRadius: Theme.r2 - 1
                ramp: page.lookOwnsPaint ? page.ownPaint : Theme.paintRamp
                alwaysAlive: true
                opaque: false
                clip: true
                // BarSeam.qml's values (colour branch), copied, not tuned here
                impulseRadius: Theme.lookMagma ? 0.10 : 0.15
                exposure: Theme.lookMagma ? 0.92 : 1.15
                saturation: 1.22
                sheen: Theme.lookMagma ? 0.35 : 0.18
                bloom: Theme.lookMagma ? 0.80 : 0.45
                injectGain: Theme.lookMagma ? 0.70 : 1.75
                curlAmp: Theme.lookMagma ? 0.64 : 1.55
                decayRate: 0.36
                ambientDye: 0.48
                opacity: Theme.lookMagma ? 0.85 : 0.45
            }
        }
    }

    LayerLabCard {
        visible: page.lookOwnsPaint
        tone: page.tone
        layerId: "own"
        layerLabel: qsTr("Black and wine")
        layerNote: qsTr("The colours of the look")
        ramp: page.ownRamp
        wearing: true
    }
    LayerLabCard {
        visible: !page.lookOwnsPaint
        tone: page.tone
        layerId: "glacier"
        layerLabel: qsTr("Glacier")
        layerNote: qsTr("The standard ice colours")
        ramp: page.rampOf("glacier")
        wearing: page.wearing === "glacier"
        onWearRequested: function (id) { page.wear(id); }
    }
    LayerLabCard {
        visible: !page.lookOwnsPaint
        tone: page.tone
        layerId: "rose"
        layerLabel: qsTr("Rose")
        layerNote: qsTr("Teal into plum · the colour the widgets use")
        ramp: page.rampOf("rose")
        wearing: page.wearing === "rose"
        onWearRequested: function (id) { page.wear(id); }
    }
    LayerLabCard {
        visible: !page.lookOwnsPaint
        tone: page.tone
        layerId: "magma"
        layerLabel: qsTr("Ember")
        layerNote: qsTr("Ember and hot orange")
        ramp: page.rampOf("magma")
        wearing: page.wearing === "magma"
        onWearRequested: function (id) { page.wear(id); }
    }
    LayerLabCard {
        visible: !page.lookOwnsPaint
        tone: page.tone
        layerId: "violet"
        layerLabel: qsTr("Violet")
        layerNote: qsTr("Orchid")
        ramp: page.rampOf("violet")
        wearing: page.wearing === "violet"
        onWearRequested: function (id) { page.wear(id); }
    }
    LayerLabCard {
        visible: !page.lookOwnsPaint
        tone: page.tone
        layerId: "wine"
        layerLabel: qsTr("Wine")
        layerNote: qsTr("Dusty rose")
        ramp: page.rampOf("wine")
        wearing: page.wearing === "wine"
        onWearRequested: function (id) { page.wear(id); }
    }
}
