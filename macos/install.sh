#!/bin/bash
set -euo pipefail
caller_pwd="$PWD"
script_dir="$(cd "$(dirname "$0")" && pwd -P)"
repo_root="$(cd "$script_dir/.." && pwd -P)"
cd "$script_dir"

bundle_id="local.submarine"
mode="install"
target_dir="$HOME/Applications"
custom_target=false
dmg_output=""
dmg_app=""
open_after=true

usage() {
    cat <<'USAGE'
Usage: bash macos/install.sh [options]

Options:
  --applications      Install or uninstall in /Applications instead of ~/Applications
  --to DIR            Install or uninstall in DIR (used by the tests)
  --no-open           Install without launching the tool afterwards
  --dmg [path.dmg]    Build a universal (Apple Silicon + Intel) drag-to-Applications DMG
  --app path.app      Package an existing Submarine.app into the DMG instead of rebuilding
  --uninstall         Quit and remove the installed Submarine.app
  -h, --help          Show this help
USAGE
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --applications)
            target_dir="/Applications"
            shift
            ;;
        --to)
            if [[ $# -lt 2 ]]; then
                printf 'Missing value for --to\n' >&2
                exit 1
            fi
            target_dir="$2"
            custom_target=true
            shift 2
            ;;
        --no-open)
            open_after=false
            shift
            ;;
        --dmg)
            mode="dmg"
            if [[ $# -gt 1 && "$2" != -* ]]; then
                dmg_output="$2"
                shift
            fi
            shift
            ;;
        --app)
            if [[ $# -lt 2 ]]; then
                printf 'Missing value for --app\n' >&2
                exit 1
            fi
            dmg_app="$2"
            shift 2
            ;;
        --uninstall)
            mode="uninstall"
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

if [[ -n "$dmg_app" && "$mode" != "dmg" ]]; then
    printf '--app can only be used with --dmg\n' >&2
    exit 1
fi

# The menu bar app only. `submarine --mcp` processes share the binary but belong to Claude, Codex and
# Claude Code; quitting them would silently disconnect those apps, and their launcher picks up the new
# binary on the next connection anyway. When `--to DIR` targets a custom folder (e.g. tests), only quit
# processes launched from that bundle so a live install elsewhere is left alone.
app_pids() {
    local only_exe="${1:-}"
    { pgrep -x submarine 2>/dev/null || true; } | while read -r pid; do
        local args
        args="$(ps -o args= -p "$pid" 2>/dev/null || true)"
        case "$args" in
            ""|*" --"*) continue ;;           # gone already, or a command-line or MCP process, not the app
        esac
        if [[ -n "$only_exe" && "$args" != "$only_exe"* ]]; then
            continue
        fi
        echo "$pid"
    done
}

quit_running() {
    local only_exe="${1:-}"
    pids=$(app_pids "$only_exe")
    [ -n "$pids" ] || return 0
    kill -TERM $pids 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        [ -n "$(app_pids "$only_exe")" ] || break
        sleep 0.2
    done
}

case "$mode" in
    install)
        if [[ "$target_dir" != /* ]]; then
            target_dir="$caller_pwd/$target_dir"
        fi
        mkdir -p "$target_dir"
        target_dir="$(cd "$target_dir" && pwd -P)"
        bundle="$target_dir/Submarine.app"
        if [[ "$custom_target" == true ]]; then
            quit_running "$bundle/Contents/MacOS/submarine"
        else
            quit_running
        fi
        bash build.sh "$bundle"
        if [[ "$open_after" == true ]]; then
            open "$bundle"
            printf 'Opened %s\n' "$bundle"
        fi
        ;;
    uninstall)
        if [[ "$target_dir" != /* ]]; then
            target_dir="$caller_pwd/$target_dir"
        fi
        if [[ -d "$target_dir" ]]; then
            target_dir="$(cd "$target_dir" && pwd -P)"
        fi
        bundle="$target_dir/Submarine.app"
        if [[ -L "$bundle" ]]; then
            printf 'Refusing to remove a symbolic link: %s\n' "$bundle" >&2
            exit 1
        fi
        if [[ ! -e "$bundle" ]]; then
            printf 'No installation found at %s\n' "$bundle"
            exit 0
        fi
        existing_id="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$bundle/Contents/Info.plist" 2>/dev/null || true)"
        if [[ "$existing_id" != "$bundle_id" ]]; then
            printf 'Refusing to remove a different app: %s\n' "$bundle" >&2
            exit 1
        fi
        if [[ "$custom_target" == true ]]; then
            quit_running "$bundle/Contents/MacOS/submarine"
        else
            quit_running
        fi
        rm -rf "$bundle"
        printf 'Removed %s\n' "$bundle"
        printf 'Your sea is kept at ~/Library/Application Support/Submarine/sea.json\n'
        printf 'To also clear saved preferences, run: defaults delete %s\n' "$bundle_id"
        ;;
    dmg)
        # The drag-to-Applications installer: the app, an Applications shortcut, and a background with an arrow and
        # a plain note about macOS's first-open check. Laid out by dmgbuild (no Finder scripting, so no permission
        # prompts), installed once into a local virtual environment and pinned.
        stage_dir="$(mktemp -d "${TMPDIR:-/tmp}/Submarine-dmg.XXXXXX")"
        trap 'rm -rf "$stage_dir"' EXIT

        if [[ -n "$dmg_app" ]]; then
            if [[ "$dmg_app" != /* ]]; then
                dmg_app="$caller_pwd/$dmg_app"
            fi
            if [[ -L "$dmg_app" || ! -d "$dmg_app" ]]; then
                printf 'Not a valid app bundle: %s\n' "$dmg_app" >&2
                exit 1
            fi
            app_id="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$dmg_app/Contents/Info.plist" 2>/dev/null || true)"
            if [[ "$app_id" != "$bundle_id" ]]; then
                printf 'Refusing to package a different app: %s\n' "$dmg_app" >&2
                exit 1
            fi
            ditto "$dmg_app" "$stage_dir/Submarine.app"
            version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$stage_dir/Submarine.app/Contents/Info.plist" 2>/dev/null || true)"
            if [[ -z "$version" ]]; then
                printf 'Missing CFBundleShortVersionString in %s\n' "$dmg_app" >&2
                exit 1
            fi
        else
            source "$script_dir/version.env"
            version="${SUBMARINE_VERSION:-1.0.0}"
            if [[ -n "${DMG_FAST:-}" ]]; then
                bash build.sh "$stage_dir/Submarine.app"   # tests: this Mac's architecture only
            else
                bash build.sh --universal "$stage_dir/Submarine.app"
            fi
        fi
        if [[ -z "$dmg_output" ]]; then
            dmg_output="$repo_root/.build/Submarine-${version}.dmg"
        elif [[ "$dmg_output" != /* ]]; then
            dmg_output="$caller_pwd/$dmg_output"
        fi
        mkdir -p "$(dirname "$dmg_output")"
        dmg_path="$(cd "$(dirname "$dmg_output")" && pwd -P)/$(basename "$dmg_output")"
        xcrun swift package/dmg-background.swift "$stage_dir/background.png" "$stage_dir/background@2x.png"
        tiffutil -cathidpicheck "$stage_dir/background.png" "$stage_dir/background@2x.png" -out "$stage_dir/background.tiff" >/dev/null

        venv="$repo_root/.build/dmg-venv"
        if [[ ! -x "$venv/bin/dmgbuild" ]]; then
            python3 -m venv "$venv"
            "$venv/bin/python" -m pip install --quiet "dmgbuild==1.6.7"
        fi
        rm -f "$dmg_path"
        "$venv/bin/dmgbuild" -s package/dmg-settings.py \
            -D app="$stage_dir/Submarine.app" \
            -D background="$stage_dir/background.tiff" \
            -D icon="$stage_dir/Submarine.app/Contents/Resources/AppIcon.icns" \
            "Submarine $version" "$dmg_path" >/dev/null
        printf 'Created %s\n' "$dmg_path"
        ;;
esac
