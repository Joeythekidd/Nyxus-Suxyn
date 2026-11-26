import QtQuick

// AppInst — the app-window instrument header/readout block (2026-11-25).
// SetInstGeneric with app-sized padding, so apps and Settings pages share ONE
// component and one set of props (label, status, level, live, headline,
// subtitle, readouts, ring*, pip*, spark). Sits at the top of an AppWindow
// content slot:
//   AppInst { label: qsTr("Location"); status: qsTr("Live");
//             readouts: [{label: "Items", value: "42"}] }
SetInstGeneric {
    pad: Theme.s6
    padTop: Theme.s5
}
