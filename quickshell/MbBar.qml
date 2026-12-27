// MbBar.qml - BLACK FROM THE GLASS kit: a READING as a bar. A 2 px track (#151215) and the light building along it:
// white from faint at the root to solid at the value (Theme.mbBarFade). No groove, no lip, no glow.
//   `track`  the track's black (Theme.mbTrk; black glass: Jet, which shows in an Onyx bed, on the card's dark glass and
//            in a body's deeper core). A bar on a small Jet body with no core can take Theme.mbOnyx (a cut).
//   `value`  0..1 (the caller eases it; nothing animates in here)     `fillW` px, when the caller knows it
//   `knob`   the white point at the value, ringed black: 9 px on a reading (the day), 14 px on a control (`knobD`)
//   `marks`  quarter marks / ticks across the track (fractions 0..1)
//   `full`   the reading runs hot: the whole fill at full white (hot is never a colour)
//   `meter`  T-0185: how much of something is used or done (a drive, memory, the processor, a download). The fill is
//            the system's one meter fill: Theme.meterWine at the root running into Theme.meterCopper at the reading;
//            `full` (really wrong: nearly full) ends in Theme.lmBad instead, so copper alone never means a warning.
// The item may be taller than the track (a hit area, an old groove's box): the track centres in it.
import QtQuick

Item {
    id: b
    property real value: 0
    property real fillW: -1
    property bool knob: false
    property real knobD: 9
    property var marks: []
    property bool full: false
    property bool meter: false
    readonly property color _tip: b.full ? Theme.lmBad : Theme.meterCopper
    property real trackH: 2
    property color track: Theme.mbTrk
    height: 2
    readonly property real _v: Math.max(0, Math.min(1, b.value))
    readonly property real fw: b.fillW >= 0 ? Math.max(0, Math.min(b.width, b.fillW)) : Math.round(b.width * b._v)
    readonly property real _y: Math.round((b.height - b.trackH) / 2)
    // the marks: 1 x 8, in the track's own black, 3 px above it and 3 below
    Repeater {
        model: b.marks
        delegate: Rectangle {
            required property var modelData
            x: Math.round(b.width * Math.max(0, Math.min(1, Number(modelData)))); y: b._y - 3; width: 1; height: b.trackH + 6
            color: b.track
        }
    }
    Rectangle { x: 0; y: b._y; width: b.width; height: b.trackH; radius: b.trackH / 2; antialiasing: true; color: b.track }
    Rectangle {
        visible: b.fw > 0
        x: 0; y: b._y; width: b.fw; height: b.trackH; radius: b.trackH / 2; antialiasing: true
        gradient: Gradient { orientation: Gradient.Horizontal
            // light-meaning-1212: a full bar is a reading that runs hot or low: it takes the hot colour (white when the switch is off)
            // two-tone-1212: a hot bar is the white light turning the colour: white where it starts, the colour at the reading
            GradientStop { position: 0; color: b.meter ? Theme.meterWine : !b.full ? Theme.mbA(Theme.mbBarFade[0]) : Theme.lmTwoTone ? Theme.mbA(0.55) : Theme.lmHot }
            GradientStop { position: b.meter ? 0.65 : Theme.lmTwoTone && b.full ? Theme.lmBlendFrom : Theme.mbFadeAt
                           color: b.meter ? Theme.soften(b._tip, 0.5) : !b.full ? Theme.mbA(Theme.mbBarFade[1]) : Theme.lmTwoTone ? Theme.mbA(0.92) : Theme.lmHot }
            GradientStop { position: 1; color: b.meter ? b._tip : b.full ? Theme.lmHot : Theme.mbW } }
    }
    // the knob: white, with a 3 px ring of black round it (box-shadow 0 0 0 3px #000)
    Item {
        visible: b.knob
        x: b.fw; y: b._y + b.trackH / 2
        Rectangle { x: -(b.knobD / 2 + 3); y: x; width: b.knobD + 6; height: width; radius: width / 2; antialiasing: true; color: Theme.mbK0 }
        Rectangle { x: -b.knobD / 2; y: x; width: b.knobD; height: width; radius: width / 2; antialiasing: true; color: Theme.mbW }
    }
}
