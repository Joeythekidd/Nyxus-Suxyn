pragma ComponentBehavior: Bound
// Nyxus Suxyn — READER · the document sidebar (F9), as Evince / Okular / Preview have it:
//   Contents   the book's table of contents; the section you are in is lit
//   Pages      page thumbnails (PDF), the current page ringed, bookmarked pages starred
//   Marks      bookmarks: go, rename, remove
//   Notes      highlights and their notes, filtered by colour; copy all, export as Markdown
//   Find       every match with its sentence; the current one lit
// `rd` is the Reader window: the sidebar only shows its state and calls its functions.
import QtQuick
import QtQuick.Layouts
import "ReaderPalette.js" as Pal

Item {
    id: sd
    property var rd: null
    property string tab: "toc"
    signal tabPicked(string t)

    readonly property bool isPdf: sd.rd ? sd.rd.isPdf : false
    readonly property var tabs: {
        var t = [{ value: "toc", label: qsTr("Contents"), icon: "list" }];
        if (sd.isPdf) t.push({ value: "pages", label: qsTr("Pages"), icon: "grid" });
        t.push({ value: "marks", label: qsTr("Bookmarks"), icon: "star" });
        t.push({ value: "notes", label: qsTr("Notes"), icon: "pen" });
        if (sd.rd && (sd.rd.findHits.length || sd.rd.findOn)) t.push({ value: "find", label: qsTr("Find"), icon: "search" });
        return t;
    }
    property string noteFilter: ""

    // T-0218: what the open tab holds stands in the Board's frame, the tab's name in the wine line
    readonly property string tabName: { for (var i = 0; i < sd.tabs.length; i++) if (sd.tabs[i].value === sd.tab) return sd.tabs[i].label; return ""; }
    readonly property int pad: sideFrame.on ? Theme.s4 : 0
    BoardFrame {
        id: sideFrame
        x: 0; y: tabRow.height + Theme.s4
        width: parent.width - Theme.s4
        height: Math.max(0, parent.height - y - sd.placeH)
        title: sd.tabName
        pool: false
    }
    // T-0265: where you are, as the one large figure of the reading window; a low window keeps the height for the lists
    readonly property bool placeUp: sideFrame.on && sd.height >= 520 && !!sd.rd && sd.rd.hasDoc
    readonly property int placeH: sd.placeUp ? place.implicitHeight + placeFrame.inset + 2 * Theme.s5 + Theme.s4 : 0
    BoardFrame {
        id: placeFrame
        visible: sd.placeUp
        x: 0; y: parent.height - height
        width: parent.width - Theme.s4
        height: Math.max(0, sd.placeH - Theme.s4)
        title: qsTr("Your place")
        pool: false
        ReaderPlace {
            id: place
            x: Theme.s5; y: placeFrame.inset + Theme.s4
            width: parent.width - 2 * Theme.s5
            rd: sd.placeUp ? sd.rd : null
        }
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.rightMargin: Theme.s4
        anchors.bottomMargin: sd.placeH
        spacing: Theme.s4

        // tabs: every tab a glyph, the open one also named (so five fit the rail)
        Row {
            id: tabRow
            Layout.fillWidth: true
            Layout.bottomMargin: sideFrame.on ? sideFrame.inset + Theme.s2 : 0          // the band the frame's line and name stand in
            Layout.preferredHeight: Theme.instBtnHSm
            spacing: Theme.s2
            readonly property real iconW: 34
            readonly property real openW: Math.max(iconW, width - (sd.tabs.length - 1) * (iconW + spacing))
            Repeater {
                model: sd.tabs
                delegate: RoseFace { bare: Theme.mxBleed; SwaPlate {}
                    small: true; pressed: rfTap1.pressed; hot: tbHov.hovered
                    id: tb
                    required property var modelData
                    on: tb.modelData.value === sd.tab
                    width: tb.on ? tabRow.openW : tabRow.iconW
                    height: tabRow.height
                    radius: Theme.r1
                    color: tb.on ? Theme.soften(Theme.swaAccFill, 0.30) : Theme.soften(Theme.swaTextLabel, tbHov.hovered ? Theme.aRim : 0.08)
                    border.width: 1
                    border.color: tb.on ? Theme.soften(Theme.swaAccFill, 0.9) : Theme.soften(Theme.swaSeamInk, tbHov.hovered ? Theme.aFocus : 0.6)
                    Behavior on width { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                    Row {
                        anchors.centerIn: parent
                        spacing: Theme.s3
                        NyxIcon { anchors.verticalCenter: parent.verticalCenter; name: tb.modelData.icon; size: 14; color: tb.on ? Theme.swaTextValue : Theme.swaTextSoft }
                        Text {
                            visible: tb.on
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: tb.modelData.label
                            color: Theme.swaTextValue
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tLabel
                            font.weight: Font.DemiBold
                            renderType: Theme.textCrisp
                        }
                    }
                    HoverHandler { id: tbHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap1; onTapped: sd.tabPicked(tb.modelData.value) }
                }
            }
        }

        // ── Contents ───────────────────────────────────────────────────────────────────────
        ListView {
            id: tocList
            visible: sd.tab === "toc"
            Layout.fillWidth: true
            Layout.leftMargin: sd.pad; Layout.rightMargin: sd.pad; Layout.bottomMargin: sd.pad
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: sd.rd ? sd.rd.tocShown : []
            spacing: 1
            currentIndex: sd.rd ? sd.rd.tocCurrent : -1
            onCurrentIndexChanged: if (visible && currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
            delegate: SideRow {
                required property var modelData
                required property int index
                width: tocList.width - Theme.s5
                indent: (modelData.depth || 0) * Theme.s5
                title: modelData.title
                trail: sd.isPdf ? String(modelData.page || "")
                     : (sd.rd.totalChars > 0 && modelData.ch !== undefined ? Math.round((sd.rd.chStart[modelData.ch] || 0) / sd.rd.totalChars * 100) + "%" : "")
                current: index === tocList.currentIndex
                strong: (modelData.depth || 0) === 0
                onTapped: sd.rd.goToc(modelData)
                onContext: function (gx, gy) {
                    var m = modelData;
                    sd.rd.menuAt(gx, gy, m.title, [
                        { label: qsTr("Go to this section"), icon: "next", action: function () { sd.rd.goToc(m); } },
                        { label: qsTr("Copy the title"), icon: "clip", action: function () { sd.rd.copyText(m.title); } }
                    ]);
                }
            }
            ScrollRail { flick: tocList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
            SetEmpty {
                visible: tocList.count === 0
                anchors.centerIn: parent
                width: parent.width
                icon: "list"
                title: qsTr("No contents")
                text: qsTr("This document has no table of contents.")
            }
        }

        // ── Pages (PDF) ────────────────────────────────────────────────────────────────────
        GridView {
            id: thumbs
            visible: sd.tab === "pages" && sd.isPdf
            Layout.fillWidth: true
            Layout.leftMargin: sd.pad; Layout.rightMargin: sd.pad; Layout.bottomMargin: sd.pad
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            readonly property int cols: 2
            cellWidth: Math.floor((width - Theme.s5) / cols)
            readonly property real thumbW: cellWidth - Theme.s4
            readonly property real ratio: sd.rd ? sd.rd.pageRatio : 1.414
            cellHeight: Math.round(thumbW * ratio) + 30
            model: sd.rd && visible ? sd.rd.pages : 0
            currentIndex: sd.rd ? sd.rd.page - 1 : 0
            onCurrentIndexChanged: if (visible) positionViewAtIndex(currentIndex, GridView.Contain)
            onCountChanged: if (count > 0) Qt.callLater(function () { thumbs.positionViewAtIndex(thumbs.currentIndex, GridView.Center); })
            delegate: Item {
                id: th
                required property int index
                readonly property int n: th.index + 1
                readonly property bool cur: sd.rd && sd.rd.page === th.n
                readonly property bool marked: sd.rd && sd.rd.isMarkedPage(th.n, sd.rd.marksRev)
                width: thumbs.cellWidth
                height: thumbs.cellHeight
                Component.onCompleted: sd.rd.needThumb(th.n)
                Rectangle {
                    id: frame
                    x: Theme.s2
                    y: Theme.s2
                    width: thumbs.thumbW
                    height: thumbs.thumbW * thumbs.ratio
                    color: Pal.pagePaper.none
                    border.width: th.cur ? 2 : 1
                    border.color: Theme.mxBleed ? Theme.swaRing(th.cur ? Theme.swaIcePrime : Theme.soften(Theme.swaSeamInk, thHov.hovered ? Theme.aFocus : 0.7)) : th.cur ? Theme.swaIcePrime : Theme.soften(Theme.swaSeamInk, thHov.hovered ? Theme.aFocus : 0.7)
                    Image {
                        anchors.fill: parent
                        anchors.margins: frame.border.width
                        source: sd.rd ? sd.rd.thumbSrc(th.n, sd.rd.thumbRev) : ""
                        asynchronous: true
                        cache: false
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                    }
                    NyxIcon {
                        visible: th.marked
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 4
                        name: "star"
                        size: 14
                        color: Theme.swaWeave
                    }
                }
                Text {
                    anchors.horizontalCenter: frame.horizontalCenter
                    y: frame.y + frame.height + 4
                    textFormat: Text.PlainText
                    text: String(th.n)
                    color: th.cur ? Theme.swaTextValue : Theme.swaTextSoft
                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                    font.pixelSize: Theme.tLabel
                    font.weight: th.cur ? Font.DemiBold : Font.Normal
                    renderType: Theme.textCrisp
                }
                HoverHandler { id: thHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: sd.rd.goPage(th.n, true) }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: function (ep) {
                        var g = th.mapToItem(null, ep.position.x, ep.position.y);
                        var n = th.n;
                        sd.rd.menuAt(g.x, g.y, qsTr("Page %1").arg(n), [
                            { label: qsTr("Go to page %1").arg(n), icon: "next", action: function () { sd.rd.goPage(n, true); } },
                            { label: sd.rd.isMarkedPage(n, sd.rd.marksRev) ? qsTr("Remove bookmark") : qsTr("Bookmark this page"), icon: "star",
                              action: function () { sd.rd.toggleMarkPage(n); } },
                            { label: qsTr("Copy this page's text"), icon: "clip", action: function () { sd.rd.copyPageText(n); } }
                        ]);
                    }
                }
            }
            ScrollRail { flick: thumbs; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
        }

        // ── Bookmarks ──────────────────────────────────────────────────────────────────────
        ColumnLayout {
            visible: sd.tab === "marks"
            Layout.fillWidth: true
            Layout.leftMargin: sd.pad; Layout.rightMargin: sd.pad; Layout.bottomMargin: sd.pad
            Layout.fillHeight: true
            spacing: Theme.s3
            SetButton {
                Layout.fillWidth: true
                small: true
                icon: "star"
                text: sd.rd && sd.rd.markedHere ? qsTr("Remove this bookmark") : qsTr("Bookmark this place")
                onClicked: sd.rd.toggleMark()
            }
            ListView {
                id: markList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                spacing: 1
                model: sd.rd ? sd.rd.marksShown : []
                delegate: SideRow {
                    required property var modelData
                    required property int index
                    width: markList.width - Theme.s5
                    icon: "star"
                    iconColor: Theme.swaWeave
                    title: modelData.label
                    sub: modelData.snip || ""
                    trail: modelData.where || ""
                    current: sd.rd.markIsHere(modelData)
                    onTapped: sd.rd.goMark(modelData)
                    onContext: function (gx, gy) {
                        var m = modelData;
                        sd.rd.menuAt(gx, gy, m.label, [
                            { label: qsTr("Go to bookmark"), icon: "next", action: function () { sd.rd.goMark(m); } },
                            { label: qsTr("Rename…"), icon: "pen", action: function () { sd.rd.askRenameMark(m); } },
                            { separator: true },
                            { label: qsTr("Remove bookmark"), icon: "trash", danger: true, action: function () { sd.rd.removeMark(m); } }
                        ]);
                    }
                }
                ScrollRail { flick: markList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                SetEmpty {
                    visible: markList.count === 0
                    anchors.centerIn: parent
                    width: parent.width
                    icon: "star"
                    title: qsTr("No bookmarks")
                    text: qsTr("Press Ctrl+B to bookmark the place you are reading.")
                }
            }
        }

        // ── Notes & highlights ─────────────────────────────────────────────────────────────
        ColumnLayout {
            visible: sd.tab === "notes"
            Layout.fillWidth: true
            Layout.leftMargin: sd.pad; Layout.rightMargin: sd.pad; Layout.bottomMargin: sd.pad
            Layout.fillHeight: true
            spacing: Theme.s3
            // colour filter
            Row {
                Layout.fillWidth: true
                spacing: Theme.s2
                Repeater {
                    model: [""].concat(Pal.markOrder)
                    delegate: Rectangle { property color swaInk: dot.modelData === "" ? Theme.swaFill(Theme.swaTextLabel, dot.on ? 0.3 : 0.08) : Pal.marks[dot.modelData].fill; SwaPool {}
                        id: dot
                        required property var modelData
                        readonly property bool on: sd.noteFilter === dot.modelData
                        width: dot.modelData === "" ? allT.implicitWidth + Theme.s5 : 22
                        height: 22
                        radius: 11
                        color: Theme.mxBleed ? "transparent" : dot.modelData === "" ? Theme.soften(Theme.swaTextLabel, dot.on ? 0.3 : 0.08) : Pal.marks[dot.modelData].fill
                        opacity: dot.modelData === "" || dot.on || sd.noteFilter === "" ? 1 : 0.45
                        border.width: dot.on ? 2 : 1
                        border.color: Theme.mxBleed ? "transparent" : dot.on ? Theme.swaTextValue : Theme.soften(Theme.swaSeamInk, 0.7)
                        Text {
                            id: allT
                            visible: dot.modelData === ""
                            anchors.centerIn: parent
                            text: qsTr("All")
                            color: Theme.swaTextValue
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tLabel
                            renderType: Theme.textCrisp
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: sd.noteFilter = dot.modelData }
                    }
                }
            }
            ListView {
                id: noteList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                spacing: Theme.s2
                model: sd.rd ? sd.rd.notesShown(sd.noteFilter, sd.rd.hlRev) : []
                delegate: Item {
                    id: nr
                    required property var modelData
                    width: noteList.width - Theme.s5
                    height: nCol.implicitHeight + Theme.s4 * 2
                    RoseFace {
                        plain: true; asRow: true; pressed: rfTap2.pressed; hot: nHov.hovered
                        anchors.fill: parent
                        radius: Theme.r1
                        color: nHov.hovered ? Theme.soften(Theme.swaWashDim, Theme.aRim) : Theme.soften(Theme.swaWashDim, 0.05)
                    }
                    Rectangle {
                        x: 0; y: Theme.s3
                        width: 3; height: parent.height - 2 * Theme.s3
                        radius: 1.5
                        color: (Pal.marks[nr.modelData.color] || Pal.marks.yellow).fill
                    }
                    ColumnLayout {
                        id: nCol
                        x: Theme.s5
                        y: Theme.s4
                        width: parent.width - Theme.s5 - Theme.s3
                        spacing: Theme.s2
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: "“" + String(nr.modelData.text || "").replace(/\s+/g, " ") + "”"
                            color: Theme.swaTextValue
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            wrapMode: Text.WordWrap
                            maximumLineCount: 4
                            elide: Text.ElideRight
                            renderType: Theme.textCrisp
                        }
                        Text {
                            visible: !!(nr.modelData.note && nr.modelData.note.length)
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: nr.modelData.note || ""
                            color: Theme.swaIcePrime
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            font.italic: true
                            wrapMode: Text.WordWrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            renderType: Theme.textCrisp
                        }
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: nr.modelData.where || ""
                            color: Theme.swaTextSoft
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tMicro
                            elide: Text.ElideRight
                            renderType: Theme.textCrisp
                        }
                    }
                    HoverHandler { id: nHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap2; onTapped: sd.rd.goHighlight(nr.modelData) }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: function (ep) {
                            var g = nr.mapToItem(null, ep.position.x, ep.position.y);
                            sd.rd.highlightMenu(nr.modelData, g.x, g.y);
                        }
                    }
                }
                ScrollRail { flick: noteList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                SetEmpty {
                    visible: noteList.count === 0
                    anchors.centerIn: parent
                    width: parent.width
                    icon: "pen"
                    title: sd.noteFilter === "" ? qsTr("No highlights yet") : qsTr("None in this colour")
                    text: qsTr("Select text, then pick a colour. Ctrl+H highlights in the last colour.")
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                SetButton { Layout.fillWidth: true; small: true; icon: "clip"; text: qsTr("Copy all"); onClicked: sd.rd.copyNotes() }
                SetButton { Layout.fillWidth: true; small: true; icon: "dl"; text: qsTr("Export…"); onClicked: sd.rd.exportNotes(true) }
            }
        }

        // ── Find results ───────────────────────────────────────────────────────────────────
        ColumnLayout {
            visible: sd.tab === "find"
            Layout.fillWidth: true
            Layout.leftMargin: sd.pad; Layout.rightMargin: sd.pad; Layout.bottomMargin: sd.pad
            Layout.fillHeight: true
            spacing: Theme.s3
            Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: !sd.rd ? "" : sd.rd.findBusy ? qsTr("Searching…")
                    : sd.rd.findHits.length ? (sd.rd.findHits.length >= 2000 ? qsTr("2000+ matches for “%1”").arg(sd.rd.lastQuery)
                        : sd.rd.findHits.length === 1 ? qsTr("1 match for “%1”").arg(sd.rd.lastQuery)
                        : qsTr("%1 matches for “%2”").arg(sd.rd.findHits.length).arg(sd.rd.lastQuery))
                    : sd.rd.lastQuery.length ? qsTr("No matches for “%1”").arg(sd.rd.lastQuery) : qsTr("Type in the find box above.")
                color: Theme.swaTextSoft
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            ListView {
                id: findList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                spacing: 1
                model: sd.rd ? Math.min(sd.rd.findHits.length, 500) : 0
                currentIndex: sd.rd ? sd.rd.findAt : -1
                onCurrentIndexChanged: if (visible && currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                delegate: SideRow {
                    required property int index
                    readonly property var hit: sd.rd.findHits[index] || ({})
                    width: findList.width - Theme.s5
                    rich: true
                    title: sd.rd.markSnip(hit.snip || "")
                    trail: sd.isPdf ? qsTr("p. %1").arg(hit.page) : sd.rd.chapterShort(hit.ch)
                    current: index === findList.currentIndex
                    tall: true
                    onTapped: sd.rd.jumpHitTo(index)
                }
                ScrollRail { flick: findList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
            }
        }
    }

    // ── a row of the sidebar ───────────────────────────────────────────────────────────────────
    component SideRow: Item {
        id: row
        property string title: ""
        property string sub: ""
        property string trail: ""
        property string icon: ""
        property color iconColor: Theme.swaTextSoft
        property real indent: 0
        property bool current: false
        property bool strong: false
        property bool rich: false
        property bool tall: false
        signal tapped()
        signal context(real gx, real gy)
        height: row.tall || row.sub.length ? Math.max(48, rCol.implicitHeight + Theme.s4 * 2) : 34
        RoseFace {
            plain: true; asRow: true; on: row.current; pressed: rfTap3.pressed; hot: rHov.hovered
            anchors.fill: parent
            radius: Theme.r1
            color: row.current ? Theme.soften(Theme.swaAccFill, 0.20)
                 : rHov.hovered ? Theme.soften(Theme.swaWashDim, Theme.aRim) : "transparent"
        }
        Rectangle {
            visible: !Theme.rose && (row.current)
            x: 0; y: Theme.s3
            width: 2; height: parent.height - 2 * Theme.s3
            radius: 1
            color: Theme.swaIcePrime
        }
        NyxIcon {
            id: rIcon
            visible: row.icon.length > 0
            x: Theme.s4 + row.indent
            anchors.verticalCenter: parent.verticalCenter
            name: row.icon || "note"
            size: 14
            color: row.iconColor
        }
        ColumnLayout {
            id: rCol
            x: Theme.s4 + row.indent + (rIcon.visible ? 14 + Theme.s3 : 0)
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - Theme.s3 - (rTrail.visible ? rTrail.implicitWidth + Theme.s3 : 0)
            spacing: 1
            Text {
                Layout.fillWidth: true
                text: row.title   // plaintext-ok: rich only when the caller sets rich: true and escapes (Reader.markSnip uses win.esc)
                textFormat: row.rich ? Text.StyledText : Text.PlainText
                color: row.current ? Theme.swaTextValue : (row.strong ? Theme.swaTextValue : Theme.swaTextSoft)
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                font.weight: row.current || row.strong ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
                wrapMode: row.tall ? Text.WordWrap : Text.NoWrap
                maximumLineCount: row.tall ? 3 : 1
                renderType: Theme.textCrisp
            }
            Text {
                visible: row.sub.length > 0
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: row.sub
                color: Theme.swaTextSoft
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: Text.WordWrap
                renderType: Theme.textCrisp
            }
        }
        Text {
            id: rTrail
            visible: row.trail.length > 0
            anchors.right: parent.right
            anchors.rightMargin: Theme.s3
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: row.trail
            color: Theme.swaTextSoft
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tMicro
            renderType: Theme.textCrisp
        }
        HoverHandler { id: rHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: rfTap3; onTapped: row.tapped() }
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: function (ep) {
                var g = row.mapToItem(null, ep.position.x, ep.position.y);
                row.context(g.x, g.y);
            }
        }
    }
}
