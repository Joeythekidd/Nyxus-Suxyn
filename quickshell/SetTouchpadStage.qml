pragma ComponentBehavior: Bound
// Nyxus Suxyn - THE TRY-IT PAD (touchpad-page-1212). The centre-piece of Settings > Mouse & touchpad.
//
// A drawn touchpad you can use: move over it and a point follows, scroll and the page inside it moves the way
// every window will, tap or click and it says which button the system heard. Nothing here is simulated - the
// pad receives the same pointer, wheel and button events an app receives, after the compositor has applied the
// settings below it - so flipping a choice on this page and trying again is the proof that it took.
//
// It is drawn ON the page's one glass surface (a thin outline, no pool or slab of its own), in white.
// What happens inside it stays inside it: the wheel does not scroll the page while the pointer is over the pad.
import QtQuick

Item {
    id: stage

    property bool cornerZone: false          // right click lives in the pad's bottom right corner (drawn as a faint zone)
    property bool hasTouchpad: true
    // what the pad last heard, for the read-out (and for a test to read)
    property string lastMove: ""
    property string lastScroll: ""
    property string lastClick: ""
    property int scrolls: 0
    property int clicks: 0
    readonly property bool wide: stage.width >= 560

    implicitHeight: stage.wide ? 292 : 292 + Theme.s6 + notes.implicitHeight
    Accessible.role: Accessible.Pane
    Accessible.name: qsTr("Try it: a pad that shows how the pointer, scrolling and clicks behave")

    // ── the pad ──────────────────────────────────────────────────────────
    Item {
        id: pad
        x: Theme.s6
        y: Theme.s5
        width: stage.wide ? Math.min(540, Math.round(stage.width * 0.58)) : stage.width - 2 * Theme.s6
        height: 268

        Rectangle { anchors.fill: parent; radius: Theme.r3; color: "transparent"; antialiasing: true
                    border.width: 1; border.color: Theme.mbA(hov.hovered ? 0.30 : 0.16) }

        // the page inside the pad: lines of "text" that move when you scroll
        Item {
            id: sheet
            anchors { fill: parent; margins: Theme.s6 }
            clip: true
            property real off: 0
            readonly property int pitch: 18
            Repeater {
                model: Math.ceil(sheet.height / sheet.pitch) + 2
                Rectangle {
                    required property int index
                    readonly property int row: index - 1 - Math.floor(sheet.off / sheet.pitch)
                    x: 0
                    y: (index - 1) * sheet.pitch + ((sheet.off % sheet.pitch) + sheet.pitch) % sheet.pitch
                    height: 2; radius: 1
                    // a paragraph shape that travels with the scroll: every sixth line is short, every fifth is a gap
                    width: ((row % 5) + 5) % 5 === 4 ? 0 : Math.round(sheet.width * [0.92, 0.78, 0.86, 0.64, 0.9, 0.5][((row % 6) + 6) % 6])
                    color: Theme.mbA(0.13)
                    // the hint's own band: lines that would cross the words stand down while the hint shows
                    visible: !(hint.visible && Math.abs(y - sheet.height / 2) < 16)
                }
            }
        }

        // right click's corner, when that is how this pad right-clicks
        Rectangle {
            visible: stage.cornerZone && stage.hasTouchpad
            anchors { right: parent.right; bottom: parent.bottom; margins: 1 }
            width: Math.round(parent.width * 0.4); height: Math.round(parent.height * 0.36)
            radius: Theme.r3 - 1; color: Theme.mbA(0.05); antialiasing: true
            MbT { anchors { right: parent.right; bottom: parent.bottom; rightMargin: Theme.s6; bottomMargin: Theme.s5 } text: qsTr("Right click"); px: 10; tone: 3 }
        }

        // which way the page last moved
        MbT {
            id: arrow
            anchors { right: parent.right; top: parent.top; rightMargin: Theme.s6; topMargin: Theme.s5 }
            text: stage.lastScroll
            px: 10.5; tone: 1
            opacity: 0
            SequentialAnimation { id: arrowFade; PropertyAction { target: arrow; property: "opacity"; value: 1 } PauseAnimation { duration: 1400 }
                                  NumberAnimation { target: arrow; property: "opacity"; to: 0; duration: Theme.stillMotion ? 0 : 400 } }
        }

        // the finger
        Rectangle {
            id: finger
            visible: hov.hovered
            width: 10; height: 10; radius: 5; color: Theme.mbW; antialiasing: true
            x: hov.point.position.x - 5; y: hov.point.position.y - 5
            Rectangle { anchors.centerIn: parent; width: 26; height: 26; radius: 13; color: "transparent"; antialiasing: true; border.width: 1; border.color: Theme.mbA(0.22) }
        }

        // a click: a ring that opens where it landed
        Rectangle {
            id: ring
            property real at: 0
            width: 14 + 42 * ring.at; height: width; radius: width / 2
            color: "transparent"; antialiasing: true
            border.width: 1.5; border.color: Theme.mbA(0.9 * (1 - ring.at))
            visible: ring.at > 0 && ring.at < 1
            property real cx: 0
            property real cy: 0
            x: ring.cx - width / 2; y: ring.cy - height / 2
            NumberAnimation { id: ringOpen; target: ring; property: "at"; from: 0.01; to: 1; duration: Theme.stillMotion ? 1 : 420; easing.type: Easing.OutCubic }
        }

        // the hint, until the pad has been used
        MbT {
            id: hint
            anchors.centerIn: parent
            visible: !hov.hovered && stage.scrolls === 0 && stage.clicks === 0
            text: stage.hasTouchpad ? qsTr("Move, scroll, tap and click here") : qsTr("Move, scroll and click here")
            px: 12; tone: 2
        }

        HoverHandler {
            id: hov
            onPointChanged: if (hov.hovered) stage.lastMove = Math.round(hov.point.position.x) + ", " + Math.round(hov.point.position.y)
        }
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            orientation: Qt.Vertical
            target: null
            onWheel: function (ev) {
                var dy = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 120 * 36;
                if (dy === 0) return;
                sheet.off += dy;
                stage.scrolls += 1;
                stage.lastScroll = dy > 0 ? qsTr("The page moved down") : qsTr("The page moved up");
                arrowFade.restart();
                ev.accepted = true;
            }
        }
        TapHandler {
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            gesturePolicy: TapHandler.WithinBounds
            onTapped: function (pt, button) {
                ring.cx = pt.position.x; ring.cy = pt.position.y; ringOpen.restart();
                stage.clicks += 1;
                stage.lastClick = button === Qt.RightButton ? qsTr("Right click") : button === Qt.MiddleButton ? qsTr("Middle click") : qsTr("Left click");
            }
        }
    }

    // ── what it heard ────────────────────────────────────────────────────
    Column {
        id: notes
        x: stage.wide ? pad.x + pad.width + Theme.s6 * 2 : Theme.s6
        y: stage.wide ? pad.y + Theme.s6 : pad.y + pad.height + Theme.s6
        width: stage.width - notes.x - Theme.s6
        spacing: Theme.s5

        MbT {
            width: parent.width; wrapMode: Text.WordWrap
            text: qsTr("This pad gets the same pointer, scroll and clicks your apps get. Change a setting below, then try it again here.")
            px: 12; tone: 1; lineHeight: 1.3
        }
        Repeater {
            model: [
                { k: qsTr("Pointer"), v: hov.hovered ? qsTr("On the pad") : qsTr("Off the pad"), live: hov.hovered },
                { k: qsTr("Scroll"), v: stage.lastScroll !== "" ? stage.lastScroll : qsTr("Not tried yet"), live: stage.scrolls > 0 },
                { k: qsTr("Click"), v: stage.lastClick !== "" ? stage.lastClick : qsTr("Not tried yet"), live: stage.clicks > 0 }
            ]
            Row {
                id: line
                required property var modelData
                spacing: Theme.s4
                MbDot { anchors.verticalCenter: parent.verticalCenter; hollow: !line.modelData.live }
                MbT { anchors.verticalCenter: parent.verticalCenter; text: line.modelData.k; px: 11.5; tone: 2; width: 64 }
                MbT { anchors.verticalCenter: parent.verticalCenter; text: line.modelData.v; px: 11.5; tone: 0 }
            }
        }
    }
}
