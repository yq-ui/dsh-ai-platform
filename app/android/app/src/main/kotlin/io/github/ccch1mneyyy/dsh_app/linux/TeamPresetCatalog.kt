package io.github.ccch1mneyyy.dsh_app.linux

/** 与 runtime/teams/team-engine.mjs 的 PRESET_ROLES 一致（供 BOT 团队页展示与选择）。 */
object TeamPresetCatalog {
    val roles: List<Map<String, String>> = listOf(
        "commander" to "总指挥",
        "linux-admin" to "Linux 管理员",
        "programmer" to "高级程序员",
        "researcher" to "技术研究员",
        "reverser" to "逆向工程师",
        "tester" to "测试工程师",
        "security" to "安全审查员",
        "quality" to "质量总审查员",
    ).map { (id, name) -> mapOf("id" to id, "name" to name) }
}
