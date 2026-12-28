.pragma library
// CornerArtPlaces (T-0319, T-0324): which window, which Settings room and which Settings page has which piece of the sky.
// Curated luxury mix: signature windows, main Settings rooms and signature sub-pages wear a piece; utility windows and
// other rooms/pages stay clean black glass. All 28 designs stay available in CornerArt.js.
// One table each, read by AppWindow.qml, Settings.qml and SetPage.qml. A row is all a place needs:
//
//   piece   one of CornerArt.js PIECES. How large it is and where it stands comes from CornerArt.fit (the owner's measure:
//           the moon in Files), so every corner on the system has the same proportion.
//   seed    its own stars
//   dx, dy  moved from there, in pixels (to the left and up: negative): clear of what stands in that corner
//   k       larger or smaller than the common size (1)
//
// Files is not here: its row stands in AppWindow.qml with its own numbers, as the owner approved it.
// Neighbours never share a piece: no two rooms, and no two pages of one room (nor a page and its room).

var WINDOWS = {
    "nyxus-control":    { piece: "giant",     seed: 5,  dx: -100, dy: 5, k: 1.1 },
    "nyxus-calendar":   { piece: "moon",      seed: 7,  dx: -133, dy: -23, k: 0.9 },
    "nyxus-clock":      { piece: "half",      seed: 11, dx: -90 },
    "nyxus-store":      { piece: "planet",    seed: 17, dx: -95, dy: -20, k: 1.1 },
    "nyxus-weather":    { piece: "eclipse",   seed: 19, dx: -90 },
    "nyxus-sysmon-gtk": { piece: "blackhole", seed: 23, dx: -90 }
};

// six curated main Settings rooms ("" is Home); the other seven stay clean black glass.
var ROOMS = {
    "":          { piece: "galaxy",    seed: 201 },
    "system":    { piece: "orbits",    seed: 203 },
    "network":   { piece: "pulsar",    seed: 207 },
    "personal":  { piece: "nebula",    seed: 209 },
    "updates":   { piece: "supernova", seed: 221 },
    "about":     { piece: "planet",    seed: 223 }
};

// twelve signature Settings sub-pages; the rest stay clean black glass.
var PAGES = {
    // System
    "display":       { piece: "eclipse",   seed: 53 },
    "sound":         { piece: "horizon",   seed: 59,  dy: -20 },
    "power":         { piece: "half",      seed: 67 },
    "storage":       { piece: "blackhole", seed: 79 },
    // Bluetooth & devices
    "bluetooth":     { piece: "quasar",    seed: 83 },
    // Network & internet
    "network":       { piece: "giant",     seed: 61 },
    // Apps
    "app-terminal":  { piece: "wormhole",  seed: 341, dx: -110 },
    "app-weather":   { piece: "moon",      seed: 73,  dx: -140 },
    // Time & language
    "datetime":      { piece: "half",      seed: 71 },
    // Privacy & security
    "security":      { piece: "eclipse",   seed: 89 },
    // Updates & backup
    "updates":       { piece: "galaxy",    seed: 47 },
    // About
    "about":         { piece: "giant",     seed: 43 }
};
