#!/usr/bin/env python3
"""T-0137 (VER-0322 F1, F2, S1, S5): whatever was typed in the installer can be typed again where it is asked for.

Walks the installer the way people do: Back, Cancel, an install that fails, a second start, a layout nothing can use, a
helper that dies. At the disk page and at the password page it writes down what the live desktop types, and at the end it
asks GRUB's keyboard (US), the start-up image, the login screen and the new desktop whether they type the same.

Real here: the installer's own pages (InstallKeys.qml, in Qt off-screen), nyxus-install-keymap (follow and install, as
processes) and nyxus-greeter's layout block. Stand-ins: Hyprland's socket, and the installer around the pages, which
does what Calamares 3.4.2 does (ViewManager.cpp, keyboard/Config.cpp).

With NYXUS_CALAMARES=<folder of an unpacked calamares package> the same walks also run in the real Calamares, with the
real systemd-localed on a bus of its own, inside bwrap. Nothing here touches this computer's session, keyboard or /etc.
"""
import json, os, pathlib, re, shutil, socket, subprocess, sys, tempfile, threading, time

from concurrent.futures import ThreadPoolExecutor

import yaml

REPO = pathlib.Path(__file__).resolve().parent.parent
ROOTFS = REPO / "iso-builder/profile/airootfs"
TOOL = ROOTFS / "usr/local/bin/nyxus-install-keymap"
CAL = ROOTFS / "etc/calamares"
QML = next((q for q in ("/usr/lib/qt6/bin/qml", "/usr/bin/qml6") if os.access(q, os.X_OK)), "")
PAGES = ["welcome", "locale", "disk-keys", "partition", "keyboard", "password-keys", "users", "summary", "install", "finished"]
US = ("us", "", "")
INNER = "--inner" in sys.argv            # inside bwrap, with the real installer
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"), flush=True)
    bad += 0 if cond else 1


def text(p):
    return p.read_text(encoding="utf-8") if p.is_file() else ""


def until(what, want=True, secs=20.0):
    end = time.monotonic() + secs
    while (got := what()) != want and time.monotonic() < end:
        time.sleep(0.03)
    return got


