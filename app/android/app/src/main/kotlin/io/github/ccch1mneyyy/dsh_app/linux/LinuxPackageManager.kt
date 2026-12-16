package io.github.ccch1mneyyy.dsh_app.linux

/** 客体软件包命令构造与 .desktop 解析；命令在执行前做包名校验。 */
object LinuxPackageManager {
    private val PKG = Regex("^[a-z0-9][a-z0-9+.-]{0,63}$")

    fun build(action: String, packages: List<String> = emptyList(), term: String = ""): Map<String, Any?> {
        // 手机网络常见 IPv6 无路由，apt 优先 IPv6 会卡住/失败；强制 IPv4 并加重试与超时。
        val base = "DEBIAN_FRONTEND=noninteractive apt-get " +
            "-o Acquire::ForceIPv4=true -o Acquire::Retries=3 -o Acquire::http::Timeout=30 " +
            "-o Acquire::https::Timeout=30 -o APT::Sandbox::User=root"
        return when (action) {
            "update" -> mapOf("ok" to true, "command" to "$base update")
            "upgrade" -> mapOf("ok" to true, "command" to "$base upgrade -y")
            "list" -> mapOf("ok" to true, "command" to "dpkg-query -W -f='\${Package}\\t\${Version}\\n'")
            "search" -> if (Regex("^[a-z0-9][a-z0-9+.-]{0,63}$", RegexOption.IGNORE_CASE).matches(term.trim()))
                mapOf("ok" to true, "command" to "apt-cache search --names-only ${term.trim()}")
            else mapOf("ok" to false, "code" to "invalid_term")
            "install", "remove" -> {
                if (packages.isEmpty() || packages.size > 50) return mapOf("ok" to false, "code" to "packages_invalid")
                for (pkg in packages) {
                    if (!PKG.matches(pkg)) return mapOf("ok" to false, "code" to "invalid_package:$pkg")
                }
                val flag = if (action == "install") "install -y --no-install-recommends -f" else "remove -y"
                // 上次安装被系统中断时 dpkg 会留下未配置包，先配置完再装，避免一直报错。
                val heal = if (action == "install") "dpkg --configure -a >/dev/null 2>&1 || true; " else ""
                mapOf("ok" to true, "command" to "$heal$base $flag ${packages.joinToString(" ")}")
            }
            else -> mapOf("ok" to false, "code" to "unknown_action")
        }
    }

    /** 解析 .desktop 文件，返回 null 表示不是可启动的应用。 */
    fun parseDesktopEntry(text: String): Map<String, Any?>? {
        var inEntry = false
        var name = ""; var exec = ""; var icon = ""; var type = "Application"; var terminal = false
        val categories = mutableListOf<String>()
        for (raw in text.lineSequence()) {
            val line = raw.trim()
            if (line.isEmpty() || line.startsWith("#")) continue
            if (line.startsWith("[")) { inEntry = line == "[Desktop Entry]"; continue }
            if (!inEntry) continue
            val idx = line.indexOf('=')
            if (idx <= 0) continue
            val key = line.substring(0, idx).trim()
            val value = line.substring(idx + 1).trim()
            when (key) {
                "Name" -> name = value
                "Exec" -> exec = value
                "Icon" -> icon = value
                "Categories" -> { categories.clear(); categories.addAll(value.split(";").filter { it.isNotEmpty() }) }
                "Terminal" -> terminal = value.equals("true", ignoreCase = true)
                "Type" -> type = value
            }
        }
        if (name.isEmpty() || exec.isEmpty() || type != "Application") return null
        return mapOf("name" to name, "exec" to exec, "icon" to icon, "categories" to categories, "terminal" to terminal)
    }
}
