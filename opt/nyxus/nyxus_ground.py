#!/usr/bin/env python3
"""
nyxus_ground — A COMPATIBILITY SHIM. There is no design decision in here.

⚠ READ THIS BEFORE WRITING ANYTHING AT THIS PATH. `nyxus_ground.py` is a
CONTESTED PATH and the collision is already on the board as TRK-3902: within
about ten minutes of one session, two lanes each created their own
`nyxus_ground.py` here with different public APIs and overwrote each other,
and two more lanes reported building against an import that had stopped
resolving. Four implementations of a drawn ground now exist in this tree
(`nyxus_field.py`, `nyxus_appkit.GroundField`, and the two rivals that lived
here). **A supervisor ruling on which one survives is owed. This file does
not pre-empt it and must not be used to.**

What this file is, and all it is: the THEME-AZURE lane's renderer moved out
of the contested path to `nyxus_bench.py`, with the names other lanes are
already calling re-exported from here so that move breaks nobody.
`nyxus_welcome.py` and `nyxus_parental.py` both do

    import nyxus_ground
    ... nyxus_ground.make_field(tone)

inside a guard that degrades to no ground at all. Renaming out from under
them would have been silent, and "the ground quietly stopped appearing in
two apps" is exactly the kind of regression that gets attributed to whoever
touches those files next. So the names stay resolvable and the
implementation lives in one place.

⚠ IF YOU ARE THE MERGE: the thing worth taking from `nyxus_bench` is not the
picture, it is that BOTH ENDS OF THE BAND ARE SOLVED FOR rather than chosen
— a floor one rung off the void, a ceiling pinned at the card rung's
luminance so the ground can never outshine what stands on it, both computed
at runtime from `nyxus_palette` per accent family, with a `--check` wired to
`scripts/audit.sh` item 49 that fails on a band with no width. TRK-3902's
objection to a rival band — a floor of (10, 40, 50) against cards at
(3, 7, 8), so the cards were darker than their own ground — is an objection
to a band, not to a method, and it is the objection this derivation exists
to make impossible. Verified for the teal family too: tone #026282 solves to
floor (2, 14, 18), ceiling (2, 19, 25), both under ELEVATED's luminance.

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

from nyxus_bench import (            # noqa: F401
    REACH_SURROUND,
    RUNG_STEP,
    TYPE_FLOOR,
    band,
    check,
    contrast,
    css_ground,
    luminance,
    make_field,
    manhattan,
    paint_ground,
)

__all__ = [
    "REACH_SURROUND", "RUNG_STEP", "TYPE_FLOOR", "band", "check",
    "contrast", "css_ground", "luminance", "make_field", "manhattan",
    "paint_ground",
]
