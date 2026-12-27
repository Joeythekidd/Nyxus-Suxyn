pragma ComponentBehavior: Bound
// Nyxus Suxyn — the reflection under ONE bar tile (a launcher tile or the NYXUS Start button).
// [barrefl2-1206] Every tile on the bar carries this: the same Reflection.qml recipe, ONE constant gain
// (`gain`, the value the wordmark's fall always used) and ONE constant tint, so every fall is the same
// brightness. Content is a COPY of the tile (the IconChip plate + glyph or label) because a shader cannot draw
// inside Reflection's hidden capture.
// 2026-12-23 (T-0133): a tile that shows nyxus-4k art (MatteTile, by LookIcons.own) is mirrored as that same file at the same
// size and place (LookIcons.fit), with no chip plate behind it. Any other tile's fall is what it was.
// Round 2, the same day. The tile above can change its picture while the shell runs (a theme file that is missing or will
// not load is found out a moment after the start), and the fall must follow it:
//   - every picture in here is switched by OPACITY, never by `visible`: inside Reflection's hidden capture a node that
//     turns visible later is not drawn, which left the fall empty in exactly those cases;
//   - a house app whose nyxus-4k file is not there is drawn by the tile as its own template plate (MatteTile, LookIcons.plateSvg):
//     the fall draws that same plate;
//   - an app with an icon name that no theme draws is a letter on the tile: the fall shows that letter (it showed the grid sign).
// On the Magma look the fall is what it was before T-0133, node for node (`asWas`): the chip plate and the app's art keep
// their `visible` switches, so a Magma fall shows exactly what it showed, an art that is found late included (that fall
// stays empty there, as it was). Only the letter above is new on Magma.
import QtQuick
import "MatteGlyphs.js" as MG

