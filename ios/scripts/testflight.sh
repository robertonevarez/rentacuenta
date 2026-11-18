#!/usr/bin/env bash
# Archives the Release build with automatic signing, exports an App Store Connect IPA and uploads it to TestFlight.
#
#   ios/scripts/testflight.sh               archive, export and upload
#   ios/scripts/testflight.sh --skip-upload archive and export only
#
# Reads ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH from ~/.appstoreconnect/rentacuenta.env (or the environment).
# The build number defaults to a UTC timestamp so every run is higher than the last; override with BUILD_NUMBER.
# The app record for com.rentacuenta.app must exist in App Store Connect before the upload step works.
set -euo pipefail

SKIP_UPLOAD=0
for arg in "$@"; do
  case "$arg" in
    --skip-upload) SKIP_UPLOAD=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

IOS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$IOS_DIR"

ENV_FILE="${ASC_ENV_FILE:-$HOME/.appstoreconnect/rentacuenta.env}"
if [[ -f "$ENV_FILE" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
fi
ASC_KEY_ID="${ASC_KEY_ID:-Y6V6293RMX}"
ASC_KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
ASC_KEY_PATH="${ASC_KEY_PATH/#\~/$HOME}"
: "${ASC_ISSUER_ID:?Set ASC_ISSUER_ID in $ENV_FILE}"
[[ -f "$ASC_KEY_PATH" ]] || { echo "API key not found at $ASC_KEY_PATH" >&2; exit 1; }

TEAM_ID="${TEAM_ID:-497964PB6L}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
OUT="$IOS_DIR/build/testflight"
ARCHIVE="$OUT/Rentacuenta.xcarchive"
EXPORT_DIR="$OUT/export"
AUTH=(-allowProvisioningUpdates
  -authenticationKeyPath "$ASC_KEY_PATH"
  -authenticationKeyID "$ASC_KEY_ID"
  -authenticationKeyIssuerID "$ASC_ISSUER_ID")

rm -rf "$ARCHIVE" "$EXPORT_DIR"
mkdir -p "$OUT"

echo "==> Generating project"
xcodegen generate --quiet

echo "==> Archiving build $BUILD_NUMBER"
xcodebuild -project Rentacuenta.xcodeproj -scheme Rentacuenta -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" -derivedDataPath "$IOS_DIR/build/DerivedData" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Automatic \
  "${AUTH[@]}" archive

CONVEX_URL_IN_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CONVEX_URL' "$ARCHIVE/Products/Applications/Rentacuenta.app/Info.plist" 2>/dev/null || true)"
if [[ "$CONVEX_URL_IN_BUILD" != https://* && "${ALLOW_NO_CONVEX_URL:-0}" != 1 ]]; then
  echo "The archive has no CONVEX_URL. Create ios/Config/Local.xcconfig (dev) or ios/Config/Release.local.xcconfig (prod)." >&2
  exit 1
fi
echo "==> Backend: ${CONVEX_URL_IN_BUILD:-none (demo mode)}"

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>export</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST

echo "==> Exporting IPA"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT_DIR" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" "${AUTH[@]}"
IPA="$(find "$EXPORT_DIR" -maxdepth 1 -name '*.ipa' | head -n 1)"
[[ -n "$IPA" ]] || { echo "Export produced no IPA" >&2; exit 1; }
echo "==> IPA: $IPA"

if [[ "$SKIP_UPLOAD" == 1 ]]; then
  echo "==> Skipping upload (--skip-upload)"
  exit 0
fi

echo "==> Uploading build $BUILD_NUMBER to App Store Connect"
# altool finds the .p8 in ~/.appstoreconnect/private_keys by key id.
mkdir -p "$HOME/.appstoreconnect/private_keys"
if [[ ! -f "$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8" ]]; then
  cp "$ASC_KEY_PATH" "$HOME/.appstoreconnect/private_keys/"
fi
xcrun altool --upload-app --type ios --file "$IPA" --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
echo "==> Uploaded. The build appears in TestFlight after Apple finishes processing it."
