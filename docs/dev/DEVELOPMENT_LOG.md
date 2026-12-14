# 开发记录

## 2026-12-14

- 完成 Phase 0 审计：`docs/audit/` 十份文档（仓库、版本、架构、依赖、许可证、运行时、图形、AI 框架、安全、集成计划）。
- 完成 Phase 1 架构与 ADR：`docs/adr/ADR-001..008.md`，`docs/architecture.md` 追加平台扩展层。
- Phase 2 基线：本地副本 `1.9.1+1`，上游 `1.9.2+1`；上游 git 直连超时、GitHub tree API 大响应被截断，同步待网络可达后执行。补丁链 151 个与 `pins.json` 自洽。
- Phase 3 Linux 运行时：
  - Node 模块：`runtime/linux/{rootfs,session,packages,box64,snapshot}.mjs` 及测试；已有 `runtime-policy/tool-catalog/executor/tools`。本机 `node --test` 全部通过。
  - Kotlin：`.../dsh_app/linux/{LinuxCapabilities,LinuxRootHelper,DebianInstaller,LinuxSessionManager,LinuxPlugin}.kt`，在 `DshFlutterEngine` 注册。
  - Dart：`app/lib/linux/{linux_models,linux_bridge,linux_state}.dart`，`app/lib/ui/linux/linux_workbench_page.dart`，在设置页（Android）加入口与 `SettingsPageId.linuxWorkbench`。
- Phase 6/7 基础模块：`runtime/mcp/registry.mjs`、`runtime/teams/team-engine.mjs`、`runtime/agents/models.mjs` 及测试。
- 云端构建 run `49301936979` 触发中（验证 Kotlin/Dart 编译）。

## 2026-12-15
- 新增 `runtime/linux/plugin.mjs` Cordis 插件入口与测试；Node 测试 111 项通过。
- run 49349548821 完整构建成功；Android JVM 单测通过（修复 native launch guard）。
- 未完成项记录在 KNOWN_LIMITATIONS.md。

## 2026-12-15（续）
- 桌面实现：Kotlin LinuxDesktopManager 改为 Xvfb+XFCE+截屏流+xdotool 输入；插件新增 desktopFrame/desktopTap/desktopType；Dart 桌面页轮询显示画面、触摸注入坐标、文本输入；guest-packages.sh 增加 xvfb/xdotool/imagemagick。ADR-009 记录该方案；build 49389215532 成功。
- MCP stdio server/client 已加入（115 项测试通过）。

## 2026-12-15（上游同步）
- 用 GitHub tree/blob API 同步上游 main：351 个改动文件、27 个新增；保留本地 Linux/团队/MCP 新文件；对 5 个交集文件（DshFlutterEngine.kt、DshProcess.kt、settings_pages.dart、spots.dart、docs/architecture.md）重新应用本地改动。版本升到 1.9.2+1；本地 Node 测试 115 通过。
