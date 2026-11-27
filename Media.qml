pragma ComponentBehavior: Bound
// Nyxus Suxyn — MEDIA app window.
// Same layout as GTK nyxus_media.py (rail, shelf, now-bar). Widget glass.
// MediaCrest.qml (bar popup) is not this file and is not edited here.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Media")
    iconName: "nyxus-media"
    subtitleText: win.trackCount
                  ? qsTr("%1 songs").arg(win.trackCount)
                  : qsTr("Library")
    open: Bus.mediaOpen
    onDismissed: Bus.mediaOpen = false
    // ── SIZED FOR THE SCREEN IT IS ACTUALLY ON ───────────────────────
    // The owner: "when the app is on my tv how can we make it show it
    // fits better on the screen because its small but thats because its
    // built for a computer size screen".
    //
    // Exactly right. 1180x760 was a fixed pixel size chosen for a 1920
    // laptop panel. On the 3840x2160 TV that is under a third of the
    // width, and every font in it is sized for a screen you sit 60 cm
    // from rather than one you sit across a room from -- so it was not
    // just a small window, it was unreadable at the distance it is used.
    //
    // A TV is not "a big monitor": the fix is not only more pixels of
    // window but larger TYPE and larger ART inside it, which is what
    // `ui` below drives.
    readonly property var scr: win.screen
    readonly property int scrW: scr && scr.width > 0 ? scr.width : 1920
    readonly property int scrH: scr && scr.height > 0 ? scr.height : 1200
    readonly property bool tv: scrW >= 2560
    // 1.0 on the laptop, ~1.6 on the 4K TV. Applied to art and type, not
    // to spacing alone, because scaling gaps without scaling glyphs is
    // how a UI ends up airy and still unreadable.
    readonly property real ui: tv ? Math.min(1.75, scrW / 2400) : 1.0

    implicitWidth: tv ? Math.round(scrW * 0.82) : 1180
    implicitHeight: tv ? Math.round(scrH * 0.84) : 760
    minimumSize: Qt.size(960, 640)

    property string page: "home"
    property var tracks: []
    property var albums: []
    property var kept: []
    property var genres: []
    property var mixes: []
    property int albumCount: 0
    property int trackCount: 0
    property int genreCount: 0
    property string query: ""
    property real progress: 0
    property bool lyricsOpen: false
    property bool eqEnabled: true
    property string eqPreset: "Deep Bass"
    property real eqBass: 0
    property real eqHeadroom: 0
    property var eqBands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property var eqPresets: ["Deep Bass", "Bass Max", "Club / Trap", "Balanced", "Vocal Clarity", "Podcast / Speech", "Late Night", "Flat", "Bass Boost", "Bass Cut", "Treble Boost", "Vocal", "Acoustic", "Rock", "Pop", "Jazz", "Classical", "Electronic", "Dance", "Hip-Hop", "Loudness", "Night"]
    property bool eqApplied: false
    property bool eqDirty: false
    property bool eqWantPreset: false
    property bool autoMixes: SettingsStore.boolValue("app_media_auto_mixes", true)
    property bool shuffle: SettingsStore.boolValue("app_media_shuffle", false)
    property var queue: []
    property var care: ({ total: 0, kept: 0, missingCount: 0, dupGroups: 0, missing: [], dups: [] })

    readonly property color ice: Theme.tokenAccentPrimary
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property int railW: 268

    readonly property var nav: [
        { id: "now",    group: qsTr("Playing"), label: qsTr("Now Playing") },
        { id: "home",   group: qsTr("Playing"), label: qsTr("Home") },
        { id: "songs",  group: qsTr("Library"), label: qsTr("Songs") },
        { id: "albums", group: qsTr("Library"), label: qsTr("Albums") },
        { id: "kept",   group: qsTr("Library"), label: qsTr("Kept") },
        { id: "genres", group: qsTr("Library"), label: qsTr("Genres") },
        { id: "mixes",  group: qsTr("Library"), label: qsTr("Mixes") },
        { id: "queue",  group: qsTr("Library"), label: qsTr("Queue") },
        { id: "tone",   group: qsTr("Sound"),   label: qsTr("Tone") },
        { id: "care",   group: qsTr("Sound"),   label: qsTr("Care") }
    ]

    property var eqLabels: ["31", "50", "80", "125", "250", "500", "2k", "4k", "8k", "16k"]

    readonly property var shownTracks: {
        var src = (win.page === "kept") ? win.kept : win.tracks;
        var q = win.query.trim().toLowerCase();
        if (!q.length) return src;
        var out = [];
        for (var i = 0; i < src.length; i++) {
            var t = src[i];
            if ((t.title + " " + t.artist + " " + t.album).toLowerCase().indexOf(q) >= 0)
                out.push(t);
        }
        return out;
    }
    readonly property var shownAlbums: {
        var q = win.query.trim().toLowerCase();
        if (!q.length) return win.albums;
        var out = [];
        for (var i = 0; i < win.albums.length; i++) {
            var a = win.albums[i];
            if ((a.title + " " + a.artist).toLowerCase().indexOf(q) >= 0)
                out.push(a);
        }
        return out;
    }

    function io() { return (Quickshell.env("HOME") || "") + "/.config/quickshell/media-io.py"; }
    function refresh() { listProc.running = false; listProc.running = true; win.refreshCare(); }
    function refreshCare() { careProc.running = false; careProc.running = true; }
    function loadEq() { eqGet.running = false; eqGet.running = true; }
    function writeEq(applyPreset) {
        if (applyPreset)
            win.eqWantPreset = true;
        if (eqSet.running) {
            win.eqDirty = true;
            return;
        }
        var ap = win.eqWantPreset;
        win.eqWantPreset = false;
        win.eqDirty = false;
        var payload = JSON.stringify({
            enabled: win.eqEnabled,
            preset: win.eqPreset,
            bands: win.eqBands,
            bass: Math.round(win.eqBass),
            applyPreset: !!ap
        });
        win.eqApplied = false;
        eqSet.command = ["python3", win.io(), "eq-set", payload];
        eqKick.restart();
    }
    function playList(list, start) {
        var paths = [];
        var rows = [];
        for (var i = 0; i < list.length; i++) {
            var p = list[i].path || list[i];
            paths.push(p);
            rows.push({
                path: p,
                title: list[i].title || "",
                artist: list[i].artist || ""
            });
        }
        if (!paths.length) return;
        win.queue = rows;
        Bus.mediaOpen = true;
        Bus.mediaCrestDocked = false;
        playProc.command = ["python3", win.io(), "play", JSON.stringify({
            paths: paths, start: start || 0, shuffle: win.shuffle
        })];
        playProc.running = false;
        playProc.running = true;
    }
    function playTracksFrom(i) {
        win.playList(win.shownTracks, i);
    }
    function setAutoMixes(on) {
        win.autoMixes = on;
        SettingsStore.setValue("app_media_auto_mixes", on);
        autoProc.command = ["python3", win.io(), "auto", on ? "on" : "off"];
        autoProc.running = false;
        autoProc.running = true;
    }
    function applyPreset(name) {
        win.eqPreset = name;
        writeEq(true);
    }
    function setBass(v) {
        win.eqBass = Math.max(0, Math.min(100, Math.round(v)));
        eqDebounce.restart();
    }
    function setBand(i, db) {
        var next = win.eqBands.slice();
        next[i] = Math.max(-12, Math.min(12, db));
        win.eqBands = next;
        win.eqPreset = "Custom";
        eqDebounce.restart();
    }
    function toggle() {
        if (MediaSource.canTogglePlaying && MediaSource.player)
            MediaSource.player.togglePlaying();
    }
    function next() {
        if (MediaSource.canGoNext && MediaSource.player) MediaSource.player.next();
    }
    function prev() {
        if (MediaSource.canGoPrevious && MediaSource.player) MediaSource.player.previous();
    }
    function fmtTime(sec) {
        var s = Math.max(0, Math.floor(Number(sec) || 0));
        var m = Math.floor(s / 60);
        var r = s % 60;
        return m + ":" + (r < 10 ? "0" : "") + r;
    }
    function artUrl(p) {
        if (!p || p.length === 0) return "";
        if (p.indexOf("file:") === 0 || p.indexOf("http") === 0) return p;
        return "file://" + p;
    }

    onOpenChanged: if (open) { refresh(); loadEq(); }
    onVisibleChanged: if (visible) { refresh(); loadEq(); }

    Timer {
        running: win.visible && MediaSource.lengthSec > 0
        interval: 500; repeat: true
        onTriggered: {
            var L = MediaSource.lengthSec;
            win.progress = L > 0 ? Math.max(0, Math.min(1, MediaSource.positionSec() / L)) : 0;
        }
    }

    IpcHandler {
        target: "media"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.mediaOpen = true; win.refresh(); win.loadEq(); return "media"; }
        function at(key: string): string {
            Bus.mediaOpen = true;
            if (key && key.length)
                win.page = key;
            win.refresh();
            win.loadEq();
            return key || "media";
        }
        function dismiss(): string { Bus.mediaOpen = false; return "hidden"; }
    }

    Process {
        id: listProc
        running: false
        command: ["python3", win.io()]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.tracks = j.tracks || [];
                    win.albums = j.albums || [];
                    win.kept = j.kept || [];
                    win.genres = j.genres || [];
                    win.mixes = j.mixes || [];
                    win.albumCount = j.albumCount || 0;
                    win.trackCount = j.trackCount || win.tracks.length;
                    win.genreCount = j.genreCount || win.genres.length;
                    if (j.autoMixes !== undefined)
                        win.autoMixes = !!j.autoMixes;
                } catch (e) { }
            }
        }
    }

    Process {
        id: eqGet
        running: false
        command: ["python3", win.io(), "eq-get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.eqEnabled = j.enabled !== false;
                    win.eqPreset = j.preset || "Deep Bass";
                    if (j.bands && j.bands.length === 10)
                        win.eqBands = j.bands;
                    if (j.bass !== undefined)
                        win.eqBass = Number(j.bass);
                    if (j.headroom !== undefined)
                        win.eqHeadroom = Number(j.headroom);
                    if (j.labels && j.labels.length === 10)
                        win.eqLabels = j.labels;
                    if (j.presets && j.presets.length)
                        win.eqPresets = j.presets;
                    win.eqApplied = j.applied === true || j.onPlayer === true;
                } catch (e) { }
            }
        }
    }

    Process {
        id: eqSet
        running: false
        command: ["python3", win.io(), "eq-set", "{}"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.eqApplied = j.applied === true;
                    if (j.headroom !== undefined)
                        win.eqHeadroom = Number(j.headroom);
                    if (j.applyPreset) {
                        if (j.bass !== undefined)
                            win.eqBass = Number(j.bass);
                        if (j.bands && j.bands.length === 10)
                            win.eqBands = j.bands;
                        if (j.preset)
                            win.eqPreset = j.preset;
                    }
                } catch (e) {
                    win.eqApplied = false;
                }
            }
        }
        onExited: function () {
            if (win.eqDirty)
                win.writeEq(false);
        }
    }

    Timer {
        id: eqDebounce
        interval: 150
        onTriggered: win.writeEq(false)
    }
    Timer {
        id: eqKick
        interval: 0
        onTriggered: eqSet.running = true
    }

    Process {
        id: playProc
        running: false
        command: ["python3", win.io(), "play", "{}"]
    }
    Process {
        id: careProc
        running: false
        command: ["python3", win.io(), "care"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { win.care = JSON.parse(String(this.text)); } catch (e) { }
            }
        }
    }
    Process {
        id: autoProc
        running: false
        command: ["python3", win.io(), "auto", "on"]
        stdout: StdioCollector {
            onStreamFinished: win.refresh()
        }
    }

    component NavRow: AppNav {
        id: nr
        property string nid: ""
        property string label2: ""
        label: nr.label2
        current: win.page === nr.nid
        icon: ({ now: "play", home: "home", songs: "music", albums: "disk", kept: "star",
                 genres: "list", mixes: "layers", queue: "list", tone: "sound", care: "heart" })[nr.nid] || "music"
        onTapped: win.page = nr.nid
    }

    component CoverTile: Item {
        id: tile
        property string art: ""
        property string title: ""
        property string sub: ""
        property var paths: []
        readonly property int cw: Math.round(168 * win.ui)
        width: cw
        height: cw + Math.round(46 * win.ui)
        scale: covHov.hovered ? 1.03 : 1.0
        Behavior on scale { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint } }
        Column {
            anchors.fill: parent
            spacing: 6
            MediaArt {
                width: tile.cw; height: tile.cw
                art: tile.art
                // Album first, then artist: every track of one album lands
                // on one generated colour instead of a confetti of hues.
                seed: (tile.sub || "") + "\u2022" + (tile.title || "")
                glow: covHov.hovered
            }
            Text {
                renderType: Theme.textCrisp
                width: tile.cw
                text: tile.title
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Math.round(Theme.tBody * win.ui)
                font.weight: Theme.wStrong
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                width: tile.cw
                text: tile.sub
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Math.round(Theme.tCaption * win.ui)
                elide: Text.ElideRight
                clip: true
            }
        }
        HoverHandler { id: covHov; cursorShape: Qt.PointingHandCursor }
        TapHandler {
            onTapped: {
                if (tile.paths && tile.paths.length)
                    win.playList(tile.paths, 0);
            }
        }
    }

    component GhostBtn: SetButton {
        id: gb
        property string label: ""
        signal tapped()
        text: gb.label
        small: true
        ghost: true
        onClicked: gb.tapped()
    }

    component EqBand: Item {
        id: band
        property int bandIndex: 0
        property string hz: ""
        property real db: 0
        width: 56
        height: 168
        function fromY(py) {
            var t = 1 - Math.max(0, Math.min(1, py / Math.max(1, lane.height)));
            win.setBand(band.bandIndex, t * 24 - 12);
        }
        Column {
            anchors.fill: parent
            spacing: 4
            Text {
                renderType: Theme.textCrisp
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: Math.abs(band.db) < 0.25 ? "0" : ((band.db > 0 ? "+" : "") + Math.round(band.db))
                color: Theme.text
                font.family: Theme.fNum
                font.pixelSize: Theme.tCaption
                font.features: ({ "tnum": 1 })
            }
            Item {
                id: lane
                width: parent.width
                height: 120
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 10
                    height: parent.height
                    radius: 5
                    color: Theme.shelfDeep
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 10
                        radius: 5
                        color: Theme.tokenAccentPrimary
                        height: Math.max(6, Math.abs(band.db) / 12 * parent.height / 2)
                        y: band.db >= 0
                           ? parent.height / 2 - height
                           : parent.height / 2
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: parent.height / 2 - 1
                        width: 10
                        height: 2
                        color: Theme.soften(Theme.lookSeam, 0.7)
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    onPressed: function (m) { band.fromY(m.y); }
                    onPositionChanged: function (m) { if (pressed) band.fromY(m.y); }
                }
            }
            Text {
                renderType: Theme.textCrisp
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: band.hz
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
            }
        }
    }

    component BassSlider: Item {
        id: bs
        property real value: 0
        signal moved(real v)
        width: 320
        height: 28
        function fromX(px) { bs.moved(Math.max(0, Math.min(1, px / Math.max(1, track.width))) * 100); }
        Rectangle {
            id: track
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: 10
            radius: 5
            color: Theme.shelfDeep
            Rectangle {
                width: Math.max(10, parent.width * bs.value / 100)
                height: parent.height
                radius: 5
                color: Theme.tokenAccentPrimary
            }
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(track.width - width, track.width * bs.value / 100 - width / 2))
            width: 18
            height: 18
            radius: 9
            color: Theme.text
            border.width: 2
            border.color: Theme.tokenAccentPrimary
        }
        MouseArea {
            anchors.fill: parent
            onPressed: function (m) { bs.fromX(m.x); }
            onPositionChanged: function (m) { if (pressed) bs.fromX(m.x); }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        Item {
            Layout.preferredWidth: win.railW
            Layout.maximumWidth: win.railW
            Layout.fillHeight: true
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.s5
                spacing: Theme.s2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("LIBRARY")
                        color: FaceKit.instDim
                        font.family: FaceKit.fNum
                        font.pixelSize: Theme.instTLabel
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.16 * Theme.instTLabel
                    }
                    Item { Layout.fillWidth: true }
                    SetPill { text: MediaSource.playing ? qsTr("Playing") : qsTr("Idle"); level: MediaSource.playing ? 0 : -1 }
                }
                Row {
                    spacing: Theme.s2
                    SetNum { text: String(win.trackCount); size: Theme.instTNum }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.baseline: parent.children[0].bottom
                        text: qsTr("songs · %1 albums").arg(win.albumCount)
                        color: FaceKit.instDim
                        font.family: FaceKit.fNum
                        font.pixelSize: Theme.instTCap
                    }
                }
                SetField {
                    id: qField
                    placeholder: qsTr("Search")
                    onEdited: function (t) { win.query = t; }
                }
                Repeater {
                    model: win.nav
                    delegate: ColumnLayout {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            renderType: Theme.textCrisp
                            visible: index === 0 || win.nav[index].group !== win.nav[index - 1].group
                            Layout.fillWidth: true
                            text: modelData.group
                            color: FaceKit.instDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            font.weight: Theme.wStrong
                            font.letterSpacing: Theme.trackMicro
                            topPadding: Theme.s4
                        }
                        NavRow { nid: modelData.id; label2: modelData.label }
                    }
                }
                Item { Layout.fillHeight: true }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: TapeState.armed ? qsTr("On — starts with the next song")
                                          : qsTr("Tape is off")
                    color: TapeState.armed ? Theme.text : FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    wrapMode: Text.WordWrap
                }
                GhostBtn {
                    Layout.fillWidth: true
                    label: qsTr("Folders…")
                    onTapped: Quickshell.execDetached(["xdg-open", (Quickshell.env("HOME") || "") + "/Music"])
                }
            }
        }

        Rectangle {
            Layout.preferredWidth: 1
            Layout.fillHeight: true
            color: FaceKit.instLineSoft
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            Flickable {
                id: pageFlick
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: pageBox.height
                boundsBehavior: Flickable.StopAtBounds

                Item {
                    id: pageBox
                    width: pageFlick.width
                    height: pageInner.height + Theme.s8
                    Column {
                        id: pageInner
                        x: Theme.s7
                        y: Theme.s6
                        width: pageBox.width - Theme.s7 * 2
                        spacing: Theme.s6

                        // HOME / NOW HERO
                        Row {
                            visible: win.page === "home" || win.page === "now"
                            width: parent.width
                            spacing: Theme.s7
                            // The cover sits inside its own spectrum. The
                            // ring is the same 64-bar FFT the bars below
                            // use, folded symmetrically, so the sleeve is
                            // the hub of the track it is playing.
                            Item {
                                width: Math.round(340 * win.ui)
                                height: Math.round(340 * win.ui)
                                MediaViz {
                                    anchors.fill: parent
                                    mode: "ring"
                                    barCount: 72
                                    innerRadius: Math.round(150 * win.ui)
                                    spokeLength: Math.round(30 * win.ui)
                                    visible: Prefs.swirlMusic !== false
                                }
                                MediaArt {
                                    anchors.centerIn: parent
                                    width: Math.round(268 * win.ui)
                                    height: Math.round(268 * win.ui)
                                    art: MediaSource.artUrl
                                    seed: MediaSource.album.length
                                          ? MediaSource.album
                                          : MediaSource.displayTitle
                                    hairline: Theme.soften(win.iceHair, 0.45)
                                    glow: true
                                }
                            }
                            Column {
                                width: Math.max(240, parent.width - Math.round(340 * win.ui) - Theme.s7)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.s3
                                Text {
                                    renderType: Theme.textCrisp
                                    text: qsTr("NOW PLAYING")
                                    color: Theme.gold
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tMicro
                                    font.weight: Theme.wStrong
                                    font.letterSpacing: Theme.trackMicro
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    width: parent.width
                                    text: MediaSource.displayTitle.length ? MediaSource.displayTitle : qsTr("Nothing playing")
                                    color: Theme.text
                                    font.family: Theme.fUiTitle
                                    font.pixelSize: Math.round(28 * win.ui)
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    width: parent.width
                                    text: MediaSource.displaySubtitle
                                    color: FaceKit.instMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tHead
                                    elide: Text.ElideRight
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    visible: MediaSource.album.length > 0
                                    width: parent.width
                                    text: MediaSource.album
                                    color: FaceKit.instDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    elide: Text.ElideRight
                                }
                                Row {
                                    spacing: Theme.s3
                                    topPadding: Theme.s3
                                    GhostBtn { label: MediaSource.playing ? qsTr("Pause") : qsTr("Play"); onTapped: win.toggle() }
                                    GhostBtn { label: qsTr("Next"); onTapped: win.next() }
                                    GhostBtn { label: qsTr("Open album"); onTapped: win.page = "albums" }
                                }
                                Column {
                                    visible: win.page === "now" && MediaSource.lyricLines && MediaSource.lyricLines.length
                                    width: parent.width
                                    topPadding: Theme.s5
                                    spacing: Theme.s2
                                    Repeater {
                                        model: MediaSource.lyricLines
                                        Text {
                                            renderType: Theme.textCrisp
                                            required property var modelData
                                            required property int index
                                            width: parent.width
                                            text: String(modelData[2] || "")
                                            color: index === MediaSource.lyricLineIdx ? Theme.text : FaceKit.instDim
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tBody
                                            wrapMode: Text.WordWrap
                                        }
                                    }
                                }
                            }
                        }

                        Column {
                            visible: (win.page === "home" || win.page === "kept") && win.kept.length > 0
                            width: parent.width
                            spacing: Theme.s3
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("FROM THE TAPE")
                                color: FaceKit.instDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.weight: Theme.wStrong
                                font.letterSpacing: Theme.trackMicro
                            }
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("Fresh Keeps")
                                color: Theme.text
                                font.family: Theme.fScript
                                font.pixelSize: Theme.tTitle
                            }
                            Flow {
                                width: parent.width
                                spacing: Theme.s5
                                Repeater {
                                    model: win.page === "home" ? win.kept.slice(0, 8)
                                         : (win.page === "kept" ? win.kept : [])
                                    CoverTile {
                                        required property var modelData
                                        art: modelData.art
                                        title: modelData.title
                                        sub: modelData.artist
                                        paths: modelData.paths || [modelData.path]
                                    }
                                }
                            }
                        }

                        Column {
                            visible: win.page === "home" || win.page === "albums"
                            width: parent.width
                            spacing: Theme.s3
                            Row {
                                width: parent.width
                                Text {
                                    renderType: Theme.textCrisp
                                    text: qsTr("ALBUMS")
                                    color: FaceKit.instDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tMicro
                                    font.weight: Theme.wStrong
                                    font.letterSpacing: Theme.trackMicro
                                }
                            }
                            Row {
                                width: parent.width
                                Text {
                                    renderType: Theme.textCrisp
                                    text: qsTr("The Shelf")
                                    color: Theme.text
                                    font.family: Theme.fScript
                                    font.pixelSize: Theme.tTitle
                                }
                                Item { width: 24; height: 1 }
                                Text {
                                    renderType: Theme.textCrisp
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: qsTr("%1 ALBUMS").arg(win.albumCount)
                                    color: FaceKit.instDim
                                    font.family: Theme.fNum
                                    font.pixelSize: Theme.tMicro
                                }
                            }
                            Flow {
                                width: parent.width
                                spacing: Theme.s5
                                Repeater {
                                    model: win.page === "home" ? win.albums.slice(0, 8)
                                         : (win.page === "albums" ? win.shownAlbums : [])
                                    CoverTile {
                                        required property var modelData
                                        art: modelData.art
                                        title: modelData.title
                                        sub: modelData.artist
                                        paths: modelData.paths || [modelData.path]
                                    }
                                }
                            }
                        }

                        Column {
                            visible: win.page === "songs"
                            width: parent.width
                            spacing: Theme.s2
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("All Songs")
                                color: Theme.text
                                font.family: Theme.fScript
                                font.pixelSize: Theme.tTitle
                            }
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("%1 · A–Z").arg(win.shownTracks.length)
                                color: FaceKit.instDim
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tCaption
                                font.features: ({ "tnum": 1 })
                            }
                            Repeater {
                                model: win.page === "songs" ? win.shownTracks : []
                                Item {
                                    required property var modelData
                                    required property int index
                                    width: pageInner.width
                                    height: 44
                                    Row {
                                        anchors.fill: parent
                                        spacing: Theme.s4
                                        Image {
                                            width: 40; height: 40
                                            source: win.artUrl(modelData.art)
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            sourceSize.width: 40
                                            sourceSize.height: 40
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            width: parent.width - 280
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modelData.title
                                            color: Theme.text
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tBody
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            width: 160
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modelData.artist
                                            color: FaceKit.instMuted
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tCaption
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: win.fmtTime(modelData.duration)
                                            color: FaceKit.instDim
                                            font.family: Theme.fNum
                                            font.pixelSize: Theme.tCaption
                                        }
                                    }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: win.playTracksFrom(index) }
                                }
                            }
                        }

                        Column {
                            visible: win.page === "tone"
                            width: parent.width
                            spacing: Theme.s5
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("Tone")
                                color: Theme.text
                                font.family: Theme.fScript
                                font.pixelSize: Theme.tTitle
                            }
                            Row {
                                spacing: Theme.s4
                                GhostBtn {
                                    label: win.eqEnabled ? qsTr("EQ on") : qsTr("EQ off")
                                    onTapped: { win.eqEnabled = !win.eqEnabled; win.writeEq(false); }
                                }
                                GhostBtn {
                                    label: qsTr("Reset")
                                    onTapped: win.applyPreset("Flat")
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: win.eqApplied ? qsTr("Live on this output") : qsTr("Saved — loading onto the output…")
                                    color: win.eqApplied ? FaceKit.instMuted : FaceKit.instDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("Presets")
                                color: FaceKit.instDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                font.weight: Theme.wStrong
                                font.letterSpacing: Theme.trackMicro
                            }
                            Flow {
                                width: parent.width
                                spacing: Theme.s3
                                Repeater {
                                    model: win.eqPresets
                                    GhostBtn {
                                        required property string modelData
                                        label: modelData
                                        onTapped: win.applyPreset(modelData)
                                    }
                                }
                            }
                            Row {
                                spacing: Theme.s4
                                Text {
                                    renderType: Theme.textCrisp
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: qsTr("Bass")
                                    color: Theme.text
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    font.weight: Theme.wStrong
                                }
                                BassSlider {
                                    anchors.verticalCenter: parent.verticalCenter
                                    value: win.eqBass
                                    onMoved: function (v) { win.setBass(v); }
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 44
                                    text: Math.round(win.eqBass) + "%"
                                    color: Theme.text
                                    font.family: Theme.fNum
                                    font.pixelSize: Theme.tBody
                                    font.features: ({ "tnum": 1 })
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: qsTr("Protected: no distortion") + (win.eqHeadroom > 0.05 ? qsTr(" · headroom −%1 dB").arg(win.eqHeadroom.toFixed(1)) : "")
                                    color: FaceKit.instMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                visible: win.eqPreset.length > 0
                                text: qsTr("Active · %1").arg(win.eqPreset)
                                color: FaceKit.instMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                            }
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("Manual — drag a band. Bass sits on top of any preset; the limiter keeps it clean.")
                                color: FaceKit.instMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                            }
                            Row {
                                spacing: 8
                                Repeater {
                                    model: win.eqLabels
                                    EqBand {
                                        required property string modelData
                                        required property int index
                                        bandIndex: index
                                        hz: modelData
                                        db: Number(win.eqBands[index])
                                    }
                                }
                            }
                        }

                        Column {
                            visible: win.page === "genres"
                            width: parent.width
                            spacing: Theme.s4
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("Genres")
                                color: Theme.text
                                font.family: Theme.fScript
                                font.pixelSize: Theme.tTitle
                            }
                            Text {
                                renderType: Theme.textCrisp
                                width: parent.width
                                text: qsTr("%1 groups · A–Z. Files without a genre tag sit in Untagged.").arg(win.genreCount)
                                color: FaceKit.instDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                wrapMode: Text.WordWrap
                            }
                            Repeater {
                                model: win.page === "genres" ? win.genres : []
                                Column {
                                    required property var modelData
                                    width: pageInner.width
                                    spacing: Theme.s2
                                    Row {
                                        spacing: Theme.s4
                                        Text {
                                            renderType: Theme.textCrisp
                                            text: modelData.name
                                            color: Theme.text
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tHead
                                            font.weight: Theme.wStrong
                                            elide: Text.ElideRight
                                            width: Math.min(360, pageInner.width - 160)
                                            clip: true
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            text: qsTr("%1 songs").arg(modelData.count)
                                            color: FaceKit.instDim
                                            font.family: Theme.fNum
                                            font.pixelSize: Theme.tCaption
                                            font.features: ({ "tnum": 1 })
                                        }
                                        GhostBtn {
                                            label: qsTr("Play")
                                            onTapped: win.playList(modelData.tracks, 0)
                                        }
                                    }
                                }
                            }
                        }

                        Column {
                            visible: win.page === "mixes"
                            width: parent.width
                            spacing: Theme.s4
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("Mixes")
                                color: Theme.text
                                font.family: Theme.fScript
                                font.pixelSize: Theme.tTitle
                            }
                            Row {
                                spacing: Theme.s4
                                GhostBtn {
                                    label: win.autoMixes ? qsTr("Auto mixes on") : qsTr("Auto mixes off")
                                    onTapped: win.setAutoMixes(!win.autoMixes)
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: win.autoMixes
                                          ? qsTr("Builds Recently Added, Kept, A–Z, and genre mixes from this library.")
                                          : qsTr("Only mixes you saved.")
                                    color: FaceKit.instMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    width: 420
                                    wrapMode: Text.WordWrap
                                }
                            }
                            Repeater {
                                model: win.page === "mixes" ? win.mixes : []
                                Item {
                                    required property var modelData
                                    width: pageInner.width
                                    height: 48
                                    Row {
                                        anchors.fill: parent
                                        spacing: Theme.s4
                                        Text {
                                            renderType: Theme.textCrisp
                                            width: Math.min(420, parent.width - 180)
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modelData.name
                                            color: Theme.text
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tBody
                                            elide: Text.ElideRight
                                            clip: true
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: qsTr("%1 songs").arg(modelData.count)
                                            color: FaceKit.instDim
                                            font.family: Theme.fNum
                                            font.pixelSize: Theme.tCaption
                                            font.features: ({ "tnum": 1 })
                                        }
                                        GhostBtn {
                                            label: qsTr("Play")
                                            onTapped: win.playList(modelData.paths, 0)
                                        }
                                    }
                                }
                            }
                        }

                        Column {
                            visible: win.page === "queue"
                            width: parent.width
                            spacing: Theme.s3
                            Text {
                                renderType: Theme.textCrisp
                                width: parent.width
                                text: win.queue.length
                                      ? qsTr("%1 in the queue").arg(win.queue.length)
                                      : qsTr("Play a song, album, genre, or mix and it lands here.")
                                color: FaceKit.instMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                            }
                            Repeater {
                                model: win.page === "queue" ? win.queue : []
                                delegate: Item {
                                    required property var modelData
                                    required property int index
                                    width: parent.width
                                    height: 36
                                    Text {
                                        renderType: Theme.textCrisp
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 80
                                        text: (modelData.title || modelData.path) + (modelData.artist ? " — " + modelData.artist : "")
                                        color: Theme.text
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tBody
                                        elide: Text.ElideRight
                                    }
                                    GhostBtn {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        label: qsTr("Play")
                                        onTapped: win.playList(win.queue, index)
                                    }
                                }
                            }
                        }
                        Column {
                            visible: win.page === "care"
                            width: parent.width
                            spacing: Theme.s4
                            Text {
                                renderType: Theme.textCrisp
                                width: parent.width
                                text: qsTr("%1 songs · %2 kept · %3 missing files · %4 duplicate titles")
                                      .arg(win.care.total || 0)
                                      .arg(win.care.kept || 0)
                                      .arg(win.care.missingCount || 0)
                                      .arg(win.care.dupGroups || 0)
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                wrapMode: Text.WordWrap
                            }
                            GhostBtn { label: qsTr("Scan again"); onTapped: win.refreshCare() }
                            Repeater {
                                model: win.page === "care" ? (win.care.missing || []) : []
                                delegate: Text {
                                    renderType: Theme.textCrisp
                                    required property var modelData
                                    width: parent.width
                                    text: qsTr("Missing · %1").arg(modelData.title || modelData.path)
                                    color: Theme.paintLayers.magma[5]
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    elide: Text.ElideRight
                                }
                            }
                            Repeater {
                                model: win.page === "care" ? (win.care.dups || []) : []
                                delegate: Text {
                                    renderType: Theme.textCrisp
                                    required property var modelData
                                    width: parent.width
                                    text: qsTr("%1 × %2 — %3").arg(modelData.n).arg(modelData.title).arg(modelData.artist)
                                    color: FaceKit.instMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 118
                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: FaceKit.instLineSoft
                }
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.s4
                    spacing: Theme.s2
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Image {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 44
                            source: MediaSource.artUrl
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.width: 44
                            sourceSize.height: 44
                            visible: MediaSource.artUrl.length > 0
                        }
                        ColumnLayout {
                            Layout.preferredWidth: 200
                            spacing: 0
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: MediaSource.displayTitle.length ? MediaSource.displayTitle : qsTr("Nothing playing")
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                font.weight: Theme.wStrong
                                elide: Text.ElideRight
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: MediaSource.displaySubtitle + (MediaSource.album.length ? " — " + MediaSource.album : "")
                                color: FaceKit.instMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                            }
                        }
                        Item { Layout.fillWidth: true }
                        Item {
                            implicitWidth: 22; implicitHeight: 22
                            MediaGlyph { anchors.centerIn: parent; name: "prev"; size: 16; color: Theme.text }
                            TapHandler { onTapped: win.prev() }
                        }
                        Item {
                            implicitWidth: 32; implicitHeight: 32
                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: Theme.soften(win.ice, MediaSource.playing ? 0.82 : 0.22)
                            }
                            MediaGlyph {
                                anchors.centerIn: parent
                                name: MediaSource.playing ? "pause" : "play"
                                size: 16
                                color: MediaSource.playing ? Theme.void_ : Theme.text
                            }
                            TapHandler { onTapped: win.toggle() }
                        }
                        Item {
                            implicitWidth: 22; implicitHeight: 22
                            MediaGlyph { anchors.centerIn: parent; name: "next"; size: 16; color: Theme.text }
                            TapHandler { onTapped: win.next() }
                        }
                        GhostBtn {
                            label: win.shuffle ? qsTr("Shuffle on") : qsTr("Shuffle")
                            onTapped: {
                                win.shuffle = !win.shuffle;
                                SettingsStore.setValue("app_media_shuffle", win.shuffle);
                            }
                        }
                        GhostBtn { label: qsTr("Lyrics"); onTapped: win.page = "now" }
                        Text {
                            renderType: Theme.textCrisp
                            text: win.fmtTime(MediaSource.positionSec())
                            color: FaceKit.instDim
                            font.family: Theme.fNum
                            font.pixelSize: Theme.tMicro
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 12
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width
                                height: 8
                                radius: 4
                                color: Theme.shelfDeep
                                Rectangle {
                                    width: parent.width * win.progress
                                    height: parent.height
                                    radius: 4
                                    color: win.ice
                                }
                            }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: win.fmtTime(MediaSource.lengthSec)
                            color: FaceKit.instDim
                            font.family: Theme.fNum
                            font.pixelSize: Theme.tMicro
                        }
                    }
                }
            }
        }
    }
}
