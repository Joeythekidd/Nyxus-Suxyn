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

// the Font Awesome characters the pages used, each to the house glyph that means the same thing. Audited
// 2026-11-28 (lane 1 round 2) against the code point's own name in Font Awesome 7's cmap (f130 is
// "microphone", f072 "plane", f624 "gauge" ...), not against what the old drawing looked like.
var FA = {
    "f071": "warn", "f05a": "info", "f017": "clock", "f021": "refresh", "f084": "key", "f1da": "history",
    "f002": "search", "f013": "gear", "f067": "plus", "f0ac": "globe", "f108": "display", "f0c5": "copy",
    "f3ed": "shield", "f233": "disk", "f796": "network-wired", "f2db": "chip", "f11c": "kb", "f130": "mic",
    "f120": "term", "f109": "computer-laptop", "f03e": "img", "f2ea": "undo", "f0a0": "disk", "f0e7": "bolt",
    "f070": "eye-off", "002b": "plus", "f2f1": "refresh", "f0b0": "filter", "f1eb": "wifi", "f0e8": "sitemap",
    "f6ff": "network-wired", "f505": "shield", "f03d": "video", "f02e": "bookmark", "f53f": "brush", "f009": "grid",
    "f26c": "display", "f21e": "heart", "f56d": "dl", "f135": "rocket", "f030": "cam", "f07c": "folder",
    "f2f9": "refresh", "f0c7": "save", "f0c3": "flask", "f05e": "ban", "f031": "type", "f240": "battery",
    "f15b": "file", "f2ed": "trash", "f1ab": "globe", "f133": "cal", "f062": "up", "f072": "airplane-mode",
    "f3fd": "gauge", "f3c5": "marker", "f624": "gauge", "f00c": "check", "f519": "broadcast", "f56f": "dl",
    "f1e6": "plug", "f011": "power", "f186": "moon", "f2dc": "flake", "f466": "box", "f15c": "doc",
    "f1f8": "trash", "f1b3": "box", "f1b2": "box", "f200": "pie", "f07b": "folder", "f1c0": "database",
    "f119": "frown", "f028": "sound-high", "f1f6": "bell-off", "f1fc": "brush", "f538": "chip", "f17c": "term",
    // added round 3: every code point a file in the tree passes (fa-coverage.py checks it)
    "f001": "music", "f005": "star", "f007": "user", "f008": "film", "f00a": "grid", "f00d": "x", "f015": "home", "f019": "dl", "f01e": "refresh", "f023": "lock", "f02f": "printer", "f03a": "list", "f040": "pen", "f048": "prev", "f04b": "play", "f04c": "pause", "f04d": "stop", "f051": "next", "f052": "eject", "f054": "chev", "f057": "x-circle", "f058": "check-circle", "f061": "right", "f063": "down", "f06d": "fire", "f06e": "eye", "f085": "gear", "f0ad": "wrench", "f0c2": "cloud", "f0c9": "menu", "f0e2": "undo", "f0e4": "gauge", "f0ea": "edit-paste-symbolic", "f0ec": "swap", "f0f3": "bell", "f10b": "phone", "f10c": "circle", "f111": "circle", "f121": "code", "f12e": "box", "f132": "shield", "f185": "sun", "f187": "box", "f193": "access", "f1c1": "doc", "f1c6": "box", "f1c9": "code", "f1ec": "calc", "f234": "user-plus", "f245": "cur", "f249": "note", "f25a": "cur", "f287": "usb", "f294": "bt", "f2ce": "broadcast", "f2d0": "win", "f2d2": "window", "f2f5": "logout", "f49e": "box", "f503": "user-minus", "f6a9": "sound-off"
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
    if (g !== "" && hasGlyph(g)) return g;
    g = faGlyph(fa);            if (g !== "") return g;
    g = wordGlyph(title);       if (g !== "") return g;
    g = String(pageGlyph || ""); if (g !== "" && hasGlyph(g)) return g;
    return "gear";
}
function isDrawn(name) { return DRAWN.indexOf(String(name)) >= 0; }
function isHouse(name) { return HOUSE.indexOf(String(name)) >= 0; }
// (houseFile(), which named NYXUS-Dark files by path, is gone: every disc is drawn from SetDiscArt.js
// and Theme since 2026-11-28, and nothing called it any more. Lane 1.)

