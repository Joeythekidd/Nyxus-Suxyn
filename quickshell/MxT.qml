// MxT.qml - THEME MASTER kit: text on the three blacks. Soft white by default (Theme.mxT1); pick a rung with
// `tone` (1 = primary, 2 = secondary, 3 = quiet). Text never carries the light, except a reading (`lit`).
// On the whole-pixel grid (a whole-pixel width and a fixed line box), hinted, plain text.
import QtQuick

Text {
    id: t
    property bool mono: false      // a number: tabular figures of the one typeface (T-0253), not a fixed-width face
    property int px: 11
    property int tone: 1
    property bool lit: false
    textFormat: Text.PlainText
    color: t.lit ? Theme.mxL : (t.tone >= 3 ? Theme.mxT3 : (t.tone === 2 ? Theme.mxT2 : Theme.mxT1))
    font.family: Theme.fUi
    font.features: t.mono ? ({ "tnum": 1 }) : ({})
    font.pixelSize: Theme.typePx(t.px)
    lineHeightMode: Text.FixedHeight
    lineHeight: Math.round(font.pixelSize * 1.4)
    renderType: Theme.textCrisp
    verticalAlignment: Text.AlignVCenter
    width: Math.ceil(implicitWidth)
}
