pragma ComponentBehavior: Bound
// Nyxus Suxyn — SetCard: a SECTION of a Settings page (redesign build phase, 2026-11-28).
//
// Ported from the approved preview's StSection (.preview-home/shell/StSection.qml): a small-caps
// label, an optional summary chip on its right, and the section's rows under it. NO BOX. The rows
// are the cards (SetRow draws its own); sections are told apart by the label and by the page's
// s9 rhythm, never by a frame around them.
//
// WHAT CHANGED from the card this replaces: it drew ONE slab around all its rows and ruled a
// hairline between them, carried a "?" dot beside the heading and a help line under itself.
// The name and every property the 56 pages use are kept (`heading`, `note`, `brief`, `tone`,
// `bare`, the default `rows` slot), so no page had to be rewritten to change shape.
//
//   summary / summaryTone   NEW, optional: the chip on the label's right ("Connected", "4 in range")
//
// A child that is NOT a SetRow (a thumbnail grid, a map, a list a page built by hand) still needs
// a card under it, so this draws one behind each such child. `bare: true` asks for none.
//
// HELP TEXT (`note`): the approved pages carry no "?" and no footnote, so the note is shown only
// when the owner has asked for help text everywhere (Prefs.settingsHelp). Nothing is deleted: the
// wording is still in every page, one switch away.
import QtQuick
import QtQuick.Layouts

Item {
    id: card

    property string heading: ""
    property string note: ""
    property string brief: ""
    property bool noteOpen: false          // kept: pages bind it; nothing here toggles it any more
    property string summary: ""
    property string summaryTone: "dim"
    property real tone: 0.35
    property bool bare: false
    default property alias rows: rowColumn.data

    // A section made only of rows, none of them available, would be a label over nothing. It is
    // judged from the rows' own `available` (never from what is visible, which would latch shut).
    readonly property bool allRowsUnavailable: {
        var kids = rowColumn.children, rows = 0;
        for (var i = 0; i < kids.length; i++) {
            var k = kids[i];
            if (!k || k.isSetRow !== true) {
                if (k && k.objectName !== undefined && String(k).indexOf("Repeater") >= 0) continue;
                return false;
            }
            rows++;
            if (k.available) return false;
        }
        return rows > 0;
    }
    visible: !card.allRowsUnavailable

    Layout.fillWidth: true
    Layout.alignment: Qt.AlignTop
    implicitHeight: shell.implicitHeight
    implicitWidth: 480

    ColumnLayout {
        id: shell
        width: card.width
        spacing: Theme.s4

        Item {
            // a section with nothing under it right now shows no label either
            visible: (card.heading !== "" || card.summary !== "") && rowColumn.implicitHeight > 0
            Layout.fillWidth: true
            implicitHeight: 20
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: card.heading.toUpperCase(); color: Theme.textSoft
                font.family: Theme.fNum; font.pixelSize: Theme.tLabel; font.letterSpacing: Theme.trackLabel
                renderType: Theme.textCrisp
            }
            Loader {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                active: card.summary !== ""
                sourceComponent: SetChip { text: card.summary; tone: card.summaryTone; height: 20 }
            }
        }

        Item {
            Layout.fillWidth: true
            implicitHeight: rowColumn.implicitHeight
            // a card under every child that does not draw its own
            Repeater {
                model: card.bare ? 0 : rowColumn.children.length
                delegate: StartSlab {
                    required property int index
                    readonly property var kid: rowColumn.children[index]
                    // a strip of buttons, a lone chooser or slider under its row is not a card:
                    // it sits on the page like the approved text actions do
                    visible: kid !== undefined && kid !== null && kid.isSetRow !== true
                             && kid.visible && kid.height > 48
                    x: 0
                    y: kid ? kid.y : 0
                    width: rowColumn.width
                    height: kid ? kid.height : 0
                    cornerRadius: Theme.r2
                    level: 1
                    floorOn: true
                    ground: Theme.elevated
                }
            }
            ColumnLayout {
                id: rowColumn
                width: parent.width
                spacing: Theme.s2
                // EVEN RHYTHM: when any row of this section has a caption, every row of it takes the
                // captioned height, so a row with only a title is not a shorter card among taller ones
                // (the page verifier failed About for exactly that: 42 px rows among 54 px ones).
                readonly property bool anyCaption: {
                    var k = rowColumn.children;
                    for (var i = 0; i < k.length; i++)
                        if (k[i] && k[i].isSetRow === true && k[i].visible && String(k[i].caption) !== "") return true;
                    return false;
                }
            }
        }

        Text {
            renderType: Theme.textCrisp
            visible: card.note !== "" && Prefs.settingsHelp
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s2
            Layout.rightMargin: Theme.s2
            textFormat: Text.PlainText
            text: card.note
            color: Theme.textLabel
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption + 1
            wrapMode: Text.WordWrap
        }
    }
}
