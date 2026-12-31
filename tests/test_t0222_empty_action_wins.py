#!/usr/bin/env python3
"""T-0222 r3: the designed button beats the theme's pill, and ONLY the button outranks it.

r2 raised the whole state sheet to USER + 1, which made its dim fallback colours beat the
app chrome's near-white — the updater's check mark fell from 18.1:1 to 2.0:1 (VER-0547).
Now the faces stay at APPLICATION and only _BUTTON_CSS sits at USER + 1. This test checks
the split statically AND renders the REAL updater window, in its up-to-date state with
stubbed checkers, under the real user theme — the bare plate alone renders grey on every
build, because only the app's chrome paints the glyph white, so the app itself is the only
honest instrument. The glyph's brightness is then measured above the message line.
A render that cannot be made (queue timeout, dead window) is a FAILURE; only genuinely
missing tools say SKIP.

Run: python3 tests/test_t0222_empty_action_wins.py [TREE]
"""
import importlib.util, os, pathlib, re, shutil, subprocess, sys, tempfile

ROOT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
SRC = (ROOT / "opt" / "nyxus" / "nyxus_appkit.py").read_text(encoding="utf-8")
BAD = []

def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond or not detail else "\n       " + str(detail)[:200]))
    if not cond: BAD.append(what)

# ── the split, statically ────────────────────────────────────────────────
body = SRC[SRC.index("def _ensure_state_css"):]
body = body[:body.index("\ndef ")]
ok("_BUTTON_CSS" in SRC, "a separate button sheet exists")
ok(re.search(r"_BUTTON_CSS\.encode\(\)[\s\S]{0,220}PRIORITY_USER \+ 1", body) is not None,
   "the button sheet installs above the user theme")
ok(re.search(r"_STATE_CSS\.encode\(\)[\s\S]{0,220}PRIORITY_APPLICATION", body) is not None,
   "the state sheet is back at application priority, under the chrome's near-white")

def sheet(name):
    c = SRC[SRC.index(name):]
    i = c.index('"""'); return c[:c.index('"""', i + 3) + 3]

state = sheet("_STATE_CSS")
btn = sheet("_BUTTON_CSS") if "_BUTTON_CSS" in SRC else ""
for nm, css in (("state", state), ("button", btn)):
    sels = re.findall(r'^([.#]?[\w>:, .#\-]+?)\s*\{', css, re.M)
    loose = [x for s in sels for x in s.split(",") if ".nyx-" not in x]
    ok(not loose, "every selector in the %s sheet is .nyx-scoped" % nm, str(loose)[:150])
ok(".nyx-empty-action" not in state and "nyx-error-copy" not in state,
   "no button rule is left in the lower sheet")
ok(".nyx-empty-action:active" in btn, "the button has a pressed look of its own")
ok(".nyx-error-copy:active" in btn, "the error dialog's copy button has a pressed look of its own")

# ── the colour, rendered on the real updater ─────────────────────────────
STUBS = {
    "checkupdates": '#!/bin/sh\n[ "$ST" = empty ] && exit 2\nexit 2\n',
    "paru": "#!/bin/sh\nexit 0\n", "yay": "#!/bin/sh\nexit 0\n",
    "flatpak": "#!/bin/sh\nexit 0\n", "notify-send": "#!/bin/sh\nexit 0\n",
    "pkexec": "#!/bin/sh\nexit 0\n", "systemctl": "#!/bin/sh\nexit 0\n",
    "sudo": "#!/bin/sh\nexit 0\n", "timeshift": "#!/bin/sh\nexit 0\n",
    "snapper": "#!/bin/sh\nexit 1\n", "xdg-open": "#!/bin/sh\nexit 0\n",
    "pacman": "#!/bin/sh\nexit 0\n", "nyxus-update": "#!/bin/sh\nexit 2\n",
}

