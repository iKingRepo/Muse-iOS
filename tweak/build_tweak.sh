#!/bin/bash
set -euo pipefail

FW="${1:?GeckoView.framework path required}"
OUT="${2:-dist-tweak}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
FW_DIR="$(dirname "$FW")"
BUILD_DIR="$ROOT/build-tweak"

mkdir -p "$BUILD_DIR" "$OUT"

xcrun --sdk iphoneos clang \
  -arch arm64 \
  -miphoneos-version-min=14.0 \
  -isysroot "$SDK" \
  -fobjc-arc \
  -c "$ROOT/tweak/MuseBootstrap.m" \
  -o "$BUILD_DIR/MuseBootstrap.o"

GECKO_DIST="$ROOT/engine/firefox/obj-aarch64-apple-ios/dist"
XCC_INCLUDES=(
  -Xcc -I"$ROOT/browser/Helper"
  -Xcc -I"$ROOT/browser/GeckoView"
  -Xcc -I"$ROOT/browser/GeckoView/Runtime"
  -Xcc -I"$ROOT/browser/GeckoView/Support"
  -Xcc -I"$ROOT/browser/GeckoView/View"
  -Xcc -I"$ROOT/browser/Reynard/Bridging"
  -Xcc -I"$ROOT/browser/Reynard/JIT"
  -Xcc -I"$ROOT/browser/Reynard/Shared"
  -Xcc -I"$GECKO_DIST/include"
  -Xcc -I"$GECKO_DIST/include/GeckoView"
  -Xcc -F"$FW_DIR"
)

xcrun --sdk iphoneos swiftc \
  -target arm64-apple-ios14.0 \
  -sdk "$SDK" \
  -swift-version 5 \
  -O \
  -F "$FW_DIR" \
  "${XCC_INCLUDES[@]}" \
  -framework GeckoView -framework UIKit -framework Foundation -framework SwiftUI -framework UniformTypeIdentifiers -lsqlite3 \
  -Xlinker -undefined -Xlinker dynamic_lookup \
  -Xlinker -rpath -Xlinker @executable_path/Frameworks \
  -Xlinker "$BUILD_DIR/MuseBootstrap.o" \
  -emit-library -o "$OUT/MuseFloating.dylib" \
  "$ROOT/tweak/MuseTweak.swift" \
  "$ROOT/tweak/MuseLoginProbe.swift" \
  "$ROOT/tweak/MuseAccounts.swift" \
  "$ROOT/tweak/MuseChrome.swift" \
  "$ROOT/tweak/MuseBackup.swift" \
  "$ROOT/tweak/MuseMigration.swift" \
  "$ROOT/tweak/MuseGeckoCookies.swift" \
  "$ROOT/tweak/MuseSettings.swift" \
  "$ROOT/tweak/MuseHaptics.swift" \
  "$ROOT/tweak/MuseDialogs.swift" \
  "$ROOT/tweak/MuseIconData.swift" \
  "$ROOT/tweak/MuseLoadingData.swift" \
  "$ROOT/tweak/MuseSave.swift" \
  "$ROOT/tweak/MuseUpload.swift"

xcrun install_name_tool \
  -change /usr/lib/swift/libswift_Concurrency.dylib \
  @rpath/libswift_Concurrency.dylib \
  "$OUT/MuseFloating.dylib"

ldid -S "$OUT/MuseFloating.dylib"
cp "$ROOT/tweak/MuseFloating.plist" "$OUT/MuseFloating.plist"
ls -la "$OUT"
file "$OUT/MuseFloating.dylib" || true
