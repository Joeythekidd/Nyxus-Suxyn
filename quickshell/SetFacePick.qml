pragma ComponentBehavior: Bound
// SetFacePick.qml - settings-centrepieces-1212: choose a typeface by eye. Every face is a tile drawn in ITSELF
// (its name and a short sample), nine to a page, with a search field: a long menu of names all set in the interface
// face says nothing about how any of them looks. A click stores the choice like any other control.
//   key / defaultValue   the SettingsStore key it writes
//   options              [{ value, label }] (the page's list of installed families)
import QtQuick
import QtQuick.Layouts

Item {
    id: fp
    property string key: ""
    property string defaultValue: ""
    property var options: []
    property string sample: "Aa Bb Cc 0123"
    property int perPage: 9
    property string query: ""
    property int at: 0                                        // the page of tiles shown
    readonly property string value: fp.key !== "" ? String(SettingsStore.value(fp.key, fp.defaultValue)) : fp.defaultValue

    readonly property var hits: {
        var q = fp.query.trim().toLowerCase();
        if (q === "") return fp.options || [];
        var out = [];
        for (var i = 0; i < fp.options.length; ++i)
            if (String(fp.options[i].label).toLowerCase().indexOf(q) >= 0) out.push(fp.options[i]);
        return out;
    }
    readonly property int pages: Math.max(1, Math.ceil((fp.hits || []).length / fp.perPage))
    readonly property var shown: (fp.hits || []).slice(fp.at * fp.perPage, (fp.at + 1) * fp.perPage)

    // open on the page that holds the chosen face
    function toChosen() {
        var h = fp.query.trim() === "" ? (fp.options || []) : (fp.hits || []);      // straight from the list: `hits` may not have caught up yet
        for (var i = 0; i < h.length; ++i)
            if (String(h[i].value) === fp.value) { fp.at = Math.floor(i / fp.perPage); return; }
        fp.at = 0;
    }
    function select(v) { if (fp.key !== "" && String(v) !== fp.value) SettingsStore.setValue(fp.key, v); }
    onOptionsChanged: fp.toChosen()
    onKeyChanged: fp.toChosen()
    onQueryChanged: fp.at = 0
    onPagesChanged: if (fp.at > fp.pages - 1) fp.at = fp.pages - 1
    Component.onCompleted: fp.toChosen()

    Layout.fillWidth: true
    implicitHeight: col.implicitHeight + 2 * Theme.s4

    ColumnLayout {
        id: col
        x: Theme.s6; y: Theme.s4
        width: fp.width - 2 * Theme.s6
        spacing: Theme.s5

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            SetField {
                Layout.fillWidth: false; Layout.preferredWidth: 260
                placeholder: qsTr("Search %1 typefaces").arg(fp.options.length)
                onEdited: function (t) { fp.query = t; }
            }
            Item { Layout.fillWidth: true }
            MbT { px: 11.5; tone: 2; visible: fp.hits.length > 0
                  text: qsTr("Page %1 of %2").arg(fp.at + 1).arg(fp.pages) }
            SetButton { small: true; ghost: true; text: qsTr("Previous"); enabled: fp.at > 0; opacity: enabled ? 1 : 0.4; onClicked: fp.at = Math.max(0, fp.at - 1) }
            SetButton { small: true; ghost: true; text: qsTr("Next"); enabled: fp.at < fp.pages - 1; opacity: enabled ? 1 : 0.4; onClicked: fp.at = Math.min(fp.pages - 1, fp.at + 1) }
        }

        GridLayout {
            id: grid
            Layout.fillWidth: true
            visible: fp.hits.length > 0
            columns: Theme.typeScale >= 1.5 ? 1 : grid.width >= 720 ? 3 : 2
            columnSpacing: Theme.s4; rowSpacing: Theme.s4
            Repeater {
                model: fp.shown
                Item {
                    id: tile
                    required property var modelData
                    readonly property bool on: String(tile.modelData.value) === fp.value
                    Layout.fillWidth: true; Layout.preferredWidth: 1
                    implicitHeight: 74
                    MbPool { anchors.fill: parent; kind: "tile"; plain: true; radius: Theme.r1; wear: false; hover: th.hovered && !tile.on }
                    Rectangle { anchors.fill: parent; radius: Theme.r1; color: "transparent"; antialiasing: true
                                border.width: 1; border.color: Theme.mbA(tile.on ? 0.30 : 0.10) }
                    MbMark { on: tile.on; under: true }
                    Column {
                        x: Theme.s5; width: parent.width - 2 * Theme.s5; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.s2
                        Text { width: parent.width; textFormat: Text.PlainText; renderType: Theme.textCrisp; elide: Text.ElideRight
                               text: String(tile.modelData.label); color: Theme.mbW
                               font.family: String(tile.modelData.value); font.pixelSize: Theme.typePx(17) }
                        Text { width: parent.width; textFormat: Text.PlainText; renderType: Theme.textCrisp; elide: Text.ElideRight
                               text: fp.sample; color: tile.on ? Theme.mbT1 : Theme.mbT2
                               font.family: String(tile.modelData.value); font.pixelSize: Theme.typePx(12.5) }
                    }
                    HoverHandler { id: th; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: fp.select(tile.modelData.value) }
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: String(tile.modelData.label)
                    Accessible.checkable: true
                    Accessible.checked: tile.on
                    Accessible.onPressAction: fp.select(tile.modelData.value)
                }
            }
        }
        MbT { visible: fp.hits.length === 0; px: 12.5; tone: 2
              text: fp.options.length === 0 ? qsTr("No typefaces were listed") : qsTr("No typeface has that in its name") }
    }
}
