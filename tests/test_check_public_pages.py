#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""T-0084: tools/check-public-pages.py holds the public pages to the tree and to the release, and fails when it should.

  1. This tree passes the check.
  2. In a small copy of it, a made-up image is filled in: every page then gives that image and no other, a second run changes
     nothing, and the last check before publishing (--release) passes once nothing is open.
  3. In the same copy one fault at a time is planted: a version, a count, a checksum, an image name, a dead link, a dead #anchor,
     a link into a folder the public repository does not carry, a .md file linked from a web page, a lost mark, a block changed by hand, a fact in the user guide
     (it is baked into the image), a picture nobody listed, a picture older than what it shows. Each one has to be found, by
     its own kind of check.
  4. An image that does not match the files beside it is refused, and so is a channel address without its $arch. Nothing is written.
  5. The commands that switch the update channel on do so on the file the image ships, change nothing the second time, and
     leave the rest of it alone.
  6. The other commands of docs/UPGRADING.md that touch a home folder, tried in a made-up one: what a person chose in Settings > Power
     stays, a copy is kept and goes back whole, and the own copy of the desktop goes back or nothing happens.

The copy is a git repository of its own in a temporary folder. Nothing goes online and nothing outside that folder is written.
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
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
TOOL = "tools/check-public-pages.py"
CONF = "iso-builder/profile/airootfs/etc/pacman.conf"
URL = "https://images.example.org/v2.0.0"
CHANNEL = "https://updates.example.org/nyxus/$arch"
NAME = "nyxus-suxyn-2026.12.31-x86_64.iso"
# a test must not read the person's own git settings
GIT = {**os.environ, "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_SYSTEM": os.devnull, "GIT_AUTHOR_NAME": "T", "GIT_AUTHOR_EMAIL": "t@example.org",
       "GIT_COMMITTER_NAME": "T", "GIT_COMMITTER_EMAIL": "t@example.org", "PYTHONDONTWRITEBYTECODE": "1"}
