#!/usr/bin/env python3
"""check-ship-drift.py [--root REPO] [--quiet] — the pre-bake drift gate (ship audit B-1, 2026-12-11).

WHY: the image ships whatever quickshell/ + bin/ + libexec/ hold at bake time. The shell has been built
live-first and harvested by hand, so the build tree fell hundreds of files behind the running desktop
(ship audit B-1: 321 live-only / 298 differing files). On the baker's machine every missing piece still
resolves (~/.config/quickshell, ~/.local/bin, /usr/local/libexec), so nothing looks wrong until a stranger
boots the result. build-iso.sh runs this FIRST and refuses to bake on any finding.

It fails if anything the shell NAMES is missing from the tree:
  1. qmldir      every entry in every quickshell qmldir points at a file that exists.
  2. types       every QML type a shell file instantiates (`Name {`) resolves to a local component
                 (same directory, an imported directory, the root qmldir, or an inline `component`) or
                 to a Qt / Quickshell built-in (scripts/ship-drift-builtins.txt, plus the host's Qt
                 registry when one is installed). check_qml.py skips names with no X.qml anywhere as
                 "built-ins"; that is exactly the hole a deleted file falls through, so here unknown = FAIL.
  3. files       every relative file a shell file names in a string (Qt.resolvedUrl / shellPath / import /
                 shader / image / helper script: *.qml *.js *.py *.qsb *.frag *.sh and image/sound assets)
                 exists next to the file, under an imported directory or under the shell root.
  4. commands    every nyxus-* / suxyn-* program the shell launches (QML command arrays, Process strings,
                 `exec X`, `command -v X`, /usr/local/{bin,libexec,sbin}/X, python argv lists) is shipped:
                 repo bin/, libexec/, sbin/, opt/nyxus/, the ISO profile's airootfs, or the shell tree.

  5. patterns    a path built from a literal + runtime parts ("shaders/swirl_splat" + _sfx + ".frag.qsb",
                 Qt.resolvedUrl("audio/" + id + ".wav")) is expanded: property literals are enumerated
                 (_sfx = "" | ".open" -> both files must exist), anything else becomes a glob that must match >= 1 file.
  6. references  `Name.prop` uses of a type that resolves nowhere (a singleton deleted together with its qmldir line).
  7. shadows     scripts/ship-drift-local-types.txt lists local components that shadow a Qt built-in name (Pane, Menu,
                 Frame, Settings, ...). Deleting one would silently fall back to Qt's, so each must stay in the tree.
                 (regenerate with --regen-local-types after a deliberate rename)
  8. bin/        the same command scan over bin/, libexec/, sbin/ and opt/nyxus (shell + python programs).

Names that look like commands but are not (theme ids, sink names, unit stems, ...) and strings that look
like files but are runtime data go in scripts/ship-drift-allow.txt, one per line, WITH a reason.

Owner-protected files (Lock*.qml, greeter/, SetPageScreenlock.qml, lock shaders, hyprlock) are never
OPENED by this gate (builders may not read them); they still count as present when something names them.
Developer-only dirs (tests/, tools/, lanes/, pv/) are not scanned.
Exit 0 = clean, 1 = findings, 2 = usage / tree error.
"""
import argparse, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))

PROTECTED = re.compile(r"(^|/)(Lock[A-Za-z0-9_]*\.qml|SetPageScreenlock\.qml|lock-still\.png|lock[a-z0-9_]*\.frag(\.qsb)?)$"
                       r"|(^|/)greeter(/|$)|hyprlock|lock-guard")
SKIP_DIRS = {".git", "tests", "tools", "lanes", "pv", "node_modules", "__pycache__"}
SCAN_EXT = (".qml", ".js", ".py", ".sh")
FILE_EXT = r"qml|js|mjs|py|sh|qsb|frag|vert|png|svg|webp|jpg|jpeg|gif|wav|ogg|oga|mp3|flac|ttf|otf|webm|mp4|tsv|qm"
CMD = r"(?:nyxus|suxyn)-[a-z0-9][a-z0-9-]*[a-z0-9]"


def rel(p, base):
    return os.path.relpath(p, base)


