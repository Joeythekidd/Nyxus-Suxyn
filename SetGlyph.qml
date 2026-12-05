// SetGlyph.qml: THE way to draw a system icon, at any size, on any surface (lane 1, 2026-11-28).
//
//   SetGlyph { name: "wifi"; size: Theme.iconMenu }                       // 16 px glyph, ink
//   SetGlyph { name: "vol-muted"; size: 16; color: Theme.textMuted }      // a muted glyph
//   SetGlyph { name: "folder-documents-symbolic"; size: Theme.iconRow }   // a 32 px disc
//
// GRAMMAR 9d, held here so no caller decides it: at Theme.iconSmallMax (20) and under, the GLYPH
// ALONE (no ground, no ring); above it, the DISC (dark ground, the look's ring, the outline glyph).
// 9b: one family. The drawings are the house set only: the hand-drawn ones (SetDiscArt.js, from
// st-icons and the NYXUS-Dark discs) where a subject has one, otherwise the 88-glyph set (NyxIcons.js)
// and its additions (SetIcons.EXTRA), all rendered as SVG at one stroke weight per tier. No icon
// theme is asked and no file is loaded by path, so nothing from Papirus or Adwaita can appear.
// 9c3: every colour comes from Theme. `color` must be a Theme token (Theme.textBase, textMuted,
// textDim, accent, tealGlow, ok, warn, danger); it is never a literal.
//
// `name` takes: a house glyph ("wifi", "bell", "folder"), an added one ("mic", "sound-off",
// "wifi-2", "headphones"), a drawn one ("go-home", "folder-download-symbolic"), or one of the old
// names the surfaces used for the Papirus / Adwaita files ("vol-high", "dnd", "weather-overcast-symbolic",
// "Downloads"). SetIcons.names() lists them all. An unknown name draws "gear" and says so once in
// the log ("SetGlyph: unknown name"), so a typo shows instead of quietly looking right.
//
// Same name and size give the same pixels as SetDisc (Settings rows) and MenuCard (menus): they use
// the same SetIcons functions.
import QtQuick
import Quickshell
import "SetIcons.js" as SetIcons

Item {
    id: g
    property string name: "gear"
    property int size: Theme.iconMenu
    // the glyph's ink. Theme.textBase is the house ink (the discs' and the menus'); any other token
    // draws the whole glyph in that one colour (a two-tone drawn glyph loses its accent, as a
    // danger row's glyph does in the menus)
    property color color: Theme.textBase
    // the accent stroke of a two-tone drawn glyph (the cyan square of "Open with…") when `color` is the ink
    property color accent: Theme.tealGlow
    implicitWidth: size
    implicitHeight: size
    width: size
    height: size

    // `bare`: stay the glyph alone at any size. A tile that grows on hover draws its 20 px glyph again at
    // 21 px; without this it crossed into the disc tier and came back with a ring and in another colour.
    property bool bare: false
    readonly property bool small: g.bare || g.size <= Theme.iconSmallMax
    readonly property var res: SetIcons.resolve(g.name)
    readonly property bool mono: !Qt.colorEqual(g.color, Theme.textBase)
    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
    // the device pixels the glyph covers: the small tier is drawn again for exactly this size, on the pixel grid
    readonly property int devPx: Math.round(g.size * g.dpr)
    readonly property var pal: SetIcons.pal(Theme.surfaceBase, Theme.voidBase,
                                            Theme.tealGlow, Theme.indigoGlow, Theme.violetGlow, Theme.plumGlow, Theme.plum,
                                            Theme.textBase, Theme.ok, Theme.danger, Theme.warn,
                                            Theme.iconPaletteDot4, Theme.aGlyphFaint, Theme.lookMagma)
    readonly property string src: {
        var r = g.res, c = String(g.color);
        if (g.small) {
            if (r.drawn !== "" && SetIcons.hasSm(r.drawn))
                return g.mono ? SetIcons.smArtUrl(r.drawn, c, c, c, c, c, Theme.aGlyphFaint, undefined, undefined, g.devPx)
                              : SetIcons.smArtUrl(r.drawn, Theme.textBase, g.accent, Theme.ok, Theme.danger, Theme.warn, Theme.aGlyphFaint,
                                                  [Theme.indigoGlow, Theme.violetGlow, Theme.plumGlow, Theme.plum], Theme.iconPaletteDot4, g.devPx);
            return SetIcons.glyphSmUrl(r.glyph, c, Theme.aGlyphFaint, g.devPx);
        }
        if (r.drawn !== "" && SetIcons.hasArt(r.drawn)) return SetIcons.artUrl(r.drawn, g.pal);
        return SetIcons.discUrl(r.glyph, g.pal);
    }
    onResChanged: if (!g.res.known && g.name !== "") console.warn("SetGlyph: unknown name '" + g.name + "', drawn as gear");

    Image {
        anchors.fill: parent
        source: g.src
        // the drawing is SVG: rasterised at its exact device size (9b rule 2, never a scaled bitmap)
        sourceSize: Qt.size(Math.round(g.size * g.dpr), Math.round(g.size * g.dpr))
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: !g.small
        asynchronous: false
        cache: true
    }
}
