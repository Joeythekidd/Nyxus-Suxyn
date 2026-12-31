// Nyxus Suxyn — WEATHER. Glass app. Replaces GTK nyxus_weather.py.
//
// Open-Meteo through weather-io.py (`deep`: 48 hours, 15-minute rain, 10 days, wind, pressure, UV,
// visibility, dew point, cloud; US alerts from the National Weather Service when the alerts switch is
// on). Everything is cached per place and unit, so the window opens at once and still works offline.
//
//   rail      Places (every saved city, with its own temperature) · Add a place (search, pick one of
//             the matches) · Units
//   Overview  the weather in words, ten stat tiles, the next 24 hours over their own curve, sun and moon arc, rain nowcast
//   Hourly    48 hours: temperature, feels-like and rain curve that reads out the hour under the pointer, then a table
//   10 days   high / low on one scale, chance and amount of rain or snow, wind, UV; tap a day for more
//   Rain      15-minute nowcast, 48-hour chance and amount, daily totals, wet days
//   Details   wind compass, feels like, pressure dial and trend, humidity and dew point, UV dial, visibility, cloud, sun and moon
//
// THE ATMOSPHERE (T-0072). Behind all of it the window shows what it is doing outside: one shader on the glass
// (`Atmos` below, shaders/weather_atmos.frag), driven by the reading (WeatherModel.js atmosScene). It is a layer of the
// window, not a picture in a box, so every view stands in the same weather. It costs nothing when it need not move:
//   Reduce motion            one still frame, no clock
//   Sky picture off,         the plain drawn sky in the hero (`Sky`), which needs no shader; the same if the graphics
//   or power saver           driver refuses the shader
//   window closed            unloaded
// (No `ComponentBehavior: Bound` here: Settings > Weather draws the same `Atmos`, and Qt will not build a bound one from outside.)
// The eye button in the bar shows any of the eight skies on demand. Only the sky changes: the readings stay the real ones,
// the bar says which sky is being previewed, and closing the window puts the real one back.
//
// Units, places and the last forecast live in ~/.config/nyxus/weather.json and ~/.cache/nyxus. There is
// no radar map: a radar needs live map tiles from a third party, and every tile asked for tells that
// service where you are. The rain nowcast and the 48-hour outlook are the same forecast, without that.
import Quickshell
import Quickshell.Io
import QtQuick
import "./appkit"
import QtQuick.Layouts
import "WeatherModel.js" as WM

