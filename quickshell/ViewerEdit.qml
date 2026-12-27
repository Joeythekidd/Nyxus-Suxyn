pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "PhotoEditMath.js" as M
import "ShotDoc.js" as Doc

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
    property var detail: null                // the window's link to the Detail helper (PhotoEditDetail)
    property bool peek: false                // the original is held
    property int rot: 0                      // the window's quarter turns and mirror (the loupe stands as the picture does)
    property bool mirrorH: false
    property bool mirrorV: false
    signal rotateLeft()
    signal rotateRight()
    signal flipH()
    signal flipV()
    signal autoTapped()

    implicitWidth: 300

    // the sections, each with its own sign; one is open at a time (ed.page)
    readonly property var sections: [
        { v: "crop", icon: "crop", label: qsTr("Crop") }, { v: "light", icon: "sun", label: qsTr("Light") },
        { v: "colour", icon: "drop", label: qsTr("Colour") }, { v: "detail", icon: "search", label: qsTr("Detail") },
        { v: "filters", icon: "layers", label: qsTr("Filters") },
        { v: "markup", icon: "pen", label: qsTr("Markup") }, { v: "retouch", icon: "brush", label: qsTr("Retouch") }]
    readonly property string sectionName: { for (var i = 0; i < panel.sections.length; i++) if (panel.sections[i].v === panel.ed.page) return panel.sections[i].label; return ""; }
    readonly property bool more: panel.ed.more[panel.ed.page] === true
    readonly property var markTools: [
        { v: "select", icon: "cur", label: qsTr("Select and move"), keyName: "V" },
        { v: "ink", icon: "pen", label: qsTr("Pen"), keyName: "P" },
        { v: "high", icon: "shot-highlight", label: qsTr("Highlighter"), keyName: "G" },
        { v: "arrow", icon: "shot-arrow", label: qsTr("Arrow"), keyName: "A" },
        { v: "rect", icon: "shot-rect", label: qsTr("Box"), keyName: "R" },
        { v: "text", icon: "type", label: qsTr("Text"), keyName: "T" },
        { v: "hide", icon: "eye-off", label: qsTr("Hide"), keyName: "H" }]
    readonly property var markToolsMore: [
        { v: "marker", icon: "brush", label: qsTr("Marker"), keyName: "M" },
        { v: "line", icon: "shot-line", label: qsTr("Line"), keyName: "L" },
        { v: "ellipse", icon: "shot-ellipse", label: qsTr("Oval"), keyName: "O" },
        { v: "step", icon: "shot-step", label: qsTr("Numbered step"), keyName: "N" },
        { v: "stamp", icon: "star", label: qsTr("Stamp"), keyName: "S" }]
    signal watermark()
    readonly property var markHints: ({
        select: qsTr("Click a mark to select it. Drag to move it, the squares to size it, the round handle to turn it."),
        ink: qsTr("Draw. The line follows your hand: slower is fuller, and a pen's pressure is used."),
        marker: qsTr("Draw with a broad felt tip of one width."),
        high: qsTr("Draw over what should stand out. The picture shows through."),
        step: qsTr("Click to put down 1, 2, 3 … in order."),
        stamp: qsTr("Pick a sign, then click where it goes."),
        line: qsTr("Drag a straight line. Shift keeps it on 15°."),
        arrow: qsTr("Drag from the tail to the point. Shift keeps it on 15°."),
        rect: qsTr("Drag a box. Shift makes it square."),
        ellipse: qsTr("Drag an oval. Shift makes it a circle."),
        text: qsTr("Click where the text goes and type. Click away, or press Esc, when it is done."),
        hide: qsTr("Drag over what nobody should see. In the saved picture it is gone for good. Solid covers it in black.") })

    readonly property var lightRows: [{ k: "expo", label: qsTr("Exposure") }, { k: "hi", label: qsTr("Highlights") },
                                      { k: "sh", label: qsTr("Shadows") }, { k: "bright", label: qsTr("Brightness") },
                                      { k: "contrast", label: qsTr("Contrast") }]
    readonly property var colourRows: [{ k: "sat", label: qsTr("Saturation") }, { k: "vib", label: qsTr("Vibrance") },
                                       { k: "warm", label: qsTr("Warmth") }, { k: "tint", label: qsTr("Tint") }]
    readonly property var colourNames: [qsTr("Red"), qsTr("Orange"), qsTr("Yellow"), qsTr("Green"), qsTr("Aqua"), qsTr("Blue"), qsTr("Purple"), qsTr("Magenta")]
    readonly property int cs: panel.ed.colourSel
    readonly property var filters: [{ v: "none", label: qsTr("Original"), code: 0 }, { v: "vivid", label: qsTr("Vivid"), code: 3 },
                                    { v: "fade", label: qsTr("Fade"), code: 4 }, { v: "cool", label: qsTr("Cool"), code: 5 },
                                    { v: "noir", label: qsTr("Noir"), code: 6 }, { v: "mono", label: qsTr("Mono"), code: 1 },
                                    { v: "sepia", label: qsTr("Sepia"), code: 2 }]

    // a tool button of the markup section
    component ToolBtn: PhotosBtn {
        id: tbn
        required property var modelData
        icon: tbn.modelData.icon
        on: panel.ed.markTool === tbn.modelData.v
        tip: qsTr("%1 (%2)").arg(tbn.modelData.label).arg(tbn.modelData.keyName)
        Accessible.role: Accessible.RadioButton
        Accessible.name: tbn.modelData.label
        Accessible.checkable: true
        Accessible.checked: tbn.on
        Accessible.onPressAction: tbn.tapped()
        onTapped: panel.ed.pickMarkTool(tbn.modelData.v)
    }
    component Note: Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        color: Theme.swaTextLabel
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        renderType: Theme.textCrisp
    }
    // a slider for a number that is not a plain property of the session (one of the eight colours, a hue)
    component ValRow: RowLayout {
        id: vr
        property string label: ""
        property real value: 0
        property real from: -100
        property real to: 100
        property real zero: 0
        property color swatch: "transparent"
        signal picked(real v)
        Layout.fillWidth: true
        spacing: Theme.s3
        Text {
            Layout.preferredWidth: Math.round((vr.swatch.a > 0 ? 62 : 84) * Math.max(1, Theme.typeScale))
            textFormat: Text.PlainText
            text: vr.label
            elide: Text.ElideRight
            color: vr.value !== vr.zero ? Theme.swaTextValue : Theme.swaTextSoft
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            font.weight: vr.value !== vr.zero ? Font.DemiBold : Font.Normal
            renderType: Theme.textCrisp
            TapHandler { onDoubleTapped: vr.picked(vr.zero) }
        }
        Rectangle {
            visible: vr.swatch.a > 0
            Layout.preferredWidth: 14; Layout.preferredHeight: 14
            radius: 7
            color: vr.swatch
            border.width: 1
            border.color: Theme.soften(Theme.swaWashInk, 0.5)
        }
        SetSlider {
            Layout.fillWidth: true
            from: vr.from; to: vr.to; snap: 1
            value: vr.value
            onMoved: function (v) { vr.picked(v); }
        }
    }
    component Head: Text {
        Layout.fillWidth: true
        Layout.topMargin: Theme.s3
        textFormat: Text.PlainText
        color: Theme.swaTextLabel
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        font.weight: Font.DemiBold
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 0.8
        renderType: Theme.textCrisp
    }
    // "More": the rest of a section, one press away, and it stays open
    component MoreBtn: AppGhost {
        visible: !panel.more
        compact: true
        icon: "chevd"
        mark: qsTr("More")
        onTapped: panel.ed.showMore(panel.ed.page)
    }

    // ── the strip: one sign per section, a dot where something was changed ──
    readonly property real pad: Theme.s3          // the panel's text stays clear of the stage's glow at its left edge
    Row {
        id: strip
        x: panel.pad
        spacing: Theme.s1
        Repeater {
            model: panel.sections
            delegate: PhotosBtn {
                id: sb
                required property var modelData
                icon: sb.modelData.icon
                on: panel.ed.page === sb.modelData.v
                tip: sb.modelData.label
                Accessible.role: Accessible.PageTab
                Accessible.name: panel.ed.sectionChanged(sb.modelData.v) ? qsTr("%1, changed").arg(sb.modelData.label) : sb.modelData.label
                Accessible.onPressAction: sb.tapped()
                onTapped: panel.ed.page = sb.modelData.v
                Rectangle {
                    visible: panel.ed.sectionChanged(sb.modelData.v)
                    anchors.right: parent.right; anchors.top: parent.top
                    anchors.rightMargin: Theme.s2; anchors.topMargin: Theme.s2
                    width: 6; height: 6; radius: 3
                    color: Theme.swaAccInk
                }
            }
        }
    }
    RowLayout {
        id: headRow
        anchors.top: strip.bottom
        anchors.topMargin: Theme.s3
        x: panel.pad
        width: parent.width - Theme.s2 - panel.pad
        spacing: Theme.s2
        Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: panel.sectionName
            elide: Text.ElideRight
            color: Theme.swaTextValue
            font.family: Theme.fUiTitle
            font.pixelSize: Theme.tBody + 2
            font.weight: Font.DemiBold
            renderType: Theme.textCrisp
        }
        AppGhost {
            visible: panel.ed.sectionChanged(panel.ed.page)
            compact: true
            icon: "undo"
            mark: qsTr("Reset")
            onTapped: panel.ed.resetSection(panel.ed.page)
        }
    }

    Flickable {
        id: body
        anchors.top: headRow.bottom
        anchors.topMargin: Theme.s3
        anchors.bottom: parent.bottom
        x: panel.pad
        width: parent.width - panel.pad
        clip: true
        contentWidth: width
        contentHeight: col.implicitHeight + Theme.s6
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick

        ColumnLayout {
            id: col
            width: body.width - Theme.s2
            spacing: Theme.s3

            // ══ CROP ══
            ColumnLayout {
                visible: panel.ed.page === "crop"
                Layout.fillWidth: true
                spacing: Theme.s3
                // ── CROP ──
                AppCap { Layout.fillWidth: true; label: qsTr("Shape") }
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
                        options: [{ value: "4:3", label: "4:3" }, { value: "3:2", label: "3:2" }, { value: "16:9", label: "16:9" }, { value: "5:4", label: "5:4" }]
                        value: panel.ed.portrait ? "" : panel.ed.ratio
                        onSelected: function (v) { panel.ed.portrait = false; panel.pickRatio(v); }
                    }
                    Item { Layout.fillWidth: true }
                    AppGhost {
                        compact: true
                        icon: "swap"
                    Accessible.name: qsTr("Swap")
                        visible: panel.ed.ratio !== "free" && panel.ed.ratio !== "orig" && panel.ed.ratio !== "1:1"
                        onTapped: { panel.ed.portrait = !panel.ed.portrait; panel.pickRatio(panel.ed.ratio); }
                    }
                }
                // the same four upright (3:4, 2:3, 9:16, 4:5), in plain sight
                AppSeg {
                    small: true
                    options: [{ value: "4:3", label: "3:4" }, { value: "3:2", label: "2:3" }, { value: "16:9", label: "9:16" }, { value: "5:4", label: "4:5" }]
                    value: panel.ed.portrait ? panel.ed.ratio : ""
                    onSelected: function (v) { panel.ed.portrait = true; panel.pickRatio(v); }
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

                // ── TURN ──
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s2; label: panel.turnText.length ? qsTr("Turn · %1").arg(panel.turnText) : qsTr("Turn") }
                    AppGhost { compact: true; icon: "rot-l"; tip: qsTr("Turn left (L)"); Accessible.name: tip; onTapped: panel.rotateLeft() }
                    AppGhost { compact: true; icon: "rot-r"; tip: qsTr("Turn right (R)"); Accessible.name: tip; onTapped: panel.rotateRight() }
                    AppGhost { compact: true; icon: "flip-h"; tip: qsTr("Mirror across (H)"); tipEnd: true; Accessible.name: tip; onTapped: panel.flipH() }
                    AppGhost { compact: true; icon: "flip-v"; tip: qsTr("Mirror down (V)"); tipEnd: true; Accessible.name: tip; onTapped: panel.flipV() }
                }
                Note { Layout.topMargin: Theme.s2; text: qsTr("Drag inside the frame to move it, a corner or an edge to size it.") }
                MoreBtn {}
                ColumnLayout {
                    visible: panel.more
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    // ── PERSPECTIVE: one edge is made longer, so the frame stays full ──
                    Head { text: qsTr("Perspective") }
                    PhotosSliderRow { ed: panel.ed; k: "persV"; label: qsTr("Upright") }
                    PhotosSliderRow { ed: panel.ed; k: "persH"; label: qsTr("Sideways") }
                    // a photographed page, a sign, a screen: its four corners are named and it is laid flat
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        AppGhost {
                            compact: true
                            text: panel.ed.quadEdit ? qsTr("Cancel") : panel.ed.paged ? qsTr("Undo page corners") : qsTr("Page corners…")
                            onTapped: { if (panel.ed.quadEdit) panel.ed.quadEdit = false; else if (panel.ed.paged) panel.ed.clearQuad(); else panel.ed.quadEdit = true; }
                        }
                        AppGhost {
                            compact: true
                            visible: panel.ed.quadEdit
                            on: true
                            text: qsTr("Straighten the page")
                            onTapped: panel.ed.applyQuad(panel.frameAspect)
                        }
                        Item { Layout.fillWidth: true }
                    }
                    Note { visible: panel.ed.quadEdit; text: qsTr("Drag the four dots onto the corners of the page, then press Straighten the page.") }
                    // ── SIZES FOR COMMON USES: the shape and the saved size in one press ──
                    Head { text: qsTr("Made for") }
                    Flow {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 10            // (its one-row width is not what the panel is sized by)
                        spacing: Theme.s2
                        Repeater {
                            model: [{ label: qsTr("Square post"), r: "1:1", p: false, px: 1080 }, { label: qsTr("Story 9:16"), r: "16:9", p: true, px: 1920 },
                                    { label: qsTr("Portrait post 4:5"), r: "5:4", p: true, px: 1350 }, { label: qsTr("Screen 1920"), r: "16:9", p: false, px: 1920 },
                                    { label: qsTr("4K screen"), r: "16:9", p: false, px: 3840 }, { label: qsTr("Print 6 × 4"), r: "3:2", p: false, px: 0 }]
                            delegate: AppGhost {
                                required property var modelData
                                compact: true
                                text: modelData.label
                                on: panel.ed.ratio === modelData.r && panel.ed.portrait === modelData.p && panel.ed.resize === modelData.px && (modelData.px > 0 || panel.ed.ratio !== "1:1")
                                onTapped: { panel.ed.portrait = modelData.p; panel.pickRatio(modelData.r); panel.ed.resize = modelData.px; panel.ed.pct = 100; }
                            }
                        }
                    }
                    // ── SIZE ──
                    Head { text: qsTr("Saved size") }
                    ValRow {
                        label: qsTr("Percent"); from: 5; to: 200; zero: 100
                        value: panel.ed.pct
                        onPicked: function (v) { panel.ed.pct = Math.round(v); panel.ed.resize = 0; }
                    }
                    ValRow {
                        label: qsTr("Pixels"); from: 0; to: 6000; zero: 0
                        value: panel.ed.resize
                        onPicked: function (v) { panel.ed.resize = Math.round(v / 20) * 20; if (panel.ed.resize > 0) panel.ed.pct = 100; }
                    }
                    Note {
                        visible: !!panel.detail && panel.detail.resultW > 0
                        text: !!panel.detail ? (panel.ed.resize > 0 ? qsTr("Saves as %1 × %2 px. Pixels is the long side; it only makes a picture smaller.") : qsTr("Saves as %1 × %2 px.")).arg(panel.detail.resultW).arg(panel.detail.resultH) : ""
                    }
                    // ── THE FINISH: a mat, rounded corners, a canvas of another shape ──
                    Head { text: qsTr("Border and canvas") }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 150
                        radius: Theme.r2
                        color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                        Image {
                            anchors.fill: parent
                            anchors.margins: Theme.s2
                            source: !!panel.detail ? panel.detail.resultUrl : ""
                            fillMode: Image.PreserveAspectFit
                            asynchronous: false
                            cache: false
                            smooth: true
                        }
                        Accessible.role: Accessible.Graphic
                        Accessible.name: qsTr("The picture as it will be saved")
                    }
                    PhotosSliderRow { ed: panel.ed; k: "border"; label: qsTr("Border"); from: 0 }
                    PhotosSliderRow { ed: panel.ed; k: "corners"; label: qsTr("Corners"); from: 0 }
                    Head { text: qsTr("Canvas") }
                    AppSeg {
                        small: true
                        options: [{ value: "none", label: qsTr("Off") }, { value: "1:1", label: "1:1" }, { value: "4:5", label: "4:5" },
                                  { value: "16:9", label: "16:9" }, { value: "9:16", label: "9:16" }]
                        value: panel.ed.canvas
                        onSelected: function (v) { panel.ed.canvas = v; }
                    }
                    AppSeg {
                        small: true
                        visible: panel.ed.border > 0 || panel.ed.canvas !== "none"
                        options: [{ value: "#ffffff", label: qsTr("White") }, { value: "#000000", label: qsTr("Black") }, { value: "blur", label: qsTr("Blurred") }]
                        value: panel.ed.fill
                        onSelected: function (v) { panel.ed.fill = v; }
                    }
                    Note {
                        visible: panel.ed.corners > 0 && panel.ed.border === 0 && panel.ed.canvas === "none"
                        text: qsTr("Round corners by themselves are see-through in a PNG; a JPEG fills them with white.")
                    }
                }
            }

            // ══ LIGHT ══
            ColumnLayout {
                visible: panel.ed.page === "light"
                Layout.fillWidth: true
                spacing: Theme.s3
                // the picture as it stands now, counted live
                PhotoEditScope {
                    Layout.fillWidth: true
                    ed: panel.ed
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    AppGhost {
                        compact: true
                        icon: "adjust"
                        mark: qsTr("Auto")
                        visible: panel.canAuto
                        onTapped: panel.autoTapped()
                    }
                    Item { Layout.fillWidth: true }
                    AppGhost {
                        compact: true
                        icon: "histogram"
                        mark: qsTr("Clipping")
                        on: panel.ed.clipShow
                        tip: qsTr("Paint what is burnt out red and what is crushed blue on the picture (J)")
                        onTapped: panel.ed.clipShow = !panel.ed.clipShow
                    }
                }
                Repeater {
                    model: panel.lightRows
                    delegate: PhotosSliderRow { required property var modelData; ed: panel.ed; k: modelData.k; label: modelData.label }
                }
                MoreBtn {}
                ColumnLayout {
                    visible: panel.more
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    PhotosSliderRow { ed: panel.ed; k: "whites"; label: qsTr("Whites") }
                    PhotosSliderRow { ed: panel.ed; k: "blacks"; label: qsTr("Blacks") }
                    Head { text: qsTr("Curve") }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        AppSeg {
                            small: true
                            options: [{ value: "m", label: qsTr("All") }, { value: "r", label: qsTr("Red") },
                                      { value: "g", label: qsTr("Green") }, { value: "b", label: qsTr("Blue") }]
                            value: panel.ed.curveChan
                            onSelected: function (v) { panel.ed.curveChan = v; }
                        }
                        Item { Layout.fillWidth: true }
                        AppGhost {
                            compact: true
                            icon: "undo"
                            tip: qsTr("Make this curve straight again")
                            visible: !M.straight(panel.ed.curve[panel.ed.curveChan])
                            onTapped: panel.ed.curve = M.resetChannel(panel.ed.curve, panel.ed.curveChan)
                        }
                    }
                    PhotoEditCurve { Layout.fillWidth: true; ed: panel.ed }
                    Note { text: qsTr("Press on the line to put a point there, and drag it. A double-click on a point, or dragging it well off the square, takes it away.") }
                }
            }

            // ══ COLOUR ══
            ColumnLayout {
                visible: panel.ed.page === "colour"
                Layout.fillWidth: true
                spacing: Theme.s3
                Repeater {
                    model: panel.colourRows
                    delegate: PhotosSliderRow { required property var modelData; ed: panel.ed; k: modelData.k; label: modelData.label }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    AppGhost {
                        compact: true
                        icon: "picker"
                        mark: qsTr("Pick grey")
                        on: panel.ed.pickWb
                        tip: qsTr("Then press on something in the picture that should be grey or white")
                        onTapped: panel.ed.pickWb = !panel.ed.pickWb
                    }
                    Item { Layout.fillWidth: true }
                }
                Note { visible: panel.ed.pickWb; text: qsTr("Press on something in the picture that should be grey or white. Warmth and Tint are set so that it is.") }
                MoreBtn {}
                ColumnLayout {
                    visible: panel.more
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Head { text: qsTr("Each colour") }
                    // the eight colours are content, not interface: each dot is the colour it changes
                    Row {
                        spacing: Theme.s1
                        Repeater {
                            model: M.COLOURS
                            delegate: Item {
                                id: cdot
                                required property var modelData
                                required property int index
                                readonly property bool on: panel.cs === cdot.index
                                readonly property bool used: panel.ed.hslH[cdot.index] !== 0 || panel.ed.hslS[cdot.index] !== 0 || panel.ed.hslL[cdot.index] !== 0
                                                             || (panel.ed.bw && panel.ed.bwMix[cdot.index] !== 0)
                                width: 28; height: 28
                                activeFocusOnTab: true
                                Accessible.role: Accessible.RadioButton
                                Accessible.name: cdot.used ? qsTr("%1, changed").arg(panel.colourNames[cdot.index]) : panel.colourNames[cdot.index]
                                Accessible.checkable: true
                                Accessible.checked: cdot.on
                                Accessible.onPressAction: panel.ed.colourSel = cdot.index
                                Keys.onSpacePressed: panel.ed.colourSel = cdot.index
                                Keys.onReturnPressed: panel.ed.colourSel = cdot.index
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: cdot.on ? 14 : 18; height: width; radius: width / 2
                                    color: M.swatch(cdot.modelData.hue)
                                    border.width: 1
                                    border.color: Theme.soften(Theme.swaWashInk, 0.5)
                                    antialiasing: true
                                }
                                Rectangle {
                                    visible: cdot.on || cdot.activeFocus
                                    anchors.fill: parent
                                    radius: width / 2
                                    color: "transparent"
                                    border.width: 2
                                    border.color: Theme.swaAccInk
                                    antialiasing: true
                                }
                                Rectangle {
                                    visible: cdot.used && !cdot.on
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    width: 4; height: 4; radius: 2
                                    color: Theme.swaAccInk
                                }
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: panel.ed.colourSel = cdot.index }
                            }
                        }
                    }
                    ValRow { visible: !panel.ed.bw; label: qsTr("Hue"); value: panel.ed.hslH[panel.cs] * 100; onPicked: function (v) { panel.ed.setAt("hslH", panel.cs, v / 100); } }
                    ValRow { visible: !panel.ed.bw; label: qsTr("Strength"); value: panel.ed.hslS[panel.cs] * 100; onPicked: function (v) { panel.ed.setAt("hslS", panel.cs, v / 100); } }
                    ValRow { visible: !panel.ed.bw; label: qsTr("Lightness"); value: panel.ed.hslL[panel.cs] * 100; onPicked: function (v) { panel.ed.setAt("hslL", panel.cs, v / 100); } }
                    ValRow { visible: panel.ed.bw; label: qsTr("Mix"); value: panel.ed.bwMix[panel.cs] * 100; onPicked: function (v) { panel.ed.setAt("bwMix", panel.cs, v / 100); } }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        AppGhost {
                            compact: true
                            mark: qsTr("Black and white")
                            on: panel.ed.bw
                            onTapped: panel.ed.bw = !panel.ed.bw
                        }
                        Item { Layout.fillWidth: true }
                    }
                    Note { visible: panel.ed.bw; text: qsTr("Mix says how light each colour comes out: pick a colour above and move it.") }
                    Head { text: qsTr("Split toning") }
                    ValRow { label: qsTr("Shadows"); from: 0; to: 360; zero: 220; swatch: Qt.hsva(panel.ed.splitSH / 360, 0.85, 0.95, 1); value: panel.ed.splitSH; onPicked: function (v) { panel.ed.splitSH = v; } }
                    ValRow { label: qsTr("Strength"); from: 0; value: panel.ed.splitSS * 100; onPicked: function (v) { panel.ed.splitSS = v / 100; } }
                    ValRow { label: qsTr("Highlights"); from: 0; to: 360; zero: 40; swatch: Qt.hsva(panel.ed.splitHH / 360, 0.85, 0.95, 1); value: panel.ed.splitHH; onPicked: function (v) { panel.ed.splitHH = v; } }
                    ValRow { label: qsTr("Strength"); from: 0; value: panel.ed.splitHS * 100; onPicked: function (v) { panel.ed.splitHS = v / 100; } }
                    ValRow { label: qsTr("Balance"); value: panel.ed.splitBal * 100; onPicked: function (v) { panel.ed.splitBal = v / 100; } }
                }
            }

            // ══ DETAIL: judged at 100 % in the loupe; the helper makes it for the preview and the file alike ══
            // ── Retouch: brushes that go into the picture itself, before everything else ──
            ColumnLayout {
                visible: panel.ed.page === "retouch"
                Layout.fillWidth: true
                spacing: Theme.s3
                readonly property string tool: panel.ed.rtTool
                PhotoEditLoupe {
                    Layout.fillWidth: true
                    ed: panel.ed
                    link: panel.detail
                    peek: panel.peek
                    rot: panel.rot
                    flipH: panel.mirrorH
                    flipV: panel.mirrorV
                }
                AppSeg {
                    small: true
                    options: [{ value: "heal", label: qsTr("Spot") }, { value: "clone", label: qsTr("Clone") }, { value: "redeye", label: qsTr("Red eye") }]
                    value: panel.ed.rtTool
                    onSelected: function (v) { panel.ed.rtTool = v; }
                }
                AppSeg {
                    small: true
                    options: [{ value: "skin", label: qsTr("Skin") }, { value: "eyes", label: qsTr("Eyes") }, { value: "teeth", label: qsTr("Teeth") }]
                    value: panel.ed.rtTool
                    onSelected: function (v) { panel.ed.rtTool = v; }
                }
                ValRow {
                    label: qsTr("Size"); from: 1; to: 100; zero: 1
                    value: Math.round(Math.sqrt((panel.ed.rtSize - 0.002) / 0.118) * 99) + 1
                    onPicked: function (v) { var t = (Math.round(v) - 1) / 99; panel.ed.rtSize = 0.002 + 0.118 * t * t; }
                }
                ValRow {
                    visible: panel.ed.rtTool === "clone"
                    label: qsTr("Strength"); from: 5; to: 100; zero: 100
                    value: Math.round(panel.ed.rtClone * 100)
                    onPicked: function (v) { panel.ed.rtClone = Math.round(v) / 100; }
                }
                ValRow {
                    visible: panel.ed.rtTool === "skin" || panel.ed.rtTool === "eyes" || panel.ed.rtTool === "teeth"
                    label: qsTr("Strength"); from: 5; to: 100; zero: 50
                    value: Math.round(panel.ed.rtFace * 100)
                    onPicked: function (v) { panel.ed.rtFace = Math.round(v) / 100; }
                }
                Note {
                    text: panel.ed.rtTool === "heal" ? qsTr("Brush over a spot, a wire or a date stamp. It is filled from the picture's own texture nearby.")
                        : panel.ed.rtTool === "clone" ? (panel.ed.rtSrc.length === 2 ? qsTr("Brush to copy from the marked place. Alt and a press marks another place.")
                                                                                     : qsTr("First press where to copy from, then brush where it should go."))
                        : panel.ed.rtTool === "redeye" ? qsTr("One press on the eye. Only the red of the pupil changes; the glint stays.")
                        : panel.ed.rtTool === "skin" ? qsTr("Brush over skin. Blotches soften; pores and hair stay.")
                        : panel.ed.rtTool === "eyes" ? qsTr("Brush over the eyes to make them a little brighter and crisper.")
                        : qsTr("Brush over the teeth. Yellow is taken down; lips and gums are left alone.")
                }
                Note {
                    visible: panel.ed.retouched
                    text: qsTr("Strokes: %1. Ctrl+Z takes the last one back; [ and ] change the brush's size.").arg(panel.ed.retouch.length)
                }
            }
            ColumnLayout {
                visible: panel.ed.page === "detail"
                Layout.fillWidth: true
                spacing: Theme.s3
                PhotoEditLoupe {
                    Layout.fillWidth: true
                    ed: panel.ed
                    link: panel.detail
                    peek: panel.peek
                    rot: panel.rot
                    flipH: panel.mirrorH
                    flipV: panel.mirrorV
                }
                PhotosSliderRow { ed: panel.ed; k: "sharp"; label: qsTr("Sharpen"); from: 0 }
                PhotosSliderRow { ed: panel.ed; k: "noise"; label: qsTr("Noise"); from: 0 }
                PhotosSliderRow { ed: panel.ed; k: "clarity"; label: qsTr("Clarity") }
                PhotosSliderRow { ed: panel.ed; k: "texture"; label: qsTr("Texture") }
                PhotosSliderRow { ed: panel.ed; k: "dehaze"; label: qsTr("Haze off") }
                MoreBtn {}
                ColumnLayout {
                    visible: panel.more
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    PhotosSliderRow { ed: panel.ed; k: "cnoise"; label: qsTr("Colour noise"); from: 0 }
                    Head { text: qsTr("Film grain") }
                    PhotosSliderRow { ed: panel.ed; k: "grain"; label: qsTr("Amount"); from: 0 }
                    ValRow { visible: panel.ed.grain > 0; label: qsTr("Size"); from: 0; zero: 30; value: panel.ed.gsize * 100; onPicked: function (v) { panel.ed.gsize = v / 100; } }
                }
                Note { text: qsTr("The small picture is the photo at 100 %: sharpening, noise and grain are judged there. Drag it, or press on the photo, to look somewhere else.") }
            }

            // ══ FILTERS: each swatch is the picture itself through that filter ══
            ColumnLayout {
                visible: panel.ed.page === "filters"
                Layout.fillWidth: true
                spacing: Theme.s3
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
                            activeFocusOnTab: true
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: sw.modelData.label
                            Accessible.focusable: true
                            Accessible.checkable: true
                            Accessible.checked: sw.on
                            Accessible.onPressAction: panel.ed.filter = sw.modelData.v
                            Keys.onPressed: function (e) {
                                if (e.key !== Qt.Key_Return && e.key !== Qt.Key_Enter && e.key !== Qt.Key_Space) return;
                                panel.ed.filter = sw.modelData.v;
                                e.accepted = true;
                            }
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
                            PhotoEditTone {
                                id: swFilt
                                width: sw.width; height: sw.width
                                ed: panel.ed
                                plain: true
                                source: swImg
                                filt: sw.modelData.code
                            }
                            ShaderEffectSource {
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
                                border.color: sw.on ? Theme.swaAccInk : Theme.soften(Theme.swaWashInk, Theme.aWash)
                            }
                            FocusRing { width: sw.width; height: sw.width; active: sw.activeFocus; radius: Theme.r2 }
                            Text {
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                textFormat: Text.PlainText
                                text: sw.modelData.label
                                color: sw.on ? Theme.swaTextValue : Theme.swaTextSoft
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
                PhotosSliderRow { Layout.topMargin: Theme.s2; ed: panel.ed; k: "vig"; label: qsTr("Vignette"); from: 0 }
            }

            // ══ MARKUP ══
            ColumnLayout {
                visible: panel.ed.page === "markup"
                Layout.fillWidth: true
                spacing: Theme.s3

                Row {
                    spacing: Theme.s1
                    Repeater { model: panel.markTools; delegate: ToolBtn {} }
                }
                Row {
                    visible: panel.more
                    spacing: Theme.s1
                    Repeater { model: panel.markToolsMore; delegate: ToolBtn {} }
                }
                Note { text: panel.markHints[panel.ed.markTool] || "" }

                // what the tool in hand (or the selected mark) can be given; nothing else is shown
                // the signs a stamp can be
                Flow {
                    Layout.fillWidth: true
                    visible: panel.ed.markTool === "stamp" && !panel.ed.selItem
                    spacing: Theme.s1
                    Repeater {
                        model: panel.ed.stampNames
                        delegate: PhotosBtn {
                            id: stb
                            required property string modelData
                            size: 32
                            icon: stb.modelData
                            on: panel.ed.markStamp === stb.modelData
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: qsTr("Stamp: %1").arg(stb.modelData)
                            Accessible.checkable: true
                            Accessible.checked: stb.on
                            Accessible.onPressAction: stb.tapped()
                            onTapped: panel.ed.markStamp = stb.modelData
                        }
                    }
                }
                AppSeg {
                    small: true
                    visible: panel.ed.optKind === "hide"
                    options: [{ value: "blocks", label: qsTr("Blocks") }, { value: "solid", label: qsTr("Solid") }]
                    value: panel.ed.hideSolidNow ? "solid" : "blocks"
                    onSelected: function (v) { panel.ed.setHideSolid(v === "solid"); }
                }
                // the colour of the ink is content, not interface: the same ten the Screenshot editor draws in
                Flow {
                    Layout.fillWidth: true
                    visible: panel.ed.optKind !== "hide" && panel.ed.optKind !== "select"
                    spacing: Theme.s2
                    Repeater {
                        model: Doc.PALETTE
                        delegate: Item {
                            id: dot
                            required property var modelData
                            readonly property bool on: Qt.colorEqual(panel.ed.curInk, dot.modelData.value)
                            width: 22; height: 22
                            activeFocusOnTab: true
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: dot.modelData.name
                            Accessible.checkable: true
                            Accessible.checked: dot.on
                            Accessible.onPressAction: panel.ed.setInk(dot.modelData.value)
                            Keys.onSpacePressed: panel.ed.setInk(dot.modelData.value)
                            Keys.onReturnPressed: panel.ed.setInk(dot.modelData.value)
                            Rectangle {
                                anchors.centerIn: parent
                                width: dot.on ? 14 : 18; height: width; radius: width / 2
                                color: dot.modelData.value
                                border.width: 1
                                border.color: Theme.soften(Theme.swaWashInk, 0.5)
                                antialiasing: true
                            }
                            Rectangle {
                                visible: dot.on || dot.activeFocus
                                anchors.fill: parent
                                radius: width / 2
                                color: "transparent"
                                border.width: 2
                                border.color: Theme.swaAccInk
                                antialiasing: true
                            }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: panel.ed.setInk(dot.modelData.value) }
                        }
                    }
                }
                AppSeg {
                    small: true
                    visible: ["ink", "marker", "high", "line", "arrow", "rect", "ellipse", "step", "stamp"].indexOf(panel.ed.optKind) >= 0
                             && !(panel.ed.selItem && panel.ed.selItem.type === "stamp")
                    options: [{ value: 0, label: qsTr("Fine") }, { value: 1, label: qsTr("Medium") },
                              { value: 2, label: qsTr("Bold") }, { value: 3, label: qsTr("Heavy") }]
                    value: panel.ed.curWidth
                    onSelected: function (v) { panel.ed.setWidth(v); }
                }
                AppSeg {
                    small: true
                    visible: panel.ed.optKind === "text"
                    options: [{ value: 0, label: qsTr("Small") }, { value: 1, label: qsTr("Medium") },
                              { value: 2, label: qsTr("Large") }, { value: 3, label: qsTr("Huge") }]
                    value: panel.ed.curSize
                    onSelected: function (v) { panel.ed.setSize(v); }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: panel.ed.optKind === "rect" || panel.ed.optKind === "ellipse" || panel.ed.optKind === "text"
                    spacing: Theme.s2
                    AppGhost {
                        visible: panel.ed.optKind === "rect" || panel.ed.optKind === "ellipse"
                        compact: true
                        mark: qsTr("Filled")
                        on: panel.ed.curFill
                        onTapped: panel.ed.setFill(!panel.ed.curFill)
                    }
                    AppGhost {
                        visible: panel.ed.optKind === "text"
                        compact: true
                        mark: qsTr("On a plate")
                        on: panel.ed.curPlate
                        onTapped: panel.ed.setPlate(!panel.ed.curPlate)
                    }
                    Item { Layout.fillWidth: true }
                }

                // the selected mark
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s2
                    visible: panel.ed.sel >= 0
                    spacing: Theme.s2
                    AppGhost { compact: true; icon: "copy"; mark: qsTr("Copy"); onTapped: panel.ed.duplicateSel() }
                    AppGhost { compact: true; icon: "trash"; mark: qsTr("Delete"); onTapped: panel.ed.deleteSel() }
                    Item { Layout.fillWidth: true }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: panel.more && panel.ed.sel >= 0
                    spacing: Theme.s3
                    AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s2; label: qsTr("Order") }
                    RowLayout {
                        spacing: Theme.s2
                        AppGhost { compact: true; icon: "shot-front"; mark: qsTr("To front"); onTapped: panel.ed.frontSel() }
                        AppGhost { compact: true; icon: "layers"; mark: qsTr("To back"); onTapped: panel.ed.backSel() }
                    }
                    AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s2; label: qsTr("Line up with the picture") }
                    AppSeg {
                        small: true
                        options: [{ value: "l", label: qsTr("Left") }, { value: "c", label: qsTr("Centre") }, { value: "r", label: qsTr("Right") }]
                        onSelected: function (v) { panel.ed.alignSel(v, ""); }
                    }
                    AppSeg {
                        small: true
                        options: [{ value: "t", label: qsTr("Top") }, { value: "m", label: qsTr("Middle") }, { value: "b", label: qsTr("Bottom") }]
                        onSelected: function (v) { panel.ed.alignSel("", v); }
                    }
                }
                AppGhost {
                    visible: panel.more
                    Layout.topMargin: Theme.s2
                    compact: true
                    icon: "type"
                    mark: qsTr("Watermark…")
                    onTapped: panel.watermark()
                }
                MoreBtn {}
                Note {
                    Layout.topMargin: Theme.s2
                    text: qsTr("Marks stay loose until the picture is saved: pick one up again to move, size, turn or recolour it. Delete removes it, the arrows nudge it, Ctrl+D copies it.")
                }
            }

            Note {
                Layout.topMargin: Theme.s2
                visible: panel.ed.page !== "markup" && panel.ed.page !== "crop"
                text: qsTr("Hold \\ (or the eye on the bar) to see the original. Double-click a slider's name to reset it.")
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
