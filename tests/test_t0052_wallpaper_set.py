#!/usr/bin/env python3
"""T-0052: the wallpaper set is one list, and every place that offers wallpapers reads it.

  Set        quickshell/wallpaper-set.list names pictures that are in hypr/walls/ (no count is fixed here: the
             list is the set, so a picture the Owner adds later joins by one line).
  Picker     `nyxus-wallpaper-ctl list`, run in a home laid out as a new account's, offers exactly the set;
             the user's own pictures are always offered; without a list every whole picture is offered, as before.
  Pages      Settings > Wallpaper and the Welcome step take their list from that tool and walk no folder themselves.
  Photos     the album firstrun-io.py makes holds exactly the set.
  Rotation   nyxus-rotate-walls falls back to the set, and to nothing when there is no list.
  Choosers   the slideshow (nyxus-wall-cycle once) and the next-wallpaper key (nyxus-wall-next) set only pictures
             the picker offers, never the one that is up now, and walk no folder themselves (PRP-0091).
  Menu       the right-click wallpaper menu (nyxus-context-menu.sh wallpaper, the fallback menu) lists the same
             pictures and sets the one picked; its q032r pin is the script's sha256.
  Archive    what left hypr/walls/ is in archive/wallpapers-1219/ with a restore note and script, and no file in
             the tree still names an archived picture (the generator that makes some of them is the one exception).
  System art every picture path the builder, the boot art, the greeter and the helper apps name is still there.
  Labels     Head #722: no on-screen string carries the old look words ICE / Ice / MAGMA / Magma (CYAN and EMBER
             instead); the stored values behind them did not change. Lock*.qml and greeter/ are not read (Rule 0).
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
WALLS = REPO / "hypr/walls"
ARCHIVE = REPO / "archive/wallpapers-1219"
SETLIST = QS / "wallpaper-set.list"
CTL = REPO / "bin/nyxus-wallpaper-ctl"
PIC = {".png", ".jpg", ".jpeg", ".webp"}
# the tool's own rule for "not a whole picture" (bin/nyxus-wallpaper-ctl, the case line in `list`)
PART = re.compile(r"-bg$|-fg$|tile|taskbar|topbar|rightbar|^bar-|login-wall|hyprlock")
PASS = FAIL = 0


def check(ok: bool, what: str, detail: object = "") -> None:
    global PASS, FAIL
    if ok:
        PASS += 1
        print("PASS", what)
    else:
        FAIL += 1
        print("FAIL", what, detail)


def read_set(p: Path) -> list[str]:
    return [n for n in ("".join(ln.split("#", 1)[0].split()) for ln in p.read_text(encoding="utf-8").splitlines()) if n]


def env(home: Path, **more: str) -> dict:
    e = {k: v for k, v in os.environ.items() if not k.startswith("XDG_") and k != "NYXUS_WALLPAPER_SET"}
    e.update(HOME=str(home), PYTHONDONTWRITEBYTECODE="1", **more)
    return e


def new_home(t: Path, name: str, with_list: bool = True) -> Path:
    """A home as the image gives a new account: ~/.config/hypr/walls holds the tree's pictures, and
    ~/.config/quickshell holds the shell (here: only the list). Links, so 46 MB is not copied per home."""
    h = t / name
    w = h / ".config/hypr/walls"
    w.mkdir(parents=True)
    for p in WALLS.iterdir():
        if p.is_file():
            (w / p.name).symlink_to(p)
    (h / ".config/quickshell").mkdir()
    (h / ".config/quickshell/shell.qml").touch()      # what makes it a desktop of its own (nyxus-shell-path)
    if with_list and SETLIST.is_file():
        (h / ".config/quickshell/wallpaper-set.list").write_bytes(SETLIST.read_bytes())
    return h


def listing(home: Path, **more: str) -> list[list[str]]:
    r = subprocess.run(["bash", str(CTL), "list"], capture_output=True, text=True, env=env(home, **more), timeout=60)
    if r.returncode != 0 or r.stderr.strip():
        print("FAIL nyxus-wallpaper-ctl list ran clean", r.returncode, r.stderr[-300:])
        global FAIL
        FAIL += 1
    return [ln.split("\t") for ln in r.stdout.splitlines() if ln]


# ── the set ─────────────────────────────────────────────────────────────────
def the_set() -> list[str]:
    if not SETLIST.is_file():
        check(False, "quickshell/wallpaper-set.list is there")
        return []
    names = read_set(SETLIST)
    check(len(names) >= 1 and len(set(names)) == len(names), "the set list names at least one picture, each once", names)
    files = {p.stem: p for p in WALLS.iterdir() if p.is_file() and p.suffix.lower() in PIC}
    check(all(n in files for n in names), "every name on the list is a picture in hypr/walls/", [n for n in names if n not in files])
    check(not any(PART.search(n) for n in names), "none of them is a layer half, a tile or the sign-in wall", names)
    return names


# ── the picker ──────────────────────────────────────────────────────────────
def picker(t: Path, names: list[str]) -> None:
    h = new_home(t, "new")
    rows = listing(h)
    check(sorted(r[0] for r in rows) == sorted(names), "the picker of a new account offers exactly the set",
          sorted(r[0] for r in rows))
    check(all(len(r) == 4 and r[2] == "pack" and Path(r[1]).is_file() for r in rows),
          "each row is a real file from the account's own walls folder", rows)
    others = sorted(p.stem for p in WALLS.iterdir() if p.is_file() and p.suffix.lower() in PIC
                    and p.stem not in names and not PART.search(p.stem))
    shown = {r[0] for r in rows}
    check(not (shown & set(others)), "no system picture that stays in hypr/walls/ is offered (%d of them are whole pictures)" % len(others),
          sorted(shown & set(others)))

    own = h / ".local/share/nyxus/user-walls"
    own.mkdir(parents=True)
    (own / "my-own-photo.png").write_bytes(b"mine")
    (h / ".config/hypr/walls/stray-picture.png").write_bytes(b"stray")
    rows = listing(h)
    check(sorted(r[0] for r in rows) == sorted(names + ["my-own-photo"]) and ["my-own-photo", str(own / "my-own-photo.png"), "user", ""] in rows,
          "a picture the user added is offered too; a stray file in the walls folder is not", sorted(r[0] for r in rows))

    (t / "one.list").write_text("# only this\nstray-picture\n")
    rows = listing(h, NYXUS_WALLPAPER_SET=str(t / "one.list"))
    check(sorted(r[0] for r in rows) == ["my-own-photo", "stray-picture"], "the list decides: another list, another set",
          sorted(r[0] for r in rows))

    h2 = new_home(t, "no-list", with_list=False)
    (h2 / ".config/hypr/walls/stray-picture.png").write_bytes(b"stray")
    got = {r[0] for r in listing(h2) if r[2] == "pack"}
    check(got == set(names) | set(others) | {"stray-picture"},
          "without a list every whole picture is offered, as before (a picker is never left empty)", sorted(got))


def pages() -> None:
    def code(p: Path) -> str:
        return re.sub(r"(?m)(^|\s)//[^\n]*", r"\1", p.read_text(encoding="utf-8"))
    for f in ("SetPageWallpaper.qml", "Welcome.qml"):
        c = code(QS / f)
        check("nyxus-wallpaper-ctl list" in c and "hypr/walls" not in c and "backgrounds/nyxus" not in c,
              f"{f} asks nyxus-wallpaper-ctl for its list and walks no wallpaper folder itself")


# ── the Photos album ────────────────────────────────────────────────────────
def photos(t: Path, names: list[str]) -> None:
    h = new_home(t, "photos")
    r = subprocess.run([sys.executable, "-B", str(QS / "firstrun-io.py"), "seed"], capture_output=True, text=True,
                       env=env(h, NYXUS_LIVE_FLAG=str(t / "no-such-flag")), timeout=120)
    try:
        done = json.loads(r.stdout).get("done", {})
    except ValueError:
        done = {"error": r.stdout[-200:] + r.stderr[-200:]}
    album = h / "Pictures/Nyxus Wallpapers"
    got = sorted(p.stem for p in album.iterdir()) if album.is_dir() else []
    check(done.get("walls") == "added" and got == sorted(names), "the Photos album of a new account holds exactly the set", (done, got))
    check(all((album / (n + ".png")).is_file() and not (album / (n + ".png")).is_symlink()
              and (album / (n + ".png")).read_bytes() == (WALLS / (n + ".png")).read_bytes() for n in names if (WALLS / (n + ".png")).is_file()),
          "each is a copy of the picture, byte for byte")


# ── the rotation fallback ───────────────────────────────────────────────────
def rotation(t: Path, names: list[str]) -> None:
    h = new_home(t, "rotate")
    seen = set()
    for _ in range(24):
        r = subprocess.run(["bash", str(REPO / "bin/nyxus-rotate-walls"), "print"], capture_output=True, text=True, env=env(h), timeout=30)
        seen.add((r.returncode, Path(r.stdout.strip()).stem))
    check(all(rc == 0 and n in names for rc, n in seen) and len(seen) > 1,
          "with no rotation list of its own, nyxus-rotate-walls picks from the set", sorted(seen))
    h2 = new_home(t, "rotate-no-list", with_list=False)
    r = subprocess.run(["bash", str(REPO / "bin/nyxus-rotate-walls"), "print"], capture_output=True, text=True, env=env(h2), timeout=30)
    check(r.returncode == 1 and r.stdout == "" and r.stderr == "", "and picks nothing, quietly, when there is no list at all",
          (r.returncode, r.stdout, r.stderr))


# ── the slideshow and the next-wallpaper key (PRP-0091) ─────────────────────
def choosers(t: Path, names: list[str]) -> None:
    h = new_home(t, "choosers")
    own = h / ".local/share/nyxus/user-walls"
    own.mkdir(parents=True)
    (own / "my-own-photo.png").write_bytes(b"mine")
    offered = {r[0]: r[1] for r in listing(h)}
    # stand-ins, first on the tools' own PATH ($HOME/.local/bin): the setter writes down what it was given
    b = h / ".local/bin"
    b.mkdir(parents=True)
    (b / "nyxus-set-wallpaper").write_text('#!/bin/sh\nprintf "%s\\n" "$1" >> "$HOME/set.log"\n')
    (b / "notify-send").write_text("#!/bin/sh\nexit 0\n")
    for f in b.iterdir():
        f.chmod(0o755)
    now = offered.get(names[0], "") if names else ""
    (h / ".config/nyxus").mkdir()
    (h / ".config/nyxus/wallpaper.conf").write_text(f'WALLPAPER="{names[0] if names else ""}"\nWALLPAPER_PATH="{now}"\n')
    for tool, args in (("nyxus-wall-cycle", ["once"]), ("nyxus-wall-next", [])):
        log = h / "set.log"
        log.write_text("")
        rcs = set()
        for _ in range(30):
            r = subprocess.run(["bash", str(REPO / "bin" / tool), *args], capture_output=True, text=True, env=env(h), timeout=30)
            rcs.add(r.returncode)
        got = [ln for ln in log.read_text().splitlines() if ln]
        check(rcs == {0} and len(got) == 30 and set(got) <= set(offered.values()) and len(set(got)) > 1,
              f"{tool}: 30 picks, each a picture the picker offers (the set or the user's own)", (sorted(rcs), sorted(set(got) - set(offered.values()))[:4], len(got)))
        check(now != "" and now not in got, f"{tool}: never the wallpaper that is up now")
        code = "\n".join(ln for ln in (REPO / "bin" / tool).read_text(encoding="utf-8").splitlines() if not ln.lstrip().startswith("#"))
        check('"${WALLCTL}" list' in code and "find " not in code and "hypr/walls" not in code and "backgrounds/nyxus" not in code,
              f"{tool} asks nyxus-wallpaper-ctl for its pool and walks no folder itself")


# ── the right-click wallpaper menu (PRP-0091) ───────────────────────────────
def menu(t: Path, names: list[str]) -> None:
    import hashlib
    h = new_home(t, "menu")
    own = h / ".local/share/nyxus/user-walls"
    own.mkdir(parents=True)
    (own / "my-own-photo.png").write_bytes(b"mine")
    offered = {r[0]: r[1] for r in listing(h)}
    # stand-ins first on PATH: rofi writes down the rows it was given and answers with the line in ~/pick
    b = h / "stand-ins"
    b.mkdir()
    (b / "rofi").write_text('#!/bin/sh\ncat > "$HOME/menu.lst"\ncat "$HOME/pick" 2>/dev/null\n')
    (b / "nyxus-set-wallpaper.sh").write_text('#!/bin/sh\nprintf "%s\\n" "$1" >> "$HOME/set.log"\n')
    for n in ("hyprctl", "notify-send"):
        (b / n).write_text("#!/bin/sh\nexit 0\n")
    for f in b.iterdir():
        f.chmod(0o755)
    (h / ".run").mkdir()                                  # no desktop socket in here: nothing is sent to a live desktop
    e = env(h, PATH=f"{b}:{os.environ.get('PATH', '/usr/bin:/bin')}", XDG_RUNTIME_DIR=str(h / ".run"))
    sh = REPO / "bin/nyxus-context-menu.sh"

    def pick(line: str) -> tuple[int, list[str], list[str]]:
        (h / "pick").write_text(line)
        (h / "set.log").write_text("")
        r = subprocess.run(["bash", str(sh), "wallpaper"], capture_output=True, text=True, env=e, timeout=30)
        rows = (h / "menu.lst").read_text().splitlines() if (h / "menu.lst").is_file() else []
        return r.returncode, rows, [ln for ln in (h / "set.log").read_text().splitlines() if ln]

    want = names[-1] if names else "none"
    rc, rows, got = pick(want + "\n")
    check(rc == 0 and len(rows) >= 3 and rows[:3] == ["Open Wallpaper settings…", "Browse files…", "Open Appearance settings…"]
          and sorted(rows[3:]) == sorted(offered),
          "the right-click menu lists the three actions, then exactly the pictures the picker offers", rows[3:])
    check(got == [offered.get(want, "?")], "picking one sets that picture, by its real path", got)
    rc, rows, got = pick("my-own-photo\n")
    check(got == [str(own / "my-own-photo.png")], "the user's own picture can be picked there too", got)
    rc, rows, got = pick("nyxus-login-wall\n")
    check(rc == 0 and got == [], "a name that is not offered sets nothing", (rc, got))
    code = "\n".join(ln for ln in sh.read_text(encoding="utf-8").splitlines() if not ln.lstrip().startswith("#"))
    body = code[code.index("_wallpaper_menu() {"):code.index("_ipc_send() {")]
    check("_wallctl list" in body and "find " not in body and "hypr/walls" not in body, "the menu walks no folder itself")
    pins = (REPO / "machines/alienware/owner-steps/q032r-security/files/pins.txt").read_text(encoding="utf-8")
    row = [ln.split() for ln in pins.splitlines() if ln.startswith("rootcopies /usr/local/bin/nyxus-context-menu.sh ")]
    sha = hashlib.sha256(sh.read_bytes()).hexdigest()
    check(len(row) == 1 and len(row[0]) == 5 and row[0][3] == sha and sha not in row[0][2].split(","),
          "the q032r pin of nyxus-context-menu.sh is the sha256 of the script in the tree")


# ── the archive, and what still names it ────────────────────────────────────
SKIP_DIRS = {".git", "node_modules", "__pycache__"}
NOT_TEXT = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".ico", ".qsb", ".qm", ".wav", ".oga", ".ogg", ".mp3", ".flac", ".pdf",
            ".ttf", ".otf", ".woff", ".woff2", ".webm", ".mp4", ".gz", ".zst", ".xz", ".zip", ".bin", ".so"}
# Folders that are records of the past, not code: a name there opens nothing.
RECORDS = ("archive/", "quickshell/archive/", "docs/history/", "ledger-src/")
# The generator MAKES some of the archived pictures; it writes these names and opens none of the files.
MAKERS = {"bin/nyxus-gen-wall", "tools/wallgen/recipes.py", "scripts/ship-drift-allow.txt"}


def text_files():
    for root, dirs, files in os.walk(REPO):
        rel = Path(root).relative_to(REPO).as_posix()
        rel = "" if rel == "." else rel + "/"
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
        for f in files:
            p = Path(root) / f
            if p.suffix.lower() in NOT_TEXT or p.is_symlink() or not p.is_file() or p.stat().st_size > 4_000_000:
                continue
            try:
                yield rel + f, p.read_text(encoding="utf-8")
            except (UnicodeDecodeError, OSError):
                continue


def archive(names: list[str], texts: list[tuple[str, str]]) -> None:
    gone = sorted(p.stem for p in ARCHIVE.glob("*.png"))
    check(len(gone) >= 1 and not any((WALLS / (n + ".png")).exists() for n in gone) and not (set(gone) & set(names)),
          "the archived pictures are out of hypr/walls/ and out of the set", len(gone))
    note = (ARCHIVE / "RESTORE.md").read_text(encoding="utf-8") if (ARCHIVE / "RESTORE.md").is_file() else ""
    check(all(f"`{n}.png`" in note for n in gone) and "restore.sh --apply" in note and "wallpaper-set.list" in note,
          "RESTORE.md lists every archived picture and says how to put one back and how to offer it again",
          [n for n in gone if f"`{n}.png`" not in note])
    sh = ARCHIVE / "restore.sh"
    r = subprocess.run(["bash", str(sh), "--list"], capture_output=True, text=True, timeout=30)
    check(os.access(sh, os.X_OK) and r.returncode == 0 and sorted(r.stdout.split()) == gone, "restore.sh --list names the same pictures", r.stderr[-200:])
    src = sh.read_text(encoding="utf-8") if sh.is_file() else ""
    check("git -C" in src and " mv " in src and not re.search(r"(?m)^\s*(rm|cp|mv)\s", src) and '[ -e "$dest/$name.png" ]' in src,
          "restore.sh only ever moves with git mv, and leaves a file that is already there alone")

    if not gone:
        return
    rx = re.compile(r"(?<![A-Za-z0-9-])(" + "|".join(map(re.escape, sorted(gone, key=len, reverse=True))) + r")(?![A-Za-z0-9-])")
    bad, comments = [], 0
    for rel, text in texts:
        if rel.startswith(RECORDS) or rel in MAKERS:
            continue
        for i, ln in enumerate(text.splitlines(), 1):
            if not rx.search(ln):
                continue
            # quickshell/Theme.qml (LOCK: FABLE) keeps a colour-sampling note from September that names one picture
            if rel == "quickshell/Theme.qml" and ln.lstrip().startswith("//"):
                comments += 1
                continue
            bad.append(f"{rel}:{i}: {ln.strip()[:120]}")
    check(not bad, "no file in the tree names an archived picture (past records and the generator aside)", bad[:12])
    check(comments <= 1, "and the one old comment in Theme.qml has not grown", comments)


def system_art(texts: list[tuple[str, str]]) -> None:
    have = {p.name for p in WALLS.iterdir() if p.is_file()}
    rx = re.compile(r"(?:hypr/walls|backgrounds/nyxus)/([A-Za-z0-9._-]+\.(?:png|jpg|jpeg|webp))")
    named, lost = set(), []
    for rel, text in texts:
        if rel.startswith(RECORDS) or rel.startswith("tests/"):      # tests make up their own file names
            continue
        for i, ln in enumerate(text.splitlines(), 1):
            for m in rx.finditer(ln):
                named.add(m.group(1))
                if m.group(1) not in have:
                    lost.append(f"{rel}:{i}: {m.group(1)}")
    check(len(named) >= 5 and not lost,
          "every picture a file names by path (hypr/walls/… or /usr/share/backgrounds/nyxus/…) is in hypr/walls/ (%d pictures)" % len(named), lost[:12])

    by = dict(texts)
    pins = [("iso-builder/build-iso.sh", "hypr/walls/nyxus-login-wall.png", "the image builder's sign-in wall"),
            ("bin/compose-boot-art.py", "hypr/walls/suxyn-starlight-galaxy.png", "the boot art's still"),
            ("libexec/nyxus-loginconfig-helper", "backgrounds/nyxus/suxyn-voyage-galaxy.png", "the login config helper's background"),
            ("wlogout/style.css", "backgrounds/nyxus/suxyn-starlight-galaxy.png", "the power menu's background"),
            ("quickshell/LiveWall.qml", "backgrounds/nyxus/suxyn-voyage-galaxy.png", "the live wall's fallback")]
    for rel, path, what in pins:
        check(path in by.get(rel, "") and Path(path).name in have, f"{what} is still at the path {rel} names")
    m = re.search(r"(?m)^GREETER_WALLS=\(([^)]*)\)", by.get("scripts/install-greeter.sh", ""))
    walls = m.group(1).split() if m else []
    check(len(walls) >= 1 and all(f"{w}-{half}.png" in have for w in walls for half in ("bg", "fg")),
          "both halves of each layered wall install-greeter.sh copies for the sign-in screen are there", walls)
    dyn = by.get("bin/nyxus-dynamic-wallpaper.sh", "")
    m = re.search(r"alien\|cosmos.*?declare -A imgs=\((.*?)\)", dyn, re.S)
    day = re.findall(r'"([a-z0-9-]+)"', m.group(1)) if m else []
    check(len(day) == 4 and all(n + ".png" in have for n in day), "the four pictures of the time-of-day set are there", day)
    tiles = re.findall(r"nyxus-(?:frost|rose)-tile[a-z-]*", by.get("opt/nyxus/nyxus_chrome.py", ""))
    check(len(tiles) >= 3 and all(n + ".png" in have for n in tiles), "the helper apps' tiles are there", sorted(set(tiles)))


# ── the labels (Head #722) ──────────────────────────────────────────────────
def labels() -> None:
    old = re.compile(r"\b(ICE|Ice|MAGMA|Magma)\b")
    hits = []
    for p in sorted(QS.rglob("*.qml")):
        rel = p.relative_to(QS).as_posix()
        if rel.startswith(("archive/", "greeter/", "tests/")) or p.name.startswith("Lock"):
            continue
        for i, ln in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            for m in re.finditer(r'qsTr(?:anslate)?\(((?:"(?:[^"\\]|\\.)*"\s*,?\s*)+)\)', ln):
                if old.search(m.group(1)):
                    hits.append(f"{rel}:{i}: {m.group(1)[:90]}")
    check(not hits, "no on-screen string of the shell says ICE, Ice, MAGMA or Magma", hits[:10])

    def src(f: str) -> str:
        return (QS / f).read_text(encoding="utf-8")
    ap = src("SetPageAppearance.qml")
    check('{ value: "white", label: qsTr("WHITE") }' in ap and "CYAN" not in ap and re.search(r'\{ value: "dye-magma",\s+label: qsTr\("EMBER"\) \}', ap) is not None,
          "Appearance: the accent reads WHITE, there is no cyan any more (T-0209), and the swirl dye reads EMBER over its stored value (dye-magma)")
    check('label: [qsTr("Cyan"), qsTr("Copper")' in src("Mail.qml"), "Mail account colour reads Cyan; the stored value is still colour 0")
    # since T-0210 the terminal's cursor is offered in White, Wine and Green; a stored ice is read as white
    check('{ value: "white", label: qsTr("White") }' in src("SetPageTerminal.qml") and 'value: "ice"' not in src("SetPageTerminal.qml")
          and re.search(r'^OLD_ACCENTS = \{"ice": "white",', src("terminal-io.py"), re.M) is not None,
          "Terminal cursor colour reads White, also where the stored value is still ice")
    for f in ("SetInstLook.qml", "SetLive.qml", "SetPageWidgets.qml", "Settings.qml", "SetPageLayerLab.qml"):
        check('Theme.lookMagma ? qsTr("Ember") : qsTr("Glacier")' in src(f), f"{f}: the older look is called Ember where its name is shown")
    lab = src("SetPageLayerLab.qml")
    check('id === "magma" ? qsTr("Ember")' in lab and "page.dyeName(page.wearing)" in lab and "page.wearing.charAt(0).toUpperCase()" not in lab
          and 'layerId: "magma"' in lab and 'SettingsStore.setValue("look_set", "magma")' in lab,
          "Layer lab: the hero names the dye through dyeName (it printed the stored id, 'Wearing Magma'); the id itself stays magma")
    hw, rgb = src("Hardware.qml"), src("hardware/HwRgb.qml")
    check('rgbNames: ["Ice", "Glacier", "Magma",' in hw and 'modelData === "Ice" ? "Cyan" : modelData === "Magma" ? "Ember" : String(modelData)' in rgb
          and "text: rgbSwatch.shown" in rgb and "text: String(rgbSwatch.modelData)" not in rgb and "refRgbSet.want = String(rgbSwatch.modelData)" in rgb,
          "keyboard colours: the swatch shows Cyan / Ember, and the keyboard tool is still given Ice / Magma")
    for lang in ("es", "fr"):
        rows = dict(ln.rstrip("\n").split("\t", 1) for ln in (QS / f"i18n/{lang}.tsv").read_text(encoding="utf-8").splitlines() if "\t" in ln)
        check(all(k in rows and rows[k] for k in ("Cyan", "CYAN", "Ember", "EMBER")), f"{lang}: the four new labels have a translation")


def main() -> int:
    names = the_set()
    with tempfile.TemporaryDirectory(prefix="t0052-", dir=os.environ.get("NYX_TEST_TMP") or None) as d:
        t = Path(d)
        picker(t, names)
        photos(t, names)
        rotation(t, names)
        choosers(t, names)
        menu(t, names)
    pages()
    labels()
    texts = list(text_files())
    archive(names, texts)
    system_art(texts)
    print(f"{PASS} passed, {FAIL} failed")
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
