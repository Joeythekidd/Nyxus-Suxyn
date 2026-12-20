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
        stdout: StdioCollector {
            onStreamFinished: { try { page.accounts = JSON.parse(String(this.text)).accounts || []; } catch (e) { page.accounts = []; } }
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

    SetInstGeneric {
        label: qsTr("Online accounts")
        icon: "globe"
        status: page.accounts.length === 0 ? qsTr("None") : (page.accounts.length === 1 ? qsTr("1 account") : qsTr("%1 accounts").arg(page.accounts.length))
        level: -1
        readouts: [
            { label: qsTr("Accounts"), value: String(page.accounts.length) },
            { label: qsTr("Calendars"), value: String(page.accounts.reduce(function (n, a) { return n + (a.calendars ? a.calendars.length : 0); }, 0)) },
            { label: qsTr("Password kept in"), value: qsTr("Keyring") }
        ]
        art: "cloud"; artState: ({ on: page.accounts.length > 0, n: page.accounts.length })
        heroTitle: page.accounts.length === 0 ? qsTr("No online accounts") : page.accounts.length === 1 ? String(page.accounts[0].name) : qsTr("%1 online accounts").arg(page.accounts.length)
        heroSub: page.accounts.length === 0 ? qsTr("Add one and its calendars appear in Calendar and in the clock's month") : qsTr("Their calendars show in Calendar and in the clock's month")
        heroReads: [
            { label: qsTr("Accounts"), value: String(page.accounts.length), note: page.accounts.length === 0 ? qsTr("nothing signed in") : page.accounts.map(function (a) { return a.name; }).slice(0, 2).join(", ") },
            { label: qsTr("Calendars"), value: String(page.accounts.reduce(function (n, a) { return n + (a.calendars ? a.calendars.length : 0); }, 0)), note: qsTr("shown together") },
            { label: qsTr("Passwords"), value: qsTr("Keyring"), note: qsTr("never in a settings file") } ]
    }

    SetCard {
        heading: qsTr("Your accounts")
        tone: page.tone
        visible: page.accounts.length > 0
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
