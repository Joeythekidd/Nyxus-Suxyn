#!/usr/bin/env python3
"""The pages under the front page: docs/built, docs/security, docs/help, docs/news, docs/story and docs/site.css.

    python3 tests/test_site_pages.py

A page may be missing: they go online one after the other. Whatever is there must be whole. Every link leads somewhere,
the menus name the pages that exist and no other, nothing is loaded from outside, and each fact is held against the file
it comes from. When a fact changes in the program, the page fails here until it says so too.
"""
from __future__ import annotations

import datetime
import html
from html.parser import HTMLParser
import json
from pathlib import Path
import re
import struct
import unittest

REPO = Path(__file__).resolve().parent.parent
DOCS = REPO / "docs"
NAMES = {"built": "How it’s built", "security": "Security", "help": "Help", "news": "News", "story": "Story"}
HERE = [k for k in NAMES if (DOCS / k / "index.html").is_file()]
GH = "https://github.com/Joeythekidd/Nyxus-Suxyn"
# Documents that are not for the public, or not part of the source that is published.
PRIVATE = ("MAINTAINING.md", "RELEASE-CHECKLIST", "LICENSES-AUDIT", "SYSTEM-BLUEPRINT", "docs/history", "archive/", "personal/", "legacy/", "machines/")
VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"}


def read(rel: str) -> str:
    return (REPO / rel).read_text(encoding="utf-8")


class Page(HTMLParser):
    def __init__(self, key: str) -> None:
        super().__init__(convert_charrefs=True)
        self.key, self.path = key, DOCS / key / "index.html"
        self.html = self.path.read_text(encoding="utf-8")
        self.open: list[str] = []
        self.bad: list[str] = []
        self.ids: list[str] = []
        self.links: list[tuple[str, str]] = []
        self.imgs: list[dict] = []
        self.menus: list[list[tuple[str, str, bool]]] = []
        self.loads: list[str] = []
        self.tags: list[str] = []
        self.words: list[str] = []
        self._a: tuple[str, bool] | None = None
        self._at = ""
        self.feed(self.html)
        self.close()
        self.text = re.sub(r"\s+", " ", " ".join(self.words)).strip()

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        self.tags.append(tag)
        if tag not in VOID:
            self.open.append(tag)
        if a.get("id"):
            self.ids.append(a["id"])
        if tag == "nav":
            self.menus.append([])
        if tag == "a":
            self._a, self._at = (a.get("href", ""), a.get("aria-current") == "page"), ""
        if tag == "img":
            self.imgs.append(a)
        for k in ("src", "poster", "srcset", "data"):
            if a.get(k):
                self.loads.append(a[k])
        if tag == "link":
            self.loads.append(a.get("href", ""))

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)
        if tag not in VOID:
            self.open.pop()

    def handle_endtag(self, tag):
        if not self.open or self.open.pop() != tag:
            self.bad.append(tag)
        if tag == "a" and self._a:
            self.links.append((self._a[0], self._at.strip()))
            if "nav" in self.open:
                self.menus[-1].append((self._a[0], self._at.strip(), self._a[1]))
            self._a = None

    def handle_data(self, data):
        if "head" not in self.open and "body" in self.open:
            self.words.append(data)
        if self._a:
            self._at += data


def picture_size(path: Path) -> tuple[int, int]:
    b = path.read_bytes()
    if b[:8] == b"\x89PNG\r\n\x1a\n":
        return struct.unpack(">II", b[16:24])
    if b[:4] == b"RIFF":
        if b[12:16] == b"VP8 ":
            w, h = struct.unpack("<HH", b[26:30])
            return w & 0x3FFF, h & 0x3FFF
        if b[12:16] == b"VP8X":
            return int.from_bytes(b[24:27], "little") + 1, int.from_bytes(b[27:30], "little") + 1
        n = int.from_bytes(b[21:25], "little")
        return (n & 0x3FFF) + 1, ((n >> 14) & 0x3FFF) + 1
    i = 2
    while i < len(b):
        mark, size = b[i + 1], int.from_bytes(b[i + 2:i + 4], "big")
        if 0xC0 <= mark <= 0xCF and mark not in (0xC4, 0xC8, 0xCC):
            return int.from_bytes(b[i + 7:i + 9], "big"), int.from_bytes(b[i + 5:i + 7], "big")
        i += 2 + size
    raise ValueError(path)


