# 上游 2.3.0 融合清单（UPSTREAM_2.3.0_MANIFEST）

- 基线：本项目 1.9.2+1（分支 `feat/merge-upstream-2.3.0`，备份标签 `backup/pre-fusion-2026`）
  来源：`dsh-Go-main`（2.3.0+1，无 `.git`）。
- 合并方式：三方合并（base=v192，ours=本项目，theirs=dsh-Go-main）。结果：新增 1498 个文件、
  干净合并 79、上游复制 689、保留本地 33、冲突 57（全部手工解决，`^<<<<<<< /` 标记为 0）。

## 主要上游新增（已全部接入）

- 桌面端：`window_manager` / `tray_manager` / `screen_retriever` / `ffi` 依赖与 `dsh_agent_host`；
  `app/lib/linux`、`app/lib/ui/linux` 桌面黑屏修复与桌面配对（`app/test/desktop`）。
- 聊天：新版 `ChatChrome` 架构（`chat_screen.dart` 重写），`SheetTitleBar`，轨迹页/会话详情页新版
  布局，`usage_sheet`、`plus_panel`、`thinking_pill` 更新。
- 语音：`voice_model_state` 就绪入口、目录探测与主机替换行为（`voice_model_ready_entry` 系列）。
- 提供商：`googleGenerativeAi` 协议枚举、`model_channels_state` 的 gemini 映射、发现回退与
  `llm/discoverModelsWithHeaders`。
- 伙伴/社交：`companion_agent` 循环、`social_worker` 向量卡片（fixtures 由 services 供给）。
- 鲸屿：`stargazer_plaque` 卡片一键 Star 闭环（`_onOneTapStar` / `_handleReturnFromGitHub`）、
  舞台 `starLit` 门控与 `_UnlitClaimSection` / `_PendingSyncSection`、稀缺提示与编号同步、
  `star_prompt_dialog` 的 `_WhaleIslandStarInviteCard` 预览卡、`whale_island_poster` 多语衬线
  字体回退；对应测试与两张阶段金图一并采用上游。
- 插槽目录：`slot-catalog-0.3.0-rc.2`（`slot_catalog.dart` 与技能 `schema.json` 同步）。
- 运行时：`RUNTIME_REVISION r22`、`DSH_VERSION 0.3.0-rc.2`（`build-runtime.sh` 与 CI 一致）。
- 引擎设置、接入引导、宠物、通知、更新、市场、工坊、酒馆等页面更新（逐文件采用上游后保留本地改造）。

## 保留的本地能力（未删除任何一项）

- 大肥鱼（Dafeiyu）默认主题：`ThemePack.dafeiyu` 内置第一位；未选主题且 `mist` 预设时默认生效
  （鲸屿门控接入后，`about_page_test` 的本地方案用例已随上游门控用例整体替换）。
- 四栏大飞鱼首页：`FishHome/Workspace/Profile` + `FishBottomBar` + `fishTabProvider`（`home_shell.dart`）。
- 思维图谱（TraceMap）：聊天头、轨迹页、会话详情页三个入口。
- 思考模式总控 + 自动上下文压缩（`thinking_mode_state`、`context_saver_state`、`context_policy_sync_state`）。
- Linux 桌面、Team OS、MCP、fish 资产、`custom_build.dart` 私有版开关、trace_map、teams 等本地目录。
- l10n 本地新增 36 个 key（活动压缩、思考模式、上下文节省、/compact），ja/ru/es/ko 已补齐。

## 版本与生成物

- `pubspec.yaml` → 2.3.0+1；l10n（114 parts，11997 keys）已重新生成；guide/skill/replay 各 `--check` 通过；
  `slot-catalog-0.3.0-rc.2.json` fixture 采用上游并删除本地多余 `rc.1` 拷贝。
- README 入口：`README.md` 采用上游英文首页、`README.zh.md` 上游中文首页（各语言页的切换栏互相一致）；
  本地旧版中文长文（安装/常见问题/从源码构建）已由 `docs/guide/` 的 19 篇指南覆盖，
  `README.en.md` 保留上游英文长文并修正语言切换栏。