// Nyxus Suxyn — DROP-BAND (T-0248): the glance of the top drop-down's first page.
//
// The owner, Dec 25: "we need to give the top drop down either better then what it is more
// useful that loaded and has the works and it needs to match weather and sysmon", and the same
// evening, to the plan of two pages: "yeah lets do the top drop down like you said to do".
//
// Two rows on the sheet's one glass, each reading in a Control Board frame:
//   TOP     TODAY     the time large and thin, the day, and what comes next today (Calendar, Reminders)
//           THE SKY   the weather now, large, and the next hours from the Weather app's own cache
//           THE MACHINE   processor, graphics, memory, heat: a figure and its real last minutes
//   MIDDLE  RUNNING NOW   the song with its cover and controls · a script, a copy, a download ·
//                         the updates · the battery when this machine has one
// A click on a reading opens its app (Calendar, Weather, System Monitor, Media, Store).
//
// HOST CONTRACT: like DropGlance it draws and routes nothing of its own — every value and action
// comes from `host` (DropHost.qml live; an invented one in the harness): clockTime clockLong
// nextToday calRead calFailed · wxHas wxTemp wxCond wxHiLo wxKind wxDay wxHours wxOld wxPlace ·
// vit (key name val unit side hist has) netLine · mpHas mpTitle mpSub mpPlaying mpFrac mpTimes
// mpArt mpCanPrev mpCanNext mpToggle() mpPrev() mpNext() · runBusy runExit runMs draftPath
// stopRun() · jobs showJob(j) · battHas battPct battCharging · updCount updChecked updEver
// updRestart · openApp(which). It reads only Theme beside that, starts no process, owns no
// window. Every reading keeps the four faces: a dash before anyone looked, the figure once read,
// the failure said, an old reading named as old — and never an invented curve: a line under two
// real samples says "gathering…" instead of drawing one.
//
// © 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: band

    property var host: null
    property int capH: Theme.lhLabel
    property int gap: Theme.s4
    // the running script's line was clicked: the sheet turns to the editor's page
    signal scriptAsked()

    // ── measures: everything hangs on the text sizes, so Large text grows the rows with the words ──
    readonly property int inX: Theme.s6
    readonly property int inTop: band.capH + Theme.s3
    readonly property int inFoot: Theme.s5
    readonly property bool narrow: band.width < 1380
    readonly property int figPx: Theme.typePx(band.narrow ? 46 : 58)          // the one large reading of a frame
    readonly property int row2: Theme.tLabel + Theme.tCaption + Theme.s4      // a row of two lines (what comes next, a job)
    readonly property int figStack: Math.round(band.figPx * 1.08) + Theme.s2 + Theme.tBody + Theme.s3 + Theme.tCaption + Theme.s2
    readonly property int topBody: Math.max(band.figStack, Theme.tMicro + Theme.s3 + band.row2 * 3)
    readonly property int figDrop: Math.round((band.topBody - band.figStack) / 2)      // the large reading stands in the middle of its frame's height
    readonly property int topH: band.inTop + band.topBody + band.inFoot
    readonly property int runBody: Math.max(56, band.row2 * 2 - Theme.s2)
    readonly property int runH: band.inTop + band.runBody + band.inFoot

    readonly property int _w: Math.max(0, band.width - band.gap * 2)
    readonly property int wToday: Math.round(band._w * 0.30)
    readonly property int wSky: Math.round(band._w * 0.36)
    readonly property int wMachine: band._w - band.wToday - band.wSky

    implicitHeight: band.topH + band.gap + band.runH
    height: implicitHeight

    readonly property color lineInk: Theme.soften(Theme.wineLine, Theme.boardLineA)

    // ── small shared parts, in the sheet's own voice ─────────────────────
    // the one large, thin reading of a frame (the widgets' and the Hardware page's figure)
    component Fig: Text {
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        font.family: Theme.fUiTitle; font.features: ({ "tnum": 1 })
        font.pixelSize: band.figPx
        font.weight: Font.Light
        font.letterSpacing: -band.figPx * 0.025
        color: Theme.swText
    }
    component Micro: Text {
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        font.family: Theme.fUi; font.features: ({ "tnum": 1 })
        font.pixelSize: Theme.tMicro
        font.weight: Font.Medium
        font.letterSpacing: Theme.trackMicro
        color: Theme.swLabel
        elide: Text.ElideRight
    }
    component Body: Text {
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        font.family: Theme.fUi; font.features: ({ "tnum": 1 })
        font.pixelSize: Theme.tLabel
        color: Theme.swBody
        elide: Text.ElideRight
    }
    component Quiet: Body { font.pixelSize: Theme.tCaption; color: Theme.swLabel }
    component Strong: Body { font.pixelSize: Theme.tBody; color: Theme.swText }
    // a hairline between two readings of one frame: the frame's own wine line, never a box in a box
    component VLine: Rectangle { width: Math.max(1, Math.round(Theme.hair)); color: band.lineInk; opacity: 0.55 }
    component HLine: Rectangle { height: Math.max(1, Math.round(Theme.hair)); color: band.lineInk; opacity: 0.55 }

    // a round control of the song (previous, play or pause, next)
    component Ctl: Item {
        id: cb
        property string icon: ""
        property bool can: true
        property int sz: 15
        property string says: ""
        signal pressed()
        width: Math.max(24, cb.sz + Theme.s4); height: width
        Accessible.role: Accessible.Button
        Accessible.name: cb.says
        Rectangle { anchors.fill: parent; radius: width / 2; color: Theme.swSoft(Theme.washInk, cbHov.hovered && cb.can ? 0.10 : 0) }
        SetGlyph { anchors.centerIn: parent; mx: Theme.mx; plain: true; name: cb.icon; size: cb.sz; color: cb.can ? Theme.swText : Theme.swLabel }
        HoverHandler { id: cbHov; cursorShape: cb.can ? Qt.PointingHandCursor : Qt.ArrowCursor }
        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: if (cb.can) cb.pressed() }
    }

    // ══ TODAY · the time, the day, and what comes next ════════════════════
    BoardFrame {
        id: fToday
        objectName: "dropToday"
        x: 0; y: 0
        width: band.wToday; height: band.topH
        capH: band.capH
        title: qsTr("Today")
        note: band.host && band.host.calFailed ? qsTr("CALENDAR UNREAD") : ""
        noteColor: Theme.lmHot
        level: band.host && band.host.calFailed ? 1 : 0
        lit: todayHov.hovered
        HoverHandler { id: todayHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: if (band.host) band.host.openApp("calendar") }
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Today · opens the Calendar")

        // "9:58 AM": the figures large, the half of the day small beside them
        readonly property var clk: /^([0-9:.\s]*[0-9])\s*(.*)$/.exec(band.host ? String(band.host.clockTime) : "") || ["", "—", ""]
        readonly property int leftW: Math.min(Math.round(fToday.width * 0.52), Math.ceil(Math.max(timeFig.implicitWidth + (apm.visible ? apm.implicitWidth + Theme.s2 : 0), dayLine.implicitWidth)))
        Item {
            id: todayLeft
            x: band.inX; y: band.inTop + band.figDrop
            width: fToday.leftW; height: band.figStack
            Fig { id: timeFig; objectName: "dropClock"; x: -Math.round(band.figPx * 0.04); y: -Math.round(band.figPx * 0.12); text: fToday.clk[1] }
            Quiet { id: apm; visible: text !== ""; x: timeFig.x + timeFig.implicitWidth + Theme.s2; y: timeFig.y + timeFig.baselineOffset - baselineOffset; text: fToday.clk[2]; font.pixelSize: Theme.tHead }
            Strong { id: dayLine; y: Math.round(band.figPx * 1.08) + Theme.s2; width: parent.width; text: band.host ? (band.host.clockLong || band.host.clockDate) : "" }
            Quiet {
                y: dayLine.y + Theme.tBody + Theme.s3; width: parent.width
                text: band.host && band.host.clockWeek > 0 ? qsTr("Week %1").arg(band.host.clockWeek) : ""
            }
        }
        VLine { id: todayCut; x: band.inX + fToday.leftW + Theme.s5; y: band.inTop + Theme.s1; height: band.topBody - Theme.s2 }
        // what comes next today: the calendar's remaining events and the reminders due, with a dead
        // helper SAID and an unread calendar a dash — never an empty day invented for either
        Item {
            id: nextBox
            x: todayCut.x + Theme.s5; y: band.inTop
            width: fToday.width - x - band.inX; height: band.topBody
            readonly property bool tight: nextBox.width < Theme.typePx(210)
            Micro { id: nextCap; text: qsTr("NEXT"); width: parent.width }
            Column {
                y: Theme.tMicro + Theme.s3
                width: parent.width
                Repeater {
                    model: band.host ? band.host.nextToday.slice(0, Math.max(1, Math.floor((band.topBody - Theme.tMicro - Theme.s3) / band.row2))) : []
                    delegate: Item {
                        id: evRow
                        required property var modelData
                        width: nextBox.width; height: band.row2
                        Rectangle { y: Theme.s1; width: 2; height: parent.height - Theme.s3; radius: 1; color: evRow.modelData.colour ? evRow.modelData.colour : Theme.wineGraph }
                        Body { x: Theme.s4; width: parent.width - x - (nextBox.tight ? 0 : evTime.implicitWidth + Theme.s3); text: evRow.modelData.title; color: Theme.swText }
                        Body { id: evTime; visible: !nextBox.tight; anchors.right: parent.right; text: evRow.modelData.time; elide: Text.ElideNone }
                        Quiet { x: Theme.s4; y: Theme.tLabel + Theme.s1; width: parent.width - x
                                text: nextBox.tight ? evRow.modelData.time : (evRow.modelData.away || "") }
                    }
                }
            }
            Body {
                objectName: "dropNextNone"
                visible: !!band.host && band.host.nextToday.length === 0
                y: Theme.tMicro + Theme.s3; width: parent.width
                wrapMode: Text.WordWrap; maximumLineCount: 3
                color: band.host && band.host.calFailed ? Theme.swBody : Theme.swLabel
                text: !band.host ? "" : band.host.calFailed ? qsTr("The calendar could not be read.")
                    : band.host.calRead ? qsTr("Your day is clear from here.") : "—"
            }
        }
    }

    // ══ THE SKY · now, and the next hours, from the Weather app's own cache ═
    BoardFrame {
        id: fSky
        objectName: "dropSky"
        x: band.wToday + band.gap; y: 0
        width: band.wSky; height: band.topH
        capH: band.capH
        title: qsTr("The sky")
        readonly property bool has: !!band.host && band.host.wxHas
        note: !fSky.has ? qsTr("NO FORECAST YET") : band.host.wxOld ? band.host.wxOld : (band.host.wxPlace || "")
        noteColor: fSky.has && band.host.wxOld ? Theme.lmHot : Theme.swaTextLabel
        lit: skyHov.hovered
        HoverHandler { id: skyHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: if (band.host) band.host.openApp("weather") }
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("The sky · opens Weather")

        readonly property int signBox: Math.round(band.figPx * 0.78)
        readonly property int leftW: Math.min(Math.round(fSky.width * 0.42), Math.ceil(Math.max(skyFig.x + skyFig.implicitWidth, condLine.implicitWidth, hiLo.implicitWidth)))
        Item {
            x: band.inX; y: band.inTop + band.figDrop
            width: fSky.leftW; height: band.figStack
            Item {
                id: skySign
                visible: fSky.has
                y: Math.round((band.figPx * 0.96 - fSky.signBox) / 2); width: fSky.signBox; height: fSky.signBox
                LookIcons.Sign { id: sky2; visible: sky2.drawn; name: fSky.has ? LookIcons.weatherName(band.host.wxKind, band.host.wxDay) : ""; box: fSky.signBox; ink: Theme.swaTextValue }
                DropMark { visible: !sky2.drawn; kind: band.host ? band.host.wxKind : "clouds"; day: band.host ? band.host.wxDay : true; sz: fSky.signBox }
            }
            Fig { id: skyFig; objectName: "dropTemp"; x: fSky.has ? fSky.signBox + Theme.s5 : -Math.round(band.figPx * 0.04); y: -Math.round(band.figPx * 0.12); text: fSky.has ? band.host.wxTemp : "—" }
            Strong { id: condLine; y: Math.round(band.figPx * 1.08) + Theme.s2; width: parent.width; text: fSky.has ? band.host.wxCond : qsTr("No forecast") }
            Quiet { id: hiLo; y: condLine.y + Theme.tBody + Theme.s3; width: parent.width; text: fSky.has ? band.host.wxHiLo : "" }
        }
        VLine { id: skyCut; x: band.inX + fSky.leftW + Theme.s5; y: band.inTop + Theme.s1; height: band.topBody - Theme.s2 }
        // the next hours: the hour, its sky, its degrees and the chance of rain — the Weather app's strip in little
        Row {
            id: hoursRow
            objectName: "dropHours"
            visible: fSky.has && band.host.wxHours.length > 0
            x: skyCut.x + Theme.s4; y: band.inTop
            width: fSky.width - x - Theme.s5; height: band.topBody
            readonly property int n: band.host ? Math.min(band.host.wxHours.length, Math.max(3, Math.floor(hoursRow.width / Theme.typePx(46)))) : 0
            Repeater {
                model: band.host ? band.host.wxHours.slice(0, hoursRow.n) : []
                delegate: Item {
                    id: hr
                    required property var modelData
                    required property int index
                    width: Math.floor(hoursRow.width / Math.max(1, hoursRow.n)); height: hoursRow.height
                    readonly property int box: Math.round(Theme.tTitle * 1.2)
                    readonly property int stackH: Theme.tMicro + Theme.s3 + hr.box + Theme.s3 + Theme.tBody + Theme.s3 + 3 + Theme.s2 + Theme.tMicro
                    Item {
                        y: Math.max(0, Math.round((hr.height - hr.stackH) / 2)); width: parent.width; height: hr.stackH
                        Micro { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: hr.index === 0 ? qsTr("NOW") : band.hourWord(hr.modelData.h) }
                        Item {
                            y: Theme.tMicro + Theme.s3; x: Math.round((parent.width - hr.box) / 2); width: hr.box; height: hr.box
                            LookIcons.Sign { id: hs; visible: hs.drawn; name: LookIcons.weatherName(hr.modelData.kind, hr.modelData.day); box: hr.box; ink: Theme.swaTextValue }
                            DropMark { visible: !hs.drawn; kind: hr.modelData.kind; day: hr.modelData.day; sz: hr.box }
                        }
                        Strong { y: Theme.tMicro + Theme.s3 + hr.box + Theme.s3; width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideNone; text: hr.modelData.temp + "°" }
                        MbBar { y: Theme.tMicro + Theme.s3 + hr.box + Theme.s3 + Theme.tBody + Theme.s3 + 1; x: Theme.s4; width: parent.width - Theme.s4 * 2; height: 3; meter: true; value: hr.modelData.pop / 100 }
                        Micro { y: hr.stackH - Theme.tMicro; width: parent.width; horizontalAlignment: Text.AlignHCenter; font.letterSpacing: 0; text: hr.modelData.pop > 0 ? hr.modelData.pop + "%" : qsTr("dry") }
                    }
                }
            }
        }
        Body {
            visible: !hoursRow.visible
            x: skyCut.x + Theme.s5; y: band.inTop; width: fSky.width - x - band.inX; height: band.topBody
            verticalAlignment: Text.AlignVCenter; wrapMode: Text.WordWrap; maximumLineCount: 3
            color: Theme.swLabel
            text: fSky.has ? qsTr("The next hours are not in this forecast.") : qsTr("Open Weather to pick a place: the sky and its next hours stand here after that.")
        }
    }
    // "10 AM" / "14:00": the hour as the clock above writes its own
    function hourWord(h) {
        var n = Number(h) || 0;
        if (band.host && /AM|PM|am|pm/.test(String(band.host.clockTime))) return (n % 12 === 0 ? 12 : n % 12) + (n < 12 ? " AM" : " PM");
        return (n < 10 ? "0" : "") + n + ":00";
    }

    // ══ THE MACHINE · a figure and its real last minutes, as System Monitor draws them ══
    BoardFrame {
        id: fVit
        objectName: "dropMachine"
        x: band.wToday + band.wSky + band.gap * 2; y: 0
        width: band.wMachine; height: band.topH
        capH: band.capH
        title: qsTr("The machine")
        note: band.host && band.host.netLine ? band.host.netLine : ""
        lit: vitHov.hovered
        HoverHandler { id: vitHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: if (band.host) band.host.openApp("sysmon") }
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("The machine · opens System Monitor")

        readonly property var cells: {
            var out = [], v = band.host ? band.host.vit : [];
            for (var i = 0; i < v.length; i++) if (v[i].has === true) out.push(v[i]);
            return out;
        }
        readonly property int cols: fVit.cells.length > 2 ? 2 : Math.max(1, fVit.cells.length)
        readonly property int rows: Math.max(1, Math.ceil(fVit.cells.length / fVit.cols))
        readonly property real cellW: (fVit.width - band.inX * 2) / fVit.cols
        readonly property real cellH: band.topBody / fVit.rows
        Repeater {
            model: fVit.cells
            delegate: Item {
                id: vr
                required property var modelData
                required property int index
                objectName: "dropVit-" + vr.modelData.key
                readonly property int cx: vr.index % fVit.cols
                readonly property int cy: Math.floor(vr.index / fVit.cols)
                // not read yet (or no sensor): a dash, never a zero
                readonly property bool unread: vr.modelData.read === false
                readonly property var hist: vr.modelData.hist || []
                x: band.inX + Math.round(vr.cx * fVit.cellW) + (vr.cx > 0 ? Theme.s5 : 0)
                y: band.inTop + Math.round(vr.cy * fVit.cellH) + (vr.cy > 0 ? Theme.s2 : 0)
                width: Math.round(fVit.cellW) - Theme.s5; height: Math.round(fVit.cellH) - Theme.s2
                Micro { id: vName; text: String(vr.modelData.name).toUpperCase(); width: Math.min(implicitWidth, vr.width) }
                Micro { x: vName.width + Theme.s3; width: Math.max(0, vr.width - x); text: vr.modelData.side || ""; font.letterSpacing: 0; horizontalAlignment: Text.AlignRight }
                Text {
                    id: vFig
                    y: Theme.tMicro + Theme.s2
                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                    text: vr.unread ? "—" : String(vr.modelData.val)
                    font.family: Theme.fUiTitle; font.features: ({ "tnum": 1 })
                    font.pixelSize: Math.min(Theme.typePx(26), Math.max(Theme.tTitle, Math.round(vr.height - Theme.tMicro - Theme.s3)))
                    font.weight: Font.Light
                    color: Theme.swText
                }
                Quiet { visible: !vr.unread; x: vFig.implicitWidth + Theme.s1; y: vFig.y + vFig.baselineOffset - baselineOffset; text: vr.modelData.unit; elide: Text.ElideNone }
                // the real last minutes: the system's one small graph (SetSpark: the wine line, the bright point at now)
                SetSpark {
                    id: vSpark
                    readonly property int from: Math.round(Math.max(vr.width * 0.36, vFig.implicitWidth + Theme.s9))
                    visible: !vr.unread && vr.hist.length >= 2
                    x: vSpark.from; y: Theme.tMicro + Theme.s3
                    width: vr.width - vSpark.from; height: vr.height - y
                    values: vr.hist
                    lo: vr.modelData.key === "temp" ? 20 : 0
                    hi: 100
                    hot: vr.modelData.key === "temp" && vr.modelData.val >= 85
                    lineWidth: 1.25
                }
                Micro {
                    visible: !vSpark.visible
                    x: vSpark.from; y: vFig.y; width: vr.width - x; height: vFig.height
                    horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter
                    text: vr.unread ? (vr.modelData.key === "temp" && band.host && band.host.vitRead ? qsTr("no sensor read") : qsTr("not read yet")) : qsTr("gathering…")
                }
            }
        }
        VLine { visible: fVit.cols > 1; x: band.inX + Math.round(fVit.cellW); y: band.inTop + Theme.s1; height: band.topBody - Theme.s2 }
        HLine { visible: fVit.rows > 1; x: band.inX; y: band.inTop + Math.round(fVit.cellH); width: fVit.width - band.inX * 2 }
    }

    // ══ RUNNING NOW · the song with its controls, the jobs, the updates, the battery ═
    BoardFrame {
        id: fNow
        objectName: "dropRunning"
        x: 0; y: band.topH + band.gap
        width: band.width; height: band.runH
        capH: band.capH
        title: qsTr("Running now")
        // what the two lines of the jobs do not hold is counted, never dropped in silence
        note: jobsBox.rows.length > jobsBox.fit ? qsTr("+ %1 MORE RUNNING").arg(jobsBox.rows.length - jobsBox.fit) : ""
        pool: false

        readonly property bool batt: !!band.host && band.host.battHas
        readonly property int inner: fNow.width - band.inX * 2
        readonly property int wSong: Math.round(fNow.inner * 0.40)
        readonly property int wBatt: fNow.batt ? Math.round(fNow.inner * 0.14) : 0
        readonly property int wUpd: Math.round(fNow.inner * (fNow.batt ? 0.17 : 0.22))
        readonly property int wJobs: fNow.inner - fNow.wSong - fNow.wUpd - fNow.wBatt

        // ── the song: its cover, its name, real controls, where it is ──
        Item {
            id: song
            objectName: "dropSong"
            x: band.inX; y: band.inTop
            width: fNow.wSong - Theme.s6; height: band.runBody
            readonly property bool has: !!band.host && band.host.mpHas
            HoverHandler { id: songHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: if (band.host) band.host.openApp("media") }
            Accessible.role: Accessible.Button
            Accessible.name: song.has ? qsTr("Now playing · opens Media") : qsTr("Nothing playing · opens Media")
            // the cover as the Media app shows it (MediaCover: whole, square, a drawn sleeve when a song has none)
            Item {
                id: cover
                width: band.runBody; height: band.runBody
                MediaCover {
                    visible: song.has
                    anchors.fill: parent
                    art: song.has ? band.host.mpArt : ""
                    title: song.has ? band.host.mpTitle : ""
                    artist: song.has ? band.host.mpSub : ""
                    lift: 0; hold: true; words: false
                }
                Rectangle {
                    visible: !song.has
                    anchors.fill: parent
                    color: "transparent"
                    border.width: Math.max(1, Math.round(Theme.hair)); border.color: Theme.soften(Theme.wineLine, songHov.hovered ? 1 : 0.6)
                    EmptyArt { visible: has; anchors.centerIn: parent; name: "music"; size: Math.round(band.runBody * 0.8) }
                }
            }
            Strong { id: sTitle; x: cover.width + Theme.s5; width: ctl.x - x - Theme.s4; text: song.has ? band.host.mpTitle : qsTr("Nothing playing") ; color: song.has ? Theme.swText : Theme.swBody }
            Quiet { x: sTitle.x; y: Theme.tBody + Theme.s2; width: sTitle.width; text: song.has ? band.host.mpSub : qsTr("Open Media to start something") }
            Row {
                id: ctl
                visible: song.has
                anchors.right: parent.right
                y: Math.round((Theme.tBody + Theme.tCaption + Theme.s2 - height) / 2)
                spacing: Theme.s5
                Ctl { objectName: "dropPrev"; icon: "media-skip-backward-symbolic"; says: qsTr("Previous"); can: song.has && band.host.mpCanPrev; onPressed: band.host.mpPrev() }
                Ctl { objectName: "dropPlay"; icon: song.has && band.host.mpPlaying ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"; says: song.has && band.host.mpPlaying ? qsTr("Pause") : qsTr("Play"); sz: 18; onPressed: band.host.mpToggle() }
                Ctl { objectName: "dropNext"; icon: "media-skip-forward-symbolic"; says: qsTr("Next"); can: song.has && band.host.mpCanNext; onPressed: band.host.mpNext() }
            }
            MbBar {
                visible: song.has && band.host.mpFrac >= 0
                x: sTitle.x; y: band.runBody - Theme.tMicro - Theme.s2 - 3
                width: parent.width - x; height: 3
                meter: true; value: song.has ? Math.max(0, band.host.mpFrac) : 0
            }
            Micro { visible: song.has; x: sTitle.x; y: band.runBody - Theme.tMicro; width: parent.width - x; horizontalAlignment: Text.AlignRight; font.letterSpacing: 0; text: song.has ? band.host.mpTimes : "" }
        }
        VLine { x: band.inX + fNow.wSong; y: band.inTop + Theme.s1; height: band.runBody - Theme.s2 }

        // ── a script, a copy, a download: what works on while you look ──
        Item {
            id: jobsBox
            objectName: "dropJobs"
            x: band.inX + fNow.wSong + Theme.s6; y: band.inTop
            width: fNow.wJobs - Theme.s6 * 2; height: band.runBody
            readonly property bool script: !!band.host && (band.host.runBusy === true || band.host.runExit >= 0)
            readonly property var rows: {
                var out = [], h = band.host;
                if (!h) return out;
                if (jobsBox.script) {
                    var p = String(h.draftPath || ""), nm = p.slice(p.lastIndexOf("/") + 1) || qsTr("script");
                    out.push({ kind: "script", name: qsTr("Script · %1").arg(nm),
                               line: h.runBusy ? qsTr("running…") : (h.runExit === 0 ? qsTr("finished · exit 0") : qsTr("failed · exit %1").arg(h.runExit)) + (h.runMs > 0 ? "  ·  " + (h.runMs / 1000).toFixed(2) + " s" : ""),
                               busy: h.runBusy === true, bad: !h.runBusy && h.runExit !== 0 });
                }
                var j = h.jobs || [];
                for (var i = 0; i < j.length; i++) out.push({ kind: j[i].kind, name: j[i].name, line: j[i].line, busy: true, bad: false, job: j[i] });
                return out;
            }
            readonly property int fit: Math.max(1, Math.floor((band.runBody + Theme.s2) / band.row2))
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                Repeater {
                    model: jobsBox.rows.slice(0, jobsBox.fit)
                    delegate: Item {
                        id: jr
                        required property var modelData
                        width: jobsBox.width; height: band.row2
                        Rectangle { y: Theme.s1; width: 2; height: parent.height - Theme.s3; radius: 1; color: jr.modelData.bad ? Theme.lmBad : jr.modelData.busy ? Theme.meterCopper : Theme.wineGraph }
                        Body { x: Theme.s4; width: parent.width - x - (stopBtn.visible ? stopBtn.width + Theme.s3 : 0); text: jr.modelData.name; color: Theme.swText; font.underline: jrHov.hovered }
                        Quiet { x: Theme.s4; y: Theme.tLabel + Theme.s1; width: parent.width - x; text: jr.modelData.line; color: jr.modelData.bad ? Theme.lmBad : Theme.swLabel }
                        HoverHandler { id: jrHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: { if (jr.modelData.kind === "script") band.scriptAsked(); else if (band.host) band.host.showJob(jr.modelData.job); } }
                        AppGhost {
                            id: stopBtn
                            visible: jr.modelData.kind === "script" && jr.modelData.busy
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            compact: true; danger: true
                            mark: qsTr("Stop")
                            onTapped: if (band.host) band.host.stopRun()
                        }
                    }
                }
            }
            Column {
                visible: jobsBox.rows.length === 0
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                spacing: Theme.s1
                Body { width: parent.width; text: qsTr("Nothing is working in the background") }
                Quiet { width: parent.width; text: qsTr("A script, a copy or a download shows here while it runs") }
            }
        }
        VLine { x: band.inX + fNow.wSong + fNow.wJobs; y: band.inTop + Theme.s1; height: band.runBody - Theme.s2 }

        // ── the updates: the count when some wait, when it was last looked otherwise ──
        Item {
            id: updBox
            objectName: "dropUpdates"
            x: band.inX + fNow.wSong + fNow.wJobs + Theme.s6; y: band.inTop
            width: fNow.wUpd - Theme.s6 * (fNow.batt ? 2 : 1); height: band.runBody
            readonly property int n: band.host ? band.host.updCount : 0
            HoverHandler { id: updHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: if (band.host) band.host.openApp("store") }
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Updates · opens the Store")
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                spacing: Theme.s1
                Micro { width: parent.width; text: qsTr("UPDATES") }
                // updChecked is a fragment made for a "checked " prefix (UpdateWatch TRK-3538): it never
                // stands alone here, and no count is read off a check that never ran
                Strong {
                    width: parent.width
                    font.underline: updHov.hovered
                    color: updBox.n > 0 || (band.host && band.host.updRestart) ? Theme.swText : Theme.swBody
                    text: !band.host ? "" : band.host.updRestart ? qsTr("Restart to finish")
                        : updBox.n > 0 ? (updBox.n === 1 ? qsTr("1 ready to install") : qsTr("%1 ready to install").arg(updBox.n))
                        : band.host.updEver ? qsTr("Up to date") : qsTr("Not checked yet")
                }
                Quiet { width: parent.width; text: band.host && band.host.updEver ? qsTr("checked %1").arg(band.host.updChecked) : "" ; visible: text !== "" }
            }
        }
        VLine { visible: fNow.batt; x: band.inX + fNow.wSong + fNow.wJobs + fNow.wUpd; y: band.inTop + Theme.s1; height: band.runBody - Theme.s2 }

        // ── the battery, when this machine has one ──
        Item {
            id: battBox
            objectName: "dropBattery"
            visible: fNow.batt
            x: band.inX + fNow.wSong + fNow.wJobs + fNow.wUpd + Theme.s6; y: band.inTop
            width: fNow.wBatt - Theme.s6; height: band.runBody
            readonly property bool low: fNow.batt && band.host.battPct <= 12 && !band.host.battCharging
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                spacing: Theme.s2
                Item {
                    width: parent.width; height: Theme.tBody + 2
                    Micro { anchors.verticalCenter: parent.verticalCenter; width: parent.width * 0.55; text: qsTr("BATTERY") }
                    Strong { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideNone; text: fNow.batt ? band.host.battPct + "%" : "" }
                }
                MbBar { width: parent.width; height: 3; meter: true; value: fNow.batt ? band.host.battPct / 100 : 0; full: battBox.low }
                Quiet { width: parent.width; color: battBox.low ? Theme.lmBad : Theme.swLabel; text: !fNow.batt ? "" : band.host.battCharging ? qsTr("Charging") : battBox.low ? qsTr("Low · plug in soon") : qsTr("On battery") }
            }
        }
    }
}
