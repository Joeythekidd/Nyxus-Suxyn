import ".."
import QtQuick
import QtQuick.Layouts

// THE FIGURES BESIDE A LARGE ONE (T-0218), each an SmStat: side by side, each as wide as the next, and all written at
// one size. A card short of room writes all of them smaller; one too narrow for that, or for a name, stands them under
// each other, a name and its figure to a line. So a figure is never cut and never larger than its neighbour.
GridLayout {
    id: ss
    // the widest figure any of them may tell. The size comes from it and not from what they tell now, so nothing here
    // changes its size while the readings run
    property string room: "88.8 MB/s"
    readonly property var kids: ss.children
    readonly property int count: { var n = 0; for (var i = 0; i < ss.kids.length; i++) if (ss.kids[i].visible) n++; return Math.max(1, n); }
    readonly property real nameW: { var w = 0; for (var i = 0; i < ss.kids.length; i++) if (ss.kids[i].visible) w = Math.max(w, ss.kids[i].nameW || 0); return w; }
    readonly property real each: (ss.width - (ss.count - 1) * Theme.s5) / ss.count
    readonly property int px: ss.each > 0 ? Math.min(Theme.tTitle, Math.floor(Theme.tTitle * ss.each / Math.max(1, widest.advanceWidth))) : Theme.tTitle
    readonly property bool tight: ss.each > 0 && (ss.px < Theme.tHead || ss.nameW > ss.each + Theme.trackMicro)
    property bool also: false          // the card beside this one stands its figures in lines: then so does this one (hand it that one's `tight`)
    readonly property bool lines: ss.tight || ss.also
    TextMetrics { id: widest; font.family: Theme.swaNum; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tTitle; font.weight: Theme.swaHeroW(Font.DemiBold); text: ss.room }
    Layout.fillWidth: true
    columns: ss.lines ? 1 : ss.count
    uniformCellWidths: true
    columnSpacing: Theme.s5
    rowSpacing: Theme.s1
}
