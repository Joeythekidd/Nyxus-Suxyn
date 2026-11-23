#!/usr/bin/env python3
"""Generate original per-system audio stingers for the arcade wheel.

The owner asked for each machine to play "there theme music briefly" when you
land on it. The Blast theme pack cannot supply that: `music/menu/` is empty
and `sounds/` holds only five shared effects (back, launch, scroll, select,
system-change) -- checked 2026-09-16. The real console boot jingles are
copyrighted, so they are not an option and never will be.

So these are written here instead. Every melody below is original: a short
arpeggio or chord chosen to *evoke* the era and the machine's character
through timbre -- 2A03-style pulse and triangle for the NES, detuned saw for
the Genesis' FM chip, a clean CD-era pad for the PlayStations, harsh low
resolution square for the 2600. Nothing is transcribed from a real game or
boot screen.

Each is kept to roughly 1.2-1.6 s with a hard fade, because this fires on
selection dwell. Anything longer and scrolling the wheel turns into a pile of
overlapping noise; anything with a slow attack reads as lag.

Output: quickshell/audio/<id>.wav, 44.1 kHz 16-bit mono.
"""
from __future__ import annotations

import struct
import wave
from pathlib import Path

import numpy as np

SR = 44100
OUT = Path(__file__).resolve().parents[1] / "quickshell" / "audio"

# Headroom. These play over whatever the shell is already doing, and the
# wheel is not the loudest thing on the TV -- it is a confirmation, not a
# performance.
PEAK = 0.42


def midi(n: float) -> float:
    return 440.0 * (2.0 ** ((n - 69.0) / 12.0))


def _phase(freq: float, n: int) -> np.ndarray:
    t = np.arange(n, dtype=np.float64) / SR
    return 2.0 * np.pi * freq * t


def square(freq: float, n: int, duty: float = 0.5) -> np.ndarray:
    t = (np.arange(n, dtype=np.float64) * freq / SR) % 1.0
    return np.where(t < duty, 1.0, -1.0)


def triangle(freq: float, n: int) -> np.ndarray:
    t = (np.arange(n, dtype=np.float64) * freq / SR) % 1.0
    return 4.0 * np.abs(t - 0.5) - 1.0


def saw(freq: float, n: int) -> np.ndarray:
    t = (np.arange(n, dtype=np.float64) * freq / SR) % 1.0
    return 2.0 * t - 1.0


def sine(freq: float, n: int) -> np.ndarray:
    return np.sin(_phase(freq, n))


def organ(freq: float, n: int) -> np.ndarray:
    """A few harmonics stacked -- reads as 'warm' next to a bare square."""
    o = sine(freq, n)
    o += 0.5 * sine(freq * 2, n)
    o += 0.25 * sine(freq * 3, n)
    o += 0.12 * sine(freq * 4, n)
    return o / 1.87


def env(n: int, attack: float = 0.004, decay: float = 0.35,
        sustain: float = 0.55, release: float = 0.30) -> np.ndarray:
    """Straight ADSR. Attack stays tiny so the sound lands on the keypress."""
    a = max(1, int(attack * SR))
    d = max(1, int(decay * SR))
    r = max(1, int(release * SR))
    s = max(0, n - a - d - r)
    return np.concatenate([
        np.linspace(0.0, 1.0, a),
        np.linspace(1.0, sustain, d),
        np.full(s, sustain),
        np.linspace(sustain, 0.0, r),
    ])[:n]


def note(wave_fn, freq: float, dur: float, gain: float = 1.0,
         detune: float = 0.0, **ev) -> np.ndarray:
    n = int(dur * SR)
    o = wave_fn(freq, n)
    if detune:
        o = 0.5 * o + 0.5 * wave_fn(freq * (2.0 ** (detune / 1200.0)), n)
    return o * env(n, **ev) * gain


def seq(parts: list[tuple[float, np.ndarray]], total: float) -> np.ndarray:
    """Place (start_seconds, samples) onto one buffer."""
    buf = np.zeros(int(total * SR), dtype=np.float64)
    for at, data in parts:
        i = int(at * SR)
        j = min(len(buf), i + len(data))
        if j > i:
            buf[i:j] += data[:j - i]
    return buf


def tail(buf: np.ndarray, fade: float = 0.12) -> np.ndarray:
    """Force silence at the end. A stinger that gets cut off mid-ring on the
    next scroll sounds broken, so it must land on zero by itself."""
    f = min(len(buf), int(fade * SR))
    if f > 0:
        buf[-f:] *= np.linspace(1.0, 0.0, f)
    return buf


