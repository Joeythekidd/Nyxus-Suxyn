#!/usr/bin/env python3
"""T-0142: words from outside are drawn on the lock screen as they are, never as markup.

    python3 tests/test_t0142_lock_plain_text.py                     everything (about half a minute)
    ... --tree DIR                                                  the same questions about another quickshell/ tree
    ... --tree DIR --shots OUT                                      no questions: pictures with ordinary words, to compare

A QML Text with no textFormat draws a string that looks like HTML as HTML, pictures included. On the lock screen that
string can be a notification, a song title, the weather, a PAM message or the host name.

The live part runs the real Lock.qml, LockNotes.qml and LockMedia.qml in bwrap with no network, no D-Bus and no display
(Qt's offscreen platform), and never sends a password. Stand-ins: the compositor's lock window (WlSessionLock), one
made-up player in MediaSource.qml's list, and files and scripts that give the made-up words. It then runs once more with
the textFormat lines taken out, to show that it would see the fault.
"""
import json, os, pathlib, re, shutil, struct, subprocess, sys, tempfile, zlib

REPO = pathlib.Path(__file__).resolve().parent.parent
FILES = ("Lock.qml", "LockNotes.qml", "LockMedia.qml")
fails = []

def arg(name):
    return pathlib.Path(sys.argv[sys.argv.index(name) + 1]).resolve() if name in sys.argv else None
QS, SHOTS = arg("--tree") or REPO / "quickshell", arg("--shots")

