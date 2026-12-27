import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── what is selected: preview + details (preview pane, columns, quick look) ──
Item {
    id: iv
    required property var win
    property var d: ({})
    property var pane: null
    property bool big: false
    readonly property bool multi: iv.d && iv.d.count !== undefined && iv.d.files !== undefined
    readonly property bool single: !!iv.d && iv.d.ok === true && !iv.multi && !iv.d.virtual
    readonly property string pk: iv.d ? (iv.d.previewKind || "") : ""
    Flickable {
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: ivCol.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: ivCol
            width: parent.width
            spacing: Theme.s4

            // the picture / page / text / glyph
            Item {
                Layout.fillWidth: true
                // (black glass: in a short pane the picture gives way, so the details under it are read without scrolling)
                Layout.preferredHeight: iv.big ? Math.max(200, iv.height - 150)
                    : Math.round(Math.max(Theme.mxBleed ? 112 : 140, Math.min(220, iv.width * 0.72, Theme.mxBleed ? iv.height * 0.4 : 220)))
                RoseFace {
                    visible: !(Theme.mxBleed && Theme.highContrast)      // (High contrast: what it stands in has the one outline)
                    asWell: true; roseRadius: Theme.rPlate
                    anchors.fill: parent
                    radius: Theme.r2
                    color: Theme.soften(Theme.swaVoid, 0.40)
                    border.width: Theme.hair
                    border.color: Theme.soften(Theme.swaSeamInk, Theme.aRule)
                }
                Image {
                    id: ivImg
                    anchors.fill: parent
                    anchors.margins: Theme.s3
                    visible: (iv.pk === "image" || iv.pk === "pdf") && status === Image.Ready
                    source: (iv.pk === "image" || iv.pk === "pdf") && iv.d.src ? "file://" + iv.d.src : ""
                    sourceSize.width: iv.big ? 1400 : 640
                    sourceSize.height: iv.big ? 1400 : 640
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    smooth: true
                    // Click the picture (or PDF page) to see it full size in its own app (pictures:
                    // Photos, with zoom and the arrow keys); quick look closes behind it.
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        onTapped: {
                            if (!iv.d || !iv.d.path) return;
                            var p = iv.d.path;
                            if (iv.big) win.closePreview();
                            win.runOp(["open", p], null);
                        }
                    }
                }
                Text {
                    visible: iv.pk === "text"
                    anchors.fill: parent
                    anchors.margins: Theme.s4
                    text: iv.d ? (iv.d.text || "") : ""
                    color: Theme.swaTextSoft
                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                    font.pixelSize: iv.big ? Theme.tCaption : Theme.tMicro
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    elide: Text.ElideRight
                    clip: true
                    textFormat: Text.PlainText
                    renderType: Theme.textCrisp
                }
                Column {
                    visible: !ivImg.visible && iv.pk !== "text"
                    anchors.centerIn: parent
                    spacing: Theme.s3
                    // T-0171: one file or folder is its own picture, as in the list beside it; loading, several items and a
                    // list of places keep their line marks (they are states, not things)
                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 48; height: 48
                        LookIcons.Art {
                            id: ivArt
                            anchors.centerIn: parent
                            size: 48
                            source: !iv.d || iv.d.loading || iv.multi || iv.d.virtual ? "" : LookIcons.entryArt(iv.d)
                        }
                        SetGlyph { mx: Theme.mx
                            visible: !ivArt.drawn
                            anchors.centerIn: parent
                            name: iv.d && iv.d.loading ? "clock"
                                  : (iv.multi ? "layers" : (iv.d && iv.d.virtual ? "list" : win.glyphName({ "dir": iv.d ? iv.d.dir : false, "kind": iv.d ? iv.d.kind : "" })))
                            size: 48
                            color: Theme.swaAccInk
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: !!(iv.d && iv.d.duration)
                        textFormat: Text.PlainText
                        text: iv.d ? (iv.d.duration || "") : ""
                        color: Theme.swaTextValue
                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                        font.pixelSize: Theme.tHead
                        renderType: Theme.textCrisp
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: iv.d ? (iv.multi ? qsTr("%1 items").arg(iv.d.count) : (iv.d.name || "")) : ""
                color: Theme.swaTextValue
                font.family: Theme.fUiTitle
                font.pixelSize: Theme.tHead
                font.weight: Font.DemiBold
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 2
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: -Theme.s3
                textFormat: Text.PlainText
                text: !iv.d || iv.d.loading ? qsTr("Reading…")
                      : iv.multi ? (iv.d.sizeText + "  ·  " + qsTr("%1 files, %2 folders").arg(iv.d.files).arg(iv.d.folders))
                      : iv.d.virtual ? qsTr("%1 items").arg(iv.d.count || 0)
                      : (iv.d.dir ? qsTr("Folder") : win.kindText({ "kind": iv.d.kind, "type": String(iv.d.name || "").indexOf(".") > 0 ? String(iv.d.name).split(".").pop() : "" }))
                        + (iv.d.sizeText ? "  ·  " + String(iv.d.sizeText).replace(/ \(.*\)$/, "") : "")
                color: Theme.swaTextSoft
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                wrapMode: Text.WordWrap
                renderType: Theme.textCrisp
            }
            // archive contents (through the Archive app's helper)
            Column {
                visible: !!(iv.d && iv.d.members && iv.d.members.length)
                Layout.fillWidth: true
                spacing: Theme.s1
                AppCap { width: parent.width; ruled: true; label: qsTr("Inside · %1 entries").arg(iv.d ? (iv.d.memberCount || 0) : 0) }
                Repeater {
                    model: iv.d && iv.d.members ? iv.d.members.slice(0, iv.big ? 14 : 8) : []
                    delegate: Text {
                        required property var modelData
                        width: ivCol.width
                        textFormat: Text.PlainText
                        text: modelData
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideMiddle
                        renderType: Theme.textCrisp
                    }
                }
            }
            Text {
                visible: !!(iv.d && iv.d.locked)
                Layout.fillWidth: true
                text: qsTr("Locked with a password — open it in Archive to look inside.")
                color: Theme.swaWarnMi
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                wrapMode: Text.WordWrap
                renderType: Theme.textCrisp
            }
            // details
            AppCap { visible: iv.single || iv.multi; Layout.fillWidth: true; Layout.topMargin: Theme.mxBleed ? Theme.s2 : 0; ruled: true; label: qsTr("Details") }
            Repeater {
                model: {
                    var d = iv.d || {};
                    if (iv.multi) {
                        var r = [[qsTr("Location"), d.where || ""]];
                        var ks = d.kinds || {};
                        var parts = [];
                        for (var k in ks) parts.push(ks[k] + " " + (k === "folder" ? qsTr("folders") : k));
                        r.push([qsTr("Kinds"), parts.join(", ")]);
                        return r;
                    }
                    if (!iv.single) return [];
                    var rows = [];
                    if (d.dims) rows.push([qsTr("Dimensions"), d.dims]);
                    if (d.duration) rows.push([qsTr("Length"), d.duration]);
                    if (d.dir && d.items !== undefined) rows.push([qsTr("Contains"), d.items === 1 ? qsTr("1 item") : qsTr("%1 items").arg(d.items)]);
                    rows.push([qsTr("Modified"), d.modified || ""]);
                    rows.push([qsTr("Opened"), d.accessed || ""]);
                    rows.push([qsTr("Location"), d.where || ""]);
                    if (d.link) rows.push([qsTr("Link to"), d.link + (d.broken ? " · " + qsTr("missing") : "")]);
                    rows.push([qsTr("Access"), (d.mode || "") + "  " + (d.octal || "")]);
                    rows.push([qsTr("Owner"), d.owner || ""]);
                    if (d.mime) rows.push([qsTr("Type"), d.mime]);
                    return rows;
                }
                delegate: RowLayout {
                    id: ivRow
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    Text {
                        Layout.preferredWidth: 78
                        textFormat: Text.PlainText
                        text: ivRow.modelData[0]
                        color: Theme.swaTextLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        renderType: Theme.textCrisp
                    }
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: ivRow.modelData[1]
                        color: Theme.swaTextValue
                        font.family: /^[-drwxst0-9 ]+$/.test(ivRow.modelData[1]) ? Theme.swaNum : Theme.fUi; font.features: Theme.swaTnum
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideMiddle
                        renderType: Theme.textCrisp
                    }
                }
            }
            // a folder: its disk
            Column {
                visible: !!(iv.d && iv.d.dir && iv.d.usedFrac !== undefined && iv.d.usedFrac >= 0)
                Layout.fillWidth: true
                Layout.topMargin: Theme.mxBleed ? Theme.s2 : 0
                spacing: Theme.s2
                AppCap { width: parent.width; ruled: true; label: qsTr("Disk") }
                // 12-12 the kit's bar: the light building along a track, turning the hot colour when the disk is nearly full
                MbBar { visible: Theme.mxBleed; width: ivCol.width; height: 4; trackH: 4
                        value: iv.d ? (iv.d.usedFrac || 0) : 0; full: !!(iv.d && iv.d.usedFrac > 0.9); meter: true }
                Item {
                    visible: !Theme.mxBleed
                    width: ivCol.width
                    height: 4
                    Rectangle { anchors.fill: parent; radius: 2; color: Theme.soften(Theme.swaWashDim, 0.18) }
                    Rectangle {
                        width: Math.max(2, Math.round(parent.width * Math.min(1, iv.d ? (iv.d.usedFrac || 0) : 0)))
                        height: parent.height
                        radius: 2
                        color: (iv.d && iv.d.usedFrac > 0.9) ? Theme.swaDangerMi : Theme.swaAccInk
                    }
                }
                Text {
                    textFormat: Text.PlainText
                    text: iv.d ? qsTr("%1 of %2").arg(iv.d.freeText || "").arg(iv.d.diskText || "") : ""
                    color: Theme.swaTextSoft
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    renderType: Theme.textCrisp
                }
            }
            // actions
            Flow {
                visible: (iv.single && !iv.big) || iv.multi
                Layout.fillWidth: true
                Layout.topMargin: Theme.mxBleed ? Theme.s2 : 0
                spacing: Theme.s3
                AppGhost {
                    compact: true
                    visible: iv.single && !iv.d.dir
                    icon: "folder"
                    mark: qsTr("Open")
                    onTapped: win.runOp(["open", iv.d.path], null)
                }
                AppGhost {
                    compact: true
                    visible: iv.single && !iv.d.dir
                    icon: "apps"
                    mark: qsTr("Open with")
                    onTapped: win.openWith(iv.d.path)
                }
                AppGhost {
                    compact: true
                    visible: iv.single && !!iv.d.members
                    icon: "box"
                    mark: qsTr("Archive")
                    onTapped: win.openInArchive(iv.d.path)
                }
                AppGhost {
                    compact: true
                    icon: "info"
                    mark: qsTr("Properties")
                    onTapped: win.showProps(iv.multi && iv.pane ? iv.pane.selPaths : [iv.d.path])
                }
            }
            Item { Layout.fillHeight: true; implicitHeight: Theme.s2 }
        }
    }
}
