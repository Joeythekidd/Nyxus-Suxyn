#!/usr/bin/env python3
"""T-0321: MediaTone.qml root id must not collide with SetButton.tone.

MediaTone.qml previously gave its root Item `id: tone`, while AppGhost inherits
SetButton which declares `property real tone: 0.35`. Inside every AppGhost
(Preset chips, Flat button, Output picker, Easy Effects Load button), `tone`
resolved to SetButton's numeric property 0.35 instead of the root Item, so
`tone.a` evaluated to `undefined` and clicking any preset or action threw:
  TypeError: Cannot call method 'applyPreset' of undefined

Usage:
    python3 quickshell/tests/test_t0321_mediatone_eq.py [TREE]
"""
import pathlib
import re
import subprocess
import sys


def resolve_qs(argv):
    if len(argv) > 1:
        p = pathlib.Path(argv[1]).resolve()
        return p / "quickshell" if (p / "quickshell" / "MediaTone.qml").is_file() else p
    return pathlib.Path(__file__).resolve().parent.parent


def strip_line_comments(src):
    out = []
    for line in src.splitlines():
        in_str = None
        esc = False
        cut = len(line)
        for i, ch in enumerate(line):
            if esc:
                esc = False
                continue
            if in_str:
                if ch == "\\":
                    esc = True
                elif ch == in_str:
                    in_str = None
                continue
            if ch in ('"', "'"):
                in_str = ch
            elif ch == "/" and i + 1 < len(line) and line[i + 1] == "/":
                cut = i
                break
        out.append(line[:cut])
    return "\n".join(out)


def extract_brace_block(src, start_idx):
    open_idx = src.find("{", start_idx)
    assert open_idx != -1, f"missing opening brace after offset {start_idx}"
    depth = 0
    in_str = None
    esc = False
    for i in range(open_idx, len(src)):
        ch = src[i]
        if esc:
            esc = False
            continue
        if in_str:
            if ch == "\\":
                esc = True
            elif ch == in_str:
                in_str = None
            continue
        if ch in ('"', "'"):
            in_str = ch
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return src[start_idx : i + 1]
    raise AssertionError(f"unclosed brace block starting at offset {start_idx}")


def declared_properties(src):
    return set(
        re.findall(
            r"^\s*(?:readonly\s+|default\s+|required\s+)?property\s+\S+\s+([A-Za-z_]\w*)\b",
            src,
            re.M,
        )
    )


