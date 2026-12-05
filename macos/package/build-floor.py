#!/usr/bin/env python3
"""Require an explicit build above the most recent tagged release and any known floor."""
import re
import subprocess
import sys


def tagged_build(repo):
    tag = subprocess.run(["git", "-C", repo, "describe", "--tags", "--abbrev=0", "--match", "v[0-9]*"],
                         capture_output=True, text=True, check=True).stdout.strip()
    def read(path):
        return subprocess.run(["git", "-C", repo, "show", f"{tag}:{path}"],
                              capture_output=True, text=True).stdout
    env = read("macos/version.env")
    match = re.search(r"^SUBMARINE_BUILD=([1-9][0-9]*)$", env, re.MULTILINE)
    if not env:
        match = re.search(r"<key>CFBundleVersion</key><string>([1-9][0-9]*)</string>", read("macos/build.sh"))
    if not match:
        raise ValueError(f"Cannot determine build number for {tag}")
    return tag, int(match.group(1))


def check(repo, candidate, previous=None):
    tag, tagged = tagged_build(repo)
    floor = max(tagged, previous or 0)
    if candidate <= floor:
        raise ValueError(f"Candidate build {candidate} must exceed build {floor} (tag {tag}: {tagged})")
    print(f"Candidate build {candidate} exceeds local floor {floor} (tag {tag}: {tagged})")


if __name__ == "__main__":
    try:
        check(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]) if len(sys.argv) > 3 else None)
    except (ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Build floor check failed: {error}")
