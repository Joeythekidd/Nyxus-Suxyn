pragma ComponentBehavior: Bound
// SetSpeakerStage.qml - settings-centrepieces-1212: THE SPEAKER TEST, the centre-piece of Settings > Sound.
//
// Two drawn speakers with you between them. Click one and a short bell plays from that side only, and that
// speaker rings while it does: the quickest way to learn that both sides work and that left really is left.
// With a one-channel output there is a single speaker. The stage only asks (signal `play`); the page plays.
// It is drawn ON the page's one glass surface (thin outlines, no pool or slab of its own), in white.
//   stereo     two sides to test (false: one speaker)
//   playing    "" | "left" | "right" | "both": what the page is playing now
//   hasOutput / muted / volume   the output's state, for the line under the stage
//   node       the output, for the level meter that runs while a test plays
import QtQuick
import QtQuick.Layouts

Item {
    id: stage
    property bool stereo: true
    property string playing: ""
    property bool hasOutput: true
    property bool muted: false
    property real volume: 1
    property string outputName: ""
    property var node: null
    signal play(string which)
    signal unmute()

    readonly property bool busy: stage.playing !== ""
    readonly property bool can: stage.hasOutput && !stage.busy
    // the wave travelling out of a ringing speaker: 0, 1, 2 = which arc is lit
    property real phase: 0
    NumberAnimation on phase { running: stage.busy && !Theme.stillMotion; loops: Animation.Infinite; from: 0; to: 3; duration: 720 }

    Layout.fillWidth: true
    implicitHeight: col.implicitHeight + 2 * Theme.s5
    Accessible.role: Accessible.Pane
    Accessible.name: qsTr("Speaker test: play a sound from the left or the right speaker")

    ColumnLayout {
        id: col
        x: Theme.s6; y: Theme.s5
        width: stage.width - 2 * Theme.s6
        spacing: Theme.s5

        // ── the room: left speaker, you, right speaker ──
        Item {
            id: room
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Math.min(stage.stereo ? 620 : 300, col.width)
            implicitHeight: 178

            Repeater {
                model: stage.stereo ? ["left", "right"] : ["both"]
                Item {
                    id: spk
                    // a colour at a white line's strength would sink into the black
                    function tint(a) { return Theme.soften(spk.ink, spk.ink.hsvSaturation > 0 ? Math.min(1, a * 2.2) : a); }
                    readonly property color ink: Theme.mbW
                    required property string modelData
                    readonly property string side: spk.modelData
                    readonly property bool on: stage.playing === spk.side || stage.playing === "both" || (spk.side === "both" && stage.busy)
                    // which way its waves travel: +1 = to the right, -1 = to the left
                    readonly property var dirs: spk.side === "left" ? [1] : spk.side === "right" ? [-1] : [-1, 1]
                    width: 96; height: 150
                    x: spk.side === "left" ? 0 : spk.side === "right" ? room.width - spk.width : Math.round((room.width - spk.width) / 2)

                    Rectangle { anchors.fill: parent; radius: Theme.r2; color: "transparent"; antialiasing: true
                                border.width: 1; border.color: spk.tint(spk.on ? 0.60 : sh.hovered && stage.can ? 0.36 : 0.18)
                                Behavior on border.color { ColorAnimation { duration: Theme.durHover } } }
                    // the small cone and the big cone
                    Rectangle { width: 18; height: 18; radius: 9; x: Math.round((spk.width - width) / 2); y: 20; color: "transparent"; antialiasing: true
                                border.width: 1; border.color: spk.tint(spk.on ? 0.55 : 0.26) }
                    Rectangle { id: cone; width: 58; height: 58; radius: 29; x: Math.round((spk.width - width) / 2); y: 62; color: "transparent"; antialiasing: true
                                border.width: 1; border.color: spk.tint(spk.on ? 0.60 : 0.30)
                                Rectangle { anchors.centerIn: parent; width: 22; height: 22; radius: 11; antialiasing: true
                                            color: spk.tint(spk.on ? 0.55 : 0.12)
                                            scale: spk.on && !Theme.stillMotion ? 1 + 0.16 * Math.abs(Math.sin(stage.phase * Math.PI)) : 1
                                            Behavior on color { ColorAnimation { duration: Theme.durHover } } } }
                    // the waves: three arcs on the side that faces you
                    Repeater {
                        model: spk.dirs.length * 3
                        Item {
                            id: arc
                            required property int index
                            readonly property int dir: spk.dirs[Math.floor(arc.index / 3)]
                            readonly property int step: arc.index % 3
                            readonly property int r: 22 + arc.step * 16
                            clip: true
                            width: arc.r; height: Math.round(arc.r * 1.4)
                            x: arc.dir > 0 ? spk.width + 10 : -10 - arc.r
                            y: cone.y + 29 - Math.round(arc.r * 0.7)
                            opacity: !spk.on ? 0.10 : Theme.stillMotion ? 0.55 : Math.floor(stage.phase) === arc.step ? 0.80 : 0.22
                            Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                            Rectangle { width: 2 * arc.r; height: 2 * arc.r; radius: arc.r; color: "transparent"; antialiasing: true
                                        x: arc.dir > 0 ? -arc.r : 0; y: -Math.round(arc.r * 0.3)
                                        border.width: 2; border.color: spk.ink }
                        }
                    }
                    MbT { anchors.horizontalCenter: parent.horizontalCenter; y: spk.height + Theme.s4; px: 10.5; tone: spk.on ? 0 : 2; track: 0.14; caps: true
                          text: spk.side === "left" ? qsTr("Left") : spk.side === "right" ? qsTr("Right") : qsTr("Speaker") }
                    HoverHandler { id: sh; cursorShape: stage.can ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    TapHandler { enabled: stage.can; onTapped: stage.play(spk.side) }
                    Accessible.role: Accessible.Button
                    Accessible.name: spk.side === "left" ? qsTr("Play on the left speaker") : spk.side === "right" ? qsTr("Play on the right speaker") : qsTr("Play the test sound")
                    Accessible.onPressAction: if (stage.can) stage.play(spk.side)
                }
            }
            // you, in the middle (head and shoulders)
            Item {
                id: you
                readonly property color ink: Theme.mbW
                visible: stage.stereo
                width: 56; height: 150
                x: Math.round((room.width - width) / 2)
                Rectangle { width: 24; height: 24; radius: 12; x: 16; y: 54; color: "transparent"; antialiasing: true; border.width: 1; border.color: Theme.soften(you.ink, you.ink.hsvSaturation > 0 ? 0.7 : 0.34) }
                Item { clip: true; width: 56; height: 26; y: 84
                       Rectangle { width: 56; height: 56; radius: 28; color: "transparent"; antialiasing: true; border.width: 1; border.color: Theme.soften(you.ink, you.ink.hsvSaturation > 0 ? 0.7 : 0.34) } }
                MbT { anchors.horizontalCenter: parent.horizontalCenter; y: 150 + Theme.s4; px: 10.5; tone: 2; track: 0.14; caps: true; text: qsTr("You") }
            }
        }

        // ── the buttons ──
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: Theme.s4
            SetButton { visible: stage.stereo; small: true; text: qsTr("Play left"); icon: "play"; enabled: stage.can; opacity: enabled || stage.playing === "left" ? 1 : 0.45
                        busy: stage.playing === "left"; busyText: qsTr("Playing…"); onClicked: stage.play("left") }
            SetButton { small: true; text: stage.stereo ? qsTr("Both") : qsTr("Play the test sound"); icon: "play"; enabled: stage.can; opacity: enabled || stage.playing === "both" ? 1 : 0.45
                        busy: stage.playing === "both"; busyText: qsTr("Playing…"); onClicked: stage.play("both") }
            SetButton { visible: stage.stereo; small: true; text: qsTr("Play right"); icon: "play"; enabled: stage.can; opacity: enabled || stage.playing === "right" ? 1 : 0.45
                        busy: stage.playing === "right"; busyText: qsTr("Playing…"); onClicked: stage.play("right") }
        }

        // ── what is happening, and what would stop you hearing it ──
        ColumnLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: Theme.s3
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: Theme.s4
                MbT { px: 12.5; tone: stage.busy ? 0 : 1
                      text: !stage.hasOutput ? qsTr("No output device, so there is nothing to test")
                            : stage.playing === "left" ? qsTr("Playing on the left")
                            : stage.playing === "right" ? qsTr("Playing on the right")
                            : stage.playing === "both" ? (stage.stereo ? qsTr("Playing on both sides") : qsTr("Playing"))
                            : stage.muted ? qsTr("The output is muted, so a test would be silent")
                            : stage.volume < 0.15 ? qsTr("The volume is at %1%, so a test will be very quiet").arg(Math.round(stage.volume * 100))
                            : stage.stereo ? qsTr("Click a speaker. The sound should come from that side only.")
                            : qsTr("Click the speaker to hear a short bell.") }
                SetButton { visible: stage.hasOutput && stage.muted && !stage.busy; small: true; text: qsTr("Unmute"); icon: "sound"; onClicked: stage.unmute() }
            }
            SetMeter { Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: 220; bars: 28; node: stage.node; live: stage.busy && !stage.muted
                       opacity: stage.busy ? 1 : 0; Behavior on opacity { NumberAnimation { duration: Theme.durHover } } }
            MbT { Layout.alignment: Qt.AlignHCenter; visible: stage.hasOutput; px: 11.5; tone: 3
                  text: stage.stereo ? qsTr("Wrong side: the headphones or the cables are swapped. Nothing at all: check the output chosen below.")
                                     : qsTr("%1 plays one channel, so there is no left and right to tell apart.").arg(stage.outputName !== "" ? stage.outputName : qsTr("This output")) }
        }
    }
}