PAGES = {k: Page(k) for k in HERE}


class EveryPage(unittest.TestCase):
    def each(self):
        return list(PAGES.values())

    def test_there_are_pages(self):
        self.assertTrue(HERE)

    def test_whole(self):
        for p in self.each():
            self.assertEqual((p.bad, p.open), ([], []), "a tag is not closed")
            self.assertEqual(p.tags.count("h1"), 1)
            self.assertEqual(len(p.ids), len(set(p.ids)), "two parts with one name")
            self.assertIn('<html lang="en">', p.html)
            self.assertIn('<link rel="stylesheet" href="../site.css" />', p.html)
            self.assertIn('content="https://nyxussuxyn.com/%s/"' % p.key, p.html)

    def test_nothing_from_outside_and_no_script(self):
        sheet = read("docs/site.css")
        self.assertNotRegex(sheet, r"https?:|//[a-z]|@import")
        for f in re.findall(r"url\(([^)]+)\)", sheet):
            self.assertTrue((DOCS / f).is_file(), f)
        for p in self.each():
            for bad in ("script", "iframe", "form", "object", "embed", "style"):
                self.assertNotIn(bad, p.tags)
            self.assertNotRegex(p.html, r"\son[a-z]+=")
            for u in p.loads:
                self.assertFalse(re.match(r"(https?:)?//", u), u)

    def test_menus(self):
        for p in self.each():
            self.assertEqual(len(p.menus), 2, "one menu at the top and one at the foot")
            for m in p.menus:
                named = [(h, t, c) for h, t, c in m if t in NAMES.values()]
                self.assertEqual([t for _h, t, _c in named], [NAMES[k] for k in HERE], "the menu names the pages there are, and no other")
                for h, t, c in named:
                    k = next(k for k, v in NAMES.items() if v == t)
                    self.assertEqual((h, c), ("./", True) if k == p.key else ("../%s/" % k, False))
                self.assertEqual(m[0][:2], ("../", "Nyxus Suxyn"))
            self.assertIn(("../#get", "Get it", False), p.menus[0])

    def test_links(self):
        for p in self.each():
            for href, words in p.links:
                self.assertTrue(words, "a link without words: " + href)
                for w in PRIVATE:
                    self.assertNotIn(w, href)
                self.assertNotRegex(href, r"github\.io/Nyxus-Suxyn|\.r2\.dev|^/")
                m = re.match(re.escape(GH) + r"/(?:blob|raw|tree)/main/([^#]+)(?:#(.+))?$", href)
                if m:
                    f = REPO / m[1]
                    self.assertTrue(f.exists(), href)
                    if m[2] and f.suffix == ".md":
                        heads = {re.sub(r"[^\w\- ]", "", h.lower()).strip().replace(" ", "-") for h in re.findall(r"^#+ (.+)$", f.read_text(encoding="utf-8"), re.M)}
                        self.assertIn(m[2], heads, href)
                    continue
                if re.match(r"(https?|mailto):", href):
                    self.assertRegex(href, r"^(%s(#readme|/issues|/discussions|/security/advisories/new)?$|https://(download\.)?nyxussuxyn\.com/|https://www\.youtube\.com/@NyxusSuxyn$|https://joeythekidd\.github\.io/Nyxus-Control-Hub/$|mailto:Nyxus\.Suxyn@gmail\.com$)" % re.escape(GH))
                    continue
                part, _, name = href.partition("#")
                target = (p.path.parent / part).resolve() if part else p.path
                target = target / "index.html" if target.is_dir() else target
                self.assertTrue(target.is_file(), href)
                if name:
                    self.assertRegex(target.read_text(encoding="utf-8"), r'\bid="%s"' % re.escape(name), href)

    def test_pictures(self):
        for p in self.each():
            for a in p.imgs:
                f = (p.path.parent / a["src"]).resolve()
                self.assertTrue(f.is_file(), a["src"])
                self.assertEqual((int(a["width"]), int(a["height"])), picture_size(f), a["src"])
                self.assertIn("alt", a)
                if not a["src"].endswith("horizon.webp"):
                    self.assertGreater(len(a["alt"]), 40, "say what is in the picture: " + a["src"])

    def test_words(self):
        for p in self.each():
            self.assertNotRegex(p.text, r"!|\bTODO\b|(?i:lorem|coming soon|placeholder|worktree|ticket|verifier|simply|just click)")
            self.assertNotRegex(p.text, r"(?i)\b(opus|sonnet|fable|gemini|codex|claude|grok)\b")
            self.assertNotRegex(p.html, r"/home/\w|/tmp/|localhost|127\.0\.0\.1")
            # Nothing on these pages puts another system down, or claims to be the only one or the first.
            self.assertNotRegex(p.text, r"(?i)\b(unlike|no other|better than|(most|other) (linux )?(systems|desktops|distros|distributions)|the (only|first|best) (linux|desktop|system|distro))\b")
            self.assertIn("with the help of AI", p.text)
            self.assertIn("GPL-3.0-or-later", p.text)
            for part in re.findall(r"<p\b[^>]*>([\s\S]*?)</p>", p.html):
                for s in re.split(r"(?<=[.?:])\s+", re.sub(r"<[^>]+>", "", part)):
                    self.assertLess(len(s.split()), 28, "a long sentence: " + s)


