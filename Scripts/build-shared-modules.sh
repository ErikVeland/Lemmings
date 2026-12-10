#!/bin/zsh
# Build the shared library modules that the Mac app imports, in dependency order.
# Usage: build-shared-modules.sh MODULE_DIR LIBRARY_DIR TARGET [SWIFTC_FLAGS ...]
# NxlvKit must already be in MODULE_DIR and LIBRARY_DIR. Link the app with
# -lNxlvKit -lLemmingsMobileCore -lLemmingsGameArt -lLemmingsAudio -lLemmingsAppCore.
set -euo pipefail
project_dir="${0:A:h:h}"
module_dir="$1"
library_dir="$2"
target="$3"
shift 3
compatibility=()
[[ "$target" == x86_64-* ]] && compatibility=(-runtime-compatibility-version none)

build_module() {
  local name="$1"
  shift
  local libraries=("$@")
  swiftc -swift-version 6 "${compatibility[@]}" "${extra_flags[@]}" -target "$target" -parse-as-library \
    -emit-module -emit-library -module-name "$name" \
    -I "$module_dir" -L "$library_dir" "${libraries[@]}" \
    -emit-module-path "$module_dir/$name.swiftmodule" \
    -Xlinker -install_name -Xlinker "@rpath/lib$name.dylib" \
    -o "$library_dir/lib$name.dylib" "$project_dir"/Sources/"$name"/**/*.swift
}

extra_flags=("$@")
build_module LemmingsMobileCore -lNxlvKit
build_module LemmingsGameArt -lNxlvKit -lLemmingsMobileCore
build_module LemmingsAudio -lNxlvKit
build_module LemmingsAppCore -lNxlvKit
