#!/usr/bin/env python3
"""T-0269: the words of one note never land in another one's file. The real Notes window on real note files, in a throwaway home,
offscreen (the room of test_t0264_notes_look.py); the typing is real keys.
  1. A note that can not be read is chosen: that is said, the page of the note before is gone, nothing can be typed. Once it can be
     read again, by itself or with Try again, it stands there with its own words, and what is typed goes to it.
  2. The open note can not be read any more: with unsaved words these stay, are never taken for saved
     and are saved as soon as that works; without any it is said.
  3. A note is moved from the window: that its file goes away is not told as a fault. Choosing a note keeps the keys in the page.
Run: python3 -B tests/test_t0269_notes_window.py [parts]     exit 0 = PASS, 77 = the repository's own tests are not beside this tree"""
import sys

import test_t0264_notes_look as T

A = T.A
NOTES = {"Walk.md": "# Walk\n\nAlong the harbour.\n", "Soup.md": "# Soup\n\nLeeks and cream.\n\n- [ ] Leeks\n"}
WAS = "function now() { return { "
assert T.WINDOW.count(WAS) == 1
T.WINDOW = T.WINDOW.replace(WAS, WAS + "text: m.editorRef.text, dirty: m.dirty, busy: m.loading, held: m.editorRef.activeFocus, faults: root.faults, lead: m.leadCards.map(function (c) { return c.big; }), ") + r"""
    property var faults: []
    Connections { target: m; ignoreUnknownSignals: true; function onLoadErrorChanged() { if (m.loadError.length) root.faults = root.faults.concat([m.loadError]); } }
    property var te: Qt.createQmlObject("import QtTest; TestEvent {}", m.editorRef)
    function place(name) { return Quickshell.env("HOME") + "/.config/nyxus/notes/" + name; }
    function may(how, name) { Quickshell.execDetached(["chmod", how, root.place(name)]); }
    function type(t) { m.editorRef.forceActiveFocus(); m.editorRef.cursorPosition = m.editorRef.length; for (var i = 0; i < t.length; i++) root.te.keyClickChar(t[i], 0, -1); }
"""
saw = T.saw


def window(P, name, steps, notes=NOTES):
    """-> (the readings, the notes as they are on the disk afterwards, every crash draft that holds something)"""
    files, drafts, run = {}, {}, A.qml

    def qml(w, *a, **k):
        r = run(w, *a, **k)
        d = w / "h/.config/nyxus"
        for f in (d / "notes").rglob("*"):
            if f.is_file() and not f.name.startswith("."):
                f.chmod(0o600)
                files[str(f.relative_to(d / "notes"))] = f.read_text()
        drafts.update((f.name, f.read_text()) for f in (d / "notes-drafts").glob("notes-draft-*") if f.stat().st_size)
        return r
    A.qml = qml
    try:
        return T.window(P, name, notes, 1280, steps), files, drafts
    finally:
        A.qml = run


WALK = (600, "start", "m.select(root.place('Walk.md'));")


def part_shut(P):
    r, f, dr = window(P, "shut", [WALK, (900, "walk", "root.may('000', 'Soup.md');"), (500, "x", "m.select(root.place('Soup.md'));"), (900, "soup", "root.type('zq'); m.toggleAt(4, false);"), (900, "typed", "m.flush(); root.may('600', 'Soup.md');"),
                                  (500, "free", "m.flush(); root.type('');"), (900, "x2", "m.savedAt = ''; m.flush();"), (900, "end", "")])
    if r:
        P.ok("harbour" in r["walk"]["text"], "one note is open", r["walk"]["text"])
        s = r["soup"]
        P.ok(s["text"] == "" and not saw(s, "# Walk") and saw(s, "This note can't be read right now.") and saw(s, "Nothing was overwritten") and saw(s, "Try again"), "the next one can not be read: that is said, and the page of the one before is gone", (s["text"], s["texts"]))
        P.ok(not saw(s, "Nothing noted") and "0" not in s["lead"], "   it is not shown as an empty note, and no 0 stands for it", (s["lead"], s["texts"]))
        P.ok(r["typed"]["text"] == "" and not r["typed"]["dirty"], "   nothing can be typed or ticked there", (r["typed"]["text"], r["typed"]["dirty"]))
        P.ok(f == NOTES and not dr, "it can be read again and the window saves: both files are as they were, and no draft is left", (f, dr))
    r, f, dr = window(P, "again", [WALK, (900, "walk", "root.may('000', 'Soup.md');"), (500, "x", "m.select(root.place('Soup.md'));"), (900, "soup", "root.press('Try again');"), (900, "still", "root.may('600', 'Soup.md');"),
                                   (500, "x2", "root.press('Try again');"), (1200, "back", "root.type('zq');"), (600, "typed", "m.flush();"), (1200, "end", "")])
    if r:
        P.ok(r["still"]["text"] == "" and saw(r["still"], "This note can't be read right now."), "Try again while it still can not be read: said again", r["still"]["texts"])
        P.ok(r["back"]["text"] == NOTES["Soup.md"] and not saw(r["back"], "can't be read"), "Try again when it can: its own words stand there", (r["back"]["text"], r["back"]["texts"]))
        P.ok(f == dict(NOTES, **{"Soup.md": NOTES["Soup.md"] + "zq"}), "   and what is typed now goes to it, and to no other", f)


