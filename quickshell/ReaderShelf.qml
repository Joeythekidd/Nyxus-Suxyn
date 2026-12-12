pragma ComponentBehavior: Bound
// Nyxus Suxyn — READER · the LIBRARY, as Apple Books / Foliate open on it.
//
// A "Continue reading" card for the book in hand, then every book as a cover (or as a list with
// the details). Covers are the book's own (EPUB) or its first page (PDF); a text or Markdown file
// gets a typeset cover in one of the content-palette grounds (ReaderPalette.js), the same one each
// time. Click selects, double-click or Enter opens, right-click is the book's menu, arrows move,
// Delete takes a book off the shelf (the file is never touched).
import QtQuick
import QtQuick.Layouts
import "ReaderPalette.js" as Pal

Item {
    id: sh
    property var books: []
    property string view: "grid"         // grid | list
    property int current: -1
    property var hero: null
    property bool showHero: true
    property string emptyTitle: ""
    property string emptyText: ""
    property int coverRev: 0
    property var stats: []
    signal statTapped(int i)
    signal open(var b)
    signal context(var b, real gx, real gy)
    signal picked(int i)
    signal addFolder()
    signal openFile()
    signal focusWanted()

    readonly property int columns: grid.visible ? Math.max(1, Math.floor(grid.width / grid.cellWidth)) : 1
    function ensureVisible(i) {
        if (grid.visible) grid.positionViewAtIndex(i, GridView.Contain);
        else list.positionViewAtIndex(i, ListView.Contain);
    }
    function kindLabel(k) { return k === "pdf" ? "PDF" : k === "epub" ? "EPUB" : k === "md" ? "MD" : "TXT"; }
    function stateText(b) {
        if (b.missing) return qsTr("File missing");
        if (b.finished) return qsTr("Finished");
        if (b.progress > 0.001) return qsTr("%1% read").arg(Math.max(1, Math.round(b.progress * 100)));
        return b.opened ? qsTr("Opened") : qsTr("New");
    }
    function ago(t) {
        if (!t) return qsTr("Never");
        var s = Date.now() / 1000 - t;
        if (s < 90) return qsTr("Just now");
        if (s < 3600) return qsTr("%1 min ago").arg(Math.round(s / 60));
        if (s < 86400) return qsTr("%1 h ago").arg(Math.round(s / 3600));
        if (s < 86400 * 7) return qsTr("%1 days ago").arg(Math.round(s / 86400));
        return Qt.formatDate(new Date(t * 1000), "d MMM yyyy");
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s6

        // ── continue reading ───────────────────────────────────────────────────────────────
        Item {
            id: heroCard
            visible: sh.showHero && sh.hero !== null && sh.books.length > 0
            Layout.fillWidth: true
            Layout.preferredHeight: 150
            SwaSlab {
                anchors.fill: parent
                cornerRadius: Theme.r2
                lifted: heroHov.hovered
            }
            RowLayout {
                anchors.fill: parent
                anchors.margins: Theme.s6
                spacing: Theme.s7
                Cover {
                    Layout.preferredWidth: 80
                    Layout.preferredHeight: 118
                    book: sh.hero || ({})
                    small: true
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s2
                    AppCap { label: qsTr("Continue reading") }
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: sh.hero ? sh.hero.title : ""
                        color: Theme.swaTextValue
                        font.family: Pal.fonts.serif.family
                        font.pixelSize: 22
                        elide: Text.ElideRight
                        renderType: Theme.textCrisp
                    }
                    Text {
                        Layout.fillWidth: true
                        text: sh.hero ? [sh.hero.author, sh.kindLabel(sh.hero.kind), sh.ago(sh.hero.seen)].filter(function (x) { return x; }).join("  ·  ") : ""
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        renderType: Theme.textCrisp
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.s3
                        spacing: Theme.s4
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 4
                            Rectangle { anchors.fill: parent; radius: 2; color: Theme.soften(Theme.swaWashDim, 0.18) }
                            Rectangle {
                                width: parent.width * Math.max(0.01, sh.hero ? sh.hero.progress : 0)
                                height: parent.height
                                radius: 2
                                color: Theme.swaIcePrime
                            }
                        }
                        Text {
                            text: sh.hero ? sh.stateText(sh.hero) : ""
                            color: Theme.swaTextValue
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tLabel
                            renderType: Theme.textCrisp
                        }
                    }
                }
                SetButton {
                    Layout.alignment: Qt.AlignVCenter
                    primary: true
                    icon: "book"
                    text: qsTr("Resume")
                    onClicked: if (sh.hero) sh.open(sh.hero)
                }
            }
            HoverHandler { id: heroHov }
            TapHandler { onDoubleTapped: if (sh.hero) sh.open(sh.hero) }
            TapHandler {
                acceptedButtons: Qt.RightButton
                gesturePolicy: TapHandler.ReleaseWithinBounds
                onTapped: function (ep) {
                    var g = heroCard.mapToItem(null, ep.position.x, ep.position.y);
                    if (sh.hero) sh.context(sh.hero, g.x, g.y);
                }
            }
        }

        // ── the reading at a glance ──
        AppStats {
            visible: heroCard.visible && sh.stats.length > 0
            Layout.fillWidth: true
            model: sh.stats
            minTileW: 110
            onTapped: function (i) { sh.statTapped(i); }
        }

        // ── the shelf: covers ──────────────────────────────────────────────────────────────
        GridView {
            id: grid
            visible: sh.view === "grid" && sh.books.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            readonly property int want: 148
            cellWidth: Math.floor(width / Math.max(1, Math.round(width / want)))
            cellHeight: Math.round((cellWidth - Theme.s6) * 1.5) + 66
            model: sh.books
            currentIndex: sh.current
            keyNavigationEnabled: false
            delegate: Item {
                id: tile
                required property var modelData
                required property int index
                readonly property bool sel: tile.index === sh.current
                width: grid.cellWidth
                height: grid.cellHeight
                Item {
                    id: cv
                    x: Theme.s3
                    y: Theme.s3 + (tHov.hovered ? -3 : 0)
                    width: grid.cellWidth - Theme.s6
                    height: Math.round(width * 1.5)
                    Behavior on y { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                    Cover {
                        anchors.fill: parent
                        book: tile.modelData
                        rev: sh.coverRev
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -4
                        radius: 6
                        color: "transparent"
                        border.width: 2
                        border.color: Theme.mxBleed ? Theme.swaRing(Theme.swaIcePrime) : Theme.swaIcePrime
                        visible: tile.sel
                    }
                    // progress along the foot of the cover
                    Rectangle {
                        visible: tile.modelData.progress > 0.001 && !tile.modelData.finished
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        width: parent.width * tile.modelData.progress
                        height: 3
                        color: Theme.swaIcePrime
                    }
                }
                Text {
                    id: tTitle
                    x: cv.x
                    y: cv.y + cv.height + Theme.s3 - (tHov.hovered ? -3 : 0)
                    width: cv.width
                    textFormat: Text.PlainText
                    text: tile.modelData.title
                    color: tile.modelData.missing ? Theme.swaTextSoft : Theme.swaTextValue
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
                Text {
                    x: cv.x
                    y: tTitle.y + tTitle.height + 2
                    width: cv.width
                    text: (tile.modelData.author ? tile.modelData.author + "  ·  " : "") + sh.stateText(tile.modelData)
                    color: tile.modelData.finished ? Theme.swaOkMi : Theme.swaTextSoft
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
                HoverHandler { id: tHov; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: { sh.focusWanted(); sh.picked(tile.index); }
                    onDoubleTapped: sh.open(tile.modelData)
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    gesturePolicy: TapHandler.ReleaseWithinBounds
                    onTapped: function (ep) {
                        sh.picked(tile.index);
                        var g = tile.mapToItem(null, ep.position.x, ep.position.y);
                        sh.context(tile.modelData, g.x, g.y);
                    }
                }
            }
            ScrollRail { flick: grid; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
        }

        // ── the shelf: a list with details ─────────────────────────────────────────────────
        ColumnLayout {
            visible: sh.view === "list" && sh.books.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0
            // column heads
            RowLayout {
                Layout.fillWidth: true
                // the same geometry as a row: its inset, the 36 px cover and the gap after it, and the
                // rail's gutter on the right
                Layout.leftMargin: Theme.s3 + 36 + Theme.s4
                Layout.rightMargin: Theme.s5 + Theme.s3
                Layout.bottomMargin: Theme.s2
                spacing: Theme.s4
                AppCap { Layout.fillWidth: true; Layout.preferredWidth: 1; label: qsTr("Title") }
                AppCap { Layout.preferredWidth: 56; label: qsTr("Type") }
                AppCap { Layout.preferredWidth: 110; label: qsTr("Progress") }
                AppCap { Layout.preferredWidth: 104; label: qsTr("Last read") }
                AppCap { Layout.preferredWidth: 64; label: qsTr("Size") }
            }
            ListView {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: sh.books
                currentIndex: sh.current
                spacing: 1
                delegate: Item {
                    id: lr
                    required property var modelData
                    required property int index
                    width: list.width - Theme.s5
                    height: 64
                    RoseFace {
                        plain: true; asRow: true; on: lr.index === sh.current; pressed: rfTap1.pressed; hot: lHov.hovered
                        anchors.fill: parent
                        radius: Theme.r1
                        color: lr.index === sh.current ? Theme.soften(Theme.swaAccFill, 0.2)
                             : lHov.hovered ? Theme.soften(Theme.swaWashDim, Theme.aRim) : "transparent"
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s3
                        anchors.rightMargin: Theme.s3
                        spacing: Theme.s4
                        Cover {
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 54
                            book: lr.modelData
                            rev: sh.coverRev
                            small: true
                            tiny: true
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1          // only this column flexes; its text never pushes the others
                            spacing: 2
                            Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: lr.modelData.title
                                color: Theme.swaTextValue
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                                renderType: Theme.textCrisp
                            }
                            Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: lr.modelData.author || lr.modelData.path
                                color: Theme.swaTextSoft
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                elide: Text.ElideMiddle
                                renderType: Theme.textCrisp
                            }
                        }
                        Text {
                            Layout.preferredWidth: 56
                            text: sh.kindLabel(lr.modelData.kind)
                            color: Theme.swaTextSoft
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tLabel
                            renderType: Theme.textCrisp
                        }
                        ColumnLayout {
                            Layout.preferredWidth: 110
                            Layout.maximumWidth: 110
                            Layout.fillWidth: false
                            spacing: 4
                            Text {
                                text: sh.stateText(lr.modelData)
                                color: lr.modelData.finished ? Theme.swaOkMi : Theme.swaTextValue
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.tLabel
                                renderType: Theme.textCrisp
                            }
                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 3
                                Rectangle { anchors.fill: parent; radius: 1.5; color: Theme.soften(Theme.swaWashDim, 0.18) }
                                Rectangle { width: parent.width * lr.modelData.progress; height: 3; radius: 1.5; color: Theme.swaIcePrime }
                            }
                        }
                        Text {
                            Layout.preferredWidth: 104
                            text: sh.ago(lr.modelData.seen)
                            color: Theme.swaTextSoft
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tLabel
                            renderType: Theme.textCrisp
                        }
                        Text {
                            Layout.preferredWidth: 64
                            text: lr.modelData.sizeText || ""
                            color: Theme.swaTextSoft
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tLabel
                            horizontalAlignment: Text.AlignRight
                            renderType: Theme.textCrisp
                        }
                    }
                    HoverHandler { id: lHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        id: rfTap1
                        onTapped: { sh.focusWanted(); sh.picked(lr.index); }
                        onDoubleTapped: sh.open(lr.modelData)
                    }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        gesturePolicy: TapHandler.ReleaseWithinBounds
                        onTapped: function (ep) {
                            sh.picked(lr.index);
                            var g = lr.mapToItem(null, ep.position.x, ep.position.y);
                            sh.context(lr.modelData, g.x, g.y);
                        }
                    }
                }
                ScrollRail { flick: list; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
            }
        }

        // ── nothing here ───────────────────────────────────────────────────────────────────
        Item {
            visible: sh.books.length === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            SetEmpty {
                anchors.centerIn: parent
                width: Math.min(460, parent.width - 48)
                icon: "book"
                title: sh.emptyTitle
                text: sh.emptyText
                RowLayout {
                    spacing: Theme.s4
                    SetButton { text: qsTr("Open a file…"); primary: true; icon: "folder"; onClicked: sh.openFile() }
                    SetButton { text: qsTr("Add a folder…"); icon: "plus"; onClicked: sh.addFolder() }
                }
            }
        }
    }

    // ── a cover ────────────────────────────────────────────────────────────────────────────────
    component Cover: Item {
        id: cov
        property var book: ({})
        property int rev: 0
        property bool small: false
        property bool tiny: false
        readonly property var ground: Pal.coverFor(cov.book.title)
        readonly property bool hasPic: !!(cov.book.cover && cov.book.cover.length)
        // shadow
        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 2
            anchors.leftMargin: 1
            anchors.rightMargin: -1
            anchors.bottomMargin: -4
            radius: 4
            color: Pal.paperShadow
            opacity: 0.5
        }
        Rectangle {
            id: face
            anchors.fill: parent
            radius: 3
            clip: true
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.mxBleed ? Theme.swaJet : cov.ground[0] }
                GradientStop { position: 1; color: Theme.mxBleed ? Theme.swaOnyx : cov.ground[1] }
            }
            // a typeset cover for a book that has no picture
            Column {
                visible: !pic.visible || pic.status !== Image.Ready
                anchors.fill: parent
                anchors.margins: cov.tiny ? 4 : (cov.small ? 8 : 12)
                spacing: cov.tiny ? 2 : 6
                Rectangle { visible: !cov.tiny; width: 22; height: 2; color: Theme.mxBleed ? Theme.swaW : Pal.coverRule }
                Text {
                    renderType: Theme.textCrisp
                    width: parent.width
                    textFormat: Text.PlainText
                    text: cov.book.title || ""
                    color: Theme.mxBleed ? Theme.swaT1 : Pal.coverInk
                    font.family: Pal.fonts.serif.family
                    font.pixelSize: cov.tiny ? 7 : (cov.small ? 11 : Math.max(13, Math.min(18, face.width / 7.5)))
                    font.weight: Font.DemiBold
                    wrapMode: Text.WordWrap
                    maximumLineCount: cov.tiny ? 4 : 5
                    elide: Text.ElideRight
                    lineHeight: 1.1
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: !cov.tiny && (cov.book.author || "").length > 0
                    width: parent.width
                    text: cov.book.author || ""
                    color: Theme.mxBleed ? Theme.swaT2 : Pal.coverDim
                    font.family: Pal.fonts.serif.family
                    font.pixelSize: cov.small ? 9 : 11
                    font.italic: true
                    elide: Text.ElideRight
                }
            }
            Text {
                renderType: Theme.textCrisp
                visible: !cov.tiny && (!pic.visible || pic.status !== Image.Ready)
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: cov.small ? 6 : 10
                text: sh.kindLabel(cov.book.kind)
                color: Theme.mxBleed ? Theme.swaT2 : Pal.coverDim
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.typePx(9)
                font.letterSpacing: 1
            }
            Image {
                id: pic
                visible: cov.hasPic
                anchors.fill: parent
                source: cov.hasPic ? "file://" + cov.book.cover + "?r=" + cov.rev : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                smooth: true
                sourceSize.width: cov.tiny ? 72 : 320
            }
            // the spine's light
            Rectangle {
                width: cov.tiny ? 2 : 4
                height: parent.height
                color: Pal.coverSpine
                opacity: 0.10
            }
        }
        Rectangle {
            visible: !!cov.book.missing
            anchors.fill: parent
            radius: 3
            color: Theme.soften(Theme.swaVoid, 0.6)
        }
    }
}
