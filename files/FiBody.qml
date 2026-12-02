import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ══════════════════════════════════════════════════════════════════
// THE WINDOW BODY
// ══════════════════════════════════════════════════════════════════
Item {
    id: body
    required property var win
    property alias paneRow: stPanes.paneRow
    property alias pickAcceptBtn: stPickBar.pickAcceptBtn
    property alias pickNameField: stPickName.pickNameField
    anchors.fill: parent
    focus: true
    Keys.onPressed: function (event) {
        if (win.handleKey(event)) event.accepted = true;
    }

    RowLayout {
        anchors.fill: parent
        spacing: Theme.s5

        // >> Rail: files/FiRail.qml
        FiRail { id: rail; win: body.win; body: body }

        // ── the working area ─────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s3

            // >> TabStrip: files/FiTabStrip.qml
            FiTabStrip { id: tabStrip; win: body.win; body: body }

            // >> Toolbar: files/FiToolbar.qml
            FiToolbar { id: toolbar; win: body.win }

            // >> Panes: files/FiPanes.qml
            FiPanes { id: stPanes; win: body.win; body: body }

            // >> Progress: files/FiProgress.qml
            FiProgress { id: stProgress; win: body.win }

            // >> StatusLine: files/FiStatusLine.qml
            FiStatusLine { id: stStatus; win: body.win }
            // >> PickName: files/FiPickName.qml
            FiPickName { id: stPickName; win: body.win; pickAcceptBtn: stPickBar.pickAcceptBtn }
            // >> PickBar: files/FiPickBar.qml
            FiPickBar { id: stPickBar; win: body.win }
        }
    }
}
