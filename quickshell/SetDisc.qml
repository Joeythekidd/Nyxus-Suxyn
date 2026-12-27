// SetDisc.qml: ONE disc icon (the > 20 px tier, grammar 9d): dark ground, ring, outline glyph.
//
// EVERY COLOUR COMES FROM THEME (owner, 2026-11-28: "Bind every icon color to Theme, not a literal
// value... On Magma they must use the Magma accent tokens; on Glacier, glacier"). The disc used to
// be an SVG FILE with the glacier ring written into it (st-icons/*.svg, the NYXUS-Dark discs) or a
// generated one with the same literals, so on Magma every Settings icon wore a blue-violet ring.
// Now there is one drawing path: the ground and ring are generated from the palette below, and the
// glyph is either a drawn one (SetDiscArt.js: the same hand-drawn shapes, colours as slots) or the
// house glyph for the subject. Switching the look redraws every disc.
import QtQuick
import Quickshell
import "SetIcons.js" as SetIcons
import "SetThings.js" as SetThings

Item {
    id: d
    property string disc: ""       // a drawn disc by name ("go-home", "security-high"); "" = by glyph
    property string glyph: "gear"  // the house glyph (NyxIcons) when no drawn disc is named
    property int size: 32
    width: size; height: size
    // ---- T-0166: A REAL THING SHOWS ITS REAL ICON, IN ITS OWN COLOUR ----
    // What this disc is about is asked of the one name map (SetThings.js). A state the theme draws in colour is painted
    // by the shared painter (LookIcons.Sign), a device is its picture (LookIcons.thing), an app, a folder or a sheet is
    // its own art (LookIcons.own), all at full strength. Anything else is a control or a setting and keeps the quiet
    // white glyph. With "White app icons" on, on Magma and in the older look nothing changes (LookIcons.colour).
    property string want: ""       // the caller's own name for the thing (a row's `icon`, as written): asked first
    // T-0179 (the owner, 12-23: "still see colored little icons"): the small icons are white, every one, as before the colour.
    // An app's own logo in a list of apps is SetAppIcon, not this; a caller that wants the thing's colour picture sets false.
    property bool quiet: true
    property bool bare: false      // the thing alone at this size, no chip under it (a caller that has a ground of its own)
    readonly property string realName: d.quiet || !d.bleed || !LookIcons.colour ? "" : SetThings.name(d.want, d.disc, d.glyph)
    readonly property string thingId: d.realName === "" ? "" : LookIcons.thingName(d.realName)
    readonly property string ownArt: d.realName === "" || d.thingId !== "" ? "" : LookIcons.own(d.realName)
    readonly property string realKind: d.realName === "" ? "" : LookIcons.tint(d.realName) !== null ? "sign" : d.thingId !== "" ? "thing" : d.ownArt !== "" ? "own" : ""
    readonly property bool real: d.realKind !== ""
    readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
    // THE palette. Glacier: surface/void, the rose-to-cyan ring, pale ink. Magma: the same tokens
    // are the ember ring and the warm ink.
    readonly property var pal: d.asChip ? null : SetIcons.pal(Theme.surfaceBase, Theme.voidBase,
                                            Theme.rose ? Theme.icePrime : Theme.swTealGlow, Theme.indigoLit, Theme.violetLit, Theme.plumLit, Theme.plumFill,
                                            Theme.textBase, Theme.okMi, Theme.dangerMi, Theme.swWarn,
                                            Theme.iconPaletteDot4, Theme.aGlyphFaint, Theme.lookMagma)
    readonly property string drawnName: d.disc !== "" ? d.disc : (SetIcons.GLYPH_DISC[d.glyph] || "")
    // TWO TIERS (grammar 9d): above 20 px the full disc; at 20 px and under the glyph ALONE, no
    // ground and no ring (the search field's 18 px magnifier is a bare glyph in the approved render;
    // a ring at that size is a faint halo). Same drawings, same Theme colours.
    readonly property bool small: d.size <= 20
    readonly property string src: {
        if (d.asChip) return "";
        if (d.small) {
            if (d.drawnName !== "" && SetIcons.hasSm(d.drawnName))
                return SetIcons.smArtUrl(d.drawnName, Theme.textBase, Theme.rose ? Theme.icePrime : Theme.swTealGlow, Theme.okMi, Theme.dangerMi, Theme.swWarn, Theme.aGlyphFaint,
                                         [Theme.indigoLit, Theme.violetLit, Theme.plumLit, Theme.plumFill], Theme.iconPaletteDot4);
            var g = (d.drawnName !== "" && SetIcons.ART_FALLBACK[d.drawnName] !== undefined) ? SetIcons.ART_FALLBACK[d.drawnName] : d.glyph;
            return SetIcons.glyphSmUrl(g, String(Theme.swBase));
        }
        if (d.drawnName !== "") {
            if (SetIcons.hasArt(d.drawnName)) return SetIcons.artUrl(d.drawnName, d.pal);
            if (SetIcons.ART_FALLBACK[d.drawnName] !== undefined) return SetIcons.discUrl(SetIcons.ART_FALLBACK[d.drawnName], d.pal);
        }
        return SetIcons.discUrl(d.glyph, d.pal);
    }
    // [iconchip-1206] above the small tier a disc is the flat IconChip carrying the house glyph of the same
    // subject (decision #95). A state-bearing drawing (wifi-N signal bars) keeps its drawn disc.
    readonly property bool asChip: !d.small && (d.real || d.disc.indexOf("wifi-") !== 0)
    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed): an icon chip is a small deep pool carrying a white house glyph (no ring)
    readonly property bool bleed: Theme.mxBleed
    MbPool { visible: d.bleed && d.asChip && d.realKind !== "own" && !(d.bare && d.real); anchors.fill: parent; kind: "chip"; radius: width / 2; wear: false
        SetGlyph { mx: true; visible: !d.real; anchors.centerIn: parent; size: Math.round(d.size * 0.5); color: Theme.mbW
            name: d.asChip ? SetIcons.resolve(d.disc !== "" ? d.disc : d.glyph).glyph : "gear" } }
    // settings-freeze-1212: only the look that is on is built (the flat chip stood hidden behind every disc of every row)
    Loader {
        active: d.asChip && !d.bleed; visible: active
        anchors.fill: parent
        sourceComponent: IconChip { mx: Theme.mx; matte: true
            size: d.size
            inset: 0
            glyph: SetIcons.resolve(d.disc !== "" ? d.disc : d.glyph).glyph
        }
    }
    // the real thing: a state sign and a device stand on the chip (alone under 21 px), an app, a folder or a sheet is its whole art
    Loader {
        active: d.realKind === "sign"; visible: active
        anchors.centerIn: parent
        // (bound from here: inside the painter `d` is its own function, not this disc)
        id: signLoad
        sourceComponent: LookIcons.Sign { ink: Theme.mbW }
        Binding { target: signLoad.item; property: "box"; value: d.small || d.bare ? d.size : Math.round(d.size * 0.56); when: signLoad.item !== null }
        Binding { target: signLoad.item; property: "name"; value: d.realName; when: signLoad.item !== null }
    }
    Image {
        readonly property int px: d.realKind === "own" || d.small || d.bare ? d.size : Math.round(d.size * 0.72)
        visible: d.realKind === "thing" || d.realKind === "own"
        anchors.centerIn: parent
        width: px; height: px
        source: d.realKind === "thing" ? LookIcons.thing(d.thingId, false) : d.realKind === "own" ? d.ownArt : ""
        sourceSize: Qt.size(Math.round(px * d.dpr), Math.round(px * d.dpr))
        fillMode: Image.PreserveAspectFit
        smooth: true; mipmap: true
        asynchronous: false
    }
    Image {
        visible: !d.asChip && !d.real
        anchors.fill: parent
        source: d.src
        sourceSize: Qt.size(Math.round(d.size * d.dpr), Math.round(d.size * d.dpr))
        fillMode: Image.PreserveAspectFit
        smooth: true; mipmap: true
        asynchronous: false
    }
}
