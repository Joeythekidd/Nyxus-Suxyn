#!/usr/bin/env python3
"""hypremu: a small stand-in for Hyprland's two IPC sockets, for the sealed test session (winbar-1212).

The fence runs the shell on a headless sway and never starts Hyprland, so everything the shell does through
Hyprland's IPC (the window list, moving and focusing windows, the title bars of WinDeco/WinBars) would be dead
there. This answers that IPC from sway: enough for WinCtl, WinDeco and Quickshell's Hyprland module.

It is NOT the compositor. What it copies on purpose, because a bug hid behind the difference once:
  focuswindow MOVES THE POINTER to the middle of the window it focused, as Hyprland 0.56.2 does
  (ConfigActions.cpp Actions::focus -> window->warpCursor(); PointerController.cpp warpTo is skipped only when
  cursor:no_warps is on). The first emulator (12-04, lost) did not, and the title-bar jump could not be seen.
  HYPREMU_NO_WARP=1 switches that off, to show the difference.

Use (inside the fence, before the shell starts; SWAYSOCK must be set):
  hypremu.py RUNTIME_DIR INSTANCE_SIGNATURE LOG [INNER_LOG] [VPTR_FIFO]
The shell must be started with HYPRLAND_INSTANCE_SIGNATURE=INSTANCE_SIGNATURE.
The pointer: the fence's `ptr abs X Y` lines in INNER_LOG say where it is; a warp is written to VPTR_FIFO
(`abs X Y`, read by the fence's virtual pointer) and noted in INNER_LOG the same way.
Every request is written to LOG. Unknown requests get an empty answer, never a guess.
"""
import json, os, re, socket, struct, sys, threading, time

RUNTIME, SIG, LOG = sys.argv[1], sys.argv[2], sys.argv[3]
INNER = sys.argv[4] if len(sys.argv) > 4 else ""
FIFO = sys.argv[5] if len(sys.argv) > 5 else "/tmp/vptr.fifo"
SWAYSOCK = os.environ["SWAYSOCK"]
RESERVED = [int(x) for x in os.environ.get("HYPREMU_RESERVED", "0,0,0,84").split(",")]
opts = {"cursor:no_warps": 0, "decoration:rounding": 18, "cursor:persistent_warps": 0}
mru, listeners, lock = [], [], threading.Lock()
stats = {"warps": 0, "focus": 0, "moves": 0}


def log(*a):
    with open(LOG, "a") as f:
        f.write(time.strftime("%H:%M:%S") + (".%03d " % (time.time() % 1 * 1000)) + " ".join(str(x) for x in a) + "\n")


def sway(kind, payload=""):
    s = socket.socket(socket.AF_UNIX); s.connect(SWAYSOCK)
    b = payload.encode(); s.sendall(b"i3-ipc" + struct.pack("<II", len(b), kind) + b)
    return s


def sway_read(s):
    h = b""
    while len(h) < 14:
        c = s.recv(14 - len(h))
        if not c: return None
        h += c
    n, _ = struct.unpack("<II", h[6:]); d = b""
    while len(d) < n:
        c = s.recv(n - len(d))
        if not c: break
        d += c
    return json.loads(d.decode("utf-8", "replace"))


def ask(kind, payload=""):
    s = sway(kind, payload); r = sway_read(s); s.close(); return r


def cmd(text):
    r = ask(0, text); log("  sway:", text, "->", json.dumps(r)[:120]); return r


def addr(cid): return "0x%x" % cid
def cid_of(a): return int(str(a).replace("address:", "").strip(), 16)


def windows():
    out = []
    def walk(n, floating):
        fl = floating or n.get("type") == "floating_con"
        if n.get("pid") and (n.get("app_id") is not None or n.get("window_properties")):
            out.append((n, fl))
        for k in n.get("nodes", []): walk(k, fl)
        for k in n.get("floating_nodes", []): walk(k, True)
    walk(ask(4), False)
    return out


def client(n, fl):
    r, a = n["rect"], addr(n["id"])
    cls = n.get("app_id") or (n.get("window_properties") or {}).get("class") or ""
    with lock:
        if a not in mru: mru.append(a)
        fid = mru.index(a)
    return {"address": a, "mapped": True, "hidden": False, "at": [r["x"], r["y"]], "size": [r["width"], r["height"]],
            "workspace": {"id": 1, "name": "1"}, "floating": bool(fl), "pseudo": False, "monitor": 0, "class": cls,
            "title": n.get("name") or "", "initialClass": cls, "initialTitle": n.get("name") or "", "pid": n.get("pid", 0),
            "xwayland": n.get("shell") == "xwayland", "pinned": bool(n.get("sticky")),
            "fullscreen": 2 if n.get("fullscreen_mode") else 0, "fullscreenClient": 0, "grouped": [], "tags": [],
            "swallowing": "0x0", "focusHistoryID": fid, "inhibitingIdle": False, "xdgTag": "", "xdgDescription": ""}


def clients(): return [client(n, fl) for n, fl in windows()]