def norm(buf: np.ndarray) -> np.ndarray:
    peak = float(np.max(np.abs(buf))) or 1.0
    return buf / peak * PEAK


# --------------------------------------------------------------------------
# the machines
# --------------------------------------------------------------------------

def s_nes() -> np.ndarray:
    """2A03: two pulses and a triangle bass. Bright major, confident."""
    root = 60
    arp = [0, 4, 7, 12]
    parts = []
    for i, st in enumerate(arp):
        parts.append((i * 0.085,
                      note(lambda f, n: square(f, n, 0.5), midi(root + 12 + st),
                           0.30, 0.55, decay=0.10, sustain=0.30, release=0.16)))
    parts.append((0.34, note(lambda f, n: square(f, n, 0.25),
                             midi(root + 24), 0.55, 0.5,
                             decay=0.16, sustain=0.34, release=0.34)))
    parts.append((0.0, note(triangle, midi(root - 12), 0.70, 0.75,
                            decay=0.30, sustain=0.40, release=0.34)))
    return tail(seq(parts, 1.10))


def s_snes() -> np.ndarray:
    """S-DSP: warm, sampled, a major 7th that resolves. Softer than the NES."""
    root = 60
    parts = [(0.0, note(organ, midi(root - 12), 1.05, 0.55,
                        attack=0.02, decay=0.40, sustain=0.42, release=0.42))]
    for i, st in enumerate([0, 4, 7, 11]):
        parts.append((0.06 + i * 0.105,
                      note(organ, midi(root + 12 + st), 0.62, 0.45,
                           attack=0.012, decay=0.22, sustain=0.40,
                           release=0.34)))
    return tail(seq(parts, 1.35))


def s_genesis(root: int = 50) -> np.ndarray:
    """YM2612: detuned saw, minor, a bit mean. The Genesis does attitude."""
    parts = [(0.0, note(saw, midi(root), 0.85, 0.50, detune=9.0,
                        decay=0.26, sustain=0.42, release=0.38)),
             (0.0, note(saw, midi(root + 7), 0.85, 0.34, detune=-9.0,
                        decay=0.26, sustain=0.42, release=0.38))]
    for i, st in enumerate([12, 15, 19]):
        parts.append((0.10 + i * 0.10,
                      note(saw, midi(root + st), 0.46, 0.30, detune=7.0,
                           decay=0.16, sustain=0.32, release=0.26)))
    return tail(seq(parts, 1.20))


def s_n64() -> np.ndarray:
    """A slow warm rise -- the jump to 3D, the room getting bigger."""
    n = int(1.30 * SR)
    sweep = np.linspace(midi(45), midi(57), n)
    ph = np.cumsum(2.0 * np.pi * sweep / SR)
    body = (np.sin(ph) + 0.35 * np.sin(2 * ph)) * env(
        n, attack=0.06, decay=0.40, sustain=0.55, release=0.50) * 0.55
    parts = [(0.0, body)]
    for i, st in enumerate([64, 68, 71]):
        parts.append((0.30 + i * 0.13,
                      note(organ, midi(st), 0.70, 0.32, attack=0.03,
                           decay=0.26, sustain=0.40, release=0.38)))
    return tail(seq(parts, 1.45))


def s_playstation(root: int = 60, deep: bool = False) -> np.ndarray:
    """CD era: clean pad, a shimmer on top, no chip grit at all."""
    base = root - (12 if deep else 0)
    parts = [(0.0, note(sine, midi(base - 12), 1.20, 0.55, attack=0.05,
                        decay=0.45, sustain=0.50, release=0.55))]
    for i, st in enumerate([0, 7, 12, 16]):
        parts.append((0.08 + i * 0.12,
                      note(organ, midi(base + st), 0.78, 0.30, attack=0.04,
                           decay=0.30, sustain=0.42, release=0.40)))
    shim = note(sine, midi(base + 24), 0.50, 0.14, attack=0.02,
                decay=0.20, sustain=0.25, release=0.26)
    parts.append((0.52, shim))
    return tail(seq(parts, 1.50))


