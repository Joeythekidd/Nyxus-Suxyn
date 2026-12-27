#!/usr/bin/env python3
"""T-0072, the Weather app's living atmosphere: the compiled shader, the QML and JS that feed it, the instruments' sums,
and weather-io.py's new figures. No window, no network, nothing written outside a scratch dir.
Usage: python3 -I tests/test_weather_v2.py [-v]"""
import contextlib, importlib.util, io, json, os, pwd, re, shutil, struct, subprocess, sys, tempfile, unittest, zlib

sys.dont_write_bytecode = True
TREE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FRAG = os.path.join(TREE, "shaders/weather_atmos.frag")
QSB = FRAG + ".qsb"
MINE = ["Weather.qml", "SetPageWeather.qml", "WeatherModel.js", "weather-io.py", "shaders/weather_atmos.frag",
        "tests/test_weather_v2.py"]
REGIMES = ["clear_day", "clear_night", "partly_cloudy", "overcast", "rain", "heavy_storm", "snow", "fog"]


def read(name):
    with open(os.path.join(TREE, name), encoding="utf-8") as f:
        return f.read()


def tool(name):
    """Qt 6's own first: on Arch the plain name on the PATH is the Qt 5 one, which cannot read these files."""
    return next((p for p in ("/usr/lib/qt6/bin/" + name, shutil.which(name + "6"), shutil.which(name)) if p and os.path.exists(p)), None)


def model_js():
    """WeatherModel.js as plain JavaScript: `.pragma library` is QML's own line and no JS parser knows it."""
    src = read("WeatherModel.js")
    assert src.startswith(".pragma library\n"), "WeatherModel.js must stay a shared library"
    return "//" + src


def js(expr):
    """The value of a JS expression, with WeatherModel.js in scope."""
    r = subprocess.run(["node", "-"], input=model_js() + "\nprocess.stdout.write(JSON.stringify(" + expr + "));",
                       capture_output=True, text=True, timeout=60)
    if r.returncode:
        raise AssertionError("node failed on %s\n%s" % (expr, r.stderr))
    return json.loads(r.stdout)


def load_io(home):
    """weather-io.py as a module, living in `home`. Any request it makes without a stand-in is an error."""
    os.environ["HOME"] = home
    if TREE not in sys.path:
        sys.path.insert(0, TREE)
    spec = importlib.util.spec_from_file_location("weather_io", os.path.join(TREE, "weather-io.py"))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)

    def no_net(url, *a, **k):
        raise AssertionError("the test must not reach the network: " + url)
    m._fetch = no_net
    return m


class Shader(unittest.TestCase):
    def test_qsb_is_a_real_bake(self):
        with open(QSB, "rb") as f:
            raw = f.read()
        self.assertGreater(len(raw), 1000)
        size = struct.unpack(">I", raw[:4])[0]              # qCompress: the length, then a zlib stream
        body = zlib.decompress(raw[4:])
        self.assertEqual(size, len(body), "the header's length is not the payload's")
        version, stage = struct.unpack(">ii", body[:8])
        self.assertTrue(1 <= version <= 64, "QSB version %d" % version)
        self.assertEqual(stage, 4, "not a fragment shader")   # QShader::FragmentStage
        self.assertIn(struct.pack("<I", 0x07230203), body, "no SPIR-V inside")
        for want in (b"#version 300 es", b"#version 330"):   # the two OpenGLs the shell runs on
            self.assertIn(want, body)

    def test_qsb_was_baked_from_this_source(self):
        """Every constant in the source is in the bake: an edited .frag with a stale .qsb is caught."""
        qsb = tool("qsb")
        if not qsb:
            self.skipTest("qsb is not installed")
        with tempfile.TemporaryDirectory() as d:
            out = os.path.join(d, "a.qsb")
            r = subprocess.run([qsb, "--glsl", "300 es,330", "-o", out, FRAG], capture_output=True, text=True,
                               timeout=60, env=dict(os.environ, LC_ALL="C.UTF-8"))
            self.assertEqual(r.returncode, 0, r.stderr)
            with open(out, "rb") as a, open(QSB, "rb") as b:
                fresh, kept = zlib.decompress(a.read()[4:]), zlib.decompress(b.read()[4:])
        cut = lambda x: x[x.index(b"#version 330"):]       # the text half, which no compiler version reorders
        self.assertEqual(cut(fresh), cut(kept), "weather_atmos.frag changed and the .qsb was not rebuilt")

    def test_uniforms_match_the_item_that_feeds_them(self):
        """ShaderEffect binds by name and says nothing about a name it cannot find: the value just stays 0."""
        block = re.search(r"uniform buf \{(.*?)\}", read("shaders/weather_atmos.frag"), re.S).group(1)
        names = {n: t for t, n in re.findall(r"^\s*(\w+)\s+(\w+);", block, re.M)}
        for std in ("qt_Matrix", "qt_Opacity"):
            self.assertIn(std, names)
            del names[std]
        for asked in ("u_condition", "u_time", "u_wind", "u_precip", "u_temp_norm", "u_is_night"):
            self.assertEqual(names.get(asked), "float", asked)
        qml = read("Weather.qml")
        fed = {n: t for t, n in re.findall(r"property (real|vector2d) (u_\w+):", qml)}
        self.assertEqual({n: {"float": "real", "vec2": "vector2d"}[t] for n, t in names.items()}, fed)

    def test_every_regime_has_its_own_row(self):
        src = read("shaders/weather_atmos.frag")
        rows = {int(n) for n in re.findall(r"isC\(\s*\w+\s*,\s*(\d)\.0\s*\)", src)}
        self.assertEqual(rows | {0}, set(range(8)))


