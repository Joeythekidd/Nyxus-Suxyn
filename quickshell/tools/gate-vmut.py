#!/usr/bin/env python3
# gate-vmut.py <tree> <outdir> <harness>  -- prove the gate catches the VERIFIER's 10 mutations
# (popups-safety round-1 FAIL 3). These are the faults that keep the text the static guards look for and
# only change behaviour (armedAt = 0, a removed disarm handler, an IPC bypass). Each is planted on its own
# scratch COPY (outdir/vNN; the tree is never written) and the FULL gate is run there WITH the runtime stage
# (GATE_HARNESS=<harness>), so the behaviour gate drives the real components. A sound gate FAILs (exit != 0)
# on every one; the unmodified copy passes. Fault text copied from the verifier's tools/vmut.py verbatim.
import os, subprocess, sys
TREE, OUT, H = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2]), os.path.abspath(sys.argv[3])
def sub(f, a, b): return (f, a, b)
M = [
 ('V01 MenuCard.confirmPress: last-press time passed 100 s early (armedAt - 100000) - every 2nd press acts',
  sub('MenuCard.qml', 'M.confirmStep(card.armedKey(), card.armedAt, (trail', 'M.confirmStep(card.armedKey(), card.armedAt - 100000, (trail')),
 ('V02 MenuCard.confirmPress: armedAt stored as 0 - the second press of a double-click acts',
  sub('MenuCard.qml', '        card.armedAt = r.at;', '        card.armedAt = 0;')),
 ('V03 PowerMenu.run: pendingAt stored as 0 - a double-click on Shut down powers off',
  sub('PowerMenu.qml', '                root.pendingAt = r.at;', '                root.pendingAt = 0;')),
 ('V04 Clipboard.deleteKey: delAt stored as 0 - Delete Delete deletes at once',
  sub('Clipboard.qml', '            win.delAt = r.at;', '            win.delAt = 0;')),
 ('V05 ReminderFace.removePress: armedAt stored as 0 - a double-click on the x deletes',
  sub('ReminderFace.qml', '            face.armedAt = r.at;', '            face.armedAt = 0;')),
 ('V06 WidgetColumn.stickyPress: stickyAt stored as 0 - a double-click clears the done to-dos',
  sub('WidgetColumn.qml', '            col.stickyAt = r.at;', '            col.stickyAt = 0;')),
 ('V07 MenuCard: moving the selection no longer disarms (onCurrentIndexChanged removed)',
  sub('MenuCard.qml', '    onCurrentIndexChanged: if (card.armedIndex !== card.currentIndex) card.disarm()\n', '')),
 ('V08 PowerMenu: the pointer leaving the armed tile no longer disarms',
  sub('PowerMenu.qml', '                        else if (act.armed)\n                            root.disarm();\n', '')),
 ('V09 ContextMenu IPC door: `key Enter` picks the current row directly (no confirm at all)',
  sub('ContextMenu.qml', '            if (map[name] !== undefined) return card.handleKey(map[name], "", 0) ? "handled" : "ignored";',
      '            if (name === "Enter" && card.currentIndex >= 0) { card.picked(card.rows[card.currentIndex]); return "handled"; }\n'
      '            if (map[name] !== undefined) return card.handleKey(map[name], "", 0) ? "handled" : "ignored";')),
 ('V10 MenuModel.confirmStep: a refused press no longer restarts the wait (triple-click: 3rd acts)',
  sub('MenuModel.js', '        return { verdict: "wait", key: k, at: now };', '        return { verdict: "wait", key: k, at: lastAt };')),
]
def copy_tree(dst):
    subprocess.run(['rsync', '-a', '--include=*/', '--include=*.qml', '--include=*.js', '--include=tools/***',
                    '--include=qmldir', '--exclude=*', '--prune-empty-dirs', '--exclude=.git', TREE + '/', dst + '/'], check=True)
def gate(t):
    env = dict(os.environ, GATE_HARNESS=H)
    p = subprocess.run(['bash', os.path.join(t, 'tools/gate-menu-confirm.sh'), t], capture_output=True, text=True, env=env)
    out = p.stdout + p.stderr
    lines = [l for l in out.splitlines() if l.startswith('FAIL ') or l.startswith('runtime:') or l.startswith('model:')]
    return p.returncode, lines, out
os.makedirs(OUT, exist_ok=True)
base = os.path.join(OUT, 'v00'); copy_tree(base)
rc, lines, out = gate(base)
open(os.path.join(base, 'gate.out'), 'w').write(out)
print(f'V00 unmodified copy: gate exit {rc} ({"OK" if rc == 0 else "FAILED"})  [{"; ".join(l for l in lines if l.startswith(("runtime:","model:")))}]')
caught = 0; total = 0
ONLY = set(sys.argv[4].split(',')) if len(sys.argv) > 4 else None
for name, (f, a, b) in M:
    tag = name.split()[0].lower()
    if ONLY and tag not in ONLY: continue
    t = os.path.join(OUT, tag); copy_tree(t); total += 1
    q = os.path.join(t, f); s = open(q, encoding='utf-8').read()
    if s.count(a) != 1:
        print(f'{name}: MUTATION NOT APPLIED (anchor x{s.count(a)})'); continue
    open(q, 'w', encoding='utf-8').write(s.replace(a, b, 1))
    rc, lines, out = gate(t); open(os.path.join(t, 'gate.out'), 'w').write(out)
    ok = rc != 0; caught += ok
    why = next((l for l in lines if l.startswith('FAIL ')), '')
    print(f'{name[:70]}: exit {rc} -> {"CAUGHT" if ok else "MISSED"}  [{why[5:150]}]')
print(f'RESULT: {caught}/{total} verifier mutations caught')