def load_list(path):
    out = {}
    if not os.path.isfile(path):
        return out
    for line in open(path, encoding="utf-8"):
        line = line.split("#", 1)[0].strip() if not line.lstrip().startswith("#") else ""
        if not line:
            continue
        parts = line.split(None, 1)
        out[parts[0]] = parts[1] if len(parts) > 1 else ""
    return out


def host_builtins():
    """Type names exported by the Qt QML modules installed on this host (empty if none)."""
    names = set()
    roots = [d for d in ("/usr/lib/qt6/qml", "/usr/lib64/qt6/qml", "/usr/lib/x86_64-linux-gnu/qt6/qml") if os.path.isdir(d)]
    for r in roots:
        for d, _dirs, files in os.walk(r):
            for f in files:
                p = os.path.join(d, f)
                try:
                    if f.endswith(".qmltypes"):
                        for m in re.finditer(r'"[\w.]+/([A-Z]\w*) [\d.]+"', open(p, encoding="utf-8", errors="replace").read()):
                            names.add(m.group(1))
                    elif f == "qmldir":
                        for line in open(p, encoding="utf-8", errors="replace"):
                            m = re.match(r"\s*(?:singleton\s+|internal\s+)?([A-Z]\w*)\s+(?:[\d.]+\s+)?\S+\.(?:qml|js)\b", line)
                            if m:
                                names.add(m.group(1))
                except OSError:
                    pass
    # JS / QML language globals that can precede a brace (Component.onCompleted is not `Name {`).
    names.update({"QtObject", "Component", "Connections", "Binding", "Timer", "Instantiator"})
    return names


