# 功能清单（Feature Inventory）

- 统计口径：`app/lib/ui/` 下实际页面/组件目录、`app/lib/state/` 状态文件、`app/lib/ui/features/feature_catalog.dart` 与 `app/lib/ui/settings/index/spots.dart`。
- 目录规模（文件数）：ui/chat 180、ui/companion 26、ui/plugins 64、ui/settings 52、ui/phone 29、ui/tavern 67、ui/fx 55、ui/common 51、ui/features 21、ui/engine_settings 17、ui/onboarding 14、ui/remote 14、ui/engine 12、ui/web 11、ui/session 10、ui/share 10、ui/linux 7、ui/workspace 7、ui/files 4、ui/terminal 5、ui/speech 6、ui/agents 4、ui/teams 1、ui/team_os 1、ui/mcp 1、ui/cordis 2、ui/bots 28、ui/workshop 24。
- `feature_catalog.dart` 的「全部功能」共 29 个 `FeatureItem`（含一个动态插件面板项），按 10 个 `FeatureSection` 分组。
- 设置索引 `spots.dart` 共 49 个 `SettingsPageId`，48 个有 `SettingsPageMeta`（hub 为根）。

## 1. 核心功能矩阵

| 领域 | 用户可见功能 | UI 入口（源码） | 状态/逻辑 | 数据与服务 | 重构处理 |
|---|---|---|---|---|---|
| 启动与外壳 | 启动画面、首次引导、官方渠道提示、本机/远程主机选择、API Key 引导、主界面 | `ui/launch/`、`ui/onboarding/`、`ui/shell/root_gate.dart` | `launch/launch_state.dart`、`state/onboarding_state.dart`、`state/runtime_state.dart`、`state/hosts_state.dart` | `dsh/runtime`、`dsh/launch`、`dsh/startup`；本机引擎生命周期 | 保留流程与判据；视觉换肤、品牌启动图与欢迎页 |
| 三模式切换 | 工作 / 伙伴 / 酒馆；网页界面与原生界面切换 | `ui/modes/mode_switch.dart`、`ui/web/mode_home.dart` | `state/app_mode_state.dart`、`state/ui_mode_state.dart`、`state/slim_mode_state.dart` | 本地设置；深链；Web 页面容器 | 保留 `openAppMode` 与模式页；统一入口卡片与文案层级 |
| 首页与抽屉 | 最近会话、抽屉分组、快捷面板、搜索、新建对话 | `ui/shell/home_shell.dart`、`sessions_drawer.dart`、`quick_panel.dart`、`session_search_page.dart` | `state/sessions_state.dart`、`state/drawer_view_state.dart`、`state/quick_panel_state.dart`、`state/session_search.dart` | 会话列表 API、搜索、当前会话选择 | 重点改造首页/抽屉/快捷面板视觉；保留手势与自适应布局 |
| 对话 | 发送/流式回复、工具调用、审批/提问、取消、重试、编辑重发、分支/版本、上下文压缩 | `ui/chat/chat_screen.dart`、`chat_list.dart`、`chat_rows.dart`、`render/`、`composer` 等 | `state/chat_state.dart`、`reply_versions_state.dart`、`regenerate.dart`、`chat_compaction.dart` | `DshClient.prompt`、`session/control`、WS Mux `$events`、`Transcript` | 只改视觉与布局，不触碰状态机、事件顺序、requestId 去重 |
| 消息渲染 | Markdown、代码高亮、LaTeX、表格、图片/附件、工具卡片、可视化回复、dsh-ui 卡片 | `ui/chat/render/`、`ui/chat/dsh_ui/`、`ui/chat/widgets/` | `state/attachments.dart`、`state/image_snapshots.dart`、`dsh_ui_model.dart` | `dsh/media`、`dsh/files`、插件视图协议 | 统一纸墨/淡彩配色与圆角；保留渲染器与插件 DSL |
| 会话管理 | 会话详情、时间线、产物、导出、删除、备份、回放、置顶/重命名等 | `ui/session/`、`ui/replay/`、`ui/shell/sessions_drawer.dart` | `session_detail_state.dart`、`timeline_state.dart`、`session_export.dart`、`session_deletion_state.dart`、`session_backup_state.dart` | `session/*` API、`dsh-go-bridge` 删除路由、`dsh_remote` 备份 | 视觉统一；保留删除能力探测与二次确认 |
| Agent / 团队 | 子代理、Agent 团队、任务板、团队空间、BOT 团队、团队预设、思维图谱/追踪 | `ui/agents/team_page.dart`、`ui/teams/`、`ui/team_os/team_space_page.dart`、`ui/bots/`、`ui/trace_map/`、`ui/features/skills_page.dart` | `state/agents_state.dart`、`bots_state.dart`、`preset_editor_state.dart`、`state/features_state.dart` | `agents_api`、`agent_team_api`、`dsbot_api`、`session/control` | 统一卡片、头像、状态徽标；保留任务/流式订阅 |
| 工作区与文件 | 工作区列表/绑定、文件浏览、附件、产物、文件选择/保存 | `ui/workspace/workspaces_page.dart`、`ui/files/files_page.dart`、`ui/session/session_artifacts.dart` | `state/workspaces_state.dart`、`workspace_state.dart`、`artifact_files.dart`、`artifacts.dart` | `workspaces_api`、`dsh/files`、`dsh/native-files`、`dsh/web-files`、`DshDocumentsProvider` | 列表/空状态/工具条统一；保留路径与授权语义 |
| 终端与后台任务 | 终端（xterm）、会话终端、任务列表、作业跟随/取消、定时自动化 | `ui/terminal/terminal_page.dart`、`ui/features/jobs_page.dart`、`schedules_page.dart`、`schedule_editor/` | `state/terminal_state.dart`、`schedule_editor_state.dart` | `terminal_api`、Bridge/引擎作业、PTY、exec host | 终端主题与工具栏统一；保留 PTY 尺寸/取消语义 |
| Skill | 技能目录、详情、技能变更通知、斜杠命令 | `ui/features/skills_page.dart`、`ui/chat/slash_palette.dart` | `state/features_state.dart`、`commands_state.dart`、`phone_skills_state.dart` | `features_api`、Host `skills/change`、技能安装器 | 统一列表/标签/空状态；不改技能读取与通知机制 |
| Plugin / Cordis | 插件市场、已装插件、插件详情、座位、Web 岛屿、插件配置、Cordis 页面 | `ui/plugins/plugins_screen.dart`、`plugin_detail_sheet.dart`、`seats/`、`islands/`、`ui/cordis/cordis_page.dart` | `state/plugins_state.dart`、`plugin_config/`、`cordis_state.dart`、`market_stats.dart` | Bridge `/dsh-go/v1/{contributions,views,invoke,assets,stream,media,files,plugin-config}`、SDK、市场 Worker | 统一插件卡片与市场视觉；保留协议与沙箱 |
| MCP | 自定义 MCP 服务器、主机 MCP 服务器、工具列表/授权 | `ui/plugins/mcp/`、`ui/mcp/` | `state/custom_mcp_state.dart`、`mcp_host_servers_state.dart`、`mcpTools` 设置页 | `custom_mcp_api`、`mcp_servers_api`、Bridge `mcp-server-*` | 统一表单/列表；保留密钥与连接测试语义 |
| 模型与供应商 | 模型列表、默认模型、供应商配置、API Key、连接器、余额/用量 | `ui/providers/providers_page.dart`、`ui/access/`、`ui/account/`、`ui/plugins/connectors_page.dart` | `state/providers_state.dart`、`models_state.dart`、`provider_keys.dart`、`balance_state.dart`、`account_state.dart` | `providers_api`、`models` API、`connectors_api`、`flutter_secure_storage`、账户主站 | 统一设置卡片与分组；不展示/落盘明文密钥 |
| 引擎与参数 | 引擎启动/停止/重置、升级、参数、子代理/循环/Shell 设置、插件清单、安全模式 | `ui/engine/engine_screen.dart`、`ui/engine_settings/`、`ui/safe_mode/`、`ui/settings/index/spots.dart` | `state/engine_control.dart`、`engine_settings_state.dart`、`exec_host_state.dart`、`safe_mode_state.dart` | `dsh/runtime`、`runtime/*.kt`、`engine_settings_api`、Bridge `exec-hosts` | 视觉统一；保留危险操作确认与错误码 |
| 设置中心 | 49 个设置页：模型/权限/个性化/回复偏好/预设/手机/Linux/MCP/团队/搜索/媒体/插件/外观/宠物/界面/通知/语音/性能/后台/系统访问/隐私/共享/引擎/远程/关于/账号 | `ui/settings/settings_screen.dart`、`settings/index/spots.dart`、`settings/index/settings_pages.dart`、`ui/settings/search/` | 各 `state/*_state.dart`；`settings_state.dart`；搜索索引 | 本地设置 + Host 设置 + Bridge | 保持 49 个 id、分组、深链与搜索；统一页面骨架与行样式 |
| 外观与品牌 | 主题包、配色预设/自定义/壁纸取色、明暗模式、字体、壁纸、动效、密度、桌宠 | `ui/settings/`（appearance/pets/interface）、`ui/theme/`、`ui/wallpaper/`、`ui/pets/`、`ui/workshop/` | `state/appearance_state.dart`、`wallpaper_state.dart`、`tile_style_state.dart`、`state/pets`、`themes/theme_library.dart` | 本地主题库、`dsh/dynamic_color`、`dsh/wallpaper`?（以实际通道为准）、`assets/pets/whale-girl` | **本次核心**：新增大肥鱼主题包、默认纸墨淡彩、品牌组件与启动图 |
| 手机操控 | 手机控制开关、任务/预览/轨迹、技能录制、系统操作（闹钟/计时/日历/短信草稿/分享/导航/设置）、不打扰、ADB/Shizuku、解锁/屏幕观察 | `ui/phone/phone_control_screen.dart`、`system_actions_page.dart`、`dnd_mode_page.dart`、`phone/` 子页 | `state/phone_state.dart`、`phone_skills_state.dart`、`phone_operator_state.dart`、`phone_operator_settings.dart`、`phone_overlay_prefs.dart` | `dsh/phone`、`/events`、`/preview`、`/operator`、`/trace`、`PhoneGuest.kt`、`SafetyGate`、无障碍/Shizuku/ADB | 统一页面与权限说明；不得绕过 SafetyGate 或删减权限 |
| Linux 工作台 | 环境、工作台、桌面、软件、图形、日志、权限、快照 | `ui/linux/`（7 文件） | `linux/linux_state.dart`、`state/ohos_linux_state.dart` | `dsh/linux`、`/events`、`LinuxPlugin`、Debian rootfs、PRoot/CHROOT、Xvfb/XFCE、Box64 | 统一工作台视觉；保留 rootfs 校验、挂载白名单与降级原因 |
| 语音与通话 | 语音输入、实时通话、TTS/ASR、朗读、字幕、声音/触感 | `ui/speech/voice_call_page.dart`、`ui/chat/voice/`、`ui/voice/`、`ui/speech/` | `voice_state.dart`、`streaming_asr_state.dart`、`voice_settings.dart`、`voice_scribe_settings.dart`、`state/feel` | `dsh/voice`、`dsh/speech`、`dsh/streaming_asr`（OHOS）、Bridge `/speech`、sherpa_onnx、原生 `VoiceCallService` | 统一录音/通话 UI 与品牌色；保留音频焦点与权限 |
| 媒体生成与图库 | 图片/视频生成、模型目录、生成任务、图库、附件预览 | `ui/chat/`、`ui/media/`（如存在，按 state 目录）、`ui/files/` | `state/media_generation.dart`、`media_catalog.dart`、`image_snapshots.dart` | `runtime/media/dsh-media/`、`dsh/media`、`dsh/media_video`、`dsh/native-media` | 统一生成卡片与占位；保留任务取消/预算 |
| 通知与桌面集成 | 通知、通知操作、计时器、实时活动、小组件、快捷方式、磁贴、桌面图标 | `ui/notify/`、`ui/pets/`、`ui/launch/` | `state/notify_state.dart`、`launch_screen_state.dart`、`live_activity_state.dart`、`state/icon_shortcut_state.dart` | `dsh/notify`、`dsh/notify/actions`、`dsh/notify/taps`、`dsh/launch`、`dsh/launcher_icon`、`dsh/pet_overlay`、`dsh/picture_shortcut` | 通知图标/颜色与品牌一致；不改通知渠道与 action 语义 |
| 伙伴小屋 | 伙伴对话、记忆、提醒、常驻、通知留意、地图、屏幕观察、桌宠、门廊社交 | `ui/companion/`（26 文件）、`ui/pets/` | `state/companion_agent_state.dart`、`companion/`（memory/initiative/always_on/residency）、`state/pets` | `dsh/companion*`、Bridge `/companion/*`、`services/share-worker`（盲信箱/海洋脉冲） | 视觉统一与头像/IP 强化；不改记忆/隐私边界 |
| 酒馆 Roleplay | 角色卡、世界书、宏、正则、酒馆会话、导入 | `ui/tavern/`（67 文件） | `tavern/`、`state/` 相关 | `packages/dsh_tavern`（SillyTavern 兼容）；零本机运行时也可用 | 保留全部角色卡/导入行为；视觉统一、不破坏文本排版 |
| 分享与社区 | 分享码、托管链接、分享卡片、论坛、社区、个人主页 | `ui/share/`、`ui/share_code/`、`ui/share_hosted/`、`ui/forum/`、`ui/community/`、`ui/share/profile_share_sheet.dart` | `share_code/conversation_redact.dart`、`share_hosted/hosted_client.dart`、`forum/` | `services/share-worker`、论坛 Discourse API、`dsh/share`、`dsh/links` | 统一卡片/预览视觉；保留脱敏与端到端加密 |
| 创意工坊 | 工坊浏览、主题/宠物/插件发布、安装、依赖、审核、回执 | `ui/workshop/`（24 文件） | `workshop/*`、`state/workshop_*`、`market_stats.dart` | `services/share-worker`、`themes/theme_library.dart`、`pets/`、插件安装器 | 统一商店卡片与作者信息；保留安装/升级安全 |
| 远程与账号 | 远程主机、配对、SSH、Relay、远程 WebUI、会话备份、设备管理、账号 | `ui/remote/`（14 文件）、`ui/account/` | `state/hosts_state.dart`、`connection_state.dart`、`remote_pairing_state.dart`、`remote_web_state.dart`、`account_state.dart` | `packages/dsh_remote`、`dartssh2`、账户主站、设备 Hub API | 统一主机卡片/连接状态；票据禁入 URL/日志 |
| 更新与诊断 | 更新检查/下载/安装、诊断包、错误日志、关于、许可 | `ui/update/`、`ui/settings/diagnostics`、`ui/settings/about_page.dart` | `state/update_state.dart`、`diagnostics/`、`state/app_info.dart` | `dsh/update`、`dsh/diagnostics`、GitHub Releases/下载服务 | 视觉统一；保留校验、签名与错误上报脱敏 |
| 搜索与全局入口 | 会话搜索、设置搜索、全部功能目录、深链打开 | `ui/shell/session_search_page.dart`、`ui/settings/search/`、`ui/features/all_features_page.dart`、`links/page_links.dart` | `state/session_search.dart`、`settings/index`、`ui/features/feature_catalog.dart` | 本地索引 + Host 搜索 API；`dshgo://open/*` | 保留全部 id 与深链；统一搜索与目录视觉 |

