#!/bin/bash
# EasyIP Mac — compilation, tests et création du DMG.
#
#   bash build.sh            app universelle (Intel + Apple Silicon) + DMG dans dist/
#   bash build.sh --no-dmg   app seulement
#
# Signature Apple (facultatif, compte Apple Developer requis) :
#   SIGN_ID="Developer ID Application: Nom (TEAMID)" NOTARY_PROFILE=profil bash build.sh
#   (profil créé une fois avec : xcrun notarytool store-credentials profil)
set -euo pipefail
cd "$(dirname "$0")"

# Utiliser Xcode plutôt que les « Command Line Tools » (sinon les macros SwiftUI manquent).
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

NAME="EasyIP Mac"
EXE=EasyIPMac
VERSION=$(tr -d '[:space:]' < VERSION)
BUILD=$(date +%Y%m%d%H%M)
DIST=dist
APP="$DIST/$NAME.app"
DMG="$DIST/EasyIPMac-$VERSION.dmg"

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$1"; }

step "Tests"
swift test 2>&1 | grep -E "Executed .* tests|error:|failed" | tail -3

step "Compilation universelle (arm64 + x86_64), version $VERSION"
swift build -c release --arch arm64 --arch x86_64 --product "$EXE" 2>&1 | grep -E "error|warning:|Compiling|Build complete" || true
BIN_DIR=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)
[ -x "$BIN_DIR/$EXE" ] || { echo "Échec de la compilation."; exit 1; }

step "Assemblage de $APP"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$EXE" "$APP/Contents/MacOS/$EXE"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Packaging/Info.plist > "$APP/Contents/Info.plist"
cp -R Packaging/Resources/en.lproj Packaging/Resources/fr.lproj Packaging/Resources/*.png "$APP/Contents/Resources/"

ICONSET="$DIST/AppIcon.iconset"; rm -rf "$ICONSET"; mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Packaging/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) Packaging/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

step "Signature"
if [ -n "${SIGN_ID:-}" ]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
else
  codesign --force --sign - "$APP"
  echo "Signature locale (ad hoc). Sur un autre Mac : clic droit > Ouvrir au premier lancement."
fi
codesign --verify --strict "$APP"

step "Auto-test du binaire"
"$APP/Contents/MacOS/$EXE" --selftest

if [ "${1:-}" != "--no-dmg" ]; then
  step "Création de $DMG"
  STAGE="$DIST/dmg"; rm -rf "$STAGE" "$DMG"; mkdir -p "$STAGE"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  cp Packaging/Resources/LISEZ-MOI.txt "$STAGE/LISEZ-MOI - README.txt"
  hdiutil create -volname "$NAME $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
  rm -rf "$STAGE"
  if [ -n "${SIGN_ID:-}" ]; then
    codesign --force --sign "$SIGN_ID" "$DMG"
    if [ -n "${NOTARY_PROFILE:-}" ]; then
      step "Notarisation Apple"
      xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
      xcrun stapler staple "$DMG"
    fi
  fi
fi

step "Terminé"
echo "App          : $(pwd)/$APP"
echo "Architectures: $(lipo -archs "$APP/Contents/MacOS/$EXE")"
[ -f "$DMG" ] && echo "DMG          : $(pwd)/$DMG ($(du -h "$DMG" | cut -f1))"
exit 0
