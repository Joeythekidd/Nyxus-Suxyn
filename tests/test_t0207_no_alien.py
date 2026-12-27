#!/usr/bin/env python3
"""T-0207: no alien in 2.0. Nobody can see it or choose it, and whoever had it on gets the NYXUS look.

    python3 tests/test_t0207_no_alien.py            everything
    python3 tests/test_t0207_no_alien.py --static   without the parts that start a (headless) shell

  Pictures   none of the pictures that show the alien is where the shell, the image or a package takes files from,
             except the greeter's own four, which nothing draws (the greeter is under the owner's Rule 0).
  Drawing    no shell file names a component, a picture or the line art that drew it.
  Words      no text a person can read says alien or Ocular: the shell's strings, the catalogues, the compiled
             translations, Help, the settings index, the app menu, the wallpaper names, the public pages. The emoji
             picker keeps Unicode's own names for its emoji.
  Archive    everything that left is in archive/alien-1224/ and the restore script puts each file back where it was;
             neither the image builder nor a package takes from archive/.
  Settings   the REAL Prefs.qml and the two REAL Settings pages, loaded headless on settings files an older Nyxus
             wrote: the ALIEN mark, the Ocular scene, the desktop figure, nonsense, and nothing at all.
  Welcome    the REAL Welcome, walked through its eight steps with High contrast off and on: every step but the first
             (its wordmark is its picture) shows exactly one drawn picture, its own.
  Sounds     the REAL shell.qml puts the NYXUS sound theme back for whoever had the ALIEN mark and its sounds, and
             leaves everyone else's sound theme alone; nyxus-sound itself plays the NYXUS set whatever theme is stored.
  Wallpaper  the picture once called Alien World is a banded planet: it is offered under its new name only.

Every run has its own HOME and runtime folder, no session bus and no system bus, and opens no window on any screen.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
ARCHIVE = REPO / "archive/alien-1224"
WORD = re.compile(r"\balien\b|\bocular\b", re.I)
bad = 0


def ok(cond, msg, detail="") -> None:
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or not detail else ": %s" % (detail,)))
    if not cond:
        bad += 1


def text(p: Path) -> str:
    return p.read_text(encoding="utf-8")


def code(src: str) -> str:
    """QML or JS without its comments (a // inside a string is not one)."""
    return re.sub(r'"(?:[^"\\\n]|\\.)*"|\'(?:[^\'\\\n]|\\.)*\'|/\*.*?\*/|//[^\n]*', lambda m: m.group(0) if m.group(0)[0] in "\"'" else " ", src, flags=re.S)


# What ships of the shell: PKGBUILD and build-iso.sh leave tests/ and archive/ out.
SHELL = [p for p in sorted(QS.rglob("*")) if p.is_file() and not {"tests", "archive", "__pycache__"} & set(p.relative_to(QS).parts)]
QML = [p for p in SHELL if p.suffix in (".qml", ".js")]
GREETER = QS / "greeter"

# where each archived file was
WAS = {"LockOcular.qml": "quickshell", "ConstellationData.qml": "quickshell", "Companion.qml": "quickshell", "SigilMark.qml": "quickshell",
       "companion-back.png": "quickshell", "companion-front.png": "quickshell", "companion-side.png": "quickshell",
       "companion-threequarter.png": "quickshell", "ocular-sdf.png": "quickshell/textures", "ocular-eyes.png": "quickshell/textures",
       "aurora.frag": "quickshell/shaders", "aurora.frag.qsb": "quickshell/shaders"}


def pictures() -> None:
    print("pictures and drawing")
    sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
    gone = {sha(ARCHIVE / n): n for n in WAS if n.endswith(".png") and (ARCHIVE / n).is_file()}
    ok(len(gone) == 6, "the six pictures of it are in the archive", len(gone))
    places = [REPO / d for d in ("quickshell", "hypr", "icons", "boot", "installer", "docs/assets", "share", "skel", "opt", "swaync", "wlogout", "rofi")]
    back = [str(p.relative_to(REPO)) for d in places if d.is_dir() for p in d.rglob("*.png") if p.is_file() and sha(p) in gone]
    ok(not back, "none of them is anywhere files are shipped from", back)
    names = r"\b(?:LockOcular|ConstellationData|Companion|SigilMark)\b|companion-(?:back|front|side|threequarter)|ocular-(?:sdf|eyes)\.png|\baurora\.frag|M32 5 C46 5"
    hits = sorted({"%s: %s" % (p.relative_to(QS), m) for p in QML + [QS / "qmldir"] for m in re.findall(names, re.sub(r"(?m)^#.*$", "", code(text(p))))})
    ok(not hits, "no shell file names a component, a picture or the line art that drew it", hits)
    # the greeter's own copies: in the tree, drawn by nothing
    used = [str(p.relative_to(QS)) for p in QML if re.search(r"\bOcularMark\s*\{|sigil-mark-alien|nyxus-logo-mark", code(text(p)))]
    ok(not used, "the greeter's old mark is drawn by nothing", used)
    r = subprocess.run(["git", "-C", str(REPO), "grep", "-lF", "NYXUS_GREET_THEME", "--", ":!docs/history", ":!archive", ":!" + str(Path(__file__).relative_to(REPO))],
                       capture_output=True, text=True)
    ok(r.stdout.split() == ["quickshell/greeter/Greeter.qml"], "nothing sets the variable that turns the greeter's old password signs on", r.stdout.split() or r.stderr)


def words() -> None:
    print("words")
    said = re.compile(r'\bqs(?:Tr|TrId|Translate)\(((?:\s*"(?:[^"\\]|\\.)*"\s*[,+]?)+)')
    hits = sorted({"%s: %s" % (p.relative_to(QS), re.sub(r"\s+", " ", m)[:80]) for p in QML for m in said.findall(code(text(p))) if WORD.search(m)})
    ok(not hits, "no text the shell shows says it", hits)
    hits = sorted({"%s: %s" % (p.relative_to(QS), m) for p in QML if p.name.startswith("Settings") for m in WORD.findall(code(text(p)))})
    ok(not hits, "Settings search does not find it", hits)
    for p in sorted((QS / "i18n").iterdir()):
        if p.suffix in (".po", ".pot", ".tsv"):
            t = "\n".join(ln for ln in text(p).splitlines() if not ln.startswith("#"))
            ok(not WORD.search(t), "i18n/%s does not say it" % p.name, WORD.findall(t))
        elif p.suffix == ".qm":
            raw = p.read_bytes()
            # the translations are UTF-16 at either offset; whole words only, because CALIENTE is Spanish for hot
            both = [raw[i:].decode("utf-16-be", "replace") for i in (0, 1)] + [raw.decode("latin-1")]
            found = sorted({m for t in both for m in WORD.findall(t)})
            ok(not found, "i18n/%s does not say it" % p.name, found)
    pages = [QS / "nyxus_help_content.py", REPO / "README.md", REPO / "docs/USER-GUIDE.md", REPO / "docs/V2-HIGHLIGHTS.md", REPO / "docs/UPGRADING.md",
             REPO / "docs/NYXUS-SYSTEM-BLUEPRINT.md", REPO / "docs/NYXUS-SYSTEM-BLUEPRINT.html", REPO / "docs/index.html", REPO / "docs/dev/release-2.0.md",
             *sorted((REPO / "docs/craft").glob("*.html")), *sorted((REPO / "applications").glob("*.desktop"))]
    hits = sorted({"%s: %s" % (p.relative_to(REPO), m) for p in pages if p.is_file() for m in WORD.findall(text(p))})
    ok(not hits, "Help, the guide, the public pages and the app menu do not say it (%d files)" % len(pages), hits)


def archived() -> None:
    print("archive")
    there = {p.name for p in ARCHIVE.iterdir()}
    ok(there == set(WAS) | {"RESTORE.md", "restore.sh"}, "the archive holds what left, the note and the script", sorted(there ^ (set(WAS) | {"RESTORE.md", "restore.sh"})))
    r = subprocess.run(["bash", str(ARCHIVE / "restore.sh"), "--dry-run"], capture_output=True, text=True)
    plan = dict(ln.split(" -> ") for ln in r.stdout.splitlines() if " -> " in ln)
    ok(r.returncode == 0 and plan == {n: "%s/%s" % (d, n) for n, d in WAS.items()}, "its script puts every file back where it was", r.stdout + r.stderr)
    note = text(ARCHIVE / "RESTORE.md")
    ok("restore.sh --apply" in note and all(n in note for n in WAS if n.endswith(".qml")), "its note says how, and names what left")
    takes = []
    for p in [REPO / "iso-builder/build-iso.sh", REPO / "packaging/common.sh", *sorted((REPO / "packaging").glob("*/PKGBUILD"))]:
        for ln in text(p).splitlines():
            if re.search(r"^\s*(?:nyxus_copy_tree|cp|rsync|install|mirror)\b.*(?<![\w/-])(?:\"?\$\{?(?:REPO|ROOT|srcdir)[^ ]*/)?archive/", ln):
                takes.append("%s: %s" % (p.relative_to(REPO), ln.strip()[:90]))
    ok(not takes, "neither the image builder nor a package takes a file from archive/", takes)


# ── the live parts ────────────────────────────────────────────────────────────────────────────────────────────────────
# Under scripts/run-tests.sh the first `qs` and `cage` on PATH only print TRIPWIRE. These runs are sealed, so they take the
# real programs by full path; PATH itself goes to the shell under test untouched.
def real(tool: str) -> str | None:
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) + ["/usr/bin"]:
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


