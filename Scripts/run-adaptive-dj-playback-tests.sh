#!/bin/zsh
set -euo pipefail
project_dir="${0:A:h:h}"
build_dir="$project_dir/.build/adaptive-dj-playback-tests"
mkdir -p "$build_dir/ModuleCache"
cd "$project_dir"
swift build --target LemmingsAppCore --disable-sandbox --disable-automatic-resolution
products="$(swift build --show-bin-path --disable-sandbox --disable-automatic-resolution)"

# Keep the checks in the same file as the private audio graph.
cat Sources/LemmingsAudio/*.swift Tests/AdaptiveDJPlaybackTests/main.swift > "$build_dir/main.swift"
swiftc -swift-version 6 -warnings-as-errors -target "$(uname -m)-apple-macos12.3" \
  -module-cache-path "$build_dir/ModuleCache" -I "$products" -I "$products/Modules" \
  "$products/NxlvKit.o" "$products/LemmingsAppCore.o" \
  -framework AppKit -framework AVFoundation \
  -o "$build_dir/AdaptiveDJPlaybackTests" \
  "$build_dir/main.swift"
LEMMINGS_TEST_AUDIO=muted python3 "$project_dir/Tools/UITestRunner/run.py" \
  "$build_dir/AdaptiveDJPlaybackTests" "${1:-$project_dir/.build/local/Ultimate Lemmings.app/Contents/Resources/Music}"
