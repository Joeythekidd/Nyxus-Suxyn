#!/usr/bin/env python3
# gate_menu_confirm.py <tree> [--list]  -- the static half of tools/gate-menu-confirm.sh (popups-safety).
#
# WHAT IT CHECKS (every .qml / .js under <tree>, every subfolder, no file excluded except the test
# fixtures in pv/ and this tools/ folder; comments are stripped before anything is read, strings and
# regex literals are respected; entries are parsed as JS object literals, so spacing, quoting and
# line breaks do not matter):
#   E1  `danger:` / `confirm:` on a menu entry must be the literal true or false (no string, number,
#       variable, expression); `why:` must be a string literal from MenuModel.SKIP_WHY.
#   E2  `confirm: false` on a danger entry must carry a `why` AND sit on the reviewed allowlist
#       (tools/menu-confirm-allow.txt: SKIP|file|label|why). `why` without `confirm: false` is an error.
#   E3  every entry whose label or action is destructive-looking (word lists below: the GATE uses words
#       to FIND candidates for review; the runtime confirm never reads a word) must ASK: danger: true
#       (with no allowed skip) or confirm: true - or be on the allowlist as reviewed not dangerous by
#       the rule (SAFE|file|label|reason). Entries built in a .js file count the same.
#   E4  a row's trail ({ ..., trail: { action } }) whose action is destructive-looking must ask the
#       same way, or be allowlisted (TRAIL|file|tip|reason).
#   L1  flags must sit ON the entry literal: no `x.danger =`, `x.confirm =`, `x.why =`, no computed
#       ["danger"] / ["dan" + "ger"] keys, no Object.assign/spread that could add them later.
#   G*  the guards exist where they must (named function bodies; see GUARDS below): MenuCard asks
#       through needsConfirm + confirmStep (rows AND trails) and drops auto-repeat; ContextMenu hands
#       it event.isAutoRepeat; PowerMenu arms by identity through the same two functions; the app keys
#       (Clipboard Delete, ReminderFace x/Delete, Sticky clear/line x) go through confirmStep.
#   S*  destructive SINKS outside a menu entry are reached only from their guarded function.
# The behaviour half (MenuModel.js truth table and confirmStep timing, run in Qt's own test runner,
# offscreen) is tools/tst_menu_model.qml; gate-menu-confirm.sh runs both.
import os, re, sys

TREE = sys.argv[1] if len(sys.argv) > 1 else '.'
LIST = '--list' in sys.argv
SKIP_WHY = {'recoverable', 'reference', 'closes-window', 'asks-itself'}
LABEL_RE = re.compile(r'\b(delete|erase|forget|uninstall|format|reset|clear|empty|wipe|purge|remove|discard|destroy|'
                      r'shut\s*down|power\s*off|restart|reboot|log\s*out|sign\s*out|logout|kill|terminate|end\s+task|'
                      r'force\s+quit|unpair|revoke|trash|supprimer|löschen|borrar|删除)', re.I)
ACTION_RE = re.compile(r'("rm"|\'rm\'|\brm\s+-|\bunlink\b|"delete"|\'delete\'|\bdelete\b\s*["\]]|\bwipe\b|\bforget\w*\(|'
                       r'wifiForget|poweroff|\breboot\b|"exit"|terminate-session|kill-session|\bpkill\b|\bkillall\b|'
                       r'"kill"|\breset\w*\s*\(|\bclear\w*\s*\(|\bremove\w*\s*\(|\buninstall\b|\bpurge\b|\btruncate\b|'
                       r'clearValues|emptyTrash|cliphist|trash\w*\s*\(|"trash"|delPerm|\bwipe\w*\s*\()', re.I)
ERR = []
def err(code, where, msg):
    ERR.append(f'{code} {where}: {msg}')

