# 权限地图（Permission Map）

- 依据：`app/android/app/src/main/AndroidManifest.xml`（484 行，基线 `4a916e0`）与相关 Flutter/Kotlin 调用。
- 目标：UI 重构不新增、不删除、不弱化既有权限与授权流程；本表用于后续改动后做 Manifest diff 与功能回归。

## 1. 普通/安装期权限

| 权限 | Manifest 行 | 用途 | 主要功能/入口 | 备注 |
|---|---|---|---|---|
| `android.permission.INTERNET` | 4 | 访问本机回环、远程主机、Worker、模型 API | 全局网络、`dsh_client`、`dsh_remote` | 基础权限 |
| `android.permission.ACCESS_NETWORK_STATE` | 6 | 网络状态检测 | 连接状态、后台网络提示 | 基础权限 |
| `android.permission.RECEIVE_BOOT_COMPLETED` | 5 | 开机恢复提醒/保活 | `CompanionReminderJob$Receiver`、`PrivilegedKeepJob$Receiver` | 仅用于显式开启的功能 |
| `android.permission.FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_SPECIAL_USE` | 7-8 | 前台服务保活 | `DshService`、`RemoteBackgroundService`、`PetOverlayService`、`CompanionAlwaysOnService` | Android 14+ 需声明 subtype，已配置 |
| `android.permission.FOREGROUND_SERVICE_MEDIA_PROJECTION` | 9 | 屏幕投射前台服务 | `CompanionScreenProjectionService`（手机屏幕观察） | 需系统媒体投射授权 |
| `android.permission.FOREGROUND_SERVICE_LOCATION`、`ACCESS_COARSE_LOCATION`、`ACCESS_BACKGROUND_LOCATION` | 11-16 | 可选后台保护使用近似位置 | `DshService`、`RemoteBackgroundService` | Manifest 注释说明仅可选后台保护使用；`uses-feature` 非必需 |
| `android.permission.FOREGROUND_SERVICE_MICROPHONE`、`RECORD_AUDIO` | 13-14, 29 | 后台语音通话、语音输入 | `VoiceCallService`、`ui/chat/voice/` | 首次点麦克风时申请（Manifest 注释） |
| `android.permission.POST_NOTIFICATIONS`、`POST_PROMOTED_NOTIFICATIONS` | 19-22 | 通知、实时活动 | `state/notify_state.dart`、`notify/` | Android 13+ 通知权限；实时活动为 Android 16 QPR1+ |
| `android.permission.WAKE_LOCK` | 23 | 后台任务/通话保持唤醒 | 引擎、语音、通知 | 基础 |
| `android.permission.VIBRATE` | 25 | 声音与触感 | `feel/FeelPlugin.kt`、`Feel` | 普通权限 |
| `android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`、`WAKE_LOCK` 等 | 23-27 | 引导用户加入电池优化白名单 | 后台/性能设置 | 需用户确认 |
| `android.permission.READ_CALENDAR` | 30 | 读取日历（系统操作/日程） | 手机操控日历相关功能 | 运行时申请 |
| `android.permission.CAMERA` + `uses-feature camera` | 31-34 | 扫码配对电脑、拍照上传 | `ui/remote/pairing_page.dart`、附件相机 | Manifest 注释：扫码时申请，相册/粘贴可不用；非必需 |
| `com.android.alarm.permission.SET_ALARM` | 39 | 设置闹钟/计时器 | 手机操控 `intent kind=alarm/timer` | 普通权限 |
| `READ_EXTERNAL_STORAGE`、`WRITE_EXTERNAL_STORAGE`、`MANAGE_EXTERNAL_STORAGE` | 41-45 | 可选「访问手机文件」模式、Linux `/sdcard` bind、文件选择/保存 | 文件、Linux 共享目录、附件 | `MANAGE_EXTERNAL_STORAGE` 为特殊权限，需引导系统设置；`requestLegacyExternalStorage=true` |
| `moe.shizuku.manager.permission.API_V23` | 48 | Shizuku shell 通道 | 不打扰模式/特权后台操作 | 依赖 Shizuku 安装与用户授权 |
| `android.permission.SYSTEM_ALERT_WINDOW` | 51 | App 外悬浮窗（桌宠/确认浮层） | `PetOverlayService`、手机操控浮层 | 需系统「显示在其他应用上层」授权，默认关闭 |
| `android.permission.REQUEST_INSTALL_PACKAGES` | 54 | 应用内更新安装 APK | `update/`、`dsh/update` | 需用户允许安装未知应用；仍受系统 PackageInstaller 确认 |
| `android.permission.WRITE_SECURE_SETTINGS` | 26 | 写安全设置（如不打扰/系统设置类能力） | 手机操控/系统操作 | 保护权限，普通应用仅能通过 ADB/Shizuku/特权通道获得；页面需保留授权指引与失败处理 |
| `android.permission.PACKAGE_USAGE_STATS` | 10 | 读取应用使用情况 | 手机操控/应用识别/使用统计相关能力 | 需用户在系统「使用情况访问」授权 |
| `android.permission.READ_PHONE_STATE` | 58 | 被动合并（libadb-android），**已显式移除** | — | `tools:node="remove"`；不得恢复 |
| `android.permission.BLUETOOTH`、`MODIFY_AUDIO_SETTINGS` | 61-62 | flutter_webrtc 合并声明，**已显式移除** | DSH Remote 仅数据通道 | 不得恢复；若必须新增需证明用途并同步安全审查 |

## 2. 特殊授权与运行时能力