@unittest.skipUnless("help" in PAGES, "no help page yet")
class Help(unittest.TestCase):
    def setUp(self):
        self.p = PAGES["help"]
        self.t = self.p.text

    def test_the_warning_comes_first(self):
        self.assertLess(self.t.index("Installing erases the disk you choose."), self.t.index("What you need A 64-bit") if "What you need A 64-bit" in self.t else self.t.index("A 64-bit PC"))
        self.assertIn("A spare computer is the best place to start.", self.t)

    def test_what_would_be_lost_is_said(self):
        """Each of these keeps a person from losing something for good, or tells what goes online without being asked."""
        for t in ("Does the computer have Windows? Save its BitLocker recovery key first: Windows may ask for it afterwards.",
                  "Nobody can recover a forgotten passphrase: without it, everything on the disk is lost. Write it down and keep it somewhere safe.",
                  "Some things go online by themselves: the clock, the network check, the search for updates and the Earth pictures on the lock screen."):
            self.assertIn(t, self.t)
        self.assertRegex(self.t, r"Super \+ Q asks it to close\. If it stays, press Ctrl \+ Shift \+ Esc ?, pick the app and choose Force quit ?\. What was not saved in it is lost\.")
        self.assertRegex(read("hypr/hyprland.conf"), r"(?m)^bind = CTRL SHIFT, Escape, +exec, nyxus-sysmon")
        self.assertIn('qsTr("Force quit"), hint: qsTr("Shift+Del")', read("quickshell/Sysmon.qml"))
        by_itself = re.search(r"\*\*By itself, on a new installation:\*\*([\s\S]*?)\n  - \*\*", read("docs/USER-GUIDE.md"))[1]
        for t in ("Clock:", "Network check", "Updates:", "Pictures of Earth for the lock screen"):
            self.assertIn(t, by_itself)

    def test_requirements(self):
        table = read("iso-builder/RELEASE-NOTES.md")
        for name, least, better in (("RAM", "4 GB", "8 GB"), ("Disk", "25 GB", "40 GB"), ("USB stick", "8 GB", "16 GB")):
            row = re.search(r"^\| %s \| ([^|]+) \| ([^|]+) \|" % name, table, re.M)
            self.assertTrue(row and row[1].strip() == least and row[2].strip().startswith(better), name)
        for s in ("4 GB. 8 GB is better.", "25 GB. 40 GB or more is better.", "8 GB or larger.", "older than GTX 16xx and RTX 20xx"):
            self.assertIn(s, self.t)

    def test_release_facts_are_the_front_pages(self):
        front = read("docs/index.html")
        for n in ("image-html", "sum-html", "files-html", "check-html", "write-html"):
            both = [re.findall(r"<!-- release:%s -->([\s\S]*?)<!-- /release:%s -->" % (n, n), h) for h in (front, self.p.html)]
            self.assertEqual(len(both[1]), 1, n)
            if both[0]:
                self.assertEqual(both[0][0], both[1][0], n)
        facts = json.dumps(json.loads(read("docs/release.json")))
        self.assertIn(re.search(r"The SHA-256 is (\w{64})", self.t)[1], facts)

    def test_the_installer_asks_in_this_order(self):
        steps = re.findall(r"^      - (\S+)$", re.search(r"- show:\n([\s\S]*?)- exec:", read("iso-builder/profile/airootfs/etc/calamares/settings.conf"))[1], re.M)
        self.assertEqual([s for s in steps if "@" not in s], ["welcome", "locale", "partition", "keyboard", "users", "summary"])
        at = [self.t.index(s) for s in ("Language and time zone.", "The disk. Erase disk", "Encrypt system, on the same page", "Your keyboard.", "Your name and your passwords.", "The summary.")]
        self.assertEqual(at, sorted(at))
        self.assertRegex(read("iso-builder/profile/airootfs/etc/calamares/modules/users.conf"), r"minLength: 8\b")
        self.assertIn("Eight characters or more.", self.t)
        self.assertRegex(read("iso-builder/profile/airootfs/etc/calamares/modules/partition.conf"), r"enableLuksAutomatedPartitioning: *true")

    def test_names_on_the_screen(self):
        self.assertIn("Basic Graphics (nomodeset)", self.t)
        self.assertIn("Basic Graphics (nomodeset)", read("iso-builder/profile/efiboot/loader/entries/03-suxyn-basic-graphics.conf"))
        self.assertIn("Nyxus Suxyn (recovery)", self.t)
        self.assertIn("Nyxus Suxyn (recovery)", read("iso-builder/profile/airootfs/etc/grub.d/41_nyxus_recovery"))
        self.assertIn("nyx:nyx", read("iso-builder/profile/airootfs/root/customize_airootfs.sh"))
        self.assertTrue((REPO / "bin/nyxus-doctor").is_file())

    def test_keys(self):
        conf = read("hypr/hyprland.conf") + read("hypr/conf.d/nyxus-window-mode.conf")
        for key, does in (("Q", "killactive"), ("Space", "launcher"), ("slash", "nyxus keys"), ("X", "nyxus power"), ("I", "qmlsettings")):
            self.assertRegex(conf, r"(?m)^bind = \$mod, +%s, .*%s" % (key, does))
        for key in ("Q", "Space", "/", "I"):
            self.assertRegex(self.t, r"Super \+ %s\b" % re.escape(key) if key != "/" else r"Super \+ /")


