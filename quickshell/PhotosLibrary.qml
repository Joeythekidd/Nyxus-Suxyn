pragma ComponentBehavior: Bound
import Quickshell
import QtQuick
import QtQuick.Layouts

// PHOTOS · the library. A rail of sections on the left (Library, Favourites, Recently Added, Videos,
// Screenshots, Panoramas, Edited · People, Places · Albums · Folders · Duplicates, Hidden, Recently
// Deleted), and on the right the section itself: the timeline grid (Years · Months · Days · All Photos),
// album / folder / people cards, the map, or Recently Deleted. A selection floats a capsule of verbs at
// the foot; every picture has a right-click menu; pictures drag out to other apps and onto albums;
// files dropped on the window are imported.
//
// T-0218, on the black glass: the head is one line, the sidebar's names and the date groups carry the Board's wine rule, the
// filled library opens on one reading (TimeBand: the newest day, and how much there is over time) that scrolls away with the
// pictures, and an empty one on a first view (FirstView: what comes here, and the ways in). The other looks keep the gallery
// stage of T-0109.
Item {
    id: lv

    required property var lib
    required property var win                 // the Photos window (menus are placed against it)
    signal openPaths(var paths, int index)
    signal slideshow(var paths, int index)
    signal comparePair(var paths)
    signal editPath(var paths, int index)

    readonly property var grid: gridLoader.item
    function focusGrid() { if (lv.grid) lv.grid.forceActiveFocus(); else lv.forceActiveFocus(); }
    function say(t) { lv.lib.notice(t); }

    // ══ THE GALLERY STAGE (T-0109): the library's centerpiece ════════════════════════════════════
    // Where the eye goes first: the section's emblem on a pool of velvet plum beside its name, a plum hairline that runs
    // out under the header each time the section changes, and a ribbon of what the collection holds. Every figure is one
    // the library already counted (lib.counts, lib.albums): nothing is measured twice and nothing is made up. A pill
    // whose figure has a section of its own is a real button and opens it; the one that is open stays lit.
    // Light on the one glass, never a second surface: velvet plum (Theme.calTodayPool) that is gone before it meets an
    // edge, and the look's own lettering. Nothing here runs at rest; what moves takes its time from the Theme.
    readonly property var heroGlyphs: ({ all: "img", fav: "heart", recent: "history", videos: "video", screens: "screen", pano: "swipe",
                                         edited: "adjust", people: "user", person: "user", places: "globe", place: "globe", albums: "grid",
                                         album: "layers", folders: "folder", folder: "folder", dupes: "copy", hidden: "eye-off", trash: "trash" })
    readonly property string heroGlyph: (lv.lib.query.length && lv.lib.section === "all") ? "search" : (lv.heroGlyphs[lv.lib.section] || "img")
    // the stage steps aside in a window too short for it: the pictures come first
    readonly property bool heroRoomy: lv.height >= 520
    readonly property var heroStats: {
        var c = lv.lib.counts || ({}), out = [];
        if (!c.ok) return out;
        var p = Number(c.photos || 0), v = Number(c.videos || 0), f = Number(c.fav || 0), a = (lv.lib.albums || []).length, pl = Number(c.placeNames || 0);
        out.push({ sec: "all", glyph: "img", figure: "", label: p === 1 ? qsTr("1 photo") : qsTr("%1 photos").arg(lv.num(p)) });
        if (v > 0) out.push({ sec: "videos", glyph: "video", figure: "", label: v === 1 ? qsTr("1 video") : qsTr("%1 videos").arg(lv.num(v)) });
        if (f > 0) out.push({ sec: "fav", glyph: "heart", figure: lv.num(f), label: qsTr("Favourites") });
        if (a > 0) out.push({ sec: "albums", glyph: "layers", figure: "", label: a === 1 ? qsTr("1 album") : qsTr("%1 albums").arg(lv.num(a)) });
        if (pl > 0) out.push({ sec: "places", glyph: "globe", figure: lv.num(pl), label: qsTr("Places") });
        // what it weighs and the years it spans: readouts, not doors
        var gb = Number(c.size || 0) / 1073741824;
        if (Number(c.size || 0) > 0) out.push({ sec: "", glyph: "", figure: gb >= 1 ? gb.toFixed(1) + " GB" : Math.round(Number(c.size) / 1048576) + " MB", label: "" });
        if (c.first && c.last) {
            var y0 = new Date(c.first * 1000).getFullYear(), y1 = new Date(c.last * 1000).getFullYear();
            out.push({ sec: "", glyph: "history", figure: y0 === y1 ? String(y0) : y0 + " – " + y1, label: "" });
        }
        return out;
    }
    function heroOpen(sec) {
        if (!sec.length) return;
        lv.lib.open(sec);
        lv.focusGrid();
    }

    // A pool of velvet plum, lit from above: the ground the section's emblem stands on.
    component PlumPool: Rectangle {
        id: pp
        property real lift: 0                // 0 at rest .. 1 under the hand
        radius: pp.width / 2; antialiasing: true
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.78 + 0.2 * pp.lift) }
            GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0.16 + 0.14 * pp.lift) } }
    }
    // One figure of the collection. It is handed everything it shows; a pill with a section behind it is a button
    // (pointer, Tab, Space / Enter), wears the focus ring, gives under the press and stays lit while its section is open.
    component StatPill: Item {
        id: sp
        property string glyph: ""
        property string figure: ""           // the count, in the reader's own number format
        property string label: ""
        property bool door: false            // there is a section behind this figure
        property bool current: false         // ... and it is the one open
        signal tapped()
        readonly property bool lit: spHov.hovered || sp.current || sp.activeFocus
        implicitWidth: spRow.implicitWidth + 2 * Theme.s4
        implicitHeight: 28
        activeFocusOnTab: sp.door
        Accessible.role: sp.door ? Accessible.Button : Accessible.StaticText
        Accessible.name: (sp.figure + " " + sp.label).trim()
        Accessible.focusable: sp.door
        Accessible.onPressAction: if (sp.door) sp.tapped()
        Keys.onPressed: function (ev) {
            if (sp.door && (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter)) { sp.tapped(); ev.accepted = true; }
        }
        scale: spTap.pressed ? 0.985 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }
        HoverHandler { id: spHov; enabled: sp.door; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: spTap; enabled: sp.door; onTapped: sp.tapped() }
        // the ground: velvet plum lit from above, deeper under the hand and deepest on the open section
        Rectangle {
            id: spPool
            anchors.fill: parent
            radius: height / 2; antialiasing: true
            opacity: sp.current ? 1 : (spHov.hovered || sp.activeFocus ? 0.78 : 0.4)
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.74) }
                GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0.14) } }
            Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        }
        // the rim: a hairline of the lettering's own light that wakes with the pill
        Rectangle {
            id: spRim
            anchors.fill: parent
            radius: height / 2; antialiasing: true
            color: Theme.swaClear
            border.width: Theme.hair
            border.color: Theme.soften(Theme.swaTextValue, sp.lit ? 0.46 : 0.14)
        }
        Row {
            id: spRow
            anchors.centerIn: parent
            spacing: Theme.s2
            SetGlyph {
                plain: Theme.mxBleed; mx: Theme.mx
                anchors.verticalCenter: parent.verticalCenter
                visible: sp.glyph.length > 0
                name: sp.glyph; size: 13
                color: sp.lit ? Theme.swaTextValue : Theme.swaTextSoft
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: sp.figure.length > 0
                textFormat: Text.PlainText
                text: sp.figure
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                font.weight: Theme.wStrong
                renderType: Theme.textCrisp
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: sp.label.length > 0
                textFormat: Text.PlainText
                text: sp.label
                color: (sp.lit || !sp.figure.length) ? Theme.swaTextValue : Theme.swaTextSoft
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                font.weight: sp.figure.length ? Font.Normal : Theme.wStrong
                renderType: Theme.textCrisp
            }
        }
        FocusRing { anchors.fill: parent; active: sp.activeFocus; radius: sp.height / 2 }
    }

    // ══ THE PARTS OF THE BLACK GLASS (T-0218) ════════════════════════════════════════════════════
    // A section of the sidebar: its name in the place AppNav gives it, with the Board's wine line after it.
    component RailCap: Item {
        id: rc
        property string label: ""
        Layout.fillWidth: true
        implicitHeight: 32
        Accessible.role: Accessible.StaticText
        Accessible.name: rc.label
        AppCap {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.leftMargin: Theme.s5; anchors.bottomMargin: Theme.s2
            label: rc.label
            ruled: true
        }
    }

    // THE LIBRARY OVER TIME, the filled library's one large reading: two frames on one line over the first picture, gone
    // with it when you scroll.
    //   newest day   its number large, its name, what it holds and where
    //   over time    how many pictures each day holds while the library is young, then each month, then each year of a long
    //                one: bars that stand for what the list has, wine into copper. The bar under the pointer or the keys is
    //                named at the end of the line, and pressing it takes you to that time.
    // Nothing is asked for: it reads the list the grid already holds, once each time the list changes.
    component TimeBand: Item {
        id: tb
        required property var grid           // the PhotosGrid it stands in: its pictures, its words for a date, its way to a time
        readonly property bool both: tb.width >= 600           // a narrow window keeps the bars alone

        // The list is in the order of time, newest first, so the pictures of one day, month or year stand together. Where they end is
        // found by a stride that doubles and a search back: 60 000 pictures are told in some hundred looks, not in 60 000.
        function dayAt(list, i) { return tb.grid.dayOf(list[i]); }
        function endOf(list, i, by) {
            const key = Math.floor(tb.dayAt(list, i) / by);
            let has = i, stride = 1;
            while (has + stride < list.length && Math.floor(tb.dayAt(list, has + stride) / by) === key) { has += stride; stride *= 2; }
            let not = Math.min(list.length, has + stride);
            while (not - has > 1) { const mid = (has + not) >> 1; if (Math.floor(tb.dayAt(list, mid) / by) === key) has = mid; else not = mid; }
            return not;
        }
        function dateOf(day) { return new Date(Math.floor(day / 10000), Math.floor(day / 100) % 100 - 1, day % 100); }
        // the step of the bars: a day for a season, a month for as long as a month is wide enough to point at, then a year
        function stepFor(days, months) { return days < 92 ? "day" : months * 6 <= strip.width ? "month" : "year"; }

        // What the list says, all of it from the same list: the newest day (YYYYMMDD), the step, and the bars, oldest first:
        // { y, m, d, n, from, to, f }   m and d are 0 when the step has none; n pictures, from .. to in the list; f of the tallest
        property var told: ({ list: [], hi: 0, days: 0, months: 0, step: "", bars: [] })
        readonly property string step: tb.told.step
        readonly property var bars: tb.told.bars
        function tell() {
            const list = tb.grid.items, out = [], runs = ({});
            if (!list.length) { tb.told = { list: [], hi: 0, days: 0, months: 0, step: "", bars: out }; return; }
            const hi = tb.dayAt(list, 0), lo = tb.dayAt(list, list.length - 1), t = tb.dateOf(lo);
            const days = Math.round((tb.dateOf(hi) - t) / 86400000);
            const months = (Math.floor(hi / 10000) - Math.floor(lo / 10000)) * 12 + Math.floor(hi / 100) % 100 - Math.floor(lo / 100) % 100 + 1;
            const step = tb.stepFor(days, months), by = step === "day" ? 1 : step === "month" ? 100 : 10000, last = Math.floor(hi / by);
            for (let i = 0; i < list.length;) {
                const key = Math.floor(tb.dayAt(list, i) / by), to = tb.endOf(list, i, by);
                if (runs[key] === undefined) runs[key] = { n: to - i, from: i, to: to }; else runs[key].n += to - i;
                i = to;
            }
            if (by > 1) t.setDate(1);
            if (by > 100) t.setMonth(0);
            let most = 1;
            for (let n = 0; n < 4000; n++) {
                const day = t.getFullYear() * 10000 + (t.getMonth() + 1) * 100 + t.getDate(), key = Math.floor(day / by), run = runs[key] || { n: 0, from: 0, to: 0 };
                out.push({ y: t.getFullYear(), m: by > 100 ? 0 : t.getMonth() + 1, d: by > 1 ? 0 : t.getDate(), n: run.n, from: run.from, to: run.to, f: run.n });
                most = Math.max(most, run.n);
                if (key >= last) break;
                if (by === 1) t.setDate(t.getDate() + 1); else if (by === 100) t.setMonth(t.getMonth() + 1); else t.setFullYear(t.getFullYear() + 1);
            }
            for (let i = 0; i < out.length; i++) out[i].f = out[i].n / most;
            tb.told = { list: list, hi: hi, days: days, months: months, step: step, bars: out };
        }
        Component.onCompleted: tb.tell()
        Connections { target: tb.grid; function onItemsChanged() { tb.tell(); } }
        readonly property int busiest: { let at = -1; for (let i = 0; i < tb.bars.length; i++) if (tb.bars[i].f >= 1) at = i; return at; }
        function nameOf(b) { return (b.d ? b.d + " " : "") + (b.m ? tb.grid.monthNames[b.m - 1] + " " : "") + b.y; }
        // the photos and the videos of a bar: told apart when it is named
        function holds(b) {
            let v = 0;
            for (let i = b.from; i < b.to; i++) if (tb.told.list[i][4] === "video") v++;
            return tb.grid.countText(b.n - v, v) || qsTr("%1 photos").arg(0);
        }

        // the bar that is named: the pointer's, else the keys'
        property int key: -1
        readonly property int at: stripMa.containsMouse && stripMa.over >= 0 ? stripMa.over : strip.activeFocus ? tb.key : -1
        readonly property string says: tb.at >= 0 && tb.at < tb.bars.length ? tb.nameOf(tb.bars[tb.at]) + "  ·  " + tb.holds(tb.bars[tb.at]) : ""
        onBarsChanged: if (tb.key >= tb.bars.length) tb.key = -1
        // to the next bar that holds something, from bar i on
        function next(i, by) { while (i >= 0 && i < tb.bars.length) { if (tb.bars[i].f > 0) return i; i += by; } return -1; }
        function go(i) { const b = tb.bars[i]; if (b && b.f > 0) tb.grid.goTo(b.y, b.m, b.d); }

        // ── the newest day ──
        Item {
            id: newest
            visible: tb.both
            width: 272; height: tb.height
            readonly property var day: tb.dateOf(tb.told.hi)
            // what that day holds: photos, videos, and the first three towns of it
            readonly property var has: {
                const list = tb.told.list, out = { p: 0, v: 0, towns: [] };
                for (let i = 0; i < list.length && tb.dayAt(list, i) === tb.told.hi; i++) {
                    if (list[i][4] === "video") out.v++; else out.p++;
                    if (list[i][8] && out.towns.length < 3 && out.towns.indexOf(list[i][8]) < 0) out.towns.push(list[i][8]);
                }
                return out;
            }
            readonly property string when: {
                const now = new Date(), ago = Math.round((new Date(now.getFullYear(), now.getMonth(), now.getDate()) - newest.day) / 86400000);
                return ago === 0 ? qsTr("Today") : ago === 1 ? qsTr("Yesterday") : tb.grid.dayNames[newest.day.getDay()] || "";
            }
            readonly property string towns: newest.has.towns.join(" · ")
            Accessible.role: Accessible.StaticText
            Accessible.name: [qsTr("Newest day"), newest.when, newest.day.getDate() + " " + newMonth.text, newHas.text, newest.towns].filter(function (x) { return x.length; }).join(", ")
            HoverHandler { id: newHov }
            BoardFrame { id: newFrame; anchors.fill: parent; title: qsTr("Newest day"); note: newest.towns; lit: newHov.hovered }
            // the number is placed by its ink: its left edge under the name, its middle in the middle of the card
            TextMetrics { id: newInk; font: newNum.font; text: newNum.text }
            Text {
                id: newNum
                x: Math.round(newFrame.lead - newInk.tightBoundingRect.x)
                y: Math.round(newFrame.inset + (newest.height - newFrame.inset - newInk.tightBoundingRect.height) / 2 - newNum.baselineOffset - newInk.tightBoundingRect.y) - Theme.s1
                renderType: Theme.textCrisp; textFormat: Text.PlainText
                text: String(newest.day.getDate())
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.typePx(52)
                font.weight: Theme.swaHeroW(Font.DemiBold)
            }
            Column {
                x: Math.round(newNum.x + newInk.tightBoundingRect.x + newInk.tightBoundingRect.width + Theme.s6)
                y: Math.round(newFrame.inset + (newest.height - newFrame.inset - height) / 2) - Theme.s1
                width: Math.max(0, newest.width - x - newFrame.lead)
                spacing: 1
                Text {
                    width: parent.width; elide: Text.ElideRight
                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                    text: newest.when
                    color: Theme.swaTextValue
                    font.family: Theme.fUiTitle; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold
                }
                Text {
                    id: newMonth
                    width: parent.width; elide: Text.ElideRight
                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                    text: tb.grid.monthNames[newest.day.getMonth()] + " " + newest.day.getFullYear()
                    color: Theme.swaTextSoft
                    font.family: Theme.fUi; font.pixelSize: Theme.tBody
                }
                Text {
                    id: newHas
                    width: parent.width; elide: Text.ElideRight
                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                    text: tb.grid.countText(newest.has.p, newest.has.v)
                    color: Theme.swaTextSoft
                    font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel
                }
            }
        }

        // ── over time ──
        Item {
            id: overTime
            x: tb.both ? newest.width + Theme.s6 : 0
            width: tb.width - x; height: tb.height
            HoverHandler { id: overHov }
            BoardFrame {
                id: overFrame
                anchors.fill: parent
                title: qsTr("Over time")
                note: tb.says.length ? tb.says : tb.busiest >= 0 ? qsTr("busiest %1").arg(tb.nameOf(tb.bars[tb.busiest])) + "  ·  " + tb.holds(tb.bars[tb.busiest]) : ""
                noteColor: tb.says.length ? Theme.swaTextValue : Theme.swaTextLabel
                lit: overHov.hovered || strip.activeFocus
            }
            Item {
                id: strip
                x: overFrame.lead
                y: overFrame.inset + Theme.s4
                width: Math.max(1, overTime.width - 2 * overFrame.lead)          // the bars start under the name
                height: overTime.height - y - Theme.s3
                readonly property int foot: strip.height - Theme.lhLabel       // where the bars stand
                function slotX(i) { return Math.round(i * strip.width / Math.max(1, tb.bars.length)); }
                readonly property real pitch: strip.width / Math.max(1, tb.bars.length)
                readonly property int barW: Math.max(2, Math.min(18, Math.floor(strip.pitch) - (strip.pitch >= 10 ? 4 : strip.pitch >= 6 ? 2 : 1)))

                onWidthChanged: if (tb.step.length && tb.stepFor(tb.told.days, tb.told.months) !== tb.step) tb.tell()
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Over time") + (tb.says.length ? ", " + tb.says : "")
                Accessible.focusable: true
                Accessible.onPressAction: tb.go(tb.key)
                onActiveFocusChanged: if (strip.activeFocus) {
                    if (tb.key < 0) tb.key = tb.next(tb.bars.length - 1, -1);
                    tb.grid.toTop();
                }
                Keys.onPressed: function (ev) {
                    let to = -1;
                    if (ev.key === Qt.Key_Left) to = tb.next(tb.key - 1, -1);
                    else if (ev.key === Qt.Key_Right) to = tb.next(tb.key + 1, 1);
                    else if (ev.key === Qt.Key_Home) to = tb.next(0, 1);
                    else if (ev.key === Qt.Key_End) to = tb.next(tb.bars.length - 1, -1);
                    else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) { tb.go(tb.key); ev.accepted = true; return; }
                    else { tb.grid.keyAside(ev); return; }
                    if (to >= 0) tb.key = to;
                    ev.accepted = true;
                }

                Repeater {
                    model: tb.bars
                    delegate: Rectangle {
                        id: bar
                        required property var modelData
                        required property int index
                        readonly property bool on: tb.at === bar.index
                        visible: bar.modelData.f > 0
                        x: strip.slotX(bar.index) + Math.floor((strip.slotX(bar.index + 1) - strip.slotX(bar.index) - width) / 2)
                        width: strip.barW
                        height: Math.max(3, Math.round(strip.foot * bar.modelData.f))
                        y: strip.foot - height
                        radius: Math.min(2, width / 2)
                        // wine where it stands, copper as it fills; the one that is named is the lettering's white
                        gradient: Gradient {
                            GradientStop { position: 0; color: bar.on ? Theme.swaTextValue : Theme.mix(Theme.meterWine, Theme.meterCopper, bar.modelData.f) }
                            GradientStop { position: 1; color: bar.on ? Theme.swaTextValue : Theme.meterWine }
                        }
                    }
                }
                // the line they stand on, and the years (or the months of a young library) under it
                Rectangle { y: strip.foot; width: parent.width; height: Theme.hair; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
                Rectangle {
                    visible: tb.at >= 0
                    x: strip.slotX(tb.at); y: strip.foot
                    width: strip.slotX(tb.at + 1) - strip.slotX(tb.at); height: 2
                    color: Theme.swaTextValue
                }
                Repeater {
                    model: {
                        const out = [], bars = tb.told.bars, step = tb.told.step;
                        for (let i = 0; i < bars.length; i++) {
                            const b = bars[i];
                            if (i > 0 && (step === "day" ? b.d !== 1 : step === "month" && b.m !== 1)) continue;
                            out.push({ x: Math.round(i * strip.width / bars.length), text: step === "day" ? tb.grid.monthNames[b.m - 1] : String(b.y) });
                        }
                        // the first stands for a part of its time: it steps aside for the next; any other gives way to the one before it
                        const wide = function (t) { return t.length * Theme.tCaption * 0.62 + Theme.s4; };
                        if (out.length > 1 && out[1].x - out[0].x < wide(out[0].text)) out.shift();
                        let edge = -1;
                        return out.filter(function (l) { if (l.x < edge || l.x + wide(l.text) - Theme.s4 > strip.width) return false; edge = l.x + wide(l.text); return true; });
                    }
                    delegate: Text {
                        required property var modelData
                        x: modelData.x
                        y: strip.foot + Theme.s1
                        height: Theme.lhLabel
                        verticalAlignment: Text.AlignVCenter
                        renderType: Theme.textCrisp; textFormat: Text.PlainText
                        text: modelData.text
                        color: Theme.swaTextLabel
                        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                        Accessible.ignored: true
                    }
                }
                MouseArea {
                    id: stripMa
                    // the whole height of the card answers: a day with one picture is three pixels tall
                    anchors.fill: parent
                    anchors.topMargin: -Theme.s4; anchors.bottomMargin: -Theme.s3
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    property int over: -1
                    readonly property bool door: over >= 0 && over < tb.bars.length && tb.bars[over].f > 0
                    cursorShape: door ? Qt.PointingHandCursor : Qt.ArrowCursor
                    function find(x) { stripMa.over = Math.max(0, Math.min(tb.bars.length - 1, Math.floor(x / strip.pitch))); }
                    onPositionChanged: function (m) { find(m.x); }
                    onEntered: find(mouseX)
                    onExited: stripMa.over = -1
                    onClicked: function (m) { find(m.x); tb.go(stripMa.over); }
                    onWheel: function (w) { tb.grid.scrollBy(w.pixelDelta.y !== 0 ? -w.pixelDelta.y : -w.angleDelta.y * 0.9); }
                }
            }
            // round the whole card, the name's band with it (as System Monitor's cards do): never along the line, which carries words
            FocusRing { anchors.fill: parent; active: strip.activeFocus; radius: Theme.rPlate }
        }
    }

    // One way in, on the first view: a frame with its name set into the line, a sign, what it does, what is known of it, and
    // its keys at the foot (they stand on one line across the cards).
    component WayIn: Item {
        id: wi
        property string title: ""
        property string glyph: ""
        property string text: ""
        property alias facts: wiFacts.data
        property alias verbs: wiVerbs.data
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: 1
        implicitHeight: wiCol.implicitHeight + wiFrame.inset + Theme.s5 + Theme.s6
        HoverHandler { id: wiHov }
        BoardFrame { id: wiFrame; anchors.fill: parent; title: wi.title; lit: wiHov.hovered }
        ColumnLayout {
            id: wiCol
            anchors.fill: parent
            anchors.leftMargin: wiFrame.lead; anchors.rightMargin: wiFrame.lead
            anchors.topMargin: wiFrame.inset + Theme.s5; anchors.bottomMargin: Theme.s6
            spacing: Theme.s5
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5
                SetGlyph { plain: Theme.mxBleed; mx: Theme.mx; Layout.alignment: Qt.AlignTop; name: wi.glyph; size: 24; color: Theme.swaTextValue }
                Text {
                    Layout.fillWidth: true
                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                    text: wi.text
                    wrapMode: Text.WordWrap
                    color: Theme.swaTextSoft
                    font.family: Theme.fUi; font.pixelSize: Theme.tBody
                }
            }
            ColumnLayout { id: wiFacts; Layout.fillWidth: true; spacing: Theme.s3; visible: children.length > 0 }
            Item { Layout.fillHeight: true }
            Flow { id: wiVerbs; Layout.fillWidth: true; spacing: Theme.s4 }
        }
    }

    // THE FIRST VIEW: a library with nothing in it yet. What comes here, the ways in that work today, with what the app knows
    // of each (the folders it watches and what the look through them found), and what it does with the pictures it gets.
    // It reads nothing by itself: a camera or a phone is looked for when its key is pressed, as the Import menu does.
    component FirstView: Flickable {
        id: fv
        required property var lib
        property string text: ""
        readonly property var conf: (fv.lib.config && fv.lib.config.config) || ({})
        readonly property var roots: fv.lib.watchRoots.length ? fv.lib.watchRoots : (fv.lib.counts.roots || [])
        readonly property string into: fv.conf.import_dir ? fv.short(fv.conf.import_dir) : "~/Pictures/Imported"
        readonly property bool wide: fv.width >= 780
        function short(p) { return fv.lib.home.length ? String(p).replace(fv.lib.home, "~") : String(p); }
        // the look for a camera: not asked for yet, under way, answered
        property bool asked: false
        property bool looking: false
        function look() { fv.asked = true; fv.looking = true; fv.lib.findSources(); }
        Connections { target: fv.lib; function onSourcesChanged() { fv.looking = false; } }

        clip: true
        contentWidth: width
        contentHeight: Math.max(height, fvCol.implicitHeight + 2 * Theme.s5)
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        ColumnLayout {
            id: fvCol
            // a little over the middle, so a tall window has no empty half under it
            y: Math.max(Theme.s5, Math.round((fv.height - implicitHeight) * 0.42))
            width: fv.width
            spacing: Theme.s8

            // ── what comes here ──
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s8
                EmptyArt { visible: fv.width >= 460; name: "img"; size: fv.wide ? 208 : 144; Layout.alignment: Qt.AlignVCenter }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s4
                    Text {
                        Layout.fillWidth: true
                        renderType: Theme.textCrisp; textFormat: Text.PlainText
                        text: fv.lib.scanning ? qsTr("Looking for pictures…") : qsTr("No pictures yet")
                        elide: Text.ElideRight
                        color: Theme.swaTextValue
                        font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Theme.swaHeroW(Font.DemiBold)
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.maximumWidth: 620
                        renderType: Theme.textCrisp; textFormat: Text.PlainText
                        text: fv.text
                        wrapMode: Text.WordWrap
                        lineHeight: 1.2
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi; font.pixelSize: Theme.tBody
                    }
                }
            }

            // ── the ways in ──
            GridLayout {
                Layout.fillWidth: true
                columns: fv.wide ? 3 : 1
                columnSpacing: Theme.s6
                rowSpacing: Theme.s6
                WayIn {
                    title: qsTr("From a folder")
                    glyph: "folder"
                    text: qsTr("Copies the pictures in it to %1, sorted by the day they were taken. The originals stay where they are.").arg(fv.into)
                    verbs: SetButton { text: qsTr("Choose a folder"); primary: true; icon: "dl"; enabled: !fv.lib.importing; onClicked: fv.lib.pickAndImport() }
                    facts: ColumnLayout {
                        visible: fv.lib.importing
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        MbBar { Layout.fillWidth: true; meter: true; value: fv.lib.importTotal ? fv.lib.importDone / fv.lib.importTotal : 0 }
                        Text {
                            Layout.fillWidth: true
                            renderType: Theme.textCrisp; textFormat: Text.PlainText
                            text: fv.lib.importTotal ? qsTr("Importing %1 of %2").arg(fv.lib.importDone).arg(fv.lib.importTotal) : qsTr("Looking for pictures…")
                            color: Theme.swaTextValue
                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel
                        }
                    }
                }
                WayIn {
                    title: qsTr("Phone or camera")
                    glyph: "phone"
                    text: qsTr("Copies from a camera, a memory card or a phone that is connected and mounted.")
                    facts: Text {
                        visible: fv.asked
                        Layout.fillWidth: true
                        renderType: Theme.textCrisp; textFormat: Text.PlainText
                        text: fv.looking ? qsTr("Looking…") : fv.lib.sources.length ? "" : qsTr("No camera or phone connected")
                        wrapMode: Text.WordWrap
                        color: Theme.swaTextValue
                        font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    }
                    verbs: [
                        Repeater {
                            model: fv.lib.sources
                            delegate: SetButton {
                                id: from
                                required property var modelData
                                text: qsTr("From %1").arg(from.modelData.name)
                                icon: "dl"
                                enabled: !fv.lib.importing
                                onClicked: fv.lib.importFrom(from.modelData.path)
                            }
                        },
                        SetButton { text: fv.asked ? qsTr("Look again") : qsTr("Look for one"); icon: "search"; enabled: !fv.looking; onClicked: fv.look() }
                    ]
                }
                WayIn {
                    title: qsTr("Library folders")
                    glyph: "layers"
                    text: qsTr("Pictures you put in these folders show up here by themselves.")
                    facts: [
                        Repeater {
                            model: fv.roots.slice(0, 4)
                            delegate: RowLayout {
                                id: root
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Theme.s4
                                SetGlyph { plain: Theme.mxBleed; mx: Theme.mx; name: "folder"; size: 14; color: Theme.swaTextSoft }
                                Text {
                                    Layout.fillWidth: true
                                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                                    text: fv.short(root.modelData)
                                    elide: Text.ElideMiddle
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                }
                            }
                        },
                        MbBar { visible: fv.lib.scanning; Layout.fillWidth: true; meter: true; value: fv.lib.scanTotal ? fv.lib.scanDone / fv.lib.scanTotal : 0 },
                        Text {
                            Layout.fillWidth: true
                            renderType: Theme.textCrisp; textFormat: Text.PlainText
                            text: !fv.lib.scanning ? qsTr("No photos or videos found")
                                  : fv.lib.scanTotal === 0 ? qsTr("Looking for pictures…")
                                  : (fv.lib.scanPaused ? qsTr("Adding paused · %1 of %2") : qsTr("Adding %1 of %2…")).arg(fv.lib.scanDone).arg(fv.lib.scanTotal)
                            elide: Text.ElideRight
                            color: Theme.swaTextLabel
                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel
                        }
                    ]
                    verbs: [
                        SetButton { text: qsTr("Add a folder…"); icon: "plus"; onClicked: fv.lib.addRoot() },
                        SetButton { text: qsTr("Look again"); icon: "refresh"; enabled: !fv.lib.scanning; onClicked: fv.lib.scan() }
                    ]
                }
            }

            // ── what it does with them ──
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s5
                AppCap { Layout.fillWidth: true; label: qsTr("What Photos does with them"); ruled: true }
                GridLayout {
                    Layout.fillWidth: true
                    columns: fv.wide ? 4 : fv.width >= 460 ? 2 : 1
                    columnSpacing: Theme.s8
                    rowSpacing: Theme.s6
                    Repeater {
                        model: [{ glyph: "cal", name: qsTr("By the day"), text: qsTr("Years, months and days, by when each picture was taken.") },
                                { glyph: "globe", name: qsTr("Places"), text: qsTr("On a map that works offline, where the camera saved a location.") },
                                { glyph: "search", name: qsTr("Search"), text: qsTr("By town, month, year, kind or file name.") },
                                { glyph: "pen", name: qsTr("Edit"), text: qsTr("Saved as a new picture beside the original, unless you choose to replace it.") }]
                        delegate: RowLayout {
                            id: does
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.alignment: Qt.AlignTop
                            spacing: Theme.s5
                            SetGlyph { plain: Theme.mxBleed; mx: Theme.mx; Layout.alignment: Qt.AlignTop; name: does.modelData.glyph; size: 18; color: Theme.swaTextSoft }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s1
                                Text {
                                    Layout.fillWidth: true
                                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                                    text: does.modelData.name
                                    elide: Text.ElideRight
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                                }
                                Text {
                                    Layout.fillWidth: true
                                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                                    text: does.modelData.text
                                    wrapMode: Text.WordWrap
                                    color: Theme.swaTextSoft
                                    font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── menus ──
    function menuAt(entries, title, x, y) { Menu.openAtPointer(entries, null, title, lv.win.x + x, lv.win.y + y); }
    function menuUnder(item, entries, title) {
        var p = item.mapToItem(null, 0, item.height + 4);
        lv.menuAt(entries, title, p.x, p.y);
    }
    function albumEntries(paths) {
        var rows = [{ label: qsTr("New album…"), icon: "plus", action: function () { lv.askName("new", paths); } }];
        if (lv.lib.albums.length) rows.push({ separator: true });
        for (var i = 0; i < lv.lib.albums.length; i++) {
            var a = lv.lib.albums[i];
            rows.push({ label: a.name, icon: "layers", hint: String(a.n),
                        action: (function (id, nm) { return function () { lv.lib.addToAlbum(id, nm, paths); }; })(a.id, a.name) });
        }
        return rows;
    }
    function exportEntries(paths) {
        return [{ label: qsTr("Originals…"), icon: "dl", action: function () { lv.lib.exportTo(paths, "original", 0); } },
                { label: qsTr("JPEG, full size…"), icon: "img", action: function () { lv.lib.exportTo(paths, "jpeg", 0); } },
                { label: qsTr("JPEG, 2048 px…"), icon: "img", action: function () { lv.lib.exportTo(paths, "jpeg", 2048); } },
                { label: qsTr("JPEG, 1080 px (for sharing)…"), icon: "img", action: function () { lv.lib.exportTo(paths, "jpeg", 1080); } }];
    }
    function shareEntries(paths) {
        var one = paths.length === 1, p = paths[0], rows = [];
        rows.push({ label: one ? qsTr("Copy") : qsTr("Copy %1 files").arg(paths.length), icon: "copy", hint: "Ctrl+C", action: function () { lv.lib.share(paths); } });
        if (one) rows.push({ label: qsTr("Open with…"), icon: "apps", cmd: ["nyxus-context-menu.sh", "act", "open-with", p] });
        if (one) rows.push({ label: qsTr("Show in Files"), icon: "folder", hint: "Ctrl+R", cmd: ["nyxus-context-menu.sh", "act", "open-folder", p] });
        rows.push({ separator: true });
        var ph = lv.lib.phones || [];
        for (var i = 0; i < ph.length; i++)
            rows.push({ label: qsTr("Send to %1").arg(ph[i].name), icon: "phone",
                        action: (function (d) { return function () { lv.lib.sendToPhone(d.id, d.name, paths); }; })(ph[i]) });
        if (!ph.length && !SettingsStore.boolValue("phone_link_enabled", false))
            rows.push({ label: qsTr("Turn on Phone link"), icon: "phone", action: function () { Bus.openSettings("phone"); } });
        else if (!ph.length)
            rows.push({ label: lv.lib.phonesOffline ? qsTr("Phone out of reach: try again") : qsTr("Pair a phone in Settings"),
                        icon: "phone", action: function () { lv.lib.loadPhones(); lv.lib.notice(qsTr("Looking for your phone…")); } });
        return rows;
    }
    function verbsFor(paths, index) {
        lv.lib.loadPhones();
        var one = paths.length === 1, p = paths[0], rows = [];
        var it = lv.lib.itemOf(p), video = it && it[4] === "video";
        if (lv.lib.section === "trash" && lv.lib.trashFailed) return [{ label: qsTr("Try again"), icon: "redo", action: function () { lv.lib.reload(); } }];
        if (lv.lib.section === "trash") {
            var ids = lv.trashIds(paths);
            rows.push({ label: one ? qsTr("Put back") : qsTr("Put back %1").arg(paths.length), icon: "undo", action: function () { lv.lib.restore(ids); } });
            rows.push({ separator: true });
            rows.push({ label: one ? qsTr("Delete permanently…") : qsTr("Delete %1 permanently…").arg(paths.length), icon: "trash", danger: true,
                        why: "asks-itself", action: function () { lv.askPurge(ids); } });
            return rows;
        }
        rows.push({ label: one ? qsTr("Open") : qsTr("Open %1").arg(paths.length), icon: "img", hint: "Enter",
                    action: function () { lv.openSelection(index); } });
        if (one && !video) rows.push({ label: qsTr("Edit"), icon: "pen", hint: "E", action: function () { lv.editPath(lv.lib.paths(), index); } });
        if (paths.length === 2) rows.push({ label: qsTr("Compare the two"), icon: "compare", action: function () { lv.comparePair(paths); } });
        rows.push({ label: qsTr("Slideshow"), icon: "play", action: function () { lv.slideshow(paths.length > 1 ? paths : lv.lib.paths(), paths.length > 1 ? 0 : index); } });
        rows.push({ separator: true });
        var fav = lv.lib.allFav(paths);
        rows.push({ label: fav ? qsTr("Remove from Favourites") : qsTr("Add to Favourites"), icon: "heart", hint: "F",
                    action: function () { lv.lib.favourite(paths, !fav); } });
        rows.push({ label: qsTr("Add to album"), icon: "layers", items: lv.albumEntries(paths) });
        if (lv.lib.section === "album") {
            if (one) rows.push({ label: qsTr("Make album cover"), icon: "img", action: function () { lv.lib.setAlbumCover(lv.lib.arg.album, paths[0]); } });
            rows.push({ label: qsTr("Remove from this album"), icon: "minus", action: function () { lv.lib.removeFromAlbum(paths); } });
        }
        rows.push({ separator: true });
        rows.push({ label: qsTr("Share"), icon: "share", items: lv.shareEntries(paths) });
        rows.push({ label: one ? (video ? qsTr("Copy") : qsTr("Copy picture")) : qsTr("Copy %1 files").arg(paths.length), icon: "copy", hint: "Ctrl+C",
                    action: function () { lv.lib.share(paths); } });
        if (one) rows.push({ label: qsTr("Copy path"), icon: "code", cmd: ["nyxus-context-menu.sh", "act", "copy-path", p] });
        rows.push({ label: qsTr("Export"), icon: "dl", items: lv.exportEntries(paths) });
        var stills = paths.filter(function (x) { var t = lv.lib.itemOf(x); return !(t && t[4] === "video"); });
        if (stills.length) rows.push({ label: stills.length === 1 ? qsTr("Print…") : qsTr("Print %1 pictures…").arg(stills.length), icon: "printer", hint: "Ctrl+P",
                                       action: function () { lv.win.printPaths(stills); } });
        if (one && !video) rows.push({ label: qsTr("Set as wallpaper"), icon: "screen", action: function () { lv.lib.wallpaper(p); } });
        if (one) rows.push({ label: qsTr("Show in Files"), icon: "folder", hint: "Ctrl+R", cmd: ["nyxus-context-menu.sh", "act", "open-folder", p] });
        rows.push({ separator: true });
        rows.push({ label: lv.lib.section === "hidden" ? qsTr("Unhide") : qsTr("Hide"), icon: "eye-off",
                    action: function () { lv.lib.hide(paths, lv.lib.section !== "hidden"); } });
        rows.push({ label: one ? qsTr("Move to Recently Deleted") : qsTr("Move %1 to Recently Deleted").arg(paths.length), icon: "trash", hint: "Del", danger: true,
                    why: "asks-itself", action: function () { lv.askTrash(paths); } });
        return rows;
    }
    function openSelection(index) {
        var sel = lv.lib.selected();
        if (sel.length > 1) { lv.openPaths(sel, Math.max(0, sel.indexOf(lv.lib.items[index] ? lv.lib.items[index][0] : ""))); return; }
        lv.openPaths(lv.lib.paths(), index);
    }
    function trashIds(paths) {
        var ids = [];
        if (lv.lib.trashFailed) return ids;       // the bin on screen is an old one: nothing in it can be acted on
        for (var i = 0; i < paths.length; i++) { var it = lv.lib.itemOf(paths[i]); if (it && it[17]) ids.push(it[17]); }
        return ids;
    }
    function backgroundEntries() {
        var rows = [];
        if (lv.lib.items.length) rows.push({ label: qsTr("Select all"), icon: "check", hint: "Ctrl+A", action: function () { lv.lib.selectAll(); } });
        rows.push({ label: qsTr("Import…"), icon: "dl", hint: "Ctrl+I", action: function () { lv.lib.pickAndImport(); } });
        rows.push({ label: qsTr("New album…"), icon: "plus", action: function () { lv.askName("new", []); } });
        if (lv.lib.timeline) {
            rows.push({ separator: true });
            var z = [["years", qsTr("Years")], ["months", qsTr("Months")], ["days", qsTr("Days")], ["all", qsTr("All Photos")]];
            for (var i = 0; i < z.length; i++)
                rows.push({ label: z[i][1], icon: "grid", check: lv.lib.zoom === z[i][0], hint: "Ctrl+" + (i + 1),
                            action: (function (v) { return function () { lv.setZoom(v); }; })(z[i][0]) });
        }
        rows.push({ separator: true });
        rows.push({ label: qsTr("Bigger thumbnails"), icon: "zoom", hint: "+", action: function () { lv.tileZoom(1); } });
        rows.push({ label: qsTr("Smaller thumbnails"), icon: "zoom", hint: "−", action: function () { lv.tileZoom(-1); } });
        rows.push({ label: qsTr("Rescan library"), icon: "refresh", hint: "F5", action: function () { lv.lib.scan(); } });
        return rows;
    }
    function moreEntries() {
        var rows = [];
        if (lv.lib.section === "people") {
            rows.push({ label: lv.lib.showHiddenPeople ? qsTr("Back to People") : qsTr("Hidden people"), icon: lv.lib.showHiddenPeople ? "user" : "eye-off",
                        action: function () { lv.lib.showHiddenPeople = !lv.lib.showHiddenPeople; lv.lib.loadPeople(); } });
            rows.push({ separator: true });
        }
        if (lv.lib.items.length && lv.lib.gridSection) rows.push({ label: qsTr("Slideshow"), icon: "play", action: function () { lv.slideshow(lv.lib.paths(), 0); } });
        rows.push({ label: qsTr("Rescan library"), icon: "refresh", hint: "F5", action: function () { lv.lib.scan(); } });
        rows.push({ label: qsTr("Library folders"), icon: "folder", items: lv.rootEntries() });
        rows.push({ label: lv.railOn ? qsTr("Hide the sidebar") : qsTr("Show the sidebar"), icon: "menu", hint: "Ctrl+B", action: function () { lv.railOn = !lv.railOn; } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Keyboard shortcuts"), icon: "kb", hint: "?", action: function () { lv.win.helpOn = true; } });
        return rows;
    }
    function rootEntries() {
        var rows = [], roots = (lv.lib.counts.roots || []);
        for (var i = 0; i < roots.length; i++)
            rows.push({ label: roots[i].replace(lv.lib.home, "~"), icon: "folder",
                        items: [{ label: qsTr("Show in Files"), icon: "folder", cmd: ["nyxus-context-menu.sh", "act", "open-folder", roots[i]] },
                                { label: qsTr("Stop showing this folder"), icon: "minus",
                                  action: (function (r) { return function () { lv.lib.removeRoot(r); }; })(roots[i]) }] });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Add a folder…"), icon: "plus", action: function () { lv.lib.addRoot(); } });
        return rows;
    }
    function importEntries() {
        var rows = [{ label: qsTr("From a folder…"), icon: "folder", action: function () { lv.lib.pickAndImport(); } }];
        for (var i = 0; i < lv.lib.sources.length; i++) {
            var s = lv.lib.sources[i];
            rows.push({ label: qsTr("From %1").arg(s.name), icon: "phone", action: (function (p) { return function () { lv.lib.importFrom(p); }; })(s.path) });
        }
        if (!lv.lib.sources.length) rows.push({ label: qsTr("No camera or phone connected"), icon: "phone", hint: "", action: function () { lv.lib.findSources(); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Rescan library"), icon: "refresh", action: function () { lv.lib.scan(); } });
        return rows;
    }
    function personMenu(c) {
        var rows = [{ label: qsTr("Show their pictures"), icon: "user", action: function () { lv.lib.open("person", { person: c.id, name: c.name }); } },
                    { label: qsTr("Rename…"), icon: "pen", action: function () { lv.askName("person", [], c); } }];
        if (c.hidden) rows.push({ label: qsTr("Show in People again"), icon: "eye", action: function () { lv.lib.personPref(c.id, "unhide", undefined, qsTr("“%1” is back in People.").arg(c.name)); } });
        else rows.push({ label: qsTr("Hide from People"), icon: "eye-off", action: function () { lv.lib.personPref(c.id, "hide", undefined, qsTr("“%1” is hidden. Hidden people are under More ▸ Hidden people.").arg(c.name)); } });
        var merged = c.merged || [];
        if (merged.length) {
            rows.push({ separator: true });
            for (var m = 0; m < merged.length; m++)
                rows.push({ label: qsTr("Separate %1").arg(merged[m].name), icon: "user",
                            action: (function (o) { return function () { lv.lib.personPref(o.id, "unmerge", undefined, qsTr("“%1” is a person of their own again.").arg(o.name)); if (lv.lib.section === "person") lv.lib.reload(); }; })(merged[m]) });
        }
        var others = lv.lib.people.filter(function (o) { return o.id !== c.id; }).slice(0, 8);
        if (others.length && !c.hidden) {
            rows.push({ separator: true });
            for (var i = 0; i < others.length; i++)
                rows.push({ label: qsTr("Merge into %1").arg(others[i].name), icon: "user",
                            action: (function (o) { return function () { lv.lib.personPref(c.id, "merge", o.id, qsTr("“%1” merged into “%2”. Their pictures are together now.").arg(c.name).arg(o.name)); }; })(others[i]) });
        }
        return rows;
    }
    function albumMenu(a) {
        return [{ label: qsTr("Open"), icon: "layers", action: function () { lv.lib.open("album", { album: a.id, name: a.name }); } },
                { label: qsTr("Slideshow"), icon: "play", action: function () { if (a.n) { lv.lib.call(["list", JSON.stringify({ section: "album", album: a.id })], function (j) { if (j && j.items) lv.slideshow(j.items.map(function (x) { return x[0]; }), 0); }); } } },
                { label: qsTr("Rename…"), icon: "pen", action: function () { lv.askName("rename", [], a); } },
                { separator: true },
                { label: qsTr("Delete album…"), icon: "trash", danger: true, why: "asks-itself", action: function () { lv.askDelAlbum(a); } }];
    }

    // ── sheets ──
    property string nameMode: ""          // new | rename
    property var namePaths: []
    property var nameAlbum: null
    function askName(mode, paths, album) {
        lv.nameMode = mode; lv.namePaths = paths || []; lv.nameAlbum = album || null;
        nameSheet.shown = true;
        Qt.callLater(function () {
            nameSheet.passwordBox.inputItem.echoMode = TextInput.Normal;
            nameSheet.passwordBox.text = (mode === "rename" || mode === "person") && album ? album.name : "";
            nameSheet.passwordBox.inputItem.selectAll();
        });
    }
    property var trashAsk: []
    function askTrash(paths) { if (paths.length) { lv.trashAsk = paths; trashSheet.shown = true; } }
    property var purgeAsk: []
    function askPurge(ids) { if (ids.length) { lv.purgeAsk = ids; purgeSheet.shown = true; } }
    property var delAlbum: null
    function askDelAlbum(a) { lv.delAlbum = a; delAlbumSheet.shown = true; }

    // ── view state ──
    property bool railOn: true
    function setZoom(z) { lv.lib.zoom = z; lv.lib.reload(); }
    function tileZoom(d) {
        var steps = [96, 120, 150, 190, 240, 300];
        var i = 0;
        while (i < steps.length - 1 && steps[i] < lv.lib.tile) i++;
        lv.lib.tile = steps[Math.max(0, Math.min(steps.length - 1, i + d))];
    }
    readonly property string gridMode: {
        if (lv.lib.section === "trash" || lv.lib.section === "album" || lv.lib.section === "dupes") return "plain";
        if (lv.lib.timeline) return lv.lib.zoom;
        return "days";
    }

    // extra keys for the grid (it does arrows / Enter / Space / Ctrl+A / Esc itself)
    function key(k, mods) {
        var ctrl = (mods & Qt.ControlModifier) !== 0, shift = (mods & Qt.ShiftModifier) !== 0;
        var sel = lv.lib.selected();
        if (!sel.length && lv.grid && lv.grid.cursor >= 0 && lv.grid.items[lv.grid.cursor]) sel = [lv.grid.items[lv.grid.cursor][0]];
        if (ctrl && k >= Qt.Key_1 && k <= Qt.Key_4 && lv.lib.timeline) { lv.setZoom(["years", "months", "days", "all"][k - Qt.Key_1]); return true; }
        if (ctrl && k === Qt.Key_F || k === Qt.Key_Slash) { search.input.forceActiveFocus(); return true; }
        if (ctrl && k === Qt.Key_I) { lv.lib.pickAndImport(); return true; }
        if (ctrl && k === Qt.Key_B) { lv.railOn = !lv.railOn; return true; }
        if (ctrl && k === Qt.Key_C) { lv.lib.share(sel); return true; }
        if (ctrl && k === Qt.Key_N) { lv.askName("new", lv.lib.selected()); return true; }
        if (ctrl && k === Qt.Key_R && sel.length === 1) { Quickshell.execDetached(["nyxus-context-menu.sh", "act", "open-folder", sel[0]]); return true; }
        if (k === Qt.Key_F5) { lv.lib.scan(); return true; }
        if (k === Qt.Key_Plus || k === Qt.Key_Equal) { lv.tileZoom(1); return true; }
        if (k === Qt.Key_Minus) { lv.tileZoom(-1); return true; }
        if (k === Qt.Key_Question) { lv.win.helpOn = true; return true; }
        if (!sel.length) return false;
        if (k === Qt.Key_Delete || k === Qt.Key_Backspace) {
            if (lv.lib.section === "trash") { if (shift) lv.askPurge(lv.trashIds(sel)); else lv.lib.restore(lv.trashIds(sel)); }
            else lv.askTrash(sel);
            return true;
        }
        if (k === Qt.Key_F && !ctrl && lv.lib.section !== "trash") { lv.lib.favourite(sel, !lv.lib.allFav(sel)); return true; }
        if (k === Qt.Key_Period && lv.lib.section !== "trash") { lv.lib.favourite(sel, !lv.lib.allFav(sel)); return true; }
        if (k === Qt.Key_E && sel.length === 1 && lv.lib.section !== "trash") { lv.editPath(lv.lib.paths(), lv.lib.indexOf(sel[0])); return true; }
        if (k === Qt.Key_H && ctrl) { lv.lib.hide(sel, lv.lib.section !== "hidden"); return true; }
        if (k === Qt.Key_Menu) {
            var i = lv.grid ? lv.grid.cursor : -1;
            lv.menuAt(lv.verbsFor(sel, Math.max(0, i)), sel.length === 1 ? sel[0].split("/").pop() : qsTr("%1 selected").arg(sel.length), lv.width / 2, lv.height / 2);
            return true;
        }
        return false;
    }

    RowLayout {
        anchors.fill: parent
        spacing: Theme.s5

        // ═════════════ the rail ═════════════
        AppRail {
            id: rail
            visible: lv.railOn
            Layout.fillHeight: true
            narrow: lv.width < 980

            RailCap { label: qsTr("Library") }
            PhotosNav { lib: lv.lib; sec: "all"; icon: "img"; label: qsTr("Library"); n: lv.lib.counts.all }
            PhotosNav { lib: lv.lib; sec: "fav"; icon: "heart"; label: qsTr("Favourites"); n: lv.lib.counts.fav }
            PhotosNav { lib: lv.lib; sec: "recent"; icon: "history"; label: qsTr("Recently Added"); n: lv.lib.counts.recent }
            PhotosNav { lib: lv.lib; sec: "videos"; icon: "video"; label: qsTr("Videos"); n: lv.lib.counts.videos; hideEmpty: true }
            PhotosNav { lib: lv.lib; sec: "screens"; icon: "screen"; label: qsTr("Screenshots"); n: lv.lib.counts.screens; hideEmpty: true }
            PhotosNav { lib: lv.lib; sec: "pano"; icon: "swipe"; label: qsTr("Panoramas"); n: lv.lib.counts.pano; hideEmpty: true }
            PhotosNav { lib: lv.lib; sec: "edited"; icon: "adjust"; label: qsTr("Edited"); n: lv.lib.counts.edited; hideEmpty: true }

            RailCap { label: qsTr("People & Places") }
            PhotosNav { lib: lv.lib; sec: "people"; icon: "user"; label: qsTr("People"); n: lv.lib.counts.people ? -1 : 0; hideEmpty: true }
            PhotosNav { lib: lv.lib; sec: "places"; icon: "globe"; label: qsTr("Places"); n: lv.lib.counts.placeNames }

            RailCap { label: qsTr("Albums") }
            PhotosNav { lib: lv.lib; sec: "albums"; icon: "grid"; label: qsTr("All albums"); n: lv.lib.counts.albums }
            Repeater {
                model: lv.lib.albums
                delegate: PhotosNav {
                    id: an
                    required property var modelData
                    lib: lv.lib
                    sec: "album"
                    argKey: "album"
                    argVal: an.modelData.id
                    argName: an.modelData.name
                    icon: "layers"
                    label: an.modelData.name
                    n: an.modelData.n
                    dropOk: true
                    onDroppedPaths: function (ps) { lv.lib.addToAlbum(an.modelData.id, an.modelData.name, ps); }
                    onContext: function (x, y) { lv.menuAt(lv.albumMenu(an.modelData), an.modelData.name, x, y); }
                }
            }
            AppNav { icon: "plus"; label: qsTr("New album…"); onTapped: lv.askName("new", lv.lib.selected()) }

            RailCap { label: qsTr("More") }
            PhotosNav { lib: lv.lib; sec: "folders"; icon: "folder"; label: qsTr("Folders"); n: -1 }
            PhotosNav { lib: lv.lib; sec: "dupes"; icon: "copy"; label: qsTr("Duplicates"); n: lv.lib.counts.dupes; hideEmpty: true }
            PhotosNav { lib: lv.lib; sec: "hidden"; icon: "eye-off"; label: qsTr("Hidden"); n: lv.lib.counts.hidden; hideEmpty: true }
            PhotosNav { lib: lv.lib; sec: "trash"; icon: "trash"; label: qsTr("Recently Deleted"); n: lv.lib.counts.trash }

            // the library at a glance
            Item { Layout.preferredHeight: Theme.s5 }
            Text {
                Layout.fillWidth: true
                Layout.leftMargin: Theme.s5
                Layout.rightMargin: Theme.s4
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                text: {
                    var c = lv.lib.counts;
                    if (!c.ok || !c.all) return "";            // an empty library says so once, in its first view
                    var gb = (c.size || 0) / 1073741824;
                    var y0 = c.first ? new Date(c.first * 1000).getFullYear() : 0, y1 = c.last ? new Date(c.last * 1000).getFullYear() : 0;
                    var span = y0 && y1 ? (y0 === y1 ? String(y0) : y0 + " – " + y1) : "";
                    return (c.videos ? qsTr("%1 photos · %2 videos").arg(lv.num(c.photos)).arg(lv.num(c.videos)) : c.photos === 1 ? qsTr("1 photo") : qsTr("%1 photos").arg(lv.num(c.photos))) + "\n"
                         + (gb >= 1 ? gb.toFixed(1) + " GB" : Math.round((c.size || 0) / 1048576) + " MB") + (span.length ? "  ·  " + span : "");
                }
                color: Theme.swaTextLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                lineHeight: 1.25
                renderType: Theme.textCrisp
            }
        }

        // ═════════════ the section ═════════════
        Item {
            id: pane
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                anchors.fill: parent
                spacing: Theme.mxBleed ? Theme.s4 : Theme.s3

                // ── title row: the section, what is in it; search, import, more ──
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    AppGhost {
                        visible: ["album", "folder", "person", "place"].indexOf(lv.lib.section) >= 0
                        icon: "chevl"
                        tip: qsTr("Back")
                        Accessible.name: qsTr("Back")
                        onTapped: lv.lib.open(lv.lib.section === "album" ? "albums" : lv.lib.section === "folder" ? "folders"
                                             : lv.lib.section === "person" ? "people" : "places")
                    }
                    // the gallery stage (T-0109): the section's emblem, its glyph on a pool of velvet plum (black glass: the bare sign)
                    Item {
                        id: heroCrest
                        Layout.preferredWidth: Theme.mxBleed ? 26 : 44
                        Layout.preferredHeight: Theme.mxBleed ? 32 : 44
                        Layout.alignment: Qt.AlignVCenter
                        visible: lv.heroRoomy
                        PlumPool { visible: !Theme.mxBleed; anchors.fill: parent; lift: crestHov.hovered ? 1 : 0 }
                        SetGlyph {
                            plain: Theme.mxBleed; mx: Theme.mx
                            anchors.centerIn: parent
                            name: lv.heroGlyph; size: Theme.mxBleed ? 22 : 20
                            color: Theme.swaTextValue
                        }
                        HoverHandler { id: crestHov }
                    }
                    // the name and, on its own base line beside it, what is in it (the other looks: under it). The name has the
                    // room first; the line says what fits in the rest, and steps aside where there is no room to say anything.
                    Item {
                        id: headWords
                        readonly property bool oneLine: Theme.mxBleed
                        Layout.fillWidth: true
                        implicitHeight: headTitle.implicitHeight + (headWords.oneLine ? 0 : headLine.implicitHeight)
                        implicitWidth: headWords.oneLine ? 0 : Math.max(headTitle.implicitWidth, headLine.implicitWidth)     // there the search field stretches too, and would take all of it
                        Text {
                            id: headTitle
                            width: headWords.oneLine ? Math.min(Math.ceil(implicitWidth), headWords.width) : headWords.width
                            textFormat: Text.PlainText
                            text: lv.lib.title
                            elide: Text.ElideRight
                            color: Theme.swaTextValue
                            font.family: Theme.fUiTitle
                            font.pixelSize: lv.tight ? Theme.tTitle : Theme.tDisplay
                            font.weight: headWords.oneLine ? Font.DemiBold : Font.Bold
                            renderType: Theme.textCrisp
                        }
                        Text {
                            id: headLine
                            visible: !headWords.oneLine || width >= 72
                            x: headWords.oneLine ? headTitle.width + Theme.s5 : 0
                            y: headWords.oneLine ? headTitle.baselineOffset - headLine.baselineOffset : headTitle.implicitHeight
                            width: Math.max(0, headWords.width - x)
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: lv.subtitle
                            color: Theme.swaTextSoft
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            renderType: Theme.textCrisp
                        }
                    }
                    AppField {
                        id: search
                        Layout.fillWidth: !Theme.mxBleed           // black glass: the room goes to the name and its line
                        Layout.preferredWidth: lv.tight ? 168 : Math.min(300, Math.max(180, lv.width * 0.24))
                        hint: Theme.mxBleed && lv.tight ? qsTr("Search") : qsTr("Search places, dates, people, names")
                        onEdited: searchTimer.restart()
                        onAccepted: { searchTimer.stop(); lv.lib.search(search.text); lv.focusGrid(); }
                        Keys.onEscapePressed: function (e) { search.text = ""; lv.lib.search(""); lv.focusGrid(); e.accepted = true; }
                        Keys.onDownPressed: function (e) { lv.focusGrid(); e.accepted = true; }
                        Timer { id: searchTimer; interval: 260; onTriggered: lv.lib.search(search.text) }
                    }
                    AppGhost {
                        id: importBtn
                        icon: "dl"
                        mark: lv.tight ? "" : qsTr("Import")
                        tip: lv.tight ? qsTr("Import") : ""
                        Accessible.name: qsTr("Import")
                        onTapped: { lv.lib.findSources(); importMenuT.restart(); }
                        Timer { id: importMenuT; interval: 180; onTriggered: lv.menuUnder(importBtn, lv.importEntries(), qsTr("Import")) }
                    }
                    AppGhost { id: moreBtn; icon: "more"; tipEnd: true; Accessible.name: qsTr("More"); onTapped: lv.menuUnder(moreBtn, lv.moreEntries(), qsTr("Photos")) }
                }

                // ── the gallery stage (T-0109): the plum hairline under the header, and what the collection holds ──
                ColumnLayout {
                    id: galleryStage
                    Layout.fillWidth: true
                    visible: lv.heroRoomy && !Theme.mxBleed          // black glass: the head is one line, and the counts stand in the sidebar
                    spacing: Theme.s3
                    // velvet plum where it starts, the label light in the middle, gone before the line ends. It runs out from
                    // the left once for each section opened, so the eye lands on the name that just changed; under Reduce
                    // motion it simply stands there.
                    Item {
                        id: heroRule
                        Layout.fillWidth: true
                        Layout.preferredHeight: 2
                        property real run: 1
                        Rectangle {
                            width: Math.round(Math.min(heroRule.width, 520) * heroRule.run); height: 2; radius: 1
                            gradient: Gradient { orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Theme.calTodayPool }
                                GradientStop { position: 0.5; color: Theme.swaTextLabel }
                                GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0) } }
                        }
                        NumberAnimation { id: heroRun; target: heroRule; property: "run"; from: 0.1; to: 1; duration: Theme.durSettle; easing.type: Easing.OutCubic }
                        Connections { target: lv.lib; function onSectionChanged() { if (!Theme.stillMotion) heroRun.restart(); } }
                    }
                    // the ribbon: one line of pills. A pill the line has no room for is not shown (and cannot be reached).
                    Item {
                        id: statRibbon
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        visible: lv.heroStats.length > 0
                        Flow {
                            width: parent.width
                            spacing: Theme.s3
                            Repeater {
                                model: lv.heroStats
                                delegate: StatPill {
                                    id: pill
                                    required property var modelData
                                    readonly property bool fits: pill.y < 1
                                    opacity: pill.fits ? 1 : 0
                                    enabled: pill.fits
                                    Accessible.ignored: !pill.fits
                                    glyph: pill.modelData.glyph
                                    figure: pill.modelData.figure
                                    label: pill.modelData.label
                                    door: pill.modelData.sec.length > 0
                                    current: pill.door && lv.lib.section === pill.modelData.sec && !lv.lib.query.length
                                    onTapped: lv.heroOpen(pill.modelData.sec)
                                }
                            }
                        }
                    }
                }

                // ── view row: Years / Months / Days / All, size, Select; section verbs ──
                RowLayout {
                    Layout.fillWidth: true
                    visible: lv.lib.section === "albums" || lv.lib.section === "album" || lv.grids && lv.somewhere
                    spacing: Theme.s3
                    AppSeg {
                        visible: lv.lib.timeline && lv.somewhere
                        tight: lv.tight
                        options: [{ value: "years", label: qsTr("Years") }, { value: "months", label: qsTr("Months") },
                                  { value: "days", label: qsTr("Days") }, { value: "all", label: qsTr("All Photos") }]
                        value: lv.lib.zoom
                        onSelected: function (v) { lv.setZoom(v); }
                    }
                    // the section's own verbs
                    AppGhost { visible: lv.lib.section === "album"; icon: "pen"; mark: qsTr("Rename"); onTapped: lv.askName("rename", [], { id: lv.lib.arg.album, name: lv.lib.arg.name }) }
                    AppGhost { visible: lv.lib.section === "album"; icon: "trash"; mark: qsTr("Delete album"); onTapped: lv.askDelAlbum({ id: lv.lib.arg.album, name: lv.lib.arg.name }) }
                    AppGhost { visible: lv.lib.section === "albums"; icon: "plus"; mark: qsTr("New album"); onTapped: lv.askName("new", []) }
                    AppGhost {
                        visible: lv.lib.section === "trash" && lv.lib.items.length > 0 && !lv.lib.trashFailed
                        icon: "undo"; mark: qsTr("Put all back")
                        onTapped: lv.lib.restore(lv.lib.items.map(function (x) { return x[17]; }))
                    }
                    AppGhost {
                        visible: lv.lib.section === "trash" && lv.lib.items.length > 0 && !lv.lib.trashFailed
                        icon: "trash"; mark: qsTr("Delete all…")
                        onTapped: lv.askPurge(lv.lib.items.map(function (x) { return x[17]; }))
                    }
                    Text {
                        visible: lv.lib.section === "trash"
                        Layout.fillWidth: true
                        Layout.leftMargin: Theme.s3
                        opacity: width >= 200 ? 1 : 0          // it keeps the room between the keys
                        elide: Text.ElideRight
                        text: qsTr("Pictures moved to the Trash. They stay until you delete them here or empty the Trash in Files.")
                        color: Theme.swaTextLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption + 1
                        renderType: Theme.textCrisp
                    }
                    Item { Layout.fillWidth: true; visible: lv.lib.section !== "trash" }
                    AppGhost {
                        visible: lv.lib.gridSection && lv.lib.items.length > 0
                        icon: "play"
                        mark: lv.tight ? "" : qsTr("Slideshow")
                        tip: lv.tight ? qsTr("Slideshow") : ""
                        Accessible.name: qsTr("Slideshow")
                        onTapped: lv.slideshow(lv.lib.selCount > 1 ? lv.lib.selected() : lv.lib.paths(), 0)
                    }
                    // the tile size: Years and Months have cards, not tiles
                    AppGhost { visible: lv.tiles; icon: "minus"; compact: true; tip: qsTr("Smaller thumbnails"); Accessible.name: tip; onTapped: lv.tileZoom(-1) }
                    AppGhost { visible: lv.tiles; icon: "plus"; compact: true; tip: qsTr("Bigger thumbnails"); Accessible.name: tip; onTapped: lv.tileZoom(1) }
                    AppGhost {
                        visible: lv.tiles && lv.lib.items.length > 0
                        icon: "check"
                        mark: lv.lib.selecting ? qsTr("Done") : lv.tight ? "" : qsTr("Select")
                        tip: lv.tight && !lv.lib.selecting ? qsTr("Select") : ""
                        Accessible.name: lv.lib.selecting ? qsTr("Done") : qsTr("Select")
                        tipEnd: true
                        on: lv.lib.selecting
                        onTapped: { lv.lib.selecting = !lv.lib.selecting; if (!lv.lib.selecting) lv.lib.clearSel(); lv.focusGrid(); }
                    }
                }

                // ── the section's content ──
                Item {
                    id: stage
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    // a read failed and there is still something to show: the row takes its own room over the pictures (T-0229)
                    SetFailStrip {
                        id: gridFail
                        objectName: "failSurface"   // the overlap test measures this subtree as the failure's own room
                        readonly property bool lone: lv.lib.memories && lv.lib.memoriesFailed && !lv.lib.viewFailed
                        visible: lv.grids && !lv.nothing && !lv.waiting && (lv.lib.viewFailed || gridFail.lone)
                        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                        line: gridFail.lone ? qsTr("“On this day” could not be read")
                            : lv.lib.viewOld ? qsTr("Could not be read again. This is how it was before.") : qsTr("The pictures themselves could not be read")
                        busy: lv.lib.busy
                        onRetry: lv.lib.reload()
                    }
                    Loader {
                        id: gridLoader
                        anchors.fill: parent
                        anchors.topMargin: gridFail.visible ? gridFail.height + Theme.s3 : 0
                        active: lv.lib.gridSection || lv.lib.section === "trash"
                        visible: active
                        sourceComponent: PhotosGrid {
                            id: pg
                            lib: lv.lib
                            mode: lv.gridMode
                            tile: lv.lib.tile
                            // the band over the library's own pictures; not over a search or another section, not where it would only
                            // say again what the one day under it says, and not in a window with no room to spare
                            leadRoom: !lv.nothing && Theme.mxBleed && lv.height >= 560 && lv.lib.section === "all" && !lv.lib.query.length && lv.manyDays ? 112 : 0
                            lead: Component { TimeBand { grid: pg } }
                            extraKey: function (k, m) { return lv.key(k, m); }
                            onOpenIndex: function (i) { lv.openSelection(i); }
                            onContext: function (i, x, y) {
                                var sel = lv.lib.selected();
                                lv.menuAt(lv.verbsFor(sel.length ? sel : [lv.lib.items[i][0]], i),
                                         sel.length > 1 ? qsTr("%1 selected").arg(sel.length) : String(lv.lib.items[i][0]).split("/").pop(), x, y);
                            }
                            onBackgroundContext: function (x, y) { lv.menuAt(lv.backgroundEntries(), lv.lib.title, x, y); }
                            onMonthPicked: function (ym) { lv.lib.zoom = "days"; lv.lib.reload(); lv.pendingMonth = ym; }
                            onYearPicked: function (y) { lv.lib.zoom = "months"; lv.lib.reload(); lv.pendingYear = y; }
                            onMemoryPicked: function (k) {
                                var m = lv.lib.onThisDay[k];
                                if (m) lv.openPaths(m.items.map(function (x) { return x[0]; }), 0);
                            }
                            onTileZoom: function (d) { lv.tileZoom(d); }
                        }
                    }
                    Loader {
                        anchors.fill: parent
                        active: lv.lib.section === "albums" || lv.lib.section === "folders" || lv.lib.section === "people"
                        visible: active
                        sourceComponent: PhotosCards {
                            answered: lv.answered
                            lib: lv.lib
                            onPicked: function (c) {
                                if (lv.lib.section === "albums" && c.smart) lv.lib.open(c.smart);
                                else if (lv.lib.section === "albums") lv.lib.open("album", { album: c.id, name: c.name });
                                else if (lv.lib.section === "folders") lv.lib.open("folder", { folder: c.folder, name: c.name });
                                else lv.lib.open("person", { person: c.id, name: c.name });
                            }
                            onCreate: lv.askName("new", [])
                            onContext: function (c, x, y) {
                                if (lv.lib.section === "albums" && c.smart) lv.menuAt([{ label: qsTr("Open"), icon: "grid", action: function () { lv.lib.open(c.smart); } }], c.name, x, y);
                                else if (lv.lib.section === "albums") lv.menuAt(lv.albumMenu(c), c.name, x, y);
                                else if (lv.lib.section === "folders")
                                    lv.menuAt([{ label: qsTr("Open"), icon: "folder", action: function () { lv.lib.open("folder", { folder: c.folder, name: c.name }); } },
                                              { label: qsTr("Show in Files"), icon: "folder", cmd: ["nyxus-context-menu.sh", "act", "open-folder", c.folder] },
                                              { label: qsTr("Copy path"), icon: "code", cmd: ["nyxus-context-menu.sh", "act", "copy-path", c.folder] }], c.name, x, y);
                                else lv.menuAt(lv.personMenu(c), c.name, x, y);
                            }
                            onDroppedOn: function (c, paths) { if (lv.lib.section === "albums") lv.lib.addToAlbum(c.id, c.name, paths); }
                        }
                    }
                    Loader {
                        anchors.fill: parent
                        active: lv.lib.section === "places"
                        visible: active
                        sourceComponent: PhotosMap {
                            answered: lv.answered
                            lib: lv.lib
                            // `section` is what the list is asked for: photos-io.py knows a place as a part of "places" (asked for "place"
                            // it answered with the whole library)
                            onPicked: function (pl) { lv.lib.open("place", { section: "places", place: pl.place, country: pl.country }); }
                            onCountryPicked: function (c) { lv.lib.open("place", { section: "places", country: c }); }
                        }
                    }

                    // the list is on its way: told only when it takes a moment, so a quick answer never flashes a word
                    ColumnLayout {
                        id: waitWords
                        visible: lv.waiting
                        anchors.centerIn: parent
                        spacing: Theme.s4
                        opacity: lv.waiting ? 1 : 0
                        Behavior on opacity { SequentialAnimation { PauseAnimation { duration: 400 } NumberAnimation { duration: Theme.durBase } } }
                        EmptyArt { visible: Theme.mxBleed; name: "img"; Layout.alignment: Qt.AlignHCenter }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            textFormat: Text.PlainText
                            text: qsTr("Reading…")
                            color: Theme.swaTextValue
                            font.family: Theme.fUi; font.pixelSize: Theme.tTitle; font.weight: Theme.swaHeroW(Font.Medium)
                            renderType: Theme.textCrisp
                        }
                        Text {
                            visible: lv.lib.section === "all" && (lv.lib.counts.all || 0) > 0
                            Layout.alignment: Qt.AlignHCenter
                            textFormat: Text.PlainText
                            text: qsTr("%1 pictures").arg(lv.num(lv.lib.counts.all))
                            color: Theme.swaTextSoft
                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody
                            renderType: Theme.textCrisp
                        }
                    }
                    // an empty library: the first view
                    Loader {
                        anchors.fill: parent
                        active: lv.firstRun
                        visible: active
                        sourceComponent: FirstView { lib: lv.lib; text: lv.emptyText }
                    }
                    // empty / searched-for-nothing
                    SetEmpty {
                        objectName: lv.lib.viewFailed ? "failSurface" : ""
                        visible: lv.nothing && !lv.firstRun
                        anchors.centerIn: parent
                        width: Math.min(440, parent.width - 48)
                        icon: lv.lib.query.length ? "search" : (lv.lib.section === "trash" ? "trash" : lv.lib.section === "fav" ? "heart" : "img")
                        picture: lv.lib.query.length ? "search" : ({ trash: "trash", fav: "heart", recent: "clock", videos: "video", screens: "w-wallpaper", edited: "pen",
                                                                     hidden: "w-privacy", dupes: "doc", person: "user", place: "globe", folder: "folder" })[lv.lib.section] || "img"
                        title: lv.emptyTitle
                        text: lv.emptyText
                        // T-0229 (PRP-0443): a list that failed is said so, with the way back; it read as an empty library before
                        SetButton {
                            visible: lv.lib.viewFailed
                            text: qsTr("Try again"); primary: true; icon: "refresh"
                            onClicked: lv.lib.reload()
                        }
                        SetButton {
                            visible: !lv.lib.viewFailed && !lv.lib.query.length && lv.lib.section !== "trash" && (lv.lib.section === "all" || !(lv.lib.counts.all > 0))
                            text: qsTr("Import pictures"); primary: true; icon: "dl"
                            onClicked: lv.lib.pickAndImport()
                        }
                        // the way to the pictures there are (a section can be empty while the library is not)
                        SetButton {
                            visible: !lv.lib.query.length && lv.lib.section !== "all" && (lv.lib.counts.all > 0 || lv.lib.section === "trash")
                            text: qsTr("Library"); icon: "grid"
                            onClicked: { lv.lib.open("all"); lv.focusGrid(); }
                        }
                        SetButton {
                            visible: lv.lib.query.length > 0
                            text: qsTr("Clear the search"); icon: "x"
                            onClicked: { search.text = ""; lv.lib.search(""); }
                        }
                    }

                    // files dropped from Files / a browser: imported into the library (copied, never moved)
                    DropArea {
                        anchors.fill: parent
                        keys: ["text/uri-list"]
                        enabled: lv.lib.section !== "trash"
                        onEntered: function (d) { dropHint.visible = !lv.ownDrag; }
                        onExited: dropHint.visible = false
                        onDropped: function (drop) {
                            dropHint.visible = false;
                            if (lv.ownDrag) return;
                            var urls = drop.urls || [];
                            for (var i = 0; i < urls.length; i++) {
                                var u = String(urls[i]);
                                if (u.indexOf("file://") === 0) lv.lib.importFrom(decodeURIComponent(u.substring(7)));
                            }
                            drop.accept(Qt.CopyAction);
                        }
                    }
                    SmoothRect { property color swaInk: Theme.swaFill(Theme.swaAccFill, 0.08); SwaPool {}
                        id: dropHint
                        visible: false
                        anchors.fill: parent
                        radius: Theme.mxBleed ? Theme.rPlate : Theme.r3
                        // black glass: a veil, so the words can be read over the pictures, and the frame lit round it
                        color: Theme.mxBleed ? Theme.soften(Theme.swaVoid, 0.78) : Theme.soften(Theme.swaAccFill, 0.08)
                        border.width: 2
                        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.7)
                        BoardFrame { anchors.fill: parent; lit: true; pool: false }
                        EmptyArt { visible: Theme.mxBleed; name: "img"; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: dropWords.top; anchors.bottomMargin: Theme.s5 }
                        Text {
                            id: dropWords
                            anchors.centerIn: parent
                            text: qsTr("Drop to import into the library")
                            color: Theme.swaTextValue
                            font.family: Theme.fUiTitle
                            font.pixelSize: Theme.tHead
                            font.weight: Font.DemiBold
                            renderType: Theme.textCrisp
                        }
                    }
                }
            }

            // ── the selection capsule ──
            PhotosGlass {
                id: selBar
                visible: lv.lib.selCount > 0 && (lv.lib.gridSection || lv.lib.section === "trash")
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.s4
                height: 48
                width: selRow.implicitWidth + 2 * Theme.s4
                RowLayout {
                    id: selRow
                    anchors.centerIn: parent
                    spacing: Theme.s2
                    Text {
                        Layout.leftMargin: Theme.s3
                        Layout.rightMargin: Theme.s3
                        textFormat: Text.PlainText
                        text: lv.lib.selCount === 1 ? qsTr("1 selected") : qsTr("%1 selected").arg(lv.lib.selCount)
                        color: Theme.swaTextValue
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        font.weight: Font.DemiBold
                        renderType: Theme.textCrisp
                    }
                    // Recently Deleted
                    AppGhost { visible: lv.lib.section === "trash" && !lv.lib.trashFailed; icon: "undo"; mark: qsTr("Put back"); onTapped: lv.lib.restore(lv.trashIds(lv.lib.selected())) }
                    AppGhost { visible: lv.lib.section === "trash" && !lv.lib.trashFailed; icon: "trash"; mark: qsTr("Delete…"); onTapped: lv.askPurge(lv.trashIds(lv.lib.selected())) }
                    // everything else
                    PhotosBtn { visible: lv.lib.section !== "trash"; icon: "heart"; on: lv.lib.allFav(lv.lib.selected()); tip: qsTr("Favourite (F)"); onTapped: { var s = lv.lib.selected(); lv.lib.favourite(s, !lv.lib.allFav(s)); } }
                    PhotosBtn { id: albBtn; visible: lv.lib.section !== "trash"; icon: "layers"; tip: qsTr("Add to album"); onTapped: lv.menuUnder(albBtn, lv.albumEntries(lv.lib.selected()), qsTr("Add to album")) }
                    PhotosBtn { visible: lv.lib.section !== "trash"; icon: "copy"; tip: qsTr("Copy (Ctrl+C)"); onTapped: lv.lib.share(lv.lib.selected()) }
                    PhotosBtn { visible: lv.lib.section !== "trash"; icon: "play"; tip: qsTr("Slideshow"); onTapped: lv.slideshow(lv.lib.selected(), 0) }
                    PhotosBtn { visible: lv.lib.section !== "trash" && lv.lib.selCount === 2; icon: "compare"; tip: qsTr("Compare the two"); onTapped: lv.comparePair(lv.lib.selected()) }
                    PhotosBtn { id: expBtn; visible: lv.lib.section !== "trash"; icon: "dl"; tip: qsTr("Export"); onTapped: lv.menuUnder(expBtn, lv.exportEntries(lv.lib.selected()), qsTr("Export")) }
                    PhotosBtn { visible: lv.lib.section === "album"; icon: "minus"; tip: qsTr("Remove from album"); onTapped: lv.lib.removeFromAlbum(lv.lib.selected()) }
                    PhotosBtn { visible: lv.lib.section !== "trash"; icon: "eye-off"; tip: lv.lib.section === "hidden" ? qsTr("Unhide") : qsTr("Hide"); onTapped: lv.lib.hide(lv.lib.selected(), lv.lib.section !== "hidden") }
                    PhotosBtn { visible: lv.lib.section !== "trash"; icon: "trash"; tip: qsTr("Move to Recently Deleted (Del)"); onTapped: lv.askTrash(lv.lib.selected()) }
                    AppDiv {}
                    PhotosBtn { icon: "x"; tip: qsTr("Clear the selection (Esc)"); onTapped: { lv.lib.clearSel(); lv.lib.selecting = false; } }
                }
            }

            // ── work in progress: a calm pill at the foot (a long scan, an import), never a card in the way ──
            PhotosGlass {
                id: workPill
                readonly property bool importing: lv.lib.importing
                readonly property real frac: importing ? (lv.lib.importTotal ? lv.lib.importDone / lv.lib.importTotal : 0)
                                                       : (lv.lib.scanTotal ? lv.lib.scanDone / lv.lib.scanTotal : 0)
                visible: (lv.lib.scanShown || importing) && !lv.firstRun          // the first view tells it in its own cards
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.leftMargin: Theme.s4
                anchors.bottomMargin: selBar.visible ? 48 + Theme.s6 : Theme.s4
                height: 34
                width: workRow.implicitWidth + 2 * Theme.s4
                strength: 0.78
                Row {
                    id: workRow
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -1
                    spacing: Theme.s3
                    // a slow breathing dot while working; still while paused
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 7; height: 7; radius: 3.5
                        color: lv.lib.scanPaused ? Theme.swaTextLabel : Theme.swaAccInk
                        SequentialAnimation on opacity {
                            running: !Prefs.reducedMotion && workPill.visible && !lv.lib.scanPaused
                            loops: Animation.Infinite
                            NumberAnimation { from: 1; to: 0.35; duration: 1400; easing.type: Easing.InOutSine }
                            NumberAnimation { from: 0.35; to: 1; duration: 1400; easing.type: Easing.InOutSine }
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: workPill.importing
                              ? qsTr("Importing %1 of %2").arg(lv.num(lv.lib.importDone)).arg(lv.num(lv.lib.importTotal))
                              : (lv.lib.scanTotal === 0 ? qsTr("Looking for pictures…")
                                 : (lv.lib.scanPaused ? qsTr("Adding paused · %1 of %2") : qsTr("Adding %1 of %2…"))
                                    .arg(lv.num(lv.lib.scanDone)).arg(lv.num(lv.lib.scanTotal)))
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption + 1
                        renderType: Theme.textCrisp
                    }
                }
                // the progress, as a hairline along the pill's foot
                Rectangle {
                    visible: !Theme.mxBleed
                    anchors.left: parent.left; anchors.bottom: parent.bottom
                    anchors.leftMargin: workPill.height / 2; anchors.bottomMargin: 4
                    width: (parent.width - workPill.height) * workPill.frac
                    height: 2; radius: 1
                    color: Theme.soften(Theme.swaAccFill, 0.7)
                }
                MbBar {
                    visible: Theme.mxBleed
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    anchors.leftMargin: workPill.height / 2; anchors.rightMargin: workPill.height / 2; anchors.bottomMargin: 4
                    meter: true
                    value: workPill.frac
                }
            }
        }
    }

    // ── what there is to show ──
    readonly property bool tight: pane.width < 640                 // a narrow window: signs without words, a smaller name
    readonly property bool grids: lv.lib.gridSection || lv.lib.section === "trash"
    readonly property bool tiles: lv.grids && !lv.nothing && lv.gridMode !== "years" && lv.gridMode !== "months"
    // the Trash, the folders and the places are each listed by a call of their own, which says nothing while it runs: the
    // section's list is in when its answer is
    property bool answered: false
    Connections {
        target: lv.lib
        function onSectionChanged() { lv.answered = false; }
        function onTrashChanged() { if (lv.lib.section === "trash") lv.answered = true; }
        function onFoldersChanged() { if (lv.lib.section === "folders") lv.answered = true; }
        function onPlacesChanged() { if (lv.lib.section === "places") lv.answered = true; }
        function onPeopleChanged() { if (lv.lib.section === "people") lv.answered = true; }
        // T-0229 (PRP-0443): the call itself coming back ends the wait, so a helper that failed leaves an empty section, not "Reading…"
        function onAnswered(s) { if (s === lv.lib.section) lv.answered = true; }
    }
    readonly property bool waiting: lv.grids ? !lv.lib.hasView && (lv.lib.section === "trash" ? !lv.answered : lv.lib.viewComing)
                                  : !lv.answered && (lv.lib.section === "folders" ? !lv.lib.folders.length : lv.lib.section === "places" ? !lv.lib.places.length
                                                     : lv.lib.section === "people" && !lv.lib.people.length)
    readonly property bool nothing: lv.grids && !lv.lib.hasView && !lv.waiting
    readonly property bool somewhere: !lv.nothing || lv.lib.items.length > 0        // Months can have nothing while Days has: the way there stays
    readonly property bool firstRun: Theme.mxBleed && lv.nothing && lv.lib.section === "all" && !lv.lib.query.length && !lv.lib.viewFailed
    // more than one day of pictures (the list is in the order of time)
    function dayOf(it) { return it[13] > 0 ? it[13] : Math.floor((it[1] || 0) / 86400); }
    readonly property bool manyDays: lv.lib.items.length > 1 && lv.dayOf(lv.lib.items[0]) !== lv.dayOf(lv.lib.items[lv.lib.items.length - 1])

    // a drag that started in our own grid is not an import
    readonly property bool ownDrag: lv.grid ? lv.grid.dragging : false

    function landOnMonth() {
        if (!lv.pendingMonth.length || !lv.grid) return;
        var m = lv.pendingMonth; lv.pendingMonth = "";
        Qt.callLater(function () { lv.grid.rebuild(); lv.grid.scrollToMonth(m); });
    }
    property string pendingMonth: ""
    property string pendingYear: ""
    Connections {
        target: lv.lib
        function onItemsChanged() { lv.landOnMonth(); }
        function onListFailedChanged() { if (lv.lib.listFailed) lv.landOnMonth(); }         // the days are the ones from before: go there all the same
        function onMonthsChanged() {
            if (lv.pendingYear.length && lv.grid) { var y = lv.pendingYear; lv.pendingYear = ""; Qt.callLater(function () { lv.grid.rebuild(); lv.grid.scrollToYear(y); }); }
        }
    }

    function num(n) { return Number(n || 0).toLocaleString(Qt.locale(), "f", 0); }
    // The head's line: as many of the facts as fit beside the name. One that does not fit is left out whole, so a number or a word
    // is never cut in the middle. (A search says what was asked for at its end: that may be cut short.)
    FontMetrics { id: lineM; font: headLine.font }
    readonly property string subtitle: {
        let s = lv.facts;
        if (!Theme.mxBleed || lv.lib.query.length) return s;
        while (s.length && Math.ceil(lineM.advanceWidth(s)) + 1 > headLine.width) {
            const cut = Math.max(s.lastIndexOf("·"), s.lastIndexOf(", "));
            s = cut > 0 ? s.substring(0, cut).trim() : "";
        }
        return s;
    }
    readonly property string facts: {
        var n = lv.lib.items.length, c = lv.lib.counts;
        // nothing there, or not known yet: the view says it once, and the head does not count to zero beside it
        if (lv.nothing || (lv.waiting && lv.lib.loaded)) return "";
        if (lv.waiting) return qsTr("Looking…");
        if (lv.grids && !n && lv.lib.listFailed) return "";                               // the cards are there, the list is not: no "0 photos"
        if (lv.lib.gridSection && lv.lib.loaded && !lv.lib.current) return qsTr("Looking…");   // what is on screen still answers the last search
        if (lv.lib.section === "albums" && !lv.lib.albums.length || lv.lib.section === "folders" && !lv.lib.folders.length || lv.lib.section === "places" && !lv.lib.places.length) return "";
        if (lv.lib.section === "albums") return lv.lib.albums.length === 1 ? qsTr("1 album") : qsTr("%1 albums").arg(lv.lib.albums.length);
        if (lv.lib.section === "folders") return lv.lib.folders.length === 1 ? qsTr("1 folder") : qsTr("%1 folders").arg(lv.lib.folders.length);
        if (lv.lib.section === "people") return lv.lib.peopleFailed ? qsTr("The people could not be read")
                                               : lv.lib.peopleAvailable ? qsTr("%1 people from your phone's Photos").arg(lv.lib.people.length) : qsTr("No face data on this computer");
        if (lv.lib.section === "places") return qsTr("%1 places · %2 located pictures").arg(lv.lib.places.length).arg(c.places || 0);
        if (lv.lib.section === "place" && lv.lib.arg.place) return lv.lib.arg.country ? lv.lib.arg.country + "  ·  " + lv.countLine(n) : lv.countLine(n);
        if (lv.lib.query.length) return qsTr("%1 for “%2”").arg(lv.countLine(n)).arg(lv.lib.query);
        if (lv.lib.section === "trash") return lv.countLine(n);
        if (n && lv.lib.items[n - 1][1] && lv.lib.items[0][1]) {
            var a = new Date(Math.min(lv.lib.items[0][1], lv.lib.items[n - 1][1]) * 1000), b = new Date(Math.max(lv.lib.items[0][1], lv.lib.items[n - 1][1]) * 1000);
            var mn = [qsTr("Jan"), qsTr("Feb"), qsTr("Mar"), qsTr("Apr"), qsTr("May"), qsTr("Jun"), qsTr("Jul"), qsTr("Aug"), qsTr("Sep"), qsTr("Oct"), qsTr("Nov"), qsTr("Dec")];
            var span = (a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth()) ? mn[b.getMonth()] + " " + b.getFullYear()
                     : mn[a.getMonth()] + " " + a.getFullYear() + " – " + mn[b.getMonth()] + " " + b.getFullYear();
            return lv.countLine(n) + "  ·  " + span;
        }
        return lv.countLine(n);
    }
    function countLine(n) {
        var v = Math.min(n, lv.lib.listVideos);         // counted by photos-io.py, not by a loop over 60 000 items
        var p = n - v, a = [];
        if (p || !v) a.push(p === 1 ? qsTr("1 photo") : qsTr("%1 photos").arg(lv.num(p)));
        if (v) a.push(v === 1 ? qsTr("1 video") : qsTr("%1 videos").arg(lv.num(v)));
        return a.join(", ");
    }
    readonly property string emptyTitle: lv.lib.section === "trash" && lv.lib.trashFailed ? qsTr("Recently Deleted could not be read")
        : lv.lib.listFailed ? qsTr("The library could not be read") : lv.lib.viewFailed ? qsTr("The months could not be read") : lv.lib.query.length ? qsTr("Nothing matches “%1”").arg(lv.lib.query)
        : ({ all: qsTr("No pictures yet"), fav: qsTr("No favourites yet"), recent: qsTr("Nothing added lately"), videos: qsTr("No videos"),
             trash: qsTr("Recently Deleted is empty"), album: qsTr("This album is empty"), hidden: qsTr("Nothing is hidden"),
             dupes: qsTr("No duplicates"), screens: qsTr("No screenshots"), edited: qsTr("No edited pictures") })[lv.lib.section] || qsTr("Nothing here")
    readonly property string emptyText: lv.lib.viewFailed ? qsTr("The photo helper stopped with an error; the shell's log has its last words. Your pictures are as they were.")
        : lv.lib.query.length
        ? qsTr("Try a town (Lisbon), a country, a month (november), a year (2025), a weekday, a person's name, a file name, or a kind: video, favourite, panorama, screenshot.")
        : ({ all: qsTr("Pictures in %1 show up here by the day they were taken. Import from a folder, a camera or a phone, or drop pictures on this window.").arg(((lv.lib.counts.roots || [])[0] || "~/Pictures").replace(lv.lib.home, "~")),
             fav: qsTr("Press F (or the heart) on any picture to keep it here."),
             recent: qsTr("Pictures are listed here for 30 days after they are added."),
             videos: qsTr("Videos in the library folders are gathered here."),
             screens: qsTr("Screenshots in the library folders are gathered here."),
             hidden: qsTr("Pictures you hide are kept out of every other view and listed here."),
             dupes: qsTr("No two files in the library hold the same picture."),
             edited: qsTr("Copies you save in the editor are listed here."),
             album: qsTr("Drag pictures onto the album in the sidebar, or choose Add to album on any picture."),
             trash: qsTr("Pictures you delete wait here so you can put them back.") })[lv.lib.section] || ""

    AppSheet {
        id: nameSheet
        title: lv.nameMode === "person" ? qsTr("Rename this person") : lv.nameMode === "rename" ? qsTr("Rename the album") : (lv.namePaths.length ? qsTr("New album with %1").arg(lv.namePaths.length === 1 ? qsTr("1 picture") : qsTr("%1 pictures").arg(lv.namePaths.length)) : qsTr("New album"))
        password: true
        passwordLabel: lv.nameMode === "person" ? qsTr("Name") : qsTr("Album name")
        primaryText: lv.nameMode === "rename" || lv.nameMode === "person" ? qsTr("Rename") : qsTr("Make album")
        onPrimary: {
            var nm = String(nameSheet.value).trim();
            nameSheet.shown = false;
            if (!nm.length) return;
            if (lv.nameMode === "person" && lv.nameAlbum) lv.lib.personPref(lv.nameAlbum.id, "rename", nm);
            else if (lv.nameMode === "rename" && lv.nameAlbum) lv.lib.renameAlbum(lv.nameAlbum.id, nm);
            else lv.lib.newAlbum(nm, lv.namePaths, function (j) { if (lv.namePaths.length) lv.lib.clearSel(); });
        }
        onCancelled: nameSheet.shown = false
        onClosed: lv.focusGrid()
    }
    // the window's short message, over the library too (it used to show only on the picture)
    PhotosNotice {
        z: 40
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.s6
        text: lv.win ? lv.win.notice : ""
        canUndo: !!(lv.win && lv.win.noticeRun)
        onUndo: lv.win.runNoticeUndo()
        onHeld: lv.win.holdNotice()
    }
    AppSheet {
        id: trashSheet
        title: lv.trashAsk.length === 1 ? qsTr("Move this to Recently Deleted?") : qsTr("Move %1 items to Recently Deleted?").arg(lv.trashAsk.length)
        body: qsTr("They go to the Trash. You can put them back from Recently Deleted.")
        primaryText: qsTr("Move")
        onPrimary: { trashSheet.shown = false; lv.lib.trashPaths(lv.trashAsk); }
        onCancelled: trashSheet.shown = false
        onClosed: lv.focusGrid()
    }
    AppSheet {
        id: purgeSheet
        title: lv.purgeAsk.length === 1 ? qsTr("Delete this for good?") : qsTr("Delete %1 items for good?").arg(lv.purgeAsk.length)
        body: qsTr("This cannot be undone. The files are removed from the Trash and from this computer.")
        primaryText: qsTr("Delete permanently")
        primaryDanger: true
        onPrimary: { purgeSheet.shown = false; if (!lv.lib.trashFailed) lv.lib.purge(lv.purgeAsk); }
        onCancelled: purgeSheet.shown = false
        onClosed: lv.focusGrid()
        // Enter is the primary button of an AppSheet. Not of this one (T-0135): what it deletes can not come back. These keys
        // are asked before the sheet's own: Enter alone does nothing, Tab and the arrows go to the buttons, and there Enter
        // is that button's (the red one asks for its second press).
        Keys.forwardTo: [purgeKeys]
        onShownChanged: if (purgeSheet.shown) purgeKeys.buttons(true).forEach(function (b) { b.focus = false; })
        onActiveFocusChanged: if (!purgeSheet.activeFocus && purgeSheet.shown) Qt.callLater(purgeSheet.takeKeysBack)     // Tab past the last button
        Item {
            id: purgeKeys
            function buttons(all) {              // all: also while the sheet is still coming up
                var out = [];
                (function walk(o) {
                    for (var i = 0; i < o.children.length; i++) {
                        var c = o.children[i];
                        if (typeof c.press === "function") { if (all || (c.visible && c.enabled)) out.push(c); }
                        else walk(c);
                    }
                })(purgeSheet);
                return out;
            }
            function step(d) {
                var b = purgeKeys.buttons(), at = -1;
                for (var i = 0; i < b.length; i++) if (b[i].activeFocus) at = i;
                if (b.length) b[at < 0 ? (d > 0 ? 0 : b.length - 1) : (at + d + b.length) % b.length].forceActiveFocus();
            }
            Keys.onPressed: function (ev) {
                if (ev.key === Qt.Key_Tab || ev.key === Qt.Key_Right || ev.key === Qt.Key_Down) purgeKeys.step(1);
                else if (ev.key === Qt.Key_Backtab || ev.key === Qt.Key_Left || ev.key === Qt.Key_Up) purgeKeys.step(-1);
                else if (ev.key !== Qt.Key_Return && ev.key !== Qt.Key_Enter) return;
                ev.accepted = true;
            }
        }
    }
    AppSheet {
        id: delAlbumSheet
        title: lv.delAlbum ? qsTr("Delete the album “%1”?").arg(lv.delAlbum.name) : ""
        body: qsTr("Only the album goes. Its pictures stay in your library.")
        primaryText: qsTr("Delete album")
        primaryDanger: true
        onPrimary: { delAlbumSheet.shown = false; if (lv.delAlbum) lv.lib.deleteAlbum(lv.delAlbum.id, lv.delAlbum.name); }
        onCancelled: delAlbumSheet.shown = false
        onClosed: lv.focusGrid()
    }
}
