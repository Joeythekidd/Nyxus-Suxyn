pragma Singleton
// Nyxus Suxyn — days of note, computed on this machine. No network, no account.
//
// The same five functions every calendar in the shell already calls
// (tableForYear, forDay, namesForDay, hasKind, hasAny), so the desktop calendar,
// the clock popup and the side panel all read one table. What it holds:
//
//   · the public holidays of the country this computer is set to (Region: de_DE, en_GB ...), nationwide ones only,
//     for the countries in publicRows(). Any other country shows none: no holiday is better than another country's.
//   · in the United States: the eleven federal holidays on their REAL date, and a separate
//     "(observed)" row when the day off moves to the Friday or Monday. (The
//     table used to hold only the observed date, so 4 July 2026, a Saturday,
//     was marked on the 3rd and the 4th itself showed nothing.)
//   · observances people look for (Valentine's Day, Easter, Mother's Day,
//     Halloween, Election Day, Black Friday, Christmas Eve ...).
//   · daylight saving read from the SYSTEM TIME ZONE, not a hard-coded US rule:
//     a zone with no clock change (Arizona, Hawaii) shows none, and the dates
//     are right anywhere.
//   · the four season hinges from the astronomical instant (Meeus, ch. 27),
//     converted to local time: no "(approx)", and the time is shown.
//   · upcoming(from, n): the next days of note, across the year boundary.
//   · one table per year, built once and kept. (It used to be rebuilt for every
//     question a day cell asked: about 170 times per month drawn.)
//
// Settings > Desktop widgets > "Days of note" (`calendar_days_of_note`):
//   all       everything above (default)
//   holidays  public holidays, clock changes and seasons; no observances
//   none      nothing marked
//
// Not included, on purpose: holidays that follow a lunar calendar other than
// Easter (Hanukkah, Passover, Ramadan, Lunar New Year).
import Quickshell
import QtQuick

