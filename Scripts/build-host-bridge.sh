#!/bin/sh
set -eu

if [ "$#" -ne 3 ]; then
    printf 'Usage: %s <simulator|device> <output-directory> <engine-library>\n' "$0" >&2
    exit 2
fi

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
case "$1" in
    simulator) SDK=iphonesimulator; TARGET=arm64-apple-ios26.0-simulator ;;
    device) SDK=iphoneos; TARGET=arm64-apple-ios26.0 ;;
    *) printf 'Platform must be simulator or device, not %s.\n' "$1" >&2; exit 2 ;;
esac
FRAMEWORK="$2/MobileStockfishHost.framework"
mkdir -p "$FRAMEWORK"
cp "$ROOT/Sources/HostBridge/Info.plist" "$FRAMEWORK/Info.plist"
xcrun --sdk "$SDK" swiftc -swift-version 5 -target "$TARGET" \
    -sdk "$(xcrun --sdk "$SDK" --show-sdk-path)" \
    -emit-library -module-name MobileStockfishHost \
    -Xlinker -install_name -Xlinker @rpath/MobileStockfishHost.framework/MobileStockfishHost \
    -import-objc-header "$ROOT/Sources/Extension/Stockfish-Bridging-Header.h" \
    "$ROOT/Sources/SharedProtocol/AnalysisProtocol.swift" \
    "$ROOT/Sources/Extension/AnalysisService.swift" \
    "$ROOT/Sources/HostBridge/StockfishInProcessBridge.swift" \
    "$3" -lc++ \
    -o "$FRAMEWORK/MobileStockfishHost"
