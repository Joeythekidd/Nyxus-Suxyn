#!/usr/bin/env python3
"""T-0170: in the installer, an empty checkbox and an empty radio button can be seen.

The installer's look is one file, installer/calamares/branding/nyxus/stylesheet.qss. Before this ticket the box of an
unticked checkbox ("Encrypt system", "Use the same password", "Restart now") was drawn with a seam of 22 % on a nearly
black bed, and a disabled one with 7 %: on the page there was a label and no box to click.

This test draws real Qt widgets with that stylesheet, off-screen, and measures the pixels: the edge of the box against
the page in every state (empty, with the keyboard on it, ticked, disabled, disabled and ticked), the middle of a
ticked box against an empty one, and the words in the table of partitions. It also fails when Qt cannot read the
stylesheet to its end. Nothing is opened on a screen, and the installer itself is not run: the legend above the table
of partitions and the keyboard's picture are painted by the installer's own code and are not in this test.

    python3 tests/test_t0170_installer_boxes.py                    the checks
    python3 tests/test_t0170_installer_boxes.py --pictures DIR     also saves pictures of the boxes and of the other controls into DIR
"""
import os, pathlib, sys

# Off-screen always, and without this computer's own Qt theme: the installer runs with its stylesheet alone, and no window
# of this test may ever open on somebody's desktop.
os.environ["QT_QPA_PLATFORM"] = "offscreen"
for name in ("QT_QPA_PLATFORMTHEME", "QT_STYLE_OVERRIDE", "QT_QPA_GENERIC_PLUGINS", "QT_IM_MODULE", "QT_SCALE_FACTOR", "QT_FONT_DPI", "WAYLAND_DISPLAY", "DISPLAY"):
    os.environ.pop(name, None)
REPO = pathlib.Path(__file__).resolve().parent.parent
QSS = REPO / "installer/calamares/branding/nyxus/stylesheet.qss"
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"), flush=True)
    bad += 0 if cond else 1


def lum(c):
    def lin(v):
        v /= 255
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * lin(c[0]) + 0.7152 * lin(c[1]) + 0.0722 * lin(c[2])


