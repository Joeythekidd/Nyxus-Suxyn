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
    // Privileged calls: a root-owned-only PATH (never the caller's ~/.local/bin). S-1.
    readonly property string rootPath: "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"
    title: qsTr("Your account")
    blurb: qsTr("Who is signed in, your password and picture, and the other people who use this computer.")

    property string userName: ""
    property string realName: ""
    property string hostName: ""
    property string uid: ""
    property string groups: ""
    property string loginShell: ""
    // ONE ANSWER to "is this account an administrator" (suxyn batch 4, 2026-11-28). The page used to
    // ask twice: `id -nG` (the groups THIS PROCESS was started with) for "Role", and the wheel group in
    // the account database for the Other users list, and the two disagreed on the same screen
    // ("Standard" above, "alex · Administrator" with the switch on below). The database is what
    // polkit and sudo check, and what the Administrator switch changes, so it decides; `id -nG` is the
    // fallback only until the account list has been read.
    property bool idAdmin: false
    readonly property var me: {
        for (var i = 0; i < page.users.length; ++i)
            if (page.users[i].name === page.userName) return page.users[i];
        return null;
    }
    readonly property bool isAdmin: page.me !== null ? page.me.admin === true : page.idAdmin
    readonly property string roleText: page.isAdmin ? qsTr("Administrator") : qsTr("Standard")
    // `id -Gn | tr " " ","` gives "alex,wheel,audio": said as a list, with spaces
    readonly property var groupList: String(page.groups).split(/[\s,]+/).filter(function (g) { return g !== ""; })
    property string luksCount: ""
    property string failNote: ""
    property bool guestExists: false
    property string guestNote: ""
    property string lockNote: ""
    // the person whose account rows are open in Users ("" = none)
    property string openUser: ""
    property bool usersOk: true
    function plural(n, one, many) { return Number(n) === 1 ? one : many.arg(n); }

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
    property var pictures: []
    property string faceNote: ""
    // T-0242: same path, new bytes. Each bump appends the house ?v=N query (Viewer.qml and
    // Welcome.qml re-read changed pictures the same way), so every (cache: false) avatar
    // re-reads the file — the hero's big picture stayed stale because only the row's avatar
    // was reloaded. Never a second file:// here: SetAvatar adds the scheme, exactly once.
    property int faceRev: 0
    readonly property string faceSrc: !Sys.hasFace ? "" : page.facePath + (page.faceRev > 0 ? "?v=" + page.faceRev : "")
    // and a reader that died is said so, not worn as endless "Reading"
    property bool idFail: false
    property bool guestKnown: false
    // T-0242 fault 18: the id tool itself unable to answer whether a guest exists
    property bool guestFail: false
    // the LUKS count has a number (not unread, not the probe's own `unknown`)
    readonly property bool luksKnown: page.luksCount !== "" && page.luksCount !== "unknown"
    readonly property bool luksFail: page.luksCount === "unknown" || (page.luksCount === "" && page.idFail)
    // the account list probe failed (dead getent, or a list without even you in it)
    property bool usersFail: false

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
    // (Renaming the machine moved to About, where the computer name lives: this page had a second
    //  copy of the same rename, with its own greyed "Rename this machine" button. Batch 4.)

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        // whether the disk is encrypted, and who can sign in, are words about safety: none from before the page was left
        page.luksCount = ""; page.guestKnown = false; page.guestFail = false; page.failNote = ""; page.idFail = false;
        idProc.fresh();
        usersProbe.running = true;
        pictureProbe.running = true;
    }

    Component.onCompleted: {
        idProc.running = true;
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
        command: ["env", page.rootPath, "timeout", "-k", "5", "60", "/usr/bin/pkexec", "chpasswd"]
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
            if (pwProc.origin !== "self")
                page.usersOk = ok;
            if (pwProc.origin === "self")
                page.pwNote = msg;
            else if (pwProc.origin === "add" && !ok)
                page.usersNote = qsTr("Account %1 was created, but its password was not set: %2 It cannot sign in until it has one · use Set password on its row.")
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
        // T-0242 fault 18: a dead getent produced an empty list that was worn as
        // "0 accounts · No accounts found". The probe now says when it could not read.
        command: ["sh", "-c",
            'getent passwd >/dev/null 2>&1 || { printf "x\tfail\n"; exit 0; }\n'
          + 'getent passwd | awk -F: \'$3>=1000 && $3<60000 && $7 !~ /(nologin|false)$/ '
          + '{ print "u\t" $1 "\t" $3 "\t" $5 "\t" $6 }\'\n'
          + 'printf "w\t%s\n" "$(getent group wheel | cut -d: -f4)"\n']
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
                var wheel = [];
                var out = [];
                var died = false;
                for (var i = 0; i < lines.length; ++i) {
                    var f = lines[i].split("\t");
                    if (f[0] === "x")
                        died = true;
                    else if (f[0] === "w")
                        wheel = String(f[1] || "").split(",").filter(function (x) { return x !== ""; });
                    else if (f[0] === "u" && f.length >= 5)
                        out.push({ name: f[1], uid: f[2],
                                   full: String(f[3]).split(",")[0], home: f[4], admin: false });
                }
                // a list without even the signed-in account in it is no reading either
                // (the sh itself dying leaves the whole stream empty: the same face)
                if (died || out.length === 0) {
                    page.usersFail = true;
                    return;                    // a stale list stays; the fail row says it is old
                }
                for (var j = 0; j < out.length; ++j)
                    out[j].admin = wheel.indexOf(out[j].name) !== -1;
                page.users = out;
                page.usersProbed = true;
                page.usersFail = false;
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
                page.usersOk = false;
                page.usersNote = page.privNote(code, addProc.err);
                usersProbe.running = true;
                return;
            }
            // The account exists (useradd leaves its password locked). Now
            // the password, on stdin. A second prompt is expected: pkexec's
            // default action does not keep authorisation between runs.
            page.usersOk = true;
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
            page.usersOk = code === 0;
            if (code === 0 && page.openUser === delProc.who) page.openUser = "";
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
            page.usersOk = code === 0;
            page.usersNote = code === 0
                ? (adminProc.grant
                   ? qsTr("%1 is now an administrator. It applies from their next sign-in.").arg(adminProc.who)
                   : qsTr("%1 is no longer an administrator. It applies from their next sign-in.").arg(adminProc.who))
                : page.privNote(code, adminProc.err);
            usersProbe.running = true;
            idProc.fresh();
        }
    }

    readonly property bool usersBusy: addProc.running || delProc.running
                                      || adminProc.running || pwProc.running

    function addUser() {
        if (page.addProblem !== "" || page.usersBusy) {
            page.usersOk = false;
            page.usersNote = page.addProblem;
            return;
        }
        var cmd = ["env", page.rootPath, "timeout", "-k", "5", "60",
                   "/usr/bin/pkexec", "useradd", "-m", "-c", page.newFull.trim()];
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
            return qsTr("You cannot take administrator away from yourself here · ask another administrator.");
        if (page.adminCount <= 1)
            return qsTr("This is the only administrator. The computer must keep one.");
        return "";
    }
    function removeUser(u) {
        var r = page.removeRefusal(u);
        if (r !== "" || page.usersBusy) {
            page.usersOk = false;
            page.usersNote = r;
            return;
        }
        delProc.who = u.name;
        delProc.err = "";
        // No -r: the home folder stays. Deleting someone's files is a
        // separate, deliberate act this page does not perform.
        delProc.command = ["env", page.rootPath, "timeout", "-k", "5", "60",
                           "/usr/bin/pkexec", "userdel", "--", u.name];
        delProc.running = true;
    }
    function setAdmin(u, grant) {
        var r = page.adminRefusal(u, grant);
        if (r !== "" || page.usersBusy) {
            page.usersOk = false;
            page.usersNote = r;
            return;
        }
        adminProc.who = u.name;
        adminProc.grant = grant;
        adminProc.err = "";
        adminProc.command = ["env", page.rootPath, "timeout", "-k", "5", "60",
                             "/usr/bin/pkexec", "gpasswd", grant ? "-a" : "-d", u.name, "wheel"];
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
            page.usersOk = false;
            page.usersNote = qsTr("No answer to the password prompt within a minute, so nothing was changed.");
        }
    }

    // ── TRK-4300 · account picture → ~/.face ────────────────────────────
    // Start, the flyout and this page all read ~/.face (Sys.facePath).
    // Copied to a temp name, then `mv -T` over ~/.face, so a ~/.face that
    // is a symlink is replaced as a link and the picture it pointed at is
    // never overwritten.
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

    SetPickFile {
        id: pickFace
        title: qsTr("Choose an account picture")
        filters: [{ name: qsTr("Images"), globs: ["*.png", "*.jpg", "*.jpeg", "*.webp"] }]
        onPicked: function (paths) { page.setFace(paths[0]); }
        onFailed: function (why) { page.faceNote = why; }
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
            page.faceRev++;    // re-reads every avatar on the page, the hero's included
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

    // A text field: the shared SetField, with this page's `hint` / `secret`
    // names kept so every form below is unchanged.
    component Field: SetField {
        id: fld
        property bool secret: false
        property string hint: ""
        Layout.fillWidth: false
        implicitWidth: 220
        placeholder: fld.hint
        Binding {
            target: fld.inputItem; property: "echoMode"
            value: fld.secret ? TextInput.Password : TextInput.Normal
        }
        Binding {
            target: fld.inputItem; property: "inputMethodHints"
            value: fld.secret ? (Qt.ImhHiddenText | Qt.ImhNoPredictiveText) : Qt.ImhNone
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
        // T-0242 fault 18: the script exits 0 even with every tool dead, so the exit code
        // alone said nothing. A run that ends without a user line is a failed read; a run
        // that fails outright marks even a stale name as not-re-read.
        onExited: function (code) { if (!idProc.again) page.idFail = code !== 0 || page.userName === ""; }
        // asked while it ran: that answer began before (the page was left and shown again), a new one is taken. And it has a
        // time limit: a reader that never ends is one that could not be read.
        property bool again: false
        function fresh() { if (idProc.running) idProc.again = true; else idProc.running = true; }
        onRunningChanged: if (!idProc.running && idProc.again) { idProc.again = false; idProc.running = true; }
        // Each claim carries its own reading (fault 18): a probe whose tool cannot answer
        // prints `unknown` instead of melting into "no" / "0" / "none".
        command: ["timeout", "-k", "2", "20", "sh", "-c",
            'printf "user\\t%s\\n" "$(id -un 2>/dev/null)"\n'
          + 'printf "uid\\t%s\\n" "$(id -u 2>/dev/null)"\n'
          + 'printf "host\\t%s\\n" "$(hostname 2>/dev/null || hostnamectl --static 2>/dev/null || cat /etc/hostname 2>/dev/null)"\n'
          + 'gecos=$(getent passwd "$(id -un)" 2>/dev/null | cut -d: -f5 | cut -d, -f1)\n'
          + 'printf "gecos\\t%s\\n" "$gecos"\n'
          + 'printf "shell\\t%s\\n" "$(getent passwd "$(id -un)" 2>/dev/null | cut -d: -f7)"\n'
          + 'printf "groups\\t%s\\n" "$(id -Gn 2>/dev/null | tr " " ", ")"\n'
          + 'g=$(id -nG 2>/dev/null)\n'
          + 'case " $g " in *" wheel "*|*" sudo "*) printf "admin\\tyes\\n" ;; *) printf "admin\\tno\\n" ;; esac\n'
          + 'if l=$(lsblk -o FSTYPE -n 2>/dev/null); then printf "luks\\t%s\\n" "$(printf %s "$l" | grep -c crypto_LUKS)"; else printf "luks\\tunknown\\n"; fi\n'
          + 'u=$(id -un 2>/dev/null)\n'
          + 'if [ -n "$u" ] && command -v faillock >/dev/null 2>&1 && fo=$(faillock --user "$u" 2>/dev/null); then\n'
          + '  printf "fail\\t%s\\n" "$(printf %s "$fo" | grep -cE ":[0-9]{2}:[0-9]{2}:[0-9]{2}")"\n'
          + 'elif jo=$(journalctl -b -q -o cat -n 40 2>/dev/null); then\n'
          + '  if printf %s "$jo" | grep -qiE "authentication failure|failed password"; then printf "fail\\tjournal\\n"; else printf "fail\\tquiet\\n"; fi\n'
          + 'else printf "fail\\tunknown\\n"; fi\n'
          + 'if id -u >/dev/null 2>&1; then\n'
          + '  if id -u guest >/dev/null 2>&1; then printf "guest\\tyes\\n"; else printf "guest\\tno\\n"; fi\n'
          + 'else printf "guest\\tunknown\\n"; fi\n']
        stdout: StdioCollector {
            onStreamFinished: {
                if (idProc.again) return;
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
                    else if (k === "admin") page.idAdmin = (v === "yes");
                    else if (k === "luks") page.luksCount = v;
                    else if (k === "fail") {
                        if (v === "0")
                            page.failNote = qsTr("No failed sign-in recorded for this user in faillock this boot");
                        else if (v === "journal")
                            page.failNote = qsTr("The journal mentions a failed sign-in this boot (count not readable without extra rights)");
                        else if (v === "quiet")
                            page.failNote = qsTr("No faillock on this computer · the recent journal does not mention a failed sign-in");
                        else if (v === "unknown")
                            page.failNote = qsTr("Could not be read just now");
                        else
                            page.failNote = page.plural(v, qsTr("1 failed attempt recorded this boot"),
                                                        qsTr("%1 failed attempts recorded this boot"));
                    } else if (k === "guest") {
                        if (v === "unknown") { page.guestKnown = false; page.guestFail = true; }
                        else { page.guestExists = (v === "yes"); page.guestKnown = true; page.guestFail = false; }
                    }
                }
            }
        }
    }

    Process {
        id: guestCreate
        running: false
        // TRK-3435: pkexec resolves the program through the CALLER's PATH,
        // so the shipped-first prefix governs which copy gets elevated.
        command: ["env", page.rootPath, "/usr/bin/pkexec", "nyxus-guest-create"]
        stdout: StdioCollector {
            onStreamFinished: page.guestNote = String(this.text).trim()
        }
        onExited: idProc.fresh()
    }

    // ══ THE PAGE (suxyn batch 4, Direction A) ══════════════════════════
    // One column of rows. Every control sits in its own row's trailing slot; an action that cannot run
    // right now is not drawn greyed: its row says why in its caption and shows no button. A person's
    // account opens its own rows (administrator, password, remove) under it, so no row carries more
    // than one control.

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            artItem: Component { Item {
                SetAvatar { anchors.centerIn: parent; size: 92; initials: (page.realName !== "" ? page.realName : page.userName).slice(0, 1).toUpperCase() || "?"; source: page.faceSrc }
            } }
            title: page.realName !== "" ? page.realName : page.userName !== "" ? page.userName : qsTr("Your account")
            status: page.idFail ? qsTr("Could not be read") : page.userName === "" ? qsTr("Reading") : page.roleText
            statusTone: page.idFail ? "warn" : page.userName === "" ? "dim" : "ok"
            sub: page.idFail ? qsTr("This account could not be read just now; opening the page again tries once more") : page.userName === "" ? qsTr("Reading this account") : qsTr("A local account, signed in as %1 on %2").arg(page.userName).arg(page.hostName !== "" ? page.hostName : qsTr("this computer"))
            reads: [
                { label: qsTr("People"), value: page.usersProbed && page.users.length > 0 ? String(page.users.length) : "", pips: Math.min(8, page.users.length), pipsOn: page.adminCount, note: page.usersFail ? (page.usersProbed ? qsTr("from the last good read") : qsTr("could not be read")) : !page.usersProbed ? qsTr("Reading…") : page.adminCount === 1 ? qsTr("1 administrator") : qsTr("%1 administrators").arg(page.adminCount) },
                { label: qsTr("Guest"), value: !page.guestKnown ? (page.idFail || page.guestFail ? qsTr("Not known") : "") : page.guestExists ? qsTr("Ready") : qsTr("Off"), note: !page.guestKnown ? (page.idFail || page.guestFail ? qsTr("could not be read") : qsTr("Reading…")) : page.guestExists ? qsTr("anyone can sign in") : qsTr("only people with a password") },
                { label: qsTr("Disk"), value: !page.luksKnown ? (page.luksFail ? qsTr("Not known") : "") : Number(page.luksCount) > 0 ? qsTr("Encrypted") : qsTr("Open"), note: !page.luksKnown ? (page.luksFail ? qsTr("could not be read") : qsTr("Reading…")) : Number(page.luksCount) > 0 ? qsTr("unreadable without the key") : qsTr("readable if the drive is taken out") } ]
            note: page.faceNote
            SetButton { text: qsTr("Change picture"); icon: "img"; busy: pickFace.running || faceCopy.running || faceMove.running; onClicked: { page.faceNote = ""; pickFace.go(); } }
            SetButton { text: qsTr("Lock now"); icon: "lock"; busy: lockNow.running; onClicked: lockNow.running = true }
            SetButton { text: qsTr("Online accounts"); icon: "globe"; onClicked: Bus.openSettings("online") }
        }
    }

    // ══ SIGNED IN ══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Signed in")
        tone: page.tone
        note: qsTr("Your name, picture and machine name. Fingerprints are on Security.")

        SetRow {
            visible: !Theme.mxBleed
            title: page.realName !== "" ? page.realName
                 : (page.userName !== "" ? page.userName : qsTr("Your account"))
            sub: page.idFail ? qsTr("This account could not be read just now")
                 : page.userName === "" ? qsTr("Reading this account")
                 : qsTr("Local account · %1 · signed in as %2").arg(page.roleText).arg(page.userName)
            implicitHeight: Theme.gramRowHero
            lead: SetAvatar {
                id: avatar
                anchors.centerIn: parent
                size: 32
                initials: (page.realName !== "" ? page.realName : page.userName).slice(0, 1).toUpperCase() || "?"
                source: page.faceSrc
            }
        }

        SetRow {
            icon: "img"
            title: qsTr("Account picture")
            sub: page.faceNote !== "" ? page.faceNote
                 : page.pictures.length > 0 ? qsTr("Browse for one, or pick a recent picture below")
                                            : qsTr("Start and the flyout show this picture")

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    text: qsTr("Browse…")
                    icon: "folder"
                    tone: page.tone
                    busy: pickFace.running || faceCopy.running || faceMove.running
                    onClicked: { page.faceNote = ""; pickFace.go(); }
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s4
            visible: page.pictures.length > 0

            Repeater {
                model: page.pictures
                delegate: Item {
                    id: thumb
                    required property string modelData
                    width: 52
                    height: 52
                    // Keyboard: Tab reaches each picture, Enter or Space picks it.
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Use this picture")
                    Keys.onReturnPressed: page.setFace(thumb.modelData)
                    Keys.onEnterPressed: page.setFace(thumb.modelData)
                    Keys.onSpacePressed: page.setFace(thumb.modelData)
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r1
                        color: "transparent"
                        border.width: Theme.mxBleed && !thumbHov.hovered ? 0 : Theme.hair
                        border.color: Theme.mxBleed ? Theme.mbW
                                      : (thumbHov.hovered ? Theme.accInk
                                                          : Theme.soften(Theme.washInk, Theme.gVeil))
                    }
                    FocusRing { anchors.fill: parent; radius: Theme.r1; active: thumb.activeFocus; z: 2 }      // T-0187: the one outline (was a thicker rim)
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

        // the computer's name is renamed in About (one place for it, as Home's row does)
        SetRow {
            disc: "computer-laptop"
            title: qsTr("Computer name")
            sub: qsTr("How this computer is known on the network · renamed in About")
            valueText: page.hostName !== "" ? page.hostName : ""
            navigates: true
            onActivated: Bus.openSettings("about")
        }
    }

    // ══ PASSWORD ═══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Password")
        tone: page.tone
        note: qsTr("The system asks for an administrator password before it changes yours. The new password is never shown in a command line.")

        SetRow {
            icon: "key"
            title: qsTr("New password")
            sub: qsTr("Used to sign in, unlock and approve changes")
            Field { secret: true; hint: qsTr("New password"); text: page.pwNew; onTextChanged: page.pwNew = text }
        }

        SetRow {
            icon: "key"
            title: qsTr("Confirm new password")
            sub: page.pwNew === "" || page.pwAgain === "" ? qsTr("Type it again")
                 : (page.pwNew !== page.pwAgain ? qsTr("The two passwords do not match")
                    : (page.pwNew.length < 8 ? qsTr("They match · 8 or more characters is safer")
                                             : qsTr("They match")))
            Field { secret: true; hint: qsTr("Again"); text: page.pwAgain; onTextChanged: page.pwAgain = text }
        }

        // The action has its own row. Its button is there only when both fields agree; until then the
        // row says what is missing (no greyed button with no reason).
        SetRow {
            icon: "lock"
            title: qsTr("Change password")
            sub: page.pwNote !== "" ? page.pwNote
                 : (page.pwProblem !== "" ? page.pwProblem
                    : qsTr("Asks for an administrator password, then the new one is used to sign in and unlock"))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: (page.pwProblem === "" && page.userName !== "" && !page.usersBusy)
                             || (pwProc.running && pwProc.origin === "self")
                    text: qsTr("Change")
                    tone: page.tone
                    busy: pwProc.running && pwProc.origin === "self"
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
        }
    }

    // ══ USERS ══════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Users")
        tone: page.tone
        // every child is a row or a column of rows, each drawing its own card
        bare: true
        summary: page.usersProbed ? page.plural(page.users.length, qsTr("1 account"), qsTr("%1 accounts")) : ""
        note: qsTr("Everyone with a sign-in on this computer. Administrators can install software and change system settings. Removing an account keeps its home folder on disk.")

        SetRow {
            visible: page.usersProbed && page.users.length === 0 && !page.usersFail
            icon: "user"
            title: qsTr("No accounts found")
            sub: qsTr("No one with a sign-in was found on this computer")
        }

        // T-0242 fault 18: a dead account list is said, never worn as "0 accounts"
        SetRow {
            visible: page.usersFail
            icon: "warn"
            title: qsTr("The accounts could not be read just now")
            sub: page.usersProbed ? qsTr("The list below is from the last good read · opening the page again tries once more")
                                  : qsTr("Opening the page again tries once more")
        }

        Repeater {
            model: page.users
            delegate: ColumnLayout {
                id: ublock
                required property var modelData
                readonly property bool isMe: modelData.name === page.userName
                readonly property bool open: page.openUser === modelData.name
                readonly property string adminWhy: page.adminRefusal(modelData, !modelData.admin)
                readonly property string removeWhy: page.removeRefusal(modelData)
                Layout.fillWidth: true
                spacing: Theme.s2

                SetRow {
                    icon: "user"
                    title: (ublock.modelData.full !== "" ? ublock.modelData.full : ublock.modelData.name)
                           + (ublock.isMe ? qsTr(" (you)") : "")
                    sub: ublock.modelData.name + " · " + ublock.modelData.home
                    valueText: ublock.modelData.admin ? qsTr("Administrator") : qsTr("Standard")
                    navigates: true
                    onActivated: page.openUser = ublock.open ? "" : ublock.modelData.name
                }

                SetRow {
                    visible: ublock.open
                    icon: "key"
                    title: qsTr("Administrator")
                    sub: ublock.adminWhy !== "" ? ublock.adminWhy
                         : (ublock.modelData.admin
                            ? qsTr("Can install software and change system settings · applies from their next sign-in")
                            : qsTr("Off · can use the computer, but system changes ask an administrator"))
                    valueText: ublock.adminWhy !== "" ? (ublock.modelData.admin ? qsTr("Yes") : qsTr("No")) : ""

                    Row {   // a hidden control takes no room in the row (batch 4)
                        SetSwitch {
                            visible: ublock.adminWhy === ""
                            tone: page.tone
                            checked: ublock.modelData.admin
                            pending: adminProc.running && adminProc.who === ublock.modelData.name
                            onToggled: function (v) { page.setAdmin(ublock.modelData, v); }
                        }
                    }
                }

                SetRow {
                    visible: ublock.open && !ublock.isMe
                    icon: "key"
                    title: qsTr("Password")
                    sub: page.resetFor === ublock.modelData.name
                         ? qsTr("Type the new password twice below")
                         : qsTr("Give %1 a new password without asking for the old one").arg(ublock.modelData.name)

                    Row {   // a hidden control takes no room in the row (batch 4)
                        SetButton {
                            visible: !page.usersBusy || page.resetFor === ublock.modelData.name
                            text: page.resetFor === ublock.modelData.name ? qsTr("Cancel") : qsTr("Set password…")
                            tone: page.tone
                            busy: pwProc.running && pwProc.origin === "reset" && pwProc.target === ublock.modelData.name
                            onClicked: {
                                page.resetPw = ""; page.resetPwAgain = "";
                                page.usersNote = "";
                                page.addOpen = false;
                                page.resetFor = page.resetFor === ublock.modelData.name ? "" : ublock.modelData.name;
                            }
                        }
                    }
                }

                SetRow {
                    visible: ublock.open && page.resetFor === ublock.modelData.name
                    icon: "key"
                    title: qsTr("New password for %1").arg(ublock.modelData.name)
                    sub: qsTr("Replaces their current password")
                    Field { secret: true; hint: qsTr("Password"); text: page.resetPw; onTextChanged: page.resetPw = text }
                }
                SetRow {
                    visible: ublock.open && page.resetFor === ublock.modelData.name
                    icon: "key"
                    title: qsTr("Confirm password")
                    sub: page.resetPw === "" ? qsTr("Type it again")
                         : (page.passwordProblem(page.resetPw, page.resetPwAgain) !== ""
                            ? page.passwordProblem(page.resetPw, page.resetPwAgain) : qsTr("They match"))
                    Field { secret: true; hint: qsTr("Again"); text: page.resetPwAgain; onTextChanged: page.resetPwAgain = text }
                }
                SetRow {
                    visible: ublock.open && page.resetFor === ublock.modelData.name
                    icon: "lock"
                    title: qsTr("Set the new password")
                    sub: page.passwordProblem(page.resetPw, page.resetPwAgain) !== ""
                         ? page.passwordProblem(page.resetPw, page.resetPwAgain)
                         : qsTr("Asks for an administrator password")

                    Row {   // a hidden control takes no room in the row (batch 4)
                        SetButton {
                            visible: !page.usersBusy && page.passwordProblem(page.resetPw, page.resetPwAgain) === ""
                            text: qsTr("Set password")
                            tone: page.tone
                            onClicked: {
                                var who = page.resetFor, p = page.resetPw;
                                page.resetPw = ""; page.resetPwAgain = ""; page.resetFor = "";
                                pwProc.start(who, p, "reset");
                            }
                        }
                    }
                }

                SetRow {
                    visible: ublock.open && !ublock.isMe
                    icon: "user-minus"
                    title: qsTr("Remove %1").arg(ublock.modelData.name)
                    sub: ublock.removeWhy !== "" ? ublock.removeWhy
                         : qsTr("Their sign-in is removed · their home folder stays on disk")

                    Row {   // a hidden control takes no room in the row (batch 4)
                        SetButton {
                            visible: ublock.removeWhy === "" && (!page.usersBusy
                                     || (delProc.running && delProc.who === ublock.modelData.name))
                            text: qsTr("Remove")
                            icon: "user-minus"
                            danger: true
                            confirmText: qsTr("Remove %1 · home folder kept").arg(ublock.modelData.name)
                            busy: delProc.running && delProc.who === ublock.modelData.name
                            onClicked: page.removeUser(ublock.modelData)
                        }
                    }
                }
            }
        }

        SetRow {
            icon: "user-plus"
            title: qsTr("Add a person")
            sub: page.addOpen ? qsTr("Fill in the rows below")
                 : qsTr("A new sign-in with its own home folder · asks for an administrator password")

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: !page.usersBusy || page.addOpen
                    text: page.addOpen ? qsTr("Cancel") : qsTr("Add…")
                    icon: page.addOpen ? "" : "user-plus"
                    tone: page.tone
                    onClicked: {
                        if (page.addOpen) {
                            page.addOpen = false;
                            page.newName = ""; page.newFull = ""; page.newPw = ""; page.newPwAgain = "";
                            page.newAdmin = false;
                        } else {
                            page.usersNote = ""; page.resetFor = ""; page.addOpen = true;
                        }
                    }
                }
            }
        }

        // The add form.
        SetRow {
            visible: page.addOpen
            icon: "user"
            title: qsTr("Login name")
            sub: page.newName === "" ? qsTr("Lowercase, no spaces · for example sam")
                 : (page.userNameProblem(page.newName) !== "" ? page.userNameProblem(page.newName) : qsTr("Available"))
            Field { hint: qsTr("sam"); text: page.newName; onTextChanged: page.newName = text }
        }
        SetRow {
            visible: page.addOpen
            icon: "pen"
            title: qsTr("Full name")
            sub: qsTr("Shown on the sign-in screen (optional)")
            Field { hint: qsTr("Sam Smith"); text: page.newFull; onTextChanged: page.newFull = text }
        }
        SetRow {
            visible: page.addOpen
            icon: "key"
            title: qsTr("Password")
            sub: qsTr("They can change it later from their own Settings")
            Field { secret: true; hint: qsTr("Password"); text: page.newPw; onTextChanged: page.newPw = text }
        }
        SetRow {
            visible: page.addOpen
            icon: "key"
            title: qsTr("Confirm password")
            sub: page.newPw === "" ? qsTr("Type it again")
                 : (page.passwordProblem(page.newPw, page.newPwAgain) !== ""
                    ? page.passwordProblem(page.newPw, page.newPwAgain) : qsTr("They match"))
            Field { secret: true; hint: qsTr("Again"); text: page.newPwAgain; onTextChanged: page.newPwAgain = text }
        }
        SetRow {
            visible: page.addOpen
            icon: "user"
            title: qsTr("Administrator")
            sub: qsTr("Can install software and change system settings")
            SetSwitch {
                tone: page.tone
                checked: page.newAdmin
                onToggled: function (v) { page.newAdmin = v; }
            }
        }
        SetRow {
            visible: page.addOpen
            icon: "user-plus"
            title: qsTr("Create the account")
            sub: page.addProblem !== "" ? page.addProblem : qsTr("Asks for an administrator password")

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: (page.addProblem === "" && !page.usersBusy)
                             || addProc.running || (pwProc.running && pwProc.origin === "add")
                    text: qsTr("Create account")
                    tone: page.tone
                    busy: addProc.running || (pwProc.running && pwProc.origin === "add")
                    onClicked: page.addUser()
                }
            }
        }

        // what the last change to an account did, in the words of its outcome
        SetRow {
            visible: page.usersNote !== ""
            icon: page.usersOk ? "check" : "warn"
            title: page.usersOk ? qsTr("Done") : qsTr("Not changed")
            sub: page.usersNote
        }
    }

    // ══ THIS SESSION ═══════════════════════════════════════════════════
    SetCard {
        heading: qsTr("This session")
        tone: page.tone
        note: qsTr("Facts about the account you are in now. Administrator rights are changed under Users.")

        SetRow {
            icon: "user"
            title: qsTr("User ID")
            sub: qsTr("The number the system knows this account by")
            valueText: page.uid
        }

        SetRow {
            icon: "list"
            title: qsTr("Groups")
            sub: page.groupList.length > 0 ? page.groupList.join(", ")
                 : page.idFail ? qsTr("Could not be read just now") : qsTr("None reported")
        }

        SetRow {
            icon: "key"
            title: qsTr("Disk encryption")
            sub: !page.luksKnown ? (page.luksFail ? qsTr("Could not be read just now") : qsTr("Being read…"))
                 : Number(page.luksCount) > 0
                 ? page.plural(page.luksCount, qsTr("1 encrypted volume · set when the system was installed"),
                               qsTr("%1 encrypted volumes · set when the system was installed"))
                 : qsTr("No encrypted volumes · encryption is chosen at install")
            valueText: !page.luksKnown ? (page.luksFail ? qsTr("Not known") : "") : (Number(page.luksCount) > 0 ? qsTr("On") : qsTr("Off"))
        }

        SetRow {
            // a record, not a warning: the warning glyph stood on it even with no failure recorded
            icon: "history"
            title: qsTr("Failed sign-ins")
            sub: page.failNote !== "" ? page.failNote : page.idFail ? qsTr("Could not be read just now") : qsTr("Checking…")
        }

        SetRow {
            icon: "lock"
            title: qsTr("Lock this computer")
            sub: page.lockNote !== "" ? page.lockNote
                 : qsTr("Anyone at the keyboard needs your password · Super+L does the same")

            SetButton {
                text: qsTr("Lock now")
                tone: page.tone
                busy: lockNow.running
                onClicked: lockNow.running = true
            }
        }
    }

    // ══ GUEST ══════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Guest")
        tone: page.tone
        note: qsTr("A limited second account that is not an administrator. It appears in the sign-in list; there is no automatic sign-in.")

        SetRow {
            icon: "user"
            title: qsTr("Guest account")
            sub: page.guestNote !== "" ? page.guestNote
                 : !page.guestKnown
                 ? (page.idFail || page.guestFail ? qsTr("Whether a guest account exists could not be read just now")
                                                  : qsTr("Being read…"))
                 : (page.guestExists
                    ? qsTr("Sign in to it from the user list")
                    : qsTr("A limited account for visitors · not an administrator · asks for your password"))
            valueText: page.guestKnown && page.guestExists ? qsTr("Created")
                       : !page.guestKnown && (page.idFail || page.guestFail) ? qsTr("Not known") : ""

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    // T-0242 fault 18: never offered while whether a guest exists is unknown
                    visible: page.guestKnown && !page.guestExists
                    text: qsTr("Create")
                    icon: "user-plus"
                    tone: page.tone
                    busy: guestCreate.running
                    onClicked: guestCreate.running = true
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone

        SetRow {
            icon: "shield"
            title: qsTr("Security")
            sub: qsTr("Fingerprint report, encryption and firmware")
            navigates: true
            onActivated: Bus.openSettings("security")
        }

        SetRow {
            icon: "lock"
            title: qsTr("Lock screen")
            sub: qsTr("What shows while the screen is locked")
            navigates: true
            onActivated: Bus.openSettings("screenlock")
        }

        SetRow {
            icon: "moon"
            title: qsTr("Keep awake")
            sub: qsTr("When the screen locks by itself")
            navigates: true
            onActivated: Bus.openSettings("idle")
        }

        SetRow {
            icon: "clock"
            title: qsTr("Date & time")
            sub: qsTr("Time zone and clock format")
            navigates: true
            onActivated: Bus.openSettings("datetime")
        }
    }
}
