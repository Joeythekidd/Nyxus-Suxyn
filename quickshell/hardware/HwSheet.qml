import ".."
import QtQuick
import QtQuick.Layouts

// A PAGE THAT FILLS ITS WINDOW (T-0246). Its parts stand under one another and share the height there is; what grows is
// said by the parts themselves (Layout.fillHeight), and every part has a least height under which its words would be cut.
// In a window lower than all of those together the page scrolls as a whole, and nothing in it is cut.
Item {
    id: sh
    required property var win
    property string page: ""
    property real gap: Theme.s4
    default property alias content: col.data
    readonly property bool scrolls: pageFlick.contentHeight > pageFlick.height + 1
    readonly property real roomH: pageFlick.height
    anchors.fill: parent
    visible: sh.win.view === sh.page
    Flickable {
        id: pageFlick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: col.height
        boundsBehavior: Flickable.StopAtBounds
        interactive: sh.scrolls
        ColumnLayout {
            id: col
            width: pageFlick.width
            height: Math.max(pageFlick.height, implicitHeight)
            spacing: sh.gap
        }
    }
    ScrollRail { flick: pageFlick; visible: sh.scrolls; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
}
