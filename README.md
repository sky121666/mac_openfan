# mac_openfan

极简原生 macOS 风扇曲线调度器。使用 Swift、AppKit `NSStatusItem` + `NSMenu` 和 IOKit `AppleSMC`，没有第三方依赖。

## 保留功能

- 温度曲线插值、EMA、回差、死区、升降速率限制与最小驻留。
- CPU / GPU / 内存 / 电源四个可配置传感器分组，组间取最大温度；另显示主板温度。
- 自动调度（使用温度曲线，传感器失效时回退 macOS 自动）与固定转速预设两种模式。
- 紧急满转、传感器失效回退自动、配置热加载。
- `fancurved` 后台守护进程、`fanctl` 命令行和 AppKit 菜单栏（中文 / English / 日本語，可在菜单中切换）。

## 构建

```bash
swift build -c release
swift test
.build/release/fancurved --config config/mac_openfan.json --dry-run
./scripts/build-app.sh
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

卸载：`sudo ./scripts/uninstall.sh`。卸载时会恢复 macOS 自动风扇模式。

## 预编译分发（免费）

GitHub Releases 提供 ad-hoc 签名的 App、`fancurved` 和 `fanctl`，无需付费 Apple Developer Program。下载后若 Gatekeeper 拦截，可右键 App 选择“打开”，或执行：

```bash
xattr -dr com.apple.quarantine /Applications/mac_openfan.app
```

完整 Developer ID 签名和公证分发仍需要付费开发者账号；免费预编译方案保留上述 quarantine 限制。

## 硬件兼容性

SMC 传感器键和数据类型因机型而异，不能保证所有 Mac 都支持曲线调速。传感器失效时会回退 macOS 自动模式。
