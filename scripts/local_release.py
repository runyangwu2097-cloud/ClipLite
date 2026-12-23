"""Build a private, consistently signed archive and install it at one fixed path."""
import fcntl
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time

APP = Path.home() / "Applications/ClipLite.app"
ARCHIVE = Path("dist/ClipLite-arm64.zip")
BUNDLE = "cloud.runyangwu2097.ClipLite"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def output(*args, **kwargs):
    return run(*args, stdout=subprocess.PIPE, text=True, **kwargs).stdout.strip()


def info(app):
    with (app / "Contents/Info.plist").open("rb") as stream:
        data = plistlib.load(stream)
    if data["CFBundleIdentifier"] != BUNDLE or data["CFBundleExecutable"] != "ClipLite":
        raise ValueError("Unexpected bundle identity")
    return data


def verify(app):
    info(app)
    run("codesign", "--verify", "--strict", "--deep", app)


def certificate(app):
    # Match the SHA-1 identity selector used by security and codesign, never a display name.
    with tempfile.TemporaryDirectory() as folder:
        run("codesign", "-d", "--extract-certificates", app.resolve(), cwd=folder,
            stderr=subprocess.DEVNULL)
        leaf = Path(folder) / "codesign0"
        if not leaf.exists():
            raise ValueError("Missing signing certificate. Refusing ad hoc updates.")
        return hashlib.sha1(leaf.read_bytes()).hexdigest().upper()


def identity():
    listing = output("security", "find-identity", "-v", "-p", "codesigning")
    valid = re.findall(r'\b([0-9A-F]{40}) "Apple Development:', listing)
    selected = os.getenv("CLIPLITE_LOCAL_IDENTITY", "").strip().upper()
    if APP.is_symlink():
        raise ValueError("Installation path must not be a symlink")
    if APP.exists():
        verify(APP)
        current = certificate(APP)
        if selected and selected != current:
            raise ValueError("Signing identity differs from the installed app")
        selected = current
    if not selected and len(valid) == 1:
        selected = valid[0]
    if selected not in valid:
        raise ValueError("Need a valid matching Apple Development identity. For a first install "
                         "with multiple identities, set CLIPLITE_LOCAL_IDENTITY to a fingerprint.")
    return selected


def compatible(old, new):
    verify(new)
    if not old.exists():
        return
    verify(old)
    if certificate(old) != certificate(new):
        raise ValueError("Signing certificate changed")
    if int(info(new)["CFBundleVersion"]) < int(info(old)["CFBundleVersion"]):
        raise ValueError("Refusing downgrade")
    for source, candidate in [(old, new), (new, old)]:
        line = output("codesign", "-dr", "-", source, stderr=subprocess.STDOUT)
        requirement = line.partition("designated => ")[2].strip()
        if not requirement:
            raise ValueError("Missing designated requirement")
        run("codesign", "-v", "-R=" + requirement, candidate, stderr=subprocess.DEVNULL)


def compile_archive(tmp, signer):
    bundle = tmp / APP.name
    contents = bundle / "Contents"
    (contents / "MacOS").mkdir(parents=True)
    (contents / "Resources").mkdir()
    shutil.copyfile("Info.plist", contents / "Info.plist")
    for language in ("en", "zh-Hans"):
        directory = language + ".lproj"
        strings = Path("Resources") / directory / "Localizable.strings"
        run("plutil", "-lint", strings)
        (contents / "Resources" / directory).mkdir()
        shutil.copyfile(strings, contents / "Resources" / directory / strings.name)
    icons = tmp / "App.iconset"
    icons.mkdir()
    run("swift", "scripts/Icon.swift", icons)
    run("iconutil", "-c", "icns", icons, "-o", contents / "Resources/ClipLite.icns")
    binary = contents / "MacOS/ClipLite"
    run("swiftc", "-target", "arm64-apple-macosx13.0", "-O", "-whole-module-optimization",
        *sorted(Path("Sources").glob("*.swift")), "-o", binary)
    run("strip", "-x", binary)
    run("xattr", "-cr", bundle)
    run("codesign", "--force", "--timestamp=none", "--sign", signer, bundle)
    archive = tmp / ARCHIVE.name
    run("ditto", "-c", "-k", "--norsrc", "--keepParent", bundle, archive)
    run("scripts/package-check", archive, stdout=subprocess.DEVNULL)
    run("ditto", "-x", "-k", archive, tmp / "checked")
    checked = tmp / "checked" / APP.name
    return archive, checked


