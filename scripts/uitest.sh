#!/bin/bash
# Kullanici senaryolari testi: dist/Qlip.app'i ayri veri klasoru, isimli pano ve ayri kasa anahtariyla
# calistirir; gercek yapistirma icin kucuk bir hedef uygulama acar. Test boyunca klavye/fareye dokunma.
# Kurulu Qlip test sirasinda kapatilir, sonunda yeniden acilir; pano icerigi geri yuklenir.
set -euo pipefail
cd "$(dirname "$0")/.."
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
WORK=$(mktemp -d "${TMPDIR:-/tmp}/qlip-uitest.XXXX")
TARGET="$WORK/PasteTarget.app"

mkdir -p "$TARGET/Contents/MacOS" "$WORK/data"
cat > "$TARGET/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.qlip.pastetarget</string>
<key>CFBundleName</key><string>QlipTestHedefi</string>
<key>CFBundleExecutable</key><string>PasteTarget</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
SDKROOT=$SDK swiftc -O -o "$TARGET/Contents/MacOS/PasteTarget" scripts/uitest/PasteTarget.swift
codesign --force --sign - "$TARGET" 2>/dev/null

[ -d dist/Qlip.app ] || ./scripts/build-app.sh
osascript -e 'tell application id "com.qlip.app" to quit' 2>/dev/null || true
sleep 2
defaults delete com.qlip.app.test 2>/dev/null || true
open -n "$TARGET" --args "$WORK/paste-out.txt"
sleep 2
open -n -W --env QLIP_DATA_DIR="$WORK/data" --env QLIP_PASTEBOARD="qlip-uitest-$$" \
    --env QLIP_PASTE_TARGET=com.qlip.pastetarget --env QLIP_PASTE_OUT="$WORK/paste-out.txt" \
    --stdout "$WORK/out.txt" --stderr "$WORK/err.txt" dist/Qlip.app --args --uitest
pkill -f "$TARGET/Contents/MacOS/PasteTarget" || true
[ -d /Applications/Qlip.app ] && open /Applications/Qlip.app
grep -v "\[tani\]" "$WORK/out.txt"
grep -q "0 kaldi" "$WORK/out.txt"
