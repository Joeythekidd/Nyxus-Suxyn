pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Privacy & Security ▸ Privacy.
// Clipboard history is cliphist (already watching). Clear happens in this
// window. No location daemon is claimed.
//
// TRK-4300 (item 20) · RECENT FILES + APP PERMISSIONS. Recent files is GTK's
// shared list (~/.local/share/recently-used.xbel). "Clear" REWRITES it as an
// empty, valid xbel document (temp file + mv in the same folder) — never
// `rm`: a missing file and an empty list are not the same thing to every
// reader. The "remember" switch is the GNOME privacy key GTK's Wayland
// backend reads; it is shown only when that schema/key exists. App
// permissions are the xdg-desktop-portal permission store, read with
// `flatpak permission-list --json` (it also holds grants for portal-using
// apps that are not Flatpaks). Reset is `flatpak permission-reset APPID`,
// which clears EVERY stored permission of that one app — the page says so.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Privacy")
    blurb: qsTr("What this desktop remembers, and what shows on a locked screen.")

    property string lastNote: ""
    property int clipCount: -1
    property var deviceStatus: ({
        camera: { devices: [], in_use: [], active: false },
        microphone: { muted: null, mute_available: false, in_use: [], active: false },
        summary: { real_block_available: false }
    })
    property string deviceError: ""

    // Recent files (GTK recently-used.xbel)
    property int recentCount: -1          // -1 reading, -2 no file
    property string recentNote: ""
    property bool rememberKnown: false    // schema + key exist
    property bool rememberOn: true
    // Portal permission store
    property bool hasFlatpak: false
    property bool permsRead: false
    property var permApps: []             // [{ app, rows: [{ table, object, permissions }] }]
    property string permNote: ""
    property string resetApp: ""

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        clipCountProc.running = true;
        deviceProc.running = true;
        recentProc.running = true;
        rememberProc.running = true;
        permProc.running = true;
    }

    Component.onCompleted: {
        clipCountProc.running = true;
        deviceProc.running = true;
        recentProc.running = true;
        rememberProc.running = true;
        permProc.running = true;
    }

    function permLabel(table, object) {
        var t = String(table), o = String(object);
        if (t === "devices" && o === "camera") return qsTr("Camera");
        if (t === "devices" && o === "microphone") return qsTr("Microphone");
        if (t === "devices" && o === "speakers") return qsTr("Speakers");
        if (t === "location") return qsTr("Location");
        if (t === "screenshot") return qsTr("Screenshots");
        if (t === "screencast") return qsTr("Screen sharing");
        if (t === "remote-desktop") return qsTr("Remote desktop");
        if (t === "background") return qsTr("Run in background");
        if (t === "notifications") return qsTr("Notifications");
        if (t === "wallpaper") return qsTr("Set wallpaper");
        if (t === "inhibit") return qsTr("Keep awake");
        return t + " / " + o;
    }

    function permValue(p) {
        var v = String(p || "").split(",")[0].trim();
        if (v === "yes") return qsTr("allowed");
        if (v === "no") return qsTr("denied");
        if (v === "ask") return qsTr("asks");
        return v === "" ? qsTr("set") : v;
    }

    function permSummary(rows) {
        var out = [];
        for (var i = 0; i < rows.length; ++i)
            out.push(page.permLabel(rows[i].table, rows[i].object) + " " + page.permValue(rows[i].permissions));
        return out.join(" · ");
    }

    function cameraRows() {
        return (page.deviceStatus.camera && page.deviceStatus.camera.in_use) || [];
    }

    function microphoneRows() {
        return (page.deviceStatus.microphone && page.deviceStatus.microphone.in_use) || [];
    }

    function usesText(rows, emptyText) {
        if (!rows || rows.length === 0)
            return emptyText;
        var out = [];
        for (var i = 0; i < rows.length; ++i) {
            var r = rows[i];
            var name = String(r.app || qsTr("Unknown app"));
            if (r.pid)
                name += " · pid " + r.pid;
            if (r.device)
                name += " · " + r.device;
            out.push(name);
        }
        return out.join("\n");
    }

    function cameraDeviceText() {
        var devs = (page.deviceStatus.camera && page.deviceStatus.camera.devices) || [];
        if (devs.length === 0)
            return qsTr("No /dev/video* devices reported");
        return devs.join(" · ");
    }

    function micMuteText() {
        var muted = page.deviceStatus.microphone ? page.deviceStatus.microphone.muted : null;
        if (muted === true)
            return qsTr("Muted");
        if (muted === false)
            return qsTr("Live");
        return qsTr("Unknown");
    }

    function setMicMute(on) {
        micProc.command = ["sh", "-c",
            'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
          + 'exec nyxus-privacy-devices mic-mute "$1"',
            "sh", on ? "on" : "off"];
        micProc.running = true;
    }

    Process {
        id: wipe
        running: false
        command: ["cliphist", "wipe"]
        onExited: function (code) {
            page.lastNote = code === 0 ? "Clipboard history cleared." : "cliphist did not clear (not running, or not packaged).";
            if (code === 0)
                page.clipCount = 0;
            else
                clipCountProc.running = true;
        }
    }

    Process {
        id: clipCountProc
        running: false
        command: ["sh", "-c",
            'command -v cliphist >/dev/null 2>&1 || { echo missing; exit 0; }; '
          + 'n=$(cliphist list 2>/dev/null | wc -l); echo "$n"']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                if (t === "missing")
                    page.clipCount = -2;
                else {
                    var n = parseInt(t, 10);
                    page.clipCount = isNaN(n) ? -1 : n;
                }
            }
        }
    }

    Process {
        id: deviceProc
        running: false
        command: ["sh", "-c",
            'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
          + 'if command -v nyxus-privacy-devices >/dev/null 2>&1; '
          + 'then exec nyxus-privacy-devices status --json; fi; echo "__NOCHECK__"']
        stdout: StdioCollector {
            onStreamFinished: {
                var text = String(this.text).trim();
                if (text === "" || text.indexOf("__NOCHECK__") >= 0) {
                    page.deviceError = qsTr("nyxus-privacy-devices is not installed");
                    return;
                }
                try {
                    page.deviceStatus = JSON.parse(text);
                    page.deviceError = "";
                } catch (e) {
                    page.deviceError = qsTr("Privacy device status could not be read");
                    console.warn("Privacy devices parse failed: " + e);
                }
            }
        }
    }

    Process {
        id: micProc
        running: false
        onRunningChanged: {
            if (!running)
                deviceProc.running = true;
        }
        onExited: function (code) { page.track(code, qsTr("Could not change the microphone setting.")); }
    }

    Process {
        id: recentProc
        running: false
        command: ["sh", "-c",
            'f="${XDG_DATA_HOME:-$HOME/.local/share}/recently-used.xbel"; '
          + '[ -f "$f" ] || { echo none; exit 0; }; grep -c "<bookmark " "$f" || true']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                if (t === "none") { page.recentCount = -2; return; }
                var n = parseInt(t, 10);
                page.recentCount = isNaN(n) ? 0 : n;
            }
        }
    }

    // Rewrite as an empty, valid document. Same folder temp + mv, so a
    // reader never sees a half-written file; mode 600 like GTK writes it.
    Process {
        id: recentClear
        running: false
        command: ["sh", "-c",
            'f="${XDG_DATA_HOME:-$HOME/.local/share}/recently-used.xbel"; t="$f.nyxus-new"; '
          + 'umask 077; printf "%s\\n" \'<?xml version="1.0" encoding="UTF-8"?>\' '
          + '\'<xbel version="1.0"\' '
          + '\'      xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks"\' '
          + '\'      xmlns:mime="http://www.freedesktop.org/standards/shared-mime-info"\' '
          + '\'></xbel>\' > "$t" && mv -f "$t" "$f"']
        onExited: function (code) {
            page.recentNote = code === 0
                ? qsTr("Recent files cleared. Apps that are open now may add new ones as you use them.")
                : qsTr("Could not rewrite the recent files list (exit %1).").arg(code);
            recentProc.running = true;
        }
    }

    Process {
        id: rememberProc
        running: false
        command: ["sh", "-c",
            'command -v gsettings >/dev/null 2>&1 || exit 0; '
          + 'gsettings list-keys org.gnome.desktop.privacy 2>/dev/null | grep -qx remember-recent-files || exit 0; '
          + 'echo "v=$(gsettings get org.gnome.desktop.privacy remember-recent-files)"']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                page.rememberKnown = t.indexOf("v=") === 0;
                if (page.rememberKnown)
                    page.rememberOn = t.slice(2).trim() === "true";
            }
        }
    }

    Process {
        id: rememberSet
        running: false
        onExited: function (code) {
            if (code !== 0)
                page.recentNote = qsTr("gsettings did not accept the change (exit %1).").arg(code);
            rememberProc.running = true;   // show what is stored, not what we asked
        }
    }

    Process {
        id: permProc
        running: false
        command: ["sh", "-c",
            'command -v flatpak >/dev/null 2>&1 || { echo __NOFLATPAK__; exit 0; }; '
          + 'flatpak permission-list --json 2>/dev/null || echo "[]"']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                if (t.indexOf("__NOFLATPAK__") >= 0) {
                    page.hasFlatpak = false;
                    page.permsRead = true;
                    return;
                }
                page.hasFlatpak = true;
                var rows = [];
                try { rows = JSON.parse(t || "[]"); } catch (e) { rows = []; page.permNote = qsTr("The permission list could not be read."); }
                var byApp = {}, order = [];
                for (var i = 0; i < rows.length; ++i) {
                    var r = rows[i];
                    var app = String(r.app || "");
                    if (app === "")
                        continue;
                    if (!byApp[app]) { byApp[app] = []; order.push(app); }
                    byApp[app].push({ table: String(r.table || ""), object: String(r.object || ""),
                                      permissions: String(r.permissions || "") });
                }
                order.sort();
                page.permApps = order.map(function (a) { return { app: a, rows: byApp[a] }; });
                page.permsRead = true;
            }
        }
    }

    Process {
        id: permReset
        running: false
        stderr: StdioCollector { id: permResetErr }
        onExited: function (code) {
            page.permNote = code === 0
                ? qsTr("Reset %1. It will ask again the next time it needs something.").arg(page.resetApp)
                : qsTr("Could not reset %1: %2").arg(page.resetApp)
                      .arg(String(permResetErr.text || "").trim() || ("exit " + code));
            permProc.running = true;
        }
    }

    SetInstGeneric {
        label: qsTr("Privacy")
        status: (page.cameraRows().length + page.microphoneRows().length) > 0 ? qsTr("In use") : qsTr("Idle")
        level: (page.cameraRows().length + page.microphoneRows().length) > 0 ? 1 : 0
        live: qsTr("devices · history")
        readouts: [
            { label: qsTr("Camera"), value: page.deviceStatus.camera && page.deviceStatus.camera.active ? qsTr("In use") : qsTr("Idle"), level: page.deviceStatus.camera && page.deviceStatus.camera.active ? 1 : 0 },
            { label: qsTr("Mic"), value: page.micMuteText(), level: page.deviceStatus.microphone && page.deviceStatus.microphone.active ? 1 : 0 },
            { label: qsTr("Clipboard"), value: page.clipCount >= 0 ? String(page.clipCount) : "—" },
            { label: qsTr("Recent"), value: page.recentCount >= 0 ? String(page.recentCount) : "—" }
        ]
    }

    SetCard {
        heading: qsTr("Clipboard")
        tone: page.tone
        note: qsTr("The flyout already shows this history. Passwords should not be kept — cliphist is the watcher, not a password manager.")

        SetIceFace {
            kicker: qsTr("CLIPBOARD")
            reading: page.clipCount >= 0 ? String(page.clipCount) : (page.clipCount === -2 ? "—" : "…")
            caption: qsTr("Clear clipboard history")
            detail: page.clipCount === -2
                    ? qsTr("cliphist is not on PATH")
                    : (page.clipCount === 1
                       ? qsTr("1 entry on this account")
                       : qsTr("%1 entries on this account").arg(page.clipCount >= 0 ? page.clipCount : 0))
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4

            SetButton {
                text: qsTr("Clear")
                danger: true
                confirmText: qsTr("Clear all clips")
                tone: page.tone
                busy: wipe.running
                enabled: page.clipCount !== -2
                onClicked: wipe.running = true
            }
        }

        SetIceFace {
            visible: page.lastNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.lastNote
        }
    }

    SetCard {
        heading: qsTr("Recent files")
        tone: page.tone
        note: qsTr("The shared list of recently opened files that file pickers and GTK apps show. Apps with their own history keep it separately.")

        SetRow {
            glyph: "\uf1da"
            title: qsTr("Recent files list")
            sub: page.recentCount === -2 ? qsTr("No list on this account yet")
                 : (page.recentCount < 0 ? qsTr("Reading…")
                    : (page.recentCount === 1 ? qsTr("1 file remembered") : qsTr("%1 files remembered").arg(page.recentCount)))
            valueText: page.recentCount >= 0 ? String(page.recentCount) : ""

            SetButton {
                text: qsTr("Clear recent files")
                danger: true
                confirmText: qsTr("Click again to clear the list")
                tone: page.tone
                busy: recentClear.running
                enabled: page.recentCount > 0 && !recentClear.running
                onClicked: recentClear.running = true
            }
        }

        SetRow {
            glyph: "\uf017"
            title: qsTr("Remember recent files")
            sub: qsTr("Off, GTK apps stop adding to the list. It does not clear what is already there.")
            available: page.rememberKnown
            unavailableReason: qsTr("The GNOME privacy setting is not installed on this system")

            SetSwitch {
                checked: page.rememberOn
                enabled: page.rememberKnown && !rememberSet.running
                tone: page.tone
                onToggled: function (v) {
                    rememberSet.command = ["gsettings", "set", "org.gnome.desktop.privacy",
                                           "remember-recent-files", v ? "true" : "false"];
                    rememberSet.running = true;
                }
            }
        }

        SetIceFace {
            visible: page.recentNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.recentNote
        }
    }

    SetCard {
        heading: qsTr("App permissions")
        tone: page.tone
        note: qsTr("What you allowed or refused when an app asked through the desktop portal — camera, microphone, location, screen sharing and more. Reset clears every stored answer for that app, so it asks again.")

        SetRow {
            visible: !page.permsRead || !page.hasFlatpak
            glyph: "\uf505"
            title: qsTr("Stored app permissions")
            sub: !page.permsRead ? qsTr("Reading…") : ""
            available: !page.permsRead || page.hasFlatpak
            unavailableReason: qsTr("The flatpak tool is not installed, so the permission store cannot be read")
        }

        SetIceFace {
            visible: page.permsRead && page.hasFlatpak && page.permApps.length === 0
            compact: true
            kicker: qsTr("PERMISSIONS")
            caption: qsTr("No app has stored a permission yet")
        }

        Repeater {
            model: page.permApps
            delegate: SetRow {
                id: permRow
                required property var modelData
                glyph: "\uf505"
                title: String(permRow.modelData.app)
                sub: page.permSummary(permRow.modelData.rows)

                SetButton {
                    text: qsTr("Reset")
                    danger: true
                    confirmText: qsTr("Click again — resets all of its permissions")
                    tone: page.tone
                    busy: permReset.running && page.resetApp === String(permRow.modelData.app)
                    enabled: !permReset.running
                    onClicked: {
                        page.resetApp = String(permRow.modelData.app);
                        permReset.command = ["flatpak", "permission-reset", page.resetApp];
                        permReset.running = true;
                    }
                }
            }
        }

        SetIceFace {
            visible: page.permNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.permNote
        }
    }

    SetCard {
        heading: qsTr("Location")
        tone: page.tone
        note: qsTr("This image does not run a location daemon. Nothing here can look like it turns tracking on.")

        SetRow {
            title: qsTr("Location services")
            available: false
            unavailableReason: qsTr("Not on this image. Weather uses a one-shot lookup when you ask, not a tracker.")
        }
    }

    SetCard {
        heading: qsTr("Camera and microphone")
        tone: page.tone
        // Release item 60, 2026-09-17: the useful privacy fact is "who is
        // using this now", so the helper reads PipeWire/PulseAudio plus
        // /proc fd owners. The control is intentionally honest: this session
        // can mute a microphone, but a real camera/mic block needs a privileged
        // device-policy backend that is not installed here.
        note: qsTr("Shows which applications are using camera or microphone right now. The microphone switch below is a mute, not a security block; a real block needs a privileged device-policy backend.")

        SetRow {
            visible: page.deviceError !== ""
            glyph: ""
            title: qsTr("Device privacy status unavailable")
            sub: page.deviceError
        }

        SetRow {
            glyph: ""
            title: qsTr("Camera in use now")
            sub: page.usesText(page.cameraRows(),
                               qsTr("No camera clients reported by PipeWire or /proc") + "\n" + page.cameraDeviceText())
            valueText: page.cameraRows().length > 0 ? qsTr("in use") : qsTr("quiet")
        }

        SetRow {
            glyph: ""
            title: qsTr("Microphone in use now")
            sub: page.usesText(page.microphoneRows(), qsTr("No microphone clients reported by PipeWire or PulseAudio"))
            valueText: page.microphoneRows().length > 0 ? qsTr("in use") : qsTr("quiet")
        }

        SetRow {
            glyph: ""
            title: qsTr("Camera privacy block")
            available: false
            unavailableReason: qsTr("No enforceable block backend is installed. Cutting camera access requires privileged device policy, not a user-session mute.")
        }

        SetRow {
            glyph: ""
            title: qsTr("Microphone privacy block")
            available: false
            unavailableReason: qsTr("No enforceable block backend is installed. PipeWire mute is reversible by applications, so it is not labelled as a privacy block.")
        }

        SetRow {
            glyph: ""
            title: qsTr("Microphone mute (not a block)")
            sub: qsTr("Convenience mute through PipeWire. Applications may be able to turn it back on.")
            valueText: page.micMuteText()

            SetSwitch {
                checked: page.deviceStatus.microphone && page.deviceStatus.microphone.muted === true
                enabled: page.deviceStatus.microphone && page.deviceStatus.microphone.mute_available && !micProc.running
                tone: page.tone
                onToggled: function (v) { page.setMicMute(v); }
            }
        }

        SetRow {
            glyph: ""
            title: qsTr("Refresh camera and microphone status")
            sub: qsTr("Reads status only. Refresh never mutes or blocks a device.")

            SetButton {
                text: qsTr("Refresh")
                glyph: ""
                tone: page.tone
                busy: deviceProc.running
                onClicked: deviceProc.running = true
            }
        }
    }

    SetCard {
        heading: qsTr("What else remembers")
        tone: page.tone
        note: qsTr("These are the other stores this desktop keeps. Each one is configured on its own page.")

        // TRK-3812 · a POINTER, never a second writer. One key, one control,
        // and that control lives with the rest of the bar's media settings —
        // two stones writing `lyrics_online` is how a page and a shell end up
        // disagreeing about what somebody consented to.
        SetRow {
            title: qsTr("Synced lyrics (network lookup)")
            sub: qsTr("Ships off. On, it sends the artist, title and length of what you are playing to lrclib.net — Appearance")
            navigates: true
            onActivated: Bus.openSettings("appearance")
        }

        SetRow {
            title: qsTr("Notifications while locked")
            sub: qsTr("Opens Lock screen — the live switches live there")
            navigates: true
            onActivated: Bus.openSettings("screenlock")
        }

        SetRow {
            title: qsTr("USB notifications and automount")
            sub: qsTr("What happens when you plug a drive in")
            navigates: true
            onActivated: Bus.openSettings("usb")
        }

        SetRow {
            title: qsTr("Notifications")
            sub: qsTr("Toasts, Do Not Disturb, USB and battery alerts")
            navigates: true
            onActivated: Bus.openSettings("notifications")
        }

        SetRow {
            title: qsTr("Security")
            sub: qsTr("Lock now, fingerprint, encryption")
            navigates: true
            onActivated: Bus.openSettings("security")
        }
    }
}
