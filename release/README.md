# DSH AI Platform — APK 交付

| 项 | 值 |
|---|---|
| 文件 | `dsh-ai-platform-arm64.apk` |
| 大小 | 1,622,309,090 字节 |
| SHA-256 | `0db1b15968607161e623ad030b0674a827067f5b0c5bf67a0a8f3178e90acc55` |
| 包名 | `io.github.ccch1mneyyy.dsh_app.test`（side 版，与正式版 `io.github.ccch1mneyyy.dsh_app` 并存，数据独立） |
| 应用名 | `DSH AI Platform` |
| 版本 | 1.9.2+1，minSdk 26，targetSdk 28，arm64-v8a |
| 签名 | Android Debug，证书 SHA-256 `E6:6F:5C:20:05:DC:2D:AE:49:9A:4C:CB:06:F7:31:7E:C4:BB:41:2B:A8:07:C4:64:19:CA:A7:6E:E9:41:97:DC`（固定 `ci/debug.keystore`，后续构建同签名可原地升级） |
| 构建 | GitHub Actions run `49959462736`（源码 `yq-ui/dsh-ai-platform@827fbc5c`，Flutter release/AOT 自定义构建，内置技能/插件/工具） |
| 内容 | **完整版 Debian 13 内置且已预装 XFCE 桌面**（`assets/linux/debian_13_rootfs.tar.xz`，242,424,776 字节，含 XFCE/xfwm4/xfce4-session、Xvfb、xdotool、ImageMagick、procps、中文字体）、原生版 Ubuntu 24.04 运行时、proot 4 件套、Box64、Linux 工作台（「当前系统」卡片显示真实 os-release 标识、一键启动完整版/原生版按钮、自动解压、自动起会话、进度条）、Root 多通道检测与刷新、Linux 桌面自动准备并启动（XFCE 已内置）、MCP 工具中心、BOT 团队预设页；自构版已去掉首次「认准官方下载渠道」页、「使用与隐私说明」弹层、设置「帮助与关于」整组、远程更新入口；**内置 388 个技能、27 个 Cordis 插件、3 个非 bundle 插件、9 个 dsh-go 原生插件、REA/craft/dshcard/openmotion/browser 数据、Ghidra+JDK21+jadx+frida+r2+apktool+aapt+ffmpeg+Chromium 工具链**（详见 `BUNDLED_CONTENT.md`） |

验包：runtime manifest、rootfs 归档、4 个 proot `.so` 全部存在；Debian 归档（242 MB）已通过 SHA-256 校验；side 包名 `.test`；应用名 `DSH AI Platform`。

## 共存安装

```
adb install -r dsh-ai-platform-arm64.apk
```

或手机上直接点击安装。包名不同，不会覆盖你已装的 `io.github.ccch1mneyyy.dsh_app`，两个应用图标并排、数据各自独立。

## 完整 Linux（Debian 13）

打开 `DSH AI Platform` → 设置里搜索 `Linux` → Linux 环境。

