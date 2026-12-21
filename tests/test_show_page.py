#!/usr/bin/env python3
"""T-0048, T-0058: the show page (docs/index.html) and README.md show the desktop as it is, and say only what is true.

What this holds, and why each part is here:
  1. The old two-theme branding is gone from both files (the Owner's order: zero hits), and the page claims nothing the
     product no longer ships (the assistant, the music-production tiles and the tape left the product in T-0041).
  2. The September 2026 pictures were ARCHIVED, not deleted (Rule 5): every one of the 32 files is in
     docs/history/show-page-2026-09/ with the SHA-256 the RESTORE note lists, and its restore script runs clean.
  3. Every picture the two files show exists, is a real JPEG or PNG, and has the size the page says it has. A missing
     <img> does not throw: it renders a broken icon. docs/check-assets.sh is run too, as the task's own proof.
  4. The page loads nothing from the network. Its one script is written into the page, reaches for nothing outside it and
     stores nothing, and with scripts off every picture is still on the page (the accent switch, the tabs and the zoom
     are made by the script). T-0058: the same script twinkles stars over the top picture and works a strip of paint the
     reader can stir. Both are drawn in the browser, so the page must say they are not pictures of the desktop; the
     stars hold still and the strip is left out when less motion is asked for; and there is no shooting star (the
     Owner's word, board #872).
  5. The FACTS on the page are counted from the tree, here, every run: the number of Settings pages, the apps, the
     widgets, the keys, the languages, the signing-key fingerprint. If the product changes, this goes red until the
     page is brought back in line, so the page cannot quietly go stale again (the old one said "48 Settings pages"
     and "two looks" for three months).
  6. Every picture and every clip is covered one by one: it is one of the three sizes a screenshot here can have, it
     carries no camera or program metadata, and the name of the account and of the machine that made it is nowhere in
     its bytes. (What can be READ in a picture is checked by eye and by OCR before it is committed; the log is kept
     with the ticket.)
  7. How it is built: the test count, the gate scripts and what each one holds, the signature rule, the admin-password
     rule and the six Privacy & security pages are read from the tree too.
  8. T-0058, by the numbers: the lines of code, the shader files and the tests are COUNTED here on every run, and only
     in what a reader of the PUBLIC repository gets. The folders the public repository never carries (PRIVATE below:
     personal/, machines/, legacy/, ledger-src/, portals/, and archive/, part of which is left out too) are skipped, so
     the count is the same in the working tree and in a public checkout. (The first submit counted them in and said
     460k+; Stage 1 caught it, board #882.) A figure on the page is rounded DOWN and may lag behind a growing tree,
     but it may never say more than the count. The page also names who built the desktop (board #870).
  9. T-0058, the disk and the start-up: what the page and the README say about "Encrypt system" and Secure Boot is
     held to the installer's own configuration and to docs/SECURE-BOOT.md.
 10. T-0059, the release: the page and the README offer one image, by the name, size and SHA-256 of its .buildinfo; the
     licence they name is the one in LICENSE (the GPL word for word, the note on the names, the notices of other
     people's code); and the author's name appears in its public form only. This test does not go online: it cannot
     tell whether the download links answer. Whoever publishes the page checks that.

PEND lines. Two things the page shows are true only once another task is in the tree, and the Head lands this page
after them (board #793): the five-wallpaper set and the CYAN label (T-0052), and the black-glass card on the sign-in
screen (T-0054). While the tree lacks one of them, its checks print PEND, not PASS, and the last line counts them. The
moment the tree has it they turn into ordinary checks, with nothing to edit here. A PEND never hides a FAIL.

It reads files only. It starts no shell and needs no display.
"""
from __future__ import annotations

import hashlib
import html
import os
import pwd
import re
import socket
import struct
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
PAGE = REPO / "docs" / "index.html"
README = REPO / "README.md"
ARCHIVE = REPO / "docs" / "history" / "show-page-2026-09"

# The published image: version 1.0, baked and signed by the Owner with ROOT-0028 (T-0062) and pinned here by T-0063. These
# are the words of its .buildinfo file. A new image changes these lines, the page, the README, docs/ISO.md, the user guide
# and the release notes together.
ISO_DATE = "2026.12.20"
ISO_NAME = f"nyxus-suxyn-{ISO_DATE}-x86_64.iso"
ISO_SHA256 = "b7778ef33869cdf454941a6ebde44124a23150a2cf6c82042742325a248a0fa0"
ISO_COMMIT = "65741de1"
ISO_HOST = "pub-b961991a9740490ebfaf231561724448.r2.dev"
ISO_URL = f"https://{ISO_HOST}/v1.0.0/{ISO_NAME}"
AUTHOR = "Joseph Anthony"      # the public credit, in the Owner's own form; no other form of the name is used

PASS = 0
FAIL = 0
PEND = 0


def check(ok: bool, name: str, detail: str = "") -> bool:
    global PASS, FAIL
    if ok:
        PASS += 1
        print(f"PASS {name}")
    else:
        FAIL += 1
        print(f"FAIL {name}" + (f"\n     {detail}" if detail else ""))
    return bool(ok)


def pend(name: str, why: str) -> None:
    """A check that cannot be made yet, because the tree lacks what it reads. Loud, counted, and never a PASS."""
    global PEND
    PEND += 1
    print(f"PEND {name}\n     {why}")


def jpeg_extras(path: Path) -> list[str]:
    """Segments a screenshot has no use for: EXIF or XMP (APP1), a colour profile or other APPn, a comment."""
    data = path.read_bytes()
    found, i = [], 2
    while i + 4 <= len(data) and data[i] == 0xFF:
        marker = data[i + 1]
        if marker == 0xDA:
            break
        if marker in (0xD8, 0x01) or 0xD0 <= marker <= 0xD7:
            i += 2
            continue
        seg = struct.unpack(">H", data[i + 2:i + 4])[0]
        if marker == 0xFE or (0xE1 <= marker <= 0xEF):
            found.append(f"segment FF{marker:02X}")
        i += 2 + seg
    return found


def private_words() -> list[bytes]:
    """What must be in no picture's bytes: the account and the machine these checks run on, and any home path."""
    words = {b"/home/", b"/Users/", b"@gmail.", b"@icloud.", b"@proton"}
    for w in (pwd.getpwuid(os.getuid()).pw_name, socket.gethostname().split(".")[0], os.environ.get("USER", "")):
        if len(w) >= 5:
            words.add(w.encode())
            words.add(w.lower().encode())
            words.add(w.capitalize().encode())
    return sorted(words)


def image_size(path: Path) -> tuple[int, int] | None:
    """Width and height read from the file's own header (JPEG or PNG). None if it is neither."""
    data = path.read_bytes()
    if data[:8] == b"\x89PNG\r\n\x1a\n" and data[12:16] == b"IHDR":
        return struct.unpack(">II", data[16:24])
    if data[:2] != b"\xff\xd8":
        return None
    i = 2
    while i + 9 < len(data):
        if data[i] != 0xFF:
            return None
        marker = data[i + 1]
        if marker in (0xD8, 0x01) or 0xD0 <= marker <= 0xD7:
            i += 2
            continue
        seg = struct.unpack(">H", data[i + 2:i + 4])[0]
        if 0xC0 <= marker <= 0xCF and marker not in (0xC4, 0xC8, 0xCC):
            h, w = struct.unpack(">HH", data[i + 5:i + 9])
            return w, h
        i += 2 + seg
    return None


def visible_text(page: str) -> str:
    """The words a reader sees: tags, the style sheet and comments taken out, entities turned into characters."""
    body = re.sub(r"<!--.*?-->", " ", page, flags=re.S)
    body = re.sub(r"<style\b.*?</style>", " ", body, flags=re.S | re.I)
    body = re.sub(r"<[^>]+>", " ", body)
    return re.sub(r"\s+", " ", html.unescape(body)).replace("\u00a0", " ")


def catalog_pages() -> tuple[int, int]:
    """(pages a user sees, developer-only pages) in the Settings catalog."""
    cat = (REPO / "quickshell" / "SettingsCatalog.qml").read_text(encoding="utf-8")
    rows = re.findall(r'\{\s*key:\s*"[a-z0-9_-]+"([^}]*)\}', cat, flags=re.S)
    dev = sum(1 for r in rows if re.search(r"\bdev:\s*true", r))
    return len(rows) - dev, dev


def shipped_apps() -> set[str]:
    """Names of the desktop's own apps: applications/nyxus-*.desktop, less the Start launcher itself."""
    names = set()
    for f in sorted((REPO / "applications").glob("nyxus-*.desktop")):
        m = re.search(r"^Name=(.+)$", f.read_text(encoding="utf-8"), flags=re.M)
        if m:
            names.add(m.group(1).strip())
    names.discard("Start")
    return names


def said_of_pictures(page: str) -> str:
    """The footer's note on how the pictures were made, as a reader sees it."""
    about = re.search(r'<p id="pictures">(.*?)</p>', page, flags=re.S)
    return visible_text(about.group(1)) if about else ""


def tracked_files() -> list[Path]:
    """The files git tracks. Where git cannot answer (an exported tree): every file under the tree, less build output."""
    try:
        run = subprocess.run(["git", "ls-files", "-z"], capture_output=True, cwd=REPO)
    except OSError:
        run = None
    if run is not None and run.returncode == 0 and run.stdout:
        return [REPO / n.decode("utf-8", "surrogateescape") for n in run.stdout.split(b"\0") if n]
    found: list[Path] = []
    for base, dirs, names in os.walk(REPO, onerror=lambda _e: None):
        dirs[:] = [d for d in dirs if d not in (".git", "__pycache__", "node_modules", "out", "work")]
        found += [Path(base) / n for n in names]
    return found


