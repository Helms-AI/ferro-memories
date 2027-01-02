#!/bin/sh
# Builds the Ferro core with the ferro-ui checkout that sits beside this repository.
set -eu
[ "$#" -eq 2 ] || { echo "Usage: scripts/build-core.sh PLATFORM OUTPUT" >&2; exit 2; }
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UI="$(cd "${FERRO_UI_ROOT:-$ROOT/../ferro-ui}" && pwd)"
mkdir -p "$ROOT/.build" "$(dirname "$2")"
sed "s|<FERRO_UI_ROOT>|$UI|g" "$ROOT/plugger.lock.example" > "$ROOT/plugger.lock"
"${FERRO_BIN:-ferro}" build --plugger "$ROOT/plugger.lock" --target "$1" "$ROOT/src/app/main.ferro" -o "$2"
