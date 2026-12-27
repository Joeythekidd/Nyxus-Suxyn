"""T-0165: the small signs are in their own strong colours, from one source, and the tray dresses a plain mark.

Owner, 2026-12-23, shown the bar's small signs in white and in strong colour: "yes thats better perfct", and "anywhere
those little icons are they will be the same throughout my system".

  1. the source   LookIcons.qml, loaded headless: which file of the theme and which tones each sign uses in each state
                  (Wi-Fi strength, off, no network; Bluetooth on, off; sound high to muted; the battery's steps, low,
                  critical, charging), that a state is never told by colour alone, the lit tones, the device signs,
                  and that "White app icons" and Magma turn colour off.
  2. one painter  the bar's status row, the Control Center and the volume and brightness pop-up draw a sign through
                  LookIcons.Sign and ask for it by the same names: the same state is the same sign in all three.
  3. the tray     the real Bar in a sealed headless session with a stand-in tray: white pixels become the app's own
                  icon (by desktop entry), a picture with a state in it stays, so does an item with no entry or a bad
                  name, two apps get each its own, a name that means a device is the theme's sign of it, the mirror
                  shows what its icon shows, and with "White app icons" on everything is what the app sent.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0165_small_icons.py
"""
import json
import os
import re
import resource
import shutil
import struct
import subprocess
import tempfile
import unittest
import urllib.parse
import zlib
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
THEME = REPO / "icons" / "nyxus-4k"


def code(rel):
    """The file without its // comments, so a rule named in a note is not taken for the rule."""
    return "\n".join(re.sub(r"(^|\s)//.*$", "", ln).rstrip() for ln in (QS / rel).read_text(encoding="utf-8").splitlines())


def block(text, opener):
    i = text.index(opener)
    i = text.index("{", i)
    depth, j = 0, i
    while True:
        depth += {"{": 1, "}": -1}.get(text[j], 0)
        if depth == 0:
            return text[i:j + 1]
        j += 1


def real(tool):
    """The tool itself, past a stand-in scripts/run-tests.sh may have put first on PATH (as tests/test_t0156_quiet_bar_hover.py does)."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


def file_tones(name):
    """What the theme's own colour file of a status icon says: [(tone, opacity)] per path, in order."""
    p = THEME / "scalable/status" / (name + ".svg")
    return [(m.group(1), float(m.group(3) or 1)) for m in
            re.finditer(r'<path [^>]*?fill="url\(#(\w)\)"( fill-rule="evenodd")?(?: opacity="([\d.]+)")?', p.read_text(encoding="utf-8"))]


def png(path, pixels, size=22):
    """A tiny RGBA picture: pixels(x, y) -> (r, g, b, a)."""
    raw = b"".join(b"\x00" + b"".join(bytes(pixels(x, y)) for x in range(size)) for y in range(size))
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    Path(path).write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
                           + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def mark(x, y):                # a plain white mark, soft at its edge: what an app sends for the host to dress
    d = abs(x - 10.5) + abs(y - 10.5)
    return (255, 255, 255, 255 if d < 8 else 120 if d < 9 else 0)


def mark_with_dot(x, y):       # the same mark with a red dot: unread, recording
    return (235, 40, 50, 255) if (x - 17) ** 2 + (y - 5) ** 2 <= 9 else mark(x, y)


def logo(x, y):                # an app's own coloured icon
    return (217, 119, 87, 255) if 2 <= x < 20 and 2 <= y < 20 else (0, 0, 0, 0)


PROBE = r"""
import Quickshell
import QtQuick
ShellRoot {
    function px(fn) { var a = []; for (var i = 0; i < 22 * 22; i++) { var p = fn(i %% 22, Math.floor(i / 22)); a.push(p[0], p[1], p[2], p[3]); } return a; }
    function ask(tag) {
        var o = { colour: LookIcons.colour, wifi: {}, vol: {}, batt: {}, tint: {}, sign: {}, house: {}, thing: {}, word: {}, app: {}, plain: {} };
        var w = %(wifi)s;
        for (var i = 0; i < w.length; i++) o.wifi[w[i][0]] = LookIcons.wifiName(w[i][1], w[i][2], w[i][3]);
        var v = %(vol)s;
        for (var j = 0; j < v.length; j++) o.vol[v[j][0]] = LookIcons.volumeName(v[j][1], v[j][2]);
        for (var b = 0; b <= 100; b++) { o.batt[b] = LookIcons.batteryName(b, false); o.batt[b + "c"] = LookIcons.batteryName(b, true); }
        var names = %(names)s;
        for (var n = 0; n < names.length; n++) {
            var t = LookIcons.tint(names[n]);
            o.tint[names[n]] = t === null ? null : t.map(function (g) { return [g[3], g[1], g[2], g[0].length]; });
            o.sign[names[n]] = LookIcons.sign(names[n]) !== null;
        }
        for (var h in LookIcons.houseSign) o.house[h] = LookIcons.signName(h);
        o.houseOdd = [LookIcons.signName("night"), LookIcons.signName(""), LookIcons.signName("constructor"), LookIcons.signName(undefined)];
        o.stops = { rest: ["P", "E", "S", "A", "R"].map(function (k) { return [0, 1, 2].map(function (i) { return LookIcons.stop(k, i, false, 1); }); }),
                    lit: ["P", "E", "S", "A", "R"].map(function (k) { return [0, 1, 2].map(function (i) { return LookIcons.stop(k, i, true, 1); }); }),
                    dim: LookIcons.stop("P", 1, false, 0.4), odd: [LookIcons.stop("zz", 1, false, 1), LookIcons.stop("constructor", 7, false, 2), LookIcons.stop("S", 1, false)] };
        var things = %(things)s;
        o.thing = things.map(function (n) { return LookIcons.thingName(n); });      // a list: "__proto__" is no key to write under
        o.thingOdd = [LookIcons.thingName(undefined), LookIcons.thingName(null), LookIcons.thingName(42)];
        o.svg = { phone: LookIcons.thingSvg("phone", false), phoneLit: LookIcons.thingSvg("phone", true), none: LookIcons.thingSvg("zz-none", false),
                  proto: LookIcons.thingSvg("constructor", false), url: LookIcons.thing("input-keyboard", false), urlNone: LookIcons.thing("zz", false) };
        var words = %(words)s;
        for (var q = 0; q < words.length; q++) o.word[q] = LookIcons.trayWord(words[q]);
        var ents = %(ents)s, asks = %(asks)s;
        for (var a = 0; a < asks.length; a++) o.app[asks[a][0]] = LookIcons.appIconOf(asks[a][3] === undefined ? ents : asks[a][3], asks[a][1], asks[a][2]);
        function white(x, y) { var d = Math.abs(x - 10.5) + Math.abs(y - 10.5); return [255, 255, 255, d < 8 ? 255 : d < 9 ? 120 : 0]; }
        o.plain.white = LookIcons.plainPicture(px(white), 22 * 22 * 4);
        o.plain.black = LookIcons.plainPicture(px(function (x, y) { var p = white(x, y); return [20, 20, 20, p[3]]; }), 22 * 22 * 4);
        o.plain.grey = LookIcons.plainPicture(px(function (x, y) { var p = white(x, y); return [200, 204, 198, p[3]]; }), 22 * 22 * 4);
        o.plain.dot = LookIcons.plainPicture(px(function (x, y) { return (x - 17) * (x - 17) + (y - 5) * (y - 5) <= 9 ? [235, 40, 50, 255] : white(x, y); }), 22 * 22 * 4);
        o.plain.faintDot = LookIcons.plainPicture(px(function (x, y) { return x === 20 && y === 2 ? [255, 60, 60, 255] : white(x, y); }), 22 * 22 * 4);
        o.plain.logo = LookIcons.plainPicture(px(function (x, y) { return [217, 119, 87, 255]; }), 22 * 22 * 4);
        o.plain.twoTone = LookIcons.plainPicture(px(function (x, y) { return x < 11 ? [255, 255, 255, 255] : [0, 0, 0, 255]; }), 22 * 22 * 4);
        o.plain.empty = LookIcons.plainPicture(px(function (x, y) { return [255, 255, 255, 0]; }), 22 * 22 * 4);
        o.plain.speck = LookIcons.plainPicture(px(function (x, y) { return [255, 255, 255, x < 3 && y < 3 ? 255 : 0]; }), 22 * 22 * 4);
        o.plain.odd = [LookIcons.plainPicture(null, 40), LookIcons.plainPicture([], 400), LookIcons.plainPicture(undefined, undefined), LookIcons.plainPicture([255, 255], 2)];
        console.log("PROBE|" + tag + "|" + JSON.stringify(o) + "|END");
    }
    Component.onCompleted: {
        ask("colour");
        Theme.whiteIcons = true; ask("white"); Theme.whiteIcons = false;
        Theme.lookMagma = true; ask("magma"); Theme.lookMagma = false;
        Qt.quit();
    }
}
"""

