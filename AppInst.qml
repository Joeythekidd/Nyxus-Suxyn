import QtQuick

// The apps' hero instrument. It derives from SetInstClassic (the instrument as it was), not from
// SetInstGeneric, which the Settings rebuild turned into a one-row section (2026-11-28). The apps
// are a later surface of the redesign; until their pass they look exactly as they did.
SetInstClassic {
    pad: Theme.s6
    padTop: Theme.s5
}
