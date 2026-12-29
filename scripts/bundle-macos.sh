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
  sed 's|<FERRO_UI_ROOT>|/Users/ryan/GitHub/helms-ai/ferro-ui|g' "$ROOT/plugger.lock.example" > "$ROOT/plugger.lock"
fi
"$FERRO_COMPILER" build --plugger "$ROOT/plugger.lock" --target macos-arm64 "$ROOT/src/app/main.ferro" -o "$ROOT/.build/ferro-memories-core"

echo "==> [2/4] Building SwiftUI 6 app + 1:1 AI-native CLI/MCP (release)..."
swift build -c release --package-path "$PKG"

echo "==> [3/4] Assembling dist/FerroMemories.app..."
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"

cp "$PKG/.build/release/FerroMemories" "$CONTENTS/MacOS/FerroMemories"
cp "$ROOT/.build/ferro-memories-core" "$CONTENTS/Resources/ferro-memories-core"
cp "$ROOT/branding/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
if [ -d "$PKG/.build/release/FerroMemories_FerroMemories.bundle" ]; then
  cp -R "$PKG/.build/release/FerroMemories_FerroMemories.bundle" "$CONTENTS/Resources/"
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

echo "==> [4/4] Ad-hoc signing dist/FerroMemories.app..."
codesign --force --deep --sign - "$APP" >/dev/null
echo "BUNDLED OK: $APP"
ls -lh "$CONTENTS/MacOS/FerroMemories" "$CONTENTS/Resources/ferro-memories-core" "$ROOT/plugin/runtime/ferro-memories-macos-arm64"
