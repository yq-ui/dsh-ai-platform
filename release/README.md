# DSH AI Platform — APK 交付

| 项 | 值 |
|---|---|
| 文件 | `dsh-ai-platform-arm64.apk` |
| 大小 | 468,935,072 字节 |
| SHA-256 | `d3fb13c1a51e871ea3ed058d4a074330d686af1837075a31aa6fd8bac78ecbad` |
| 包名 | `io.github.ccch1mneyyy.dsh_app.test`（side 版，与正式版 `io.github.ccch1mneyyy.dsh_app` 并存，数据独立） |
| 应用名 | `DSH AI Platform` |
| 版本 | 1.9.2+1，minSdk 26，targetSdk 28，arm64-v8a |
| 签名 | Android Debug，证书 SHA-256 `E6:6F:5C:20:05:DC:2D:AE:49:9A:4C:CB:06:F7:31:7E:C4:BB:41:2B:A8:07:C4:64:19:CA:A7:6E:E9:41:97:DC`（固定 `ci/debug.keystore`，后续构建同签名可原地升级） |
| 构建 | GitHub Actions run `49576328220`（源码 `yq-ui/dsh-ai-platform@6384fad6`） |
| 内容 | **完整版 Debian 13 内置**（`assets/linux/debian_13_rootfs.tar.xz`，85,009,380 字节）、原生版 Ubuntu 24.04 运行时、proot 4 件套、Box64、Linux 工作台（「当前系统」卡片显示真实 os-release 标识、一键启动完整版/原生版按钮、自动解压、自动起会话、进度条）、Root 多通道检测与刷新、桌面一键自动装组件、MCP 工具中心、BOT 团队预设页 |

验包：runtime manifest、rootfs 归档、4 个 proot `.so` 全部存在；Debian 归档（85 MB）已通过 SHA-256 校验；side 包名 `.test`；应用名 `DSH AI Platform`。

## 共存安装

```
adb install -r dsh-ai-platform-arm64.apk
```

或手机上直接点击安装。包名不同，不会覆盖你已装的 `io.github.ccch1mneyyy.dsh_app`，两个应用图标并排、数据各自独立。

## 完整 Linux（Debian 13）

打开 `DSH AI Platform` → 设置里搜索 `Linux` → Linux 环境 → 工作台顶部「系统版本」保持「完整版」。

- 不用点安装、不用填路径、不用给存储权限。第一次打开工作台自动把内置的 Debian 13 解压进应用私有目录（约 418 MB），进度条跑完自动起会话。
- 工作台顶部可切「原生版」（App 自带的 Ubuntu 24.04，不用安装，不含桌面组件）或「完整版」（Debian 13，默认）。
- 执行命令区直接是完整 Debian 的 root shell；首次启动会话会修 DNS、把 apt 源换成清华镜像。
- 点「Linux 桌面」→「启动 XFCE」，缺少 XFCE/Xvfb/xdotool/imagemagick 时会自动 apt 安装（需联网，首次较慢）。

## 说明

- 源码仓库：https://github.com/yq-ui/dsh-ai-platform
- 本地一键构建：`./build.sh`（完整含 runtime）或 `./build.sh --no-runtime`
- 桌面显示采用 Xvfb 截屏流（见 `docs/adr/ADR-009-desktop-framebuffer.md`）
- 已知限制见 `KNOWN_LIMITATIONS.md`；Linux/团队/MCP 指南见同目录文档。
