#!/bin/bash
set -euo pipefail

caller_pwd="$PWD"
script_dir="$(cd "$(dirname "$0")" && pwd -P)"
repo_root="$(cd "$script_dir/.." && pwd -P)"

repo="YasirKhan36/Submarine"
out_dir="$repo_root/dist"
requested_version=""
update_cask=false
cask_out="$repo_root/Casks/submarine.rb"
fast=false
skip_tests=false

if [[ -n "${DMG_FAST:-}" ]]; then
    fast=true
fi

usage() {
    cat <<'USAGE'
Usage: bash macos/release.sh [options]

Builds and verifies a universal Submarine.app (Apple Silicon + Intel), packages
a drag-to-Applications .dmg and .zip, and writes SHA256SUMS.txt.

Options:
  --out DIR          Output directory (default: dist/)
  --version X.Y.Z    Assert the bundle version matches X.Y.Z (leading v allowed)
  --update-cask      Update Casks/submarine.rb with the release version and .zip SHA-256
  --cask-out PATH    Write the rendered Homebrew cask to PATH (implies --update-cask)
  --fast             Build for this Mac's architecture only (for tests; skips universal check)
  --skip-tests       Skip running tests/smoke.py and tests/bridge.py
  -h, --help         Show this help
USAGE
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --out)
            if [[ $# -lt 2 ]]; then printf 'Missing value for --out\n' >&2; exit 1; fi
            out_dir="$2"
            shift 2
            ;;
        --version)
            if [[ $# -lt 2 ]]; then printf 'Missing value for --version\n' >&2; exit 1; fi
            requested_version="$2"
            shift 2
            ;;
        --update-cask)
            update_cask=true
            shift
            ;;
        --cask-out)
            if [[ $# -lt 2 ]]; then printf 'Missing value for --cask-out\n' >&2; exit 1; fi
            cask_out="$2"
            update_cask=true
            shift 2
            ;;
        --fast)
            fast=true
            shift
            ;;
        --skip-tests)
            skip_tests=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            printf 'Unknown option: %s\n' "$1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

if [[ "$out_dir" != /* ]]; then
    out_dir="$caller_pwd/$out_dir"
fi
if [[ "$cask_out" != /* ]]; then
    cask_out="$caller_pwd/$cask_out"
fi

bundle_version="$(sed -n 's/.*CFBundleShortVersionString.*<string>\([^<]*\)<\/string>.*/\1/p' "$script_dir/build.sh" | head -n 1)"
if [[ -z "$bundle_version" ]]; then
    printf 'Could not read CFBundleShortVersionString from macos/build.sh\n' >&2
    exit 1
fi

version="$bundle_version"
if [[ -n "$requested_version" ]]; then
    requested_version="${requested_version#v}"
    if [[ "$requested_version" != "$bundle_version" ]]; then
        printf 'Requested version %s does not match macos/build.sh (%s)\n' "$requested_version" "$bundle_version" >&2
        exit 1
    fi
fi

if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([+-][0-9A-Za-z.-]+)?$ ]]; then
    printf 'Invalid release version: %s\n' "$version" >&2
    exit 1
fi

mkdir -p "$out_dir"
out_dir="$(cd "$out_dir" && pwd -P)"

tag="v${version}"
app_path="$out_dir/Submarine.app"
exe_path="$app_path/Contents/MacOS/submarine"
dmg_name="Submarine-${tag}-macos-universal.dmg"
zip_name="Submarine-${tag}-macos-universal.zip"
dmg_path="$out_dir/$dmg_name"
zip_path="$out_dir/$zip_name"
sums_path="$out_dir/SHA256SUMS.txt"

if [[ "$fast" == true ]]; then
    printf 'Building native Submarine.app (%s, fast mode)...\n' "$tag"
    bash "$script_dir/build.sh" "$app_path"
else
    printf 'Building universal Submarine.app (%s)...\n' "$tag"
    bash "$script_dir/build.sh" --universal "$app_path"
    archs="$(lipo -archs "$exe_path")"
    if [[ " $archs " != *" arm64 "* || " $archs " != *" x86_64 "* ]]; then
        printf 'Expected arm64 and x86_64 slices in %s, got: %s\n' "$exe_path" "$archs" >&2
        exit 1
    fi
fi

codesign --verify --strict "$app_path"

if [[ "$skip_tests" == false ]]; then
    printf 'Running smoke and bridge tests against release binary...\n'
    python3 "$repo_root/tests/smoke.py" "$exe_path"
    python3 "$repo_root/tests/bridge.py" "$exe_path"
fi

printf 'Packaging %s...\n' "$zip_name"
rm -f "$zip_path"
ditto -c -k --sequesterRsrc --keepParent "$app_path" "$zip_path"

printf 'Packaging %s...\n' "$dmg_name"
bash "$script_dir/install.sh" --dmg "$dmg_path" --app "$app_path"

printf 'Writing SHA256SUMS.txt...\n'
(cd "$out_dir" && shasum -a 256 "$dmg_name" "$zip_name" > "$sums_path")

if [[ "$update_cask" == true ]]; then
    zip_sha="$(awk -v file="$zip_name" '$2 == file || $2 == "*" file { print $1; exit }' "$sums_path")"
    if [[ -z "$zip_sha" ]]; then
        printf 'Could not find SHA-256 for %s in %s\n' "$zip_name" "$sums_path" >&2
        exit 1
    fi
    CASK_OUT="$cask_out" CASK_VERSION="$version" CASK_SHA="$zip_sha" CASK_REPO="$repo" python3 - <<'PY'
import os
from pathlib import Path

out = Path(os.environ["CASK_OUT"])
version = os.environ["CASK_VERSION"]
sha = os.environ["CASK_SHA"]
repo = os.environ["CASK_REPO"]

out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(
    'cask "submarine" do\n'
    f'  version "{version}"\n'
    f'  sha256 "{sha}"\n'
    "\n"
    f'  url "https://github.com/{repo}/releases/download/v#{{version}}/Submarine-v#{{version}}-macos-universal.zip"\n'
    '  name "Submarine"\n'
    '  desc "Menu-bar to-do list and idea keeper shaped like a small sea"\n'
    f'  homepage "https://github.com/{repo}"\n'
    "\n"
    '  depends_on macos: ">= :sonoma"\n'
    "\n"
    '  app "Submarine.app"\n'
    "\n"
    '  uninstall quit: "local.submarine"\n'
    "\n"
    "  zap trash: [\n"
    '    "~/Library/Application Support/Submarine",\n'
    '    "~/Library/Preferences/local.submarine.plist",\n'
    "  ]\n"
    "\n"
    "  caveats <<~EOS\n"
    "    Submarine is open-source and ad-hoc signed rather than notarized with Apple.\n"
    "    If macOS blocks the app, dismiss the alert and go to\n"
    "    System Settings → Privacy & Security → Open Anyway, then confirm Open.\n"
    "  EOS\n"
    "end\n",
    encoding="utf-8",
)
PY
    printf 'Updated Homebrew cask: %s\n' "$cask_out"
fi

printf '\nRelease artifacts ready in %s:\n' "$out_dir"
cat "$sums_path"
