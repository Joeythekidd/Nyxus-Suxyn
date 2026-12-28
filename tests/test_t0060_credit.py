#!/usr/bin/env python3
"""T-0060: the author's public credit is "Joseph Anthony", and the family name is nowhere a reader of the repository,
of a package or of an image can find it.

What this guards (each line below is one or more checks):

  1. No tracked file outside the folders that are never published (PRIVATE) holds the family name: not plain, not
     reversed (two old account names were the name backwards), not as hex text (three apps carried the old header
     marker in hex, which a plain search does not find), not as UTF-16 (compiled translations), and not inside the
     compressed streams of a PDF or a PNG.
     The owner's account name, which is the last half of it, is held to the same rule (T-0061). The internal planning
     and evidence records (INTERNAL) may still say it: they are not in the public repository either.
     No place on the map either (T-0061): a guard in the image build used to spell out the owner's weather location. No
     published file may hold a labelled latitude or longitude of three decimals or more, and nothing under iso-builder/
     or scripts/ a pair of such numbers. Where the owner's private list is on the machine, its entries are looked for too.
     Nor the name of a home network: public Wi-Fi maps turn one into an address. The names routers ship with are looked
     for by their shape; any other is for the private list.
  2. The T-0059 form of the credit, with the account name in brackets, is gone as well: one form only.
  3. The three apps that check their own header (Notepad, Stickies, Monitor) still pass that check, by running it.
     Their marker, plain and in hex, is the new one. The About window's credit is the public one, and the licence it
     names is the GNU GPL 3.0 or later, not that marker (T-0061).
  4. The header marker has one spelling in the whole tree.
  5. The licence strings agree with LICENSE (GPL-3.0-or-later; T-0325: artwork new since 2.0.0 is all rights reserved):
     CONTRIBUTING.md, the nine Nyxus PKGBUILDs, and no "All Rights Reserved" header left in a shipped file. Nor
     does any tracked file still carry the private licence the code had for a while after 2.0.0 (VER-0723). What is not the owner's to change is as it was: the notices of third-party code in LICENSE, word for word,
     the other licences of the packages that carry somebody's fonts or shaders, and the packages of other people's programs.
  6. The cava shader whose licence is unclear is out of cava/shaders/ (the folder the image build copies whole), is
     kept unchanged under archive/hold-licences/ with its way back written beside it, and nothing that builds an
     image or a package reads that folder.

The name itself is not written in this file: it is built from character codes, so that this test does not become the
one place that holds it. Runs on a checkout and on an exported tree (no .git, with or without the PRIVATE folders).

Exit 0 = all pass.
"""
from __future__ import annotations

import hashlib
import os
import pwd
import re
import shlex
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
PASS = FAIL = 0

# The same list tests/test_show_page.py uses, for the same reason: what the public repository never carries.
PRIVATE = ("personal", "machines", "legacy", "ledger-src", "portals", "archive")
NAME = "".join(chr(c) for c in (115, 105, 101, 114, 101, 110, 103, 111, 119, 115, 107, 105))
ACCOUNT = NAME[6:]
# Planning and evidence records, not product: the public repository does not have them (the owner confirmed the rule on
# 2026-12-20), and scripts/check-personal.py skips them for the same reason. They quote old probe output, with home paths.
INTERNAL = ("AUDIT.md", "HEAD_AGENT_BRIEF.md", "HEAD_REPORT.md", "LEDGER.md", "MAINTAINING.md", "SYSTEM_AUDIT.md",
            "docs/AUDIT-20260914.md", "docs/LICENSES-AUDIT.md", "docs/RELEASE-CHECKLIST.md")
