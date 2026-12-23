"""No real app launch, permission change or signing identity required."""
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import local_release as release


class Deployment(unittest.TestCase):
    def test_permission_regression(self):
        for key in ("screen", "paste"):
            with self.assertRaises(RuntimeError):
                release.compare({key: "granted"}, {key: "not-granted"})
        release.compare({"screen": "granted", "paste": "not-granted"},
                        {"screen": "granted", "paste": "not-granted"})

    def test_rollback(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            app = root / "ClipLite.app"
            new = root / "new"
            for path in [app, new]:
                path.mkdir()
                (path / "version").write_text(path.name)
            with patch.multiple(release, APP=app, start=lambda: None, stop=lambda: None,
                                verify=lambda _: None, compatible=lambda *_: None), \
                    patch.object(release, "permissions", side_effect=[
                        {"screen": "granted"}, {"screen": "not-confirmed"}]):
                with self.assertRaisesRegex(RuntimeError, "Lost permission"):
                    release.install(new)
                self.assertEqual((app / "version").read_text(), "ClipLite.app")
                self.assertEqual(set(root.iterdir()), {app, new})

    def test_identity_mismatch(self):
        with patch.object(release, "output", return_value=""), \
                patch.object(release, "verify"), patch.object(release, "certificate", return_value="A"), \
                patch.dict(release.os.environ, CLIPLITE_LOCAL_IDENTITY="B"), \
                patch.object(release, "APP", Path(".")):
            with self.assertRaisesRegex(ValueError, "differs"):
                release.identity()


if __name__ == "__main__":
    unittest.main()
