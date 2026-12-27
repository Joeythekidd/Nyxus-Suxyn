pragma Singleton
// Nyxus Suxyn — the USB watch.   MODULE 3.
//
// ── why this is a shell singleton and not part of the Settings page ─────
// The owner's requirement is a toast when a stick goes in. A settings page is
// alive only while it is open, so a watcher living inside one would notify you
// about a device exactly when you were already looking at the device list. The
// watch belongs in the shell, next to the notification server.
//
// This is also the capability `HANDOFF.md` uses as its own worked example:
// *"a capability needs a package AND something that starts it AND a UI
// surface … `udiskie` installed and never launched"*. `udisks2` is packaged;
// nothing started a watcher and nothing surfaced it. This file is the second
// and third of those three, and `SetPageUsb.qml` is the surface.
//
// ── the backend ─────────────────────────────────────────────────────────
//   `udevadm monitor --udev --subsystem-match=block`   the event stream
//   `lsblk -J`                                          what is there now
//   `udisksctl mount/unmount/power-off`                 acting on it
//
// **Events trigger a read; nothing polls.** `udevadm monitor` is a blocking
// stream that costs nothing while idle, and `lsblk` runs only when the kernel
// says something changed. That is the shape `HANDOFF.md`'s hyprlock rule
// demands — the two labels that spawned a subprocess every 50 ms starved the
// event loop and cost a hard reset.
//
// ── why the toast is not raised straight from the udev line ─────────────
// A single stick generates a burst: the disk, then each partition, then the
// filesystem. Toasting per line means four toasts for one action. And the udev
// line carries a kernel name (`sdb1`), not "SanDisk Ultra 32G" — the name a
// person recognises is in `lsblk`. So an event only marks the list dirty; a
// short settle window later the list is re-read and the DIFFERENCE is what
// gets announced, once, in words.
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: watch

    // ── settings, read live ─────────────────────────────────────────────
    // Written by `SetPageUsb.qml` through `SettingsStore`. Read here rather
    // than passed in, so turning the toasts off takes effect immediately in a
    // running shell with no restart and no IPC.
    readonly property bool notify: SettingsStore.boolValue("usb_notify", true)
    readonly property bool automount: SettingsStore.boolValue("usb_automount", true)
    readonly property string afterPlug: SettingsStore.stringValue("usb_action", "nothing")
    property string pendingOpen: ""
    property bool _alive: true
    property bool _destroying: false

    // Every removable block device present, newest read. One entry per
    // FILESYSTEM (a partition you can actually open), plus whole disks that
    // carry a filesystem directly — which is how a great many USB sticks are
    // formatted, and leaving them out is why some sticks "do not appear".
    property var devices: []

    // True between the first read completing and any later one, so the page can
    // tell "nothing is plugged in" from "we have not looked yet".
    property bool scanned: false

    signal deviceAdded(string label, string path)
    signal deviceRemoved(string label)

    // ── the monitor ─────────────────────────────────────────────────────
    // Runs while either feature that needs it is on. With both off there is no
    // subprocess at all — a feature that costs something forever ships switched
    // off, and one switched off should cost nothing.
    //
    // `stdbuf -oL` matters: udevadm block-buffers when its stdout is a pipe, so
    // without it the first event arrives when 4 KB of events have accumulated,
    // which on a desktop is never.
    Process {
        id: monitor
        running: watch._alive && (watch.notify || watch.automount)
        // setpriv --pdeathsig: the kernel ends this helper when the shell that started it goes away
        // (without it every shell restart left one behind; 25 had piled up by 2026-11-27).
        command: ["setpriv", "--pdeathsig", "TERM", "stdbuf", "-oL", "udevadm", "monitor", "--udev",
                  "--subsystem-match=block"]

        onExited: function (code) {
            if (watch._destroying)
                return;
            if (code !== 0)
                console.warn("[UsbWatch] udev monitor exited code " + code);
        }

        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function (line) {
                // UDEV  [12345.678] add      /devices/…/sdb1 (block)
                var m = /^UDEV\s+\[[\d.]+\]\s+(add|remove|change)\s+(\S+)/.exec(line);
                if (!m)
                    return;
                watch._dirty = true;
                settle.restart();
            }
        }

        stderr: SplitParser {
            splitMarker: "\n"
            onRead: function (line) {
                if (String(line).trim() !== "")
                    console.warn("UsbWatch: udevadm — " + line);
            }
        }
    }

    property bool _dirty: false

    // ── was it safe to pull it out? (T-0162) ─────────────────────────────
    // "Safely removed" was said for every drive that went. What came first answers it: a drive that was put away is
    // unmounted first and goes after that; one that was pulled goes first, and udisks clears its mount a moment later.
    // The two are told by two programs, so both write into ONE pipe: the order in it is the order it happened in, however
    // busy the shell is. (Round 1 compared times: the shell's own Eject cuts the power 55 ms after the unmount, and was
    // told the files may be damaged.) `findmnt --poll` sleeps until the kernel changes the mount table; both run only while
    // a removable drive is plugged in, and the second ends with the first.
    property var _mounted: ({})             // path -> is it mounted
    property var _inUse: ({})               // path -> true: it went while it was mounted
    property var _putAway: ({})             // path -> true: the shell itself ejects it, or has
    function _pulled(kernel) {
        for (var i = 0; i < watch.devices.length; ++i) {
            var d = watch.devices[i];
            if (d.kernels.indexOf(kernel) < 0) continue;      // its own name, or what it lies on: an encrypted part goes under its open name
            var m = watch._mounted[d.path];
            if (m === true || (m === undefined && d.mount !== "")) watch._inUse[d.path] = true;
        }
    }
    function _happened(line) {
        var gone = /^UDEV\s+\[[\d.]+\]\s+remove\s+(\S+)/.exec(line);
        if (gone) { watch._pulled(gone[1].replace(/^.*\//, "")); return; }
        var f = String(line).trim().split(/\s+/), path = String(f[1] || "").replace(/\[.*$/, "");      // btrfs: /dev/sdb1[/part]
        if ((f[0] !== "mount" && f[0] !== "umount") || !watch.devices.some(function (d) { return d.path === path; })) return;
        watch._mounted[path] = f[0] === "mount";
        if (f[0] === "mount") delete watch._putAway[path];
        settle.restart();                   // the list says where it is mounted: read it again
    }
    Process {
        id: mounts
        running: watch._alive && watch.notify && watch.devices.length > 0
        command: ["setpriv", "--pdeathsig", "TERM", "bash", "-c",
                  "setpriv --pdeathsig TERM stdbuf -oL udevadm monitor --udev --subsystem-match=block & "
                + "exec stdbuf -oL findmnt --poll --noheadings --raw --output ACTION,SOURCE"]
        stdout: SplitParser { onRead: function (line) { watch._happened(line); } }
        onExited: function (code) { if (!watch._destroying && watch.devices.length > 0 && code !== 0) console.warn("[UsbWatch] findmnt ended with code " + code); }
    }

    // The settle window. Long enough that one stick is one read — a disk plus
    // three partitions plus the filesystem probe land inside 400 ms on every
    // machine this was tried on — and short enough that the toast still feels
    // like a response to the action.
    Timer {
        id: settle
        interval: 700
        repeat: false
        onTriggered: watch.refresh()
    }

    function refresh() {
        if (!watch._alive || watch._destroying)
            return;
        if (!lister.running)
            lister.running = true;
    }

    // ── the read ────────────────────────────────────────────────────────
    // `lsblk -J` is JSON, so there is no column parsing to get wrong. `-o` is
    // explicit because lsblk's default column set differs between versions and
    // a page built on the default breaks on somebody else's machine.
    Process {
        id: lister
        running: false
        command: ["lsblk", "-J", "-b", "-o",
                  "NAME,KNAME,PATH,SIZE,TYPE,RM,HOTPLUG,TRAN,FSTYPE,LABEL,MOUNTPOINT,VENDOR,MODEL"]

        onExited: function (code) {
            if (watch._destroying)
                return;
            if (code !== 0)
                console.warn("[UsbWatch] device list exited code " + code);
        }

        stdout: StdioCollector {
            onStreamFinished: {
                var parsed;
                try {
                    parsed = JSON.parse(String(this.text));
                } catch (e) {
                    console.warn("UsbWatch: lsblk did not return JSON (" + e
                                 + ") — leaving the device list as it was.");
                    return;
                }
                watch._absorb(parsed.blockdevices || []);
            }
        }

        stderr: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() !== "")
                    console.warn("UsbWatch: lsblk — " + String(this.text).trim());
            }
        }
    }

    function _human(bytes) {
        var b = Number(bytes);
        if (!isFinite(b) || b <= 0)
            return "";
        var u = ["B", "KiB", "MiB", "GiB", "TiB"];   // 1024-based
        var i = 0;
        while (b >= 1024 && i < u.length - 1) { b /= 1024; ++i; }
        return (b >= 10 || i === 0 ? Math.round(b) : b.toFixed(1)) + " " + u[i];
    }

    // The name a person recognises, in the order they would recognise it:
    // the volume label they gave it, then the make and model on the casing,
    // and only then the kernel name.
    function _name(d, parent) {
        if (d.label)
            return String(d.label);
        var src = parent || d;
        var vm = [src.vendor, src.model].filter(function (x) {
            return x && String(x).trim() !== "";
        }).map(function (x) { return String(x).trim(); }).join(" ");
        if (vm !== "")
            return vm;
        return String(d.name);
    }

    // Removable in the sense a person means it: you can pull it out. `rm` is
    // the removable-media bit (card readers, some sticks); `hotplug` covers
    // USB and Thunderbolt attachment, which is what most modern sticks report
    // instead. Either one qualifies; internal NVMe reports neither and is
    // correctly absent from this page.
    function _isRemovable(d) {
        return d.rm === true || d.hotplug === true
               || d.tran === "usb" || d.tran === "mmc";
    }

    function _absorb(tree) {
        var found = [];

        // `top` is the physical disk: the outermost parent lsblk gives. A part, and an unlocked encrypted volume
        // inside a part, both lie on it, so whoever counts DISKS reads `disk`, never the volume's own name.
        function visit(d, parent, top, under) {
            var root = top || d;
            var kernels = [String(d.kname || d.name)].concat(under);
            var removable = watch._isRemovable(d)
                            || (parent && watch._isRemovable(parent))
                            || watch._isRemovable(root);
            var kids = d.children || [];

            // A device is offerable when it holds a filesystem. A whole disk
            // with partitions is a container, not a thing you open — but a
            // whole disk formatted directly IS, and that case is common enough
            // on USB sticks that skipping it looks like a bug.
            if (removable && d.fstype && String(d.fstype) !== ""
                    && String(d.fstype) !== "swap") {
                found.push({
                    name: watch._name(d, parent),
                    path: String(d.path),
                    kernel: String(d.name),
                    kernels: kernels,
                    size: watch._human(d.size),
                    fstype: String(d.fstype),
                    mount: d.mountpoint ? String(d.mountpoint) : "",
                    bus: d.tran ? String(d.tran)
                                : (parent && parent.tran ? String(parent.tran) : (root.tran ? String(root.tran) : "")),
                    disk: String(root.name)
                });
            }
            for (var i = 0; i < kids.length; ++i)
                visit(kids[i], d, root, kernels);
        }

        for (var i = 0; i < tree.length; ++i)
            visit(tree[i], null, null, []);

        // ── the difference, which is the only thing worth announcing ────
        var before = {};
        for (var b = 0; b < watch.devices.length; ++b)
            before[watch.devices[b].path] = watch.devices[b];

        var after = {};
        for (var a = 0; a < found.length; ++a)
            after[found[a].path] = found[a];

        var first = !watch.scanned;
        watch.devices = found;
        watch.scanned = true;
        watch._dirty = false;

        // The first read is what is ALREADY plugged in. Announcing those would
        // greet every login with a stack of toasts for things the user has not
        // touched, which is precisely the notification behaviour people turn
        // off and never turn back on.
        if (first)
            return;

        for (var k in after) {
            if (before[k])
                continue;
            var dev = after[k];
            Bus.toastWithdraw(qsTr("%1 was pulled out while in use").arg(dev.name));      // it is back
            if (watch.notify) {
                // TRK-3191: one door. Quiet/DND is Sys.announce's job.
                Sys.announce(dev.name,
                             dev.mount !== ""
                             ? "Connected · ready at " + dev.mount
                             : "Connected · " + dev.size + " " + dev.fstype,
                             "Removable drive",
                             "device-added");
            }
            watch.deviceAdded(dev.name, dev.path);
            if (watch.automount && dev.mount === "")
                watch.mount(dev.path);
            if (watch.afterPlug === "files") {
                if (dev.mount !== "")
                    watch._openFiles(dev.mount);
                else
                    watch.pendingOpen = dev.path;
            }
        }

        if (watch.pendingOpen !== "") {
            var opened = after[watch.pendingOpen];
            if (!opened)
                watch.pendingOpen = "";
            else if (opened.mount !== "") {
                watch._openFiles(opened.mount);
                watch.pendingOpen = "";
            }
        }

        // one card per drive, however many parts it has
        var went = {};
        for (var j in before) {
            if (after[j])
                continue;
            var old = before[j];
            var g = went[old.disk] || (went[old.disk] = { name: old.name, pulled: false });
            if (watch._inUse[old.path] && !watch._putAway[old.path]) { g.pulled = true; g.name = old.name; }
            delete watch._inUse[old.path];
            delete watch._putAway[old.path];
            delete watch._mounted[old.path];
            watch.deviceRemoved(old.name);
        }
        for (var w in went) {
            if (!watch.notify)
                break;
            if (went[w].pulled)
                Bus.announceWith(qsTr("%1 was pulled out while in use").arg(went[w].name),
                                 qsTr("Files that were still being saved to it may be damaged. Plug it in again and check them. Next time, eject it first."),
                                 "Removable drive", "device-removed",
                                 [{ text: qsTr("Open USB"), invoke: function () { Bus.openSettings("usb"); } }], false, false);
            else
                Sys.announce(went[w].name, qsTr("Safely removed"), "Removable drive", "device-removed");
        }
    }

    // ── acting on a device ──────────────────────────────────────────────
    // `udisksctl` rather than `mount`: it goes through the udisks2 daemon over
    // D-Bus, which mounts under `/run/media/$USER` with the right ownership and
    // needs no sudo and no fstab line. `mount(8)` from a desktop shell would
    // need root and is how a settings app ends up wanting a password.
    //
    // `--no-user-interaction` is safe ONLY because of
    // /etc/polkit-1/rules.d/50-nyxus-udisks.rules (2026-11-19): it grants
    // filesystem-mount(-system), encrypted-unlock, eject-media and
    // power-off-drive to local active storage/wheel users. Without it a USB
    // disk udisks marks "system" failed with NotAuthorizedCanObtain and the
    // stick silently never mounted. This is the ONLY automounter; udiskie's
    // exec-once in hypr/conf.d/nyxus-services.conf is commented out so the
    // two no longer race for the same device.
    //
    // One process, reused. A queue is not worth building for an action a person
    // takes one at a time, but the busy flag has to be honest, so the last
    // requested path is remembered for the message.
    property string busyPath: ""
    property string lastError: ""

    Process {
        id: actor
        running: false
        onExited: function (code) {
            if (watch._destroying)
                return;
            if (code !== 0) {
                delete watch._putAway[watch.busyPath];      // it did not go through: what comes first decides
                console.warn("[UsbWatch] mount action exited code " + code);
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var msg = String(this.text).trim();
                watch.lastError = msg;
                if (msg !== "")
                    console.warn("UsbWatch: " + msg);
            }
        }
        onRunningChanged: {
            if (actor.running)
                return;
            if (watch._destroying)
                return;
            watch.busyPath = "";
            // The kernel will emit its own event for a successful mount, but
            // not always for a failure, and the page must not be left showing
            // a stale state either way.
            watch.refresh();
        }
    }

    function _openFiles(mount) {
        if (watch.afterPlug !== "files" || !mount)
            return;
        Quickshell.execDetached(["xdg-open", String(mount)]);
    }

    function mount(path) {
        if (actor.running)
            return;
        watch.lastError = "";
        watch.busyPath = path;
        actor.command = ["udisksctl", "mount", "--no-user-interaction", "-b", path];
        actor.running = true;
    }

    function unmount(path) {
        if (actor.running)
            return;
        watch.lastError = "";
        watch.busyPath = path;
        actor.command = ["udisksctl", "unmount", "--no-user-interaction", "-b", path];
        actor.running = true;
    }

    // Unmount, then cut power to the whole drive — the "safely remove" a person
    // means. Chained in one shell because the second only makes sense if the
    // first succeeded, and the parent disk is what powers down, not the
    // partition: `/dev/sdb1` powered off is not a thing.
    function eject(path) {
        if (actor.running)
            return;
        watch.lastError = "";
        watch.busyPath = path;
        if (watch.notify) {
            Sys.announce("Ejecting",
                         "Wait until it disappears, then unplug.",
                         "Removable drive",
                         "notification");
        }
        watch._putAway[path] = true;
        actor.command = ["sh", "-c",
            'p="$1"; '
          + 'udisksctl unmount --no-user-interaction -b "$p" 2>/dev/null; '
          + 'disk=$(lsblk -no PKNAME "$p" 2>/dev/null); '
          + '[ -n "$disk" ] && p="/dev/$disk"; '
          + 'exec udisksctl power-off --no-user-interaction -b "$p"',
            "sh", path];
        actor.running = true;
    }

    // Read once at startup so the list is populated before anyone opens the
    // page, and so the first plug-in has something to be a difference FROM.
    Component.onCompleted: watch.refresh()

    Component.onDestruction: {
        watch._destroying = true;
        watch._alive = false;
        settle.stop();
        monitor.running = false;
        lister.running = false;
        actor.running = false;
    }

    // Desktop Recents/USB pane calls these. Every function returns a STRING:
    // `qs ipc call` exits 0 even when the target is missing.
    IpcHandler {
        target: "usb"
        function listDevices(): string {
            return JSON.stringify(watch.devices);
        }
        function ejectDev(path: string): string {
            var p = String(path || "");
            if (!p.length)
                return "missing";
            watch.eject(p);
            return "ejecting";
        }
        function unmountDev(path: string): string {
            var p = String(path || "");
            if (!p.length)
                return "missing";
            watch.unmount(p);
            return "unmounting";
        }
        function ready(): string { return "ready"; }
    }
}
