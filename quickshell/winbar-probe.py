#!/usr/bin/env python3
"""winbar-probe.py — does this window draw its own title bar?   (Nyxus title bars, 2026-12-04)

Hyprland tells every Wayland client "the compositor decorates" and then draws no title bar, and its IPC does
not say what a client asked for. So the shell has to work it out from the outside, ONCE per new window (this
runs when a window opens and exits; nothing polls):

  X11 windows (XWayland)   exact, from the window's own properties:
        override-redirect / menu, tooltip, splash, dock …   -> not a real window, no bar
        _MOTIF_WM_HINTS says "no decorations"               -> it draws its own (Steam, borderless games)
        _GTK_FRAME_EXTENTS                                   -> client-side decorations (a GTK header bar)
        otherwise                                            -> it expects a title bar from us: bare
  Wayland windows          a judgement from the toolkit the process loaded (/proc/PID/maps) and, for the few
        apps where it is a setting, from that app's own config:
        ghostty   window-decoration = client -> own bar; anything else -> bare
        code      "window.titleBarStyle": "native" -> bare; else its own bar
        libadwaita / libhandy                                -> header-bar apps: own bar
        GTK 3 / GTK 4                                        -> does the APP ITSELF use a header bar? Its own
                                                                files are searched for the header-bar API
                                                                (the executable, the script an interpreter
                                                                runs and that script's package, the app's
                                                                private libraries and resource bundles):
                                                                found -> own bar, not found -> bare
        Qt, SDL, GLFW, anything else                         -> bare
        Electron                                             -> own bar (except `code` with
                                                                window.titleBarStyle = native and known
                                                                bare apps like obsidian / spotify / signal / element)

Prints one JSON object: {"bare": true|false, "why": "...", "toolkit": "...", "exe": "program name"}.
(`exe` lets the shell find the app's icon and name when the window's class matches no desktop entry.)
Usage: winbar-probe.py PID CLASS XWAYLAND(0|1) [TITLE]
       winbar-probe.py --selftest
The shell's own lists (always / never, and the built-in names) are checked BEFORE this is asked.
"""
import json
import os
import re
import sys

# X11 window types that are never a window the user moves around
X_NOT_A_WINDOW = {
    "_NET_WM_WINDOW_TYPE_MENU", "_NET_WM_WINDOW_TYPE_DROPDOWN_MENU", "_NET_WM_WINDOW_TYPE_POPUP_MENU",
    "_NET_WM_WINDOW_TYPE_TOOLTIP", "_NET_WM_WINDOW_TYPE_NOTIFICATION", "_NET_WM_WINDOW_TYPE_COMBO",
    "_NET_WM_WINDOW_TYPE_DND", "_NET_WM_WINDOW_TYPE_DOCK", "_NET_WM_WINDOW_TYPE_DESKTOP",
    "_NET_WM_WINDOW_TYPE_SPLASH", "_NET_WM_WINDOW_TYPE_TOOLBAR",
}


def judge_x11(props):
    """props: {override: bool, types: [atom names], motif: (flags, decorations)|None, gtk_extents: bool}"""
    if props.get("override"):
        return False, "x11: override-redirect (a menu or tooltip)"
    bad = [t for t in props.get("types") or [] if t in X_NOT_A_WINDOW]
    if bad:
        return False, "x11: " + bad[0].replace("_NET_WM_WINDOW_TYPE_", "").lower()
    if props.get("gtk_extents"):
        return False, "x11: client-side decorations (_GTK_FRAME_EXTENTS)"
    motif = props.get("motif")
    if motif and (motif[0] & 2) and motif[1] == 0:
        return False, "x11: asks for no decorations (_MOTIF_WM_HINTS)"
    return True, "x11: expects a title bar"


