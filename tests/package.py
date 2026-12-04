"""Build and verify Submarine's DMG installer, release artifacts, Homebrew cask, and safe uninstall."""

import hashlib
import os
import plistlib
import re
import shutil
import subprocess
import sys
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


def bundle_version() -> str:
    text = (REPO_ROOT / "macos" / "build.sh").read_text(encoding="utf-8")
    m = re.search(r"CFBundleShortVersionString</key><string>([^<]+)</string>", text)
    assert m, "Could not find CFBundleShortVersionString in macos/build.sh"
    return m.group(1)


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


def verify_dmg(dmg_path: Path, throwaway_home: Path):
    assert dmg_path.is_file() and dmg_path.stat().st_size > 0, f"Missing or empty DMG: {dmg_path}"
    mount_point, dev_entry = attach_dmg(dmg_path)
    try:
        # 1. Submarine.app bundle, icon, code signature, and runnable binary
        app = mount_point / "Submarine.app"
        assert app.is_dir() and not app.is_symlink(), f"Expected Submarine.app directory in {mount_point}"
        info = plistlib.loads((app / "Contents" / "Info.plist").read_bytes())
        assert info.get("CFBundleIdentifier") == "local.submarine", info
        assert info.get("CFBundleExecutable") == "submarine", info
        assert info.get("CFBundleIconFile") == "AppIcon", info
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
    ver = bundle_version()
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

    # Verify AppMover moves a copy with quarantine metadata into an empty temp target, strips quarantine
    # recursively, and never touches host preferences, user data, or Bin. Tagging a non-executable resource
    # inside the bundle tests recursive xattr stripping without triggering a macOS Gatekeeper UI dialog.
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
    assert qcheck.returncode != 0, f"AppMover left com.apple.quarantine on moved bundle: {qcheck.stdout}"
    leftovers = [p for p in move_target.iterdir() if p.name.startswith(".Submarine-moving-")]
    assert not leftovers, f"AppMover left staging directories behind: {leftovers}"
    print("PASS: AppMover moves Submarine.app cleanly, strips quarantine recursively, and leaves no staging leftovers")


def main():
    with TemporaryDirectory(prefix="submarine-pkg-test-") as raw_tmp:
        tmp = Path(raw_tmp)
        dmg_path = tmp / "Submarine-fast.dmg"
        run(["bash", "macos/install.sh", "--dmg", str(dmg_path)], env={"DMG_FAST": "1"})
        verify_dmg(dmg_path, tmp / "home")
        verify_release_and_cask(tmp)


if __name__ == "__main__":
    main()