def part_open(P):
    r, f, dr = window(P, "kept", [WALK, (900, "walk", "root.type('zq'); root.may('000', 'Walk.md');"), (300, "shut", "m.editorRef.insert(m.editorRef.length, 'j');"), (600, "x", "m.flush();"), (1200, "told", "m.flush();"), (900, "twice", "root.may('600', 'Walk.md');"), (500, "x2", "m.flush();"), (1200, "end", "")])
    if r:
        s = r["told"]
        P.ok(r["shut"]["dirty"] and s["dirty"] and s["text"] == NOTES["Walk.md"] + "zqj" and saw(s, "NOT SAVED") and not saw(s, "can't be read"), "the open note is closed to us while it has unsaved words: they stay in the window, and it is told that they are not saved", (r["shut"]["text"], s["text"], s["texts"]))
        s = r["twice"]
        P.ok(s["dirty"] and not s["busy"] and s["text"] == NOTES["Walk.md"] + "zqj", "   saved once more, with the same words: they still do not count as saved", (s["dirty"], s["busy"], s["text"]))
        P.ok(f["Walk.md"] == NOTES["Walk.md"] + "zqj" and f["Soup.md"] == NOTES["Soup.md"], "   once it is open again they are saved", f)
    r, f, dr = window(P, "gone", [WALK, (900, "walk", "Quickshell.execDetached(['mv', root.place('Walk.md'), root.place('../Walk.md')]);"), (1500, "after", "root.type('zq'); m.flush();"), (900, "x", "m.select(root.place('Soup.md'));"), (900, "soup", "")])
    if r:
        P.ok(saw(r["after"], "its file is not there any more") and "Walk.md" not in f, "the open note goes away without unsaved words: it is told, and typing does not make a new one of it", (r["after"]["texts"], f))
        P.ok(r["soup"]["text"] == NOTES["Soup.md"] and not saw(r["soup"], "can't be read") and f["Soup.md"] == NOTES["Soup.md"], "   and the next note opens as ever", (r["soup"]["text"], r["soup"]["texts"]))


def part_ever(P):
    r, f, dr = window(P, "ever", [WALK, (900, "walk", "root.type('zq');"), (300, "typed", "m.select(root.place('Soup.md')); Qt.callLater(function () { m.editorRef.forceActiveFocus(); });"), (900, "soup", "root.te.keyClickChar('j', 0, -1);"), (300, "x", "m.flush();"),
                                  (900, "y", "m.moveTo(root.place('Soup.md'), 'Box');"), (2500, "moved", "")])
    if r:
        P.ok(r["soup"]["held"] and "j" in r["x"]["text"] and r["x"]["text"].replace("j", "") == NOTES["Soup.md"], "a note is chosen and typed on: the keys are in its page", (r["soup"]["held"], r["x"]["text"]))
        P.ok(f.get("Walk.md") == NOTES["Walk.md"] + "zq" and "zq" not in f.get("Box/Soup.md", "zq") and "j" in f["Box/Soup.md"], "   each note has its own words", f)
        P.ok(r["moved"]["open"].endswith("Box/Soup.md") and "Soup.md" not in f and not r["moved"]["faults"], "it is moved to another folder: no fault is told on the way", (r["moved"]["open"], r["moved"]["faults"], sorted(f)))


T.PARTS.clear()
T.PARTS.update({"shut": part_shut, "open": part_open, "ever": part_ever})

if __name__ == "__main__":
    sys.exit(T.main())
