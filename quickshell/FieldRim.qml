// FieldRim.qml - the rest rim of a text-entry field (field-rest-edge-1212). A field is a control, so it shows its shape at
// rest: a hairline in white at Theme.fieldRimRest, Theme.fieldRimHover under the pointer, Theme.fieldRimFocus when it has
// the keyboard. Drop it in a field's box (anchors.fill: parent, the field's radius):
//     FieldRim { radius: 10; hot: hh.hovered; focused: input.activeFocus }
// `hideOnFocus` (default true): a field that already draws its own focus ring (MbPool's white ring 3 px off) keeps exactly
// that ring on focus, so the rim steps aside and focus looks as it always did. A field with no ring of its own sets it false.
import QtQuick

Rectangle {
    id: rim
    property bool hot: false
    property bool focused: false
    property bool hideOnFocus: true
    property bool invalid: false          // a field that is refused draws its own warning ring; the rim steps aside too
    anchors.fill: parent
    color: "transparent"
    antialiasing: true
    visible: !(rim.hideOnFocus && rim.focused) && !rim.invalid
    border.width: Theme.fieldRimW
    border.color: Theme.fieldRimInk(rim.hot, rim.focused)
    Behavior on border.color { enabled: Theme.mbHoverMs > 0; ColorAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
}
