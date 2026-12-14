package io.github.ccch1mneyyy.dsh_app.linux

/** 图形桌面：启动/停止 XFCE 会话并如实报告状态。画面嵌入由 X11 模块提供。 */
class LinuxDesktopManager(private val sessions: LinuxSessionManager) {
    private val startCommand = "export DISPLAY=:0; export XDG_RUNTIME_DIR=/run/user/0; " +
        "dbus-launch --exit-with-session startxfce4"
    private val stopCommand = "pkill -f startxfce4 2>/dev/null; pkill -f xfce4-session 2>/dev/null; true"
    private val statusCommand = "pgrep -fl 'xfce4-session|xfwm4|xfce4-panel' 2>/dev/null; echo DISPLAY=\$DISPLAY"

    fun start(session: String): Map<String, Any?> {
        val state = status(session)
        if (state["running"] == true) return mapOf("ok" to false, "code" to "already_running")
        val result = sessions.runCommand(session, startCommand, 15_000L)
        return mapOf("ok" to result["ok"], "code" to (result["code"] ?: if (result["ok"] == true) "ok" else "desktop_start_failed"), "result" to result)
    }

    fun stop(session: String): Map<String, Any?> {
        sessions.runCommand(session, stopCommand, 10_000L)
        return status(session)
    }

    fun status(session: String): Map<String, Any?> {
        val result = sessions.runCommand(session, statusCommand, 8_000L)
        val stdout = result["stdout"] as? String ?: ""
        val running = Regex("xfce4-session|xfwm4|xfce4-panel").containsMatchIn(stdout)
        val display = Regex("DISPLAY=(:[0-9]{1,2})").find(stdout)?.groupValues?.get(1)
        return mapOf("ok" to true, "running" to running, "display" to display, "raw" to stdout)
    }
}