@unittest.skipUnless("security" in PAGES, "no security page yet")
class Security(unittest.TestCase):
    def setUp(self):
        self.p = PAGES["security"]
        self.t = self.p.text

    def test_each_protection_has_its_limit(self):
        does, dont = self.p.html.count("<h4>What it does</h4>"), self.p.html.count("<h4>Good to know</h4>")
        self.assertEqual(does, dont)
        self.assertGreaterEqual(does, 10)

    def test_jobs(self):
        ids = free = 0
        for f in (REPO / "polkit/actions").glob("*.policy"):
            for a in re.findall(r"<action id=[\s\S]*?</action>", f.read_text(encoding="utf-8")):
                ids += 1
                free += bool(re.search(r"<allow_active>\s*yes\s*</allow_active>", a))
        self.assertEqual(free, 8)
        self.assertIn("There are %d jobs, each with a rule of its own, and %d of them ask for a password every time." % (ids, ids - free), self.t)

    def test_what_a_person_must_know_is_there(self):
        """The page may be short. These it may never lose: each one is a gap that a person has to close themselves."""
        for s in ("In 2.0 it is off unless you tick Encrypt system while installing. In later versions it is on unless you untick it. It cannot be added later.", "If you forget the passphrase, your files are lost.", "While the computer is on or asleep, the key is in its memory.",
                  "It does not stop a program on your computer from sending something out.", "Most desktop programs have no profile. They can reach what you can reach.",
                  "The AUR, a collection by users, is not signed.", "It does not protect an account that somebody else already controls.", "the ten minutes do not run.",
                  "This is one layer, not a wall", "It must be off to install", "It does not check the rest of the system.", "It is not a backup of your files.",
                  "Nothing installs by itself: you press the button.", "Only the newest version gets repairs.", "Some parts go online by themselves, such as the clock, the search for updates and the Earth pictures on the lock screen.", "Each server sees your internet address.",
                  "The number is a guide, not a guarantee", "every program could read the files that hold the scrambled passwords"):
            self.assertIn(s, self.t)
        self.assertRegex(read("hypr/hyprland.conf"), r"(?m)^bind = \$mod, +L, .*nyxus-lock-guard --now")

    def test_what_is_on(self):
        self.assertRegex(read("iso-builder/profile/airootfs/etc/calamares/modules/shellprocess.conf"), r"nyxus-secure apply firewall=on apparmor=on")
        self.assertRegex(read("iso-builder/profile/airootfs/etc/calamares/modules/partition.conf"), r"luksGeneration: *luks2")
        self.assertRegex(read("iso-builder/profile/airootfs/etc/pacman.conf"), r"(?m)^SigLevel\s*=\s*Required\b")
        self.assertRegex(read("hypr/hyprland.conf"), r"(?m)^\s*enforce_permissions = true")

    def test_lock(self):
        self.assertRegex(read("quickshell/Prefs.qml"), r"property int lock_secs: +600\b")
        self.assertIn("for ten minutes, and before it sleeps", self.t)
        self.assertRegex(read("hypr/hypridle.conf"), r"(?m)^\s*before_sleep_cmd = .*nyxus-lock-guard")
        pin = "".join(f.read_text(encoding="utf-8") for f in (REPO / "libexec").glob("*pin*") if f.is_file())
        self.assertIn("hashlib.scrypt(", pin)
        self.assertIn("os.mkdir(d, 0o700)", pin)

    def test_the_twelve_layers(self):
        self.assertEqual(len(re.findall(r"^\| \d+ \| ", read("docs/SECURITY-V2.md"), re.M)), 12)
        self.assertIn("measures twelve layers", self.t)

    def test_where_to_report(self):
        policy = read("SECURITY.md")
        for s in ("Nyxus.Suxyn@gmail.com", GH + "/security/advisories/new"):
            self.assertIn(s, policy)
            self.assertIn(s, self.p.html)
        self.assertIn("Do you have version 1.0? Update, then change your passwords.", self.t)
        self.assertIn("Do you have version 1.0? Update, then change your passwords.", PAGES["news"].text)
        self.assertIn("Keep the old password at hand: it still opens your saved mail and browser passwords.", PAGES["news"].text)
        self.assertIn("Keep the old password at hand: it still opens your saved mail and browser passwords.", self.t)
        self.assertIn("**Keep the old password at hand.**", read("docs/UPGRADING.md"))


