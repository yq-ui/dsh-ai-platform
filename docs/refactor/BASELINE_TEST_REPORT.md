# 基线测试报告（Baseline Test Report）

- 生成时间：2026-12-22（Asia/Shanghai）
- 基线提交：`4a916e0`（main，工作树改动仅包含本次新增的 `docs/refactor/*.md`，未改源码）
- 结论：**本地缺少可执行的 Flutter/Android 构建链，不能落地本地 APK 构建**；已通过 GitHub Actions 对基线提交执行云端 CI，`Flutter analyze` 与部分平台检查通过，存在与本次重构无关的既有失败（见 §3、§4）。

## 1. 本地环境与工具链实测

| 检查项 | 命令/方式 | 结果 | 说明 |
|---|---|---|---|
| 仓库状态 | `git status --short --branch` | `## main...origin/main`，exit 0 | 审计前干净 |
| Node/npm | `node --version`、`npm --version` | `v24.22.3` / `11.19.1`，exit 0 | 可用于 JS/runtime 校验 |
| Dart ARM64 | `/opt/dart-arm64/dart-sdk/bin/dart --version` | Dart `3.13.5` linux_arm64，exit 0 | 不在 PATH；无法单独替代 Flutter 构建 |
| Flutter SDK 元数据 | `cat /opt/flutter-sdk/flutter/bin/cache/flutter.version.json` | Flutter `3.47.7` stable，Dart `3.13.5` | 满足 `pubspec.yaml` 的 `^3.13.4` |
| Flutter CLI（root） | `flutter --version` / `flutter --version --no-version-check` | exit 255 | `/opt/flutter-sdk` 自带 Dart 为 x86_64，在 root guard/QEMU 下无法运行；`FLUTTER_ALLOW_ROOT=1` 无效 |
| Dart pub get（x86_64） | `dart pub get --offline` | exit 139，QEMU SIGSEGV | `/opt/flutter-sdk` 自带 x64 Dart 在当前 ARM64 环境模拟运行失败 |
| 系统 Java | `/usr/lib/jvm/java-21-openjdk-arm64/bin/java -version` | OpenJDK `21.0.13.1`，exit 0 | 该目录仅 JRE，无 `javac`/`jar` |
| PATH `java`/`javac` | `java -version` | exit 127 | 包装器指向不存在的 `/tmp/dsh-extras-stage/...` |
| Gradle/Android SDK/adb | `command -v gradle adb`、检查常见 SDK 路径 | 缺失，exit 127/目录不存在 | `ANDROID_HOME`/`ANDROID_SDK_ROOT` 为空；`/root/.gradle` 无 wrapper 缓存 |
| Gradle wrapper | 检查 `app/android/gradlew`、`gradle-wrapper.jar` | 不存在 | 无法执行 `./gradlew` |
| `local.properties` | 检查 `app/android/local.properties` | 不存在 | `settings.gradle.kts` 需要 `flutter.sdk` |
| 依赖配置/构建产物 | 检查 `app/.dart_tool`、`app/build`、`runtime/out`、`runtime/out-tawcroot` | 均不存在 | 未进行过本地构建 |
| 构建脚本 dry-run | `bash tooling/build-apk.sh --dry-run -f all` | exit 0 | 仅打印计划命令（release arm64 / x64 `flutter build apk` 与 gradlew stop），没有真实构建；版本 1.9.2、构建号 12222219 |
| 云端入口 | `build.sh` | 未执行 | 会读取 GitHub token 并触发云构建；本次改用 GitHub API 直接 dispatch CI |

## 2. 云端基线 CI（当前运行）

- 工作流：`.github/workflows/ci.yml`，`workflow_dispatch`，ref=`main`。
- Run：`51082169324`，URL：<https://github.com/yq-ui/dsh-ai-platform/actions/runs/51082169324>
- 触发时间：2026-12-22 14:27:19 UTC；只读权限 `contents: read`；未修改仓库。
- 已确认通过：
  - `changes`：success；
  - `Android startup policy`：success；
  - `Flutter analyze`：success（说明基线 Dart/Flutter 静态分析通过）；
  - `Flutter visit-0`、`Flutter page-2`：success；
