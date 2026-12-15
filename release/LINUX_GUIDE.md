# Linux 使用说明

APK 里打了两套系统：

- **完整版**：Debian 13（trixie，arm64），归档 `debian_13_rootfs.tar.xz`（85,009,380 字节，SHA-256 `13e29f6099c3b805e84694507ede460c03886ffb364c03317272691cf84e6803`）随 APK 打包在 `assets/linux/`。第一次打开 Linux 工作台自动解压到应用私有目录，不需要用户填路径、点安装、给存储权限。
- **原生版**：跑 DSH 引擎用的 Ubuntu 24.04（`assets/runtime/rootfs-arm64-v8a.tar.xz`，199,878,644 字节），首次启动自动解压；不含桌面组件。

## 系统切换

Linux 工作台最上面的「系统版本」有两个按钮：

- **原生版**：直接用自带的 Ubuntu 24.04 起 PRoot 会话（App 自己就绪后可用）。
- **完整版**（默认）：用内置的 Debian 13；没装过会自动解压、自动起会话，无需任何点击。

切过去时旧会话自动停止，新系统自动准备好并启动会话。解压/安装进度会显示在开关下面。

## 入口

设置 → 顶部搜索框输入 `Linux` → 选「Linux 环境」（打开后标题是 Linux 工作台）。
工作台里「进入完整系统」一排按钮直接进 桌面 / 软件中心 / 图形设置 / 日志 / 权限 / 快照。

## Root 检测

工作台「设备能力」里的「刷新 Root 检测（重试全部通道）」会清掉缓存的 su 通道，把手机上的 su 二进制按常见安装位置（/system/bin、/system/xbin、/su/bin、/sbin、/debug_ramdisk、/data/adb/magisk、/data/adb/ksu、/vendor/bin、/product/bin、/system_ext/bin）逐个找出来，每个再依次试 `su -c`、`su 0 sh -c`、`su -- sh -c`、`su root -c` 这四种写法，用 `id -u` 是否为 0 判定通道可用。找到的那一条显示在「Root 通道」，所有尝试和失败原因显示在下方，方便对着管理器看。

探测只跑 `id -u`、读 `/sys/fs/selinux/enforce`、`readlink /proc/self/ns/mnt`、`unshare -m/-p/-U` 这几条只读命令；不写系统分区，不装任何服务，不改你的 root 管理器配置。某条 su 在 12 秒内没返回（多半是管理器弹授权框）就跳过这个二进制剩下的写法，不会连续弹框。

## 步骤

1. 设置里搜索 `Linux` 打开「Linux 工作台」，系统版本保持「完整版」。
2. 第一次打开时自动解压内置 Debian 13，进度条跑完会自动起会话（状态显示 `s_xxxxxxxx (proot)`）。之后每次打开只要几百毫秒刷新状态。
3. 在「执行命令」里跑命令；`cat /etc/os-release` 应显示 Debian GNU/Linux 13 (trixie)。
4. 启动会话时自动修 DNS（Debian 的 /etc/resolv.conf 指向 systemd-resolved，客人里没有 systemd）并把 apt 源换成清华镜像。
5. 桌面：点「Linux 桌面」→「启动 XFCE」；客体缺少 XFCE/Xvfb/xdotool/imagemagick 时会自动 apt 安装（需联网，首次装包可能十几分钟），装完自动启动，不用先去软件中心。画面是 Xvfb 截图流（1280x720），点击和文字注入走 xdotool。

手动路径安装（`自动查找` + `手动安装`）保留作为兜底：内置归档存在时一般用不到。

## 限制

- CHROOT 依赖内核 namespace 与 su 授权；不满足时自动降级 PRoot，命令和 apt 仍可用，但不是内核级隔离。
- 桌面不是把 X11 嵌进 Android 视图，而是截图流；性能与原生 X11 不同。
- Debian 归档不含桌面组件，首次启动桌面时自动联网安装。
- 快照功能实现对 rootfs 目录打包；占用空间按实际 rootfs 大小算。
