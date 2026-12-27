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

    ownStage: true

    // ══ THE WINDOW (T-0144): what the page opens on ══════════════════════════════════════════════
    // The browser's own window in small, dressed by the choices on this page: its frame is the dark one or the
    // light one, it wears the Nyxus look or its own, its address bar shows the lock while the system insists on
    // HTTPS, and the page inside it is named for what a new tab opens. Change a switch below and the window answers.
    // Under it, where the passwords are (warm when they are only in the browser's own file). No browser installed:
    // the window is an outline. Still reading, or the helper gave no answer: an outline too, and the words say which.
    readonly property bool hasBrowser: page.probed && !page.probeFailed && !!page.st.version
    readonly property bool themed: page.vTheme && !!page.st.theme
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Browser")
            tone: !page.probed ? "dim" : page.probeFailed ? "bad" : !page.st.version ? "dim" : page.storeNow === "basic" ? "warn" : "ok"
            GridLayout {
                Layout.fillWidth: true
                columns: stage.wide ? 2 : 1
                columnSpacing: Theme.s8
                rowSpacing: Theme.s6
                // the window
                SetHero.Plate {
                    id: frame
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: stage.wide ? 264 : stage.width - 2 * stage.pad
                    implicitHeight: 148
                    lift: page.vDarkUi ? 1 : 2
                    hollow: !page.hasBrowser
                    lit: stage.lit
                    light: page.themed ? Theme.swaOkMi : Theme.swaW
                    Accessible.ignored: true
                    // the tab strip
                    Row {
                        x: Theme.s5; y: Theme.s4
                        spacing: Theme.s2
                        Rectangle {
                            width: 84; height: Theme.s7; radius: Theme.s3
                            color: Theme.mbA(!page.hasBrowser ? 0 : page.vDarkUi ? 0.10 : 0.24)
                            border.width: 1
                            border.color: Theme.soften(page.themed ? Theme.swaOkMi : Theme.swaPlumLit, page.hasBrowser ? 0.55 : 0.2)
                            SetHero.Tag {
                                anchors.centerIn: parent
                                width: parent.width - Theme.s5
                                horizontalAlignment: Text.AlignHCenter
                                visible: page.hasBrowser
                                text: page.vNewtab === "nyxus" ? "Nyxus" : qsTr("New tab")
                                on: true
                            }
                        }
                        Rectangle { width: Theme.s10; height: Theme.s7; radius: Theme.s3; color: Theme.swaClear; border.width: 1; border.color: Theme.soften(Theme.swaPlumLit, 0.2) }
                    }
                    // the address bar
                    Rectangle {
                        id: address
                        x: Theme.s5; y: Theme.s4 + Theme.s7 + Theme.s3
                        width: parent.width - 2 * Theme.s5; height: Theme.s8; radius: Theme.s5
                        color: Theme.mbA(!page.hasBrowser ? 0 : page.vDarkUi ? 0.05 : 0.16)
                        border.width: 1
                        border.color: Theme.soften(Theme.swaPlumLit, page.hasBrowser ? 0.35 : 0.2)
                        Row {
                            x: Theme.s4
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.s3
                            visible: page.hasBrowser
                            NyxIcon { anchors.verticalCenter: parent.verticalCenter; name: "lock"; size: Theme.s5; color: page.st.https_only === true ? Theme.swaOkMi : Theme.swHint }
                            SetHero.Tag { anchors.verticalCenter: parent.verticalCenter; text: "https://"; on: page.st.https_only === true; font.capitalization: Font.MixedCase }
                        }
                    }
                    // the page inside: a few lines of it, deeper when pages are made dark too
                    Rectangle {
                        x: Theme.s5; y: address.y + address.height + Theme.s3
                        width: parent.width - 2 * Theme.s5
                        height: parent.height - y - Theme.s5
                        radius: Theme.s2
                        visible: page.hasBrowser
                        color: Theme.mbA(page.vDarkPages ? 0.03 : 0.12)
                        Repeater {
                            model: 3
                            delegate: SetHero.Rule {
                                required property int index
                                x: Theme.s4; y: Theme.s4 + index * Theme.s4
                                width: (parent.width - 3 * Theme.s4 - browserMark.width) * (index === 2 ? 0.5 : index === 0 ? 0.7 : 1)
                                half: true; strength: 0.4
                            }
                        }
                        // the browser itself on its page, in its own colour
                        SetHero.Mark {
                            id: browserMark
                            anchors.right: parent.right; anchors.rightMargin: Theme.s4
                            anchors.verticalCenter: parent.verticalCenter
                            size: Math.min(44, parent.height - Theme.s4)
                            icon: "chromium"
                            name: qsTr("Chromium")
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s5
                    SetHero.Words {
                        tone: stage.tone
                        kicker: page.hasBrowser ? (page.isDefault ? qsTr("Default") : qsTr("Not the default")) : ""
                        title: !page.probed ? qsTr("Reading the browser") : page.probeFailed ? qsTr("Browser settings cannot be read") : !page.st.version ? qsTr("No browser installed") : qsTr("Chromium")
                        sub: !page.probed || page.probeFailed ? "" : !page.st.version ? qsTr("Install Chromium and these settings apply to it") : page.isDefault ? qsTr("Version %1 · links open here").arg(page.st.version) : qsTr("Version %1 · links open in another app").arg(page.st.version)
                    }
                    Flow {
                        visible: page.hasBrowser
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        SetHero.Pill { label: qsTr("Passwords"); value: (page.storeNow === "basic" ? qsTr("Own file") : qsTr("Keyring")) + " · " + (page.storeNow === "basic" ? qsTr("not locked") : qsTr("locked")); tone: page.storeNow === "basic" ? "warn" : "ok"; go: function () { page.reveal(passwordsCard); } }
                        SetHero.Pill { label: qsTr("HTTPS only"); value: page.st.https_only === true ? qsTr("On") : qsTr("Off"); tone: "ok"; hollow: page.st.https_only !== true; go: function () { page.reveal(safetyCard); } }
                        SetHero.Pill { label: qsTr("Theme"); value: page.themed ? qsTr("Nyxus") : qsTr("Its own"); go: function () { page.reveal(lookCard); } }
                    }
                    SetButton { visible: page.hasBrowser; text: qsTr("Open browser"); icon: "globe"; primary: true; onClicked: page.openBrowser("") }
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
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
        id: lookCard
        heading: qsTr("Look")
        tone: page.tone
        note: qsTr("The browser's frame, tabs and toolbar follow the Nyxus look: black, white letters and a little dark wine.")
        SetRow {
            icon: "brush"
            title: qsTr("Nyxus theme")
            sub: page.st.theme ? qsTr("Black, with white letters and icons and a little dark wine")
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
            lead: SetAppIcon { icon: "chromium"; name: qsTr("Chromium"); size: 32 }      // T-0166: the browser's own icon, as on the stage
            title: qsTr("When it opens")
            SetChoice {
                key: "br_startup"
                defaultValue: "newtab"
                options: [{ value: "newtab", label: qsTr("A new tab") }, { value: "restore", label: qsTr("Where I left off") }]
            }
        }
        SetRow {
            icon: "globe"
            lead: SetAppIcon { icon: "chromium"; name: qsTr("Chromium"); size: 32 }      // T-0166: the browser's own icon, as on the stage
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
        id: passwordsCard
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
        id: safetyCard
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
            lead: SetAppIcon { icon: "chromium"; name: qsTr("Chromium"); size: 32 }      // T-0166: the browser's own icon, as on the stage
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
