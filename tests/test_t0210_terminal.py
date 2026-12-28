#!/usr/bin/env python3
"""T-0210: a new terminal is pitch black and opens under the NYXUS header.

1. ghostty/config, and what nyxus-ghostty-theme writes when the look is set back, have exactly the colours below. No colour
   of the older terminal is left in ghostty/, and the tab bar is black, white and wine.
2. The header: a real bash in a real pseudo terminal, started the way Ghostty starts one (its own integration script when
   Ghostty is installed, and always a stand-in that does the same steps). Drawn once, again after `clear`, not at all when it
   is switched off or the account draws its own, and never for a script or a shell that Ghostty did not start.
3. The session names the program, the commands of docs/UPGRADING.md do what they say, and the archive can be put back.
"""
import fcntl
import os
import pathlib
import re
import select
import shutil
import struct
import subprocess
import sys
import tempfile
import termios
import time
import unittest

REPO = pathlib.Path(__file__).resolve().parent.parent
GH = REPO / "ghostty"
HEADER = REPO / "bin/nyxus-terminal-header"
REAL = pathlib.Path("/usr/share/ghostty/shell-integration/bash/ghostty.bash")

WANT = {"background": "#000000", "foreground": "#f3eef2", "cursor-color": "#f3eef2", "cursor-text": "#000000",
        "selection-background": "#2c182a", "selection-foreground": "#ffffff"}
PALETTE = ["#050407", "#ff2d55", "#6fd08c", "#e6923f", "#8a7fd8", "#b06cff", "#b07aa8", "#edf1ff",
           "#6e6870", "#ff5c7a", "#9fe0b0", "#d8a464", "#a49af0", "#ed9bf7", "#d8b4d2", "#ffffff"]
SHIPPED = {"background-opacity": "0.88", "window-padding-x": "16", "window-padding-y": "12", "font-family": "JetBrains Mono Nerd Font",
           "font-size": "12", "window-decoration": "false", "cursor-style": "block", "confirm-close-surface": "false",
           "background-image": "~/.config/ghostty/nyxus-material-black.png", "background-image-fit": "cover"}
OLD = ("#020506", "#7fe8ff", "#274b7a", "#6c76a8", "#2cf597", "#77f9bc", "#7a63f0", "#6b7bff", "#4f7fa6",     # the older text colours
       "#040b0e", "#071318", "#a8aecc", "#d96b3c", "#f2955f", "46, 146, 232", "#2e92e8")                       # and tab bar

# What Ghostty's own bash script does at the start, step by step (1.4.0): see /usr/share/ghostty/shell-integration/bash.
STAND_IN = r'''if [[ "$-" != *i* ]]; then builtin return; fi
if [ -n "$GHOSTTY_BASH_INJECT" ]; then
  builtin unset ENV GHOSTTY_BASH_INJECT
  builtin set +o posix
  [ -r /etc/bash.bashrc ] && builtin source /etc/bash.bashrc
  if [[ -z "$GHOSTTY_BASH_RCFILE" ]]; then GHOSTTY_BASH_RCFILE="$HOME/.bashrc"; fi
  [ -r "$GHOSTTY_BASH_RCFILE" ] && builtin source "$GHOSTTY_BASH_RCFILE"
  builtin unset GHOSTTY_BASH_RCFILE
fi
_title() { if [[ "$GHOSTTY_SHELL_FEATURES" == *title* ]]; then printf '\e]2;by ghostty\a'; fi; }
PROMPT_COMMAND+=(_title)
'''
RC = "PS1='READY> '\nMINE=1\n"
FOOT = "╚═╝  ╚═══╝"             # stands in the last line of the block letters, and nowhere else
SMALL = "█▄ █ █▄█ ▀▄▀"


def settings(text):
    out, pal = {}, {}
    for line in text.splitlines():
        m = re.match(r"\s*([a-z-]+)\s*=\s*(.*?)\s*$", line)
        if m and m[1] == "palette":
            n, c = m[2].split("=")
            pal[int(n)] = c.lower()
        elif m and m[1] != "config-file":
            out[m[1]] = m[2]
    return out, [pal.get(i) for i in range(16)]


def look(name, home):
    subprocess.run([sys.executable, str(GH / "nyxus-ghostty-theme"), name], check=True, env={**os.environ, "XDG_CONFIG_HOME": home})
    return pathlib.Path(home, "ghostty/nyxus-look.conf").read_text()


