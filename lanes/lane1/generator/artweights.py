#!/usr/bin/env python3
# artweights.py <SetDiscArt.js> - effective stroke widths of every generated drawing at its tier size:
# SM at 16 px, ART at 32 px (stroke-width x every scale() of the enclosing transforms, 64-unit box).
import re, json, sys
s = open(sys.argv[1]).read()
def obj(name): return json.loads(re.search(r"var %s = (\{.*?\});" % name, s, re.S).group(1))
for tier, size in (("SM", 16), ("ART", 32)):
    out = []
    for n, g in sorted(obj(tier).items()):
        # walk <g transform> nesting: track scale stack
        ws = []; stack = [1.0]
        for m in re.finditer(r'<g transform="([^"]*)"|</g>|stroke-width="([\d.]+)"', g):
            if m.group(1) is not None:
                sc = 1.0
                for v in re.findall(r"scale\(([\d.]+)", m.group(1)): sc *= float(v)
                stack.append(stack[-1] * sc)
            elif m.group(0) == "</g>": stack.pop() if len(stack) > 1 else None
            else: ws.append(round(float(m.group(2)) * stack[-1] * size / 64, 2))
        main = max(ws) if ws else 0
        out.append((n, main, sorted(set(ws))))
    print("%s tier at %d px: main line per drawing" % (tier, size))
    for n, m, w in out:
        flag = "" if (tier == "SM" and 1.3 <= m <= 1.6) or (tier == "ART" and 1.95 <= m <= 2.45) else "   <-- OFF"
        print("  %-34s %.2f  %s%s" % (n, m, w, flag))
