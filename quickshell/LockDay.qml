// LockDay.qml - the day, on the lock screen (sw-lock-1211, "black from the glass"; loaded only while Theme.mxBleed).
// One card of the same glass as the login: now (the large temperature in its own deep bed), the next six hours as light
// building to the last reading, and the sun's way through the day (or the night) with the moon under it.
//
// READ ONLY, and nothing new runs for it: the forecast is the file the desktop's weather widget already keeps
// (~/.cache/nyxus/forecast.json, read when it changes), the sunrise / sunset are that file's, the moon is LockMoon's own
// numbers, the minute is LockWeather's. No timer, no process, no network, no pointer.
// `fresh` is false when that file is missing, unreadable or over three hours old: the lock then shows its older line.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: day
    property int nowMin: 0                // minutes since midnight (LockWeather's, once a minute)
    property var moon: null               // LockMoon.sky
    property int sunriseMin: 420
    property int sunsetMin: 1140

    property var doc: null
    readonly property bool fresh: day.doc !== null && day.nowMin >= 0
                                  && Date.now() / 1000 - day.doc.at < 3 * 3600
    readonly property var n: day.doc ? day.doc.now : ({})
    readonly property var d0: day.doc && day.doc.days.length > 0 ? day.doc.days[0] : ({})
    readonly property int sr: day.d0.sunrise > 0 ? day.d0.sunrise : day.sunriseMin
    readonly property int ss: day.d0.sunset > 0 ? day.d0.sunset : day.sunsetMin
    readonly property bool light: day.nowMin >= day.sr && day.nowMin < day.ss
    // six hours from the hour that is running
    readonly property var hours: {
        if (!day.doc) return [];
        var h = day.doc.hours, now = Math.floor(day.nowMin / 60), i0 = 0;
        for (var i = 0; i < Math.min(5, h.length); i++) if (h[i].h === now) { i0 = i; break; }
        return h.slice(i0, i0 + 6);
    }
    implicitHeight: fresh ? 168 : 0
    visible: fresh

    FileView {
        id: f
        path: Quickshell.env("HOME") + "/.cache/nyxus/forecast.json"
        watchChanges: true
        printErrors: false
        onFileChanged: f.reload()
        onLoaded: {
            try {
                var j = JSON.parse(f.text());
                day.doc = j && j.ok === true && typeof j.at === "number" && j.now && typeof j.now.temp === "number"
                          && Array.isArray(j.hours) && Array.isArray(j.days) ? j : null;
            } catch (e) { day.doc = null; }
        }
        onLoadFailed: day.doc = null
    }

    function deg(v) { return typeof v === "number" ? Math.round(v) + "°" : ""; }
    function hm(m) { var d = new Date(2000, 0, 1, Math.floor(m / 60) % 24, m % 60); return Qt.formatDateTime(d, Prefs.timeFmt); }
    function hour(h) {
        if (Prefs.timeFmt.indexOf("AP") < 0 && Prefs.timeFmt.indexOf("ap") < 0) return (h < 10 ? "0" : "") + h;
        return (h % 12 === 0 ? 12 : h % 12) + (h < 12 ? " AM" : " PM");
    }
    function span(m) {
        var h = Math.floor(m / 60), r = m % 60;
        return h > 0 ? qsTr("%1 h %2 min").arg(h).arg(r) : qsTr("%1 min").arg(r);
    }
    function icon(kind, isDay) {
        switch (kind) {
        case "clear":  return isDay ? "sun" : "moon";
        case "rain": case "drizzle": case "storm": return "rain";
        case "snow":   return "snow";
        default:       return "cloud";
        }
    }
    readonly property string moonWord: {
        var s = day.moon;
        if (!s || typeof s.lit !== "number") return "";
        var p = Math.round(s.lit * 100), w = s.waxing;
        var nm = p <= 2 ? qsTr("New moon") : p >= 98 ? qsTr("Full moon")
               : p >= 45 && p <= 55 ? (w ? qsTr("First quarter") : qsTr("Last quarter"))
               : p < 50 ? (w ? qsTr("Waxing crescent") : qsTr("Waning crescent"))
                        : (w ? qsTr("Waxing gibbous") : qsTr("Waning gibbous"));
        return qsTr("%1, %2% lit").arg(nm).arg(p);
    }

    SetSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 1; seam: true }

    MbT { x: 18; y: 13; text: String(day.doc ? day.doc.place || "" : ""); px: 9.5; tone: 2; track: 0.14; caps: true; width: Math.min(Math.ceil(implicitWidth), day.width - 170); elide: Text.ElideRight }
    MbT { anchors { right: parent.right; rightMargin: 18 } y: 12; text: day.doc ? qsTr("Updated %1").arg(Qt.formatDateTime(new Date(day.doc.at * 1000), Prefs.timeFmt)) : ""; px: 10; tone: 3 }

    // ── now ─────────────────────────────────────────────────────────────
    MbPool {
        id: bed
        x: 16; y: 36; width: 178; height: 74
        kind: "deep"; radius: 12
        MbT { id: big; x: 14; anchors.verticalCenter: parent.verticalCenter; text: day.deg(day.n.temp); px: 42; tone: 0; font.weight: Font.Light }
        Column {
            anchors { left: big.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 3
            NyxIcon { name: day.icon(day.n.kind, day.n.day === true); size: 16; color: Theme.mbW }
            MbT { text: String(day.n.text || ""); px: 11.5; tone: 0; font.weight: Font.Medium; width: Math.min(Math.ceil(implicitWidth), bed.width - big.width - 30); elide: Text.ElideRight }
            MbT { text: qsTr("Feels %1").arg(day.deg(day.n.feels)); px: 10.5; tone: 2 }
        }
    }

    // ── the next six hours: the reading, the light, the hour ────────────
    Item {
        id: hrs
        x: bed.x + bed.width + 18; y: 34
        width: day.width - x - 16; height: 78
        readonly property real cw: day.hours.length > 0 ? width / day.hours.length : width
        Repeater {
            model: day.hours
            delegate: Item {
                id: hr
                required property var modelData
                required property int index
                x: index * hrs.cw; width: hrs.cw; height: hrs.height
                MbT { anchors.horizontalCenter: parent.horizontalCenter; y: 0; text: day.deg(hr.modelData.temp); px: 12; tone: hr.index === 0 ? 0 : 1; font.weight: hr.index === 0 ? Font.DemiBold : Font.Normal }
                MbT { anchors.horizontalCenter: parent.horizontalCenter; y: hrs.height - 15; text: hr.index === 0 ? qsTr("Now") : day.hour(hr.modelData.h); px: 10; tone: hr.index === 0 ? 0 : 3 }
            }
        }
        // one light line through the hours: solid at the present, fading into what is still to come
        Canvas {
            id: cv
            anchors { left: parent.left; right: parent.right }
            y: 19; height: 40
            property var src: day.hours
            onSrcChanged: requestPaint()
            onPaint: {
                var c = getContext("2d"), h = day.hours, i;
                c.reset();
                if (h.length < 2) return;
                var lo = 1e9, hi = -1e9;
                for (i = 0; i < h.length; i++) { lo = Math.min(lo, h[i].temp); hi = Math.max(hi, h[i].temp); }
                var sp = Math.max(4, hi - lo), mid = (hi + lo) / 2, P = [], w = width / h.length;
                for (i = 0; i < h.length; i++) P.push([w * (i + 0.5), height / 2 - (h[i].temp - mid) / sp * (height - 14)]);
                var g = c.createLinearGradient(P[0][0], 0, P[P.length - 1][0], 0);
                g.addColorStop(0, "rgba(255,255,255,1)"); g.addColorStop(0.45, "rgba(255,255,255,0.5)"); g.addColorStop(1, "rgba(255,255,255,0.12)");
                c.strokeStyle = g; c.lineWidth = 1.6; c.lineJoin = "round";
                c.beginPath(); c.moveTo(P[0][0], P[0][1]);
                for (i = 1; i < P.length; i++) { var mx = (P[i - 1][0] + P[i][0]) / 2; c.bezierCurveTo(mx, P[i - 1][1], mx, P[i][1], P[i][0], P[i][1]); }
                c.stroke();
                c.fillStyle = "#050407"; c.beginPath(); c.arc(P[0][0], P[0][1], 5.5, 0, 2 * Math.PI); c.fill();
                c.fillStyle = "#ffffff"; c.beginPath(); c.arc(P[0][0], P[0][1], 2.8, 0, 2 * Math.PI); c.fill();
            }
        }
    }

    // ── the sun's way: by day sunrise to sunset, by night sunset to sunrise ──
    Item {
        id: sun
        x: 18; y: 122; width: day.width - 36; height: 14
        readonly property int from: day.light ? day.sr : day.ss
        readonly property int len: day.light ? Math.max(1, day.ss - day.sr) : Math.max(1, 1440 - day.ss + day.sr)
        readonly property int gone: day.light ? day.nowMin - day.sr : (day.nowMin - day.ss + 1440) % 1440
        MbT { id: a; anchors.verticalCenter: parent.verticalCenter; text: day.hm(sun.from); px: 10.5; tone: 2 }
        MbT { id: b; anchors { right: parent.right; verticalCenter: parent.verticalCenter } text: day.hm(day.light ? day.ss : day.sr); px: 10.5; tone: 2 }
        MbBar {
            anchors { left: a.right; right: b.left; leftMargin: 12; rightMargin: 12; verticalCenter: parent.verticalCenter }
            height: 14; trackH: 2; knob: true
            value: sun.gone / sun.len
        }
    }
    MbT {
        x: 18; y: 142; px: 10.5; tone: 1
        text: day.light ? qsTr("Sunset in %1").arg(day.span(Math.max(0, day.ss - day.nowMin))) : qsTr("Sunrise in %1").arg(day.span(Math.max(0, sun.len - sun.gone)))
    }
    MbT {
        anchors.horizontalCenter: parent.horizontalCenter; y: 142; px: 10.5; tone: 2
        text: day.d0.hi !== undefined ? qsTr("High %1  Low %2").arg(day.deg(day.d0.hi)).arg(day.deg(day.d0.lo)) : ""
    }
    MbT { anchors { right: parent.right; rightMargin: 18 } y: 142; px: 10.5; tone: 2; text: day.moonWord }
}
