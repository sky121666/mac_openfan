#!/bin/bash
set -euo pipefail

# Install fancurved as a root LaunchDaemon.

if [[ $EUID -ne 0 ]]; then
    echo "install.sh must run as root: sudo ./scripts/install.sh" >&2
    exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DAEMON_BIN="$ROOT/.build/release/fancurved"
CLI_BIN="$ROOT/.build/release/fanctl"
CONFIG_DEST="/usr/local/etc/mac_openfan.json"
PLIST_DEST="/Library/LaunchDaemons/com.local.mac_openfan.plist"

if [[ ! -x "$DAEMON_BIN" || ! -x "$CLI_BIN" ]]; then
    echo "release binaries not found; run: swift build -c release" >&2
    exit 1
fi

# Macs Fan Control and fancurved both write the same SMC keys. Quit MFC first.
read -r CONSOLE_USER CONSOLE_UID < <(stat -f '%Su %u' /dev/console 2>/dev/null || echo " ")
if [[ -n "$CONSOLE_USER" && "$CONSOLE_USER" != "root" ]]; then
    launchctl asuser "$CONSOLE_UID" sudo -u "$CONSOLE_USER" \
        osascript -e 'tell application "Macs Fan Control" to quit' >/dev/null 2>&1 || true
fi
sleep 1

install -d -m 755 /usr/local/libexec /usr/local/bin /usr/local/etc
install -m 755 "$DAEMON_BIN" /usr/local/libexec/fancurved
install -m 755 "$CLI_BIN" /usr/local/bin/fanctl

if [[ -f "$CONFIG_DEST" ]]; then
    echo "keeping existing $CONFIG_DEST"
elif [[ -f /usr/local/etc/fancurve.json ]]; then
    install -m 644 /usr/local/etc/fancurve.json "$CONFIG_DEST"
    echo "migrated /usr/local/etc/fancurve.json to $CONFIG_DEST"
else
    install -m 644 "$ROOT/config/mac_openfan.json" "$CONFIG_DEST"
fi

install -m 644 "$ROOT/LaunchDaemons/com.local.mac_openfan.plist" "$PLIST_DEST"

launchctl bootout system/com.local.fancurve 2>/dev/null || true
launchctl bootout system/com.local.mac_openfan 2>/dev/null || true
launchctl disable system/com.local.fancurve 2>/dev/null || true
launchctl enable system/com.local.mac_openfan 2>/dev/null || true
rm -f /Library/LaunchDaemons/com.local.fancurve.plist /var/run/fancurve.sock
rm -f /var/log/mac_openfan.log
if ! launchctl bootstrap system "$PLIST_DEST"; then
    sleep 1
    launchctl bootstrap system "$PLIST_DEST"
fi

started=0
for _ in $(seq 1 12); do
    if launchctl print system/com.local.mac_openfan 2>/dev/null | grep -q "state = running"; then
        started=1
        break
    fi
    sleep 1
done

if [[ "$started" -eq 1 ]]; then
    echo "fancurved installed and started."
    echo "status: fanctl status"
else
    echo "fancurved failed to start; check launchctl print system/com.local.mac_openfan" >&2
    exit 1
fi
