// SetIcons.js — ONE icon source for Settings (redesign build phase, 2026-11-28).
//
// GRAMMAR 9b/9d: every icon on a surface is one family, and above 20 px that family is the DISC:
// dark ground, the rose-to-cyan ring, a white outline glyph. The approved Settings renders
// (.preview-home/shots/StSettings*.png) put a 32 px disc on every row and a 22 px disc on every
// index entry. The live rows had three other things instead: a ring-less 20 px glyph, a
// Font Awesome character on an etched plate, or (452 of 598 rows) nothing.
//
// So a row's icon is resolved here, in this order:
//   1. a DRAWN disc: one of the redrawn icons (st-icons/, ported from the preview) or one of the
//      NYXUS-Dark discs, when the row names one (`disc`) or its glyph has a drawn counterpart;
//   2. otherwise a disc GENERATED around the house glyph set (NyxIcons.js, the 88 line glyphs):
//      the same circle, the same ring, the same stroke colour, with that glyph inside.
// The glyph itself comes from the row's own `icon`, else its old Font Awesome `glyph` (mapped
// below, one for one), else the words of its title, else the page's own glyph. Nothing is ever
// left as a bare letter, and nothing comes from a second icon family.
.pragma library
.import "NyxIcons.js" as Icons
.import "SetDiscArt.js" as Art

// the redrawn discs that exist as files in st-icons/
var DRAWN = ["accessibility", "airplane-mode", "applications-all", "computer-laptop", "go-home",
             "network-vpn", "network-wired-disconnected", "network-wireless",
             "network-wireless-encrypted", "nyxus-netusage", "preferences-system-bluetooth",
             "st-scale", "system-lock-screen", "view-refresh", "weather-clear-night"];

// the discs the house icon theme (NYXUS-Dark) draws itself. A name NOT in this list would be
// answered by an inherited theme (Papirus, Adwaita) with an icon from another family, so only
// these are ever asked of the theme.
var HOUSE = ["preferences-system", "preferences-desktop-theme", "preferences-desktop-display",
             "preferences-desktop-locale", "preferences-desktop-wallpaper", "preferences-desktop-screensaver",
             "preferences-desktop", "security-high", "system-software-update", "system-software-install",
             "user-info", "help-about", "drive-harddisk", "drive-removable-media", "dialog-information",
             "dialog-warning", "dialog-error", "dialog-question", "utilities-terminal",
             "utilities-system-monitor", "system-search", "system-shutdown", "system-run",
             "applications-development", "tools-report-bug", "computer", "edit-find"];

// house glyph -> the drawn disc for that subject (a redrawn st-icon or a NYXUS-Dark disc)
// NOT in this table: "net". The traffic-arrows disc (nyxus-netusage) is the Network SECTION's mark:
// it is drawn larger and two-tone, and belongs to the index entry and the section's own rows that
// name it (`disc:`). An ordinary row about addresses or settings that resolves to the "net" glyph
// gets the generated glyph at the same size and weight as its neighbours (the both-looks verifier
// failed the Network page twice on the section mark standing on ordinary rows).
var GLYPH_DISC = {
    "home": "go-home", "bt": "preferences-system-bluetooth", "wifi": "network-wireless",
    "apps": "applications-all", "access": "accessibility",
    "moon": "weather-clear-night", "refresh": "view-refresh", "zoom": "st-scale",
    "gear": "preferences-system", "brush": "preferences-desktop-theme", "display": "preferences-desktop-display",
    "shield": "security-high", "shieldok": "security-high", "user": "user-info", "help": "help-about",
    "info": "dialog-information", "disk": "drive-harddisk",
    "usb": "drive-removable-media", "term": "utilities-terminal", "search": "system-search",
    "power": "system-shutdown", "code": "applications-development", "img": "preferences-desktop-wallpaper",
    "lock": "system-lock-screen"
};
// Settings categories -> the disc in the approved index (StWindow.qml `index`)
var CATEGORY_DISC = {
    "": "go-home", "system": "preferences-system", "devices": "preferences-system-bluetooth",
    "network": "nyxus-netusage", "personal": "preferences-desktop-theme", "apps": "applications-all",
    "accounts": "user-info", "time": "preferences-desktop-locale", "access": "accessibility",
    "privacy": "security-high", "updates": "system-software-update", "about": "help-about"
};
var CATEGORY_GLYPH = {
    "": "home", "system": "display", "devices": "bt", "network": "wifi", "personal": "brush",
    "apps": "apps", "accounts": "user", "time": "clock", "access": "access", "privacy": "shield",
    "updates": "refresh", "about": "info", "developer": "code"
};

