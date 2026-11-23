// Nyxus Media -- standalone host.
//
// The shell runs this same UI inside Quickshell. This binary exists to keep
// that stack honest: MediaArt and MediaViz are symlinked straight out of
// quickshell/, so if either ever grows a dependency on the shell runtime this
// app stops working and the "portable Qt" claim is caught the moment it stops
// being true.

import QtQuick
import QtQuick.Window
import Nyxus.Media
import Nyxus.UI

Window {
    id: win
    width: 1108
    height: 787
    minimumWidth: 980
    minimumHeight: 620
    visible: true
    visibility: Window.Windowed
    title: nowTrack ? (nowTrack.title + " \u00b7 " + nowTrack.artist + " \u2014 Nyxus Media")
                    : "Nyxus Media"

    // ── state ────────────────────────────────────────────────────────────
    //
    // Playback, the queue, shuffle/repeat, volume and the session all live in
    // the C++ Playback singleton. The queue used to be "whatever grid is on
    // screen", so browsing to another artist or typing a search silently
    // rewrote what played next; now the grid is only where you pick from.
    property string view: "songs"          // songs | artists | albums | genres | loved | history | playlists | playlist | hooks | beats | mixes | now | eq
    readonly property bool trackGridView:
        view === "songs" || view === "loved" || view === "hooks"
        || view === "beats" || view === "mixes" || view === "history"
        || view === "playlist"
    property string drillLabel: ""
    property var currentPlaylist: null     // { id, name } while view === "playlist"
    property var playlistRows: []

    readonly property var nowTrack: Playback.hasTrack ? Playback.current : null
    readonly property bool nowLoved: !!(nowTrack && nowTrack.loved)

    // The window background follows the look rather than sitting on a fixed
    // ember-tinted black, which read as wrong the moment the theme was not
    // MAGMA.
    color: Theme.lookMagma ? "#0f0a09" : "#05080b"

    readonly property int pad: 22

    function clock(sec) {
        if (!sec || sec < 0 || isNaN(sec)) return "0:00";
        const m = Math.floor(sec / 60);
        const s = Math.floor(sec % 60);
        return m + ":" + (s < 10 ? "0" : "") + s;
    }

    function loopLabel(l) {
        return l === "Track" ? "Repeat one" : (l === "Playlist" ? "Repeat all" : "Repeat off");
    }

    // Picking a song in a grid plays that grid from there: the visible list
    // becomes the queue, so "next" is the next tile you were looking at.
    function playFromGrid(i) {
        Playback.playPaths(tracks.paths(), i);
    }

    function playView(shuffled) {
        const p = tracks.paths();
        if (p.length === 0) return;
        if (shuffled) Playback.playPathsShuffled(p);
        else { Playback.shuffle = false; Playback.playPaths(p, 0); }
    }

    function openScope(scope, value, label) {
        tracks.scope = scope;
        tracks.scopeValue = value;
        drillLabel = label;
        view = "songs";
    }

    function clearScope() {
        tracks.scope = "";
        tracks.scopeValue = "";
        drillLabel = "";
    }

    function openPlaylist(pl) {
        currentPlaylist = { id: pl.id, name: pl.name };
        tracks.scope = "playlist";
        tracks.scopeValue = String(pl.id);
        drillLabel = "";
        view = "playlist";
    }

    function openView(key) {
        if (key === "loved") {
            tracks.scope = "loved";
            tracks.scopeValue = "";
            drillLabel = "";
            tracks.sortKey = "recent";
            view = "loved";
            return;
        }
        if (key === "history") {
            if (tracks.scope !== "recent" && tracks.scope !== "mostplayed")
                tracks.scope = "recent";
            tracks.scopeValue = "";
            drillLabel = "";
            view = "history";
            return;
        }
        if (key === "hooks" || key === "beats" || key === "mixes") {
            const crate = key === "hooks" ? "Hooks" : (key === "beats" ? "Beats" : "Mixes");
            tracks.scope = "folder";
            tracks.scopeValue = MediaEngine.crateDir(crate) + "/";
            drillLabel = "";
            tracks.sortKey = "recent";
            view = key;
            return;
        }
        if (key === "playlists") refreshPlaylists();
        if (key !== "now" && key !== "eq") clearScope();
        view = key;
    }

    function toggleLoveTrack(path) {
        if (path) Playback.toggleLoved(path);
    }

    function toggleLoveCurrent() {
        if (nowTrack) Playback.toggleLoved("");
    }

    function refreshPlaylists() {
        playlistRows = MediaEngine.playlists();
        if (currentPlaylist) {
            const id = currentPlaylist.id;
            const hit = playlistRows.find(function (p) { return p.id === id; });
            if (hit) currentPlaylist = { id: hit.id, name: hit.name };
            else if (view === "playlist") { currentPlaylist = null; openView("playlists"); }
        }
    }

    // ── engine ───────────────────────────────────────────────────────────
    TrackModel {
        id: tracks
        sortKey: "artist"
    }

    // Notifications only make sense when the window is not in front.
    Binding {
        target: Playback
        property: "windowActive"
        value: win.active
    }

    Connections {
        target: Playback
        // A second launch, the bar or the phone asked for the window.
        function onRaiseRequested() {
            if (win.visibility === Window.Minimized || win.visibility === Window.Hidden)
                win.visibility = Window.Windowed;
            win.show();
            win.raise();
            win.requestActivate();
        }
        function onCurrentChanged() {
            // currentChanged also fires for a heart toggle; only a new file
            // needs a new analysis.
            if (Playback.currentPath !== analyzer.source && Playback.currentPath !== "")
                analyzer.analyze(Playback.currentPath);
        }
    }

    // ── visualiser feed ──────────────────────────────────────────────────
    //
    // The shell gets its bars from nyxus-beat-engine tapping the output device.
    // Out here there is no such daemon, so the analyser decodes the track being
    // played and the spectrogram is indexed by playback position. The bars are
    // therefore measured from the real audio, never generated -- which is what
    // the Beat ruling requires. When nothing is playing they go genuinely flat.
    SpectrumAnalyzer {
        id: analyzer
    }

    // Drives the Easy Effects equalizer on the system output. Re-read
    // periodically because the shell's own EQ writes to the same service, and
    // two UIs disagreeing about the applied curve would be worse than none.
    EqController {
        id: eqCtl
    }

    // What is playing outside this app. Used so the bar reports the truth
    // instead of "Nothing playing" while a browser is mid-song.
    MprisWatcher {
        id: mpris
    }

    // Our own playback wins when it is running; otherwise the bar follows
    // whatever else is making sound.
    readonly property bool ourPlaying: Playback.playing
    readonly property bool showExternal:
        !ourPlaying && mpris.present && (mpris.playing || nowTrack === null)

    readonly property string barTitle:
        showExternal ? (mpris.title || "Playing") : (nowTrack ? nowTrack.title : "Nothing playing")
    readonly property string barArtist:
        showExternal ? mpris.artist : (nowTrack ? nowTrack.artist : "Pick a track to start")
    readonly property string barArt:
        showExternal ? mpris.artUrl : (nowTrack ? nowTrack.art : "")
    readonly property string barSeed:
        showExternal ? (mpris.album || mpris.title) : (nowTrack ? nowTrack.album : "")
    readonly property real barPos: showExternal ? mpris.position : Playback.position
    readonly property real barLen: showExternal ? mpris.length : Playback.duration
    readonly property bool barPlaying: showExternal ? mpris.playing : ourPlaying
    readonly property bool barHasMedia: showExternal || nowTrack !== null
    readonly property string mprisSource: (mpris.identity || "EXTERNAL").toUpperCase()

    // A library-track-shaped view of the external player, so the Now Playing
    // page can render it without knowing where it came from.
    readonly property var externalTrack: showExternal
        ? ({ title: mpris.title || "Playing",
             artist: mpris.artist,
             album: mpris.album,
             art: mpris.artUrl,
             genre: "" })
        : null

    function barPlayPause() {
        if (showExternal) { mpris.playPause(); return; }
        if (!nowTrack) {
            if (Playback.count > 0) Playback.play();
            else if (tracks.count > 0) playFromGrid(0);
            return;
        }
        Playback.playPause();
    }
    function barNext() { if (showExternal) mpris.next(); else Playback.next(); }
    function barPrev() { if (showExternal) mpris.previous(); else Playback.previous(); }

    // Volume follows the same rule the transport already followed: whatever
    // you are actually hearing is what the slider has to control. It used to
    // write only to our own QMediaPlayer, so with a browser playing the
    // slider moved, the icon changed, and nothing got quieter.
    readonly property bool extVolume: showExternal && mpris.hasVolume
    readonly property real barVolume: extVolume ? mpris.volume : Playback.volume
    readonly property bool barMuted: extVolume ? mpris.muted : Playback.muted

    function setBarVolume(v) {
        v = Math.max(0, Math.min(1, v));
        if (extVolume) {
            // Only when it would change something: a drag emits this dozens
            // of times a second and each call is a process.
            if (mpris.muted) mpris.setMuted(false);
            mpris.setVolume(v);
            return;
        }
        Playback.volume = v;
    }

    function toggleMute() {
        if (extVolume) { mpris.setMuted(!mpris.muted); return; }
        Playback.toggleMute();
    }

    Timer {
        running: win.view === "eq"
        interval: 3000
        repeat: true
        onTriggered: eqCtl.refresh()
    }

    Timer {
        running: Playback.playing
        interval: 33
        repeat: true
        onTriggered: Beat.spectrum = analyzer.at(Playback.position)
        onRunningChanged: if (!running && !win.showExternal) Beat.spectrum = analyzer.rest()
    }

    // When the sound is coming from somewhere else, the file analyser has
    // nothing to measure, so the visualiser listens to the real sink instead.
    SystemSpectrum {
        id: sysViz
        active: win.showExternal && mpris.playing
        onActiveChanged: if (!active) Beat.spectrum = analyzer.rest()
        onBandsChanged: if (active) Beat.spectrum = bands
    }

    // ── keyboard ─────────────────────────────────────────────────────────
    // Shortcuts rather than a focused Item's Keys handler: that handler went
    // deaf the moment the search box took focus and never got it back, so
    // after one search every key binding was dead until restart. A text field
    // still claims its own keys first (typing "s" in search does not toggle
    // shuffle, Space types a space), which is the behaviour we want.
    readonly property bool menuOpen: ctxMenu.visible || prompt.visible
    Shortcut { sequence: "Space"; enabled: !win.menuOpen; onActivated: win.barPlayPause() }
    Shortcut { sequence: "Right"; enabled: !win.menuOpen; onActivated: Playback.seekBy(5000) }
    Shortcut { sequence: "Left";  enabled: !win.menuOpen; onActivated: Playback.seekBy(-5000) }
    Shortcut { sequence: "Ctrl+Right"; onActivated: win.barNext() }
    Shortcut { sequence: "Ctrl+Left";  onActivated: win.barPrev() }
    Shortcut { sequence: "Media Play"; onActivated: win.barPlayPause() }
    Shortcut { sequence: "Up";   enabled: !win.menuOpen; onActivated: win.setBarVolume(win.barVolume + 0.05) }
    Shortcut { sequence: "Down"; enabled: !win.menuOpen; onActivated: win.setBarVolume(win.barVolume - 0.05) }
    Shortcut { sequence: "M"; enabled: !win.menuOpen; onActivated: win.toggleMute() }
    Shortcut { sequence: "S"; enabled: !win.menuOpen; onActivated: Playback.toggleShuffle() }
    Shortcut { sequence: "R"; enabled: !win.menuOpen; onActivated: Playback.cycleLoop() }
    Shortcut { sequence: "L"; enabled: !win.menuOpen; onActivated: win.toggleLoveCurrent() }
    Shortcut {
        sequences: [StandardKey.Find, "/"]
        enabled: !prompt.visible
        onActivated: { search.forceActiveFocus(); search.selectAll(); }
    }
    Shortcut {
        sequence: "Escape"
        onActivated: {
            if (prompt.visible) prompt.close();
            else if (ctxMenu.visible) ctxMenu.close();
            else if (search.activeFocus) { search.text = ""; keySink.forceActiveFocus(); }
            else if (win.view === "playlist") win.openView("playlists");
            else if (win.drillLabel !== "") win.clearScope();
        }
    }
    Repeater {
        model: ["songs", "artists", "albums", "genres", "loved", "history", "playlists", "now", "eq"]
        Item {
            required property string modelData
            required property int index
            Shortcut {
                sequence: String(parent.index + 1)
                enabled: !win.menuOpen
                onActivated: win.openView(parent.modelData)
            }
        }
    }
    // Something other than the search box to hold focus after Escape.
    Item { id: keySink; focus: true }

    // Files and folders dropped on the window play; a playlist file dropped
    // on the Playlists page is imported instead.
    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]
        onDropped: function (drop) {
            if (!drop.hasUrls) return;
            const urls = drop.urls;
            if (win.view === "playlists") {
                let any = false;
                for (let i = 0; i < urls.length; i++) {
                    const s = String(urls[i]);
                    if (/\.m3u8?$/i.test(s)) {
                        MediaEngine.importPlaylist(decodeURIComponent(s.replace(/^file:\/\//, "")));
                        any = true;
                    }
                }
                if (any) { win.refreshPlaylists(); drop.accept(); return; }
            }
            Playback.openUrls(urls);
            drop.accept();
        }
    }

    Component.onCompleted: {
        // Always scan. A non-zero count used to skip this, so keeps written
        // after the first open never showed up and the header stayed at 2371.
        MediaEngine.scan([]);
        MediaEngine.importArtistGenres(MediaEngine.genreMapPath);
        refreshGroups();
        refreshPlaylists();
        if (Playback.currentPath !== "") analyzer.analyze(Playback.currentPath);
    }

    property var artistRows: []
    property var albumRows: []
    property var genreRows: []
    function refreshGroups() {
        artistRows = MediaEngine.artists("count", 0);
        albumRows  = MediaEngine.albums("artist", 0);
        genreRows  = MediaEngine.genres();
    }
    Connections {
        target: MediaEngine
        function onStatsChanged() { win.refreshGroups(); }
        function onPlaylistsChanged() { win.refreshPlaylists(); }
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0;  color: Theme.look("#1b1210") }
            GradientStop { position: 0.55; color: Theme.look("#120c0b") }
            GradientStop { position: 1.0;  color: Theme.look("#0a0706") }
        }
    }

    // ── header chip ──────────────────────────────────────────────────────
    // The pill used by the existing sort chips, with an optional glyph.
    component HeaderChip : Rectangle {
        id: chip
        property string glyph: ""
        property string label: ""
        property bool active: false
        signal clicked()
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        width: chipRow.width + (label === "" ? 16 : 22)
        height: 28
        radius: 14
        color: active ? Theme.soften(Theme.accent, 0.22)
                      : (chipHov.hovered ? Qt.rgba(1, 1, 1, 0.1) : Qt.rgba(1, 1, 1, 0.05))
        Behavior on color { ColorAnimation { duration: 110 } }
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 6
            Text {
                visible: chip.glyph !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: chip.glyph
                color: chip.active || chipHov.hovered ? Theme.accent : Theme.look("#b9a49e")
                font.pixelSize: 12
            }
            Text {
                visible: chip.label !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: chip.label
                color: chip.active ? "#ffffff" : Theme.look("#b9a49e")
                font.family: Theme.fUiTitle
                font.pixelSize: 11
                font.weight: chip.active ? Font.DemiBold : Font.Normal
            }
        }
        HoverHandler { id: chipHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: chip.clicked() }
    }

    // ── shuffle-play badge on artist / album / genre cards ───────────────
    component ShuffleBadge : Rectangle {
        id: badge
        property bool show: false
        readonly property bool hovered: badgeHov.hovered
        signal clicked()
        width: 34; height: 34; radius: 17
        color: badgeHov.hovered ? Theme.soften(Theme.accent, 0.85) : Qt.rgba(0, 0, 0, 0.62)
        border.width: 1
        border.color: Theme.soften(Theme.accent, 0.7)
        opacity: show || badgeHov.hovered ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 120 } }
        Text {
            anchors.centerIn: parent
            text: "\u21c4"
            color: badgeHov.hovered ? Theme.look("#1a0f0c") : Theme.accent
            font.pixelSize: 14
        }
        HoverHandler { id: badgeHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: badge.clicked() }
    }

    // ── reusable empty state ─────────────────────────────────────────────
    component EmptyState : Column {
        property string headline: ""
        property string detail: ""
        spacing: 7
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: parent.headline
            color: Theme.soften(Theme.accent, 0.55)
            font.family: Theme.fUiTitle
            font.pixelSize: 17
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: parent.detail
            color: Qt.rgba(1, 1, 1, 0.3)
            font.family: Theme.fUiTitle
            font.pixelSize: 12
        }
    }

    // ── shell ────────────────────────────────────────────────────────────
    Item {
        anchors.fill: parent
        anchors.bottomMargin: nowBar.height

        Row {
            anchors.fill: parent
            spacing: 0

            // ── sidebar ──────────────────────────────────────────────────
            Rectangle {
                id: side
                width: 218
                height: parent.height
                color: Qt.rgba(0, 0, 0, 0.3)
                // Nothing escapes the panel. Without this the queue column
                // drew straight out of the sidebar and over the now-bar when
                // the window was short.
                clip: true

                Rectangle {
                    anchors.right: parent.right
                    width: 1
                    height: parent.height
                    color: Theme.soften(Theme.lookSeam, 0.5)
                }

                Column {
                    anchors.fill: parent
                    anchors.margins: win.pad
                    spacing: 16

                    Column {
                        spacing: 2
                        Text {
                            text: "NYXUS"
                            color: Theme.accent
                            font.family: Theme.fUiTitle
                            font.pixelSize: 19
                            font.weight: Font.Bold
                            font.letterSpacing: 2.5
                        }
                        Text {
                            text: "MEDIA"
                            color: Theme.soften(Theme.accent, 0.45)
                            font.family: Theme.fUiTitle
                            font.pixelSize: 12
                            font.letterSpacing: 5.5
                        }
                    }

                    Item { width: 1; height: 2 }

                    Text {
                        text: "LIBRARY"
                        color: Qt.rgba(1, 1, 1, 0.28)
                        font.family: Theme.fUiTitle
                        font.pixelSize: 10
                        font.letterSpacing: 2
                        font.weight: Font.DemiBold
                    }

                    Column {
                        width: parent.width
                        spacing: win.height < 900 ? 1 : 3

                        Repeater {
                            model: [
                                { key: "songs",   label: "Songs",       n: MediaEngine.trackCount },
                                { key: "artists", label: "Artists",     n: MediaEngine.artistCount },
                                { key: "albums",  label: "Albums",      n: MediaEngine.albumCount },
                                { key: "genres",  label: "Genres",      n: MediaEngine.genreCount },
                                { key: "loved",   label: "Loved",       n: MediaEngine.lovedCount },
                                { key: "history", label: "History",     n: MediaEngine.playedCount },
                                { key: "playlists", label: "Playlists", n: win.playlistRows.length },
                                { key: "hooks",   label: "Hooks",       n: MediaEngine.hookCount },
                                { key: "beats",   label: "Beats",       n: MediaEngine.beatCount },
                                { key: "mixes",   label: "Mixes",       n: MediaEngine.mixCount },
                                { key: "now",     label: "Now Playing", n: -1 },
                                { key: "eq",      label: "Equalizer",   n: -1 }
                            ]

                            Rectangle {
                                id: navItem
                                required property var modelData
                                width: side.width - win.pad * 2
                                // Twelve entries plus Up Next have to fit a
                                // 620px-tall window; at 38px the queue and the
                                // scan footer were pushed out of the panel.
                                height: win.height < 900 ? 30 : 36
                                radius: 9
                                readonly property bool active: win.view === modelData.key
                                    || (modelData.key === "playlists" && win.view === "playlist")
                                color: active ? Theme.soften(Theme.accent, 0.16)
                                              : (navHov.hovered ? Qt.rgba(1, 1, 1, 0.05) : "transparent")
                                Behavior on color { ColorAnimation { duration: 110 } }

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 3
                                    height: navItem.active ? 20 : 0
                                    radius: 2
                                    color: Theme.accent
                                    Behavior on height { NumberAnimation { duration: 130 } }
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: 16
                                    text: navItem.modelData.label
                                    color: navItem.active ? "#ffffff" : Theme.look("#c7b3ad")
                                    font.family: Theme.fUiTitle
                                    font.pixelSize: 14
                                    font.weight: navItem.active ? Font.DemiBold : Font.Normal
                                }

                                // A small ember pulses while audio is actually running.
                                Rectangle {
                                    visible: navItem.modelData.key === "now" && Playback.playing
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.right: parent.right
                                    anchors.rightMargin: 14
                                    width: 7; height: 7; radius: 4
                                    color: Theme.accent
                                    SequentialAnimation on opacity {
                                        running: parent.visible
                                        loops: Animation.Infinite
                                        NumberAnimation { to: 0.25; duration: 780; easing.type: Easing.InOutQuad }
                                        NumberAnimation { to: 1.0;  duration: 780; easing.type: Easing.InOutQuad }
                                    }
                                }

                                Text {
                                    visible: navItem.modelData.n >= 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.right: parent.right
                                    anchors.rightMargin: 12
                                    text: navItem.modelData.n
                                    color: Theme.soften(Theme.accent, 0.5)
                                    font.family: Theme.fUiTitle
                                    font.pixelSize: 11
                                }

                                HoverHandler { id: navHov }
                                TapHandler {
                                    onTapped: win.openView(navItem.modelData.key)
                                }
                            }
                        }
                    }

                    // ── up next ──────────────────────────────────────────
                    // Fills whatever the sidebar has left after nav and the
                    // footer, and scrolls. This is the real queue (Playback),
                    // kept scrolled so the current track sits on top; what
                    // already played is above it, dimmed.
                    Item {
                        id: upNextBlock
                        width: side.width - win.pad * 2
                        height: Math.max(80, parent.height - y - footerWrap.height - 8)

                        Item {
                            id: upHead
                            width: parent.width
                            height: 14
                            Text {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: Playback.shuffle ? "UP NEXT · SHUFFLE" : "UP NEXT"
                                color: Theme.soften(Theme.accent, 0.5)
                                font.family: Theme.fUiTitle
                                font.pixelSize: 10
                                font.letterSpacing: 1.6
                                font.weight: Font.DemiBold
                            }
                            // Anchored right. It sat in a Row behind a spacer
                            // that ignored the title's width, which pushed it
                            // past the panel edge where clip hid it.
                            Text {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: "CLEAR"
                                visible: Playback.count > 1
                                color: clrHov.hovered ? Theme.accent : Qt.rgba(1, 1, 1, 0.3)
                                font.family: Theme.fUiTitle
                                font.pixelSize: 9
                                font.letterSpacing: 1.2
                                font.weight: Font.DemiBold
                                HoverHandler { id: clrHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: Playback.clearQueue() }
                            }
                        }

                        Text {
                            anchors.top: upHead.bottom
                            anchors.topMargin: 8
                            width: parent.width
                            visible: qList.count === 0
                            text: "Nothing queued yet"
                            color: Qt.rgba(1, 1, 1, 0.3)
                            font.family: Theme.fUiTitle
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                        }

                        ListView {
                            id: qList
                            anchors.top: upHead.bottom
                            anchors.topMargin: 8
                            anchors.bottom: parent.bottom
                            width: parent.width
                            clip: true
                            spacing: 1
                            boundsBehavior: Flickable.StopAtBounds
                            model: Playback.queue
                            // 0: buffer delegates are built asynchronously, and a
                            // queue replaced mid-build made DelegateModel warn
                            // "index out range" for rows that no longer exist.
                            cacheBuffer: 0

                            function follow() {
                                if (Playback.currentIndex >= 0)
                                    positionViewAtIndex(Playback.currentIndex, ListView.Beginning);
                            }
                            Component.onCompleted: follow()
                            Connections {
                                target: Playback
                                function onCurrentIndexChanged() { qList.follow(); }
                            }

                            delegate: Rectangle {
                                id: qRow
                                required property int index
                                required property string path
                                required property string title
                                required property string artist
                                required property string album
                                required property string art
                                required property int duration
                                required property bool current
                                required property bool played
                                width: qList.width
                                height: 44
                                radius: 8
                                opacity: played && !qHov.hovered ? 0.45 : 1
                                color: current ? Theme.soften(Theme.accent, 0.14)
                                               : (qHov.hovered ? Qt.rgba(1, 1, 1, 0.06)
                                                               : "transparent")
                                Behavior on color { ColorAnimation { duration: 110 } }

                                function entry() {
                                    return { index: qRow.index, inQueue: true, path: qRow.path,
                                             title: qRow.title, artist: qRow.artist,
                                             album: qRow.album, art: qRow.art,
                                             current: qRow.current };
                                }

                                Item {
                                    id: qArtBox
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: 4
                                    width: 32
                                    height: 32

                                    MediaArt {
                                        anchors.fill: parent
                                        art: qRow.art
                                        seed: qRow.album
                                        radius: 6
                                        visible: !qRow.current
                                    }
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 6
                                        visible: qRow.current
                                        color: Qt.rgba(0, 0, 0, 0.45)
                                        Text {
                                            anchors.centerIn: parent
                                            text: Playback.playing ? "\u{1f50a}" : "▶"
                                            color: Theme.accent
                                            font.pixelSize: 12
                                        }
                                    }
                                }

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: qArtBox.x + qArtBox.width + 8
                                    width: parent.width - x - 40
                                    spacing: 1

                                    Text {
                                        width: parent.width
                                        text: qRow.title
                                        color: qRow.current || qHov.hovered ? "#ffffff"
                                                                            : Theme.look("#d8c9c4")
                                        font.family: Theme.fUiTitle
                                        font.pixelSize: 12
                                        font.weight: qRow.current ? Font.DemiBold : Font.Normal
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        width: parent.width
                                        text: qRow.artist
                                        color: qRow.current ? Theme.soften(Theme.accent, 0.75)
                                                            : Qt.rgba(1, 1, 1, 0.34)
                                        font.family: Theme.fUiTitle
                                        font.pixelSize: 10
                                        elide: Text.ElideRight
                                    }
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.right: parent.right
                                    anchors.rightMargin: qHov.hovered && !qRow.current ? 22 : 8
                                    text: win.clock(qRow.duration)
                                    color: Qt.rgba(1, 1, 1, 0.38)
                                    font.family: Theme.fUiTitle
                                    font.pixelSize: 10
                                    visible: qRow.duration > 0
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.right: parent.right
                                    anchors.rightMargin: 6
                                    visible: qHov.hovered && !qRow.current
                                    text: "✕"
                                    color: xHov.hovered ? Theme.accent : Qt.rgba(1, 1, 1, 0.45)
                                    font.pixelSize: 12
                                    HoverHandler { id: xHov; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: Playback.removeAt(qRow.index) }
                                }

                                HoverHandler { id: qHov }
                                TapHandler {
                                    // The x sits inside the row; without the guard a
                                    // remove also played whatever slid into its place.
                                    onTapped: if (!xHov.hovered) Playback.playIndex(qRow.index)
                                }
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: function (pt) {
                                        const g = qRow.mapToItem(win.contentItem,
                                                                 pt.position.x, pt.position.y);
                                        ctxMenu.open(qRow.entry(), g.x, g.y);
                                    }
                                }
                            }
                        }
                    }

                    Column {
                        id: footerWrap
                        width: side.width - win.pad * 2
                        spacing: 8

                    Rectangle {
                        width: parent.width
                        height: 1
                        color: Theme.soften(Theme.lookSeam, 0.55)
                    }

                    Column {
                        width: parent.width
                        spacing: 4

                        Text {
                            width: parent.width
                            text: MediaEngine.scanning
                                  ? "Scanning \u2014 " + MediaEngine.scanDone + " / " + MediaEngine.scanTotal
                                  : MediaEngine.trackCount + " tracks"
                            color: Theme.soften(Theme.accent, 0.5)
                            font.family: Theme.fUiTitle
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            visible: MediaEngine.scanning
                            width: parent.width
                            height: 3
                            radius: 2
                            color: Qt.rgba(1, 1, 1, 0.1)
                            Rectangle {
                                width: MediaEngine.scanTotal > 0
                                       ? parent.width * (MediaEngine.scanDone / MediaEngine.scanTotal) : 0
                                height: parent.height
                                radius: 2
                                color: Theme.accent
                            }
                        }
                    }
                    }
                }
            }

            // ── main column ──────────────────────────────────────────────
            Item {
                width: parent.width - side.width
                height: parent.height

                Item {
                    id: header
                    width: parent.width
                    height: 84
                    // Now Playing and the Equalizer each carry their own
                    // heading, so the library header would be a second,
                    // contradictory title on those pages.
                    visible: win.view !== "now" && win.view !== "eq"

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: win.pad + 4
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12

                        Rectangle {
                            visible: win.drillLabel !== "" || win.view === "playlist"
                            anchors.verticalCenter: parent.verticalCenter
                            width: backRow.width + 22
                            height: 30
                            radius: 15
                            color: backHov.hovered ? Qt.rgba(1, 1, 1, 0.13) : Qt.rgba(1, 1, 1, 0.07)
                            Behavior on color { ColorAnimation { duration: 110 } }

                            Row {
                                id: backRow
                                anchors.centerIn: parent
                                spacing: 6
                                Text {
                                    text: "\u2039"
                                    color: Theme.accent
                                    font.pixelSize: 16
                                    font.family: Theme.fUiTitle
                                }
                                Text {
                                    text: win.view === "playlist" ? "Playlists" : "All songs"
                                    color: Theme.look("#e8d6d0")
                                    font.family: Theme.fUiTitle
                                    font.pixelSize: 12
                                }
                            }
                            HoverHandler { id: backHov }
                            TapHandler {
                                onTapped: win.view === "playlist" ? win.openView("playlists")
                                                                  : win.clearScope()
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

                            Text {
                                text: win.drillLabel !== ""
                                      ? win.drillLabel
                                      : (win.view === "songs"   ? "Songs"
                                       : win.view === "artists" ? "Artists"
                                       : win.view === "albums"  ? "Albums"
                                       : win.view === "loved"   ? "Loved"
                                       : win.view === "history" ? (tracks.scope === "mostplayed"
                                                                   ? "Most played" : "Recently played")
                                       : win.view === "playlists" ? "Playlists"
                                       : win.view === "playlist" ? (win.currentPlaylist ? win.currentPlaylist.name : "")
                                       : win.view === "hooks"   ? "Hooks"
                                       : win.view === "beats"   ? "Beats"
                                       : win.view === "mixes"   ? "Mixes"
                                                                : "Genres")
                                width: Math.min(implicitWidth, header.width * 0.3)
                                elide: Text.ElideRight
                                color: "#ffffff"
                                font.family: Theme.fUiTitle
                                font.pixelSize: 25
                                font.weight: Font.DemiBold
                            }

                            Text {
                                text: win.trackGridView
                                      ? tracks.count + (tracks.filter !== ""
                                                        ? " results for \u201c" + tracks.filter + "\u201d"
                                                        : (win.view === "loved" ? " loved"
                                                         : win.view === "hooks" ? " hooks"
                                                         : win.view === "beats" ? " beats"
                                                         : win.view === "mixes" ? " mixes"
                                                         : win.view === "history" ? " played"
                                                                                : " tracks"))
                                    : win.view === "artists" ? win.artistRows.length + " artists"
                                    : win.view === "playlists" ? win.playlistRows.length + " playlists"
                                    : win.view === "albums"  ? win.albumRows.length + " albums"
                                                             : win.genreRows.length + " genres"
                                color: Theme.soften(Theme.accent, 0.55)
                                font.family: Theme.fUiTitle
                                font.pixelSize: 12
                            }
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.rightMargin: win.pad + 4
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10

                        // Play / shuffle-play whatever this page lists. These
                        // are "Play all shuffled" for the library, a drilled
                        // artist, album or genre, Loved, History and playlists;
                        // the shuffle MODE toggle lives with the transport.
                        HeaderChip {
                            visible: win.trackGridView && tracks.count > 0
                            glyph: "\u25b6"
                            label: "Play"
                            onClicked: win.playView(false)
                        }
                        HeaderChip {
                            visible: win.trackGridView && tracks.count > 0
                            glyph: "\u21c4"
                            label: "Shuffle"
                            onClicked: win.playView(true)
                        }
                        HeaderChip {
                            visible: win.view === "playlist" && win.currentPlaylist !== null
                            label: "Rename"
                            onClicked: prompt.ask("Rename playlist", win.currentPlaylist.name, "Rename",
                                                  function (t) { MediaEngine.renamePlaylist(win.currentPlaylist.id, t); })
                        }
                        HeaderChip {
                            visible: win.view === "playlist" && win.currentPlaylist !== null
                            label: "Export"
                            onClicked: {
                                const out = MediaEngine.exportPlaylist(win.currentPlaylist.id, "");
                                prompt.info(out !== "" ? "Exported" : "Export failed",
                                            out !== "" ? out : "Could not write the .m3u8 file");
                            }
                        }
                        HeaderChip {
                            visible: win.view === "playlist" && win.currentPlaylist !== null
                            label: "Delete"
                            onClicked: prompt.confirm("Delete \u201c" + win.currentPlaylist.name + "\u201d?",
                                                      "The playlist goes; the songs stay in your library.",
                                                      "Delete",
                                                      function () {
                                                          MediaEngine.deletePlaylist(win.currentPlaylist.id);
                                                          win.currentPlaylist = null;
                                                          win.openView("playlists");
                                                      })
                        }
                        HeaderChip {
                            visible: win.view === "playlists"
                            glyph: "+"
                            label: "New playlist"
                            onClicked: prompt.ask("New playlist", "", "Create", function (t) {
                                const id = MediaEngine.createPlaylist(t);
                                win.refreshPlaylists();
                            })
                        }
                        HeaderChip {
                            visible: win.view === "playlists"
                            label: "Import"
                            onClicked: {
                                const files = MediaEngine.playlistFiles();
                                const g = mapToItem(win.contentItem, 0, height + 4);
                                if (files.length === 0) {
                                    prompt.info("No playlist files found",
                                                "Put .m3u / .m3u8 files in " + MediaEngine.playlistDir()
                                                + " or drop one on this page.");
                                    return;
                                }
                                ctxMenu.openChoices("Import playlist", files.map(function (f) {
                                    return { id: f, label: f.split("/").pop() };
                                }), g.x, g.y, function (f) {
                                    MediaEngine.importPlaylist(f);
                                    win.refreshPlaylists();
                                });
                            }
                        }
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            visible: win.view === "history"
                            HeaderChip {
                                label: "Recent"
                                active: tracks.scope === "recent"
                                onClicked: tracks.scope = "recent"
                            }
                            HeaderChip {
                                label: "Most played"
                                active: tracks.scope === "mostplayed"
                                onClicked: tracks.scope = "mostplayed"
                            }
                        }

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            // History and playlists carry their own order.
                            visible: win.trackGridView && win.view !== "history"
                                     && win.view !== "playlist" && header.width >= 860

                            Repeater {
                                model: [
                                    { k: "title",  l: "A\u2013Z" },
                                    { k: "artist", l: "Artist" },
                                    { k: "album",  l: "Album" },
                                    { k: "recent", l: "Recent" }
                                ]
                                Rectangle {
                                    id: sortChip
                                    required property var modelData
                                    readonly property bool active: tracks.sortKey === modelData.k
                                    width: sortLbl.width + 20
                                    height: 28
                                    radius: 14
                                    color: active ? Theme.soften(Theme.accent, 0.2)
                                                  : (sortHov.hovered ? Qt.rgba(1, 1, 1, 0.1)
                                                                     : Qt.rgba(1, 1, 1, 0.05))
                                    Behavior on color { ColorAnimation { duration: 110 } }
                                    Text {
                                        id: sortLbl
                                        anchors.centerIn: parent
                                        text: sortChip.modelData.l
                                        color: sortChip.active ? "#ffffff" : Theme.look("#b9a49e")
                                        font.family: Theme.fUiTitle
                                        font.pixelSize: 11
                                    }
                                    HoverHandler { id: sortHov }
                                    TapHandler { onTapped: tracks.sortKey = sortChip.modelData.k }
                                }
                            }
                        }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 232
                            height: 32
                            radius: 16
                            color: Qt.rgba(0, 0, 0, 0.35)
                            border.width: 1
                            border.color: search.activeFocus
                                          ? Theme.soften(Theme.accent, 0.55)
                                          : Theme.soften(Theme.lookSeam, 0.7)
                            Behavior on border.color { ColorAnimation { duration: 130 } }

                            Text {
                                x: 13
                                anchors.verticalCenter: parent.verticalCenter
                                text: "\u2315"
                                color: Theme.soften(Theme.accent, 0.6)
                                font.pixelSize: 14
                            }

                            TextInput {
                                id: search
                                objectName: "search"
                                x: 32
                                width: parent.width - 58
                                anchors.verticalCenter: parent.verticalCenter
                                color: Theme.look("#f2e4df")
                                font.family: Theme.fUiTitle
                                font.pixelSize: 12
                                selectByMouse: true
                                clip: true
                                onTextChanged: {
                                    tracks.filter = text;
                                    if (text !== "" && !win.trackGridView)
                                        win.view = "songs";
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Search library"
                                    color: Theme.soften(Theme.accent, 0.35)
                                    font: search.font
                                    visible: search.text === ""
                                }
                            }

                            Text {
                                visible: search.text !== ""
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: parent.right
                                anchors.rightMargin: 11
                                text: "\u00d7"
                                color: Qt.rgba(1, 1, 1, 0.45)
                                font.pixelSize: 14
                                TapHandler { onTapped: search.text = "" }
                            }
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 1
                        color: Theme.soften(Theme.lookSeam, 0.45)
                    }
                }

                Item {
                    id: content
                    y: win.view === "now" ? 0 : header.height
                    width: parent.width
                    height: parent.height - y

                    // ── SONGS ────────────────────────────────────────────
                    Item {
                        anchors.fill: parent
                        visible: win.trackGridView

                        GridView {
                            id: songGrid
                            anchors.fill: parent
                            anchors.margins: win.pad
                            cellWidth: 178
                            cellHeight: 216
                            clip: true
                            model: tracks
                            cacheBuffer: 900
                            boundsBehavior: Flickable.StopAtBounds

                            delegate: Item {
                                id: songCell
                                required property int index
                                required property string path
                                required property string title
                                required property string artist
                                required property string album
                                required property string art
                                required property int duration
                                required property bool loved
                                required property int plays

                                width: songGrid.cellWidth
                                height: songGrid.cellHeight
                                readonly property bool isNow: win.nowTrack && win.nowTrack.path === path

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    radius: 12
                                    color: songCell.isNow ? Theme.soften(Theme.accent, 0.13)
                                                          : (songHov.hovered ? Qt.rgba(1, 1, 1, 0.06)
                                                                             : "transparent")
                                    Behavior on color { ColorAnimation { duration: 110 } }
                                }

                                Column {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 10
                                    spacing: 9

                                    Item {
                                        width: 150
                                        height: 150

                                        MediaArt {
                                            anchors.fill: parent
                                            art: songCell.art
                                            seed: songCell.album
                                            radius: Theme.r2
                                            glow: songCell.isNow
                                        }

                                        // play affordance on hover
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 44; height: 44; radius: 22
                                            color: Qt.rgba(0, 0, 0, 0.55)
                                            border.width: 1
                                            border.color: Theme.soften(Theme.accent, 0.7)
                                            opacity: songHov.hovered && !songCell.isNow ? 1 : 0
                                            Behavior on opacity { NumberAnimation { duration: 120 } }
                                            Text {
                                                anchors.centerIn: parent
                                                text: "\u25b6"
                                                color: Theme.accent
                                                font.pixelSize: 15
                                            }
                                        }

                                        Rectangle {
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: 7
                                            width: 28
                                            height: 28
                                            radius: 14
                                            color: Qt.rgba(0, 0, 0, 0.55)
                                            opacity: songCell.loved || songHov.hovered ? 1 : 0
                                            Behavior on opacity { NumberAnimation { duration: 120 } }
                                            Text {
                                                anchors.centerIn: parent
                                                text: songCell.loved ? "\u2665" : "\u2661"
                                                color: songCell.loved ? Theme.accent : "#ffffff"
                                                font.pixelSize: 13
                                            }
                                            HoverHandler { id: tileLoveHov; cursorShape: Qt.PointingHandCursor }
                                            TapHandler {
                                                onTapped: win.toggleLoveTrack(songCell.path)
                                            }
                                        }

                                        // duration badge
                                        Rectangle {
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            anchors.margins: 7
                                            width: durLbl.width + 12
                                            height: 18
                                            radius: 9
                                            color: Qt.rgba(0, 0, 0, 0.62)
                                            opacity: songHov.hovered ? 1 : 0
                                            Behavior on opacity { NumberAnimation { duration: 120 } }
                                            Text {
                                                id: durLbl
                                                anchors.centerIn: parent
                                                text: win.clock(songCell.duration)
                                                color: Theme.look("#e9dcd7")
                                                font.family: Theme.fUiTitle
                                                font.pixelSize: 10
                                            }
                                        }
                                    }

                                    Text {
                                        width: 150
                                        text: songCell.title
                                        color: songCell.isNow ? Theme.accent : Theme.look("#f1e2dd")
                                        font.family: Theme.fUiTitle
                                        font.pixelSize: 12
                                        font.weight: songCell.isNow ? Font.DemiBold : Font.Normal
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        width: 150
                                        text: win.view === "history" && tracks.scope === "mostplayed"
                                              ? songCell.plays + (songCell.plays === 1 ? " play" : " plays")
                                                + " \u00b7 " + songCell.artist
                                              : songCell.artist
                                        color: Theme.soften(Theme.accent, 0.62)
                                        font.family: Theme.fUiTitle
                                        font.pixelSize: 10
                                        elide: Text.ElideRight
                                    }
                                }

                                HoverHandler { id: songHov }
                                // Nested TapHandlers both fire (passive grabs), so the heart
                                // used to love AND play the song. The tile ignores
                                // taps that land on the heart.
                                TapHandler { onTapped: if (!tileLoveHov.hovered) win.playFromGrid(songCell.index) }
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: function (pt) {
                                        const g = songCell.mapToItem(win.contentItem,
                                                                     pt.position.x, pt.position.y);
                                        ctxMenu.open({
                                            path: songCell.path,
                                            title: songCell.title,
                                            artist: songCell.artist,
                                            album: songCell.album,
                                            art: songCell.art,
                                            index: songCell.index,
                                            loved: songCell.loved,
                                            fromGrid: true
                                        }, g.x, g.y);
                                    }
                                }
                            }
                        }

                        EmptyState {
                            anchors.centerIn: parent
                            visible: tracks.count === 0 && !MediaEngine.scanning
                            headline: tracks.filter !== ""
                                      ? "No matches"
                                      : (win.view === "loved" ? "No loved songs yet"
                                       : win.view === "history" ? "Nothing played yet"
                                       : win.view === "playlist" ? "This playlist is empty"
                                       : win.view === "hooks" ? "No hooks yet"
                                       : win.view === "beats" ? "No beats yet"
                                       : win.view === "mixes" ? "No mixes yet"
                                                              : "No tracks here")
                            detail: tracks.filter !== ""
                                    ? "Nothing in the library matches \u201c" + tracks.filter + "\u201d"
                                    : (win.view === "loved"
                                       ? "Heart a track with L, the \u2665 on the tile, or Now Playing"
                                       : win.view === "history"
                                       ? "Songs show up here once you have listened to half of them"
                                       : win.view === "playlist"
                                       ? "Right-click any song \u2192 Add to playlist"
                                       : win.view === "hooks"
                                       ? "Bounce a hook clip into ~/Music/NYXUS Hooks"
                                       : win.view === "beats"
                                       ? "Export a beat from Hydrogen or Ardour into ~/Music/NYXUS Beats"
                                       : win.view === "mixes"
                                       ? "Record a Mixxx set into ~/Music/NYXUS Mixes"
                                       : "Add music to ~/Music and rescan")
                        }
                    }

                    // ── ARTISTS ──────────────────────────────────────────
                    Item {
                        anchors.fill: parent
                        visible: win.view === "artists"

                        GridView {
                            id: artistGrid
                            anchors.fill: parent
                            anchors.margins: win.pad
                            cellWidth: 168
                            cellHeight: 204
                            clip: true
                            model: win.artistRows
                            boundsBehavior: Flickable.StopAtBounds

                            delegate: Item {
                                id: artistCell
                                required property var modelData
                                width: artistGrid.cellWidth
                                height: artistGrid.cellHeight

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    radius: 12
                                    color: artHov.hovered ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                                    Behavior on color { ColorAnimation { duration: 110 } }
                                }

                                Column {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 14
                                    spacing: 10

                                    Item {
                                        width: 124
                                        height: 124
                                        anchors.horizontalCenter: parent.horizontalCenter

                                        MediaArt {
                                            anchors.fill: parent
                                            art: artistCell.modelData.art
                                            seed: artistCell.modelData.name
                                            radius: 62          // artists read as circles
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: width / 2
                                            color: "transparent"
                                            border.width: artHov.hovered ? 2 : 1
                                            border.color: artHov.hovered
                                                          ? Theme.soften(Theme.accent, 0.8)
                                                          : Qt.rgba(1, 1, 1, 0.1)
                                            Behavior on border.color { ColorAnimation { duration: 120 } }
                                        }

                                        ShuffleBadge {
                                            id: artShuf
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            show: artHov.hovered
                                            onClicked: Playback.playScope("artist", artistCell.modelData.name, true)
                                        }
                                    }

                                    Text {
                                        width: 142
                                        horizontalAlignment: Text.AlignHCenter
                                        text: artistCell.modelData.name
                                        color: Theme.look("#f1e2dd")
                                        font.family: Theme.fUiTitle
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        width: 142
                                        horizontalAlignment: Text.AlignHCenter
                                        text: artistCell.modelData.count + " tracks"
                                        color: Theme.soften(Theme.accent, 0.55)
                                        font.family: Theme.fUiTitle
                                        font.pixelSize: 10
                                    }
                                }

                                HoverHandler { id: artHov }
                                TapHandler {
                                    onTapped: if (!artShuf.hovered) win.openScope("artist", artistCell.modelData.name,
                                                            artistCell.modelData.name)
                                }
                            }
                        }

                        EmptyState {
                            anchors.centerIn: parent
                            visible: win.artistRows.length === 0
                            headline: "No artists yet"
                            detail: "Artists appear once the library has been scanned"
                        }
                    }

                    // ── ALBUMS ───────────────────────────────────────────
                    Item {
                        anchors.fill: parent
                        visible: win.view === "albums"

                        GridView {
                            id: albumGrid
                            anchors.fill: parent
                            anchors.margins: win.pad
                            cellWidth: 178
                            cellHeight: 216
                            clip: true
                            model: win.albumRows
                            boundsBehavior: Flickable.StopAtBounds

                            delegate: Item {
                                id: albumCell
                                required property var modelData
                                width: albumGrid.cellWidth
                                height: albumGrid.cellHeight

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    radius: 12
                                    color: albHov.hovered ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                                    Behavior on color { ColorAnimation { duration: 110 } }
                                }

                                Column {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 10
                                    spacing: 9

                                    Item {
                                        width: 150
                                        height: 150

                                        MediaArt {
                                            anchors.fill: parent
                                            art: albumCell.modelData.art
                                            seed: albumCell.modelData.title
                                            radius: Theme.r2
                                        }

                                        ShuffleBadge {
                                            id: albShuf
                                            anchors.left: parent.left
                                            anchors.bottom: parent.bottom
                                            anchors.margins: 7
                                            show: albHov.hovered
                                            onClicked: Playback.playScope("album", albumCell.modelData.title, true)
                                        }

                                        Rectangle {
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            anchors.margins: 7
                                            width: cntLbl.width + 13
                                            height: 19
                                            radius: 9
                                            color: Qt.rgba(0, 0, 0, 0.62)
                                            opacity: albHov.hovered ? 1 : 0
                                            Behavior on opacity { NumberAnimation { duration: 120 } }
                                            Text {
                                                id: cntLbl
                                                anchors.centerIn: parent
                                                text: albumCell.modelData.count + " tracks"
                                                color: Theme.look("#e9dcd7")
                                                font.family: Theme.fUiTitle
                                                font.pixelSize: 10
                                            }
                                        }
                                    }

                                    Text {
                                        width: 150
                                        text: albumCell.modelData.title
                                        color: Theme.look("#f1e2dd")
                                        font.family: Theme.fUiTitle
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        width: 150
                                        text: albumCell.modelData.artist
                                        color: Theme.soften(Theme.accent, 0.6)
                                        font.family: Theme.fUiTitle
                                        font.pixelSize: 10
                                        elide: Text.ElideRight
                                    }
                                }

                                HoverHandler { id: albHov }
                                TapHandler {
                                    onTapped: if (!albShuf.hovered) win.openScope("album", albumCell.modelData.title,
                                                            albumCell.modelData.title)
                                }
                            }
                        }

                        EmptyState {
                            anchors.centerIn: parent
                            visible: win.albumRows.length === 0
                            headline: "No albums yet"
                            detail: "Albums are grouped from the ALBUM tag"
                        }
                    }

                    // ── GENRES ───────────────────────────────────────────
                    Item {
                        anchors.fill: parent
                        visible: win.view === "genres"

                        GridView {
                            id: genreGrid
                            anchors.fill: parent
                            anchors.margins: win.pad
                            cellWidth: 252
                            cellHeight: 120
                            clip: true
                            model: win.genreRows
                            boundsBehavior: Flickable.StopAtBounds

                            delegate: Item {
                                id: genreCell
                                required property var modelData
                                width: genreGrid.cellWidth
                                height: genreGrid.cellHeight
                                readonly property bool untagged: modelData.name === "Untagged"

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 5
                                    radius: 13
                                    color: genHov.hovered ? Qt.rgba(1, 1, 1, 0.08)
                                                          : Qt.rgba(1, 1, 1, 0.035)
                                    border.width: 1
                                    border.color: genHov.hovered
                                                  ? Theme.soften(Theme.accent, 0.45)
                                                  : Theme.soften(Theme.lookSeam, 0.6)
                                    Behavior on color { ColorAnimation { duration: 110 } }
                                    Behavior on border.color { ColorAnimation { duration: 120 } }
                                }

                                MediaArt {
                                    id: genreArt
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: 18
                                    width: 78
                                    height: 78
                                    art: genreCell.modelData.art
                                    seed: genreCell.modelData.name
                                    radius: 11
                                }

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: genreArt.x + genreArt.width + 15
                                    width: genreCell.width - x - 18
                                    spacing: 5

                                    Text {
                                        width: parent.width
                                        text: genreCell.modelData.name
                                        color: genreCell.untagged ? Qt.rgba(1, 1, 1, 0.62) : "#ffffff"
                                        font.family: Theme.fUiTitle
                                        font.pixelSize: 15
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        text: genreCell.modelData.count + " tracks"
                                        color: Theme.soften(Theme.accent, 0.7)
                                        font.family: Theme.fUiTitle
                                        font.pixelSize: 11
                                    }
                                    Text {
                                        text: genreCell.modelData.artistCount + " artists"
                                        color: Qt.rgba(1, 1, 1, 0.38)
                                        font.family: Theme.fUiTitle
                                        font.pixelSize: 10
                                    }
                                }

                                ShuffleBadge {
                                    id: genShuf
                                    anchors.right: parent.right
                                    anchors.rightMargin: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    show: genHov.hovered
                                    onClicked: Playback.playScope("genre", genreCell.modelData.name, true)
                                }

                                HoverHandler { id: genHov }
                                TapHandler {
                                    onTapped: if (!genShuf.hovered) win.openScope("genre", genreCell.modelData.name,
                                                            genreCell.modelData.name)
                                }
                            }
                        }

                        EmptyState {
                            anchors.centerIn: parent
                            visible: win.genreRows.length === 0
                            headline: "No genres yet"
                            detail: "Genres are derived per artist and cached"
                        }
                    }

                    // ── PLAYLISTS ────────────────────────────────────────
                    Item {
                        anchors.fill: parent
                        visible: win.view === "playlists"

                        GridView {
                            id: plGrid
                            anchors.fill: parent
                            anchors.margins: win.pad
                            cellWidth: 252
                            cellHeight: 120
                            clip: true
                            model: win.playlistRows
                            boundsBehavior: Flickable.StopAtBounds

                            delegate: Item {
                                id: plCell
                                required property var modelData
                                width: plGrid.cellWidth
                                height: plGrid.cellHeight

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 5
                                    radius: 13
                                    color: plHov.hovered ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(1, 1, 1, 0.035)
                                    border.width: 1
                                    border.color: plHov.hovered ? Theme.soften(Theme.accent, 0.45)
                                                                : Theme.soften(Theme.lookSeam, 0.6)
                                    Behavior on color { ColorAnimation { duration: 110 } }
                                }

                                MediaArt {
                                    id: plArt
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: 18
                                    width: 78
                                    height: 78
                                    art: plCell.modelData.art || ""
                                    seed: plCell.modelData.name
                                    radius: 11
                                }

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: plArt.x + plArt.width + 15
                                    width: plCell.width - x - 60
                                    spacing: 5
                                    Text {
                                        width: parent.width
                                        text: plCell.modelData.name
                                        color: "#ffffff"
                                        font.family: Theme.fUiTitle
                                        font.pixelSize: 15
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        text: plCell.modelData.count + (plCell.modelData.count === 1 ? " track" : " tracks")
                                        color: Theme.soften(Theme.accent, 0.7)
                                        font.family: Theme.fUiTitle
                                        font.pixelSize: 11
                                    }
                                }

                                ShuffleBadge {
                                    id: plShuf
                                    anchors.right: parent.right
                                    anchors.rightMargin: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    show: plHov.hovered && plCell.modelData.count > 0
                                    onClicked: Playback.playScope("playlist", String(plCell.modelData.id), true)
                                }

                                HoverHandler { id: plHov }
                                TapHandler { onTapped: if (!plShuf.hovered) win.openPlaylist(plCell.modelData) }
                            }
                        }

                        EmptyState {
                            anchors.centerIn: parent
                            visible: win.playlistRows.length === 0
                            headline: "No playlists yet"
                            detail: "New playlist above, right-click a song → Add to playlist, or drop an .m3u here"
                        }
                    }

                    // ── NOW PLAYING ──────────────────────────────────────
                    NowPlaying {
                        id: nowPage
                        objectName: "nowPage"
                        anchors.fill: parent
                        visible: win.view === "now"
                        track: win.showExternal ? win.externalTrack : win.nowTrack
                        external: win.showExternal
                        sourceName: win.showExternal ? win.mprisSource : ""
                        extPosition: mpris.position
                        extDuration: mpris.length
                        extPlaying: mpris.playing
                        loved: win.nowLoved
                        onRequestPlayPause: win.barPlayPause()
                        onRequestNext: win.barNext()
                        onRequestPrev: win.barPrev()
                        onToggleLove: win.toggleLoveCurrent()
                        onQueueMenu: function (entry, x, y) {
                            const g = nowPage.mapToItem(win.contentItem, x, y);
                            ctxMenu.open(entry, g.x, g.y);
                        }
                        onSleepMenu: function (x, y) {
                            const g = nowPage.mapToItem(win.contentItem, x, y);
                            win.openSleepMenu(g.x, g.y);
                        }
                        onSpeedMenu: function (x, y) {
                            const g = nowPage.mapToItem(win.contentItem, x, y);
                            win.openSpeedMenu(g.x, g.y);
                        }
                    }
                    // ── EQUALIZER ────────────────────────────────────────
                    EqPage {
                        anchors.fill: parent
                        visible: win.view === "eq"
                        eq: eqCtl
                    }
                }
            }
        }
    }

    // ── now playing bar ──────────────────────────────────────────────────
    Rectangle {
        id: nowBar
        anchors.bottom: parent.bottom
        width: parent.width
        height: 94
        color: Qt.rgba(0, 0, 0, 0.45)

        // The bar is three blocks: art+meta pinned left, transport centred,
        // volume+visualiser pinned right. They were anchored independently and
        // none of them knew the others' extent, so in a narrow window the
        // right-hand block marched straight into the centred transport and the
        // volume slider drew across the next button.
        //
        // `sideRoom` is the space genuinely free on ONE side of the centred
        // transport. Everything to the left and right is sized from it, so the
        // blocks yield in order of how much they matter: the visualiser goes
        // first (it is decoration), then the volume (which also has keys and a
        // menu), and the meta column gives up width before anything collides.
        readonly property real sideRoom:
            Math.max(0, width / 2 - transportRow.width / 2 - 26)

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.soften(Theme.lookSeam, 0.65)
        }

        Rectangle {
            id: seekTrack
            y: 1
            width: parent.width
            height: seekHit.hovered || seekDrag.active ? 5 : 3
            color: Qt.rgba(1, 1, 1, 0.07)
            Behavior on height { NumberAnimation { duration: 90 } }

            // While dragging, the fill follows the finger, not the player --
            // otherwise it snaps back between drag events.
            readonly property real frac: seekDrag.active ? seekDrag.frac
                : (win.barLen > 0 ? Math.min(1, win.barPos / win.barLen) : 0)

            Rectangle {
                width: seekTrack.width * seekTrack.frac
                height: parent.height
                color: Theme.accent
            }
        }

        // A 3px line is too thin to hit; this strip is the real target. Tap
        // to jump, drag to scrub. External players stay read-only: seeking
        // them needs their track id and is not reliably supported.
        Item {
            id: seekHitArea
            y: 0
            width: parent.width
            height: 12
            enabled: !win.showExternal && Playback.hasTrack
            HoverHandler { id: seekHit; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                onTapped: function (pt) {
                    Playback.setPosition(Playback.duration * Math.max(0, Math.min(1, pt.position.x / seekHitArea.width)));
                }
            }
            DragHandler {
                id: seekDrag
                target: null
                xAxis.enabled: true
                yAxis.enabled: false
                property real frac: 0
                onCentroidChanged: if (active) frac = Math.max(0, Math.min(1, centroid.position.x / seekHitArea.width))
                onActiveChanged: if (!active) Playback.setPosition(Playback.duration * frac)
            }
        }

        MediaArt {
            id: nowArt
            anchors.verticalCenter: parent.verticalCenter
            x: win.pad
            width: 62
            height: 62
            radius: 10
            art: win.barArt
            seed: win.barSeed
            glow: win.barPlaying
        }

        Column {
            id: nowMeta
            anchors.verticalCenter: parent.verticalCenter
            x: nowArt.x + nowArt.width + 14
            width: Math.max(0, Math.min(280, nowBar.sideRoom - nowArt.width - 14 - win.pad))
            visible: width > 60
            spacing: 4

            Text {
                width: parent.width
                text: win.barTitle
                color: win.barHasMedia ? "#ffffff" : Theme.soften(Theme.accent, 0.4)
                font.family: Theme.fUiTitle
                font.pixelSize: 14
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: win.barArtist
                color: Theme.soften(Theme.accent, 0.65)
                font.family: Theme.fUiTitle
                font.pixelSize: 12
                elide: Text.ElideRight
            }
            Row {
                spacing: 7
                // Elapsed and remaining, the way a player is read at a glance.
                Text {
                    text: win.clock(win.barPos / 1000) + " / -"
                          + win.clock(Math.max(0, win.barLen - win.barPos) / 1000)
                    color: Qt.rgba(1, 1, 1, 0.38)
                    font.family: Theme.fUiTitle
                    font.pixelSize: 10
                    visible: win.barHasMedia && win.barLen > 0
                }
                // Says where the sound is coming from when it is not us, so
                // the bar is never silently reporting another app's track.
                Rectangle {
                    visible: win.showExternal
                    width: srcLabel.width + 12
                    height: 15
                    radius: 7
                    color: Qt.rgba(1, 1, 1, 0.06)
                    border.width: 1
                    border.color: Theme.soften(Theme.accent, 0.35)
                    Text {
                        id: srcLabel
                        anchors.centerIn: parent
                        text: win.mprisSource
                        color: Theme.soften(Theme.accent, 0.85)
                        font.family: Theme.fUiTitle
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.8
                    }
                }
            }
        }

        // Clicking the art or the text opens the full player. Scoped to that
        // strip rather than the whole bar -- on the bar it also swallowed
        // clicks aimed at the empty space beside the transport.
        Item {
            x: nowArt.x
            y: seekHitArea.height       // leave the scrub strip to the seek bar
            width: nowMeta.x + nowMeta.width - nowArt.x
            height: parent.height - y
            HoverHandler { id: nowStripHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: if (win.barHasMedia) win.view = "now" }
        }

        Row {
            id: transportRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 14

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 32; height: 32; radius: 16
                color: win.nowLoved ? Theme.soften(Theme.accent, 0.25)
                                    : (barLoveHov.hovered ? Qt.rgba(1, 1, 1, 0.14)
                                                          : Qt.rgba(1, 1, 1, 0.06))
                opacity: win.nowTrack && win.nowTrack.path && !win.showExternal ? 1 : 0.35
                Text {
                    anchors.centerIn: parent
                    text: win.nowLoved ? "\u2665" : "\u2661"
                    color: win.nowLoved ? Theme.accent : "#ffffff"
                    font.pixelSize: 14
                }
                HoverHandler { id: barLoveHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: win.toggleLoveCurrent() }
            }

            // Shuffle MODE for the queue (S). Lit while on.
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 32; height: 32; radius: 16
                color: Playback.shuffle ? Theme.soften(Theme.accent, 0.25)
                                        : (barShufHov.hovered ? Qt.rgba(1, 1, 1, 0.14)
                                                              : Qt.rgba(1, 1, 1, 0.06))
                border.width: Playback.shuffle ? 1 : 0
                border.color: Theme.soften(Theme.accent, 0.5)
                Text {
                    anchors.centerIn: parent
                    text: "\u21c4"
                    color: Playback.shuffle ? Theme.accent : "#ffffff"
                    font.pixelSize: 13
                }
                HoverHandler { id: barShufHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: Playback.toggleShuffle() }
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 36; height: 36; radius: 18
                color: barPrevHov.hovered ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.06)
                opacity: win.barHasMedia ? (win.showExternal && !mpris.canControl ? 0.35 : 1) : 0.35
                Text {
                    anchors.centerIn: parent
                    text: "\u25c0\u25c0"
                    color: "#ffffff"
                    font.pixelSize: 10
                }
                HoverHandler { id: barPrevHov }
                TapHandler { onTapped: win.barPrev() }
            }

            Rectangle {
                id: playBtn
                anchors.verticalCenter: parent.verticalCenter
                width: 46; height: 46; radius: 23
                color: playHov.hovered ? Theme.soften(Theme.accent, 0.3)
                                       : Theme.soften(Theme.accent, 0.16)
                border.width: 1
                border.color: Theme.soften(Theme.accent, 0.5)
                opacity: win.barHasMedia ? 1 : 0.35
                Behavior on color { ColorAnimation { duration: 110 } }

                Text {
                    anchors.centerIn: parent
                    text: win.barPlaying ? "\u275a\u275a" : "\u25b6"
                    color: Theme.accent
                    font.pixelSize: win.barPlaying ? 14 : 16
                }

                HoverHandler { id: playHov }
                TapHandler { onTapped: win.barPlayPause() }
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 36; height: 36; radius: 18
                color: barNextHov.hovered ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.06)
                opacity: win.barHasMedia ? (win.showExternal && !mpris.canControl ? 0.35 : 1) : 0.35
                Text {
                    anchors.centerIn: parent
                    text: "\u25b6\u25b6"
                    color: "#ffffff"
                    font.pixelSize: 10
                }
                HoverHandler { id: barNextHov }
                TapHandler { onTapped: win.barNext() }
            }

            // Repeat cycles off -> all -> one (R). "1" marks repeat-one.
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 32; height: 32; radius: 16
                readonly property bool on: Playback.loop !== "None"
                color: on ? Theme.soften(Theme.accent, 0.25)
                          : (barRepHov.hovered ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.06))
                border.width: on ? 1 : 0
                border.color: Theme.soften(Theme.accent, 0.5)
                Text {
                    anchors.centerIn: parent
                    text: "\u21bb"
                    color: parent.on ? Theme.accent : "#ffffff"
                    font.pixelSize: 14
                }
                Rectangle {
                    visible: Playback.loop === "Track"
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: -2
                    width: 13; height: 13; radius: 7
                    color: Theme.accent
                    Text {
                        anchors.centerIn: parent
                        text: "1"
                        color: Theme.look("#1a0f0c")
                        font.family: Theme.fUiTitle
                        font.pixelSize: 9
                        font.weight: Font.Bold
                    }
                }
                HoverHandler { id: barRepHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: Playback.cycleLoop() }
            }

            // Sleep timer. Shows the minutes left while it runs.
            Rectangle {
                id: sleepBtn
                anchors.verticalCenter: parent.verticalCenter
                width: 32; height: 32; radius: 16
                color: Playback.sleepActive ? Theme.soften(Theme.accent, 0.25)
                       : (barSleepHov.hovered ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.06))
                border.width: Playback.sleepActive ? 1 : 0
                border.color: Theme.soften(Theme.accent, 0.5)
                Text {
                    anchors.centerIn: parent
                    text: Playback.sleepActive && !Playback.sleepEndOfTrack
                          ? Math.ceil(Playback.sleepRemaining / 60) + "m" : "\u263e"
                    color: Playback.sleepActive ? Theme.accent : "#ffffff"
                    font.family: Theme.fUiTitle
                    font.pixelSize: Playback.sleepActive && !Playback.sleepEndOfTrack ? 10 : 14
                    font.weight: Font.DemiBold
                }
                HoverHandler { id: barSleepHov; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: {
                        const g = sleepBtn.mapToItem(win.contentItem, 0, 0);
                        win.openSleepMenu(g.x - 80, g.y - 8, true);
                    }
                }
            }
        }

        // ── volume ───────────────────────────────────────────────────────
        Row {
            id: volRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: barViz.left
            anchors.rightMargin: 18
            spacing: 9
            // Yields before the transport does. Volume is still on the
            // keyboard and in the menu when the bar is too narrow to show it.
            visible: nowBar.sideRoom >= 150

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: win.barMuted || win.barVolume <= 0.001 ? "\u{1f507}"
                      : win.barVolume < 0.5 ? "\u{1f508}" : "\u{1f50a}"
                color: win.barMuted ? Theme.look("#a08d88") : Theme.soften(Theme.accent, 0.85)
                font.pixelSize: 15
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: win.toggleMute() }
            }

            Item {
                id: volSlider
                anchors.verticalCenter: parent.verticalCenter
                width: 92
                height: 22

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: 4
                    radius: 2
                    color: Qt.rgba(1, 1, 1, 0.1)

                    Rectangle {
                        width: parent.width * (win.barMuted ? 0 : win.barVolume)
                        height: parent.height
                        radius: 2
                        color: Theme.accent
                    }
                }

                Rectangle {
                    x: (parent.width - width) * (win.barMuted ? 0 : win.barVolume)
                    anchors.verticalCenter: parent.verticalCenter
                    width: 12
                    height: 12
                    radius: 6
                    color: volHov.hovered || volDrag.active ? Theme.accentGlow : "#ffffff"
                    Behavior on color { ColorAnimation { duration: 110 } }
                }

                function setFromX(px) {
                    win.setBarVolume(px / width);
                }

                HoverHandler { id: volHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: function(pt) { volSlider.setFromX(pt.position.x) } }
                DragHandler {
                    id: volDrag
                    target: null
                    onCentroidChanged: if (active) volSlider.setFromX(centroid.position.x)
                }
            }
        }

        // One visualiser at a time. The full player draws its own under the
        // album art, so this one steps aside there instead of doubling it up.
        MediaViz {
            id: barViz
            // Width collapses to 0 rather than going invisible at a fixed
            // size, because volRow anchors to its left edge and would
            // otherwise be pushed off by a widget that is not being drawn.
            readonly property real room:
                nowBar.sideRoom - (volRow.visible ? volRow.width + 18 : 0) - 12
            readonly property bool fits: room >= 120

            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: win.pad
            width: fits ? Math.min(340, room) : 0
            height: 44
            mode: "bars"
            barCount: 48
            intensity: 1.0
            tint: Theme.accent
            opacity: win.view === "now" ? 0 : 1
            visible: fits && opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: 180 } }
        }
    }
    // ── context menu ─────────────────────────────────────────────────────
    // Hand-built. This app imports only QtQuick, and a Controls Menu would
    // drag in a second styling stack to sit next to hand-drawn chrome.
    //
    // It lives at window level rather than inside the sidebar so it is not
    // clipped by the panel it is opened from -- the list scrolls with
    // clip: true, and a menu parented into it would be cut off at the edge.
    //
    // Two uses: a track menu (open) and a plain list of choices
    // (openChoices) for the sleep timer, speed, playlists and imports.
    // Every entry does something real.
    function openSleepMenu(x, y, above) {
        const acts = [];
        if (Playback.sleepActive)
            acts.push({ id: "0", label: "Turn off" + (Playback.sleepEndOfTrack ? "" :
                       "  (" + win.clock(Playback.sleepRemaining) + " left)") });
        acts.push({ id: "15", label: "15 minutes" }, { id: "30", label: "30 minutes" },
                  { id: "45", label: "45 minutes" }, { id: "60", label: "1 hour" },
                  { id: "-1", label: "End of this track", checked: Playback.sleepEndOfTrack });
        ctxMenu.openChoices("Sleep timer", acts, x, y, function (id) {
            Playback.setSleepTimer(parseInt(id));
        }, above);
    }

    function openSpeedMenu(x, y, above) {
        const rates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
        ctxMenu.openChoices("Playback speed", rates.map(function (r) {
            return { id: String(r), label: (r === 1.0 ? "Normal" : r + "×"),
                     checked: Math.abs(Playback.rate - r) < 0.01 };
        }), x, y, function (id) { Playback.rate = parseFloat(id); }, above);
    }

    function openAddToPlaylist(paths, x, y) {
        const acts = [{ id: "new", label: "New playlist…" }];
        if (win.playlistRows.length > 0) acts.push({ id: "-", label: "" });
        for (let i = 0; i < win.playlistRows.length; i++)
            acts.push({ id: String(win.playlistRows[i].id), label: win.playlistRows[i].name });
        ctxMenu.openChoices("Add to playlist", acts, x, y, function (id) {
            if (id === "new") {
                prompt.ask("New playlist", "", "Create", function (t) {
                    const pid = MediaEngine.createPlaylist(t);
                    if (pid >= 0) MediaEngine.addToPlaylist(pid, paths);
                });
            } else {
                MediaEngine.addToPlaylist(parseInt(id), paths);
            }
        });
    }

    Item {
        id: ctxMenu
        objectName: "ctxMenu"
        anchors.fill: parent
        z: 9000
        visible: entry !== null || choices !== null

        property var entry: null
        property var choices: null       // [{id, label, checked}]
        property string choiceTitle: ""
        property var choiceHandler: null
        property bool above: false
        property real mx: 0
        property real my: 0

        function open(e, gx, gy) {
            choices = null; choiceHandler = null; above = false;
            entry = e; mx = gx; my = gy;
        }
        function openChoices(title, acts, gx, gy, handler, up) {
            entry = null;
            choiceTitle = title; choices = acts; choiceHandler = handler;
            above = !!up; mx = gx; my = gy;
        }
        function close() { entry = null; choices = null; choiceHandler = null; }

        readonly property var actions: {
            if (choices) return choices;
            if (!entry) return [];
            const a = [{ id: "play", label: "Play now" },
                       { id: "next", label: "Play next" }];
            if (!entry.inQueue) a.push({ id: "queue", label: "Add to queue" });
            if (entry.inQueue) {
                if (entry.index > 0) a.push({ id: "up", label: "Move up" });
                if (entry.index < Playback.count - 1) a.push({ id: "down", label: "Move down" });
                a.push({ id: "remove", label: "Remove from queue" });
            }
            a.push({ id: "playlist", label: "Add to playlist…" });
            if (entry.fromGrid && win.view === "playlist")
                a.push({ id: "unlist", label: "Remove from this playlist" });
            a.push({ id: "-", label: "" });
            a.push({ id: "love", label: Playback.isLoved(entry.path) ? "Unlove" : "Love" });
            if (entry.artist) a.push({ id: "artist", label: "Go to artist" });
            if (entry.album)  a.push({ id: "album",  label: "Go to album" });
            return a;
        }

        function run(id) {
            if (choices) {
                const h = choiceHandler;
                close();
                if (h) h(id);
                return;
            }
            const e = ctxMenu.entry;
            const px = ctxPanel.x, py = ctxPanel.y;
            close();
            if (!e) return;
            const cur = Playback.currentIndex;
            if (id === "play") {
                if (e.inQueue) Playback.playIndex(e.index);
                else win.playFromGrid(e.index);
            } else if (id === "next") {
                if (e.inQueue) {
                    if (e.index !== cur) Playback.moveItem(e.index, e.index > cur ? cur + 1 : cur);
                } else Playback.enqueue([e.path], true);
            }
            else if (id === "queue")  Playback.enqueue([e.path], false);
            else if (id === "up")     Playback.moveItem(e.index, e.index - 1);
            else if (id === "down")   Playback.moveItem(e.index, e.index + 1);
            else if (id === "remove") Playback.removeAt(e.index);
            else if (id === "playlist") win.openAddToPlaylist([e.path], px, py);
            else if (id === "unlist") MediaEngine.removeFromPlaylist(win.currentPlaylist.id, e.path);
            else if (id === "love")   win.toggleLoveTrack(e.path);
            else if (id === "artist") win.openScope("artist", e.artist, e.artist);
            else if (id === "album")  win.openScope("album", e.album, e.album);
        }

        // Click anywhere else to dismiss, either button.
        TapHandler {
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onTapped: ctxMenu.close()
        }

        Rectangle {
            id: ctxPanel
            // Kept on screen when opened near an edge; opened upward from the
            // transport bar so it does not run off the bottom.
            x: Math.max(6, Math.min(ctxMenu.mx, ctxMenu.width - width - 6))
            y: Math.max(6, Math.min(ctxMenu.above ? ctxMenu.my - height : ctxMenu.my,
                                    ctxMenu.height - height - 6))
            width: 228
            height: Math.min(ctxCol.height + 12, ctxMenu.height - 12)
            radius: 11
            color: Theme.look("#17100e")
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.13)
            clip: true

            // Swallows clicks so they do not reach the dismiss handler below.
            TapHandler { acceptedButtons: Qt.LeftButton | Qt.RightButton }

            Flickable {
                anchors.fill: parent
                contentHeight: ctxCol.height + 12
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height

                Column {
                    id: ctxCol
                    y: 6
                    width: ctxPanel.width

                    Text {
                        width: parent.width - 24
                        x: 12
                        text: ctxMenu.choices ? ctxMenu.choiceTitle
                                              : (ctxMenu.entry ? ctxMenu.entry.title : "")
                        color: Qt.rgba(1, 1, 1, 0.42)
                        font.family: Theme.fUiTitle
                        font.pixelSize: 10
                        elide: Text.ElideRight
                        bottomPadding: 5
                    }

                    Repeater {
                        model: ctxMenu.actions

                        Item {
                            id: ctxItem
                            required property var modelData
                            width: ctxCol.width
                            height: modelData.id === "-" ? 7 : 30

                            Rectangle {
                                visible: ctxItem.modelData.id === "-"
                                x: 10
                                y: 3
                                width: parent.width - 20
                                height: 1
                                color: Qt.rgba(1, 1, 1, 0.09)
                            }

                            Rectangle {
                                visible: ctxItem.modelData.id !== "-"
                                anchors.fill: parent
                                anchors.leftMargin: 5
                                anchors.rightMargin: 5
                                radius: 6
                                color: ctxHov.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent"

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: 9
                                    width: parent.width - 34
                                    text: ctxItem.modelData.label
                                    elide: Text.ElideRight
                                    color: ctxItem.modelData.id === "remove" || ctxItem.modelData.id === "unlist"
                                           ? Theme.soften(Theme.accent, 0.9)
                                           : Theme.look("#e2d6d2")
                                    font.family: Theme.fUiTitle
                                    font.pixelSize: 12
                                }
                                Text {
                                    visible: !!ctxItem.modelData.checked
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.right: parent.right
                                    anchors.rightMargin: 10
                                    text: "✓"
                                    color: Theme.accent
                                    font.pixelSize: 12
                                }

                                HoverHandler { id: ctxHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: ctxMenu.run(ctxItem.modelData.id) }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── prompt ───────────────────────────────────────────────────────────
    // Small modal for naming a playlist, confirming a delete, or reporting
    // where an export went. Same hand-drawn chrome as the menu.
    Item {
        id: prompt
        objectName: "prompt"
        anchors.fill: parent
        z: 9500
        visible: mode !== ""

        property string mode: ""         // ask | confirm | info
        property string title: ""
        property string detail: ""
        property string okLabel: "OK"
        property var handler: null

        function ask(t, initial, ok, fn) {
            ctxMenu.close();
            title = t; detail = ""; okLabel = ok; handler = fn; mode = "ask";
            field.text = initial || "";
            field.forceActiveFocus();
            field.selectAll();
        }
        function confirm(t, d, ok, fn) {
            ctxMenu.close();
            title = t; detail = d; okLabel = ok; handler = fn; mode = "confirm";
        }
        function info(t, d) {
            ctxMenu.close();
            title = t; detail = d; okLabel = "OK"; handler = null; mode = "info";
        }
        function close() { mode = ""; handler = null; keySink.forceActiveFocus(); }
        function accept() {
            const fn = handler, m = mode, txt = field.text.trim();
            if (m === "ask" && txt === "") return;
            close();
            if (fn) fn(txt);
        }

        Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.5) }
        TapHandler { onTapped: prompt.close() }

        Rectangle {
            anchors.centerIn: parent
            width: 380
            height: promptCol.height + 36
            radius: 14
            color: Theme.look("#17100e")
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.13)
            TapHandler {}

            Column {
                id: promptCol
                x: 18; y: 18
                width: parent.width - 36
                spacing: 12

                Text {
                    width: parent.width
                    text: prompt.title
                    color: "#ffffff"
                    font.family: Theme.fUiTitle
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    wrapMode: Text.WordWrap
                }
                Text {
                    visible: prompt.detail !== ""
                    width: parent.width
                    text: prompt.detail
                    color: Qt.rgba(1, 1, 1, 0.55)
                    font.family: Theme.fUiTitle
                    font.pixelSize: 12
                    wrapMode: Text.WrapAnywhere
                }
                Rectangle {
                    visible: prompt.mode === "ask"
                    width: parent.width
                    height: 34
                    radius: 9
                    color: Qt.rgba(0, 0, 0, 0.35)
                    border.width: 1
                    border.color: Theme.soften(Theme.accent, field.activeFocus ? 0.55 : 0.25)
                    TextInput {
                        id: field
                        anchors.fill: parent
                        anchors.leftMargin: 11
                        anchors.rightMargin: 11
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.look("#f2e4df")
                        font.family: Theme.fUiTitle
                        font.pixelSize: 13
                        selectByMouse: true
                        clip: true
                        maximumLength: 120
                        Keys.onReturnPressed: prompt.accept()
                        Keys.onEnterPressed: prompt.accept()
                    }
                }
                Row {
                    anchors.right: parent.right
                    spacing: 8
                    HeaderChip {
                        visible: prompt.mode !== "info"
                        label: "Cancel"
                        onClicked: prompt.close()
                    }
                    HeaderChip {
                        label: prompt.okLabel
                        active: true
                        onClicked: prompt.mode === "info" ? prompt.close() : prompt.accept()
                    }
                }
            }
        }
    }
}
