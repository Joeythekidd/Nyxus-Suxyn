#!/usr/bin/env python3
"""check-plaintext.py [ROOT] — untrusted strings never render as rich text (Q-039f D1).

A QML Text/Label defaults to Text.AutoText: if the string *looks* like HTML it is rendered as HTML, so a
mail sender, a notification summary/body, a window title, a server folder name or a file name such as
`<img src=http://x/a.png>` makes the shell fetch a remote image (a read receipt) and draws attacker markup.

This check flags every Text/Label whose own `text:` binding reads a value that comes from outside the
shell (notification fields, window/app titles, mail fields, clipboard, search hits, file names) and does
not say `textFormat: Text.PlainText` itself. A rich format (RichText/StyledText/MarkdownText/AutoText)
on such a binding is flagged too, unless the expression runs through an escaper (esc / escape / escHtml /
htmlEscape / plain). A deliberate exception carries `// plaintext-ok: <reason>` on the text: line; without a reason
it does not count.

Names are not proof: `shownTitle` or `modelData.v` can carry outside text as well. So in the files STRICT names
(media, reader, restore, system monitor, notes, archive, photos, files) every computed `text:` must be plain,
whatever it is called, and so must every inline `component X: Text`.

Any component whose root is a Text or Label (AppCap, SetLink, SmCellText, ...) must default to PlainText itself:
its users write `text:` on a type this check cannot follow.

The shared button and the shared field (KITS) draw words their callers hand over: a folder name on a button, a folder
name in the hint of a search box. Both are STRICT, so the one Text that draws them must be plain and no caller has to
do anything. In a tree without the kit file nobody can tell how it draws, so there the callers are found instead.

Lock*.qml and greeter/ are changed only with the owner's OK. They are still checked, with the wider NAMED_LIKE
names too. What is found there today is listed in WAITING, under what it waits for, and printed on every run; a new
one fails. A group is fixed as a whole: when none of its lines is found any more the check says to take the group
off the list, and when only some are found the missing or returned ones fail.

Known limits. This check does not see:
  - text that is set later: `t.text = title` in a handler, or `Binding on text`
  - a Text under another name (`import QtQuick as Q` and then `Q.Text`)
  - a kit label (AppCap, SetLink, ...) whose user sets a rich textFormat on it
  - an escaper round only one part of a rich text; one esc() anywhere in it is enough to pass
  - a textFormat bound to a property whose name contains "PlainText"
  - a computed value with a harmless name in a file that is not STRICT (Sysmon.qml and Files.qml are not), or in a
    Lock file or the greeter
Prints `findings: N` and exits 1 if N > 0.
"""
import os, re, sys

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
SKIP_DIRS = {"tests", "node_modules", "pv", "i18n", "scripts"}
OWNER_FILE = re.compile(r"^(Lock[^/]*\.qml|greeter/.*)$")
# not strict yet: MediaArt, MediaShelf, MediaTone, ReaderFlow, ReaderLook, ReaderSide
STRICT = re.compile(r"^((Media(?!Art|Shelf|Tone)|Reader(?!Flow|Look|Side)|Notes|Archive|Photos)[^/]*|"
                    r"RecoveryBrowser|KitTip|SetButton|SetField|(sysmon|files)/.*)\.qml$")
# kits that draw words their callers hand over, and the properties that carry them
KITS = {"SetButton": ("text", "busyText", "doneText", "confirmText"), "SetField": ("placeholder",)}
INLINE_TEXT = re.compile(r"(?<![\w.$])component\s+(\w+)\s*:\s*(Text|Label)\s*\{")
# a fixed string, or qsTr() of one (after strip_strings): nothing from outside can be in it
FIXED = re.compile(r'\s*(qsTr\(\s*""\s*\)|"")\s*')
# camelCase names that usually hold outside words. Used for the strict view of the owner's files.
NAMED_LIKE = re.compile(r"(?<![\w$])(\w+(?:Title|Label|Album|Artist|Author|Desc|Description|Body|Summary)|"
                        r"author|description|desc)(?![\w$])")
