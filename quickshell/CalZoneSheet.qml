import QtQuick
import QtQuick.Layouts

// ── CALENDAR · THE TIME-ZONE PICKER ─────────────────────────────────────────
// Every zone this machine knows (the helper's `tzlist`), searchable by city, region or abbreviation, with its
// offset from UTC now and from THIS machine. Enter picks the first match, arrows move, Esc closes.
//     CalZoneSheet { id: zs; app: win }     zs.open()      → sets app.edTz
CalSheet {
    id: zs
    required property var app
    property var all: []
    property string q: ""
    property int cur: 0
    readonly property var view: {
        var s = zs.q.trim().toLowerCase(), out = [];
        for (var i = 0; i < zs.all.length; i++) {
            var z = zs.all[i];
            if (s === "" || (z.name + " " + z.city + " " + z.abbr).toLowerCase().indexOf(s) >= 0) out.push(z);
            if (out.length >= 400) break;
        }
        return out;
    }
    cardW: 460
    foot: zoneFoot
    title: qsTr("Time zone")
    subtitle: qsTr("The event's own zone. It is shown on your calendar converted to your local time.")
    function open() {
        zs.q = ""; zs.cur = 0; field.text = "";
        if (zs.all.length === 0) zs.app.job(["tzlist"], function (j) { if (j && j.ok) zs.all = j.zones; });
        zs.shown = true;
        Qt.callLater(function () { field.focusField(); });
    }
    function offLabel(m) { var a = Math.abs(m); return "UTC" + (m < 0 ? "−" : "+") + Math.floor(a / 60) + (a % 60 ? ":" + (a % 60 < 10 ? "0" : "") + (a % 60) : ""); }
    function pick(z) { zs.app.edTz = (z.name === zs.app.zone.name) ? "" : z.name; zs.shown = false; }
    onCancelled: zs.shown = false
    Keys.onEscapePressed: function (ev) { zs.shown = false; ev.accepted = true; }

    SetField {
        id: field
        Layout.fillWidth: true
        placeholder: qsTr("Search a city, region or abbreviation")
        onEdited: function (t) { zs.q = t; zs.cur = 0; list.positionViewAtBeginning(); }
        onAccepted: if (zs.view.length) zs.pick(zs.view[Math.min(zs.cur, zs.view.length - 1)])
        Keys.onPressed: function (ev) {
            if (ev.key === Qt.Key_Down) { zs.cur = Math.min(zs.view.length - 1, zs.cur + 1); list.positionViewAtIndex(zs.cur, ListView.Contain); ev.accepted = true; }
            else if (ev.key === Qt.Key_Up) { zs.cur = Math.max(0, zs.cur - 1); list.positionViewAtIndex(zs.cur, ListView.Contain); ev.accepted = true; }
        }
    }
    ListView {
        id: list
        Layout.fillWidth: true
        Layout.preferredHeight: 300
        clip: true
        model: zs.view
        boundsBehavior: Flickable.StopAtBounds
        delegate: RoseFace {
            plain: true; asRow: true; on: row.index === zs.cur; pressed: rfTap1.pressed; hot: rh.hovered
            id: row
            required property var modelData
            required property int index
            width: list.width
            height: 34
            radius: Theme.r1
            color: row.index === zs.cur ? Theme.soften(Theme.swaAccFill, 0.20) : (rh.hovered ? Theme.soften(Theme.swaWashInk, Theme.aFaint) : "transparent")
            Row {
                anchors.verticalCenter: parent.verticalCenter
                x: Theme.s4
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    width: 190; elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: row.modelData.city
                    color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                }
                Text {
                    renderType: Theme.textCrisp
                    width: 80; elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: row.modelData.region
                    color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: row.modelData.abbr + "  " + zs.offLabel(row.modelData.offset)
                    color: Theme.swaTextSoft; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            HoverHandler { id: rh; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: rfTap1; onTapped: zs.pick(row.modelData) }
        }
        ScrollRail { flick: list }
    }
    RowLayout {
        id: zoneFoot
        Layout.fillWidth: true
        spacing: Theme.s4
        SetButton { text: qsTr("Use local time"); ghost: true; onClicked: { zs.app.edTz = ""; zs.shown = false; } }
        Item { Layout.fillWidth: true }
        SetButton { text: qsTr("Close"); ghost: true; onClicked: zs.shown = false }
    }
}
