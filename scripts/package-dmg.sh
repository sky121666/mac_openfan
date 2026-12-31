#!/bin/bash
set -euo pipefail

# GitHub Releases cannot upload an .app directory. Build architecture-specific
# DMGs so users can mount one and copy the App directly to /Applications.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export COPYFILE_DISABLE=1
VERSION="0.1.0"

./scripts/package-pkg.sh

for arch in arm64 x86_64; do
    SRC="$ROOT/dist/pkg-root-$arch"
    STAGE="$ROOT/dist/dmg-root-$arch"
    DMG="$ROOT/dist/mac_openfan-${VERSION}-$arch.dmg"
    APP_COPY="$ROOT/dist/mac_openfan-$arch.app"

    rm -rf "$STAGE" "$APP_COPY"
    rm -f "$DMG"
    mkdir -p "$STAGE"

    cp -R "$SRC/Applications/mac_openfan.app" "$APP_COPY"
    cp -R "$APP_COPY" "$STAGE/mac_openfan.app"
    cp "$SRC/usr/local/libexec/fancurved" "$STAGE/fancurved"
    cp "$SRC/usr/local/bin/fanctl" "$STAGE/fanctl"
    cp "$SRC/usr/local/libexec/mac_openfan-default.json" "$STAGE/mac_openfan.json"
    cp "$SRC/Library/LaunchDaemons/com.local.mac_openfan.plist" \
        "$STAGE/com.local.mac_openfan.plist"

    cat > "$STAGE/install.sh" <<'INSTALL'
#!/bin/bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Run this installer with sudo: sudo ./install.sh" >&2
    exit 1
fi
HERE="$(cd "$(dirname "$0")" && pwd)"
install -d -m 755 /usr/local/libexec /usr/local/bin /usr/local/etc /Library/LaunchDaemons
install -m 755 "$HERE/fancurved" /usr/local/libexec/fancurved
install -m 755 "$HERE/fanctl" /usr/local/bin/fanctl
if [[ ! -f /usr/local/etc/mac_openfan.json ]]; then
    install -m 644 "$HERE/mac_openfan.json" /usr/local/etc/mac_openfan.json
fi
install -m 644 "$HERE/com.local.mac_openfan.plist" \
    /Library/LaunchDaemons/com.local.mac_openfan.plist
rm -rf /Applications/mac_openfan.app
cp -R "$HERE/mac_openfan.app" /Applications/mac_openfan.app

launchctl bootout system/com.local.mac_openfan 2>/dev/null || true
launchctl enable system/com.local.mac_openfan
if ! launchctl bootstrap system /Library/LaunchDaemons/com.local.mac_openfan.plist; then
    sleep 1
    launchctl bootstrap system /Library/LaunchDaemons/com.local.mac_openfan.plist
fi
xattr -dr com.apple.quarantine /Applications/mac_openfan.app \
    /usr/local/libexec/fancurved /usr/local/bin/fanctl 2>/dev/null || true

read -r CONSOLE_USER CONSOLE_UID < <(stat -f '%Su %u' /dev/console 2>/dev/null || echo " ")
if [[ -n "${CONSOLE_USER:-}" && "$CONSOLE_USER" != "root" ]]; then
    launchctl asuser "$CONSOLE_UID" sudo -u "$CONSOLE_USER" \
        open /Applications/mac_openfan.app >/dev/null 2>&1 || true
fi
echo "mac_openfan installed."
INSTALL
    chmod 755 "$STAGE/install.sh"

    hdiutil create -volname "mac_openfan-$arch" -srcfolder "$STAGE" \
        -format UDZO -ov "$DMG" >/dev/null
    hdiutil imageinfo "$DMG" | grep -E 'format:|size:'
    echo "built: $DMG"
done

rm -f "$ROOT/dist/mac_openfan-${VERSION}-arm64.pkg" \
    "$ROOT/dist/mac_openfan-${VERSION}-x86_64.pkg" \
    "$ROOT/dist/mac_openfan-${VERSION}.pkg"
