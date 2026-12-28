pragma ComponentBehavior: Bound
// ReaderPlace.qml - T-0265: where you are in the open document, at the foot of its sidebar.
//
// The one large figure of the reading window: how much of it is read. Under it the document itself, drawn end to end: a
// book is its chapters, each as wide as it is long, a PDF is one length; what is read is light, what is ahead is a quiet
// outline, a bright dot stands at the place itself, and the bookmarks (ticks) and highlights (dots in their marker's
// colour) stand where they are. All of it is the Reader window's own measure (`rd`).
import QtQuick
import "ReaderPalette.js" as Pal

Item {
    id: pl
    property var rd: null
    readonly property real at: pl.rd ? pl.rd.progress : 0
    // the parts of it: [from, to] as fractions of the whole; a chapter of no length has no part
    readonly property var parts: {
        if (!pl.rd || !pl.rd.isBook || !(pl.rd.totalChars > 0)) return [[0, 1]];
        var out = [];
        for (var i = 0; i < pl.rd.chapters.length; i++) {
            var a = (pl.rd.chStart[i] || 0) / pl.rd.totalChars, b = a + (pl.rd.chapters[i].chars || 0) / pl.rd.totalChars;
            if (b > a) out.push([a, b]);
        }
        return out.length <= 60 ? out : [[0, 1]];
    }
    implicitHeight: col.implicitHeight

    Column {
        id: col
        width: parent.width
        spacing: Theme.s3
        Item {
            width: parent.width; height: num.implicitHeight - Theme.s4
            Text {
                id: num
                y: -Theme.s2
                textFormat: Text.PlainText
                text: String(Math.round(100 * pl.at))
                color: Theme.swaText
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tDisplay + Theme.s7
                font.weight: Theme.swaHeroW(Font.DemiBold)
                renderType: Theme.textCrisp
            }
            Text {
                anchors.left: num.right; anchors.leftMargin: Theme.s2
                y: num.y + num.baselineOffset - baselineOffset
                textFormat: Text.PlainText
                text: qsTr("% read")
                color: Theme.swaTextSoft
                font.family: Theme.fUi; font.pixelSize: Theme.tBody
                renderType: Theme.textCrisp
            }
            Column {
                visible: pl.at < 0.999 && leftT.text.length > 0
                anchors.right: parent.right
                y: num.y + num.baselineOffset - leftT.y - leftT.baselineOffset
                spacing: Theme.s1
                AppCap { anchors.right: parent.right; label: qsTr("Time left") }
                Text {
                    id: leftT
                    anchors.right: parent.right
                    textFormat: Text.PlainText
                    text: pl.rd ? pl.rd.timeLeft : ""
                    color: Theme.swaTextValue
                    font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody
                    renderType: Theme.textCrisp
                }
            }
        }
        Item {
            id: map
            width: parent.width; height: 26
            readonly property int bandY: 8
            readonly property int bandH: 8
            Repeater {
                model: pl.parts
                Item {
                    id: part
                    required property var modelData
                    readonly property real read: Math.max(0, Math.min(1, (pl.at - part.modelData[0]) / (part.modelData[1] - part.modelData[0])))
                    x: Math.round(map.width * part.modelData[0]); y: map.bandY
                    width: Math.max(1, Math.round(map.width * part.modelData[1]) - x - (part.modelData[1] < 0.9999 ? 2 : 0)); height: map.bandH
                    Rectangle { anchors.fill: parent; radius: 2; antialiasing: true; color: Theme.soften(Theme.wineLine, 0.45) }
                    Rectangle { width: Math.round(parent.width * part.read); height: parent.height; radius: 2; antialiasing: true; color: Theme.soften(Theme.swaTextSoft, 0.9) }
                }
            }
            Repeater {
                model: pl.rd ? pl.rd.lineMarks : []
                Rectangle {
                    required property var modelData
                    width: modelData.mark ? 1 : 4; height: modelData.mark ? 6 : 4; radius: modelData.mark ? 0 : 2; antialiasing: !modelData.mark
                    x: Math.round((map.width - 1) * modelData.f - (modelData.mark ? 0 : 1.5)); y: modelData.mark ? 0 : map.bandY + map.bandH + 4
                    color: modelData.mark ? Theme.swaTextValue : (Pal.marks[modelData.color] || Pal.marks.yellow).fill
                }
            }
            Item {
                x: Math.round((map.width - 1) * pl.at); y: map.bandY + map.bandH / 2
                Rectangle { x: -6; y: -6; width: 13; height: 13; radius: 6.5; antialiasing: true; color: Theme.soften(Theme.swaIcePrime, 0.22) }
                Rectangle { x: -3; y: -3; width: 7; height: 7; radius: 3.5; antialiasing: true; color: Theme.swaIcePrime }
            }
        }
        Text {
            width: parent.width
            textFormat: Text.PlainText
            text: pl.rd ? pl.rd.whereText : ""
            color: Theme.swaTextSoft
            font.family: Theme.fUi; font.pixelSize: Theme.tLabel
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
    }
}
