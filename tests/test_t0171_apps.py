#!/usr/bin/env python3
"""T-0171 piece 7: inside the apps, a folder, a file, a drive, an app and a camera wear the theme's own picture.

Each place asks the shared part (LookIcons.Art or LookIcons.Sign) and keeps the line mark it always had for the
looks that have no such picture (Magma, White app icons, a name that is not drawn): `visible: !<id>.drawn`.
Nothing here draws a picture of its own or names a colour of its own.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0171_apps.py"""
import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
THEME = REPO / "icons" / "nyxus-4k" / "scalable"

# file -> (id of the shared part, what it must ask for)
WIRED = {
    "Condition.qml": [("llSign", "name: ll.mark"), ("llThing", 'name: llSign.drawn ? "" : ll.mark')],
    "Archive.qml": [("nodeArt", '"application-x-archive" : "folder"'), ("vaultArt", '"application-x-archive"'), ("crumbArt", 'name: "application-x-archive"'),
                    ("rowArt", "LookIcons.fileArt(String(row.modelData.p"), ("emptyArt", '"folder"'), ("dropArt", 'name: "application-x-archive"'),
                    ("srcArt", "LookIcons.fileArt(String(srcRow.modelData")],
    "ArchiveCard.qml": [("crestArt", '"application-x-archive"')],
    "ArchivePreview.qml": [("headArt", "LookIcons.fileArt(String(pv.entry.p")],
    "ArchivePeekStage.qml": [("bodyArt", "LookIcons.fileArt(String(stage.entry.p")],
    "RecoveryBrowser.qml": [("frArt", "LookIcons.fileArt(String(fr.modelData.name"), ("whereArt", '"folder"')],
    "NmAgent.qml": [("naArt", '"network-wireless"')],
    "PolkitSheet.qml": [("askArt", "pk.askIcon"), ("askArt2", "pk.askIcon"), ("askSign", '"security-high"')],
    "Viewer.qml": [("exifArt", "name: exifCell.modelData.art")],
    "CalendarApp.qml": [("crArt", '"nyxus-calendar"')],
    "Mail.qml": [("chipArt", "LookIcons.fileArt(String(chip.modelData.name")],
    "MailCompose.qml": [("acArt", "LookIcons.fileArt(String(ac.modelData.path")],
    "Hardware.qml": [("vcArt", '"drive-harddisk"')],
}
NAMED = ["application-x-archive", "folder", "drive-harddisk", "network-wireless", "nyxus-calendar", "nyxus-updates", "nyxus-backup", "camera-web"]


def block(src, ident):
    """The text of the object that carries `id: ident` (to its closing brace on the same or a later line)."""
    i = src.index("id: " + ident + ";") if ("id: " + ident + ";") in src else src.index("id: " + ident + "\n")
    start = src.rfind("LookIcons.", 0, i)
    depth, j = 0, src.index("{", start)
    for k in range(j, len(src)):
        depth += src[k] == "{"
        depth -= src[k] == "}"
        if depth == 0:
            return src[start:k + 1]
    raise AssertionError(ident)


