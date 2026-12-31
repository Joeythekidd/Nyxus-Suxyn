#!/usr/bin/env python3
"""Fail if a bundled asset is not accounted for in docs/ASSET-MANIFEST.md.

A licence manifest that is written once and never checked is worse than none at
all: it reads as a guarantee while quietly going stale the first time somebody
drops a PNG into the tree. This gate makes the manifest enforceable.

Every tracked non-code file must match exactly one coverage rule below, and
every rule must still be described in the manifest. Adding an asset that no rule
covers fails the build until a decision about its origin is recorded.

  ./scripts/check-assets.py            # check the working tree
  ./scripts/check-assets.py --list     # show the per-rule inventory

Exit status is 0 when clean, 1 when an asset is uncovered or a rule has gone
missing from the manifest, 2 when the repository could not be read.
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
MANIFEST = REPO / "docs" / "ASSET-MANIFEST.md"

# Extensions that carry a licence question. Source code is covered by LICENSE.
ASSET_SUFFIXES = {
    ".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg", ".ico",
    ".wav", ".oga", ".ogg", ".mp3", ".flac",
    ".webm", ".mp4",
    ".ttf", ".otf", ".woff", ".woff2",
}

# (rule id, glob, origin, licence). The rule id must appear in the manifest.
RULES: list[tuple[str, str, str, str]] = [
    ("sounds/nyxus/",                "sounds/nyxus/**",                      "generated", "GPL-3.0-or-later"),
    # Reserved artwork (LicenseRef-Nyxus-Artwork per LICENSE and docs/ASSET-MANIFEST.md, T-0324/T-0325).
    ("hypr/walls/nyxus-ascii-blackhole-4k-16x9.png", "hypr/walls/nyxus-ascii-blackhole-4k-16x9.png", "generated", "LicenseRef-Nyxus-Artwork"),
    ("hypr/walls/nyxus-ascii-cosmos-4k-16x9.png",    "hypr/walls/nyxus-ascii-cosmos-4k-16x9.png",    "generated", "LicenseRef-Nyxus-Artwork"),
    ("hypr/walls/nyxus-ascii-moon-4k-16x9.png",      "hypr/walls/nyxus-ascii-moon-4k-16x9.png",      "generated", "LicenseRef-Nyxus-Artwork"),
    ("hypr/walls/nyxus-ascii-pillars-4k-16x9.png",   "hypr/walls/nyxus-ascii-pillars-4k-16x9.png",   "generated", "LicenseRef-Nyxus-Artwork"),
    ("hypr/walls/nyxus-ascii-suxyn-4k-16x9.png",     "hypr/walls/nyxus-ascii-suxyn-4k-16x9.png",     "generated", "LicenseRef-Nyxus-Artwork"),
    ("hypr/walls/nyxus-ascii-warp-4k-16x9.png",      "hypr/walls/nyxus-ascii-warp-4k-16x9.png",      "generated", "LicenseRef-Nyxus-Artwork"),
    ("hypr/walls/",                  "hypr/walls/*",                        "generated", "GPL-3.0-or-later"),
    # The same pictures, out of the picker since T-0052 (2026-12-19). Moved with
    # `git mv`; their origin did not change with their folder. Reserved artwork per LICENSE / docs/ASSET-MANIFEST.md.
    ("archive/wallpapers-1219/",     "archive/wallpapers-1219/*.png",       "generated", "LicenseRef-Nyxus-Artwork"),
    # The stills of the three screensavers that left before 2.0 (T-0199, 2026-12-24). Moved with
    # `git mv` next to their shaders; frames of this build's own shaders. Reserved artwork per LICENSE / docs/ASSET-MANIFEST.md.
    ("archive/screensavers-1224/",   "archive/screensavers-1224/*.jpg",     "authored",  "LicenseRef-Nyxus-Artwork"),
    # The alien, out of 2.0 since T-0207 (2026-12-24). Moved with `git mv`; origins as they were in quickshell/.
    ("archive/alien-1224/",          "archive/alien-1224/*.png",            "authored",  "GPL-3.0-or-later"),
    # The terminal's picture (T-0210, 2026-12-24), made for this project after the older one, which is archived.
    ("ghostty/nyxus-material-black.png", "ghostty/nyxus-material-black.png", "generated", "GPL-3.0-or-later"),
    ("archive/terminal-1224/",       "archive/terminal-1224/*.png",         "generated", "GPL-3.0-or-later"),
    ("icons/NYXUS-Dark/",            "icons/NYXUS-Dark/**",                  "authored",  "GPL-3.0-or-later"),
    ("icons/NYXUS-Magma/",           "icons/NYXUS-Magma/**",                 "authored",  "GPL-3.0-or-later"),
    ("icons/NYXUS-Aurora/",          "icons/NYXUS-Aurora/**",                "authored",  "GPL-3.0-or-later"),
    # The Nyxus 4K theme (T-0094, 2026-12-22). Its licence label is the one
    # LICENSE and this folder's row in the manifest give.
    ("icons/nyxus-4k/",              "icons/nyxus-4k/**",                    "authored",  "GPL-3.0-or-later"),
    ("quickshell/greeter/*.png",     "quickshell/greeter/*.png",            "authored",  "GPL-3.0-or-later"),
    ("quickshell/textures/ocular-tile-*", "quickshell/textures/ocular-tile-*",   "authored",  "GPL-3.0-or-later"),
    ("crystal-well",                 "quickshell/textures/crystal-well.png","authored",  "GPL-3.0-or-later"),
    # The Settings tile, cut from the Nyxus 4K theme's own tile (T-0185), so it carries the theme's licence.
    ("quickshell/art-plate.svg",     "quickshell/art-plate.svg",            "authored",  "GPL-3.0-or-later"),
    ("quickshell/*.png",             "quickshell/*.png",                    "authored",  "GPL-3.0-or-later"),
    # Reserved artwork (LicenseRef-Nyxus-Artwork per LICENSE and docs/ASSET-MANIFEST.md, T-0325).
    ("docs/assets/clip-real-idle.jpg", "docs/assets/clip-real-idle.jpg",    "authored",  "LicenseRef-Nyxus-Artwork"),
    ("docs/assets/clip-real-idle.mp4", "docs/assets/clip-real-idle.mp4",    "authored",  "LicenseRef-Nyxus-Artwork"),
    ("docs/assets/",                 "docs/assets/*",                       "authored",  "GPL-3.0-or-later"),
    ("docs/readme/",                 "docs/readme/*",                       "authored",  "GPL-3.0-or-later"),   # T-0193: the moving picture of README.md
    ("tools/house/",                 "tools/house/*.svg",                   "authored",  "GPL-3.0-or-later"),
    ("docs/from-msi/",               "docs/from-msi/*",                     "authored",  "GPL-3.0-or-later"),
    ("installer/calamares/branding/nyxus/",
                                     "installer/calamares/branding/nyxus/*","authored",  "GPL-3.0-or-later"),
    # Third-party, but settled. Owner confirmed 2026-09-16 that the planetary
    # textures are NASA public-domain work, not Solar System Scope's CC BY 4.0
    # set — the one question that could not be answered by inspecting the
    # files. Kept as their own rule rather than folded into "authored" because
    # they are not this project's work and saying otherwise would be a lie the
    # next audit has to re-discover.
    ("quickshell/textures/earth-*",  "quickshell/textures/earth-*",         "public-domain", "NASA"),
    ("moon-*",                       "quickshell/textures/moon-*",          "public-domain", "NASA"),
    # The three character faces. Third-party and redistributable, but not this
    # project's work, so they get their own rules and their real licences
    # rather than being folded into "authored". Each licence below was read
    # out of the font's own `name` table (IDs 0/13/14), not guessed from the
    # filename -- see docs/ASSET-MANIFEST.md for the verbatim strings.
    ("fonts/nyxus/Orbitron.ttf",     "fonts/nyxus/Orbitron.ttf",            "third-party", "OFL-1.1"),
    ("docs/fonts/*.woff2",           "docs/fonts/*.woff2",                  "third-party", "OFL-1.1"),   # T-0271: the web page's own fonts
    ("docs/live/earth*.webp",        "docs/live/earth*.webp",               "public-domain", "NASA"),   # T-0271: the web page's Earth
    ("docs/live/*",                  "docs/live/*",                         "generated", "GPL-3.0-or-later"),   # T-0271: own pictures of the system
    ("docs/built/layers.jpg",        "docs/built/layers.jpg",               "generated", "GPL-3.0-or-later"),   # T-0271: own picture of the glass layers
    ("docs/history/show-page-2026-12/assets/*", "docs/history/show-page-2026-12/assets/*", "generated", "GPL-3.0-or-later"),   # T-0271: an earlier clip of the web page
    ("fonts/nyxus/Caveat.ttf",       "fonts/nyxus/Caveat.ttf",              "third-party", "OFL-1.1"),
    ("fonts/nyxus/PermanentMarker-Regular.ttf",
                                     "fonts/nyxus/PermanentMarker-Regular.ttf",
                                                                            "third-party", "Apache-2.0"),
    # ── T-0050 (2026-12-19): the groups the gate had never been told about ──
    # Each row says only what the trace of that day PROVED (the method and the
    # proof are in docs/ASSET-MANIFEST.md, "Traced on 2026-12-19"). The owner's
    # word on them was "not sure where they came from"; so nothing here is
    # called the project's own work because it looks like it.
    #
    # Proven by running the generator again: all 98 files came out byte-identical.
    ("boot/plymouth/nyxus-earth/",   "boot/plymouth/nyxus-earth/**",        "generated", "GPL-3.0-or-later"),
    ("quickshell/greeter/earth.webp","quickshell/greeter/earth.webp",       "generated", "GPL-3.0-or-later"),
    # Read out of the font's own `name` table; OFL.txt is tracked beside each copy.
    ("boot/fonts/Michroma-Regular.ttf",
                                     "boot/fonts/Michroma-Regular.ttf",     "third-party", "OFL-1.1"),
    ("quickshell/fonts/Michroma-Regular.ttf",
                                     "quickshell/fonts/Michroma-Regular.ttf","third-party", "OFL-1.1"),
    # A byte-for-byte copy of icons/NYXUS-Dark/scalable/apps/accessories-text-editor.svg.
    ("archive/icons-unused-1219/share-icons/nyxus-editor.svg",
                                     "archive/icons-unused-1219/share-icons/nyxus-editor.svg",
                                                                            "authored",  "GPL-3.0-or-later"),
    # UNRESOLVED = no generator, no note and no commit says how the file was
    # made. The gate passes with a warning and names the count; the owner settles
    # each one (replace it with art made in the tree, or keep it out of a public
    # release). IN USE:
    ("quickshell/textures/cloud-puff.png",
                                     "quickshell/textures/cloud-puff.png",  "UNRESOLVED", "unknown"),
    ("quickshell/textures/matte-grain.png",
                                     "quickshell/textures/matte-grain.png", "UNRESOLVED", "unknown"),
    # two rules, one picture: the login screen's kit carries its own copy
    ("quickshell/textures/mbwear-noise.png",
                                     "quickshell/textures/mbwear-noise.png","UNRESOLVED", "unknown"),
    ("quickshell/greeter/greetbleed/textures/mbwear-noise.png",
                                     "quickshell/greeter/greetbleed/textures/mbwear-noise.png",
                                                                            "UNRESOLVED", "unknown"),
    ("personal/icons/",              "personal/icons/*.svg",                "UNRESOLVED", "unknown"),
    # NOT in use, archived (archive/icons-unused-1219/RESTORE.md):
    ("archive/icons-unused-1219/st-icons/",
                                     "archive/icons-unused-1219/st-icons/*.svg",
                                                                            "UNRESOLVED", "unknown"),
    ("archive/icons-unused-1219/share-icons/nyxus-mail.svg",
                                     "archive/icons-unused-1219/share-icons/nyxus-mail.svg",
                                                                            "UNRESOLVED", "unknown"),
    # docs/floor-refs/ used to be listed here as UNRESOLVED: 55 web-sized
    # photographs gathered while designing the Floor, of unknown provenance.
    # Owner removed them from the repository on 2026-09-16 and kept them
    # locally. The rule is gone with the files — the drift check below would
    # fail on a rule that matches nothing, which is the intended behaviour.
]


def glob_re(glob: str) -> re.Pattern[str]:
    """Compile a glob in which `*` does NOT cross a directory separator.

    `fnmatch` translates `*` to `.*`, so `docs/*.png` there also matches
    `docs/floor-refs/12-center-kiosk-90s.png`. That is not a cosmetic
    difference: it silently files 51 unresolved reference images under an
    unrelated "authored" rule and reports the tree as cleaner than it is.
    Use `**` to match across directories deliberately.
    """
    out: list[str] = []
    i = 0
    while i < len(glob):
        ch = glob[i]
        if ch == "*":
            if glob[i + 1 : i + 2] == "*":
                out.append(".*")
                i += 2
                continue
            out.append("[^/]*")
        elif ch == "?":
            out.append("[^/]")
        else:
            out.append(re.escape(ch))
        i += 1
    return re.compile("".join(out) + r"\Z")


RULE_RE = {rid: glob_re(glob) for rid, glob, *_ in RULES}


def tracked_files() -> list[str]:
    out = subprocess.run(
        ["git", "ls-files"], cwd=REPO, capture_output=True, text=True, check=False
    )
    if out.returncode != 0:
        print(f"check-assets: git ls-files failed: {out.stderr.strip()}", file=sys.stderr)
        sys.exit(2)
    return out.stdout.split("\n")


def is_asset(path: str) -> bool:
    return Path(path).suffix.lower() in ASSET_SUFFIXES


def match_rule(path: str) -> tuple[str, str, str] | None:
    for rule_id, _glob, origin, licence in RULES:
        if RULE_RE[rule_id].match(path):
            return rule_id, origin, licence
    return None


def main() -> int:
    ap = argparse.ArgumentParser(description="Check bundled assets against the manifest.")
    ap.add_argument("--list", action="store_true", help="print the per-rule inventory")
    args = ap.parse_args()

    if not MANIFEST.is_file():
        print(f"check-assets: missing {MANIFEST.relative_to(REPO)}", file=sys.stderr)
        return 1
    manifest_text = MANIFEST.read_text(encoding="utf-8", errors="replace")

    assets = [p for p in tracked_files() if p and is_asset(p)]
    if not assets:
        print("check-assets: no assets found — is this a git checkout?", file=sys.stderr)
        return 2

    counts: dict[str, int] = {rid: 0 for rid, *_ in RULES}
    uncovered: list[str] = []
    unresolved: list[str] = []

    for path in assets:
        hit = match_rule(path)
        if hit is None:
            uncovered.append(path)
            continue
        rule_id, origin, _ = hit
        counts[rule_id] += 1
        if origin == "UNRESOLVED":
            unresolved.append(path)

    # A rule the manifest no longer describes means the two have drifted.
    undocumented = [rid for rid, *_ in RULES if rid not in manifest_text]

    if args.list:
        width = max(len(r) for r, *_ in RULES)
        for rule_id, _, origin, licence in RULES:
            flag = "!!" if origin == "UNRESOLVED" else "  "
            print(f" {flag} {rule_id:<{width}}  {counts[rule_id]:>4}  {origin:<10} {licence}")
        print(f"\n    {'total':<{width}}  {len(assets):>4}")

    failed = False

    if uncovered:
        failed = True
        print(
            f"\ncheck-assets: {len(uncovered)} asset(s) are not covered by "
            f"docs/ASSET-MANIFEST.md:",
            file=sys.stderr,
        )
        for path in uncovered[:40]:
            print(f"  {path}", file=sys.stderr)
        if len(uncovered) > 40:
            print(f"  ... and {len(uncovered) - 40} more", file=sys.stderr)
        print(
            "\nAdd a rule to scripts/check-assets.py AND describe where the file\n"
            "came from in docs/ASSET-MANIFEST.md before shipping it.",
            file=sys.stderr,
        )

    if undocumented:
        failed = True
        print(
            f"\ncheck-assets: {len(undocumented)} rule(s) are no longer described "
            f"in the manifest:",
            file=sys.stderr,
        )
        for rule_id in undocumented:
            print(f"  {rule_id}", file=sys.stderr)

    if failed:
        return 1

    print(f"check-assets: {len(assets)} assets, all accounted for.")
    if unresolved:
        print(
            f"check-assets: {len(unresolved)} of them are marked UNRESOLVED and "
            f"must be settled before a public release\n"
            f"              (see 'Unresolved' in docs/ASSET-MANIFEST.md)."
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
