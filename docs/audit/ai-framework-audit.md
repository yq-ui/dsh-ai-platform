# AI 框架审计（Phase 0）

## DSH Go 现有能力

- 多模型供应商接入与模型配置（设置页 `models`、引擎参数等）；DeepSeek/OpenAI 兼容能力已有实现。
- 子代理/团队：`app/lib/state/agents_state.dart` 的 `TeamController`、`TeamSnapshot`、`SubagentNode`；`app/lib/ui/agents/team_page.dart` 含成员/任务/消息页签。
- BOT：`app/lib/state/bots_state.dart`（`DsBotController`、`BotChatController`、`RoomChatController`）与 `app/lib/ui/bots/*` 页面。
- MCP：`app/lib/state/custom_mcp_state.dart`。

## 参考工程

- **Aether**：Kotlin/Compose、Agent 工具调用与权限参考；MIT。
- **CrewAI**：Python，Crews/Flows、任务委托、checkpoint；MIT；依赖较重（Qdrant、tokenizers、OpenTelemetry 等）。
- **CAMEL**：Python，多智能体 society、Workforce；Apache-2.0；可选扩展。
- **MCP Python SDK**：Python >=3.11，stdio/HTTP/SSE；MIT。

## 实施决策

- 统一 `TeamEngine` 接口；默认用原生编排（复用现有子代理/工具系统）保证可用；客体安装 CrewAI 后由 `crewai-adapter` 接管；CAMEL 为可选适配。
- 8 个预设角色：总指挥、Linux 管理员、高级程序员、技术研究员、逆向工程师、测试工程师、安全审查员、质量总审查员。
- 模型适配补充 Responses API、自定义端点和按 Agent 选模型；API Key 走现有加密存储，不入日志。