// the Font Awesome characters the pages used, each to the house glyph that means the same thing
var FA = {
    "f071": "warn", "f05a": "info", "f017": "clock", "f021": "refresh", "f084": "key", "f1da": "clock",
    "f002": "search", "f013": "gear", "f067": "plus", "f0ac": "globe", "f108": "display", "f0c5": "clip",
    "f3ed": "shield", "f233": "chip", "f796": "net", "f2db": "chip", "f11c": "kb", "f130": "sound",
    "f120": "term", "f109": "display", "f03e": "img", "f2ea": "refresh", "f0a0": "disk", "f0e7": "bolt",
    "f070": "eye", "002b": "plus", "f2f1": "refresh", "f0b0": "filter", "f1eb": "wifi", "f0e8": "net",
    "f6ff": "net", "f505": "shield", "f03d": "cam", "f02e": "info", "f53f": "brush", "f009": "grid",
    "f26c": "display", "f21e": "heart", "f56d": "dl", "f135": "bolt", "f030": "cam", "f07c": "folder",
    "f2f9": "refresh", "f0c7": "disk", "f0c3": "code", "f05e": "warn", "f031": "type", "f240": "battery",
    "f15b": "note", "f2ed": "trash", "f1ab": "globe", "f133": "cal", "f062": "up", "f072": "share",
    "f3fd": "bolt", "f3c5": "globe", "f624": "drop", "f00c": "check", "f519": "wifi", "f56f": "dl",
    "f1e6": "bolt", "f011": "power", "f186": "moon", "f2dc": "snow", "f466": "box", "f15c": "log",
    "f1f8": "trash", "f1b3": "box", "f1b2": "box", "f200": "grid", "f07b": "folder", "f1c0": "disk",
    "f119": "info", "f028": "sound", "f1f6": "bell", "f1fc": "brush", "f538": "chip", "f17c": "term"
};
// a row that never had an icon: the first of these words found in its title decides
var WORDS = [
    ["wi-fi", "wifi"], ["wifi", "wifi"], ["hotspot", "wifi"], ["bluetooth", "bt"], ["paired", "bt"],
    ["ethernet", "net"], ["network", "net"], ["vpn", "shield"], ["firewall", "shield"], ["dns", "globe"],
    ["proxy", "globe"], ["airplane", "share"], ["night", "moon"], ["brightness", "sun"],
    ["resolution", "display"], ["refresh", "refresh"], ["scale", "zoom"], ["display", "display"],
    ["screen", "display"], ["monitor", "display"], ["volume", "sound"], ["microphone", "sound"],
    ["sound", "sound"], ["audio", "sound"], ["output", "sound"], ["input", "sound"], ["music", "music"],
    ["lyrics", "music"], ["notif*", "bell"], ["disturb", "bell"],
    ["password", "key"], ["passkey", "key"], ["encrypt*", "key"], ["sign-in", "key"], ["lock", "lock"],
    ["security", "shield"], ["privacy", "shield"], ["permission", "shield"], ["protect*", "shield"], ["camera", "cam"],
    ["keyboard", "kb"], ["keys", "kb"], ["shortcut", "kb"], ["super", "kb"], ["typing", "kb"],
    ["layout", "kb"], ["variant", "kb"], ["repeat", "refresh"], ["delay", "clock"], ["rate", "bolt"], ["pointer", "cur"], ["cursor", "cur"], ["mouse", "mouse"],
    ["touchpad", "mouse"], ["scroll", "mouse"], ["printer", "printer"], ["scanner", "printer"],
    ["usb", "usb"], ["removable", "usb"], ["drive", "disk"], ["disk", "disk"], ["storage", "disk"],
    ["backup", "disk"], ["snapshot", "disk"], ["trash", "trash"], ["package", "box"], ["flatpak", "box"],
    ["update", "refresh"], ["firmware", "chip"], ["hardware", "chip"], ["processor", "chip"],
    ["memory", "chip"], ["machine", "chip"], ["kernel", "term"], ["terminal", "term"], ["shell", "term"],
    ["battery", "battery"], ["power", "power"], ["sleep", "moon"], ["awake", "eye"], ["lid", "display"],
    ["speed", "bolt"], ["motion", "wind"], ["animat*", "wind"], ["blur", "layers"], ["layer", "layers"],
    ["theme", "brush"], ["look", "brush"], ["paint", "brush"], ["colour", "brush"], ["color", "brush"],
    ["wallpaper", "img"], ["picture", "img"], ["sky", "globe"],
    ["planet", "globe"], ["earth", "globe"], ["widget", "widget"], ["weather", "cloud"],
    ["clock", "clock"], ["time", "clock"], ["date", "cal"], ["seconds", "clock"], ["zone", "globe"],
    ["language", "globe"], ["format", "cal"], ["font", "type"], ["text", "type"], ["size", "zoom"],
    ["start", "apps"], ["menu", "apps"], ["app", "apps"], ["taskbar", "win"], ["bar", "win"],
    ["window", "win"], ["desktop", "win"], ["account", "user"], ["user", "user"], ["icc", "brush"],
    ["administrator", "user"], ["name", "pen"], ["rename", "pen"], ["note", "note"], ["sticky", "note"],
    ["clipboard", "clip"], ["copy", "clip"], ["folder", "folder"], ["file", "folder"], ["log", "log"],
    ["phone", "phone"], ["shar*", "share"], ["device", "usb"], ["search", "search"], ["find", "search"],
    ["filter", "filter"], ["help", "help"], ["about", "info"], ["system", "gear"], ["preview", "eye"],
    ["hide", "eye"], ["show", "eye"], ["confirm", "check"], ["reset", "refresh"], ["reload", "refresh"],
    ["temperature", "temp"], ["warmth", "temp"], ["when", "clock"], ["schedule", "clock"], ["hours", "clock"],
    ["orientation", "refresh"], ["rotat*", "refresh"], ["sync", "bolt"], ["mirror", "layers"], ["arrange", "grid"],
    ["mode", "filter"], ["host", "globe"], ["port", "net"], ["gateway", "net"], ["address", "net"],
    ["hotspot", "wifi"], ["fan", "wind"], ["accessib*", "access"], ["contrast", "access"],
    // second pass (2026-11-28, after the page sweep): rows that were falling back to their page's glyph
    ["trigonometry", "calc"], ["thousands", "calc"], ["digits", "calc"], ["numbers", "calc"], ["calculator", "calc"],
    ["answer", "clip"], ["warn", "warn"], ["alert", "warn"], ["error*", "warn"], ["danger", "warn"], ["poll", "clock"],
    ["every", "clock"], ["interval", "clock"], ["history", "clock"], ["recent", "clock"], ["uptime", "clock"],
    ["range", "clock"], ["autosave", "dl"], ["save", "dl"], ["install*", "dl"], ["download*", "dl"], ["import", "dl"],
    ["write", "pen"], ["edit", "pen"], ["sidebar", "list"], ["queue", "list"], ["job*", "list"], ["list", "list"],
    ["mixes", "music"], ["library", "music"], ["resume", "play"], ["playback", "play"], ["video", "play"],
    ["startup", "play"], ["autostart", "play"], ["photos", "img"], ["thumbnail*", "img"], ["pdf", "book"],
    ["document*", "book"], ["reader", "book"], ["browser", "globe"], ["email", "note"], ["default*", "star"],
    ["featured", "star"], ["mark", "star"], ["store", "bag"], ["aur", "box"], ["sources", "box"], ["plugin*", "box"],
    ["include", "plus"], ["add", "plus"], ["graph", "log"], ["journal", "log"], ["diagnostic*", "log"], ["lines", "log"],
    ["core", "chip"], ["cpu", "chip"], ["tpm", "chip"], ["gpu", "chip"], ["units", "temp"], ["unit", "gear"],
    ["service*", "gear"], ["daemon", "gear"], ["backend", "gear"], ["priority", "filter"], ["strength", "bolt"],
    ["performance", "bolt"], ["profile", "bolt"], ["acceleration", "bolt"], ["filament*", "layers"], ["ladder", "layers"],
    ["panel", "win"], ["corners", "win"], ["edges", "win"], ["session*", "win"], ["compositor", "win"],
    ["room*", "grid"], ["grid", "grid"], ["map", "globe"], ["location", "globe"], ["region", "globe"], ["locale", "globe"],
    ["health", "heart"], ["checks", "check"], ["allowed", "check"], ["secure", "shield"], ["posture", "shield"],
    ["fingerprint", "key"], ["face", "user"], ["clear", "trash"], ["wipe", "trash"], ["remove", "trash"],
    ["idle", "moon"], ["screensaver", "moon"], ["pair*", "bt"], ["send", "share"], ["browse", "folder"],
    ["where", "folder"], ["cycles", "refresh"], ["charge", "battery"], ["charging", "battery"], ["saver", "battery"],
    ["tap", "mouse"], ["natural", "mouse"], ["buttons", "mouse"], ["swap", "mouse"], ["focus", "eye"], ["visible", "eye"],
    ["style", "grid"], ["living", "wind"], ["preview", "eye"], ["magma", "sun"], ["glacier", "snow"], ["chips", "widget"], ["schema", "code"], ["migration", "code"],
    ["build", "code"], ["version", "info"], ["report", "note"], ["boot", "power"], ["incoming", "down"],
    ["reduce", "wind"], ["switch", "refresh"], ["walking", "up"], ["open", "folder"]
];

