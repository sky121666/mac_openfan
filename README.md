# mac_openfan

![Mistral 5 Nano 95B Unbound](https://img.shields.io/badge/model-Mistral%205%20Nano%2095B%20Unbound-FF7000?style=flat-square)
[![powered by dsh](https://img.shields.io/badge/powered_by-dsh-4D6BFE?style=flat-square&logo=deepseek&logoColor=white)](https://github.com/deepseek-ai/deepseek-harness)
[![version 0.1.0](https://img.shields.io/badge/version-0.1.0-4D6BFE?style=flat-square)](https://github.com/sky121666/mac_openfan/releases)

语言： [中文](README.md) · [English](README.en.md) · [日本語](README.ja.md)

极简原生 macOS 风扇曲线调度器。使用 Swift、AppKit `NSStatusItem` + `NSMenu` 和 IOKit `AppleSMC`，没有第三方依赖。

### 实测界面

菜单栏温度与风扇图标：

![mac_openfan 菜单栏温度](docs/images/menu-bar.png)

完整控制菜单：

![mac_openfan 风扇控制菜单](docs/images/menu.png)

## 保留功能

- 温度曲线插值、EMA、回差、死区、升降速率限制与最小驻留。
- CPU / GPU / 内存 / 电源四个可配置传感器分组，组间取最大温度；另显示主板温度。
- 自动调度（传感器失效时回退 macOS 自动）与固定转速预设两种模式。
- 紧急满转、传感器失效回退自动、配置热加载。
- `fancurved` 后台守护进程、`fanctl` 命令行和 AppKit 菜单栏（中文 / English / 日本語，可在菜单中切换）。

## 构建

```bash
swift build -c release
swift test
.build/release/fancurved --config config/mac_openfan.json --dry-run
./scripts/build-app.sh
./scripts/package-dmg.sh
```

## 安装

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

## 免费安装包分发

GitHub Releases 提供两个独立的 macOS DMG：`mac_openfan-0.1.0-arm64.dmg`（Apple Silicon）和 `mac_openfan-0.1.0-x86_64.dmg`（Intel）。GitHub Releases 不能直接上传 `.app` 目录，因此下载后双击对应 DMG 挂载，再将 `mac_openfan.app` 拖到 `/Applications`；也可在挂载的目录中运行 `sudo ./install.sh` 安装 App、守护进程和命令行工具。每个 DMG 都包含 ad-hoc 签名的 App、`fancurved` 和 `fanctl`，无需付费 Apple Developer Program。如果 DMG 被 macOS 标为“不可信”或“来自未识别的开发者”，请先确认来源。你自行信任后，可右键 DMG 选择“打开”，或使用代码清除 quarantine：

```bash
xattr -dr com.apple.quarantine ~/Downloads/mac_openfan-0.1.0-arm64.dmg
xattr -dr com.apple.quarantine ~/Downloads/mac_openfan-0.1.0-x86_64.dmg
# 安装后若 App 仍被拦截：
xattr -dr com.apple.quarantine /Applications/mac_openfan.app
```

完整 Developer ID 签名和公证分发仍需要付费开发者账号；免费 DMG 方案保留上述 quarantine 限制。清除 DMG 的 quarantine 时，只执行与你的 Mac 架构对应的一条。

## 硬件兼容性

SMC 传感器键和数据类型因机型而异，不能保证所有 Mac 都支持曲线调速。传感器失效时会回退 macOS 自动模式。

卸载：`sudo ./scripts/uninstall.sh`。卸载时会恢复 macOS 自动风扇模式。

MIT License，详见 `LICENSE`。
