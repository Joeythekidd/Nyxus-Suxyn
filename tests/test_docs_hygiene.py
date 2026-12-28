#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""T-0084: the public documents agree with the tree, with LICENSE and with each other, and give nobody away.

What this guards:

  1. The image. No document says that nobody can download one, and docs/ISO.md and README.md give the same image and the same
     signing key. Its facts are in docs/release.json; tests/test_check_public_pages.py holds the pages to that file.
  2. The licence. LICENSE, CONTRIBUTING.md and the package files say GPL-3.0-or-later for this project's own work. Artwork new
     since version 2.0.0 is all rights reserved (T-0325): LICENSE names every such file, and only such files. The two
     packages that hold other people's programs carry those programs' licences, and docs/ASSET-LICENCES.md section J tells
     the truth about each package file: when a tag is completed there, the row that calls it incomplete has to go.
  3. The asset records. A path in the first column of docs/ASSET-LICENCES.md or of the manifest's summary is in the tree,
     or its row says it is gone. The manifest's count of wallpapers is the one on disk. A shader that uses David Hoskins'
     hash functions names him, or the record says that it does not yet (and stops saying so once it does).
  4. Privacy. No network address, home folder or e-mail address in these documents, and no text spelled in character codes,
     here or there. Words too personal for a public file are not in this one either, in any form: they come from the
     environment variable NYX_PERSONAL_WORDS, one regular expression, as scripts/check-personal.py takes it. Without it
     that one test is skipped and says so.
  5. Links. Every relative link and every #anchor in those documents leads somewhere.
  6. docs/V2-HIGHLIGHTS.md. Its numbers, names, keys and commands are the ones in the source. It gives no count of repaired
     findings and no severity: the review that rated them is not in this repository, so nothing here could check one. What it
     calls new was not in the commit that version 1.0 was built from, and what 1.0 had is not called new. The second half of
     that is always checked; the first needs that commit, and is skipped, and says so, in a tree without it.
  7. The internet. docs/USER-GUIDE.md (Privacy) names the machines that the shipped programs contact, and names none that is
     in neither the source nor the short list of what bundled services use (PACKAGED). A machine counts when it stands in an
     address (https://, docker://, ...) and when it stands there by its name alone, as container registries, mail servers and
     names to look up do. A bare name in a comment does not count, nor does a name that a program puts together
     while it runs.

The checks that read text are functions that return a list of problems. The class TheChecksCanFail gives every one of them
a bad sample, so a check that has stopped looking is noticed. The names and words in those samples are made up.

Nothing here runs a feature. Python tools are asked for --help only, in an empty home and without a display; shell tools are
only read. Runs on a checkout and on an exported tree.

    NYX_PERSONAL_WORDS='word|other word' python3 tests/test_docs_hygiene.py        (or without the variable)
"""
from __future__ import annotations

import ast
import base64
import codecs
import fnmatch
import hashlib
import json
import os
import re
import shlex
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parent.parent
SELF = "tests/test_docs_hygiene.py"
HIGHLIGHTS = "docs/V2-HIGHLIGHTS.md"
UPGRADING = "docs/UPGRADING.md"
DOCS = ("CONTRIBUTING.md", "SECURITY.md", "docs/ISO.md", "docs/USER-GUIDE.md", "docs/ASSET-LICENCES.md", "docs/ASSET-MANIFEST.md", HIGHLIGHTS, UPGRADING,
        "docs/PICTURES.md", "docs/RELEASING.md", "docs/TEST-MATRIX.md")
CONTACT = "Nyxus.Suxyn@gmail.com"      # the one public address of the project (SECURITY.md)
GPL = "GPL-3.0-or-later"
ART = "LicenseRef-Nyxus-Artwork"       # first-party artwork new since version 2.0.0: all rights reserved
PIN = "opt/hyprland-0.56.2"
# Folders the public repository does not carry (tests/test_show_page.py and tests/test_t0060_credit.py use the same list).
PRIVATE = ("personal", "machines", "legacy", "ledger-src", "portals", "archive")

# What each package's own licence tag must be. The pin holds four projects' licences; its tag may still be the short one.
# These three carry other people's fonts and shaders too (T-0138), so their tag has more than one licence.
WITH_OTHERS = {"nyxus-wallpapers": {ART}, "nyxus-look": {"OFL-1.1", "Apache-2.0"}, "nyxus-desktop-defaults": {"MIT"}}
OWN_PACKAGES = ("nyxus-apps", "nyxus-keyring", "nyxus-media", "nyxus-settings-defaults", "nyxus-shell", "nyxus-tools")
PIN_PACKAGE = "nyxus-hyprland056"
PIN_LICENCES = {"BSD-3-Clause", "LGPL-3.0-only", "MIT", GPL}


def read(rel: str) -> str:
    return (REPO / rel).read_text(encoding="utf-8")


def package_files() -> dict[str, str]:
    return {p.parent.name: p.read_text(encoding="utf-8") for p in sorted((REPO / "packaging").glob("*/PKGBUILD"))}


def tree() -> list[str]:
    """Every file of the tree: what git knows and what is about to be added. Without git, every file that is there."""
    r = subprocess.run(["git", "-C", str(REPO), "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                       capture_output=True, text=True)
    if r.returncode == 0 and r.stdout:
        return [f for f in r.stdout.split("\0") if f]
    out = []
    for base, dirs, files in os.walk(REPO):
        dirs[:] = [d for d in dirs if d not in (".git", "__pycache__")]
        out += [os.path.relpath(os.path.join(base, f), REPO) for f in files]
    return out


def flat(text: str) -> str:
    return " ".join(text.split())


# ── the checks: text in, a list of problems out ──────────────────────────────────────────────────────────────────

STALE = [re.compile(p, re.I) for p in (
    r"\bno (?:published|public|downloadable|official|released) (?:[\w-]+ ){0,3}(?:image|iso|download)s?\b",
    r"\bno (?:[\w-]+ ){0,3}(?:image|iso|download)s? (?:is |are |has been |have been )?(?:yet|published|released|available|on offer)\b",
    r"\b(?:image|iso|download)s? (?:is|are|was|were|has|have)(?: not|n't)(?: yet)?(?: been)?(?: yet)? (?:published|released|available|public)\b",
    r"\b(?:image|iso|download)s? (?:is|are) (?:coming soon|not out yet)\b",
    r"\bno confirmed download\b",
    r"\bnot (?:yet )?(?:been )?published yet\b",
)]


def stale_image_claims(text: str) -> list[str]:
    t = flat(text)
    return [m.group(0) for p in STALE for m in p.finditer(t)]


def personal_words() -> re.Pattern | None:
    """The words that must not be printed: from the environment and from nowhere else. None when they were not given."""
    given = os.environ.get("NYX_PERSONAL_WORDS", "").strip()
    return re.compile(given, re.I) if given else None


NUMBERS = re.compile(r"(?<![\w.])\d{2,3}(?:[\s,;]+\d{2,3}){2,}(?![\w.])")
HEX = re.compile(r"(?:(?:0x|\\x)?[0-9a-f]{2}[\s,:]*){3,}", re.I)
BASE64 = re.compile(r"[\w+/-]{4,}", re.A)


def from_base64(token: str) -> bytes:
    token = token.translate(str.maketrans("-_", "+/"))
    token = token[:-1] if len(token) % 4 == 1 else token
    return base64.b64decode(token + "=" * (-len(token) % 4))


def other_spellings(text: str) -> dict[str, str]:
    """The same text, read in the ways a word can be hidden in it. A disguised word is a published word (VER-0193)."""
    return {
        "backwards": text[::-1],
        "in rot13": codecs.encode(text, "rot13"),
        "in pieces": re.sub(r"[\"']\s*[,+]?\s*[\"']", "", text),
        "in character codes": "\n".join("".join(chr(int(n)) for n in re.findall(r"\d+", run)) for run in NUMBERS.findall(text)),
        "in hex": "\n".join(bytes.fromhex(re.sub(r"0x|\\x|[\s,:]", "", run, flags=re.I)).decode("latin-1") for run in HEX.findall(text)),
        "in base64": "\n".join(from_base64(token).decode("latin-1") for token in BASE64.findall(text)),
    }


def private_words(text: str, words: re.Pattern) -> list[str]:
    """Where, never which: the output of a failing test is read by others too."""
    found = [f"line {n}: a private word" for n, line in enumerate(text.splitlines(), 1) if words.search(line)]
    rest = words.sub(" ", text)                             # what is written plainly is not reported twice
    return found + [f"a private word {how}" for how, said in other_spellings(rest).items() if words.search(said)]


def spelled_in_numbers(text: str) -> list[str]:
    """Four or more character codes in a row that are all letters. No document needs that, so no word has to be known."""
    out = []
    for m in NUMBERS.finditer(text):
        codes = [int(n) for n in re.findall(r"\d+", m.group(0))]
        if len(codes) > 3 and all(c < 128 and chr(c).isalpha() for c in codes):
            out.append(f"line {text.count(chr(10), 0, m.start()) + 1}: {len(codes)} numbers that spell letters")
    return out


ADDRESS = re.compile(r"\b(?:100\.(?:6[4-9]|[7-9]\d|1[01]\d|12[0-7])|192\.168|10\.\d{1,3})\.\d{1,3}(?:\.\d{1,3})?\b")
HOME = re.compile(r"/home/(?!you\b|user\b|me\b)[a-z_][\w-]*", re.I)
MAIL = re.compile(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+")


def private_details(text: str) -> list[str]:
    out = [f"a private address, {m.group(0)[:4]}…" for m in ADDRESS.finditer(text)]
    out += ["a home folder with a name in it" for _ in HOME.finditer(text)]
    return out + [f"an e-mail address at {m.group(0).split('@')[1]}" for m in MAIL.finditer(text) if m.group(0) != CONTACT]


def licence_tag(pkgbuild: str) -> list[str]:
    m = re.search(r"^license=\(([^)]*)\)", pkgbuild, re.M)
    return shlex.split(m.group(1), comments=True) if m else []


def package_problems(name: str, pkgbuild: str, record: str) -> list[str]:
    """One package file against what docs/ASSET-LICENCES.md section J says of it."""
    tag, row = licence_tag(pkgbuild), next((ln for ln in record.splitlines() if ln.startswith("| `packaging/") and f"{name}`" in ln), "")
    if not row:
        return [f"{name}: no row in docs/ASSET-LICENCES.md section J"]
    if name in OWN_PACKAGES:
        bad = [] if tag == [GPL] else [f"{name}: the tag is {tag}, not {GPL}"]
        return bad + ([] if "nyxus_license" in pkgbuild else [f"{name}: does not install LICENSE"])
    if name in WITH_OTHERS:
        bad = [] if set(tag) == {GPL} | WITH_OTHERS[name] else [f"{name}: the tag is {tag}, not {GPL} and {sorted(WITH_OTHERS[name])}"]
        return bad + ([] if "nyxus_license" in pkgbuild else [f"{name}: does not install LICENSE"])
    if name == "quickshell":
        return [] if tag == ["LGPL-3.0-only"] else [f"{name}: the tag is {tag}, not Quickshell's own LGPL-3.0-only"]
    if name == PIN_PACKAGE:
        if "BSD-3-Clause" not in tag or not set(tag) <= PIN_LICENCES:
            return [f"{name}: the tag is {tag}; Hyprland is BSD-3-Clause, and nothing in the pin is outside {sorted(PIN_LICENCES)}"]
        complete, said = set(tag) == PIN_LICENCES, "**Incomplete.**" not in row
        return [] if complete == said else [f"{name}: the tag is {tag}, and the row in section J says " + ("it is right" if said else "it is incomplete")]
    return []           # someone else's program that this test does not know yet: the row is what is asked for


OWN_WORK_MIT = re.compile(r"\| *MIT \(own|(?:contributions|project|repository|nyxus suxyn)[^.|]{0,60}\b(?:is|are) (?:licensed |released )?under the MIT\b|\bMIT licen[cs]e\]\(LICENSE", re.I)


def licence_problems(text: str) -> list[str]:
    out = [f"says MIT for our own work: {m.group(0)}" for m in OWN_WORK_MIT.finditer(flat(text))]
    out += [f"header says {m}" for m in re.findall(r"SPDX-License-Identifier: *([^\s`|*]+)", text) if m != GPL]
    return out + ["says GPL-3.0-only, LICENSE says or later" for _ in re.finditer(r"(?<!L)GPL-3\.0-only", text)]


PICTURES = (".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg", ".ico", ".wav", ".oga", ".ogg", ".mp3", ".flac", ".webm", ".mp4")


def reserved(licence: str) -> dict[str, int]:
    """The files and patterns under "Reserved artwork" in LICENSE, each with the number of files it stands for."""
    part = licence.split(f"\nReserved artwork ({ART})\n")[1].split("\n====")[0]
    return {m[1]: int(m[2] or 1) for m in re.finditer(r"^    (\S+/\S+)(?: \((\d+) files\))?$", part, re.M)}


def braces(token: str) -> list[str]:
    m = re.search(r"\{([^{}]*)\}", token)
    return [token] if not m else [x for part in m.group(1).split(",") for x in braces(token[:m.start()] + part + token[m.end():])]


def in_tree(token: str, files: list[str]) -> bool:
    for name in (token, f"{PIN}/{token}"):
        if any(f.startswith(name) if name.endswith("/") else f == name or f.startswith(name + "/") for f in files):
            return True
        if "*" in name and any(fnmatch.fnmatchcase(f, name) for f in files):
            return True
    return False


def record_problems(table: str, files: list[str]) -> list[str]:
    """Rows whose first cell names a path that is not there, or that call a path gone while it is."""
    out, tops = [], {f.split("/")[0] for f in files}
    for line in table.splitlines():
        if not line.startswith("| `"):
            continue
        cell, gone = re.sub(r"\([^)]*\)", "", line.split("|")[1]), "gone from the tree" in line.lower()
        for token in (x for t in re.findall(r"`([^`]+)`", cell) if "/" in t for x in braces(t)):
            if token.split("/")[0] in PRIVATE and token.split("/")[0] not in tops:
                continue                                    # an exported tree has none of that folder
            there = in_tree(token, files)
            if there == gone:
                out.append(f"{token}: " + ("the row says it is gone, it is there" if there else "not in the tree"))
    return out


HOSKINS = re.compile(r"(?<![\d.])0?\.1031\b")


def uncredited_hashes(sources: dict[str, str], record: str) -> list[str]:
    """Shaders with the constants of "Hash without Sine" that do not name its author, unless the record says exactly that."""
    out = []
    for name, text in sources.items():
        noted = any(ln.startswith(f"| `{name}`") and "does not name him yet" in ln for ln in record.splitlines())
        if noted and "Hoskins" in text:
            out.append(f"{name}: names Hoskins now, so its row in docs/ASSET-LICENCES.md is out of date")
        elif HOSKINS.search(text) and "Hoskins" not in text and not noted:
            out.append(f"{name}: uses Hoskins' hash functions, does not name him, and docs/ASSET-LICENCES.md does not say so")
    return out


# Web addresses in the source that no program contacts by itself, and why.
NOT_CONTACTED = {
    "a name in a file format, not an address": ("www.w3.org", "www.freedesktop.org", "specifications.freedesktop.org", "apple.com", "calendarserver.org"),
    "a permission's name in a sign-in request": ("mail.google.com", "outlook.office.com"),
    "a link that opens in the browser when it is clicked": (
        "account.apple.com", "myaccount.google.com", "entra.microsoft.com", "login.yahoo.com", "login.aol.com", "app.fastmail.com", "proton.me",
        "gitlab.archlinux.org", "joeythekidd.github.io"),
    "only named in a comment or a help text": (
        "nyxus-core.replit.app", "restic.net", "wiki.hypr.land", "radioparadise.com", "wfmu.org", "somafm.com", "fonts.google.com", "microsoft.com",
        "unicode.org"),
    "a piece of a name that the guide has in full, used to tell answers apart": ("geojs.io", "thunderbird.net"),
    "a server of a mail or calendar account, asked once you add one; the guide says so in words (ACCOUNTS)": (
        "imap.gmail.com", "smtp.gmail.com", "imap.mail.me.com", "smtp.mail.me.com", "outlook.office365.com", "smtp-mail.outlook.com",
        "imap.mail.yahoo.com", "smtp.mail.yahoo.com", "imap.aol.com", "smtp.aol.com", "imap.fastmail.com", "smtp.fastmail.com",
        "caldav.icloud.com", "caldav.fastmail.com", "caldav.calendar.yahoo.com"),
    "what stands after the @ in an address, or a mail server's own domain, by which Mail knows the provider": (
        "gmail.com", "googlemail.com", "google.com", "icloud.com", "me.com", "mac.com", "outlook.com", "hotmail.com", "live.com", "msn.com",
        "hotmail.co.uk", "outlook.co.uk", "live.co.uk", "yahoo.com", "ymail.com", "rocketmail.com", "yahoo.co.uk", "yahoodns.net", "aol.com",
        "aim.com", "fastmail.com", "fastmail.fm", "messagingengine.com", "protonmail.com", "pm.me"),
    "a name that SafeSearch writes into /etc/hosts; the names it looks up are in the guide": (
        "www.google.com", "www.bing.com", "www.youtube.com", "m.youtube.com", "youtubei.googleapis.com", "youtube.googleapis.com",
        "www.youtube-nocookie.com", "www.duckduckgo.com"),
}
ACCOUNTS = "the servers of the accounts and calendars you add"
# What bundled services contact as they are set up here, and the file that switches each of them on or names it.
PACKAGED = {
    "2.arch.pool.ntp.org": ("iso-builder/packages.x86_64", "chrony"),
    "ping.archlinux.org": ("quickshell/SetPagePrivacy.qml", "ping.archlinux.org"),
    "cdn.fwupd.org": ("iso-builder/profile/airootfs/etc/calamares/modules/services-systemd.conf", "fwupd-refresh.timer"),
    "api.beacondb.net": ("quickshell/nyxus_location.py", "BeaconDB"),
    "dl.flathub.org": ("quickshell/store-io.py", "flathub"),
    "database.clamav.net": ("quickshell/SetPageSecurity.qml", "database.clamav.net"),
    "dns.quad9.net": ("bin/nyxus-doh", "dns.quad9.net"),
    "quad9.net": ("bin/nyxus-doh", "LOOKUP_HOST:-quad9.net"),
    "cloudflare-dns.com": ("bin/nyxus-doh", "cloudflare-dns.com"),
}
SHIPPED = ("bin/", "libexec/", "opt/nyxus/", "quickshell/", "share/", "systemd/", "hypr/", "etc/", "iso-builder/profile/airootfs/")
# parental-lists/ holds names to block, thousands of them.
NOT_A_PROGRAM = re.compile(r"/tests?/|/i18n/|/fonts/|/textures/|/parental-lists/|/scripts/(?:check|test|lint)|\.(?:md|svg|qsb|qm|png|jpe?g|webp|gif|wav|ogg|mp[34]|pdf|ttf|otf|woff2?)$")
WEB = re.compile(r"\b[a-z][a-z0-9+-]*://(?:[^\s/@\"']*@)?([a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,})\b", re.I)
# A machine named without a scheme in front. The first group of endings means little else, so the name may stand anywhere. The
# second is also how file names and properties end (Theme.in, a.is), so there it needs quotes around it, or a path or a port.
LABELS = r"(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+"
ENDINGS, UNSURE = "com|org|net|gov|edu", "io|dev|app|me|is|in|ai|cloud|co|uk|de|eu|us|fm"
BARE = re.compile(rf"(?<![\w./@$}}-])(?:({LABELS}(?:{ENDINGS}))(?![\w(=-]|\.\w)"
                  rf"|(?<![^\s\"'`=])({LABELS}(?:{UNSURE}))(?=/[\w-]|:\d)"
                  rf"|(?<=[\"'])({LABELS}(?:{UNSURE}))(?=[\"']))", re.I)
COMMENT = re.compile(r"^\s*(?:#|//|/\*|\*|<!--)")
STRING = re.compile(r"\"(?:\\.|[^\"\\])*\"|'(?:\\.|[^'\\])*'|`[^`]*`")
HOST = re.compile(r"`((?:[a-z0-9-]+\.)+(?:com|org|net|gov|edu|io|is|in|dev|me|app))`")


def hosts(text: str, script: bool = False) -> set[str]:
    """The machines a text names, in addresses anywhere and by name outside comments. The names kept for examples (example.com and
    its kind) are nobody's. In QML and JavaScript (script) a bare name counts inside a string: outside one, win.net is a property."""
    lines = [ln for ln in text.splitlines() if not COMMENT.match(ln)]
    if script:
        lines = [s for ln in lines for s in STRING.findall(ln)]
    found = set(WEB.findall(text)) | {next(filter(None, m.groups())) for ln in lines for m in BARE.finditer(ln)}
    return {h for h in map(str.lower, found) if not re.search(r"(?:^|\.)example\.(?:com|org|net|edu|app)$|\.invalid$", h)}


def host_problems(named: set[str], contacted: set[str], packaged: set[str]) -> list[str]:
    quiet = {h for group in NOT_CONTACTED.values() for h in group}
    out = [f"{h}: in the source, not in the guide" for h in sorted(contacted - quiet - named)]
    out += [f"{h}: a bundled service uses it, not in the guide" for h in sorted(packaged - named)]
    return out + [f"{h}: in the guide, nothing here contacts it" for h in sorted(named - (contacted - quiet) - packaged)]


# What version 1.0 had already: how the page would claim it as new, and where it was in the commit 1.0 was built from.
NOT_NEW = {
    r"\bAlt\+Tab\b|above Tab\b": ("hypr/conf.d/nyxus-window-mode.conf", "nyxus-alttab next-app"),
    r"\bSuper and an arrow": ("hypr/conf.d/nyxus-window-mode.conf", "nyxus-snap-window left"),
    r"\bsix layouts\b|\bmaximise button\b": ("quickshell/SnapLayouts.qml", "layouts: ["),
    r"\bSuper\+V\b": ("hypr/conf.d/nyxus-window-mode.conf", "flyoutAt clipboard"),
    r"\bthree fingers sideways\b|\bthree or four fingers\b": ("hypr/hyprland.conf", "gesture = 3, horizontal, workspace"),
    r"\bholds notifications back\b|\bswitches animations\b": ("bin/nyxus-gamemode", "animations"),
    r"\b48 hours\b|\bwind compass\b|\bdew point\b": ("quickshell/Weather.qml", "wind compass"),
    r"\bfive screensavers\b": ("quickshell/Screensaver.qml", "HeadlinerSky"),
}
# What the page calls new or changed: a file that 1.0 did not have, or a word that was not in it.
NEW = (
    ("hypr/walls/nyxus-signature-4k.png", ""), ("icons/nyxus-4k/index.theme", ""), ("bin/nyxus-screensaver", "obsidian-clock"),
    ("quickshell/HeadlinerSky.qml", "shootingStars"), ("quickshell/WinCtl.qml", "win_snap_assist"), ("quickshell/HyprApply.qml", "touchpad_gesture_"),
    ("bin/nyxus-gamemode", "power-profiles"), ("libexec/nyxus-pin-helper", ""), ("bin/nyxus-shield", "LOCKDOWN_BODY"), ("bin/nyxus-shieldd", ""),
    ("hypr/hyprland.conf", "enforce_permissions = true"), ("quickshell/store-io.py", "PROTECTED"), ("systemd/user/nyxus-backup.timer", ""),
    ("quickshell/NmAgent.qml", ""), ("bin/nyxus-fonts", ""), ("bin/nyxus-phone-organizer", ""), ("bin/nyxus-clean-mode", ""),
    ("quickshell/shaders/weather_atmos.frag", ""), ("quickshell/Files.qml", "id: badges"),
)
# The windows that draw the pictures of Earth, and so ask for new ones.
EARTH = ["Lock.qml", "SetPageScreenlock.qml"]


def old_news(page: str) -> list[str]:
    return [m.group(0) for p in NOT_NEW for m in re.finditer(p, flat(page), re.I)]


# A number of repaired findings, or how bad one was rated.
RATED = re.compile(r"\b(?:\d+|two|three|twenty\S*) (?:\w+ )?(?:fixes|fixed|problems|findings|bugs|flaws|holes)\b|\b(?:rated|was|were|them) (?:critical|high|medium)\b", re.I)


def without_code(md: str) -> str:
    md = re.sub(r"^(```|~~~).*?^\1", "", md, flags=re.M | re.S)
    return re.sub(r"`[^`\n]*`", lambda m: m.group(0).replace("[", "(").replace("]", ")"), md)


def anchors(md: str) -> set[str]:
    """The ids GitHub gives the headings of a page."""
    seen: dict[str, int] = {}
    out = set()
    for title in re.findall(r"^#{1,6} +(.+?) *#*$", re.sub(r"^(```|~~~).*?^\1", "", md, flags=re.M | re.S), re.M):
        title = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", title)
        slug = re.sub(r"[^\w\- ]", "", title.lower()).replace(" ", "-")
        n = seen.get(slug, 0)
        seen[slug] = n + 1
        out.add(f"{slug}-{n}" if n else slug)
    return out


def link_problems(rel: str, md: str) -> list[str]:
    out = []
    for target in re.findall(r"\]\(([^)\s]+)(?: \"[^\"]*\")?\)", without_code(md)):
        if re.match(r"[a-z][a-z0-9+.-]*:", target, re.I):
            if not target.startswith("https://"):
                out.append(f"{target}: not https")
            continue
        path, _, frag = target.partition("#")
        dest = (REPO / rel).parent / path if path else REPO / rel
        if path.startswith("/") or not dest.resolve().is_relative_to(REPO):
            out.append(f"{target}: leads out of the repository")
        elif not dest.exists():
            out.append(f"{target}: no such file")
        elif frag and dest.suffix == ".md" and frag not in anchors(md if not path else dest.read_text(encoding="utf-8")):
            out.append(f"{target}: no such heading")
    return out


# ── reading the source without running it ────────────────────────────────────────────────────────────────────────

def assigned(source: str, name: str) -> ast.expr:
    for node in ast.parse(source).body:
        if isinstance(node, ast.Assign) and any(isinstance(t, ast.Name) and t.id == name for t in node.targets):
            return node.value
    raise AssertionError(f"no constant {name}")


def constant(source: str, name: str):
    """A top-level constant of a Python file. A name inside it comes back as None."""
    class Names(ast.NodeTransformer):
        def visit_Name(self, node):                         # noqa: N802 (ast's own spelling)
            return ast.copy_location(ast.Constant(None), node)
    return ast.literal_eval(Names().visit(assigned(source, name)))


def number(source: str, pattern: str) -> int:
    m = re.search(pattern, source, re.M)
    if not m:
        raise AssertionError(f"not in the source: {pattern}")
    return int(m.group(1))


def savers() -> dict[str, str]:
    """The screensaver styles, id and name, from the one list bin/nyxus-screensaver keeps."""
    block = re.search(r"^SAVER_STYLES=\((.*?)^\)", read("bin/nyxus-screensaver"), re.M | re.S).group(1)
    return dict(re.findall(r'^ *"([a-z-]+)\|([^|"]+)\|', block, re.M))


def presets() -> dict[str, str]:
    return {c.args[0].value: c.args[1].value for c in assigned(read("bin/nyxus-fonts"), "PRESETS").elts}


def commands(md: str) -> list[list[str]]:
    """The commands in a page's sh blocks, split into words, comments off."""
    return [w for block in re.findall(r"^```sh\n(.*?)^```", md, re.M | re.S) for ln in block.splitlines()
            if (w := shlex.split(ln, comments=True))]


# ── the tree ─────────────────────────────────────────────────────────────────────────────────────────────────────

class TheImage(unittest.TestCase):
    def test_no_document_says_there_is_no_image(self):
        for rel in (*DOCS, "README.md"):
            with self.subTest(rel):
                # what the marked blocks say follows docs/release.json, also that the newest image is not out yet
                self.assertEqual(stale_image_claims(re.sub(r"<!-- release:([a-z-]+) -->.*?<!-- /release:\1 -->", "", read(rel), flags=re.S)), [])

    def test_iso_page_and_readme_name_the_same_image(self):
        def block(rel: str) -> str:
            return re.search(r"<!-- release:image -->(.*?)<!-- /release:image -->", read(rel), re.S).group(1)
        self.assertEqual(block("docs/ISO.md"), block("README.md"))
        for rel in ("docs/ISO.md", "README.md", "docs/USER-GUIDE.md", "SECURITY.md", "docs/index.html"):
            with self.subTest(rel):
                self.assertEqual(set(re.findall(r"\b[0-9A-F]{40}\b", read(rel))), {json.loads(read("docs/release.json"))["signing_key"]})

    def test_highlights_lead_from_1_0_to_2_0(self):
        page = flat(read(HIGHLIGHTS))
        self.assertIn("It does not get this by itself, because its Nyxus updates were switched off.", page)
        self.assertIn("](UPGRADING.md)", page)
        # what the page says of 1.0 is so: the image's channel block is a comment until the bake names a server
        self.assertRegex(read("iso-builder/profile/airootfs/etc/pacman.conf"), r"(?m)^#\[nyxus\]\n#SigLevel = Required DatabaseRequired\n#Server = NYXUS_CHANNEL_SERVER$")


class TheLicence(unittest.TestCase):
    def test_licence_file(self):
        text = read("LICENSE")
        self.assertIn("GNU GENERAL PUBLIC LICENSE", text)
        self.assertIn(GPL, text)
        self.assertIn("Copyright (C) 2026 Joseph Anthony", text)

    def test_what_is_not_ours_to_change(self):
        """Other people's notices, the notice on the names, and the GPL's text, in LICENSE and beside it, word for word."""
        text = read("LICENSE")
        for words in ("Copyright (c) 2017 Pavel Dobryakov", "Copyright (c) 2014 David Hoskins", "Copyright (c) 2015 Karl Stavestrand",
                      "Copyright (c) 2022 The libdisplay-info Contributors", "Permission is hereby granted, free of charge", "Trademark & Brand Notice"):
            self.assertIn(words, text)
        gpl = read("docs/licences/GPL-3.0.txt")
        self.assertEqual(hashlib.sha256(gpl.encode()).hexdigest(), "3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986")
        self.assertIn(gpl, text)

    def test_reserved_artwork_is_named(self):
        listed = reserved(read("LICENSE"))
        walls = {p.relative_to(REPO).as_posix() for p in (REPO / "hypr/walls").glob("nyxus-ascii-*.png")}
        self.assertEqual(len(walls), 6)
        self.assertLessEqual(walls, set(listed))
        record = read("docs/ASSET-MANIFEST.md").split("## Reserved artwork")[1].split("\n## ")[0]
        for entry, count in listed.items():
            with self.subTest(entry):
                if entry.startswith("archive/") and not (REPO / "archive").is_dir():
                    continue        # the public repository does not carry that folder
                found = sorted(REPO.glob(entry))
                self.assertEqual(len(found), count)
                self.assertIn(f"`{entry}`", record)
                if entry.startswith("archive/"):        # the names stand in the archive's own note (tests/test_t0052_wallpaper_set.py)
                    note = (found[0].parent / "RESTORE.md").read_text(encoding="utf-8")
                    self.assertEqual([f.name for f in found if f"`{f.name}`" not in note], [])

    def test_reserved_artwork_is_what_the_release_does_not_have(self):
        """The list against the public releases themselves, by content: nothing on it was released, nothing new is missing from it."""
        out = {}
        for tag in ("v1.0.0", "v2.0.0"):
            run = subprocess.run(["git", "-C", str(REPO), "ls-tree", "-r", "-z", tag], capture_output=True, text=True)
            if run.returncode:
                self.skipTest(f"the tag {tag} is not in this copy")
            out[tag] = [e.split("\t", 1) for e in run.stdout.split("\0") if e]
        blobs = {meta.split()[2] for entries in out.values() for meta, _ in entries}
        names = {path for entries in out.values() for _, path in entries}
        run = subprocess.run(["git", "-C", str(REPO), "ls-files", "-s", "-z"], capture_output=True, text=True, check=True)
        new = set()
        for entry in filter(None, run.stdout.split("\0")):
            meta, path = entry.split("\t", 1)
            mode, blob, _ = meta.split()
            # Not ours to reserve: the owner's own overlay is not published, and where the archived icons come from is not known.
            if mode == "120000" or not path.lower().endswith(PICTURES) or path.startswith(("personal/", "archive/icons-unused-1219/")):
                continue
            if path not in names and blob not in blobs:
                new.add(path)
        listed = {f.relative_to(REPO).as_posix() for entry in reserved(read("LICENSE")) for f in REPO.glob(entry)}
        self.assertEqual(sorted(new - listed), [], "new artwork that LICENSE and docs/ASSET-MANIFEST.md do not name under 'Reserved artwork'")
        self.assertEqual(sorted(listed - new), [], "named as reserved, but it is in a public release and stays GPL")

    def test_documents_agree_with_it(self):
        for rel in (*DOCS, SELF):
            with self.subTest(rel):
                text = read(rel) if rel in DOCS else read(rel).split('"""')[0]      # of this file, its header only
                self.assertEqual(licence_problems(text), [])
        for rel in ("CONTRIBUTING.md", "docs/ASSET-LICENCES.md", "docs/ASSET-MANIFEST.md", HIGHLIGHTS):
            with self.subTest(rel):
                self.assertIn(f"`{GPL}`", read(rel))

    def test_notices_the_highlights_promise(self):
        for name in ("David Hoskins", "Pavel Dobryakov"):
            self.assertIn(name, read("LICENSE"))
            self.assertIn(name, read(HIGHLIGHTS))

    def test_package_files(self):
        found, record = package_files(), read("docs/ASSET-LICENCES.md")
        self.assertTrue({*OWN_PACKAGES, "quickshell", PIN_PACKAGE} <= set(found), sorted(found))
        for name, text in found.items():
            with self.subTest(name):
                self.assertEqual(package_problems(name, text, record), [])

    def test_every_pinned_binary_has_its_licence_written_down(self):
        record = read("docs/ASSET-LICENCES.md").split("## J.")[1]
        for line in read(f"{PIN}/SHA256SUMS").splitlines():
            name = line.split()[1].lstrip("*")
            with self.subTest(name):
                self.assertIn(name.split("/")[1] + "`", record)
        for notice in ("Copyright (c) 2022-2026, vaxerski", "Copyright (c) 2024, Hypr Development", "Copyright (c) the JPEG XL Project Authors.",
                       "Redistributions in binary form must reproduce the above copyright notice", "https://github.com/hyprwm/hyprlang"):
            self.assertIn(notice, flat(record))


class TheAssetRecords(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.files = tree()

    def test_licence_record(self):
        self.assertEqual(record_problems(read("docs/ASSET-LICENCES.md"), self.files), [])

    def test_manifest_summary(self):
        summary = read("docs/ASSET-MANIFEST.md").split("## Summary")[1].split("\n---")[0]
        self.assertGreater(summary.count("\n| `"), 15)
        self.assertEqual(record_problems(summary, self.files), [])

    def test_wallpapers_are_counted(self):
        walls = sum(fnmatch.fnmatchcase(f, "hypr/walls/*.png") for f in self.files)
        self.assertEqual(number(read("docs/ASSET-MANIFEST.md"), r"^\| `hypr/walls/` \| (\d+) \|"), walls)

    def test_hash_functions_are_credited(self):
        shaders = {f: read(f) for f in self.files if f.endswith((".frag", ".vert")) and f.split("/")[0] not in PRIVATE and (REPO / f).is_file()}
        self.assertGreater(sum(bool(HOSKINS.search(t)) for t in shaders.values()), 5)
        self.assertEqual(uncredited_hashes(shaders, read("docs/ASSET-LICENCES.md")), [])

    def test_the_unclear_shader_stays_out(self):
        self.assertFalse((REPO / "cava/shaders/eye_of_phi.frag").exists())
        for rel in ("docs/ASSET-LICENCES.md", "docs/ASSET-MANIFEST.md"):
            self.assertIn("archive/hold-licences/cava-shaders/", read(rel))


class Privacy(unittest.TestCase):
    def test_no_private_word(self):
        words = personal_words()
        if words is None:
            self.skipTest("NYX_PERSONAL_WORDS is not set, so nobody's own words were looked for")
        texts = {**{r: read(r) for r in (*DOCS, SELF)}, **{f"packaging/{n}/PKGBUILD": t for n, t in package_files().items()}}
        for rel, text in texts.items():
            with self.subTest(rel):
                self.assertEqual(private_words(text, words), [])

    def test_nothing_is_spelled_in_numbers(self):
        for rel in (*DOCS, SELF):
            with self.subTest(rel):
                self.assertEqual(spelled_in_numbers(read(rel)), [])

    def test_no_address_home_folder_or_mail(self):
        for rel in DOCS:
            with self.subTest(rel):
                self.assertEqual(private_details(read(rel)), [])


class Links(unittest.TestCase):
    def test_every_link_leads_somewhere(self):
        for rel in DOCS:
            with self.subTest(rel):
                self.assertEqual(link_problems(rel, read(rel)), [])

    def test_highlights_link_to_the_guides(self):
        page = read(HIGHLIGHTS)
        for guide in ("FONT-STUDIO.md", "ICONS-4K.md", "SECURITY-V2.md", "SHIELD-DAEMON.md", "PHONE-ORGANIZER.md", "ISO.md", "ASSET-LICENCES.md", "../LICENSE"):
            self.assertIn(f"]({guide})", page)


class TheInternet(unittest.TestCase):
    def test_the_guide_names_what_is_contacted(self):
        files = [f for f in tree() if f.startswith(SHIPPED) and not NOT_A_PROGRAM.search(f) and (REPO / f).is_file()]
        contacted = set().union(*(hosts((REPO / f).read_text(encoding="utf-8", errors="replace"), f.endswith((".qml", ".js"))) for f in files))
        self.assertTrue({"docker.io", "registry.fedoraproject.org", "forcesafesearch.google.com", "imap.gmail.com"} <= contacted)
        privacy = read("docs/USER-GUIDE.md").split("\n## Privacy\n")[1].split("\n## ")[0]
        self.assertEqual(host_problems(set(HOST.findall(privacy)), contacted, set(PACKAGED)), [])
        self.assertIn("**your place is looked up from your internet address**", flat(privacy))
        self.assertIn(ACCOUNTS, flat(privacy))
        gone = {h for group in NOT_CONTACTED.values() for h in group} - contacted
        self.assertEqual(sorted(gone), [], "in NOT_CONTACTED, and no longer in the source")

    def test_the_guide_says_when_the_earth_is_asked_for(self):
        """The lock screen draws these pictures, and so does whatever else holds a LockEarth."""
        users = sorted(p.name for p in (REPO / "quickshell").glob("*.qml") if re.search(r"^\s*LockEarth \{", p.read_text(encoding="utf-8"), re.M))
        self.assertEqual(users, EARTH, "say in the guide's Privacy section where else the pictures are fetched")
        self.assertIn("while the screen is locked and while Settings ▸ **Lock screen** shows its preview", flat(read("docs/USER-GUIDE.md")))

    def test_the_bundled_services_are_there(self):
        for host, (rel, needle) in PACKAGED.items():
            with self.subTest(host):
                self.assertIn(needle, read(rel))


class TheHighlights(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.page = read(HIGHLIGHTS)
        cls.flat = flat(cls.page)

    def test_wallpapers(self):
        offered = [ln.strip() for ln in read("quickshell/wallpaper-set.list").splitlines() if re.match(r"nyxus-.*-4k$", ln.strip())]
        self.assertEqual(len(offered), 12)
        self.assertIn("**Twelve new wallpapers**, each 3840×2400", self.flat)
        for name in offered:
            with self.subTest(name):
                self.assertEqual(struct.unpack(">II", (REPO / f"hypr/walls/{name}.png").read_bytes()[16:24]), (3840, 2400))

    def test_screensavers(self):
        found = savers()
        in_shell = re.search(r"styleIds: \[(.*?)\]", read("quickshell/Screensaver.qml"), re.S).group(1)
        self.assertEqual(re.findall(r'"([a-z-]+)"', in_shell), list(found))
        self.assertEqual(len(found), 2)
        names = list(found.values())
        new = [n for n in names if n != "Classic Headliner Sky"]
        self.assertEqual(len(new), 1)
        self.assertIn("**A new screensaver:** " + new[0] + ",", self.flat)
        self.assertIn("still there as Classic Headliner Sky.", self.flat)

    def test_icons(self):
        def drawn(folder: str) -> int:
            return sum(not p.is_symlink() for p in (REPO / "icons/nyxus-4k" / folder).rglob("*.svg"))
        self.assertIn(f"{drawn('scalable')} icons for apps", self.flat)
        self.assertIn(f"{drawn('symbolic')} one-colour versions", self.flat)

    def test_icons_are_the_default(self):
        for rel in ("gtk-3.0/settings.ini", "gtk-4.0/settings.ini"):
            self.assertRegex(read(rel), r"(?m)^gtk-icon-theme-name=nyxus-4k$")
        for rel in ("qt5ct/qt5ct.conf", "qt6ct/qt6ct.conf"):
            self.assertRegex(read(rel), r"(?m)^icon_theme=nyxus-4k$")

    def test_font_presets(self):
        names = list(presets().values())
        self.assertEqual(len(names), 4)
        self.assertIn("four presets for how sharply they are drawn: " + ", ".join(names[:-1]) + " and " + names[-1] + ".", self.flat)

    def test_clean_mode_lasts_a_minute(self):
        seconds = number(read("bin/nyxus-clean-mode"), r"^DEFAULT_S, MIN_S, MAX_S = (\d+)")
        self.assertIn(f"off for {seconds} seconds", self.flat)

    def test_game_mode_key(self):
        self.assertRegex(read("hypr/hyprland.conf"), re.compile(r"^bind = \$mod ALT, G, exec, \S*nyxus-gamemode toggle", re.M))
        self.assertIn("Game Mode (Super+Alt+G)", self.flat)

    def test_nothing_old_is_called_new(self):
        self.assertEqual(old_news(self.page), [])

    def test_against_version_1_0(self):
        built = next(r["image"]["commit"] for r in json.loads(read("docs/release.json"))["releases"] if r["version"] == "1.0.0")

        def then(rel: str) -> str | None:
            r = subprocess.run(["git", "-C", str(REPO), "show", f"{built}:{rel}"], capture_output=True)
            return r.stdout.decode("utf-8", "replace") if r.returncode == 0 else None
        if then("README.md") is None:
            self.skipTest(f"commit {built} is not here, so nothing was compared with version 1.0")
        for rel, word in NEW:
            with self.subTest(rel):
                self.assertTrue((REPO / rel).is_file(), "not in the tree")
                if word:
                    self.assertIn(word, read(rel))
                    self.assertNotIn(word, then(rel) or "", "version 1.0 had it")
                else:
                    self.assertIsNone(then(rel), "version 1.0 had it")
        for rel, word in NOT_NEW.values():
            with self.subTest(rel):
                self.assertIn(word, then(rel) or "", "version 1.0 did not have it, so the page may call it new")

    def test_screen_capture_is_not_called_a_wall(self):
        """A program on this list can be started by any other, so the page may not say that every program has to ask."""
        listed = re.findall(r"^permission = /usr/bin/([\w-]+), screencopy, allow", read("hypr/hyprland.conf"), re.M)
        self.assertTrue({"grim", "wf-recorder"} <= set(listed), listed)
        self.assertIn("This is not a wall. The list holds the screenshot and recording tools that Nyxus uses, and other programs can start those.", self.flat)

    def test_gestures(self):
        slots = re.findall(r'key: "touchpad_gesture_\w+".*?fingers: (\d).*?dir: "(\w+)"', read("quickshell/HyprApply.qml"))
        self.assertEqual(sorted(slots), sorted([("3", "horizontal"), ("3", "up"), ("3", "down"), ("4", "horizontal"), ("4", "pinch")]))
        self.assertIn("New are three fingers up for Task View, three down for the desktop, four sideways for the next workspace, and a four-finger "
                      "pinch for Start. These are off until you switch them on.", self.flat)
        self.assertEqual(re.findall(r"^\s*gesture = (.*?)\s*$", read("hypr/hyprland.conf"), re.M), ["3, horizontal, workspace"])

    def test_no_password_for_four_things(self):
        policy = read("polkit/actions/com.nyxus.hwcaps.policy")
        free = [a for a, body in re.findall(r'<action id="com\.nyxus\.hwcaps\.([\w-]+)">(.*?)</action>', policy, re.S) if "<allow_active>yes<" in body]
        self.assertEqual(sorted(free), ["backlight", "fan", "kbd-led", "platform-profile"])
        self.assertIn("Brightness, keyboard light, power profile and fan need none while you are signed in at the computer.", self.flat)

    def test_what_starts_the_guardian(self):
        """Its unit and the preset, and the page says so."""
        starts = [f for f in tree() if f.startswith(("systemd/", "hypr/", "iso-builder/profile/")) and (REPO / f).is_file()
                  and "nyxus-shieldd" in (REPO / f).read_text(encoding="utf-8", errors="replace")]
        self.assertEqual(sorted(starts), ["systemd/user-preset/80-nyxus.preset", "systemd/user/nyxus-shieldd.service"])
        self.assertIn("It starts when you sign in.", self.flat)

    def test_no_count_of_findings(self):
        self.assertEqual([m.group(0) for m in RATED.finditer(self.flat)], [])

    def test_no_promise_of_automatic_updates(self):
        """Settings > Updates looks by itself, and installs only when asked."""
        self.assertNotRegex(self.flat, re.compile(r"automatic(?:ally)? updat|updates? (?:itself|automatically|by itself)", re.I))
        self.assertIn("Nothing installs by itself.", self.flat)

    def test_numbers_in_the_fixes(self):
        idle = read("hypr/hypridle.conf")
        screen, sleep = (number(idle, rf"^\${name} *= (\d+)") // 60 for name in ("battery_screen_off", "battery_sleep"))
        self.assertIn(f"the screen goes off after {screen} minutes and the computer sleeps after {sleep}.", self.flat)
        days = number(read("bin/nyxus-backup"), r"^HOLD_DAYS = (\d+)")
        self.assertIn(f"a file that is replaced is kept for {days} days", self.flat)

    def test_skies(self):
        skies = re.findall(r'"(\w+)"', re.search(r"var ATMOS = \[(.*?)\]", read("quickshell/WeatherModel.js"), re.S).group(1))
        self.assertEqual(skies, ["clear_day", "clear_night", "partly_cloudy", "overcast", "rain", "heavy_storm", "snow", "fog"])
        self.assertIn("a clear day, a clear night, broken clouds, overcast, rain, a storm, snow or fog", self.flat)

    def test_the_screensaver_is_found_by_search(self):
        """The page of Settings it is on has changed before, so the document names the search, and the search must find it."""
        self.assertIn("To choose one, open Settings and search for *screensaver*.", self.flat)
        self.assertRegex(read("quickshell/SettingsIndex.qml"), r'label: qsTranslate\("\w+", "Screensaver style"\)')

    def test_the_phone_button(self):
        self.assertIn("It has a button in Settings > Phone.", self.flat)
        self.assertIn("From an iPhone, an Android phone, a camera or a memory card", read("quickshell/SetPagePhone.qml"))

    def test_twelve_checks(self):
        layers = constant(read("bin/nyxus-shield"), "LAYERS")
        self.assertEqual((len(layers), sum(x[4] for x in layers)), (12, 100))
        self.assertIn("a score from 0 to 100 from twelve checks, such as the firewall, disk encryption and open ports", self.flat)
        self.assertTrue({"Firewall", "Disk encryption", "Open ports"} <= {x[1] for x in layers})

    def test_five_lockdown_measures(self):
        body = constant(read("bin/nyxus-shield"), "LOCKDOWN_BODY")
        plan = body.split("plan() {")[1].split("\n}")[0]          # what the script says it will do
        self.assertEqual(re.findall(r'^ *say " *(\d)\. ', plan, re.M), list("12345"))
        self.assertIn("a script with five measures", self.flat)
        for flag in ("--apply", "--undo"):
            self.assertIn(flag, body)

    def test_commands_exist(self):
        seen = commands(self.page)
        self.assertGreaterEqual(len(seen), 8)
        with tempfile.TemporaryDirectory() as home:
            env = {"PATH": os.environ.get("PATH", os.defpath), "HOME": home, "LANG": "C.UTF-8", "PYTHONDONTWRITEBYTECODE": "1"}
            for words in seen:
                with self.subTest(" ".join(words)):
                    program = REPO / "bin" / words[0]
                    self.assertTrue(program.is_file(), "no such program in the tree")
                    said = program.read_text(encoding="utf-8")
                    if "python" in said.splitlines()[0]:          # a shell tool is only read: a broken one could open a window
                        verb = words[1:2] if words[1:] and not words[1].startswith("-") else []
                        r = subprocess.run([sys.executable, "-I", str(program), *verb, "--help"], capture_output=True, text=True,
                                           timeout=60, env=env, cwd=home)
                        self.assertEqual(r.returncode, 0, r.stderr)
                        said = r.stdout
                    for option in [w for w in words[1:] if w.startswith("--")]:
                        self.assertIn(option, said)
                    for option, known in (("--preset", presets()), ("--style", savers())):
                        if option in words:
                            self.assertIn(words[words.index(option) + 1], known)


# ── and the checks themselves ────────────────────────────────────────────────────────────────────────────────────

class TheChecksCanFail(unittest.TestCase):
    MADE_UP = ("examplesurname", "exampletown")

    def test_stale_image_claims(self):
        for bad in ("There is no published ISO image yet.", "there is no published\nimage yet", "No image is published.", "The ISO has not been released.",
                    "The image isn't available.", "There is no confirmed download location", "The image is not yet published", "no public download yet"):
            self.assertTrue(stale_image_claims(bad), bad)
        for good in ("Version 1.0 is published.", "It is not in the image you can download.", "An image published without all four is published with less"):
            self.assertEqual(stale_image_claims(good), [], good)

    def test_private_words_come_from_the_environment_only(self):
        with mock.patch.dict(os.environ):
            for nothing in (None, "", "  "):
                os.environ.pop("NYX_PERSONAL_WORDS", None)
                if nothing is not None:
                    os.environ["NYX_PERSONAL_WORDS"] = nothing
                self.assertIsNone(personal_words())
            os.environ["NYX_PERSONAL_WORDS"] = "|".join(self.MADE_UP)
            for word in self.MADE_UP:
                self.assertEqual(private_words(f"one\ntwo {word.title()}\n", personal_words()), ["line 2: a private word"])

    def test_private_words(self):
        words = re.compile("|".join(self.MADE_UP), re.I)
        for word in self.MADE_UP:
            codes = [ord(c) for c in word]
            for how, bad in (("backwards", word[::-1]), ("in rot13", codecs.encode(word, "rot13")), ("in pieces", f'"{word[:5]}" + "{word[5:]}"'),
                             ("in character codes", ", ".join(map(str, codes))), ("in hex", word.encode().hex()), ("in hex", word.encode().hex(" ")),
                             ("in hex", "".join(f"\\x{c:02x}" for c in codes)), ("in base64", base64.b64encode(word.encode()).decode()),
                             ("in base64", base64.urlsafe_b64encode(word.encode()).decode().rstrip("="))):
                self.assertEqual(private_words(f"x = {bad}\n", words), [f"a private word {how}"], bad)
        self.assertEqual(private_words("Joseph Anthony wrote this example: a surname, a town, 12, 21, 100 and 3840.", words), [])

    def test_spelled_in_numbers(self):
        for word in self.MADE_UP:
            for between in (", ", " ", ",\n    "):
                self.assertEqual(spelled_in_numbers(f"one\n({between.join(str(ord(c)) for c in word)})"), [f"line 2: {len(word)} numbers that spell letters"])
        self.assertEqual(spelled_in_numbers("2026-12-22, 100, 110, 120 px, 1.0, 2.004, 3.012, 4.028, 12, 34, 56, 78, 90"), [])

    def test_private_details(self):
        for bad in ("ssh 100.64.0.1", "at 192.168.0.1", "10.0.0.1", "/home/somebody/x", "write to a.b@example.org"):
            self.assertEqual(len(private_details(bad)), 1, bad)
        self.assertEqual(private_details("~/Pictures, /home/you, version 2026.12.20, 0.56.2, @ 165 Hz"), [])

    def test_packages(self):
        rows = "| `packaging/nyxus-apps`, `nyxus-shell` | x | Yes. |\n| `packaging/nyxus-hyprland056` | x | **Incomplete.** |\n"
        good, full = f"license=('{GPL}')\nnyxus_license\n", "license=('BSD-3-Clause' 'LGPL-3.0-only' 'MIT' 'GPL-3.0-or-later')"
        self.assertEqual(package_problems("nyxus-shell", good, rows), [])
        self.assertTrue(package_problems("nyxus-shell", good.replace(GPL, "MIT"), rows))
        self.assertTrue(package_problems("nyxus-shell", good.replace("nyxus_license", ""), rows))
        walls = "| `packaging/nyxus-apps`, `nyxus-wallpapers` | x | Yes. |\n"
        self.assertEqual(package_problems("nyxus-wallpapers", f"license=('{GPL}' '{ART}')\nnyxus_license\n", walls), [])
        self.assertTrue(package_problems("nyxus-wallpapers", good, walls))
        self.assertTrue(package_problems("nyxus-shell", good.replace(GPL, "custom:Nyxus"), rows))
        self.assertTrue(package_problems("brand-new", good, rows))
        self.assertEqual(package_problems(PIN_PACKAGE, "license=(BSD-3-Clause)", rows), [])
        self.assertTrue(package_problems(PIN_PACKAGE, full, rows), "a completed tag with the old row")
        self.assertEqual(package_problems(PIN_PACKAGE, full, rows.replace("**Incomplete.**", "Yes.")), [])
        self.assertTrue(package_problems(PIN_PACKAGE, "license=(MIT)", rows))

    def test_licences(self):
        for bad in ("| x | MIT (own) |", "Your contributions are licensed under the MIT license", "SPDX-License-Identifier: MIT", "GPL-3.0-only", "SPDX-License-Identifier: LicenseRef-Nyxus-Proprietary"):
            self.assertTrue(licence_problems(bad), bad)
        self.assertEqual(licence_problems("cava is MIT. LGPL-3.0-only. SPDX-License-Identifier: GPL-3.0-or-later"), [])

    def test_records(self):
        files = ["a/one.png", "b/c/two.wav", f"{PIN}/bin/Hyprland"]
        self.assertEqual(record_problems("| `a/{one}.png` (was `x/one.png`) | OK |\n| `b/c/` | OK |\n| `bin/Hyprland` | OK |\n| `d/` | Gone from the tree |", files), [])
        for bad in ("| `a/three.png` | OK |", "| `b/*.png` | OK |", "| `b/c/` | Gone from the tree |", "| `d/` | OK |", "| `a/{one,two}.png` | OK |"):
            self.assertEqual(len(record_problems(bad, files)), 1, bad)

    def test_hashes(self):
        bad = {"s/x.frag": "p = fract(p * 0.1031);"}
        self.assertEqual(len(uncredited_hashes(bad, "")), 1)
        row, credited = "| `s/x.frag` | its header does not name him yet |", {"s/x.frag": "// David Hoskins\nfract(p * .1031)"}
        self.assertEqual(uncredited_hashes(bad, row), [])
        self.assertEqual(uncredited_hashes(credited, ""), [])
        self.assertEqual(len(uncredited_hashes(credited, row)), 1)

    def test_hosts(self):
        self.assertEqual(hosts('"https://api.site.org/v1?x" http://dav.example.com https://a.invalid/ https://$X/'), {"api.site.org"})
        for bad in ('[x]="docker.io/library/x:1"', "podman pull quay.io/some/thing", 'IMAGE=ghcr.io/x/y', 'run("registry.site.org/x:latest")', "'ghcr.io'",
                    "ping -c1 site.org", 'getaddrinfo("strict.site.com", 443)', '"imap": ["imap.site.com", 993]', "nc relay.site.io:443",
                    "docker://ghcr.io/x", "rsync://mirror.site.org/x", "https://me@cloud.site.net/x"):
            self.assertEqual(len(hosts(bad)), 1, bad)
        for good in ("# see docker.io/library/x and site.org", "  // site.org", "a.is_file()", "x.in y.me", "import os.path", "site.org.uk2",
                     "com.nyxus.hwcaps", "org.freedesktop.portal", "/usr/share/site.org/x", "someone@site.org", "read('weather.conf')", "shell.qml/x"):
            self.assertEqual(hosts(good), set(), good)
        self.assertEqual(hosts('if (win.net && a.com) go("site.org", `ghcr.io/x`)', script=True), {"site.org", "ghcr.io"})
        self.assertEqual(len(host_problems(set(), hosts('"docker.io/library/x"'), set())), 1, "a registry that the guide leaves out")
        self.assertEqual(HOST.findall("`api.site.org`, `weather-io.py`, `nyxus-doh`, `weather.conf`"), ["api.site.org"])
        self.assertEqual(host_problems({"a.org", "p.org"}, {"a.org", "www.w3.org"}, {"p.org"}), [])
        for named, contacted, packaged in ((set(), {"a.org"}, set()), (set(), set(), {"p.org"}), ({"a.org"}, set(), set()), ({"www.w3.org"}, {"www.w3.org"}, set())):
            self.assertEqual(len(host_problems(named, contacted, packaged)), 1)

    def test_old_news(self):
        for bad in ("**Alt+Tab** shows live pictures", "Press Super and an arrow\nkey", "pick one of six layouts", "opens with Super+V", "The next 48 hours",
                    "Three fingers sideways is on", "**Five screensavers:**", "holds notifications back"):
            self.assertEqual(len(old_news(bad)), 1, bad)
        self.assertEqual(old_news("A new screensaver. Three fingers up for Task View. Game Mode (Super+Alt+G)."), [])

    def test_counts_of_findings(self):
        for bad in ("These 26 problems are fixed", "two were rated critical", "26 fixes", "two of them critical", "23 high findings"):
            self.assertTrue(RATED.search(bad), bad)
        for good in ("121 icons", "a file that is replaced is kept for 30 days", "high-contrast"):
            self.assertIsNone(RATED.search(good), good)

    def test_links(self):
        md = "# A title: x & y\n[ok](#a-title-x--y) [ok](ISO.md) `[not](a-link)`\n"
        self.assertEqual(link_problems(HIGHLIGHTS, md), [])
        for bad in ("[x](NOPE.md)", "[x](#nope)", "[x](ISO.md#nope)", "[x](http://example.org)", "[x](../../outside)", "[x](/etc/passwd)"):
            self.assertEqual(len(link_problems(HIGHLIGHTS, bad)), 1, bad)


if __name__ == "__main__":
    unittest.main()
