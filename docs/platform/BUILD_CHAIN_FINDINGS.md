# Flutter 构建链在 Android ARM64 上的实测结论

## 结论

官方 Flutter Linux SDK **只发布 x86-64**。用 Box64 在 ARM64 上运行：

- ✅ Box64 本身编译成功：`Box64 arm64 v0.4.5 with Dynarec`（本地 CMake + gcc 构建）
- ✅ x86-64 Dart 可执行：`dart --version` 正常输出 `Dart SDK 3.14.3 on "linux_x64"`
- ❌ Dart 执行任意脚本/快照失败：`Setting VM flags failed: Unrecognized flags: resolved_executable_name`
  该 flag 由 Dart VM 在启动时从 `/proc/self/exe` 推导；Box64 下该值不可用，导致 VM 初始化中止。

## 已排除

1. 不是 Flutter 版本旧问题 —— 3.50.3 / Dart 3.14.3 同样失败。
2. 不是 wrapper 嵌套问题 —— 直接用 `box64 dart.real` 也失败。
3. 不是参数缺失 —— 显式 `--resolved-executable-name=<path>` 仍失败。
4. 不是快照损坏 —— `dart --version`（不加载用户脚本）可成功，证明二进制与动态库加载正常。

## 影响

本机（Android ARM64 + 客体 Ubuntu 24.04）**无法用官方 Flutter SDK 完成 Dart 工具链编译**。
因此 Flutter UI / Kotlin 宿主 / APK 打包这三层无法在此环境验证。

## 可选路径（未验证）

- Termux 社区预编译的 `flutter` arm64 包（非官方，需核对来源与签名）
- 有 root 时用 KVM/QEMU 跑 x86_64 Linux 全系统（Android 16 内核需确认 KVM 可用）
- 在 PC/CI 上构建 APK，本机只做运行时逻辑测试
