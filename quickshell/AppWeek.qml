// Nyxus Suxyn — AppWeek: an app's last seven days as seven columns, oldest on the left and today on the right
// (one-surface-1212, the owner 12-12: each app gets one drawing of its own, in the Vitals line style).
//
// Nothing new is drawn here: the columns are the Vitals widget's per-core strip (MbPaint.cores with the same token bag),
// so they change with it. Each column is that day's count against the busiest day of the week. Under them the day
// letters, today's in white; then one line saying what was counted.
//   counts   seven numbers, today LAST      note   the line under the letters ("3 notes edited this week")
import QtQuick
import QtQuick.Layouts
import "MbPaint.js" as MbPaint

Item {
    id: wk
    property var counts: [0, 0, 0, 0, 0, 0, 0]
    property string note: ""
    readonly property int colGap: 5         // the painter's own gap between columns (MbPaint.cores), not a layout gap

    readonly property var cs: {
        var mx = 1, out = [];
        for (var i = 0; i < 7; i++) mx = Math.max(mx, wk.counts[i] || 0);
        for (var j = 0; j < 7; j++) out.push((wk.counts[j] || 0) / mx);
        return out;
    }
    readonly property var letters: {
        var out = [], d = new Date();
        for (var i = 6; i >= 0; i--) { var x = new Date(d.getFullYear(), d.getMonth(), d.getDate() - i); out.push(Qt.locale().dayName(x.getDay(), Locale.NarrowFormat)); }
        return out;
    }
    readonly property var bag: ({ trk: Theme.mbTrk, core: Theme.mbCore, stem: Theme.glassRich, meter: Theme.glassTone && !Theme.glassRich,
                                  t2: Theme.mbT2, arc: Theme.mbArcFade, line: Theme.mbLineFade, at: Theme.mbFadeAt })

    Layout.fillWidth: true
    Layout.leftMargin: Theme.s4; Layout.rightMargin: Theme.s4
    implicitHeight: col.implicitHeight

    Accessible.role: Accessible.StaticText
    Accessible.name: wk.note

    ColumnLayout {
        id: col
        width: parent.width
        spacing: Theme.s2
        Canvas {
            id: cv
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            renderTarget: Canvas.Image
            readonly property var cs: wk.cs
            readonly property var bag: wk.bag
            onCsChanged: requestPaint()
            onBagChanged: requestPaint()
            onWidthChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()
            onPaint: MbPaint.cores(getContext("2d"), width, height, cv.cs, cv.bag)
        }
        Row {
            Layout.fillWidth: true
            Repeater {
                model: 7
                Text {
                    required property int index
                    // the painter's columns: 7 across with its gap between; each letter sits under its own column
                    width: (cv.width + wk.colGap) / 7
                    rightPadding: wk.colGap
                    horizontalAlignment: Text.AlignHCenter
                    text: wk.letters[index]; textFormat: Text.PlainText
                    color: index === 6 ? Theme.swaW : Theme.swaT2
                    font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: index === 6 ? Font.Medium : Font.Normal
                    renderType: Theme.textCrisp
                }
            }
        }
        Text {
            Layout.fillWidth: true
            visible: wk.note !== ""
            text: wk.note; textFormat: Text.PlainText; wrapMode: Text.WordWrap
            color: Theme.swaT2; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.features: Theme.swaTnum
            renderType: Theme.textCrisp
        }
    }
}