def ok(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond: fails.append(what)

def real(tool):
    """The real program: under run-tests.sh the first one on PATH may be a stand-in that prints TRIPWIRE."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) + ["/usr/bin"]:
        p = os.path.join(d or ".", tool)
        if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
    return None

# ── the files ────────────────────────────────────────────────────────────────────────────────────────────────────────
# The Texts that may go without the line: every word in them is this shell's own. A new Text either says PlainText or is
# read by a person and added here. (MbT and MbHot say PlainText themselves.)
OWN_WORDS = {
    "Lock.qml": ["chrome.net.toUpperCase()", "chrome.battery", "Qt.formatDateTime(clockSource.date, Prefs.timeFmt)",
                 'Qt.formatDateTime(clockSource.date, "dddd d MMMM").toLowerCase()', 'qsTr("weather arrives with the network")',
                 'lock.pinMode ? qsTr("PIN") : qsTr("Password")', 'qsTr("CAPS")', 'lock.pinMode ? qsTr("use password") : qsTr("use PIN")',
                 'reveal.checked ? qsTr("hide") : qsTr("show")', 'lock.busy ? qsTr("CHECKING") : qsTr("UNLOCK")'],
    "LockNotes.qml": ['notes.overflow === 1 ? qsTr("and 1 more") : "and " + notes.overflow + " more"'],
    "LockMedia.qml": ['qsTr("UNLOCK")', 'media.playing ? qsTr("PLAYING") : qsTr("PAUSED")', "media.fmt(media.pos)",
                      'media.bleed ? "-" + media.fmt(media.len - Math.min(media.len, Math.floor(media.pos))) : media.fmt(media.len)'],
}
LINE = re.compile(r"(?m)^[ \t]*textFormat: Text\.PlainText\n")

def texts(src):
    """(the text: expression, the textFormat or "") of every Text { } in a file, comments left out."""
    src = re.sub(r"(?m)^\s*//.*$|(?<=\s)//(?=\s).*$", "", src)
    out = []
    for m in re.finditer(r"(?m)^([ \t]*)Text \{$", src):
        end = src.index("\n" + m.group(1) + "}", m.end())
        body = src[m.end():end]
        t = re.search(r"(?m)^\s*text:\s*((?:.*,\n)*.*(?:\n\s*[?:+].*)*)", body)
        f = re.search(r"(?m)^\s*textFormat:\s*(.*)$", body)
        out.append((" ".join(t.group(1).split()), f.group(1).strip() if f else ""))
    return out

def t_files():
    print("the files")
    for name in FILES:
        src = (QS / name).read_text()
        found = texts(src)
        ok(len(found) == len(re.findall(r"(?m)^\s*Text\s*\{", src)) > 0, "%s: all %d Texts were read" % (name, len(found)))
        bare = sorted(t for t, f in found if f != "Text.PlainText")
        ok(bare == sorted(OWN_WORDS[name]), "%s: only Texts with words of our own go without PlainText%s"
           % (name, "".join("\n         " + b for b in bare if b not in OWN_WORDS[name])))
    ok(all("textFormat: Text.PlainText" in (QS / f).read_text() for f in ("MbT.qml", "MbHot.qml")), "MbT and MbHot, which the lock also uses, say it themselves")

# ── the real lock screen ─────────────────────────────────────────────────────────────────────────────────────────────
MARK = '<b>%s</b><img src="file:///w/pic.png" width="24" height="24">'
WORDS = {   # name: (ordinary words, the face of the card it is on)
    "app": ("Mail", "login"), "summary": ("Dinner on Friday", "login"), "body": ("Seven o'clock, at the usual place & bring a coat", "login"),
    "big": ("21°", "login"), "line": ("light rain, wind 12 km/h", "login"), "sub": ("feels like 19°", "login"), "daily": ("light rain · 21°", "login"),
    "host": ("workshop", "login"), "user": ("sam", "login"), "message": ("the reader is busy", "login"),
    "player": ("Player", "media"), "title": ("Night Train (Live) - 2 < 3", "media"), "artist": ("The Quiet Hours", "media"), "album": ("Slow Rooms", "media"),
}
FAKE_LOCK = """import QtQuick
import Quickshell
Scope {
    id: root
    property bool locked: false
    readonly property bool secure: root.locked
    property Component surface: null
    readonly property Item view: ld.item
    signal lockStateChanged()
    onLockedChanged: root.lockStateChanged()
    FloatingWindow { visible: true; implicitWidth: 1920; implicitHeight: 1080
        Loader { id: ld; anchors.fill: parent; active: root.locked; sourceComponent: root.surface } }
}
"""
DRIVER = """import QtQuick
import Quickshell
ShellRoot {
    id: root
    Lock { id: lock }
    Text { id: plain; visible: false; textFormat: Text.PlainText }
    readonly property string message: %s
    function all(it, out) {
        if (!it || !it.visible) return out;
        if (it.textFormat !== undefined && it.font !== undefined && it.text !== "") out.push(it);
        for (var i = 0; i < it.children.length; ++i) root.all(it.children[i], out);
        return out;
    }
    // what each Text holds, how wide it is, and how wide the same characters are when they are drawn as they are
    function read(face) {
        var rows = root.all(lock.zzLock.view, []).map(t => {
            plain.font = t.font; plain.renderType = t.renderType; plain.text = t.text;
            return { text: t.text, plain: t.textFormat === Text.PlainText, wide: Math.round(t.implicitWidth), literal: Math.round(plain.implicitWidth + t.leftPadding + t.rightPadding) };
        });
        console.log("ZZ " + JSON.stringify({ face: face, rows: rows }));
    }
    function shot(face, then) { lock.zzLock.view.grabToImage(r => { r.saveToFile("/w/shots/" + face + ".png"); then(); }); }
    Component.onCompleted: { lock.engage(); a.start(); }
    Timer { id: a; interval: 3500; onTriggered: { root.read("media"); root.shot("media", () => {
        lock.showLogin = true; lock.authError = false; lock.authMessage = root.message; b.start(); }); } }
    Timer { id: b; interval: 2500; onTriggered: { root.read("login"); root.shot("login", () => { console.log("ZZ done"); Qt.quit(); }); } }
}
"""
PLAYERS = "        (Mpris.players && Mpris.players.values) ? Mpris.players.values : []\n"

def png(w, h, rgb):
    chunk = lambda k, d: struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress((b"\0" + bytes(rgb) * w) * h)) + chunk(b"IEND", b"")

def green(path):
    """How many pixels of the made-up picture's own colour are in a saved picture."""
    d = path.read_bytes(); at, raw = 8, b""
    while at < len(d):
        n, k = struct.unpack(">I4s", d[at:at + 8])
        if k == b"IHDR": w, h, depth, kind = struct.unpack(">IIBB", d[at + 8:at + 18])
        if k == b"IDAT": raw += d[at + 8:at + 8 + n]
        at += n + 12
    assert depth == 8 and kind in (2, 6); bpp = 3 if kind == 2 else 4
    raw = zlib.decompress(raw); line = w * bpp; prev = bytearray(line); count = 0
    for y in range(h):
        f, cur = raw[y * (line + 1)], bytearray(raw[y * (line + 1) + 1:(y + 1) * (line + 1)])
        if f == 1:
            for i in range(bpp, line): cur[i] = (cur[i] + cur[i - bpp]) & 255
        elif f == 2:
            cur = bytearray((a + b) & 255 for a, b in zip(cur, prev))
        elif f == 3:
            for i in range(line): cur[i] = (cur[i] + (((cur[i - bpp] if i >= bpp else 0) + prev[i]) >> 1)) & 255
        elif f == 4:
            for i in range(line):
                a, b, c = (cur[i - bpp] if i >= bpp else 0), prev[i], (prev[i - bpp] if i >= bpp else 0)
                p = a + b - c; pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                cur[i] = (cur[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        prev = cur
        if b"\x00\xff\x00" in cur: count += sum(1 for x in range(0, line, bpp) if cur[x:x + 3] == b"\x00\xff\x00")
    return count

def run(words, bleed, strip=False, keep=None):
    """The lock screen with these words. Gives back {face: rows}, {face: green pixels}, the log."""
    W = pathlib.Path(tempfile.mkdtemp(prefix="t142-"))
    try:
        t = W / "tree"; shutil.copytree(QS, t, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", "tests"))
        if strip:
            for f in FILES: (t / f).write_text(LINE.sub("", (t / f).read_text()))
        def swap(name, *pairs):
            src = (t / name).read_text()
            for a, b in pairs:
                assert src.count(a) == 1, (name, a, src.count(a)); src = src.replace(a, b)
            (t / name).write_text(src)
        swap("Lock.qml", ("    id: lock\n", "    id: lock\n    property alias zzLock: sessionLock\n"), ("    WlSessionLock {\n", "    ZzLock {\n"),
             ("surface: WlSessionLockSurface {\n", "surface: ZzSurface {\n"))
        # not playing, at 0:42 of 3:05: nothing on the media face moves
        player = dict(trackTitle=words["title"], trackArtist=words["artist"], trackAlbum=words["album"], trackArtUrl="", identity=words["player"], desktopEntry="", dbusName="x",
                      isPlaying=False, canControl=True, canTogglePlaying=True, canGoNext=True, canGoPrevious=True, canSeek=False, lengthSupported=True, length=185, positionSupported=True, position=42)
        swap("MediaSource.qml", (PLAYERS, "        [%s]\n" % json.dumps(player)))
        (t / "ZzLock.qml").write_text(FAKE_LOCK); (t / "ZzSurface.qml").write_text("import QtQuick\nRectangle { }\n")
        with open(t / "qmldir", "a") as f: f.write("\nZzLock 1.0 ZzLock.qml\nZzSurface 1.0 ZzSurface.qml\n")
        (t / "zz.qml").write_text(DRIVER % json.dumps(words["message"]))
        weather = W / "h/.cache/nyxus/lockweather"
        for d in ("h/.config/nyxus", "r", "shots", "bin", "pam.d"): (W / d).mkdir(parents=True)
        weather.mkdir(parents=True); (W / "r").chmod(0o700)
        (W / "h/.config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5, "theme_bleed": bleed}))
        for k, v in dict(cond="rain", big=words["big"], line=words["line"], sub=words["sub"], sunrise="420", sunset="1000").items(): (weather / k).write_text(v)
        (W / "r/nyxus-lock-notes-zz.json").write_text(json.dumps([{"appName": words["app"], "summary": words["summary"], "body": words["body"], "urgency": 1, "ts": 0}]))
        (W / "daily").write_text(words["daily"]); (W / "hostname").write_text(words["host"] + "\n"); (W / "pic.png").write_bytes(png(24, 24, (0, 255, 0)))
        (W / "bin/nyxus-lock-weather").write_text('#!/bin/sh\n[ "$1" = header ] && cat /w/daily\nexit 0\n'); (W / "bin/nyxus-lock-weather").chmod(0o755)
        (W / "pam.d/other").write_text("auth required pam_deny.so\n")
        # /w cannot be made on a read-only root: the whole of it is rebuilt from the top folders
        cmd = [real("bwrap")]
        for e in sorted(os.listdir("/")):
            if e in ("proc", "dev", "run", "tmp", "home", "root", "mnt", "media", "boot", "lost+found", "w"): continue
            p = "/" + e
            cmd += ["--symlink", os.readlink(p), p] if os.path.islink(p) else ["--ro-bind", p, p] if os.path.isdir(p) else []
        cmd += ["--dev", "/dev", "--proc", "/proc", "--tmpfs", "/run", "--tmpfs", "/tmp", "--bind", str(W), "/w", "--ro-bind", str(W / "pam.d"), "/etc/pam.d",
                "--ro-bind", str(W / "hostname"), "/etc/hostname", "--tmpfs", "/usr/local", "--unshare-net", "--unshare-pid", "--unshare-ipc", "--die-with-parent", "--new-session", "--clearenv"]
        for k, v in dict(PATH="/w/bin:/usr/bin", HOME="/w/h", USER=words["user"], XDG_RUNTIME_DIR="/w/r", WAYLAND_DISPLAY="zz", LANG="C.UTF-8", TZ="UTC", QT_QPA_PLATFORM="offscreen",
                         QT_QUICK_BACKEND="software", NYXUS_SHELL_ROLE="lock", NYXUS_BEAT_OFF="1", NYXUS_LOOK_SOCK="/w/no-look.sock", NYXUS_LOOK_FILE="/w/no-look").items(): cmd += ["--setenv", k, v]
        try: log = subprocess.run(cmd + ["timeout", "-k", "3", "50", real("qs"), "-p", "/w/tree/zz.qml"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=70).stdout
        except subprocess.TimeoutExpired as e: log = str(e.stdout)
        got = [json.loads(l.split("ZZ ", 1)[1]) for l in log.splitlines() if "ZZ {" in l]
        shots = {p.stem: p for p in (W / "shots").glob("*.png")}
        if keep:
            keep.mkdir(parents=True, exist_ok=True); (keep / "log.txt").write_text(log)
            for p in shots.values(): shutil.copy(p, keep)
        return {g["face"]: g["rows"] for g in got}, {k: green(p) for k, p in shots.items()}, log
    finally: shutil.rmtree(W, ignore_errors=True)

FATAL = re.compile(r"is not a type|unavailable|Failed to load|ReferenceError|TypeError|is not defined|Cannot assign|Non-existent attached|Syntax ?Error|Invalid property assignment")

def t_live():
    print("the real lock screen, in a box")
    if not real("bwrap") or not real("qs"): print("  SKIP bwrap or qs is not installed"); return
    bad = {k: MARK % k.upper() for k in WORDS}
    for name, bleed, strip in (("the look with theme_bleed off", False, False), ("the look with theme_bleed on", True, False), ("control: the textFormat lines taken out", False, True)):
        print(" " + name)
        faces, pics, log = run(bad, bleed, strip)
        ok(set(faces) == set(pics) == {"media", "login"}, "both faces of the card were read and drawn")
        if set(faces) != {"media", "login"}: print("\n".join(log.splitlines()[-25:])); continue
        errors = [l for l in log.splitlines() if "ZZ " not in l and FATAL.search(l)]
        ok(not errors, "it loads with no QML error%s" % "".join("\n         " + e[:200] for e in errors[:6]))
        seen_markup = 0
        for key, (_, face) in WORDS.items():
            if key == "user": continue
            rows = [r for r in faces[face] if key.upper() + "</B>" in r["text"].upper()]
            if key == "album" and not bleed: ok(not rows, "album: not on this look"); continue
            drawn = [r for r in rows if r["wide"] < r["literal"] - 8]
            if strip: seen_markup += bool(rows) and len(drawn) == len(rows); continue
            ok(bool(rows) and not drawn and all(r["plain"] for r in rows), "%s: every character is drawn as it is%s" % (key, "" if rows and not drawn else " " + json.dumps(rows)))
        if strip:
            ok(seen_markup == len(WORDS) - 2, "all %d outside strings are then drawn as markup (%d)" % (len(WORDS) - 2, seen_markup))
            ok(pics["media"] >= 300 and pics["login"] >= 300, "and the picture they name is on the screen (%s green pixels)" % pics)
        else:
            user = [r for r in faces["login"] if r["text"] == bad["user"]]
            ok(bool(user) and all(r["plain"] and r["wide"] >= r["literal"] - 8 for r in user), "user: every character is drawn as it is")
            ok(pics == {"media": 0, "login": 0}, "the picture they name is nowhere on the screen (%s green pixels)" % pics)

if SHOTS:
    for sub, bleed in (("bleed-off", False), ("bleed-on", True)): run({k: v[0] for k, v in WORDS.items()}, bleed, keep=SHOTS / sub)
    print("pictures in the folder given"); sys.exit(0)
t_files(); t_live()
print("\ntest_t0142_lock_plain_text: %s" % ("PASS" if not fails else "FAIL (%d)" % len(fails)))
sys.exit(1 if fails else 0)
