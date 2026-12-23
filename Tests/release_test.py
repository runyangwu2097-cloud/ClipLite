"""Offline tests for the GitHub verification and cleanup boundary."""
import plistlib
import shutil
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import github_release as release


class ReleaseCleanup(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        self.package = self.fixture("1.2.0")
        self.old = self.fixture("1.1.7")
        self.private = self.fixture("1.2.0", private=True)

    def fixture(self, version, private=False, bundle=release.BUNDLE):
        name = "ClipLite-arm64.zip" if private else f"ClipLite-{version}-arm64.zip"
        path = self.folder / name
        with zipfile.ZipFile(path, "w") as z:
            z.writestr("ClipLite.app/Contents/Info.plist", plistlib.dumps({
                "CFBundleIdentifier": bundle, "CFBundleExecutable": "ClipLite",
                "CFBundleShortVersionString": version,
            }))
            z.writestr("ClipLite.app/Contents/MacOS/ClipLite", b"fixture")
        if not private:
            Path(str(path) + ".sha256").write_bytes(release.checksum(path))
        return path

    def verify(self, fault=None):
        def download(tag, commit, folder, names):
            for name in names:
                shutil.copyfile(self.folder / name, folder / name)
            if fault == "missing":
                (folder / names[0]).unlink()
            elif fault == "checksum":
                (folder / names[1]).write_bytes(b"wrong")
            elif fault == "archive":
                (folder / names[0]).write_bytes(b"wrong")
            elif fault == "changed":
                self.private.write_bytes(b"new file")
        with patch.object(release, "remote_release", download), patch.object(release, "run") as check:
            if fault == "package":
                check.side_effect = ValueError("package check failed")
            release.verify_and_clean(self.folder, "1.2.0", "commit")

    def test_scope(self):
        self.fixture("1.10.0")
        self.fixture("1.0.0", bundle="other.app")
        (self.folder / "ClipLite.app").mkdir()
        (self.folder / "unrelated.zip").touch()
        (self.folder / "ClipLite-1.1.1-arm64.zip").symlink_to(self.folder / "unrelated.zip")
        bad = self.fixture("1.1.5")
        Path(str(bad) + ".sha256").write_text("bad")
        expected = set(self.folder.iterdir()) - {self.private, self.old, self.package,
            Path(str(self.old) + ".sha256"), Path(str(self.package) + ".sha256")}
        self.verify()
        self.assertEqual(set(self.folder.iterdir()), expected)

    def test_failure_retains_artifacts(self):
        before = set(self.folder.iterdir())
        for fault in ("missing", "checksum", "archive", "package", "changed"):
            with self.subTest(fault=fault):
                with self.assertRaises((ValueError, OSError)):
                    self.verify(fault)
                self.assertEqual(set(self.folder.iterdir()), before)

    def test_wrong_tag(self):
        with patch.object(release, "output", side_effect=[
            '{"draft":false,"prerelease":false,"tag_name":"v1.2.0"}', 'other'
        ]), self.assertRaisesRegex(ValueError, "commit"):
            release.remote_release("v1.2.0", "expected", self.folder, [])


if __name__ == "__main__":
    unittest.main()
