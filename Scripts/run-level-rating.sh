#!/bin/zsh
# Builds the Classic level exporter, then scores every level with the
# community annoyance rating. Usage: Scripts/run-level-rating.sh [RESOURCES]
set -euo pipefail
project_dir="${0:A:h:h}"
resources="${1:-$project_dir/Content}"
build_dir="$project_dir/.build/level-rating"
mkdir -p "$build_dir/modules"
if [[ ! -x "$build_dir/ExportClassicLevels" ]]; then
  swiftc -O -swift-version 6 -parse-as-library -emit-module -emit-library \
    -module-name NxlvKit -emit-module-path "$build_dir/modules/NxlvKit.swiftmodule" \
    -Xlinker -install_name -Xlinker @rpath/libNxlvKit.dylib \
    -o "$build_dir/libNxlvKit.dylib" "$project_dir"/Sources/NxlvKit/*.swift
  swiftc -O -swift-version 6 -parse-as-library -I "$build_dir/modules" -L "$build_dir" -lNxlvKit \
    -Xlinker -rpath -Xlinker "$build_dir" \
    "$project_dir/Tools/LevelRating/ExportClassicLevels.swift" \
    -o "$build_dir/ExportClassicLevels"
fi
"$build_dir/ExportClassicLevels" "$resources" "$build_dir/levels.json"
# Official campaigns live in Sources/Ports. NeoLemmix levels are read by the scorer.
"$build_dir/ExportClassicLevels" "$project_dir/Sources" "$build_dir/official.json"
python3 "$project_dir/Tools/LevelRating/rate_levels.py" "$build_dir/levels.json" "$build_dir/official.json"