class Colours(unittest.TestCase):
    def same(self, text, where):
        got, pal = settings(text)
        self.assertEqual({k: got.get(k, "").lower() for k in WANT}, WANT, where)
        self.assertEqual(pal, PALETTE, where)
        return got

    def test_config(self):
        got = self.same((GH / "config").read_text(), "ghostty/config")
        self.assertEqual({k: got.get(k) for k in SHIPPED}, SHIPPED)
        includes = re.findall(r"^config-file = (.*)$", (GH / "config").read_text(), re.M)
        self.assertEqual(includes[-1], "?~/.config/nyxus/terminal/user.conf", "what a person chose in Settings is read last")

    def test_reset_of_the_look(self):
        with tempfile.TemporaryDirectory() as d:
            self.same(look("ice", d), "first run")
            self.assertNotIn("#f3eef2", look("magma", d))
            self.same(look("ice", d), "back from another look")

    def test_no_old_colour(self):
        for f in sorted(GH.iterdir()):
            if f.suffix == ".png":
                continue
            text = f.read_text().lower()
            text = re.sub(r'magma = """.*?"""', "", text, flags=re.S)       # another look, chosen by hand
            self.assertEqual([c for c in OLD if c in text], [], f.name)

    def test_tab_bar_is_black_white_and_wine(self):
        css = re.sub(r"/\*.*?\*/", "", (GH / "nyxus-terminal.css").read_text(), flags=re.S)
        seen = [tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)) for h in re.findall(r"#([0-9a-fA-F]{6})\b", css)]
        seen += [tuple(map(int, m)) for m in re.findall(r"rgba\((\d+), (\d+), (\d+)", css)]
        self.assertGreater(len(seen), 10)
        for c in seen:
            self.assertTrue(c == (0x70, 0x18, 0x48) or max(c) - min(c) <= 8, "a colour in the tab bar: #%02x%02x%02x" % c)

    def test_picture(self):
        data = (GH / "nyxus-material-black.png").read_bytes()
        self.assertEqual(struct.unpack(">II", data[16:24]), (2560, 1440))
        self.assertFalse((GH / "nyxus-material.png").exists())
        try:
            from PIL import Image
        except ImportError:
            return
        r, g, b = (hi for _, hi in Image.open(GH / "nyxus-material-black.png").convert("RGB").getextrema())
        self.assertLessEqual(max(r, g, b), 40, "the picture is black")


class Term:
    """A bash in a pseudo terminal, started as Ghostty starts the shell of a window."""

    def __init__(self, rc=RC, size=(30, 80), script=None, argv=None, env=None, header=True):
        self.dir = tempfile.TemporaryDirectory()
        home = pathlib.Path(self.dir.name)
        if rc is not None:
            (home / ".bashrc").write_text(rc)
        if script is None:
            script = home / "integration.bash"
            script.write_text(STAND_IN)
        self.env = {"HOME": str(home), "USER": "demo", "PATH": str(REPO / "bin") + ":/usr/bin:/bin", "TERM": "xterm-256color", "LANG": "C.UTF-8",
                    "TERM_PROGRAM": "ghostty", "GHOSTTY_SHELL_FEATURES": "cursor:blink,path,title", "GHOSTTY_BIN_DIR": "/usr/bin", "HISTFILE": str(home / "hist")}
        if argv is None:
            argv = ["bash", "--posix"]
            self.env.update(ENV=str(script), GHOSTTY_BASH_INJECT="1")
        if header:
            self.env["GHOSTTY_BASH_RCFILE"] = str(HEADER)
        self.env.update(env or {})
        master, slave = os.openpty()
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", *size, 0, 0))
        self.fd, self.out, self.home, self.began = master, b"", home, time.monotonic()
        self.p = subprocess.Popen(argv, stdin=slave, stdout=slave, stderr=slave, env=self.env, cwd=home,
                                  preexec_fn=lambda: (os.setsid(), fcntl.ioctl(0, termios.TIOCSCTTY, 0)))
        os.close(slave)

    def until(self, word, secs=20):
        end = time.monotonic() + secs
        start = len(self.out)
        while word.encode() not in self.out[start:]:
            if not select.select([self.fd], [], [], max(0, end - time.monotonic()))[0]:
                raise AssertionError("no %r within %ss in: %r" % (word, secs, self.text()[-600:]))
            try:
                self.out += os.read(self.fd, 65536)
            except OSError:
                break
        return self

    def type(self, line, word="READY> "):
        os.write(self.fd, line.encode() + b"\n")
        # the echo of what was typed comes first, then the output and the next prompt
        return self.until(word)

    def text(self):
        return self.out.decode("utf-8", "replace").replace("\r", "")

    def plain(self):
        return re.sub(r"\x1b\][^\a\x1b]*(\a|\x1b\\)|\x1b\[[0-9;? ]*[A-Za-z]|\x1b\[\d q|\x01|\x02", "", self.text())

    def close(self):
        self.p.kill()
        self.p.wait()
        os.close(self.fd)
        self.dir.cleanup()


