#!/usr/bin/env bash
set -euo pipefail

# Build CamOps.app (Apple Silicon, macOS 13+)
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="CamOps"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/$APP_NAME.app"
BIN="$BUILD_DIR/$APP_NAME"

mkdir -p "$BUILD_DIR"
rm -rf "$APP"

echo "[*] Compiling..."
swiftc -O -parse-as-library -target arm64-apple-macos13.0 -o "$BIN" "$ROOT/src/CamOpsApp.swift"

echo "[*] Creating app bundle..."
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
chmod +x "$APP/Contents/MacOS/$APP_NAME"

# Icon (optional)
if [ -f "$ROOT/assets/AppIcon.icns" ]; then
  cp "$ROOT/assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

cat > "$APP/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>CamOps</string>
  <key>CFBundleDisplayName</key><string>CamOps</string>
  <key>CFBundleIdentifier</key><string>com.mbarkfoudda.camops</string>
  <key>CFBundleVersion</key><string>1.2</string>
  <key>CFBundleShortVersionString</key><string>1.2</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>CamOps</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>CamOps needs local network access to discover IP cameras and devices.</string>
</dict>
</plist>
PLIST

echo "[*] Ad-hoc signing..."
codesign --force --deep --sign - "$APP" || true

echo "[+] Built: $APP"
echo "Run: open \"$APP\""
