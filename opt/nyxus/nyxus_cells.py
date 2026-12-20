"""NYXUS — the segmented-cell instrument. ONE definition, Cairo side.

Owner, 2026-09-06, with two reference images: *"for stuff like monitoring and
graphs for that type of stuff i want stuff like this"*, and then, on how to
read them: *"i was sending those to try and give you a visual of what i was
thinking in a sense just to go off"*. They are DIRECTIONAL. What they show is
a value counted in LIT CELLS — discrete capsules with air between them, on a
near-black ground, with a tight bloom — instead of a solid bar or a wire.

⚠ THIS FILE IS THE ONLY PLACE THE CELL IS DEFINED IN PYTHON. `nyxus_media.py`
carried a second, hand-rolled copy of the glass recipe and TRK-3275/TRK-3371
removed it precisely because one material defined in two places becomes two
materials that drift. A graph is a material. Vary the PARAMETERS below; never
paste the arithmetic into an app.

──────────────────────────────────────────────────────────────────────────
WHAT WAS MEASURED IN THE REFERENCE, AND WHAT WAS DELIBERATELY NOT COPIED
──────────────────────────────────────────────────────────────────────────
`render-scratch/monitor-refs/22-segmented-capsule-histogram.png`, sampled
per pixel rather than eyeballed (335x597, 47 column groups):

    cell             5 px wide x 27 px tall, soft ends      capsule, upright
    gap between      16 px vertical (59% of the cell)       air is the point
    gap across       1 px                                   columns nearly touch
    ground           (4, 2, 5)                              near-black
    bloom            ~1 px falloff each side                TIGHT, not heavy
    HUE WITHIN A COLUMN   314, 313, 311  /  46, 45, 41, 45, 46
    HUE ACROSS COLUMNS    314 -> 346 -> 15 -> 46 -> 61

**The hue is CONSTANT down a column** — the +-5 deg spread above is
antialiasing — **and it ramps with HORIZONTAL POSITION.** That single
measurement decides the whole design, and it decides it against the obvious
guess:

  * A per-CELL vertical ramp (hot at the top of a tall column) is NOT what
    the reference does. It would also cost a colour lookup per cell.
  * The reference ramps hue with x because it is a SPECTRUM analyser: its x
    axis is frequency. On a monitor, x is TIME, and a hue ramp across time
    is decoration — the exact failure `DESIGN_DEPTH_2026-09-06` rule 4 was
    written to prevent.

So the form is taken whole and the driver is changed: **one hue per column,
chosen by that column's own VALUE.** The result is the same picture — a field
of columns in different hues — arrived at honestly, because a CPU history
climbing 20% -> 90% renders glacier columns stepping through gold into magma
exactly as his image steps magenta into yellow. Every colour on the screen is
then information, which is rule 4 executed literally rather than argued with.

The reference's own palette is out of bounds here anyway, and by arithmetic
rather than taste: its 314 -> 61 sweep is 107 deg wide against rule 8's ~40 deg
ceiling, and it is magenta, next door to a colour with a standing rejection
(TRK-1750, "yes no purple"). The bands this file uses are the shipped three.

Its proportions were not copied either. A 5x27 capsule is 1:5.4, which needs
a 597 px canvas; a sysmon sparkline is 48 px tall, and four cells of vertical
resolution is not a monitor. `cell_metrics()` keeps the QUALITIES — upright
capsule, air between, a countable number of them — and solves for the height
it is actually given.

──────────────────────────────────────────────────────────────────────────
PERFORMANCE — the reason this is written as buckets and not as a loop
──────────────────────────────────────────────────────────────────────────
`shell/BarSpectrum.qml` records a regression of exactly this shape: 384 QColor
allocations 47 times a second. Segmentation multiplies primitives — a 60-column
field at 10 cells each is 600 capsules where there used to be one polyline —
so the naive version is a space heater.

It is not written naively. Cells are BUCKETED BY COLOUR, one path is built per
bucket, and each bucket is painted with a fixed, small number of Cairo
operations. The band function is called once per COLUMN (never per cell), and
the bands are a closed set of three, so:

    Cairo paint operations per field  =  2 x (number of distinct bands)  <= 6

independent of how many cells are lit. Path construction stays O(cells) but is
`cairo_arc` in C with no Python object allocated per cell. Measured cost is in
the brief; the shape of the cost is here.
"""

