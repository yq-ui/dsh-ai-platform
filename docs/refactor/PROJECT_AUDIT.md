# 大肥鱼智能 Agent 平台 — 项目审计

- 审计时间：2026-12-22（Asia/Shanghai）
- 审计对象：`/storage/emulated/0/MT2/ding智能开发/平台源码`
- 基线提交：`4a916e0 fix(dshcard): universal card import, multi-card, overwrite updates and panel display [skip ci]`
- 基线分支：`main...origin/main`，审计开始时工作树干净
- 审计方法：Git/文件系统盘点 + Flutter/Dart 与 Kotlin 源码静态阅读 + Manifest 完整读取 + 脚本 dry-run + GitHub Actions 只读基线 CI。未根据截图猜测业务，未修改任何 UI 或业务源码。

## 1. 结论摘要

1. 目标的 Android UI 不是 Kotlin/Compose，而是 `app/lib/` 下的 **Flutter + Riverpod** 共享界面；Kotlin 位于 `app/android/app/src/main/kotlin/`，承担 Flutter 引擎宿主、平台通道、后台服务、权限与系统能力。
2. 当前 UI 规模：`app/lib/ui/` 868 个 Dart 文件，`app/lib/state/` 185 个 Dart 文件；`app/lib/` 合计 1479 个 Dart 与 188 个 ARB 文件；`app/test/` 有 1728 个 Dart 测试文件及 1072 个 PNG 基准图。全量逐页重写风险极高，应采用「主题包 + 公共组件 + 关键页面改造」的渐进式全局统一。
3. 应用已有完整的主题包基础设施：`app/lib/themes/theme_pack.dart` 基线内置 6 套主题包（纸墨、竹韵青瓷、极夜终端、落樱手账、琥珀咖啡馆、冰雾水墨），`app/lib/ui/theme/theme_style.dart` 将声明式 ThemePack 投影为 `ThemeData`、`DshColors`、`DshSurfaces` 与组件样式。未显式选择主题包且仍使用默认 `mist` 预设时，`app/lib/state/appearance_state.dart:251-259` 会解析为「冰雾水墨」（glass 表面 + 蓝色水墨 + 大圆角），与本次品牌方向冲突。
4. 品牌方向（纸白、墨灰、淡雾灰、少量靛蓝/淡青蓝、极简原生 Android、淡彩水墨、蓝发蓝瞳鲸鱼帽少女 IP）可通过新增内置主题包 `dafeiyu` 并设为新默认实现全局换肤，同时保留旧主题包与用户自定义主题包导入能力。
5. 仓库已具备可用 IP 素材：`app/assets/pets/whale-girl/`（蓝发蓝瞳、鲸鱼帽、白色绒毛、蓝白围巾的像素精灵表）与 `app/lib/ui/theme/whale_girl_sprite.dart` 裁切组件。角色应以小尺寸头像/空状态主视觉出现，不做全屏占位。
6. 原生权限面很大（Manifest 484 行，含悬浮窗、无障碍、Shizuku、媒体投射、全文件访问、安装 APK、写安全设置等）。本次 UI 重构不得删除或弱化这些能力，必须保持现有权限申请与安全门流程。
7. 本地环境不能直接完成 Flutter/Android 构建（详见 `BASELINE_TEST_REPORT.md`）；已通过 GitHub Actions 触发 baseline CI，并可使用同一套云端工作流执行后续每阶段验证。

## 2. 仓库与基线事实

| 项目 | 事实 | 证据 |
|---|---|---|
| 应用类型 | Flutter Android App + Kotlin 原生宿主/插件桥 | `app/pubspec.yaml`、`app/android/app/src/main/kotlin/` |
| 应用名/版本 | `dsh_app`，版本 `1.9.2+1`，Dart SDK 约束 `^3.13.4` | `app/pubspec.yaml:1-26` |
| 包名 | `io.github.ccch1mneyyy.dsh_app`；side build `.test`，run build `.run` | `app/android/app/build.gradle.kts` |
| Android 配置 | AGP `9.1.0`，Kotlin Android `2.4.0`，Gradle wrapper `9.3.1-all` | `app/android/settings.gradle.kts`、`app/android/build.gradle.kts`、`app/android/gradle/wrapper/gradle-wrapper.properties` |
| SDK | `compileSdk` 取 Flutter 默认；`minSdk 26`；`targetSdk 28` | `app/android/app/build.gradle.kts` |
| 状态管理 | `flutter_riverpod ^3.4.3`；全局跨页状态放 `app/lib/state/`；UI 通过 `ref.read(...notifier)` 修改 | `app/pubspec.yaml`、`docs/architecture.md` §4.1 |
| 数据/依赖 | `shared_preferences`、`flutter_secure_storage`、`sqlite3`、`http`、`webview_flutter`、`xterm`、`sherpa_onnx` 等 | `app/pubspec.yaml` |
| 测试规模 | 1728 个测试 Dart 文件（含基准图与 fixture）；`app/test/` 内还有 1072 个 PNG | 文件系统统计 |
| 源码规模 | `app/lib/ui/` 868 文件；`app/lib/state/` 185 文件；`app/android/.../kotlin/` 468 个 `.kt` | 文件系统统计 |
| 工作树 | 审计前 `git status --short --branch` 仅输出 `## main...origin/main` | git 实跑 |

