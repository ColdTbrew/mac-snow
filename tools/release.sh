#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
VER="${1:?버전을 주세요 (예: 0.1.0)}"
BUILD="${2:-1}"
./build.sh
APP=build/MacSnow.app
SPARKLE_DIR=build/deps/sparkle
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VER" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist"
if [ -n "${SPARKLE_PUBLIC_ED_KEY:-}" ]; then
  plutil -replace SUPublicEDKey -string "$SPARKLE_PUBLIC_ED_KEY" "$APP/Contents/Info.plist"
fi
[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleIconFile" "$APP/Contents/Info.plist")" = AppIcon ]
cmp -s Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns" || { echo "AppIcon.icns 누락" >&2; exit 1; }
SIGN_ID="${MACSNOW_SIGN_IDENTITY:--}"
SIGN=(codesign -s "$SIGN_ID" --force)
[ "$SIGN_ID" = "-" ] || SIGN+=(--timestamp=none)
SPARKLE_FW="$APP/Contents/Frameworks/Sparkle.framework"
SPARKLE_VER="$SPARKLE_FW/Versions/$(readlink "$SPARKLE_FW/Versions/Current")"
for XPC in "$SPARKLE_VER"/XPCServices/*.xpc; do
  [ -d "$XPC" ] && "${SIGN[@]}" "$XPC"
done
[ -f "$SPARKLE_VER/Autoupdate" ] && "${SIGN[@]}" "$SPARKLE_VER/Autoupdate"
[ -d "$SPARKLE_VER/Updater.app" ] && "${SIGN[@]}" "$SPARKLE_VER/Updater.app"
"${SIGN[@]}" "$SPARKLE_FW"
"${SIGN[@]}" "$APP"
codesign --verify --deep --strict "$APP"
codesign -d -r- "$APP" 2>&1 | grep designated

rm -rf dist && mkdir -p dist
ZIP="dist/MacSnow-$VER.zip"
DMG="dist/MacSnow-$VER.dmg"
ditto -c -k --keepParent "$APP" "$ZIP"
./tools/fetch_dmgbuild.sh
tiffutil -cathidpicheck Resources/dmg/background.png Resources/dmg/background@2x.png -out build/dmg-background.tiff >/dev/null
build/deps/dmgbuild/bin/dmgbuild -s tools/dmg_settings.py -D app="$APP" -D bg=build/dmg-background.tiff "MacSnow $VER" "$DMG"
(cd dist && shasum -a 256 "MacSnow-$VER.dmg" "MacSnow-$VER.zip" > SHA256SUMS.txt && cat SHA256SUMS.txt)

if [ -n "${SPARKLE_PRIVATE_ED_KEY:-}" ]; then
  MIN_OS="$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$APP/Contents/Info.plist")"
  ZIP_LEN="$(stat -f%z "$ZIP")"
  PUB_DATE="$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")"
  ED_SIG="$(printf '%s' "$SPARKLE_PRIVATE_ED_KEY" | "$SPARKLE_DIR/bin/sign_update" --ed-key-file - -p "$ZIP")"
  [ -n "$ED_SIG" ] || { echo "sign_update가 서명을 만들지 못했어요" >&2; exit 1; }
  NOTES=""
  if [ -s "docs/releases/$VER.md" ]; then
    NOTES="$(python3 -c 'from pathlib import Path; from xml.sax.saxutils import escape; import sys; print(escape(Path(sys.argv[1]).read_text().strip()))' "docs/releases/$VER.md")"
  fi
  cat > dist/appcast.xml <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>MacSnow</title>
    <link>https://github.com/ColdTbrew/mac-snow</link>
    <description>MacSnow updates</description>
    <language>ko</language>
    <item>
      <title>MacSnow $VER</title>
      <link>https://github.com/ColdTbrew/mac-snow/releases/tag/v$VER</link>
      <pubDate>$PUB_DATE</pubDate>
      <description sparkle:descriptionFormat="plain-text">$NOTES</description>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VER</sparkle:shortVersionString>
      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
      <sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
      <enclosure
        url="https://github.com/ColdTbrew/mac-snow/releases/download/v$VER/MacSnow-$VER.zip"
        sparkle:edSignature="$ED_SIG"
        length="$ZIP_LEN"
        type="application/octet-stream" />
    </item>
  </channel>
</rss>
EOF
  APP_PUB="$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" "$APP/Contents/Info.plist")"
  [ -n "$APP_PUB" ] || { echo "SUPublicEDKey가 비어 있어요" >&2; exit 1; }
  swift tools/verify_update_sig.swift "$APP_PUB" "$ZIP" "$ED_SIG"
  echo "generated dist/appcast.xml"
else
  echo "note: SPARKLE_PRIVATE_ED_KEY is not set; skipping dist/appcast.xml generation."
fi