## 2. 「全部功能」目录（29 项）

来自 `app/lib/ui/features/feature_catalog.dart` 的 `FeatureItem.id`：

`session-detail`、`artifacts`、`files`、`terminal`、`export`、`jobs`、`plan-goal`、`skills`、`subagents`、`reference`、`schedules`、`plugins`、`cordis`、`agent-team`、`cot-translation`、`voice-input`、`forum`、`community`、`ds-bot`、`share-profile`、`search`、`workspaces`、`web`、`models`、`permission`、`phone`、`remote`、`system-actions`、`plugin-panel:${o.package}#${o.cell}`。

可深链打开的非设置页面（`catalogPageLinks`，`links/page_links.dart:33`）：`schedules`、`cordis`、`agent-team`、`forum`、`community`、`ds-bot`、`workspaces`；另有 `companion`、`tavern`（main.dart 注册）。

## 3. 设置页索引（49 个 `SettingsPageId`）

- 根与 AI：`hub`、`models`、`permission`、`personalization`、`replyPrefs`、`agentPresets`。
- 能力：`phone`、`phoneAppRules`、`phoneAlwaysAllow`、`phoneAndroidShell`、`phoneDnd`、`phoneSkills`、`phoneUnlocks`、`systemActions`、`linuxEnvironment`、`linuxWorkbench`、`linuxDesktop`、`linuxSoftware`、`linuxGraphics`、`linuxLogs`、`linuxPermissions`、`linuxSnapshots`、`mcpTools`、`teamPresets`、`webSearch`、`media`、`plugins`。
- 外观：`appearance`、`pets`。
- 通用：`interface`、`notifications`、`voice`、`voiceReading`、`performance`、`background`、`systemAccess`、`privacy`、`sharedLinks`。
- 主机：`engine`、`remote`、`engineParams`、`subagent`、`agentLoop`、`shell`、`pluginInventory`。
- 帮助与账号：`allFeatures`、`diagnostics`、`about`、`account`。

## 4. 必须保持不变的能力语义

- 所有对话发送/流式/取消/审批/重试/去重语义（`state/chat_state.dart`）。
- 所有 Host/引擎错误码与 Bridge 路由（`/dsh-go/v1/*`），以及本机/SSH/Relay 传输兼容。
- 数据库、preferences key、主题包 id 与 JSON schema；新主题只新增 id，不修改旧 id 语义。
- 权限申请、SafetyGate、Shizuku/ADB/无障碍/媒体投射/悬浮窗的用户确认流程。
- 生成物流程：l10n、技能目录、SDK 类型、回放查看器等只通过生成器修改。
- 现有测试、golden 与 `import_direction` 架构约束。