## 3. 真实入口与分层

### 3.1 启动链

```text
app/lib/main.dart
  main() -> runWithFrameProbe(_startApp)
    WidgetsFlutterBinding.ensureInitialized()
    appErrorCapture.install()
    AppLanguageController.load() / LaunchController.begin() / LocalPaths.load()
    Feel.load(deferRest: true)
    registerThirdPartyLicenses() / registerFontLicenses()
    registerPageLink(tavernPageLink, () => const TavernHomePage())
    SystemChrome.setEnabledSystemUIMode(edgeToEdge)
    runApp(const ProviderScope(child: DshApp()))
  -> app/lib/app.dart: DshApp (MaterialApp)
  -> app/lib/ui/shell/root_gate.dart: RootGate
       initialOnboardingStep(): 决定 welcome / officialChannels / runtime / apiKey / home
  -> app/lib/ui/web/mode_home.dart: ModeHome
       native -> app/lib/ui/shell/home_shell.dart: HomeShell -> ChatScreen + SessionsDrawer + QuickPanel
       web    -> app/lib/ui/web/web_home.dart: WebHome（官方 Web UI）
  -> app/lib/ui/modes/mode_switch.dart: 工作 / 伙伴 / 酒馆 三模式；伙伴与酒馆以页面压在工作首页之上
```

### 3.2 分层边界

- `app/lib/ui/`：页面与组件。允许 import 任意目录；**`ui/` 以外禁止 import `ui/`**（仅 `main.dart`、`app.dart` 例外），由 `app/test/arch/import_direction_test.dart` 做棘轮。
- `app/lib/state/`：全局状态与业务编排，Riverpod `Notifier`/`AsyncNotifier` 手写，无 codegen。
- `app/lib/runtime/`、`app/lib/remote/`、`app/lib/phone/`、`app/lib/linux/`、`app/lib/companion/`、`app/lib/plugins/`、`app/lib/speech/` 等领域目录与 `state/` 协作。
- `packages/dsh_client/`：HTTP + WebSocket 客户端、RPC、Mux、Transcript、各领域 API。
- `packages/dsh_remote/`：SSH/Relay/WebRTC/Noise 远程传输栈。
- `packages/dsh_tavern/`、`packages/dartssh2/`：酒馆引擎与 vendored SSH。
- `app/android/`：Flutter 宿主、平台通道、运行时、手机操控、后台保活、小组件、自更新；`runtime/`：本机 DSH 引擎与补丁；`services/share-worker/`：云端服务。

## 4. UI 与设计系统现状

### 4.1 主题与组件基础设施

- 主题出口：`app/lib/ui/theme/theme.dart` 统一导出 accent、app_theme、backdrop、typography 等；主题包定义在 `app/lib/themes/theme_pack.dart`。
- 现有 6 个内置主题包：
  - `paper` 纸墨书卷：`ThemeSurfacePreset.paper`、宣纸/朱砂、宋体长文、圆角收敛；
  - `bamboo-celadon` 竹韵青瓷、`terminal-noir` 极夜终端、`sakura-card` 落樱手账、`amber-cafe` 琥珀咖啡馆；
  - `glacier-ink` 冰雾水墨：冰蓝渐变、`ThemeSurfacePreset.glass`、`ThemeBackdropPattern.waves`、大圆角、玻璃输入条与标题衬线。
- 默认外观（`app/lib/state/appearance_state.dart:27-46`）：`AppearanceSettings.presetId = "mist"`，`themePackId = null`；`activeThemePackProvider`（`:251-259`）在未选其他主题/配色时返回 `ThemePack.glacierInk`（冰雾水墨），因此实际默认是玻璃+冰蓝水墨，而不是无主题的常规雾蓝玻璃。
- UI 规模细节：`app/lib/ui` 共 48 个一级功能域、868 个 Dart 文件，其中文件名匹配 `*page.dart`/`*screen.dart` 的 164 个（文件名计数，不等于可达路由数）；`chat` 180 文件、`tavern` 67、`settings` 52、`plugins` 64、`phone` 29、`companion` 26、`features` 21、`linux` 7、`bots` 28。
- `ThemePack` 支持的颜色/表面/排版/形状/组件/空状态字段足以表达「宣纸底 + 墨字 + 淡青蓝强调 + 平面卡片 + 克制圆角」；无需修改 `ThemeData` 生成逻辑即可换肤。