- 已确认失败（既有问题，与 UI 重构无关）：
  - `Generated files, tooling, SDK, web`：exit 1。`services/share-worker` 的 `npm test` 中 `test/stats-script.test.ts` 13 个测试失败（76 passed / 1 failed file / 2 skipped；1060 tests passed / 13 failed / 7 skipped）。失败断言包括 `stats.sh` 期望 `downloads: HTTP 400/403/404/422/503: ...` 实际为空、以及 `github-downloads.sh` 退出码 1。属于基线已有失败，不动 `services/share-worker`。
  - `Flutter page-1`：exit 1，`25 tests passed, 6 failed, 20 skipped`。失败位于 `app/test/companion/companion_page_test.dart` 的 “J actual Page binds four ordered receipts and output before durable acceptance” 系列（leave-during-fourth-input / cancel-during-fourth-input / leave-after-acceptance）；期望无额外请求时实际出现 `POST /api/session/projections`（companion-host-session）。属于基线已有测试失败，与主题/UI 重构无关，但后续全量 Flutter 测试中会持续出现。
  - `Flutter 0`、`Flutter 9`、`Flutter page-0`：截至最后一次查询为 failure，需要继续拉取日志归类（详见 §3 更新）。
- **最终结论（run 51082169324，completed/failure）**：24 个 job 中 7 个 success、16 个 failure、2 个 skipped（含聚合门禁 `CI OK` failure）。已确认通过的包括 `Android startup policy`、`Flutter analyze`、`Android JVM`、`Flutter visit-0`、`Flutter page-2` 等。
- 失败 job 清单：`Generated files, tooling, SDK, web`、`Dart packages`、`Runtime, bridge and memory replay`、`Flutter 0`–`Flutter 9`（10 个分片）、`Flutter page-0`、`Flutter page-1`、`CI OK`。
- 已知失败原因样本：
  - `Flutter 0`：1834 passed / 41 failed / 5 skipped。失败集中在既有 golden（lineage、composer_mention_picker、run_info_golden、wiring、local_optional、seats_pages 等）与 `performance_golden_test` 4 项；后者在基线即因 `MissingPluginException`（`dev.fluttercommunity.plus/connectivity_status`、`dsh/runtime/events`）失败，不是像素差异。
  - `Flutter 1`：1624 passed / 11 failed / 5 skipped。失败为 `model_selection_scope_test` 6 项、`provider_headers_backend_test` 1 项、`remote_golden_test` drawer_ssh 4 项。
  - `Flutter 2`：1826 passed / 34 failed / 4 skipped。失败集中在 chat/plus/model/plugin/team/workspace 等既有 golden 与 `performance_ui_test` 2 项。
  - `Flutter 7`：2217 passed / 10 failed / 32 skipped。失败为 `features_pages_test` all features 2 项与 `shell_golden_test` drawer/settings_appearance 8 项。
  - `Flutter page-1`：6 项 companion 页面测试因额外 `session/projections` 请求失败。
  - `Generated files, tooling, SDK, web`：share-worker stats tests 13 项失败。
  - 其余分片（Flutter 3/4/5/6/8/9、page-0、Dart packages、Runtime 等）同样失败，但日志未逐项展开，本报告只确认失败状态。
- 分支验证 run `51089807245`（commit `4b632a4`）与基线 run `51082169324` 的失败 job 集合完全一致（同为 16 个 failure、7 个 success、2 个 skipped），未新增失败 job；受影响的三组测试 `themes_plain_0`、`settings_widget_0`、`ui_config_widget_0` 在定向运行 `51095467630` 中 32 passed，仅剩 4 项既有 `performance_golden_test` MissingPluginException 失败。
- 本地额外安全探测：`sdk/plugin-kit` 执行 `npm test -- --test-reporter=spec` exit 0，日志统计 147 tests（135 pass / 0 fail / 12 skip；skip 主要为未设 `DSH_PREFIX` 与未 `npm install` 的 TS 类型测试）。`app` 目录用 plain `/opt/dart-arm64/.../dart analyze` exit 3、364,633 issues，原因是缺 `.dart_tool/package_config.json` 与 Flutter SDK/test imports，不作为质量结论；有效的 Flutter analyze 以云端 run 成功为准。

## 3. 本地基线结论

