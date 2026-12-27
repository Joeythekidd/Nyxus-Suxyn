pragma ComponentBehavior: Bound
import QtQuick

// WHAT THE NEW WIDGET STYLES SHOW, in words. Every reading comes from the host (Widgets.qml): nothing is asked, read or
// polled here. Each widget has one of these faces, and both styles draw all of them:
//   "reading"  nothing has come yet      "empty"   it was read and there is nothing      "read"
//   "failed"   it could not be read      "old"     it was read, but nothing new has come since `...At`
Item {
    id: d
    property var host: null
    property var slugs: []
    visible: false
    function h(name, fallback) { return d.host && d.host[name] !== undefined && d.host[name] !== null ? d.host[name] : fallback; }
    function clock(ms) { return Qt.formatTime(new Date(ms), Prefs.timeFmt); }
    function sky(n) { return String(n || "weather-overcast").replace(/-symbolic$/, ""); }

    // ── clock ──
    readonly property date now: d.h("now", new Date())
    readonly property string time: d.h("clockBare", Qt.formatTime(d.now, "h:mm"))
    readonly property string ap: d.h("clockAp", "")                                      // "" with a 24-hour clock
    readonly property string day: Qt.formatDate(d.now, "dddd")
    readonly property string date: Qt.formatDate(d.now, "d MMMM")
    readonly property var facts: d.h("clockYearFacts", [])
    readonly property string week: d.facts.length > 0 ? qsTr("Week %1").arg(d.facts[0].value) : ""
    readonly property string toGo: {
        if (d.facts.length < 3) return "";
        var n = Number(d.facts[2].value);
        return n === 0 ? qsTr("The last day of the year") : n === 1 ? qsTr("1 day left this year") : qsTr("%1 days left this year").arg(n);
    }
    readonly property var zones: d.h("clockZoneRows", []).slice(0, 3)
    readonly property var rings: d.h("clockRinging", [])                                 // an alarm or a timer, until it is answered
    readonly property string ring: d.rings.length ? String(d.rings[d.rings.length - 1].text || qsTr("Alarm")) : ""

    // ── weather ── (its units, °C or °F, come with the forecast)
    readonly property var wx: d.h("wxView", ({ has: false }))
    readonly property bool wxHas: d.wx.has === true
    readonly property string wxFace: d.wxHas ? (d.wx.stale === true ? "old" : "read") : d.wx.empty === true ? "empty" : d.h("wxFailed", false) === true ? "failed" : "reading"
    readonly property string wxTemp: d.wxHas ? String(d.wx.temp).replace(/[CF]$/, "") : ""
    readonly property string wxText: d.wxHas ? d.wx.text : ""
    readonly property string wxIcon: d.sky(d.wxHas ? d.wx.icon : "")
    readonly property string wxAlert: d.wxHas && d.wx.alert ? d.wx.alert.event : ""
    readonly property string wxLine: d.wxAlert !== "" ? d.wxAlert : d.wxDay
    readonly property string wxDay: {                                                    // how today goes, or from when this is
        if (!d.wxHas) return "";
        if (d.wxFace === "old") return qsTr("As of %1").arg(d.wx.updated);
        var t = d.wx.days && d.wx.days.length ? d.wx.days[0] : null;
        return t && t.hi !== "" && t.lo !== "" ? qsTr("High %1   Low %2").arg(t.hi).arg(t.lo) : "";
    }
    readonly property var wxHours: d.wxHas ? d.wx.hours.slice(0, 6).map(function (r) { return { label: r.label, temp: r.temp, icon: d.sky(r.icon) }; }) : []
    readonly property var wxDays: d.wxHas ? d.wx.days.slice(0, 5) : []
    readonly property var wxSay: d.wxFace === "empty" ? [qsTr("No place for the weather yet"), qsTr("Pick one in Weather")]
                               : d.wxFace === "failed" ? [qsTr("The weather could not be read"), qsTr("Open Weather to try again")]
                               : [qsTr("Reading the weather"), ""]

    // ── calendar ── what is left of today with how soon it is, then what comes after it; or the day that was picked
    readonly property var agenda: d.h("calAgenda", null)
    readonly property string calFace: d.h("calFailed", false) === true ? (d.h("calReadAt", 0) > 0 ? "old" : "failed") : d.agenda === null || d.h("calRead", true) === false ? "reading" : d.next.length ? "read" : "empty"
    readonly property bool calPicked: d.agenda !== null && d.agenda.focusIsToday === false
    readonly property var next: {
        var g = d.agenda, out = [], i, r;
        if (!g) return out;
        for (i = 0; i < g.dayView.length; i++) {
            r = g.dayView[i];
            if (d.calPicked || r.state !== "past") out.push({ title: r.title, time: r.start, soon: r.rel || (r.allDay ? qsTr("All day") : d.calPicked ? r.end && r.end !== r.start ? qsTr("until %1").arg(r.end) : "" : qsTr("Today")) });
        }
        if (!d.calPicked) for (i = 0; i < g.up.length; i++) out.push({ title: g.up[i].title, time: g.up[i].start, soon: g.up[i].dayLabel });
        return out;
    }
    readonly property var calSay: d.calFace === "failed" ? [qsTr("The calendar could not be read"), qsTr("Open Calendar to see why")]
                                : d.calFace === "reading" ? [qsTr("Reading the calendar"), ""]
                                : [qsTr("Nothing planned"), d.calPicked ? Qt.formatDate(d.h("focusDay", d.now), "dddd, d MMMM") : d.day + ", " + d.date]
    readonly property string calOld: d.calFace === "old" ? qsTr("Last read at %1").arg(d.clock(d.h("calReadAt", 0))) : ""
    readonly property int year: d.h("calYear", d.now.getFullYear())
    readonly property int month: d.h("calMonth", d.now.getMonth())
    readonly property int today: d.h("calToday", d.now.getDate())
    readonly property int picked: d.h("calSelDay", -1)
    readonly property string monthName: d.h("calTitle", Qt.formatDate(new Date(d.year, d.month, 1), "MMMM yyyy"))
    readonly property var marks: d.h("calMarks", ({}))
    readonly property var dots: d.agenda ? d.agenda.dots : ({})
    function marked(n) { return d.marks[String(n)] !== undefined || d.dots[String(n)] !== undefined; }

    // ── vitals ── the machine's temperatures are °C everywhere in the system. No battery, no graphics card: no such cell.
    readonly property var sys: d.h("vsSys", null)
    readonly property bool vitRead: d.sys !== null && d.sys.cpuHist !== undefined && d.sys.cpuHist.length > 0
    readonly property string vitFace: d.vitRead ? (d.vitLate ? "old" : "read") : d.vitLate ? "failed" : "reading"
    // A helper that has died says nothing; it only stops. A reading comes every 2 s, so 12 s without one is that.
    // While nobody is there the readings rest on purpose (AwayWatch), and after a sleep the first one gets its time too.
    property bool vitLate: false
    property double vitAt: 0
    readonly property bool vitOn: d.slugs.indexOf("vitals") >= 0 && !AwayWatch.away
    property int vitPatience: 12000
    onSysChanged: { if (d.vitRead) d.vitAt = Date.now(); d.vitLate = false; if (d.vitOn) vitT.restart(); }
    onVitOnChanged: { d.vitLate = false; if (d.vitOn) vitT.restart(); else vitT.stop(); }
    Timer {
        id: vitT
        property double from: 0
        interval: d.vitPatience
        onRunningChanged: if (vitT.running) vitT.from = Date.now()
        onTriggered: { if (Date.now() - vitT.from > 2 * vitT.interval) { vitT.restart(); return; } d.vitLate = true; }
    }
    Component.onCompleted: if (d.vitOn) vitT.restart()
    function past(a) {                                                                   // 0..100 per reading -> the last 36 as 0..1
        var v = (a || []).slice(-36).map(function (x) { return Math.max(0.01, Math.min(1, Number(x) / 100)); });
        return v.length > 1 ? v : [];
    }
    function pair(text, pct) {                                                           // "6.2 / 15.6 GiB" -> ["6.2 GiB", "of 15.6"]
        var m = /^\s*([\d.,]+)\s*([A-Za-z]*)\s*\/\s*([\d.,]+)\s*([A-Za-z]*)/.exec(String(text || ""));
        return m ? [m[1] + " " + (m[2] || m[4]), qsTr("of %1").arg(m[2] && m[4] && m[2] !== m[4] ? m[3] + " " + m[4] : m[3])] : [Math.round(pct) + "%", ""];
    }
    readonly property var cells: {
        var s = d.sys, out = [], m;
        if (!s || !d.vitRead) return out;
        out.push({ key: "cpu", name: qsTr("Processor"), value: Math.round(s.cpuPercent) + "%", more: s.cpuTempC > 0 ? Math.round(s.cpuTempC) + " °C" : "", v: s.cpuPercent / 100, hist: d.past(s.cpuHist) });
        if (s.hasGpu) out.push({ key: "gpu", name: qsTr("Graphics"), value: Math.round(s.gpuPercent) + "%", more: s.gpuTempC > 0 ? Math.round(s.gpuTempC) + " °C" : "", v: s.gpuPercent / 100, hist: d.past(d.h("vsHist", ({})).gpu) });
        m = d.pair(s.memText, s.memPercent);
        out.push({ key: "mem", name: qsTr("Memory"), value: m[0], more: m[1], v: s.memPercent / 100, hist: d.past(s.memHist) });
        m = d.pair(s.diskText, s.diskPercent);
        out.push({ key: "disk", name: qsTr("Storage"), value: m[0], more: m[1], v: s.diskPercent / 100, hist: [] });      // it has no history to draw
        if (s.hasBattery) out.push({ key: "bat", name: qsTr("Battery"), value: Math.round(s.batteryPercent) + "%", more: s.batteryCharging ? qsTr("Charging") : "", v: s.batteryPercent / 100, hist: [] });
        return out;
    }
    readonly property var vitSay: d.vitFace === "failed" ? [qsTr("The readings could not be read"), qsTr("Open System Monitor to see why")] : [qsTr("Reading this computer"), ""]
    readonly property string vitOld: d.vitFace === "old" ? qsTr("Last read at %1").arg(d.clock(d.vitAt)) : ""

    // ── sticky ──
    readonly property var lines: d.h("noteItems", [])
    readonly property string noteName: d.h("noteName", "") || qsTr("Sticky")
    readonly property int noteOpen: d.h("noteOpenCount", 0)
    readonly property string noteFace: d.h("noteFailed", false) === true ? "failed" : d.h("noteSeen", true) === false ? "reading" : d.lines.length ? "read" : "empty"
    readonly property var noteSay: d.noteFace === "failed" ? [qsTr("This note could not be read"), qsTr("Its file was left as it is")] : [qsTr("Reading the note"), ""]

    // ── photos ── (WidgetPhotos.qml: one picture a day)
    readonly property var photo: d.h("photoDay", null)
    readonly property string phFace: d.photo ? d.photo.face : "reading"
    readonly property string phPath: d.photo ? d.photo.path : ""
    readonly property real phRatio: d.photo ? d.photo.ratio : 0
    readonly property string phWord: d.photo ? d.photo.place || d.photo.date : ""        // the first of the two words, and the second
    readonly property string phMore: d.photo && d.photo.place !== "" ? d.photo.date : ""
    readonly property bool phWords: d.phWord !== ""
    readonly property var phSay: d.phFace === "empty" ? [qsTr("A picture a day, from your own"), qsTr("Add pictures in Photos")]
                               : d.phFace === "failed" ? [qsTr("The pictures could not be read"), qsTr("Open Photos to see why")]
                               : [qsTr("Choosing the picture of the day"), ""]

    // ── media ──
    readonly property string mpTitle: d.h("mpTitle", "")
    readonly property string mpArtist: d.h("mpSub", "")
    readonly property string mpAlbum: d.h("mpAlbum", "")
    readonly property bool mpTimed: d.h("mpLenSec", 0) > 0                               // a live stream has no end: no line, no times
    readonly property real mpFrac: Math.max(0, Math.min(1, d.h("mpFrac", 0)))
    readonly property string mpAt: d.mpTimed ? d.host.fmt(d.h("mpPosSec", 0)) : ""
    readonly property string mpOf: d.mpTimed ? d.host.fmt(d.h("mpLenSec", 0)) : ""
    readonly property string mpArt: d.h("mpArt", "")
    readonly property bool mpPlaying: d.h("mpPlaying", false)
    readonly property var mpNext: d.h("mpQueue", [])
    readonly property var keys: [{ name: "prev", can: d.h("mpCanPrev", true), act: "mpPrev", say: qsTr("Previous") },
                                 { name: d.mpPlaying ? "pause" : "play", can: d.h("mpCanToggle", true), act: "mpToggle", say: d.mpPlaying ? qsTr("Pause") : qsTr("Play") },
                                 { name: "next", can: d.h("mpCanNext", true), act: "mpNext", say: qsTr("Next") }]

    // what stands where in the pieces: when this changes, the words may lie on another part of the wallpaper
    readonly property string plan: [d.ring !== "", d.zones.length, d.wxFace, d.wxDays.length, d.calFace, d.next.length, d.vitFace, d.cells.length, d.noteFace, d.lines.length, d.phFace, d.phWord, d.phRatio, d.mpTimed].join("|")
}
