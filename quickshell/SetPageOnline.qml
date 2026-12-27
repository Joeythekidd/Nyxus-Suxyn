pragma ComponentBehavior: Bound
// Settings > Accounts > Online accounts (audit N1).
// A CalDAV account (Nextcloud, Radicale, Baikal, Fastmail, an iCloud app password ...): server, user name,
// password. The password goes to the secret service and nowhere else. The calendars the person ticks become
// subscribed calendars in Calendar (read-only, refreshed on a timer, kept offline). Plain sign-in only: no
// cloud-provider sign-in is offered, so there is nothing here that cannot work. Engine: nyxus_accounts.py.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "AccountPresets.js" as AccountPresets

SetPage {
    id: page
    property var entry: null

    title: qsTr("Online accounts")
    blurb: qsTr("Sign in to a calendar server so its calendars appear in Calendar. Passwords are kept in the system keyring, never in a file.")

    readonly property string py: Quickshell.shellPath("nyxus_accounts.py")
    property var accounts: []
    // T-0242: an unanswered list and a dead reader both wore "No online accounts" (audit row)
    property bool acctRead: false
    property bool acctFail: false
    property string server: ""
    property string user: ""
    property string password: ""
    property string label: ""
    property var found: []                 // [{url, name, colour, on}]
    property string note: ""
    property bool noteBad: false
    property bool busy: false
    property string pendingRemove: ""

    property string presetHint: ""
    readonly property string serverWarn: AccountPresets.unavailable(page.server)
    function usePreset(id) {
        var p = AccountPresets.find(id);
        if (!p) return;
        srvField.text = p.server; page.server = p.server; page.found = [];
        page.presetHint = p.hint;
        usrField.focusField();
    }
    function reload() { listProc.running = false; listProc.running = true; }
    Component.onCompleted: reload()
    // T-0242 fault 20: the failed face promises "Opening the page again tries once more",
    // but the page never asked again — the Settings window shown again re-reads the list.
    onReshown: page.reload()

    function run(args, payload, cb) {
        if (runProc.running) return;
        runProc.cb = cb;
        runProc.payload = payload || "";
        runProc.command = ["python3", page.py].concat(args);
        page.busy = true;
        runProc.running = true;
    }
    function say(t, bad) { page.note = t; page.noteBad = !!bad; }
    function creds() { return { server: page.server.trim(), user: page.user.trim(), password: page.password, name: page.label.trim() }; }
    function findCalendars() {
        if (page.serverWarn !== "") { page.say(page.serverWarn, true); return; }
        var c = page.creds();
        if (!c.server || !c.user || !c.password) { page.say(qsTr("Fill in the server, user name and password."), true); return; }
        page.say(qsTr("Signing in…"), false);
        page.run(["discover"], JSON.stringify(c), function (j) {
            if (j && j.ok) {
                page.found = j.calendars.map(function (x) { return { url: x.url, name: x.name, colour: x.colour, writable: x.writable !== false, on: true }; });
                page.say(j.calendars.length === 1 ? qsTr("Found 1 calendar.") : qsTr("Found %1 calendars.").arg(j.calendars.length), false);
            } else { page.found = []; page.say((j && j.error) || qsTr("Could not sign in."), true); }
        });
    }
    function toggleFound(i) {
        var f = page.found.slice(); f[i] = Object.assign({}, f[i], { on: !f[i].on }); page.found = f;
    }
    function addAccount() {
        if (page.serverWarn !== "") { page.say(page.serverWarn, true); return; }
        var c = page.creds();
        c.calendars = page.found.filter(function (x) { return x.on; }).map(function (x) { return { url: x.url, name: x.name, colour: x.colour, writable: x.writable }; });
        if (!c.calendars.length) { page.say(qsTr("Tick at least one calendar."), true); return; }
        page.say(qsTr("Adding…"), false);
        page.run(["add"], JSON.stringify(c), function (j) {
            if (j && j.ok) {
                page.password = ""; page.server = ""; page.user = ""; page.label = ""; page.found = [];
                srvField.text = ""; usrField.text = ""; pwField.text = ""; lblField.text = "";
                page.say(j.added === 1 ? qsTr("Added. Its calendar is now in Calendar.") : qsTr("Added. Its %1 calendars are now in Calendar.").arg(j.added), false);
                page.reload();
            } else page.say((j && j.error) || qsTr("Could not add the account."), true);
        });
    }
    function removeAccount(id) {
        page.run(["remove", id], "", function (j) {
            page.pendingRemove = "";
            if (j && j.ok) { page.say(qsTr("Account removed. Its calendars left Calendar; your own events were not touched."), false); page.reload(); }
            else page.say((j && j.error) || qsTr("Could not remove the account."), true);
        });
    }

    Process {
        id: listProc
        command: ["python3", page.py, "list"]
        // T-0242 fault 20: whether this run delivered a readable list; exit 0 with no
        // output must not leave "Reading the accounts…" standing for ever
        property bool answered: false
        onStarted: listProc.answered = false
        onExited: function (code) { if (code !== 0 || !listProc.answered) { page.acctFail = true; page.acctRead = false; } }
        stdout: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() === "") return;       // the exit handler speaks for a dead lister
                try {
                    var j = JSON.parse(String(this.text));
                    // fault 20: nyxus_accounts.py answers ok:false (exit 0) when it cannot read —
                    // that is a failed read, never "No online accounts"
                    if (!j || j.ok === false || j.accounts === undefined) { page.acctFail = true; page.acctRead = false; }
                    else { page.accounts = j.accounts || []; page.acctRead = true; page.acctFail = false; }
                } catch (e) { page.acctFail = true; page.acctRead = false; }
                listProc.answered = page.acctRead;
            }
        }
    }
    Process {
        id: runProc
        property var cb: null
        property string payload: ""
        stdinEnabled: true
        onStarted: { if (runProc.payload.length) write(runProc.payload); stdinEnabled = false; }
        stdout: StdioCollector {
            onStreamFinished: {
                page.busy = false;
                var j = null;
                try { j = JSON.parse(String(this.text).trim().split("\n").pop()); } catch (e) { }
                var f = runProc.cb; runProc.cb = null;
                if (f) f(j);
                runProc.stdinEnabled = true;
            }
        }
    }

    ownStage: true
    // the colour a calendar's server gives it ("#RRGGBB", with or without a fourth pair), or "" when it gives none
    function calHue(cals, i) {
        const c = cals && cals[i] ? String(cals[i].colour || "") : "";
        return /^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/.test(c) ? c.substring(0, 7) : "";
    }

    // ══ THE LINES IN (T-0144): what the page opens on ════════════════════════════════════════════
    // Each account signed in here is a plate on the left: its name, and one point for every calendar it brings. A
    // line runs from each plate to Calendar on the right, where they are shown together; under it the keyring, where
    // the passwords are and nowhere else. It is the list this page already reads. No account: one outline plate and
    // an unlit line, and the way to add one. A server's address and a user name are not printed on the stage (they
    // are on the account's own row below).
    readonly property int calendarCount: page.accounts.reduce(function (n, a) { return n + (a.calendars ? a.calendars.length : 0); }, 0)
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Online accounts")
            tone: page.acctFail ? "bad" : page.accounts.length > 0 ? "ok" : "dim"
            SetHero.Words {
                tone: stage.tone
                title: page.acctFail ? qsTr("The accounts could not be read")
                       : !page.acctRead ? qsTr("Reading the accounts…")
                       : page.accounts.length === 0 ? qsTr("No online accounts") : page.accounts.length === 1 ? String(page.accounts[0].name) : qsTr("%1 online accounts").arg(page.accounts.length)
                sub: page.acctFail ? qsTr("Opening the page again tries once more")
                     : !page.acctRead ? qsTr("One moment")
                     : page.accounts.length === 0 ? qsTr("Add one and its calendars appear in Calendar and in the clock's month") : qsTr("Their calendars show in Calendar and in the clock's month")
            }
            RowLayout {
                id: lines
                Layout.fillWidth: true
                spacing: 0
                readonly property var shownAccounts: page.accounts.slice(0, 3)
                // the accounts
                Column {
                    id: plates
                    Layout.preferredWidth: Math.round(lines.width * 0.46)
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s4
                    Repeater {
                        model: lines.shownAccounts
                        delegate: SetHero.Plate {
                            id: acct
                            required property var modelData
                            readonly property int cals: acct.modelData.calendars ? acct.modelData.calendars.length : 0
                            width: plates.width
                            height: Theme.s12
                            lift: 1
                            lit: stage.lit
                            Accessible.role: Accessible.StaticText
                            Accessible.name: String(acct.modelData.name) + ", " + (acct.cals === 1 ? qsTr("1 calendar") : qsTr("%1 calendars").arg(acct.cals))
                            // an account carries the colour of its first calendar, as its server gives it; with none given, the white light
                            SetHero.Own { id: acctHue; given: page.calHue(acct.modelData.calendars, 0) }
                            SetHero.Light {
                                visible: acctHue.known
                                x: -Theme.s6; anchors.verticalCenter: parent.verticalCenter
                                width: Theme.s12 * 2; height: Theme.s12 + Theme.s8
                                tone: acctHue.tint
                            }
                            NyxIcon { x: Theme.s5; anchors.verticalCenter: parent.verticalCenter; name: "cloud"; size: Theme.s6; color: acctHue.known ? acctHue.tint : Theme.swLabel }
                            Text {
                                x: Theme.s5 + Theme.s6 + Theme.s4
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - x - acctDots.width - 2 * Theme.s5
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText          // an account's name is an outside string
                                text: String(acct.modelData.name)
                                color: Theme.swText
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                font.weight: Theme.wStrong
                                elide: Text.ElideRight
                            }
                            Row {
                                id: acctDots
                                anchors.right: parent.right; anchors.rightMargin: Theme.s5
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.s2
                                Repeater {
                                    model: Math.min(8, acct.cals)
                                    // one point a calendar, each in that calendar's own colour
                                    delegate: Rectangle {
                                        id: calDot
                                        required property int index
                                        width: Theme.s4; height: Theme.s4; radius: Theme.s2
                                        color: calHueOf.tint
                                        SetHero.Own { id: calHueOf; given: page.calHue(acct.modelData.calendars, calDot.index); rest: Theme.swaOkMi }
                                    }
                                }
                            }
                        }
                    }
                    SetHero.Plate {
                        visible: page.accounts.length === 0
                        width: plates.width
                        height: Theme.s12
                        hollow: true
                        NyxIcon { anchors.centerIn: parent; name: "plus"; size: Theme.s6; color: Theme.swHint }
                    }
                    SetHero.Tag { visible: page.accounts.length > 3; text: "+" + (page.accounts.length - 3) }
                }
                // the line in
                Item {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    implicitHeight: Theme.s5
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; x: Theme.s3; width: parent.width - 2 * Theme.s3; height: 1; color: Theme.soften(page.accounts.length > 0 ? Theme.swaOkMi : Theme.swaPlumLit, page.accounts.length > 0 ? 0.8 : 0.3) }
                    Rectangle {
                        visible: page.accounts.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right; anchors.rightMargin: Theme.s2
                        width: Theme.s3; height: Theme.s3; radius: Theme.s2
                        color: Theme.swaOkMi
                    }
                }
                // where they arrive, and where the passwords are
                Column {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s4
                    SetHero.Plate {
                        width: Math.max(calIn.implicitWidth, keyIn.implicitWidth) + 2 * Theme.s6
                        height: Theme.s12
                        lift: 2
                        hollow: page.accounts.length === 0
                        Row {
                            id: calIn
                            anchors.centerIn: parent
                            spacing: Theme.s4
                            NyxIcon { anchors.verticalCenter: parent.verticalCenter; name: "cal"; size: Theme.s6; color: (page.accounts.length > 0 ? Theme.swText : Theme.swHint) }
                            SetHero.Figure { anchors.verticalCenter: parent.verticalCenter; px: Theme.tTitle; value: page.accounts.length > 0 ? String(page.calendarCount) : "" }
                            SetHero.Tag { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Calendars"); ink: Theme.swLabel }
                        }
                    }
                    Row {
                        id: keyIn
                        spacing: Theme.s3
                        NyxIcon { anchors.verticalCenter: parent.verticalCenter; name: "lock"; size: Theme.s5; color: Theme.swLabel }
                        SetHero.Tag { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Passwords") + " · " + qsTr("Keyring"); ink: Theme.swLabel }
                    }
                }
            }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s3
                SetHero.Pill { visible: page.accounts.length > 0; label: qsTr("Accounts"); value: String(page.accounts.length); go: function () { page.reveal(accountsCard); } }
                SetHero.Pill { value: qsTr("Add a calendar account"); go: function () { page.reveal(addCard); } }
                SetHero.Pill { label: qsTr("Passwords"); value: qsTr("never in a settings file") }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Online accounts")
        icon: "globe"
        status: !page.acctRead ? (page.acctFail ? qsTr("Not read") : qsTr("Reading")) : page.accounts.length === 0 ? qsTr("None") : (page.accounts.length === 1 ? qsTr("1 account") : qsTr("%1 accounts").arg(page.accounts.length))
        level: -1
        readouts: [
            { label: qsTr("Accounts"), value: !page.acctRead ? (page.acctFail ? qsTr("Not read") : "…") : String(page.accounts.length) },
            { label: qsTr("Calendars"), value: !page.acctRead ? (page.acctFail ? qsTr("Not read") : "…") : String(page.accounts.reduce(function (n, a) { return n + (a.calendars ? a.calendars.length : 0); }, 0)) },
            { label: qsTr("Password kept in"), value: qsTr("Keyring") }
        ]
    }

    SetCard {
        id: accountsCard
        heading: qsTr("Your accounts")
        tone: page.tone
        visible: page.accounts.length > 0
        // the stale list stays visible, said as old, while the newest read failed (T-0242)
        note: page.acctFail ? qsTr("From the last good read · the list could not be re-read just now") : ""
        Repeater {
            model: page.accounts
            SetRow {
                id: arow
                required property var modelData
                icon: "cal"
                title: arow.modelData.name
                sub: arow.modelData.user + "  ·  " + arow.modelData.server + "  ·  "
                     + (arow.modelData.calendars.length === 1 ? qsTr("1 calendar") : qsTr("%1 calendars").arg(arow.modelData.calendars.length))
                SetButton {
                    text: qsTr("Remove")
                    danger: true
                    tone: page.tone
                    busy: page.busy && page.pendingRemove === arow.modelData.id
                    onClicked: { page.pendingRemove = arow.modelData.id; page.removeAccount(arow.modelData.id); }
                }
            }
        }
    }

    SetCard {
        id: addCard
        heading: qsTr("Add a calendar account")
        tone: page.tone
        note: qsTr("CalDAV: Nextcloud, Radicale, Baikal, iCloud, Fastmail, or any server that gives you a calendar address. Use an app password where the service offers one. Google and Microsoft sign-ins are not offered: that keeps every account here a plain password you control.")
        SetRow {
            icon: "cloud"
            title: qsTr("Quick fill")
            sub: page.presetHint !== "" ? page.presetHint : qsTr("Fill in the server for a common service")
            Row {
                spacing: Theme.s3
                Repeater {
                    model: AccountPresets.presets()
                    SetButton {
                        id: pb
                        required property var modelData
                        text: pb.modelData.name
                        small: true
                        onClicked: page.usePreset(pb.modelData.id)
                    }
                }
            }
        }
        SetRow {
            icon: "globe"
            title: qsTr("Server")
            sub: page.serverWarn !== "" ? page.serverWarn : Theme.mxBleed ? qsTr("Its address, or the full https link") : qsTr("The address, like cloud.example.com or https://dav.example.com/")
            SetField { id: srvField; width: 280; implicitWidth: 280; placeholder: "cloud.example.com"; invalid: page.serverWarn !== ""
                       onEdited: function (t) { page.server = t; page.found = []; } onAccepted: usrField.focusField() }
        }
        SetRow {
            icon: "user"
            title: qsTr("User name")
            SetField { id: usrField; width: 280; implicitWidth: 280; placeholder: qsTr("you")
                       onEdited: function (t) { page.user = t; page.found = []; } onAccepted: pwField.focusField() }
        }
        SetRow {
            icon: "lock"
            title: qsTr("Password")
            sub: qsTr("Stored in the keyring, never written to a file")
            SetField { id: pwField; width: 280; implicitWidth: 280
                       Component.onCompleted: inputItem.echoMode = TextInput.Password
                       onEdited: function (t) { page.password = t; page.found = []; } onAccepted: page.findCalendars() }
        }
        SetRow {
            icon: "pen"
            title: qsTr("Name")
            sub: qsTr("Optional: how this account is listed")
            SetField { id: lblField; width: 280; implicitWidth: 280; placeholder: qsTr("Home server")
                       onEdited: function (t) { page.label = t; } }
        }
        SetRow {
            icon: "search"
            title: qsTr("Find calendars")
            sub: page.note.length ? page.note : qsTr("Signs in and lists the calendars on the server")
            SetButton {
                text: qsTr("Find calendars")
                primary: true
                tone: page.tone
                busy: page.busy
                busyText: qsTr("Signing in…")
                onClicked: page.findCalendars()
            }
        }
    }

    SetCard {
        heading: qsTr("Calendars to add")
        tone: page.tone
        visible: page.found.length > 0
        Repeater {
            model: page.found
            SetRow {
                id: frow
                required property var modelData
                required property int index
                icon: "cal"
                title: frow.modelData.name
                sub: (frow.modelData.writable ? "" : qsTr("Read-only (shared with you)") + " · ") + frow.modelData.url
                SetSwitch { checked: frow.modelData.on; onToggled: page.toggleFound(frow.index) }
            }
        }
        SetRow {
            icon: "plus"
            title: qsTr("Add the ticked calendars")
            sub: qsTr("They appear in Calendar and stay in sync every 15 minutes; what you change there goes back to the server")
            SetButton { text: qsTr("Add account"); primary: true; tone: page.tone; busy: page.busy; onClicked: page.addAccount() }
        }
    }
}