| 能力 | 原生组件/通道 | 用户授权方式 | 功能入口 | 安全约束 |
|---|---|---|---|---|
| 无障碍服务 | `phone.a11y.PhoneA11yService`（BIND_ACCESSIBILITY_SERVICE，exported=true） | 系统设置开启无障碍服务 | `ui/phone/phone_control_screen.dart`、手机操控任务 | 只读/操作主屏、状态栏/确认浮层；必须过 `SafetyGate`；`A11yKeeper$Receiver` 在包替换后恢复显式开启状态 |
| 通知监听 | `companion.NoticeListener`（BIND_NOTIFICATION_LISTENER_SERVICE，默认 `enabled=false`） | 系统通知使用权 + 应用内显式开关 | 伙伴小屋「通知留意」 | 仅显式启用后生效；无单独进程/FGS |
| 媒体投射 | `CompanionScreenProjectionActivity/Service`、`FOREGROUND_SERVICE_MEDIA_PROJECTION` | 系统录屏/投射确认 | 伙伴屏幕观察、手机操控预览 | 授权一次会话；不可静默开启 |
| 悬浮窗 | `SYSTEM_ALERT_WINDOW` + `PetOverlayService` | 系统「显示在其他应用上层」 | 桌宠、手机操控确认浮层 | 默认关闭，由用户显式开启 |
| 安装 APK | `REQUEST_INSTALL_PACKAGES` | 系统「安装未知应用」+ PackageInstaller 确认 | 自更新 | 下载后校验签名/哈希；失败给原因 |
| Shizuku | `ShizukuProvider` + `API_V23` | 安装 Shizuku 并授权 | 不打扰模式、特权后台 | 通道受权限保护，不暴露给任意应用 |
| ADB 无线调试配对 | `AdbPairingNotification$Receiver`、`phone/background/` | 用户在通知里输入配对码 | 手机操控后台虚拟屏 | 仅本应用通知 action；配对码不落日志 |
| 电池优化白名单 | `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | 系统弹窗确认 | 后台/性能设置 | 不强制；拒绝后功能降级并说明 |
| 悬浮确认/输入探针 | `BackgroundProbeActivity`（`permission=INJECT_EVENTS`，独立 `:input_probe` 进程）、`PhoneSelfCheckTargetActivity` | 仅 App UID/Shell 特权可启动 | 测试/后台探测 | 普通应用不可启动；仅受控门启动 |

## 3. 组件导出面（Manifest）

| 组件 | 导出 | 保护/入口 | 说明 |
|---|---|---|---|
| `.MainActivity` | true | launcher 别名指向；`launchMode=singleTop` | 无直接 launcher intent-filter；由 5 个 activity-alias 提供桌面入口 |
| `.links.LinkTrampolineActivity` | true | `dshgo://`、`.dshgo` MIME；noDisplay | 深链/文件导入跳板，转交 MainActivity/链接处理 |
| `.share.ShareActivity` | true | `ACTION_SEND`/`SEND_MULTIPLE`，`*/*`；noDisplay | 分享接收，文本/文件进入会话或分享码导入 |
| `.shortcuts.EntryActivity` | false | 快捷方式/QS tile | 进入新对话/语音输入等 |
| `.companion.CompanionAssistantService` | true | `BIND_VOICE_INTERACTION` | 伙伴语音交互服务 |
| `.companion.CompanionAssistantSessionService` | true | `BIND_VOICE_INTERACTION` | 语音会话 |
| `.companion.CompanionAssistantRecognitionService` | true | `RECORD_AUDIO` + `RecognitionService` | 伙伴语音识别服务 |
| `.phone.background.BackgroundProbeActivity` | true | `INJECT_EVENTS` | 仅特权启动，独立进程 |
| `.tile.NewChatTileService` | true | `BIND_QUICK_SETTINGS_TILE` | 华为/Android QS tile |
| `.phone.a11y.PhoneA11yService` | true | `BIND_ACCESSIBILITY_SERVICE` | 无障碍服务 |
| `rikka.shizuku.ShizukuProvider` | true | `INTERACT_ACROSS_USERS_FULL` | Shizuku binder provider |
| `.companion.CompanionReminderJob` | true | `BIND_JOB_SERVICE`，独立 `:companion_reminder` | 提醒 JobService |
| `.files.DshDocumentsProvider` | true | `MANAGE_DOCUMENTS` | SAF 文档提供者 |
| 其他 Activity/Service/Receiver/Provider | false | 应用内部 | 包括 `DshService`、`RemoteBackgroundService`、`PetOverlayService`、`VoiceCallService`、`CompanionAlwaysOnService`、通知/提醒/Boot receiver、`FileProvider` 等 |

## 4. 权限与 UI 重构的验收要求

1. **Manifest 不回归**：品牌主题改造不新增危险权限、不删除现有权限；`READ_PHONE_STATE`、`BLUETOOTH`、`MODIFY_AUDIO_SETTINGS` 的 `tools:node="remove"` 保持不变。
2. **授权流程不跳过**：无障碍、Shizuku、ADB、通知监听、媒体投射、悬浮窗、安装 APK 等必须由用户通过系统/应用内显式确认；页面不得用视觉开关伪装已授权。
3. **敏感能力说明可读**：手机操控、Linux root、后台保活、自更新等页面的权限说明与失败原因保持清楚、具体。
4. **失败处理**：权限被拒绝、通道不可用（如无 Shizuku/无 ADB）时显示明确原因与人工处理指引，不空转、不崩溃。
5. **验证**：改动 UI/品牌资源后执行 Manifest 文本核对（权限行集合一致）、`git diff -- app/android/app/src/main/AndroidManifest.xml` 审查，并在云端运行 Android Kotlin 单测/构建（可用时）。