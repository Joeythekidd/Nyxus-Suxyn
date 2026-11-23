pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Accounts ▸ Your account.
// Identity from the session, plus the account chores a person should never
// need a terminal for (TRK-4300): change password, account picture, other
// users (add / remove / administrator). Every root write goes through
// `timeout -k 5 60 pkexec …` (HardwareCaps.qml pattern) so a dismissed
// prompt cannot hang the page; passwords only ever travel on chpasswd's
// stdin, never argv. Auto-login is banned by the build (greetd config,
// gate 13q14) — this page shows nothing for it on purpose.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    // TRK-3435: shipped-first PATH, composed in QML and applied via `env`
    // so argv never crosses a shell. Ruling: SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
    title: qsTr("Your account")
    blurb: qsTr("Who is signed in, your password and picture, and the other people who use this computer.")

    property string userName: ""
    property string realName: ""
    property string hostName: ""
    property string uid: ""
    property string groups: ""
    property string loginShell: ""
    property bool isAdmin: false
    property string luksCount: ""
    property string failNote: ""
    property bool guestExists: false
    property string guestNote: ""
    // TRK-3185 — last off-disk run, same JSON Condition SNAPSHOTS already reads.
    // Honest empty if the tool is missing or nothing has run. Not a GPS.
    property bool backupProbed: false
    property bool backupUnavailable: false
    property bool backupHadRun: false
    property bool backupLastOk: false
    property string backupSummary: ""
    property string lockNote: ""

    // ── TRK-4300 · password, picture, other users ───────────────────────
    // Exit codes, said honestly. 124/137 = `timeout` fired (prompt never
    // answered); 126 = pkexec dismissed / not authorised; 127 = auth failed
    // or the program is missing. Anything else: the tool's own stderr.
    function privNote(code, err) {
        if (code === 124 || code === 137)
            return qsTr("No answer to the password prompt within a minute, so nothing was changed.");
        if (code === 126 || code === 127)
            return qsTr("Administrator permission was not granted, so nothing was changed.");
        var e = String(err || "").trim().split("\n")[0];
        return e !== "" ? e : qsTr("It did not go through (exit %1).").arg(code);
    }

    // Password: two fields, a match check, and chpasswd on stdin.
    property string pwNew: ""
    property string pwAgain: ""
    property string pwNote: ""
    readonly property string pwProblem: page.passwordProblem(page.pwNew, page.pwAgain)
    function passwordProblem(a, b) {
        if (a === "")
            return qsTr("Type the new password twice.");
        if (/[\r\n]/.test(a))
            return qsTr("A password cannot contain a line break.");
        if (b === "")
            return qsTr("Type it again to confirm.");
        if (a !== b)
            return qsTr("The two passwords do not match.");
        return "";
    }

    // Picture.
    readonly property string facePath: Sys.facePath
    property bool zenityHere: false
    property var pictures: []
    property string faceNote: ""

    // Other users.
    property var users: []            // [{ name, uid, full, home, admin }]
    property bool usersProbed: false
    readonly property int adminCount: {
        var n = 0;
        for (var i = 0; i < page.users.length; ++i)
            if (page.users[i].admin) n += 1;
        return n;
    }
    property string usersNote: ""
    property string newName: ""
    property string newFull: ""
    property string newPw: ""
    property string newPwAgain: ""
    property bool newAdmin: false
    property bool addOpen: false
    property string resetFor: ""      // login whose password is being set
    property string resetPw: ""
    property string resetPwAgain: ""
    function userNameProblem(n) {
        var v = String(n || "");
        if (v === "")
            return qsTr("Give the account a login name.");
        if (!/^[a-z_][a-z0-9_-]{0,30}$/.test(v))
            return qsTr("Lowercase letters, numbers, - and _ only; start with a letter. Up to 31 characters.");
        if (["root", "guest", "nobody", "admin"].indexOf(v) !== -1)
            return qsTr("That name is reserved.");
        for (var i = 0; i < page.users.length; ++i)
            if (page.users[i].name === v)
                return qsTr("There is already an account called %1.").arg(v);
        return "";
    }
    readonly property string addProblem: {
        var e = page.userNameProblem(page.newName);
        if (e !== "") return e;
        if (/[:,\r\n]/.test(page.newFull))
            return qsTr("The full name cannot contain a colon, comma or line break.");
        return page.passwordProblem(page.newPw, page.newPwAgain);
    }
    // TRK-3200 — rename this machine. Same rules as the welcome hostname
    // step. hostnamectl talks to hostnamed; polkit asks. No terminal.
    property string renameDraft: ""
    property string renameNote: ""
    function hostnameError(name) {
        var n = String(name || "").trim().toLowerCase();
        if (!n)
            return qsTr("Give the machine a name.");
        if (n.length > 63)
            return qsTr("Keep it to 63 characters.");
        if (!/^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$/.test(n))
            return qsTr("Letters, numbers, hyphens. Start and end with a letter or number.");
        return "";
    }

    Component.onCompleted: {
        idProc.running = true;
        backupProbe.running = true;
        usersProbe.running = true;
        pictureProbe.running = true;
    }

    // ── TRK-4300 · chpasswd ─────────────────────────────────────────────
    // One process for every password write (yours, a new account's, a reset).
    // The secret is held in a plain JS property only until it has been
    // written to stdin, then dropped. argv carries the program name only.
    Process {
        id: pwProc
        running: false
        property string target: ""
        property string secret: ""
        property string origin: "self"    // self | add | reset
        property string err: ""
        stdinEnabled: true
        command: ["env", page.execPath, "timeout", "-k", "5", "60", "pkexec", "chpasswd"]
        onStarted: {
            pwProc.write(pwProc.target + ":" + pwProc.secret + "\n");
            pwProc.secret = "";
            pwProc.stdinEnabled = false;      // EOF → chpasswd processes the line
        }
        stderr: StdioCollector { onStreamFinished: pwProc.err = String(this.text) }
        onExited: function (code) {
            pwProc.secret = "";
            pwProc.stdinEnabled = true;       // ready for the next run
            var ok = code === 0;
            var msg = ok
                ? (pwProc.origin === "self"
                   ? qsTr("Password changed. Use it the next time you sign in or unlock.")
                   : qsTr("Password set for %1.").arg(pwProc.target))
                : page.privNote(code, pwProc.err);
            if (pwProc.origin === "self")
                page.pwNote = msg;
            else if (pwProc.origin === "add" && !ok)
                page.usersNote = qsTr("Account %1 was created, but its password was not set: %2 It cannot sign in until it has one — use Set password on its row.")
                                 .arg(pwProc.target).arg(msg);
            else
                page.usersNote = msg;
            usersProbe.running = true;
        }
        function start(who, pass, origin) {
            pwProc.target = who;
            pwProc.secret = pass;
            pwProc.origin = origin;
            pwProc.err = "";
            pwProc.running = true;
        }
    }

    // ── TRK-4300 · other users ──────────────────────────────────────────
    // Real people only: uid 1000–59999 with a login shell. The script is a
    // fixed string; no user data crosses a shell.
    Process {
        id: usersProbe
        running: false
        command: ["sh", "-c",
            'getent passwd | awk -F: \'$3>=1000 && $3<60000 && $7 !~ /(nologin|false)$/ '
          + '{ print "u\t" $1 "\t" $3 "\t" $5 "\t" $6 }\'\n'
          + 'printf "w\t%s\n" "$(getent group wheel | cut -d: -f4)"\n']
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
                var wheel = [];
                var out = [];
                for (var i = 0; i < lines.length; ++i) {
                    var f = lines[i].split("\t");
                    if (f[0] === "w")
                        wheel = String(f[1] || "").split(",").filter(function (x) { return x !== ""; });
                    else if (f[0] === "u" && f.length >= 5)
                        out.push({ name: f[1], uid: f[2],
                                   full: String(f[3]).split(",")[0], home: f[4], admin: false });
                }
                for (var j = 0; j < out.length; ++j)
                    out[j].admin = wheel.indexOf(out[j].name) !== -1;
                page.users = out;
                page.usersProbed = true;
            }
        }
    }

    Process {
        id: addProc
        running: false
        property string err: ""
        property string who: ""
        property string pass: ""
        stderr: StdioCollector { onStreamFinished: addProc.err = String(this.text) }
        onExited: function (code) {
            if (code !== 0) {
                addProc.pass = "";
                page.usersNote = page.privNote(code, addProc.err);
                usersProbe.running = true;
                return;
            }
            // The account exists (useradd leaves its password locked). Now
            // the password, on stdin. A second prompt is expected: pkexec's
            // default action does not keep authorisation between runs.
            page.usersNote = qsTr("Account %1 created. Setting its password…").arg(addProc.who);
            var p = addProc.pass;
            addProc.pass = "";
            pwProc.start(addProc.who, p, "add");
            page.newName = ""; page.newFull = ""; page.newPw = ""; page.newPwAgain = "";
            page.newAdmin = false; page.addOpen = false;
        }
    }

    Process {
        id: delProc
        running: false
        property string err: ""
        property string who: ""
        stderr: StdioCollector { onStreamFinished: delProc.err = String(this.text) }
        onExited: function (code) {
            page.usersNote = code === 0
                ? qsTr("Removed %1. The home folder is still on disk.").arg(delProc.who)
                : page.privNote(code, delProc.err);
            usersProbe.running = true;
        }
    }

    Process {
        id: adminProc
        running: false
        property string err: ""
        property string who: ""
        property bool grant: false
        stderr: StdioCollector { onStreamFinished: adminProc.err = String(this.text) }
        onExited: function (code) {
            page.usersNote = code === 0
                ? (adminProc.grant
                   ? qsTr("%1 is now an administrator. It applies from their next sign-in.").arg(adminProc.who)
                   : qsTr("%1 is no longer an administrator. It applies from their next sign-in.").arg(adminProc.who))
                : page.privNote(code, adminProc.err);
            usersProbe.running = true;
            idProc.running = true;
        }
    }

    readonly property bool usersBusy: addProc.running || delProc.running
                                      || adminProc.running || pwProc.running

    function addUser() {
        if (page.addProblem !== "" || page.usersBusy) {
            page.usersNote = page.addProblem;
            return;
        }
        var cmd = ["env", page.execPath, "timeout", "-k", "5", "60",
                   "pkexec", "useradd", "-m", "-c", page.newFull.trim()];
        if (page.newAdmin)
            cmd.push("-G", "wheel");
        cmd.push("--", page.newName);
        addProc.who = page.newName;
        addProc.pass = page.newPw;
        addProc.err = "";
        addProc.command = cmd;
        page.usersNote = "";
        addProc.running = true;
    }

    // Refusals are decided here, not left to the tools: you cannot remove
    // yourself, and the machine never loses its last administrator.
    function removeRefusal(u) {
        if (u.name === page.userName)
            return qsTr("You cannot remove the account you are signed in with.");
        if (u.admin && page.adminCount <= 1)
            return qsTr("This is the only administrator. Make someone else an administrator first.");
        return "";
    }
    function adminRefusal(u, grant) {
        if (grant)
            return "";
        if (u.name === page.userName)
            return qsTr("You cannot take administrator away from yourself here — ask another administrator.");
        if (page.adminCount <= 1)
            return qsTr("This is the only administrator. The computer must keep one.");
        return "";
    }
    function removeUser(u) {
        var r = page.removeRefusal(u);
        if (r !== "" || page.usersBusy) {
            page.usersNote = r;
            return;
        }
        delProc.who = u.name;
        delProc.err = "";
        // No -r: the home folder stays. Deleting someone's files is a
        // separate, deliberate act this page does not perform.
        delProc.command = ["env", page.execPath, "timeout", "-k", "5", "60",
                           "pkexec", "userdel", "--", u.name];
        delProc.running = true;
    }
    function setAdmin(u, grant) {
        var r = page.adminRefusal(u, grant);
        if (r !== "" || page.usersBusy) {
            page.usersNote = r;
            return;
        }
        adminProc.who = u.name;
        adminProc.grant = grant;
        adminProc.err = "";
        adminProc.command = ["env", page.execPath, "timeout", "-k", "5", "60",
                             "pkexec", "gpasswd", grant ? "-a" : "-d", u.name, "wheel"];
        adminProc.running = true;
    }

    // Backstop if `timeout` itself is missing or stuck (HardwareCaps.qml).
    Timer {
        interval: 75000
        repeat: false
        running: page.usersBusy
        onTriggered: {
            for (var p of [pwProc, addProc, delProc, adminProc])
                if (p.running) p.running = false;
            page.usersNote = qsTr("No answer to the password prompt within a minute, so nothing was changed.");
        }
    }

    // ── TRK-4300 · account picture → ~/.face ────────────────────────────
    // Start, the flyout and this page all read ~/.face (Sys.facePath).
    // Copied to a temp name, then `mv -T` over ~/.face, so a ~/.face that
    // is a symlink is replaced as a link and the picture it pointed at is
    // never overwritten.
    Process {
        id: zenityProbe
        running: true
        command: ["sh", "-c", "command -v zenity >/dev/null 2>&1"]
        onExited: function (code) { page.zenityHere = code === 0; }
    }

    Process {
        id: pictureProbe
        running: false
        // Newest 12 pictures in ~/Pictures (two levels), screenshots skipped,
        // nothing over 10 MB. Fixed script, no user data in it.
        command: ["sh", "-c",
            'd="$HOME/Pictures"; [ -d "$d" ] || exit 0; '
          + 'find "$d" -maxdepth 2 -type f \\( -iname "*.png" -o -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.webp" \\) '
          + '-size -10M -not -path "*/Screenshots*" -printf "%T@\\t%p\\n" 2>/dev/null '
          + '| sort -rn | head -n 12 | cut -f2-']
        stdout: StdioCollector {
            onStreamFinished: {
                var out = String(this.text).split("\n").filter(function (x) { return x !== ""; });
                page.pictures = out;
            }
        }
    }

    Process {
        id: pickProc
        running: false
        command: ["zenity", "--file-selection",
                  "--title=" + qsTr("Choose an account picture"),
                  "--file-filter=" + qsTr("Images") + " | *.png *.jpg *.jpeg *.webp *.PNG *.JPG *.JPEG *.WEBP"]
        stdout: StdioCollector {
            onStreamFinished: {
                var p = String(this.text).trim();
                if (p !== "")
                    page.setFace(p);
            }
        }
        onExited: function (code) {
            if (code !== 0 && code !== 1)    // 1 = cancelled, which is fine
                page.faceNote = qsTr("The file chooser did not open (exit %1).").arg(code);
        }
    }

    Process {
        id: faceCopy
        running: false
        property string src: ""
        property string err: ""
        command: ["cp", "--", faceCopy.src, page.facePath + ".nyxus-new"]
        stderr: StdioCollector { onStreamFinished: faceCopy.err = String(this.text) }
        onExited: function (code) {
            if (code !== 0) {
                page.faceNote = qsTr("Could not copy the picture: %1").arg(faceCopy.err.trim() || ("exit " + code));
                return;
            }
            faceMove.running = true;
        }
    }

    Process {
        id: faceMove
        running: false
        property string err: ""
        command: ["mv", "-f", "-T", "--", page.facePath + ".nyxus-new", page.facePath]
        stderr: StdioCollector { onStreamFinished: faceMove.err = String(this.text) }
        onExited: function (code) {
            page.faceNote = code === 0
                ? qsTr("Picture set. Start and the flyout use it now.")
                : qsTr("Could not set the picture: %1").arg(faceMove.err.trim() || ("exit " + code));
            Sys.refreshFace();
            // Same path, new bytes: drop the source and re-bind it so the
            // (cache: false) Image actually reloads.
            avatar.source = "";
            avatar.source = Qt.binding(function () { return Sys.hasFace ? page.facePath : ""; });
        }
    }

    function setFace(path) {
        var p = String(path || "");
        if (!/\.(png|jpe?g|webp)$/i.test(p)) {
            page.faceNote = qsTr("Pick a PNG, JPEG or WebP picture.");
            return;
        }
        if (page.facePath === "" || faceCopy.running || faceMove.running)
            return;
        faceCopy.src = p;
        faceCopy.err = "";
        faceMove.err = "";
        faceCopy.running = true;
    }

    // A text field on the build's own glass, shared by every form on this
    // page (same face as the machine-name field below).
    component Field: Pane {
        id: fld
        property alias text: input.text
        property bool secret: false
        property string hint: ""
        implicitWidth: 220
        implicitHeight: 28
        elevation: 1
        radius: Theme.r1
        fill: Theme.soften(Theme.void_, 0.50)
        focusLevel: input.activeFocus ? 1.0 : 0.0

        Rectangle {
            anchors.fill: parent
            radius: Theme.r1
            color: "transparent"
            border.width: 1
            border.color: input.activeFocus
                          ? Theme.paintLayers.glacier[0]
                          : Theme.soften(Theme.text, 0.14)
        }

        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: Theme.s4
            anchors.rightMargin: Theme.s4
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tLabel
            selectByMouse: true
            clip: true
            echoMode: fld.secret ? TextInput.Password : TextInput.Normal
            inputMethodHints: fld.secret ? (Qt.ImhHiddenText | Qt.ImhNoPredictiveText) : Qt.ImhNone

            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: input.text === "" && !input.activeFocus
                text: fld.hint
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
            }
        }
    }

    Process {
        id: lockNow
        running: false
        command: ["env", page.execPath, "nyxus-lock-guard"]   // TRK-3435
        onExited: function (code) {
            if (code !== 0)
                page.lockNote = qsTr("Could not lock this session.");
            else
                page.lockNote = "";
        }
    }

    Process {
        id: idProc
        running: false
        command: ["sh", "-c",
            'printf "user\\t%s\\n" "$(id -un 2>/dev/null)"\n'
          + 'printf "uid\\t%s\\n" "$(id -u 2>/dev/null)"\n'
          + 'printf "host\\t%s\\n" "$(hostname 2>/dev/null || hostnamectl --static 2>/dev/null || cat /etc/hostname 2>/dev/null)"\n'
          + 'gecos=$(getent passwd "$(id -un)" 2>/dev/null | cut -d: -f5 | cut -d, -f1)\n'
          + 'printf "gecos\\t%s\\n" "$gecos"\n'
          + 'printf "shell\\t%s\\n" "$(getent passwd "$(id -un)" 2>/dev/null | cut -d: -f7)"\n'
          + 'printf "groups\\t%s\\n" "$(id -Gn 2>/dev/null | tr " " ", ")"\n'
          + 'g=$(id -nG 2>/dev/null)\n'
          + 'case " $g " in *" wheel "*|*" sudo "*) printf "admin\\tyes\\n" ;; *) printf "admin\\tno\\n" ;; esac\n'
          + 'luks=$(lsblk -o FSTYPE -n 2>/dev/null | grep -c crypto_LUKS || true)\n'
          + 'printf "luks\\t%s\\n" "$luks"\n'
          + 'u=$(id -un 2>/dev/null)\n'
          + 'if command -v faillock >/dev/null 2>&1; then\n'
          + '  fl=$(faillock --user "$u" 2>/dev/null | grep -cE ":[0-9]{2}:[0-9]{2}:[0-9]{2}" || true)\n'
          + '  printf "fail\\t%s\\n" "$fl"\n'
          + 'elif journalctl -b -q -o cat -n 40 2>/dev/null | grep -qiE "authentication failure|failed password"; then\n'
          + '  printf "fail\\tjournal\\n"\n'
          + 'else printf "fail\\tnone\\n"; fi\n'
          + 'if id -u guest >/dev/null 2>&1; then printf "guest\\tyes\\n"; else printf "guest\\tno\\n"; fi\n']
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var t = lines[i].indexOf("\t");
                    if (t < 0) continue;
                    var k = lines[i].slice(0, t);
                    var v = lines[i].slice(t + 1);
                    if (k === "user") page.userName = v;
                    else if (k === "host") page.hostName = v;
                    else if (k === "gecos") page.realName = v;
                    else if (k === "uid") page.uid = v;
                    else if (k === "shell") page.loginShell = v;
                    else if (k === "groups") page.groups = v;
                    else if (k === "admin") page.isAdmin = (v === "yes");
                    else if (k === "luks") page.luksCount = v;
                    else if (k === "fail") {
                        if (v === "none" || v === "0")
                            page.failNote = qsTr("No failed sign-in recorded for this user in faillock this boot");
                        else if (v === "journal")
                            page.failNote = qsTr("The journal mentions a failed sign-in this boot (count not readable without extra rights)");
                        else
                            page.failNote = qsTr("%1 failed attempt(s) in faillock").arg(v);
                    } else if (k === "guest") page.guestExists = (v === "yes");
                }
                if (page.renameDraft === "" && page.hostName !== "")
                    page.renameDraft = page.hostName;
            }
        }
    }

    Process {
        id: renameHost
        running: false
        command: ["hostnamectl", "set-hostname", page.renameDraft.trim().toLowerCase()]
        onExited: function (code) {
            if (code !== 0) {
                page.renameNote = qsTr("Could not rename this machine. Administrator permission was not granted.");
                return;
            }
            page.renameNote = qsTr("Renamed. New shells and the greeter will see it.");
            idProc.running = true;
        }
    }

    Process {
        id: guestCreate
        running: false
        // TRK-3435: pkexec resolves the program through the CALLER's PATH,
        // so the shipped-first prefix governs which copy gets elevated.
        command: ["env", page.execPath, "pkexec", "nyxus-guest-create"]
        stdout: StdioCollector {
            onStreamFinished: page.guestNote = String(this.text).trim()
        }
        onExited: idProc.running = true
    }

    Process {
        id: backupProbe
        running: false
        command: ["sh", "-c",   // TRK-3435
            'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
          + 'if command -v nyxus-backup >/dev/null 2>&1; then nyxus-backup status --json 2>/dev/null; '
          + 'else echo "__NOCHECK__"; fi']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                page.backupProbed = true;
                if (t === "" || t.indexOf("__NOCHECK__") >= 0) {
                    page.backupUnavailable = true;
                    page.backupHadRun = false;
                    page.backupSummary = "";
                    return;
                }
                try {
                    var d = JSON.parse(t);
                    page.backupUnavailable = false;
                    var lr = d.last_run || null;
                    page.backupHadRun = !!(lr && lr.when);
                    page.backupLastOk = !!(lr && lr.ok);
                    page.backupSummary = String(d.summary || "");
                    if (page.backupSummary === "" && page.backupHadRun)
                        page.backupSummary = qsTr("Last backup %1").arg(String(lr.when));
                } catch (e) {
                    page.backupUnavailable = true;
                    page.backupHadRun = false;
                    page.backupSummary = "";
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Signed in")
        tone: page.tone
        note: qsTr("Your name, picture and machine name. Fingerprint enrolment stays on the lock and sign-in surfaces.")

        SetRow {
            title: qsTr("You")
            sub: page.realName !== "" ? page.realName : qsTr("No full name on this account")
            valueText: page.userName !== "" ? page.userName : "—"
        }

        SetRow {
            glyph: "\uf03e"
            title: qsTr("Account picture")
            sub: page.faceNote !== ""
                 ? page.faceNote
                 : (Sys.hasFace ? qsTr("Saved as ~/.face — Start and the flyout show it")
                                : qsTr("Pick one below or browse for any picture"))

            SetAvatar {
                id: avatar
                size: 44
                initials: (page.realName !== "" ? page.realName : page.userName).slice(0, 1).toUpperCase() || "?"
                source: Sys.hasFace ? page.facePath : ""
            }
        }

        Flow {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s3
            visible: page.pictures.length > 0

            Repeater {
                model: page.pictures
                delegate: Item {
                    id: thumb
                    required property string modelData
                    width: 52
                    height: 52
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r1
                        color: "transparent"
                        border.width: 1
                        border.color: thumbHov.hovered ? Theme.paintLayers.glacier[0]
                                                       : Theme.soften(Theme.text, 0.14)
                    }
                    Image {
                        anchors.fill: parent
                        anchors.margins: 2
                        source: "file://" + thumb.modelData
                        sourceSize: Qt.size(104, 104)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        clip: true
                    }
                    HoverHandler { id: thumbHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: page.setFace(thumb.modelData) }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4

            SetButton {
                text: qsTr("Browse for a picture…")
                glyph: "\uf07c"
                tone: page.tone
                visible: page.zenityHere
                busy: pickProc.running || faceCopy.running || faceMove.running
                enabled: !pickProc.running
                onClicked: { page.faceNote = ""; pickProc.running = true; }
            }
        }

        SetRow {
            visible: !page.zenityHere && page.pictures.length === 0
            title: qsTr("Browse for a picture")
            available: false
            unavailableReason: qsTr("No file chooser (zenity) is installed and ~/Pictures has no pictures to offer.")
        }

        SetRow {
            title: qsTr("This machine")
            sub: qsTr("Host name (hostname, then hostnamectl, then /etc/hostname)")
            valueText: page.hostName !== "" ? page.hostName : "—"
        }

        SetRow {
            glyph: ""
            title: qsTr("Machine name")
            sub: qsTr("Letters, numbers, and hyphens — used on the network and by other machines")
            visible: page.isAdmin

            Pane {
                width: 220
                height: 28
                elevation: 1
                radius: Theme.r1
                fill: Theme.soften(Theme.void_, 0.50)
                focusLevel: hostField.activeFocus ? 1.0 : 0.0

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.r1
                    color: "transparent"
                    border.width: 1
                    border.color: hostField.activeFocus
                                  ? Theme.paintLayers.glacier[0]
                                  : Theme.soften(Theme.text, 0.14)
                }

                TextInput {
                    id: hostField
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s4
                    anchors.rightMargin: Theme.s4
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                    selectByMouse: true
                    clip: true
                    text: page.renameDraft
                    onTextChanged: page.renameDraft = text
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            visible: page.isAdmin

            SetButton {
                text: qsTr("Rename this machine")
                tone: page.tone
                busy: renameHost.running
                enabled: !renameHost.running
                         && page.hostnameError(page.renameDraft) === ""
                         && page.renameDraft.trim().toLowerCase() !== page.hostName.toLowerCase()
                onClicked: {
                    var err = page.hostnameError(page.renameDraft);
                    if (err) {
                        page.renameNote = err;
                        return;
                    }
                    renameHost.running = true;
                }
            }
        }

        SetRow {
            visible: !page.isAdmin
            title: qsTr("Rename")
            available: false
            unavailableReason: qsTr("Unavailable")
            sub: qsTr("An administrator has to rename this machine. This account is not in wheel or sudo.")
        }

        SetRow {
            visible: page.renameNote !== ""
            title: qsTr("Note")
            sub: page.renameNote
        }
    }

    // ══ PASSWORD ═══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Password")
        tone: page.tone
        note: qsTr("The system asks for an administrator password before it changes yours. The new password goes to chpasswd on its input, never on a command line.")

        SetRow {
            glyph: "\uf084"
            title: qsTr("New password")
            sub: qsTr("Used to sign in, unlock and approve changes")
            Field { secret: true; hint: qsTr("New password"); text: page.pwNew; onTextChanged: page.pwNew = text }
        }

        SetRow {
            title: qsTr("Confirm new password")
            sub: page.pwNew === "" ? qsTr("Type it again")
                 : (page.pwProblem !== "" ? page.pwProblem
                    : (page.pwNew.length < 8 ? qsTr("They match. Short passwords are easy to guess — 8 or more characters is better.")
                                             : qsTr("They match.")))
            Field { secret: true; hint: qsTr("Again"); text: page.pwAgain; onTextChanged: page.pwAgain = text }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4

            SetButton {
                text: qsTr("Change password")
                primary: true
                tone: page.tone
                busy: pwProc.running && pwProc.origin === "self"
                enabled: page.pwProblem === "" && page.userName !== "" && !page.usersBusy
                onClicked: {
                    if (page.pwProblem !== "")
                        return;
                    page.pwNote = "";
                    var p = page.pwNew;
                    page.pwNew = "";
                    page.pwAgain = "";
                    pwProc.start(page.userName, p, "self");
                }
            }
        }

        SetRow {
            visible: page.pwNote !== ""
            title: qsTr("Note")
            sub: page.pwNote
        }
    }

    // ══ OTHER USERS ════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Other users")
        tone: page.tone
        note: qsTr("Everyone with a sign-in on this computer. Administrators can install software and change system settings. Removing an account keeps its home folder on disk.")

        SetRow {
            visible: page.usersProbed && page.users.length === 0
            title: qsTr("No accounts found")
            sub: qsTr("getent passwd returned no people with a login shell")
        }

        Repeater {
            model: page.users
            delegate: SetRow {
                id: urow
                required property var modelData
                readonly property bool isMe: modelData.name === page.userName
                glyph: modelData.admin ? "\uf505" : "\uf007"
                title: (modelData.full !== "" ? modelData.full : modelData.name)
                       + (urow.isMe ? qsTr(" (you)") : "")
                sub: modelData.name + " · "
                     + (modelData.admin ? qsTr("Administrator") : qsTr("Standard"))
                     + " · " + modelData.home

                RowLayout {
                    spacing: Theme.s3

                    Text {
                        text: qsTr("Admin")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        Layout.alignment: Qt.AlignVCenter
                    }
                    SetSwitch {
                        tone: page.tone
                        checked: urow.modelData.admin
                        enabled: !page.usersBusy
                                 && page.adminRefusal(urow.modelData, !urow.modelData.admin) === ""
                        pending: adminProc.running && adminProc.who === urow.modelData.name
                        onToggled: function (v) { page.setAdmin(urow.modelData, v); }
                    }
                    SetButton {
                        text: qsTr("Set password…")
                        tone: page.tone
                        visible: !urow.isMe
                        enabled: !page.usersBusy
                        busy: pwProc.running && pwProc.origin === "reset" && pwProc.target === urow.modelData.name
                        onClicked: {
                            page.resetPw = ""; page.resetPwAgain = "";
                            page.usersNote = "";
                            page.addOpen = false;
                            page.resetFor = urow.modelData.name;
                        }
                    }
                    SetButton {
                        text: qsTr("Remove")
                        glyph: "\uf503"
                        danger: true
                        visible: !urow.isMe
                        confirmText: qsTr("Remove %1 — home folder kept").arg(urow.modelData.name)
                        enabled: !page.usersBusy && page.removeRefusal(urow.modelData) === ""
                        busy: delProc.running && delProc.who === urow.modelData.name
                        onClicked: page.removeUser(urow.modelData)
                    }
                }
            }
        }

        SetRow {
            visible: page.users.length > 0 && page.adminCount <= 1
            title: qsTr("One administrator")
            sub: qsTr("The last administrator cannot be removed or demoted, so the computer always has one.")
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            visible: !page.addOpen

            SetButton {
                text: qsTr("Add user…")
                glyph: "\uf234"
                tone: page.tone
                enabled: !page.usersBusy
                onClicked: { page.usersNote = ""; page.resetFor = ""; page.addOpen = true; }
            }
        }

        // The add form.
        SetRow {
            visible: page.addOpen
            title: qsTr("Login name")
            sub: page.newName === "" ? qsTr("Lowercase, no spaces — e.g. sam")
                 : (page.userNameProblem(page.newName) !== "" ? page.userNameProblem(page.newName) : qsTr("Available"))
            Field { hint: qsTr("sam"); text: page.newName; onTextChanged: page.newName = text }
        }
        SetRow {
            visible: page.addOpen
            title: qsTr("Full name")
            sub: qsTr("Shown on the sign-in screen (optional)")
            Field { hint: qsTr("Sam Smith"); text: page.newFull; onTextChanged: page.newFull = text }
        }
        SetRow {
            visible: page.addOpen
            title: qsTr("Password")
            sub: qsTr("They can change it later from their own Settings")
            Field { secret: true; hint: qsTr("Password"); text: page.newPw; onTextChanged: page.newPw = text }
        }
        SetRow {
            visible: page.addOpen
            title: qsTr("Confirm password")
            sub: page.newPw === "" ? qsTr("Type it again")
                 : (page.passwordProblem(page.newPw, page.newPwAgain) !== ""
                    ? page.passwordProblem(page.newPw, page.newPwAgain) : qsTr("They match."))
            Field { secret: true; hint: qsTr("Again"); text: page.newPwAgain; onTextChanged: page.newPwAgain = text }
        }
        SetRow {
            visible: page.addOpen
            title: qsTr("Administrator")
            sub: qsTr("Can install software and change system settings (joins the wheel group)")
            SetSwitch {
                tone: page.tone
                checked: page.newAdmin
                onToggled: function (v) { page.newAdmin = v; }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s3
            visible: page.addOpen

            SetButton {
                text: qsTr("Create account")
                primary: true
                tone: page.tone
                busy: addProc.running || (pwProc.running && pwProc.origin === "add")
                enabled: page.addProblem === "" && !page.usersBusy
                onClicked: page.addUser()
            }
            SetButton {
                text: qsTr("Cancel")
                tone: page.tone
                enabled: !addProc.running
                onClicked: {
                    page.addOpen = false;
                    page.newName = ""; page.newFull = ""; page.newPw = ""; page.newPwAgain = "";
                    page.newAdmin = false;
                }
            }
        }

        // Set password for another account (opened by its row's button).
        SetRow {
            visible: page.resetFor !== ""
            glyph: "\uf084"
            title: qsTr("New password for %1").arg(page.resetFor)
            sub: qsTr("Replaces their current password. They are not asked for the old one.")
            Field { secret: true; hint: qsTr("Password"); text: page.resetPw; onTextChanged: page.resetPw = text }
        }
        SetRow {
            visible: page.resetFor !== ""
            title: qsTr("Confirm password")
            sub: page.resetPw === "" ? qsTr("Type it again")
                 : (page.passwordProblem(page.resetPw, page.resetPwAgain) !== ""
                    ? page.passwordProblem(page.resetPw, page.resetPwAgain) : qsTr("They match."))
            Field { secret: true; hint: qsTr("Again"); text: page.resetPwAgain; onTextChanged: page.resetPwAgain = text }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s3
            visible: page.resetFor !== ""

            SetButton {
                text: qsTr("Set password")
                primary: true
                tone: page.tone
                enabled: !page.usersBusy && page.passwordProblem(page.resetPw, page.resetPwAgain) === ""
                onClicked: {
                    var who = page.resetFor, p = page.resetPw;
                    page.resetPw = ""; page.resetPwAgain = ""; page.resetFor = "";
                    pwProc.start(who, p, "reset");
                }
            }
            SetButton {
                text: qsTr("Cancel")
                tone: page.tone
                onClicked: { page.resetFor = ""; page.resetPw = ""; page.resetPwAgain = ""; }
            }
        }

        SetRow {
            visible: page.usersNote !== ""
            title: qsTr("Note")
            sub: page.usersNote
        }
    }

    SetCard {
        heading: qsTr("This session")
        tone: page.tone
        note: qsTr("Facts from the account you are in now. Administrator rights are changed under Other users.")

        SetRow {
            title: qsTr("User ID")
            sub: page.loginShell !== "" ? page.loginShell : qsTr("Login shell unknown")
            valueText: page.uid !== "" ? page.uid : "—"
        }

        SetRow {
            title: qsTr("Role")
            sub: page.isAdmin
                 ? qsTr("This account is in wheel or sudo — the first user from install is an administrator, like Windows or Apple.")
                 : qsTr("Not in wheel or sudo. Administrator actions will ask for another account.")
            valueText: page.isAdmin ? qsTr("Administrator") : qsTr("Standard")
        }

        SetRow {
            title: qsTr("Groups")
            sub: page.groups !== "" ? page.groups : qsTr("None reported")
        }

        SetRow {
            title: qsTr("Disk encryption")
            sub: Number(page.luksCount) > 0
                 ? qsTr("%1 LUKS volume(s) — a fact, not a switch. Install hid the encrypt checkbox.").arg(page.luksCount)
                 : qsTr("No LUKS volumes. Turning encryption on is an install-time choice.")
            valueText: Number(page.luksCount) > 0 ? qsTr("On") : qsTr("Off")
        }

        SetRow {
            title: qsTr("Failed sign-in")
            sub: page.failNote !== "" ? page.failNote : qsTr("Not checked yet")
        }

        SetRow {
            title: qsTr("Session")
            sub: qsTr("Hyprland + Quickshell — the glass desktop. Windowing and Rooms live under System.")
        }
    }

    SetCard {
        heading: qsTr("Find this machine")
        tone: page.tone
        note: qsTr("What this computer can honestly say if it is lost. There is no GPS, no phone ping, and no cloud account. A full Find My needs an owner call.")

        SetRow {
            title: qsTr("This machine")
            sub: qsTr("The name already on this page. Not a location.")
            valueText: page.hostName !== "" ? page.hostName : "—"
        }

        SetRow {
            title: qsTr("Last backup")
            sub: page.backupSummary !== ""
                 ? page.backupSummary
                 : (page.backupUnavailable
                    ? qsTr("Unavailable")
                    : qsTr("No off-disk backup yet"))
            valueText: !page.backupProbed
                     ? qsTr("Not checked")
                     : (page.backupUnavailable
                        ? qsTr("Unavailable")
                        : (page.backupHadRun
                           ? (page.backupLastOk ? qsTr("Backed up") : qsTr("Last run failed"))
                           : qsTr("None")))
        }

        SetRow {
            title: qsTr("Disk encryption")
            sub: Number(page.luksCount) > 0
                 ? qsTr("%1 LUKS volume(s) — the same read-only fact as above.").arg(page.luksCount)
                 : qsTr("No LUKS volumes. Not a switch.")
            valueText: Number(page.luksCount) > 0 ? qsTr("On") : qsTr("Off")
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s4

            SetButton {
                text: qsTr("Lock now")
                tone: page.tone
                busy: lockNow.running
                enabled: !lockNow.running
                onClicked: lockNow.running = true
            }
        }

        SetRow {
            visible: page.lockNote !== ""
            title: qsTr("Note")
            sub: page.lockNote
        }

        SetRow {
            title: qsTr("Security…")
            sub: qsTr("Fingerprint report, encryption, and firmware")
            navigates: true
            onActivated: Bus.openSettings("security")
        }
    }

    SetCard {
        heading: qsTr("Guest")
        tone: page.tone
        note: qsTr("A confined second account, not an administrator. The greeter lists passwd users; there is no auto-login and no dedicated Guest button (that would touch the look-seat).")

        SetRow {
            title: qsTr("Guest")
            sub: page.guestExists
                 ? qsTr("Account guest exists. Not wheel. Sign-in is the greeter user list.")
                 : qsTr("Creates /home/guest with no administrator groups. Polkit will ask.")
            valueText: page.guestExists ? qsTr("Present") : qsTr("Not created")
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            visible: !page.guestExists

            SetButton {
                text: qsTr("Create guest account")
                danger: true
                confirmText: qsTr("Create guest — not an administrator")
                busy: guestCreate.running
                enabled: !guestCreate.running
                onClicked: guestCreate.running = true
            }
        }

        SetRow {
            visible: page.guestNote !== ""
            title: qsTr("Note")
            sub: page.guestNote
        }
    }

    SetCard {
        heading: qsTr("Related")
        tone: page.tone

        SetRow {
            title: qsTr("Lock & sign-in")
            sub: qsTr("Lock now, fingerprint report, encryption and firmware")
            navigates: true
            onActivated: Bus.openSettings("security")
        }

        SetRow {
            title: qsTr("Lock screen")
            sub: qsTr("Earth, moon, and what shows while locked")
            navigates: true
            onActivated: Bus.openSettings("screenlock")
        }

        SetRow {
            title: qsTr("Keep awake")
            sub: qsTr("Screensaver and idle lock timers.")
            navigates: true
            onActivated: Bus.openSettings("idle")
        }

        SetRow {
            title: qsTr("Date & time")
            navigates: true
            onActivated: Bus.openSettings("datetime")
        }
    }
}
