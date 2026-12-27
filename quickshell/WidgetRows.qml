import QtQuick

// The rows of the right-click menu of a piece in the new widget styles (the host draws the menu): the same as Classic's (WidgetColumn.qml menuFor), so a
// widget offers the same things whatever style it wears. `pile` is the column (WidgetPile.qml).
QtObject {
    id: m
    property var pile: null
    readonly property var apps: ({ clock: qsTr("Clock"), vitals: qsTr("System Monitor"), sticky: qsTr("Notes"), calendar: qsTr("Calendar"), weather: qsTr("Weather"), nowplaying: qsTr("Media"), photos: qsTr("Photos") })
    readonly property var glyphs: ({ clock: "clock", vitals: "chip", sticky: "note", calendar: "cal", weather: "cloud", nowplaying: "music", photos: "image" })
    readonly property var copies: ({ clock: qsTr("Copy time"), vitals: qsTr("Copy readings"), sticky: qsTr("Copy note"), calendar: qsTr("Copy date"), weather: qsTr("Copy weather"), nowplaying: qsTr("Copy track") })
    readonly property var titles: ({ clock: qsTr("Clock"), vitals: qsTr("Vitals"), sticky: qsTr("Sticky"), calendar: qsTr("Calendar"), weather: qsTr("Weather"), nowplaying: qsTr("Now playing"), photos: qsTr("Photos") })
    function sizeMenu(slug) {
        var cur = m.pile.sz(slug), names = [qsTr("Small"), qsTr("Medium"), qsTr("Large")], items = [];
        for (var k = 0; k < 3; k++) items.push({ label: names[k], icon: k === cur ? "check" : "", action: (function (n) { return function () { m.pile.call("setSize", slug, n); }; })(k) });
        return { label: qsTr("Size: %1").arg(names[cur]), icon: "layers", items: items };
    }
    function forPiece(slug) {
        var c = m.pile, e = [], i;
        e.push({ label: qsTr("Open %1").arg(m.apps[slug] || slug), icon: m.glyphs[slug] || "apps", action: function () { c.open(slug); } });
        var copy = c.call("copyFor", slug);
        if (copy !== undefined && copy !== null && String(copy) !== "")
            e.push({ label: m.copies[slug] || qsTr("Copy"), icon: "clip", action: function () { c.call("copyText", String(c.call("copyFor", slug))); } });
        if (c.call("canRefresh", slug) === true) e.push({ label: qsTr("Refresh"), icon: "refresh", action: function () { c.call("refresh", slug); } });
        if (slug === "weather") {
            var wv = c.h("wxView", null), cities = wv && wv.cities ? wv.cities : [];
            for (i = 0; i < cities.length; i++)
                if (!cities[i].sel) e.push({ label: qsTr("Show %1").arg(cities[i].name), icon: "cloud", action: (function (k) { return function () { c.call("wxPick", k); }; })(cities[i].key) });
        }
        if (slug === "sticky") {
            var pages = c.h("notePages", []), page = c.h("notePage", 0);
            for (i = 0; i < pages.length; i++)
                if (i !== page) e.push({ label: qsTr("Show %1").arg(pages[i].name), icon: "note", action: (function (k) { return function () { c.call("noteSelect", k); }; })(i) });
            e.push({ label: qsTr("Save now"), icon: "disk", hint: "Ctrl+S", action: function () { var f = c.faceFor("sticky"); if (f && f.note) f.note.save(); else c.call("noteSaveNow"); } });
            e.push({ label: qsTr("Put this note on the desktop"), icon: "share", action: function () { c.call("noteTearOff", c.h("notePage", 0)); } });
            if (c.h("noteDoneCount", 0) > 0) e.push({ label: qsTr("Clear %1 done").arg(c.h("noteDoneCount", 0)), icon: "check", danger: true, action: function () { c.call("noteClearDone"); } });
        }
        if (slug === "calendar" && c.h("calSelDay", -1) > 0) e.push({ label: qsTr("Back to today"), icon: "clock", action: function () { c.call("calBackToToday"); } });
        if (slug === "nowplaying" && c.h("mpCanToggle", false))
            e.push({ label: c.h("mpPlaying", false) ? qsTr("Pause") : qsTr("Play"), icon: c.h("mpPlaying", false) ? "pause" : "play", action: function () { c.call("mpToggle"); } });
        e.push({ separator: true });
        e.push(m.sizeMenu(slug));
        var s = c.shownNow(), at = s.indexOf(slug), moves = [];
        if (at > 0) moves.push({ label: qsTr("Move up"), icon: "up", action: function () { c.moveBy(slug, -1); } });
        if (at >= 0 && at < s.length - 1) moves.push({ label: qsTr("Move down"), icon: "down", action: function () { c.moveBy(slug, 1); } });
        if (c.h("orderCustom", false)) moves.push({ label: qsTr("Reset order"), icon: "list", danger: true, action: function () { c.call("resetOrder"); } });
        if (moves.length > 0) { e.push({ separator: true, label: qsTr("Order") }); e = e.concat(moves); }
        e.push({ separator: true });
        e.push({ label: qsTr("Add widgets..."), icon: "plus", action: function () { c.call("openGallery"); } });
        e.push({ label: qsTr("Hide this widget"), icon: "eye", action: function () { c.call("hide", slug); } });
        e.push({ label: qsTr("Widget settings"), icon: "gear", action: function () { c.call("openSettings"); } });
        return e;
    }
    // one line of the note
    function forLine(r) {
        var c = m.pile, e = [], pages = c.h("notePages", []), page = c.h("notePage", 0), others = [];
        e.push({ label: qsTr("Edit"), icon: "pen", action: function () { var f = c.faceFor("sticky"); if (f && f.note) f.note.startEdit(r.idx, -1); } });
        if (!r.head) {
            if (r.task) e.push({ label: r.done ? qsTr("Mark not done") : qsTr("Mark done"), icon: "check", action: function () { c.call("noteToggle", r.idx); } });
            e.push({ label: r.pin ? qsTr("Unpin") : qsTr("Pin to top"), icon: "star", action: function () { c.call("notePin", r.idx); } });
            e.push({ label: qsTr("Due"), icon: "cal", items: [{ label: qsTr("Today"), action: function () { c.call("noteDueTo", r.idx, "today"); } }, { label: qsTr("Tomorrow"), action: function () { c.call("noteDueTo", r.idx, "tomorrow"); } },
                { label: qsTr("In a week"), action: function () { c.call("noteDueTo", r.idx, "week"); } }, { label: qsTr("No due day"), action: function () { c.call("noteDueTo", r.idx, ""); } }] });
            e.push({ label: r.task ? qsTr("Make it a plain line") : qsTr("Make it a to-do"), icon: "list", action: function () { c.call("noteTask", r.idx, !r.task); } });
        }
        if (r.canUp) e.push({ label: qsTr("Move up"), icon: "up", action: function () { c.call("noteShift", r.idx, -1); } });
        if (r.canDown) e.push({ label: qsTr("Move down"), icon: "down", action: function () { c.call("noteShift", r.idx, 1); } });
        for (var p = 0; p < pages.length; p++) if (p !== page) others.push({ label: String(pages[p].name), action: (function (q) { return function () { c.call("noteMoveTo", r.idx, q); }; })(p) });
        if (others.length) e.push({ label: qsTr("Move to"), icon: "note", items: others });
        e.push({ separator: true });
        e.push({ label: qsTr("Remove"), icon: "x", danger: true, action: function () { c.call("noteRemove", r.idx); } });
        return e;
    }
}
