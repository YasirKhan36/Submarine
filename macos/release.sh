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
distribution=false
test_distribution=false
bootstrap=false
requested_build=""
previous_build=""
test_feed=""
test_key=""
test_previous_feed=""
notes=""
explicit_out=false
explicit_cask_out=false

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
  --build-number N   Assert CFBundleVersion is N
  --previous-build N Additional known published build floor
  --distribution    Build the signed production feed and universal candidate
  --bootstrap       Explicit first signed feed (production only while v1.0.0 is latest)
  --notes PATH      Plain-text release notes to embed in the signed feed
  --test-distribution --test-feed URL --test-key PATH
                    Stage isolated signed artifacts with a disposable seed file
  --test-previous-feed PATH
                    Check the build against a signed isolated baseline feed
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
            explicit_out=true
            shift 2
            ;;
        --version)
            if [[ $# -lt 2 ]]; then printf 'Missing value for --version\n' >&2; exit 1; fi
            requested_version="$2"
            shift 2
            ;;
        --distribution)
            distribution=true
            shift
            ;;
        --test-distribution)
            distribution=true
            test_distribution=true
            shift
            ;;
        --bootstrap)
            bootstrap=true
            shift
            ;;
        --build-number|--previous-build|--test-feed|--test-key|--test-previous-feed|--notes)
            if [[ $# -lt 2 ]]; then printf 'Missing value for %s\n' "$1" >&2; exit 1; fi
            case "$1" in
                --build-number) requested_build="$2" ;;
                --previous-build) previous_build="$2" ;;
                --test-feed) test_feed="$2" ;;
                --test-key) test_key="$2" ;;
                --test-previous-feed) test_previous_feed="$2" ;;
                --notes) notes="$2" ;;
            esac
            shift 2
            ;;
        --update-cask)
            update_cask=true
            shift
            ;;
        --cask-out)
            if [[ $# -lt 2 ]]; then printf 'Missing value for --cask-out\n' >&2; exit 1; fi
            cask_out="$2"
            explicit_cask_out=true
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

source "$script_dir/version.env"
bundle_version="$SUBMARINE_VERSION"

version="$bundle_version"
if [[ -n "$requested_version" ]]; then
    requested_version="${requested_version#v}"
    if [[ "$requested_version" != "$bundle_version" ]]; then
        printf 'Requested version %s does not match macos/version.env (%s)\n' "$requested_version" "$bundle_version" >&2
        exit 1
    fi
fi

if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([+-][0-9A-Za-z.-]+)?$ ]]; then
    printf 'Invalid release version: %s\n' "$version" >&2
    exit 1
fi

if [[ -n "$requested_build" && ! "$requested_build" =~ ^[1-9][0-9]*$ ]]; then
    printf 'Build number must be a positive integer.\n' >&2
    exit 1
fi
if [[ -n "$previous_build" && ! "$previous_build" =~ ^[1-9][0-9]*$ ]]; then
    printf 'Previous build must be a positive integer.\n' >&2; exit 1
fi
if [[ "$test_distribution" == true ]]; then
    if [[ "$explicit_out" == false || -z "$test_feed" || ! -f "$test_key" ||
          ( "$bootstrap" == false && -z "$test_previous_feed" ) ||
          ( "$bootstrap" == true && -n "$test_previous_feed" ) ||
          ( "$update_cask" == true && "$explicit_cask_out" == false ) ]]; then
        printf 'Use an explicit test output path, HTTPS feed, disposable key, and exactly one test baseline.\n' >&2
        exit 1
    fi
elif [[ -n "$test_key" || -n "$test_feed" || -n "$test_previous_feed" ]]; then
    printf 'Test feed parameters require --test-distribution.\n' >&2
    exit 1
fi

if [[ "$distribution" == true ]]; then
    if [[ -n "$requested_build" && "$requested_build" != "$SUBMARINE_BUILD" ]]; then
        printf 'Requested build %s does not match macos/version.env (%s).\n' "$requested_build" "$SUBMARINE_BUILD" >&2; exit 1
    fi
    if [[ "$fast" == true || -z "$requested_version" || -z "$requested_build" || -z "${SUBMARINE_SPARKLE_PUBLIC_KEY:-}" ]]; then
        printf 'Signed candidates require a universal build, --version, --build-number and SUBMARINE_SPARKLE_PUBLIC_KEY.\n' >&2
        exit 1
    fi
    if [[ "$test_distribution" == false ]]; then
        python3 "$script_dir/package/build-floor.py" "$repo_root" "$requested_build" ${previous_build:+"$previous_build"}
    fi
    export SUBMARINE_UPDATE_FEED_URL="https://github.com/$repo/releases/latest/download/appcast.xml"
    if [[ "$test_distribution" == true ]]; then export SUBMARINE_UPDATE_FEED_URL="$test_feed"; fi
    sparkle_dir="$(bash "$script_dir/package/fetch-sparkle.sh")"
    appcast=(python3 "$script_dir/package/appcast.py" --sparkle-dir "$sparkle_dir"
             --account "${SUBMARINE_SPARKLE_KEY_ACCOUNT:-submarine}" --public-key "$SUBMARINE_SPARKLE_PUBLIC_KEY")
    if [[ "$test_distribution" == true ]]; then appcast+=(--test-key "$test_key" --test-feed "$test_feed"); fi
    if [[ "$test_distribution" == false && -n "${SUBMARINE_SPARKLE_KEY_FILE:-}" ]]; then appcast+=(--key-file "$SUBMARINE_SPARKLE_KEY_FILE"); fi
