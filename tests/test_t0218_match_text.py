#!/usr/bin/env python3
"""T-0218: the Text Editor and Reader wear the Control Board's wine line, and each opens on one large live reading.

What is pinned: the strips, sheets, side pane and start pages stand in BoardFrame / AskFrame / BoardRule under the black
glass; the page a person reads or writes on is never framed; nothing is laid over the glass; the start page and the
library tell only what the apps already keep, with no clock and no new process.
Run: python3 tests/test_t0218_match_text.py
"""
import os
import re
import sys

QS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "quickshell")
fails = 0


def ok(cond, msg):
    global fails
    print(("PASS  " if cond else "FAIL  ") + msg)
    if not cond:
        fails += 1


def read(name):
    with open(os.path.join(QS, name), encoding="utf-8") as fh:
        return fh.read()


def block(src, head):
    """The braces that `head` stands in: from the last line that opens before it to the brace that closes it."""
    at = src.find(head)
    if at < 0:
        return ""
    depth, i = 0, at
    while i > 0:
        i -= 1
        if src[i] == "}":
            depth += 1
        elif src[i] == "{":
            if depth == 0:
                break
            depth -= 1
    depth, j = 0, i
    while j < len(src):
        if src[j] == "{":
            depth += 1
        elif src[j] == "}":
            depth -= 1
            if depth == 0:
                break
        j += 1
    return src[i:j + 1]


ed = read("Editor.qml")
rd = read("Reader.qml")
shelf = read("ReaderShelf.qml")
side = read("ReaderSide.qml")
look = read("ReaderLook.qml")

print("1. Text Editor: the wine line")
ok(re.search(r"component Bay: Item \{", ed) and "BoardFrame { id: bayFrame; anchors.fill: parent; pool: false }" in ed, "a strip over the text stands in the Board's frame")
ok('title: win.replaceOn ? qsTr("Find and replace") : qsTr("Find")' in ed, "find and replace has its name in the line")
ok(re.search(r'Bay \{\s*visible: win\.gotoOn && !!win\.cur\s*title: qsTr\("Go to line"\)', ed), "go to line has its name in the line")
ok(re.search(r'BoardFrame \{ anchors\.fill: parent; pool: false; level: pane\.bannerWarn \? 1 : 0 \}', ed) and re.search(r'bool bannerWarn: pane\.banner === "changed" \|\| pane\.banner === "gone" \|\|', ed), "the word about the file is framed, warm when it needs an answer")
ok('Theme.mxBleed ? "transparent" : Theme.swaSheetInk; SwaPool { worn: false }' in ed, "and has no plate of its own inside the frame")
ok(re.search(r'BoardFrame \{ id: keysFrame;[^\n]*title: qsTr\("Keyboard shortcuts"\) \}', ed) and "ScrollRail { flick: keysFlick;" in ed, "the shortcut sheet is framed and shows how far it is scrolled")
ok(re.search(r'ruled: true\s*label: qsTr\("Preview"\)', ed), "the Markdown preview is named by a rule")
ok("BoardFrame" not in block(ed, "id: well\n") and "BoardFrame" not in block(ed, "id: mdFace\n"), "the page that is written on and its preview are not framed")
ok("OwnKit.Plate { visible: !Theme.mxBleed;" in ed, "the old plate is for the other looks only")
ok("ScrollRail { flick: deskFlick;" in ed, "the start page scrolls under the one scroll mark")

print("2. Text Editor: the start page")
stage = block(ed, "id: stage\n")
ok(all('title: qsTr("%s")' % t in stage for t in ("Last file", "Last 14 days", "Recent files", "Kinds")), "four cards, each with its name in the line")
ok("Accessible.role: Accessible.Button" in stage and "activeFocusOnTab: true" in stage and "FocusRing" in stage and stage.count("win.recentOpen(desk.last)") >= 3, "the last file is a button for the pointer, the keyboard and a screen reader")
ok("win.recentDays" in stage and "win.recentKinds" in stage and "MbBar" in stage, "the days and the kinds are drawn from the list of recent files")
ok(not re.search(r"\b(Timer|Process|FileView)\s*\{|Animation|loops:", stage), "no clock, no process, nothing moves on it")
ok("win.recent.length > 0" in ed[ed.find("readonly property bool roomy"):][:160], "with no files the page says so instead")
ok('EmptyArt { visible: Theme.mxBleed && win.sessionLoaded && win.recent.length === 0' in ed, "and the empty page has its picture")
io = read("editor-io.py")
ok('"mtime": st["mtime"], "size": st["size"]' in io and io.count("def _stat(") == 1, "a file's size comes from the same look at the file as its date")

print("3. Reader: the wine line")
ok('BoardFrame { id: findFrame;' in rd and 'title: qsTr("Find")' in rd, "find has its name in the line")
ok('BoardFrame { id: heroFrame; anchors.fill: parent; title: qsTr("Continue reading")' in shelf, "the book in hand stands in the frame")
ok(re.search(r"SwaSlab \{\s*visible: !Theme\.mxBleed", shelf), "and has no slab under the black glass")
ok("ruled: true; ruleFade: false; label: sh.shelfName" in shelf, "the shelf carries the rule after its name")
ok(re.search(r"id: sideFrame", side) and "title: sd.tabName" in side and side.count("Layout.leftMargin: sd.pad;") == 5, "all five side views stand in one frame named for the open tab")
heads = re.findall(r"AppCap \{[^\n]*\}", look)
ok(len(heads) == 8 and all("ruled: true" in h and "Layout.fillWidth: true" in h for h in heads), "every section of the Aa panel carries the rule (%d)" % len(heads))
ok("AskFrame {" in rd and "id: tsAsk" in rd, "the note and rename sheets ask in the frame")
ok("id: infoFrame" in rd and 'title: qsTr("Properties")' in rd, "properties stands in the frame")
lamp = block(rd, "id: lamp\n")
ok('visible: !Theme.mxBleed && win.mode === "shelf"' in lamp, "no light is laid over the black glass")
ok("BoardFrame" not in read("ReaderFlow.qml") and "BoardFrame" not in read("ReaderPdf.qml"), "the page that is read is not framed")

print("4. Reader: the library's stage")
hand, large = block(shelf, "id: inHand\n"), block(shelf, "id: atLarge\n")
ok("Theme.typePx(52)" in hand and "sh.hero.progress" in hand and "sh.heroLeft" in hand, "the large reading is how far the book in hand is read, with what is left")
ok(sorted(int(n) for n in re.findall(r"\bat: (\d)", large)) == [1, 2, 3, 4, 5, 6], "the library card keeps every reading the tiles had")
tell = shelf[shelf.find("component Tell"):shelf.find("component Cover")]
ok("Accessible.role: Accessible.Button" in tell and "FocusRing" in tell and "activeFocusOnTab: true" in tell and "sh.statTapped(tl.at)" in tell, "each one is a button that shows the books it counts")
ok('"reading", "new"][i]' in rd, "Not started opens the books not started")
ok(not re.search(r"\b(Timer|Process)\s*\{", shelf), "no clock and no process on the shelf")

print("5. both")
for name, src in (("Editor.qml", stage), ("ReaderShelf.qml", hand + large + tell)):
    ok(not re.search(r"#[0-9A-Fa-f]{6}\b", src), name + ": no colour of its own")

print("ALL PASS" if not fails else "%d FAILED" % fails)
sys.exit(1 if fails else 0)
