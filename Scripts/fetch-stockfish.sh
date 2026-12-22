#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
STOCKFISH="$ROOT/ThirdParty/Stockfish"
EXPECTED_COMMIT=edb0d9db6731067ec50ce619ff372b463bc4dd5d
NETWORK_NAME=nn-1a298aa575a0.nnue
NETWORK_SHA256=1a298aa575a085434d29027978dc36867fe9c5bcea9376654b7a8eba1e52dfc2
NETWORK_URLS="
https://tests.stockfishchess.org/api/nn/$NETWORK_NAME
https://github.com/official-stockfish/networks/raw/master/$NETWORK_NAME
"

if ! git -C "$ROOT" submodule status -- ThirdParty/Stockfish >/dev/null 2>&1 ||
   [ ! -f "$STOCKFISH/src/evaluate.h" ]; then
    git -C "$ROOT" submodule update --init --recursive ThirdParty/Stockfish
fi

ACTUAL_COMMIT=$(git -C "$STOCKFISH" rev-parse HEAD)
if [ "$ACTUAL_COMMIT" != "$EXPECTED_COMMIT" ]; then
    printf 'Stockfish submodule is at %s; expected pinned release commit %s.\n' \
        "$ACTUAL_COMMIT" "$EXPECTED_COMMIT" >&2
    exit 1
fi

NETWORK_PATH="$STOCKFISH/src/$NETWORK_NAME"
if [ -f "$NETWORK_PATH" ]; then
    ACTUAL_SHA256=$(shasum -a 256 "$NETWORK_PATH" | awk '{print $1}')
    if [ "$ACTUAL_SHA256" = "$NETWORK_SHA256" ]; then
        printf 'Verified Stockfish 19 NNUE network: %s\n' "$NETWORK_NAME"
        exit 0
    fi
    printf 'Existing NNUE network SHA-256 does not match the pinned Stockfish 19 file.\n' >&2
    exit 1
fi

TEMP_PATH="$NETWORK_PATH.tmp.$$"
trap 'rm -f "$TEMP_PATH"' EXIT HUP INT TERM
for NETWORK_URL in $NETWORK_URLS; do
    printf 'Downloading NNUE network from %s\n' "$NETWORK_URL"
    if curl --fail --location --silent --show-error --retry 2 "$NETWORK_URL" --output "$TEMP_PATH"; then
        ACTUAL_SHA256=$(shasum -a 256 "$TEMP_PATH" | awk '{print $1}')
        if [ "$ACTUAL_SHA256" = "$NETWORK_SHA256" ]; then
            mv "$TEMP_PATH" "$NETWORK_PATH"
            printf 'Downloaded and verified Stockfish 19 NNUE network: %s\n' "$NETWORK_NAME"
            exit 0
        fi
        printf 'Downloaded NNUE network SHA-256 does not match the pinned Stockfish 19 file.\n' >&2
        rm -f "$TEMP_PATH"
    fi
done

printf 'Unable to obtain a valid Stockfish 19 NNUE network from the official sources.\n' >&2
exit 1
