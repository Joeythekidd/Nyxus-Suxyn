"""help-tips: every tip is a line that already exists in a Help topic (nothing invented), and there are enough of them."""
import importlib.util, pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
spec = importlib.util.spec_from_file_location("hio", ROOT / "help-io.py")
hio = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hio)
from nyxus_help_content import BY_SLUG


def test_tips_come_from_the_book():
    tips = hio.tips_from(hio._ordered())
    assert len(tips) >= 30, len(tips)
    for t in tips:
        body = hio._plain(BY_SLUG[t["slug"]].body)
        assert t["text"] in body, t
        assert BY_SLUG[t["slug"]].category != "What's new"


def test_tips_are_whole_lines():
    for t in hio.tips_from(hio._ordered()):
        assert t["text"][-1] not in ",;:", t


# T-0212: shortcuts that no file in hypr/ binds any more, and that people still have. An update never touches the
# hyprland.conf in a home, so a shortcut 2.0 dropped lives on in every account that began with 1.0.0. Without its
# words Help shows such a key as "Run: nyxus-dream". (command, the words Help must show)
OLD_BINDS = [
    # Released 1.0.0 (tag v1.0.0), hypr/hyprland.conf lines 846 and 848: Super+Shift+X and Super+Alt+D.
    ("~/.config/hypr/scripts/nyxus-galaxy-pulse.sh", "Galaxy pulse"),
    ("sh -c 'export PATH=\"$HOME/.local/bin:/usr/local/bin:$PATH\"; nyxus-dream'", "Dream mode (ambient screen)"),
    # The first machine's own hyprland.conf: a screen-clip tool that is in that home and not in this tree.
    ("nyxus-clip toggle", "Record a screen clip: start / stop"),
    ("nyxus-clip scene", "Record a clip of one area"),
    ("nyxus-clip folder", "Open the clips folder"),
]
# The key files of single machines (machines/*/hypr) are read as they stand; these words must come out of them.
MACHINE_WORDS = {"nyxus-fan-mode": "Change the fan mode", "nyxus-perf-cycle": "Change the performance mode"}
NOT_IN_THE_TREE = {"nyxus-clip"}


def _machine_binds():
    """Every command a machine's own key file starts, without the comment behind it."""
    out = []
    for f in sorted((ROOT.parent / "machines").glob("*/hypr/*.conf")):
        for line in f.read_text().splitlines():
            m = re.match(r"\s*bind[a-z]*\s*=[^,]*,[^,]*,\s*exec\s*,\s*(.+)", re.sub(r"\s#.*", "", line))
            if m:
                out.append(m[1].strip())
    return out


def test_old_and_machine_shortcuts_have_words():
    """T-0212: a key an older home or one machine still binds is named in Help, never shown as a raw command."""
    for command, words in OLD_BINDS:
        assert hio._say({"dispatcher": "exec", "arg": command})[0] == words, command
    machine = _machine_binds()
    for program, words in MACHINE_WORDS.items():
        assert program in machine, (program, machine)
        assert hio._say({"dispatcher": "exec", "arg": program})[0] == words, program
    for command in machine:
        assert not hio._say({"dispatcher": "exec", "arg": command})[0].startswith("Run:"), command


def test_shortcut_labels_name_programs_that_exist():
    """T-0212: a label for a program that is nowhere can never be shown. "Somewhere" is the tree, one machine's own
    folder in machines/, or an older home (NOT_IN_THE_TREE)."""
    repo = ROOT.parent
    names = [p.name for d in ("bin", "hypr/scripts") for p in (repo / d).iterdir()]
    names += [p.name for p in (repo / "machines").glob("*/local-bin/*")]
    for rx, words, _ in hio._CMDS:
        for prog in re.findall(r"nyxus-[a-z]+(?:-[a-z]+)*", rx):
            assert prog in NOT_IN_THE_TREE or any(n.startswith(prog) for n in names), (prog, words)


if __name__ == "__main__":
    test_tips_come_from_the_book(); test_tips_are_whole_lines(); test_old_and_machine_shortcuts_have_words()
    test_shortcut_labels_name_programs_that_exist(); print("ok")
