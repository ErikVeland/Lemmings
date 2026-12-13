#!/bin/zsh
set -euo pipefail
project_dir="${0:A:h:h}"
build_dir="$project_dir/.build/music-playback-tests"
mkdir -p "$build_dir/modules"
swiftc -swift-version 6 -warnings-as-errors -target "$(uname -m)-apple-macos12.3" \
  "$project_dir/Sources/NxlvKit/InterfaceLocalisation.swift" \
  -module-cache-path "$build_dir/ModuleCache" -parse-as-library -emit-module -emit-library -module-name NxlvKit \
  -emit-module-path "$build_dir/modules/NxlvKit.swiftmodule" \
  -Xlinker -install_name -Xlinker @rpath/libNxlvKit.dylib -o "$build_dir/libNxlvKit.dylib" \
  "$project_dir/Sources/NxlvKit/MusicPlaybackCatalogue.swift" "$project_dir/Sources/NxlvKit/MusicAlignmentCatalogue.swift" \
  "$project_dir/Sources/NxlvKit/MusicTimingCatalogue.swift" "$project_dir/Sources/NxlvKit/SoundtrackCatalogue.swift" "$project_dir/Sources/NxlvKit/SoundtrackFavourites.swift" \
  "$project_dir/Sources/NxlvKit/VinylMotion.swift"
swiftc -swift-version 6 -warnings-as-errors -target "$(uname -m)-apple-macos12.3" \
  -module-cache-path "$build_dir/ModuleCache" -I "$build_dir/modules" -L "$build_dir" -lNxlvKit \
  -Xlinker -rpath -Xlinker "$build_dir" -o "$build_dir/MusicPlaybackTests" \
  "$project_dir/Tests/MusicPlaybackTests/main.swift"
"$build_dir/MusicPlaybackTests" "$project_dir/Resources/Music/recording-playback.json"
python3 "$project_dir/Tests/MusicPlaybackTests/check-assets.py"
cat "$project_dir/Sources/LemmingsAudio/BufferedAudioSource.swift" \
  "$project_dir/Sources/LemmingsAudio/MusicRewindBuffer.swift" \
  "$project_dir/Sources/LemmingsAudio/MusicFileDeck.swift" \
  "$project_dir/Tests/MusicPlaybackTests/offline.swift" > "$build_dir/offline-main.swift"
# The shared audio files join this single module here.
sed -i '' '/^import LemmingsAudio$/d' ""$build_dir/offline-main.swift""
swiftc -swift-version 6 -warnings-as-errors -target "$(uname -m)-apple-macos12.3" \
  -module-cache-path "$build_dir/ModuleCache" -I "$build_dir/modules" -L "$build_dir" -lNxlvKit \
  -Xlinker -rpath -Xlinker "$build_dir" -framework AVFoundation \
  -o "$build_dir/OfflineMusicPlaybackTests" "$build_dir/offline-main.swift"
LEMMINGS_TEST_AUDIO=muted python3 "$project_dir/Tools/UITestRunner/run.py" "$build_dir/OfflineMusicPlaybackTests"
