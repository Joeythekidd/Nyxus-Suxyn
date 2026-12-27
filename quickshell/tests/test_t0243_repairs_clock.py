#!/usr/bin/env python3
"""T-0243, second round, the other half of test_t0243_repairs.py: the parts "midnight" and "format" (what they are is told there).
Usage: python3 -I -B tests/test_t0243_repairs_clock.py [the quickshell folder]
"""
import importlib.util, pathlib, shutil, sys

spec = importlib.util.spec_from_file_location("t0243_repairs", pathlib.Path(__file__).resolve().with_name("test_t0243_repairs.py"))
R = importlib.util.module_from_spec(spec)
spec.loader.exec_module(R)

if __name__ == "__main__":
    try:
        rc = R.main((R.days, R.drives, R.minute), "test_t0243_repairs_clock")
    finally:
        shutil.rmtree(R.RUN, ignore_errors=True)
    sys.exit(rc)
