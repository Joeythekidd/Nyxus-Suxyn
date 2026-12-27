#!/usr/bin/env python3
"""T-0137 (VER-0322 F3, S2): a keyboard variant from the installer can be taken away again, and stays away.

First the rules alone: readLoginKeyboard, readVariants, variantFor and _batch, cut out of HyprApply.qml, under node.
Then, with NYXUS_HYPRLANDS="<folder of 0.56.2>:/usr" (each with bin/Hyprland), the same in a real Hyprland: nested in a
headless cage inside bwrap, with a runtime folder, a home and a /etc/nyxus of its own, the real HyprApply.qml and the real
Settings page in a real quickshell. A sign-in is a new Hyprland on the same home. Nothing here touches this session.
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile, time
from concurrent.futures import ThreadPoolExecutor

REPO = pathlib.Path(__file__).resolve().parent.parent
TOOL = REPO / "iso-builder/profile/airootfs/usr/local/bin/nyxus-install-keymap"
APPLY = (REPO / "quickshell/HyprApply.qml").read_text(encoding="utf-8")
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"), flush=True)
    bad += 0 if cond else 1


def fn(name):
    m = re.search(rf"(?ms)^    (function {name}\(.*?^    \}})$", APPLY)
    assert m, name
    return m.group(1)


# ── the rules ───────────────────────────────────────────────────────────────────
JS = "const applier = {_b: v => v ? 'true' : 'false', _optSent: {}, vrr: '0', sensitivity: 0, accelProfile: 'flat', scrollFactor: 1, tpScroll: 1};\n" \
    "const SettingsStore = {value: (k, d) => d};\n" + "\n".join(fn(n) for n in ("readLoginKeyboard", "readVariants", "variantFor", "_batch")) + """
const list = require('fs').readFileSync('/usr/share/X11/xkb/rules/base.lst', 'utf8');
applier.kbVariants = readVariants(list);
const kb = (l, v, lua) => { applier.kbLayout = l; applier.kbVariant = variantFor(l, v); applier.hyprLua = lua;
                            return _batch().split(' ; ').filter(x => /kb_(layout|variant)/.test(x)).map(x => x.slice(14)); };
console.log(JSON.stringify({
  n: applier.kbVariants.length, neo: applier.kbVariants.find(e => e.layout === 'de' && e.variant === 'neo'),
  variants: [['de','neo'],['es','neo'],['de','intl'],['us','intl'],['us,ru',',phonetic'],['us,de',',phonetic'],['de,us','neo'],['de','mine'],['de','x;y'],['de','a,b'],['de','']].map(x => variantFor(...x)),
  neo56: kb('de', 'neo', false), std56: kb('de', '', false), es56: kb('es', 'neo', false), neo57: kb('de', 'neo', true), std57: kb('de', '', true),
  custom: kb('custom', 'neo', false),
  login: [readLoginKeyboard('# x\\nXKB_DEFAULT_LAYOUT=de\\nXKB_DEFAULT_VARIANT=neo\\nXKB_DEFAULT_OPTIONS=\\n'), readLoginKeyboard(''), readLoginKeyboard('XKB_DEFAULT_LAYOUT=de;x\\nXKB_DEFAULT_VARIANT=neo\\n')],
  nolist: (applier.kbVariants = readVariants(''), variantFor('es', 'neo'))}));
