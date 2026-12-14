# 架构审计（Phase 0）

## 现有分层

- Flutter UI：`app/lib/ui/**`（shell/home_shell、chat、bots、agents、phone、settings、plugins、terminal、speech、pets 等）。
- 状态：`app/lib/state/**`（Riverpod Notifier，如 `bots_state.dart` 的 `DsBotController`/`BotChatController`/`RoomChatController`，`agents_state.dart` 的 `TeamController`/`TeamSnapshot`）。
- 原生桥：`DshFlutterEngine.kt` 创建 FlutterEngine 并注册插件；`RuntimePlugin.kt` 暴露 MethodChannel `dsh/runtime`、EventChannel `dsh/runtime/events`。
- Android 运行时：`app/android/.../runtime/`（RuntimeController、RuntimeInstaller、DshProcess、TarExtractor、RootStarter/PrivilegedDisplayCore、PhoneStorage 等）。
- Linux 客体：`runtime/`（`direct/*.mjs` 路径映射、DNS、进程；`ohos/phone/tools.mjs` 的 `ctx.tools.register` 工具注册范式；`patches/` 补丁链）。
- AI/团队：DSH Go 已有子代理与 TeamController、bots 状态与页面；MCP 配置在 `custom_mcp_state.dart`。

## 规划要求与现有差距

| 规划层 | 现有 | 差距 |
|---|---|---|
| Linux Runtime | PRoot + Ubuntu 24.04 + direct/tawcroot | 缺 Debian 13 RootFS 管理器、Root/CHROOT 模式、Root Helper、会话/挂载清理 |
| Linux Desktop | 无（iOS 的 LinuxSection 仅 Alpine 参考） | 缺 XFCE/X11 服务与嵌入显示、输入/剪贴板/音频/GPU |
| 软件中心 | 无 | 缺 APT 界面与 `.desktop` 扫描 |
| 兼容层 | 无 | 缺 Box64 打包与 x86_64 启动 |
| AI Core | 已有模型配置/多协议 | 需补 Responses API 字段、按 Agent 选模型、加密 Key 审计 |
| Agent/团队 | 已有 bots/agents 页面与 TeamController | 需统一 Team Engine 接口、CrewAI/CAMEL 适配、8 预设角色 |
| MCP | 已有 `custom_mcp_state.dart` | 需统一工具注册中心、权限与审计 |
| UI | DSH Go 原生导航与抽屉 | 需三主页面（聊天/BOT 团队/Linux 工作台）与 17 项抽屉入口 |

## 关键决策依据

- 复用现有 `RuntimeController`/`RootStarter`/`PrivilegedDisplayCore` 的受控 `su -c app_process` 模式，不新增任意 root shell。
- 新增 `LinuxPlugin`（`dsh/linux`）与原插件并列注册，不改原通道协议。
