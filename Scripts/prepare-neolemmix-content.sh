#!/bin/zsh
# Prepare the CE development corpus from the same archive as the release builds.
set -euo pipefail
project_dir="${0:A:h:h}"
checkout_args=()
if (( $# )); then checkout_args+=(--checkout "$1"); fi
python3 "$project_dir/Tools/AlternativeAssets/neo_community.py" "$project_dir/Content" --ce-only "${checkout_args[@]}"
print "Prepared 794 CE levels, 70 styles and two additional character sets."
