#!/usr/bin/env bash
# Builds rentacuenta with development signing and installs it on connected iPhones.
#
#   ios/scripts/install-device.sh                      every connected iPhone, Debug
#   ios/scripts/install-device.sh "iPhone de Roberto"  one device, by name or UDID
#   ios/scripts/install-device.sh all Release          every connected iPhone, Release
#   ios/scripts/install-device.sh --no-launch ...      install without opening the app
#
# Debug points at the dev Convex URL from ios/Config/Local.xcconfig. Release uses
# Release.local.xcconfig when present, otherwise the same dev URL.
# Automatic signing with the App Store Connect API key lets Xcode register each new
# device and refresh the development profile. Keys come from ~/.appstoreconnect/rentacuenta.env.
set -euo pipefail

LAUNCH=1
POSITIONAL=()
for arg in "$@"; do
  case "$arg" in
    --no-launch) LAUNCH=0 ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) POSITIONAL+=("$arg") ;;
  esac
done
SELECTOR="${POSITIONAL[0]:-all}"
CONFIGURATION="${POSITIONAL[1]:-Debug}"
case "$CONFIGURATION" in
  Debug|Release) ;;
  *) echo "Configuration must be Debug or Release, got '$CONFIGURATION'." >&2; exit 2 ;;
esac

IOS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$IOS_DIR"
BUNDLE_ID="com.rentacuenta.app"
TEAM_ID="${TEAM_ID:-497964PB6L}"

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
[[ -f "$ASC_KEY_PATH" ]] || { echo "App Store Connect API key not found at $ASC_KEY_PATH." >&2; exit 1; }
AUTH=(-allowProvisioningUpdates -allowProvisioningDeviceRegistration
  -authenticationKeyPath "$ASC_KEY_PATH"
  -authenticationKeyID "$ASC_KEY_ID"
  -authenticationKeyIssuerID "$ASC_ISSUER_ID")

# Lists physical iPhones as: udid<TAB>name<TAB>pairingState<TAB>developerMode<TAB>transport
list_iphones() {
  local json
  json="$(mktemp -t rentacuenta-devices)"
  if ! xcrun devicectl list devices --quiet --json-output "$json" >/dev/null 2>&1; then
    rm -f "$json"
    echo "Could not list devices with 'xcrun devicectl list devices'. Is Xcode installed and selected?" >&2
    exit 1
  fi
  python3 - "$json" <<'PY'
import json, sys
devices = json.load(open(sys.argv[1])).get("result", {}).get("devices", [])
for d in devices:
    hw = d.get("hardwareProperties", {})
    props = d.get("properties", {})
    phw = props.get("hardware", {})
    if (hw.get("reality") or phw.get("reality")) != "physical":
        continue
    if (hw.get("deviceType") or phw.get("deviceType")) != "iPhone":
        continue
    conn = d.get("connectionProperties", {})
    pconn = props.get("connection", {})
    dev = d.get("deviceProperties", {})
    udid = hw.get("udid") or phw.get("udid") or d.get("identifier", "")
    name = dev.get("name") or props.get("name") or hw.get("marketingName") or udid
    pairing = conn.get("pairingState") or pconn.get("pairingState") or "unknown"
    devmode = dev.get("developerModeStatus") or props.get("developerModeStatus") or "unknown"
    transport = conn.get("transportType") or pconn.get("transportType") or ""
    print("\t".join([udid, name.replace("\t", " "), pairing, devmode, transport]))
PY
  rm -f "$json"
}

select_devices() {
  DEVICES=()
  while IFS= read -r line; do
    [[ -n "$line" ]] && DEVICES+=("$line")
  done < <(list_iphones)

  SELECTED=()
  for line in ${DEVICES[@]+"${DEVICES[@]}"}; do
    IFS=$'\t' read -r udid name _ _ transport <<<"$line"
    if [[ "$SELECTOR" == "all" ]]; then
      # Paired phones that are not plugged in or on the network have no transport.
      [[ -n "$transport" ]] && SELECTED+=("$line")
    elif [[ "$SELECTOR" == "$udid" || "$SELECTOR" == "$name" ]]; then
      SELECTED+=("$line")
    fi
  done
}