# ── text helpers ───────────────────────────────────────────────────────────────
def strip_comments(s):
    """Blank out // and /* */ comments (keep newlines and string/regex contents)."""
    out = []; i = 0; n = len(s); last = ''
    while i < n:
        c = s[i]
        if c in '"\'`':
            q = c; j = i + 1
            while j < n and s[j] != q:
                if s[j] == '\\': j += 1
                elif s[j] == '\n' and q != '`': break
                j += 1
            out.append(s[i:j + 1]); i = j + 1; last = 'x'; continue
        if c == '/' and i + 1 < n and s[i + 1] == '/':
            j = s.find('\n', i); j = n if j < 0 else j
            out.append(' ' * (j - i)); i = j; continue
        if c == '/' and i + 1 < n and s[i + 1] == '*':
            j = s.find('*/', i + 2); j = n if j < 0 else j + 2
            out.append(re.sub(r'[^\n]', ' ', s[i:j])); i = j; continue
        if c == '/' and last in '(,=:[!&|?{};+-*%<>~^' :
            j = i + 1; cls = False
            while j < n and s[j] != '\n':
                if s[j] == '\\': j += 2; continue
                if s[j] == '[': cls = True
                elif s[j] == ']': cls = False
                elif s[j] == '/' and not cls: break
                j += 1
            if j < n and s[j] == '/':
                out.append(s[i:j + 1]); i = j + 1; last = 'x'; continue
        out.append(c)
        if not c.isspace(): last = c
        i += 1
    return ''.join(out)

def code_mask(s):
    """Same length as s; string/regex contents replaced by '_' so brackets inside them are ignored."""
    m = list(s); i = 0; n = len(s)
    while i < n:
        c = s[i]
        if c in '"\'`':
            q = c; j = i + 1
            while j < n and s[j] != q:
                if s[j] == '\\': m[j] = '_'; j += 1; m[j] = '_' if j < n else None
                elif s[j] == '\n' and q != '`': break
                else: m[j] = '_'
                j += 1
            i = j + 1; continue
        i += 1
    return ''.join(x if x is not None else '_' for x in m)

def match_close(mask, i):
    """Index of the bracket closing the one at i (mask: brackets in strings already hidden)."""
    pairs = {'{': '}', '(': ')', '[': ']'}
    stack = [mask[i]]; j = i + 1
    while j < len(mask) and stack:
        c = mask[j]
        if c in pairs: stack.append(c)
        elif c in ')}]':
            if pairs.get(stack[-1]) == c: stack.pop()
            else: stack.pop()
        j += 1
    return j - 1

def top_split(text, mask):
    """Split the inside of a {...} at top-level commas -> list of (start, end) offsets."""
    parts = []; depth = 0; st = 0
    for k, c in enumerate(mask):
        if c in '{([': depth += 1
        elif c in '})]': depth -= 1
        elif c == ',' and depth == 0:
            parts.append((st, k)); st = k + 1
    parts.append((st, len(mask)))
    return parts

KEY_RE = re.compile(r'\s*(["\']?)([A-Za-z_$][\w$]*)\1\s*:(?!:)\s*', re.S)
def parse_obj(s, mask, a, b):
    """Top-level key -> (value_text, value_start) of the object literal s[a..b] ({ at a, } at b)."""
    inner, imask = s[a + 1:b], mask[a + 1:b]
    keys = {}
    for st, en in top_split(inner, imask):
        seg = inner[st:en]
        m = KEY_RE.match(seg)
        if not m: continue
        if re.match(r'\s*(case|default)\b', seg): continue
        keys[m.group(2)] = (seg[m.end():].strip(), a + 1 + st + m.end())
    return keys

def strings_in(v):
    return re.findall(r'"((?:[^"\\]|\\.)*)"|\'((?:[^\'\\]|\\.)*)\'', v)

def label_texts(v):
    return [x or y for x, y in strings_in(v)]

def line_of(s, i):
    return s.count('\n', 0, i) + 1

# ── the allowlist ───────────────────────────────────────────────────────────────
ALLOW = {'SKIP': set(), 'SAFE': set(), 'TRAIL': set()}
USED = set()
allow_path = os.path.join(TREE, 'tools', 'menu-confirm-allow.txt')
if not os.path.exists(allow_path):
    err('A0', 'tools/menu-confirm-allow.txt', 'missing')
else:
    for n, raw in enumerate(open(allow_path, encoding='utf-8'), 1):
        raw = raw.rstrip('\n')
        if not raw.strip() or raw.lstrip().startswith('#'): continue
        f = raw.split('|')
        if len(f) != 4 or f[0] not in ALLOW:
            err('A1', f'menu-confirm-allow.txt:{n}', 'not KIND|file|label|reason: ' + raw); continue
        if f[0] == 'SKIP' and f[3] not in SKIP_WHY:
            err('A2', f'menu-confirm-allow.txt:{n}', f'SKIP reason "{f[3]}" is not one of {sorted(SKIP_WHY)}')
        ALLOW[f[0]].add((f[1], f[2], f[3]))

