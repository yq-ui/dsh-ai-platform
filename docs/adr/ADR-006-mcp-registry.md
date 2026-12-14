# ADR-006 MCP 工具注册中心

- 状态：已采纳（2026-12-14）
- 背景：规划第十一章要求统一注册中心、权限、超时、日志，Agent 只能调用已分配工具。
- 决策：
  1. 工具元数据：id、name、description、input/output schema、permission、runtime、timeout、state。
  2. 工具调用前校验 schema 与工具分配；写操作标记用于权限层。
  3. 调用日志记录：发起 Agent、工具、参数摘要、任务 ID、起止时间、结果、错误；敏感内容脱敏。
  4. 首批 `linux.*` 工具已在 `runtime/linux/tool-catalog.mjs` 定义并经 `ctx.tools.register` 注册。
- 后果：MCP server/client 只是传输层，权限与日志在注册中心统一处理。
