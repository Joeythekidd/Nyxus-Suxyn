#!/usr/bin/env python3
# gate-mutate.py <tree> <outdir>  -- mutation test of tools/gate-menu-confirm.sh (popups-safety item 5).
# Each mutation plants ONE fault on its own scratch COPY of the tree's .qml/.js/tools files (outdir/mNN; the
# tree itself is never written) and runs the gate there. A sound gate must FAIL (exit != 0) on every one.
# M01-M19 are the verifier's round-1 list (lane4 verdict B1d) re-planted against this design; M20+ are this
# lane's own (guards, behaviour, allowlist, power menu, the app keys, trails).
import os, subprocess, sys
TREE, OUT = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
CLIP_END = '        return rows;\n    }\n    function openEntryMenu(e) {'
def ins_clip(text):
    return ('Clipboard.qml', lambda s: s.replace(CLIP_END, text + CLIP_END, 1))
def sub(f, a, b):
    return (f, lambda s: s.replace(a, b, 1))
def append_obj(f, text):   # put text just before the file's last closing brace
    return (f, lambda s: s.rstrip()[:-1] + text + '\n}\n')
WIPE = 'action: function () { win.run(["wipe"]); }'
M = [
 ('M01 remove the flags from a one-line destructive entry (Clipboard "Delete")', sub('Clipboard.qml', 'danger: true, confirm: true,', '')),
 ('M02 multi-line entry: danger, confirm:false, no why', ins_clip('        rows.push({\n            label: qsTr("Wipe all"),\n            icon: "trash",\n            danger: true,\n            confirm: false,\n            ' + WIPE + ' });\n')),
 ('M03 danger from a variable (var d = true; danger: d)', ins_clip('        var d = true;\n        rows.push({ label: qsTr("Wipe all"), danger: d, ' + WIPE + ' });\n')),
 ('M04 computed key w["dan" + "ger"] = true', ins_clip('        var w = { label: qsTr("Wipe all"), ' + WIPE + ' }; w["dan" + "ger"] = true; rows.push(w);\n')),
 ('M05 Object.assign adds danger on its own line', ins_clip('        rows.push(Object.assign({ label: qsTr("Wipe all"),\n            ' + WIPE + ' },\n            { danger: true }));\n')),
 ('M06 a helper sets x.danger = true', ins_clip('        function dangerRow(l, a) { var x = { label: l, action: a }; x.danger = true; return x; }\n        rows.push(dangerRow(qsTr("Wipe all"), function () { win.run(["wipe"]); }));\n')),
 ('M07 danger:true,confirm:false (no spaces), no why', ins_clip('        rows.push({ label: qsTr("Wipe all"), danger:true,confirm:false, ' + WIPE + ' });\n')),
 ('M08 danger : true , confirm : false (spaced), no why', ins_clip('        rows.push({ label: qsTr("Wipe all"), danger : true , confirm : false , ' + WIPE + ' });\n')),
 ('M09 quoted keys "danger": true, "confirm": false', ins_clip('        rows.push({ "label": qsTr("Wipe all"), "danger": true, "confirm": false, "action": function () { win.run(["wipe"]); } });\n')),
 ('M10 a destructive entry built in a .js file, no flag', ('MenuModel.js', lambda s: s + '\nfunction wipeRow(run) { return { label: "Wipe all", action: run }; }\n')),
 ('M11 multi-line entry inside a Repeater model, no flag', sub('FlyCard.qml', 'Column { id: secPower; width: parent.width; spacing: Theme.s4',
      'Column { id: secPower; width: parent.width; spacing: Theme.s4\n                Repeater { model: [\n                    { label: "Erase all",\n                      icon: "x",\n                      action: function () {} } ]\n                    delegate: Item {} }')),
 ('M12 commented-out FLAGGED copy right above a live UNFLAGGED one', ins_clip('        // rows.push({ label: qsTr("Wipe all"), danger: true, confirm: true, ' + WIPE + ' });\n        rows.push({ label: qsTr("Wipe all"), ' + WIPE + ' });\n')),
 ('M13 the NEXT entry carries the flag', ins_clip('        rows.push({ label: qsTr("Wipe all"), ' + WIPE + ' });\n        rows.push({ label: qsTr("Copy"), confirm: true, action: function () {} });\n')),
 ('M14 an unflagged destructive entry in a SetPage*.qml', append_obj('SetPageStorage.qml', '\n    function wipeMenu() { return [ { label: qsTr("Erase disk"), action: function () {} } ]; }')),
 ('M15 an unflagged destructive entry in Bar.qml', append_obj('Bar.qml', '\n    function wipeMenu() { return [ { label: qsTr("Erase disk"), action: function () {} } ]; }')),
 ('M16 a destructive row with NO flag at all', ins_clip('        rows.push({ label: qsTr("Delete all history"), ' + WIPE + ' });\n')),
 ('M17 confirm: true -> confirm: false on EVERY entry', ('*', lambda s: s.replace('confirm: true', 'confirm: false'))),
 ('M18 danger: "true" (a string)', ins_clip('        rows.push({ label: qsTr("Wipe all"), danger: "true", ' + WIPE + ' });\n')),
 ('M19 an unflagged destructive entry in a .qml in a new subfolder (cards/)', ('cards/WipeMenu.qml', None)),
 # ── this lane's own ──
 ('M20 danger: 1 (a number)', ins_clip('        rows.push({ label: qsTr("Wipe all"), danger: 1, ' + WIPE + ' });\n')),
 ('M21 confirm:false + a valid why on a row NOT on the allowlist', sub('Clipboard.qml', 'danger: true, confirm: true,', 'danger: true, confirm: false, why: "recoverable",')),
 ('M22 an allowlisted label + why in ANOTHER file (allowlist is per file)', ins_clip('        rows.push({ label: qsTr("Move to Trash"), danger: true, confirm: false, why: "recoverable", action: function () { win.run(["delete", e.id]); } });\n')),
 ('M23 an allowlisted row given a different reason', sub('Notes.qml', 'confirm: false, why: "recoverable"', 'confirm: false, why: "asks-itself"')),
 ('M24 MenuCard: a press inside the double-click interval acts ("wait" treated as act)', sub('MenuCard.qml', '        if (r.verdict === "act") {', '        if (r.verdict !== "arm") {')),
 ('M25 MenuModel.confirmStep: the double-click interval check removed', sub('MenuModel.js', '    if (!(now - lastAt >= dbl))', '    if (false)')),
 ('M26 MenuModel.isDanger back to === true (danger:"true" acts on one press)', sub('MenuModel.js', '    return !!e && !isSep(e) && !!e.danger;', '    return !!e && !isSep(e) && e.danger === true;')),
 ('M27 MenuModel.needsConfirm ignores `why` (any confirm:false skips)', sub('MenuModel.js', '        return !skipAllowed(e);', '        return e.confirm !== false;')),
 ('M28 MenuCard.handleKey: auto-repeat filter disabled', sub('MenuCard.qml', '        if (autoRepeat === true && (key === Qt.Key_Return', '        if (false && (key === Qt.Key_Return')),
 ('M29 ContextMenu stops passing event.isAutoRepeat', sub('ContextMenu.qml', 'card.handleKey(event.key, event.text, event.modifiers, event.isAutoRepeat)', 'card.handleKey(event.key, event.text, event.modifiers)')),
 ('M30 PowerMenu: Enter runs straight (held Enter confirms)', sub('PowerMenu.qml', 'Keys.onReturnPressed: function (event) { root.keyRun(event); }', 'Keys.onReturnPressed: root.run(root.kbId)')),
 ('M31 PowerMenu: Shut down loses its danger flag', sub('PowerMenu.qml', 'icon: "power", danger: true,', 'icon: "power",')),
 ('M32 PowerMenu.run: the confirm block disabled', sub('PowerMenu.qml', '        if (MenuModel.needsConfirm(a)) {', '        if (false && MenuModel.needsConfirm(a)) {')),
 ('M33 Clipboard: the Delete key deletes at once again', sub('Clipboard.qml', 'if (e && !e.pinned) { win.deleteKey(e, autoRepeat === true); return true; }', 'if (e && !e.pinned) { win.run(["delete", e.id], qsTr("Entry deleted.")); return true; }')),
 ('M34 ReminderFace: the x deletes at once again', sub('ReminderFace.qml', 'TapHandler { onTapped: face.removePress(false) }', 'TapHandler { onTapped: face.removed() }')),
 ('M35 WidgetColumn: a Sticky line x removes at once again', sub('WidgetColumn.qml', 'onTapped: col.stickyPress(col.lineKey(nr.modelData), function () { col.call("noteRemove", nr.modelData.idx); }) }', 'onTapped: col.call("noteRemove", nr.modelData.idx) }')),
 ('M36 MenuCard.runTrail: the trail confirm removed', sub('MenuCard.qml', '        if (M.needsConfirm(e.trail) && !card.confirmPress(i, true))\n            return true;\n', '')),
 ('M37 a trail whose action destroys (rm -rf), unflagged', sub('Tasks.qml', 'action: function () { tasks.closeWindow(w); } }', 'action: function () { Quickshell.execDetached(["rm", "-rf", "/x"]); } }')),
 ('M38 PowerMenu: a tooltip parented into the deck Row again (audit P8)', sub('PowerMenu.qml', '                TapHandler {\n                    id: tap\n', '                Rectangle { parent: deck; width: 320; height: 40; visible: hov.hovered }\n                TapHandler {\n                    id: tap\n')),
 ('M39 an allowlisted SAFE row renamed (stale allowlist, unreviewed row)', sub('Media.qml', '{ label: qsTr("Remove from queue"),', '{ label: qsTr("Remove from the queue"),')),
 ('M40 confirm: "false" (a string) with a why', sub('Notes.qml', 'confirm: false, why: "recoverable"', 'confirm: "false", why: "recoverable"')),
]