def allowed(kind, rel, labels, why=None):
    for (af, al, ar) in ALLOW[kind]:
        if af == rel and al in labels and (why is None or ar == why):
            USED.add((kind, af, al, ar)); return True
    return False

# ── scan ───────────────────────────────────────────────────────────────────────
ENTRY_KEYS = {'action', 'cmd', 'items', 'submenu', 'trail'}
LISTING = []
files = []
for dp, dn, fn in os.walk(TREE):
    rel_dp = os.path.relpath(dp, TREE)
    parts = rel_dp.split(os.sep)
    # pv/ = harness test fixtures, tools/ = this gate; dot-folders are backups the shell never loads
    if parts[0] in ('pv', 'tools') or any(p.startswith('.') and p != '.' for p in parts):
        dn[:] = []; continue
    for f in fn:
        if f.endswith('.qml') or f.endswith('.js'):
            files.append(os.path.join(dp, f))
FILES = {}
for p in sorted(files):
    rel = os.path.relpath(p, TREE)
    raw = open(p, encoding='utf-8', errors='replace').read()
    s = strip_comments(raw); mask = code_mask(s)
    FILES[rel] = (s, mask)
    # L1: flags set off the literal
    for m in re.finditer(r'\.(danger|confirm|why)\s*=(?!=)', mask):
        err('L1', f'{rel}:{line_of(s, m.start())}', f'"{s[m.start():m.end()]}" sets a confirm flag off the entry literal')
    for m in re.finditer(r'\[\s*["\'](danger|confirm|why)["\']\s*\]', s):
        err('L1', f'{rel}:{line_of(s, m.start())}', 'computed ["%s"] key: put the flag on the literal' % m.group(1))
    # a computed key folded from string literals only ("dan" + "ger") that names a flag
    for m in re.finditer(r'\[((?:\s*(?:"[^"\n]*"|\'[^\'\n]*\')\s*\+)+\s*(?:"[^"\n]*"|\'[^\'\n]*\')\s*)\]', s):
        folded = ''.join(x or y for x, y in strings_in(m.group(1)))
        if folded in ('danger', 'confirm', 'why'):
            err('L1', f'{rel}:{line_of(s, m.start())}', f'computed key {m.group(0).strip()} = "{folded}": put the flag on the literal')
    for m in re.finditer(r'\{\s*\.\.\.', mask):
        err('L1', f'{rel}:{line_of(s, m.start())}', 'object spread: entries must be plain literals')
    # entries
    for m in re.finditer(r'\{', mask):
        a = m.start(); b = match_close(mask, a)
        if b <= a: continue
        keys = parse_obj(s, mask, a, b)
        if 'label' not in keys or not (ENTRY_KEYS & set(keys)):
            continue
        # Object.assign(<this literal>, ...) can add flags after the fact
        pre = mask[max(0, a - 40):a]
        if re.search(r'Object\.assign\s*\(\s*$', pre):
            err('L1', f'{rel}:{line_of(s, a)}', 'Object.assign over a menu entry: flags must sit on the literal')
        where = f'{rel}:{line_of(s, a)}'
        lab_v = keys['label'][0]; labels = label_texts(lab_v) or [lab_v]
        act_v = ' '.join(keys[k][0] for k in ('action', 'cmd') if k in keys)
        dv = keys.get('danger', (None,))[0]; cv = keys.get('confirm', (None,))[0]; wv = keys.get('why', (None,))[0]
        for name, v in (('danger', dv), ('confirm', cv)):
            if v is not None and v not in ('true', 'false'):
                err('E1', where, f'{name}: {v[:40]} is not the literal true/false ("{labels[0]}")')
        why = None
        if wv is not None:
            w = label_texts(wv)
            if len(w) != 1 or not re.fullmatch(r'\s*["\'][^"\']*["\']\s*', wv) or w[0] not in SKIP_WHY:
                err('E1', where, f'why: {wv[:40]} is not one of {sorted(SKIP_WHY)} ("{labels[0]}")')
            else:
                why = w[0]
            if cv != 'false':
                err('E2', where, f'why without confirm: false ("{labels[0]}")')
        danger = dv == 'true'; conf_t = cv == 'true'; conf_f = cv == 'false'
        if conf_f and danger:
            if why is None:
                err('E2', where, f'confirm: false without a why ("{labels[0]}")')
            elif not allowed('SKIP', rel, labels, why):
                err('E2', where, f'confirm: false / why "{why}" is not on the allowlist ("{labels[0]}")')
        asks = (danger and not (conf_f and why is not None)) or conf_t
        destructive = bool(LABEL_RE.search(' '.join(labels))) or bool(ACTION_RE.search(act_v))
        LISTING.append((where, labels[0], dv, cv, why, destructive, asks))
        if destructive and not asks and not (conf_f and danger and why):
            if not allowed('SAFE', rel, labels):
                err('E3', where, f'destructive-looking row does not ask and is not allowlisted SAFE: "{labels[0]}" '
                                 f'(danger={dv}, confirm={cv}) action: {re.sub(chr(10)+"|\\s+", " ", act_v)[:90]}')
        if 'trail' in keys:
            tv, ts = keys['trail']
            ta = mask.find('{', ts)
            if ta >= 0 and ta < b:
                tb = match_close(mask, ta); tk = parse_obj(s, mask, ta, tb)
                tdv = tk.get('danger', (None,))[0]; tcv = tk.get('confirm', (None,))[0]
                for name, v in (('danger', tdv), ('confirm', tcv)):
                    if v is not None and v not in ('true', 'false'):
                        err('E1', where, f'trail {name}: {v[:40]} is not the literal true/false')
                tasks_ = (tdv == 'true' and tcv != 'false') or tcv == 'true'
                tact = ' '.join(tk[k][0] for k in ('action', 'cmd') if k in tk)
                ttips = label_texts(tk.get('tip', ('',))[0]) or ['']
                if (ACTION_RE.search(tact) or LABEL_RE.search(' '.join(ttips))) and not tasks_:
                    if not allowed('TRAIL', rel, ttips):
                        err('E4', where, f'destructive-looking trail does not ask and is not allowlisted TRAIL: tip "{ttips[0]}" action: {re.sub(r"\s+", " ", tact)[:80]}')

