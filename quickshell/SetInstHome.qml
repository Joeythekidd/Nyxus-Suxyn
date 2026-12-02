pragma ComponentBehavior: Bound
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// GRAMMAR 9 rule 1 (2026-11-28): the three instruments STACK. They were a
// RowLayout of 420+230+230, which at the wColumn 680 reading measure squeezed
// every one of them and truncated "Encrypted volumes", "Secure Boot" and
// "No encrypted volumes on this machine".
// SetInstHome — HOME's status board (redesign 2026-11-22): a 3-segment
// protection ring (firewall / encrypted volumes / Secure Boot, read from the
// same facts the Security page reads), storage as a pip bar, updates as a pill.
// Read-only; every figure is live or probed once on open.
ColumnLayout {
    id: board
    signal openKey(string key)
    spacing: Theme.s6

    property bool fw: false
    property bool enc: false
    property bool sb: false
    property bool probed: false
    readonly property int score: (fw ? 1 : 0) + (enc ? 1 : 0) + (sb ? 1 : 0)

    Process {
        running: true
        command: ["sh", "-c",
            'f=$(systemctl is-active firewalld 2>/dev/null); u=$(systemctl is-active ufw 2>/dev/null); '
          + 'if [ "$f" = active ] || [ "$u" = active ]; then echo fw=1; else echo fw=0; fi; '
          + 'l=$(lsblk -o FSTYPE -n 2>/dev/null | grep -c crypto_LUKS || true); '
          + 'if [ "${l:-0}" -gt 0 ]; then echo enc=1; else echo enc=0; fi; '
          + 'p=/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c; '
          + 'if [ -r "$p" ] && [ "$(od -An -t u1 "$p" 2>/dev/null | awk \'{print $NF}\')" = 1 ]; then echo sb=1; else echo sb=0; fi']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text);
                board.fw = t.indexOf("fw=1") >= 0;
                board.enc = t.indexOf("enc=1") >= 0;
                board.sb = t.indexOf("sb=1") >= 0;
                board.probed = true;
            }
        }
    }

    // --- protection -----------------------------------------------------
    SetInstrument {
        Layout.fillWidth: true
        label: qsTr("Protection")
        status: !board.probed ? qsTr("Checking") : board.score === 3 ? qsTr("Secured")
                : qsTr("%1 of 3 on").arg(board.score)
        level: !board.probed ? -1 : board.score === 3 ? 0 : (board.score === 0 ? 2 : 1)

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s6
            Item {
                implicitWidth: 120; implicitHeight: 120
                Repeater {
                    model: [board.fw, board.enc, board.sb]
                    delegate: FaceArc {
                        id: seg
                        required property int index
                        required property bool modelData
                        anchors.fill: parent
                        r: 52; lw: 11
                        a0: -90 + index * 120 + 6
                        sweep: 108
                        frac: seg.modelData ? 1 : 0
                        on: seg.modelData || !board.probed ? FaceKit.l5 : FaceKit.warn
                        off: seg.modelData || !board.probed ? FaceKit.a(FaceKit.l4, 0.2)
                                                            : FaceKit.a(FaceKit.warn, 0.35)
                        glow: seg.modelData ? 0.16 : 0
                    }
                }
                Column {
                    anchors.centerIn: parent
                    SetNum {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: board.probed ? board.score + "/3" : "…"
                        size: Theme.instTRead + 4
                        weight: Font.Bold
                        lineHeight: 28
                        color: FaceKit.text
                    }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: qsTr("PROTECTED")
                        font.family: FaceKit.fNum
                        font.pixelSize: Theme.tMicro
                        font.letterSpacing: 1.6
                        color: FaceKit.dim
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Repeater {
                    model: [
                        { k: "firewall", t: qsTr("Firewall"), on: board.fw,
                          a: qsTr("Blocking unsolicited inbound"), b: qsTr("Off: inbound is open") },
                        { k: "security", t: qsTr("Encrypted volumes"), on: board.enc,
                          a: qsTr("Encrypted volume (LUKS) present"), b: qsTr("No encrypted volumes on this machine") },
                        { k: "secboot", t: qsTr("Secure Boot"), on: board.sb,
                          a: qsTr("The firmware reports it is on"), b: qsTr("The firmware reports it is off") }
                    ]
                    delegate: Item {
                        id: li
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 40
                        // Keyboard: Tab reaches each line, Enter or Space opens it.
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: li.modelData.t
                        Keys.onReturnPressed: board.openKey(li.modelData.k)
                        Keys.onEnterPressed: board.openKey(li.modelData.k)
                        Keys.onSpacePressed: board.openKey(li.modelData.k)
                        Rectangle {
                            anchors.fill: parent
                            radius: 8
                            color: FaceKit.a(FaceKit.l5, (lh.hovered || li.activeFocus) ? 0.09 : 0)
                            border.width: li.activeFocus ? 2 : 0
                            border.color: Theme.tokenAccentInteractive
                        }
                        Rectangle {
                            id: dot
                            x: 6; anchors.verticalCenter: parent.verticalCenter
                            width: 7; height: 7; radius: 3.5
                            color: !board.probed ? FaceKit.dim : li.modelData.on ? Theme.ok : FaceKit.warn
                        }
                        Column {
                            anchors.left: dot.right; anchors.leftMargin: 10
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                renderType: Theme.textCrisp
                                width: parent.width
                                text: li.modelData.t
                                font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                                color: FaceKit.text; elide: Text.ElideRight
                            }
                            Text {
                                renderType: Theme.textCrisp
                                width: parent.width
                                text: !board.probed ? "" : (li.modelData.on ? li.modelData.a : li.modelData.b)
                                font.family: FaceKit.fNum; font.pixelSize: Theme.tCaption
                                color: FaceKit.dim; elide: Text.ElideRight
                            }
                        }
                        HoverHandler { id: lh; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: board.openKey(li.modelData.k) }
                    }
                }
            }
        }
    }

    // --- storage --------------------------------------------------------
    SetInstrument {
        Layout.fillWidth: true
        label: qsTr("Storage")
        live: qsTr("this machine")
        SetNum {
            text: Sys.diskPercent + "%"
            size: Theme.instTNum
            color: Sys.diskPercent >= 90 ? FaceKit.hot : FaceKit.text
        }
        SetPips { Layout.fillWidth: true; frac: Sys.diskPercent / 100; hot: Sys.diskPercent >= 85 }
        Text {
            renderType: Theme.textCrisp
            text: Sys.diskText !== "" ? Sys.diskText + qsTr(" used") : qsTr("Measuring…")
            font.family: FaceKit.fNum; font.pixelSize: Theme.tLabel; color: FaceKit.muted
        }
        SetLink { text: qsTr("Open Storage  ›"); onActivated: board.openKey("storage") }
    }

    // --- updates --------------------------------------------------------
    SetInstrument {
        Layout.fillWidth: true
        label: qsTr("Updates")
        status: UpdateWatch.count > 0 ? UpdateWatch.label
                : UpdateWatch.checkedAt > 0 ? qsTr("Up to date") : qsTr("Not checked")
        level: UpdateWatch.count > 0 ? 1 : (UpdateWatch.checkedAt > 0 ? 0 : -1)
        SetNum {
            text: String(UpdateWatch.count)
            size: Theme.instTNum
            color: UpdateWatch.count > 0 ? FaceKit.warn : FaceKit.text
        }
        Text {
            renderType: Theme.textCrisp
            text: UpdateWatch.count === 1 ? qsTr("update waiting") : qsTr("updates waiting")
            font.family: FaceKit.fNum; font.pixelSize: Theme.tLabel; color: FaceKit.muted
        }
        SetLink { text: qsTr("Open Updates  ›"); onActivated: board.openKey("updates") }
    }
}
