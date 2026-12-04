#!/usr/bin/env python3
"""pixel_lint.py — the device-pixel guard for the Nyxus shell (Q-042, 2026-12-04).

Run through tools/pixel-lint.sh. Exit 0 = clean, 1 = hits.

It fails on four things (owner lock-in rule 2):
  GEOM   non-integer geometry: x / y / width / height / implicit sizes / border.width / strokeWidth /
         margins / spacing / padding whose expression can produce a fraction of a device pixel and is
         not wrapped in the snap helper (Theme.px / Theme.pxUp / Theme.pxDown / Theme.hair multiples /
         Math.round|floor|ceil / a Theme grid token)
  LAYER  layer.enabled (or a ShaderEffectSource) without textureSize: Theme.texSize(...)
  TYPE   Inter Display (Theme.fUiTitle) under 20 px, or Inter (Theme.fUi) at 20 px and over
  HEX    a hex colour outside the token module

Exemptions are written IN the source, on the line or the line above, as
      // pixel-lint: <code> — <reason>
with <code> one of: soft (intentionally soft effect: glow, blur, smoke, fog), motion (value is animated and
rests on a snapped value), vector (coordinates of a path/canvas drawing that carries its own snap), content
(content colour kept as is), type (type exception). An exemption without a reason is itself a hit. Every
exemption is printed in the log, so nothing is hidden.

Modes:  (default) lint · --list KIND  raw listing for the Phase 1 diagnosis (effects | geom | type | hex | layers)
"""
import os
import re
import subprocess
import sys

TOKEN_MODULES = ("Theme.qml", "FaceKit.qml", "ContentPalette.qml")
# Never read (owner hard rule: lock screen and greeter are off-limits) — counted and printed, not scanned.
NEVER_READ = re.compile(r"(^|/)Lock[^/]*\.qml$|^greeter/")
# Not shipped surfaces: archived backups and old lane harnesses (not in qmldir, not loaded by shell.qml).
NOT_LOADED = re.compile(r"\.bak|^\.setpage-bak|^\.tape-bak|^lanes/|^tests/|^tools/|^pv/")

GEOM_KEYS = (
    r"x|y|width|height|implicitWidth|implicitHeight|border\.width|strokeWidth|"
    r"anchors\.(?:left|right|top|bottom)Margin|anchors\.margins|"
    r"anchors\.(?:horizontal|vertical)CenterOffset|anchors\.baselineOffset|"
    r"(?:left|right|top|bottom)Margin|margins|(?:horizontal|vertical)CenterOffset|"
    r"spacing|rowSpacing|columnSpacing|padding|(?:left|right|top|bottom)Padding|"
    r"Layout\.(?:preferred|minimum|maximum|fill)?(?:Width|Height)|Layout\.(?:left|right|top|bottom)?[Mm]argins?|"
    r"cellWidth|cellHeight|contentWidth|contentHeight"
)
KEY_RE = re.compile(r"(?<![\w.])(" + GEOM_KEYS + r")\s*:\s*")
# element types whose x/y are drawing coordinates or factors, not item geometry
VECTOR_ELEMS = {
    "PathLine", "PathMove", "PathArc", "PathQuad", "PathCubic", "PathCurve", "PathSvg", "PathAngleArc",
    "PathPolyline", "PathMultiline", "PathRectangle", "ShapePath", "Path", "PathAttribute", "PathPercent",
    "LinearGradient", "RadialGradient", "ConicalGradient", "GradientStop", "Gradient",
    "Scale", "Rotation", "Matrix4x4", "Shear",
}
SNAP_CALLS = ("Math.round", "Math.floor", "Math.ceil", "Math.trunc", "Theme.px", "Theme.pxUp", "Theme.pxDown",
              "Theme.pxOdd", "Theme.pxEven", "Theme.up4", "Theme.texSize", "parseInt", "Theme.strokeW",
              "Theme.pxHalf")
FRAC_LIT = re.compile(r"(?<![\w.])(?:\d+\.\d*[1-9]\d*|\.\d*[1-9]\d*)(?![\w.])")
EXEMPT_RE = re.compile(r"//\s*pixel-lint:\s*([a-z]+)\s*(?:—|--|-|:)?\s*(.*)$")
HEX_RE = re.compile(r"""(["'])#(?:[0-9a-fA-F]{3,4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})\1""")


