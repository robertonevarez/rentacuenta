#!/usr/bin/env bash
# Copies the sketchyicons glyphs the app uses into Assets.xcassets/Icons as template vector images.
# https://sketchyicons.com — geometry derived from Lucide (ISC), see ios/ThirdPartyNotices.
#
#   ios/scripts/sync-icons.sh
#
# To add an icon: find its name on https://sketchyicons.com/icons, add it to ICONS, run this, then
# add a case to Icon in DesignSystem/Icon.swift. The generator is seeded by name, so a rerun
# produces identical files.
set -euo pipefail

VERSION="0.5.0"
ICONS=(
  banknote
  bell
  building-2
  chart-line
  check
  chevron-right
  circle-alert
  circle-user
  file-text
  house
  info
  landmark
  plus
  qr-code
  smartphone
  user-plus
)

IOS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$IOS_DIR/Rentacuenta/Assets.xcassets/Icons"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

(cd "$TMP" && npm pack "@sketchyicons/static@$VERSION" --silent >/dev/null && tar xzf ./*.tgz)
SRC="$TMP/package/icons"

rm -rf "$DEST"
mkdir -p "$DEST"
printf '{\n  "info" : {\n    "author" : "xcode",\n    "version" : 1\n  }\n}\n' > "$DEST/Contents.json"

for name in "${ICONS[@]}"; do
  [[ -f "$SRC/$name.svg" ]] || { echo "No icon named $name in @sketchyicons/static@$VERSION" >&2; exit 1; }
  set="$DEST/$name.imageset"
  mkdir -p "$set"
  # The asset compiler does not resolve currentColor; the image is a template, so black is the mask.
  sed -e '/^<!--/d' -e 's/stroke="currentColor"/stroke="#000000"/' "$SRC/$name.svg" > "$set/$name.svg"
  cat > "$set/Contents.json" <<JSON
{
  "images" : [
    {
      "filename" : "$name.svg",
      "idiom" : "universal"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  },
  "properties" : {
    "preserves-vector-representation" : true,
    "template-rendering-intent" : "template"
  }
}
JSON
done

mkdir -p "$IOS_DIR/ThirdPartyNotices"
cp "$TMP/package/NOTICE" "$IOS_DIR/ThirdPartyNotices/sketchyicons.txt"
echo "Synced ${#ICONS[@]} icons from @sketchyicons/static@$VERSION."
