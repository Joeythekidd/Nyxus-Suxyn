#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
"""Check the public pages against the tree and the release, and fill in what is known only after the bake.

docs/release.json is the one place that holds the facts of an image: its name, date, size, checksum, commit, package
count and address, and the address of the update channel. Nobody types those into a page. A page has marked blocks,

    <!-- release:image -->  ...  <!-- /release:image -->

and this script writes what stands between the marks.

    tools/check-public-pages.py                  check the pages (before the bake: the open facts are listed, not failed)
    tools/check-public-pages.py --release        the last check before publishing: open facts and old pictures fail too
    tools/check-public-pages.py --fill IMAGE.iso --url https://host/v2.0.0 [--channel 'https://host/repo/$arch'] [--date YYYY-MM-DD]
                                                 read IMAGE.iso and its .buildinfo and .sha256, write docs/release.json,
                                                 write every block. --date is the day of the release (today without it).
                                                 Single quotes around the channel: in double quotes the shell takes $arch away.
    tools/check-public-pages.py --write          write the blocks again from docs/release.json, and the counts
                                                 (Settings pages, apps, icons, ...) from the tree
    tools/check-public-pages.py --pictures       list every picture and clip: retake it, or still good

What a check fails on:
  release    docs/release.json is not whole, or a block is not what the file gives
  typed      an image name, a checksum, an image's commit or its size typed on a page by hand
  version    a page that names a version that is neither this one nor an earlier one
  count      a number of pages, apps, widgets, wallpapers, icons, screensavers, tests or shader files that the tree does not have
  link       a local link, picture or #anchor that leads nowhere, or into a folder the public repository does not carry; the
             same for a link to a file of this repository on github.com; and a web page that links to a .md file beside it:
             the web site sends those as plain text, so the link has to go to the file on github.com
  picture    a picture or clip that docs/PICTURES.md does not list, or a row of it without its file or its sources;
             with --release also one that is older than what it shows

A picture is older than what it shows when a commit that changed one of its sources is not part of the history that the
picture was committed on. Times are not compared: a branch that is merged late carries an early date.

Exit code: 0 all well, 1 a check failed, 2 the script could not do its work. It goes online for nothing.
"""
from __future__ import annotations

import argparse
import datetime
import hashlib
import html
import json
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.parse import unquote

FACTS = "docs/release.json"
PICTURES = "docs/PICTURES.md"
NOTES = "iso-builder/RELEASE-NOTES.md"

# The pages a visitor is led to. Their links, counts, versions and blocks are held here.
PAGES = (
    "README.md", "CHANGELOG.md", "CONTRIBUTING.md", "SECURITY.md", "docs/index.html", "docs/details/index.html", "docs/help/index.html", "docs/security/index.html",
    "docs/built/index.html", "docs/news/index.html", "docs/story/index.html",
    "docs/control-hub/index.html", "docs/pocket/index.html", "docs/craft/glass-and-swirls.html", "docs/craft/living-sky-and-4k.html",
    "docs/craft/safety-and-architecture.html", "docs/craft/window-craft-and-settings.html", "docs/ASSET-LICENCES.md",
    "docs/ASSET-MANIFEST.md", "docs/BUILDING.md", "docs/DESIGN-GUIDE.md", "docs/FONT-STUDIO.md", "docs/ICONS-4K.md",
    "docs/ISO.md", "docs/PHONE-ORGANIZER.md", "docs/PICTURES.md", "docs/RELEASING.md", "docs/SECURE-BOOT.md",
    "docs/SECURITY-V2.md", "docs/SHIELD-DAEMON.md", "docs/TEST-MATRIX.md", "docs/UPGRADING.md", "docs/USER-GUIDE.md",
    "docs/V2-HIGHLIGHTS.md", "docs/dev/BUILDING.md", "docs/dev/REPO-OVERVIEW.md",
)
# These carry blocks, and must: a page that lost its marks would keep its old facts for ever.
BLOCKS = {
    "README.md": ("image", "check", "tool", "write"),
    "CHANGELOG.md": ("date",),
    "docs/ISO.md": ("image", "previous"),
    "docs/index.html": ("image-html", "files-html", "check-html", "sum-html", "write-html"),
    "docs/UPGRADING.md": ("channel",),
}
# The guide is baked into the image, as a PDF. A fact that is known only after the bake can never be in it.
NO_BLOCKS = ("docs/USER-GUIDE.md",)
# Folders the public repository does not carry: a link into one of them is dead for a visitor.
HELD_BACK = ("personal", "machines", "legacy", "ledger-src", "portals", "archive")

