#!/bin/bash
# dist/Qlip.app'ten surukle-birak kurulum DMG'si uretir: dist/Qlip-<surum>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(tr -d '[:space:]' < VERSION)
[[ -d dist/Qlip.app ]] || scripts/build-app.sh
DMG="dist/Qlip-$VERSION.dmg"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

cp -R dist/Qlip.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp Resources/KURULUM.txt "$STAGE/Kurulum Notu.txt"
cp Resources/AppIcon.icns "$STAGE/.VolumeIcon.icns"

rm -f "$DMG"
hdiutil create -volname "Qlip $VERSION" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "$DMG" >/dev/null
echo "Hazir: $DMG"
shasum -a 256 "$DMG"
