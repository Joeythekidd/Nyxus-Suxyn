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

    readonly property var blocks: NM.blocksOf(r.text)
    readonly property var pal: ({ due: String(Theme.warn), link: String(Theme.accent), code: String(Theme.text),
                                  codeBg: String(Theme.elevated), mono: Theme.fNum })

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
                                   : cRule
                }

                Component {
                    id: cHead
                    Text {
                        readonly property int lv: blk.b.level
                        // one named size read by both the family and the size binding: reading
                        // font.pixelSize from font.family is a binding loop (same `font` property)
                        readonly property int headPx: lv === 1 ? Math.round(r.fontSize * 1.9)
                                                    : lv === 2 ? Math.round(r.fontSize * 1.45)
                                                    : lv === 3 ? Math.round(r.fontSize * 1.2) : r.fontSize
                        width: blk.width
                        topPadding: blk.b.title ? 0 : Theme.s4
                        text: NM.inlineHtml(blk.b.text, r.pal)
                        textFormat: Text.RichText
                        wrapMode: Text.Wrap
                        color: Theme.text
                        linkColor: Theme.accent
                        font.family: Theme.uiFont(headPx)
                        font.weight: Font.DemiBold
                        font.pixelSize: headPx
                        renderType: Theme.textCrisp
                        onLinkActivated: function (h) { r.linkActivated(h); }
                    }
                }

                Component {
                    id: cPara
                    Text {
                        width: blk.width
                        text: NM.inlineHtml(blk.b.text, r.pal)
                        textFormat: Text.RichText
                        wrapMode: Text.Wrap
                        lineHeight: 1.3
                        color: Theme.text
                        linkColor: Theme.accent
                        font.family: Theme.uiFont(r.fontSize)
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
                            color: Theme.textMuted
                            font.family: Theme.uiFont(r.fontSize)
                            font.pixelSize: r.fontSize
                            renderType: Theme.textCrisp
                        }
                        Text {
                            id: itemText
                            x: parent.pad + Theme.s7
                            width: parent.width - x
                            text: NM.inlineHtml(blk.b.text, r.pal)
                            textFormat: Text.RichText
                            wrapMode: Text.Wrap
                            lineHeight: 1.25
                            color: Theme.text
                            linkColor: Theme.accent
                            font.family: Theme.uiFont(r.fontSize)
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
                        readonly property color chipInk: tk.lvl === 2 ? Theme.danger : (tk.lvl === 1 ? Theme.warn : Theme.textMuted)
                        height: Math.max(taskText.implicitHeight, Theme.s8) + Theme.s1
                        readonly property real pad: blk.b.indent * Theme.s7

                        // the box
                        SmoothRect {
                            id: box
                            x: tk.pad
                            y: Math.round((Theme.s8 - height) / 2)
                            width: 16; height: 16
                            radius: 5
                            color: tk.done ? Theme.accent : Theme.soften(Theme.text, boxHov.hovered ? Theme.aWash : Theme.aFaint)
                            border.width: Theme.hair
                            border.color: tk.done ? Theme.soften(Theme.lookSeam, Theme.aFocus) : Theme.soften(Theme.text, Theme.aRim + 0.2)
                            SetGlyph {
                                anchors.centerIn: parent
                                visible: tk.done
                                name: "check"
                                size: 12
                                color: Theme.text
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
                            SetGlyph {
                                visible: blk.b.pin
                                anchors.verticalCenter: parent.verticalCenter
                                name: "star"
                                size: 12
                                color: Theme.accent
                            }
                            SmoothRect {
                                visible: blk.b.due !== "" && !tk.done
                                anchors.verticalCenter: parent.verticalCenter
                                width: chipText.implicitWidth + Theme.s5 * 2
                                height: 20
                                radius: Theme.r1
                                color: Theme.soften(tk.chipInk, 0.14)
                                border.width: Theme.hair
                                border.color: Theme.soften(tk.chipInk, 0.5)
                                Text {
                                    id: chipText
                                    anchors.centerIn: parent
                                    text: blk.b.due !== "" ? NM.dueWords(blk.b.due, r.now) : ""
                                    color: tk.chipInk
                                    font.family: Theme.fNum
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
                            text: NM.inlineHtml(blk.b.text, r.pal)
                            textFormat: Text.RichText
                            wrapMode: Text.Wrap
                            color: tk.done ? Theme.textDim : Theme.text
                            linkColor: tk.done ? Theme.textDim : Theme.accent
                            font.family: Theme.uiFont(r.fontSize)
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
                            color: Theme.soften(Theme.accent, Theme.aStrong)
                        }
                        Text {
                            id: qt
                            x: Theme.s6
                            y: Theme.s2
                            width: parent.width - x
                            text: NM.inlineHtml(blk.b.text, r.pal)
                            textFormat: Text.RichText
                            wrapMode: Text.Wrap
                            lineHeight: 1.25
                            color: Theme.textMuted
                            linkColor: Theme.accent
                            font.family: Theme.uiFont(r.fontSize)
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
                        SmoothRect {
                            anchors.fill: parent
                            radius: Theme.r1
                            color: Theme.soften(Theme.text, Theme.aFaint)
                            border.width: Theme.hair
                            border.color: Theme.soften(Theme.text, Theme.aWash)
                        }
                        Text {
                            id: cd
                            x: Theme.s5
                            y: Theme.s5
                            width: parent.width - 2 * Theme.s5
                            text: blk.b.text
                            textFormat: Text.PlainText
                            wrapMode: Text.WrapAnywhere
                            color: Theme.text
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
                                    SmoothRect {
                                        anchors.fill: parent
                                        radius: Theme.r1
                                        color: tr.index === 0 ? Theme.soften(Theme.accent, 0.12)
                                             : (tr.index % 2 === 0 ? Theme.soften(Theme.text, Theme.aFaint) : "transparent")
                                    }
                                    Row {
                                        anchors.fill: parent
                                        Repeater {
                                            model: tb.ncol
                                            delegate: Text {
                                                required property int index
                                                width: Theme.pxCell(index, tb.ncol, tr.width, 0)
                                                height: tr.height
                                                leftPadding: Theme.s5
                                                rightPadding: Theme.s4
                                                verticalAlignment: Text.AlignVCenter
                                                horizontalAlignment: (blk.b.align && blk.b.align[index] === "right") ? Text.AlignRight
                                                                   : (blk.b.align && blk.b.align[index] === "center") ? Text.AlignHCenter : Text.AlignLeft
                                                text: tr.modelData[index] !== undefined ? NM.inlineHtml(tr.modelData[index], r.pal) : ""
                                                textFormat: Text.RichText
                                                elide: Text.ElideRight
                                                color: Theme.text
                                                linkColor: Theme.accent
                                                font.family: Theme.uiFont(r.fontSize - 1)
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

                // a picture: shown at its own size up to the column's width and 420 px tall; click opens it,
                // right-click (or the corner button) offers Open / Copy / Remove. A missing file says so.
                Component {
                    id: cImage
                    Item {
                        id: pic
                        readonly property string full: blk.b.src.indexOf("/") === 0 ? blk.b.src : r.mediaRoot + "/" + blk.b.src
                        width: blk.width
                        height: img.status === Image.Ready ? img.height + Theme.s2 : Math.max(Theme.s8, miss.implicitHeight + Theme.s4)
                        Image {
                            id: img
                            source: "file://" + pic.full
                            asynchronous: true
                            cache: true
                            fillMode: Image.PreserveAspectFit
                            sourceSize.width: 1600
                            readonly property real ar: implicitWidth > 0 ? implicitHeight / implicitWidth : 0.6
                            width: Theme.px(Math.min(blk.width, implicitWidth > 0 ? implicitWidth : blk.width, 420 / Math.max(0.05, ar)))
                            height: width * ar
                            visible: status === Image.Ready
                            smooth: true
                            Rectangle { anchors.fill: parent; color: "transparent"; radius: Theme.r1; border.width: Theme.hair; border.color: Theme.soften(Theme.text, Theme.aWash) }
                            TapHandler { acceptedButtons: Qt.LeftButton; onTapped: r.imageOpen(pic.full) }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: r.imageMenu(blk.b.line, blk.b.src) }
                            HoverHandler { id: picHover; cursorShape: Qt.PointingHandCursor }
                            Rectangle {
                                visible: picHover.hovered
                                anchors.top: parent.top; anchors.right: parent.right; anchors.margins: Theme.s3
                                width: 26; height: 26; radius: 13
                                color: Theme.soften(Theme.void_, 0.80)
                                border.width: Theme.hair; border.color: Theme.soften(Theme.text, Theme.aWash)
                                Text { anchors.centerIn: parent; text: "⋯"; color: Theme.text; font.pixelSize: Theme.tHead; renderType: Theme.textCrisp }
                                TapHandler { onTapped: r.imageMenu(blk.b.line, blk.b.src) }
                            }
                        }
                        Text {
                            id: miss
                            visible: img.status === Image.Error
                            width: blk.width
                            text: qsTr("Picture missing: %1").arg(blk.b.src)
                            color: Theme.textDim
                            font.family: Theme.uiFont(r.fontSize); font.pixelSize: r.fontSize; font.italic: true
                            wrapMode: Text.Wrap
                            renderType: Theme.textCrisp
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: r.imageMenu(blk.b.line, blk.b.src) }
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
                            color: Theme.soften(Theme.lookSeam, Theme.aRule)
                        }
                    }
                }
            }
        }
    }
}