IMAGE_KEYS = ("date", "name", "size_bytes", "sha256", "commit", "package_list", "url", "released")
NAME = re.compile(r"nyxus-suxyn-(\d{4}\.\d{2}\.\d{2}(?:\.\d+)?)-x86_64\.iso")
SHAPE = {"date": r"\d{4}\.\d{2}\.\d{2}(\.\d+)?", "name": NAME.pattern, "sha256": r"[0-9a-f]{64}", "commit": r"[0-9a-f]{40}|[0-9a-f]{8}",
         "url": r"https://[^\s\"'<>]+[^/\s\"'<>]", "released": r"\d{4}-\d{2}-\d{2}"}
# pacman puts the kind of computer in the place of $arch; without that last part the address leads nowhere
CHANNEL = r"https://[^\s\"'<>|&\\]+/(?:\$arch|x86_64)"
OURS = re.compile(r"https://github\.com/Joeythekidd/Nyxus-Suxyn/(?:blob|raw|tree)/main/([^\s?]+)")
SPAN = re.compile(r"<!-- release:([a-z-]+) -->(.*?)<!-- /release:\1 -->", re.S)
OPEN = "The image of version {v} is not published yet. Its name, size, checksum and links are written here when it is."

WORDS = ("zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen "
         "eighteen nineteen twenty").split()


class Trouble(Exception):
    """The script cannot go on; the message says why."""


# ── the facts ───────────────────────────────────────────────────────────────────────────────────────────────────────────


