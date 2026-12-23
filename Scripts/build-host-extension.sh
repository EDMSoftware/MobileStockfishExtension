#!/bin/sh
set -eu

if [ "$#" -lt 3 ] || [ "$#" -gt 4 ]; then
    printf 'Usage: %s <host-bundle-id> <simulator|device> <build-directory> [Debug|Release]\n' "$0" >&2
    exit 2
fi

HOST_ID=$1
PLATFORM=$2
BUILD_DIR=$3
CONFIGURATION=${4:-Debug}
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

if ! printf '%s\n' "$HOST_ID" | LC_ALL=C grep -Eq '^[A-Za-z0-9][A-Za-z0-9-]*(\.[A-Za-z0-9][A-Za-z0-9-]*)+$'; then
    printf 'Invalid host bundle identifier: %s\n' "$HOST_ID" >&2
    exit 2
fi

case "$PLATFORM" in
    simulator) DESTINATION='generic/platform=iOS Simulator'; SDK_NAME=iphonesimulator ;;
    device) DESTINATION='generic/platform=iOS'; SDK_NAME=iphoneos ;;
    *) printf 'Platform must be simulator or device, not %s.\n' "$PLATFORM" >&2; exit 2 ;;
esac

case "$CONFIGURATION" in
    Debug|Release) ;;
    *) printf 'Configuration must be Debug or Release, not %s.\n' "$CONFIGURATION" >&2; exit 2 ;;
esac

if [ "$(uname -s)" != Darwin ] || ! command -v xcodebuild >/dev/null 2>&1; then
    printf 'Building the extension requires macOS and Xcode.\n' >&2
    exit 2
fi

NETWORK="$ROOT/ThirdParty/Stockfish/src/nn-1a298aa575a0.nnue"
EXPECTED_SHA=1a298aa575a085434d29027978dc36867fe9c5bcea9376654b7a8eba1e52dfc2
EXPECTED_COMMIT=edb0d9db6731067ec50ce619ff372b463bc4dd5d
if [ ! -f "$ROOT/ThirdParty/Stockfish/src/evaluate.h" ] || [ ! -f "$NETWORK" ]; then
    printf 'The pinned Stockfish source or network is missing. Run Scripts/fetch-stockfish.sh first.\n' >&2
    exit 1
fi
ACTUAL_COMMIT=$(git -C "$ROOT/ThirdParty/Stockfish" rev-parse HEAD)
if [ "$ACTUAL_COMMIT" != "$EXPECTED_COMMIT" ]; then
    printf 'Stockfish is at %s; expected %s.\n' "$ACTUAL_COMMIT" "$EXPECTED_COMMIT" >&2
    exit 1
fi
ACTUAL_SHA=$(shasum -a 256 "$NETWORK" | awk '{print $1}')
if [ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]; then
    printf 'Stockfish NNUE network checksum does not match the pinned network.\n' >&2
    exit 1
fi

mkdir -p "$BUILD_DIR"
BUILD_DIR=$(CDPATH= cd -- "$BUILD_DIR" && pwd)
STAGING="$BUILD_DIR/source"
mkdir -p "$STAGING/ThirdParty/Stockfish"
ditto "$ROOT/MobileStockfishExtension.xcodeproj" "$STAGING/MobileStockfishExtension.xcodeproj"
ditto "$ROOT/Sources" "$STAGING/Sources"
ditto "$ROOT/Examples" "$STAGING/Examples"
ditto "$ROOT/Tests" "$STAGING/Tests"
ditto "$ROOT/ThirdParty/Stockfish/src" "$STAGING/ThirdParty/Stockfish/src"

for INPUT in MobileStockfishExtension.xcodeproj Sources Examples Tests ThirdParty/Stockfish/src; do
    if ! diff -qr "$ROOT/$INPUT" "$STAGING/$INPUT"; then
        printf 'Staged inputs differ from the checkout. Use a fresh build directory.\n' >&2
        exit 1
    fi
done

ENTRY="$STAGING/Sources/Extension/ExtensionEntryPoint.swift"
PROTOCOL="$STAGING/Sources/SharedProtocol/AnalysisProtocol.swift"
if [ "$(grep -c 'host: "com.edmundmeyers.mobilestockfish.minimalhost"' "$ENTRY")" -ne 1 ]; then
    printf 'Could not locate the expected host binding in ExtensionEntryPoint.swift.\n' >&2
    exit 1
fi
sed "s/host: \"com.edmundmeyers.mobilestockfish.minimalhost\"/host: \"$HOST_ID\"/" \
    "$ENTRY" > "$ENTRY.generated"
mv "$ENTRY.generated" "$ENTRY"
if [ "$(grep -c 'hostBundleIdentifier: StaticString = "com.edmundmeyers.mobilestockfish.minimalhost"' "$PROTOCOL")" -ne 1 ]; then
    printf 'Could not locate the expected host identifier in AnalysisProtocol.swift.\n' >&2
    exit 1
fi
sed "s/hostBundleIdentifier: StaticString = \"com.edmundmeyers.mobilestockfish.minimalhost\"/hostBundleIdentifier: StaticString = \"$HOST_ID\"/" \
    "$PROTOCOL" > "$PROTOCOL.generated"
mv "$PROTOCOL.generated" "$PROTOCOL"

xcodebuild \
    -project "$STAGING/MobileStockfishExtension.xcodeproj" \
    -scheme MobileStockfish \
    -configuration "$CONFIGURATION" \
    -destination "$DESTINATION" \
    -derivedDataPath "$BUILD_DIR/DerivedData" \
    "MSE_HOST_BUNDLE_IDENTIFIER=$HOST_ID" \
    ARCHS=arm64 \
    ENABLE_CODE_COVERAGE=NO \
    CODE_SIGNING_ALLOWED=NO \
    build

HOST_APP="$BUILD_DIR/DerivedData/Build/Products/$CONFIGURATION-$SDK_NAME/MobileStockfishMinimalHost.app"
EXTENSION="$HOST_APP/Extensions/MobileStockfishExtension.appex"
POINT="$HOST_APP/Extensions/MobileStockfishMinimalHost.appexpt"
EXPECTED_POINT="$HOST_ID.com.edmundmeyers.mobilestockfish.analysis"
ACTUAL_HOST=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$HOST_APP/Info.plist")
ACTUAL_EXTENSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$EXTENSION/Info.plist")
ACTUAL_POINT=$(/usr/libexec/PlistBuddy -c 'Print :EXAppExtensionAttributes:EXExtensionPointIdentifier' "$EXTENSION/Info.plist")
POINT_NAME=$(/usr/libexec/PlistBuddy -c "Print :$EXPECTED_POINT:EXExtensionPointName" "$POINT")
if [ "$ACTUAL_HOST" != "$HOST_ID" ] || [ "$ACTUAL_EXTENSION" != "$HOST_ID.extension" ] ||
   [ "$ACTUAL_POINT" != "$EXPECTED_POINT" ] || [ "$POINT_NAME" != com.edmundmeyers.mobilestockfish.analysis ] ||
   [ ! -f "$EXTENSION/nn-1a298aa575a0.nnue" ]; then
    printf 'Generated extension, host metadata, or NNUE resource does not match the requested host.\n' >&2
    exit 1
fi

printf 'Built unsigned host-specific extension and host metadata in %s/DerivedData/Build/Products.\n' "$BUILD_DIR"