PROBE = """import Quickshell
import QtQuick
ShellRoot {
    id: root
    // every text on the page that is not hidden by its own switch; `rows` are the options a choice offers
    function walk(o, out, seen) {
        if (!o || seen.indexOf(o) >= 0) return;
        seen.push(o);
        if (o.available === false && o.unavailableReason !== undefined) return;
        ["text", "title", "sub", "note", "brief", "heading", "label"].forEach(function (k) { if (typeof o[k] === "string" && o[k] !== "") out.push(o[k]); });
        if (o.options && o.options.length !== undefined)
            for (var j = 0; j < o.options.length; ++j) if (o.options[j] && o.options[j].label) out.push(String(o.options[j].label));
        var kids = o.data || o.children || [];
        for (var i = 0; i < kids.length; ++i) walk(kids[i], out, seen);
    }
    function words(o) { var out = []; walk(o, out, []); return out; }
    Item { width: 1100; height: 800
        SetPageAppearance { id: look; width: 1000 }
        SetPageScreenlock { id: lock; width: 1000 }
    }
    Timer { interval: 3500; running: true; onTriggered: {
        console.log("T207 " + JSON.stringify({ mark: Prefs.markTheme, scene: Prefs.lockScene, was: Prefs.alienWasOn, fog: Prefs.barFogTone,
            figure: Prefs.companionEnabled === undefined ? "gone" : "there", pageScene: lock.scene, sceneLabel: lock.sceneLabel,
            look: root.words(look), lock: root.words(lock) }));
        Qt.quit(); } }
}
"""


