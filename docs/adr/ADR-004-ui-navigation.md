# ADR-004 三主页面与十七项抽屉入口

- 状态：已采纳（2026-12-14）
- 背景：规划第十二章要求三主页面（聊天默认、BOT 团队、Linux 工作台）与抽屉 17 项。
- 决策：
  1. 在现有 `home_shell.dart` 现有结构上增加 Linux 工作台入口，聊天保持默认首页；BOT 团队复用/扩展现有 `ui/agents`、`ui/bots`。
  2. 抽屉入口映射到已有设置页与新增页；不删除既有页面与本地化。
  3. 所有设置页沿用 `SettingsPageMeta`/`SettingsIndex` 注册体系。
- 后果：不破坏现有导航测试；新增页面需在 `settings_pages.dart` 注册。
