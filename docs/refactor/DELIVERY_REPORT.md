# 大肥鱼 Android UI 重构交付报告

- 分支：`refactor/dafeiyu-ui`（基于 `4a916e0`，`main` 未合并、未建 PR）
- 远端分支：<https://github.com/yq-ui/dsh-ai-platform/tree/refactor/dafeiyu-ui>
- 当前远端头：以 `git log -1` / 远端分支最新提交为准（本报告记录至 `581a5e7`，之后仅有文档回填提交）。
- 交付方式：代码在隔离分支，等待人工审阅后合并；`main` 与正式发布流程未改动。

## 1. 已完成内容

### A 阶段：审计与基线

- 新增 `docs/refactor/` 7 份审计文档：项目审计、功能清单、导航地图、业务调用链、数据服务地图、权限地图、基线测试报告。
- 本地工具链实测：Flutter root guard、x64 Dart QEMU SIGSEGV、缺 Android SDK/Gradle wrapper/javac；无法本地真构建，已记录并切换云端验证。
- 云端 baseline CI：run `51082169324`（main、`4a916e0`）结果 7 success / 16 failure / 2 skipped；失败 job 与原因已分类记录（companion page、share-worker stats、既有 goldens、performance MissingPluginException 等）。

### B 阶段：设计系统（大肥鱼纸墨主题）

- 新增内置 `ThemePack.dafeiyu`（id `dafeiyu`，名称 大肥鱼 / 大肥鱼·纸墨 / Dafeiyu Ink），浅色纸白+墨灰+靛蓝、深色深墨蓝灰；`paper` 表面、无模糊/无阴影/发丝线、grain 纸纹、无光晕、系统 sans 排版。
- 默认主题解析：`appearance_state.dart` 在未选主题且 `mist` 预设下返回 `ThemePack.dafeiyu`；其他主题包/强调色/用户包保持不变。
- 主题包选择列表：默认高亮大肥鱼，移除重复的「晨雾玻璃（默认）」行；旧 `paper`/`bamboo-celadon`/`terminal-noir`/`sakura-card`/`amber-cafe`/`glacier-ink` 全部保留。
- 水墨背景：`backdrop.dart` 增加 `dafeiyuWash`，用低饱和墨灰蓝山脊/轻雾/淡水纹/飞鸟，不影响 `glacier-ink`。
- 新公共品牌组件 `app/lib/ui/common/dafeiyu_brand.dart`：`DafeiyuBrand` 常量、`DafeiyuAvatar`（现有鲸鱼少女精灵裁切）、`DafeiyuLockup`、`DafeiyuProfileCard`、`DafeiyuBanner`、`DafeiyuPaperCard`。
- 入口页接入：聊天空状态角色主视觉/主题问候、抽屉首日头像字标、欢迎页品牌呈现、设置首页品牌资料卡、工作区/全部功能/插件页品牌横幅；思考胶囊在主题包下跟随强调色。
- 设计系统文档 `docs/refactor/DESIGN_SYSTEM.md`（token、组件、覆盖矩阵、边界、验证）。

### C–H 阶段：页面与业务融合

- 通过 ThemePack 全局投影统一：聊天顶栏/输入框/气泡/建议卡/代码块/分隔线/turn 布局、设置 49 页、工作区、全部功能、插件、Agent 团队/BOT/思维图谱、手机操控/Linux/终端/语音/媒体/伙伴/酒馆/更新/诊断等页面的配色、表面、圆角、排版和组件样式。
- 显式品牌化：首页空状态、抽屉、欢迎页、设置首页、工作区、全部功能、插件页。
- 未改业务：路由、深链白名单、49 设置页 id/搜索/条件显示、29 项目录、协议/通道/数据库 schema/模型 ID/权限、流式状态机、会话/工作区/插件/市场/团队逻辑均未变。

## 2. 改动文件（源码）

- `app/lib/themes/theme_pack.dart`
- `app/lib/state/appearance_state.dart`
- `app/lib/ui/theme/backdrop.dart`
- `app/lib/ui/common/dafeiyu_brand.dart`（新增）
- `app/lib/ui/chat/empty_state.dart`
- `app/lib/ui/chat/widgets/thinking_pill.dart`
- `app/lib/ui/shell/brand_mark.dart`
- `app/lib/ui/shell/drawer_top_line.dart`
- `app/lib/ui/onboarding/welcome_page.dart`
- `app/lib/ui/settings/settings_screen.dart`
- `app/lib/ui/settings/appearance/theme_packs_section.dart`
- `app/lib/ui/workspace/workspaces_page.dart`
- `app/lib/ui/features/all_features_page.dart`
- `app/lib/ui/plugins/plugins_screen.dart`
- 测试：`app/test/themes/theme_pack_test.dart`、`app/test/settings/appearance_page_test.dart`、`app/test/ui_config/appearance_override_test.dart`、`app/test/ui/dafeiyu_brand_test.dart`（新增）、`app/test/performance/goldens/performance_{light,dark}_{zh,en}.png` 更新。