# ── guards: named function bodies must contain / must not contain ───────────────
def func_body(rel, name):
    if rel not in FILES: return None
    s, mask = FILES[rel]
    m = re.search(r'\bfunction\s+' + re.escape(name) + r'\s*\(', mask)
    if not m: return None
    a = mask.find('{', m.end())
    if a < 0: return None
    return s[a:match_close(mask, a) + 1]

GUARDS = [
    # file, function (None = whole file), must match (all), must NOT match
    ('MenuCard.qml', 'activateRow', [r'if\s*\(\s*M\.needsConfirm\(\s*e\s*\)\s*&&\s*!\s*card\.confirmPress\(\s*i\s*,\s*false\s*\)\s*\)\s*return\s*;'],
                                   [r'card\.picked\([^)]*\)[\s\S]*M\.needsConfirm']),
    ('MenuCard.qml', 'runTrail', [r'if\s*\(\s*M\.needsConfirm\(\s*e\.trail\s*\)\s*&&\s*!\s*card\.confirmPress\(\s*i\s*,\s*true\s*\)\s*\)\s*return\s+true\s*;'],
                                 [r'card\.trailPicked\([^)]*\)[\s\S]*M\.needsConfirm']),
    ('MenuCard.qml', 'clickRow', [r'card\.runTrail\('], [r'trailPicked']),
    ('MenuCard.qml', 'confirmPress', [r'M\.confirmStep\(', r'M\.dblMs\(\s*Qt\.styleHints\s*\)', r'verdict\s*===\s*"act"'], []),
    ('MenuCard.qml', 'handleKey', [r'autoRepeat\s*===\s*true\s*&&\s*\(key\s*===\s*Qt\.Key_Return\s*\|\|\s*key\s*===\s*Qt\.Key_Enter\s*\|\|\s*key\s*===\s*Qt\.Key_Space\s*\|\|\s*key\s*===\s*Qt\.Key_Delete\)\s*\)\s*return\s+true',
                                   r'card\.sub\.handleKey\(\s*key\s*,\s*text\s*,\s*modifiers\s*,\s*autoRepeat\s*\)'], []),
    ('MenuCard.qml', None, [r'readonly property bool danger:\s*!row\.sep\s*&&\s*M\.isDanger\(row\.e\)'], []),
    ('ContextMenu.qml', None, [r'card\.handleKey\(\s*event\.key\s*,\s*event\.text\s*,\s*event\.modifiers\s*,\s*event\.isAutoRepeat\s*\)'], []),
    # the IPC `key` door drives a key ONLY through handleKey (which runs needsConfirm); it must never pick,
    # invoke, activate or run a row's action directly (a no-question bypass - verifier V09). This is a static
    # guard because ContextMenu is a layer-shell PanelWindow and does not instantiate in the offscreen fence.
    ('ContextMenu.qml', 'key', [r'card\.handleKey\('],
                               [r'card\.picked\(', r'card\.invoke\(', r'root\.invoke\(', r'card\.activateRow\(',
                                r'card\.runTrail\(', r'card\.trailPicked\(', r'entry\.action\(', r'\.action\s*\(\s*\)']),
    ('PowerMenu.qml', 'run', [r'if\s*\(\s*MenuModel\.needsConfirm\(\s*a\s*\)\s*\)\s*\{', r'MenuModel\.confirmStep\(\s*root\.pendingId\s*,\s*root\.pendingAt\s*,\s*a\.id\s*,',
                             r'MenuModel\.dblMs\(\s*Qt\.styleHints\s*\)', r'if\s*\(\s*r\.verdict\s*!==\s*"act"\s*\)', r'root\.pendingId\s*=\s*r\.key'],
                             [r'\bpending\s*!==\s*i\b', r'actions\[\s*i\s*\]']),
    ('PowerMenu.qml', 'keyRun', [r'if\s*\(\s*event\.isAutoRepeat\s*\)\s*return'], []),
    ('PowerMenu.qml', None, [r'Keys\.onReturnPressed:\s*function\s*\(\s*event\s*\)\s*\{\s*root\.keyRun\(\s*event\s*\)',
                             r'Keys\.onEnterPressed:\s*function\s*\(\s*event\s*\)\s*\{\s*root\.keyRun\(\s*event\s*\)',
                             r'Keys\.onSpacePressed:\s*function\s*\(\s*event\s*\)\s*\{\s*root\.keyRun\(\s*event\s*\)',
                             r'onKbIdChanged:\s*if\s*\(\s*root\.pendingId\s*!==\s*""\s*&&\s*root\.pendingId\s*!==\s*root\.kbId\s*\)\s*root\.disarm\(\)',
                             r'interval:\s*MenuModel\.confirmMs\(\)',
                             # the pointer leaving the armed tile disarms it (onHoveredChanged else-if) - verifier V08.
                             # Offscreen the fence cannot hover a tile, so this wiring is guarded structurally.
                             r'onHoveredChanged:\s*\{[\s\S]{0,200}?if\s*\(\s*hovered\s*\)[\s\S]{0,120}?root\.kbId\s*=\s*act\.aid;[\s\S]{0,120}?else\s+if\s*\(\s*act\.armed\s*\)[\s\S]{0,80}?root\.disarm\(\)'],
                            [r'property int pending\b', r'property int kb\b', r'parent:\s*deck\b']),
    ('Clipboard.qml', 'onListKey', [r'win\.deleteKey\(\s*e\s*,\s*autoRepeat\s*===\s*true\s*\)'], [r'run\(\s*\[\s*"delete"']),
    ('Clipboard.qml', 'deleteKey', [r'if\s*\(\s*autoRepeat\s*\)\s*return', r'MenuModel\.confirmStep\(', r'MenuModel\.dblMs\(\s*Qt\.styleHints\s*\)', r'if\s*\(\s*r\.verdict\s*!==\s*"act"\s*\)'], []),
    ('Clipboard.qml', None, [r'win\.onListKey\(\s*ev\.key\s*,\s*ev\.isAutoRepeat\s*\)'], []),
    ('ReminderFace.qml', 'removePress', [r'if\s*\(\s*autoRepeat\s*\|\|', r'MenuModel\.confirmStep\(', r'MenuModel\.dblMs\(\s*Qt\.styleHints\s*\)', r'if\s*\(\s*r\.verdict\s*!==\s*"act"\s*\)'], []),
    ('ReminderFace.qml', None, [r'face\.removePress\(\s*e\.isAutoRepeat\s*,\s*true\s*\)'], []),
    ('WidgetColumn.qml', 'stickyPress', [r'MenuModel\.confirmStep\(', r'MenuModel\.dblMs\(\s*Qt\.styleHints\s*\)', r'verdict\s*!==\s*"act"'], []),
]
for rel, fn, must, mustnot in GUARDS:
    body = func_body(rel, fn) if fn else (FILES.get(rel, (None,))[0])
    where = f'{rel}' + (f' function {fn}' if fn else '')
    if body is None:
        err('G0', where, 'not found (the guard lives here)'); continue
    for r in must:
        if not re.search(r, body): err('G1', where, 'guard missing: /' + r[:70] + '/')
    for r in mustnot:
        if re.search(r, body): err('G2', where, 'forbidden pattern present: /' + r[:70] + '/')

