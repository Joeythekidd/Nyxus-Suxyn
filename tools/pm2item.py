#!/usr/bin/env python3
# pm2item.py <PowerMenu.qml> <out.qml>  -- HARNESS transform (popups-safety; after the verifier's pm2item).
# The power menu is a layer-shell PanelWindow, which the preview fence cannot map. This makes a mechanical
# Item copy of it and changes NOTHING else:
#   PanelWindow -> Item sized like the real surface (1600 x (1000 - chromeH - s5): anchors + margins.bottom);
#   layer-shell-only lines (mask, anchors, margins, exclusionMode, WlrLayershell.*) and the Bus linger
#   Connections removed; Bus.powerOpen -> root.pOpen (always true); `Bus.powerOpen = false` -> pvClose()
#   (logs PV-CLOSE, counts it; the copy stays up so a test can continue);
#   every Quickshell.execDetached(a.cmd) is RECORDED in pvRan and still CALLED - in the fence the PATH puts
#   log-only stand-ins (systemctl, loginctl, hyprctl, nyxus-hibernate) first, so nothing real can run;
#   the hibernate probe is started at load (a window starts it on show) and answered by the fence's
#   nyxus-hibernate stand-in (PV_VIEW containing "hib1" = available).
import sys, re
src = open(sys.argv[1], encoding='utf-8').read()
lines = src.split('\n'); out = []; i = 0
def skip_block(i):
    depth = lines[i].count('{') - lines[i].count('}'); i += 1
    while depth > 0:
        depth += lines[i].count('{') - lines[i].count('}'); i += 1
    return i
while i < len(lines):
    l = lines[i]; s = l.strip()
    if s.startswith('mask: Region {'): i = skip_block(i); continue
    if s.startswith('Connections {') and i + 1 < len(lines) and 'target: Bus' in lines[i + 1]: i = skip_block(i); continue
    if (s.startswith('anchors { top: true; bottom: true') or s.startswith('margins.bottom:') or s.startswith('exclusionMode:')
            or s.startswith('WlrLayershell.layer') or s.startswith('WlrLayershell.namespace')):
        i += 1; continue
    if s.startswith('WlrLayershell.keyboardFocus'): i += 2; continue
    out.append(l); i += 1
t = '\n'.join(out)
n0 = t.count('PanelWindow {')
t = t.replace('PanelWindow {', 'Item {\n    width: 1600; height: 1000 - Theme.chromeH - Theme.s5\n'
              '    property bool pOpen: true\n    property int pvCloses: 0\n    property var pvRan: []\n'
              '    function pvClose() { root.pvCloses++; console.log("PV-CLOSE"); }\n'
              '    Component.onCompleted: { hibProbe.running = true; }', 1)
t = re.sub(r'visible: Bus\.powerOpen \|\| lingerT\.running', 'visible: true', t)
t = t.replace('Bus.powerOpen = false', 'root.pvClose()')
t = t.replace('Bus.powerOpen', 'root.pOpen')
n1 = t.count('Quickshell.execDetached(a.cmd);')
t = t.replace('Quickshell.execDetached(a.cmd);', 'root.pvRan = root.pvRan.concat([a.cmd.join(" ")]); console.log("PV-RUN " + JSON.stringify(a.cmd)); Quickshell.execDetached(a.cmd);')
t = re.sub(r'\n    color: "transparent"\n', '\n', t, count=1)
open(sys.argv[2], 'w', encoding='utf-8').write(t)
print("pm2item:", sys.argv[1], "->", sys.argv[2], "| PanelWindow", n0, "| execDetached recorded", n1,
      "| Bus.powerOpen left", t.count('Bus.powerOpen'), "| WlrLayershell left", t.count('WlrLayershell'))
