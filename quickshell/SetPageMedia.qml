pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Media. Does not touch tape or MediaCrest.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Media")
    blurb: qsTr("Auto mixes, resume and repeat for the Media app.")

    // progress of the playing MPRIS track; MPRIS does not push position, so poke it each second
    property real _posTick: 0
    readonly property real trackFrac: {
        page._posTick;
        var p = Sys.player;
        if (!Sys.playerHasTrack || !p || !p.positionSupported || !p.lengthSupported || !(p.length > 0))
            return -1;
        return Math.max(0, Math.min(1, p.position / p.length));
    }
    // (T-0144: only while this page is on screen. It used to run on while the Settings window was hidden.)
    property bool stageShown: !Theme.mxBleed
    Timer {
        interval: 1000; repeat: true
        running: Sys.playerPlaying && page.stageShown
        onTriggered: { if (Sys.player) Sys.player.positionChanged(); page._posTick += 1; }
    }

    // ── WHAT WAS HEARD (T-0243) ─ the Media app writes a line for every song it hears out; `media-io.py heard` reads
    // them back (it changes nothing). Read when the page opens, when it is shown again and a moment after the song
    // changes. "" not read yet | "ok" | "bad": a read that fails takes the earlier answer away, it may be old.
    readonly property string io: decodeURIComponent(String(Qt.resolvedUrl("media-io.py")).replace(/^file:\/\//, ""))
    property string heardState: ""
    property var heard: ({ none: true, total: 0, days: [], rows: [], sinceDays: 0 })
    readonly property bool hasHeard: page.heardState === "ok" && page.heard.none !== true
    readonly property var today: page.hasHeard && page.heard.days.length > 0 ? page.heard.days[page.heard.days.length - 1] : null
    Process {
        id: heardProc
        running: false
        command: ["python3", page.io, "heard", "36"]
        stdout: StdioCollector { id: heardOut }
        onExited: function (code) {
            var v = null;
            try { v = JSON.parse(String(heardOut.text)); } catch (e) { v = null; }
            if (code === 0 && v && v.ok === true && Array.isArray(v.days) && Array.isArray(v.rows)) {
                page.heard = v;
                page.heardState = "ok";
            } else {
                page.heardState = "bad";
            }
        }
    }
    // ── the page's other readings (T-0251). Each one only reads; one that has not answered after ten seconds has failed.
    component IoRead: Process {
        id: rd
        property string verb: ""
        property string needs: ""           // a file of the reader this verb came with; without it the verb is not asked
        property string state: ""           // "" not read yet | "ok" | "bad" | "none": this reader does not have the verb
        property var data: ({})
        running: false
        command: rd.needs === "" ? ["python3", page.io, rd.verb]
            : ["sh", "-c", "[ -e \"$1\" ] || exit 3; exec python3 \"$2\" \"$3\"", "sh", rd.needs, page.io, rd.verb]
        stdout: StdioCollector { id: rdOut }
        property Timer late: Timer { interval: 10000; running: rd.running; onTriggered: { rd.running = false; rd.data = ({}); rd.state = "bad"; } }
        onExited: function (code) {
            var v = null;
            try { v = JSON.parse(String(rdOut.text)); } catch (e) { v = null; }
            if (code === 0 && v && typeof v === "object" && v.ok !== false && Object.keys(v).length > 0) { rd.data = v; rd.state = "ok"; }
            else { rd.data = ({}); rd.state = code === 3 && rd.needs !== "" ? "none" : "bad"; }
        }
    }
    IoRead { id: eqRead; verb: "eq-get" }
    // an older media-io.py takes a word it does not know for `list`, which reads all the music and WRITES: so it is not asked at all
    IoRead { id: libRead; verb: "library"; needs: page.io.replace(/media-io\.py$/, "media-brain.py") }
    function readAll() { heardProc.running = true; eqRead.running = true; libRead.running = true; }
    Component.onCompleted: page.readAll()
    onReshown: { page.nowMs = Date.now(); page.readAll(); }

    // "wait": Media has not read the music folders yet, so nobody knows how many songs there are. That is not an empty library
    readonly property bool libWaits: libRead.state === "ok" && libRead.data.state === "wait"
    readonly property bool hasLib: libRead.state === "ok" && !page.libWaits && Array.isArray(libRead.data.folders)
    readonly property var names: page.hasLib && libRead.data.names ? libRead.data.names : ({})
    readonly property bool namesKnown: page.names.state === "ready" || Number(page.names.artists) > 0
    readonly property var folders: libRead.state === "ok" && Array.isArray(libRead.data.folders) ? libRead.data.folders : []
    readonly property int libSongs: page.folders.reduce(function (n, f) { return n + (Number(f.songs) || 0); }, 0)
    readonly property real libBytes: page.folders.reduce(function (n, f) { return n + (Number(f.bytes) || 0); }, 0)
    function songs(n) { return n === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(page.many(n)); }
    function sizeOf(b) {
        return b >= 1073741824 ? qsTr("%1 GB").arg((b / 1073741824).toFixed(1)) : b >= 1048576 ? qsTr("%1 MB").arg(Math.round(b / 1048576)) : b > 0 ? qsTr("under 1 MB") : "";
    }
    function tailOf(p) { var t = String(p).replace(/\/+$/, ""); return t.slice(t.lastIndexOf("/") + 1) || t; }
    readonly property bool eqKnown: eqRead.state === "ok" && Array.isArray(eqRead.data.bands) && eqRead.data.bands.length === 10
    readonly property bool eqOn: page.eqKnown && eqRead.data.enabled === true
    // what the sound goes through now, read back from the program that does it; the saved curve may be another one
    readonly property var eqHeard: page.eqKnown && eqRead.data.heard ? eqRead.data.heard : ({ state: "" })
    readonly property bool eqOther: page.eqHeard.state === "ready" && page.eqHeard.same === false
    readonly property bool eqPast: page.eqHeard.bypass === true
    readonly property var eqCurve: page.eqOther && !page.eqPast && Array.isArray(page.eqHeard.bands) && page.eqHeard.bands.length === 10 ? page.eqHeard.bands : page.eqKnown ? eqRead.data.bands : []
    readonly property bool eqTwo: page.eqOther && page.eqCurve !== eqRead.data.bands
    readonly property string eqLoaded: page.eqKnown && eqRead.data.loaded && eqRead.data.loaded.state === "ready" && eqRead.data.loaded.ours !== true ? String(eqRead.data.loaded.preset) : ""
    readonly property string eqOut: page.eqKnown && eqRead.data.output && eqRead.data.output.state === "ready" ? String(eqRead.data.output.label || "") : ""
    readonly property string eqTitle: !page.eqKnown ? "" : page.eqPast && page.eqOther ? qsTr("No equalizer") : page.eqOther ? (page.eqLoaded || qsTr("Another setting")) : String(eqRead.data.preset || qsTr("Own setting"))
    readonly property string eqSays: page.eqHeard.state === "ready" ? (page.eqOther ? qsTr("Heard now. Saved in Media: %1").arg(String(eqRead.data.preset || qsTr("Own setting"))) : page.eqOn ? qsTr("Saved in Media, and heard now") : qsTr("Switched off in Media"))
        : page.eqHeard.state === "none" ? (page.eqOn ? qsTr("Saved in Media, heard when a song plays") : qsTr("Switched off in Media")) : page.eqHeard.state === "" ? (page.eqOn ? qsTr("Saved in Media") : qsTr("Switched off in Media")) : qsTr("Saved in Media. What is heard now could not be read")
    // the song the page shows while nothing plays: the one heard last
    readonly property var last: page.hasHeard && page.heard.rows.length > 0 ? page.heard.rows[0] : null
    readonly property real fortnight: page.hasHeard ? page.heard.days.reduce(function (n, d) { return n + (Number(d.secs) || 0); }, 0) : 0
    Timer { id: heardSoon; interval: 4000; onTriggered: heardProc.running = true }
    readonly property string songNow: Sys.playerHasTrack ? Sys.playerTitle : ""
    onSongNowChanged: if (page.heardState !== "") heardSoon.restart()
    function dayOf(s) { var d = new Date(s * 1000); return Math.round(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / 86400000); }
    // the moment the page speaks from (T-0243): "Yesterday", "3 h ago" and the fourteen days are said against it, never against
    // the moment they were written. It moves on with each minute, so the first one of a new day too, and when the page is shown again.
    property real nowMs: Date.now()
    readonly property int dayNow: page.dayOf(page.nowMs / 1000)
    SystemClock { id: minute; precision: SystemClock.Minutes; onDateChanged: page.nowMs = Math.max(Date.now(), minute.date.getTime()) }
    onDayNowChanged: if (page.heardState !== "") heardProc.running = true       // the helper counts the fourteen days: a new day is asked of it
    function whenOf(sec) {
        var at = new Date(sec * 1000), back = page.dayNow - page.dayOf(sec), t = Qt.formatTime(at, Prefs.timeFmt);
        return back === 0 ? t : back === 1 ? qsTr("Yesterday") + " " + t : Qt.formatDate(at, "MMM d") + ", " + t;
    }
    // the same in few words, for the list: a time for today, else the day
    function dayWord(sec) {
        var at = new Date(sec * 1000), back = page.dayNow - page.dayOf(sec);
        return back === 0 ? Qt.formatTime(at, Prefs.timeFmt) : back === 1 ? qsTr("Yesterday") : Qt.formatDate(at, "MMM d");
    }
    function many(n) { return Number(n).toLocaleString(Qt.locale(), "f", 0); }
    function lengthOf(secs) {
        var m = Math.round(secs / 60);
        return m < 60 ? qsTr("%1 min").arg(m) : qsTr("%1 h %2 min").arg(page.many(Math.floor(m / 60))).arg(m % 60);
    }

    // who was heard longest in the fortnight of the chart, with a cover of theirs
    readonly property bool hasTop: page.hasHeard && !!page.heard.top
    // one reading of the strip: its name, the reading, a word under it
    component Fact: RowLayout {
        id: fact
        property string head: ""
        property string value: ""
        property string note: ""
        property bool known: true
        property string art: ""
        Accessible.role: Accessible.StaticText
        Accessible.name: fact.head + ": " + fact.value + (fact.note !== "" ? ", " + fact.note : "")
        Layout.fillWidth: true; Layout.preferredWidth: 1
        Layout.alignment: Qt.AlignTop
        spacing: Theme.s5
        MediaArt { visible: fact.art !== ""; Layout.preferredWidth: 48; Layout.preferredHeight: 48; art: fact.art; seed: fact.value }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.s2
            SetHero.Tag { Layout.fillWidth: true; text: fact.head; ink: Theme.swLabel; elide: Text.ElideRight }
            Text {
                Layout.fillWidth: true
                renderType: Theme.textCrisp; textFormat: Text.PlainText
                text: fact.value; elide: Text.ElideRight
                color: fact.known ? Theme.swText : Theme.swLabel
                font.family: Theme.fUiTitle; font.pixelSize: Theme.typePx(18)
            }
            Text {
                Layout.fillWidth: true
                visible: text !== ""
                renderType: Theme.textCrisp; textFormat: Text.PlainText
                text: fact.note; elide: Text.ElideRight
                color: Theme.swLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
            }
        }
    }

    // the ten bands as they are saved in Media: a point a band, joined, over the line of no change
    component EqPlot: Item {
        id: plot
        property var bands: []
        property var labels: []
        property var ghost: []                  // the saved curve, faint, where another one is heard
        property bool on: true
        property int tall: 96
        readonly property real cell: plot.width / 10
        // from the highest point to the lowest, and never less than 3 dB to either side: the figures under it say how much it is
        readonly property var both: plot.bands.concat(plot.ghost).map(function (v) { return Math.max(-40, Math.min(40, Number(v) || 0)); })
        readonly property real most: Math.max.apply(null, [3].concat(plot.both))
        readonly property real least: Math.min.apply(null, [-3].concat(plot.both))
        readonly property real zero: plot.yOf(0)
        function db(v) { const n = Math.round((Number(v) || 0) * 10) / 10; return (n > 0 ? "+" : n < 0 ? "\u2212" : "") + Math.abs(n); }
        readonly property color ink: plot.on ? Theme.swText : Theme.swHint
        function yOf(v) { return Theme.s3 + (plot.most - Math.max(plot.least, Math.min(plot.most, Number(v) || 0))) / (plot.most - plot.least) * (plot.tall - 2 * Theme.s3); }
        readonly property int row: Theme.tCaption + Theme.s3
        implicitHeight: plot.tall + Theme.s3 + 2 * plot.row
        Accessible.role: Accessible.StaticText
        SetHero.Rule { y: plot.zero; width: parent.width; strength: 0.4 }
        Repeater {
            model: plot.bands.length
            delegate: Item {
                id: band
                required property int index
                readonly property real at: plot.yOf(plot.bands[band.index])
                x: band.index * plot.cell; width: plot.cell; height: plot.implicitHeight
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Math.min(band.at, plot.zero); width: 1; height: Math.abs(band.at - plot.zero)
                    color: Theme.soften(Theme.swaPlumLit, 0.55)
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: plot.tall + Theme.s3
                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                    text: plot.db(plot.bands[band.index]); color: plot.ink
                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 })
                }
                SetHero.Tag { anchors.horizontalCenter: parent.horizontalCenter; y: plot.tall + Theme.s3 + plot.row; text: String(plot.labels[band.index] || "") }
            }
        }
        Canvas {
            id: line
            width: parent.width; height: plot.tall
            antialiasing: true
            readonly property string key: JSON.stringify([plot.bands, plot.ghost]) + plot.ink + line.width
            onKeyChanged: line.requestPaint()
            onPaint: {
                const c = line.getContext("2d");
                c.reset();
                if (plot.ghost.length === 10) {
                    c.strokeStyle = String(Theme.soften(Theme.swaPlumLit, 0.7)); c.lineWidth = 1;
                    c.beginPath();
                    for (let g = 0; g < 10; ++g) c[g ? "lineTo" : "moveTo"]((g + 0.5) * plot.cell, plot.yOf(plot.ghost[g]));
                    c.stroke();
                }
                c.strokeStyle = String(plot.ink); c.fillStyle = String(plot.ink);
                c.lineWidth = 1.5; c.lineJoin = "round";
                c.beginPath();
                for (let i = 0; i < plot.bands.length; ++i) c[i ? "lineTo" : "moveTo"]((i + 0.5) * plot.cell, plot.yOf(plot.bands[i]));
                c.stroke();
                for (let k = 0; k < plot.bands.length; ++k) { c.beginPath(); c.arc((k + 0.5) * plot.cell, plot.yOf(plot.bands[k]), 2.5, 0, 2 * Math.PI); c.fill(); }
            }
        }
    }

    // one upright a day, its height the minutes listened; a silent day is a ring on the line, a day from before the
    // history begins is left empty: nobody knows what was played then
    component Days: Item {
        id: days
        property var list: []
        property int known: 14                  // how many of the days, counted back from today, the history covers
        readonly property int most: { var m = 60; days.list.forEach(function (d) { m = Math.max(m, d.secs); }); return m; }
        readonly property int tall: 68
        readonly property real cell: days.width / Math.max(1, days.list.length)
        implicitHeight: days.tall + Theme.s3 + Theme.tMicro + Theme.s2
        Accessible.role: Accessible.StaticText
        SetHero.Rule { y: days.tall; width: parent.width; strength: 0.4 }
        Repeater {
            model: days.list
            delegate: Item {
                id: day
                required property var modelData
                required property int index
                readonly property bool covered: days.list.length - 1 - day.index <= days.known
                x: day.index * days.cell; width: days.cell; height: days.implicitHeight
                SetHero.Bar {
                    visible: day.modelData.n > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.max(Theme.s3, Math.min(Theme.s6, Math.round(days.cell * 0.34)))
                    height: Math.round(Theme.s2 + (days.tall - Theme.s2 - Theme.s2) * day.modelData.secs / days.most)
                    y: days.tall - height
                }
                Rectangle {
                    visible: day.modelData.n === 0 && day.covered
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: days.tall - height; width: Theme.s2; height: Theme.s2; radius: width / 2
                    color: Theme.swaClear; border.width: 1; border.color: Theme.soften(Theme.swaW, 0.28)
                }
                SetHero.Tag {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: days.tall + Theme.s3
                    text: String(day.modelData.dom); on: day.index === days.list.length - 1
                    opacity: day.covered ? 1 : 0.4
                }
            }
        }
    }

    ownStage: true

    // ══ THE PLATTER (T-0144): what the page opens on ═════════════════════════════════════════════
    // A record at rest on the glass. What is playing is named beside it; how far into it is the lit run round the
    // record's rim and the line under the name (the page's own `trackFrac`, the position the player reports). Nothing
    // turns: the rim is drawn again once a second while something plays and the window is on screen, and not at all
    // otherwise. With nothing playing the record is an outline and says so.
    function clock(sec) {
        const t = Math.max(0, Math.round(Number(sec) || 0));
        const m = Math.floor(t / 60), s = t % 60;
        return m + ":" + (s < 10 ? "0" : "") + s;
    }
    readonly property string trackAt: { void page._posTick; const p = Sys.player; return page.trackFrac >= 0 && p ? page.clock(p.position) : ""; }
    readonly property string trackLen: { const p = Sys.player; return page.trackFrac >= 0 && p ? page.clock(p.length) : ""; }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Media")
            tone: Sys.playerHasTrack && Sys.playerPlaying ? "ok" : "dim"
            onShownChanged: page.stageShown = stage.shown
            Component.onCompleted: page.stageShown = stage.shown
            GridLayout {
                Layout.fillWidth: true
                columns: stage.wide ? 3 : 2
                columnSpacing: Theme.s8
                rowSpacing: Theme.s6
                // the record, coming out of its sleeve when the song has a cover. The song's OWN colour (read from that
                // cover) is the light under the record, the run round its rim and the line of the track; with nothing
                // playing, the Media app's own mark and colour stand on the label instead.
                Item {
                    id: deck
                    Layout.row: 0; Layout.column: 0
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 132 + (sleeve.visible ? sleeve.width - Theme.s9 : 0)
                    implicitHeight: 132
                    Accessible.ignored: true
                    readonly property string art: Sys.playerHasTrack ? String(Sys.player ? Sys.player.trackArtUrl || "" : "") : page.last && String(page.last.art) !== "" ? "file://" + encodeURI(String(page.last.art)) : ""
                    readonly property color hue: song.known ? song.tint : Theme.swaOkMi
                    SetHero.Own { id: song; source: deck.art }
                    SetHero.Light {
                        visible: song.known || appMark.known
                        anchors.centerIn: platter
                        width: 236; height: 200
                        tone: song.known ? song.tint : appMark.tint
                        strength: song.known ? 1.5 : 1
                    }
                    Image {
                        id: sleeve
                        visible: deck.art !== "" && sleeve.status === Image.Ready
                        z: 1                    // the sleeve is in front: the record comes out from behind it
                        x: 0; y: Theme.s4
                        width: 116; height: 116
                        source: deck.art
                        asynchronous: true
                        sourceSize: Qt.size(232, 232)
                        fillMode: Image.PreserveAspectCrop
                        clip: true
                        Rectangle { anchors.fill: parent; color: Theme.swaClear; border.width: 1; border.color: Theme.soften(Theme.swaW, 0.22) }
                    }
                Item {
                    id: platter
                    x: deck.implicitWidth - 132
                    width: 132; height: 132
                    readonly property bool on: Sys.playerHasTrack
                    Repeater {              // the rim, and the grooves inside it
                        model: 5
                        delegate: Rectangle {
                            id: groove
                            required property int index
                            anchors.centerIn: parent
                            width: platter.width - groove.index * Theme.s6
                            height: width
                            radius: width / 2
                            color: Theme.soften(Theme.swaPlumFill, groove.index === 0 && platter.on ? 0.10 : 0)
                            border.width: 1
                            border.color: Theme.soften(Theme.swaPlumLit, groove.index === 0 ? (platter.on ? 0.55 : 0.30) : (platter.on ? 0.20 : 0.10))
                        }
                    }
                    Canvas {                // how far into the track: a lit run round the rim, from the top
                        id: rim
                        anchors.fill: parent
                        visible: page.trackFrac >= 0
                        antialiasing: true
                        readonly property real at: Math.round(Math.max(0, page.trackFrac) * 240) / 240
                        onAtChanged: rim.requestPaint()
                        readonly property color ink: deck.hue
                        onInkChanged: rim.requestPaint()
                        onVisibleChanged: rim.requestPaint()
                        onPaint: {
                            const c = rim.getContext("2d");
                            c.reset();
                            if (page.trackFrac < 0)
                                return;
                            c.lineWidth = 2.5;
                            c.lineCap = "round";
                            c.strokeStyle = String(deck.hue);
                            c.beginPath();
                            c.arc(rim.width / 2, rim.height / 2, rim.width / 2 - 1.5, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * rim.at);
                            c.stroke();
                        }
                    }
                    Rectangle {             // the label
                        anchors.centerIn: parent
                        width: Theme.s12; height: Theme.s12; radius: Theme.s8
                        color: song.known ? Theme.soften(song.tint, 0.22) : Theme.soften(Theme.swaPlumFill, platter.on ? 0.28 : 0)
                        border.width: 1
                        border.color: song.known ? Theme.soften(song.tint, 0.8) : Theme.soften(Theme.swaPlumLit, platter.on ? 0.6 : 0.3)
                        NyxIcon { visible: platter.on; anchors.centerIn: parent; name: !Sys.playerPlaying ? "pause" : "music"; size: Theme.s7; color: Theme.swText }
                        // nothing playing: the app itself, in its own colour
                        SetHero.Mark { id: appMark; visible: !platter.on; anchors.centerIn: parent; size: Theme.s9; icon: "nyxus-media"; name: qsTr("Media"); glow: 0 }
                    }
                }
                }
                ColumnLayout {
                    Layout.row: stage.wide ? 0 : 1; Layout.column: stage.wide ? 1 : 0
                    Layout.fillWidth: true
                    Layout.columnSpan: stage.wide ? 1 : 2
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s5
                    SetHero.Words {
                        tone: stage.tone
                        titleLines: stage.width < 860 ? 2 : 1       // a small window: a second line before a cut title
                        kicker: Sys.playerHasTrack ? (Sys.playerPlaying ? qsTr("Playing") : qsTr("Paused")) : page.last ? qsTr("Heard last") : ""
                        title: Sys.playerHasTrack ? Sys.playerTitle : page.last ? String(page.last.title)
                             : page.hasLib && page.libSongs === 0 ? qsTr("No music here yet") : qsTr("Media")
                        sub: Sys.playerHasTrack ? (Sys.playerArtist !== "" ? Sys.playerArtist : qsTr("Artist not given"))
                           : page.last ? (String(page.last.artist) !== "" ? String(page.last.artist) + " \u00b7 " : "") + page.whenOf(page.last.t)
                           : page.hasLib && page.libSongs === 0 ? (page.folders.some(function (f) { return f.there === true; }) ? qsTr("Put songs into the library folder below") : qsTr("The library folder is not there")) : page.libWaits ? qsTr("Open it once, and it reads your music") : qsTr("Nothing is playing")
                    }
                    RowLayout {
                        visible: page.trackFrac >= 0
                        Layout.fillWidth: true
                        spacing: Theme.s5
                        SetHero.Tag { text: page.trackAt; ink: Theme.swLabel; font.features: ({ "tnum": 1 }) }
                        SetHero.Meter { Layout.fillWidth: true; value: page.trackFrac; ink: deck.hue; knob: true }
                        SetHero.Tag { text: page.trackLen; font.features: ({ "tnum": 1 }) }
                    }
                    SetButton { text: qsTr("Open Media"); icon: "music"; primary: true; onClicked: Bus.openMedia() }
                }
                ColumnLayout {
                    Layout.row: 0; Layout.column: stage.wide ? 2 : 1
                    Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                    visible: page.heardState === "ok"
                    spacing: Theme.s2
                    SetHero.Figure {
                        px: Theme.typePx(72)
                        value: page.today ? page.many(Math.round(page.today.secs / 60)) : page.many(page.libSongs)       // nothing heard and nothing counted: 0 minutes, which is true
                        unit: page.today || page.libSongs === 0 ? qsTr("min") : ""
                        caption: page.today || page.libSongs === 0 ? qsTr("listened today") : qsTr("songs in your library")
                    }
                    Text {
                        visible: page.hasHeard
                        renderType: Theme.textCrisp; textFormat: Text.PlainText
                        text: qsTr("%1 in 14 days").arg(page.lengthOf(page.fortnight))
                        color: Theme.swLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                    }
                }
            }
            // the last fourteen days of listening, as the Media app wrote them down
            RowLayout {
                visible: page.hasHeard
                Layout.fillWidth: true
                spacing: Theme.s8
                Days {
                    Layout.fillWidth: true
                    list: page.hasHeard ? page.heard.days : []
                    known: page.heard.sinceDays
                    Accessible.name: page.today ? qsTr("Minutes listened each day, the last 14 days. Today: %1").arg(page.lengthOf(page.today.secs)) : ""
                }
            }
            SetHero.Rule { Layout.fillWidth: true; strength: 0.4 }
            GridLayout {
                Layout.fillWidth: true
                columns: stage.wide && libRead.state !== "none" ? 4 : 2
                columnSpacing: Theme.s8; rowSpacing: Theme.s6
                Fact {
                    head: qsTr("Most heard")
                    known: page.hasTop
                    art: page.hasTop ? String(page.heard.top.art) : ""
                    value: page.hasTop ? String(page.heard.top.artist) : page.heardState === "bad" ? qsTr("Not read") : page.heardState === "" ? qsTr("Reading\u2026") : page.hasHeard ? qsTr("Not known") : qsTr("Nobody yet")
                    note: page.hasTop ? (stage.width < 860 ? "" : page.songs(page.heard.top.n) + " \u00b7 ") + page.lengthOf(page.heard.top.secs) : page.hasHeard ? qsTr("These songs name no artist") : ""
                }
                Fact {
                    visible: libRead.state !== "none"
                    head: qsTr("Library")
                    known: page.hasLib
                    value: page.hasLib ? (page.libSongs > 0 ? page.songs(page.libSongs) : qsTr("Empty")) : libRead.state === "bad" ? qsTr("Not read") : page.libWaits ? qsTr("Not read yet") : qsTr("Reading\u2026")
                    note: page.libWaits ? qsTr("Open Media to read it") : page.sizeOf(page.libBytes)
                }
                Fact {
                    readonly property bool told: page.namesKnown
                    visible: libRead.state !== "none"
                    head: qsTr("Artists")
                    known: told
                    value: told ? page.many(page.names.artists) : libRead.state === "" ? qsTr("Reading\u2026") : libRead.state === "bad" ? qsTr("Not read") : qsTr("Not read yet")
                    note: told && page.names.artists > 0 ? qsTr("%1 with a known genre").arg(page.many(page.names.withGenre || 0)) : ""
                }
                Fact {
                    readonly property bool there: !!(Sys.playbackSink && Sys.playbackSink.audio)
                    head: qsTr("Sound comes from")
                    known: there
                    value: there ? Sys.sinkLabel(Sys.playbackSink) : qsTr("No output found")
                    note: !there ? "" : Sys.muted ? qsTr("Muted") : qsTr("Volume %1 %").arg(Math.round(Sys.volume * 100))
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Library")
        // the row is the APP (batch 5: its title was the playing track and its disc the apps grid);
        // what is playing is its caption
        icon: "music"
        headline: qsTr("Media")
        subtitle: Sys.playerHasTrack
                  ? qsTr("Now playing: %1").arg(Sys.playerTitle + (Sys.playerArtist !== "" ? " · " + Sys.playerArtist : ""))
                  : qsTr("Nothing is playing")
        status: SettingsStore.value("app_media_auto_mixes", true) ? qsTr("Auto mixes on") : qsTr("Auto mixes off")
        level: -1
        live: Sys.playerHasTrack ? Sys.playerTitle + (Sys.playerArtist !== "" ? " · " + Sys.playerArtist : "") : qsTr("nothing playing")
        // live: how far into the playing track (ring); absent when no player reports a position
        ringFrac: page.trackFrac
        ringValue: page.trackFrac >= 0 ? String(Math.round(page.trackFrac * 100)) : ""
        ringUnit: page.trackFrac >= 0 ? qsTr("% played") : ""
        readouts: [
            { label: qsTr("Mixes"), value: SettingsStore.value("app_media_auto_mixes", true) ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Resume"), value: SettingsStore.value("app_media_resume", true) ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Repeat"), value: String(SettingsStore.value("app_media_repeat", "Off")) }
        ]
    }

    // ══ BELOW THE STAGE (T-0251) ═ the songs heard, beside the switches, the equalizer and the folders. With nothing heard yet
    // that list is one line, and the three cards stand side by side under it instead of beside an empty half.
    GridLayout {
        id: below
        readonly property bool two: page.hasHeard && below.width >= 760
        readonly property bool roomy: below.two && below.width >= 1360      // room for a third column of songs, not for longer gaps
        Layout.fillWidth: true
        columns: below.two ? 2 : 1
        columnSpacing: Theme.s6; rowSpacing: Theme.s8
        SetCard {
            Layout.fillWidth: true; Layout.preferredWidth: below.roomy ? 13 : below.two ? 11 : 1
            Layout.alignment: Qt.AlignTop
            heading: qsTr("Heard lately")
            tone: page.tone
            summary: page.heardState === "bad" ? qsTr("Not known") : page.hasHeard ? (page.heard.total === 1 ? qsTr("1 song in all") : qsTr("%1 songs in all").arg(page.many(page.heard.total))) : ""
            SetRow {
                visible: !page.hasHeard
                icon: "history"
                title: page.heardState === "" ? qsTr("Reading what was heard…") : page.heardState === "bad" ? qsTr("The listening history could not be read") : qsTr("Nothing heard yet")
                sub: page.heardState === "" ? "" : page.heardState === "bad" ? qsTr("What was played is not known here just now; playing still works") : qsTr("A song is written down once it has been heard at least half way in Media")
                Loader {
                    active: page.heardState === "bad"; visible: active
                    sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; busy: heardProc.running; onClicked: heardProc.running = true }
                }
            }
            GridLayout {
                id: heardGrid
                visible: page.hasHeard
                // the list ends level with the cards beside it: as many rows as fit there, the rest shared between them
                readonly property real room: below.two ? side.implicitHeight - 26 - 2 * Theme.s6 : 0
                readonly property int fits: below.two ? Math.max(5, Math.min(12, Math.floor((heardGrid.room + Theme.s4) / (44 + Theme.s4)))) : 6
                Layout.fillWidth: true
                Layout.margins: Theme.s6
                columns: below.roomy ? 3 : 2
                columnSpacing: Theme.s6
                rowSpacing: below.two ? Math.max(Theme.s4, Math.floor((heardGrid.room - heardGrid.fits * 44) / (heardGrid.fits - 1))) : Theme.s4
                Repeater {
                    model: page.hasHeard ? page.heard.rows.slice(0, heardGrid.columns * heardGrid.fits) : []
                    delegate: RowLayout {
                        id: heardSong
                        required property var modelData
                        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 44
                        spacing: Theme.s4
                        MediaArt { Layout.preferredWidth: 44; Layout.preferredHeight: 44; art: String(heardSong.modelData.art || ""); seed: String(heardSong.modelData.title) }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s1
                            Text {
                                Layout.fillWidth: true
                                renderType: Theme.textCrisp; textFormat: Text.PlainText
                                text: String(heardSong.modelData.title); elide: Text.ElideRight
                                color: Theme.swText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                            }
                            Text {
                                Layout.fillWidth: true
                                renderType: Theme.textCrisp; textFormat: Text.PlainText
                                text: (heardSong.modelData.artist !== "" ? String(heardSong.modelData.artist) + " \u00b7 " : "") + page.dayWord(heardSong.modelData.t)
                                elide: Text.ElideRight
                                color: Theme.swLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                            }
                        }
                    }
                }
            }
        }
    GridLayout {
        id: side
        Layout.fillWidth: true; Layout.preferredWidth: below.roomy ? 8 : below.two ? 9 : 1
        Layout.alignment: Qt.AlignTop
        // nothing heard yet: the switches and the folders one above the other, the equalizer beside them, as tall as both
        readonly property bool pair: !below.two && below.width >= 760
        columns: side.pair ? 2 : 1
        columnSpacing: Theme.s6; rowSpacing: Theme.s7
        SetCard {
            id: playCard
            Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop
            Layout.row: 0; Layout.column: 0
            heading: qsTr("Playing")
            tone: page.tone
            SetRow {
                icon: "music"
                title: qsTr("Auto mixes")
                sub: qsTr("Makes mixes like Recently Added and by genre")
                SetSwitch { key: "app_media_auto_mixes"; defaultValue: true }
            }
            SetRow {
                icon: "play"
                title: qsTr("Resume where playback stopped")
                sub: qsTr("Picks a track up from where you left off")
                SetSwitch { key: "app_media_resume"; defaultValue: true }
            }
            SetRow {
                icon: "next"
                title: qsTr("Keep playing")
                sub: qsTr("More songs when the last one ends")
                SetSwitch { key: "app_media_keep_playing"; defaultValue: true }
            }
            SetRow {
                icon: "refresh"
                title: qsTr("Repeat")
                sub: qsTr("Starts over when it ends")
                SetChoice {
                    key: "app_media_repeat"
                    defaultValue: "Off"
                    options: ["Off", "All", "One"]
                }
            }
        }
        // what is heard now, and what is saved in Media where that is another curve. The page only reads; it changes no sound
        SetCard {
            Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop
            Layout.row: side.pair ? 0 : 1; Layout.column: side.pair ? 1 : 0; Layout.rowSpan: side.pair ? 2 : 1
            heading: qsTr("Equalizer")
            tone: page.tone
            summary: page.eqKnown ? ((page.eqOther ? !page.eqPast : page.eqOn) ? qsTr("On") : qsTr("Off")) : ""
            SetRow {
                visible: !page.eqKnown
                icon: "sound"
                title: eqRead.state === "" ? qsTr("Reading the equalizer\u2026") : qsTr("The equalizer could not be read")
                Loader {
                    active: eqRead.state !== "" && !page.eqKnown; visible: active
                    sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; busy: eqRead.running; onClicked: eqRead.running = true }
                }
            }
            ColumnLayout {
                visible: page.eqKnown
                Layout.fillWidth: true
                Layout.margins: Theme.s6
                spacing: Theme.s4
                Text {
                    id: eqName
                    Layout.fillWidth: true
                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                    text: page.eqTitle; elide: Text.ElideRight
                    color: page.eqOn || page.eqOther ? Theme.swText : Theme.swLabel
                    font.family: Theme.fUiTitle; font.pixelSize: Theme.typePx(18)
                }
                Text {
                    id: eqNote
                    Layout.fillWidth: true
                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                    text: page.eqSays + (page.eqOut !== "" ? " \u00b7 " + page.eqOut : ""); wrapMode: Text.Wrap
                    color: Theme.swLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                }
                EqPlot {
                    id: eqPlot
                    Layout.fillWidth: true
                    // what the two cards beside it leave, less this card's own frame and words
                    tall: !side.pair ? 96 : Math.max(96, playCard.implicitHeight + (foldCard.visible ? foldCard.implicitHeight + side.rowSpacing : 0)
                        - 26 - 2 * Theme.s6 - eqName.implicitHeight - eqNote.implicitHeight - 2 * Theme.s4 - Theme.s3 - 2 * eqPlot.row)
                    bands: page.eqCurve
                    ghost: page.eqTwo ? eqRead.data.bands : []
                    labels: page.eqKnown ? eqRead.data.labels || [] : []
                    on: page.eqOther ? !page.eqPast : page.eqOn
                    Accessible.name: qsTr("The ten bands of the equalizer, in decibels") + ". " + page.eqTitle + ". " + page.eqSays
                }
            }
        }
        SetCard {
            id: foldCard
            Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop
            Layout.row: side.pair ? 1 : 2; Layout.column: 0
            visible: libRead.state !== "none"
            heading: qsTr("Library folders")
            tone: page.tone
            SetRow {
                visible: page.folders.length === 0
                icon: "folder"
                title: libRead.state === "" ? qsTr("Reading the folders\u2026") : qsTr("The library could not be read")
                Loader {
                    active: libRead.state !== "" && page.folders.length === 0; visible: active
                    sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; busy: libRead.running; onClicked: libRead.running = true }
                }
            }
            Repeater {
                model: page.folders
                delegate: SetRow {
                    id: folderRow
                    required property var modelData
                    icon: "folder"
                    title: page.tailOf(folderRow.modelData.path)
                    sub: String(folderRow.modelData.path)
                    valueText: folderRow.modelData.there !== true ? qsTr("Not there") : folderRow.modelData.songs === undefined ? qsTr("Not read yet") : Number(folderRow.modelData.songs) > 0 ? page.songs(folderRow.modelData.songs) : qsTr("Empty")
                }
            }
        }
    }
    }

    SetResetRow {
        what: qsTr("Media")
        keys: ["app_media_auto_mixes", "app_media_resume", "app_media_keep_playing", "app_media_repeat"]
    }
}