def sealed(work: Path, settings: dict | None, sounds: str = "nyxus") -> dict:
    home = work / "h"
    (home / ".config/nyxus").mkdir(parents=True)
    (work / "r").mkdir(mode=0o700)
    (work / "bin").mkdir()
    if settings is not None:
        (home / ".config/nyxus/settings.json").write_text(json.dumps(settings))
    for tool in ("hyprctl", "udevadm", "nyxus-brightness"):
        (work / "bin" / tool).write_text("#!/bin/sh\nexit 0\n")
    # the stored sound theme is this stand-in's, never the account's; the sound helper only writes down what it was asked
    (work / "bin/gsettings").write_text('#!/bin/sh\n[ "$1 $3" = "get theme-name" ] && echo "\'%s\'"\nexit 0\n' % sounds)
    (work / "bin/nyxus-sound").write_text('#!/bin/sh\necho "$*" >> "%s"\n' % (work / "sound.log"))
    for p in (work / "bin").iterdir():
        p.chmod(0o755)
    return {"PATH": "%s%s%s" % (work / "bin", os.pathsep, os.environ.get("PATH", "/usr/bin")), "NYXUS_BIN_DIR": str(work / "bin"), "LANG": "C.UTF-8",
            "HOME": str(home), "XDG_RUNTIME_DIR": str(work / "r"), "QT_QPA_PLATFORM": "offscreen", "PYTHONDONTWRITEBYTECODE": "1",
            "NYXUS_LOOK_SOCK": str(work / "no-look.sock"), "NYXUS_LOOK_FILE": str(work / "no-look-state/look"),
            "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus"}


