.pragma library
// CalcUnits.js — the Calculator's unit converter. Pure tables and arithmetic: no network, no process.
//
// Every linear unit carries `f`, its size in the category's BASE unit (value_in_base = value × f).
// Temperature is affine, so each of its units carries `to(x)` / `from(x)` through KELVIN instead.
//
// CURRENCY has no table here on purpose. Exchange rates are live data and this system has no rates
// feed, so nothing is invented or hard-coded: `currencyCategory(feed)` builds the category from a feed
// the caller hands in, and returns a category with NO units (and `needsFeed: true`) when there is none.
//   feed = { base: "EUR", asOf: "2026-11-27", source: "name of the provider",
//            rates: { USD: 1.0873, GBP: 0.8341, ... } }        // units of that currency per ONE base
// The Calculator reads such a feed from ~/.cache/nyxus/rates.json if something puts one there.

function lin(id, sym, name, f) { return { id: id, sym: sym, name: name, f: f }; }

var CATEGORIES = [
    { id: "length", name: "Length", base: "m", from: "mi", to: "km", units: [
        lin("nm", "nm", "Nanometres", 1e-9), lin("um", "\u00B5m", "Micrometres", 1e-6),
        lin("mm", "mm", "Millimetres", 1e-3), lin("cm", "cm", "Centimetres", 1e-2),
        lin("m", "m", "Metres", 1), lin("km", "km", "Kilometres", 1e3),
        lin("in", "in", "Inches", 0.0254), lin("ft", "ft", "Feet", 0.3048),
        lin("yd", "yd", "Yards", 0.9144), lin("mi", "mi", "Miles", 1609.344),
        lin("nmi", "nmi", "Nautical miles", 1852), lin("au", "au", "Astronomical units", 149597870700),
        lin("ly", "ly", "Light-years", 9460730472580800) ] },
    { id: "mass", name: "Mass", base: "kg", from: "lb", to: "kg", units: [
        lin("ug", "\u00B5g", "Micrograms", 1e-9), lin("mg", "mg", "Milligrams", 1e-6),
        lin("g", "g", "Grams", 1e-3), lin("kg", "kg", "Kilograms", 1),
        lin("t", "t", "Tonnes", 1000), lin("oz", "oz", "Ounces", 0.028349523125),
        lin("lb", "lb", "Pounds", 0.45359237), lin("st", "st", "Stone", 6.35029318),
        lin("ston", "US ton", "Short tons (US)", 907.18474), lin("lton", "UK ton", "Long tons (UK)", 1016.0469088),
        lin("ct", "ct", "Carats", 0.0002) ] },
    { id: "temp", name: "Temp", base: "k", from: "f", to: "c", affine: true, units: [
        { id: "c", sym: "\u00B0C", name: "Celsius", to: function (x) { return x + 273.15; }, from: function (k) { return k - 273.15; } },
        { id: "f", sym: "\u00B0F", name: "Fahrenheit", to: function (x) { return (x - 32) * 5 / 9 + 273.15; }, from: function (k) { return (k - 273.15) * 9 / 5 + 32; } },
        { id: "k", sym: "K", name: "Kelvin", to: function (x) { return x; }, from: function (k) { return k; } },
        { id: "r", sym: "\u00B0R", name: "Rankine", to: function (x) { return x * 5 / 9; }, from: function (k) { return k * 9 / 5; } } ] },
    { id: "area", name: "Area", base: "m2", from: "ac", to: "m2", units: [
        lin("mm2", "mm\u00B2", "Square millimetres", 1e-6), lin("cm2", "cm\u00B2", "Square centimetres", 1e-4),
        lin("m2", "m\u00B2", "Square metres", 1), lin("ha", "ha", "Hectares", 1e4),
        lin("km2", "km\u00B2", "Square kilometres", 1e6), lin("in2", "in\u00B2", "Square inches", 0.00064516),
        lin("ft2", "ft\u00B2", "Square feet", 0.09290304), lin("yd2", "yd\u00B2", "Square yards", 0.83612736),
        lin("ac", "ac", "Acres", 4046.8564224), lin("mi2", "mi\u00B2", "Square miles", 2589988.110336) ] },
    { id: "volume", name: "Volume", base: "l", from: "gal", to: "l", units: [
        lin("ml", "mL", "Millilitres", 1e-3), lin("l", "L", "Litres", 1),
        lin("m3", "m\u00B3", "Cubic metres", 1000), lin("tsp", "tsp", "Teaspoons (US)", 0.00492892159375),
        lin("tbsp", "tbsp", "Tablespoons (US)", 0.01478676478125), lin("floz", "fl oz", "Fluid ounces (US)", 0.0295735295625),
        lin("cup", "cup", "Cups (US)", 0.2365882365), lin("pt", "pt", "Pints (US)", 0.473176473),
        lin("qt", "qt", "Quarts (US)", 0.946352946), lin("gal", "gal", "Gallons (US)", 3.785411784),
        lin("igal", "imp gal", "Gallons (UK)", 4.54609), lin("in3", "in\u00B3", "Cubic inches", 0.016387064),
        lin("ft3", "ft\u00B3", "Cubic feet", 28.316846592) ] },
    { id: "speed", name: "Speed", base: "ms", from: "kmh", to: "mph", units: [
        lin("ms", "m/s", "Metres per second", 1), lin("kmh", "km/h", "Kilometres per hour", 1 / 3.6),
        lin("mph", "mph", "Miles per hour", 0.44704), lin("kn", "kn", "Knots", 1852 / 3600),
        lin("fts", "ft/s", "Feet per second", 0.3048), lin("mach", "Mach", "Mach (sea level, 15\u00B0C)", 340.294),
        lin("c", "c", "Speed of light", 299792458) ] },
    { id: "data", name: "Data", base: "b", from: "gb", to: "mb", units: [
        lin("b", "bit", "Bits", 1), lin("B", "B", "Bytes", 8),
        lin("kb", "kB", "Kilobytes (1000)", 8e3), lin("mb", "MB", "Megabytes (1000\u00B2)", 8e6),
        lin("gb", "GB", "Gigabytes (1000\u00B3)", 8e9), lin("tb", "TB", "Terabytes (1000\u2074)", 8e12),
        lin("pb", "PB", "Petabytes (1000\u2075)", 8e15),
        lin("kib", "KiB", "Kibibytes (1024)", 8 * 1024), lin("mib", "MiB", "Mebibytes (1024\u00B2)", 8 * 1048576),
        lin("gib", "GiB", "Gibibytes (1024\u00B3)", 8 * 1073741824), lin("tib", "TiB", "Tebibytes (1024\u2074)", 8 * 1099511627776),
        lin("kbit", "kbit", "Kilobits", 1e3), lin("mbit", "Mbit", "Megabits", 1e6), lin("gbit", "Gbit", "Gigabits", 1e9) ] },
    { id: "time", name: "Time", base: "s", from: "h", to: "min", units: [
        lin("ns", "ns", "Nanoseconds", 1e-9), lin("us", "\u00B5s", "Microseconds", 1e-6),
        lin("ms", "ms", "Milliseconds", 1e-3), lin("s", "s", "Seconds", 1),
        lin("min", "min", "Minutes", 60), lin("h", "h", "Hours", 3600),
        lin("d", "d", "Days", 86400), lin("wk", "wk", "Weeks", 604800),
        lin("mo", "mo", "Months (30.4375 d)", 2629800), lin("yr", "yr", "Years (365.25 d)", 31557600),
        lin("dec", "dec", "Decades", 315576000) ] },
    { id: "energy", name: "Energy", base: "j", from: "kcal", to: "kj", units: [
        lin("j", "J", "Joules", 1), lin("kj", "kJ", "Kilojoules", 1e3), lin("mj", "MJ", "Megajoules", 1e6),
        lin("cal", "cal", "Calories (thermochemical)", 4.184), lin("kcal", "kcal", "Kilocalories (food Calories)", 4184),
        lin("wh", "Wh", "Watt-hours", 3600), lin("kwh", "kWh", "Kilowatt-hours", 3.6e6),
        lin("btu", "BTU", "British thermal units", 1055.05585262), lin("ev", "eV", "Electronvolts", 1.602176634e-19),
        lin("ftlb", "ft\u00B7lbf", "Foot-pounds", 1.3558179483314004) ] },
    { id: "pressure", name: "Pressure", base: "pa", from: "psi", to: "bar", units: [
        lin("pa", "Pa", "Pascals", 1), lin("kpa", "kPa", "Kilopascals", 1e3), lin("mpa", "MPa", "Megapascals", 1e6),
        lin("bar", "bar", "Bar", 1e5), lin("mbar", "mbar", "Millibar", 100),
        lin("atm", "atm", "Atmospheres", 101325), lin("psi", "psi", "Pounds per square inch", 6894.757293168),
        lin("mmhg", "mmHg", "Millimetres of mercury", 133.322387415), lin("inhg", "inHg", "Inches of mercury", 3386.389),
        lin("torr", "Torr", "Torr", 101325 / 760) ] },
    { id: "angle", name: "Angle", base: "rad", from: "deg", to: "rad", units: [
        lin("deg", "\u00B0", "Degrees", Math.PI / 180), lin("rad", "rad", "Radians", 1),
        lin("grad", "grad", "Gradians", Math.PI / 200), lin("arcmin", "\u2032", "Arcminutes", Math.PI / 10800),
        lin("arcsec", "\u2033", "Arcseconds", Math.PI / 648000), lin("turn", "turn", "Turns", 2 * Math.PI) ] }
];

