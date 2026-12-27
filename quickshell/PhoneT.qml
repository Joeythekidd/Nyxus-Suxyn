// PhoneT.qml — phone-hub-1211: the phone hub's words in the look that is on. Theme Master = MxT as it is; BLACK FROM
// THE GLASS (Theme.mxBleed) = the same box in white and the three warm off-whites. One typeface, tabular figures.
import QtQuick

MxT {
    id: t
    color: t.lit ? Theme.phLight : t.tone >= 3 ? Theme.phT3 : t.tone === 2 ? Theme.phT2 : Theme.phT1
    font.features: ({ "tnum": 1 })
}
