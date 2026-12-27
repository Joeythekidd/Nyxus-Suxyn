#!/usr/bin/env python3
"""T-0171 piece 5: a window's mark is its app's own icon, and a menu row that names a thing wears its picture.

The title mark of every app window was a white line glyph; it is now the app's icon through the shared part, in the
same slot. A window bar whose icon name finds no picture is looked up once more by its app id. A menu row may name
the thing it is about with `art`; a verb, a ticked row, a danger row and a row that is off stay quiet marks.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0171_windows.py"""
import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
APPS = REPO / "icons" / "nyxus-4k" / "scalable" / "apps"
NOT_DRAWN = []                                          # piece 8 drew the clipboard and named Health's shield: every app window has its icon


def read(rel):
    return (QS / rel).read_text(encoding="utf-8")


class Title(unittest.TestCase):
    def test_the_title_mark_is_the_apps_icon_in_the_same_slot(self):
        s = read("AppWindow.qml")
        self.assertIn('LookIcons.Art { id: titleArt; visible: titleArt.drawn; anchors.centerIn: parent; size: 22; name: LookIcons.colour ? win.iconName : "" }', s)
        i = s.index("id: titleArt")
        slot = s[s.rfind("Item {", 0, i):i]
        self.assertIn("visible: Theme.mxBleed && win.iconName.length > 0", slot)
        w = int(re.search(r"Layout\.preferredWidth: (\d+)", slot).group(1))
        m = [int(x) for x in re.search(r"Layout\.leftMargin: (\d+); Layout\.rightMargin: (\d+)", slot).groups()]
        self.assertEqual(w + sum(m), 26, "the slot was 18 px with 4 px each side: the title must not move")
        after = s[i:i + 700]
        self.assertIn("visible: !titleArt.drawn", after)
        self.assertIn('name: win.markOf[win.iconName] || "apps"', after)

    def test_every_app_window_names_an_icon_the_theme_draws(self):
        have = {p.stem for p in APPS.glob("*.svg")}
        named = set()
        for p in QS.glob("*.qml"):
            named |= set(re.findall(r'^\s*iconName: "([a-z0-9-]+)"', p.read_text(encoding="utf-8", errors="replace"), re.M))
        self.assertGreaterEqual(len(named), 15)
        missing = sorted(n for n in named if n not in have)
        self.assertEqual(missing, NOT_DRAWN, "these windows would keep the white line glyph")

    def test_a_window_bar_looks_once_more_by_the_app_id(self):
        s = read("WinBars.qml")
        self.assertIn('readonly property string first: slot.live ? LookIcons.path(slot.b.icon) : ""', s)
        self.assertIn('readonly property string byId: slot.live && appIcon.first === "" ? LookIcons.appIconOf(DesktopEntries.applications.values, slot.b.cls, "") : ""', s)
        self.assertIn('readonly property string src: appIcon.first !== "" ? appIcon.first : appIcon.byId !== "" ? LookIcons.path(appIcon.byId) : ""', s)
        self.assertIn('visible: appIcon.src === "" || appIcon.broken', s)          # the window glyph is still the last word


class Menu(unittest.TestCase):
    def setUp(self):
        self.s = read("MenuCard.qml")

    def test_a_row_may_name_its_thing(self):
        s = self.s
        self.assertIn('readonly property string art: row.sep || row.danger || row.e.check !== undefined || row.e.enabled === false ? "" : String(row.e.art || "")', s)
        i = s.index("id: leadArt")
        b = s[s.rfind("LookIcons.Art {", 0, i):s.index("}", i) + 1]
        self.assertIn("visible: leadArt.drawn", b)
        self.assertIn("bare: true", b)
        self.assertIn("size: card.glyphPx + 2", b)

    def test_the_mark_shows_wherever_there_is_no_picture(self):
        self.assertIn("visible: lead.drawn && !lead.pictured", self.s)
        self.assertIn("visible: !lead.drawn && lead.name.length > 0 && !lead.pictured", self.s)
        self.assertIn("readonly property bool pictured: leadArt.drawn", self.s)

    def test_only_rows_that_name_a_thing_say_so(self):
        """`art` beside a verb would colour a control. Every row with `art` here names a folder, a kind of file or an app."""
        ok = re.compile(r'art: ("folder"|"nyxus-[a-z]+"|"text-plain"|"x-office-spreadsheet"|"application-x-shellscript"|LookIcons\.fileArt\([^)]*\)[^,]*|win\.templates\.length \? "folder" : "")[,}]')
        seen = 0
        for rel in ("ContextMenu.qml", "Files.qml"):
            for ln in read(rel).splitlines():
                if re.search(r"\bart: ", ln) and ("label:" in ln or "icon:" in ln):
                    seen += 1
                    self.assertTrue(ok.search(ln), rel + ": " + ln.strip()[:120])
        self.assertGreaterEqual(seen, 10)
        s = read("ContextMenu.qml")
        self.assertIn('label: qsTr("Open in terminal"),  icon: "utilities-terminal-symbolic",  art: "nyxus-terminal"', s)
        self.assertIn('label: qsTr("Open Files"),        icon: "home", art: "nyxus-files"', s)
        for n in ("nyxus-terminal", "nyxus-files"):
            self.assertTrue((APPS / (n + ".svg")).is_file(), n)


if __name__ == "__main__":
    unittest.main(verbosity=1)
