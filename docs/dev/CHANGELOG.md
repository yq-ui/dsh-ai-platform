# CHANGELOG

## Unreleased — DSH AI Platform

### Added
- Linux runtime modules (`runtime/linux/`)：RootFS 清单与校验、会话参数与状态机、APT 命令与 `.desktop` 解析、Box64 ELF 识别、快照路径。
- Android `LinuxPlugin`（`dsh/linux`）：能力探测、Debian 13 RootFS 安装、会话启停、命令执行。
- Root 受控助手 `LinuxRootHelper`（`su -c app_process`，白名单 `probe`/`exec`，rootfs 必须位于应用私有目录）。
- Flutter Linux 工作台页面与设置入口（Android）。
- MCP 工具注册中心、BOT 团队引擎、模型协议适配（Responses API / Chat Completions）。
- 审计文档 `docs/audit/*`、ADR `docs/adr/*`。

### Fixed
- `runtime/build-runtime.sh` 的 proot `5.1.107.102` 已下架 → 升级 `5.1.107.105`。