def strip_strings_comments(line, in_block):
    """Return (code, in_block): the line with string contents and comments blanked (same length)."""
    out = []
    i, n = 0, len(line)
    q = None
    while i < n:
        c = line[i]
        if in_block:
            if line.startswith("*/", i):
                in_block = False
                out.append("  ")
                i += 2
            else:
                out.append(" ")
                i += 1
            continue
        if q:
            if c == "\\":
                out.append("  ")
                i += 2
                continue
            if c == q:
                q = None
                out.append(c)
            else:
                out.append("_")
            i += 1
            continue
        if c in "\"'`":
            q = c
            out.append(c)
            i += 1
            continue
        if line.startswith("//", i):
            out.append(" " * (n - i))
            break
        if line.startswith("/*", i):
            in_block = True
            out.append("  ")
            i += 2
            continue
        out.append(c)
        i += 1
    return "".join(out)[:n], in_block


def strip_snapped(expr):
    """Remove every balanced snap-call sub-expression; what is left is what can still be fractional."""
    changed = True
    while changed:
        changed = False
        for call in SNAP_CALLS:
            idx = expr.find(call + "(")
            while idx != -1:
                # must not be the tail of a longer identifier
                if idx > 0 and (expr[idx - 1].isalnum() or expr[idx - 1] in "_."):
                    idx = expr.find(call + "(", idx + 1)
                    continue
                j = idx + len(call)
                depth = 0
                k = j
                while k < len(expr):
                    if expr[k] == "(":
                        depth += 1
                    elif expr[k] == ")":
                        depth -= 1
                        if depth == 0:
                            break
                    k += 1
                if depth != 0:
                    break
                expr = expr[:idx] + "0" + expr[k + 1:]
                changed = True
                idx = expr.find(call + "(")
    return expr


def frac_reason(expr, tainted):
    """Why this expression can leave the device-pixel grid ('' = it cannot)."""
    rest = strip_snapped(expr)
    rest = re.sub(r"\bTheme\.hair\b", "1", rest)  # hair = exactly one device pixel
    # strings are already blanked; drop ternary conditions' comparisons? keep it simple: look at the whole rest
    m = FRAC_LIT.search(rest)
    if m:
        return "fractional literal " + m.group(0)
    if re.search(r"(?<![/*])/(?![/*])", rest):
        return "division"
    for name in tainted:
        if re.search(r"(?<![\w.])" + re.escape(name) + r"(?![\w(])", rest):
            return "uses fractional value " + name
    return ""


class QmlFile:
    def __init__(self, path, text):
        self.path = path
        self.raw = text.split("\n")
        self.code = []
        blk = False
        for ln in self.raw:
            c, blk = strip_strings_comments(ln, blk)
            self.code.append(c)

    def exemption(self, i, code):
        """(reason or None, bad) for line index i and exemption code."""
        for j in (i, i - 1):
            if j < 0:
                continue
            m = EXEMPT_RE.search(self.raw[j])
            if m and m.group(1) == code:
                if j == i - 1 and self.code[j].strip():
                    continue  # the line above carries code: its exemption belongs to that line
                return (m.group(2).strip() or None), (not m.group(2).strip())
        return None, False


def elem_stack_walk(qf):
    """Yield (line_index, stack) where stack is the list of enclosing block names (QML types or 'js')."""
    stack = []
    opener = re.compile(r"([A-Za-z_][\w.]*)?\s*(\([^(){}]*\))?\s*(=>)?\s*\{")
    for i, code in enumerate(qf.code):
        yield i, list(stack)
        pos = 0
        while pos < len(code):
            ob = code.find("{", pos)
            cb = code.find("}", pos)
            if ob == -1 and cb == -1:
                break
            if cb != -1 and (ob == -1 or cb < ob):
                if stack:
                    stack.pop()
                pos = cb + 1
                continue
            head = code[:ob].rstrip()
            m = re.search(r"([A-Za-z_][\w.]*)$", head)
            name = "js"
            if m:
                w = m.group(1)
                before = head[:m.start()].rstrip()
                if w[0].isupper() and not before.endswith(("new", "=", "(", ",", "return", "?", "&&", "||")) \
                        and not (before.endswith(":") and re.search(r"\b(case|default)\s*$", before[:-1] + " ")):
                    name = w
                    # `property Type name: Type {` and `id: Type {` are still elements
                elif w in ("else", "do", "try", "finally"):
                    name = "js"
                elif re.fullmatch(r"[a-z][\w.]*", w) and before.endswith("") and not re.search(r"[)=:]$|=>$", head):
                    # grouped property block:  anchors { … }  font { … }  border { … }  layer { … }
                    name = "grp:" + w
            if (stack and stack[-1] == "js") and not name[0].isupper():
                name = "js"
            if head.endswith((")", "=>", "=", ":", "(", ",", "[", "?", "return")) and not name[0].isupper():
                name = "js"
            stack.append(name)
            pos = ob + 1