# what it waits for -> (file, expression with runs of blanks as one space)
WAITING = {
    "T-0142": [
        ('Lock.qml',
         'weather.line'),
        ('Lock.qml',
         'weather.sub'),
        ('Lock.qml',
         'lock.initialsOf(lock.userName)'),
        ('Lock.qml',
         'lock.userName'),
        ('Lock.qml',
         'lock.hostName.toUpperCase()'),
        ('Lock.qml',
         'dayCard.up ? dailyLine.line.replace(/\\s*·\\s*-?\\d+°.*$/, "") : dailyLine.line'),
        ('LockMedia.qml',
         'MediaSource.sourceLabel'),
        ('LockMedia.qml',
         'media.title'),
        ('LockMedia.qml',
         'media.artist'),
        ('LockNotes.qml',
         '(note.n && note.n.appName) ? note.n.appName.toUpperCase() : "SYSTEM"'),
        ('LockNotes.qml',
         '(note.n && note.n.summary) ? note.n.summary : ""'),
        ('LockNotes.qml',
         '(note.n && note.n.body) ? note.n.body : ""'),
    ],
    "the owner's OK for the login screen": [
        ('greeter/Greeter.qml',
         'root.bleed ? (root.busy ? qsTr("Checking your password") : pw.text.length > 0 ? qsTr("Press Enter to sign in") : root.hostLabel) : root.status === "bad" ? qsTr("Not that one") : root.hostLabel'),
        ('greeter/GreeterChrome.qml',
         'item.modelData.tip || ""'),
        ('greeter/GreeterChrome.qml',
         'item.modelData.kind === "session" ? (item.picked ? "●" : "○") : (item.modelData.glyph || "")'),
    ],
}

# Values that arrive from outside the shell. Matched as whole identifiers anywhere in the text: expression.
UNTRUSTED = re.compile(
    r"(?<![\w$])("
    r"summary|body|appName|appname|subtitleText|titleText|subtitle|subject|snippet|sender|senders|"
    r"folderLabel|toplevel|title|wintitle|winTitle|windowTitle|crestMsg|crestApp|clipText|clip|preview|"
    r"fileName|filename|fname|baseName|basename|displayName|path|url|uri|from|to|cc|who|lastLine|"
    r"artist|album|track|song|trackTitle|mediaTitle|ssid|deviceName|hostName|query|hit|match|result|"
    r"notice\w*|notif\w*|note|app|appId|appClass|wmClass|player\w*|text|tip|tooltip|"
    r"name|[a-z]\w*Name|sub|where|orig|line|answer|xfer\w*|wifi\w*|label|hint|readout|caption|glyph"
    r")(?![\w$])")
EXCUSED = re.compile(r"plaintext-ok:[^\n]*[^\W\d_]{2}")       # a reason has at least one word in it
ESCAPED = re.compile(r"(?<![\w$])(esc|escape|escHtml|escapeHtml|htmlEscape|plain|safeMarkdown)\s*\(")
OPEN = re.compile(r"(?<![\w.$])(Text|Label|TextEdit|TextArea)\s*\{")
# TextEdit/TextArea default to PlainText (Qt 6: QQuickTextEditPrivate::format = PlainText): only an explicit rich
# format on them is a finding. Text/Label default to AutoText: a missing textFormat is a finding.
PLAIN_DEFAULT = ("TextEdit", "TextArea")
RICH = re.compile(r"\btextFormat\s*:\s*([^\n;}]+)")


def skip_literal(src, i):
    q = src[i]; i += 1
    while i < len(src) and src[i] != q:
        if src[i] == "\\":
            i += 1
        i += 1
    return i


def block_end(src, i):
    """i = index just after the opening brace; returns index just after the matching close brace."""
    d = 1; n = len(src)
    while i < n and d:
        c = src[i]
        if c in "\"'`":
            i = skip_literal(src, i)
        elif src.startswith("//", i) and src[i - 1] != "\\":
            j = src.find("\n", i); i = n if j < 0 else j - 1
        elif src.startswith("/*", i):
            j = src.find("*/", i); i = n if j < 0 else j + 1
        elif c == "{":
            d += 1
        elif c == "}":
            d -= 1
        i += 1
    return i