def tree(work: Path) -> Path:
    shutil.copytree(QS, work / "t/quickshell", ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "tests"))
    return work / "t/quickshell"


def load(qs: str, settings: dict | None) -> tuple[dict | None, str, str]:
    work = Path(tempfile.mkdtemp(prefix="t207-"))
    try:
        env = sealed(work, settings)
        (tree(work) / "zz_t0207.qml").write_text(PROBE, encoding="utf-8")
        r = subprocess.run(["timeout", "-k", "5", "90", qs, "-p", str(work / "t/quickshell/zz_t0207.qml")], env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        m = re.search(r"T207 (\{.*\})", log)
        f = work / "h/.config/nyxus/settings.json"
        return (json.loads(m.group(1)) if m else None), (f.read_text() if f.is_file() else ""), log
    finally:
        shutil.rmtree(work, ignore_errors=True)


ORBIT = {"schema_version": 5}
CASES = {      # what the file holds -> the scene the lock screen draws
    "a new account": (None, "sky"),
    "the ALIEN mark, no scene chosen (its lock screen was the Ocular)": ({**ORBIT, "mark_theme": "alien"}, "sky"),
    "the ALIEN mark, the Ocular, the figure on the desktop": ({**ORBIT, "mark_theme": "alien", "lock_scene": "ocular", "companion_enabled": True, "bar_fog_tone": "alien"}, "sky"),
    "the ALIEN mark and On the Moon": ({**ORBIT, "mark_theme": "alien", "lock_scene": "earthrise"}, "earthrise"),
    "the NYXUS mark and the Ocular": ({**ORBIT, "mark_theme": "nyxus", "lock_scene": "ocular"}, "sky"),
    "words nobody offers": ({**ORBIT, "mark_theme": "x", "lock_scene": "y"}, "sky"),
}


def saved_settings(qs: str) -> None:
    print("saved settings, read by the real Prefs.qml and the real pages")
    fresh = None
    for what, (doc, scene) in CASES.items():
        got, after, log = load(qs, doc)
        if got is None:
            ok(False, "%s: the pages loaded" % what, log[-1500:])
            continue
        ok(got["mark"] == "nyxus" and got["scene"] == got["pageScene"] == scene, "%s: the NYXUS mark, and the lock screen and its page both say %s" % (what, scene),
           {k: got[k] for k in ("mark", "scene", "pageScene")})
        ok(got["was"] is bool(doc and doc.get("mark_theme") == "alien") and got["figure"] == "gone" and got["fog"] == "alien", "  no figure, and the bar's fog is the one it was", got["was"])
        seen = got["look"] + got["lock"]
        ok(len(got["look"]) > 60 and len(got["lock"]) > 40 and {"In orbit", "On the Moon", "Panel corners"} <= set(seen), "  both pages were read (%d and %d texts)" % (len(got["look"]), len(got["lock"])))
        ok(not [t for t in seen if WORD.search(t)] and "Mark" not in got["look"], "  neither page offers, names or explains it", [t[:80] for t in seen if WORD.search(t) or t == "Mark"])
        if doc is not None:
            ok(json.loads(after) == doc, "  reading the file did not change it", after[:200])
        if fresh is None:
            fresh = got
        elif scene == "sky":
            strip = lambda ts: [t for t in ts if "Reset" not in t and "differ" not in t]
            ok(strip(got["look"]) == strip(fresh["look"]) and strip(got["lock"]) == strip(fresh["lock"]), "  and both pages read as they do for a new account",
               sorted(set(strip(seen)) ^ set(strip(fresh["look"] + fresh["lock"])))[:6])
            ok(not any("Reset Appearance" == t for t in got["look"]) or "Reset Appearance" in fresh["look"], "  Appearance offers no Reset for a setting it does not show")


STEPS = ["manifesto", "hello", "you", "wifi", "wallpaper", "privacy", "keys", "done"]
WELCOME = """import Quickshell
import QtQuick
ShellRoot {
    id: root
    property int at: 0
    // the drawn pictures (EmptyArt) that are really on screen
    function drawn(o, out) {
        if (!o || o.visible === false || o.opacity === 0) return;
        if (o.has === true && o.ink !== undefined && typeof o.name === "string") out.push(o.name + " " + o.size);
        var kids = o.children || [];
        for (var i = 0; i < kids.length; ++i) drawn(kids[i], out);
    }
    Welcome { id: hello }
    Timer { interval: 2500; running: true; onTriggered: { Bus.openWelcome(); walk.start(); } }
    Timer { id: walk; interval: 900; repeat: true; property bool there: false
        onTriggered: {
            if (!there) { hello.go(root.at); there = true; return; }
            var out = []; root.drawn(hello.contentItem, out);
            console.log("T207W " + JSON.stringify({ step: hello.stepKey, open: hello.visible, hc: Theme.highContrast, bleed: Theme.mxBleed, drawn: out }));
            there = false; root.at++;
            if (root.at >= hello.steps.length) Qt.quit();
        } }
}
"""


def welcome(qs: str, cage: str) -> None:
    print("the welcome, step by step")
    for high in (False, True):
        work = Path(tempfile.mkdtemp(prefix="t207-"))
        try:
            env = sealed(work, {**ORBIT, "high_contrast": high})
            env.update({"QT_QPA_PLATFORM": "wayland", "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman"})
            (tree(work) / "zz_t0207.qml").write_text(WELCOME, encoding="utf-8")
            r = subprocess.run(["timeout", "-k", "5", "90", cage, "--", qs, "-p", str(work / "t/quickshell/zz_t0207.qml")], env=env, capture_output=True, text=True)
            log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
            rows = [json.loads(m) for m in re.findall(r"T207W (\{.*\})", log)]
            what = "High contrast %s" % ("on" if high else "off")
            # The black look's path is on in both runs. T-0209 made High contrast keep it (Theme.mxBleed is
            # "mx && (highContrast || Prefs.themeBleed)", pinned by tests/test_t0209_old_settings.py), so that no older look
            # comes up there; before T-0209 High contrast switched that path off, and this line expected that.
            ok([x["step"] for x in rows] == STEPS and all(x["open"] and x["hc"] is high and x["bleed"] is True for x in rows), "%s: all eight steps came up" % what, rows or log[-1500:])
            for x in rows:
                want = [] if x["step"] == "manifesto" else ["w-hello 232"] if x["step"] == "hello" else ["w-%s 144" % x["step"]]
                ok(x["drawn"] == want, "  %s: %s" % (x["step"], "its one picture" if want else "no drawn picture, the wordmark is its picture"), x["drawn"])
        finally:
            shutil.rmtree(work, ignore_errors=True)


def shell_sounds(qs: str, cage: str) -> None:
    print("sounds, asked for by the real shell.qml")
    had, never = {**ORBIT, "mark_theme": "alien", "companion_enabled": True}, {**ORBIT, "mark_theme": "nyxus"}
    for what, doc, sounds, want in (("the ALIEN mark and its sounds were on", had, "nyxus-alien", 1),
                                    ("the ALIEN mark was on, another sound theme since", had, "freedesktop", 0), ("it was never on", never, "nyxus-alien", 0)):
        work = Path(tempfile.mkdtemp(prefix="t207-"))
        try:
            env = sealed(work, doc, sounds)
            env.update({"QT_QPA_PLATFORM": "wayland", "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman"})
            r = subprocess.run(["timeout", "-k", "5", "15", cage, "--", qs, "-p", str(tree(work) / "shell.qml")], env=env, capture_output=True, text=True)
            log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
            asked = [ln for ln in (work / "sound.log").read_text().splitlines() if ln.startswith("set-theme")] if (work / "sound.log").is_file() else []
            errs = [ln for ln in log.splitlines() if re.search(r"ReferenceError|is not a type|TypeError|Failed to load configuration", ln)]
            ok(r.returncode == 124 and "Configuration Loaded" in log and not errs, "%s: the shell came up and stayed up" % what, (r.returncode, errs[:3] or log[-600:]))
            ok(asked == ["set-theme nyxus"] * want, "  the NYXUS sound theme is %s" % ("put back, once" if want else "not touched"), asked)
        finally:
            shutil.rmtree(work, ignore_errors=True)


def sound_helper() -> None:
    with tempfile.TemporaryDirectory(prefix="t207-") as d:
        t = Path(d)
        (t / "bin").mkdir()
        (t / "bin/gsettings").write_text("#!/bin/sh\necho \"'nyxus-alien'\"\n")
        (t / "bin/paplay").write_text('#!/bin/sh\necho "$*" >> "%s/played"\n' % t)
        for p in (t / "bin").iterdir():
            p.chmod(0o755)
        mine = t / "h/.local/share/sounds/nyxus/stereo"
        mine.mkdir(parents=True)
        (mine / "ui-notify.wav").write_bytes(b"RIFF")
        r = subprocess.run(["bash", str(REPO / "bin/nyxus-sound"), "notify"], capture_output=True, text=True,
                           env={"PATH": "%s:%s" % (t / "bin", os.environ.get("PATH", "/usr/bin")), "HOME": str(t / "h"), "LANG": "C.UTF-8"})
        played = (t / "played").read_text() if (t / "played").is_file() else ""
        ok(r.returncode == 0 and str(mine / "ui-notify.wav") in played and "alien" not in played, "nyxus-sound plays the NYXUS set while the stored theme is another", (r.returncode, played, r.stderr))
    ok({p.name for p in (REPO / "sounds").iterdir()} == {"nyxus"}, "one sound theme ships")


def wallpaper() -> None:
    print("wallpaper")
    names = [n for n in ("".join(ln.split("#", 1)[0].split()) for ln in text(QS / "wallpaper-set.list").splitlines()) if n]
    files = [p.name for p in (REPO / "hypr/walls").iterdir()] + [p.name for p in (REPO / "docs/assets").iterdir()]
    ok(not [n for n in names + files if "alien" in n.lower()] and "nyxus-banded-giant-4k" in names, "the banded planet is offered under its new name, and no picture carries the old one")
    with tempfile.TemporaryDirectory(prefix="t207-") as d:
        walls = Path(d) / ".config/hypr/walls"
        walls.mkdir(parents=True)
        for n in ("nyxus-alien-world-4k", "nyxus-banded-giant-4k"):       # an account that has a copy from before the rename too
            (walls / (n + ".png")).symlink_to(REPO / "hypr/walls/nyxus-banded-giant-4k.png")
        r = subprocess.run(["bash", str(REPO / "bin/nyxus-wallpaper-ctl"), "list"], capture_output=True, text=True,
                           env={"PATH": os.environ.get("PATH", "/usr/bin"), "HOME": d, "NYXUS_WALLPAPER_SET": str(QS / "wallpaper-set.list")})
        mine = [ln.split("\t")[0] for ln in r.stdout.splitlines() if d in ln]
        ok(mine == ["nyxus-banded-giant-4k"], "a copy an account still has under the old name is not offered a second time", (mine, r.stderr))
    ok('.replace(/^nyxus-alien-world/, "banded-giant")' in text(QS / "SetPageWallpaper.qml"), "and if that copy is the picture in use, Settings calls it by the new name")


def main() -> int:
    pictures()
    words()
    archived()
    wallpaper()
    if "--static" not in sys.argv:
        qs, cage = os.environ.get("QS_BIN") or real("qs"), real("cage")
        if qs:
            saved_settings(qs)
        else:
            print("  SKIP  quickshell is not installed: the settings were not loaded")
        if qs and cage:
            welcome(qs, cage)
            shell_sounds(qs, cage)
        else:
            print("  SKIP  cage or quickshell is not installed: neither the welcome nor shell.qml was started")
    sound_helper()
    print("\ntest_t0207_no_alien: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
