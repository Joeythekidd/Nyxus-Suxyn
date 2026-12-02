"""Scrolling-capture stitcher: slice a tall synthetic page into overlapping windows and rebuild it exactly."""
import importlib.util
import pathlib
import numpy as np

spec = importlib.util.spec_from_file_location("sio", pathlib.Path(__file__).resolve().parent.parent / "screenshot-io.py")
sio = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sio)


def page(h=2400, w=500, seed=3):
    rng = np.random.default_rng(seed)
    pg = np.zeros((h, w, 3), dtype=np.uint8) + 235
    for y in range(0, h, 23):                       # text-like rows of random blocks
        for _ in range(rng.integers(3, 9)):
            x = int(rng.integers(0, w - 60)); ww = int(rng.integers(8, 60))
            pg[y:y + 12, x:x + ww] = rng.integers(0, 120, 3)
    return pg


def test_stitch_exact():
    pg = page()
    H = 600
    frames = [pg[o:o + H] for o in (0, 170, 390, 400, 640, 1000, 1210, 1500, 1800)]
    out, used, lost = sio.scroll_stitch(frames)
    assert out.shape[0] == 1800 + H and (out == pg[:1800 + H]).all(), (out.shape, used, lost)
    assert lost == 0


def test_static_is_zero():
    pg = page()
    assert sio.scroll_shift(pg[:600], pg[:600]) == 0


if __name__ == "__main__":
    test_stitch_exact(); test_static_is_zero(); print("ok")