def read_x11(pid, title):
    """The X11 properties of the window that belongs to `pid` (best title match). None if it cannot be read."""
    try:
        from Xlib import X, display
    except Exception:
        return None
    try:
        d = display.Display()
    except Exception:
        return None
    try:
        root = d.screen().root
        a_pid = d.intern_atom("_NET_WM_PID")
        a_type = d.intern_atom("_NET_WM_WINDOW_TYPE")
        a_motif = d.intern_atom("_MOTIF_WM_HINTS")
        a_gtk = d.intern_atom("_GTK_FRAME_EXTENTS")
        a_name = d.intern_atom("_NET_WM_NAME")
        a_utf8 = d.intern_atom("UTF8_STRING")
        best, best_score = None, -1
        stack = [root]
        seen = 0
        while stack and seen < 4000:
            w = stack.pop()
            seen += 1
            try:
                kids = w.query_tree().children
            except Exception:
                kids = []
            stack.extend(kids)
            if w.id == root.id:
                continue
            try:
                p = w.get_full_property(a_pid, X.AnyPropertyType)
                if not p or int(p.value[0]) != pid:
                    continue
                attr = w.get_attributes()
                if attr.map_state != X.IsViewable:
                    continue
                geo = w.get_geometry()
                nm = w.get_full_property(a_name, a_utf8)
                name = nm.value.decode("utf-8", "replace") if nm and isinstance(nm.value, bytes) else (w.get_wm_name() or "")
                score = (2 if title and name == title else 0) + (1 if geo.width * geo.height > 160 * 80 else 0)
                if score > best_score:
                    best, best_score = (w, attr), score
            except Exception:
                continue
        if not best:
            return None
        w, attr = best
        types = []
        t = w.get_full_property(a_type, X.AnyPropertyType)
        if t:
            for atom in t.value:
                try:
                    types.append(d.get_atom_name(int(atom)))
                except Exception:
                    pass
        motif = None
        m = w.get_full_property(a_motif, X.AnyPropertyType)
        if m and len(m.value) >= 3:
            motif = (int(m.value[0]), int(m.value[2]))
        gtk = w.get_full_property(a_gtk, X.AnyPropertyType)
        return {"override": bool(attr.override_redirect), "types": types, "motif": motif,
                "gtk_extents": bool(gtk and len(gtk.value) >= 4 and any(int(v) for v in gtk.value))}
    except Exception:
        return None
    finally:
        try:
            d.close()
        except Exception:
            pass


def toolkit_of(maps_text, exe=""):
    """Which toolkit a process loaded, from the library names in its memory map."""
    libs = set(re.findall(r"/(lib[A-Za-z0-9_+.-]+?)\.so", maps_text))
    has = lambda *names: any(any(l.startswith(n) for l in libs) for n in names)
    if has("libadwaita-1"):
        return "libadwaita"
    if has("libhandy-1"):
        return "libhandy"
    if has("libQt6Gui", "libQt5Gui", "libQt6WaylandClient", "libQt5WaylandClient"):
        return "qt"
    # Electron / Chromium-shell apps link libgtk-3 on Linux for file dialogs and theming,
    # so detect Electron before gtk4/gtk3.
    exe_l = (exe or "").lower()
    if (
        "electron" in exe_l
        or bool(re.search(r"/electron[0-9.-]*/|/(?:electron|app)\.asar\b", maps_text, re.I))
        or (
            has("libffmpeg")
            and (
                has("libnode")
                or bool(re.search(r"/(?:chrome_100_percent\.pak|resources\.pak|v8_context_snapshot\.bin)\b", maps_text))
            )
        )
    ):
        return "electron"
    if has("libgtk-4"):
        return "gtk4"
    if has("libgtk-3"):
        return "gtk3"
    if has("libSDL2", "libSDL3"):
        return "sdl"
    if has("libglfw"):
        return "glfw"
    if has("libwx_"):
        return "wx"
    return "other"


# ── does a GTK app set its own header bar? ───────────────────────────────────────────────────────────────
# A GTK window has a client-side title bar when the app gives it one (gtk_window_set_titlebar / a GtkHeaderBar
# in its UI files). Nothing outside the process is told, but the app's own files say whether it ever does.
HEADER_MARKS = (b"gtk_window_set_titlebar", b"set_titlebar", b"HeaderBar")
INTERPRETERS = re.compile(r"^(python[0-9.]*|gjs(-console)?|node|nodejs|perl[0-9.]*|ruby[0-9.]*|lua[0-9.]*|luajit|sh|bash|dash|zsh|env)$")
SCAN_FILE_MAX = 96 * 1024 * 1024
SCAN_TOTAL_MAX = 160 * 1024 * 1024
SCAN_FILES_MAX = 400