CREDIT = "Joseph Anthony"
MARKER = "NYX-J5W-2026-ANTHONY-LOCKED"
OLD_CREDIT = "Joseph S. (" + "Joeythekidd)"
SPDX = "GPL-3.0-or-later"
ART = "LicenseRef-Nyxus-Artwork"
WITHDRAWN = "LicenseRef-Nyxus-" + "Proprietary"  # the code's licence from T-0320 until T-0325
WITHDRAWN_HEADER = re.compile(rf"^\W*SPDX-License-Identifier:.*{WITHDRAWN}", re.M | re.I)
NOTICES_SHA256 = "18293b85c9e716235ca03504de4e9a5afec8c1986f7aa0b94c2320fa23851b40"  # "Third-party code" to the end of LICENSE, as in version 2.0
PACKAGE_LICENCES = {**{n: [SPDX] for n in ("nyxus-apps", "nyxus-keyring", "nyxus-media", "nyxus-settings-defaults", "nyxus-shell", "nyxus-tools")},
                    "nyxus-wallpapers": [SPDX, ART], "nyxus-desktop-defaults": [SPDX, "MIT"], "nyxus-look": [SPDX, "OFL-1.1", "Apache-2.0"],
                    "nyxus-hyprland056": ["BSD-3-Clause"], "quickshell": ["LGPL-3.0-only"]}
HELD = "eye_of_phi.frag"
HELD_SHA256 = "6c8cdc5f402dd03b30fbf608892b93583cbc79cb7b11dc1d3c5fca85a71a50ab"  # the file as it was in cava/shaders/ at 8863d1e8


def check(ok: bool, what: str, detail: str = "") -> None:
    global PASS, FAIL
    if ok:
        PASS += 1
        print(f"  ok   {what}")
    else:
        FAIL += 1
        print(f"FAIL {what}" + (f"\n       {detail}" if detail else ""))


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


def forms_of(name: str) -> dict[str, bytes]:
    """Every way the name has been, or could quietly be, written. Compared against lower-cased bytes unless noted."""
    out = {"plain": name.encode(), "reversed": name[::-1].encode()}
    for label, v in (("lower", name), ("upper", name.upper()), ("capitalised", name.capitalize())):
        out[f"hex text ({label} case)"] = v.encode().hex().encode()
    return out


def utf16_forms(name: str) -> list[bytes]:
    return [v.encode(enc) for v in (name, name.upper(), name.capitalize()) for enc in ("utf-16-le", "utf-16-be")]


def inflated(data: bytes) -> bytes:
    """What the zlib streams of a PDF or PNG hold, joined. A stream that does not inflate is skipped."""
    parts = []
    for m in re.finditer(rb"\x78[\x01\x5e\x9c\xda]", data):
        try:
            parts.append(zlib.decompressobj().decompress(data[m.start():m.start() + 8_000_000]))
        except zlib.error:
            continue
    return b"\n".join(parts)


def find_name(data: bytes, suffix: str, name: str = NAME) -> str | None:
    """The form of the name found in these bytes, or None."""
    low = data.lower()
    for label, form in forms_of(name).items():
        if form in low:
            return label
    if any(f in data for f in utf16_forms(name)):
        return "UTF-16"
    if suffix in (".pdf", ".png"):
        deep = inflated(data)
        if name.encode() in deep.lower() or any(f in deep for f in utf16_forms(name)):
            return "inside a compressed stream"
    return None


# "lat": 12.345 · lat/lon `12.345 · longitude = -98.765, in prose, JSON or code. Three decimals is a street, two is a town.
LABELLED = re.compile(r"\b(?:lat|lon|lng|latitude|longitude)\b[^0-9\n]{0,12}[0-9]{1,3}\\?\.[0-9]{3,}", re.I)
# 12.345/-98.765 · 12\.345|-98\.765 (the old guard's own pattern). Both parts 10 or more, so colours and sizes are not meant.
PAIR = re.compile(r"(?<![0-9.])[0-9]{2}\\?\.[0-9]{3,}[^0-9A-Za-z\n]{1,6}[0-9]{2,3}\\?\.[0-9]{3,}")

# A network name as a router ships it: the maker's or the provider's word, then the unit's own number.
ROUTER = re.compile(r"\b(?:SpectrumSetup|MySpectrumWiFi|NETGEAR|Linksys|TP-Link|Fios|CenturyLink|FRITZ!Box|BTHub[0-9]?|HUAWEI)[-_](?=[0-9A-F]*[0-9])[0-9A-F]{2,}\b", re.I)


def find_place(text: str, rel: str) -> bool:
    return bool(LABELLED.search(text)) or (rel.startswith(("iso-builder/", "scripts/")) and bool(PAIR.search(text)))


