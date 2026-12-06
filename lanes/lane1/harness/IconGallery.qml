// IconGallery - HARNESS ONLY (lane 1). Every icon name the flyout, the widget column and the Start
// loaded as a Papirus / Adwaita FILE, beside what SetGlyph draws for it:
//   [before 16: the file, tinted the way FlyCard tints it] [SetGlyph 16] [SetGlyph 20] [SetGlyph 32 disc]  name
// On a flat Theme.surfaceBase ground so the measurement script reads clean pixels.
// PV-CELL lines give each cell's logical position for tools/measure-icons.py.
import QtQuick
import "iconlist.js" as IL
import "SetIcons.js" as SetIcons

PreviewKit {
    id: kit
    name: "IconGallery - before (file) | SetGlyph 16 | 20 | 32 disc"
    readonly property int cols: 6
    readonly property int cw: 262
    readonly property int ch: 42
    readonly property int x0: 14
    readonly property int y0: 40
    Rectangle { x: 0; y: 0; width: kit.sceneW; height: kit.sceneH; color: Theme.surfaceBase }
    Text {
        renderType: Theme.textCrisp
        x: kit.x0; y: 12; color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
        text: "before = the file the surface loads today (tinted Theme.textBase)   |   after = SetGlyph { name; size } at 16, 20 and 32 (disc)"
    }
    Repeater {
        model: IL.LIST.length
        delegate: Item {
            id: cell
            readonly property var it: IL.LIST[index]
            x: kit.x0 + (index % kit.cols) * kit.cw
            y: kit.y0 + Math.floor(index / kit.cols) * kit.ch
            width: kit.cw; height: kit.ch
            Component.onCompleted: console.log("PV-CELL " + it.n + " " + x + " " + y)
            Item {
                id: before
                x: 6; y: 13; width: 16; height: 16
                Image { id: bIm; anchors.fill: parent; visible: false; source: "file:///usr/share/icons/" + cell.it.f + ".svg"
                    sourceSize: Qt.size(32, 32); smooth: true; mipmap: false }
                ShaderEffect { anchors.fill: parent; property variant src: bIm; property color tint: Theme.textBase
                    fragmentShader: Qt.resolvedUrl("shaders/icontint.frag.qsb") }
            }
            SetGlyph { x: 34; y: 13; name: cell.it.n; size: 16 }
            SetGlyph { x: 60; y: 11; name: cell.it.n; size: 20 }
            SetGlyph { x: 90; y: 5; name: cell.it.n; size: 32 }
            Text { renderType: Theme.textCrisp; x: 130; y: 6; width: kit.cw - 134; elide: Text.ElideRight
                text: cell.it.n; color: Theme.textBase; font.family: Theme.fUi; font.pixelSize: Theme.tLabel }
            Text { renderType: Theme.textCrisp; x: 130; y: 22; width: kit.cw - 134; elide: Text.ElideRight
                textFormat: Text.PlainText
                text: "-> " + (SetIcons.resolve(cell.it.n).drawn || SetIcons.resolve(cell.it.n).glyph) + "  [" + cell.it.g + "]"
                color: SetIcons.resolve(cell.it.n).known ? Theme.textMuted : Theme.danger
                font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
        }
    }
    Timer { interval: 1500; running: true; onTriggered: {
        console.log("PV-TOKEN textBase " + Theme.textBase + " surfaceBase " + Theme.surfaceBase + " tealGlow " + Theme.tealGlow
                    + " plum " + Theme.plum + " look " + (Theme.lookMagma ? "magma" : "ice") + " dpr " + Screen.devicePixelRatio);
        var bad = [];
        for (var i = 0; i < IL.LIST.length; i++) if (!SetIcons.resolve(IL.LIST[i].n).known) bad.push(IL.LIST[i].n);
        console.log("PV-TEST " + (bad.length === 0 ? "PASS" : "FAIL") + " every legacy name resolves to a house drawing (" + IL.LIST.length + " names), unknown: " + bad.join(","));
    } }
}
