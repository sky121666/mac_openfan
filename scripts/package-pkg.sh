#!/bin/bash
set -euo pipefail

# Build separate Intel and Apple Silicon Installer packages.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export COPYFILE_DISABLE=1

VERSION="0.1.0"
ARM_BUILD="$ROOT/dist/build-arm64"
X86_BUILD="$ROOT/dist/build-x86_64"
UNIVERSAL="$ROOT/dist/universal"
SCRIPTS="$ROOT/dist/pkg-scripts"

rm -rf "$ARM_BUILD" "$X86_BUILD" "$UNIVERSAL" "$SCRIPTS" \
    "$ROOT/dist/pkg-root" "$ROOT/dist/pkg-check" \
    "$ROOT/dist/pkg-root-arm64" "$ROOT/dist/pkg-root-x86_64" \
    "$ROOT/dist/pkg-check-arm64" "$ROOT/dist/pkg-check-x86_64" \
    "$ROOT/dist/mac_openfan-${VERSION}-arm64.pkg" \
    "$ROOT/dist/mac_openfan-${VERSION}-x86_64.pkg" \
    "$ROOT/dist/mac_openfan-${VERSION}.pkg"
mkdir -p "$UNIVERSAL" "$SCRIPTS"

# Build thin binaries for both architectures explicitly.
swift build -c release --triple arm64-apple-macosx13.0 --scratch-path "$ARM_BUILD"
swift build -c release --triple x86_64-apple-macosx13.0 --scratch-path "$X86_BUILD"
for tool in fancurved fanctl mac_openfan; do
    strip -x "$ARM_BUILD/release/$tool" "$X86_BUILD/release/$tool"
done

# build-app.sh supplies the App bundle template; each package replaces its
# executable with the thin binary for the selected architecture.
lipo -create -output "$UNIVERSAL/mac_openfan" \
    "$ARM_BUILD/release/mac_openfan" "$X86_BUILD/release/mac_openfan"
MAC_OPENFAN_SKIP_BUILD=1 MAC_OPENFAN_BINARY="$UNIVERSAL/mac_openfan" \
    ./scripts/build-app.sh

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

for arch in arm64 x86_64; do
    if [[ "$arch" == "arm64" ]]; then
        BUILD_DIR="$ARM_BUILD"
    else
        BUILD_DIR="$X86_BUILD"
    fi
    PAYLOAD="$ROOT/dist/pkg-root-$arch"
    CHECK_DIR="$ROOT/dist/pkg-check-$arch"
    PKG="$ROOT/dist/mac_openfan-${VERSION}-$arch.pkg"

    rm -rf "$PAYLOAD" "$CHECK_DIR" "$PKG"
    mkdir -p "$PAYLOAD/Applications" "$PAYLOAD/usr/local/libexec" \
        "$PAYLOAD/usr/local/bin" "$PAYLOAD/Library/LaunchDaemons"

    cp -R "$ROOT/dist/mac_openfan.app" "$PAYLOAD/Applications/mac_openfan.app"
    cp "$BUILD_DIR/release/mac_openfan" \
        "$PAYLOAD/Applications/mac_openfan.app/Contents/MacOS/mac_openfan"
    codesign --force --deep --sign - "$PAYLOAD/Applications/mac_openfan.app"

    install -m 755 "$BUILD_DIR/release/fancurved" "$PAYLOAD/usr/local/libexec/fancurved"
    install -m 755 "$BUILD_DIR/release/fanctl" "$PAYLOAD/usr/local/bin/fanctl"
    codesign --force --sign - "$PAYLOAD/usr/local/libexec/fancurved"
    codesign --force --sign - "$PAYLOAD/usr/local/bin/fanctl"
    install -m 644 config/mac_openfan.json "$PAYLOAD/usr/local/libexec/mac_openfan-default.json"
    install -m 644 LaunchDaemons/com.local.mac_openfan.plist \
        "$PAYLOAD/Library/LaunchDaemons/com.local.mac_openfan.plist"

    find "$PAYLOAD" "$SCRIPTS" -name '._*' -delete
    pkgbuild --root "$PAYLOAD" --scripts "$SCRIPTS" \
        --filter '.*\._.*' \
        --identifier com.local.mac_openfan --version "$VERSION" \
        --install-location / --ownership recommended "$PKG"
    pkgutil --expand-full "$PKG" "$CHECK_DIR"
    echo "built: $PKG"
done
