#!/bin/zsh
# Publish a signed Sparkle update and its appcast to GitHub.
set -euo pipefail

project_dir="${0:A:h:h}"
check_only=0
if [[ "${1:-}" == --check ]]; then
  check_only=1
  shift
fi
update_zip="${1:?Usage: publish-github-release.sh [--check] UPDATE_ZIP}"
appcast_path="${APPCAST_PATH:-$project_dir/appcast.xml}"
release_notes="${RELEASE_NOTES_PATH:?Set RELEASE_NOTES_PATH to the release notes file.}"
release_tag="${RELEASE_TAG:?Set RELEASE_TAG to the GitHub release tag.}"
repository="${GITHUB_REPOSITORY:-ErikVeland/Lemmings}"
version="${RELEASE_VERSION:?Set RELEASE_VERSION to the application version.}"
source_revision="${RELEASE_COMMIT:-$(git -C "$project_dir" rev-parse HEAD)}"
approval="${RELEASE_APPROVED:-0}"
# Required slim fresh-install archive. The appcast keeps the full update.
download_zip="${DOWNLOAD_ZIP:-}"
full_receipt="${FULL_UPDATE_ONLY_RECEIPT:-}"
full_args=()
evidence_args=()
if [[ -n "$full_receipt" ]]; then
  [[ -n "${FULL_UPDATE_VERIFICATION_SCRATCH:-}" ]] || { print -u2 "FAILED: full-only mode requires explicit verification scratch."; exit 1; }
  previous_feed="$(mktemp "${FULL_UPDATE_VERIFICATION_SCRATCH:A}/.published-appcast.XXXXXX")"
  trap 'rm -f "$previous_feed"' EXIT
  git -C "$project_dir" show "${source_revision}:appcast.xml" > "$previous_feed"
  full_args=(--full-only-receipt "$full_receipt" --previous-feed "$previous_feed" --commit "$source_revision")
  evidence_args=(--full-only-receipt "$full_receipt" --verification-scratch "$FULL_UPDATE_VERIFICATION_SCRATCH")
elif [[ -n "${FULL_UPDATE_VERIFICATION_SCRATCH:-}" ]]; then
  print -u2 "FAILED: verification scratch requires the explicit full-only receipt."
  exit 1
fi

fail() {
  print -u2 "FAILED: $*"
  exit 1
}

