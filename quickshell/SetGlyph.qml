// SetGlyph.qml: THE way to draw a system icon, at any size, on any surface (lane 1, 2026-11-28).
//
//   SetGlyph { name: "wifi"; size: Theme.iconMenu }                       // 16 px glyph, ink
//   SetGlyph { name: "vol-muted"; size: 16; color: Theme.textSoft }      // a muted glyph
//   SetGlyph { name: "folder-documents-symbolic"; size: Theme.iconRow }   // a 32 px disc
//
// GRAMMAR 9d, held here so no caller decides it: at Theme.iconSmallMax (20) and under, the GLYPH
// ALONE (no ground, no ring); above it, the DISC (dark ground, the look's ring, the outline glyph).
// 9b: one family. The drawings are the house set only: the hand-drawn ones (SetDiscArt.js, from
// st-icons and the NYXUS-Dark discs) where a subject has one, otherwise the 88-glyph set (NyxIcons.js)
// and its additions (SetIcons.EXTRA), all rendered as SVG at one stroke weight per tier. No icon
// theme is asked and no file is loaded by path, so nothing from Papirus or Adwaita can appear.
// 9c3: every colour comes from Theme. `color` must be a Theme token (Theme.keepTextBase, textMuted,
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
    // THEME ROLLOUT 2a: opt-in master look (surfaces pass Theme.mx; bar / lock / greeter leave it false = today)
    property bool mx: false
    property string name: "gear"
    property int size: Theme.iconMenu
    // the glyph's ink. Theme.keepTextBase is the house ink (the discs' and the menus'); any other token
    // draws the whole glyph in that one colour (a two-tone drawn glyph loses its accent, as a
    // danger row's glyph does in the menus)
    property color color: (g.mx ? Theme.swBase : Theme.keepTextBase)
    // the accent stroke of a two-tone drawn glyph (the cyan square of "Open with…") when `color` is the ink
    property color accent: (g.mx ? Theme.tealInk : Theme.keepTealInk)
    implicitWidth: size
    implicitHeight: size
    width: size
    height: size

    property bool plain: false                // the bare drawing at any size, no disc or ring (sw-apps-1211: the apps under bleed)
    readonly property bool small: g.plain || g.size <= Theme.iconSmallMax
    readonly property var res: SetIcons.resolve(g.name)
    readonly property bool mono: !Qt.colorEqual(g.color, (g.mx ? Theme.swBase : Theme.keepTextBase))
    readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
    readonly property var pal: SetIcons.pal(Theme.surfaceBase, Theme.voidBase,
                                            (g.mx ? Theme.tealInk : Theme.keepTealInk), (g.mx ? Theme.indigoLit : Theme.keepIndigoLit), (g.mx ? Theme.violetLit : Theme.keepVioletLit), (g.mx ? Theme.plumLit : Theme.keepPlumLit), (g.mx ? Theme.plumFill : Theme.keepPlumFill),
                                            (g.mx ? Theme.textBase : Theme.keepTextBase), (g.mx ? Theme.okMi : Theme.keepOkMi), Theme.dangerMi, Theme.swWarn,
                                            Theme.iconPaletteDot4, Theme.aGlyphFaint, Theme.lookMagma)
    readonly property string src: {
        var r = g.res, c = String(g.color);
        if (g.small) {
            if (r.drawn !== "" && SetIcons.hasSm(r.drawn))
                return g.mono ? SetIcons.smArtUrl(r.drawn, c, c, c, c, c, Theme.aGlyphFaint)
                              : SetIcons.smArtUrl(r.drawn, (g.mx ? Theme.textBase : Theme.keepTextBase), g.accent, (g.mx ? Theme.okMi : Theme.keepOkMi), Theme.dangerMi, Theme.swWarn, Theme.aGlyphFaint,
                                                  [(g.mx ? Theme.indigoLit : Theme.keepIndigoLit), (g.mx ? Theme.violetLit : Theme.keepVioletLit), (g.mx ? Theme.plumLit : Theme.keepPlumLit), (g.mx ? Theme.plumFill : Theme.keepPlumFill)], Theme.iconPaletteDot4);
            return SetIcons.glyphSmUrl(r.glyph, c, Theme.aGlyphFaint);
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