function faGlyph(ch) {
    var s = String(ch || "");
    if (s === "") return "";
    var cp = ("0000" + s.charCodeAt(0).toString(16)).slice(-4);
    return FA[cp] || "";
}
// A word counts where it STARTS a word of the title ("name" in "Computer name", not in "unnamed"),
// and of the words that do, the one that comes LAST in the title wins: titles are written
// qualifier-first ("Screen lock", "Night light schedule"), so the last word is the subject.
function wordGlyph(title) {
    var t = " " + String(title || "").toLowerCase().replace(/[^a-z0-9-]+/g, " ") + " ";
    if (t.trim() === "") return "";
    var best = "", at = -1;
    for (var i = 0; i < WORDS.length; i++) {
        var w = WORDS[i][0], stem = w.charAt(w.length - 1) === "*";
        if (stem) w = w.substring(0, w.length - 1);
        var k = t.lastIndexOf(" " + w);
        if (k < 0) continue;
        if (!stem) {
            // the whole word, or its plural: "app" is not "apply", "name" is not "named"
            var after = t.substring(k + 1 + w.length, k + 3 + w.length);
            if (!(after.charAt(0) === " " || after === "s " || after === "es"))
                continue;
        }
        if (k > at) { at = k; best = WORDS[i][1]; }
    }
    return best;
}
// the house glyph for a row: its own icon, its old font glyph, its title, then the page's
function pick(icon, fa, title, pageGlyph) {
    var g = String(icon || "");
    if (g !== "" && Icons.ICONS[g]) return g;
    g = faGlyph(fa);            if (g !== "") return g;
    g = wordGlyph(title);       if (g !== "") return g;
    g = String(pageGlyph || ""); if (g !== "" && Icons.ICONS[g]) return g;
    return "gear";
}
function isDrawn(name) { return DRAWN.indexOf(String(name)) >= 0; }
function isHouse(name) { return HOUSE.indexOf(String(name)) >= 0; }
// Where the house theme keeps each of those. The FILE is named rather than asked of the icon
// provider: "drive-harddisk" exists twice in NYXUS-Dark (the disc under apps/, a filled drive
// under devices/) and the provider answered with the wrong one on the live desktop.
var HOUSE_DIR = { "edit-find": "actions", "computer": "devices", "dialog-warning": "status", "dialog-question": "status" };
function houseFile(name) {
    return "file:///usr/share/icons/NYXUS-Dark/scalable/" + (HOUSE_DIR[name] || "apps") + "/" + name + ".svg";
}