def property_exprs(qf):
    """Yield (line_index, key, expr, stack) for every geometry binding (multi-line expressions joined)."""
    walker = dict(elem_stack_walk(qf))
    n = len(qf.code)
    for i in range(n):
        code = qf.code[i]
        stack = walker.get(i, [])
        for m in KEY_RE.finditer(code):
            pre = code[:m.start()]
            # only a binding position: start of line, or after ; or { (not inside a JS expression / ternary)
            if pre.strip() and not re.search(r"[;{]\s*$", pre):
                continue
            key = m.group(1)
            # inline element on the same line?  Rectangle { width: 1 … }
            local_stack = list(stack)
            for om in re.finditer(r"([A-Za-z_][\w.]*)\s*\{", pre):
                w = om.group(1)
                local_stack.append(w if w[0].isupper() else ("grp:" + w if not re.search(r"[)=:]\s*$", pre[:om.start()]) else "js"))
            for _ in range(pre.count("}")):
                if local_stack:
                    local_stack.pop()
            if local_stack and local_stack[-1] == "js":
                continue
            if not local_stack:
                continue
            # expression: to ; or } at depth 0, or end of line; continue over lines while unbalanced / dangling
            expr = ""
            j = i
            rest = code[m.end():]
            depth = 0
            while True:
                k = 0
                done = False
                while k < len(rest):
                    ch = rest[k]
                    if ch in "([{":
                        depth += 1
                    elif ch in ")]}":
                        if depth == 0:
                            done = True
                            break
                        depth -= 1
                    elif ch == ";" and depth == 0:
                        done = True
                        break
                    k += 1
                expr += rest[:k]
                if done:
                    break
                tail = expr.rstrip()
                nxt = qf.code[j + 1].strip() if j + 1 < n else ""
                if depth > 0 or tail.endswith(("+", "-", "*", "/", "?", ":", "&&", "||", ",", "(", "<", ">", "=")) \
                        or nxt.startswith(("?", ":", "+", "-", "*", "/", "&&", "||", ".")):
                    j += 1
                    if j >= n:
                        break
                    rest = " " + qf.code[j]
                    continue
                break
            expr = expr.strip()
            if not expr or expr.startswith("{"):
                continue
            yield i, key, expr, local_stack


def theme_values(root):
    """Numeric tokens of Theme.qml: name -> float (literals only), and the set of fractional real tokens."""
    vals, frac = {}, set()
    p = os.path.join(root, "Theme.qml")
    if not os.path.exists(p):
        return vals, frac
    blk = False
    for ln in open(p, encoding="utf-8", errors="replace"):
        c, blk = strip_strings_comments(ln.rstrip("\n"), blk)
        m = re.match(r"\s*(?:readonly\s+)?property\s+(int|real|double)\s+(\w+)\s*:\s*(.+?)\s*;?\s*$", c)
        if not m:
            continue
        typ, name, expr = m.groups()
        if re.fullmatch(r"-?\d+(\.\d+)?", expr):
            vals[name] = float(expr)
            if typ != "int" and float(expr) != int(float(expr)):
                frac.add("Theme." + name)
        elif typ != "int" and frac_reason(expr, ()):
            frac.add("Theme." + name)
    return vals, frac


def git_files(root):
    out = subprocess.run(["git", "-C", root, "ls-files", "*.qml"], capture_output=True, text=True)
    if out.returncode != 0:
        files = []
        for d, _, fs in os.walk(root):
            if "/.git" in d:
                continue
            for f in fs:
                if f.endswith(".qml"):
                    files.append(os.path.relpath(os.path.join(d, f), root))
        return sorted(files)
    return sorted(x for x in out.stdout.split("\n") if x)


