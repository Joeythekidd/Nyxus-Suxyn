pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ File Sharing.
// REL-61: browsing someone else's share and serving this machine are different
// risk profiles. Browsing uses packaged GVFS backends; serving stays off unless
// Samba exists and the user confirms one named folder.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    // QA 2026-11-20: used below and never declared, so every status call ran
    // `env undefined nyxus-…` and the page reported its tools "not on PATH".
    // Same declaration as SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    title: qsTr("File Sharing")
    blurb: qsTr("Open network shares, and see what is missing for serving this computer.")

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

    SetInstGeneric {
        label: qsTr("Sharing")
        status: page.servingActive ? qsTr("Serving") : (page.servingPossible ? qsTr("Off") : qsTr("Not set up"))
        level: page.servingActive ? 0 : -1
        readouts: [
            { label: qsTr("Folders"), value: String(page.shares.length) },
            { label: qsTr("Serving"), value: page.servingActive ? qsTr("On") : qsTr("Off"), level: page.servingActive ? 1 : 0 },
            { label: qsTr("Available"), value: page.servingPossible ? qsTr("Yes") : qsTr("No") }
        ]
    }

    SetCard {
        heading: qsTr("Browse another computer")
        tone: page.tone
        note: qsTr("This direction opens a remote SMB, SFTP or NFS location through gio/GVFS. It does not open a port on this machine.")

        SetIceFace {
            compact: true
            kicker: qsTr("SMB CLIENT")
            reading: page.sharePackages["gvfs-smb"] ? qsTr("Packaged") : qsTr("Missing")
            caption: page.shareTools.gio
                     ? qsTr("gio opens network locations in Files")
                     : qsTr("gio is not on PATH")
            detail: page.sharePackages["gvfs-wsdd"] && page.sharePackages["gvfs-dnssd"]
                    ? qsTr("Windows and mDNS discovery backends are packaged")
                    : qsTr("Discovery backend is missing")
            selected: !!page.sharePackages["gvfs-smb"]
        }

        SetRow {
            title: qsTr("Network browser")
            sub: qsTr("Show advertised Windows, Mac and NAS shares")

            SetButton {
                text: qsTr("Open Network")
                tone: page.tone
                busy: shareAction.running
                onClicked: page.browseNetwork("network:///")
            }
        }

        SetRow {
            title: qsTr("Direct address")
            sub: qsTr("Use smb://host/share, sftp://host/ or nfs://host/export")

            TextInput {
                renderType: Theme.textCrisp
                width: Theme.s10 + Theme.s10 + Theme.s10 + Theme.s10 + Theme.s10 + Theme.s7
                height: Theme.s9
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                clip: true
                text: page.browseUri
                onTextChanged: page.browseUri = text
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s4

            SetButton {
                text: qsTr("Open address")
                tone: page.tone
                enabled: page.browseUri !== "" && !shareAction.running
                busy: shareAction.running
                onClicked: page.browseNetwork(page.browseUri)
            }
        }
    }

    SetCard {
        heading: qsTr("Share from this computer")
        tone: page.tone
        note: qsTr("Serving opens this machine to the network, so it is off by default and only ever shares one named folder after an exact confirmation.")

        SetIceFace {
            compact: true
            kicker: qsTr("SAMBA SERVER")
            reading: page.sharePackages.samba ? qsTr("Packaged") : qsTr("Not packaged")
            caption: page.sharePackages.samba
                     ? (!page.shareTools.smbd ? qsTr("Samba is in the ISO list; smbd is not on this host")
                        : page.servingActive ? qsTr("Samba is running") : qsTr("Samba is installed but serving is off"))
                     : qsTr("Serving needs the samba package; browsing does not")
            detail: qsTr("The whole home directory is refused")
            selected: page.servingActive
        }

        SetRow {
            title: qsTr("Serving switch")
            sub: qsTr("Starts Samba and opens the Samba firewall service; no folder is shared until you add one below")
            available: (page.sharePackages.samba === true)
            unavailableReason: qsTr("Serving needs the samba package")
        }

        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            text: qsTr("To turn on serving, type exactly: ENABLE FILE SHARING")
            color: Theme.textDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            wrapMode: Text.WordWrap
        }

        TextInput {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            Layout.preferredHeight: Theme.s9
            enabled: (page.sharePackages.samba === true) && !page.servingActive
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            clip: true
            text: page.enableConfirm
            onTextChanged: page.enableConfirm = text
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s4

            SetButton {
                text: qsTr("Turn on serving")
                danger: true
                confirmText: qsTr("Start Samba")
                tone: page.tone
                enabled: (page.sharePackages.samba === true) && page.enableConfirm === "ENABLE FILE SHARING"
                         && !page.servingActive && !shareAction.running
                busy: shareAction.running
                onClicked: page.enableServing()
            }
        }

        SetRow {
            visible: page.shares.length === 0
            title: qsTr("Shared folders")
            sub: page.servingActive ? qsTr("No folder is shared") : qsTr("Serving is off")
        }

        Repeater {
            model: page.shares
            delegate: SetIceFace {
                required property var modelData
                compact: true
                kicker: qsTr("SHARE")
                reading: String(modelData.name || "")
                caption: String(modelData.path || "")
                detail: qsTr("Read-only SMB usershare")
                selected: true
            }
        }

        SetRow {
            title: qsTr("Share name")
            sub: qsTr("Letters, numbers, dash or underscore")
            available: page.servingPossible
            unavailableReason: qsTr("Turn on Samba serving first")

            TextInput {
                renderType: Theme.textCrisp
                width: Theme.s10 + Theme.s10 + Theme.s10 + Theme.s9 + Theme.s8
                height: Theme.s9
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                clip: true
                text: page.shareName
                onTextChanged: page.shareName = text
            }
        }

        SetRow {
            title: qsTr("Folder")
            sub: qsTr("Use an absolute path; never choose the whole home directory")
            available: page.servingPossible
            unavailableReason: qsTr("Turn on Samba serving first")

            TextInput {
                renderType: Theme.textCrisp
                width: Theme.s10 + Theme.s10 + Theme.s10 + Theme.s10 + Theme.s10 + Theme.s7
                height: Theme.s9
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                clip: true
                text: page.shareFolder
                onTextChanged: page.shareFolder = text
            }
        }

        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            text: page.sharePhrase !== ""
                  ? qsTr("To share, type exactly: %1").arg(page.sharePhrase)
                  : qsTr("Enter one folder and share name to see the confirmation phrase.")
            color: Theme.textDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            wrapMode: Text.WordWrap
        }

        TextInput {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            Layout.preferredHeight: Theme.s9
            enabled: page.servingPossible
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            clip: true
            text: page.shareConfirm
            onTextChanged: page.shareConfirm = text
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s4

            SetButton {
                text: qsTr("Share folder")
                danger: true
                confirmText: qsTr("Share %1").arg(page.shareName)
                tone: page.tone
                enabled: page.servingPossible && page.shareConfirm === page.sharePhrase
                         && !shareAction.running
                busy: shareAction.running
                onClicked: page.serveFolder()
            }
        }

        SetIceFace {
            visible: page.shareNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.shareNote
        }
    }
}
