.pragma library
// WeatherModel.js — the weather widget's view-model, as one pure function (2026-11-29).
//
// forecast-io.py writes ~/.cache/nyxus/forecast.json (now / 24 hours / 10 days / official alerts, and
// `cities`: the same for every place saved in the Weather app). The widget READS it. This file turns
// that parsed file into exactly what the card draws, so the host (Widgets.qml, MockWidgetHost in the
// harness) is a few lines and the logic here can be run with no window.
//
//   build(fx, o) -> view
//     fx  the parsed forecast.json
//     o   { now: Date, city: "<key>"|"" (""= the active place), day: -1 (right now) | 0.. (that day of
//           the strip), alerts: bool, h24: bool,
//           time(Date) -> "3:42 PM", dow(0..6) -> "Sun", mon(0..11) -> "Jan", tr(s) -> s }
//
// View, when there is data (`has` true):
//   cities [{key,name,admin,temp,icon,sel,active}]   one chip each
//   place text(Light drizzle) temp(43°F) cond(Light drizzle · 43°F) feels(feels 38°) hiLo(H 43° L 33°) icon sun updated stale
//   alert  {event,until,level,more,note} | null  first alert in force, most serious first; `more` = how many
//                                                others, `note` = its first official instruction (else its sender)
//   rain   {icon,title,sub,pop} | null           only when rain/snow matters (now, or coming)
//   hours  [{label,temp,icon,pop,wet}]           the next 6 hours (wet = worth showing its chance)
//   trend  {temps[],pops[],lo,hi,first,mid,last} the rest of the 24 hours, for the sparkline
//   days   [{label,icon,hi,lo,pop,popText,wet,snow,sel,f0,f1}]  up to 10, from today
//   daylight {rise,set,frac}                     sunrise, sunset, and where the city's now sits between
//   detail {title,sub,tiles:[{label,value,sub}],rise,set}  6 tiles for right now or the picked day, and that
//                                                day's sunrise / sunset words
// When there is not: { has: false, empty: bool }.
//
// Time: every hour/day in the file is in the CITY's own clock (Open-Meteo timezone=auto). `utc` (the
// city's offset in seconds, written by forecast-io.py) turns the device clock into the city's; a cache
// written before that field falls back to the device's own offset. Nothing here uses the device's
// time zone to LABEL a city's hours.

var WET = { drizzle: 1, rain: 1, heavyrain: 1, sleet: 1, snow: 1, storm: 1 };
var WET_WORD = { drizzle: "Drizzle", rain: "Rain", heavyrain: "Heavy rain", sleet: "Sleet", snow: "Snow", storm: "Thunderstorms" };
// Thresholds as the approved Alienware card draws them (Widgets.qml, 2026-11-28): an hour shows its chance
// of rain from 15 %; a day shows it from 5 % (a dash below) and lights it from 30 %.
var HOUR_POP = 15;
var DAY_POP = 5;
var DAY_WET = 30;
var STRIP_HOURS = 6;
var STRIP_DAYS = 10;           // the file has ten; the approved card lists all ten
var STALE_S = 90 * 60;

function iconFor(kind, day) {
    var d = day !== false;
    if (kind === "clear") return d ? "weather-clear-symbolic" : "weather-clear-night-symbolic";
    if (kind === "partly") return d ? "weather-few-clouds-symbolic" : "weather-few-clouds-night-symbolic";
    if (kind === "fog") return "weather-fog-symbolic";
    if (kind === "drizzle") return "weather-showers-scattered-symbolic";
    if (kind === "rain" || kind === "heavyrain" || kind === "sleet") return "weather-showers-symbolic";
    if (kind === "snow") return "weather-snow-symbolic";
    if (kind === "storm") return "weather-storm-symbolic";
    if (kind === "wind") return "weather-windy-symbolic";
    return "weather-overcast-symbolic";
}

function sub(s) {                          // "a %1 b %2", x, y
    var a = arguments;
    return String(s).replace(/%(\d)/g, function (m, i) { return a[+i] !== undefined ? a[+i] : m; });
}
function num(v) { return v === null || v === undefined || isNaN(v) ? null : Number(v); }
function deg(v) { return v === null || v === undefined ? "—" : Math.round(v) + "°"; }

