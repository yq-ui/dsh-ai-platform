# ADR-005 BOT 团队引擎适配

- 状态：已采纳（2026-12-14）
- 背景：规划第十章要求首选 CrewAI、CAMEL 扩展、统一 Agent Adapter。
- 决策：
  1. 定义统一 `TeamEngine` 接口（createTeam/addMember/removeMember/dispatch/pause/resume/status/history）。
  2. 默认实现原生编排（复用现有子代理与工具系统）保证无 Python 依赖时可用。
  3. 客体安装 CrewAI 后由 `crewai-adapter` 接管；CAMEL 为可选适配。缺失时明确提示并降级。
- 后果：团队功能不依赖客体内 Python 依赖是否装齐。
