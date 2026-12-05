"""help-tips: every tip is a line that already exists in a Help topic (nothing invented), and there are enough of them."""
import importlib.util, pathlib, sys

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


if __name__ == "__main__":
    test_tips_come_from_the_book(); test_tips_are_whole_lines(); print("ok")
