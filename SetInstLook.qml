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
        title: Theme.lookMagma ? qsTr("Magma") : qsTr("Glacier")
        sub: (Theme.lookMagma ? qsTr("Ember, magma, gold") : qsTr("Ice, teal, blue")) + " · " + qsTr("how the desktop looks now")
        Row {
            spacing: Theme.s1 + 1
            Repeater {
                model: Theme.lookLayer
                delegate: SmoothRect {
                    required property var modelData
                    width: 14; height: 24; radius: Theme.s2
                    color: Qt.color(modelData)
                    border.width: 1; border.color: Theme.soften(Theme.washInk, Theme.gVeil)
                }
            }
        }
    }
}
