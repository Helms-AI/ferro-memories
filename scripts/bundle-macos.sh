#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FERRO_COMPILER="${FERRO_BIN:-/Users/ryan/GitHub/helms-ai/ferro/ferro/target/release/ferro}"
PKG="$ROOT/hosts/macos-swiftui"
APP="$ROOT/dist/FerroMemories.app"
CONTENTS="$APP/Contents"
VER="$(tr -d '[:space:]' < "$ROOT/VERSION")"

echo "==> [1/4] Compiling pure-Ferro MVU + cognitive core (ferro-memories-core)..."
mkdir -p "$ROOT/.build" "$ROOT/dist" "$ROOT/plugin/runtime"
if [ ! -f "$ROOT/plugger.lock" ]; then
  if [ ! -f "$ROOT/plugger.lock.example" ]; then
    echo "ERROR: missing $ROOT/plugger.lock and $ROOT/plugger.lock.example" >&2
    exit 1
  fi
  FERRO_UI_ROOT="${FERRO_UI_ROOT:-/Users/ryan/GitHub/helms-ai/ferro-ui}"
  sed "s|<FERRO_UI_ROOT>|${FERRO_UI_ROOT}|g" "$ROOT/plugger.lock.example" > "$ROOT/plugger.lock"
fi
"$FERRO_COMPILER" build --plugger "$ROOT/plugger.lock" --target macos-arm64 "$ROOT/src/app/main.ferro" -o "$ROOT/.build/ferro-memories-core"

echo "==> [2/4] Building SwiftUI 6 app + 1:1 AI-native CLI/MCP (release)..."
swift build -j 2 -c release --disable-automatic-resolution --package-path "$PKG"

echo "==> [3/4] Assembling dist/FerroMemories.app..."
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"

cp "$PKG/.build/release/FerroMemories" "$CONTENTS/MacOS/FerroMemories"
cp "$ROOT/.build/ferro-memories-core" "$CONTENTS/Resources/ferro-memories-core"
cp "$ROOT/branding/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
cp -R "$PKG/.build/release/FerroMemories_FerroMemories.bundle" "$CONTENTS/Resources/"

