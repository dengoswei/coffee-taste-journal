#!/bin/zsh
set -euo pipefail
export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

repo_root="${0:A:h:h}"
project="$repo_root/CoffeeTasteJournal.xcodeproj"
scheme="CoffeeJournalApp"
app_name="Coffee Journal.app"
derived_data="$repo_root/.build/xcode-derived"
verify_script="$repo_root/scripts/verify-iphone-app.sh"
device_id=""
app_path="${APP_PATH:-}"
force_rebuild=0

usage() {
  cat <<'EOF'
Usage: scripts/install-iphone.sh [--rebuild] [--app PATH] [DEVICE_ID]

Installs Coffee Journal over the existing app, preserving its data container.
Reuses a compiled device app when available and builds one only when needed.

Options:
  --app PATH   Install a specific compiled .app bundle.
  --rebuild    Build a fresh device app before installing it.
  -h, --help   Show this help.

DEVICE_ID and APP_PATH can also be supplied as environment variables.
EOF
}

while (( $# > 0 )); do
  case "$1" in
    --app)
      (( $# >= 2 )) || { echo "--app requires a path" >&2; exit 2; }
      app_path="$2"
      shift 2
      ;;
    --rebuild)
      force_rebuild=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -* )
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
    *)
      [[ -z "$device_id" ]] || { echo "Only one device ID may be supplied" >&2; exit 2; }
      device_id="$1"
      shift
      ;;
  esac
done

device_id="${device_id:-${DEVICE_ID:-}}"

if [[ -z "$device_id" ]]; then
  devices_json="$(mktemp /private/tmp/coffee-journal-devices.XXXXXX)"
  trap 'rm -f "$devices_json"' EXIT
  xcrun devicectl list devices --timeout 30 --json-output "$devices_json" >/dev/null
  device_id="$(jq -r 'first(.result.devices[] | select(.hardwareProperties.reality == "physical" and .deviceProperties.bootState == "booted" and .connectionProperties.tunnelState == "connected") | .identifier) // empty' "$devices_json")"
fi

if [[ -z "$device_id" || "$device_id" == "null" ]]; then
  echo "No connected, booted physical iPhone found. Connect and unlock the iPhone, then retry." >&2
  exit 1
fi

default_app_path="$derived_data/Build/Products/Debug-iphoneos/$app_name"
if (( ! force_rebuild )) && [[ -z "$app_path" ]]; then
  app_path="$default_app_path"
  if [[ ! -d "$app_path" ]]; then
    app_path="$(find "$repo_root" -type d -path "*/Build/Products/*-iphoneos/$app_name" -print -quit 2>/dev/null || true)"
  fi
fi

if (( force_rebuild )) || [[ -z "$app_path" ]]; then
  echo "No reusable device build selected; building Coffee Journal..."
  source_fingerprint="$($verify_script --print-source-fingerprint)"
  xcodebuild -project "$project" -scheme "$scheme" -configuration Debug \
    -destination "id=$device_id" -derivedDataPath "$derived_data" \
    -allowProvisioningUpdates \
    "COFFEE_JOURNAL_SOURCE_FINGERPRINT=$source_fingerprint" \
    clean build
  app_path="$default_app_path"
fi

[[ -d "$app_path" ]] || { echo "Compiled app not found: $app_path" >&2; exit 1; }
if (( force_rebuild )); then
  "$verify_script" "$app_path"
fi
echo "Installing in place (app data is preserved): $app_path"
xcrun devicectl device install app --device "$device_id" "$app_path"
