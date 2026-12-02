import QtQuick

// AppInst — the apps' summary. It USED to derive from SetInstClassic (the hero
// instrument as it was before the Settings rebuild): a lifted, bracketed card
// with a row of jumbo read-outs in the wide display face. That card is what
// renders as an empty box with three square glyphs in it on Calendar, Viewer,
// Store and Sysmon (see AppStat.qml for why the squares are really zeros).
//
// It now derives from AppSummary — the app kit's row + crystal-tile summary —
// so every app that opens on an AppInst gets the shell's grammar with no edit
// of its own. The contract is unchanged: `label`, `status`, `level`, `live`,
// `headline`, `subtitle`, `readouts`, `pip*`, `ring*`, `spark*`, `disc`,
// `icon`, `pad`, `padTop` all still mean what they meant.
//
// An app that has had its depth pass sets `stats` instead of `readouts`:
// the same shape with any number of entries, each of which may carry a
// `unit`, a `level`, a `meter` and a `lit` flag.
AppSummary {
}
