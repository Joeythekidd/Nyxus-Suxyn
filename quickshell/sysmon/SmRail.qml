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
                textFormat: Text.PlainText
                text: win.host.length ? win.host : qsTr("This machine")
                color: FaceKit.text
                // one font system-wide (owner, 12-25): the machine's name stands in the system's
                // face, never the techno one swaTech falls back to outside the black glass
                font.family: Theme.fUi; font.features: Theme.swaTnum
                font.pixelSize: Theme.instTTitle - 2
                font.weight: Font.Bold
                elide: Text.ElideRight
            }
            SetPill {
                // T-0218: "Hot" is said of heat only; any other serious alert (a full drive, a stalled one) is an alert, in the same red
                // T-0246: "Live" is only said while good samples arrive. Readings that stopped
                // are "Stalled"; nothing ever read is "Not reading".
                text: smRoot.win.paused ? qsTr("Paused")
                      : smRoot.win.snapFailed ? (smRoot.win.everLoaded ? qsTr("Stalled") : qsTr("Not reading"))
                      : smRoot.win.alerts.some(function (a) { return a.key === "temp"; }) ? qsTr("Hot") : smRoot.win.alerts.length ? qsTr("Alert") : qsTr("Live")
                level: win.paused ? 1 : win.snapFailed ? (win.everLoaded ? 1 : 2) : win.anyHot ? 2 : win.alerts.length ? 1 : 0
            }
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: win.everLoaded
                  ? qsTr("up %1 · %2 processes").arg(win.uptime.length ? win.uptime : "—")
                    .arg(win.nproc !== null ? win.nproc : (win.cpu.threads ? "—" : "—"))
                  : win.snapFailed ? qsTr("no reading") : qsTr("connecting…")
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
                // T-0218: in a low window, or with larger text, they stand closer: the alerts and the line under them keep their place
                Layout.fillHeight: true
                Layout.minimumHeight: 28; Layout.maximumHeight: implicitHeight
                tid: modelData.id
                label2: modelData.label
                glyph: modelData.icon
            }
        }
        Item { Layout.fillHeight: true }
        // T-0246 look pass (DRAFT, for Head/owner): the band under the pages ended in nothing at every
        // size. It now ends in the machine's own meters — SmGauge, the kit's reading-against-its-limit
        // row the Thermal page and the Overview's heat card already draw — for the readings every page
        // keeps, in the alert rules' own colours. Nothing is shown before the first sample.
        ColumnLayout {
            visible: smRoot.win.everLoaded
            Layout.fillWidth: true
            spacing: Theme.s2
            SmGauge { win: smRoot.win; name: qsTr("CPU"); nameW: 52; readW: 34
                value: smRoot.win.hasNum(smRoot.win.cpuPct) ? smRoot.win.cpuPct / 100 : 0
                reading: smRoot.win.pctInt(smRoot.win.cpuPct)
                level: smRoot.win.gravity("cpu", smRoot.win.cpuPct) }
            SmGauge { win: smRoot.win; name: qsTr("Memory"); nameW: 52; readW: 34
                value: smRoot.win.hasNum(smRoot.win.memPct) ? smRoot.win.memPct / 100 : 0
                reading: smRoot.win.pctInt(smRoot.win.memPct)
                level: smRoot.win.gravity("mem", smRoot.win.memPct) }
            SmGauge { win: smRoot.win; name: qsTr("Disk"); nameW: 52; readW: 34
                value: smRoot.win.hasNum(smRoot.win.diskBusy) ? smRoot.win.diskBusy / 100 : 0
                reading: smRoot.win.pctInt(smRoot.win.diskBusy) }
            SmGauge { visible: smRoot.win.hasGpu; win: smRoot.win; name: qsTr("GPU"); nameW: 52; readW: 34
                value: smRoot.win.hasNum(smRoot.win.gpuUtil) ? smRoot.win.gpuUtil / 100 : 0
                reading: smRoot.win.gpuAsleep ? qsTr("asleep") : smRoot.win.pctInt(smRoot.win.gpuUtil) }
        }
        Item { Layout.preferredHeight: Theme.s4; visible: smRoot.win.everLoaded }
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
        // T-0218: with larger text its last part has no room: it is left out, not cut
        SmParts {
            all: smRoot.win.paused ? qsTr("Updates paused · Ctrl+P resumes")
                  : smRoot.win.everLoaded ? qsTr("every %1 s · %2 samples · %3 kept").arg(smRoot.win.refreshSecs).arg(smRoot.win.histRev >= 0 ? smRoot.win.hist.t.length : 0).arg(smRoot.win.agoText(Math.round(smRoot.win.histKeepMs / 1000))) : ""
            Layout.fillWidth: true
            color: win.paused ? win.cWarmGlow : FaceKit.instDim
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tMicro
        }
    }
}
