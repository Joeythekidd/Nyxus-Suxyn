pragma ComponentBehavior: Bound
// SetGestureBoard.qml - gestures-board-1212: every touchpad gesture as a picture, lit when it is on.
//
// The page used to list only the gestures that are set, each with an "On" chip, so there was no way to see what
// is NOT on. Here each gesture is a small drawing (SetPickArt: the fingers on the pad and the way they move) with
// its name and what it does under it; one that is on is drawn bright with the mark along its foot and the word On,
// one that is off is drawn dim with the word Off. It shows; it does not switch: which gestures exist is set in the
// desktop's own configuration, and this page says so.
//   items   [{ n: fingers, dir: "horizontal" | "vertical" | "left" | ..., title, sub, on }]
import QtQuick
import "SetPickArt.js" as SetPickArt

Item {
    id: gb
    property var items: []
    property int tileW: 150
    property int tileH: 70
    implicitHeight: flow.implicitHeight

    Flow {
        id: flow
        width: gb.width
        spacing: Theme.s5
        Repeater {
            model: gb.items
            Item {
                id: tile
                required property var modelData
                readonly property bool on: !!tile.modelData.on
                width: gb.tileW
                height: gb.tileH + Theme.s3 + name.height + Theme.s1 + what.height
                Accessible.role: Accessible.StaticText
                Accessible.name: String(tile.modelData.title) + ", " + (tile.on ? qsTr("On") : qsTr("Off")) + (tile.on ? ", " + String(tile.modelData.sub) : "")

                Item {
                    id: face
                    width: parent.width
                    height: gb.tileH
                    // one surface: no pool; a thin rim, brighter when the gesture is on
                    Rectangle { anchors.fill: parent; radius: Theme.r1; color: "transparent"; antialiasing: true
                                border.width: 1; border.color: Theme.mbA(tile.on ? 0.30 : 0.10) }
                    Canvas {
                        id: art
                        anchors.fill: parent
                        antialiasing: true
                        opacity: tile.on ? 1 : 0.6
                        Accessible.ignored: true
                        readonly property string sig: tile.modelData.n + "-" + tile.modelData.dir + tile.on + width + "x" + height + Theme.mbW
                        onSigChanged: art.requestPaint()
                        onAvailableChanged: if (art.available) art.requestPaint()
                        onPaint: SetPickArt.paint(art.getContext("2d"), art.width, art.height, "gest-" + tile.modelData.n + "-" + tile.modelData.dir, Theme.mbW, tile.on)
                    }
                    MbMark { on: tile.on; under: true }
                }
                MbT {
                    id: name
                    anchors { top: face.bottom; topMargin: Theme.s3 }
                    width: tile.width; elide: Text.ElideRight
                    px: 11; tone: tile.on ? 0 : 2
                    text: String(tile.modelData.title)
                }
                MbT {
                    id: what
                    anchors { top: name.bottom; topMargin: Theme.s1 }
                    width: tile.width - onOff.width - Theme.s2; elide: Text.ElideRight
                    px: 10; tone: 3
                    text: String(tile.modelData.sub)
                }
                // On / Off sits on the line under the picture, at its right end: the drawing stays clear
                MbT {
                    id: onOff
                    anchors { right: parent.right; baseline: what.baseline }
                    px: 9; caps: true; track: 0.12; tone: tile.on ? 0 : 3
                    text: tile.on ? qsTr("On") : qsTr("Off")
                }
            }
        }
    }
}
