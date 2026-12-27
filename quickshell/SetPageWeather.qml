pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Weather. Units write weather.json through weather-io.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "WeatherModel.js" as WM

SetPage {
    id: page
    property var entry: null

    title: qsTr("Weather")
    blurb: qsTr("Your location, units, the sky picture and how often the weather updates.")

    // "Use my location": weather-io.py keeps a first entry in the places list that follows this computer.
    property var hereInfo: ({})
    property bool hereBusy: false
    property string hereError: ""
    readonly property bool hereOn: page.hereInfo.on === true
    readonly property string hereTown: (page.hereInfo.name || "") + (page.hereInfo.admin ? ", " + page.hereInfo.admin : "")

    // the moving sky: the Weather app's own (`Weather.Atmos`), shown here so the strength can be judged while it is set
    readonly property bool skyOn: SettingsStore.boolValue("app_weather_live_sky", true)
    readonly property real skyStrength: Math.max(0.2, Math.min(1, SettingsStore.numberValue("app_weather_atmos", 85) / 100))
    property int skyPick: 4
    readonly property var skyScene: WM.atmosPreview(page.skyPick, WM.moonPhase(Date.now()).p)

    // WHAT IS SAVED (T-0243). One read answers for the units and the location: `weather-io.py here status`, which looks
    // at weather.json and nothing else. (`show` was asked before; with no forecast kept it goes to the internet, and a
    // computer that was only offline was told its settings could not be read.) The helper prints {"ok": false} and still
    // exits 0 when the file cannot be read, so the answer is judged, not the exit code.
    // "" not read yet | "ok" | "bad": a failed read after a good one takes the good one's values away.
    property string savedState: ""
    readonly property bool savedKnown: page.savedState === "ok"
    property string units: ""                  // "imperial" | "metric" | "" (not known)
    property bool pendingUnits: false
    property string wantUnits: ""              // what was asked for, until a read says whether it took
    property bool unitsRefused: false
    readonly property bool failedUnits: page.savedState === "bad"
    readonly property bool probedUnits: page.savedState !== ""

    function io() { return Quickshell.shellPath("weather-io.py"); }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: page.lookAgain()
    Component.onCompleted: hereRead.running = true
    function lookAgain() { page.nowMs = Date.now(); hereRead.running = true; fxFile.reload(); }

    Process {
        id: hereRead
        running: false
        command: ["python3", page.io(), "here", "status"]
        stdout: StdioCollector { id: hereOut }
        onExited: function (code) {
            var j = null;
            try { j = JSON.parse(String(hereOut.text)); } catch (e) { j = null; }
            if (code === 0 && j && j.ok === true && j.here && (j.units === "imperial" || j.units === "metric")) {
                page.hereInfo = j.here;
                page.units = j.units;
                page.savedState = "ok";
                if (page.wantUnits !== "") page.unitsRefused = j.units !== page.wantUnits;
            } else {
                page.hereInfo = ({});
                page.units = "";
                page.savedState = "bad";
                page.unitsRefused = false;
            }
            page.wantUnits = "";
            page.pendingUnits = false;
        }
    }
    Process {
        id: hereSet
        property bool want: true
        running: false
        command: ["python3", page.io(), "here", hereSet.want ? "on" : "off", "--no-alerts"].concat(hereSet.want ? ["--allow"] : [])
        stdout: StdioCollector { id: hereSetOut }
        onExited: function (code) {
            var j = null, lost = hereSet.want ? qsTr("Your location could not be found.") : qsTr("This could not be switched off.");
            page.hereBusy = false;
            try { j = JSON.parse(String(hereSetOut.text)); } catch (e) { j = null; }
            page.hereError = j && j.ok === true ? "" : j && j.error ? String(j.error) : lost;
            hereRead.running = true;
        }
    }

    // `units` turns the saved units over and then fetches a forecast in them: offline the fetch fails although the
    // units did change, and a save that was refused still exits 0. So the file is read again and that answer counts.
    Process {
        id: setUnits
        running: false
        command: ["python3", page.io(), "units"]
        onExited: hereRead.running = true
    }

    ownStage: true

    // ══ THE READING (T-0146): what the page opens on ═════════════════════════════════════════════
    // The weather this computer already holds: the forecast copy the desktop's weather card reads
    // (~/.cache/nyxus/forecast.json), shown with the units, the place and the age it really has. The page asks the
    // internet for nothing: it reads that one file when it opens and when it is shown again. A copy that has grown old
    // is said to be old, first, and drawn faint; with no copy there is no number at all.
    property var fx: null
    property string fxState: ""                // "" not read | "ok" | "none" (no copy was ever kept) | "bad" (there and unreadable)
    property real fxReadMs: 0                  // when the copy was read
    FileView {
        id: fxFile
        path: Quickshell.env("HOME") + "/.cache/nyxus/forecast.json"
        blockLoading: false
        watchChanges: false
        printErrors: false
        onLoaded: {
            var j = null;
            try { j = JSON.parse(fxFile.text()); } catch (e) { j = null; }
            page.fx = j;
            page.fxState = j && typeof j === "object" && (j.ok === true || j.empty === true) ? "ok" : "bad";
            page.fxReadMs = Date.now();
        }
        onLoadFailed: function (error) { page.fx = null; page.fxState = error === FileViewError.FileNotFound ? "none" : "bad"; page.fxReadMs = Date.now(); }
    }
    function dayOf(ms) { var d = new Date(ms); return Math.round(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / 86400000); }
    // the moment the copy is judged from (T-0243): never the one it was read at, or its first day stays "Today" and it never
    // grows old while the page is open. By the quarter hour (every time zone's midnight is on one), and when the page is shown again.
    property real nowMs: Date.now()
    readonly property real wxNow: page.fxReadMs > 0 ? Math.max(page.fxReadMs, Math.floor(page.nowMs / 900000) * 900000) : 0
    SystemClock { id: minute; precision: SystemClock.Minutes; onDateChanged: page.nowMs = Math.max(Date.now(), minute.date.getTime()) }
    readonly property var wx: WM.build(page.fx, {
        now: new Date(page.wxNow), city: "", day: -1, alerts: true,
        h24: Prefs.timeFmt.indexOf("AP") < 0,
        time: function (d) { return Qt.formatTime(d, Prefs.timeFmt); },
        dow: function (i) { return Qt.locale().dayName(i, Locale.ShortFormat); },
        mon: function (i) { return Qt.locale().monthName(i, Locale.ShortFormat); },
        tr: function (t) { return t; } })          // the card's own sentences are not used here: this page writes its own
    readonly property bool wxHas: page.fxReadMs > 0 && page.wx.has === true
    // the place on show, as the file holds it (wind, damp air and sun strength are not in the card's view)
    readonly property var wxCity: {
        if (!page.wxHas) return ({});
        var cs = page.fx.cities || [];
        for (let i = 0; i < cs.length; i++) if (cs[i].active) return cs[i];
        return cs.length > 0 ? cs[0] : page.fx;
    }
    readonly property var wxRaw: page.wxCity.now || ({})
    readonly property real wxAt: Number(page.wxCity.at || (page.fx ? page.fx.at : 0)) || 0
    readonly property string wxAge: page.wxAt > 0 ? Qt.formatDateTime(new Date(page.wxAt * 1000), (page.dayOf(page.wxNow) !== page.dayOf(page.wxAt * 1000) ? "MMM d, " : "") + Prefs.timeFmt) : ""
    // the coming hours' temperatures between their own low and high, for the line
    readonly property var wxLine: {
        var t = page.wxHas && page.wx.trend ? page.wx.trend.temps : [], lo = page.wxHas ? page.wx.trend.lo : null, hi = page.wxHas ? page.wx.trend.hi : null, out = [];
        if (lo === null || hi === null || t.length < 2) return [];
        for (let i = 0; i < t.length; i++) out.push(t[i] === null ? 0.5 : 0.12 + 0.76 * (hi > lo ? (t[i] - lo) / (hi - lo) : 0.5));
        return out;
    }
    // a name somebody else wrote, cut to what a pill can hold (the page's own rows show it whole)
    function brief(s) { s = String(s || ""); return s.length > 34 ? s.slice(0, 33) + "\u2026" : s; }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Weather")
            tone: page.failedUnits || page.fxState === "bad" ? "warn" : !page.wxHas ? "dim" : page.wx.alert !== null && page.wx.alert.level === "warning" ? "bad"
                : page.wx.stale || page.wx.alert !== null ? "warn" : "ok"
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s8
                SetHero.Words {
                    Layout.alignment: Qt.AlignVCenter
                    tone: stage.tone
                    // what is wrong comes first: settings that cannot be read, an old copy, an official alert
                    kicker: page.failedUnits || !page.wxHas || page.wx.stale ? "" : page.wx.alert !== null ? String(page.wx.place) : String(page.wx.admin || "")
                    title: page.failedUnits ? qsTr("Weather settings cannot be read")
                         : page.fxReadMs === 0 || !page.probedUnits ? qsTr("Reading the weather settings")
                         : page.fxState === "bad" ? qsTr("The saved forecast could not be read")
                         : !page.wxHas ? qsTr("No forecast on this computer yet")
                         : page.wx.stale ? qsTr("This forecast is an old copy")
                         : page.wx.alert !== null ? String(page.wx.alert.event) : String(page.wx.place)
                    sub: page.failedUnits ? qsTr("Your units and your place are not known here just now, so neither can be changed")
                       : page.fxReadMs === 0 || !page.probedUnits ? ""
                       : page.fxState === "bad" ? qsTr("The next one the Weather app or the desktop card fetches takes its place")
                       : !page.wxHas ? (page.fx && page.fx.empty === true ? qsTr("Pick a place in Weather.") : qsTr("It appears here once the Weather app or the desktop card has fetched one"))
                       : page.wx.stale ? qsTr("%1 · read %2 · a new one comes when the computer is online").arg(String(page.wx.place)).arg(page.wxAge)
                       : page.wx.alert !== null ? String(page.wx.alert.note)
                       : String(page.wx.text) + (page.wxRaw.feels !== undefined && page.wxRaw.feels !== null ? " \u00b7 " + qsTr("feels %1°").arg(Math.round(page.wxRaw.feels)) : "")
                }
                SetHero.Figure {
                    Layout.alignment: Qt.AlignVCenter
                    px: Theme.typePx(48)
                    opacity: page.wxHas && page.wx.stale ? 0.5 : 1
                    value: page.wxHas && page.wxRaw.temp !== undefined && page.wxRaw.temp !== null ? String(Math.round(page.wxRaw.temp)) : ""
                    unit: "\u00b0" + (page.wxHas && page.wxCity.units ? String(page.wxCity.units.temp || "") : "")
                    caption: page.wxHas ? qsTr("as of %1").arg(page.wxAge) : ""
                }
            }
            // the coming hours: the temperature's line, and under it how likely rain is
            Item {
                visible: page.wxLine.length > 1
                Layout.fillWidth: true
                implicitHeight: 96
                opacity: page.wxHas && page.wx.stale ? 0.5 : 1
                Accessible.role: Accessible.StaticText
                Accessible.name: page.wxHas && page.wx.trend.lo !== null ? qsTr("The coming hours: between %1° and %2°").arg(Math.round(page.wx.trend.lo)).arg(Math.round(page.wx.trend.hi)) : ""
                SetHero.Trace {
                    x: 0; y: 0
                    width: parent.width - 40; height: 72     // the gutter on the right holds the two temperatures
                    grid: 2
                    series: [{ data: page.wxHas ? page.wx.trend.pops : [], max: 100, tone: "low" }, { data: page.wxLine, max: 1, tone: "", fill: true }]
                }
                SetHero.Tag { x: 0; y: 78; text: qsTr("Now"); on: true }
                SetHero.Tag { anchors.horizontalCenter: parent.horizontalCenter; y: 78; text: page.wxHas ? String(page.wx.trend.mid) : "" }
                SetHero.Tag { anchors.right: parent.right; y: 78; text: page.wxHas ? String(page.wx.trend.last) : "" }
                SetHero.Tag { anchors.right: parent.right; y: 2; text: page.wxHas && page.wx.trend.hi !== null ? Math.round(page.wx.trend.hi) + "\u00b0" : "" }
                SetHero.Tag { anchors.right: parent.right; y: 56; text: page.wxHas && page.wx.trend.lo !== null ? Math.round(page.wx.trend.lo) + "\u00b0" : "" }
            }
            // the pills and what stands beside them share a row only while the widest pill fits there: a longer
            // language or larger text puts the actions on a row of their own, and no pill runs under them
            GridLayout {
                id: foot
                Layout.fillWidth: true
                readonly property real widest: {
                    let m = 0;
                    for (let i = 0; i < pills.children.length; ++i)
                        if (pills.children[i].visible) m = Math.max(m, pills.children[i].implicitWidth);
                    return m;
                }
                columns: acts.implicitWidth + foot.widest + Theme.s5 <= foot.width ? 2 : 1
                columnSpacing: Theme.s5
                rowSpacing: Theme.s4
                Flow {
                    id: pills
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s3
                    SetHero.Pill { visible: page.wxHas && page.wxRaw.wind !== undefined && page.wxRaw.wind !== null; label: qsTr("Wind")
                                   value: page.wxHas ? Math.round(Number(page.wxRaw.wind) || 0) + " " + String((page.wxCity.units || {}).wind || "") + (page.wxRaw.dir ? " " + page.wxRaw.dir : "") : "" }
                    SetHero.Pill { visible: page.wxHas && page.wxRaw.humidity !== undefined && page.wxRaw.humidity !== null; label: qsTr("Humidity"); value: page.wxHas ? Math.round(Number(page.wxRaw.humidity) || 0) + " %" : "" }
                    SetHero.Pill { visible: page.wxHas && page.wx.hiLo !== ""; label: qsTr("Today"); value: page.wxHas ? String(page.wx.hiLo) : "" }
                    SetHero.Pill { label: qsTr("Units"); value: !page.savedKnown ? qsTr("Not known") : page.units === "imperial" ? "\u00b0F \u00b7 " + qsTr("wind in mph") : "\u00b0C \u00b7 " + qsTr("wind in km/h"); go: function () { page.reveal(weatherCard); } }
                    SetHero.Pill { label: qsTr("Looks again"); value: Math.round(SettingsStore.numberValue("app_weather_refresh_mins", 60)) + " min"; go: function () { page.reveal(weatherCard); } }
                    SetHero.Pill { label: qsTr("Location"); value: !page.savedKnown ? qsTr("Not known") : page.hereOn ? (page.hereInfo.name ? page.brief(page.hereInfo.name) : qsTr("On")) : qsTr("Off"); tone: page.hereOn ? "ok" : ""; hollow: !page.hereOn; go: function () { page.reveal(weatherCard); } }
                }
                RowLayout {
                    id: acts
                    Layout.alignment: Qt.AlignVCenter | (foot.columns === 2 ? Qt.AlignRight : Qt.AlignLeft)
                    spacing: Theme.s5
                    // the app itself, in its own colour
                    SetHero.Mark { Layout.alignment: Qt.AlignVCenter; Layout.rightMargin: Theme.s3; icon: "nyxus-weather"; name: qsTr("Weather"); visible: stage.wide }
                    Loader { active: page.failedUnits; visible: active; sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; busy: hereRead.running; onClicked: page.lookAgain() } }
                    SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Open Weather"); icon: "cloud"; primary: true; onClicked: Bus.openWeather() }
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Weather")
        icon: "nyxus-weather"
        status: !page.probedUnits ? qsTr("Reading") : page.failedUnits ? qsTr("Unreadable") : (page.pendingUnits ? qsTr("Updating") : qsTr("Ready"))
        level: !page.probedUnits ? -1 : page.failedUnits ? 1 : 0
        live: qsTr("weather")
        subtitle: page.failedUnits ? qsTr("The weather settings could not be read") : ""
        readouts: [
            { label: qsTr("Location"), value: !page.savedKnown ? "—" : page.hereOn ? (page.hereInfo.name || qsTr("On")) : qsTr("Off") },
            { label: qsTr("Units"), value: !page.savedKnown ? "—" : page.units === "imperial" ? "°F" : "°C" },
            { label: qsTr("Wind"), value: !page.savedKnown ? "—" : page.units === "imperial" ? "mph" : "km/h" },
            { label: qsTr("Refresh"), value: String(SettingsStore.value("app_weather_refresh_mins", 60)), unit: "min" },
            { label: qsTr("Sky picture"), value: SettingsStore.value("app_weather_live_sky", true) ? qsTr("On") : qsTr("Off") }
        ]
    }

    SetCard {
        id: weatherCard
        heading: qsTr("Weather")
        tone: page.tone
        // batch 5: a switch with a "°F" label beside it (two trailing items, and a switch cannot say
        // what its other side means). Both sides are named now, as the Hardware app's unit is.
        // weather-io.py `units` flips the setting, so it runs only when the other side is chosen.
        SetRow {
            icon: "temp"
            title: qsTr("Units")
            sub: page.pendingUnits ? qsTr("Changing…")
                 : page.failedUnits ? qsTr("The saved units could not be read")
                 : !page.savedKnown ? qsTr("Reading the weather settings")
                 : (page.units === "imperial" ? qsTr("Temperatures in °F, wind in mph") : qsTr("Temperatures in °C, wind in km/h"))
                   + (page.unitsRefused ? " · " + qsTr("the change was not saved") : "")
            // the helper turns the units over, so it may only run when the ones in use are known
            Loader {
                active: page.savedKnown
                sourceComponent: SetChoice {
                    id: unitsChoice
                    value: page.units === "imperial" ? "imperial" : "metric"
                    options: [
                        { value: "imperial", label: qsTr("Fahrenheit") },
                        { value: "metric",   label: qsTr("Celsius") }
                    ]
                    onChosen: function (v) {
                        unitsChoice.value = Qt.binding(function () { return page.units === "imperial" ? "imperial" : "metric"; });
                        if (v === page.units || setUnits.running || hereRead.running)
                            return;
                        page.pendingUnits = true;
                        page.unitsRefused = false;
                        page.wantUnits = v;
                        setUnits.running = true;
                    }
                }
            }
        }
        SetRow {
            icon: "globe"
            title: qsTr("Use my location")
            sub: page.failedUnits ? qsTr("Whether the weather follows you could not be read")
                 : !page.savedKnown ? qsTr("Reading the weather settings")
                 : page.hereBusy ? qsTr("Finding where you are…")
                 : page.hereError !== "" ? page.hereError
                 : page.hereOn && page.hereTown !== "" ? qsTr("The weather follows you and updates by itself. You are in %1.").arg(page.hereTown)
                 : qsTr("Show the weather where you are and keep it current as you travel. Uses the location service, or your internet address (city level).")
            Loader {
                active: page.savedKnown
                sourceComponent: SetSwitch {
                    checked: page.hereOn
                    pending: page.hereBusy
                    failed: page.hereError !== ""
                    tone: page.tone
                    onToggled: function (v) {
                        if (hereSet.running) return;
                        hereSet.want = v;
                        SettingsStore.setValue("weather_auto_location", v);   // the same choice as Settings > Privacy / first run
                        page.hereBusy = v;
                        page.hereError = "";
                        hereSet.running = true;
                    }
                }
            }
        }
        SetRow {
            icon: "img"
            title: qsTr("Sky picture")
            sub: qsTr("Show the moving sky behind the forecast")
            SetSwitch { key: "app_weather_live_sky"; defaultValue: true }
        }
        SetRow {
            available: page.skyOn
            icon: "nyxus-weather"
            title: qsTr("Sky strength")
            sub: qsTr("How much of the sky shows behind the forecast")
            SetSlider {
                key: "app_weather_atmos"
                defaultValue: 85
                from: 20; to: 100; snap: 5
                suffix: "%"
            }
        }
        SetRow {
            icon: "clock"
            title: qsTr("Refresh every")
            sub: qsTr("How often the weather updates")
            SetSlider {
                key: "app_weather_refresh_mins"
                defaultValue: 60
                from: 10; to: 360; snap: 10
                suffix: " min"
            }
        }
    }

    // ══ THE DAYS AHEAD (T-0243) ═ the same saved forecast, day by day: every day stands on one scale from the coldest
    // to the warmest of them, so a warm spell shows as a step to the right. A tall window shows all the days it has.
    readonly property int dayRows: Math.max(5, Math.min(10, Math.floor((page.height - 1150) / 40)))
    readonly property var wxDays: page.wxHas ? page.wx.days.slice(0, page.dayRows) : []
    SetCard {
        visible: page.fxState !== "" && page.wxDays.length > 0
        heading: qsTr("The days ahead")
        tone: page.tone
        summary: page.wxHas && page.wx.stale ? qsTr("an old copy") : page.wxHas ? String(page.wx.place) : ""
        Item {
            Layout.fillWidth: true
            implicitHeight: dayCol.implicitHeight + 2 * Theme.s5
            opacity: page.wxHas && page.wx.stale ? 0.5 : 1
            Column {
                id: dayCol
                x: Theme.s6; y: Theme.s5
                width: parent.width - 2 * Theme.s6
                Repeater {
                    model: page.wxDays
                    delegate: RowLayout {
                        id: ahead
                        required property var modelData
                        required property int index
                        width: dayCol.width
                        height: 40
                        spacing: Theme.s5
                        Accessible.role: Accessible.StaticText
                        Accessible.name: (ahead.index === 0 && ahead.modelData.label === "Today" ? qsTr("Today") : ahead.modelData.label) + ": " + ahead.modelData.text + ", " + ahead.modelData.lo + " – " + ahead.modelData.hi
                        SetHero.Tag { Layout.preferredWidth: 56; text: ahead.index === 0 && ahead.modelData.label === "Today" ? qsTr("Today") : ahead.modelData.label; on: ahead.index === 0; ink: ahead.index === 0 ? Theme.swText : Theme.swLabel }
                        // the sky in the same coloured signs the Weather app, the widget and the bar's set show (T-0171)
                        Item {
                            implicitWidth: 20; implicitHeight: 20
                            LookIcons.Sign { anchors.centerIn: parent; name: ahead.modelData.icon.replace("-symbolic", ""); box: 20; ink: Theme.swText }
                        }
                        SetHero.Tag { visible: dayCol.width >= 700; Layout.preferredWidth: 110; text: ahead.modelData.text; ink: Theme.swLabel; elide: Text.ElideRight }
                        SetHero.Tag {
                            Layout.preferredWidth: 44
                            horizontalAlignment: Text.AlignRight
                            text: ahead.modelData.popText; ink: ahead.modelData.wet ? Theme.swText : Theme.swHint
                            font.features: ({ "tnum": 1 })
                        }
                        SetHero.Tag { Layout.preferredWidth: 40; horizontalAlignment: Text.AlignRight; text: ahead.modelData.lo; ink: Theme.swLabel; font.features: ({ "tnum": 1 }) }
                        SetHero.Meter { Layout.fillWidth: true; from: ahead.modelData.f0; value: Math.max(ahead.modelData.f0 + 0.01, ahead.modelData.f1); inks: [] }
                        SetHero.Tag { Layout.preferredWidth: 40; text: ahead.modelData.hi; on: true; font.features: ({ "tnum": 1 }) }
                    }
                }
            }
        }
    }

    // Any sky, now, without waiting for the weather. It changes nothing: the app goes on showing the real one.
    SetCard {
        visible: page.skyOn
        heading: qsTr("Sky preview")
        tone: page.tone
        Item {
            width: parent ? parent.width : 0
            implicitHeight: Theme.s5 + 168 + Theme.s4 + skyChips.height + Theme.s5
            Loader {
                id: skyBox
                anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                anchors.topMargin: Theme.s5; anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s5
                height: 168
                active: page.skyOn && page.visible
                sourceComponent: Weather.Atmos {
                    condition: page.skyScene.condition
                    night: page.skyScene.night
                    golden: page.skyScene.golden
                    precip: page.skyScene.precip
                    wind: page.skyScene.wind
                    temp: page.skyScene.temp
                    moon: page.skyScene.moon
                    disc: true
                    strength: page.skyStrength
                    foot: 0.8
                    quiet: 0
                    feather: 18
                    body: Qt.point(0.82, 0.34)
                    run: page.visible && !Theme.stillMotion && !Sys.isPowerSaver
                }
            }
            Text {
                anchors.left: skyBox.left; anchors.leftMargin: Theme.s6
                anchors.bottom: skyBox.bottom; anchors.bottomMargin: Theme.s5
                textFormat: Text.PlainText
                text: skyBox.item && skyBox.item.failed ? qsTr("This computer's graphics cannot draw the moving sky. The app shows a plain drawn one.")
                      : Sys.isPowerSaver ? qsTr("Power saver is on, so the app shows a plain drawn sky.")
                      : Theme.stillMotion ? qsTr("Reduce motion is on, so the sky stands still.") : ""
                color: Theme.swaTextSoft
                font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
            AppSeg {
                id: skyChips
                anchors.top: skyBox.bottom; anchors.topMargin: Theme.s4
                anchors.horizontalCenter: parent.horizontalCenter
                small: true
                tight: true
                options: [
                    { value: 0, label: qsTr("Sunny") },
                    { value: 1, label: qsTr("Clear night") },
                    { value: 2, label: qsTr("Partly cloudy") },
                    { value: 3, label: qsTr("Overcast") },
                    { value: 4, label: qsTr("Rain") },
                    { value: 5, label: qsTr("Storm") },
                    { value: 6, label: qsTr("Snow") },
                    { value: 7, label: qsTr("Fog") }
                ]
                value: page.skyPick
                onSelected: function (v) { page.skyPick = v; }
            }
        }
    }

    SetResetRow {
        what: qsTr("Weather")
        keys: ["app_weather_live_sky", "app_weather_atmos", "app_weather_refresh_mins"]
    }
}