def own_level(body):
    """The block body with nested object bodies blanked (a child's text:/textFormat: does not count).
    Comments are dropped and string literals skipped at every depth (newlines kept, so line numbers hold).
    A brace that directly follows `text:` (a JS block binding) is kept as part of the expression."""
    out = []; d = 0; i = 0; n = len(body)
    while i < n:
        c = body[i]
        if body.startswith("//", i) and (i == 0 or body[i - 1] != "\\"):
            j = body.find("\n", i); i = n if j < 0 else j; continue
        if body.startswith("/*", i):
            j = body.find("*/", i); j = n if j < 0 else j + 2
            out.append("\n" * body.count("\n", i, j)); i = j; continue
        if c in "\"'`":
            j = min(skip_literal(body, i) + 1, n)
            out.append(body[i:j] if d == 0 else "\n" * body.count("\n", i, j)); i = j; continue
        if c == "{":
            pre = "".join(out).rstrip()
            if d == 0 and re.search(r"(?<![\w.])text\s*:\s*$", pre):
                j = block_end(body, i + 1); out.append(body[i:j]); i = j; continue
            d += 1
        elif c == "}":
            d -= 1
        if d == 0 and c not in "{}":
            out.append(c)
        elif c == "\n":
            out.append("\n")
        i += 1
    return "".join(out)


def text_expr(own, prop="text"):
    m = re.search(r"(?<![\w.])" + prop + r"\s*:\s*", own)
    if not m:
        return None, None
    i = m.end(); depth = 0; n = len(own); start = i
    while i < n:
        c = own[i]
        if c in "\"'`":
            i = skip_literal(own, i) + 1; continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        elif c in ";\n" and depth <= 0:
            tail = own[start:i].rstrip()
            nxt = own[i + 1:].lstrip()
            if c == "\n" and (tail.endswith(("+", "?", ":", "||", "&&", ",", "(")) or nxt[:1] in "?:+." or nxt.startswith(("||", "&&"))):
                i += 1; continue
            break
        i += 1
    return own[start:i], m.start()


def strip_strings(expr):
    return re.sub(r"\"(?:\\.|[^\"\\])*\"|'(?:\\.|[^'\\])*'", '""', expr)


def scan_file(path, rel, strict=False, wide=False):
    src = open(path, encoding="utf-8", errors="replace").read()
    found = []
    for m in OPEN.finditer(src):
        # skip a match inside a comment line
        line_start = src.rfind("\n", 0, m.start()) + 1
        if src[line_start:m.start()].lstrip().startswith(("//", "*")):
            continue
        end = block_end(src, m.end())
        own = own_level(src[m.end():end - 1])
        expr, at = text_expr(own)
        if expr is None:
            continue
        line = src.count("\n", 0, m.end()) + own.count("\n", 0, at) + 1
        raw_line = src.split("\n")[line - 1]
        if EXCUSED.search(raw_line) or EXCUSED.search(expr):
            continue
        code = strip_strings(expr)
        hit = UNTRUSTED.search(code) or (wide and NAMED_LIKE.search(code))
        if hit:
            why_read = hit.group(1)
        elif strict and not FIXED.fullmatch(code):
            why_read = "a computed value"
        else:
            continue
        fmt = RICH.search(own)
        if fmt is None and m.group(1) in PLAIN_DEFAULT:
            continue
        if fmt is None:
            found.append((rel, line, "no textFormat", why_read, " ".join(expr.split())))
        else:
            v = fmt.group(1).strip()
            if "PlainText" in v and not re.search(r"RichText|StyledText|MarkdownText|AutoText", v):
                continue    # a conditional format that can be rich still needs the escaper below
            if ESCAPED.search(code):
                continue
            found.append((rel, line, "rich format " + v, why_read, " ".join(expr.split())))
    if strict:
        for m in INLINE_TEXT.finditer(src):
            own = own_level(src[m.end():block_end(src, m.end()) - 1])
            if not re.search(r"\btextFormat\s*:\s*Text\.PlainText", own):
                found.append((rel, src.count("\n", 0, m.start()) + 1, "inline Text component not PlainText by default",
                              m.group(1), ""))
    return found


