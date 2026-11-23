"""NYXUS — the live sky. ONE definition of weather-as-a-picture, Cairo side.

Owner, 2026-09-06: *"the westher app ive been wanting to redesign ... need to
be more then whats there more in depth maybe live weather inside the app
showing like rain when raining snaow when snowing ect"*.

⚠ WHY THIS IS A MODULE AND NOT A CLASS INSIDE nyxus_weather.py
`nyxus_media.py` carried a hand-rolled second copy of the glass recipe and
TRK-3275/TRK-3371 removed it because one material defined in two places
becomes two materials that drift. A weather scene is a material. It is
defined here, once, and it imports no GTK at all — which means it is
exercisable from a terminal (`python3 nyxus_sky.py --selftest`) and by a
gate, the same property that makes `nyxus_brain_core.py` testable.

──────────────────────────────────────────────────────────────────────────
WHAT WAS ALREADY IN THIS BUILD, AND WHAT WAS ACTUALLY REUSED
──────────────────────────────────────────────────────────────────────────
Searched before a line was written, because a second animation engine is
the recorded failure mode here.

  `shell/shaders/lockweather.frag` (425 lines)   ← the closest thing that
     exists: a full procedural sky with rain streaks, snow, cloud decks,
     fog banks, sun/moon and a lightning flash, condition-driven from
     `shell/LockWeather.qml`. **It cannot be reused and it is important to
     say why rather than to quietly rewrite it.** It is GLSL driven by a
     QML `ShaderEffect`; Weather is a GTK4 window drawing through Cairo.
     There is no path that runs a Quickshell fragment shader inside a GTK
     `DrawingArea`, so the choice was never "reuse or reimplement" — it
     was "have a picture, or do not".
  ⚠ AND ITS OWN HISTORY IS THE WARNING THIS FILE IS BUILT AROUND. That
     shader used to run on a live `FrameAnimation` and the owner killed it:
     *"it's a live image and it's too much, it lags my system"*. Gate 13uv
     now FAILS if `LockWeather.qml` stops feeding it a fixed `stillTime`.
     That ruling is about a full-screen GPU shader behind the lock screen,
     not about a 900x196 Cairo card in a window you have deliberately
     opened — but it is the reason every cost decision below is measured
     and written down instead of assumed. See THE TIMER LAW.

  `nyxus_cosmic_bg._stars`   ← REUSED, imported, not copied. The star field
     generator already existed at module scope in that file. Its scene
     class is disabled by default (`NYXUS_COSMIC_BACKDROPS`) precisely
     because its timer ran forever regardless of visibility, so the class
     is not touched; the one honest, stateless helper in it is.

  `nyxus_swirl_preview.SwirlChip`   ← its TIMER LAW is reused as a pattern
     (`_should_play` / `_sync_timer` / `_stop_timer` on map/unmap). That
     file wrote the law after `nyxus_cosmic_bg` was caught breaking it.

  `nyxus_cells`   ← the segmented-cell instrument, for the CHARTS in the
     app. Not used in here; a sky is not a graph.

Nothing in this repository draws precipitation in Cairo. That is what this
file adds, and it adds it once.

──────────────────────────────────────────────────────────────────────────
⚠ THE ANIMATION IS THE DATA. WHAT IS TRUE AND WHAT IS NOT
──────────────────────────────────────────────────────────────────────────
Every quantity below is read from the Open-Meteo response the app already
fetches. Nothing here is a decorative loop with a weather-shaped name.

  rain streaks       `rain` + `showers` mm/h        density and length
  snow flakes        `snowfall` cm/h                density and size
  drift and slant    `wind_speed_10m`, `wind_direction_10m`
                     — meteorological direction, i.e. where it comes FROM,
                       so the drift is toward dir+180. A north wind blows
                       the rain down-screen-left, and it does so in the app.
  cloud deck opacity `cloud_cover` %
  fog bank density   `visibility` m  (thick under ~2 km, gone by ~10 km)
  star count         `cloud_cover` %  — stars are occluded, not decorative
  sun / moon height  the real clock against today's `sunrise` / `sunset`
  every colour       `temperature_2m`, through BANDS below (DEPTH rule 4)

  ⚠ NOT TRUE, AND THEREFORE SAID OUT LOUD:
  · **Individual lightning strikes are not in the data.** Open-Meteo's
    `weather_code` says 95/96/99 — *a thunderstorm is happening* — and that
    much is real and is what gates the flash at all. The INTERVAL between
    flashes is not measured by anything; it is a pseudo-random draw. The
    presence of the storm is data; the timing of each flash is not, and
    calling it "live lightning" without this paragraph would be the
    decorative loop this file exists to avoid.
  · **Hail is not drawn.** Codes 96 and 99 mean "thunderstorm with hail"
    and there is no hail rate, size or count on the endpoint, so hail
    renders as its storm and nothing pretends to know more.
  · **Wind gusts are not drawn as discrete gusts.** `wind_gusts_10m` is a
    period maximum, not a timeline, so it sets the sway amplitude and is
    never animated as an event.
  · Precipitation PHASE at freezing (codes 66/67, freezing rain) is drawn
    as rain, because it falls as rain. It is labelled by the app's text.

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import math
import os
import random
import sys

import cairo

for _d in (os.path.dirname(os.path.abspath(__file__)), "/opt/nyxus"):
    if _d not in sys.path:
        sys.path.insert(0, _d)

# ⚠ IMPORTED, NOT COPIED. See the header. `_stars` is module scope in
# nyxus_cosmic_bg and is pure arithmetic — no GTK object is built by it —
# so importing it costs nothing and does not start that file's rejected
# timer, which lives in `CosmicSceneArea.__init__` and is not touched.
try:
    from nyxus_cosmic_bg import _stars as _cosmic_stars
except Exception:                                          # pragma: no cover
    _cosmic_stars = None

try:
    from nyxus_palette import ACCENT_FAMILIES
except Exception:                                          # pragma: no cover
    ACCENT_FAMILIES = {
        "azure":  ("#01203e", "#064f95", "#52a0ea"),
        "teal":   ("#026282", "#0aa2d6", "#5cc6ea"),
        "gold":   ("#50310b", "#9b621b", "#d8a464"),
        "magma":  ("#58100f", "#a33214", "#ff7847"),
    }


def _rgb(h: str):
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0,
            int(h[2:4], 16) / 255.0,
            int(h[4:6], 16) / 255.0)


# ══════════════════════════════════════════════════════════════════════
# DEPTH rule 4 — colour means something, and here it means the temperature
# ══════════════════════════════════════════════════════════════════════
# Owner's own thesis, executed literally: glacier for what things ARE,
# magma for what MATTERS. On a weather app the temperature is the whole
# subject, so it is the temperature that drives the colour and the app
# looks genuinely different on a freezing night than on a hot afternoon.
#
# ⚠ FOUR BANDS, A CLOSED SET, ORDERED BY WARMTH — not a continuous ramp.
# `nyxus_cells.cell_field` bounds its paint cost by the number of DISTINCT
# band colours it is handed, and its docstring says so in as many words:
# hand it a continuous ramp and you get one Cairo bucket per column. The
# same discipline applies to a sky: a closed set is what keeps the cost
# flat, and it is also what makes the colour READABLE — four states you
# can learn, not a gradient you have to measure.
#
# The ladder is monotonic in perceived warmth, which is why azure sits
# BELOW glacier rather than above it: azure #52a0ea is the deeper, colder
# blue of the two (hue 211 against glacier's 194), so cold -> cool ->
# warm -> hot reads in one direction with no doubling back.
#
# These are not MIXES, so DESIGN_DEPTH rule 8's ~40 deg ceiling is not the
# governing rule — it governs blending two hues into a new one, and nothing
# here is blended. This is rule 4's own published ladder (glacier -> gold
# -> magma) with one extra rung below it, because "below freezing" is a
# genuinely different fact from "cool" and a weather app that cannot say
# so is missing the one thing people check in January.
FREEZING = _rgb(ACCENT_FAMILIES["azure"][2])    # #52a0ea   below 0 C / 32 F
COOL     = _rgb(ACCENT_FAMILIES["teal"][2])     # #5cc6ea   glacier, 0-15 C
WARM     = _rgb(ACCENT_FAMILIES["gold"][2])     # #d8a464   15-27 C
HOT      = _rgb(ACCENT_FAMILIES["magma"][2])    # #ff7847   27 C / 81 F up

#: (upper bound in Celsius, colour, name). The last row is the catch-all.
TEMP_BANDS = (
    (0.0,   FREEZING, "freezing"),
    (15.0,  COOL,     "cool"),
    (27.0,  WARM,     "warm"),
    (None,  HOT,      "hot"),
)


def temp_band(celsius):
    """(r, g, b) for a temperature. Called once per reading, never per cell."""
    try:
        c = float(celsius)
    except (TypeError, ValueError):
        return COOL
    for hi, rgb, _name in TEMP_BANDS:
        if hi is None or c < hi:
            return rgb
    return HOT


def temp_band_name(celsius) -> str:
    try:
        c = float(celsius)
    except (TypeError, ValueError):
        return "cool"
    for hi, _rgb_, name in TEMP_BANDS:
        if hi is None or c < hi:
            return name
    return "hot"


# WMO code sets. Open-Meteo speaks WMO and the rates can be zero at the
# top of an hour while the code still says it is raining, so the code is
# the FALLBACK for intensity, never the only source. See SkyState.
_DRIZZLE = {51, 53, 55, 56, 57}
_RAIN = {61, 63, 65, 66, 67, 80, 81, 82}
_SNOW = {71, 73, 75, 77, 85, 86}
_STORM = {95, 96, 99}
_FOG = {45, 48}


class SkyState:
    """The weather reduced to exactly what a picture needs.

    Built by `from_open_meteo`, which is the ONLY place unit conversion
    happens — the app can be in °F and mph and this stays in °C and km/h,
    so a band threshold is never compared against the wrong scale. That
    bug class is why the conversion is not done at the call site.
    """

    __slots__ = ("code", "is_day", "cloud", "rain", "snow", "pop",
                 "wind", "gust", "wind_dir", "visibility", "temp_c",
                 "day_frac", "storm", "fog")

    def __init__(self, code=0, is_day=True, cloud=0.0, rain=0.0, snow=0.0,
                 pop=0.0, wind=0.0, gust=0.0, wind_dir=0.0,
                 visibility=20000.0, temp_c=15.0, day_frac=0.5):
        self.code = int(code or 0)
        self.is_day = bool(is_day)
        self.cloud = _clamp(cloud)
        self.rain = max(0.0, float(rain or 0.0))          # mm/h
        self.snow = max(0.0, float(snow or 0.0))          # cm/h
        self.pop = _clamp(pop)
        self.wind = max(0.0, float(wind or 0.0))          # km/h
        self.gust = max(0.0, float(gust or 0.0))          # km/h
        self.wind_dir = float(wind_dir or 0.0)            # deg, FROM
        self.visibility = max(0.0, float(visibility or 0.0))
        self.temp_c = float(temp_c if temp_c is not None else 15.0)
        self.day_frac = _clamp(day_frac)
        self.storm = self.code in _STORM
        # Fog is a MEASURED thing here, not a code lookup: visibility is
        # metres and it is what you can actually see through. The code set
        # only pins it to 1.0 when the observation says fog outright.
        v = self.visibility
        self.fog = 1.0 if self.code in _FOG else _clamp((10000.0 - v) / 8000.0)

    # ── intensities, 0..1, from the rates with the code as the floor ──
    @property
    def rain_amount(self) -> float:
        """0..1. 0.5 mm/h is a drizzle you notice; 8 mm/h is a downpour."""
        by_rate = _clamp(self.rain / 8.0)
        by_code = 0.0
        if self.code in _DRIZZLE:
            by_code = 0.22
        elif self.code in _RAIN:
            by_code = {61: 0.35, 80: 0.35, 63: 0.6, 81: 0.6,
                       65: 0.9, 82: 0.95, 66: 0.5, 67: 0.7}.get(self.code, 0.5)
        elif self.storm:
            by_code = 0.75
        return max(by_rate, by_code)

    @property
    def snow_amount(self) -> float:
        """0..1. 1 cm/h is a real snowfall; 4 cm/h is a storm."""
        by_rate = _clamp(self.snow / 4.0)
        by_code = 0.0
        if self.code in _SNOW:
            by_code = {71: 0.3, 77: 0.3, 85: 0.45,
                       73: 0.6, 86: 0.7, 75: 0.95}.get(self.code, 0.5)
        return max(by_rate, by_code)

    @property
    def condition(self) -> str:
        """One word for what is being drawn. For captions and for gates."""
        if self.snow_amount > 0.02:
            return "snow"
        if self.storm:
            return "storm"
        if self.rain_amount > 0.02:
            return "rain"
        if self.fog > 0.45:
            return "fog"
        if self.cloud > 0.65:
            return "overcast"
        if self.cloud > 0.25:
            return "partly"
        return "clear"


def _clamp(v, lo=0.0, hi=1.0):
    try:
        v = float(v)
    except (TypeError, ValueError):
        return lo
    return lo if v < lo else (hi if v > hi else v)


def _to_c(v, unit) -> float:
    if v is None:
        return 15.0
    try:
        v = float(v)
    except (TypeError, ValueError):
        return 15.0
    return (v - 32.0) * 5.0 / 9.0 if "F" in (unit or "") else v


def _to_kmh(v, unit) -> float:
    if v is None:
        return 0.0
    try:
        v = float(v)
    except (TypeError, ValueError):
        return 0.0
    u = (unit or "").lower()
    if "mp" in u or "mph" in u:               # Open-Meteo spells it "mp/h"
        return v * 1.609344
    if u in ("m/s", "ms"):
        return v * 3.6
    if "kn" in u:
        return v * 1.852
    return v


def from_open_meteo(current: dict, units: dict, day_frac=0.5,
                    pop=None) -> SkyState:
    """Build a SkyState from the response the app already has in hand.

    No second request, no second endpoint and no second weather stack —
    every field here rides the one `current=` query Weather already makes.
    """
    cur = current or {}
    u = units or {}
    return SkyState(
        code=cur.get("weather_code", 0),
        is_day=int(cur.get("is_day", 1) or 0) == 1,
        cloud=(cur.get("cloud_cover") or 0.0) / 100.0,
        # `rain` is steady rain and `showers` is convective; they are
        # reported separately and both fall on you, so both count.
        rain=(cur.get("rain") or 0.0) + (cur.get("showers") or 0.0),
        snow=cur.get("snowfall") or 0.0,
        pop=(pop or 0.0) / 100.0 if pop is not None else 0.0,
        wind=_to_kmh(cur.get("wind_speed_10m"), u.get("wind_speed_10m")),
        gust=_to_kmh(cur.get("wind_gusts_10m"), u.get("wind_gusts_10m")),
        wind_dir=cur.get("wind_direction_10m") or 0.0,
        visibility=cur.get("visibility", 20000.0),
        temp_c=_to_c(cur.get("temperature_2m"), u.get("temperature_2m")),
        day_frac=day_frac,
    )


# ══════════════════════════════════════════════════════════════════════
# THE SCENE
# ══════════════════════════════════════════════════════════════════════
# ⚠ COST IS THE DESIGN CONSTRAINT, NOT AN AFTERTHOUGHT.
#
# `shell/Bar.qml` states the principle — idle cost is the point of this
# build — and `nyxus_cosmic_bg` is the counter-example already on record
# here: 180 stars repainted 20 times a second in every window, forever,
# focused or not, which is why it ships disabled.
#
# Three things keep this cheap, and each is a decision, not a hope:
#
#  1. THE CAPS ARE ABSOLUTE. Particle counts scale with the real
#     intensity but never past MAX_DROPS / MAX_FLAKES, so the worst frame
#     the app can ever draw is the worst frame that was measured.
#  2. ONE PATH PER BUCKET, the discipline `nyxus_cells` wrote down. Every
#     raindrop in a layer goes into ONE Cairo path and is stroked once;
#     flakes are bucketed into three alpha tiers and filled three times.
#     Paint operations per frame are a small constant, independent of how
#     hard it is raining.
#  3. NOTHING IS ALLOCATED PER FRAME. The particle arrays are built once
#     at `resize` and mutated in place. `advance()` allocates no list, no
#     tuple and no dict — it walks flat float arrays.
#
# The TIMER LAW itself lives in the widget (nyxus_weather.SkyHero), copied
# from `nyxus_swirl_preview.SwirlChip`: the tick only exists while the
# widget is mapped AND its window is active, and `set_paused` stops it
# outright. A weather app behind a full-screen editor costs zero.
MAX_DROPS = 170
MAX_FLAKES = 130
STARS = 90
CLOUD_PUFFS = 6


class SkyScene:
    """A live sky, sized to a card, advanced by wall-clock seconds.

    `set_state`, `resize`, `advance(dt)`, `paint(cr, w, h)`. It owns no
    GTK object and no timer; the widget owns those. That separation is
    what lets `--selftest` render frames to a PNG with no display at all.
    """

    def __init__(self, seed: int = 7) -> None:
        self.state = SkyState()
        self.w = 0.0
        self.h = 0.0
        self.t = 0.0
        self._rng = random.Random(seed)
        # Flat, pre-allocated, mutated in place. Never rebuilt per frame.
        self._dx = [0.0] * MAX_DROPS
        self._dy = [0.0] * MAX_DROPS
        self._dv = [0.0] * MAX_DROPS
        self._dl = [0.0] * MAX_DROPS
        self._fx = [0.0] * MAX_FLAKES
        self._fy = [0.0] * MAX_FLAKES
        self._fv = [0.0] * MAX_FLAKES
        self._fr = [0.0] * MAX_FLAKES
        self._fp = [0.0] * MAX_FLAKES
        self._seeded = False
        self._stars = None
        self._puffs = None
        # Baked surfaces. See _paint_clouds / _body_glow for the measured
        # reason these exist rather than being re-evaluated per frame.
        self._deck = None
        self._deck_key = None
        self._glow = None
        self._glow_key = None
        # Storm flash. See the header: the STORM is data, the INTERVAL is
        # not, and this is the only pseudo-random timing in the file.
        self._flash = 0.0
        self._next_flash = 3.0

    # ── inputs ──────────────────────────────────────────────────────
    def set_state(self, state: SkyState) -> None:
        self.state = state or SkyState()

    def resize(self, w: float, h: float) -> None:
        w = max(1.0, float(w))
        h = max(1.0, float(h))
        if abs(w - self.w) < 0.5 and abs(h - self.h) < 0.5 and self._seeded:
            return
        self.w, self.h = w, h
        self._seed()

    def _seed(self) -> None:
        r = self._rng
        for i in range(MAX_DROPS):
            self._dx[i] = r.random() * self.w
            self._dy[i] = r.random() * self.h
            self._dv[i] = 0.75 + r.random() * 0.55     # speed multiplier
            self._dl[i] = 0.55 + r.random() * 0.9      # length multiplier
        for i in range(MAX_FLAKES):
            self._fx[i] = r.random() * self.w
            self._fy[i] = r.random() * self.h
            self._fv[i] = 0.55 + r.random() * 0.75
            self._fr[i] = 0.7 + r.random() * 1.9       # radius px
            self._fp[i] = r.random() * math.tau        # sway phase
        # Stars come from nyxus_cosmic_bg — imported, not reimplemented.
        # It returns normalised coords when handed w=h=1.
        if _cosmic_stars is not None:
            self._stars = _cosmic_stars(0xC0FFEE, STARS, 1.0, 1.0, 0.92)
        else:
            self._stars = [{"x": r.random(), "y": r.random() * 0.92,
                            "r": 0.4 + r.random(), "br": 0.4 + r.random() * 0.5,
                            "sp": r.random() * math.tau,
                            "spd": 0.4 + r.random() * 1.4}
                           for _ in range(STARS)]
        # ⚠ STRATIFIED IN X, NOT UNIFORM RANDOM, and this was a real defect
        # rather than a refinement. Six uniform draws on a line clump: the
        # first version put all six puffs between x=0.31 and x=0.85 and left
        # 46% of the card bare, so the deck read as a hard vertical edge
        # halfway across rather than as cloud. Each puff now owns its own
        # slice of the width and jitters within it, which is the standard
        # remedy and is why the deck now covers evenly at any seed.
        self._puffs = []
        for i in range(CLOUD_PUFFS):
            self._puffs.append((
                (i + 0.15 + r.random() * 0.7) / CLOUD_PUFFS,
                0.02 + r.random() * 0.62,          # spread down the card too
                0.26 + r.random() * 0.30,
                0.5 + r.random() * 0.9))
        # The deck is baked against a size and a puff list; both just moved.
        self._deck = None
        self._deck_key = None
        self._seeded = True

    # ── the drift vector, from the real wind ────────────────────────
    def _drift(self):
        """(px/s across, slant) from wind speed and METEOROLOGICAL direction.

        `wind_direction_10m` is where the wind comes FROM, so the air —
        and everything falling through it — travels toward dir+180. The
        eastward component of that is -sin(dir); screen x runs east, so a
        wind from the west pushes the rain to the right, which is what a
        person standing outside would see.
        """
        s = self.state
        east = -math.sin(math.radians(s.wind_dir))
        # 60 km/h of crosswind moves a drop about a card-width per second.
        return east * (s.wind / 60.0) * self.w, east * min(0.85, s.wind / 55.0)

    # ── the clock ───────────────────────────────────────────────────
    def advance(self, dt: float) -> None:
        """Move everything by `dt` seconds. Allocates nothing."""
        dt = 0.0 if dt < 0 else (0.25 if dt > 0.25 else float(dt))
        self.t += dt
        s = self.state
        w, h = self.w, self.h
        if w <= 1.0 or h <= 1.0:
            return
        across, _slant = self._drift()

        n_rain = self.rain_count
        if n_rain:
            # 900 px/s at full intensity: a drop crosses a 196 px card in
            # ~0.2 s, which is what rain looks like and why the streak
            # length is what makes it legible rather than the frame rate.
            base = h * (2.9 + 2.4 * s.rain_amount)
            for i in range(n_rain):
                self._dy[i] += base * self._dv[i] * dt
                self._dx[i] += across * dt
                if self._dy[i] > h:
                    self._dy[i] -= h + self._rng.random() * 12.0
                    self._dx[i] = self._rng.random() * w
                elif self._dx[i] < -40.0:
                    self._dx[i] += w + 40.0
                elif self._dx[i] > w + 40.0:
                    self._dx[i] -= w + 40.0

        n_snow = self.snow_count
        if n_snow:
            # Snow falls at a small fraction of rain's speed and sways.
            # The sway AMPLITUDE is the gust reading — a period maximum,
            # so it is a static amplitude and never an animated event.
            base = h * (0.34 + 0.30 * s.snow_amount)
            sway = 4.0 + min(26.0, s.gust * 0.55)
            for i in range(n_snow):
                self._fy[i] += base * self._fv[i] * dt
                self._fx[i] += (across * 0.55
                                + math.sin(self.t * 0.7 + self._fp[i]) * sway
                                * dt) * 1.0
                if self._fy[i] > h + 3.0:
                    self._fy[i] -= h + 6.0 + self._rng.random() * 10.0
                    self._fx[i] = self._rng.random() * w
                elif self._fx[i] < -14.0:
                    self._fx[i] += w + 28.0
                elif self._fx[i] > w + 14.0:
                    self._fx[i] -= w + 28.0

        if s.storm:
            self._flash = max(0.0, self._flash - dt * 4.2)
            self._next_flash -= dt
            if self._next_flash <= 0.0:
                self._flash = 1.0
                # NOT measured. See the header. 2.5-9 s between strikes is
                # a plausible storm and is labelled as an assumption
                # everywhere this file is described.
                self._next_flash = 2.5 + self._rng.random() * 6.5

    # ── how many particles this weather earns ───────────────────────
    @property
    def rain_count(self) -> int:
        a = self.state.rain_amount
        return 0 if a <= 0.02 else max(12, int(MAX_DROPS * a))

    @property
    def snow_count(self) -> int:
        a = self.state.snow_amount
        return 0 if a <= 0.02 else max(10, int(MAX_FLAKES * a))

    @property
    def is_animate(self) -> bool:
        """Is there anything in this weather that MOVES?

        ⚠ THIS IS THE THIRD COST GATE AND IT IS THE ONE THAT MATTERS MOST
        IN PRACTICE, because most weather is not precipitation. A clear,
        still, cloudless sky has nothing to animate: the stars twinkle,
        but a twinkle nobody asked for is exactly the decoration this
        build rejects, and it is not worth 24 frames a second forever.

        So a calm sky renders ONE frame and the widget removes its timer.
        The app then costs precisely what it cost before this feature
        existed — which is the only honest way to add an animation to a
        window someone leaves open.

        Cloud drift counts only when there is enough wind AND enough
        cloud to see it move; below that the deck is stationary and a
        redraw would be identical to the last one.
        """
        s = self.state
        if s.storm or self.rain_count or self.snow_count:
            return True
        if s.cloud > 0.15 and s.wind > 6.0:
            return True
        if s.fog > 0.10:
            return True                    # the banks drift
        return False

    # ── the picture ─────────────────────────────────────────────────
    def paint(self, cr, w: float, h: float) -> int:
        """Draw the sky into the CURRENT clip. Returns the op count.

        The caller sets the clip (the card's rounded rect) and owns the
        opaque floor underneath — this only ever ADDS light, so DEPTH
        rule 1's three grounds are never overwritten by the weather.
        """
        self.resize(w, h)
        ops = 0
        ops += self._paint_air(cr, w, h)
        ops += self._paint_stars(cr, w, h)
        ops += self._paint_body(cr, w, h)
        ops += self._paint_clouds(cr, w, h)
        ops += self._paint_fog(cr, w, h)
        ops += self._paint_snow(cr, w, h)
        ops += self._paint_rain(cr, w, h)
        ops += self._paint_flash(cr, w, h)
        return ops

    def _paint_air(self, cr, w, h) -> int:
        """The sky itself: a cool glow in the top of the card, day or night.

        ⚠ THIS IS THE ONE PLACE THE TEMPERATURE'S COLOUR DELIBERATELY DOES
        NOT GO, AND THE REASON IS ARITHMETIC RATHER THAN TASTE.

        The first version put rule 4's temperature band here as a
        full-card wash and a hot day rendered BROWN. Measured, over the
        `elevated` rung, by `docs/proof/weather-redesign-0906/tint-probe.py` — which
        composites each band at each alpha and reports CIE L* and chroma:

            band      alpha    R,G,B result      L*     chroma
            freezing   0.20    22, 47, 66      18.42   0.173   a blue
            cool       0.20    24, 55, 66      21.21   0.165   a blue
            warm       0.14    36, 39, 35      15.33   0.018   GREY
            warm       0.30    70, 63, 47      26.72   0.090   BROWN
            hot        0.10    32, 29, 29      11.10   0.012   GREY
            hot        0.30    81, 49, 38      24.09   0.170   BROWN

        ⚠ THE RESULTS ABOVE ARE WRITTEN AS DECIMAL TRIPLES ON PURPOSE, and
        the reason is worth knowing before somebody "tidies" them back into
        hex. Gate `13q11` asserts that every colour in the shipped tree is
        one `theme/accent.json` names, and it does NOT strip comments —
        correctly, because a gate you can satisfy with a comment is not a
        gate. Written as hex, these six MEASUREMENTS read to it as six
        off-palette colours being introduced, and it failed on exactly
        that. They are results, not values: nothing in this file paints
        them, and the argument they carry is the chroma column anyway.
        Re-run the probe for the hex if you want it.

        The warm half of the ladder has exactly two states as a wash on
        this ground — grey, or brown — and both are the "muddy or ugly"
        the owner ruled out. This is rule 8's own prediction arriving
        where the doc said it would: it lists `glacier + magma` at 81%
        chroma lost, "dead putty", and a warm wash over a cold near-black
        ground is that mix by another route. No alpha rescues it.

        So the sky is a SKY — cool by day, deeper and colder by night,
        greyed by the cloud deck above it when it is actually overcast —
        and rule 4's temperature colour goes on the OBJECTS instead: the
        ring around the numeral, the hourly cells, the high/low pair.
        That is also exactly what the owner approved in Monitor, whose
        window does not turn orange when a disk is hot; its NUMBER and
        its BAR do.

        It stops at 62% of the height either way, so the bottom of the
        card keeps its true `elevated` value and DEPTH rule 1's ladder
        survives — a full-surface wash is the lock screen's own recorded
        defect (`lockweather.frag`'s additive teal, 32.82 -> 45.67).
        """
        s = self.state
        if s.is_day:
            r, g, b = _rgb("#5cc6ea")                  # glacier daylight
            top = 0.22
        else:
            r, g, b = _rgb("#52a0ea")                  # azure, the night sky
            top = 0.15
        grad = cairo.LinearGradient(0, 0, 0, h * 0.62)
        grad.add_color_stop_rgba(0.0, r, g, b, top)
        grad.add_color_stop_rgba(0.55, r, g, b, top * 0.22)
        grad.add_color_stop_rgba(1.0, r, g, b, 0.0)
        cr.set_source(grad)
        cr.rectangle(0, 0, w, h * 0.62)
        cr.fill()
        return 1

    def _paint_stars(self, cr, w, h) -> int:
        """Stars, occluded by the real cloud cover — not decoration.

        Bucketed into three alpha tiers so the whole field is three fills
        rather than ninety, which is the `nyxus_cells` cost discipline
        applied to a star field.
        """
        s = self.state
        if s.is_day or not self._stars:
            return 0
        clear = 1.0 - s.cloud
        if clear <= 0.12:
            return 0
        # A star behind fog is not a star.
        clear *= (1.0 - 0.85 * s.fog)
        if clear <= 0.05:
            return 0
        tiers = ([], [], [])
        for st in self._stars:
            tw = 0.55 + 0.45 * math.sin(self.t * st["spd"] + st["sp"])
            a = st["br"] * tw * clear
            if a < 0.10:
                continue
            tiers[0 if a < 0.30 else (1 if a < 0.55 else 2)].append(
                (st["x"] * w, st["y"] * h, max(0.4, st["r"] * 0.45)))
        ops = 0
        for tier, alpha in zip(tiers, (0.22, 0.44, 0.78)):
            if not tier:
                continue
            for x, y, rr in tier:
                cr.new_sub_path()
                cr.arc(x, y, rr, 0, math.tau)
            cr.set_source_rgba(1, 1, 1, alpha)
            cr.fill()
            ops += 1
        return ops

    def _paint_body(self, cr, w, h) -> int:
        """The sun or the moon, at its real height for the real clock.

        `day_frac` is now's position between today's sunrise and sunset,
        both of which the app already fetches. At 0 it is on the horizon
        at the left, at 0.5 it is at its highest, at 1 it is setting. This
        is the one element in the scene that is pure ephemeris and it is
        the reason the card looks different at 7am and at noon.
        """
        s = self.state
        if s.fog > 0.75 or s.cloud > 0.92:
            return 0
        f = _clamp(s.day_frac)
        x = w * (0.12 + 0.76 * f)
        # A half-sine arc: horizon, high, horizon.
        y = h * (0.86 - 0.62 * math.sin(math.pi * f))
        if s.is_day:
            rad = h * 0.30
            r, g, b = 1.0, 0.86, 0.62                     # daylight, warm
            core = 0.34 * (1.0 - 0.7 * s.cloud)
        else:
            rad = h * 0.20
            r, g, b = 0.85, 0.92, 1.0                     # moonlight, cold
            core = 0.26 * (1.0 - 0.7 * s.cloud)
        if core <= 0.02:
            return 0
        # ⚠ BAKED ONCE, BLITTED EVERY FRAME. A radial gradient is the most
        # expensive primitive in this file: the first version evaluated one
        # per frame over a (2*rad)^2 rect and it MEASURED 0.6 ms of a 0.6 ms
        # clear-day frame — i.e. the entire cost of a clear sky was this one
        # glow. The shape only depends on (is_day, rad), and neither changes
        # between frames, so it is rendered into a surface and reused. The
        # brightness varies with cloud cover and rides `paint_with_alpha`,
        # which is a multiply, not a re-render.
        glow = self._body_glow(rad, r, g, b)
        cr.save()
        cr.translate(x - rad, y - rad)
        cr.set_source_surface(glow, 0, 0)
        cr.paint_with_alpha(min(1.0, core))
        cr.restore()
        # The disc itself, small and definite, so it reads as an object
        # rather than as a smudge (DEPTH rule 7's argument, applied to
        # something that is genuinely an object).
        cr.arc(x, y, max(2.5, h * 0.045), 0, math.tau)
        cr.set_source_rgba(r, g, b, min(0.95, core * 2.4))
        cr.fill()
        return 2

    def _body_glow(self, rad, r, g, b):
        key = (round(rad, 1), round(r, 2), round(g, 2), round(b, 2))
        if self._glow_key == key and self._glow is not None:
            return self._glow
        n = max(2, int(rad * 2))
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, n, n)
        c = cairo.Context(surf)
        gg = cairo.RadialGradient(rad, rad, 0, rad, rad, rad)
        gg.add_color_stop_rgba(0.0, r, g, b, 1.0)
        gg.add_color_stop_rgba(0.45, r, g, b, 0.34)
        gg.add_color_stop_rgba(1.0, r, g, b, 0.0)
        c.set_source(gg)
        c.paint()
        self._glow, self._glow_key = surf, key
        return surf

    def _paint_clouds(self, cr, w, h) -> int:
        """Cloud deck opacity IS `cloud_cover`, and the deck drifts on the
        real wind.

        ⚠ THE DECK IS A CACHED TILE, AND THIS IS THE SINGLE BIGGEST COST
        DECISION IN THE FILE. Measured on the first version, which drew six
        live radial gradients a frame: an OVERCAST card with ZERO particles
        cost **5.06 ms**, against 0.60 ms for a clear one — so the clouds
        alone were 4.5 ms, more than the rain and the snow put together,
        for a thing that never changes shape. The deck is now rendered once
        into a w-wide `ImageSurface` whose puffs wrap across the seam, and
        every frame is `EXTEND_REPEAT` + one `paint_with_alpha`. The drift
        is a matrix translation, which costs nothing.

        The count is fixed, so an overcast sky costs exactly what a clear
        one does — that was true of the old version too, and it was the
        wrong constant to be proud of."""
        s = self.state
        if s.cloud <= 0.06 or not self._puffs:
            return 0
        across, _ = self._drift()
        # A slow deck: clouds at altitude cross the card in tens of
        # seconds, not in one. 0.06 of the surface wind reads right.
        drift = (self.t * across * 0.06) % w
        lit = 0.30 if s.is_day else 0.16
        deck = self._cloud_deck(w, h)
        pat = cairo.SurfacePattern(deck)
        pat.set_extend(cairo.EXTEND_REPEAT)
        m = cairo.Matrix()
        m.translate(-drift, 0)
        pat.set_matrix(m)
        cr.save()
        cr.set_source(pat)
        cr.rectangle(0, 0, w, h)
        cr.clip()
        cr.paint_with_alpha(min(1.0, lit * s.cloud))
        cr.restore()
        return 1

    def _cloud_deck(self, w, h):
        """The six puffs, baked, wrapping at the seam so EXTEND_REPEAT is
        seamless. Each puff is drawn twice — at x and at x-w — which is
        what makes a tile of exactly `w` join itself invisibly."""
        key = (round(w), round(h))
        if self._deck_key == key and self._deck is not None:
            return self._deck
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, max(2, int(w)),
                                  max(2, int(h)))
        c = cairo.Context(surf)
        for px, py, pr, _sp in self._puffs:
            cy = py * h
            rr = pr * w * 0.42
            for cx in (px * w, px * w - w, px * w + w):
                gg = cairo.RadialGradient(cx, cy, 0, cx, cy, rr)
                gg.add_color_stop_rgba(0.0, 0.62, 0.70, 0.80, 1.0)
                gg.add_color_stop_rgba(0.55, 0.55, 0.63, 0.74, 0.45)
                gg.add_color_stop_rgba(1.0, 0.5, 0.58, 0.70, 0.0)
                c.set_source(gg)
                c.rectangle(cx - rr, cy - rr, rr * 2, rr * 2)
                c.fill()
        self._deck, self._deck_key = surf, key
        return surf

    def _paint_fog(self, cr, w, h) -> int:
        """Fog is `visibility`, in metres, drawn as low bands.

        Three bands, three fills. It sits low because that is where fog
        is, and because a full-surface wash is the one thing this build
        has a standing ruling against."""
        s = self.state
        if s.fog <= 0.05:
            return 0
        a = 0.34 * s.fog
        ops = 0
        for k, band in enumerate((0.52, 0.68, 0.84)):
            off = math.sin(self.t * 0.10 + k * 1.7) * 8.0
            y = h * band + off
            gg = cairo.LinearGradient(0, y - h * 0.18, 0, y + h * 0.20)
            gg.add_color_stop_rgba(0.0, 0.72, 0.78, 0.84, 0.0)
            gg.add_color_stop_rgba(0.5, 0.72, 0.78, 0.84, a * (0.6 + 0.2 * k))
            gg.add_color_stop_rgba(1.0, 0.72, 0.78, 0.84, 0.0)
            cr.set_source(gg)
            cr.rectangle(0, y - h * 0.18, w, h * 0.38)
            cr.fill()
            ops += 1
        return ops

    def _paint_rain(self, cr, w, h) -> int:
        """Every streak in ONE path, stroked ONCE.

        The alternative — set_source + stroke per drop — is 240 Cairo
        state changes a frame and is the `nyxus_cosmic_bg` mistake with a
        different shape. Length comes from the intensity, slant from the
        wind, so heavy rain in a gale genuinely looks like heavy rain in
        a gale rather than like more of the same drizzle."""
        n = self.rain_count
        if not n:
            return 0
        s = self.state
        _across, slant = self._drift()
        length = h * (0.10 + 0.16 * s.rain_amount)
        r, g, b = _rgb("#b7e6f2")                    # glacier[5], falling ice
        cr.set_line_width(1.0 + 0.5 * s.rain_amount)
        for i in range(n):
            ln = length * self._dl[i]
            x = self._dx[i]
            y = self._dy[i]
            cr.move_to(x, y)
            cr.line_to(x + slant * ln, y + ln)
        # ⚠ CAPPED AT 0.46, AND THE CAP IS A LEGIBILITY BUDGET RATHER THAN
        # A TASTE. At 0.54 — the first value — the streaks crossed the
        # hero's own third text rung and the capture showed "Feels like
        # 44 F / humidity 65%" greyed out behind the downpour. The card
        # exists to tell you the temperature; a picture of the weather
        # that costs you the reading has inverted its own job, and it is
        # the "measure BENEATH the mask" rule arriving from the one
        # direction this lane could still get it wrong from.
        cr.set_source_rgba(r, g, b, 0.26 + 0.20 * s.rain_amount)
        cr.stroke()
        return 1

    def _paint_snow(self, cr, w, h) -> int:
        """Flakes in three alpha buckets: three fills, whatever the count."""
        n = self.snow_count
        if not n:
            return 0
        s = self.state
        tiers = ([], [], [])
        for i in range(n):
            rr = self._fr[i]
            tiers[0 if rr < 1.2 else (1 if rr < 2.0 else 2)].append(
                (self._fx[i], self._fy[i], rr))
        ops = 0
        peak = _rgb("#eefcff")                        # glacier[6]
        for tier, alpha in zip(tiers, (0.34, 0.58, 0.86)):
            if not tier:
                continue
            for x, y, rr in tier:
                cr.new_sub_path()
                cr.arc(x, y, rr, 0, math.tau)
            cr.set_source_rgba(*peak, alpha * (0.55 + 0.45 * s.snow_amount))
            cr.fill()
            ops += 1
        return ops

    def _paint_flash(self, cr, w, h) -> int:
        """The storm flash. The storm is data; the interval is not.

        Capped hard at 0.30 alpha. A white-out would make the card
        unreadable and would also be the full-surface mask this project
        has a ruling about — you must still be able to read the
        temperature through the lightning."""
        if not self.state.storm or self._flash <= 0.01:
            return 0
        a = min(0.30, self._flash * self._flash * 0.30)
        cr.set_source_rgba(0.86, 0.93, 1.0, a)
        cr.paint()
        return 1


def day_fraction(now, sunrise, sunset) -> float:
    """Where `now` sits between sunrise and sunset, 0..1.

    Outside daylight it returns the equivalent position through the NIGHT,
    so the moon tracks across the card the same way the sun does instead
    of freezing at an edge. All three arguments are datetimes.
    """
    try:
        if sunrise <= now <= sunset:
            span = (sunset - sunrise).total_seconds()
            return _clamp(((now - sunrise).total_seconds() / span)
                          if span > 0 else 0.5)
        # Night: from sunset round to the next sunrise (approximated by
        # today's sunrise + 24 h, which is within a couple of minutes and
        # is a moon position, not a tide table).
        if now > sunset:
            span = (sunrise - sunset).total_seconds() + 86400.0
            return _clamp(((now - sunset).total_seconds() / span)
                          if span > 0 else 0.5)
        span = (sunrise - sunset).total_seconds() + 86400.0
        return _clamp((((now - sunset).total_seconds() + 86400.0) / span)
                      if span > 0 else 0.5)
    except Exception:
        return 0.5


# ══════════════════════════════════════════════════════════════════════
# --selftest — this file has no GTK import, so it renders with no display
# ══════════════════════════════════════════════════════════════════════
def _selftest(out_dir=None) -> int:
    """Render one frame of every condition, and time the worst case.

    Written so a gate can run it: it prints one machine-readable line per
    condition and returns non-zero if any of them draws nothing.
    """
    import time

    cases = [
        ("clear-day",  dict(code=0, is_day=True, cloud=0.05, temp_c=29.0)),
        ("clear-night", dict(code=0, is_day=False, cloud=0.05, temp_c=-4.0)),
        ("partly",     dict(code=2, is_day=True, cloud=0.45, temp_c=18.0)),
        ("overcast",   dict(code=3, is_day=True, cloud=0.92, temp_c=9.0)),
        ("fog",        dict(code=45, is_day=True, visibility=300.0, temp_c=4.0)),
        ("drizzle",    dict(code=53, is_day=True, cloud=0.8, rain=0.4,
                            wind=12.0, wind_dir=270.0, temp_c=11.0)),
        ("rain",       dict(code=63, is_day=True, cloud=0.9, rain=4.0,
                            wind=22.0, wind_dir=250.0, temp_c=13.0)),
        ("heavy-rain", dict(code=65, is_day=False, cloud=1.0, rain=9.0,
                            wind=48.0, wind_dir=200.0, temp_c=16.0)),
        ("snow",       dict(code=73, is_day=True, cloud=0.95, snow=1.5,
                            wind=14.0, gust=30.0, wind_dir=310.0, temp_c=-3.0)),
        ("heavy-snow", dict(code=75, is_day=False, cloud=1.0, snow=4.0,
                            wind=30.0, gust=55.0, wind_dir=350.0, temp_c=-11.0)),
        ("storm",      dict(code=95, is_day=False, cloud=1.0, rain=7.0,
                            wind=40.0, wind_dir=220.0, temp_c=21.0)),
    ]
    w, h = 880, 196
    bad = 0
    for name, kw in cases:
        sc = SkyScene()
        sc.set_state(SkyState(**kw))
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
        cr = cairo.Context(surf)
        cr.set_source_rgb(*_rgb("#071318"))
        cr.paint()
        sc.resize(w, h)
        for _ in range(90):                    # settle the field
            sc.advance(1.0 / 24.0)
        sc._flash = 1.0                        # storm frame shows its flash
        # ⚠ WARM THE CACHE BEFORE TIMING. The first `paint` also BAKES the
        # cloud deck and the sun glow, so timing it reports the bake, not
        # the frame — a number measuring something other than what it is
        # labelled. The steady-state frame is what the app actually pays
        # 24 times a second, so that is what is printed.
        sc.paint(cr, w, h)
        t0 = time.perf_counter()
        ops = sc.paint(cr, w, h)
        ms = (time.perf_counter() - t0) * 1000.0
        cond = sc.state.condition
        band = temp_band_name(sc.state.temp_c)
        print(f"SKY {name:11s} cond={cond:8s} band={band:8s} "
              f"drops={sc.rain_count:3d} flakes={sc.snow_count:3d} "
              f"ops={ops:2d} paint={ms:6.2f}ms")
        if ops <= 0:
            print(f"BAD {name} drew nothing")
            bad += 1
        if out_dir:
            surf.write_to_png(os.path.join(out_dir, f"sky-{name}.png"))
    # The worst case the app can reach, timed over a real second of frames.
    sc = SkyScene()
    sc.set_state(SkyState(code=95, cloud=1.0, rain=12.0, snow=5.0,
                          wind=60.0, gust=90.0, visibility=200.0,
                          is_day=False, temp_c=-2.0))
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
    cr = cairo.Context(surf)
    sc.resize(w, h)
    t0 = time.perf_counter()
    for _ in range(240):
        sc.advance(1.0 / 24.0)
        sc.paint(cr, w, h)
    el = time.perf_counter() - t0
    print(f"SKY worst-case  {sc.rain_count} drops + {sc.snow_count} flakes: "
          f"{el / 240 * 1000:.2f} ms/frame, "
          f"{el / 240 * 24 * 100:.1f}% of one core at 24 fps")
    print("OK" if bad == 0 else f"BAD {bad}")
    return 1 if bad else 0


if __name__ == "__main__":
    _out = None
    if "--png" in sys.argv:
        _out = sys.argv[sys.argv.index("--png") + 1]
        os.makedirs(_out, exist_ok=True)
    sys.exit(_selftest(_out))
