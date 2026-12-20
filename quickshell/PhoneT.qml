// PhoneT.qml — phone-hub-1211: the phone hub's words in the look that is on. Theme Master = MxT as it is; BLACK FROM
// THE GLASS (Theme.mxBleed) = the same box in white and the three warm off-whites, one typeface (no monospace).
import QtQuick

MxT {
    id: t
    color: t.lit ? Theme.phLight : t.tone >= 3 ? Theme.phT3 : t.tone === 2 ? Theme.phT2 : Theme.phT1
    font.family: t.mono && !Theme.mxBleed ? Theme.fNum : Theme.fUi
    font.features: Theme.mxBleed ? ({ "tnum": 1 }) : ({})
}
