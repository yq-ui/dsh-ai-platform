# 数据与服务地图（Data & Service Map）

- 本文件覆盖持久化、网络传输、Android 平台通道、后台组件、本机运行时与云端服务。
- 重构约束：不改数据库语义、协议字段、通道名、API 地址、模型 ID；不把密钥/token/cookie 写入日志或明文存储。

## 1. 本地持久化

| 存储 | 位置/实现 | 典型内容 | 源码入口 | 备注 |
|---|---|---|---|---|
| SharedPreferences | `shared_preferences`；Dart 侧 99 个文件引用 | 外观（`appearance.accent_source`、`appearance.preset`、`appearance.custom_color`、`appearance.theme_pack`、`appearance.notify_color`）、界面/密度/字体/主题模式、引导进度、终端字号 `terminal.fontSize`、终端 shell `terminal.shell`、各设置开关、草稿/最近状态等 | `app/lib/state/appearance_state.dart`、`settings_state.dart`、`terminal_state.dart`、`onboarding_state.dart` 等 | key 为兼容契约；新增 key 必须命名空间清晰、带默认值、不可与旧 key 冲突 |
| 安全存储 | `flutter_secure_storage`（7 个文件引用），平台通道 `dsh/secrets`（OHOS 专有） | API Key、账号凭据、远程连接密钥/令牌、插件敏感配置等 | `state/provider_keys.dart`、`secrets/`、`state/account_state.dart`、插件配置模块 | 不写入 SharedPreferences、不接受 UI 明文回显；分享/诊断前脱敏。注意：连接建立/变更时本机 API key 会经 `setProviderKey` 同步给 DSH Host（`connection_state.dart:128-167`），即“移动端安全存储”和“引擎持有/消费 key”是两段数据路径，不能假设 key 永不进入 rootfs |
| SQLite | `sqlite3`（3 个文件、4 处 open） | 伙伴记忆 `memory.sqlite`、通知频率 `notice-rate.sqlite`、门廊社交存储 `social_store.dart` | `app/lib/companion/companion_memory.dart`、`companion_notice_rate.dart`、`companion/social/social_store.dart` | schema/DAO 语义不可改；Flutter 进程使用捆绑 SQLite，原生提醒进程使用 Android SQLite（Manifest 注释） |
| 应用支持目录文件 | `path_provider` / `LocalPaths` | 用户主题包、字体、宠物包、图片/缓存、快照、日志、会话备份、工作区缓存 | `app/lib/runtime/local_paths.dart`、`themes/theme_library.dart`、`workshop/`、`remote/session_backup/backup_store.dart` | 目录布局由 `LocalPaths` 统一；不要自行拼接宿主路径 |
| Linux/rootfs 数据 | 应用私有 `files/linux/`、根文件系统内 `/root` | Debian 13 rootfs、Linux 会话、日志、快照、配置、用户工作区 | `app/lib/linux/linux_state.dart`、`app/android/.../linux/` | 用户 `/root` 在引擎升级时保留；不得清空 |
| 运行时产物 | `runtime/out/{abi}/assets`、`runtime/out-tawcroot/jniLibs` | 捆绑 DSH 引擎、Ubuntu/Debian rootfs、工具链、box64、libtawcroot.so | `app/android/app/build.gradle.kts` sourceSets | 由 `runtime/build-runtime.sh` 与 `ci/bake_extras.py` 生成，不手改 |
| 运行中状态 | Riverpod providers（内存） | 会话、聊天流、连接、模型、主题、运行时状态等 | `app/lib/state/` | 进程重启后由持久化层恢复；UI 不另建跨页状态 |

### 1.1 主题库与用户扩展数据

