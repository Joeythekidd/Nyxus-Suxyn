#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""T-0095, T-0199: the screensaver's two styles, in the three places that must agree, and what they cost when nobody is
looking. (There were five until 2026-12-24; the three that had shaders of their own are in archive/screensavers-1224/.)

  1. ids      the same two ids, in the same order, in Screensaver.qml (which draws them), SetPageWallpaper.qml (which
              offers them) and bin/nyxus-screensaver (--list); one default everywhere; every id is really drawn and
              really has a row; the Classic sky is still HeadlinerSky over the shader it always used; and what the
              screensaver did before (idle clock, lock hand-off, the ways back, its IPC door) is still in the file.
  2. retired  a stored or requested id of the three that came out is the default style, with no error; the shell names
              none of their files; the files are in the archive and its restore script knows each one.
  3. the CLI  --list, --get-style, --style and --preview in a scratch home with a stand-in `qs`: the choice is saved
              without disturbing another key, a bad id or a broken file changes nothing, and a preview is believed only
              when the shell answers that it is showing it. `bash -n` is clean.
  4. power    in the source: the window exists only while the screensaver is shown, every item that draws or ticks is
              inside that window, each style is built only when it is the one chosen, nothing runs unbounded, and the
              Settings section draws nothing live.
  5. lint     Qt 6 qmllint: no error in either file and no warning above the repository's lint baseline.
  6. leaks    none of the owner's private names in any file of the ticket.

The stars themselves (exact black, round at 4K) are held by the tests of headliner.frag.
NOT checked here: the styles on a real panel. That takes the live shell, which a builder does not touch.

