# DSH AI Platform — APK 交付

| 项 | 值 |
|---|---|
| 文件 | `dsh-ai-platform-arm64.apk` |
| 大小 | 383,889,876 字节 |
| SHA-256 | `15093ad592867daed971adde1cd3676ad940f81d1fedc57035b7814b65cb550c` |
| 包名 | `io.github.ccch1mneyyy.dsh_app.test`（side 版，与正式版 `io.github.ccch1mneyyy.dsh_app` 并存，数据独立） |
| 应用名 | `DSH AI Platform` |
| 版本 | 1.9.2+1，minSdk 26，targetSdk 28，arm64-v8a |
| 签名 | Android Debug，证书 SHA-256 `E6:6F:5C:20:05:DC:2D:AE:49:9A:4C:CB:06:F7:31:7E:C4:BB:41:2B:A8:07:C4:64:19:CA:A7:6E:E9:41:97:DC`（固定 `ci/debug.keystore`，后续构建同签名可原地升级） |
| 构建 | GitHub Actions run `49458515993`（源码 `yq-ui/dsh-ai-platform@ee7a1a56`） |
| 内容 | Linux 运行时（Ubuntu 24.04 PRoot）、proot 4 件套、Box64（`assets/runtime/box64/box64`）、Linux 工作台/桌面/软件中心/快照/图形设置/权限/日志页（设置搜索 Linux 进入）、Root 多通道检测与刷新、MCP 工具中心、BOT 团队预设页 |

验包：runtime manifest、rootfs 归档、4 个 proot `.so` 全部存在；side 包名 `.test`；应用名 `DSH AI Platform`。

## 共存安装

```
adb install -r dsh-ai-platform-arm64.apk
```

或手机上直接点击安装。包名不同，不会覆盖你已装的 `io.github.ccch1mneyyy.dsh_app`，两个应用图标并排、数据各自独立。首次启动会解压约 159MB 的 Linux 运行环境，需要几分钟，属正常现象。

如果之前装过旧签名的 `.test` 版本，第一次需要先卸载旧 `.test` 再安装；之后构建都用同一个 keystore，可直接覆盖升级。

## 完整 Linux（Debian 13）

APK 里内置的是 DSH 引擎自带的 Ubuntu 24.04；完整 Debian 13 归档放在手机 `/storage/emulated/0/Download/debian_13_rootfs.tar.xz`（SHA-256 `13e29f60...e6803`），在工作台点「自动查找 → 安装」一次即可，步骤见 `LINUX_GUIDE.md`。入口：设置顶部搜索 `Linux` → 「Linux 环境」。

## 说明

- 源码仓库：https://github.com/yq-ui/dsh-ai-platform
- 本地一键构建：`./build.sh`（完整含 runtime）或 `./build.sh --no-runtime`
- 桌面显示采用 Xvfb 截屏流（见 `docs/adr/ADR-009-desktop-framebuffer.md`）
- 已知限制见 `KNOWN_LIMITATIONS.md`；Linux/团队/MCP 指南见同目录文档。
