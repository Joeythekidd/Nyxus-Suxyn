pragma ComponentBehavior: Bound
// ShotEditSide — beside the picture in Annotate (T-0266): the picture itself (its size, large; its outline with every mark
// in its place, and the part of it that is on show when it is larger than the window), then the marks, one below the other,
// newest first. A click on a mark chooses it, its cross takes it away (Undo brings it back). While nothing is drawn the
// tools stand there by name with their letters.
import QtQuick
import QtQuick.Layouts
import "ShotDoc.js" as Doc

ColumnLayout {
    id: side
    required property var doc                        // the editor
    property rect seen: Qt.rect(0, 0, 0, 0)          // what of the picture is on show, in picture pixels
    property bool there: false                       // the picture is open
    readonly property var looks: ({
        "pen": ["pen", qsTr("Pen")], "hl": ["shot-highlight", qsTr("Highlighter")], "line": ["shot-line", qsTr("Line")], "arrow": ["shot-arrow", qsTr("Arrow")],
        "rect": ["shot-rect", qsTr("Rectangle")], "ellipse": ["shot-ellipse", qsTr("Ellipse")], "step": ["shot-step", qsTr("Step")], "text": ["type", qsTr("Text")],
        "blur": ["drop", qsTr("Blur")], "pixel": ["grid", qsTr("Pixelate")], "crop": ["shot-crop", qsTr("Crop")], "ocr": ["shot-ocr", qsTr("Copy text")], "select": ["shot-select", qsTr("Select")] })
    readonly property var letters: [["select", "V"], ["pen", "P"], ["hl", "H"], ["line", "L"], ["arrow", "A"], ["rect", "R"], ["ellipse", "O"], ["step", "N"], ["text", "T"], ["blur", "B"], ["pixel", "X"], ["crop", "C"], ["ocr", "E"]]
    spacing: Theme.s4
    // The panel is as high as the picture's place and no higher. The tools need `toolsNeed`: in a low window they stand in two
    // columns, and the outline of the picture takes only the height they leave (T-0276: thirteen rows ran out over the foot bar)
    readonly property int rowLow: Math.ceil(Math.max(22, 18 * Theme.typeScale))
    readonly property int listFrame: list.over + Theme.s5
    readonly property int factsFrame: facts.over + Theme.s5 + fig.implicitHeight + factCol.spacing
    readonly property bool twoUp: side.height - side.spacing - side.factsFrame - 60 - side.listFrame < side.letters.length * side.rowLow
    readonly property int toolsNeed: Math.ceil(side.letters.length / (side.twoUp ? 2 : 1)) * side.rowLow
    readonly property int mapRoom: side.height - side.spacing - side.factsFrame - side.listFrame - side.toolsNeed

    ShotPanel {
        id: facts
        Layout.fillWidth: true
        title: qsTr("Picture")
        note: side.there ? Math.round(side.doc.zoom * 100) + "%" : ""
        need: factCol.implicitHeight
        Column {
            id: factCol
            width: parent.width
            spacing: Theme.s4
            Row {
                spacing: Theme.s2
                Text { id: fig; textFormat: Text.PlainText; text: side.there ? Math.round(side.doc.vw) + " × " + Math.round(side.doc.vh) : "–"; color: Theme.swaText; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.typePx(26); font.weight: Theme.swaHeroW(Font.DemiBold); renderType: Theme.textCrisp }
                MbT { visible: side.there; anchors.baseline: fig.baseline; px: 12; tone: 2; text: "px" }
            }
            // the picture in outline: where each mark is, and what of it is on show
            Item {
                id: map
                width: parent.width
                height: side.there ? Math.round(Math.max(24, Math.min(104, side.mapRoom, width * side.doc.ih / side.doc.iw))) : 24
                readonly property real k: side.there ? Math.min(width / side.doc.iw, height / side.doc.ih) : 0
                visible: side.there
                Item {
                    id: sheet
                    anchors.centerIn: parent
                    width: Math.round(side.doc.iw * map.k); height: Math.round(side.doc.ih * map.k)
                    Rectangle { anchors.fill: parent; color: Theme.soften(Theme.mbW, 0.04); border.width: 1; border.color: Theme.soften(Theme.mbW, Theme.swOffRimA + 0.10) }
                    Repeater {
                        model: side.doc.rev >= 0 ? side.doc.items.length : 0
                        delegate: Rectangle {
                            id: spot
                            required property int index
                            readonly property var g: side.doc.geo(spot.index, side.doc.rev)
                            readonly property bool on: side.doc.sel === spot.index
                            visible: spot.g !== null
                            x: spot.g ? Math.round(spot.g.x * map.k) : 0; y: spot.g ? Math.round(spot.g.y * map.k) : 0
                            width: spot.g ? Math.max(3, Math.round(spot.g.w * map.k)) : 0; height: spot.g ? Math.max(3, Math.round(spot.g.h * map.k)) : 0
                            radius: 1; antialiasing: true
                            color: Theme.soften(Theme.mbW, spot.on ? 0.34 : 0.12)
                            border.width: 1; border.color: Theme.soften(Theme.mbW, spot.on ? 0.95 : 0.45)
                        }
                    }
                    Rectangle {
                        visible: side.doc.crop !== null
                        x: side.doc.crop ? Math.round(side.doc.crop.x * map.k) : 0; y: side.doc.crop ? Math.round(side.doc.crop.y * map.k) : 0
                        width: side.doc.crop ? Math.round(side.doc.crop.w * map.k) : 0; height: side.doc.crop ? Math.round(side.doc.crop.h * map.k) : 0
                        color: "transparent"; border.width: 1; border.color: Theme.wineGraph
                    }
                    Rectangle {
                        visible: side.seen.width > 0 && (side.seen.width < side.doc.vw - 1 || side.seen.height < side.doc.vh - 1)
                        x: Math.round(side.seen.x * map.k); y: Math.round(side.seen.y * map.k)
                        width: Math.round(side.seen.width * map.k); height: Math.round(side.seen.height * map.k)
                        color: "transparent"; border.width: 1; border.color: Theme.mbW
                    }
                }
            }
        }
    }

    ShotPanel {
        id: list
        readonly property int n: side.doc.rev >= 0 ? side.doc.items.length : 0
        Layout.fillWidth: true
        Layout.fillHeight: true
        title: list.n > 0 ? qsTr("Marks") : qsTr("Tools")
        note: list.n > 0 ? String(list.n) : ""

        // the marks, newest first
        ListView {
            anchors.fill: parent
            visible: list.n > 0
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: list.n
            delegate: Item {
                id: mark
                required property int index
                readonly property int at: list.n - 1 - mark.index
                readonly property var it: side.doc.rev >= 0 ? side.doc.items[mark.at] || null : null
                readonly property var look: mark.it && side.looks[mark.it.type] || ["pen", ""]
                readonly property bool on: side.doc.sel === mark.at
                readonly property string name: !mark.it ? "" : mark.it.type === "step" ? qsTr("Step %1").arg(mark.it.n) : mark.it.type === "text" && String(mark.it.text || "").trim() !== "" ? String(mark.it.text).replace(/\s+/g, " ") : mark.look[1]
                function choose() { if (side.doc.textEditing) side.doc.finishText(); side.doc.pickTool("select"); side.doc.sel = mark.at; }
                width: ListView.view.width; height: 32
                Accessible.role: Accessible.Button
                Accessible.name: mark.name
                Accessible.onPressAction: mark.choose()
                Rectangle { anchors.fill: parent; anchors.margins: 1; radius: Theme.r1; antialiasing: true; color: Theme.mbA(mark.on ? 0.14 : markHov.hovered ? 0.07 : 0) }
                SetGlyph { mx: Theme.mx; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: mark.look[0]; size: 16; color: mark.on ? Theme.swaTextValue : Theme.swaTextSoft }
                Text { x: 30; width: dot.x - x - Theme.s3; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; textFormat: Text.PlainText; text: mark.name; color: mark.on ? Theme.swaText : Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                Rectangle { id: dot; visible: mark.it !== null && mark.it.color !== undefined; x: parent.width - 42; anchors.verticalCenter: parent.verticalCenter; width: 9; height: 9; radius: 4.5; antialiasing: true; color: mark.it && mark.it.color ? mark.it.color : "transparent"; border.width: 1; border.color: Theme.soften(Theme.mbW, 0.35) }
                HoverHandler { id: markHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: mark.choose() }
                Item {
                    x: parent.width - width; width: 26; height: parent.height
                    visible: markHov.hovered || mark.on
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Delete %1").arg(mark.name)
                    Accessible.onPressAction: { mark.choose(); side.doc.deleteSel(); }
                    SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: "x"; size: 13; color: goHov.hovered ? Theme.swaText : Theme.swaTextSoft }
                    HoverHandler { id: goHov }
                    TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { mark.choose(); side.doc.deleteSel(); } }
                }
            }
        }
        // nothing drawn yet: the tools by name. All of them stand in the panel; where even two columns are too high (a very low
        // window, very large type) the list scrolls inside its own edge
        Flickable {
            id: tools
            anchors.fill: parent
            anchors.leftMargin: side.twoUp ? -Theme.s3 : 0; anchors.rightMargin: anchors.leftMargin          // two columns take a little of the panel's margin
            visible: list.n === 0
            clip: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            readonly property int cols: side.twoUp ? 2 : 1
            readonly property int rows: Math.ceil(side.letters.length / tools.cols)
            readonly property int rowH: Math.max(side.rowLow, Math.min(44, Math.floor(height / tools.rows)))
            readonly property int gapX: tools.cols > 1 ? Theme.s2 : 0
            readonly property int colW: Math.floor((width - tools.gapX) / tools.cols)
            contentWidth: width; contentHeight: tools.rows * tools.rowH
            Repeater {
                model: side.letters
                delegate: Item {
                    id: tool
                    required property var modelData
                    required property int index
                    readonly property bool toolRow: true          // a tag: lets a probe find these rows
                    readonly property bool on: side.doc.tool === tool.modelData[0]
                    readonly property bool tight: tools.cols > 1
                    x: Math.floor(tool.index / tools.rows) * (tools.colW + tools.gapX); y: (tool.index % tools.rows) * tools.rowH
                    width: tools.colW; height: tools.rowH
                    Accessible.role: Accessible.Button
                    Accessible.name: side.looks[tool.modelData[0]][1]
                    Accessible.onPressAction: side.doc.pickTool(tool.modelData[0])
                    Rectangle { anchors.fill: parent; anchors.margins: 1; radius: Theme.r1; antialiasing: true; color: Theme.mbA(tool.on ? 0.12 : toolHov.hovered ? 0.07 : 0) }
                    SetGlyph { mx: Theme.mx; x: tool.tight ? Theme.s2 : Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: side.looks[tool.modelData[0]][0]; size: 14; color: tool.on ? Theme.swaTextValue : Theme.swaTextSoft }
                    MbT { x: tool.tight ? 22 : 30; anchors.verticalCenter: parent.verticalCenter; width: letter.x - x - Theme.s1; elide: Text.ElideRight; px: 12; tone: tool.on ? 0 : 1; text: side.looks[tool.modelData[0]][1] }
                    MbT { id: letter; anchors.right: parent.right; anchors.rightMargin: tool.tight ? Theme.s2 : Theme.s4; anchors.verticalCenter: parent.verticalCenter; px: 12; tone: 2; text: tool.modelData[1] }
                    HoverHandler { id: toolHov; cursorShape: Qt.PointingHandCursor; onHoveredChanged: side.doc.hint = hovered ? side.doc.toolHints[tool.modelData[0]] || "" : "" }
                    TapHandler { onTapped: side.doc.pickTool(tool.modelData[0]) }
                }
            }
        }
    }
}
