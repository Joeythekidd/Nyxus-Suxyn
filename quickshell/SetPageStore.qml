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
    onReshown: { signProc.running = true; shelfProc.running = true; }
    Component.onCompleted: { signProc.running = true; shelfProc.running = true; }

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

    ownStage: true

    // ══ THE SHELVES (T-0146): what the page opens on ═════════════════════════════════════════════
    // The three places the Store can take an app from, as three shelves: the system's own packages (always first, never
    // switched off), the AUR and Flatpak. A shelf that is switched on is lit; one that is off is its outline. On each
    // stands how many things on THIS computer came from it, counted from the package manager's own records (read once
    // when the page opens and when it is shown again; nothing is asked of the internet).
    readonly property bool aurOn: SettingsStore.boolValue("app_store_include_aur", false)
    readonly property bool flatpakOn: SettingsStore.boolValue("app_store_include_flatpak", true)
    readonly property bool asksFirst: SettingsStore.boolValue("app_store_confirm_install", true)
    property var shelfCount: ({ system: -1, aur: -1, flatpak: -1 })       // -1 = could not be counted; flatpak -2 = not installed
    property bool shelvesRead: false
    Process {
        id: shelfProc
        running: false
        command: ["sh", "-c", 'if command -v pacman >/dev/null 2>&1 && l=$(pacman -Qnq 2>/dev/null); then a=$(printf "%s\\n" "$l" | grep -c .); b=$(pacman -Qmq 2>/dev/null | grep -c .); else a=-1; b=-1; fi; '
          + 'if command -v flatpak >/dev/null 2>&1; then if l=$(timeout 5 flatpak list --app --columns=application 2>/dev/null); then c=$(printf "%s\\n" "$l" | grep -c .); else c=-1; fi; else c=-2; fi; echo "$a $b $c"']
        stdout: StdioCollector {
            onStreamFinished: {
                var f = String(this.text).trim().split(/\s+/);
                if (f.length === 3)
                    page.shelfCount = { system: Number(f[0]), aur: Number(f[1]), flatpak: Number(f[2]) };
                page.shelvesRead = true;
            }
        }
    }
    // what is wrong with signing, if anything: the page's own readings, in the order they matter
    readonly property string signFault: !page.signRead || page.sign.missing || page.sign.error ? ""
        : page.sign.key === true && page.sign.pacman_trusts_key !== "yes" ? "untrusted"
        : page.sign.required && !page.sign.key && page.aurOn ? "nokey" : ""
    component Shelf: SetHero.Plate {
        id: shelf
        property string name: ""
        property string says: ""
        property int count: -1
        property bool on: true
        Layout.fillWidth: true
        Layout.preferredWidth: 10
        implicitHeight: 124
        lift: shelf.on ? 1 : 0
        hollow: !shelf.on
        Accessible.role: Accessible.StaticText
        Accessible.name: shelf.name + ": " + (shelf.on ? qsTr("On") : qsTr("Off")) + (shelf.count >= 0 ? ", " + qsTr("%1 installed").arg(shelf.count) : "") + ", " + shelf.says
        SetHero.Tag { x: Theme.s5; y: Theme.s5; width: parent.width - 2 * Theme.s5 - Theme.s8; text: shelf.name; on: shelf.on }
        SetHero.Lamp { anchors.right: parent.right; anchors.rightMargin: Theme.s4; y: Theme.s3; tone: shelf.on ? "ok" : "dim" }
        SetHero.Figure {
            x: Theme.s5; y: Theme.s5 + Theme.tMicro + Theme.s4
            px: Theme.typePx(30)
            opacity: shelf.on ? 1 : 0.5
            value: shelf.count >= 0 ? String(shelf.count) : ""
            unit: shelf.count >= 0 ? qsTr("installed") : ""
        }
        Text {
            x: Theme.s5
            anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s5
            width: parent.width - 2 * Theme.s5
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: shelf.says
            color: shelf.on ? Theme.swLabel : Theme.swHint
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
    }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Store")
            tone: page.signFault !== "" ? "warn" : "ok"
            SetHero.Words {
                tone: stage.tone
                // what is wrong comes first: a build key nothing trusts, AUR installs that cannot be signed
                title: page.signFault === "untrusted" ? qsTr("The build key is not trusted yet")
                     : page.signFault === "nokey" ? qsTr("AUR installs cannot be signed")
                     : UpdateWatch.count > 0 ? (UpdateWatch.count === 1 ? qsTr("1 app has an update") : qsTr("%1 apps have updates").arg(UpdateWatch.count)) : qsTr("Nyxus Store")
                sub: page.signFault === "untrusted" ? qsTr("An administrator runs the two commands below once; until then the AUR builds you reviewed cannot install")
                   : page.signFault === "nokey" ? qsTr("Only signed package files install here, and this computer has no build key yet. Make the key below.")
                   : qsTr("System packages come first; these are the other shelves it may look on")
            }
            GridLayout {
                Layout.fillWidth: true
                columns: stage.wide ? 3 : 1
                columnSpacing: Theme.s5
                rowSpacing: Theme.s4
                Shelf { name: qsTr("System packages"); count: page.shelfCount.system; says: page.shelvesRead && page.shelfCount.system === -1 ? qsTr("no answer, not counted") : qsTr("always searched first") }
                Shelf { name: qsTr("AUR"); on: page.aurOn; count: page.shelfCount.aur; says: page.shelvesRead && page.shelfCount.aur === -1 && page.aurOn ? qsTr("no answer, not counted") : page.aurOn ? qsTr("made by the community") : qsTr("community packages hidden") }
                Shelf { name: qsTr("Flatpak"); on: page.flatpakOn && page.shelfCount.flatpak !== -2; count: page.shelfCount.flatpak
                        says: page.shelfCount.flatpak === -2 ? qsTr("Flatpak is not installed") : page.shelvesRead && page.shelfCount.flatpak === -1 ? qsTr("no answer, not counted") : page.flatpakOn ? qsTr("apps in their own box") : qsTr("not searched") }
            }
            // the pills and what stands beside them share a row only while the widest pill fits there: a longer
            // language or larger text puts the actions on a row of their own, and no pill runs under them
            GridLayout {
                id: foot
                Layout.fillWidth: true
                readonly property real widest: {
                    let m = 0;
                    for (let i = 0; i < pills.children.length; ++i)
                        if (pills.children[i].visible) m = Math.max(m, pills.children[i].implicitWidth);
                    return m;
                }
                columns: acts.implicitWidth + foot.widest + Theme.s5 <= foot.width ? 2 : 1
                columnSpacing: Theme.s5
                rowSpacing: Theme.s4
                Flow {
                    id: pills
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s3
                    SetHero.Pill { label: qsTr("Asks first"); value: page.asksFirst ? qsTr("before it installs") : qsTr("installs on one click"); tone: page.asksFirst ? "" : "warn"; hollow: true; go: function () { page.reveal(openCard); } }
                    SetHero.Pill { label: qsTr("Opens on"); value: page.landingLabel; go: function () { page.reveal(openCard); } }
                    SetHero.Pill { label: qsTr("Signed builds"); value: !page.signRead ? qsTr("Reading…") : page.sign.required ? qsTr("On") : qsTr("Off")
                                   tone: !page.signRead ? "" : page.signFault !== "" ? "warn" : page.sign.required ? "ok" : ""; go: function () { page.reveal(signCard); } }
                    SetHero.Pill { visible: UpdateWatch.checkedAt > 0 || UpdateWatch.count > 0; label: qsTr("Updates"); value: String(UpdateWatch.count); tone: UpdateWatch.count > 0 ? "ok" : ""; go: function () { Bus.openSettings("updates"); } }
                }
                RowLayout {
                    id: acts
                    Layout.alignment: Qt.AlignVCenter | (foot.columns === 2 ? Qt.AlignRight : Qt.AlignLeft)
                    spacing: Theme.s5
                    // the app itself, in its own colour
                    SetHero.Mark { Layout.alignment: Qt.AlignVCenter; Layout.rightMargin: Theme.s3; icon: "nyxus-store"; name: qsTr("Store"); visible: stage.wide }
                    SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Open the Store"); icon: "bag"; primary: true; onClicked: Bus.openStore() }
                    SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Find & install apps"); icon: "search"; onClicked: Bus.openSettings("store-search") }
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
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
        id: sourcesCard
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
        id: openCard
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
            sub: qsTr("Confirm before installing · uninstalling always asks")
            SetSwitch { key: "app_store_confirm_install"; defaultValue: true }
        }
    }

    SetCard {
        id: signCard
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
            padding: Math.round(Theme.rPlate) + Theme.s4      // in line with the card's name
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