@unittest.skipUnless("built" in PAGES, "no page on how it is built yet")
class Built(unittest.TestCase):
    def setUp(self):
        self.p = PAGES["built"]
        self.t = self.p.text

    def test_the_layers(self):
        self.assertIn("Arch Linux underneath.", self.t)
        self.assertRegex(read("iso-builder/profile/airootfs/etc/pacman.conf"), r"(?m)^\[core\]")
        self.assertIn("Hyprland places them and moves them, on Wayland.", self.t)
        self.assertTrue((REPO / "hypr/hyprland.conf").is_file())
        self.assertIn("It is written with Quickshell.", self.t)
        shell = read("quickshell/shell.qml")
        for part in (r"Bar \{", r"Launcher \{", r"Widgets \{", r"AppSlot \{.*src: \"Settings\.qml\""):
            self.assertRegex(shell, r"(?m)^ +" + part)
        self.assertIn("Calamares, on an image that also runs from a USB stick.", self.t)
        self.assertTrue((REPO / "iso-builder/profile/airootfs/etc/calamares/settings.conf").is_file())

    def test_drawn_while_you_look(self):
        self.assertIn("The sky, the smoke in the bar and the Earth on the lock screen are drawn while you look.", self.t)
        for f in ("quickshell/shaders/headliner.frag", "quickshell/Swirl.qml", "quickshell/shaders/lockearth.frag"):
            self.assertTrue((REPO / f).is_file(), f)

    def test_the_four_pages_hang_under_it(self):
        there = sorted(f.name for f in (DOCS / "craft").glob("*.html"))
        self.assertEqual(sorted(h.rsplit("/", 1)[1] for h, _w in self.p.links if h.startswith("../craft/")), there)
        self.assertEqual(len(there), 4)

    def test_the_numbers_are_the_ones_that_are_counted(self):
        """tests/test_show_page.py counts them in the tree, on the page that gives them in full. Here they must be the same."""
        long_ = DOCS / "details/index.html"
        full = re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", (long_ if long_.is_file() else DOCS / "index.html").read_text(encoding="utf-8")))
        said = re.findall(r"<li><b>([^<]+)</b>([^<]+)</li>", re.search(r'<ul class="nums">([\s\S]*?)</ul>', self.p.html)[1])
        self.assertEqual([w for _n, w in said], ["lines, with tests and comments", "tests", "apps", "Settings pages"])
        for n, w in said:
            self.assertRegex(full, r"(?<![\d.])%s %s" % (re.escape(n), w.split(",")[0]))
        self.assertEqual(dict((w, n) for n, w in said)["apps"], "17")
        self.assertIn("Seventeen, made for this desktop", self.t)

    def test_twelve_wallpapers(self):
        self.assertIn("twelve 4K wallpapers made by code", self.t)
        self.assertIn("Twelve new 4K wallpapers", read("CHANGELOG.md"))

    def test_who_makes_it(self):
        author = re.search(r"^Copyright \(C\) \d{4} (.+)$", read("LICENSE"), re.M)[1]
        self.assertIn("made by %s, with the help of AI" % author, self.t)
        self.assertNotRegex(self.t, r"(?i)\b(verify|double-check|clean copy|agents?|models)\b")      # the page shows the system, not the workshop


