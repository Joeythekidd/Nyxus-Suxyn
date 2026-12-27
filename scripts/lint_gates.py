#!/usr/bin/env python3
"""lint_gates.py — the lint gates behind scripts/check-all.sh (audit M-37).

  qml   Qt 6 qmllint on every QML file of the shell tree (never the lock screen / greeter files).
  sh    shellcheck (-S warning) on every shell script.
  py    pyflakes on every Python file (py_compile stays in check-all step 1).

Existing findings live in a BASELINE (scripts/lint-baseline/<gate>.txt, lines "count<TAB>file<TAB>kind",
no line numbers, so edits elsewhere in a file do not disturb it). A gate FAILS only on a finding that is NEW:
a (file, kind) whose count is above its baseline count, or one not in the baseline at all. qmllint ERRORS
(syntax / duplicate ids) are never baselined: any error fails. Fixing old findings never fails; refresh the
baseline with --update-baseline when you have fixed some, so they cannot come back.

usage: lint_gates.py [ROOT] [--only qml,sh,py] [--changed GITREF] [--update-baseline] [--strict] [--show-new N]
  --changed REF   lint only files that differ from REF (git diff --name-only REF); default: every file
  --strict        a missing tool is a FAIL (default: it is reported as SKIP, loudly)
Tool lookup: $NYX_LINT_BIN (a directory) first, then the PINNED venv made by scripts/lint-bootstrap.sh
(scripts/lint-requirements.txt; found by the same path rule, so no NYX_LINT_BIN is needed), then PATH.
QMLLINT overrides the qmllint path. The tool versions in use are printed.
(/usr/bin/qmllint is Qt 5 on Arch and prints nothing even for syntax errors: it is refused here.)
Exit 0 = no new findings, 1 = new findings (or missing tool with --strict), 2 = usage error.
"""
import argparse, collections, concurrent.futures as cf, hashlib, os, re, shutil, subprocess, sys

PRUNE_DIRS = {'.git', 'archive', '.preview-home', 'REDESIGN', 'node_modules', '__pycache__', 'lanes', 'pv', 'fixtures'}
# owner overlays (per-machine / personal), top level only: not shipped code, so not linted (and so their paths never reach the
# baseline files, which scripts/check-personal scans for machine names)
PRUNE_TOP = {'machines', 'personal'}
# owner-protected: never read by any gate
PROTECTED = re.compile(r'(^|/)(Lock[^/]*\.qml|greeter|[^/]*greeter[^/]*|lock-guard[^/]*|lock-still[^/]*)(/|$)', re.I)
BACKUP = re.compile(r'\.bak|\.orig$|-old\b|-bak-|\.setpage-bak|\.tape-bak')


def walk(root):
    for d, dirs, files in os.walk(root):
        if os.path.normpath(d) == os.path.normpath(root):
            dirs[:] = [x for x in dirs if x not in PRUNE_TOP]
        dirs[:] = sorted(x for x in dirs if x not in PRUNE_DIRS and not x.startswith('.') and not BACKUP.search(x))
        for f in sorted(files):
            p = os.path.relpath(os.path.join(d, f), root)
            if PROTECTED.search(p) or BACKUP.search(f):
                continue
            yield p


def shebang(path):
    try:
        with open(path, 'rb') as fh:
            return fh.readline(80).decode('latin-1')
    except OSError:
        return ''


def discover(root, gate):
    out = []
    for p in walk(root):
        full = os.path.join(root, p)
        if os.path.islink(full) or not os.path.isfile(full):
            continue
        if gate == 'qml':
            if p.startswith('quickshell/') and p.endswith('.qml') and '/tests/' not in p:
                out.append(p)
        elif gate == 'py':
            if p.endswith('.py') and '/tests/fixtures/' not in p:
                out.append(p)
        elif gate == 'sh':
            if p.endswith(('.qml', '.py', '.js', '.png', '.svg', '.webm', '.md', '.txt', '.json')) or os.path.getsize(full) > 400_000:
                continue
            sb = shebang(full)
            if re.match(r'#!.*\b(zsh|fish|python|node|perl|ruby)', sb):
                continue
            if p.endswith('.sh') or re.match(r'#!.*\b(ba)?sh\b', sb):
                out.append(p)
    return out


def run(cmd, cwd):
    r = subprocess.run(cmd, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors='replace')
    return r.stdout


