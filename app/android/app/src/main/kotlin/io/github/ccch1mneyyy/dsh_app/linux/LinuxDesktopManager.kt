package io.github.ccch1mneyyy.dsh_app.linux

import java.io.File
import java.util.concurrent.ConcurrentHashMap

/**
 * 图形桌面：客体里用 Xvfb 提供无头 X 服务并启动 XFCE；
 * 画面由截图工具抓成 JPEG 后由宿主读取，输入用 `xdotool` 注入。
 * 不依赖 NDK/X11 原生模块，也不与其它图形服务冲突。
 *
 * 两个已踩过的坑：
 *  - Debian 13 自带 ImageMagick 7，命令是 `magick` / `magick-im7.q16` / `import-im7.q16`，
 *    没有 `/usr/bin/import`；只认 `import` 会让自动装完组件后仍报 desktop_packages_missing。
 *  - PRoot 带 --kill-on-exit，同步 runCommand 一退出就杀掉后台子进程；PRoot 会话里桌面用
 *    LinuxSessionManager.spawnDetached 的常驻进程保持，chroot 会话由 init 收养不受影响。
 */
class LinuxDesktopManager(private val sessions: LinuxSessionManager) {
    private val captures = ConcurrentHashMap<String, String>()

    private val toolProbe = """
        miss=""
        for c in Xvfb startxfce4 dbus-launch xdotool; do
          command -v "${'$'}c" >/dev/null 2>&1 || miss="${'$'}miss ${'$'}c"
        done
        cap=""
        if command -v import >/dev/null 2>&1; then cap=import
        elif command -v magick >/dev/null 2>&1; then cap=magick
        elif command -v magick-im7.q16 >/dev/null 2>&1; then cap=magick-im7.q16
        elif command -v import-im7.q16 >/dev/null 2>&1; then cap=import-im7.q16
        else miss="${'$'}miss imagemagick"
        fi
        echo "DSH_MISSING=${'$'}miss"
        echo "DSH_CAPTURE=${'$'}cap"
    """.trimIndent()

    private val startPrelude = """
        export DISPLAY=:0
        export XDG_RUNTIME_DIR=/run/user/0
        mkdir -p /run/user/0 /tmp/.X11-unix
        chmod 700 /run/user/0 2>/dev/null || true
        pkill -f 'Xvfb :0' 2>/dev/null || true
        sleep 1
        nohup Xvfb :0 -screen 0 1280x720x24 -nolisten tcp >/tmp/xvfb.log 2>&1 &
        for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40; do
          [ -S /tmp/.X11-unix/X0 ] && break
          sleep 0.25
        done
        nohup dbus-launch --exit-with-session startxfce4 >/tmp/xfce.log 2>&1 &
    """.trimIndent()

    /** PRoot 常驻：最后 wait，桌面活着进程就活着；PRoot 的 --kill-on-exit 负责收尾。 */
    private val keeperCommand = "$startPrelude\nwait\n"

    /** chroot 会话：后台子进程会被 init 收养，命令本身不需要 wait。 */
    private val startCommand = "$startPrelude\nsleep 3\npgrep -fl 'Xvfb|xfce4-session|xfwm4' | head -5 || true\n"

    private val stopCommand = """
        pkill -f startxfce4 2>/dev/null || true
        pkill -f xfce4-session 2>/dev/null || true
        pkill -f xfwm4 2>/dev/null || true
        pkill -f xfce4-panel 2>/dev/null || true
        pkill -f 'Xvfb :0' 2>/dev/null || true
        true
    """.trimIndent()

    private val statusCommand = "pgrep -fl 'Xvfb|xfce4-session|xfwm4|xfce4-panel' 2>/dev/null; echo DISPLAY=\$DISPLAY"

