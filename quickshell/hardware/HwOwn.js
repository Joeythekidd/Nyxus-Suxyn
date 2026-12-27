.pragma library
// THE THINGS' OWN COLOURS (the owner, Dec 23: "certain things have its own color").
// Something that IS something (a kind of device, a kind of file) carries a colour of its own, in its small mark and in
// that mark's soft light in the glass, the same on every page. The colours are the ones the finished icon set
// (nyxus-4k) already draws these things with, two stops of each family exactly as the set has them:
//   rose    sound                              (devices/audio-speakers; a PDF: mimetypes/application-pdf)
//   blue    a network, and what plugs in       (devices/network-wired, drive-removable-media; status/bluetooth-active)
//   green   power and protection               (devices/battery; status/security-high)
//   violet  the machine's own parts            (devices/computer, video-display, drive-harddisk, input-keyboard,
//                                               camera-web)
//   silver  a text or a book                   (mimetypes/text-x-generic; T-0183: file types carry no plum)
// T-0185 (the owner, 2026-12-24: "Use pure white monochrome icons everywhere", colour "strictly for live status", "no
// purple anywhere"): the icon set draws every one of these things in white now, so each family's two values are white.
// The families and the functions stay, so a page still asks by family and nothing else has to change.
// `mark` paints a line mark and its light, `lit` a small word that stands on dark glass. Text, controls and the status
// colours (copper = warm, red = wrong) never take them. This file is the one place the values are written.
var tones = {
    violet: { mark: "#FFFFFF", lit: "#FFFFFF" },
    blue:   { mark: "#FFFFFF", lit: "#FFFFFF" },
    rose:   { mark: "#FFFFFF", lit: "#FFFFFF" },
    green:  { mark: "#FFFFFF", lit: "#FFFFFF" }
};
// a kind of file, by Reader's own names for them
var silver = { mark: "#FFFFFF", lit: "#FFFFFF" };
var files = { pdf: "rose", epub: "silver", txt: "silver", md: "silver" };
function tone(family) { return tones[family] || null; }
function fileTone(kind) { return tones[files[kind]] || silver; }
