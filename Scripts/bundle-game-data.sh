#!/bin/zsh
set -euo pipefail
project_dir="${0:A:h:h}"
music_bundle="${MUSIC_BUNDLE:-full}"
if [[ "$music_bundle" != main && "$music_bundle" != full ]]; then
  echo "MUSIC_BUNDLE must be main or full." >&2
  exit 1
fi
if (( $# != 2 )) || [[ "$2" != all && "$2" != l2 && "$2" != l3 ]]; then
  echo "Usage: bundle-game-data.sh /absolute/App.app/Contents/Resources all|l2|l3" >&2
  exit 1
fi
resources_dir="${1:A}"
if [[ "$resources_dir" != *.app/Contents/Resources ]]; then
  echo "Game data must be copied into an app's Contents/Resources directory." >&2
  exit 1
fi
python3 "$project_dir/Scripts/bundle-about.py" "$resources_dir/About"
python3 "$project_dir/Tools/LoadingIntros/loading_intro_resources.py" --resources "$resources_dir"
for required in LEVELS/LEVEL000.DAT STYLES/CLASSIC.DAT VLEMMS.DAT MASKS.DAT INTERN.DAT FONT.DAT PANEL.DAT ICONS.DAT FRONTEND/GFXIFFS/MENU.IFF FRONTEND/SCREENS/MENU.DAT; do
  if [[ "$2" != l3 && ! -f "$project_dir/Sources/Ports/Lemm2/$required" ]]; then
    echo "Missing L2 source asset: $required" >&2
    exit 1
  fi
done
rsync -a --delete "$project_dir/Sources/NxlvKit/Resources/Localization.bundle" "$resources_dir/"
mkdir -p "$resources_dir/Ports" "$resources_dir/Music"
mkdir -p "$resources_dir/MenuArtwork"
cp "$project_dir/Resources/MenuArtwork/ultimate.png" "$resources_dir/MenuArtwork/ultimate.png"
cp "$project_dir/Resources/MenuArtwork/lemmings-chronicles.pcx" "$resources_dir/MenuArtwork/lemmings-chronicles.pcx"
mkdir -p "$resources_dir/Hints"
cp "$project_dir/Resources/Hints/classic.json" "$resources_dir/Hints/classic.json"
cp "$project_dir/Resources/Hints/solutions.json" "$resources_dir/Hints/solutions.json"
mkdir -p "$resources_dir/Progression"
cp "$project_dir/Resources/Progression/exclusions.json" "$resources_dir/Progression/exclusions.json"
cp "$project_dir/Resources/Progression/learning.json" "$resources_dir/Progression/learning.json"
cp "$project_dir/Resources/Progression/easy-puzzles.json" "$resources_dir/Progression/easy-puzzles.json"
cp "$project_dir/Resources/Progression/journey-breaks.json" "$resources_dir/Progression/journey-breaks.json"
cp "$project_dir/Resources/Progression/solutions.json" "$resources_dir/Progression/solutions.json"
cp "$project_dir/Resources/Progression/forum-daily-v2.json" "$resources_dir/Progression/forum-daily-v2.json"
mkdir -p "$resources_dir/Progression/ForumMixed"
for catalogue in L2-catalogue-v1 Neo-catalogue-v1 Chronicles-app-native-v1 Classic-expansions-v1 Classic-historical-v1; do
  cp "$project_dir/Resources/Progression/ForumMixed/$catalogue.json" "$resources_dir/Progression/ForumMixed/$catalogue.json"
done
# Identical signed, bundle-local opt-in for the native mixed challenge candidate.
forum_marker="$resources_dir/Progression/ForumMixed/candidate-activation-v1.txt"
forum_expanded_marker="$resources_dir/Progression/ForumMixed/candidate-activation-v2.txt"
forum_cutover="${FORUM_MIXED_EXPANSIONS_CUTOVER_UTC_DAY:-}"
if [[ -n "$forum_cutover" ]]; then
  if [[ ! "$forum_cutover" =~ ^[0-9]{5}$ ]] || (( forum_cutover < 20815 || forum_cutover > 21438 )); then
    echo "Invalid daily challenge expansion cutover UTC day." >&2
    exit 1
  fi
  rm -f "$forum_marker"
  printf 'mixed-forum-v2-20261227:%s\n' "$forum_cutover" > "$forum_expanded_marker"
elif [[ "${FORUM_MIXED_CHALLENGES:-0}" == "1" ]]; then
  rm -f "$forum_expanded_marker"
  printf 'mixed-forum-v1-20261227\n' > "$forum_marker"
else
  rm -f "$forum_marker" "$forum_expanded_marker"
fi
cp "$project_dir/Resources/Progression/bundled-playable-exclusions.json" \
  "$resources_dir/Progression/bundled-playable-exclusions.json"
# Event sounds that no original bank supplies, named after the event.
mkdir -p "$resources_dir/Sounds"
rsync -a --exclude=.DS_Store "$project_dir/Resources/Sounds/" "$resources_dir/Sounds/"
# Assets stay in the ignored app bundle. Original executable engines, machine
# settings and development overlays are not needed by the native interpreters.
# Worktrees can link their ignored source assets to the primary checkout.
# Copy the files into the app so the bundle remains self-contained.
copy_options=(-aL --exclude=.DS_Store --exclude='*.[Ee][Xx][Ee]' --exclude='*.[Cc][Oo][Mm]'
  --exclude='*.[Bb][Aa][Tt]' --exclude='*.[Rr][Kk][Oo]' --exclude='*.[Rr][Kk][Bb]'
  --exclude='*.[Ii][Nn][Ii]' --exclude='*.[Ss][Aa][Vv]' --exclude='LEM3CD-2/')
case "$2" in
  all)
    if [[ ! -f "$project_dir/Content/LevelPacks/packs.json" ]]; then
      echo "Missing embedded fan level packs in Content/LevelPacks." >&2
      exit 1
    fi
    mkdir -p "$resources_dir/LevelPacks"
    python3 "$project_dir/Tools/FanLevelCatalog/prune.py" "$project_dir/Content/LevelPacks"
    rsync -a --include='*.zip' --include='*.json' --exclude='*' \
      "$project_dir/Content/LevelPacks/" "$resources_dir/LevelPacks/"
    python3 "$project_dir/Tools/AlternativeAssets/neo_community.py" "$resources_dir"
    python3 "$project_dir/Tools/AlternativeAssets/sequel_packs.py" "$resources_dir"
    rsync "${copy_options[@]}" --delete --delete-excluded \
      "$project_dir/Sources/Ports/" "$resources_dir/Ports/"
    zsh "$project_dir/Scripts/prepare-holiday-data.sh" "$resources_dir"
    # Retain the audited loading music from the preceding preservation release.
    if [[ -n "${LEMMINGS_LOADING_INTRO_SOURCE:-}" ]]; then
      python3 "$project_dir/Tools/Publication/bundle_loading_intros.py" \
        "$project_dir/Documentation/ReleaseReadiness/2.7.1-build113/LoadingIntroModules.json" \
        "$LEMMINGS_LOADING_INTRO_SOURCE" "$resources_dir/LoadingIntros"
    fi
    python3 "$project_dir/Tools/MacArtwork/prepare.py" "$resources_dir/MacArtwork"
    mac_music_tools="$(zsh "$project_dir/Scripts/ensure-mac-music-tools.sh")"
    python3 "$project_dir/Tools/MacMusic/prepare.py" --output "$resources_dir/MacMusic" --tools "$mac_music_tools"
    python3 "$project_dir/Tools/AmigaArtwork/prepare.py" "$resources_dir/AmigaArtwork"
    mkdir -p "$project_dir/.build/asset-packager"
    sdk_path="$(xcrun --sdk macosx --show-sdk-path)"
    swiftc -swift-version 6 -warnings-as-errors -sdk "$sdk_path" \
      -target "$(uname -m)-apple-macosx12.3" \
      "$project_dir/Tools/BundleGameAssets/main.swift" \
      -o "$project_dir/.build/asset-packager/CopyResourceForks"
    "$project_dir/.build/asset-packager/CopyResourceForks" "$project_dir/Sources/Ports" "$resources_dir/Ports"
    ;;
  l2)
    mkdir -p "$resources_dir/Ports/Lemm2" "$resources_dir/Music/lemmings_2_music_mod_tsyu"
    rsync "${copy_options[@]}" "$project_dir/Sources/Ports/Lemm2/" "$resources_dir/Ports/Lemm2/"
    ;;
  l3)
    mkdir -p "$resources_dir/Ports/LEM3CD" "$resources_dir/Music/lemmings_3_music_mod_tsyu"
    rsync "${copy_options[@]}" "$project_dir/Sources/Ports/LEM3CD/" "$resources_dir/Ports/LEM3CD/"
    ;;