## 3. 验证结果

| 验证 | 运行 | 结果 |
|---|---|---|
| 本地 Dart 语法解析（format --output=none） | 改动文件 | exit 0（仅语法/格式检查，不是 Flutter 构建） |
| 本地文档卫生 | `python3 tooling/check_docs_hygiene.py` | OK, exit 0 |
| 云端 Flutter analyze | run `51099236045`（commit `9596847`） | success |
| 云端全量 CI | run `51099236045`（commit `9596847`） | 16 failure / 7 success / 2 skipped，失败 job 集合与基线 `51082169324` 完全一致；无新增失败 job |
| 云端全量 CI（上一提交） | run `51089807245`（commit `4b632a4`） | 同样 16 failure / 7 success / 2 skipped，与基线一致 |
| 主题/外观定向测试 | run `51095467630`（commit `786d30e`） | 32 passed，4 failed（仅 `performance_golden_test` 基线 MissingPluginException） |
| 品牌组件定向测试 | run `51100831099`（commit `7ebbb05`） | success（`test/ui/dafeiyu_brand_test.dart` 2 项通过） |
| 云端 APK 构建（完整运行时） | run `51095650364`（commit `786d30e`，runtime=true） | **success**；产物已发布到 release `apk-20261222-51095650364` |
| 云端 APK 构建（UI-only 快速） | run `51104489322`（commit `708a8eb`，runtime=false） | 已取消（完整运行时构建已成功，避免重复产物） |

## 3.1 APK 产物

- Release：<https://github.com/yq-ui/dsh-ai-platform/releases/tag/apk-20261222-51095650364>
- Asset：`app-arm64-release.apk`
- 大小：`1,580,711,221` bytes（约 1.58 GB，包含完整运行时 rootfs/box64/内置技能插件）
- SHA256：`00a585ccbdcb3e6f81175848962124537048270d97acfb7d62aa686ed2196e79`
- 构建 commit：`786d30e`（分支 `refactor/dafeiyu-ui`；包含大肥鱼主题、品牌组件、入口页横幅与思考胶囊适配；后续提交为测试/文档与主题选择器默认高亮）
- 本地未下载该 APK：当前环境到 GitHub release CDN 实测约 14 KB/s，1.58 GB 需数十小时；发布元数据、大小与 SHA256 已通过 GitHub API 核对。
- 说明：APK 使用 CI debug keystore 签名、side `.test` 包名，与仓库既有 `build-apk.yml` 流程一致；未走 `release-apk.yml` 正式发布签名。

## 4. 已知基线问题（非本次引入）

- 基线 run `51082169324` 已失败 16 个 job，包括 `Generated files, tooling, SDK, web`（share-worker stats 13 项）、`Dart packages`、`Runtime, bridge and memory replay`、`Flutter 0–9`、`Flutter page-0/1`、`CI OK`。
- 具体样本：Flutter 0 的 41 failed（含 4 项 performance_golden_test 的 MissingPluginException）、Flutter 1 的 11 failed（model_selection_scope/provider_headers/remote_golden）、Flutter 2 的 34 failed（chat/shell/plugin/team/workspace goldens 等）、Flutter 7 的 10 failed（features_pages/shell_golden）；详见 `docs/refactor/BASELINE_TEST_REPORT.md`。
- 本次未修复这些既有失败；无法用它们判断本次 UI 改动引入回归，但已用失败 job 集合与定向测试证明没有新增失败 job。

## 5. 未做项 / 后续建议

- `main` 未合并；建议人工审阅分支与变更后，按仓库流程 fast-forward 合并（合并会触发 APK 构建/发布，需确认）。
- Android 启动器图标、`AppInfo.name`/`appLabel`（DSH Go）未改；系统启动图标仍为现有资源。
- 官方 DSH Web WebView 不读取 Flutter 主题包，外观仍由 Web 端控制。
- 49 设置页等主要通过全局 ThemePack 统一视觉，未逐页重写布局；若需要逐页参考图级还原，可继续在对应页面做受主题包门控的局部改造，并用 goldens workflow 更新基线。
- `docs/refactor` 审计文档保留；`docs/architecture.md` 未改（无新增 docs/design 文档）。