# What the public repository never carries. ledger-src/public-sync.sh (itself held back) holds ledger-src/ and machines/;
# personal/, legacy/ and portals/ have never been on a public branch; part of archive/ is left out as well, so all of
# archive/ is skipped: the count may be short of what is public, never over it.
PRIVATE = ("personal", "machines", "legacy", "ledger-src", "portals", "archive")


def published(files: list[Path]) -> list[Path]:
    """The files a reader of the public repository gets: everything but the PRIVATE folders."""
    return [f for f in files if f.relative_to(REPO).parts[0] not in PRIVATE]


def clip_seconds(path: Path) -> float:
    """The length of an MP4, read from its movie header (mvhd). 0.0 if it has none."""
    data = path.read_bytes()
    i = data.find(b"mvhd")
    if i < 0:
        return 0.0
    if data[i + 4] == 1:
        scale, length = struct.unpack(">IQ", data[i + 24:i + 36])
    else:
        scale, length = struct.unpack(">II", data[i + 16:i + 24])
    return length / scale if scale else 0.0


def count_lines(files: list[Path], suffixes: tuple[str, ...]) -> int:
    """Lines (every line: code, comments and blank ones) in the files with one of these endings."""
    total = 0
    for f in files:
        if f.suffix in suffixes and f.is_file() and not f.is_symlink():
            try:
                total += f.read_bytes().count(b"\n")
            except OSError:
                pass
    return total


def thousands(said: str) -> float:
    """'252k' -> 252000.0, '23.5k' -> 23500.0."""
    return float(said[:-1]) * 1000


def hypr_binds() -> str:
    text = (REPO / "hypr" / "hyprland.conf").read_text(encoding="utf-8")
    for f in sorted((REPO / "hypr" / "conf.d").glob("*.conf")):
        text += "\n" + f.read_text(encoding="utf-8")
    return text


def has_bind(binds: str, key: str, needle: str) -> bool:
    """A live (uncommented) `bind = $mod, KEY, ...` line whose action contains `needle`."""
    for line in binds.splitlines():
        m = re.match(r"\s*bind[a-z]*\s*=\s*\$mod\s*,\s*([^,]+?)\s*,(.*)$", line)
        if m and m.group(1).lower() == key.lower() and needle in m.group(2):
            return True
    return False


