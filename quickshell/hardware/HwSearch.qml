import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── SEARCH (Ctrl+F from anywhere) ─────────────────────────
// One search over everything the app knows: pages, the summary,
// every device and its properties, every driver, every sensor.
ColumnLayout {
    id: hw
    required property var win
    property alias hitList: hitList
    anchors.fill: parent
    visible: win.view === "Search"
    spacing: Theme.s4
    HwPageHead {
        title: qsTr("Search")
        // "Nothing matches" may only be said over sources that really answered: where some failed or are
        // still loading, the line names them instead of claiming an empty result
        line: hw.win.hits.length ? qsTr("%1 for “%2”").arg(hw.win.pl(hw.win.hits.length, qsTr("match"), qsTr("matches"))).arg(hw.win.query.trim())
              : (hw.win.searchGaps.length ? qsTr("No match for “%1” yet — %2.").arg(hw.win.query.trim()).arg(hw.win.searchGaps.join(", "))
                                          : qsTr("Nothing matches “%1”").arg(hw.win.query.trim()))
        HwIceBtn { text: qsTr("Clear"); onTapped: { win.query = ""; } }
    }
    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
        ListView {
            id: hitList
            anchors.fill: parent
            anchors.margins: Theme.s3
            clip: true
            activeFocusOnTab: true
            boundsBehavior: Flickable.StopAtBounds
            model: win.hits
            currentIndex: win.searchSel
            highlightFollowsCurrentItem: false
            onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
            Keys.onPressed: function (ev) {
                var n = win.hits.length;
                if (ev.key === Qt.Key_Down) win.searchSel = Math.min(n - 1, win.searchSel + 1);
                else if (ev.key === Qt.Key_Up) { if (win.searchSel <= 0) win.focusSearch(); else win.searchSel--; }
                else if (ev.key === Qt.Key_PageDown) win.searchSel = Math.min(n - 1, win.searchSel + 10);
                else if (ev.key === Qt.Key_PageUp) win.searchSel = Math.max(0, win.searchSel - 10);
                else if (ev.key === Qt.Key_Home) win.searchSel = 0;
                else if (ev.key === Qt.Key_End) win.searchSel = n - 1;
                else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) win.openHit(win.hits[win.searchSel]);
                else if (ev.key === Qt.Key_Escape) { win.query = ""; }
                else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_C && win.hits[win.searchSel]) win.copyText(win.hits[win.searchSel].title);
                else return;
                ev.accepted = true;
            }
            delegate: HwListLine { win: hw.win;
                required property var modelData
                required property int index
                width: hitList.width - Theme.s4
                icon: modelData.icon || "search"
                own: modelData.kind === "dev" ? (modelData.cat || "") : ""
                title: modelData.title
                sub: modelData.sub
                value: modelData.kind === "dev" ? qsTr("Device") : (modelData.kind === "mod" ? qsTr("Driver") : (modelData.kind === "sens" ? qsTr("Sensor") : ""))
                warn: modelData.kind === "dev" && String(modelData.sub).indexOf(qsTr("needs attention")) >= 0
                selected: win.searchSel === index
                onClicked: function (mods) { hitList.forceActiveFocus(); win.searchSel = index; }
                onDoubleClicked: win.openHit(modelData)
                onMenu: {
                    win.searchSel = index;
                    Menu.openAtPointer([
                        { label: qsTr("Open"), icon: "chev", hint: "Enter", action: function () { win.openHit(modelData); } },
                        { label: qsTr("Copy"), icon: "clip", hint: "Ctrl+C", action: function () { win.copyText(modelData.title); } }
                    ], null, modelData.title, 0, 0);
                }
            }
        }
        ScrollRail { flick: hitList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            width: parent.width - Theme.s10
            visible: win.hits.length === 0
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: (hw.win.searchGaps.length ? qsTr("Not everything could be searched: %1.").arg(hw.win.searchGaps.join(", ")) + "\n\n" : "")
                  + qsTr("Try a device, a vendor, a driver, a sensor or a part number — for example “camera”, “nvme”, “DDR5” or “coretemp”.")
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
        }
    }
}