class Header(unittest.TestCase):
    def term(self, **kw):
        t = Term(**kw)
        self.addCleanup(t.close)
        return t

    def drawn(self, t):
        return t.text().count(FOOT)

    def test_once_and_again_after_clear(self):
        for script in [None] + ([REAL] if REAL.is_file() else []):
            t = self.term(script=script).until("READY> ")
            self.assertEqual(self.drawn(t), 1, str(script))
            # T-0317: 80 columns have the swirl left of the name; the numbers stand under the name and the wine line under both
            self.assertRegex(t.plain(), r"\n {23}cpu \d+%   mem \d+\.\d/\d+\.\dG   up \d+h\d+m\n━{68}─{11}\nREADY> ")
            t.type("echo $MINE$MINE")
            self.assertIn("\n11\n", t.plain(), "~/.bashrc was read")
            self.assertEqual(self.drawn(t), 1, "not at every prompt")
            # the six wide letters are white, the labels grey, the numbers light, and the line is wine and then dark wine;
            # every other colour is one of the swirl's, wine to cream: red its strongest part, never a blue or a green
            own = {"255;255;255", "143;134;140", "221;214;218", "112;24;72", "44;26;36"}
            seen = set(re.findall(r"38;2;(\d+;\d+;\d+)m", t.text()))
            self.assertLessEqual(own, seen)
            self.assertGreater(len(seen - own), 20, "the swirl has its own colours")
            for c in seen - own:
                r, g, b = map(int, c.split(";"))
                self.assertTrue(r >= 150 and r > g and r > b, c)
            self.assertIn("\x1b[38;2;112;24;72m" + "━" * 68 + "\x1b[38;2;44;26;36m" + "─" * 11, t.text())
            t.type("clear")
            self.assertEqual(self.drawn(t), 2, str(script))
            titles = re.findall(r"\x1b\]2;([^\a]*)\a", t.text())
            self.assertGreaterEqual(len(titles), 3)
            for x in titles:
                self.assertRegex(x, r"^ℕ𝕪𝕩𝕦𝕤    cpu \d+%    mem [\d.]+/[\d.]+G    up \d+h\d+m$")

    def test_off(self):
        t = self.term(rc="NYXUS_BANNER=0\n" + RC).until("READY> ").type("clear").type("echo $MINE$MINE")
        self.assertEqual(self.drawn(t), 0)
        self.assertNotIn("ℕ𝕪𝕩𝕦𝕤", t.text())
        self.assertIn("by ghostty", t.text(), "the title is Ghostty's own again")
        self.assertIn("\n11\n", t.plain())
        self.assertEqual(self.drawn(self.term(env={"NYXUS_BANNER": "0"}).until("READY> ")), 0)

    def test_an_account_with_a_header_of_its_own(self):
        own = RC + "_nyxus_big() { echo OWN-HEADER; }\n_nyxus_big\nclear() { command clear; _nyxus_big; }\nPROMPT_COMMAND+=('printf \"\\e]2;own title\\a\"')\n"
        t = self.term(rc=own).until("READY> ").type("clear")
        self.assertEqual((self.drawn(t), t.text().count("OWN-HEADER"), "ℕ𝕪𝕩𝕦𝕤" in t.text()), (0, 2, False))

    def test_never_for_anything_else(self):
        sh = ["bash", "-c", "echo hello; echo READY"]
        for name, kw in {"a script": {"argv": sh}, "a login script (ssh host command)": {"argv": ["bash", "-lc", "echo READY"]},
                         "a program, then a shell": {"argv": ["sh", "-c", "echo ran; exec bash"]},
                         "a shell Ghostty did not start": {"argv": ["bash", "-i"]},
                         "sudo -s and the text console": {"argv": ["env", "-u", "TERM_PROGRAM", "-u", "GHOSTTY_BASH_RCFILE", "bash", "-i"]},
                         "another terminal": {"env": {"TERM_PROGRAM": "other"}}}.items():
            t = self.term(**kw).until("READY")
            self.assertEqual(self.drawn(t), 0, name)
            self.assertNotIn("ℕ𝕪𝕩𝕦𝕤", t.text(), name)
        t = self.term().until("READY> ").type("bash")
        t.type("bash -c 'echo a script'").type("echo x | bash")
        self.assertEqual(self.drawn(t), 1, "a bash inside the terminal draws nothing")
        for argv in (["bash", "-c", "clear; true"], ["bash", "-i", "-c", "true"]):
            r = subprocess.run(argv, env={**t.env, "GHOSTTY_BASH_RCFILE": str(HEADER)}, stdin=subprocess.DEVNULL, capture_output=True, text=True)
            self.assertNotIn(FOOT, r.stdout + r.stderr)

    def test_not_on_a_pipe(self):
        with tempfile.TemporaryDirectory() as d:
            pathlib.Path(d, ".bashrc").write_text(RC)
            r = subprocess.run(["bash", "--norc", "-i", "-c", '. "$1"; echo "$MINE done"', "x", str(HEADER)], capture_output=True, text=True,
                               stdin=subprocess.DEVNULL, env={"HOME": d, "PATH": "/usr/bin", "TERM_PROGRAM": "ghostty"})
        self.assertEqual(r.stdout, "1 done\n")

    def test_exit_codes_and_history(self):
        t = self.term().until("READY> ").type("(exit 7)").type("echo code=$?").type("clear").type("echo code=$?").type("history")
        self.assertEqual(re.findall(r"^code=(\d+)$", t.plain(), re.M), ["7", "0"])
        self.assertEqual(re.findall(r"^ +\d+  (.*)$", t.plain(), re.M), ["(exit 7)", "echo code=$?", "clear", "echo code=$?", "history"])

    def test_the_accounts_own_prompt_commands_still_run(self):
        for own in ("PROMPT_COMMAND='echo OWN-ONE'\n", "PROMPT_COMMAND=('echo OWN-ONE' 'echo OWN-TWO')\n"):
            t = self.term(rc=RC + own).until("READY> ").type("true")
            for word in re.findall(r"OWN-\w+", own):
                self.assertEqual(len(re.findall("^%s$" % word, t.plain(), re.M)), 2, (own, word))
            self.assertIn("ℕ𝕪𝕩𝕦𝕤", t.text())

    def test_strict_shells(self):
        for rc in ("set -u\n", "set -e\n", "set -eu\nIFS=:\n", "alias clear='clear -x'\nPROMPT_COMMAND='LAST=$?'\n", "shopt -s nullglob failglob\nset -f\n", "false\n"):
            # Ghostty 1.4's own script ends a shell with `set -eu`, with or without the header: there the stand-in alone
            for script in [None] + ([REAL] if REAL.is_file() and "-eu" not in rc else []):
                t = self.term(rc=RC + rc, script=script).until("READY> ").type("clear").type("echo $MINE$MINE")
                self.assertEqual(self.drawn(t), 2, (rc, script))
                self.assertIn("\n11\n", t.plain(), (rc, script))
                self.assertNotRegex(t.plain(), r"unbound|syntax error|not found|bash:", (rc, script))

    def test_no_bashrc_and_a_clear_of_their_own(self):
        t = self.term(rc=None).until("$ ")
        self.assertEqual(self.drawn(t), 1)
        t = self.term(rc=RC + "clear() { echo MY-CLEAR; }\n").until("READY> ").type("clear")
        self.assertIn("\nMY-CLEAR\n", t.plain())
        self.assertEqual(self.drawn(t), 1)

    def test_sizes(self):
        for rows, cols, big, small in ((30, 50, 1, 0), (30, 40, 0, 1), (30, 24, 0, 1), (30, 20, 0, 0), (9, 80, 0, 1), (5, 80, 0, 0), (40, 200, 1, 0), (14, 60, 1, 0)):
            t = self.term(size=(rows, cols)).until("READY> ")
            self.assertEqual((self.drawn(t), t.text().count(SMALL)), (big, small), (rows, cols))
            for line in t.plain().split("\n"):
                self.assertLessEqual(len(line), min(cols, 92), (rows, cols, line))
            if cols >= 40:
                self.assertEqual(bool(re.search(r"up \d+h", t.plain())), rows > 5, (rows, cols))

    def test_the_swirl(self):
        """T-0218, T-0317: the swirl of the sign-in card stands LEFT of the name from 70 columns on (Ghostty's own window
        is 87 to 91 wide: the swirl that needed 92 was never seen, PRP-0555), and never pushes a line past the width."""
        for rows, cols, there in ((30, 70, 1), (30, 87, 1), (30, 91, 1), (30, 92, 1), (20, 200, 1), (14, 70, 1),
                                  (30, 69, 0), (30, 50, 0), (13, 120, 0)):
            t = self.term(size=(rows, cols)).until("READY> ")
            dots = re.findall("[\u2801-\u28ff]", t.plain())
            self.assertEqual(bool(dots), bool(there), (rows, cols))
            self.assertRegex(t.plain(), r"up \d+h", (rows, cols))
            for line in t.plain().splitlines():
                self.assertLessEqual(len(line), min(cols, 92), (rows, cols, line))
            if not there:
                continue
            self.assertEqual(self.drawn(t), 1, (rows, cols))
            lines = t.plain().splitlines()
            top = next(i for i, l in enumerate(lines) if "███╗   ██╗" in l)
            for l in lines[top:top + 6]:                      # 2 + the swirl's 18 + 3, then the name: always at column 23
                self.assertRegex(l[23:], r"^[█╚]", (rows, cols, l))
                self.assertNotRegex(l[23:], "[\u2801-\u28ff]", (rows, cols, l))
            self.assertEqual(sum(1 for l in lines[top:top + 6] if re.search("[\u2801-\u28ff]", l[:23])), 5, "five rows of dots")
            self.assertRegex(t.plain(), r"\n {23}cpu \d+%", (rows, cols))
        # dots need a terminal that can draw them: not the text console, and not a locale without UTF-8 (test_other_locales)
        t = self.term(env={"TERM": "linux"}).until("READY> ")
        self.assertEqual((self.drawn(t), re.findall("[\u2801-\u28ff]", t.plain())), (1, []))
        self.assertIn("━" * 46 + "\x1b", t.text())
        # without the swirl a wide window keeps the numbers beside the name, as before
        t = self.term(size=(30, 120), env={"TERM": "linux"}).until("READY> ")
        self.assertRegex(t.plain(), r"██║╚██╗██║  ╚██╔╝   ██╔██╗ ██║   ██║╚════██║     cpu \d+%")

    def test_pinned(self):
        """T-0317: with the header pinned the scene draws the swirl, the name and the line above the text, where they
        stay. Here only the numbers are printed, once: under the name, or at the left where the window is too narrow for
        the name. A terminal that only inherited the word (it draws no band) prints the whole header."""
        for rows, cols, lead in ((30, 90, 23), (30, 70, 23), (30, 69, 2), (30, 30, 2), (9, 200, 23)):
            for env in ({"TERM": "xterm-ghostty"}, {"TMUX": "/tmp/tmux-1000/default,1,0"}):
                t = self.term(size=(rows, cols), env=dict(env, NYXUS_HEADER="pinned")).until("READY> ")
                where = (rows, cols, env)
                self.assertEqual(self.drawn(t), 0, where)
                self.assertNotRegex(t.plain(), "[█━─\u2801-\u28ff]", where)
                lines = [l for l in t.plain().splitlines() if l.strip()]
                self.assertEqual(lines[-1], "READY> ", where)
                self.assertRegex(lines[-2], r"^ {%d}cpu \d+%%(   mem [\d.]+/[\d.]+G)?(   up \d+h\d+m)?$" % lead, where)
                self.assertEqual(len(lines), 2, where)
                self.assertLessEqual(len(lines[-2]), cols, where)
        # a sliver of a split keeps its lines for the work, pinned or not; NYXUS_BANNER=0 still means nothing at all
        t = self.term(size=(7, 80), env={"TERM": "xterm-ghostty", "NYXUS_HEADER": "pinned"}).until("READY> ")
        self.assertNotIn("cpu", t.plain())
        t = self.term(env={"TERM": "xterm-ghostty", "NYXUS_HEADER": "pinned", "NYXUS_BANNER": "0"}).until("READY> ")
        self.assertNotIn("cpu", t.plain())
        # the word alone is not enough: another terminal started from a pinned one has no band, so it gets all of it
        t = self.term(env={"NYXUS_HEADER": "pinned"}).until("READY> ")
        self.assertEqual(self.drawn(t), 1)
        # the numbers are in the title as before
        t = self.term(env={"TERM": "xterm-ghostty", "NYXUS_HEADER": "pinned"}).until("READY> ")
        self.assertRegex(t.text(), r"\x1b\]2;ℕ𝕪𝕩𝕦𝕤    cpu \d+%")

    def test_other_locales(self):
        for loc in ("C", "POSIX", "no_SUCH.ISO-8859-1"):
            t = self.term(env={"LANG": loc, "LC_ALL": loc}).until("READY> ")
            self.assertEqual(self.drawn(t), 1, loc)
            self.assertIn("━" * 46 + "\x1b", t.text(), loc)

    def test_start_up_time(self):
        def best(**kw):
            took = []
            for _ in range(5):
                t = Term(**kw).until("READY> ")
                took.append(time.monotonic() - t.began)
                t.close()
            return min(took)
        plain, with_it = best(header=False), best()
        print("start of a shell: %.0f ms without the header, %.0f ms with it" % (plain * 1000, with_it * 1000))
        self.assertLess(with_it - plain, 0.4)

    def test_as_a_command(self):
        with tempfile.TemporaryDirectory() as d:
            r = subprocess.run([str(HEADER), "--help"], capture_output=True, text=True, env={"HOME": d, "PATH": "/usr/bin"})
        self.assertEqual((r.returncode, r.stdout[:6]), (0, "usage:"))


