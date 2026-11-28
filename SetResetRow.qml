// Nyxus Suxyn — SetResetRow: put this page back the way it came (redesign build phase, 2026-11-28).
//
// It was a bare row dropped at the foot of a page, outside any section, with a dimmed button when
// there was nothing to reset. It is now a labelled section like every other ("RESET"), and it is
// only there when it can act: nothing on the page changed, no Reset section (the owner's ruling,
// "hide actions that aren't available"). Change a setting and it appears.
//
// The name, `what`, `keys` and `cleared()` are unchanged, so no page was touched.
import QtQuick

SetCard {
    id: reset

    property string what: "this page"
    property var keys: []
    signal cleared()

    readonly property int setCount: {
        var d = SettingsStore.doc;
        var n = 0;
        for (var i = 0; i < reset.keys.length; ++i)
            if (d && d[reset.keys[i]] !== undefined && d[reset.keys[i]] !== null)
                ++n;
        return n;
    }

    heading: qsTr("Reset")
    visible: reset.setCount > 0

    SetRow {
        icon: "refresh"
        title: qsTr("Reset %1").arg(reset.what)
        sub: reset.setCount === 1 ? qsTr("One setting here differs from how it came")
                                  : qsTr("%1 settings here differ from how they came").arg(reset.setCount)
        SetButton {
            text: qsTr("Reset")
            danger: true
            confirmText: reset.setCount === 1 ? qsTr("Reset 1 setting") : qsTr("Reset %1 settings").arg(reset.setCount)
            onClicked: {
                SettingsStore.clearValues(reset.keys);
                reset.cleared();
            }
        }
    }
}