def load(root: Path) -> dict:
    try:
        facts = json.loads((root / FACTS).read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        raise Trouble(f"{FACTS}: {e}") from None
    if not isinstance(facts, dict):
        raise Trouble(f"{FACTS} is not an object")
    return facts


def image_of(facts: dict, version: str) -> dict | None:
    """The image of a version, or None while it is open."""
    for rel in facts.get("releases", []):
        if rel.get("version") == version:
            return rel.get("image")
    return None


def fact_problems(facts: dict) -> list[str]:
    out = []
    rels = facts.get("releases")
    if not isinstance(rels, list) or not rels or any(not isinstance(r, dict) for r in rels):
        return ["it has no list of releases"]
    versions = [r.get("version") for r in rels]
    if any(not re.fullmatch(r"\d+\.\d+\.\d+", str(v)) for v in versions) or len(set(versions)) != len(versions):
        out.append(f"the versions are not MAJOR.MINOR.PATCH, each once: {versions}")
    elif versions != sorted(versions, key=lambda v: [int(x) for x in v.split(".")], reverse=True):
        out.append(f"the releases are not newest first: {versions}")
    if facts.get("version") != versions[0]:
        out.append(f"\"version\" is {facts.get('version')}, the newest release is {versions[0]}")
    if not re.fullmatch(r"[0-9A-F]{40}", str(facts.get("signing_key"))):
        out.append("\"signing_key\" is not a fingerprint")
    channel = facts.get("channel")
    if channel is not None and not re.fullmatch(CHANNEL, str(channel)):
        out.append(f"\"channel\" is not an https address that ends in /$arch or /x86_64: {channel} (on the command line, put it in single quotes)")
    for r in rels:
        img = r.get("image")
        if img is None:
            if r is not rels[0]:
                out.append(f"{r.get('version')} has no image, and only the newest release may be open")
            continue
        for key in IMAGE_KEYS:
            val = img.get(key)
            if key in ("size_bytes", "package_list"):
                if not isinstance(val, int) or isinstance(val, bool) or val <= 0:
                    out.append(f"{r['version']}: {key} is {val!r}")
            elif not re.fullmatch(SHAPE[key], str(val)):
                out.append(f"{r['version']}: {key} is {val!r}")
        if not out and NAME.fullmatch(img["name"]).group(1) != img["date"]:
            out.append(f"{r['version']}: the name {img['name']} does not carry the date {img['date']}")
    return out


def gib(size: int) -> str:
    return f"{size / 2**30:.1f}"


# ── what stands in the blocks ───────────────────────────────────────────────────────────────────────────────────────────


def render(facts: dict) -> dict[str, str]:
    """Every block, by name. A block that is a paragraph of its own starts and ends with a line break; "date" is inside a line."""
    v = facts["version"]
    img = image_of(facts, v)
    key = facts["signing_key"]
    name = img["name"] if img else "nyxus-suxyn-<date>-x86_64.iso"
    in_html = html.escape(name)
    out = {
        "check": f"\n```bash\nsha256sum -c {name}.sha256      # integrity\ngpg --import nyxus-signing.asc      # once\n"
                 f"gpg --fingerprint {key} # must match a fingerprint you got from a second source\n"
                 f"gpg --verify {name}.sig {name}\n```\n",
        "tool": f"\n```bash\ngpg --import packaging/keys/nyxus-signing.asc   # once\nbin/nyxus-iso-verify path/to/{name}\n```\n",
        "write": f"\n```bash\nsudo dd if={name} of=/dev/sdX bs=4M conv=fsync oflag=direct status=progress\n```\n",
        "check-html": f"\n    <pre><code>sha256sum -c {in_html}.sha256\ngpg --import nyxus-signing.asc\ngpg --fingerprint {key}\n"
                      f"gpg --verify {in_html}.sig {in_html}</code></pre>\n    ",
        "write-html": f"\n    <pre><code>sudo dd if={in_html} of=/dev/sdX bs=4M conv=fsync oflag=direct status=progress</code></pre>\n    ",
        "date": f"({img['released']})" if img else "(not released yet)",
    }
    if img:
        url = f"{img['url']}/{name}"
        size = f"{img['size_bytes']:,}"
        out["image"] = (
            f"\nVersion {v} is the signed image `{name}`: {gib(img['size_bytes'])} GiB ({size} bytes), built from commit "
            f"`{img['commit'][:8]}` with {img['package_list']} packages on its list.\n\n| File | |\n|---|---|\n"
            f"| [`{name}`]({url}) | the image |\n| [`.sha256`]({url}.sha256), [`.b2`]({url}.b2) | checksums |\n"
            f"| [`.sig`]({url}.sig) | the signature |\n| [`.buildinfo`]({url}.buildinfo) | how it was made |\n\nSHA-256: `{img['sha256']}`\n")
        out["image-html"] = (
            f"\n    <div class=\"note\">\n      <b>Version {v}, image <code>{img['date']}</code>.</b>\n      <a href=\"{url}\">{name}</a>,\n"
            f"      {gib(img['size_bytes'])}&nbsp;GiB, for x86-64 PCs. It is signed.\n    </div>\n    ")
        out["files-html"] = (
            f"\n    <p class=\"sub\">\n      The files beside it:\n      <a href=\"{url}.sha256\">.sha256</a>,\n      <a href=\"{url}.sig\">.sig</a>,\n"
            f"      <a href=\"{url}.b2\">.b2</a> (a second checksum) and\n      <a href=\"{url}.buildinfo\">.buildinfo</a> (how the image was made).\n    </p>\n    ")
        out["sum-html"] = f"The SHA-256 is <code class=\"long\">{img['sha256']}</code>."
    else:
        said = OPEN.format(v=v)
        out["image"] = f"\n{said}\n"
        out["image-html"] = f"\n    <div class=\"note\">\n      {said}\n    </div>\n    "
        out["files-html"] = "\n    "
        out["sum-html"] = "The SHA-256 is written here when the image is published."
    old = facts["releases"][1] if len(facts["releases"]) > 1 else None
    if old:
        o = old["image"]
        # an image that was taken down ("withdrawn": the day) is named without a link
        shown = f"`{o['name']}`" if o.get("withdrawn") else f"[`{o['name']}`]({o['url']}/{o['name']})"
        gone = f"It was withdrawn on {o['withdrawn']} and can no longer be downloaded: {o['why']} " if o.get("withdrawn") else ""
        out["previous"] = (
            f"\nVersion {old['version']} was the image {shown}: {gib(o['size_bytes'])} GiB ({o['size_bytes']:,} bytes), built from commit "
            f"`{o['commit'][:8]}` with {o['package_list']} packages on its list. {gone}SHA-256: `{o['sha256']}`\n")
    else:
        out["previous"] = "\nThere is no earlier image.\n"
    ch = facts.get("channel")
    if ch:
        out["channel"] = (
            "\n```bash\n"
            "sudo cp --update=none /etc/pacman.conf /etc/pacman.conf.before-nyxus   # a copy to go back to\n"
            "sudo sed -i -e 's|^#\\[nyxus\\]$|[nyxus]|' \\\n"
            "  -e 's|^#SigLevel = Required DatabaseRequired$|SigLevel = Required DatabaseRequired|' \\\n"
            f"  -e 's|^#Server = NYXUS_CHANNEL_SERVER$|Server = {ch}|' /etc/pacman.conf\n"
            "pacman-conf --repo=nyxus   # shows the address, and that signatures are required\n"
            "```\n")
    else:
        out["channel"] = "\nThe address of the update channel is not published yet. The commands are written here when it is.\n"
    return out


def with_blocks(text: str, blocks: dict[str, str]) -> str:
    return SPAN.sub(lambda m: f"<!-- release:{m.group(1)} -->{blocks[m.group(1)]}<!-- /release:{m.group(1)} -->" if m.group(1) in blocks else m.group(0), text)


def block_problems(rel: str, text: str, blocks: dict[str, str]) -> list[str]:
    out = []
    there = [m.group(1) for m in SPAN.finditer(text)]
    if len(re.findall(r"<!-- /?release:[a-z-]+ -->", text)) != 2 * len(there):
        out.append(f"{rel}: a release mark has no partner")
    if rel in NO_BLOCKS and there:
        out.append(f"{rel}: it is baked into the image, so it cannot hold a fact that is known after the bake: {there}")
    out += [f"{rel}: the block release:{n} is gone" for n in BLOCKS.get(rel, ()) if n not in there]
    for m in SPAN.finditer(text):
        if m.group(1) not in blocks:
            out.append(f"{rel}: there is no block called release:{m.group(1)}")
        elif m.group(2) != blocks[m.group(1)]:
            out.append(f"{rel}: the block release:{m.group(1)} is not what {FACTS} gives (run --write)")
    return out


def typed_problems(rel: str, text: str, facts: dict) -> list[str]:
    """Facts of an image outside the blocks. CHANGELOG.md and the release notes tell the history: there they must be true, not absent."""
    rest = SPAN.sub(" ", text)
    images = [r["image"] for r in facts["releases"] if r.get("image")]
    out = []
    if rel in ("CHANGELOG.md", NOTES):
        known = {i["name"] for i in images}
        sums = {i["sha256"] for i in images}
        out += [f"{rel}: names an image that {FACTS} does not know: {n.group(0)}" for n in NAME.finditer(rest) if n.group(0) not in known]
        out += [f"{rel}: gives a checksum that {FACTS} does not know: {s[:16]}..." for s in set(re.findall(r"\b[0-9a-f]{64}\b", rest)) if s not in sums]
        return out
    out += [f"{rel}: the image name {n} is typed by hand; it belongs in a block" for n in sorted({m.group(0) for m in NAME.finditer(rest)})]
    for i in images:
        hand = [w for w in (i["sha256"], f"{i['size_bytes']:,}", str(i["size_bytes"]), i["date"]) if w in rest]
        hand += [i["commit"][:8]] if re.search(rf"\b{i['commit'][:8]}", rest) else []
        out += [f"{rel}: {w} belongs to an image and is typed by hand; it belongs in a block" for w in hand]
    return out


def version_problems(rel: str, text: str, facts: dict) -> list[str]:
    ok = {r["version"] for r in facts["releases"]}
    ok |= {v[:-2] for v in ok if v.endswith(".0")}
    gap = r"(?:&nbsp;|\s)+"
    num = r"(\d+\.\d+(?:\.\d+)?)(?![\w.]*\d)"
    # "Licence, Version 1.1" is a licence's; "the 3.4 seconds" is no version
    said = re.findall(rf"\bNyxus{gap}Suxyn{gap}v?{num}", text) + re.findall(rf"(?<!Licen[cs]e, )\b[Vv]ersion{gap}{num}", text)
    said += re.findall(rf"\bthe{gap}{num}{gap}image\b", text)
    return [f"{rel}: names version {v}, and {FACTS} knows {', '.join(sorted(ok))}" for v in sorted(set(said) - ok)]


# ── what is counted in the tree ─────────────────────────────────────────────────────────────────────────────────────────


def git(root: Path, *args: str) -> str | None:
    try:
        run = subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True)
    except OSError:
        return None
    return run.stdout if run.returncode == 0 else None