class Syntax(unittest.TestCase):
    def test_js(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "WeatherModel.js")
            with open(p, "w", encoding="utf-8") as f:
                f.write(model_js())
            r = subprocess.run(["node", "--check", p], capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_qml(self):
        fmt = tool("qmlformat")
        if not fmt:
            self.skipTest("qmlformat is not installed")
        for name in ("Weather.qml", "SetPageWeather.qml"):
            r = subprocess.run([fmt, os.path.join(TREE, name)], capture_output=True, text=True, timeout=120,
                               env=dict(os.environ, QT_QPA_PLATFORM="offscreen"))
            self.assertEqual(r.returncode, 0, name + ": " + r.stderr[-600:])
            self.assertGreater(len(r.stdout), 1000, name)

    def test_qml_refuses_nonsense(self):
        """The check above means something: the same tool turns down a broken file."""
        fmt = tool("qmlformat")
        if not fmt:
            self.skipTest("qmlformat is not installed")
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "Bad.qml")
            with open(p, "w", encoding="utf-8") as f:
                f.write(read("SetPageWeather.qml").replace("SetPage {", "SetPage {{", 1))
            r = subprocess.run([fmt, p], capture_output=True, text=True, timeout=120)
        self.assertNotEqual(r.returncode, 0)

    def test_python(self):
        compile(read("weather-io.py"), "weather-io.py", "exec")

    def test_settings_page_can_build_the_sky(self):
        """Qt refuses, at run time only, an inline component that lives in a bound file and is used from another."""
        self.assertIn("Weather.Atmos {", read("SetPageWeather.qml"))
        self.assertNotRegex(read("Weather.qml"), r"(?m)^pragma ComponentBehavior: Bound")

    def test_the_sky_has_a_way_out(self):
        qml = read("Weather.qml")
        on = re.search(r"readonly property bool atmosOn:(.*)", qml).group(1)
        for gate in ("liveSky", "atmosBroken", "isPowerSaver"):
            self.assertIn(gate, on)
        self.assertRegex(qml, r"active: win\.open && !win\.atmosOn")       # the drawn sky takes over
        self.assertIn("stillMotion", re.search(r"(?m)^\s*run: (.*)$", qml).group(1))


