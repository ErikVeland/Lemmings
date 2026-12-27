#!/bin/zsh
# Validate release inputs that do not need commercial level data.
set -euo pipefail

project_dir="${0:A:h:h}"
allow_empty=0

while (( $# )); do
  case "$1" in
    --allow-empty-appcast) allow_empty=1 ;;
    --help|-h)
      print "Usage: zsh Scripts/check-release-inputs.sh [--allow-empty-appcast]"
      exit 0
      ;;
    *)
      print -u2 "Unknown option: $1"
      exit 2
      ;;
  esac
  shift
done

args=(--root "$project_dir")
(( allow_empty )) && args+=(--allow-empty-appcast --allow-stale-appcast)
if [[ -n "${FULL_UPDATE_ONLY_RECEIPT:-}" ]]; then
  [[ -n "${FULL_UPDATE_VERIFICATION_SCRATCH:-}" ]] || { print -u2 "FAILED: explicit full-only verification scratch required."; exit 1; }
  source_revision="$(git -C "$project_dir" rev-parse HEAD)"
  previous_feed="$(mktemp "${FULL_UPDATE_VERIFICATION_SCRATCH:A}/.published-appcast.XXXXXX")"
  trap 'rm -f "$previous_feed"' EXIT
  git -C "$project_dir" show "${source_revision}:appcast.xml" > "$previous_feed"
  # Before generating the feed, the committed historical appcast still uses its ordinary checks.
  # After generating exactly one new item, require the explicit missing-base evidence.
  if ! cmp -s "$previous_feed" "$project_dir/appcast.xml"; then
    args+=(--full-only-receipt "$FULL_UPDATE_ONLY_RECEIPT" --previous-feed "$previous_feed" --commit "$source_revision")
  fi
elif [[ -n "${FULL_UPDATE_VERIFICATION_SCRATCH:-}" ]]; then
  print -u2 "FAILED: verification scratch requires explicit full-only receipt."
  exit 1
fi
historical_base="${HISTORICAL_FULL_UPDATE_ONLY_RECEIPT:-}"
historical_package="${HISTORICAL_FULL_UPDATE_PACKAGE_RECEIPT:-}"
if [[ -n "$historical_base" || -n "$historical_package" ]]; then
  [[ -n "$historical_base" && -n "$historical_package" ]] || { print -u2 "FAILED: historical full-only qualification requires both private receipts."; exit 1; }
  # A historical exception is allowed only against the exact committed feed.
  # A newly generated feed must satisfy the strict new-build coverage (or its
  # own explicit new full-only audit); historical receipts cannot authorise it.
  if cmp -s "$project_dir/appcast.xml" <(git -C "$project_dir" show HEAD:appcast.xml); then
    args+=(--historical-full-only-receipt "$historical_base" --historical-full-only-package-receipt "$historical_package")
  fi
fi
python3 "$project_dir/Tools/ReleaseReadiness/automatic_updates.py" "${args[@]}"
zsh "$project_dir/Scripts/check-release-history.sh"
git -C "$project_dir" diff --check
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$project_dir/Resources/Info.plist")"
# The What's New page is written by hand for each release.
notes_version="$(sed -n 's/.*static let notesVersion = "\([^"]*\)".*/\1/p' \
  "$project_dir/Sources/LemmingsLocal/ReleaseWelcome.swift")"
[[ "$notes_version" == "$version" ]] || {
  print -u2 "FAILED: What's New describes $notes_version, but Info.plist is $version. Update ReleaseWelcome.swift."
  exit 1
}
print "PASS data-independent $version release checks"
