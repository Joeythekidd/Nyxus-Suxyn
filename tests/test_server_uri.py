"""python3 tests/test_server_uri.py — Files > Connect to server: what a person types becomes the address gvfs takes."""
import importlib.util, sys, unittest
from pathlib import Path

SRC = Path(__file__).resolve().parent.parent / "files-io.py"
spec = importlib.util.spec_from_file_location("files_io", SRC)
m = importlib.util.module_from_spec(spec)
sys.argv = ["files-io.py"]
spec.loader.exec_module(m)


class ServerUri(unittest.TestCase):
    def test_smb_forms(self):
        self.assertEqual(m._server_uri("smb://nas/photos"), "smb://nas/photos")
        self.assertEqual(m._server_uri("SMB://nas/photos"), "smb://nas/photos")
        self.assertEqual(m._server_uri(r"\\nas\photos\2024"), "smb://nas/photos/2024")          # a Windows-style path
        self.assertEqual(m._server_uri("  smb://192.168.1.20/share  "), "smb://192.168.1.20/share")

    def test_other_schemes(self):
        self.assertEqual(m._server_uri("ssh://box/home"), "sftp://box/home")
        self.assertEqual(m._server_uri("https://dav.example.test/x"), "davs://dav.example.test/x")
        self.assertEqual(m._server_uri("nfs://server/export"), "nfs://server/export")

    def test_rejects_what_is_not_an_address(self):
        for bad in ("", "nas/photos", "host", "file:///etc", "javascript:alert(1)", "smb://", "gopher://x/y", "smb:/nas"):
            self.assertEqual(m._server_uri(bad), "", bad)


if __name__ == "__main__":
    unittest.main(verbosity=1)