# ── sinks: a destructive call outside a menu entry is allowed only inside its guarded function ──
SINKS = [
    # file, sink regex, allowed enclosing function names, allowed wrapper calls
    ('Clipboard.qml', r'run\(\s*\[\s*"delete"', {'deleteKey'}, set()),
    ('Clipboard.qml', r'run\(\s*\[\s*"wipe"', set(), set()),
    ('ReminderFace.qml', r'face\.removed\(\s*\)', {'removePress'}, set()),
    ('WidgetColumn.qml', r'["\']noteClearDone["\']', set(), {'stickyPress'}),
    ('WidgetColumn.qml', r'["\']noteRemove["\']', set(), {'stickyPress'}),
    ('WidgetColumn.qml', r'["\']resetOrder["\']', set(), set()),
    ('PowerMenu.qml', r'Quickshell\.execDetached\(', {'run'}, set()),
    ('MenuCard.qml', r'card\.trailPicked\(', {'runTrail', '_makeSub'}, set()),      # _makeSub: a submenu card forwards
    ('MenuCard.qml', r'card\.picked\(', {'activateRow', '_makeSub'}, set()),         # what IT already asked about
]
def enclosing(rel, pos):
    s, mask = FILES[rel]
    fns = []; entries = []
    for m in re.finditer(r'\bfunction\s+([A-Za-z_$][\w$]*)\s*\([^)]*\)\s*\{', mask):
        a = m.end() - 1; b = match_close(mask, a)
        if a < pos < b: fns.append(m.group(1))
    return fns