Run:  python3 -B quickshell/tests/test_screensaver_gallery.py
"""
import json
import os
import re
import shutil
import stat
import subprocess
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SHELL = os.path.normpath(os.path.join(HERE, ".."))
REPO = os.path.normpath(os.path.join(SHELL, ".."))
SHADERS = os.path.join(SHELL, "shaders")
SAVER = os.path.join(SHELL, "Screensaver.qml")
PAGE = os.path.join(SHELL, "SetPageWallpaper.qml")
CLI = os.path.join(REPO, "bin", "nyxus-screensaver")
ARCHIVE = os.path.join(REPO, "archive", "screensavers-1224")

# id, the name shown
STYLES = (
    ("headliner-stars", "Classic Headliner Sky"),
    ("obsidian-clock", "OLED Obsidian Clock"),
)
IDS = [s[0] for s in STYLES]
DEFAULT = "headliner-stars"
# taken out on 2026-12-24 (T-0199): id, the shader it had
RETIRED = (("starfield-meteors", "saver_meteors"), ("velvet-aurora", "saver_aurora"), ("eclipse-orbit", "saver_eclipse"))

TICKET_FILES = [SAVER, PAGE, CLI, os.path.abspath(__file__), os.path.join(ARCHIVE, "RESTORE.md"), os.path.join(ARCHIVE, "restore.sh")]


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def code(text):
    """QML or GLSL without its comments (a word in a note is not code)."""
    return re.sub(r"//[^\n]*", "", re.sub(r"/\*.*?\*/", "", text, flags=re.S))


def block(text, opener):
    """The brace-balanced block that starts at the first `opener`: from there to the `}` that closes its first `{`."""
    start = text.index(opener)
    depth, i = 0, text.index("{", start)
    while True:
        ch = text[i]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return text[start:i + 1]
        i += 1


def qml_list(text, name):
    m = re.search(r"readonly property var %s:\s*\[(.*?)\]" % re.escape(name), text, flags=re.S)
    return re.findall(r'"([^"]+)"', m.group(1)) if m else None


class Ids(unittest.TestCase):
    """1. Three files, one list."""

    def test_the_saver_lists_the_two_in_order(self):
        self.assertEqual(qml_list(code(read(SAVER)), "styleIds"), IDS)

    def test_the_page_lists_the_same_two(self):
        self.assertEqual(qml_list(code(read(PAGE)), "saverIds"), IDS)

    @unittest.skipUnless(os.path.isfile(CLI), "the repository's bin/ is not beside this shell folder")
    def test_the_command_lists_the_same_two_with_the_same_names(self):
        rows = re.search(r"^SAVER_STYLES=\(\n(.*?)^\)", read(CLI), flags=re.S | re.M).group(1)
        got = [tuple(r.split("|")[:2]) for r in re.findall(r'^\s*"([^"]+)"\s*$', rows, flags=re.M)]
        self.assertEqual(got, [(i, n) for i, n in STYLES])

    def test_one_default_everywhere(self):
        self.assertRegex(code(read(SAVER)), r'readonly property string styleDefault: "%s"' % DEFAULT)
        self.assertRegex(code(read(PAGE)), r'readonly property string saverFallback: "%s"' % DEFAULT)
        if os.path.isfile(CLI):
            self.assertRegex(read(CLI), r'(?m)^SAVER_DEFAULT="%s"$' % DEFAULT)
        # an unknown value falls back to it in both readers, by the same test
        self.assertRegex(code(read(SAVER)), r"saver\.styleIds\.indexOf\(v\) >= 0 \? v : saver\.styleDefault")
        self.assertRegex(code(read(PAGE)), r"page\.saverIds\.indexOf\(v\) >= 0 \? v : page\.saverFallback")
        for text, owner in ((read(SAVER), "saver"), (read(PAGE), "page")):
            self.assertIn('SettingsStore.stringValue("saver_style", %s.' % owner, code(text), "one key, read from the one store")

    def test_every_id_is_drawn(self):
        c = code(read(SAVER))
        for sid in IDS:
            with self.subTest(style=sid):
                self.assertRegex(c, r'readonly property bool (classic|oled): win\.face === "%s"' % re.escape(sid))
        self.assertNotIn("shaders/", c, "neither face has a shader of its own here")
        for gate in ("active: win.classic", "active: win.oled"):
            self.assertEqual(c.count(gate), 1, "one Loader per face: %s" % gate)

    def test_every_id_has_a_row_on_the_page(self):
        c = code(read(PAGE))
        card = block(c, 'SetCard {\n        heading: qsTr("Screensaver style")')
        for sid, name in STYLES:
            with self.subTest(style=sid):
                self.assertEqual(card.count('onClicked: page.useSaver("%s")' % sid), 1, "one button chooses it")
                self.assertEqual(card.count('checked: page.saverStyle === "%s"' % sid), 1, "and is lit when it is the one in use")
                self.assertEqual(card.count('title: qsTr("%s")' % name), 1, "under its own name")
        self.assertEqual(len(re.findall(r"\n        SetRow \{", card)), len(STYLES) + 1, "two styles and the Preview row")
        self.assertEqual(len(re.findall(r"\bsub: ", card)), len(STYLES) + 1, "each with a line saying what it is")
        self.assertIn('SettingsStore.setValue("saver_style", id)', c)
        self.assertRegex(c, r'keys: \[[^\]]*"saver_style"[^\]]*\]', "the page's reset row gives the style back too")

    def test_the_preview_button_runs_the_command_and_guards_an_older_helper(self):
        c = code(read(PAGE))
        self.assertIn('command: ["env", page.execPath, "nyxus-screensaver", "--preview", "--style", page.saverStyle]', c)
        self.assertIn('command: ["env", page.execPath, "qs", "ipc", "call", "screensaver", "preview", page.saverStyle]', c)
        self.assertIn('String(text()).indexOf("--preview") >= 0', c, "the helper is read before it is trusted with an option")
        self.assertRegex(c, r"if \(page\.helperKnowsPreview\) saverPreview\.running = true;\s*else saverAsk\.running = true;")
        self.assertIn("onClicked: page.previewSaver()", c)
        self.assertGreaterEqual(c.count("page.saverNote = qsTr("), 4, "a preview that did not happen says so in the row")

    def test_the_saver_answers_a_preview_and_forgets_it(self):
        c = code(read(SAVER))
        door = block(c, "IpcHandler {")
        self.assertRegex(door, r'function preview\(style: string\): string \{\s*const id = [^;]+;\s*if \(saver\.styleIds\.indexOf\(id\) < 0\) return "unknown-style";'
                               r'\s*if \(saver\.blocked\) return "blocked";\s*saver\.previewStyle = id;\s*saver\.show\(\);'
                               r'\s*return "preview:" \+ id;')
        self.assertIn('if (!saver.shown) saver.previewStyle = "";', c, "a preview is one showing")
        self.assertNotIn("SettingsStore.setValue", c, "the saver only reads the choice; a preview saves nothing")

    def test_the_classic_sky_is_the_sky_it_was(self):
        c = code(read(SAVER))
        classic = block(c[c.index("active: win.classic"):], "sourceComponent: Item {")
        self.assertRegex(classic, r"HeadlinerSky \{[^}]*twinkling: !Prefs\.reducedMotion\s*twinkleDepth: 0\.45\s*density: 1\.0\s*master: 0\.85")
        self.assertIn("SkyConstellations {", classic)
        sky = read(os.path.join(SHELL, "HeadlinerSky.qml"))
        self.assertIn('"shaders/headliner.frag.qsb"', sky, "reused, not copied")
        self.assertTrue(os.path.isfile(os.path.join(SHADERS, "headliner.frag.qsb")))
        self.assertNotIn("headliner", c.replace("headliner-stars", "").lower().replace("headlinersky", ""),
                         "the saver names no headliner shader of its own")
        hour = block(c[c.index("visible: !win.oled") - 120:], "Text {")
        self.assertIn("anchors.centerIn: parent", hour, "and its hour is where it was: dead centre")
        self.assertNotIn("CenterOffset", hour)
        self.assertRegex(c, r"font\.pixelSize: 112\b")

    def test_what_the_screensaver_did_before_is_still_there(self):
        c = code(read(SAVER))
        for keep in ("readonly property bool wanted: Prefs.saverEnabled && !saver.blocked",
                     "readonly property bool lockWanted: Prefs.lockSecs > 0 && !saver.blocked",
                     "onIsIdleChanged: saver.shown = idle.isIdle && saver.wanted",
                     "timeout: Prefs.saverSecs", "timeout: Prefs.lockSecs", "exec nyxus-lock-guard",
                     "onBlockedChanged: if (saver.blocked) saver.hide()",
                     "onWantedChanged: if (!saver.wanted) saver.hide()",
                     'WlrLayershell.namespace: "nyxus-screensaver"',
                     "WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive",
                     "WlrLayershell.layer: WlrLayer.Overlay",
                     "if (saver.armed) saver.hide();",
                     "onPressed:         (m) => { saver.hide(); m.accepted = true; }",
                     "onWheel:           (w) => { saver.hide(); w.accepted = true; }",
                     "Keys.onPressed:    (e) => { saver.hide(); e.accepted = true; }",
                     'function engage(): string { saver.show(); return "shown"; }',
                     'function hide(): string   { saver.hide(); return "hidden"; }',
                     'function state(): string  { return saver.shown ? "shown" : "idle"; }',
                     'function ready(): string  { return "ready"; }',
                     "text: Qt.formatDateTime(tick.date, Prefs.timeFmt)", "precision: SystemClock.Minutes"):
            with self.subTest(kept=keep):
                self.assertIn(keep, c)
        self.assertEqual(c.count("IdleMonitor {"), 2)
        self.assertRegex(c, r"id: armTimer\s*interval: 600\b")


class Retired(unittest.TestCase):
    """2. The three that came out: no error for whoever still has one, and nothing lost."""

    def test_the_shell_reads_a_retired_id_as_the_default(self):
        c = code(read(SAVER))
        self.assertEqual(qml_list(c, "retiredIds"), [r[0] for r in RETIRED])
        # stored: not one of styleIds, so styleOr gives the default (test_one_default_everywhere holds that line, and the page's)
        self.assertFalse({r[0] for r in RETIRED} & set(IDS))
        self.assertIn('saver.styleOr(SettingsStore.stringValue("saver_style", saver.styleDefault))', c)
        # requested: the preview turns it into the default BEFORE it asks whether the id is known
        self.assertRegex(block(c, "IpcHandler {"), r'const id = saver\.retiredIds\.indexOf\(style\) >= 0 \? saver\.styleDefault : style;\s*'
                                                   r'if \(saver\.styleIds\.indexOf\(id\) < 0\)')

    def test_nothing_that_ships_names_their_files(self):
        for path in (SAVER, PAGE, CLI):
            if os.path.isfile(path):
                self.assertNotRegex(code(read(path)), r"saver_(meteors|aurora|eclipse)", path)
        for _, pack in RETIRED:
            for ext in (".frag", ".frag.qsb"):
                self.assertFalse(os.path.exists(os.path.join(SHADERS, pack + ext)), pack + ext)

    @unittest.skipUnless(os.path.isdir(ARCHIVE), "the repository's archive/ is not beside this shell folder")
    def test_the_archive_holds_them_and_can_put_them_back(self):
        r = subprocess.run(["bash", os.path.join(ARCHIVE, "restore.sh"), "--list"], capture_output=True, text=True)
        want = {p + e for _, p in RETIRED for e in (".frag", ".frag.qsb")} | {"craft-aurora.jpg", "craft-eclipse.jpg", "craft-meteors.jpg"}
        self.assertEqual((r.returncode, set(r.stdout.split())), (0, want), r.stderr)
        for name in want:
            self.assertTrue(os.path.isfile(os.path.join(ARCHIVE, name)), name)


@unittest.skipUnless(os.path.isfile(CLI), "the repository's bin/ is not beside this shell folder")
class Cli(unittest.TestCase):
    """3. bin/nyxus-screensaver, in a scratch home, with a stand-in `qs` (never the real shell)."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="t0095-")
        root = self.tmp.name
        self.cfg = os.path.join(root, "home", ".config")
        self.settings = os.path.join(self.cfg, "nyxus", "settings.json")
        self.stub = os.path.join(root, "stub")
        os.makedirs(self.stub)
        os.makedirs(os.path.join(root, "rt"))
        self.qs = os.path.join(self.stub, "qs")
        with open(self.qs, "w", encoding="utf-8") as f:
            f.write('#!/bin/sh\nhere="$(dirname "$0")"\nprintf \'%s\\n\' "$*" >> "$here/qs.log"\n'
                    'case "$(cat "$here/qs.mode")" in\n'
                    '  ok) [ "$1 $2 $3 $4" = "ipc call screensaver preview" ] && echo "preview:$5" ;;\n'
                    '  blocked) echo "blocked" ;;\n'
                    '  absent) echo "Target not found." ;;\n'
                    '  dead) exit 1 ;;\n'
                    'esac\n')
        os.chmod(self.qs, 0o755)
        self.mode("ok")
        self.env = {"PATH": self.stub + ":/usr/bin:/bin", "HOME": os.path.join(root, "home"), "XDG_CONFIG_HOME": self.cfg,
                    "XDG_RUNTIME_DIR": os.path.join(root, "rt"), "NYXUS_QS": self.qs, "LANG": "C.UTF-8"}

    def tearDown(self):
        self.tmp.cleanup()

    def mode(self, m):
        with open(os.path.join(self.stub, "qs.mode"), "w", encoding="utf-8") as f:
            f.write(m)

    def asked(self):
        p = os.path.join(self.stub, "qs.log")
        return read(p).splitlines() if os.path.exists(p) else []

    def run_cli(self, *args):
        self.assertTrue(args, "with no option it is the launcher: never run from a test")
        return subprocess.run(["bash", CLI, *args], capture_output=True, text=True, env=self.env, timeout=60)

    def put(self, text, mode=0o644):
        os.makedirs(os.path.dirname(self.settings), exist_ok=True)
        with open(self.settings, "w", encoding="utf-8") as f:
            f.write(text)
        os.chmod(self.settings, mode)

    def test_bash_n_is_clean(self):
        r = subprocess.run(["bash", "-n", CLI], capture_output=True, text=True)
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        self.assertTrue(os.stat(CLI).st_mode & stat.S_IXUSR, "and it is executable")

    def test_the_launcher_it_was_is_still_the_path_with_no_option(self):
        text = read(CLI)
        tail = text[text.index("\n# Pin the idle screensaver to this build's wall"):]
        for keep in ('export NYXUS_SCREENSAVER_WALL="${NYXUS_SCREENSAVER_WALL:-/usr/share/backgrounds/nyxus/suxyn-starlight-galaxy.png}"',
                     "if pgrep -f nyxus_screensaver >/dev/null 2>&1; then\n    exit 0\nfi",
                     '[ -f "$_saver" ] && exec python3 "$_saver"',
                     'for _saver in "${CONFIG_HOME}/nyxus/nyxus_screensaver.py" \\\n'
                     '              "$HOME/.nyxus/nyxus_screensaver.py" \\\n'
                     '              "/opt/nyxus/nyxus_screensaver.py"; do'):
            self.assertIn(keep, tail)
        self.assertNotIn("saver_", tail, "nothing of the gallery reaches the launcher")
        self.assertRegex(text, r"(?m)^if \[\[ \$# -gt 0 \]\]; then$", "the gallery is entered only with an option")

    def test_list_names_the_two_and_marks_the_one_in_use(self):
        r = self.run_cli("--list")
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        rows = [ln.split("\t") for ln in r.stdout.splitlines()]
        self.assertEqual([(c[0][2:], c[1]) for c in rows], [(i, n) for i, n in STYLES])
        self.assertTrue(all(len(c) == 3 and len(c[2]) > 20 for c in rows), "each with a line saying what it is")
        self.assertEqual([c[0][2:] for c in rows if c[0].startswith("* ")], [DEFAULT], "nothing chosen yet: the default is marked")
        self.put('{"saver_style": "obsidian-clock"}\n')
        r = self.run_cli("--list")
        self.assertEqual([ln.split("\t")[0][2:] for ln in r.stdout.splitlines() if ln.startswith("* ")], ["obsidian-clock"])

    def test_get_style_is_the_stored_one_or_the_default(self):
        self.assertEqual(self.run_cli("--get-style").stdout, DEFAULT + "\n", "no settings file at all")
        for text, want in (('{"saver_style": "obsidian-clock"}', "obsidian-clock"), ('{"saver_style": "matrix-rain"}', DEFAULT),
                           ('{"saver_style": 5}', DEFAULT), ('{"other": true}', DEFAULT), ("", DEFAULT)):
            with self.subTest(settings=text):
                self.put(text)
                r = self.run_cli("--get-style")
                self.assertEqual((r.returncode, r.stdout), (0, want + "\n"))

    def test_style_saves_the_choice_and_disturbs_nothing_else(self):
        r = self.run_cli("--style", "headliner-stars")
        self.assertEqual((r.returncode, r.stdout, r.stderr), (0, "headliner-stars\n", ""))
        self.assertEqual(json.loads(read(self.settings)), {"saver_style": "headliner-stars"}, "made the file and its folder")
        before = ('{\n    "schema_version": 3,\n  "lock_scene":"sky",   "power": {"saver_on": 1, "saver_secs": 300},\n'
                  '  "note": "caf\u00e9 \u2014 \\"quoted\\"",\n  "saver_style" : "headliner-stars",\n  "living_wallpaper": true\n}\n')
        self.put(before, 0o600)
        r = self.run_cli("--style=obsidian-clock")
        self.assertEqual((r.returncode, r.stdout), (0, "obsidian-clock\n"))
        self.assertEqual(read(self.settings), before.replace('"headliner-stars"', '"obsidian-clock"'),
                         "the value is replaced where it stands: every other byte is as it was")
        self.assertEqual(stat.S_IMODE(os.stat(self.settings).st_mode), 0o600, "and the file keeps its mode")
        self.assertEqual(self.run_cli("--get-style").stdout, "obsidian-clock\n")
        self.put('{"power": {"saver_style": "inner", "saver_on": 0}, "lock_scene": "ocular"}\n')
        self.assertEqual(self.run_cli("--style", "obsidian-clock").returncode, 0)
        doc = json.loads(read(self.settings))
        self.assertEqual(doc, {"power": {"saver_style": "inner", "saver_on": 0}, "lock_scene": "ocular", "saver_style": "obsidian-clock"},
                         "a key of the same name deeper in the file is not the one")
        self.assertEqual([n for n in os.listdir(os.path.dirname(self.settings)) if n != "settings.json"], [], "no temp file left")
        self.assertEqual(self.asked(), [], "saving a style never talks to the shell: it follows the file")

    def test_a_retired_style_is_the_default_and_not_an_error(self):
        for sid, _ in RETIRED:
            with self.subTest(style=sid):
                self.put('{"saver_style": "%s"}\n' % sid)
                r = self.run_cli("--get-style")
                self.assertEqual((r.returncode, r.stdout, r.stderr), (0, DEFAULT + "\n", ""), "stored")
                r = self.run_cli("--list")
                self.assertEqual([ln.split("\t")[0][2:] for ln in r.stdout.splitlines() if ln.startswith("* ")], [DEFAULT])
                r = self.run_cli("--preview")
                self.assertEqual((r.returncode, r.stdout), (0, DEFAULT + "\n"), "previewed as stored")
                r = self.run_cli("--preview", "--style", sid)
                self.assertEqual((r.returncode, r.stdout), (0, DEFAULT + "\n"), "asked for by name")
                self.put('{"saver_style": "obsidian-clock"}\n')
                r = self.run_cli("--style", sid)
                self.assertEqual((r.returncode, r.stdout), (0, DEFAULT + "\n"), "chosen by name")
                self.assertEqual(json.loads(read(self.settings)), {"saver_style": DEFAULT})
        self.assertEqual(set(self.asked()), {"ipc call screensaver preview " + DEFAULT})

    def test_a_bad_request_changes_nothing(self):
        before = '{"saver_style": "obsidian-clock", "lock_scene": "sky"}\n'
        for args, why in ((("--style", "matrix-rain"), "unknown style"), (("--style",), "needs a style id"),
                          (("--bogus",), "unknown option"), (("--preview", "--style", "nope"), "unknown style")):
            with self.subTest(args=args):
                self.put(before)
                r = self.run_cli(*args)
                self.assertEqual(r.returncode, 2)
                self.assertIn(why, r.stderr)
                self.assertEqual(read(self.settings), before)
        self.assertEqual(self.asked(), [], "and the shell was not asked for anything")

    def test_settings_that_cannot_be_read_are_left_alone(self):
        for broken in ('{"saver_style": "headliner-stars"', "[1, 2]"):
            with self.subTest(settings=broken):
                self.put(broken)
                for args in (("--style", "obsidian-clock"), ("--get-style",), ("--list",)):
                    r = self.run_cli(*args)
                    self.assertEqual(r.returncode, 1, args)
                    self.assertIn("nyxus-screensaver: cannot", r.stderr)
                self.assertEqual(read(self.settings), broken)

    def test_preview_asks_the_shell_and_saves_nothing(self):
        self.put('{"saver_style": "obsidian-clock"}\n')
        r = self.run_cli("--preview", "--style", "headliner-stars")
        self.assertEqual((r.returncode, r.stdout, r.stderr), (0, "headliner-stars\n", ""))
        r = self.run_cli("--preview")
        self.assertEqual((r.returncode, r.stdout), (0, "obsidian-clock\n"), "without --style: the one in use")
        self.assertEqual(self.asked(), ["ipc call screensaver preview headliner-stars", "ipc call screensaver preview obsidian-clock"])
        self.assertEqual(read(self.settings), '{"saver_style": "obsidian-clock"}\n', "a preview is not a choice")

    def test_preview_is_believed_only_when_the_shell_says_so(self):
        for mode, said in (("blocked", "the screen is locked"), ("absent", "did not show the preview"), ("dead", "did not show the preview")):
            with self.subTest(shell=mode):
                self.mode(mode)
                r = self.run_cli("--preview", "--style", "obsidian-clock")
                self.assertEqual((r.returncode, r.stdout), (1, ""))
                self.assertIn(said, r.stderr)

    def test_help(self):
        r = self.run_cli("--help")
        self.assertEqual(r.returncode, 0)
        for opt in ("--list", "--get-style", "--style ID", "--preview"):
            self.assertIn(opt, r.stdout)


