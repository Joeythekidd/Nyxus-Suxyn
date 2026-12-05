.pragma library
// AboutModel.js — the About page's collector output and figures, as pure data (Q-038 / set-about).
// No QML, no I/O: SetPageAbout feeds it the collector's text and shows what comes back.

// "key<TAB>value" lines to a map. Blank values and lines with no key are dropped.
function parse(text) {
    var next = {};
    var lines = String(text || "").split("\n");
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i];
        if (line.length === 0) continue;
        var tab = line.indexOf("\t");
        if (tab <= 0) continue;
        var v = line.substring(tab + 1).trim();
        if (v !== "") next[line.substring(0, tab)] = v;
    }
    return next;
}

// 1023671603200 -> "953.4 GiB"; bad input -> "".
function bytes(n) {
    var v = Number(n);
    if (!isFinite(v) || v < 0 || String(n).trim() === "") return "";
    var u = ["B", "KiB", "MiB", "GiB", "TiB", "PiB"], i = 0;
    while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
    return (i === 0 ? String(Math.round(v)) : v.toFixed(v >= 100 ? 0 : 1)) + " " + u[i];
}

// Whole-number percent used, clamped 0..100; unknown -> -1.
function percentUsed(total, used) {
    var t = Number(total), u = Number(used);
    if (!isFinite(t) || !isFinite(u) || t <= 0 || u < 0) return -1;
    return Math.max(0, Math.min(100, Math.round(u * 100 / t)));
}

// Storage sentence for the row's caption, "812 GiB used of 953 GiB · 166 GiB free", or "".
function storageLine(f) {
    var t = bytes(f.storage_total), u = bytes(f.storage_used), a = bytes(f.storage_free);
    if (t === "" || u === "") return "";
    return u + " used of " + t + (a !== "" ? " · " + a + " free" : "");
}

// "2026-09-02 19:25:07.4 -0400" -> "2 Sep 2026"; unknown -> "".
function installDate(raw) {
    var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(raw || ""));
    if (!m) return "";
    var mon = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][parseInt(m[2], 10) - 1];
    if (!mon) return "";
    return parseInt(m[3], 10) + " " + mon + " " + m[1];
}

// Firmware caption: "Vendor version, date", whatever of it is known.
function firmwareLine(f) {
    var a = [f.bios_vendor, f.bios_version].filter(function (s) { return !!s; }).join(" ");
    return [a, f.bios_date].filter(function (s) { return !!s; }).join(" · ");
}

// Obvious placeholders firmware writers leave in the serial field are not serials.
function realSerial(s) {
    var v = String(s || "").trim();
    if (v === "") return "";
    if (/^(to be filled by o\.?e\.?m\.?|default string|none|n\/a|not specified|system serial number|0+|123456789.*)$/i.test(v)) return "";
    return v;
}

// Open-source components the desktop is built from, shown on the Licences card.
function components() {
    return [
        { name: "Quickshell",  licence: "LGPL-3.0", what: "the shell: taskbar, Start, panels, this window" },
        { name: "Qt",          licence: "LGPL-3.0 / GPL", what: "the toolkit everything is drawn with" },
        { name: "Hyprland",    licence: "BSD-3-Clause", what: "the compositor: windows, workspaces, input" },
        { name: "Inter",       licence: "OFL-1.1", what: "the typeface" },
        { name: "Linux",       licence: "GPL-2.0", what: "the kernel" },
        { name: "Arch Linux",  licence: "various", what: "the base system and its packages" }
    ];
}
