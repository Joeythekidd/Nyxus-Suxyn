import QtQuick
import QtQuick.Layouts

// ── APP KIT ─────────────────────────────────────────────────────────────────
// AppRail — the LEFT RAIL an app navigates by: AppNav entries in sections,
// scrolling, on the window floor with a hairline on its inner edge.
//
// It is the Settings index (SettingsIndex.qml / SetIndexRow) and Sysmon's rail
// said once instead of five times. The rail is a LIST ON THE FLOOR, never a
// card: the shell tells sections apart by their label and the s9 rhythm, never
// by a frame (LAYOUT_GRAMMAR §9.3).
//
//   width    `wide` (200) by default; `narrow` (168) for an app whose content
//            needs the room. Both sit on the 4 px grid.
//   rhythm   Theme.s2 between entries, Theme.s6 above a section cap
//   edge     one Theme.lookSeam @ Theme.aRule hairline on the content side
//
// A rail is where an app's DEPTH goes: views, sources, saved places, filters,
// categories — sections with counts, not one flat list. Owner, 2026-11-29:
// apps must be "the most they can be", so a rail with one section is a rail
// that has not been finished.
Item {
    id: rail

    property bool narrow: false
    property bool edge: true
    default property alias items: col.data

    readonly property int railW: rail.narrow ? 168 : 200

    Layout.fillHeight: true
    Layout.preferredWidth: rail.railW
    implicitWidth: rail.railW
    implicitHeight: col.implicitHeight

    Flickable {
        anchors.fill: parent
        anchors.rightMargin: rail.edge ? Theme.s4 : 0
        clip: true
        contentWidth: width
        contentHeight: col.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: col
            width: parent.width
            spacing: Theme.s2
        }
    }

    Rectangle {
        visible: rail.edge
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 1
        color: Theme.soften(Theme.lookSeam, Theme.aRule)
    }
}
