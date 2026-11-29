pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// The edit panel: crop shape, straighten, the four adjustments and the filter. Turn / mirror and the verbs
// that decide what happens to the edit (Reset, Cancel, Save a copy) live in the toolbar above it. Everything
// it shows is on `ed` (ViewerEditState), so the preview and the crop overlay follow it with no wiring of
// their own. It writes nothing to disk.
Item {
    id: panel

    required property var ed

    implicitWidth: 288

    // ── scrolling body ──
    Flickable {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        clip: true
        contentWidth: width
        contentHeight: col.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick

        ColumnLayout {
            id: col
            width: body.width
            spacing: Theme.s4

            // ── CROP ──
            AppCap { Layout.fillWidth: true; label: qsTr("Crop") }
            AppSeg {
                small: true
                options: [{ value: "free", label: qsTr("Free") }, { value: "orig", label: qsTr("Original") },
                          { value: "1:1", label: qsTr("Square") }]
                value: panel.ed.ratio
                onSelected: function (v) { panel.pickRatio(v); }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                AppSeg {
                    small: true
                    options: [{ value: "4:3", label: "4:3" }, { value: "3:2", label: "3:2" },
                              { value: "16:9", label: "16:9" }, { value: "5:4", label: "5:4" }]
                    value: panel.ed.ratio
                    onSelected: function (v) { panel.pickRatio(v); }
                }
                Item { Layout.fillWidth: true }
                AppGhost {
                    compact: true
                    icon: "swap"
                    enabled: panel.ed.ratio !== "free" && panel.ed.ratio !== "orig" && panel.ed.ratio !== "1:1"
                    onTapped: { panel.ed.portrait = !panel.ed.portrait; panel.pickRatio(panel.ed.ratio); }
                }
            }

            // ── STRAIGHTEN ──
            AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s3; label: qsTr("Straighten") }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                SetSlider {
                    id: angle
                    Layout.fillWidth: true
                    from: -45; to: 45; snap: 0.1
                    value: panel.ed.angle
                    suffix: "°"
                    format: function (v) { return (Math.round(v * 10) / 10).toFixed(1); }
                    onMoved: function (v) { panel.ed.angle = v; }
                }
            }

            // ── ADJUST ──
            AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s3; label: qsTr("Adjust") }
            Repeater {
                model: [{ k: "bright", label: qsTr("Brightness") }, { k: "contrast", label: qsTr("Contrast") },
                        { k: "sat", label: qsTr("Saturation") }, { k: "warm", label: qsTr("Warmth") }]
                delegate: RowLayout {
                    id: adj
                    required property var modelData
                    readonly property real cur: panel.ed[adj.modelData.k]
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    Text {
                        Layout.preferredWidth: 84
                        text: adj.modelData.label
                        elide: Text.ElideRight
                        color: adj.cur !== 0 ? Theme.text : Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        renderType: Theme.textCrisp
                        TapHandler { onDoubleTapped: panel.ed[adj.modelData.k] = 0 }
                    }
                    SetSlider {
                        Layout.fillWidth: true
                        from: -100; to: 100; snap: 1
                        value: adj.cur * 100
                        onMoved: function (v) { panel.ed[adj.modelData.k] = v / 100; }
                    }
                }
            }

            // ── FILTER ──
            AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s3; label: qsTr("Filter") }
            AppSeg {
                small: true
                options: [{ value: "none", label: qsTr("None") }, { value: "mono", label: qsTr("Mono") },
                          { value: "sepia", label: qsTr("Sepia") }]
                value: panel.ed.filter
                onSelected: function (v) { panel.ed.filter = v; }
            }
        }
    }

    // a ratio chosen (or turned): the crop snaps to it, centred where it was
    function pickRatio(v) {
        panel.ed.ratio = v;
        if (v === "free") return;
        panel.ed.fitRatio(panel.ed.ratioValue(panel.frameAspect), panel.frameAspect);
    }
    property real frameAspect: 1
}
