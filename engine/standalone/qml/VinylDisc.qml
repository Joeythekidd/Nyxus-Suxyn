// Vinyl deck -- the record, its label and the tonearm.
//
// The disc holds its angle when paused instead of snapping back to zero, so
// resuming continues from where the music stopped. That is the whole reason
// this uses `paused` on a running animator rather than binding `running`.

import QtQuick
import Nyxus.UI

Item {
    id: root

    property string art: ""
    property string seed: ""
    property bool spinning: false
    property int secondsPerTurn: 6

    readonly property real discSize: Math.min(width, height) * 0.86

    // ── the record ───────────────────────────────────────────────────────
    Item {
        id: disc
        width: root.discSize
        height: root.discSize
        anchors.centerIn: parent

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.look("#26221f") }
                GradientStop { position: 0.5; color: Theme.look("#0d0b0a") }
                GradientStop { position: 1.0; color: Theme.look("#1a1614") }
            }
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.07)
        }

        // Grooves. Cheap concentric hairlines -- reads as vinyl without a texture.
        Repeater {
            model: 16
            Rectangle {
                required property int index
                anchors.centerIn: parent
                width: root.discSize * (0.44 + index * 0.0335)
                height: width
                radius: width / 2
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, index % 2 === 0 ? 0.035 : 0.018)
            }
        }

        // A single highlight sweep so the disc catches the light as it turns.
        Rectangle {
            anchors.centerIn: parent
            width: root.discSize
            height: root.discSize
            radius: width / 2
            opacity: 0.16
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0;  color: "transparent" }
                GradientStop { position: 0.42; color: Theme.soften(Theme.accent, 0.0) }
                GradientStop { position: 0.5;  color: Theme.soften(Theme.accent, 0.55) }
                GradientStop { position: 0.58; color: Theme.soften(Theme.accent, 0.0) }
                GradientStop { position: 1.0;  color: "transparent" }
            }
        }

        // The label is the album art.
        MediaArt {
            id: label
            anchors.centerIn: parent
            width: root.discSize * 0.42
            height: width
            radius: width / 2
            art: root.art
            seed: root.seed
        }

        Rectangle {
            anchors.centerIn: parent
            width: root.discSize * 0.44
            height: width
            radius: width / 2
            color: "transparent"
            border.width: 2
            border.color: Qt.rgba(0, 0, 0, 0.55)
        }

        // Spindle hole.
        Rectangle {
            anchors.centerIn: parent
            width: root.discSize * 0.035
            height: width
            radius: width / 2
            color: Theme.look("#0a0807")
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.12)
        }

        // Rotation is advanced per frame rather than by a RotationAnimator.
        // An animator has to be *paused* to hold its angle (stopping snaps the
        // record back to zero), and it cannot be paused while the disc is
        // hidden -- which is the normal state, since Cover is the default view.
        // Driving the angle directly holds position for free and stays silent.
        FrameAnimation {
            running: root.spinning && root.visible
            onTriggered: disc.rotation = (disc.rotation
                          + 360 * frameTime / root.secondsPerTurn) % 360
        }
    }

    // ── tonearm ──────────────────────────────────────────────────────────
    Item {
        id: arm
        width: 16
        height: root.discSize * 0.60
        x: parent.width / 2 + root.discSize * 0.40
        y: parent.height / 2 - root.discSize * 0.48

        transform: Rotation {
            origin.x: arm.width / 2
            origin.y: arm.width / 2
            angle: root.spinning ? 22 : 40
            Behavior on angle { NumberAnimation { duration: 620; easing.type: Easing.InOutCubic } }
        }

        // pivot
        Rectangle {
            width: 16
            height: 16
            radius: 8
            color: Theme.look("#3a3330")
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.18)
        }

        // arm
        Rectangle {
            x: 6
            y: 8
            width: 4
            height: parent.height - 16
            radius: 2
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.look("#cfc6c2") }
                GradientStop { position: 1.0; color: Theme.look("#8a807c") }
            }
        }

        // headshell
        Rectangle {
            x: 1
            y: parent.height - 12
            width: 14
            height: 12
            radius: 3
            color: Theme.look("#d8cfcb")
        }
    }
}
