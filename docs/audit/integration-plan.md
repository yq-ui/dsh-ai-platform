# 集成计划（Phase 0 结论）

## 原则

- 主工程唯一：`dsh-Go-main`；其余 7 个工程仅作参考/移植源，不整包并入。
- 复用：现有 PRoot/direct/tawcroot 运行时、`RuntimeController`、`RootStarter` 受控 `su` 模式、`ctx.tools.register` 工具注册、`TeamController`/bots 状态。
- 新增独立模块：`runtime/linux/`、`runtime/teams/`、`runtime/mcp/`、Android `.../dsh_app/linux/`、Dart `app/lib/linux/` 与 `app/lib/ui/linux/`、`app/lib/teams/`、`app/lib/mcp/`。
- 构建：本机只跑 Node/Python 测试；Dart/Kotlin/APK 走 GitHub Actions（`yq-ui/dsh-ai-platform`），Gradle 走阿里云镜像。

## 分阶段（对应规划 Chapter 14）

1. Phase 0 审计（本文档集）。
2. Phase 1 架构与 ADR（`docs/adr/`）。
3. Phase 2 基线同步至上游 `1.9.2+1` 并跑回归/云构建。
4. Phase 3 Debian 13 RootFS 安装器 + 双模式 + Root Helper + Linux 会话。
5. Phase 4 XFCE/X11 桌面。
6. Phase 5 软件中心、Box64。
7. Phase 6 模型中心扩展与 MCP 工具注册中心。
8. Phase 7 BOT 团队引擎与 8 预设角色。
9. Phase 8 UI 三主页面与抽屉入口集成。
10. Phase 9 测试（按 Chapter 15 清单）。
11. Phase 10 交付文档与最终 APK。

## 已知阻塞与替代

- 设备无 PID/user namespace → CHROOT 受限模式 + 自动降级 PRoot，文档如实标注。
- 本机无 Flutter/Dart/Gradle → 云构建。
- `root-dev` 分支补丁链与 DSH 0.3.0 不匹配 → 以上游 `main` 为基线，只用自洽的补丁集。
- Box64 在 Android 上的 binfmt 需手动挂载/注册；x86_64 图形应用兼容性需逐项验证。
