#!/usr/bin/env python3
"""check-plaintext.py [ROOT] — untrusted strings never render as rich text (Q-039f D1).

A QML Text/Label defaults to Text.AutoText: if the string *looks* like HTML it is rendered as HTML, so a
mail sender, a notification summary/body, a window title, a server folder name or a file name such as
`<img src=http://x/a.png>` makes the shell fetch a remote image (a read receipt) and draws attacker markup.

This check flags every Text/Label whose own `text:` binding reads a value that comes from outside the
shell (notification fields, window/app titles, mail fields, clipboard, search hits, file names) and does
not say `textFormat: Text.PlainText` itself. A rich format (RichText/StyledText/MarkdownText/AutoText)
on such a binding is flagged too, unless the expression runs through an escaper (esc / escape / escHtml /
htmlEscape / plain). A deliberate exception carries `// plaintext-ok: <reason>` on the text: line.

Kit components whose root is a Text (AppCap, SetLink, FaceLabel) must default to PlainText themselves.
Lock*.qml and greeter/ are out of scope for builders (lock-screen rule) and are skipped, said so in output.
Prints `findings: N` and exits 1 if N > 0.
"""
import os, re, sys

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
SKIP_DIRS = {"tests", "greeter", "node_modules", "pv", "i18n", "scripts"}
SKIP_FILE = re.compile(r"^Lock[^/]*\.qml$")
KIT_TEXT_ROOTS = ["AppCap.qml", "SetLink.qml", "FaceLabel.qml"]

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


def text_expr(own):
    m = re.search(r"(?<![\w.])text\s*:\s*", own)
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


def scan_file(path, rel):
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
        if "plaintext-ok:" in raw_line or "plaintext-ok:" in expr:
            continue
        code = strip_strings(expr)
        hit = UNTRUSTED.search(code)
        if not hit:
            continue
        fmt = RICH.search(own)
        if fmt is None and m.group(1) in PLAIN_DEFAULT:
            continue
        if fmt is None:
            found.append((rel, line, "no textFormat", hit.group(1), " ".join(expr.split())[:100]))
        else:
            v = fmt.group(1).strip()
            if "PlainText" in v and not re.search(r"RichText|StyledText|MarkdownText|AutoText", v):
                continue    # a conditional format that can be rich still needs the escaper below
            if ESCAPED.search(code):
                continue
            found.append((rel, line, "rich format " + v, hit.group(1), " ".join(expr.split())[:100]))
    return found


def main():
    findings = []; skipped = []
    for d, dirs, files in os.walk(ROOT):
        dirs[:] = sorted(x for x in dirs if not x.startswith(".") and x not in SKIP_DIRS)
        for f in sorted(files):
            if not f.endswith(".qml"):
                continue
            rel = os.path.relpath(os.path.join(d, f), ROOT)
            if SKIP_FILE.match(f):
                skipped.append(rel); continue
            findings += scan_file(os.path.join(d, f), rel)
    for k in KIT_TEXT_ROOTS:
        p = os.path.join(ROOT, k)
        if os.path.exists(p):
            src = open(p, encoding="utf-8").read()
            body = src[src.find("{") + 1:]
            if not re.search(r"\btextFormat\s*:\s*Text\.PlainText", own_level(body)):
                findings.append((k, 1, "kit Text root not PlainText by default", "-", ""))
    for rel, line, why, ident, expr in findings:
        print(f"   {rel}:{line}: {why} (reads '{ident}'): text: {expr}")
    print(f"   skipped (lock-screen rule, builders may not open): {len(skipped)} Lock*.qml + greeter/")
    print(f"   findings: {len(findings)}")
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
