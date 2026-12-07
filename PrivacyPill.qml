pragma ComponentBehavior: Bound
// Nyxus Suxyn — the privacy pill (sec-indicators, Q-032, 2026-12-04; decision #10).
//
// A small pill in the top-right corner, macOS-style, shown ONLY while something is
// using the microphone, the camera or the screen, and independent of the bar (it is
// its own overlay surface, so the bar's fog, hold and swirl never hide it). One glyph
// per thing in use, each in its own colour: microphone copper (the look's accent),
// camera green, screen ice. Who is using what comes from PrivacyWatch (event-driven).
//
//   hover          the pill opens up to say it in words: "Microphone · Discord"
//   click / Enter  a card under it lists every app per device, with the actions that
//                  exist: mute the microphone (the same mute as the flyout), stop the
//                  Nyxus recording, and App permissions. Esc or a click elsewhere closes.
//   right-click    straight to Settings › Privacy & security › App permissions
// A camera is shown the moment an app opens it; a probe shorter than 0.6 s (a camera
// app checking what is there) does not flash the pill.
// It sits left of the recording chip (RecordHud) when that one is up, never under it.
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: root
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nyxus-privacy-pill"
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None   // open: Esc reaches the card (the focus grab gives it back on a click outside)
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    // camera: debounced on the way IN only (a probe is not "in use"); out at once
    property bool camShown: false
    Timer { id: camIn; interval: 600; onTriggered: root.camShown = PrivacyWatch.camera }
    Connections {
        target: PrivacyWatch
        function onCameraChanged() {
            if (PrivacyWatch.camera) camIn.restart();
            else { camIn.stop(); root.camShown = false; }
        }
    }

    readonly property bool micOn: PrivacyWatch.mic
    readonly property bool screenOn: PrivacyWatch.screen
    readonly property bool anyOn: root.micOn || root.camShown || root.screenOn
    property bool open: false
    onOpenChanged: if (root.open) card.forceActiveFocus()
    onAnyOnChanged: if (!root.anyOn) root.open = false

    visible: root.anyOn
    anchors { top: true; right: true }
    margins.top: Theme.s5
    margins.right: Theme.s5 + (RecordWatch.active ? 220 + Theme.s3 : 0)
    implicitWidth: Math.max(pill.width, root.open ? card.width : 0)
    implicitHeight: pill.height + (root.open ? Theme.s3 + card.height : 0)
    mask: Region { item: root.open ? frame : pill }

    function names(list) {
        var out = [];
        for (var i = 0; i < list.length; ++i)
            out.push(list[i].blocked ? qsTr("%1 (switched off)").arg(String(list[i].app)) : String(list[i].app));
        return out.join(", ");
    }
    readonly property string summary: {
        var parts = [];
        if (root.micOn) parts.push(qsTr("Microphone · %1").arg(root.names(PrivacyWatch.micApps)));
        if (root.camShown) parts.push(qsTr("Camera · %1").arg(root.names(PrivacyWatch.camApps)));
        if (root.screenOn) parts.push(qsTr("Screen · %1").arg(root.names(PrivacyWatch.screenApps)));
        return parts.join("   ");
    }

    HyprlandFocusGrab {
        windows: [root]
        active: root.open
        onCleared: root.open = false
    }

    // ── the glass of the chip family (RecordHud / Toasts: SetSlab arithmetic) ──
    component Slab: SeptPane {
        id: slab
        property int rad: Theme.r2
        elevation: 2
        radius: slab.rad
        fill: Theme.elevated
        Rectangle { anchors.fill: parent; radius: slab.rad; color: Theme.panelMid }
        Rectangle {
            anchors.fill: parent
            radius: slab.rad
            gradient: Gradient {
                GradientStop { position: 0.00; color: Theme.swellGroundTop }
                GradientStop { position: 0.50; color: Theme.swellGroundMid }
                GradientStop { position: 1.00; color: Theme.swellGroundFoot }
            }
        }
        SeptGlassEdge {
            edging: 0.70
            anchors.fill: parent
            radiusTL: slab.rad; radiusTR: slab.rad; radiusBR: slab.rad; radiusBL: slab.rad
            body: 0
            wash: 0
        }
        SeptMirrorEdge {
            radiusTL: slab.rad; radiusTR: slab.rad; radiusBR: slab.rad; radiusBL: slab.rad
            depth: 12
            strength: 0.62
        }
        Rectangle {
            anchors.fill: parent
            radius: slab.rad
            color: "transparent"
            antialiasing: true
            border.width: 1
            border.color: Theme.soften(Theme.seamInk, 0.45)
        }
    }

    // an app switched off in App permissions still holds the mic but hears silence: dimmed, not lit
    readonly property color micTone: PrivacyWatch.micLive ? Theme.weave : Theme.textSoft
    readonly property color camTone: Theme.okMi
    readonly property color screenTone: Theme.litState[6]

    Item {
        id: frame
        anchors.fill: parent

        Slab {
            id: pill
            rad: Theme.rFull
            anchors.top: parent.top
            anchors.right: parent.right
            height: 30
            width: pillRow.implicitWidth + Theme.s4 * 2
            focusLevel: pillHov.hovered || root.open ? 0.55 : 0.35
            Behavior on width { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }

            Accessible.role: Accessible.Button
            Accessible.name: qsTr("In use: %1").arg(root.summary)
            activeFocusOnTab: true
            Keys.onReturnPressed: root.open = !root.open
            Keys.onSpacePressed: root.open = !root.open

            RowLayout {
                id: pillRow
                anchors.centerIn: parent
                spacing: Theme.s3
                Repeater {
                    model: [
                        { k: "mic", on: root.micOn, glyph: "mic", tone: root.micTone },
                        { k: "cam", on: root.camShown, glyph: "cam", tone: root.camTone },
                        { k: "screen", on: root.screenOn, glyph: "display", tone: root.screenTone }
                    ]
                    delegate: Item {
                        id: dot
                        required property var modelData
                        visible: dot.modelData.on
                        Layout.preferredWidth: 16
                        Layout.preferredHeight: 16
                        Rectangle {   // the lit disc behind the glyph: readable at a glance
                            anchors.centerIn: parent
                            width: 20; height: 20; radius: 10
                            color: Theme.soften(dot.modelData.tone, 0.22)
                            border.width: 1
                            border.color: Theme.soften(dot.modelData.tone, 0.75)
                        }
                        OsdGlyph {
                            anchors.centerIn: parent
                            name: dot.modelData.glyph
                            size: 12
                            color: dot.modelData.tone
                        }
                    }
                }
                Text {
                    // words only while pointed at (or open): the resting pill stays small
                    visible: pillHov.hovered || root.open
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: root.summary
                    color: Theme.textValue
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                    Layout.maximumWidth: 420
                }
            }
            HoverHandler { id: pillHov; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                acceptedButtons: Qt.LeftButton
                onTapped: root.open = !root.open
            }
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: { root.open = false; Bus.openSettings("permissions"); }
            }
        }

        Slab {
            id: card
            visible: root.open
            rad: Theme.r2
            anchors.top: pill.bottom
            anchors.topMargin: Theme.s3
            anchors.right: parent.right
            width: 340
            height: cardCol.implicitHeight + Theme.s5 * 2
            focus: root.open
            Keys.onEscapePressed: root.open = false

            ColumnLayout {
                id: cardCol
                anchors.fill: parent
                anchors.margins: Theme.s5
                spacing: Theme.s4

                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("In use now")
                    color: Theme.textSoft
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    font.weight: Font.Medium
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: 0.8
                }

                Repeater {
                    model: [
                        { k: "mic", on: root.micOn, glyph: "mic", tone: root.micTone, title: qsTr("Microphone"),
                          apps: PrivacyWatch.micApps,
                          action: Sys.micMuted ? qsTr("Unmute") : qsTr("Mute"),
                          note: Sys.micMuted ? qsTr("Muted · the app hears silence")
                              : (!PrivacyWatch.micLive ? qsTr("Switched off in App permissions · it hears silence") : "") },
                        { k: "cam", on: root.camShown, glyph: "cam", tone: root.camTone, title: qsTr("Camera"),
                          apps: PrivacyWatch.camApps, action: "", note: "" },
                        { k: "screen", on: root.screenOn, glyph: "display", tone: root.screenTone, title: qsTr("Screen"),
                          apps: PrivacyWatch.screenApps,
                          action: RecordWatch.active ? qsTr("Stop recording") : "", note: "" }
                    ]
                    delegate: RowLayout {
                        id: line
                        required property var modelData
                        visible: line.modelData.on
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Rectangle {
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28
                            Layout.alignment: Qt.AlignTop
                            radius: 14
                            color: Theme.soften(line.modelData.tone, 0.18)
                            border.width: 1
                            border.color: Theme.soften(line.modelData.tone, 0.7)
                            OsdGlyph { anchors.centerIn: parent; name: line.modelData.glyph; size: 14; color: line.modelData.tone }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s1
                            Text {
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: line.modelData.title
                                color: Theme.textValue
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                font.weight: Font.Medium
                            }
                            Text {
                                Layout.fillWidth: true
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: root.names(line.modelData.apps)
                                      + (line.modelData.note !== "" ? "\n" + line.modelData.note : "")
                                color: Theme.textSoft
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                wrapMode: Text.Wrap
                            }
                        }
                        SetButton {
                            visible: line.modelData.action !== ""
                            Layout.alignment: Qt.AlignTop
                            small: true
                            ghost: true
                            text: line.modelData.action
                            onClicked: {
                                if (line.modelData.k === "mic") Sys.toggleMic();
                                else if (line.modelData.k === "screen") RecordWatch.stop();
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.soften(Theme.seamInk, 0.45) }

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        renderType: Theme.textCrisp
                        text: qsTr("Choose which apps may use them")
                        color: Theme.textSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        wrapMode: Text.Wrap
                    }
                    SetButton {
                        small: true
                        text: qsTr("App permissions")
                        onClicked: { root.open = false; Bus.openSettings("permissions"); }
                    }
                }
            }
        }
    }
}
