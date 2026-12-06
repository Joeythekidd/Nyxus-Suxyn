// MailPalette.js — Mail's CONTENT palette (owner rule 2026-11-28, content vs interface colour).
// "Original" view shows a message the way its sender designed it, on paper: that page is CONTENT, like a
// photo, so it does not follow Theme tokens. Everything around it (lists, rails, sheets) is interface = Theme.
// These are the only colour literals Mail has.
.pragma library
var paper = { bg: "#FFFFFF", ink: "#1F2328", dim: "#6A737D", link: "#0B62C4", rule: "#E1E4E8" };
// the grey of quoted lines inside a reply that is SENT (the recipient's mail app shows it, so it is content)
var sentQuote = "#888888";
