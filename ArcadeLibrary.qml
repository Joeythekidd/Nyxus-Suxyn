pragma Singleton
// Nyxus Suxyn — the arcade library, read once and shared.
//
// Pulled out of ArcadeWheel.qml when the rack layout arrived (TRK-4219). Two
// surfaces now draw the same machines -- the wheel and ArcadeRack -- and a
// scan is not cheap: it walks an sshfs mount and MAME alone is ~7,000
// directory entries. Two copies of this would mean two scans, two answers,
// and eventually two different game counts on screen depending on which
// page you were looking at.
//
// Everything here is data and identity. Nothing here draws. Selection state
// deliberately stays in the view, because two surfaces can legitimately be
// sitting on different machines at the same time.
import Quickshell
import Quickshell.Io
import QtQuick

QtObject {
    id: lib

    property var systems: []
    property bool loaded: false
    property string error: ""

    // ── neon, by machine ────────────────────────────────────────────────
    // The owner's own numbers, from the creative brief in
    // ~/Projects/blast-from-the-past-web (attached_assets, "Creative
    // Direction — Exciting / Character / Per-System"): every console is its
    // own world, told apart by its own accent.
    //
    // Two are lifted off that table rather than copied: PSX is specified
    // "Sony blue #003791" and PS2 "#00439C", which are correct for a logo on
    // white and unreadable as a glowing rim on a #0A0018 field -- measured
    // 1.9:1 against the background, under the 3:1 a large-text rim needs.
    // Both are lightened along the same hue until they carry. Every other
    // value is the brief's.
    readonly property var neon: ({
        "nes":          ContentPalette.redNeon4,
        "snes":         ContentPalette.indigo,
        "genesis":      ContentPalette.blueNeon1,
        "n64":          ContentPalette.tealDeep,
        "gb":           ContentPalette.limeDusty,
        "gbc":          ContentPalette.violetLight2,
        "gba":          ContentPalette.blueLight,
        "mastersystem": ContentPalette.redNeon1,
        "gamegear":     ContentPalette.cyanNeon2,
        "ps1":          ContentPalette.blue2,
        "ps2":          ContentPalette.blue1,
        "arcade":       ContentPalette.yellowNeon2,
        "atari2600":    ContentPalette.orangeNeon2,
        "tg16":         ContentPalette.amberNeon2,
        "32x":          ContentPalette.redNeon3
    })

    // A second, darker tone per machine so a sign can be a lit panel with a
    // gradient instead of one flat colour. Derived, not authored, so a new
    // machine only ever needs its one accent above.
    function deepFor(id) {
        var c = lib.inkFor(id)
        return Qt.darker(c, 2.4)
    }

    // TRK-4218: the per-machine neon above stays the owner's Blast brief, but
    // the room chrome was a fixed ICE/violet shell around it. ICE keeps the
    // exact shipped sweep; MAGMA borrows only ruled Theme stops, including
    // magmaEmber unchanged, so the arcade becomes ember without inventing a
    // third palette.
    readonly property color bgBase: Theme.lookMagma ? Theme.void_ : ContentPalette.violetNight16
    readonly property color fallbackInk: Theme.lookMagma ? Theme.magmaEmber : ContentPalette.magentaNeon2
    readonly property var titleSweep: Theme.lookMagma ? [
        Theme.magmaEmber, Theme.magmaGold, Theme.goldGlow,
        Theme.paintLayers.magma[0], Theme.paintLayers.magma[5],
        Theme.skyFilament
    ] : [
        ContentPalette.pinkNeon, ContentPalette.violetNeon4, ContentPalette.blueNeon2, ContentPalette.greenNeon, ContentPalette.yellowNeon1, ContentPalette.red
    ]

    readonly property int totalGames: {
        var n = 0
        for (var i = 0; i < lib.systems.length; i++)
            n += Number(lib.systems[i].count) || 0
        return n
    }

    // Per-system scenery, from the owner's own Blast theme pack. Resolved
    // through Quickshell.env("HOME") rather than a literal /home/<user> path --
    // TRK-4121 caught exactly that hardcoded path in Floor3D, and a missing
    // Image source is not an error, so the failure would be silent scenery
    // that simply never appears on any other machine.
    readonly property string artRoot:
        "file://" + (Quickshell.env("HOME") || "")
        + "/.emulationstation/themes/blast-from-the-past/systems/"

    readonly property string sfxRoot:
        "file://" + (Quickshell.env("HOME") || "")
        + "/.emulationstation/themes/blast-from-the-past/sounds/"

    // Our ids are not the theme pack's folder names everywhere.
    function packName(id) {
        var map = {
            "ps1": "psx", "32x": "sega32x", "arcade": "mame",
            "tg16": "tg16"
        }
        return map[id] || id
    }

    function sceneFor(id) {
        return lib.artRoot + lib.packName(id) + "/bg.jpg"
    }

    // Only arcade/fbneo/mame carry a poster in the pack, so this is allowed
    // to come back empty and callers must cope rather than show a gap.
    function posterFor(id) {
        return lib.artRoot + lib.packName(id) + "/poster.png"
    }

    function inkFor(id) {
        return lib.neon[id] || lib.fallbackInk
    }

    // ── sign typography ─────────────────────────────────────────────────
    // Six signs in one typeface, differing only in hue, is a colour picker,
    // not a rack. In the owner's reference every sign is its own object --
    // different lettering, different weight, different era. These are all
    // OFL faces in ~/.local/share/fonts/retro, chosen to match the machine:
    // blocky signage for the cartridge consoles, heavy condensed for Sega's
    // attitude, wide technical letterforms for the CD and 32-bit era.
    //
    // `k` scales the type: Anton and Bungee sit very differently on the same
    // pixelSize, and without this the Genesis sign towered over the NES one.
    readonly property var signStyle: ({
        "nes":          { f: "Bungee",    s: 3, k: 0.84, i: false },
        "snes":         { f: "Righteous", s: 5, k: 1.00, i: false },
        "genesis":      { f: "Anton",     s: 4, k: 1.06, i: true  },
        "32x":          { f: "Anton",     s: 4, k: 1.02, i: true  },
        "mastersystem": { f: "Anton",     s: 3, k: 0.94, i: false },
        "gamegear":     { f: "Anton",     s: 3, k: 0.94, i: false },
        "n64":          { f: "Righteous", s: 6, k: 1.00, i: false },
        "ps1":          { f: "Orbitron",  s: 8, k: 0.86, i: false },
        "ps2":          { f: "Orbitron",  s: 9, k: 0.86, i: false },
        "gb":           { f: "Righteous", s: 5, k: 0.98, i: false },
        "gbc":          { f: "Righteous", s: 5, k: 0.98, i: false },
        "gba":          { f: "Righteous", s: 5, k: 0.98, i: false },
        "atari2600":    { f: "Audiowide", s: 5, k: 0.84, i: false },
        "tg16":         { f: "Audiowide", s: 5, k: 0.84, i: false },
        "arcade":       { f: "Bungee",    s: 4, k: 0.84, i: false }
    })

    function styleFor(id) {
        return lib.signStyle[id]
               || ({ f: "Righteous", s: 5, k: 1.0, i: false })
    }

    // Original controller silhouettes, tools/gen-controller-art.py. Drawn
    // here rather than sourced: the theme pack ships no controller art at
    // all, and the owner's own brief rules out ripped vendor assets as
    // "cheap + copyright messy if shared publicly".
    function padFor(id) {
        return Qt.resolvedUrl("floor-art/controllers/" + id + ".svg")
    }

    // Original stingers, tools/gen-system-stingers.py. Real console boot
    // jingles are copyrighted and are not an option; the pack cannot help
    // either, its music/menu/ is empty.
    function stingerFor(id) {
        return Qt.resolvedUrl("audio/" + id + ".wav")
    }

    function artFor(id) {
        var map = {
            "nes": "nes.png", "snes": "snes.png", "genesis": "genesis.png",
            "n64": "n64.png", "gb": "gb.png", "gbc": "gbc.png",
            "gba": "gba.png", "mastersystem": "mastersystem.png",
            "gamegear": "gamegear.png", "ps1": "psx.png", "ps2": "ps2.png",
            "arcade": "mame.png", "atari2600": "atari2600.png",
            "tg16": "pcengine.png", "32x": "genesis.png"
        }
        return Qt.resolvedUrl("floor-art/" + (map[id] || "arcade.png"))
    }

    function ioPath() {
        var u = String(Qt.resolvedUrl("arcade-io.py"))
        return u.indexOf("file://") === 0 ? u.slice(7) : u
    }

    // What a card or sign should say under the name. A scan that ran out of
    // budget is not an empty cabinet, and saying "EMPTY" for it is a lie the
    // owner would have to go and disprove by hand -- MAME read EMPTY here
    // while holding 7,174 games, purely because 7,000 entries over sshfs
    // took longer than the budget.
    function subtitleFor(s) {
        if (!s)
            return ""
        var c = Number(s.count) || 0
        if (c > 0)
            return String(c).replace(/\B(?=(\d{3})+(?!\d))/g, ",") + " GAMES"
        if ((Number(s.shelves) || 0) > 0)
            return "SET NOT UNPACKED"
        if (s.truncated)
            return "STILL COUNTING…"
        return "EMPTY"
    }

    function reload() {
        scanner.running = true
    }

    // Paint from the last good scan, then correct it.
    //
    // A cold scan over the sshfs mount has been measured at over 75 seconds.
    // Sitting on "READING THE LIBRARY…" for a minute and a quarter with an
    // empty cabinet on screen is the single worst thing this front-end did,
    // and it is entirely avoidable: the counts barely move between runs.
    property Process cached: Process {
        id: cached
        command: ["python3", lib.ioPath(), "cached"]
        stdout: StdioCollector {
            onStreamFinished: {
                // A real scan that finished first always wins. Otherwise a
                // slow cache read could stomp fresh, correct numbers with
                // stale ones.
                if (lib.loaded)
                    return
                try {
                    var d = JSON.parse(String(this.text || ""))
                    if (d.ok && (d.systems || []).length > 0) {
                        lib.systems = d.systems
                        lib.stale = true
                    }
                } catch (e) {
                    // A missing or corrupt cache is not an error worth
                    // showing; the real scan is already on its way.
                }
            }
        }
    }

    // True while the numbers on screen came from the cache and the real scan
    // has not landed yet. The UI is expected to say so rather than present
    // stale counts as current.
    property bool stale: false

    property Process scanner: Process {
        id: scanner
        command: ["python3", lib.ioPath(), "systems"]
        stdout: StdioCollector {
            onStreamFinished: {
                var out = String(this.text || "").trim()
                if (!out) {
                    lib.error = "no answer from the library"
                    lib.loaded = true
                    return
                }
                try {
                    var d = JSON.parse(out)
                    lib.systems = d.systems || []
                    lib.error = d.ok ? "" : String(d.error || "scan failed")
                } catch (e) {
                    lib.error = "unreadable library answer"
                }
                lib.stale = false
                lib.loaded = true
            }
        }
    }

    Component.onCompleted: {
        cached.running = true
        lib.reload()
    }
}
