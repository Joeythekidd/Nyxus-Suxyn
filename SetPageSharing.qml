pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ File sharing.
// REL-61: browsing someone else's share and serving this machine are different
// risk profiles. Browsing uses packaged GVFS backends; serving stays off unless
// Samba exists and the user confirms one named folder.
import Quickshell
import Quickshell.Io
import QtQuick

SetPage {
    id: page
    property var entry: null
    // QA 2026-11-20: used below and never declared, so every status call ran
    // `env undefined nyxus-…` and the page reported its tools "not on PATH".
    // Same declaration as SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    title: qsTr("File sharing")
    blurb: qsTr("Open shared folders on other computers, and see what is missing to share this one.")

    property var shareTools: ({})
    property var sharePackages: ({})
    property var shares: []
    property bool servingPossible: false
    property bool servingActive: false
    property string shareNote: ""
    property string browseUri: "network:///"
    property string shareName: "nyxus-drop"
    property string shareFolder: ""
    property string shareConfirm: ""
    property string enableConfirm: ""

    readonly property string sharePhrase: page.shareName !== "" && page.shareFolder !== ""
        ? "SHARE " + page.shareName + " " + page.shareFolder : ""

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        shareStatus.running = true;
    }

    Component.onCompleted: shareStatus.running = true

    function refresh() {
        if (!shareStatus.running)
            shareStatus.running = true;
    }

    function browseNetwork(uri) {
        if (shareAction.running)
            return;
        shareAction.command = ["env", page.execPath, "nyxus-share", "browse", uri];
        shareAction.running = true;
    }

    function serveFolder() {
        if (shareAction.running || page.shareConfirm !== page.sharePhrase)
            return;
        shareAction.command = ["env", page.execPath, "nyxus-share", "serve",
                               page.shareName, page.shareFolder,
                               "--confirm", page.shareConfirm];
        shareAction.running = true;
    }

    function enableServing() {
        if (shareAction.running || page.enableConfirm !== "ENABLE FILE SHARING")
            return;
        shareAction.command = ["env", page.execPath, "nyxus-share", "enable-serving",
                               "--confirm", page.enableConfirm];
        shareAction.running = true;
    }

    Process {
        id: shareStatus
        running: false
        command: ["env", page.execPath, "nyxus-share", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text || "{}"));
                    page.shareTools = j.tools || ({});
                    page.sharePackages = j.packaged || ({});
                    page.servingPossible = !!j.servingPossible;
                    page.servingActive = !!j.servingActive;
                    page.shares = j.shares || [];
                    page.shareNote = j.note || "";
                } catch (e) {
                    page.shareNote = qsTr("Could not read sharing status.");
                }
            }
        }
    }

    Process {
        id: shareAction
        running: false
        command: ["env", page.execPath, "nyxus-share", "status"]
        onExited: function (_code) { page.refresh(); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text || "{}"));
                    page.shareNote = j.note || "";
                } catch (e) {
                    page.shareNote = qsTr("Sharing action finished.");
                }
            }
        }
    }

    // ══ LAYOUT (suxyn batch 3, 2026-11-28) ═════════════════════════════════════════════════
    // Every control sits in its own row, as the approved pages draw them (Direction A, set-display):
    // the address field in the Direct address row with Open on the row under it; the two typed
    // confirmations in rows of their own, with the action on the row after. They were bare text
    // inputs with no frame and helper lines floating between rows, and the actions were greyed
    // buttons under the cards. The serving rows appear only once Samba is there to serve with; a
    // button appears only when its action can run, and its row says what is still missing.
    SetInstGeneric {
        // "File sharing", not "Sharing": the section label, this row and the service row below
        // all read "Sharing" three times over
        label: qsTr("File sharing")
        icon: "share"
        status: page.servingActive ? qsTr("Sharing") : (page.servingPossible ? qsTr("Off") : qsTr("Not set up"))
        level: page.servingActive ? 0 : -1
        readouts: [
            { label: qsTr("Folders"), value: String(page.shares.length) },
            { label: qsTr("Sharing"), value: page.servingActive ? qsTr("On") : qsTr("Off"), level: page.servingActive ? 1 : 0 },
            { label: qsTr("Available"), value: page.servingPossible ? qsTr("Yes") : qsTr("No") }
        ]
    }

    SetCard {
        heading: qsTr("Browse another computer")
        tone: page.tone
        note: qsTr("This opens a shared folder on another computer. It does not open anything on this one.")

        SetIceFace {
            compact: true
            icon: "folder"
            kicker: qsTr("BROWSING")
            reading: page.sharePackages["gvfs-smb"] ? qsTr("Installed") : qsTr("Missing")
            caption: page.shareTools.gio
                     ? qsTr("Network folders open in Files")
                     : qsTr("Browsing needs the gio tool, which is missing")
            detail: page.sharePackages["gvfs-wsdd"] && page.sharePackages["gvfs-dnssd"]
                    ? qsTr("Windows and local network discovery are installed")
                    : qsTr("Network discovery is not installed")
            selected: !!page.sharePackages["gvfs-smb"]
        }

        SetRow {
            icon: "sitemap"    // the machines on the network (it wore the globe, Time & language's glyph)
            title: qsTr("Network browser")
            sub: qsTr("Shows Windows, Mac and NAS shares that announce themselves")

            SetButton {
                text: qsTr("Open Network")
                tone: page.tone
                busy: shareAction.running
                onClicked: page.browseNetwork("network:///")
            }
        }

        SetRow {
            title: qsTr("Direct address")
            sub: qsTr("Type an address like smb://host/share or sftp://host/")

            SetField {
                width: 260
                implicitWidth: 260
                placeholder: "smb://host/share"
                text: page.browseUri
                onEdited: function (t) { page.browseUri = t; }
                onAccepted: if (page.browseUri !== "") page.browseNetwork(page.browseUri)
            }
        }

        SetRow {
            icon: "folder"
            title: qsTr("Open address")
            sub: page.browseUri !== "" ? page.browseUri : qsTr("Type an address above first")

            SetButton {
                visible: page.browseUri !== ""
                text: qsTr("Open")
                tone: page.tone
                busy: shareAction.running
                onClicked: page.browseNetwork(page.browseUri)
            }
        }
    }

    SetCard {
        heading: qsTr("Share from this computer")
        tone: page.tone
        note: qsTr("Sharing opens this computer to the network, so it is off by default and only shares one named folder after you type an exact confirmation.")

        SetIceFace {
            compact: true
            icon: "share"
            kicker: qsTr("SAMBA")
            reading: page.sharePackages.samba ? qsTr("Installed") : qsTr("Not installed")
            caption: qsTr("Sharing service")
            detail: page.sharePackages.samba
                    ? (!page.shareTools.smbd ? qsTr("Part of the system, but its service is not installed")
                       : page.servingActive ? qsTr("Running") : qsTr("Installed · sharing is off"))
                    : qsTr("Needs the samba package · browsing does not")
            selected: page.servingActive
        }

        // turning serving on: the typed confirmation, then the action (only while it is off and Samba is there)
        SetRow {
            visible: page.sharePackages.samba === true && !page.servingActive
            icon: "key"
            title: qsTr("Confirm turning sharing on")
            sub: qsTr("Type exactly: ENABLE FILE SHARING")

            SetField {
                width: 260
                implicitWidth: 260
                placeholder: "ENABLE FILE SHARING"
                text: page.enableConfirm
                onEdited: function (t) { page.enableConfirm = t; }
            }
        }
        SetRow {
            visible: page.sharePackages.samba === true && !page.servingActive
            icon: "power"
            title: qsTr("Turn on sharing")
            sub: page.enableConfirm === "ENABLE FILE SHARING"
                 ? qsTr("Starts Samba and opens its firewall port · no folder is shared until you add one")
                 : qsTr("Type the confirmation above first")

            SetButton {
                visible: page.enableConfirm === "ENABLE FILE SHARING" || shareAction.running
                text: qsTr("Turn on")
                danger: true
                confirmText: qsTr("Start Samba")
                tone: page.tone
                busy: shareAction.running
                onClicked: page.enableServing()
            }
        }

        SetRow {
            visible: page.shares.length === 0
            icon: "folder"
            title: qsTr("Shared folders")
            sub: page.servingActive ? qsTr("No folder is shared") : qsTr("Sharing is off")
        }

        Repeater {
            model: page.shares
            delegate: SetIceFace {
                required property var modelData
                compact: true
                icon: "folder"
                kicker: qsTr("SHARE")
                reading: String(modelData.name || "")
                caption: String(modelData.path || "")
                detail: qsTr("Shared read only")
                selected: true
            }
        }

        // sharing a folder: its name, its path, the typed confirmation, then the action
        SetRow {
            title: qsTr("Share name")
            sub: qsTr("Letters, numbers, dashes or underscores")
            available: page.servingPossible
            unavailableReason: qsTr("Turn on sharing first")

            SetField {
                width: 220
                implicitWidth: 220
                text: page.shareName
                onEdited: function (t) { page.shareName = t; }
            }
        }

        SetRow {
            icon: "folder"
            title: qsTr("Folder")
            sub: qsTr("Type the full path · never your whole home folder")
            available: page.servingPossible
            unavailableReason: qsTr("Turn on sharing first")

            SetField {
                width: 260
                implicitWidth: 260
                placeholder: "/home/you/Public"
                text: page.shareFolder
                onEdited: function (t) { page.shareFolder = t; }
            }
        }

        SetRow {
            icon: "key"
            title: qsTr("Confirm sharing this folder")
            sub: page.sharePhrase !== "" ? qsTr("Type exactly: %1").arg(page.sharePhrase)
                                         : qsTr("Fill in the share name and folder first")
            available: page.servingPossible

            SetField {
                visible: page.sharePhrase !== ""
                width: 260
                implicitWidth: 260
                text: page.shareConfirm
                onEdited: function (t) { page.shareConfirm = t; }
            }
        }

        SetRow {
            icon: "share"
            title: qsTr("Share folder")
            sub: page.sharePhrase !== "" && page.shareConfirm === page.sharePhrase
                 ? qsTr("Shares %1 read only as %2").arg(page.shareFolder).arg(page.shareName)
                 : qsTr("Type the confirmation above first")
            available: page.servingPossible

            SetButton {
                visible: (page.sharePhrase !== "" && page.shareConfirm === page.sharePhrase) || shareAction.running
                text: qsTr("Share")
                danger: true
                confirmText: qsTr("Share %1").arg(page.shareName)
                tone: page.tone
                busy: shareAction.running
                onClicked: page.serveFolder()
            }
        }

        SetIceFace {
            visible: page.shareNote !== ""
            compact: true
            icon: "note"       // the house note (the "i" disc draws its ink in an accent, off-family: P4)
            kicker: qsTr("NOTE")
            caption: page.shareNote
        }
    }
}
