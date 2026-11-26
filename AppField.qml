import QtQuick

// AppField — the one-line text field of the app family: a SetField with the
// old per-app "Field" API (text, hint, accepted()).
SetField {
    id: f
    property alias hint: f.placeholder
    property alias input: f.inputItem
}
