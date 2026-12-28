#!/usr/bin/env python3
"""T-0247: a part of test_t0246_editor_keeps_text.py, on its own because all of it takes longer than one test may.
Cases N to S: texts on their way, cut off, closed and older than their file.

    python3 test_t0247_editor_answers.py [TREE]     TREE: the quickshell folder to test
"""
import os, sys
here = os.path.dirname(os.path.abspath(__file__))
tree = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(here)
os.execv(sys.executable, [sys.executable, "-I", "-B", os.path.join(here, "test_t0246_editor_keeps_text.py"), tree] + "N O P Q R S".split())
