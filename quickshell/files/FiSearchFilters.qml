import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── search filters ───────────────────────────────────────
Flow {
    id: fiRoot
    required property var pn
    visible: pn.searchMode
    Layout.fillWidth: true
    spacing: Theme.s3
    AppSeg {
        small: true
        options: [{ value: "here", label: qsTr("This folder") }, { value: "home", label: qsTr("Home") }]
        value: pn.sScope
        onSelected: function (v) { pn.sScope = v; pn.runSearch(); }
    }
    readonly property var kindsA: [{ value: "any", label: qsTr("Any kind") }, { value: "folder", label: qsTr("Folders") },
                                   { value: "image", label: qsTr("Pictures") }, { value: "doc", label: qsTr("Documents") }]
    readonly property var kindsB: [{ value: "audio", label: qsTr("Music") }, { value: "video", label: qsTr("Videos") },
                                   { value: "archive", label: qsTr("Archives") }, { value: "code", label: qsTr("Code") }]
    // the eight kinds in one strip while it fits the pane; in a narrow pane (split view) they wrap as two
    // strips of four instead of running out over the other pane (one choice across both strips)
    AppSeg {
        id: kindAll
        small: true
        visible: implicitWidth <= fiRoot.width
        options: fiRoot.kindsA.concat(fiRoot.kindsB)
        value: pn.sType
        onSelected: function (v) { pn.sType = v; pn.runSearch(); }
    }
    AppSeg {
        small: true
        visible: !kindAll.visible
        options: fiRoot.kindsA
        value: pn.sType
        onSelected: function (v) { pn.sType = v; pn.runSearch(); }
    }
    AppSeg {
        small: true
        visible: !kindAll.visible
        options: fiRoot.kindsB
        value: pn.sType
        onSelected: function (v) { pn.sType = v; pn.runSearch(); }
    }
    AppSeg {
        small: true
        options: [{ value: "any", label: qsTr("Any time") }, { value: "today", label: qsTr("Today") },
                  { value: "week", label: qsTr("7 days") }, { value: "month", label: qsTr("30 days") },
                  { value: "year", label: qsTr("Year") }]
        value: pn.sWhen
        onSelected: function (v) { pn.sWhen = v; pn.runSearch(); }
    }
    AppGhost {
        compact: true
        icon: "doc"
        mark: qsTr("Search inside files")
        on: pn.sContents
        checked: pn.sContents
        onTapped: { pn.sContents = !pn.sContents; pn.runSearch(); }
    }
}
