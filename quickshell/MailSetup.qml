pragma ComponentBehavior: Bound
// Nyxus Mail — adding an account, and one account's settings (Q-039a2, 2026-12-04).
//
// ADD (under a minute): name + address → Continue. A known provider (iCloud, Gmail, Outlook, Yahoo, AOL, Fastmail,
// Proton) is recognised from the address with no network at all; any other domain is looked up — ONLY that domain:
// its MX records (Google Workspace / Microsoft 365 / iCloud custom domains), Mozilla's public provider list, the
// domain's own autoconfig file and its RFC 6186 SRV records — and the sheet says so before it asks. Then the one
// thing that provider needs, in plain words with the link (iCloud / Gmail / Yahoo / AOL: an app password;
// Outlook.com: Microsoft sign-in in the browser with a short code), and Sign in, which proves both servers work.
// ACCOUNT: name, label, colour, signature (above or below the quote), other From addresses with their own
// signature and Reply-To, notifications, servers, a new password or a new Microsoft sign-in, order, remove.
import Quickshell
import QtQuick
import QtQuick.Layouts
import "./appkit"

ColumnLayout {
    id: su
    required property var app
    property string mode: "setup"            // setup | account
    spacing: Theme.s3

    // ── setup state ──
    property string step: "address"          // address | provider | signin
    property string provider: ""
    property bool advanced: false
    property bool busy: false
    property string err: ""
    property string errStep: ""
    property string looking: ""              // what detect is doing, in words
    property var found: null                 // detect result
    property string imapSec: "ssl"
    property string smtpSec: "ssl"
    // Microsoft sign-in
    property var oauth: null                 // {user_code, verification_uri, device_code}
    property string pending: ""              // the finished sign-in, waiting for Sign in
    property bool userEdited: false
    readonly property var preset: { for (var i = 0; i < su.app.presets.length; i++) if (su.app.presets[i].id === su.provider) return su.app.presets[i]; return null; }
    readonly property bool isOauth: !!su.preset && su.preset.auth === "oauth"

    function reset() {
        su.step = "address"; su.provider = ""; su.advanced = false; su.busy = false; su.err = ""; su.errStep = "";
        su.found = null; su.oauth = null; su.pending = ""; su.userEdited = false; su.looking = "";
        sPass.text = ""; sClient.text = "";
        Qt.callLater(function () { if (!sName.text.length) sName.focusField(); else sEmail.focusField(); });
    }
    function usePreset(id, keepEmail) {
        su.provider = id;
        var p = su.preset;
        if (!p) return;
        sImapHost.text = p.imap[0]; sImapPort.text = String(p.imap[1]); su.imapSec = p.imap[2];
        sSmtpHost.text = p.smtp[0]; sSmtpPort.text = String(p.smtp[1]); su.smtpSec = p.smtp[2];
        if (!su.userEdited) sUser.text = sEmail.text;
        su.advanced = id === "other" && !su.found;
        su.step = "signin";
        su.err = "";
        Qt.callLater(function () { if (!sEmail.text.length) sEmail.focusField(); else if (!su.isOauth) sPass.focusField(); });
    }
    function useSettings(s) {
        sImapHost.text = s.imap[0]; sImapPort.text = String(s.imap[1]); su.imapSec = s.imap[2];
        sSmtpHost.text = s.smtp[0]; sSmtpPort.text = String(s.smtp[1]); su.smtpSec = s.smtp[2];
        if (!su.userEdited) sUser.text = s.user || sEmail.text;
    }
    function next() {
        var e = sEmail.text.trim();
        if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(e)) { su.err = qsTr("Type your whole email address, like name@example.com."); su.errStep = "email"; return; }
        su.err = ""; su.errStep = "";
        var dom = e.split("@")[1].toLowerCase();
        for (var i = 0; i < su.app.presets.length; i++)
            if (su.app.presets[i].domains.indexOf(dom) >= 0) { su.found = { provider: su.app.presets[i].id, source: "preset" }; su.usePreset(su.app.presets[i].id); return; }
        su.busy = true;
        su.looking = qsTr("Looking up the mail servers for %1…").arg(dom);
        su.app.net.run(["detect", e], function (r) {
            su.busy = false; su.looking = "";
            if (!r.ok) { su.err = r.error; return; }
            su.found = r;
            if (r.provider !== "other") { su.usePreset(r.provider); return; }
            su.usePreset("other");
            if (r.settings) su.useSettings(r.settings);
            su.advanced = r.source === "guess";
        });
    }
    function blob() {
        var o = { name: sName.text.trim(), email: sEmail.text.trim(), user: sUser.text.trim() || sEmail.text.trim(), provider: su.provider,
                  imapHost: sImapHost.text.trim(), imapPort: Number(sImapPort.text), imapSec: su.imapSec,
                  smtpHost: sSmtpHost.text.trim(), smtpPort: Number(sSmtpPort.text), smtpSec: su.smtpSec };
        if (su.isOauth) {
            o.auth = "oauth";
            o.oauth = { authority: su.preset.oauth.authority, scope: su.preset.oauth.scope, client: sClient.text.trim() };
            if (su.pending.length) o.pending = su.pending;
        }
        return JSON.stringify(o);
    }
    function msStart() {
        if (!sClient.text.trim().length) { su.advanced = true; su.err = qsTr("Paste your Microsoft app ID under Server settings first (the box below explains where it comes from)."); su.errStep = "client"; return; }
        su.busy = true; su.err = "";
        su.app.net.run(["oauthstart", su.blob()], function (r) {
            su.busy = false;
            if (!r.ok) { su.err = r.error; return; }
            su.oauth = r;
            su.app.auth.run(["oauthpoll", su.blob(), r.device_code], function (p) {
                if (!su.oauth || su.oauth.device_code !== r.device_code) return;
                su.oauth = null;
                if (!p.ok) { su.err = p.error; return; }
                su.pending = p.pending;
                su.signIn();
            });
        });
    }
    function signIn() {
        if (su.busy) return;
        if (su.isOauth && !su.pending.length) { su.msStart(); return; }
        su.busy = true; su.err = ""; su.errStep = "";
        su.app.net.run(["addaccount", su.blob()], function (r) {
            su.busy = false;
            if (!r.ok) {
                su.err = r.error; su.errStep = r.step || "";
                if (r.step === "imap" || r.step === "smtp" || r.step === "servers") su.advanced = true;
                if (su.isOauth && r.step === "password") su.pending = "";
                return;
            }
            sPass.text = ""; su.pending = "";
            su.app.added(r);
        }, su.isOauth ? "" : sPass.text);
    }
    function snapshot() { return { mode: su.mode, step: su.step, provider: su.provider, busy: su.busy, err: su.err, errStep: su.errStep, advanced: su.advanced, found: su.found ? su.found.source : "", imap: sImapHost.text + ":" + sImapPort.text + ":" + su.imapSec, smtp: sSmtpHost.text + ":" + sSmtpPort.text + ":" + su.smtpSec, code: su.oauth ? su.oauth.user_code : "", looking: su.looking }; }
    function fill(name, addr, pw) { sName.text = name; sEmail.text = addr; if (pw !== undefined) sPass.text = pw; }
    function setServers(ih, ip, isec, sh, sp, ssec) { sImapHost.text = ih; sImapPort.text = ip; su.imapSec = isec; sSmtpHost.text = sh; sSmtpPort.text = sp; su.smtpSec = ssec; }
    function setClient(c) { sClient.text = c; }
    function setPass(p) { sPass.text = p; }

    // ── account state ──
    property var acct: null
    property var ids: []                     // identities being edited
    property int colour: 0
    property bool sigAbove: false
    property bool notify: true
    property bool acctAdvanced: false
    property string acctErr: ""
    function load(a) {
        su.acct = a;
        aName.text = a.name || ""; aLabel.text = a.label || ""; aSig.text = a.signature || "";
        su.colour = a.colour || 0; su.sigAbove = !!a.sigAbove; su.notify = a.notify !== false;
        su.ids = JSON.parse(JSON.stringify(a.identities || []));
        aImapHost.text = a.imapHost || ""; aImapPort.text = String(a.imapPort || ""); su.aImapSec = a.imapSec || "ssl";
        aSmtpHost.text = a.smtpHost || ""; aSmtpPort.text = String(a.smtpPort || ""); su.aSmtpSec = a.smtpSec || "ssl";
        aUser.text = a.user || a.email; aPass.text = ""; su.acctErr = ""; su.acctAdvanced = false;
        aClient.text = a.oauth ? (a.oauth.client || "") : "";
    }
    property string aImapSec: "ssl"
    property string aSmtpSec: "ssl"
    function saveAcct() {
        if (!su.acct) return;
        var bad = su.ids.filter(function (i) { return !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(String(i.email || "")); });
        if (bad.length) { su.acctErr = qsTr("“%1” isn't an email address.").arg(bad[0].email || qsTr("(empty)")); return; }
        var o = { name: aName.text.trim(), label: aLabel.text.trim(), signature: aSig.text, colour: su.colour, sigAbove: su.sigAbove, notify: su.notify, identities: su.ids,
                  imapHost: aImapHost.text.trim(), imapPort: Number(aImapPort.text), imapSec: su.aImapSec, smtpHost: aSmtpHost.text.trim(), smtpPort: Number(aSmtpPort.text), smtpSec: su.aSmtpSec, user: aUser.text.trim() };
        if (su.acct.auth === "oauth") o.oauth = Object.assign({}, su.acct.oauth || {}, { client: aClient.text.trim() });
        su.busy = true; su.acctErr = "";
        su.app.net.run(["editaccount", su.acct.id, JSON.stringify(o)], function (r) {
            su.busy = false;
            if (!r.ok) { su.acctErr = r.error; su.acctAdvanced = su.acctAdvanced || r.step === "imap" || r.step === "smtp"; return; }
            aPass.text = "";
            su.app.accountSaved(r.account);
        }, aPass.text);
    }
    function addIdentity() { su.ids = su.ids.concat([{ name: aName.text, email: "", signature: "", replyTo: "" }]); }
    function setId(i, k, v) { var c = su.ids.slice(); c[i] = Object.assign({}, c[i]); c[i][k] = v; su.ids = c; }
    function dropId(i) { var c = su.ids.slice(); c.splice(i, 1); su.ids = c; }

    component Lbl: Text { textFormat: Text.PlainText;
        color: Theme.swaTextSoft
        font.family: Theme.fUi
        font.pixelSize: Theme.tLabel
        renderType: Theme.textCrisp
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }
    component Title: Text { textFormat: Text.PlainText;
        color: Theme.swaTextValue
        font.family: Theme.fUiTitle
        font.pixelSize: Theme.typePx(26)
        font.weight: Theme.swaHeroW(Font.Medium)
        renderType: Theme.textCrisp
        elide: Text.ElideRight
        Layout.fillWidth: true
    }
    component Box: RoseFace {
        id: box
        plain: true; asWell: true; poolA: 0.22
        default property alias inner: boxCol.data
        property color edge: Theme.swaSeamInk
        Layout.fillWidth: true
        Layout.preferredHeight: boxCol.implicitHeight + Theme.s4 * 2
        radius: Theme.r1
        color: Theme.swaSurface
        border.width: Theme.hair
        border.color: box.edge
        ColumnLayout { id: boxCol; anchors.fill: parent; anchors.margins: Theme.s4; spacing: Theme.s2 }
    }
    component SecSeg: AppSeg {
        small: true
        options: [{ value: "ssl", label: "SSL/TLS" }, { value: "starttls", label: "STARTTLS" }, { value: "none", label: qsTr("None") }]
    }

    // ════ SETUP ════
    ColumnLayout {
        visible: su.mode === "setup"
        Layout.fillWidth: true
        spacing: Theme.s3
        // mail-setup-1213 (black look): the first step opens with the family's envelope picture, and its groups get
        // room between them (they sat 6 px apart: title, text, label, field, label, field, note, buttons in one block)
        readonly property int gap: Theme.mxBleed && su.step === "address" ? Theme.s4 : 0
        EmptyArt { id: suArt; visible: Theme.mxBleed && su.step === "address" && suArt.has; name: "mail"; size: 132; Layout.alignment: Qt.AlignHCenter }
        Title { text: su.step === "signin" && su.preset ? qsTr("Sign in to %1").arg(su.preset.name) : su.step === "provider" ? qsTr("Pick your provider") : qsTr("Add a mail account") }
        Lbl {
            visible: su.step === "address"
            text: qsTr("Type your name and address. Nyxus Mail works out the rest and talks to your provider directly — nothing goes through anyone else.")
        }
        Lbl { text: qsTr("Your name (people see this)"); visible: su.step !== "provider"; Layout.topMargin: parent.gap }
        SetField { id: sName; visible: su.step !== "provider"; Layout.fillWidth: true; placeholder: qsTr("Sam Sample"); onAccepted: sEmail.focusField() }
        Lbl { text: qsTr("Email address"); visible: su.step !== "provider"; Layout.topMargin: parent.gap / 2 }
        SetField {
            id: sEmail
            visible: su.step !== "provider"
            Layout.fillWidth: true
            invalid: su.errStep === "email"
            placeholder: "name@icloud.com"
            onEdited: function (t) { if (!su.userEdited) sUser.text = t; if (su.step === "signin" && su.found && su.found.source !== "preset") { su.step = "address"; su.found = null; } }
            onAccepted: if (su.step === "address") su.next(); else if (!su.isOauth) sPass.focusField()
        }
        // the honest line about what is looked up
        RowLayout {
            visible: su.step === "address"
            Layout.fillWidth: true
            Layout.topMargin: parent.gap / 2
            spacing: Theme.s2
            NyxIcon { name: "shield"; size: 14; color: Theme.swaAccInk; Layout.alignment: Qt.AlignTop }
            Lbl { color: Theme.swaTextLabel; text: qsTr("For iCloud, Gmail, Outlook, Yahoo, AOL, Fastmail and Proton nothing is looked up. For any other address Mail asks about that address's domain only: its DNS mail records, Mozilla's public list of providers and the domain's own setup file.") }
        }
        RowLayout {
            visible: su.step === "address"
            Layout.fillWidth: true
            Layout.topMargin: parent.gap
            spacing: Theme.s2
            AppGhost { visible: su.app.accounts.length > 0; mark: qsTr("Cancel"); onTapped: su.app.closeSheet() }
            AppGhost { mark: qsTr("Pick the provider myself"); onTapped: { su.step = "provider"; su.err = ""; } }
            Item { Layout.fillWidth: true }
            Text { textFormat: Text.PlainText; visible: su.busy; text: su.looking; color: Theme.swaAccInk; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp; elide: Text.ElideRight; Layout.maximumWidth: 260 }
            SetButton { text: su.busy ? qsTr("Looking…") : qsTr("Continue"); primary: true; enabled: !su.busy; onClicked: su.next() }
        }
        // provider grid
        GridLayout {
            visible: su.step === "provider"
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Theme.s2
            rowSpacing: Theme.s2
            Repeater {
                model: su.app.presets
                delegate: AppRow {
                    id: pr
                    required property var modelData
                    Layout.fillWidth: true
                    icon: "mail"
                    title: pr.modelData.name
                    sub: pr.modelData.domains.length ? pr.modelData.domains.slice(0, 3).join(", ") : qsTr("Any IMAP provider — type the servers")
                    onTapped: { su.found = null; su.usePreset(pr.modelData.id); }
                }
            }
        }
        RowLayout {
            visible: su.step === "provider"
            Layout.fillWidth: true
            AppGhost { icon: "prev"; mark: qsTr("Back"); onTapped: su.step = "address" }
            Item { Layout.fillWidth: true }
        }

        // sign in
        ColumnLayout {
            visible: su.step === "signin"
            Layout.fillWidth: true
            spacing: Theme.s2
            Lbl {
                visible: !!su.found && su.found.source !== "preset"
                color: Theme.swaTextLabel
                text: !su.found ? "" : su.found.source === "mx" ? qsTr("%1's mail is run by %2 (found in its DNS mail records).").arg(su.found.domain).arg(su.preset ? su.preset.name : "")
                    : su.found.source === "ispdb" ? qsTr("Found %1's servers in Mozilla's public provider list.").arg(su.found.domain)
                    : su.found.source === "autoconfig" ? qsTr("Found %1's servers in its own setup file.").arg(su.found.domain)
                    : su.found.source === "srv" ? qsTr("Found %1's servers in its DNS records.").arg(su.found.domain)
                    : su.found.offline ? qsTr("There is no internet connection to look up %1, so these are the usual names. Check them with your provider if signing in fails.").arg(su.found.domain)
                    : qsTr("Nothing was published for %1, so these are the usual names. Check them with your provider if signing in fails.").arg(su.found.domain)
            }
            Box {
                visible: !!su.preset && su.preset.help.length > 0
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    NyxIcon { name: su.isOauth ? "globe" : "key"; size: 16; color: Theme.swaAccInk; Layout.alignment: Qt.AlignTop }
                    Text { textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.WordWrap; text: su.preset ? su.preset.help : ""; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; lineHeight: 1.15; renderType: Theme.textCrisp }
                }
                RowLayout {
                    visible: !!su.preset && su.preset.url.length > 0
                    Layout.fillWidth: true
                    AppGhost { icon: "globe"; mark: su.isOauth ? qsTr("Open the app registration page") : qsTr("Open that page in the browser"); onTapped: su.app.openWeb(su.preset.url) }
                    Text { textFormat: Text.PlainText; renderType: Theme.textCrisp; Layout.fillWidth: true; text: su.preset ? su.preset.url.replace(/^https:\/\//, "").split("/")[0] : ""; color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; elide: Text.ElideRight }
                }
            }
            Lbl { visible: !su.isOauth; text: su.preset ? su.preset.secret : qsTr("Password") }
            SetField {
                id: sPass
                visible: !su.isOauth
                Layout.fillWidth: true
                invalid: su.errStep === "password"
                placeholder: su.provider === "icloud" ? "xxxx-xxxx-xxxx-xxxx" : qsTr("Paste it here")
                Component.onCompleted: sPass.inputItem.echoMode = TextInput.Password
                onAccepted: su.signIn()
            }
            // Microsoft: the code to type on microsoft.com/link
            Box {
                visible: !!su.oauth
                edge: Theme.swaLitLook[4]
                Lbl { color: Theme.swaTextValue; text: qsTr("Open %1 in the browser, type this code and approve Nyxus Mail. This box finishes by itself.").arg(su.oauth ? su.oauth.verification_uri : "") }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    Text { textFormat: Text.PlainText; text: su.oauth ? su.oauth.user_code : ""; color: Theme.swaAccInk; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: 28; font.letterSpacing: 2; renderType: Theme.textCrisp }
                    AppGhost { icon: "clip"; mark: qsTr("Copy code"); onTapped: { su.app.copyText(su.oauth.user_code); su.app.say(qsTr("Code copied")); } }
                    AppGhost { icon: "globe"; mark: qsTr("Open the page"); onTapped: su.app.openWeb(su.oauth.verification_uri) }
                    Item { Layout.fillWidth: true }
                    AppGhost { mark: qsTr("Cancel"); onTapped: { su.oauth = null; su.app.auth.cancel(); } }
                }
            }
            Lbl {
                visible: !su.isOauth
                color: Theme.swaTextLabel
                text: su.app.keyring ? qsTr("The password goes into the system keyring, never into a settings file or a log.") : qsTr("There is no system keyring here, so the password is kept in a private file only your user can read — never in a settings file or a log.")
            }
            AppGhost { mark: su.advanced ? qsTr("Hide server settings") : qsTr("Server settings…"); onTapped: su.advanced = !su.advanced }
            GridLayout {
                visible: su.advanced
                Layout.fillWidth: true
                columns: 4
                columnSpacing: Theme.s2
                rowSpacing: Theme.s2
                Lbl { Layout.fillWidth: false; text: qsTr("Incoming (IMAP)") }
                SetField { id: sImapHost; Layout.fillWidth: true; invalid: su.errStep === "imap" || su.errStep === "servers"; placeholder: "imap.example.com" }
                SetField { id: sImapPort; numeric: true; Layout.preferredWidth: 72 }
                SecSeg { value: su.imapSec; onSelected: function (v) { su.imapSec = v; } }
                Lbl { Layout.fillWidth: false; text: qsTr("Outgoing (SMTP)") }
                SetField { id: sSmtpHost; Layout.fillWidth: true; invalid: su.errStep === "smtp" || su.errStep === "servers"; placeholder: "smtp.example.com" }
                SetField { id: sSmtpPort; numeric: true; Layout.preferredWidth: 72 }
                SecSeg { value: su.smtpSec; onSelected: function (v) { su.smtpSec = v; } }
                Lbl { Layout.fillWidth: false; text: qsTr("User name") }
                SetField { id: sUser; Layout.columnSpan: 3; Layout.fillWidth: true; onEdited: su.userEdited = true }
                Lbl { Layout.fillWidth: false; visible: su.isOauth; text: qsTr("Microsoft app ID") }
                SetField { id: sClient; visible: su.isOauth; Layout.columnSpan: 3; Layout.fillWidth: true; invalid: su.errStep === "client"; numeric: true; placeholder: "00000000-0000-0000-0000-000000000000" }
            }
            Lbl { visible: su.advanced && (su.imapSec === "none" || su.smtpSec === "none"); color: Theme.swaWarnMi; text: qsTr("“None” sends your password and mail unencrypted. Only use it for a server on this computer (like Proton Mail Bridge).") }
            Box {
                visible: su.err.length > 0
                edge: Theme.swaWarnMi
                RowLayout {
                    Layout.fillWidth: true
                    NyxIcon { name: "warn"; size: 16; color: Theme.swaWarnMi; Layout.alignment: Qt.AlignTop }
                    Text { textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.WordWrap; text: su.err; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                AppGhost { icon: "prev"; mark: qsTr("Back"); onTapped: { su.step = "address"; su.err = ""; su.oauth = null; } }
                Item { Layout.fillWidth: true }
                Text { textFormat: Text.PlainText; visible: su.busy; text: qsTr("Checking both servers…"); color: Theme.swaAccInk; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                SetButton {
                    primary: true
                    enabled: !su.busy && !su.oauth
                    text: su.busy ? qsTr("Signing in…") : su.isOauth && !su.pending.length ? qsTr("Sign in with Microsoft") : qsTr("Sign in")
                    onClicked: su.signIn()
                }
            }
        }
        Box {
            visible: su.err.length > 0 && su.step !== "signin"
            edge: Theme.swaWarnMi
            Text { textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.WordWrap; text: su.err; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
        }
    }

    // ════ ACCOUNT ════
    ColumnLayout {
        visible: su.mode === "account" && !!su.acct
        Layout.fillWidth: true
        spacing: Theme.s3
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            Rectangle { width: 14; height: 14; radius: 7; color: su.app.toneAt(su.colour) }
            Title { text: su.acct ? (aLabel.text.length ? aLabel.text : su.acct.email) : "" }
        }
        Lbl { color: Theme.swaTextLabel; text: su.acct ? qsTr("%1 · incoming %2 · outgoing %3 · %4").arg(su.acct.email).arg(su.acct.imapHost).arg(su.acct.smtpHost).arg(su.acct.auth === "oauth" ? qsTr("Microsoft sign-in") : su.acct.secretIn === "keyring" ? qsTr("password in the system keyring") : qsTr("password in a private file")) : "" }
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Theme.s3
            rowSpacing: Theme.s2
            Lbl { Layout.fillWidth: false; Layout.preferredWidth: 130; text: qsTr("Your name") }
            SetField { id: aName; Layout.fillWidth: true }
            Lbl { Layout.fillWidth: false; Layout.preferredWidth: 130; text: qsTr("Label in the list") }
            SetField { id: aLabel; Layout.fillWidth: true; placeholder: qsTr("e.g. Personal, Work (the address when empty)") }
            Lbl { Layout.fillWidth: false; Layout.preferredWidth: 130; text: qsTr("Colour") }
            Row {
                spacing: Theme.s2
                Repeater {
                    model: 8
                    delegate: Rectangle { property color swaInk: Theme.swaFill(su.app.toneAt(sw.index), sw.index === su.colour ? Theme.gSwatchOn : Theme.gSwatch); SwaPool {}
                        id: sw
                        required property int index
                        width: 26; height: 26; radius: 13
                        color: Theme.mxBleed ? "transparent" : Theme.soften(su.app.toneAt(sw.index), sw.index === su.colour ? Theme.gSwatchOn : Theme.gSwatch)
                        border.width: sw.index === su.colour ? 2 : Theme.hair
                        border.color: Theme.mxBleed ? "transparent" : sw.index === su.colour ? Theme.swaTextValue : swHov.hovered ? Theme.swaLitLook[4] : Theme.swaSeamInk
                        HoverHandler { id: swHov }
                        TapHandler { onTapped: su.colour = sw.index }
                    }
                }
            }
            Lbl { Layout.fillWidth: false; Layout.preferredWidth: 130; text: qsTr("New mail") }
            AppSeg { small: true; options: [{ value: true, label: qsTr("Notify me") }, { value: false, label: qsTr("Quiet for this account") }]; value: su.notify; onSelected: function (v) { su.notify = v; } }
        }
        Lbl { text: qsTr("Signature") }
        RoseFace {
            plain: true; asField: true; roseRadius: Theme.rPlate; edgeInk: aSig.activeFocus ? Theme.swaRingInk : "transparent"
            Layout.fillWidth: true
            Layout.preferredHeight: 96
            radius: Theme.r1
            color: Theme.swaSurface
            border.width: Theme.hair
            border.color: aSig.activeFocus ? Theme.swaLitLook[4] : Theme.swaSeamInk
            TextEdit { id: aSig; renderType: Theme.textCrisp; anchors.fill: parent; anchors.margins: Theme.s3; wrapMode: TextEdit.Wrap; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; selectByMouse: true; selectionColor: Theme.soften(Theme.swaAccFill, 0.35) }
        }
        AppSeg { small: true; options: [{ value: false, label: qsTr("Signature under the quoted text") }, { value: true, label: qsTr("Above the quoted text") }]; value: su.sigAbove; onSelected: function (v) { su.sigAbove = v; } }

        // other From addresses
        RowLayout {
            Layout.fillWidth: true
            AppCap { label: qsTr("Other addresses you send from") }
            Item { Layout.fillWidth: true }
            AppGhost { icon: "plus"; mark: qsTr("Add an address"); onTapped: su.addIdentity() }
        }
        Lbl { visible: !su.ids.length; color: Theme.swaTextLabel; text: qsTr("Aliases (like hide-my-email or a second domain) can be chosen in From when you write. A reply goes out from the address it was sent to.") }
        Repeater {
            model: su.ids
            delegate: RoseFace {
                plain: true; asWell: true; roseRadius: Theme.rPlate
                id: idr
                required property var modelData
                required property int index
                Layout.fillWidth: true
                Layout.preferredHeight: idCol.implicitHeight + Theme.s3 * 2
                radius: Theme.r1
                color: Theme.swaSurface
                border.width: Theme.hair
                border.color: Theme.swaSeamInk
                GridLayout {
                    id: idCol
                    anchors.fill: parent
                    anchors.margins: Theme.s3
                    columns: 4
                    columnSpacing: Theme.s2
                    rowSpacing: Theme.s2
                    Lbl { Layout.fillWidth: false; text: qsTr("Name") }
                    SetField { Layout.fillWidth: true; text: idr.modelData.name || ""; onEdited: function (t) { su.setId(idr.index, "name", t); } }
                    Lbl { Layout.fillWidth: false; text: qsTr("Address") }
                    SetField { Layout.fillWidth: true; text: idr.modelData.email || ""; placeholder: "alias@example.com"; onEdited: function (t) { su.setId(idr.index, "email", t.trim()); } }
                    Lbl { Layout.fillWidth: false; text: qsTr("Reply-To") }
                    SetField { Layout.fillWidth: true; text: idr.modelData.replyTo || ""; placeholder: qsTr("(optional)"); onEdited: function (t) { su.setId(idr.index, "replyTo", t.trim()); } }
                    Lbl { Layout.fillWidth: false; text: qsTr("Signature") }
                    RowLayout {
                        Layout.fillWidth: true
                        SetField { Layout.fillWidth: true; text: idr.modelData.signature || ""; placeholder: qsTr("(the account's)"); onEdited: function (t) { su.setId(idr.index, "signature", t); } }
                        AppGhost { icon: "trash"; tip: qsTr("Remove this address"); onTapped: su.dropId(idr.index) }
                    }
                }
            }
        }

        AppGhost { mark: su.acctAdvanced ? qsTr("Hide server settings") : (su.acct && su.acct.auth === "oauth" ? qsTr("Servers and Microsoft sign-in…") : qsTr("Servers and password…")); onTapped: su.acctAdvanced = !su.acctAdvanced }
        GridLayout {
            visible: su.acctAdvanced
            Layout.fillWidth: true
            columns: 4
            columnSpacing: Theme.s2
            rowSpacing: Theme.s2
            Lbl { Layout.fillWidth: false; text: qsTr("Incoming (IMAP)") }
            SetField { id: aImapHost; Layout.fillWidth: true }
            SetField { id: aImapPort; numeric: true; Layout.preferredWidth: 72 }
            SecSeg { value: su.aImapSec; onSelected: function (v) { su.aImapSec = v; } }
            Lbl { Layout.fillWidth: false; text: qsTr("Outgoing (SMTP)") }
            SetField { id: aSmtpHost; Layout.fillWidth: true }
            SetField { id: aSmtpPort; numeric: true; Layout.preferredWidth: 72 }
            SecSeg { value: su.aSmtpSec; onSelected: function (v) { su.aSmtpSec = v; } }
            Lbl { Layout.fillWidth: false; text: qsTr("User name") }
            SetField { id: aUser; Layout.columnSpan: 3; Layout.fillWidth: true }
            Lbl { Layout.fillWidth: false; visible: !!su.acct && su.acct.auth !== "oauth"; text: qsTr("New password") }
            SetField { id: aPass; visible: !!su.acct && su.acct.auth !== "oauth"; Layout.columnSpan: 3; Layout.fillWidth: true; placeholder: qsTr("Leave empty to keep the saved one"); Component.onCompleted: aPass.inputItem.echoMode = TextInput.Password }
            Lbl { Layout.fillWidth: false; visible: !!su.acct && su.acct.auth === "oauth"; text: qsTr("Microsoft app ID") }
            SetField { id: aClient; visible: !!su.acct && su.acct.auth === "oauth"; Layout.columnSpan: 3; Layout.fillWidth: true; numeric: true }
        }
        Box {
            visible: su.acctErr.length > 0
            edge: Theme.swaWarnMi
            Text { textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.WordWrap; text: su.acctErr; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s2
            AppGhost { icon: "trash"; mark: qsTr("Remove account"); onTapped: su.app.removeAccount(su.acct) }
            AppGhost { icon: "up"; tip: qsTr("Move up in the list"); visible: su.app.accounts.length > 1; onTapped: su.app.moveAccount(su.acct.id, -1) }
            AppGhost { icon: "down"; tip: qsTr("Move down in the list"); visible: su.app.accounts.length > 1; onTapped: su.app.moveAccount(su.acct.id, 1) }
            Item { Layout.fillWidth: true }
            Text { textFormat: Text.PlainText; visible: su.busy; text: qsTr("Checking…"); color: Theme.swaAccInk; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
            AppGhost { mark: qsTr("Cancel"); onTapped: su.app.closeSheet() }
            SetButton { text: qsTr("Save"); primary: true; enabled: !su.busy; onClicked: su.saveAcct() }
        }
    }
}