// the cities of the file; an older file (no `cities`) is one city made from its top level
function cityList(fx) {
    var cs = fx.cities;
    if (!cs || cs.length === 0)
        return [{ name: fx.place || "", admin: "", active: true, at: fx.at, utc: fx.utc, units: fx.units,
                  now: fx.now, hours: fx.hours, days: fx.days, alerts: fx.alerts, alertsOk: fx.alertsOk }];
    return cs;
}
function keyOf(c) { return (c.name || "") + "|" + (c.admin || ""); }
function pickCity(cs, key) {
    var i, act = 0;
    for (i = 0; i < cs.length; i++) {
        if (keyOf(cs[i]) === key) return i;
        if (cs[i].active) act = i;
    }
    return act;
}

function pad(n) { return (n < 10 ? "0" : "") + n; }
function hhmm(mins, h24) {
    if (mins === null || mins === undefined || mins < 0) return "—";
    var h = Math.floor(mins / 60) % 24, m = mins % 60;
    if (h24) return pad(h) + ":" + pad(m);
    return (h % 12 === 0 ? 12 : h % 12) + ":" + pad(m) + (h < 12 ? " AM" : " PM");
}
function hourName(h, h24) {
    if (h24) return pad(h);
    return (h % 12 === 0 ? 12 : h % 12) + (h < 12 ? " AM" : " PM");
}
function uvWord(u, T) {
    if (u === null) return "";
    if (u < 3) return T("Low");
    if (u < 6) return T("Moderate");
    if (u < 8) return T("High");
    if (u < 11) return T("Very high");
    return T("Extreme");
}
function amount(v, unit) {
    if (v === null || v === undefined) return "";
    var n = Number(v);
    return (n >= 10 ? Math.round(n) : Math.round(n * 100) / 100) + " " + unit;
}