@unittest.skipUnless("news" in PAGES, "no news yet")
class News(unittest.TestCase):
    def setUp(self):
        self.p = PAGES["news"]
        self.t = self.p.text
        self.log = read("CHANGELOG.md")
        self.flat = re.sub(r"\s+", " ", self.log)

    def test_every_release_newest_first_with_its_day(self):
        log = [(v, datetime.date.fromisoformat(d)) for v, d in re.findall(r"^## (\d+\.\d+)\.0 (?:<!-- release:date -->)?\((\d{4}-\d\d-\d\d)\)", self.log, re.M)]
        self.assertEqual(re.findall(r"<h2>Version ([\d.]+) <small>([^<]+)</small></h2>", self.p.html),
                         [(v, "%s %d, %d" % (d.strftime("%B"), d.day, d.year)) for v, d in log])
        self.assertEqual([d for _v, d in log], sorted((d for _v, d in log), reverse=True))

    def test_each_thing_is_in_the_changelog(self):
        for page, log in (
                ("Nyxus has an update channel now, and it is on from the start.", "Nyxus has an update channel, and it is on from the start."),
                ("Wallpapers, icons and sounds come as updates too.", "The wallpapers, the look (icons, cursors, sounds, fonts)"),
                ("Twelve new 4K wallpapers come with it.", "Twelve new 4K wallpapers"),
                ("Classic, Open and Board. One click in Settings changes them all.", "One click in Settings > Desktop widgets changes them all."),
                ("A seventh widget shows a photo a day from your Pictures folder.", "Photos is the seventh widget. It shows a picture a day from your Pictures folder."),
                ("Snap a window, and your others are offered for the space that is left.", "After you snap a window, your other windows are offered for the space left over."),
                ("they stay a group.", "stay together as a snap group."),
                ("A PIN or a fingerprint opens the lock screen, if you set them up. The password always works.", "Unlock with an optional PIN or a fingerprint. The password always works."),
                ("You are asked before a program that is not on the allowed list copies the screen.", "A program that is not on the allowed list is asked about before it copies the screen."),
                ("Updates are not cut off when the computer is told to restart.", "Updates are not cut off when Settings closes or the computer is told to restart"),
                ("The Store refuses to remove what the desktop needs.", "the Store refuses to remove what the desktop needs."),
                ("Calendar has a new layout.", "Calendar has a new layout"),
                ("The Phone Organizer copies photos and videos straight off a phone.", "The Phone Organizer copies photos and videos straight off a phone"),
                ("Emptying the Trash no longer follows links out of it.", "Emptying the Trash no longer follows links out of it."),
                ("Going back to a restore point keeps your current passwords and saved networks.", "Restoring from a restore point keeps current passwords and saved networks."),
                ("Alarms ring through Do Not Disturb.", "Alarms ring through Do Not Disturb."),
                ("Right-click works on the bare desktop with a still wallpaper too.", "Right-click works on the bare desktop when a still wallpaper is set."),
                ("Its Nyxus updates were switched off", "In 1.0.0 it was switched off")):
            self.assertIn(page, self.t)
            self.assertIn(log, self.flat)
        self.assertIn("Nothing installs by itself.", self.t)
        self.assertIn("Nothing installs by itself.", re.sub(r"\s+", " ", read("docs/V2-HIGHLIGHTS.md")))
        new = re.search(r"New work on ([^.]+)\.", self.flat)[1]
        for app in re.search(r"There is new work in ([^.]+) and more\.", self.t)[1].split(", "):
            self.assertIn(app, new)

    def test_the_earth_is_not_sold_as_new(self):
        self.assertNotRegex(self.t, r"(?i)\bearth\b")

    def test_whoever_has_1_0_is_told(self):
        self.assertIn("Update, then change your passwords.", self.t)
        self.assertIn("change your passwords then", self.flat)


