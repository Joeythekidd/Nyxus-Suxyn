// Nyxus Suxyn — the settings PAGE scaffold.
//
// Every settings page is one of these, for the same reason every surface in
// the shell is a `Pane`: so the content sits in the same place, the scrolling
// behaves the same way, and a page does not silently invent its own margins.
//
//     SetPage {
//         title: "Printers & scanners"
//         blurb: "Discover printers, watch the queue, check ink"
//         SetCard { ... }
//         SetCard { ... }
//     }
//
// ══ TRK-4300 · ONE READABLE COLUMN (owner 2026-11-20, mockup approved) ══
// Joseph: "look more normal of a setup, like normal as in Windows or Mac".
// Windows 11 Settings and macOS System Settings both stack a page's groups in
// ONE column of fixed reading width. The TRK-3215 masonry deal (two or three
// columns, cards re-parented between them as heights changed) is retired:
// it put related cards side by side in whatever order balanced the heights,
// so a page read differently at every window size. Cards now stack in the
// order the page declares them, capped at `colMax` and left-aligned on the
// same gutter as the window's header breadcrumb.
//
// The TITLE is drawn by the window now (the breadcrumb in `Settings.qml`'s
// header), so it is not repeated here; `title` is kept for API and for any
// host that wants it. The BLURB stays, as the one-line lead under the
// breadcrumb.
//
// Children go straight in. The alias targets a container this file declares
// nothing else into — see the warning in `Pane.qml` about a default-property
// alias that captures its own siblings and makes an item its own child.
import QtQuick
import QtQuick.Layouts

Item {
    id: page

    property string title: ""
    property string blurb: ""

    // Kept so every card on the page can still inherit a category stop. The
    // page chrome itself is uncoloured.
    property real tone: 0.35
    readonly property color iceHairline: Theme.lookSeam

    // Reading width of the column. Matches the window's header gutter.
    property int colMax: 880
    property int gutter: Theme.s9

    default property alias body: column.data

    // Reported upward so the window can show a scroll position; a page that
    // does not overflow reports 0.
    readonly property real scrollFraction:
        flick.contentHeight <= flick.height ? 0
        : Math.max(0, Math.min(1, flick.contentY
                                  / (flick.contentHeight - flick.height)))

    Flickable {
        id: flick
        ScrollRail { flick: flick }   // WIP-332
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: frame.implicitHeight + Theme.s9
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 3500

        ColumnLayout {
            id: frame
            x: page.gutter
            width: Math.max(0, Math.min(page.colMax, flick.width - 2 * page.gutter))
            spacing: Theme.s6

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: page.blurb !== ""
                text: page.blurb
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                wrapMode: Text.WordWrap
            }

            ColumnLayout {
                id: column
                Layout.fillWidth: true
                spacing: Theme.s7
            }
        }
    }
}
