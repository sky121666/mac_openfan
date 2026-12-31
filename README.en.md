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
./scripts/package-pkg.sh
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

GitHub Releases provides the directly installable `mac_openfan-0.1.0.pkg` macOS Installer package. Its ad-hoc signed App, `fancurved`, and `fanctl` are universal binaries containing both Intel x86_64 and Apple Silicon arm64 slices, so no architecture-specific download is needed. No paid Apple Developer Program is required. Download it and double-click the pkg to install. If macOS marks the pkg as “untrusted” or “from an unidentified developer”, confirm its source first. If you trust it yourself, right-click the pkg and choose “Open”, or clear the quarantine with code:

```bash
xattr -dr com.apple.quarantine ~/Downloads/mac_openfan-0.1.0.pkg
# If the App is still blocked after installation:
xattr -dr com.apple.quarantine /Applications/mac_openfan.app
```

Full Developer ID signing and notarization still require a paid developer account; the free pkg option retains the quarantine limitation above.

## Hardware compatibility

SMC sensor keys and data types vary by Mac model. Universal curve control cannot be guaranteed; failed sensors fall back to macOS automatic mode.

Uninstall with `sudo ./scripts/uninstall.sh`. Uninstalling restores macOS automatic fan mode.

MIT License; see `LICENSE`.