def in_wrapper(rel, pos, names):
    s, mask = FILES[rel]
    for nm in names:
        for m in re.finditer(r'\b' + re.escape(nm) + r'\s*\(', mask):
            a = m.end() - 1; b = match_close(mask, a)
            if a < pos < b: return True
    return False
def in_danger_setbutton(rel, pos):
    # a SetButton with `danger: true` asks with its own two-tap (SetButton.qml; double-click flaw
    # noted for the SetButton surface): the sink may sit in its onClicked
    s, mask = FILES[rel]
    for m in re.finditer(r'\bSetButton\s*\{', mask):
        a = m.end() - 1; b = match_close(mask, a)
        if a < pos < b and re.search(r'(^|[\n;{])\s*danger:\s*true\b', s[a:b]):
            return True
    return False
def in_asking_entry(rel, pos):
    s, mask = FILES[rel]
    best = None
    for m in re.finditer(r'\{', mask):
        a = m.start()
        if a > pos: break
        b = match_close(mask, a)
        if b < pos: continue
        k = parse_obj(s, mask, a, b)
        if 'label' in k and (ENTRY_KEYS & set(k)):
            best = k
    if not best: return False
    dv = best.get('danger', (None,))[0]; cv = best.get('confirm', (None,))[0]
    return (dv == 'true' and cv != 'false') or cv == 'true'
for rel, rx, fnames, wrappers in SINKS:
    if rel not in FILES: continue
    s, mask = FILES[rel]
    for m in re.finditer(rx, s):
        pos = m.start()
        ok = (bool(set(enclosing(rel, pos)) & fnames) or in_wrapper(rel, pos, wrappers)
              or in_asking_entry(rel, pos) or in_danger_setbutton(rel, pos))
        if not ok:
            err('S1', f'{rel}:{line_of(s, pos)}', f'destructive sink /{rx}/ reached outside its guard ({sorted(fnames | wrappers) or "a danger menu entry"})')

for (kind, ents) in ALLOW.items():
    for (af, al, ar) in ents:
        if (kind, af, al, ar) not in USED:
            err('A3', 'menu-confirm-allow.txt', f'stale entry {kind}|{af}|{al}|{ar} (no such row: remove it or fix it)')

if LIST:
    for w, l, d, c, y, de, a in LISTING:
        if de or d or c:
            print(f'{w}\t{l}\tdanger={d}\tconfirm={c}\twhy={y}\tdestructive={de}\tasks={a}')
for e in ERR: print('FAIL ' + e)
print(f'gate_menu_confirm: {len(LISTING)} menu entries in {len(FILES)} files, {len(ERR)} fault(s)')
sys.exit(1 if ERR else 0)
