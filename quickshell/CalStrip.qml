pragma ComponentBehavior: Bound
// CalStrip.qml - T-0265: one day, drawn from midnight to midnight.
//
// Calendar's own drawing. A hairline is the day, a short notch every hour and a taller one every six; each timed event
// stands on it as a block in its own colour, as wide as it is long, and events that overlap stand one over the other.
// On today the part that is over is quiet and a needle with a bright dot stands at the minute it is.
// It draws what it is given and nothing else: no event, no block. It has no clock of its own (`at` is the window's).
//
//   spans    [{ s, e, lane, lanes, color, over }]  minutes of the day (CalendarLayout.layoutDay's places)
//   at       now, as a fraction of the day; only drawn while `today`
//   ap       12-hour hour names
import QtQuick
import "CalendarLayout.js" as CL

Item {
    id: st
    property var spans: []
    property bool today: false
    property real at: 0
    property bool ap: false
    property bool lost: false                                // T-0276: this day was not read: said over the line, which is then not an empty day
    property int blockH: 26                                  // the room the blocks have over the line
    readonly property int base: st.blockH + Theme.s4         // where the line runs
    implicitHeight: st.base + Theme.s4 + hourM.height
    FontMetrics { id: hourM; font.family: Theme.swaNum; font.pixelSize: Theme.tMicro }

    // the part of today that is over: a breath of the pool's wine, up to the needle
    Rectangle {
        visible: st.today
        y: Theme.s2; height: st.base - y; width: Math.round(st.width * st.at)
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0) }
            GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0.85) } }
    }
    Rectangle { y: st.base; width: st.width; height: 1; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
    Repeater {
        model: 25
        Rectangle {
            required property int index
            readonly property bool six: index % 6 === 0
            x: Math.round((st.width - 1) * index / 24); y: st.base + 1
            width: 1; height: six ? 5 : 2
            color: six ? Theme.swaTextLabel : Theme.soften(Theme.swaTextLabel, 0.45)
        }
    }
    Repeater {
        model: st.spans
        Rectangle {
            id: blk
            required property var modelData
            readonly property int rowH: Math.max(4, Math.floor((st.blockH - 2 * (blk.modelData.lanes - 1)) / blk.modelData.lanes))
            x: Math.round(st.width * blk.modelData.s / 1440)
            width: Math.max(3, Math.round(st.width * (blk.modelData.e - blk.modelData.s) / 1440) - 1)
            height: blk.rowH; y: st.base - 2 - (blk.modelData.lane + 1) * blk.rowH - 2 * blk.modelData.lane
            radius: 2; antialiasing: true
            color: Theme.soften(blk.modelData.color, blk.modelData.over ? 0.34 : 0.86)
        }
    }
    Item {
        visible: st.today
        x: Math.round((st.width - 1) * st.at)
        Rectangle { x: 0; y: Theme.s2; width: 1; height: st.base - y; color: Theme.swaIcePrime }
        Rectangle { x: -5; y: st.base - 5; width: 11; height: 11; radius: 5.5; antialiasing: true; color: Theme.soften(Theme.swaIcePrime, 0.18) }
        Rectangle { x: -2; y: st.base - 2; width: 5; height: 5; radius: 2.5; antialiasing: true; color: Theme.swaIcePrime }
    }
    Text {
        // at the right end; late in the day the needle stands there, and the words stand before it
        readonly property real needle: Math.round((st.width - 1) * st.at)
        visible: st.lost
        x: st.today && needle > st.width - width - Theme.s4 ? needle - width - Theme.s4 : st.width - width
        y: Math.max(0, st.base - height - Theme.s2)
        text: qsTr("not read")
        textFormat: Text.PlainText
        color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
        renderType: Theme.textCrisp
    }
    Repeater {
        model: [6, 12, 18]
        Text {
            required property int modelData
            x: Math.round(st.width * modelData / 24 - width / 2); y: st.base + Theme.s4
            text: CL.hourLabel(modelData, st.ap)
            textFormat: Text.PlainText
            color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro
            renderType: Theme.textCrisp
        }
    }
}
