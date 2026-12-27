pragma ComponentBehavior: Bound
import ".."
import QtQuick

// FiHere (T-0218): what stands out in this folder, under a short list and only in the room it leaves (FiPane asks). A folder
// of a handful of things left half the window empty; the list above answers in ONE order, these answer in the others:
//   Newest    the last things that changed, the latest first
//   Largest   the files that take the most room, each with its share of all that is here; where there are only folders, the
//             folders that hold the most
//   by age    how many things are from today, the last 7 and 30 days, the last year, and before (the search's own times)
// All of it is counted from the rows the pane already holds, once when they change: nothing is read, nothing runs, nothing
// moves. A thing with no date or no size is left out, never guessed; a card with fewer than two things to tell is not there.
// A press chooses the thing in the list above and brings it into view, a second opens it, the right button has its menu;
// an age chooses everything of that age. The empty glass between them is the folder's own, as under the list: a click lets
// go of what is chosen, the right button is the folder's menu, and files dropped here go into the folder.
Item {
    id: hr
    required property var files             // the Files window
    required property var pane
    property int rows: 3                    // how many rows there is room for
    property int rowH: 28
    readonly property bool hot: drop.containsDrag && !drop.home       // files held over it: letting go puts them in the folder shown
    implicitHeight: Theme.lhLabel + Theme.s3 + hr.rows * hr.rowH + Theme.s5

    // ── what stands out ──
    readonly property var newest: {
        if (hr.pane.inRecent) return [];                 // that list is in this very order
        var out = hr.pane.shown.filter(function (e) { return !!e.mtimeText; });
        out.sort(function (a, b) { return a.mtimeText > b.mtimeText ? -1 : a.mtimeText < b.mtimeText ? 1 : a.nk < b.nk ? -1 : 1; });
        return out.slice(0, hr.rows);
    }
    // files by their size, else folders by what they hold; `whole` is all of it together, so a bar is a share of what is here
    readonly property var largest: {
        var L = hr.pane.shown, of = function (dir) { return L.filter(function (e) { return e.dir === dir && hr.weight(e) > 0; }); };
        var out = of(false), whole = 0;
        if (out.length < 2) out = of(true);
        for (let i = 0; i < out.length; i++) whole += hr.weight(out[i]);
        out.sort(function (a, b) { return hr.weight(b) - hr.weight(a) || (a.nk < b.nk ? -1 : 1); });
        return { "whole": whole, "rows": out.slice(0, hr.rows) };
    }
    function weight(e: var): real { return Number(e.dir ? e.items : e.size) || 0; }
    readonly property var ages: {
        if (!hr.files.visible) return [];                // counted again when the window comes back: "Today" is today
        var now = new Date(), today = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime(), L = hr.pane.shown;
        var out = [qsTr("Today"), qsTr("7 days"), qsTr("30 days"), qsTr("Year"), qsTr("Older")].map(function (w) { return { "word": w, "paths": [] }; });
        for (let i = 0; i < L.length; i++) {
            const m = /^(\d{4})-(\d\d)-(\d\d)/.exec(String(L[i].mtimeText || ""));
            if (!m) continue;
            const days = Math.round((today - new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3])).getTime()) / 86400000);
            out[days <= 0 ? 0 : days <= 7 ? 1 : days <= 31 ? 2 : days <= 366 ? 3 : 4].paths.push(L[i].path);
        }
        return out;
    }
    readonly property int dated: hr.ages.reduce(function (n, a) { return n + a.paths.length; }, 0)

    // ── the row of cards, on the stage's columns ──
    readonly property int cols: hr.width >= 720 ? 3 : 2
    readonly property bool showNew: hr.newest.length >= 2
    readonly property bool showBig: hr.largest.rows.length >= 2
    readonly property bool showAge: hr.dated >= 2 && (hr.cols === 3 || !(hr.showNew && hr.showBig))
    readonly property int first: hr.cols - (hr.showNew && hr.showBig ? 1 : 0) - (hr.showAge ? 1 : 0)       // the first card has what no other takes

    // ── what a press does ──
    function indexOf(path: string): int {
        for (let i = 0; i < hr.pane.shown.length; i++) if (hr.pane.shown[i].path === path) return i;
        return -1;
    }
    function choose(e: var, mods: int): void {
        var i = hr.indexOf(e.path);
        if (i < 0) return;
        hr.pane.clickRow(i, e, mods);
        hr.pane.reveal(i);
    }
    function menuOf(it: Item, e: var, x: real, y: real): void {
        if (!hr.pane.isSel(e.path)) hr.pane.selectOnly(e.path, hr.indexOf(e.path));
        var n = hr.pane.selPaths.length;
        hr.files.openFileContext(hr.pane, it, e.path, e.dir, Qt.point(x, y), n > 1 ? qsTr("%1 items").arg(n) : e.name);
    }

    MouseArea {                                          // the glass between the cards' rows
        id: ground
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: function (mouse) {
            hr.pane.endEdit();
            hr.files.focusPane(hr.pane);
            hr.pane.desk.forceActiveFocus();
            if (!(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) hr.pane.sel = ({});
            if (mouse.button === Qt.RightButton) hr.files.openViewMenu(hr.pane, ground, Qt.point(mouse.x, mouse.y));
        }
    }
    DropArea {
        id: drop
        readonly property bool home: hr.files.ownDrag && hr.files.dragPane === hr.pane && hr.files.dragFrom === hr.pane.currentPath      // back where it came from
        anchors.fill: parent
        enabled: !hr.pane.virtualView && !hr.pane.loadError.length
        onEntered: function (drag) { if (!drag.hasUrls) drag.accepted = false; }
        onDropped: function (ev) { if (!drop.home) hr.files.dropUrls(ev, hr.pane.currentPath); }
    }

    // (`height` is asked with every measure: it tells when the text size changed, which the measure alone does not)
    FontMetrics { id: valueM; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption }
    function widest(words: var): int {
        var w = 0;
        for (let i = 0; valueM.height > 0 && i < words.length; i++) w = Math.max(w, Math.ceil(valueM.advanceWidth(String(words[i]))));
        return w;
    }

    // one thing: its picture, its name, and what the card tells of it
    component Entry: Item {
        id: en
        required property var modelData
        property string value: ""
        property int valueW: 0
        property real share: -1                          // of all that is here, as a meter; -1: this card has none
        readonly property var e: en.modelData
        readonly property bool chosen: hr.pane.sel[en.e.path] === true
        readonly property bool lit: enHov.hovered || en.chosen || en.activeFocus
        readonly property string thumb: hr.files.thumbFor(en.e)
        x: -Theme.s3
        width: parent ? parent.width + 2 * Theme.s3 : 0
        height: hr.rowH
        // the keyboard: a stop of these cards (FiBody walks them)
        readonly property string tabPart: "here"
        readonly property bool tabHome: false
        activeFocusOnTab: en.activeFocus || (!hr.files.sheet.length && !hr.files.previewPath.length)
        Keys.forwardTo: [hr.pane.desk]
        function press() { hr.choose(en.e, Qt.NoModifier); }
        function menu(x, y) { hr.menuOf(en, en.e, x, y); }
        Accessible.role: Accessible.Button
        Accessible.name: en.e.name + ", " + en.value
        Accessible.focusable: true
        Accessible.onPressAction: en.press()

        RoseFace { asRow: true; on: en.chosen; rowLit: 0.5; anchors.fill: parent; anchors.topMargin: 1; anchors.bottomMargin: 1; radius: Theme.r1; color: "transparent" }
        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: enHov.hovered && !en.chosen }
        FiLight { anchors.fill: parent; inset: Theme.r1; on: enHov.hovered; at: enHov.point.position.x }
        FocusRing { anchors.fill: parent; radius: Theme.r1; active: en.activeFocus }
        Item {
            id: enPic
            x: Theme.s3
            anchors.verticalCenter: parent.verticalCenter
            width: 20; height: 20
            LookIcons.Art { id: enArt; visible: !enThumb.visible && enArt.drawn; anchors.centerIn: parent; size: 18; source: LookIcons.entryArt(en.e) }
            SetGlyph { mx: Theme.mx; visible: !enThumb.visible && !enArt.drawn; anchors.centerIn: parent; name: hr.files.glyphName(en.e); size: 16; color: Theme.swaTextSoft }
            Image {
                id: enThumb
                anchors.fill: parent
                visible: en.thumb.length > 0 && enThumb.status === Image.Ready
                source: en.thumb.length ? "file://" + en.thumb : ""
                sourceSize.width: 64                     // as the list's own rows ask for it: the picture is loaded once
                sourceSize.height: 64
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
            }
        }
        Text {
            anchors.left: enPic.right; anchors.leftMargin: Theme.s4
            anchors.right: enBar.visible ? enBar.left : enValue.left; anchors.rightMargin: Theme.s4
            anchors.verticalCenter: parent.verticalCenter
            text: en.e.name; textFormat: Text.PlainText; renderType: Theme.textCrisp; elide: Text.ElideMiddle; maximumLineCount: 1
            color: en.lit ? Theme.swaTextValue : Theme.swaTextSoft
            font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: en.chosen ? Font.Medium : Font.Normal
        }
        MbBar {
            id: enBar
            visible: en.share >= 0 && en.width >= 280
            anchors.right: enValue.left; anchors.rightMargin: Theme.s4
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(en.width * 0.24); height: 4; trackH: 4
            value: Math.max(0, en.share); meter: true
        }
        Text {
            id: enValue
            anchors.right: parent.right; anchors.rightMargin: Theme.s3
            anchors.verticalCenter: parent.verticalCenter
            width: en.valueW
            horizontalAlignment: Text.AlignRight
            text: en.value; textFormat: Text.PlainText; renderType: Theme.textCrisp
            color: FaceKit.instMuted
            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
        }
        HoverHandler { id: enHov; cursorShape: Qt.PointingHandCursor }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: function (mouse) {
                if (mouse.button === Qt.RightButton) { hr.files.focusPane(hr.pane); hr.pane.desk.forceActiveFocus(); hr.menuOf(en, en.e, mouse.x, mouse.y); }
                else if (mouse.button === Qt.LeftButton) hr.choose(en.e, mouse.modifiers);
                else if (en.e.dir && !hr.pane.inTrash) hr.files.newTab(en.e.path, false);
            }
            onDoubleClicked: function (mouse) { if (mouse.button === Qt.LeftButton) hr.files.openEntry(hr.pane, en.e); }
        }
    }

    // ── the last things that changed ──
    FiCard {
        id: newCard
        visible: hr.showNew
        cols: hr.cols
        span: hr.first
        title: qsTr("Newest")
        note: hr.pane.dateWord
        Accessible.role: Accessible.List
        Accessible.name: qsTr("Newest")
        // the day and the hour, as the list's column has them; the day alone where the card is narrow
        readonly property int said: newCard.width >= 300 ? 16 : 10
        readonly property int saidW: hr.widest(hr.newest.map(function (e) { return e.mtimeText.slice(0, newCard.said); }))
        Column {
            anchors.left: parent.left; anchors.right: parent.right
            Repeater {
                model: hr.showNew ? hr.newest : []
                Entry { value: modelData.mtimeText.slice(0, newCard.said); valueW: newCard.saidW }
            }
        }
    }

    // ── what takes the most room ──
    FiCard {
        id: bigCard
        visible: hr.showBig
        cols: hr.cols
        col: hr.showNew ? hr.first : 0
        span: hr.showNew ? 1 : hr.first
        title: qsTr("Largest")
        note: hr.showBig && hr.largest.rows[0].dir ? qsTr("Items") : qsTr("Size")
        Accessible.role: Accessible.List
        Accessible.name: qsTr("Largest")
        readonly property int saidW: hr.widest(hr.largest.rows.map(function (e) { return e.sizeText; }))
        Column {
            anchors.left: parent.left; anchors.right: parent.right
            Repeater {
                model: hr.showBig ? hr.largest.rows : []
                Entry { value: String(modelData.sizeText || ""); valueW: bigCard.saidW; share: hr.weight(modelData) / Math.max(1, hr.largest.whole) }
            }
        }
    }

    // ── how old things are ──
    FiCard {
        id: ageCard
        visible: hr.showAge
        cols: hr.cols
        col: hr.cols - 1
        title: hr.pane.dateWord
        note: qsTr("%1 items").arg(hr.dated)
        Accessible.role: Accessible.List
        Accessible.name: hr.pane.dateWord
        // five rows in the height the neighbours' rows take. The words stand in one column as wide as the longest of them in the
        // language on screen, so none is cut, and the bars start on one line; a bar is that age's share of all that has a date
        Column {
            id: ageCol
            readonly property int each: Math.floor(ageCard.bodyH / 5)
            readonly property int numW: hr.widest([hr.dated])
            readonly property int wordW: {
                let w = 0;
                for (let i = 0; ageM.height > 0 && i < hr.ages.length; i++) w = Math.max(w, Math.ceil(ageM.advanceWidth(hr.ages[i].word)) + 1);
                return w;
            }
            FontMetrics { id: ageM; font.family: Theme.fUi; font.pixelSize: Theme.tLabel }
            y: Math.floor((ageCard.bodyH - 5 * ageCol.each) / 2)
            width: parent.width
            Repeater {
                model: hr.showAge ? hr.ages : []
                Item {
                    id: ag
                    required property var modelData
                    readonly property int n: ag.modelData.paths.length
                    readonly property bool lit: ag.n > 0 && (agHov.hovered || ag.activeFocus)
                    x: -Theme.s3
                    width: ageCol.width + 2 * Theme.s3
                    height: ageCol.each
                    readonly property string tabPart: "here"
                    readonly property bool tabHome: false
                    activeFocusOnTab: ag.activeFocus || (ag.n > 0 && !hr.files.sheet.length && !hr.files.previewPath.length)
                    Keys.forwardTo: [hr.pane.desk]
                    function press() { hr.pane.chooseAll(ag.modelData.paths); }
                    Accessible.role: Accessible.Button
                    Accessible.name: ag.modelData.word + ": " + ag.n
                    Accessible.focusable: ag.n > 0
                    Accessible.onPressAction: ag.press()
                    HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: agHov.hovered }
                    FocusRing { anchors.fill: parent; radius: Theme.r1; active: ag.activeFocus }
                    Text {
                        id: agWord
                        x: Theme.s3
                        anchors.verticalCenter: parent.verticalCenter
                        width: ageCol.wordW
                        text: ag.modelData.word; textFormat: Text.PlainText; renderType: Theme.textCrisp
                        color: ag.lit ? Theme.swaText : ag.n > 0 ? Theme.swaTextSoft : FaceKit.instMuted
                        font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    }
                    MbBar {
                        anchors.left: agWord.right; anchors.leftMargin: Theme.s4
                        anchors.right: agN.left; anchors.rightMargin: Theme.s4
                        anchors.verticalCenter: parent.verticalCenter
                        height: 4; trackH: 4
                        value: ag.n / Math.max(1, hr.dated); meter: true
                    }
                    Text {
                        id: agN
                        anchors.right: parent.right; anchors.rightMargin: Theme.s3
                        anchors.verticalCenter: parent.verticalCenter
                        width: ageCol.numW
                        horizontalAlignment: Text.AlignRight
                        text: String(ag.n); textFormat: Text.PlainText; renderType: Theme.textCrisp
                        color: ag.n > 0 ? Theme.swaText : FaceKit.instMuted
                        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                    }
                    HoverHandler { id: agHov; enabled: ag.n > 0; cursorShape: Qt.PointingHandCursor }
                    TapHandler { enabled: ag.n > 0; onTapped: ag.press() }
                }
            }
        }
    }
}