import math

import cairo

# ── geometry ───────────────────────────────────────────────────────────
# Derived from the reference's ratios, not its absolute pixels (see above).
#
#   DUTY      how much of a cell's pitch is lit. The reference measures
#             27 / (27 + 16) = 0.63. Air is more than a third of the column
#             and that is what makes it read as counted rather than filled.
#   MIN_CELL  below this a capsule is a dot and the segmentation stops
#             reading as segmentation; the renderer falls back to solid.
#   AIM_CELLS how many cells to aim for down a column. The reference's tall
#             columns carry ~14 and its short ones carry 1, so the eye is
#             counting single digits. 10 is that, at the heights this build
#             actually has.
DUTY = 0.63
MIN_CELL = 2.4
MIN_PITCH = 3.6
AIM_CELLS = 10

# ⚠ THE DOT ZONE. This constant was added after LOOKING at the first render
# rather than after reasoning about it, and it is the difference between this
# reading like the owner's reference and reading like a dot-matrix printout.
#
# The first version took the cell count from the height alone. On a 60-sample
# history across 400 px the column is 5.6 px wide, and ten cells down a 96 px
# graph makes each one 6.0 px tall — 5.6 x 6.0, which is a CIRCLE. The
# reference's cell is 5 x 27, i.e. 1:5.4, and its whole character comes from
# the capsule having a long axis. A field of circles has none, so it loses the
# one property that was being copied.
#
# So a cell is never allowed to land near square. It is either clearly
# UPRIGHT (>= 1.6x the column width) or clearly WIDE (<= 0.6x), and which one
# it gets is decided by whether the height can afford an upright cell at a
# useful resolution. Upright is preferred, because that is the reference.
UPRIGHT = 1.6
WIDE = 0.6
MIN_UPRIGHT_CELLS = 5


