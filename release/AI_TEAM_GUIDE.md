# BOT 团队

- 统一 TeamEngine 接口（`runtime/teams/team-engine.mjs`）：成员、任务、依赖、并行、暂停/恢复/停止、历史。
- 8 个预设角色：总指挥、Linux 管理员、高级程序员、技术研究员、逆向工程师、测试工程师、安全审查员、质量总审查员。
- 默认原生编排（`native-orchestrator.mjs`）；客体安装 CrewAI 后可用 `crewai-adapter.mjs`（未安装返回 `crewai_unavailable`）；CAMEL 为可选适配。
- 团队 UI 页面与宿主调用接线待完成。
