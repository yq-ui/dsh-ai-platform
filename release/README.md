# DSH AI Platform — APK 交付

| 项 | 值 |
|---|---|
| 文件 | `dsh-ai-platform-arm64.apk` |
| 大小 | 383,869,145 字节 |
| SHA-256 | `721c08473670dcbce543fe93fd760e50a68ec2652b28c0e9f12dd41318af0740` |
| 包名 | `io.github.ccch1mneyyy.dsh_app.test`（side 版，可与正式版并存，数据独立） |
| 版本 | 1.9.2+1，minSdk 26，targetSdk 28，arm64-v8a |
| 签名 | Android Debug |
| 构建 | GitHub Actions run `49406620587`（源码 `yq-ui/dsh-ai-platform@8efb82e5`，项目根已调整为 `平台源码/`） |
| 内容 | Linux 运行时（Ubuntu 24.04 PRoot）、proot 4 件套、Box64（`assets/runtime/box64/box64`）、Linux 工作台/桌面/软件中心/快照/图形设置/权限/日志页、MCP 工具中心、BOT 团队预设页 |

验包：runtime manifest、rootfs 归档、4 个 proot `.so` 全部存在；side 包名正确。

## 安装

```
adb install -r dsh-ai-platform-arm64.apk
```
或手机上直接点击安装。首次启动会解压约 159MB 的 Linux 运行环境，需要几分钟，属正常现象。

## 说明

- 源码仓库：https://github.com/yq-ui/dsh-ai-platform
- 本地一键构建：`./build.sh`（完整含 runtime）或 `./build.sh --no-runtime`
- 桌面显示采用 Xvfb 截屏流（见 `dsh-Go-main/docs/adr/ADR-009-desktop-framebuffer.md`）
- 已知限制见 `KNOWN_LIMITATIONS.md`；Linux/团队/MCP 指南见同目录文档。