class Wiring(unittest.TestCase):
    def test_each_place_asks_the_shared_part_and_keeps_its_line_mark(self):
        for rel, parts in WIRED.items():
            src = (QS / rel).read_text(encoding="utf-8")
            for ident, want in parts:
                with self.subTest(file=rel, part=ident):
                    self.assertEqual(len(re.findall(r"\bid: %s\b" % ident, src)), 1)
                    b = block(src, ident)
                    self.assertRegex(b, r"^LookIcons\.(Art|Sign) \{")
                    self.assertIn(want, b)
                    self.assertTrue(re.search(r"visible: [^\n;]*\b%s\.drawn" % ident, b), ident + " may show as an empty square")
                    # the old mark where there is no picture (Condition's line asks through one word for its two parts)
                    old = r"visible: [^\n;]*!ll\.marked" if ident in ("llSign", "llThing") else r"(visible|active): [^\n;]*!%s\.drawn" % ident
                    self.assertTrue(re.search(old, src), "the line mark is not kept beside " + ident)

    def test_no_place_draws_or_colours_a_picture_itself(self):
        for rel in WIRED:
            src = (QS / rel).read_text(encoding="utf-8")
            for ident, _ in WIRED[rel]:
                b = block(src, ident)
                self.assertNotRegex(b, r"#[0-9A-Fa-f]{6}", rel + ":" + ident)
                self.assertNotIn("icons/nyxus-4k", b, rel + ":" + ident)

    def test_every_name_asked_for_is_drawn(self):
        have = {p.stem for p in THEME.glob("*/*.svg")}
        for n in NAMED + ["security-high", "security-low"]:
            self.assertIn(n, have, n)

    def test_the_needs_list_names_its_things(self):
        src = (QS / "Condition.qml").read_text(encoding="utf-8")
        self.assertIn('icon: "dl", art: "nyxus-updates"', src)
        self.assertEqual(src.count('icon: "dl", art: "nyxus-backup"'), 2)
        self.assertIn('icon: "disk", mark: "drive-harddisk"', src)
        self.assertIn('icon: "shield", mark: "security-low"', src)
        self.assertIn('art: modelData.art || ""', src)
        self.assertIn('mark: modelData.mark || ""', src)

    def test_a_closing_app_is_found_by_its_id_and_drawn_the_theme_way(self):
        src = (QS / "SessionEnd.qml").read_text(encoding="utf-8")
        self.assertIn("LookIcons.appIconOf(DesktopEntries.applications.values, cls, \"\")", src)
        self.assertEqual(src.count("source: se.iconUrl("), 2)
        body = src[src.index("function iconUrl(icon)"):]
        body = body[:body.index("\n    }\n")]
        self.assertLess(body.index("LookIcons.own(ic)"), body.index("Quickshell.iconPath(ic, true)"))

    def test_the_password_prompt_shows_who_asks(self):
        src = (QS / "PolkitSheet.qml").read_text(encoding="utf-8")
        body = src[src.index("readonly property string askIcon: {"):]
        body = body[:body.index("\n    }\n")]
        self.assertIn('LookIcons.appIconOf(DesktopEntries.applications.values, "", pk.vApp)', body)
        self.assertIn("pk.flow.iconName", body)
        self.assertIn("if (ic === \"\" || !LookIcons.colour) return \"\";", body)
        # a finished prompt keeps its tick: the picture is only for the question
        self.assertIn('source: parent.asked ? pk.askIcon : ""', src)

    def test_a_saved_city_has_no_globe(self):
        """The check's find (round 1): only "My location" has the key `here`; undefined left the globe standing at every other place."""
        src = (QS / "Weather.qml").read_text(encoding="utf-8")
        self.assertNotIn("visible: cc.place.here\n", src)
        self.assertIn("visible: !!cc.place.here", src)

    def test_every_weather_sign_has_its_own_tone(self):
        """T-0185, changed: it demanded a tone for every weather sign of the side list ("clear" and "rain" had been purple).
        The owner, 2026-12-24: every app must match Settings, whose list is white. So no sign of a side list has a tone
        and none can be purple; the list still asks for the same signs."""
        things = (QS / "SetThings.js").read_text(encoding="utf-8")
        for gone in ("var INK", "function ink(", "function sign(", "function coloured("):
            self.assertNotIn(gone, things)
        src = (QS / "Weather.qml").read_text(encoding="utf-8")
        body = src[src.index("function glyph(kind, day) {"):]
        body = body[:body.index("\n    }\n")]
        asked = {w for line in body.splitlines() if "return" in line for w in re.findall(r'"([a-z]+)"', line.split("return", 1)[1])}
        self.assertLessEqual({"clear", "sun", "rain", "snow", "bolt", "cloud", "moon"}, asked)

    def test_files_side_list_paints_its_signs_as_the_other_apps_do(self):
        """T-0185, changed: it demanded the sign's own tone. As the other apps do now: white, brighter on the chosen place."""
        side = (QS / "files" / "FiSideEntry.qml").read_text(encoding="utf-8")
        self.assertNotIn("SetThings", side)
        self.assertIn("color: se.lit ? Theme.swaIcePrime : (se.action ? Theme.swaAccInk : Theme.swaTextSoft)", side)

    def test_the_side_lists_and_a_files_menu_are_in_colour_too(self):
        """T-0185, changed: it demanded a tone for each sign of an app's side list. The owner, 2026-12-24: every app must
        match; Settings' own list is white since T-0179, so these are white too. A Files menu keeps its pictures."""
        nav = (QS / "AppNav.qml").read_text(encoding="utf-8")
        self.assertNotIn("SetThings", nav)
        self.assertIn("color: n.bleed ? (n.current || n.hot ? Theme.swaW : Theme.swaT2) : n.current", nav)
        menu = (QS / "ContextMenu.qml").read_text(encoding="utf-8")
        for line in menu.splitlines():
            if 'icon: "utilities-terminal-symbolic"' in line or '"open-folder", path' in line:
                self.assertIn(" art: ", line)

    def test_a_wrong_password_and_a_risky_file_keep_their_warning(self):
        self.assertIn('name: na.cur && na.cur.again ? "" :', (QS / "NmAgent.qml").read_text(encoding="utf-8"))
        self.assertIn('source: chip.modelData.risky ? "" :', (QS / "Mail.qml").read_text(encoding="utf-8"))
        self.assertIn('cr.modelData.sub && !cr.modelData.sub.error ? "nyxus-calendar" : ""', (QS / "CalendarApp.qml").read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main(verbosity=1)
