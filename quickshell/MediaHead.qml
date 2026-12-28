pragma ComponentBehavior: Bound
// MediaHead: the line at the top of every page of the Media app (T-0258): its name, large and thin, and what is in it; how
// it is sorted; play and shuffle all of it; the search; add music; more. On a page inside another the way back stands first.
import QtQuick
import "./appkit"
import "MediaLib.js" as ML

Item {
    id: head
    property var app
    readonly property var a: head.app
    readonly property string pg: head.a.page
    readonly property bool inner: head.pg === "detail" && !head.a.inside("folder")
    property alias field: search
    implicitHeight: 64

    readonly property string title: ({ songs: qsTr("Songs"), albums: qsTr("Albums"), artists: qsTr("Artists"), genres: qsTr("Genres"), playlists: qsTr("Playlists"),
                                       recent: qsTr("Recently added"), loved: qsTr("Liked"), history: qsTr("Recently played"), kept: qsTr("Kept from Tape"),
                                       queue: qsTr("Up Next"), radio: qsTr("Radio"), sources: qsTr("Folders & players"), care: qsTr("Library care"),
                                       sound: qsTr("Equalizer"), search: qsTr("Search"), home: head.greeting, detail: head.inner ? "" : ML.lastPart(head.a.detail.key) })[head.pg] || ""
    readonly property string greeting: {
        var h = new Date(head.a.nowTs * 1000).getHours();
        return h < 5 ? qsTr("Late night") : h < 12 ? qsTr("Good morning") : h < 18 ? qsTr("Good afternoon") : qsTr("Good evening");
    }
    function albums(n) { return ML.many(n, qsTr("1 album"), qsTr("%1 albums")); }
    function artists(n) { return ML.many(n, qsTr("1 artist"), qsTr("%1 artists")); }
    function songs(n) { return n === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(ML.count(n)); }
    readonly property string sub: {
        var l = head.a.lib;
        if (!head.a.loaded) return "";
        switch (head.pg) {
        case "detail": return head.inner ? "" : head.songs(head.a.pinCounts[head.a.detail.key] || 0);
        case "home": return l.trackCount > 0 && ((l.pending || 0) > 0 || head.a.enriching) ? qsTr("Reading song lengths…")
                          : !l.trackCount ? "" : [head.songs(l.trackCount), head.albums(l.albumCount), head.artists(l.artistCount), l.totalSec > 0 ? qsTr("%1 of music").arg(ML.fmtLong(l.totalSec)) : ""].filter(function (x) { return x.length > 0; }).join("  ·  ");
        case "songs": return head.songs(l.trackCount || 0) + (l.totalSec > 0 ? "  ·  " + ML.fmtLong(l.totalSec) : "");
        case "albums": return head.albums(l.albumCount);
        case "artists": return head.artists(l.artistCount);
        case "genres": return ML.many(l.genreCount, qsTr("1 genre"), qsTr("%1 genres"));
        case "recent": return head.songs(head.a.recentRows.length);
        case "loved": return head.bare ? "" : head.songs(head.a.lovedRows.length);
        case "kept": return head.songs(head.a.keptRows.length);
        case "history": return head.bare ? "" : head.songs(head.a.historyRows.length);
        case "radio": return ML.many((l.radio || []).length, qsTr("1 station"), qsTr("%1 stations"));
        case "sources": case "care": return head.a.loaded && l.away !== true ? head.songs(l.trackCount || 0) : "";
        case "queue": return head.a.upNext.length ? head.a.comingWords : "";
        case "now": return head.a.playingFrom.length && head.a.viaIpc ? qsTr("Playing from %1").arg(head.a.playingFrom) : "";
        }
        return "";
    }
    readonly property var sorts: head.pg === "songs" ? [{ value: "title", label: qsTr("A–Z") }, { value: "artist", label: qsTr("Artist") }, { value: "album", label: qsTr("Album") }, { value: "added", label: qsTr("Recent") }, { value: "plays", label: qsTr("Plays") }]
        : head.pg === "albums" ? [{ value: "title", label: qsTr("A–Z") }, { value: "artist", label: qsTr("Artist") }, { value: "year", label: qsTr("Year") }, { value: "added", label: qsTr("Recent") }, { value: "plays", label: qsTr("Plays") }]
        : head.pg === "artists" ? [{ value: "name", label: qsTr("A–Z") }, { value: "count", label: qsTr("Songs") }, { value: "added", label: qsTr("Recent") }, { value: "plays", label: qsTr("Plays") }]
        : head.pg === "now" ? [{ value: "cover", label: qsTr("Cover") }, { value: "vinyl", label: qsTr("Vinyl") }] : []
    readonly property var sorted: head.pg === "songs" ? head.a.songsSort : head.pg === "albums" ? head.a.albumsSort : head.pg === "artists" ? head.a.artistsSort : head.a.nowLook
    function sortBy(v) {
        if (head.pg === "songs") head.a.setSongsSort(v);
        else if (head.pg === "albums") { head.a.albumsSort = v; SettingsStore.setValue("app_media_albums_sort", v); }
        else if (head.pg === "artists") { head.a.artistsSort = v; SettingsStore.setValue("app_media_artists_sort", v); }
        else head.a.setNowLook(v);
    }
    readonly property bool playable: ["songs", "albums", "artists", "genres", "recent", "loved", "kept", "history"].indexOf(head.pg) >= 0 && head.a.tracks.length > 0 && !head.bare || head.a.wallable && !head.bare
    readonly property bool bare: (({ recent: head.a.recentRows, loved: head.a.lovedRows, kept: head.a.keptRows, history: head.a.historyRows })[head.pg] || [0]).length === 0      // nothing in it: nothing to play or to sort

    Row {
        id: begin
        x: 26
        height: parent.height
        spacing: Theme.s5
        MediaKey {
            visible: head.inner
            anchors.verticalCenter: parent.verticalCenter
            icon: "chevl"; word: qsTr("Back"); below: true; kbd: "Alt+←"; tip: qsTr("Back")
            onTapped: head.a.back()
        }
        Text {
            id: name
            visible: text.length > 0
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: head.title
            color: Theme.swaW
            font.family: Theme.fUiTitle; font.weight: Font.Light; font.letterSpacing: -0.8
            font.pixelSize: Math.round(Theme.tDisplay * (head.width >= 1400 ? 1.42 : 1.14))
            renderType: Theme.textCrisp
            Accessible.role: Accessible.Heading
        }
        Text {
            id: subT
            visible: text.length > 0 && room > 60
            y: name.visible ? name.y + name.baselineOffset - baselineOffset : Math.round((parent.height - height) / 2)
            // no room for all of it: the first figure, whole, not a line that breaks off
            readonly property real room: (pick.visible ? pick.x : end.x) - begin.x - x - Theme.s7
            width: Math.max(0, Math.min(implicitWidth, room))
            textFormat: Text.PlainText
            text: whole.advanceWidth <= room ? head.sub : head.sub.split("  ·  ")[0]
            TextMetrics { id: whole; font: subT.font; text: head.sub }
            color: Theme.swaT1
            font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody + 1
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
    }
    // no room for all the orders between the name and the keys: the one that is set, and the others in its menu
    readonly property bool tight: head.pg !== "now" && end.x - (begin.x + name.x + name.width) < all.implicitWidth + 2 * Theme.s6
    MediaPills { id: all; visible: false; options: head.sorts; value: head.sorted }          // only measured
    MediaPills {
        id: pick
        visible: head.sorts.length > 0 && (head.pg === "now" && !!head.a.curTrack || head.a.tracks.length > 0)
        anchors.verticalCenter: parent.verticalCenter
        // in the middle where there is room, else against what follows
        x: head.pg === "now" ? Math.round((head.a.nowMid || head.width / 2) - width / 2)
           : Math.min(end.x - width - Theme.s6, Math.max(begin.x + name.x + name.width + Theme.s6, Math.round((head.width - width) / 2)))
        options: head.tight ? head.sorts.filter(function (o) { return o.value === head.sorted; }) : head.sorts
        value: head.sorted
        mark: head.pg === "songs" && head.a.songsDesc !== head.a.sortStartsDown(head.a.songsSort) ? "↑" : ""
        onSelected: function (v) {
            if (!head.tight) { head.sortBy(v); return; }
            var g = pick.mapToItem(null, 0, pick.height);
            head.a.menuAt(g.x, g.y, qsTr("Sort by"), head.sorts.map(function (o) { return { label: o.label, check: o.value === head.sorted, action: function () { head.sortBy(o.value); } }; }));
        }
    }
    Row {
        id: end
        x: parent.width - width - 22
        height: parent.height
        spacing: Theme.s2
        MediaKey { visible: head.playable; anchors.verticalCenter: parent.verticalCenter; glyph: "play"; below: true; tip: qsTr("Play all"); onTapped: head.a.playPage(false) }
        MediaKey { visible: head.playable; anchors.verticalCenter: parent.verticalCenter; glyph: "shuffle"; below: true; tip: qsTr("Shuffle all"); onTapped: head.a.playPage(true) }
        MediaKey {
            visible: head.a.wallable && !head.bare
            anchors.verticalCenter: parent.verticalCenter
            icon: head.a.songsAsList ? "grid" : "list"; below: true
            tip: head.a.songsAsList ? qsTr("Show covers") : qsTr("Show as a list")
            onTapped: head.a.setSongsAsList(!head.a.songsAsList)
        }
        Item { width: Theme.s4; height: 1 }
        SetField {
            id: search
            anchors.verticalCenter: parent.verticalCenter
            width: head.width >= 1400 ? 300 : 210
            placeholder: qsTr("Search")
            FieldMenu { target: search.inputItem }
            onEdited: function (t) { head.a.setQuery(t); }
            onEditingChanged: if (editing) head.a.finder.soon()
            onAccepted: head.a.playBest()
            Keys.onEscapePressed: { search.text = ""; head.a.setQuery(""); head.a.takeKeys(); }
        }
        Item { width: Theme.s4; height: 1 }
        MediaKey { id: add; tipEnd: true; anchors.verticalCenter: parent.verticalCenter; icon: "plus"; below: true; tip: qsTr("Add music, a stream, a playlist"); onTapped: { var g = add.mapToItem(null, 0, add.height); head.a.addMenu(g.x, g.y); } }
        MediaKey { id: more; tipEnd: true; anchors.verticalCenter: parent.verticalCenter; glyph: "more"; below: true; tip: qsTr("More"); onTapped: { var g = more.mapToItem(null, 0, more.height); head.a.moreMenu(g.x, g.y); } }
    }
}
