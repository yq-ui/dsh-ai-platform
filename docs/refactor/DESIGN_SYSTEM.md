# 大肥鱼设计系统（Dafeiyu Design System）

- 基线：`4a916e0`；实现分支：`refactor/dafeiyu-ui`
- 主题 id：`dafeiyu`（`ThemePack.dafeiyuId`），内置列表第一位
- 目标：东方水墨手绘少女 IP + 极简现代原生 Android + 淡彩水墨；纸白/墨灰/淡雾灰为主，少量靛蓝与淡青蓝；禁止整屏科技蓝、霓虹、紫色渐变、厚重玻璃、Discord/Web/后台管理套壳风。

## 1. 默认主题解析

- `app/lib/state/appearance_state.dart:251-259`：当 `themePackId` 为空且仍处于默认 `mist` 预设时，返回 `ThemePack.dafeiyu`。
- 用户显式选择的主题包（`paper`、`bamboo-celadon`、`terminal-noir`、`sakura-card`、`amber-cafe`、`glacier-ink` 或用户导入包）完全保留，不被默认覆盖。
- 选择其他强调色预设（非 `mist`）时仍回退到无主题包的中性外观；不改变存储 key、不强制迁移已有设置。
- 外观 › 主题包列表不再显示会重复指向大肥鱼主题的「晨雾玻璃（默认）」行；未保存主题包时直接高亮「大肥鱼」行，仍可自定义/导出/切换其他主题包。
- 主题包是声明式的：通过 `theme_style.dart` 投影为 `ThemeData`、`DshColors`、`DshSurfaces`、`DshThemeStyle`，全部 49 个设置页与各功能页自动继承配色、表面、圆角、排版和组件样式。

## 2. 色彩 Token

### 2.1 浅色（纸白 + 墨灰 + 靛蓝）

| Token | 值 | 用途 |
|---|---|---|
| `backdropTop` | `#F7F7F4` | 页面顶部纸白 |
| `backdropBottom` | `#EDF0F3` | 页面底部淡雾灰 |
| `surface` | `#FAFAF7` | 基础表面 |
| `onSurface` | `#20252C` | 主墨字 |
| `onSurfaceVariant` | `#56606B` | 次级文字 |
| `textTertiary` | `#7C8792` | 三级/占位文字 |
| `outline` | `#8A95A0` | 轮廓 |
| `outlineVariant` | `#D9E0E6` | 细分隔线 |
| `primary` | `#3F5F9A` | 靛蓝强调、发送键 |
| `primaryContainer` | `#E4ECF7` | 淡蓝容器 |
| `onPrimaryContainer` | `#1F3458` | 容器文字 |
| `userBubble` | `#E8EEF5` | 用户气泡（淡雾蓝） |
| `onUserBubble` | `#1F2A35` | 用户气泡文字 |
| `assistantBubble` | `#FCFCFA` | 助手气泡（纸白） |
| `composerFill` / `composerBorder` | `#FBFBF8` / `#D5DCE3` | 输入框 |
| `codeWellBg` / `codeWellHeader` | `#F1F3F5` / `#E8ECEF` | 代码井 |
| `cardFill` / `chromeFill` / `sheetFill` | `#FDFDFB` / `#F8F8F5` / `#F9FAF8` | 卡片、顶栏、底部弹层 |
| `hairline` | `#DFE5EA` | 发丝线 |
| `success` / `warning` / `danger` / `info` | `#3D7A62` / `#9A6A2A` / `#B04B4B` / `#3F5F9A` | 语义色 |

### 2.2 深色（深墨蓝灰）

| Token | 值 | 用途 |
|---|---|---|
| `backdropTop` / `backdropBottom` | `#15191F` / `#111419` | 页面背景 |
| `surface` | `#171B21` | 基础表面 |
| `onSurface` / `onSurfaceVariant` | `#E9EDF1` / `#B4BCC6` | 主/次文字 |
| `primary` | `#A6BEE7` | 淡靛蓝强调 |
| `primaryContainer` | `#293A55` | 深蓝容器 |
| `userBubble` | `#263243` | 用户气泡 |
| `assistantBubble` | `#1B2027` | 助手气泡 |
| `composerFill` / `composerBorder` | `#1C2128` / `#36404C` | 输入框 |
| `cardFill` / `chromeFill` / `sheetFill` | `#1A1F26` / `#171B21` / `#1B2027` | 表面 |
| `hairline` | `#2B333D` | 发丝线 |