@unittest.skipUnless("story" in PAGES, "no story yet")
class Story(unittest.TestCase):
    """The words are the author's own. Nothing is added to them, and nothing is changed."""
    WORDS = (
        "Why I built this",
        "I just wanted a nice system on Linux that I could use right away, without the constant battle.",
        "There are some really good ones out there today. But the way I wanted it, with everything in place and looking the way I like, always meant a lot of work first: running commands in the terminal, fixing one thing after another, and sometimes starting over when an update broke something.",
        "So I started building my own. Something that's ready to go from the first boot. Something you enjoy looking at and using every day, right from the start.",
        "Built for today",
        "I wanted a system that fits how people live with their computers now. Something with its own style. The black glass, the music app, the widgets, the sky behind the lock screen: all of it is there to be enjoyed, not just used.",
        "The name",
        "Nyx is the Greek goddess of the night. Her husband is Erebus, the darkness. I took Nyx, and the \u201cus\u201d from Erebus, and that became Nyxus. Read it backwards, and you get Suxyn.",
        "They have two children. Aether, the bright air: that's my name for the guard that brings the computer back when the power goes out in the middle of a kernel update. And Hemera, the day: that's our security.",
        "The hardest part",
        "I was learning it while I was building it. Every time I got one thing working, there was something new I had to understand first. It's hard to put into words, but that was the hardest part: building something and learning how to build it, at the same time.",
        "Where it is now",
        "I've been building Nyxus Suxyn since April 2026, using my own skills + AI. It's still growing, and there will always be something to make better.",
        "It's free. Try it, look around, and tell me what you think.",
        "Joseph Anthony",
    )

    def test_word_for_word(self):
        p = PAGES["story"]
        body = p.html[p.html.index("<h1>"):p.html.index("</main>")]
        said = [re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", "", x))).replace("\u2019", "'").strip() for x in re.findall(r"<(?:h1|h2|p)\b[^>]*>([\s\S]*?)</(?:h1|h2|p)>", body)]
        self.assertEqual(said, list(self.WORDS))
        self.assertEqual(set(re.findall(r'<meta (?:name|property)="(?:og:)?description" content="([^"]*)"', p.html)), {self.WORDS[1]})
        self.assertNotIn("<figcaption", body)
        self.assertIn((GH + "/issues", "tell me what you think"), p.links)


if __name__ == "__main__":
    unittest.main(verbosity=1)
