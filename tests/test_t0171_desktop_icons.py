#!/usr/bin/env python3
"""T-0171 piece 1: an item on the desktop shows its OWN icon in its own colour, never a white outline or a guess.

The owner, Dec 23: "anywhere those little icons are they will be the same throughout my system". Until now a folder,
a file, a zip and a launcher were white line marks from another icon set, and a launcher with "steam" or "game" in its
name was a gamepad. The real functions of the desktop program run here against the repo's own icon theme."""
import ast
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DESK = ROOT / "opt/nyxus/desktop/nyxus_desktop.py"
SRC = DESK.read_text()
bad = []


def check(name, ok, why=""):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f": {why}"))
    if not ok:
        bad.append(name)


def part(*names):
    """These functions of the real program, nothing else."""
    found = [ast.get_source_segment(SRC, n) for n in ast.parse(SRC).body if getattr(n, "name", "") in names]
    return "\n\n".join(found), len(found)


class Item:
    def __init__(self, name, icon_name="text-x-generic", icon_names=None, is_dir=False, is_launcher=False, mime=None):
        self.name, self.icon_name, self.icon_names = name, icon_name, icon_names
        self.is_dir, self.is_launcher, self.mime, self.icon_file = is_dir, is_launcher, mime, None


code, n = part("icon_candidates", "pick_icon_name", "white_icons_on")
check("the desktop has one rule for an item's icon (icon_candidates, pick_icon_name, white_icons_on)", n == 3, f"{n} of 3 found")
if n == 3:
    ns = {"Optional": object, "json": __import__("json"), "CFG_DIR": Path("/nonexistent"), "theme_bleed_on": lambda: True}
    exec(code, ns)
    pick = ns["pick_icon_name"]
    steam = Item("Steam", "steam", is_launcher=True)
    check("a launcher shows the icon its file names", pick(steam, lambda x: x == "steam") == "steam")
    got = pick(steam, lambda x: x in ("applications-games", "application-x-executable", "text-x-generic"))
    check("a launcher whose icon the theme lacks is a program, not a guess from its name", got == "application-x-executable", got)
    tv = Item("Games on TV", "nope", is_launcher=True)
    got = pick(tv, lambda x: x in ("tv", "applications-games", "application-x-executable"))
    check("a name with 'game' or 'tv' in it guesses nothing", got == "application-x-executable", got)
    check("a folder is the folder", pick(Item("3D-Prints", "folder", is_dir=True), lambda x: True) == "folder")
    z = Item("a.zip", "application-zip", ["application-zip", "package-x-generic", "application-zip-symbolic"])
    check("a zip is the zip sheet", pick(z, lambda x: True) == "application-zip")
    check("a kind the theme lacks takes the kind's own wider name", pick(z, lambda x: x != "application-zip") == "package-x-generic")
    check("a one-colour twin is never taken", pick(z, lambda x: x.endswith("-symbolic") or x == "text-x-generic") == "text-x-generic")
    check("a path is never asked of the theme", pick(Item("x", "/tmp/a.png", is_launcher=True), lambda x: True) == "application-x-executable")
    check("nothing found is the plain sheet", pick(Item("x", "odd"), lambda x: False) == "text-x-generic")
    check("white icons are off unless the owner asks", ns["white_icons_on"]() is False)

check("no guess from the item's name is left", "applications-games" not in SRC and '"steam" in low' not in SRC)
glyph = SRC[SRC.index("def _glyph():"):SRC.index("if thumb is not None:")]
check("the white outline is drawn only with White app icons on", "line_glyph(entry) if WHITE else None" in glyph, glyph[:400])
check("the item's own icon is drawn in colour", "safe_icon_name(entry)" in glyph and '"is-own"' in glyph)
check("a file's icon keeps the kind's wider names", "self.icon_names" in SRC and '"icon_names"' in SRC)
check("the choice follows the setting live", "white_icons_on() != WHITE" in SRC)

# the repo's own theme really draws these, in colour, from its own files
try:
    import gi
    gi.require_version("Gtk", "4.0")
    from gi.repository import Gtk
    theme = Gtk.IconTheme.new()
    theme.set_search_path([str(ROOT / "icons")])
    theme.set_theme_name("nyxus-4k")
except Exception as e:                                      # no GTK 4 on this computer
    theme = None
    print(f"skip the theme lookup ({e})")
if theme is not None and n == 3:
    for item, want in ((Item("d", "folder", is_dir=True), "places/folder.svg"),
                       (Item("a.zip", "application-zip", ["application-zip", "package-x-generic"]), "mimetypes/application-zip.svg"),
                       (Item("notes.txt", "text-plain", ["text-plain", "text-x-generic"]), "mimetypes/text-plain.svg"),
                       (Item("Files", "nyxus-files", is_launcher=True), "apps/nyxus-files.svg"),
                       (Item("Thing", "no-such-icon-xyz", is_launcher=True), "mimetypes/application-x-executable.svg")):
        name = pick(item, theme.has_icon)
        f = theme.lookup_icon(name, None, 48, 1, Gtk.TextDirection.NONE, 0).get_file()
        p = f.get_path() if f else ""
        check(f"{item.name}: {name} comes from the theme's colour file", p.endswith("/nyxus-4k/scalable/" + want), p)

print("FAILED: " + ", ".join(bad) if bad else "all passed")
sys.exit(1 if bad else 0)