esac

music_game=all
[[ "$2" == l2 ]] && music_game=lemmings2
[[ "$2" == l3 ]] && music_game=lemmings3
python3 "$project_dir/Tools/MusicCatalogue/library.py" bundle \
  --output "$resources_dir/Music" --game "$music_game" --scope "$music_bundle"
# Upgrades replace the app bundle, so an update must carry the full soundtrack
# that earlier builds bundled. Ship AAC copies to stay below 2 GiB.
if [[ "$music_bundle" == full ]]; then
  zsh "$project_dir/Scripts/compact-bundled-music.sh" "$resources_dir/Music"
  python3 "$project_dir/Tools/MusicCatalogue/library.py" playback --output "$resources_dir/Music"
fi

# Standalone sequel players share the in-game profile and Trolley artwork.
if [[ "$2" == l2 || "$2" == l3 ]]; then
  python3 "$project_dir/Tools/MacArtwork/prepare.py" "$resources_dir/MacArtwork"
fi

if [[ "$2" == all || "$2" == l2 ]]; then
  python3 "$project_dir/Tools/Lemmings2Reference/prepare-assets.py" \
    "$project_dir/Sources/Ports/Lemm2" "$resources_dir/Ports/Lemm2"
fi

python3 "$project_dir/Tools/TrolleyVerification/catalogue.py" bundle "$resources_dir/Trolley"
zsh "$project_dir/Scripts/bundle-alternative-resources.sh" "$resources_dir"

mkdir -p "$resources_dir/GameCenter"
cp "$project_dir/Resources/GameCenter/leaderboards.json" "$resources_dir/GameCenter/leaderboards.json"
if [[ -n "$(find "$resources_dir/Ports" -type l -print -quit)" ]]; then
  echo "Bundled game data contains a link. Rebuild the app with local source assets." >&2
  exit 1
fi