def main():
    qs = resolve_qs(sys.argv)
    media_tone_path = qs / "MediaTone.qml"
    set_button_path = qs / "SetButton.qml"
    app_ghost_path = qs / "AppGhost.qml"

    media_tone = strip_line_comments(media_tone_path.read_text(encoding="utf-8"))
    set_button = strip_line_comments(set_button_path.read_text(encoding="utf-8"))
    app_ghost = strip_line_comments(app_ghost_path.read_text(encoding="utf-8"))

    # 1. Confirm the shadowing hazard exists on SetButton -> AppGhost
    sb_props = declared_properties(set_button)
    ag_props = declared_properties(app_ghost)
    assert re.search(r"^\s*SetButton\s*\{", app_ghost, re.M), "AppGhost must inherit SetButton"
    assert "tone" in sb_props, "SetButton.qml expected to declare property `tone`"

    # 2. Root id in MediaTone.qml must not collide with SetButton or AppGhost properties
    root_match = re.search(r"\bItem\s*\{\s*id:\s*([A-Za-z_]\w*)\b", media_tone)
    assert root_match, "MediaTone.qml root Item id not found"
    root_id = root_match.group(1)
    assert root_id not in sb_props, f"MediaTone root id `{root_id}` collides with SetButton property"
    assert root_id not in ag_props, f"MediaTone root id `{root_id}` collides with AppGhost property"
    assert root_id != "tone", "MediaTone root id must not be `tone`"

    # 3. Zero bare `tone.` or `tone.a` references anywhere in MediaTone.qml
    stale_refs = re.findall(r"(?<![A-Za-z0-9_.])tone\.\w+", media_tone)
    assert not stale_refs, f"stale `tone.*` references remain in MediaTone.qml: {stale_refs}"

    # 4. Verify component Preset: AppGhost and every AppGhost block in MediaTone.qml
    preset_match = re.search(r"component\s+Preset\s*:\s*AppGhost\s*\{", media_tone)
    assert preset_match, "component Preset: AppGhost not found in MediaTone.qml"
    preset_block = extract_brace_block(media_tone, preset_match.start())
    assert f"!!{root_id}.a && {root_id}.a.eqPreset === modelData" in preset_block, (
        f"Preset.on must read {root_id}.a.eqPreset"
    )
    assert f"onTapped: {root_id}.a.applyPreset(modelData)" in preset_block, (
        f"Preset.onTapped must call {root_id}.a.applyPreset(modelData)"
    )

    ghost_blocks = [
        extract_brace_block(media_tone, m.start())
        for m in re.finditer(r"(?<!:\s)\bAppGhost\s*\{", media_tone)
    ]
    assert len(ghost_blocks) >= 3, f"expected >= 3 AppGhost instances (Flat, Output, Load), found {len(ghost_blocks)}"
    for blk in ghost_blocks:
        assert not re.search(r"(?<![A-Za-z0-9_.])tone\.", blk), f"shadowed `tone.` inside AppGhost: {blk}"

    flat_blocks = [b for b in ghost_blocks if 'qsTr("Flat")' in b]
    assert len(flat_blocks) == 1, f"expected 1 Flat AppGhost button, found {len(flat_blocks)}"
    assert f'{root_id}.a.applyPreset("Flat")' in flat_blocks[0], (
        f"Flat button must call {root_id}.a.applyPreset(\"Flat\")"
    )

    out_blocks = [b for b in ghost_blocks if re.search(r"\bid:\s*outPick\b", b)]
    assert len(out_blocks) == 1, f"expected 1 Output picker (outPick), found {len(out_blocks)}"
    assert f"{root_id}.a.device" in out_blocks[0] and f"{root_id}.a.deviceMenu(" in out_blocks[0], (
        f"Output picker must reference {root_id}.a.device and {root_id}.a.deviceMenu(...)"
    )

    load_blocks = [b for b in ghost_blocks if re.search(r"\bid:\s*loadBtn\b", b)]
    assert len(load_blocks) == 1, f"expected 1 Easy Effects Load button (loadBtn), found {len(load_blocks)}"
    assert f"{root_id}.a.eeRunning" in load_blocks[0], f"loadBtn.visible must read {root_id}.a.eeRunning"
    assert (
        f"{root_id}.a.writeEq(false)" in load_blocks[0]
        and f"{root_id}.a.loadSystemPreset(pr.modelData.name)" in load_blocks[0]
    ), f"loadBtn.onTapped must call {root_id}.a.writeEq(false) and {root_id}.a.loadSystemPreset(...)"

    # 5. If Qt 6 qmllint is present, confirm zero id-shadows-member warnings on MediaTone.qml
    qmllint = pathlib.Path("/usr/lib/qt6/bin/qmllint")
    if qmllint.is_file():
        res = subprocess.run(
            [str(qmllint), "-I", "/usr/lib/qt6/qml", "-I", str(qs), str(media_tone_path)],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            errors="replace",
        )
        shadow_lines = [ln for ln in res.stdout.splitlines() if "id-shadows-member" in ln]
        assert not shadow_lines, "qmllint reported id-shadows-member on MediaTone.qml:\n" + "\n".join(shadow_lines)

    print(f"T-0321 MediaTone EQ root-id regression: PASS (root id `{root_id}`, {len(ghost_blocks)} AppGhost blocks + Preset)")


if __name__ == "__main__":
    main()
