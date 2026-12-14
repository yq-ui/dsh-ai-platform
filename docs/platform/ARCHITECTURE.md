# DSH AI Platform 架构决策（初始）

## 当前基线

- 主应用：DSH Go，Flutter/Dart 客户端、Kotlin Android 宿主、Node DSH 引擎。
- Android 本地环境已包含 app 私有目录 RootFS、PRoot 和 direct/tawcroot 启动路径；Linux 客体通过既有运行时管理，不另起第二个 RootFS owner。
- APK 有现成 root helper 通道：`su` 仅用于启动固定 `PrivilegedDisplayMain`，Bundle IPC 由 `PrivilegedDisplayCore` 的固定操作集处理；当前不是任意 root shell。
- 根目录资产中的 Debian 13 ARM64 tar.xz 离线检查通过，但其摘要来源未独立认证。

## 决策

1. Linux 工作台复用 DSH Go 单一 RuntimeController、RuntimeInstaller 和应用私有目录，不创建互相竞争的第二个运行时实例。
2. 无 root 时保留原 PRoot 启动；ROOT 的 `su` 许可只证明可启动受限 helper，不证明可安全 chroot。后续 root 模式必须通过 capabilities/namespaces/mount/SELinux 检查，并固定操作参数，不接收 AI 提供的宿主 shell 文本。
3. RootFS 预检和 staged 安装先于启动；不覆盖正在使用的 rootfs，失败时保留已安装版本和临时状态供恢复。
4. Android 宿主挂载只允许应用专属目录及明确资源；不修改 system/vendor/boot/recovery，不关闭 SELinux，不暴露块设备。
5. 参考项目不直接复制进 APK。本轮仅以源审计和许可证核验后决定借鉴点；首阶段不引入 CrewAI/CAMEL 的完整 Python 依赖栈，避免 Android 依赖/资源成本与本地构建环境不匹配。

## 未完成 / 未验证

- 当前执行容器不能访问实际 Android APK 运行态，ADB/Shizuku 执行通道不可用；设备 ABI、Android 版本、root manager 授权流程与 namespace 支持未知。
- 尚未验证 Android Gradle/APK 构建；当前主机缺少 Flutter、Dart、Gradle，副本没有 Gradle wrapper。
- 尚未验证 Debian RootFS 官方来源/发布者签名。当前 SHA-256 是文件实测值，须与独立可信发布渠道的摘要比对后才可安装。
- 未实现新的 root chroot 启动路径、图形桌面或 AI/MCP 融合。
