// SetClockFace.qml - settings-hub-1211: the time on a plinth, as hands (the desktop widget's own plain face in small).
// It turns when the page's clock turns (`nowMs`); it has no timer of its own.
import QtQuick

Item {
    id: f
    property double nowMs: 0
    property bool seconds: false
    readonly property color ink: Theme.mbW
    readonly property date now: new Date(f.nowMs)
    readonly property real d: Math.min(width, height, 108)
    Accessible.ignored: true
    component Hand: Rectangle {
        property real turn: 0
        property real len: 30
        x: f.width / 2 - width / 2; y: f.height / 2 - len; height: len; radius: width / 2; antialiasing: true; color: Theme.mbW
        transform: Rotation { origin.x: width / 2; origin.y: len; angle: turn }
    }
    Repeater { model: 12; delegate: Rectangle { id: mark; required property int index
        readonly property color ink: Theme.mbW
        width: index % 3 === 0 ? 2 : 1; height: index % 3 === 0 ? 8 : 5; radius: 1; antialiasing: true; color: index % 3 === 0 ? mark.ink : Theme.soften(mark.ink, 0.34)
        x: f.width / 2 - width / 2; y: f.height / 2 - f.d / 2
        transform: Rotation { origin.x: width / 2; origin.y: f.d / 2; angle: index * 30 } } }
    Hand { width: 3; len: f.d * 0.26; turn: (f.now.getHours() % 12) * 30 + f.now.getMinutes() / 2 }
    Hand { width: 2; len: f.d * 0.39; turn: f.now.getMinutes() * 6 }
    Hand { visible: f.seconds; width: 1; len: f.d * 0.42; turn: f.now.getSeconds() * 6 }
    Rectangle { anchors.centerIn: parent; width: 7; height: 7; radius: 3.5; color: f.ink }
}