def main() -> int:
    page = PAGE.read_text(encoding="utf-8")
    readme = README.read_text(encoding="utf-8")
    text = visible_text(page)

    # ── 1. the old branding, and claims about things that left the product ─────────────────────────────────────────
    for label, body in (("docs/index.html", page), ("README.md", readme)):
        hits = [m.group(0) for m in re.finditer(r"magma|\bice\b", body, flags=re.I)]
        check(not hits, f"{label}: no Ice / Magma branding is left (the Owner's zero-hit rule)", f"{len(hits)} hit(s): {hits[:6]}")
        gone = [w for w in ("look_set", "data-look", "two looks", "two faces", "themeswitch", "swirl-preview",
                            "ice-vs-magma") if w.lower() in body.lower()]
        check(not gone, f"{label}: nothing of the two-theme switch is left", str(gone))
        left = [m.group(0) for m in re.finditer(r"\b(brain|ollama|tape|nyxus-mix|nyxus-bass|gen-studio)\b", body, flags=re.I)]
        check(not left, f"{label}: no claim about what left the product in T-0041 (assistant, music tiles, tape)", str(left[:6]))
        check("/home/" not in body, f"{label}: no path into somebody's home folder")
    stale = [w for w in ("48 Settings", "48 pages", "48 catalogued", "2026.09.18", "beat of whatever",
                         "music-reactive", "104,985", "220 QML") if w in page]
    check(not stale, "docs/index.html: the September page's stale claims are gone (page count, old image, borders on the beat)", str(stale))

    # ── 2. the archive: every old picture is still here, byte for byte ─────────────────────────────────────────────
    note = ARCHIVE / "RESTORE.md"
    listed = re.findall(r"^\| `(docs/[^`]+)` \| (\d+) \| `([0-9a-f]{64})` \|$", note.read_text(encoding="utf-8"), flags=re.M) if note.is_file() else []
    check(len(listed) == 32, "the RESTORE note lists the 32 archived pictures and clips", f"{len(listed)} listed")
    wrong = []
    for was, size, sha in listed:
        now = ARCHIVE / was[len("docs/"):]
        if not now.is_file() or now.stat().st_size != int(size) or hashlib.sha256(now.read_bytes()).hexdigest() != sha:
            wrong.append(was)
    check(bool(listed) and not wrong, "every archived file is present with the size and SHA-256 the note gives", str(wrong[:5]))
    still = [was for was, _s, _h in listed if (REPO / was).exists()]
    check(not still, "none of them is still at its old place under docs/", str(still[:5]))
    old_named = sorted(p.name for p in (REPO / "docs" / "assets").glob("*") if re.match(r"(ice|magma)-|poster-", p.name) or p.suffix == ".webm")
    check(not old_named, "docs/assets/ holds no September picture or clip", str(old_named[:5]))
    old_page = ARCHIVE / "index.html"
    check(old_page.is_file() and 'data-look="ice"' in old_page.read_text(encoding="utf-8"),
          "the September page itself is kept beside its pictures")
    restore = ARCHIVE / "restore.sh"
    if check(restore.is_file(), "the archive has a restore script"):
        run = subprocess.run(["bash", str(restore), "--check"], capture_output=True, text=True, cwd=REPO)
        check(run.returncode == 0 and "32 file(s) listed, 0 problem(s)" in run.stdout,
              "restore.sh --check agrees: 32 files, 0 problems", (run.stdout[-300:] + run.stderr[-300:]))
        dry = subprocess.run(["bash", str(restore)], capture_output=True, text=True, cwd=REPO)
        check(dry.returncode == 0 and dry.stdout.count("would move") == 32 and not still,
              "restore.sh with no argument only says what it would move (it changes nothing)", dry.stdout[-300:] + dry.stderr[-300:])
        status = subprocess.run(["git", "status", "--porcelain", "--", "docs/assets", "docs/history"], capture_output=True, text=True, cwd=REPO)
        after = [was for was, _s, _h in listed if (REPO / was).exists()]
        check(not after, "after the dry run the old places are still empty", str(after[:3]) + status.stdout[:200])

    # ── 3. the pictures the page and the README show ───────────────────────────────────────────────────────────────
    imgs = re.findall(r"<img\b[^>]*>", page, flags=re.S)
    check(len(imgs) >= 22, "the page shows at least twenty-two pictures", f"{len(imgs)} <img>")
    bad, shown = [], set()
    for tag in imgs:
        src = re.search(r'\bsrc="([^"]+)"', tag)
        alt = re.search(r'\balt="([^"]*)"', tag)
        w = re.search(r'\bwidth="(\d+)"', tag)
        h = re.search(r'\bheight="(\d+)"', tag)
        if not (src and alt and w and h):
            bad.append(f"{tag[:60]}: needs src, alt, width and height")
            continue
        shown.add(src.group(1))
        f = PAGE.parent / src.group(1)
        if not re.fullmatch(r"assets/shot-[a-z-]+\.(jpg|png)", src.group(1)) or not f.is_file():
            bad.append(f"{src.group(1)}: not a picture in docs/assets/")
            continue
        size = image_size(f)
        if size != (int(w.group(1)), int(h.group(1))):
            bad.append(f"{src.group(1)}: the page says {w.group(1)}x{h.group(1)}, the file is {size}")
        if len(alt.group(1).split()) < 6:
            bad.append(f"{src.group(1)}: the alt text does not describe the picture")
        if size and (size[0] < 1000 or f.stat().st_size < 8000):
            bad.append(f"{src.group(1)}: too small to be a real screenshot ({size}, {f.stat().st_size} bytes)")
    check(not bad, "every picture on the page is a real file in docs/assets/ with a true size and a described alt text", "\n     ".join(bad))
    clips = re.findall(r"<video\b[^>]*>", page, flags=re.S)
    clip_bad = []
    for tag in clips:
        src = re.search(r'\bsrc="([^"]+)"', tag)
        if not src or not re.fullmatch(r"assets/clip-[a-z-]+\.mp4", src.group(1)) or not (PAGE.parent / src.group(1)).is_file():
            clip_bad.append(f"{tag[:70]}: not a clip in docs/assets/")
            continue
        shown.add(src.group(1))
        f = PAGE.parent / src.group(1)
        if f.stat().st_size > 1024 * 1024 or f.read_bytes()[4:8] != b"ftyp":
            clip_bad.append(f"{src.group(1)}: not a small MP4 ({f.stat().st_size} bytes)")
        for word in ("autoplay", "loop", "muted", "playsinline", "aria-label=", 'width="', 'height="'):
            if word not in tag:
                clip_bad.append(f"{src.group(1)}: the tag lacks {word}")
        if re.search(r"\bcontrols\b|<audio\b", tag):
            clip_bad.append(f"{src.group(1)}: it must stay a silent strip")
    clip_names = sorted(Path(x).stem for x in shown if x.startswith("assets/clip-"))
    check(clip_names == ["clip-bar-music", "clip-bar-pointer", "clip-bar-swirl", "clip-earth", "clip-sky"] and len(clips) == 5 and not clip_bad,
          "the five short clips (the bar with music, the bar and a pointer, the bar's paint, the boot theme, the sky) are small silent "
          "looping MP4s in docs/assets/, each described for people who cannot see it", "\n     ".join(clip_bad) or f"{clip_names}, {len(clips)} tags")
    posters = {Path(m.group(1)).stem: m.group(2) for m in (re.search(r'\bsrc="([^"]+)" poster="assets/([a-z-]+\.jpg)"', t) for t in clips) if m}
    check(posters == {"clip-earth": "shot-boot.jpg", "clip-sky": "shot-first-desktop.jpg", "clip-bar-pointer": "shot-bar.jpg",
                      "clip-bar-music": "shot-bar-music.jpg", "clip-bar-swirl": "shot-bar-swirl.jpg"}
          and all(f"assets/{still}" in shown for still in posters.values()),
          "until a clip has loaded, its place shows a still of the same thing, one the page already shows (T-0063)", str(posters))
    in_clip_frame = len(re.findall(r'<div class="frame clip"><video\b', page))
    check(in_clip_frame == len(clips) and re.search(r"prefers-reduced-motion: reduce\) \{ \.frame\.clip \{ display: none", page) is not None,
          "every clip is left out for people who asked for less motion", f"{in_clip_frame} of {len(clips)} in a clip frame")
    # what the clips are, held to the tree
    earth_script = (REPO / "boot" / "plymouth" / "nyxus-earth" / "nyxus-earth.script").read_text(encoding="utf-8")
    renderer = (REPO / "boot" / "render-earth-v6.py").read_text(encoding="utf-8")
    check(re.search(r"^NFRAMES = 90;", earth_script, flags=re.M) is not None and "2 ticks/frame = 25 fps" in earth_script
          and "composite (what the Plymouth script shows)" in renderer and "The loop is ninety frames" in text
          and "not a film of a machine starting" in text and "The script that built" in text and "star is left out" in text,
          "the boot clip is said to be what it is: the theme's ninety-frame loop drawn by the script that built the theme, not a film of a boot")
    check("!Prefs.reducedMotion" in (REPO / "quickshell" / "HeadlinerSky.qml").read_text(encoding="utf-8")
          and "!Prefs.reducedMotion" in (REPO / "quickshell" / "Starlight.qml").read_text(encoding="utf-8")
          and 'qsTr("Reduce motion")' in (REPO / "quickshell" / "SetPageAccess.qml").read_text(encoding="utf-8")
          and "The stars hold still when you turn on Reduce motion" in text,
          "the sky stops twinkling under Reduce motion, as the page says beside the sky clip")
    seam = (REPO / "quickshell" / "BarSeam.qml").read_text(encoding="utf-8")
    theme_qml = (REPO / "quickshell" / "Theme.qml").read_text(encoding="utf-8")
    gain = re.search(r"readonly property real\s+sbPaintGain:\s+([0-9.]+)", theme_qml)
    plum_amt = re.search(r"readonly property real\s+sbPlumAmt:\s+([0-9.]+)", theme_qml)
    check('fogBedColor: Theme.mxBleed ? "#0E0C11"' in seam and "Theme.sbMonoPlum(PaintMood.ramp)" in seam and "Theme.sbPaintGain" in seam
          and bool(gain) and float(gain.group(1)) >= 1 and bool(plum_amt) and 0 < float(plum_amt.group(1)) <= 1
          and "thin grey smoke with a little dark plum in it, over obsidian black" in text and "Liquid colour" not in text
          and "almost black, so it is faint" not in text,
          "the bar's paint is what the page says: grey smoke with a little plum over a near-black bed, drawn strongly enough to be seen "
          "(T-0057), and the page no longer calls it faint or promises liquid colour",
          f"sbPaintGain {gain.group(1) if gain else None}, sbPlumAmt {plum_amt.group(1) if plum_amt else None}")
    check((REPO / "tests" / "test_bar_swirl_t0057.py").is_file() and "Bus.paint(" in (REPO / "quickshell" / "Bar.qml").read_text(encoding="utf-8")
          and "stirs where the pointer passes" in text and "the smoke trails after it" in text,
          "the pointer stirs the bar's paint (Bar.qml hands the pointer to the paint, and T-0057's own test is in the tree), as the page says")
    swirl_tab = re.search(r'<figure class="gap-top" data-tab="Living paint">(.*?)</figure>', page, flags=re.S)
    check(bool(swirl_tab) and 'src="assets/shot-bar-swirl.jpg"' in swirl_tab.group(1) and 'src="assets/clip-bar-swirl.mp4"' in swirl_tab.group(1)
          and "<strong>Living paint.</strong>" in swirl_tab.group(1) and "without sound" in swirl_tab.group(1),
          "the Living paint tab shows a still of the paint and the clip of it, so the tab is still there when clips are left out")
    swirl_len = clip_seconds(PAGE.parent / "assets" / "clip-bar-swirl.mp4")
    # The page gives the clip's length in words; hold it to the file. (Stage 1, N4, board #882: in its last second the tiles
    # fade out and back with the pointer on the bar. Head, #883: the clip stays as recorded. See PRP-0111.)
    check(7.5 <= swirl_len <= 8.5 and 'aria-label="Eight seconds of the bar with no music' in (swirl_tab.group(1) if swirl_tab else "")
          and "is eight seconds of it, without sound" in visible_text(swirl_tab.group(1) if swirl_tab else ""),
          "the paint clip is eight seconds long, as the page says", f"{swirl_len:.2f} s")
    check('SettingsStore.stringValue("bar_quiet", "quiet")' in (REPO / "quickshell" / "Bar.qml").read_text(encoding="utf-8")
          and "until the pointer comes down to" in text and "moved by a small program" in text,
          "the pointer clip shows the quiet bar the shell ships with, and the footer says the pointer is the session's own")
    spare = sorted(p.name for p in (REPO / "docs" / "assets").glob("*") if f"assets/{p.name}" not in shown)
    check(not spare, "docs/assets/ holds nothing the page does not show", str(spare))
    # one by one: every file, whether a picture or a clip
    shapes = {(1920, 1200): "a whole screen", (1280, 800): "an app window or the middle of the screen", (1920, 92): "the bar"}
    words = private_words()
    for f in sorted((REPO / "docs" / "assets").glob("*")):
        data = f.read_bytes()
        hit = [w.decode() for w in words if w in data]
        if f.suffix == ".mp4":
            tags = [t.decode("latin-1") for t in (b"\xa9nam", b"\xa9ART", b"\xa9cmt", b"\xa9day", b"\xa9alb", b"desc", b"loci") if t in data]
            check(not hit and not tags and b"soun" not in data,
                  f"{f.name}: no title, author, date or comment tag, no sound track, and no account, machine or home path in its bytes", str(hit + tags))
            continue
        size = image_size(f)
        extras = jpeg_extras(f) if data[:2] == b"\xff\xd8" else ["not a JPEG"]
        check(size in shapes and not extras and not hit,
              f"{f.name}: {shapes.get(size, 'NOT a size a screenshot here has')} ({size}), no metadata, no account, machine or home path in its bytes",
              f"size {size}; extra {extras}; private words {hit}")
    want = {"shot-first-desktop", "shot-desktop", "shot-boot", "shot-login", "shot-lock", "shot-curtain", "shot-welcome",
            "shot-welcome-wallpaper", "shot-welcome-privacy", "shot-tour", "shot-settings-appearance", "shot-settings-wallpaper",
            "shot-settings-widgets", "shot-settings-privacy", "shot-bar", "shot-bar-music", "shot-start", "shot-files",
            "shot-notes", "shot-help", "shot-clock", "shot-calculator", "shot-flyout", "shot-bar-swirl"}
    have = {Path(x).stem for x in shown if x.startswith("assets/shot-")}
    check(have == want, "the page shows each of the twenty-three pictures the Owner's list calls for (the look, the sky, the bar, "
          "Settings, sign-in and lock, the apps, the boot art), and the still of the bar's paint (T-0058)", f"missing {sorted(want - have)}; extra {sorted(have - want)}")
    og = re.search(r'property="og:image" content="https://joeythekidd\.github\.io/Nyxus-Suxyn/([^"]+)"', page)
    check(bool(og) and (PAGE.parent / og.group(1)).is_file(), "the share picture (og:image) is one of the page's own pictures")
    md_imgs = re.findall(r"!\[[^\]]*\]\(([^)\s]+)\)", readme)
    md_bad = [m for m in md_imgs if not (REPO / m).is_file()]
    check(len(md_imgs) >= 5 and not md_bad and all(m.startswith("docs/assets/shot-") for m in md_imgs),
          "README.md shows at least five pictures, all of them the show page's own", str(md_bad or md_imgs))
    md_links = [m for m in re.findall(r"\]\(([^)\s#]+)(?:#[^)]*)?\)", readme) if not re.match(r"https?:", m)]
    md_dead = sorted({m for m in md_links if not (REPO / m).exists()})
    check(not md_dead, "every local link in README.md leads to a file", str(md_dead))
    links = subprocess.run(["bash", str(REPO / "docs" / "check-assets.sh")], capture_output=True, text=True, cwd=REPO)
    check(links.returncode == 0 and "RESULT: PASS" in links.stdout, "docs/check-assets.sh passes on the page", links.stdout[-600:] + links.stderr[-300:])

    # ── 4. nothing from the network; one script, written into the page ────────────────────────────────────────────
    scripts = re.findall(r"<script\b([^>]*)>(.*?)</script>", page, flags=re.S | re.I)
    js = scripts[0][1] if scripts else ""
    reach = sorted(set(re.findall(r"fetch\s*\(|XMLHttpRequest|WebSocket|EventSource|sendBeacon|importScripts|\bimport\s*\(|localStorage|sessionStorage|"
                                  r"indexedDB|document\.cookie|\beval\s*\(|new Function|window\.open|navigator\.|location\.(?:href|assign|replace)|"
                                  r"createElement\(\s*[\"']script|https?:|[\"']//", js)))
    check(len(scripts) == 1 and scripts[0][0].strip() == "" and not reach and not re.search(r"\son[a-z]+\s*=\s*[\"']", re.sub(r"<script\b.*?</script>", "", page, flags=re.S)),
          "the page has one script, written into the page: it loads nothing, sends nothing, stores nothing, and no tag carries an inline handler",
          f"{len(scripts)} script tag(s); attributes {[a for a, _ in scripts]}; reaches for {reach}")
    check("The one script it runs is written into the page" in text and "sends nothing and stores nothing" in text
          and "With scripts turned off, every picture is still on the page" in text
          and "the tabs, the zoom, the twinkling stars and the strip of paint" in text, "the footer says what the script is and does")
    # T-0058: the stars over the top picture, and the strip of paint. Both are drawn by the script, in the browser.
    before_script = page.split("<script", 1)[0]
    hero = re.search(r'<header class="hero">(.*?)</header>', page, flags=re.S)
    check("<canvas" not in (hero.group(1) if hero else "<canvas") and 'cv.className = "stars"' in js and "hero.insertBefore(cv, veil)" in js
          and 'cv.setAttribute("aria-hidden", "true")' in js and "header.hero canvas.stars {" in page and "pointer-events: none" in page,
          "the stars over the top picture are a canvas the script adds under the veil: with scripts off the hero is the picture alone, "
          "and the canvas takes no click and is hidden from screen readers")
    check(not re.search(r"shoot|meteor|comet|streak", js, flags=re.I),
          "there is no shooting star in the page's script (the Owner's word, board #872: twinkling stars only)")
    check('window.matchMedia("(prefers-reduced-motion: reduce)")' in js and "if (still()) { draw(0); return false; }" in js
          and "if (still()) { return false; }" in js and 'calm.addEventListener("change", function () { fit(); go(); })' in js
          and re.search(r"prefers-reduced-motion: reduce\) \{ \.try \{ display: none", page) is not None,
          "when less motion is asked for, the stars are drawn once and hold still, and the strip of paint is left out and not worked")
    strip = re.search(r'<figure class="try gap-top" id="try-paint" hidden>(.*?)</figure>', before_script, flags=re.S)
    strip_text = visible_text(strip.group(1)) if strip else ""
    check(bool(strip) and len(re.findall(r"<canvas\b", before_script)) == 1 and re.search(r'<canvas\b[^>]*role="img"[^>]*aria-label="[^"]{60,}"', strip.group(1)) is not None
          and "fig.hidden = false" in js and before_script.index('id="try-paint"') > before_script.index('data-tab="Living paint"')
          and before_script.index('id="try-paint"') < before_script.index('<section id="widgets">'),
          "the strip of paint is one described canvas in the bar section, below the tabs, and it waits for the script (hidden until then)")
    check("Try the living paint." in strip_text and "This strip is not a picture of the desktop" in strip_text
          and "this page's script works out in your browser" in strip_text and "The bar's own paint is in the recording above" in strip_text,
          "the strip's caption says plainly that it is a browser preview of how the paint feels, not the desktop and not a recording")
    check("Two things on this page are not pictures of the desktop at all" in said_of_pictures(page)
          and "This page's script draws both in your browser" in said_of_pictures(page)
          and "this page lays a few twinkling points of its own over that picture" in text
          and "The sky in the picture at the top of this page is the desktop's own" in text,
          "the note on the pictures says the twinkling stars and the strip are drawn by the page, not taken from the desktop")
    check("requestAnimationFrame" in js and "IntersectionObserver" in js and "function whileSeen(el, tick)" in js,
          "the stars and the strip are worked only while they are on the screen")
    # with scripts off: nothing but the accent switch and the second showing of four Settings pictures is hidden
    static = re.sub(r"<script\b.*?</script>", "", page, flags=re.S)
    hidden_tags = re.findall(r"<[a-z]+\b[^>]*\shidden(?:\s|>)[^>]*>?", static)
    viewer = re.search(r'<div class="tabs gap-top" data-tabs="Four Settings pages" hidden>(.*?)\n    </div>', static, flags=re.S)
    twice = re.findall(r'<img src="([^"]+)"', viewer.group(1)) if viewer else []
    outside = static.replace(viewer.group(0), "") if viewer else static
    check(len(hidden_tags) == 3 and viewer is not None and len(twice) == 4 and all(f'<img src="{x}"' in outside for x in twice)
          and sum('id="try-paint"' in t for t in hidden_tags) == 1,
          "with scripts off nothing is lost: only the accent switch, a second showing of four Settings pictures and the strip of paint "
          "(which holds no picture) wait for the script", f"{len(hidden_tags)} hidden; shown twice {twice}")
    unbalanced = [tag for tag in ("div", "figure", "figcaption", "section", "ul", "ol", "li", "p", "button", "video", "span", "canvas", "small", "b")
                  if len(re.findall(rf"<{tag}\b", static)) != len(re.findall(rf"</{tag}>", static))]
    check(not unbalanced, "the page's tags are balanced (a box of tabs was not left half open)", str(unbalanced))
    boxes = re.findall(r'data-tabs="([^"]+)"', static)
    labels = re.findall(r'data-tab="([^"]+)"', static)
    check(boxes == ["The bar, four ways", "Four Settings pages", "Start, the apps and the side panel"]
          and labels == ["The whole bar", "The pointer arrives", "At rest, with music", "Living paint", "Appearance", "Wallpaper", "Desktop widgets", "Privacy",
                         "Start", "Files", "Notes", "Help", "Clock", "Calculator", "Side panel"],
          "the three boxes of tabs hold the pictures their buttons name", f"{boxes}; {labels}")
    # the accent switch offers the desktop's own four accents, in their own colours, and starts on the desktop's default
    theme = (REPO / "quickshell" / "Theme.qml").read_text(encoding="utf-8")
    tones = re.search(r'lmTone === "ice" \? "(#[0-9A-Fa-f]{6})" : lmTone === "orchid" \? "(#[0-9A-Fa-f]{6})" : lmTone === "copper" \? "(#[0-9A-Fa-f]{6})" : mbW', theme)
    white = re.search(r'readonly property color mbW:\s+"(#[0-9A-Fa-f]{6})"', theme)
    offered = re.findall(r'<button type="button" data-accent="([a-z]+)" aria-pressed="(true|false)"[^>]*><i style="--sw:(#[0-9A-Fa-f]{6})"></i><b>([A-Za-z]+)</b></button>', static)
    want_acc = [("white", "true", white.group(1).lower() if white else "?", "White")] + (
        [("cyan", "false", tones.group(1), "Cyan"), ("orchid", "false", tones.group(2), "Orchid"), ("copper", "false", tones.group(3), "Copper")] if tones else [])
    css_ok = bool(tones) and all(f':root[data-accent="{n}"]' in page and f"--accent: {h};" in page for n, h in zip(("cyan", "orchid", "copper"), tones.groups()))
    check([(a, b, c.lower() if a == "white" else c, d) for a, b, c, d in offered] == want_acc and css_ok
          and 'defaultValue: "white"' in (REPO / "quickshell" / "SetPageAppearance.qml").read_text(encoding="utf-8")
          and "--accent: #ffffff;" in page and "The pictures stay as they were shot" in text,
          "the accent switch offers the desktop's four accents in the colours Theme.qml gives them, starts on white like the desktop, "
          "and the page says it does not change the pictures", f"offered {offered}; Theme.qml {tones.groups() if tones else None}")
    loads = re.findall(r'<(?:img|link|source|video|audio|iframe|script)\b[^>]*\b(?:src|href|poster)="(https?:)?//[^"]*"', page, flags=re.I)
    css_net = re.findall(r"url\(\s*['\"]?(?:https?:)?//", page) + re.findall(r"@import", page)
    check(not loads and not css_net, "the page loads no picture, font, style or frame from the network")
    icons = re.findall(r"""<link rel="icon"[^>]*href='([^']*)'""", page)
    icon = icons[0] if len(icons) == 1 else ""
    check(icon.startswith("data:image/svg+xml,%3Csvg ") and icon.endswith("%3C/svg%3E") and "<" not in icon and "#" not in icon,
          "the browser tab has an icon, drawn in the page itself (T-0063)", str(icons)[:200])
    links_box = re.search(r'<nav\b.*?<div class="links">(.*?)</div>\s*<div class="accent"', page, flags=re.S)
    check(bool(links_box) and len(re.findall(r'<a href="#', links_box.group(1))) == 12 and re.search(r"nav \.links \{[^}]*overflow-x: auto[^}]*mask-image", page) is not None
          and re.search(r"\n    \.accent \{[^}]*\bsticky\b", page) is None,
          "on a narrow screen the section links scroll in a box beside the accent switch, not under it, and fade at its edge (T-0063)")
    hosts = sorted(set(re.findall(r'href="https?://([^/"]+)', page)))
    check(hosts == ["github.com", ISO_HOST, "www.youtube.com", "youtu.be"],
          "its only outside links go to the project's GitHub page, the place the image is kept, and plain YouTube video links", str(hosts))

    # ── 5. the facts, counted from the tree ────────────────────────────────────────────────────────────────────────
    shown_pages, dev_pages = catalog_pages()
    said = sorted(set(re.findall(r"(\d+) (?:Settings )?pages", text)))
    check(shown_pages > 40 and said == [str(shown_pages)],
          f"the page's Settings page count is the catalog's ({shown_pages} shown, {dev_pages} developer-only)", f"the page says {said}")
    apps = shipped_apps()
    listed_apps = [html.unescape(a) for a in re.findall(r"<li>([^<]+)</li>", re.search(r'<ul class="apps">(.*?)</ul>', page, flags=re.S).group(1))]
    check(set(listed_apps) == apps and len(listed_apps) == len(apps),
          f"the apps the page lists are exactly the {len(apps)} that have a launcher in applications/",
          f"only on the page: {sorted(set(listed_apps) - apps)}; missing from the page: {sorted(apps - set(listed_apps))}")
    words = {17: "Seventeen", 16: "Sixteen", 18: "Eighteen"}
    check(f"{len(apps)} apps" in text and words.get(len(apps), "?") + " apps" in text and f"and {['zero','one','two','three','four','five','six','seven','eight','nine','ten','eleven','twelve','thirteen'][len(apps) - 5]} more" in text,
          "every place the page counts the apps says the same number")
    widgets_page = (REPO / "quickshell" / "SetPageWidgets.qml").read_text(encoding="utf-8")
    widget_titles = re.findall(r'\{ slug: "[a-z]+", title: qsTr\("([^"]+)"\)', widgets_page)
    on_page = re.findall(r"<li><b>([^<.]+)\.</b>", re.search(r"<h3>The six widgets</h3>(.*?)</ul>", page, flags=re.S).group(1))
    check(len(widget_titles) == 6 and on_page == widget_titles and "6 desktop widgets" in text,
          "the six widgets on the page are the six in Settings, by the same names", f"page {on_page} / Settings {widget_titles}")
    check('qsTr("Fade away when idle")' in widgets_page and '"widgets_auto_fade"' in widgets_page and "fades out of sight" in text,
          "the fading widget column the page describes is in the product (T-0032)")
    check('nowplaying", title: qsTr("Now Playing")' in widgets_page and re.search(r'slug: "nowplaying"[^}]*on: false', widgets_page) is not None
          and "Off until you turn it on" in text, "Now Playing is off by default, as the page says")
    appearance = (REPO / "quickshell" / "SetPageAppearance.qml").read_text(encoding="utf-8")
    check('title: qsTr("Black from the glass")' in appearance and "Black from the glass" in text,
          "the look's name on the page is the name Settings gives it")
    accents = re.search(r'title: qsTr\("Accent"\).*?options: \[(.*?)\]', appearance, flags=re.S)
    check(bool(accents) and accents.group(1).count("value:") == 4 and "Four to pick from: cyan, orchid, copper, or plain white" in text,
          "there are four accents to pick from, as the page says")
    check(all(s in appearance for s in ('qsTr("Starlight")', 'qsTr("Picture")', 'qsTr("Worn spots")', 'qsTr("Black glass")', 'qsTr("Panel corners")')),
          "the Appearance choices the page names (sky, black glass, worn spots, corners) exist")
    check("layered sky" not in text and "Layers" not in text, "the page does not offer the layered sky (audit row D4-010 is not a PASS)")
    binds = hypr_binds()
    keys = [("Space", "ipc call nyxus launcher", "Start"), ("I", "ipc call qmlsettings engage", "Settings"),
            ("A", "ipc call nyxus flyout", "the side panel"), ("N", "ipc call nyxus pulldown", "the top sheet"),
            ("Tab", "ipc call nyxus taskview", "the open windows"), ("L", "lock-session", "lock"),
            ("slash", "ipc call nyxus keys", "the list of keys"), ("1", "workspace, 1", "workspace 1"), ("9", "workspace, 9", "workspace 9"),
            ("V", "ipc call nyxus flyoutAt clipboard", "clipboard history"), ("X", "ipc call nyxus power", "the power menu")]
    missing = [f"Super+{k} ({what})" for k, needle, what in keys if not has_bind(binds, k, needle)]
    check(not missing, "every key the page teaches is bound in the compositor config", str(missing))
    for k in ("Space", "I", "A", "N", "Tab", "L", "/", "V", "X"):
        check(re.search(r"<kbd>Super</kbd> \+ <kbd>" + re.escape(k) + r"</kbd>", page) is not None, f"the page teaches Super + {k}")
    taught = sorted(set(re.findall(r"<kbd>Super</kbd> \+ <kbd>([^<]+)</kbd>", page)))
    check(taught == sorted(["Space", "I", "A", "N", "Tab", "L", "/", "1", "V", "X"]), "the page teaches no Super key but the ones checked above", str(taught))
    check(re.search(r"^\s*bind[a-z]*\s*=\s*,\s*Print\s*,\s*exec,\s*nyxus-screenshot engage", binds, flags=re.M) is not None
          and "<kbd>Print</kbd> takes a screenshot" in page, "Print takes a screenshot, as the page says")
    # Owner decision, 19 December 2026: version 1.0 is English first. The partial es/fr files stay in the tree, and nothing claims them.
    for label, body in (("docs/index.html", page), ("README.md", readme)):
        named = sorted(set(m.group(0) for m in re.finditer(r"spanish|french|espa(?:ñ|&ntilde;)ol|fran(?:ç|&ccedil;)ais|\bes/fr\b", body, flags=re.I)))
        check(not named and "English, with more languages to come" in body,
              f"{label}: says English, with more languages to come, and claims no other language (English-first 1.0)", str(named))
    fp = "7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40"
    notes = (REPO / "iso-builder" / "RELEASE-NOTES.md").read_text(encoding="utf-8")
    check(fp in page and fp in readme and fp in notes.replace(" ", ""), "the signing-key fingerprint is the same on the page, in the README and in the release notes")
    last = re.search(r"^# Nyxus Suxyn (\d{4}\.\d{2}\.\d{2})", notes, flags=re.M)
    # T-0059: the image is published. The page may be ahead of the release notes in this tree, never behind them: when the notes
    # record a newer image than ISO_DATE, this goes red until the page, the README and the lines above name it.
    check(bool(last) and last.group(1) <= ISO_DATE, f"the page offers an image at least as new as the last one the release notes record ({ISO_DATE})",
          f"release notes: {last.group(1) if last else None}")
    iso_md = (REPO / "docs" / "ISO.md").read_text(encoding="utf-8")
    user_guide = (REPO / "docs" / "USER-GUIDE.md").read_text(encoding="utf-8")
    facts = (ISO_URL, ISO_SHA256, f"commit `{ISO_COMMIT}`", "6,473,252,864 bytes", fp)
    check(bool(last) and last.group(1) == ISO_DATE and all(x in iso_md and x in notes.replace("7537 EEED 1D9F CC21 0A36  B386 6E39 E1D8 D3AE 8D40", fp) for x in facts)
          and f"`{ISO_DATE}` image carries it" in re.sub(r"\s+", " ", user_guide),
          "docs/ISO.md, the release notes and the user guide give the same image as the page: its link, SHA-256, commit, size and key (T-0063)",
          str([x for x in facts if x not in iso_md or x not in notes]))
    get = re.search(r'<section id="get">(.*?)</section>', page, flags=re.S)
    get_html = get.group(1) if get else ""
    want_links = [ISO_URL] + [ISO_URL + s for s in (".b2", ".buildinfo", ".sha256", ".sig")]
    for label, body, found in (("docs/index.html", page, re.findall(r'href="(https://' + re.escape(ISO_HOST) + r'[^"]*)"', get_html)),
                               ("README.md", readme, re.findall(r"\]\((https://" + re.escape(ISO_HOST) + r"[^)]*)\)", readme))):
        plain = re.sub(r"\s+", " ", visible_text(body) if body is page else body)
        check(sorted(found) == want_links, f"{label}: links the signed image and its four side files, each once", str(sorted(found)))
        named = sorted(set(re.findall(r"nyxus-suxyn-[^\s<>\"`)/]*?x86_64\.iso", body)))
        check(named == [ISO_NAME] and "&lt;version&gt;" not in body and "<version>" not in body, f"{label}: names that image and no other", str(named))
        check(ISO_SHA256 in body and ISO_COMMIT in body and "6.0 GiB" in plain and "381 packages on its list" in plain,
              f"{label}: gives the image's SHA-256, commit, size and package count as its .buildinfo has them")
        check("no public download" not in plain and "no confirmed public download" not in plain and "has not been released" not in plain,
              f"{label}: no longer says there is nothing to download")
        check(all(s in plain for s in ("gpg --import", "gpg --verify", "sha256sum -c", "bin/nyxus-iso-verify", "nyxus-signing.asc", "second source",
                                       "Install Nyxus Suxyn", "Encrypt system", "SECURE-BOOT.md")), f"{label}: the three steps: check the image, start from it, install")
    steps_get = [visible_text(h).strip() for h in re.findall(r"<h3>(\d\..*?)</h3>", get_html)]
    check(len(steps_get) == 3 and [s[0] for s in steps_get] == ["1", "2", "3"] and len(re.findall(r"^### [123]\. ", readme, flags=re.M)) == 3,
          "Install it yourself is three numbered steps, on the page and in the README", str(steps_get))
    launcher = (REPO / "iso-builder" / "profile" / "airootfs" / "etc" / "skel" / "Desktop" / "install-nyxus.desktop").read_text(encoding="utf-8")
    check("Name=Install Nyxus Suxyn" in launcher and (REPO / "bin" / "nyxus-iso-verify").is_file() and (REPO / "packaging" / "keys" / "nyxus-signing.asc").is_file(),
          "the installer's icon, the checking tool and the key file have the names the steps use")
    check("https://joeythekidd.github.io/Nyxus-Suxyn/" in readme, "the README leads to the show page on the web")
    # ── 6. power on, the first sign-in, and what the pictures are ──────────────────────────────────────────────────
    boot = REPO / "boot" / "plymouth" / "nyxus-earth"
    script = (boot / "nyxus-earth.script").read_text(encoding="utf-8")
    check((PAGE.parent / "assets" / "shot-boot.jpg").read_bytes() == (boot / "grub-splash.jpg").read_bytes()
          and "Frame 0 == grub-splash.jpg" in script and "boot theme's own first frame" in text,
          "the boot picture is, byte for byte, the boot theme's own first frame, and the page says so")
    check("ZERO status text" in script and "no scrolling text" in text and "MET_T0" in script and "one shooting star" in text
          and re.search(r"^NFRAMES = 90;", script, flags=re.M) is not None and "turns slowly" in text,
          "what the page says about the boot screen (no text scrolling by, a turning planet, one shooting star) is what its script does")
    # The boot theme: the image build stages it (T-0008), and the published image was seen to start and install with it.
    build = (REPO / "iso-builder" / "build-iso.sh").read_text(encoding="utf-8")
    staged = "nyxus-earth" in build or any((REPO / "iso-builder" / "profile").rglob("nyxus-earth*"))
    flat = re.sub(r"\s+", " ", readme)
    check(staged and (REPO / "boot" / "install" / "10-install-theme.sh").is_file() and "has its own install step" in text
          and f"The boot animation. The {ISO_DATE} image carries it" in re.sub(r"\s+([.,])", r"\1", text) and f"`{ISO_DATE}` image carries it, and the Earth boot animation too" in flat
          and "does not carry it yet" not in text + flat,
          "the image build stages the boot animation, and the page and the README say the published image carries it (audit row D1-003)",
          f"the image build stages the theme: {staged}")
    welcome = (REPO / "quickshell" / "Welcome.qml").read_text(encoding="utf-8")
    steps = re.findall(r'^\s*\{ key: "([a-z]+)",\s+title: qsTr', re.search(r"readonly property var steps: \[(.*?)\n    \]", welcome, flags=re.S).group(1), flags=re.M)
    check(len(steps) == 8 and "welcome in eight steps" in text and all(k in steps for k in ("you", "wifi", "wallpaper", "privacy", "keys")),
          "the Welcome has the eight steps the page counts, with the ones it names", str(steps))
    check("you can open this welcome again" in welcome and "can be opened again" in text, "the Welcome can be opened again, as the page says")
    tour = (REPO / "quickshell" / "Tour.qml").read_text(encoding="utf-8")
    stops = re.findall(r'\{ key: "([a-z]+)", title: qsTr', tour)
    check(stops == ["start", "search", "flyout", "widgets", "taskview", "settings", "end"] and "Seven stops" in text,
          "the tour has the seven stops the page counts, in the order it gives", str(stops))
    seed = (REPO / "quickshell" / "firstrun-io.py").read_text(encoding="utf-8")
    check(all(s in seed for s in ("Welcome to Nyxus", 'ALBUM = "Nyxus Wallpapers"', 'GUIDE_NAME = "Nyxus User Guide.pdf"', "first-hour.json", "stays deleted"))
          and (REPO / "quickshell" / "firstrun-user-guide.pdf").is_file() and "The first hour is not empty" in text and "stays deleted" in text,
          "the starter note, wallpapers and user guide the page describes are put in place by the product (T-0040)")
    bar = (REPO / "quickshell" / "Bar.qml").read_text(encoding="utf-8")
    check('SettingsStore.stringValue("bar_quiet", "quiet")' in bar and "At rest the bar keeps only the clock in view" in text,
          "the bar is quiet at rest by default, as the page says")
    curtain = (REPO / "quickshell" / "LoginCurtain.qml").read_text(encoding="utf-8")
    cap_ms = re.search(r"readonly property int loginCurtainCapMs: (\d+)", (REPO / "quickshell" / "Theme.qml").read_text(encoding="utf-8"))
    check("cap" in curtain and bool(cap_ms) and int(cap_ms.group(1)) <= 10000 and "covers the screen for a few seconds" in text,
          "the sign-in curtain lifts within a few seconds, as the page says", str(cap_ms.group(1) if cap_ms else None))
    about = re.search(r'<p id="pictures">(.*?)</p>', page, flags=re.S)
    said_how = visible_text(about.group(1)) if about else ""
    need = ("closed demo session", "demo user", "no network", "test tune", "stand-ins", "no window manager", "middle of the screen", "retouched",
            "no sound server", "set to UTC", "test machine's", "bottom strip")
    check(bool(about) and all(n in said_how for n in need) and 'href="#pictures"' in page,
          "the page says plainly how its pictures were made (a demo session, a test tune, stand-in track, no window manager)",
          str([n for n in need if n not in said_how]))
    # ── 7. what waits for another task: the five wallpapers and the CYAN label (T-0052), the sign-in card (T-0054) ──
    ap = image_size(PAGE.parent / "assets" / "shot-settings-appearance.jpg")
    check(ap == (1280, 800) and "top of its window" not in said_how, "the Appearance picture is the whole window, and the page no longer calls it a part")
    five = ["Concrete Rose", "Liquid Horizon", "Tatra Nocturne", "Twin Moons", "Urban Astronaut"]
    check(all(n in text for n in five) and "Five come with the system" in text and "The five wallpapers are in your Pictures folder" in text
          and "five come with the system" in text, "the page names the five wallpapers and says five in each place it counts them")
    set_list = REPO / "quickshell" / "wallpaper-set.list"
    if set_list.is_file():
        names = [ln.strip() for ln in set_list.read_text(encoding="utf-8").splitlines() if ln.strip() and not ln.startswith("#")]
        shown_names = sorted(n.removeprefix("suxyn-").replace("-", " ").title() for n in names)
        check(shown_names == five and all((REPO / "hypr" / "walls" / f"{n}.png").is_file() for n in names),
              "the five wallpapers on the page are exactly the ones in quickshell/wallpaper-set.list, and each picture is in the tree", str(shown_names))
        check("wallpaper-set.list" in seed, "the album in Pictures is made from the same list (firstrun-io.py reads it)")
        check('label: qsTr("ICE")' not in appearance and 'label: qsTr("CYAN")' in appearance,
              "Settings labels the first accent CYAN, as the Appearance picture shows")
    else:
        pend("the five wallpapers and the CYAN label are in the tree",
             "quickshell/wallpaper-set.list is not here yet: this page was shot from T-0052 (fcf02a2a) and lands after it")
    check((REPO / "scripts" / "install-greeter.sh").is_file() and (REPO / "quickshell" / "greeter" / "GreeterChrome.qml").is_file()
          and "assets/shot-login.jpg" in shown and "card of black glass" in text, "the sign-in screen the page pictures is in the tree and is put together at install")
    kit = REPO / "quickshell" / "greeter" / "greetbleed"
    if kit.is_dir():
        check((kit / "qmldir").is_file() and (kit / "MbGlass.qml").is_file()
              and re.search(r"^[^#\n]*\bcp -r [^\n]*greetbleed", (REPO / "scripts" / "install-greeter.sh").read_text(encoding="utf-8"), flags=re.M) is not None,
              "the black-glass card in the sign-in picture is in the tree, and the installer copies it")
    else:
        pend("the black-glass card in the sign-in picture is in the tree",
             "quickshell/greeter/greetbleed/ is not here yet: the picture is true once T-0054 lands, and this page lands after it (board #793)")
    check("Not pictured." in text and "installer" in text and "sign-in screen where you type your password" not in text,
          "the page says what it has no picture of (the installer, windows side by side), and no longer lists the sign-in screen")
    check((REPO / "quickshell" / "lock-shell.qml").is_file() and (REPO / "bin" / "nyxus-lock-guard").is_file() and (REPO / "tests" / "test_lock_before_sleep.py").is_file()
          and "The lock screen is its own program" in text and "up before the machine goes to sleep" in text,
          "the lock screen is its own program and is tested to be up before sleep, as the page says")

    # ── 8. privacy, and how it is built ────────────────────────────────────────────────────────────────────────────
    cat = (REPO / "quickshell" / "SettingsCatalog.qml").read_text(encoding="utf-8")
    priv = [re.search(r'title: qsTr\("([^"]+)"\)', row).group(1) for row in re.findall(r'\{\s*key:\s*"[a-z0-9_-]+"([^}]*)\}', cat, flags=re.S)
            if re.search(r'\bcat: "privacy"', row) and not re.search(r"\bdev:\s*true", row)]
    block = re.search(r"<h3 class=\"gap-top\">Privacy &amp; security in Settings</h3>(.*?)</ul>", page, flags=re.S)
    listed_priv = [html.unescape(x) for x in re.findall(r"<li><b>([^<.]+)\.</b>", block.group(1))] if block else []
    check(len(priv) == 6 and listed_priv == priv, "the six Privacy & security pages on the page are the six in the Settings catalog, in its order",
          f"page {listed_priv} / catalog {priv}")
    guide = (REPO / "docs" / "USER-GUIDE.md").read_text(encoding="utf-8")
    check("**No telemetry**" in notes and "**No telemetry**" in guide and "The endpoints in the source, by program" in guide
          and "Nyxus has no telemetry and no analytics" in text and "lists the addresses they contact" in text,
          "no telemetry, and a list of what goes online: the release notes and the user guide say what the page says")
    choice = (REPO / "quickshell" / "PrivacyChoice.qml").read_text(encoding="utf-8")
    privacy_page = (REPO / "quickshell" / "SetPagePrivacy.qml").read_text(encoding="utf-8")
    check("reports are kept on this computer only, never sent" in choice and "Weather never looks up your place; you type a city" in choice
          and 'qsTr("Nobody is watching or listening")' in privacy_page and "Crash reports stay on this computer" in text,
          "the privacy choices in the Welcome and the Privacy page say what the page says they say")
    check('heading: qsTr("Online lookups")' in privacy_page and "Nothing here is analytics" in privacy_page and '"music_metadata_lookups"' in privacy_page
          and "to fill in genres" in privacy_page and "looks up artist names to fill in genres" in text and "has a list of these online lookups" in text,
          "Settings, Privacy has the list of online lookups the page describes, and Media's artist lookup is on it")
    check("nothing in it reports" not in text and "every address" not in text, "the page does not say that nothing leaves the computer (some lookups are on by default)")
    check("Nothing listens for a phone" not in text, "the page does not promise that Phone link is off on a fresh install (audit row D5-030 is not a PASS)")

    built = re.search(r'<section id="built">(.*?)</section>', page, flags=re.S)
    built_text = visible_text(built.group(1)) if built else ""
    listing = subprocess.run(["bash", str(REPO / "scripts" / "run-tests.sh"), "--list"], capture_output=True, text=True, cwd=REPO)
    n_tests = re.search(r"^(\d+) tests discovered", listing.stdout, flags=re.M)
    runner = (REPO / "scripts" / "run-tests.sh").read_text(encoding="utf-8")
    listed_tests = re.findall(r"^[a-z]+ +(\S+/\S+)$", listing.stdout, flags=re.M)
    public_tests = [t for t in listed_tests if t.split("/")[0] not in PRIVATE]
    check(bool(n_tests) and int(n_tests.group(1)) == len(listed_tests) and len(public_tests) > 190 and "More than 190 tests" in built_text,
          f"the runner finds more than 190 tests outside the folders that are not published ({len(public_tests)} of {len(listed_tests)}), as the page says",
          f"{n_tests.group(1) if n_tests else listing.stdout[-200:] + listing.stderr[-200:]}; {len(listed_tests)} listed")
    check('HOME="$home"' in runner and re.search(r"^for t in sudo pkexec\b", runner, flags=re.M) is not None and "TRIPWIRE: test reached real" in runner
          and 'grep -q TRIPWIRE "$log"; then res=FAIL' in runner and "empty home folder of its own" in built_text and "trip-wires" in built_text,
          "each test gets its own home, and a trip-wire stands in for sudo and pkexec and fails the test that reaches it, as the page says")
    root_gate = (REPO / "scripts" / "check-all.sh").read_text(encoding="utf-8")
    shell_gate = (REPO / "quickshell" / "scripts" / "check-all.sh").read_text(encoding="utf-8")
    gated = re.search(r'^GATED="([^"]+)"', root_gate, flags=re.M)
    step4 = re.search(r'^STEP4="([^"]+)"', shell_gate, flags=re.M)
    check(bool(gated) and "check-personal" in gated.group(1).split() and "py_compile" in root_gate and "bash -n" in root_gate and "baseline" in root_gate
          and "Two gate scripts" in built_text and "searched for personal data" in built_text,
          "the code gate does what the page says: scripts must parse, the linters are held to a baseline, the tree is searched for personal data")
    design = {"check-contrast": ("THE READABILITY FLOOR", "text stays readable on the glass"),
              "check-one-surface": ("ONE GLASS SURFACE PER PANEL", "a panel is one sheet of glass"),
              "check-corners": ("ONE CURVE PER CORNER", "a corner has one curve"),
              "check-scale": ("ONE SPACING, TYPE AND TIMING SCALE", "spacing and type come from one scale"),
              "check-fields": ("A TEXT FIELD SHOWS ITS SHAPE AT REST", "an empty text field still shows its shape")}
    for name, (rule, said_as) in design.items():
        src = REPO / "quickshell" / "scripts" / f"{name}.py"
        check(bool(step4) and name in step4.group(1).split() and src.is_file() and rule in src.read_text(encoding="utf-8") and said_as in built_text,
              f"the design gate runs {name} ({rule.lower()}), and the page says so in plain words")
    steps3 = re.findall(r"<li><b>([^<.]+)\.</b>", re.search(r'<ol class="checks">(.*?)</ol>', page, flags=re.S).group(1)) if '<ol class="checks">' in page else []
    check(steps3 == ["Build", "Verify", "Double-check"] and "checked three times" in built_text, "the three checks are named, in order", str(steps3))
    # T-0058, the Owner's wording (board #870): the section now says who built the desktop and how the work is kept honest.
    # T-0059, T-0060: the credit is one form of the name ("Joseph Anthony"), everywhere. A check on the form, so that no other form has to be written here.
    licence = (REPO / "LICENSE").read_text(encoding="utf-8")
    holder = re.search(r"^Copyright \(C\) \d{4} (.+)$", licence, flags=re.M)
    check(bool(holder) and holder.group(1) == AUTHOR and f"Built by {AUTHOR}" in text and f"designed and directed by {AUTHOR}" in built_text
          and f"Copyright © 2026 {AUTHOR}." in text and f"Copyright (C) 2026 {AUTHOR}." in readme,
          "the page and the README credit the author by the name the licence carries", str(holder.group(1) if holder else None))
    for label, body in (("docs/index.html", text), ("README.md", re.sub(r"\s+", " ", readme)), ("LICENSE", re.sub(r"\s+", " ", licence))):
        other = re.findall(r"joseph(?! Anthony\b).{0,24}", body, flags=re.I)
        check(not other and AUTHOR in body, f"{label}: the author's name appears in its public form only", str(other[:3]))
    check("a team of AI models, Gemini and Claude" in built_text and "verified by another from a clean copy" in built_text
          and "read a third time by the head of the board" in built_text and "nothing is approved by whoever wrote it" in built_text
          and "Some files are locked to one specialist" in built_text and "None of them may use administrator rights" in built_text
          and "its program is not part of this repository" in built_text and "PLACEHOLDER" not in page,
          "the section says who wrote the code (AI models, named) and how they are kept to the rules, and holds no placeholder")
    board_in_tree = sorted(str(f.relative_to(REPO)) for f in tracked_files() if f.name in ("nyx-board", "nyx-board-wait") or f.name.startswith("nyxus_board"))
    check(not board_in_tree, "the control board's program is indeed not in this repository, as the page says", str(board_in_tree))

    # T-0058, by the numbers: counted on every run, in the files a public checkout has (see PRIVATE). A figure is rounded
    # down and may lag behind a growing tree by a fifth, but it may never say more than the count.
    files = published(tracked_files())
    held_back = sorted({f.relative_to(REPO).parts[0] for f in tracked_files()} & set(PRIVATE))
    check(not any(f.relative_to(REPO).parts[0] in PRIVATE for f in files) and len(files) > 1500,
          f"the numbers are counted without the folders the public repository does not carry (here: {', '.join(held_back) or 'none present'})")
    kinds = {"QML": (".qml",), "Python": (".py",), "shell": (".sh",), "GLSL shaders": (".frag", ".vert")}
    counted = {name: count_lines(files, ends) for name, ends in kinds.items()}
    total = sum(counted.values()) + count_lines(files, (".js", ".cpp", ".h"))
    nums = re.search(r'<h3>By the numbers</h3>\s*<ul class="nums"[^>]*>(.*?)</ul>\s*<p class="sub">(.*?)</p>', built.group(1) if built else "", flags=re.S)
    nums_text = visible_text(nums.group(1)) if nums else ""
    nums_note = visible_text(nums.group(2)) if nums else ""
    big = re.search(r"(\d+)k\+ lines of code", nums_text)
    check(bool(big) and 0.8 * total <= int(big.group(1)) * 1000 <= total,
          f"the page's lines of code ({big.group(1) if big else '?'}k+) are no more than the published files hold ({total:,} lines of QML, Python, shell, GLSL, JavaScript and C++)")
    for name, n in counted.items():
        said_k = re.search(r"([0-9.]+k) " + re.escape(name), nums_text)
        check(bool(said_k) and 0.8 * n <= thousands(said_k.group(1)) <= n,
              f"the page's {name} figure ({said_k.group(1) if said_k else '?'}) is the published files' count, rounded down ({n:,} lines)")
    shader_files = [f for f in files if f.suffix in (".frag", ".vert")]
    check(len(shader_files) > 40 and f"{len(shader_files)} GLSL shader files" in nums_text,
          f"the page counts the GLSL shader files the published tree holds ({len(shader_files)})", nums_text)
    check(f"{len(apps)} apps" in nums_text and f"{shown_pages} Settings pages" in nums_text and "190+ tests" in nums_text
          and f"{len(apps)} built-in apps with zero telemetry" in text,
          "the strip and the hero count the apps, the Settings pages and the tests as the rest of the page does")
    check("Counted in this repository" in nums_note and "comments, blank lines and the tests counted too" in nums_note
          and "QML, Python, shell, GLSL, JavaScript or C++" in nums_note and "rounded down" in nums_note
          and "not how good it is" in nums_note and "early software" in nums_note,
          "the note under the numbers says what was counted and how, and does not oversell it")
    uncounted = sorted(set(m.group(0).lower() for m in re.finditer(r"\b(commits?|hours?|man-hours|downloads|users|stars)\b", nums_text + " " + nums_note, flags=re.I)))
    check(not uncounted, "the strip states no figure this test cannot count from the tree (commits and hours are not in a tree of files)", str(uncounted))
    # The two figures that are NOT in a tree of files (Head, board #874; reproduced by the builder from both repositories'
    # `git log --all --format=%at` on 19 December 2026: 5,736 distinct commit times, 807.6 h by the rule the page gives).
    # This test cannot count them, so it holds the page to saying what they are, apart from the counted strip.
    history = [visible_text(m) for m in re.findall(r'<p class="sub">(.*?)</p>', built.group(1) if built else "", flags=re.S) if "commits" in m]
    check(len(history) == 1 and history[0].strip().startswith("The private development history behind it: 5,700+ commits across two repositories (Nyxus-Core and Nyxus-Suxyn)")
          and "about 810 hours of commit activity, estimated from commit timestamps" in history[0]
          and "by the author and by the models together" in history[0] and "less than two hours apart count as one sitting" in history[0]
          and "45 minutes" in history[0] and history[0].strip().endswith("The public repository carries a condensed history.")
          and len(re.findall(r"\bcommits\b", built_text)) == 3 and "git-verified" not in text and not re.search(r"\b\d[\d,]*\+? hours\b(?! of commit activity)", built_text),
          "the commit and hour figures stand in one sentence of their own, labelled as the private history, as an estimate from commit "
          "timestamps with its rule, and as more than the public repository shows", str(history))
    check(any((REPO / "quickshell" / "shaders").glob("starlight*.frag")) and "A live GLSL starfield sky" in text
          and (REPO / "quickshell" / "BarSpectrum.qml").is_file() and "reacts to your pointer and your music" in text
          and "--detach-sign" in (REPO / "iso-builder" / "build-iso.sh").read_text(encoding="utf-8") and "built as a signed image you can verify" in text,
          "the hero's one-line summary holds: the sky is a GLSL shader, the bar answers the pointer and the music, and the image build signs the image")
    pac = [(REPO / "iso-builder" / "profile" / "pacman.conf"), (REPO / "iso-builder" / "profile" / "airootfs" / "etc" / "pacman.conf")]
    release = (REPO / "tools" / "nyxus-release").read_text(encoding="utf-8")
    check(all(re.search(r"^SigLevel\s*=\s*Required\b", f.read_text(encoding="utf-8"), flags=re.M) for f in pac)
          and "repo-add --sign" in release and "--sign" in release and "refuse a repository package without a valid signature" in built_text,
          "repository packages must be signed (both pacman.conf files), and the release tool signs the packages and the index")
    keys = REPO / "packaging" / "keys"
    key_files = sorted(f for f in keys.iterdir() if f.is_file())
    check(fp in (keys / "FINGERPRINT").read_text(encoding="utf-8").replace(" ", "") and b"BEGIN PGP PUBLIC KEY BLOCK" in (keys / "nyxus-signing.asc").read_bytes()
          and not any(b"PRIVATE KEY" in f.read_bytes() for f in key_files) and "Only its public half and its fingerprint are in the source" in built_text,
          "the key folder holds the public key and the fingerprint the page prints, and no private key")
    iso = (REPO / "iso-builder" / "build-iso.sh").read_text(encoding="utf-8")
    check("--detach-sign" in iso and ".sha256" in iso and 'if [[ -n "${NYXUS_SIGN_KEY:-}" ]]' in iso
          and "a checksum beside each image and, with the release key, a signature" in built_text,
          "the image build writes a checksum, and a signature when it is given the release key, as the page says")
    grants = []
    for f in sorted((REPO / "polkit" / "actions").glob("*.policy")):
        grants += re.findall(r"<allow_(?:any|inactive|active)>([a-z_]+)</allow_", f.read_text(encoding="utf-8"))
    check(len(grants) >= 60 and set(grants) == {"auth_admin"} and "Every job in the policy files needs the administrator password" in built_text
          and "none keeps the password" in built_text,
          "every action in polkit/actions/ needs the administrator password: none is granted silently and none keeps the password", str(sorted(set(grants))))
    check((REPO / "bin" / "nyxus-shell-supervisor").is_file() and (REPO / "tests" / "test-shell-supervisor-lkg.sh").is_file()
          and (REPO / "tests" / "test-shell-supervisor-hang.sh").is_file() and "falls back to the last copy that worked" in built_text,
          "the shell supervisor and its crash, hang and last-good tests are in the tree")
    check((REPO / "iso-builder" / "profile" / "airootfs" / "etc" / "grub.d" / "41_nyxus_recovery").is_file()
          and "snapshot" in (REPO / "tools" / "apply-shell.sh").read_text(encoding="utf-8") and "recovery entry in its boot menu" in built_text,
          "the recovery boot entry and the snapshot before a shell deploy are in the tree")
    gpl = licence.find("                    GNU GENERAL PUBLIC LICENSE\n                       Version 3, 29 June 2007\n")
    gpl_end = licence.find("<https://www.gnu.org/licenses/why-not-lgpl.html>.\n")
    gpl_text = licence[gpl:gpl_end + len("<https://www.gnu.org/licenses/why-not-lgpl.html>.\n")] if 0 <= gpl < gpl_end else ""
    check(hashlib.sha256(gpl_text.encode("utf-8")).hexdigest() == "3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986",
          "LICENSE holds the GNU General Public License, version 3, word for word as gnu.org publishes it")
    check("SPDX-License-Identifier: GPL-3.0-or-later" in licence and "or (at your option) any later" in licence
          and "under the GPL-3.0-or-later licence" in built_text and "GPL-3.0-or-later licence" in text and "GPL-3.0-or-later" in readme
          and not re.search(r"\bMIT\b", text + readme), "the licence the page and the README name is the one in LICENSE")
    check("Trademark & Brand Notice" in licence and "section 7(e)" in licence and fp in licence.replace(" ", "") and "Scope note" in licence
          and "The names and logos are not part of it" in text and "a modified version needs a name of its own" in re.sub(r"\s+", " ", readme),
          "LICENSE keeps the scope note and says how the names and logos may be used, and the page and the README point to it")
    # Every shader source of this project says its licence under the #version line; one that carries somebody's code names them.
    heads, portions = [], set()
    for f in sorted((REPO / "quickshell" / "shaders").rglob("*.frag")):
        lines = f.read_text(encoding="utf-8").split("\n")
        at = next((n for n, ln in enumerate(lines) if ln.startswith("#version")), None)
        head = lines[at + 1:at + 5] if at is not None else []
        theirs = [ln.split("(c) ", 1)[1].split(" (", 1)[0] for ln in head if ln.startswith("// Portions Copyright (c) ")]
        portions |= set(theirs)
        if head[:2] != ["// SPDX-License-Identifier: GPL-3.0-or-later" + (" AND MIT" if theirs else ""), f"// Copyright (C) 2026 {AUTHOR} — Nyxus Suxyn"]:
            heads.append(f.name)
    check(not heads and portions == {"2014 David Hoskins", "2017 Pavel Dobryakov"} and all(f"Copyright (c) {who}" in licence for who in portions)
          and "Permission is hereby granted, free of charge" in licence,
          "every shader in quickshell/shaders/ carries its licence line, and the notices of the code some of them build on are in LICENSE", f"{heads[:5]}; {portions}")
    for label, body in (("docs/index.html", page), ("README.md", readme)):
        check(not re.search(r"captured from the running desktop|screenshots of the running desktop|parts of screenshots", body),
              f"{label}: nothing claims the pictures come from somebody's running desktop")
    battery = (REPO / "quickshell" / "BatteryWatch.qml").read_text(encoding="utf-8")
    check("Sys.urgent(" in battery and "nearly empty battery" in text, "the urgent battery notice the page describes is in the product (T-0043)")
    for f in ("tools/apply-shell.sh", "docs/ISO.md", "docs/USER-GUIDE.md", "quickshell/BarSpectrum.qml", "quickshell/Swirl.qml",
              "quickshell/HeadlinerSky.qml", "quickshell/PullGlance.qml", "quickshell/FlyCard.qml", "installer/calamares",
              "quickshell/Lock.qml", "quickshell/LockEarth.qml", "quickshell/LoginCurtain.qml", "quickshell/SidePanel.qml", "quickshell/Launcher.qml"):
        check((REPO / f).exists(), f"{f}, which the page relies on, is in the tree")

    # ── 9. the disk and the start-up (T-0058, after T-0009): Encrypt system and Secure Boot ─────────────────────────────
    part = (REPO / "iso-builder" / "profile" / "airootfs" / "etc" / "calamares" / "modules" / "partition.conf").read_text(encoding="utf-8")
    sb_doc = (REPO / "docs" / "SECURE-BOOT.md").read_text(encoding="utf-8") if (REPO / "docs" / "SECURE-BOOT.md").is_file() else ""
    check(re.search(r"^enableLuksAutomatedPartitioning:\s*true\b", part, flags=re.M) is not None
          and re.search(r"^luksGeneration:\s*luks2\b", part, flags=re.M) is not None and (REPO / "tests" / "test_p07e_luks_secureboot.py").is_file(),
          "the installer's automatic partitioning offers Encrypt system, with LUKS2, and its wiring has a test in the tree")
    check((REPO / "bin" / "nyxus-secureboot").is_file() and "**For installing, Secure Boot must be off.**" in sb_doc
          and "The Nyxus Suxyn USB is not signed" in sb_doc and "nyxus-secureboot --setup" in sb_doc and "keys of your own" in sb_doc,
          "the Secure Boot tool and its guide are in the tree, and the guide says Secure Boot must be off to install")
    for label, body in (("docs/index.html", text), ("README.md", re.sub(r"\s+", " ", readme))):
        check("Encrypt system" in body and "LUKS2" in body and "does not encrypt" not in body and f"{ISO_DATE} image carries it" in body.replace("`", "")
              and "no published image" not in body, f"{label}: says the installer can encrypt the disk (Encrypt system, LUKS2), and that the published image carries it")
        check("Secure Boot must be off to install" in body and "is not signed for it" in body and "keys of your own" in body
              and "nyxus-secureboot" in body and "Secure Boot must be off, and" not in body,
              f"{label}: says Secure Boot must be off to install, and can be set up afterwards with keys of your own")
        # Stage 1, N1 (board #882): the tool makes and enrols the keys; the person switches Secure Boot on in the firmware.
        check(re.search(r"nyxus-secureboot`?\s+(?:turns on|enables|switches on)", body) is None and re.search(r"nyxus-secureboot`? sets (?:it|up Secure Boot)", body) is not None
              and "in the firmware" in body,
              f"{label}: does not say the tool turns Secure Boot on (the guide has the person do that in the firmware)")
    check("Turn Secure Boot on** in the firmware" in sb_doc, "the guide does have the person turn Secure Boot on in the firmware (its step 5)")
    check(page.count('href="SECURE-BOOT.md"') >= 2 and "(docs/SECURE-BOOT.md)" in readme,
          "the page and the README both lead to docs/SECURE-BOOT.md")

    print(f"test_show_page: {'PASS' if not FAIL else f'FAIL ({FAIL})'} ({PASS} ok" + (f", {PEND} PENDING" if PEND else "") + ")")
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
