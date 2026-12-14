# 已知限制（持续更新）

1. 设备无 PID/user namespace（`unshare -p/-U` 返回 `Invalid argument`），CHROOT 只能受限使用，不能宣称完整隔离；默认降级 PRoot。
2. 本机无 Flutter/Dart/Gradle/ADB；Dart/Kotlin 仅能经云端构建验证。
3. Debian 13 RootFS 归档为用户提供，来源未通过独立渠道认证；安装器固定其 sha256。
4. 图形桌面（XFCE/X11 嵌入）、软件中心 UI、Box64 打包、CrewAI/CAMEL 适配、BOT 团队 UI、MCP 工具中心 UI 尚未完成。
5. 上游 `1.9.2+1` 同步受网络限制未执行。
