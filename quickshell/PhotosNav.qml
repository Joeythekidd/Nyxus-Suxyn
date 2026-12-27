import QtQuick
import QtQuick.Layouts

// A Photos rail entry: AppNav (the kit's rail row) that knows which library section it opens, shows the
// count, hides itself when an optional section is empty, takes pictures dropped on it (albums) and has a
// right-click menu.
AppNav {
    id: pn
    required property var lib
    property string sec: "all"
    property string argKey: ""
    property var argVal: null
    property string argName: ""
    property var n: 0                      // -1 = no count shown
    property bool hideEmpty: false
    property bool dropOk: false
    signal droppedPaths(var paths)
    signal context(real x, real y)

    readonly property bool mine: {
        var s = pn.lib.section;
        if (pn.argKey.length) return s === pn.sec && pn.lib.arg[pn.argKey] === pn.argVal;
        if (pn.sec === "people") return s === "people" || s === "person";
        if (pn.sec === "places") return s === "places" || s === "place";
        if (pn.sec === "folders") return s === "folders" || s === "folder";
        if (pn.sec === "albums") return s === "albums";
        return s === pn.sec;
    }
    visible: !pn.hideEmpty || pn.n === -1 || (pn.n || 0) > 0 || pn.mine
    current: pn.mine
    // How many, in the reader's own number format. On the black glass (T-0218) a section with nothing in it shows no number, and a
    // number that would cut its section's name short steps aside: the name first. A screen reader hears it either way.
    readonly property string many: pn.n === -1 || pn.n === undefined || (Theme.mxBleed && !(pn.n > 0)) ? "" : Number(pn.n || 0).toLocaleString(Qt.locale(), "f", 0)
    readonly property real wordRoom: pn.width - 2 * Theme.s5 - (Theme.mxBleed && pn.current ? 12 : 0) - 16 - 2 * Theme.s4     // AppNav's own margins and sign
    TextMetrics { id: nameM; text: pn.label; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.Medium }
    TextMetrics { id: manyM; text: pn.many; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel }
    count: Math.ceil(nameM.advanceWidth) + Math.ceil(manyM.advanceWidth) > pn.wordRoom ? "" : pn.many
    Accessible.name: pn.many.length > 0 ? pn.label + ", " + pn.many : pn.label
    onTapped: {
        var a = ({});
        if (pn.argKey.length) { a[pn.argKey] = pn.argVal; a.name = pn.argName; }
        pn.lib.query = "";
        pn.lib.open(pn.sec, a);
    }
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: function (ev) { var p = pn.mapToItem(null, ev.position.x, ev.position.y); pn.context(p.x, p.y); }
    }
    DropArea {
        id: navDrop
        anchors.fill: parent
        enabled: pn.dropOk
        keys: ["text/uri-list"]
        onDropped: function (drop) {
            var ps = [];
            for (var i = 0; i < drop.urls.length; i++) {
                var u = String(drop.urls[i]);
                if (u.indexOf("file://") === 0) ps.push(decodeURIComponent(u.substring(7)));
            }
            if (ps.length) { pn.droppedPaths(ps); drop.accept(Qt.CopyAction); }
        }
    }
    SmoothRect { property color swaInk: Theme.swaFill(Theme.swaAccFill, 0.16); SwaPool {}
        anchors.fill: parent
        visible: pn.dropOk && navDrop.containsDrag
        radius: Theme.r2
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.16)
        border.width: 1
        border.color: Theme.mxBleed ? "transparent" : Theme.swaAccInk
    }
}
