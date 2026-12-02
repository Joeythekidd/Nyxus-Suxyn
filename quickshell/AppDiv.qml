import QtQuick
import QtQuick.Layouts

// ── APP KIT ─────────────────────────────────────────────────────────────────
// AppDiv — the hairline that separates one GROUP of controls from the next
// inside an AppBar. The shell's divider rung: Theme.lookSeam at Theme.aRule
// (LAYOUT_GRAMMAR §6c, "aRule 0.45 · dividers"), one logical pixel wide.
//
// It is what gives a toolbar its reading order — step | view | panels | file.
// Without it a toolbar is a wall of identical pills, which is exactly what
// Viewer's seventeen-button Flow was.
Rectangle {
    Layout.preferredWidth: 1
    Layout.preferredHeight: Theme.lhTitle
    Layout.alignment: Qt.AlignVCenter
    Layout.leftMargin: Theme.s2
    Layout.rightMargin: Theme.s2
    implicitWidth: 1
    implicitHeight: Theme.lhTitle
    color: Theme.soften(Theme.lookSeam, Theme.aRule)
}
