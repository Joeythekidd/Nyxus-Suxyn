import ".."
import QtQuick
import QtQuick.Layouts

// One figure beside a large one (T-0218): what it is, how much, and a second figure under it. Several stand in an
// SmStats, which gives them one size; in a card too narrow for them side by side it stands them in lines, and this is
// then a name with its figure at the line's end. `valueColor` is white unless the figure itself needs attention.
// (The small print of a page, twelve figures in a grid, is SmStatCell.)
GridLayout {
    id: st
    property string label: ""
    property string value: ""
    property string sub: ""
    property color valueColor: Theme.swaText
    readonly property SmStats row: st.parent as SmStats
    readonly property bool line: st.row !== null && st.row.lines
    readonly property real nameW: nameM.advanceWidth          // as it is written side by side, whichever way it stands now
    TextMetrics { id: nameM; text: st.label; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.capitalization: Font.AllUppercase; font.pixelSize: Theme.tMicro; font.weight: Font.DemiBold; font.letterSpacing: Theme.trackMicro }
    Layout.fillWidth: true
    Layout.preferredWidth: 1
    Layout.alignment: Qt.AlignTop
    columns: st.line ? 2 : 1
    columnSpacing: Theme.s4
    rowSpacing: 1
    Text {
        id: nameT
        Layout.fillWidth: true
        Layout.alignment: st.line ? Qt.AlignBaseline : Qt.AlignTop
        renderType: Theme.textCrisp; textFormat: Text.PlainText
        text: st.label
        color: FaceKit.instDim
        // side by side it is a heading over its figure; in a line it is a name, written like those of every list here (SmInfoLine)
        font.capitalization: st.line ? Font.MixedCase : Font.AllUppercase
        font.family: st.line ? Theme.fUi : Theme.swaNum; font.features: Theme.swaTnum
        font.pixelSize: st.line ? Theme.tCaption : Theme.tMicro; font.weight: st.line ? Font.Normal : Font.DemiBold; font.letterSpacing: st.line ? 0 : Theme.trackMicro
        elide: Text.ElideRight
    }
    Text {
        Layout.fillWidth: !st.line
        Layout.alignment: st.line ? Qt.AlignBaseline : Qt.AlignTop
        renderType: Theme.textCrisp; textFormat: Text.PlainText
        text: st.value
        color: st.valueColor
        font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
        font.pixelSize: st.line ? Theme.tBody : st.row !== null ? st.row.px : Theme.tTitle
        font.weight: st.line ? Font.Normal : Theme.swaHeroW(Font.DemiBold)
        elide: Text.ElideRight
    }
    Text {
        visible: !st.line
        Layout.fillWidth: true
        renderType: Theme.textCrisp; textFormat: Text.PlainText
        text: st.sub.length ? st.sub : " "
        color: FaceKit.instDim
        font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
        font.pixelSize: Theme.tCaption
        elide: Text.ElideRight
    }
}
