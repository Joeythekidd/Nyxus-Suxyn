#!/usr/bin/env python3
"""T-0108, audit wave 1 pack 7.

  D13  nyxus-lock-weather            Earth pictures: hourly, conditional, never dark / on battery / metered
  F15  Viewer, files-io.py, Editor   big pictures are decoded at screen size; Find cannot freeze the editor
  F8   nm-agent.py, nyxus-vpn        Wi-Fi, 802.1X and VPN passwords are asked for in the shell
  F13  AccountPresets.js, mail-io.py sign-in texts that match what Mail can do; OAuth with PKCE
  E6   nyxus-hwsetup                 S0ix power management is offered only where the driver supports it

Nothing here talks to the internet, NetworkManager, the system bus or the live session.
Run: python tests/test_audit_pack_wave1_7.py [ClassName]
"""
import base64
import hashlib
import http.server
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
QS = ROOT / "quickshell"
REAL_CURL = shutil.which("curl")


def stub(folder: Path, name: str, text: str) -> None:
    f = folder / name
    f.write_text(text, encoding="utf-8")
    f.chmod(0o755)


def load(name: str):
    """A fresh copy of one of the shell's Python helpers."""
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(name.replace("-", "_") + "_t", QS / (name + ".py"))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


class Pictures(http.server.BaseHTTPRequestHandler):
    """Stands in for NOAA, NASA and Iowa State. `bodies` by path piece; every request is written down."""
    bodies, seen, version = {}, [], ["1"]

    def do_GET(self):
        self.seen.append((self.path, self.headers.get("If-None-Match"), self.headers.get("If-Modified-Since")))
        body = next((b for k, b in self.bodies.items() if k in self.path), None)
        if body is None:
            self.send_error(404)
            return
        tag = '"v%s"' % self.version[0]
        if self.headers.get("If-None-Match") == tag:
            self.send_response(304)
            self.end_headers()
            return
        self.send_response(200)
        self.send_header("ETag", tag)
        self.send_header("Last-Modified", "Tue, 22 Dec 2026 13:45:11 GMT")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_a):
        pass