"""
p = subprocess.run(["node", "-e", JS], capture_output=True, text=True)
got = json.loads(p.stdout) if p.returncode == 0 else {}
ok(p.returncode == 0, "the rules run on their own", p.stderr[-800:])
if got:
    ok(got["n"] > 300 and got["neo"] == {"layout": "de", "variant": "neo", "name": "German (Neo 2)"}, "the keyboard database is read", (got["n"], got["neo"]))
    ok(got["variants"] == ["neo", "", "", "intl", ",phonetic", "", "neo", "mine", "", "a", ""], "a layout only gets a variant it has", got["variants"])
    ok(got["neo56"] == ["kb_variant [[EMPTY]]", "kb_layout de", "kb_variant neo"], "0.56: the old variant goes before the layout changes", got["neo56"])
    ok(got["std56"] == ["kb_variant [[EMPTY]]", "kb_layout de"] and got["es56"] == ["kb_variant [[EMPTY]]", "kb_layout es"], "0.56: never a keyword without a value, which it refuses", (got["std56"], got["es56"]))
    ok(got["neo57"] == ["kb_layout de", "kb_variant neo"] and [x.strip() for x in got["std57"]] == ["kb_layout de", "kb_variant"], "0.57: both, the empty one as an empty text", (got["neo57"], got["std57"]))
    ok(got["custom"] == [], "a layout that is refused leaves the variant alone too", got["custom"])
    ok(got["login"] == [{"there": True, "layout": "de", "variant": "neo"}] + [{"there": False, "layout": "us", "variant": ""}] * 2, "the installer's keyboard is the default, us without one", got["login"])
    ok(got["nolist"] == "neo", "without the database nothing is judged")

# ── the same in a real Hyprland ─────────────────────────────────────────────────
RELAY = r'''# a Wayland connection passed through; cage offers xdg_wm_base v5, Hyprland asks for v6
import os, socket, struct, sys, threading
real, listen = sys.argv[1:3]
OLD = struct.pack("<I", 12) + b"xdg_wm_base\0" + struct.pack("<I", 6)
NEW = OLD[:-4] + struct.pack("<I", 5)
def pump(a, b, fix):
    while True:
        try:
            data, fds, _, _ = socket.recv_fds(a, 65536, 28)
            if not data:
                break
            data = data.replace(OLD, NEW) if fix else data
            n = socket.send_fds(b, [data], fds) if fds else b.send(data)
            b.sendall(data[n:])
        except OSError:
            break
        for f in fds:
            os.close(f)
    for s in (a, b):
        try: s.shutdown(socket.SHUT_RDWR)
        except OSError: pass
srv = socket.socket(socket.AF_UNIX); srv.bind(listen); srv.listen(8)
while True:
    c, _ = srv.accept(); p = socket.socket(socket.AF_UNIX); p.connect(real)
    threading.Thread(target=pump, args=(c, p, True), daemon=True).start()
    threading.Thread(target=pump, args=(p, c, False), daemon=True).start()
'''
SHELL = '''import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    IpcHandler {
        target: "t"
        function set(k: string, v: string): void { SettingsStore.setValue(k, v); }
        function clear(k: string): void { SettingsStore.clearValue(k); }
        function kb(): string { return HyprApply.kbLayout + "/" + HyprApply.kbVariant + "/" + HyprCompat.lua; }
        function page(): string { return pageLoader.item ? JSON.stringify(pageLoader.item.variantsHere([{ value: "", label: "Standard" }, { value: "dvorak", label: "Dvorak" }, { value: "intl", label: "International" }]).map(o => o.value + "=" + o.label)) : String(pageLoader.status); }
    }
    FloatingWindow { implicitWidth: 960; implicitHeight: 700; Loader { id: pageLoader; anchors.fill: parent; source: "SetPageKeyboard.qml" } }
}
'''
INSIDE = r'''#!/usr/bin/python3 -B
# inside the nested session: do what the steps say and write down what Hyprland has
import json, os, subprocess, time
def run(*a):
    r = subprocess.run(a, capture_output=True, text=True, timeout=10); return (r.stdout + r.stderr).strip()
hl = os.environ["HL"]
def hc(*a):
    e = dict(os.environ, LD_LIBRARY_PATH=hl + "/lib") if hl != "/usr" else None
    r = subprocess.run([hl + "/bin/hyprctl", *a], capture_output=True, text=True, timeout=10, env=e); return (r.stdout + r.stderr).strip()
def has():
    out = []
    for k in ("kb_layout", "kb_variant"):
        try: v = json.loads(hc("-j", "getoption", "input:" + k)); v = v.get("str", v)
        except ValueError: v = "?"
        out.append("" if v in ("[[EMPTY]]", None) else v)
    return out
log = []
steps = json.load(open("/mnt/n/steps.json"))
hc("output", "create", "headless", "T-1")
time.sleep(0.5); log.append(["sign-in", has()])
qs = subprocess.Popen(["qs", "-p", "/mnt/n/qs/shell-t.qml"], stdout=open("/mnt/n/qs.log", "a"), stderr=subprocess.STDOUT)
ask = lambda *a: run("qs", "-p", "/mnt/n/qs/shell-t.qml", "ipc", "call", "t", *a)
for _ in range(100):
    if "/" in ask("kb"): break
    time.sleep(0.1)
time.sleep(1.2); log.append(["shell", has(), ask("kb"), ask("page")])
for s in steps:
    for c in s: ask(*c)
    time.sleep(1.4); log.append([s, has(), ask("kb"), ask("page")])
log.append(["errors", hc("configerrors")])
json.dump(log, open("/mnt/n/log.new", "w"))
os.rename("/mnt/n/log.new", "/mnt/n/log.json")
'''


def session(n, hl, steps):
    (n / "steps.json").write_text(json.dumps(steps))
    (n / "log.json").unlink(missing_ok=True)
    env = dict(HL=hl, HOME="/mnt/n/h", XDG_RUNTIME_DIR="/run/x", PATH="/mnt/n/bin:/usr/bin", LANG="C.UTF-8", PYTHONDONTWRITEBYTECODE="1",
               DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent", DBUS_SYSTEM_BUS_ADDRESS="unix:path=/nonexistent", QT_QPA_PLATFORM="wayland",
               QT_QUICK_BACKEND="software", WLR_BACKENDS="headless", WLR_LIBINPUT_NO_DEVICES="1", WLR_RENDERER="gles2", WLR_RENDER_DRM_DEVICE="/dev/dri/renderD128")
    if hl == "/usr":
        env["NYXUS_HYPR_LUA"] = "1"
    cmd = ["bwrap", "--unshare-net", "--unshare-pid", "--unshare-ipc", "--die-with-parent", "--clearenv", "--ro-bind", "/", "/", "--dev", "/dev",
           "--dev-bind", "/dev/dri/renderD128", "/dev/dri/renderD128", "--proc", "/proc", "--tmpfs", "/run", "--tmpfs", "/tmp", "--tmpfs", "/mnt",
           "--tmpfs", os.path.expanduser("~"), *(["--ro-bind", hl, "/mnt/hl"] if hl != "/usr" else []), "--bind", str(n), "/mnt/n", "--bind", str(n / "nyxus-etc"), "/etc/nyxus", "--dir", "/run/x", "--chmod", "0700", "/run/x", "--chdir", "/mnt/n"]
    env["HL"] = "/mnt/hl" if hl != "/usr" else hl
    for k, v in env.items():
        cmd += ["--setenv", k, v]
    with open(n / "run.log", "a") as f:
        p = subprocess.Popen([*cmd, "cage", "--", "/mnt/n/start.sh"], stdout=f, stderr=f)
        end = time.monotonic() + 40
        while p.poll() is None and not (n / "log.json").is_file() and time.monotonic() < end:
            time.sleep(0.1)
        rc = p.poll()
        p.kill()                    # bwrap takes the whole session with it (--die-with-parent, a process space of its own)
        p.wait()
    return json.loads((n / "log.json").read_text()) if (n / "log.json").is_file() else [["no log", rc, (n / "run.log").read_text()[-1500:]]]


def nest(tmp, hl):
    lua = hl == "/usr"
    n = pathlib.Path(tempfile.mkdtemp(prefix="nest-", dir=tmp))
    shutil.copytree(REPO / "quickshell", n / "qs", ignore=shutil.ignore_patterns("scripts", "tests"))
    (n / "qs/shell-t.qml").write_text(SHELL)
    cfg = n / "h/.config"
    for d in ("nyxus", "hypr/conf.d"):
        (cfg / d).mkdir(parents=True)
    (n / "nyxus-etc").mkdir(); (n / "bin").mkdir()
    (n / "nyxus-etc/login-keyboard.conf").write_text("XKB_DEFAULT_LAYOUT=de\nXKB_DEFAULT_VARIANT=neo\nXKB_DEFAULT_OPTIONS=\n")
    (cfg / "nyxus/settings.json").write_text('{"kb_layout": "de", "kb_variant": "neo"}\n')
    (cfg / "hypr/conf.d/nyxus-machine.conf").write_text("# this machine\n\n# installer keyboard (nyxus-install-keymap)\ninput {\n    kb_layout = de\n    kb_variant = neo\n}\n")
    shutil.copy(TOOL, n / "bin/nyxus-install-keymap")
    for name in ("pkexec", "sudo", "systemctl"):        # nothing the shell starts by itself may matter here
        (n / "bin" / name).write_text("#!/bin/sh\nexit 1\n"); (n / "bin" / name).chmod(0o755)
    (n / "relay.py").write_text(RELAY); (n / "inside.py").write_text(INSIDE); (n / "inside.py").chmod(0o755)
    (n / "56.conf").write_text("monitor = , 1280x800@60, 0x0, 1\nmisc {\n disable_hyprland_logo = true\n disable_splash_rendering = true\n disable_autoreload = true\n}\nanimations {\n enabled = false\n}\n"
                               "input {\n kb_layout = us\n}\nsource = /mnt/n/h/.config/hypr/conf.d/nyxus-machine.conf\nexec-once = /mnt/n/inside.py\n")
    # the Lua configuration reads the same file (lua/nyxus/lib.lua); here only its input block matters
    (n / "57.lua").write_text('''hl.config({ ["misc.disable_hyprland_logo"] = true, ["animations.enabled"] = false })
local f = io.open("/mnt/n/h/.config/hypr/conf.d/nyxus-machine.conf"):read("a")
hl.config({ ["input.kb_layout"] = f:match("kb_layout = (%S+)") or "us", ["input.kb_variant"] = f:match("kb_variant = (%S+)") or "" })
hl.on("hyprland.start", function() hl.exec_cmd("/mnt/n/inside.py") end)
''')
    lib = "" if lua else "env LD_LIBRARY_PATH=/mnt/hl/lib "
    (n / "start.sh").write_text(f"#!/bin/sh\npython3 /mnt/n/relay.py \"$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY\" \"$XDG_RUNTIME_DIR/wl-relay\" &\nsleep 0.5\n"
                                f"export WAYLAND_DISPLAY=wl-relay\nexec {lib}{'/usr' if lua else '/mnt/hl'}/bin/Hyprland -c /mnt/n/{'57.lua' if lua else '56.conf'}\n")
    (n / "start.sh").chmod(0o755)
    shard = lambda: re.findall(r"kb_\w+ = \S+", (cfg / "hypr/conf.d/nyxus-machine.conf").read_text())
    out = []
    say = lambda c, m, g="": out.append((bool(c), m, g))
    tag = "0.57" if lua else "0.56"
    one = session(n, hl, [[["set", "kb_variant", ""]], [["set", "kb_variant", "neo"]], [["set", "kb_layout", "es"]]])
    first, cleared, again, es = (one + [[None, None, None, None]] * 5)[1:5]
    say(one[0][0] == "sign-in" and one[0][1] == ["de", "neo"], f"{tag}: the installed keyboard is there before the shell", one[0])
    say(first[1] == ["de", "neo"] and first[3] and "neo=German (Neo 2)" in first[3] and "intl" not in first[3], f"{tag}: the shell keeps it, and Settings can show and remove it", first)
    say(cleared[1] == ["de", ""], f"{tag}: Standard takes the variant away", cleared)
    say(again[1] == ["de", "neo"], f"{tag}: and it can be put back", again)
    say(es[1] == ["es", ""] and es[2].startswith("es//"), f"{tag}: Spanish after Neo is Spanish, not a keyboard that does not compile", es)
    say(shard() == ["kb_layout = es"], f"{tag}: Hyprland's own configuration follows", shard())
    stored = json.loads((cfg / "nyxus/settings.json").read_text())
    say(stored.get("kb_variant") == "", f"{tag}: the choice for the old layout is not kept", stored)
    two = session(n, hl, [[["clear", "kb_layout"], ["clear", "kb_variant"]]])
    say(two[0][1] == ["es", ""] and len(two) > 1 and two[1][1] == ["es", ""], f"{tag}: still Spanish at the next sign-in, before and with the shell", two[:2])
    say(len(two) > 2 and two[2][1] == ["de", "neo"], f"{tag}: a Reset gives the installer's keyboard back, not US", two[2:])
    (cfg / "nyxus/settings.json").write_text("{not json")
    three = session(n, hl, [])
    say(len(three) > 1 and three[1][1] == ["de", "neo"], f"{tag}: with a settings file nobody can read, too", three)
    heard = "\n".join(x for f in ("run.log", "qs.log") for x in (n / f).read_text().splitlines() if re.search(r"xkb.*(ERROR|failed)|failed to compile|HyprApply: |invalid value", x, re.I) and "GL_" not in x)
    say(not heard and one[-1] == ["errors", ""], f"{tag}: no keyboard failed to compile and nothing was refused on the way", (heard[-1500:], one[-1]))
    if not all(o[0] for o in out):
        out.append((True, "", (n / "qs.log").read_text()[-2500:] if (n / "qs.log").is_file() else "no quickshell log"))
    return out


where = [h for h in os.environ.get("NYXUS_HYPRLANDS", "").split(":") if h]
if not where:
    print("SKIP the real Hyprland: set NYXUS_HYPRLANDS to the folders of the ones to try")
tmp = tempfile.mkdtemp(prefix="t0137-layout-", dir=os.environ.get("TMPDIR"))
with ThreadPoolExecutor(2) as pool:
    for res in pool.map(lambda h: nest(tmp, h), where):
        for cond, msg, g in res:
            ok(cond, msg, g) if msg else print(g)
if os.environ.get("KEEP") != "1":
    shutil.rmtree(tmp)
print(f"\n{bad} failed" if bad else "\nall passed")
sys.exit(1 if bad else 0)