class Sky(unittest.TestCase):
    def test_order_is_the_shaders(self):
        self.assertEqual(js("ATMOS"), REGIMES)

    def test_condition_to_regime(self):
        want = [("clear", True, 0), ("clear", False, 1), ("partly", True, 2), ("partly", False, 2), ("clouds", True, 3),
                ("wind", True, 3), ("drizzle", True, 4), ("rain", True, 4), ("rain", False, 4), ("heavyrain", True, 4),
                ("sleet", True, 4), ("storm", True, 5), ("snow", False, 6), ("fog", True, 7), ("frogs", True, 3)]
        got = js("%s.map(function (r) { return atmosIndex(r[0], r[1]); })" % json.dumps(want))
        self.assertEqual(got, [w[2] for w in want])
        self.assertEqual(set(got), set(range(8)), "a regime nothing can reach")

    def test_every_weather_code_lands_somewhere_true(self):
        """From the forecast service's number, through weather-io.py's kind, to the shader's regime."""
        with tempfile.TemporaryDirectory() as h:
            w = load_io(h)
            kinds = {c: w._k(c) for c in w.WMO}
        got = js("(function (k) { var o = {}; for (var c in k) o[c] = ATMOS[atmosIndex(k[c], true)]; return o; })(%s)" % json.dumps(kinds))
        for codes, want in (((0, 1), "clear_day"), ((2,), "partly_cloudy"), ((3,), "overcast"), ((45, 48), "fog"),
                            ((51, 53, 55, 61, 63, 65, 66, 67, 80, 81, 82), "rain"), ((71, 73, 75, 77, 85, 86), "snow"),
                            ((95, 96, 99), "heavy_storm")):
            for c in codes:
                self.assertEqual(got[str(c)], want, "code %d (%s)" % (c, kinds[c]))

    def test_scene(self):
        s = js('atmosScene({kind: "rain", day: true, wind: 20, deg: 270, temp: 50, rate: 4}, {imperial: true, nowMin: 720, rise: 420, set: 1000, moon: 0.4})')
        self.assertEqual((s["condition"], s["id"], s["night"], s["golden"]), (4, "rain", 0, 0))
        self.assertAlmostEqual(s["wind"], 0.5)               # a west wind at half of 40 mph leans to the right
        self.assertAlmostEqual(s["temp"], 0.5)
        self.assertTrue(0.4 < s["precip"] < 0.8)
        empty = js("atmosScene({}, {imperial: true, nowMin: 0, rise: -1, set: -1, moon: 0})")
        self.assertEqual((empty["condition"], empty["wind"], empty["precip"], empty["temp"]), (3, 0, 0, 0.5))

    def test_values_stay_in_range(self):
        out = js('''(function () { var bad = [], kinds = ["clear","partly","clouds","wind","drizzle","rain","heavyrain","sleet","storm","snow","fog"];
            kinds.forEach(function (k) { [true, false].forEach(function (d) { [0, 300, 430, 720, 990, 1439].forEach(function (m) {
              [[0, 0, -60, 0], [250, 90, 140, 400], [null, null, null, null]].forEach(function (v) {
                var s = atmosScene({kind: k, day: d, wind: v[0], deg: v[1], temp: v[2], rate: v[3]}, {imperial: true, nowMin: m, rise: 420, set: 990, moon: 0});
                ["night", "golden", "precip", "temp"].forEach(function (n) { if (!(s[n] >= 0 && s[n] <= 1)) bad.push([k, n, s[n]]); });
                if (!(s.wind >= -1 && s.wind <= 1)) bad.push([k, "wind", s.wind]);
              }); }); }); }); return bad; })()''')
        self.assertEqual(out, [])

    def test_harder_rain_is_harder(self):
        light, mid, hard = js('[precipNorm("drizzle", 0.3), precipNorm("rain", 4), precipNorm("heavyrain", 40)]')
        self.assertTrue(0 < light < mid < hard <= 1)
        self.assertEqual(js('precipNorm("clear", 9)'), 0)
        self.assertAlmostEqual(js("fallRate({precip: 0.1}, true)"), 10.16)      # an older cache: a quarter hour, in inches

    def test_previews(self):
        got = js("ATMOS.map(function (n, i) { return atmosPreview(i, 0.5); })")
        self.assertEqual([g["id"] for g in got], REGIMES)
        self.assertEqual(js("SHOW.map(function (s) { return atmosIndex(s.kind, s.day); })"), list(range(8)))
        self.assertIsNone(js("atmosPreview(-1, 0)"))
        opts = re.findall(r"\{ value: (\d), label:", read("SetPageWeather.qml"))
        self.assertEqual([int(o) for o in opts], list(range(8)))

    def test_day_and_night(self):
        self.assertEqual(js("[nightness(720, 420, 1000), nightness(1300, 420, 1000), nightness(420, 420, 1000)]"), [0, 1, 0.5])
        self.assertEqual(js("[nightness(0, -1, -1, false), nightness(0, -1, -1, true)]"), [1, 0])
        self.assertEqual(js("sunProgress(710, 420, 1000, 421)"), {"up": True, "k": 0.5, "left": 290})
        late, early = js("[sunProgress(1100, 420, 1000, 421), sunProgress(300, 420, 1000, 421)]")
        self.assertEqual((late["up"], late["left"], early["up"], early["left"]), (False, 761, False, 120))
        self.assertIsNone(js("sunProgress(700, -1, -1, -1)"))


