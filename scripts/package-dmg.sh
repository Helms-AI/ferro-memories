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

TEAM_ID="$(printf '%s\n' "$SIGN_ID" | sed -n 's/.*(\([A-Z0-9]*\))/\1/p' | head -n 1 || true)"
TEAM_ID="${TEAM_ID:-VARU69VXYA}"
NOTARY_PROFILE="${FERRO_NOTARY_PROFILE:-ferro-notary}"
NOTARIZED_APP_WITH_XCODE=0

if [ "$SIGN_ID" != "-" ] && ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
  if command -v xcodebuild >/dev/null 2>&1; then
    echo "==> [0/4] Submitting FerroMemories.app for Apple notarization via Xcode (teamID: $TEAM_ID)..."
    ARCHIVE="$STAGE/FerroMemories.xcarchive"
    EXPORT_PLIST="$STAGE/ExportOptions.plist"
    NOTARIZED_DIR="$STAGE/notarized"
    NOW_UTC="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    mkdir -p "$ARCHIVE/Products/Applications" "$NOTARIZED_DIR"
    cp -R "$APP" "$ARCHIVE/Products/Applications/FerroMemories.app"

    cat > "$ARCHIVE/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>ApplicationProperties</key>
	<dict>
		<key>ApplicationPath</key>
		<string>Applications/FerroMemories.app</string>
		<key>Architectures</key>
		<array>
			<string>arm64</string>
		</array>
		<key>CFBundleIdentifier</key>
		<string>ai.helms.ferromemories</string>
		<key>CFBundleShortVersionString</key>
		<string>${VER}</string>
		<key>CFBundleVersion</key>
		<string>1</string>
		<key>SigningIdentity</key>
		<string>${SIGN_ID}</string>
		<key>Team</key>
		<string>${TEAM_ID}</string>
	</dict>
	<key>ArchiveVersion</key>
	<integer>2</integer>
	<key>CreationDate</key>
	<date>${NOW_UTC}</date>
	<key>Name</key>
	<string>FerroMemories</string>
	<key>SchemeName</key>
	<string>FerroMemories</string>
</dict>
</plist>
PLIST

    cat > "$EXPORT_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>destination</key>
	<string>upload</string>
	<key>method</key>
	<string>developer-id</string>
	<key>signingCertificate</key>
	<string>Developer ID Application</string>
	<key>signingStyle</key>
	<string>manual</string>
	<key>teamID</key>
	<string>${TEAM_ID}</string>
</dict>
</plist>
PLIST

    xcodebuild -exportArchive \
      -archivePath "$ARCHIVE" \
      -exportOptionsPlist "$EXPORT_PLIST" \
      -allowProvisioningUpdates

    EXPORT_OK=0
    ATTEMPT=1
    while [ "$ATTEMPT" -le 24 ]; do
      echo "    Polling Apple notarization ticket (attempt ${ATTEMPT}/24)..."
      rm -rf "$NOTARIZED_DIR"
      mkdir -p "$NOTARIZED_DIR"
      if xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath "$NOTARIZED_DIR" >/dev/null 2>&1 \
        && [ -d "$NOTARIZED_DIR/FerroMemories.app" ]; then
        EXPORT_OK=1
        break
      fi
      ATTEMPT=$((ATTEMPT + 1))
      sleep 15
    done

    if [ "$EXPORT_OK" -ne 1 ]; then
      echo "ERROR: xcodebuild -exportNotarizedApp did not return a notarized app within 6 minutes." >&2
      exit 1
    fi

    rm -rf "$APP"
    cp -R "$NOTARIZED_DIR/FerroMemories.app" "$APP"
    codesign --verify --deep --strict --verbose=2 "$APP"
    xcrun stapler validate "$APP"
    spctl --assess --type execute --verbose=4 "$APP"
    NOTARIZED_APP_WITH_XCODE=1
    echo "XCODE NOTARIZED & STAPLED OK: $APP"
  fi
fi

echo "==> [1/4] Staging DMG contents..."
mkdir -p "$STAGE/dmg"
cp -R "$APP" "$STAGE/dmg/FerroMemories.app"
ln -s /Applications "$STAGE/dmg/Applications"

echo "==> [2/4] Creating read-only UDZO image: $DMG"
rm -f "$DMG"
hdiutil create \
  -volname "FerroMemories ${VER}" \
  -srcfolder "$STAGE/dmg" \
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

if [ "$NOTARIZED_APP_WITH_XCODE" -eq 1 ]; then
  echo "==> [4/4] App notarized & stapled via Xcode Developer ID (DMG contains notarized+stapled app)."
elif [ "$SIGN_ID" != "-" ] && xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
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
  echo "      xcrun notarytool store-credentials \"$NOTARY_PROFILE\" --apple-id \"<your-apple-id>\" --team-id \"$TEAM_ID\""
  echo "    Then re-run:"
  echo "      sh scripts/package-dmg.sh --skip-bundle --require-notary"
fi

echo "==> Ensuring cross-target pure-Ferro core objects in dist/..."
FERRO_COMPILER="${FERRO_BIN:-/Users/ryan/GitHub/helms-ai/ferro/ferro/target/release/ferro}"
if [ -x "$FERRO_COMPILER" ] && [ -f "$ROOT/plugger.lock" ]; then
  "$FERRO_COMPILER" build --plugger "$ROOT/plugger.lock" --target linux-aarch64 "$ROOT/src/app/main.ferro" -o "$ROOT/dist/ferro-memories-core-linux-aarch64"
  "$FERRO_COMPILER" build --plugger "$ROOT/plugger.lock" --target windows-x86_64 "$ROOT/src/app/main.ferro" -o "$ROOT/dist/ferro-memories-core-windows-x86_64.obj"
fi

echo "==> Generating dist/SHA256SUMS.txt..."
(
  cd "$ROOT/dist"
  TARGETS="FerroMemories-${VER}-arm64.dmg FerroMemories.app/Contents/Resources/ferro-memories-core"
  if [ -f "ferro-memories-core-linux-aarch64" ]; then
    TARGETS="$TARGETS ferro-memories-core-linux-aarch64"
  fi
  if [ -f "ferro-memories-core-windows-x86_64.obj" ]; then
    TARGETS="$TARGETS ferro-memories-core-windows-x86_64.obj"
  fi
  # shellcheck disable=SC2086
  shasum -a 256 $TARGETS > SHA256SUMS.txt
)
if [ -f "$ROOT/plugin/runtime/ferro-memories-macos-arm64" ]; then
  (
    cd "$ROOT/plugin/runtime"
    shasum -a 256 "ferro-memories-macos-arm64" >> "$ROOT/dist/SHA256SUMS.txt"
  )
fi
ls -lh "$DMG" "$ROOT/dist/SHA256SUMS.txt"
cat "$ROOT/dist/SHA256SUMS.txt"
