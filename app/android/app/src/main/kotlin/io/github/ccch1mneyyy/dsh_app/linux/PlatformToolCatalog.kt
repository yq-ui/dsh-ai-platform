package io.github.ccch1mneyyy.dsh_app.linux

/** 与 runtime/mcp/tools-registry.mjs 一致的平台工具元数据（供 MCP 工具中心展示）。 */
object PlatformToolCatalog {
    val tools: List<Map<String, String>> = listOf(
        "agent.create" to "创建 Agent", "agent.delete" to "删除 Agent",
        "agent.assign" to "分配 Agent 任务", "agent.delegate" to "委派 Agent",
        "agent.message" to "Agent 消息", "agent.pause" to "暂停 Agent",
        "agent.resume" to "恢复 Agent", "agent.stop" to "停止 Agent",
        "team.create" to "创建团队", "team.add_member" to "添加成员",
        "team.remove_member" to "移除成员", "team.dispatch" to "分派任务",
        "team.status" to "团队状态", "team.history" to "团队历史",
        "model.list" to "列出模型", "model.configure" to "配置模型",
        "model.test" to "测试模型", "model.switch" to "切换模型",
        "skill.list" to "列出 Skill", "skill.install" to "安装 Skill",
        "skill.enable" to "启用 Skill", "skill.disable" to "禁用 Skill",
    ).map { (id, name) -> mapOf("id" to id, "name" to name) }
}
