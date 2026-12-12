import QtQuick
import QtQuick.Layouts

// ── APP KIT ─────────────────────────────────────────────────────────────────
// AppBar — an app's TOOLBAR, as a row of the shell rather than a raft of pills.
//
// WHAT IT REPLACES. The toolbars were a bare `Flow` or `RowLayout` of buttons
// floating on the window body, so the only thing holding them together was
// that they happened to be adjacent. In the shell, a strip of controls lives
// ON A ROW CARD — the same StartSlab at Theme.r2 that every SetRow stands on
// (SetRow.qml:148-154), which is also where the five-layer glass comes from.
// Putting the toolbar on that card is most of what makes an app window read as
// the same system as Settings.
//
//   ground   StartSlab · cornerRadius Theme.r2 · level 1 · floorOn · elevated
//   padding  Theme.s5 across (inside a control: grammar §2), Theme.s4 down
//   gaps     Theme.s4 inside a group, an AppDiv between groups
//
// `leading` is the default slot (the controls that read left to right);
// `trailing` is the slot pinned right — search, and the one action the toolbar
// is FOR. Both are RowLayouts, so a child only has to have an implicit size.
Item {
    id: bar

    default property alias leading: leadRow.data
    property alias trailing: tailRow.data
    property int minH: Theme.gramRowRoomy

    Layout.fillWidth: true
    implicitWidth: Theme.up4(leadRow.implicitWidth + tailRow.implicitWidth
                             + 2 * Theme.s5 + Theme.s8)
    implicitHeight: Theme.up4(Math.max(bar.minH,
                                       Math.max(leadRow.implicitHeight, tailRow.implicitHeight)
                                       + 2 * Theme.s4))

    SwaSlab { kind: "none"
        anchors.fill: parent
        cornerRadius: Theme.r2
        level: 1
        floorOn: true
        ground: Theme.swaElevated
    }

    RowLayout {
        id: leadRow
        anchors.left: parent.left
        anchors.leftMargin: Theme.s5
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth,
                        Math.max(0, bar.width - tailRow.width - 2 * Theme.s5 - Theme.s6))
        spacing: Theme.s4
    }

    RowLayout {
        id: tailRow
        anchors.right: parent.right
        anchors.rightMargin: Theme.s5
        anchors.verticalCenter: parent.verticalCenter
        width: implicitWidth
        spacing: Theme.s4
    }
}