- `themes/theme_library.dart`：用户主题存放在应用支持目录 `themes/`，目录名 `user-*`；`ThemePack` JSON schema 校验由 `theme_pack_validator.dart` 负责；支持继承内置 pack。
- `themePackId`：`null` 表示默认玻璃主题，内置 id 当前为 `paper`、`bamboo-celadon`、`terminal-noir`、`sakura-card`、`amber-cafe`、`glacier-ink`；用户包 `user-*`。本次新增 `dafeiyu` 时不得改动旧 id。
- 宠物 `assets/pets/whale-girl/pack.json` 为随包授权的精灵包，动画帧来自 PNG 精灵表；`ui/theme/whale_girl_sprite.dart` 只做裁切播放，不联网。

## 2. 网络传输栈

| 载体 | 实现 | 适用场景 | 关键约束 |
|---|---|---|---|
| 本机 HTTP/WS | `DshHttpCarrier` 连接 `127.0.0.1`，token 换 cookie | 本机 DSH 引擎 | 仅本机回环；token 不落日志/URL |
| SSH 转发 | `packages/dartssh2` + `DshHttpCarrier` | 远程 SSH 主机 | 保留 host key/认证流程；不绕过权限 |
| Remote Relay / WebRTC / Noise IK | `packages/dsh_remote`、`RemoteTunnelCarrier` | 账号远程主机、NAT 穿透、P2P/TURN | 明文不离开 Noise；票据禁入 URL/持久化；只读端点才允许响应超大后重读 |
| 统一 RPC | `packages/dsh_client` 的 `DshRpc` / `DshClient` | `/api/*`，如 `session/prompt`、`session/control`、模型/供应商/工作区/插件 API | 业务错误可走 HTTP 200 + `result.ok:false`；超时/断线不自动重放未确认写操作 |
| WebSocket Mux | `DshMux` → `DshClient.watch()` → `Transcript` | `$events` 流式会话事件、审批/提问结果 | 首帧 `ready`；`seq` 严格连续；重连先快照 |
| Bridge HTTP/WS | `runtime/bridge/dsh-go-bridge` `/dsh-go/v1/*` | 原生插件、配置、删除、语音、exec-hosts、companion、usage | 响应 `{error:{code,message}}`；未知路由 404 `route-not-found` 作为旧桥判据 |
| 外部 HTTPS | 账号主站、Worker、插件市场、论坛、更新服务 | 登录、分享、工坊、市场、下载、统计 | 仅现有端点；不新增上报；敏感字段脱敏 |

### 2.1 核心客户端入口

- `packages/dsh_client/lib/dsh_client.dart`：连接、RPC、Mux、各领域 API（session/messages/transcript/agents/agent_team/workspaces/terminal/features/plugins/custom_mcp/mcp_servers/speech/account 等）。
- `packages/dsh_remote/lib/dsh_remote.dart`：RemoteAccount、Relay WS、WebRTC、Noise、RemoteTunnelCarrier、备份、远程 WebUI。
- `packages/dsh_tavern/lib/dsh_tavern.dart`：本地酒馆引擎（角色卡/世界书/宏/正则）。

## 3. 平台通道（Dart ↔ Android/iOS/OHOS）

Dart 源码中直接出现的 MethodChannel/EventChannel 名字字面量共 112 个（含测试专用通道，如 `test/*`）；真实生产通道以各端注册代码为准。主要生产通道族：

