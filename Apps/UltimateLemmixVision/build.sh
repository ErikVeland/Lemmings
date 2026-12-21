#!/bin/bash
set -euo pipefail
project="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$project/../.." && pwd)"
assets="${LEMMIX_VISION_ASSETS:-$root/.build/approved-alternative-resources}"
resources="${LEMMIX_VISION_MOBILE_RESOURCES:-}"
# Use the same approved offline runtime as iPhone, iPad and Apple TV.
export ULTIMATE_LEMMIX_FAN_RUNTIME="${ULTIMATE_LEMMIX_FAN_RUNTIME:-$root/.build/FanRuntime.zip}"
if [[ ! -f "$ULTIMATE_LEMMIX_FAN_RUNTIME" ]]; then
    echo "Set ULTIMATE_LEMMIX_FAN_RUNTIME to the approved FanRuntime.zip. See Documentation/SharedPublishing.md." >&2
    exit 1
fi
if [[ -z "$resources" ]]; then
    resources="$(mktemp -d "${TMPDIR:-/tmp}/lemmix-vision-resources.XXXXXXXX")"
    trap 'rm -rf -- "$resources"' EXIT
    python3 "$root/Apps/UltimateLemmixSupport/prepare_resources.py" \
        --store --alternative-resources "$assets" --output "$resources"
fi
xcodebuild -project "$project/UltimateLemmixVision.xcodeproj" -scheme UltimateLemmixVision \
    -xcconfig "$root/Apps/UltimateLemmixSupport/Store.xcconfig" \
    LEMMIX_VISION_MOBILE_RESOURCES="$resources" ULTIMATE_LEMMIX_FAN_RUNTIME="$ULTIMATE_LEMMIX_FAN_RUNTIME" "$@"
