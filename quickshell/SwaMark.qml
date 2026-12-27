// SwaMark.qml - BLACK FROM THE GLASS, the apps' part of the kit (sw-apps-1211): a list row lying in an Onyx bed cannot get
// any deeper, so the white point says it - solid = chosen, a hollow ring = under the pointer. `side` "right" | "left" | "top"
// (top = the upper right corner, for a tile or a day). theme_bleed false: nothing is made.
import QtQuick

Loader {
    id: mk
    property bool on: false
    property bool hover: false
    property string side: "right"
    property real inset: 6
    active: Theme.mxBleed && (mk.on || mk.hover)
    width: 5; height: 5
    x: mk.side === "left" ? mk.inset : (mk.parent ? mk.parent.width : 0) - 5 - mk.inset
    y: mk.side === "top" ? mk.inset : Math.round(((mk.parent ? mk.parent.height : 0) - 5) / 2)
    sourceComponent: MbDot { hollow: !mk.on }
}
