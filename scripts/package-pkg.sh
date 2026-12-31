#!/bin/bash
set -euo pipefail

# Build a single macOS Installer package; GitHub Releases cannot upload an .app directory.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export COPYFILE_DISABLE=1

VERSION="0.1.0"
PKG_NAME="mac_openfan-${VERSION}.pkg"
ARM_BUILD="$ROOT/dist/build-arm64"
X86_BUILD="$ROOT/dist/build-x86_64"
UNIVERSAL="$ROOT/dist/universal"
PAYLOAD="$ROOT/dist/pkg-root"
SCRIPTS="$ROOT/dist/pkg-scripts"
PKG="$ROOT/dist/$PKG_NAME"

rm -rf "$ARM_BUILD" "$X86_BUILD" "$UNIVERSAL" \
    "$PAYLOAD" "$SCRIPTS" "$PKG" "$ROOT/dist/pkg-check"
mkdir -p "$UNIVERSAL"

# Build both slices explicitly so the same pkg works on Intel and Apple Silicon.
swift build -c release --triple arm64-apple-macosx13.0 --scratch-path "$ARM_BUILD"
swift build -c release --triple x86_64-apple-macosx13.0 --scratch-path "$X86_BUILD"

for tool in fancurved fanctl mac_openfan; do
    strip -x "$ARM_BUILD/release/$tool" "$X86_BUILD/release/$tool"
    lipo -create -output "$UNIVERSAL/$tool" \
        "$ARM_BUILD/release/$tool" "$X86_BUILD/release/$tool"
done

MAC_OPENFAN_SKIP_BUILD=1 MAC_OPENFAN_BINARY="$UNIVERSAL/mac_openfan" \
    ./scripts/build-app.sh
codesign --force --sign - "$UNIVERSAL/fancurved"
codesign --force --sign - "$UNIVERSAL/fanctl"

mkdir -p "$PAYLOAD/Applications" "$PAYLOAD/usr/local/libexec" \
    "$PAYLOAD/usr/local/bin" "$PAYLOAD/Library/LaunchDaemons" "$SCRIPTS"

cp -R "$ROOT/dist/mac_openfan.app" "$PAYLOAD/Applications/mac_openfan.app"
install -m 755 "$UNIVERSAL/fancurved" "$PAYLOAD/usr/local/libexec/fancurved"
install -m 755 "$UNIVERSAL/fanctl" "$PAYLOAD/usr/local/bin/fanctl"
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