def file_has_mark(path, budget):
    """(found mark or None, bytes read). Reads through mmap, so a large binary costs no copy."""
    import mmap
    try:
        size = os.path.getsize(path)
        if size == 0 or size > SCAN_FILE_MAX or size > budget:
            return None, 0
        with open(path, "rb") as f:
            with mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as m:
                for mark in HEADER_MARKS:
                    if m.find(mark) >= 0:
                        return mark.decode(), size
        return None, size
    except (OSError, ValueError):
        return None, 0


def app_files(pid, maps_text, exe_path, cmdline):
    """The files that are the app's own (never the shared toolkit libraries), most telling first."""
    out = []

    def add(p):
        if p and p not in out and os.path.isfile(p):
            out.append(p)

    exe_name = os.path.basename(exe_path)
    interp = bool(INTERPRETERS.match(exe_name))
    if not interp:
        add(exe_path)
    scripts = []
    if interp:
        for a in cmdline[1:8]:
            if a.startswith("-") or not a:
                continue
            cand = a if os.path.isabs(a) else os.path.join("/proc/%d/cwd" % pid, a)
            if os.path.isfile(cand):
                scripts.append(cand)
                add(cand)
                break
    # resource bundles and private libraries the process has mapped
    stem = (os.path.basename(scripts[0]) if scripts else exe_name).lower()
    stem = re.sub(r"\.(py|js|pl|rb|sh)$", "", stem)
    for m in re.finditer(r"\s(/\S+)$", maps_text, re.M):
        path = m.group(1)
        if path.endswith(".gresource"):
            add(path)
        elif stem and len(stem) >= 3 and ".so" in os.path.basename(path) and ("/" + stem) in os.path.dirname(path).lower():
            add(path)
    # a Python launcher is usually three lines that import the real program: look in that package too
    for sc in scripts:
        try:
            with open(sc, encoding="utf-8", errors="replace") as f:
                head = f.read(20000)
        except OSError:
            continue
        mods = set(re.findall(r"^\s*(?:from|import)\s+([A-Za-z_][A-Za-z0-9_]*)", head, re.M))
        mods -= {"os", "sys", "re", "gi", "json", "signal", "gettext", "locale", "argparse", "pathlib", "subprocess", "logging"}
        roots = [os.path.dirname(os.path.realpath(sc))]
        for base in ("/usr/lib", "/usr/local/lib", "/usr/share"):
            try:
                for d in os.listdir(base):
                    if d.startswith("python3"):
                        roots.append(os.path.join(base, d, "site-packages"))
            except OSError:
                pass
        roots += ["/usr/share/" + stem, "/usr/lib/" + stem, "/opt/" + stem]
        for mod in sorted(mods):
            for r in roots:
                d = os.path.join(r, mod)
                if os.path.isfile(d + ".py"):
                    add(d + ".py")
                if not os.path.isdir(d):
                    continue
                n = 0
                for dirpath, dirnames, filenames in os.walk(d):
                    dirnames[:] = [x for x in dirnames if x not in ("__pycache__", "tests", "test", "locale")]
                    for fn in sorted(filenames):
                        if fn.endswith((".py", ".ui", ".glade", ".gresource", ".blp")):
                            add(os.path.join(dirpath, fn))
                            n += 1
                            if n >= SCAN_FILES_MAX:
                                break
                    if n >= SCAN_FILES_MAX:
                        break
    return out[:SCAN_FILES_MAX]


def headerbar_evidence(pid, maps_text):
    """(mark, file) if the app's own files use a header bar, else None."""
    try:
        exe_path = os.readlink("/proc/%d/exe" % pid)
    except OSError:
        exe_path = ""
    try:
        with open("/proc/%d/cmdline" % pid, "rb") as f:
            cmdline = [a.decode("utf-8", "replace") for a in f.read().split(b"\0") if a]
    except OSError:
        cmdline = []
    budget = SCAN_TOTAL_MAX
    for path in app_files(pid, maps_text, exe_path, cmdline):
        mark, used = file_has_mark(path, budget)
        budget -= used
        if mark:
            return mark, path
        if budget <= 0:
            break
    return None


