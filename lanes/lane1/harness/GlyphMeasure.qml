// GlyphMeasure - HARNESS ONLY (lane 1). Known glyphs at known places on a flat Theme.surfaceBase
// ground, for tools/measure-glyphs.py: line weight per tier (a horizontal "minus" stroke), glyph
// extent, ring width, ink colour, and whether sourceSize must carry the dpr (variant B draws the
// same SVG with sourceSize = size, as MenuCard does).
import QtQuick
import "SetIcons.js" as SetIcons

PreviewKit {
    id: kit
    name: "GlyphMeasure"
    Rectangle { x: 0; y: 0; width: kit.sceneW; height: kit.sceneH; color: Theme.surfaceBase }
    // A: SetGlyph, every tier
    readonly property var probes: [
        { id: "minus16",  n: "minus", s: 16, x: 100, y: 100 },
        { id: "minus20",  n: "minus", s: 20, x: 160, y: 100 },
        { id: "minus22",  n: "minus", s: 22, x: 220, y: 100 },
        { id: "minus32",  n: "minus", s: 32, x: 280, y: 100 },
        { id: "minus48",  n: "minus", s: 48, x: 360, y: 100 },
        { id: "add16",    n: "list-add-symbolic", s: 16, x: 460, y: 100 },
        { id: "add20",    n: "list-add-symbolic", s: 20, x: 520, y: 100 },
        { id: "plus16",   n: "plus", s: 16, x: 580, y: 100 },
        { id: "home16",   n: "home", s: 16, x: 640, y: 100 },
        { id: "home32",   n: "home", s: 32, x: 700, y: 100 },
        { id: "gear32",   n: "gear", s: 32, x: 780, y: 100 },
        { id: "mic16",    n: "mic", s: 16, x: 860, y: 100 },
        { id: "wifi16",   n: "wifi", s: 16, x: 920, y: 100 },
        { id: "folder16", n: "folder", s: 16, x: 980, y: 100 },
        { id: "docs16",   n: "folder-documents-symbolic", s: 16, x: 1040, y: 100 }
    ]
    Repeater {
        model: kit.probes.length
        delegate: SetGlyph {
            readonly property var p: kit.probes[index]
            x: p.x; y: p.y; name: p.n; size: p.s
            Component.onCompleted: console.log("PV-PROBE A " + p.id + " " + p.x + " " + p.y + " " + p.s)
        }
    }
    // B: the same small SVGs with sourceSize = size (no dpr), the way MenuCard loads them
    Image { x: 100; y: 200; width: 16; height: 16; source: SetIcons.glyphSmUrl("minus", String(Theme.textBase), Theme.aGlyphFaint)
        sourceSize: Qt.size(16, 16); smooth: true
        Component.onCompleted: console.log("PV-PROBE B minus16 100 200 16") }
    Image { x: 160; y: 200; width: 16; height: 16; source: SetIcons.glyphSmUrl("home", String(Theme.textBase), Theme.aGlyphFaint)
        sourceSize: Qt.size(16, 16); smooth: true
        Component.onCompleted: console.log("PV-PROBE B home16 160 200 16") }
    // C: SetDisc for the same names (the Settings rows' path) - must equal A
    SetDisc { x: 280; y: 300; glyph: "minus"; size: 32; Component.onCompleted: console.log("PV-PROBE C minus32 280 300 32") }
    SetDisc { x: 700; y: 300; glyph: "home"; size: 32; Component.onCompleted: console.log("PV-PROBE C home32 700 300 32") }
    SetDisc { x: 640; y: 300; glyph: "home"; size: 16; Component.onCompleted: console.log("PV-PROBE C home16 640 300 16") }
    Timer { interval: 1500; running: true; onTriggered: console.log("PV-TOKEN textBase " + Theme.textBase + " surfaceBase " + Theme.surfaceBase
        + " tealGlow " + Theme.tealGlow + " plum " + Theme.plum + " look " + (Theme.lookMagma ? "magma" : "ice")) }
}