def render_colour():
    for tool in ("cage", "grim", "python3"):
        if not shutil.which(tool):
            print("  SKIP colour render: no " + tool); return None
    if importlib.util.find_spec("PIL") is None:
        print("  SKIP colour render: no PIL"); return None
    S = pathlib.Path(tempfile.mkdtemp(prefix="t0222c-", dir=os.environ.get("NYX_TEST_TMP") or None))
    try:
        (S / "xdg").mkdir(); (S / "xdg").chmod(0o700)
        (S / ".config" / "gtk-4.0").mkdir(parents=True)
        stubs = S / "stub"; stubs.mkdir()
        for n, c in STUBS.items():
            (stubs / n).write_text(c); (stubs / n).chmod(0o755)
        theme = ROOT / "gtk-4.0" / "gtk.css"
        if theme.exists():
            shutil.copy(theme, S / ".config" / "gtk-4.0" / "gtk.css")
        probe = S / "probe.py"
        probe.write_text(
            'import os, sys\n'
            'sys.argv = ["updater"]\n'
            'sys.path.insert(0, os.environ["NYXAPPS"])\n'
            'import nyxus_updater\n'
            'sys.exit(nyxus_updater.main() or 0)\n')
        shot = S / "plate.png"
        env = {"LANG": "C.UTF-8", "PATH": "%s:/usr/bin" % stubs, "HOME": str(S),
               "TMPDIR": str(S), "XDG_RUNTIME_DIR": str(S / "xdg"), "ST": "empty",
               "NYXAPPS": str(ROOT / "opt" / "nyxus"), "PYTHONDONTWRITEBYTECODE": "1",
               "PYTHONPATH": str(ROOT / "opt" / "nyxus"), "GSETTINGS_BACKEND": "memory",
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent",
               "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent",
               "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1",
               "WLR_RENDERER": "pixman"}
        lock = os.environ.get("NYX_HEAVY_LOCK", os.path.expanduser("~/.nyx-test/heavy.lock"))
        pathlib.Path(lock).parent.mkdir(parents=True, exist_ok=True)
        try:
            # -w 900: a busy heavy lane is a queue, not a failure; -o keeps the lock
            # descriptor out of everything the rig starts.
            subprocess.run(["flock", "-w", "900", "-o", lock, "nice", "-n", "10", "env", "-i"]
                           + ["%s=%s" % kv for kv in env.items()]
                           + ["timeout", "-k", "3", "45", "cage", "--", "sh", "-c",
                              "python3 -B %s & sleep 10; grim %s" % (probe, shot)],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=980)
        except subprocess.TimeoutExpired:
            return -1   # a queue timeout is a failure, never a pass or a skip
        if not shot.exists() or shot.stat().st_size == 0:
            return -1   # tools were present, so no picture is a failure too
        from PIL import Image as PILImage
        im = PILImage.open(shot).convert("RGB")
        px, (W, H) = im.load(), im.size
        # the message is the longest bright text line below the titlebar; the check
        # mark stands in the band above it, near the middle columns
        best_y, best_n = None, 0
        for y in range(80, H - 40, 2):
            n = sum(1 for x in range(W // 5, W * 4 // 5, 3) if max(px[x, y]) > 130)
            if n > best_n:
                best_n, best_y = n, y
        if best_y is None or best_n < 20:
            return -1   # no message line: the window never drew its plate
        return max(max(px[x, y])
                   for y in range(max(0, best_y - 90), max(0, best_y - 16))
                   for x in range(W // 2 - 90, W // 2 + 90))
    finally:
        shutil.rmtree(S, ignore_errors=True)

bright = render_colour()
if bright is not None:
    # approved look: the chrome's near-white glyph ≥ 200; the r2 fault crushed it to
    # rgb(67,65,68) ≈ ≤ 120 with antialiasing. -1 = the render could not be made: a failure.
    ok(bright >= 160, "the real updater's check mark renders near-white, not theme-crushed grey",
       "brightest glyph channel = %d (fault ≈ 68-120, approved ≥ 200; -1 = no render)" % bright)

if BAD:
    print("test_t0222_empty_action_wins: FAIL %d" % len(BAD))
    sys.exit(1)
if bright is None:
    print("test_t0222_empty_action_wins: SKIP")
    sys.exit(77)
print("test_t0222_empty_action_wins: PASS")
sys.exit(0)
