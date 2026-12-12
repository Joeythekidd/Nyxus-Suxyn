pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ USB & removable devices.   MODULE 3.
//
// The surface for `UsbWatch.qml`. The watcher owns the device list, the udev
// stream and the udisks2 actions; this page shows them and switches the two
// behaviours on and off. That split is deliberate — read the header of
// `UsbWatch.qml` for why the watch cannot live in a page.
//
// Backend: udev (`udevadm monitor`) for the events, `lsblk -J` for what is
// there, `udisksctl` for mount / unmount / power-off. No sudo anywhere: udisks2
// is a system daemon that does the privileged part behind polkit, which is the
// whole reason a desktop can offer this without asking for a password.
import Quickshell
import QtQuick

SetPage {
    id: page
    property var entry: null

    title: qsTr("USB & removable devices")
    blurb: qsTr("What's plugged in, and what happens when you connect something.")

    // Ask for a fresh read when the page opens. The watcher is event-driven, so
    // its list is already current — this is for the case where it was started
    // with both features off and has never had an event to react to.
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        UsbWatch.refresh();
    }

    Component.onCompleted: UsbWatch.refresh()

    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        readonly property int open_: UsbWatch.devices.filter(function (d) { return d.mount !== ""; }).length
        art: "stick"; artState: ({ on: UsbWatch.devices.length > 0, n: UsbWatch.devices.length })
        heroTitle: !UsbWatch.scanned ? qsTr("Looking at what is plugged in") : UsbWatch.devices.length === 0 ? qsTr("Nothing plugged in") : UsbWatch.devices.length === 1 ? String(UsbWatch.devices[0].name) : qsTr("%1 drives plugged in").arg(UsbWatch.devices.length)
        heroSub: UsbWatch.devices.length === 0 ? qsTr("Plug in a stick, a card or a drive and it appears here by itself") : open_ > 0 ? qsTr("Eject before you pull it out, so nothing is lost") : qsTr("Open it to see its files")
        problem: UsbWatch.lastError
        heroReads: [
            { label: qsTr("Drives"), value: UsbWatch.scanned ? String(UsbWatch.devices.length) : "", pips: Math.min(8, UsbWatch.devices.length), pipsOn: open_, note: UsbWatch.devices.length === 0 ? qsTr("none right now") : qsTr("%1 open").arg(open_) },
            { label: qsTr("On plug-in"), value: UsbWatch.automount ? qsTr("Opens") : qsTr("Waits"), note: UsbWatch.automount ? qsTr("ready by itself") : qsTr("until you open it") },
            { label: qsTr("Notice"), value: UsbWatch.notify ? qsTr("On") : qsTr("Off"), note: UsbWatch.notify ? qsTr("tells you what arrived") : qsTr("arrives silently") } ]
        heroActions: Component { Flow { spacing: 8
            SetButton { text: qsTr("Look again"); icon: "refresh"; onClicked: UsbWatch.refresh() }
            SetButton { text: qsTr("All drives"); icon: "disk"; onClicked: Bus.openSettings("drives") }
        } }
        label: qsTr("USB")
        // the plug (the "usb" disc is the removable-media drawing, which reads as a phone; see report)
        icon: "plug"
        status: UsbWatch.scanned ? qsTr("%1 attached").arg(UsbWatch.devices.length) : qsTr("Reading")
        level: -1      // a count, not a health: neutral (it was green whenever something was plugged in)
        readouts: [
            { label: qsTr("Devices"), value: UsbWatch.scanned ? String(UsbWatch.devices.length) : "—" },
            { label: qsTr("Mounted"), value: UsbWatch.scanned ? String(UsbWatch.devices.filter(function (d) { return d.mount !== ""; }).length) : "—" },
            { label: qsTr("Auto-open"), value: UsbWatch.automount ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Notify"), value: UsbWatch.notify ? qsTr("On") : qsTr("Off") }
        ]
    }

    // ══ WHAT IS PLUGGED IN ═════════════════════════════════════════════
    SetCard {
        heading: qsTr("Connected now")
        tone: page.tone
        note: UsbWatch.lastError !== ""
              ? qsTr("The last action didn't complete.")
              : qsTr("Drives appear and disappear here as you plug them in and pull ")
                + qsTr("them out.")

        SetRow {
            visible: UsbWatch.devices.length === 0
            icon: "disk"
            title: qsTr("Removable drives")
            sub: UsbWatch.scanned ? qsTr("Nothing removable is connected") : qsTr("Looking…")
        }

        Repeater {
            model: UsbWatch.devices

            delegate: SetRow {
                id: dev
                required property var modelData
                readonly property bool mounted: modelData.mount !== ""
                readonly property bool busy: UsbWatch.busyPath === modelData.path

                icon: "disk"
                title: modelData.name
                // ONE trailing item, the button: the size leads the caption (it stood as a value beside the
                // button), and the file system and the connection are named as people name them
                sub: {
                    var bits = [];
                    if (modelData.size !== "")
                        bits.push(modelData.size);
                    var fs = String(modelData.fstype || "").toLowerCase();
                    var fsName = ({ vfat: "FAT32", exfat: "exFAT", ntfs: "NTFS", ext4: "ext4", btrfs: "Btrfs",
                                    xfs: "XFS", f2fs: "F2FS", iso9660: qsTr("Disc image"), udf: "UDF" })[fs];
                    if (fs !== "")
                        bits.push(fsName !== undefined ? fsName : fs.toUpperCase());
                    var bus = String(modelData.bus || "").toLowerCase();
                    if (bus !== "")
                        bits.push(bus === "mmc" ? qsTr("SD card") : bus.toUpperCase());
                    bits.push(dev.mounted ? qsTr("Ready at %1").arg(modelData.mount)
                                          : qsTr("Not opened yet"));
                    return bits.join(" · ");
                }
                // the other two actions are on the row's right-click menu (two buttons stood on one row)
                menuRows: dev.mounted
                    ? [ { label: qsTr("Close, keep it plugged in"), action: function () { UsbWatch.unmount(dev.modelData.path); } } ]
                    : [ { label: qsTr("Eject"), action: function () { UsbWatch.eject(dev.modelData.path); } } ]

                // ONE control: Open while it is closed, Eject once it is open. Eject is a NEUTRAL button:
                // it closes the drive first and then powers it off, so nothing is lost (it was drawn
                // as a danger button and asked twice).
                SetButton {
                    text: dev.mounted ? qsTr("Eject") : qsTr("Open")
                    tone: page.tone
                    busy: dev.busy
                    onClicked: dev.mounted ? UsbWatch.eject(dev.modelData.path)
                                           : UsbWatch.mount(dev.modelData.path)
                }
            }
        }
    }

    // ══ WHAT HAPPENS ON PLUG-IN ════════════════════════════════════════
    SetCard {
        heading: qsTr("When you plug something in")
        tone: page.tone
        note: qsTr("With both of these off, nothing is watching and no background ")
              + qsTr("process runs. Watching only starts while one of them is on.")

        SetRow {
            icon: "bell"
            title: qsTr("Show a notification")
            sub: qsTr("A pop-up naming the drive when it is connected and when it is removed")
            SetSwitch { key: "usb_notify"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            icon: "folder"
            title: qsTr("Open it automatically")
            // (the fact that stood as its own row, "Drives open automatically", is said here)
            sub: qsTr("Opens the drive as soon as it appears · under your own account, no password needed")
            SetSwitch { key: "usb_automount"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            icon: "play"
            title: qsTr("After connecting")
            sub: qsTr("What to do once a drive is ready · Ask shows the plug-in pop-up")

            SetChoice {
                key: "usb_action"
                defaultValue: "nothing"
                tone: page.tone
                options: [
                    { value: "nothing", label: qsTr("Nothing") },
                    { value: "files",   label: qsTr("Open Files") },
                    { value: "ask",     label: qsTr("Ask") }
                ]
            }
        }

        SetRow {
            icon: "refresh"
            title: qsTr("Check again now")
            // (the fact that stood as its own row, "Always up to date", is said here)
            sub: (UsbWatch.devices.length === 1
                  ? qsTr("1 removable drive found")
                  : qsTr("%1 removable drives found").arg(UsbWatch.devices.length))
                 + qsTr(" · the list also updates by itself")

            SetButton {
                text: qsTr("Rescan")
                tone: page.tone
                onClicked: UsbWatch.refresh()
            }
        }

    }

    // TRK-3423 — this page owns the three usb_* keys (the Notifications copy
    // of `usb_notify` became a link), and it was the one settings page with
    // writable keys and NO way to reset them.
    SetResetRow {
        what: qsTr("USB & removable devices")
        keys: ["usb_notify", "usb_automount", "usb_action"]
    }
}
