import QtQuick

// A LIST THAT STAYS WHERE IT IS (T-0246). A list is given new rows by every reading, and a view that gets a new model starts
// at its top: whoever was reading further down was thrown back. This remembers the row at the top edge, by its key, and puts
// it there again. Where the person asks for another view (a filter, an order) the list starts at its top, as it should.
Item {
    id: stay
    required property ListView list
    property var rows: function () { return []; }         // the rows as they are now, each with its key
    property string by: "key"                             // what names a row
    property string shown: ""                             // what the person chose to see: a change of it is no new reading
    property string topKey: ""
    property real topOff: 0
    visible: false
    onShownChanged: { stay.topKey = ""; stay.list.positionViewAtBeginning(); }
    Connections {
        target: stay.list
        function onContentYChanged() {
            var l = stay.list, r = stay.rows();
            if (l.count === 0 || l.count !== r.length)     // between the old rows and the new ones
                return;
            if (l.contentY <= l.originY + 1) {
                stay.topKey = "";
                return;
            }
            var i = l.indexAt(8, l.contentY + 1), it = i >= 0 ? l.itemAtIndex(i) : null;
            if (it && r[i]) {
                stay.topKey = String(r[i][stay.by]);
                stay.topOff = l.contentY - it.y;
            }
        }
        function onModelChanged() {
            var l = stay.list, r = stay.rows(), key = stay.topKey, off = stay.topOff;
            if (!key.length)
                return;
            for (var i = 0; i < r.length; i++)
                if (String(r[i][stay.by]) === key) {
                    l.positionViewAtIndex(i, ListView.Beginning);
                    l.contentY = Math.max(l.originY, Math.min(l.contentY + off, l.originY + l.contentHeight - l.height));
                    return;
                }
        }
    }
}