[[ -f "$update_zip" ]] || fail "Update archive does not exist: $update_zip"
[[ -f "$appcast_path" ]] || fail "Appcast does not exist: $appcast_path"
[[ -f "$release_notes" ]] || fail "Release notes do not exist: $release_notes"
[[ "$repository" == */* ]] || fail "GITHUB_REPOSITORY must be OWNER/REPOSITORY."
if (( ! check_only )); then
  [[ "$approval" == 1 ]] || fail "Set RELEASE_APPROVED=1 only after the release checks are recorded."
  python3 "$project_dir/Tools/Publication/release_evidence.py" verify "$source_revision" "$update_zip" "$download_zip" --feed "$appcast_path" "${evidence_args[@]}"
  python3 "$project_dir/Tools/Localisation/catalogue.py" --release
fi
git -C "$project_dir" rev-parse --verify "$source_revision^{commit}" >/dev/null 2>&1 ||
  fail "RELEASE_COMMIT does not resolve to a local commit."
grep -Fqx "Release commit: $source_revision" "$release_notes" ||
  fail "The stamped release notes do not match RELEASE_COMMIT."
build_number="$(sed -n 's/^Build: //p' "$release_notes")"
[[ "$build_number" == <-> ]] || fail "The release notes need one numeric build number."
[[ "${update_zip:t}" == "UltimateLemmings-$version-build$build_number.zip" ]] ||
  fail "The update archive name does not match the release notes."
[[ -n "$download_zip" ]] || fail "Set DOWNLOAD_ZIP to the required slim fresh-install archive."
[[ -f "$download_zip" ]] || fail "The download archive does not exist: $download_zip"
[[ "${download_zip:t}" == "UltimateLemmings-$version-build$build_number-slim.zip" ]] ||
  fail "The download archive name does not match the release notes."
# The notes may name the slim archive. No enclosure may offer it.
python3 - "$appcast_path" "${download_zip:t}" <<'CHECK_SLIM' ||
import sys
from pathlib import Path
from urllib.parse import urlparse
from xml.etree import ElementTree
feed, name = sys.argv[1:]
urls = [e.get("url", "") for e in ElementTree.parse(feed).getroot().iter("enclosure")]
sys.exit(any(Path(urlparse(u).path).name == name for u in urls))
CHECK_SLIM
  fail "The appcast must not offer the slim download."
python3 - "$project_dir" "$appcast_path" "$version" "$build_number" \
  "$update_zip" "$source_revision" <<'CHECK_APPCAST' ||
import sys
from pathlib import Path
from urllib.parse import urlparse
from xml.etree import ElementTree

root, appcast, version, build, archive_path, commit = sys.argv[1:]
archive = Path(archive_path)
sys.path.insert(0, str(Path(root) / "Tools/ReleaseReadiness"))
from automatic_updates import SPARKLE_NAMESPACE, validate_appcast

validate_appcast(appcast, expected_release=(version, build))
items = ElementTree.parse(appcast).getroot().findall("./channel/item")
matching = []
for item in items:
    enclosure = item.find("enclosure")
    release_version = item.findtext(f"{{{SPARKLE_NAMESPACE}}}shortVersionString") or enclosure.get(
        f"{{{SPARKLE_NAMESPACE}}}shortVersionString"
    )
    release_build = item.findtext(f"{{{SPARKLE_NAMESPACE}}}version") or enclosure.get(
        f"{{{SPARKLE_NAMESPACE}}}version"
    )
    if (release_version, release_build) == (version, build):
        matching.append(item)
if len(matching) != 1:
    raise SystemExit("FAILED: the appcast needs exactly one entry for this build.")
item = matching[0]
enclosure = item.find("enclosure")
if Path(urlparse(enclosure.get("url")).path).name != archive.name:
    raise SystemExit("FAILED: the appcast does not point to this update archive.")
if enclosure.get("length") != str(archive.stat().st_size):
    raise SystemExit("FAILED: the appcast archive length does not match this update archive.")
if f"Release commit: {commit}" not in (item.findtext("description") or ""):
    raise SystemExit("FAILED: the appcast notes do not match the frozen commit.")
CHECK_APPCAST
  fail "The signed appcast does not match the release archive."
delta_output="$(python3 "$project_dir/Tools/ReleaseReadiness/delta_updates.py" assets \
  "$appcast_path" "$build_number" "${update_zip:A:h}" "${full_args[@]}")" ||
  fail "The signed delta assets are not ready for publication."
delta_files=()
[[ -n "$delta_output" ]] && delta_files=("${(@f)delta_output}")
if (( check_only )); then
  if [[ -n "$full_receipt" ]]; then
    python3 "$project_dir/Tools/Publication/release_evidence.py" verify "$source_revision" "$update_zip" "$download_zip" --feed "$appcast_path" "${evidence_args[@]}"
  fi
  print "PASS publication inputs for $version build $build_number at $source_revision"
  exit 0
fi
command -v gh >/dev/null 2>&1 || fail "The GitHub CLI is required for publishing."
export GH_HOST=github.com
gh auth status --hostname github.com >/dev/null 2>&1 || fail "Authenticate the GitHub CLI before publishing."

destination=(python3 "$project_dir/Tools/Publication/release_destination.py"
  "$repository" "$release_tag" "$version" "$build_number" "$source_revision"
  "$appcast_path" "$update_zip" "${delta_files[@]}")
remote_sha="$("${destination[@]}")"
content="$(base64 < "$appcast_path" | tr -d '\n')"

if gh release view "$release_tag" --repo "$repository" >/dev/null 2>&1; then
  "${destination[@]}" --require-tag >/dev/null
  [[ -z "$full_receipt" ]] || fail "Full-only publication requires a new release; existing release needs manual audit, not clobber."
  print "==> Updating GitHub release $release_tag"
  gh release upload "$release_tag" "$update_zip" "$download_zip" "${delta_files[@]}" --repo "$repository" --clobber
else
  print "==> Creating GitHub release $release_tag"
  gh release create "$release_tag" "$update_zip" "$download_zip" "${delta_files[@]}" \
    --repo "$repository" \
    --target "$source_revision" \
    --title "Ultimate Lemmings $version" \
    --notes-file "$release_notes"
fi

"${destination[@]}" --require-tag >/dev/null
print "==> Publishing appcast.xml to the main branch"
request=(
  --method PUT
  "repos/$repository/contents/appcast.xml"
  -f "message=Publish $version update feed"
  -f "content=$content"
  -f "branch=main"
  -f "sha=$remote_sha"
)
gh api "${request[@]}"
print "Published $release_tag and appcast.xml to $repository"
