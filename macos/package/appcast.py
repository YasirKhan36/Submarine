"""Stage and verify signed Submarine updates with the pinned Sparkle tools."""

import argparse
import base64
import binascii
import hashlib
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
from urllib.parse import urlsplit
import xml.etree.ElementTree as ET


REPO = "YasirKhan36/Submarine"
RELEASES = f"https://github.com/{REPO}/releases"
PRODUCTION_FEED = f"{RELEASES}/latest/download/appcast.xml"
SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)


def sparkle(name):
    return f"{{{SPARKLE}}}{name}"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def signed_value(value, length):
    try:
        decoded = base64.b64decode(value, validate=True)
    except (binascii.Error, ValueError):
        raise ValueError("Invalid Sparkle EdDSA material") from None
    if len(decoded) != length or base64.b64encode(decoded).decode() != value:
        raise ValueError("Invalid Sparkle EdDSA material")
    return decoded


def integer_build(value):
    if not isinstance(value, str) or re.fullmatch(r"[1-9][0-9]*", value) is None:
        raise ValueError(f"Invalid positive integer bundle build: {value!r}")
    return int(value)


def candidate(info_path, build, feed, public_key):
    with info_path.open("rb") as file:
        info = plistlib.load(file)
    build_number = integer_build(info.get("CFBundleVersion"))
    if build_number != build:
        raise ValueError(f"Expected CFBundleVersion {build}, found {build_number}")
    policy = {
        "CFBundleIdentifier": "local.submarine",
        "SUFeedURL": feed,
        "SUPublicEDKey": public_key,
        "SUEnableAutomaticChecks": True,
        "SUAutomaticallyUpdate": True,
        "SUAllowsAutomaticUpdates": True,
        "SUEnableSystemProfiling": False,
        "SUVerifyUpdateBeforeExtraction": True,
        "SURequireSignedFeed": True,
        "SUSignedFeedFailureExpirationInterval": 0,
    }
    for key, expected in policy.items():
        configured = info.get(key)
        if type(configured) is not type(expected) or configured != expected:
            raise ValueError(f"Candidate has incorrect {key} in Info.plist")
    return info


class Signer:
    def __init__(self, distribution, account, test_key):
        self.distribution = distribution
        self.account = account
        self.test_key = test_key

    def verify_key(self, expected):
        signed_value(expected, 32)
        if self.test_key is None:
            actual = run(self.distribution / "bin/generate_keys", "--account", self.account, "-p",
                         capture_output=True, text=True).stdout.strip()
        else:
            helper = Path(__file__).with_name("test-sparkle-key.swift")
            actual = run("xcrun", "swift", helper, self.test_key, capture_output=True, text=True).stdout.strip()
        if actual != expected:
            raise ValueError("Sparkle signing key does not match the candidate public key")

    def tool(self, *args):
        key = ["--ed-key-file", self.test_key] if self.test_key else ["--account", self.account]
        return run(self.distribution / "bin/sign_update", *key, *args, capture_output=True, text=True).stdout.strip()

    def verify_feed(self, path):
        self.tool("--verify", path)
        return ET.parse(path).getroot()

    def verify_zip(self, archive, enclosure):
        signature = enclosure.attrib[sparkle("edSignature")]
        signed_value(signature, 64)
        if enclosure.get("length") != str(archive.stat().st_size):
            raise ValueError("Update ZIP length does not match its signed enclosure")
        self.tool("--verify", archive, signature)


def latest_build(feed):
    versions = [integer_build(item.findtext(sparkle("version"))) for item in feed.findall("channel/item")]
    if not versions:
        raise ValueError("Signed feed contains no builds")
    return max(versions)


def require_newer(build, previous):
    if build <= previous:
        raise ValueError(f"Candidate build {build} must be higher than latest verified build {previous}")


def https_download(url, path):
    run("curl", "--fail", "--silent", "--show-error", "--location", "--proto", "=https", "--proto-redir", "=https",
        "--retry", "2", "--connect-timeout", "15", "--max-time", "120", "--output", path, url)