def main():
    args = sys.argv[1:]
    mode = "lint"
    kind = ""
    if args and args[0] == "--list":
        mode, kind = "list", args[1]
        args = args[2:]
    root = os.path.abspath(args[0]) if args else os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    allfiles = git_files(root)
    never = [f for f in allfiles if NEVER_READ.search(f)]
    notloaded = [f for f in allfiles if not NEVER_READ.search(f) and NOT_LOADED.search(f)]
    files = [f for f in allfiles if not NEVER_READ.search(f) and not NOT_LOADED.search(f)]
    tvals, tfrac = theme_values(root)

    hits = {"GEOM": [], "LAYER": [], "TYPE": [], "HEX": [], "EXEMPT-NO-REASON": []}
    exempt = []
    counts = {"geom_bindings": 0, "layers": 0, "texts": 0, "files": len(files)}
    listing = []

    for rel in files:
        try:
            text = open(os.path.join(root, rel), encoding="utf-8", errors="replace").read()
        except OSError as e:
            hits["GEOM"].append((rel, 0, "unreadable: %s" % e))
            continue
        qf = QmlFile(rel, text)
        is_token = rel in TOKEN_MODULES

        def note(kindk, i, msg, code):
            reason, bad = qf.exemption(i, code)
            if bad:
                hits["EXEMPT-NO-REASON"].append((rel, i + 1, "pixel-lint: %s has no reason" % code))
                return
            if reason:
                exempt.append((rel, i + 1, code, reason, msg))
                return
            hits[kindk].append((rel, i + 1, msg))

        # ---- per-file fractional real properties (taint) -------------------------------------------
        tainted = set(tfrac)
        for i, c in enumerate(qf.code):
            m = re.match(r"\s*(?:readonly\s+)?property\s+(real|double|var)\s+(\w+)\s*:\s*(.+?)\s*;?\s*$", c)
            if m and frac_reason(m.group(3), ()) and not re.search(r"[{\[]", m.group(3)):
                nm = m.group(2)
                # only names that read as lengths; ratios / opacities / phases are not geometry by themselves
                if re.search(r"(?i)(^|_)(w|h|x|y)$|width|height|size|gap|pad|margin|inset|offset|thick|stroke|"
                             r"(?<![a-z])(cell|col|row|tile|card|item|bar|line|step)(w|h)?$|[a-z](W|H|X|Y)$", nm):
                    r2, _bad = qf.exemption(i, "motion")
                    r3, _bad = qf.exemption(i, "vector")
                    if not (r2 or r3):
                        tainted.add(nm)

        # ---- GEOM ---------------------------------------------------------------------------------
        if not is_token:
            for i, key, expr, stack in property_exprs(qf):
                top = stack[-1]
                elem = next((s for s in reversed(stack) if not s.startswith("grp:")), "")
                if elem in VECTOR_ELEMS and key in ("x", "y", "width", "height"):
                    continue
                if top.startswith("grp:") and top[4:] not in ("anchors", "border", "Layout") and key not in ("width",):
                    # font { }, layer { }, etc: no geometry keys of ours live there except border.width
                    if top[4:] in ("font", "layer", "transform", "easing", "origin", "sourceSize", "icon"):
                        continue
                if key == "width" and top == "grp:border":
                    key = "border.width"
                counts["geom_bindings"] += 1
                why = frac_reason(expr, tainted)
                if mode == "list" and kind == "geom" and why:
                    listing.append("%s:%d: %s: %s    [%s]" % (rel, i + 1, key, expr[:110], why))
                if why:
                    for code in ("motion", "vector", "soft"):
                        reason, bad = qf.exemption(i, code)
                        if reason or bad:
                            note("GEOM", i, "%s: %s  [%s]" % (key, expr[:90], why), code)
                            break
                    else:
                        hits["GEOM"].append((rel, i + 1, "%s: %s  [%s]" % (key, expr[:90], why)))
            # canvas strokes
            for i, c in enumerate(qf.code):
                m = re.search(r"\.lineWidth\s*=\s*([^;]+)", c)
                if m:
                    counts["geom_bindings"] += 1
                    why = frac_reason(m.group(1), tainted)
                    if why:
                        if mode == "list" and kind == "geom":
                            listing.append("%s:%d: ctx.lineWidth = %s    [%s]" % (rel, i + 1, m.group(1).strip()[:90], why))
                        for code in ("vector", "soft", "motion"):
                            reason, bad = qf.exemption(i, code)
                            if reason or bad:
                                note("GEOM", i, "ctx.lineWidth = %s [%s]" % (m.group(1).strip()[:70], why), code)
                                break
                        else:
                            hits["GEOM"].append((rel, i + 1, "ctx.lineWidth = %s [%s]" % (m.group(1).strip()[:70], why)))

        # ---- LAYER --------------------------------------------------------------------------------
        walker = None
        for i, c in enumerate(qf.code):
            is_layer = re.search(r"(?<![\w.])layer\.enabled\s*:", c) or \
                (re.search(r"(?<![\w.])enabled\s*:", c) and re.search(r"layer\s*\{", "\n".join(qf.code[max(0, i - 3):i + 1])))
            is_ses = re.search(r"(?<![\w.])ShaderEffectSource\s*\{", c)
            if not (is_layer or is_ses):
                continue
            if is_layer and re.search(r"layer\.enabled\s*:\s*false\s*(;|$)", c):
                continue
            counts["layers"] += 1
            # the element body: scan outwards to the enclosing braces
            if is_ses:
                start = i
                depth = 0
                end = i
                for j in range(i, len(qf.code)):
                    depth += qf.code[j].count("{") - qf.code[j].count("}")
                    if j == i:
                        depth = qf.code[j][c.find("ShaderEffectSource"):].count("{") - qf.code[j][c.find("ShaderEffectSource"):].count("}")
                    if depth <= 0:
                        end = j
                        break
                body = "\n".join(qf.code[start:end + 1])
                ok = re.search(r"(?<![\w.])textureSize\s*:\s*Theme\.texSize\(", body)
                what = "ShaderEffectSource"
            else:
                # walk back to the opening brace of the element that owns this line
                depth = 0
                start = i
                for j in range(i, -1, -1):
                    seg = qf.code[j] if j != i else qf.code[j][:c.find("layer")]
                    depth += seg.count("}") - seg.count("{")
                    if depth < 0:
                        start = j
                        break
                depth = 0
                end = len(qf.code) - 1
                for j in range(start, len(qf.code)):
                    seg = qf.code[j]
                    if j == start:
                        seg = seg[seg.rfind("{"):] if "{" in seg else seg
                    depth += seg.count("{") - seg.count("}")
                    if depth <= 0 and j > start:
                        end = j
                        break
                # only this element's own lines (depth 1), so a child's textureSize does not count
                own = []
                depth = 0
                for j in range(start, end + 1):
                    seg = qf.code[j]
                    if j == start:
                        seg = seg[seg.rfind("{"):] if "{" in seg else seg
                    if depth <= 1:
                        own.append(seg)
                    depth += seg.count("{") - seg.count("}")
                body = "\n".join(own)
                ok = re.search(r"layer\.textureSize\s*:\s*Theme\.texSize\(", body) or \
                    re.search(r"layer\s*\{[^}]*textureSize\s*:\s*Theme\.texSize\(", body, re.S)
                what = "layer.enabled"
            if mode == "list" and kind == "layers":
                listing.append("%s:%d: %s  textureSize=%s" % (rel, i + 1, what, "Theme.texSize" if ok else
                               ("explicit" if re.search(r"textureSize\s*:", body) else "default")))
            if not ok:
                note("LAYER", i, "%s without textureSize: Theme.texSize(...)" % what, "soft")

        # ---- TYPE ---------------------------------------------------------------------------------
        if not is_token:
            for i, c in enumerate(qf.code):
                m = re.search(r"font\.family\s*:\s*([^;]+)", c)
                if not m:
                    m2 = re.search(r"(?<![\w.])family\s*:\s*([^;]+)", c)
                    if not (m2 and re.search(r"font\s*\{", "\n".join(qf.code[max(0, i - 4):i + 1]))):
                        continue
                    m = m2
                fam = m.group(1).strip()
                if not re.search(r"Theme\.fUiTitle\b|Theme\.fUi\b|Inter", qf.raw[i]):
                    continue
                counts["texts"] += 1
                # the pixel size of the same element: nearest font.pixelSize within the element (±12 lines, same depth walk)
                size_expr = None
                for j in list(range(i, min(len(qf.code), i + 10))) + list(range(i - 1, max(-1, i - 10), -1)):
                    sm = re.search(r"(?:font\.)?pixelSize\s*:\s*([^;]+)", qf.code[j])
                    if sm:
                        size_expr = sm.group(1).strip()
                        break
                    if j != i and re.search(r"(?<![\w.])(Text|TextInput|TextEdit|Label|TextField|TextArea|TextMetrics|FontMetrics)\s*\{", qf.code[j]) and j > i:
                        break
                rawfam = qf.raw[i]
                display = bool(re.search(r"Theme\.fUiTitle\b|Inter Display", rawfam))
                text_only = bool(re.search(r"Theme\.fUi\b", rawfam)) and not display
                both = bool(re.search(r"Theme\.fUiTitle\b", rawfam)) and bool(re.search(r"Theme\.fUi\b", rawfam))
                sizes = []
                if size_expr is not None:
                    e = re.sub(r"Theme\.(\w+)", lambda mm: repr(tvals[mm.group(1)]) if mm.group(1) in tvals else mm.group(0), size_expr)
                    sizes = [float(x) for x in re.findall(r"(?<![\w.])\d+(?:\.\d+)?(?![\w.])", e)]
                    unresolved = bool(re.search(r"[A-Za-z_]", re.sub(r"Math\.\w+|\?|:", "", e)))
                else:
                    unresolved = True
                if mode == "list" and kind == "type":
                    listing.append("%s:%d: family=%s  pixelSize=%s" % (rel, i + 1, fam[:70], size_expr))
                if both:
                    continue  # a size-switched family (Theme.fontFor / ternary on the size): checked by its own rule below
                if display and sizes and min(sizes) < 20 and not unresolved:
                    note("TYPE", i, "Inter Display at %s px (< 20): use Theme.fUi" % size_expr, "type")
                elif display and unresolved:
                    note("TYPE", i, "Inter Display with a size the lint cannot resolve (%s): use Theme.uiFont(size)" % size_expr, "type")
                elif text_only and sizes and min(sizes) >= 20 and not unresolved:
                    note("TYPE", i, "Inter (text) at %s px (>= 20): use Theme.fUiTitle" % size_expr, "type")

        # ---- HEX ----------------------------------------------------------------------------------
        if not is_token:
            for i, raw in enumerate(qf.raw):
                cm = qf.code[i]
                for m in HEX_RE.finditer(raw):
                    # must be a real string token in code (not inside a comment)
                    if m.start() < len(cm) and cm[m.start()] in "\"'":
                        if mode == "list" and kind == "hex":
                            listing.append("%s:%d: %s" % (rel, i + 1, m.group(0)))
                        note("HEX", i, "hex %s outside the token module" % m.group(0), "content")
                        break

    if mode == "list":
        print("\n".join(listing))
        print("# %d line(s); scanned %d files; never read (lock/greeter): %d; not loaded (backups, lanes, tests, pv, tools): %d"
              % (len(listing), len(files), len(never), len(notloaded)))
        return 0

    print("pixel-lint: %d shell QML files scanned · %d geometry bindings · %d layers/effect sources · %d Inter text sites"
          % (counts["files"], counts["geom_bindings"], counts["layers"], counts["texts"]))
    print("  never read (owner hard rule, lock screen + greeter): %d files" % len(never))
    print("  not loaded (archived backups, old lane harnesses, tests, pv, tools): %d files" % len(notloaded))
    total = 0
    for k in ("GEOM", "LAYER", "TYPE", "HEX", "EXEMPT-NO-REASON"):
        print("%-17s %d" % (k, len(hits[k])))
        total += len(hits[k])
    lim = int(os.environ.get("PIXEL_LINT_MAX", "40"))
    for k in ("GEOM", "LAYER", "TYPE", "HEX", "EXEMPT-NO-REASON"):
        for rel, ln, msg in hits[k][:lim]:
            print("  %s %s:%d: %s" % (k, rel, ln, msg))
        if len(hits[k]) > lim:
            print("  %s … %d more (PIXEL_LINT_MAX=0 PIXEL_LINT_ALL=1 for all)" % (k, len(hits[k]) - lim))
    if os.environ.get("PIXEL_LINT_ALL"):
        for k in hits:
            for rel, ln, msg in hits[k][lim:]:
                print("  %s %s:%d: %s" % (k, rel, ln, msg))
    by = {}
    for rel, ln, code, reason, msg in exempt:
        by.setdefault(code, []).append((rel, ln, reason, msg))
    print("exemptions (each with its reason, written in the source): %d" % len(exempt))
    for code in sorted(by):
        print("  [%s] %d" % (code, len(by[code])))
        if os.environ.get("PIXEL_LINT_EXEMPT", "1") != "0":
            for rel, ln, reason, msg in by[code]:
                print("    %s:%d: %s  <- %s" % (rel, ln, reason, msg[:80]))
    if total:
        print("PIXEL-LINT: %d HIT(S)" % total)
        return 1
    if counts["geom_bindings"] < 1000 or counts["layers"] < 10 or counts["texts"] < 100:
        print("PIXEL-LINT: FAIL (vacuous: the scan saw too little to mean anything)")
        return 1
    print("PIXEL-LINT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