elif [[ "$bootstrap" == true || -n "$notes" ]]; then
    printf '\nBootstrap and signed release notes require a distribution build.\n' >&2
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

build_args=()
if [[ "$fast" == true ]]; then
    printf 'Building native Submarine.app (%s, fast mode)...\n' "$tag"
else
    printf 'Building universal Submarine.app (%s)...\n' "$tag"
    build_args+=(--universal)
fi
if [[ "$distribution" == true ]]; then
    for artifact in "$dmg_path" "$zip_path" "$sums_path" "$out_dir/appcast.xml"; do
        if [[ -e "$artifact" || -L "$artifact" ]]; then
            printf 'Use a fresh release staging directory. Artifact exists: %s\n' "$artifact" >&2
            exit 1
        fi
    done
    build_args+=(--sparkle)
fi
# Bash 3.2 treats an empty array as unset under nounset.
bash "$script_dir/build.sh" ${build_args[@]+"${build_args[@]}"} "$app_path"
if [[ "$fast" == false ]]; then
    archs="$(lipo -archs "$exe_path")"
    if [[ " $archs " != *" arm64 "* || " $archs " != *" x86_64 "* ]]; then
        printf 'Expected arm64 and x86_64 slices in %s, got: %s\n' "$exe_path" "$archs" >&2
        exit 1
    fi
fi

codesign --verify --deep --strict "$app_path"
info="$app_path/Contents/Info.plist"
actual_version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$info")"
actual_build="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$info")"
if [[ "$actual_version" != "$version" || ( -n "$requested_build" && "$actual_build" != "$requested_build" ) ]]; then
    printf 'Bundle reports version %s build %s, expected version %s build %s.\n' \
        "$actual_version" "$actual_build" "$version" "${requested_build:-[any]}" >&2
    exit 1
fi
if [[ "$distribution" == true ]]; then
    baseline=(--build "$requested_build")
    if [[ "$bootstrap" == true ]]; then baseline+=(--bootstrap); fi
    if [[ -n "$test_previous_feed" ]]; then baseline+=(--test-previous-feed "$test_previous_feed"); fi
    "${appcast[@]}" preflight "$info" "${baseline[@]}"
fi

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

checksum_names=("$dmg_name" "$zip_name")
if [[ "$distribution" == true ]]; then
    feed_args=(--build "$requested_build")
    if [[ -n "$notes" ]]; then feed_args+=(--notes "$notes"); fi
    "${appcast[@]}" create "$info" "$zip_path" "$out_dir/appcast.xml" "${feed_args[@]}"
    checksum_names+=(appcast.xml)
fi
hdiutil verify "$dmg_path" >/dev/null
printf 'Writing SHA256SUMS.txt...\n'
(cd "$out_dir" && shasum -a 256 "${checksum_names[@]}" > "$sums_path" && shasum -a 256 -c "$sums_path")

if [[ "$update_cask" == true ]]; then
    zip_sha="$(awk -v file="$zip_name" '$2 == file || $2 == "*" file { print $1; exit }' "$sums_path")"
    if [[ -z "$zip_sha" ]]; then
        printf 'Could not find SHA-256 for %s in %s\n' "$zip_name" "$sums_path" >&2
        exit 1
    fi
    CASK_OUT="$cask_out" CASK_VERSION="$version" CASK_SHA="$zip_sha" CASK_REPO="$repo" CASK_DISTRIBUTION="$distribution" python3 - <<'PY'
import os
from pathlib import Path

out = Path(os.environ["CASK_OUT"])
version = os.environ["CASK_VERSION"]
sha = os.environ["CASK_SHA"]
repo = os.environ["CASK_REPO"]
updates = '  auto_updates true\n' if os.environ["CASK_DISTRIBUTION"] == "true" else ""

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
    f'{updates}'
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
