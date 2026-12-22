# 业务调用链（Business Call Chains）

- 本文件记录重构前的真实调用链与不可破坏的语义。源码与测试为唯一事实源；官方架构矩阵见 `docs/architecture.md` §2.3、§3。
- 统一约定：UI 只读状态/调用 `ref.read(...notifier)`；跨页状态放 `app/lib/state/`；网络经 `packages/dsh_client` 或 `packages/dsh_remote`；平台能力经 `dsh/*` 通道。

## 1. 启动、引导与本机引擎生命周期

```text
main.dart
  -> AppLanguageController.load / LaunchController.begin / LocalPaths.load
  -> DshApp -> RootGate
     -> runtimeStateProvider 镜像 dsh/runtime/events
     -> OnboardingPrefs（SharedPreferences）
     -> initialOnboardingStep(status, hasApiKey, prefs, hasCustomProvider)
          -> onboard flow / ModeHome
```

- **原生事实源**：Android `runtime/RuntimeController.kt` / `RuntimeInstaller.kt` / `EngineUpgrade.kt`；Dart `app/lib/runtime/runtime_state.dart` 只镜像事件，不自行判断安装状态。
- **启动触发**：`MainActivity.onCreate` → `LaunchStart.onActivityCreate(this)`；用户可在设置里控制「打开 App 时自动启动」。
- **引导步骤**：`ui/onboarding/`（welcome、officialChannels、slim、appearance、access、apiKey、runtime、finishing），`state/onboarding_state.dart` 持久化进度。
- **不变式**：运行时状态/升级事务由原生层负责；UI 不直接删除 `/root` 用户数据；启动失败可进入安全模式/远程主机，不重放未确认任务。

## 2. 对话发送、流式接收、审批与取消

**入口**：`ui/chat/chat_screen.dart` → Composer 提交 → `state/chat_state.dart:1524 send()`。

1. `ChatState.send()` 组装 prompt（文本、附件/图片、模型/模式等上下文），先写本地草稿/待发状态；
2. `client.prompt(sessionId, ...)`（`packages/dsh_client/lib/src/session_api.dart:463`）→ RPC `session/prompt`（POST `/api/session/prompt`），返回后表示进入 Agent inbox；
3. 下行：引擎 WebSocket `$events` → `DshMux`（首帧 `ready`）→ `DshClient.watch()` → `Transcript.apply()` → `ChatState` → `ChatList` / `ChatRowsCache` 渲染；
4. 流式增量/工具调用/审批/提问事件均由 transcript 投影；用户对审批/提问的应答经 `$events/result`，按 `eventId` 去重；
5. 取消/控制：`session/control`（`session_api.dart:995`，重连后重新订阅 baseline）→ `SessionControlHub` → `SessionPanelsController` → `ChatState.conversationContinuation`；
6. 失败继续：`ChatState.continueConversation`（`:1677`）调用 `client.continueConversation(sessionId)`，发送空 `session/prompt`，由 Host 复核队列与可继续性；
7. 发送结果未知时重发复用 `requestId`，不重复入模。

**错误语义**：业务错误为 HTTP 200 + `result.ok:false`，区分 `DshRemoteException` 与管道故障 `DshCarrierRefusedException`；每世代先快照、durable 事件 `seq` 严格连续。

**性能红线**（`docs/architecture.md:144`）：`ChatScreen.build` 仅 watch 单个 `select` 元组；全量 `ChatState` 只在 `ChatList.build` watch；`ChatRowsCache` 仅 draft 变化不清 `_built`；抽屉滑动不重建聊天。

**重构边界**：只调整输入栏、气泡、工具栏、空状态与配色；不得改变 send/control/continuation 顺序、去重、重试与渲染缓存策略。

## 3. 会话列表、搜索、删除、导出与备份

- **列表**：`ui/shell/sessions_drawer.dart` ← `state/sessions_state.dart` ← `listSessions()`；`session_list_refresh.dart` 在缺事件时仅对前台可见且就绪列表补读。
- **搜索**：`ui/shell/session_search_page.dart` ← `state/session_search.dart` ← Host 搜索 API / 本地索引；选择结果写入 `currentSessionProvider`。
- **删除**：`state/session_deletion_state.dart` 先读 Bridge `/sessions/deletion` 的 `supported:true`，再调用安全删除；结果以 Host 返回为准，不乐观删除。
- **导出**：`state/session_export.dart` / `ui/features/session_export_page.dart`；分享导出前经 `share_code/conversation_redact.dart` 脱敏。
- **备份**：`state/session_backup_state.dart` + `packages/dsh_remote` 的 `session.transfer.*`；`remote/session_backup/backup_store.dart` 加密保存成功或待核对的部分结果。
- **不变式**：删除/备份失败必须给稳定错误码；未知结果不自动重推；不把敏感内容写进日志/URL。

## 4. 模型、供应商与引擎设置

