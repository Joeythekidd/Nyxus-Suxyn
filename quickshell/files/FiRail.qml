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
    // T-0218: a section of the rail stands open on the glass, so its name carries the Board's rule out to the rail's edge. (The
    // kit's own rail caption, AppNav's `cap`, has no rule to ask for: this is that caption, in its place and its measure.)
    component Head: Item {
        id: hd
        property string label: ""
        Layout.fillWidth: true
        implicitWidth: 200
        implicitHeight: 32
        Accessible.role: Accessible.StaticText
        Accessible.name: hd.label
        AppCap {
            label: hd.label
            ruled: true
            Accessible.ignored: true
            anchors.left: parent.left; anchors.leftMargin: Theme.s5
            anchors.right: parent.right; anchors.rightMargin: Theme.s5
            anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s2
        }
    }
    Head { label: qsTr("Places") }
    FiSideEntry { win: body.win;
        icon: "clock"; label: qsTr("Recent"); path: "recent:///"; art: "folder-recent"
        count: win.recentCount > 0 ? String(win.recentCount) : ""
    }
    FiSideEntry { win: body.win;
        icon: "star"; label: qsTr("Starred"); path: "starred:///"; art: "folder-starred"
        count: win.starredCount > 0 ? String(win.starredCount) : ""
    }
    Repeater {
        model: win.places.filter(function (p) { return p.kind === "place"; })
        delegate: FiSideEntry { win: body.win;
            required property var modelData
            icon: ({ "Home": "home", "Desktop": "display", "Documents": "doc", "Downloads": "dl",
                     "Pictures": "img", "Music": "music", "Videos": "film" })[modelData.label] || "folder"
            art: modelData.label === "Home" ? "user-home" : LookIcons.entryName({ "dir": true, "path": modelData.path })
            label: modelData.label === "Home" ? qsTr("Home") : modelData.label
            path: modelData.path
            info: modelData
            meter: modelData.label === "Home" && win.computer.usedFrac !== undefined ? -1 : -1
        }
    }
    FiSideEntry { win: body.win;
        icon: "trash"; label: qsTr("Trash"); path: "trash:///"; art: win.trashCount > 0 ? "user-trash-full" : "user-trash"
        count: win.trashCount > 0 ? String(win.trashCount) : ""
        info: ({ "label": "Trash", "path": "trash:///" })
    }
    Head { label: qsTr("Bookmarks") }
    Repeater {
        model: win.bookmarks
        delegate: FiSideEntry { win: body.win;
            required property var modelData
            icon: "bookmark"
            art: LookIcons.entryName({ "dir": true, "path": modelData.path })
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
    Head { label: qsTr("Devices") }
    FiSideEntry { win: body.win;
        icon: "disk"
        art: win.driveArt(win.computer)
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
            art: locked ? "" : win.driveArt(modelData)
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
    Head { label: qsTr("Network") }
    Repeater {
        model: win.network
        delegate: FiSideEntry { win: body.win;
            required property var modelData
            icon: "globe"
            art: "network-server"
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