Reflection {
    id: f
    property color tone: rule.icon !== "" ? rule.tone : Qt.color(Theme.lookLayer[0])   // the chip top rule accent (same rule as IconChip)
    AppIconRule { id: rule; icon: f.icon }
    // T-0133: the tile above shows the nyxus-4k file (same question, same answer as MatteTile)
    readonly property string own4k: f.icon === "" || rule.dead ? "" : LookIcons.ownTile(f.icon)
    readonly property bool is4k: f.own4k !== ""
    readonly property rect fit4k: f.is4k ? LookIcons.fit(f.own4k, f.tileH) : Qt.rect(0, 0, f.tileW, f.tileH)
    // the tile's own template plate (the same test and the same SVG as MatteTile): a house app that is not shown as nyxus-4k art
    readonly property var etchArt: f.is4k || Theme.lookMagma || !LookIcons.houseApp(f.icon) ? undefined : MG.glyphs[f.icon]
    readonly property string etch: f.etchArt === undefined ? ""
        : LookIcons.plateSvg(Theme.matteHues[f.etchArt[0]][0], Theme.matteHues[f.etchArt[0]][1], LookIcons.inked(f.etchArt[1], false), false)
    readonly property bool whole: f.is4k || f.etch !== ""      // the picture carries its own plate: nothing of the chip is drawn
    // T-0185: the tile above is a bare sign or a bare logo (MatteTile `bare`, the same questions): the fall is that, no plate
    property bool bare: false
    readonly property string bareName: f.bare && f.is4k ? LookIcons.appName(f.icon) : ""
    readonly property bool isBare: f.bareName !== ""
    readonly property bool bareLogo: f.bare && !f.asWas && !f.whole && rule.src !== "" && !rule.ownPlate
    readonly property rect fitBare: f.isBare ? LookIcons.bareFit(f.own4k, f.tileH) : Qt.rect(0, 0, f.tileH, f.tileH)
    readonly property bool asWas: Theme.lookMagma              // Magma: the plate and the art below switch as they did before T-0133
    property real tileW: 40
    property real tileH: 40
    property string icon: ""            // launcher tile: the app's icon name, drawn by the Start rule (AppIconRule)
    property string glyphUrl: ""        // launcher tile with NO icon: the etch glyph
    property string name: ""            // the initial fallback
    property string label: ""           // Start button: the wordmark
    property real mark: -1              // Start button: the drawn mark, at this much light (StartMark.p); -1 = none
    property font labelFont
    property color labelColor: Theme.keepTextValue
    property bool hot: false            // hover: same lift + scale the tile makes
    property real lift: hot ? 3 : 0
    property real grow: hot ? 1.08 : 1.0

    width: tileW
    height: tileH
    gain: 1.35
    transform: Scale {
        origin.x: f.tileW / 2
        origin.y: 0
        xScale: f.grow
        yScale: f.grow
    }
    // the IconChip plate, as plain nodes (Rectangle, not CutRectFine/shadow: a shader cannot draw inside the capture)
    // T-0185: the plates above (Start's button, a letter tile) are the matte neutral dark, and their fall was still the
    // coloured chip (a blue-violet ground, ring and bloom under the bar). The fall is the matte plate's tokens now; Magma
    // keeps the chip's (`asWas`).
    Rectangle {
        // not under art that carries its own plate: the nyxus-* art, the nyxus-4k art, the template plate. By opacity,
        // not `visible`: inside the hidden capture a node that turns visible later is not drawn (measured 2026-12-23:
        // the fall went empty when a tile's art changed while running). Magma keeps the old switch (see the head).
        visible: !f.asWas || !rule.ownPlate
        opacity: f.asWas || !(f.whole || rule.ownPlate || f.bareLogo) ? 1 : 0
        anchors.fill: parent
        radius: Math.round(f.tileH * Theme.chipRadiusK)
        gradient: Gradient {
            GradientStop { position: 0.0; color: f.asWas ? Theme.chipGroundTop : Theme.chipMiGroundTop }
            GradientStop { position: 1.0; color: f.asWas ? Theme.chipGroundFoot : Theme.chipMiGroundFoot }
        }
        border.width: 1
        border.color: f.asWas ? Theme.chipRing : Theme.chipMiRing
        Rectangle {   // the top bloom, as a plain vertical fade (a shader cannot draw inside the capture)
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
            height: parent.height * 0.6
            radius: parent.radius
            gradient: Gradient {
                GradientStop { position: 0.0; color: f.asWas ? Theme.chipBloom : Theme.chipMiBloom }
                GradientStop { position: 1.0; color: Theme.soften(f.asWas ? Theme.chipBloom : Theme.chipMiBloom, 0) }
            }
        }
        Rectangle {   // the fine top highlight
            x: Math.round(f.tileW * Theme.chipArcInsetK); y: Math.round(f.tileH * Theme.chipArcYK)
            width: parent.width - 2 * x; height: Math.max(1, Math.round(f.tileH * Theme.chipArcWK))
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: f.asWas ? Theme.chipArcA : Theme.chipMiArcA }
                GradientStop { position: 1.0; color: f.asWas ? Theme.chipArcB : Theme.chipMiArcB }
            }
        }
    }
    Image {   // T-0133: the nyxus-4k art, the tile's own file at the tile's own size (one decoded picture for both)
        opacity: f.is4k && !f.isBare ? 1 : 0      // never `visible` (see the plate above); with no source it draws nothing
        x: (f.tileW - f.tileH) / 2 + f.fit4k.x; y: f.fit4k.y; width: f.fit4k.width; height: f.fit4k.height
        source: f.own4k
        sourceSize: Qt.size(Math.round(f.fit4k.width * Theme.dpr), Math.round(f.fit4k.height * Theme.dpr))
        smooth: true
        onStatusChanged: if (status === Image.Error) rule.dead = true
    }
    Image {   // T-0185: the bare sign, the tile's own picture at the tile's own size and place
        opacity: f.isBare ? 1 : 0
        x: (f.tileW - f.tileH) / 2 + f.fitBare.x; y: f.fitBare.y; width: f.fitBare.width; height: f.fitBare.height
        source: f.isBare ? LookIcons.appThing(f.bareName, f.hot) : ""
        sourceSize: Qt.size(Math.round(f.fitBare.width * Theme.dpr), Math.round(f.fitBare.height * Theme.dpr))
        smooth: true
    }
    Image {   // T-0133: the tile's template plate, when the tile draws that (the same SVG at the same size)
        opacity: f.etch !== "" ? 1 : 0
        x: (f.tileW - f.tileH) / 2; width: f.tileH; height: f.tileH
        source: f.etch !== "" ? "data:image/svg+xml;utf8," + encodeURIComponent(f.etch) : ""
        sourceSize: Qt.size(Math.round(f.tileH * Theme.dpr), Math.round(f.tileH * Theme.dpr))
        fillMode: Image.PreserveAspectFit; smooth: true
    }
    Image {   // the app's art, as IconChip draws it (same size rule, same logo strength)
        anchors.centerIn: parent
        readonly property real px: rule.ownPlate ? f.tileH : (f.tileH >= Theme.s10 ? Theme.s7 : Theme.s6)
        width: px; height: px
        source: f.whole ? "" : rule.src      // T-0133: one of the two Images above draws it then
        visible: !f.asWas || rule.src !== ""
        opacity: !f.asWas && (f.whole || rule.src === "") ? 0 : rule.ownPlate ? 1 : Theme.aLogo
        layer.enabled: Theme.whiteIcons && !rule.ownPlate; layer.effect: IconWhiten {}
        sourceSize: Qt.size(Math.round(px * 2), Math.round(px * 2))
        fillMode: Image.PreserveAspectFit; smooth: true
        onStatusChanged: if (status === Image.Error) rule.dead = true
    }
    Text {   // the app's initial: an icon is named but no theme draws it, or its file will not load (the tile's letter plate)
        readonly property bool on: f.icon !== "" && rule.src === "" && !f.whole
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: f.name.charAt(0).toUpperCase()
        color: Theme.lookMagma ? Qt.color(Theme.lookLayer[5]) : Theme.mbW      // white (T-0183)
        opacity: on ? Theme.aLogo : 0
        font.family: Theme.fUi; font.weight: Font.DemiBold
        font.pixelSize: f.tileH >= Theme.s10 ? Theme.tHead : Theme.tBody
        renderType: Theme.textCrisp
    }
    Image {   // a tile with no icon name: the house glyph, as the etch image
        opacity: f.icon === "" && f.glyphUrl !== "" ? 1 : 0
        anchors.centerIn: parent
        width: Math.round(f.tileH * 0.62); height: width
        sourceSize: Qt.size(Math.round(width * 4), Math.round(width * 4))
        smooth: true; mipmap: true
        source: f.glyphUrl
    }
    StartMark { visible: f.mark >= 0; anchors.fill: parent; p: Math.max(0, f.mark) }
    Text {
        visible: f.label !== ""
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        anchors.centerIn: parent
        text: f.label
        font: f.labelFont
        color: f.labelColor
    }
}
