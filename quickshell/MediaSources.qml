pragma ComponentBehavior: Bound
// MediaSources — Radio, Folders & players, Library care (app/media 2026-11-30).
//   Radio      internet stations you save (http/https streams); play, remove,
//              or play any address once. Nothing is looked up online for you.
//   Sources    the folders the library is built from (add, remove, rescan),
//              and every OTHER player on this computer (MPRIS: browsers,
//              Spotify, VLC…) with its own transport, which is the
//              "multi-source" half of the app.
//   Care       what the library holds and what needs attention: formats,
//              size, duplicates, songs without art / tags / length.
import Quickshell
import Quickshell.Services.Mpris
import QtQuick
import QtQuick.Layouts
import "MediaLib.js" as ML

Item {
    id: src
    property var app
    readonly property var a: src.app
    readonly property string pg: src.a.page

    component Card: Item {
        id: card
        property string title: ""
        property string note: ""
        // what stands there instead when the words do not fit (a small window, or a large size of text)
        property string brief: ""
        property string noteBrief: ""
        TextMetrics { id: titleM; font.family: Theme.swaNum; font.pixelSize: Theme.tLabel; font.letterSpacing: Theme.trackLabel; font.weight: Font.DemiBold; font.capitalization: Font.AllUppercase; text: card.title }
        TextMetrics { id: noteM; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; text: card.note }
        readonly property string shownTitle: card.brief.length && titleM.advanceWidth + 2 > card.width - 2 * cardFrame.lead ? card.brief : card.title
        readonly property string shownNote: card.noteBrief.length && noteM.advanceWidth + 2 > cardFrame.noteRoom ? card.noteBrief : card.note
        default property alias body: cardCol.data
        readonly property int head: cardFrame.on ? cardFrame.inset + Theme.s4 : Theme.s5
        implicitHeight: cardCol.implicitHeight + card.head + Theme.s5
        BoardFrame { id: cardFrame; anchors.fill: parent; pool: false; title: card.shownTitle; note: card.shownNote }          // T-0218
        SwaSlab { visible: !cardFrame.on; anchors.fill: parent; cornerRadius: Theme.r3; level: 1; floorOn: true; ground: Theme.swaElevated }
        ColumnLayout {
            id: cardCol
            x: Theme.s5; y: card.head
            width: card.width - 2 * Theme.s5
            height: card.height - card.head - Theme.s5
            spacing: Theme.s3
            RowLayout {
                Layout.fillWidth: true
                visible: card.title.length > 0 && !cardFrame.on
                AppCap { label: card.title }
                Item { Layout.fillWidth: true }
                Text { visible: card.note.length > 0; textFormat: Text.PlainText; text: card.note; color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
            }
        }
    }
    // ══ RADIO ═══════════════════════════════════════════════════════════════
    ColumnLayout {
        anchors.fill: parent
        visible: src.pg === "radio"
        spacing: Theme.s5
        Row {
            spacing: Theme.s4
            AppGhost { compact: true; icon: "plus"; mark: qsTr("Add a station"); onTapped: src.a.sheetsRef().askStation(false) }
            AppGhost { compact: true; icon: "broadcast"; mark: qsTr("Play an address…"); onTapped: src.a.sheetsRef().askStation(true) }
        }
        ListView {
            id: stations
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: Theme.s2
            model: src.a.lib.radio || []
            delegate: Item {
                id: st
                required property var modelData
                required property int index
                width: stations.width
                height: 60
                readonly property bool on: src.a.curPath === st.modelData.url
                SwaSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 1; ground: Theme.swaElevated }
                HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: stHov.hovered }
                Rectangle { property color swaInk: st.on ? Theme.swaFill(Theme.swaWeave, 0.35) : Theme.swaFill(Theme.swaIcePrime, 0.18); SwaPool {}
                    x: Theme.s4; anchors.verticalCenter: parent.verticalCenter
                    width: 40; height: 40; radius: 20
                    color: Theme.mxBleed ? "transparent" : st.on ? Theme.soften(Theme.swaWeave, 0.35) : Theme.soften(Theme.swaIcePrime, 0.18)
                    SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: "broadcast"; size: 18; color: st.on ? Theme.swaWeaveGlow : Theme.swaTealInk }
                }
                Column {
                    x: Theme.s4 + 40 + Theme.s4
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - 200
                    Text { width: parent.width; textFormat: Text.PlainText; text: st.modelData.name; color: st.on ? Theme.swaTealInk : Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody + 1; font.weight: Font.DemiBold; elide: Text.ElideRight; renderType: Theme.textCrisp }
                    Text { width: parent.width; textFormat: Text.PlainText; text: (st.modelData.genre ? st.modelData.genre + "  ·  " : "") + st.modelData.url + (st.on && src.a.ipc.title ? "  ·  ♪ " + src.a.ipc.title : "")
                           color: Theme.swaTextSoft; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; elide: Text.ElideRight; renderType: Theme.textCrisp }
                }
                Row {
                    anchors.right: parent.right; anchors.rightMargin: Theme.s4
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.s3
                    AppGhost { compact: true; icon: st.on && src.a.isPlaying ? "pause" : "play"; mark: st.on && src.a.isPlaying ? qsTr("Pause") : qsTr("Play")
                               onTapped: st.on ? src.a.toggle() : src.a.playPaths([st.modelData.url], 0, false, st.modelData.name) }
                    AppGhost { compact: true; icon: "x"; onTapped: src.a.removeStation(st.modelData) }
                }
                HoverHandler { id: stHov }
                TapHandler { onDoubleTapped: src.a.playPaths([st.modelData.url], 0, false, st.modelData.name) }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: function (ep) {
                        var g = st.mapToItem(null, ep.position.x, ep.position.y);
                        src.a.menuAt(g.x, g.y, st.modelData.name, [
                            { label: qsTr("Play"), icon: "play", action: function () { src.a.playPaths([st.modelData.url], 0, false, st.modelData.name); } },
                            { label: qsTr("Add to Up Next"), icon: "list", action: function () { src.a.addToQueue([st.modelData.url]); } },
                            { label: qsTr("Copy address"), icon: "copy", action: function () { src.a.copyText(st.modelData.url); } },
                            { separator: true },
                            { label: qsTr("Remove station"), icon: "trash", danger: true, confirm: false, action: function () { src.a.removeStation(st.modelData); } }
                        ]);
                    }
                }
            }
            // The starter stations (media-io.py STARTER_STATIONS) are paid for by the people who listen: say so, and where.
            footer: Text {
                readonly property bool starters: (src.a.lib.radio || []).some(function (r) { return /\b(radioparadise\.com|wfmu\.org)\//.test(String(r.url)); })
                visible: starters
                width: stations.width
                height: starters ? implicitHeight : 0
                topPadding: Theme.s4
                text: qsTr("Radio Paradise and WFMU carry no adverts and are paid for by their listeners. If you enjoy them, you can support them at radioparadise.com and wfmu.org.")
                textFormat: Text.PlainText; wrapMode: Text.WordWrap
                color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
            }
            Column {
                visible: stations.count === 0
                anchors.centerIn: parent
                width: Math.min(parent.width, 460)
                spacing: Theme.s4
                SetGlyph { plain: Theme.mxBleed; mx: Theme.mx; anchors.horizontalCenter: parent.horizontalCenter; name: "broadcast"; size: 40; color: Theme.soften(Theme.swaIcePrime, 0.7) }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: qsTr("No stations yet"); color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                Text {
                    width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                    text: qsTr("Add any internet radio stream by its address (http:// or https://, .pls and .m3u links work too). Media only connects when you press play.")
                    color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp
                }
            }
        }
    }

    // ══ FOLDERS & PLAYERS ═══════════════════════════════════════════════════
    ColumnLayout {
        id: places
        anchors.fill: parent
        visible: src.pg === "sources"
        spacing: Theme.s5
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: Math.min(places.height * 0.46, Math.max(foldersCard.implicitHeight, 96 + 66 * Math.max(1, MediaSource.players.length)))
            spacing: Theme.s6
            Card {
                id: foldersCard
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: qsTr("Library folders")
                note: src.a.looking ? src.a.lookWords : src.a.loading ? qsTr("Scanning…") : (src.a.enriching ? qsTr("Reading song lengths…") : src.a.loadTried && !src.a.loaded ? qsTr("Could not be read") : src.a.lib.away === true ? qsTr("Not found") : ML.many(src.a.lib.trackCount || 0, qsTr("1 song"), qsTr("%1 songs")))
                noteBrief: src.a.looking || src.a.loading || src.a.enriching ? qsTr("Reading…") : ""
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Media builds the library from these folders and their subfolders. Removing a folder only stops Media listing it; no file is touched.")
                    color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                }
                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: contentHeight
                    Layout.maximumHeight: contentHeight
                    Layout.minimumHeight: Math.min(52, contentHeight)
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: src.a.lib.folderCfg || []
                    delegate: Item {
                        id: fo
                        required property string modelData
                        width: ListView.view.width
                        height: 52
                        readonly property int songs: {
                            var n = 0, t = src.a.tracks, pre = fo.modelData.replace(/\/$/, "") + "/";
                            for (var i = 0; i < t.length; i++) if (t[i].path.indexOf(pre) === 0) n++;
                            return n;
                        }
                        readonly property bool exists: (src.a.lib.folders || []).indexOf(fo.modelData) >= 0
                        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: foHov.hovered }
                        SetGlyph { mx: Theme.mx; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: "folder"; size: 18; color: fo.exists ? Theme.swaTealInk : Theme.swaDangerMi }
                        Column {
                            x: Theme.s3 + 30
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x - foKeys.width - 2 * Theme.s3
                            Text { width: parent.width; textFormat: Text.PlainText; text: fo.modelData; color: Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; elide: Text.ElideMiddle; renderType: Theme.textCrisp }
                            Text { textFormat: Text.PlainText; text: fo.exists ? ML.many(fo.songs, qsTr("1 song"), qsTr("%1 songs")) : qsTr("Not found — unplugged drive or moved folder"); color: fo.exists ? Theme.swaTextSoft : Theme.swaDangerMi; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                        }
                        Row {
                            id: foKeys
                            anchors.right: parent.right; anchors.rightMargin: Theme.s3
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.s2
                            AppGhost { compact: true; icon: "folder"; mark: qsTr("Open"); onTapped: Quickshell.execDetached(["xdg-open", fo.modelData]) }
                            AppGhost { compact: true; icon: "x"; visible: (src.a.lib.folderCfg || []).length > 1 || fo.modelData !== src.a.lib.ownFolder; onTapped: src.a.removeFolder(fo.modelData) }
                        }
                        HoverHandler { id: foHov }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    AppGhost { compact: true; icon: "plus"; mark: qsTr("Add a folder…"); onTapped: src.a.addLibraryFolder() }
                    AppGhost { compact: true; icon: "refresh"; mark: qsTr("Rescan"); onTapped: src.a.rescan() }
                    AppGhost { compact: true; icon: "restart"; mark: qsTr("Only %1").arg(ML.lastPart(src.a.lib.ownFolder || "Music")); visible: (src.a.lib.folderCfg || []).length > 1; onTapped: src.a.run(["folders", "reset"], function () { src.a.look(); }) }
                }
                Item { Layout.fillHeight: true }
            }
            Card {
                Layout.preferredWidth: Math.round(Math.min(420 * src.a.ui, places.width * 0.42))
                Layout.maximumWidth: Layout.preferredWidth
                Layout.fillHeight: true
                title: qsTr("Players on this computer")
                brief: qsTr("Players")
                note: width < 340 ? String(MediaSource.players.length) : qsTr("%1 found").arg(MediaSource.players.length)
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Anything that plays audio and speaks MPRIS: browsers, Spotify, VLC… The bar, the lock screen and the deck below control whichever is playing.")
                    color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                }
                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: Theme.s2
                    model: MediaSource.players
                    delegate: Item {
                        id: pl
                        required property var modelData
                        width: ListView.view.width
                        height: 64
                        readonly property var p: pl.modelData
                        readonly property bool ours: pl.p && pl.p.identity === "Media"
                        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: plHov.hovered }
                        Image {
                            id: plArt
                            x: Theme.s2; anchors.verticalCenter: parent.verticalCenter
                            width: 44; height: 44
                            source: pl.p && pl.p.trackArtUrl ? pl.p.trackArtUrl : ""
                            fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize: Qt.size(88, 88)
                            Rectangle { property color swaInk: Theme.swaFill(Theme.swaIcePrime, 0.15); SwaPool {} anchors.fill: parent; visible: plArt.status !== Image.Ready; radius: Theme.r1; color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaIcePrime, 0.15)
                                        SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: "music"; size: 18; color: Theme.swaTextSoft } }
                        }
                        Column {
                            x: Theme.s2 + 44 + Theme.s4
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x - 120
                            Text { width: parent.width; textFormat: Text.PlainText; text: (pl.p ? (pl.p.identity || pl.p.dbusName) : "") + (pl.ours ? qsTr(" (this app)") : ""); color: pl.p && pl.p.isPlaying ? Theme.swaTealInk : Theme.swaTextValue
                                   font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; elide: Text.ElideRight; renderType: Theme.textCrisp }
                            Text { width: parent.width; textFormat: Text.PlainText; text: pl.p ? ([pl.p.trackTitle, pl.p.trackArtist].filter(function (x) { return !!x; }).join(" — ").substring(0, 512) || qsTr("No track details")) : ""
                                   color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; elide: Text.ElideRight; renderType: Theme.textCrisp }
                        }
                        Row {
                            anchors.right: parent.right; anchors.rightMargin: Theme.s2
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 0
                            Repeater {
                                model: ["prev", pl.p && pl.p.isPlaying ? "pause" : "play", "next"]
                                delegate: Item {
                                    id: pb
                                    required property string modelData
                                    width: 34; height: 34
                                    MediaGlyph { anchors.centerIn: parent; name: pb.modelData; size: 15; color: pbHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft }
                                    HoverHandler { id: pbHov; cursorShape: Qt.PointingHandCursor }
                                    TapHandler {
                                        onTapped: {
                                            var p = pl.p;
                                            Qt.callLater(function () {
                                                try {
                                                    if (pb.modelData === "prev") p.previous();
                                                    else if (pb.modelData === "next") p.next();
                                                    else p.togglePlaying();
                                                } catch (e) { }
                                            });
                                        }
                                    }
                                }
                            }
                        }
                        HoverHandler { id: plHov }
                        TapHandler { onDoubleTapped: { try { if (pl.p.canRaise) pl.p.raise(); } catch (e) { } } }
                    }
                    Text {
                        visible: MediaSource.players.length === 0
                        anchors.centerIn: parent
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                        text: qsTr("No other player is running right now.")
                        color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp
                    }
                }
            }
        }
        CareBox { Layout.fillWidth: true; Layout.fillHeight: true; Layout.topMargin: Theme.s3 }
    }

    // ══ LIBRARY CARE ════════════════════════════════════════════════════════
    // the figures, the kinds of file and what could use a look: a page of its own, and the lower half of Folders & players
    component CareBox: ColumnLayout {
        id: careBox
        spacing: Theme.s5
        // counted from the songs as the window lists them, so that a figure and the list under it are the same songs
        readonly property bool failed: src.a.loadTried && !src.a.loaded
        readonly property bool away: src.a.loaded && src.a.lib.away === true         // the folder is not there: nobody can say what is in it
        readonly property bool known: !careBox.away && src.a.loaded && src.a.care.total !== undefined       // the helper answered: before that a figure would be made up
        readonly property var bare: careBox.visible ? src.a.tracks.filter(function (t) { return !t.art; }) : []
        readonly property var untold: careBox.visible ? src.a.tracks.filter(function (t) { return !(t.artist && t.album); }) : []
        GridLayout {
            Layout.fillWidth: true
            columns: 4
            rowSpacing: Theme.s3; columnSpacing: Theme.s3
            Repeater {
                model: [
                    { k: qsTr("Songs"), v: careBox.known ? String(src.a.care.total || 0) : "–", warn: false },
                    { k: qsTr("On disk"), v: careBox.known ? ML.bytes(src.a.care.bytes || 0) : "–", warn: false },
                    { k: qsTr("Duplicate titles"), v: careBox.known ? String(src.a.care.dupGroups || 0) : "–", warn: (src.a.care.dupGroups || 0) > 0 },
                    { k: qsTr("Missing files"), v: careBox.known ? String(src.a.care.missingCount || 0) : "–", warn: (src.a.care.missingCount || 0) > 0 },
                    { k: qsTr("Without cover art"), v: src.a.loaded && !careBox.away ? String(careBox.bare.length) : "–", warn: careBox.bare.length > 0 },
                    { k: qsTr("Missing artist or album"), v: src.a.loaded && !careBox.away ? String(careBox.untold.length) : "–", warn: careBox.untold.length > 0 },
                    { k: qsTr("Length unknown"), v: careBox.known ? String(src.a.care.noLength || 0) : "–", warn: (src.a.care.noLength || 0) > 0 }
                ].concat((src.a.care.kept || 0) > 0 ? [{ k: qsTr("Kept from Tape"), v: careBox.known ? String(src.a.care.kept) : "–", warn: false }] : [])      // songs of an older tool: only who has some
                delegate: Item {
                    id: tile
                    required property var modelData
                    required property int index
                    Layout.columnSpan: tile.index === 6 && !((src.a.care.kept || 0) > 0) ? 2 : 1          // seven of them fill two rows of four
                    Layout.fillWidth: true
                    Layout.preferredWidth: Layout.columnSpan
                    Layout.preferredHeight: 64
                    SwaSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 1; ground: Theme.swaElevated }
                    Column {
                        anchors.left: parent.left; anchors.leftMargin: Theme.s4
                        anchors.right: parent.right; anchors.rightMargin: Theme.s4
                        anchors.verticalCenter: parent.verticalCenter
                        Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: tile.modelData.k; color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; font.capitalization: Font.AllUppercase; font.letterSpacing: 1; renderType: Theme.textCrisp }
                        Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: tile.modelData.v; color: tile.modelData.warn ? Theme.swaWeaveGlow : Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tTitle; font.weight: Theme.swaHeroW(Font.DemiBold); renderType: Theme.textCrisp }
                    }
                }
            }
        }
        // formats as one bar
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 40
            visible: careBox.height >= 420 && keys.length > 0
            readonly property var fm: src.a.care.formats || ({})
            readonly property var keys: Object.keys(fm)
            readonly property int total: Math.max(1, src.a.care.total || 0)
            Row {
                id: fmBar
                width: parent.width; height: 10
                Repeater {
                    model: parent.parent.keys
                    Rectangle {
                        required property string modelData
                        required property int index
                        height: 10
                        width: fmBar.width * (parent.parent.fm[modelData] || 0) / parent.parent.total
                        color: [Theme.swaTealInk, Theme.swaPlumFill, Theme.swaWeave, Theme.swaIcePrime, Theme.swaTextSoft][index % 5]
                    }
                }
            }
            Row {
                y: 18
                spacing: Theme.s5
                Repeater {
                    model: parent.parent.keys
                    Text {
                        required property string modelData
                        required property int index
                        textFormat: Text.PlainText
                        text: "■ " + String(modelData).toUpperCase() + "  " + (parent.parent.fm[modelData] || 0)
                        color: [Theme.swaTealInk, Theme.swaPlumFill, Theme.swaWeave, Theme.swaIcePrime, Theme.swaTextSoft][index % 5]
                        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
                    }
                }
            }
        }
        // what needs a look, each row one click from fixing it (Get info)
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s5
            Repeater {
                model: [
                    { cap: qsTr("Possible duplicates"), kind: "dups", none: qsTr("No duplicate titles.") },
                    { cap: qsTr("Without cover art"), kind: "noart", none: qsTr("Every song has a cover.") },
                    { cap: qsTr("Missing artist or album"), kind: "untagged", none: qsTr("Every song is tagged.") }
                ]
                delegate: ColumnLayout {
                    id: col
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    spacing: Theme.s2
                    readonly property var rows: col.modelData.kind === "dups" ? (src.a.care.dups || [])
                        : (col.modelData.kind === "noart" ? careBox.bare : careBox.untold).slice(0, 200)
                    AppCap { Layout.fillWidth: true; label: col.modelData.cap }
                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        model: col.rows
                        delegate: Item {
                            id: cr
                            required property var modelData
                            width: ListView.view.width
                            height: 40
                            readonly property bool dup: col.modelData.kind === "dups"
                            HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: crHov.hovered }
                            Column {
                                x: Theme.s3; anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 2 * Theme.s3
                                Text { width: parent.width; textFormat: Text.PlainText; text: cr.modelData.title + (cr.dup ? "  ×" + cr.modelData.n : ""); color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; elide: Text.ElideRight; renderType: Theme.textCrisp }
                                Text { width: parent.width; textFormat: Text.PlainText; text: cr.dup ? (cr.modelData.artist || "") : (cr.modelData.path || ""); color: Theme.swaTextLabel; font.family: cr.dup ? Theme.fUi : Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; elide: Text.ElideMiddle; renderType: Theme.textCrisp }
                            }
                            HoverHandler { id: crHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                onTapped: cr.dup ? src.a.showPaths(cr.modelData.paths || [], cr.modelData.title) : src.a.sheetsRef().showInfo(cr.modelData.path)
                            }
                        }
                        Text {
                            visible: col.rows.length === 0
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: careBox.failed ? qsTr("Could not be read") : careBox.away ? qsTr("Your music folder is not there") : src.a.tracks.length ? col.modelData.none : qsTr("No songs yet")
                            color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp
                        }
                    }
                }
            }
        }
    }
    ColumnLayout {
        anchors.fill: parent
        visible: src.pg === "care"
        spacing: Theme.s5
        AppGhost { compact: true; icon: "refresh"; mark: qsTr("Check again"); onTapped: { src.a.look(); src.a.refreshCare(); } }
        CareBox { Layout.fillWidth: true; Layout.fillHeight: true }
    }
}
