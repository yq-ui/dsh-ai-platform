# API 兼容性

- Flutter MethodChannel `dsh/linux`（新增，独立于既有 `dsh/runtime`）；旧通道未改。
- `SettingsPageId` 新增枚举值并同步 `spots.dart` 元数据与 `settings_pages.dart` 映射；未删除旧页面。
- `runtime/linux/tool-catalog.mjs` 保留原有 7 个工具，新增 11 个，共 18 个；`tools.mjs` 分派兼容旧名称。
- `runtime/teams/team-engine.mjs` 与 `runtime/mcp/registry.mjs` 为新增模块，无旧调用方。