- **入口**：`ui/providers/providers_page.dart`、`ui/access/`、`ui/settings/index/spots.dart` 的 `models`/`permission`/`engine`/`engineParams` 等页。
- **状态**：`state/providers_state.dart`、`models_state.dart`、`provider_keys.dart`、`balance_state.dart`、`state/engine_settings_state.dart`、`state/settings_state.dart`。
- **调用**：`providers_api.dart`、`engine_settings_api.dart`、`features_api.dart`、`account_notifications_api.dart` 经当前 `DshClient` 发 RPC；本机/SSH 走 `DshHttpCarrier`，远程走 `RemoteTunnelCarrier`。
- **密钥**：API Key 进 `flutter_secure_storage`（经 `dsh/secrets` 或对应封装），不在界面明文回显、不入日志。
- **引擎设置**：Host 设置按 namespace 读取/写入；`engineField` 条件控制设置项展示；未知字段保持 Host 原样。
- **不变式**：不改模型 ID、API 地址、provider 协议、发现请求头生成逻辑；重建 UI 只复用既有调用。

## 5. Agent 团队、子代理、BOT 与任务视图

- **入口**：`ui/agents/team_page.dart`、`ui/teams/`、`ui/team_os/team_space_page.dart`、`ui/bots/bots_page.dart`、`ui/trace_map/`、`ui/features/jobs_page.dart`。
- **状态**：`state/agents_state.dart`（`TeamController`，读取 `session/projections` 的 `agentTeam`）、`state/bots_state.dart`、`state/preset_editor_state.dart`。
- **开关**：`packages/dsh_client/lib/src/agent_team_api.dart` 的 `agentTeams/setEnabled`；变化经 `session/control` 传播。
- **任务板**：按根会话读取 `agentTeam`，不另建 `agentTeams/listTasks`；子代理/团队任务持续订阅，切换 `HomeShell._space` 不中断流。
- **BOT 团队**：`ui/teams/` + `state/bots_state.dart` + `dsbot_api.dart`；定时自动化由 `schedules` 页面与 `schedule_editor_state.dart` 走 Host 调度。
- **不变式**：Control 变化不重放已接纳工具调用；团队开关对 Remote 保持允许但响应超大不重派；UI 重构不修改投影字段。

## 6. 工作区、终端、文件与后台任务

- **工作区**：`ui/workspace/workspaces_page.dart` ← `state/workspaces_state.dart` / `workspace_state.dart` ← `workspaces_api.dart`；授权工作区由 Host 记录，OHOS 另有 `AuthorizedWorkspacesPlugin.ets`。
- **文件**：`ui/files/files_page.dart`、`ui/session/session_artifacts.dart` ← `state/artifact_files.dart` / `artifacts.dart` ← `files_api.dart`；Android `DshDocumentsProvider` + `FileProvider` 提供 SAF/打开文件。
- **终端**：`ui/terminal/terminal_page.dart` ← `state/terminal_state.dart`（`TerminalWorkspace`）← `terminal_api.dart`（Host `harness.terminal.v1`）；xterm 解析输出、PTY resize、输入/取消；持久化 `terminal.shell`、`terminal.fontSize`。
- **作业**：`ui/features/jobs_page.dart` ← 会话作业投影 / Host follow；所有者销毁时 follow 以终态投影结束，取消观察者只结束订阅。
- **不变式**：终端尺寸、取消一次转发一次、PTY 路径不做二次解释；工作区文件路径保持 Host 权威。

## 7. Skill、Plugin、MCP 与 Cordis

- **Skill**：`ui/features/skills_page.dart`、`ui/chat/slash_palette.dart` ← `state/features_state.dart` / `commands_state.dart` ← `features_api.dart`（`skills/list`、Host `skills/change`）；技能安装/管理仍由引擎 profile 与受控安装器完成。
- **Plugin**：`ui/plugins/plugins_screen.dart`、`plugin_detail_sheet.dart`、`seats/`、`islands/` ← `state/plugins_state.dart` / `plugin_config/` ← Bridge `/dsh-go/v1/{capabilities,inventory,occupancy,contributions,views,invoke,assets,stream,media,files,plugin-config}`；`ui/chat/dsh_ui/` 渲染声明式卡片。
- **Cordis**：`ui/cordis/cordis_page.dart` ← `state/cordis_state.dart`；配置与插件操作走 Bridge 既有接口。
- **MCP**：`ui/plugins/mcp/`、`ui/mcp/` ← `state/custom_mcp_state.dart`、`mcp_host_servers_state.dart` ← `custom_mcp_api.dart`、`mcp_servers_api.dart`；密钥/命令字段按 plugin-config 安全规范编辑。
- **不变式**：插件协议、SDK 契约、市场审核与沙箱边界不在本次 UI 重构修改；`dsh-go-ui` skill 的 `ui.json` 仅用于 dsh-go 原生配置，不套用到当前 Flutter 源码。

## 8. 手机操控与系统操作

```text
引擎 MCP 工具调用
  -> PhoneGuest.kt 注入 MCP（/opt/dsh-app/phone/{relay.cjs,phone.patch.yml}）
  -> PhonePlugin (dsh/phone) -> PhoneCore / PhoneTasks
  -> SafetyGate（最终审批门）
  -> a11y/（无障碍 + OCR + 浮层） / background/（Shizuku/ADB 虚拟屏） / shell/
```