| 通道族 | 用途 | 主要 Dart 消费者 |
|---|---|---|
| `dsh/runtime`、`dsh/runtime/events` | 本机引擎状态/安装/启动/停止/升级事件 | `runtime/runtime_bridge.dart`、`state/engine_control.dart`、`root_gate.dart` |
| `dsh/app` | App 信息、前后台、系统信息 | `state/app_info.dart`、多处宿主 |
| `dsh/files`、`dsh/native-files`、`dsh/web-files`、`dsh/media`、`dsh/native-media`、`dsh/media_video` | 文件选择/保存/预览、图片/视频媒体 | `state/attachments.dart`、`media/`、`ui/files/` |
| `dsh/notify`、`/actions`、`/taps` | 本地通知、操作按钮、通知点击路由 | `state/notify_state.dart`、`ui/notify/` |
| `dsh/voice`、`dsh/speech`、`dsh/voice/events` | 语音输入、通话、TTS/ASR | `state/voice_state.dart`、`speech/`、`ui/speech/` |
| `dsh/phone`、`/events`、`/preview`、`/operator`、`/trace` | 手机操控任务、事件、预览、操作者、追踪 | `state/phone_state.dart`、`ui/phone/` |
| `dsh/linux`、`dsh/linux/events` | Linux 环境/会话/桌面/软件/日志 | `linux/linux_state.dart`、`ui/linux/` |
| `dsh/companion`、`dsh/companion/always_on`、`dsh/companion_embeddings`、`dsh/companion_maps`、`dsh/companion_reminders`、`dsh/companion_screen/state`、`dsh/companion_voice`、`dsh/companion_widget` | 伙伴常驻、记忆向量、地图、提醒、屏幕观察、通话、桌面组件 | `companion/`、`state/companion_agent_state.dart`、`ui/companion/` |
| `dsh/pet_overlay` | 悬浮桌宠 | `pets/pet_overlay_bridge.dart`、`ui/pets/` |
| `dsh/links`、`dsh/share`、`dsh/shortcuts`、`dsh/launch`、`dsh/launch-late`、`dsh/launch_clip`、`dsh/launcher_icon` | 深链、分享、快捷方式、启动画面/图标 | `links/`、`ui/launch/`、`ui/share/` |
| `dsh/update` | APK 更新检查、下载、安装 | `state/update_state.dart`、`update/` |
| `dsh/diagnostics`、`dsh/usage`、`dsh/performance`、`dsh/performance/events` | 诊断、匿名统计、性能/刷新率 | `diagnostics/`、`usage/`、`performance/` |
| `dsh/secrets`（OHOS 专有）、`dsh/guest`、`dsh/phone_link`、`dsh/startup`（iOS 专有）、`dsh/streaming_asr`、`dsh/attachment-files`、`dsh/authorized-workspaces`、`dsh/paste` | 三端专属能力 | 仅对应平台分支 |
| `dsh/dynamic_color` | 系统壁纸取色 | `state/appearance_state.dart` |
| `dsh/islands`、`dsh/picture_shortcut`、`dsh/cutout-files` 等 | 插件岛屿、图片快捷方式、剪贴板文件 | 插件/启动入口 |

> 具体注册见 `app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/DshFlutterEngine.kt` 与同目录插件类；新增或改名通道必须三端同步并跑 `python3 -B tooling/ios/test-channel-contract.py`。

## 4. Android 宿主与后台组件

