#!/usr/bin/env python3
"""check-plaintext.py must FAIL on planted rich-text holes and PASS once they are plain (not vacuous) — Q-039f D1.

Two halves:
  1. synthetic files: each hole kind fails, each fix passes;
  2. mutation of the REAL tree: the bar crest, the window subtitle and a toast/notification row each lose their
     `textFormat: Text.PlainText` in a copy, and the checker must name exactly that file.
"""
import os, re, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TREE = os.path.dirname(HERE)
CHECK = os.path.join(TREE, "scripts", "check-plaintext.py")
fails = 0


def run(root):
    return subprocess.run([sys.executable, "-I", CHECK, root], capture_output=True, text=True)


def expect(root, code, what, needle=None):
    global fails
    r = run(root)
    ok = r.returncode == code and (needle is None or needle in r.stdout)
    if not ok:
        fails += 1
        print("FAIL", what, "rc", r.returncode, r.stdout[-600:], r.stderr[-300:])
    else:
        print("ok  ", what)


CASES = [
    # (name, qml body, expected rc)
    ("Text reading a notification summary, no textFormat", 'Text { text: n.summary }', 1),
    ("same, PlainText", 'Text { textFormat: Text.PlainText; text: n.summary }', 0),
    ("multi-line binding reading a window title", 'Text {\n    color: "red"\n    text: slot.live\n        ? slot.b.title : ""\n}', 1),
    ("JS block binding reading appName", 'Text {\n    text: {\n        var a = row.appName;\n        return a;\n    }\n}', 1),
    ("Label reading a mail subject", 'Label { text: m.subject }', 1),
    ("RichText reading a body without an escaper", 'Text { textFormat: Text.RichText; text: m.body }', 1),
    ("RichText reading a body through esc()", 'Text { textFormat: Text.RichText; text: esc(m.body) }', 0),
    ("conditional rich format without an escaper", 'Text { textFormat: rich ? Text.StyledText : Text.PlainText; text: row.title }', 1),
    ("deliberate exception says why", 'Text {\n    text: m.body   // plaintext-ok: test fixture\n}', 0),
    ("TextEdit defaults to PlainText", 'TextEdit { text: m.body }', 0),
    ("TextEdit Markdown without safeMarkdown", 'TextEdit { textFormat: TextEdit.MarkdownText; text: m.text }', 1),
    ("TextEdit Markdown through safeMarkdown", 'TextEdit { textFormat: TextEdit.MarkdownText; text: Syn.safeMarkdown(m.text) }', 0),
    ("literal-only text is not untrusted", 'Text { text: qsTr("Summary") }', 0),
    ("a child's textFormat does not cover the parent", 'Text {\n    text: n.summary\n    Text { textFormat: Text.PlainText; text: "x" }\n}', 1),
    ("an apostrophe in a comment does not hide the binding", "Text {\n    // don't\n    text: n.body\n}", 1),
]

with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as d:
    for name, body, rc in CASES:
        for f in os.listdir(d):
            os.unlink(os.path.join(d, f))
        open(os.path.join(d, "Planted.qml"), "w").write("import QtQuick\nItem {\n" + body + "\n}\n")
        expect(d, rc, name, "Planted.qml" if rc else None)
    # kit components whose root is a Text must default to PlainText themselves
    for f in os.listdir(d):
        os.unlink(os.path.join(d, f))
    open(os.path.join(d, "SetLink.qml"), "w").write("import QtQuick\nText {\n    color: \"red\"\n}\n")
    expect(d, 1, "kit Text root without PlainText", "kit Text root not PlainText")
    open(os.path.join(d, "SetLink.qml"), "w").write("import QtQuick\nText {\n    textFormat: Text.PlainText\n}\n")
    expect(d, 0, "kit Text root with PlainText")

# mutation of the real tree: remove one PlainText at a known surface, the checker must name that file
MUTATIONS = [
    ("Bar.qml", r"(id: crestText\n(?:.*\n){0,3}?)\s*textFormat: Text\.PlainText\n", "bar crest notice"),
    ("AppWindow.qml", r"textFormat: Text\.PlainText\n(\s*text: win\.subtitleText)", "window subtitle"),
    ("SetNotifyFlyout.qml", r"textFormat: Text\.PlainText\n(\s*text: String\(entryRow\.modelData\.summary)", "notification centre summary"),
    ("AltTab.qml", r"textFormat: Text\.PlainText\n(\s*text: cardSlot\.modelData\.title)", "task switcher title"),
]
with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as d:
    root = os.path.join(d, "tree")
    shutil.copytree(TREE, root, ignore=shutil.ignore_patterns(".git", "tests", "*.png", "*.webm", "*.qm", "*.jpg"))
    expect(root, 0, "real tree copy is clean")
    for rel, pat, what in MUTATIONS:
        p = os.path.join(root, rel)
        orig = open(p, encoding="utf-8").read()
        mut, n = re.subn(pat, r"\1", orig, count=1)
        if n != 1:
            fails += 1; print("FAIL mutation did not apply:", what); continue
        open(p, "w", encoding="utf-8").write(mut)
        expect(root, 1, "mutation: " + what + " loses PlainText", rel + ":")
        open(p, "w", encoding="utf-8").write(orig)

print("test_check_plaintext: " + ("PASS" if not fails else "%d FAILED" % fails))
sys.exit(1 if fails else 0)