def cell_metrics(extent, aim=AIM_CELLS, across=None):
    """(pitch, cell) for a run of `extent` px. Solves for the space given.

    `across` is the cell's OTHER dimension — the column width for a vertical
    run, the track height for a horizontal one. When given, the result is
    pushed out of the dot zone (see UPRIGHT / WIDE above). When omitted the
    caller is saying the aspect is already fixed by its own geometry.

    Returns pitch == 0.0 when the extent cannot hold a legible cell, which is
    the caller's signal to draw the thing solid instead. A one-pixel dashed
    smear is worse than an honest bar, and pretending otherwise is how a
    style becomes a defect at small sizes.
    """
    extent = float(extent)
    if extent < MIN_PITCH:
        return 0.0, 0.0
    n = max(1, min(int(aim), int(extent // MIN_PITCH)))
    if across and across > 0:
        across = float(across)
        # UPRIGHT: a cell is at least 1.6x the column width, so the run may
        # hold at most this many. Capping `aim` at it is what makes the cell
        # tall; it never raises the count, so resolution is only ever traded
        # away deliberately.
        n_up = int(extent // ((across * UPRIGHT) / DUTY))
        if n_up >= MIN_UPRIGHT_CELLS:
            n = max(1, min(n, n_up))
        else:
            # Not enough room for a useful STACK of upright cells. Rather than
            # drift into squares, commit to the other side: pack until each
            # cell is a flat segment, which is a VU meter's own idiom and
            # still reads as counted.
            n_wide = int(math.ceil(extent / ((across * WIDE) / DUTY)))
            n = max(n, n_wide)
        n = min(n, int(extent // MIN_PITCH) or 1)
    n = max(1, n)
    pitch = extent / n
    cell = pitch * DUTY
    if cell < MIN_CELL:
        return 0.0, 0.0
    return pitch, cell


def _capsule(cr, x, y, w, h):
    """One lit cell. A stadium — full round on the short axis, so a cell is
    an object with ends rather than a clipped piece of a longer bar."""
    r = min(w, h) / 2.0
    if r <= 0.35:
        cr.rectangle(x, y, w, h)
        return
    if w >= h:
        cr.new_sub_path()
        cr.arc(x + r, y + r, r, math.pi / 2, math.pi * 1.5)
        cr.arc(x + w - r, y + r, r, math.pi * 1.5, math.pi / 2)
    else:
        cr.new_sub_path()
        cr.arc(x + r, y + r, r, math.pi, 0.0)
        cr.arc(x + r, y + h - r, r, 0.0, math.pi)
    cr.close_path()


# ── the one paint step ─────────────────────────────────────────────────
# Every public function below funnels through this. It is the reason the
# draw-call count is O(bands) and not O(cells), and it is the only place the
# bloom is defined.
def _paint(cr, buckets, bloom=0.0, top_a=0.96, foot_a=0.62, axis=None,
           deep_of=None, peak_of=None, ramp=False):
    """buckets: {(r,g,b): [(x, y, w, h), ...]}  ->  <= 2 ops per bucket.

    `axis` is (x0, y0, x1, y1) of the gradient the fill runs along, so a
    column of cells is one colour getting deeper rather than a flat chip.

    ⚠ A CELL IS FLAT NOW, AND THAT IS THE WIDGETS' OWN CONSTRUCTION READ OUT
    OF THE QML RATHER THAN REASONED ABOUT. This function used to ramp every
    cell down its own short axis to that band's deep stop, and it was wrong
    in the one way that matters: the two components it is the Cairo sibling
    of do not do it.

        shell/CellMeter.qml:130-152  delegate Rectangle, `color: bandColor`,
                                     flat, PLUS a child Rectangle anchored to
                                     the top at `height * 0.34` filled with
                                     `Theme.soften(bandPeak, 0.72)`.
        shell/CellSpark.qml:149-160  delegate Rectangle, `color: col.tone`,
                                     flat, and NO catch-light at all.

    Measured on the caged Monitor capture that found this: a 12 px capsule
    ramping glacier[5] -> glacier[3] reads as slate, not as the pale ice bar
    in the owner's reference. The ramp was making a correctly-chosen colour
    render as the wrong one, which is exactly the failure this whole sweep is
    about — it is just wearing a gradient instead of a hex.

    So the default is now FLAT + the meter's catch-light:

      `peak_of(rgb) -> rgb`  the band's catch-light rung. When given, each
                             cell gets CellMeter's own highlight: a rounded
                             bar across the top 34% of the cell at 0.72. This
                             is what a METER cell has and a SPARK cell does
                             not, which is why it is a parameter and not a
                             constant — the difference is real and it is in
                             the QML.
      `ramp=True`            opts back into the old vertical falloff. Nothing
                             in the build asks for it today; it is kept
                             because a large cell genuinely could read it,
                             and deleting it would only mean the next person
                             re-derives it worse.

    ⚠ `deep_of(rgb) -> rgb` IS RULE 8 AND ONLY APPLIES UNDER `ramp`. Fading a
    band's glow to the SAME hex at lower alpha is not "one colour getting
    deeper" — it is one colour getting more transparent, so the foot of every
    column takes its colour from whatever is behind the graph. `deep_of` hands
    back that band's OWN shipped deep stop, so the ramp lands on a colour the
    palette actually contains and no sample between the two stops leaves the
    hue. When it is absent the alpha falloff is used instead, which is honest
    for an app accent with no registered deep end but is not the preferred
    path.

    ⚠ `bloom` DEFAULTS TO OFF, AND THAT IS A MEASURED DECISION, NOT A
    PREFERENCE. It strokes the same path once, wider and faint. It was on at
    1.0 first, because the reference images clearly glow. Then both were
    rendered and compared at bloom 0.0 / 0.6 / 1.0
    (`render-scratch/bloomcmp.py`) and the three are almost indistinguishable:
    on a cell 5 px across, a 1 px halo in the cell's own colour over a
    near-black ground has nowhere to fall off, so all the stroke does is make
    the capsule slightly fatter.

    What it does do is cost. Timed on one 60-column field, median of 40 runs:

        bloom off   1.53 ms
        bloom on    3.56 ms      +133%, i.e. 57% of the draw

    Two milliseconds for an effect that cannot be seen in a side-by-side is
    not a trade, and `Bar.qml` states the principle this build is held to:
    idle cost is the point. The reference's glow comes from large soft
    sources; a 5 px capsule has no room for one, and faking it with a stroke
    buys nothing. The parameter stays because it is real and it will read at
    larger cell sizes — it is simply not paid for by default.
    """
    for rgb, cells in buckets.items():
        if not cells:
            continue
        cr.new_path()
        for (x, y, w, h) in cells:
            _capsule(cr, x, y, w, h)
        if bloom > 0.0:
            cr.set_source_rgba(*rgb, 0.16)
            cr.set_line_width(bloom * 2.0)
            cr.stroke_preserve()
        if ramp and axis:
            deep = deep_of(rgb) if deep_of else None
            g = cairo.LinearGradient(*axis)
            g.add_color_stop_rgba(0.0, *rgb, top_a)
            if deep:
                g.add_color_stop_rgba(1.0, *deep, max(top_a, foot_a))
            else:
                g.add_color_stop_rgba(1.0, *rgb, foot_a)
            cr.set_source(g)
        else:
            cr.set_source_rgba(*rgb, top_a)
        cr.fill()

        # ── the catch-light, per cell, exactly as CellMeter draws it ──────
        # A rounded bar across the top 34% of the cell, inset 0.5 px on each
        # side, at 0.72 of the band's peak rung. It is drawn per CELL and not
        # once across the run, which is the whole point rule 7 makes at the
        # smallest scale in the build: a cell is an OBJECT with its own lit
        # top edge, not a chip sliced off one longer bar.
        #
        # ⚠ THE `>= 6` FLOOR IS THE QML'S OWN (`visible: parent.height >= 6`).
        # Below it the highlight is taller than the antialiasing and the cell
        # reads as two stacked colours instead of one lit capsule.
        if peak_of is None:
            continue
        peak = peak_of(rgb)
        if not peak:
            continue
        cr.new_path()
        drew = False
        for (x, y, w, h) in cells:
            if h < 6.0:
                continue
            lit_h = max(1.0, h * 0.34)
            _capsule(cr, x + 0.5, y + 0.5, max(0.0, w - 1.0), lit_h)
            drew = True
        if drew:
            cr.set_source_rgba(*peak, 0.72)
            cr.fill()


# ⚠ MIN_COL, AND THE DEFECT THAT PRODUCED IT. Found by capturing Monitor on
# the owner's real screen, not by reading the code: his CPU and MEMORY
# histories are ~120 samples and the graph is ~270 px wide, so a column came
# out 1.2 px across. `cell_metrics` was perfectly happy — the CELLS cleared
# every minimum — and the field rendered as a cramped hairline smear with no
# capsule visible anywhere in it. The reference's own density is the number
# that was missing: 47 columns across 335 px, i.e. a 6 px pitch (5 px column,
# 1 px gap). Below about that, segmentation has nothing left to segment.
#
# So a field never draws more columns than its width can hold. The history is
# AGGREGATED BY MAXIMUM, never by average: this is a monitor, and the whole
# reason to look at one is the spike. An average of a 3-sample bucket
# containing a 100% spike reads about 40% and the event disappears — which
# would be a graph that lies quietly, the worst kind.
MIN_COL = 6.0


def _fit(vals, w, col_gap=1.0):
    """Reduce a history to as many columns as `w` px can actually show."""
    if not vals:
        return vals
    room = max(1, int(float(w) // MIN_COL))
    if len(vals) <= room:
        return vals
    out = []
    n = len(vals)
    for i in range(room):
        chunk = vals[i * n // room:max(i * n // room + 1, (i + 1) * n // room)]
        out.append(max((v or 0.0) for v in chunk))
    return out


def _lit(frac, n):
    """How many of `n` cells a fraction lights. Rounds UP off zero so a live
    but tiny reading is one lit cell rather than an empty column — an
    instrument reading nothing and an instrument reading 2% must not look
    the same."""
    frac = max(0.0, min(1.0, float(frac)))
    if frac <= 0.0:
        return 0
    return max(1, int(math.ceil(frac * n - 1e-9)))


# ── the three public forms ─────────────────────────────────────────────
def cell_bar(cr, x, y, w, h, frac, rgb, bloom=0.0, deep_of=None,
             peak_of=None):
    """A horizontal magnitude read as lit cells. The LED-meter form.

    Cells run ACROSS, so each one is upright at exactly the reference's
    proportion when the track is a normal 8-12 px tall: a 6x10 capsule is
    1:1.7, upright, with air either side. This is the one place the geometry
    lands where his image put it without being forced.

    Returns the number of cells lit, so a caller can say so in a tooltip
    instead of re-deriving it.
    """
    w = max(2.0, float(w))
    h = max(2.0, float(h))
    # `across` is the TRACK HEIGHT here, so a cell on a 10 px track is asked
    # to be >= 16 px long — a lying-down capsule at 1:1.6, which is the
    # reference's proportion turned on its side.
    pitch, cell = cell_metrics(w, aim=max(8, int(w / 7.0)), across=h)
    if pitch <= 0.0:
        _capsule(cr, x, y, max(1.0, w * max(0.0, min(1.0, frac))), h)
        cr.set_source_rgba(*rgb, 0.92)
        cr.fill()
        return 0
    n = int(round(w / pitch))
    k = _lit(frac, n)
    pad = (pitch - cell) / 2.0
    cells = [(x + i * pitch + pad, y, cell, h) for i in range(k)]
    # ⚠ THE METER FORM CARRIES A CATCH-LIGHT AND THE SPARK FORM DOES NOT.
    # `CellMeter.qml` puts a lit bar on every cell; `CellSpark.qml` puts one
    # on none. `cell_bar` is the Cairo CellMeter, so it passes `peak_of`
    # through and leaves the ramp off — flat capsule, lit top edge, which is
    # the construction the owner's reference bar actually is.
    _paint(cr, {tuple(rgb): cells}, bloom=bloom, deep_of=deep_of,
           peak_of=peak_of, top_a=0.98, foot_a=0.74, axis=(0, y, 0, y + h))
    return k


def cell_column(cr, x, y, w, h, frac, rgb, bloom=0.0, aim=AIM_CELLS,
                deep_of=None):
    """One upright column of cells growing from the foot. A CPU core, a bin.

    Convenience wrapper for a single column; a whole field of them should go
    through `cell_field`, which shares one path per band across every column
    and therefore costs the same for sixty columns as for one.
    """
    buckets = {}
    _column_into(buckets, x, y, w, h, frac, rgb, aim)
    _paint(cr, buckets, bloom=bloom, axis=(0, y, 0, y + h), deep_of=deep_of)


def _column_into(buckets, x, y, w, h, frac, rgb, aim=AIM_CELLS,
                 dot_zone=True):
    """Accumulate one column's lit cells into a colour bucket. No painting.

    Splitting accumulation from painting is the whole performance story: the
    field builds every column into three buckets and then paints three times.
    """
    h = float(h)
    # `dot_zone=False` is the SPARK path: CellSpark applies no aspect rule, so
    # `across` is withheld and the cell is simply `pitch * DUTY` tall. See
    # `spark_cells` and the note in `cell_field`.
    pitch, cell = cell_metrics(h, aim=aim, across=w if dot_zone else None)
    key = tuple(rgb)
    lst = buckets.setdefault(key, [])
    if pitch <= 0.0:
        fh = max(1.0, h * max(0.0, min(1.0, frac)))
        lst.append((x, y + h - fh, w, fh))
        return
    n = int(round(h / pitch))
    k = _lit(frac, n)
    pad = (pitch - cell) / 2.0
    for i in range(k):
        lst.append((x, y + h - (i + 1) * pitch + pad, w, cell))


def spark_cells(h):
    """How many cells CellSpark stacks down a column of `h` px.

    ⚠ `shell/CellSpark.qml:118`, transcribed rather than reasoned about:

        cellsPer: Math.max(2, Math.min(6, Math.floor(height / 3.2)))

    SIX IS A CEILING AND IT IS THE NUMBER THAT WAS MISSING HERE. `cell_field`
    used `AIM_CELLS` (10) with the dot-zone `across` constraint, which on a
    tall graph asks for ten cells down a column two or three pixels wide, and
    the dot-zone rule then pushes them square to avoid a smear. The result is
    a dot-matrix printout — photographed on the owner's own screen in
    Monitor's battery and `hottest` fields, where it is the most obviously
    un-widget-like thing in the window.

    The widget never has that problem because it never asks for more than six.
    A spark is a coarse read; the resolution lives along the TIME axis, in the
    number of columns, not down each column.
    """
    return max(2, min(6, int(float(h) // 3.2)))


def cell_field(cr, x, y, w, h, values, band_of, max_val=None,
               col_gap=1.0, bloom=0.0, aim=AIM_CELLS, deep_of=None):
    """A whole history or a whole core-set as one segmented field.

    `band_of(value) -> (r, g, b)` is called ONCE PER COLUMN. It must return
    one of a small closed set — the three load bands, or the two pair
    colours — because the bucket count is what bounds the paint cost. Hand it
    a continuous ramp and you get one bucket per column and the regression
    this file's header is about.

    The reference puts its columns 1 px apart on a 5 px pitch, so they nearly
    touch and the field reads as one instrument rather than as a row of
    separate meters; `col_gap` defaults to that.
    """
    vals = _fit(list(values), w, col_gap)
    if not vals or w < 6 or h < 6:
        return 0
    # ⚠ THE SPARK'S RESOLUTION IS CellSpark's, NOT `AIM_CELLS`, AND IT DOES
    # NOT GET THE DOT-ZONE TREATMENT. The QML sizes a spark cell as
    # `colW` wide by `pitch * 0.63` tall and accepts whatever aspect that
    # gives — it has no UPRIGHT/WIDE push at all, because with at most six
    # cells down a column the cell cannot land square in the first place.
    # Applying both rules at once is what produced the dot field: `aim=10`
    # asked for more cells than the height could hold as capsules, and the
    # dot-zone rule then squared them off rather than let them smear.
    # Passing `across=None` below is therefore not a relaxation of the rule,
    # it is the removal of a second rule that should never have been on this
    # path.
    aim = spark_cells(h)
    mv = float(max_val or (max(vals) if max(vals) > 0 else 1.0)) or 1.0
    step = float(w) / len(vals)
    cw = max(1.0, step - col_gap)
    buckets = {}
    for i, v in enumerate(vals):
        f = max(0.0, min(1.0, (v or 0.0) / mv))
        if f <= 0.0:
            continue
        _column_into(buckets, x + i * step, y, cw, h, f, band_of(v), aim,
                     dot_zone=False)
    _paint(cr, buckets, bloom=bloom, axis=(0, y, 0, y + h), deep_of=deep_of)
    return len(buckets)


def cell_mirror(cr, x, y, w, h, up_vals, dn_vals, up_rgb, dn_rgb,
                max_val=None, col_gap=1.0, bloom=0.0, aim=AIM_CELLS,
                deep_of=None):
    """The second reference: one trace mirrored about a centre line.

    `render-scratch/monitor-refs/23-mirrored-waveform-glow.png`, sampled along
    its brightest row: the EDGES measure hue 197 and 182 at saturation 0.85 —
    which is this build's glacier (#5cc6ea, hue 194) almost exactly — and the
    core is white at saturation 0.02. That part of the image is on-palette
    already and is reproduced literally: cool at the extremes, a hot white
    seam where the two halves meet.

    Its MIDTONES are not reproduced, and the image is its own argument for
    why. They measure hue 247 at saturation 0.23 and hue 333 at 0.24 — a
    desaturated periwinkle and a washed pink, which is rule 8's mud prediction
    (cyan averaged with magenta lands near grey) and, at 247, the one hue the
    owner has a standing rejection on. So the mirror keeps the FORM and takes
    its two colours from rule 6's shipped pair instead: inbound above the
    line, outbound below, 14 deg apart, one family.

    The glow at the axis is a SEAM, not a reading. It marks where zero is.
    """
    ups = _fit(list(up_vals), w, col_gap)
    dns = _fit(list(dn_vals), w, col_gap)
    if not (ups or dns) or w < 6 or h < 8:
        return
    half = (h - 1.0) / 2.0
    mv = float(max_val or max([1.0] + [abs(v or 0) for v in ups + dns]))
    cy = y + half
    n = max(len(ups), len(dns), 1)
    step = float(w) / n
    cw = max(1.0, step - col_gap)
    buckets = {}
    for i in range(n):
        if i < len(ups) and ups[i]:
            _column_into(buckets, x + i * step, y, cw, half,
                         min(1.0, ups[i] / mv), up_rgb, aim)
    _paint(cr, buckets, bloom=bloom, axis=(0, y, 0, cy), deep_of=deep_of)
    # The lower half is the same column arithmetic reflected, which is why it
    # is a transform rather than a second copy of the loop with the signs
    # flipped — that duplication is where a mirror stops mirroring.
    buckets = {}
    for i in range(n):
        if i < len(dns) and dns[i]:
            _column_into(buckets, x + i * step, y, cw, half,
                         min(1.0, dns[i] / mv), dn_rgb, aim)
    cr.save()
    cr.translate(0, 2 * cy + 1.0)
    cr.scale(1, -1)
    _paint(cr, buckets, bloom=bloom, axis=(0, y, 0, cy), deep_of=deep_of)
    cr.restore()
    # The seam: both pair colours meeting, brightest at the axis and gone
    # within a couple of pixels. Two ops, and it is what carries the
    # reference's bloom without lighting the whole field.
    #
    # ⚠ ITS BRIGHTNESS FOLLOWS THE DATA, and that was learned from a live
    # capture. At a flat 0.34 white the seam was the BRIGHTEST THING on the
    # card whenever the network was idle — an empty graph with a bright bar
    # ruled across it, which reads as a fault rather than as an axis. A zero
    # line should be legible when there is traffic to bound and almost gone
    # when there is none, so its alpha rides the fullest column in the field.
    load = 0.0
    if mv > 0:
        load = min(1.0, max([0.0] + [abs(v or 0) / mv for v in (ups + dns)]))
    g = cairo.LinearGradient(0, cy - 3.0, 0, cy + 3.0)
    g.add_color_stop_rgba(0.0, *up_rgb, 0.0)
    g.add_color_stop_rgba(0.5, 1.0, 1.0, 1.0, 0.06 + 0.24 * load)
    g.add_color_stop_rgba(1.0, *dn_rgb, 0.0)
    cr.rectangle(x, cy - 3.0, w, 6.0)
    cr.set_source(g)
    cr.fill()