select_devices
# A freshly plugged-in phone can be missing from the first listing while its tunnel comes up.
for _ in 1 2 3; do
  [[ ${#SELECTED[@]} -gt 0 ]] && break
  sleep 3
  select_devices
done

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  if [[ "$SELECTOR" == "all" ]]; then
    echo "No iPhone is connected. Plug one in with a cable, unlock it and tap 'Trust This Computer', then run this again." >&2
  else
    echo "No iPhone named or with UDID '$SELECTOR' was found." >&2
  fi
  if [[ ${#DEVICES[@]} -gt 0 ]]; then
    echo "iPhones this Mac knows about:" >&2
    for line in "${DEVICES[@]}"; do
      IFS=$'\t' read -r udid name pairing _ transport <<<"$line"
      echo "  $name ($udid) pairing=$pairing connection=${transport:-not connected}" >&2
    done
  fi
  exit 1
fi

# Reject untrusted or Developer-Mode-off phones before spending time on a build.
READY=()
for line in "${SELECTED[@]}"; do
  IFS=$'\t' read -r udid name pairing devmode _ <<<"$line"
  if [[ "$pairing" != "paired" ]]; then
    echo "Skipping $name: this Mac is not trusted yet. Unlock the iPhone, tap 'Trust This Computer' and enter the passcode, then run this again." >&2
    continue
  fi
  if [[ "$devmode" == "disabled" ]]; then
    echo "Skipping $name: Developer Mode is off. On the iPhone open Settings > Privacy & Security > Developer Mode, turn it on, restart and confirm, then run this again." >&2
    continue
  fi
  READY+=("$line")
done
[[ ${#READY[@]} -gt 0 ]] || exit 1

echo "==> Generating project"
xcodegen generate --quiet

DERIVED="$IOS_DIR/build/DerivedData-device"
APP="$DERIVED/Build/Products/${CONFIGURATION}-iphoneos/Rentacuenta.app"
FAILED=0

for line in "${READY[@]}"; do
  IFS=$'\t' read -r udid name _ _ _ <<<"$line"
  echo "==> Building $CONFIGURATION for $name ($udid)"
  # Building for the specific device lets Xcode register it and add it to the development profile.
  if ! xcodebuild -project Rentacuenta.xcodeproj -scheme Rentacuenta -configuration "$CONFIGURATION" \
    -destination "id=$udid" -derivedDataPath "$DERIVED" \
    DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Automatic "${AUTH[@]}" build; then
    echo "Build failed for $name. If the log mentions Developer Mode or the device being locked, unlock it and check Settings > Privacy & Security > Developer Mode." >&2
    FAILED=1
    continue
  fi

  CONVEX_URL_IN_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CONVEX_URL' "$APP/Info.plist" 2>/dev/null || true)"
  if [[ "$CONVEX_URL_IN_BUILD" != https://* ]]; then
    echo "Warning: the build has no CONVEX_URL, so the app runs in demo mode. Create ios/Config/Local.xcconfig." >&2
  else
    echo "==> Backend: $CONVEX_URL_IN_BUILD"
  fi

  echo "==> Installing on $name"
  if ! xcrun devicectl device install app --device "$udid" "$APP"; then
    echo "Install failed on $name. Make sure it is unlocked, trusts this Mac and has Developer Mode on." >&2
    FAILED=1
    continue
  fi

  if [[ "$LAUNCH" == 1 ]]; then
    echo "==> Launching on $name"
    if ! xcrun devicectl device process launch --device "$udid" --terminate-existing "$BUNDLE_ID"; then
      echo "Installed, but could not launch on $name. The first time, open Settings > General > VPN & Device Management and trust the developer, or unlock the phone and open the app by hand." >&2
    fi
  fi
done

exit "$FAILED"
