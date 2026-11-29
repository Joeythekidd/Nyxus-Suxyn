import QtQuick
import QtQuick.Layouts

// ── APP KIT ─────────────────────────────────────────────────────────────────
// AppBar — an app's TOOLBAR, as a row of the shell rather than a raft of pills.
//
// WHAT IT REPLACES. The toolbars were a bare `Flow` or `RowLayout` of buttons
// floating on the window body, so the only thing holding them together was
// that they happened to be adjacent. In the shell, a strip of controls lives
// ON A ROW CARD — the same StartSlab at Theme.r2 that every SetRow stands on
// (SetRow.qml:148-154). Putting the toolbar on that card is most of what makes
// an app window read as the same system as Settings.
//
//   ground   StartSlab · cornerRadius Theme.r2 · level 1 · floorOn · elevated
//   padding  Theme.s5 across, Theme.s4 down (inside a control: grammar §2)
//   gaps     Theme.s4 inside a group, Theme.s6 + an AppDiv between groups
//
// `leading` is the default slot (the controls that read left to right);
// `trailing` is the slot that stays pinned right — search, and the one action
// the toolbar is FOR.
Item {
    id: bar

    default property alias leading: leadRow.data
    property alias trailing: tailRow.data
    property int minH: Theme.gramRowRoomy

    Layout.fillWidth: true
    implicitWidth: 480
    implicitHeight: Theme.up4(Math.max(bar.minH,
                                       Math.max(leadRow.implicitHeight, tailRow.implicitHeight)
                                       + 2 * Theme.s4))

    StartSlab {
        anchors.fill: parent
        cornerRadius: Theme.r2
        level: 1
        floorOn: true
        ground: Theme.elevated
    }

    Row {
        id: leadRow
        anchors.left: parent.left
        anchors.leftMargin: Theme.s5
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s4
    }

    Row {
        id: tailRow
        anchors.right: parent.right
        anchors.rightMargin: Theme.s5
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s4
    }
}