## 3. 表面、形状与排版

- `surfaces.preset = ThemeSurfacePreset.paper`：无模糊（`blurEnabled=false`）、无阴影、发丝线 `0.8dp`；`rimOpacity=0`、`shadowOpacity=0`。
- `pattern = grain`、`patternOpacity=0.03`：轻微纸纹，不做科技网格/点阵。
- `glowOpacity = 0`：禁用四角光晕。
- 形状：`cornerScale=0.82`、`borderWidth=0.7`、`cornerStyle=round`；气泡 14dp、卡片 16dp、代码 10dp、输入框 24dp；`turnGap=26`。
- 排版：`ui/reading/heading = system`（不引入未确认字形覆盖的自定义中文字体），`codeFont=JetBrainsMono`；`readingLineHeight=1.65`、`readingLetterSpacing=0.2`、`headingWeight=600`。
- 组件：`headerStyle=minimal`、`composerStyle=solidPaper`、`sendButtonStyle=primary`、`sendButtonShape=circle`、`userBubbleStyle=soft`、`assistantStyle=plain`、`suggestionCardStyle=paper`、`codeBlockStyle=well`、`codeHeaderStyle=plain`、`turnDivider=hairline`、`headingStyle=plain`、`bulletStyle=dot`、`headerTitleFont=ui`。
- 角色标签：用户「我 / Me」、助手「大肥鱼 / Dafeiyu」；输入提示「和大肥鱼说点什么… / Say something to Dafeiyu…」。
- 空状态：居中布局，`ThemeHeroStyle.whale`，主视觉使用现有 `WhaleGirlSprite`（蓝发蓝瞳、鲸鱼帽、白绒、蓝白围巾）的 `happy` 静态帧；大肥鱼主题下缩放为 compact 1.05 / 常规 1.35（冰雾水墨仍为 1.3 / 1.7，互不影响）。

## 4. 水墨背景

- `backdrop.dart` 的 `_PackLook` 新增 `dafeiyuWash` 标记；`inkWash` 条件扩展为 `glacier-ink || dafeiyu`。
- `_paintInkWash(..., dafeiyu: true)` 使用低饱和墨灰蓝山脊、纸色/墨色雾带和更轻的水纹、飞鸟（整体 `wash=0.62`，山脊透明度 0.22 上限），不改变 `glacier-ink` 的蓝色配色与既有渲染路径。

## 5. 品牌组件（`app/lib/ui/common/dafeiyu_brand.dart`）

| 组件 | 用途 | 关键约束 |
|---|---|---|
| `DafeiyuBrand` | 品牌常量：名称/副标题/口号/无障碍标签 | 不改 `AppInfo.name`、包名、协议、通道 |
| `DafeiyuAvatar` | 圆形头像，裁切 `assets/pets/whale-girl/happy.png` 首帧 | 默认 28–92dp，角色克制；`FittedBox` 保持比例 |
| `DafeiyuLockup` | 头像 + 「大肥鱼」+「智能 Agent 平台」字标 | 字标用系统粗体 + 字距，不依赖未确认中文字体 |
| `DafeiyuProfileCard` | 品牌资料卡，可带副标题/口号/尾部控件 | 纸感卡片，无重阴影 |
| `DafeiyuBanner` | 入口页横幅「AI 赋能未来」+ 口号 + 小头像 | 仅 `dafeiyu` 主题下显示，其他主题与测试不受影响 |
| `DafeiyuPaperCard` | 纸感容器：表面色 + 0.8dp 描边 + 16dp 圆角 + InkWell | 不替代业务卡片语义，仅做视觉包装 |

### 已接入位置

