pragma Singleton

// Portable stand-in for the shell's Theme singleton.
//
// The real quickshell/Theme.qml is ~2700 lines and is the authority for every
// surface in the distro; it is NOT duplicated here and its rules are not
// restated. This file exists only so the media components can resolve the
// handful of tokens they actually read when running outside Quickshell.
//
// The look is not hardcoded. NYXUS Settings owns ~/.config/nyxus/settings.json
// and `look_set` there is what decides ice or magma, so this reads the same
// file the shell reads rather than picking a side. It is re-read on a timer,
// so switching the theme repaints this app too instead of requiring a restart.
//
// Values are mirrored from quickshell/Theme.qml. If the palette is re-anchored
// there, these go stale -- which is exactly why this shim is deliberately tiny.

import QtQuick
import QtCore

QtObject {
    id: theme

    property bool lookMagma: false

    // ── the look ─────────────────────────────────────────────────────────
    // ⛔ magmaEmber is marked "never remapped" in quickshell/Theme.qml, so it
    // stays a constant here too. Anything that should follow the look reads
    // `accent`, which mirrors the shell's look-aware `plum` token: ember under
    // MAGMA, plum under ICE. Under MAGMA the two are the same hex, so a magma
    // user sees no change at all.
    readonly property color magmaEmber: "#ff7847"
    // Accent = burnt copper (owner decision 12-04: copper wherever it fits best). It colours highlights,
    // active/selected/progress states ON TOP of the plum layered surfaces, which are separate
    // literals and are not touched. The copper hex lives here and nowhere else.
    readonly property color accent:     lookMagma ? "#ff7847" : "#D96B3C"
    readonly property color accentGlow: lookMagma ? "#ffa07a" : "#E8956B"
    // Text on the dark surfaces, and the text-selection highlight (no toolkit navy).
    readonly property color white:      "#ffffff"
    readonly property color selectionColor: Qt.rgba(accent.r, accent.g, accent.b, 0.55)
    readonly property color selectedTextColor: white
    readonly property color lookSeam:   lookMagma ? "#501f1a" : "#4f7fa6"
    readonly property color elevated:   lookMagma ? "#261c1a" : "#071318"
    readonly property int   r2:         14
    // Look-aware accent under the shell's name for it (MediaViz reads it).
    readonly property color plum:       accent
    // Mirrors quickshell/Theme.qml textCrisp (the 11-27 crisp-text pass).
    readonly property int   textCrisp:  Text.CurveRendering

    readonly property string fUiTitle: {
        const want = ["Inter Display", "Inter", "Segoe UI", "Cantarell"];
        for (const f of want)
            if (Qt.fontFamilies().indexOf(f) !== -1)
                return f;
        return Qt.application.font.family;
    }

    function soften(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a);
    }

    // ── one warm palette, two looks ──────────────────────────────────────
    // The app's surfaces and text were authored as MAGMA tones: near-black
    // browns and warm off-whites. Under ICE that left the whole window a warm
    // brown while the shell around it was cold, which is precisely the
    // mismatch the owner reported. Rather than maintain two hardcoded tables,
    // a magma tone is re-cast onto the ice hue with its lightness and
    // saturation untouched -- so the design keeps its exact contrast, only its
    // temperature moves. Under MAGMA this is the identity function, so a magma
    // user sees no change at all.
    readonly property real iceHue: 197 / 360

    function look(c) {
        if (theme.lookMagma) return c;
        // Colours written as "#rrggbb" arrive here as JS strings, which have
        // no hsl* members -- reading them straight gave undefined and every
        // wrapped surface painted transparent. Coerce to a real color first.
        const col = Qt.darker(c, 1.0);
        const s = col.hslSaturation;
        if (s <= 0.001) return col;         // white and pure greys stay put
        return Qt.hsla(iceHue, s, col.hslLightness, col.a);
    }

    // ── reading the owner's setting ──────────────────────────────────────
    readonly property string settingsPath:
        StandardPaths.writableLocation(StandardPaths.ConfigLocation)
        + "/nyxus/settings.json"

    function reload() {
        // A missing or half-written settings.json must read as "not magma",
        // never as an exception that leaves the whole palette unresolved.
        try {
            const x = new XMLHttpRequest();
            x.open("GET", settingsPath, false);
            x.send(null);
            if (x.status !== 200 && x.status !== 0) return;
            theme.lookMagma = JSON.parse(x.responseText).look_set === "magma";
        } catch (e) {
            // keep whatever is already set
        }
    }

    property Timer _poll: Timer {
        running: true
        interval: 4000
        repeat: true
        triggeredOnStart: true
        onTriggered: theme.reload()
    }
}
