import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── the rail ─────────────────────────────────────────────
AppRail {
    id: rail
    required property var win
    required property var body
    AppNav { cap: qsTr("Places") }
    FiSideEntry { win: body.win;
        icon: "clock"; label: qsTr("Recent"); path: "recent:///"
        count: win.recentCount > 0 ? String(win.recentCount) : ""
    }
    FiSideEntry { win: body.win;
        icon: "star"; label: qsTr("Starred"); path: "starred:///"
        count: win.starredCount > 0 ? String(win.starredCount) : ""
    }
    Repeater {
        model: win.places.filter(function (p) { return p.kind === "place"; })
        delegate: FiSideEntry { win: body.win;
            required property var modelData
            icon: ({ "Home": "home", "Desktop": "display", "Documents": "doc", "Downloads": "dl",
                     "Pictures": "img", "Music": "music", "Videos": "film" })[modelData.label] || "folder"
            label: modelData.label === "Home" ? qsTr("Home") : modelData.label
            path: modelData.path
            info: modelData
            meter: modelData.label === "Home" && win.computer.usedFrac !== undefined ? -1 : -1
        }
    }
    FiSideEntry { win: body.win;
        icon: "trash"; label: qsTr("Trash"); path: "trash:///"
        count: win.trashCount > 0 ? String(win.trashCount) : ""
        info: ({ "label": "Trash", "path": "trash:///" })
    }
    AppNav { cap: qsTr("Bookmarks") }
    Repeater {
        model: win.bookmarks
        delegate: FiSideEntry { win: body.win;
            required property var modelData
            icon: "bookmark"
            label: modelData.label
            path: modelData.path
            info: modelData
            section: "bookmark"
        }
    }
    // Add bookmark: a tap bookmarks the folder on screen; folders dropped here each become a bookmark
    // (Finder / Explorer: drag a folder into the sidebar to pin it).
    FiSideEntry { win: body.win;
        id: bmAdd
        icon: "plus"
        label: bmDrop.containsDrag ? qsTr("Drop to bookmark") : qsTr("Add bookmark")
        action: true
        onActivated: if (win.ap && !win.ap.virtualView && win.ap.currentPath.length) win.addBookmark(win.ap.currentPath)
        DropArea {
            id: bmDrop
            anchors.fill: parent
            onEntered: function (drag) { if (!drag.hasUrls) drag.accepted = false; }
            onDropped: function (drop) { win.dropBookmarks(drop); }
        }
        Rectangle { property color swaInk: Theme.swaFill(Theme.swaAccFill, 0.30); SwaPool {}
            anchors.fill: parent
            radius: Theme.r2
            visible: bmDrop.containsDrag
            color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.30)
            border.width: 1
            border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.8)
        }
    }
    AppNav { cap: qsTr("Devices") }
    FiSideEntry { win: body.win;
        icon: "disk"
        label: qsTr("Computer")
        path: "/"
        info: win.computer
        section: "computer"
        count: win.computer.freeText ? String(win.computer.freeText).replace(" free", "") : ""
        meter: win.computer.usedFrac !== undefined ? win.computer.usedFrac : -1
    }
    Repeater {
        model: win.devices
        delegate: FiSideEntry { win: body.win;
            required property var modelData
            // locked = udisks said an administrator must open it (Files never raises that password box);
            // read-only = mounted, but nothing can be written to it. Both stay listed and say what they are.
            readonly property bool locked: modelData.state === "unmounted" && !!modelData.dev && !!win.lockedDevs[modelData.dev]
            icon: locked ? "lock" : (modelData.kind === "phone" ? "phone" : (modelData.removable ? "usb" : "disk"))
            label: modelData.label
            path: modelData.path || ""
            info: modelData
            section: "device"
            dimmed: modelData.state === "unmounted"
            ejectable: modelData.state !== "unmounted"
            // a mounted drive's free space is the meter under its name (and the footer once it is open): with the
            // eject button there is no room for the number too without cutting the drive's name ("KINGS…")
            count: locked ? qsTr("locked")
                 : (modelData.state === "unmounted" ? qsTr("mount") : (modelData.readOnly ? qsTr("read-only") : ""))
            meter: modelData.usedFrac !== undefined ? modelData.usedFrac : -1
        }
    }
    AppNav { cap: qsTr("Network") }
    Repeater {
        model: win.network
        delegate: FiSideEntry { win: body.win;
            required property var modelData
            icon: "globe"
            label: modelData.label
            path: modelData.path || ""
            info: modelData
            section: "network"
            ejectable: true
        }
    }
    FiSideEntry { win: body.win;
        icon: "plus"
        label: qsTr("Connect to server…")
        action: true
        onActivated: win.askConnect()
    }
    Item { Layout.fillHeight: true; implicitHeight: Theme.s4 }
}
