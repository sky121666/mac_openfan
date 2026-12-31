#!/bin/bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "uninstall.sh must run as root: sudo ./scripts/uninstall.sh" >&2
    exit 1
fi

CONFIG_DEST=/usr/local/etc/mac_openfan.json
if [[ -f "$CONFIG_DEST" ]]; then
    CONFIG="$CONFIG_DEST"
elif [[ -f /usr/local/etc/fancurve.json ]]; then
    CONFIG=/usr/local/etc/fancurve.json
else
    CONFIG=""
fi

if [[ -x /usr/local/bin/fanctl ]]; then
    if [[ -n "$CONFIG" ]]; then
        /usr/local/bin/fanctl --config "$CONFIG" auto >/dev/null 2>&1 || true
    else
        /usr/local/bin/fanctl auto >/dev/null 2>&1 || true
    fi
fi

launchctl bootout system/com.local.mac_openfan 2>/dev/null || true
launchctl bootout system/com.local.fancurve 2>/dev/null || true
launchctl disable system/com.local.mac_openfan 2>/dev/null || true
launchctl disable system/com.local.fancurve 2>/dev/null || true

# Best-effort final restore in case the daemon was already gone.
if [[ -x /usr/local/bin/fanctl ]]; then
    if [[ -n "$CONFIG" ]]; then
        /usr/local/bin/fanctl --config "$CONFIG" auto >/dev/null 2>&1 || true
    else
        /usr/local/bin/fanctl auto >/dev/null 2>&1 || true
    fi
fi

rm -f /Library/LaunchDaemons/com.local.mac_openfan.plist
rm -f /Library/LaunchDaemons/com.local.fancurve.plist
rm -f /usr/local/libexec/fancurved
rm -f /usr/local/bin/fanctl
rm -f /var/run/mac_openfan.sock
rm -f /var/run/fancurve.sock
rm -f /var/log/mac_openfan.log
rm -f /tmp/mac_openfan-app.log
echo "fancurved removed; fan control returned to macOS automatic mode."
