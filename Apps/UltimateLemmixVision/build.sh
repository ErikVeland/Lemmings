#!/bin/bash
set -euo pipefail
project="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$project/../.." && pwd)"
assets="${LEMMIX_VISION_ASSETS:-$root/.build/approved-alternative-resources}"
exec xcodebuild -project "$project/UltimateLemmixVision.xcodeproj" -scheme UltimateLemmixVision \
    -xcconfig "$root/Apps/UltimateLemmixSupport/Store.xcconfig" LEMMIX_VISION_ASSETS="$assets" "$@"
