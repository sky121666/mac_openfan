# mac_openfan

![Mistral 5 Nano 95B Unbound](https://img.shields.io/badge/model-Mistral%205%20Nano%2095B%20Unbound-FF7000?style=flat-square)
[![powered by dsh](https://img.shields.io/badge/powered_by-dsh-4D6BFE?style=flat-square&logo=deepseek&logoColor=white)](https://github.com/deepseek-ai/deepseek-harness)
[![version 0.1.0](https://img.shields.io/badge/version-0.1.0-4D6BFE?style=flat-square)](https://github.com/sky121666/mac_openfan/releases)

Language: [中文](README.md) · [English](README.en.md) · [日本語](README.ja.md)

A minimal native macOS fan-curve scheduler written in Swift. It uses AppKit `NSStatusItem` + `NSMenu` and IOKit `AppleSMC`, with no third-party dependencies.

## Actual interface

Menu bar temperature and fan icon:

![mac_openfan menu bar temperature](docs/images/menu-bar.png)

Full fan control menu:

![mac_openfan fan control menu](docs/images/menu.png)

## Features

- Temperature interpolation, EMA smoothing, hysteresis, dead zones, rate limits, and minimum dwell time.
- Configurable CPU / GPU / memory / power sensor groups; the hottest group is used, with motherboard temperature also displayed.
- Automatic scheduling with fallback to macOS automatic mode, plus fixed-RPM presets.
- Emergency full speed, sensor-failure fallback, and hot configuration reload.
- The `fancurved` background daemon, `fanctl` CLI, and an AppKit menu bar supporting Chinese / English / 日本語.

## Build

```bash
swift build -c release
swift test
.build/release/fancurved --config config/mac_openfan.json --dry-run
./scripts/build-app.sh
./scripts/package-dmg.sh
```

## Install

```bash
sudo ./scripts/install.sh
./scripts/install-app.sh
```

Default configuration: `/usr/local/etc/mac_openfan.json`. Socket: `/var/run/mac_openfan.sock`.

```bash
fanctl status
fanctl sensors
fanctl auto
fanctl fixed 3000
```

## Free installer distribution

GitHub Releases provides two separate macOS DMGs: `mac_openfan-0.1.0-arm64.dmg` for Apple Silicon and `mac_openfan-0.1.0-x86_64.dmg` for Intel Macs. GitHub Releases cannot upload an `.app` directory directly, so double-click the appropriate DMG to mount it, then drag `mac_openfan.app` to `/Applications`. You can also run `sudo ./install.sh` inside the mounted volume to install the App, daemon, and CLI. Each DMG contains the ad-hoc signed App, `fancurved`, and `fanctl`, without a paid Apple Developer Program. If macOS marks the DMG as “untrusted” or “from an unidentified developer”, confirm its source first. If you trust it yourself, right-click the DMG and choose “Open”, or clear the quarantine with code:

```bash
xattr -dr com.apple.quarantine ~/Downloads/mac_openfan-0.1.0-arm64.dmg
xattr -dr com.apple.quarantine ~/Downloads/mac_openfan-0.1.0-x86_64.dmg
# If the App is still blocked after installation:
xattr -dr com.apple.quarantine /Applications/mac_openfan.app
```

Full Developer ID signing and notarization still require a paid developer account; the free DMG option retains the quarantine limitation above. When clearing the DMG quarantine, run only the xattr command matching your Mac architecture.

## Hardware compatibility

SMC sensor keys and data types vary by Mac model. Universal curve control cannot be guaranteed; failed sensors fall back to macOS automatic mode.

Uninstall with `sudo ./scripts/uninstall.sh`. Uninstalling restores macOS automatic fan mode.

MIT License; see `LICENSE`.
