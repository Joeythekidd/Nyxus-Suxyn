pragma ComponentBehavior: Bound
// Settings ▸ Apps ▸ Browser  (Q-022).
//
// The browser is Chromium, dressed in the Nyxus look and set as the default web browser (Apps &
// defaults). This page chooses the launch flags the wrapper (nyxus-chromium) adds, and shows which
// system policies are in force. Passwords stay in the browser's OWN local password manager:
// nothing here reads, copies or syncs them.
//
// PASSWORD STORE SAFETY (Q-022 fix 1): saved passwords encrypted by the system keyring ("v11") are
// unreadable to the browser's own file ("basic"). So "Browser's own file" is turned down here while
// any exist (or the password file cannot be read), browser-io.py writes the keyring instead, and the
// launcher (nyxus-chromium) refuses basic again at every start. Automatic is never written to a
// file: the launcher decides it each time, so a keyring that was down once never sticks.
//
// browser-io.py writes ~/.config/nyxus/browser/flags from the br_* settings (new keys, all with
// defaults). The flags are passed on the command line, so a change never races the settings save.
// They take effect the next time the browser starts.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Browser")
    blurb: qsTr("The look, start-up and passwords of the web browser.")

    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("browser-io.py")).replace(/^file:\/\//, ""))

    property bool probed: false
    property bool probeFailed: false
    property string probeNote: ""
    property var st: ({})
    property string lastNote: ""
    property bool lastFailed: false

    readonly property bool vDarkUi: SettingsStore.value("br_dark_ui", true) !== false
    readonly property bool vDarkPages: SettingsStore.value("br_dark_pages", false) === true
    readonly property bool vTheme: SettingsStore.value("br_theme", true) !== false
    readonly property string vStore: String(SettingsStore.value("br_password_store", "auto"))
    readonly property string vNewtab: String(SettingsStore.value("br_newtab", "nyxus"))
    readonly property string vStartup: String(SettingsStore.value("br_startup", "newtab"))
    readonly property bool vWayland: SettingsStore.value("br_wayland", true) !== false
    readonly property var snapshot: ({
        br_dark_ui: page.vDarkUi, br_dark_pages: page.vDarkPages, br_theme: page.vTheme,
        br_password_store: page.vStore, br_newtab: page.vNewtab, br_startup: page.vStartup, br_wayland: page.vWayland
    })
    // The saved passwords need the keyring: some are encrypted by it, or the password file could
    // not be read (unknown counts as keyring). Before the first read it is true too: fail safe.
    readonly property bool storeProtected: page.st.profile_store !== "basic" && page.st.profile_store !== "none"
    readonly property int savedInKeyring: Number(page.st.saved_keyring || 0)
    property bool refusedTry: false     // "Browser's own file" was clicked and turned down
    readonly property bool refused: page.storeProtected && (page.refusedTry || page.vStore === "basic")
    function chooseStore(v) {
        if (v === "basic" && page.storeProtected) {
            page.refusedTry = true;
        } else {
            page.refusedTry = false;
            SettingsStore.setValue("br_password_store", v);
        }
        storeChoice.value = Qt.binding(function () { return page.vStore; });
    }
    // Plain-words notice under the store choice; the FIRST sentence is the whole point (a row shows
    // only its first sentence; the rest is in the hover text). Empty when all is as it should be.
    readonly property var storeMsg: {
        const have = page.st.profile_store;
        if (page.refused)
            return { title: qsTr("Browser's own file turned down"), warn: true,
                     text: (page.savedInKeyring > 0
                            ? (page.savedInKeyring === 1
                               ? qsTr("Your saved password is encrypted by the system keyring and the browser's own file cannot read it, so the browser keeps using the keyring.")
                               : qsTr("Your %1 saved passwords are encrypted by the system keyring and the browser's own file cannot read them, so the browser keeps using the keyring.").arg(page.savedInKeyring))
                            : qsTr("Settings could not read the browser's password file, so it cannot rule out passwords that only the keyring can open, and the browser keeps using the keyring."))
                           + " " + qsTr("To move them, export them in the password manager and remove them there first; then this choice works and you can import them again.") };
        if (page.st.keyring_ok === false) {
            if (page.storeProtected)
                return { title: qsTr("Saved passwords locked for now"), warn: true,
                         text: qsTr("No system keyring is answering, so your saved passwords cannot be read until it is back; nothing is lost.")
                               + " " + qsTr("The browser keeps using the keyring, so they open again by themselves.") };
            if (page.vStore === "keyring")
                return { title: qsTr("No system keyring"), warn: true,
                         text: qsTr("No system keyring is answering, so the browser cannot save or fill passwords until one is running.") };
            if (page.vStore === "auto")
                return { title: qsTr("The browser's own file, for now"), warn: true,
                         text: qsTr("No system keyring is answering, so new passwords go in the browser's own file until one does.")
                               + " " + qsTr("This is checked every time the browser starts, and passwords saved meanwhile stay readable once the keyring is back.") };
            return null;
        }
        if (have === "basic" && page.vStore !== "basic")
            return { title: qsTr("Older passwords stay readable"), warn: false,
                     text: qsTr("Passwords saved earlier in the browser's own file stay readable, and new ones are encrypted by the keyring.") };
        if (have === "unknown")
            return { title: qsTr("Keyring kept to be safe"), warn: false,
                     text: qsTr("Settings could not read the browser's password file, so the browser keeps using the system keyring.") };
        return null;
    }
    readonly property string storeNow: page.st.store_now ? String(page.st.store_now)
                                       : (page.vStore === "basic" && !page.storeProtected ? "basic" : "gnome-libsecret")
    readonly property string storeNote: page.storeNow === "basic"
        ? qsTr("Now: the browser's own file, only lightly protected")
        : qsTr("Now: encrypted by the system keyring")
    readonly property string sig: JSON.stringify(page.snapshot)
    property bool quietApply: false     // the apply that follows opening the page says nothing
    onSigChanged: if (page.probed) { page.quietApply = false; applyTimer.restart(); }

    readonly property var pol: page.st.policies || []
    readonly property bool isDefault: String(page.st.default || "").indexOf("chromium") >= 0
    function onOff(b) { return b ? qsTr("On") : qsTr("Off"); }

    onReshown: stateProc.running = true
    Component.onCompleted: stateProc.running = true

    Timer {
        id: applyTimer
        interval: 350
        onTriggered: {
            if (applyProc.running) { applyTimer.restart(); return; }
            applyProc.command = ["python3", page.io, "apply", "--settings", page.sig];
            applyProc.running = true;
        }
    }
    Process {
        id: stateProc
        running: false
        command: ["python3", page.io, "state"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (!v || !v.ok) {
                    page.probeFailed = true;
                    page.probeNote = v ? String(v.error || "") : "";
                    page.probed = true;
                    return;
                }
                page.probeFailed = false;
                page.st = v;
                page.probed = true;
                page.quietApply = true;
                applyTimer.restart();
            }
        }
    }
    Process {
        id: applyProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                var quiet = page.quietApply && v && v.ok;
                page.quietApply = false;
                if (quiet)
                    return;
                page.lastFailed = !(v && v.ok);
                page.lastNote = v && v.ok ? qsTr("Saved. The browser uses it the next time it starts.")
                                          : (v ? String(v.error || "") : qsTr("The helper gave no answer."));
            }
        }
    }
    function openBrowser(url) {
        Quickshell.execDetached(url ? ["nyxus-chromium", url] : ["nyxus-chromium"]);
    }

    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        art: "browser"
        heroTitle: !page.probed ? qsTr("Reading the browser") : page.probeFailed ? qsTr("Browser settings cannot be read") : !page.st.version ? qsTr("No browser installed") : qsTr("Chromium")
        heroSub: !page.probed || page.probeFailed ? "" : !page.st.version ? qsTr("Install Chromium and these settings apply to it") : page.isDefault ? qsTr("Version %1 · links open here").arg(page.st.version) : qsTr("Version %1 · links open in another app").arg(page.st.version)
        heroReads: !page.probed || page.probeFailed || !page.st.version ? [] : [
            { label: qsTr("Passwords"), value: page.storeNow === "basic" ? qsTr("Own file") : qsTr("Keyring"), hot: page.storeNow === "basic", note: page.storeNow === "basic" ? qsTr("not locked by your password") : qsTr("locked by your password") },
            { label: qsTr("HTTPS only"), value: page.st.https_only === true ? qsTr("On") : qsTr("Off"), note: page.st.https_only === true ? qsTr("warns on open pages") : qsTr("open pages load silently") },
            { label: qsTr("Theme"), value: page.vTheme && page.st.theme ? qsTr("Nyxus") : qsTr("Its own"), note: page.vTheme && page.st.theme ? qsTr("wears the desktop's look") : qsTr("the browser's look") } ]
        label: qsTr("Browser")
        icon: "globe"
        status: !page.probed ? qsTr("Reading")
                : page.probeFailed ? qsTr("Unreadable")
                : !page.st.version ? qsTr("Not installed")
                : page.isDefault ? qsTr("Default") : qsTr("Not the default")
        level: !page.probed ? -1 : ((page.probeFailed || !page.st.version) ? 1 : (page.isDefault ? 0 : -1))
        live: qsTr("chromium")
        readouts: [
            { label: qsTr("Version"), value: page.st.version ? String(page.st.version) : "—" },
            { label: qsTr("Theme"), value: page.vTheme && page.st.theme ? qsTr("Nyxus") : qsTr("Browser's own") },
            { label: qsTr("Passwords"), value: page.storeNow === "basic" ? qsTr("Own file") : qsTr("Keyring") },
            { label: qsTr("HTTPS only"), value: page.onOff(page.st.https_only === true), level: page.st.https_only === true ? 0 : 1 }
        ]
    }

    SetEmpty {
        visible: page.probeFailed
        error: true
        icon: "warn"
        title: qsTr("The browser helper could not be read")
        text: page.probeNote !== "" ? page.probeNote
              : qsTr("Settings asks again when this page is shown. Changes below still save.")
    }

    SetCard {
        heading: qsTr("Look")
        tone: page.tone
        note: qsTr("The browser's frame, tabs and toolbar follow the Nyxus look: void ground, ice text, copper accents.")
        SetRow {
            icon: "brush"
            title: qsTr("Nyxus theme")
            sub: page.st.theme ? qsTr("Void ground, copper icons and accents")
                               : qsTr("The theme files are not installed, so the browser keeps its own colours")
            available: !!page.st.theme
            unavailableReason: qsTr("The theme is installed by the Nyxus build")
            SetSwitch { key: "br_theme"; defaultValue: true }
        }
        SetRow {
            icon: "moon"
            title: qsTr("Dark menus and dialogs")
            sub: qsTr("The browser's own windows, settings pages and menus")
            SetSwitch { key: "br_dark_ui"; defaultValue: true }
        }
        SetRow {
            icon: "moon"
            title: qsTr("Dark mode for every page")
            sub: qsTr("Darkens sites that have no dark theme of their own. Some pictures and pages can look wrong.")
            SetSwitch { key: "br_dark_pages"; defaultValue: false }
        }
        // Chromium 158 has no policy for this; the --force-dark-mode flag that "Dark menus and
        // dialogs" adds is what tells sites the browser is dark (prefers-color-scheme: dark,
        // checked with headless Chromium 158), so the row reports that switch.
        SetRow {
            icon: "moon"
            title: qsTr("Sites use their dark theme")
            sub: qsTr("Comes with Dark menus and dialogs: the browser tells sites it is dark")
            chip: page.vDarkUi ? qsTr("On") : qsTr("Off")
            chipTone: page.vDarkUi ? "ok" : "dim"
        }
    }

    SetCard {
        heading: qsTr("Start")
        tone: page.tone
        SetRow {
            icon: "globe"
            title: qsTr("When it opens")
            SetChoice {
                key: "br_startup"
                defaultValue: "newtab"
                options: [{ value: "newtab", label: qsTr("A new tab") }, { value: "restore", label: qsTr("Where I left off") }]
            }
        }
        SetRow {
            icon: "globe"
            title: qsTr("New tab page")
            sub: page.vNewtab === "nyxus" ? qsTr("Nyxus: clock, search and your most-visited sites. Works offline.") : qsTr("The browser's own new tab page")
            // T-0050 (F-D3-15): the row reads what the helper found (`newtab` in its status), as the
            // theme row above reads `theme`. The packed Nyxus page is not on every system; where it is
            // absent the browser shows its own page whatever this choice says, so the choice is not
            // offered there (a row that is not available is not shown, SetRow grammar 9c).
            available: !!page.st.newtab
            SetChoice {
                key: "br_newtab"
                defaultValue: "nyxus"
                options: [{ value: "nyxus", label: qsTr("Nyxus") }, { value: "default", label: qsTr("Chromium default") }]
            }
        }
        SetRow {
            icon: "win"
            title: qsTr("Draw natively on Wayland")
            sub: qsTr("Sharper text and smoother scrolling. Turn it off if the window misbehaves.")
            SetSwitch { key: "br_wayland"; defaultValue: true }
        }
    }

    SetCard {
        heading: qsTr("Passwords")
        tone: page.tone
        note: qsTr("Saved passwords live in the browser's own password manager, on this computer. Nyxus never reads or copies them, and nothing is sent to a cloud account.")
        SetRow {
            icon: "key"
            title: qsTr("Password manager")
            sub: qsTr("Offer to save and fill passwords")
            chip: page.st.password_manager === false ? qsTr("Off") : qsTr("On")
            chipTone: page.st.password_manager === false ? "warn" : "ok"
        }
        SetRow {
            icon: "lock"
            title: qsTr("Where they are kept")
            sub: page.storeNote
            SetChoice {
                id: storeChoice
                defaultValue: "auto"
                value: page.vStore
                onChosen: function (v) { page.chooseStore(v); }
                options: [{ value: "auto", label: qsTr("Automatic") }, { value: "keyring", label: qsTr("System keyring") },
                          { value: "basic", label: qsTr("Browser's own file") }]
            }
        }
        SetRow {
            visible: page.storeMsg !== null
            icon: page.storeMsg && page.storeMsg.warn ? "warn" : "info"
            title: page.storeMsg ? page.storeMsg.title : ""
            sub: page.storeMsg ? page.storeMsg.text : ""
        }
        SetRow {
            icon: "shield"
            title: qsTr("Leak check")
            sub: qsTr("Checking a password against a breach list sends data out, so it is off")
            chip: page.st.leak_check ? qsTr("On") : qsTr("Off")
            chipTone: "dim"
        }
        SetRow {
            icon: "key"
            title: qsTr("Open the password manager")
            sub: qsTr("See, edit, export or import saved passwords (a CSV file)")
            SetButton {
                small: true; text: qsTr("Open")
                onClicked: page.openBrowser("chrome://password-manager/passwords")
            }
        }
    }

    SetCard {
        heading: qsTr("Safety set by the system")
        tone: page.tone
        note: qsTr("These come from the system's browser policy. Changing them takes an administrator.")
        SetRow {
            icon: "lock"
            title: qsTr("HTTPS only")
            sub: qsTr("Pages load over a secure connection; a plain one asks first")
            chip: page.onOff(page.st.https_only === true)
            chipTone: page.st.https_only === true ? "ok" : "warn"
        }
        SetRow {
            icon: "shield"
            title: qsTr("Safe Browsing")
            sub: qsTr("Warns about known harmful sites")
            chip: page.onOff(page.st.safe_browsing === true)
            chipTone: page.st.safe_browsing === true ? "ok" : "warn"
        }
        SetRow {
            icon: "info"
            title: qsTr("Policy files read")
            sub: page.pol.length > 0 ? page.pol.map(function (p) { return p.file; }).join(" · ")
                                     : qsTr("None found, so the browser keeps its own defaults")
            chip: String(page.pol.length)
            chipTone: "dim"
        }
    }

    SetCard {
        visible: page.lastNote !== ""
        heading: qsTr("Last change")
        tone: page.tone
        SetRow {
            icon: page.lastFailed ? "warn" : "check"
            title: page.lastFailed ? qsTr("Needs attention") : qsTr("Saved")
            sub: page.lastNote
        }
    }

    SetCard {
        heading: qsTr("Open")
        tone: page.tone
        SetRow {
            icon: "globe"
            title: qsTr("Open the browser")
            SetButton {
                primary: true; text: qsTr("Open browser")
                onClicked: page.openBrowser("")
            }
        }
        SetRow {
            icon: "apps"
            title: qsTr("Default web browser")
            sub: page.st.default ? qsTr("Now: %1").arg(String(page.st.default).replace(".desktop", ""))
                                 : qsTr("Choose which app opens links, Super+B and the taskbar pin")
            navigates: true
            onActivated: Bus.openSettings("apps")
        }
    }

    SetResetRow {
        what: qsTr("Browser")
        keys: ["br_dark_ui", "br_dark_pages", "br_theme", "br_password_store", "br_newtab", "br_startup", "br_wayland"]
    }
}
