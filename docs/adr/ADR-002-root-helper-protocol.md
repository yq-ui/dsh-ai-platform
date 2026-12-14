# ADR-002 Root Helper 受控协议

- 状态：已采纳（2026-12-14）
- 背景：规划 13.2 要求 Root Helper 独立接口与操作白名单，不允许给 Agent 无边界的宿主 Root Shell。
- 决策：
  1. 复用 `RootStarter` 的 `su -c` 启动固定 `app_process` 服务模式，新增 `LinuxRootHelper` 协议。
  2. 操作白名单：`probe`、`startSession`（rootfs 路径必须在应用私有目录，mount 列表逐项校验）、`stopSession`（按 id）、`cleanupMounts`。
  3. 拒绝任何未列操作；不接受宿主 shell 字符串；超时与断连清理；操作写审计日志。
- 后果：Agent 只能通过 Linux 工具调用客体命令，不能直接调 Root Helper。
