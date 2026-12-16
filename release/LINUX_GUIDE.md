# Linux 使用说明（傻瓜式一键版）

APK 里已经内置两套系统：

- **完整版**：Debian 13（trixie，arm64），归档 `assets/linux/debian_13_rootfs.tar.xz`（242424776 字节，SHA-256 `d292be85fbc8c85bbfd96b0344def9ae1f17d2abfc40574a83ba4f850616ee3a`），**已预装 XFCE/xfwm4/xfce4-session、Xvfb、xdotool、ImageMagick、procps 与中文字体**，进入桌面不需要联网 apt。
- **原生版**：App 自带的 Ubuntu 24.04（DSH 引擎自己用的环境，不含桌面）。

不需要填路径、不需要点安装、不需要给存储权限。

## 一键使用

设置里搜索 `Linux` → 打开「Linux 工作台」，最上面的「当前系统」卡片显示当前状态：

- **完整版 · Debian 13**：正在跑完整版；下面会显示从 `/etc/os-release` 读出的真实系统标识，例如 `Debian GNU/Linux 13 (trixie)`。
- **原生版 · Ubuntu 24.04**：正在跑自带系统。
- **未启动**：还没起会话。

点 **一键启动完整版 Linux（Debian 13）**：

1. 没装过时自动把内置 Debian 解压进应用私有目录（约 418 MB，进度条显示百分比），不用你操作；
2. 解压完自动起会话；
3. 卡片变成「完整版 · Debian 13」，并显示系统标识；Snackbar 也会提示已进入完整版。
4. 不需要 root 也走 PRoot，能用；有 root 且设备支持 namespace 时自动走 CHROOT。

旁边 **用原生版（App 自带 Ubuntu，不含桌面）** 直接起原生版会话。

## 图形桌面

点 **Linux 桌面** → **一键进入桌面（自动准备系统与 XFCE）**：

- 没有会话时会先把完整版准备好；
- 客体缺 XFCE/Xvfb/xdotool/imagemagick 时会自动 apt 安装（需联网，首次可能十几分钟），装完自动启动 XFCE；
- 画面是 Xvfb 截屏流 1280×720，点击屏幕即点击，底部输入框输入文字点「发送」即键盘输入。

## 其他功能

工作台里按按钮直接进入：Linux 桌面 / 软件中心 / 图形设置 / 日志 / 权限 / 快照。
「执行命令」里可以直接敲完整版 Debian 的命令（`cat /etc/os-release`、`apt-get update` 等）。

「设备能力与高级选项」折叠着，需要诊断时才展开：Root 检测、会话 ID、停止会话、手动安装归档、安装 Box64。
其中 **刷新 Root 检测** 会重新枚举 `/system/bin/su` 等所有 su 路径和 `su -c`、`su 0 sh -c`、`su -- sh -c`、`su root -c` 四种写法，只读探测，不改系统。

## 系统调整（只动客体 rootfs）

- 启动完整版会话时自动补 `/etc/resolv.conf` 的 DNS，并把 Debian apt 源换成清华镜像（HTTP，rootfs 无 CA 证书）。
- apt 单次执行超时 30 分钟，会话命令上限 40 分钟。
- 客体里的 systemd 不作为 init 启动；apt、sudo、systemd 单元文件可用。

## 限制

- CHROOT 要求内核允许 mount/PID/user namespace，手机不支持时自动退回 PRoot，功能不受影响。
- 桌面是截图流，不是原生 X11 嵌入。
- 原生版会话直接操作 App 自带的 Ubuntu rootfs，改它可能影响 DSH 引擎，建议只用完整版做日常折腾。