// ISO 4217 names, for labelling a feed's codes. These are NAMES, not rates; a code the feed brings that
// is not listed here is still usable and is shown by its code alone.
var CURRENCY_NAMES = {
    USD: "US dollar", EUR: "Euro", GBP: "Pound sterling", JPY: "Japanese yen", CHF: "Swiss franc",
    CAD: "Canadian dollar", AUD: "Australian dollar", NZD: "New Zealand dollar", CNY: "Chinese yuan",
    HKD: "Hong Kong dollar", SGD: "Singapore dollar", SEK: "Swedish krona", NOK: "Norwegian krone",
    DKK: "Danish krone", PLN: "Polish zloty", CZK: "Czech koruna", HUF: "Hungarian forint",
    INR: "Indian rupee", KRW: "South Korean won", MXN: "Mexican peso", BRL: "Brazilian real",
    ZAR: "South African rand", TRY: "Turkish lira", ILS: "Israeli shekel", AED: "UAE dirham",
    THB: "Thai baht", IDR: "Indonesian rupiah", MYR: "Malaysian ringgit", PHP: "Philippine peso",
    RON: "Romanian leu", BGN: "Bulgarian lev", ISK: "Icelandic kr\u00F3na"
};

// Build the currency category from a feed. No feed (or an empty one) -> no units, needsFeed true.
function currencyCategory(feed) {
    var cat = { id: "currency", name: "Currency", base: "", from: "", to: "", units: [], needsFeed: true, currency: true };
    if (!feed || !feed.base || !feed.rates) return cat;
    var base = String(feed.base).toUpperCase(), units = [], seen = {};
    function add(code, perBase) {
        code = String(code).toUpperCase();
        perBase = Number(perBase);
        if (seen[code] || !(perBase > 0) || !isFinite(perBase)) return;
        seen[code] = true;
        units.push({ id: code, sym: code, name: CURRENCY_NAMES[code] || code, f: 1 / perBase });
    }
    add(base, 1);
    for (var k in feed.rates) add(k, feed.rates[k]);
    if (units.length < 2) return cat;
    units.sort(function (a, b) { return a.id < b.id ? -1 : a.id > b.id ? 1 : 0; });
    cat.units = units;
    cat.needsFeed = false;
    cat.base = base;
    cat.asOf = feed.asOf ? String(feed.asOf) : "";
    cat.source = feed.source ? String(feed.source) : "";
    var has = function (c) { return seen[c] === true; };
    cat.from = has("USD") && base !== "USD" ? "USD" : base;
    cat.to = has("EUR") && cat.from !== "EUR" ? "EUR" : (units[0].id === cat.from ? units[1].id : units[0].id);
    return cat;
}

