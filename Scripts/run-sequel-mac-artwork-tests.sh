#!/bin/zsh
set -euo pipefail
project_dir="${0:A:h:h}"
build_dir="$project_dir/.build/sequel-mac-artwork"
module_cache="$build_dir/ModuleCache"
sparkle_framework="$(SPARKLE_FRAMEWORK_PATH="${SPARKLE_FRAMEWORK_PATH:-}" \
  LEMMINGS_BUILD_ROOT="$build_dir/dependencies" \
  zsh "$project_dir/Scripts/ensure-sparkle.sh")"
sparkle_framework_dir="${sparkle_framework:h}"
mkdir -p "$build_dir/modules" "$build_dir/app-test" "$module_cache"
ln -sfn "$project_dir/Sources/NxlvKit/Resources/Localization.bundle" "$build_dir/app-test/Localization.bundle"
cd "$project_dir"
sparkle_framework="$(zsh "$project_dir/Scripts/ensure-sparkle.sh")"
sparkle_framework_dir="${sparkle_framework:h}"
swiftc -O -swift-version 6 -warnings-as-errors -target "$(uname -m)-apple-macos12.3" \
  -module-cache-path "$module_cache" \
  -parse-as-library -emit-module -emit-library -module-name NxlvKit \
  -emit-module-path "$build_dir/modules/NxlvKit.swiftmodule" \
  -Xlinker -install_name -Xlinker @rpath/libNxlvKit.dylib \
  -o "$build_dir/libNxlvKit.dylib" Sources/NxlvKit/*.swift
zsh "$project_dir/Scripts/build-shared-modules.sh" "$build_dir/modules" "$build_dir" "$(uname -m)-apple-macos12.3" -O \
  -module-cache-path "$module_cache"
swiftc -O -swift-version 6 -warnings-as-errors -target "$(uname -m)-apple-macos12.3" \
  -module-cache-path "$module_cache" \
  -I "$build_dir/modules" -L "$build_dir" -lNxlvKit \
  -Xlinker -rpath -Xlinker "$build_dir" -o "$build_dir/tests" Tests/SequelMacArtworkTests/main.swift
"$build_dir/tests" "$@"
cat Sources/LemmingsLocal/Lemmings2PlayWindow.swift Sources/LemmingsLocal/Lemmings3PlayWindow.swift \
  Sources/LemmingsLocal/SettingsWindow.swift \
  Tests/SequelMacArtworkAppTests/checks.swift > "$build_dir/app-test/main.swift"
app_sources=(Sources/LemmingsLocal/*.swift)
app_sources=("${(@)app_sources:#*/main.swift}")
app_sources=("${(@)app_sources:#*/Lemmings2PlayWindow.swift}")
app_sources=("${(@)app_sources:#*/Lemmings3PlayWindow.swift}")
app_sources=("${(@)app_sources:#*/SettingsWindow.swift}")
swiftc -O -swift-version 6 -target "$(uname -m)-apple-macos12.3" \
  -module-cache-path "$module_cache" \
  -I "$build_dir/modules" -L "$build_dir" -lNxlvKit -lLemmingsMobileCore -lLemmingsGameArt -lLemmingsAudio -lLemmingsAppCore \
  -Xlinker -rpath -Xlinker "$build_dir" -framework AppKit -framework AVFoundation -framework Metal -framework QuartzCore \
  -F "$sparkle_framework_dir" -framework Sparkle \
  -Xlinker -rpath -Xlinker "$sparkle_framework_dir" \
  -o "$build_dir/app-test/Views" "$build_dir/app-test/main.swift" "${app_sources[@]}"
if [[ "${SEQUEL_COMPILE_ONLY:-0}" == 1 ]]; then
  print "PASS sequel app test compilation only. The app and input flows were not run."
  exit 0
fi
test_app="${LEMMINGS_TEST_APP:-$project_dir/.build/local/Ultimate Lemmings.app}"
[[ -f "$test_app/Contents/Resources/MacArtwork/lemmings/manifest.json" ]] || {
  print -u2 "FAILED: The sequel app test needs the bundled Classic Mac artwork manifest. Build the local app first."
  exit 1
}
python3 "$project_dir/Tools/UITestRunner/run.py" "$build_dir/app-test/Views"
