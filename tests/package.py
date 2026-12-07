"""Build and verify Submarine's DMG installer, release artifacts, Homebrew cask, and safe uninstall."""

import argparse
import hashlib
import importlib.util
import os
import plistlib
import re
import shutil
import subprocess
import sys
import time
import zipfile
from pathlib import Path
from tempfile import TemporaryDirectory

REPO_ROOT = Path(__file__).resolve().parent.parent


def run(cmd, env=None, check=True, timeout=180):
    merged = dict(os.environ)
    if env:
        merged.update(env)
    result = subprocess.run(cmd, cwd=str(REPO_ROOT), capture_output=True, text=True, env=merged, timeout=timeout)
    if check and result.returncode != 0:
        raise AssertionError(f"Command failed ({result.returncode}): {cmd}\nstdout:\n{result.stdout}\nstderr:\n{result.stderr}")
    return result


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def bundle_setting(key):
    values = dict(line.split("=", 1) for line in (REPO_ROOT / "macos" / "version.env").read_text().splitlines())
    return values[{"CFBundleShortVersionString": "SUBMARINE_VERSION", "CFBundleVersion": "SUBMARINE_BUILD"}[key]]


def attach_dmg(dmg_path: Path):
    result = subprocess.run(
        ["hdiutil", "attach", "-readonly", "-nobrowse", "-plist", str(dmg_path)],
        capture_output=True,
        timeout=60,
    )
    assert result.returncode == 0, result.stderr.decode("utf-8", errors="replace")
    plist = plistlib.loads(result.stdout)
    mount_point = None
    dev_entry = None
    for entity in plist.get("system-entities", []):
        if "mount-point" in entity:
            mount_point = Path(entity["mount-point"])
            dev_entry = entity.get("dev-entry")
            break
    assert mount_point and mount_point.is_dir(), f"No mount-point found in hdiutil plist: {plist}"
    return mount_point, dev_entry


def detach_dmg(target: str):
    res = subprocess.run(["hdiutil", "detach", target, "-quiet"], capture_output=True, timeout=30)
    if res.returncode != 0:
        subprocess.run(["hdiutil", "detach", target, "-force", "-quiet"], capture_output=True, timeout=30)