def ghostty_decoration(home):
    """The last `window-decoration` in ghostty's config (config.ghostty is read first, config after; later wins)."""
    val = None
    base = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(home, ".config"), "ghostty")
    for name in ("config.ghostty", "config"):
        try:
            with open(os.path.join(base, name), encoding="utf-8", errors="replace") as f:
                for line in f:
                    m = re.match(r"\s*window-decoration\s*=\s*(\S+)", line)
                    if m:
                        val = m.group(1).strip().strip('"').lower()
        except OSError:
            continue
    return val


ELECTRON_OWN = frozenset(("com.anthropic.claude", "claude", "claude-desktop", "cursor", "antigravity"))
ELECTRON_BARE = frozenset(("obsidian", "spotify", "signal", "element"))


def judge_wayland(cls, toolkit, home, evidence=None, exe=""):
    c = (cls or "").lower()
    # by its class, or by the program itself: ghostty started with its own `class`, or without a session bus
    # (then GTK names it "GTK Application"), is still ghostty and still reads the same config
    if c == "com.mitchellh.ghostty" or c == "ghostty" or exe == "ghostty":
        v = ghostty_decoration(home)
        if v == "client":
            return False, "ghostty: window-decoration = client (its own header bar)"
        return True, "ghostty: window-decoration = %s (no header bar)" % (v or "auto")
    if c in ("code", "code-oss", "codium", "vscodium", "code-url-handler", "code-oss-url-handler"):
        style = None
        for d in ("Code - OSS", "Code", "VSCodium"):
            try:
                with open(os.path.join(home, ".config", d, "User", "settings.json"), encoding="utf-8", errors="replace") as f:
                    m = re.search(r'"window\.titleBarStyle"\s*:\s*"(\w+)"', f.read())
                    if m:
                        style = m.group(1)
                        break
            except OSError:
                continue
        if style == "native":
            return True, "code: window.titleBarStyle = native"
        return False, "code: its own title bar"
    if c in ELECTRON_OWN:
        return False, "electron: draws its own title bar"
    if c in ELECTRON_BARE:
        return True, (toolkit or "electron") + ": bare electron app (no title bar of its own)"
    if toolkit == "electron":
        return False, "electron: draws its own title bar"
    if toolkit in ("libadwaita", "libhandy"):
        return False, toolkit + ": header-bar app"
    if toolkit in ("gtk3", "gtk4") and evidence:
        return False, "%s: the app sets its own header bar (%s in %s)" % (toolkit, evidence[0], os.path.basename(evidence[1]))
    return True, toolkit + ": no title bar of its own on this compositor"


def main(argv):
    if len(argv) >= 2 and argv[1] == "--selftest":
        return selftest()
    if len(argv) < 4:
        print(json.dumps({"bare": True, "why": "usage", "toolkit": ""}))
        return 2
    try:
        pid = int(argv[1])
    except ValueError:
        pid = 0
    cls, xw = argv[2], argv[3] == "1"
    title = argv[4] if len(argv) > 4 else ""
    home = os.environ.get("HOME") or os.path.expanduser("~")
    try:
        exe = os.path.basename(os.readlink("/proc/%d/exe" % pid)).lower()
    except OSError:
        exe = ""
    if xw:
        props = read_x11(pid, title)
        if props is None:
            # could not read the X server: say so, and fall back to "a real window wants a bar"
            bare, why = (bool(title.strip()), "x11: properties unreadable; " + ("has a title" if title.strip() else "no title"))
        else:
            bare, why = judge_x11(props)
        print(json.dumps({"bare": bare, "why": why, "toolkit": "x11", "exe": exe}))
        return 0
    maps = ""
    try:
        with open("/proc/%d/maps" % pid, encoding="utf-8", errors="replace") as f:
            maps = f.read()
    except OSError:
        maps = ""
    tk = toolkit_of(maps, exe) if maps else "unknown"
    ev = headerbar_evidence(pid, maps) if tk in ("gtk3", "gtk4") else None
    bare, why = judge_wayland(cls, tk, home, ev, exe)
    print(json.dumps({"bare": bare, "why": why, "toolkit": tk, "exe": exe}))
    return 0