def production_previous(signer, bootstrap):
    with TemporaryDirectory(prefix="submarine-latest-") as work:
        work = Path(work)
        if bootstrap:
            info = work / "release.json"
            https_download(f"https://api.github.com/repos/{REPO}/releases/latest", info)
            release = json.loads(info.read_bytes())
            assets = {asset["name"] for asset in release["assets"]}
            if (release["tag_name"] != "v1.0.0" or release["draft"] or release["prerelease"]
                    or "appcast.xml" in assets
                    or not {"Submarine-v1.0.0-macos-universal.zip", "Submarine-v1.0.0-macos-universal.dmg"} <= assets):
                raise ValueError("Bootstrap is only available while v1.0.0 is the latest release without an appcast")
            return 5
        feed = work / "appcast.xml"
        https_download(PRODUCTION_FEED, feed)
        return latest_build(signer.verify_feed(feed))


def archive_url(version, name, feed):
    if feed == PRODUCTION_FEED:
        return f"{RELEASES}/download/v{version}/{name}"
    return f"{feed.rsplit('/', 1)[0]}/{name}"


def make_feed(info, archive, outfile, notes, signer):
    version = info["CFBundleShortVersionString"]
    signature = signer.tool("-p", archive)
    signed_value(signature, 64)
    rss = ET.Element("rss", version="2.0")
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "Submarine"
    ET.SubElement(channel, "link").text = info["SUFeedURL"]
    ET.SubElement(channel, "description").text = "Submarine updates"
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = f"Submarine {version}"
    ET.SubElement(item, "link").text = f"{RELEASES}/tag/v{version}"
    ET.SubElement(item, "description").text = notes
    ET.SubElement(item, sparkle("version")).text = info["CFBundleVersion"]
    ET.SubElement(item, sparkle("shortVersionString")).text = version
    ET.SubElement(item, sparkle("minimumSystemVersion")).text = info["LSMinimumSystemVersion"]
    enclosure = ET.SubElement(item, "enclosure", {
        "url": archive_url(version, archive.name, info["SUFeedURL"]),
        "length": str(archive.stat().st_size),
        "type": "application/octet-stream",
        sparkle("edSignature"): signature,
    })
    ET.indent(rss, space="  ")
    ET.ElementTree(rss).write(outfile, encoding="utf-8", xml_declaration=True)
    signer.tool(outfile)
    signer.verify_feed(outfile)
    signer.verify_zip(archive, enclosure)


def release_names(version):
    prefix = f"Submarine-v{version}-macos-universal"
    return [f"{prefix}.dmg", f"{prefix}.zip", "appcast.xml", "SHA256SUMS.txt"]


def draft_assets(release, version):
    tag = f"v{version}"
    if release["tagName"] != tag or not release["isDraft"] or release["isPrerelease"]:
        raise ValueError(f"{tag} must be a stable draft")
    assets = {asset["name"] for asset in release["assets"] if asset["state"] == "uploaded"}
    missing = set(release_names(version)) - assets
    if missing:
        raise ValueError(f"Draft {tag} is missing uploaded assets: {', '.join(sorted(missing))}")