class D13Earth(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from PIL import Image
        cls.dir = tempfile.TemporaryDirectory()
        big = Path(cls.dir.name) / "n0q.png"
        im = Image.new("P", (12200, 5400), 0)
        im.putpalette([v for i in range(256) for v in (i, 0, 0)])
        im.paste(165, (6100, 2700, 7100, 3700))          # (165 * 0.5 - 37.5) / 60 = 0.75 -> 191
        im.paste(85, (0, 299, 12200, 301))               # crosses the edge of a strip
        im.save(big)
        cls.radar = big.read_bytes() + b"\0" * 120000
        cls.jpg = b"\xff\xd8" + b"\0" * 500000
        cls.srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Pictures)
        threading.Thread(target=cls.srv.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.srv.shutdown()
        cls.srv.server_close()
        cls.dir.cleanup()

    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.home = Path(t.name)
        self.bin, self.psu, self.run_dir = self.home / "bin", self.home / "psu", self.home / "run"
        for d in (self.bin, self.psu, self.run_dir):
            d.mkdir()
        self.earth = self.home / ".cache/nyxus/lockearth"
        Pictures.seen.clear()
        Pictures.version[0] = "1"
        Pictures.bodies.clear()
        Pictures.bodies.update({"GEOCOLOR": self.jpg, "GetSnapshot": self.jpg, "n0q_0": self.radar})
        # the real curl, with every https host pointed at the server above
        stub(self.bin, "curl", '#!/usr/bin/env bash\na=()\nfor x in "$@"; do\n  [[ "$x" == https://* ]] && '
             'x="http://127.0.0.1:%d/${x#https://}"\n  a+=("$x")\ndone\nexec %s --noproxy "*" "${a[@]}"\n'
             % (self.srv.server_address[1], REAL_CURL))
        self.screens(True)
        self.metered(4)

    def screens(self, *on):
        stub(self.bin, "hyprctl", "#!/bin/sh\ncat <<'E'\n%s\nE\n"
             % json.dumps([{"name": "S%d" % i, "dpmsStatus": v} for i, v in enumerate(on)], indent=4))

    def metered(self, v):
        stub(self.bin, "busctl", "#!/bin/sh\necho 'u %d'\n" % v)

    def supply(self, name, **files):
        d = self.psu / name
        d.mkdir(exist_ok=True)
        for k, v in files.items():
            (d / k).write_text(str(v) + "\n")

    def env(self):
        return {"PYTHONDONTWRITEBYTECODE": "1", "PATH": "%s:/usr/bin:/bin" % self.bin, "HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.run_dir),
                "NYXUS_LOCKEARTH_PSU": str(self.psu), "NYXUS_QS_DIR": str(self.home / "none"), "LANG": "C.UTF-8"}

    def ask(self, verb="earth-now"):
        r = subprocess.run([str(ROOT / "bin/nyxus-lock-weather"), verb], env=self.env(), capture_output=True, text=True,
                           timeout=120)
        self.assertEqual(r.returncode, 0, r.stderr)      # 2 would make the lock screen ask for everything again
        self.assertEqual(r.stderr, "")
        got = [p for p, *_ in Pictures.seen]
        return got

    def age(self, what, seconds):
        f = self.earth / (".%s.asked" % what)
        f.write_text(" ".join(str(max(0, int(x) - seconds)) for x in f.read_text().split()) + "\n")

    def test_01_first_lock_brings_both_pictures(self):
        got = self.ask()
        self.assertEqual(len(got), 2, got)
        self.assertEqual((self.earth / "geo.jpg").read_bytes(), self.jpg)
        self.assertTrue((self.earth / "geo.time").read_text().startswith("fd "))
        self.assertEqual([f.name for f in self.earth.iterdir() if re.search(r"\.\w{6}$", f.name)
                          and not f.name.endswith(".asked")], [])

    def test_02_radar_picture_is_right(self):
        from PIL import Image
        self.ask()
        im = Image.open(self.earth / "rad.png")
        self.assertEqual((im.mode, im.size), ("L", (2440, 1080)))
        self.assertEqual(im.getpixel((1300, 600)), 191)
        self.assertEqual(im.getpixel((10, 10)), 0)
        self.assertGreater(im.getpixel((10, 59)) + im.getpixel((10, 60)), 0)

    def test_03_next_ticks_ask_nothing_for_an_hour(self):
        self.ask()
        for _ in range(3):
            self.assertEqual(len(self.ask()), 2)
        self.age("geo", 3000)
        self.assertEqual(len(self.ask()), 2)

    def test_04_after_an_hour_only_if_changed(self):
        self.ask()
        before = (self.earth / "rad.png").stat().st_mtime_ns
        self.age("geo", 3600)
        self.age("rad", 3600)
        self.ask()
        self.assertEqual(len(Pictures.seen), 4)
        for _path, tag, since in Pictures.seen[2:]:
            self.assertEqual((tag, since), ('"v1"', "Tue, 22 Dec 2026 13:45:11 GMT"))
        self.assertEqual((self.earth / "rad.png").stat().st_mtime_ns, before)   # the lock reads its age
        self.assertEqual((self.earth / "geo.jpg").read_bytes(), self.jpg)
        self.ask()
        self.assertEqual(len(Pictures.seen), 4)          # "not changed" counts as an answer

    def test_05_a_changed_picture_replaces_the_old_one(self):
        self.ask()
        Pictures.version[0] = "2"
        Pictures.bodies["GEOCOLOR"] = self.jpg + b"new"
        self.age("geo", 3600)
        self.ask()
        self.assertTrue((self.earth / "geo.jpg").read_bytes().endswith(b"new"))
        self.assertIn('"v2"', (self.earth / ".geo.jpg.from").read_text())

    def test_06_displays_off(self):
        self.screens(False, False)
        for verb in ("earth-now", "earth-ir", "earth"):
            self.assertEqual(self.ask(verb), [])
        self.screens(False, True)
        self.assertEqual(len(self.ask()), 2)

    def test_07_on_battery(self):
        self.supply("AC", type="Mains", online=0)
        self.supply("BAT1", type="Battery", status="Discharging")
        self.assertEqual(self.ask("earth"), [])
        self.supply("AC", online=1)
        self.assertEqual(len(self.ask()), 2)

    def test_08_a_mouse_battery_is_not_the_computer(self):
        self.supply("hidpp_battery_0", type="Battery", scope="Device", status="Discharging")
        self.assertEqual(len(self.ask()), 2)

    def test_09_metered(self):
        for v in (1, 3):
            self.metered(v)
            self.assertEqual(self.ask("earth"), [])
        for v in (0, 2):
            self.metered(v)
        self.assertEqual(len(self.ask()), 2)

    def test_10_unknown_is_not_a_reason(self):
        for n in ("hyprctl", "busctl"):
            stub(self.bin, n, "#!/bin/sh\nexit 1\n")
        self.assertEqual(len(self.ask()), 2)

    def test_11_two_screens_one_fetch(self):
        ps = [subprocess.Popen([str(ROOT / "bin/nyxus-lock-weather"), "earth-now"], env=self.env()) for _ in range(4)]
        self.assertEqual([p.wait(120) for p in ps], [0] * 4)
        self.assertEqual(len(Pictures.seen), 2)

    def test_12_failure_waits_half_an_hour_and_keeps_the_picture(self):
        self.ask("earth-ir")
        self.assertEqual(len(Pictures.seen), 1)
        old = (self.earth / "ir.jpg").read_bytes()
        Pictures.bodies.pop("GetSnapshot")
        self.age("ir", 3600)
        n = len(self.ask("earth-ir"))
        self.assertGreater(n, 1)
        self.assertEqual(len(self.ask("earth-ir")), n)
        self.age("ir", 1800)
        self.assertGreater(len(self.ask("earth-ir")), n)
        self.assertEqual((self.earth / "ir.jpg").read_bytes(), old)

    def test_13_blank_frame_is_refused(self):
        Pictures.bodies["GEOCOLOR"] = b"\xff\xd8" + b"\0" * 22800
        self.ask()
        self.assertFalse((self.earth / "geo.jpg").exists())
        self.assertFalse((self.earth / ".geo.jpg.from").exists())

    def test_14_temporary_files_go_by_age(self):
        self.earth.mkdir(parents=True)
        old, new, mine = self.earth / ".ir.jpg.abcdef", self.earth / ".geo.jpg.ghijkl", self.earth / ".notes.abcdef"
        for f in (old, new, mine):
            f.write_bytes(b"x")
        for f in (old, mine):
            os.utime(f, (time.time() - 7200,) * 2)
        self.ask()
        self.assertEqual((old.exists(), new.exists(), mine.exists()), (False, True, True))

    def test_15_clock_put_back(self):
        self.earth.mkdir(parents=True)
        (self.earth / ".geo.asked").write_text("99999999999 99999999999\n")
        (self.earth / ".rad.asked").write_text("rubbish; x\n")
        self.assertEqual(len(self.ask()), 2)

    def test_16_privacy_names_every_host(self):
        page = (QS / "SetPagePrivacy.qml").read_text(encoding="utf-8")
        code = "\n".join(x for x in (ROOT / "bin/nyxus-lock-weather").read_text(encoding="utf-8").splitlines()
                         if not x.lstrip().startswith("#"))
        hosts = set(re.findall(r'(?:GIBS|EARTH)_\w+="https://([^/"]+)', code))
        self.assertEqual(len(hosts), 4)
        for h in hosts:
            self.assertIn(h, page)


def between(text: str, a: str, b: str) -> str:
    i = text.index(a)
    return text[i:text.index(b, i)]


class F15Pictures(unittest.TestCase):
    """The viewer's own sizing code and its own Image, cut out of Viewer.qml and run by Qt."""
    QML = "/usr/lib/qt6/bin/qml"

    @classmethod
    def setUpClass(cls):
        cls.t = tempfile.TemporaryDirectory()
        d = cls.d = Path(cls.t.name)
        for args in (["-size", "300x200", "xc:red", "small.png"], ["-size", "5000x3000", "xc:blue", "big.png"],
                     ["-size", "9000x9000", "xc:green", "huge.png"],
                     ["-size", "5000x3000", "xc:blue", "-orient", "RightTop", "turned.jpg"]):
            subprocess.run(["magick", *args], cwd=d, check=True)
        from PIL import Image
        ex = Image.Exif()
        ex[0x0112] = 6
        Image.new("RGB", (5000, 3000), (0, 0, 200)).save(d / "turned.jpg", exif=ex)
        (d / "small.svg").write_text('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"/>')
        src = (QS / "Viewer.qml").read_text(encoding="utf-8")
        logic = between(src, "    readonly property int viewCap", "    property var thumbs: ({})")
        logic = logic.replace("keyHost.Screen.devicePixelRatio", "1")
        image = between(src, "                                id: pic\n", "                                transform: Scale {")
        ready = between(src, "                                onStatusChanged: {\n                                    if (status === Image.Ready) { win.size",
                        "                            }\n                        }\n                    }")
        cls.run_qml = """import QtQuick
Item { id: win; width: 800; height: 600
    property string shown; property int imgW: 0; property int imgH: 0; property real curScale: 1
    property string loadError; property string said
    property string zoom: "fit"
    readonly property real fitScale: win.imgW > 0 && win.imgH > 0 ? Math.min(1, 800 / win.imgW, 600 / win.imgH) : 1
    function say(t) { win.said = t; }
    Item { id: stage; anchors.fill: parent }
    QtObject { id: statProc; property bool running: true }
%s
    Item { id: turnBox; width: 100; height: 100
        Image {
%s
%s
        }
    }
    property var cases: %s
    property int at: 0
    function row(what) { var c = cases[at]; console.warn("ROW " + JSON.stringify([c[0], what, imgW, imgH, pic.implicitWidth, pic.implicitHeight, loadError.length > 0, said.length > 0])); }
    function start() {
        var c = cases[at];
        fullRes = false; fullFailed = false; loadError = ""; said = ""; imgW = 0; imgH = 0; curScale = Qt.binding(function () { return win.fitScale; });
        statProc.running = true; shown = c[0]; stat.restart(); fit.restart(); full.restart();
    }
    Timer { id: stat; interval: 150; onTriggered: { var c = win.cases[win.at]; statProc.running = false; if (c[1]) win.setSize(c[1], c[2]); else if (pic.status === Image.Ready) win.sizeFromPic(); } }
    Timer { id: fit; interval: 900; onTriggered: { win.row("fit"); win.curScale = 1; } }
    Timer { id: full; interval: 1800; onTriggered: { win.row("full"); if (++win.at >= win.cases.length) Qt.quit(); else win.start(); } }
    Component.onCompleted: start()
}
""" % (logic, image, ready, json.dumps([["small.png", 300, 200], ["big.png", 5000, 3000], ["turned.jpg", 5000, 3000],
                                         ["small.svg", 48, 48], ["huge.png", 9000, 9000], ["big.png", 0, 0]]))
        (d / "t.qml").write_text(cls.run_qml, encoding="utf-8")
        r = subprocess.run([cls.QML, "t.qml"], cwd=d, capture_output=True, text=True, timeout=60,
                           env={"PYTHONDONTWRITEBYTECODE": "1", "PATH": "/usr/bin:/bin", "HOME": str(d), "QT_QPA_PLATFORM": "offscreen", "LANG": "C.UTF-8",
                                "QT_FORCE_STDERR_LOGGING": "1"})
        cls.log = r.stderr
        cls.rows = [json.loads(x.split("ROW ", 1)[1]) for x in r.stderr.splitlines() if "ROW " in x]

    @classmethod
    def tearDownClass(cls):
        cls.t.cleanup()

    def got(self, i, what):
        self.assertEqual(len(self.rows), 12, self.log)
        return next(r[2:] for r in self.rows[2 * i:2 * i + 2] if r[1] == what)

    def test_01_small_is_not_enlarged(self):
        self.assertEqual(self.got(0, "fit"), [300, 200, 300, 200, False, False])

    def test_02_big_is_capped_until_zoomed(self):
        self.assertEqual(self.got(1, "fit"), [5000, 3000, 1024, 614, False, False])
        self.assertEqual(self.got(1, "full"), [5000, 3000, 5000, 3000, False, False])

    def test_03_a_turned_photo_keeps_its_shape(self):
        self.assertEqual(self.got(2, "fit"), [3000, 5000, 614, 1024, False, False])

    def test_04_a_drawing_keeps_its_own_size(self):
        self.assertEqual(self.got(3, "full"), [24, 24, 24, 24, False, False])

    def test_05_too_big_to_open_says_so_once(self):
        self.assertEqual(self.got(4, "full"), [9000, 9000, 0, 0, True, False])

    def test_06_size_unknown_reads_the_file(self):
        self.assertEqual(self.got(5, "full"), [5000, 3000, 5000, 3000, False, False])


class F15Previews(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.home = Path(t.name)
        self.cache = self.home / "cache/nyxus-files/preview"

    def io(self, *a, code=None):
        env = {"PYTHONDONTWRITEBYTECODE": "1", "PATH": "/usr/bin:/bin", "HOME": str(self.home), "XDG_CACHE_HOME": str(self.home / "cache"), "LANG": "C.UTF-8"}
        argv = [sys.executable, str(QS / "files-io.py"), *a] if code is None else \
            [sys.executable, "-c", "import importlib.util as u,sys\ns=u.spec_from_file_location('f',%r)\nf=u.module_from_spec(s)\n"
             "s.loader.exec_module(f)\n%s" % (str(QS / "files-io.py"), code)]
        r = subprocess.run(argv, env=env, capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout) if code is None else r.stdout

    def test_01_never_the_original(self):
        from PIL import Image
        for name, size in (("a.png", (3000, 1500)), ("b.jpg", (300, 200)), ("c.gif", (20, 10)), ("d.webp", (1600, 1600))):
            p = self.home / name
            Image.new("RGB", size, (9, 9, 9)).save(p)
            for op in ("preview", "info"):
                j = self.io(op, str(p))
                self.assertEqual(j.get("previewKind", j.get("kind")), "image")
                self.assertTrue(j["src"].startswith(str(self.cache)), j["src"])
                with Image.open(j["src"]) as im:
                    k = min(1, 1400 / max(size))
                    self.assertEqual((im.format, im.size), ("PNG", (round(size[0] * k), round(size[1] * k))))
        self.assertEqual(self.io("info", str(self.home / "a.png"))["dims"], "3000 × 1500")

    def test_02_not_a_picture(self):
        (self.home / "x.png").write_bytes(b"\x89PNG\r\n\x1a\nrubbish")
        j = self.io("preview", str(self.home / "x.png"))
        self.assertEqual((j["kind"], j["src"]), ("none", ""))
        self.assertTrue(j["note"])
        self.assertEqual([f.name for f in self.cache.iterdir()], [])

    def test_03_the_cache_stays_small(self):
        self.cache.mkdir(parents=True)
        for i in range(6):
            f = self.cache / ("%032x.png" % i)
            f.write_bytes(b"x" * 1000)
            os.utime(f, (1000 + i,) * 2)
        (self.cache / "keep.txt").write_bytes(b"y" * 9000)
        self.io(code="f.PREVIEW_CACHE_BYTES = 3500\nf._preview_prune(f.PREVIEW_DIR / ('%032x.png' % 0))")
        self.assertEqual(sorted(f.name[-6:] for f in self.cache.iterdir()), ["00.png", "04.png", "05.png", "ep.txt"])


class F15Find(unittest.TestCase):
    def js(self, body):
        src = (QS / "EditorFind.js").read_text(encoding="utf-8")
        r = subprocess.run(["node", "-"], input=src + "\nfunction go(o){return answer(Object.assign({id:1,flags:'gm',limit:20000,"
                           "ms:1000,rep:null},o),Date.now)}\nconsole.log(JSON.stringify((function(){%s})()))" % body,
                           capture_output=True, text=True, timeout=30)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)

    def test_01_pieces_find_the_same_as_the_whole(self):
        self.assertEqual(self.js(r"""
            var t='',s=7; for(var i=0;i<6000;i++){s=(s*1103515245+12345)&0x7fffffff;t+='ab1 _\n\nx.'.charAt((s>>8)%9)+((s>>4)%5?'':'foo');}
            var bad=[],ps=['foo','^a','b$','\\bfoo\\b','[a-f]+','^','(a|b)\\1','f(oo)?','a.b','\\S+$','^\\w+','$','\\d(?=f)'];
            ps.forEach(function(p){ ['gm','gim'].forEach(function(fl){
                if(crossesLines(p)) bad.push('whole:'+p);
                var r=go({text:t,src:p,flags:fl,limit:1e6}),w=[],re=new RegExp(p,fl),m;
                while((m=re.exec(t))!==null){ if(!m[0].length){re.lastIndex++;continue;} w.push(m.index,m.index+m[0].length); }
                if(JSON.stringify(w)!==JSON.stringify(r.at)) bad.push(p);
                if(p==='foo'&&w.length<100) bad.push('thin'); }); });
            return bad;"""), [])

    def test_02_patterns_over_line_ends(self):
        self.assertEqual(self.js(r"""return ['a\\nb','a\\sb','[^x]','\\W','\\D','(?<=a)b','a\nb','\\x0a','[\\s\\S]'].map(crossesLines)"""),
                         [True] * 9)
        self.assertEqual(self.js(r"""return go({text:'one\ntwo\n'+'x'.repeat(9000)+'\nend',src:'x\\nend'}).at"""), [9007, 9012])

    def test_03_limit_and_time(self):
        self.assertEqual(self.js("var r=go({text:'a'.repeat(50),src:'a',limit:7});return [r.at.length,r.more]"), [14, True])
        self.assertEqual(self.js(r"""var n=0,r=answer({id:1,flags:'gm',limit:1e6,ms:50,rep:null,src:'a',text:'a\n'.repeat(1e5)},
                                     function(){return n++});return [r.more,r.at.length<200]"""), [True, True])

    def test_04_replace(self):
        self.assertEqual(self.js(r"""var r=go({text:'x foo\nfoo y',src:'(f)(oo)$|^(f)oo',rep:'<$2$1$3>'});return [r.a,r.b,r.span]"""),
                         [2, 9, "<oof>\n<f>"])
        # the same as String.replace, also where a match depends on what is around it
        self.assertEqual(self.js(r"""var t='ab ac xab\nab$ 12-34',bad=[];
            [['a(?=b)','[$&]'],['\\Bab','$$1'],['(a)(b)','$2$1$3$12$0'],['(\\d+)-(\\d+)','$02/$01'],['(?<k>a)c','$<k>$<z>!'],['a','$<k>'],['a|(x)','<$1>'],['b$','']]
            .forEach(function(c){var r=go({text:t,src:c[0],rep:c[1]}),w=t.replace(new RegExp(c[0],'gm'),c[1]);
                if(t.slice(0,r.a)+r.span+t.slice(r.b)!==w) bad.push([c,r.span,w]);});return bad"""), [])
        self.assertIsNone(self.js("return go({text:'x',src:'q',rep:'z'}).span"))

    def test_05_editor_never_runs_a_typed_pattern_itself(self):
        ed = (QS / "Editor.qml").read_text(encoding="utf-8")
        run = between(ed, "    function runFind(", "    function found(")
        self.assertLess(run.index("if (re && win.findRegex)"), run.index("re.exec("))
        self.assertIn("return;", run[run.index("if (re && win.findRegex)"):run.index("re.exec(")])
        rep = between(ed, "    function replaceAll()", "    function openFind(")
        self.assertLess(rep.index("if (win.findRegex)"), rep.index(".replace(re,"))

    def replacing(self, steps, text="cat cat cat", query="cat", rep="cat!"):
        """The Editor's own find and replace code with a worker that answers only when the test says `answers()`."""
        ed = (QS / "Editor.qml").read_text(encoding="utf-8")
        fns = between(ed, "    function findRe()", "    // F15: plain text") + between(ed, "    function runFind(", "    function openFind(")
        names = re.findall(r"^    function (\w+)\(", fns, re.M)
        ask = between(ed, "        function ask(m, done)", "        onMessage: function (r) {")
        got = between(ed, "        onMessage: function (r) {", "    Timer { id: finderSlow").split("onMessage:", 1)[1].strip()
        self.assertTrue(got.endswith("}\n    }"), got)
        return self.js("""
            function qsTr(s) { return s; }
            String.prototype.arg = function (v) { return this.replace(/%%\\d/, v); };
            var doc = %s, sel = [0, 0], sent = [], finderSlow = { restart: function () {}, stop: function () {} };
            var pane = { readOnly: false, text: function () { return doc; }, part: function (a, b) { return doc.substring(a, b); }, caret: function () { return sel[1]; },
                selStart: function () { return sel[0]; }, selEnd: function () { return sel[1]; }, paintMatches: function () {},
                selectRange: function (a, b) { sel = [a, b]; },
                replaceRange: function (a, b, s) { doc = doc.slice(0, a) + s + doc.slice(b); sel = [a, a + s.length]; } };
            var win = { cur: pane, matches: [], matchAt: -1, findSeq: 0, findTab: null, findError: "", findCase: true, findWord: false,
                findRegex: true, findQuery: %s, replaceText: %s, said: "", say: function (t) { win.said = t; } };
            var finder = { now: null, next: null, slow: false, sendMessage: function (m) { sent.push(m); } };
            %s
            finder.ask = ask;
            var onMessage = %s;
            %s
            function answers() { while (sent.length) onMessage(answer(sent.shift(), Date.now)); }
            win.runFind(true); answers();
            %s""" % (json.dumps(text), json.dumps(query), json.dumps(rep), ask, got[:got.rindex("}")].strip(),
                     fns + "".join("win.%s = %s;" % (n, n) for n in names), steps))

    def test_06_replace_twice_before_the_worker_answers(self):
        once = self.replacing("win.replaceOne(); var early = [doc, win.matches.length, win.matchAt]; answers(); return [early, doc, sel]")
        self.assertEqual(once, [["cat! cat cat", 0, -1], "cat! cat cat", [5, 8]])
        # was "cat!! cat cat": the second press used the old place. Now it goes on to the next match and changes nothing twice
        twice = self.replacing("win.replaceOne(); win.replaceOne(); win.replaceOne(); answers(); var a = [doc, sel]; win.replaceOne(); answers(); return [a, doc, sel]")
        self.assertEqual(twice, [["cat! cat cat", [5, 8]], "cat! cat! cat", [10, 13]])
        # a shorter text and one that holds the match again
        self.assertEqual(self.replacing("win.replaceOne(); win.replaceOne(); answers(); return [doc, sel]", rep="xcat"), ["xcat cat cat", [5, 8]])
        self.assertEqual(self.replacing("win.replaceOne(); win.replaceOne(); answers(); return [doc, sel]", rep=""), [" cat cat", [1, 4]])

    def test_07_replace_right_after_replace_all(self):
        self.assertEqual(self.replacing("win.replaceAll(); answers1(); win.replaceOne(); answers(); return doc;"
                                        "function answers1() { onMessage(answer(sent.shift(), Date.now)); }"), "cat! cat! cat!")


def fake_nm(addr: str) -> None:
    """A stand-in NetworkManager: takes the agent, then calls it as told on stdin and prints what came back."""
    import dbus
    import dbus.mainloop.glib
    import dbus.service
    from gi.repository import GLib
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus, loop = dbus.bus.BusConnection(addr), GLib.MainLoop()
    nm, stranger, agents = "org.freedesktop.NetworkManager", dbus.bus.BusConnection(addr), []

    def say(**o):
        print(json.dumps(o), flush=True)

    class Manager(dbus.service.Object):
        @dbus.service.method(nm + ".AgentManager", in_signature="su", sender_keyword="sender")
        def RegisterWithCapabilities(self, name, caps, sender=None):
            agents.append(sender)
            say(ev="registered", name=str(name), caps=int(caps))

        @dbus.service.method(nm + ".AgentManager", in_signature="")
        def Unregister(self):
            say(ev="unregistered")

    def wrap(v):
        if isinstance(v, dict):
            return dbus.Dictionary({k: str(x) for k, x in v.items()}, signature="ss", variant_level=1)
        if isinstance(v, list):
            return dbus.Array(v, signature="y" if v and isinstance(v[0], int) else "s", variant_level=1)
        return dbus.UInt32(v, variant_level=1) if isinstance(v, int) else dbus.String(v, variant_level=1)

    def plain(v):
        return {str(k): plain(x) for k, x in v.items()} if isinstance(v, dict) else str(v)

    def on_line(fd, cond):
        line = sys.stdin.readline()
        if not line:
            loop.quit()
            return False
        c = json.loads(line)
        conn = dbus.Dictionary({s: dbus.Dictionary({k: wrap(v) for k, v in d.items()}, signature="sv")
                                for s, d in c.get("conn", {}).items()}, signature="sa{sv}")
        ag = dbus.Interface((stranger if c.get("stranger") else bus).get_object(
            agents[-1], "/org/freedesktop/NetworkManager/SecretAgent", introspect=False), nm + ".SecretAgent")
        path, tag = dbus.ObjectPath(c.get("path", "/c/1")), c["tag"]
        kw = {"reply_handler": lambda *a: say(ev="reply", tag=tag, value=plain(a[0]) if a else None),
              "error_handler": lambda e: say(ev="error", tag=tag, name=e.get_dbus_name().rsplit(".", 1)[-1]), "timeout": 30}
        if c["call"] == "GetSecrets":
            ag.GetSecrets(conn, path, c["setting"], dbus.Array(c.get("hints", []), signature="s"), dbus.UInt32(c["flags"]), **kw)
        elif c["call"] == "CancelGetSecrets":
            ag.CancelGetSecrets(path, c["setting"], **kw)
        else:
            getattr(ag, c["call"])(conn, path, **kw)
        return True

    Manager(bus, "/org/freedesktop/NetworkManager/AgentManager")
    bus.request_name(nm)
    GLib.io_add_watch(sys.stdin, GLib.IO_IN | GLib.IO_HUP, on_line)
    say(ev="up")
    loop.run()


class Lines:
    """A child process that speaks JSON lines."""
    def __init__(self, argv, env):
        self.p = subprocess.Popen(argv, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        self.log, self.raw = [], ""
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        for line in self.p.stdout:
            self.raw += line
            self.log.append(json.loads(line))

    def send(self, **o):
        self.p.stdin.write(json.dumps(o) + "\n")
        self.p.stdin.flush()

    def take(self, secs=8, **want):
        end = time.time() + secs
        while time.time() < end:
            for i, o in enumerate(self.log):
                if all(o.get(k) == v for k, v in want.items()):
                    return self.log.pop(i)
            time.sleep(0.01)
        raise AssertionError("no %s; have %s" % (want, self.log[-5:]))

    def stop(self):
        self.p.stdin.close()
        try:
            self.p.wait(5)
        except subprocess.TimeoutExpired:
            self.p.kill()
        self.p.stdout.close()


class PrivateBus(unittest.TestCase):
    TIMEOUT = "20"

    @classmethod
    def setUpClass(cls):
        cls.t = tempfile.TemporaryDirectory()
        cls.d = Path(cls.t.name)
        cls.addr = "unix:path=%s/bus" % cls.d
        cls.bus = subprocess.Popen(["dbus-daemon", "--session", "--nofork", "--address=" + cls.addr],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(200):
            if (cls.d / "bus").exists():
                break
            time.sleep(0.02)
        (cls.d / "bin").mkdir()
        stub(cls.d / "bin", "secret-tool", '''#!/usr/bin/env python3
import json, os, sys
f = os.environ["RING"]; d = json.load(open(f)) if os.path.exists(f) else {}
a = [x for x in sys.argv[2:] if not x.startswith("--")]; at = dict(zip(a[::2], a[1::2])); key = "|".join(at.get(k, "") for k in ("connection-uuid", "setting-name", "setting-key"))
if sys.argv[1] == "store": d[key] = sys.stdin.read()
elif sys.argv[1] == "clear": d = {k: v for k, v in d.items() if not k.startswith(key.split("|")[0] + "|")}
else:
    sys.stdout.write(d.get(key, "")); sys.exit(0 if key in d else 1)
json.dump(d, open(f + ".n", "w")); os.replace(f + ".n", f)
''')

    @classmethod
    def tearDownClass(cls):
        cls.bus.terminate()
        cls.bus.wait()
        cls.t.cleanup()

    def setUp(self):
        self.ring = self.d / ("ring-" + self.id().rsplit(".", 1)[-1])
        self.env = {"PYTHONDONTWRITEBYTECODE": "1", "PATH": "%s:/usr/bin:/bin" % (self.d / "bin"), "HOME": str(self.d), "LANG": "C.UTF-8", "RING": str(self.ring),
                    "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent",
                    "NYXUS_NM_AGENT_BUS": self.addr, "NYXUS_NM_AGENT_TIMEOUT": self.TIMEOUT}
        self.nm = Lines([sys.executable, __file__, "--fake-nm", self.addr], self.env)
        self.addCleanup(self.nm.stop)
        self.nm.take(ev="up")

    def get(self, setting, conn, flags=5, tag="t", **kw):
        conn = {"connection": {"id": "Home", "uuid": "u-1", "type": "x"}, **conn}
        self.nm.send(call="GetSecrets", setting=setting, conn=conn, flags=flags, tag=tag, **kw)


class F8Agent(PrivateBus):
    WIFI = {"802-11-wireless": {"ssid": list("Café".encode())}, "802-11-wireless-security": {"key-mgmt": "wpa-psk"}}

    def setUp(self):
        super().setUp()
        self.agent = Lines([sys.executable, str(QS / "nm-agent.py")], self.env)
        self.addCleanup(self.agent.stop)
        r = self.nm.take(ev="registered")
        self.assertEqual((r["name"], r["caps"]), ("org.nyxus.NmAgent", 1))
        self.agent.take(ev="status", registered=True)

    def vpn(self, data, **kw):
        self.get("vpn", {"vpn": {"service-type": "org.freedesktop.NetworkManager.openvpn", "data": data, **kw.pop("more", {})}}, **kw)

    def test_01_wifi_password(self):
        self.get("802-11-wireless-security", self.WIFI, flags=7)
        r = self.agent.take(ev="request")
        self.assertEqual((r["kind"], r["name"], r["again"], r["started"], r["remember"]), ("wifi", "Café", True, True, "profile"))
        self.assertEqual(r["fields"], [{"key": "psk", "label": "wifi", "echo": False}])
        for bad, why in (("", "empty"), ("seven77", "short"), ("x" * 64, "long")):
            self.agent.send(cmd="answer", id=r["id"], values={"psk": bad})
            self.assertEqual(self.agent.take(ev="refused")["why"], why)
        self.agent.send(cmd="answer", id=r["id"], values={"psk": "topsecret-1"})
        self.assertEqual(self.nm.take(tag="t"), {"ev": "reply", "tag": "t", "value": {"802-11-wireless-security": {"psk": "topsecret-1"}}})
        self.agent.take(ev="done", result="accepted")
        self.assertNotIn("topsecret", self.agent.raw)
        self.assertFalse(self.ring.exists())                # the profile keeps it, not the keyring

    def test_02_wpa3_takes_a_short_one(self):
        self.get("802-11-wireless-security", {**self.WIFI, "802-11-wireless-security": {"key-mgmt": "sae"}}, flags=1)
        r = self.agent.take(ev="request")
        self.assertFalse(r["started"])                      # an automatic connection
        self.agent.send(cmd="answer", id=r["id"], values={"psk": "abc"})
        self.nm.take(ev="reply")

    def test_03_never_asks_when_it_may_not(self):
        self.get("802-11-wireless-security", self.WIFI, flags=4)
        self.assertEqual(self.nm.take(tag="t")["name"], "NoSecrets")
        self.assertNotIn("request", self.agent.raw)

    def test_04_cancel_and_stop(self):
        self.get("802-11-wireless-security", self.WIFI)
        self.agent.send(cmd="reject", id=self.agent.take(ev="request")["id"])
        self.assertEqual(self.nm.take(tag="t")["name"], "UserCanceled")
        self.agent.take(ev="done", result="cancelled")
        self.get("802-11-wireless-security", self.WIFI)
        self.agent.take(ev="request")
        self.nm.send(call="CancelGetSecrets", setting="802-11-wireless-security", tag="c")
        self.assertEqual(self.nm.take(tag="t")["name"], "AgentCanceled")
        self.agent.take(ev="done", result="stopped")

    def test_05_only_networkmanager_may_ask(self):
        self.get("802-11-wireless-security", self.WIFI, stranger=True)
        self.assertEqual(self.nm.take(tag="t")["name"], "NotAuthorized")
        self.nm.send(call="DeleteSecrets", conn={"connection": {"uuid": "u-1"}}, stranger=True, tag="d")
        self.assertEqual(self.nm.take(tag="d")["name"], "NotAuthorized")

    def test_06_enterprise(self):
        self.get("802-1x", {**self.WIFI, "802-1x": {"eap": ["peap"], "identity": "anna", "password-flags": 2}})
        r = self.agent.take(ev="request")
        self.assertEqual((r["kind"], r["user"], r["remember"], r["fields"][0]["key"]), ("enterprise", "anna", "no", "password"))
        self.agent.send(cmd="answer", id=r["id"], values={"password": "pw"})
        self.assertEqual(self.nm.take(tag="t")["value"], {"802-1x": {"password": "pw"}})
        self.get("802-1x", {"802-1x": {"eap": ["tls"], "identity": "anna"}})
        r = self.agent.take(ev="request")
        self.assertEqual((r["kind"], r["fields"][0]["key"]), ("wired", "private-key-password"))

    def test_07_vpn_kept_in_the_keyring(self):
        data = {"connection-type": "password", "username": "anna", "password-flags": 1}
        self.vpn(data, flags=4)
        self.assertEqual(self.nm.take(tag="t")["name"], "NoSecrets")
        self.vpn(data)
        r = self.agent.take(ev="request")
        self.assertEqual((r["kind"], r["user"], r["remember"]), ("vpn", "anna", "keyring"))
        self.agent.send(cmd="answer", id=r["id"], values={"password": "vpn pw"})
        self.assertEqual(self.nm.take(tag="t")["value"], {"vpn": {"secrets": {"password": "vpn pw"}}})
        for _ in range(200):
            if self.ring.exists():
                break
            time.sleep(0.02)
        self.assertEqual(json.loads(self.ring.read_text()), {"u-1|vpn|password": "vpn pw"})
        self.vpn(data, flags=4)                             # next time: nobody is asked
        self.assertEqual(self.nm.take(tag="t")["value"], {"vpn": {"secrets": {"password": "vpn pw"}}})
        self.vpn(data, flags=7)                             # it was refused: ask, whatever the keyring says
        self.assertTrue(self.agent.take(ev="request")["again"])
        self.nm.send(call="DeleteSecrets", conn={"connection": {"uuid": "u-1"}}, tag="d")
        self.nm.take(tag="d", ev="reply")
        for _ in range(200):
            if json.loads(self.ring.read_text()) == {}:
                return
            time.sleep(0.02)
        self.fail("the keyring still has it")

    def test_08_vpn_asks_for_what_the_plugin_names(self):
        self.vpn({"connection-type": "password", "password-flags": 1},
                 hints=["x-vpn-message:Type the code from your phone", "x-dynamic-challenge-echo:challenge-response"])
        r = self.agent.take(ev="request")
        self.assertEqual(r["message"], "Type the code from your phone")
        self.assertEqual(r["fields"], [{"key": "challenge-response", "label": "code", "echo": True}])

    def test_09_vpn_two_passwords(self):
        key = self.d / "locked.pem"
        key.write_text("-----BEGIN ENCRYPTED PRIVATE KEY-----\n")
        self.vpn({"connection-type": "password-tls", "password-flags": 1, "key": str(key)})
        r = self.agent.take(ev="request")
        self.assertEqual([(f["key"], f["label"]) for f in r["fields"]], [("password", "password"), ("cert-pass", "certpass")])
        self.agent.send(cmd="answer", id=r["id"], values={"password": "a"})
        self.assertEqual(self.agent.take(ev="refused")["key"], "cert-pass")

    def test_10_vpn_with_nothing_to_ask(self):
        self.vpn({"connection-type": "static-key"})
        self.assertEqual(self.nm.take(tag="t")["name"], "NoSecrets")
        self.get("vpn", {"vpn": {"service-type": "org.freedesktop.NetworkManager.openconnect", "data": {}}})
        self.assertEqual(self.nm.take(tag="t")["name"], "NoSecrets")
        # a saved one is not asked for again, unless it was refused
        self.vpn({"connection-type": "password"}, more={"secrets": {"password": "old"}})
        self.assertEqual(self.nm.take(tag="t")["name"], "NoSecrets")
        self.vpn({"connection-type": "password"}, more={"secrets": {"password": "old"}}, flags=7)
        self.agent.take(ev="request")

    def test_11_closing_leaves_nothing_hanging(self):
        self.get("802-11-wireless-security", self.WIFI)
        self.agent.take(ev="request")
        self.agent.send(cmd="quit")
        self.assertEqual(self.nm.take(tag="t")["name"], "AgentCanceled")
        self.nm.take(ev="unregistered")


class F8Timeout(PrivateBus):
    TIMEOUT = "0.4"

    def test_nobody_answers(self):
        agent = Lines([sys.executable, str(QS / "nm-agent.py")], self.env)
        self.addCleanup(agent.stop)
        agent.take(ev="status", registered=True)
        self.get("802-11-wireless-security", F8Agent.WIFI)
        r = agent.take(ev="request")
        self.assertEqual(self.nm.take(tag="t")["name"], "UserCanceled")
        agent.take(ev="done", result="timeout")
        agent.send(cmd="answer", id=r["id"], values={"psk": "too late now"})
        agent.send(cmd="state")
        agent.take(ev="status", registered=True)


class F8Vpn(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.d = Path(t.name)
        (self.d / "bin").mkdir()
        self.kind = "org.freedesktop.NetworkManager.openvpn"
        self.nmcli()

    def nmcli(self, data="", edit=""):
        stub(self.d / "bin", "nmcli", """#!/bin/bash
printf '%%s\\n' "$*" >> "%(d)s/argv"
case "$*" in
  *service-type*) echo "%(k)s" ;;
  *"-g vpn.data"*) cat "%(d)s/data" ;;
  "connection edit"*) echo "$XDG_CACHE_HOME" > "%(d)s/cache"; cat > "%(d)s/stdin"; %(e)s ;;
esac
""" % {"d": self.d, "k": self.kind, "e": edit or ":"})
        (self.d / "data").write_text(data + "\n")

    def vpn(self, *a, text=""):
        return subprocess.run([str(ROOT / "bin/nyxus-vpn"), *a], input=text, capture_output=True, text=True, timeout=20,
                              env={"PYTHONDONTWRITEBYTECODE": "1", "PATH": "%s:/usr/bin:/bin" % (self.d / "bin"), "HOME": str(self.d), "LANG": "C.UTF-8"})

    def test_01_saved_on_stdin_only(self):
        r = self.vpn("--login", "work", text="WORK\\anna\n p,a s\\s\n")
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        self.assertEqual((self.d / "stdin").read_text(),
                         "set vpn.data username = WORK\\\\anna\nset vpn.data password-flags = 0\n"
                         "set vpn.secrets password = \\ p\\,a\\ s\\\\s\nsave persistent\nquit\nyes\n")
        self.assertEqual((self.d / "cache").read_text(), "/dev/null\n")       # no ~/.cache/nmcli-history
        for f in self.d.rglob("*"):
            if f.is_file() and f.name not in ("stdin", "nmcli"):
                self.assertNotIn("p,a", f.read_text(), f)
                self.assertNotIn("anna", f.read_text(), f)

    def test_02_empty_password_means_ask(self):
        self.assertEqual(self.vpn("--login", "work", text="\n\n").returncode, 0)
        self.assertEqual((self.d / "stdin").read_text(), "set vpn.data password-flags = 1\nsave persistent\nquit\nyes\n")

    def test_03_refusals(self):
        for text, say in (("a\nends \n", "ends with a space"), ("a\tb\nx\n", "control characters")):
            r = self.vpn("--login", "work", text=text)
            self.assertEqual(r.returncode, 1)
            self.assertIn(say, r.stderr)
        self.assertFalse((self.d / "stdin").exists())
        self.nmcli(edit="echo 'Error: failed to set: hunter2'")
        r = self.vpn("--login", "work", text="a\nhunter2\n")
        self.assertEqual(r.returncode, 1)
        self.assertNotIn("hunter2", r.stdout + r.stderr)
        self.kind = ""
        self.nmcli()
        self.assertIn("no user name and password", self.vpn("--login", "wg", text="a\nb\n").stderr)

    def test_04_info(self):
        self.nmcli("ca = /a\\, b.pem, password-flags = 1, remote = x:1, username = WORK\\anna")
        self.assertEqual(json.loads(self.vpn("--login-info", "work").stdout), {"ok": True, "can": True, "user": "WORK\\anna", "saved": False})
        self.nmcli("remote = x:1, username = a\\, b = c")
        self.assertEqual(json.loads(self.vpn("--login-info", "work").stdout), {"ok": True, "can": True, "user": "a, b = c", "saved": True})
        self.kind = ""
        self.nmcli()
        self.assertFalse(json.loads(self.vpn("--login-info", "wg").stdout)["can"])

    def test_05_no_other_editor_call_keeps_a_history(self):
        page = (QS / "SetPageNetwork.qml").read_text(encoding="utf-8")
        for m in re.finditer(r"\S+ nmcli connection edit", page):
            if "|" in page[max(0, m.start() - 4):m.end()]:
                self.assertTrue(m.group().startswith("XDG_CACHE_HOME=/dev/null"), m.group())
        self.assertIn('\\\\nquit\\\\nyes\\\\n" "$p" | XDG_CACHE_HOME=/dev/null nmcli connection edit', page)
        code = "import importlib.util as u;s=u.spec_from_file_location('n',%r);n=u.module_from_spec(s);s.loader.exec_module(n);" \
               "n.run(['nmcli','connection','edit','id','x'],stdin='q')" % str(QS / "net-io.py")
        subprocess.run([sys.executable, "-c", code], check=True, timeout=20,
                       env={"PYTHONDONTWRITEBYTECODE": "1", "PATH": "%s:/usr/bin:/bin" % (self.d / "bin"), "HOME": str(self.d)})
        self.assertEqual((self.d / "cache").read_text(), "/dev/null\n")
        self.assertIn(r"save persistent\nquit\nyes\n", (QS / "net-io.py").read_text(encoding="utf-8"))


def real(tool: str):
    """The real program: under scripts/run-tests.sh the first `qs` on PATH is a stand-in that only trips."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = Path(d or ".") / tool
        if p.is_file() and os.access(p, os.X_OK) and b"TRIPWIRE" not in p.read_bytes()[:256]:
            return str(p)
    return None


@unittest.skipUnless(real("qs") and real("cage"), "needs quickshell and cage")
class F8Sheet(PrivateBus):
    """NmAgent.qml itself, on a headless compositor, with the real agent behind it."""

    def test_sheet(self):
        tree = self.d / "tree"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", ".git"))
        (tree / "zz_t0108.qml").write_text("""import Quickshell
import QtQuick
ShellRoot { id: root
    property int n: 0
    function say(o) { console.log("T0108 " + JSON.stringify(o)); }
    NmAgent { id: na
        onCurIdChanged: if (na.curId >= 0) step.restart()
        onAgentRegisteredChanged: root.say({ registered: na.agentRegistered })
        onBadTextChanged: if (na.badText) { root.say({ bad: na.badText }); na.values = { psk: "longenough" }; na.accept(); }
    }
    Timer { id: step; interval: 700; onTriggered: {
        root.say({ title: na.titleText, body: na.bodyText, keep: na.rememberText, grab: na.cur.started, visible: na.visible, n: na.reqs.length });
        if (na.kind === "wifi") { na.values = { psk: "short" }; na.accept(); }
        else na.reject();
    } }
}
""", encoding="utf-8")
        run = self.d / "run"
        run.mkdir(mode=0o700)
        (self.d / ".config/nyxus").mkdir(parents=True)
        (self.d / ".config/nyxus/settings.json").write_text('{"schema_version": 5}')
        env = {**self.env, "XDG_RUNTIME_DIR": str(run), "QT_QPA_PLATFORM": "wayland", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "PYTHONDONTWRITEBYTECODE": "1",
               "NYXUS_LOOK_SOCK": str(self.d / "no.sock"), "NYXUS_LOOK_FILE": str(self.d / "no-look")}
        log = open(self.d / "qs.log", "w+", encoding="utf-8")
        p = subprocess.Popen(["timeout", "-k", "3", "60", real("cage"), "--", real("qs"), "-p", str(tree / "zz_t0108.qml")],
                             env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            self.nm.take(secs=20, ev="registered")
            self.get("802-11-wireless-security", F8Agent.WIFI, flags=3)
            self.assertEqual(self.nm.take(secs=15, tag="t")["value"], {"802-11-wireless-security": {"psk": "longenough"}})
            self.get("vpn", {"vpn": {"service-type": "org.freedesktop.NetworkManager.openvpn",
                                     "data": {"connection-type": "password", "password-flags": 1, "username": "anna"}}}, tag="v")
            self.assertEqual(self.nm.take(secs=15, tag="v")["name"], "UserCanceled")
        finally:
            p.terminate()
            p.wait(10)
            log.seek(0)
            text = re.sub(r"\x1b\[[0-9;]*m", "", log.read())
            log.close()
            if sys.exc_info()[0]:
                print("\n".join(x for x in text.splitlines() if "qobject.connect" not in x)[-3000:], file=sys.stderr)
        rows = [json.loads(x.split("T0108 ", 1)[1]) for x in text.splitlines() if "T0108 {" in x]
        wifi, bad, vpn = (next(r for r in rows if k(r)) for k in (lambda r: "Café" in r.get("title", ""), lambda r: "bad" in r,
                                                                  lambda r: "Home" in r.get("title", "")))
        self.assertEqual(wifi, {"title": "Café did not accept that", "body": "The saved password is wrong, or it was changed. Type the current one.",
                                "keep": "It is saved with this connection.", "grab": False, "visible": True, "n": 1})
        self.assertEqual(bad["bad"], "A Wi-Fi password has at least 8 characters.")
        self.assertEqual((vpn["title"], vpn["grab"]), ("Sign in to Home", True))
        self.assertIn("You are signing in as anna.", vpn["body"])
        self.assertNotIn("longenough", text)
        self.assertNotIn("NmAgent.qml", "\n".join(x for x in text.splitlines() if "WARN" in x or "ERROR" in x))

    def test_in_the_shell(self):
        self.assertRegex((QS / "shell.qml").read_text(encoding="utf-8"), r"(?m)^    NmAgent \{\}$")


class F13Texts(unittest.TestCase):
    def test_what_people_are_told_is_true(self):
        js = (QS / "AccountPresets.js").read_text(encoding="utf-8").replace(".pragma library", "")
        r = subprocess.run(["node", "-e", js + ";console.log(JSON.stringify(['apidata.googleusercontent.com','outlook.office365.com'].map(unavailable)))"],
                           capture_output=True, text=True, check=True, timeout=20)
        google, ms = json.loads(r.stdout)
        for t in (google, ms):
            self.assertNotIn("Mail app's own", t)                # there is none for Google, and Microsoft's needs an app ID
            self.assertIn("does not have yet", t)
            self.assertIn("Subscribe to a calendar…", t)
        self.assertIn('qsTr("Subscribe to a calendar…")', (QS / "CalendarApp.qml").read_text(encoding="utf-8"))
        self.assertIn("app password", google)
        self.assertIn("app ID", ms)
        help_ = {p["id"]: p["help"] for p in load("mail-io").PRESETS}["outlook"]
        self.assertIn("work and school accounts on Microsoft 365 cannot sign in here yet", help_)


class F13Browser(unittest.TestCase):
    """The browser sign-in against an authorization server that checks the PKCE proof, as Google's and Microsoft's do."""

    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.d = Path(t.name)
        self.io = load("mail-io")
        self.io.CONF, self.io.STATE = self.d / "conf", self.d / "state"
        self.io._secret_tool = lambda: ""
        self.forms, self.asked, self.pages = [], {}, []
        test = self

        class Token(http.server.BaseHTTPRequestHandler):
            def do_POST(self):  # noqa: N802
                f = {k: v[0] for k, v in urllib.parse.parse_qs(self.rfile.read(int(self.headers["Content-Length"])).decode()).items()}
                test.forms.append(f)
                proof = base64.urlsafe_b64encode(hashlib.sha256(f.get("code_verifier", "").encode()).digest()).rstrip(b"=").decode()
                good = f["grant_type"] == "refresh_token" or (f["code"] == "the-code" and proof == test.asked["code_challenge"]
                                                              and f["redirect_uri"] == test.asked["redirect_uri"])
                b = json.dumps({"access_token": "acc-%d" % len(test.forms), "refresh_token": "ref-1", "expires_in": 3600} if good
                               else {"error": "invalid_grant"}).encode()
                self.send_response(200 if good else 400)
                self.end_headers()
                self.wfile.write(b)

            def log_message(self, *a):
                pass

        srv = http.server.HTTPServer(("127.0.0.1", 0), Token)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        self.addCleanup(srv.server_close)
        self.addCleanup(srv.shutdown)
        self.io.OAUTH_APPS["google"].update(client="test-id", secret="not-a-secret", token="http://127.0.0.1:%d/token" % srv.server_port)

    def browser(self, *visits):
        """Stands in for xdg-open: "goes" to the given answers one after the other."""
        def go(url):
            self.asked = dict(urllib.parse.parse_qsl(urllib.parse.urlparse(url).query))
            def run():
                for v in visits:
                    v = v.replace("STATE", self.asked["state"])
                    try:
                        with urllib.request.urlopen(self.asked["redirect_uri"].rstrip("/") + v, timeout=5) as r:
                            self.pages.append((r.status, r.read().decode()))
                    except urllib.error.HTTPError as e:
                        self.pages.append((e.code, ""))
            threading.Thread(target=run, daemon=True).start()
            return True
        self.io._open_browser = go

    def test_01_off_without_a_client_id(self):
        fresh = load("mail-io")
        self.assertEqual({k: v["client"] for k, v in fresh.OAUTH_APPS.items()}, {"google": "", "microsoft": ""})
        r = subprocess.run([sys.executable, str(QS / "mail-io.py"), "presets"], capture_output=True, text=True, timeout=20,
                           env={"PYTHONDONTWRITEBYTECODE": "1", "PATH": "/usr/bin:/bin", "HOME": str(self.d)})
        self.assertEqual(json.loads(r.stdout)["signin"], {"google": False, "microsoft": False})
        r = subprocess.run([sys.executable, str(QS / "mail-io.py"), "oauthweb", "microsoft"], capture_output=True, text=True, timeout=20,
                           env={"PYTHONDONTWRITEBYTECODE": "1", "PATH": "/usr/bin:/bin", "HOME": str(self.d)})
        self.assertIn("not available in Nyxus yet", r.stdout)

    def test_02_sign_in(self):
        self.browser("/favicon.ico", "/?state=guess&code=evil", "/?state=STATE&code=the-code&scope=x")
        r = self.io.cmd_oauthweb("google")
        self.assertTrue(r["ok"], r)
        self.assertEqual(r["oauth"], {"app": "google"})
        self.assertNotIn("ref-1", json.dumps(r))
        self.assertEqual([p[0] for p in self.pages[:2]], [404, 404])           # strangers neither get in nor end it
        self.assertEqual((self.asked["code_challenge_method"], self.asked["access_type"]), ("S256", "offline"))
        self.assertRegex(self.asked["redirect_uri"], r"^http://127\.0\.0\.1:\d+/$")
        self.assertNotIn("not-a-secret", json.dumps(self.asked))
        self.assertGreaterEqual(len(self.forms[0]["code_verifier"]), 43)
        f = self.d / "state/pending" / (r["pending"] + ".json")
        self.assertEqual((f.stat().st_mode & 0o777, f.parent.stat().st_mode & 0o777), (0o600, 0o700))
        # the account built on it renews its token by itself, with Nyxus's own app
        a = {"id": "a1", "auth": "oauth", "oauth": r["oauth"]}
        self.assertEqual(self.io._access_token(a, self.io._pending_secret(r["pending"])), "acc-1")
        self.assertEqual(self.io._access_token(a, json.dumps({"refresh": "ref-1"})), "acc-2")
        self.assertEqual((self.forms[1]["grant_type"], self.forms[1]["client_secret"]), ("refresh_token", "not-a-secret"))

    def test_03_turned_down_wrong_code_and_no_answer(self):
        self.browser("/?state=STATE&error=access_denied")
        self.assertIn("turned down", self.io.cmd_oauthweb("google")["error"])
        self.browser("/?state=STATE&code=other")
        self.assertIn("invalid_grant", self.io.cmd_oauthweb("google")["error"])
        self.io.OAUTH_WAIT = 0.1
        self.browser()
        self.assertIn("not finished in time", self.io.cmd_oauthweb("google")["error"])
        self.io._open_browser = lambda u: False
        self.assertIn("could not be opened", self.io.cmd_oauthweb("google")["error"])
        self.assertFalse((self.d / "state/pending").exists())

    def test_04_a_sign_in_nobody_used_does_not_stay(self):
        d = self.d / "state/pending"
        d.mkdir(parents=True)
        for n, age in (("old", 7200), ("new", 60)):
            (d / (n + ".json")).write_text("{}")
            os.utime(d / (n + ".json"), (time.time() - age,) * 2)
        pid = self.io._keep_pending({"refresh_token": "r"})
        self.assertEqual(sorted(p.stem for p in d.iterdir()), sorted(["new", pid]))


class E6S0ix(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.d = Path(t.name)
        self.conf = self.d / "root/etc/modprobe.d/nvidia-s0ix.conf"
        for p in ("gpus/0000:01:00.0", "power/suspend_stats", "dmi", "bl", "psu", "root"):
            (self.d / p).mkdir(parents=True)
        (self.d / "dmi/chassis_type").write_text("10\n")
        (self.d / "cpuinfo").write_text("vendor_id\t: GenuineIntel\n")
        stub(self.d, "hwdetect", "#!/bin/sh\n[ \"$1\" = --facts ] && printf 'nvidia_legacy=0\\nhybrid=1\\n'\nexit 0\n")
        self.machine()

    def machine(self, support="Supported", status="Disabled", sleep="[s2idle]", woke="1"):
        (self.d / "gpus/0000:01:00.0/power").write_text(
            "Runtime D3 status:          Enabled (fine-grained)\n\nGPU Hardware Support:\n Video Memory Off:          Supported\n\n"
            "S0ix Power Management:\n Platform Support:          %s\n Status:                    %s\n\nNotebook Dynamic Boost:     Supported\n" % (support, status))
        (self.d / "power/mem_sleep").write_text(sleep + "\n")
        (self.d / "power/suspend_stats/success").write_text(woke + "\n")

    def run_(self, *a):
        d = self.d
        return subprocess.run(["bash", str(ROOT / "bin/nyxus-hwsetup"), *a], capture_output=True, text=True, timeout=30,
                              env={"PYTHONDONTWRITEBYTECODE": "1", "PATH": "/usr/bin:/bin", "NYXUS_HWSETUP_ROOT": str(d / "root"), "NYXUS_HWSETUP_DMI": str(d / "dmi"),
                                   "NYXUS_HWSETUP_BACKLIGHT": str(d / "bl"), "NYXUS_HWSETUP_CPUINFO": str(d / "cpuinfo"),
                                   "NYXUS_HWSETUP_PSU": str(d / "psu"), "NYXUS_HWSETUP_HWDETECT": str(d / "hwdetect"),
                                   "NYXUS_HWSETUP_NVPROC": str(d / "gpus"), "NYXUS_HWSETUP_SYSPOWER": str(d / "power")})

    def state(self):
        return re.search(r"nvidia_s0ix=(\S+)", self.run_("--s0ix").stdout).group(1)

    def test_01_set_up_never_switches_it_on(self):
        r = self.run_()
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        self.assertFalse(self.conf.parent.exists())
        self.assertIn("nvidia_s0ix=offered", (self.d / "root/var/lib/nyxus/hardware-setup.txt").read_text())
        self.assertIn("if you ask for it", self.run_("--print").stdout)

    def test_02_offered_only_where_the_driver_supports_it(self):
        for how, want in (({}, "offered"), ({"support": "Not Supported"}, "unsupported"), ({"status": "Enabled"}, "on"),
                          ({"sleep": "s2idle [deep]"}, "not-needed")):
            self.machine(**how)
            self.assertEqual(self.state(), want)
            if want != "offered":
                self.assertNotIn("if you ask for it", self.run_("--print").stdout)
        shutil.rmtree(self.d / "gpus/0000:01:00.0")
        self.assertEqual(self.state(), "no-driver")

    def test_03_switching_on(self):
        for how in ({"support": "Not Supported"}, {"sleep": "s2idle [deep]"}, {"woke": "0"}):
            self.machine(**how)
            self.assertEqual(self.run_("--s0ix-on").returncode, 1)
            self.assertFalse(self.conf.exists())
        self.machine()
        r = self.run_("--s0ix-on")
        self.assertEqual(r.returncode, 10)
        self.assertIn("Save your work", r.stdout)
        self.assertEqual(re.findall(r"(?m)^[^#].*", self.conf.read_text()), ["options nvidia NVreg_EnableS0ixPowerManagement=1"])
        self.assertEqual((self.state(), self.run_("--s0ix-on").returncode), ("after-restart", 0))
        self.assertEqual(self.run_().returncode, 0)                       # a later set-up leaves the choice alone
        self.assertTrue(self.conf.exists())

    def test_04_switching_off(self):
        self.assertEqual(self.run_("--s0ix-off").returncode, 0)
        self.run_("--s0ix-on")
        self.assertEqual(self.run_("--s0ix-off").returncode, 10)
        self.assertEqual([p.name for p in self.conf.parent.iterdir()], ["nvidia-s0ix.conf.parked-by-hwsetup"])
        self.assertEqual(self.state(), "offered")
        (self.conf.parent / "mine.conf").write_text("options nvidia NVreg_Foo=1 NVreg_EnableS0ixPowerManagement=1\n")
        self.assertEqual((self.state(), self.run_("--s0ix-off").returncode), ("after-restart", 1))
        self.assertTrue((self.conf.parent / "mine.conf").exists())


if __name__ == "__main__":
    if sys.argv[1:2] == ["--fake-nm"]:
        fake_nm(sys.argv[2])
    else:
        unittest.main(verbosity=1)