AppWindow {
    id: win

    titleText: qsTr("Weather")
    iconName: "nyxus-weather"
    subtitleText: win.hasPlace ? win.where : qsTr("Search for a city")
    open: Bus.weatherOpen
    onDismissed: Bus.weatherOpen = false
    implicitWidth: 1020
    // atmos-stage (T-0109): the hero grew a head (the city chips) and a foot (the vitals ribbon), 100 px in all, so the
    // window opens that much taller and the week below keeps its rows. AppWindow fits it to a smaller screen, and under
    // `stageRoomy` the hero is the 184 px it always was.
    implicitHeight: 880
    sizeKey: "nyxus-weather-2"              // a size saved for the old layout is not carried over (its file is left as it is)
    minimumSize: Qt.size(820, 600)

    // ── state ─────────────────────────────────────────────────────
    property var wx: ({})                 // the whole `deep` answer for the shown place
    property var places: []                 // saved places, active first
    property var overview: ({})             // name -> { temp, kind, day, hi, lo, pop }
    property var found: []                  // geocoder matches for the add-a-place box
    property string findNote: ""
    property string query: ""
    property string status: qsTr("Search for a city to begin.")
    property bool fetching: false
    property bool offline: false
    property bool finding: false
    property bool findDone: false                  // a search has answered for the text in the box
    property var here: ({})                        // { on, active, name, admin, source }: "My location"
    property string hereErr: ""                    // why the last location lookup failed, in plain words
    property bool locating: false
    property int selDay: 0
    property real skyPhase: 0
    property int tick: 0                    // bumps every 30 s: "now" moves without a refetch
    property var radar: ({})                // { ok, station, loop, still, at, offline } or { ok: false, error }
    property bool radarBusy: false
    property bool radarLoop: true
    property int radarStamp: 0
    property string confName: ""            // saved place, shown before any forecast arrives
    property string confAdmin: ""

    readonly property bool liveSky: SettingsStore.boolValue("app_weather_live_sky", true)
    // ── the atmosphere ────────────────────────────────────────────
    property bool atmosBroken: false        // the graphics driver would not take the shader: the drawn sky stands in
    property int skyPreview: -1             // -1 = the real sky, else 0..7 (WeatherModel.js ATMOS)
    readonly property bool atmosOn: win.liveSky && !win.atmosBroken && !Sys.isPowerSaver
    readonly property real atmosStrength: Math.max(0.2, Math.min(1, SettingsStore.numberValue("app_weather_atmos", 85) / 100))
    readonly property var skyNames: [qsTr("Sunny"), qsTr("Clear night"), qsTr("Partly cloudy"), qsTr("Overcast"),
                                     qsTr("Rain"), qsTr("Storm"), qsTr("Snow"), qsTr("Fog")]
    readonly property var realScene: WM.atmosScene(win.now, { imperial: win.imperial, nowMin: win.mins(win.cityNow),
                                                              rise: win.mins(win.today.sunrise || ""), set: win.mins(win.today.sunset || ""), moon: win.moonNow.p })
    readonly property var scene: win.skyPreview >= 0 ? WM.atmosPreview(win.skyPreview, win.moonNow.p) : win.realScene
    property point skyBody: Qt.point(0.86, 0.14)      // where the moon stands in the window, 0..1: behind the hero's own moon
    function placeBody() {
        if (win.view !== "overview" || !win.has || page.width < 1 || page.height < 1) return;
        var q = moonBlock.mapToItem(page, moonBlock.width / 2, 42);
        win.skyBody = Qt.point(q.x / page.width, q.y / page.height);
    }
    readonly property int refreshMins: Math.max(10, Math.round(SettingsStore.numberValue("app_weather_refresh_mins", 60)))
    readonly property bool alertsOn: SettingsStore.boolValue("widget_weather_alerts", true)
    readonly property string view: SettingsStore.stringValue("app_weather_view", "overview")
    onViewChanged: if (win.view === "rain") win.loadRadar(false)
    onHasChanged: { if (win.has && win.view === "rain") win.loadRadar(false); Qt.callLater(win.placeBody); }
    readonly property bool railOn: win.width >= 780
    readonly property bool wide: win.width >= 940

    readonly property bool has: win.wx.ok === true && win.wx.now !== undefined
    readonly property var now: win.has ? win.wx.now : ({})
    readonly property bool imperial: win.has ? win.wx.units === "imperial" : true
    readonly property string unit: win.has ? (win.wx.unit || "°") : "°"
    readonly property string wunit: win.has ? (win.wx.wunit || "") : ""
    readonly property string punit: win.has ? (win.wx.punit || "") : ""
    readonly property string vunit: win.has ? (win.wx.vunit || "") : ""
    readonly property string pressunit: win.has ? (win.wx.pressunit || "") : ""
    readonly property string shownName: win.has ? (win.wx.name || "") : win.confName
    readonly property string shownAdmin: win.has ? (win.wx.admin || "") : win.confAdmin
    readonly property bool hasPlace: win.shownName.length > 0
    readonly property string where: win.shownName + (win.shownAdmin.length ? (", " + win.shownAdmin) : "")

    // the place's own clock, to the minute ("2026-11-29T17:53")
    readonly property string cityNow: {
        void win.tick;
        var u = win.has ? Number(win.wx.utc || 0) : 0;
        return new Date(Date.now() + u * 1000).toISOString().slice(0, 16);
    }
    readonly property var allHours: win.has ? (win.wx.hours || []) : []
    // from this hour on; if the saved copy is old, everything it has rather than nothing
    readonly property var hours: {
        var out = [], k = win.cityNow.slice(0, 13);
        for (var i = 0; i < win.allHours.length; i++)
            if (String(win.allHours[i].t).slice(0, 13) >= k) out.push(win.allHours[i]);
        return out.length >= 6 ? out : win.allHours;
    }
    readonly property var minutely: {
        var src = win.has ? (win.wx.minutely || []) : [];
        var m = Number(win.cityNow.slice(14, 16));
        var k = win.cityNow.slice(0, 14) + (m < 15 ? "00" : m < 30 ? "15" : m < 45 ? "30" : "45");
        var out = [];
        for (var i = 0; i < src.length; i++)
            if (String(src[i].t).slice(0, 16) >= k) out.push(src[i]);
        return out.length >= 4 ? out : src;
    }
    readonly property var days: win.has ? (win.wx.days || []) : []
    readonly property var alerts: win.has ? (win.wx.alerts || []) : []
    readonly property var today: win.days.length > 0 ? win.days[0] : ({})
    readonly property var dayPick: win.days.length > win.selDay ? win.days[win.selDay] : ({})
    readonly property real wetMin: win.imperial ? 0.004 : 0.1      // an amount that counts as rain in a quarter hour

    // temperature scale shared by every range bar
    readonly property real scaleLo: {
        var m = 1e9;
        for (var i = 0; i < win.days.length; i++) if (win.days[i].lo !== null && win.days[i].lo < m) m = win.days[i].lo;
        return m === 1e9 ? 0 : m;
    }
    readonly property real scaleHi: {
        var m = -1e9;
        for (var i = 0; i < win.days.length; i++) if (win.days[i].hi !== null && win.days[i].hi > m) m = win.days[i].hi;
        return m === -1e9 ? 1 : m;
    }

    // ── small helpers ─────────────────────────────────────────────
    function n(v) { return (v === null || v === undefined || v === "" || isNaN(Number(v))) ? "—" : String(Math.round(Number(v))); }
    function f1(v) { return (v === null || v === undefined || isNaN(Number(v))) ? "—" : String(Math.round(Number(v) * 10) / 10); }
    function f2(v) { return (v === null || v === undefined || isNaN(Number(v))) ? "—" : String(Math.round(Number(v) * 100) / 100); }
    function deg(v) { return win.n(v) === "—" ? "—" : win.n(v) + "°"; }
    function pad(v) { return (v < 10 ? "0" : "") + v; }
    function tShort(iso) {
        if (!iso || iso.length < 13) return "—";
        var h = Number(iso.substr(11, 2));
        if (Prefs.clock24h) return win.pad(h);
        return (h % 12 === 0 ? 12 : h % 12) + (h < 12 ? " AM" : " PM");
    }
    function tFull(iso) {
        if (!iso || iso.length < 16) return "—";
        var h = Number(iso.substr(11, 2)), m = iso.substr(14, 2);
        if (Prefs.clock24h) return win.pad(h) + ":" + m;
        return (h % 12 === 0 ? 12 : h % 12) + ":" + m + (h < 12 ? " AM" : " PM");
    }
    function mins(iso) {
        if (!iso || iso.length < 16) return -1;
        return Number(iso.substr(11, 2)) * 60 + Number(iso.substr(14, 2));
    }
    function dayName(iso, i) {
        if (i === 0) return qsTr("Today");
        if (i === 1) return qsTr("Tomorrow");
        return Qt.formatDate(new Date(iso + "T12:00:00"), "dddd");
    }
    function dayShort(iso, i) { return i === 0 ? qsTr("Today") : Qt.formatDate(new Date(iso + "T12:00:00"), "ddd"); }
    function dayDate(iso) { return Qt.formatDate(new Date(iso + "T12:00:00"), "MMM d"); }
    function glyph(kind, day) {
        if (kind === "clear") return day === false ? "moon" : "clear";
        if (kind === "partly") return day === false ? "moon" : "sun";
        if (kind === "rain" || kind === "heavyrain" || kind === "drizzle") return "rain";
        if (kind === "snow" || kind === "sleet") return "snow";
        if (kind === "storm") return "bolt";
        return "cloud";                       // T-0171: fog too: fog is not an eye
    }
    function isWet(kind) { return kind === "rain" || kind === "heavyrain" || kind === "drizzle" || kind === "sleet" || kind === "snow" || kind === "storm"; }
    function amt(v) {
        if (v === null || v === undefined) return "—";
        var x = Number(v);
        if (x <= 0) return "0";
        if (win.imperial) return x < 0.01 ? "<0.01" : win.f2(x);
        return x < 0.1 ? "<0.1" : win.f1(x);
    }
    function toF(c) { return win.imperial ? c : c * 9 / 5 + 32; }
    function toMph(w) { return win.imperial ? w : w * 0.621371; }
    function uvWord(u) {
        var b = WM.uvBand(u);
        return b ? [qsTr("Low"), qsTr("Moderate"), qsTr("High"), qsTr("Very high"), qsTr("Extreme")][b.i] : "";
    }
    function windWord(w) {
        var m = win.toMph(Number(w));
        return m < 1 ? qsTr("Calm") : m < 8 ? qsTr("Light") : m < 19 ? qsTr("Breezy") : m < 32 ? qsTr("Windy") : m < 47 ? qsTr("Strong") : qsTr("Storm force");
    }
    function dewWord(dew) {
        if (dew === null || dew === undefined) return "";
        var f = win.toF(Number(dew));
        return f < 30 ? qsTr("Dry") : f < 50 ? qsTr("Comfortable") : f < 60 ? qsTr("A little humid") : f < 66 ? qsTr("Sticky") : qsTr("Oppressive");
    }
    function visWord(v) {
        if (v === null || v === undefined) return "";
        var mi = win.imperial ? Number(v) : Number(v) * 0.621371;
        // not "Clear": the catalogues hold one translation per English text, and that one is the Erase button's
        return mi >= 6 ? qsTr("Clear air") : mi >= 3 ? qsTr("Hazy") : mi >= 1 ? qsTr("Poor") : qsTr("Very poor");
    }
    function cloudWord(c) {
        if (c === null || c === undefined) return "";
        return c < 15 ? qsTr("Clear sky") : c < 45 ? qsTr("Mostly clear") : c < 80 ? qsTr("Partly cloudy") : qsTr("Overcast");
    }
    // the pressure over the next three hours: weather-io.py's own figure, or read off the hours for an older saved copy
    readonly property var press3h: win.has ? WM.pressTrend(win.now.trend, win.hours, win.imperial) : null
    function pressTrend() {
        var t = win.press3h;
        return t ? [qsTr("Falling quickly"), qsTr("Falling"), qsTr("Steady"), qsTr("Rising"), qsTr("Rising quickly")][t.i] : "";
    }
    function pressWords() {
        var t = win.press3h;
        if (!t) return "";
        var by = t.i === 2 ? qsTr("Hardly moving over the next %1 hours.").arg(t.hours)
               : t.hpa > 0 ? qsTr("Up %1 %2 over the next %3 hours.").arg(Math.abs(t.amount)).arg(win.pressunit).arg(t.hours)
                           : qsTr("Down %1 %2 over the next %3 hours.").arg(Math.abs(t.amount)).arg(win.pressunit).arg(t.hours);
        return by + " " + (t.i < 2 ? qsTr("Falling pressure usually means weather on the way.") : t.i > 2 ? qsTr("Rising pressure usually means it clears.") : qsTr("The weather should hold."));
    }
    function feelsWords() {
        var w = WM.feelsWhy(win.now, win.imperial), d = Math.abs(Math.round(Number(win.now.feel)) - Math.round(Number(win.now.temp)));
        return w === "wind" ? qsTr("The wind takes %1° off the thermometer.").arg(d)
             : w === "damp" ? qsTr("Damp air adds %1° to the thermometer.").arg(d)
             : w === "sun" ? qsTr("Sun and still air add %1° to the thermometer.").arg(d)
             : w === "same" ? qsTr("About what the thermometer says.") : "";
    }
    readonly property var moonNow: { void win.tick; return WM.moonPhase(Date.now()); }
    function moon() {
        var m = win.moonNow;
        return { p: m.p, lit: m.lit, name: [qsTr("New moon"), qsTr("Waxing crescent"), qsTr("First quarter"), qsTr("Waxing gibbous"),
                                            qsTr("Full moon"), qsTr("Waning gibbous"), qsTr("Last quarter"), qsTr("Waning crescent")][m.i] };
    }
    // "Full moon Thu, Dec 24": whichever of full and new comes first
    readonly property string nextMoonText: {
        void win.tick;
        var t = Date.now(), full = WM.nextMoon(t, 180), dark = WM.nextMoon(t, 0);
        return (full < dark ? qsTr("Full moon %1") : qsTr("New moon %1")).arg(Qt.formatDate(new Date(Math.min(full, dark)), "ddd, MMM d"));
    }
    // the sun on its arc, or the night on its own
    readonly property var sunNow: WM.sunProgress(win.mins(win.cityNow), win.mins(win.today.sunrise || ""), win.mins(win.today.sunset || ""),
                                                 win.days.length > 1 ? win.mins(win.days[1].sunrise || "") : -1)
    function span(m) { return m >= 60 ? qsTr("%1 h %2 min").arg(Math.floor(m / 60)).arg(m % 60) : qsTr("%1 min").arg(m); }
    readonly property string sunWords: !win.sunNow ? "" : (win.sunNow.up ? qsTr("sunset in %1") : qsTr("sunrise in %1")).arg(win.span(win.sunNow.left))
    // the moon's face in its phase, round (cx, cy): the lit side by scanline
    function drawMoon(ctx, cx, cy, r, p) {
        ctx.beginPath(); ctx.arc(cx, cy, r, 0, Math.PI * 2);
        ctx.fillStyle = Theme.soften(Theme.swaWashInk, 0.10); ctx.fill();
        ctx.strokeStyle = Theme.soften(Theme.swaTextValue, 0.35); ctx.lineWidth = 1; ctx.stroke();
        var k = Math.cos(2 * Math.PI * p);
        ctx.fillStyle = Theme.swaTextValue;
        for (var y = -r + 0.5; y < r; y += 1) {
            var hw = Math.sqrt(Math.max(0, r * r - y * y)), t = k * hw, x0, x1;
            if (p < 0.5) { x0 = t; x1 = hw; } else { x0 = -hw; x1 = -t; }
            if (x1 > x0) ctx.fillRect(cx + x0, cy + y - 0.5, x1 - x0, 1);
        }
    }
    // one hour in words: the readout over the curves
    function hourText(h, i) {
        if (!h) return "";
        return (i === 0 ? qsTr("Now") : win.tShort(h.t)) + "  ·  " + win.deg(h.temp) + qsTr(", feels %1").arg(win.deg(h.feel))
             + (Number(h.pop) > 0 ? "  ·  " + qsTr("%1% chance").arg(win.n(h.pop)) : "")
             + "  ·  " + (h.wind === null || h.wind === undefined ? "" : WM.windText(h.wind, win.wunit, h.deg) === "Calm" ? qsTr("Calm") : WM.windText(h.wind, win.wunit, h.deg));
    }
    // The next wet spell, from the 15-minute rain when there is one, else from the hourly chance.
    function rainWords() {
        var m = win.minutely, i, wet = [];
        var snow = win.now.kind === "snow" || (!win.isWet(win.now.kind) && win.hours.length > 0 && win.hours[0].kind === "snow");
        if (m.length >= 4) {
            for (i = 0; i < m.length; i++) wet.push(Number(m[i].v) >= win.wetMin);
            var first = wet.indexOf(true);
            if (first < 0) return { text: (snow ? qsTr("No snow in the next %1 hours") : qsTr("No rain in the next %1 hours")).arg(Math.round(m.length / 4)), sub: win.nextWetHour(), wet: false };
            if (first === 0) {
                var end = wet.indexOf(false);
                return { text: end < 0 ? (snow ? qsTr("Snowing, and it keeps on through the next %1 hours") : qsTr("Raining, and it keeps on through the next %1 hours")).arg(Math.round(m.length / 4))
                                       : (snow ? qsTr("Snowing now, easing in about %1 min") : qsTr("Raining now, easing in about %1 min")).arg(end * 15),
                         sub: qsTr("%1 so far this hour").arg(win.amt(win.now.precip) + " " + win.punit), wet: true };
            }
            return { text: (snow ? qsTr("Snow starting in about %1 min") : qsTr("Rain starting in about %1 min")).arg(first * 15), sub: qsTr("Chance this hour %1%").arg(win.n(win.hours.length ? win.hours[0].pop : null)), wet: true };
        }
        return { text: qsTr("No short-range rain data for this place"), sub: win.nextWetHour(), wet: false };
    }
    function nextWetHour() {
        var h = win.hours;
        for (var i = 0; i < h.length; i++)
            if (h[i].pop !== null && h[i].pop >= 40) return qsTr("Next likely at %1, %2% chance").arg(win.tFull(h[i].t)).arg(h[i].pop);
        return qsTr("Nothing likely in the next 48 hours");
    }
    function sumPrecip(arr) { var s = 0; for (var i = 0; i < arr.length; i++) s += Number(arr[i].precip || 0); return s; }
    function maxBy(arr, key) {
        var b = -1, v = -1e9;
        for (var i = 0; i < arr.length; i++) { var x = arr[i][key]; if (x !== null && x !== undefined && Number(x) > v) { v = Number(x); b = i; } }
        return b;
    }
    function minBy(arr, key) {
        var b = -1, v = 1e9;
        for (var i = 0; i < arr.length; i++) { var x = arr[i][key]; if (x !== null && x !== undefined && Number(x) < v) { v = Number(x); b = i; } }
        return b;
    }
    function ageOf(iso) {
        if (!iso) return "";
        var m = Math.round((Date.now() - new Date(iso).getTime()) / 60000);
        return m < 1 ? qsTr("just now") : m < 60 ? qsTr("%1 min ago").arg(m) : qsTr("%1 h ago").arg(Math.round(m / 60));
    }
    // "3:12 PM, 2 h ago" - when a saved forecast was made
    function stamp(iso) {
        if (!iso) return "";
        var d = new Date(iso);
        var today = new Date().toDateString() === d.toDateString();
        return (today ? "" : Qt.formatDate(d, "ddd") + " ") + d.toLocaleTimeString(Qt.locale(), Locale.ShortFormat) + ", " + win.ageOf(iso);
    }
    // ── data plumbing ─────────────────────────────────────────────
    function io() { return Quickshell.shellPath("weather-io.py"); }
    function args(op, extra) {
        var a = ["python3", win.io(), op].concat(extra || []);
        if (!win.alertsOn) a.push("--no-alerts");
        return a;
    }
    function run(op, extra) {
        wxProc.command = win.args(op, extra);
        wxProc.running = false;
        wxProc.running = true;
    }
    function refresh() { win.fetching = true; win.run("deep"); if (win.view === "rain") win.loadRadar(true); }
    function loadConf() {
        try {
            var c = JSON.parse(confWatch.text());
            var p0 = (!c.name && c.places && c.places.length) ? c.places[0] : null;
            win.confName = c.name || (p0 ? (p0.name || "") : "");
            win.confAdmin = c.admin || (p0 ? (p0.admin || "") : "");
        } catch (e) { win.confName = ""; win.confAdmin = ""; }
    }
    // why the last fetch failed: offline | api | slow | location | "" (fine)
    property string failKind: ""
    property string failText: ""
    function failed(msg, kind) {
        win.fetching = false;
        win.offline = win.has;
        win.failKind = kind || "api";
        win.failText = msg || qsTr("The forecast could not be updated.");
        win.status = win.has ? qsTr("Couldn't update. Showing the forecast saved %1.").arg(win.stamp(win.wx.at))
                             : win.failText;
    }
    readonly property string failTitle: win.failKind === "offline" ? qsTr("You're offline")
                                      : win.failKind === "location" ? qsTr("This place can't be found")
                                      : win.failKind === "slow" ? qsTr("The forecast is slow to answer")
                                      : win.failKind === "save" ? qsTr("Your saved places could not be read or saved")
                                      : qsTr("The forecast service had a problem")
    readonly property string failIcon: win.failKind === "offline" ? "wifi" : win.failKind === "location" ? "globe" : "warn"
    function apply(j) {
        if (!j) return;
        if (j.places !== undefined) win.places = j.places || [];
        if (j.here !== undefined) win.here = j.here || ({});
        if (j.empty) {
            win.wx = ({});
            win.offline = false;
            win.status = qsTr("Search for a city to begin.");
            return;
        }
        if (j.ok === false) {
            // the place on show was changed (a city was just added) but its forecast did not come: drop the
            // forecast of the OLD place so the page says what is wrong with the NEW one
            if (j.active && win.has && win.wx.name !== j.active) win.wx = ({});
            win.failed(j.error, j.kind);
            return;
        }
        win.wx = j;
        win.selDay = Math.min(win.selDay, Math.max(0, (j.days || []).length - 1));
        win.offline = j.offline === true;
        win.failKind = j.offline ? (j.why || "offline") : "";
        win.failText = j.offline ? (j.whyText || qsTr("No internet connection.")) : "";
        win.status = (j.offline ? qsTr("Offline. Saved forecast from %1") : (j.cached ? qsTr("Saved forecast from %1") : qsTr("Updated %1")))
                     .arg(j.offline || j.cached ? win.stamp(j.at) : win.ageOf(j.at));
    }
    function setView(v) { SettingsStore.setValue("app_weather_view", v); }
    function activate(name) {
        if (name === win.shownName) return;
        win.fetching = true;
        win.run("activate", [name]);
    }
    function removePlace(name) {
        win.fetching = true;
        win.run("remove", [name]);
    }
    function setUnits(u) {
        if ((u === "imperial") === win.imperial) return;
        win.fetching = true;
        win.run("unitsdeep");
    }
    function searchCity() {
        var q = win.query.trim();
        if (!q.length) return;
        findTimer.stop();
        win.finding = true;
        win.findDone = false;
        win.findNote = "";
        findProc.command = ["python3", win.io(), "find", q];
        findProc.running = false;
        findProc.running = true;
    }
    function foundLabel(r) { return r.name + ((r.state || r.admin) ? ", " + (r.state || r.admin) : ""); }
    function foundSub(r) {
        var bits = [];
        if (r.county) bits.push(r.county + (r.cc === "US" ? " County" : ""));
        if (r.admin && r.state) bits.push(r.admin);
        else if (r.admin && !r.county) bits.push(r.admin);
        if (r.country) bits.push(r.country);
        return bits.join(" · ");
    }
    function pick(r) {
        findTimer.stop();
        win.found = [];
        win.findDone = false;
        win.query = "";
        qField.text = "";
        win.fetching = true;
        win.run("pick", [String(r.lat), String(r.lon), r.name, r.admin || r.country || ""]);
        win.hereErr = "";
    }
    // ── My location ──────────────────────────────────────────────────
    function locate(force) {
        if (locProc.running || (win.here.on === false && !force)) return;
        win.locating = true;
        locProc.command = ["python3", win.io(), "locate"].concat(force ? ["--force"] : []);
        locProc.running = true;
    }
    function setHere(on) {
        if (hereProc.running) return;
        win.locating = on;
        win.hereErr = "";
        SettingsStore.setValue("weather_auto_location", on);          // the same choice as Settings > Privacy / first run
        hereProc.command = ["python3", win.io(), "here", on ? "on" : "off"].concat(win.alertsOn ? [] : ["--no-alerts"]).concat(on ? ["--allow"] : []);
        hereProc.running = true;
    }
    function movePlace(name, d) {
        win.run("move", [name, String(d)]);
    }
    function loadRadar(force) {
        if (!win.has || rdProc.running) return;
        win.radarBusy = true;
        rdProc.command = ["python3", win.io(), "radar"].concat(force ? ["--force"] : []);
        rdProc.running = true;
    }
    function ovFor(name) { return win.overview[name] || null; }

    // ══ THE ATMOSPHERIC STAGE (T-0109): what the hero's head and foot read ════════════════════
    // Every figure is one the pages already show (the reading in `now`, today's range, the saved places and their own
    // temperatures); nothing is fetched for it and nothing is made up: a reading that has not arrived shows an em dash,
    // has no unit and leaves its meter empty.
    readonly property bool stageRoomy: win.height >= 850          // a short window keeps the hero it always had
    function known(v) { return v !== null && v !== undefined && v !== "" && !isNaN(Number(v)); }
    function unit01(v) { return Math.max(0, Math.min(1, Number(v))); }
    // how far the felt temperature stands from the thermometer, signed ("+2°", "−3°"), or nothing when they agree
    readonly property string feelDelta: {
        if (!win.known(win.now.feel) || !win.known(win.now.temp))
            return "";
        var d = Math.round(Number(win.now.feel)) - Math.round(Number(win.now.temp));
        return d === 0 ? "" : (d > 0 ? "+" : "−") + Math.abs(d) + "°";
    }
    // the four vitals of the ribbon: feels like (on today's own range), humidity, wind (calm to storm force), UV (0 to 11+)
    readonly property var vitals: {
        var n = win.now, lo = win.today.lo, hi = win.today.hi;
        var span = win.known(lo) && win.known(hi) ? Math.max(1, Number(hi) - Number(lo)) : 0;
        return [
            { key: "feels", icon: "temp", label: qsTr("Feels like"), value: win.n(n.feel), unit: win.unit, word: win.feelDelta,
              meter: win.known(n.feel) && span > 0 ? win.unit01((Number(n.feel) - Number(lo)) / span) : -1, alert: false },
            { key: "humidity", icon: "drop", label: qsTr("Humidity"), value: win.n(n.hum), unit: "%", word: win.dewWord(n.dew),
              meter: win.known(n.hum) ? win.unit01(Number(n.hum) / 100) : -1, alert: false },
            { key: "wind", icon: "wind", label: qsTr("Wind"), value: win.n(n.wind), unit: win.wunit,
              word: win.known(n.wind) ? ((n.dir ? n.dir + " · " : "") + win.windWord(n.wind)) : "",
              meter: win.known(n.wind) ? win.unit01(win.toMph(Number(n.wind)) / 47) : -1, alert: win.known(n.wind) && win.toMph(Number(n.wind)) >= 32 },
            { key: "uv", icon: "sun", label: qsTr("UV index"), value: win.f1(n.uv), unit: "", word: win.known(n.uv) ? win.uvWord(n.uv) : "",
              meter: win.known(n.uv) ? win.unit01(Number(n.uv) / 11) : -1, alert: win.known(n.uv) && Number(n.uv) >= 8 }
        ];
    }
    // the chips name every saved place; one place needs no selector
    readonly property bool chipsOn: win.stageRoomy && win.places.length >= 2

    onOpenChanged: if (!open) win.skyPreview = -1; else {
        win.tick++;
        locDelay.restart();
        win.run("deepshow");
        ovProc.running = false;
        ovProc.running = true;
        fetchTimer.restart();
    }
    onAlertsOnChanged: if (win.open && win.has) win.refresh()

    Timer {
        id: fetchTimer
        interval: 400
        repeat: false
        onTriggered: {
            // opening does not hit the network when the saved copy is fresh (the Refresh setting, at most 15 min)
            var at = win.has ? new Date(win.wx.at).getTime() : 0;
            var fresh = win.has && at > 0 && (Date.now() - at) < Math.min(win.refreshMins, 15) * 60000;
            if (!fresh) win.refresh();
        }
    }
    Timer {
        interval: win.refreshMins * 60 * 1000
        running: win.open
        repeat: true
        onTriggered: { win.refresh(); ovProc.running = false; ovProc.running = true; }
    }
    Timer { interval: 30000; running: win.open; repeat: true; onTriggered: win.tick++ }
    Timer {
        interval: 70                          // the drawn sky's clock; the shader has its own (Atmos)
        running: win.liveSky && !win.atmosOn && !Sys.isPowerSaver && !Theme.stillMotion && win.open && win.view === "overview"
        repeat: true
        onTriggered: win.skyPhase = (win.skyPhase + 0.0028) % 1
    }

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "weather"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.weatherOpen = true; return "weather"; }
        function dismiss(): string { Bus.weatherOpen = false; return "hidden"; }
        function refresh(): string { win.refresh(); return "refreshing"; }
        function view(v: string): string { if (win.viewOrder.indexOf(v) < 0) return "unknown view"; win.setView(v); return v; }
        function place(name: string): string { win.activate(name); return name; }
        function state(): string {
            return JSON.stringify({ open: win.visible, place: win.where, view: win.view, day: win.selDay, places: win.places.length,
                                    days: win.days.length, has: win.has, fetching: win.fetching, sky: win.scene.id, preview: win.skyPreview >= 0, units: win.imperial ? "imperial" : "metric" });
        }
    }

    // ── INTERACTION (2026-12-01) ─────────────────────────────────────────
    // The saved audit's finding for this app: no keys and no right-click anywhere. A weather app on a
    // desktop answers to the keyboard and lets you copy what it is showing:
    //   F5 / Ctrl+R refresh · Left / Right the day (on Hourly: the hour) · Home today · Ctrl+Tab the next place ·
    //   Ctrl+1…5 the view · Ctrl+F the city box · Ctrl+U °F/°C · Ctrl+C the conditions · Ctrl+Shift+C the week ·
    //   right-click a place (Show, Copy, Remove), a day (Show, Copy) or the page (Copy, Refresh, units, views).
    readonly property var viewOrder: ["overview", "hourly", "days", "details", "rain"]
    readonly property var viewNames: ({ overview: qsTr("Overview"), hourly: qsTr("Hourly"), days: qsTr("10 days"), details: qsTr("Details"), rain: qsTr("Rain and radar") })
    readonly property bool typing: qField.inputItem.activeFocus
    property bool _menuTaken: false
    function copyText(t) { Run.copy(t, function () { win.status = qsTr("Copied."); }, function (why) { win.status = qsTr("Couldn't copy — %1").arg(why); }); }
    function nowText() {
        if (!win.has)
            return "";
        var n = win.now;
        return win.where + " — " + win.deg(n.temp) + " " + (n.text || "") + qsTr(", feels like %1").arg(win.deg(n.feel))
             + qsTr(" · wind %1 %2 %3").arg(win.n(n.wind)).arg(win.wunit).arg(n.dir || "") + qsTr(" · humidity %1%").arg(win.n(n.hum))
             + (win.today.hi !== undefined ? qsTr(" · today %1 / %2").arg(win.deg(win.today.hi)).arg(win.deg(win.today.lo)) : "");
    }
    function dayText(d, i) {
        if (!d || d.date === undefined)
            return "";
        return win.dayName(d.date, i) + " " + win.dayDate(d.date) + ": " + (d.text || "") + ", " + win.deg(d.hi) + " / " + win.deg(d.lo)
             + (Number(d.pop) > 0 ? qsTr(", %1% chance of rain").arg(win.n(d.pop)) : "") + qsTr(", wind %1 %2").arg(win.n(d.wind)).arg(win.wunit);
    }
    function weekText() {
        var t = [win.where];
        for (var i = 0; i < win.days.length; i++)
            t.push(win.dayText(win.days[i], i));
        return t.join("\n");
    }
    function hoursText() {
        var t = [win.where + " — " + qsTr("next hours")];
        for (var i = 0; i < Math.min(12, win.hours.length); i++) {
            var h = win.hours[i];
            t.push(win.tShort(h.t) + "  " + win.deg(h.temp) + (Number(h.pop) > 0 ? "  " + win.n(h.pop) + "%" : ""));
        }
        return t.join("\n");
    }
    function stepPlace(d) {
        if (win.places.length < 2)
            return;
        var i = 0;
        for (var k = 0; k < win.places.length; k++)
            if (win.places[k].name === win.shownName)
                i = k;
        win.activate(win.places[(i + d + win.places.length) % win.places.length].name);
    }
    property int hourPick: 0                // the hour the 48-hour curve reads out when the pointer is not on it
    function stepHour(d) { win.hourPick = Math.max(0, Math.min(Math.min(48, win.hours.length) - 1, win.hourPick + d)); }
    function stepSide(d) { if (win.view === "hourly") win.stepHour(d); else win.stepDay(d); }
    function stepDay(d) { if (win.days.length) win.selDay = Math.max(0, Math.min(win.days.length - 1, win.selDay + d)); }
    function placeMenu(p) {
        var rows = [];
        if (p.name !== win.shownName)
            rows.push({ label: qsTr("Show %1").arg(p.name), icon: "next", action: function () { win.activate(p.name); } });
        rows.push({ label: qsTr("Copy the name"), icon: "clip", action: function () { win.copyText(p.name + (p.admin ? ", " + p.admin : "")); } });
        var o = win.ovFor(p.name);
        if (o)
            rows.push({ label: qsTr("Copy its weather now"), icon: "clip", action: function () { win.copyText(p.name + " — " + win.deg(o.temp) + (o.hi !== undefined ? qsTr(", today %1 / %2").arg(win.deg(o.hi)).arg(win.deg(o.lo)) : "")); } });
        var pos = -1;
        for (var q = 0; q < win.places.length; q++) if (win.places[q].name === p.name) pos = q;
        var lo = (win.places.length && win.places[0].here) ? 1 : 0;
        if (!p.here && pos > lo)
            rows.push({ label: qsTr("Move up"), icon: "up", action: function () { win.movePlace(p.name, -1); } });
        if (!p.here && pos >= 0 && pos < win.places.length - 1)
            rows.push({ label: qsTr("Move down"), icon: "down", action: function () { win.movePlace(p.name, 1); } });
        rows.push({ separator: true });
        if (p.here)
            rows.push({ label: qsTr("Stop using my location"), icon: "x", action: function () { win.setHere(false); } });
        else
            rows.push({ label: qsTr("Remove from the list"), icon: "x", action: function () { win.removePlace(p.name); } });
        Menu.openAtPointer(rows, null, p.name, 0, 0);
    }
    function dayMenu(d, i) {
        Menu.openAtPointer([
            { label: qsTr("Show this day"), icon: "next", action: function () { win.selDay = i; win.setView("days"); } },
            { label: qsTr("Copy this day"), icon: "clip", action: function () { win.copyText(win.where + " — " + win.dayText(d, i)); } },
            { label: qsTr("Copy the whole forecast"), icon: "clip", action: function () { win.copyText(win.weekText()); } }
        ], null, win.dayName(d.date, i), 0, 0);
    }
    function skyMenu() {
        var rows = [{ label: qsTr("The real sky"), icon: win.skyPreview < 0 ? "check" : "globe", action: function () { win.skyPreview = -1; } }, { separator: true }];
        for (var i = 0; i < win.skyNames.length; i++)
            (function (k) { rows.push({ label: win.skyNames[k], icon: win.skyPreview === k ? "check" : win.glyph(WM.SHOW[k].kind, WM.SHOW[k].day), action: function () { win.skyPreview = k; } }); })(i);
        Menu.openAtPointer(rows, null, qsTr("Preview a sky"), 0, 0);
    }
    function mainMenu() {
        var rows = [];
        if (win.has)
            rows.push({ label: qsTr("Copy the weather now"), icon: "clip", hint: "Ctrl+C", action: function () { win.copyText(win.nowText()); } },
                      { label: qsTr("Copy the next hours"), icon: "clip", action: function () { win.copyText(win.hoursText()); } },
                      { label: qsTr("Copy the whole forecast"), icon: "clip", hint: "Ctrl+Shift+C", action: function () { win.copyText(win.weekText()); } },
                      { separator: true });
        rows.push({ label: qsTr("Refresh"), icon: "refresh", hint: "F5", action: function () { win.refresh(); } });
        if (win.has)
            rows.push({ label: win.imperial ? qsTr("Show °C") : qsTr("Show °F"), icon: "list", hint: "Ctrl+U", action: function () { win.setUnits(win.imperial ? "metric" : "imperial"); } });
        if (win.liveSky)
            rows.push({ label: qsTr("Preview a sky"), icon: "eye", action: function () { Qt.callLater(win.skyMenu); } });
        rows.push({ separator: true });
        for (var i = 0; i < win.viewOrder.length; i++)
            (function (v, n) { rows.push({ label: win.viewNames[v], icon: v === win.view ? "check" : "apps", hint: "Ctrl+" + n, action: function () { win.setView(v); } }); })(win.viewOrder[i], i + 1);
        Menu.openAtPointer(rows, null, win.hasPlace ? win.where : qsTr("Weather"), 0, 0);
    }
    Shortcut { sequences: ["F5", "Ctrl+R"]; enabled: win.visible; onActivated: win.refresh() }
    Shortcut { sequences: ["Ctrl+F"]; enabled: win.visible; onActivated: { qField.inputItem.forceActiveFocus(); qField.inputItem.selectAll(); } }
    Shortcut { sequences: ["Ctrl+U"]; enabled: win.visible && win.has; onActivated: win.setUnits(win.imperial ? "metric" : "imperial") }
    Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; enabled: win.visible; onActivated: win.stepPlace(1) }
    Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+PgUp"]; enabled: win.visible; onActivated: win.stepPlace(-1) }
    Shortcut { sequence: "Ctrl+1"; enabled: win.visible; onActivated: win.setView("overview") }
    Shortcut { sequence: "Ctrl+2"; enabled: win.visible; onActivated: win.setView("hourly") }
    Shortcut { sequence: "Ctrl+3"; enabled: win.visible; onActivated: win.setView("days") }
    Shortcut { sequence: "Ctrl+4"; enabled: win.visible; onActivated: win.setView("details") }
    Shortcut { sequence: "Ctrl+5"; enabled: win.visible; onActivated: win.setView("rain") }
    Shortcut { sequences: ["Ctrl+Shift+C"]; enabled: win.visible && win.has; onActivated: win.copyText(win.weekText()) }
    // these would otherwise take the keys away from the city box while someone is typing in it
    Shortcut { sequences: ["Ctrl+C"]; enabled: win.visible && win.has && !win.typing; onActivated: win.copyText(win.nowText()) }
    Shortcut { sequences: ["Left"]; enabled: win.visible && win.has && !win.typing; onActivated: win.stepSide(-1) }
    Shortcut { sequences: ["Right"]; enabled: win.visible && win.has && !win.typing; onActivated: win.stepSide(1) }
    Shortcut { sequences: ["Home"]; enabled: win.visible && win.has && !win.typing; onActivated: { win.selDay = 0; win.hourPick = 0; } }
    Shortcut { sequences: ["End"]; enabled: win.visible && win.has && !win.typing; onActivated: win.selDay = Math.max(0, win.days.length - 1) }
    Shortcut { sequences: ["Menu", "Shift+F10"]; enabled: win.visible && !win.typing; onActivated: win.mainMenu() }

    Process {
        id: wxProc
        running: false
        command: ["python3", win.io(), "deepshow"]
        // S04-25: run() restarts this Process (running = false, then true); the SUPERSEDED run ends with SIGTERM (15) while the new one
        // is already running. That is not a failure: it used to log "io exited code 15" and flash "Couldn't update" over the new fetch.
        onExited: function (code) { if (code !== 0 && !(code === 15 && wxProc.running)) { win.failed(); console.warn("[Weather] io exited code " + code); } }
        stdout: StdioCollector {
            onStreamFinished: {
                win.fetching = false;
                try { win.apply(JSON.parse(String(this.text))); }
                catch (e) { win.failed(); }
                ovProc.running = false;
                ovProc.running = true;
            }
        }
    }
    Process {
        id: ovProc
        running: false
        command: ["python3", win.io(), "overview"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text)), m = ({});
                    var cs = j.cities || [];
                    for (var i = 0; i < cs.length; i++) m[cs[i].name] = cs[i];
                    win.overview = m;
                } catch (e) { }
            }
        }
    }
    Timer { id: findTimer; interval: 350; repeat: false; onTriggered: win.searchCity() }
    Timer { id: locDelay; interval: 1500; repeat: false; onTriggered: win.locate(false) }
    Timer { interval: 30 * 60 * 1000; running: win.open; repeat: true; onTriggered: win.locate(false) }
    Process {
        id: locProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                win.locating = false;
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.here !== undefined) win.here = j.here || ({});
                    if (j.ok === false) { win.hereErr = j.error || qsTr("Your location could not be found."); return; }
                    win.hereErr = "";
                    if (j.changed && win.here.active) win.refresh();
                    else if (j.changed) { ovProc.running = false; ovProc.running = true; }
                } catch (e) { win.hereErr = qsTr("Your location could not be found."); }
            }
        }
    }
    Process {
        id: hereProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                win.locating = false;
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.here !== undefined) win.here = j.here || ({});
                    if (j.ok === false) { win.hereErr = j.error || qsTr("Your location could not be found."); return; }
                    win.hereErr = "";
                    win.run("deepshow");
                    ovProc.running = false; ovProc.running = true;
                } catch (e) { win.hereErr = qsTr("Your location could not be found."); }
            }
        }
    }
    Process {
        id: findProc
        running: false
        command: ["python3", win.io(), "find", ""]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.query !== undefined && j.query !== win.query.trim().replace(/\s+/g, " ")) return;   // an older answer: the box has moved on
                    win.finding = false;
                    win.findDone = true;
                    if (j.ok === false) { win.found = []; win.findNote = j.error || qsTr("Could not search."); return; }
                    win.found = j.results || [];
                    win.findNote = win.found.length ? ""
                        : qsTr("No place called “%1”. Try a town or city, like Chicago or Tokyo, or a postal code.").arg(j.query || win.query);
                } catch (e) { win.finding = false; win.found = []; win.findNote = qsTr("Could not search. Try again."); }
            }
        }
    }
    Process {
        id: rdProc
        running: false
        command: ["python3", win.io(), "radar"]
        stdout: StdioCollector {
            onStreamFinished: {
                win.radarBusy = false;
                try { win.radar = JSON.parse(String(this.text)); win.radarStamp++; }
                catch (e) { win.radar = ({ ok: false, error: qsTr("Could not load the radar.") }); }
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
            if (win.open && !wxProc.running) win.run("deepshow");
        }
    }

    // ── building blocks ───────────────────────────────────────────
    component Ghost: AppGhost {}

    // a quiet card with a caption: the one container the pages share (AppStat's own face)
    component Panel: Item {
        id: pnl
        property string title: ""
        property string note: ""
        property int pad: Theme.s5
        property bool stretch: false          // true: fills the height it is given and lets its rows share it
        default property alias body: inner.data
        Layout.fillWidth: true
        implicitHeight: Theme.up4(pnl.pad + pnl.topPad + head.height + Theme.s3 + inner.implicitHeight)
        // T-0215: under the black glass the card is the Control Board's frame over the sky: its caption and its note
        // stand in the hairline, and the line lifts under the pointer. Nothing is drawn inside, so the sky shows through.
        readonly property bool framed: Theme.mxBleed
        readonly property int topPad: pnl.framed ? 0 : pnl.pad
        HoverHandler { id: pnlHov }
        BoardFrame {
            anchors.fill: parent
            title: pnl.title
            note: pnl.note
            lit: pnlHov.hovered
        }
        RoseFace {
            visible: !pnl.framed
            asWell: true; roseRadius: Theme.rPlate
            anchors.fill: parent
            radius: Theme.r2
            color: Theme.soften(Theme.swaWashInk, Theme.aFaint)
            border.width: 1
            border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
        }
        RowLayout {
            id: head
            x: pnl.pad; y: pnl.topPad
            width: parent.width - 2 * pnl.pad
            height: Theme.lhLabel
            spacing: Theme.s3
            opacity: pnl.framed ? 0 : 1           // the frame prints both; these keep the place and stay for a screen reader
            AppCap { Layout.fillWidth: true; label: pnl.title }
            Text {
                visible: pnl.note.length > 0
                textFormat: Text.PlainText
                text: pnl.note
                color: Theme.swaTextLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
        }
        ColumnLayout {
            id: inner
            x: pnl.pad
            y: pnl.topPad + head.height + Theme.s3
            width: parent.width - 2 * pnl.pad
            height: pnl.stretch ? Math.max(0, pnl.height - pnl.pad - pnl.topPad - head.height - Theme.s3) : implicitHeight
            spacing: Theme.s3
        }
    }

    // plain readable line of text in the app's own voice
    component Say: Text {
        color: Theme.swaTextValue
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
        renderType: Theme.textCrisp
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }
    component Dim: Text {
        color: Theme.swaTextLabel
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        renderType: Theme.textCrisp
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }

    // a one-line sparkline with a dot on the first value; values may hold nulls
    component Spark: Canvas {
        id: sp
        property var values: []
        property color line: Theme.swaAccInk
        property bool fillUnder: true
        onValuesChanged: requestPaint()
        onLineChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var v = [], i;
            for (i = 0; i < sp.values.length; i++) if (sp.values[i] !== null && sp.values[i] !== undefined) v.push(Number(sp.values[i]));
            if (v.length < 2 || width < 4) return;
            var lo = Math.min.apply(null, v), hi = Math.max.apply(null, v);
            if (hi - lo < 1e-6) { hi += 1; lo -= 1; }
            var pad = 3, w = width - 2 * pad, h = height - 2 * pad;
            function X(k) { return pad + w * k / (v.length - 1); }
            function Y(x) { return pad + h * (1 - (x - lo) / (hi - lo)); }
            ctx.beginPath();
            ctx.moveTo(X(0), Y(v[0]));
            for (i = 1; i < v.length; i++) ctx.lineTo(X(i), Y(v[i]));
            if (sp.fillUnder) {
                ctx.lineTo(X(v.length - 1), height); ctx.lineTo(X(0), height); ctx.closePath();
                ctx.fillStyle = Theme.soften(sp.line, 0.14);
                ctx.fill();
                ctx.beginPath();
                ctx.moveTo(X(0), Y(v[0]));
                for (i = 1; i < v.length; i++) ctx.lineTo(X(i), Y(v[i]));
            }
            ctx.strokeStyle = sp.line;
            ctx.lineWidth = 1.5;
            ctx.lineJoin = "round";
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(X(0), Y(v[0]), 2.5, 0, Math.PI * 2);
            ctx.fillStyle = sp.line;
            ctx.fill();
        }
    }

    // the high / low of one day on the shared scale
    component RangeBar: Item {
        id: rb
        property var lo: null
        property var hi: null
        property real sLo: win.scaleLo
        property real sHi: win.scaleHi
        implicitHeight: 6
        readonly property real span: Math.max(1, rb.sHi - rb.sLo)
        readonly property real a: rb.lo === null ? 0 : Math.max(0, Math.min(1, (Number(rb.lo) - rb.sLo) / rb.span))
        readonly property real b: rb.hi === null ? 1 : Math.max(0, Math.min(1, (Number(rb.hi) - rb.sLo) / rb.span))
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 4; radius: 2
            color: Theme.soften(Theme.swaWashInk, Theme.aWash)
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: rb.a * (parent.width - 8)
            width: Math.max(8, (rb.b - rb.a) * (parent.width - 8) + 8)
            height: 6; radius: 3
            gradient: Gradient {
                orientation: Gradient.Horizontal
                // weather-light-1213: under the black look the range is white light, dim at the cold end and full at
                // the warm end; the hot tone stays for readings that need attention (it used to colour every bar)
                GradientStop { position: 0; color: Theme.mxBleed ? Theme.mbA(0.30) : Theme.soften(Theme.swaWaterFill, 0.85) }
                GradientStop { position: 1; color: Theme.mxBleed ? Theme.mbA(0.95) : Theme.soften(Theme.swaWarnMi, 0.95) }
            }
        }
    }

    // chance of rain as a small bar, with its number
    component PopBar: Item {
        id: pb
        property var pop: null
        implicitHeight: 14
        implicitWidth: 76
        visible: pb.pop !== null && pb.pop !== undefined
        Rectangle {
            id: trk
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - numT.width - Theme.s3; height: 4; radius: 2
            color: Theme.soften(Theme.swaWashInk, Theme.aWash)
            Rectangle {
                width: parent.width * Math.max(0, Math.min(100, Number(pb.pop || 0))) / 100
                height: parent.height; radius: 2
                color: Theme.soften(Theme.swaWaterFill, 0.9)
            }
        }
        Text {
            id: numT
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 34
            horizontalAlignment: Text.AlignRight
            text: win.n(pb.pop) + "%"
            color: Number(pb.pop) >= 30 ? Theme.swaTextValue : Theme.swaTextLabel
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tCaption
            renderType: Theme.textCrisp
        }
    }

    // ── the atmosphere: what it is doing outside, on the window's own glass (shaders/weather_atmos.frag) ──
    // Its own small machine: it owns the clock, the drift of the cloud and the lightning, and eases from one sky to the next.
    // It names nothing outside itself, so Settings > Weather shows the very same thing (`Weather.Atmos`).
    component Atmos: Item {
        id: at
        property int condition: 0             // WeatherModel.js ATMOS
        property real night: 0
        property real golden: 0
        property real precip: 0
        property real wind: 0
        property real temp: 0.5
        property real moon: 0.5
        property bool disc: false             // draw the moon's face too (no other moon stands here)
        property real strength: 0.7
        property real foot: 0.45
        property real quiet: 0.35
        property real feather: 28
        property point body: Qt.point(0.8, 0.2)
        property bool run: false              // false = one still frame
        readonly property bool failed: fx.status === ShaderEffect.Error

        // the clock starts in the middle of things, so a still frame has rain in it and not the first drop
        property real clock: 40
        property real drift: 0.8
        property real flash: 0
        property int strikes: 3
        property int _from: 0
        property int _shown: 0
        property real _blend: 1
        Behavior on night { NumberAnimation { duration: Theme.motionMs(1400) } }
        Behavior on golden { NumberAnimation { duration: Theme.motionMs(1400) } }
        Behavior on precip { NumberAnimation { duration: Theme.motionMs(1400) } }
        Behavior on wind { NumberAnimation { duration: Theme.motionMs(1400) } }
        Behavior on temp { NumberAnimation { duration: Theme.motionMs(1400) } }
        Component.onCompleted: { at._from = at.condition; at._shown = at.condition; }
        onConditionChanged: {
            at._from = at._blend < 0.5 ? at._from : at._shown;
            at._shown = at.condition;
            ease.restart();
        }
        NumberAnimation { id: ease; target: at; property: "_blend"; from: 0; to: 1; duration: Theme.motionMs(1400); easing.type: Easing.InOutQuad }

        // 30 frames a second is enough for rain and half (or a fifth) of what the display's own rate would cost
        Timer {
            property real last: 0
            interval: 33
            repeat: true
            running: at.run && at.visible
            onRunningChanged: last = 0
            onTriggered: {
                var t = Date.now(), dt = last > 0 ? Math.min(0.1, (t - last) / 1000) : 0.033;
                last = t;
                at.clock += dt;
                at.drift += dt * (at.wind < 0 ? -1 : 1) * (0.015 + 0.10 * Math.abs(at.wind));
            }
        }
        // lightning: every 5 to 14 seconds, two soft swells and a fade. Under three flashes a second, never a hard white.
        Timer {
            id: storm
            interval: 1600
            repeat: true
            running: at.run && at.visible && at.condition === 5
            onRunningChanged: { storm.interval = 1600; if (!running) { strike.stop(); at.flash = 0; } }
            onTriggered: { at.strikes++; strike.restart(); storm.interval = 5000 + Math.random() * 9000; }
        }
        SequentialAnimation {
            id: strike
            NumberAnimation { target: at; property: "flash"; to: 0.55; duration: 110; easing.type: Easing.OutQuad }
            NumberAnimation { target: at; property: "flash"; to: 0.20; duration: 190 }
            NumberAnimation { target: at; property: "flash"; to: 0.90; duration: 130; easing.type: Easing.OutQuad }
            NumberAnimation { target: at; property: "flash"; to: 0; duration: 1100; easing.type: Easing.OutCubic }
        }
        ShaderEffect {
            id: fx
            anchors.fill: parent
            blending: true
            // bound BY NAME to the shader's block, member for member
            property real u_condition: at._shown
            property real u_from: at._from
            property real u_blend: at._blend
            property real u_time: at.clock
            property real u_drift: at.drift
            property real u_wind: at.wind
            property real u_precip: at.precip
            property real u_temp_norm: at.temp
            property real u_is_night: at.night
            property real u_golden: at.golden
            property real u_moon: at.moon
            property real u_disc: at.disc ? 1 : 0
            property real u_flash: at.flash
            property real u_seed: at.strikes
            property real u_strength: at.strength
            property real u_foot: at.foot
            property real u_quiet: at.quiet
            property real u_feather: at.feather
            property vector2d u_res: Qt.vector2d(Math.max(1, width), Math.max(1, height))
            property vector2d u_body: Qt.vector2d(at.body.x, at.body.y)
            fragmentShader: Qt.resolvedUrl("shaders/weather_atmos.frag.qsb")
        }
    }

    // ── the drawn sky, for when the shader is off: gradient, sun or moon or stars, drifting cloud, rain, snow, fog, lightning ──
    component Sky: Item {
        id: sky
        property string kind: "clear"
        property bool day: true
        property real cloud: 30
        property real phase: 0
        clip: true
        readonly property bool wet: kind === "rain" || kind === "heavyrain" || kind === "drizzle"
        readonly property bool snowy: kind === "snow" || kind === "sleet"
        readonly property int streaks: kind === "heavyrain" || kind === "storm" ? 54 : kind === "rain" ? 38 : kind === "drizzle" ? 22 : kind === "sleet" ? 24 : 0
        readonly property int flakes: kind === "snow" ? 40 : kind === "sleet" ? 14 : 0
        readonly property real gray: kind === "clouds" || kind === "fog" || wet || snowy || kind === "storm" ? 1 : kind === "partly" ? 0.5 : 0
        readonly property int puffs: kind === "clear" ? (cloud > 25 ? 2 : 1) : (gray >= 1 ? 6 : 4)
        function rnd(i, k) { var x = Math.sin(i * 12.9898 + k * 78.233) * 43758.5453; return x - Math.floor(x); }

        // bleed: the sky is the deepest pool in the window; only the light in it (sun, stars, rain) is drawn
        MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "deep"; radius: Theme.r2; wear: false }
        Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: Rectangle {
                gradient: Gradient {
                    GradientStop { position: 0; color: sky.day ? Theme.soften(Theme.swaWaterFill, 0.62 - sky.gray * 0.30) : Theme.soften(Theme.swaVoid, 0.96) }
                    GradientStop { position: 1; color: sky.day ? Theme.soften(Theme.swaSeamInk, 0.40 - sky.gray * 0.10) : Theme.soften(Theme.swaAccFill, 0.20) }
                }
            } }
        // stars, crisp, a few brighter and slowly twinkling
        Repeater {
            model: !sky.day && sky.gray < 1 ? 46 : (!sky.day ? 12 : 0)
            Rectangle {
                required property int index
                width: sky.rnd(index, 3) > 0.85 ? 3 : (sky.rnd(index, 3) > 0.5 ? 2 : 1)
                height: width; radius: width / 2
                x: Math.round(sky.rnd(index, 1) * sky.width)
                y: Math.round(sky.rnd(index, 2) * sky.height * 0.85)
                color: Theme.swaPaleInk
                opacity: 0.45 + 0.5 * Math.abs(Math.sin((sky.phase * 4 + sky.rnd(index, 4)) * Math.PI))
            }
        }
        // the sun: a solid disc with two crisp rings
        Item {
            visible: sky.day && sky.gray < 1
            x: sky.width * 0.50; y: 16 + Math.sin(sky.phase * Math.PI * 2) * 3
            width: 56; height: 56
            Rectangle { anchors.centerIn: parent; width: 56; height: 56; radius: 28; color: "transparent"; border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWarnMi, 0.30) }
            Rectangle { anchors.centerIn: parent; width: 44; height: 44; radius: 22; color: "transparent"; border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWarnMi, 0.50) }
            Rectangle { property color swaInk: Theme.swaFill(Theme.swaGoldGlow, 1); SwaPool {} anchors.centerIn: parent; width: 32; height: 32; radius: 16; color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaGoldGlow, 1); border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.swaWarnMi }
        }
        // clouds: solid puffs joined into one shape, flattened so overlaps do not show, drifting
        Repeater {
            model: sky.puffs
            Item {
                id: cl
                required property int index
                readonly property real h: 30 + sky.rnd(index, 6) * 22
                width: h * (2.6 + sky.rnd(index, 5) * 1.2)
                height: h
                y: 8 + sky.rnd(index, 7) * (sky.height * 0.50)
                x: ((sky.rnd(index, 8) + sky.phase * (0.5 + sky.rnd(index, 9) * 0.7)) % 1) * (sky.width + width) - width
                opacity: Theme.mxBleed ? 0.16 + sky.gray * 0.06 : Math.min(0.92, 0.50 + sky.cloud / 200 + sky.gray * 0.12)
                layer.enabled: true
                readonly property color tone: Theme.mxBleed ? Theme.swaT2 : sky.day ? Theme.swaPaleInk : Theme.soften(Theme.swaTextValue, 1).darker(2.4)
                Rectangle { y: cl.h * 0.42; width: cl.width; height: cl.h * 0.58; radius: height / 2; color: Qt.darker(cl.tone, sky.gray >= 1 ? 1.25 : 1.0) }
                Rectangle { x: cl.width * 0.14; y: cl.h * 0.12; width: cl.h * 0.74; height: width; radius: width / 2; color: Qt.darker(cl.tone, sky.gray >= 1 ? 1.25 : 1.0) }
                Rectangle { x: cl.width * 0.38; y: 0; width: cl.h * 0.96; height: width; radius: width / 2; color: Qt.darker(cl.tone, sky.gray >= 1 ? 1.25 : 1.0) }
                Rectangle { x: cl.width * 0.62; y: cl.h * 0.20; width: cl.h * 0.66; height: width; radius: width / 2; color: Qt.darker(cl.tone, sky.gray >= 1 ? 1.25 : 1.0) }
            }
        }
        // fog
        Repeater {
            model: sky.kind === "fog" ? 4 : 0
            Rectangle { property color swaInk: Theme.swaFill(Theme.swaWashInk, 0.22); SwaPool {}
                required property int index
                width: sky.width * 0.9; height: 22; radius: 11
                x: ((index * 0.31 + sky.phase) % 1) * sky.width * 0.4
                y: sky.height * (0.18 + index * 0.2)
                color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWashInk, 0.22)
            }
        }
        // rain: thin, hard-edged, slanted
        Repeater {
            model: sky.streaks
            Rectangle {
                required property int index
                width: 2; height: 10 + sky.rnd(index, 11) * 8
                color: Theme.swaWaterInk
                rotation: 14
                x: sky.rnd(index, 12) * (sky.width + 40) - 20
                y: ((sky.rnd(index, 13) + sky.phase * (sky.kind === "drizzle" ? 3 : 6) * (0.8 + sky.rnd(index, 14) * 0.5)) % 1) * (sky.height + 20) - 10
                opacity: 0.55 + sky.rnd(index, 15) * 0.4
            }
        }
        // snow: round flakes
        Repeater {
            model: sky.flakes
            Rectangle {
                required property int index
                width: 3 + Math.round(sky.rnd(index, 21) * 3); height: width; radius: width / 2
                color: Theme.swaPaleInk
                x: sky.rnd(index, 22) * sky.width + Math.sin((sky.phase * 6 + sky.rnd(index, 23)) * Math.PI * 2) * 8
                y: ((sky.rnd(index, 24) + sky.phase * 2 * (0.6 + sky.rnd(index, 25) * 0.6)) % 1) * (sky.height + 10) - 5
                opacity: 0.75 + sky.rnd(index, 26) * 0.25
            }
        }
        Rectangle {
            anchors.fill: parent
            visible: sky.kind === "storm"
            color: Theme.swaPaleInk
            opacity: { var q = (sky.phase * 8) % 1; return q > 0.93 ? (1 - q) * 5 : 0; }
        }
    }

    // one hour in the strip
    // T-0171 (the owner, Dec 23: a real thing shows its real icon in its own colour, the same everywhere): a SKY.
    // The theme's colour drawing of this kind of weather, by day or by night (LookIcons.weatherName -> the one
    // painter LookIcons.Sign: the sun is amber, rain is blue, the moon pearl with its plum stars), the same sky
    // in the hours, the days, the cities and the desktop widget. `color` is the ink of the line glyph that is
    // drawn instead where the theme's signs are off (Magma) or one ink ("White app icons").
    component SkyMark: Item {
        id: sm
        property var kind: ""                   // var: the forecast is empty until the first answer
        property var day: true
        property real size: 20
        property color color: Theme.swaTextSoft
        implicitWidth: size; implicitHeight: size
        width: size; height: size
        LookIcons.Sign { id: smSign; visible: smSign.drawn; anchors.centerIn: parent; name: LookIcons.weatherName(sm.kind, sm.day); box: sm.size; ink: sm.color }
        NyxIcon { visible: !smSign.drawn; anchors.centerIn: parent; name: win.glyph(sm.kind, sm.day); size: sm.size; color: sm.color }
    }
    component HourCell: Item {
        id: hc
        property var row: ({})
        property bool first: false
        property bool lit: false              // the curve under it points at this hour
        property bool dayTurn: false          // midnight: the next day begins at this cell
        readonly property alias hovered: hcHov.hovered
        width: 60
        height: 104
        RoseFace { bare: Theme.mxBleed; SwaPlate {}
            hot: hcHov.hovered || hc.lit || hc.first && !Theme.mxBleed; on: hc.first && Theme.mxBleed; litHover: hc.first ? 0.6 : Theme.litHover; edgeInk: hc.first && !Theme.mxBleed ? Theme.soften(Theme.swaWeave, 0.75) : "transparent"
            anchors.fill: parent
            radius: Theme.r1
            color: hc.first ? Theme.soften(Theme.swaAccFill, 0.22) : Theme.soften(Theme.swaTextValue, hcHov.hovered ? Theme.aWash : Theme.aFaint)
            border.width: 1
            border.color: hc.first ? Theme.soften(Theme.swaWeave, 0.75) : Theme.soften(Theme.swaWashInk, Theme.aWash)   // copper weave: the live 'now' chip
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.s3
            spacing: Theme.s2
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: hc.first ? qsTr("Now") : win.tShort(hc.row.t)
                color: hc.first ? Theme.swaTextValue : Theme.swaTextSoft
                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; font.weight: Font.DemiBold
                renderType: Theme.textCrisp
            }
            Item {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 22; implicitHeight: 22
                SkyMark { anchors.centerIn: parent; kind: hc.row.kind; day: hc.row.day; size: 22; color: hc.first ? Theme.swaTextValue : Theme.swaTextSoft }
            }
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: win.deg(hc.row.temp)
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; font.weight: Font.Bold
                renderType: Theme.textCrisp
            }
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: hc.row.pop !== null && hc.row.pop !== undefined && hc.row.pop >= 10 ? hc.row.pop + "%" : " "
                color: Theme.soften(Theme.swaWaterInk, 0.95)
                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
        }
        // ribbon light (T-0109): a hairline along the top of the cell. "Now" wears it in plum, always; any other hour takes
        // a white one while the pointer, or the curve's mark, is on it.
        Rectangle {
            id: hcLight
            x: Theme.s3
            y: 1
            width: parent.width - 2 * Theme.s3
            height: 1
            opacity: hc.first ? 1 : (hcHov.hovered || hc.lit ? 0.9 : 0)
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.soften(hc.first ? Theme.swaPlumLit : Theme.swaTextValue, 0) }
                GradientStop { position: 0.5; color: Theme.soften(hc.first ? Theme.swaPlumLit : Theme.swaTextValue, 0.9) }
                GradientStop { position: 1.0; color: Theme.soften(hc.first ? Theme.swaPlumLit : Theme.swaTextValue, 0) }
            }
            Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        }
        // midnight: a hairline in the gap before the cell, so the eye sees where tomorrow starts
        Rectangle {
            id: hcTurn
            visible: hc.dayTurn
            x: -Math.round(Theme.s3 / 2) - 1
            y: Theme.s3
            width: 1
            height: parent.height - 2 * Theme.s3
            color: Theme.soften(Theme.swaTextValue, 0.30)
        }
        HoverHandler { id: hcHov }
    }

    // ══ THE ATMOSPHERIC STAGE (T-0109): one city chip ═════════════════════════════════════════
    // A saved place as a chip in the hero's head: its sky, its name and its own temperature. The one on show wears the plum
    // rim; a tap, Space or Enter shows another; a right-click opens the place's own menu (the one the rail has). The chip
    // asks for nothing: it shows what the list of places and their overview already hold.
    component CityChip: Item {
        id: cc
        property var place: ({})
        readonly property var ov: win.ovFor(cc.place.name)
        readonly property bool current: cc.place.name === win.shownName
        readonly property bool lit: ccHov.hovered || cc.current || cc.activeFocus
        signal picked()
        signal menuWanted()
        implicitWidth: ccRow.implicitWidth + 2 * Theme.s4
        implicitHeight: 28
        width: implicitWidth
        height: implicitHeight
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: (cc.place.name || "") + (cc.ov ? ", " + win.deg(cc.ov.temp) : "")
        Accessible.focusable: true
        Accessible.onPressAction: cc.picked()
        Keys.onPressed: function (ev) {
            if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { cc.picked(); ev.accepted = true; }
        }
        scale: ccTap.pressed ? 0.985 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }
        HoverHandler { id: ccHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: ccTap; onTapped: cc.picked() }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: cc.menuWanted() }
        Rectangle {
            id: ccFace
            anchors.fill: parent
            radius: height / 2
            color: Theme.soften(Theme.swaTextValue, ccTap.pressed ? 0.14 : (cc.current ? 0.10 : (ccHov.hovered ? 0.08 : 0.03)))
            border.width: 1
            border.color: cc.current ? Theme.soften(Theme.swaPlumLit, 0.78) : Theme.soften(Theme.swaTextValue, cc.lit ? 0.34 : 0.14)
            Behavior on color { ColorAnimation { duration: Theme.durHover } }
            Behavior on border.color { ColorAnimation { duration: Theme.durHover } }
        }
        Row {
            id: ccRow
            anchors.centerIn: parent
            spacing: Theme.s2
            NyxIcon {
                visible: !!cc.place.here      // only "My location" has the key; undefined left the globe standing
                anchors.verticalCenter: parent.verticalCenter
                name: "globe"
                size: 14
                color: cc.lit ? Theme.swaTextValue : Theme.swaTextSoft
            }
            SkyMark {
                visible: !cc.place.here
                anchors.verticalCenter: parent.verticalCenter
                kind: cc.ov ? cc.ov.kind : "cloud"; day: cc.ov ? cc.ov.day : true
                size: 16
                color: cc.lit ? Theme.swaTextValue : Theme.swaTextSoft
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, 132)
                textFormat: Text.PlainText
                text: cc.place.name || "—"
                color: cc.lit ? Theme.swaTextValue : Theme.swaTextSoft
                font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.weight: cc.current ? Font.DemiBold : Font.Normal
                renderType: Theme.textCrisp; elide: Text.ElideRight
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: cc.ov ? win.deg(cc.ov.temp) : "—"
                color: cc.current ? Theme.swaTextValue : Theme.swaTextLabel
                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; font.weight: Font.DemiBold
                renderType: Theme.textCrisp
            }
        }
        FocusRing { anchors.fill: parent; radius: cc.height / 2; active: cc.activeFocus }
    }

    // ══ THE ATMOSPHERIC STAGE (T-0109): one vital of the ribbon ═══════════════════════════════
    // A reading as a micro-detail pill at the hero's foot: its sign, its name, the figure, a word for it where it fits whole,
    // and a hairline meter that eases to where the reading stands on its own range. A reading that needs attention (strong
    // wind, very high UV) takes the look's own warm light. The pill is handed everything it shows; a tap, Space or Enter
    // opens Details, where each one has its panel.
    component VitalPill: Item {
        id: vp
        property string icon: "temp"
        property string label: ""
        property string value: "—"
        property string unit: ""
        property string word: ""
        property real meter: -1                      // 0..1 along the hairline; under 0 = no reading (no meter)
        property bool alert: false
        signal tapped()
        readonly property bool blank: vp.value === "—" || vp.value === ""
        readonly property bool lit: vpHov.hovered || vp.activeFocus
        // the room beside the name: the word is shown whole or not at all (a clipped word says nothing)
        readonly property real wordRoom: vp.width - vpLabel.x - vpLabel.implicitWidth - 2 * Theme.s3 - Theme.s2
        readonly property color ink: vp.alert ? Theme.swaWarnMi : Theme.swaAccInk
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: vp.label + " " + vp.value + (vp.blank ? "" : vp.unit) + (vp.word.length ? ", " + vp.word : "")
        Accessible.focusable: true
        Accessible.onPressAction: vp.tapped()
        Keys.onPressed: function (ev) {
            if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { vp.tapped(); ev.accepted = true; }
        }
        scale: vpTap.pressed ? 0.985 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }
        HoverHandler { id: vpHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: vpTap; onTapped: vp.tapped() }
        // the light under the pointer and the keys
        Rectangle {
            id: vpWash
            anchors.fill: parent
            anchors.margins: 2
            radius: Theme.r1
            color: Theme.soften(Theme.swaTextValue, vpTap.pressed ? 0.12 : 0.07)
            opacity: vp.lit ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        }
        NyxIcon {
            id: vpIcon
            visible: vp.width >= 100
            x: Theme.s4
            anchors.verticalCenter: parent.verticalCenter
            name: vp.icon
            size: 16
            color: vp.alert ? vp.ink : (vp.lit ? Theme.swaTextValue : Theme.swaTextSoft)
        }
        Text {
            id: vpLabel
            x: vpIcon.visible ? vpIcon.x + vpIcon.width + Theme.s3 : Theme.s3
            y: Theme.s3
            width: Math.max(0, vp.width - x - Theme.s3 - (vpWord.visible ? vpWord.width + Theme.s2 : 0))
            textFormat: Text.PlainText
            text: vp.label
            color: Theme.swaTextLabel
            font.family: Theme.fUi; font.pixelSize: Theme.tCaption
            renderType: Theme.textCrisp; elide: Text.ElideRight
        }
        Text {
            id: vpWord
            visible: vp.word.length > 0 && vpWord.implicitWidth <= vp.wordRoom
            anchors.right: parent.right; anchors.rightMargin: Theme.s3
            anchors.baseline: vpLabel.baseline
            textFormat: Text.PlainText
            text: vp.word
            color: vp.alert ? vp.ink : Theme.swaTextSoft
            font.family: Theme.fUi; font.pixelSize: Theme.tCaption
            renderType: Theme.textCrisp
        }
        Row {
            id: vpRead
            x: vpLabel.x
            anchors.top: vpLabel.bottom
            spacing: Theme.s1
            Text {
                id: vpValue
                textFormat: Text.PlainText
                text: vp.value
                color: vp.blank ? Theme.swaTextLabel : Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; font.weight: Font.Bold
                renderType: Theme.textCrisp
            }
            Text {
                visible: !vp.blank && vp.unit.length > 0
                anchors.baseline: vpValue.baseline
                textFormat: Text.PlainText
                text: vp.unit
                color: Theme.swaTextSoft
                font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
        }
        // the meter: a hairline beside the figure, filled to where the reading stands
        Rectangle {
            id: vpTrack
            visible: vp.meter >= 0 && width >= 12
            x: vpRead.x + vpRead.width + Theme.s3
            anchors.verticalCenter: vpRead.verticalCenter
            width: Math.max(0, vp.width - x - Theme.s4)
            height: 2
            radius: 1
            color: Theme.soften(Theme.swaTextValue, vp.lit ? 0.24 : 0.14)
            Rectangle {
                id: vpFill
                width: Math.round(parent.width * Math.max(0, Math.min(1, vp.meter)))
                height: parent.height
                radius: 1
                color: vp.ink
                Behavior on width { NumberAnimation { duration: Theme.durSettle; easing.type: Easing.OutCubic } }
            }
        }
        FocusRing { anchors.fill: vpWash; radius: Theme.r1; active: vp.activeFocus }
    }

    // ── an alert banner ───────────────────────────────────────────
    component AlertBar: Item {
        id: ab
        property var a: ({})
        readonly property color tone: ab.a.level === "warning" ? Theme.swaDangerMi : ab.a.level === "watch" ? Theme.swaWarnMi : Theme.swaAccInk
        Layout.fillWidth: true
        implicitHeight: Theme.up4(abRow.implicitHeight + 2 * Theme.s4)
        SmoothRect { property color swaInk: Theme.swaFill(ab.tone, 0.12); SwaPool {}
            anchors.fill: parent
            radius: Theme.r1
            color: Theme.mxBleed ? "transparent" : Theme.soften(ab.tone, 0.12)
            border.width: 1
            border.color: Theme.mxBleed ? "transparent" : Theme.soften(ab.tone, 0.65)
        }
        RowLayout {
            id: abRow
            anchors.fill: parent
            anchors.margins: Theme.s4
            spacing: Theme.s4
            NyxIcon { name: "warn"; size: 20; color: ab.tone }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    Layout.fillWidth: true
                    text: ab.a.event || qsTr("Weather alert")
                    color: Theme.swaTextValue
                    font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                    renderType: Theme.textCrisp
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: (ab.a.headline && ab.a.headline.length ? ab.a.headline : (ab.a.sender || ""))
                    color: Theme.swaTextSoft
                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                    renderType: Theme.textCrisp
                    elide: Text.ElideRight
                }
            }
        }
    }

    // T-0304: A VIEW IS BUILT WHEN IT IS LOOKED AT, OR AFTER THE WINDOW. The Overview stands with the window; the four others come in once it is there.
    QtObject {
        id: latePace
        property int up: 0
        property bool all: false
        readonly property var host: win
        readonly property int to: 4
        readonly property int rank: 9
        property Loader coming: null                // one at a time: several at once would hold the shell still
        readonly property bool busy: latePace.coming !== null && latePace.coming.status === Loader.Loading
        Component.onCompleted: AppPolicy.fill(latePace)
    }
    component Late: Loader {
        id: late
        property int place: 0                       // 0: only when it is asked for
        property bool want: false
        property bool asked: false                  // looked at once: it stays
        property bool up: false                     // turns true only when the part is there to see it, so a sheet opens as it always did
        readonly property int seedPass: 1           // MbPool: the part stands where this Loader stands
        asynchronous: !late.want && !late.asked     // nobody waits for it: a little per frame; asked for: now
        active: late.asked || (late.place > 0 && latePace.up >= late.place)
        onStatusChanged: if (late.status === Loader.Loading) latePace.coming = late
        onLoaded: late.up = late.want
        onWantChanged: { if (late.want) late.asked = true; late.up = late.want && late.item !== null; }
        Component.onCompleted: if (late.want) late.asked = true
        function now() { late.asked = true; }       // whoever calls this can use the part in the next line
    }

    // ── layout ────────────────────────────────────────────────────
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: Qt.callLater(function () { if (!win._menuTaken) win.mainMenu(); win._menuTaken = false; })
    }
    Loader {
        id: skyLoad
        anchors.fill: page
        active: win.open && win.atmosOn && (win.has || win.skyPreview >= 0)
        sourceComponent: Atmos {
            condition: win.scene.condition
            night: win.scene.night
            golden: win.scene.golden
            precip: win.scene.precip
            wind: win.scene.wind
            temp: win.scene.temp
            moon: win.scene.moon
            strength: win.atmosStrength
            body: win.skyBody
            run: win.open && !Theme.stillMotion
            onFailedChanged: if (failed) { win.atmosBroken = true; console.warn("[Weather] the sky shader did not load; showing the drawn sky"); }
        }
    }
    RowLayout {
        id: page
        anchors.fill: parent
        spacing: Theme.s5
        onWidthChanged: Qt.callLater(win.placeBody)
        onHeightChanged: Qt.callLater(win.placeBody)

        // RAIL: Places · Add a place · Units
        AppRail {
            id: rail
            visible: win.railOn
            narrow: false

            AppNav { cap: qsTr("Places") }
            Repeater {
                model: win.places
                Item {
                    id: pr
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: pnav.implicitHeight
                    HoverHandler { id: prHov }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: { win._menuTaken = true; win.placeMenu(pr.modelData); } }
                    AppNav {
                        id: pnav
                        anchors.fill: parent
                        icon: pr.modelData.here ? "globe" : (win.ovFor(pr.modelData.name) ? win.glyph(win.ovFor(pr.modelData.name).kind, win.ovFor(pr.modelData.name).day) : "cloud")
                        label: pr.modelData.name || "—"
                        count: prHov.hovered && win.places.length > 0 ? "" : (win.ovFor(pr.modelData.name) ? win.deg(win.ovFor(pr.modelData.name).temp) : "")
                        current: pr.modelData.name === win.shownName
                        onTapped: win.activate(pr.modelData.name)
                    }
                    // a small x that appears on hover: take this city off the list
                    Item {
                        visible: prHov.hovered
                        anchors.right: parent.right; anchors.rightMargin: Theme.s4
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22; height: 22
                        RoseFace {
                            asRow: true; pressed: rfTap1.pressed; hot: xHov.hovered; roseRadius: 11
                            anchors.fill: parent
                            radius: 11
                            color: xHov.hovered ? Theme.soften(Theme.swaWashInk, Theme.aHover) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                        }
                        NyxIcon { anchors.centerIn: parent; name: "x"; size: 12; color: Theme.swaTextSoft }
                        HoverHandler { id: xHov; cursorShape: Qt.PointingHandCursor }
                        KitTip { mx: Theme.mx; hovered: xHov.hovered; text: qsTr("Remove place"); alignEnd: true }
                        TapHandler { id: rfTap1; onTapped: win.removePlace(pr.modelData.name) }
                    }
                }
            }
            Dim {
                visible: win.places.length === 0
                Layout.leftMargin: Theme.s5
                Layout.rightMargin: Theme.s4
                text: qsTr("No saved places yet.")
            }

            AppNav { cap: qsTr("Add a place") }
            SetField {
                id: qField
                Layout.fillWidth: true
                Layout.leftMargin: Theme.s4
                Layout.rightMargin: Theme.s4
                FieldMenu { target: qField.inputItem }
                placeholder: qsTr("City, e.g. Kyoto")
                onEdited: function (t) {
                    win.query = t;
                    win.findDone = false;
                    if (t.trim() === "") { findTimer.stop(); win.found = []; win.findNote = ""; win.finding = false; }
                    else if (t.trim().length >= 2) findTimer.restart();
                }
                onAccepted: win.searchCity()
            }
            Ghost {
                Layout.leftMargin: Theme.s4
                compact: true
                icon: "search"
                mark: qsTr("Search")
                busy: win.finding
                onTapped: win.searchCity()
            }
            Repeater {
                model: win.found
                ColumnLayout {
                    id: fr
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 0
                    AppNav {
                        icon: "plus"
                        label: win.foundLabel(fr.modelData)
                        count: fr.modelData.cc || ""
                        onTapped: win.pick(fr.modelData)
                    }
                    Dim {
                        visible: win.foundSub(fr.modelData).length > 0
                        Layout.leftMargin: Theme.s5 + 24
                        Layout.rightMargin: Theme.s4
                        Layout.topMargin: -4
                        text: win.foundSub(fr.modelData)
                        elide: Text.ElideRight
                    }
                }
            }
            Dim {
                visible: win.finding && win.found.length === 0
                Layout.leftMargin: Theme.s5
                Layout.rightMargin: Theme.s4
                text: qsTr("Searching…")
            }
            Dim {
                visible: win.findNote.length > 0
                Layout.leftMargin: Theme.s5
                Layout.rightMargin: Theme.s4
                text: win.findNote
            }

            AppNav { cap: qsTr("My location") }
            AppNav {
                icon: "globe"
                label: qsTr("Use my location")
                count: win.locating ? qsTr("…") : (win.here.on === true ? qsTr("On") : qsTr("Off"))
                current: win.here.on === true
                onTapped: win.setHere(win.here.on !== true)
            }
            Dim {
                Layout.leftMargin: Theme.s5
                Layout.rightMargin: Theme.s4
                wrapMode: Text.WordWrap
                color: win.hereErr.length > 0 ? Theme.swaWarnMi : Theme.swaTextLabel
                text: win.hereErr.length > 0 ? win.hereErr
                      : win.here.on === true && win.here.name ? qsTr("You are in %1. Updates by itself.").arg(win.here.name + (win.here.admin ? ", " + win.here.admin : ""))
                      : qsTr("Show the weather where you are, and keep it current as you travel.")
            }
            AppNav { cap: qsTr("Units") }
            AppSeg {
                Layout.leftMargin: Theme.s4
                small: true
                options: [{ value: "imperial", label: qsTr("°F · mph") }, { value: "metric", label: qsTr("°C · km/h") }]
                value: win.imperial ? "imperial" : "metric"
                onSelected: function (v) { win.setUnits(v); }
            }

            AppNav { cap: Theme.mxBleed ? qsTr("This forecast") : qsTr("About this forecast") }
            AppNav { cap: qsTr("Alerts"); visible: win.has }
            Dim {
                visible: win.has
                Layout.leftMargin: Theme.s5; Layout.rightMargin: Theme.s4
                text: win.alerts.length > 0 ? qsTr("%1 in force: %2").arg(win.alerts.length).arg(win.alerts[0].event)
                      : (win.wx.alertsOk === false ? qsTr("Not available for this place (United States only).") : qsTr("None in force."))
                color: win.alerts.length > 0 ? Theme.swaWarnMi : Theme.swaTextLabel
            }
            AppNav { cap: qsTr("Today"); visible: win.has }
            Dim { visible: win.has; Layout.leftMargin: Theme.s5; Layout.rightMargin: Theme.s4; text: qsTr("Sunrise %1  ·  sunset %2").arg(win.tFull(win.today.sunrise)).arg(win.tFull(win.today.sunset)) }
            Dim { visible: win.has; Layout.leftMargin: Theme.s5; Layout.rightMargin: Theme.s4; text: qsTr("Moon: %1, %2% lit").arg(win.moon().name).arg(win.moon().lit) }
            Dim { Layout.leftMargin: Theme.s5; Layout.rightMargin: Theme.s4; wrapMode: Text.WordWrap
                  text: !win.has ? "" : win.offline ? qsTr("Updated %1 (saved). %2").arg(win.stamp(win.wx.at)).arg(win.failText) : qsTr("Updated %1").arg(win.ageOf(win.wx.at)) }
            Dim { Layout.leftMargin: Theme.s5; Layout.rightMargin: Theme.s4; text: qsTr("Forecast: Open-Meteo") }
            Dim { Layout.leftMargin: Theme.s5; Layout.rightMargin: Theme.s4; text: qsTr("Radar and alerts: National Weather Service, United States") }
            Dim { Layout.leftMargin: Theme.s5; Layout.rightMargin: Theme.s4; text: qsTr("Each place is sent as a rounded point, nothing else.") }
        }

        // MAIN
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4

            AppBar {
                Layout.fillWidth: true
                AppSeg {
                    options: win.wide
                             ? [{ value: "overview", label: qsTr("Overview") }, { value: "hourly", label: qsTr("Hourly") },
                                { value: "days", label: qsTr("10 days") }, { value: "rain", label: qsTr("Rain") },
                                { value: "details", label: qsTr("Details") }]
                             : [{ value: "overview", label: qsTr("Now") }, { value: "hourly", label: qsTr("Hourly") },
                                { value: "days", label: qsTr("Days") }, { value: "rain", label: qsTr("Rain") },
                                { value: "details", label: qsTr("More") }]
                    value: win.view
                    onSelected: function (v) { win.setView(v); }
                }
                trailing: [
                    Ghost {
                        visible: win.liveSky
                        icon: "eye"
                        on: win.skyPreview >= 0
                        mark: win.skyPreview >= 0 ? qsTr("Preview: %1").arg(win.skyNames[win.skyPreview]) : (win.wide ? qsTr("Preview a sky") : "")
                        Accessible.name: qsTr("Preview a sky")
                        onTapped: win.skyMenu()
                    },
                    Ghost {
                        visible: win.skyPreview >= 0
                        icon: "x"
                        mark: qsTr("Real sky")
                        onTapped: win.skyPreview = -1
                    },
                    Ghost { icon: "refresh"; busy: win.fetching; onTapped: win.refresh() }
                ]
            }

            Repeater {
                model: win.has ? win.alerts.slice(0, 2) : []
                AlertBar { required property var modelData; a: modelData }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                SetEmpty {
                    visible: !win.hasPlace
                    anchors.fill: parent
                    icon: "cloud"
                    title: qsTr("Where are you?")
                    text: qsTr("Search for a city under Add a place, for example Boston or Kyoto, and pick the match. You can keep up to eight, and each one is remembered.")
                }
                SetEmpty {
                    visible: win.hasPlace && !win.has
                    anchors.fill: parent
                    icon: win.fetching ? "cloud" : win.failIcon
                    title: win.fetching ? win.shownName : win.failTitle
                    error: !win.fetching
                    text: win.fetching ? qsTr("Getting the forecast…") : (win.failKind === "offline" ? qsTr("No saved forecast for %1 yet, and this computer can't reach the internet. Connect and try again.").arg(win.shownName) : win.status)
                    SetButton { visible: !win.fetching; icon: "refresh"; text: qsTr("Retry"); onClicked: win.refresh() }
                    SetButton { visible: !win.fetching && win.failKind === "location"; ghost: true; icon: "trash"; text: qsTr("Remove this place"); onClicked: win.removePlace(win.shownName) }
                }

                // ═══ OVERVIEW: one screen, two columns, no scrolling ═══
                RowLayout {
                    id: ovBody
                    visible: win.has && win.view === "overview"
                    anchors.fill: parent
                    spacing: Theme.s5

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: Theme.s4

                        // the hero: the live sky, the weather in words, the moon
                        Item {
                            id: hero
                            // in a small window the words get the room; the moon is still in the list on the left
                            readonly property bool narrow: hero.width < 340
                            // atmos-stage (T-0109): the head (city chips) and the foot (vitals ribbon) stand above and below the
                            // 184 px the hero always had; the middle keeps its own layout, and a short window keeps only the middle
                            readonly property bool grand: win.stageRoomy && !hero.narrow
                            readonly property int headH: win.chipsOn ? 28 + Theme.s4 : 0
                            readonly property int footH: win.stageRoomy ? 48 : 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: 184 + hero.headH + hero.footH + (hero.grand ? Theme.s4 : 0)
                            onHeightChanged: Qt.callLater(win.placeBody)
                            HoverHandler { id: heroHov }
                            SmoothRect { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.6); SwaPool {}
                                anchors.fill: parent
                                radius: Theme.r2
                                color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.6)
                                border.width: 1
                                border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, Theme.aFocus)
                            }
                            // the stage's frame under the black look, where the plate itself is not drawn: the Control Board's
                            // wine line (T-0215, the same line as every card's frame), lifting under the pointer (the other
                            // looks keep the plate's own edge)
                            Rectangle {
                                id: heroRim
                                visible: Theme.mxBleed
                                anchors.fill: parent
                                radius: Theme.r2
                                color: "transparent"
                                border.width: 1
                                border.color: Theme.soften(heroHov.hovered ? Theme.wineGraph : Theme.wineLine, heroHov.hovered ? Theme.boardLineLitA : Theme.boardLineA)
                                Behavior on border.color { enabled: !Theme.stillMotion; ColorAnimation { duration: Theme.durHover } }
                            }
                            Item {
                                anchors.fill: parent
                                anchors.margins: 2
                                clip: true
                                Loader {
                                    anchors.fill: parent
                                    active: win.open && !win.atmosOn      // the atmosphere behind the page is the sky
                                    sourceComponent: Sky {
                                        kind: win.scene.kind
                                        day: win.scene.day
                                        cloud: Number(win.now.cloud || 0)
                                        phase: win.liveSky ? win.skyPhase : 0
                                    }
                                }
                                // a scrim so the words stay readable over the drawn sky (the shader holds this side back itself)
                                Rectangle {
                                    visible: !win.atmosOn
                                    anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                                    width: parent.width * 0.62
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0; color: Theme.soften(Theme.swaVoid, 0.82) }
                                        GradientStop { position: 1; color: "transparent" }
                                    }
                                }
                            }
                            // the plum accent: a hairline of light along the top of the stage, fading out before the corners
                            Rectangle {
                                id: heroAccent
                                x: Theme.r2 + Theme.s4
                                y: 1
                                width: Math.max(0, parent.width - 2 * x)
                                height: 1
                                opacity: heroHov.hovered ? 1 : 0.7
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                                    GradientStop { position: 0.5; color: Theme.soften(Theme.swaPlumLit, 0.95) }
                                    GradientStop { position: 1.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                                }
                                Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                            }
                            // the head: every saved place as a chip (two or more; one place needs no selector)
                            Flickable {
                                id: cityChips
                                visible: win.chipsOn
                                x: Theme.s6 - 4
                                y: Theme.s4 - 4
                                width: parent.width - 2 * x
                                height: 36                               // the chips (28) and room for the focus ring round them
                                contentWidth: chipRow.width + 8
                                contentHeight: height
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                flickableDirection: Flickable.HorizontalFlick
                                Accessible.role: Accessible.List
                                Accessible.name: qsTr("Places")
                                // a chip the keys land on is brought into view
                                function reveal(it) {
                                    var a = it.x + chipRow.x - Theme.s3, b = it.x + chipRow.x + it.width + Theme.s3;
                                    if (a < cityChips.contentX)
                                        cityChips.contentX = Math.max(0, a);
                                    else if (b > cityChips.contentX + cityChips.width)
                                        cityChips.contentX = Math.min(Math.max(0, cityChips.contentWidth - cityChips.width), b - cityChips.width);
                                }
                                Row {
                                    id: chipRow
                                    x: 4; y: 4
                                    spacing: Theme.s3
                                    Repeater {
                                        model: win.chipsOn ? win.places : []
                                        CityChip {
                                            id: chip
                                            required property var modelData
                                            place: chip.modelData
                                            onPicked: win.activate(chip.modelData.name)
                                            onMenuWanted: { win._menuTaken = true; win.placeMenu(chip.modelData); }
                                            onActiveFocusChanged: if (chip.activeFocus) cityChips.reveal(chip)
                                        }
                                    }
                                }
                            }
                            // place and time, top left
                            ColumnLayout {
                                x: Theme.s6; y: Theme.s5 + hero.headH
                                width: hero.narrow ? parent.width - 2 * Theme.s6 : parent.width * 0.58
                                spacing: 0
                                Text {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: win.shownName
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                                    renderType: Theme.textCrisp; elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: (win.shownAdmin.length ? win.shownAdmin + "  ·  " : "") + qsTr("%1 local").arg(win.tFull(win.cityNow))
                                    color: Theme.swaTextSoft
                                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                    renderType: Theme.textCrisp; elide: Text.ElideRight
                                }
                            }
                            // the weather, bottom left
                            ColumnLayout {
                                id: heroRead
                                x: Theme.s6
                                anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s5 + hero.footH
                                width: hero.narrow ? parent.width - 2 * Theme.s6 : parent.width * 0.62
                                spacing: Theme.s1
                                RowLayout {
                                    spacing: hero.narrow ? Theme.s3 : Theme.s5
                                    SkyMark { kind: win.now.kind; day: win.now.day; size: hero.narrow ? 24 : (hero.grand ? 40 : 32); color: Theme.swaTextValue }
                                    Row {
                                        spacing: Theme.s2
                                        // the one large reading of the stage: the look's jumbo size where the stage has its room
                                        SetNum { id: heroTemp; family: Theme.fUi; weight: Theme.swaHeroW(Font.DemiBold); text: win.n(win.now.temp); size: hero.grand ? Theme.tJumbo : Theme.instTHero }
                                        Text { y: Theme.s2; text: win.unit; color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tTitle; renderType: Theme.textCrisp }
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        textFormat: Text.PlainText
                                        text: win.now.text || ""
                                        color: Theme.swaTextValue
                                        font.family: Theme.fUi; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold
                                        fontSizeMode: Text.HorizontalFit; minimumPixelSize: Theme.tCaption   // "Thunderstorm, hail" beside a large reading
                                        renderType: Theme.textCrisp; elide: Text.ElideRight
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: qsTr("High %1  ·  Low %2  ·  feels like %3").arg(win.deg(win.today.hi)).arg(win.deg(win.today.lo)).arg(win.deg(win.now.feel))
                                    color: Theme.swaTextSoft
                                    font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                    renderType: Theme.textCrisp; elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: win.rainWords().text
                                    color: win.rainWords().wet ? Theme.swaWaterInk : Theme.swaTextLabel
                                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                    renderType: Theme.textCrisp; elide: Text.ElideRight
                                }
                            }
                            // the moon, always: its phase tonight, glowing when the sky is dark
                            Item {
                                id: moonBlock
                                visible: !hero.narrow
                                anchors.right: parent.right; anchors.rightMargin: Theme.s7
                                anchors.top: parent.top; anchors.topMargin: Theme.s5 + hero.headH
                                width: 96; height: parent.height - 2 * Theme.s5 - hero.headH - hero.footH
                                readonly property bool dark: win.now.day === false
                                Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.88); SwaPool {}
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 0; width: 84; height: 84; radius: 42
                                    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.88)
                                    border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaTextValue, moonBlock.dark ? 0.40 : 0.18)
                                }
                                MoonDisc { anchors.horizontalCenter: parent.horizontalCenter; y: 6; width: 72; height: 72 }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 92
                                    textFormat: Text.PlainText
                                    text: win.moon().name
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.weight: Font.DemiBold
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 108
                                    text: qsTr("%1% lit").arg(win.moon().lit)
                                    color: Theme.swaTextSoft
                                    font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                                    renderType: Theme.textCrisp
                                }
                            }
                            // freshness, bottom right
                            Row {
                                anchors.right: parent.right; anchors.rightMargin: Theme.s5
                                anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s3 + hero.footH
                                spacing: Theme.s3
                                // the freshness light: live when the forecast is current, warm when it is a saved copy, dim while it updates
                                Rectangle {
                                    id: freshDot
                                    visible: !hero.narrow || win.fetching || win.offline
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 6; height: 6; radius: 3
                                    color: win.fetching ? Theme.soften(Theme.swaTextValue, 0.45) : (win.offline ? Theme.swaWarnMi : Theme.swaOkMi)
                                    Behavior on color { ColorAnimation { duration: Theme.durHover } }
                                    Rectangle {                           // its soft halo: the same light, wider and faint
                                        anchors.centerIn: parent
                                        width: 12; height: 12; radius: 6
                                        color: Theme.soften(freshDot.color, 0.18)
                                    }
                                }
                                Text {
                                    visible: !hero.narrow || win.fetching || win.offline
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: win.fetching ? qsTr("Updating…")
                                        : win.offline ? (win.failKind === "offline" ? qsTr("Offline") : win.failKind === "slow" ? qsTr("Slow") : qsTr("Service error"))
                                        : win.status
                                    color: win.offline ? Theme.swaWarnMi : Theme.swaTextLabel
                                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                    renderType: Theme.textCrisp
                                }
                                SetButton { visible: win.offline && !win.fetching; small: true; ghost: true; icon: "refresh"; text: qsTr("Retry"); onClicked: win.refresh() }
                            }
                            // the foot: feels like, humidity, wind and UV as micro-detail pills, each with its meter
                            Item {
                                id: vitalsRibbon
                                visible: hero.footH > 0
                                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                anchors.leftMargin: Theme.s3; anchors.rightMargin: Theme.s3; anchors.bottomMargin: 2
                                height: Math.max(0, hero.footH - 2)
                                Accessible.role: Accessible.List
                                Accessible.name: qsTr("Details")
                                // the seam between the reading and its vitals: a plum hairline that fades out before the corners
                                Rectangle {
                                    x: Theme.s4
                                    width: Math.max(0, parent.width - 2 * x)
                                    height: 1
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                                        GradientStop { position: 0.5; color: Theme.soften(Theme.swaPlumLit, 0.55) }
                                        GradientStop { position: 1.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                                    }
                                }
                                Row {
                                    id: vitalsRow
                                    anchors.fill: parent
                                    anchors.topMargin: 1
                                    Repeater {
                                        model: win.vitals.length                 // four pills that stay; each reads its own entry as it changes
                                        VitalPill {
                                            id: pill
                                            required property int index
                                            readonly property var v: win.vitals[pill.index] || ({})
                                            width: vitalsRow.width / win.vitals.length
                                            height: vitalsRow.height
                                            icon: pill.v.icon || "temp"
                                            label: pill.v.label || ""
                                            value: pill.v.value || "—"
                                            unit: pill.v.unit || ""
                                            word: pill.v.word || ""
                                            meter: pill.v.meter === undefined ? -1 : pill.v.meter
                                            alert: pill.v.alert === true
                                            onTapped: win.setView("details")
                                            // a hair of a seam between one vital and the next
                                            Rectangle {
                                                visible: pill.index > 0
                                                y: Theme.s3
                                                width: 1
                                                height: parent.height - 2 * Theme.s3
                                                color: Theme.soften(Theme.swaTextValue, 0.10)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            AppCap { label: qsTr("Next 24 hours") }
                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignRight
                                textFormat: Text.PlainText
                                text: win.hourText(hourStrip.hh[hourStrip.at], hourStrip.at)
                                color: hourStrip.over >= 0 ? Theme.swaTextValue : Theme.swaTextLabel
                                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                                renderType: Theme.textCrisp; elide: Text.ElideRight
                            }
                        }
                        Flickable {
                            id: hourStrip
                            readonly property var hh: win.hours.slice(0, 24)
                            property int over: -1                                    // the hour under the pointer, on a cell or on the curve
                            readonly property int at: hourStrip.over >= 0 && hourStrip.over < hourStrip.hh.length ? hourStrip.over : 0
                            readonly property bool curve: win.height >= 720          // a short window keeps the week instead
                            Layout.fillWidth: true
                            Layout.preferredHeight: hourStrip.curve ? 104 + Theme.s2 + 48 : 104
                            clip: true
                            contentWidth: hourRow.width
                            contentHeight: height
                            boundsBehavior: Flickable.StopAtBounds
                            Row {
                                id: hourRow
                                spacing: Theme.s3
                                Repeater {
                                    model: hourStrip.hh
                                    HourCell {
                                        id: cell
                                        required property var modelData
                                        required property int index
                                        row: modelData
                                        first: index === 0
                                        lit: hourStrip.over === index
                                        dayTurn: index > 0 && String(modelData.t).substr(11, 2) === "00"
                                        onHoveredChanged: if (cell.hovered) hourStrip.over = cell.index; else if (hourStrip.over === cell.index) hourStrip.over = -1
                                    }
                                }
                            }
                            // the same hours as one line, each point under its own cell
                            HourLine {
                                visible: hourStrip.curve
                                y: 104 + Theme.s2
                                width: hourRow.width; height: 48
                                hh: hourStrip.hh
                                step: 60 + Theme.s3
                                active: hourStrip.at
                                onPointed: function (i) { hourStrip.over = i; }
                            }
                        }

                        Panel {
                            Layout.fillHeight: true
                            stretch: true
                            title: qsTr("The week")
                            note: qsTr("tap for all ten days")
                            pad: Theme.s4
                            Repeater {
                                model: win.days.slice(0, 7)
                                // ribbon light (T-0109): a day of the week is a real control. It lights under the pointer and the keys,
                                // gives under the press, wears a plum tick while it is lit, and Space or Enter opens its day.
                                Item {
                                    id: wkRow
                                    required property var modelData
                                    required property int index
                                    readonly property bool lit: wkHov.hovered || wkRow.activeFocus
                                    function open() { win.selDay = wkRow.index; win.setView("days"); }
                                    activeFocusOnTab: true
                                    Accessible.role: Accessible.ListItem
                                    Accessible.name: win.dayText(wkRow.modelData, wkRow.index)
                                    Accessible.focusable: true
                                    Accessible.onPressAction: wkRow.open()
                                    Keys.onPressed: function (ev) {
                                        if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { wkRow.open(); ev.accepted = true; }
                                    }
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    implicitHeight: wkLine.implicitHeight
                                    Rectangle {
                                        id: wkWash
                                        anchors.fill: parent
                                        anchors.leftMargin: -Theme.s3; anchors.rightMargin: -Theme.s3
                                        radius: Theme.r1
                                        color: Theme.soften(Theme.swaTextValue, wkTap.pressed ? 0.11 : 0.06)
                                        opacity: wkRow.lit ? 1 : 0
                                        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                                    }
                                    Rectangle {
                                        id: wkTick
                                        x: -Theme.s3
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 2
                                        height: Math.max(0, Math.min(14, parent.height - Theme.s2))
                                        radius: 1
                                        color: Theme.swaPlumLit
                                        opacity: wkRow.lit ? 1 : 0
                                        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                                    }
                                    RowLayout {
                                        id: wkLine
                                        anchors.fill: parent
                                        spacing: Theme.s4
                                        scale: wkTap.pressed ? 0.985 : 1
                                        Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }
                                        Text {
                                            Layout.preferredWidth: 56
                                            text: win.dayShort(wkRow.modelData.date, wkRow.index)
                                            color: wkRow.index === 0 || wkRow.lit ? Theme.swaTextValue : Theme.swaTextSoft
                                            font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: wkRow.index === 0 ? Font.DemiBold : Font.Normal
                                            renderType: Theme.textCrisp
                                        }
                                        SkyMark { kind: wkRow.modelData.kind; day: true; size: 18; color: wkRow.lit ? Theme.swaTextValue : Theme.swaTextSoft }
                                        PopBar { Layout.preferredWidth: 78; pop: wkRow.modelData.pop }
                                        Text {
                                            Layout.preferredWidth: 32; horizontalAlignment: Text.AlignRight
                                            text: win.deg(wkRow.modelData.lo); color: Theme.swaTextLabel
                                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp
                                        }
                                        RangeBar { Layout.fillWidth: true; lo: wkRow.modelData.lo; hi: wkRow.modelData.hi }
                                        Text {
                                            Layout.preferredWidth: 32
                                            text: win.deg(wkRow.modelData.hi); color: Theme.swaTextValue
                                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; font.weight: Font.Bold; renderType: Theme.textCrisp
                                        }
                                    }
                                    TapHandler { id: wkTap; onTapped: wkRow.open() }
                                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: { win._menuTaken = true; win.dayMenu(wkRow.modelData, wkRow.index); } }
                                    HoverHandler { id: wkHov; cursorShape: Qt.PointingHandCursor }
                                    FocusRing { anchors.fill: wkWash; radius: Theme.r1; active: wkRow.activeFocus }
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 304
                        Layout.minimumWidth: 304
                        Layout.maximumWidth: 304
                        spacing: Theme.s4

                        AppStats {
                            minTileW: 144
                            onTapped: win.setView("details")
                            model: [
                                { label: qsTr("Feels like"), value: win.n(win.now.feel), unit: win.unit, tappable: true },
                                { label: qsTr("Wind") + (win.now.dir ? " " + win.now.dir : ""), value: win.n(win.now.wind), unit: win.wunit, tappable: true },
                                { label: qsTr("Gusts"), value: win.n(win.now.gust), unit: win.wunit, tappable: true },
                                { label: qsTr("Humidity"), value: win.n(win.now.hum), unit: "%", tappable: true, meter: win.now.hum === null || win.now.hum === undefined ? -1 : win.now.hum / 100 },
                                { label: qsTr("Dew point"), value: win.n(win.now.dew), unit: win.unit, tappable: true },
                                { label: qsTr("UV index"), value: win.f1(win.now.uv), tappable: true, level: win.now.uv >= 8 ? 2 : win.now.uv >= 6 ? 1 : 0,
                                  meter: win.now.uv === null || win.now.uv === undefined ? -1 : Math.min(1, win.now.uv / 11) },
                                { label: qsTr("Pressure"), value: win.now.press === null || win.now.press === undefined ? "" : String(win.now.press), unit: win.pressunit, tappable: true },
                                { label: qsTr("Visibility"), value: win.f1(win.now.vis), unit: win.vunit, tappable: true },
                                { label: qsTr("Cloud cover"), value: win.n(win.now.cloud), unit: "%", tappable: true, meter: win.now.cloud === null || win.now.cloud === undefined ? -1 : win.now.cloud / 100 },
                                { label: qsTr("Rain today"), value: win.n(win.today.pop), unit: "%", tappable: true, meter: win.today.pop === null || win.today.pop === undefined ? -1 : win.today.pop / 100 }
                            ]
                        }
                        Panel {
                            title: win.sunNow && !win.sunNow.up ? qsTr("Night") : qsTr("Sun")
                            note: win.sunWords
                            pad: Theme.s4
                            SunArc { Layout.fillWidth: true; Layout.preferredHeight: 78 }
                        }
                        Panel {
                            Layout.fillHeight: true
                            stretch: true
                            title: qsTr("Rain, next hours")
                            note: win.minutely.length >= 4 ? qsTr("every 15 min") : qsTr("hourly chance")
                            pad: Theme.s4
                            NowCast { Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 60 }
                        }
                    }
                }

                // ═══ HOURLY ═══
                Late { place: 1; want: win.has && win.view === "hourly"; anchors.fill: parent; sourceComponent: Flickable {
                    id: hrFlick
                    visible: win.has && win.view === "hourly"
                    anchors.fill: parent
                    clip: true
                    contentWidth: width
                    contentHeight: hrCol.implicitHeight + Theme.s6
                    boundsBehavior: Flickable.StopAtBounds
                    readonly property var hh: win.hours.slice(0, 48)
                    ColumnLayout {
                        id: hrCol
                        width: hrFlick.width - Theme.s5
                        spacing: Theme.s5

                        AppStats {
                            model: {
                                var h = hrFlick.hh, hi = win.maxBy(h, "temp"), lo = win.minBy(h, "temp"),
                                    wp = win.maxBy(h, "pop"), ww = win.maxBy(h, "gust");
                                return [
                                    { label: qsTr("Warmest"), value: hi < 0 ? "" : win.n(h[hi].temp), unit: hi < 0 ? "" : win.unit + "  " + win.tFull(h[hi].t).replace(":00", "") },
                                    { label: qsTr("Coolest"), value: lo < 0 ? "" : win.n(h[lo].temp), unit: lo < 0 ? "" : win.unit + "  " + win.tFull(h[lo].t).replace(":00", "") },
                                    { label: qsTr("Best chance of rain"), value: wp < 0 || h[wp].pop === null ? "" : String(h[wp].pop), unit: wp < 0 ? "" : "%  " + win.tFull(h[wp].t).replace(":00", "") },
                                    { label: qsTr("Rain expected"), value: win.amt(win.sumPrecip(h)), unit: win.punit },
                                    { label: qsTr("Strongest gust"), value: ww < 0 ? "" : win.n(h[ww].gust), unit: win.wunit }
                                ];
                            }
                        }

                        Panel {
                            title: qsTr("Next 48 hours")
                            note: qsTr("line is the temperature, dashed is how it feels, bars are the chance of rain")
                            HourRead { h: hrFlick.hh[hourChart.at] || ({}); i: hourChart.at }
                            HourChart { id: hourChart; Layout.fillWidth: true; Layout.preferredHeight: 200; hh: hrFlick.hh; pick: win.hourPick; onPicked: function (i) { win.hourPick = i; } }
                        }

                        Panel {
                            id: tbl
                            title: qsTr("Hour by hour")
                            pad: Theme.s4
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                Repeater {
                                    model: [
                                        { t: qsTr("Time"), w: 64 }, { t: "", w: 24 }, { t: qsTr("Temp"), w: 44 }, { t: qsTr("Feels"), w: 54 },
                                        { t: qsTr("Rain"), w: 84 }, { t: qsTr("Amount"), w: 70 }, { t: qsTr("Wind"), w: 82 },
                                        { t: qsTr("Humid"), w: 56 }, { t: qsTr("UV"), w: 28 }
                                    ]
                                    AppCap {
                                        required property var modelData
                                        Layout.preferredWidth: modelData.w
                                        label: modelData.t
                                    }
                                }
                                Item { Layout.fillWidth: true }
                            }
                            Repeater {
                                model: hrFlick.hh
                                ColumnLayout {
                                    id: hrow
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    spacing: 0
                                    readonly property bool newDay: hrow.index === 0 || String(hrow.modelData.t).slice(8, 10) !== String(hrFlick.hh[hrow.index - 1].t).slice(8, 10)
                                    Rectangle {
                                        visible: hrow.newDay && hrow.index > 0
                                        Layout.fillWidth: true; Layout.preferredHeight: 1
                                        Layout.topMargin: Theme.s2; Layout.bottomMargin: Theme.s2
                                        color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                                    }
                                    Text {
                                        visible: hrow.newDay
                                        Layout.topMargin: Theme.s2
                                        text: Qt.formatDate(new Date(String(hrow.modelData.t).slice(0, 10) + "T12:00:00"), "dddd, MMM d")
                                        color: Theme.swaTextSoft
                                        font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.weight: Font.DemiBold
                                        renderType: Theme.textCrisp
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 26
                                        spacing: Theme.s3
                                        Text { Layout.preferredWidth: 64; text: hrow.index === 0 ? qsTr("Now") : win.tShort(hrow.modelData.t); color: Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                        Item { Layout.preferredWidth: 24; implicitHeight: 18
                                            SkyMark { anchors.centerIn: parent; kind: hrow.modelData.kind; day: hrow.modelData.day; size: 18; color: Theme.swaTextSoft } }
                                        Text { Layout.preferredWidth: 44; text: win.deg(hrow.modelData.temp); color: Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; font.weight: Font.Bold; renderType: Theme.textCrisp }
                                        Text { Layout.preferredWidth: 54; text: win.deg(hrow.modelData.feel); color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                        PopBar { Layout.preferredWidth: 84; pop: hrow.modelData.pop }
                                        Text { Layout.preferredWidth: 70; text: hrow.modelData.precip > 0 ? win.amt(hrow.modelData.precip) : "—"; color: hrow.modelData.precip > 0 ? Theme.swaWaterInk : Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                        Text { Layout.preferredWidth: 82; text: win.n(hrow.modelData.wind) + " " + (hrow.modelData.dir || ""); color: Theme.swaTextSoft; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                        Text { Layout.preferredWidth: 56; text: win.n(hrow.modelData.hum) + "%"; color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                        Text { Layout.preferredWidth: 28; text: hrow.modelData.uv > 0 ? win.n(hrow.modelData.uv) : "—"; color: hrow.modelData.uv >= 6 ? Theme.swaWarnMi : Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                        Item { Layout.fillWidth: true }
                                    }
                                }
                            }
                        }
                    }
                    ScrollRail { flick: hrFlick; visible: hrFlick.visible }
                } }

                // ═══ 10 DAYS ═══
                Late { place: 2; want: win.has && win.view === "days"; anchors.fill: parent; sourceComponent: Flickable {
                    id: dyFlick
                    visible: win.has && win.view === "days"
                    anchors.fill: parent
                    clip: true
                    contentWidth: width
                    contentHeight: dyCol.implicitHeight + Theme.s6
                    boundsBehavior: Flickable.StopAtBounds
                    ColumnLayout {
                        id: dyCol
                        width: dyFlick.width - Theme.s5
                        spacing: Theme.s5

                        AppStats {
                            model: {
                                var d = win.days, hi = win.maxBy(d, "hi"), lo = win.minBy(d, "lo"), wp = win.maxBy(d, "precip"), gu = win.maxBy(d, "gust");
                                var wet = 0, tot = win.sumPrecip(d);
                                for (var i = 0; i < d.length; i++) if (d[i].pop !== null && d[i].pop >= 40) wet++;
                                return [
                                    { label: qsTr("Warmest day"), value: hi < 0 ? "" : win.n(d[hi].hi), unit: win.unit },
                                    { label: qsTr("Coldest night"), value: lo < 0 ? "" : win.n(d[lo].lo), unit: win.unit },
                                    { label: qsTr("Wet days"), value: String(wet), unit: qsTr("of %1").arg(d.length) },
                                    { label: qsTr("Rain, all days"), value: win.amt(tot), unit: win.punit },
                                    { label: qsTr("Wettest day"), value: wp < 0 || !(d[wp].precip > 0) ? "" : win.dayShort(d[wp].date, wp) },
                                    { label: qsTr("Top gust"), value: gu < 0 ? "" : win.n(d[gu].gust), unit: win.wunit }
                                ];
                            }
                        }

                        Panel {
                            title: qsTr("Next %1 days").arg(win.days.length)
                            note: qsTr("bars share one temperature scale")
                            pad: Theme.s4
                            Repeater {
                                model: win.days
                                Item {
                                    id: dr
                                    required property var modelData
                                    required property int index
                                    Accessible.role: Accessible.Button
                                    Accessible.name: win.dayText(dr.modelData, dr.index)
                                    Accessible.onPressAction: win.selDay = dr.index
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 44
                                    readonly property bool sel: dr.index === win.selDay
                                    RoseFace {
                                        asRow: true; on: dr.sel; pressed: rfTap2.pressed; hot: drHov.hovered; rowLit: 0.4
                                        anchors.fill: parent
                                        radius: Theme.r1
                                        color: dr.sel ? Theme.soften(Theme.swaAccFill, 0.20) : (drHov.hovered ? Theme.soften(Theme.swaWashInk, Theme.aFaint) : "transparent")
                                        border.width: dr.sel ? 1 : 0
                                        border.color: Theme.soften(Theme.swaWeave, 0.7)     // copper weave: the chosen day's edge
                                    }
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: Theme.s4; anchors.rightMargin: Theme.s4
                                        spacing: Theme.s4
                                        ColumnLayout {
                                            Layout.preferredWidth: 92; Layout.fillWidth: !Theme.mxBleed      // the range bar gets the room, not the day's name
                                            spacing: 0
                                            Text { textFormat: Text.PlainText; text: win.dayName(dr.modelData.date, dr.index); color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; renderType: Theme.textCrisp; elide: Text.ElideRight; Layout.fillWidth: true }
                                            Text { text: win.dayDate(dr.modelData.date); color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
                                        }
                                        SkyMark { kind: dr.modelData.kind; day: true; size: 20; color: Theme.swaTextSoft }
                                        Text { Layout.preferredWidth: win.wide ? 118 : 0; visible: win.wide; textFormat: Text.PlainText; text: dr.modelData.text; color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp; elide: Text.ElideRight }
                                        PopBar { Layout.preferredWidth: 80; pop: dr.modelData.pop }
                                        Text {
                                            Layout.preferredWidth: 52
                                            text: dr.modelData.snow > 0 ? win.f1(dr.modelData.snow) + " " + (win.imperial ? "in" : "cm") : (dr.modelData.precip > 0 ? win.amt(dr.modelData.precip) + " " + win.punit : "")
                                            color: Theme.swaWaterInk; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                                        }
                                        Text { Layout.preferredWidth: 34; horizontalAlignment: Text.AlignRight; text: win.deg(dr.modelData.lo); color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                        RangeBar { Layout.fillWidth: true; lo: dr.modelData.lo; hi: dr.modelData.hi }
                                        Text { Layout.preferredWidth: 34; text: win.deg(dr.modelData.hi); color: Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; font.weight: Font.Bold; renderType: Theme.textCrisp }
                                    }
                                    TapHandler { id: rfTap2; onTapped: win.selDay = dr.index }
                                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: { win._menuTaken = true; win.dayMenu(dr.modelData, dr.index); } }
                                    HoverHandler { id: drHov; cursorShape: Qt.PointingHandCursor }
                                }
                            }
                        }

                        Panel {
                            title: win.dayName(win.dayPick.date || "", win.selDay) + (win.dayPick.date ? "  ·  " + win.dayDate(win.dayPick.date) : "")
                            note: win.dayPick.text || ""
                            AppStats {
                                model: [
                                    { label: qsTr("High"), value: win.n(win.dayPick.hi), unit: win.unit },
                                    { label: qsTr("Low"), value: win.n(win.dayPick.lo), unit: win.unit },
                                    { label: qsTr("Chance of rain"), value: win.n(win.dayPick.pop), unit: "%", meter: win.dayPick.pop === null || win.dayPick.pop === undefined ? -1 : win.dayPick.pop / 100 },
                                    { label: qsTr("Rain"), value: win.dayPick.precip > 0 ? win.amt(win.dayPick.precip) : "0", unit: win.punit },
                                    { label: qsTr("Snow"), value: win.dayPick.snow > 0 ? win.f1(win.dayPick.snow) : "", unit: win.imperial ? "in" : "cm" },
                                    { label: qsTr("Wind up to"), value: win.n(win.dayPick.wind), unit: win.wunit },
                                    { label: qsTr("Gusts up to"), value: win.n(win.dayPick.gust), unit: win.wunit },
                                    { label: qsTr("UV peak"), value: win.f1(win.dayPick.uv), level: win.dayPick.uv >= 8 ? 2 : win.dayPick.uv >= 6 ? 1 : 0 },
                                    { label: qsTr("Sunrise"), value: win.tFull(win.dayPick.sunrise) },
                                    { label: qsTr("Sunset"), value: win.tFull(win.dayPick.sunset) }
                                ]
                            }
                        }
                    }
                    ScrollRail { flick: dyFlick; visible: dyFlick.visible }
                } }

                // ═══ RAIN ═══
                Late { place: 3; want: win.has && win.view === "rain"; anchors.fill: parent; sourceComponent: Flickable {
                    id: rnFlick
                    visible: win.has && win.view === "rain"
                    anchors.fill: parent
                    clip: true
                    contentWidth: width
                    contentHeight: rnCol.implicitHeight + Theme.s6
                    boundsBehavior: Flickable.StopAtBounds
                    readonly property var hh: win.hours.slice(0, 48)
                    ColumnLayout {
                        id: rnCol
                        width: rnFlick.width - Theme.s5
                        spacing: Theme.s5

                        AppInst {
                            Layout.fillWidth: true
                            icon: "rain"
                            headline: win.rainWords().text
                            subtitle: win.rainWords().sub
                            status: win.rainWords().wet ? qsTr("Wet") : qsTr("Dry")
                            level: win.rainWords().wet ? 1 : 0
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s5
                            Panel {
                                id: radarPanel
                                Layout.preferredWidth: 420
                                Layout.maximumWidth: 420
                                Layout.fillWidth: false
                                Layout.alignment: Qt.AlignTop
                                title: qsTr("Radar")
                                note: win.radar.ok ? qsTr("NWS %1  ·  %2").arg(win.radar.station).arg(win.radar.offline ? qsTr("saved %1").arg(win.ageOf(win.radar.at)) : win.ageOf(win.radar.at)) : ""
                                Item {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Math.round(width * 550 / 600)
                                    Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.7); SwaPool {} anchors.fill: parent; color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.7); radius: Theme.r1 }
                                    AnimatedImage {
                                        id: rdImg
                                        anchors.fill: parent
                                        visible: win.radar.ok === true
                                        fillMode: Image.PreserveAspectFit
                                        cache: false
                                        smooth: true
                                        asynchronous: true
                                        playing: win.open && win.view === "rain" && win.radarLoop
                                        source: win.radar.ok === true ? "file://" + (win.radarLoop ? win.radar.loop : win.radar.still) + "#" + win.radarStamp : ""
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        width: parent.width - 2 * Theme.s6
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.WordWrap
                                        visible: win.radar.ok !== true
                                        text: win.radarBusy ? qsTr("Getting the radar…") : (win.radar.error || qsTr("Radar not loaded yet."))
                                        color: Theme.swaTextSoft
                                        font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                        renderType: Theme.textCrisp
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s4
                                    AppSeg {
                                        small: true
                                        options: [{ value: "loop", label: qsTr("Loop") }, { value: "still", label: qsTr("Latest") }]
                                        value: win.radarLoop ? "loop" : "still"
                                        onSelected: function (v) { win.radarLoop = v === "loop"; }
                                    }
                                    Dim { Layout.fillWidth: true; text: win.radar.ok && win.radar.offline ? qsTr("Offline: the last radar saved on this computer.") : qsTr("National Weather Service, the site nearest you. About the last hour.") }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.alignment: Qt.AlignTop
                                spacing: Theme.s5
                                Panel {
                                    title: qsTr("Next few hours")
                                    note: win.minutely.length >= 4 ? win.punit + " per quarter hour" : ""
                                    NowCast { Layout.fillWidth: true; Layout.preferredHeight: 110; tall: true }
                                }
                                Panel {
                                    Layout.fillHeight: true
                                    stretch: true
                                    title: qsTr("Chance and amount")
                                    note: Theme.mxBleed ? qsTr("bars · line") : qsTr("bars: chance, line: amount")     // the long note pushed the heading off the panel
                                    RainChart { Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 120; hh: rnFlick.hh }
                                }
                            }
                        }
                        AppStats {
                            minTileW: 140
                            model: {
                                var h = rnFlick.hh, d = win.days, wp = win.maxBy(h, "pop"), wh = win.maxBy(h, "precip"), i, wet = 0, snow = 0;
                                for (i = 0; i < d.length; i++) { if (d[i].pop !== null && d[i].pop >= 40) wet++; snow += Number(d[i].snow || 0); }
                                return [
                                    { label: qsTr("This hour"), value: h.length ? win.n(h[0].pop) : "", unit: "%", meter: h.length && h[0].pop !== null ? h[0].pop / 100 : -1 },
                                    { label: qsTr("Peak chance"), value: wp < 0 || h[wp].pop === null ? "" : String(h[wp].pop), unit: wp < 0 ? "" : "%  " + win.tFull(h[wp].t).replace(":00", "") },
                                    { label: qsTr("Heaviest hour"), value: wh < 0 || !(h[wh].precip > 0) ? "" : win.amt(h[wh].precip), unit: win.punit },
                                    { label: qsTr("Next 48 hours"), value: win.amt(win.sumPrecip(h)), unit: win.punit },
                                    { label: qsTr("Today"), value: win.today.precip === undefined ? "" : win.amt(win.today.precip), unit: win.punit },
                                    { label: qsTr("10 days"), value: win.amt(win.sumPrecip(d)), unit: win.punit },
                                    { label: qsTr("Wet days"), value: String(wet), unit: qsTr("of %1").arg(d.length) },
                                    { label: qsTr("Snow, 10 days"), value: snow > 0 ? win.f1(snow) : "", unit: win.imperial ? "in" : "cm" }
                                ];
                            }
                        }
                        Panel {
                            title: qsTr("Day by day")
                            note: qsTr("%1 of rain, snow marked").arg(win.punit)
                            DayBars { Layout.fillWidth: true; Layout.preferredHeight: 132 }
                        }
                    }
                    ScrollRail { flick: rnFlick; visible: rnFlick.visible }
                } }

                // ═══ DETAILS ═══
                Late { place: 4; want: win.has && win.view === "details"; anchors.fill: parent; sourceComponent: Flickable {
                    id: dtFlick
                    visible: win.has && win.view === "details"
                    anchors.fill: parent
                    clip: true
                    contentWidth: width
                    contentHeight: dtCol.implicitHeight + Theme.s6
                    boundsBehavior: Flickable.StopAtBounds
                    readonly property var hh: win.hours.slice(0, 48)
                    ColumnLayout {
                        id: dtCol
                        width: dtFlick.width - Theme.s5
                        spacing: Theme.s5

                        GridLayout {
                            Layout.fillWidth: true
                            columns: win.wide ? 2 : 1
                            columnSpacing: Theme.s5
                            rowSpacing: Theme.s5

                            Panel {
                                title: qsTr("Wind")
                                note: win.windWord(win.now.wind)
                                Layout.alignment: Qt.AlignTop
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s6
                                    Compass { Layout.preferredWidth: 104; Layout.preferredHeight: 104; deg: win.now.deg === undefined ? null : win.now.deg }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.s2
                                        Row {
                                            spacing: Theme.s2
                                            SetNum { family: Theme.fUi; weight: Theme.swaHeroW(Font.DemiBold); text: win.n(win.now.wind); size: Theme.instTHero * 0.7 }
                                            Text { y: Theme.s3; text: win.wunit; color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                        }
                                        Dim { text: win.now.deg === null || win.now.deg === undefined ? "" : qsTr("From the %1, %2°").arg(WM.compass(win.now.deg)).arg(win.n(win.now.deg)) }
                                        Dim { text: qsTr("Gusts to %1 %2").arg(win.n(win.now.gust)).arg(win.wunit) }
                                    }
                                }
                                Spark { Layout.fillWidth: true; Layout.preferredHeight: 36; values: dtFlick.hh.map(function (r) { return r.wind; }); line: Theme.swaAccInk }
                                Dim { text: qsTr("Next 48 hours") }
                            }
                            Panel {
                                title: qsTr("Feels like")
                                note: win.today.hi === undefined ? "" : qsTr("today %1 to %2").arg(win.deg(win.today.lo)).arg(win.deg(win.today.hi))
                                Layout.alignment: Qt.AlignTop
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s6
                                    Row {
                                        spacing: Theme.s2
                                        SetNum { family: Theme.fUi; weight: Theme.swaHeroW(Font.DemiBold); text: win.n(win.now.feel); size: Theme.instTHero * 0.7 }
                                        Text { y: Theme.s3; text: win.unit; color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.s1
                                        Say { text: qsTr("The thermometer says %1").arg(win.deg(win.now.temp)) }
                                        Dim { text: win.feelsWords() }
                                    }
                                }
                                FeelBar { Layout.fillWidth: true; Layout.preferredHeight: 26 }
                                Spark { Layout.fillWidth: true; Layout.preferredHeight: 36; values: dtFlick.hh.map(function (r) { return r.feel; }); line: Theme.swaWeaveGlow }
                                Dim { text: qsTr("How it will feel, next 48 hours.") }
                            }
                            Panel {
                                title: qsTr("Pressure")
                                note: win.pressTrend()
                                Layout.alignment: Qt.AlignTop
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s6
                                    Dial {
                                        Layout.preferredWidth: 104; Layout.preferredHeight: 84
                                        frac: WM.pressFrac(win.now.press, win.imperial)
                                        low: qsTr("Low"); high: qsTr("High")
                                        lean: win.press3h ? win.press3h.i - 2 : 0
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.s1
                                        Row {
                                            spacing: Theme.s2
                                            SetNum { family: Theme.fUi; weight: Theme.swaHeroW(Font.DemiBold); text: win.now.press === null || win.now.press === undefined ? "—" : String(win.now.press); size: Theme.instTHero * 0.7 }
                                            Text { y: Theme.s3; text: win.pressunit; color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                        }
                                        Dim { text: win.pressWords() }
                                    }
                                }
                                Spark { Layout.fillWidth: true; Layout.preferredHeight: 36; values: dtFlick.hh.map(function (r) { return r.press; }); line: Theme.swaAccInk }
                                Dim { text: qsTr("Next 48 hours") }
                            }
                            Panel {
                                title: qsTr("Humidity and dew point")
                                note: win.dewWord(win.now.dew)
                                Layout.alignment: Qt.AlignTop
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s6
                                    Dial {
                                        Layout.preferredWidth: 104; Layout.preferredHeight: 84
                                        frac: win.now.hum === null || win.now.hum === undefined ? null : win.now.hum / 100
                                        low: qsTr("Dry"); high: qsTr("Damp")
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.s1
                                        Row {
                                            spacing: Theme.s2
                                            SetNum { family: Theme.fUi; weight: Theme.swaHeroW(Font.DemiBold); text: win.n(win.now.hum); size: Theme.instTHero * 0.7 }
                                            Text { y: Theme.s3; text: "%"; color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                        }
                                        Dim { text: qsTr("Dew point %1").arg(win.deg(win.now.dew)) }
                                    }
                                }
                                Spark { Layout.fillWidth: true; Layout.preferredHeight: 36; values: dtFlick.hh.map(function (r) { return r.hum; }); line: Theme.swaWaterFill }
                                Dim { text: qsTr("Humidity, next 48 hours. Dew point above %1 feels sticky.").arg(win.imperial ? "60°" : "16°") }
                            }
                            Panel {
                                title: qsTr("UV index")
                                note: win.uvWord(win.now.uv)
                                Layout.alignment: Qt.AlignTop
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s6
                                    Dial {
                                        Layout.preferredWidth: 104; Layout.preferredHeight: 84
                                        frac: { var b = WM.uvBand(win.now.uv); return b ? b.frac : null; }
                                        mark: { var b = WM.uvBand(win.today.uv); return b ? b.frac : -1; }
                                        low: "0"; high: "11+"
                                        hot: Number(win.now.uv) >= 8
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.s1
                                        SetNum { family: Theme.fUi; weight: Theme.swaHeroW(Font.DemiBold); text: win.f1(win.now.uv); size: Theme.instTHero * 0.7 }
                                        Dim { text: qsTr("Peaks at %1 today").arg(win.f1(win.today.uv)) }
                                    }
                                }
                                UvScale { Layout.fillWidth: true; Layout.preferredHeight: 26; uv: Number(win.now.uv || 0) }
                                Spark { Layout.fillWidth: true; Layout.preferredHeight: 36; values: dtFlick.hh.slice(0, 24).map(function (r) { return r.uv; }); line: Theme.mxBleed ? Theme.mbW : Theme.swaWarnMi }
                                Dim { text: qsTr("Next 24 hours. From 3 on, sunscreen; from 8, shade at midday.") }
                            }
                            Panel {
                                title: qsTr("Visibility and cloud")
                                note: win.visWord(win.now.vis)
                                Layout.alignment: Qt.AlignTop
                                Row {
                                    spacing: Theme.s6
                                    Row {
                                        spacing: Theme.s2
                                        SetNum { family: Theme.fUi; weight: Theme.swaHeroW(Font.DemiBold); text: win.f1(win.now.vis); size: Theme.instTHero * 0.7 }
                                        Text { y: Theme.s3; text: win.vunit; color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                    }
                                    Row {
                                        spacing: Theme.s2
                                        SetNum { family: Theme.fUi; weight: Theme.swaHeroW(Font.DemiBold); text: win.n(win.now.cloud); size: Theme.instTHero * 0.7 }
                                        Text { y: Theme.s3; text: qsTr("%  cloud, %1").arg(win.cloudWord(win.now.cloud)); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                                    }
                                }
                                FillBar { Layout.fillWidth: true; Layout.preferredHeight: 14; frac: WM.visFrac(win.now.vis, win.imperial) }
                                Dim { text: win.imperial ? qsTr("How far you can see, of 10 miles.") : qsTr("How far you can see, of 16 km.") }
                                Spark { Layout.fillWidth: true; Layout.preferredHeight: 36; values: dtFlick.hh.map(function (r) { return r.cloud; }); line: Theme.swaTextSoft }
                                Dim { text: qsTr("Cloud cover, next 48 hours.") }
                            }
                            Panel {
                                title: qsTr("Sun and moon")
                                note: win.moon().name
                                Layout.alignment: Qt.AlignTop
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s6
                                    MoonDisc { Layout.preferredWidth: 56; Layout.preferredHeight: 56 }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.s1
                                        Say { text: qsTr("Sunrise %1  ·  sunset %2").arg(win.tFull(win.today.sunrise)).arg(win.tFull(win.today.sunset)) }
                                        Dim {
                                            text: {
                                                var a = win.days.length > 1 ? Number(win.days[1].daylight) - Number(win.today.daylight) : 0;
                                                var s = Math.round(Math.abs(a));
                                                var t = Math.floor(s / 60) + " min " + (s % 60) + " s";
                                                return win.days.length > 1 ? (a >= 0 ? qsTr("Tomorrow is %1 longer.").arg(t) : qsTr("Tomorrow is %1 shorter.").arg(t)) : "";
                                            }
                                        }
                                        Dim { text: qsTr("Moon %1% lit  ·  %2").arg(win.moon().lit).arg(win.nextMoonText) }
                                    }
                                }
                                SunArc { Layout.fillWidth: true; Layout.preferredHeight: 96 }
                            }
                        }
                        Dim { text: win.status }
                    }
                    ScrollRail { flick: dtFlick; visible: dtFlick.visible }
                } }
            }
        }
    }

    // ── charts ────────────────────────────────────────────────────

    // The arc of the day, or of the night. By day the sun travels from sunrise to sunset; after dark the same arc runs from
    // sunset to the next sunrise and the moon, in its own phase, travels it. (It shows how far the night has gone. It is not
    // where the moon stands in the sky: the forecast has no moonrise.)
    component SunArc: Canvas {
        id: sa
        readonly property var st: win.sunNow
        readonly property real moonP: win.moonNow.p
        onStChanged: requestPaint()
        onMoonPChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Accessible.role: Accessible.Graphic
        Accessible.name: !sa.st ? "" : (sa.st.up ? qsTr("Sun") : qsTr("Moon")) + ", " + win.sunWords
        Connections { target: Theme; function onLookMagmaChanged() { sa.requestPaint(); } }
        property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var st = sa.st;
            if (!st) return;
            var w = width, h = height, base = h - 18, pad = 12, top = 12, bl = Theme.mxBleed, steps = 60, i;
            ctx.strokeStyle = Theme.soften(Theme.swaTextValue, 0.28);
            ctx.lineWidth = 1;
            ctx.beginPath(); ctx.moveTo(0, base); ctx.lineTo(w, base); ctx.stroke();
            function px(k) { return pad + (w - 2 * pad) * k; }
            function py(k) { return base - Math.sin(Math.PI * k) * (base - top); }
            // weather-light-1213 (black look): the path is light. The part travelled is a full white stroke, the part to come a
            // dotted white one that can be SEEN (the wash ink it used is black on black here). By night both are quieter.
            // the light under the path: what is left of the day, lying on the horizon
            ctx.beginPath(); ctx.moveTo(px(0), base);
            for (i = 0; i <= steps && i / steps <= st.k; i++) ctx.lineTo(px(i / steps), py(i / steps));
            ctx.lineTo(px(st.k), py(st.k)); ctx.lineTo(px(st.k), base); ctx.closePath();
            var g = ctx.createLinearGradient(0, top, 0, base);
            g.addColorStop(0, Theme.soften(bl ? Theme.mbW : Theme.swaWarnMi, st.up ? 0.16 : 0.08));
            g.addColorStop(1, Theme.soften(bl ? Theme.mbW : Theme.swaWarnMi, 0.0));
            ctx.fillStyle = g; ctx.fill();
            ctx.beginPath(); ctx.moveTo(px(0), py(0));
            for (i = 1; i <= steps && i / steps <= st.k; i++) ctx.lineTo(px(i / steps), py(i / steps));
            ctx.lineTo(px(st.k), py(st.k));
            ctx.strokeStyle = bl ? Theme.mbA(st.up ? 0.92 : 0.60) : Theme.swaWarnMi; ctx.lineWidth = 2; ctx.stroke();
            ctx.beginPath();
            for (i = 0; i <= steps; i++) { if (i === 0) ctx.moveTo(px(0), py(0)); else ctx.lineTo(px(i / steps), py(i / steps)); }
            ctx.strokeStyle = bl ? Theme.mbA(0.34) : Theme.soften(Theme.swaWashInk, 0.22); ctx.lineWidth = 1; ctx.setLineDash([2, 3]); ctx.stroke(); ctx.setLineDash([]);
            var x = px(st.k), y = py(st.k);
            if (st.up) {
                ctx.beginPath(); ctx.arc(x, y, 9, 0, Math.PI * 2); ctx.strokeStyle = Theme.soften(bl ? Theme.mbW : Theme.swaWarnMi, 0.28); ctx.lineWidth = 1; ctx.stroke();
                ctx.beginPath(); ctx.arc(x, y, 5, 0, Math.PI * 2); ctx.fillStyle = bl ? Theme.mbW : Theme.swaWarnMi; ctx.fill();
            } else {
                ctx.beginPath(); ctx.arc(x, y, 9, 0, Math.PI * 2); ctx.fillStyle = Theme.swaVoid; ctx.fill();      // the path stops at its edge
                win.drawMoon(ctx, x, y, 8, sa.moonP);
            }
            ctx.fillStyle = Theme.swaTextSoft;
            ctx.font = Theme.tCaption + "px \"" + Theme.swaNum + "\"";
            var rise = "↑ " + win.tFull(win.today.sunrise), set = "↓ " + win.tFull(win.today.sunset);
            var late = !st.up && win.mins(win.cityNow) > win.mins(win.today.sunset);         // tonight ends at TOMORROW's sunrise
            if (late && win.days.length > 1) rise = "↑ " + win.tFull(win.days[1].sunrise);
            ctx.textAlign = "left"; ctx.fillText(st.up ? rise : set, 2, h - 3);
            ctx.textAlign = "right"; ctx.fillText(st.up ? set : rise, w - 2, h - 3);
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: sa.height - 18 - Theme.s4 - height
            visible: sa.st !== null
            textFormat: Text.PlainText
            text: !sa.st ? "" : sa.st.up ? (win.today.daylight ? qsTr("%1 of daylight").arg(win.span(Math.round(win.today.daylight / 60))) : "")
                                         : qsTr("%1, %2% lit").arg(win.moon().name).arg(win.moon().lit)
            color: Theme.swaTextLabel
            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
            renderType: Theme.textCrisp
        }
    }

    // 15-minute rain as bars (or hourly chance when the service has no short-range rain for the place)
    component NowCast: Item {
        id: nc
        property bool tall: false
        readonly property bool quarter: win.minutely.length >= 4
        readonly property var rows: nc.quarter ? win.minutely : win.hours.slice(0, 12)
        readonly property real peak: {
            var m = nc.quarter ? win.wetMin * 4 : 100;
            for (var i = 0; i < nc.rows.length; i++) {
                var v = nc.quarter ? Number(nc.rows[i].v || 0) : Number(nc.rows[i].pop || 0);
                if (v > m) m = v;
            }
            return m;
        }
        Row {
            anchors.left: parent.left; anchors.right: parent.right
            anchors.top: parent.top; anchors.bottom: lab.top
            anchors.bottomMargin: Theme.s2
            spacing: 2
            Repeater {
                model: nc.rows
                Item {
                    id: bar
                    required property var modelData
                    required property int index
                    width: (parent.width - (nc.rows.length - 1) * 2) / Math.max(1, nc.rows.length)
                    height: parent.height
                    readonly property real v: nc.quarter ? Number(bar.modelData.v || 0) : Number(bar.modelData.pop || 0)
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width; height: 3; radius: 1
                        color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Math.max(bar.v > 0 ? 3 : 0, parent.height * bar.v / nc.peak)
                        radius: 2
                        color: nc.quarter ? Theme.soften(Theme.swaWaterFill, 0.92) : Theme.soften(Theme.swaWaterFill, 0.25 + 0.65 * bar.v / 100)
                    }
                }
            }
        }
        Item {
            id: lab
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: 14
            Text {
                anchors.left: parent.left
                text: qsTr("now")
                color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: nc.quarter ? qsTr("+%1 h").arg(Math.round(nc.rows.length / 8 * 10) / 10) : win.tShort((nc.rows[Math.floor(nc.rows.length / 2)] || {}).t || "")
                color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
            }
            Text {
                anchors.right: parent.right
                text: nc.quarter ? qsTr("+%1 h").arg(Math.round(nc.rows.length / 4 * 10) / 10) : win.tShort((nc.rows[nc.rows.length - 1] || {}).t || "")
                color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
            }
        }
    }

    // one line through the hours of the strip: temperature, with the chance of rain rising from the foot
    component HourLine: Canvas {
        id: hl
        property var hh: []
        property real step: 66                // px from one hour's cell to the next
        property int active: 0
        signal pointed(int i)                 // the hour under the pointer, -1 when it leaves
        onHhChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()
        readonly property var ys: {           // where the line passes under each cell
            var v = [], lo = 1e9, hi = -1e9, i;
            for (i = 0; i < hl.hh.length; i++) { var t = hl.hh[i].temp; if (t !== null && t !== undefined) { lo = Math.min(lo, t); hi = Math.max(hi, t); } }
            if (hi - lo < 4) { hi += 2; lo -= 2; }                   // a flat day stays a flat line
            for (i = 0; i < hl.hh.length; i++) v.push(hl.hh[i].temp === null || hl.hh[i].temp === undefined ? -1 : 6 + (hl.height - 14) * (1 - (hl.hh[i].temp - lo) / (hi - lo)));
            return v;
        }
        function cx(i) { return 30 + i * hl.step; }
        onPaint: {
            var ctx = getContext("2d"), pts = [], i;
            ctx.reset();
            for (i = 0; i < hl.ys.length; i++) if (hl.ys[i] >= 0) pts.push({ x: hl.cx(i), y: hl.ys[i] });
            for (i = 0; i < hl.hh.length; i++) {
                var p = Number(hl.hh[i].pop || 0);
                if (p < 5) continue;
                var bh = (height - 4) * p / 100, g = ctx.createLinearGradient(0, height, 0, height - bh);
                g.addColorStop(0, Theme.soften(Theme.swaWaterInk, 0.03)); g.addColorStop(1, Theme.soften(Theme.swaWaterInk, 0.26));
                ctx.fillStyle = g; ctx.fillRect(hl.cx(i) - 14, height - bh, 28, bh);
            }
            if (pts.length < 2) return;
            win.traceSmooth(ctx, pts);
            ctx.strokeStyle = Theme.swaWeaveGlow; ctx.lineWidth = 2; ctx.stroke();
        }
        Rectangle {
            visible: hl.ys.length > hl.active && hl.ys[hl.active] >= 0
            x: hl.cx(hl.active) - 4; y: (visible ? hl.ys[hl.active] : 0) - 4
            width: 8; height: 8; radius: 4
            color: Theme.swaWeaveGlow
            Behavior on x { NumberAnimation { duration: Theme.durHover } }
            Behavior on y { NumberAnimation { duration: Theme.durHover } }
        }
        HoverHandler {
            onPointChanged: if (hovered) hl.pointed(Math.max(0, Math.min(hl.hh.length - 1, Math.floor(point.position.x / hl.step))))
            onHoveredChanged: if (!hovered) hl.pointed(-1)
        }
    }
    // a smooth line through evenly spaced points that never leaves the forecast's own highs and lows
    function traceSmooth(ctx, pts) {
        var legs = WM.smooth(pts);
        ctx.beginPath(); ctx.moveTo(pts[0].x, pts[0].y);
        for (var i = 0; i < legs.length; i++) ctx.bezierCurveTo(legs[i].x1, legs[i].y1, legs[i].x2, legs[i].y2, legs[i].x, legs[i].y);
        ctx.lineJoin = "round"; ctx.lineCap = "round";
    }

    // one hour read out in full, over the 48-hour curve
    component HourRead: RowLayout {
        id: hrd
        property var h: ({})
        property int i: 0
        Layout.fillWidth: true
        spacing: Theme.s5
        SkyMark { kind: hrd.h.kind; day: hrd.h.day; size: 20; color: Theme.swaTextValue }
        Text {
            Layout.preferredWidth: 108
            textFormat: Text.PlainText
            text: hrd.i === 0 ? qsTr("Now") : Qt.formatDate(new Date(String(hrd.h.t || "").slice(0, 10) + "T12:00:00"), "ddd") + " " + win.tShort(hrd.h.t)
            color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; renderType: Theme.textCrisp; elide: Text.ElideRight
        }
        Repeater {
            model: [
                { k: qsTr("Temp"), v: win.deg(hrd.h.temp) },
                { k: qsTr("Feels"), v: win.deg(hrd.h.feel) },
                { k: qsTr("Rain"), v: win.n(hrd.h.pop) + "%" + (Number(hrd.h.precip) > 0 ? ", " + win.amt(hrd.h.precip) + " " + win.punit : "") },
                { k: qsTr("Wind"), v: WM.windText(hrd.h.wind, win.wunit, hrd.h.deg) || "—" },
                { k: qsTr("Humid"), v: win.n(hrd.h.hum) + "%" }
            ]
            Row {
                id: hrc
                required property var modelData
                spacing: Theme.s2
                Text { text: hrc.modelData.k; color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp; anchors.baseline: hrv.baseline }
                Text { id: hrv; text: hrc.modelData.v; color: Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
            }
        }
        Item { Layout.fillWidth: true }
    }

    // 48 hours: chance bars at the foot, feels-like dashed, temperature line over them. The pointer reads out any hour;
    // a click, or the Left and Right keys, keeps one
    component HourChart: Canvas {
        id: hch
        property var hh: []
        property int pick: 0
        property int over: -1
        readonly property int at: Math.max(0, Math.min(hch.hh.length - 1, hch.over >= 0 ? hch.over : hch.pick))
        signal picked(int i)
        // the chart's own frame and scale, shared by the painting and the marker
        readonly property real fL: 34
        readonly property real fT: 8
        readonly property real fW: hch.width - 34 - 6
        readonly property real fH: hch.height - 8 - 20
        readonly property var lim: {
            var lo = 1e9, hi = -1e9;
            for (var i = 0; i < hch.hh.length; i++)
                [hch.hh[i].temp, hch.hh[i].feel].forEach(function (v) { if (v !== null && v !== undefined) { lo = Math.min(lo, v); hi = Math.max(hi, v); } });
            return lo > hi ? null : { lo: Math.floor(lo / 5) * 5 - 2, hi: Math.ceil(hi / 5) * 5 + 2 };
        }
        function xOf(k) { return hch.fL + hch.fW * k / Math.max(1, hch.hh.length - 1); }
        function yOf(v) { return hch.lim ? hch.fT + hch.fH * (1 - (v - hch.lim.lo) / (hch.lim.hi - hch.lim.lo)) : 0; }
        function hourAt(x) { return Math.max(0, Math.min(hch.hh.length - 1, Math.round((x - hch.fL) / hch.fW * (hch.hh.length - 1)))); }
        Rectangle {
            visible: hch.lim !== null && hch.hh.length > 1
            x: hch.xOf(hch.at); y: hch.fT; width: 1; height: hch.fH
            color: Theme.soften(Theme.swaTextValue, 0.45)
        }
        Rectangle {
            readonly property var t: hch.hh.length > hch.at && hch.at >= 0 ? hch.hh[hch.at].temp : null
            visible: hch.lim !== null && t !== null && t !== undefined
            x: hch.xOf(hch.at) - 4; y: (visible ? hch.yOf(t) : 0) - 4
            width: 9; height: 9; radius: 4.5
            color: Theme.swaWeaveGlow
        }
        HoverHandler {
            cursorShape: Qt.PointingHandCursor
            onPointChanged: if (hovered) hch.over = hch.hourAt(point.position.x)
            onHoveredChanged: if (!hovered) hch.over = -1
        }
        TapHandler { onTapped: function (ev) { hch.picked(hch.hourAt(ev.position.x)); } }
        onHhChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Connections { target: Theme; function onLookMagmaChanged() { hch.requestPaint(); } }
        property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var h = hch.hh, n = h.length;
            if (n < 2 || !hch.lim) return;
            var L = hch.fL, T = hch.fT, w = hch.fW, ht = hch.fH, lo = hch.lim.lo, hi = hch.lim.hi, i;
            function X(k) { return hch.xOf(k); }
            function Y(v) { return hch.yOf(v); }
            ctx.font = Theme.tCaption + "px \"" + Theme.swaNum + "\"";
            ctx.lineWidth = 1;
            // grid + y labels
            var step = (hi - lo) > 30 ? 10 : 5;
            for (var g = Math.ceil(lo / step) * step; g <= hi; g += step) {
                ctx.strokeStyle = Theme.soften(Theme.swaWashInk, 0.10);
                ctx.beginPath(); ctx.moveTo(L, Y(g)); ctx.lineTo(L + w, Y(g)); ctx.stroke();
                ctx.fillStyle = Theme.swaTextLabel; ctx.textAlign = "right";
                ctx.fillText(g + "°", L - 6, Y(g) + 4);
            }
            // chance of rain: bars from the floor, a third of the height at 100 %
            var bw = Math.max(2, w / n - 2);
            for (i = 0; i < n; i++) {
                var p = Number(h[i].pop || 0);
                if (p <= 0) continue;
                ctx.fillStyle = Theme.soften(Theme.swaWaterFill, 0.18 + 0.5 * p / 100);
                var bh = ht * 0.34 * p / 100;
                if (Theme.mxBleed) { var gf = ctx.createLinearGradient(0, T + ht, 0, T + ht - bh); gf.addColorStop(0, "rgba(255,255,255,0.08)"); gf.addColorStop(0.55, "rgba(255,255,255,0.40)"); gf.addColorStop(1, "#FFFFFF"); ctx.fillStyle = gf; }
                ctx.fillRect(X(i) - bw / 2, T + ht - bh, bw, bh);
            }
            // night bands are marked by the x labels: a tick at every day change, a label every 6 h
            ctx.textAlign = "center";
            for (i = 0; i < n; i++) {
                var hr = Number(String(h[i].t).substr(11, 2));
                if (hr === 0) {
                    ctx.strokeStyle = Theme.soften(Theme.swaTextValue, 0.25);
                    ctx.beginPath(); ctx.moveTo(X(i), T); ctx.lineTo(X(i), T + ht); ctx.stroke();
                }
                if (hr % 6 === 0) {
                    ctx.fillStyle = Theme.swaTextLabel;
                    ctx.fillText(win.tShort(h[i].t).replace(" ", ""), X(i), height - 5);
                }
            }
            function line(key, color, dash, wd) {
                var pts = [];
                for (var j = 0; j < n; j++) {
                    var v = h[j][key];
                    if (v !== null && v !== undefined) pts.push({ x: X(j), y: Y(v) });
                }
                if (pts.length < 2) return;
                win.traceSmooth(ctx, pts);
                ctx.strokeStyle = color; ctx.lineWidth = wd;
                ctx.setLineDash(dash); ctx.stroke(); ctx.setLineDash([]);
            }
            line("feel", Theme.soften(Theme.swaTextValue, 0.55), [4, 3], 1);
            line("temp", Theme.swaWeaveGlow, [], 2);          // copper weave: temperature is the heat line
        }
    }

    // 48-hour chance (bars) and amount (line)
    component RainChart: Canvas {
        id: rch
        property var hh: []
        onHhChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Connections { target: Theme; function onLookMagmaChanged() { rch.requestPaint(); } }
        property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var h = rch.hh, n = h.length;
            if (n < 2) return;
            var L = 34, R = 6, T = 8, B = 20, w = width - L - R, ht = height - T - B, i;
            function X(k) { return L + w * k / (n - 1); }
            ctx.font = Theme.tCaption + "px \"" + Theme.swaNum + "\"";
            [0, 50, 100].forEach(function (g) {
                var y = T + ht * (1 - g / 100);
                ctx.strokeStyle = Theme.soften(Theme.swaWashInk, 0.10); ctx.lineWidth = 1;
                ctx.beginPath(); ctx.moveTo(L, y); ctx.lineTo(L + w, y); ctx.stroke();
                ctx.fillStyle = Theme.swaTextLabel; ctx.textAlign = "right"; ctx.fillText(g + "%", L - 6, y + 4);
            });
            var bw = Math.max(2, w / n - 2);
            for (i = 0; i < n; i++) {
                var p = Number(h[i].pop || 0);
                ctx.fillStyle = Theme.soften(Theme.swaWaterFill, 0.20 + 0.65 * p / 100);
                var bh = ht * p / 100;
                if (Theme.mxBleed) { var gf = ctx.createLinearGradient(0, T + ht, 0, T + ht - bh); gf.addColorStop(0, "rgba(255,255,255,0.08)"); gf.addColorStop(0.55, "rgba(255,255,255,0.40)"); gf.addColorStop(1, "#FFFFFF"); ctx.fillStyle = gf; }
                ctx.fillRect(X(i) - bw / 2, T + ht - bh, bw, bh);
            }
            var peak = win.imperial ? 0.1 : 2;
            for (i = 0; i < n; i++) peak = Math.max(peak, Number(h[i].precip || 0));
            ctx.beginPath();
            for (i = 0; i < n; i++) {
                var y2 = T + ht * (1 - Number(h[i].precip || 0) / peak);
                if (i === 0) ctx.moveTo(X(i), y2); else ctx.lineTo(X(i), y2);
            }
            ctx.strokeStyle = Theme.swaTextValue; ctx.lineWidth = 1.5; ctx.stroke();
            ctx.fillStyle = Theme.swaTextLabel; ctx.textAlign = "right";
            ctx.fillText(win.amt(peak) + " " + win.punit + "/h", L + w - 4, T + 10);
            ctx.textAlign = "center";
            for (i = 0; i < n; i++) {
                var hr = Number(String(h[i].t).substr(11, 2));
                if (hr % 6 === 0) { ctx.fillStyle = Theme.swaTextLabel; ctx.fillText(win.tShort(h[i].t).replace(" ", ""), X(i), height - 5); }
            }
        }
    }

    // ten daily totals, snow marked
    component DayBars: Item {
        id: db
        readonly property real peak: {
            var m = win.imperial ? 0.25 : 5;
            for (var i = 0; i < win.days.length; i++) m = Math.max(m, Number(win.days[i].precip || 0));
            return m;
        }
        Row {
            anchors.fill: parent
            spacing: Theme.s3
            Repeater {
                model: win.days
                Item {
                    id: col
                    required property var modelData
                    required property int index
                    width: (parent.width - (win.days.length - 1) * Theme.s3) / Math.max(1, win.days.length)
                    height: parent.height
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: Theme.s2
                        Text {
                            Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter
                            text: col.modelData.precip > 0 ? win.amt(col.modelData.precip) : "—"
                            color: col.modelData.precip > 0 ? Theme.swaTextValue : Theme.swaTextLabel
                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                        }
                        Item {
                            Layout.fillWidth: true; Layout.fillHeight: true
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                width: Math.min(28, parent.width)
                                height: Math.max(col.modelData.precip > 0 ? 3 : 0, parent.height * Number(col.modelData.precip || 0) / db.peak)
                                radius: 3
                                color: col.modelData.snow > 0 ? Theme.swaPaleInk : Theme.soften(Theme.swaWaterFill, 0.9)
                                opacity: col.index === 0 ? 1 : 0.8
                            }
                        }
                        Text {
                            Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter
                            text: win.dayShort(col.modelData.date, col.index)
                            color: col.index === 0 ? Theme.swaTextValue : Theme.swaTextSoft
                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                        }
                    }
                }
            }
        }
    }

    // a wind compass: N at the top, the arrow points the way the wind blows. The dial is painted once; the needle turns.
    component Compass: Canvas {
        id: cp
        property var deg: null
        readonly property bool known: cp.deg !== null && cp.deg !== undefined
        onDegChanged: requestPaint()
        onWidthChanged: requestPaint()
        Accessible.role: Accessible.Graphic
        Accessible.name: cp.known ? qsTr("Wind from the %1").arg(WM.compass(cp.deg)) : ""
        Connections { target: Theme; function onLookMagmaChanged() { cp.requestPaint(); needle.requestPaint(); } }
        property bool lookRose: Theme.rose; onLookRoseChanged: { requestPaint(); needle.requestPaint(); }     // the Settings switch flips it live
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var c = width / 2, r = c - 4;
            ctx.strokeStyle = Theme.soften(Theme.swaTextValue, 0.28); ctx.lineWidth = 1;
            ctx.beginPath(); ctx.arc(c, c, r, 0, Math.PI * 2); ctx.stroke();
            for (var i = 0; i < 72; i++) {
                var a = i * Math.PI / 36, l = i % 18 === 0 ? 7 : i % 9 === 0 ? 5 : 2;
                ctx.strokeStyle = Theme.soften(Theme.swaTextValue, i % 9 === 0 ? 0.60 : 0.24);
                ctx.beginPath();
                ctx.moveTo(c + Math.sin(a) * (r - l), c - Math.cos(a) * (r - l));
                ctx.lineTo(c + Math.sin(a) * r, c - Math.cos(a) * r);
                ctx.stroke();
            }
            if (cp.known) {                                         // where it comes from: a lit stretch of the rim
                var f = (Number(cp.deg) - 90) * Math.PI / 180;
                ctx.beginPath(); ctx.arc(c, c, r, f - 0.20, f + 0.20);
                ctx.strokeStyle = Theme.swaAccInk; ctx.lineWidth = 3; ctx.stroke();
            }
            ctx.fillStyle = Theme.swaTextSoft; ctx.font = Theme.tCaption + "px \"" + Theme.swaNum + "\""; ctx.textAlign = "center";
            ctx.fillText(qsTr("N"), c, 22); ctx.fillText(qsTr("S"), c, width - 14);
            ctx.fillText(qsTr("E"), width - 17, c + 4); ctx.fillText(qsTr("W"), 17, c + 4);
        }
        Canvas {
            id: needle
            anchors.fill: parent
            visible: cp.known
            rotation: cp.known ? Number(cp.deg) + 180 : 0           // wind is reported as where it comes FROM
            Behavior on rotation { RotationAnimation { direction: RotationAnimation.Shortest; duration: Theme.durSettle; easing.type: Easing.OutCubic } }
            onWidthChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d"), c = width / 2, r = c - 26;
                ctx.reset();
                ctx.strokeStyle = Theme.swaAccInk; ctx.lineWidth = 2; ctx.lineCap = "round";
                ctx.beginPath(); ctx.moveTo(c, c + r); ctx.lineTo(c, c - r + 6); ctx.stroke();
                ctx.fillStyle = Theme.swaAccInk;
                ctx.beginPath(); ctx.moveTo(c, c - r - 2); ctx.lineTo(c - 5, c - r + 9); ctx.lineTo(c, c - r + 6); ctx.lineTo(c + 5, c - r + 9); ctx.closePath(); ctx.fill();
                ctx.beginPath(); ctx.arc(c, c, 3, 0, Math.PI * 2); ctx.fill();
            }
        }
    }

    // a round gauge open at the foot: how far along its range a reading stands
    component Dial: Item {
        id: dl
        property var frac: null                // 0..1, or null when there is no reading
        property real mark: -1                 // a second place on the ring (today's peak)
        property string low: ""
        property string high: ""
        property bool hot: false
        property int lean: 0                   // -2..2: which way it is heading, as an arrow in the middle
        property real shown: 0
        readonly property color ink: dl.hot ? Theme.swaWarnMi : Theme.swaAccInk
        Binding { target: dl; property: "shown"; value: dl.frac === null || dl.frac === undefined ? 0 : Number(dl.frac) }
        Behavior on shown { NumberAnimation { duration: Theme.durSettle; easing.type: Easing.OutCubic } }
        onShownChanged: ring.requestPaint()
        onInkChanged: ring.requestPaint()
        onMarkChanged: ring.requestPaint()
        Canvas {
            id: ring
            anchors.fill: parent
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d"), cx = width / 2, r = Math.min(cx, height * 0.60) - 5, cy = r + 5;
                var a0 = Math.PI * 0.80, sweep = Math.PI * 1.40;
                ctx.reset();
                ctx.lineCap = "round"; ctx.lineWidth = 5;
                ctx.beginPath(); ctx.arc(cx, cy, r, a0, a0 + sweep); ctx.strokeStyle = Theme.soften(Theme.swaTextValue, 0.16); ctx.stroke();
                if (dl.mark >= 0) {
                    var m = a0 + sweep * dl.mark;
                    ctx.lineWidth = 2; ctx.strokeStyle = Theme.swaTextSoft;
                    ctx.beginPath(); ctx.moveTo(cx + Math.cos(m) * (r - 9), cy + Math.sin(m) * (r - 9)); ctx.lineTo(cx + Math.cos(m) * (r + 4), cy + Math.sin(m) * (r + 4)); ctx.stroke();
                }
                if (dl.frac === null || dl.frac === undefined) return;
                var a = a0 + sweep * dl.shown, g = ctx.createLinearGradient(0, 0, width, 0);
                g.addColorStop(0, Theme.soften(dl.ink, 0.35)); g.addColorStop(1, dl.ink);
                ctx.lineWidth = 5; ctx.strokeStyle = g;
                ctx.beginPath(); ctx.arc(cx, cy, r, a0, Math.max(a0 + 0.01, a)); ctx.stroke();
                ctx.beginPath(); ctx.arc(cx + Math.cos(a) * r, cy + Math.sin(a) * r, 4.5, 0, Math.PI * 2); ctx.fillStyle = dl.ink; ctx.fill();
            }
        }
        NyxIcon {
            visible: dl.lean !== 0
            x: (dl.width - width) / 2; y: dl.height * 0.30
            name: dl.lean > 0 ? "up" : "down"; size: 20; color: Theme.swaTextValue
        }
        // T-0191: the two words at the ring's ends are the body tier (they were the label tier, faint at this size), and
        // they stand inside the ring's feet: centred on each half, the first letter of the left one lay under the lit foot
        readonly property real foot: Math.round(dl.width / 2 - (Math.min(dl.width / 2, dl.height * 0.60) - 5) * 0.809 + 5)
        Text { x: dl.foot; anchors.bottom: parent.bottom; width: parent.width / 2 - 2 - dl.foot; horizontalAlignment: Text.AlignLeft; textFormat: Text.PlainText; text: dl.low; color: Theme.swaTextSoft; font.family: Theme.swaNum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
        Text { x: parent.width / 2 + 2; anchors.bottom: parent.bottom; width: parent.width / 2 - 2 - dl.foot; horizontalAlignment: Text.AlignRight; textFormat: Text.PlainText; text: dl.high; color: Theme.swaTextSoft; font.family: Theme.swaNum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
    }

    // a plain level: how much of a whole
    component FillBar: Item {
        id: fb
        property var frac: null
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 6; radius: 3
            color: Theme.soften(Theme.swaTextValue, 0.16)
            Rectangle {
                width: fb.frac === null || fb.frac === undefined ? 0 : Math.max(6, parent.width * Number(fb.frac)); height: parent.height; radius: 3
                color: Theme.swaAccInk
                Behavior on width { NumberAnimation { duration: Theme.durSettle; easing.type: Easing.OutCubic } }
            }
        }
    }

    // today's range with two marks on it: what the thermometer says (a ring) and what it feels like (a full point)
    component FeelBar: Item {
        id: flb
        readonly property var v: [win.today.lo, win.today.hi, win.now.temp, win.now.feel].filter(function (x) { return x !== null && x !== undefined && !isNaN(Number(x)); }).map(Number)
        readonly property real lo: flb.v.length ? Math.min.apply(null, flb.v) : 0
        readonly property real hi: flb.v.length ? Math.max.apply(null, flb.v) : 1
        function at(t) { return (Number(t) - flb.lo) / Math.max(1, flb.hi - flb.lo) * (flb.width - 12); }
        visible: flb.v.length === 4
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 6; radius: 3; color: Theme.soften(Theme.swaTextValue, 0.16) }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: Math.min(flb.at(win.now.temp), flb.at(win.now.feel)) + 6; width: Math.abs(flb.at(win.now.temp) - flb.at(win.now.feel)); height: 6
            color: Theme.soften(Theme.swaTextValue, 0.55)
        }
        Rectangle { anchors.verticalCenter: parent.verticalCenter; x: flb.at(win.now.temp); width: 12; height: 12; radius: 6; color: Theme.swaVoid; border.width: 2; border.color: Theme.swaTextSoft }
        Rectangle { anchors.verticalCenter: parent.verticalCenter; x: flb.at(win.now.feel); width: 12; height: 12; radius: 6; color: Theme.swaWeaveGlow }
    }

    // the UV scale 0 to 11+, a marker where it is now
    component UvScale: Item {
        id: uvs
        property real uv: 0
        Rectangle {
            id: trk
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 6; radius: 3
            gradient: Gradient {
                orientation: Gradient.Horizontal
                // weather-light-1213 (black look): low to high is dim to full white; only the far end (very high and
                // extreme, 8 and up) carries the hot tone
                GradientStop { position: 0.0; color: Theme.mxBleed ? Theme.mbA(0.22) : Theme.soften(Theme.swaWaterFill, 0.85) }
                GradientStop { position: 0.45; color: Theme.mxBleed ? Theme.mbA(0.70) : Theme.soften(Theme.swaWarnMi, 0.85) }
                GradientStop { position: 0.72; color: Theme.mxBleed ? Theme.mbA(0.95) : Theme.soften(Theme.swaWarnMi, 0.90) }
                GradientStop { position: 1.0; color: Theme.mxBleed ? Theme.lmHot : Theme.soften(Theme.swaDangerMi, 0.95) }
            }
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(1, uvs.uv / 11)) * (parent.width - width)
            width: 8; height: 18; radius: 4
            color: Theme.swaTextValue
            border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.8)
        }
    }

    // the moon tonight, lit side drawn by scanline
    component MoonDisc: Canvas {
        id: md
        readonly property real p: win.moonNow.p
        onPChanged: requestPaint()
        onWidthChanged: requestPaint()
        Accessible.role: Accessible.Graphic
        Accessible.name: win.moon().name
        Connections { target: Theme; function onLookMagmaChanged() { md.requestPaint(); } }
        property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            win.drawMoon(ctx, width / 2, width / 2, width / 2 - 2, md.p);
        }
    }
}