1. **不使用伪造结果**：本地没有可执行的 `flutter analyze` / `flutter test` / `flutter build apk`，本报告不把 dry-run 当真实构建。
2. **源码静态审计已覆盖**：入口、导航、49 个设置页、29 个功能目录项、Manifest 484 行、112 个通道字面量（含测试）、99 个 SharedPreferences 引用、3 个 SQLite 数据集、468 个 Kotlin 文件均已盘点（见其余 6 份文档）。
3. **构建验证路径**：后续阶段通过 GitHub Actions 云端执行：
   - 静态/单测：`POST /repos/yq-ui/dsh-ai-platform/actions/workflows/ci.yml/dispatches`，ref=工作分支；读取 run/job 日志；
   - APK：`.github/workflows/build-apk.yml` 支持 `workflow_dispatch`（`runtime` 布尔输入）或 push 触发；产物由 workflow 上传 artifact 并发布 release asset；
   - 发布签名工作流 `release-apk.yml` 使用 self-hosted runner + secrets，仅在明确发版时使用。
4. **本地可做的验证**：Python 脚本检查（如 `python3 app/tool/l10n_merge.py --check` 需 Flutter? 生成语法可用 Python）、Manifest/字符串/路径 diff、静态 grep、主题 JSON 结构自检可先本地执行；真实 Flutter 语义由云端验证。

## 4. 阶段验收命令计划

| 阶段 | 验证内容 | 预计命令/工作流 | 基线状态 |
|---|---|---|---|
| A 审计 | 7 份文档、Manifest 行、git 清洁、dry-run、CI 基线 | 本地命令 + CI run `51082169324` | 进行中（CI 剩余分片） |
| B 设计系统 | `theme_pack` JSON round-trip、默认主题测试、build_light/dark | 云端 `Flutter analyze` + 主题相关测试分片 | 待执行 |
| C 首页/导航 | shell/drawer/quick panel 测试、深链测试 | 云端 Flutter 分片 + 定向测试 | 待执行 |
| D 聊天 | chat 行缓存/流式几何/空状态测试 | 云端 Flutter 分片 | 待执行 |
| E Agent/团队/图谱 | agents/team/bots 测试 | 云端 Flutter 分片 | 待执行 |
| F 工作区/Skill/Plugin/MCP | workspace/terminal/plugins/features 测试 | 云端 Flutter 分片 | 待执行 |
| G 设置 | settings/appearance 测试 | 云端 Flutter 分片 | 待执行 |
| H 其他页面 | phone/linux/speech/media/tavern 等回归 | 云端 Flutter 分片 | 待执行 |
| I 集成交付 | Debug APK（side release arm64）、可选 Release、SHA256、日志 | `build-apk.yml` workflow_dispatch | 待执行 |

## 5. 风险与限制

- 本地环境是 ARM64 设备容器，Flutter SDK 自带 Dart 为 x86_64，root guard + QEMU 不可用；安装 Android SDK/Gradle 也可能受网络/存储限制，因此云端是唯一可靠构建路径。
- GitHub Actions public runner 资源有限；全量 Flutter 测试分片多，耗时较长。
- `runtime` 缓存键包含 `ci/overrides/**`，上次角色卡修复提交 `4a916e0` 带 `[skip ci]`，可能造成 runtime 缓存未命中；APK 构建时若 cache miss 会重建 runtime（需下载 extras/rootfs 并在 90 分钟超时内完成）。
- `workflow_dispatch runtime=false` 会跳过 runtime 缓存/构建，仅用于快速 UI 验证；正式交付 APK 需使用 `runtime=true` 或确保缓存命中。
- 现有基线测试失败不能被本工程“顺手修复”掩盖；交付报告中逐项标明是既有失败还是本次引入。

## 6. 状态更新

- 首次记录：2026-12-22 22:27 +08:00，CI run `51082169324` 进行中；本地基线命令均已执行并记录。
- 阶段 B 验证：run `51086521731`（8ecef36）因 `dafeiyu_brand.dart:151` 的 `use_null_aware_elements` lint 失败，已修复；run `51087271311`（bfc9bc5）`Flutter analyze` 通过但测试期望尚未更新；run `51089807245`（4b632a4）`Flutter analyze` 通过、失败 job 集合与基线完全一致；定向 run `51095467630`（786d30e）验证主题/外观测试 32 passed（4 项性能 golden 为基线 MissingPluginException）。
- 性能页黄金图已由 goldens workflow 在 commit `0263cd8` 重新渲染并替换为 4 张大肥鱼主题图；因 `performance_golden_test` 在基线即因平台通道缺失失败，黄金图替换不改变其通过/失败状态。