pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

// The picture of the day as both new widget styles draw it: it fills its place and is cut, never stretched, and its
// corners are the caller's. `broken` says that the file could not be drawn (it is gone, or it is no picture).
Item {
    id: pic
    property string path: ""
    property real tl: Theme.r1
    property real tr: Theme.r1
    property real bl: Theme.r1
    property real br: Theme.r1
    readonly property bool ready: im.status === Image.Ready
    readonly property real ratio: pic.ready && im.implicitHeight > 0 ? im.implicitWidth / im.implicitHeight : 0
    signal broken()
    function url(p) { return p === "" ? "" : "file://" + String(p).split("/").map(encodeURIComponent).join("/"); }
    Item {
        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect { maskEnabled: true; maskSource: hole; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
        Image {
            id: im
            anchors.fill: parent
            source: pic.url(pic.path)
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 1024                                    // enough for the widest place on a screen of twice the points
            asynchronous: true; cache: false; autoTransform: true; mipmap: true; smooth: true
            opacity: pic.ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
            onStatusChanged: if (im.status === Image.Error) pic.broken()
        }
    }
    Rectangle {
        id: hole
        width: pic.width; height: pic.height; visible: false; layer.enabled: true; layer.smooth: true
        topLeftRadius: pic.tl; topRightRadius: pic.tr; bottomLeftRadius: pic.bl; bottomRightRadius: pic.br
    }
}
