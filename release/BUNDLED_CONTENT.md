# 内置技能、插件与工具（自构 APK）

## 内容

从用户本机已安装的 DSH 环境整体打包，放进运行时引擎层 `opt/dsh-go/bundled`（APK 内为
`runtime/out/arm64-v8a/assets/runtime/rootfs-arm64-v8a.tar.xz` 的 `opt/dsh-go/bundled`）。
素材包 `extras.tar.xz`（1,087,654,848 字节，SHA-256 `c58d2ed7b1f2571e6e0650e4de6d10cbf193337ca3fa375d48235a389bbe99c3`）
在 CI 构建时下载、校验并合进 rootfs，不提交到 git。

| 类别 | 数量 | 路径 |
|---|---|---|
| 技能 | 389 个本机技能中 388 个（`site-login-playbook` 的 SKILL.md 是悬空软链，跳过） | `bundled/skills` → 启动时复制到 `$DSH_HOME/skills` |
| Cordis 插件 bundle | 27 个（`package.json` 里有 `dsh.bundle` 的全部已装包） | `bundled/node_modules`，注册进 `profiles/web/package.json` 的 `bundles` |
| 非 bundle 插件 | `local-model-policy`、`local-image-motion`、`dshcard` | 同上 node_modules + 写进 profile 的 `cordis.patch.yml` |
| 仓库新增内置 bundle | `local-thinking-mode`、`local-auto-compact`、`local-relay-protocol`、`local-long-memory`（`ci/overrides/node_modules`，打包时覆盖进 extras 并写入 manifest） | 同上 node_modules + 注册进 profile 的 `bundles`，由插件自带 `cordis.patch.yml` 激活 |
| 插件运行时数据 | REA、craft-anything、dshcard、browser、openmotion | `bundled/rea` 等，启动时软链到 `~/.rea/dsh`、`~/.dsh/plugins-data/craft-anything` 等 |
| 逆向工具链 | Ghidra 12.1.4 + JDK21、jadx 1.5.7、frida 17.27.4、radare2 5.5.0、apktool 2.7.0、aapt/aapt2/apksigner/zipalign | `bundled/tools/re-tools`、`bundled/tools/android-sdk` 等 |
| 多媒体工具 | ffmpeg/ffprobe、Chromium（含所需共享库） | `bundled/tools/bin`、`bundled/tools/lib` |

## 怎么接上的

1. 构建时 CI 把 extras 解到 rootfs 的 `opt/dsh-go/bundled`，并按新 rootfs 更新 manifest 的
   `rootfsSha256/rootfsBytes/tarSha256/tarBytes/uncompressedBytes`。
2. `runtime/build-runtime.sh` 把 `runtime/boot/bundled-content.mjs` 与 `local-web.mjs` 一起放进
   `/opt/dsh-go/`；`RUNTIME_REVISION` 已从 r16 升到 r18，所以旧安装升级 APK 时会走引擎层更新，
   把新的 `/opt/dsh-go`（含 bundled 与新的启动脚本）替换进去，用户自己的 home 不动。
3. 每次引擎启动，`local-web.mjs` 在 profile 就绪后调用 `installBundledContent`：
   - 把 `bundled/skills/*` 复制到 `$DSH_HOME/skills`（带 `.dsh-bundled` 标记；用户改过的同名技能不动）；
   - 把 `bundled/node_modules/<name>` 软链进 `profiles/web/node_modules`，写进 `package.json` 的
     `dependencies`（link:）与 `dsh.profile.bundles`；把每个包 `name@version` 写进
     `compatibility.json` 的 `0.3.0-rc.1` 豁免，旧插件不会因 `engines.dsh` 上界被拒绝加载；
   - 给 profile `cordis.patch.yml` 追加受管块（只追加一次），插入 model-policy / image-motion / dshcard；
   - 把 REA/craft/dshcard/browser/openmotion 软链到插件默认读取的家目录路径，创建
     `~/workspace/image-motion`；
   - 把 9 个 dsh-go 原生插件软链到 `$DSH_HOME/dsh-go/plugins`。
   - `local-thinking-mode`：在每次 `agent/pre-step` 读取 `$DSH_HOME/context-policy.json`，按所选档位
     （low/medium/high/xhigh/max）修改所有 agent（聊天、子代理、团队）当前模型的 reasoningEffort，
     模型不支持时按能力就近降档；`local-auto-compact`：默认开启上下文自动压缩，并按同一状态文件的
     「省流」开关把触发阈值提前（ratio 0.65 / retainRatio 0.12）并裁剪超长工具输出。App 设置页
     「思考与省流」通过桥接 `/dsh-go/v1/context-policy` 读写这个文件。
   - `local-relay-protocol`：中转站只开某一种协议时（404 `unsupported_endpoint`），在
     `agent/request-error` 识别协议不匹配，用 `settings.mutate` 把该渠道的 `api` 改成可用协议
     （responses / chat completions / anthropic / gemini）并重试当前步，同一回合最多 2 次。
   - `local-long-memory`：把滑出近期窗口的旧回合压成条目写进
     `$DSH_HOME/long-memory/<sessionId>.sqlite`（FTS5 trigram），每个新回合按当前输入检索前几条，
     以 `source.kind = 'long-memory'` 的 system-reminder 注入 surface，最近 10 条消息保持原文。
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

- `node --test runtime/tests/bundled-content.test.mjs`：2 项通过（技能复制/用户技能保留/插件注册幂等）。
- `python3 ci/bake_extras.py` 在合成 rootfs 上验证：合并后 manifest 哈希、rootfs 内 bundled 内容正确。
- APK 构建成功后再检查包内 rootfs 归档与 manifest 的 `rootfsSha256` 与 release digest 一致。