def tracked(root: Path) -> list[str]:
    listed = git(root, "ls-files", "-z", "--cached", "--others", "--exclude-standard")
    if listed:
        return sorted({n for n in listed.split("\0") if n and (root / n).is_file()})
    return sorted(str(p.relative_to(root)) for p in root.rglob("*") if p.is_file() and ".git" not in p.parts)


def png_size(path: Path) -> tuple[int, int]:
    head = path.read_bytes()[:24]
    return (int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")) if head[:8] == b"\x89PNG\r\n\x1a\n" else (0, 0)


def counts(root: Path) -> dict[str, int]:
    def read(rel: str) -> str:
        return (root / rel).read_text(encoding="utf-8")

    rows = re.findall(r'\{\s*key:\s*"[a-z0-9_-]+"([^}]*)\}', read("quickshell/SettingsCatalog.qml"), flags=re.S)
    apps = {m.group(1).strip() for f in (root / "applications").glob("nyxus-*.desktop")
            if (m := re.search(r"^Name=(.+)$", f.read_text(encoding="utf-8"), flags=re.M))} - {"Start"}
    walls = [ln.strip() for ln in read("quickshell/wallpaper-set.list").splitlines() if ln.strip() and not ln.startswith("#")]
    # a link gives an icon a second name; it is not a second drawing
    icons = [n for n in tracked(root) if n.startswith("icons/nyxus-4k/") and n.endswith(".svg") and not (root / n).is_symlink()]
    symbolic = [n for n in icons if n.endswith("-symbolic.svg")]
    styles = re.search(r"^SAVER_STYLES=\((.*?)^\)", read("bin/nyxus-screensaver"), flags=re.S | re.M)
    return {
        "Settings pages": sum(1 for r in rows if not re.search(r"\bdev:\s*true", r)),
        "apps": len(apps),
        "widgets": len(re.findall(r'\{ slug: "[a-z]+", title: qsTr\("', read("quickshell/SetPageWidgets.qml"))),
        "wallpapers": len(walls),
        "4K wallpapers": sum(1 for w in walls if png_size(root / "hypr/walls" / f"{w}.png") == (3840, 2400)),
        "colour icons": len(icons) - len(symbolic),
        "one-colour icons": len(symbolic),
        "icon files": len(icons),
        "screensaver styles": len(re.findall(r'^ *"[a-z0-9-]+\|', styles.group(1), flags=re.M)) if styles else 0,
        "listed packages": sum(1 for ln in read("iso-builder/packages.x86_64").splitlines() if ln.strip() and not ln.lstrip().startswith("#")),
    }


# How a page says a number of these. The first group is the number, as digits or as a word. Only words that can mean nothing else:
# "a column of three widgets" describes a picture, and --write must leave it alone.
NUM = r"(\d+|" + "|".join(WORDS[2:]) + r")"
SAYS = {
    "Settings pages": (r"\b(\d+) Settings pages\b", r"\bSettings \((\d+) pages\)", rf"\bSettings app with {NUM} pages\b", r"<b>(\d+)</b> Settings pages"),
    "apps": (rf"(?<!GTK )(?<!Qt )\b{NUM} (?:built-in )?apps\b(?! (?:have|got|with a))", r"<b>(\d+)</b> apps\b"),
    "widgets": (rf"\b{NUM} desktop widgets\b", rf"<h3>The {NUM} widgets\b"),
    "wallpapers": (rf"\b{NUM} come with the system\b", rf"\bThe {NUM} wallpapers are in\b"),
    "4K wallpapers": (rf"\b{NUM} (?:new )?4K wallpapers\b", rf"\b{NUM} new wallpapers\b"),
    "colour icons": (rf"\b{NUM}\s+icons\b(?= (?:for|of the))", r"\b(\d+) colour icons\b"),
    "one-colour icons": (rf"\b{NUM} one-colour versions\b", r"\b(\d+) (?:symbolic|one-colour) twins\b"),
    "icon files": (r"`icons/nyxus-4k/` \((\d+) SVG\b", r"\btwins\*\*: (\d+) SVG files\b"),
    "screensaver styles": (rf"\b{NUM} screensaver styles\b",),
}
# A sentence about an earlier release keeps its number: "the 1.0 image has five wallpapers".
MUST_SAY = {"docs/index.html": ("Settings pages", "apps", "widgets", "wallpapers", "4K wallpapers", "colour icons", "screensaver styles"),
            "docs/V2-HIGHLIGHTS.md": ("4K wallpapers", "colour icons", "one-colour icons"),
            "docs/ASSET-MANIFEST.md": ("colour icons", "one-colour icons", "icon files")}


def as_number(said: str) -> int:
    return int(said) if said.isdigit() else WORDS.index(said.lower())


def like(said: str, n: int) -> str:
    """n written the way `said` was: in digits, as a word, as a word with a capital."""
    if said.isdigit() or n >= len(WORDS):
        return str(n)
    return WORDS[n].capitalize() if said[0].isupper() else WORDS[n]


def older_part(rel: str, text: str) -> int:
    """Where the text about an earlier release starts (CHANGELOG.md: the second version heading)."""
    if rel != "CHANGELOG.md":
        return len(text)
    heads = [m.start() for m in re.finditer(r"^## \d", text, flags=re.M)]
    return heads[1] if len(heads) > 1 else len(text)


def said_counts(rel: str, text: str):
    end = older_part(rel, text)
    for what, patterns in SAYS.items():
        for p in patterns:
            # words break over a line, and a page writes a space as &nbsp;
            loose = re.sub(r"(?<!GTK)(?<!Qt) ", lambda _m: r"(?:\s|&nbsp;)+", p)
            for m in re.finditer(loose, text[:end], flags=re.I):
                yield what, m


def count_problems(rel: str, text: str, have: dict[str, int]) -> list[str]:
    out, told = [], set()
    for what, m in said_counts(rel, text):
        told.add(what)
        if as_number(m.group(1)) != have[what]:
            out.append(f"{rel}: says \"{' '.join(m.group(0).split())}\", the tree has {have[what]} {what}")
    out += [f"{rel}: no longer says how many {w} there are (or says it in words this script does not know)" for w in MUST_SAY.get(rel, ()) if w not in told]
    return out


def with_counts(rel: str, text: str, have: dict[str, int]) -> str:
    spans = {(m.start(1), m.end(1)): like(m.group(1), have[what]) for what, m in said_counts(rel, text) if as_number(m.group(1)) != have[what]}
    for (a, b), new in sorted(spans.items(), reverse=True):
        text = text[:a] + new + text[b:]
    return text


# ── links ───────────────────────────────────────────────────────────────────────────────────────────────────────────────


def anchors(rel: str, text: str) -> set[str]:
    ids = set(re.findall(r"\b(?:id|name)=\"([^\"]+)\"", text))
    if rel.endswith(".md"):
        seen: dict[str, int] = {}
        for head in re.findall(r"^#{1,6} +(.+?)\s*#*$", re.sub(r"^(```|~~~).*?^\1", "", text, flags=re.S | re.M), flags=re.M):
            head = re.sub(r"<!--.*?-->|<[^>]+>", "", head)
            head = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", head)
            slug = re.sub(r"[^\w\- ]", "", head.strip().lower()).replace(" ", "-")
            n = seen.get(slug, 0)
            seen[slug] = n + 1
            ids.add(slug if n == 0 else f"{slug}-{n}")
    return ids


def local_links(rel: str, text: str) -> list[str]:
    """The links into this repository: those without a host, and those to its files on github.com."""
    if rel.endswith(".md"):
        text = re.sub(r"^(```|~~~).*?^\1", " ", text, flags=re.S | re.M)
        found = re.findall(r"\]\(<?([^)\s>]+)>?(?: +\"[^\"]*\")?\)", text) + re.findall(r"^\[[^\]]+\]:\s+(\S+)", text, flags=re.M)
        found += re.findall(r"\b(?:href|src)=\"([^\"]+)\"", re.sub(r"`[^`\n]*`", " ", text))
    else:
        found = [html.unescape(x) for x in re.findall(r"\b(?:href|src|poster)=[\"']([^\"']+)[\"']", re.sub(r"<script\b.*?</script>", " ", text, flags=re.S))]
    return [x for x in dict.fromkeys(found) if OURS.fullmatch(x) or not re.match(r"[a-z][a-z0-9+.-]*:|//", x, flags=re.I)]


def link_problems(root: Path, rel: str, text: str) -> list[str]:
    out = []
    for link in local_links(rel, text):
        path, _, frag = link.partition("#")
        path = unquote(path.split("?")[0])
        on_github = OURS.fullmatch(path)
        if on_github:
            path = os.path.relpath(root / on_github.group(1), root / Path(rel).parent)
        elif rel.endswith(".html") and path.endswith(".md"):
            out.append(f"{rel}: {link} opens as plain text on the web site; link to the file on github.com")
        if path.startswith("/"):
            out.append(f"{rel}: {link} starts at the root of the web site, not of this repository")
            continue
        goal = Path(os.path.normpath(root / Path(rel).parent / path)) if path else root / rel
        if not goal.is_relative_to(root) or not goal.exists():
            out.append(f"{rel}: {link} leads nowhere")
            continue
        inside = goal.relative_to(root)
        if inside.parts and inside.parts[0] in HELD_BACK:
            out.append(f"{rel}: {link} leads into {inside.parts[0]}/, which the public repository does not carry")
        if goal.is_dir() and rel.endswith(".html") and not on_github:
            goal = goal / "index.html"
            if not goal.is_file():
                out.append(f"{rel}: {link} is a folder without a page")
                continue
        if frag and goal.is_file() and goal.suffix in (".md", ".html"):
            name = str(goal.relative_to(root))
            if unquote(frag) not in anchors(name, goal.read_text(encoding="utf-8")):
                out.append(f"{rel}: {link} names a place that is not on {name}")
    return out


# ── pictures ────────────────────────────────────────────────────────────────────────────────────────────────────────────


def picture_rows(text: str) -> dict[str, list[str]]:
    """docs/PICTURES.md: | `file` | what it must show | where | `source` `source` |  ->  file: sources."""
    rows = {}
    for ln in text.splitlines():
        cells = [c.strip() for c in ln.strip().strip("|").split("|")]
        if len(cells) == 4 and (m := re.fullmatch(r"`([\w.-]+\.(?:jpg|png|mp4))`", cells[0])):
            rows[m.group(1)] = re.findall(r"`([^`]+)`", cells[3])
    return rows


def matches(files: list[str], source: str) -> bool:
    if any(c in source for c in "*?["):
        return any(Path(f).match(source) for f in files)
    return source in files or any(f.startswith(source.rstrip("/") + "/") for f in files)


def picture_problems(root: Path, files: list[str]) -> list[str]:
    path = root / PICTURES
    if not path.is_file():
        return [f"{PICTURES} is not there"]
    rows = picture_rows(path.read_text(encoding="utf-8"))
    have = {Path(f).name for f in files if f.startswith("docs/assets/")}
    out = [f"{PICTURES}: docs/assets/{n} is not listed" for n in sorted(have - set(rows))]
    out += [f"{PICTURES}: lists {n}, which is not in docs/assets/" for n in sorted(set(rows) - have)]
    for name, sources in sorted(rows.items()):
        if not sources:
            out.append(f"{PICTURES}: {name} names no source")
        out += [f"{PICTURES}: {name} names {s}, which is not in the tree" for s in sources if not matches(files, s)]
    return out


def old_pictures(root: Path) -> list[str] | None:
    """The pictures that are older than what they show, each with one reason. None where there is no history to ask."""
    if (git(root, "rev-parse", "--is-shallow-repository") or "").strip() != "false":
        return None
    rows = picture_rows((root / PICTURES).read_text(encoding="utf-8")) if (root / PICTURES).is_file() else {}
    changing = [n[3:] for n in (git(root, "status", "--porcelain", "-z", "--no-renames") or "").split("\0") if n]

    def look(row: tuple[str, list[str]]) -> str | None:
        name, sources = row
        rel = f"docs/assets/{name}"
        if rel in changing:
            return None                                         # just taken, not committed yet
        taken = (git(root, "log", "-1", "--format=%H", "--", rel) or "").strip()
        if not taken:
            return None
        if any(matches(changing, s) for s in sources):
            return f"{name}: what it shows is being changed (not committed yet)"
        specs = [f":(glob){s}" if any(c in s for c in "*?[") else s for s in sources]
        # commits that changed a source and are not in the picture's own history
        since = [s for s in (git(root, "log", "--format=%h %cs", f"{taken}..HEAD", "--", *specs) or "").split("\n") if s]
        return f"{name}: {len(since)} change(s) to what it shows since it was taken, the last one {since[0]}" if since else None

    with ThreadPoolExecutor(4) as pool:
        return [x for x in pool.map(look, sorted(rows.items())) if x]


# ── the work ────────────────────────────────────────────────────────────────────────────────────────────────────────────


def pages(root: Path) -> list[str]:
    # the release notes belong to the image build; they are held like the other pages once they carry the marks
    notes = root / NOTES
    return list(PAGES) + ([NOTES] if notes.is_file() and "<!-- release:" in notes.read_text(encoding="utf-8") else [])


def write_pages(root: Path, facts: dict) -> list[str]:
    blocks, have, changed = render(facts), counts(root), []
    for rel in pages(root):
        path = root / rel
        if not path.is_file():
            continue
        was = path.read_text(encoding="utf-8")
        now = with_counts(rel, with_blocks(was, blocks), have)
        if now != was:
            path.write_text(now, encoding="utf-8")
            changed.append(rel)
    return changed


def read_image(iso: Path, url: str, released: str) -> dict:
    """The facts of a baked image, from the files beside it, each held against the image itself."""
    if not NAME.fullmatch(iso.name) or not iso.is_file():
        raise Trouble(f"{iso} is not a Nyxus image (nyxus-suxyn-YYYY.MM.DD-x86_64.iso)")
    beside = {}
    for end in (".buildinfo", ".sha256", ".b2", ".sig"):
        f = Path(f"{iso}{end}")
        if not f.is_file():
            raise Trouble(f"{f.name} is not beside the image: a release has all four files")
        beside[end] = f.read_text(encoding="utf-8", errors="replace")
    info = dict(re.findall(r"^([a-z0-9_]+)\s*[=:]\s*(.*?)\s*$", beside[".buildinfo"], flags=re.M))
    lack = [k for k in ("iso", "iso_size_bytes", "git_commit", "package_count", "sha256") if k not in info]
    if lack:
        raise Trouble(f"{iso.name}.buildinfo has no {', '.join(lack)}")
    if info["iso"] != iso.name:
        raise Trouble(f"the .buildinfo is that of {info['iso']}")
    if info.get("git_dirty", "no").lower() not in ("no", "false", "0"):
        raise Trouble("the image was built from a tree with uncommitted changes (git_dirty); that is no release")
    if int(info["iso_size_bytes"]) != iso.stat().st_size:
        raise Trouble(f"the image has {iso.stat().st_size} bytes, its .buildinfo says {info['iso_size_bytes']}")
    print(f"reading {iso.name} ...", flush=True)
    sha, b2 = hashlib.sha256(), hashlib.blake2b()
    with iso.open("rb") as f:
        while part := f.read(1 << 22):
            sha.update(part)
            b2.update(part)
    for label, said, real in ((".buildinfo", info["sha256"], sha), (".sha256", (beside[".sha256"].split() or [""])[0], sha),
                              (".b2", (beside[".b2"].split() or [""])[0], b2)):
        if said != real.hexdigest():
            raise Trouble(f"the checksum in {label} is not the image's")
    return {"date": NAME.fullmatch(iso.name).group(1), "name": iso.name, "size_bytes": iso.stat().st_size, "sha256": sha.hexdigest(),
            "commit": info["git_commit"], "package_list": int(info["package_count"]), "url": url.rstrip("/"), "released": released}


def check_all(root: Path, release: bool) -> int:
    facts = load(root)
    bad: dict[str, list[str]] = {k: [] for k in ("release", "typed", "version", "count", "link", "picture")}
    wait: list[str] = []
    bad["release"] += [f"{FACTS}: {p}" for p in fact_problems(facts)]
    if bad["release"]:
        for p in bad["release"]:
            print(f"FAIL release: {p}")
        return 1
    blocks, have, files = render(facts), counts(root), tracked(root)
    bad["count"] += [f"the tree has no {k}: this script no longer knows how to count them" for k, n in have.items() if not n]
    img = image_of(facts, facts["version"])
    if img is None:
        wait.append(f"the image of {facts['version']}: fill it in with --fill after the bake")
    elif img["package_list"] != have["listed packages"]:
        wait.append(f"the image has {img['package_list']} packages on its list, the tree has {have['listed packages']} by now")
    if not facts.get("channel"):
        wait.append("the address of the update channel (--channel)")
    for rel in pages(root):
        path = root / rel
        if not path.is_file():
            bad["link"].append(f"{rel} is not there")
            continue
        text = path.read_text(encoding="utf-8")
        bad["release"] += block_problems(rel, text, blocks)
        bad["typed"] += typed_problems(rel, text, facts)
        bad["version"] += version_problems(rel, text, facts)
        bad["count"] += count_problems(rel, text, have)
        bad["link"] += link_problems(root, rel, text)
    bad["picture"] += picture_problems(root, files)
    old = old_pictures(root)
    if old is None:
        wait.append("the age of the pictures: there is no full git history here to ask")
    elif release:
        bad["picture"] += old
    elif old:
        wait.append(f"{len(old)} of {len(picture_rows((root / PICTURES).read_text(encoding='utf-8')))} pictures and clips are older than what they show (--pictures lists them)")
    for kind, found in bad.items():
        print(f"{'FAIL' if found else 'ok  '} {kind}" + (f": {len(found)}" if found else ""))
        for p in found:
            print(f"     {p}")
    for w in wait:
        print(f"{'FAIL' if release and 'by now' not in w else 'OPEN'} {w}")
    failed = any(bad.values()) or (release and any("by now" not in w for w in wait))
    print(f"check-public-pages: {'FAIL' if failed else 'PASS'} ({len(pages(root))} pages, version {facts['version']}"
          + (f", {len(wait)} open" if wait else "") + ")")
    return 1 if failed else 0


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Check the public pages, and fill in the facts of a release.")
    ap.add_argument("--root", type=Path, default=Path(__file__).resolve().parent.parent, help="the tree to work on (this one)")
    what = ap.add_mutually_exclusive_group()
    what.add_argument("--release", action="store_true", help="the last check before publishing: nothing may be open")
    what.add_argument("--fill", type=Path, metavar="IMAGE.iso", help="take the facts from a baked image and write them into the pages")
    what.add_argument("--write", action="store_true", help="write the blocks and the counts again")
    what.add_argument("--pictures", action="store_true", help="list the pictures and clips that are older than what they show")
    ap.add_argument("--url", help="with --fill: the folder the image is downloaded from")
    ap.add_argument("--channel", help="with --fill or --write: the address of the update channel, in single quotes: 'https://host/repo/$arch'")
    ap.add_argument("--date", help="with --fill: the day of the release, YYYY-MM-DD")
    a = ap.parse_args(argv)
    if (a.url or a.date) and not a.fill or a.channel and not (a.fill or a.write):
        ap.error("--url and --date go with --fill, --channel with --fill or --write")
    root = a.root.resolve()
    try:
        if a.pictures:
            old = old_pictures(root)
            if old is None:
                raise Trouble("there is no full git history here to ask")
            names = {o.split(":")[0] for o in old}
            for n in sorted(picture_rows((root / PICTURES).read_text(encoding="utf-8"))):
                print(f"{'retake' if n in names else 'good  '} {next((o for o in old if o.startswith(n + ':')), n)}")
            return 0
        if a.fill or a.write:
            facts = load(root)
            if a.fill:
                if not a.url:
                    ap.error("--fill needs --url")
                image = read_image(a.fill, a.url, a.date or datetime.date.today().isoformat())
                next(r for r in facts["releases"] if r["version"] == facts["version"])["image"] = image
            if a.channel:
                facts["channel"] = a.channel.rstrip("/")
            wrong = fact_problems(facts)
            if wrong:
                raise Trouble("nothing was written: " + "; ".join(wrong))
            now = json.dumps(facts, indent=2, ensure_ascii=False) + "\n"
            if now != (root / FACTS).read_text(encoding="utf-8"):
                (root / FACTS).write_text(now, encoding="utf-8")
                print(f"wrote {FACTS}")
            for rel in write_pages(root, facts):
                print(f"wrote {rel}")
        return check_all(root, a.release)
    except (Trouble, OSError, StopIteration) as e:
        print(f"check-public-pages: {e or 'the version in ' + FACTS + ' has no release'}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
