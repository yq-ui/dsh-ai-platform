# Linux 使用说明

1. 在「设置 → Linux 工作台」打开页面，刷新设备能力。
2. 把 `debian_13_rootfs.tar.xz` 放到设备路径，填入归档路径并点击安装；安装器会校验 sha256、Debian 13、arm64 加载器与关键文件，通过后原子切换。
3. 启动会话（默认 auto：满足隔离条件用 CHROOT，否则降级 PRoot）。
4. 在「执行命令」输入命令并执行；桌面页可启动/停止 XFCE；软件页可搜索/安装/更新源；快照页可创建/恢复快照。

限制：设备无 PID/user namespace，CHROOT 为受限模式；X11 画面嵌入尚需 Android X11 模块。
