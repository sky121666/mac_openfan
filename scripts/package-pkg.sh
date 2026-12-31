#!/bin/bash
set -euo pipefail

# Build a single macOS Installer package; GitHub Releases cannot upload an .app directory.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export COPYFILE_DISABLE=1

VERSION="0.1.0"
PKG_NAME="mac_openfan-${VERSION}.pkg"
PAYLOAD="$ROOT/dist/pkg-root"
SCRIPTS="$ROOT/dist/pkg-scripts"
PKG="$ROOT/dist/$PKG_NAME"

swift build -c release
./scripts/build-app.sh

strip -x .build/release/fancurved .build/release/fanctl
codesign --force --sign - .build/release/fancurved
codesign --force --sign - .build/release/fanctl

rm -rf "$PAYLOAD" "$SCRIPTS" "$PKG" "$ROOT/dist/pkg-check"
mkdir -p "$PAYLOAD/Applications" "$PAYLOAD/usr/local/libexec" \
    "$PAYLOAD/usr/local/bin" "$PAYLOAD/Library/LaunchDaemons" "$SCRIPTS"

cp -R "$ROOT/dist/mac_openfan.app" "$PAYLOAD/Applications/mac_openfan.app"
install -m 755 .build/release/fancurved "$PAYLOAD/usr/local/libexec/fancurved"
install -m 755 .build/release/fanctl "$PAYLOAD/usr/local/bin/fanctl"
install -m 644 config/mac_openfan.json "$PAYLOAD/usr/local/libexec/mac_openfan-default.json"
install -m 644 LaunchDaemons/com.local.mac_openfan.plist \
    "$PAYLOAD/Library/LaunchDaemons/com.local.mac_openfan.plist"

cat > "$SCRIPTS/postinstall" <<'POSTINSTALL'
#!/bin/bash
set -euo pipefail

# Keep an existing configuration on upgrade; create it only on a fresh install.
if [[ ! -f /usr/local/etc/mac_openfan.json ]]; then
    install -m 644 /usr/local/libexec/mac_openfan-default.json /usr/local/etc/mac_openfan.json
fi

launchctl bootout system/com.local.mac_openfan 2>/dev/null || true
launchctl enable system/com.local.mac_openfan
if ! launchctl bootstrap system /Library/LaunchDaemons/com.local.mac_openfan.plist; then
    sleep 1
    launchctl bootstrap system /Library/LaunchDaemons/com.local.mac_openfan.plist
fi

# The package was ad-hoc signed; clear download quarantine after the user installs it.
xattr -dr com.apple.quarantine /Applications/mac_openfan.app \
    /usr/local/libexec/fancurved /usr/local/bin/fanctl 2>/dev/null || true

read -r CONSOLE_USER CONSOLE_UID < <(stat -f '%Su %u' /dev/console 2>/dev/null || echo " ")
if [[ -n "${CONSOLE_USER:-}" && "$CONSOLE_USER" != "root" ]]; then
    launchctl asuser "$CONSOLE_UID" sudo -u "$CONSOLE_USER" \
        open /Applications/mac_openfan.app >/dev/null 2>&1 || true
fi
POSTINSTALL
chmod 755 "$SCRIPTS/postinstall"
find "$PAYLOAD" "$SCRIPTS" -name '._*' -delete

pkgbuild --root "$PAYLOAD" --scripts "$SCRIPTS" \
    --filter '.*\._.*' \
    --identifier com.local.mac_openfan --version "$VERSION" \
    --install-location / --ownership recommended "$PKG"

pkgutil --expand-full "$PKG" "$ROOT/dist/pkg-check"
echo "built: $PKG"
