#!/bin/bash
set -euo pipefail
caller_pwd="$PWD"
script_dir="$(cd "$(dirname "$0")" && pwd -P)"

universal=false
if [[ "${1:-}" == "--universal" ]]; then
    universal=true
    shift
fi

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
    <key>CFBundleVersion</key><string>5</string>
    <key>CFBundleShortVersionString</key><string>1.0.0</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSCalendarsFullAccessUsageDescription</key><string>Submarine puts tasks with deadlines in the calendar you choose, with an alert when they surface.</string>
</dict>
</plist>
PLIST

sdk="$(xcrun --show-sdk-path)"
sources=(SubmarineCore.swift SubmarineBridge.swift SubmarineServices.swift SubmarineSoundEffects.swift SeaArt.swift SeaNodes.swift SeaScene.swift SubmarineViews.swift SubmarineOnboarding.swift SubmarineApp.swift)

if [[ "$universal" == true ]]; then
    xcrun swiftc -parse-as-library -swift-version 5 -O \
        -target "arm64-apple-macosx14.0" -sdk "$sdk" \
        "${sources[@]}" -o "$stage_dir/Submarine-arm64"
    xcrun swiftc -parse-as-library -swift-version 5 -O \
        -target "x86_64-apple-macosx14.0" -sdk "$sdk" \
        "${sources[@]}" -o "$stage_dir/Submarine-x86_64"
    xcrun lipo -create \
        "$stage_dir/Submarine-arm64" \
        "$stage_dir/Submarine-x86_64" \
        -output "$staged/Contents/MacOS/submarine"
else
    xcrun swiftc -parse-as-library -swift-version 5 -O \
        -target "$(uname -m)-apple-macosx14.0" -sdk "$sdk" \
        "${sources[@]}" -o "$staged/Contents/MacOS/submarine"
fi

cp -R Sounds "$staged/Contents/Resources/"

if [[ -f scripts/generate-icon.swift ]]; then
    xcrun swift scripts/generate-icon.swift "$stage_dir/AppIcon.iconset"
    iconutil -c icns "$stage_dir/AppIcon.iconset" -o "$staged/Contents/Resources/AppIcon.icns"
fi

codesign --force --sign - "$staged"
codesign --verify --strict "$staged"
if [[ -e "$bundle" ]]; then mv "$bundle" "$backup"; fi
mv "$staged" "$bundle"
printf 'Installed %s\n' "$bundle"