def active():
    for n, fl in windows():
        if n.get("focused"): return client(n, fl)
    return {}


def monitors():
    out = []
    for i, o in enumerate(x for x in ask(3) if x.get("active")):
        m, r = o.get("current_mode") or {}, o["rect"]
        out.append({"id": i, "name": o["name"], "description": o.get("make", "") + " " + o.get("model", ""), "make": o.get("make", ""),
                    "model": o.get("model", ""), "serial": "", "width": m.get("width", r["width"]), "height": m.get("height", r["height"]),
                    "refreshRate": (m.get("refresh", 60000) or 60000) / 1000.0, "x": r["x"], "y": r["y"],
                    "activeWorkspace": {"id": 1, "name": "1"}, "specialWorkspace": {"id": 0, "name": ""}, "reserved": RESERVED,
                    "scale": o.get("scale", 1.0), "transform": 0, "focused": bool(o.get("focused")), "dpmsStatus": True, "vrr": False,
                    "solitary": "0", "activelyTearing": False, "directScanoutTo": "0", "disabled": False, "currentFormat": "XRGB8888",
                    "mirrorOf": "none", "availableModes": []})
    return out


def workspace():
    cl = clients(); mon = monitors()
    return {"id": 1, "name": "1", "monitor": mon[0]["name"] if mon else "", "monitorID": 0, "windows": len(cl), "hasfullscreen": False,
            "lastwindow": cl[0]["address"] if cl else "0x0", "lastwindowtitle": cl[0]["title"] if cl else "", "ispersistent": False}


def pointer():
    x = y = 0
    if INNER and os.path.exists(INNER):
        for line in open(INNER, errors="replace"):
            m = re.search(r" ptr (abs|rel) (-?\d+) (-?\d+)", line)
            if not m: continue
            if m.group(1) == "abs": x, y = int(m.group(2)), int(m.group(3))
            else: x, y = x + int(m.group(2)), y + int(m.group(3))
    return x, y


def warp(x, y):
    stats["warps"] += 1
    try:
        fd = os.open(FIFO, os.O_WRONLY | os.O_NONBLOCK); os.write(fd, ("abs %d %d\n" % (x, y)).encode()); os.close(fd)
    except OSError as e:
        log("  WARP could not reach the virtual pointer:", e); return
    if INNER:
        with open(INNER, "a") as f: f.write("%s ptr abs %d %d (hypremu: focuswindow warped the pointer)\n" % (time.strftime("%H:%M:%S.000000000"), x, y))
    log("  WARP pointer ->", x, y)


def emit(name, data=""):
    line = ("%s>>%s\n" % (name, data)).encode()
    with lock:
        for c in listeners[:]:
            try: c.sendall(line)
            except OSError: listeners.remove(c)


def touch_mru(a):
    with lock:
        if a in mru: mru.remove(a)
        mru.insert(0, a)