def contrast(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


try:
    from PySide6.QtCore import QPoint, Qt, qInstallMessageHandler
    from PySide6.QtGui import QImage
    from PySide6.QtTest import QTest
    from PySide6.QtWidgets import (QApplication, QCheckBox, QComboBox, QGridLayout, QGroupBox, QLabel, QLineEdit, QListWidget, QListWidgetItem, QProgressBar, QPushButton,
                                   QRadioButton, QSpinBox, QStyle, QStyleOptionButton, QTreeWidget, QTreeWidgetItem, QVBoxLayout, QWidget)
except ImportError as e:                                    # said, not hidden: without Qt for Python nothing here was measured
    print(f"test_t0170_installer_boxes: NOT RUN, PySide6 is not installed ({e})")
    sys.exit(2)

said = []
qInstallMessageHandler(lambda kind, where, words: said.append(words))
app = QApplication([sys.argv[0]])
app.setStyleSheet(QSS.read_text(encoding="utf-8"))
page = QWidget()
grid = QGridLayout(page)
grid.setContentsMargins(24, 24, 24, 24)
grid.setHorizontalSpacing(28)
grid.setVerticalSpacing(14)
STATES = ("empty", "keyboard on it", "ticked", "ticked, keyboard on it", "disabled", "disabled and ticked")
KINDS = (("checkbox", QCheckBox, ("Encrypt system", "Use the same password", "Restart now", "Log in automatically", "Encrypt system", "Restart now")),
         ("radio button", QRadioButton, ("Erase disk", "Install alongside", "Replace a partition", "Manual partitioning", "Erase disk", "Replace a partition")))
made = {}
for col, (kind, cls, words) in enumerate(KINDS):
    for row, state in enumerate(STATES):
        if col == 0:
            grid.addWidget(QLabel(state), row, 0)
        w = cls(words[row])
        w.setAutoExclusive(False)
        w.setChecked("ticked" in state)
        w.setEnabled("disabled" not in state)
        grid.addWidget(w, row, col + 1)
        made[(kind, state)] = w
away = QLabel("")                          # where the keyboard waits while a box is drawn without it
away.setFocusPolicy(Qt.FocusPolicy.StrongFocus)
grid.addWidget(away, len(STATES), 0)
page.resize(page.sizeHint())
page.show()
app.processEvents()
# Qt reads a stylesheet as far as the first thing it cannot parse and drops the rest without drawing anything wrong on
# its own account: it only says so. Nine broken colours had cut this file off at its first button rule that way.
ok(not [w for w in said if "parse" in w.lower()], "Qt reads the installer's stylesheet to its end", "; ".join(said))


def look(w, focus):
    """The widget as it is drawn, with or without the keyboard on it."""
    page.activateWindow()
    (w if focus else away).setFocus(Qt.FocusReason.TabFocusReason)
    app.processEvents()
    img = w.grab().toImage().convertToFormat(QImage.Format.Format_RGB32)
    away.setFocus(Qt.FocusReason.TabFocusReason)
    app.processEvents()
    return img


def px(img, x, y):
    c = img.pixelColor(x, y)
    return (c.red(), c.green(), c.blue())


def box(w):
    opt = QStyleOptionButton()
    opt.initFrom(w)
    el = QStyle.SubElement.SE_CheckBoxIndicator if isinstance(w, QCheckBox) else QStyle.SubElement.SE_RadioButtonIndicator
    return w.style().subElementRect(el, opt, w)


bed = px(page.grab().toImage().convertToFormat(QImage.Format.Format_RGB32), 4, 4)        # the page itself, beside everything
seen = {}
for (kind, state), w in made.items():
    img = look(w, "keyboard" in state)
    r = box(w)
    cy = r.center().y()
    edge = max((px(img, x, cy) for x in range(max(0, r.left() - 2), r.left() + 4)), key=lambda c: contrast(c, bed))     # the left side of the box
    mid = px(img, r.center().x(), cy)
    seen[(kind, state)] = (edge, mid, img)
    ok(r.width() >= 14 and contrast(edge, bed) >= 3.0, f"{kind}, {state}: the edge of the box stands out from the page (3 to 1 or more)",
       f"edge #{edge[0]:02x}{edge[1]:02x}{edge[2]:02x} on #{bed[0]:02x}{bed[1]:02x}{bed[2]:02x} = {contrast(edge, bed):.2f} to 1")
for kind, _, _ in KINDS:
    e, t = seen[(kind, "empty")], seen[(kind, "ticked")]
    ok(contrast(t[1], e[1]) >= 3.0, f"{kind}: a ticked one is filled and an empty one is not", f"middle ticked {t[1]}, empty {e[1]}: {contrast(t[1], e[1]):.2f} to 1")
    w = made[(kind, "ticked")]
    without, with_it = look(w, False), look(w, True)
    moved = sum(px(without, x, y) != px(with_it, x, y) for x in range(without.width()) for y in range(without.height()))
    ok(moved >= 40, f"{kind}: a ticked one shows when the keyboard is on it", f"{moved} points differ")
    d, dt = seen[(kind, "disabled")], seen[(kind, "disabled and ticked")]
    ok(contrast(dt[1], d[1]) >= 2.0, f"{kind}: a disabled ticked one can be told from a disabled empty one", f"middle {dt[1]} against {d[1]}: {contrast(dt[1], d[1]):.2f} to 1")
    ok(contrast(e[0], d[0]) >= 1.5, f"{kind}: a disabled one is dimmer than one you can click", f"edge {d[0]} against {e[0]}: {contrast(e[0], d[0]):.2f} to 1")
    f = seen[(kind, "keyboard on it")]
    ok(f[2] != e[2] and (f[0] != e[0] or f[1] != e[1]), f"{kind}: the keyboard's place can be seen on the box", f"edge {f[0]} and middle {f[1]} are those of an empty box")
    sizes = {box(made[(kind, s)]).size().toTuple() + (seen[(kind, s)][2].height(),) for s in STATES}       # box wide, box high, line high
    ok(len(sizes) == 1, f"{kind}: the box keeps its size in every state, so a line does not jump when the keyboard reaches it", str(sorted(sizes)))

# The table of partitions is a list like the others (the names here are invented). Its rules stand below the first broken
# colour, so until now it was drawn without them. The words of a row have to be readable, picked or not.
rest = QWidget()
col = QVBoxLayout(rest)
col.setContentsMargins(24, 24, 24, 24)
col.setSpacing(14)
table = QTreeWidget()
table.setHeaderLabels(["Name", "File system", "Mount point", "Size"])
table.setRootIsDecorated(False)
for line in (("/dev/demo1", "FAT32", "/boot", "1.0 GiB"), ("/dev/demo2", "btrfs", "/", "236.5 GiB"), ("Free space", "", "", "1.0 MiB")):
    QTreeWidgetItem(table, list(line))
table.setCurrentItem(table.topLevelItem(1))
table.setFixedHeight(150)
for i, wide in enumerate((190, 150, 150, 120)):
    table.setColumnWidth(i, wide)
col.addWidget(table)
field = QLineEdit("demo")
empty = QLineEdit()
empty.setPlaceholderText("Your name")
choice = QComboBox()
choice.addItems(["English (US)", "German"])
bar = QProgressBar()
bar.setValue(40)
group = QGroupBox("Encryption")
inside = QVBoxLayout(group)
inside.addWidget(QCheckBox("Encrypt system"))
nxt = QPushButton("Next")
nxt.setDefault(True)
off = QPushButton("Install")
off.setEnabled(False)
for w in (field, empty, choice, bar, group, QPushButton("Back"), nxt, off):
    col.addWidget(w)
rest.resize(680, rest.sizeHint().height())
rest.show()
nxt.setFocus(Qt.FocusReason.OtherFocusReason)         # the keyboard is on Next, as it is when a page opens: not in the table
app.processEvents()


def row(item):
    """A row of the table: its bed, and the colour of its words that is farthest from the bed."""
    r = table.visualItemRect(item)
    img = table.viewport().grab(r).toImage().convertToFormat(QImage.Format.Format_RGB32)
    bed = px(img, img.width() - 6, 3)                       # the far right of the Size column's row: no words there
    ink = max((px(img, x, y) for x in range(12, 170) for y in range(2, img.height() - 2)), key=lambda c: contrast(c, bed))
    return bed, ink


plain, picked = row(table.topLevelItem(0)), row(table.topLevelItem(1))
ok(contrast(plain[1], plain[0]) >= 4.5, "the table of partitions: a name can be read (4.5 to 1 or more)", f"{plain[1]} on {plain[0]}: {contrast(plain[1], plain[0]):.2f} to 1")
ok(contrast(picked[1], picked[0]) >= 4.5, "the table of partitions: the name in the picked row can be read", f"{picked[1]} on {picked[0]}: {contrast(picked[1], picked[0]):.2f} to 1")
ok(picked[0] != plain[0], "the table of partitions: the picked row is drawn differently from the others", f"both {plain[0]}")
whole = table.viewport().grab().toImage().convertToFormat(QImage.Format.Format_RGB32)
y_row = table.visualItemRect(table.topLevelItem(1)).top() + 4                     # above the words, inside the band
wine = [(lambda c: 140 < c[0] < 175 and 40 < c[1] < 80 and 90 < c[2] < 130)(px(whole, x0, y_row)) for x0 in range(whole.width())]      # T-0206: the bar was orange
bars = [x0 for x0 in range(1, len(wine)) if wine[x0] and not wine[x0 - 1]] + ([0] if wine[0] else [])
band = [px(whole, x0, y_row) for x0 in range(20, whole.width() - 20)]
ok(len(bars) == 1 and bars[0] < 12, "the table of partitions: a picked row has one bar, in front", f"bars start at x = {bars}")
ok(min(contrast(c, picked[0]) for c in band) < 1.15 and max(contrast(c, picked[0]) for c in band) < 1.15,
   "the table of partitions: a picked row is one band from the first cell to the last, with no gap between the cells",
   f"colours in the band: {sorted(set(band))[:6]}")

# The open list of a drop-down field, the boxes inside a list, and the arrows of a number field. The first repair of the
# stylesheet let rules apply that had never applied before, and these three are what it left wrong.
# The installer gives the sheet to its window, not to the whole program, and an open list is a window of its own: only
# done the same way here does the white rim show that the installer had.
app.setStyleSheet("")
for w in (page, rest):
    w.setStyleSheet(QSS.read_text(encoding="utf-8"))
more = QWidget()
more.setStyleSheet(QSS.read_text(encoding="utf-8"))
box_more = QVBoxLayout(more)
pick = QComboBox()
pick.addItems(["Africa", "America", "Asia"])
line = QLineEdit("a name")
flags = QListWidget()
for word, on in (("boot", False), ("esp", True), ("lvm", False)):
    it = QListWidgetItem(word, flags)
    it.setFlags(it.flags() | Qt.ItemFlag.ItemIsUserCheckable)
    it.setCheckState(Qt.CheckState.Checked if on else Qt.CheckState.Unchecked)
size = QSpinBox()
size.setRange(0, 99999999)
size.setSuffix(" MiB")
size.setValue(99999999)
size_off = QSpinBox()
size_off.setEnabled(False)
for w in (pick, line, flags, size, size_off):
    box_more.addWidget(w)
more.resize(360, 420)
more.show()
app.processEvents()


def pic(w):
    return w.grab().toImage().convertToFormat(QImage.Format.Format_RGB32)


more.activateWindow()
line.setFocus(Qt.FocusReason.TabFocusReason)
app.processEvents()
calm = pick.height()
line_h = line.height()
pick.setFocus(Qt.FocusReason.TabFocusReason)
app.processEvents()
ok(abs(calm - line_h) <= 1 and pick.sizeHint().height() == pick.minimumSizeHint().height() and pick.height() == calm,
   "a drop-down field is as high as a text field, with and without the keyboard", f"{calm} and {pick.height()} against {line_h}")
pick.showPopup()
app.processEvents()
opened = pic(pick.view().window())
white = sum(1 for x in range(opened.width()) for y in range(opened.height()) if min(px(opened, x, y)) > 225 and (y < 6 or y >= opened.height() - 6 or x < 6 or x >= opened.width() - 6))
ok(white == 0, "an open list has no white rim or corner", f"{white} white points along its edge")
pick.hidePopup()
app.processEvents()

listed = pic(flags.viewport())
rows = [flags.visualItemRect(flags.item(i)) for i in range(3)]
beds = px(listed, listed.width() - 4, rows[0].center().y())
mid_row = rows[0].center().y()
sides = [x for x in range(0, 40) if all(contrast(px(listed, x, y), beds) >= 3.0 for y in range(mid_row - 6, mid_row + 7))]      # an upright line 13 points high: a box's side, never a letter
first = sides[0] if sides else 0
edge_empty = px(listed, first, mid_row)
ok(contrast(edge_empty, beds) >= 3.0, "a list with boxes (the partition flags): an empty box can be seen", f"{edge_empty} on {beds}: {contrast(edge_empty, beds):.2f} to 1")
in_empty, in_ticked = (px(listed, first + 9, rows[i].center().y()) for i in (0, 1))
ok(contrast(in_ticked, in_empty) >= 3.0, "a list with boxes: a ticked box is filled and an empty one is not", f"{in_ticked} against {in_empty}")

for w, name, least in ((size, "a number field", 4.5), (size_off, "a disabled number field", 2.5)):
    line.setFocus(Qt.FocusReason.TabFocusReason)
    app.processEvents()
    img = pic(w)
    ground = px(img, img.width() // 2, 6)
    right = range(img.width() - 28, img.width() - 6)
    for part, ys in (("up", range(5, img.height() // 2 - 1)), ("down", range(img.height() // 2 + 1, img.height() - 5))):
        ink = [(x, y) for x in right for y in ys if contrast(px(img, x, y), ground) >= least]
        wide = max((sum(1 for q in ink if q[1] == y) for y in ys), default=0)
        ok(len(ink) >= 12 and wide >= 6, f"{name}: the {part} arrow can be seen", f"{len(ink)} points, {wide} wide")
# An arrow that is drawn has to work: a click on every point of it, once with the keyboard elsewhere and once in the field.
for where, first_focus in (("the keyboard elsewhere", line), ("the keyboard in it", size)):
    first_focus.setFocus(Qt.FocusReason.TabFocusReason)
    size.lineEdit().deselect()
    app.processEvents()
    img = pic(size)
    ground = px(img, img.width() // 2, 6)
    for part, step, ys in (("up", 1, range(5, img.height() // 2 - 1)), ("down", -1, range(img.height() // 2 + 1, img.height() - 5))):
        ink = [(x, y) for x in range(img.width() - 34, img.width() - 6) for y in ys if contrast(px(img, x, y), ground) >= 4.5]
        dead = 0
        for x, y in ink:
            size.setValue(5000)
            at = QPoint(x, y)
            QTest.mouseClick(size.childAt(at) or size, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, size.childAt(at).mapFrom(size, at) if size.childAt(at) else at)
            dead += size.value() != 5000 + step
        ok(ink and not dead, f"a number field, {where}: a click anywhere on the {part} arrow changes the number by one", f"{dead} of {len(ink)} points do nothing")
size.setValue(99999999)
size.setFocus(Qt.FocusReason.TabFocusReason)
size.lineEdit().deselect()
app.processEvents()
img = pic(size)
w1, h1 = img.width() - 1, img.height() - 1
uneven = [(x, y) for x in range(0, 14) for y in range(0, h1 + 1) if (x < 3 or y < 3 or y > h1 - 3) and contrast(px(img, x, y), px(img, w1 - x, y)) > 1.3]
ok(not uneven, "a number field with the keyboard on it: its frame is whole on the right as on the left", f"{len(uneven)} points differ, first {uneven[:4]}")
field = size.lineEdit()
ok(field.fontMetrics().horizontalAdvance(size.text()) <= field.width(), "a number field: the longest number is not cut off by the arrows",
   f"{field.fontMetrics().horizontalAdvance(size.text())} wide in {field.width()}")

if "--pictures" in sys.argv:
    out = pathlib.Path(sys.argv[sys.argv.index("--pictures") + 1])
    out.mkdir(parents=True, exist_ok=True)
    for name, kind in (("boxes-keyboard-on-checkbox", "checkbox"), ("boxes-keyboard-on-radio", "radio button")):
        for state in ("keyboard on it", "ticked, keyboard on it"):                   # one picture each: only one widget has the keyboard
            made[(kind, state)].setFocus(Qt.FocusReason.TabFocusReason)
            app.processEvents()
            shot = page.grab().toImage()
            where = out / f"{name}{'-ticked' if 'ticked' in state else ''}.png"
            shot.scaled(shot.width() * 3, shot.height() * 3).save(str(where))
            print(f"  picture: {where}")
    shot = rest.grab().toImage()
    shot.scaled(shot.width() * 2, shot.height() * 2).save(str(out / "other-controls.png"))
    shot = more.grab().toImage()
    shot.scaled(shot.width() * 2, shot.height() * 2).save(str(out / "size-field-and-flags.png"))
    opened.scaled(opened.width() * 2, opened.height() * 2).save(str(out / "open-list.png"))
    print(f"  picture: {out / 'other-controls.png'} (table of partitions, fields, a list to choose from, progress, buttons)")

print(f"test_t0170_installer_boxes: {'PASS' if bad == 0 else 'FAIL'} ({bad} wrong)")
sys.exit(1 if bad else 0)