- 聊天空状态：`app/lib/ui/chat/empty_state.dart` 的 `ThemeHeroStyle.whale` 分支；大肥鱼主题显示角色主视觉与主题包问候/副标题。
- 抽屉字标：`app/lib/ui/shell/brand_mark.dart` 在 `dafeiyu` 主题且使用默认标签时把 `DSH` 字标显示为「大肥鱼」；`DrawerTopLine` 在首日展示 `DafeiyuLockup`。其他主题/无主题包保持原有 `DSH` 几何与文案。
- 欢迎页：`app/lib/ui/onboarding/welcome_page.dart` 在 `dafeiyu` 主题下用 `DafeiyuAvatar` 和「大肥鱼」替换原鱼尾+DSH 呈现；无主题包的黄金测试路径不变。
- 设置首页：`app/lib/ui/settings/settings_screen.dart` 在 `dafeiyu` 主题下增加 `DafeiyuProfileCard`。
- 工作区：`app/lib/ui/workspace/workspaces_page.dart` 在 `dafeiyu` 主题下增加 `DafeiyuBanner`。
- 全部功能：`app/lib/ui/features/all_features_page.dart` 在 `dafeiyu` 主题下增加 `DafeiyuBanner`。
- 插件页：`app/lib/ui/plugins/plugins_screen.dart` 在 `dafeiyu` 主题下增加 `DafeiyuBanner`。
- 思考胶囊：`app/lib/ui/chat/widgets/thinking_pill.dart` 在有主题包时改用 `colorScheme.primary`（大肥鱼为靛蓝），无主题包时保留原品牌蓝。
- 其余页面（对话、工具、Agent 团队、思维图谱、49 个设置页、伙伴/酒馆等）通过 ThemePack 全局投影获得配色/表面/排版/组件样式；不在每个文件硬编码颜色。

## 6. 页面覆盖矩阵（B–H 当前状态）

| 领域 | 显式大肥鱼改造 | 主题包全局投影 | 业务逻辑 |
|---|---|---|---|
| 闪屏/欢迎 | 欢迎页头像与字标（`dafeiyu` 主题下） | 是 | 未改；系统启动图标保持原样 |
| 首页/聊天 | 空状态角色主视觉、问候/副标题、思考胶囊强调色 | 顶栏、输入框、气泡、建议卡、代码块、分隔线 | 流式状态机/会话逻辑未改 |
| 抽屉 | 字标切换为「大肥鱼」，首日头像+副标题锁定 | 抽屉表面/行/搜索/快捷按钮 | 会话/分组/搜索逻辑未改 |
| 设置 | 首页品牌资料卡 | 49 个设置页、卡片、分组、搜索 | 设置 id/深链/条件显示未改 |
| 工作区 | 入口品牌横幅 | 列表卡片/空状态/弹层 | 工作区操作未改 |
| 全部功能 | 入口品牌横幅 | 功能卡片/分组 | 29 项目录与路由未改 |
| 插件 | 入口品牌横幅 | 已安装/市场列表/弹层 | 安装/市场逻辑未改 |
| Agent 团队/BOT/思维图谱 | 无额外硬编码（沿用 PageHero/主题） | 页面表面/卡片/图谱配色 | 团队/图谱逻辑未改 |
| 手机操控/Linux/终端/语音/媒体/伙伴/酒馆/更新/诊断 | 无额外硬编码 | 页面表面/卡片/弹层 | 未改 |
| 官方 DSH Web（WebView） | 不适用 | 否（Web 端自管） | 未改 |

## 7. 边界与未做项

- 不改变 `AppInfo.name`、Android `appLabel`、包名、深链 scheme、通道名、数据库 schema、模型 ID、权限声明。
- 官方 DSH Web WebView（`uiMode=web`）不读取 Flutter 主题包，其外观仍由 Web 端控制。
- 启动器图标/Android 12 启动图标仍是现有资源（`LaunchMark` 只绘制系统启动图标快照）；本次未改 launcher 资源，避免影响签名/自适应图标与既有图标测试。
- 旧主题包（纸墨、竹韵青瓷、极夜终端、落樱手账、琥珀咖啡馆、冰雾水墨）全部保留；`glacier-ink` 仍是可选主题，只是不再作为默认。
- 旧 `BrandLockup` 的 DSH 几何测试、分享卡片文案、系统提示与诊断中的 DSH Go 名称保持不变。

## 8. 验证

- 本地：`/opt/dart-arm64/dart-sdk/bin/dart format --output=none` 对改动 Dart 文件做语法解析（exit 0）；`git diff --check`。
- 云端：GitHub Actions `ci.yml` → `Flutter analyze`、Flutter 分片（含 `themes_plain_0`、`settings_widget_0`、`ui_config_widget_0`、`performance_widget_0`）。
- 主题测试：`app/test/themes/theme_pack_test.dart` 验证 7 个内置主题 JSON round-trip、大肥鱼 light/dark 投影、默认解析为 `ThemePack.dafeiyu`。
- 黄金图：`app/test/performance/goldens/performance_{light,dark}_{zh,en}.png` 已由 `goldens.yml` 在云端重渲染并替换；其余黄金测试使用无主题包基线，不受本次默认切换影响。
- 已知基线失败（见 `BASELINE_TEST_REPORT.md`）不归因于本次改动；交付时逐项区分。