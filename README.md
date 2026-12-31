# mac_openfan

[![DeepSeek model](https://img.shields.io/badge/model-DeepSeek-4D6BFE?style=flat-square&logo=deepseek&logoColor=white)](https://www.deepseek.com)
[![powered by dsh](https://img.shields.io/badge/powered_by-dsh-4D6BFE?style=flat-square&logo=deepseek&logoColor=white)](https://github.com/deepseek-ai/deepseek-harness)
[![version 0.1.0](https://img.shields.io/badge/version-0.1.0-4D6BFE?style=flat-square)](https://github.com/sky121666/mac_openfan/releases)

极简原生 macOS 风扇曲线调度器。使用 Swift、AppKit `NSStatusItem` + `NSMenu` 和 IOKit `AppleSMC`，没有第三方依赖。

## 中文

### 保留功能

- 温度曲线插值、EMA、回差、死区、升降速率限制与最小驻留。
- CPU / GPU / 内存 / 电源四个可配置传感器分组，组间取最大温度；另显示主板温度。
- 自动调度（传感器失效时回退 macOS 自动）与固定转速预设两种模式。
- 紧急满转、传感器失效回退自动、配置热加载。
- `fancurved` 后台守护进程、`fanctl` 命令行和 AppKit 菜单栏（中文 / English / 日本語，可在菜单中切换）。

### 构建

```bash
swift build -c release
swift test
.build/release/fancurved --config config/mac_openfan.json --dry-run
./scripts/build-app.sh
```

### 安装

```bash
sudo ./scripts/install.sh
./scripts/install-app.sh
```

默认配置为 `/usr/local/etc/mac_openfan.json`，Socket 为 `/var/run/mac_openfan.sock`。

```bash
fanctl status
fanctl sensors
fanctl auto
fanctl fixed 3000
```

### 免费预编译分发

GitHub Releases 提供 ad-hoc 签名的 App、`fancurved` 和 `fanctl`，无需付费 Apple Developer Program。如果下载的安装包被 macOS 标为“不可信”或“来自未识别的开发者”，请先确认来源。你自行信任后，可右键 App 选择“打开”，或使用代码清除 quarantine：

```bash
xattr -dr com.apple.quarantine /Applications/mac_openfan.app
```

完整 Developer ID 签名和公证分发仍需要付费开发者账号；免费预编译方案保留上述 quarantine 限制。

### 硬件兼容性

SMC 传感器键和数据类型因机型而异，不能保证所有 Mac 都支持曲线调速。传感器失效时会回退 macOS 自动模式。

卸载：`sudo ./scripts/uninstall.sh`。卸载时会恢复 macOS 自动风扇模式。

MIT License，详见 `LICENSE`。

## English

A minimal native macOS fan-curve scheduler written in Swift. It uses AppKit `NSStatusItem` + `NSMenu` and IOKit `AppleSMC`, with no third-party dependencies.

### Features

- Temperature interpolation, EMA smoothing, hysteresis, dead zones, rate limits, and minimum dwell time.
- Configurable CPU / GPU / memory / power sensor groups; the hottest group is used, with motherboard temperature also displayed.
- Automatic scheduling with fallback to macOS automatic mode, plus fixed-RPM presets.
- Emergency full speed, sensor-failure fallback, and hot configuration reload.
- The `fancurved` background daemon, `fanctl` CLI, and an AppKit menu bar supporting Chinese / English / 日本語.

### Build

```bash
swift build -c release
swift test
.build/release/fancurved --config config/mac_openfan.json --dry-run
./scripts/build-app.sh
```

### Install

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

### Free prebuilt distribution

GitHub Releases provides ad-hoc signed App, `fancurved`, and `fanctl` binaries without a paid Apple Developer Program. If macOS marks the downloaded package as “untrusted” or “from an unidentified developer”, confirm its source first. If you trust it yourself, right-click the App and choose “Open”, or clear the quarantine with code:

```bash
xattr -dr com.apple.quarantine /Applications/mac_openfan.app
```

Full Developer ID signing and notarization still require a paid developer account; the free prebuilt option retains the quarantine limitation above.

### Hardware compatibility

SMC sensor keys and data types vary by Mac model. Universal curve control cannot be guaranteed; failed sensors fall back to macOS automatic mode.

Uninstall with `sudo ./scripts/uninstall.sh`. Uninstalling restores macOS automatic fan mode.

MIT License; see `LICENSE`.

## 日本語

Swift で書かれた最小構成の macOS ファンカーブスケジューラーです。AppKit の `NSStatusItem` + `NSMenu` と IOKit の `AppleSMC` を使用し、第三者依存はありません。

### 機能

- 温度補間、EMA 平滑化、ヒステリシス、デッドゾーン、レート制限、最低滞留時間に対応。
- CPU / GPU / メモリ / 電源の設定可能なセンサーグループ。最も高温のグループを使用し、マザーボード温度も表示。
- センサー障害時に macOS 自動モードへ復帰する自動スケジューリングと、固定回転数プリセット。
- 緊急フルスピード、センサー障害時の自動復帰、設定のホットリロード。
- `fancurved` バックグラウンドデーモン、`fanctl` CLI、中国語 / English / 日本語に対応した AppKit メニューバー。

### ビルド

```bash
swift build -c release
swift test
.build/release/fancurved --config config/mac_openfan.json --dry-run
./scripts/build-app.sh
```

### インストール

```bash
sudo ./scripts/install.sh
./scripts/install-app.sh
```

デフォルト設定: `/usr/local/etc/mac_openfan.json`。Socket: `/var/run/mac_openfan.sock`。

```bash
fanctl status
fanctl sensors
fanctl auto
fanctl fixed 3000
```

### 無料の事前ビルド配布

GitHub Releases で ad-hoc 署名済みの App、`fancurved`、`fanctl` を配布します。有料の Apple Developer Program は不要です。ダウンロードしたインストールパッケージが macOS から「信頼できない」または「未確認の開発者から」表示された場合は、まず出所を確認してください。自分で信頼する場合は、App を右クリックして「開く」を選択するか、次のコードで quarantine を解除します。

```bash
xattr -dr com.apple.quarantine /Applications/mac_openfan.app
```

完全な Developer ID 署名と公証には有料の開発者アカウントが必要です。無料の事前ビルド配布では上記の quarantine 制限が残ります。

### ハードウェア互換性

SMC センサーキーとデータ型は Mac の機種によって異なります。すべての Mac でカーブ制御を保証するものではありません。センサー障害時は macOS の自動モードに復帰します。

アンインストール: `sudo ./scripts/uninstall.sh`。アンインストール時は macOS の自動ファンモードに復帰します。

MIT License。詳細は `LICENSE` を参照してください。
