import QtQuick

// SetSwitch — the LIT SWITCH (settings redesign 2026-11-22, approved mockup).
// A slot with a pip strip: off = dim pips on the right and a dim knob; on =
// the knob slides over, lit in the look's accent, pips light on the left, a
// soft halo. Same API as before (key / defaultValue / checked / tone /
// toggled / pending / failed / activate()) — only the drawing changed.
Item {
    id: sw

    property string key: ""
    property bool defaultValue: false

    property bool checked: sw.key !== ""
                           ? SettingsStore.boolValue(sw.key, sw.defaultValue)
                           : false

    property real tone: 0.35
    readonly property color markOn: FaceKit.l5
    readonly property color markFocus: FaceKit.l0
    readonly property color markPeak: FaceKit.l6

    signal toggled(bool value)

    property bool pending: false
    property bool failed: false

    implicitWidth: 50
    implicitHeight: 26
    opacity: sw.enabled ? 1.0 : 0.4

    function activate() {
        if (!sw.enabled)
            return;
        var next = !sw.checked;
        if (sw.key !== "")
            SettingsStore.setValue(sw.key, next);
        sw.toggled(next);
        DiagnosticBus.logSwitch(sw.key, next);
    }

    // halo under the slot when lit
    Rectangle {
        anchors.fill: parent
        anchors.margins: -3
        radius: height / 2
        color: "transparent"
        border.width: 3
        border.color: FaceKit.a(sw.markOn, sw.checked ? 0.16 : 0)
        Behavior on border.color { ColorAnimation { duration: Theme.durQuick } }
    }

    Rectangle {
        id: track
        anchors.fill: parent
        radius: height / 2
        color: sw.checked ? FaceKit.mix(FaceKit.void_, sw.markOn, 0.22) : FaceKit.void_
        border.width: 1
        border.color: !sw.enabled ? FaceKit.a(FaceKit.seam, 0.4)
                      : sw.checked ? sw.markOn
                      : FaceKit.a(FaceKit.seam, hov.hovered ? 0.95 : 0.7)
        Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        Behavior on border.color { ColorAnimation { duration: Theme.durQuick } }

        // pip strip (the lit-switch detail): sits opposite the knob
        Row {
            id: pips
            spacing: 2
            height: 6
            y: (parent.height - height) / 2
            x: sw.checked ? 9 : parent.width - width - 9
            Behavior on x { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
            Repeater {
                model: 5
                delegate: Rectangle {
                    width: 2; height: 6
                    color: sw.checked ? sw.markOn : FaceKit.a(FaceKit.seam, 0.5)
                    Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                }
            }
        }

        Rectangle {
            id: knob
            width: parent.height - 8
            height: width
            radius: width / 2
            y: 4
            x: sw.checked ? parent.width - width - 4 : 4
            color: sw.checked ? sw.markPeak : FaceKit.dim
            border.width: 1
            border.color: sw.checked ? FaceKit.a(sw.markFocus, 0.9) : "transparent"
            scale: tap.pressed ? 0.9 : 1.0
            Behavior on x { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
            Behavior on scale { NumberAnimation { duration: 80 } }
        }
    }

    HoverHandler {
        id: hov
        enabled: sw.enabled
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        id: tap
        enabled: sw.enabled
        onTapped: sw.activate()
    }

    focus: false
    activeFocusOnTab: sw.enabled
    Keys.onSpacePressed: sw.activate()
    Keys.onReturnPressed: sw.activate()

    Rectangle {
        anchors.fill: track
        anchors.margins: -2
        color: "transparent"
        visible: sw.activeFocus && sw.enabled
        border.width: 2
        border.color: FaceKit.a(sw.markFocus, 0.8)
        radius: height / 2
    }

    StatusPip {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: -2
        anchors.topMargin: -3
        kind: sw.failed ? "amber" : (sw.pending ? "ice" : "off")
        pulse: sw.pending || sw.failed
        z: 8
    }
}
