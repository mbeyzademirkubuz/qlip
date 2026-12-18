#!/bin/bash
# Qlip.app paketini olusturur (Apple Silicon + Intel).
# Imza: SIGN_ID (ya da scripts/dist.env'deki QLIP_SIGN_ID) Anahtar Zinciri'nde varsa onunla, yoksa ad-hoc.
# Sabit bir sertifikayla macOS Erisilebilirlik izni surumden surume korunur.
# Kullanim: scripts/build-app.sh            -> dist/Qlip.app
#           ARCHS=arm64 scripts/build-app.sh -> sadece Apple Silicon
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(tr -d '[:space:]' < VERSION)
BUILD=$(date +%Y%m%d%H%M)
APP=dist/Qlip.app
ARCHS=${ARCHS:-"arm64 x86_64"}

# Xcode yoksa: macOS 27 SDK'sinda SwiftUI @State bir makro ve eklentisi sadece Xcode'da var.
# Bu yuzden Command Line Tools ile 26.x SDK'si kullanilir (uygulama yine macOS 14+ uzerinde calisir).
if [[ -z "${SDKROOT:-}" && "$(xcode-select -p 2>/dev/null)" == *CommandLineTools* ]]; then
    SDK=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.*.sdk 2>/dev/null | sort -V | tail -1 || true)
    [[ -z "$SDK" ]] && SDK=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk 2>/dev/null || true)
    if [[ -n "$SDK" ]]; then
        export SDKROOT="$SDK"
        echo "SDK: $SDKROOT"
    fi
fi

bins=()
for arch in $ARCHS; do
    echo "==> $arch derleniyor"
    swift build -c release --triple "$arch-apple-macosx14.0" --scratch-path ".build/$arch"
    bins+=(".build/$arch/release/Qlip")
done

echo "==> Qlip.app paketleniyor"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "${bins[@]}" -output "$APP/Contents/MacOS/Qlip"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
# Istege bagli dagitim ayarlari: guncelleme kaynagi ve imza kimligi. Yoksa uygulama guncellemesiz derlenir.
[[ -f scripts/dist.env ]] && source scripts/dist.env
if [[ -n "${QLIP_UPDATE_REMOTE:-}" ]]; then
    PB=/usr/libexec/PlistBuddy
    $PB -c "Add :QlipUpdateRemote string $QLIP_UPDATE_REMOTE" "$APP/Contents/Info.plist"
    $PB -c "Add :QlipUpdateBranch string ${QLIP_UPDATE_BRANCH:-main}" "$APP/Contents/Info.plist"
    [[ -n "${QLIP_TAP:-}" ]] && $PB -c "Add :QlipUpdateTap string $QLIP_TAP" "$APP/Contents/Info.plist"
    echo "==> otomatik guncelleme: acik"
else
    echo "==> otomatik guncelleme: kapali (scripts/dist.env yok)"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

SIGN_ID=${SIGN_ID:-${QLIP_SIGN_ID:-}}
if [[ -n "$SIGN_ID" ]] && security find-identity -p codesigning 2>/dev/null | grep -q "\"$SIGN_ID\""; then
    echo "==> imza: $SIGN_ID"
    codesign --force --sign "$SIGN_ID" --identifier com.qlip.app "$APP"
else
    echo "==> ad-hoc imza (imza sertifikasi yok; Erisilebilirlik izni her surumde yeniden istenir)"
    codesign --force --sign - --identifier com.qlip.app "$APP"
fi
codesign --verify --strict "$APP"
lipo -info "$APP/Contents/MacOS/Qlip"
echo "Hazir: $APP ($VERSION)"
