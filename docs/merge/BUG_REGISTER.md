# 融合期缺陷与差异登记（BUG_REGISTER）

## 已修复（本次融合引入并修复）

| # | 现象 | 根因 | 修复 |
|---|------|------|------|
| 1 | `model_selection_scope` / `model_invalidation_scope` 多发 `models/catalog` 请求 | 本地思考模式在 `setModel` 读 `modelCatalogProvider` | `chat_state.dart`：仅当 catalog 已存在时读取（`ref.exists`） |
| 2 | 语音就绪入口：主机替换后远端探测数为 0 | `_refresh` 期间 client 被替换后无后续帧触发重探 | `voice_controller.dart`：`_refresh` 末尾发现 client 已换时重新探测 |
| 3 | `provider_headers_backend` 旧 Host 拒绝后重复发现 4 次 | 本地 `relayProtocolMismatch` 把 `Unknown endpoint` 误判为协议拒绝 | 收窄匹配；协议拒绝不再走 `/v1` 重试 |
| 4 | 会话详情页标题右内缩 64 而非 20 | 本地新增思维图谱按钮挤占标题区 | `_pageBar` 改为 Stack 布局：标题以页面中心居中，按钮浮于右侧 |
| 5 | 轨迹页标题两侧不镜像 | 思维图谱按钮破坏 `SheetTitleBar` 对称 | `_Header` 改 Stack：标题按关闭位镜像，按钮浮层 |
| 6 | `undo_cross_flow` / `drawer_delete` 打开设置后找不到 `SettingsScreen` | 设置入口进入大肥鱼设置页 | 测试适配：先点「通用设置」再进入索引；返回改为 `popUntil(isFirst)` |
| 7 | `phone_operator_model` EOF 用例对 `googleGenerativeAi` 失败 | 手机操控不支持 Gemini wire | 测试跳过该协议（与 `phone_operator_config` 行为一致） |
| 8 | 陪伴问候 6 用例失败 | `chat_state` 自动压缩监听令每个 ChatController 主动发投影读取 | 用量读取仅在页面已展示该会话用量时进行（`ref.exists` 门控） |
| 9 | `schema_sync` 插槽清单版本不符 | 本地技能 `schema.json` 仍是 rc.1 | 采用上游 rc.2 schema 并同步 `slot_catalog.dart` |
| 10 | 主题插件测试期望 `activeThemePack` 为 null | 本地默认大肥鱼 | 默认态断言改为 `ThemePack.dafeiyu`；安全模式/卸载回退保持 null |
| 11 | `providers_state.dart` 有两条相同的 `return`，第二条不可达 | 冲突解决时同一行重复粘贴 | 删除重复行，保留收窄后的 404 判定 |
| 12 | 本地 `isCurrent()` 的协议守卫丢失，发现请求返回后协议已切换仍写入结果 | 合并采用上游写法时丢了 `_api == api` | 以 `expectedApi` 跟踪：发起时协议、回退后协议可变，用户中途改协议即视为过期 |
| 13 | 本地 `contextPolicySyncProvider` 在 `app.dart` 未接线，思考模式/自动压缩不会同步到 Host | 合并采用上游 `app.dart` 时整段 `ref.watch` 丢失 | 恢复 import 与 `ref.watch(contextPolicySyncProvider)` |
| 14 | 按用户要求完整移植上游鲸屿一键 Star 门控：`stargazer_plaque`、`whale_island_stage_sheet`、`star_prompt_dialog` 及测试、金图全部采用上游版本 | 之前为保留本地无门控方案回退过上游同文件 | 重新采用上游 5 个文件（`about_page_test` / `whale_island_stage_sheet_test` / `whale_island_poster_test` 同步），恢复上游阶段金图，保留 `setBackdrop` macOS 修复与多语海报字体 |
| 15 | 大肥鱼浅色背景的 `FishMist` 雾气丢失 | 合并采用上游 `backdrop.dart` | 恢复 `fish_paper.dart` import 与浅色 `FishMist` 叠加层 |
| 16 | README 英文入口被替换成旧中文长文，语言切换栏与其余语言页不符 | 合并把本地旧 README.md 与上游 `README.en.md`/新 `README.zh.md` 叠在一起 | `README.md` = 上游英文首页，`README.zh.md` = 上游中文首页，`README.en.md` 修正切换栏 |
| 17 | App 启动时内置技能/插件安装日志混入 stdout，`local-web-profile` 14 例中 10 例失败 | `local-web.mjs` 接线 `installBundledContent` 时用默认 logger（console） | logger 改写 stderr；同时保留 `package.json` 原权限（`chmod`，防 umask 0077 削成 0600） |
| 18 | `local-web-profile` 测试在测试前缀下读到宿主 `/opt/dsh-go/bundled`，安装 388 个技能 | `bundled-content.mjs` 把 `bundleRoot` 默认写成绝对路径 | 默认值改为模块同级的 `bundled/`（设备上仍是 `/opt/dsh-go/bundled`） |
| 19 | `host-terminal` 桥能力测试失败：引擎 helpers 未加载 | 融合清单漏拷上游 `runtime/tests/fixtures/host-terminal-engine/node_modules/` 4 个文件 | 从上游补齐该 fixture |
| 20 | 角色卡、APK、番茄作家三个 dsh-go 原生插件（dshGo UI 入口）在 DSH 0.3.0-rc.2 下整包被跳载，面板/输入框按钮全部消失 | extras 的 `bundled/manifest.json` 仍写 `dshVersion=0.3.0-rc.1`、`compat` 只豁免 rc.1，而三个本地插件 `engines.dsh` 是 `<0.3.0-0`（排除 rc 预发布），bake 直接用 extras 的值 | `ci/bake_extras.py` 改为从 `runtime/build-runtime.sh` 读取 `DSH_VERSION`，重写 manifest 的 `dshVersion` 并为所有保留插件追加当前版本的 compat 豁免；`local-dshcard` 的 `engines.dsh` 补上 0.3 范围；新增 `runtime/tests/test_bake_extras.py` 回归 |

## 环境性（非代码缺陷）

| 现象 | 说明 |
|------|------|
| golden 0.00% 像素差（2–26px） | 上游纯净代码在本机同样出现；字体/渲染亚像素差异，非本次融合引入 |
| `desktop/local_dsh`、`paired_computer` 两例 | 上游纯净代码在本机同样失败（真机/宿主环境依赖），非本次融合引入 |
| `performance_ui` 的 `MissingPluginException` | 平台通道在测试环境无实现，基线即如此 |
| `companion_page` 定时器悬挂 1 例 | 上游同代码复现，测试环境调度差异 |
| 鲸屿门控接入后 settings 金图待云端刷新 | 本机无 Flutter，`test/settings/goldens/about_light.png`、`about_dark.png`、`settings_hub_full_*.png` 仍是旧本地无门控快照；推送到 CI 后跑 `refresh-goldens` workflow（`flutter test --update-goldens test/settings ...`）即可 |