- **UI 入口**：`ui/phone/phone_control_screen.dart`、`system_actions_page.dart`、`dnd_mode_page.dart`、`ui/phone/` 下任务/预览/轨迹/技能页；状态在 `state/phone_state.dart`、`phone_skills_state.dart`、`phone_operator_state.dart`、`phone_operator_settings.dart`、`phone_overlay_prefs.dart`。
- **通道**：`dsh/phone`、`/events`、`/preview`、`/operator`、`/trace`；系统操作 Intent 经 `mcp__phone__intent` 对应链路或 Android 原生实现（以源码为准）。
- **安全语义**：首次权限/敏感操作需用户确认；批次保留 Agent/turn 目标与取消信号；失败结果不自动跨路线重放；已接纳工具调用不重放；`SafetyGate` 不可绕过。
- **重构边界**：不新增/删除权限；不改变任务授权文案中的后果说明；只统一界面与状态提示。

## 9. Linux 工作台与 root/rootfs

- **入口**：`ui/linux/`（环境、工作台、桌面、软件、图形、日志、权限、快照）← `linux/linux_state.dart` ← MethodChannel `dsh/linux` + EventChannel `dsh/linux/events`。
- **原生**：`LinuxPlugin`、`LinuxCapabilities`、`DebianInstaller`（校验/staging/原子切换）、`LinuxSessionManager`（PRoot/CHROOT）、`LinuxRootHelper`（受控 su app_process，白名单）、`LinuxDesktopManager`（Xvfb + XFCE + 截屏流）、`LinuxPackageManager`（APT + .desktop）。
- **数据**：应用私有 `files/linux/{debian13/rootfs,sessions,logs,snapshots,config}`；默认不挂共享存储/块设备；CHROOT 条件不满足降级 PRoot 并显示原因。
- **不变式**：rootfs 留在应用私有目录；mount 白名单；禁止 `setenforce 0`/写系统分区/刷内核/任意宿主 shell；Agent/MCP 不直接调用 RootHelper。

## 10. 语音、实时通话与媒体生成

- **语音**：`ui/speech/voice_call_page.dart`、`ui/chat/voice/`、`ui/voice/` ← `state/voice_state.dart`、`streaming_asr_state.dart`、`voice_settings.dart`、`voice_scribe_settings.dart`；原生 `dsh/voice`、`dsh/speech`、`dsh/streaming_asr`（OHOS）与 Bridge `/dsh-go/v1/speech/{tts,asr}`；音频焦点由原生协调器管理。
- **媒体生成**：`runtime/media/dsh-media/` ← `state/media_generation.dart`、`media_catalog.dart`、`dsh/media`、`dsh/media_video`、`dsh/native-media`；图片/视频缓存与附件预览有独立状态。
- **不变式**：不改变模型目录协议、预算/取消机制、音频采样格式；UI 仅使用已有状态。

## 11. 伙伴小屋、酒馆、分享与创意工坊

- **伙伴**：`ui/companion/` ← `state/companion_agent_state.dart` + `app/lib/companion/`（记忆 SQLite、通知留意、常驻、提醒、地图、屏幕观察、`social/`）↔ Bridge `/dsh-go/v1/companion/*` ↔ Worker `/api/fish/v1/*`、`/api/ocean/v1/pulse`、`/api/island/*`。
- **酒馆**：`ui/tavern/` ← `app/lib/tavern/` + `packages/dsh_tavern`；零本机运行时可用；角色卡/世界书/宏/正则不依赖 Host。
- **分享**：`ui/share/`、`share_code/`、`share_hosted/` ← 本地脱敏/加密 + Worker；托管链接密钥仅在 `#k=` 片段，不入 URL query/日志。
- **创意工坊**：`ui/workshop/` ← `workshop/` + `state/workshop_*` + `market_stats.dart` ↔ Worker；主题/宠物/插件安装保留回执、替换确认与依赖处理。

## 12. 更新、诊断与错误处理

- **更新**：`ui/update/update_sheet.dart`、`update_launch_check.dart` ← `state/update_state.dart` + `app/lib/update/` ↔ `dsh/update` 原生插件与下载服务；安装前校验签名/哈希，失败给原因。
- **诊断**：`ui/settings/` 的诊断页 ← `diagnostics/` + `appErrorCapture`；诊断包外发前人工复核并脱敏，密钥/token/cookie 不入库或展示。
- **错误展示**：业务错误文案由 `state/chat_error_text.dart`、`engine_error_text.dart`、`turn_failure_text.dart` 等映射；重构不得吞错、不得把失败渲染成成功状态。

## 13. 跨链不变量汇总

1. 所有网络请求保持原有 requestId、幂等键、重试/取消与错误码语义。
2. 敏感数据只存在安全存储/应用私有目录，不进日志、UI 明文、URL 或分享内容。
3. 不改变数据库 schema、preferences key、主题包已有 id、Bridge 路由、平台通道名、模型/API ID。
4. 涉及危险操作（删除、重置、安装、提权、更新、远程执行）仍保留明确确认与失败处理。
5. 每一阶段完成后跑对应静态检查、测试与云端构建；无真实运行证据的能力标记「未运行/待真机验证」。