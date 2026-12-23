"""Publish a public ClipLite build and prune local archives only after verification."""
import argparse
import fcntl
import hashlib
import json
import plistlib
import re
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

from local_release import ARCHIVE, BUNDLE, output, run

REPO = "runyangwu2097-cloud/ClipLite"
VERSION = r"[0-9]+\.[0-9]+\.[0-9]+"
NAME = re.compile(rf"ClipLite(?:-({VERSION}))?-arm64\.zip")


def version_numbers(version):
    if not re.fullmatch(VERSION, version):
        raise ValueError("Expected a numeric release version")
    return tuple(map(int, version.split(".")))


def checksum(archive):
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    return f"{digest}  {archive.name}\n".encode()


def regular(path):
    return not path.is_symlink() and path.is_file() and path.stat().st_nlink == 1


def archive_version(path):
    with zipfile.ZipFile(path) as archive:
        prefix = "ClipLite.app/Contents/"
        entry = archive.getinfo(prefix + "Info.plist")
        if entry.file_size > 65536 or any(not n.startswith("ClipLite.app/") for n in archive.namelist()):
            raise ValueError("Unexpected archive structure")
        info = plistlib.loads(archive.read(entry))
        if info["CFBundleIdentifier"] != BUNDLE or info["CFBundleExecutable"] != "ClipLite":
            raise ValueError("Unexpected app")
        archive.getinfo(prefix + "MacOS/ClipLite")
        return info["CFBundleShortVersionString"]


def candidates(folder, version):
    """Only known ClipLite archives, never apps, other folders, links or newer builds."""
    if folder.is_symlink():
        raise ValueError("Refusing a linked dist folder")
    files = []
    for path in folder.iterdir():
        match = NAME.fullmatch(path.name)
        if not match or not regular(path):
            continue
        try:
            actual = archive_version(path)
            if match[1] and match[1] != actual:
                continue
            if version_numbers(actual) > version_numbers(version):
                continue
            sidecar = path.with_name(path.name + ".sha256")
            if sidecar.exists() or sidecar.is_symlink():
                if not regular(sidecar) or sidecar.read_bytes() != checksum(path):
                    continue
                files.append(sidecar)
            files.append(path)
        except (ValueError, KeyError, OSError, TypeError, zipfile.BadZipFile, plistlib.InvalidFileException):
            print("Skipping unrecognized file:", path)
    return files


def remote_release(tag, commit, folder, names):
    metadata = json.loads(output("gh", "api", f"repos/{REPO}/releases/tags/{tag}"))
    if metadata["draft"] or metadata["prerelease"] or metadata["tag_name"] != tag:
        raise ValueError("Expected a published stable release")
    ref = output("gh", "api", f"repos/{REPO}/commits/{tag}", "--jq", ".sha")
    if ref != commit:
        raise ValueError("Release tag points to a different commit")
    run("gh", "release", "download", tag, "--repo", REPO, "--dir", folder,
        "--pattern", names[0], "--pattern", names[1])


def fingerprint(path):
    stat = path.lstat()
    return stat.st_dev, stat.st_ino, stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns


def verify_and_clean(folder, version, commit):
    archive = folder / f"ClipLite-{version}-arm64.zip"
    sidecar = archive.with_name(archive.name + ".sha256")
    files = candidates(folder, version)
    if archive not in files or sidecar not in files:
        raise ValueError("Missing or invalid local archive and checksum")
    snapshot = {p: fingerprint(p) for p in files}
    with tempfile.TemporaryDirectory() as tmp:
        remote = Path(tmp)
        remote_release("v" + version, commit, remote, [archive.name, sidecar.name])
        downloaded = remote / archive.name
        if (downloaded.read_bytes() != archive.read_bytes()
                or (remote / sidecar.name).read_bytes() != sidecar.read_bytes()
                or checksum(downloaded) != sidecar.read_bytes()):
            raise ValueError("Download or SHA-256 mismatch. Local archives retained.")
        run("scripts/package-check", downloaded, stdout=subprocess.DEVNULL)
    if folder.is_symlink() or any(not regular(p) or fingerprint(p) != old for p, old in snapshot.items()):
        raise ValueError("Local artifacts changed during verification. Cleanup canceled.")
    print("Verified GitHub release v" + version, checksum(archive).decode().strip())
    for path in files:
        path.unlink()
        print("Removed", path)


def release(notes):
    folder = ARCHIVE.parent
    if folder.is_symlink():
        raise ValueError("Refusing a linked dist folder")
    version = plistlib.loads(Path("Info.plist").read_bytes())["CFBundleShortVersionString"]
    version_numbers(version)
    commit = output("git", "rev-parse", "HEAD")
    if output("git", "status", "--porcelain"):
        raise ValueError("Commit pending changes first")
    if notes:
        if not notes.is_file() or not notes.read_text().strip():
            raise ValueError("Provide a nonempty release notes file")
        if output("gh", "api", f"repos/{REPO}/commits/main", "--jq", ".sha") != commit:
            raise ValueError("Push the release commit to main first")
        archive = folder / f"ClipLite-{version}-arm64.zip"
        sidecar = archive.with_name(archive.name + ".sha256")
        if any(p.is_symlink() or (p.exists() and not regular(p)) for p in [archive, sidecar]):
            raise ValueError("Unsafe release file paths")
        run("scripts/package-public")
        run("gh", "release", "create", "v" + version, archive, sidecar, "--repo", REPO,
            "--target", commit, "--title", "ClipLite " + version, "--notes-file", notes, "--latest")
    verify_and_clean(folder, version, commit)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--notes", type=Path, help="Publish with the given Markdown release notes")
    mode.add_argument("--verify-only", action="store_true", help="Retry verification and cleanup without uploading")
    args = parser.parse_args()
    Path(".build").mkdir(exist_ok=True)
    try:
        with open(".build/release.lock", "a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            release(args.notes)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