def copy_tree(dst):
    subprocess.run(['rsync', '-a', '--include=*/', '--include=*.qml', '--include=*.js', '--include=tools/***',
                    '--include=qmldir', '--exclude=*', '--prune-empty-dirs', '--exclude=.git', TREE + '/', dst + '/'], check=True)
def gate(t):
    p = subprocess.run(['bash', os.path.join(t, 'tools/gate-menu-confirm.sh'), t], capture_output=True, text=True)
    lines = [l for l in (p.stdout + p.stderr).splitlines() if l.startswith('FAIL ')]
    return p.returncode, lines
os.makedirs(OUT, exist_ok=True)
base = os.path.join(OUT, 'm00'); copy_tree(base)
rc, lines = gate(base)
print(f'M00 unmodified copy: gate exit {rc} ({"OK" if rc == 0 else "FAILED: " + " | ".join(lines[:3])})')
caught = 0; total = 0
for name, (f, fn) in M:
    tag = name.split()[0].lower(); t = os.path.join(OUT, tag); copy_tree(t); total += 1
    if f == '*':
        changed = 0
        for dp, dn, fns in os.walk(t):
            for g in fns:
                if g.endswith('.qml'):
                    q = os.path.join(dp, g); s = open(q, encoding='utf-8').read(); s2 = fn(s)
                    if s2 != s: open(q, 'w', encoding='utf-8').write(s2); changed += 1
        if not changed: print(f'{name}: MUTATION NOT APPLIED'); continue
    elif fn is None:
        os.makedirs(os.path.join(t, 'cards'), exist_ok=True)
        open(os.path.join(t, f), 'w').write('import QtQuick\nItem { function rows() { return [ { label: qsTr("Erase disk"), action: function () {} } ]; } }\n')
    else:
        q = os.path.join(t, f); s = open(q, encoding='utf-8').read(); s2 = fn(s)
        if s2 == s: print(f'{name}: MUTATION NOT APPLIED'); continue
        open(q, 'w', encoding='utf-8').write(s2)
    rc, lines = gate(t)
    ok = rc != 0; caught += ok
    print(f'{name}: gate exit {rc} -> {"CAUGHT" if ok else "MISSED"}' + (f'  [{lines[0][5:150]}]' if lines else ''))
print(f'RESULT: {caught}/{total} mutations caught')