def strip_qml(src):
    """Blank comments (keep offsets/lines); return (code_without_strings, code_with_strings)."""
    n = len(src)
    regex_kw = {
        "return", "case", "throw", "typeof", "void", "delete",
        "in", "instanceof", "new", "of", "yield", "await", "else", "do",
    }
    cond_kw = {"if", "while", "for", "with"}

    def scan_regex(start):
        j = start + 1
        in_class = False
        while j < n:
            ch = src[j]
            if ch in "\r\n":
                return None
            if ch == "\\":
                if j + 1 >= n or src[j + 1] in "\r\n":
                    return None
                j += 2
                continue
            if ch == "[":
                in_class = True
                j += 1
                continue
            if ch == "]" and in_class:
                in_class = False
                j += 1
                continue
            if ch == "/" and not in_class:
                j += 1
                while j < n and src[j].isalpha():
                    j += 1
                return j
            j += 1
        return None

    def scan_template(start):
        s_parts = ["`"]
        no_parts = ['""']
        j = start + 1
        while j < n:
            ch = src[j]
            if ch == "\\":
                step = 2 if j + 1 < n else 1
                seg = src[j:j + step]
                s_parts.append(seg)
                if "\n" in seg:
                    no_parts.append("\n" * seg.count("\n"))
                j += step
            elif ch == "`":
                s_parts.append("`")
                return j + 1, "".join(s_parts), "".join(no_parts)
            elif ch == "$" and j + 1 < n and src[j + 1] == "{":
                sub = scan_range(j + 2, stop_brace=True)
                if sub is not None:
                    end_expr, es, eno = sub
                    s_parts.append("${" + es + "}")
                    no_parts.append("${" + eno + "}")
                    j = end_expr
                else:
                    s_parts.append("$")
                    j += 1
            else:
                s_parts.append(ch)
                if ch == "\n":
                    no_parts.append("\n")
                j += 1
        return None

    def scan_range(i, stop_brace=False):
        out_s, out_no = [], []
        brace_depth = 1 if stop_brace else 0
        regex_ok = True
        prev_was_dot = False
        last_ident = ""
        paren_stack = []
        # walk once so comments, regex literals, strings, and multi-line backticks are handled accurately
        while i < n:
            c = src[i]
            if c in " \t\r\n":
                out_s.append(c); out_no.append(c); i += 1
            elif src.startswith("//", i):
                j = src.find("\n", i)
                j = n if j < 0 else j
                sp = " " * (j - i)
                out_s.append(sp); out_no.append(sp); i = j
            elif src.startswith("/*", i):
                j = src.find("*/", i + 2)
                j = n if j < 0 else j + 2
                bl = re.sub(r"[^\n]", " ", src[i:j])
                out_s.append(bl); out_no.append(bl); i = j
            elif c == "/" and regex_ok:
                end_r = scan_regex(i)
                if end_r is not None:
                    blank = "/" + " " * max(0, end_r - i - 2) + "/"
                    out_s.append(blank); out_no.append(blank)
                    i = end_r
                    regex_ok = False; prev_was_dot = False; last_ident = ""
                else:
                    out_s.append(c); out_no.append(c); i += 1
                    regex_ok = True; prev_was_dot = False; last_ident = ""
            elif c in "\"'":
                j = i + 1
                while j < n and src[j] != c:
                    if src[j] == "\\":
                        j += 2
                        continue
                    if src[j] == "\n":
                        break
                    j += 1
                if j < n and src[j] == c:
                    tok = src[i:j + 1]
                    out_s.append(tok)
                    out_no.append('""' + "\n" * tok.count("\n"))
                    i = j + 1
                else:
                    out_s.append(c); out_no.append(c); i += 1
                regex_ok = False; prev_was_dot = False; last_ident = ""
            elif c == "`":
                res = scan_template(i)
                if res is not None:
                    end_t, ts, tno = res
                    out_s.append(ts); out_no.append(tno); i = end_t
                else:
                    out_s.append(c); out_no.append(c); i += 1
                regex_ok = False; prev_was_dot = False; last_ident = ""
            elif c.isalpha() or c in "_$":
                j = i + 1
                while j < n and (src[j].isalnum() or src[j] in "_$"):
                    j += 1
                word = src[i:j]
                out_s.append(word); out_no.append(word); i = j
                regex_ok = (not prev_was_dot) and (word in regex_kw)
                last_ident = "" if prev_was_dot else word
                prev_was_dot = False
            elif c.isdigit():
                j = i + 1
                while j < n and (src[j].isalnum() or src[j] == "_"):
                    j += 1
                num = src[i:j]
                out_s.append(num); out_no.append(num); i = j
                regex_ok = False; prev_was_dot = False; last_ident = ""
            elif c == ".":
                out_s.append(c); out_no.append(c); i += 1
                regex_ok = False; prev_was_dot = True; last_ident = ""
            elif c == "(":
                out_s.append(c); out_no.append(c); i += 1
                paren_stack.append(last_ident in cond_kw)
                regex_ok = True; prev_was_dot = False; last_ident = ""
            elif c == ")":
                out_s.append(c); out_no.append(c); i += 1
                regex_ok = paren_stack.pop() if paren_stack else False
                prev_was_dot = False; last_ident = ""
            elif c == "[":
                out_s.append(c); out_no.append(c); i += 1
                regex_ok = True; prev_was_dot = False; last_ident = ""
            elif c == "]":
                out_s.append(c); out_no.append(c); i += 1
                regex_ok = False; prev_was_dot = False; last_ident = ""
            elif c == "{":
                if stop_brace:
                    brace_depth += 1
                out_s.append(c); out_no.append(c); i += 1
                regex_ok = True; prev_was_dot = False; last_ident = ""
            elif c == "}":
                if stop_brace:
                    brace_depth -= 1
                    if brace_depth == 0:
                        return i + 1, "".join(out_s), "".join(out_no)
                out_s.append(c); out_no.append(c); i += 1
                regex_ok = True; prev_was_dot = False; last_ident = ""
            elif src.startswith("++", i) or src.startswith("--", i):
                tok = src[i:i + 2]
                out_s.append(tok); out_no.append(tok); i += 2
                prev_was_dot = False; last_ident = ""
            else:
                out_s.append(c); out_no.append(c); i += 1
                regex_ok = True; prev_was_dot = False; last_ident = ""
        if stop_brace:
            return None
        return i, "".join(out_s), "".join(out_no)

    _, with_strings, no_strings = scan_range(0, stop_brace=False)
    return no_strings, with_strings