- 顶部「当前系统」卡片直接显示是不是完整版（完整版 · Debian 13 / 原生版 · Ubuntu 24.04），并显示从 `/etc/os-release` 读出的系统标识。
- 进入工作台会自动准备完整版：首次自动解压内置归档并起会话，不用点安装、不用填路径、不用给存储权限；旧版基础 rootfs 会自动升级为预装桌面的新版。
- 自本版本起 APK 用 Flutter **release/AOT** 构建（不再用 debug/JIT 分包），主界面与列表明显更流畅；签名仍是固定 `ci/debug.keystore`、包名 `.test` 不变，可直接覆盖安装。
- Linux 桌面画面改为页面打开期间由客体内一个常驻 PRoot 抓帧循环（960×540 q60，原子写 `/tmp/dsh-frame.jpg`），宿主 `frame()` 直接读文件，不再每帧重启一次 PRoot+ImageMagick；页面离开/停止桌面即销毁抓帧进程。
- 解压直接从 APK 资产读取并用双线程 ParallelXZInputStream 解压，不再先复制 242MB 到 cache、不再单线程 xz；自构版在应用启动后由首页后台预热完整版并起好会话，进入工作台/桌面直接可用。Linux 桌面进入即自动启动 XFCE，失败会显示 XFCE/Xvfb 日志尾行，不需要逐个点击。
- 旁边可切「原生版」（App 自带 Ubuntu 24.04，不含桌面组件）。
- Linux 桌面下方有「键盘」「鼠标」工具栏：点「键盘」弹出内置 QWERTY/符号屏幕键盘，**双击空格键退出键盘**；点「鼠标」进入鼠标模式，桌面显示可拖动移动的箭头光标（拖动移动、点按=左键、长按画面=右键），**长按「鼠标」按钮退出鼠标模式**。键盘/鼠标经桌面 keeper 内的 FIFO 输入循环执行 xdotool，不再每次按键点击重启 PRoot。
- 进入「Linux 桌面」会自动准备完整版、起会话并启动 XFCE，不用再点按钮；XFCE、Xvfb、xdotool、ImageMagick、procps 与中文字体都已内置，正常路径无需联网 apt（仅旧 rootfs 缺组件时才有 apt 兜底）。
- Debian rootfs 缺少 PRoot `--link2symlink` 的 `PROOT_L2S_DIR`（`/root/.l2s`），任何 `link(2)` 都会返回 ENOENT（Xvfb 创建 `/tmp/.X0-lock` 时报 `Linking lock file ... No such file or directory`）。每次 PRoot 启动前自动补建 `root/.l2s`，并在启动 Xvfb 前清理残留的 `.X0-lock` / `.X11-unix/X0`。
- 桌面启动脚本写入客体 `/tmp/dsh-desktop.sh` 再由 `/bin/sh /tmp/dsh-desktop.sh wait` 执行，不再内联进 proot 的 `/bin/sh -c`：内联会让 proot 主进程与 shell 的 argv 包含 `Xvfb :0`/`startxfce4`，脚本里的 `pkill -f` 会先杀掉承载自己的 proot/shell，表现为设备上 `desktop_start_timeout` 且无日志。就绪标记改为写临时文件后 `mv` 原子落位，宿主只接受完整的 ok/fail；proot 自身 stderr 也写入 `/tmp/dsh-desktop.log` 供界面显示失败原因。
- 桌面截屏兼容 Debian 13 的 ImageMagick 7（`magick` / `magick-im7.q16` / `import-im7.q16`，不再假设有 `/usr/bin/import`）；PRoot 会话用常驻进程保持 Xvfb/XFCE，不再被 `--kill-on-exit` 清掉；apt 强制 IPv4、加超时重试、改 DEB822 源、安装前 `dpkg --configure -a` 自愈；apt/启动失败的具体原因会直接显示在状态行。
- 会话停止/切换时一并停掉常驻 PRoot 桌面进程；桌面「运行中」要求 XFCE 会话/窗口管理器存在（只有 Xvfb 不再误报成功）；快照恢复失败时回滚原 rootfs；未安装完整版时禁止 Box64 先建出 rootfs 目录而阻断首次解压；手动/内置安装都上报进度；桌面画面按 16:9 自适应不溢出；软件中心显示 apt stderr；内置技能在同一素材版本下启动时不再全量重拷。
- apt 源自动换清华镜像（HTTP）、自动补 DNS；apt 超时 30 分钟，会话命令上限 40 分钟。

## 说明

- 源码仓库：https://github.com/yq-ui/dsh-ai-platform
- 本地一键构建：`./build.sh`（完整含 runtime）或 `./build.sh --no-runtime`
- 桌面显示采用 Xvfb 截屏流（见 `docs/adr/ADR-009-desktop-framebuffer.md`）
- 已知限制见 `KNOWN_LIMITATIONS.md`；Linux/团队/MCP 指南见同目录文档。