def scan_handed_over(src, rel, kits, strict):
    """Outside words given to a kit whose own file is not in this tree: nobody can tell whether it draws them plain."""
    for kit in kits:
        for m in re.finditer(r"(?<![\w.$])" + kit + r"\s*\{", src):
            own = own_level(src[m.end():block_end(src, m.end()) - 1])
            for prop in KITS[kit]:
                expr, at = text_expr(own, prop)
                code = strip_strings(expr or '""')
                hit = UNTRUSTED.search(code)
                if hit or (strict and not FIXED.fullmatch(code)):
                    yield (rel, src.count("\n", 0, m.end()) + own.count("\n", 0, at) + 1,
                           f"{kit}.qml is not here to show that it draws {prop} plain",
                           hit.group(1) if hit else "a computed value", " ".join(expr.split()))


def text_root_is_plain(src):
    """True unless the component's root is a Text/Label that does not default to PlainText."""
    bare = re.sub(r"(?m)^\s*//[^\n]*$", "", re.sub(r"(?s)/\*.*?\*/", "", src))
    m = re.search(r"(?m)^(Text|Label)\s*\{", bare)
    first = re.search(r"(?m)^[A-Za-z_][\w.]*\s*\{", bare)
    if not m or m.start() != first.start():
        return True
    own = own_level(bare[m.end():block_end(bare, m.end()) - 1])
    return bool(re.search(r"\btextFormat\s*:\s*Text\.PlainText", own))


def main():
    findings = []; waiting = []; seen = {}
    for d, dirs, files in os.walk(ROOT):
        dirs[:] = sorted(x for x in dirs if not x.startswith(".") and x not in SKIP_DIRS)
        for f in sorted(files):
            if not f.endswith(".qml"):
                continue
            path = os.path.join(d, f)
            rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
            theirs = bool(OWNER_FILE.match(rel))
            seen[rel] = path
            (waiting if theirs else findings).extend(scan_file(path, rel, strict=bool(STRICT.match(rel)), wide=theirs))
            if not text_root_is_plain(open(path, encoding="utf-8", errors="replace").read()):
                findings.append((rel, 1, "kit Text root not PlainText by default", "-", ""))
    absent = [k for k in KITS if k + ".qml" not in seen]
    for rel, path in seen.items() if absent else ():
        findings.extend(scan_handed_over(open(path, encoding="utf-8", errors="replace").read(), rel, absent,
                                         bool(STRICT.match(rel))))
    left = [(hit[0], hit[4]) for hit in waiting]
    listed = 0
    for what, entries in WAITING.items():
        entries = [e for e in entries if e[0] in seen]
        there = []
        for e in entries:
            if e in left:
                left.remove(e); there.append(e)
        gone = [e for e in entries if e not in there]
        if entries and not there:
            print(f"   nothing is waiting on {what} any more: take that group out of WAITING")
            continue
        listed += len(there)
        for rel, expr in gone:
            findings.append((rel, 0, f"fixed, but other lines still wait on {what}: fix them all or change WAITING", "-", expr))
        for rel, expr in there:
            line = next(h[1] for h in waiting if (h[0], h[4]) == (rel, expr))
            print(f"   waiting on {what}: {rel}:{line}: text: {expr[:100]}")
    for hit in waiting:
        if (hit[0], hit[4]) in left:
            left.remove((hit[0], hit[4])); findings.append(hit)
    for rel, line, why, ident, expr in findings:
        print(f"   {rel}:{line}: {why} (reads '{ident}'): text: {expr[:100]}")
    print(f"   findings: {len(findings)}; waiting: {listed}")
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