// ---- the generated disc --------------------------------------------------------------------------
// The circle, the ring and the stroke are the redrawn set's own numbers (st-icons/go-home.svg): r 29
// on a 64 box, a 2.2 ring on a 5-stop gradient, strokes at 4.2 with round ends. The COLOURS are not
// numbers of this file: see THE PALETTE below.
function n(v) { return Math.round(v * 100) / 100; }
function glyphSvg(name, ink) {
    var cmds = Icons.ICONS[name] || Icons.ICONS["gear"], out = "";
    for (var i = 0; i < cmds.length; i++) {
        var t = cmds[i].split(" "), op = t[0], a = t.slice(1), j, d;
        if (op === "P" || op === "Z" || op === "F") {
            d = "";
            for (j = 0; j < a.length; j++) { var p = a[j].split(","); d += (j ? "L" : "M") + n(+p[0]) + " " + n(+p[1]); }
            if (op !== "P") d += "Z";
            // a FILLED shape of the house set (a play triangle, a solid square) is drawn as its
            // OUTLINE here: the approved discs and small glyphs are outline drawings throughout,
            // and a solid shape among them read as a font-icon character (the page verifier's FAIL)
            out += '<path d="' + d + '"/>';
        } else if (op === "R" || op === "Q") {
            var x = +a[0], y = +a[1], w = +a[2], h = +a[3], c = +(a[4] || 0), x1 = x + w, y1 = y + h;
            d = op === "R"
                ? "M" + n(x + c) + " " + n(y) + "L" + n(x1) + " " + n(y) + "L" + n(x1) + " " + n(y1 - c) + "L" + n(x1 - c) + " " + n(y1)
                  + "L" + n(x) + " " + n(y1) + "L" + n(x) + " " + n(y + c) + "Z"
                : "M" + n(x + c) + " " + n(y) + "L" + n(x1 - c) + " " + n(y) + "L" + n(x1) + " " + n(y + c) + "L" + n(x1) + " " + n(y1 - c)
                  + "L" + n(x1 - c) + " " + n(y1) + "L" + n(x + c) + " " + n(y1) + "L" + n(x) + " " + n(y1 - c) + "L" + n(x) + " " + n(y + c) + "Z";
            out += '<path d="' + d + '"/>';
        } else if (op === "C") {
            out += '<circle cx="' + n(+a[0]) + '" cy="' + n(+a[1]) + '" r="' + n(+a[2]) + '"/>';
        } else if (op === "A") {
            var cx = +a[0], cy = +a[1], r = +a[2], a0 = +a[3] * Math.PI / 180, a1 = +a[4] * Math.PI / 180;
            var large = Math.abs(+a[4] - +a[3]) > 180 ? 1 : 0;
            out += '<path d="M' + n(cx + r * Math.cos(a0)) + " " + n(cy + r * Math.sin(a0)) + "A" + n(r) + " " + n(r) + " 0 " + large
                 + " 1 " + n(cx + r * Math.cos(a1)) + " " + n(cy + r * Math.sin(a1)) + '"/>';
        } else if (op === "D") {
            out += '<circle cx="' + n(+a[0]) + '" cy="' + n(+a[1]) + '" r="1.1" fill="' + (ink || "currentColor") + '" stroke="none"/>';
        }
    }
    return out;
}
// A ring-less small glyph (the <= 20 px tier, grammar 9d) drawn from the 88-glyph set as an SVG,
// at the SAME stroke weight and with the same soft rasterising as the hand-drawn small glyphs
// (st-icons/*-sm.svg: 64 box, stroke 3.92 under a 1.43 scale = 1.4 px at 16 px). A menu that
// used the drawn glyph on one row and the pixel-snapped painter (NyxIcon) on the next showed two
// weights side by side; with this, every row is one rendering. `color` is "#rrggbb".
var _smCache = {};
// drawings with many strokes close together read heavier at 16 px than the open ones; they are
// drawn a little finer so a row of them looks like one weight (optical compensation)
var SM_DENSE = ["chip", "card", "layers", "grid", "apps", "widget", "cal", "list", "trash", "log", "kb", "calc", "printer"];
// The same idea for the 32 px DISCS, kept as its own list so the menus' glyphs (verified as they
// are) do not change with it: glyphs with a small closed shape, drawn finer so it stays open.
var DISC_FINE = SM_DENSE.concat(["disk", "eye", "cam", "img", "book", "note", "music", "pen", "globe", "gear", "clip", "box", "bag", "brain", "phone", "key"]);
function glyphSmUrl(name, color) {
    // `color` is REQUIRED and comes from Theme on the QML side (owner 2026-11-28: every icon colour
    // is bound to Theme, none is a literal here). A caller that forgets it gets the SVG default
    // (black), which shows at once instead of quietly looking right in one look.
    var k = String(name || "gear"), c = String(color || "#000000"), key = k + "|" + c;
    if (_smCache[key]) return _smCache[key];
    var w = SM_DENSE.indexOf(k) >= 0 ? 1.82 : 2.19;
    var svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64">'
        + '<g transform="translate(32 32) scale(2.56) translate(-12 -12)" fill="none" stroke="' + c
        + '" stroke-width="' + w + '" stroke-linecap="round" stroke-linejoin="round">' + glyphSvg(k, c) + '</g></svg>';
    _smCache[key] = "data:image/svg+xml;utf8," + encodeURIComponent(svg);
    return _smCache[key];
}
// ---- THE PALETTE: every colour of a disc comes from Theme -----------------------------------------
// Owner, 2026-11-28: "Icons must follow the active theme... On Magma they must use the Magma accent
// tokens; on Glacier, glacier. Bind every icon color to Theme, not a literal value." So nothing in
// this file names a colour. SetDisc.qml builds ONE palette from Theme tokens and hands it in:
//   g0, g1   the disc's dark ground      Theme.surfaceBase, Theme.voidBase
//   r[0..4]  the ring, five stops        Theme.tealGlow, indigoGlow, violetGlow, plumGlow, plum
//   ink      the glyph                   Theme.textBase
//   ok, bad, warn  the status accents    Theme.ok, Theme.danger, Theme.warn
//   deco     a decorative swatch (the palette icon's fourth dab): green on Glacier as drawn, gold on Magma
// (On Glacier those tokens are the rose-to-cyan ring and the pale ink the discs always had; on
// Magma they are the ember ring and the warm ink.) `key` makes the cache per palette, so a look
// change redraws every disc.
function pal(g0, g1, r0, r1, r2, r3, r4, ink, ok, bad, warn, deco) {
    return { g0: String(g0), g1: String(g1), r: [String(r0), String(r1), String(r2), String(r3), String(r4)],
             ink: String(ink), ok: String(ok), bad: String(bad), warn: String(warn), deco: String(deco),
             key: [g0, g1, r0, r1, r2, r3, r4, ink, ok, bad, warn, deco].join("|") };
}
function _shell(p) {
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64"><defs>'
        + '<radialGradient id="bg" cx="50%" cy="40%" r="60%"><stop offset="0%" stop-color="' + p.g0 + '"/><stop offset="100%" stop-color="' + p.g1 + '"/></radialGradient>'
        + '<linearGradient id="ring" x1="0%" y1="0%" x2="100%" y2="100%"><stop offset="0%" stop-color="' + p.r[0] + '"/><stop offset="28%" stop-color="' + p.r[1] + '"/>'
        + '<stop offset="58%" stop-color="' + p.r[2] + '"/><stop offset="85%" stop-color="' + p.r[3] + '"/><stop offset="100%" stop-color="' + p.r[4] + '"/></linearGradient></defs>'
        + '<circle cx="32" cy="32" r="29" fill="url(#bg)" stroke="url(#ring)" stroke-width="2.2"/>';
}
// a hand-drawn SMALL glyph (SetDiscArt.SM), its colours filled from the caller's Theme colours:
// ink, the accent stroke, and the three status colours
function hasSm(name) { return Art.SM[String(name)] !== undefined; }
function smArtUrl(name, ink, acc, ok, bad, warn) {
    var k = "sm|" + name + "|" + [ink, acc, ok, bad, warn].join("|");
    if (_smCache[k]) return _smCache[k];
    var g = String(Art.SM[String(name)]).replace(/@INK@/g, String(ink)).replace(/@ACC@/g, String(acc))
        .replace(/@R[1-4]@/g, String(acc)).replace(/@G[01]@/g, "none")
        .replace(/@OK@/g, String(ok)).replace(/@BAD@/g, String(bad)).replace(/@WARN@/g, String(warn));
    _smCache[k] = "data:image/svg+xml;utf8," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64">' + g + '</svg>');
    return _smCache[k];
}
var _cache = {};
// a DRAWN disc (the redrawn st-icons and the NYXUS-Dark house discs): its glyph markup is in
// SetDiscArt.js with every colour a slot; the ground and ring are drawn here like every other disc
function hasArt(name) { return Art.ART[String(name)] !== undefined; }
function artUrl(name, p) {
    var k = "art|" + name + "|" + p.key;
    if (_cache[k]) return _cache[k];
    var g = String(Art.ART[String(name)])
        .replace(/@INK@/g, p.ink).replace(/@ACC@/g, p.r[0]).replace(/@R1@/g, p.r[1]).replace(/@R2@/g, p.r[2])
        .replace(/@R3@/g, p.r[3]).replace(/@R4@/g, p.r[4]).replace(/@G0@/g, p.g0).replace(/@G1@/g, p.g1)
        .replace(/@OK@/g, p.ok).replace(/@BAD@/g, p.bad).replace(/@WARN@/g, p.warn).replace(/@DECO@/g, p.deco);
    _cache[k] = "data:image/svg+xml;utf8," + encodeURIComponent(_shell(p) + g + '</svg>');
    return _cache[k];
}
// drawn discs that are NOT standard discs in the icon theme (a different, glazed drawing): the
// house glyph for the same subject stands in, so they are the same family and follow the look
var ART_FALLBACK = { "computer": "display", "dialog-question": "help", "dialog-warning": "warn", "edit-find": "search" };
function discUrl(name, p) {
    // SIZE. Measured on a 64 px disc (2026-11-28, after the both-looks verifier saw two glyph sizes
    // in one section): the hand-drawn glyphs span about 30-44 px (laptop 42 x 33, home 44 x 42,
    // bluetooth 30 x 48) and the house glyphs, at the first scale of 1.42, only about 28 x 28. At
    // 1.72 they span about 34 x 34 and still clear the ring (a 36 x 36 chip's corner is 25.5 from
    // the centre, the ring's inner edge 27.9). The stroke is divided by the same factor, so the
    // line on screen is unchanged (2.96 x 1.42 = 2.44 x 1.72; fine glyphs 2.3 x 1.42 = 1.9 x 1.72).
    // WEIGHT. The hand-drawn discs carry a 2.1 px line on a 32 px disc (3.68 units x 1.14 on the 64
    // box). The house glyphs are generated at that same weight (2.96 units x 1.42), so a page that
    // mixes drawn and generated discs is one weight. At that weight a glyph with a SMALL CLOSED
    // SHAPE closes up (an eye's pupil, a camera's lens, a picture's sun, a note's head) and reads
    // as a filled glyph (the page verifier's FAIL on four pages), so those, the DISC_FINE list,
    // are drawn at 2.3. Checked side by side at 3x (scratch view/discs-weights.png): 2.1 / 1.75
    // for everything kept the shapes open but was visibly thinner than the drawn discs.
    var k = String(name || "gear"), ck = "gen|" + k + "|" + p.key;
    if (_cache[ck]) return _cache[ck];
    var svg = _shell(p)
        + '<g transform="translate(32 32) scale(1.72) translate(-12 -12)" fill="none" stroke="' + p.ink + '" stroke-width="' + (DISC_FINE.indexOf(k) >= 0 ? 1.9 : 2.44) + '" stroke-linecap="round" stroke-linejoin="round">'
        + glyphSvg(k, p.ink) + '</g></svg>';
    _cache[ck] = "data:image/svg+xml;utf8," + encodeURIComponent(svg);
    return _cache[ck];
}