def js_locals(code):
    """Collect JS local variable names declared with var/let/const (including comma-separated declarators)."""
    out = set()
    n = len(code)
    for m in re.finditer(r"\b(?:var|let|const)\b", code):
        i = m.end()
        depth = 0
        expect_name = True
        while i < n:
            c = code[i]
            if c in " \t":
                i += 1
            elif c in "\r\n;" and depth == 0:
                break
            elif c in "([{":
                depth += 1
                expect_name = False
                i += 1
            elif c in ")]}":
                if depth == 0:
                    break
                depth -= 1
                i += 1
            elif depth == 0 and c == ",":
                expect_name = True
                i += 1
            elif depth == 0 and expect_name and (c.isalpha() or c in "_$"):
                j = i + 1
                while j < n and (code[j].isalnum() or code[j] in "_$"):
                    j += 1
                out.add(code[i:j])
                expect_name = False
                i = j
            else:
                if depth == 0:
                    expect_name = False
                i += 1
    return out


def strip_hash_comments(src):
    return re.sub(r"(?m)^\s*#[^\n]*", "", src)


STR_RE = re.compile(r'"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'')
REL_START = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9_./-]*$")


def _balanced(s, i):
    """s[i] is an opening bracket; return the index just past its match (string-aware)."""
    pairs = {"(": ")", "[": "]", "{": "}"}
    stack = [pairs[s[i]]]
    j = i + 1
    while j < len(s) and stack:
        c = s[j]
        if c in "\"'":
            m = STR_RE.match(s, j)
            j = m.end() if m else j + 1
            continue
        if c in pairs:
            stack.append(pairs[c])
        elif c == stack[-1]:
            stack.pop()
        j += 1
    return j


def join_chains(code):
    """Yield (offset, parts) for every `"lit" + x + "lit"` chain that STARTS at a literal (not preceded by `+`).
    parts = [("lit", text) | ("expr", text)]."""
    ident = re.compile(r"[\w$]+")
    member = re.compile(r"\.[\w$]+")
    for m in STR_RE.finditer(code):
        i = m.start()
        k = i - 1
        while k >= 0 and code[k] in " \t\n":
            k -= 1
        if k >= 0 and code[k] == "+":
            continue                      # the tail of a chain that began with a runtime value
        parts = [("lit", m.group(0)[1:-1])]
        j = m.end()
        while True:
            t = j
            while t < len(code) and code[t] in " \t\n":
                t += 1
            if t >= len(code) or code[t] != "+" or code.startswith("++", t):
                break
            t += 1
            while t < len(code) and code[t] in " \t\n":
                t += 1
            if t >= len(code):
                break
            sm = STR_RE.match(code, t)
            if sm:
                parts.append(("lit", sm.group(0)[1:-1])); j = sm.end(); continue
            u = t
            if code[u] == "(":
                u = _balanced(code, u)
            else:
                mm = ident.match(code, u)
                if not mm:
                    break
                u = mm.end()
            while u < len(code):
                if code[u] in "([":
                    u = _balanced(code, u)
                elif member.match(code, u):
                    u = member.match(code, u).end()
                else:
                    break
            parts.append(("expr", code[t:u])); j = u
        if len(parts) > 1:
            yield i, parts


def prop_values(code, expr):
    """Literal values a property named by `expr` (`root._sfx`) can take, or None when it is not all literals."""
    mm = re.search(r"([A-Za-z_]\w*)\s*$", expr.strip())
    if not mm:
        return None
    name = mm.group(1)
    vals = set()
    for pm in re.finditer(r"(?m)^\s*(?:readonly\s+|required\s+|default\s+)*property\s+\w+\s+%s\s*:\s*([^\n;]+)" % re.escape(name), code):
        rhs = pm.group(1).split("//")[0]
        lits = [x[1:-1] for x in STR_RE.findall(rhs)]
        if not lits:
            return None
        branches = rhs.split("?", 1)[1] if "?" in rhs else rhs
        if STR_RE.sub("", branches).strip(" \t:()") != "":
            return None                  # a branch is a runtime value, not a literal
        vals.update(lits)
    return sorted(vals) if vals else None


def expand_chain(code, parts, limit=16):
    """-> [("exact"|"glob", relative path pattern)] or None when the chain is not a tree-relative file path."""
    first, last = parts[0][1], parts[-1]
    if not REL_START.match(first) or first.startswith(("http", "data:")):
        return None
    if last[0] != "lit" or not re.search(r"\.(?:%s)$" % FILE_EXT, last[1]):
        return None
    alts = [[]]
    for kind, text in parts:
        if kind == "lit":
            opts = [(text, False)]
        else:
            vv = prop_values(code, text)
            opts = [(v, False) for v in vv] if vv else [("*", True)]
        alts = [a + [o] for a in alts for o in opts][:limit]
    out = []
    for a in alts:
        out.append(("glob" if any(g for _, g in a) else "exact", "".join(t for t, _ in a)))
    return out