WIFI = [["off", False, True, 80], ["none", True, False, 0], ["cable", True, False, 90], ["w0", True, True, 0], ["w10", True, True, 10], ["w29", True, True, 29],
        ["w30", True, True, 30], ["w54", True, True, 54], ["w55", True, True, 55], ["w77", True, True, 77], ["w78", True, True, 78], ["w100", True, True, 100]]
VOL = [["muted", 0.8, True], ["v0", 0.0, False], ["v33", 0.33, False], ["v34", 0.34, False], ["v66", 0.66, False], ["v67", 0.67, False], ["v100", 1.0, False]]
THINGS = ["input-keyboard-symbolic", "input-keyboard", "INPUT-KEYBOARD-SYMBOLIC", "kdeconnectindicatordark", "kdeconnect-tray-symbolic", "phone-symbolic",
          "smartphone", "drive-removable-media", "media-removable", "fcitx", "fcitx-kbd", "fcitx-pinyin", "fcitx-mozc", "printer", "nyxus-files",
          "audio-volume-high-symbolic", "", "constructor", "tostring", "__proto__", "hasownproperty", "../../etc/passwd", "a b", "<svg onload=x>",
          "phone;rm", "x" * 400, "-symbolic", "phone-symbolic-symbolic"]
WORDS = ["Claude_status_icon_1", "KDE Connect Indicator", "Fcitx", "chrome_status_icon_12", "nm-applet", "Signal-tray", "", "x" * 400,
         "telegram_desktop_tray_icon", "blueman-applet", "org.kde.StatusNotifierItem-1234-1",
         "chromium_status_icon_1", "electron", "Electron33", "steam_app_12345", "steam", "python3.14", "java", "wine64-preloader", "sni_7", ":1.84",
         "appindicator", "indicator", "tray", "status", "chromium-browser", "snapp indicator"]
ENTS = [{"id": "claude-desktop", "name": "Claude", "icon": "/opt/claude/claude.png", "startupClass": "com.anthropic.Claude"},
        {"id": "org.signal.Signal", "name": "Signal", "icon": "signal-desktop", "startupClass": "signal"},
        {"id": "notes", "name": "Paper", "icon": "notes-by-id", "startupClass": ""},
        {"id": "org.example.Jot", "name": "Notes", "icon": "notes-by-name", "startupClass": ""},
        {"id": "org.one.Alpha", "name": "Twin", "icon": "twin-one", "startupClass": ""},
        {"id": "org.two.Beta", "name": "Twin", "icon": "twin-two", "startupClass": ""},
        {"id": "org.kde.kdeconnect.app", "name": "KDE Connect", "icon": "kdeconnect", "startupClass": ""},
        {"id": "org.kde.kdeconnect.daemon", "name": "KDE Connect", "icon": "kdeconnect", "startupClass": ""},
        {"id": "no-icon", "name": "Bare", "icon": "", "startupClass": ""},
        # VER-0399: programs built on Chromium send "chrome_status_icon_N"; Chrome from Flathub answered for all of them
        {"id": "com.google.Chrome", "name": "Google Chrome", "icon": "com.google.Chrome", "startupClass": "google-chrome"},
        {"id": "com.discordapp.Discord", "name": "Discord", "icon": "com.discordapp.Discord", "startupClass": "discord"},
        {"id": "chromium", "name": "Chromium", "icon": "chromium", "startupClass": "chromium"},
        {"id": "electron33", "name": "Electron 33", "icon": "electron33", "startupClass": "electron"},
        {"id": "org.gnome.Nautilus", "name": "Files", "icon": "org.gnome.Nautilus", "startupClass": ""},
        {"id": "com.dropbox.Client", "name": "Dropbox", "icon": "dropbox", "startupClass": ""},
        {"id": "steam", "name": "Steam", "icon": "steam", "startupClass": ""},
        {"id": "python3", "name": "Python", "icon": "python", "startupClass": ""},
        None]
HOUSE = [{"id": "nyxus-files", "name": "Files", "icon": "nyxus-files", "startupClass": ""},
         {"id": "nyxus-calendar", "name": "Calendar", "icon": "nyxus-calendar", "startupClass": ""},
         {"id": "nyxus-clock", "name": "Clock", "icon": "nyxus-clock", "startupClass": ""},
         {"id": "nyxus-settings", "name": "Settings", "icon": "nyxus-settings", "startupClass": ""},
         {"id": "twin-a", "name": "Twin Name", "icon": "twin", "startupClass": ""}, {"id": "twin-b", "name": "Twin Name", "icon": "twin", "startupClass": ""},
         {"id": "claude-desktop", "name": "Claude", "icon": "/opt/claude/claude.png", "startupClass": "Claude"}]
ACME = HOUSE + [{"id": "com.acme.Sync", "name": "Acme Sync", "icon": "acme-sync", "startupClass": ""}]
ASKS = [["claude", "Claude_status_icon_1", ""], ["signal", "signal", "Signal"], ["byTitle", "sni_7", "Signal"], ["byClass", "com.anthropic.Claude", ""],
        ["idWins", "notes", ""], ["ambiguous", "twin", ""], ["sameIcon", "KDE Connect Indicator", ""], ["none", "nobody_status_icon_1", "Nobody"],
        ["bare", "bare", ""], ["empty", "", ""], ["oneLetter", "c", ""], ["path", "../../etc/passwd", "../x"], ["regex", ".*", "[a-"],
        ["proto", "constructor", "__proto__"], ["long", "x" * 400, "y" * 400], ["noEntries", "claude", "", None], ["emptyEntries", "claude", "", []],
        ["undef", None, None],
        # the verdict's inputs: a toolkit's own word is no name of an app
        ["chromeBare", "chrome_status_icon_1", ""], ["chromeDiscord", "chrome_status_icon_1", "Discord - 3 unread"], ["chromeItself", "chrome_status_icon_1", "Google Chrome"],
        ["chromeWord", "chrome", ""], ["chromiumWord", "chromium_status_icon_2", ""], ["electronWord", "electron", ""], ["electronN", "electron33", ""],
        ["steamGame", "steam_app_12345", ""], ["steamItself", "steam", ""], ["pythonWord", "python3", ""], ["javaWord", "java", "Electron"],
        ["genericTitle", "chrome_status_icon_1", "Chromium"], ["twoApps", "chrome_status_icon_1", "Files - Dropbox"], ["titleOnly", "", "Signal"],
        ["titlePart", "electron", "Signal \u2014 2 new"],
        # an id that names something else: the title is not asked
        ["filesTitle", "acme-sync", "Files"], ["idNamesOther", "nobody_status_icon_1", "Discord"], ["claudeKeeps", "Claude_status_icon_1", "Files"],
        # VER-0409: with a toolkit's word for an id only the WHOLE title may name an app, and never an everyday name.
        # The house's own entries, and no Dropbox entry at all.
        ["partFiles", "chrome_status_icon_1", "Acme Sync - Files", HOUSE], ["partCalendar", "chrome_status_icon_1", "Acme | Calendar", HOUSE],
        ["partNoDropbox", "chrome_status_icon_1", "Files - Dropbox", HOUSE], ["partClock", "chrome_status_icon_1", "3 new - Clock", HOUSE],
        ["wholeEveryday", "chrome_status_icon_1", "Files", HOUSE], ["emptyIdEveryday", "", "Calendar", HOUSE], ["wholeSettings", "electron", "Settings", HOUSE],
        ["wholeNamed", "chrome_status_icon_1", "Acme Sync", ACME], ["wholeTwin", "", "Twin Name", HOUSE], ["claudeHouse", "Claude_status_icon_1", "Files", HOUSE]]


