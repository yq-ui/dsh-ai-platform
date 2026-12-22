# 导航地图（Navigation Map）

- 适用基线：`4a916e0`。导航为 Flutter 分布式 `Navigator.push` + 少数集中索引表，**没有全局 go_router 路由表**。`app/lib/ui` 共 48 个一级功能域、868 个 Dart 文件，其中 `*page.dart`/`*screen.dart` 文件 164 个（文件名计数，不是可达路由数）。
- 关键集中表：`app/lib/links/page_links.dart`（深链白名单）、`app/lib/ui/settings/index/spots.dart`（49 个设置页与行索引）、`app/lib/ui/features/feature_catalog.dart`（全部功能目录）、`app/lib/ui/settings/index/settings_pages.dart`（设置页 builder 映射）。

## 1. 启动导航链

```text
main.dart
  -> runApp(ProviderScope(child: DshApp()))
    -> DshApp.build: MaterialApp(home: widget.home ?? RootGate())
      -> RootGate: 等待通知设置/运行时状态；initialOnboardingStep() 决定初始页
         |-- OnboardingStep.welcome / officialChannels / runtime / slim / appearance / access / apiKey / finishing
         |-- null -> ModeHome
            |-- UiMode.native -> HomeShell -> ChatScreen（底层）
            |-- UiMode.web    -> WebHome（官方 Web UI 页面）
            |-- ModeLaunch：酒馆/伙伴启动模式时在首页之上打开对应页面
```

判定函数 `initialOnboardingStep`（`app/lib/ui/shell/root_gate.dart:57-97`）的优先级：

1. 真全新安装 → `welcome`；
2. 官方渠道提示未看且非 custom build → `officialChannels`；
3. 上次未完成的 setupStep（且未被 remote/localDeclined 覆盖）→ 对应步骤或 `finishing`；
4. 需要本机运行时且正在安装 → `runtime`；`localDeclined` → 直接 home；
5. 运行时缺失/过旧 → `runtime`（若没有旧版本，先询问本机/远程）；
6. 无 API Key、无自定义供应商且未跳过 → `apiKey`；
7. 否则 → home。

## 2. 顶层外壳

### 2.1 ModeHome 与三模式

- `app/lib/ui/web/mode_home.dart`：读取 `uiModeProvider`，在 `native`（Flutter `HomeShell`）与 `web`（官方 DSH Web 的 WebView，`WebViewPage`/`WebViewController`）间 `AnimatedSwitcher`，以当前 host/session 做交接；`ModeLaunch` 负责启动时进入 `伙伴`/`酒馆`。WebView 不复用 Flutter widget/theme，样式自成一套。
- `app/lib/ui/modes/mode_switch.dart`：`appModePage` 仅映射 `companion`、`tavern`；`work` 是 home 本身。`openAppMode()` 先 `popUntil(isFirst)` 回到工作首页，再以 `DistortionWaveRoute` 打开伙伴或酒馆。返回总是回到工作首页。
- 模式入口：抽屉中的「模式」sheet（`showModeSheet`），同一 sheet 里还有「网页界面」切换行。
- 路由名：`mode:<work|companion|tavern>`（`_modeRoutePrefix`）。

### 2.2 HomeShell（工作首页）

`app/lib/ui/shell/home_shell.dart:64-101`：

- 底层 `ChatScreen`（或测试注入的 chatBuilder）；
- 左侧抽屉 `SessionsDrawer`，通过同一 `AnimationController` 跟手拖拽；
- 右侧 `QuickPanel`，从右向左滑出，宽度随是否打开会话变化；
- `_space`：0=普通聊天，1=Agent Team 工作区；两者都保持 mounted，切换不中断正在流式输出的任务；
- 宽屏（≥840dp，`AdaptiveLayout`）：左侧列表保留为 rail 或 sidebar；对话详情为并列栏；`≡` 在折叠侧栏/拉出抽屉之间切换；
- 抽屉/快捷面板的打开状态通过 `ValueNotifier` 控制，避免滑动时重建 ChatScreen/WallpaperBackdrop；
- 其他宿主：`SystemEntryHost`、`LinkHost`、`SocialInviteHost`、后台通知/语音/安全模式监听器、更新启动检查、壁纸背景。

### 2.3 聊天页内的主要导航

- 顶栏：菜单（打开抽屉/折叠侧栏）、会话标题、搜索、模式/更多操作；
- 输入区：附件、语音输入、斜杠命令面板、发送；
- 会话内：工具调用详情、审批/提问、计划、子代理/团队、思维图谱、产物/文件、终端、导出等均通过会话栏或「全部功能」打开；
- 推送页面统一用 `AppPage`（`ui/shell/page_frame.dart`）包裹；二级页转场由 `theme/page_transitions.dart` 统一，支持即时（减少动画）与 fluid 模式。

## 3. 全局入口与目录

### 3.1 设置索引层级（49 个 id）

根页 `SettingsScreen` 读取 `SettingsIndex`，按 group 分组渲染：

