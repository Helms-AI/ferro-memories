#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VER="$(tr -d '[:space:]' < "$ROOT/VERSION")"
APP="$ROOT/dist/FerroMemories.app"
DMG="$ROOT/dist/FerroMemories-${VER}-arm64.dmg"
STAGE="$(mktemp -d /tmp/ferro-memories-dmg.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT

SKIP_BUNDLE=0
REQUIRE_NOTARY=0
for arg in "$@"; do
  case "$arg" in
    --skip-bundle) SKIP_BUNDLE=1 ;;
    --require-notary) REQUIRE_NOTARY=1 ;;
    *) echo "ERROR: unknown argument: $arg" >&2; exit 1 ;;
  esac
done

if [ "$SKIP_BUNDLE" -eq 0 ]; then
  sh "$ROOT/scripts/bundle-macos.sh"
fi

if [ ! -d "$APP" ]; then
  echo "ERROR: missing app bundle at $APP (run without --skip-bundle)" >&2
  exit 1
fi

DEFAULT_DEV_ID="Developer ID Application: RYAN MATTHEW HELMS (VARU69VXYA)"
if [ -n "${FERRO_SIGN_IDENTITY:-}" ]; then
  SIGN_ID="$FERRO_SIGN_IDENTITY"
elif security find-identity -v -p codesigning 2>/dev/null | grep -Fq "$DEFAULT_DEV_ID"; then
  SIGN_ID="$DEFAULT_DEV_ID"
else
  SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1 || true)"
fi

if [ -z "$SIGN_ID" ]; then
  echo "ERROR: No valid Developer ID Application identity found (set FERRO_SIGN_IDENTITY=- for unsigned CI)." >&2
  exit 1
fi

echo "==> [1/4] Staging DMG contents..."
cp -R "$APP" "$STAGE/FerroMemories.app"
ln -s /Applications "$STAGE/Applications"

echo "==> [2/4] Creating read-only UDZO image: $DMG"
rm -f "$DMG"
hdiutil create \
  -volname "FerroMemories ${VER}" \
  -srcfolder "$STAGE" \
  -ov \
  -format UDZO \
  "$DMG" >/dev/null

echo "==> [3/4] Signing DMG with: $SIGN_ID"
if [ "$SIGN_ID" = "-" ]; then
  codesign --force --timestamp=none --sign - "$DMG"
else
  codesign --force --timestamp --sign "$SIGN_ID" "$DMG"
fi
codesign --verify --verbose=2 "$DMG"

NOTARY_PROFILE="${FERRO_NOTARY_PROFILE:-ferro-notary}"
if [ "$SIGN_ID" != "-" ] && xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
  echo "==> [4/4] Submitting DMG for Apple notarization (profile: $NOTARY_PROFILE)..."
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
  xcrun stapler validate "$DMG"
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
  spctl --assess --type execute --verbose=4 "$APP"
  echo "NOTARIZED & STAPLED OK: $DMG"
else
  if [ "$REQUIRE_NOTARY" -eq 1 ]; then
    echo "ERROR: notarytool keychain profile '$NOTARY_PROFILE' is not configured." >&2
    exit 1
  fi
  echo "==> [4/4] Skipping Apple notarization: keychain profile '$NOTARY_PROFILE' not found."
  echo "    Store credentials once using:"
  echo "      xcrun notarytool store-credentials \"$NOTARY_PROFILE\" --apple-id \"<your-apple-id>\" --team-id \"VARU69VXYA\""
  echo "    Then re-run:"
  echo "      sh scripts/package-dmg.sh --skip-bundle --require-notary"
fi

echo "==> Generating dist/SHA256SUMS.txt..."
(
  cd "$ROOT/dist"
  shasum -a 256 \
    "FerroMemories-${VER}-arm64.dmg" \
    "FerroMemories.app/Contents/Resources/ferro-memories-core" \
    > SHA256SUMS.txt
)
if [ -f "$ROOT/plugin/runtime/ferro-memories-macos-arm64" ]; then
  (
    cd "$ROOT/plugin/runtime"
    shasum -a 256 "ferro-memories-macos-arm64" >> "$ROOT/dist/SHA256SUMS.txt"
  )
fi
ls -lh "$DMG" "$ROOT/dist/SHA256SUMS.txt"
cat "$ROOT/dist/SHA256SUMS.txt"