### 4.2 页族与视觉风险

- `app/lib/ui/chat/` 180 文件，是最大界面域；`chat_screen.dart` 3319 行、`state/chat_state.dart` 2752 行，存在流式渲染性能红线（见 `docs/architecture.md` §2.3）。
- 其他大域：`ui/companion` 26、`ui/plugins` 64、`ui/settings` 52、`ui/phone` 29、`ui/tavern` 67、`ui/fx` 55、`ui/common` 51。
- 现状视觉风险：默认蓝白玻璃与渐变光晕占比高，标题与控件材质风格偏 Web/桌面；与「纸白、墨灰、淡雾灰 + 极简原生 Android + 少量靛蓝」不一致。若逐页改动会与 1072 张 golden 和大量 widget 测试产生高频冲突。
- 现有 `ThemeHeroStyle.whale` 在 `glacierInk` 主题下已用 `WhaleGirlSprite` 绘制空状态角色（`app/lib/ui/chat/empty_state.dart:433-439`）；新主题可复用同一 IP 资源与组件。

## 5. 原生能力与权限面

- Manifest 484 行，声明 30 余项权限及大量 exported/私有组件；完整分类见 `PERMISSION_MAP.md`。
- Android 宿主入口：`MainActivity.kt` 通过 `DshFlutterEngine.getOrCreate(context)` 复用单例引擎；`shouldDestroyEngineWithHost() = false`，保证滑掉界面后 Dart 订阅仍可运行。
- `DshFlutterEngine.kt` 及各插件注册大量 `dsh/*` MethodChannel/EventChannel；全仓 Dart 侧共命中 112 个通道名字面量（含测试专用通道，生产通道需以 Kotlin 注册为准）。
- 关键原生能力：运行时启动/升级（`runtime/`）、手机操控（`phone/`，无障碍/Shizuku/ADB/媒体投射）、桌面宠物（`pet/`）、语音通话（`speech/`）、通知（`notify/`）、桌面组件（`companion/Widget`）、文件 Provider、APK 更新（`update/`）、Linux 工作台（`linux/`）。
- 运行时细节（源码确认）：`RuntimeInstaller` 将随 APK 捆绑的 rootfs 解到 app 私有 `filesDir/runtime/rootfs`，staging 后替换，升级保留用户 Linux home/包数据库；`RuntimeController` 持有单例 worker、进程、端口、token，日志写 `filesDir/runtime/logs/dsh.log`，LKG 在 `filesDir/runtime/lkg/lkg.json`，其余状态在 Android SharedPreferences。`DshProcess` 解析子进程输出的 token URL 并探测 loopback socket 后才通知 ready；Dart `connection_state.dart` 仅在 running 且有 URL/token 时连接。
- 双 UI 边界（UI 代理确认）：`ModeHome` 有 `native`（Flutter `HomeShell`）与 `web`（官方 DSH Web WebView）两个 home；WebView 不共享 Flutter widget/theme，本次主题包只影响 Flutter 原生 UI。插件面板还有 `NativePluginPanels` 等多种 placement（native/Cordis/Web/Island），不能把所有插件面板视为同一种布局。

## 6. 业务能力概览

详见 `FEATURE_INVENTORY.md`、`BUSINESS_CALL_CHAINS.md` 与 `DATA_AND_SERVICE_MAP.md`。核心主线包括：对话流、会话与搜索、Agent/团队、工作区/终端、Skill/Plugin/MCP、模型与引擎设置、手机操控、Linux 工作台、语音/媒体、伙伴/酒馆、分享/社区、更新与诊断。

## 7. 已确认的风险与工程约束

| 风险 | 说明 | 处理原则 |
|---|---|---|
| 大范围重写风险 | UI 868 文件、测试 1728 文件、golden 1072 张 | 先主题包全局换肤，再逐域改入口页；每次小步验证 |
| 默认主题冲突 | 默认 null → 雾蓝玻璃，大面积渐变/玻璃/蓝色 | 新增 `dafeiyu` 内置主题并设为默认；旧主题与用户主题包继续可用 |
| 主题缓存键 | `app.dart` 的 `_themesFor` 按 accent/english/glassBlur/instantPages/fluid/themePack/loadedFonts 缓存 | 新主题必须走已有 `themePack` 输入，不新增未纳入缓存的状态 |
| 生成物禁改 | l10n gen、assets/skills、sdk 类型等为生成物 | 文案改 `app/lib/l10n/parts/*_zh.arb`/`*_en.arb` 后跑 `python3 app/tool/l10n_merge.py` |
| 依赖方向 | `ui/` 以外禁止 import `ui/` | 新公共组件放在 `ui/common/` 或 `ui/theme/`；状态放 `state/` |
| 流式性能 | ChatScreen 只 watch 单 select；ChatList 才 watch 全量状态；抽屉滑动不重建聊天 | 聊天页改造不新增整树重建与全量 watch |
| 协议兼容 | 本机/SSH/Relay、Bridge `/dsh-go/v1/*`、平台通道、数据库含义 | 本次不改协议、API、模型 ID、数据结构；只做展示层与主题层 |
| 本地构建受限 | Flutter CLI root guard、缺 Android SDK/Gradle wrapper/javac | 用 GitHub Actions 云端验证与构建，本地保留静态检查与脚本 dry-run |
| 权限安全 | Manifest 含高权限与 exported 组件 | 不删减权限；权限说明文案与申请流程保持；改动后复查 Manifest diff |