def our_entries():
    """Every desktop entry the system ships for its own apps (applications/nyxus-*.desktop), as the shell sees one."""
    out = []
    for f in sorted((REPO / "applications").glob("nyxus-*.desktop")):
        got = dict(re.findall(r"^(Name|Icon|StartupWMClass)=(.*)$", f.read_text(encoding="utf-8"), re.M)[::-1])
        if got.get("Icon"):
            out.append({"id": f.stem, "name": got.get("Name", f.stem), "icon": got["Icon"], "startupClass": got.get("StartupWMClass", "")})
    return out


OURS = our_entries()
OURS_BESIDE = OURS + [{"id": "com.anthropic.Claude", "name": "Claude", "icon": "/opt/claude/claude.png", "startupClass": "Claude"},
                      {"id": "com.discordapp.Discord", "name": "Discord", "icon": "discord", "startupClass": "discord"},
                      {"id": "steam", "name": "Steam", "icon": "steam", "startupClass": "steam"},
                      {"id": "org.keepassxc.KeePassXC", "name": "KeePassXC", "icon": "keepassxc", "startupClass": "keepassxc"},
                      {"id": "com.slack.Slack", "name": "Slack", "icon": "slack", "startupClass": "Slack"},
                      {"id": "com.spotify.Client", "name": "Spotify", "icon": "spotify-client", "startupClass": "spotify"},
                      {"id": "org.telegram.desktop", "name": "Telegram", "icon": "telegram", "startupClass": "TelegramDesktop"}]
OURS_BY_NAME = []     # asks that must leave the item its own picture
for _i, _e in enumerate(OURS):
    _short = _e["id"][len("nyxus-"):]
    for _j, _word in enumerate(sorted({_e["name"], _e["name"].lower(), _short, _e["icon"][len("nyxus-"):] if _e["icon"].startswith("nyxus-") else _short})):
        OURS_BY_NAME.append(["oursTitle%d_%d" % (_i, _j), "chrome_status_icon_1", _word, OURS_BESIDE])
        OURS_BY_NAME.append(["oursTitleNoId%d_%d" % (_i, _j), "", _word, OURS_BESIDE])
        OURS_BY_NAME.append(["oursWord%d_%d" % (_i, _j), _word, "", OURS_BESIDE])
        for _tail in ("-indicator", "-applet", "-tray", "_status_icon_1"):
            OURS_BY_NAME.append(["oursWord%d_%d%s" % (_i, _j, _tail), _word + _tail, "", OURS_BESIDE])
    for _tail in ("-indicator", "-applet", "-tray"):
        OURS_BY_NAME.append(["oursIdTail%d%s" % (_i, _tail), _e["id"] + _tail, _e["name"], OURS_BESIDE])
OURS_EXACT = [["oursExact%d" % _i, _e["id"], "", OURS_BESIDE] for _i, _e in enumerate(OURS)] + [["oursExactCase%d" % _i, _e["id"].upper(), "Anything", OURS_BESIDE] for _i, _e in enumerate(OURS)]
OTHERS_KEEP = [["otherClaude", "Claude_status_icon_1", "Files", OURS_BESIDE, "/opt/claude/claude.png"], ["otherDiscord", "chrome_status_icon_1", "Discord", OURS_BESIDE, "discord"],
               ["otherSteam", "steam", "", OURS_BESIDE, "steam"], ["otherKeePassXC", "keepassxc", "", OURS_BESIDE, "keepassxc"], ["otherSlack", "", "Slack", OURS_BESIDE, "slack"],
               ["otherSpotify", "spotify", "", OURS_BESIDE, "spotify-client"],
               ["otherTelegram", "TelegramDesktop", "", OURS_BESIDE, "telegram"]]
ASKS = ASKS + OURS_BY_NAME + OURS_EXACT + [x[:4] for x in OTHERS_KEEP]
NAMES = (["display-brightness", "bluetooth-active", "bluetooth-disabled", "audio-volume-muted", "audio-volume-low", "audio-volume-medium", "audio-volume-high",
          "network-wireless-disabled", "network-wireless-offline", "network-wireless-signal-none", "network-wireless-signal-weak", "network-wireless-signal-ok",
          "network-wireless-signal-good", "network-wireless-signal-excellent", "microphone-sensitivity-high", "microphone-sensitivity-muted", "notifications",
          "notifications-disabled", "battery-caution", "battery-full",
          "system-shutdown", "system-search", "media-playback-start", "zz-none", "constructor", ""]
         + ["battery-level-%d%s" % (n, c) for n in range(0, 101, 10) for c in ("", "-charging")])


