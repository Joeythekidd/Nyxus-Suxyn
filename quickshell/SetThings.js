// SetThings.js: the ONE name map of Settings (T-0166). A row, a tile or a side entry names what it is about by a house
// glyph ("disk", "wifi", "folder"); where that is a REAL thing (a device, a connection, a kind of file, a place, an app,
// a state) this map gives the theme's name of its icon, and SetDisc shows that icon in its own strong colour through
// the shared parts of LookIcons (Sign for a state sign, thing() for a device, own() for an app, a folder or a sheet).
// A name that is not here is a control or a setting (gear, refresh, search, key, clock ...): it keeps its quiet glyph,
// white (T-0179: colour belongs to a real thing drawn as its full icon; a plain line symbol with tinted lines looks weak).
// Only names live here: no colour and no drawing. A thing the theme does not draw yet is listed under NOT_DRAWN, so
// the list of missing drawings can be read off this file.
.pragma library

var REAL = {
    // ---- states the theme draws in colour (LookIcons.tint) ----
    "wifi": "network-wireless-signal-excellent", "network-wireless": "network-wireless-signal-excellent",
    "wifi-4": "network-wireless-signal-excellent", "wifi-3": "network-wireless-signal-good", "wifi-2": "network-wireless-signal-ok",
    "wifi-1": "network-wireless-signal-weak", "wifi-0": "network-wireless-signal-none", "wifi-off": "network-wireless-disabled",
    "bt": "bluetooth-active", "bt-off": "bluetooth-disabled", "preferences-system-bluetooth": "bluetooth-active",
    "bell": "notifications", "bell-off": "notifications-disabled",
    "mic": "microphone-sensitivity-high", "mic-off": "microphone-sensitivity-muted",
    "sound": "audio-volume-high", "sound-high": "audio-volume-high", "sound-mid": "audio-volume-medium",
    "sound-low": "audio-volume-low", "sound-off": "audio-volume-muted",
    "sun": "display-brightness",
    // (a guard's shield is not here, T-0179: it states a condition, whole, partly or not on. Such a symbol keeps what it had
    //  before the colour; the page says how things stand in words, and in the large shield where it has one.)
    // ---- devices (LookIcons.thing) ----
    "disk": "drive-harddisk", "drive-harddisk": "drive-harddisk", "usb": "drive-removable-media", "drive-removable-media": "drive-removable-media",
    "sdcard": "media-flash", "kb": "input-keyboard", "mouse": "input-mouse",
    "display": "video-display", "screen": "video-display", "video-display": "video-display", "computer-laptop": "computer",
    "phone": "phone", "printer": "printer", "cam": "camera-web", "headphones": "audio-headphones", "speaker": "audio-speakers",
    "network-wired": "network-wired", "network-wired-disconnected": "network-wired", "battery": "battery",
    // ---- places and kinds of file (LookIcons.own) ----
    "folder": "folder", "home": "user-home", "trash": "user-trash", "img": "image-x-generic", "music": "audio-x-generic",
    "video": "video-x-generic", "file": "text-x-generic", "doc": "x-office-document", "box": "package-x-generic",
    "cloud": "folder-cloud", "sitemap": "network-workgroup",
    // ---- the system's own apps ----
    "cal": "nyxus-calendar", "calc": "nyxus-calculator", "term": "nyxus-terminal", "media": "nyxus-media",
    "system-software-update": "system-software-update"
};

// A page's or a tile's large drawing (the kinds of SetHeroArt.js) and a picture tile's (SetPickArt.js) that show a real
// thing: the theme's name of it. The other kinds are drawings of a setting or a reading (windows, layers, a pulse).
// The search asks here for a page's small sign. The large pictures are one family since T-0184 (SetHeroArt.js): of these
// names only an app of the system ("nyxus-...") is shown as the theme's own file there, which is a tile of that family.
var ART = {
    laptop: "computer", tower: "computer", monitor: "video-display", speaker: "audio-speakers", headphones: "audio-headphones",
    disk: "drive-harddisk", drives: "drive-harddisk", stick: "drive-removable-media", printer: "printer", mouse: "input-mouse", keyboard: "input-keyboard",
    wifi: "network-wireless", battery: "battery", bell: "notifications",
    calc: "nyxus-calculator", note: "nyxus-notes", play: "nyxus-media", weather: "nyxus-weather", bag: "nyxus-store",
    prompt: "nyxus-terminal", browser: "nyxus-browser", update: "system-software-update",
    "out-headphones": "audio-headphones", "out-display": "video-display", "out-speaker": "audio-speakers"
};
function art(kind, state) {
    var k = String(kind || "");
    if (k === "bluetooth") return state && state.on === false ? "bluetooth-disabled" : "bluetooth-active";
    return Object.prototype.hasOwnProperty.call(ART, k) ? ART[k] : "";
}

// things Settings names that the theme has no drawing of yet (they keep the house glyph until it has)
var NOT_DRAWN = ["user", "network-vpn", "chip", "log", "plug", "gamepad", "pad"];      // ("pad" is the game controller)

// The theme's name for what a caller asks for: its own name first (`want`: a row's `icon`, as written), then the drawn
// disc's name, then the house glyph. An app of the system names itself ("nyxus-notes"), and so does a name this map has
// already given (the search asks with a page's drawing, art()). "" = not a thing.
var _given = null;
function given(k) {
    if (_given === null) {
        _given = { "bluetooth-active": true, "bluetooth-disabled": true };
        for (var r in REAL) _given[REAL[r]] = true;
        for (var a in ART) _given[ART[a]] = true;
    }
    return Object.prototype.hasOwnProperty.call(_given, k);
}
function name(want, disc, glyph) {
    var asked = [String(want || ""), String(disc || ""), String(glyph || "")];
    for (var i = 0; i < asked.length; i++) {
        var k = asked[i];
        if (k === "") continue;
        if (Object.prototype.hasOwnProperty.call(REAL, k)) return REAL[k];
        if (/^nyxus-[a-z-]+$/.test(k) || given(k)) return k;
    }
    return "";
}

// ---- a small sign has no tone of its own ---------------------------------------------------------------------------------
// T-0175 gave every leading symbol one of the theme's strong tones; T-0179 took that back for Settings' own lists and rows
// (the owner: "the icone can go back to how they just were right before the color"). T-0185 took the rest back (the owner,
// 2026-12-24: every app and Settings page must match): the apps' side lists and the pages' own centerpieces are white
// too, so the map of tones (INK, ink, sign, coloured) is gone and nothing here names a colour for a line symbol. Colour
// is left to what means something: a state sign of the theme (LookIcons.Sign), a guard (artInk below), a reading.

// The large drawings of the pages, Home and the sections (the kinds of SetHeroArt.js). T-0175 stood each in one strong tone;
// T-0184 took that back (the owner, 2026-12-24: one finished set, white and silver, colour only where it means
// something). A drawing carries its own small accent now (the globe's blue, the battery's green: SetHeroArt.js). What is
// still asked here is the one colour that changes with what is true: a guard says how things stand.
//   "E" whole   "A" off, or only partly on: look out   "" not read yet: no colour, nothing is claimed   "" any other drawing
function artInk(kind, state) {
    if (kind !== "shield" && kind !== "wall") return "";
    if (state && state.wait === true) return "";
    var m = state && state.m || 1, n = !state || state.n === undefined ? (state && state.on === false ? 0 : m) : state.n;
    return n < m ? "A" : "E";
}
