#!/usr/bin/env python3
"""The Media app's EasyEffects preset must carry BOTH channel blocks: EasyEffects 8.3.3 fails a preset
with "key 'right' not found" (red 'Preset not loaded correctly' bar). Run: python3 tests/test_ee_preset_right_block.py <worktree>"""
import importlib.util, os, sys, tempfile
WT = sys.argv[1]
_tmp = tempfile.TemporaryDirectory(prefix="eeprobe-")
os.environ["HOME"] = _tmp.name
spec = importlib.util.spec_from_file_location("media_io", os.path.join(WT, "media-io.py"))
m = importlib.util.module_from_spec(spec)
sys.argv = ["media-io.py"]
spec.loader.exec_module(m)
st = {"enabled": True, "preset": "Custom", "bands": [1.0, 0, 0, 2.0, -1.0, 0, 0, 0, 0, 3.0], "bass": 40.0,
      "enh": 20.0, "lim": None}
plan = m._plan_for(st)
for enabled in (True, False):
    plan["enabled"] = enabled
    eq = m._ee_preset(plan)["output"]["equalizer#0"]
    assert "left" in eq and "right" in eq, "missing channel block"
    assert eq["right"] == eq["left"], "right must mirror left (split-channels is off)"
    assert eq["right"] is not eq["left"]
print("ok: media preset has right == left (both states)")