for _k in [k for k in GIT if k in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE")]:
    del GIT[_k]


def run(root: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run([sys.executable, "-I", str(REPO / TOOL), "--root", str(root), *args], capture_output=True, text=True, env=GIT)


def git(root: Path, *args: str) -> None:
    subprocess.run(["git", "-C", str(root), "-c", "commit.gpgsign=false", *args], check=True, capture_output=True, env=GIT)


def tracked() -> list[str]:
    r = subprocess.run(["git", "-C", str(REPO), "ls-files", "-z", "--cached", "--others", "--exclude-standard"], capture_output=True, text=True, env=GIT)
    if r.returncode == 0 and r.stdout:
        return [n for n in r.stdout.split("\0") if n]
    return [str(p.relative_to(REPO)) for p in REPO.rglob("*") if p.is_file() or p.is_symlink()]


def small_copy(root: Path) -> None:
    """Every file of the tree as a name, and what the check reads as a real copy: a whole copy would be gigabytes."""
    real = re.compile(r"(?:docs/.*|[^/]+\.md|LICENSE|applications/.*|quickshell/(?:SettingsCatalog|SetPageWidgets)\.qml|quickshell/wallpaper-set\.list|"
                      r"bin/nyxus-screensaver|iso-builder/(?:packages\.x86_64|RELEASE-NOTES\.md|README\.md)|" + re.escape(CONF) + r"|hypr/walls/.*)")
    for rel in tracked():
        src, dst = REPO / rel, root / rel
        if rel.startswith(("archive/", "personal/", "ledger-src/", "legacy/", "portals/", "machines/")) or not (src.exists() or src.is_symlink()):
            continue
        dst.parent.mkdir(parents=True, exist_ok=True)
        if src.is_symlink():
            dst.symlink_to(os.readlink(src))
        elif rel.startswith("hypr/walls/"):
            dst.write_bytes(src.read_bytes()[:64])                     # its size stands in the first bytes
        elif real.fullmatch(rel):
            shutil.copyfile(src, dst)
        else:
            dst.write_bytes(b"")
    git(root, "init", "-q", "-b", "main")
    git(root, "add", "-A")
    git(root, "commit", "-q", "-m", "a small copy")


def made_up_image(folder: Path, packages: int) -> Path:
    iso = folder / NAME
    iso.write_bytes(b"not an image, " * 5000)
    data = iso.read_bytes()
    sha = hashlib.sha256(data).hexdigest()
    Path(f"{iso}.sha256").write_text(f"{sha}  {NAME}\n")
    Path(f"{iso}.b2").write_text(f"{hashlib.blake2b(data).hexdigest()}  {NAME}\n")
    Path(f"{iso}.sig").write_text("-----BEGIN PGP SIGNATURE-----\n")
    # the lines iso-builder/build-iso.sh writes
    Path(f"{iso}.buildinfo").write_text(f"# nyxus-suxyn build record\niso              = {NAME}\niso_size_bytes   = {len(data)}\niso_date         = 2026.12.31\n"
                                        f"source_date_epoch= 1798700000\ngit_commit       = 0123abcd\ngit_branch       = main\ngit_dirty        = no\n"
                                        f"package_count    = {packages}\nsha256           = {sha}\n")
    return iso


class ThisTree(unittest.TestCase):
    def test_it_passes(self):
        r = run(REPO)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_the_build_still_writes_what_is_read(self):
        build = (REPO / "iso-builder/build-iso.sh").read_text(encoding="utf-8")
        for key in ("iso", "iso_size_bytes", "git_commit", "git_dirty", "package_count", "sha256"):
            self.assertRegex(build, rf"(?m)^{key} *= \$", f"build-iso.sh no longer writes {key} into .buildinfo")


class InACopy(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.root = Path(cls.tmp.name) / "tree"
        cls.root.mkdir()
        small_copy(cls.root)
        out = Path(cls.tmp.name) / "out"
        out.mkdir()
        packages = sum(1 for ln in (cls.root / "iso-builder/packages.x86_64").read_text().splitlines() if ln.strip() and not ln.lstrip().startswith("#"))
        cls.iso = made_up_image(out, packages)
        cls.unfilled = run(cls.root)
        cls.unfilled_release = run(cls.root, "--release")
        cls.filled = run(cls.root, "--fill", str(cls.iso), "--url", URL, "--channel", CHANNEL, "--date", "2026-12-31")
        git(cls.root, "add", "-A")
        git(cls.root, "commit", "-q", "-m", "filled in")

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def setUp(self):
        self.addCleanup(self.put_back)

    def put_back(self):
        git(self.root, "reset", "-q", "--hard", "HEAD")
        git(self.root, "clean", "-fdq")

    def change(self, rel: str, old: str, new: str) -> None:
        p = self.root / rel
        text = p.read_text(encoding="utf-8")
        self.assertIn(old, text, f"{rel}: the sample no longer fits the page")
        p.write_text(text.replace(old, new, 1), encoding="utf-8")

    def add(self, rel: str, text: str) -> None:
        with (self.root / rel).open("a", encoding="utf-8") as f:
            f.write(text)

    def found(self, kind: str, words: str, *args: str) -> None:
        r = run(self.root, *args)
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertRegex(r.stdout, rf"(?m)^FAIL {kind}")
        self.assertIn(words, r.stdout)

    # ── filling in ──
    def test_open_facts_stop_only_the_release(self):
        if "OPEN the image of" not in self.unfilled.stdout:
            self.skipTest("the facts of this release are filled in already")
        self.assertEqual(self.unfilled.returncode, 0, self.unfilled.stdout + self.unfilled.stderr)
        self.assertEqual(self.unfilled_release.returncode, 1)
        self.assertIn("FAIL the image of", self.unfilled_release.stdout)

    def test_filled(self):
        self.assertEqual(self.filled.returncode, 0, self.filled.stdout + self.filled.stderr)
        facts = json.loads((self.root / "docs/release.json").read_text())
        image = facts["releases"][0]["image"]
        self.assertEqual((image["name"], image["commit"], image["url"], image["released"]), (NAME, "0123abcd", URL, "2026-12-31"))
        sha = hashlib.sha256(self.iso.read_bytes()).hexdigest()
        for rel in ("README.md", "docs/ISO.md", "docs/index.html"):
            text = (self.root / rel).read_text(encoding="utf-8")
            with self.subTest(rel):
                for end in ("", ".sha256", ".b2", ".sig", ".buildinfo"):
                    self.assertEqual(len(re.findall(re.escape(f"{URL}/{NAME}{end}") + r"[)\"]", text)), 1, end)
                self.assertIn(sha, text)
                if rel != "docs/index.html":   # the page leaves the commit out; README and ISO.md keep it
                    self.assertIn("0123abcd", text)
                self.assertNotIn("not published yet", text)
        for rel in ("README.md", "docs/index.html"):
            text = (self.root / rel).read_text(encoding="utf-8")
            self.assertIn(f"sudo dd if={NAME} of=/dev/sdX", text)
            self.assertIn(f"gpg --verify {NAME}.sig {NAME}", text)
            self.assertNotIn("2026.12.20", text)
        self.assertIn(f"## {facts['version']} <!-- release:date -->(2026-12-31)<!-- /release:date -->", (self.root / "CHANGELOG.md").read_text())
        self.assertIn(CHANNEL, (self.root / "docs/UPGRADING.md").read_text())

    def test_a_withdrawn_image_has_no_link(self):
        # in the copy, the image before this one is taken down, whether or not it really was
        path = self.root / "docs/release.json"
        facts = json.loads(path.read_text())
        old = facts["releases"][1]["image"]
        old.update(withdrawn="2026-12-31", why="a test takes it down.")
        path.write_text(json.dumps(facts, indent=2, ensure_ascii=False) + "\n")
        r = run(self.root, "--write")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        text = (self.root / "docs/ISO.md").read_text(encoding="utf-8")
        self.assertIn(f"`{old['name']}`", text)
        self.assertIn(f"withdrawn on {old['withdrawn']}", text)
        self.assertNotIn(f"{old['url']}/", text)

    def test_twice_is_once(self):
        r = run(self.root, "--write")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertNotIn("wrote", r.stdout)

    def test_the_release_check_passes_when_nothing_is_open(self):
        r = run(self.root, "--release")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_a_wrong_image_is_refused(self):
        for end, old, new in ((".sha256", "", "0" * 64), (".b2", "", "0" * 128), (".buildinfo", "git_dirty        = no", "git_dirty        = yes"),
                              (".buildinfo", "iso_size_bytes   = ", "iso_size_bytes   = 1")):
            with self.subTest(end + new[:20]):
                p = Path(f"{self.iso}{end}")
                was = p.read_text()
                p.write_text(was.replace(old, new, 1) if old else new + was[len(new):])
                try:
                    r = run(self.root, "--fill", str(self.iso), "--url", URL)
                finally:
                    p.write_text(was)
                self.assertEqual(r.returncode, 2, r.stdout + r.stderr)
                self.assertNotIn("wrote", r.stdout)
        r = run(self.root, "--fill", str(self.iso), "--url", "http://not-secure.example.org")
        self.assertEqual(r.returncode, 2)
        self.assertIn("nothing was written", r.stderr)

    def test_a_channel_without_its_arch_is_refused(self):
        page = (self.root / "docs/UPGRADING.md").read_text(encoding="utf-8")
        for bad in (CHANNEL.replace("/$arch", ""), CHANNEL.replace("$arch", ""), CHANNEL.replace("$arch", "arch"), CHANNEL.replace("https", "http")):
            for how in (("--write",), ("--fill", str(self.iso), "--url", URL)):
                with self.subTest(bad, how=how[0]):
                    r = run(self.root, *how, "--channel", bad)
                    self.assertEqual(r.returncode, 2, r.stdout + r.stderr)
                    self.assertIn("nothing was written", r.stderr)
                    self.assertIn("single quotes", r.stderr)
                    self.assertEqual((self.root / "docs/UPGRADING.md").read_text(encoding="utf-8"), page)
        r = run(self.root, "--write", "--channel", CHANNEL.replace("$arch", "x86_64"))
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        for rel in (TOOL, "docs/RELEASING.md"):
            for said in re.findall(r"--channel (['\"<h]\S+)", (REPO / rel).read_text(encoding="utf-8")):
                self.assertRegex(said, r"^'https://.*/\$arch'", f"{rel} shows the address without single quotes")

    # ── one fault at a time ──
    def test_a_wrong_version(self):
        self.add("docs/BUILDING.md", "\nThis is for version 3.1 only.\n")
        self.found("version", "names version 3.1")

    def test_a_wrong_count(self):
        self.change("docs/index.html", "58 Settings pages", "57 Settings pages")
        self.found("count", '57 Settings pages", the tree has 58')
        run(self.root, "--write")
        self.assertEqual(run(self.root).returncode, 0, "--write puts the counts right")

    def test_a_wrong_count_in_words(self):
        self.add("docs/BUILDING.md", "\nSixteen apps, written for this desktop.\n")
        self.found("count", 'Sixteen apps", the tree has 17 apps')
        run(self.root, "--write")
        self.assertIn("\nSeventeen apps, written for this desktop.", (self.root / "docs/BUILDING.md").read_text(encoding="utf-8"))

    def test_a_wrong_icon_count(self):
        have = {n: self.root.joinpath(n).read_text(encoding="utf-8") for n in ("docs/ASSET-MANIFEST.md", "docs/ICONS-4K.md")}
        said = re.search(r"\((\d+) colour icons, (\d+) symbolic twins", have["docs/ASSET-MANIFEST.md"])
        self.change("docs/ASSET-MANIFEST.md", said.group(0), said.group(0).replace(said.group(1), "121").replace(said.group(2), "49"))
        self.found("count", '49 symbolic twins"')
        run(self.root, "--write")
        for name, text in have.items():
            self.assertEqual(self.root.joinpath(name).read_text(encoding="utf-8"), text, name)

    def test_a_number_that_means_something_else_is_left_alone(self):
        self.add("docs/BUILDING.md", "\nGTK 4 apps, a column of three widgets, and 1.0 had five wallpapers.\n")
        self.assertEqual(run(self.root).returncode, 0)

    def test_a_wrong_checksum(self):
        sha = hashlib.sha256(self.iso.read_bytes()).hexdigest()
        self.change("README.md", f"SHA-256: `{sha}`", "SHA-256: `" + "0" * 64 + "`")
        self.found("release", "README.md: the block release:image is not what docs/release.json gives")

    def test_a_checksum_in_the_changelog(self):
        self.add("CHANGELOG.md", "\n" + "1" * 64 + "\n")
        self.found("typed", "gives a checksum that docs/release.json does not know")

    def test_a_fact_typed_by_hand(self):
        self.add("docs/BUILDING.md", f"\nThe image is {NAME}.\n")
        self.found("typed", f"docs/BUILDING.md: the image name {NAME} is typed by hand")

    def test_a_lost_mark(self):
        self.change("docs/ISO.md", "<!-- /release:image -->", "")
        self.found("release", "docs/ISO.md: the block release:image is gone")

    def test_the_guide_holds_no_fact_of_the_bake(self):
        self.add("docs/USER-GUIDE.md", "\n<!-- release:date --><!-- /release:date -->\n")
        self.found("release", "docs/USER-GUIDE.md: it is baked into the image")

    def test_dead_links(self):
        for text, words in (("[a](no-such-page.md)", "no-such-page.md leads nowhere"), ("[a](ISO.md#no-such-place)", "names a place that is not on docs/ISO.md"),
                            ("![a](assets/no-such-picture.jpg)", "no-such-picture.jpg leads nowhere")):
            with self.subTest(text):
                self.add("docs/BUILDING.md", f"\n{text}\n")
                self.found("link", words)
                self.put_back()
        on = "https://github.com/Joeythekidd/Nyxus-Suxyn/blob/main/"
        for new, words in ((f"{on}docs/UPGRADINGS.md", "UPGRADINGS.md leads nowhere"), (f"{on}docs/UPGRADING.md#no-such-place", "names a place that is not on docs/UPGRADING.md"),
                           (f"{on}archive/README.md", "leads nowhere"), ("UPGRADING.md", "UPGRADING.md opens as plain text on the web site")):
            with self.subTest(new):
                self.change("docs/index.html", f'href="{on}docs/UPGRADING.md"', f'href="{new}"')
                self.found("link", words)
                self.put_back()

    def test_a_link_the_public_does_not_have(self):
        (self.root / "archive").mkdir()
        (self.root / "archive/note.md").write_text("x\n")
        self.add("docs/BUILDING.md", "\n[a](../archive/note.md)\n")
        self.found("link", "leads into archive/, which the public repository does not carry")

    def test_a_picture_nobody_listed(self):
        (self.root / "docs/assets/shot-new.jpg").write_bytes(b"x")
        self.found("picture", "docs/assets/shot-new.jpg is not listed")

    def test_a_source_that_is_gone(self):
        self.change("docs/PICTURES.md", "`quickshell/Calculator.qml`", "`quickshell/Calculators.qml`")
        self.found("picture", "shot-calculator.jpg names quickshell/Calculators.qml, which is not in the tree")

    def test_an_old_picture(self):
        head = subprocess.run(["git", "-C", str(self.root), "rev-parse", "HEAD"], capture_output=True, text=True, env=GIT).stdout.strip()
        try:
            self.add("quickshell/Calculator.qml", "// a new look\n")
            git(self.root, "commit", "-q", "-am", "the calculator changes")
            self.assertEqual(run(self.root).returncode, 0, "an old picture stops only the release")
            self.found("picture", "shot-calculator.jpg: 1 change(s) to what it shows since it was taken", "--release")
            listed = run(self.root, "--pictures").stdout
            self.assertRegex(listed, r"(?m)^retake shot-calculator\.jpg")
            self.assertRegex(listed, r"(?m)^good   shot-clock\.jpg")
            self.add("docs/assets/shot-calculator.jpg", "taken again")
            git(self.root, "commit", "-q", "-am", "the picture is taken again")
            self.assertEqual(run(self.root, "--release").returncode, 0)
        finally:
            git(self.root, "reset", "-q", "--hard", head)

    # ── what a person with 1.0 types ──
    def test_the_channel_commands(self):
        text = (self.root / "docs/UPGRADING.md").read_text(encoding="utf-8")
        block = re.search(r"<!-- release:channel -->\n```bash\n(.*?)```", text, re.S).group(1)
        conf = Path(self.tmp.name) / "pacman.conf"
        shutil.copyfile(REPO / CONF, conf)
        before = conf.read_text()
        lines = [ln for ln in block.replace("\\\n", "").splitlines() if ln.startswith("sudo ")]
        self.assertEqual(len(lines), 2)
        script = "\n".join(lines).replace("sudo ", "").replace("/etc/pacman.conf", str(conf))
        for _time in range(2):
            subprocess.run(["bash", "-euc", script], check=True)
            changed = [(a, b) for a, b in zip(before.splitlines(), conf.read_text().splitlines()) if a != b]
            self.assertEqual(changed, [("#[nyxus]", "[nyxus]"), ("#SigLevel = Required DatabaseRequired", "SigLevel = Required DatabaseRequired"),
                                       ("#Server = NYXUS_CHANNEL_SERVER", f"Server = {CHANNEL}")])
            self.assertEqual(Path(f"{conf}.before-nyxus").read_text(), before, "the copy to go back to is the first one")


class OnAHomeFolder(unittest.TestCase):
    """The commands of docs/UPGRADING.md, as they stand there, in a made-up home folder. /etc/skel is this tree's hypr/."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home, self.skel = Path(tmp.name) / "home", Path(tmp.name) / "skel"
        self.hypr = self.home / ".config/hypr"
        small = shutil.ignore_patterns("walls")
        shutil.copytree(REPO / "hypr", self.skel / ".config/hypr", ignore=small)
        shutil.copytree(REPO / "hypr", self.hypr, ignore=small)
        for f in self.hypr.rglob("*.conf"):
            f.write_text(f"# 1.0\n{f.name}\n")
        (self.hypr / "conf.d/nyxus-gamemode.conf").unlink()                       # 1.0 did not have it
        self.page = (REPO / "docs/UPGRADING.md").read_text(encoding="utf-8")
        self.blocks = [re.sub(r"(?m)^ +(?=\S)", "", b) for b in re.findall(r"```bash\n(.*?)```", self.page, re.S)]

    def type(self, start: str, ok: bool = True) -> None:
        block = [b for b in self.blocks if b.startswith(start)]
        self.assertEqual(len(block), 1, start)
        r = subprocess.run(["bash", "-c", block[0].replace("/etc/skel", str(self.skel))], env={"PATH": os.environ["PATH"], "HOME": str(self.home)}, capture_output=True, text=True)
        self.assertEqual(r.returncode == 0, ok, r.stderr)

    @staticmethod
    def all(folder: Path) -> dict[str, str]:
        return {str(p.relative_to(folder)): p.read_text() for p in folder.rglob("*") if p.is_file()}

    def test_the_new_hyprland_files(self):
        before, new = self.all(self.hypr), self.all(self.skel / ".config/hypr")
        self.type("cp -a ~/.config/hypr ~/.config/hypr.before-2.0")
        now = self.all(self.hypr)
        taken = {n for n in now if now[n] == new[n]} - {n for n in before if before[n] == new[n]}
        self.assertEqual(taken, {"hyprland.conf", *(f"conf.d/nyxus-{n}.conf" for n in ("gamemode", "hyprland-flair", "services", "window-mode"))})
        self.assertEqual({n: t for n, t in now.items() if n not in taken}, {n: t for n, t in before.items() if n not in taken}, "the rest stays, the times of Settings > Power too")
        back = "ls -d ~/.config/hypr.before-2.0"
        self.type(back)
        self.assertEqual(self.all(self.hypr), before)
        self.type(back, ok=False)                                                 # typed again: there is no copy left to put in its place
        self.assertEqual(self.all(self.hypr), before)

    def test_no_way_back_without_a_copy(self):
        before = self.all(self.hypr)
        self.type("ls -d ~/.config/hypr.before-2.0", ok=False)
        self.assertEqual(self.all(self.hypr), before)

    def test_nothing_is_replaced_without_a_copy(self):
        before = self.all(self.hypr)
        (self.home / ".config/hypr.before-2.0").write_text("in the way")
        self.type("cp -a ~/.config/hypr ~/.config/hypr.before-2.0", ok=False)
        self.assertEqual(self.all(self.hypr), before)

    def test_settings_power_writes_that_file(self):
        self.assertIn("/hypr/hypridle.conf", (REPO / "quickshell/SetPagePower.qml").read_text(encoding="utf-8"))
        self.assertIn("Settings > Power writes your choices into it", self.page)

    def test_the_own_copy_of_the_desktop(self):
        own, here = [self.home / f".config/quickshell.own-2026{n}" for n in ("1224-101112", "1225-101112")], self.home / ".config/quickshell"
        put = "ls -d ~/.config/quickshell.own-*"
        aside = self.home / ".config/quickshell.links-2.0"
        self.type(put, ok=False)
        self.assertFalse(here.exists(), "no copy: nothing happens")
        for folder in own:
            folder.mkdir()
            (folder / "shell.qml").write_text(folder.name)
        here.mkdir()                                                              # step 3 left a small folder with two links in the old place
        (here / "shell.qml").symlink_to("/usr/share/nyxus/shell.qml")
        self.type(put, ok=False)
        self.assertTrue(all((f / "shell.qml").is_file() for f in own) and aside.is_dir() and not here.exists(), "two copies: neither is touched, and the last line is typed again with one name")
        shutil.rmtree(own[1])
        aside.rename(here)
        self.type(put)
        self.assertEqual((here / "shell.qml").read_text(), own[0].name)
        self.assertTrue((aside / "shell.qml").is_symlink(), "the folder with the links is moved aside, not lost")
        self.type(put, ok=False)
        self.assertEqual((here / "shell.qml").read_text(), own[0].name, "a desktop that is there stays")
        # nyxus-shell-mode names the folder so, and says what the page builds on: no copy and no package is no desktop
        tool = (REPO / "bin/nyxus-shell-mode").read_text(encoding="utf-8")
        self.assertIn('dest="${USER_DIR}.own-$(date', tool)
        undo = self.page.index("nyxus-update --rollback --dry-run")
        self.assertLess(self.page.index("in every account that did step 3"), undo, "the safe step stands before the command")

    def test_the_old_password_is_needed_again(self):
        before = self.page.split("```bash\npasswd\n```")[0]
        self.assertIn("**Keep the old password at hand.**", before, "the warning stands before the command")


class OnAPhone(unittest.TestCase):
    def test_long_code_wraps(self):
        """One path in <code> that did not wrap made the page 461 px wide on a 390 px phone."""
        for page in ("docs/index.html", "docs/control-hub/index.html", "docs/pocket/index.html"):
            css = "".join(re.findall(r"<style>(.*?)</style>", (REPO / page).read_text(encoding="utf-8"), re.S))
            for rule in re.findall(r"(?m)^\s*code(?:, [\w., ]+)? \{([^}]*)\}", css):
                with self.subTest(page):
                    self.assertNotIn("nowrap", rule)


if __name__ == "__main__":
    unittest.main(verbosity=1)