    /** 探测桌面依赖，返回缺少的组件与可用的截图命令。 */
    private fun probe(session: String): Map<String, Any?> {
        val result = sessions.runCommand(session, toolProbe, 12_000L)
        val stdout = result["stdout"] as? String ?: ""
        val missing = Regex("DSH_MISSING=(.*)").find(stdout)?.groupValues?.get(1)?.trim().orEmpty()
        val capture = Regex("DSH_CAPTURE=(\\S*)").find(stdout)?.groupValues?.get(1)?.trim().orEmpty()
        if (capture.isNotEmpty()) captures[session] = capture
        return mapOf("missing" to missing, "capture" to capture, "ok" to (result["ok"] == true))
    }

    /** 供界面先探测依赖：缺什么直接返回，不必等首次安装失败。 */
    fun missing(session: String): Map<String, Any?> {
        val p = probe(session)
        return mapOf(
            "ok" to (p["ok"] == true),
            "missing" to (p["missing"] ?: ""),
            "capture" to (p["capture"] ?: ""),
        )
    }

    fun start(session: String): Map<String, Any?> {
        val state = status(session)
        if (state["running"] == true) return mapOf("ok" to false, "code" to "already_running")
        val p = probe(session)
        if (p["ok"] != true) {
            return mapOf("ok" to false, "code" to "exec_failed")
        }
        val missing = (p["missing"] as? String).orEmpty()
        if (missing.isNotEmpty()) {
            return mapOf("ok" to false, "code" to "desktop_packages_missing", "missing" to missing)
        }
        val mode = sessions.modeOf(session) ?: "proot"
        val result = if (mode == "proot") {
            sessions.spawnDetached(session, keeperCommand)
        } else {
            sessions.runCommand(session, startCommand, 20_000L)
        }
        if (result["ok"] != true) {
            return mapOf(
                "ok" to false, "code" to (result["code"] ?: "desktop_start_failed"),
                "stderr" to (result["stderr"] ?: ""), "stdout" to (result["stdout"] ?: ""),
            )
        }
        // XFCE 起面板/wm 需要几秒；等到进程真出现再告诉界面“已启动”，避免画面永远空白。
        var running = false
        for (i in 0 until 20) {
            Thread.sleep(500)
            if (status(session)["running"] == true) { running = true; break }
        }
        return if (running) {
            mapOf("ok" to true, "code" to "ok", "mode" to mode, "capture" to (p["capture"] ?: ""))
        } else {
            mapOf("ok" to false, "code" to "desktop_start_failed", "mode" to mode)
        }
    }

    fun stop(session: String): Map<String, Any?> {
        sessions.runCommand(session, stopCommand, 12_000L)
        sessions.stopDetached(session)
        captures.remove(session)
        return status(session)
    }

    fun status(session: String): Map<String, Any?> {
        val result = sessions.runCommand(session, statusCommand, 8_000L)
        val stdout = result["stdout"] as? String ?: ""
        // 只认 XFCE 会话/窗口管理器/面板；“Xvfb 在跑”不等于桌面可用，
        // 否则启动会提前报成功、截出一张空画面。
        val running = Regex("xfce4-session|xfwm4|xfce4-panel").containsMatchIn(stdout)
        val display = Regex("DISPLAY=(:[0-9]{1,2})").find(stdout)?.groupValues?.get(1)
        return mapOf("ok" to true, "running" to running, "display" to display, "raw" to stdout)
    }

    private fun captureExpression(capture: String): String = when (capture) {
        "magick" -> "magick import"
        "magick-im7.q16" -> "magick-im7.q16 import"
        "import-im7.q16" -> "import-im7.q16"
        else -> "import"
    }

    /** 截取一帧（JPEG 字节）。宿主直接读客体 rootfs 内的文件，避免 base64 传输。 */
    fun frame(session: String, rootfs: String): Map<String, Any?> {
        var capture = captures[session]
        if (capture.isNullOrEmpty()) {
            capture = probe(session)["capture"] as? String
            if (capture.isNullOrEmpty()) return mapOf("ok" to false, "code" to "desktop_packages_missing")
        }
        val command = "export DISPLAY=:0; ${captureExpression(capture)} -window root -quality 70 /tmp/dsh-frame.jpg 2>/tmp/dsh-frame.err && echo DSH_FRAME_OK"
        val result = sessions.runCommand(session, command, 12_000L)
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