class Moon(unittest.TestCase):
    # greatest eclipse (UTC): a solar eclipse IS a new moon and a lunar eclipse a full one
    NEW = ["2017-08-21T18:26Z", "2024-04-08T18:17Z"]
    FULL = ["2019-01-21T05:12Z", "2025-03-14T06:59Z"]

    def test_against_eclipses(self):
        for when, angle in [(w, 0) for w in self.NEW] + [(w, 180) for w in self.FULL]:
            off = js('(nextMoon(Date.parse("%s") - 5 * 86400000, %d) - Date.parse("%s")) / 60000' % (when, angle, when))
            self.assertLess(abs(off), 60, "%s is %.0f minutes out" % (when, off))
            m = js('moonPhase(Date.parse("%s"))' % when)
            self.assertEqual((m["name"], m["lit"]), ("New moon", 0) if angle == 0 else ("Full moon", 100))

    def test_a_month_walks_through_all_eight(self):
        names = js('''(function () { var t = nextMoon(Date.parse("2026-01-01T00:00Z"), 0), o = [];
            for (var h = 0; h < 29 * 24; h++) { var n = moonPhase(t + h * 3600000).name; if (o[o.length - 1] !== n) o.push(n); } return o; })()''')
        self.assertEqual(names[:8], js("MOONS"))

    def test_quarters(self):
        for angle, name in ((90, "First quarter"), (270, "Last quarter")):
            m = js('moonPhase(nextMoon(Date.parse("2026-06-01T00:00Z"), %d))' % angle)
            self.assertEqual((m["name"], m["lit"]), (name, 50))

    def test_next_is_ahead(self):
        d = js('[0, 180].map(function (a) { var t = Date.parse("2026-12-21T00:00Z"); return (nextMoon(t, a) - t) / 86400000; })')
        for x in d:
            self.assertTrue(0 < x < 29.9, x)


