pragma ComponentBehavior: Bound
// ShotPinCard — the face of a pinned picture: the shot, a hairline frame, a hover bar (annotate · copy · unpin),
// drag to move, wheel to resize, right-click for opacity. A plain Item so it can be rendered on its own; ShotPin
// puts it in a PanelWindow above everything and turns `dragged` / `zoomed` into the window's position and size.
import QtQuick

Item {
    id: pin

    property string path: ""
    property real fade: 1
    property real zoom: 1
    property real natW: 0
    property real natH: 0
    property bool lost: false            // no picture can be read there: the pin says so, it is not an unseen spot (T-0276)
    readonly property real fitK: Math.min(1, 460 / Math.max(1, Math.max(pin.natW, pin.natH)))
    signal unpinned()
    signal annotate(string path)
    signal copyRequested(string path)
    signal dragged(real dx, real dy)
    signal zoomed(real factor)
    signal faded(real value)
    signal actualSize()

    function menuRows() {
        var rows = [];
        rows.push({ label: qsTr("Annotate"), icon: "pen", action: function () { pin.annotate(pin.path); } });
        rows.push({ label: qsTr("Copy"), icon: "copy", action: function () { pin.copyRequested(pin.path); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Opacity 100%"), icon: "eye", action: function () { pin.faded(1); } });
        rows.push({ label: qsTr("Opacity 70%"), icon: "eye", action: function () { pin.faded(0.7); } });
        rows.push({ label: qsTr("Opacity 40%"), icon: "eye", action: function () { pin.faded(0.4); } });
        rows.push({ label: qsTr("Actual size"), icon: "zoom", action: function () { pin.actualSize(); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Unpin"), icon: "x", danger: true, confirm: false, why: "closes-the-pin", action: function () { pin.unpinned(); } });
        return rows;
    }

    Item {
        anchors.fill: parent
        opacity: pin.fade

        Image {
            id: img
            anchors.fill: parent
            source: pin.path.length ? "file://" + pin.path : ""
            asynchronous: true
            smooth: true
            mipmap: true
            fillMode: Image.Stretch
            onStatusChanged: {
                if (status === Image.Loading || status === Image.Null) return;
                pin.lost = status === Image.Error;
                pin.natW = pin.lost ? 320 : implicitWidth; pin.natH = pin.lost ? 120 : implicitHeight;
            }
        }
        Rectangle {
            visible: pin.lost
            anchors.fill: parent
            color: Theme.soften(Theme.void_, 0.82)
            Column {
                anchors.centerIn: parent
                width: parent.width - 2 * Theme.s4
                MbT { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; px: 13; tone: 0; text: qsTr("This picture cannot be shown") }
                MbT { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideMiddle; px: 12; tone: 2; text: pin.path.replace(/^.*\//, "") }
            }
        }
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.width: Theme.hair
            border.color: Theme.mxBleed ? (pinHov.hovered ? Theme.wineGraph : Theme.wineLine) : pinHov.hovered ? Theme.soften(Theme.weave, 0.9) : Theme.soften(Theme.accFill, Theme.aFocus)   // copper weave: warm hover edge
        }

        // the hover bar
        SmoothRect {
            visible: pinHov.hovered
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: Theme.s3
            width: bar.implicitWidth + 2 * Theme.s3
            height: 28
            radius: Theme.r1
            color: Theme.soften(Theme.void_, 0.82)
            border.width: Theme.hair
            border.color: Theme.mxBleed ? Theme.wineLine : Theme.soften(Theme.seamInk, Theme.aFocus)
            Row {
                id: bar
                anchors.centerIn: parent
                spacing: Theme.s2
                Repeater {
                    model: [{ g: "pen", k: "a", t: qsTr("Annotate") }, { g: "copy", k: "c", t: qsTr("Copy") }, { g: "x", k: "x", t: qsTr("Unpin") }]
                    delegate: Item {
                        id: bt
                        required property var modelData
                        width: 22; height: 22
                        Accessible.role: Accessible.Button
                        Accessible.name: bt.modelData.t
                        KitTip { mx: Theme.mx; hovered: Theme.rose && btHov.hovered; text: bt.modelData.t; alignEnd: true }
                        RoseFace {
                            asRow: true; hot: btHov.hovered; pressed: btTap.pressed
                            anchors.fill: parent
                            radius: Theme.r1 - 2
                            color: Theme.soften(Theme.swLabel, btHov.hovered ? Theme.aRim : 0)
                        }
                        SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: bt.modelData.g; size: 16; color: btHov.hovered ? Theme.swText : Theme.swBody }
                        HoverHandler { id: btHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            id: btTap
                            onTapped: {
                                if (bt.modelData.k === "x") pin.unpinned();
                                else if (bt.modelData.k === "a") pin.annotate(pin.path);
                                else pin.copyRequested(pin.path);
                            }
                        }
                    }
                }
            }
        }

        // T-0266: what it is, at its foot while the pointer is on it: its size, and how large it is shown
        SmoothRect {
            visible: pinHov.hovered && !pin.lost && pin.natW > 0 && pin.width >= 200 && pin.height >= 90
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.margins: Theme.s3
            width: pinSays.width + 2 * Theme.s4
            height: 24
            radius: Theme.r1
            color: Theme.soften(Theme.void_, 0.82)
            border.width: Theme.hair
            border.color: Theme.mxBleed ? Theme.wineLine : Theme.soften(Theme.seamInk, Theme.aFocus)
            Row {
                id: pinSays
                anchors.centerIn: parent
                spacing: Theme.s4
                MbT { px: 12; tone: 0; text: pin.natW + " × " + pin.natH }
                MbT { px: 12; tone: 2; text: Math.round(100 * pin.width / Math.max(1, pin.natW)) + "%" }
            }
        }

        HoverHandler { id: pinHov }
        MouseArea {
            id: drag
            anchors.fill: parent
            z: -1
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            property real gx: 0
            property real gy: 0
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            onPressed: function (m) {
                if (m.button === Qt.RightButton) { Menu.openAtPointer(pin.menuRows(), null, qsTr("Pinned"), 0, 0); return; }
                drag.gx = m.x; drag.gy = m.y;
            }
            onPositionChanged: function (m) {
                if (!drag.pressed || (m.buttons & Qt.LeftButton) === 0) return;
                pin.dragged(m.x - drag.gx, m.y - drag.gy);
            }
            onDoubleClicked: pin.unpinned()
            onWheel: function (w) { pin.zoomed(w.angleDelta.y > 0 ? 1.1 : 1 / 1.1); }
        }
    }
}
