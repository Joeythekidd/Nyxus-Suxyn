#!/usr/bin/env python3
"""
NYXUS — Pre-Boot Flicker Sequence
Five phases. Cinematic. Extended.
© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""


__nyxid__ = "4e59582d4a35572d323032362d53494552454e474f57534b492d4c4f434b4544"

def _nyx_integrity():
    try:
        _s = open(__file__, encoding="utf-8").read()
        assert "SIERENGOWSKI" in _s, "NYXUS: tamper detected"
    except (OSError, AssertionError) as _e:
        import sys as _sys; print(f"NYXUS SECURITY: {_e}", file=_sys.stderr)

# ── NYXUS palette (single source of truth · rev r13) ────────────────
try:
    from nyxus_palette import (
        WHITE_PURE, WHITE_OFF, GREY_LIGHT, GREY_MID, GREY_TERTIARY,
        INK_FADED, INK_BLACK,
        GLASS_DARK, GLASS_DEEPER, GLASS_DEEPEST,
        HAIRLINE_WHITE, HAIRLINE_INK,
        SHADOW_INK_ACTIVE, SHADOW_INK_INACTIVE,
        RADIUS_CARD, RADIUS_PILL, RADIUS_INPUT,
        FONT_UI, FONT_MONO, FONT_DISPLAY,
        format_css, assert_no_forbidden,
    )
except Exception:
    # palette module is shipped alongside every NYXUS app via
    # nyxus_install.sh; if it's missing, fall back to literals so
    # the app still launches.
    WHITE_PURE='#ffffff'; WHITE_OFF='#edf1ff'; GREY_LIGHT='#c9d0e8'
    GREY_MID='#c9d0e8'; GREY_TERTIARY='#a8aecc'
    INK_FADED='#040b0e'; INK_BLACK='#000000'
    GLASS_DARK='rgba(5, 13, 17, 0.55)'
    GLASS_DEEPER='rgba(8, 22, 28, 0.72)'
    GLASS_DEEPEST='rgba(3, 8, 10, 0.92)'
    HAIRLINE_WHITE='rgba(255, 255, 255, 0.10)'
    HAIRLINE_INK='rgba(0, 0, 0, 0.45)'
    SHADOW_INK_ACTIVE='rgba(0, 0, 0, 0.65)'
    SHADOW_INK_INACTIVE='rgba(0, 0, 0, 0.20)'
    RADIUS_CARD=14; RADIUS_PILL=12; RADIUS_INPUT=10
    FONT_UI='Inter'; FONT_MONO='JetBrains Mono'; FONT_DISPLAY='Inter Display'
    def format_css(t):
        _d = {
            'WHITE_PURE': WHITE_PURE, 'WHITE_OFF': WHITE_OFF,
            'GREY_LIGHT': GREY_LIGHT, 'GREY_MID': GREY_MID,
            'GREY_TERTIARY': GREY_TERTIARY,
            'INK_FADED': INK_FADED, 'INK_BLACK': INK_BLACK,
            'GLASS_DARK': GLASS_DARK, 'GLASS_DEEPER': GLASS_DEEPER,
            'GLASS_DEEPEST': GLASS_DEEPEST,
            'HAIRLINE_WHITE': HAIRLINE_WHITE, 'HAIRLINE_INK': HAIRLINE_INK,
            'SHADOW_INK_ACTIVE': SHADOW_INK_ACTIVE,
            'SHADOW_INK_INACTIVE': SHADOW_INK_INACTIVE,
            'RADIUS_CARD': RADIUS_CARD, 'RADIUS_PILL': RADIUS_PILL,
            'RADIUS_INPUT': RADIUS_INPUT,
            'FONT_UI': FONT_UI, 'FONT_MONO': FONT_MONO,
            'FONT_DISPLAY': FONT_DISPLAY,
        }
        return t.format_map(_d)
    def assert_no_forbidden(*a, **k): pass
# ─────────────────────────────────────────────────────────────────────

_nyx_integrity()


import os
import sys
import time
import random

# ── ANSI ─────────────────────────────────────────────────────────────────────────
RESET      = "\033[0m"
BOLD       = "\033[1m"
DIM        = "\033[2m"

FG_WHITE   = "\033[97m"        # phase 1 flashes
PURPLE_EL  = "\033[38;5;135m"  # electric purple — fragment bleed
PINK_EL    = "\033[38;5;213m"  # neon pink       — overload mix
PURPLE_DIM = "\033[38;5;97m"   # dim purple      — awakening cursor

# ── TERMINAL ─────────────────────────────────────────────────────────────────────
def term_size():
    try:
        sz = os.get_terminal_size()
        return sz.columns, sz.lines
    except OSError:
        return 120, 40

def flush():
    sys.stdout.flush()

def clear():
    sys.stdout.write("\033[2J\033[H")
    flush()

def hide_cursor():
    sys.stdout.write("\033[?25l")
    flush()

def show_cursor():
    sys.stdout.write("\033[?25h")
    flush()


# ── FRAME RENDERERS ───────────────────────────────────────────────────────────────

def frame_black(cols, rows):
    """Absolute black — not a single photon."""
    out  = "\033[H\033[40m"
    line = " " * cols
    for _ in range(rows):
        out += line
    sys.stdout.write(out + RESET)
    flush()


def frame_white(cols, rows):
    """Blinding white flash — fills every cell."""
    line = "\033[107m" + "█" * cols
    out  = "\033[H"
    for _ in range(rows):
        out += line
    sys.stdout.write(out + RESET)
    flush()


# Fragments that bleed through in Phase 2 — never full words, just pieces
FRAG_POOL = [
    "NYX", "◆", "★", "彡", "INIT", "SYS", "_",
    "N", "Y", "X", "U", "S", "◆★", "★彡", "NYX_",
    "BOOT", "CORE", ":::", ">>>", "---",
    "██", "▓▓", "░░", "■", "▪",
    "KERNEL", "STAGE", "ARM", "NYX::",
    "彡★", "◆★彡", "★◆",
]

def frame_fragment(cols, rows, density):
    """
    Phase 2 frame: white base with electric purple fragments scattered across it.
    density 0.0 → 1.0 controls count and visibility of fragments.
    """
    ch_buf    = [["█"] * cols for _ in range(rows)]
    color_buf = [["w"]  * cols for _ in range(rows)]

    n_frags = max(2, int(density * rows * 1.8) + random.randint(0, 3))
    for _ in range(n_frags):
        frag = random.choice(FRAG_POOL)
        if density < 0.4:
            sl   = random.randint(1, max(1, len(frag) // 2))
            frag = frag[:sl]

        r = random.randint(0, rows - 1)
        c = random.randint(0, max(0, cols - len(frag)))
        for j, ch in enumerate(frag):
            tc = c + j
            if tc < cols and ch.isprintable():
                if random.random() > (0.35 - density * 0.30):
                    ch_buf[r][tc]    = ch
                    color_buf[r][tc] = "p"

    out = "\033[H\033[40m"
    for r in range(rows):
        line     = ""
        prev_col = None
        for c in range(cols):
            col = color_buf[r][c]
            ch  = ch_buf[r][c]
            if col != prev_col:
                if col == "p":
                    line += f"{PURPLE_EL}{BOLD}"
                else:
                    line += FG_WHITE
                prev_col = col
            line += ch
        out += line + RESET + "\n"

    sys.stdout.write(out)
    flush()


_OVERLOAD_CHARS = list(
    "NYXUSnyxus◆★彡█▓░▒│─┼╪╬╋╳×+*#@!$%^&|<>{}[]()_=~`"
    "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
)

def frame_overload(cols, rows):
    """Phase 3: every single cell filled with random purple/pink char."""
    out = "\033[H\033[40m"
    for r in range(rows):
        line     = ""
        prev_col = None
        for c in range(cols):
            ch  = random.choice(_OVERLOAD_CHARS)
            col = random.choice(("p", "k"))
            if col != prev_col:
                if col == "p":
                    line += f"{PURPLE_EL}{BOLD}"
                else:
                    line += f"{PINK_EL}{BOLD}"
                prev_col = col
            line += ch
        out += line + RESET + "\n"

    sys.stdout.write(out)
    flush()


# ── MAIN ──────────────────────────────────────────────────────────────────────────

def run(next_command=None):
    hide_cursor()
    cols, rows = term_size()
    clear()

    start = time.perf_counter()

    try:
        # ─────────────────────────────────────────────────────────────────────────
        # PHASE 1 — Power struggling (2.0 s)
        # Black / white only. No text. Gets faster and faster.
        # ─────────────────────────────────────────────────────────────────────────
        P1_END = 2.0

        state       = "black"
        state_start = start

        while True:
            now     = time.perf_counter()
            elapsed = now - start
            if elapsed >= P1_END:
                break

            pct = elapsed / P1_END
            # Black gap: wide (0.28s) → very tight (0.013s) — exponential decay
            black_dur = 0.28 * ((1.0 - pct) ** 1.9) + 0.013
            # White flash: holds ~90ms, shrinks slightly
            white_dur = 0.090 - 0.040 * pct

            se = now - state_start
            if state == "black":
                frame_black(cols, rows)
                if se >= black_dur:
                    state       = "white"
                    state_start = now
                else:
                    time.sleep(min(0.008, black_dur - se))
            else:
                frame_white(cols, rows)
                if se >= white_dur:
                    state       = "black"
                    state_start = now
                else:
                    time.sleep(min(0.008, white_dur - se))

        # ─────────────────────────────────────────────────────────────────────────
        # PHASE 2 — Something breaks through (3.0 s)
        # White flashes with electric purple fragments — more chaotic each second.
        # ─────────────────────────────────────────────────────────────────────────
        P2_START = P1_END
        P2_END   = P1_END + 3.0

        state       = "black"
        state_start = time.perf_counter()

        while True:
            now     = time.perf_counter()
            elapsed = now - start
            if elapsed >= P2_END:
                break

            pct = (elapsed - P2_START) / 3.0

            # Black gap continues shrinking — nearly gone by end
            black_dur = 0.013 * (1.0 - pct * 0.75) + 0.005
            # Fragment flash grows — fragments linger longer and longer
            flash_dur = 0.038 + 0.140 * pct
            # Fragment density builds — signal forcing through
            density   = 0.10 + 0.65 * (pct ** 0.7)

            se = now - state_start
            if state == "black":
                frame_black(cols, rows)
                if se >= black_dur:
                    state       = "flash"
                    state_start = now
                else:
                    time.sleep(min(0.005, black_dur - se))
            else:
                frame_fragment(cols, rows, density=density)
                if se >= flash_dur:
                    state       = "black"
                    state_start = now
                else:
                    time.sleep(min(0.008, flash_dur - se))

        # ─────────────────────────────────────────────────────────────────────────
        # PHASE 3 — Overload (1.0 s)
        # Every cell filled with purple + pink. Overwhelming. Then: nothing.
        # ─────────────────────────────────────────────────────────────────────────
        P3_END = P2_END + 1.0

        while time.perf_counter() - start < P3_END:
            frame_overload(cols, rows)
            time.sleep(0.030)

        # Instant cut to black
        frame_black(cols, rows)

        # ─────────────────────────────────────────────────────────────────────────
        # PHASE 4 — Silence (1.5 s)
        # Pure black. Complete stillness. The calm after the storm.
        # ─────────────────────────────────────────────────────────────────────────
        time.sleep(1.5)

        # ─────────────────────────────────────────────────────────────────────────
        # PHASE 5 — Awakening
        # Cursor blinks 6 times in dim purple.
        # Then the text types itself out. Then: black.
        # ─────────────────────────────────────────────────────────────────────────
        center_row = rows // 2
        center_col = cols // 2

        # 6 full on/off blink cycles = 12 half-cycles
        for blink in range(12):
            char = "█" if blink % 2 == 0 else " "
            sys.stdout.write(
                f"\033[{center_row};{center_col}H{PURPLE_DIM}{char}{RESET}"
            )
            flush()
            time.sleep(0.20)

        # Clear cursor position
        sys.stdout.write(f"\033[{center_row};{center_col}H {RESET}")
        flush()
        time.sleep(0.18)

        # Type the awakening text character by character
        awaken   = "◆★彡 NYXUS — INITIALIZING ★彡◆"
        awaken_c = max(1, (cols - len(awaken)) // 2 + 1)

        sys.stdout.write(
            f"\033[{center_row};{awaken_c}H{PURPLE_EL}{BOLD}"
        )
        flush()

        for ch in awaken:
            sys.stdout.write(ch)
            flush()
            time.sleep(0.052)

        sys.stdout.write(RESET)
        flush()
        time.sleep(0.75)

        # Snap to black — done
        clear()
        show_cursor()

        if next_command:
            os.execvp(next_command[0], next_command)

    except KeyboardInterrupt:
        frame_black(cols, rows)
        show_cursor()
        sys.exit(130)


# ── ENTRY POINT ───────────────────────────────────────────────────────────────────
if __name__ == "__main__":
    import argparse
    import shlex

    parser = argparse.ArgumentParser(description="NYXUS Pre-Boot Flicker Sequence")
    parser.add_argument(
        "--next", type=str, default=None,
        help="Command to exec after the animation completes"
    )
    args = parser.parse_args()
    nxt  = shlex.split(args.next) if args.next else None
    run(next_command=nxt)
