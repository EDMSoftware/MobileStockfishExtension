#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

if [ "$(uname -s)" != "Darwin" ] || ! command -v xcodebuild >/dev/null 2>&1; then
    printf 'Running iOS tests requires macOS with Xcode 26 or later.\n' >&2
    exit 2
fi

XCODE_VERSION=$(xcodebuild -version | awk '/^Xcode / {print $2}')
XCODE_MAJOR=${XCODE_VERSION%%.*}
if [ "$XCODE_MAJOR" -lt 26 ]; then
    printf 'Xcode 26 or later is required (found %s).\n' "$XCODE_VERSION" >&2
    exit 2
fi

IOS_SDK_VERSION=$(xcrun --sdk iphoneos --show-sdk-version)
IOS_SDK_MAJOR=${IOS_SDK_VERSION%%.*}
if [ "$IOS_SDK_MAJOR" -lt 26 ]; then
    printf 'The iOS 26 SDK or later is required (found %s).\n' "$IOS_SDK_VERSION" >&2
    exit 2
fi

"$ROOT/Scripts/fetch-stockfish.sh"
xcodebuild \
    -project "$ROOT/MobileStockfishExtension.xcodeproj" \
    -scheme MobileStockfish \
    -destination 'platform=iOS Simulator,name=iPhone 17,OS=latest' \
    -derivedDataPath "$ROOT/build/DerivedData" \
    -resultBundlePath "$ROOT/build/TestResults.xcresult" \
    ARCHS=arm64 \
    -parallel-testing-enabled NO \
    CODE_SIGNING_ALLOWED=NO \
    test