class Instruments(unittest.TestCase):
    def test_compass(self):
        self.assertEqual(js("[0, 11.2, 11.3, 45, 90, 180, 270, 292, 337.5, 348.8, 360, -90, 720].map(compass)"),
                         ["N", "N", "NNE", "NE", "E", "S", "W", "WNW", "NNW", "N", "N", "W", "N"])
        self.assertEqual(js("[compass(null), compass(undefined), compass('x')]"), ["", "", ""])

    def test_wind_text(self):
        self.assertEqual(js('[windText(12.4, "mph", 337), windText(0.3, "mph", 90), windText(9, "km/h", null), windText(null, "mph", 9)]'),
                         ["12 mph NNW", "Calm", "9 km/h", ""])

    def test_uv(self):
        self.assertEqual(js("[0, 2.9, 3, 5.9, 6, 7.9, 8, 10.9, 11, 15].map(function (u) { return uvBand(u).label; })"),
                         ["Low", "Low", "Moderate", "Moderate", "High", "High", "Very high", "Very high", "Extreme", "Extreme"])
        self.assertEqual(js("[uvBand(null), uvBand(5.5).frac, uvBand(20).frac]"), [None, 0.5, 1])

    def test_pressure(self):
        got = js("[-3.5, -3.4, -1, -0.9, 0, 0.9, 1, 3.4, 3.5].map(function (d) { return pressTrend({h: 3, d: d}, [], false).label; })")
        self.assertEqual(got, ["Falling quickly", "Falling", "Falling", "Steady", "Steady", "Steady", "Rising", "Rising", "Rising quickly"])
        self.assertEqual(js("pressTrend({h: 3, d: -3}, [], true).amount"), -0.09)
        old = js("pressTrend(null, [{press: 1010}, {press: 1011}, {press: 1012}, {press: 1014}], false)")
        self.assertEqual((old["label"], old["hpa"], old["hours"]), ("Rising quickly", 4, 3))
        self.assertIsNone(js("pressTrend(null, [], true)"))
        self.assertAlmostEqual(js("pressFrac(1010, false)"), 0.5)
        self.assertAlmostEqual(js("pressFrac(1010 / 33.8639, true)"), 0.5)

    def test_the_words_shown_are_the_words_tested(self):
        """The page translates by index, so its lists must stay in the model's order."""
        qml = read("Weather.qml")
        for name in ("TRENDS", "MOONS"):
            words = js(name)
            at = [qml.find('qsTr("%s")' % w) for w in words]
            self.assertNotIn(-1, at, name)
            self.assertEqual(at, sorted(at), name)

    def test_feels(self):
        self.assertEqual(js('''[feelsWhy({temp: 40, feel: 33}, true), feelsWhy({temp: 90, feel: 99, dew: 74}, true),
            feelsWhy({temp: 70, feel: 74, dew: 40}, true), feelsWhy({temp: 70, feel: 71}, true), feelsWhy({temp: 4, feel: 0}, false), feelsWhy({}, true)]'''),
                         ["wind", "damp", "sun", "same", "wind", ""])
        self.assertEqual(js("[visFrac(5, true), visFrac(40, false), visFrac(null, true)]"), [0.5, 1, None])

    def test_curve_never_overshoots(self):
        pts = [3, 3, 9, 9, 2, 8, 8.1, 0, 0]
        legs = js("smooth(%s.map(function (y, i) { return {x: i * 10, y: y}; }))" % pts)
        self.assertEqual(len(legs), len(pts) - 1)
        for i, g in enumerate(legs):
            lo, hi = sorted(pts[i:i + 2])
            self.assertEqual((g["x"], g["y"]), ((i + 1) * 10, pts[i + 1]))
            for y in (g["y1"], g["y2"]):                    # a Bezier stays inside its handles
                self.assertTrue(lo - 1e-9 <= y <= hi + 1e-9, (i, y, lo, hi))
        self.assertEqual(js("[smooth([]), smooth([{x: 0, y: 1}])]"), [[], []])


def forecast(imperial, n=6):
    """A made-up answer in the forecast service's own shape."""
    t = ["2026-03-01T%02d:00" % i for i in range(n)]
    row = lambda v: [v] * n
    return {
        "utc_offset_seconds": 0, "current_units": {"wind_speed_10m": "mp/h" if imperial else "km/h"},
        "current": {"time": t[0], "interval": 900, "temperature_2m": 50, "apparent_temperature": 45, "weather_code": 63,
                    "wind_speed_10m": 12, "wind_direction_10m": 270, "wind_gusts_10m": 20, "relative_humidity_2m": 80,
                    "dew_point_2m": 44, "precipitation": 0.05, "cloud_cover": 90, "pressure_msl": 1010.0, "uv_index": 1.2, "is_day": 1},
        "hourly": {"time": t, "temperature_2m": row(50), "apparent_temperature": row(45), "weather_code": row(63),
                   "precipitation_probability": row(80), "precipitation": row(0.1), "wind_speed_10m": row(12),
                   "wind_gusts_10m": row(20), "wind_direction_10m": row(270), "relative_humidity_2m": row(80), "uv_index": row(1),
                   "cloud_cover": row(90), "visibility": row(16093.44), "pressure_msl": [1010.0 - 1.2 * i for i in range(n)],
                   "is_day": row(1)},
        "daily": {"time": ["2026-03-01"], "weather_code": [63], "temperature_2m_max": [55], "temperature_2m_min": [40],
                  "sunrise": ["2026-03-01T06:30"], "sunset": ["2026-03-01T17:45"]},
        "minutely_15": {"time": [], "precipitation": []}}