class Power(unittest.TestCase):
    """4. Hidden means nothing: no window, no item, no shader, no timer. Read from the source."""

    @classmethod
    def setUpClass(cls):
        cls.c = code(read(SAVER))
        cls.win = block(cls.c, "PanelWindow {")

    def test_the_window_exists_only_while_the_saver_is_shown(self):
        self.assertEqual(self.c.count("PanelWindow {"), 1)
        variants = block(self.c, "Variants {")
        self.assertRegex(variants, r"^Variants \{\s*model: saver\.shown \? Quickshell\.screens : \[\]")
        self.assertIn(self.win, variants, "and that one window is the Variants' own")

    def test_everything_that_draws_or_ticks_is_inside_that_window(self):
        for what in ("HeadlinerSky {", "SkyConstellations {", "SystemClock {", "Loader {", "Text {",
                     "NumberAnimation", "Behavior on"):
            with self.subTest(item=what):
                self.assertGreater(self.c.count(what), 0)
                self.assertEqual(self.c.count(what), self.win.count(what), "none of it outside the window")

    def test_what_is_outside_the_window_runs_once_and_stops(self):
        outside = self.c.replace(self.win, "")
        timers = re.findall(r"Timer \{[^{}]*\}", outside)
        self.assertEqual(len(timers), 3, "the arming delay and the two idle re-arms")
        for t in timers:
            self.assertNotIn("repeat", t)
            self.assertNotRegex(t, r"running:\s*true")
        self.assertNotIn("Timer {", re.sub(r"Timer \{[^{}]*\}", "", outside))

    def test_only_the_chosen_style_is_built(self):
        loaders = re.findall(r"Loader \{\s*anchors\.fill: parent\s*active: ([^\n]+)", self.win)
        self.assertEqual(loaders, ["win.classic", "win.oled"])
        self.assertEqual(self.win.count("Loader {"), 2, "and there is no third way in")
        for item in ("ShaderEffect {", "HeadlinerSky {", "SkyConstellations {", "Behavior on", "NumberAnimation"):
            for part in re.split(r"Loader \{", self.win)[:1]:
                self.assertNotIn(item, part, "nothing that draws live sits beside the Loaders")

    def test_neither_face_brings_a_clock_or_a_shader_of_its_own(self):
        self.assertNotIn("ShaderEffect", self.c)
        self.assertNotIn("Timer {", self.win)
        self.assertNotIn("repeat: true", self.c)

    def test_the_oled_face_has_no_timer_of_its_own(self):
        oled = block(self.win[self.win.index("active: win.oled"):], "sourceComponent: Item {")
        self.assertNotIn("Timer", oled)
        self.assertNotIn("ShaderEffect", oled)
        self.assertNotIn("Image", oled)
        self.assertIn("tick.date.getHours() * 60 + tick.date.getMinutes()", oled, "it moves on the minute clock it already has")
        self.assertEqual(len(re.findall(r"Behavior on [xy] \{\s*enabled: !Prefs\.reducedMotion", oled)), 2)
        self.assertRegex(self.win, r'\n            color: "black"\n', "and the ground is #000000")
        self.assertRegex(self.win, r"SystemClock \{\s*id: tick\s*enabled: win\.visible\s*precision: SystemClock\.Minutes")

    def test_nothing_runs_unbounded_or_reads_the_screen_per_item(self):
        for bad in (r"\bFrameAnimation\b", r"Animation\.Infinite", r"\bloops:", r"layer\.enabled", r"\bScreen\.[a-zA-Z]",
                    r"running:\s*true\b"):
            with self.subTest(pattern=bad):
                self.assertNotRegex(self.c, bad)

    def test_the_settings_section_draws_nothing_live(self):
        page = code(read(PAGE))
        card = block(page, 'SetCard {\n        heading: qsTr("Screensaver style")')
        for bad in ("ShaderEffect", "Timer", "Animation", "Image", "Canvas", "Loader", "LockEarth", "HeadlinerSky"):
            with self.subTest(item=bad):
                self.assertNotIn(bad, card)
        self.assertNotRegex(page, r"saver_\w+\.frag", "the page never loads a scene's shader")


