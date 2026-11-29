// MenuDangerLive - HARNESS ONLY (popups-safety): the REAL MenuCard with the desktop file menu's last rows as
// ContextMenu.iconEntries builds them (Rename…, Scan, Move to Trash, Delete permanently [danger, confirm:true],
// Properties), on the owner's starfield. PV_VIEW "rest" = nothing armed (the danger row lit by the keyboard),
// "armed" = Delete permanently pressed once: "Confirm: Delete permanently".
import QtQuick
import Quickshell
PreviewKit {
    id: kit
    readonly property string view: Quickshell.env("PV_VIEW") || "rest"
    name: "BRANCH MenuCard.qml - a danger row " + kit.view
    sceneW: 700; sceneH: 520
    MenuCard {
        id: card
        x: 220; y: 60
        hostX: 220; hostY: 60; boundsW: 700; boundsFloor: 520
        title: "holiday-photos.zip"
        entries: [
            { label: "Extract here",       icon: "dl",     action: function () {} },
            { label: "Create archive",     icon: "layers", action: function () {} },
            { separator: true },
            { label: "Rename…",            icon: "pen",    action: function () {} },
            { label: "Scan with Hemera",   icon: "shield", action: function () {} },
            { separator: true },
            { label: "Move to Trash",      icon: "trash",  action: function () {} },
            { label: "Delete permanently", icon: "x", danger: true, confirm: true, action: function () {} },
            { separator: true },
            { label: "Properties",         icon: "info",   action: function () {} }
        ]
        Component.onCompleted: card.currentIndex = 7
    }
    // armed late (grab at PV_WAIT 9 s; an armed row disarms 4 s after the press)
    Timer { interval: 7000; running: kit.view === "armed"; onTriggered: { card.activateRow(7, true); console.log("PV: armed " + card.armedIndex); } }
}
