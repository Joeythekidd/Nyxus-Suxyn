#!/usr/bin/env python3
"""T-0048, T-0058: the show page and README.md show the desktop as it is, and say only what is true.

T-0271: the show page is two pages now. docs/index.html, the front page, shows: the film, large pictures, a line or two to
each, and the way to get the image. docs/details/index.html, "Every detail", explains: the text and the pictures the front
page had before. A fact is checked where it stands. The checks below that say "the page" read Every detail; the front page
has a part of its own (front_page() below), and everything both of them say is held to the tree in both.

What this holds, and why each part is here:
  1. The old two-theme branding is gone from both files (the Owner's order: zero hits), and the page claims nothing the
     product no longer ships (the assistant, the music-production tiles and the tape left the product in T-0041).
  2. The September 2026 pictures were ARCHIVED, not deleted (Rule 5): every one of the 32 files is in
     docs/history/show-page-2026-09/ with the SHA-256 the RESTORE note lists, and its restore script runs clean. The
     archive is not in the public repository: where the folder is missing, its checks are left out, and no page links to it.
  3. Every picture the two files show exists, is a real JPEG or PNG, and has the size the page says it has. A missing
     <img> does not throw: it renders a broken icon. docs/check-assets.sh is run too, as the task's own proof.
  4. The page loads nothing from the network. Its one script is written into the page, reaches for nothing outside it and
     stores nothing, and with scripts off every picture is still on the page (the accent switch, the tabs and the zoom
     are made by the script). T-0058: the front page's script twinkles stars behind the name and works a strip of paint
     the reader can stir. Both are drawn in the browser; the stars hold still and the strip is left out when less motion
     is asked for; and there is no shooting star (the Owner's word, board #872).
  5. The FACTS on the page are counted from the tree, here, every run: the number of Settings pages, the apps, the
     widgets, the keys, the languages, the signing-key fingerprint. If the product changes, this goes red until the
     page is brought back in line, so the page cannot quietly go stale again (the old one said "48 Settings pages"
     and "two looks" for three months).
  6. Every picture, every clip and every film is covered one by one: it is one of the five sizes a picture here can have, it
     carries no camera or program metadata, and the name of the account and of the machine that made it is nowhere in
     its bytes. (What can be READ in a picture is checked by eye and by OCR before it is committed; the log is kept
     with the ticket.)
  7. How it is built: the test count, the gate scripts and what each one holds, the signature rule, who has to type a
     password (four everyday controls do not ask, T-0106) and the six Privacy & security pages are read from the tree too.
  8. T-0058, by the numbers: the lines of code, the shader files and the tests are COUNTED here on every run, and only
     in what a reader of the PUBLIC repository gets. The folders the public repository never carries (PRIVATE below:
     personal/, machines/, legacy/, ledger-src/, portals/, and archive/, part of which is left out too) are skipped, so
     the count is the same in the working tree and in a public checkout. (The first submit counted them in and said
     460k+; Stage 1 caught it, board #882.) A figure on the page is rounded DOWN and may lag behind a growing tree,
     but it may never say more than the count. The page also names who built the desktop (board #870).
  9. T-0058, the disk and the start-up: what the page and the README say about "Encrypt system" and Secure Boot is
     held to the installer's own configuration and to docs/SECURE-BOOT.md.
 10. T-0059, the release: the page and the README offer one image. T-0084: its facts stand in docs/release.json and nowhere
     else; tools/check-public-pages.py writes them into the pages, and tests/test_check_public_pages.py holds that. Here: the
     licence they name is the one in LICENSE (the GPL word for word, the reserved artwork of T-0325, the note on the names, the
     notices of other people's code); and the author's name appears in its public form only. This test does not go online: it cannot
     tell whether the download links answer. Whoever publishes the page checks that.

PEND lines. Two things the page shows are true only once another task is in the tree, and the Head lands this page
after them (board #793): the five-wallpaper set and the CYAN label (T-0052), and the black-glass card on the sign-in
screen (T-0054). While the tree lacks one of them, its checks print PEND, not PASS, and the last line counts them. The
moment the tree has it they turn into ordinary checks, with nothing to edit here. A PEND never hides a FAIL.
T-0101: a PEND also says where the tree has outgrown the page (the shader files). The page then says
LESS than the tree holds, which rule 8 allows; every run says so until docs/index.html is edited. Saying MORE is a FAIL.

T-0113: the four pages under docs/craft/ and their craft-* pictures have a test of their own, tests/test_show_page_craft.py.

It reads files only. It starts no shell and needs no display.
"""
from __future__ import annotations

import hashlib
import html
import json
import os
import pwd
import re
import socket
import struct
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
FRONT = REPO / "docs" / "index.html"
PAGE = REPO / "docs" / "details" / "index.html"      # T-0271: the long text and its pictures stand here; the front page shows the desktop
README = REPO / "README.md"
DOCS = REPO / "docs"
ON_GITHUB = "https://github.com/Joeythekidd/Nyxus-Suxyn/blob/main/docs/"      # the web site sends a .md file as plain text (T-0084)
ARCHIVE = REPO / "docs" / "history" / "show-page-2026-09"

