pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Privacy & Security ▸ Privacy.
// Clipboard history is cliphist (already watching). Clear happens in this
// window. Q-014: Location lists the two real lookups (automatic time zone, Weather) with live state; crash
// reports + Phone link switches are the same PrivacyChoice the first-run Welcome uses.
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
    // Automatic time zone (read only here: switching it needs the system, so that is on Date & time)
    property bool autoTz: false
    property bool autoTzHere: false
    property string autoTzNote: ""
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        autoTzProbe.running = true;
        pcWeather.reread(); pcCrash.reread(); pcPhone.reread();
        clipCountProc.running = true;
        deviceProc.running = true;
        recentProc.running = true;
        rememberProc.running = true;
        permProc.running = true;
    }

    Process {
        id: autoTzProbe
        running: false
        command: ["env", page.execPath, "nyxus-autotz", "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(String(this.text || "").trim());
                    page.autoTzHere = true;
                    page.autoTz = !!d.enabled;
                    page.autoTzNote = d.current ? String(d.current) : "";
                } catch (e) { page.autoTzHere = false; }
            }
        }
    }

    Component.onCompleted: {
        autoTzProbe.running = true;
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
            page.lastOk = code === 0;
            page.lastNote = code === 0 ? qsTr("Clipboard history cleared")
                                       : qsTr("The history was not cleared · cliphist is not running, or not installed");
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
                    page.deviceError = qsTr("The privacy device tool is not installed");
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
        // a refused mute shows as the switch reading back the real state (deviceProc re-reads it)
        onExited: function (code) { page.micNote = code === 0 ? "" : qsTr("Could not change the microphone setting · it is as shown"); }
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
                : qsTr("Could not clear the recent files list (error %1).").arg(code);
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
            page.permOk = code === 0;
            page.permNote = code === 0
                ? qsTr("Reset %1. It will ask again the next time it needs something.").arg(page.resetApp)
                : qsTr("Could not reset %1: %2").arg(page.resetApp)
                      .arg(String(permResetErr.text || "").trim() || ("exit " + code));
            permProc.running = true;
        }
    }

    // ══ the page (suxyn batch 4, Direction A) ══════════════════════════
    // Who is using the camera and microphone comes first (it was a summary chip that said "Idle" in
    // the colour that means OK). Every action sits in its own row; one with nothing to act on shows
    // no button and its row says why.
    readonly property bool camInUse: page.cameraRows().length > 0
    readonly property bool micInUse: page.microphoneRows().length > 0
    readonly property bool micMuted: !!page.deviceStatus.microphone && page.deviceStatus.microphone.muted === true
    readonly property bool micMuteKnown: !!page.deviceStatus.microphone && page.deviceStatus.microphone.mute_available === true
    property bool lastOk: true
    property bool permOk: true
    property string micNote: ""
    function plural(n, one, many) { return Number(n) === 1 ? one : many.arg(n); }

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            readonly property int using: (page.camInUse ? 1 : 0) + (page.micInUse ? 1 : 0)
            art: "eye"; artState: ({ on: using > 0 })
            title: using === 0 ? qsTr("Nobody is watching or listening") : page.camInUse && page.micInUse ? qsTr("Camera and microphone in use") : page.camInUse ? qsTr("The camera is in use") : qsTr("The microphone is in use")
            status: page.deviceError !== "" ? qsTr("Not readable") : using === 0 ? qsTr("Quiet") : qsTr("In use")
            statusTone: page.deviceError !== "" ? "dim" : using === 0 ? "ok" : "hot"
            sub: using === 0 ? qsTr("No app has the camera or the microphone open right now") : page.usesText((page.camInUse ? page.cameraRows() : []).concat(page.micInUse ? page.microphoneRows() : []), "").split("\n").join(" · ")
            problem: page.deviceError
            reads: [
                { label: qsTr("Camera"), value: page.camInUse ? qsTr("In use") : qsTr("Idle"), hot: page.camInUse, hotText: qsTr("LIVE"), note: /^No /.test(page.cameraDeviceText()) ? qsTr("no camera found") : page.cameraDeviceText() },
                { label: qsTr("Microphone"), value: page.micMuted ? qsTr("Muted") : page.micInUse ? qsTr("In use") : qsTr("Idle"), hot: page.micInUse && !page.micMuted, hotText: qsTr("LIVE"), note: page.micMuted ? qsTr("hears silence") : page.micMuteKnown ? qsTr("can hear when asked") : qsTr("no mute found") },
                { label: qsTr("Clipboard"), value: page.clipCount >= 0 ? String(page.clipCount) : "", note: page.clipCount >= 0 ? qsTr("things remembered") : qsTr("history not readable") },
                { label: qsTr("Recent files"), value: page.recentCount >= 0 ? String(page.recentCount) : page.recentCount === -2 ? "0" : "", note: page.recentCount === -1 ? qsTr("Reading…") : qsTr("remembered for you") } ]
            SetButton { visible: page.micMuteKnown; text: page.micMuted ? qsTr("Unmute the microphone") : qsTr("Mute the microphone"); icon: page.micMuted ? "mic" : "mic-off"; busy: micProc.running; onClicked: page.setMicMute(!page.micMuted) }
            SetButton { text: qsTr("App permissions"); icon: "shield"; onClicked: Bus.openSettings("permissions") }
            SetButton { text: qsTr("Look again"); icon: "refresh"; busy: deviceProc.running; onClicked: deviceProc.running = true }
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
        note: qsTr("Shows which apps are using the camera or microphone right now. The microphone switch below is a mute, not a security block.")

        SetRow {
            visible: page.deviceError !== ""
            icon: "warn"
            title: qsTr("Device privacy status unavailable")
            sub: page.deviceError
        }

        SetRow {
            icon: "cam"
            title: qsTr("Camera")
            sub: page.camInUse ? page.usesText(page.cameraRows(), "").split("\n").join(" · ")
                 : qsTr("No app is using the camera") + " · " + page.cameraDeviceText()
            chip: page.camInUse ? qsTr("In use") : ""
            chipTone: "warn"
            valueText: page.camInUse ? "" : qsTr("Not in use")
        }

        SetRow {
            icon: "mic"
            title: qsTr("Microphone")
            sub: page.micInUse ? page.usesText(page.microphoneRows(), "").split("\n").join(" · ")
                 : qsTr("No app is using the microphone")
            chip: page.micInUse ? qsTr("In use") : ""
            chipTone: "warn"
            valueText: page.micInUse ? "" : qsTr("Not in use")
        }

        SetRow {
            icon: page.micMuted ? "mic-off" : "mic"
            title: qsTr("Mute the microphone")
            sub: page.micNote !== "" ? page.micNote
                 : !page.micMuteKnown
                 ? qsTr("This session cannot mute the microphone · no muting device was found")
                 : (page.micMuted ? qsTr("Muted · a simple mute, apps may be able to turn it back on")
                                  : qsTr("Not muted · a simple mute, not a block · apps may turn it back on"))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetSwitch {
                    visible: page.micMuteKnown
                    checked: page.micMuted
                    pending: micProc.running
                    tone: page.tone
                    onToggled: function (v) { page.setMicMute(v); }
                }
            }
        }

        SetRow {
            visible: !Theme.mxBleed
            icon: "refresh"
            title: qsTr("Read the camera and microphone again")
            sub: qsTr("Only reads the status · never mutes or blocks anything")

            SetButton {
                text: qsTr("Refresh")
                icon: "refresh"
                tone: page.tone
                busy: deviceProc.running
                onClicked: deviceProc.running = true
            }
        }
    }

    SetCard {
        heading: qsTr("Clipboard")
        tone: page.tone
        note: qsTr("The flyout shows this history. Passwords should not be kept here, because this is not a password manager.")

        SetRow {
            icon: "clip"
            title: qsTr("Clipboard history")
            sub: page.lastNote !== "" ? page.lastNote
                 : (page.clipCount === -2 ? qsTr("Clipboard history needs the cliphist package, which is not installed")
                    : (page.clipCount < 0 ? qsTr("Reading…")
                       : (page.clipCount === 0 ? qsTr("Empty · nothing is kept right now")
                          : page.plural(page.clipCount, qsTr("1 entry on this account"), qsTr("%1 entries on this account")))))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: page.clipCount > 0 || wipe.running
                    text: qsTr("Clear")
                    danger: true
                    confirmText: qsTr("Clear all clips")
                    tone: page.tone
                    busy: wipe.running
                    onClicked: wipe.running = true
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Recent files")
        tone: page.tone
        note: qsTr("The shared list of recently opened files that file pickers and many apps show. Apps with their own history keep it separately.")

        SetRow {
            icon: "file"
            title: qsTr("Recent files list")
            sub: page.recentNote !== "" ? page.recentNote
                 : (page.recentCount === -2 ? qsTr("No list on this account yet")
                    : (page.recentCount < 0 ? qsTr("Reading…")
                       : (page.recentCount === 0 ? qsTr("Empty · no file is remembered")
                          : page.plural(page.recentCount, qsTr("1 file remembered"), qsTr("%1 files remembered")))))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: page.recentCount > 0 || recentClear.running
                    text: qsTr("Clear")
                    danger: true
                    confirmText: qsTr("Click again to clear the list")
                    tone: page.tone
                    busy: recentClear.running
                    onClicked: recentClear.running = true
                }
            }
        }

        SetRow {
            icon: "eye"
            title: qsTr("Remember recent files")
            sub: qsTr("Off stops apps adding to the list · it does not clear what is already there")
            available: page.rememberKnown
            unavailableReason: qsTr("This setting needs the GNOME settings package, which is missing")

            SetSwitch {
                checked: page.rememberOn
                pending: rememberSet.running
                tone: page.tone
                onToggled: function (v) {
                    rememberSet.command = ["gsettings", "set", "org.gnome.desktop.privacy",
                                           "remember-recent-files", v ? "true" : "false"];
                    rememberSet.running = true;
                }
            }
        }
    }

    SetCard {
        heading: qsTr("App permissions")
        tone: page.tone
        note: qsTr("What you allowed or refused when an app asked for the camera, microphone, location, screen sharing and more. Reset clears every stored answer for that app, so it asks again.")

        SetRow {
            visible: !page.permsRead || !page.hasFlatpak || page.permApps.length === 0
            icon: "apps"
            title: qsTr("Stored app permissions")
            sub: !page.permsRead ? qsTr("Reading…")
                 : (!page.hasFlatpak ? qsTr("Reading them needs the Flatpak tool, which is not installed")
                    : qsTr("No app has stored a permission yet"))
        }

        Repeater {
            model: page.permApps
            delegate: SetRow {
                id: permRow
                required property var modelData
                icon: "apps"
                title: String(permRow.modelData.app)
                sub: page.permSummary(permRow.modelData.rows)

                Row {   // a hidden control takes no room in the row (batch 4)
                    SetButton {
                        visible: !permReset.running || page.resetApp === String(permRow.modelData.app)
                        text: qsTr("Reset")
                        second: true
                        danger: true
                        confirmText: qsTr("Click again · resets all of its permissions")
                        tone: page.tone
                        busy: permReset.running && page.resetApp === String(permRow.modelData.app)
                        onClicked: {
                            page.resetApp = String(permRow.modelData.app);
                            permReset.command = ["flatpak", "permission-reset", page.resetApp];
                            permReset.running = true;
                        }
                    }
                }
            }
        }

        SetRow {
            visible: page.permNote !== ""
            icon: page.permOk ? "check" : "warn"
            title: page.permOk ? qsTr("Done") : qsTr("Not changed")
            sub: page.permNote
        }
    }

    SetCard {
        heading: qsTr("Location")
        tone: page.tone
        note: qsTr("Two things look up where this computer is, each with its own switch: automatic time zone when you join a network, and Weather at start and every 30 minutes. They ask the location service (nearby Wi-Fi, through BeaconDB), then your internet address (geojs.io, ipwho.is); Weather names the town through OpenStreetMap.")

        SetRow {
            icon: "clock"
            title: qsTr("Automatic time zone")
            sub: page.autoTzHere
                 ? (page.autoTz ? qsTr("On: set from where you are when you join a network")
                                : qsTr("Off: it only changes when you change it"))
                 : qsTr("Could not read the state of automatic time zone")
            valueText: page.autoTzHere ? (page.autoTz ? qsTr("On") : qsTr("Off")) : ""
            navigates: true
            onActivated: Bus.openSettings("datetime")
        }

        SetRow {
            icon: "globe"
            title: qsTr("Weather finds my place")
            sub: pcWeather.sub
            PrivacyChoice { id: pcWeather; kind: "weather"; tone: page.tone }
        }
    }

    SetCard {
        heading: qsTr("Crash reports and Phone link")
        tone: page.tone
        note: qsTr("Crash reports stay on this computer. Phone link sends files, notifications and clipboard to a phone you pair, over your local network, and opens a network port while it is on.")

        SetRow {
            icon: "log"
            title: qsTr("Keep crash reports")
            sub: pcCrash.sub
            PrivacyChoice { id: pcCrash; kind: "crash"; tone: page.tone }
        }

        SetRow {
            icon: "phone"
            title: qsTr("Phone link")
            sub: pcPhone.sub
            PrivacyChoice { id: pcPhone; kind: "phone"; tone: page.tone }
        }
    }

    // m-17: every outbound request the desktop makes on its own account is listed here, with the switch.
    SetCard {
        heading: qsTr("Online lookups")
        tone: page.tone
        note: qsTr("What leaves this computer when you use the desktop. Nothing here is analytics, and no account or file contents are sent.")

        SetRow {
            icon: "music"
            title: qsTr("Music information lookups")
            sub: SettingsStore.boolValue("music_metadata_lookups", true)
                 ? qsTr("On · Media sends artist names from your library to Apple (iTunes) and MusicBrainz to fill in genres")
                 : qsTr("Off · artist names are not sent anywhere and genres are not looked up")

            SetSwitch {
                checked: SettingsStore.boolValue("music_metadata_lookups", true)
                tone: page.tone
                onToggled: function (v) { SettingsStore.setValue("music_metadata_lookups", v); }
            }
        }

        SetRow {
            icon: "wifi"
            title: qsTr("Network connection check")
            sub: qsTr("NetworkManager asks nmcheck.gnome.org over plain HTTP (not encrypted) to tell whether you are online or behind a sign-in page · it sends no personal data, but anyone on the network can see the request · this is NetworkManager's own standard check and has no switch here")
        }
    }

    SetCard {
        heading: qsTr("What else remembers")
        tone: page.tone
        note: qsTr("Other things this desktop keeps. Each one is set on its own page.")

        // TRK-3812 · a POINTER, never a second writer. One key, one control,
        // and that control lives with the rest of the bar's media settings —
        // two stones writing `lyrics_online` is how a page and a shell end up
        // disagreeing about what somebody consented to.
        SetRow {
            icon: "music"
            title: qsTr("Synced lyrics")
            sub: qsTr("Off by default · on, it sends the song and artist to lrclib.net · in Appearance")
            navigates: true
            onActivated: Bus.openSettings("appearance")
        }

        SetRow {
            icon: "lock"
            title: qsTr("Notifications while locked")
            sub: qsTr("Opens Lock screen, where the switches are")
            navigates: true
            onActivated: Bus.openSettings("screenlock")
        }

        SetRow {
            icon: "usb"
            title: qsTr("USB notifications")
            sub: qsTr("What happens when you plug a drive in")
            navigates: true
            onActivated: Bus.openSettings("usb")
        }

        SetRow {
            icon: "bell"
            title: qsTr("Notifications")
            sub: qsTr("Pop-ups, Do Not Disturb, USB and battery alerts")
            navigates: true
            onActivated: Bus.openSettings("notifications")
        }

        SetRow {
            icon: "shield"
            title: qsTr("Security")
            sub: qsTr("Lock now, fingerprint, encryption")
            navigates: true
            onActivated: Bus.openSettings("security")
        }
    }
}