def verify_dmg(dmg_path: Path, throwaway_home: Path, expected_version=None, expected_build=None):
    assert dmg_path.is_file() and dmg_path.stat().st_size > 0, f"Missing or empty DMG: {dmg_path}"
    mount_point, dev_entry = attach_dmg(dmg_path)
    try:
        # 1. Volume name, Submarine.app bundle, icon, code signature, and runnable binary
        ver = expected_version or bundle_setting("CFBundleShortVersionString")
        build = expected_build or bundle_setting("CFBundleVersion")
        assert re.fullmatch(rf"Submarine {re.escape(ver)}( \d+)?", mount_point.name), (
            f"Unexpected DMG volume name: {mount_point.name!r} (expected 'Submarine {ver}')"
        )
        app = mount_point / "Submarine.app"
        assert app.is_dir() and not app.is_symlink(), f"Expected Submarine.app directory in {mount_point}"
        info = plistlib.loads((app / "Contents" / "Info.plist").read_bytes())
        assert info.get("CFBundleIdentifier") == "local.submarine", info
        assert info.get("CFBundleExecutable") == "submarine", info
        assert info.get("CFBundleIconFile") == "AppIcon", info
        assert info.get("CFBundleShortVersionString") == ver, info
        assert info.get("CFBundleVersion") == build, info
        icon = app / "Contents" / "Resources" / "AppIcon.icns"
        assert icon.is_file() and icon.stat().st_size > 0, "Missing AppIcon.icns inside mounted app"
        run(["codesign", "--verify", "--strict", str(app)])

        exe = app / "Contents" / "MacOS" / "submarine"
        sea_dir = throwaway_home / "dmg-sea"
        sea_dir.mkdir(parents=True, exist_ok=True)
        check = run([str(exe), "--check"], env={"SUBMARINE_HOME": str(sea_dir), "HOME": str(throwaway_home)})
        assert "0 things" in check.stdout, check.stdout
        print("PASS: mounted DMG contains a valid, signed, runnable Submarine.app with AppIcon.icns")

        # 2. Applications symlink
        apps_link = mount_point / "Applications"
        assert apps_link.is_symlink(), f"Expected Applications symlink in {mount_point}"
        assert os.readlink(apps_link) == "/Applications", os.readlink(apps_link)
        print("PASS: mounted DMG contains Applications symlink -> /Applications")

        # 3. Background artwork (.background.tiff from dmgbuild) and volume icon
        bg_candidates = [mount_point / ".background.tiff"]
        bg_dir = mount_point / ".background"
        if bg_dir.is_dir():
            bg_candidates.extend(p for p in bg_dir.iterdir() if p.is_file())
        bg_files = [p for p in bg_candidates if p.is_file() and p.stat().st_size > 0]
        assert bg_files, f"No background image found in {mount_point}"
        bg_header = bg_files[0].read_bytes()[:4]
        assert bg_header in (b"II*\x00", b"MM\x00*", b"\x89PNG"), f"Unexpected background header: {bg_header!r}"
        vol_icon = mount_point / ".VolumeIcon.icns"
        assert vol_icon.is_file() and vol_icon.stat().st_size > 0, "Missing .VolumeIcon.icns"
        print(f"PASS: mounted DMG has background ({bg_files[0].name}) and volume icon")

        # 4. Finder layout (.DS_Store)
        ds_store = mount_point / ".DS_Store"
        assert ds_store.is_file() and ds_store.stat().st_size > 0, "Missing or empty .DS_Store"
        ds_bytes = ds_store.read_bytes()
        assert "Submarine.app".encode("utf-16-be") in ds_bytes, ".DS_Store missing Submarine.app layout entry"
        assert "Applications".encode("utf-16-be") in ds_bytes, ".DS_Store missing Applications layout entry"
        assert b"Iloc" in ds_bytes and b"icvp" in ds_bytes, ".DS_Store missing Finder icon view settings"
        assert b"{{240, 160}, {640, 468}}" in ds_bytes, ".DS_Store missing 640x468 WindowBounds"
        print("PASS: mounted DMG has .DS_Store with Finder icon layout, 640x468 bounds, and view settings")
    finally:
        detach_dmg(dev_entry or str(mount_point))


