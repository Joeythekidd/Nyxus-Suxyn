pragma ComponentBehavior: Bound
// Nyxus Suxyn — WEATHER. Luxury glass: sky hero, AppCards, 24h, week.
// Open-Meteo via weather-io / weather.json. Magma pip on WEATHER only.
// Units from the file. Live sky and refresh interval from Settings.
import Quickshell
import Quickshell.Io
import QtQuick
import "./appkit"
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Weather")
    iconName: "nyxus-weather"
    subtitleText: win.hasPlace ? win.shownName : qsTr("Search for a city")
    open: Bus.weatherOpen
    onDismissed: Bus.weatherOpen = false
    implicitWidth: 1020
    implicitHeight: 780
    minimumSize: Qt.size(820, 600)

    property string placeName: ""
    property string admin: ""
    // Saved place from ~/.config/nyxus/weather.json, shown at once (before and
    // without any forecast, e.g. offline). placeName/admin take over on a forecast.
    property string confName: ""
    property string confAdmin: ""
    property bool offline: false
    readonly property string shownName: win.placeName.length ? win.placeName : win.confName
    readonly property string shownAdmin: win.placeName.length ? win.admin : win.confAdmin
    readonly property bool hasPlace: win.shownName.length > 0
    property string units: "imperial"
    property var places: []
    property var hours: []
    property var days: []
    property var temp: null
    property var feel: null
    property string label: ""
    property string unit: "°F"
    property var wind: null
    property string wunit: "mph"
    property var gust: null
    property var hum: null
    property var press: null
    property var uv: null
    property var aqi: null
    property var cloud: null
    property string sunrise: ""
    property string sunset: ""
    property string status: qsTr("Search for a city to begin.")
    property string query: ""
    property bool fetching: false
    property real skyPhase: 0
    property int nowMin: 0

    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property color iceFocus: Theme.stateLayer[0]

    readonly property bool liveSky: SettingsStore.boolValue("app_weather_live_sky", true)
    readonly property int refreshMins: Math.max(10, Math.round(SettingsStore.numberValue("app_weather_refresh_mins", 60)))

    readonly property real tempFill: {
        if (win.temp === null || win.temp === undefined || win.temp === "")
            return -1;
        var t = Number(win.temp);
        if (isNaN(t))
            return -1;
        if (win.units === "metric")
            return Math.max(0, Math.min(1, (t + 15) / 50));
        return Math.max(0, Math.min(1, (t - 5) / 95));
    }
    readonly property bool hasSun: win.sunrise.length >= 16 && win.sunset.length >= 16
    readonly property real sunT: {
        var sr = win.mins(win.sunrise);
        var ss = win.mins(win.sunset);
        if (sr < 0 || ss <= sr)
            return -1;
        return Math.max(0, Math.min(1, (win.nowMin - sr) / (ss - sr)));
    }
    readonly property int sunIdx: win.sunT < 0 ? -1 : Math.round(win.sunT * 12)
    readonly property string where: win.hasPlace
        ? (win.shownName + (win.shownAdmin.length ? (", " + win.shownAdmin) : ""))
        : qsTr("No place set")
    readonly property string bulletin: {
        if (!win.placeName.length || win.temp === null || win.temp === undefined)
            return "";
        var s = win.placeName + ". " + win.label + ", " + win.temp + win.unit;
        if (win.feel !== null && win.feel !== undefined)
            s += ", feels like " + win.feel;
        if (win.wind !== null && win.wind !== undefined)
            s += ". Wind " + win.wind + " " + win.wunit;
        return s + ".";
    }

    function io() { return Quickshell.shellPath("weather-io.py"); }
    function loadConf() {
        try {
            var c = JSON.parse(confWatch.text());
            var p0 = (!c.name && c.places && c.places.length) ? c.places[0] : null;
            win.confName = c.name || (p0 ? (p0.name || "") : "");
            win.confAdmin = c.admin || (p0 ? (p0.admin || "") : "");
        } catch (e) {
            win.confName = "";
            win.confAdmin = "";
        }
    }
    function failed(msg) {
        win.fetching = false;
        win.offline = win.hasPlace;
        win.status = win.hasPlace
            ? qsTr("Couldn't fetch the forecast — showing %1. Check your connection and tap Refresh.").arg(win.shownName)
            : (msg || qsTr("Could not update."));
    }
    function apply(j) {
        if (!j) return;
        if (j.empty) {
            win.placeName = "";
            win.admin = "";
            win.temp = null;
            win.hours = [];
            win.days = [];
            win.places = j.places || [];
            win.offline = false;
            win.status = qsTr("Search for a city to begin.");
            return;
        }
        if (j.ok === false) {
            // "no city yet" is not an outage; anything else keeps the place
            if (win.hasPlace && j.error !== "Search for a city to begin.")
                win.failed(j.error);
            else
                win.status = j.error || qsTr("Could not update.");
            return;
        }
        win.offline = false;
        win.placeName = j.name || "";
        win.admin = j.admin || "";
        win.units = j.units || win.units;
        win.places = j.places || [];
        win.temp = j.temp;
        win.feel = j.feel;
        win.label = j.label || "";
        win.unit = j.unit || (win.units === "imperial" ? "°F" : "°C");
        win.wind = j.wind;
        win.wunit = j.wunit || (win.units === "imperial" ? "mph" : "km/h");
        win.gust = j.gust;
        win.hum = j.hum;
        win.press = j.press;
        win.uv = j.uv;
        win.aqi = j.aqi;
        win.cloud = j.cloud;
        win.sunrise = j.sunrise || "";
        win.sunset = j.sunset || "";
        win.hours = j.hours || [];
        win.days = j.days || [];
        win.status = (j.cached ? qsTr("Last reading") : qsTr("Updated"))
                     + (j.at ? ("  ·  " + j.at) : "");
    }
    function run(op) {
        wxProc.command = ["python3", win.io(), op];
        wxProc.running = false;
        wxProc.running = true;
    }
    function speakBulletin() {
        if (!win.bulletin.length) return;
        speakProc.running = false;
        speakProc.running = true;
        win.status = win.bulletin;
    }
    function searchCity() {
        var q = win.query.trim();
        if (!q.length) return;
        win.fetching = true;
        wxProc.command = ["python3", win.io(), "search", q];
        wxProc.running = false;
        wxProc.running = true;
    }
    function n(v) {
        if (v === null || v === undefined || v === "") return "—";
        return Math.round(Number(v));
    }
    function clock(iso) {
        if (!iso || iso.length < 16) return "—";
        return iso.substring(11, 16);
    }
    function weekday(iso) {
        if (!iso) return "";
        var d = new Date(iso + "T12:00:00");
        return Qt.formatDate(d, "ddd");
    }
    function mins(iso) {
        if (!iso || iso.length < 16) return -1;
        var h = Number(iso.substring(11, 13));
        var m = Number(iso.substring(14, 16));
        if (isNaN(h) || isNaN(m)) return -1;
        return h * 60 + m;
    }
    function stampNow() {
        var d = new Date();
        win.nowMin = d.getHours() * 60 + d.getMinutes();
    }

    onOpenChanged: if (open) {
        win.stampNow();
        win.run("show");
        fetchTimer.restart();
    }

    Timer {
        id: fetchTimer
        interval: 400
        repeat: false
        onTriggered: {
            win.fetching = true;
            win.run("fetch");
        }
    }
    Timer {
        id: pollTimer
        interval: win.refreshMins * 60 * 1000
        running: win.open
        repeat: true
        onTriggered: {
            win.fetching = true;
            win.run("fetch");
        }
    }
    Timer {
        id: sunTimer
        interval: 30000
        running: win.open
        repeat: true
        onTriggered: win.stampNow()
    }
    Timer {
        id: skyTimer
        interval: 80
        running: win.liveSky && win.open
        repeat: true
        onTriggered: win.skyPhase = (win.skyPhase + 0.003) % 1
    }

    IpcHandler {
        target: "weather"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.weatherOpen = true; win.stampNow(); win.run("show"); fetchTimer.restart(); return "weather"; }
        function dismiss(): string { Bus.weatherOpen = false; return "hidden"; }
    }

    Process {
        id: wxProc
        running: false
        command: ["python3", win.io(), "show"]
        onExited: function (code) { if (code !== 0) { win.failed(); console.warn("[Weather] io exited code " + code); } }
        stdout: StdioCollector {
            onStreamFinished: {
                win.fetching = false;
                try { win.apply(JSON.parse(String(this.text))); }
                catch (e) { win.failed(); }
            }
        }
    }
    Process {
        id: speakProc
        running: false
        command: ["python3", win.io(), "speak"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.text) win.status = j.text;
                    else if (j.error) win.status = j.error;
                } catch (e) { }
            }
        }
    }

    FileView {
        id: confWatch
        path: (Quickshell.env("HOME") || "") + "/.config/nyxus/weather.json"
        watchChanges: true
        printErrors: false
        onLoaded: win.loadConf()
        onLoadFailed: { win.confName = ""; win.confAdmin = ""; }
        onFileChanged: {
            confWatch.reload();
            if (win.open && !wxProc.running) {
                win.fetching = true;
                win.run("fetch");
            }
        }
    }

    component Ghost: SetButton {
        id: g
        property string mark: ""
        property bool on: false
        signal tapped()
        text: g.mark
        small: true
        ghost: !g.on
        onClicked: g.tapped()
    }

    function iconFor(label) {
        var l = String(label || "").toLowerCase();
        if (l.indexOf("snow") >= 0 || l.indexOf("sleet") >= 0 || l.indexOf("ice") >= 0) return "snow";
        if (l.indexOf("rain") >= 0 || l.indexOf("shower") >= 0 || l.indexOf("drizzle") >= 0 || l.indexOf("thunder") >= 0) return "rain";
        if (l.indexOf("clear") >= 0 || l.indexOf("sun") >= 0) return "clear";
        if (l.indexOf("wind") >= 0) return "wind";
        return "cloud";
    }

    component HourCell: Item {
        id: hour
        property var row: ({})
        width: 56
        height: 88
        SetEtch {
            anchors.fill: parent
            cut: Theme.instChamferSm
            edge: hourHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft
            fill: hourHov.hovered ? FaceKit.instWashHot : FaceKit.instWash
        }
        Column {
            anchors.fill: parent
            anchors.margins: Theme.s2
            spacing: Theme.s2
            Text {
                renderType: Theme.textCrisp
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: hour.row.t || "—"
                color: FaceKit.instDim
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTCap
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: win.n(hour.row.temp)
                color: FaceKit.text
                font.family: FaceKit.fTech
                font.pixelSize: Theme.instTRead
                font.weight: Font.Bold
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: hour.row.pop === null || hour.row.pop === undefined
                      ? "" : (win.n(hour.row.pop) + "%")
                color: FaceKit.instMuted
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTCap
                elide: Text.ElideRight
            }
        }
        HoverHandler { id: hourHov }
    }

    component DayCell: Item {
        id: day
        property var row: ({})
        property real cellW: 96
        property bool today: false
        width: day.cellW
        height: 120
        SetEtch {
            anchors.fill: parent
            cut: Theme.instChamferTile
            gradient: day.today
            fillTop: Theme.soften(Theme.accent, 0.55)
            fill: day.today ? Theme.soften(Theme.accent, 0.30) : dayHov.hovered ? FaceKit.instWashHot : FaceKit.instWash
            edge: day.today ? Theme.soften(Theme.accent, 0.90) : dayHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft
        }
        Column {
            anchors.fill: parent
            anchors.margins: Theme.s3
            spacing: Theme.s2
            Text {
                renderType: Theme.textCrisp
                width: parent.width
                text: win.weekday(day.row.date).toUpperCase()
                color: day.today ? FaceKit.instInk : FaceKit.instDim
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTLabel
                font.weight: Font.DemiBold
                font.letterSpacing: 0.16 * Theme.instTLabel
                elide: Text.ElideRight
            }
            NyxIcon { name: win.iconFor(day.row.label); size: 24; color: day.today ? FaceKit.instInk : FaceKit.instMuted }
            Text {
                renderType: Theme.textCrisp
                width: parent.width
                text: win.n(day.row.max) + " / " + win.n(day.row.min)
                color: day.today ? FaceKit.instInk : FaceKit.text
                font.family: FaceKit.fTech
                font.pixelSize: Theme.instTBody
                font.weight: Font.Bold
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                width: parent.width
                visible: day.row.pop !== null && day.row.pop !== undefined
                text: win.n(day.row.pop) + "%"
                color: day.today ? FaceKit.instInk : FaceKit.instDim
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTCap
                elide: Text.ElideRight
            }
        }
        HoverHandler { id: dayHov }
    }

    component Cap: Text {
        color: FaceKit.instDim
        font.family: FaceKit.fNum
        font.pixelSize: Theme.instTLabel
        font.weight: Font.DemiBold
        font.letterSpacing: 0.16 * Theme.instTLabel
        renderType: Theme.textRender
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s4

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            SetField {
                FieldMenu { target: parent.inputItem }
                id: qField
                Layout.fillWidth: true
                placeholder: qsTr("City — e.g. Boston, or Kyoto")
                onEdited: function (t) { win.query = t; }
                onAccepted: win.searchCity()
            }
            Ghost { icon: "search"; mark: qsTr("Search"); onTapped: win.searchCity() }
            Ghost {
                mark: win.units === "metric" ? "°F" : "°C"
                onTapped: { win.fetching = true; win.run("units"); }
            }
            Ghost {
                icon: "refresh"
                mark: qsTr("Refresh")
                busy: win.fetching
                onTapped: { win.fetching = true; win.run("fetch"); }
            }
            Ghost {
                icon: "sound"
                mark: qsTr("Speak")
                onTapped: win.speakBulletin()
            }
        }

        Flow {
            visible: win.places.length > 0
            Layout.fillWidth: true
            spacing: Theme.s2
            Repeater {
                model: win.places
                Ghost {
                    required property var modelData
                    mark: modelData.name || "—"
                    on: modelData.name === win.shownName
                    onTapped: {
                        win.fetching = true;
                        wxProc.command = ["python3", win.io(), "place", modelData.name];
                        wxProc.running = false;
                        wxProc.running = true;
                    }
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            SetEmpty {
                visible: !win.hasPlace
                anchors.fill: parent
                icon: "cloud"
                title: qsTr("Where are you?")
                text: qsTr("Search for a city above, for example Boston or Kyoto, and press Return. Your forecast appears here and is remembered.")
            }
            Flickable {
                id: wxFlick
                visible: win.hasPlace
                anchors.fill: parent
                anchors.rightMargin: Theme.s4
                clip: true
                contentWidth: width
                contentHeight: bodyCol.height
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: bodyCol
                    width: parent.width
                    spacing: Theme.s4

                    Item {
                        id: nowBlock
                        width: parent.width
                        height: nowInst.implicitHeight

                    AppInst {
                        id: nowInst
                        width: parent.width
                        // live sky (setting app_weather_live_sky): drifting clouds INSIDE the header plate;
                        // off, or window hidden: no sky item exists / nothing animates (skyTimer is gated on win.open)
                        backdrop: [
                            Loader {
                            anchors.fill: parent
                            active: win.liveSky && win.open
                            sourceComponent: Item {
                                clip: true
                                opacity: win.open ? 1 : 0
                                Rectangle {
                                    anchors.fill: parent
                                    gradient: Gradient {
                                        GradientStop { position: 0; color: FaceKit.a(FaceKit.instAcc, 0.12) }
                                        GradientStop { position: 1; color: "transparent" }
                                    }
                                }
                                Repeater {
                                    model: 3
                                    Rectangle {
                                        required property int index
                                        width: Theme.up4(110 + index * 36)
                                        height: Theme.up4(26 + index * 8)
                                        radius: height / 2
                                        gradient: Gradient {
                                            orientation: Gradient.Horizontal
                                            GradientStop { position: 0; color: "transparent" }
                                            GradientStop { position: 0.5; color: FaceKit.a(FaceKit.instAcc, 0.34) }
                                            GradientStop { position: 1; color: "transparent" }
                                        }
                                        opacity: 0.22 + Math.min(0.28, (Number(win.cloud) || 35) / 280)
                                        y: Theme.px(16 + index * 20)
                                        x: Theme.px(parent.width * (0.35 + index * 0.22)
                                           + Math.sin((win.skyPhase + index * 0.28) * Math.PI * 2) * 26)
                                    }
                                }
                            }
                        }
                        ]
                        label: qsTr("Now")
                        status: win.fetching ? qsTr("Updating") : (win.offline ? qsTr("Offline") : qsTr("Updated"))
                        level: win.fetching ? 1 : (win.offline ? 2 : 0)
                        live: win.where
                        Row {
                            spacing: Theme.s4
                            NyxIcon { anchors.verticalCenter: parent.verticalCenter; name: win.iconFor(win.label); size: 24; color: FaceKit.instMuted }
                            SetNum { anchors.verticalCenter: parent.verticalCenter; text: win.n(win.temp); size: Theme.instTHero }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.baseline: parent.children[1].bottom
                                text: win.unit + " " + (win.offline && !win.label.length ? qsTr("offline, no forecast yet") : win.label)
                                color: FaceKit.instDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.instTCap
                            }
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: Theme.s6
                            Repeater {
                                model: [
                                    { l: qsTr("Feels"), v: win.n(win.feel), u: win.unit },
                                    { l: qsTr("Wind"), v: win.n(win.wind), u: win.wunit },
                                    { l: qsTr("Humidity"), v: win.n(win.hum), u: "%" },
                                    { l: qsTr("UV"), v: win.n(win.uv), u: "" },
                                    { l: qsTr("AQI"), v: win.n(win.aqi), u: "" },
                                    { l: qsTr("Sunrise"), v: win.hasSun ? win.clock(win.sunrise) : "—", u: "" },
                                    { l: qsTr("Sunset"), v: win.hasSun ? win.clock(win.sunset) : "—", u: "" }
                                ]
                                SetReadout {
                                    required property var modelData
                                    label: modelData.l
                                    value: modelData.v
                                    unit: modelData.u
                                }
                            }
                        }
                    }
                    }

                    Text {
                        renderType: Theme.textCrisp
                        visible: win.bulletin.length > 0
                        width: parent.width
                        text: win.bulletin
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.instTCap
                        wrapMode: Text.WordWrap
                    }

                    Cap { text: qsTr("NEXT 24 HOURS") }
                    Flickable {
                        width: bodyCol.width
                        height: 96
                        clip: true
                        contentWidth: hourRow.width
                        contentHeight: height
                        boundsBehavior: Flickable.StopAtBounds
                        Row {
                            id: hourRow
                            spacing: Theme.s3
                            Repeater {
                                model: win.hours
                                HourCell {
                                    required property var modelData
                                    row: modelData
                                }
                            }
                        }
                    }

                    Cap { text: qsTr("THE WEEK") }
                    Row {
                        spacing: Theme.s3
                        Repeater {
                            model: win.days
                            DayCell {
                                required property var modelData
                                required property int index
                                row: modelData
                                today: index === 0
                                cellW: Math.max(88, Math.floor((bodyCol.width - Theme.s3 * 6) / 7 / 4) * 4)
                            }
                        }
                    }
                }
            }
            ScrollRail {
                flick: wxFlick
                visible: win.hasPlace
                anchors.right: parent.right
                anchors.top: parent.top; anchors.bottom: parent.bottom
            }
        }

        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: win.fetching ? qsTr("Updating…") : win.status
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.instTCap
            elide: Text.ElideRight
        }
    }
}
