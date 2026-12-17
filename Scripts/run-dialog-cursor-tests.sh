#!/bin/zsh
set -euo pipefail
project_dir="${0:A:h:h}"
build_dir="$project_dir/.build/dialog-cursor-tests"
library_dir="${DIALOG_TEST_LIBRARY_DIR:-$build_dir}"
target="$(uname -m)-apple-macos12.3"
mkdir -p "$build_dir/ModuleCache" "$library_dir/modules"
if [[ -z "${DIALOG_TEST_LIBRARY_DIR:-}" ]]; then
  swiftc -swift-version 6 -target "$target" -j 4 \
    -module-cache-path "$build_dir/ModuleCache" -parse-as-library -emit-module -emit-library \
    -module-name NxlvKit -emit-module-path "$library_dir/modules/NxlvKit.swiftmodule" \
    -Xlinker -install_name -Xlinker @rpath/libNxlvKit.dylib \
    -o "$library_dir/libNxlvKit.dylib" "$project_dir"/Sources/NxlvKit/*.swift
  zsh "$project_dir/Scripts/build-shared-modules.sh" "$library_dir/modules" "$library_dir" \
    "$target" -j 4 -module-cache-path "$build_dir/ModuleCache"
fi
swiftc -swift-version 6 -warnings-as-errors -framework AppKit -target "$target" \
  -I "$library_dir/modules" -L "$library_dir" -lNxlvKit -lLemmingsAppCore -lLemmingsGameArt \
  -Xlinker -rpath -Xlinker "$library_dir" \
  -module-cache-path "$build_dir/ModuleCache" \
  -o "$build_dir/tests" \
  "$project_dir/Sources/LemmingsLocal/DialogKeyboardNavigation.swift" \
  "$project_dir/Sources/LemmingsLocal/GameResources.swift" \
  "$project_dir/Sources/LemmingsLocal/GameCursor.swift" \
  "$project_dir/Tests/DialogCursorTests/main.swift"
python3 "$project_dir/Tools/UITestRunner/run.py" "$build_dir/tests"
