import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell.Wayland
import Quickshell.Hyprland

// ══ the Masthead ═════════════════════════════════════════════
RowLayout {
    id: stRoot
    required property var root
    readonly property real maxChipW: Math.max(220, stRoot.width - 74 * 2 - Theme.s5 * 3)
    Layout.fillWidth: true
    spacing: Theme.s5

    // The identity tile is a BUTTON: it opens your account, the
    // way clicking your face does on Windows/macOS. Photo, display
    // name and administrator status all live one click away in
    // QML Settings ▸ Account (pending page until that subject
    // is ported). Never PATH `nyxus-settings`.
    StGlassChip {
        id: idTile
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Account settings")
        Accessible.focusable: true
        Accessible.onPressAction: root.openQmlSettings("account")
        Layout.preferredHeight: 56
        Layout.maximumWidth: stRoot.maxChipW
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: Math.min(stRoot.maxChipW, idTileRow.implicitWidth + Theme.s5 * 2)
        focusLevel: idTileHover.hovered ? 0.45 : 0
        edging: 0.70

        RowLayout {
            id: idTileRow
            anchors.fill: parent
            anchors.leftMargin: Theme.s4
            anchors.rightMargin: Theme.s6
            spacing: Theme.s5

            Item {
                Layout.preferredWidth: 44; Layout.preferredHeight: 44
                Layout.alignment: Qt.AlignVCenter

                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: Theme.swTeal
                    // A ring on hover so the round photo reads as
                    // the clickable thing it is.
                    border.width: idTileHover.hovered ? 2 : 1
                    border.color: idTileHover.hovered
                                  ? root.iceInteractive
                                  : root.iceHairline
                    Behavior on border.width { NumberAnimation { duration: Theme.durQuick } }

                    // Fallback: the initial on glass, shown
                    // until a real ~/.face loads (and if the user
                    // never sets one).
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        visible: facePic.status !== Image.Ready
                        textFormat: Text.PlainText
                        text: (root.userName.length > 0 ? root.userName.charAt(0) : "n").toUpperCase()
                        color: Theme.swTx
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tTitle
                        font.weight: Font.DemiBold
                    }
                }
                // The real account photo, cropped to fill and
                // masked to the circle. cache:false so a picture
                // changed in Settings shows next open, not stale.
                Image {
                    id: facePic
                    anchors.fill: parent
                    // WIP-640(d): only when it is really there —
                    // see Sys.qml § the account picture.
                    source: Sys.hasFace ? ("file://" + Sys.facePath) : ""
                    sourceSize.width: 88; sourceSize.height: 88
                    fillMode: Image.PreserveAspectCrop
                    cache: false
                    visible: false      // drawn masked below
                }
                MultiEffect {
                    anchors.fill: facePic
                    source: facePic
                    visible: facePic.status === Image.Ready
                    maskEnabled: true
                    maskSource: faceMask
                }
                Item {
                    id: faceMask
                    anchors.fill: parent
                    layer.enabled: true
                    visible: false
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: Theme.mxBleed ? Theme.mbW : "black"
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2
                Text {
                    id: tTitle
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: stRoot.root.userName
                    color: Theme.swTx
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tTitle
                    font.weight: Font.Light
                    font.letterSpacing: Theme.trackTitle
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                    Layout.maximumWidth: Math.max(120, stRoot.maxChipW - 44 - Theme.s4 - Theme.s6 - Theme.s5)
                }
                RowLayout {
                    spacing: Theme.s3
                    Rectangle {
                        Layout.preferredWidth: 6; Layout.preferredHeight: 6; radius: 3
                        color: Sys.wifiOn ? Theme.swOk : Theme.swDim
                        Layout.alignment: Qt.AlignVCenter
                    }
                    Text {
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: (!Sys.wifiOn ? qsTr("Off") : (Sys.wifiConnected ? Sys.wifiName : qsTr("On"))).toUpperCase()
                        color: Theme.swDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.letterSpacing: Theme.trackMicro
                        elide: Text.ElideRight
                        Layout.maximumWidth: 190
                    }
                    // Uptime is the one number that says "this
                    // machine has been up and fine", which is
                    // exactly what a status strip is for. Empty
                    // until the first vitals sample lands rather
                    // than showing a made-up zero.
                    Text {
                        renderType: Theme.textCrisp
                        visible: Sys.uptimeText.length > 0
                        text: "·  UP " + Sys.uptimeText.toUpperCase()
                        color: Theme.swDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.letterSpacing: Theme.trackMicro
                    }
                }
            }
        }
        HoverHandler {
            id: idTileHover
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler {
            onTapped: root.openQmlSettings("account")
        }
    }
    Item { Layout.fillWidth: true }

    // Lock, then power. Two things you reach for by mouse and
    // should never have to hunt for.
    Repeater {
        model: [
            { glyph: "\uf023", act: "lock",  label: qsTr("Lock")  },
            { glyph: "\uf011", act: "power", label: qsTr("Power") }
        ]
        delegate: StGlassChip {
            id: idBtn
            required property var modelData
            Accessible.role: Accessible.Button
            Accessible.name: idBtn.modelData.label
            Accessible.focusable: true
            Accessible.onPressAction: {
                if (idBtn.modelData.act === "power") Bus.togglePower();
                else { Quickshell.execDetached(["nyxus-lock-guard", "--now"]); Bus.launcherOpen = false; }
            }
            Layout.preferredWidth: 74; Layout.preferredHeight: 52
            focusLevel: idBtnTap.pressed ? 0.70 : (idBtnHover.hovered ? 1.0 : 0.0)
            edging: 0.70

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 2
                Text {
                    renderType: Theme.textCrisp
                    Layout.alignment: Qt.AlignHCenter
                    textFormat: Text.PlainText
                    text: idBtn.modelData.glyph
                    font.family: Theme.fIcon
                    font.pixelSize: Theme.tBody
                    color: idBtnHover.hovered || idBtnTap.pressed
                           ? (idBtn.modelData.act === "power" ? root.magmaInteractive : root.iceInteractive)
                           : Theme.swMuted
                    Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.alignment: Qt.AlignHCenter
                    textFormat: Text.PlainText
                    text: idBtn.modelData.label
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Font.Medium
                    font.letterSpacing: Theme.trackMicro
                    color: idBtnHover.hovered ? Theme.swTx : Theme.swDim
                }
            }
            HoverHandler { id: idBtnHover; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                id: idBtnTap
                onTapped: {
                    if (idBtn.modelData.act === "power") {
                        Bus.togglePower();
                    } else {
                        // Same route as Super+L and the power
                        // menu: nyxus-lock-guard → Lock.qml
                        // (Earth), hypridle running or not. Bare
                        // hyprlock is the old screen.
                        Quickshell.execDetached(["nyxus-lock-guard", "--now"]);
                        Bus.launcherOpen = false;
                    }
                }
            }
        }
    }
}