| 根分组 | 页面 id | 说明 |
|---|---|---|
| AI | `models`、`permission`、`personalization`、`replyPrefs`、`agentPresets` | 模型、权限、个性化、回复偏好、预设 |
| 能力 | `phone`、`systemActions`、`linuxEnvironment`、`linuxWorkbench`、`mcpTools`、`teamPresets`、`webSearch`、`media`、`plugins` | 手机控制/Linux/MCP/团队/搜索/媒体/插件 |
| 外观 | `appearance`、`pets` | 主题、配色、壁纸、桌宠 |
| 通用 | `interface`、`notifications`、`voice`、`performance`、`background`、`systemAccess`、`privacy` | 界面、通知、语音、性能、后台、系统访问、隐私 |
| 主机 | `engine`、`remote`、`engineParams`、`subagent`、`agentLoop`、`shell`、`pluginInventory` | 引擎、远程主机、参数、子代理、循环、Shell、插件清单 |
| 帮助/账号 | `allFeatures`、`diagnostics`、`about`、`account` | 全部功能、诊断、关于、账号 |

子页 parent 关系（`spots.dart` 元数据）：

- `personalization` → `replyPrefs`、`agentPresets`；
- `phone` → `phoneAppRules`、`phoneAlwaysAllow`、`phoneAndroidShell`、`phoneDnd`、`phoneSkills`、`phoneUnlocks`；
- `linuxWorkbench` → `linuxDesktop`、`linuxSoftware`、`linuxGraphics`、`linuxLogs`、`linuxPermissions`、`linuxSnapshots`；
- `voice` → `voiceReading`；
- `privacy` → `sharedLinks`；
- `engineParams` → `subagent`、`agentLoop`、`shell`、`pluginInventory`。

每行标题可带 `spot:` id，统一供页面、设置搜索与用户指南路径引用；**改 UI 时不得重命名 id 或删除行**，否则深链和搜索会失效。

### 3.2 全部功能目录（`feature_catalog.dart`）

`featureSections` 由 10 个分组构成，29 个条目分别指向 native 页面、action（sheet/composer 等）或 Web 页面（`DshWebTarget`）。目录用于 `AllFeaturesPage` 的搜索/分组渲染；部分条目通过 `needsSession` 限制必须打开会话。

精选可深链非设置页（`catalogPageLinks`）：`schedules`、`cordis`、`agent-team`、`forum`、`community`、`ds-bot`、`workspaces`。

### 3.3 深链与外部入口

- 页面深链协议：`dshgo://open/<page>`；由 `links/page_links.dart:57-65` 严格校验 scheme/host、无 userInfo/port/query/fragment、单一路径段且 id 在白名单。
- 白名单 = `SettingsIndex.linkIds` + `catalogPageLinks` + `companion` + `_registeredPages`（启动时 `main.dart:39` 注册 `tavern`）。
- 回复内 Markdown 页面链接通过 `openReplyPageLink`（`ui/chat/render/markdown_body.dart`）交给 `linkRouterProvider`；未知页面显示「无法打开这个链接」toast。
- 外部分享/文件：`LinkTrampolineActivity` 处理 `dshgo://` 与 `.dshgo`/MIME；`ShareActivity` 处理文本/文件分享；`EntryActivity` 处理快捷方式/QS Tile。
- 系统 Intent、通知 tap、快捷方式导航到具体页面时均走 `dsh/links`、`dsh/shortcuts` 或既有 native channel，不改其契约。

## 4. 页面转场与弹层

- 二级页面：`AppPage` + `AppPageTransitionsBuilder`；减少动画时 `instant`；fluid 档使用 `AppInkGlow`。
- 底部/底部弹出：`showAppSheet`（`ui/common/app_sheet.dart`）与 `AppSheet` 组件；标题栏统一 `SheetTitleBar`；模式/主机/设置选择 sheet 共用。
- 图片/媒体预览、插件详情、分享卡片等使用独立 page/sheet/overlay；重构时只改视觉，不改触发路径。插件面板有多种 placement：`NativePluginPanels` 按 surface 开关与 `pluginPage` 筛选并构建 Flutter `NativePanelView`，Cordis 页面可把插件自己的面板带入 DSH Web，另有 islands WebView 沙箱；不可把它们当成统一布局。
- 启动覆盖层：`ui/launch/launch_overlay.dart` 与原生 LaunchTheme 协作；首帧语言、启动图、边缘到边。

## 5. 自适应与可访问性

- 断点：`AdaptiveLayout` 在 840dp 切换 rail/sidebar/双栏；`AdaptiveScaffold`、`AdaptiveRail` 负责宽屏外壳。
- 系统栏：`dshSystemOverlay(brightness)` 统一透明状态栏/导航栏与图标明暗；页面用 `AnnotatedRegion`。
- 触感/声音：`feel/` 与 `Feel.moment`；减少动画接入 `MediaQuery.disableAnimations`/系统设置。
- 字体：`AppType` 统一系统无衬线 + JetBrainsMono；中文 glyph locale 由 `MaterialApp` locales 固定；不改系统字体依赖。

## 6. 重构导航改造原则

1. **保留全部既有 id/路由/深链**：`dshgo://open/*`、设置 49 页、功能目录 29 项、模式路由名不改。
2. **优先改入口呈现，不改导航图**：首页/抽屉/快捷面板/设置根页/全部功能页统一视觉与分组标题，不删入口。
3. **不引入新导航框架**：继续使用 `Navigator` + `AppPage`；避免大规模重写导致 1728 测试与深链回归。
4. **主题统一先于布局**：通过 ThemePack 让所有页面同时获得纸白/墨灰/淡青蓝；再针对首页、聊天、Agent、工作区、设置等入口做组件级调整。
5. **验证清单**：`app/test/arch/import_direction_test.dart`、`app/test/links/`、`app/test/settings/`、`app/test/shell/`、`app/test/ui_config/schema_sync_test.dart`，以及云端完整 `flutter analyze`/`flutter test`。