// ---- EXTRA: house-family glyphs the 88-glyph set did not have (lane 1, 2026-11-28) ---------------
// The flyout, the widget column and the Start loaded Papirus / Adwaita symbolic FILES by path and
// tinted them: filled drawings from another family (grammar 9b "one family", 9d "no fills in the
// system set"). These are drawn in the house language instead: the same 24-unit grid, the same
// commands as NyxIcons.js (P open, Z closed, R/Q cut boxes, C circle, A arc, D dot), the same caps
// and weight once rendered. A command written "~P ..." is drawn FAINT (the caller's alpha, Theme.aHover):
// the unreached part of a level glyph (Wi-Fi strength, volume) and the drawing under an "off" slash.
// "Off" is the drawing with one slash from top-left to bottom-right ("P 4,3 20,21"), as the OSD's
// approved mic-off draws it; mic, mic-off and sound-off are the OSD's own drawings (OsdGlyph.qml), so the
// OSD and the flyout show the same microphone.
var EXTRA = {
    // (Wi-Fi levels and off: the hand-drawn network-wireless family in SetDiscArt since round 3, so the
    // flyout's "wifi" (connected), every level and "off" are one drawing; no filled dot.)
    "bt-off":     ["P 7,7 17,17 12,21 12,3 17,7 7,17", "P 4,3 20,21"],
    "bell-off":   ["A 12 11 6 180 360", "P 6,11 6,16 4,18 20,18 18,16 18,11", "P 10,21 14,21", "P 4,3 20,21"],
    // microphone: the OSD's own drawings (OsdGlyph.qml), so the OSD and the flyout show one microphone
    "mic":        ["Q 9 3 6 11 3", "A 12 11 6 0 180", "P 12,17 12,21", "P 8,21 16,21"],
    "mic-off":    ["Q 9 3 6 11 3", "A 12 11 6 0 180", "P 12,17 12,21", "P 8,21 16,21", "P 4,3 20,21"],
    // volume: ONE geometry for muted / low / mid / high: the speaker and three short waves round (10.5,12).
    // Round 4 (flyout builder): at 20 px the speaker read FILLED: its cone edge (x 12) and the first wave (r 3.5) were
    // 0.3 units apart, so the stroke of one ran into the other and closed the body. The cone now ends at x 10.5 and
    // the waves start at r 4.5 (a clear unit apart), 3.25 apart as before; the X of "off" moves left with it.
    "sound-off":  ["Z 2,9 6,9 10.5,5 10.5,19 6,15 2,15", "P 14.5,9 20.5,15", "P 20.5,9 14.5,15"],
    // volume at 0 % (not muted): the family's bare speaker, no wave and no strike (round 4, for the OSD); same place
    // in the box as the other levels, so 0 % -> low does not move the speaker
    "sound-zero": ["Z 2,9 6,9 10.5,5 10.5,19 6,15 2,15"],
    "sound-low":  ["Z 2,9 6,9 10.5,5 10.5,19 6,15 2,15", "A 10.5 12 4.5 -45 45", "~A 10.5 12 7.75 -45 45", "~A 10.5 12 11 -45 45"],
    "sound-mid":  ["Z 2,9 6,9 10.5,5 10.5,19 6,15 2,15", "A 10.5 12 4.5 -45 45", "A 10.5 12 7.75 -45 45", "~A 10.5 12 11 -45 45"],
    "sound-high": ["Z 2,9 6,9 10.5,5 10.5,19 6,15 2,15", "A 10.5 12 4.5 -45 45", "A 10.5 12 7.75 -45 45", "A 10.5 12 11 -45 45"],
    // the house "sound" (NyxIcons: the same body with two waves, the same closing-up at 20 px), redrawn here; EXTRA is
    // read BEFORE NyxIcons (glyphSvg); "sound", "globe" and (round 5) "img" are the only names in both
    "sound":      ["Z 2,9 6,9 10.5,5 10.5,19 6,15 2,15", "A 10.5 12 4.5 -45 45", "A 10.5 12 8.5 -45 45"],
    // round 4 (Settings Home verifier: the globe read FILLED, a disc with dark meridians cut out): the house globe
    // redrawn open: a narrower meridian (6 wide, was 8), so a clear 4 units stay between it and the circle at the line
    "globe":      ["C 12 12 9.5", "P 2.5,12 21.5,12", "Z 12,2.5 14.2,7 15,12 14.2,17 12,21.5 9.8,17 9,12 9.8,7"],
    "headphones": ["A 12 13 8 180 360", "Q 3 13 5 8 1", "Q 16 13 5 8 1"],
    // round 4: the tweeter was a ring of r 2 that closed up into a blob at 20 px; it is a point now (a dot of 1.0x the
    // line, the owner's allowed point), the woofer a wider ring
    "speaker":    ["R 6 2 12 20 2", "C 12 15 3.5", "D 12 6.5"],
    "soundcard":  ["Q 3 5 18 11 1", "P 6,16 6,19", "P 9,16 9,19", "P 12,16 12,19", "C 16 10.5 2.5"],
    "media":      ["Q 3 4 18 16 3", "Z 10,8.5 15.5,12 10,15.5"],
    // round 5 (verifier fr4): the two buttons were rings of r 1.8 that close at the line (2.65x at 16, 2.47x at 32): true
    // dots now, r 1.6 = 1.46x the line at 16 (1.31x at the disc), the owner's allowed point
    "pad":        ["Q 2 7 20 11 3", "P 5,12 9,12", "P 7,10 7,14", "D 15.5 10.5 1.6", "D 18 14 1.6"],
    "record":     ["C 12 12 8", "C 12 12 3"],
    "stop":       ["R 6 6 12 12 0"],
    "screen":     ["P 3,8 3,3 8,3", "P 16,3 21,3 21,8", "P 21,16 21,21 16,21", "P 8,21 3,21 3,16"],
    // a window: two windows, one in front (the old focus-windows picture)
    "window":     ["R 3 8 13 12 1", "P 3,11 16,11", "P 7,8 7,4 21,4 21,16 16,16", "P 7,7 21,7"],
    // an eyedropper: a round bulb, a collar, the tube and its tip
    "picker":     ["Z 12,10 14,12 7,19 4,20 5,17", "P 11,7 17,13", "C 17.3 6.7 2.8"],
    "eject":      ["Z 12,5 19,13 5,13", "P 5,18 19,18"],
    "leaf":       ["Z 5,19 5,12 9,7 19,5 19,13 15,18 8,19", "P 5,19 14,10"],
    "gauge":      ["A 12 16 9 180 360", "P 12,16 16,10", "P 3,16 5,16", "P 19,16 21,16"],
    "film":       ["R 3 5 18 14 2", "P 7,5 7,19", "P 17,5 17,19", "P 3,12 7,12", "P 17,12 21,12"],
    "video":      ["R 3 7 13 10 2", "Z 16,10 21,7 21,17 16,14"],
    // documents: a page with lines (document), a page with a table (spreadsheet), a board (presentation)
    "doc":        ["Z 5,3 14,3 19,8 19,21 5,21", "P 14,3 14,8 19,8", "P 8,12 16,12", "P 8,15 16,15", "P 8,18 13,18"],
    "sheet":      ["Q 4 3 16 18 2", "P 4,9 20,9", "P 4,15 20,15", "P 10,3 10,21"],
    "slides":     ["R 3 3 18 13 2", "P 12,16 12,19", "P 8,21 12,19 16,21", "P 8,12 8,10", "P 12,12 12,7", "P 16,12 16,9"],
    "file":       ["Z 5,3 15,3 19,7 19,21 5,21", "P 15,3 15,7 19,7"],
    "copy":       ["P 8,6 8,3 19,3 19,15 16,15", "R 5 7 11 14 1"],
    "save":       ["Z 4,3 17,3 20,6 20,21 4,21", "P 8,3 8,8 15,8 15,3", "R 7 13 10 8 0"],
    // weather: fog = a cloud over two lines; snow = a cloud over two flakes; showers / scattered showers
    "fog":        ["Z 5,11 4,8.5 6,6 8.5,5.5 10.5,3 14,2.5 16.5,4 17.5,6.5 19.5,8 19.5,10.5 18,11", "P 4,15 20,15", "P 6,19 18,19"],
    "snowfall":   ["Z 4,14 3,11 5,8 8,7 10,4 14,3 17,5 18,8 21,10 21,13 19,14", "P 8,16.5 8,21.5", "P 5.5,19 10.5,19", "P 16,16.5 16,21.5", "P 13.5,19 18.5,19"],
    "rain-sun":   ["A 7 7 3.5 120 330", "P 7,1.5 7,2.5", "P 1.5,7 2.5,7", "P 3,3 3.7,3.7",
                   "Z 6,16 5,13.5 7,11 9.5,10.5 11.5,7.5 15,6.5 18,8 19,10.5 21.5,12 21.5,15 19.5,16", "P 9,18.5 8,21.5", "P 15,18.5 14,21.5"],
    "cloud-sun":  ["P 8,2 8,3", "P 3,7 2,7", "P 4.5,3.5 4,3", "A 8 8 4 135 315",
                   "Z 6,21 5,18 7,15 10,14 12,10 16,9 19,11 20,14 22,16 22,19 20,21"],
    "cloud-moon": ["Z 8,2 5,3 3.5,5.5 4,8.5 6,10.5 9,11 11,9 8,8.5 6,6.5 6,4",
                   "Z 6,21 5,18 7,15 10,14 12,10 16,9 19,11 20,14 22,16 22,19 20,21"],
    "storm":      ["Z 4,14 3,11 5,8 8,7 10,4 14,3 17,5 18,8 21,10 21,13 19,14", "P 13,15 10,18 14,18 11,22"],
    // power: sleep (a moon and a z) is not the night light (a moon and a star), restart is not refresh
    "sleep":      ["Z 12.5,5.9 7.7,7.5 5.3,11.5 6.1,16.3 9.3,19.5 14.1,20.3 17.3,17.1 12.5,16.3 9.3,13.1 9.3,9.1",
                   "P 15,3 20,3 15,8 20,8"],
    // round 4 (flyout builder): restart was the power ring with a small arrowhead and read as Shut down at 28 px.
    // It is the REFRESH family now, a circular arrow (gap and head at the upper right, as refresh), with the power
    // stem inside: not refresh (no stem), not power (no gap at the top, an arrowhead), not history (no clock hands)
    "restart":    ["A 12 12 8.5 35 320", "P 18.66,2.34 18.51,6.54 14.35,5.95", "P 12,9.5 12,14.5"],
    "logout":     ["P 11,4 4,4 4,20 11,20", "P 9,12 20,12", "P 16,8 20,12 16,16"],
    "flake":      ["P 12,3 12,21", "P 4,7.5 20,16.5", "P 4,16.5 20,7.5", "P 9.5,4 12,6.5 14.5,4", "P 9.5,20 12,17.5 14.5,20"],
    // the Font Awesome code points the pages still name, each drawn as what it IS (verifier r1, 7b)
    "undo":       ["P 8,5 4,9 8,13", "P 4,9 15,9", "A 15 14.5 5.5 270 450", "P 15,20 9,20"],
    // Phase 10: the mirror of undo (Redo rows), and scissors (Cut rows) in the family's strokes
    "redo":       ["P 16,5 20,9 16,13", "P 20,9 9,9", "A 9 14.5 5.5 90 270", "P 9,20 15,20"],
    "cut":        ["C 6.5 17.5 2.8", "C 17.5 17.5 2.8", "P 8.6,15.6 18,4", "P 15.4,15.6 6,4"],
    "history":    ["A 12 12 8 200 520", "P 2.5,6.5 4.5,9.3 7.5,8", "P 12,8 12,12 15,14"],
    "eye-off":    ["Z 2,12 7,7 17,7 22,12 17,17 7,17", "C 12 12 3", "P 4,3 20,21"],
    "sitemap":    ["R 9 3 6 5 1", "R 3 16 6 5 1", "R 15 16 6 5 1", "P 12,8 12,12 6,12 6,16", "P 12,12 18,12 18,16"],
    "bookmark":   ["Z 7,3 17,3 17,21 12,17 7,21"],
    // round 5 (verifier fr4): the window was a ring of r 1.5 that closes at the line (2.37x at 16, 2.23x at 32): a true dot
    "rocket":     ["Z 12,2 16,7 16,15 8,15 8,7", "P 8,11 5,14 5,18 8,16", "P 16,11 19,14 19,18 16,16", "D 12 8.5 1.6", "P 10,18 12,21 14,18"],
    "flask":      ["P 9,3 15,3", "P 10,3 10,9 4,19 5,21 19,21 20,19 14,9 14,3", "P 6.5,15 17.5,15"],
    "ban":        ["C 12 12 9", "P 5.6,5.6 18.4,18.4"],
    "marker":     ["Z 12,21 6,13 6,9 9,5 15,5 18,9 18,13", "C 12 10 2"],
    "broadcast":  ["C 12 10 2", "A 12 10 4 -45 45", "A 12 10 4 135 225", "A 12 10 8 -45 45", "A 12 10 8 135 225", "P 12,12 12,21"],
    "plug":       ["P 9,3 9,8", "P 15,3 15,8", "Z 6,8 18,8 18,12 15,16 9,16 6,12", "P 12,16 12,21"],
    "pie":        ["A 11 13 8 0 270", "P 11,5 11,13 19,13", "A 12.5 11.5 8 270 360", "P 12.5,3.5 12.5,11.5 20.5,11.5"],
    "database":   ["Z 4,6 6,4 12,3 18,4 20,6 18,8 12,9 6,8", "P 4,6 4,18", "P 20,6 20,18", "P 4,18 6,20 12,21 18,20 20,18", "P 4,12 6,14 12,15 18,14 20,12"],
    "frown":      ["C 12 12 9", "P 9,9 9,11", "P 15,9 15,11", "P 8.5,17 10,15.5 14,15.5 15.5,17"],
    "x-circle":   ["C 12 12 9", "P 9,9 15,15", "P 15,9 9,15"],
    "check-circle": ["C 12 12 9", "P 8,12 11,15 16,9"],
    "right":      ["P 4,12 19,12", "P 13,6 19,12 13,18"],
    "fire":       ["Z 12,2 17,9 18,14 15,20 12,21 9,20 6,14 7,9 10,12"],
    "wrench":     ["P 4,20 11.5,12.5", "A 15 9 5 -20 280"],
    "menu":       ["P 4,6 20,6", "P 4,12 20,12", "P 4,18 20,18"],
    "swap":       ["P 4,8 18,8", "P 15,5 18,8 15,11", "P 20,16 6,16", "P 9,13 6,16 9,19"],
    "circle":     ["C 12 12 8"],
    "user-plus":  ["C 9 8 3.5", "A 9 21 7 180 360", "P 19,7 19,13", "P 16,10 22,10"],
    "user-minus": ["C 9 8 3.5", "A 9 21 7 180 360", "P 16,10 22,10"],
    // chevrons the house set lacks (it has right and down)
    "chevl":      ["P 15,6 9,12 15,18"],
    "chevu":      ["P 6,15 12,9 18,15"],
    // round 5 (verifier fr4 class "rings that close"): the house picture (NyxIcons "img") redrawn here with its sun a
    // little larger, r 2.2 (was 2): at the disc tier its hole was 0.92 device px at 22 px (it fills in), now 1.16; at
    // 16 px 1.42 (was 1.16). Frame and hills unchanged. EXTRA is read before NyxIcons (glyphSvg), as for "sound"
    "img":        ["R 3 4 18 16 2", "C 9 10 2.2", "P 3,18 9,13 13,16 16,13 21,17"],
    // Screenshot app (2026-11-29): the annotation editor's tools and the capture modes, in the house grammar (24 grid,
    // 45-degree cuts where it cuts, square caps). Prefixed "shot-" so no ALIAS entry ("region" -> globe) can claim them.
    "shot-select":     ["Z 6,4 6,18 10,14.5 13,20 15.5,19 12.5,13.5 17.5,13"],
    "shot-highlight":  ["Z 8,14 15,5 19,9 11,18", "P 8,14 5,19 11,18", "P 4,21 20,21"],
    "shot-line":       ["P 5,19 19,5"],
    "shot-arrow":      ["P 5,19 18,6", "P 10,6 18,6 18,14"],
    "shot-rect":       ["R 4 6 16 12 0"],
    "shot-ellipse":    ["C 12 12 8"],
    "shot-step":       ["C 12 12 8", "P 10,10 12,8 12,16", "P 10,16 14,16"],
    "shot-crop":       ["P 7,3 7,17 21,17", "P 3,7 17,7 17,21"],
    "shot-redo":       ["P 16,5 20,9 16,13", "P 20,9 9,9", "A 9 14.5 5.5 90 270", "P 9,20 15,20"],
    "shot-pin":        ["Z 8,4 16,4 15,10 18,14 6,14 9,10", "P 12,14 12,21"],
    "shot-front":      ["R 4 4 11 11 0", "R 9 9 11 11 0"],
    "shot-region":     ["P 4,9 4,4 9,4", "P 15,4 20,4 20,9", "P 20,15 20,20 15,20", "P 9,20 4,20 4,15"],
    "shot-lastregion": ["P 4,9 4,4 9,4", "P 15,4 20,4 20,9", "P 20,15 20,20 15,20", "P 9,20 4,20 4,15", "D 12 12"],
    "shot-scroll":     ["P 4,9 4,4 9,4", "P 15,4 20,4 20,9", "P 12,8 12,19", "P 8,15 12,19 16,15", "P 4,20 20,20"],
    "shot-ocr":        ["P 4,9 4,4 9,4", "P 15,4 20,4 20,9", "P 20,15 20,20 15,20", "P 9,20 4,20 4,15", "P 9,10 15,10", "P 12,10 12,16"],
    // the Viewer's edit tools (lane suxyn-app-viewer): crop, mirror either way, turn either way, the level, the
    // adjust sliders, two panes side by side, a histogram, the keyboard. House weight, house 24 box, no fills.
    "crop":       ["P 6,2 6,18 22,18", "P 2,6 18,6 18,22"],
    "flip-h":     ["P 12,3 12,21", "Z 9,7 9,18 3,18", "Z 15,7 15,18 21,18"],
    "flip-v":     ["P 3,12 21,12", "Z 7,9 18,9 7,3", "Z 7,15 18,15 7,21"],
    "rot-r":      ["A 12 12 8 -60 215", "P 1.2,9 5.45,7.4 5.5,11.9"],
    "rot-l":      ["A 12 12 8 -35 240", "P 22.8,9 18.55,7.4 18.5,11.9"],
    "adjust":     ["P 4,7 20,7", "P 4,17 20,17", "C 9 7 2.4", "C 15 17 2.4"],
    "compare":    ["R 3 5 8 14 1", "R 13 5 8 14 1"],
    "histogram":  ["P 3,20 21,20", "P 6,20 6,13", "P 10,20 10,6", "P 14,20 14,10", "P 18,20 18,15"],
    "straighten": ["P 3,15 21,9", "P 12,3 12,6", "P 12,18 12,21"],
    "swipe":      ["R 3 5 18 14 1", "P 12,3 12,21"],
    "diff":       ["C 9 12 6", "C 15 12 6"]
};
function hasGlyph(name) { var k = String(name || ""); return Icons.ICONS[k] !== undefined || EXTRA[k] !== undefined; }
// ---- ALIAS: the names surfaces used for the PAPIRUS / ADWAITA files, each to its house drawing ------
// (the flyout's and the widget column's symMap keys, the Start's places and file kinds, the freedesktop
// weather names). A name already in the house set needs no alias; a drawn name (SetDiscArt) needs none.
var ALIAS = {
    // flyout
    "wifi-lock": "network-wireless-encrypted", "dnd": "bell-off",
    "night": "moon", "vol-muted": "sound-off", "vol-zero": "sound-zero", "vol-low": "sound-low", "vol-mid": "sound-mid", "vol-high": "sound-high",
    "airplane": "airplane-mode", "awake": "eye", "vpn": "network-vpn", "bright": "sun",
    "app": "media", "keyboard": "kb", "computer": "display", "image": "img", "camera": "cam",
    "shutdown": "power", "drive": "drive-removable-media", "paste": "edit-paste-symbolic",
    "profile-power-saver": "leaf", "profile-balanced": "gauge", "profile-performance": "bolt",
    "close": "x",
    // power card (PowerCard symMap) and the freedesktop action names
    "suspend": "sleep", "system-suspend-symbolic": "sleep", "hibernate": "flake", "system-hibernate-symbolic": "flake",
    "log-out": "logout", "system-log-out-symbolic": "logout", "reboot": "restart", "system-reboot-symbolic": "restart",
    "audio-card-symbolic": "soundcard", "applications-multimedia-symbolic": "media", "focus-windows-symbolic": "window",
    "color-select-symbolic": "picker", "audio-volume-muted-symbolic": "sound-off", "audio-volume-low-symbolic": "sound-low",
    "audio-volume-medium-symbolic": "sound-mid", "audio-volume-high-symbolic": "sound-high",
    "network-wireless-signal-none-symbolic": "wifi-0", "network-wireless-signal-weak-symbolic": "wifi-1",
    "network-wireless-signal-ok-symbolic": "wifi-2", "network-wireless-signal-good-symbolic": "wifi-3",
    "network-wireless-signal-excellent-symbolic": "wifi-4", "night-light-symbolic": "moon",
    "system-shutdown-symbolic": "power", "media-playback-start-symbolic": "play", "media-playback-pause-symbolic": "pause",
    "media-skip-backward-symbolic": "prev", "media-skip-forward-symbolic": "next", "go-next-symbolic": "chev",
    "window-close-symbolic": "x", "view-refresh-symbolic": "refresh",
    // weather (freedesktop names)
    "weather-clear-symbolic": "clear", "weather-clear-night-symbolic": "moon",
    "weather-few-clouds-symbolic": "cloud-sun", "weather-few-clouds-night-symbolic": "cloud-moon",
    "weather-overcast-symbolic": "cloud", "weather-fog-symbolic": "fog",
    "weather-showers-scattered-symbolic": "rain-sun", "weather-showers-symbolic": "rain",
    "weather-snow-symbolic": "snowfall", "weather-storm-symbolic": "storm", "weather-windy-symbolic": "wind",
    "weather-severe-alert-symbolic": "warn",
    // places and file kinds (the Start's Quick Folders and RECENT)
    "Home": "user-home-symbolic", "Downloads": "folder-download-symbolic", "Documents": "folder-documents-symbolic",
    "Pictures": "folder-pictures-symbolic", "Projects": "folder-projects-symbolic", "Desktop": "user-desktop-symbolic",
    "Music": "music", "Videos": "film", "folder-symbolic": "folder",
    "image-x-generic-symbolic": "img", "audio-x-generic-symbolic": "music", "video-x-generic-symbolic": "film",
    "package-x-generic-symbolic": "box", "x-office-document-symbolic": "doc", "x-office-spreadsheet-symbolic": "sheet",
    "x-office-presentation-symbolic": "slides", "text-x-generic-symbolic": "note", "presentation": "slides",
    "back": "chevl", "go-previous-symbolic": "chevl",
    "go-up-symbolic": "chevu", "pan-down-symbolic": "chevd", "pan-end-symbolic": "chev", "pan-start-symbolic": "chevl",
    "edit-find-symbolic": "search", "system-search-symbolic": "search",
    "preferences-system-symbolic": "gear", "system-lock-screen-symbolic": "system-lock-screen",
    // round 3: the NYXUS-Dark "preferences-desktop" disc is the sun's picture (a ring with eight rays); Desktop is the
    // house window glyph at both tiers (the generator no longer takes that disc)
    "preferences-desktop": "win",
    // round 4: the three shield states (security-medium / -low drawn for Settings Home), freedesktop names too
    "security-high-symbolic": "security-high", "security-medium-symbolic": "security-medium",
    "security-low-symbolic": "security-low"
};
// house glyph for a DRAWN name, for a tier the drawing does not exist in (a disc-only drawing at 16 px,
// a small-only drawing at 32 px): the inverse of GLYPH_DISC plus the small drawings' subjects
var DRAWN_GLYPH = {
    "go-home": "home", "user-home-symbolic": "home", "preferences-system-bluetooth": "bt", "bluetooth": "bt", "network-wireless": "wifi",
    "network-wireless-encrypted": "wifi", "network-wired": "net", "network-wired-disconnected": "net",
    "applications-all": "apps", "accessibility": "access", "weather-clear-night": "moon", "view-refresh": "refresh",
    "st-scale": "zoom", "preferences-system": "gear", "preferences-desktop-theme": "brush",
    "preferences-desktop-display": "display", "security-high": "shield", "user-info": "user", "help-about": "help",
    "dialog-information": "info", "drive-harddisk": "disk", "drive-removable-media": "usb",
    "utilities-terminal": "term", "utilities-terminal-symbolic": "term", "system-search": "search",
    "system-shutdown": "power", "applications-development": "code", "preferences-desktop-wallpaper": "img",
    "system-lock-screen": "lock", "airplane-mode": "share", "network-vpn": "shield", "nyxus-netusage": "net",
    "computer-laptop": "display", "folder-documents-symbolic": "note", "folder-download-symbolic": "dl",
    "folder-pictures-symbolic": "img", "folder-projects-symbolic": "folder", "user-desktop-symbolic": "display",
    "system-file-manager-symbolic": "folder", "edit-paste-symbolic": "clip", "dialog-password-symbolic": "key",
    "document-open-symbolic": "folder", "document-open-with-symbolic": "apps", "list-add-symbolic": "plus",
    "view-pin-symbolic": "star", "preferences-desktop-locale": "globe", "preferences-desktop-screensaver": "moon",
    "preferences-desktop": "win", "system-software-update": "refresh", "system-software-install": "dl",
    "dialog-error": "warn", "utilities-system-monitor": "log", "system-run": "play", "tools-report-bug": "warn",
    "security-medium": "shield", "security-low": "shield"
};
// ONE answer for every name a surface may pass: { drawn: the SetDiscArt drawing or "", glyph: the
// house glyph, known: false when the name meant nothing (the caller shows "gear" and is told once) }
function resolve(name) {
    var k = String(name || "");
    if (ALIAS[k] !== undefined) k = ALIAS[k];
    var isArt = Art.ART[k] !== undefined || Art.SM[k] !== undefined;
    if (isArt) return { drawn: k, glyph: DRAWN_GLYPH[k] || ART_FALLBACK[k] || "gear", known: true };
    if (hasGlyph(k)) return { drawn: GLYPH_DISC[k] || "", glyph: k, known: true };
    return { drawn: GLYPH_DISC["gear"] || "", glyph: "gear", known: false };   // the same cog as "gear", not the nut
}
function names() {
    var out = Object.keys(Icons.ICONS).concat(Object.keys(EXTRA), Object.keys(Art.SM), Object.keys(Art.ART), Object.keys(ALIAS));
    return out.filter(function (v, i) { return out.indexOf(v) === i; });
}