function build(fx, o) {
    if (!fx || fx.ok !== true) return { has: false, empty: !!fx && fx.empty === true };
    var T = o.tr || function (s) { return s; };
    var h24 = !!o.h24;
    var nowMs = o.now.getTime();
    var cs = cityList(fx), ci = pickCity(cs, o.city || "");
    var c = cs[ci], U = c.units || fx.units || {};
    var tu = U.temp || "", wu = U.wind || "", pu = U.precip || (tu === "F" ? "in" : "mm");
    var now = c.now || {}, hrs = c.hours || [], dys = c.days || [];

    // the city's clock: its own offset, else the device's
    var utc = c.utc !== undefined && c.utc !== null ? Number(c.utc) : -o.now.getTimezoneOffset() * 60;
    var local = new Date(nowMs + utc * 1000);                 // read with the getUTC* methods
    var nowMin = local.getUTCHours() * 60 + local.getUTCMinutes();
    var today = local.getUTCFullYear() + "-" + pad(local.getUTCMonth() + 1) + "-" + pad(local.getUTCDate());

    // where in the 24 hours we are: hours[0] is the hour that held the moment the file was written
    var at = num(c.at) !== null ? Number(c.at) : (num(fx.at) !== null ? Number(fx.at) : nowMs / 1000);
    var hi0 = Math.floor((at + utc) / 3600), hiNow = Math.floor((nowMs / 1000 + utc) / 3600);
    var hIdx = Math.max(0, Math.min(hrs.length, hiNow - hi0));
    var coming = hrs.slice(hIdx);

    // the strip of days: from the city's today (a stale file may begin on yesterday)
    var d0 = 0;
    while (d0 < dys.length && dys[d0].date < today) d0++;
    var days = dys.slice(d0, d0 + STRIP_DAYS);
    var dayToday = days.length > 0 && days[0].date === today ? days[0] : null;

    var v = { has: true, key: keyOf(c) };

    // ── the chips ─────────────────────────────────────────────────────────────────────────────────
    v.cities = [];
    for (var i = 0; i < cs.length; i++) {
        var cn = cs[i].now || {};
        v.cities.push({ key: keyOf(cs[i]), name: cs[i].name || "", admin: cs[i].admin || "",
                        temp: cn.temp === undefined || cn.temp === null ? "" : Math.round(cn.temp) + "°",
                        icon: iconFor(cn.kind, cn.day), sel: i === ci, active: !!cs[i].active });
    }

    // ── right now ─────────────────────────────────────────────────────────────────────────────────
    v.place = c.name || fx.place || "";
    v.admin = c.admin || "";
    v.temp = now.temp === undefined || now.temp === null ? "" : Math.round(now.temp) + "°" + tu;
    v.text = now.text || "";
    v.cond = (now.text || "") + (v.temp !== "" ? " · " + v.temp : "");
    v.feels = now.feels === undefined || now.feels === null ? "" : sub(T("feels %1°"), Math.round(now.feels));
    v.icon = iconFor(now.kind || "clouds", now.day);
    var dn = dayToday || days[0] || null;
    v.hiLo = dn && dn.hi !== null && dn.lo !== null ? "↑" + deg(dn.hi) + "  ↓" + deg(dn.lo) : "";

    v.sun = "";
    if (dayToday) {
        if (dayToday.sunrise >= 0 && nowMin < dayToday.sunrise) v.sun = sub(T("Sunrise %1"), hhmm(dayToday.sunrise, h24));
        else if (dayToday.sunset >= 0 && nowMin < dayToday.sunset) v.sun = sub(T("Sunset %1"), hhmm(dayToday.sunset, h24));
        else if (days.length > 1 && days[1].sunrise >= 0) v.sun = sub(T("Sunrise %1"), hhmm(days[1].sunrise, h24));
    }
    v.updated = o.time ? o.time(new Date(at * 1000)) : "";
    v.stale = nowMs / 1000 - at > STALE_S;

    // ── the official alert: the file's own order is most serious first ────────────────────────────
    v.alert = null;
    if (o.alerts !== false) {
        var al = c.alerts || [], sec = nowMs / 1000;
        for (i = 0; i < al.length; i++) {
            if (al[i].ends && al[i].ends <= sec) continue;
            var until = "";
            if (al[i].ends && o.time) {
                // the alert ends on the CITY's clock: a Date whose own (local) fields read that wall time
                var el = new Date(al[i].ends * 1000 + utc * 1000);
                var wall = new Date(el.getUTCFullYear(), el.getUTCMonth(), el.getUTCDate(), el.getUTCHours(), el.getUTCMinutes());
                var same = el.getUTCFullYear() === local.getUTCFullYear() && el.getUTCMonth() === local.getUTCMonth()
                           && el.getUTCDate() === local.getUTCDate();
                until = sub(T("until %1"), (same ? "" : (o.dow ? o.dow(el.getUTCDay()) + " " : "")) + o.time(wall));
            }
            var more = 0;
            for (var q = i + 1; q < al.length; q++) if (!al[q].ends || al[q].ends > sec) more++;
            v.alert = { event: al[i].event || "", until: until, level: al[i].level || "statement", more: more,
                        note: al[i].instruction || al[i].sender || "" };
            break;
        }
    }

    // ── rain: only when it is raining, or about to, or a day says so ──────────────────────────────
    v.rain = null;
    var wetNow = !!WET[now.kind];
    function isWet(h) { return !!WET[h.kind] || (h.pop !== null && h.pop !== undefined && h.pop >= 50); }
    var amt = "";
    if (dayToday) {
        if (num(dayToday.snow) > 0.05) amt = sub(T("%1 of snow today"), amount(dayToday.snow, tu === "F" ? "in" : "cm"));
        else if (num(dayToday.precip) > 0.01) amt = sub(T("%1 today"), amount(dayToday.precip, pu));
    }
    if (wetNow) {
        var endAt = -1;
        for (i = 1; i < coming.length; i++) if (!isWet(coming[i]) && (coming[i].pop || 0) < 40) { endAt = i; break; }
        var tm = endAt >= 0 ? sub(T("Easing about %1"), hourName(coming[endAt].h, h24))
               : coming.length > 1 ? sub(T("Continues through %1"), hourName(coming[coming.length - 1].h, h24)) : "";
        var p0 = coming.length > 0 && coming[0].pop !== null && coming[0].pop !== undefined ? coming[0].pop : null;
        v.rain = { icon: iconFor(now.kind, now.day), title: sub(T("%1 now"), now.text || T("Rain")),
                   sub: [tm, amt].filter(function (s) { return s !== ""; }).join(" · "), pop: p0 };
    } else {
        for (i = 1; i < coming.length && i < 13; i++) {
            if (!isWet(coming[i])) continue;
            var k = coming[i].kind, wd = WET_WORD[k] || "Rain";
            v.rain = { icon: iconFor(WET[k] ? k : "rain", coming[i].day),
                       title: sub(T("%1 likely about %2"), T(wd), hourName(coming[i].h, h24)),
                       sub: amt, pop: coming[i].pop !== undefined ? coming[i].pop : null };
            break;
        }
    }

    // ── next hours, and the rest of the day for the sparkline ─────────────────────────────────────
    v.hours = [];
    for (i = 0; i < coming.length && i < STRIP_HOURS; i++) {
        var hh = coming[i], pp = num(hh.pop);
        v.hours.push({ label: i === 0 ? T("Now") : hourName(hh.h, h24), temp: deg(hh.temp), icon: iconFor(hh.kind, hh.day),
                       pop: pp === null ? 0 : pp, wet: pp !== null && pp >= HOUR_POP });
    }
    var tt = [], pops = [], lo = null, hi = null;
    for (i = 0; i < coming.length; i++) {
        var tv = num(coming[i].temp);
        tt.push(tv);
        pops.push(num(coming[i].pop) || 0);
        if (tv !== null) { lo = lo === null ? tv : Math.min(lo, tv); hi = hi === null ? tv : Math.max(hi, tv); }
    }
    v.trend = { temps: tt, pops: pops, lo: lo, hi: hi,
                first: coming.length > 0 ? T("Now") : "",
                mid: coming.length > 2 ? hourName(coming[Math.floor((coming.length - 1) / 2)].h, h24) : "",
                last: coming.length > 1 ? hourName(coming[coming.length - 1].h, h24) : "" };

    // ── the days ──────────────────────────────────────────────────────────────────────────────────
    var wlo = null, whi = null;
    for (i = 0; i < days.length; i++) {
        if (num(days[i].lo) !== null) wlo = wlo === null ? days[i].lo : Math.min(wlo, days[i].lo);
        if (num(days[i].hi) !== null) whi = whi === null ? days[i].hi : Math.max(whi, days[i].hi);
    }
    var span = wlo !== null && whi !== null && whi > wlo ? whi - wlo : 1;
    var daySel = o.day !== undefined && o.day >= 0 && o.day < days.length ? o.day : -1;
    v.days = [];
    for (i = 0; i < days.length; i++) {
        var d = days[i], dp = num(d.pop), dd = d.date.split("-");
        var dowN = new Date(Date.UTC(+dd[0], +dd[1] - 1, +dd[2])).getUTCDay();
        v.days.push({ label: d.date === today ? T("Today") : (o.dow ? o.dow(dowN) : String(dowN)),
                      icon: iconFor(d.kind, true), text: d.text || "", hi: deg(d.hi), lo: deg(d.lo),
                      pop: dp === null ? 0 : dp, wet: dp !== null && dp >= DAY_WET,
                      popText: dp !== null && dp >= DAY_POP ? dp + "%" : "–",
                      snow: num(d.snow) > 0.05 ? amount(d.snow, tu === "F" ? "in" : "cm") : "",
                      sel: i === daySel,
                      f0: num(d.lo) === null ? 0 : (d.lo - wlo) / span, f1: num(d.hi) === null ? 1 : (d.hi - wlo) / span });
    }

    // ── daylight: today's sunrise and sunset, and where the city's own now sits between them ─────
    var sr0 = dayToday ? dayToday.sunrise : -1, ss0 = dayToday ? dayToday.sunset : -1;
    v.daylight = null;
    if (sr0 >= 0 && ss0 > sr0)
        v.daylight = { rise: sub(T("Sunrise %1"), hhmm(sr0, h24)), set: sub(T("Sunset %1"), hhmm(ss0, h24)),
                       frac: Math.max(0, Math.min(1, (nowMin - sr0) / (ss0 - sr0))),
                       // ROSE (decision #97): the clock's horizon draws the sun's path on the 24 hours
                       riseMin: sr0, setMin: ss0, nowMin: nowMin };
    // ROSE: the weather hero's floor is today's range, low to high, with the temperature now on it
    v.range = null;
    var rLo = dn ? num(dn.lo) : null, rHi = dn ? num(dn.hi) : null, rNow = num(now.temp);
    if (rLo !== null && rHi !== null && rNow !== null) {
        var lo2 = Math.min(rLo, rNow), hi2 = Math.max(rHi, rNow);
        v.range = { lo: deg(lo2), hi: deg(hi2), frac: hi2 > lo2 ? (rNow - lo2) / (hi2 - lo2) : 0.5 };
    }
    // ROSE: the wind now, for the hero's one line ("10 mph ESE")
    v.windNow = num(now.wind) === null ? "" : Math.round(now.wind) + " " + wu + (now.dir ? " " + now.dir : "");

    // ── the details: right now, or the day you picked ─────────────────────────────────────────────
    var tiles = [], title, subtitle = "";
    function light(sr, ss) {
        if (!(sr >= 0 && ss > sr)) return { value: "—", sub: "" };
        return { value: sub(T("%1 h %2 m"), Math.floor((ss - sr) / 60), (ss - sr) % 60), sub: T("of daylight") };
    }
    if (daySel < 0) {
        var gust = num(now.gust), nw = num(now.wind), uvN = num(now.uv);
        var ln = light(sr0, ss0);
        title = T("Right now");
        subtitle = now.text || "";
        tiles.push({ label: T("Wind"), value: nw === null ? "—" : Math.round(nw) + " " + wu, sub: now.dir || "" });
        tiles.push({ label: T("Gusts"), value: gust === null ? "—" : Math.round(gust) + " " + wu, sub: "" });
        tiles.push({ label: T("Humidity"), value: num(now.humidity) === null ? "—" : Math.round(now.humidity) + "%", sub: "" });
        tiles.push({ label: T("UV index"), value: uvN === null ? "—" : String(Math.round(uvN)), sub: uvWord(uvN, T) });
        tiles.push({ label: T("Rain"), value: dayToday && num(dayToday.pop) !== null ? dayToday.pop + "%" : "—", sub: T("chance today") });
        tiles.push({ label: T("Daylight"), value: ln.value, sub: ln.sub });
    } else {
        var dy = days[daySel], dw = dy.date.split("-");
        var ld = light(dy.sunrise, dy.sunset);
        title = daySel === 0 ? T("Today") : (o.dow ? o.dow(new Date(Date.UTC(+dw[0], +dw[1] - 1, +dw[2])).getUTCDay()) : "")
                + " " + (+dw[2]) + (o.mon ? " " + o.mon(+dw[1] - 1) : "");
        subtitle = dy.text || "";
        var dg = num(dy.gust), dwm = num(dy.wind), duv = num(dy.uv);
        tiles.push({ label: T("Wind"), value: dwm === null ? "—" : Math.round(dwm) + " " + wu, sub: T("highest") });
        tiles.push({ label: T("Gusts"), value: dg === null ? "—" : Math.round(dg) + " " + wu, sub: T("highest") });
        tiles.push({ label: T("Precip"), value: num(dy.precip) === null ? "—" : amount(dy.precip, pu),
                     sub: num(dy.snow) > 0.05 ? sub(T("snow %1"), amount(dy.snow, tu === "F" ? "in" : "cm")) : "" });
        tiles.push({ label: T("UV index"), value: duv === null ? "—" : String(Math.round(duv)), sub: uvWord(duv, T) });
        tiles.push({ label: T("Rain"), value: num(dy.pop) === null ? "—" : dy.pop + "%", sub: T("chance") });
        tiles.push({ label: T("Daylight"), value: ld.value, sub: ld.sub });
    }
    var dd0 = daySel < 0 ? dayToday : days[daySel];     // the day the details describe
    v.detail = { title: title, sub: subtitle, tiles: tiles,
                 rise: dd0 && dd0.sunrise >= 0 ? sub(T("Sunrise %1"), hhmm(dd0.sunrise, h24)) : "",
                 set: dd0 && dd0.sunset >= 0 ? sub(T("Sunset %1"), hhmm(dd0.sunset, h24)) : "" };
    return v;
}
