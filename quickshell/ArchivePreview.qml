pragma ComponentBehavior: Bound
// ArchivePreview — the Archive app's in-place look inside a member, without unpacking it
// anywhere you can see (File Roller / Ark's preview pane, macOS Quick Look in Keka).
//
// Text shows as selectable mono text (Ctrl+C copies a selection), a picture shows fitted, an
// archive inside the archive offers to open it here, a folder shows what is under it, anything
// else says it has no preview and offers to open it with its app. Under that, the member's facts:
// size, packed size, how much it saved, date, method, CRC and whether it is locked.
// `host` is the Archive window; this pane only reads it and calls its actions.
//
// preview-stage (T-0109): the look inside is a stage. A plum hairline runs along the top of the pane, the member's crest
// lights under the pointer, a micro-badge on the stage names the kind and the size, a hairline marks where a picture
// ends and the picture comes up as it loads, the facts are ruled, and one line shows how small the member packed.
// The stage itself lives in ArchivePeekStage.qml (T-0246), shared with the window's detail dock, so the honest
// faces — loading, locked, a peek error's own words, too big, no preview — are said once and told the same everywhere.
// A member's name, type, link target, method and CRC are the archive author's strings: every one prints as plain text.
import QtQuick
import QtQuick.Layouts

Item {
    id: pv
    property var host: null
    property var entry: null            // the row (wire format + name)
    property var peek: ({})             // the peek answer for `entry`
    property bool loading: false
    readonly property bool isDir: !!pv.entry && pv.entry.d === 1
    readonly property bool locked: !!pv.entry && pv.entry.e === 1 && pv.host && pv.host.pw.length === 0
    // preview-stage (T-0109): what the pack line reads. All of it is the host's own arithmetic.
    readonly property bool lit: pvHov.hovered
    readonly property real fullSize: pv.entry && pv.host ? Number(pv.host.sizeOf(pv.entry)) : -1
    readonly property real packedSize: pv.entry && pv.host && pv.host.hasPacked ? Number(pv.host.packedOf(pv.entry)) : -1
    // packed over unpacked, 0..1 (under 0 = this kind of archive keeps no packed size per member, or the member is empty)
    readonly property real packRatio: pv.fullSize > 0 && pv.packedSize >= 0 ? Math.max(0, Math.min(1, pv.packedSize / pv.fullSize)) : -1
    HoverHandler { id: pvHov }

    // the window floor this pane sits on: one hairline frame, like the list beside it
    RoseFace {
        asWell: true; roseRadius: Theme.rPlate
        anchors.fill: parent
        radius: Theme.r2
        color: Theme.soften(Theme.swaVoid, 0.34)
        border.width: Theme.hair
        border.color: Theme.soften(Theme.swaWashInk, pv.lit ? 2 * Theme.aWash : Theme.aWash)
    }
    // the plum hairline along the top of the pane: velvet where it starts, the light in the middle, gone at the corners
    Rectangle {
        id: stageHairline
        x: Theme.r2
        width: parent.width - 2 * Theme.r2
        height: 1
        opacity: pv.lit ? 0.9 : 0.5
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, 0) }
            GradientStop { position: 0.3; color: Theme.soften(Theme.swaPlumLit, 0.7) }
            GradientStop { position: 0.6; color: Theme.mbA(0.5) }
            GradientStop { position: 1.0; color: Theme.mbA(0) }
        }
        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.s5
        spacing: Theme.s4
        visible: !!pv.entry

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            Item {
                Layout.preferredWidth: 36; Layout.preferredHeight: 36
                SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamferSm; edge: FaceKit.instLine; fill: FaceKit.instWashHot }
                Rectangle {                                   // the crest's pool of plum: it lifts under the pointer
                    id: crestPool
                    anchors.centerIn: parent
                    width: 28; height: 28; radius: 14
                    color: Theme.soften(Theme.swaPlumLit, pv.lit ? 0.20 : 0.10)
                    Behavior on color { ColorAnimation { duration: Theme.durHover } }
                }
                LookIcons.Art { id: headArt; visible: headArt.drawn; anchors.centerIn: parent; size: 20; source: pv.entry && !pv.entry.l ? LookIcons.fileArt(String(pv.entry.p || ""), !!pv.entry.d) : "" }
                NyxIcon { visible: !headArt.drawn; anchors.centerIn: parent; name: pv.entry && pv.host ? pv.host.iconFor(pv.entry) : "note"; size: 18; color: pv.locked ? pv.host.warm : FaceKit.instLit }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: pv.entry ? pv.host.leaf(pv.entry.p) : ""
                    color: FaceKit.text
                    font.family: Theme.fUi; font.pixelSize: Theme.instTBody; font.weight: Font.DemiBold
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 2
                    elide: Text.ElideMiddle
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: pv.entry && pv.host ? pv.host.typeOf(pv.entry) : ""
                    color: FaceKit.instDim
                    font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                    elide: Text.ElideRight
                }
            }
            AppGhost { compact: true; icon: "x"; onTapped: pv.host.previewOn = false }
        }

        // ── the look inside ──
        // The stage itself (text, picture, and every honest face) is ArchivePeekStage.qml,
        // shared with the detail dock at the foot of the window, so both tell the same truth.
        ArchivePeekStage {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 80
            host: pv.host
            entry: pv.entry
            peek: pv.peek
            loading: pv.loading
            lit: pv.lit
        }

        // ── the facts ──
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Theme.s4
            rowSpacing: Theme.s1
            Repeater {
                model: pv.entry && pv.host ? pv.host.factsOf(pv.entry) : []
                delegate: Item {
                    id: fact
                    required property var modelData
                    required property int index
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    implicitHeight: 20
                    Rectangle {                                   // the rule between two facts
                        visible: fact.index > 0
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        height: Theme.hair
                        color: FaceKit.instLineSoft
                    }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: fact.modelData.label
                        color: FaceKit.instDim
                        font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                    }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width * 0.62
                        horizontalAlignment: Text.AlignRight
                        textFormat: Text.PlainText
                        text: fact.modelData.value
                        color: fact.modelData.warm ? pv.host.warm : FaceKit.text
                        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.instTCap
                        elide: Text.ElideMiddle
                    }
                }
            }
        }

        // packed against unpacked: the line fills as far as the member is of what it unpacks to
        Item {
            id: packMeter
            Layout.fillWidth: true
            implicitHeight: 2
            visible: pv.packRatio >= 0
            Rectangle { anchors.fill: parent; radius: 1; color: Theme.soften(Theme.swaWashInk, 0.10) }
            Rectangle {
                id: packFill
                height: parent.height; radius: 1
                width: parent.width * Math.max(0, pv.packRatio)
                color: Theme.soften(Theme.swaPlumLit, pv.lit ? 0.95 : 0.70)
                Behavior on width { NumberAnimation { duration: Theme.durSettle; easing.type: Easing.OutCubic } }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            visible: !!pv.entry
            SetButton {
                Layout.fillWidth: true
                small: true; primary: true
                icon: pv.isDir ? "folder" : "eye"
                text: pv.isDir ? qsTr("Open") : qsTr("Open with app")
                enabled: pv.host && pv.host.idle
                onClicked: pv.host.activate(pv.entry, true)
            }
            SetButton {
                Layout.fillWidth: true
                small: true; icon: "dl"; text: qsTr("Extract")
                enabled: pv.host && pv.host.idle
                onClicked: { pv.host.pickOnly(pv.entry.p); pv.host.extractQuick(); }
            }
        }
    }

    // nothing chosen yet
    ColumnLayout {
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.s6
        visible: !pv.entry
        spacing: Theme.s3
        // the centerpiece of an empty stage: the eye on a pool of plum that lifts under the pointer
        Item {
            id: emptyCrest
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: 56; Layout.preferredHeight: 56
            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: Theme.soften(Theme.swaPlumLit, pv.lit ? 0.18 : 0.09)
                border.width: Theme.hair
                border.color: Theme.soften(Theme.swaPlumLit, pv.lit ? 0.50 : 0.28)
                Behavior on color { ColorAnimation { duration: Theme.durHover } }
            }
            NyxIcon { anchors.centerIn: parent; name: "eye"; size: 24; color: pv.lit ? FaceKit.instLit : FaceKit.instMuted }
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: qsTr("Choose a file to look inside it. Space turns this pane on and off.")
            color: FaceKit.instDim
            font.family: Theme.fUi; font.pixelSize: Theme.instTCap
        }
    }
}
