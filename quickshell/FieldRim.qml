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
    // T-0187: a field that already says what it is (an icon and a key-cap in it, alone at the head of a list) keeps its
    // shape at rest with a QUIET hairline. At Theme.fieldRimRest such a field read as a control that was always focused
    // (owner, 2026-12-24: "a bright static outline only on the Settings search box"). Under the pointer it is the rim
    // every field has; with the keyboard it wears the one focus outline.
    property bool quiet: false
    readonly property real quietRest: 0.16
    anchors.fill: parent
    color: "transparent"
    antialiasing: true
    visible: !(rim.hideOnFocus && rim.focused) && !rim.invalid
    border.width: Theme.fieldRimW
    border.color: rim.quiet && !rim.hot && !rim.focused ? Theme.mbA(rim.quietRest) : Theme.fieldRimInk(rim.hot, rim.focused)
    Behavior on border.color { enabled: Theme.mbHoverMs > 0; ColorAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
}
