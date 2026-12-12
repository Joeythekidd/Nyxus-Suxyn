pragma ComponentBehavior: Bound
// Nyxus Suxyn — the safe-mode card.                                              Q-035 rec-safe-mode
//
// Shown only in the safe session (SafeMode.on, loaded by shell.qml through a LazyLoader, so a normal
// session never creates it). It says plainly that this is safe mode, what is left out, how it was
// chosen, and gives the two ways on: Settings ▸ Recovery, and "Restart normally" (sign out through
// the one session-end flow, Bus.requestSessionEnd; the safe choice was used up at sign-in, so the
// next sign-in is the normal desktop). It can fold down to a small pill and open again.
//
// Material: the floating toast card (StartSlab, floorOn, Theme.floorAlpha, seam) like OsdCard, the
// house glyphs (SetGlyph) and the Settings buttons (SetButton). Every colour is a Theme token.
// Placement: top centre, ExclusionMode.Ignore, the mask is the card only, never takes the keyboard.
import Quickshell
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: root
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "nyxus-safe-mode"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    anchors.top: true
    margins.top: Theme.s5

    readonly property bool folded: SafeMode.bannerCollapsed
    readonly property int pad: Theme.s6
    readonly property int glyphSize: 20
    readonly property int cardW: Math.min(Theme.wDialog + 200, 640)

    implicitWidth: root.cardW + Theme.bloomPad * 2
    implicitHeight: card.height + Theme.bloomPad * 2
    mask: Region { item: root.folded ? pill : card }

    // the card says its piece, then folds to the pill so it never sits over work for long
    Timer { interval: 25000; running: !root.folded; onTriggered: SafeMode.bannerCollapsed = true }

    // ── the full card ────────────────────────────────────────────────────────────────
    Item {
        id: card
        visible: !root.folded
        x: Theme.bloomPad
        y: Theme.bloomPad
        width: root.cardW
        height: col.implicitHeight + 2 * root.pad

        Accessible.role: Accessible.AlertMessage
        Accessible.name: qsTr("Safe mode") + ". " + body.text

        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            floorOn: true
            floorAlpha: Theme.floorAlpha
            seam: true
        }

        Column {
            id: col
            x: root.pad
            y: root.pad
            width: card.width - 2 * root.pad
            spacing: Theme.s4

            Row {
                spacing: Theme.s5
                width: col.width
                SetGlyph {
                    name: "shield"
                    size: root.glyphSize
                    color: Theme.copperGlow
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("Safe mode")
                    color: Theme.text
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tTitle
                    font.weight: Font.DemiBold
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    renderType: Theme.textCrisp
                    text: SafeMode.reasonText
                    color: Theme.textMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    width: Math.max(0, col.width - x - foldBtn.width - Theme.s5)
                }
            }

            Text {
                renderType: Theme.textCrisp
                id: body
                width: col.width
                wrapMode: Text.WordWrap
                // Q-035 r1: the fallback sign-in screens (regreet, the radial greeter) remember the last
                // session picked, so after picking safe mode there the NEXT sign-in would be safe again
                // unless "Nyxus Suxyn" is picked back: say so when safe mode came from the sign-in screen
                text: qsTr("Startup apps, desktop widgets, Station and your own shortcuts and window rules are off for this sign-in. Nothing was changed or removed: sign in normally and everything is back.")
                      + (SafeMode.reason === "menu"
                         ? " " + qsTr("The sign-in screen may remember this choice: next time, pick “Nyxus Suxyn” there to sign in normally.")
                         : "")
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                lineHeight: 1.15
            }

            Row {
                spacing: Theme.s4
                SetButton {
                    text: qsTr("Open Recovery")
                    primary: true
                    onClicked: { SafeMode.bannerCollapsed = true; Bus.openSettings("recovery"); }
                }
                SetButton {
                    text: qsTr("Restart normally…")
                    // the Nyxus session-end flow: its confirm card asks, apps close so they can save
                    onClicked: Bus.requestSessionEnd("logout")
                }
                SetButton {
                    text: qsTr("Help")
                    ghost: true
                    onClicked: Bus.openHelpAt("recovery")
                }
            }
        }

        // fold to the pill
        SetButton {
            id: foldBtn
            x: card.width - width - root.pad
            y: root.pad - Theme.s2
            text: qsTr("Hide")
            ghost: true
            small: true
            onClicked: SafeMode.bannerCollapsed = true
        }
    }

    // ── folded: a pill that opens the card again ─────────────────────────────────────
    Item {
        id: pill
        visible: root.folded
        width: pillRow.implicitWidth + 2 * Theme.s6
        height: Theme.gramRowCompact
        x: Math.round((root.width - width) / 2)
        y: Theme.bloomPad
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Safe mode: show details")

        StartSlab {
            anchors.fill: parent
            cornerRadius: height / 2
            floorOn: true
            floorAlpha: Theme.floorAlpha
            seam: true
        }
        Row {
            id: pillRow
            anchors.centerIn: parent
            spacing: Theme.s4
            SetGlyph {
                name: "shield"
                size: 14
                color: Theme.copperGlow
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                renderType: Theme.textCrisp
                text: qsTr("Safe mode")
                color: pillMouse.containsMouse ? Theme.text : Theme.textMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        MouseArea {
            id: pillMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: SafeMode.bannerCollapsed = false
        }
    }
}
