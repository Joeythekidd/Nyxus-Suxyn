import QtQuick
import QtQuick.Layouts
import Quickshell
import "NyxIcons.js" as Icons

// AppPlate — TWO uses, one name (kept so the 7 existing slab callers do not break).
//
// 1) APP TIER (owner rule 9c2, 2026-11-28): set `name` and it is ONE app plate.
//      AppPlate { name: "thunderbird"; size: 48 }
//    A dark rounded squircle (Theme.rPlate) with a coloured glow along its TOP edge,
//    a fine highlight under it, a soft contact shadow, and a crisp centred glyph.
//    Plates stay TEAL in both looks: every colour is derived from Theme.swaIceLayer
//    (never lookLayer / tealGlow / voidBase, which follow the look and went brown).
//      name   app / icon name. A NyxIcons glyph name ("mail"), an app alias
//             ("thunderbird" -> mail, "chromium" -> globe ...) or a themed brand logo.
//      size   plate edge in px (default Theme.s10). Every plate is identical in finish.
//      glyph  optional override of the glyph name (same set as GlyphIcon).
//    A full-colour themed logo is drawn AS IS, never tinted.
//
// 2) SLAB (v2, 2026-11-25): leave `name` empty and it is the etched plate that holds a
//    column of AppRow / any children, as before.
//      AppPlate { AppRow { icon: "folder"; title: "Projects"; sub: "2,113 files" } }
Item {
    id: pl
    // ---- app tier
    property string name: ""
    property real size: Theme.s10
    property string glyph: ""
    // ---- slab
    property int pad: 0
    property alias spacing: col.spacing
    default property alias rows: col.data

    readonly property bool iconMode: pl.name !== "" || pl.glyph !== ""
    Layout.fillWidth: !pl.iconMode
    implicitWidth: pl.iconMode ? pl.size : 320
    implicitHeight: pl.iconMode ? pl.size : col.implicitHeight + 2 * pl.pad

    // app name -> glyph name. Unknown names fall through to the themed logo.
    readonly property var alias_: ({
        "thunderbird": "mail", "mail": "mail", "org.mozilla.thunderbird": "mail", "nyxus-mail": "mail", "@mail": "mail",
        "chromium": "globe", "web-browser": "globe", "firefox": "globe", "browser": "globe",
        "files": "folder", "@files": "folder", "nyxus-files": "folder",
        "settings": "gear", "@settings": "gear", "nyxus-settings": "gear",
        "ghostty": "term", "terminal": "term", "nyxus-terminal": "term",
        "store": "bag", "@store": "bag", "nyxus-store": "bag",
        "notes": "note", "nyxus-notes": "note", "calendar": "cal", "nyxus-calendar": "cal",
        "weather": "cloud", "nyxus-weather": "cloud", "media": "play", "nyxus-media": "play",
        "calculator": "calc", "nyxus-calculator": "calc", "clock": "clock", "nyxus-clock": "clock",
        "brain": "brain", "nyxus-brain": "brain", "clipboard": "clip", "nyxus-clipboard": "clip"
    })
    readonly property string glyphName: {
        var g = pl.glyph !== "" ? pl.glyph : pl.name;
        var k = String(g).toLowerCase();
        if (pl.alias_[k] !== undefined) return pl.alias_[k];
        return Icons.has(k) ? k : "";
    }
    readonly property int gpx: Math.max(12, 2 * Math.round(pl.size * 0.55 / 2))

    // ---- the ice ramp, never the look
    readonly property color body: Theme.rose ? Theme.swaInkTop : Qt.darker(Theme.swaIceLayer[1], 2.4)
    readonly property color lit:  Theme.swaLitIce[0]
    readonly property color ink:  Theme.swaLitIce[5]
    readonly property real rad: Math.min(Theme.rPlate, pl.size / 2.5)

    // 12-11 BLACK FROM THE GLASS: one chip pool, a white glyph; no glow, no rule, no edge
    readonly property bool bleed: Theme.mxBleed
    MbPool { visible: pl.bleed && pl.iconMode; anchors.fill: parent; kind: "chip"; radius: pl.rad; wear: false; reading: false }
    // contact shadow
    Loader { active: pl.iconMode && !pl.bleed; visible: active; x: 0; y: Math.max(1, Math.round(pl.size / 20)); width: pl.size; height: pl.size
        sourceComponent: SmoothRect {
            radius: pl.rad
            color: Theme.soften(Qt.darker(pl.body, 4), Theme.aStrong)
            opacity: Theme.aStrong
        } }
    // body + faint edge
    Loader { active: pl.iconMode && !pl.bleed; visible: active; width: pl.size; height: pl.size
        sourceComponent: SmoothRect {
            id: plate
            radius: pl.rad
            color: pl.body
            border.width: 1
            border.color: Theme.soften(pl.lit, Theme.aWash)
        } }
    // glow wash falling from the top edge (inset by the radius: stays inside the curve)
    Loader { active: pl.iconMode && !pl.bleed; visible: active; x: pl.rad * 1.3; y: 1; width: pl.size - 2.6 * pl.rad; height: pl.size * 0.36
        sourceComponent: Rectangle {
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.soften(pl.lit, Theme.aWash) }
                GradientStop { position: 1.0; color: Theme.soften(pl.lit, 0) }
            }
        } }
    // the coloured top rule, fading at both ends
    Loader { active: pl.iconMode && !pl.bleed; visible: active; x: pl.rad * 0.6; y: 0; width: pl.size - pl.rad * 1.2; height: 1
        sourceComponent: Rectangle {
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.soften(pl.lit, 0) }
                GradientStop { position: 0.5; color: Theme.soften(pl.lit, Theme.aFocus) }
                GradientStop { position: 1.0; color: Theme.soften(pl.lit, 0) }
            }
        } }
    // the fine highlight just under it
    Rectangle {
        visible: pl.iconMode && !pl.bleed
        x: pl.rad; y: 1; width: pl.size - 2 * pl.rad; height: 1
        color: Theme.soften(pl.ink, Theme.aFaint)
    }
    // the glyph
    NyxIcon {
        visible: pl.iconMode && pl.glyphName !== ""
        name: pl.glyphName
        size: pl.gpx
        color: pl.bleed ? Theme.mbW : pl.ink
        x: Math.round((pl.size - pl.gpx) / 2)
        y: Math.round((pl.size - pl.gpx) / 2) + 1
    }
    // a brand logo with no glyph: shown as-is, NEVER tinted
    Image {
        visible: pl.iconMode && pl.glyphName === "" && source !== ""
        width: Math.round(pl.size * 0.6); height: width
        x: Math.round((pl.size - width) / 2); y: Math.round((pl.size - height) / 2)
        source: pl.iconMode && pl.glyphName === "" ? Quickshell.iconPath(pl.name, true) : ""
        layer.enabled: Theme.whiteIcons && String(pl.name).indexOf("nyxus-") !== 0; layer.effect: IconWhiten {}     // only when the owner asks (Appearance)
        sourceSize: Qt.size(Math.round(width * Theme.dpr), Math.round(width * Theme.dpr))
        fillMode: Image.PreserveAspectFit
        smooth: true
    }

    // ---- slab
    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
        visible: !pl.iconMode
        anchors.fill: parent
        cut: Theme.instChamfer
        fill: FaceKit.a(Theme.swaVoid, 0.34)
    }
    ColumnLayout {
        id: col
        visible: !pl.iconMode
        x: pl.pad; y: pl.pad
        width: parent.width - 2 * pl.pad
        spacing: 0
    }
}