@unittest.skipUnless(real("qs") and real("cage"), "qs and cage are needed to load LookIcons.qml")
class TheSource(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory(prefix="t0165.")
        t = Path(cls.tmp.name)
        home, run, cfg = t / "home", t / "run", t / "cfg"
        for d in (home, run, cfg):
            d.mkdir(mode=0o700)
        shutil.copy(QS / "LookIcons.qml", cfg / "LookIcons.qml")
        (cfg / "Theme.qml").write_text(
            "pragma Singleton\nimport Quickshell\nSingleton { property bool lookMagma: false; property bool whiteIcons: false\n"
            '  property string matteGroundA: "#1C1A22"; property string matteGroundB: "#08070B"; property real matteBloomA: 0.07\n'
            '  property real matteEdgeA: 0.16; property var matteInks: ["#E4E6EA", "#F0F1F3", "#F4F5F7", "#e0ada9", "#071318", "#cd5e56"] }\n')
        (cfg / "qmldir").write_text("singleton LookIcons 1.0 LookIcons.qml\nsingleton Theme 1.0 Theme.qml\n")
        (cfg / "shell.qml").write_text(PROBE % {"wifi": json.dumps(WIFI), "vol": json.dumps(VOL), "names": json.dumps(NAMES), "things": json.dumps(THINGS),
                                                  "words": json.dumps(WORDS), "ents": json.dumps(ENTS), "asks": json.dumps(ASKS)})
        env = {"LANG": "C.UTF-8", "PATH": "/usr/bin:/bin", "HOME": str(home), "XDG_RUNTIME_DIR": str(run),
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland"}
        r = subprocess.run(["timeout", "-k", "5", "40", real("cage"), "--", real("qs"), "-p", str(cfg / "shell.qml")], env=env, capture_output=True, text=True,
                           preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_CORE, (0, 0)))
        cls.log = r.stdout + r.stderr
        cls.got = {m[0]: json.loads(m[1]) for m in re.findall(r"PROBE\|(\w+)\|(.*)\|END", cls.log)}
        for g in cls.got.values():
            g["thing"] = dict(zip(THINGS, g["thing"]))

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def setUp(self):
        self.assertEqual(sorted(self.got), ["colour", "magma", "white"], self.log[-3000:])
        self.c = self.got["colour"]

    # ---- which sign a state is
    def test_wifi_states(self):
        w = self.c["wifi"]
        self.assertEqual(w["off"], "network-wireless-disabled")
        self.assertEqual(w["none"], "network-wireless-offline")
        self.assertEqual(w["cable"], "network-wireless-offline")
        self.assertEqual([w[k] for k in ("w0", "w10", "w29", "w30", "w54", "w55", "w77", "w78", "w100")],
                         ["network-wireless-signal-" + s for s in ("none", "weak", "weak", "ok", "ok", "good", "good", "excellent", "excellent")])

    def test_sound_states(self):
        v = self.c["vol"]
        self.assertEqual([v[k] for k in ("muted", "v0", "v33", "v34", "v66", "v67", "v100")],
                         ["audio-volume-" + s for s in ("muted", "low", "low", "medium", "medium", "high", "high")])

    def test_battery_steps(self):
        b = self.c["batt"]
        for p in range(0, 101):
            step = (p // 10) * 10                                    # never more than there is
            self.assertEqual(b[str(p)], "battery-level-%d" % step, p)
            self.assertEqual(b["%dc" % p], "battery-level-%d-charging" % step, p)

    # ---- which file and which colours each sign uses, state by state
    def test_every_sign_is_its_file_in_the_files_tones(self):
        for name in NAMES:
            got = self.c["tint"][name]
            if name in ("system-shutdown", "system-search", "media-playback-start", "zz-none", "constructor", ""):
                self.assertIsNone(got, name)                         # a control (the action glyphs), or no sign at all: one ink
                continue
            real_name = {"battery-caution": "battery-level-20", "battery-full": "battery-level-100"}.get(name, name)
            want = []
            for tone, opacity in file_tones(real_name):
                if (tone, opacity) not in want:
                    want.append((tone, opacity))
            self.assertEqual(sorted((g[0], g[1]) for g in got), sorted(want), name)
            self.assertTrue(self.c["sign"][name], name)              # and it has its one-ink twin for "White app icons"

    def test_the_colours_of_each_state(self):
        t = self.c["tint"]
        def tones(name):
            return [(g[0], g[1]) for g in t[name]]
        # T-0185, changed: on was a colour (an amber sun, a sapphire rune and arcs, rose waves, an emerald level). The
        # owner, 2026-12-24: "Keep navigation and idle icons white and save color strictly for live status, using
        # warning color for alerts, low resources, and muted states, and active color only when something like the
        # battery is actively charging."
        self.assertEqual(tones("display-brightness"), [("P", 1)])                                  # white sun and rays
        self.assertEqual(tones("bluetooth-active"), [("P", 1)])                                    # on: white
        self.assertEqual(tones("bluetooth-disabled"), [("P", 0.4), ("R", 1)])                      # dimmed rune under a rose slash
        self.assertEqual(tones("network-wireless-signal-excellent"), [("P", 1)])                   # on: white
        self.assertEqual(tones("network-wireless-signal-weak"), [("P", 0.4), ("P", 1)])
        self.assertEqual(tones("network-wireless-disabled"), [("P", 0.4), ("R", 1)])
        self.assertEqual(tones("network-wireless-offline"), [("P", 0.4), ("R", 1)])
        self.assertEqual(tones("audio-volume-high"), [("P", 1)])                                   # white speaker and waves
        self.assertEqual(tones("audio-volume-muted"), [("P", 0.42), ("R", 1)])
        self.assertEqual(tones("battery-level-80"), [("P", 1)])                                    # not charging: all white
        self.assertEqual(tones("battery-level-80-charging"), [("P", 1), ("E", 1)])                 # charging: emerald level and bolt
        self.assertEqual(tones("battery-level-20"), [("P", 1), ("A", 1)])                          # low: amber
        self.assertEqual(tones("battery-level-10"), [("P", 1), ("A", 1)])
        self.assertEqual(tones("battery-level-0"), [("R", 1)])                                     # critical: all rose, with its mark
        self.assertEqual(tones("battery-level-0-charging"), [("P", 1), ("A", 1)])

    def test_a_state_is_never_told_by_colour_alone(self):
        # drawn in ONE ink (the twin), every pair of states that differ in colour still differs in shape
        t = self.c["tint"]
        def shape(name):
            return sorted((g[1], g[2], g[3]) for g in t[name])      # opacity, fill rule, length of the outline
        pairs = [("bluetooth-active", "bluetooth-disabled"), ("network-wireless-signal-excellent", "network-wireless-disabled"),
                 ("network-wireless-signal-none", "network-wireless-offline"), ("network-wireless-disabled", "network-wireless-offline"),
                 ("network-wireless-signal-weak", "network-wireless-signal-ok"), ("network-wireless-signal-good", "network-wireless-signal-excellent"),
                 ("audio-volume-high", "audio-volume-muted"), ("audio-volume-low", "audio-volume-medium"), ("audio-volume-medium", "audio-volume-high"),
                 ("battery-level-20", "battery-level-30"), ("battery-level-0", "battery-level-10"), ("battery-level-80", "battery-level-80-charging"),
                 ("battery-level-100", "battery-level-100-charging"), ("notifications", "notifications-disabled"),
                 ("microphone-sensitivity-high", "microphone-sensitivity-muted")]
        for a, b in pairs:
            self.assertNotEqual(shape(a), shape(b), "%s and %s differ only in colour" % (a, b))

    def test_the_tones_at_rest_are_the_table_and_the_pointer_lifts_them(self):
        s = self.c["stops"]
        src = (QS / "LookIcons.qml").read_text(encoding="utf-8")
        table = re.search(r"readonly property var strong: \(\{(.*?)\}\)", src, re.S).group(1)
        want = [re.findall(r"#[0-9A-F]{6}", row) for row in re.findall(r"\w: \[([^\]]*)\]", table)]
        self.assertEqual([[c[3:].upper() for c in row] for row in s["rest"]], [[c[1:] for c in row] for row in want])
        self.assertTrue(all(c.startswith("#ff") for row in s["rest"] + s["lit"] for c in row))      # full strength at rest
        for rest, lit in zip(s["rest"], s["lit"]):
            lift = 0
            for a, b in zip(rest, lit):
                ra, rb = [int(a[i:i + 2], 16) for i in (3, 5, 7)], [int(b[i:i + 2], 16) for i in (3, 5, 7)]
                self.assertTrue(all(y >= x for x, y in zip(ra, rb)), (a, b))
                lift += sum(rb) - sum(ra)
            if set(rest) == {"#ffffffff"}:
                self.assertEqual(lift, 0, rest)                      # T-0185: white is pure white now and has nowhere to rise to
            else:
                self.assertGreater(lift, 40, rest)                   # the pointer shows on a tone
        self.assertEqual(s["dim"][:3], "#66")                                                       # a group's own dimming (0.4)
        self.assertEqual(s["odd"][0][3:], s["rest"][0][1][3:])                                      # an unknown tone is pearl, never a crash
        self.assertEqual(s["odd"][1][:3], "#ff")
        self.assertEqual(s["odd"][2], s["rest"][2][1])                                              # (sapphire: the third row since T-0185, there is no plum)

    # ---- one source for the bar and the Control Center
    def test_the_control_centers_names_are_the_bars_signs(self):
        h, w, v = self.c["house"], self.c["wifi"], self.c["vol"]
        self.assertEqual([h["wifi-off"], h["wifi-none"], h["wifi-0"], h["wifi-1"], h["wifi-2"], h["wifi-3"], h["wifi-4"]],
                         [w["off"], w["none"], w["w0"], w["w10"], w["w30"], w["w55"], w["w78"]])
        self.assertEqual([h["vol-muted"], h["vol-low"], h["vol-mid"], h["vol-high"]], [v["muted"], v["v0"], v["v34"], v["v67"]])
        self.assertEqual([h["bt"], h["bt-off"], h["bright"]], ["bluetooth-active", "bluetooth-disabled", "display-brightness"])
        self.assertEqual(self.c["houseOdd"], ["", "", "", ""])
        for name in ("power", "lock", "restart", "sleep", "logout", "search", "play", "pause", "prev", "next"):
            self.assertIsNone(self.c["tint"].get(h[name]), name)     # a button's glyph stays the card's ink

    # ---- "White app icons" and Magma
    def test_white_app_icons_turns_every_sign_to_one_ink(self):
        w = self.got["white"]
        self.assertFalse(w["colour"])
        self.assertTrue(all(v is None for v in w["tint"].values()))
        self.assertTrue(w["sign"]["bluetooth-active"] and w["sign"]["battery-level-60-charging"])   # the twin is still there
        self.assertTrue(all(v == "" for v in w["thing"].values()))                                  # and no device sign is put in
        self.assertEqual(w["wifi"], self.c["wifi"])

    def test_magma_is_as_it_was(self):
        m = self.got["magma"]
        self.assertFalse(m["colour"])
        self.assertTrue(all(v is None for v in m["tint"].values()))
        self.assertFalse(any(m["sign"].values()))
        self.assertTrue(all(v == "" for v in m["thing"].values()))

    # ---- the device signs
    def test_a_name_that_means_a_device_is_the_themes_sign_of_it(self):
        t = self.c["thing"]
        self.assertEqual(t["input-keyboard-symbolic"], "input-keyboard")       # what the input method sends
        self.assertEqual(t["input-keyboard"], "input-keyboard")
        self.assertEqual(t["INPUT-KEYBOARD-SYMBOLIC"], "input-keyboard")
        self.assertEqual(t["kdeconnectindicatordark"], "phone")                # what KDE Connect sends
        self.assertEqual(t["kdeconnect-tray-symbolic"], "phone")
        self.assertEqual(t["phone-symbolic"], "phone")
        self.assertEqual(t["smartphone"], "phone")                             # the theme's own alias
        self.assertEqual(t["drive-removable-media"], "drive-removable-media")
        self.assertEqual(t["media-removable"], "drive-removable-media")
        self.assertEqual(t["fcitx"], "input-keyboard")
        self.assertEqual(t["fcitx-kbd"], "input-keyboard")
        self.assertEqual(t["printer"], "printer")

    def test_other_names_and_bad_names_are_no_device(self):
        t = self.c["thing"]
        for name in ("fcitx-pinyin", "fcitx-mozc", "nyxus-files", "audio-volume-high-symbolic", "", "constructor", "tostring", "__proto__",
                     "hasownproperty", "../../etc/passwd", "a b", "<svg onload=x>", "phone;rm", "x" * 400, "-symbolic", "phone-symbolic-symbolic"):
            self.assertEqual(t[name], "", name)
        self.assertEqual(self.c["thingOdd"], ["", "", ""])

    def test_a_device_sign_is_the_drawing_without_its_plate_in_the_strong_tones(self):
        s = self.c["svg"]
        file = (THEME / "scalable/devices/phone.svg").read_text(encoding="utf-8")
        for el in re.findall(r'<rect x="90"[^>]*stroke="url\(#p\)"[^>]*/>|<rect x="103"[^>]*fill="url\(#v\)"[^>]*/>', file):
            self.assertIn(el, s["phone"])                            # the drawing's own elements, untouched
        for plate in ("#sh", "#db", "#dr", "ellipse"):
            self.assertNotIn(plate, s["phone"])
        self.assertIn('viewBox="32 28 192 192"', s["phone"])
        # T-0185, changed: the second parts were filled with the strong plum. A device is white now: its body white, its
        # second parts white at half strength (0.72 under the pointer), and no other colour in it.
        self.assertIn('<linearGradient id="v" gradientUnits="userSpaceOnUse" x1="0" y1="58" x2="0" y2="198"><stop offset="0" stop-color="#FFFFFF" stop-opacity="0.5"/>'
                      '<stop offset="1" stop-color="#FFFFFF" stop-opacity="0.5"/>', s["phone"])
        self.assertIn('stop-opacity="0.72"', s["phoneLit"])
        self.assertLessEqual({c.upper() for c in re.findall(r"#[0-9A-Fa-f]{6}", s["phone"])}, {"#FFFFFF", "#08070A"})
        self.assertNotEqual(s["phone"], s["phoneLit"])                # the pointer lifts it
        self.assertEqual(s["phone"].split("</defs>")[1], s["phoneLit"].split("</defs>")[1])
        self.assertEqual([s["none"], s["proto"], s["urlNone"]], ["", "", ""])
        self.assertTrue(s["url"].startswith("data:image/svg+xml;utf8,"))
        self.assertIn("<svg ", urllib.parse.unquote(s["url"]))

    # ---- the tray's rule
    def test_plain_one_colour_pictures(self):
        p = self.c["plain"]
        self.assertTrue(p["white"])                                  # white pixels, soft edges and all
        self.assertTrue(p["black"])
        self.assertTrue(p["grey"])
        self.assertFalse(p["dot"])                                   # a red dot: unread, recording
        self.assertFalse(p["faintDot"])                              # one coloured pixel is a state too
        self.assertFalse(p["logo"])                                  # the app's own colours
        self.assertFalse(p["twoTone"])                               # black and white is a drawing, not a mark
        self.assertFalse(p["empty"])
        self.assertFalse(p["speck"])
        self.assertEqual(p["odd"], [False, False, False, False])

    def test_the_word_a_tray_item_is_known_by(self):
        w = self.c["word"]
        self.assertEqual([w[str(i)] for i in range(len(WORDS))],
                         ["claude", "kde connect", "fcitx", "", "nm", "signal", "", "", "telegram_desktop", "blueman", "",
                          "", "", "", "", "steam", "", "", "", "", "", "", "", "", "", "chromium-browser", "snapp"])

    def test_the_apps_icon_by_desktop_entry(self):
        a = self.c["app"]
        self.assertEqual(a["claude"], "/opt/claude/claude.png")      # "Claude_status_icon_1" -> the entry named Claude
        self.assertEqual(a["signal"], "signal-desktop")              # two apps: each its own
        self.assertEqual(a["byTitle"], "signal-desktop")
        self.assertEqual(a["byClass"], "/opt/claude/claude.png")
        self.assertEqual(a["idWins"], "notes-by-id")                 # the file name is trusted before the display name
        self.assertEqual(a["ambiguous"], "")                         # two entries, two icons: neither
        self.assertEqual(a["sameIcon"], "kdeconnect")                # two entries, one icon
        for k in ("none", "bare", "empty", "oneLetter", "path", "regex", "proto", "long", "noEntries", "emptyEntries", "undef"):
            self.assertEqual(a[k], "", k)

    def test_no_app_gets_another_apps_icon(self):
        """VER-0399. Chromium's built-in tray name stands for every program made with it, so it names none of them."""
        a = self.c["app"]
        for k in ("chromeBare", "chromeWord", "chromiumWord", "electronWord", "electronN", "steamGame", "pythonWord", "javaWord", "genericTitle"):
            self.assertEqual(a[k], "", "%s: a toolkit's own word took an app's icon" % k)
        self.assertEqual(a["chromeDiscord"], "")                         # only a PART of the title names an app: its own picture stays
        self.assertEqual(a["chromeItself"], "com.google.Chrome")         # the browser itself, by its whole title
        self.assertEqual(a["titlePart"], "")
        self.assertEqual(a["titleOnly"], "signal-desktop")
        self.assertEqual(a["twoApps"], "")                               # the title names two apps: neither
        self.assertEqual(a["steamItself"], "steam")                      # "steam" is an app, "steam_app_N" is not
        self.assertEqual(a["claude"], "/opt/claude/claude.png")
        self.assertEqual(a["claudeKeeps"], "/opt/claude/claude.png")     # its own id answers; the title is not asked

    def test_only_a_whole_title_names_an_app_and_never_an_everyday_name(self):
        """VER-0409: "Acme Sync - Files" took the Files app's icon. With a toolkit's word (or nothing) for an id only
        the whole title is asked, never one of the house's everyday names, and exactly one entry must answer."""
        a = self.c["app"]
        parts = ("partFiles", "partCalendar", "partNoDropbox", "partClock")
        self.assertEqual({k: a[k] for k in parts}, {k: "" for k in parts}, "a part of a title took an app's icon")
        for k in ("wholeEveryday", "emptyIdEveryday", "wholeSettings"):
            self.assertEqual(a[k], "", "%s: an everyday name took the house app's icon" % k)
        self.assertEqual(a["wholeNamed"], "acme-sync")                   # the whole title is one app's name: that app
        self.assertEqual(a["wholeTwin"], "")                             # two entries answer to the title: neither
        self.assertEqual(a["claudeHouse"], "/opt/claude/claude.png")     # Claude by its own id, whatever its title

    def test_none_of_our_own_entries_is_ever_found_by_a_name(self):
        """VER round 3: a hand-made list of everyday names kept missing some. The rule: an entry of the system's own
        (nyxus-*) answers only to its own exact id. Asked over EVERY entry the system ships, by its name, its short
        word and its icon's word, as a title and as an id, and with -indicator, -applet, -tray behind it."""
        a = self.c["app"]
        self.assertGreaterEqual(len(OURS), 15, "the system's own entries were not found in applications/")
        took = {k[0]: (k[1], k[2], a[k[0]]) for k in OURS_BY_NAME if a[k[0]] != ""}
        self.assertEqual(took, {}, "an item took one of the system's icons by a name")
        self.assertEqual({k[0]: a[k[0]] for k in OURS_EXACT}, {k[0]: e["icon"] for k, e in zip(OURS_EXACT, OURS + OURS)}, "our own item, by its exact id, lost its icon")
        self.assertEqual({k[0]: a[k[0]] for k in OTHERS_KEEP}, {k[0]: k[4] for k in OTHERS_KEEP}, "another app lost its own icon")
        self.assertNotIn("everydayWords", code("LookIcons.qml"))

    def test_a_title_does_not_outvote_an_id_that_names_something_else(self):
        a = self.c["app"]
        self.assertEqual(a["filesTitle"], "")                            # "acme-sync" titled "Files" is not the Files app
        self.assertEqual(a["idNamesOther"], "")

    def test_mute_and_do_not_disturb_are_struck_only_while_on(self):
        f = code("FlyCard.qml")
        self.assertIn('case "dnd": return Sys.dnd ? "dnd" : "bell";', f)
        self.assertIn('case "mute": return Sys.muted ? "vol-muted" : "vol-high";', f)
        h = self.c["house"]
        self.assertTrue(h["bell"] and h["vol-high"] and h["bell"] != h["dnd"] and h["vol-high"] != h["vol-muted"])


class OnePainter(unittest.TestCase):
    """The bar, the Control Center and the pop-up draw a sign through LookIcons.Sign: no painter of their own."""

    def test_the_painter(self):
        body = block(code("LookIcons.qml"), "component Sign: Shape")
        self.assertEqual(len(re.findall(r"ShapePath \{", body)), 4)
        self.assertEqual(len(re.findall(r'strokeColor: "transparent"', body)), 4)
        self.assertIn("Shape.CurveRenderer", body)                   # resolution-free: sharp at 1x and 2x, no bitmap
        self.assertIn("readonly property var tint: sg.plain ? null : LookIcons.tint(sg.name)", body)
        self.assertIn("readonly property var art: sg.tint !== null ? sg.tint : LookIcons.sign(sg.name)", body)
        self.assertEqual(len(re.findall(r"LinearGradient \{", body)), 3)
        self.assertEqual(len(re.findall(r"LookIcons\.stop\(sg\.tint\[i\]\[3\], at, sg\.lit, sg\.tint\[i\]\[1\]\)", body)), 1)
        self.assertRegex(body, r"Qt\.rgba\(sg\.ink\.r, sg\.ink\.g, sg\.ink\.b, sg\.ink\.a \* sg\.art\[i\]\[1\]\)")   # one ink: as T-0133 filled it
        for word in ("layer.", "MultiEffect", "ShaderEffect", "Image", "Behavior", "Animation", "Glow", "shadow", "Timer", "#"):
            self.assertNotIn(word, body)                             # no effect, no work at rest, no colour of its own

    def test_the_bar(self):
        v = code("Vitals.qml")
        self.assertNotIn("component Sign:", v)
        self.assertIn('LookIcons.Sign { box: vitals.iconSize; name: "display-brightness"; ink: sun.c; lit: vitals.lit }', v)
        self.assertIn("LookIcons.Sign { box: vitals.iconSize; name: LookIcons.wifiName(Sys.wifiOn, vitals.wifiNow !== null, Sys.wifiPct(vitals.wifiNow)); ink: wifi.c; lit: vitals.lit }", v)
        self.assertIn('LookIcons.Sign { box: vitals.iconSize; name: Sys.btOn ? "bluetooth-active" : "bluetooth-disabled"; ink: bt.c; lit: vitals.lit }', v)
        self.assertIn("LookIcons.Sign { box: vitals.iconSize; name: LookIcons.volumeName(Sys.volume, Sys.muted); ink: vol.c; lit: vitals.lit }", v)
        self.assertIn("LookIcons.Sign { y: (batt.height - height) / 2; box: 24; name: LookIcons.batteryName(Sys.batteryPercent, Sys.batteryCharging); ink: batt.c; lit: vitals.lit }", v)
        self.assertEqual(len(re.findall(r"LookIcons\.Sign \{", v)), 5)
        for word in ("MultiEffect", "Glow", "layer.effect", "ShaderEffect", "Loader"):
            self.assertNotIn(word, v)

    def test_the_bars_mirror_is_the_same_row(self):
        b = code("Bar.qml")
        rows = re.findall(r"Vitals \{[^}]*\}", b)
        self.assertEqual(len(rows), 2)                               # the row and its mirror
        for r in rows:
            self.assertIn("tone: gauge.lit ? Theme.swKeep : Theme.swMuted", r)
            self.assertIn("lit: gauge.lit", r)

    def test_the_control_center(self):
        f = code("FlyCard.qml")
        self.assertNotIn("component Sign:", f)
        g = block(f, "component Glyph: Item")
        self.assertIn("property string sign: gl.size <= Theme.iconSmallMax ? LookIcons.signName(gl.name) : \"\"", g)
        self.assertIn("LookIcons.Sign { box: gl.size; name: gl.sign; ink: gl.color; plain: gl.plain; lit: gl.lit }", g)
        self.assertIn("Loader { sourceComponent: gl.twin ? glTwin : glHouse }", g)
        chip = block(f, 'Glyph { x: Theme.s4 + 2; y: 6; name: "battery"')
        self.assertIn("sign: LookIcons.batteryName(Sys.batteryPercent, Sys.batteryCharging)", chip)      # the bar's picker
        tile = block(f, "Glyph { x: Theme.s4 + Theme.s2; y: Theme.s4 + Theme.s2; size: 20; name: c.icon")
        self.assertIn("plain: c.on && !Theme.mxBleed", tile)         # on a coloured fill: the ink that reads there

    def test_the_pop_up(self):
        o = code("OsdCard.qml")
        self.assertIn("card.kind === \"volume\" ? LookIcons.volumeName(card.value, card.silenced)", o)   # the bar's picker
        self.assertIn(': card.kind === "brightness" ? "display-brightness"', o)
        self.assertEqual(len(re.findall(r"LookIcons\.Sign \{", o)), 2)
        self.assertEqual(len(re.findall(r"visible: !card\.twin", o)), 2)                                 # the house glyph where no sign is


TRAY = [  # id, title, what it sends, [what the tray shows: "thing:<name>" | "app:<file>" | "sent"]
    ["Claude_status_icon_1", "", "@mark", "app:claude.png"],                 # white pixels -> the app's own icon
    ["Fcitx", "Input Method", "image://icon/input-keyboard-symbolic", "thing:input-keyboard"],
    ["KDE Connect Indicator", "KDE Connect Indicator", "image://icon/kdeconnectindicatordark", "thing:phone"],
    ["Recorder_status_icon_1", "", "@dot", "sent"],                          # a state in the picture: stays
    ["Nobody_status_icon_1", "", "@mark", "sent"],                           # no desktop entry: stays
    ["Signal", "Signal", "@mark", "app:signal.png"],                         # a second app: its own, not the first one's
    ["../../etc/passwd", "<b>x</b>", "@mark", "sent"],                       # a bad name: stays
    ["constructor", "__proto__", "@mark", "sent"],
    ["Lost_status_icon_1", "", "@mark", "sent"],                             # an entry whose icon file is not there: stays
    ["Painter_status_icon_1", "", "@logo", "sent"],                          # the app sends its own colours: stays
    ["Fcitx", "Input Method", "@mark", "sent"],                              # letters sent as a picture stay (no entry by that word)
]

ENTRY = r"""
// TEST ENTRY (tests/test_t0165_small_icons.py): the real Bar with a stand-in tray; reads back what each tray icon shows.
import Quickshell
import QtQuick
ShellRoot {
    id: root
    Bar { id: bar0; screen: Quickshell.screens[0] }
    function images(it, acc, depth) {
        if (!it || depth > 6) return acc;
        if (it.sourceSize !== undefined && it.fillMode !== undefined) acc.push(it);
        var k = it.children || [];
        for (var i = 0; i < k.length; i++) root.images(k[i], acc, depth + 1);
        return acc;
    }
    function read(tag) {
        var t = bar0.chromeZones[3], out = [];
        for (var i = 0; i < t.children.length; i++) {
            var c = t.children[i];
            if (c.sent === undefined) {
                if (c.thing !== undefined) { var u = root.images(c, [], 0); out.push({ drive: c.thing, srcs: u.map(function (m) { return String(m.source).substring(0, 40); }) }); }
                continue;
            }
            var im = root.images(c, [], 0);
            out.push({ id: c.modelData.id, sent: c.sent, src: String(c.iconSrc), thing: c.thing, takeApp: c.takeApp, probed: c.probed, plain: c.plainPx,
                       waiting: c.waiting, opacity: im.length ? im[0].opacity : -1, status: im.length ? im[0].status : -1,
                       same: im.length >= 2 && String(im[0].source) === String(im[1].source), shown: im.length ? String(im[0].source) : "" });
        }
        console.log("T165|" + tag + "|" + JSON.stringify({ colour: LookIcons.colour, items: out }) + "|END");
    }
    Timer { interval: 300; running: true; onTriggered: Bus.barHeld = true }
    Timer { interval: 5200; running: true; onTriggered: { root.read("first"); root.change(); } }
    // an app changes its icon while it runs: the mark gets a red dot, and a dotted one goes plain
    function change() { bar0.trayModel = bar0.trayModel.map(function (m) { var o = { id: m.id, title: m.title, icon: m.icon };
        if (m.id === "Claude_status_icon_1") o.icon = m.icon.replace("mark.png", "dot.png");
        if (m.id === "Recorder_status_icon_1") o.icon = m.icon.replace("dot.png", "mark.png");
        if (m.id === "Painter_status_icon_1") o.icon = m.icon.replace("logo.png", "mark.png"); return o; }); }
    Timer { interval: 8200; running: true; onTriggered: { root.read("changed"); Qt.quit(); } }
}
"""
DROP0 = re.compile(r"^    (anchors|margins|mask|exclusiveZone|exclusionMode|WlrLayershell)\b[.\w]*\s*[:{]")


def floatify(tree, model):
    """In the COPY only: the bar as a plain window, a drive, the stand-in tray (a property, so the test can change it) and three desks."""
    p = tree / "Bar.qml"
    res, depth, skipping = [], 0, False
    for line in p.read_text(encoding="utf-8").split("\n"):
        if skipping:
            depth += line.count("{") - line.count("}")
            if depth <= 0:
                skipping = False
            continue
        if line.startswith("PanelWindow {"):
            res.append("FloatingWindow {\n    property var trayModel: %s" % model)
            continue
        if DROP0.match(line) and not line.lstrip().startswith("//"):
            depth = line.count("{") - line.count("}")
            skipping = depth > 0
            continue
        res.append(line)
    text = "\n".join(res)
    text, n1 = re.subn(r"visible: UsbWatch\.devices\.length > 0", "visible: true", text)
    text, n2 = re.subn(r"model: SystemTray\.items \? SystemTray\.items\.values : \[\]", "model: bar.trayModel", text)
    text, n3 = re.subn(r"readonly property var list: Hyprland\.workspaces \? Hyprland\.workspaces\.values : \[\]", "readonly property var list: [{ id: 1 }, { id: 2 }, { id: 3 }]", text)
    text, n4 = re.subn(r"readonly property int focusedId: Hyprland\.focusedWorkspace\s*\? Hyprland\.focusedWorkspace\.id : -1", "readonly property int focusedId: 1", text)
    p.write_text(text, encoding="utf-8")
    return n1 == 1 and n2 == 1 and n3 == 1 and n4 == 1


def run_bar(settings):
    work = Path(tempfile.mkdtemp(prefix="t0165-bar."))
    try:
        tree, home, rt, pics = work / "tree", work / "h", work / "r", work / "pics"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "tests"))
        pics.mkdir()
        png(pics / "mark.png", mark); png(pics / "dot.png", mark_with_dot); png(pics / "logo.png", logo)
        png(pics / "claude.png", logo); png(pics / "signal.png", lambda x, y: (58, 118, 240, 255) if 2 <= x < 20 and 2 <= y < 20 else (0, 0, 0, 0))
        send = {"@mark": "file://%s/mark.png" % pics, "@dot": "file://%s/dot.png" % pics, "@logo": "file://%s/logo.png" % pics}
        model = json.dumps([{"id": t[0], "title": t[1], "icon": send.get(t[2], t[2])} for t in TRAY])
        if not floatify(tree, model):
            return None, "the Bar's drive chip, tray model or desk list was not found for the stand-ins"
        (tree / "zz_t0165.qml").write_text(ENTRY, encoding="utf-8")
        apps = home / ".local/share/applications"
        apps.mkdir(parents=True); rt.mkdir(mode=0o700)
        (home / ".config/nyxus").mkdir(parents=True)
        (home / ".config/nyxus/settings.json").write_text(json.dumps(dict({"schema_version": 5, "swirl_enabled": False, "reduced_motion": True}, **settings)))
        for name, icon in (("Claude", pics / "claude.png"), ("Signal", pics / "signal.png"), ("Lost", pics / "not-there.png"), ("Painter", pics / "claude.png")):
            (apps / ("%s-desktop.desktop" % name.lower())).write_text("[Desktop Entry]\nType=Application\nName=%s\nExec=/usr/bin/true\nIcon=%s\n" % (name, icon))
        shutil.copytree(THEME, home / ".local/share/icons/nyxus-4k", symlinks=True)
        (work / "bin").mkdir()
        for tool in ("nyxus-brightness", "udevadm", "hyprctl", "nyxus-publish-look", "nyxus-qt-look"):
            (work / "bin" / tool).write_text("#!/bin/sh\nexit 0\n"); (work / "bin" / tool).chmod(0o755)
        env = {"LANG": "C.UTF-8", "PATH": "%s%s%s" % (work / "bin", os.pathsep, os.environ.get("PATH", "/usr/bin")), "HOME": str(home), "XDG_RUNTIME_DIR": str(rt),
               "XDG_DATA_DIRS": str(work / "no-system-apps"), "QS_ICON_THEME": "nyxus-4k",
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0165-system-bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0165-bus",
               "NYXUS_LOOK_SOCK": str(work / "no-look.sock"), "NYXUS_LOOK_FILE": str(work / "no-look-state" / "look"), "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland", "QT_WAYLAND_DISABLE_WINDOWDECORATION": "1"}
        r = subprocess.run(["timeout", "-k", "5", "90", real("cage"), "--", real("qs"), "-p", str(tree / "zz_t0165.qml")], env=env, capture_output=True, text=True,
                           preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_CORE, (0, 0)))
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        if os.environ.get("T0165_LOG"):
            open(os.environ["T0165_LOG"] + "-" + ("white" if settings else "colour") + ".log", "w").write(log)
        got = {m[0]: json.loads(m[1]) for m in re.findall(r"T165\|(\w+)\|(.*)\|END", log)}
        errs = [l for l in log.split("\n") if re.search(r"(ReferenceError|TypeError|is not a type|is not defined|Cannot assign|Failed to load configuration|Unable to assign)", l)
                and re.search(r"(Bar|LookIcons|Vitals|zz_t0165)\.qml", l)]
        return got, "\n".join(errs[:6]) or (None if got else log[-2500:])
    finally:
        shutil.rmtree(work, ignore_errors=True)


