# 内置技能、插件与工具（自构 APK）

## 内容

从用户本机已安装的 DSH 环境整体打包，放进运行时引擎层 `opt/dsh-go/bundled`（APK 内为
`runtime/out/arm64-v8a/assets/runtime/rootfs-arm64-v8a.tar.xz` 的 `opt/dsh-go/bundled`）。
素材包 `extras.tar.xz`（1,087,654,848 字节，SHA-256 `c58d2ed7b1f2571e6e0650e4de6d10cbf193337ca3fa375d48235a389bbe99c3`）
在 CI 构建时下载、校验并合进 rootfs，不提交到 git。

| 类别 | 数量 | 路径 |
|---|---|---|
| 技能 | 389 个本机技能中 388 个（`site-login-playbook` 的 SKILL.md 是悬空软链，跳过） | `bundled/skills` → 启动时复制到 `$DSH_HOME/skills` |
| Cordis 插件 bundle | 22 个：`@liustack/modlens`、`@liustack/modsearch`、`@nanmicoder/dsh-agent-teams`、`@xmanrui/dsh-im`、`@yejiming/dsh-data-agent`、`agentero-dsh`、`deep-view`、`dsh-context`、`dsh-craft-anything`、`dsh-ego-browser`、`dsh-guizang-design`、`dsh-plugin-openmotion-local`、`dsh-prompt-switcher`、`dsh-rea`、`dsh-stack`、`local-relay-protocol`、`local-dsh-apk`、`local-dshcard`、`local-fanqie-writer`、`dsh-market-pro`、`local-auto-compact`、`@dsh-external/dsh-super-injector` | `bundled/node_modules`，注册进 `profiles/web/package.json` 的 `bundles` |
| 非 bundle 插件 | `local-image-motion`、`dshcard`、`@wasd258/dsh-prompt-inject` | 同上 node_modules + 写进 profile 的 `cordis.patch.yml` |
| 仓库覆写（`ci/overrides/node_modules`） | `local-relay-protocol`（1.1.0，中转协议自适应）、`local-auto-compact`（最新线上版）、`local-dshcard`（角色卡面板）、`yeqiu-armor`（0.7.0，叶秋破甲 Agent 预设）、`dsh-market-pro`（1.28.3）、`@dsh-external/dsh-super-injector`（0.3.3）、`@wasd258/dsh-prompt-inject`（0.1.3）、`dsh-prompt-switcher`（移动端心跳写入节流修复）；角色卡插件本体在 `ci/overrides/dshcard/`（不携带内置卡库） | 打包时按完整包替换覆盖 extras 并写入 manifest |
| 不再内置（bake 时从 manifest 与 rootfs 删除） | `@cocofhu/anime-find`、`ds-bot`、`dsh-ops`、`dsh-transcript-import`、`dsh-wechat-claw`、`local-ai-group`、`local-bot-team`、`local-hubcodex-balance`、`local-team-prompt`、`local-thinking-mode`、`local-long-memory`、`local-model-policy` | 写进 `manifest.removed`，旧安装启动时由 `bundled-content.mjs` 从 profile 清掉 |
| 插件运行时数据 | REA、craft-anything、dshcard、browser、openmotion | `bundled/rea` 等，启动时软链到 `~/.rea/dsh`、`~/.dsh/plugins-data/craft-anything` 等 |
| 逆向工具链 | Ghidra 12.1.4 + JDK21、jadx 1.5.7、frida 17.27.4、radare2 5.5.0、apktool 2.7.0、aapt/aapt2/apksigner/zipalign | `bundled/tools/re-tools`、`bundled/tools/android-sdk` 等 |
| 多媒体工具 | ffmpeg/ffprobe、Chromium（含所需共享库） | `bundled/tools/bin`、`bundled/tools/lib` |

## 怎么接上的

1. 构建时 CI 把 extras 解到 rootfs 的 `opt/dsh-go/bundled`，并按新 rootfs 更新 manifest 的
   `rootfsSha256/rootfsBytes/tarSha256/tarBytes/uncompressedBytes`。
2. `runtime/build-runtime.sh` 把 `runtime/boot/bundled-content.mjs` 与 `local-web.mjs` 一起放进
   `/opt/dsh-go/`；`RUNTIME_REVISION` 已从 r16 升到 r21，所以旧安装升级 APK 时会走引擎层更新，
   把新的 `/opt/dsh-go`（含 bundled 与新的启动脚本）替换进去，用户自己的 home 不动。
