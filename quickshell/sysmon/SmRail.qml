import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ── left rail ─────────────────────────────────────────────────
Item {
    id: smRoot
    required property var win
    Layout.preferredWidth: 196
    Layout.maximumWidth: 196
    Layout.fillHeight: true
    ColumnLayout {
        anchors.fill: parent
        anchors.rightMargin: Theme.s5
        spacing: 2
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: win.host.length ? win.host : qsTr("This machine")
                color: FaceKit.text
                font.family: Theme.swaTech; font.features: Theme.swaTnum
                font.pixelSize: Theme.instTTitle - 2
                font.weight: Font.Bold
                elide: Text.ElideRight
            }
            SetPill {
                text: win.paused ? qsTr("Paused") : win.anyHot ? qsTr("Hot") : win.alerts.length ? qsTr("Alert") : qsTr("Live")
                level: win.paused ? 1 : win.anyHot ? 2 : win.alerts.length ? 1 : 0
            }
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: win.everLoaded
                  ? qsTr("up %1 · %2 processes").arg(win.uptime.length ? win.uptime : "—")
                    .arg(win.nproc !== null ? win.nproc : (win.cpu.threads ? "—" : "—"))
                  : qsTr("connecting…")
            color: FaceKit.instDim
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.instTCap
            elide: Text.ElideRight
        }
        Item { Layout.preferredHeight: Theme.s4 }
        Repeater {
            model: win.tabs
            SmTabChip { win: smRoot.win;
                required property var modelData
                Layout.fillWidth: true
                tid: modelData.id
                label2: modelData.label
                glyph: modelData.icon
            }
        }
        Item { Layout.fillHeight: true }
        // live alerts, clickable to their page
        Repeater {
            model: win.alerts.slice(0, 3)
            Item {
                id: ar
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 22
                RowLayout {
                    anchors.fill: parent
                    spacing: Theme.s3
                    StatusPip { mx: Theme.mx; kind: ar.modelData.sev === "hot" ? "magma" : "amber"; pulse: true }
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: ar.modelData.label
                        color: ar.modelData.sev === "hot" ? win.cHot : win.cWarmGlow
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        renderType: Theme.textCrisp
                    }
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: win.tab = ar.modelData.tab }
            }
        }
        Text {
            Layout.fillWidth: true
            text: win.paused ? qsTr("Updates paused · Ctrl+P resumes")
                  : win.everLoaded ? qsTr("every %1 s · %2 samples · %3 kept").arg(win.refreshSecs).arg(win.histRev >= 0 ? win.hist.t.length : 0).arg(win.agoText(Math.round(win.histKeepMs / 1000))) : ""
            color: win.paused ? win.cWarmGlow : FaceKit.instDim
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tMicro
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
    }
}