// ---- the generated disc --------------------------------------------------------------------------
// The circle, the ring and the stroke are the redrawn set's own numbers (st-icons/go-home.svg): r 29
// on a 64 box, a 2.2 ring on a 5-stop gradient, strokes at 4.2 with round ends. The COLOURS are not
// numbers of this file: see THE PALETTE below.
function n(v) { return Math.round(v * 100) / 100; }
function n3(v) { return Math.round(v * 1000) / 1000; }
// slash: optional, the DISC tier's struck line for this glyph (DISC_SLASH, round 5): it replaces the family's
// "P 4,3 20,21" so the slash ends inside the ring; the small tier never passes it (the OSD's own mic-off is that line)
// GRID FIT (owner 12-04, decision 42: small icons are drawn again for each size, on the pixel grid).
// `fit(px)` describes one device size: k = device pixels per unit of the 24 grid, sw = the stroke in
// device pixels (the tier weight, unchanged: 1.40 at 16, 1.75 at 20, 2.10 at 24), c = the pixel line
// the drawing's centre (12, 12) sits on. With a fit, glyphSvg writes the drawing straight in device
// pixels and puts every line where a pixel can hold it: the centre line of a stroke sits on a pixel
// CENTRE when the stroke is nearer 1 px wide (or 3), and on a pixel BOUNDARY when it is nearer 2, so
// a horizontal or vertical stroke fills whole pixels instead of two half-lit rows. Distances are
// rounded from the centre outward, so a symmetric drawing stays symmetric. At 16 px the stroke is
// 1.4 px, so the centre is the pixel centre 7.5 (the 15 px live area every 16 px icon set uses); at
// 20 and 24 the stroke is about 2 px and the centre is the boundary 10 / 12. Circles and arcs keep one
// shared centre on the half-pixel grid, with the radius fitted so their tangent points land on the
// same lines as the straight strokes.
function fit(px, units, sw) {
    var k = px * units, odd = (Math.max(1, Math.round(sw)) % 2) === 1;
    var c = odd ? Math.ceil(px / 2) - 0.5 : Math.floor(px / 2);
    function off(u, step) { var d = (u - 12) * k; return (d < 0 ? -1 : 1) * Math.round(Math.abs(d) * step) / step; }
    return { k: k, sw: sw, c: c, px: px,
             s: function (u) { return c + off(u, 1); },      // a stroke's centre line (u in grid units)
             h: function (u) { return c + off(u, 2); },      // a shared centre: the half-pixel grid
             p: function (u, isOdd) { var v = c + (u - 12) * k; return isOdd ? Math.floor(v) + 0.5 : Math.round(v); },   // a dot's centre
             e: function (x, r) { var t = c + Math.round(x + r * k - c) - x; return t < 0.75 ? r * k : t; } };   // a fitted radius
}
function _arcOut(g, cx, cy, r, a0, a1) {
    var lo = g.sw / 2 - 0.05, hi = g.px - g.sw / 2 + 0.05;
    for (var i = 0; i <= 24; i++) {
        var t = a0 + (a1 - a0) * i / 24, x = cx + r * Math.cos(t), y = cy + r * Math.sin(t);
        if (x < lo || x > hi || y < lo || y > hi) return true;
    }
    return false;
}
// THE STRAIGHT LINES OF ONE GLYPH, FITTED TOGETHER. Rounding each line on its own can close a gap:
// two parallel strokes 2.4 px apart both round toward each other and touch. So the positions of a
// glyph's vertical strokes (and, separately, its horizontal ones) are fitted in order from the centre
// outward, each side on its own so a symmetric glyph stays symmetric: a line that had a clear gap to
// the one inside it (at least 0.4 px of background between the two strokes) keeps a whole clear pixel.
// Returns { x: {unit: px}, y: {unit: px} } for those lines; every other point is rounded on its own.
function _axes(g, cmds) {
    var xs = {}, ys = {}, i, j;
    for (i = 0; i < cmds.length; i++) {
        var cmd = String(cmds[i]); if (cmd.charAt(0) === "~") cmd = cmd.substring(1);
        var t = cmd.split(" "), op = t[0], a = t.slice(1);
        if (op === "P" || op === "Z" || op === "F") {
            var pts = a.map(function (q) { var p = q.split(","); return [+p[0], +p[1]]; });
            var m = pts.length - (op === "P" ? 1 : 0);
            for (j = 0; j < m; j++) {
                var p0 = pts[j], p1 = pts[(j + 1) % pts.length];
                if (p0[0] === p1[0] && p0[1] !== p1[1]) xs[p0[0]] = 1;
                if (p0[1] === p1[1] && p0[0] !== p1[0]) ys[p0[1]] = 1;
            }
        } else if (op === "R" || op === "Q") {
            xs[+a[0]] = 1; xs[+a[0] + +a[2]] = 1; ys[+a[1]] = 1; ys[+a[1] + +a[3]] = 1;
        }
    }
    var need = Math.max(1, Math.round(g.sw)) + 1;
    function side(vals, sign) {
        var out = {}, list = vals.filter(function (u) { return sign * (u - 12) > 0; }).sort(function (p, q) { return sign * (p - q); });
        var prevD = 0, prevS = 0, has = vals.indexOf(12) >= 0;
        for (var n2 = 0; n2 < list.length; n2++) {
            var d = Math.abs(list[n2] - 12) * g.k, sn = Math.round(d);
            if ((n2 > 0 || has) && d - prevD - g.sw >= 0.4 && sn - prevS < need) sn = prevS + need;
            if (g.c + sign * sn < g.sw / 2 - 0.3 || g.c + sign * sn > g.px - g.sw / 2 + 0.3) sn = Math.round(d);   // never out of the box
            out[list[n2]] = g.c + sign * sn; prevD = d; prevS = sn;
        }
        return out;
    }
    function axis(set) {
        var vals = Object.keys(set).map(Number), lo = side(vals, -1), hi = side(vals, 1), out = {}, k2;
        for (k2 in lo) out[k2] = lo[k2];
        for (k2 in hi) out[k2] = hi[k2];
        if (vals.indexOf(12) >= 0) out[12] = g.c;
        return out;
    }
    return { x: axis(xs), y: axis(ys) };
}
// a circle or an arc under a fit: [cx, cy, r] in device pixels (see GRID FIT); without one, as drawn
function _round(g, cx, cy, r) {
    if (!g) return [cx, cy, r];
    var x = g.h(cx), y = g.h(cy);
    return [x, y, g.e(x, r)];
}
function glyphSvg(name, ink, faint, slash, g) {
    var K = g ? g.k : 1;
    var cmds = EXTRA[name] || Icons.ICONS[name] || Icons.ICONS["gear"], out = "";   // EXTRA first: its "sound" redraws the house one
    var ax = g ? _axes(g, cmds) : null;
    var X = g ? function (v) { return ax.x[v] !== undefined ? ax.x[v] : g.s(v); } : function (v) { return v; };
    var Y = g ? function (v) { return ax.y[v] !== undefined ? ax.y[v] : g.s(v); } : function (v) { return v; };
    for (var i = 0; i < cmds.length; i++) {
        var cmd = String(cmds[i]), dim = cmd.charAt(0) === "~";
        if (slash && cmd === SLASH) cmd = String(slash);
        if (dim) { cmd = cmd.substring(1); out += '<g opacity="' + n(faint === undefined ? 0.35 : faint) + '">'; }
        var t = cmd.split(" "), op = t[0], a = t.slice(1), j, d;
        if (op === "P" || op === "Z" || op === "F") {
            d = "";
            for (j = 0; j < a.length; j++) { var p = a[j].split(","); d += (j ? "L" : "M") + n(X(+p[0])) + " " + n(Y(+p[1])); }
            if (op !== "P") d += "Z";
            // a FILLED shape of the house set (a play triangle, a solid square) is drawn as its
            // OUTLINE here: the approved discs and small glyphs are outline drawings throughout,
            // and a solid shape among them read as a font-icon character (the page verifier's FAIL)
            out += '<path d="' + d + '"/>';
        } else if (op === "R" || op === "Q") {
            var x = X(+a[0]), y = Y(+a[1]), x1 = X(+a[0] + +a[2]), y1 = Y(+a[1] + +a[3]), c = +(a[4] || 0) * K;
            d = op === "R"
                ? "M" + n(x + c) + " " + n(y) + "L" + n(x1) + " " + n(y) + "L" + n(x1) + " " + n(y1 - c) + "L" + n(x1 - c) + " " + n(y1)
                  + "L" + n(x) + " " + n(y1) + "L" + n(x) + " " + n(y + c) + "Z"
                : "M" + n(x + c) + " " + n(y) + "L" + n(x1 - c) + " " + n(y) + "L" + n(x1) + " " + n(y + c) + "L" + n(x1) + " " + n(y1 - c)
                  + "L" + n(x1 - c) + " " + n(y1) + "L" + n(x + c) + " " + n(y1) + "L" + n(x) + " " + n(y1 - c) + "L" + n(x) + " " + n(y + c) + "Z";
            out += '<path d="' + d + '"/>';
        } else if (op === "C") {
            var q = _round(g, +a[0], +a[1], +a[2]);
            out += '<circle cx="' + n(q[0]) + '" cy="' + n(q[1]) + '" r="' + n(q[2]) + '"/>';
        } else if (op === "A") {
            var qa = _round(g, +a[0], +a[1], +a[2]);
            var cx = qa[0], cy = qa[1], r = qa[2], a0 = +a[3] * Math.PI / 180, a1 = +a[4] * Math.PI / 180;
            // a fitted radius that rounded UP must not push the arc's ink out of the box: step it back in
            while (g && r > 1.5 && _arcOut(g, cx, cy, r, a0, a1)) r -= 1;
            var large = Math.abs(+a[4] - +a[3]) > 180 ? 1 : 0;
            out += '<path d="M' + n(cx + r * Math.cos(a0)) + " " + n(cy + r * Math.sin(a0)) + "A" + n(r) + " " + n(r) + " 0 " + large
                 + " 1 " + n(cx + r * Math.cos(a1)) + " " + n(cy + r * Math.sin(a1)) + '"/>';
        } else if (op === "D") {
            // a POINT: r 1.1 (1.0x the line at 16), or its own r (round 5: "D x y r", at most 1.6 = 1.46x the line at 16)
            // a dot sits like a stroke of its own width: on a pixel centre when it is about 1 px (or 3) across, else on a boundary
            var dr = (a.length > 2 ? +a[2] : 1.1) * K, dodd = (Math.max(1, Math.round(2 * dr)) % 2) === 1;
            // ...but a dot ON a fitted line (the dot of an "i" over its stem) or on the glyph's centre goes where that
            // line went: placed by its own width it can land half a pixel beside the stroke it belongs to
            var qd = g ? [ax.x[+a[0]] !== undefined ? ax.x[+a[0]] : (+a[0] === 12 ? g.c : g.p(+a[0], dodd)),
                          ax.y[+a[1]] !== undefined ? ax.y[+a[1]] : (+a[1] === 12 ? g.c : g.p(+a[1], dodd))] : [+a[0], +a[1]];
            out += '<circle cx="' + n(qd[0]) + '" cy="' + n(qd[1]) + '" r="' + n((a.length > 2 ? +a[2] : 1.1) * K) + '" fill="' + (ink || "currentColor") + '" stroke="none"/>';
        }
        if (dim) out += '</g>';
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
// Round 3 (verifier r2, R1.f): no lighter "dense" glyphs any more. Every generated glyph is drawn at the tier
// weight (1.40 px at 16, 2.10 px at 32); only the two HAND-DRAWN 4-square grids (applications-all,
// document-open-with) stay lighter, as the approved StMenuIcons render draws them (measured 1.20 vs 1.38).
var SM_DENSE = [];
// The same idea for the 32 px DISCS, kept as its own list so the menus' glyphs (verified as they
// are) do not change with it: glyphs with a small closed shape, drawn finer so it stays open.
var DISC_FINE = [];
function glyphSmUrl(name, color, faint, px) {
    // `color` is REQUIRED and comes from Theme on the QML side (owner 2026-11-28: every icon colour
    // is bound to Theme, none is a literal here). A caller that forgets it gets no picture and a
    // warning in the log, which shows at once instead of quietly looking right in one look.
    if (color === undefined || color === null || String(color) === "") { console.warn("SetIcons.glyphSmUrl: no colour for '" + name + "'"); return ""; }
    // px: the DEVICE pixels the glyph is shown at (16, 20, 24...). Given, the glyph is drawn again for
    // exactly that size on the pixel grid (GRID FIT above); left out, it is the one soft 64-box drawing.
    var P = (px === undefined || px === null) ? 0 : Math.round(+px);
    var k = String(name || "gear"), c = String(color), f = faint === undefined ? 0.35 : +faint, key = k + "|" + c + "|" + f + "|" + P;
    if (_smCache[key]) return _smCache[key];
    var w = SM_DENSE.indexOf(k) >= 0 ? 1.82 : 2.19;
    if (P >= 8) {
        var gf = fit(P, 2.56 / 64, w * 2.56 * P / 64);
        _smCache[key] = "data:image/svg+xml;utf8," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ' + P + ' ' + P
            + '" width="' + P + '" height="' + P + '"><g fill="none" stroke="' + c + '" stroke-width="' + n(gf.sw)
            + '" stroke-linecap="round" stroke-linejoin="round">' + glyphSvg(k, c, f, undefined, gf) + '</g></svg>');
        return _smCache[key];
    }
    var svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64">'
        + '<g transform="translate(32 32) scale(2.56) translate(-12 -12)" fill="none" stroke="' + c
        + '" stroke-width="' + w + '" stroke-linecap="round" stroke-linejoin="round">' + glyphSvg(k, c, f) + '</g></svg>';
    _smCache[key] = "data:image/svg+xml;utf8," + encodeURIComponent(svg);
    return _smCache[key];
}
// ---- THE PALETTE: every colour of a disc comes from Theme -----------------------------------------
// Owner, 2026-11-28: "Icons must follow the active theme... On Magma they must use the Magma accent
// tokens; on Glacier, glacier. Bind every icon color to Theme, not a literal value." So nothing in
// this file names a colour. SetDisc.qml builds ONE palette from Theme tokens and hands it in:
//   g0, g1   the disc's dark ground      Theme.surfaceBase, Theme.voidBase
//   r[0..4]  the ring, five stops        Theme.tealGlow, indigoGlow, violetGlow, plumGlow, plum
//            (where they sit on the ring: ringStops(Theme.lookMagma), below)
//   ink      the glyph                   Theme.textBase
//   ok, bad, warn  the status accents    Theme.ok, Theme.danger, Theme.warn
//   deco     a decorative accent: Theme.iconPaletteDot4 since round 4 (the palette's fourth dot: indigoGlow on
//            Glacier, azureGlow on Magma). Only the palette uses the slot.
// (On Glacier those tokens are the rose-to-cyan ring and the pale ink the discs always had; on
// Magma they are the ember ring and the warm ink.) `key` makes the cache per palette, so a look
// change redraws every disc.
// THE RING'S STOP POSITIONS, per look (owner 2026-11-28 ~21:15: on Glacier the ring must show a VISIBLE CYAN
// segment, rose -> violet -> cyan). The ring is a circle of r 29 in its 3..61 box, and the gradient runs corner to
// corner (top left to bottom right), so the ring itself only crosses 14.6 % .. 85.4 % of it. With tealGlow at 0 %
// and indigoGlow at 28 % the ring's top-left end was already half-way to indigo: no cyan anywhere (measured, the
// ring read blue -> violet -> rose). Glacier's stops now sit on the stretch the ring crosses: tealGlow held to 23 %
// (about 80 degrees of solid cyan round the top left), indigoGlow 44 %, violetGlow 64 %, plumGlow 85 % (the rose end,
// where it always was), plum 100 %. Same five tokens, same order; only where they sit. Magma keeps its approved
// ember ring exactly: 0 / 28 / 58 / 85 / 100. GlyphIcon's Canvas ring (the flyout rows) reads the same list.
var RING_STOPS_GLACIER = [0.23, 0.44, 0.64, 0.85, 1.0];
var RING_STOPS_EMBER = [0.0, 0.28, 0.58, 0.85, 1.0];
function ringStops(magma) { return magma ? RING_STOPS_EMBER : RING_STOPS_GLACIER; }
function pal(g0, g1, r0, r1, r2, r3, r4, ink, ok, bad, warn, deco, faint, magma) {
    // faint: the alpha of a glyph's "~" strokes (Theme.aHover); optional, so SetDisc's call is unchanged
    // magma: Theme.lookMagma, which picks the ring's stop positions (ringStops above)
    var f = faint === undefined ? 0.35 : +faint, rs = ringStops(magma === true);
    return { g0: String(g0), g1: String(g1), r: [String(r0), String(r1), String(r2), String(r3), String(r4)],
             ink: String(ink), ok: String(ok), bad: String(bad), warn: String(warn), deco: String(deco), faint: f, rs: rs,
             key: [g0, g1, r0, r1, r2, r3, r4, ink, ok, bad, warn, deco, f].concat(rs).join("|") };
}
function _shell(p) {
    var o = (p.rs || RING_STOPS_EMBER).map(function (v) { return Math.round(v * 100) + "%"; });
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64"><defs>'
        + '<radialGradient id="bg" cx="50%" cy="40%" r="60%"><stop offset="0%" stop-color="' + p.g0 + '"/><stop offset="100%" stop-color="' + p.g1 + '"/></radialGradient>'
        + '<linearGradient id="ring" x1="0%" y1="0%" x2="100%" y2="100%"><stop offset="' + o[0] + '" stop-color="' + p.r[0] + '"/><stop offset="' + o[1] + '" stop-color="' + p.r[1] + '"/>'
        + '<stop offset="' + o[2] + '" stop-color="' + p.r[2] + '"/><stop offset="' + o[3] + '" stop-color="' + p.r[3] + '"/><stop offset="' + o[4] + '" stop-color="' + p.r[4] + '"/></linearGradient></defs>'
        + '<circle cx="32" cy="32" r="29" fill="url(#bg)" stroke="url(#ring)" stroke-width="2.2"/>';
}
// a hand-drawn SMALL glyph (SetDiscArt.SM), its colours filled from the caller's Theme colours:
// ink, the accent stroke, and the three status colours
function hasSm(name) { return Art.SM[String(name)] !== undefined; }
// ---- THE DRAWN SMALL GLYPHS, FITTED TO ONE SIZE (owner 12-04, decision 42) ------------------------
// The hand-drawn small glyphs (SetDiscArt.js SM) are one 64-box drawing each, so at 16 px their lines
// fall between pixels. fitArt(markup, px) redraws one for exactly `px` device pixels, the way a font
// hinter does: (1) every straight horizontal or vertical stroke (a "stem": path H / V / axis-aligned L,
// <line>, the sides of a <rect>, <polyline> / <polygon> runs) is moved to where a pixel can hold it,
// on a pixel centre when its stroke is nearer 1 px and on a boundary when nearer 2, measured from the
// centre outward so a symmetric drawing stays symmetric, and a clear gap between two stems stays one
// whole pixel; (2) everything else (diagonals, curves and their control points) is carried along
// between the stems it lies between, so shapes keep their proportions; (3) circles are fitted so
// their left / right / top / bottom points sit on the same lines. The weight is unchanged.
// Same centre rule as fit(): at 16 px the drawing's centre is the pixel centre 7.5.
var _fitCache = {};
function fitArt(markup, px) {
    var key = px + "|" + markup;
    if (_fitCache[key] !== undefined) return _fitCache[key];
    var u = px / 64, tagRe = /<(\/?)([a-z]+)([^>]*?)(\/?)>/g, m, stack = [[1, 0, 0]], els = [];
    function attr(a, nme) { var r = new RegExp('(?:^|\\s)' + nme + '="([^"]*)"').exec(a); return r ? r[1] : null; }
    function tf(str, base) {
        var k = base[0], tx = base[1], ty = base[2], re = /(translate|scale)\(([^)]*)\)/g, t;
        while ((t = re.exec(str)) !== null) {
            var v = t[2].split(/[ ,]+/).map(Number);
            if (t[1] === "translate") { tx += k * v[0]; ty += k * (v.length > 1 ? v[1] : 0); } else k *= v[0];
        }
        return [k, tx, ty];
    }
    // pass 0: the elements, each with its matrix to device pixels and its coordinates there
    while ((m = tagRe.exec(markup)) !== null) {
        var close = m[1] === "/", tag = m[2], a = m[3];
        if (tag === "g") {
            if (close) { stack.pop(); els.push({ raw: "</g>" }); continue; }
            var tr = attr(a, "transform"), top = stack[stack.length - 1];
            stack.push(tr ? tf(tr, top) : top);
            els.push({ raw: "<g" + a.replace(/\s*transform="[^"]*"/, "") + ">" });
            continue;
        }
        var M = stack[stack.length - 1], k = M[0] * u, ox = M[1] * u, oy = M[2] * u;
        var sw = attr(a, "stroke-width"), swp = sw === null ? 0 : +sw * k, hasStroke = sw !== null && attr(a, "stroke") !== "none";
        var e = { tag: tag, a: a, k: k, sw: swp, odd: hasStroke ? (Math.max(1, Math.round(swp)) % 2) === 1 : false, stroked: hasStroke };
        function PX(v) { return v * k + ox; } function PY(v) { return v * k + oy; }
        if (tag === "path") {
            var toks = (attr(a, "d") || "").match(/[A-Za-z]|-?[0-9.]+(?:e-?[0-9]+)?/g) || [], seg = [], i = 0, cx = 0, cy = 0, sx = 0, sy = 0, c;
            while (i < toks.length) {
                if (/[A-Za-z]/.test(toks[i])) c = toks[i++];
                if (c === "M" || c === "L") { var x = PX(+toks[i]), y = PY(+toks[i + 1]); i += 2; seg.push({ c: c, p: [[x, y]], from: [cx, cy] }); cx = x; cy = y; if (c === "M") { sx = x; sy = y; c = "L"; } }
                else if (c === "H") { var hx = PX(+toks[i++]); seg.push({ c: "L", p: [[hx, cy]], from: [cx, cy] }); cx = hx; }
                else if (c === "V") { var vy = PY(+toks[i++]); seg.push({ c: "L", p: [[cx, vy]], from: [cx, cy] }); cy = vy; }
                else if (c === "Q") { var q1 = [PX(+toks[i]), PY(+toks[i + 1])], q2 = [PX(+toks[i + 2]), PY(+toks[i + 3])]; i += 4; seg.push({ c: "Q", p: [q1, q2] }); cx = q2[0]; cy = q2[1]; }
                else if (c === "A") { var ar = [+toks[i] * k, +toks[i + 1] * k, toks[i + 2], toks[i + 3], toks[i + 4]], ap = [PX(+toks[i + 5]), PY(+toks[i + 6])]; i += 7; seg.push({ c: "A", r: ar, p: [ap] }); cx = ap[0]; cy = ap[1]; }
                else if (c === "Z" || c === "z") { seg.push({ c: "Z", p: [], from: [cx, cy], to: [sx, sy] }); cx = sx; cy = sy; }
                else { _fitCache[key] = null; return null; }      // a command this fitter does not know: leave the drawing as it is
            }
            e.seg = seg;
        } else if (tag === "line") {
            e.pts = [[PX(+attr(a, "x1")), PY(+attr(a, "y1"))], [PX(+attr(a, "x2")), PY(+attr(a, "y2"))]];
        } else if (tag === "polyline" || tag === "polygon") {
            var nums = (attr(a, "points") || "").trim().split(/[ ,]+/).map(Number); e.pts = [];
            for (var j = 0; j + 1 < nums.length; j += 2) e.pts.push([PX(nums[j]), PY(nums[j + 1])]);
        } else if (tag === "rect") {
            var rx0 = PX(+attr(a, "x")), ry0 = PY(+attr(a, "y"));
            e.box = [rx0, ry0, rx0 + (+attr(a, "width")) * k, ry0 + (+attr(a, "height")) * k];
        } else if (tag === "circle" || tag === "ellipse") {
            var rr = tag === "circle" ? +attr(a, "r") : +attr(a, "rx"), rr2 = tag === "circle" ? rr : +attr(a, "ry");
            e.c = [PX(+attr(a, "cx")), PY(+attr(a, "cy"))]; e.r = [rr * k, rr2 * k];
        } else { _fitCache[key] = null; return null; }
        els.push(e);
    }
    // pass 1: the stems of each axis
    var stems = [{}, {}];   // x: value -> odd?, y: value -> odd?
    function stem(ax, v, e2) { var kx = Math.round(v * 1000) / 1000; if (stems[ax][kx] === undefined || e2.odd) stems[ax][kx] = e2.stroked ? e2.odd : false; }
    function run(p0, p1, e2) {
        if (Math.abs(p0[0] - p1[0]) < 0.001 && Math.abs(p0[1] - p1[1]) > 0.3) stem(0, p0[0], e2);
        if (Math.abs(p0[1] - p1[1]) < 0.001 && Math.abs(p0[0] - p1[0]) > 0.3) stem(1, p0[1], e2);
    }
    els.forEach(function (e2) {
        if (e2.seg) e2.seg.forEach(function (sg) { if (sg.c === "L") run(sg.from, sg.p[0], e2); else if (sg.c === "Z") run(sg.from, sg.to, e2); });
        else if (e2.pts) { for (var q = 0; q + 1 < e2.pts.length; q++) run(e2.pts[q], e2.pts[q + 1], e2); if (e2.tag === "polygon" && e2.pts.length > 2) run(e2.pts[e2.pts.length - 1], e2.pts[0], e2); }
        else if (e2.box) { stem(0, e2.box[0], e2); stem(0, e2.box[2], e2); stem(1, e2.box[1], e2); stem(1, e2.box[3], e2); }
    });
    var tier = 0; els.forEach(function (e2) { if (e2.sw > tier) tier = e2.sw; });
    var tOdd = (Math.max(1, Math.round(tier || 1)) % 2) === 1, mid = px / 2;
    function centre(odd) { return odd ? Math.ceil(px / 2) - 0.5 : Math.floor(px / 2); }
    function warp(ax) {
        var vals = Object.keys(stems[ax]).map(Number).sort(function (p2, q2) { return p2 - q2; }), map = [];
        function side(sign) {
            var list = vals.filter(function (v) { return sign * (v - mid) > 0.05; }).sort(function (p2, q2) { return sign * (p2 - q2); });
            var prevD = 0, prevS = null, hasMid = vals.some(function (v) { return Math.abs(v - mid) <= 0.05; });
            for (var n2 = 0; n2 < list.length; n2++) {
                var odd = stems[ax][Math.round(list[n2] * 1000) / 1000], c2 = centre(odd), d = Math.abs(list[n2] - mid), sn = c2 + sign * Math.round(d);
                var need = Math.max(1, Math.round(tier)) + 1;
                if (prevS !== null && d - prevD - tier >= 0.4 && sign * (sn - prevS) < need) sn = prevS + sign * need;
                if (sn < tier / 2 - 0.3 || sn > px - tier / 2 + 0.3) sn = c2 + sign * Math.round(d);
                map.push([list[n2], sn]); prevD = d; prevS = sn;
                if (n2 === 0 && !hasMid) { /* the innermost stem of a side has nothing inside it to keep clear of */ }
            }
        }
        side(-1); side(1);
        vals.forEach(function (v) { if (Math.abs(v - mid) <= 0.05) map.push([v, centre(stems[ax][Math.round(v * 1000) / 1000])]); });
        map.sort(function (p2, q2) { return p2[0] - q2[0]; });
        var shift = centre(tOdd) - mid;
        return function (v) {
            if (!map.length) return v + shift;
            if (v <= map[0][0]) return v + (map[0][1] - map[0][0]);
            var L = map.length - 1;
            if (v >= map[L][0]) return v + (map[L][1] - map[L][0]);
            for (var q = 0; q < L; q++) if (v >= map[q][0] && v <= map[q + 1][0]) {
                var w = map[q + 1][0] - map[q][0]; if (w < 1e-6) return map[q][1];
                return map[q][1] + (v - map[q][0]) / w * (map[q + 1][1] - map[q][1]);
            }
            return v;
        };
    }
    var WX = warp(0), WY = warp(1);
    function P(pt) { return n(WX(pt[0])) + " " + n(WY(pt[1])); }
    function onStem(ax, v) { for (var kk in stems[ax]) if (Math.abs(+kk - v) < 0.05) return true; return false; }
    function edge(v, odd) { var c2 = centre(odd), d = v - mid; return c2 + (d < 0 ? -1 : 1) * Math.round(Math.abs(d)); }
    // pass 2: write it out in device pixels
    var out = "";
    els.forEach(function (e2) {
        if (e2.raw) { out += e2.raw; return; }
        var a2 = e2.a.replace(/\s(d|points|x|y|x1|y1|x2|y2|cx|cy|r|rx|ry|width|height|stroke-width)="[^"]*"/g, "").replace(/\s*\/\s*$/, "");
        var swa = e2.a.indexOf("stroke-width=") >= 0 ? ' stroke-width="' + n(e2.sw) + '"' : "";
        if (e2.seg) {
            var d = "";
            e2.seg.forEach(function (sg) {
                if (sg.c === "Z") d += "Z";
                else if (sg.c === "A") d += "A" + n(sg.r[0]) + " " + n(sg.r[1]) + " " + sg.r[2] + " " + sg.r[3] + " " + sg.r[4] + " " + P(sg.p[0]);
                else if (sg.c === "Q") d += "Q" + P(sg.p[0]) + " " + P(sg.p[1]);
                else d += sg.c + P(sg.p[0]);
            });
            out += "<path" + a2 + swa + ' d="' + d + '"/>';
        } else if (e2.tag === "line") {
            out += "<line" + a2 + swa + ' x1="' + n(WX(e2.pts[0][0])) + '" y1="' + n(WY(e2.pts[0][1])) + '" x2="' + n(WX(e2.pts[1][0])) + '" y2="' + n(WY(e2.pts[1][1])) + '"/>';
        } else if (e2.pts) {
            out += "<" + e2.tag + a2 + swa + ' points="' + e2.pts.map(P).join(" ") + '"/>';
        } else if (e2.box) {
            var x0 = WX(e2.box[0]), y0 = WY(e2.box[1]), x1 = WX(e2.box[2]), y1 = WY(e2.box[3]), rxa = attr(e2.a, "rx"), rya = attr(e2.a, "ry");
            out += "<rect" + a2 + swa + ' x="' + n(x0) + '" y="' + n(y0) + '" width="' + n(x1 - x0) + '" height="' + n(y1 - y0) + '"'
                 + (rxa !== null ? ' rx="' + n(+rxa * e2.k) + '"' : "") + (rya !== null ? ' ry="' + n(+rya * e2.k) + '"' : "") + "/>";
        } else {
            var cxx = e2.c[0], cyy = e2.c[1], r0 = e2.r[0], r1 = e2.r[1], dia = 2 * Math.max(r0, r1) + (e2.stroked ? 0 : 0);
            if (!e2.stroked && dia < 3.2) {
                // a dot: on a pixel centre when about 1 px (or 3) across, else on a boundary
                var dodd = (Math.max(1, Math.round(dia)) % 2) === 1, sh = centre(tOdd) - mid;
                // ...unless it sits ON a stem's line (a keyhole's dot over its slot, the dot of an "i"): then it goes
                // where that stem went, or the two part company by half a pixel and the pair reads as bent
                // ...and a dot on the drawing's own centre line (the dot under a Wi-Fi fan) stays on the fit's centre,
                // where the arcs around it are centred: symmetry first, even if its sides then fall on half pixels
                cxx = onStem(0, cxx) ? WX(cxx) : Math.abs(cxx - mid) < 0.05 ? centre(tOdd) : (dodd ? Math.floor(cxx + sh) + 0.5 : Math.round(cxx + sh));
                cyy = onStem(1, cyy) ? WY(cyy) : Math.abs(cyy - mid) < 0.05 ? centre(tOdd) : (dodd ? Math.floor(cyy + sh) + 0.5 : Math.round(cyy + sh));
            } else {
                var od = e2.stroked ? e2.odd : false;
                var l = edge(cxx - r0, od), r = edge(cxx + r0, od), tp = edge(cyy - r1, od), bt = edge(cyy + r1, od);
                if (r - l >= 1.5 && bt - tp >= 1.5) { cxx = (l + r) / 2; cyy = (tp + bt) / 2; r0 = (r - l) / 2; r1 = (bt - tp) / 2; if (e2.tag === "circle") { r0 = r1 = Math.min(r0, r1); } }
                else { cxx = WX(cxx); cyy = WY(cyy); }
            }
            out += e2.tag === "circle" ? "<circle" + a2 + swa + ' cx="' + n(cxx) + '" cy="' + n(cyy) + '" r="' + n(r0) + '"/>'
                                       : "<ellipse" + a2 + swa + ' cx="' + n(cxx) + '" cy="' + n(cyy) + '" rx="' + n(r0) + '" ry="' + n(r1) + '"/>';
        }
    });
    _fitCache[key] = out;
    return out;
}
function smArtUrl(name, ink, acc, ok, bad, warn, faint, rings, deco, px) {
    var f = faint === undefined ? 0.35 : +faint;    // Theme.aGlyphFaint from the caller (SetGlyph, SetDisc)
    // rings: the look's ring stops 1..4 (Theme.indigoGlow, violetGlow, plumGlow, plum), so a small glyph that
    // uses them has the SAME colours as its disc (round 3); left out, they take `acc`. deco: the @DECO@ slot
    // (Theme.iconPaletteDot4, the palette's fourth dot, round 4); left out, it takes `acc`.
    var R = (rings && rings.length === 4) ? rings.map(String) : [acc, acc, acc, acc].map(String);
    var D = (deco === undefined || deco === null) ? String(acc) : String(deco);
    // px: the DEVICE pixels the glyph is shown at; given, the drawing is fitted to that size (fitArt above)
    var P = (px === undefined || px === null) ? 0 : Math.round(+px), fitted = P >= 8 ? fitArt(String(Art.SM[String(name)]), P) : null;
    var k = "sm|" + name + "|" + [ink, acc, ok, bad, warn, f].concat(R, [D]).join("|") + "|" + (fitted ? P : 0);
    if (_smCache[k]) return _smCache[k];
    var box = fitted ? P : 64;
    var g = String(fitted ? fitted : Art.SM[String(name)]).replace(/@INK@/g, String(ink)).replace(/@ACC@/g, String(acc))
        .replace(/@R1@/g, R[0]).replace(/@R2@/g, R[1]).replace(/@R3@/g, R[2]).replace(/@R4@/g, R[3]).replace(/@G[01]@/g, "none")
        .replace(/@OK@/g, String(ok)).replace(/@BAD@/g, String(bad)).replace(/@WARN@/g, String(warn))
        .replace(/@DECO@/g, D).replace(/@FAINT@/g, String(f));
    _smCache[k] = "data:image/svg+xml;utf8," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ' + box + ' ' + box + '" width="' + box + '" height="' + box + '">' + g + '</svg>');
    return _smCache[k];
}
var _cache = {};
// a DRAWN disc (the redrawn st-icons and the NYXUS-Dark house discs): its glyph markup is in
// SetDiscArt.js with every colour a slot; the ground and ring are drawn here like every other disc
function hasArt(name) { return Art.ART[String(name)] !== undefined; }
// THE STRUCK LINE of the "off" glyphs, as the families draw it (house EXTRA bell-off / bt-off / mic-off / eye-off; the
// drawn wifi-off). At the disc tier DISC_SLASH (below, generated) shortens it where it would reach past the family's
// extent (round 5, verifier fr4: bell-off, wifi-off, bt-off, mic-off crossed the ring's inner edge at the base's fit).
var SLASH = "P 4,3 20,21";
var ART_SLASH = "M14 12 L50 52";
// ---- DISC_FIT BEGIN: GENERATED by lanes/lane1/generator/discfit.py (round 4). Do not edit by hand. ----------
// One optical size for every disc glyph: [scale, dx, dy] per drawing ("art:<SetDiscArt name>") and per house glyph
// ("gen:<name>"), applied ONLY at the disc tier (artUrl / discUrl) with every stroke width divided by the scale,
// so the line stays the tier's 2.10 px. Target: ink covers 0.13 of the box, centred on 70 % bbox + 30 % centroid;
// limits in discfit.py (extent 24.0, points <= 1.5x the line, scale 1.00 .. 1.60: never drawn SMALLER for coverage,
// only the extent brings a wide one in; families share one fit). Round 5: DISC_SLASH, per struck family member, the
// "off" line shortened at the disc tier so it ends inside the family's extent (RMAX 24.0, cap included), never at the
// ring (verifier fr4); a point's size counts every scale() around it and a house point's own r ("D x y r").
var DISC_FIT = {"art:accessibility":[0.912,-0.0,0.72],"art:airplane-mode":[1.0,-0.0,-0.02],"art:applications-all":[0.934,-0.0,0.0],"art:applications-development":[1.217,-0.0,-0.0],"art:computer-laptop":[0.933,0.0,-0.08],"art:dialog-error":[1.0,-0.0,0.0],"art:dialog-information":[1.208,0.0,-0.01],"art:dialog-password-symbolic":[0.983,-0.52,-0.25],"art:document-open-symbolic":[0.952,-0.32,0.32],"art:document-open-with-symbolic":[0.934,-0.0,0.0],"art:drive-harddisk":[1.0,0.05,0.0],"art:drive-removable-media":[1.0,-0.0,0.61],"art:edit-paste-symbolic":[0.942,0.05,-0.43],"art:folder-documents-symbolic":[0.939,-0.42,-0.35],"art:folder-download-symbolic":[0.944,-0.0,-0.52],"art:folder-pictures-symbolic":[0.933,0.08,-0.31],"art:folder-projects-symbolic":[0.943,0.24,-0.09],"art:go-home":[0.959,-0.0,0.02],"art:help-about":[1.068,-0.06,0.17],"art:list-add-symbolic":[1.062,0.0,0.0],"art:network-vpn":[0.834,0.49,0.45],"art:network-wired":[1.013,-0.0,0.57],"art:network-wired-disconnected":[0.791,0.7,1.34],"art:network-wireless":[1.006,-0.0,0.77],"art:network-wireless-encrypted":[1.0,2.07,-0.18],"art:nyxus-netusage":[0.937,-0.0,0.0],"art:preferences-desktop-display":[0.97,0.0,0.95],"art:preferences-desktop-locale":[1.0,-0.0,-0.0],"art:preferences-desktop-screensaver":[1.0,-0.0,2.75],"art:preferences-desktop-theme":[1.0,-0.0,0.0],"art:preferences-desktop-wallpaper":[0.938,0.09,1.75],"art:preferences-system":[1.0,-0.0,0.0],"art:preferences-system-bluetooth":[0.979,-0.08,-0.0],"art:security-high":[1.0,-0.06,0.3],"art:security-low":[1.0,-0.06,0.3],"art:security-medium":[1.0,-0.06,0.3],"art:st-netusage-a":[0.937,-0.0,0.0],"art:st-scale":[0.934,-0.0,0.0],"art:system-file-manager-symbolic":[0.943,0.28,0.08],"art:system-lock-screen":[0.938,-0.0,-0.03],"art:system-run":[1.238,-3.5,-0.0],"art:system-search":[1.05,0.86,0.86],"art:system-shutdown":[1.322,0.0,1.73],"art:system-software-install":[1.0,-0.0,0.0],"art:system-software-update":[1.317,3.21,0.53],"art:tools-report-bug":[1.124,0.0,1.51],"art:user-desktop-symbolic":[0.926,0.3,-0.16],"art:user-home-symbolic":[0.959,-0.0,0.02],"art:user-info":[0.94,0.0,-0.8],"art:utilities-system-monitor":[0.968,0.04,2.0],"art:utilities-terminal":[0.893,0.2,-0.19],"art:utilities-terminal-symbolic":[0.929,0.12,-0.13],"art:view-pin-symbolic":[0.978,-0.0,0.03],"art:view-refresh":[0.942,-0.08,-0.06],"art:weather-clear-night":[1.0,1.09,-0.75],"art:wifi-0":[1.006,-0.0,0.77],"art:wifi-1":[1.006,-0.0,0.77],"art:wifi-2":[1.006,-0.0,0.77],"art:wifi-3":[1.006,-0.0,0.77],"art:wifi-4":[1.006,-0.0,0.77],"art:wifi-off":[1.006,-0.0,0.77],"gen:access":[1.253,-0.0,1.47],"gen:apps":[1.0,0.37,0.37],"gen:bag":[1.248,0.0,-2.27],"gen:ban":[1.024,-0.0,0.0],"gen:battery":[1.0,0.39,-0.0],"gen:bell":[1.347,0.0,-2.79],"gen:bell-off":[1.347,0.0,-2.79],"gen:bolt":[1.252,0.09,0.08],"gen:book":[1.0,-0.0,0.21],"gen:bookmark":[1.234,-0.0,0.07],"gen:box":[1.0,-0.0,0.08],"gen:brain":[1.0,-0.0,0.14],"gen:broadcast":[1.134,0.0,-0.35],"gen:brush":[1.054,-1.03,1.02],"gen:bt":[1.362,-0.31,0.0],"gen:bt-off":[1.362,-0.31,0.0],"gen:cal":[1.0,-0.0,0.08],"gen:calc":[1.0,-0.0,0.2],"gen:cam":[1.0,0.0,-0.27],"gen:card":[1.0,-0.15,0.03],"gen:check":[1.468,-0.07,-0.49],"gen:check-circle":[1.051,-0.01,-0.03],"gen:chev":[1.6,0.17,0.0],"gen:chevd":[1.6,-0.0,0.17],"gen:chevl":[1.6,-0.17,-0.0],"gen:chevu":[1.6,-0.0,-0.17],"gen:chip":[1.0,0.0,0.0],"gen:circle":[1.469,0.0,0.0],"gen:clear":[1.209,0.0,0.0],"gen:clip":[1.0,0.04,0.88],"gen:clock":[1.105,-0.07,0.1],"gen:cloud":[1.289,-0.17,-0.91],"gen:cloud-moon":[1.007,-0.56,0.17],"gen:cloud-sun":[1.035,0.27,-0.03],"gen:code":[1.425,-0.0,-0.0],"gen:copy":[1.0,-0.18,0.36],"gen:cur":[1.237,0.59,2.54],"gen:database":[1.0,-0.0,0.1],"gen:disk":[1.0,0.09,-0.0],"gen:display":[1.061,-0.0,0.21],"gen:dl":[1.182,-0.0,-1.5],"gen:doc":[1.0,0.1,-0.4],"gen:down":[1.578,-0.0,-0.25],"gen:drop":[1.46,-0.0,0.4],"gen:eject":[1.363,-0.0,0.21],"gen:eye":[1.109,-0.0,0.0],"gen:eye-off":[1.109,-0.0,0.0],"gen:file":[1.115,0.03,0.13],"gen:film":[1.0,-0.0,-0.0],"gen:filter":[1.086,0.03,0.6],"gen:fire":[1.325,0.02,0.71],"gen:flake":[1.125,-0.0,-0.0],"gen:flask":[1.088,-0.0,-0.92],"gen:fog":[1.026,-0.0,1.67],"gen:folder":[1.0,0.13,0.01],"gen:frown":[1.0,0.0,-0.18],"gen:gauge":[1.253,-0.26,0.98],"gen:gear":[1.0,-0.0,0.0],"gen:globe":[1.0,0.0,0.0],"gen:grid":[1.0,-0.0,-0.0],"gen:headphones":[1.052,-0.0,-2.3],"gen:heart":[1.369,-0.0,1.09],"gen:help":[1.0,-0.04,0.19],"gen:history":[1.21,1.06,0.31],"gen:home":[1.05,-0.0,-0.91],"gen:img":[1.0,0.19,-0.13],"gen:info":[1.119,-0.0,-0.07],"gen:kb":[1.0,-0.0,-0.07],"gen:key":[1.376,-0.69,-0.23],"gen:layers":[1.0,-0.0,-0.19],"gen:leaf":[1.242,0.12,-0.34],"gen:list":[1.252,-0.36,0.0],"gen:lock":[1.159,0.0,-1.7],"gen:log":[1.0,0.06,0.07],"gen:logout":[1.164,1.18,0.0],"gen:mail":[1.0,-0.0,0.18],"gen:marker":[1.311,-0.0,-1.32],"gen:media":[1.0,0.02,0.0],"gen:menu":[1.269,0.0,0.0],"gen:mic":[1.257,-0.0,-0.64],"gen:mic-off":[1.257,-0.0,-0.64],"gen:minus":[1.6,0.0,0.0],"gen:moon":[1.312,-2.61,-0.6],"gen:more":[1.6,0.0,0.0],"gen:mouse":[1.309,-0.0,0.48],"gen:music":[1.044,0.11,-0.33],"gen:net":[1.295,-0.0,0.0],"gen:next":[1.541,1.69,0.0],"gen:note":[1.0,0.09,-0.18],"gen:pad":[1.039,0.11,-0.8],"gen:pause":[1.1,0.0,0.0],"gen:pen":[1.196,1.02,-1.02],"gen:phone":[1.134,-0.0,-0.21],"gen:picker":[1.116,-0.24,0.24],"gen:pie":[1.0,0.15,-0.15],"gen:play":[1.488,-2.37,0.0],"gen:plug":[1.373,-0.0,0.77],"gen:plus":[1.6,0.0,0.0],"gen:power":[1.365,0.0,-0.81],"gen:prev":[1.541,-1.69,-0.0],"gen:printer":[1.0,-0.0,-0.3],"gen:rain":[1.182,-0.03,0.93],"gen:rain-sun":[1.007,1.09,0.84],"gen:record":[1.069,0.0,0.0],"gen:refresh":[1.106,0.01,1.27],"gen:restart":[1.089,1.35,1.25],"gen:right":[1.578,-0.26,0.0],"gen:rocket":[1.083,-0.0,0.43],"gen:save":[1.0,0.11,-0.08],"gen:screen":[1.003,0.0,0.0],"gen:search":[1.047,-0.65,-0.65],"gen:share":[1.097,-0.95,0.0],"gen:sheet":[1.0,0.11,0.0],"gen:shield":[1.295,-0.0,0.57],"gen:shieldok":[1.102,-0.01,0.36],"gen:sitemap":[1.0,-0.0,-0.88],"gen:sleep":[1.119,-1.12,0.75],"gen:slides":[1.0,-0.02,0.5],"gen:snow":[1.357,-0.14,1.51],"gen:snowfall":[1.043,-0.08,-0.76],"gen:sound":[1.185,2.96,0.0],"gen:sound-high":[1.0,-0.2,0.0],"gen:sound-low":[1.0,-0.2,0.0],"gen:sound-mid":[1.0,-0.2,0.0],"gen:sound-off":[1.0,-0.2,0.0],"gen:sound-zero":[1.0,-0.2,0.0],"gen:soundcard":[1.0,-0.25,0.34],"gen:speaker":[1.0,0.0,-0.35],"gen:star":[1.167,-0.0,0.61],"gen:stop":[1.503,0.0,0.0],"gen:storm":[1.21,-0.1,-0.49],"gen:sun":[1.209,0.0,0.0],"gen:swap":[1.438,-0.0,0.0],"gen:task":[1.27,0.49,0.51],"gen:temp":[1.556,0.0,-0.04],"gen:term":[1.0,0.13,-0.13],"gen:trash":[1.0,0.0,-0.75],"gen:type":[1.256,-0.0,1.39],"gen:undo":[1.42,-0.82,-1.31],"gen:up":[1.578,-0.0,0.25],"gen:usb":[1.43,0.09,0.05],"gen:user":[1.088,0.0,-0.72],"gen:user-minus":[1.001,0.79,-1.06],"gen:user-plus":[0.98,0.37,-0.84],"gen:video":[1.189,-0.41,-0.0],"gen:warn":[1.012,-0.0,-0.41],"gen:widget":[1.0,-0.0,-0.0],"gen:wifi":[1.184,-0.0,2.43],"gen:win":[1.0,-0.0,0.3],"gen:wind":[1.308,1.23,0.1],"gen:window":[1.0,-0.11,0.46],"gen:wrench":[1.105,-0.32,0.28],"gen:x":[1.507,-0.0,-0.0],"gen:x-circle":[1.0,-0.0,0.0],"gen:zoom":[1.045,-0.52,-0.52]};
var DISC_SLASH = {"art:wifi-off": "M16.79 15.1 L44.57 45.96", "gen:bell-off": "P 6.37,5.67 18.82,19.68", "gen:bt-off": "P 5.88,5.11 18.24,19.02", "gen:eye-off": "P 4.4,3.45 19.6,20.55", "gen:mic-off": "P 5.45,4.63 18.84,19.7"};
// ---- DISC_FIT END ----------------------------------------------------------------------------------------
function _fit(key) { var f = DISC_FIT[key]; return (f && f.length === 3) ? f : [1, 0, 0]; }
// every stroke width of a drawn glyph divided by the fit scale, so the scaled glyph keeps the tier line
function _unscaleStrokes(markup, s) {
    if (s === 1) return markup;
    return markup.replace(/stroke-width="([\d.]+)"/g, function (m, w) { return 'stroke-width="' + n(+w / s) + '"'; });
}
function artUrl(name, p) {
    var k = "art|" + name + "|" + p.key;
    if (_cache[k]) return _cache[k];
    var g = String(Art.ART[String(name)])
        .replace(/@INK@/g, p.ink).replace(/@ACC@/g, p.r[0]).replace(/@R1@/g, p.r[1]).replace(/@R2@/g, p.r[2])
        .replace(/@R3@/g, p.r[3]).replace(/@R4@/g, p.r[4]).replace(/@G0@/g, p.g0).replace(/@G1@/g, p.g1)
        .replace(/@OK@/g, p.ok).replace(/@BAD@/g, p.bad).replace(/@WARN@/g, p.warn).replace(/@DECO@/g, p.deco)
        .replace(/@FAINT@/g, String(p.faint));
    var sl = DISC_SLASH["art:" + String(name)];   // round 5: the struck line shortened to end inside the ring
    if (sl) g = g.replace('d="' + ART_SLASH + '"', 'd="' + sl + '"');
    var f = _fit("art:" + String(name));          // the family's optical size and centre (DISC_FIT, round 4)
    if (f[0] !== 1 || f[1] !== 0 || f[2] !== 0)
        g = '<g transform="translate(' + f[1] + ' ' + f[2] + ') translate(32 32) scale(' + f[0] + ') translate(-32 -32)">'
            + _unscaleStrokes(g, f[0]) + '</g>';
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
    // the family's optical size and centre (DISC_FIT, round 4): the scale grows the drawing, the stroke shrinks by the
    // same factor, so the line on screen stays 2.44 x 1.72 units = 2.10 px at 32
    var f = _fit("gen:" + k), sw = (DISC_FINE.indexOf(k) >= 0 ? 1.9 : 2.44) / f[0];
    var svg = _shell(p)
        + '<g transform="translate(' + n(32 + f[1]) + ' ' + n(32 + f[2]) + ') scale(' + n3(1.72 * f[0]) + ') translate(-12 -12)" fill="none" stroke="' + p.ink + '" stroke-width="' + n3(sw) + '" stroke-linecap="round" stroke-linejoin="round">'
        + glyphSvg(k, p.ink, p.faint, DISC_SLASH["gen:" + k]) + '</g></svg>';
    _cache[ck] = "data:image/svg+xml;utf8," + encodeURIComponent(svg);
    return _cache[ck];
}

// ---- the ink glyph for the bar glass tiles (mock/bar-layered 2026-11-30) ---------------------------
// A ring-less, ground-less house glyph on a transparent field at the DISC tier optical size, ONE ink, so the
// bar tile and the Start disc are literally one drawing. Same glyphSvg + DISC_FIT as discUrl.
var _etchCache = {};
function glyphEtchUrl(name, color, faint) {
    if (color === undefined || color === null || String(color) === "") return "";
    var r = resolve(name), k = r.glyph, c = String(color), f = faint === undefined ? 0.35 : +faint;
    var key = "etch|" + k + "|" + c + "|" + f;
    if (_etchCache[key]) return _etchCache[key];
    var fit = _fit("gen:" + k), sw = 2.7 / fit[0];
    var svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 64 64\" width=\"64\" height=\"64\">"
        + "<g transform=\"translate(" + n(32 + fit[1]) + " " + n(32 + fit[2]) + ") scale(" + n3(1.72 * fit[0])
        + ") translate(-12 -12)\" fill=\"none\" stroke=\"" + c + "\" stroke-width=\"" + n3(sw)
        + "\" stroke-linecap=\"round\" stroke-linejoin=\"round\">"
        + glyphSvg(k, c, f, DISC_SLASH["gen:" + k]) + "</g></svg>";
    _etchCache[key] = "data:image/svg+xml;utf8," + encodeURIComponent(svg);
    return _etchCache[key];
}