def find_qmllint():
    for c in filter(None, [os.environ.get('QMLLINT'), '/usr/lib/qt6/bin/qmllint', shutil.which('qmllint6'),
                           '/usr/lib64/qt6/bin/qmllint', shutil.which('qmllint-qt6'), shutil.which('qmllint')]):
        if os.path.exists(c):
            v = subprocess.run([c, '--version'], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout
            if re.search(r'qmllint 6\.', v):
                return c
    return None


QML_RE = re.compile(r'^(Warning|Error): (.+?):(\d+):(\d+): (.*) \[([A-Za-z0-9_.-]+)\]$')


def gate_qml(root, files, qmllint):
    qroot = os.path.join(root, 'quickshell')
    imports = ['-I', '/usr/lib/qt6/qml', '-I', '/usr/lib64/qt6/qml', '-I', qroot]
    errors, counts = [], collections.Counter()

    def one(p):
        return p, run([qmllint, '--max-warnings', '-1'] + imports + [os.path.join(root, p)], root)
    with cf.ThreadPoolExecutor(max_workers=4) as ex:
        for p, out in ex.map(one, files):
            for line in out.splitlines():
                m = QML_RE.match(line)
                if not m:
                    continue
                lvl, path, ln, _c, msg, cat = m.groups()
                rel = os.path.relpath(path, root) if os.path.isabs(path) else path
                if lvl == 'Error':
                    errors.append(f'{rel}:{ln}: {msg} [{cat}]')
                else:
                    counts[(rel, cat)] += 1
    return counts, errors


SC_RE = re.compile(r'^(.+?):(\d+):(\d+): (error|warning|note): (.*) \[(SC\d+)\]$')


def gate_sh(root, files):
    counts, errors = collections.Counter(), []

    def one(p):
        return p, run(['shellcheck', '-S', 'warning', '-s', 'bash', '-f', 'gcc', '-e', 'SC1090,SC1091', p], root)
    with cf.ThreadPoolExecutor(max_workers=4) as ex:
        for p, out in ex.map(one, files):
            for line in out.splitlines():
                m = SC_RE.match(line)
                if m:
                    counts[(p, m.group(6))] += 1
                elif re.search(r'(No such file|syntax error|fatal)', line):
                    errors.append(f'{p}: {line}')
    return counts, errors


PF_RE = re.compile(r'^(.+?):(\d+):(?:\d+:?)? (.*)$')


def gate_py(root, files):
    counts, errors = collections.Counter(), []
    py = shutil.which('pyflakes')
    cmd = [py] if py else [sys.executable, '-m', 'pyflakes']

    def one(p):
        return p, run(cmd + [p], root)
    with cf.ThreadPoolExecutor(max_workers=4) as ex:
        for p, out in ex.map(one, files):
            for line in out.splitlines():
                m = PF_RE.match(line)
                if m:
                    msg = re.sub(r'\b(line|at line) \d+', 'line N', m.group(3))
                    counts[(p, msg)] += 1
    return counts, errors


def have_pyflakes():
    if shutil.which('pyflakes'):
        return True
    return subprocess.run([sys.executable, '-m', 'pyflakes', '--version'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0


def read_base(path):
    base = {}
    if os.path.exists(path):
        for line in open(path, encoding='utf-8'):
            line = line.rstrip('\n')
            if line and not line.startswith('#'):
                n, f, k = line.split('\t', 2)
                base[(f, k)] = int(n)
    return base


def write_base(path, counts, gate):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as fh:
        fh.write(f'# lint baseline for gate "{gate}": existing findings tolerated; only NEW ones fail (scripts/lint_gates.py).\n'
                 '# format: count<TAB>file<TAB>kind. Regenerate with: scripts/lint_gates.py --update-baseline --only ' + gate + '\n')
        for (f, k), n in sorted(counts.items()):
            fh.write(f'{n}\t{f}\t{k}\n')


def pinned_venv_bin(here):
    """bin/ of the venv scripts/lint-bootstrap.sh makes for the current pin set, or None (same path rule as the script)."""
    req = os.path.join(here, 'lint-requirements.txt')
    if not os.path.isfile(req):
        return None
    pin = hashlib.sha256(open(req, 'rb').read()).hexdigest()[:12]
    venv = os.environ.get('NYX_LINT_VENV') or os.path.join(
        os.environ.get('XDG_CACHE_HOME') or os.path.join(os.path.expanduser('~'), '.cache'), 'nyxus-lint', pin)
    b = os.path.join(venv, 'bin')
    return b if os.access(os.path.join(b, 'shellcheck'), os.X_OK) and os.access(os.path.join(b, 'pyflakes'), os.X_OK) else None


def tool_version(cmd):
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, timeout=30).stdout
    except (OSError, subprocess.TimeoutExpired):
        return '?'
    m = re.search(r'(\d+\.\d+(?:\.\d+)*)', out)
    return m.group(1) if m else '?'


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('root', nargs='?', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
    ap.add_argument('--only', default='qml,sh,py')
    ap.add_argument('--changed')
    ap.add_argument('--update-baseline', action='store_true')
    ap.add_argument('--strict', action='store_true')
    ap.add_argument('--show-new', type=int, default=25)
    a = ap.parse_args()
    root = os.path.abspath(a.root)
    if a.update_baseline and a.changed:
        print('lint: --update-baseline needs the whole tree (no --changed)', file=sys.stderr); return 2
    pinned = pinned_venv_bin(os.path.dirname(os.path.abspath(__file__)))
    if pinned:
        os.environ['PATH'] = pinned + os.pathsep + os.environ['PATH']
    if os.environ.get('NYX_LINT_BIN'):
        os.environ['PATH'] = os.environ['NYX_LINT_BIN'] + os.pathsep + os.environ['PATH']
    print(f'      lint tools: pinned venv {pinned or "not made (scripts/lint-bootstrap.sh)"}'
          + (f'; NYX_LINT_BIN={os.environ["NYX_LINT_BIN"]} first' if os.environ.get('NYX_LINT_BIN') else ''))
    bdir = os.path.join(root, 'scripts', 'lint-baseline')
    changed = None
    if a.changed:
        changed = set(run(['git', 'diff', '--name-only', a.changed, '--'], root).split())
    fails = 0
    for gate in [g for g in a.only.split(',') if g]:
        tool = {'qml': find_qmllint, 'sh': lambda: shutil.which('shellcheck'), 'py': lambda: True if have_pyflakes() else None}.get(gate)
        if tool is None:
            print(f'lint: unknown gate {gate}', file=sys.stderr); return 2
        t = tool()
        label = {'qml': 'qmllint (Qt 6)', 'sh': 'shellcheck', 'py': 'pyflakes'}[gate]
        if not t:
            msg = f'{label} not installed (run scripts/lint-bootstrap.sh once: pinned per-user venv, no sudo; see docs/BUILDING.md)'
            if a.strict:
                print(f'FAIL  lint[{gate}]: {msg}'); fails += 1
            else:
                print(f'SKIP  lint[{gate}]: {msg}')
            continue
        if gate == 'sh':
            label += ' ' + tool_version([t, '--version'])
        elif gate == 'py':
            label += ' ' + tool_version([shutil.which('pyflakes') or sys.executable] + ([] if shutil.which('pyflakes') else ['-m', 'pyflakes']) + ['--version'])
        files = discover(root, gate)
        if changed is not None:
            files = [f for f in files if f in changed]
        if gate == 'qml':
            counts, errors = gate_qml(root, files, t)
        elif gate == 'sh':
            counts, errors = gate_sh(root, files)
        else:
            counts, errors = gate_py(root, files)
        bpath = os.path.join(bdir, f'{gate}.txt')
        if a.update_baseline:
            write_base(bpath, counts, gate)
            print(f'      lint[{gate}]: baseline rewritten: {sum(counts.values())} findings in {len(counts)} (file, kind) rows, {len(errors)} errors (not baselinable)')
            fails += 1 if errors else 0
            for e in errors[:a.show_new]:
                print('  ERROR ', e)
            continue
        base = read_base(bpath)
        new = [(k, n, base.get(k, 0)) for k, n in sorted(counts.items()) if n > base.get(k, 0)]
        fixed = sum(max(0, base[k] - counts.get(k, 0)) for k in base if (changed is None or k[0] in changed))
        print(f'      lint[{gate}] {label}: {len(files)} files, {sum(counts.values())} findings, baseline {sum(base.values())}, '
              f'{len(new)} NEW row(s), {len(errors)} error(s), {fixed} fixed since baseline')
        for e in errors[:a.show_new]:
            print('  ERROR ', e)
        for (f, k), n, b in new[:a.show_new]:
            print(f'  NEW   {f}  [{k}]  count {n} (baseline {b})')
        if new or errors:
            fails += 1
            print(f'FAIL  lint[{gate}]: {len(new)} new finding row(s), {len(errors)} error(s)')
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())
