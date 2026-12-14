# 源码版本锁（Phase 0）

| 组件 | 锁定值 | 来源 |
|---|---|---|
| 主工程版本 | `1.9.1+1`（待同步到上游 `1.9.2+1`，upstream head `99185ce486`，2026-12-14T12:27:11Z） | `app/pubspec.yaml`；GitHub API |
| DSH 引擎 | `0.3.0-rc.1` | `runtime/build-runtime.sh:45` |
| Node | `24.22.3` | `runtime/build-runtime.sh:46` |
| Ubuntu 基础 | `24.04.5` | `runtime/build-runtime.sh:51` |
| PRoot | `5.1.107.105` | `runtime/build-runtime.sh:52`（5.1.107.102 已从 termux 仓库下架） |
| Flutter（CI） | `3.47.7`，Dart `^3.13.4`（lock: `>=3.13.4 <4.0.0`） | `.github/workflows/build-apk.yml:61`；`app/pubspec.lock` |
| Debian RootFS | sha256 `13e29f6099c3b805e84694507ede460c03886ffb364c03317272691cf84e6803` | 用户提供归档 |
| Box64 | 本地源码编译 v0.4.5（arm64 dynarec） | 设备实测 |
| 补丁链 | 151 个 diff，`pins.json` 仅 `0.3.0-rc.1`，`series` 151 条 | `runtime/patches/` |

## 构建链事实

- 本机（Android 16 上的 Linux 容器）无 `flutter`/`dart`/`gradle`/`adb`；APK 由 GitHub Actions 云端构建。
- fork `yq-ui/dsh-Go` 的 Actions 被 GitHub 单独停用（API 显示 enabled 但 dispatch 422）；非 fork 仓库 `yq-ui/dsh-ai-platform` 可正常 dispatch。
- 官方 Flutter Linux SDK 只发 x86-64；在 ARM64 上经 Box64 运行 `dart --version` 成功但执行脚本因 `resolved_executable_name` VM flag 失败，故本机不做 Dart 工具链编译，全部交给云构建。