def compiles(layout, variant="", options=""):
    return subprocess.run(["xkbcli", "compile-keymap", "--layout", layout, "--variant", variant, "--options", options],
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0


STUB = """import QtCore
import QtQuick
import io.calamares.ui 1.0
import io.calamares.core 1.0
import "file://@CAL@/nyxus"
Item {
    id: me
    width: 700; height: 520
    Settings { id: cmd; location: "file://@TMP@/cmd.ini" }
    Settings { id: seen; location: "file://@TMP@/seen.ini" }
    property string done: ""
    InstallKeys { id: disk; kind: "disk"; folder: "file://@RUN@/" }
    InstallKeys { id: pass; kind: "password"; folder: "file://@RUN@/" }
    Timer { interval: 40; repeat: true; running: true; onTriggered: {
        cmd.sync();
        const n = String(cmd.value("n", ""));
        if (n !== "" && n !== me.done) {
            me.done = n;
            Global.data = { keyboardLayout: String(cmd.value("layout", "")), keyboardVariant: String(cmd.value("variant", "")) };
            ViewManager.currentStepIndex = Number(cmd.value("step", 0));
            ViewManager.currentStepChanged();
        }
        seen.setValue("name", pass.bigName); seen.setValue("note", pass.note); seen.setValue("mixed", pass.mixed ? "1" : "0");
        seen.setValue("answered", pass.answered ? me.done : ""); seen.sync();
    } }
}
"""
# in the real installer: a page in the place of the disk page (a real one would look at this computer's disks), which
# presses the installer's own buttons
DRIVER = """import QtCore
import QtQuick
import io.calamares.ui 1.0
import io.calamares.core 1.0
Item {
    id: me
    Settings { id: cmd; location: "file://@TMP@/cmd.ini" }
    Settings { id: seen; location: "file://@TMP@/seen.ini" }
    property string done: ""
    Timer { interval: 40; repeat: true; running: true; onTriggered: {
        cmd.sync();
        const n = String(cmd.value("n", "")), act = String(cmd.value("act", ""));
        if (n !== "" && n !== me.done) {
            me.done = n;
            if (String(cmd.value("lang", "")) !== "") Global.insert("localeConf", { LANG: String(cmd.value("lang", "")) });
            if (act === "next") ViewManager.next(); else if (act === "back") ViewManager.back();
        }
        seen.setValue("step", ViewManager.currentStepIndex); seen.setValue("done", me.done);
        seen.setValue("gs", String(Global.value("keyboardLayout") || "")); seen.sync();
    } }
}
"""


class Bench:
    """One live stick: a Hyprland socket, the helper, and an installer that can be started more than once."""

    def __init__(self, tmp):
        self.tmp = tmp
        self.root = pathlib.Path("/") if INNER else tmp / "live"
        self.run = self.root / "run/nyxus-install-keymap"
        self.xorg = self.root / "etc/X11/xorg.conf.d/00-keyboard.conf"
        self.cfg = tmp / "cfg"
        self.run.mkdir(parents=True, exist_ok=True)
        self.xorg.parent.mkdir(parents=True, exist_ok=True)
        (self.cfg / "nyxus").mkdir(parents=True)
        self.xorg.write_text(text(ROOTFS / "etc/X11/xorg.conf.d/00-keyboard.conf"))
        self.hypr = {"kb_layout": "us", "kb_variant": "", "kb_options": ""}
        self.typed_with = []             # every keyboard the live desktop was given
        self.n = 0
        self.app = self.helper = None
        self.step = 0
        self.picked = ("", "")
        self.xdg = pathlib.Path(tempfile.mkdtemp(prefix="k", dir="/tmp"))          # short: a socket path has 107 bytes
        (self.xdg / "hypr/s").mkdir(parents=True)
        self.srv = socket.socket(socket.AF_UNIX)
        self.srv.bind(str(self.xdg / "hypr/s/.socket.sock"))
        self.srv.listen(16)
        threading.Thread(target=self.serve, daemon=True).start()
        self.start_helper()

    def serve(self):
        while True:
            try:
                c, _ = self.srv.accept()
            except OSError:
                return
            q = c.recv(65536).decode()
            if q.startswith("j/getoption input:"):
                try:
                    c.sendall(json.dumps({"str": self.hypr[q.split(":", 1)[1]] or "[[EMPTY]]"}).encode())
                except BrokenPipeError:             # the helper was killed while it asked
                    pass
            elif q.startswith("[[BATCH]]"):
                for cmd in q[9:].split(" ; "):
                    m = re.fullmatch(r"keyword input:(kb_\w+) (\S+)", cmd)
                    self.hypr[m.group(1)] = "" if m.group(2) == "[[EMPTY]]" else m.group(2)
                self.typed_with.append(self.live())
            c.close()

    # ── the helper ──
    def start_helper(self):
        env = {"PATH": "/usr/bin:/bin", "XDG_RUNTIME_DIR": str(self.xdg), "XDG_CONFIG_HOME": str(self.cfg)}
        if INNER:
            argv = ["python3", "-I", str(TOOL), "follow"]
        else:
            env["NYXUS_KEYMAP_ROOT"] = str(self.root)
            code = (f"import importlib.machinery as a, importlib.util as b, os, sys\nsys.dont_write_bytecode = True\n"
                    f"l = a.SourceFileLoader('k', {str(TOOL)!r}); m = b.module_from_spec(b.spec_from_loader('k', l)); l.exec_module(m)\n"
                    f"f = {str(self.tmp / 'installer')!r}\n"
                    f"m.installer = lambda: (open(f).read(), '1') if os.path.exists(f) else None\n"
                    f"m.started = lambda pid: '1' if os.path.exists(f) and open(f).read() == pid else None\nsys.exit(m.follow())\n")
            argv = ["python3", "-B", "-c", code]
        self.helper = subprocess.Popen(argv, env=env, stderr=open(self.tmp / "helper.log", "a"))

    def stop_helper(self):
        self.helper.kill()
        self.helper.wait()

    # ── the installer ──
    def send(self, **k):
        self.n += 1
        tmp = self.tmp / "cmd.new"
        tmp.write_text(f"[General]\nn={os.getpid()}-{self.n}\n" + "".join(f"{a}={b}\n" for a, b in k.items()))
        tmp.replace(self.tmp / "cmd.ini")

    def seen(self, key):
        m = re.search(rf"(?m)^{key}=(.*)$", text(self.tmp / "seen.ini"))
        return m.group(1).strip('"') if m else ""

    def open(self):
        self.step, self.picked = 0, ("", "")
        self.mark = None
        (self.tmp / "cmd.ini").unlink(missing_ok=True)
        (self.tmp / "seen.ini").unlink(missing_ok=True)
        env = {"PATH": "/usr/bin:/bin", "HOME": str(self.tmp), "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software",
               "LANG": "C.UTF-8", "XDG_RUNTIME_DIR": str(self.xdg), "QML_DISABLE_DISK_CACHE": "1",
               "QT_FORCE_STDERR_LOGGING": "1"}
        out = open(self.tmp / "installer.log", "a")
        if INNER:
            pkg = os.environ["NYXUS_CALAMARES"]
            env["LD_LIBRARY_PATH"] = pkg + "/usr/lib"
            self.app = subprocess.Popen([pkg + "/usr/bin/calamares", "-D8", "-c", str(self.tmp / "conf")], env=env, stdout=out, stderr=out)
            ok(until(lambda: self.seen("step"), "0", 60) == "0", "    the installer opens")
            return
        stub = self.tmp / "stub/io/calamares"
        if not stub.is_dir():
            for mod, name, body in (("ui", "ViewManager", "property int currentStepIndex: 0\n signal currentStepChanged()"),
                                    ("core", "Global", "property var data: ({})\n function value(k) { return data[k]; }")):
                (stub / mod).mkdir(parents=True)
                (stub / mod / "qmldir").write_text(f"module io.calamares.{mod}\nsingleton {name} 1.0 {name}.qml\n")
                (stub / mod / f"{name}.qml").write_text("pragma Singleton\nimport QtQuick\nQtObject {\n " + body + "\n}\n")
            (self.tmp / "main.qml").write_text(STUB.replace("@CAL@", str(CAL)).replace("@TMP@", str(self.tmp)).replace("@RUN@", str(self.run)))
        self.app = subprocess.Popen([QML, "-I", str(self.tmp / "stub"), str(self.tmp / "main.qml")], env=env, stdout=out, stderr=out)
        (self.tmp / "installer").write_text(str(self.app.pid))
        ok(until(lambda: self.seen("mixed"), "0", 60) == "0", "    the installer opens")        # a busy computer takes a while

    def close(self):
        """The window is gone and nothing was put back: an install that failed, or a Cancel before the keyboard page."""
        self.app.kill()
        self.app.wait()
        (self.tmp / "installer").unlink(missing_ok=True)

    def cancel(self):
        """Cancel gives systemd-localed the first layout back, but only from the keyboard page on (ViewManager::quit)."""
        if not INNER and self.step >= PAGES.index("keyboard") and self.first:
            self.xorg.write_text(self.first)
        self.close()

    def go(self, page, layout=None, variant=""):
        """Next or Back, page by page. A layout is picked when the keyboard page is open."""
        while PAGES[self.step] != page:
            fwd = self.step < PAGES.index(page)
            to = self.step + (1 if fwd else -1)
            if INNER:
                self.send(act="next" if fwd else "back", lang=f"xx_{layout.upper()}" if layout and PAGES[to] == "keyboard" else "")
                until(lambda: self.seen("step"), str(to))
                self.step = to
                if layout and PAGES[to] == "keyboard":
                    time.sleep(1.2)          # QApplication::keyboardInputInterval, then localed
                continue
            self.step = to
            if PAGES[to] == "keyboard":
                self.first = self.first if getattr(self, "first", None) and self.picked != ("", "") else text(self.xorg)
                if layout:
                    self.picked = (layout, variant)
                    # systemd-localed refuses what does not compile and keeps what it had
                    if compiles(layout, variant):
                        self.xorg.write_text('Section "InputClass"\n Option "XkbLayout" "%s"\n Option "XkbVariant" "%s"\nEndSection\n' % (layout, variant))
                elif self.picked == ("", ""):
                    # nothing picked: the page starts from what localed says
                    m = dict(re.findall(r'Option "Xkb(Layout|Variant)" "([^"]*)"', self.first))
                    self.picked = (m.get("Layout", "us"), m.get("Variant", ""))
            gs = self.picked if to != PAGES.index("keyboard") else getattr(self, "gs", ("", ""))
            self.gs = gs
            self.send(step=to, layout=gs[0], variant=gs[1])
            time.sleep(0.12)

    def live(self):
        return (self.hypr["kb_layout"], self.hypr["kb_variant"], self.hypr["kb_options"])

    def settled(self):
        """What is typed on this page, once the installer's page has had its answer (a quarter of a second at most). Both
        must be about this visit: the page's count of changes is in both files."""
        def told():
            said, got = (dict(re.findall(r'(?m)^(\w+)="?([^"\n]*)', text(self.run / f))) for f in ("page.ini", "now.ini"))
            return got.get("page") if all(said.get(k) and said[k] == got.get(k) for k in ("session", "turn", "page")) else None
        if self.helper.poll() is None:
            ok(until(told, PAGES[self.step], 30) == PAGES[self.step], f"    the helper knows the page ({PAGES[self.step]})", told())
        return self.live()

    def end(self):
        if self.app and self.app.poll() is None:
            self.close()
        self.stop_helper()
        self.srv.close()
        shutil.rmtree(self.xdg)


GREETER = re.search(r"(?ms)^_nyxus_login_keyboard\(\) \{.*?^\}\n_nyxus_login_keyboard\n", text(REPO / "bin/nyxus-greeter")).group(0)


def new_system(bench, vconsole="us"):
    r = bench.tmp / "target"
    shutil.rmtree(r, ignore_errors=True)
    for home in ("etc/skel", "home/anna"):
        c = r / home / ".config"
        (c / "nyxus").mkdir(parents=True)
        (c / "hypr/conf.d").mkdir(parents=True)
        (c / "hypr/conf.d/nyxus-machine.conf").write_text(text(REPO / "hypr/conf.d/nyxus-machine.conf"))
    (r / "etc/passwd").write_text(f"root:x:0:0::/root:/bin/bash\nanna:x:{os.getuid()}:{os.getgid()}::/home/anna:/bin/bash\n")
    (r / "etc/vconsole.conf").write_text(f"KEYMAP={vconsole}\n")
    return r


def finish(bench, vconsole="us"):
    """The install's own step; then (login screen, desktop, console) of the new system."""
    r = new_system(bench, vconsole)
    env = {"PATH": "/usr/bin:/bin"} | ({} if INNER else {"NYXUS_KEYMAP_ROOT": str(bench.root)})
    p = subprocess.run(["python3", "-I", str(TOOL), "install", "anna", str(r)], env=env, capture_output=True, text=True)
    code = "set +e\nLOG=/dev/null\n" + GREETER.replace("/etc/nyxus/login-keyboard.conf", str(r / "etc/nyxus/login-keyboard.conf")) \
        + 'printf "%s|%s|%s" "$XKB_DEFAULT_LAYOUT" "$XKB_DEFAULT_VARIANT" "$XKB_DEFAULT_OPTIONS"'
    out = subprocess.run(["bash", "-c", code], capture_output=True, text=True, env={"PATH": "/usr/bin:/bin"}).stdout
    login = tuple((out or "us||").split("|"))
    block = text(r / "home/anna/.config/hypr/conf.d/nyxus-machine.conf").split("# installer keyboard", 1)[1:]
    got = dict(re.findall(r"(?m)^\s+(kb_\w+) = (.*)$", block[0])) if block else {}
    desk = (got.get("kb_layout", "us"), got.get("kb_variant", ""), got.get("kb_options", ""))
    ok(p.returncode == 0, "    the install step works", p.stderr)
    return login, desk, text(r / "etc/vconsole.conf").strip()


def walk(tmp, name, steps, want):
    """steps(bench) yields nothing; it types where it says. want: the layout the password ends up with."""
    print(f"== {name}")
    b = Bench(pathlib.Path(tempfile.mkdtemp(dir=tmp)))
    if INNER:
        real_conf(b)
    typed = {"disk": [], "password": []}
    try:
        steps(b, lambda what: typed[what].append(b.settled()))
        ok(typed["disk"] and all(t == US for t in typed["disk"]), "    the disk passphrase is typed with US, as GRUB asks for it", typed["disk"])
        ok(typed["password"][-1:] == [want], f"    the password is typed with {'/'.join(filter(None, want))}", typed["password"])
        login, desk, console = finish(b, "us" if want == US else want[0])
        ok(login == typed["password"][-1], "    the login screen types the same", login)
        ok(desk == typed["password"][-1], "    the new desktop and its lock screen too", desk)
    finally:
        if bad:
            print(text(b.tmp / "helper.log")[-1500:], [ln for ln in text(b.tmp / "installer.log").splitlines() if "nyxus" in ln.lower() or "qml" in ln.lower()][-12:])
        b.end()


# ── the walks ───────────────────────────────────────────────────────────────────
def once(layout, variant=""):
    def f(b, type_):
        b.open(); b.go("partition"); type_("disk"); b.go("keyboard", layout, variant); b.go("users"); type_("password"); b.go("summary")
    return f


def failed_then_again(b, type_):                              # VER-0322 F1
    once("de")(b, type_); b.close(); b.open(); b.go("partition"); type_("disk")
    b.go("keyboard", "de" if INNER else None)                 # the real one starts from the language again, not from localed
    b.go("users"); type_("password")


def failed_then_other(b, type_):
    once("de")(b, type_); b.close(); b.open(); b.go("partition"); type_("disk"); b.go("keyboard", "fr"); b.go("users"); type_("password")


def back_to_the_disk(b, type_):
    once("de")(b, type_); b.go("partition"); type_("disk"); b.go("users"); type_("password")


def back_and_cancel(b, type_):                                # Cancel on the disk page: the keyboard page is not asked to undo
    b.open(); b.go("keyboard", "de"); b.go("partition"); type_("disk"); b.close()
    b.open(); b.go("partition"); type_("disk"); b.go("keyboard", "de"); b.go("users"); type_("password")


def cancel_late(b, type_):
    once("fr")(b, type_); b.cancel(); b.open(); b.go("partition"); type_("disk"); b.go("keyboard", "de"); b.go("users"); type_("password")


def guessed_then_custom(b, type_):                            # VER-0322 F2: localed refuses `custom` and keeps `de`
    b.open(); b.go("partition"); type_("disk"); b.go("keyboard", "de"); b.go("disk-keys"); b.go("keyboard", "custom")
    b.go("users"); type_("password")


def helper_dies(b, type_):                                    # after the keyboard was set; systemd starts it again
    b.open(); b.go("partition"); type_("disk"); b.go("keyboard", "de"); b.go("users"); b.settled()
    b.stop_helper(); n = len(b.typed_with); (b.run / "now.ini").unlink(); b.start_helper(); type_("password"); time.sleep(0.5)
    ok(b.typed_with[n:] == [], "    it goes on where it was, without another keyboard in between", b.typed_with[n:])


def helper_gone(b, type_):                                    # it never ran: nobody changes the live desktop
    b.stop_helper(); b.open(); b.go("partition"); type_("disk"); b.go("keyboard", "de"); b.go("users"); type_("password")


NP = ("us,np", "", "grp:alt_shift_toggle")
def helper_dies_between(b, type_):                            # it is away while one installer ends and the next one starts
    b.open(); b.go("keyboard", "de"); b.go("users"); b.settled(); b.stop_helper(); b.close(); b.start_helper()
    b.open(); b.go("partition"); type_("disk"); b.go("keyboard", "fr"); b.go("users"); type_("password")


WALKS = [("one clean run", once("de"), ("de", "", "")),
         ("the install fails, the installer is started again (F1)", failed_then_again, ("de", "", "")),
         ("the install fails, then another keyboard", failed_then_other, ("fr", "", "")),
         ("back to the disk page and on again", back_to_the_disk, ("de", "", "")),
         ("back to the disk page, Cancel, second start", back_and_cancel, ("de", "", "")),
         ("Cancel on the summary page, second start", cancel_late, ("de", "", "")),
         ("a guessed German keyboard, then `custom` (F2)", guessed_then_custom, US),
         ("a keyboard without a-z gets US beside it (S5)", once("np"), NP),
         ("the helper dies on the password page", helper_dies, ("de", "", "")),
         ("the helper dies between two installers", helper_dies_between, ("fr", "", "")),
         ("the helper never runs", helper_gone, US)]


def real_conf(b):
    """The image's own Calamares settings, without the pages and jobs that touch disks."""
    pkg = pathlib.Path(os.environ["NYXUS_CALAMARES"])
    c = b.tmp / "conf"
    (c / "modules").mkdir(parents=True)
    conf = yaml.safe_load(text(CAL / "settings.conf"))
    show = ["notesqml@driver" if s == "partition" else s for s in conf["sequence"][0]["show"]]
    conf["sequence"] = [{"show": show}, {"exec": ["shellprocess@nothing"]}, {"show": ["finished"]}]
    conf["instances"] = [i for i in conf["instances"] if i["module"] == "notesqml"] + [
        {"id": "driver", "module": "notesqml", "config": "driver.conf"}, {"id": "nothing", "module": "shellprocess", "config": "nothing.conf"}]
    conf["modules-search"] = [str(pkg / "usr/lib/calamares/modules")]
    (c / "settings.conf").write_text(yaml.safe_dump(conf, sort_keys=False))
    for f in (CAL / "modules").glob("*.conf"):
        shutil.copy(f, c / "modules")
    (c / "modules/welcome.conf").write_text("---\nrequirements: {requiredStorage: 0.1, requiredRam: 0.1, internetCheckUrl: '', check: [ram], required: []}\n")
    (c / "modules/driver.conf").write_text(f"---\nqmlSearch: both\nqmlFilename: {b.tmp}/driver.qml\n")
    (c / "modules/nothing.conf").write_text("---\ndontChroot: true\nscript: ['true']\n")
    (b.tmp / "driver.qml").write_text(DRIVER.replace("@TMP@", str(b.tmp)))
    shutil.copytree(REPO / "installer/calamares/branding", c / "branding")
    shutil.copytree(pkg / "usr/share/calamares/qml", c / "qml")


BUS = """<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>system</type><listen>unix:path=/run/dbus/system_bus_socket</listen><auth>EXTERNAL</auth><policy context="default">
<allow user="*"/><allow own="*"/><allow send_type="method_call"/><allow send_type="signal"/><allow send_requested_reply="true"/>
<allow receive_type="method_call"/><allow receive_type="signal"/><allow receive_type="method_return"/><allow receive_type="error"/></policy></busconfig>
"""


def side_by_side(commands):
    """The walks do not share anything, and most of a walk is waiting: four at a time."""
    with ThreadPoolExecutor(4) as pool:
        for r in pool.map(lambda c: subprocess.run(c, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=300), commands):
            print(r.stdout, end="")
            if r.returncode:
                ok(False, "a walk went wrong (above)", r.returncode)


def main():
    if "--walk" in sys.argv:
        i, tmp = sys.argv[-2:]
        walk(tmp, *WALKS[int(i)])
        sys.exit(1 if bad else 0)
    if INNER:
        os.makedirs("/run/dbus"); os.makedirs("/run/systemd/system"); os.makedirs("/run/archiso"); os.makedirs("/tmp/w")
        pathlib.Path("/tmp/bus.conf").write_text(BUS)
        subprocess.run(["dbus-daemon", "--config-file=/tmp/bus.conf", "--fork"], check=True)
        os.makedirs("/etc/X11/xorg.conf.d", exist_ok=True)
        pathlib.Path("/etc/X11/xorg.conf.d/00-keyboard.conf").write_text(text(ROOTFS / "etc/X11/xorg.conf.d/00-keyboard.conf"))
        subprocess.Popen(["/usr/lib/systemd/systemd-localed"], stderr=open("/tmp/localed.log", "w"))
        only = os.environ.get("WALK")
        for i, (name, steps, want) in enumerate(WALKS):
            if only in (None, str(i)):
                walk("/tmp/w", name + " [real Calamares]", steps, want)
        sys.exit(1 if bad else 0)

    # ── the page list in the QML is the installer's own order ───────────────────
    conf = yaml.safe_load(text(CAL / "settings.conf"))
    named = {"notesqml@diskkeys": "disk-keys", "notesqml@passwordkeys": "password-keys"}
    order = []
    for part in conf["sequence"]:
        order += [named.get(s, s) for s in part["show"]] if "show" in part else ["install"]
    m = re.search(r"readonly property var pages: \[(.*?)\]", text(CAL / "nyxus/InstallKeys.qml"), re.S)
    ok(m and re.findall(r'"([\w-]+)"', m.group(1)) == order == PAGES, "the pages in InstallKeys.qml are those of settings.conf, in that order", order)
    for i in ("diskkeys", "passwordkeys"):
        c = yaml.safe_load(text(CAL / f"modules/notesqml_{i}.conf"))
        ok(pathlib.Path(str(ROOTFS) + c["qmlFilename"]).is_file() and {"notes", "notes[es]", "notes[fr]"} <= set(c["qmlLabel"]), f"notesqml@{i}: its page is in the image")
    if not QML:
        print("SKIP the walks: no Qt 6 `qml` program on this computer")
        sys.exit(1 if bad else 0)

    tmp = tempfile.mkdtemp(prefix="t0137-walk-", dir=os.environ.get("TMPDIR"))
    side_by_side([[sys.executable, "-B", __file__, "--walk", str(i), tmp] for i in range(len(WALKS))])

    # ── what the password page says ─────────────────────────────────────────────
    print("== what the person is told")
    b = Bench(pathlib.Path(tempfile.mkdtemp(dir=tmp)))

    def told():
        until(lambda: b.seen("answered"), f"{os.getpid()}-{b.n}", 30)
        return b.seen("name"), b.seen("note"), b.seen("mixed")
    b.open(); b.go("keyboard", "de", "neo"); b.go("password-keys")
    ok(told() == ("German (Neo 2)", "", "0"), "the keyboard by its name, before the password", told())
    b.go("users"); b.settled(); time.sleep(0.4); b.go("password-keys")
    ok(told()[2] == "0", "going back without a change says nothing")
    b.go("keyboard", "fr"); b.go("password-keys")
    ok(told()[0] == "French" and told()[2] == "1", "a keyboard changed after the password was typed: type it again", told())
    b.go("keyboard", "np"); b.go("password-keys")
    ok(told()[0] == "English (US) + Nepali" and "Alt+Shift" in told()[1], "US beside a keyboard without a-z, with the keys that switch", told())
    b.go("keyboard", "custom"); b.go("password-keys")
    ok(told()[0] == "English (US)" and "cannot be used" in told()[1], "a keyboard nothing can use: it says US is typed", told())
    b.stop_helper(); b.close(); b.open(); b.go("password-keys")
    ok(until(lambda: "could not be set" in b.seen("note"), True, 20) is True and b.seen("name") == "English (US)", "without the helper it says US too", b.seen("note"))
    log = text(b.tmp / "installer.log")
    ok(not re.search(r"InstallKeys.qml:\d+.*(Error|undefined|not defined|Unable)", log), "the pages load without a complaint", log[-800:])
    b.start_helper(); b.end()

    # ── the start-up image ──────────────────────────────────────────────────────
    print("== the start-up image (S1)")
    steps = [s["command"] for s in yaml.safe_load(text(CAL / "modules/shellprocess_initramfs.conf"))["script"]]
    at = [next(i for i, s in enumerate(steps) if w in s) for w in ("nyxus-fde-wire", "nyxus-install-keymap initramfs", "mkinitcpio -P")]
    ok(at == sorted(at) and "||" not in steps[at[1]], "it is told after the unlock hook is in and before it is built; a failure stops the install", steps)
    for case, enc, crypttab, want in (("no encrypted disk", False, "", False), ("encrypted root", True, "luks-1 UUID=1 none\n", True),
                                      ("only /home encrypted", False, "# <name>\nluks-1 UUID=1 none luks\n", True)):
        r = pathlib.Path(tempfile.mkdtemp(dir=tmp))
        (r / "etc/mkinitcpio.conf.d").mkdir(parents=True)
        for f in ("mkinitcpio.conf", "mkinitcpio.conf.d/10-nyxus-plymouth.conf"):
            t = text(ROOTFS / "etc" / f)
            (r / "etc" / f).write_text(re.sub(r"(?m)^(HOOKS=.*) filesystems", r"\1 encrypt filesystems", t) if enc else t)
        (r / "etc/crypttab").write_text(crypttab)
        run = lambda: subprocess.run(["python3", "-I", str(TOOL), "initramfs"], env={"PATH": "/usr/bin:/bin", "NYXUS_KEYMAP_ROOT": str(r)}, capture_output=True, text=True)
        p = run()
        lines = [re.search(r"(?m)^HOOKS=\((.*)\)", text(r / "etc" / f)).group(1).split() for f in ("mkinitcpio.conf", "mkinitcpio.conf.d/10-nyxus-plymouth.conf")]
        good = all(("nyxus-us-passphrase" in h) == want for h in lines) and \
            all(h.index("nyxus-us-passphrase") > max(h.index("keymap"), h.index("plymouth")) for h in lines if want)
        ok(p.returncode == 0 and good, f"{case}: {'the hook goes in after keymap and plymouth' if want else 'nothing changes'}", (p.stderr, lines))
        once_ = [text(f) for f in sorted(r.rglob("*.conf"))]
        ok(run().returncode == 0 and once_ == [text(f) for f in sorted(r.rglob("*.conf"))], f"{case}: a second run changes nothing")
    hook = ROOTFS / "etc/initcpio/install/nyxus-us-passphrase"
    r = pathlib.Path(tempfile.mkdtemp(dir=tmp))
    (r / "etc").mkdir()
    (r / "keymap.bin").write_text("german"); (r / "etc/vconsole.conf").write_text("KEYMAP=de\nXKBLAYOUT=de\n")
    code = f'BUILDROOT={r}; add_file() {{ [[ -e "$BUILDROOT$2" ]] && return 1; cat > "$BUILDROOT$2"; }}; . {hook}; build'
    p = subprocess.run(["bash", "-c", code], capture_output=True, text=True)
    ok(p.returncode == 0 and not (r / "keymap.bin").exists() and text(r / "etc/vconsole.conf") == "KEYMAP=us\nXKBLAYOUT=us\n", "the hook puts US in, for the text prompt and the splash screen", p.stderr)
    shutil.rmtree(tmp)

    if os.environ.get("NYXUS_CALAMARES"):
        print("== the same walks in the real Calamares", flush=True)
        side_by_side([["bwrap", "--unshare-all", "--die-with-parent", "--uid", "0", "--gid", "0", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc",
                       "--tmpfs", "/run", "--tmpfs", "/tmp", "--tmpfs", "/etc/X11", "--tmpfs", "/etc/calamares", "--ro-bind", str(CAL / "nyxus"), "/etc/calamares/nyxus",
                       "--setenv", "WALK", str(i), sys.executable, "-B", str(pathlib.Path(__file__).resolve()), "--inner"] for i in range(len(WALKS))])
    else:
        print("SKIP the real Calamares: set NYXUS_CALAMARES to an unpacked package to run the walks in it too")
    print(f"\n{bad} failed" if bad else "\nall passed")
    sys.exit(1 if bad else 0)


main()