def names_withdrawn(text: str, rel: str) -> bool:
    """The withdrawn licence as a file's own header, in any file; anywhere at all in one that is not a document or a test."""
    talks = rel.startswith(("docs/", "tests/")) or rel.endswith(".md")
    return bool(WITHDRAWN_HEADER.search(text)) or (not talks and WITHDRAWN.lower() in text.lower())


def private_list() -> re.Pattern[str] | None:
    """The entries of the private list iso-builder/bake-refuse.sh reads, as one pattern. None where there is no list."""
    path = Path(os.environ.get("NYX_BAKE_REFUSE_FILE") or Path(pwd.getpwuid(os.getuid()).pw_dir) / ".config/nyxus/bake-refuse.list")
    try:
        entries = [e for e in (ln.split("#")[0].strip() for ln in path.read_text(encoding="utf-8").splitlines()) if e]
    except (OSError, UnicodeDecodeError):
        return None
    parts = [rf"(?<![0-9.]){e.lstrip('-').replace('.', chr(92) * 2 + '?' + chr(92) + '.')}" if re.fullmatch(r"-?[0-9]+\.[0-9]+", e) else rf"(?<!\w){re.escape(e)}(?!\w)" for e in entries]
    return re.compile("|".join(parts), re.I) if parts else None


def main() -> int:
    files = [f for f in tracked_files() if f.is_file() and not f.is_symlink()]
    public = [f for f in files if f.relative_to(REPO).parts[0] not in PRIVATE]
    check(len(public) > 1500, f"the scan reads the files a public checkout has ({len(public)} files; {', '.join(PRIVATE)} are never published)")

    # The scan can find what it looks for: each form, planted in memory, is reported. (A scan that cannot fail proves nothing.)
    planted = {"plain": NAME.upper().encode(), "reversed": (NAME[::-1] + "j-ctrl").encode(), "hex text (upper case)": NAME.upper().encode().hex().encode(),
               "UTF-16": NAME.capitalize().encode("utf-16-be"), "inside a compressed stream": b"%PDF " + zlib.compress(b"by " + NAME.encode())}
    seen = {want: find_name(b"x " + blob + b" y", ".pdf") for want, blob in planted.items()}
    check(all(seen[k] == k for k in planted) and find_name(CREDIT.encode() + MARKER.encode() + MARKER.encode().hex().encode(), ".py") is None,
          "the scan finds the name plain, reversed, as hex text, as UTF-16 and inside a compressed stream, and passes the public credit", str(seen))

    seen = {want: find_name(b"x " + blob + b" y", ".pdf", ACCOUNT) for want, blob in
            {"plain": b"/home/" + ACCOUNT.encode() + b"/x", "UTF-16": ACCOUNT.encode("utf-16-le"), "hex text (lower case)": ACCOUNT.encode().hex().encode()}.items()}
    check(all(k == v for k, v in seen.items()), "the scan finds the account name in a home path, as UTF-16 and as hex text", str(seen))

    own = str(Path(__file__).resolve().relative_to(REPO))
    places = {"lat/lon `12.345/-98.765`": True, "'12\\.345|-98\\.765'": True, '{"lon": -98.7654}': True, "lat 12.34, lon -98.76": False, "vec3(0.039, 0.635, 0.839)": False}
    check({t: find_place(t, "iso-builder/x") for t in places} == places, "the scan finds a written-out place (made-up ones), and passes town-level numbers and colours")
    nets = {"joined `" + "NETGEAR" + "-47`": True, "TP-Link" + "_3F2A": True, "NETGEAR router": False, "HOME 100": False}
    check({t: bool(ROUTER.search(t)) for t in nets} == nets, "the scan finds a router's own network name (made-up ones), and passes the maker's word alone")
    listed = private_list()

    # 1. The family name, in any form, in no published file. The account name likewise, outside the internal records.
    hits, old, accounts, placed, nets_found, private = [], [], [], [], [], []
    for f in public:
        try:
            data = f.read_bytes()
        except OSError:
            continue
        rel = str(f.relative_to(REPO))
        form = find_name(data, f.suffix.lower())
        if form:
            hits.append(f"{rel} ({form})")
        form = None if rel in INTERNAL else find_name(data, f.suffix.lower(), ACCOUNT)
        if form:
            accounts.append(f"{rel} ({form})")
        text = "" if b"\0" in data[:4096] else data.decode("utf-8", "replace")
        if rel not in (own, "tests/test_t0061_bake_refuse.py") and find_place(text, rel):
            placed.append(rel)
        if rel not in INTERNAL and ROUTER.search(text):
            nets_found.append(rel)
        if listed and rel not in INTERNAL and listed.search(text):
            private.append(rel)
        if OLD_CREDIT.encode() in data or OLD_CREDIT.replace(" ", "&nbsp;").encode() in data:
            old.append(rel)
    check(not hits, "no file outside the never-published folders holds the family name, in any form", "; ".join(hits[:12]) + (f" … {len(hits)} in all" if len(hits) > 12 else ""))
    check(not accounts, f"no published file holds the owner's account name, in any form ({len(INTERNAL)} internal records are exempt by name)",
          "; ".join(accounts[:12]) + (f" … {len(accounts)} in all" if len(accounts) > 12 else ""))
    check(not placed, "no published file holds a place to three decimals (the two tests that plant made-up ones aside)", "; ".join(placed[:12]))
    check(not nets_found, "no published file holds a router's own network name", "; ".join(nets_found[:12]))
    if listed:
        check(not private, "no published file holds an entry of this machine's private list", "; ".join(private[:12]))
    else:
        print("  note no private list on this machine: that check is skipped")
    personal = (REPO / "scripts" / "check-personal.py").read_text(encoding="utf-8")
    skip = re.search(r"^SKIP = \((.*?)\)$", personal, flags=re.M | re.S)
    skipped = tuple(re.findall(r'"([^"]+)"', skip.group(1))) if skip else ()
    # docs/LICENSES-AUDIT.md is excused there by its own line in personal-allow.txt.
    allowed = (REPO / "scripts" / "personal-allow.txt").read_text(encoding="utf-8")
    check(bool(skipped) and all(r.startswith(skipped) or f"\n{r}\t.*\t" in allowed for r in INTERNAL),
          "every one of those internal records is one scripts/check-personal.py also treats as internal", str([r for r in INTERNAL if not r.startswith(skipped)]))
    # 2. One form of the credit.
    check(not old, "the earlier form of the credit (with the account name in brackets) is in no published file", "; ".join(old[:12]))

    # 3. The apps that check their own header.
    apps = REPO / "opt" / "nyxus"
    for name in ("nyxus_notepad.py", "nyxus_stickies.py", "nyxus_sysmon_gtk.py"):
        src = (apps / name).read_text(encoding="utf-8")
        nyxid = re.search(r'^__nyxid__ = "([0-9a-f]+)"$', src, flags=re.M)
        fn = re.search(r"^def _nyx_integrity\(\):\n(?:[ \t]+.*\n)+", src, flags=re.M)
        check(bool(nyxid) and bytes.fromhex(nyxid.group(1)).decode() == MARKER, f"{name}: its id is the header marker in hex, and it is the new marker",
              bytes.fromhex(nyxid.group(1)).decode("utf-8", "replace") if nyxid else "no __nyxid__ line")
        # Run the app's own check, as the app does, on the real file and on a copy with the word taken out.
        said = {}
        for label, text in (("the file", src), ("a copy without the word", src.replace("ANTHONY", "A-N-T-H-O-N-Y"))):
            with tempfile.TemporaryDirectory(prefix="t0060-") as tmp:
                probe = Path(tmp) / name
                probe.write_text(text, encoding="utf-8")
                run = subprocess.run([sys.executable, "-I", "-c", f"__file__ = {str(probe)!r}\n{fn.group(0) if fn else 'raise SystemExit(9)'}\n_nyx_integrity()"],
                                     capture_output=True, text=True, timeout=30)
                said[label] = (run.returncode, run.stderr.strip())
        check(bool(fn) and said["the file"] == (0, "") and "tamper detected" in said["a copy without the word"][1],
              f"{name}: its own integrity check is quiet on the file as shipped, and still speaks up when the word is removed", str(said))
    kit = (apps / "nyxus_appkit.py").read_text(encoding="utf-8")
    check(f'COPYRIGHT = "© 2026 {CREDIT}"' in kit and f'developer_name="{CREDIT}"' in kit,
          "the About window (nyxus_appkit.py) credits the author by the public name")

    about = re.search(r"^def show_about\(.*?(?=^\S)", kit, flags=re.M | re.S)
    body = about.group(0) if about else ""
    check("LICENSE_TYPE = Gtk.License.GPL_3_0\n" in kit and body.count("dlg.set_license_type(LICENSE_TYPE)") == 2,
          "the About window names GPL 3.0 or later as the licence (Gtk.License.GPL_3_0), in the libadwaita window and in the plain GTK one")
    check(bool(body) and "set_license(" not in body and "License.CUSTOM" not in kit and "LICENSE_HINT" not in kit and "NYX-J5W" not in body,
          "and it no longer shows the header marker as licence text")

    # 4. One spelling of the marker.
    markers: dict[str, int] = {}
    for f in public:
        if f.suffix.lower() in (".png", ".jpg", ".webp", ".qsb", ".ttf", ".otf", ".wav", ".oga", ".ogg", ".mp4", ".pdf", ".qm"):
            continue
        try:
            text = f.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue
        if f == Path(__file__).resolve():
            continue
        for m in re.findall(r"NYX-J5W-2026-[A-Z]+-LOCKED", text):
            markers[m] = markers.get(m, 0) + 1
    check(list(markers) == [MARKER] and markers[MARKER] > 100, f"the header marker has one spelling in the published files ({markers.get(MARKER, 0)} lines)", str(markers))

    # 5. The licence strings agree with LICENSE.
    licence = (REPO / "LICENSE").read_text(encoding="utf-8")
    said = re.sub(r"\s+", " ", licence)
    holder = re.search(r"^Copyright \(C\) \d{4} (.+)$", licence, flags=re.M)
    check("GNU GENERAL PUBLIC LICENSE" in licence and "Version 3, 29 June 2007" in licence and bool(holder) and holder.group(1) == CREDIT
          and re.findall(r"^SPDX-License-Identifier: (.+)$", licence, flags=re.M) == [SPDX],
          "LICENSE is the GNU GPL version 3, and its copyright line carries the public credit", holder.group(1) if holder else "no copyright line")
    check(f"Reserved artwork ({ART}) Copyright (C) 2026 {CREDIT}. All rights reserved." in said and "stays under the GNU General Public License" in said,
          "LICENSE reserves the artwork that is new since 2.0.0, and says that what 2.0.0 released stays under the GPL")
    at = licence.find("Third-party code\n\nSome files")
    check(at > 0 and hashlib.sha256(licence[at:].encode("utf-8")).hexdigest() == NOTICES_SHA256,
          "the notices of third-party code in LICENSE are those of version 2.0, word for word")
    check(all(w in said for w in ("Trademark & Brand Notice", "7537 EEED 1D9F CC21 0A36 B386 6E39 E1D8 D3AE 8D40", "It grants no right to the names and logos as marks: they are not licensed.",
                                "give it a name and a logo of its own", "Third-party files that are in this repository keep their own licences.")),
          "LICENSE keeps the notice on the names and logos, and other people's licences")
    contributing = re.sub(r"\s+", " ", (REPO / "CONTRIBUTING.md").read_text(encoding="utf-8"))
    check(f"`{SPDX}`" in contributing and f"`{ART}`" in contributing and "MIT license" not in contributing and "are not licensed" in contributing,
          "CONTRIBUTING.md: contributions are under GPL-3.0-or-later, and the new artwork and the names are not, as LICENSE says")
    ours = tuple(n for n, v in PACKAGE_LICENCES.items() if v[0] == SPDX)
    texts = {p.parent.name: p.read_text(encoding="utf-8") for p in sorted((REPO / "packaging").glob("*/PKGBUILD"))}
    tags = {n: [shlex.split(m, comments=True) for m in re.findall(r"^license=\(([^)]*)\)", t, flags=re.M)] for n, t in texts.items()}
    check(tags == {n: [v] for n, v in PACKAGE_LICENCES.items()}, "every package names its licence: the nine of this project GPL-3.0-or-later (the wallpapers also the reserved artwork), and other people's work the licence its authors gave it", str(tags))
    check(len(ours) == 9 and all(re.search(r"^\s*nyxus_license$", texts.get(n, ""), flags=re.M) for n in ours), "each of the nine installs LICENSE")
    arr = []
    for f in public:
        rel = str(f.relative_to(REPO))
        # Audit records that quote the old headers, and this test, may say the words; a shipped file may not carry them as its header.
        if rel.startswith(("docs/", "tests/")) or rel.endswith(".md") or f.suffix.lower() in (".png", ".jpg", ".webp", ".qsb", ".ttf", ".otf", ".wav", ".oga", ".ogg", ".mp4", ".pdf", ".qm"):
            continue
        try:
            if re.search(r"^\W*All Rights Reserved\W*$", f.read_text(encoding="utf-8"), flags=re.M | re.I):
                arr.append(rel)
        except (UnicodeDecodeError, OSError):
            continue
    check(not arr, 'no shipped file carries an "All Rights Reserved" header, which LICENSE would contradict', "; ".join(arr))
    head = f"SPDX-License-Identifier: {WITHDRAWN}\n"
    cases = {("# " + head, "iso-builder/x.sh"): True, ("// " + head, "tests/x.qml"): True, ("<!-- " + head, "docs/x.md"): True, (f"license=('{WITHDRAWN}')", "packaging/x/PKGBUILD"): True,
             (f'assertNotIn("{WITHDRAWN}", lic)', "tests/x.py"): False, (f"It said `{WITHDRAWN}`.", "docs/x.md"): False, (f"# SPDX-License-Identifier: {SPDX}\n", "iso-builder/x.sh"): False}
    check(all(names_withdrawn(*c) == want for c, want in cases.items()), "the scan finds the withdrawn private licence in a header or a package, and passes a document or a test that speaks of it")
    # Every tracked file, the never-published folders too: a file can move from there into the product, header and all.
    stray = [str(f.relative_to(REPO)) for f in files if names_withdrawn(f.read_bytes().decode("utf-8", "replace"), str(f.relative_to(REPO)))]
    check(not stray, f"no file in the repository still carries {WITHDRAWN}, which LICENSE would contradict", "; ".join(stray))

    # 6. The held shader.
    cava = sorted(p.name for p in (REPO / "cava" / "shaders").iterdir())
    check(HELD not in cava and len(cava) == 9, f"cava/shaders/ (copied whole into an image's new-account files) no longer holds {HELD}", str(cava))
    hold = REPO / "archive" / "hold-licences"
    if hold.is_dir():
        kept = hold / "cava-shaders" / HELD
        note = (hold / "README.md").read_text(encoding="utf-8") if (hold / "README.md").is_file() else ""
        check(kept.is_file() and hashlib.sha256(kept.read_bytes()).hexdigest() == HELD_SHA256 and b"stolen from shadertoy user" in kept.read_bytes(),
              f"it is kept, byte for byte, in archive/hold-licences/cava-shaders/ (sha256 {HELD_SHA256[:12]}…)",
              hashlib.sha256(kept.read_bytes()).hexdigest() if kept.is_file() else "missing")
        check(f"git mv archive/hold-licences/cava-shaders/{HELD} cava/shaders/{HELD}" in note and "docs/ASSET-LICENCES.md" in note,
              "the note beside it says why it was moved and gives the one command that brings it back")
    else:
        check(not (REPO / "archive").is_dir() or not (REPO / ".git").exists(), "archive/hold-licences/ is absent only from an exported tree that leaves archive/ out")
    readers = []
    for rel in ("iso-builder/build-iso.sh", "packaging/common.sh", "tools/apply-shell.sh", "Makefile") + tuple(f"packaging/{n}/PKGBUILD" for n in ours):
        p = REPO / rel
        if p.is_file() and ("hold-licences" in p.read_text(encoding="utf-8") or HELD in p.read_text(encoding="utf-8")):
            readers.append(rel)
    check(not readers, "nothing that builds an image, a package or an install reads the held file or its folder", str(readers))
    check(HELD not in licence and HELD in (REPO / "docs" / "ASSET-LICENCES.md").read_text(encoding="utf-8")
          and "archive/hold-licences/cava-shaders/" in (REPO / "docs" / "ASSET-MANIFEST.md").read_text(encoding="utf-8"),
          "LICENSE no longer speaks of that file, and the asset records say where it went and why")

    print(f"test_t0060_credit: {'PASS' if not FAIL else f'FAIL ({FAIL})'} ({PASS} ok)")
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