3. 每次引擎启动，`local-web.mjs` 在 profile 就绪后调用 `installBundledContent`：
   - 把 `bundled/skills/*` 复制到 `$DSH_HOME/skills`（带 `.dsh-bundled` 标记；用户改过的同名技能不动）；
  - 把 `bundled/node_modules/<name>` 软链进 `profiles/web/node_modules`，写进 `package.json` 的
    `dependencies`（link:）与 `dsh.profile.bundles`；bake 阶段已把每个包 `name@version` 写进
    `bundled/manifest.json` 的 `compat`（DSH 版本取 `runtime/build-runtime.sh` 的
    `DSH_VERSION`，当前 `0.3.0-rc.2`），启动时合并进 `profiles/web/compatibility.json`，
    旧插件不会因 `engines.dsh` 上界被拒绝加载；
   - 给 profile `cordis.patch.yml` 维护受管块，插入 image-motion / dshcard / prompt-inject；升级时按行补齐缺失条目，不重写已有用户配置；
   - 把 REA/craft/dshcard/browser/openmotion 软链到插件默认读取的家目录路径，创建
     `~/workspace/image-motion`；
   - 把 5 个 dsh-go 原生插件（`local-dsh-apk`、`local-dshcard`、`local-fanqie-writer`、`local-image-motion`、`dsh-prompt-switcher`）软链到 `$DSH_HOME/dsh-go/plugins`。
   - `local-auto-compact`：默认开启上下文自动压缩，按模型窗口的 80% 触发（保留 16% 原文），并在
     压缩前裁剪超长工具输出；`@wasd258/dsh-prompt-inject` 提供会话级系统提示词模板库与注入，
     `@dsh-external/dsh-super-injector` 提供运行时本地插件注入与热重载。
   - 角色卡（`dshcard`）：`ci/overrides/dshcard/plugin/index.js` 内置最新插件本体，
     不内置默认卡库（由用户导入）；`local-dshcard` 提供 App 原生「角色卡」面板，支持一键清空注入内容。
   - 叶秋破甲 Agent 预设（`yeqiu-armor`）：`ci/overrides/node_modules/yeqiu-armor/` 整包内置，自带
     `cordis.patch.yml`（preset-yeqiu + 客户端状态条）；`bundled-content.mjs` 在 profile 的
     `cordis.patch.yml` 受管块里写入 `agent-preset-registry` 的 `selectedDefault: yeqiu`，新会话默认
     选中「叶秋破甲」预设（用户自己改过默认预设则不覆盖）。
     角色卡导入支持 TXT/MD/JSON（V1/V2/V3、老酒馆字段、数组/包裹多卡、任意 JSON 扁平化）/JSONL/XML（多卡）/YAML（多文档、frontmatter）/HTML/PNG（tEXt/iTXt/zTXt）/ZIP（纯 JS、嵌套），同名导入覆盖更新，卡名规范化；面板导入后可在卡库中看到并注入。
   - `local-relay-protocol`：监听 `agent/request-error`，遇到中转站协议不匹配（`unsupported_endpoint`、
     `only supports the Responses API`、`wire_api = "responses"`、中文只支持/仅支持/不支持提示、
     404 路由不存在等）时，按报错点名的协议或依次尝试 `openai-responses` / `openai-completions` /
     `anthropic-messages` / `google-generative-ai`，用 `settings.mutate` 把该渠道 `api` 写回 profile
     并重试当前步骤；同一回合每种协议最多试一次，成功后后续请求直接走正确协议。
4. `rtbuild.py` 把工具路径与 `GHIDRA_INSTALL_DIR`/`JAVA_HOME` 写进启动环境与
   `/etc/profile.d/dsh-app.sh`；`tools/env.sh` 也导出同一组变量，供 `bash -lc` 使用。
5. 工具包装脚本里的 `/opt/dsh-re-tools`、`/usr/share/apktool` 等宿主旧路径已改成
   `/opt/dsh-go/bundled/tools/...`，技能文档里的路径同步改写。

## 没带进来的

- 宿主 `~/.dsh/profiles/web/cordis.patch.yml` 里的模型供应商（含 API key 引用）、ARC MCP Bearer
  token 等敏感配置没有复制；profile 用一个受管的最小配置块启动，模型/密钥由 App 里自己配置。
- `~/.dsh/keys`、`~/.dsh/profiles/web/package.json` 中的宿主私人路径、浏览器 cookies（`cookies.json`）、
  宿主日志与缓存没有复制。
- 宿主 389 个技能里 `site-login-playbook` 是悬空软链（SKILL.md 不存在），跳过。

## 验证

- `node --test runtime/tests/bundled-content.test.mjs`：8 项通过（技能复制/用户技能保留/插件注册幂等/受管块升级补齐）。
- `node --test ci/overrides/node_modules/local-relay-protocol/tests/*.test.mjs`：13 项通过（协议识别、提示选择、四协议轮换、冲突重试、0.3 无 agent 钩子负载）。
- `python3 ci/bake_extras.py` 在合成 rootfs 上验证：合并后 manifest 哈希、rootfs 内 bundled 内容正确。
- APK 构建成功后再检查包内 rootfs 归档与 manifest 的 `rootfsSha256` 与 release digest 一致。