def selftest():
    ok = True

    def check(name, got, want):
        nonlocal ok
        good = got == want
        ok = ok and good
        print(("PASS " if good else "FAIL ") + name + ("" if good else "  got %r want %r" % (got, want)))

    check("x11 plain window", judge_x11({"override": False, "types": ["_NET_WM_WINDOW_TYPE_NORMAL"], "motif": None, "gtk_extents": False})[0], True)
    check("x11 dialog", judge_x11({"override": False, "types": ["_NET_WM_WINDOW_TYPE_DIALOG"], "motif": None, "gtk_extents": False})[0], True)
    check("x11 override-redirect", judge_x11({"override": True, "types": [], "motif": None, "gtk_extents": False})[0], False)
    check("x11 popup menu", judge_x11({"override": False, "types": ["_NET_WM_WINDOW_TYPE_POPUP_MENU"], "motif": None, "gtk_extents": False})[0], False)
    check("x11 splash", judge_x11({"override": False, "types": ["_NET_WM_WINDOW_TYPE_SPLASH"], "motif": None, "gtk_extents": False})[0], False)
    check("x11 motif no decorations (Steam)", judge_x11({"override": False, "types": [], "motif": (2, 0), "gtk_extents": False})[0], False)
    check("x11 motif decorations on", judge_x11({"override": False, "types": [], "motif": (2, 1), "gtk_extents": False})[0], True)
    check("x11 motif flag not set", judge_x11({"override": False, "types": [], "motif": (1, 0), "gtk_extents": False})[0], True)
    check("x11 gtk csd", judge_x11({"override": False, "types": [], "motif": None, "gtk_extents": True})[0], False)
    m = lambda *libs: "\n".join("7f00-7f01 r-xp 0 0:0 0 /usr/lib/%s.so.0" % l for l in libs)
    check("toolkit adwaita", toolkit_of(m("libgtk-4", "libadwaita-1")), "libadwaita")
    check("toolkit handy", toolkit_of(m("libgtk-3", "libhandy-1")), "libhandy")
    check("toolkit qt6", toolkit_of(m("libQt6Gui", "libQt6Core")), "qt")
    check("toolkit gtk4", toolkit_of(m("libgtk-4", "libglib-2.0")), "gtk4")
    check("toolkit gtk3", toolkit_of(m("libgtk-3", "libgdk-3")), "gtk3")
    check("toolkit sdl", toolkit_of(m("libSDL2-2.0")), "sdl")
    check("toolkit electron", toolkit_of(m("libffmpeg"), "electron"), "electron")
    check("toolkit electron over gtk3 (exe)", toolkit_of(m("libgtk-3", "libffmpeg"), "electron"), "electron")
    check("toolkit electron over gtk3 (app.asar)", toolkit_of(m("libgtk-3", "libffmpeg") + "\n7f00-7f01 r--p 0 0:0 0 /opt/Claude/resources/app.asar", "claude-desktop"), "electron")
    check("toolkit electron over gtk3 (pak)", toolkit_of(m("libgtk-3", "libffmpeg") + "\n7f00-7f01 r--p 0 0:0 0 /usr/share/antigravity/chrome_100_percent.pak", "antigravity"), "electron")
    check("toolkit other", toolkit_of(m("libc")), "other")
    check("wayland adwaita app", judge_wayland("org.gnome.Nautilus", "libadwaita", "/nonexistent")[0], False)
    check("wayland claude desktop (electron)", judge_wayland("com.anthropic.Claude", "electron", "/nonexistent")[0], False)
    check("wayland claude desktop (gtk3)", judge_wayland("com.anthropic.Claude", "gtk3", "/nonexistent")[0], False)
    check("wayland electron csd app", judge_wayland("notion-app", "electron", "/nonexistent")[0], False)
    check("wayland bare electron app", judge_wayland("obsidian", "electron", "/nonexistent")[0], True)
    check("wayland qt app", judge_wayland("vlc", "qt", "/nonexistent")[0], True)
    check("wayland plain gtk4", judge_wayland("b3.alpha", "gtk4", "/nonexistent")[0], True)
    check("wayland sdl", judge_wayland("scrcpy", "sdl", "/nonexistent")[0], True)
    check("wayland gtk4 with a header bar", judge_wayland("org.example.App", "gtk4", "/nonexistent", ("set_titlebar", "/usr/bin/app"))[0], False)
    check("wayland gtk3 without", judge_wayland("org.example.App", "gtk3", "/nonexistent", None)[0], True)
    check("ghostty no config", judge_wayland("com.mitchellh.ghostty", "libadwaita", "/nonexistent")[0], True)
    import tempfile
    with tempfile.TemporaryDirectory() as t:
        os.makedirs(os.path.join(t, ".config", "ghostty"))
        old = os.environ.pop("XDG_CONFIG_HOME", None)
        try:
            p = os.path.join(t, ".config", "ghostty", "config")
            open(p, "w").write("font-size = 12\nwindow-decoration = false\n")
            check("ghostty decoration false", judge_wayland("com.mitchellh.ghostty", "libadwaita", t)[0], True)
            open(p, "w").write("window-decoration = client\n")
            check("ghostty decoration client", judge_wayland("com.mitchellh.ghostty", "libadwaita", t)[0], False)
            open(p, "w").write("window-decoration = server\n")
            check("ghostty decoration server", judge_wayland("com.mitchellh.ghostty", "libadwaita", t)[0], True)
            open(p, "w").write("window-decoration = false\n")
            check("ghostty by program, other class", judge_wayland("GTK Application", "libadwaita", t, None, "ghostty")[0], True)
            open(p, "w").write("window-decoration = client\n")
            check("ghostty by program, own bar", judge_wayland("my.term", "libadwaita", t, None, "ghostty")[0], False)
            check("other adwaita app by program", judge_wayland("GTK Application", "libadwaita", t, None, "nautilus")[0], False)
            os.makedirs(os.path.join(t, ".config", "Code - OSS", "User"))
            check("code default", judge_wayland("code-oss", "electron", t)[0], False)
            open(os.path.join(t, ".config", "Code - OSS", "User", "settings.json"), "w").write('{ "window.titleBarStyle": "native" }')
            check("code native", judge_wayland("code-oss", "electron", t)[0], True)
        finally:
            if old is not None:
                os.environ["XDG_CONFIG_HOME"] = old
        # the header-bar search, on a made-up Python app: launcher -> package -> a .ui file
        os.makedirs(os.path.join(t, "app", "demoapp"))
        launcher = os.path.join(t, "app", "demo")
        open(launcher, "w").write("#!/usr/bin/python3\nimport sys\nfrom demoapp import main\nmain.run()\n")
        open(os.path.join(t, "app", "demoapp", "__init__.py"), "w").write("")
        open(os.path.join(t, "app", "demoapp", "main.py"), "w").write("def run():\n    pass\n")
        files = app_files(os.getpid(), "", "/usr/bin/python3.13", ["python3", launcher])
        check("search: launcher and its package are found", sorted(os.path.basename(f) for f in files), ["__init__.py", "demo", "main.py"])
        check("search: no header bar", [file_has_mark(f, 10**9)[0] for f in files], [None, None, None])
        open(os.path.join(t, "app", "demoapp", "window.ui"), "w").write('<interface><object class="GtkHeader' + 'Bar" id="hb"/></interface>')
        files = app_files(os.getpid(), "", "/usr/bin/python3.13", ["python3", launcher])
        check("search: a header bar in a .ui file", any(file_has_mark(f, 10**9)[0] for f in files), True)
        elf = os.path.join(t, "plainbin")
        open(elf, "wb").write(b"\x7fELF" + b"\0" * 64 + b"gtk_window_present\0gtk_label_new\0")
        check("search: binary without", file_has_mark(elf, 10**9)[0], None)
        open(elf, "ab").write(b"gtk_window_set_" + b"titlebar\0")
        check("search: binary with", file_has_mark(elf, 10**9)[0], "gtk_window_set_titlebar")
    print("ALL PASS" if ok else "SOME FAILED")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
