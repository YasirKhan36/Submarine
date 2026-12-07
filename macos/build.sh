#!/bin/bash
set -euo pipefail
caller_pwd="$PWD"
script_dir="$(cd "$(dirname "$0")" && pwd -P)"

source "$script_dir/version.env"

universal=false
sparkle=false
while [[ "${1:-}" == --* ]]; do
    case "$1" in
        --universal) universal=true ;;
        --sparkle) sparkle=true ;;
        *) printf 'Unknown build option: %s\n' "$1" >&2; exit 1 ;;
    esac
    shift
done
if [[ $# -gt 1 ]]; then printf 'Specify one .app path.\n' >&2; exit 1; fi
bundle="${1:-$HOME/Applications/Submarine.app}"
if [[ "$bundle" != /* ]]; then
    bundle="$caller_pwd/$bundle"
fi
cd "$script_dir"
bundle_id="local.submarine"
if [[ "$bundle" != *.app ]]; then
    printf 'Choose an installation path ending in .app.\n' >&2
    exit 1
fi

parent="$(dirname "$bundle")"
mkdir -p "$parent"
parent="$(cd "$parent" && pwd -P)"
bundle="$parent/$(basename "$bundle")"

if [[ -L "$bundle" ]]; then
    printf 'Refusing to replace a symbolic link: %s\n' "$bundle" >&2
    exit 1
fi
if [[ -e "$bundle" ]]; then
    existing_id="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$bundle/Contents/Info.plist" 2>/dev/null || true)"
    if [[ "$existing_id" != "$bundle_id" ]]; then
        printf 'Refusing to replace a different app: %s\n' "$bundle" >&2
        exit 1
    fi
fi

stage_dir="$(mktemp -d "$parent/.Submarine.XXXXXX")"
staged="$stage_dir/Submarine.app"
backup="$stage_dir/Previous.app"

cleanup() {
    if [[ -e "$backup" && ! -e "$bundle" ]]; then
        if ! mv "$backup" "$bundle"; then
            printf 'The previous app is still at %s\n' "$backup" >&2
            return
        fi
    fi
    rm -rf "$stage_dir"
}
trap cleanup EXIT

mkdir -p "$staged/Contents/MacOS" "$staged/Contents/Resources"
cat > "$staged/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>$bundle_id</string>
    <key>CFBundleExecutable</key><string>submarine</string>
    <key>CFBundleName</key><string>Submarine</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>$SUBMARINE_BUILD</string>
    <key>CFBundleShortVersionString</key><string>$SUBMARINE_VERSION</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSCalendarsFullAccessUsageDescription</key><string>Submarine puts tasks with deadlines in the calendar you choose, with an alert when they surface.</string>
</dict>
</plist>
PLIST

sdk="$(xcrun --show-sdk-path)"
sources=(SubmarineCore.swift BuoyStacks.swift Descriptions.swift Deadlines.swift SubmarineBridge.swift SubmarineServices.swift SubmarineSoundEffects.swift SeaArt.swift BuoyLayout.swift StackRig.swift DepthRuler.swift SeaNodes.swift FloaterOutings.swift SeaScene.swift SubmarineViews.swift SubmarineOnboarding.swift SubmarineUpdates.swift SubmarineApp.swift)
compiler=(xcrun swiftc -parse-as-library -swift-version 5 -O -sdk "$sdk")

if [[ "$sparkle" == true ]]; then
    distribution="$(bash package/fetch-sparkle.sh)"
    mkdir -p "$staged/Contents/Frameworks"
    framework="$staged/Contents/Frameworks/Sparkle.framework"
    ditto "$distribution/Sparkle.framework" "$framework"
    compiler+=(-D SUBMARINE_SPARKLE -F "$distribution" -framework Sparkle -Xlinker -rpath -Xlinker @loader_path/../Frameworks)
    cp "$distribution/LICENSE" "$staged/Contents/Resources/Sparkle-License.txt"

    feed="${SUBMARINE_UPDATE_FEED_URL:-}"
    public_key="${SUBMARINE_SPARKLE_PUBLIC_KEY:-}"
    if [[ -n "$feed" || -n "$public_key" ]]; then
        python3 - "$feed" "$public_key" <<'PY_CONFIG'
from base64 import b64decode, b64encode
from binascii import Error
from urllib.parse import urlsplit
import sys

feed, key = sys.argv[1:]
url = urlsplit(feed)
try:
    decoded = b64decode(key, validate=True)
    valid_key = len(decoded) == 32 and b64encode(decoded).decode() == key
except Error:
    valid_key = False
if url.scheme != "https" or not url.hostname or url.username or url.password or url.fragment or not valid_key:
    sys.exit("Set SUBMARINE_UPDATE_FEED_URL to an HTTPS feed and SUBMARINE_SPARKLE_PUBLIC_KEY to its EdDSA public key.")
PY_CONFIG
        info="$staged/Contents/Info.plist"
        plutil -insert SUFeedURL -string "$feed" "$info"
        plutil -insert SUPublicEDKey -string "$public_key" "$info"
        plutil -insert SUEnableAutomaticChecks -bool YES "$info"
        plutil -insert SUAutomaticallyUpdate -bool YES "$info"
        plutil -insert SUAllowsAutomaticUpdates -bool YES "$info"
        plutil -insert SUEnableSystemProfiling -bool NO "$info"
        plutil -insert SUVerifyUpdateBeforeExtraction -bool YES "$info"
        plutil -insert SURequireSignedFeed -bool YES "$info"
        plutil -insert SUSignedFeedFailureExpirationInterval -integer 0 "$info"
    fi
fi

if [[ "$universal" == true ]]; then
    "${compiler[@]}" -target arm64-apple-macosx14.0 "${sources[@]}" -o "$stage_dir/Submarine-arm64"
    "${compiler[@]}" -target x86_64-apple-macosx14.0 "${sources[@]}" -o "$stage_dir/Submarine-x86_64"
    xcrun lipo -create \
        "$stage_dir/Submarine-arm64" \
        "$stage_dir/Submarine-x86_64" \
        -output "$staged/Contents/MacOS/submarine"
else
    "${compiler[@]}" -target "$(uname -m)-apple-macosx14.0" "${sources[@]}" -o "$staged/Contents/MacOS/submarine"
fi

cp -R Sounds "$staged/Contents/Resources/"

if [[ -f scripts/generate-icon.swift ]]; then
    xcrun swift scripts/generate-icon.swift "$stage_dir/AppIcon.iconset"
    iconutil -c icns "$stage_dir/AppIcon.iconset" -o "$staged/Contents/Resources/AppIcon.icns"
fi

if [[ "$sparkle" == true ]]; then
    runtime="$framework/Versions/B"
    for nested in "$runtime/Autoupdate" "$runtime/Updater.app" "$runtime/"XPCServices/*.xpc; do
        if [[ -e "$nested" ]]; then codesign --force --sign - "$nested"; fi
    done
    codesign --force --sign - "$framework"
fi
codesign --force --sign - "$staged"
codesign --verify --deep --strict "$staged"
if [[ -e "$bundle" ]]; then mv "$bundle" "$backup"; fi
mv "$staged" "$bundle"
printf 'Installed %s\n' "$bundle"