class Ways(unittest.TestCase):
    def test_the_session_names_it(self):
        start = (REPO / "bin/nyxus-session-start").read_text()
        self.assertEqual(start, (REPO / "iso-builder/profile/airootfs/usr/local/bin/nyxus-session-start").read_text())
        block = re.search(r'^_nyx_header=.*?^unset -v _nyx_header$', start, re.M | re.S)[0]
        for path, want in ((str(REPO / "bin") + ":/usr/bin", str(HEADER)), ("/nowhere", "")):
            r = subprocess.run(["/usr/bin/bash", "-c", "set -euo pipefail\n" + block + '\necho "${GHOSTTY_BASH_RCFILE-}"'], capture_output=True, text=True,
                               env={"PATH": path})
            self.assertEqual((r.returncode, r.stdout.strip(), r.stderr), (0, want, ""), "without the program every terminal reads ~/.bashrc itself")
        self.assertRegex(start, r"dbus-update-activation-environment --systemd(?: \\\n[^\n]*)*GHOSTTY_BASH_RCFILE")
        self.assertLess(start.index(block), start.index("dbus-update-activation-environment --systemd"))

    def test_the_commands_of_the_upgrade_page(self):
        page = (REPO / "docs/UPGRADING.md").read_text()
        block = re.search(r"```bash\n(mv -T ~/\.config/ghostty .*?)```", page, re.S)[1]
        with tempfile.TemporaryDirectory() as d:
            old, chosen = pathlib.Path(d, ".config/ghostty"), pathlib.Path(d, ".config/nyxus/terminal/user.conf")
            for f in (old / "config", old / "nyxus-look.conf", chosen):
                f.parent.mkdir(parents=True, exist_ok=True)
                f.write_text("mine")
            shutil.copytree(GH, pathlib.Path(d, "skel/.config/ghostty"))
            subprocess.run(["bash", "-ec", block.replace("/etc/skel", d + "/skel")], check=True, env={"HOME": d, "PATH": "/usr/bin"})
            self.assertEqual((old / "config").read_bytes(), (GH / "config").read_bytes())
            self.assertFalse((old / "nyxus-look.conf").exists(), "the older look would win over the new colours")
            self.assertEqual(pathlib.Path(d, ".config/ghostty.before-2.0/config").read_text() + chosen.read_text(), "minemine")

    def test_the_archive(self):
        a = REPO / "archive/terminal-1224"
        self.assertTrue((a / "nyxus-material.png").is_file() and (a / "RESTORE.md").is_file() and os.access(a / "restore.sh", os.X_OK))
        self.assertRegex((REPO / "packaging/nyxus-desktop-defaults/shipped.sha256").read_text(), r"(?m)^24371a8f\w{56}  \.config/ghostty/nyxus-material\.png$")


if __name__ == "__main__":
    unittest.main(verbosity=2)