def verify_release_and_cask(tmp: Path):
    ver = bundle_setting("CFBundleShortVersionString")
    dist_dir = tmp / "dist"
    cask_out = tmp / "submarine.rb"
    run(
        [
            "bash",
            "macos/release.sh",
            "--fast",
            "--skip-tests",
            "--version",
            ver,
            "--out",
            str(dist_dir),
            "--cask-out",
            str(cask_out),
        ]
    )

    tag = f"v{ver}"
    dmg_name = f"Submarine-{tag}-macos-universal.dmg"
    zip_name = f"Submarine-{tag}-macos-universal.zip"
    dmg_path = dist_dir / dmg_name
    zip_path = dist_dir / zip_name
    sums_path = dist_dir / "SHA256SUMS.txt"

    assert (dist_dir / "Submarine.app").is_dir(), "release.sh did not produce Submarine.app"
    assert dmg_path.is_file() and zip_path.is_file() and sums_path.is_file(), list(dist_dir.iterdir())

    # Verify SHA256SUMS.txt matches both artifacts
    sums = {}
    for line in sums_path.read_text(encoding="utf-8").splitlines():
        parts = line.strip().split()
        if len(parts) == 2:
            sums[parts[1].lstrip("*")] = parts[0].lower()
    assert sums.get(dmg_name) == sha256_file(dmg_path), (sums.get(dmg_name), sha256_file(dmg_path))
    zip_sha = sha256_file(zip_path)
    assert sums.get(zip_name) == zip_sha, (sums.get(zip_name), zip_sha)
    print("PASS: release.sh produces .app, .dmg, .zip, and matching SHA256SUMS.txt")

    # Verify .zip unpacks cleanly to a signed Submarine.app
    unpacked = tmp / "unpacked"
    run(["ditto", "-x", "-k", str(zip_path), str(unpacked)])
    run(["codesign", "--verify", "--strict", str(unpacked / "Submarine.app")])
    print("PASS: release .zip unpacks to a valid signed Submarine.app")

    # Verify rendered cask & committed cask Ruby syntax
    cask_text = cask_out.read_text(encoding="utf-8")
    assert f'version "{ver}"' in cask_text, cask_text
    assert f'sha256 "{zip_sha}"' in cask_text, cask_text
    run(["ruby", "-c", str(cask_out)])
    run(["ruby", "-c", str(REPO_ROOT / "Casks" / "submarine.rb")])
    print("PASS: Homebrew cask renders with matching version/SHA-256 and valid Ruby syntax")

    # Verify install.sh --to --uninstall works safely and refuses foreign apps and symlinks
    install_target = tmp / "apps"
    install_target.mkdir()
    run(["ditto", str(dist_dir / "Submarine.app"), str(install_target / "Submarine.app")])
    run(["bash", "macos/install.sh", "--to", str(install_target), "--uninstall"])
    assert not (install_target / "Submarine.app").exists(), "Uninstall did not remove Submarine.app"

    # Foreign app refusal
    foreign = install_target / "Submarine.app" / "Contents"
    foreign.mkdir(parents=True)
    (foreign / "Info.plist").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.example.other</string></dict></plist>\n',
        encoding="utf-8",
    )
    refused = run(["bash", "macos/install.sh", "--to", str(install_target), "--uninstall"], check=False)
    assert refused.returncode != 0 and (install_target / "Submarine.app").exists(), refused.stderr
    shutil.rmtree(install_target / "Submarine.app")

    # Symlink refusal
    (install_target / "Submarine.app").symlink_to(tmp)
    refused_link = run(["bash", "macos/install.sh", "--to", str(install_target), "--uninstall"], check=False)
    assert refused_link.returncode != 0 and (install_target / "Submarine.app").is_symlink(), refused_link.stderr
    print("PASS: install.sh --to --uninstall removes Submarine.app and refuses foreign apps or symlinks")

    # A quarantined resource checks the moved copy comes out clean (so it never runs translocated, where Sparkle
    # can't update it) without opening a quarantined bundle or changing system Gatekeeper policy.
    move_source = tmp / "move-src" / "Submarine.app"
    move_source.parent.mkdir()
    run(["ditto", str(dist_dir / "Submarine.app"), str(move_source)])
    src_icon = move_source / "Contents" / "Resources" / "AppIcon.icns"
    run(["/usr/bin/xattr", "-w", "com.apple.quarantine", "01c1;00000000;Safari;", str(src_icon)])
    assert run(["/usr/bin/xattr", "-p", "com.apple.quarantine", str(src_icon)]).returncode == 0

    move_target = tmp / "move-dest"
    move_target.mkdir()
    move_home = tmp / "move-home"
    move_sea = tmp / "move-sea"
    move_home.mkdir()
    move_sea.mkdir()
    exe = move_source / "Contents" / "MacOS" / "submarine"
    run(
        [str(exe), "-MoveAnswer", "move", "-neverOfferMove", "NO"],
        env={
            "SUBMARINE_MOVE_TEST": "1",
            "SUBMARINE_MOVE_TARGET": str(move_target),
            "HOME": str(move_home),
            "SUBMARINE_HOME": str(move_sea),
        },
        timeout=15,
    )
    moved_app = move_target / "Submarine.app"
    assert moved_app.is_dir(), f"AppMover did not copy Submarine.app into {move_target}"
    run(["codesign", "--verify", "--strict", str(moved_app)])
    moved_icon = moved_app / "Contents" / "Resources" / "AppIcon.icns"
    qcheck = run(["/usr/bin/xattr", "-p", "com.apple.quarantine", str(moved_icon)], check=False)
    assert qcheck.returncode != 0, f"moved copy is still quarantined: {qcheck.stdout}"
    leftovers = [p for p in move_target.iterdir() if p.name.startswith(".Submarine-moving-")]
    assert not leftovers, f"AppMover left staging directories behind: {leftovers}"
    print("PASS: AppMover clears quarantine on the moved copy, keeps its signature valid, and leaves no staging leftovers")

    # Verify --dmg --app reads the packaged bundle's version instead of checkout version.env
    alt_app = tmp / "alt-ver" / "Submarine.app"
    alt_app.parent.mkdir()
    run(["ditto", str(dist_dir / "Submarine.app"), str(alt_app)])
    alt_info_path = alt_app / "Contents" / "Info.plist"
    alt_info = plistlib.loads(alt_info_path.read_bytes())
    alt_info["CFBundleShortVersionString"] = "1.9.9"
    alt_info_path.write_bytes(plistlib.dumps(alt_info))
    run(["codesign", "--force", "--sign", "-", str(alt_app)])
    alt_dmg = tmp / "Submarine-alt.dmg"
    run(["bash", "macos/install.sh", "--dmg", str(alt_dmg), "--app", str(alt_app)])
    verify_dmg(alt_dmg, tmp / "alt-home", expected_version="1.9.9")
    print("PASS: install.sh --dmg --app labels the DMG from the packaged app's version")

    # Two-instance AppMover check: if the installed copy refuses termination (unsaved draft), abort without replacing it.
    marker = moved_app / "Contents" / "Resources" / "keep-running-marker"
    marker.write_text("intact\n", encoding="utf-8")
    running_env = dict(os.environ, HOME=str(move_home), SUBMARINE_HOME=str(move_sea))
    running = subprocess.Popen(
        [
            str(moved_app / "Contents" / "MacOS" / "submarine"),
            "-neverOfferMove", "YES",
            "-welcomeDone", "YES",
            "-tipsOff", "YES",
            "-HoldCapture", "Keep draft",
        ],
        cwd=str(REPO_ROOT),
        env=running_env,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    try:
        time.sleep(1.5)
        assert running.poll() is None, "Installed copy exited before AppMover ran"
        aborted = run(
            [str(exe), "-MoveAnswer", "move", "-neverOfferMove", "NO"],
            env={
                "SUBMARINE_MOVE_TEST": "1",
                "SUBMARINE_MOVE_TARGET": str(move_target),
                "HOME": str(move_home),
                "SUBMARINE_HOME": str(move_sea),
            },
            check=False,
            timeout=15,
        )
        assert aborted.returncode != 0, f"AppMover replaced a running copy that refused to quit: {aborted.stdout}\n{aborted.stderr}"
        assert running.poll() is None, "Installed copy with capture draft terminated unexpectedly"
        assert marker.read_text(encoding="utf-8") == "intact\n", "Installed bundle was replaced despite running instance"
        leftovers = [p for p in move_target.iterdir() if p.name.startswith(".Submarine-moving-")]
        assert not leftovers, f"AppMover left staging directories behind after abort: {leftovers}"
        print("PASS: AppMover aborts without replacing a running copy that keeps a capture draft")
    finally:
        if running.poll() is None:
            running.kill()
            running.wait(timeout=5)
        if marker.exists():
            marker.unlink()


def verify_signed_feed(tmp):
    package = REPO_ROOT / "macos" / "package"
    spec = importlib.util.spec_from_file_location("submarine_appcast", package / "appcast.py")
    appcast = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(appcast)
    distribution = Path(run(["bash", str(package / "fetch-sparkle.sh")]).stdout.strip())
    seed = tmp / "test-seed"
    public = run(["xcrun", "swift", str(package / "test-sparkle-key.swift"), "--generate", str(seed)]).stdout.strip()
    assert seed.stat().st_mode & 0o777 == 0o600
    signer = appcast.Signer(distribution, "unused-test-account", seed)
    signer.verify_key(public)
    version = bundle_setting("CFBundleShortVersionString")
    build = int(bundle_setting("CFBundleVersion"))
    feed_url = "https://localhost:4443/fixture/appcast.xml"
    policy = {
        "CFBundleIdentifier": "local.submarine",
        "CFBundleVersion": str(build),
        "CFBundleShortVersionString": version,
        "LSMinimumSystemVersion": "14.0",
        "SUFeedURL": feed_url,
        "SUPublicEDKey": public,
        "SUEnableAutomaticChecks": True,
        "SUAutomaticallyUpdate": True,
        "SUAllowsAutomaticUpdates": True,
        "SUEnableSystemProfiling": False,
        "SUVerifyUpdateBeforeExtraction": True,
        "SURequireSignedFeed": True,
        "SUSignedFeedFailureExpirationInterval": 0,
    }
    info = tmp / "Info.plist"
    info.write_bytes(plistlib.dumps(policy))
    archive = tmp / appcast.release_names(version)[1]
    with zipfile.ZipFile(archive, "w") as zip_file:
        zip_file.writestr("Submarine.app/Contents/Info.plist", info.read_bytes())
    feed = tmp / "appcast.xml"
    appcast.make_feed(appcast.candidate(info, build, feed_url, public), archive, feed, "Fixture & release notes", signer)
    xml = signer.verify_feed(feed)
    assert appcast.latest_build(xml) == build
    item = xml.find("channel/item")
    assert item.findtext(appcast.sparkle("shortVersionString")) == version
    assert item.findtext(appcast.sparkle("minimumSystemVersion")) == "14.0"
    assert item.findtext("description") == "Fixture & release notes"
    enclosure = item.find("enclosure")
    assert enclosure.get("url") == feed_url.rsplit("/", 1)[0] + "/" + archive.name
    assert enclosure.get("length") == str(archive.stat().st_size)

    def rejects(function, error):
        try:
            function()
        except error:
            return
        raise AssertionError(f"Expected {error} for {function}")

    original = archive.read_bytes()
    archive.write_bytes(original[:-1] + bytes([original[-1] ^ 1]))
    rejects(lambda: signer.verify_zip(archive, enclosure), subprocess.CalledProcessError)
    archive.write_bytes(original)
    tampered = tmp / "tampered.xml"
    tampered.write_bytes(feed.read_bytes().replace(b"Fixture", b"Altered"))
    rejects(lambda: signer.verify_feed(tampered), subprocess.CalledProcessError)
    appcast.require_newer(build + 1, appcast.latest_build(xml))
    rejects(lambda: appcast.require_newer(build, appcast.latest_build(xml)), ValueError)
    rejects(lambda: appcast.require_newer(build - 1, appcast.latest_build(xml)), ValueError)
    rejects(lambda: appcast.candidate(info, build + 1, feed_url, public), ValueError)
    info.write_bytes(plistlib.dumps(dict(policy, SUSignedFeedFailureExpirationInterval=False)))
    rejects(lambda: appcast.candidate(info, build, feed_url, public), ValueError)
    download = {
        "tagName": f"v{version}",
        "isDraft": True,
        "isPrerelease": False,
        "assets": [{"name": asset, "state": "uploaded"} for asset in appcast.release_names(version)],
    }
    appcast.draft_assets(download, version)
    download["assets"] = [asset for asset in download["assets"] if asset["name"] != "appcast.xml"]
    rejects(lambda: appcast.draft_assets(download, version), ValueError)
    print("PASS: Sparkle signed the exact feed and ZIP, rejects tampering on both, requires increasing builds and a draft with appcast.xml")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sparkle-fixtures-only", action="store_true")
    args = parser.parse_args()
    with TemporaryDirectory(prefix="submarine-pkg-test-") as raw_tmp:
        tmp = Path(raw_tmp)
        verify_signed_feed(tmp)
        if not args.sparkle_fixtures_only:
            dmg_path = tmp / "Submarine-fast.dmg"
            run(["bash", "macos/install.sh", "--dmg", str(dmg_path)], env={"DMG_FAST": "1"})
            verify_dmg(dmg_path, tmp / "home")
            verify_release_and_cask(tmp)


if __name__ == "__main__":
    main()
