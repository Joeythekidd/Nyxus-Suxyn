// Nyxus Suxyn — SetInstLook: the look, as one row (redesign build phase, 2026-11-28).
// It was Appearance's hero: a miniature of the desktop beside a seven-swatch "layer ladder". The
// approved pages have no hero. The row says which look is on, and the ladder (the one part that
// is real information, the look's seven layers) rides in the row as its trailing content.
import QtQuick
import QtQuick.Layouts

SetCard {
    id: inst
    heading: qsTr("Live preview")

    SetRow {
        disc: "preferences-desktop-theme"
        // 2e (12-11): under the theme master the desktop is NOT ice / teal / blue any more, so the preview names the
        // master and shows its own ladder: the three blacks, the two text tones, the light and its deep end, ember.
        title: Theme.mxBleed ? qsTr("Black from the glass") : Theme.mx ? qsTr("Theme master") : Theme.lookMagma ? qsTr("Ember") : qsTr("Glacier")
        sub: (Theme.mxBleed ? qsTr("Black pools, white light") : Theme.mx ? (Theme.mxCream ? qsTr("Three blacks, cream light") : qsTr("Three blacks, gold light"))
              : Theme.lookMagma ? qsTr("Ember, orange, gold") : qsTr("Cyan, teal, blue")) + " · " + qsTr("how the desktop looks now")
        Row {
            spacing: Theme.s1 + 1
            Repeater {
                model: Theme.mxBleed ? [Theme.mbK0, Theme.mbK1, Theme.mbK2, Theme.mbTrk, Theme.mbT3, Theme.mbT2, Theme.mbT1, Theme.mbW]
                : Theme.mx ? [Theme.mxDeep, Theme.mxBodyTop, Theme.mxRaisedHotTop, Theme.mxT2, Theme.mxT1, Theme.mxL2, Theme.mxL, Theme.mxEmber]
                                : Theme.lookLayer
                delegate: SmoothRect {
                    required property var modelData
                    width: 14; height: 24; radius: Theme.s2
                    color: Qt.color(modelData)
                    border.width: Theme.mxBleed ? 0 : 1; border.color: Theme.soften(Theme.washInk, Theme.gVeil)
                }
            }
        }
    }
}
