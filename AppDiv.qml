import QtQuick

// ── APP KIT ─────────────────────────────────────────────────────────────────
// AppDiv — the hairline that separates one GROUP of controls from the next
// inside an AppBar. The shell's divider rung: Theme.lookSeam at Theme.aRule
// (LAYOUT_GRAMMAR §6c, "aRule 0.45 · dividers"), one logical pixel wide.
//
// It is what gives a toolbar its reading order: step | zoom | view | panels |
// file. Without it a toolbar is a wall of identical pills, which is exactly
// what Viewer's seventeen-button Flow was.
Rectangle {
    property int inset: Theme.s4
    width: 1
    height: Theme.lhTitle
    color: Theme.soften(Theme.lookSeam, Theme.aRule)
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
}
