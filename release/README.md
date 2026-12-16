# DSH AI Platform — APK 交付

| 项 | 值 |
|---|---|
| 文件 | `dsh-ai-platform-arm64.apk` |
| 大小 | 1,560,771,156 字节 |
| SHA-256 | `41c1b563be431cd4f2727ab0a4942d7818fee8d809aeb60a9db63374478aa1d4` |
| 包名 | `io.github.ccch1mneyyy.dsh_app.test`（side 版，与正式版 `io.github.ccch1mneyyy.dsh_app` 并存，数据独立） |
| 应用名 | `DSH AI Platform` |
| 版本 | 1.9.2+1，minSdk 26，targetSdk 28，arm64-v8a |
| 签名 | Android Debug，证书 SHA-256 `E6:6F:5C:20:05:DC:2D:AE:49:9A:4C:CB:06:F7:31:7E:C4:BB:41:2B:A8:07:C4:64:19:CA:A7:6E:E9:41:97:DC`（固定 `ci/debug.keystore`，后续构建同签名可原地升级） |
| 构建 | GitHub Actions run `49780520536`（源码 `yq-ui/dsh-ai-platform@e45198b4`，自定义构建，内置技能/插件/工具） |
| 内容 | **完整版 Debian 13 内置**（`assets/linux/debian_13_rootfs.tar.xz`，85,009,380 字节）、原生版 Ubuntu 24.04 运行时、proot 4 件套、Box64、Linux 工作台（「当前系统」卡片显示真实 os-release 标识、一键启动完整版/原生版按钮、自动解压、自动起会话、进度条）、Root 多通道检测与刷新、桌面一键自动装组件、MCP 工具中心、BOT 团队预设页；自构版已去掉首次「认准官方下载渠道」页、「使用与隐私说明」弹层、设置「帮助与关于」整组、远程更新入口；**内置 388 个技能、27 个 Cordis 插件、3 个非 bundle 插件、9 个 dsh-go 原生插件、REA/craft/dshcard/openmotion/browser 数据、Ghidra+JDK21+jadx+frida+r2+apktool+aapt+ffmpeg+Chromium 工具链**（详见 `BUNDLED_CONTENT.md`） |

验包：runtime manifest、rootfs 归档、4 个 proot `.so` 全部存在；Debian 归档（85 MB）已通过 SHA-256 校验；side 包名 `.test`；应用名 `DSH AI Platform`。

## 共存安装

```
adb install -r dsh-ai-platform-arm64.apk
```

或手机上直接点击安装。包名不同，不会覆盖你已装的 `io.github.ccch1mneyyy.dsh_app`，两个应用图标并排、数据各自独立。

## 完整 Linux（Debian 13）

打开 `DSH AI Platform` → 设置里搜索 `Linux` → Linux 环境。

- 顶部「当前系统」卡片直接显示是不是完整版（完整版 · Debian 13 / 原生版 · Ubuntu 24.04），并显示从 `/etc/os-release` 读出的系统标识。
- 点「一键启动完整版 Linux（Debian 13）」：没装过自动解压内置归档、自动起会话，不用点安装、不用填路径、不用给存储权限。
- 旁边可切「原生版」（App 自带 Ubuntu 24.04，不含桌面组件）。
- 点「Linux 桌面」→「一键进入桌面」，自动准备完整版并自动 apt 安装 XFCE/xvfb/xdotool（需联网，首次较慢）。
- 桌面截屏兼容 Debian 13 的 ImageMagick 7（`magick` / `magick-im7.q16` / `import-im7.q16`，不再假设有 `/usr/bin/import`）；PRoot 会话用常驻进程保持 Xvfb/XFCE，不再被 `--kill-on-exit` 清掉；apt 强制 IPv4、加超时重试、改 DEB822 源、安装前 `dpkg --configure -a` 自愈；apt/启动失败的具体原因会直接显示在状态行。
- 会话停止/切换时一并停掉常驻 PRoot 桌面进程；桌面「运行中」要求 XFCE 会话/窗口管理器存在（只有 Xvfb 不再误报成功）；快照恢复失败时回滚原 rootfs；未安装完整版时禁止 Box64 先建出 rootfs 目录而阻断首次解压；手动/内置安装都上报进度；桌面画面按 16:9 自适应不溢出；软件中心显示 apt stderr；内置技能在同一素材版本下启动时不再全量重拷。
- apt 源自动换清华镜像（HTTP）、自动补 DNS；apt 超时 30 分钟，会话命令上限 40 分钟。

## 说明

- 源码仓库：https://github.com/yq-ui/dsh-ai-platform
- 本地一键构建：`./build.sh`（完整含 runtime）或 `./build.sh --no-runtime`
- 桌面显示采用 Xvfb 截屏流（见 `docs/adr/ADR-009-desktop-framebuffer.md`）
- 已知限制见 `KNOWN_LIMITATIONS.md`；Linux/团队/MCP 指南见同目录文档。