def build(tmp, signer):
    archive, checked = compile_archive(tmp, signer)
    if certificate(checked) != signer:
        raise ValueError("Unexpected archive signer")
    compatible(APP, checked)
    ARCHIVE.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ARCHIVE.parent) as dist:
        staged = Path(dist) / ARCHIVE.name
        shutil.copyfile(archive, staged)
        if staged.read_bytes() != archive.read_bytes():
            raise ValueError("Archive copy failed")
        staged.replace(ARCHIVE)
    print("Verified private archive", ARCHIVE, info(checked)["CFBundleShortVersionString"])
    return checked


def running():
    # Match the exact main executable, excluding decoder and permission-check subprocesses.
    executable = str(APP / "Contents/MacOS/ClipLite")
    for line in output("ps", "-axww", "-o", "command=").splitlines():
        if line == executable:
            return True
        if line.startswith(executable + " "):
            args = line[len(executable) + 1:].split()
            if not any(arg.startswith(("--check-", "--decode-stream")) for arg in args):
                return True
    return False


def stop():
    if not running():
        return
    run("osascript", "-e", f'tell application "{APP}" to quit', timeout=15)
    for _ in range(100):
        if not running():
            return
        time.sleep(0.1)
    raise RuntimeError("ClipLite did not quit. No forced termination.")


def start():
    run("open", "-g", APP)
    time.sleep(1)
    if not running():
        raise RuntimeError("ClipLite failed to start")


def permissions():
    result = {}
    with tempfile.TemporaryDirectory() as tmp:
        for kind, negative in [("screen", "not-confirmed"), ("paste", "not-granted")]:
            report = Path(tmp) / kind
            run("open", "-n", "-g", "--stdout", report, APP, "--args", f"--check-{kind}-access")
            for _ in range(80):
                if report.exists() and report.stat().st_size:
                    break
                time.sleep(0.1)
            value = report.read_text().strip()
            if value not in ("granted", negative):
                raise RuntimeError("No reliable permission result for " + kind)
            result[kind] = value
    return result


def compare(before, after):
    lost = [k for k, v in before.items() if v == "granted" and after.get(k) != v]
    if lost:
        raise RuntimeError("Lost permission: " + ", ".join(lost))


def install(candidate):
    APP.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=APP.parent, prefix=".clip-update-") as tmp:
        staged = Path(tmp) / APP.name
        run("ditto", "--norsrc", candidate, staged)
        compatible(APP, staged)
        previous = APP.exists()
        before = permissions() if previous else {}
        print("Before:", before, flush=True)
        stop()
        # Keep the backup outside the temporary directory so a failed restore cannot erase it.
        backup = Path(tmp + ".backup")
        if previous:
            APP.rename(backup)
        try:
            staged.rename(APP)
            verify(APP)
            start()
            after = permissions()
            print("After:", after, flush=True)
            compare(before, after)
            if not running():
                raise RuntimeError("ClipLite exited unexpectedly")
        except BaseException:
            if previous:
                print("Restoring backup from", backup, file=sys.stderr)
                stop()
                if APP.exists():
                    APP.rename(Path(tmp) / "failed.app")
                backup.rename(APP)
                start()
            raise
        if previous:
            shutil.rmtree(backup)
        print("Installed", info(APP)["CFBundleShortVersionString"], "at ~/Applications/ClipLite.app")


def main():
    Path(".build").mkdir(exist_ok=True)
    with open(".build/release.lock", "a") as lock, tempfile.TemporaryDirectory() as tmp:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        candidate = build(Path(tmp), identity())
        if sys.argv[1] == "deploy":
            install(candidate)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(f"{error.cmd[0]} failed (exit {error.returncode})")
    except (OSError, ValueError, RuntimeError) as error:
        sys.exit(str(error))