# SwiftPM can normalize the package prefix differently across build systems.
copy_theme_bundle() {
  if [ "$#" -ne 1 ] || [ ! -d "$1" ]; then
    echo "ERROR: expected one FerroUIThemeKit resource bundle" >&2
    exit 1
  fi
  cp -R "$1" "$CONTENTS/Resources/"
  THEME_BUNDLE="$CONTENTS/Resources/${1##*/}"
}
copy_theme_bundle "$PKG"/.build/release/*_FerroUIThemeKit.bundle
THEME_WASM="$THEME_BUNDLE/Contents/Resources/theme.wasm"
if [ ! -f "$THEME_WASM" ]; then THEME_WASM="$THEME_BUNDLE/theme.wasm"; fi
# ferro-theme v0.5.0 release SHA256SUMS.txt
if [ ! -f "$THEME_WASM" ] || [ "$(shasum -a 256 "$THEME_WASM" | cut -d ' ' -f 1)" != "6b20b335369b7f7365f55ced8547ac6a2da7933b0e8b02bdc334ad6b16fe5fac" ]; then
  echo "ERROR: missing or invalid bundled theme engine" >&2
  exit 1
fi

# Refresh universal plugin macOS runtime binary
cp "$PKG/.build/release/ferro-memories" "$ROOT/plugin/runtime/ferro-memories-macos-arm64"
chmod +x "$ROOT/plugin/runtime/ferro-memories-macos-arm64" "$CONTENTS/MacOS/FerroMemories" "$CONTENTS/Resources/ferro-memories-core"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleDisplayName</key>
	<string>FerroMemories</string>
	<key>CFBundleExecutable</key>
	<string>FerroMemories</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIdentifier</key>
	<string>ai.helms.ferromemories</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>FerroMemories</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${VER}</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
</dict>
</plist>
PLIST

# Pull requests and integration builds only verify the assembled app.
if [ "${1:-}" = "--unsigned" ] || [ "${GITHUB_EVENT_NAME:-}" = "pull_request" ] || [ "${GITHUB_REF:-}" = "refs/heads/develop" ]; then
  echo "==> [4/4] Verified unsigned app resources."
  exit 0
fi

echo "==> [4/4] Code signing dist/FerroMemories.app and plugin runtime..."
DEFAULT_SIGN_ID="Developer ID Application: RYAN MATTHEW HELMS (VARU69VXYA)"
EXPECTED_TEAM_ID="VARU69VXYA"
ENTITLEMENTS="$ROOT/hosts/macos-swiftui/FerroMemories.entitlements"
CLI_RUNTIME="$ROOT/plugin/runtime/ferro-memories-macos-arm64"
CORE_BIN="$CONTENTS/Resources/ferro-memories-core"

if [ ! -f "$ENTITLEMENTS" ]; then
  echo "ERROR: missing entitlements file: $ENTITLEMENTS" >&2
  exit 1
fi

if [ -n "${FERRO_SIGN_IDENTITY:-}" ]; then
  SIGN_ID="$FERRO_SIGN_IDENTITY"
else
  IDENTITIES="$(security find-identity -v -p codesigning 2>&1 || true)"
  if printf '%s\n' "$IDENTITIES" | grep -Fq "\"$DEFAULT_SIGN_ID\""; then
    SIGN_ID="$DEFAULT_SIGN_ID"
  else
    SIGN_ID="$(printf '%s\n' "$IDENTITIES" | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1)"
  fi
  if [ -z "$SIGN_ID" ]; then
    if [ "${GITHUB_ACTIONS:-}" = "true" ] || [ "${CI:-}" = "true" ]; then
      echo "    CI environment without Developer ID certificate; using ad-hoc signing."
      SIGN_ID="-"
    else
      echo "ERROR: no valid Developer ID Application signing identity found in keychain." >&2
      echo "Install \"$DEFAULT_SIGN_ID\" or explicitly set FERRO_SIGN_IDENTITY=- for headless CI." >&2
      exit 1
    fi
  fi
fi

echo "    Signing identity: $SIGN_ID"
if [ "$SIGN_ID" = "-" ]; then
  echo "    WARNING: explicit ad-hoc signing requested (headless CI mode); skipping timestamp and Developer ID assertions."
  codesign --force --options runtime --timestamp=none --identifier ai.helms.ferromemories.core --sign "$SIGN_ID" "$CORE_BIN"
  codesign --force --options runtime --timestamp=none --identifier ai.helms.ferromemories.cli --sign "$SIGN_ID" "$CLI_RUNTIME"
  codesign --force --options runtime --timestamp=none --entitlements "$ENTITLEMENTS" --sign "$SIGN_ID" "$APP"
else
  TEAM_ID="$(printf '%s\n' "$SIGN_ID" | sed -n 's/.*(\([A-Z0-9]*\))/\1/p' | head -n 1)"
  if [ -n "$TEAM_ID" ]; then
    SHARED_DR="designated => (identifier \"ai.helms.ferromemories\" or identifier \"ai.helms.ferromemories.cli\") and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] /* exists */ and certificate leaf[field.1.2.840.113635.100.6.1.13] /* exists */ and certificate leaf[subject.OU] = ${TEAM_ID}"
    codesign --force --options runtime --timestamp --identifier ai.helms.ferromemories.core --sign "$SIGN_ID" "$CORE_BIN"
    codesign --force --options runtime --timestamp --identifier ai.helms.ferromemories.cli -r="$SHARED_DR" --sign "$SIGN_ID" "$CLI_RUNTIME"
    codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" -r="$SHARED_DR" --sign "$SIGN_ID" "$APP"
  else
    codesign --force --options runtime --timestamp --identifier ai.helms.ferromemories.core --sign "$SIGN_ID" "$CORE_BIN"
    codesign --force --options runtime --timestamp --identifier ai.helms.ferromemories.cli --sign "$SIGN_ID" "$CLI_RUNTIME"
    codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$SIGN_ID" "$APP"
  fi
fi

echo "    Verifying signatures..."
codesign --verify --deep --strict --verbose=2 "$APP"
codesign --verify --strict --verbose=2 "$CLI_RUNTIME"
codesign -d -r - "$APP"
codesign -d -r - "$CLI_RUNTIME"

SIGN_INFO="$(codesign -dvv "$APP" 2>&1)"
printf '%s\n' "$SIGN_INFO"

if [ "$SIGN_ID" != "-" ]; then
  if [ "$SIGN_ID" = "$DEFAULT_SIGN_ID" ]; then
    if ! printf '%s\n' "$SIGN_INFO" | grep -Fxq "Authority=$DEFAULT_SIGN_ID"; then
      echo "ERROR: expected Authority=$DEFAULT_SIGN_ID in codesign metadata" >&2
      exit 1
    fi
    if ! printf '%s\n' "$SIGN_INFO" | grep -Fxq "TeamIdentifier=$EXPECTED_TEAM_ID"; then
      echo "ERROR: expected TeamIdentifier=$EXPECTED_TEAM_ID in codesign metadata" >&2
      exit 1
    fi
  else
    if ! printf '%s\n' "$SIGN_INFO" | grep -Eq "^Authority=Developer ID Application:"; then
      echo "ERROR: expected Developer ID Application Authority in codesign metadata" >&2
      exit 1
    fi
    if printf '%s\n' "$SIGN_INFO" | grep -Fxq "TeamIdentifier=not set"; then
      echo "ERROR: TeamIdentifier is not set in codesign metadata" >&2
      exit 1
    fi
  fi
fi

echo "BUNDLED OK: $APP"
ls -lh "$CONTENTS/MacOS/FerroMemories" "$CORE_BIN" "$CLI_RUNTIME"
