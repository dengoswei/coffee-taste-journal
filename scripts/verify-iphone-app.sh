#!/bin/zsh
set -euo pipefail
export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

repo_root="${0:A:h:h}"
profile_root="$repo_root/Sources/CoffeeJournalApp/Resources/TasteProfile"

source_fingerprint() {
  local inputs_file fingerprint
  inputs_file="$(mktemp /private/tmp/coffee-journal-build-inputs.XXXXXX)"

  find \
    "$repo_root/Sources" \
    "$repo_root/Configuration" \
    "$repo_root/CoffeeTasteJournal.xcodeproj" \
    -type d -name xcuserdata -prune -o -type f -print0 \
    | LC_ALL=C sort -z \
    | xargs -0 shasum -a 256 > "$inputs_file"
  fingerprint="$(shasum -a 256 "$inputs_file" | awk '{print $1}')"
  rm -f "$inputs_file"
  echo "$fingerprint"
}

usage() {
  cat <<'EOF'
Usage: scripts/verify-iphone-app.sh [--print-source-fingerprint] APP_PATH

Verifies that an iPhone app was built from this working tree and bundles the
current taste-profile resources. Exits non-zero before installation on drift.
EOF
}

if [[ "${1:-}" == "--print-source-fingerprint" ]]; then
  source_fingerprint
  exit 0
fi

if (( $# != 1 )); then
  usage >&2
  exit 2
fi

app_path="$1"
info_plist="$app_path/Info.plist"
[[ -d "$app_path" ]] || { echo "App bundle not found: $app_path" >&2; exit 1; }
[[ -f "$info_plist" ]] || { echo "App Info.plist not found: $info_plist" >&2; exit 1; }

expected_fingerprint="$(source_fingerprint)"
actual_fingerprint="$(plutil -extract CoffeeJournalSourceFingerprint raw -o - "$info_plist" 2>/dev/null || true)"
if [[ -z "$actual_fingerprint" || "$actual_fingerprint" != "$expected_fingerprint" ]]; then
  echo "Refusing stale or unverifiable app: source fingerprint mismatch." >&2
  echo "  expected: $expected_fingerprint" >&2
  echo "  actual:   ${actual_fingerprint:-missing}" >&2
  exit 1
fi

for resource in manifest.json profile-prior.json profile-canonical.json profile-parity-fixtures.json; do
  source_file="$profile_root/$resource"
  [[ -f "$source_file" ]] || continue
  bundled_file="$app_path/$resource"
  [[ -f "$bundled_file" ]] || { echo "Bundled profile resource missing: $resource" >&2; exit 1; }
  cmp -s "$source_file" "$bundled_file" || {
    echo "Refusing app with stale profile resource: $resource" >&2
    exit 1
  }
done

source_profile_id="$(jq -r '.profile_id // empty' "$profile_root/manifest.json")"
source_scorer_version="$(jq -r '.scorer_version // empty' "$profile_root/manifest.json")"
bundle_profile_id="$(jq -r '.profile_id // empty' "$app_path/manifest.json")"
bundle_scorer_version="$(jq -r '.scorer_version // empty' "$app_path/manifest.json")"

[[ -n "$source_profile_id" && "$bundle_profile_id" == "$source_profile_id" ]] || {
  echo "Profile ID mismatch: source=$source_profile_id bundle=$bundle_profile_id" >&2
  exit 1
}
[[ -n "$source_scorer_version" && "$bundle_scorer_version" == "$source_scorer_version" ]] || {
  echo "Scorer version mismatch: source=$source_scorer_version bundle=$bundle_scorer_version" >&2
  exit 1
}

echo "Verified current Coffee Journal build:"
echo "  source_fingerprint=$expected_fingerprint"
echo "  profile_id=$source_profile_id"
echo "  scorer_version=$source_scorer_version"