def qmllint():
    for c in ("/usr/lib/qt6/bin/qmllint", shutil.which("qmllint6"), "/usr/lib64/qt6/bin/qmllint", shutil.which("qmllint-qt6")):
        if c and os.path.isfile(c):
            v = subprocess.run([c, "--version"], capture_output=True, text=True)
            if re.search(r"qmllint 6\.", v.stdout + v.stderr):
                return c
    return None


class Lint(unittest.TestCase):
    """5. Qt 6 qmllint, as the lint gate runs it (scripts/lint_gates.py)."""

    LINE = re.compile(r"^(Warning|Error): (.+?):(\d+):(\d+): (.*) \[([A-Za-z0-9_.-]+)\]$")

    def test_qmllint_has_no_error_and_nothing_above_the_baseline(self):
        tool = qmllint()
        if not tool:
            self.skipTest("Qt 6 qmllint is not installed (Qt 5's prints nothing even for a syntax error)")
        allowed = {}
        base = os.path.join(REPO, "scripts", "lint-baseline", "qml.txt")
        if os.path.isfile(base):
            for ln in read(base).splitlines():
                parts = ln.split("\t")
                if len(parts) == 3 and parts[0].isdigit():
                    allowed[(parts[1], parts[2])] = int(parts[0])
        for path in (SAVER, PAGE):
            rel = os.path.relpath(path, REPO)
            with self.subTest(file=rel):
                r = subprocess.run([tool, "--max-warnings", "-1", "-I", "/usr/lib/qt6/qml", "-I", "/usr/lib64/qt6/qml", "-I", SHELL, path],
                                   capture_output=True, text=True)
                found, errors = {}, []
                for ln in (r.stdout + r.stderr).splitlines():
                    m = self.LINE.match(ln)
                    if not m:
                        continue
                    if m.group(1) == "Error":
                        errors.append(ln)
                    else:
                        found[m.group(6)] = found.get(m.group(6), 0) + 1
                self.assertEqual(errors, [])
                self.assertNotRegex(r.stdout + r.stderr, r"(?m)^Error:")
                if os.path.isfile(base):
                    over = {k: n for k, n in found.items() if n > allowed.get((rel, k), 0)}
                    self.assertEqual(over, {}, "warnings above scripts/lint-baseline/qml.txt")


class Leaks(unittest.TestCase):
    """6. Nothing of the owner's own in a file that ships."""

    def test_no_private_name_in_any_file_of_the_ticket(self):
        words = [a + b for a, b in (("gow", "ski"), ("skar", "biec"), ("ku", "sal"), ("mj", "_bot"))]
        for path in TICKET_FILES:
            if not os.path.isfile(path):
                continue                                         # (bin/ is not beside the live shell folder)
            with open(path, "rb") as f:
                data = f.read().lower()
            for w in words:
                with self.subTest(file=os.path.relpath(path, REPO), word=w[:3] + "..."):
                    self.assertNotIn(w.encode(), data)
            self.assertNotRegex(data.decode("utf-8", "replace"), r"/home/[a-z]", "and no home path")


if __name__ == "__main__":
    unittest.main()
