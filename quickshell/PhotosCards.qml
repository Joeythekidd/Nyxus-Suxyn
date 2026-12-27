pragma ComponentBehavior: Bound
import QtQuick

// Card grids of the Photos library: ALBUMS (a mosaic of the latest four, the name, how many, the dates,
// and a "New album" card first; pictures dropped on an album go into it), FOLDERS (the same mosaic, the
// folder's name), PEOPLE (a round face from the phone's own face data, the name, how many). Click opens,
// right-click has the menu.
//
// T-0218, on the black glass: covers stand bare, like every picture; a card that has none (the new one, the smart ones, an
// empty album) stands in the Board's line on the covers' own curve, so the row reads as one row of cards.
Item {
    id: cards

    required property var lib
    property bool answered: true           // the section's list is in: nothing is called empty before it is
    signal picked(var c)
    signal create()
    signal context(var c, real x, real y)
    signal droppedOn(var c, var paths)

    readonly property bool people: cards.lib.section === "people"
    readonly property bool albums: cards.lib.section === "albums"
    readonly property var model: {
        if (cards.people) return cards.lib.people;
        if (cards.albums) return [{ create: true }].concat(cards.lib.albums, cards.smart);
        return cards.lib.folders;
    }
    // smart albums: always current, made from the library itself (never hold pictures of their own)
    readonly property var smart: {
        // when the counts were never read (they only arrive on a good answer),
        // n stays undefined and the tile line says nothing instead of "Empty"
        var c = cards.lib.counts, r = [];
        r.push({ smart: "fav", glyph: "heart", name: qsTr("Favourites"), n: c && c.ok ? (c.fav || 0) : undefined });
        r.push({ smart: "screens", glyph: "screen", name: qsTr("Screenshots"), n: c && c.ok ? (c.screens || 0) : undefined });
        r.push({ smart: "recent", glyph: "history", name: qsTr("Recently Added"), n: c && c.ok ? (c.recent || 0) : undefined });
        r.push({ smart: "videos", glyph: "video", name: qsTr("Videos"), n: c && c.ok ? (c.videos || 0) : undefined });
        return r;
    }
    readonly property int cols: Math.max(2, Math.floor((cards.width + 16) / (cards.people ? 170 : 236)))
    readonly property real cw: Math.floor((cards.width - 16 * (cards.cols - 1)) / cards.cols)       // whole pixels: a frame's line is one of them
    readonly property real ch: cards.people ? cards.cw + 48 : cards.cw + 56
    readonly property var mn: [qsTr("Jan"), qsTr("Feb"), qsTr("Mar"), qsTr("Apr"), qsTr("May"), qsTr("Jun"), qsTr("Jul"), qsTr("Aug"), qsTr("Sep"), qsTr("Oct"), qsTr("Nov"), qsTr("Dec")]
    function span(a, b) {
        if (!a) return "";
        var x = new Date(a * 1000), y = new Date(b * 1000);
        if (x.getFullYear() === y.getFullYear() && x.getMonth() === y.getMonth()) return cards.mn[x.getMonth()] + " " + x.getFullYear();
        return cards.mn[x.getMonth()] + " " + x.getFullYear() + " – " + cards.mn[y.getMonth()] + " " + y.getFullYear();
    }

    // T-0229 r4: the failure the page answers for is the ON-SCREEN section's own.
    readonly property bool secFailed: cards.people ? cards.lib.peopleFailed
                                    : cards.albums ? cards.lib.albumsFailed
                                                   : cards.lib.foldersFailed
    SetFailStrip {
        id: cardsFail
        objectName: "failSurface"   // the overlap test measures this subtree as the failure's own room
        visible: cards.answered && cards.lib.loaded && cards.secFailed && gv.count > 0
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        line: qsTr("These could not be read")
        busy: cards.lib.busy
        onRetry: cards.lib.reload()
    }
    GridView {
        id: gv
        anchors.fill: parent
        anchors.topMargin: cardsFail.visible ? cardsFail.height + Theme.s3 : 0
        anchors.rightMargin: -17           // the last card's own gap, and a pixel for rounding: without it the grid had no room for its last column
        clip: true
        interactive: false
        cellWidth: cards.cw + 16
        cellHeight: cards.ch + 16
        model: cards.model
        boundsBehavior: Flickable.StopAtBounds
        delegate: Item {
            id: cd
            required property var modelData
            required property int index
            width: cards.cw
            height: cards.ch
            readonly property bool isNew: cd.modelData.create === true
            readonly property bool isSmart: !!cd.modelData.smart
            readonly property var ths: cd.modelData.th || []
            readonly property var pths: cd.modelData.paths || []
            readonly property bool hot: hov.hovered || drop.containsDrag
            // ── the card under the hand and under the keys (T-0109) ──
            // A card is a real button: Tab reaches it, the arrows walk the grid, Space / Enter does what a click does and
            // Menu opens its menu. It lights for the pointer, a drag held over it and the keyboard alike, gives a little
            // under the press, and the view follows the keyboard so the ring is never off screen.
            readonly property bool lit: cd.hot || cd.activeFocus
            readonly property bool framed: Theme.mxBleed && !cards.people && cd.pths.length === 0
            readonly property real artInset: cards.people ? Theme.s4 : 0
            readonly property real artRadius: cards.people ? (art.width - 2 * cd.artInset) / 2 : Theme.r3
            function act() { if (cd.isNew) cards.create(); else cards.picked(cd.modelData); }
            function stepTo(to) {
                if (to < 0 || to >= gv.count) return false;
                gv.positionViewAtIndex(to, GridView.Contain);
                gv.forceLayout();
                var it = gv.itemAtIndex(to);
                if (it) it.forceActiveFocus();
                return !!it;
            }
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: cd.isNew ? qsTr("New album") : String(cd.modelData.name || "")
            Accessible.focusable: true
            Accessible.onPressAction: cd.act()
            onActiveFocusChanged: if (cd.activeFocus) gv.positionViewAtIndex(cd.index, GridView.Contain)
            Keys.onPressed: function (ev) {
                var perRow = Math.max(1, Math.floor(gv.width / gv.cellWidth));
                if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { cd.act(); ev.accepted = true; }
                else if (ev.key === Qt.Key_Right) ev.accepted = cd.stepTo(cd.index + 1);
                else if (ev.key === Qt.Key_Left) ev.accepted = cd.stepTo(cd.index - 1);
                else if (ev.key === Qt.Key_Down) ev.accepted = cd.stepTo(cd.index + perRow);
                else if (ev.key === Qt.Key_Up) ev.accepted = cd.stepTo(cd.index - perRow);
                else if (ev.key === Qt.Key_Menu && !cd.isNew) { var p = cd.mapToItem(null, cd.width / 2, art.height / 2); cards.context(cd.modelData, p.x, p.y); ev.accepted = true; }
            }
            scale: cdTap.pressed ? 0.985 : 1
            Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }
            function thumbAt(k) {
                var p = cd.pths[k] || "";
                return (p && cards.lib.thumbs[p]) || cd.ths[k] || "";
            }
            Component.onCompleted: { for (var k = 0; k < cd.pths.length; k++) if (!cd.thumbAt(k).length) cards.lib.need(cd.pths[k]); }

            // ── the picture(s) ──
            Item {
                id: art
                width: parent.width
                height: cards.people ? parent.width : parent.width
                // people: the face, round
                PhotosTile {
                    visible: cards.people
                    anchors.fill: parent
                    anchors.margins: Theme.s4
                    src: cd.modelData.avatar || ""
                    radius: width / 2
                    showMarks: false
                    hovered: cd.hot
                }
                Text {
                    visible: cards.people && !(cd.modelData.avatar || "").length
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: String(cd.modelData.name || "?").split(" ").map(function (w) { return w.charAt(0); }).join("").substring(0, 2).toUpperCase()
                    color: Theme.swaTextSoft
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tJumbo
                    font.weight: Font.DemiBold
                    renderType: Theme.textCrisp
                }
                // albums / folders: one big + a column of three, or a single picture
                PhotosTile {
                    visible: !cards.people && !cd.isNew && !cd.isSmart
                    x: 0; y: 0
                    width: cd.pths.length > 1 ? Math.round(parent.width * 0.66) - 2 : parent.width
                    height: parent.height
                    src: cd.thumbAt(0)
                    radius: Theme.r3
                    showMarks: false
                    hovered: cd.hot
                }
                Column {
                    visible: !cards.people && !cd.isNew && !cd.isSmart && cd.pths.length > 1
                    x: Math.round(parent.width * 0.66) + 2
                    width: parent.width - x
                    spacing: 4
                    Repeater {
                        model: 3
                        delegate: PhotosTile {
                            required property int index
                            width: art.width - Math.round(art.width * 0.66) - 2
                            height: (art.height - 8) / 3
                            src: cd.thumbAt(index + 1)
                            radius: Theme.r2
                            showMarks: false
                            visible: index + 1 < cd.pths.length
                        }
                    }
                }
                Loader {
                    active: cd.framed; visible: active
                    anchors.fill: parent
                    sourceComponent: BoardFrame { radius: Theme.r3; lit: cd.lit }
                }
                // the "New album" card
                RoseFace { bare: Theme.mxBleed; SwaPlate { visible: !cd.framed }
                    roseRadius: Theme.rPlate; hot: cd.hot && !cd.framed
                    visible: cd.isNew
                    anchors.fill: parent
                    radius: Theme.r3
                    color: Theme.soften(Theme.swaAccFill, cd.hot ? 0.12 : 0.05)
                    border.width: 1
                    border.color: Theme.soften(Theme.swaAccFill, cd.hot ? 0.8 : 0.4)
                    Column {
                        anchors.centerIn: parent
                        spacing: Theme.s3
                        SetGlyph { plain: Theme.mxBleed; mx: Theme.mx; anchors.horizontalCenter: parent.horizontalCenter; name: "plus"; size: 32; color: Theme.swaAccInk }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: qsTr("New album")
                            color: Theme.swaTextValue
                            font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                            renderType: Theme.textCrisp
                        }
                    }
                }
                // a smart album: a glyph card
                RoseFace { bare: Theme.mxBleed; SwaPlate { visible: !cd.framed }
                    roseRadius: Theme.rPlate; hot: cd.hot && !cd.framed
                    visible: cd.isSmart
                    anchors.fill: parent
                    radius: Theme.r3
                    color: Theme.soften(Theme.swaAccFill, cd.hot ? 0.14 : 0.07)
                    border.width: Theme.hair
                    border.color: Theme.soften(Theme.swaAccFill, cd.hot ? 0.7 : 0.35)
                    SetGlyph { plain: Theme.mxBleed; mx: Theme.mx; anchors.centerIn: parent; name: cd.modelData.glyph || "layers"; size: cd.framed ? 32 : 40; color: Theme.swaAccInk }
                    Text {
                        anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: cd.framed ? Theme.s6 : Theme.s4
                        text: qsTr("Smart album")
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                        renderType: Theme.textCrisp
                    }
                }
                // an empty album
                RoseFace { bare: cd.framed
                    asWell: true; roseRadius: Theme.rPlate
                    visible: !cards.people && !cd.isNew && !cd.isSmart && cd.pths.length === 0
                    anchors.fill: parent
                    radius: Theme.r3
                    color: Theme.soften(Theme.swaWashInk, 0.05)
                    border.width: Theme.hair
                    border.color: Theme.soften(Theme.swaWashInk, 0.08)
                    SetGlyph { plain: Theme.mxBleed; mx: Theme.mx; anchors.centerIn: parent; name: "layers"; size: 32; color: Theme.swaTextLabel }
                }
                SmoothRect {
                    visible: drop.containsDrag
                    anchors.fill: parent
                    radius: Theme.r3
                    color: "transparent"
                    border.width: 2
                    border.color: Theme.mxBleed ? Theme.swaRing(Theme.swaAccInk) : Theme.swaAccInk
                }
                // the luminous frame (T-0109): a ring of the lettering's own light round the card's picture, on the curve
                // the picture already has (round for a face). It comes up and goes out on the Theme's hover time.
                Rectangle {
                    id: cardLight
                    anchors.fill: parent
                    anchors.margins: cd.artInset
                    radius: cd.artRadius; antialiasing: true
                    visible: !cd.framed && !drop.containsDrag && cardLight.opacity > 0.01
                    color: Theme.swaClear
                    border.width: 1
                    border.color: Theme.soften(Theme.swaTextValue, 0.62)
                    opacity: cd.lit ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                }
                // the keyboard's ring sits one ring-gap inside the picture, so its halo lands on the frame's own curve and
                // nothing of it is cut off flat at the grid's edge (one curve per corner)
                FocusRing {
                    anchors.fill: parent
                    anchors.margins: cd.artInset + Theme.focusRingGap
                    active: cd.activeFocus
                    radius: Math.max(0, cd.artRadius - Theme.focusRingGap)
                }
            }
            // the light under the card (T-0109): a line between the picture and its name, velvet plum at the ends, that
            // runs out from the middle when the card lights
            Rectangle {
                id: cardFoot
                visible: !Theme.mxBleed
                anchors.horizontalCenter: parent.horizontalCenter
                y: art.height + 2
                width: Math.round((parent.width - 2 * Theme.s5) * (cd.lit ? 1 : 0.2)); height: 2; radius: 1
                opacity: cd.lit ? 1 : 0
                gradient: Gradient { orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0) }
                    GradientStop { position: 0.25; color: Theme.calTodayPool }
                    GradientStop { position: 0.5; color: Theme.swaTextValue }
                    GradientStop { position: 0.75; color: Theme.calTodayPool }
                    GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0) } }
                Behavior on width { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
            }
            // ── name and count ──
            Column {
                anchors.top: art.bottom
                anchors.topMargin: Theme.s3
                width: parent.width
                spacing: 1
                Text {
                    width: parent.width
                    visible: !cd.isNew
                    horizontalAlignment: cards.people ? Text.AlignHCenter : Text.AlignLeft
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: cd.modelData.name || ""
                    color: Theme.swaTextValue
                    font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                    renderType: Theme.textCrisp
                }
                Text {
                    width: parent.width
                    visible: !cd.isNew
                    horizontalAlignment: cards.people ? Text.AlignHCenter : Text.AlignLeft
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: cards.people ? (cd.modelData.faces === 1 ? qsTr("1 face") : qsTr("%1 faces").arg(cd.modelData.faces || 0))
                          : cd.modelData.n === undefined ? ""
                          : Theme.mxBleed && !cd.modelData.n ? qsTr("Empty")
                                       : (cd.modelData.n === 1 ? qsTr("1 item") : qsTr("%1 items").arg(cd.modelData.n || 0))
                                         + (cd.modelData.from ? "  ·  " + cards.span(cd.modelData.from, cd.modelData.to) : "")
                    color: cd.lit ? Theme.swaTextValue : Theme.swaTextSoft
                    Behavior on color { ColorAnimation { duration: Theme.durHover } }
                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                    renderType: Theme.textCrisp
                }
            }
            HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                id: cdTap
                acceptedButtons: Qt.LeftButton
                onTapped: cd.isNew ? cards.create() : cards.picked(cd.modelData)
            }
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: function (ev) { if (cd.isNew) return; var p = cd.mapToItem(null, ev.position.x, ev.position.y); cards.context(cd.modelData, p.x, p.y); }
            }
            DropArea {
                id: drop
                anchors.fill: parent
                enabled: cards.albums && !cd.isNew && !cd.isSmart
                keys: ["text/uri-list"]
                onDropped: function (d) {
                    var ps = [];
                    for (var i = 0; i < d.urls.length; i++) { var u = String(d.urls[i]); if (u.indexOf("file://") === 0) ps.push(decodeURIComponent(u.substring(7))); }
                    if (ps.length) { cards.droppedOn(cd.modelData, ps); d.accept(Qt.CopyAction); }
                }
            }
        }
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: function (w) {
            var dy = w.pixelDelta.y !== 0 ? -w.pixelDelta.y : -w.angleDelta.y * 0.9;
            gv.contentY = Math.max(0, Math.min(Math.max(0, gv.contentHeight - gv.height), gv.contentY + dy));
        }
    }
    SetEmpty {
        visible: cards.people && cards.answered && cards.lib.loaded && !cards.secFailed && cards.lib.people.length === 0
        anchors.centerIn: parent
        width: Math.min(460, parent.width - 48)
        icon: "user"
        picture: "user"
        title: cards.lib.peopleAvailable ? qsTr("No named people yet") : qsTr("No face data on this computer")
        text: cards.lib.peopleAvailable
              ? qsTr("People appear once faces are named in the phone's Photos app.")
              : qsTr("People come from your phone's own Photos database (Photos.sqlite), read only. Copy it with the rest of your photos and the people you named on the phone appear here.")
    }
    SetEmpty {
        visible: !cards.people && !cards.albums && cards.answered && cards.lib.loaded && !cards.secFailed && cards.lib.folders.length === 0
        anchors.centerIn: parent
        width: Math.min(420, parent.width - 48)
        icon: "folder"
        picture: "folder"
        title: qsTr("No folders yet")
        text: qsTr("Folders of pictures in the library appear here.")
        SetButton { text: qsTr("Import pictures"); primary: true; icon: "dl"; onClicked: cards.lib.pickAndImport() }
    }
    SetEmpty {
        objectName: "failSurface"   // the overlap test measures this subtree as the failure's own room
        visible: cards.answered && cards.lib.loaded && cards.secFailed && gv.count === 0
        anchors.centerIn: parent
        width: Math.min(420, parent.width - 48)
        icon: "warn"
        picture: "folder"
        title: qsTr("These could not be read")
        text: qsTr("The photo helper stopped with an error; the shell's log has its last words. Your pictures are safe — they just could not be listed.")
        SetButton { text: qsTr("Try again"); primary: true; icon: "redo"; onClicked: cards.lib.reload() }
    }
}