Singleton {
    id: hol

    readonly property string mode: SettingsStore.stringValue("calendar_days_of_note", "all")
    function shown(kind) {
        if (hol.mode === "none") return false;
        if (hol.mode === "holidays") return kind !== "observance";
        return true;
    }

    // The country, from the region the computer is set to ("en_GB" -> "GB"). No region at all ("C") reads as US.
    readonly property string country: hol.countryOf(Qt.locale().name)
    onCountryChanged: hol._cache = ({})
    function countryOf(name) {
        var m = /_([A-Z]{2})\b/.exec(String(name || ""));
        return m ? m[1] : "US";
    }

    // ── date helpers ────────────────────────────────────────────────────
    function nthWeekday(y, m, weekday, n) {
        var first = new Date(y, m, 1);
        var delta = (weekday - first.getDay() + 7) % 7;
        return new Date(y, m, 1 + delta + (n - 1) * 7);
    }
    function lastWeekday(y, m, weekday) {
        var last = new Date(y, m + 1, 0);
        var delta = (last.getDay() - weekday + 7) % 7;
        return new Date(y, m, last.getDate() - delta);
    }
    function observed(y, m, d) {
        var dt = new Date(y, m, d);
        var w = dt.getDay();
        if (w === 6) return new Date(y, m, d - 1);
        if (w === 0) return new Date(y, m, d + 1);
        return dt;
    }
    function plusDays(dt, n) {
        return new Date(dt.getFullYear(), dt.getMonth(), dt.getDate() + n);
    }
    function sameDay(a, b) {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth()
               && a.getDate() === b.getDate();
    }
    function dayKey(d) {
        return d.getFullYear() + "-" + (d.getMonth() + 1) + "-" + d.getDate();
    }

    // Western Easter Sunday (anonymous Gregorian algorithm).
    function easter(y) {
        var a = y % 19, b = Math.floor(y / 100), c = y % 100;
        var d = Math.floor(b / 4), e = b % 4, f = Math.floor((b + 8) / 25);
        var g = Math.floor((b - f + 1) / 3);
        var h = (19 * a + b - d - g + 15) % 30;
        var i = Math.floor(c / 4), k = c % 4;
        var l = (32 + 2 * e + 2 * i - h - k) % 7;
        var m = Math.floor((a + 11 * h + 22 * l) / 451);
        var month = Math.floor((h + l - 7 * m + 114) / 31);
        var day = ((h + l - 7 * m + 114) % 31) + 1;
        return new Date(y, month - 1, day);
    }

    // US tax day: 15 April, moved past a weekend and past Emancipation Day as
    // observed in Washington DC (16 April, or the nearest weekday).
    function taxDay(y) {
        var em = hol.observed(y, 3, 16);
        var d = new Date(y, 3, 15);
        while (d.getDay() === 0 || d.getDay() === 6 || hol.sameDay(d, em))
            d = hol.plusDays(d, 1);
        return d;
    }

    // ── season hinges (Meeus, Astronomical Algorithms, ch. 27) ──────────
    // which: 0 March equinox, 1 June solstice, 2 September equinox,
    // 3 December solstice. Returns a JS Date (an instant). Good to about a
    // minute for 1900-2100, which is far more than a calendar needs.
    readonly property var _seasonK: [
        [2451623.80984, 365242.37404,  0.05169, -0.00411, -0.00057],
        [2451716.56767, 365241.62603,  0.00325,  0.00888, -0.00030],
        [2451810.21715, 365242.01767, -0.11575,  0.00337,  0.00078],
        [2451900.05952, 365242.74049, -0.06223, -0.00823,  0.00032]]
    readonly property var _seasonT: [
        [485, 324.96, 1934.136], [203, 337.23, 32964.467], [199, 342.08, 20.186],
        [182, 27.85, 445267.112], [156, 73.14, 45036.886], [136, 171.52, 22518.443],
        [77, 222.54, 65928.934], [74, 296.72, 3034.906], [70, 243.58, 9037.513],
        [58, 119.81, 33718.147], [52, 297.17, 150.678], [50, 21.02, 2281.226],
        [45, 247.54, 29929.562], [44, 325.15, 31555.956], [29, 60.93, 4443.417],
        [18, 155.12, 67555.328], [17, 288.79, 4562.452], [16, 198.04, 62894.029],
        [14, 199.76, 31436.921], [12, 95.39, 14577.848], [12, 287.11, 31931.756],
        [12, 320.81, 34777.259], [9, 227.73, 1222.114], [8, 15.45, 16859.074]]
    function seasonInstant(y, which) {
        var k = hol._seasonK[which];
        var Y = (y - 2000) / 1000;
        var jde0 = k[0] + k[1] * Y + k[2] * Y * Y + k[3] * Y * Y * Y + k[4] * Y * Y * Y * Y;
        var T = (jde0 - 2451545.0) / 36525;
        var rad = Math.PI / 180;
        var W = (35999.373 * T - 2.47) * rad;
        var dl = 1 + 0.0334 * Math.cos(W) + 0.0007 * Math.cos(2 * W);
        var S = 0;
        for (var i = 0; i < hol._seasonT.length; i++) {
            var t = hol._seasonT[i];
            S += t[0] * Math.cos((t[1] + t[2] * T) * rad);
        }
        var jde = jde0 + 0.00001 * S / dl;
        // Dynamical time runs ahead of clock time by about 69 s this decade.
        var ms = (jde - 2440587.5) * 86400000 - 69000;
        return new Date(ms);
    }

    // ── daylight saving, from the system time zone ──────────────────────
    // Walks the year at local noon and reports the days the UTC offset
    // changes. Works for any zone the machine is set to; a zone with no
    // change returns an empty list.
    function dstChanges(y) {
        var out = [];
        var prev = new Date(y, 0, 1, 12).getTimezoneOffset();
        for (var n = 2; n <= 366; n++) {
            var dt = new Date(y, 0, n, 12);
            if (dt.getFullYear() !== y) break;
            var off = dt.getTimezoneOffset();
            if (off !== prev) {
                out.push({ date: new Date(y, dt.getMonth(), dt.getDate()),
                           forward: off < prev, minutes: Math.abs(off - prev) });
                prev = off;
            }
        }
        return out;
    }

    // Matariki (New Zealand) follows the Maori lunar calendar, so there is no rule to work it out: its Fridays are set
    // by law, 2022 to 2052 (Te Kahui o Matariki Public Holiday Act 2022). Month x 100 + day, one per year from 2022.
    readonly property var matariki: [624, 714, 628, 620, 710, 625, 714, 706, 621, 711, 702, 624, 707, 629, 718, 710,
                                     625, 715, 706, 719, 711, 703, 624, 707, 629, 719, 703, 625, 715, 630, 621]

    // ── public holidays outside the United States ────────────────────────
    // Nationwide days off only: a day that is a holiday in some regions is left out. Returns [Date, name] pairs.
    // Inside: on = a fixed date, E = days from Easter Sunday, nth / last = a weekday of the month.
    function publicRows(cc, y) {
        var e = hol.easter(y), out = [];
        function on(m, d, name) { out.push([new Date(y, m - 1, d), name]); }
        function E(n, name) { out.push([hol.plusDays(e, n), name]); }
        function nth(m, wd, n, name) { out.push([hol.nthWeekday(y, m - 1, wd, n), name]); }
        function last(m, wd, name) { out.push([hol.lastWeekday(y, m - 1, wd), name]); }
        // the first Saturday on or after a date (the Nordic Midsummer and All Saints)
        function satFrom(m, d, name) { var t = new Date(y, m - 1, d); out.push([hol.plusDays(t, 6 - t.getDay()), name]); }
        function xmas(second) { on(12, 25, "Christmas Day"); if (second) on(12, 26, second); }
        on(1, 1, "New Year's Day");
        switch (cc) {
        case "GB":
            E(-2, "Good Friday"); E(1, "Easter Monday (except Scotland)");
            nth(5, 1, 1, "Early May bank holiday"); last(5, 1, "Spring bank holiday");
            last(8, 1, "Summer bank holiday (except Scotland)"); xmas("Boxing Day"); break;
        case "IE":
            if (new Date(y, 1, 1).getDay() === 5) on(2, 1, "St. Brigid's Day"); else nth(2, 1, 1, "St. Brigid's Day");
            on(3, 17, "St. Patrick's Day"); E(1, "Easter Monday"); nth(5, 1, 1, "May Day"); nth(6, 1, 1, "June holiday");
            nth(8, 1, 1, "August holiday"); last(10, 1, "October holiday"); xmas("St. Stephen's Day"); break;
        case "CA":
            E(-2, "Good Friday"); out.push([hol.plusDays(new Date(y, 4, 24), -((new Date(y, 4, 24).getDay() + 6) % 7)), "Victoria Day"]);
            on(7, 1, "Canada Day"); nth(9, 1, 1, "Labour Day"); if (y >= 2021) on(9, 30, "National Day for Truth and Reconciliation");
            nth(10, 1, 2, "Thanksgiving"); on(11, 11, "Remembrance Day"); xmas("Boxing Day"); break;
        case "AU":
            on(1, 26, "Australia Day"); E(-2, "Good Friday"); E(1, "Easter Monday"); on(4, 25, "Anzac Day"); xmas("Boxing Day"); break;
        case "NZ":
            on(1, 2, "Day after New Year's Day"); on(2, 6, "Waitangi Day"); E(-2, "Good Friday"); E(1, "Easter Monday");
            on(4, 25, "Anzac Day"); nth(6, 1, 1, "King's Birthday"); nth(10, 1, 4, "Labour Day"); xmas("Boxing Day");
            var mk = hol.matariki[y - 2022]; if (mk) on(Math.floor(mk / 100), mk % 100, "Matariki"); break;
        case "DE":
            E(-2, "Good Friday"); E(1, "Easter Monday"); on(5, 1, "Labour Day"); E(39, "Ascension Day"); E(50, "Whit Monday");
            on(10, 3, "German Unity Day"); xmas("Second Day of Christmas"); break;
        case "AT":
            on(1, 6, "Epiphany"); E(1, "Easter Monday"); on(5, 1, "National Holiday"); E(39, "Ascension Day"); E(50, "Whit Monday");
            E(60, "Corpus Christi"); on(8, 15, "Assumption Day"); on(10, 26, "National Day"); on(11, 1, "All Saints' Day");
            on(12, 8, "Immaculate Conception"); xmas("St. Stephen's Day"); break;
        case "FR":
            E(1, "Easter Monday"); on(5, 1, "Labour Day"); on(5, 8, "Victory in Europe Day"); E(39, "Ascension Day"); E(50, "Whit Monday");
            on(7, 14, "Bastille Day"); on(8, 15, "Assumption Day"); on(11, 1, "All Saints' Day"); on(11, 11, "Armistice Day"); xmas(""); break;
        case "BE":
            E(1, "Easter Monday"); on(5, 1, "Labour Day"); E(39, "Ascension Day"); E(50, "Whit Monday"); on(7, 21, "National Day");
            on(8, 15, "Assumption Day"); on(11, 1, "All Saints' Day"); on(11, 11, "Armistice Day"); xmas(""); break;
        case "NL":
            E(1, "Easter Monday"); on(4, new Date(y, 3, 27).getDay() === 0 ? 26 : 27, "King's Day"); E(39, "Ascension Day");
            E(50, "Whit Monday"); xmas("Second Day of Christmas"); break;
        case "ES":
            on(1, 6, "Epiphany"); E(-2, "Good Friday"); on(5, 1, "Labour Day"); on(8, 15, "Assumption Day"); on(10, 12, "National Day");
            on(11, 1, "All Saints' Day"); on(12, 6, "Constitution Day"); on(12, 8, "Immaculate Conception"); xmas(""); break;
        case "PT":
            E(-2, "Good Friday"); on(4, 25, "Freedom Day"); on(5, 1, "Labour Day"); E(60, "Corpus Christi"); on(6, 10, "Portugal Day");
            on(8, 15, "Assumption Day"); on(10, 5, "Republic Day"); on(11, 1, "All Saints' Day"); on(12, 1, "Restoration of Independence");
            on(12, 8, "Immaculate Conception"); xmas(""); break;
        case "IT":
            on(1, 6, "Epiphany"); E(1, "Easter Monday"); on(4, 25, "Liberation Day"); on(5, 1, "Labour Day"); on(6, 2, "Republic Day");
            on(8, 15, "Assumption Day"); on(11, 1, "All Saints' Day"); on(12, 8, "Immaculate Conception"); xmas("St. Stephen's Day"); break;
        case "PL":
            on(1, 6, "Epiphany"); E(1, "Easter Monday"); on(5, 1, "Labour Day"); on(5, 3, "Constitution Day"); E(60, "Corpus Christi");
            on(8, 15, "Assumption Day"); on(11, 1, "All Saints' Day"); on(11, 11, "Independence Day");
            if (y >= 2025) on(12, 24, "Christmas Eve"); xmas("Second Day of Christmas"); break;
        case "SE":
            on(1, 6, "Epiphany"); E(-2, "Good Friday"); E(1, "Easter Monday"); on(5, 1, "May Day"); E(39, "Ascension Day");
            on(6, 6, "National Day"); satFrom(6, 20, "Midsummer Day"); satFrom(10, 31, "All Saints' Day"); xmas("Second Day of Christmas"); break;
        case "FI":
            on(1, 6, "Epiphany"); E(-2, "Good Friday"); E(1, "Easter Monday"); on(5, 1, "May Day"); E(39, "Ascension Day");
            satFrom(6, 20, "Midsummer Day"); satFrom(10, 31, "All Saints' Day"); on(12, 6, "Independence Day"); xmas("St. Stephen's Day"); break;
        case "NO":
            E(-3, "Maundy Thursday"); E(-2, "Good Friday"); E(1, "Easter Monday"); on(5, 1, "Labour Day"); on(5, 17, "Constitution Day");
            E(39, "Ascension Day"); E(50, "Whit Monday"); xmas("Second Day of Christmas"); break;
        case "DK":
            E(-3, "Maundy Thursday"); E(-2, "Good Friday"); E(1, "Easter Monday"); E(39, "Ascension Day"); E(50, "Whit Monday");
            xmas("Second Day of Christmas"); break;
        case "MX":
            nth(2, 1, 1, "Constitution Day"); nth(3, 1, 3, "Benito Juárez's Birthday"); on(5, 1, "Labour Day"); on(9, 16, "Independence Day");
            nth(11, 1, 3, "Revolution Day"); xmas(""); break;
        case "BR":
            E(-2, "Good Friday"); on(4, 21, "Tiradentes Day"); on(5, 1, "Labour Day"); on(9, 7, "Independence Day"); on(10, 12, "Our Lady of Aparecida");
            on(11, 2, "All Souls' Day"); on(11, 15, "Republic Day"); if (y >= 2024) on(11, 20, "Black Awareness Day"); xmas(""); break;
        default:
            return [];
        }
        return out;
    }

    // ── the table ───────────────────────────────────────────────────────
    // kind: federal | observed | observance | dst | season
    property var _cache: ({})
    function tableForYear(y) {
        if (hol._cache[y]) return hol._cache[y];
        var rows = [];
        function add(dt, kind, name, note) {
            rows.push({ y: dt.getFullYear(), m: dt.getMonth(), d: dt.getDate(),
                        kind: kind, name: name, note: note || "" });
        }
        function fed(m, d, name) {
            var real = new Date(y, m, d), obs = hol.observed(y, m, d);
            add(real, "federal", name);
            // An observed day that lands in the previous year belongs to that
            // year's table (added there, below), never to this one.
            if (!hol.sameDay(real, obs) && obs.getFullYear() === y)
                add(obs, "observed", name + " (observed)");
        }
        var e = hol.easter(y), us = hol.country === "US";
        if (us) {
            // Federal holidays.
            fed(0, 1, "New Year's Day");
            add(hol.nthWeekday(y, 0, 1, 3), "federal", "Martin Luther King Jr. Day");
            add(hol.nthWeekday(y, 1, 1, 3), "federal", "Presidents' Day");
            add(hol.lastWeekday(y, 4, 1), "federal", "Memorial Day");
            fed(5, 19, "Juneteenth");
            fed(6, 4, "Independence Day");
            add(hol.nthWeekday(y, 8, 1, 1), "federal", "Labor Day");
            add(hol.nthWeekday(y, 9, 1, 2), "federal", "Columbus Day");
            fed(10, 11, "Veterans Day");
            var thanks = hol.nthWeekday(y, 10, 4, 4);
            add(thanks, "federal", "Thanksgiving");
            fed(11, 25, "Christmas Day");
            // New Year's Day of NEXT year can be observed on 31 December of this one.
            var nyObs = hol.observed(y + 1, 0, 1);
            if (nyObs.getFullYear() === y) add(nyObs, "observed", "New Year's Day (observed)");
        } else {
            var pub = hol.publicRows(hol.country, y);
            for (var p = 0; p < pub.length; p++) add(pub[p][0], "federal", pub[p][1]);
        }
        // one that is a public holiday here (Good Friday, St. Patrick's Day in Ireland) is not listed a second time
        function obs(dt, name) {
            for (var q = 0; q < rows.length; q++)
                if (rows[q].kind === "federal" && rows[q].name === name) return;
            add(dt, "observance", name);
        }

        // Observances kept in many countries.
        obs(new Date(y, 1, 14), "Valentine's Day");
        obs(new Date(y, 2, 17), "St. Patrick's Day");
        obs(new Date(y, 3, 1), "April Fools' Day");
        obs(hol.plusDays(e, -2), "Good Friday");
        obs(e, "Easter Sunday");
        obs(new Date(y, 3, 22), "Earth Day");
        obs(new Date(y, 9, 31), "Halloween");
        obs(new Date(y, 11, 24), "Christmas Eve");
        obs(new Date(y, 11, 31), "New Year's Eve");
        // Observances of the United States (Mother's Day, for one, is another date elsewhere).
        if (us) {
            obs(new Date(y, 1, 2), "Groundhog Day");
            obs(hol.taxDay(y), "Tax Day");
            obs(new Date(y, 4, 5), "Cinco de Mayo");
            obs(hol.nthWeekday(y, 4, 0, 2), "Mother's Day");
            obs(new Date(y, 5, 14), "Flag Day");
            obs(hol.nthWeekday(y, 5, 0, 3), "Father's Day");
            obs(new Date(y, 8, 11), "Patriot Day");
            if (y % 2 === 0)
                obs(hol.plusDays(hol.nthWeekday(y, 10, 1, 1), 1), "Election Day");
            obs(hol.plusDays(thanks, 1), "Black Friday");
            obs(hol.plusDays(thanks, 4), "Cyber Monday");
            obs(new Date(y, 11, 7), "Pearl Harbor Remembrance Day");
        }

        // Daylight saving, as this machine's time zone has it.
        var ch = hol.dstChanges(y);
        for (var i = 0; i < ch.length; i++) {
            var hrs = ch[i].minutes === 60 ? "1 hour" : ch[i].minutes + " minutes";
            add(ch[i].date, "dst",
                ch[i].forward ? "Daylight saving time begins" : "Daylight saving time ends",
                ch[i].forward ? "Clocks go forward " + hrs : "Clocks go back " + hrs);
        }

        // Seasons, at the real instant, in local time.
        var names = ["Spring equinox", "Summer solstice", "Autumn equinox", "Winter solstice"];
        var subs = ["First day of spring", "First day of summer", "First day of autumn", "First day of winter"];
        for (var s = 0; s < 4; s++) {
            var inst = hol.seasonInstant(y, s);
            add(new Date(inst.getFullYear(), inst.getMonth(), inst.getDate()), "season", names[s],
                subs[s] + " · " + Qt.formatTime(inst, Prefs.timeFmt));
        }

        rows.sort(function (a, b) { return (a.m * 40 + a.d) - (b.m * 40 + b.d); });
        var byDay = {};
        for (var r = 0; r < rows.length; r++) {
            var key = rows[r].m * 40 + rows[r].d;
            if (!byDay[key]) byDay[key] = [];
            byDay[key].push(rows[r]);
        }
        rows.byDay = byDay;
        hol._cache[y] = rows;
        return rows;
    }

    function forDay(y, m, d) {
        var rows = hol.tableForYear(y).byDay[m * 40 + d] || [];
        if (hol.mode === "all" || rows.length === 0) return rows;
        var out = [];
        for (var i = 0; i < rows.length; i++)
            if (hol.shown(rows[i].kind)) out.push(rows[i]);
        return out;
    }
    function namesForDay(y, m, d) {
        var list = hol.forDay(y, m, d), names = [];
        for (var i = 0; i < list.length; i++) names.push(list[i].name);
        return names;
    }
    function hasKind(y, m, d, kind) {
        var list = hol.forDay(y, m, d);
        for (var i = 0; i < list.length; i++)
            if (list[i].kind === kind) return true;
        return false;
    }
    function hasAny(y, m, d) { return hol.forDay(y, m, d).length > 0; }

    // The next `n` days of note on or after `from` (a Date), reaching into the
    // following year. `daysAway` is whole days from `from`'s date.
    function upcoming(from, n) {
        var out = [];
        var y0 = from.getFullYear();
        var start = new Date(y0, from.getMonth(), from.getDate()).getTime();
        for (var y = y0; y <= y0 + 1 && out.length < n; y++) {
            var rows = hol.tableForYear(y);
            for (var i = 0; i < rows.length && out.length < n; i++) {
                var t = new Date(rows[i].y, rows[i].m, rows[i].d).getTime();
                if (t < start || !hol.shown(rows[i].kind)) continue;
                out.push({ y: rows[i].y, m: rows[i].m, d: rows[i].d, kind: rows[i].kind,
                           name: rows[i].name, note: rows[i].note,
                           daysAway: Math.round((t - start) / 86400000) });
            }
        }
        return out;
    }
}
