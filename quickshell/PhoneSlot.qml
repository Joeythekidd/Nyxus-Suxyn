// PhoneSlot.qml — phone-hub-1211: where a phone sheet lives (PhoneTrustSheet / PhoneImportSheet / PhoneFilesSheet).
// The sheet is built when it is wanted, rises in, and is dropped once it has faded out, so a closed sheet costs the
// shell nothing. The sheet's own `shown` is `slot.want && slot.up`.
import QtQuick

Loader {
    id: slot
    property bool want: false
    property bool up: false              // set once the sheet is built, so it still rises in
    anchors.fill: parent
    z: 1000
    active: false
    function _open() { slot.active = true; if (slot.item) slot.up = true; }      // wanted again while it fades out: it is still built
    onWantChanged: if (slot.want) slot._open(); else slot.up = false
    Component.onCompleted: if (slot.want) slot._open()
    onLoaded: Qt.callLater(function () { slot.up = true; })
    Connections {
        target: slot.item
        function onVisibleChanged() { if (!slot.want) Qt.callLater(slot._drop); }
    }
    function _drop() { if (!slot.want && slot.item && !slot.item.visible) slot.active = false; }
}
