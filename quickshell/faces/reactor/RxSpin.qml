// REACTOR · a pivot: an empty item at (cx, cy) whose rotation turns every
// child about that point. Children draw centred on 0,0. Transform only.
import QtQuick

Item {
    property real cx: 0
    property real cy: 0
    x: cx; y: cy
    width: 0; height: 0
}
