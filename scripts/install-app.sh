#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
./scripts/build-app.sh
DEST="/Applications/mac_openfan.app"
pkill -x mac_openfan 2>/dev/null || true
rm -rf "$DEST"
cp -R "$ROOT/dist/mac_openfan.app" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
rm -f /tmp/mac_openfan-app.log
if ! open "$DEST" >/dev/null 2>&1; then
    nohup "$DEST/Contents/MacOS/mac_openfan" >/dev/null 2>&1 &
fi
echo "installed: $DEST"