def glob_match(pattern, files):
    rx = re.compile("^" + ".+".join(re.escape(x) for x in pattern.split("*")) + "$")
    return any(rx.match(f) for f in files)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--root", default=os.path.dirname(HERE), help="repo root (default: this script's ../)")
    ap.add_argument("--builtins", default=None)
    ap.add_argument("--allow", default=None)
    ap.add_argument("--regen-builtins", action="store_true", help="rewrite the built-ins list from the host Qt and exit")
    ap.add_argument("--local-types", default=None)
    ap.add_argument("--regen-local-types", action="store_true", help="rewrite the local-shadow list from the tree and exit")
    ap.add_argument("--quiet", action="store_true")
    ap.add_argument("--list-commands", action="store_true", help="print every program the shell launches (one per line) and exit 0")
    a = ap.parse_args()

    root = os.path.abspath(a.root)
    q = os.path.join(root, "quickshell")
    bfile = a.builtins or os.path.join(root, "scripts", "ship-drift-builtins.txt")
    lfile = a.local_types or os.path.join(root, "scripts", "ship-drift-local-types.txt")
    afile = a.allow or os.path.join(root, "scripts", "ship-drift-allow.txt")

    if a.regen_builtins:
        names = sorted(host_builtins())
        if len(names) < 300:
            print("check-ship-drift: the host Qt registry looks incomplete (%d names); not writing" % len(names), file=sys.stderr)
            return 2
        with open(bfile, "w", encoding="utf-8") as fh:
            fh.write("# Qt / Quickshell QML type names (generated by check-ship-drift.py --regen-builtins; one per line)\n")
            fh.write("\n".join(names) + "\n")
        print("wrote %d names to %s" % (len(names), bfile))
        return 0

    if not os.path.isfile(os.path.join(q, "shell.qml")):
        print("check-ship-drift: no quickshell/shell.qml under %s" % root, file=sys.stderr)
        return 2

    builtins = set(load_list(bfile)) | host_builtins()
    if len(builtins) < 300:
        print("check-ship-drift: no built-in type list (%s) and no Qt on this host; cannot judge types" % bfile, file=sys.stderr)
        return 2
    allow = load_list(afile)

    # ── the tree ──────────────────────────────────────────────────────────────────────────────────
    all_files, scan = set(), []
    for d, dirs, files in os.walk(q):
        dirs[:] = [x for x in dirs if x not in (".git", "__pycache__")]
        top = rel(d, q).split(os.sep)[0]
        for f in files:
            p = os.path.join(d, f)
            r = rel(p, q)
            all_files.add(r)
            if top in SKIP_DIRS or PROTECTED.search(r):
                continue
            if f.endswith(SCAN_EXT) or (os.access(p, os.X_OK) and not f.endswith((".qsb", ".png", ".svg"))):
                scan.append(r)
    shipped_cmds = set()
    for sub in ("bin", "libexec", "sbin", "opt/nyxus", "iso-builder/profile/airootfs", "quickshell"):
        base = os.path.join(root, sub)
        for d, dirs, files in os.walk(base):
            dirs[:] = [x for x in dirs if x != ".git"]
            shipped_cmds.update(files)

    findings = []
    launched = set()
    seen_refs = {}
    JS_GLOBALS = {"Math", "JSON", "Date", "Object", "Array", "String", "Number", "Boolean", "RegExp", "Error", "Promise", "Qt",
                  "Infinity", "NaN", "Symbol", "Map", "Set", "Intl", "console", "XMLHttpRequest", "Quickshell", "Process", "Text", "Image"}

    def find(kind, where, what):
        key = "%s:%s" % (kind, what)
        if what in allow or key in allow:
            return
        findings.append("%-8s %s -> %s" % (kind, where, what))

    # ── 1. qmldir entries ─────────────────────────────────────────────────────────────────────────
    qmldirs = {}
    for r in sorted(all_files):
        if os.path.basename(r) != "qmldir" or r.split(os.sep)[0] in SKIP_DIRS:
            continue
        dr = os.path.dirname(r)
        names = {}
        for ln, line in enumerate(open(os.path.join(q, r), encoding="utf-8", errors="replace"), 1):
            m = re.match(r"\s*(?:singleton\s+|internal\s+)?([A-Za-z]\w*)\s+(?:[\d.]+\s+)?(\S+\.(?:qml|js|mjs))\s*$", line)
            if not m:
                continue
            tgt = os.path.normpath(os.path.join(dr, m.group(2)))
            names[m.group(1)] = tgt
            if tgt not in all_files:
                find("qmldir", "%s:%d" % (r, ln), tgt)
        qmldirs[dr] = names

    def dir_types(dr):
        """Types a directory provides: its qmldir if it has one, else every X.qml in it."""
        if dr in qmldirs:
            return {k for k, v in qmldirs[dr].items() if v in all_files}
        return {os.path.basename(f)[:-4] for f in all_files if os.path.dirname(f) == dr and f.endswith(".qml")}

    root_types = dir_types("")

    # ── 7. local components that shadow a Qt built-in name must stay ─────────────────────────────
    shadows = sorted(root_types & builtins)
    if a.regen_local_types:
        with open(lfile, "w", encoding="utf-8") as fh:
            fh.write("# Local QML components whose names shadow a Qt / Quickshell built-in (generated by\n"
                     "# check-ship-drift.py --regen-local-types; one per line). Deleting one makes `Name {` silently\n"
                     "# resolve to the Qt type, so the gate requires each to stay in quickshell/'s qmldir or tree.\n")
            fh.write("\n".join(shadows) + "\n")
        print("wrote %d names to %s" % (len(shadows), lfile))
        return 0
    for name in sorted(load_list(lfile)):
        if name not in root_types:
            find("shadow", rel(lfile, root), "%s (a local component that shadows the Qt built-in of the same name is gone)" % name)
    file_re = re.compile(r"[\"']((?:\.{1,2}/)*[A-Za-z0-9_][A-Za-z0-9_./+-]*\.(?:%s))[\"']" % FILE_EXT)
    pre = r"(?:/usr/(?:local/)?(?:bin|sbin|libexec)/|/usr/lib/nyxus/)?"
    wrap = r"(?:setsid|nohup|env|systemd-run|sudo|pkexec|flock|timeout|nice|ionice|stdbuf)"
    cmd_rx = [
        # an argv array/list that STARTS with the program: QML command: [...], execDetached([...]), python [...]
        re.compile(r"\[\s*[\"']%s(%s)[\"']" % (pre, CMD)),
        # ... or that starts with a launcher wrapper: ["setsid", "nyxus-x"] / ["timeout", "5", "nyxus-x"]
        re.compile(r"\[\s*[\"']%s[\"'](?:\s*,\s*[^,\]]+?)*?\s*,\s*[\"']%s(%s)[\"']" % (wrap, pre, CMD)),
        # a launcher / menu row: { exec: "nyxus-mix" } / exec: "nyxus-x --flag"
        re.compile(r"\b(?:exec|cmd|command|run|launch)\s*:\s*[\"']%s(%s)(?=[\"' ])" % (pre, CMD)),
        # which / execDetached("x") / Process.exec("x")
        re.compile(r"(?:which|execDetached|startDetached|exec)\(\s*[\"']%s(%s)[\"']" % (pre, CMD)),
        # inside a shell string: exec X / command -v X / setsid X / ...
        re.compile(r"(?:^|[\"'\s;|&(`])(?:exec|command -v|which|nohup|setsid|env|sudo -n|pkexec)\s+%s(%s)(?![\w.-])" % (pre, CMD)),
        # an absolute install path anywhere
        re.compile(r"/usr/(?:local/)?(?:bin|sbin|libexec)/(%s)(?![\w.-])" % CMD),
        # the program as a whole string literal anywhere: ["sh","-c","nyxus-x"], ["bash","nyxus-x"], property tool: "nyxus-x"
        re.compile(r"(?:\[|,)\s*[\"']%s(%s)[\"']\s*(?:,|\])" % (pre, CMD)),
        # a shell string that begins with the program and an argument: "nyxus-tape status"
        re.compile(r"[\"'](%s) +[-a-z0-9\"'$]" % CMD),
        # after a shell operator inside a string: "...; nyxus-x" / "... && nyxus-x" / "$(nyxus-x"
        re.compile(r"(?:;|&&|\|\||\||\$\()\s*%s(%s)(?![\w.-])" % (pre, CMD)),
    ]
    sh_line = re.compile(r"^\s*(?:if\s+|then\s+|else\s+|do\s+|!\s+)?%s(%s)(?![\w.=-])" % (pre, CMD))
    path_ctx = re.compile(r"__file__|\bHERE\b|SELF_DIR|SCRIPT_DIR|\bBASE\b|dirname|shellPath")

    for r in sorted(scan):
        p = os.path.join(q, r)
        try:
            src = open(p, encoding="utf-8", errors="replace").read()
        except OSError as e:
            findings.append("read     %s -> %s" % (r, e))
            continue
        dr = os.path.dirname(r)
        is_qml, is_js = r.endswith(".qml"), r.endswith(".js")
        if is_qml or is_js:
            code, code_s = strip_qml(src)
        else:
            code, code_s = None, strip_hash_comments(src) if not r.endswith(".py") else re.sub(r"(?m)^\s*#[^\n]*", "", src)
        imported = [os.path.normpath(os.path.join(dr, m)) for m in re.findall(r'(?m)^\s*import\s+"([^"]+)"', src)]
        imported_dirs = [d if d != "." else "" for d in imported if not d.endswith((".js", ".mjs"))]

        # ── 2. types ──
        if is_qml:
            local = set(re.findall(r"(?m)^\s*component\s+([A-Z]\w*)\s*:", code))
            local |= set(re.findall(r"\benum\s+([A-Z]\w*)\s*\{", code))
            avail = dir_types(dr) | root_types | local
            for d in imported_dirs:
                avail |= dir_types(d)
            for ln, line in enumerate(code.split("\n"), 1):
                for m in re.finditer(r"(?<![\w.\"'$])([A-Z]\w*)\s*\{", line):
                    name = m.group(1)
                    if name in avail or name in builtins:
                        continue
                    find("type", "%s:%d" % (r, ln), name)

        # ── 3. files named in strings ──
        for ln, line in enumerate(code_s.split("\n"), 1):
            if not (is_qml or is_js) and not path_ctx.search(line):
                continue            # py/sh: only paths built from the script's own location
            for m in file_re.finditer(line):
                s = m.group(1)
                before, after = line[:m.start()].rstrip(), line[m.end():].lstrip()
                if "+" in s or before.endswith(("+", "/")) or after.startswith("+"):
                    continue        # built from a runtime prefix (sfxRoot + "x.wav"): not a tree path
                if "/" not in s and s in shipped_cmds:
                    continue        # a program on PATH (bin/nyxus-context-menu.sh)
                cands = [os.path.normpath(os.path.join(dr, s)), os.path.normpath(s)]
                cands += [os.path.normpath(os.path.join(d, s)) for d in imported_dirs]
                if any(c in all_files for c in cands):
                    continue
                find("file", "%s:%d" % (r, ln), s)

        # ── 5. joined paths ("shaders/x" + sfx + ".qsb", "audio/" + id + ".wav") ──
        if is_qml or is_js:
            for pos, parts in join_chains(code_s):
                exp = expand_chain(code_s, parts)
                if not exp:
                    continue
                ln = code_s.count("\n", 0, pos) + 1
                for kind, pat in exp:
                    if kind == "exact" and pat in all_files or any(os.path.normpath(os.path.join(d, pat)) in all_files for d in [dr] + imported_dirs if kind == "exact"):
                        continue
                    if kind == "glob":
                        pool = [f for f in all_files]
                        base = os.path.normpath(os.path.join(dr, pat)) if not pat.startswith("*") else pat
                        if glob_match(base, pool) or glob_match(os.path.normpath(pat) if not pat.startswith("*") else pat, pool) \
                           or any(glob_match(os.path.normpath(os.path.join(d, pat)), pool) for d in imported_dirs):
                            continue
                    find("pattern", "%s:%d" % (r, ln), pat if kind == "exact" else pat + "  (glob: no file matches)")

        # ── 6. `Name.prop` uses of a type that resolves nowhere ──
        if is_qml:
            ids = set(re.findall(r"\bid\s*:\s*([A-Za-z_]\w*)", code))
            aliases = set(re.findall(r"(?m)^\s*import\s+\S+(?:\s+[\d.]+)?\s+as\s+(\w+)", src))
            known = (avail | builtins | ids | aliases | JS_GLOBALS
                     | set(re.findall(r"\b(?:property|required property)\s+\w+\s+([A-Za-z_]\w*)", code))
                     | js_locals(code))
            for ln, line in enumerate(code.split("\n"), 1):
                if re.match(r"\s*(import|pragma)\b", line):
                    continue
                for m in re.finditer(r"(?<![\w.\"'$])([A-Z]\w*)\.[A-Za-z_]", line):
                    if re.match(r"^[A-Z]\d?$", m.group(1)):
                        continue            # a one-letter JS local (var L = ...), never a component
                    if m.group(1) not in known and m.group(1) not in seen_refs.setdefault(r, set()):
                        seen_refs[r].add(m.group(1))
                        find("ref", "%s:%d" % (r, ln), m.group(1))

        # ── 4. commands ──
        names = set()
        for line in code_s.split("\n"):
            for rx in cmd_rx:
                names.update(rx.findall(line))
            if r.endswith(".sh") or (not (is_qml or is_js) and not r.endswith(".py")):
                names.update(sh_line.findall(line))
        if is_qml or is_js:
            # a program held in a property / var and used as an argv head: `property string tool: "nyxus-x"` ... `[tool, "--go"]`
            for pm in re.finditer(r"(?:property\s+\w+\s+|\b(?:var|let|const)\s+)(\w+)\s*(?::|=)\s*[\"']%s(%s)[\"']" % (pre, CMD), code_s):
                if re.search(r"[\[,(]\s*(?:[\w$]+\.)*%s\s*[,\]]" % re.escape(pm.group(1)), code_s):
                    names.add(pm.group(2))
        launched.update(names)
        for name in sorted(names):
            if name in shipped_cmds:
                continue
            find("command", r, name)

    # ── 8. programs the shipped bin/ libexec/ sbin/ opt/nyxus scripts call ────────────────────────
    for sub in ("bin", "libexec", "sbin", "opt/nyxus"):
        base = os.path.join(root, sub)
        for d, dirs, files in os.walk(base):
            dirs[:] = [x for x in dirs if x not in (".git", "__pycache__", "tests")]
            for f in sorted(files):
                p = os.path.join(d, f)
                r = rel(p, root)
                if PROTECTED.search(r) or os.path.islink(p):
                    continue
                try:
                    if os.path.getsize(p) > 2_000_000:
                        continue
                    raw = open(p, "rb").read()
                except OSError as e:
                    findings.append("read     %s -> %s" % (r, e)); continue
                if b"\0" in raw[:4096]:
                    continue            # a compiled binary
                text = raw.decode("utf-8", "replace")
                if not text.startswith("#!") and not f.endswith((".py", ".sh")):
                    continue            # data files (layout.toml, units, icons) are not programs
                is_py = f.endswith(".py") or text.startswith("#!") and "python" in text.split("\n", 1)[0]
                body = re.sub(r"(?m)^\s*#[^\n]*", "", text)
                defined = set(re.findall(r"(?m)^\s*(?:function\s+)?(%s)\s*\(\)" % CMD, body)) | {f}
                names = set()
                for line in body.split("\n"):
                    for rx in cmd_rx:
                        names.update(rx.findall(line))
                    if not is_py:
                        names.update(sh_line.findall(line))
                launched.update(names)
                for name in sorted(names - defined):
                    if name in shipped_cmds:
                        continue
                    find("command", r, name)

    if a.list_commands:
        print("\n".join(sorted(launched)))
        return 0
    if findings:
        print("check-ship-drift: %d thing(s) the shell names are NOT in the tree:" % len(findings))
        for f in findings:
            print("  " + f)
        print("Add the missing file to the tree, or (only if it is not a shipped file) list it in %s with a reason."
              % rel(afile, root))
        return 1
    if not a.quiet:
        print("check-ship-drift: ok — %d shell files scanned, %d qmldir(s), %d built-in types, every named "
              "type / file / command is in the tree" % (len(scan), len(qmldirs), len(builtins)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
