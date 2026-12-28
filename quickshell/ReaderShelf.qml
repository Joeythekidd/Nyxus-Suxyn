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
import "hardware/HwOwn.js" as Own

Item {
    id: sh
    property var books: []
    property string view: "grid"         // grid | list
    property int current: -1
    property var hero: null
    property bool showHero: true
    property string shelfName: ""        // which part of the library is on show (the rail's own word for it)
    property string emptyTitle: ""
    property string emptyText: ""
    property int coverRev: 0
    property var stats: []
    // T-0218: with the room for it the library opens on one large reading (the book in hand) and the library beside it
    property int fresh: 0                // books not started
    property int total: 0
    property string heroLeft: ""         // how long is left in the book in hand
    readonly property bool roomy: Theme.mxBleed && sh.width >= 860 && sh.height >= 500
    // T-0265: a tall window gives the book in hand more height, and what the covers leave free becomes the library's own
    // drawing, the shelf of spines (ReaderSpines.qml). It takes only what is left over: the covers keep every row they need.
    readonly property int stageH: sh.height >= 860 ? 268 : 212
    readonly property int coverRows: Math.ceil(sh.books.length / Math.max(1, Math.round(grid.width / grid.want)))
    readonly property real spare: sh.height - (sh.heroUp && sh.roomy ? sh.stageH + Theme.s6 : 0) - shelfHead.height - Theme.s6 - Theme.s4 - sh.coverRows * grid.cellHeight - Theme.s6
    readonly property bool spinesUp: Theme.mxBleed && sh.view === "grid" && sh.books.length > 0 && sh.width >= 640 && sh.spare >= 190
    property var spell: null             // minutes -> words, as the window writes them everywhere
    function minutesOf(b) { return (b.words || (b.pages || 0) * 280) / 230; }          // the measure of "Words read"
    // the books begun and not finished whose length is known, the least left first, with the minutes each still takes
    readonly property var begun: sh.books.filter(function (b) { return !b.finished && !b.missing && b.progress > 0.001 && sh.minutesOf(b) > 0; })
        .map(function (b) { return { b: b, left: Math.max(1, sh.minutesOf(b) * (1 - Math.min(1, b.progress))) }; }).sort(function (x, y) { return x.left - y.left; })
    readonly property bool heroUp: sh.showHero && sh.hero !== null && sh.books.length > 0
    function statOf(i) { var s = sh.stats[i]; return s ? String(s.value) : "—"; }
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
    // A KIND OF FILE HAS ITS OWN COLOUR (the owner, Dec 23: "certain things have its own color"): the one the finished
    // icon set gives it (hardware/HwOwn.js, where every such colour is written once). A PDF is the set's rose; a book
    // or a text is its violet. A typeset cover carries it in its rule, its format mark and a soft light at its foot; a
    // cover with a picture of its own carries its own.
    function kindTone(k) { var t = Own.fileTone(k); return [t.mark, t.lit]; }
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
        // PRP-0443 (T-0229), r2: by the calendar day, not 24-hour blocks — 35 hours ago is not "Yesterday"
        if (s < 86400 * 7) {
            var now = new Date(), was = new Date(t * 1000);
            var d = Math.round((new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
                              - new Date(was.getFullYear(), was.getMonth(), was.getDate()).getTime()) / 86400000);
            if (d <= 0) return qsTr("Today");
            return d === 1 ? qsTr("Yesterday") : qsTr("%1 days ago").arg(d);
        }
        return Qt.formatDate(new Date(t * 1000), "d MMM yyyy");
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s6

        // ── continue reading ───────────────────────────────────────────────────────────────
        Item {
            id: heroCard
            visible: sh.heroUp && !sh.roomy
            Layout.fillWidth: true
            Layout.preferredHeight: 150
            SwaSlab {
                visible: !Theme.mxBleed
                anchors.fill: parent
                cornerRadius: Theme.r2
                lifted: heroHov.hovered
            }
            // T-0218: under the black glass the book in hand stands in the Control Board's frame, its name in the wine line
            BoardFrame { id: heroFrame; anchors.fill: parent; title: qsTr("Continue reading"); lit: heroHov.hovered }
            RowLayout {
                anchors.fill: parent
                anchors.margins: Theme.s6
                anchors.topMargin: heroFrame.on ? heroFrame.inset + Theme.s2 : Theme.s6
                anchors.bottomMargin: heroFrame.on ? Theme.s4 : Theme.s6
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
                    AppCap { visible: !Theme.mxBleed; label: qsTr("Continue reading") }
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
                        textFormat: Text.PlainText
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
                            MbBar { visible: Theme.mxBleed; anchors.verticalCenter: parent.verticalCenter; width: parent.width; meter: true; value: sh.hero ? Math.max(0.01, sh.hero.progress) : 0 }
                            Rectangle { visible: !Theme.mxBleed; anchors.fill: parent; radius: 2; color: Theme.soften(Theme.swaWashDim, 0.18) }
                            Rectangle {
                                visible: !Theme.mxBleed
                                width: parent.width * Math.max(0.01, sh.hero ? sh.hero.progress : 0)
                                height: parent.height
                                radius: 2
                                color: Theme.swaIcePrime
                            }
                        }
                        Text {
                            textFormat: Text.PlainText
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

        // ── T-0218 THE STAGE: the book in hand, large, and the library it stands in ────────────────────
        RowLayout {
            id: stage
            visible: sh.heroUp && sh.roomy
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: sh.stageH; Layout.maximumHeight: sh.stageH
            spacing: Theme.s6
            Item {
                id: inHand
                Layout.fillWidth: true
                Layout.fillHeight: true
                BoardFrame { id: inHandFrame; anchors.fill: parent; title: qsTr("Continue reading"); note: sh.hero ? sh.ago(sh.hero.seen) : ""; lit: inHandHov.hovered }
                HoverHandler { id: inHandHov }
                TapHandler { onDoubleTapped: if (sh.hero) sh.open(sh.hero) }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    gesturePolicy: TapHandler.ReleaseWithinBounds
                    onTapped: function (ep) {
                        var g = inHand.mapToItem(null, ep.position.x, ep.position.y);
                        if (sh.hero) sh.context(sh.hero, g.x, g.y);
                    }
                }
                Cover {
                    id: inHandCover
                    x: Theme.s6
                    y: inHandFrame.inset + Theme.s4
                    height: parent.height - y - Theme.s6
                    width: Math.round(height / 1.5)
                    book: sh.hero || ({})
                    rev: sh.coverRev
                    small: true
                }
                ColumnLayout {
                    anchors.left: inHandCover.right; anchors.leftMargin: Theme.s7
                    anchors.right: parent.right; anchors.rightMargin: Theme.s6
                    anchors.top: inHandCover.top; anchors.bottom: inHandCover.bottom
                    spacing: Theme.s1
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: sh.hero ? sh.hero.title : ""
                        color: Theme.swaText
                        font.family: Pal.fonts.serif.family
                        font.pixelSize: Theme.typePx(24)
                        elide: Text.ElideRight
                        renderType: Theme.textCrisp
                    }
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: sh.hero ? [sh.hero.author, sh.kindLabel(sh.hero.kind)].filter(function (x) { return x; }).join("  ·  ") : ""
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        elide: Text.ElideRight
                        renderType: Theme.textCrisp
                    }
                    Item { Layout.fillHeight: true }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s6
                        Row {
                            spacing: Theme.s2
                            Text {
                                id: inHandPct
                                textFormat: Text.PlainText
                                text: sh.hero ? String(Math.round(100 * (sh.hero.progress || 0))) : "—"
                                color: Theme.swaText
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: sh.stageH > 212 ? Theme.tDisplay * 2 + Theme.s6 : Theme.typePx(52)
                                font.weight: Theme.swaHeroW(Font.DemiBold)
                                renderType: Theme.textCrisp
                            }
                            Text {
                                anchors.baseline: inHandPct.baseline
                                textFormat: Text.PlainText
                                text: "%"
                                color: Theme.swaTextSoft
                                font.family: Theme.swaNum
                                font.pixelSize: Theme.tTitle
                                renderType: Theme.textCrisp
                            }
                        }
                        ColumnLayout {
                            visible: sh.heroLeft.length > 0
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: Theme.s1
                            AppCap { Layout.fillWidth: true; label: qsTr("Time left") }
                            Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: sh.heroLeft
                                color: Theme.swaText
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.tHead
                                elide: Text.ElideRight
                                renderType: Theme.textCrisp
                            }
                        }
                        Item { visible: !sh.heroLeft.length; Layout.fillWidth: true }
                        SetButton {
                            Layout.alignment: Qt.AlignVCenter
                            primary: true
                            icon: "book"
                            text: qsTr("Resume")
                            onClicked: if (sh.hero) sh.open(sh.hero)
                        }
                    }
                    MbBar { Layout.fillWidth: true; Layout.topMargin: Theme.s3; Layout.preferredHeight: 3; trackH: 3; meter: true; value: sh.hero ? Math.max(0.01, sh.hero.progress || 0) : 0 }
                }
            }
            Item {
                id: atLarge
                Layout.preferredWidth: Math.round(Math.max(344, stage.width * 0.36)); Layout.maximumWidth: Layout.preferredWidth
                Layout.fillHeight: true
                HoverHandler { id: atLargeHov }
                BoardFrame { id: atLargeFrame; anchors.fill: parent; title: qsTr("Library"); note: sh.total === 1 ? qsTr("1 book") : qsTr("%1 books").arg(sh.total); lit: atLargeHov.hovered }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s5
                    anchors.topMargin: atLargeFrame.inset + Theme.s3; anchors.bottomMargin: Theme.s4
                    spacing: Theme.s4
                    ColumnLayout {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1; Layout.fillWidth: true
                        spacing: 0
                        Tell { Layout.fillWidth: true; Layout.fillHeight: true; at: 5; label: qsTr("Words read"); big: true }
                        Tell { Layout.fillWidth: true; Layout.fillHeight: true; at: 3; label: qsTr("Highlights") }
                        Tell { Layout.fillWidth: true; Layout.fillHeight: true; at: 4; label: qsTr("Bookmarks") }
                    }
                    ColumnLayout {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1; Layout.fillWidth: true
                        spacing: 0
                        Tell { Layout.fillWidth: true; Layout.fillHeight: true; at: 1; label: qsTr("Reading"); share: sh.total ? Number(sh.statOf(1)) / sh.total : 0 }
                        Tell { Layout.fillWidth: true; Layout.fillHeight: true; at: 2; label: qsTr("Finished"); share: sh.total ? Number(sh.statOf(2)) / sh.total : 0 }
                        Tell { Layout.fillWidth: true; Layout.fillHeight: true; at: 6; label: qsTr("Not started"); value: String(sh.fresh); share: sh.total ? sh.fresh / sh.total : 0 }
                    }
                }
            }
        }

        // ── the reading at a glance ──
        AppStats {
            visible: heroCard.visible && sh.stats.length > 0 && (!Theme.mxBleed || sh.height >= 430)      // in the smallest window the room goes to the books (the rail keeps the counts)
            Layout.fillWidth: true
            model: sh.stats
            minTileW: 110
            onTapped: function (i) { sh.statTapped(i); }
        }

        // T-0218: the shelf stands open on the glass, so it carries the Board's rule after its name; the count ends the line
        RowLayout {
            id: shelfHead
            visible: Theme.mxBleed && sh.books.length > 0
            Layout.fillWidth: true
            Layout.bottomMargin: sh.view === "list" ? -Theme.s2 : -Theme.s4
            spacing: Theme.s3
            AppCap { Layout.fillWidth: true; ruled: true; ruleFade: false; label: sh.shelfName }
            Text {
                textFormat: Text.PlainText
                text: String(sh.books.length)
                color: Theme.swaTextLabel
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
        }

        // ── the shelf: covers ──────────────────────────────────────────────────────────────
        GridView {
            id: grid
            visible: sh.view === "grid" && sh.books.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: !sh.spinesUp
            Layout.preferredHeight: sh.spinesUp ? sh.coverRows * grid.cellHeight : 1
            Layout.minimumHeight: sh.spinesUp ? sh.coverRows * grid.cellHeight : 0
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
                    MbBar {
                        visible: Theme.mxBleed && tile.modelData.progress > 0.001 && !tile.modelData.finished
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        height: 3; trackH: 3
                        meter: true
                        value: tile.modelData.progress
                    }
                    Rectangle {
                        visible: !Theme.mxBleed && tile.modelData.progress > 0.001 && !tile.modelData.finished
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
                    textFormat: Text.PlainText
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

        // ── T-0265: the same books as they would stand on a shelf, by their length ──
        RowLayout {
            id: board
            visible: sh.spinesUp
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 170
            spacing: Theme.s6
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                HoverHandler { id: boardHov }
                BoardFrame { id: boardFrame; anchors.fill: parent; title: qsTr("On the shelf"); note: qsTr("As tall as they are long, lit as far as they are read"); lit: boardHov.hovered }
                ReaderSpines {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s6; anchors.rightMargin: Theme.s6
                    anchors.topMargin: boardFrame.inset + Theme.s4; anchors.bottomMargin: Theme.s2
                    books: sh.books
                    hand: sh.hero ? sh.hero.path : ""
                    current: sh.current
                    onPicked: function (i) { sh.focusWanted(); sh.picked(i); }
                    onOpen: function (b) { sh.open(b); }
                    onContext: function (b, gx, gy) { sh.context(b, gx, gy); }
                }
            }
            // what the books already begun still ask of you: the sum large, then each of them
            Item {
                id: toGo
                visible: sh.roomy && sh.begun.length > 0 && sh.spell !== null
                Layout.preferredWidth: Math.round(Math.max(344, stage.width * 0.36)); Layout.maximumWidth: Layout.preferredWidth
                Layout.fillHeight: true
                HoverHandler { id: toGoHov }
                BoardFrame { id: toGoFrame; anchors.fill: parent; title: qsTr("Left to read"); note: sh.begun.length === 1 ? qsTr("1 book") : qsTr("%1 books").arg(sh.begun.length); lit: toGoHov.hovered }
                Text {
                    id: toGoSum
                    x: Theme.s6; y: toGoFrame.inset + Theme.s1
                    textFormat: Text.PlainText
                    text: toGo.visible ? sh.spell(sh.begun.reduce(function (n, x) { return n + x.left; }, 0)) : ""
                    color: Theme.swaText
                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                    font.pixelSize: Theme.tDisplay
                    font.weight: Theme.swaHeroW(Font.DemiBold)
                    renderType: Theme.textCrisp
                }
                Column {
                    id: toGoRows
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    anchors.leftMargin: Theme.s6; anchors.rightMargin: Theme.s6; anchors.bottomMargin: Theme.s5
                    anchors.top: toGoSum.bottom; anchors.topMargin: Theme.s4
                    readonly property int fits: Math.max(0, Math.floor(height / 34))
                    readonly property int rowH: toGoRows.fits > 0 ? Math.min(84, Math.floor(height / Math.min(toGoRows.fits, Math.max(1, sh.begun.length)))) : 34
                    Repeater {
                        model: toGo.visible ? sh.begun.slice(0, toGoRows.fits) : []
                        Item {
                            id: gr
                            required property var modelData
                            width: toGoRows.width; height: toGoRows.rowH
                            Text {
                                anchors.left: parent.left; anchors.right: grLeft.left; anchors.rightMargin: Theme.s4
                                y: Math.round((parent.height - 9 - height) / 2)
                                textFormat: Text.PlainText
                                text: gr.modelData.b.title
                                color: Theme.swaTextValue
                                font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                                elide: Text.ElideRight
                                renderType: Theme.textCrisp
                            }
                            Text {
                                id: grLeft
                                anchors.right: parent.right
                                y: Math.round((parent.height - 9 - height) / 2)
                                textFormat: Text.PlainText
                                text: sh.spell(gr.modelData.left)
                                color: Theme.swaTextSoft
                                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel
                                renderType: Theme.textCrisp
                            }
                            MbBar { anchors.left: parent.left; anchors.right: parent.right; y: Math.round((parent.height + grLeft.height) / 2); height: 3; trackH: 3; meter: true; value: gr.modelData.b.progress }
                        }
                    }
                }
            }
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
                AppCap { visible: list.wide; Layout.preferredWidth: 110; label: qsTr("Length") }
                AppCap { visible: list.wide; Layout.preferredWidth: 110; label: qsTr("Highlights") }
                AppCap { visible: list.wide; Layout.preferredWidth: 110; label: qsTr("Bookmarks") }
                AppCap { Layout.preferredWidth: 56; label: qsTr("Type") }
                AppCap { Layout.preferredWidth: list.progressW; label: qsTr("Progress") }
                AppCap { Layout.preferredWidth: 104; label: qsTr("Last read") }
                AppCap { Layout.preferredWidth: 64; label: qsTr("Size") }
            }
            ListView {
                id: list
                readonly property bool wide: Theme.mxBleed && list.width >= 1100          // T-0265
                readonly property int progressW: list.wide ? 240 : 110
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
                        Repeater {          // its length, its highlights, its bookmarks; nothing is said of a length nobody knows
                            model: list.wide ? [sh.spell && sh.minutesOf(lr.modelData) > 0 ? sh.spell(sh.minutesOf(lr.modelData)) : "", lr.modelData.notes > 0 ? String(lr.modelData.notes) : "", lr.modelData.marks > 0 ? String(lr.modelData.marks) : ""] : []
                            Text {
                                required property var modelData
                                Layout.preferredWidth: 110
                                textFormat: Text.PlainText
                                text: modelData
                                color: Theme.swaTextSoft
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.tLabel
                                renderType: Theme.textCrisp
                            }
                        }
                        Text {
                            Layout.preferredWidth: 56
                            textFormat: Text.PlainText
                            text: sh.kindLabel(lr.modelData.kind)
                            color: Theme.swaTextSoft
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tLabel
                            renderType: Theme.textCrisp
                        }
                        ColumnLayout {
                            Layout.preferredWidth: list.progressW
                            Layout.maximumWidth: list.progressW
                            Layout.fillWidth: false
                            spacing: 4
                            Text {
                                textFormat: Text.PlainText
                                text: sh.stateText(lr.modelData)
                                color: lr.modelData.finished ? Theme.swaOkMi : Theme.swaTextValue
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.tLabel
                                renderType: Theme.textCrisp
                            }
                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 3
                                MbBar { visible: Theme.mxBleed; anchors.verticalCenter: parent.verticalCenter; width: parent.width; meter: true; value: lr.modelData.progress }
                                Rectangle { visible: !Theme.mxBleed; anchors.fill: parent; radius: 1.5; color: Theme.soften(Theme.swaWashDim, 0.18) }
                                Rectangle { visible: !Theme.mxBleed; width: parent.width * lr.modelData.progress; height: 3; radius: 1.5; color: Theme.swaIcePrime }
                            }
                        }
                        Text {
                            Layout.preferredWidth: 104
                            textFormat: Text.PlainText
                            text: sh.ago(lr.modelData.seen)
                            color: Theme.swaTextSoft
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tLabel
                            renderType: Theme.textCrisp
                        }
                        Text {
                            Layout.preferredWidth: 64
                            textFormat: Text.PlainText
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

    // ── T-0218: one reading of the library; it is a button that shows the books it counts (the tiles' own filter) ──
    component Tell: Item {
        id: tl
        property int at: 0
        property string label: ""
        property string value: sh.statOf(tl.at)
        property real share: -1              // 0..1 of the library: a bar under it
        property bool big: false
        Accessible.role: Accessible.Button
        Accessible.name: tl.label + ", " + tl.value
        Accessible.focusable: true
        Accessible.onPressAction: sh.statTapped(tl.at)
        activeFocusOnTab: true
        Keys.onPressed: function (e) { if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { sh.statTapped(tl.at); e.accepted = true; } }
        HoverHandler { id: tlHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: sh.statTapped(tl.at) }
        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: tlHov.hovered }
        FocusRing { anchors.fill: parent; radius: Theme.r1; active: tl.activeFocus }
        Column {
            anchors.left: parent.left; anchors.right: parent.right
            anchors.leftMargin: Theme.s3; anchors.rightMargin: Theme.s3
            anchors.verticalCenter: parent.verticalCenter
            spacing: tl.big ? 0 : Theme.s1
            Item {
                width: parent.width
                height: tl.share >= 0 ? tlNum.implicitHeight : Theme.lhLabel
                AppCap { anchors.verticalCenter: parent.verticalCenter; width: tl.share >= 0 ? parent.width - tlNum.width - Theme.s3 : parent.width; label: tl.label }
                Text {
                    id: tlNum
                    visible: tl.share >= 0
                    anchors.right: parent.right
                    textFormat: Text.PlainText
                    text: tl.value
                    color: Theme.swaText
                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                    font.pixelSize: Theme.tTitle
                    font.weight: Theme.swaHeroW(Font.DemiBold)
                    renderType: Theme.textCrisp
                }
            }
            Text {
                visible: tl.share < 0
                textFormat: Text.PlainText
                text: tl.value
                color: Theme.swaText
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: tl.big ? Theme.tDisplay : Theme.tTitle
                font.weight: Theme.swaHeroW(Font.DemiBold)
                renderType: Theme.textCrisp
            }
            MbBar { visible: tl.share >= 0; width: parent.width; height: 3; trackH: 3; meter: true; value: Math.max(0, tl.share) }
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
            // the kind's own light, at the foot of a typeset cover (nothing of it on a cover that has a picture)
            Rectangle {
                visible: Theme.mxBleed && !cov.tiny && (!pic.visible || pic.status !== Image.Ready)
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                height: Math.round(parent.height * 0.42)
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.soften(Qt.color(sh.kindTone(cov.book.kind)[0]), 0) }
                    GradientStop { position: 1; color: Theme.soften(Qt.color(sh.kindTone(cov.book.kind)[0]), 0.20) }
                }
            }
            // a typeset cover for a book that has no picture
            Column {
                visible: !pic.visible || pic.status !== Image.Ready
                anchors.fill: parent
                anchors.margins: cov.tiny ? 4 : (cov.small ? 8 : 12)
                spacing: cov.tiny ? 2 : 6
                Rectangle { visible: !cov.tiny; width: 22; height: 2; color: Theme.mxBleed ? sh.kindTone(cov.book.kind)[0] : Pal.coverRule }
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
                    textFormat: Text.PlainText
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
                textFormat: Text.PlainText
                text: sh.kindLabel(cov.book.kind)
                color: Theme.mxBleed ? sh.kindTone(cov.book.kind)[1] : Pal.coverDim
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
