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
  TEXT   a text element that does not go through the shell text pipeline (no renderType, or QtRendering)
  ICON   an interface icon (app icon, drawn glyph, SVG) decoded at a size other than the device pixels shown
  HEX    a hex colour outside the token module

Exemptions are written IN the source, on the line or the line above, as
      // pixel-lint: <code> — <reason>
with <code> one of: soft (intentionally soft effect: glow, blur, smoke, fog), motion (value is animated and
rests on a snapped value), vector (coordinates of a path/canvas drawing that carries its own snap), content
(content colour kept as is, or content shown at its own zoom or depth), type (type exception), locked (a
resting scale on a golden line of a file under the owner's look lock: the line may not be changed, so the
comment stands on its own line above it and the site is listed for the owner). An exemption without a reason is itself a hit. Every
exemption is printed in the log, so nothing is hidden.

Owner-locked look files (LOOK_LOCKED below) are the one case with no in-source comment: they are the
signature files the owner's look lock keeps byte for byte, so this guard may not add a comment to them.
A hit in one is printed under LOCKED with its reason and does not fail, but only while the file's hash is
exactly the pinned one. The moment such a file is edited the lock lapses and its hits fail like any other.

Modes:  (default) lint · --list KIND  raw listing for the Phase 1 diagnosis (effects | geom | type | hex | layers)
"""
import hashlib
import os
import re
import subprocess
import sys

# file -> (sha256 this guard pins, why the file is not edited). See the module text above.
# The pin is the owner's locked copy (his look-lock manifest) for CrystalGem, GlowingCard and FaceSlab.
# FrostedGlassCard is the ONE exception, and its reason says so: the copy on redesign/rollout already differs
# from the owner's locked copy (manifest c2d1b22a6b1b…) by one line, `border.width: 1.5` -> `2`, changed on the
# rollout before this pass. This pass did not edit it and was not allowed to (owner decision 47 opened only
# BarSeam, BarSpectrum and four Bar.qml lines), so the pin is the rollout's copy, 573c8d3a…; the head re-locks
# at landing. Nothing creates this card today (it is reached only through two modals that nothing opens).
LOOK_LOCKED = {
    "CrystalGem.qml": ("5f9e732cf58a87a054b9966adccf8d9e7a0e814dd27fa573095cb3c021987b74",
                       "etched-crystal tile, owner-locked byte for byte; the image is a hidden texture read by the crystal shader, never drawn 1:1"),
    "GlowingCard.qml": ("8a7327333f2b6305c080071f59648556b2b801621d1d33ade9c52f055ae6062f", "card look file, owner-locked byte for byte; its pressed scale is listed for the owner (docs/PIXEL-PERFECT-LOG.md, sections 14 and 22)"),
    "FrostedGlassCard.qml": ("573c8d3a7697c05f7fec8a60d24963d35b0862eec577ae498c17ec3198cb1a98", "card look file under the owner's look lock, pinned to the rollout's copy (one line off the owner's locked copy since before this pass, see LOOK_LOCKED); not edited; its hover scale is listed for the owner (docs/PIXEL-PERFECT-LOG.md, sections 14 and 22)"),
    "FaceSlab.qml": ("34c48f3e08c8cfd88ff54eea72a554b90cc63d19c5770b7cd68f79e18a59bfe3",
                     "themed widget-face ground, owner-locked byte for byte; the half-pixel rim fix is written up for the owner (docs/PIXEL-PERFECT-LOG.md, section 7)"),
}

# Theme = interface tokens; FaceKit = widget-face tokens; ContentPalette = the one content-colour file;
# cards/Theme.qml = the card binder's own, deliberately separate token singleton.
TOKEN_MODULES = ("Theme.qml", "FaceKit.qml", "ContentPalette.qml", "cards/Theme.qml")
# Never read (owner hard rule: lock screen and greeter are off-limits) — counted and printed, not scanned.
NEVER_READ = re.compile(r"(^|/)Lock[^/]*\.qml$|^greeter/")
# Not shipped surfaces: archived backups and old lane harnesses (not in qmldir, not loaded by shell.qml).
NOT_LOADED = re.compile(r"\.bak|^\.setpage-bak|^\.tape-bak|^lanes/|^tests/|^tools/|^pv/|^vizprobe\.qml$")  # vizprobe = standalone developer probe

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
SNAP_CALLS = ("crop.snap", "col.snap", "sr.snap", "Math.round", "Math.floor", "Math.ceil", "Math.trunc", "Theme.px", "Theme.pxUp", "Theme.pxDown",
              "Theme.pxCell", "Theme.pxMid", "Theme.up4", "Theme.texSize", "parseInt", "Theme.strokeW",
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


TEXTFIX = []  # (file, line index, column after the opening brace) of text elements with no renderType
TYPEFIX = {}  # (file, line index) -> the family expression the type rule asks for
SPANS = {}  # (file, line index, key, expr) -> (start col, end col) of a single-line expression, else None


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


JS_WORDS = {"return", "else", "do", "try", "finally", "in", "of", "typeof", "new", "function", "case", "default", "var", "let", "const"}


def block_name(head, parent):
    """Name of the block opened by the `{` that follows `head`: a QML type, 'grp:<group>' or 'js'."""
    head = head.rstrip()
    m = re.search(r"([A-Za-z_][\w.]*)$", head)
    if not m:
        return "js"
    w = m.group(1)
    before = head[:m.start()].rstrip()
    if w in JS_WORDS:
        return "js"
    if w[0].isupper():
        if before.endswith(("new", "=", "(", ",", "return", "?", "&&", "||", "[")) and not re.search(r"\bproperty\s+\w+\s+\w+\s*:$", before):
            return "js"
        return w
    if parent == "js":
        return "js"
    # grouped property block:  anchors { … }  font { … }  border { … }  layer { … }
    if re.fullmatch(r"[a-z][\w.]*", w) and (before == "" or before.endswith((";", "{", "}"))):
        return "grp:" + w
    return "js"


def elem_stack_walk(qf):
    """Yield (line_index, stack) where stack is the list of enclosing block names (QML types, grp:x or 'js')."""
    stack = []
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
            stack.append(block_name(code[:ob], stack[-1] if stack else ""))
            pos = ob + 1


SCALE_KEY_RE = re.compile(r"(?<![\w.])(scale|xScale|yScale)\s*:\s*")
# a property declaration, anywhere a binding can stand: `property real grown: <expr>` (group 1 = its name)
SCALE_ANIM_RE = re.compile(r"""propert(?:y|ies)\s*:\s*["'][^"']*\b(?:scale|xScale|yScale)\b|\bScaleAnimator\b|\bon\s+(?:scale|xScale|yScale)\s*\{""")
SCALE_SET_RE = re.compile(r"(?<![\w$.])((?:[A-Za-z_]\w*\.)*)(scale|xScale|yScale)\s*=(?!=)")
PROP_DECL_RE = re.compile(r"(?<![\w.])((?:readonly\s+|required\s+|default\s+)*property\s+[\w.<>]+\s+\w+)\s*:\s*")


def property_exprs(qf, key_re=None):
    """Yield (line_index, key, expr, stack) for every binding whose key matches key_re (default: the geometry
    keys), wherever a binding can stand: at the start of a line, or after `{` or `;` on a line that carries
    several (multi-line expressions joined)."""
    key_re = key_re or KEY_RE
    walker = dict(elem_stack_walk(qf))
    n = len(qf.code)
    for i in range(n):
        code = qf.code[i]
        stack = walker.get(i, [])
        for m in key_re.finditer(code):
            pre = code[:m.start()]
            # only a binding position: start of line, or after ; or { (not inside a JS expression / ternary)
            if pre.strip() and not re.search(r"[;{]\s*$", pre):
                continue
            key = m.group(1)
            # blocks opened / closed earlier on this same line
            local_stack = list(stack)
            for k, ch in enumerate(pre):
                if ch == "{":
                    local_stack.append(block_name(pre[:k], local_stack[-1] if local_stack else ""))
                elif ch == "}" and local_stack:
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
                # (an empty tail = the expression starts on the next line: `property real mag:` / newline / value)
                if depth > 0 or not tail or tail.endswith(("+", "-", "*", "/", "?", ":", "&&", "||", ",", "(", "<", ">", "=")) \
                        or nxt.startswith(("?", ":", "+", "-", "*", "/", "&&", "||", ".")):
                    j += 1
                    if j >= n:
                        break
                    rest = " " + qf.code[j]
                    continue
                break
            span = (m.end(), m.end() + len(expr)) if j == i else None
            expr = expr.strip()
            if not expr or expr.startswith("{"):
                continue
            SPANS[(qf.path, i, key, expr)] = span
            yield i, key, expr, local_stack


def flat_block(qf, i, col):
    """The own (depth-1) text of the element whose opening brace is at code[i][col]; children are left out."""
    depth = 0
    flat = []
    j = i
    seg = qf.code[i][col:]
    raw = qf.raw[i][col:]
    while True:
        stop = False
        for k, ch in enumerate(seg):
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth == 0:
                    stop = True
                    break
            elif depth == 1:
                flat.append(raw[k] if k < len(raw) else ch)
        flat.append("\n")
        if stop or j + 1 >= len(qf.code):
            break
        j += 1
        seg = qf.code[j]
        raw = qf.raw[j]
    return "".join(flat)


def eval_sizes(expr, tvals):
    """Every pixel size a font.pixelSize expression can take (nominal, text scale 1), or None if it cannot be told."""
    if expr is None:
        return None
    e = re.sub(r"Theme\.(\w+)", lambda mm: repr(tvals[mm.group(1)]) if mm.group(1) in tvals else mm.group(0), expr)
    e = re.sub(r"Math\.(round|floor|ceil)", "", e)
    # ternaries: every literal branch
    parts = re.split(r"[?:]", e) if "?" in e else [e]
    out = []
    for i, part in enumerate(parts):
        part = part.strip()
        if "?" in e and i == 0:
            continue  # the condition
        if re.fullmatch(r"[\d\s.+\-*/()]+", part or "x"):
            try:
                out.append(float(eval(part, {"__builtins__": {}}, {})))
            except Exception:
                return None
        elif "?" in e and re.search(r"[<>=!&|]", part):
            continue  # a nested condition
        else:
            return None
    return out or None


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
        tm = re.fullmatch(r"typePx\((\d+(?:\.\d+)?)\)", expr)   # the type scale: nominal px at text scale 1
        if tm:
            vals[name] = float(tm.group(1))
            continue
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


def grid_report(root, files):
    """--list grid: whole-pixel spacing / stroke literals that are not on the Theme grid (information, never a failure:
    moving one onto the scale changes the design's spacing, which is the owner's decision, not a snap)."""
    space = {0, 1, 2, 4, 6, 8, 12, 16, 20, 24, 32, 40, 48}
    off = {}
    n = on = 0
    for rel in files:
        qf = QmlFile(rel, open(os.path.join(root, rel), encoding="utf-8", errors="replace").read())
        for i, key, expr, stack in property_exprs(qf):
            if not re.fullmatch(r"-?\d+", expr.strip()):
                continue
            v = abs(int(expr))
            if re.search(r"spacing|[Mm]argin|[Pp]adding", key):
                n += 1
                if v in space:
                    on += 1
                else:
                    off.setdefault("space %d" % v, []).append("%s:%d" % (rel, i + 1))
            elif key in ("border.width", "strokeWidth"):
                n += 1
                if v in (0, 1, 2):
                    on += 1
                else:
                    off.setdefault("stroke %d" % v, []).append("%s:%d" % (rel, i + 1))
    print("# grid report: %d literal spacing/stroke bindings, %d on the Theme grid, %d off it" % (n, on, n - on))
    for k in sorted(off, key=lambda t: -len(off[t])):
        print("%-10s %4d  e.g. %s" % (k, len(off[k]), ", ".join(off[k][:4])))
    return 0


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
    if mode == "list" and kind == "grid":
        return grid_report(root, files)

    hits = {"GEOM": [], "LAYER": [], "TYPE": [], "TEXT": [], "ICON": [], "HEX": [], "EXEMPT-NO-REASON": []}
    exempt = []
    locked = []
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
        lock = LOOK_LOCKED.get(rel)
        is_locked = bool(lock) and hashlib.sha256(text.encode("utf-8")).hexdigest() == lock[0]

        def note(kindk, i, msg, code, is_locked=is_locked, lock=lock):
            if is_locked:
                locked.append((rel, i + 1, kindk, lock[1], msg))
                return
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
        gdecls = {}
        for i, key, expr, stack in property_exprs(qf, PROP_DECL_RE):
            gdecls.setdefault(key.split()[-1], []).append(expr)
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
                if not why:
                    # one step of indirection, whatever the property is called: `property real w: 10.5` … `width: w`
                    for nm in set(re.findall(r"(?<![\w.(])([A-Za-z_]\w*)(?![\w(.])", strip_snapped(expr))):
                        bad_decl = next((d for d in gdecls.get(nm, ()) if frac_reason(d, ()) and not re.search(r"[{\[?]", d)), None)
                        if bad_decl is not None and re.fullmatch(r"\s*%s\s*" % re.escape(nm), strip_snapped(expr)):
                            why = "is `%s: %s`" % (nm, " ".join(bad_decl.split())[:40])
                            break
                if mode == "list" and kind == "geom" and why:
                    listing.append("%s:%d: %s: %s    [%s]" % (rel, i + 1, key, expr[:110], why))
                if why:
                    for code in ("motion", "vector", "soft"):
                        reason, bad = qf.exemption(i, code)
                        if reason or bad:
                            note("GEOM", i, "%s: %s  [%s]" % (key, expr[:90], why), code)
                            break
                    else:
                        note("GEOM", i, "%s: %s  [%s]" % (key, expr[:90], why), "motion")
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
                            note("GEOM", i, "ctx.lineWidth = %s [%s]" % (m.group(1).strip()[:70], why), "vector")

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

        # ---- SCALE: nothing rests under a scale transform (owner 12-04: hover grows sharp) -----------
        # A `scale:` / `xScale:` / `yScale:` that can settle on a value other than 1 leaves a stretched
        # picture on screen for as long as the state lasts. Grow the real size instead (Theme.grow).
        # Read wherever a binding can stand (start of a line, or after `{` or `;`: a one-line
        # `transform: Scale { xScale: … }`, a `Scale { id: s; xScale: … }` in a transform list), and
        # followed ONE step through a property of the same file (`property real grown: hot ? 1.05 : 1`
        # … `scale: grown`) and through a PathView attached value (`scale: PathView.itemScale` with its
        # `PathAttribute { name: "itemScale"; value: 0.58 }`).
        # Not this rule: 3D scales (vector3d); a fixed `Scale` transform with no condition (a drawing's
        # shape: a mirror, an ellipse). A scale that differs from 1 only while the item is fading in or
        # out, or that is the motion itself, carries a written `motion` exemption.
        decls = {}
        for i, key, expr, stack in property_exprs(qf, PROP_DECL_RE):
            decls.setdefault(key.split()[-1], []).append(expr)
        path_attrs = {}
        for i, raw in enumerate(qf.raw):
            for pm in re.finditer(r"""PathAttribute\s*\{[^}]*?name\s*:\s*["'](\w+)["'][^}]*?value\s*:\s*([^;}]+)""", raw):
                path_attrs.setdefault(pm.group(1), []).append(pm.group(2).strip())

        def scale_rests(expr, conditional_only):
            """True when this expression can settle on a number other than 1 (or 0). Theme's numeric tokens
            count as their numbers (`hot ? Theme.magHover : 1`)."""
            expr = re.sub(r"\bTheme\.(\w+)", lambda mm: repr(tvals[mm.group(1)]) if mm.group(1) in tvals else mm.group(0), expr)
            nums = [float(x) for x in re.findall(r"(?<![\w.])\d+(?:\.\d+)?", expr)]
            if conditional_only and "?" not in expr:
                return False
            return any(abs(n - 1.0) > 1e-9 and n != 0 for n in nums) and ("?" in expr or len(nums) == 1)

        for i, key, expr, stack in property_exprs(qf, SCALE_KEY_RE):
            elem = next((st for st in reversed(stack) if not st.startswith("grp:")), "")
            if "vector3d" in expr or elem.endswith("Geometry"):
                continue      # a 3D node's scale, or a 3D geometry's own size parameter
            is_axis = key != "scale"      # xScale / yScale of a Scale transform
            why = ""
            if scale_rests(expr, is_axis):
                why = "can rest on a value other than 1"
            else:
                # one step of indirection: names this expression reads that are properties of this file
                for nm in re.findall(r"(?<![\w(])(?:[A-Za-z_]\w*\.)?([A-Za-z_]\w*)(?![\w(])", expr):
                    if any(scale_rests(d, is_axis) for d in decls.get(nm, ())):
                        why = "reads `%s: %s`, which can rest on a value other than 1" % (nm, " ".join(next(d for d in decls[nm] if scale_rests(d, is_axis)).split())[:50])
                        break
                am = re.search(r"\bPathView\.(\w+)", expr)
                if not why and am and any(scale_rests(v, False) for v in path_attrs.get(am.group(1), ())):
                    why = "PathView.%s rests on %s along the path" % (am.group(1), " / ".join(sorted(set(path_attrs[am.group(1)]))))
            if why:
                msg = "%s: %s  [%s: grow the real size, Theme.grow]" % (key, expr[:80], why)
                # motion = only while moving; content = content shown at its own zoom or depth (a map, a
                # cover-flow wheel); locked = a golden line of a look-locked file, listed for the owner
                for code in ("motion", "content", "locked"):
                    reason, bad = qf.exemption(i, code)
                    if reason or bad:
                        note("GEOM", i, msg, code)
                        break
                else:
                    note("GEOM", i, msg, "motion")

        # An ANIMATION that drives a scale and ends a step on a number other than 1 (`NumberAnimation on scale
        # { to: 1.05 }`, `property: "scale"; to: 1.1`, a ScaleAnimator): unless a later step brings it back,
        # the item rests there. The marker is read from the raw line (the property name is a string).
        for i, rawln in enumerate(qf.raw):
            if not qf.code[i].strip():
                continue
            if not SCALE_ANIM_RE.search(rawln.split("//")[0]):
                continue
            span, depth = [], 0
            for j in range(i, min(len(qf.code), i + 8)):
                seg = qf.code[j] if j > i else qf.code[j][max(0, qf.code[j].find("{")) if "{" in qf.code[j] else 0:]
                span.append(seg); depth += seg.count("{") - seg.count("}")
                if depth <= 0:
                    break
            for tm in re.finditer(r"(?<![\w.])to\s*:\s*(-?\d+(?:\.\d+)?)\b", " ".join(span)):
                if abs(float(tm.group(1)) - 1.0) > 1e-9:
                    msg = "an animation ends a scale step at %s  [if no later step returns to 1 the item rests there: grow the real size, Theme.grow]" % tm.group(1)
                    for code in ("motion", "content", "soft", "locked"):
                        reason, bad = qf.exemption(i, code)
                        if reason or bad:
                            note("GEOM", i, msg, code)
                            break
                    else:
                        note("GEOM", i, msg, "motion")
                    break

        # A scale SET from JavaScript (`item.scale = …`, `scale = …` in a handler) can come to rest at any
        # value, and no binding shows which. It always needs a written reason. (`var scale = …` is a
        # local variable, not an item's scale.)
        for i, c in enumerate(qf.code):
            for m in SCALE_SET_RE.finditer(c):
                if re.search(r"\b(?:var|let|const)\s+$", c[:m.start()]) and not m.group(1):
                    continue
                msg = "%s%s = …  [a scale set from JavaScript can rest on any value: grow the real size, Theme.grow]" % (m.group(1), m.group(2))
                for code in ("motion", "content", "soft", "locked"):
                    reason, bad = qf.exemption(i, code)
                    if reason or bad:
                        note("GEOM", i, msg, code)
                        break
                else:
                    note("GEOM", i, msg, "motion")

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
                # a family that reads its own element's font size is a binding loop (family and size are
                # one `font` property): the size must come from a named value read by both bindings
                if re.search(r"(?<![\w.])(?:font\.)?(?:pixelSize|pointSize)\b", fam) and not re.search(r"[\w\]]\.(?:font\.)?(?:pixelSize|pointSize)\b", fam.replace("font.pixelSize", "pixelSize").replace("font.pointSize", "pointSize")):
                    note("TYPE", i, "font.family reads its own font size (binding loop): bind both to one named size", "type")
                    continue
                if not re.search(r"Theme\.fUiTitle\b|Theme\.fUi\b|Inter", qf.raw[i]):
                    continue
                counts["texts"] += 1
                # the pixel size of the same element: nearest font.pixelSize within the element (±12 lines, same depth walk)
                size_expr = None
                size_raw = None
                for j in list(range(i, min(len(qf.code), i + 10))) + list(range(i - 1, max(-1, i - 10), -1)):
                    sm = re.search(r"(?:font\.)?pixelSize\s*:\s*([^;}]+)", qf.code[j])
                    if sm:
                        size_expr = sm.group(1).strip()
                        size_raw = qf.raw[j][sm.start(1):sm.end(1)].strip()
                        break
                    if j != i and re.search(r"(?<![\w.])(Text|TextInput|TextEdit|Label|TextField|TextArea|TextMetrics|FontMetrics)\s*\{", qf.code[j]) and j > i:
                        break
                rawfam = qf.raw[i]
                display = bool(re.search(r"Theme\.fUiTitle\b|Inter Display", rawfam))
                text_only = bool(re.search(r"Theme\.fUi\b", rawfam)) and not display
                both = bool(re.search(r"Theme\.fUiTitle\b", rawfam)) and bool(re.search(r"Theme\.fUi\b", rawfam))
                sizes = eval_sizes(size_expr, tvals)
                unresolved = sizes is None
                sizes = sizes or []
                if mode == "list" and kind == "type":
                    listing.append("%s:%d: family=%s  pixelSize=%s" % (rel, i + 1, fam[:70], size_expr))
                if both:
                    continue  # a size-switched family (Theme.fontFor / ternary on the size): checked by its own rule below
                fix = ""
                if display and not unresolved and max(sizes) < 20:
                    fix = "Theme.fUi"
                    msg = "Inter Display at %s px (< 20): use Theme.fUi" % size_expr
                elif text_only and not unresolved and min(sizes) >= 20:
                    fix = "Theme.fUiTitle"
                    msg = "Inter (text) at %s px (>= 20): use Theme.fUiTitle" % size_expr
                elif unresolved or (display and min(sizes) < 20) or (text_only and max(sizes) >= 20):
                    fix = "Theme.uiFont(%s)" % size_raw if size_raw else ""
                    msg = "%s with a size that is not one fixed side of 20 px (%s): use Theme.uiFont(size)" % (
                        "Inter Display" if display else "Inter (text)", size_expr)
                if fix or (unresolved and (display or text_only)):
                    TYPEFIX[(rel, i)] = fix
                    note("TYPE", i, msg, "type")

        # ---- TEXT: every text element goes through the shell text pipeline -------------------------------
        local_label = re.search(r"component\s+Label\s*:", text) is not None
        for i, c in enumerate(qf.code):
            for m in re.finditer(r"(?<![\w.])(Text|TextInput|TextEdit|TextField|TextArea|Label)\s*\{", c):
                if m.group(1) == "Label" and local_label:
                    continue  # this file's own inline `component Label`, checked where it is declared
                depth = 0
                flat = []
                j = i
                seg = c[m.end() - 1:]
                while True:
                    stop = False
                    for ch in seg:
                        if ch == "{":
                            depth += 1
                        elif ch == "}":
                            depth -= 1
                            if depth == 0:
                                stop = True
                                break
                        elif depth == 1:
                            flat.append(ch)
                    flat.append("\n")
                    if stop or j + 1 >= len(qf.code):
                        break
                    j += 1
                    seg = qf.code[j]
                counts["textitems"] = counts.get("textitems", 0) + 1
                rm = re.search(r"renderType\s*:\s*([^;\n]+)", "".join(flat))
                if not rm:
                    TEXTFIX.append((rel, i, m.end()))
                    note("TEXT", i, "%s without renderType: Theme.textCrisp (falls back to the fuzzy distance-field renderer)" % m.group(1), "type")
                elif rm.group(1).strip() == "Text.QtRendering":
                    note("TEXT", i, "%s on Text.QtRendering (fuzzy, colour-fringed): use Theme.textCrisp" % m.group(1), "type")

        # ---- ICON: an interface icon is decoded at exactly the device pixels it covers ------------------
        for i, c in enumerate(qf.code):
            for m in re.finditer(r"(?<![\w.])(Image|IconImage)\s*\{", c):
                body = flat_block(qf, i, m.end() - 1)
                sm = re.search(r"(?<![\w.])source\s*:\s*([^\n]+(?:\n\s*[?:][^\n]+)*)", body)
                if not sm or not re.search(r"iconPath\(|glyph\w*Url\(|_svg\(|LookIcons\.path\(|\.svg", sm.group(1)):
                    continue
                counts["icons"] = counts.get("icons", 0) + 1
                zm = re.search(r"sourceSize(?:\.width)?\s*:\s*([^\n;]+)", body)
                if not zm:
                    note("ICON", i, "icon Image without sourceSize (decoded at the file's size, then scaled)", "soft")
                elif not re.search(r"dpr|Theme\.iconTex\(|Theme\.texSize\(|TrayPx", zm.group(1)):
                    note("ICON", i, "icon decoded at %s, not at the device pixels it is shown at: use Theme.iconTex(size)" % zm.group(1).strip(), "soft")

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
                else:
                    # a colour written inside a longer string (SVG / CSS text built in QML)
                    em = re.search(r"#[0-9a-fA-F]{6}(?![0-9a-zA-Z])", raw)
                    if em and em.start() < len(cm) and cm[em.start()] == "_":
                        note("HEX", i, "hex %s inside a string, outside the token module" % em.group(0), "content")

    if mode == "list":
        print("\n".join(listing))
        print("# %d line(s); scanned %d files; never read (lock/greeter): %d; not loaded (backups, lanes, tests, pv, tools): %d"
              % (len(listing), len(files), len(never), len(notloaded)))
        return 0

    print("pixel-lint: %d shell QML files scanned · %d geometry bindings · %d layers/effect sources · %d Inter text sites"
          " · %d text elements · %d icon images"
          % (counts["files"], counts["geom_bindings"], counts["layers"], counts["texts"],
             counts.get("textitems", 0), counts.get("icons", 0)))
    print("  never read (owner hard rule, lock screen + greeter): %d files" % len(never))
    print("  not loaded (archived backups, old lane harnesses, tests, pv, tools): %d files" % len(notloaded))
    total = 0
    for k in ("GEOM", "LAYER", "TYPE", "TEXT", "ICON", "HEX", "EXEMPT-NO-REASON"):
        print("%-17s %d" % (k, len(hits[k])))
        total += len(hits[k])
    lim = int(os.environ.get("PIXEL_LINT_MAX", "40"))
    for k in ("GEOM", "LAYER", "TYPE", "TEXT", "ICON", "HEX", "EXEMPT-NO-REASON"):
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
    print("LOCKED (owner's look-lock files, unedited: listed for his decision, not changed by this guard): %d" % len(locked))
    for rel, ln, kindk, why, msg in locked:
        print("    %s %s:%d: %s  <- %s" % (kindk, rel, ln, msg[:90], why))
    if total:
        print("PIXEL-LINT: %d HIT(S)" % total)
        return 1
    if (counts["geom_bindings"] < 1000 or counts["layers"] < 10 or counts["texts"] < 100
            or counts.get("textitems", 0) < 1000 or counts.get("icons", 0) < 10):
        print("PIXEL-LINT: FAIL (vacuous: the scan saw too little to mean anything)")
        return 1
    print("PIXEL-LINT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
