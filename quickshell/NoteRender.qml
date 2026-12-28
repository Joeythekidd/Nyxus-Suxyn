pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "NotesModel.js" as NM

// NoteRender — a note's text, DRAWN. The live half of Write / Split / Read.
//
// It reads the same plain text the editor holds (NotesModel.blocksOf) and draws each block on the
// shell's own tokens: no hex literal, so both looks follow. What it does that a text preview cannot:
//   • a `- [ ]` line is a real checkbox. Clicking it asks the window to flip that one box
//     (taskToggled(line, wasDone)) — the window edits the one line and nothing else
//   • `[[Another note]]` and `#tag` are links; `@2026-12-02` on a task is a due chip, "Today" / "Late"
//   • the first line is the note's title, as it is everywhere else in the app
//
// Sized by its own content: put it in a Flickable and let contentHeight follow implicitHeight.
Item {
    id: r

    property string text: ""
    property int fontSize: 13
    property var now: new Date()
    signal taskToggled(int line, bool wasDone)
    signal linkActivated(string href)
    // pictures: where a relative `![](_media/x.png)` lives (the notes folder), and what the reader asks for
    property string mediaRoot: ""
    signal imageMenu(int line, string src)
    signal imageOpen(string src)
    // audit Q1: resize / remove a picture, and attached files (chips)
    property bool editable: true
    property var fileInfo: ({})                 // rel -> { bytes, missing } (notes-io mediainfo)
    signal imageSize(int line, string size)
    signal imageRemove(int line)
    signal fileOpen(string src)
    signal fileMenu(int line, string src)
    signal fileRemove(int line)
    signal reveal(real y, real h)               // a focused picture / chip asks to be scrolled into view
    property Item lastFocus: null               // the picture / chip that last had the keyboard (View larger gives it back)
    // the blocks are rebuilt on every text change: a resize / remove made from the keyboard sets this so the picture
    // (or whatever now sits on that line) takes the keyboard back once it is drawn again
    property int refocusLine: -1
    function bytesText(n) {
        n = Number(n) || 0;
        if (n < 1024) return qsTr("%1 bytes").arg(n);
        if (n < 1048576) return qsTr("%1 KB").arg(Math.round(n / 1024));
        return qsTr("%1 MB").arg((n / 1048576).toFixed(n < 10485760 ? 1 : 0));
    }

    readonly property var blocks: NM.blocksOf(r.text)
    readonly property var pal: ({ due: String(Theme.swaWarnMi), link: String(Theme.swaAccInk), code: String(Theme.swaTextValue),
                                  codeBg: String(Theme.swaElevated), mono: Theme.fNum })

    implicitHeight: col.implicitHeight

    Column {
        id: col
        width: r.width
        spacing: Theme.s4

        Repeater {
            model: r.blocks

            delegate: Item {
                id: blk
                required property var modelData
                required property int index
                readonly property var b: blk.modelData
                width: col.width
                height: ld.item ? ld.item.height : 0

                Loader {
                    id: ld
                    width: blk.width
                    sourceComponent: blk.b.type === "h" ? cHead
                                   : blk.b.type === "p" ? cPara
                                   : blk.b.type === "li" ? cItem
                                   : blk.b.type === "task" ? cTask
                                   : blk.b.type === "quote" ? cQuote
                                   : blk.b.type === "code" ? cCode
                                   : blk.b.type === "table" ? cTable
                                   : blk.b.type === "image" ? cImage
                                   : blk.b.type === "file" ? cFile
                                   : cRule
                }

                Component {
                    id: cHead
                    Text {
                        readonly property int lv: blk.b.level
                        width: blk.width
                        topPadding: blk.b.title ? 0 : Theme.s4
                        text: NM.inlineHtml(blk.b.text, r.pal)   // plaintext-ok: NotesModel.inlineHtml escapes first (esc), then adds its own tags
                        textFormat: Text.RichText
                        wrapMode: Text.Wrap
                        color: Theme.swaTextValue
                        linkColor: Theme.swaAccInk
                        font.family: Theme.fUiTitle
                        font.weight: Font.DemiBold
                        font.pixelSize: lv === 1 ? Math.round(r.fontSize * 1.9)
                                      : lv === 2 ? Math.round(r.fontSize * 1.45)
                                      : lv === 3 ? Math.round(r.fontSize * 1.2) : r.fontSize
                        renderType: Theme.textCrisp
                        onLinkActivated: function (h) { r.linkActivated(h); }
                    }
                }

                Component {
                    id: cPara
                    Text {
                        width: blk.width
                        text: NM.inlineHtml(blk.b.text, r.pal)   // plaintext-ok: NotesModel.inlineHtml escapes first (esc), then adds its own tags
                        textFormat: Text.RichText
                        wrapMode: Text.Wrap
                        lineHeight: 1.3
                        color: Theme.swaTextValue
                        linkColor: Theme.swaAccInk
                        font.family: Theme.fUi
                        font.pixelSize: r.fontSize
                        renderType: Theme.textCrisp
                        onLinkActivated: function (h) { r.linkActivated(h); }
                        HoverHandler { cursorShape: parent.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    }
                }

                Component {
                    id: cItem
                    Item {
                        width: blk.width
                        height: Math.max(itemText.implicitHeight, Theme.s8)
                        readonly property real pad: blk.b.indent * Theme.s7
                        Text {
                            x: parent.pad
                            width: Theme.s7
                            height: Theme.s8
                            verticalAlignment: Text.AlignVCenter
                            text: blk.b.ordered ? blk.b.num + "." : "•"
                            color: Theme.swaTextSoft
                            font.family: Theme.fUi
                            font.pixelSize: r.fontSize
                            renderType: Theme.textCrisp
                        }
                        Text {
                            id: itemText
                            x: parent.pad + Theme.s7
                            width: parent.width - x
                            text: NM.inlineHtml(blk.b.text, r.pal)   // plaintext-ok: NotesModel.inlineHtml escapes first (esc), then adds its own tags
                            textFormat: Text.RichText
                            wrapMode: Text.Wrap
                            lineHeight: 1.25
                            color: Theme.swaTextValue
                            linkColor: Theme.swaAccInk
                            font.family: Theme.fUi
                            font.pixelSize: r.fontSize
                            renderType: Theme.textCrisp
                            verticalAlignment: Text.AlignVCenter
                            onLinkActivated: function (h) { r.linkActivated(h); }
                        }
                    }
                }

                Component {
                    id: cTask
                    Item {
                        id: tk
                        width: blk.width
                        readonly property bool done: blk.b.done
                        readonly property int lvl: blk.b.due !== "" ? NM.dueLevel(blk.b.due, r.now) : 0
                        readonly property color chipInk: tk.lvl === 2 ? Theme.swaDangerMi : (tk.lvl === 1 ? (Theme.mxBleed ? Theme.swaTextValue : Theme.swaWarnMi) : Theme.swaTextSoft)
                        height: Math.max(taskText.implicitHeight, Theme.s8) + Theme.s1
                        readonly property real pad: blk.b.indent * Theme.s7

                        // the box
                        RoseFace {
                            roseRadius: 4; small: true; carved: true; rimFloor: 0.66; on: tk.done; hot: boxHov.hovered
                            id: box
                            x: tk.pad
                            y: Math.round((Theme.s8 - height) / 2)
                            width: 16; height: 16
                            radius: 5
                            color: tk.done ? Theme.swaAccInk : Theme.soften(Theme.swaTextValue, boxHov.hovered ? Theme.aWash : Theme.aFaint)
                            border.width: Theme.hair
                            border.color: tk.done ? Theme.soften(Theme.swaSeamInk, Theme.aFocus) : Theme.soften(Theme.swaTextValue, Theme.aRim + 0.2)
                            Rectangle {          // T-0264: an open box is its outline here too, as on the Tasks page
                                visible: Theme.mxBleed && !tk.done
                                anchors.fill: parent; radius: parent.radius; antialiasing: true; color: "transparent"
                                border.width: Theme.hair
                                border.color: Theme.mbA(boxHov.hovered || Theme.highContrast ? 0.9 : 0.5)
                            }
                            SetGlyph { mx: Theme.mx
                                anchors.centerIn: parent
                                visible: tk.done
                                name: "check"
                                size: 12
                                color: Theme.swaTextValue
                            }
                        }
                        // a 24 px hit square around the 16 px box
                        Item {
                            x: tk.pad - Theme.s2
                            width: Theme.s8
                            height: Theme.s8
                            HoverHandler { id: boxHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: r.taskToggled(blk.b.line, tk.done) }
                        }

                        Row {
                            id: tail
                            anchors.right: parent.right
                            y: Math.round((Theme.s8 - height) / 2)
                            spacing: Theme.s3
                            SetGlyph { mx: Theme.mx
                                visible: blk.b.pin
                                anchors.verticalCenter: parent.verticalCenter
                                name: "star"
                                size: 12
                                color: Theme.swaAccInk
                            }
                            SmoothRect { property color swaInk: Theme.swaFill(tk.chipInk, 0.14); SwaPool {}
                                visible: blk.b.due !== "" && !tk.done
                                anchors.verticalCenter: parent.verticalCenter
                                width: chipText.implicitWidth + Theme.s5 * 2
                                height: 20
                                radius: Theme.r1
                                color: Theme.mxBleed ? "transparent" : Theme.soften(tk.chipInk, 0.14)
                                border.width: Theme.hair
                                border.color: Theme.mxBleed ? "transparent" : Theme.soften(tk.chipInk, 0.5)
                                Text {
                                    id: chipText
                                    anchors.centerIn: parent
                                    text: blk.b.due !== "" ? NM.dueWords(blk.b.due, r.now) : ""
                                    color: tk.chipInk
                                    font.family: Theme.fUi; font.features: ({ "tnum": 1 })
                                    font.pixelSize: Theme.tCaption + 1
                                    renderType: Theme.textCrisp
                                }
                            }
                        }

                        Text {
                            id: taskText
                            x: tk.pad + 16 + Theme.s4
                            width: Math.max(40, tail.x - x - Theme.s4)
                            y: 0
                            // a task that wraps grows its row (a fixed 32 px box centred the extra lines onto the row above)
                            height: Math.max(Theme.s8, implicitHeight)
                            verticalAlignment: Text.AlignVCenter
                            text: NM.inlineHtml(blk.b.text, r.pal)   // plaintext-ok: NotesModel.inlineHtml escapes first (esc), then adds its own tags
                            textFormat: Text.RichText
                            wrapMode: Text.Wrap
                            color: tk.done ? Theme.swaTextLabel : Theme.swaTextValue
                            linkColor: tk.done ? Theme.swaTextLabel : Theme.swaAccInk
                            font.family: Theme.fUi
                            font.pixelSize: r.fontSize
                            font.strikeout: tk.done
                            renderType: Theme.textCrisp
                            onLinkActivated: function (h) { r.linkActivated(h); }
                        }
                    }
                }

                Component {
                    id: cQuote
                    Item {
                        width: blk.width
                        height: qt.implicitHeight + Theme.s4
                        Rectangle {
                            x: 0
                            width: 3
                            height: parent.height
                            radius: 1
                            color: Theme.soften(Theme.swaAccFill, Theme.aStrong)
                        }
                        Text {
                            id: qt
                            x: Theme.s6
                            y: Theme.s2
                            width: parent.width - x
                            text: NM.inlineHtml(blk.b.text, r.pal)   // plaintext-ok: NotesModel.inlineHtml escapes first (esc), then adds its own tags
                            textFormat: Text.RichText
                            wrapMode: Text.Wrap
                            lineHeight: 1.25
                            color: Theme.swaTextSoft
                            linkColor: Theme.swaAccInk
                            font.family: Theme.fUi
                            font.italic: true
                            font.pixelSize: r.fontSize
                            renderType: Theme.textCrisp
                            onLinkActivated: function (h) { r.linkActivated(h); }
                        }
                    }
                }

                Component {
                    id: cCode
                    Item {
                        width: blk.width
                        height: cd.implicitHeight + Theme.s5 * 2
                        RoseFace {
                            asWell: true
                            anchors.fill: parent
                            radius: Theme.r1
                            color: Theme.soften(Theme.swaWashInk, Theme.aFaint)
                            border.width: Theme.hair
                            border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                        }
                        Text {
                            id: cd
                            x: Theme.s5
                            y: Theme.s5
                            width: parent.width - 2 * Theme.s5
                            text: blk.b.text
                            textFormat: Text.PlainText
                            wrapMode: Text.WrapAnywhere
                            color: Theme.swaTextValue
                            font.family: Theme.fNum
                            font.pixelSize: r.fontSize - 1
                            renderType: Theme.textCrisp
                        }
                    }
                }

                Component {
                    id: cTable
                    Item {
                        id: tb
                        width: blk.width
                        readonly property int ncol: Math.max(1, blk.b.head.length)
                        height: tbl.implicitHeight
                        Column {
                            id: tbl
                            width: parent.width
                            Repeater {
                                model: [blk.b.head].concat(blk.b.rows)
                                delegate: Item {
                                    id: tr
                                    required property var modelData
                                    required property int index
                                    width: tbl.width
                                    height: Theme.gramRowCompact - 4
                                    SmoothRect { property color swaInk: tr.index === 0 ? Theme.swaFill(Theme.swaAccFill, 0.12) : (tr.index % 2 === 0 ? Theme.swaFill(Theme.swaWashInk, Theme.aFaint) : "transparent"); SwaPool {}
                                        anchors.fill: parent
                                        radius: Theme.r1
                                        color: Theme.mxBleed ? "transparent" : tr.index === 0 ? Theme.soften(Theme.swaAccFill, 0.12)
                                             : (tr.index % 2 === 0 ? Theme.soften(Theme.swaWashInk, Theme.aFaint) : "transparent")
                                    }
                                    Row {
                                        anchors.fill: parent
                                        Repeater {
                                            model: tb.ncol
                                            delegate: Text {
                                                required property int index
                                                width: tr.width / tb.ncol
                                                height: tr.height
                                                leftPadding: Theme.s5
                                                rightPadding: Theme.s4
                                                verticalAlignment: Text.AlignVCenter
                                                horizontalAlignment: (blk.b.align && blk.b.align[index] === "right") ? Text.AlignRight
                                                                   : (blk.b.align && blk.b.align[index] === "center") ? Text.AlignHCenter : Text.AlignLeft
                                                text: tr.modelData[index] !== undefined ? NM.inlineHtml(tr.modelData[index], r.pal) : ""
                                                textFormat: Text.RichText
                                                elide: Text.ElideRight
                                                color: Theme.swaTextValue
                                                linkColor: Theme.swaAccInk
                                                font.family: Theme.fUi
                                                font.weight: tr.index === 0 ? Font.DemiBold : Font.Normal
                                                font.pixelSize: r.fontSize - 1
                                                renderType: Theme.textCrisp
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // a picture: SMALL (up to 240 px wide), MEDIUM (the default: its own size up to the column and 420 px
                // tall) or FULL (the column's width). Decoded at most 2048 px a side (sourceSize), so a giant file
                // never becomes a giant bitmap. Click = view larger; right-click / the ⋯ button = the menu; hovering
                // shows S / M / Full. Keyboard: Tab reaches it; Enter/Space view larger, 1 / 2 / 3 size, Delete removes
                // (with Undo), Menu or Shift+F10 the menu. A missing file says so, as plain text.
                Component {
                    id: cImage
                    FocusScope {
                        id: pic
                        readonly property string full: blk.b.src.indexOf("/") === 0 ? blk.b.src : r.mediaRoot + "/" + blk.b.src
                        readonly property string size: blk.b.size || "medium"
                        readonly property string label: blk.b.alt.length ? blk.b.alt : qsTr("picture")
                        width: blk.width
                        height: img.status === Image.Ready ? img.height + Theme.s2 : Math.max(Theme.s8, miss.implicitHeight + Theme.s4)
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Graphic
                        Accessible.name: qsTr("Picture: %1").arg(pic.label)
                        Accessible.description: qsTr("Enter to view larger, 1 2 3 to resize, Delete to remove")
                        Accessible.focusable: true
                        Accessible.onPressAction: r.imageOpen(pic.full)
                        onActiveFocusChanged: if (activeFocus) { r.lastFocus = pic; r.reveal(pic.mapToItem(r, 0, 0).y, pic.height); }
                        Component.onCompleted: if (r.refocusLine === blk.b.line) { r.refocusLine = -1; Qt.callLater(function () { pic.forceActiveFocus(); }); }
                        function menuHere() { r.imageMenu(blk.b.line, blk.b.src); }
                        Keys.onPressed: function (e) {
                            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { r.imageOpen(pic.full); e.accepted = true; }
                            else if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) { if (r.editable) r.imageRemove(blk.b.line); e.accepted = true; }
                            else if (e.key === Qt.Key_Menu || (e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier))) { pic.menuHere(); e.accepted = true; }
                            else if (r.editable && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) && (e.text === "1" || e.text === "2" || e.text === "3")) {
                                r.imageSize(blk.b.line, e.text === "1" ? "small" : e.text === "2" ? "medium" : "full"); e.accepted = true;
                            }
                        }
                        Image {
                            id: img
                            source: "file://" + pic.full
                            asynchronous: true
                            cache: true
                            fillMode: Image.PreserveAspectFit
                            sourceSize.width: 2048
                            sourceSize.height: 2048
                            readonly property real ar: implicitWidth > 0 ? implicitHeight / implicitWidth : 0.6
                            width: Theme.px(pic.size === "full" ? blk.width
                                          : pic.size === "small" ? Math.min(blk.width, 240, implicitWidth > 0 ? implicitWidth : 240)
                                          : Math.min(blk.width, implicitWidth > 0 ? implicitWidth : blk.width, 420 / Math.max(0.05, ar)))
                            height: width * ar
                            visible: status === Image.Ready
                            smooth: true
                            mipmap: true
                            Rectangle {
                                anchors.fill: parent
                                color: "transparent"; radius: Theme.r1
                                border.width: Theme.hair
                                border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(Theme.swaWashInk, Theme.aWash)) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                            }
                            FocusRing { anchors.fill: parent; anchors.margins: -Theme.focusW - 1; radius: Theme.r1; active: pic.activeFocus }      // T-0187: the one outline (was the frame, thickened)
                            TapHandler { acceptedButtons: Qt.LeftButton; onTapped: { pic.forceActiveFocus(); r.imageOpen(pic.full); } }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: { pic.forceActiveFocus(); r.imageMenu(blk.b.line, blk.b.src); } }
                            HoverHandler { id: picHover; cursorShape: Qt.PointingHandCursor }
                            // hover / focus tools: S · M · Full and the menu
                            Row {
                                visible: (picHover.hovered || pic.activeFocus)
                                anchors.top: parent.top; anchors.right: parent.right; anchors.margins: Theme.s3
                                spacing: Theme.s2
                                Repeater {
                                    model: r.editable ? [{ k: "small", t: qsTr("S"), tip: qsTr("Small") }, { k: "medium", t: qsTr("M"), tip: qsTr("Medium") },
                                                         { k: "full", t: qsTr("Full"), tip: qsTr("Full width") }] : []
                                    delegate: RoseFace { bare: Theme.mxBleed; SwaPlate {}
                                        plain: true; roseRadius: height / 2; small: true; pressed: rfTap1.pressed; hot: szHov.hovered; edgeInk: szb.on ? Theme.swaWeaveGlow : "transparent"
                                        id: szb
                                        required property var modelData
                                        on: pic.size === szb.modelData.k
                                        width: Math.max(26, szt.implicitWidth + Theme.s4); height: 26; radius: 13
                                        color: szb.on ? Theme.soften(Theme.swaWeave, 0.88) : Theme.soften(Theme.swaVoid, szHov.hovered ? 0.92 : 0.80)
                                        border.width: Theme.hair
                                        border.color: szb.on ? Theme.swaWeaveGlow : Theme.soften(Theme.swaTextValue, szHov.hovered ? Theme.aHover : Theme.aWash)
                                        Accessible.role: Accessible.Button
                                        Accessible.name: szb.modelData.tip
                                        Text { id: szt; anchors.centerIn: parent; text: szb.modelData.t; textFormat: Text.PlainText
                                               color: szb.on && !Theme.rose ? Theme.swaVoid : Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                                        HoverHandler { id: szHov; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { id: rfTap1; onTapped: r.imageSize(blk.b.line, szb.modelData.k) }
                                    }
                                }
                                RoseFace { bare: Theme.mxBleed; SwaPlate {}
                                    plain: true; roseRadius: height / 2; small: true; pressed: rfTap2.pressed; hot: moreHov.hovered
                                    width: 26; height: 26; radius: 13
                                    color: Theme.soften(Theme.swaVoid, moreHov.hovered ? 0.92 : 0.80)
                                    border.width: Theme.hair; border.color: Theme.soften(Theme.swaTextValue, moreHov.hovered ? Theme.aHover : Theme.aWash)
                                    Accessible.role: Accessible.Button
                                    Accessible.name: qsTr("Picture menu")
                                    Text { anchors.centerIn: parent; text: "⋯"; textFormat: Text.PlainText; color: Theme.swaTextValue; font.pixelSize: Theme.tHead; renderType: Theme.textCrisp }
                                    HoverHandler { id: moreHov; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { id: rfTap2; onTapped: r.imageMenu(blk.b.line, blk.b.src) }
                                }
                            }
                        }
                        Text {
                            id: miss
                            visible: img.status === Image.Error
                            width: blk.width
                            text: qsTr("Picture missing: %1").arg(blk.b.alt.length ? blk.b.alt : blk.b.src)
                            textFormat: Text.PlainText
                            color: Theme.swaTextLabel
                            font.family: Theme.fUi; font.pixelSize: r.fontSize; font.italic: true
                            wrapMode: Text.Wrap
                            renderType: Theme.textCrisp
                            FocusRing { anchors.fill: parent; anchors.margins: -Theme.s1; radius: Theme.r1; active: pic.activeFocus }      // T-0187: the one outline
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: r.imageMenu(blk.b.line, blk.b.src) }
                        }
                    }
                }

                // an attached file: a chip with its type, name and size. Click / Enter opens it with the default app
                // (after notes-io checks it is inside the notes folder and is not a program or script); right-click /
                // Menu offers Open, Show in Files, Remove. The name is plain text, never markup.
                Component {
                    id: cFile
                    Item {
                        id: chipRow
                        width: blk.width
                        height: chip.height + Theme.s1
                        readonly property var info: r.fileInfo[blk.b.src] || null
                        readonly property bool missing: chipRow.info !== null && chipRow.info.missing === true
                        readonly property string ext: {
                            var m = String(blk.b.src).match(/\.([A-Za-z0-9]{1,6})$/);
                            return m ? m[1].toUpperCase() : qsTr("FILE");
                        }
                        RoseFace { bare: Theme.mxBleed; SwaPlate {}
                            plain: true; pressed: rfTap3.pressed; hot: chipHov.hovered; edgeInk: chip.activeFocus ? Theme.swaRingInk : Theme.soften(Theme.swaWeave, chipHov.hovered ? Theme.aBorder : Theme.aRim); edgeInkW: chip.activeFocus ? Theme.focusW : 1
                            id: chip
                            width: Math.min(chipRow.width, 380)
                            height: 48
                            radius: Theme.r1
                            activeFocusOnTab: true
                            color: chipHov.hovered ? Theme.soften(Theme.swaWashInk, Theme.aWash) : Theme.soften(Theme.swaWashInk, Theme.aFaint)
                            border.width: chip.activeFocus ? Theme.focusW : Theme.hair
                            border.color: chip.activeFocus ? Theme.soften(Theme.swaRingInk, Theme.focusA)
                                        : Theme.soften(Theme.swaWeave, chipHov.hovered ? Theme.aBorder : Theme.aRim)
                            Accessible.role: Accessible.Button
                            Accessible.name: qsTr("Attachment: %1").arg(blk.b.name)
                            Accessible.description: qsTr("Enter to open, Menu for more, Delete to remove")
                            Accessible.focusable: true
                            Accessible.onPressAction: r.fileOpen(blk.b.src)
                            onActiveFocusChanged: if (activeFocus) { r.lastFocus = chip; r.reveal(chipRow.mapToItem(r, 0, 0).y, chipRow.height); }
                            Component.onCompleted: if (r.refocusLine === blk.b.line) { r.refocusLine = -1; Qt.callLater(function () { chip.forceActiveFocus(); }); }
                            Keys.onPressed: function (e) {
                                if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { r.fileOpen(blk.b.src); e.accepted = true; }
                                else if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) { if (r.editable) r.fileRemove(blk.b.line); e.accepted = true; }
                                else if (e.key === Qt.Key_Menu || (e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier))) { r.fileMenu(blk.b.line, blk.b.src); e.accepted = true; }
                            }
                            Rectangle { property color swaInk: Theme.swaFill(Theme.swaWeave, chipRow.missing ? Theme.aRim : Theme.aStrong); SwaPool {}
                                id: badge
                                x: Theme.s3; anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(36, badgeT.implicitWidth + Theme.s3); height: 30; radius: Theme.r1 - 2
                                color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWeave, chipRow.missing ? Theme.aRim : Theme.aStrong)
                                Text { id: badgeT; anchors.centerIn: parent; text: chipRow.ext; textFormat: Text.PlainText
                                       color: Theme.swaVoid; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; font.weight: Font.Bold; renderType: Theme.textCrisp }
                            }
                            Column {
                                anchors.left: badge.right; anchors.leftMargin: Theme.s3
                                anchors.right: parent.right; anchors.rightMargin: Theme.s4
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Text {
                                    width: parent.width
                                    text: blk.b.name
                                    textFormat: Text.PlainText
                                    elide: Text.ElideMiddle
                                    maximumLineCount: 1
                                    color: chipRow.missing ? Theme.swaTextLabel : Theme.swaTextValue
                                    font.family: Theme.fUi; font.pixelSize: r.fontSize; font.strikeout: chipRow.missing
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    width: parent.width
                                    text: chipRow.missing ? qsTr("Missing from the notes folder")
                                        : (chipRow.info ? r.bytesText(chipRow.info.bytes) + " · " : "") + qsTr("Attachment")
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: Theme.swaTextSoft
                                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                    renderType: Theme.textCrisp
                                }
                            }
                            HoverHandler { id: chipHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: rfTap3; acceptedButtons: Qt.LeftButton; onTapped: { chip.forceActiveFocus(); r.fileOpen(blk.b.src); } }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: { chip.forceActiveFocus(); r.fileMenu(blk.b.line, blk.b.src); } }
                        }
                    }
                }

                Component {
                    id: cRule
                    Item {
                        width: blk.width
                        height: Theme.s6
                        Rectangle {
                            y: Math.round((parent.height - height) / 2)
                            width: parent.width
                            height: Theme.hair
                            color: Theme.swaSeam(Theme.aRule)
                        }
                    }
                }
            }
        }
    }
}
