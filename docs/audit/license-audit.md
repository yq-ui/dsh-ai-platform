# 许可证审计（Phase 0）

| 资产/模块 | 许可证 | 结论 |
|---|---|---|
| dsh-Go（主工程） | GNU AGPL-3.0 | 主工程许可证；新增代码沿用 |
| fluxlinux-main | GNU GPL-3.0 | 可作为实现参考；若移植 `terminal-emulator`/`termux-x11` 模块，须保留版权与通知，并核对 AGPL-3.0 组合条款 |
| magicdesk-main | GNU GPL-3.0-only（保留部分 MIT 历史文件与第三方通知） | `x11-runtime`/`terminal-runtime` 若移植须逐文件核对许可；`native/shroot` 为空子模块，不能假设存在 |
| aether-main | MIT | 可参考/移植，保留 MIT 声明 |
| python-sdk-main (MCP) | MIT | 以客体运行或抽取协议实现，保留声明 |
| camel-master | Apache-2.0 | 含 NOTICE/专利条款，若移植须附 NOTICE 与修改声明 |
| crewAI-main | MIT | 客体运行，保留声明 |
| box64-main | MIT | 编译产物随包分发需附 MIT 文本 |
| Debian 13 RootFS | Debian 各组件各自许可 | 不塞进 APK；按需下载到应用私有目录，保留 `/usr/share/doc` 版权信息 |
| 第三方二进制（proot 等） | 已在 `THIRD_PARTY_NOTICES.md` 登记 | 保持原状 |

## 实施规则

1. 所有移植代码在文件头保留原始版权与许可证。
2. `release/LICENSES/` 汇总上述许可证文本；最终 APK 的第三方声明与 `THIRD_PARTY_NOTICES.md` 同步更新。
3. 不把 GPL 模块与主工程代码混成同一文件；仅通过独立模块/原样文件引入并保留声明。
