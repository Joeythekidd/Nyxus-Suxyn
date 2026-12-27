import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── a sortable column title (list view header) ───────────────────
Item {
    id: hc
    property var pane: null
    property string label: ""
    property string key: ""
    property bool alignRight: false
    readonly property bool on: hc.key.length > 0 && !!hc.pane && hc.pane.sortKey === hc.key
    implicitHeight: 30
    implicitWidth: hcText.implicitWidth + 16
    Text {
        id: hcText
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: hc.alignRight ? undefined : parent.left
        anchors.right: hc.alignRight ? (hcArrow.visible ? hcArrow.left : parent.right) : undefined
        anchors.rightMargin: hc.alignRight && hcArrow.visible ? Theme.s1 : 0
        textFormat: Text.PlainText
        text: hc.label.toUpperCase()
        color: hc.on || hcHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft
        Behavior on color { ColorAnimation { duration: Theme.durHover } }
        font.family: Theme.swaNum; font.features: Theme.swaTnum
        font.pixelSize: Theme.tLabel
        font.letterSpacing: Theme.trackLabel
        font.weight: Font.DemiBold
        elide: Text.ElideRight
        renderType: Theme.textCrisp
    }
    SetGlyph { mx: Theme.mx
        id: hcArrow
        visible: hc.on
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: hc.alignRight ? undefined : hcText.right
        anchors.leftMargin: Theme.s1
        anchors.right: hc.alignRight ? parent.right : undefined
        name: hc.pane && hc.pane.sortDesc ? "chevd" : "up"
        size: 12
        color: Theme.swaAccInk
    }
    HoverHandler { id: hcHov; enabled: hc.key.length > 0; cursorShape: Qt.PointingHandCursor }
    TapHandler { enabled: hc.key.length > 0; onTapped: hc.pane.headerSort(hc.key) }
}
