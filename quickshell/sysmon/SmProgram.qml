import ".."
import "../storekit"
import QtQuick
import QtQuick.Layouts

// One program in a page's own list (T-0218: who holds the memory): the mark of the app it belongs to, its name, its
// share as the system's meter, and its figure. A click opens it in Processes; right-click is its menu. The rows are
// built once and each reads its program from the page (a list handed over as the model would rebuild every row at
// every sample, and the one under the pointer would lose its light).
Item {
    id: pg
    required property var win
    property var p: null                    // { pid, name, cmd }, or null: no such row now
    property real share: 0                  // 0..1
    property string figure: ""
    property int figureW: Theme.typePx(58)
    // what the row leaves for the meter once a name of a common length and the figure have their room
    readonly property int barW: Math.round(Math.max(36, Math.min(pg.width * 0.3, pg.width - 2 * Theme.s3 - 18 - 3 * Theme.s4 - pg.figureW - Theme.typePx(84))))
    readonly property string who: pg.p ? String(pg.p.name || "?") : ""
    visible: pg.p !== null
    Layout.fillWidth: true
    implicitHeight: 26
    HoverHandler { id: pgHov; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: if (pg.p) pg.win.showProcess(pg.p.pid) }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: if (pg.p) pg.win.openProcMenu(pg.p.pid) }
    SmRowBg { win: pg.win; anchors.fill: parent; lit: pgHov.hovered }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.s3; anchors.rightMargin: Theme.s3
        spacing: Theme.s4
        AppStage.Mark { size: 18; reach: 3; glow: pgHov.hovered ? 0.36 : 0.26; glyph: "gear"; icon: pg.p ? pg.win.procIcon(pg.p) : ""; name: pg.who }
        Text {
            Layout.fillWidth: true
            Layout.minimumWidth: 56
            renderType: Theme.textCrisp; textFormat: Text.PlainText
            text: pg.who
            color: pgHov.hovered ? Theme.swaText : Theme.swaTextValue
            font.family: Theme.fUi; font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
        Item {
            Layout.preferredWidth: pg.barW; Layout.preferredHeight: 6
            MbBar { visible: Theme.mxBleed; anchors.fill: parent; trackH: 4; meter: true; value: Math.max(0, Math.min(1, pg.share)) }
            Rectangle {
                visible: !Theme.mxBleed
                y: 1; width: parent.width; height: 4; radius: 2
                color: Theme.swaMatteTrackOff
                Rectangle { height: parent.height; radius: 2; width: Math.max(4, parent.width * Math.max(0, Math.min(1, pg.share))); color: pg.win.cTeal }
            }
        }
        Text {
            Layout.preferredWidth: pg.figureW
            renderType: Theme.textCrisp; textFormat: Text.PlainText
            text: pg.figure
            color: Theme.swaText
            font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
            font.pixelSize: Theme.tCaption
            horizontalAlignment: Text.AlignRight
        }
    }
}