class Backend(unittest.TestCase):
    def setUp(self):
        self._home = os.environ.get("HOME")
        self.tmp = tempfile.TemporaryDirectory()
        self.w = load_io(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()
        if self._home is not None:
            os.environ["HOME"] = self._home

    def pack(self, om, imperial=True):
        return self.w._pack_deep(om, None, False, {"lat": 45.0, "lon": 5.0, "name": "Exampleton"}, imperial)

    def test_new_figures(self):
        p = self.pack(forecast(True))
        self.assertEqual(p["now"]["kind"], "rain")
        self.assertAlmostEqual(p["now"]["rate"], 5.08)      # 0.05 in in a quarter of an hour
        self.assertEqual(p["now"]["trend"], {"h": 3, "d": -3.6})
        self.assertEqual(p["now"]["vis"], 10)
        self.assertEqual(p["hours"][0]["dew"], 44)          # 50 F at 80 %

    def test_metric(self):
        w = self.w
        self.assertEqual(w._rate({"precipitation": 1.5, "interval": 3600}, False), 1.5)
        self.assertEqual(w._rate({"precipitation": 1.5}, False), 6.0)
        self.assertEqual(w._dew(20, 50, False), 9)
        self.assertEqual(w._dew(20, 100, False), 20)

    def test_gaps_are_gaps(self):
        w = self.w
        self.assertIsNone(w._rate({}, True))
        self.assertIsNone(w._press_trend([1010, 1009]))
        self.assertIsNone(w._press_trend([1010, 1009, 1008, None]))
        self.assertEqual([w._dew(None, 50, True), w._dew(50, None, True), w._dew(50, 0, True)], [None] * 3)
        om = forecast(True)
        for k in ("precipitation", "pressure_msl"):
            del om["current"][k]
        del om["hourly"]["pressure_msl"]
        p = self.pack(om)
        self.assertEqual((p["now"]["rate"], p["now"]["trend"], p["now"]["press"]), (None, None, None))
        json.dumps(p, allow_nan=False)
        self.assertEqual(self.pack({})["hours"], [])

    def test_python_and_js_agree_on_the_compass(self):
        self.assertEqual(self.w.COMPASS, js("POINTS"))

    def test_requests_carry_a_rounded_point_and_nothing_else(self):
        w = self.w
        w.CONF.parent.mkdir(parents=True, exist_ok=True)
        # A made-up point to six decimals. It is worked out here because no published file may spell a place out that
        # finely (tests/test_t0060_credit.py), and it has to be that fine: a round one leaves nothing to round.
        lat, lon = 45 + 123456 / 10 ** 6, 5 + 654321 / 10 ** 6
        self.assertTrue(lat != round(lat, 3) and lon != round(lon, 3))
        place = {"lat": lat, "lon": lon, "name": "Exampleton", "admin": "Sample County"}
        w.CONF.write_text(json.dumps({"units": "imperial", "places": [place], **place}))
        asked = []

        def answer(url, *a, **k):
            asked.append(url)
            return json.dumps(forecast(True))
        w._fetch = answer
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            w.cmd_deep(None, True, False)
        with contextlib.redirect_stdout(io.StringIO()):
            w.cmd_overview()
            w.cmd_fetch()
        self.assertEqual(json.loads(out.getvalue())["now"]["kind"], "rain")
        self.assertGreaterEqual(len(asked), 4)              # forecast, overview, the bulletin's forecast and its air quality
        for url in asked:
            self.assertTrue(url.startswith("https://"), url)
            for secret in ("%.3f" % lat, "%.3f" % lon, "Exampleton", "Sample", self.tmp.name):   # a third decimal is a street
                self.assertNotIn(secret, url)
        self.assertRegex(w.UA, r"^nyxus-weather/[\d.]+$")


class Private(unittest.TestCase):
    """Nothing of the person who built it. Their own words are not listed here, which would be the same leak."""
    def test_no_personal_data(self):
        me = pwd.getpwuid(os.getuid())
        for name in MINE:
            src = read(name)
            self.assertIsNone(re.search(r"/(?:home|Users)/[a-z_][\w-]*", src), name + ": a home directory")
            self.assertIsNone(re.search(r"[\w.+-]+@[\w-]+\.(?:com|net|org|io|me)\b", src), name + ": an e-mail address")
            if me.pw_uid >= 1000 and len(me.pw_name) > 4:
                self.assertNotIn(me.pw_name.lower(), src.lower(), name + ": the builder's account name")

    def test_no_built_in_place(self):
        for name in ("Weather.qml", "SetPageWeather.qml", "WeatherModel.js", "weather-io.py"):
            hit = re.search(r"""["']?\b(?:lat|lon|latitude|longitude)\b["']?\s*[:=]\s*["']?-?\d{1,3}\.\d+""", read(name))
            self.assertIsNone(hit, "%s: %s" % (name, hit and hit.group(0)))


if __name__ == "__main__":
    unittest.main()