function categories(feed) {
    return CATEGORIES.concat([currencyCategory(feed)]);
}

function find(cats, id) {
    for (var i = 0; i < cats.length; i++) if (cats[i].id === id) return cats[i];
    return null;
}

function unit(cat, id) {
    if (!cat) return null;
    for (var i = 0; i < cat.units.length; i++) if (cat.units[i].id === id) return cat.units[i];
    return null;
}

function toBase(u, x) { return u.to ? u.to(x) : x * u.f; }
function fromBase(u, b) { return u.from ? u.from(b) : b / u.f; }

// convert(cat, "mi", "km", 5) -> 8.04672; null if either unit is unknown
function convert(cat, fromId, toId, x) {
    var a = unit(cat, fromId), b = unit(cat, toId);
    if (!a || !b || !isFinite(x)) return null;
    return fromBase(b, toBase(a, x));
}

// every unit of the category, for a "see it in everything" list
function table(cat, fromId, x) {
    var a = unit(cat, fromId), rows = [];
    if (!a || !isFinite(x)) return rows;
    var b = toBase(a, x);
    for (var i = 0; i < cat.units.length; i++) {
        var u = cat.units[i];
        rows.push({ id: u.id, sym: u.sym, name: u.name, value: fromBase(u, b) });
    }
    return rows;
}
