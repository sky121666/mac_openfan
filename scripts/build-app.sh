#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

swift build -c release --product mac_openfan \
    -Xswiftc -Osize \
    -Xlinker -dead_strip
APP="$ROOT/dist/mac_openfan.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp ".build/release/mac_openfan" "$APP/Contents/MacOS/mac_openfan"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>mac_openfan</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.mac_openfan.app</string>
    <key>CFBundleName</key>
    <string>mac_openfan</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

plutil -lint "$APP/Contents/Info.plist" >/dev/null
strip -x "$APP/Contents/MacOS/mac_openfan"
codesign --force --deep --sign - "$APP"
echo "built: $APP"
du -sh "$APP"