@unittest.skipUnless(real("qs") and real("cage"), "qs and cage are needed to run the Bar")
class TheTray(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.colour, cls.err = run_bar({})
        cls.white, cls.errWhite = run_bar({"icons_white": True, "look_bleed": True}) if not cls.err else (None, None)

    def setUp(self):
        self.assertIsNone(self.err, self.err)
        self.assertEqual(sorted(self.colour), ["changed", "first"])
        self.items = [i for i in self.colour["first"]["items"] if "id" in i]
        self.assertEqual([i["id"] for i in self.items], [t[0] for t in TRAY])

    def shows(self, item):
        if item["thing"] != "":
            return "thing:" + item["thing"]
        if item["takeApp"]:
            return "app:" + item["src"].rsplit("/", 1)[-1]
        return "sent" if item["src"] == item["sent"] else "?"

    def test_each_item_shows_what_the_rule_says(self):
        self.assertTrue(self.colour["first"]["colour"])
        for item, want in zip(self.items, TRAY):
            self.assertEqual(self.shows(item), want[3], "%s sending %s" % (want[0], want[2]))

    def test_a_device_sign_is_the_themes_drawing(self):
        for item in self.items:
            if item["thing"] != "":
                self.assertTrue(item["shown"].startswith("data:image/svg+xml;utf8,"), item["id"])
                self.assertIn('viewBox="32 28 192 192"', urllib.parse.unquote(item["shown"]))

    def test_everything_is_at_full_strength_at_rest_and_loaded(self):
        for item in self.items:
            self.assertEqual(item["opacity"], 1, item["id"])          # 0.78 before: part of "faded"
            self.assertFalse(item["waiting"], item["id"])
            self.assertEqual(item["status"], 1, "%s: %s did not load" % (item["id"], item["shown"][:60]))   # Image.Ready

    def test_the_mirror_shows_what_its_icon_shows(self):
        for item in self.items:
            self.assertTrue(item["same"], item["id"])
        drive = [i for i in self.colour["first"]["items"] if "drive" in i]
        self.assertEqual(len(drive), 1)
        self.assertEqual(drive[0]["drive"], "drive-removable-media")
        self.assertEqual(len(drive[0]["srcs"]), 2)                    # the chip and its mirror
        self.assertEqual(drive[0]["srcs"][0], drive[0]["srcs"][1])
        self.assertTrue(drive[0]["srcs"][0].startswith("data:image/svg+xml"))

    def test_an_icon_changed_by_its_app_follows(self):
        after = {i["id"]: i for i in self.colour["changed"]["items"] if "id" in i and i["id"].endswith("_status_icon_1")}
        self.assertEqual(self.shows(after["Claude_status_icon_1"]), "sent")              # it grew a red dot: what the app sends
        self.assertTrue(after["Claude_status_icon_1"]["src"].endswith("dot.png"))
        self.assertEqual(self.shows(after["Recorder_status_icon_1"]), "sent")            # no entry named Recorder: stays, dot or not
        self.assertEqual(self.shows(after["Painter_status_icon_1"]), "app:claude.png")   # it went from its own colours to a plain mark
        self.assertEqual(self.shows(after["Nobody_status_icon_1"]), "sent")

    def test_white_app_icons_shows_what_each_app_sent(self):
        self.assertIsNone(self.errWhite, self.errWhite)
        self.assertFalse(self.white["first"]["colour"])
        for item in (i for i in self.white["first"]["items"] if "id" in i):
            self.assertEqual(item["src"], item["sent"], item["id"])
            self.assertEqual(item["thing"], "", item["id"])
            self.assertFalse(item["takeApp"], item["id"])
            self.assertAlmostEqual(item["opacity"], 0.78, 2, item["id"])                  # as it was
        drive = [i for i in self.white["first"]["items"] if "drive" in i]
        self.assertEqual(drive[0]["drive"], "")


class TheBarsWiring(unittest.TestCase):
    """What a later edit could quietly undo in Bar.qml."""

    def setUp(self):
        self.b = code("Bar.qml")
        self.t = block(self.b, "delegate: Item {\n                    id: trayItem")

    def test_the_tray_delegate(self):
        t = self.t
        self.assertIn("readonly property string sent: bar.trayIconFor(trayItem.modelData)", t)       # the rule it always had comes first
        self.assertIn("readonly property string thing: LookIcons.thingName(trayItem.askedName) || LookIcons.thingName(trayItem.sentName)", t)   # a NAME only: letters sent as a picture stay
        self.assertIn("trayItem.modelData.status !== Status.NeedsAttention", t)                      # an item asking for attention keeps its picture
        self.assertIn("(trayItem.sentPixmap ? trayItem.plainPx : trayItem.sentName === trayItem.app[1] + \"-symbolic\")", t)
        self.assertIn("trayItem.plainPx = LookIcons.plainPicture(px.data, px.data.length)", t)
        self.assertIn("onWantChanged: probe.ask()", t)                                               # a changed picture is read again
        self.assertIn("trayItem.plainPx = false; trayItem.probed = false;", t)
        self.assertIn("opacity: trayItem.waiting ? 0 : trayHov.hovered || LookIcons.colour ? 1.0 : 0.78", t)
        self.assertIn("if (status === Image.Error && trayItem.takeApp) { var bad = trayItem.app[0]; Qt.callLater(function () { trayItem.appBad = bad; }); }", t)
        self.assertIn("source: trayIcon.source", t)                                                  # the mirror
        self.assertEqual(len(re.findall(r"layer\.enabled: trayIcon\.lifted", t)), 2)                 # the lift, on the icon and its mirror
        self.assertIn("readonly property bool lifted: LookIcons.colour && trayHov.hovered && trayItem.thing === \"\" && !trayIcon.mono", t)

    def test_no_effect_at_rest(self):
        # the one lift of light is there only while the pointer is on the icon; nothing else was added
        self.assertEqual(len(re.findall(r"MultiEffect \{", self.t)), 4)      # the two tints the tray had, and the lift on the icon and its mirror
        self.assertNotIn("Timer", self.t)
        self.assertNotRegex(self.t, r"running: true")

    def test_the_drive_chip(self):
        c = block(self.b, "Item {\n                id: usbChip")
        self.assertIn('readonly property string thing: LookIcons.thingName("drive-removable-media")', c)
        self.assertIn('source: usbChip.thing !== "" ? LookIcons.thing(usbChip.thing, usbHov.hovered || Bus.usbDockOpen) : ""', c)
        self.assertIn("source: usbArt.source", c)                                                   # the mirror
        self.assertIn("opacity: usbHov.hovered || Bus.usbDockOpen ? 1.0 : 0.78", c)                  # the glyph it was, where colour is off
        self.assertIn("width: visible ? 22 : 0", c)                                                 # the chip keeps its measure

    def test_the_app_icon_is_found_by_desktop_entry_not_by_a_list(self):
        f = block(self.b, "function trayAppArt(item)")
        self.assertIn("LookIcons.appIconOf(DesktopEntries.applications ? DesktopEntries.applications.values : []", f)
        self.assertNotRegex(f, r"(?i)claude")
        rules = (QS / "LookIcons.qml").read_text(encoding="utf-8").split("T0165:TABLES:END")[1]
        self.assertNotRegex("\n".join(l for l in rules.split("\n") if not l.lstrip().startswith("//")), r"(?i)\b(claude|discord|slack|telegram|spotify|steam)\b")


if __name__ == "__main__":
    unittest.main()
