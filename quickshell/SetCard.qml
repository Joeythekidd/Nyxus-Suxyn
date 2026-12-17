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
                text: card.heading.toUpperCase(); color: Theme.mxBleed ? Theme.mbT2 : Theme.textSoft
                font.family: Theme.mxBleed ? Theme.fUi : Theme.fNum; font.pixelSize: Theme.mxBleed ? Theme.typePx(9) : Theme.tLabel
                font.weight: Theme.mxBleed ? Font.Medium : Font.Normal
                font.letterSpacing: Theme.mxBleed ? 0.3 * 9 * Theme.typeScale : Theme.trackLabel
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
            // Midnight Ink: ONE matte well per section (grouped list); the rows inside are told apart by hairlines
            // 12-11 BLACK FROM THE GLASS: the section is ONE tile pool (rows sit in it, told apart by a faint fade)
            MbPool { visible: Theme.mxBleed && !card.bare && rowColumn.implicitHeight > 0; anchors.fill: rowColumn; kind: "tile"; radius: Theme.r2 }
            Loader { active: !Theme.mxBleed && !card.bare && rowColumn.implicitHeight > 0; visible: active; anchors.fill: rowColumn
                sourceComponent: MatteWell { mx: Theme.mx; radius: Theme.r2; role: "body" } }
            ColumnLayout {
                id: rowColumn
                width: parent.width
                spacing: 0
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
            color: Theme.mxBleed ? Theme.mbT3 : Theme.textLabel
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption + 1
            wrapMode: Text.WordWrap
        }
    }
}