## 8. 重构实施路径（审批后执行）

- **A 审计与基线**：本目录 7 份文档 + baseline CI 结果。
- **B 设计系统（已完成最小闭环）**：新增 `dafeiyu` 内置 ThemePack、品牌 token、`ui/common/dafeiyu_brand.dart`（头像/字标/资料卡/横幅/纸感卡片）、默认主题切换、墨灰水墨背景变体、空状态主视觉与测试；详情见 `docs/refactor/DESIGN_SYSTEM.md`。
  - 说明：公共按钮/输入栏的进一步统一在 C–H 按页面落点继续；当前主题包已通过 `ThemeStyle` 全局投影影响 header/composer/bubble/code/suggestion 等组件。
- **C 首页与导航**：首页会话入口、抽屉分组、快捷面板、模式切换、工作区入口的视觉统一；保留 `dshgo://open/*` 全部 id 与路由。
- **D 聊天**：输入区、消息气泡、空状态、会话列表项、工具/图片/代码块在主题包下的外观校准；不改流式状态机。
- **E Agent/团队/思维图谱**：Agent 团队页、BOT 页、trace map 的外观统一与入口整理。
- **F 工作区/Skill/Plugin/MCP**：入口页、列表卡片、状态标记、空状态统一。
- **G 设置**：49 个设置页的索引层级与视觉统一，保持 id、深链、搜索与条件显示不变。
- **H 其他页面**：工作台、终端、手机操控、Linux、语音、媒体、伙伴、酒馆、更新等入口页统一。
- **I 集成测试与交付**：云端 analyze/test/build，检查日志与产物，更新映射文档与维护说明。

## 9. 证据索引

- `app/lib/main.dart:23-44`：启动入口与 ProviderScope。
- `app/lib/app.dart:293-341`：唯一 MaterialApp 与 home 选择。
- `app/lib/ui/shell/root_gate.dart:57-97`：`initialOnboardingStep` 单一判据。
- `app/lib/ui/modes/mode_switch.dart`：三模式与 `openAppMode`。
- `app/lib/ui/shell/home_shell.dart:79`：HomeShell 类定义与抽屉/快捷面板注释。
- `app/lib/ui/settings/index/spots.dart:70-120`：49 个设置页 id。
- `app/lib/links/page_links.dart:33-55`：深链白名单与注册。
- `app/lib/themes/theme_pack.dart:49-93`：主题枚举；`:1852` 纸墨；`:2450` 冰雾水墨；`:2623` 大肥鱼主题；`:2798` builtIns。
- `app/lib/ui/theme/whale_girl_sprite.dart`：鲸鱼少女精灵裁切组件。
- `app/android/app/src/main/AndroidManifest.xml:1-484`：权限与组件完整声明。
- `docs/architecture.md`：官方架构与功能垂线矩阵（仓库内既有文档，作为交叉参照）。

## 10. A 阶段完成门槛

- [x] `docs/refactor/PROJECT_AUDIT.md`
- [x] `docs/refactor/FEATURE_INVENTORY.md`
- [x] `docs/refactor/NAVIGATION_MAP.md`
- [x] `docs/refactor/BUSINESS_CALL_CHAINS.md`
- [x] `docs/refactor/DATA_AND_SERVICE_MAP.md`
- [x] `docs/refactor/PERMISSION_MAP.md`
- [x] `docs/refactor/BASELINE_TEST_REPORT.md`（云端 baseline CI `51082169324` 最终结果已回填）
- [x] 工作树在 A 阶段未修改 UI/业务源码（仅新增本目录文档）

> 说明：A 阶段完成后已进入 B 阶段并继续 C–F 的入口页视觉统一，详见 `docs/refactor/DESIGN_SYSTEM.md` 与分支提交记录；本清单只标记 A 阶段审计文档是否完成，不代表全部重构阶段已完成。