def verify_draft(version, build, signer, staged):
    tag = f"v{version}"
    result = run("gh", "release", "view", tag, "--repo", REPO,
                 "--json", "tagName,isDraft,isPrerelease,assets", text=True, capture_output=True)
    draft_assets(json.loads(result.stdout), version)
    names = release_names(version)
    patterns = [arg for name in names for arg in ("--pattern", name)]
    with TemporaryDirectory(prefix="submarine-draft-") as work:
        run("gh", "release", "download", tag, "--repo", REPO, "--dir", work, *patterns)
        work = Path(work)
        dmg, archive, feed, sums = [work / name for name in names]
        for name in names:
            local = hashlib.sha256((staged / name).read_bytes()).digest()
            remote = hashlib.sha256((work / name).read_bytes()).digest()
            if local != remote:
                raise ValueError(f"Downloaded draft asset differs from staging: {name}")
        expected = {name: hashlib.sha256((work / name).read_bytes()).hexdigest() for name in names[:3]}
        recorded = {name: value for value, name in (line.split() for line in sums.read_text().splitlines())}
        if expected != recorded:
            raise ValueError("Downloaded draft files do not match SHA256SUMS.txt")
        xml = signer.verify_feed(feed)
        items = xml.findall("channel/item")
        if (len(items) != 1 or latest_build(xml) != build
                or items[0].findtext(sparkle("shortVersionString")) != version):
            raise ValueError("Signed draft appcast does not identify the candidate version and build")
        enclosure = items[0].find("enclosure")
        if enclosure is None or enclosure.get("url") != archive_url(version, archive.name, PRODUCTION_FEED):
            raise ValueError("Signed draft appcast does not point to the versioned release ZIP")
        signer.verify_zip(archive, enclosure)
        run("hdiutil", "verify", dmg, capture_output=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sparkle-dir", type=Path, required=True)
    parser.add_argument("--account", default="submarine")
    parser.add_argument("--public-key", required=True)
    parser.add_argument("--test-key", type=Path)
    parser.add_argument("--key-file", type=Path, help="sign with this production key file instead of the keychain")
    parser.add_argument("--test-feed")
    commands = parser.add_subparsers(dest="command", required=True)
    preflight = commands.add_parser("preflight")
    preflight.add_argument("info", type=Path)
    preflight.add_argument("--build", type=int, required=True)
    previous = preflight.add_mutually_exclusive_group()
    previous.add_argument("--bootstrap", action="store_true")
    previous.add_argument("--test-previous-feed", type=Path)
    create = commands.add_parser("create")
    create.add_argument("info", type=Path)
    create.add_argument("zip", type=Path)
    create.add_argument("output", type=Path)
    create.add_argument("--build", type=int, required=True)
    create.add_argument("--notes", type=Path)
    draft = commands.add_parser("verify-draft")
    draft.add_argument("version")
    draft.add_argument("--build", type=int, required=True)
    draft.add_argument("--bootstrap", action="store_true")
    draft.add_argument("--staged", type=Path, required=True)
    args = parser.parse_args()

    if bool(args.test_key) != bool(args.test_feed):
        parser.error("Test feeds require both --test-key and --test-feed")
    if args.test_feed:
        url = urlsplit(args.test_feed)
        if url.scheme != "https" or not url.hostname or url.hostname == "github.com" or not url.path.endswith("/appcast.xml"):
            parser.error("Use an isolated HTTPS test feed ending in /appcast.xml")

    if args.key_file and args.test_key:
        parser.error("Choose --key-file or --test-key, not both")
    signer = Signer(args.sparkle_dir, args.account, args.test_key or args.key_file)
    signer.verify_key(args.public_key)
    if args.command == "verify-draft":
        if args.test_key:
            parser.error("Draft verification requires the production key")
        require_newer(args.build, production_previous(signer, args.bootstrap))
        verify_draft(args.version, args.build, signer, args.staged)
        print(f"Verified signed draft assets for v{args.version} build {args.build}")
        return

    info = candidate(args.info, args.build, args.test_feed or PRODUCTION_FEED, args.public_key)
    if args.command == "preflight":
        if args.test_key:
            if args.test_previous_feed:
                previous = latest_build(signer.verify_feed(args.test_previous_feed))
            elif args.bootstrap:
                previous = 0
            else:
                parser.error("Select --test-previous-feed or --bootstrap for an isolated feed")
        else:
            if args.test_previous_feed:
                parser.error("A local baseline is only allowed for an isolated test feed")
            previous = production_previous(signer, args.bootstrap)
        require_newer(args.build, previous)
        print(f"Candidate build {args.build} advances beyond build {previous}")
    else:
        if args.output.name != "appcast.xml":
            parser.error("The signed feed must be named appcast.xml")
        notes = args.notes.read_text(encoding="utf-8") if args.notes else "See the release on GitHub for details."
        make_feed(info, args.zip, args.output, notes, signer)
        print(f"Verified signed feed and ZIP for build {args.build}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, ET.ParseError, subprocess.CalledProcessError) as error:
        print(error, file=sys.stderr)
        if isinstance(error, subprocess.CalledProcessError) and error.stderr:
            print(error.stderr.strip(), file=sys.stderr)
        sys.exit(1)
