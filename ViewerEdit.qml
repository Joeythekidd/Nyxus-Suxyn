pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// The edit panel of Photos: turn and mirror, crop shape, straighten, Auto, the light and colour sliders,
// the vignette, and the filters (each filter swatch IS the picture through that filter, drawn by the same
// shader as the preview). Everything it shows lives on `ed` (ViewerEditState), so the preview and the crop
// overlay follow it with no wiring of their own. It writes nothing to disk: the verbs that decide what
// happens to the edit (Revert, Cancel, Save a copy) are on the window's edit bar.
Item {
    id: panel

    required property var ed
    property string source: ""               // the picture on the stage (a file URL Qt can draw)
    property bool canAuto: false             // the histogram is in, so Auto has something to go on
    property string turnText: ""
    signal rotateLeft()
    signal rotateRight()
    signal flipH()
    signal flipV()
    signal autoTapped()

    implicitWidth: 300

    readonly property var lightRows: [{ k: "expo", label: qsTr("Exposure") }, { k: "hi", label: qsTr("Highlights") },
                                      { k: "sh", label: qsTr("Shadows") }, { k: "bright", label: qsTr("Brightness") },
                                      { k: "contrast", label: qsTr("Contrast") }]
    readonly property var colourRows: [{ k: "sat", label: qsTr("Saturation") }, { k: "warm", label: qsTr("Warmth") }]
    readonly property var filters: [{ v: "none", label: qsTr("Original"), code: 0 }, { v: "vivid", label: qsTr("Vivid"), code: 3 },
                                    { v: "fade", label: qsTr("Fade"), code: 4 }, { v: "cool", label: qsTr("Cool"), code: 5 },
                                    { v: "noir", label: qsTr("Noir"), code: 6 }, { v: "mono", label: qsTr("Mono"), code: 1 },
                                    { v: "sepia", label: qsTr("Sepia"), code: 2 }]

    Flickable {
        id: body
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: col.implicitHeight + Theme.s6
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick

        ColumnLayout {
            id: col
            width: body.width - Theme.s2
            spacing: Theme.s3

            // ── TURN ──
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                AppCap { Layout.fillWidth: true; label: panel.turnText.length ? qsTr("Turn · %1").arg(panel.turnText) : qsTr("Turn") }
                AppGhost { compact: true; icon: "rot-l"; onTapped: panel.rotateLeft() }
                AppGhost { compact: true; icon: "rot-r"; onTapped: panel.rotateRight() }
                AppGhost { compact: true; icon: "flip-h"; onTapped: panel.flipH() }
                AppGhost { compact: true; icon: "flip-v"; onTapped: panel.flipV() }
            }

            // ── CROP ──
            AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s2; label: qsTr("Crop") }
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
                    options: [{ value: "4:3", label: panel.ed.portrait ? "3:4" : "4:3" }, { value: "3:2", label: panel.ed.portrait ? "2:3" : "3:2" },
                              { value: "16:9", label: panel.ed.portrait ? "9:16" : "16:9" }, { value: "5:4", label: panel.ed.portrait ? "4:5" : "5:4" }]
                    value: panel.ed.ratio
                    onSelected: function (v) { panel.pickRatio(v); }
                }
                Item { Layout.fillWidth: true }
                AppGhost {
                    compact: true
                    icon: "swap"
                    visible: panel.ed.ratio !== "free" && panel.ed.ratio !== "orig" && panel.ed.ratio !== "1:1"
                    onTapped: { panel.ed.portrait = !panel.ed.portrait; panel.pickRatio(panel.ed.ratio); }
                }
            }

            // ── STRAIGHTEN ──
            AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s2; label: qsTr("Straighten") }
            SetSlider {
                Layout.fillWidth: true
                from: -45; to: 45; snap: 0.1
                value: panel.ed.angle
                suffix: "°"
                format: function (v) { return (Math.round(v * 10) / 10).toFixed(1); }
                onMoved: function (v) { panel.ed.angle = v; }
            }

            // ── LIGHT ──
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                spacing: Theme.s2
                AppCap { Layout.fillWidth: true; label: qsTr("Light") }
                AppGhost {
                    compact: true
                    icon: "adjust"
                    mark: qsTr("Auto")
                    visible: panel.canAuto
                    onTapped: panel.autoTapped()
                }
            }
            Repeater {
                model: panel.lightRows
                delegate: PhotosSliderRow { required property var modelData; ed: panel.ed; k: modelData.k; label: modelData.label }
            }

            // ── COLOUR ──
            AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s2; label: qsTr("Colour") }
            Repeater {
                model: panel.colourRows
                delegate: PhotosSliderRow { required property var modelData; ed: panel.ed; k: modelData.k; label: modelData.label }
            }

            // ── EFFECTS ──
            AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s2; label: qsTr("Effects") }
            PhotosSliderRow { ed: panel.ed; k: "vig"; label: qsTr("Vignette"); from: 0 }

            // ── FILTERS: each swatch is the picture itself through that filter ──
            AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s2; label: qsTr("Filters") }
            Grid {
                Layout.fillWidth: true
                columns: 4
                spacing: Theme.s2
                readonly property real cell: Math.floor((col.width - 3 * Theme.s2) / 4)
                Repeater {
                    model: panel.filters
                    delegate: Item {
                        id: sw
                        required property var modelData
                        readonly property bool on: panel.ed.filter === sw.modelData.v
                        width: parent.cell
                        height: parent.cell + Theme.s5
                        Image {
                            id: swImg
                            visible: false
                            source: panel.source
                            sourceSize: Qt.size(160, 160)
                            asynchronous: true
                            autoTransform: true
                        }
                        // the filter itself (the whole picture squeezed into the square), then the tile shader
                        // crops it back to its own shape and rounds it
                        ShaderEffect {
                            id: swFilt
                            width: sw.width; height: sw.width
                            property var source: swImg
                            property real bright: 0
                            property real contrast: 0
                            property real sat: 0
                            property real warm: 0
                            property real filt: sw.modelData.code
                            property real expo: 0
                            property real hi: 0
                            property real sh: 0
                            fragmentShader: Qt.resolvedUrl("shaders/viewer_adjust.frag.qsb")
                        }
                        ShaderEffectSource {   // pixel-lint: soft — filter swatch preview of a photo: content, drawn by the adjust shader
                            id: swSrc
                            visible: false
                            sourceItem: swFilt
                            hideSource: true
                        }
                        ShaderEffect {
                            width: sw.width; height: sw.width
                            property var source: swSrc
                            property size size: Qt.size(width, height)
                            property real radius: Theme.r2
                            property real srcAspect: swImg.implicitHeight > 0 ? swImg.implicitWidth / swImg.implicitHeight : 1
                            property real dim: 0
                            property real fit: 0
                            fragmentShader: Qt.resolvedUrl("shaders/photos_tile.frag.qsb")
                        }
                        SmoothRect {
                            width: sw.width; height: sw.width
                            radius: Theme.r2
                            color: "transparent"
                            border.width: sw.on ? 2 : 1
                            border.color: sw.on ? Theme.accent : Theme.soften(Theme.text, Theme.aWash)
                        }
                        Text {
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: sw.modelData.label
                            color: sw.on ? Theme.text : Theme.textMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            font.weight: sw.on ? Font.DemiBold : Font.Normal
                            renderType: Theme.textCrisp
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: panel.ed.filter = sw.modelData.v }
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                wrapMode: Text.WordWrap
                text: qsTr("Hold \\ (or the eye on the bar) to see the original. Double-click a slider's name to reset it.")
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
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
