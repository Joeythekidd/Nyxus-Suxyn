#!/usr/bin/env python3
"""T-0259: the two new widget styles, the wallpaper under them, the picture of the day, and the text size. The stage and the checks are in test_t0259_widgets_two.py.

Run: PYTHONDONTWRITEBYTECODE=1 python3 -B tests/test_t0259_widgets_wall.py     (exit 0 = PASS)
 or: bash scripts/run-tests.sh -k test_t0259"""
import pathlib, sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_t0259_widgets_two as stage

if __name__ == "__main__": sys.exit(stage.main(("ground", "day", "textsize")))
