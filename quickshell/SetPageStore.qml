pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Store.
//
// sec-sigs (Q-032, 2026-12-04): "Signed builds". pacman installs a package FILE
// only when it is signed (LocalFileSigLevel = Required); what this computer
// builds itself (AUR installs) is signed with its own build key, made by
// `nyxus-pkgsign init` (no password: a key in its own folder, never ~/.gnupg).
// pacman trusts that key only after an administrator locally signed it once;
// the page shows the exact two commands and can copy them. Nothing here
// elevates: the root step is the administrator's, by hand or the installer.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts


SetPage {
    id: page
    property var entry: null

    // Stored values stay as they were (Featured / Recommended / Installed / Updates); the Store reads them
    // case-insensitively and sends Featured/Recommended to Home. Show them as the four pages that exist.
    readonly property string landingValue: {
        var s = String(SettingsStore.value("app_store_landing", "Home")).toLowerCase();
        return (s === "installed" || s === "updates" || s === "history") ? s.charAt(0).toUpperCase() + s.slice(1) : "Home";
    }
    readonly property string landingLabel: ({ "Home": qsTr("Home"), "Installed": qsTr("Installed"),
                                              "Updates": qsTr("Updates"), "History": qsTr("History") })[page.landingValue]

    // nyxus-pkgsign status --json (root-owned copy first, never a ~/.local/bin shadow for
    // something that ends in pacman)
    property var sign: ({})
    property bool signRead: false
    property string signNote: ""
    readonly property string signTool: 'p=/usr/local/bin/nyxus-pkgsign; [ -x "$p" ] || p=$(command -v nyxus-pkgsign) || { echo __NOTOOL__; exit 0; }; '
    readonly property string pubFile: (Quickshell.env("XDG_DATA_HOME") || (Quickshell.env("HOME") + "/.local/share"))
                                      + "/nyxus/pkgsign/local-builds.pub.asc"
    readonly property string trustCommands: page.sign.fingerprint
        ? "sudo pacman-key --add " + page.pubFile + "\nsudo pacman-key --lsign-key " + page.sign.fingerprint
        : ""
    onReshown: signProc.running = true
    Component.onCompleted: signProc.running = true

    Process {
        id: signProc
        running: false
        command: ["sh", "-c", page.signTool + 'exec "$p" status --json']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                page.signRead = true;
                if (t.indexOf("__NOTOOL__") >= 0) { page.sign = { missing: true }; return; }
                try { page.sign = JSON.parse(t); } catch (e) { page.sign = { error: true }; }
            }
        }
    }
    Process {
        id: signInit
        running: false
        command: ["sh", "-c", page.signTool + 'exec "$p" init']
        stderr: StdioCollector { id: signInitErr }
        onExited: function (code) {
            page.signNote = code === 0 ? qsTr("Build key made. One administrator step is left: trust it (below).")
                                       : qsTr("The key was not made: %1").arg(String(signInitErr.text || "").trim() || ("exit " + code));
            signProc.running = true;
        }
    }
    Process { id: signCopy; running: false }

    title: qsTr("Store")
    blurb: qsTr("Which sources the Store searches, and whether it asks first.")

    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        art: "bag"
        heroTitle: UpdateWatch.count > 0 ? (UpdateWatch.count === 1 ? qsTr("1 app has an update") : qsTr("%1 apps have updates").arg(UpdateWatch.count)) : qsTr("Nyxus Store")
        heroSub: qsTr("System packages come first; these are the other shelves it may look on")
        heroReads: [
            { label: qsTr("AUR"), value: SettingsStore.value("app_store_include_aur", false) ? qsTr("On") : qsTr("Off"), note: SettingsStore.value("app_store_include_aur", false) ? qsTr("made by the community") : qsTr("community packages hidden") },
            { label: qsTr("Flatpak"), value: SettingsStore.value("app_store_include_flatpak", true) ? qsTr("On") : qsTr("Off"), note: SettingsStore.value("app_store_include_flatpak", true) ? qsTr("apps in their own box") : qsTr("not searched") },
            { label: qsTr("Asks first"), value: SettingsStore.value("app_store_confirm_install", true) ? qsTr("Yes") : qsTr("No"), note: SettingsStore.value("app_store_confirm_install", true) ? qsTr("before it installs") : qsTr("installs on one click") } ]
        heroActions: Component { Flow { spacing: 8
            SetButton { text: qsTr("Open the Store"); icon: "bag"; primary: true; onClicked: Bus.openStore() }
            SetButton { text: qsTr("Find & install apps"); icon: "search"; onClicked: Bus.openSettings("store-search") }
            SetButton { text: qsTr("Updates"); icon: "refresh"; onClicked: Bus.openSettings("updates") }
        } }
        label: qsTr("Sources")
        icon: "bag"
        status: SettingsStore.value("app_store_confirm_install", true) ? qsTr("Confirms actions") : qsTr("No confirm")
        level: SettingsStore.value("app_store_confirm_install", true) ? 0 : 1
        live: qsTr("system packages first")
        readouts: [
            { label: qsTr("AUR"), value: SettingsStore.value("app_store_include_aur", false) ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Flatpak"), value: SettingsStore.value("app_store_include_flatpak", true) ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Opens on"), value: page.landingLabel },
            { label: qsTr("Updates"), value: UpdateWatch.checkedAt > 0 || UpdateWatch.count > 0 ? String(UpdateWatch.count) : "—",
              level: UpdateWatch.count > 0 ? 1 : 0 }
        ]
    }

    SetCard {
        heading: qsTr("Sources")
        tone: page.tone
        SetRow {
            icon: "box"
            title: qsTr("Include the AUR")
            sub: qsTr("Community packages · system packages stay first")
            SetSwitch { key: "app_store_include_aur"; defaultValue: false }
        }
        SetRow {
            icon: "shield"
            title: qsTr("Expert: build AUR packages without review")
            sub: page.sign.required
                 ? qsTr("Off: you read each build script first. On: builds run unreviewed, are never signed, and so cannot install here")
                 : qsTr("Off: you read each build script first and AUR stays out of Update all. On: AUR builds run unattended.")
            SetSwitch { key: "app_store_aur_unattended"; defaultValue: false }
        }
        SetRow {
            icon: "box"
            title: qsTr("Include Flatpak")
            sub: qsTr("Also search Flatpak apps")
            SetSwitch { key: "app_store_include_flatpak"; defaultValue: true }
        }
    }

    // batch 5: "Open on" and "Ask first" are how the Store behaves, not where it looks; they had sat
    // under SOURCES
    SetCard {
        heading: qsTr("Opening and installing")
        tone: page.tone
        SetRow {
            icon: "bag"
            title: qsTr("Open on")
            sub: qsTr("Which page the Store starts on")
            SetChoice {
                key: "app_store_landing"
                defaultValue: "Home"
                value: page.landingValue
                options: [{ value: "Home", label: qsTr("Home") }, { value: "Installed", label: qsTr("Installed") },
                          { value: "Updates", label: qsTr("Updates") }, { value: "History", label: qsTr("History") }]
            }
        }
        SetRow {
            icon: "check"
            title: qsTr("Ask first")
            sub: qsTr("Confirm before installing or uninstalling anything")
            SetSwitch { key: "app_store_confirm_install"; defaultValue: true }
        }
    }

    SetCard {
        heading: qsTr("Signed builds")
        tone: page.tone
        SetRow {
            icon: "shield"
            title: qsTr("Install only signed package files")
            sub: page.sign.required
                 ? qsTr("On · a package file with no signature, or one signed by a key this computer does not trust, is refused")
                 : qsTr("Off · package files install even when nobody signed them (an administrator turns this on)")
            chip: !page.signRead ? "" : page.sign.required ? qsTr("On") : qsTr("Off")
            chipTone: page.sign.required ? "ok" : "warn"
        }
        SetRow {
            icon: "key"
            title: qsTr("This computer's build key")
            sub: !page.signRead ? qsTr("Reading…")
                 : page.sign.missing ? qsTr("The signing tool (nyxus-pkgsign) is not installed")
                 : page.sign.key ? qsTr("Signs what this computer builds (AUR installs) · %1").arg(String(page.sign.fingerprint || "").slice(-16))
                 : qsTr("Not made yet · AUR installs cannot be signed")
            chip: page.sign.key ? qsTr("Ready") : ""
            chipTone: "ok"
            SetButton {
                visible: page.signRead && !page.sign.missing && !page.sign.key
                text: qsTr("Make the key")
                icon: "key"
                tone: page.tone
                busy: signInit.running
                onClicked: signInit.running = true
            }
        }
        SetRow {
            icon: "lock"
            visible: page.sign.key === true
            title: qsTr("Trusted by the package manager")
            sub: page.sign.pacman_trusts_key === "yes"
                 ? qsTr("Yes · AUR builds you reviewed are signed and pacman accepts them")
                 : qsTr("Not yet · an administrator runs the two commands below once")
            chip: page.sign.pacman_trusts_key === "yes" ? qsTr("Trusted") : qsTr("Waiting")
            chipTone: page.sign.pacman_trusts_key === "yes" ? "ok" : "warn"
            SetButton {
                visible: page.sign.pacman_trusts_key !== "yes" && page.trustCommands !== ""
                text: qsTr("Copy commands")
                icon: "clip"
                small: true
                tone: page.tone
                onClicked: {
                    signCopy.command = ["wl-copy", "--", page.trustCommands];
                    signCopy.running = true;
                    page.signNote = qsTr("Copied. Paste them into a terminal as an administrator.");
                }
            }
        }
        // the commands and the rules in full, wrapped: a row caption is one line (Q-032 fix round 1)
        Column {
            Layout.fillWidth: true
            visible: page.signRead && !page.sign.missing
            padding: Theme.s5
            spacing: Theme.s3
            Text {
                visible: page.sign.key === true && page.sign.pacman_trusts_key !== "yes" && page.trustCommands !== ""
                width: parent.width - 2 * parent.padding
                text: page.trustCommands
                color: Theme.swText
                wrapMode: Text.WrapAnywhere
                font.family: Theme.fNum; font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
            Text {
                width: parent.width - 2 * parent.padding
                text: qsTr("What gets signed: only an AUR build you reviewed in the Store, one package at a time; the build script must still be the one you read. A build you start yourself (makepkg, yay) is not signed, so while this is on pacman refuses to install it: install AUR packages and their updates from the Store.")
                color: Theme.swBody
                wrapMode: Text.Wrap
                font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                renderType: Theme.textCrisp
            }
            Text {
                width: parent.width - 2 * parent.padding
                text: qsTr("The limit: the build key has no password (the Store uses it on its own) and lives in your home folder, so a program that already runs as you could use it. This stops mistakes and tricked installs; it is no wall against software already running as you.")
                color: Theme.swBody
                wrapMode: Text.Wrap
                font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                renderType: Theme.textCrisp
            }
        }
        SetRow {
            visible: page.signNote !== ""
            icon: "check"
            title: page.signNote
        }
    }


    SetResetRow {
        what: qsTr("Store")
        keys: ["app_store_include_aur", "app_store_aur_unattended", "app_store_include_flatpak",
               "app_store_landing", "app_store_confirm_install"]
    }
}
