# DSH AI Platform 实施计划

目标：在本目录内基于 DSH Go 建立可恢复的 Android Linux 工作台扩展，默认只在应用私有目录运行现有 PRoot，不修改 Android 系统分区、启动链或源项目。

1. 基线与源码审计：已复制 505 MB 主工程至本目录，源工程不变；记录无 Git/构建工具情况、现有 PRoot/受限 Root helper、RootFS 实测摘要和未知项。检查：`sha256sum -c source-baseline.sha256` 通过；Android rootfs 执行通道仍待设备核验。
2. 安全设计与最小模块：已写入 ARCHITECTURE.md、只读 RootFS 预检工具和 5 项回归测试。检查：`python3 tools/test_rootfs_audit.py` 全部通过；实包静态检查通过，但发布者真实性未认证，`eligible_for_install=false`。
3. Linux 运行时核心（runtime/linux/）：已实现运行模式选择、安装前验证、宿主 bind 白名单、客体工具目录与参数校验、命令执行器。检查：`node --test runtime/linux/*.test.mjs` 40 项全通过；`node runtime/linux/devcheck.mjs` 17/17 通过。
4. 设备实测：Android 16 / arm64-v8a / root uid=0 / SELinux Enforcing；`unshare -m` 可创建独立 mount namespace，PID/user namespace 返回 `Invalid argument`。据此策略层判定降级 PRoot，不声称 chroot 隔离。
5. 设备客体端到端：把模块复制进已安装 Ubuntu 24.04 arm64 RootFS，用客体 Node 24.22.1 执行 `devcheck.mjs`，17/17 通过（含真实命令执行、非零退出码、路径逃逸拒绝）。
6. 接入现有 Android 工程：待做。缺 Flutter/Dart/Gradle/ADB；需可用构建链后再改 Dart/Kotlin 层并回归。

## 设计约束
- APK 不捆绑大型 RootFS；RootFS 使用应用私有目录并经来源/摘要/架构验证后再安装。
- 普通用户空间优先 PRoot；ROOT/CHROOT 不默认开启，必须验证隔离能力并显式呈现边界。
- Linux 客体不默认访问共享存储、块设备或 Android 其他应用数据。
- 任何不可用的能力显示为不可用，不伪造启动成功。
