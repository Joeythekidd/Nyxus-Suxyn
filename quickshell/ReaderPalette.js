// ReaderPalette.js — the READER's CONTENT palette (owner rule 2026-11-28, content vs interface colour).
//
// The reading surface is CONTENT, like a photo or a video's black: it is the colour of the page the
// reader chose (Paper, Sepia, Night, Nyxus), not the colour of the interface, so it does NOT follow
// Theme tokens. Everything around it — toolbar, rail, sheets, menus — is interface and uses Theme.
// These are the only colour literals the Reader has; they live here, by name, and nowhere else.
.pragma library

// Reading themes. ink = body text, dim = captions / headers, link = links, sel = selection fill,
// selInk = selected text, rule = hairlines inside the page, dark = the page is dark.
var themes = {
    paper:  { label: "Paper",  bg: "#F7F3EA", ink: "#2A2622", dim: "#8B8273", link: "#8A2A5C",
              sel: "#E3D3DA", selInk: "#1C1A17", rule: "#DDD5C6", dark: false },
    sepia:  { label: "Sepia",  bg: "#F1E4C9", ink: "#4A3826", dim: "#9A8466", link: "#8A4F1F",
              sel: "#DDC69A", selInk: "#2E2215", rule: "#D9C7A2", dark: false },
    night:  { label: "Night",  bg: "#17181B", ink: "#CFCAC0", dim: "#7F7B73", link: "#D9A0BC",
              sel: "#4A3B43", selInk: "#F1EEE8", rule: "#2B2D31", dark: true },
    nyxus:  { label: "Nyxus",  bg: "#070608", ink: "#ECE8EB", dim: "#8E868B", link: "#D9A0BC",
              sel: "#561338", selInk: "#FFFFFF", rule: "#241A20", dark: true }
};
var themeOrder = ["paper", "sepia", "night", "nyxus"];

// The PDF page is drawn by poppler; its tone is a filter the backend applies (none / sepia / night).
// What sits AROUND the page (the desk) follows the reading theme's darkness.
var desk = { light: "#0C0B0C", dark: "#050505" };
var paperShadow = "#000000";
// the blank page before poppler's picture arrives, per tone, and the page number shown on it
var pagePaper = { none: "#FFFFFF", sepia: "#F1E4C9", night: "#1C1C1F" };
var formInk = { light: "#1A1814", dark: "#E8E4DA" };   // text typed into a PDF form field
var pageNum = { light: "#B9B3A8", dark: "#55555A" };

// Highlight colours: the five markers. `fill` is drawn under the words; alpha is chosen for the
// page's darkness so ink stays readable on both.
var marks = {
    yellow: { label: "Yellow", fill: "#F4CF57" },
    green:  { label: "Green",  fill: "#7FD08A" },
    blue:   { label: "Blue",   fill: "#6EBDF0" },
    pink:   { label: "Pink",   fill: "#F08FBD" },
    purple: { label: "Purple", fill: "#C79BF0" }
};
var markOrder = ["yellow", "green", "blue", "pink", "purple"];
function markAlpha(dark) { return dark ? 0.34 : 0.46; }

// Find: every match washed in wine, the current one in the amber that marks "here" (T-0209: no teal, no copper).
var findAll = "#B04A80";
var findNow = "#FFBB12";

// Covers the library draws for a book that has none (text, Markdown, a PDF still rendering):
// deep two-tone grounds in black, grey and wine, picked from the title so a book always gets the same one.
var coverGrounds = [
    ["#34343A", "#17171A"], ["#560F36", "#22061A"], ["#1C1B1E", "#070708"], ["#4A4A50", "#232326"],
    ["#2E0A1E", "#0B0508"], ["#565459", "#2B2A2D"], ["#701848", "#34102A"], ["#27262A", "#401029"]
];
var coverInk = "#FFFFFF";
var coverDim = "#D2CED1";
var coverRule = "#FFFFFF";
var coverSpine = "#FFFFFF";
function coverFor(title) {
    var s = String(title || ""), h = 0;
    for (var i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) % 100003;
    return coverGrounds[h % coverGrounds.length];
}

// Typefaces for books. `family` falls back to the next installed face if one is missing.
var fonts = {
    serif:   { label: "Serif",    family: "Noto Serif" },
    classic: { label: "Classic",  family: "DejaVu Serif" },
    sans:    { label: "Sans",     family: "Inter" },
    mono:    { label: "Mono",     family: "JetBrainsMono Nerd Font Mono" }
};
var fontOrder = ["serif", "classic", "sans", "mono"];
