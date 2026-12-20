// MbT.qml - BLACK FROM THE GLASS kit: text. White is the only light, so words are white or one of three warm off-white
// tiers, never grey: `tone` 0 = white (values, large digits), 1 = body, 2 = label, 3 = hint.
// ONE typeface at every size: the shell's UI sans with tabular figures (never the monospace face).
// `px` is the spec's CSS size and may be a half pixel (9.5, 10.5): the size is set in points so it is honoured.
// `track` is letter-spacing in em, as the spec writes it. Whole-pixel width, hinted, plain text.
import QtQuick

Text {
    id: t
    property real px: 11
    property int tone: 1
    property real track: 0
    property bool caps: false
    readonly property real _px: t.px * Theme.typeScale
    readonly property real _dpi: Screen.logicalPixelDensity > 0 ? Screen.logicalPixelDensity * 25.4 : 96   // screen-attach-ok: the sign-in screen is its own program with a few lines of text and no Settings pages to tear down
    textFormat: Text.PlainText
    color: t.tone <= 0 ? Theme.mbW : (t.tone === 1 ? Theme.mbT1 : (t.tone === 2 ? Theme.mbT2 : Theme.mbT3))
    font.family: Theme.fUi
    font.pointSize: Math.max(1, t._px * 72 / t._dpi)
    font.letterSpacing: t.track * t._px
    font.capitalization: t.caps ? Font.AllUppercase : Font.MixedCase
    font.features: { "tnum": 1 }
    renderType: Theme.textCrisp
    width: Math.ceil(implicitWidth)
    // The spec places text by its CSS content box (top = baseline - round(0.96875 px), Inter's ascent as the browser
    // rounds it). `dy` is what to add to that top so THIS text's baseline lands on the same pixel: y: <css top> + dy
    readonly property int asc: Math.round(0.96875 * t._px)
    readonly property int boxH: t.asc + Math.round(0.2412 * t._px)      // the CSS content box's height (12 at 10 px, 13 at 10.5 ...)
    readonly property real dy: t.asc - Math.round(t.baselineOffset)
}