def s_gameboy(bright: bool = False) -> np.ndarray:
    """Narrow duty pulse, deliberately thin. It came out of a 1-inch speaker."""
    root = 67 if bright else 60
    parts = []
    for i, st in enumerate([0, 5, 9]):
        parts.append((i * 0.075,
                      note(lambda f, n: square(f, n, 0.125),
                           midi(root + 12 + st), 0.24, 0.55,
                           decay=0.08, sustain=0.28, release=0.13)))
    parts.append((0.25, note(lambda f, n: square(f, n, 0.25),
                             midi(root + 24), 0.42, 0.48,
                             decay=0.14, sustain=0.30, release=0.26)))
    return tail(seq(parts, 0.90), fade=0.10)


def s_gba() -> np.ndarray:
    """Wider and cleaner than the DMG -- it finally had stereo and samples."""
    root = 62
    parts = [(0.0, note(triangle, midi(root - 12), 0.80, 0.50,
                        decay=0.30, sustain=0.40, release=0.38))]
    for i, st in enumerate([0, 4, 9, 12]):
        parts.append((0.05 + i * 0.09,
                      note(lambda f, n: square(f, n, 0.375),
                           midi(root + 12 + st), 0.40, 0.42,
                           decay=0.14, sustain=0.34, release=0.22)))
    return tail(seq(parts, 1.10))


def s_atari() -> np.ndarray:
    """TIA: it could not play in tune and everybody knows it. Two rough
    tones, slightly off, low sample resolution."""
    n = int(0.52 * SR)
    a = square(midi(45) * 0.985, n, 0.5) * env(
        n, decay=0.14, sustain=0.42, release=0.26) * 0.55
    b = square(midi(52) * 1.012, n, 0.5) * env(
        n, decay=0.14, sustain=0.38, release=0.26) * 0.40
    parts = [(0.0, a), (0.14, b),
             (0.40, note(lambda f, n2: square(f, n2, 0.5), midi(57) * 0.99,
                         0.44, 0.45, decay=0.16, sustain=0.34, release=0.26))]
    buf = seq(parts, 1.00)
    # Crush to something like the TIA's handful of pitches.
    buf = np.round(buf * 14.0) / 14.0
    return tail(buf, fade=0.10)


def s_arcade() -> np.ndarray:
    """A coin going in, then the machine waking up. Not any one cabinet."""
    parts = []
    for i, st in enumerate([72, 79, 84]):
        parts.append((i * 0.055,
                      note(lambda f, n: square(f, n, 0.5), midi(st), 0.14,
                           0.50, decay=0.05, sustain=0.20, release=0.08)))
    for i, st in enumerate([0, 4, 7, 12]):
        parts.append((0.20 + i * 0.045,
                      note(lambda f, n: square(f, n, 0.25), midi(60 + st),
                           0.42, 0.34, decay=0.14, sustain=0.34, release=0.26)))
    parts.append((0.20, note(triangle, midi(36), 0.70, 0.70,
                             decay=0.28, sustain=0.40, release=0.36)))
    return tail(seq(parts, 1.15))


def s_sms(root: int = 58) -> np.ndarray:
    """SN76489: three square voices, nothing else. Plain on purpose."""
    parts = []
    for i, st in enumerate([0, 7, 12]):
        parts.append((i * 0.09,
                      note(lambda f, n: square(f, n, 0.5), midi(root + st),
                           0.42, 0.48, decay=0.14, sustain=0.34, release=0.24)))
    return tail(seq(parts, 0.95))


STINGERS = {
    "nes": s_nes,
    "snes": s_snes,
    "genesis": s_genesis,
    "32x": lambda: s_genesis(root=45),
    "mastersystem": s_sms,
    "gamegear": lambda: s_sms(root=65),
    "tg16": lambda: s_sms(root=62),
    "n64": s_n64,
    "ps1": s_playstation,
    "ps2": lambda: s_playstation(deep=True),
    "gb": s_gameboy,
    "gbc": lambda: s_gameboy(bright=True),
    "gba": s_gba,
    "atari2600": s_atari,
    "arcade": s_arcade,
}


def write(path: Path, buf: np.ndarray) -> None:
    pcm = np.clip(norm(buf), -1.0, 1.0)
    data = (pcm * 32767.0).astype("<i2").tobytes()
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data)


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    for name, fn in STINGERS.items():
        buf = fn()
        write(OUT / f"{name}.wav", buf)
        print(f"{name:14s} {len(buf) / SR:.2f}s")
    print(f"wrote {len(STINGERS)} stingers to {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