- **MainActivity**：FlutterActivity；单例引擎缓存（`DshFlutterEngine.getOrCreate`，id=`dsh-main`），滑掉任务不销毁引擎；`shouldDestroyEngineWithHost() = false`；`onCreate` 触发 `LaunchStart` 和 `LaunchScreen`。
- **本机运行时数据**：`RuntimeInstaller` 解包到 app 私有 `filesDir/runtime/rootfs`（staging 后替换，保留用户 Linux home/包数据库）；`RuntimeController` 日志 `filesDir/runtime/logs/dsh.log`、LKG `filesDir/runtime/lkg/lkg.json`，其余恢复偏好（safe mode/failure/service recovery）在 Android SharedPreferences。`DshProcess` 从子进程输出解析 token URL，探测 loopback socket 后才通知 ready；Dart `connection_state.dart:87-145` 在 running 且 URL/token 就绪后才连接，Mux ready 等待 20s。
- **主机与凭据**：SSH 主机配置在 SharedPreferences `remote_ssh_hosts`（`hosts_state.dart:90-116`）；host secrets 走 `SecretStore`，注释标明 Android 侧为 Keystore-backed；SSH host-key 必须在 UI 先确认，未知 key 连接时 fail closed。
- **进程边界**：DSH runtime 是 app 私有 rootfs 中启动的子进程，未在 Manifest 声明独立 Android process；`:companion_reminder` 是独立 Android 进程（提醒 receiver/job），单独打开既有 companion SQLite，而 Flutter 进程使用 bundled SQLite（Manifest:398-414）。
- **DshFlutterEngine**：注册所有平台插件、共享引擎。
- **前台服务**：`runtime.DshService`（本机引擎保活，specialUse|location）、`remote.RemoteBackgroundService`（远程连接保活，specialUse|location）、`pet.PetOverlayService`（悬浮桌宠，specialUse）、`speech.VoiceCallService`（后台通话，microphone）、`companion.CompanionAlwaysOnService`（伙伴常驻，specialUse）、`phone.CompanionScreenProjectionService`（媒体投射）。
- **无障碍/手机操控**：`phone.a11y.PhoneA11yService`（BIND_ACCESSIBILITY_SERVICE）、`phone.a11y.A11yKeeper`、`phone.background.PrivilegedKeepJob`、`phone.background.BackgroundProbeActivity`（INJECT_EVENTS 保护）、`phone.selfcheck.PhoneSelfCheckTargetActivity`。
- **通知/小组件/快捷入口**：`notify.NotifyActionReceiver`、`notify.TimerAlarm`、`companion.NoticeListener`、`companion.CompanionWidgetProvider`、`tile.NewChatTileService`、`shortcuts.EntryActivity`、`links.LinkTrampolineActivity`、`share.ShareActivity`。
- **Provider**：`files.DshDocumentsProvider`（DOCUMENTS_PROVIDER，MANAGE_DOCUMENTS 保护）、`androidx.core.content.FileProvider`（files）、`rikka.shizuku.ShizukuProvider`（INTERACT_ACROSS_USERS_FULL）。
- **启动器别名**：`LauncherMist`、`LauncherMistAlt`、`LauncherNight`、`LauncherFrost`、`LauncherInk`，默认仅 `LauncherMist` 启用；改品牌图标时需覆盖各 mipmap/别名资源，但不得改别名名或组件类名。

## 5. 本机引擎与运行环境

- Android 本机引擎三种启动路线：PRoot、direct、tawcroot（`runtime/RuntimeController.kt`、`DirectLaunch.kt`、`runtime/tawcroot/`）。
- 引擎层由 `RuntimeInstaller.kt` + `EngineUpgrade.kt` 事务替换；`ENGINE_PATHS` 与 `runtime/lib/rtbuild.py` 对齐；用户 `/root` 保留。
- `runtime/build-runtime.sh` 构建 `runtime/out/{abi}/assets`；`Runtime` revision 当前由 workflow 设置 `RUNTIME_REVISION: r21`。
- Linux 工作台使用 Debian 13 rootfs + PRoot/CHROOT，桌面为 Xvfb + XFCE；Box64 用于 x86 二进制兼容；`runtime/linux/` 提供策略/工具目录/执行器/会话/包管理。
- 云端 Worker：`services/share-worker/` 提供分享、下载、市场/工坊、盲信箱、海洋脉冲、鲸屿认领、统计；论坛由 `infra/forum/` Discourse 部署。

## 6. 服务边界与不可破坏项

1. 不在 UI 重构中改数据库 schema、字段含义、preferences key、文件目录布局。
2. 不修改 `/api/*`、`/dsh-go/v1/*`、`$events`、平台通道名与消息格式。
3. 不修改模型/供应商 ID、API 端点、系统提示/角色卡内容与业务算法。
4. 秘密材料仅通过安全存储和原生通道流转；UI 不打印 token/cookie/密钥。
5. 原生保活、权限、无障碍与 SafetyGate 流程完整保留，不以视觉状态替代真实授权。
6. 主题资源保持本地打包；不引入外部网络图片/CDN 作为品牌素材来源。