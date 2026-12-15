# Linux 使用说明

APK 里打的是运行 DSH 引擎用的 Ubuntu 24.04（`assets/runtime/rootfs-arm64-v8a.tar.xz`，199,878,644 字节），首次启动自动解压。
「完整 Linux」是 Debian 13（trixie，arm64）：归档 `debian_13_rootfs.tar.xz`（85,009,380 字节，SHA-256 `13e29f6099c3b805e84694507ede460c03886ffb364c03317272691cf84e6803`），不进 APK，装机后安装一次。

## 入口

设置 → 顶部搜索框输入 `Linux` → 选「Linux 环境」（打开后标题是 Linux 工作台）。
工作台里「进入完整系统」一排按钮直接进 桌面 / 软件中心 / 图形设置 / 日志 / 权限 / 快照。

## Root 检测

工作台「设备能力」里的「刷新 Root 检测（重试全部通道）」会清掉缓存的 su 通道，把手机上的 su 二进制按常见安装位置（/system/bin、/system/xbin、/su/bin、/sbin、/debug_ramdisk、/data/adb/magisk、/data/adb/ksu、/vendor/bin、/product/bin、/system_ext/bin）逐个找出来，每个再依次试 `su -c`、`su 0 sh -c`、`su -- sh -c`、`su root -c` 这四种写法，用 `id -u` 是否为 0 判定通道可用。找到的那一条显示在「Root 通道」，所有尝试和失败原因显示在下方，方便对着管理器看。

探测只跑 `id -u`、读 `/sys/fs/selinux/enforce`、`readlink /proc/self/ns/mnt`、`unshare -m/-p/-U` 这几条只读命令；不写系统分区，不装任何服务，不改你的 root 管理器配置。某条 su 在 12 秒内没返回（多半是管理器弹授权框）就跳过这个二进制剩下的写法，不会连续弹框。

## 步骤

1. 归档放到手机：`/storage/emulated/0/Download/debian_13_rootfs.tar.xz` 或 `/storage/emulated/0/MT2/ding智能开发/debian_13_rootfs.tar.xz`。
2. 打开工作台 → 点「自动查找」把路径填进输入框 → 点「安装」。安装器校验 sha256、大小、Debian 13、arm64 加载器与关键文件，全部通过才原子改名生效。
3. 点「启动会话」。auto 模式先探测：root 可用、mount/pid/user namespace 都通、chroot 内的 `/proc/self/status` 与 `/dev/null` 可用，才走 CHROOT（宿主在 `unshare -m` 里挂好 /proc、/dev、/sys 再 chroot）；任一不满足退回 PRoot，工作在完整 Debian 用户空间里。
4. 「执行命令」里跑命令。DNS 若坏（Debian 的 /etc/resolv.conf 指向 systemd-resolved，客人里没 systemd），启动会话时会自动补 `nameserver 223.5.5.5 / 119.29.29.29 / 8.8.8.8`。
5. 桌面：先到软件中心点「一键安装桌面组件」（xfce4、xvfb、xdotool、imagemagick 等，需联网，apt 超时 10 分钟），装完回工作台启动会话，再到 Linux 桌面点「启动 XFCE」。画面是 Xvfb 截图流（1280x720），点击和文字注入走 xdotool。

## 限制

- CHROOT 依赖内核 namespace 与 su 授权；不满足时自动降级 PRoot，命令和 apt 仍可用，但不是内核级隔离。
- 桌面不是把 X11 嵌进 Android 视图，而是截图流；性能与原生 X11 不同。
- Debian 归档不含桌面组件，首次需联网安装。
- 快照功能实现对 rootfs 目录打包；占用空间按实际 rootfs 大小算。
