#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PROJECT="$ROOT/MobileStockfishExtension.xcodeproj"

if [ "$(uname -s)" != "Darwin" ]; then
    printf 'Building iOS targets requires macOS and Xcode; this host is %s.\n' "$(uname -s)" >&2
    exit 2
fi
if ! command -v xcodebuild >/dev/null 2>&1; then
    printf 'xcodebuild was not found. Install Xcode 26 or later and select it with xcode-select.\n' >&2
    exit 2
fi

XCODE_VERSION=$(xcodebuild -version | awk '/^Xcode / {print $2}')
XCODE_MAJOR=${XCODE_VERSION%%.*}
if [ "$XCODE_MAJOR" -lt 26 ]; then
    printf 'Xcode 26 or later is required for custom ExtensionFoundation extension points (found %s).\n' \
        "$XCODE_VERSION" >&2
    exit 2
fi

IOS_SDK_VERSION=$(xcrun --sdk iphoneos --show-sdk-version)
IOS_SDK_MAJOR=${IOS_SDK_VERSION%%.*}
if [ "$IOS_SDK_MAJOR" -lt 26 ]; then
    printf 'The iOS 26 SDK or later is required (found %s).\n' "$IOS_SDK_VERSION" >&2
    exit 2
fi

printf 'Using Xcode %s and iOS SDK %s.\n' "$XCODE_VERSION" "$IOS_SDK_VERSION"
"$ROOT/Scripts/fetch-stockfish.sh"

DERIVED_DATA="$ROOT/build/DerivedData"
xcodebuild \
    -project "$PROJECT" \
    -scheme MobileStockfish \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$DERIVED_DATA" \
    ARCHS=arm64 \
    CODE_SIGNING_ALLOWED=NO \
    build

xcodebuild \
    -project "$PROJECT" \
    -scheme MobileStockfish \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$DERIVED_DATA" \
    ARCHS=arm64 \
    CODE_SIGNING_ALLOWED=NO \
    build

printf 'Built MobileStockfish host, extension, and native adapter for iOS Simulator and iOS ARM64.\n'
