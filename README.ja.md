# mac_openfan

![Mistral 5 Nano 95B Unbound](https://img.shields.io/badge/model-Mistral%205%20Nano%2095B%20Unbound-FF7000?style=flat-square)
[![powered by dsh](https://img.shields.io/badge/powered_by-dsh-4D6BFE?style=flat-square&logo=deepseek&logoColor=white)](https://github.com/deepseek-ai/deepseek-harness)
[![version 0.1.0](https://img.shields.io/badge/version-0.1.0-4D6BFE?style=flat-square)](https://github.com/sky121666/mac_openfan/releases)

言語: [中文](README.md) · [English](README.en.md) · [日本語](README.ja.md)

Swift で書かれた最小構成の macOS ファンカーブスケジューラーです。AppKit の `NSStatusItem` + `NSMenu` と IOKit の `AppleSMC` を使用し、第三者依存はありません。

## 実際の画面

メニューバーの温度とファンマーク：

![mac_openfan メニューバーの温度](docs/images/menu-bar.png)

ファンコントロールメニュー全体：

![mac_openfan ファンコントロールメニュー](docs/images/menu.png)

## 機能

- 温度補間、EMA 平滑化、ヒステリシス、デッドゾーン、レート制限、最低滞留時間に対応。
- CPU / GPU / メモリ / 電源の設定可能なセンサーグループ。最も高温のグループを使用し、マザーボード温度も表示。
- センサー障害時に macOS 自動モードへ復帰する自動スケジューリングと、固定回転数プリセット。
- 緊急フルスピード、センサー障害時の自動復帰、設定のホットリロード。
- `fancurved` バックグラウンドデーモン、`fanctl` CLI、中国語 / English / 日本語に対応した AppKit メニューバー。

## ビルド

```bash
swift build -c release
swift test
.build/release/fancurved --config config/mac_openfan.json --dry-run
./scripts/build-app.sh
./scripts/package-dmg.sh
```

## インストール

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

## 無料のインストーラー配布

GitHub Releases で直接利用できる 2 つの macOS DMG を配布します。Apple Silicon 用は `mac_openfan-0.1.0-arm64.dmg`、Intel Mac 用は `mac_openfan-0.1.0-x86_64.dmg` です。GitHub Releases は `.app` ディレクトリを直接アップロードできないため、対応する DMG をダブルクリックしてマウントし、`mac_openfan.app` を `/Applications` にドラッグしてください。マウントされたディレクトリで `sudo ./install.sh` を実行すると、App、デーモン、CLI もまとめてインストールできます。各 DMG には ad-hoc 署名済みの App、`fancurved`、`fanctl` が含まれ、有料の Apple Developer Program は不要です。DMG が macOS から「信頼できない」または「未確認の開発者から」表示された場合は、まず出所を確認してください。自分で信頼する場合は、DMG を右クリックして「開く」を選択するか、次のコードで quarantine を解除します。

```bash
xattr -dr com.apple.quarantine ~/Downloads/mac_openfan-0.1.0-arm64.dmg
xattr -dr com.apple.quarantine ~/Downloads/mac_openfan-0.1.0-x86_64.dmg
# インストール後も App がブロックされる場合:
xattr -dr com.apple.quarantine /Applications/mac_openfan.app
```

完全な Developer ID 署名と公証には有料の開発者アカウントが必要です。無料の DMG 配布では上記の quarantine 制限が残ります。DMG の quarantine を解除するときは、Mac のアーキテクチャに合った 1 つの xattr コマンドだけを実行してください。

## ハードウェア互換性

SMC センサーキーとデータ型は Mac の機種によって異なります。すべての Mac でカーブ制御を保証するものではありません。センサー障害時は macOS の自動モードに復帰します。

アンインストール: `sudo ./scripts/uninstall.sh`。アンインストール時は macOS の自動ファンモードに復帰します。

MIT License。詳細は `LICENSE` を参照してください。