def dispatch(text):
    name, _, arg = text.partition(" "); arg = arg.strip()
    sel = re.search(r"address:(0x[0-9a-fA-F]+)", arg)
    con = "[con_id=%d] " % cid_of(sel.group(1)) if sel else ""
    if name == "focuswindow" and sel:
        if cid_of(sel.group(1)) not in [n["id"] for n, _ in windows()]: return "Window not found"
        stats["focus"] += 1
        cmd(con + "focus")
        if not int(opts.get("cursor:no_warps", 0)) and not os.environ.get("HYPREMU_NO_WARP"):
            for n, fl in windows():
                if n["id"] == cid_of(sel.group(1)):
                    r = n["rect"]; warp(r["x"] + r["width"] // 2, r["y"] + r["height"] // 2)
        return "ok"
    if name == "movewindowpixel" and sel:
        m = re.match(r"exact (-?\d+) (-?\d+)", arg); stats["moves"] += 1
        if m: cmd(con + "move absolute position %s %s" % (m.group(1), m.group(2)))
        return "ok"
    if name == "resizewindowpixel" and sel:
        m = re.match(r"exact (\d+) (\d+)", arg)
        if m: cmd(con + "resize set width %s px height %s px" % (m.group(1), m.group(2)))
        return "ok"
    if name == "closewindow" and sel: cmd(con + "kill"); return "ok"
    if name == "setfloating" and sel: cmd(con + "floating enable"); return "ok"
    if name == "pin" and sel: cmd(con + "sticky toggle"); return "ok"
    if name == "fullscreen": cmd("fullscreen toggle"); return "ok"
    return "ok"      # alterzorder, setprop, bringactivetotop, movetoworkspacesilent, exec …: nothing to copy on sway


def reply(req):
    req = req.strip()
    if req.startswith("[[BATCH]]"):
        # like hyprctl --batch: every command is answered on its own, one failing does not stop the ones after it
        outs = []
        for p in req[9:].split(";"):
            if not p.strip(): continue
            try: outs.append(reply(p))
            except Exception as e: outs.append("hypremu error: %r" % (e,))
        return "\n\n\n".join(outs)
    flags, body = ("", req)
    if "/" in req and " " not in req.split("/", 1)[0]: flags, body = req.split("/", 1)
    body = body.strip(); name, _, arg = body.partition(" ")
    J = lambda o: json.dumps(o)
    if name == "clients": return J(clients())
    if name == "monitors": return J(monitors())
    if name == "activewindow": return J(active())
    if name == "workspaces": return J([workspace()])
    if name == "activeworkspace": return J(workspace())
    if name == "cursorpos": x, y = pointer(); return J({"x": x, "y": y})
    if name == "version": return J({"branch": "hypremu", "commit": "", "version": "0.56.2", "dirty": False, "commit_message": "", "commit_date": "", "tag": "v0.56.2", "commits": "0", "buildAquamarine": "", "buildHyprlang": "", "buildHyprutils": "", "buildHyprcursor": "", "buildHyprgraphics": "", "flags": []})
    if name == "animations":
        return J([[{"name": "windowsMove", "overridden": True, "bezier": "default", "enabled": True, "speed": 4.0, "style": ""}],
                  [{"name": "default", "X0": 0.0, "Y0": 0.75, "X1": 0.15, "Y1": 1.0}]])
    if name == "getoption":
        if arg in opts: return J({"option": arg, "int": int(opts[arg]), "set": True})
        return "no such option"
    if name == "keyword":
        if os.path.exists(os.path.join(RUNTIME, "ignorekw")): return "ok"   # test switch: a compositor that ignores the keyword
        k, _, v = arg.partition(" ")
        drop = os.path.join(RUNTIME, "dropoff")      # test switch: the next "keyword cursor:no_warps 0" is lost once (a batch that died midway)
        if k == "cursor:no_warps" and v.strip() == "0" and os.path.exists(drop):
            os.remove(drop); log("  DROPPED keyword", arg); return "ok"
        opts[k] = 1 if v.strip() in ("1", "true", "yes", "on") else (0 if v.strip() in ("0", "false", "no", "off") else v.strip())
        return "ok"
    if name == "dispatch": return dispatch(arg)
    if name in ("devices",): return J({"mice": [], "keyboards": [], "tablets": [], "touch": [], "switches": []})
    if name in ("layers",): return J({})
    if name in ("binds", "workspacerules", "configerrors"): return J([])
    if name == "hypremu": return J(dict(stats, opts=opts))
    return J({}) if "j" in flags else "unknown request"


def serve_requests(path):
    s = socket.socket(socket.AF_UNIX); s.bind(path); s.listen(64)
    while True:
        c, _ = s.accept()
        try:
            c.settimeout(1.0); req = c.recv(65536).decode("utf-8", "replace")
            try: out = reply(req)
            except Exception as e: out = "hypremu error: %r" % (e,)
            if not req.strip().lstrip("j/").startswith(("clients", "monitors", "activewindow", "cursorpos")): log("REQ", req.strip()[:300], "->", out[:160].replace("\n", " | "))
            c.sendall(out.encode())
        except OSError as e:
            log("request socket:", e)
        finally:
            c.close()


def serve_events(path):
    s = socket.socket(socket.AF_UNIX); s.bind(path); s.listen(16)
    while True:
        c, _ = s.accept()
        with lock: listeners.append(c)


def watch_sway():
    s = sway(2, json.dumps(["window"])); sway_read(s)
    while True:
        ev = sway_read(s)
        if ev is None: break
        ch, n = ev.get("change"), ev.get("container") or {}
        if not n.get("pid"): continue
        a = addr(n["id"]); bare = a[2:]; cls = n.get("app_id") or ""; title = n.get("name") or ""
        if ch == "new": emit("openwindow", "%s,1,%s,%s" % (bare, cls, title))
        elif ch == "close":
            with lock:
                if a in mru: mru.remove(a)
            emit("closewindow", bare)
        elif ch == "focus": touch_mru(a); emit("activewindow", "%s,%s" % (cls, title)); emit("activewindowv2", bare)
        elif ch == "title": emit("windowtitle", bare); emit("windowtitlev2", "%s,%s" % (bare, title))
        elif ch == "fullscreen_mode": emit("fullscreen", "1" if n.get("fullscreen_mode") else "0")
        elif ch == "floating": emit("changefloatingmode", "%s,%d" % (bare, 1 if n.get("type") == "floating_con" else 0))
        elif ch == "move": emit("movewindowv2", "%s,1,1" % bare)


d = os.path.join(RUNTIME, "hypr", SIG); os.makedirs(d, exist_ok=True)
for f in (".socket.sock", ".socket2.sock"):
    try: os.unlink(os.path.join(d, f))
    except FileNotFoundError: pass
log("hypremu up: sway", SWAYSOCK, "reserved", RESERVED, "no-warp switch", bool(os.environ.get("HYPREMU_NO_WARP")))
threading.Thread(target=serve_events, args=(os.path.join(d, ".socket2.sock"),), daemon=True).start()
threading.Thread(target=watch_sway, daemon=True).start()
serve_requests(os.path.join(d, ".socket.sock"))
