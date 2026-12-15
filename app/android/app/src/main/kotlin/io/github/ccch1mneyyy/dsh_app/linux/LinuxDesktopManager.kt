package io.github.ccch1mneyyy.dsh_app.linux

import java.io.File

/**
 * 图形桌面：客体里用 Xvfb 提供无头 X 服务并启动 XFCE；
 * 画面由 `import` 截图后由宿主读取，输入用 `xdotool` 注入。
 * 不依赖 NDK/X11 原生模块，也不与其它图形服务冲突。
 */
class LinuxDesktopManager(private val sessions: LinuxSessionManager) {
    private val startCommand = """
        export DISPLAY=:0
        export XDG_RUNTIME_DIR=/run/user/0
        pkill -f 'Xvfb :0' 2>/dev/null || true
        sleep 1
        nohup Xvfb :0 -screen 0 1280x720x24 >/tmp/xvfb.log 2>&1 &
        sleep 2
        nohup dbus-launch --exit-with-session startxfce4 >/tmp/xfce.log 2>&1 &
        sleep 3
        pgrep -fl 'Xvfb|xfce4-session|xfwm4' | head -5 || true
    """.trimIndent()

    private val stopCommand = """
        pkill -f xfce4-session 2>/dev/null || true
        pkill -f startxfce4 2>/dev/null || true
        pkill -f 'Xvfb :0' 2>/dev/null || true
        true
    """.trimIndent()

    private val statusCommand = "pgrep -fl 'Xvfb|xfce4-session|xfwm4|xfce4-panel' 2>/dev/null; echo DISPLAY=\$DISPLAY"

    fun start(session: String): Map<String, Any?> {
        val state = status(session)
        if (state["running"] == true) return mapOf("ok" to false, "code" to "already_running")
        val tools = sessions.runCommand(
            session,
            "command -v Xvfb && command -v startxfce4 && command -v dbus-launch && command -v xdotool && command -v import",
            8_000L,
        )
        if (tools["ok"] != true) return mapOf("ok" to false, "code" to "desktop_packages_missing")
        val result = sessions.runCommand(session, startCommand, 20_000L)
        val ok = result["ok"] == true
        return mapOf("ok" to ok, "code" to (result["code"] ?: if (ok) "ok" else "desktop_start_failed"), "result" to result)
    }

    fun stop(session: String): Map<String, Any?> {
        sessions.runCommand(session, stopCommand, 10_000L)
        return status(session)
    }

    fun status(session: String): Map<String, Any?> {
        val result = sessions.runCommand(session, statusCommand, 8_000L)
        val stdout = result["stdout"] as? String ?: ""
        val running = Regex("Xvfb|xfce4-session|xfwm4|xfce4-panel").containsMatchIn(stdout)
        val display = Regex("DISPLAY=(:[0-9]{1,2})").find(stdout)?.groupValues?.get(1)
        return mapOf("ok" to true, "running" to running, "display" to display, "raw" to stdout)
    }

    /** 截取一帧（JPEG 字节）。宿主直接读客体 rootfs 内的文件，避免 base64 传输。 */
    fun frame(session: String, rootfs: String): Map<String, Any?> {
        val capture = "export DISPLAY=:0; import -window root -quality 70 /tmp/dsh-frame.jpg 2>/tmp/dsh-frame.err && echo DSH_FRAME_OK"
        val result = sessions.runCommand(session, capture, 12_000L)
        if (result["ok"] != true) return mapOf("ok" to false, "code" to (result["code"] ?: "capture_failed"), "stderr" to result["stderr"])
        val file = File(File(rootfs), "tmp/dsh-frame.jpg")
        if (!file.isFile) return mapOf("ok" to false, "code" to "frame_missing")
        return mapOf("ok" to true, "bytes" to file.readBytes())
    }

    /** 注入一次指针点击（客体坐标）。 */
    fun tap(session: String, x: Int, y: Int): Map<String, Any?> {
        val cmd = "export DISPLAY=:0; xdotool mousemove --sync $x $y click 1"
        val result = sessions.runCommand(session, cmd, 8_000L)
        return mapOf("ok" to result["ok"], "code" to result["code"])
    }

    /** 注入文本输入。 */
    fun type(session: String, text: String): Map<String, Any?> {
        val escaped = text.replace("'", "'\\''")
        val cmd = "export DISPLAY=:0; xdotool type --delay 30 '$escaped'"
        val result = sessions.runCommand(session, cmd, 10_000L)
        return mapOf("ok" to result["ok"], "code" to result["code"])
    }
}
