#!/bin/bash
set -euo pipefail

record_motion=false
if [[ $# -gt 0 && "$1" == --video ]]; then
    record_motion=true
    shift
fi
if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo 'Usage: bash Tools/ClayCutCapture/run.sh [--video] OUTPUT_DIRECTORY [MAC_PRODUCTS_DIRECTORY]' >&2
    exit 2
fi
if $record_motion && ! command -v ffmpeg >/dev/null; then
    echo 'Install FFmpeg to export the motion preview.' >&2
    exit 2
fi

capture_directory="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_directory="$(cd -- "$capture_directory/../.." && pwd)"
sources="$repo_directory/Apps/ClayCutVision/Sources"
products="${2:-$repo_directory/.build/debug}"
if [[ ! -d "$products" ]]; then
    echo "Build the Mac package targets before capturing. Expected products in $products." >&2
    exit 2
fi
products="$(cd -- "$products" && pwd -P)"
mkdir -p -- "$1"
output="$(cd -- "$1" && pwd)"

objects=()
targets=(LemmingsDiorama LemmingsMobileCore LemmingsAppCore NxlvKit)
shopt -s nullglob
if [[ -d "$products/Modules" ]]; then
    modules="$products/Modules"
    for target in "${targets[@]}"; do
        target_objects=("$products/$target.build/"*.o)
        if [[ ${#target_objects[@]} -eq 0 ]]; then
            echo "Build the $target Mac target in $products before capturing." >&2
            exit 2
        fi
        objects+=("${target_objects[@]}")
    done
else
    modules="$products"
    for target in "${targets[@]}"; do
        if [[ ! -f "$products/$target.o" ]]; then
            echo "Build the $target Mac target in $products before capturing." >&2
            exit 2
        fi
        objects+=("$products/$target.o")
    done
fi

resources="$products/LemmingsNativePort_NxlvKit.bundle"
if [[ ! -d "$resources" ]]; then
    echo "Build the NxlvKit resource bundle in $products before capturing." >&2
    exit 2
fi

staging="$(mktemp -d "${TMPDIR:-/tmp}/clay-cut-capture.XXXXXX")"
trap 'rm -rf -- "$staging"' EXIT
mkdir "$staging/frames"
ln -s "$resources" "$staging/LemmingsNativePort_NxlvKit.bundle"
for source in "$sources/"*.swift; do
    case "$(basename "$source")" in
        DioramaApp.swift|DioramaDock.swift) continue ;;
    esac
    sed -e 's/^import UIKit$/import AppKit/' -e 's/UIColor/NSColor/g' "$source" > "$staging/$(basename "$source")"
done

xcrun swiftc -target arm64-apple-macosx15.0 -swift-version 6 -I "$modules" \
    -module-name ClayCutCapture "$capture_directory/Capture.swift" "$staging/"*.swift \
    "${objects[@]}" -o "$staging/capture"

arguments=("$staging/frames" "$staging/saves")
if $record_motion; then
    mkdir "$staging/motion"
    arguments+=("$staging/motion")
fi
LEMMINGS_TEST_AUDIO=muted LEMMINGS_TEST_WINDOWS=offscreen \
    LEMMINGS_DIORAMA_ART_DIRECTORY="$sources/Materials" \
    python3 "$repo_directory/Tools/UITestRunner/run.py" "$staging/capture" "${arguments[@]}"
if $record_motion; then
    ffmpeg -hide_banner -loglevel error -framerate 24 -i "$staging/motion/frame-%04d.png" \
        -c:v libx264 -crf 19 -preset fast -pix_fmt yuv420p -movflags +faststart -an "$staging/Clay Cut.mp4"
    cp "$staging/Clay Cut.mp4" "$output"
fi
cp "$staging/frames/"*.png "$output"
