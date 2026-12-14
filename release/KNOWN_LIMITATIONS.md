# 已知限制

1. 设备无 PID/user namespace → CHROOT 受限，默认降级 PRoot。
2. 本机无 Flutter/Dart/Gradle，Dart/Kotlin 只经云端构建验证。
3. X11 画面嵌入（termux-x11 模块移植）未完成；当前桌面页只控制客体 XFCE 进程。
4. Box64 交叉编译进 APK 的 CI 步骤未完成。
5. BOT 团队 UI、MCP UI、模型中心 Responses 字段扩展未完全接线。
6. 上游 1.9.2+1 同步网络受阻未执行。
7. 真机测试未执行。