# T-0084: the facts of the image are in docs/release.json. While the newest release has none, the pages say so.
RELEASE = json.loads((REPO / "docs" / "release.json").read_text(encoding="utf-8"))
IMAGE = next((r["image"] for r in RELEASE["releases"] if r["version"] == RELEASE["version"]), None)
IMAGE_HOST = [IMAGE["url"].split("/")[2]] if IMAGE else []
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
    """Width and height read from the file's own header (JPEG, PNG or WebP). None if it is none of them."""
    data = path.read_bytes()
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        if data[12:16] == b"VP8X":
            return int.from_bytes(data[24:27], "little") + 1, int.from_bytes(data[27:30], "little") + 1
        if data[12:16] == b"VP8 ":
            return int.from_bytes(data[26:28], "little") & 0x3FFF, int.from_bytes(data[28:30], "little") & 0x3FFF
        bits = int.from_bytes(data[21:25], "little")
        return (bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1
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


def loaded_shaders() -> tuple[int, int]:
    """(shaders the shell loads, shaders there are) in quickshell/shaders/: a file counts as loaded when QML code, not a comment,
    names its built .qsb. A test or an archived QML file is not the shell."""
    root = REPO / "quickshell"
    keep_strings = re.compile(r'("(?:\\.|[^"\\\n])*")|//[^\n]*|/\*.*?\*/', flags=re.S)
    code = "\n".join(keep_strings.sub(lambda m: m.group(1) or "", f.read_text(encoding="utf-8")) for f in sorted(root.rglob("*.qml"))
                     if not {"tests", "archive"} & set(f.relative_to(root).parts))
    # a name may carry the open-top suffix, put in while the shell runs: "shaders/swirl_view" + root._sfx + ".frag.qsb"
    names = set(re.findall(r'shaders/((?:sept/|fine/)?[A-Za-z0-9_-]+)(?:"\s*\+\s*root\._sfx\s*\+\s*")?(?:\.[a-z]+)?\.frag\.qsb', code))
    names |= set(re.findall(r'shaders/(spectrum_view\.bleed)\.frag\.qsb', code))
    there = {f.relative_to(root / "shaders").as_posix()[:-len(".frag")] for f in (root / "shaders").rglob("*.frag")}
    return len(names & there), len(there)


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


def archive_checks() -> None:
    """The September pictures: every one still here, byte for byte, with a script that puts them back."""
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


def film_checks(page: str, films: list[str]) -> tuple[list[str], list[str]]:
    """What is wrong with the films a page shows, and their names. A still first; nothing of a film is fetched, and nothing
    sounds, before somebody presses play."""
    film_bad, film_names = [], []
    for tag in films:
        src, still = re.search(r'\bsrc="assets/(film-[a-z0-9-]+)\.mp4"', tag), re.search(r'\bposter="assets/(film-[a-z0-9-]+)\.jpg"', tag)
        if not (src and still and src.group(1) == still.group(1)):
            film_bad.append(f"{tag[:80]}: needs a file in docs/assets/ and a still of the same name")
            continue
        name = src.group(1)
        film_names.append(name)
        mp4, jpg = REPO / "docs" / "assets" / f"{name}.mp4", REPO / "docs" / "assets" / f"{name}.jpg"
        if not (mp4.is_file() and jpg.is_file() and image_size(jpg) == (1920, 1080) and 'width="1920" height="1080"' in tag):
            film_bad.append(f"{name}: the film or its still is missing, or is not 1920 by 1080")
            continue
        body = mp4.read_bytes()
        if not (body[4:8] == b"ftyp" and 0 < body.find(b"moov") < body.find(b"mdat") and b"soun" in body and len(body) < 17 * 1024 * 1024):
            film_bad.append(f"{name}: not an MP4 under 17 MB, with sound, that can start before it is whole ({len(body)} bytes)")
        if 'preload="none"' not in tag or "controls" not in tag or "playsinline" not in tag or re.search(r"\b(?:autoplay|loop|muted|data-late)\b", tag):
            film_bad.append(f"{name}: a film has controls, loads nothing by itself and never starts by itself")
        if len((re.search(r'aria-label="([^"]*)"', tag) or [None, ""])[1].split()) < 25:
            film_bad.append(f"{name}: not described for people who cannot see it")
        secs, said_len = clip_seconds(mp4), re.search(r'data-len="(\d):(\d\d), with sound"><video class="film-v" src="assets/%s\.mp4"' % name, page)
        if not said_len or abs(int(said_len[1]) * 60 + int(said_len[2]) - secs) > 1:
            film_bad.append(f"{name}: the page gives its length as {said_len and said_len[0][:20]}, it is {secs:.1f} s")
    return film_bad, film_names


# These documents are the project's own notes: the public repository does not carry them, so nothing public leads to them.
HELD_BACK = ("MAINTAINING.md", "RELEASE-CHECKLIST.md", "LICENSES-AUDIT.md", "NYXUS-SYSTEM-BLUEPRINT", "archive/", "personal/", "legacy/", "machines/")
NUMBERS = dict(zip("zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty".split(), range(21)))


LIVE = DOCS / "live.js"
REACHES = (r"fetch\s*\(|XMLHttpRequest|WebSocket|EventSource|sendBeacon|importScripts|\bimport\s*\(|localStorage|sessionStorage|indexedDB|document\.cookie|"
           r"\beval\s*\(|new Function|window\.open|navigator\.|location\.(?:href|assign|replace)|createElement\(\s*[\"']script|https?:|[\"']//")


def named_files(front: str, live: str) -> set[str]:
    """Every file beside the front page that the page, its style sheet or its script names, as a path below docs/."""
    names = set(re.findall(r'\b(?:src|poster|data-src|data-horizon|data-moving)="([^":]+)"', front))
    names |= {x for x in re.findall(r"url\(\s*['\"]?([^)'\"]+)", front) if not x.startswith("data:")}
    return names | {"live/" + x for x in re.findall(r"([a-z0-9-]+\.(?:webp|mp4|jpg|png))\b", live)}


def plain(code: str) -> str:
    """Shader code without its comments, spaces and the marks a browser writes differently, to compare two copies of it."""
    code = re.sub(r"/\*.*?\*/|//[^\n]*", " ", code, flags=re.S)
    return re.sub(r"\s+|\b(?:highp|mediump|lowp)\b", "", code)


def front_page(front: str, readme: str, image: dict | None) -> set[str]:
    """T-0271: docs/index.html. It shows, in few words; what it says is held to the tree like the rest. Returns the files it shows."""
    text = visible_text(re.sub(r"<script\b.*?</script>", " ", front.split("<body", 1)[1], flags=re.S))
    n_words = len(text.split())
    check(n_words <= 1500, f"the front page shows more than it tells: {n_words} words, and never more than 1,500")
    check("details/" in front and front.count('href="details/') >= 4, "the front page leads to Every detail")
    live = LIVE.read_text(encoding="utf-8")
    missing = sorted(x for x in named_files(front, live) if not (DOCS / x).is_file())
    check(not missing, f"every one of the {len(named_files(front, live))} files the front page and its script name is there", str(missing))
    broken = front.replace("assets/shot-weather.jpg", "assets/shot-gone.jpg"), live.replace("bar-left.webp", "bar-gone.webp")
    check(sorted(x for x in named_files(*broken) if not (DOCS / x).is_file()) == ["assets/shot-gone.jpg", "live/bar-gone.webp"],
          "and that check does see a missing one: with a picture and a piece of the bar renamed, it names both")
    spare = sorted(f.name for f in (DOCS / "live").iterdir() if f"live/{f.name}" not in named_files(front, live))
    check(not spare, "docs/live/ holds nothing the front page does not use", str(spare))
    # its pictures
    bad, shown = [], set()
    for tag in re.findall(r"<img\b[^>]*>", front, flags=re.S):
        src, alt, w, h = (re.search(r'\b%s="([^"]*)"' % a, tag) for a in ("src", "alt", "width", "height"))
        f = DOCS / src.group(1) if src else None
        if not (src and alt and w and h) or not re.fullmatch(r"(?:assets/(?:shot|craft-wall)-[a-z0-9-]+\.jpg|live/[a-z-]+\.webp)", src.group(1)) or not f.is_file():
            bad.append(f"{tag[:80]}: needs a picture in docs/assets/, alt, width and height")
            continue
        shown.add(src.group(1))
        if image_size(f) != (int(w.group(1)), int(h.group(1))):
            bad.append(f"{src.group(1)}: the page says {w.group(1)}x{h.group(1)}, the file is {image_size(f)}")
        # a picture says what it shows. Two kinds do not: the horizon behind the name, and a second page of an app, which stands in the frame of a described picture
        quiet = 'class="still"' in tag or 'aria-hidden="true"' in tag
        if (len(alt.group(1).split()) < 6) != quiet:
            bad.append(f"{src.group(1)}: the alt text does not describe the picture")
    check(len(shown) >= 24 and not bad, "every picture on the front page is a real file in docs/assets/ with a true size and a described alt text", "\n     ".join(bad))
    twice = sorted({x for x in shown if x != "live/horizon.webp" and len(re.findall(r'<img\b[^>]*\bsrc="%s"' % re.escape(x), front)) > 1})
    check(not twice, "the front page shows no picture twice; only the horizon opens and closes it", str(twice))
    walls = {x for x in shown if "craft-wall-" in x}
    check(walls == {f"assets/{q.name}" for q in (DOCS / "assets").glob("craft-wall-*.jpg")} and len(walls) == 12, "the twelve 4K wallpapers are on the front page")
    # its clips and its film
    videos = re.findall(r"<video\b[^>]*>", front, flags=re.S)
    films = [v for v in videos if 'class="film-v"' in v]
    click_clips = [v for v in videos if 'class="clip-v"' in v]
    clip_bad = []
    frames = re.findall(r'<div class="(?:frame|strip)">(.*?)</figure>|<div class="strip">(.*?)</div>', front, flags=re.S)
    inside = [a or b for a, b in frames]
    for tag in (v for v in videos if v not in films and v not in click_clips):
        src, still = re.search(r'\bsrc="(assets/clip-[a-z-]+\.mp4)"', tag), re.search(r'\bposter="(assets/shot-[a-z-]+\.jpg)"', tag)
        label = re.search(r'aria-label="([^"]*)"', tag)
        over = 'aria-hidden="true"' in tag      # it lies over a described picture and moves it: the picture speaks for both
        if not (src and (DOCS / src.group(1)).is_file() and (over or (still and (DOCS / still.group(1)).is_file()))):
            clip_bad.append(f"{tag[:80]}: needs a clip and a still of it in docs/assets/")
            continue
        shown.add(src.group(1))
        if still:
            shown.add(still.group(1))
        size = (DOCS / src.group(1)).stat().st_size
        seen_late = "data-late" in tag or any(tag in x for x in re.findall(r'<figure class="whole">(.*?)</figure>', front, flags=re.S))
        if not all(re.search(r"\b%s\b" % w, tag) for w in ("muted", "loop", "playsinline")) or not seen_late or 'preload="none"' not in tag or re.search(r"\b(?:autoplay|controls)\b", tag):
            clip_bad.append(f"{src.group(1)}: a clip is silent, loops, and is fetched only when it is seen")
        if size > 3 * 1024 * 1024:
            clip_bad.append(f"{src.group(1)}: over 3 MB ({size} bytes)")
        if over:
            if 'tabindex="-1"' not in tag or not any(tag in x and re.search(r'<img\b[^>]*\balt="[^"]{40,}"', x.split(tag)[0]) for x in inside):
                clip_bad.append(f"{src.group(1)}: hidden from screen readers, but no described picture lies under it")
        elif not label or len(label.group(1).split()) < 12:
            clip_bad.append(f"{src.group(1)}: not described for people who cannot see it")
    check(len(videos) - len(films) - len(click_clips) >= 8 and not clip_bad, "the front page's clips are small, silent and described, and each waits until it is seen", "\n     ".join(clip_bad))
    click_bad, click_names = [], []
    for tag in click_clips:
        src, still = re.search(r'\bsrc="((?:assets|built)/clip-[a-z0-9-]+)\.mp4"', tag), re.search(r'\bposter="((?:assets|built)/clip-[a-z0-9-]+)\.jpg"', tag)
        if not (src and still and src.group(1) == still.group(1)):
            click_bad.append(f"{tag[:80]}: needs a clip in docs/assets/ or docs/built/ and a still of the same name")
            continue
        name = src.group(1)
        click_names.append(name)
        mp4, jpg = DOCS / f"{name}.mp4", DOCS / f"{name}.jpg"
        if not (mp4.is_file() and jpg.is_file() and image_size(jpg) == (1920, 1080) and 'width="1920" height="1080"' in tag):
            click_bad.append(f"{name}: the clip or its still is missing, or is not 1920 by 1080")
            continue
        body = mp4.read_bytes()
        if not (body[4:8] == b"ftyp" and 0 < body.find(b"moov") < body.find(b"mdat") and b"soun" not in body and len(body) < 3 * 1024 * 1024):
            click_bad.append(f"{name}: not a silent MP4 under 3 MB that can start before it is whole ({len(body)} bytes)")
        if 'preload="none"' not in tag or "controls" not in tag or "playsinline" not in tag or re.search(r"\b(?:autoplay|loop|muted|data-late)\b", tag):
            click_bad.append(f"{name}: a click-to-play clip has controls, loads nothing by itself and never starts by itself")
        if len((re.search(r'aria-label="([^"]*)"', tag) or [None, ""])[1].split()) < 25:
            click_bad.append(f"{name}: not described for people who cannot see it")
        secs, said_len = clip_seconds(mp4), re.search(r'data-len="(\d):(\d\d), no sound"><video class="clip-v" src="%s\.mp4"' % name, front)
        if not said_len or abs(int(said_len[1]) * 60 + int(said_len[2]) - secs) > 1:
            click_bad.append(f"{name}: the page gives its length as {said_len and said_len[0][:20]}, it is {secs:.1f} s")
    shown.update(f"{n}{e}" for n in click_names for e in (".mp4", ".jpg"))
    check(click_names == ["built/clip-msi-crash", "assets/clip-real-idle", "assets/clip-msi-benchmark"] and not click_bad and 'id="real-idle"' in front and 'href="details/#real-idle"' in front,
          "the three clips from a real laptop, crashed on purpose, at rest and in the benchmark, are small silent MP4s beside the page with their 1080p stills, described, with their true lengths, and load only when asked",
          "\n     ".join(click_bad))
    film_bad, film_names = film_checks(front, films)
    shown.update(f"assets/{n}{e}" for n in film_names for e in (".mp4", ".jpg"))
    check(film_names == ["film-nyxus-2", "film-app-photos", "film-app-media", "film-photo-edit"] and not film_bad,
          "the film and the three of the apps are files beside the page, described, with their true lengths, and they load and play only when asked", "\n     ".join(film_bad))
    marks = [float(x) for x in re.findall(r'<li data-at="([\d.]+)">', front)]
    check(len(marks) >= 8 and marks == sorted(marks) and marks[-1] < clip_seconds(REPO / "docs" / "assets" / "film-nyxus-2.mp4")
          and all(f'<li data-at="{x}"><b>{int(float(x)) // 60}:{int(float(x)) % 60:02d}</b>' in front for x in re.findall(r'<li data-at="([\d.]+)">', front)),
          "the list beside the film names its moments in order, at the times it says", str(marks))
    # its scripts, and what they reach for
    scripts = re.findall(r"<script\b([^>]*)>(.*?)</script>", front, flags=re.S | re.I)
    js = scripts[0][1] if scripts else ""
    static = re.sub(r"<script\b.*?</script>", "", front, flags=re.S)
    reach = sorted(set(re.findall(REACHES, js) + re.findall(REACHES, live)))
    check([a.strip() for a, _ in scripts] == ["", 'src="live.js" defer'] and not scripts[1][1].strip() and not reach and not re.search(r"\son[a-z]+\s*=\s*[\"']", static) and not re.search(r"\son[a-z]+=", live)
          and "This page loads nothing from anywhere else, sends nothing and stores nothing." in text,
          "the front page has one script of its own and one file beside it: they load nothing from elsewhere, send nothing and store nothing, and no tag carries an inline handler", f"{[a for a, _ in scripts]}; reaches for {reach}")
    loads = re.findall(r'<(?:img|link|source|video|audio|iframe|script)\b[^>]*\b(?:src|href|poster)="(?:https?:)?//[^"]*"', front, flags=re.I)
    faces = re.findall(r"url\(\s*['\"]?([^)'\"]+)", re.search(r"<style>(.*?)</style>", front, flags=re.S).group(1))
    fonts = [x for x in faces if x.startswith("fonts/")]
    check(not loads and "@import" not in front and set(faces) == {*fonts, "live/bar-glass.webp"} and sorted(fonts) == ["fonts/inter-digits.woff2", "fonts/inter-latin.woff2", "fonts/orbitron-clock.woff2"]
          and all((DOCS / x).read_bytes()[:4] == b"wOF2" for x in fonts) and sorted(x.name for x in (DOCS / "fonts").iterdir()) == ["Inter-LICENSE.txt", "Orbitron-LICENSE.txt", *(Path(x).name for x in sorted(fonts))]
          and all("SIL OPEN FONT LICENSE" in (DOCS / "fonts" / f"{x}-LICENSE.txt").read_text(encoding="utf-8").upper() for x in ("Inter", "Orbitron")),
          "the front page loads no picture, font, style or frame from the network; its three small fonts stand beside it, with their licences", f"{loads}; {faces}")
    # the desktop at the top, and the Earth: "the system's own code" is meant word for word
    own, strange = {}, []
    for name, file in (("sky", "headliner"), ("splat", "swirl_splat"), ("curl", "swirl_curl"), ("vorticity", "swirl_vorticity"), ("divergence", "swirl_divergence"), ("pressure", "swirl_pressure"),
                       ("gradient", "swirl_gradient"), ("advect", "swirl_advect"), ("view", "swirl_view"), ("earth", "lockearth")):
        there = plain((REPO / "quickshell" / "shaders" / f"{file}.frag").read_text(encoding="utf-8")) + plain((REPO / "quickshell" / "shaders" / "edge_dissolve.frag").read_text(encoding="utf-8"))
        carried = re.search(r"\n  %s: `(.*?)`" % name, live, flags=re.S)
        lines = [x for x in map(plain, carried.group(1).splitlines()) if len(x) > 12 and not x.startswith("uniform")] if carried else []
        odd = [x for x in lines if x not in there]
        own[name] = (len(lines), len(odd))
        strange += odd
    check(all(n >= 3 for n, _ in own.values()) and sum(n for n, _ in own.values()) > 350 and len(strange) <= 12 and "Stars and smoke run the system\\u2019s own shader code." in live and "Drawn here by the system’s own code, for the time on your clock." in text,
          "the stars, the smoke and the Earth on the front page are the system's own shader code, line for line", f"{own}; {strange[:20]}")
    check("David Hoskins" in live[:2200] and "Pavel Dobryakov" in live[:2200] and "Permission is hereby granted, free of charge" in live[:2200] and "WITHOUT WARRANTY OF ANY KIND" in live[:2800].upper(),
          "the script carries the credit and the licence of the two MIT parts in that code")
    falls = re.findall(r"shoot|meteor|comet|streak", js + live + static.split('<ul class="walls">')[0], flags=re.I)
    check("This one runs in your browser." in live and "Move your mouse through the bar." in live and "Draw a finger through the bar." in live and not falls
          and live.count('setAttribute("aria-hidden", "true")') >= 2 and "<canvas" not in static,
          "the moving desktop says that the browser draws it, and how to touch it; its canvases are the script's, and there is no shooting star (the Owner's word, board #872)", f"{falls}; {live.count('aria-hidden')}")
    clouds = (REPO / "quickshell" / "textures" / "NOTICE-earth.txt").read_text(encoding="utf-8")
    check("The clouds are a still; the lock screen fetches fresh ones." in text and all(x in text and x in clouds for x in ("Himawari", "GOES", "Global Imagery Browse Services (GIBS)")) and "NASA" in text and "Blue Marble" in text,
          "the front page names where its Earth and its clouds come from, as the system does")
    check(live.count('matchMedia("(prefers-reduced-motion: reduce)")') >= 2 and 'if (calm) { root.classList.add("calm"); return; }' in live and "function still()" in js and "still() || typeof window.IntersectionObserver" in js
          and live.count("new IntersectionObserver(") >= 4 and live.count('addEventListener("visibilitychange"') >= 2 and "webglcontextlost" in live,
          "when less motion is asked for, nothing of the desktop, the Earth or a clip runs: the pictures stand still; and what runs rests while it is out of sight")
    hidden = re.findall(r"<[a-z]+\b[^>]*\shidden(?:\s|>)[^>]*>?", static)
    # T-0271: a close-up that starts late showed another second than the window under it, two readings lay over each other.
    in_step = lambda t: ("if (!n.ok) { w = 0; }" in t and "Math.abs(apart(n)) < (n.ok ? .15 : .06)" in t and "vw.currentTime - n.v.currentTime" in t
                         and 0 <= t.find("if (!n.ok) { w = 0; }") < t.find("any = Math.max(any, w)"))
    check(in_step(live) and not in_step(live.replace("if (!n.ok) { w = 0; }", "")) and not in_step(live.replace("(n.ok ? .15 : .06)", "9")),
          "a close-up is seen only while it shows the same second as the window under it; until then the window stays")
    veiled = [x for x in re.findall(r"([^{}]+)\{[^{}]*(?<![-\w])opacity: 0(?![.\d])[^{}]*\}", re.search(r"<style>(.*?)</style>", front, flags=re.S).group(1)) if not re.search(r"\.(?:js|live|moves|far|alive|calm)\b|dialog|::|\.go\b|^\s*(?:from|to|[\d.]+%)\s*$", x)]
    veiled = [x for x in veiled if any(re.search(r'class="[^"]*\b%s\b' % c, static.split("<body", 1)[1]) for c in re.findall(r"\.([a-z][\w-]*)", x) or ["none"])]      # a class only the script gives is not on the page without it
    check(not hidden and not veiled and all(x in static for x in ('src="assets/shot-desktop.jpg"', 'src="live/horizon.webp"', 'src="live/earth.webp"')),
          "with scripts off nothing is lost: every picture stands on the page, the desktop and the Earth as stills", f"{hidden}; {[x.strip()[-80:] for x in veiled]}")
    unbalanced = [tag for tag in ("div", "figure", "figcaption", "section", "ul", "ol", "li", "p", "button", "video", "span", "canvas", "small", "b", "details", "summary", "a", "h2", "h3")
                  if len(re.findall(rf"<{tag}\b", static)) != len(re.findall(rf"</{tag}>", static))]
    check(not unbalanced, "the front page's tags are balanced", str(unbalanced))
    # where it leads
    dead = []
    for href in sorted(set(re.findall(r'href="([^"#][^"]*|#[^"]+)"', static))):
        if re.match(r"https?:|data:", href):
            continue
        path, _, at = href.partition("#")
        f = (DOCS / path) if path else FRONT
        f = f / "index.html" if f.is_dir() else f
        if not f.is_file() or (at and f'id="{at}"' not in f.read_text(encoding="utf-8")):
            dead.append(href)
    check(not dead, "every link inside the site leads to a page, and to a place on it that is there", str(dead))
    hosts = sorted(set(re.findall(r'href="https?://([^/"]+)', static)))
    host = [image["url"].split("/")[2]] if image else []
    check(set(hosts) <= {"github.com", "www.youtube.com", "joeythekidd.github.io", "distrowatch.com", *host} and set(host) <= set(hosts), "the front page's outside links go to the project, its channel, the DistroWatch waiting list and the place the image is kept", str(hosts))
    for name in ("docs/index.html", "docs/details/index.html", "README.md", "docs/control-hub/index.html", "docs/pocket/index.html", *(f"docs/craft/{f.name}" for f in sorted((DOCS / "craft").glob("*.html")))):
        named = [w for w in HELD_BACK if w in (REPO / name).read_text(encoding="utf-8")]
        check(not named, f"{name}: names no document or folder the public repository does not carry", str(named))
    also = [visible_text(x).strip() for x in re.findall(r"<p>(.*?)</p>", static, flags=re.S) if "control-hub/" in x or "pocket/" in x]
    check(also == ["Also from Nyxus: Control Hub and Pocket ."] or also == ["Also from Nyxus: Control Hub and Pocket."], "Control Hub and Pocket have one small line at the foot, and no more", str(also))
    # what it says
    pages, apps = catalog_pages()[0], shipped_apps()
    settings = REPO / "quickshell" / "SetPageWidgets.qml"
    titles = re.findall(r'\{ slug: "[a-z]+", title: qsTr\("([^"]+)"\)', settings.read_text(encoding="utf-8"))
    styles = re.findall(r'\{ value: "\w+", label: qsTr\("(\w+)"\)', (REPO / "quickshell" / "WidgetStylePick.qml").read_text(encoding="utf-8"))
    widgets = re.search(r"(\w+) desktop widgets\. (\w+) styles\.", text)
    check(f"{pages} Settings pages" in text and f"{len(apps)} apps" in text and bool(widgets) and NUMBERS.get(widgets.group(1).lower()) == len(titles) and NUMBERS.get(widgets.group(2).lower()) == len(styles)
          and re.findall(r'shot-widgets-(\w+)\.jpg', static) == [x.lower() for x in styles],
          f"the front page counts the Settings pages ({pages}), the apps ({len(apps)}), the widgets ({len(titles)}) and their styles as the tree does", f"{widgets and widgets[0]}; {styles}")
    named = set(re.findall(r"<figcaption><strong>([^<.]+)\.</strong>", re.search(r'<section id="apps">(.*?)</section>', static, flags=re.S).group(1))) - {"Start", "Edit"}
    check(len(named) >= 8 and named <= apps, "every app the front page shows by name is one of the desktop's own", str(sorted(named - apps)))
    total = sum(count_lines(published(tracked_files()), (e,)) for e in (".qml", ".py", ".sh", ".frag", ".vert", ".js", ".cpp", ".h"))
    big = re.search(r"(\d+)k\+ ?lines, with tests and comments", text)
    check(bool(big) and 0.8 * total <= int(big.group(1)) * 1000 <= total, f"the front page's lines of code ({big.group(1) if big else '?'}k+) are no more than the published files hold ({total:,})")
    check("early software" in text.lower() and "Installing with Erase disk wipes the whole disk you pick. Back up your files first." in text and "If it has Windows, save its BitLocker recovery key. Then turn Secure Boot off." in text,
          "the front page says that it is early software, that installing erases the disk, that Secure Boot must be off, and what to save before that")
    need = (REPO / "iso-builder" / "profile" / "airootfs" / "etc" / "calamares" / "modules" / "welcome.conf").read_text(encoding="utf-8")
    disk, ram = (float(re.search(rf"^\s*{k}:\s*([\d.]+)", need, flags=re.M).group(1)) for k in ("requiredStorage", "requiredRam"))
    says = re.search(r"A PC with UEFI, (\d+) GB of memory, (\d+) GB of disk", text)
    check(bool(says) and int(says.group(1)) >= ram and int(says.group(2)) >= disk, f"what the front page says a PC needs is no less than the installer asks for ({ram:g} GB of memory, {disk:g} GB of disk)")
    check("closed demo session" in text and "invented" in text and 'href="details/#pictures"' in static and 'href="details/#film"' in static, "the front page says that the pictures show a demo session, and leads to how they were made")
    check(f"Made by {AUTHOR}, with the help of AI." in text and f"Copyright © 2026 {AUTHOR}." in text and "Code, and the artwork released with 2.0: GPL-3.0-or-later. Artwork new in 2.1, names and logos: all rights reserved." in text
          and not re.findall(r"joseph(?! Anthony\b).{0,24}", front, flags=re.I) and not re.search(r"\b(?:gemini|codex|copilot|chatgpt|grok|antigravity|opus|sonnet)\b", front, flags=re.I),
          "the front page carries the credit and the licence, in their one form")
    check("0 telemetry" in text and "It turns behind the lock screen, with the sunlight and the city lights where they are right now." in text and "NASA Blue Marble" in (REPO / "quickshell" / "shaders" / "lockearth.frag").read_text(encoding="utf-8")
          and "A real fluid, solved on your graphics card" in text and "22" in (REPO / "quickshell" / "Swirl.qml").read_text(encoding="utf-8"), "its few sentences on the lock screen, the bar and telemetry are true of the tree")
    return shown

def main() -> int:
    front = FRONT.read_text(encoding="utf-8")
    page = PAGE.read_text(encoding="utf-8").replace('"../', '"')      # as seen from docs/, where the pictures are
    readme = README.read_text(encoding="utf-8")
    text = visible_text(page)

    # ── 1. the old branding, and claims about things that left the product ─────────────────────────────────────────
    for label, body in (("docs/index.html", front), ("docs/details/index.html", page), ("README.md", readme)):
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

    # ── 2. the archive: every old picture is still here, byte for byte. Where the archive is: it is not public. ──
    links_there = [n for n, body in (("docs/index.html", front), ("docs/details/index.html", page), ("README.md", readme)) if "show-page-2026-09" in body]
    check(not links_there, "no page leads to the September archive, which the public repository does not carry", str(links_there))
    if ARCHIVE.is_dir():
        archive_checks()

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
        f = DOCS / src.group(1)
        wall = re.fullmatch(r"assets/craft-wall-[a-z0-9-]+\.jpg", src.group(1))   # T-0271: the twelve wallpapers, the small pictures the sky page has
        if not (wall or re.fullmatch(r"assets/shot-[a-z-]+\.(jpg|png)", src.group(1))) or not f.is_file():
            bad.append(f"{src.group(1)}: not a picture in docs/assets/")
            continue
        size = image_size(f)
        if size != (int(w.group(1)), int(h.group(1))):
            bad.append(f"{src.group(1)}: the page says {w.group(1)}x{h.group(1)}, the file is {size}")
        if len(alt.group(1).split()) < 6:
            bad.append(f"{src.group(1)}: the alt text does not describe the picture")
        if size and (size[0] < (960 if wall else 720 if "shot-widgets-" in src.group(1) else 1000) or f.stat().st_size < 8000):
            bad.append(f"{src.group(1)}: too small to be a real screenshot ({size}, {f.stat().st_size} bytes)")
    check(not bad, "every picture on the page is a real file in docs/assets/ with a true size and a described alt text", "\n     ".join(bad))
    walls = sorted(Path(x).stem for x in shown if "craft-wall-" in x)
    check(walls == sorted(q.stem for q in (REPO / "docs" / "assets").glob("craft-wall-*.jpg")) and len(walls) == 12,
          "the twelve wallpapers of 2.0 are shown, each with its name (T-0271)", str(walls))
    videos = re.findall(r"<video\b[^>]*>", page, flags=re.S)
    films = [t for t in videos if 'class="film-v"' in t]
    clips = [t for t in videos if t not in films]
    clip_bad = []
    for tag in clips:
        src = re.search(r'\bsrc="([^"]+)"', tag)
        if not src or not re.fullmatch(r"assets/clip-[a-z-]+\.mp4", src.group(1)) or not (DOCS / src.group(1)).is_file():
            clip_bad.append(f"{tag[:70]}: not a clip in docs/assets/")
            continue
        shown.add(src.group(1))
        f = DOCS / src.group(1)
        if f.stat().st_size > 1024 * 1024 or f.read_bytes()[4:8] != b"ftyp":
            clip_bad.append(f"{src.group(1)}: not a small MP4 ({f.stat().st_size} bytes)")
        for word in ("loop", "muted", "playsinline", "aria-label=", 'width="', 'height="'):
            if word not in tag:
                clip_bad.append(f"{src.group(1)}: the tag lacks {word}")
        # T-0174: a clip either starts by itself, or (the clips of 2.0) is fetched late and played by the page's script while it is seen
        if not (("autoplay" in tag and 'preload="metadata"' in tag) or ("data-late" in tag and 'preload="none"' in tag and "autoplay" not in tag)):
            clip_bad.append(f"{src.group(1)}: it neither starts by itself nor waits for the script (data-late, preload none)")
        if re.search(r"\bcontrols\b|<audio\b", tag):
            clip_bad.append(f"{src.group(1)}: it must stay a silent strip")
    clip_names = sorted(Path(x).stem for x in shown if x.startswith("assets/clip-"))
    check(clip_names == ["clip-bar-music", "clip-bar-pointer", "clip-bar-swirl", "clip-earth", "clip-photo-editor", "clip-settings-walk",
                         "clip-sky", "clip-start-search"] and len(clips) == 8 and not clip_bad,
          "the eight short clips (the bar with music, the bar and a pointer, the bar's paint, the boot theme, the sky, and for 2.0 Settings, "
          "Start's search and the photo editor) are small silent "
          "looping MP4s in docs/assets/, each described for people who cannot see it", "\n     ".join(clip_bad) or f"{clip_names}, {len(clips)} tags")
    posters = {Path(m.group(1)).stem: m.group(2) for m in (re.search(r'\bsrc="([^"]+)" poster="assets/([a-z-]+\.jpg)"', t) for t in clips) if m}
    check(posters == {"clip-earth": "shot-boot.jpg", "clip-sky": "shot-first-desktop.jpg", "clip-bar-pointer": "shot-bar-swirl.jpg",
                      "clip-bar-music": "shot-bar-music.jpg", "clip-bar-swirl": "shot-bar-swirl.jpg", "clip-settings-walk": "shot-settings-walk.jpg",
                      "clip-start-search": "shot-start.jpg", "clip-photo-editor": "shot-photo-editor.jpg"}
          and all((DOCS / "assets" / still).is_file() for still in posters.values()),
          "until a clip has loaded, its place shows a still of the same thing (T-0063)", str(posters))
    shown.update(f"assets/{still}" for still in posters.values())
    late = [t for t in clips if "data-late" in t]
    check(len(late) == 3 and 'document.querySelectorAll("video[data-late]")' in page and "if (!late.length || still()" in page and "e.target.pause()" in page,
          "the three clips of 2.0 are fetched late: the page's script plays one only while it is seen, and never for people who asked for less motion (T-0174)",
          f"{len(late)} late clips")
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
    # T-0215 (the owner, 2026-12-24: the swirls looked like silk): the thin bright wine thread is gone; the wine is now the
    # smoke's own soft, matte body (Theme sbThreadWine*, tests/test_bar_swirl_t0057.py). The page and README were renewed to
    # match in T-0217, so this check now reads the matte sentence; the dye and its ramp (sbMonoPlum, sbPaintGain) are the same.
    check('fogBedColor: Theme.mxBleed ? "#0E0C11"' in seam and "Theme.sbMonoPlum(PaintMood.ramp)" in seam and "Theme.sbPaintGain" in seam
          and bool(gain) and float(gain.group(1)) >= 1 and bool(plum_amt) and 0 < float(plum_amt.group(1)) <= 1
          and "soft, matte smoke in dark wine, over obsidian black" in text and "Liquid colour" not in text
          and "grey smoke" not in text.lower() and "thin thread of dark wine" not in text
          and "almost black, so it is faint" not in text,
          "the bar's paint is what the page says: soft, matte smoke in black and dark wine over obsidian black "
          "(T-0215: the thin bright threads are gone), and the page no longer calls it faint, grey or liquid colour",
          f"sbPaintGain {gain.group(1) if gain else None}, sbPlumAmt {plum_amt.group(1) if plum_amt else None}")
    check((REPO / "tests" / "test_bar_swirl_t0057.py").is_file() and "Bus.paint(" in (REPO / "quickshell" / "Bar.qml").read_text(encoding="utf-8")
          and "stirs where the pointer passes" in text and "the smoke trails after it" in text,
          "the pointer stirs the bar's paint (Bar.qml hands the pointer to the paint, and T-0057's own test is in the tree), as the page says")
    swirl_tab = re.search(r'<figure class="gap-top" data-tab="Living paint">(.*?)</figure>', page, flags=re.S)
    check(bool(swirl_tab) and 'src="assets/shot-bar-swirl.jpg"' in swirl_tab.group(1) and 'src="assets/clip-bar-swirl.mp4"' in swirl_tab.group(1)
          and "<strong>Living paint.</strong>" in swirl_tab.group(1) and "without sound" in swirl_tab.group(1),
          "the Living paint tab shows a still of the paint and the clip of it, so the tab is still there when clips are left out")
    swirl_len = clip_seconds(DOCS / "assets" / "clip-bar-swirl.mp4")
    # The page gives the clip's length in words; hold it to the file. (Stage 1, N4, board #882: in its last second the tiles
    # fade out and back with the pointer on the bar. Head, #883: the clip stays as recorded. See PRP-0111.)
    check(7.5 <= swirl_len <= 8.5 and 'aria-label="Eight seconds of the bar with no music' in (swirl_tab.group(1) if swirl_tab else "")
          and "is eight seconds of it, without sound" in visible_text(swirl_tab.group(1) if swirl_tab else ""),
          "the paint clip is eight seconds long, as the page says", f"{swirl_len:.2f} s")
    # T-0221: 2.0 ships with the icons always in view, and the clips show that bar; the quiet one is still there to be chosen, and the page says how
    bar_src, camera = ((REPO / f).read_text(encoding="utf-8") for f in ("quickshell/Bar.qml", "docs/dev/take-pictures.py"))
    check('stringValue("bar_quiet", "always")' in bar_src and 'bar.quietMode === "quiet"' in bar_src and '"bar_quiet"' not in camera
          and "The apps and the icons are always in view." in text and "one line in the settings file: bar_quiet set to quiet" in text
          and "as it did in 1.0" not in text and "moved by a small program" in text,
          "the pointer clip shows the bar 2.0 comes with, the page says how to have the quiet one, and the footer says the pointer is the session's own")
    # the craft-* pictures belong to docs/craft/ (T-0113): tests/test_show_page_craft.py holds each one to its page, its size and its bytes
    # T-0271: the films. The one of the desktop is on the front page; the board's and the phone's stand on their own pages.
    film_bad, film_names = [], []
    for name in ("control-hub", "pocket"):
        own_page = (DOCS / name / "index.html").read_text(encoding="utf-8").replace('"../', '"')
        bad, names = film_checks(own_page, [v for v in re.findall(r"<video\b[^>]*>", own_page) if 'class="film-v"' in v])
        film_bad += bad + ([] if names == [f"film-{name}"] and "Real program, demo project" in own_page else [f"{name}: {names}, or it does not say that the project in it is invented"])
        film_names += names
    shown.update(f"assets/{n}{e}" for n in film_names for e in (".mp4", ".jpg"))
    check(not films and len(film_names) == 2 and not film_bad,
          "the films of the board and of the phone stand on their own pages, described, with their true length, and they load and play only when asked",
          "\n     ".join(film_bad) or str(film_names))
    hub = visible_text(re.search(r'<section id="hub">(.*?)</section>', page, flags=re.S)[1])
    check(len(hub.split()) < 60 and 'href="control-hub/"' in page and 'href="pocket/"' in page and not re.search(r"\bagents?\b", text), "Every detail tells of Control Hub and Pocket in two sentences, with their links", hub)
    check("The computer in it.</b> A closed demo session" in page and "The Earth is a time-lapse of about eleven hours" in page
          and "three recordings joined into one picture" in page and 'id="film"' in page
          and 'id="real-idle"' in page and "12th Gen Intel Core i7-12700H" in text,
          "what is real in the film and what is not stands here, alongside the real-hardware clip note, where the front page leads to")
    front_shown = front_page(front, readme, IMAGE)
    # T-0174: two files are not screenshots. The share picture is named in the page's head; the README's moving picture is in docs/readme/.
    SIDE = ("social-cover.png",)
    spare = sorted(p.name for p in (REPO / "docs" / "assets").glob("*") if f"assets/{p.name}" not in shown | front_shown and not p.name.startswith("craft-") and p.name not in SIDE)
    check(not spare, "docs/assets/ holds nothing but what the page, its craft pages and the README show", str(spare))
    cover = (REPO / "docs" / "assets" / "social-cover.png").read_bytes()
    check(image_size(REPO / "docs" / "assets" / "social-cover.png") == (1280, 640) and not any(c in cover for c in (b"tEXt", b"iTXt", b"zTXt", b"eXIf", b"tIME"))
          and not [w for w in private_words() if w in cover] and len(cover) < 1024 * 1024,
          "the share picture is a 1280 by 640 PNG under 1 MB with no text, date or camera record in it, and no account, machine or home path in its bytes")
    moving = (REPO / "docs" / "readme" / "moving-settings.webp").read_bytes()
    check(moving[:4] == b"RIFF" and moving[8:12] == b"WEBP" and b"ANIM" in moving[:64] and not any(c in moving for c in (b"EXIF", b"XMP "))
          and not [w for w in private_words() if w in moving] and len(moving) < 5 * 1024 * 1024,
          "the README's moving picture is an animated WebP under 5 MB with no camera or text record in it, and no account, machine or home path in its bytes",
          f"{len(moving)} bytes")
    # one by one: every file, whether a picture or a clip
    shapes = {(1920, 1200): "a whole screen", (1280, 800): "an app window or the middle of the screen", (1920, 92): "the bar",
              (1920, 1080): "a still of a film", (1600, 1000): "an app window or the middle of the screen", (2560, 1440): "a whole 4K screen",
              (2400, 1376): "a wide app window, large", (2400, 1500): "Media's window, large"}
    # T-0271: a column of widgets ends with a card, and a close-up is as large as its place in the window says: twice that
    near = {(2 * int(w), 2 * int(h)) for w, h in re.findall(r'data-at="\d+ \d+ (\d+) (\d+)"', front)}
    words = private_words()
    for f in [*sorted((REPO / "docs" / "assets").glob("*")), *sorted((DOCS / "live").glob("*"))]:
        if f.name.startswith("craft-") or f.name in SIDE:
            continue
        data = f.read_bytes()
        hit = [w.decode() for w in words if w in data]
        if f.suffix == ".webp":         # live/: the pieces of the moving desktop and the Earth
            check(data[:4] == b"RIFF" and data[8:12] == b"WEBP" and image_size(f) is not None and not hit and not any(c in data for c in (b"EXIF", b"XMP ", b"ICCP")) and len(data) < 320 * 1024,
                  f"live/{f.name}: a WebP under 320 kB {image_size(f)}, no metadata, no account, machine or home path in its bytes", str(hit))
            continue
        if f.suffix == ".mp4":
            tags = [t.decode("latin-1") for t in (b"\xa9nam", b"\xa9ART", b"\xa9cmt", b"\xa9day", b"\xa9alb", b"desc", b"loci") if t in data]
            film = f.name.startswith("film-")
            check(not hit and not tags and (b"soun" in data) == film,
                  f"{f.name}: no title, author, date or comment tag, {'its own' if film else 'no'} sound track, and no account, machine or home path in its bytes", str(hit + tags))
            continue
        size = image_size(f)
        extras = jpeg_extras(f) if data[:2] == b"\xff\xd8" else ["not a JPEG"]
        kind = shapes.get(size) or ("a close-up" if size in near else "a column of widgets" if f.name.startswith("shot-widgets-") and size and size[0] == 726 and size[1] <= 2080 else None)
        check(kind is not None and not extras and not hit,
              f"{f.name}: {kind or 'NOT a size a screenshot here has'} ({size}), no metadata, no account, machine or home path in its bytes",
              f"size {size}; extra {extras}; private words {hit}")
    want = {"shot-first-desktop", "shot-desktop", "shot-boot", "shot-login", "shot-lock", "shot-curtain", "shot-welcome",
            "shot-welcome-wallpaper", "shot-welcome-privacy", "shot-tour", "shot-settings-appearance", "shot-settings-wallpaper",
            "shot-settings-widgets", "shot-settings-privacy", "shot-bar", "shot-bar-music", "shot-start", "shot-files",
            "shot-notes", "shot-help", "shot-clock", "shot-calculator", "shot-flyout", "shot-bar-swirl",
            # T-0174, version 2.0: seven more apps and four pages of Settings with a centerpiece
            "shot-media", "shot-media-now", "shot-photos", "shot-photo-editor", "shot-calendar", "shot-editor", "shot-reader", "shot-archive",
            "shot-settings-printers", "shot-settings-storage", "shot-settings-usb", "shot-settings-notifications",
            # T-0221: the apps with the wine line that had no picture yet
            "shot-weather", "shot-system-monitor", "shot-store", "shot-mail",
            # T-0271: Hardware, and the three styles of the widgets
            "shot-hardware", "shot-widgets-classic", "shot-widgets-open", "shot-widgets-board",
            # and from close by: System Monitor's graphs, Hardware's threads and its battery, with the page behind each; the first of the five pages of Settings
            "shot-monitor-load", "shot-monitor-rest", "shot-monitor-heat", "shot-hardware-cpu", "shot-hardware-cores", "shot-hardware-power-page", "shot-hardware-power", "shot-settings-walk",
            # the Owner, 12-29: what is behind the glass, the sky, the Earth, the Moon and the player, on the front page
            "shot-science-glass", "shot-science-stars", "shot-science-earth", "shot-science-moon", "shot-science-media"}
    have = {Path(x).stem for x in shown | front_shown if x.startswith("assets/shot-") and "shot-close-" not in x}
    check(have == want, "the two pages show each of the twenty-three pictures the Owner's list calls for (the look, the sky, the bar, "
          "Settings, sign-in and lock, the apps, the boot art), the still of the bar's paint (T-0058), the eleven of version 2.0 (T-0174), four more apps (T-0221), Hardware, the three styles of the widgets and Media while it plays (T-0271)", f"missing {sorted(want - have)}; extra {sorted(have - want)}")
    og = re.search(r'property="og:image" content="https://nyxussuxyn\.com/([^"]+)"', page)
    check(bool(og) and og.group(1) == "assets/social-cover.png" and (DOCS / og.group(1)).is_file()
          and 'property="og:image:width" content="1280"' in page and 'property="og:image:height" content="640"' in page,
          "the share picture (og:image) is the cover in docs/assets/, with the size the page gives for it")
    md_imgs = re.findall(r"!\[[^\]]*\]\(([^)\s]+)\)", readme)
    md_bad = [m for m in md_imgs if not (REPO / m).is_file()]
    md_shots = [m for m in md_imgs if m.startswith("docs/assets/shot-")]
    check(len(md_shots) >= 7 and not md_bad and [m for m in md_imgs if m not in md_shots] == ["docs/assets/film-photo-edit.jpg", "docs/readme/moving-settings.webp", "docs/assets/film-nyxus-2.jpg",
                                                                                                             "docs/assets/film-control-hub.jpg", "docs/assets/film-pocket.jpg"]
          and all(f"assets/{Path(m).name}" in shown | front_shown for m in md_shots),
          "README.md shows the wide picture, six more of the show pages' own, one moving picture and a still of each film", str(md_bad or md_imgs))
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
          and "With scripts turned off, every picture is still on the page" in text, "the footer says what the script is and does")
    check("<canvas" not in page and not re.search(r"shoot|meteor|comet|streak", js, flags=re.I), "nothing on this page is drawn by its script: every picture is a picture")
    # T-0221: "The desktop, taken apart": fifteen pieces (the Owner, 12-29: the blacks and the wine, one look, the music player), each held to the source it names.
    parts = re.search(r'<section id="parts">(.*?)</section>', page, flags=re.S)
    said = visible_text(parts.group(1)) if parts else ""
    names = re.findall(r'<article class="part"><h3>([^<]+)</h3>', parts.group(1) if parts else "")
    qs = REPO / "quickshell"
    lines = {n: len((qs / f"{n}.qml").read_text(encoding="utf-8").splitlines()) for n in ("CalendarApp", "Notes", "Weather")}
    src = {n: (qs / n).read_text(encoding="utf-8") for n in ("shaders/headliner.frag", "shaders/mbglass.frag", "shaders/lockearth.frag", "shaders/weather_atmos.frag",
                                                             "BarSpectrum.qml")}
    check(len(names) == 15 and len(set(names)) == 15, "the desktop is taken apart into fifteen pieces", str(names))
    check("NO BLOOM, NO DIFFRACTION SPIKES" in src["shaders/headliner.frag"] and "no glow and no blur" in said
          and "Beer-Lambert" in src["shaders/mbglass.frag"] and "STATIC" in src["shaders/mbglass.frag"] and "It stands still" in said,
          "what the page says of the sky and the glass is what their shaders say of themselves")
    check("2 \u00d7 384 bytes" in src["BarSpectrum.qml"].replace("x 384", "\u00d7 384") and "THREE ROUNDS" in src["BarSpectrum.qml"] and "384 levels of sound" in said and "third version" in said,
          "the music: 384 levels and their peaks, in its third version")
    check("N = 90" in (boot_src := (REPO / "boot" / "render-earth-v6.py").read_text(encoding="utf-8")) and "login-still.png" in boot_src and "line for line" in boot_src
          and "One still picture, turned into ninety frames" in said, "the start-up planet: one still picture, ninety frames, the sky's own stars")
    check("NASA Blue Marble" in src["shaders/lockearth.frag"] and "ICE IS NOT WEATHER" in src["shaders/lockearth.frag"] and "radar" in src["shaders/lockearth.frag"]
          and "The ground and the city lights are NASA's" in said, "the Earth on the lock screen wears what the page says it wears")
    check("Eight regimes" in src["shaders/weather_atmos.frag"] and "eight kinds of weather" in said, "Weather's shader holds eight kinds of weather")
    check(min(lines.values()) > 3000 and "each over 3,000 lines" in said, "Calendar, Notes and Weather are each over 3,000 lines", str(lines))
    named = re.findall(r"<code>([^<*]+)</code>", " ".join(re.findall(r'<p class="in">(.*?)</p>', parts.group(1) if parts else "", flags=re.S)))
    gone = [n for n in named if n != "swirl_" and not (REPO / n).exists() and not (qs / n).exists()]
    check(len(named) >= 18 and not gone, "every file the twelve pieces name is in the tree", str(gone))
    # with scripts off: nothing but the accent switch and the second showing of four Settings pictures is hidden
    static = re.sub(r"<script\b.*?</script>", "", page, flags=re.S)
    hidden_tags = re.findall(r"<[a-z]+\b[^>]*\shidden(?:\s|>)[^>]*>?", static)
    viewer = re.search(r'<div class="tabs gap-top" data-tabs="Four Settings pages" hidden>(.*?)\n    </div>', static, flags=re.S)
    twice = re.findall(r'<img src="([^"]+)"', viewer.group(1)) if viewer else []
    outside = static.replace(viewer.group(0), "") if viewer else static
    check(len(hidden_tags) == 2 and viewer is not None and len(twice) == 4 and all(f'<img src="{x}"' in outside for x in twice),
          "with scripts off nothing is lost: only the accent switch and a second showing of four Settings pictures wait for the script",
          f"{len(hidden_tags)} hidden; shown twice {twice}")
    unbalanced = [tag for tag in ("div", "figure", "figcaption", "section", "ul", "ol", "li", "p", "button", "video", "span", "canvas", "small", "b")
                  if len(re.findall(rf"<{tag}\b", static)) != len(re.findall(rf"</{tag}>", static))]
    check(not unbalanced, "the page's tags are balanced (a box of tabs was not left half open)", str(unbalanced))
    boxes = re.findall(r'data-tabs="([^"]+)"', static)
    labels = re.findall(r'data-tab="([^"]+)"', static)
    check(boxes == ["The bar, four ways", "Three pages with a centerpiece", "Four Settings pages", "Start, the apps and the side panel"]
          and labels == ["The whole bar", "The pointer arrives", "At rest, with music", "Living paint", "Storage", "USB", "Notifications",
                         "Appearance", "Wallpaper", "Desktop widgets", "Privacy",
                         "Start", "Weather", "System Monitor", "Hardware", "Store", "Mail", "Files", "Notes", "Help", "Clock", "Calculator", "Media", "Photos", "Editing a picture", "Calendar", "Text Editor",
                         "Reader", "Archive", "Side panel"],
          "the four boxes of tabs hold the pictures their buttons name", f"{boxes}; {labels}")
    # T-0209: the accent switch offers what the desktop offers, white and wine (a paler wine here, so words in it can be read), and starts on the desktop's default
    theme = (REPO / "quickshell" / "Theme.qml").read_text(encoding="utf-8")
    tones = re.search(r'lmLive:\s+lmTone === "wine" \? wineGraph : mbW', theme)
    white = re.search(r'readonly property color mbW:\s+"(#[0-9A-Fa-f]{6})"', theme)
    offered = re.findall(r'<button type="button" data-accent="([a-z]+)" aria-pressed="(true|false)"[^>]*><i style="--sw:(#[0-9A-Fa-f]{6})"></i><b>([A-Za-z]+)</b></button>', static)
    want_acc = [("white", "true", white.group(1).lower() if white else "?", "White")] + (
        [("wine", "false", "#CF9BB0", "Wine")] if tones else [])
    css_ok = bool(tones) and all(f':root[data-accent="{n}"]' in page and f"--accent: {h};" in page for n, h in (("wine", "#CF9BB0"),)) and page.count(":root[data-accent=") == 1
    check([(a, b, c.lower() if a == "white" else c, d) for a, b, c, d in offered] == want_acc and css_ok
          and 'defaultValue: "white"' in (REPO / "quickshell" / "SetPageAppearance.qml").read_text(encoding="utf-8")
          and "--accent: #ffffff;" in page and "The pictures stay as they were shot" in text,
          "the accent switch offers white and a pale wine, as the desktop offers white and wine, starts on white like the desktop, "
          "and the page says it does not change the pictures", f"offered {offered}; Theme.qml {bool(tones)}")
    loads = re.findall(r'<(?:img|link|source|video|audio|iframe|script)\b[^>]*\b(?:src|href|poster)="(https?:)?//[^"]*"', page, flags=re.I)
    css_net = re.findall(r"url\(\s*['\"]?(?:https?:)?//", page) + re.findall(r"@import", page)
    check(not loads and not css_net, "the page loads no picture, font, style or frame from the network")
    icons = re.findall(r"""<link rel="icon"[^>]*href='([^']*)'""", page)
    icon = icons[0] if len(icons) == 1 else ""
    check(icon.startswith("data:image/svg+xml,%3Csvg ") and icon.endswith("%3C/svg%3E") and "<" not in icon and "#" not in icon,
          "the browser tab has an icon, drawn in the page itself (T-0063)", str(icons)[:200])
    links_box = re.search(r'<nav\b.*?<div class="links">(.*?)</div>\s*<div class="accent"', page, flags=re.S)
    check(bool(links_box) and len(re.findall(r'<a href="#', links_box.group(1))) == 13 and 'href="built/"' in links_box.group(1) and 'href="#film"' in links_box.group(1) and 'href="#parts"' in links_box.group(1) and 'href="#new"' in links_box.group(1) and re.search(r"nav \.links \{[^}]*overflow-x: auto[^}]*mask-image", page) is not None
          and re.search(r"\n    \.accent \{[^}]*\bsticky\b", page) is None,
          "on a narrow screen the section links scroll in a box beside the accent switch, not under it, and fade at its edge (T-0063)")
    hosts = sorted(set(re.findall(r'href="https?://([^/"]+)', page)))
    check(hosts == sorted({"github.com", "www.youtube.com", "youtu.be"}),
          "its only outside links go to the project's GitHub page and plain YouTube video links (the image itself is on the front page)", str(hosts))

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
    on_page = re.findall(r"<li><b>([^<.]+)\.</b>", re.search(r"<h3>The seven widgets</h3>(.*?)</ul>", page, flags=re.S).group(1))
    check(len(widget_titles) == 7 and on_page == widget_titles,
          "the seven widgets on the page are the seven in Settings, by the same names", f"page {on_page} / Settings {widget_titles}")
    check('qsTr("Fade away when idle")' in widgets_page and '"widgets_auto_fade"' in widgets_page and "fades out of sight" in text,
          "the fading widget column the page describes is in the product (T-0032)")
    styles = re.findall(r'\{ value: "\w+", label: qsTr\("(\w+)"\)', (REPO / "quickshell" / "WidgetStylePick.qml").read_text(encoding="utf-8"))
    check(len(styles) == 3 and "Three styles draw the same seven: %s, %s and %s." % tuple(styles) in text, "the three widget styles the page names are the ones Settings offers", str(styles))
    check('nowplaying", title: qsTr("Now Playing")' in widgets_page and re.search(r'slug: "nowplaying"[^}]*on: false', widgets_page) is not None
          and "Off until you turn it on" in text, "Now Playing is off by default, as the page says")
    appearance = (REPO / "quickshell" / "SetPageAppearance.qml").read_text(encoding="utf-8")
    check('title: qsTr("Black from the glass")' in appearance and "Black from the glass" in text,
          "the look's name on the page is the name Settings gives it")
    accents = re.search(r'title: qsTr\("Accent"\).*?options: \[(.*?)\]', appearance, flags=re.S)
    check(bool(accents) and re.findall(r'value: "(\w+)"', accents.group(1)) == ["white", "wine"] and "Plain white, or a dark wine." in text,
          "there are two accents to pick from, as the page says")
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
    check(fp == RELEASE["signing_key"] and fp in front and fp in readme and fp in notes.replace(" ", ""), "the signing-key fingerprint is the same on the page, in the README and in the release notes")
    get = re.search(r'<section id="get">(.*?)</section>', front, flags=re.S)
    get_html = get.group(1) if get else ""
    want_links = [f"{IMAGE['url']}/{IMAGE['name']}{s}" for s in ("", ".b2", ".buildinfo", ".sha256", ".sig")] if IMAGE else []
    for label, body, found in (("docs/index.html", front, re.findall(r'href="(https://[^"]+\.iso(?:\.[a-z0-9]+)?)"', get_html)),
                               ("README.md", readme, re.findall(r"\]\((https://[^)]+\.iso(?:\.[a-z0-9]+)?)\)", readme))):
        plain = re.sub(r"\s+", " ", visible_text(body) if body is front else body)
        check(sorted(found) == want_links, f"{label}: links the signed image and its four side files, each once (none while there is no image yet)", str(sorted(found)))
        check(bool(IMAGE) != (f"The image of version {RELEASE['version']} is not published yet." in plain), f"{label}: says whether version {RELEASE['version']} can be downloaded")
        check(all(s in body for s in ("gpg --import", "gpg --verify", "sha256sum -c", "nyxus-signing.asc", "second source", "Install Nyxus Suxyn",
                                      *(("bin/nyxus-iso-verify", "Encrypt system", "SECURE-BOOT.md") if body is readme else ()))), f"{label}: how to check the image, start from it and install")
        check("UPGRADING.md" in body and "assword" in plain,
              f"{label}: people who have 1.0 are led to the way to 2.0, and told about their passwords")
    steps_get = re.findall(r"<li><h3>([^<]+)</h3>", (re.search(r'<ol class="steps">(.*?)</ol>', get_html, flags=re.S) or ["", ""])[1])
    check(len(steps_get) == 3 and len(re.findall(r"^### [123]\. ", readme, flags=re.M)) == 3,
          "the way to the desktop is three numbered steps, on the front page and in the README", str(steps_get))
    launcher = (REPO / "iso-builder" / "profile" / "airootfs" / "etc" / "skel" / "Desktop" / "install-nyxus.desktop").read_text(encoding="utf-8")
    check("Name=Install Nyxus Suxyn" in launcher and (REPO / "bin" / "nyxus-iso-verify").is_file() and (REPO / "packaging" / "keys" / "nyxus-signing.asc").is_file(),
          "the installer's icon, the checking tool and the key file have the names the steps use")
    check("https://nyxussuxyn.com/" in readme and "[NyxusSuxyn.com](" in readme, "the README leads to the show page on the web, at its own address")
    left = [str(p.relative_to(REPO)) for p in [REPO / "README.md", REPO / "docs" / "ISO.md", REPO / "docs" / "release.json", REPO / "docs" / "get.sh", *sorted(DOCS.glob("*.html")), *sorted(DOCS.glob("*/*.html"))]
            if "github.io/Nyxus-Suxyn" in p.read_text(encoding="utf-8") or ".r2.dev" in p.read_text(encoding="utf-8")]
    check((DOCS / "CNAME").read_text(encoding="utf-8") == "nyxussuxyn.com\n" and not left, "the web site and the download go by the project's own address" + (": the old one is still in " + ", ".join(left) if left else ""))
    # ── 6. power on, the first sign-in, and what the pictures are ──────────────────────────────────────────────────
    boot = REPO / "boot" / "plymouth" / "nyxus-earth"
    script = (boot / "nyxus-earth.script").read_text(encoding="utf-8")
    check((DOCS / "assets" / "shot-boot.jpg").read_bytes() == (boot / "grub-splash.jpg").read_bytes()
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
          and "The boot animation. The image carries it" in re.sub(r"\s+([.,])", r"\1", text) and "does not carry it yet" not in text + flat,
          "the image build stages the boot animation, and the page says the image carries it (audit row D1-003)",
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
    check('SettingsStore.stringValue("bar_quiet", "always")' in bar and "The apps and the icons stay in view, with music and without" in text
          and "At rest the bar keeps only the clock in view" not in text,
          "the bar shows its icons at rest by default, as the page says (T-0211)")
    curtain = (REPO / "quickshell" / "LoginCurtain.qml").read_text(encoding="utf-8")
    cap_ms = re.search(r"readonly property int loginCurtainCapMs: (\d+)", (REPO / "quickshell" / "Theme.qml").read_text(encoding="utf-8"))
    check("cap" in curtain and bool(cap_ms) and int(cap_ms.group(1)) <= 10000 and "covers the screen for a few seconds" in text,
          "the sign-in curtain lifts within a few seconds, as the page says", str(cap_ms.group(1) if cap_ms else None))
    about = re.search(r'<p id="pictures">(.*?)</p>', page, flags=re.S)
    said_how = visible_text(about.group(1)) if about else ""
    # T-0174: the pictures of 2.0 come from docs/dev/take-pictures.py, a session with the real compositor and a sound server of its own
    need = ("closed demo session", "one owner", "five past ten", "test tune", "stand-ins", "the real compositor", "middle of the screen", "retouched",
            "sound server of the session's own", "a link made for the session", "made-up figures", "bottom strip", "docs/dev/take-pictures.py", "Measured for real",
            "the system's wallpapers")
    check(bool(about) and all(n in said_how for n in need) and 'href="#pictures"' in page,
          "the page says plainly how its pictures were made (a demo session, a test tune, stand-in devices, which pictures are older)",
          str([n for n in need if n not in said_how]))
    # ── 7. what waits for another task: the five wallpapers and the CYAN label (T-0052), the sign-in card (T-0054) ──
    ap = image_size(DOCS / "assets" / "shot-settings-appearance.jpg")
    check(ap == (1600, 1000) and "top of its window" not in said_how, "the Appearance picture is the whole window, and the page no longer calls it a part")
    five = ["Concrete Rose", "Liquid Horizon", "Tatra Nocturne", "Twin Moons", "Urban Astronaut"]
    # T-0174: the two wallpaper pictures were taken again and show the 4K ones, so the page no longer says they show the first five
    check("first five" not in text and "twelve of them made for 4K" in text
          and "ive come with the system" not in text and "The five wallpapers" not in text,
          "the page nowhere says five is the whole set, nor that a picture shows only the first five (T-0113, T-0174)")
    set_list = REPO / "quickshell" / "wallpaper-set.list"
    if set_list.is_file():
        names = [ln.strip() for ln in set_list.read_text(encoding="utf-8").splitlines() if ln.strip() and not ln.startswith("#")]
        shown_names = sorted(n.removeprefix("suxyn-").removeprefix("nyxus-").replace("-", " ").title() for n in names)
        check(set(five) <= set(shown_names) and all((REPO / "hypr" / "walls" / f"{n}.png").is_file() for n in names),
              "every wallpaper the page names is in quickshell/wallpaper-set.list, and every picture on that list is in the tree", str(shown_names))
        # T-0113: the page counts the whole set, and the craft page shows the 4K ones by name (held in tests/test_show_page_craft.py)
        def _count_words(n: int) -> str:
            ones = ("zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen "
                    "fifteen sixteen seventeen eighteen nineteen").split()
            tens = ("", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety")
            if 0 <= n < 20:
                return ones[n]
            if 20 <= n < 100:
                return tens[n // 10] if n % 10 == 0 else f"{tens[n // 10]}-{ones[n % 10]}"
            return str(n)

        n_walls = len(names)
        count_word = _count_words(n_walls)
        word_pat = re.escape(count_word).replace(r"\-", r"[-\s]")
        count_pat = rf"(?:{n_walls}|{word_pat})"
        come_hits = re.findall(rf"\b{count_pat} come with the system\b", text, flags=re.I)
        all_come = re.findall(r"\b[A-Za-z0-9-]+ come with the system\b", text)
        pic_hit = re.search(rf"\bThe {count_pat} wallpapers are in your Pictures folder\b", text, flags=re.I) is not None
        big = [n for n in names if image_size(REPO / "hypr" / "walls" / f"{n}.png") == (3840, 2400)]
        check(len(come_hits) == 3 and len(all_come) == 3 and pic_hit and len(big) == 12 and "Twelve of them are 3840 by 2400" in text,
              f"every place the page counts the wallpapers says {count_word} ({n_walls}), twelve of them 3840 by 2400, as the set and the files have it",
              f"{n_walls} in the set, {len(big)} at 3840x2400; page has {all_come!r}")
        check("wallpaper-set.list" in seed, "the album in Pictures is made from the same list (firstrun-io.py reads it)")
        check(not re.search(r'label: qsTr\("(ICE|CYAN)"\)', appearance) and 'label: qsTr("WHITE")' in appearance,
              "Settings labels the first accent WHITE, as the Appearance picture shows (T-0209)")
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
    check(bool(n_tests) and int(n_tests.group(1)) == len(listed_tests) and len(public_tests) > 370 and "More than 370 tests" in built_text,
          f"the runner finds more than 370 tests outside the folders that are not published ({len(public_tests)} of {len(listed_tests)}), as the page says",
          f"{n_tests.group(1) if n_tests else listing.stdout[-200:] + listing.stderr[-200:]}; {len(listed_tests)} listed")
    check('HOME="$home"' in runner and re.search(r"^for t in sudo pkexec\b", runner, flags=re.M) is not None and "TRIPWIRE: test reached real" in runner
          and 'grep -q \'TRIPWIRE: test reached real \' "$log"; then res=FAIL' in runner and "empty home folder of its own" in built_text and "trip-wires" in built_text,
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
    # The Owner, 26 December 2026: the pages show what is in the system, not how the work on it is organised.
    workshop = re.findall(r"\b(?:agents?|AI models|double-check\w*|clean copy|checked three times|three checks|commits|narrow job)\b", built_text + " " + visible_text(front), flags=re.I)
    check(bool(built_text) and not workshop and "three checks" not in readme.lower(), "neither page nor the README tells how the workshop runs", str(workshop))
    # T-0058, the Owner's wording (board #870): the section now says who built the desktop and how the work is kept honest.
    # T-0059, T-0060: the credit is one form of the name ("Joseph Anthony"), everywhere. A check on the form, so that no other form has to be written here.
    licence = (REPO / "LICENSE").read_text(encoding="utf-8")
    holder = re.search(r"^Copyright \(C\) \d{4} (.+)$", licence, flags=re.M)
    check(bool(holder) and holder.group(1) == AUTHOR and f"Made by {AUTHOR}, with the help of AI" in text 
          and f"Made by {AUTHOR}, with the help of AI." in readme
          and f"Copyright © 2026 {AUTHOR}." in text and f"Copyright (C) 2026 {AUTHOR}." in readme,
          "the page and the README credit the author by the name the licence carries", str(holder.group(1) if holder else None))
    for label, body in (("docs/index.html", text), ("README.md", re.sub(r"\s+", " ", readme)), ("LICENSE", re.sub(r"\s+", " ", licence))):
        other = re.findall(r"joseph(?! Anthony\b).{0,24}", body, flags=re.I)
        check(not other and AUTHOR in body, f"{label}: the author's name appears in its public form only", str(other[:3]))
    tools = sorted(set(re.findall(r"\b(?:gemini|codex|copilot|chatgpt|grok|antigravity|opus|sonnet)\b", page + readme, flags=re.I)))
    check(not tools and "PLACEHOLDER" not in page, "no product name of a tool, and no placeholder", str(tools))
    board_in_tree = sorted(str(f.relative_to(REPO)) for f in tracked_files() if f.name in ("nyx-board", "nyx-board-wait") or f.name.startswith("nyxus_board"))
    check(not board_in_tree, "the control board's program is not in this repository", str(board_in_tree))

    # T-0058, by the numbers: counted on every run, in the files a public checkout has (see PRIVATE). A figure is rounded
    # down and may lag behind a growing tree by a fifth, but it may never say more than the count.
    files = published(tracked_files())
    held_back = sorted({f.relative_to(REPO).parts[0] for f in tracked_files()} & set(PRIVATE))
    check(not any(f.relative_to(REPO).parts[0] in PRIVATE for f in files) and len(files) > 1500,
          f"the numbers are counted without the folders the public repository does not carry (here: {', '.join(held_back) or 'none present'})")
    kinds = {"QML": (".qml",), "Python": (".py",), "shell": (".sh",), "GLSL shaders": (".frag", ".vert")}
    counted = {name: count_lines(files, ends) for name, ends in kinds.items()}
    total = sum(counted.values()) + count_lines(files, (".js", ".cpp", ".h"))
    nums = re.search(r'<h3>By the numbers</h3>\s*<ul class="nums"[^>]*>(.*?)</ul>\s*(?:<div class="grid two">\s*)?<p class="sub">(.*?)</p>', built.group(1) if built else "", flags=re.S)
    nums_text = visible_text(nums.group(1)) if nums else ""
    nums_note = visible_text(nums.group(2)) if nums else ""
    big = re.search(r"(\d+)k\+ lines, with tests and comments", nums_text)
    check(bool(big) and 0.8 * total <= int(big.group(1)) * 1000 <= total,
          f"the page's lines of code ({big.group(1) if big else '?'}k+) are no more than the published files hold ({total:,} lines of QML, Python, shell, GLSL, JavaScript and C++)")
    for name, n in counted.items():
        said_k = re.search(r"([0-9.]+k) " + re.escape(name), nums_text)
        check(bool(said_k) and 0.8 * n <= thousands(said_k.group(1)) <= n,
              f"the page's {name} figure ({said_k.group(1) if said_k else '?'}) is the published files' count, rounded down ({n:,} lines)")
    shader_files = [f for f in files if f.suffix in (".frag", ".vert")]
    said_files = re.search(r"\b(\d+) GLSL shader files\b", nums_text)
    n_said = int(said_files.group(1)) if said_files else 0
    check(len(shader_files) > 40 and 0.8 * len(shader_files) <= n_said <= len(shader_files),
          f"the page's GLSL shader files ({n_said}) are no more than the published tree holds ({len(shader_files)}), and no more than a fifth behind", nums_text)
    if 0 < n_said < len(shader_files):
        pend("the page counts every GLSL shader file in the published tree",
             f"docs/index.html says {n_said} and the tree holds {len(shader_files)}: one number to change on the page")
    live, there = loaded_shaders()
    check(live > 40 and f"{live} of them loaded by the shell" in nums_text,
          f"the page says how many shaders the shell loads today ({live} of the {there} in its shader folders), not only how many files there are", nums_text)
    check(f"{len(apps)} apps" in nums_text and f"{shown_pages} Settings pages" in nums_text and "370+ tests" in nums_text and len(public_tests) >= 370
          and "370+ tests" in visible_text(front),
          "the strip here and the one on the front page count the apps, the Settings pages and the tests as the rest of the page does")
    made = readme.split("## How it is made", 1)[-1].split("\n## ", 1)[0]
    links = [m for m in re.findall(r"\]\(([^)#]+)\)", made) if not m.startswith("http")]
    check(len(links) >= 10 and all((REPO / m).is_file() for m in links) and all(w in made for w in ("ten\n  stages", "22 rounds", "384 levels", "ninety\n  frames", "eight kinds"))
          and f"{len(apps)} apps, {shown_pages} Settings pages, 7 desktop widgets, {n_said} shader files" in re.sub(r"\s+", " ", made),
          "README tells how the main pieces are made, and every file it names is in the tree", str([m for m in links if not (REPO / m).is_file()]))
    check("Counted in this repository" in nums_note and "comments, blank lines and the tests counted too" in nums_note
          and "QML, Python, shell, GLSL, JavaScript or C++" in nums_note and "rounded down" in nums_note
          and "This is early software." in text,
          "the note under the numbers says what was counted and how, and the page says in its own place that this is early software")
    uncounted = sorted(set(m.group(0).lower() for m in re.finditer(r"\b(commits?|hours?|man-hours|downloads|users|stars)\b", nums_text + " " + nums_note, flags=re.I)))
    check(not uncounted, "the strip states no figure this test cannot count from the tree (commits and hours are not in a tree of files)", str(uncounted))
    check(any((REPO / "quickshell" / "shaders").glob("starlight*.frag")) and "It is signed" in visible_text(front)
          and (REPO / "quickshell" / "BarSpectrum.qml").is_file() and "--detach-sign" in (REPO / "iso-builder" / "build-iso.sh").read_text(encoding="utf-8"),
          "the sky is a GLSL shader, and the front page's word on the image holds: the image build signs it")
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
    # T-0106: one rule per job. Four everyday controls are free in the session at the screen, and only there; the rest always ask.
    grants, free = {}, set()
    for f in sorted((REPO / "polkit" / "actions").glob("*.policy")):
        for name, rule in re.findall(r'<action id="([^"]+)">(.*?)</action>', f.read_text(encoding="utf-8"), flags=re.S):
            grants[name] = dict(re.findall(r"<allow_(any|inactive|active)>([a-z_]+)</allow_", rule))
            if grants[name].get("active") != "auth_admin":
                free.add(name)
    everyday = {f"com.nyxus.hwcaps.{v}" for v in ("backlight", "kbd-led", "platform-profile", "fan")}
    # the lock screen PIN (T-0056): refused away from the screen; setting one asks for your own password, the other four for none
    pin = {f"com.nyxus.pin.{v}": {"any": "no", "inactive": "no", "active": "auth_self" if v == "set" else "yes"} for v in ("account", "remove", "set", "status", "verify")}
    check(len(grants) >= 60 and free == everyday | set(pin) and all(grants[n] == {"any": "auth_admin", "inactive": "auth_admin", "active": "yes"} for n in everyday)
          and all(grants[n] == want for n, want in pin.items())
          and "setting one asks for your own password, and checking or removing it asks for none, because the lock screen cannot ask" in built_text
          and all(set(g.values()) == {"auth_admin"} for n, g in grants.items() if n not in free)
          and "Four everyday ones need no password while you are signed in at the screen: brightness, keyboard light, power profile and fan mode" in built_text
          and "Everything else asks for the administrator password every time" in built_text and "None keeps the password" in built_text
          and "granted silently" not in text and "Every job in the policy files needs" not in text,
          "four everyday controls are free at the screen, the PIN has rules of its own, every other job in polkit/actions/ asks for the administrator password, and none keeps it: "
          "the page says exactly that", f"free: {sorted(free)}; {len(grants)} actions")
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
    flat_licence, flat_readme = re.sub(r"\s+", " ", licence), re.sub(r"\s+", " ", readme)
    check("SPDX-License-Identifier: GPL-3.0-or-later" in licence and "or (at your option) any later" in flat_licence
          and "under the GPL-3.0-or-later licence" in built_text and "GPL-3.0-or-later licence" in text
          and "Code, and the first-party artwork released with version 2.0, are under the GNU General Public License, version 3 or later (GPL-3.0-or-later)" in flat_readme
          and not re.search(r"\bMIT\b", text + readme), "the licence the pages and the README name is the one in LICENSE")
    # T-0325: artwork new since 2.0.0 is not under it. tests/test_docs_hygiene.py holds the list in LICENSE to the releases.
    check("Reserved artwork (LicenseRef-Nyxus-Artwork)" in licence and "First-party artwork new since version 2.0, such as the six 4K character wallpapers, is not under it: all rights reserved." in flat_readme
          and "Artwork new in 2.1, and the names and logos, are all rights reserved." in (REPO / "docs" / "built" / "index.html").read_text(encoding="utf-8")
          and "Code and first-party artwork: GPL" not in "".join(f.read_text(encoding="utf-8") for f in (REPO / "docs").rglob("index.html")),
          "LICENSE, the README and the pages say that artwork new since 2.0 is all rights reserved, and no page gives it away")
    check("Trademark & Brand Notice" in licence and "section 7(e)" in licence and fp in licence.replace(" ", "") and "Scope note" in licence
          and "names and logos: all rights reserved" in text and "a modified version needs a name and a logo of its own" in flat_readme,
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

    new_line = re.search(r"<li><b>New in 2\.0\.</b>(.*?)</li>", page, flags=re.S)
    check(bool(new_line) and f'href="{ON_GITHUB}V2-HIGHLIGHTS.md"' in new_line.group(1) and "Newer than the image" not in text
          and all(w in new_line.group(1) for w in ("Twelve 4K wallpapers", "a new clock screensaver", "nyxus-4k", "no password")),
          "the page says what is new in 2.0 and leads to the whole list (T-0113, T-0084)")

    # ── 9. the disk and the start-up (T-0058, after T-0009): Encrypt system and Secure Boot ─────────────────────────────
    part = (REPO / "iso-builder" / "profile" / "airootfs" / "etc" / "calamares" / "modules" / "partition.conf").read_text(encoding="utf-8")
    sb_doc = (REPO / "docs" / "SECURE-BOOT.md").read_text(encoding="utf-8") if (REPO / "docs" / "SECURE-BOOT.md").is_file() else ""
    check(re.search(r"^enableLuksAutomatedPartitioning:\s*true\b", part, flags=re.M) is not None
          and re.search(r"^luksGeneration:\s*luks2\b", part, flags=re.M) is not None and (REPO / "tests" / "test_p07e_luks_secureboot.py").is_file(),
          "the installer's automatic partitioning offers Encrypt system, with LUKS2, and its wiring has a test in the tree")
    # T-0313 ticked the box, after 2.0. Whoever has the 2.0 image must not believe that the disk is locked by itself, so both are said.
    ticked = re.search(r"^preCheckEncryption:\s*true\b", part, flags=re.M) is not None
    guide = (REPO / "docs" / "USER-GUIDE.md").read_text(encoding="utf-8")
    check(ticked and "unless you untick **Encrypt system**" in flat_readme and "In the 2.0 image the box starts empty" in flat_readme
          and "**Disk encryption is on unless you untick it.**" in guide and "In the 2.0 image the box starts empty" in re.sub(r"\s+", " ", guide)
          and "off unless you tick it.**" not in guide,
          "the README and the user guide say that the disk is encrypted unless the box is unticked, and that 2.0 did not tick it")
    check((REPO / "bin" / "nyxus-secureboot").is_file() and "**For installing, Secure Boot must be off.**" in sb_doc
          and "The Nyxus Suxyn USB is not signed" in sb_doc and "nyxus-secureboot --setup" in sb_doc and "keys of your own" in sb_doc,
          "the Secure Boot tool and its guide are in the tree, and the guide says Secure Boot must be off to install")
    for label, body in (("docs/index.html", text), ("README.md", re.sub(r"\s+", " ", readme))):
        check("Encrypt system" in body and "LUKS2" in body and "does not encrypt" not in body and "no published image" not in body,
              f"{label}: says the installer can encrypt the disk (Encrypt system, LUKS2)")
        check("Secure Boot must be off to install" in body and "is not signed for it" in body and "keys of your own" in body
              and "nyxus-secureboot" in body and "Secure Boot must be off, and" not in body,
              f"{label}: says Secure Boot must be off to install, and can be set up afterwards with keys of your own")
        # Stage 1, N1 (board #882): the tool makes and enrols the keys; the person switches Secure Boot on in the firmware.
        check(re.search(r"nyxus-secureboot`?\s+(?:turns on|enables|switches on)", body) is None and re.search(r"nyxus-secureboot`? sets (?:it|up Secure Boot)", body) is not None
              and "in the firmware" in body,
              f"{label}: does not say the tool turns Secure Boot on (the guide has the person do that in the firmware)")
    check("Turn Secure Boot on** in the firmware" in sb_doc, "the guide does have the person turn Secure Boot on in the firmware (its step 5)")
    check(page.count(f'href="{ON_GITHUB}SECURE-BOOT.md"') >= 2 and "(docs/SECURE-BOOT.md)" in readme,
          "the page and the README both lead to docs/SECURE-BOOT.md")

    print(f"test_show_page: {'PASS' if not FAIL else f'FAIL ({FAIL})'} ({PASS} ok" + (f", {PEND} PENDING" if PEND else "") + ")")
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
