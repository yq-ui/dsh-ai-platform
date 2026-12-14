# 仓库资产清单（Phase 0）

审计时间：2026-12-14。主工程位于 `平台源码/dsh-Go-main`，参考资产位于 `/storage/emulated/0/MT2/ding智能开发/`。

| 资产 | 类型 | 规模 | 版本/说明 |
|---|---|---|---|
| `dsh-Go-main` | 主工程：Flutter + Kotlin + Node runtime | 11461 文件 / 约 886 MB（含运行后产物） | pubspec `1.9.1+1`；上游 main 已到 `1.9.2+1` |
| `fluxlinux-main` | Android Kotlin/Compose，PRoot/chroot Linux 桌面参考 | 源码 | GPL-3.0；含 `terminal-emulator`、`termux-x11` 模块 |
| `magicdesk-main` | Android Java/C++/Shell，窗口与 X11 运行时参考 | 源码 | GPL-3.0；`x11-runtime`、`terminal-runtime` 为 Android library；`native/shroot` 子模块为空 |
| `aether-main` | Android Kotlin/Compose，Agent/工具/权限参考 | 源码 | MIT；AGP 9.3.1，NDK 27.2.12479018 |
| `python-sdk-main` | MCP Python SDK | 源码 | MIT；Python >=3.11，支持 stdio/HTTP/SSE |
| `camel-master` | CAMEL 多智能体框架 | Python | Apache-2.0；>=3.10,<3.15 |
| `crewAI-main` | CrewAI 多智能体框架 | Python uv workspace | MIT；>=3.10,<3.14；deepseek extras 较重 |
| `box64-main` | x86_64 → ARM64 用户态兼容层 | C/ASM, CMake | MIT；Android/Termux 为实验支持 |
| `debian_13_rootfs.tar.xz` | Debian 13 ARM64 RootFS | 85,009,380 字节 | sha256 `13e29f6099c3b805e84694507ede460c03886ffb364c03317272691cf84e6803` |

主工程关键目录：

- `app/`：Flutter UI、Dart 客户端、Android 宿主（`app/android/`）。
- `runtime/`：Node DSH 引擎运行时、PRoot/direct/tawcroot 启动脚本、补丁链（`runtime/patches`，151 个补丁，全部 pin 在 `0.3.0-rc.1`）、测试 375 个 `.test.mjs`。
- `packages/`：`dsh_client`、`dsh_remote`、`dsh_tavern`。
- `sdk/`：插件 SDK；`docs/`：架构、指南、设计、维护文档。
- 新增待实施方案：`runtime/linux/`（运行策略/工具目录/执行器/注册层，已 51 项测试通过）、`tools/rootfs_audit.py`。

## 现状缺口（对照规划）

- 只有上游 PRoot（Ubuntu 24.04.5），无 Debian 13 安装器、无 Root/CHROOT 双模式、无 XFCE 桌面、无软件中心、无 Box64 打包、无 MCP 工具中心、无 BOT 团队编排、无三页导航与完整抽屉。
