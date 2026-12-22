package io.github.ccch1mneyyy.dsh_app.linux

import android.system.Os
import android.system.OsConstants
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/**
 * 图形桌面：客体里用 Xvfb 提供无头 X 服务并启动 XFCE；
 * 画面由截图工具抓成 JPEG 后由宿主读取，输入用 `xdotool` 注入。
 * 不依赖 NDK/X11 原生模块，也不与其它图形服务冲突。
 *
 * 已踩过的坑：
 *  - Debian 13 自带 ImageMagick 7，命令是 `magick` / `magick-im7.q16` / `import-im7.q16`，
 *    没有 `/usr/bin/import`；只认 `import` 会让自动装完组件后仍报 desktop_packages_missing。
 *  - PRoot 带 --kill-on-exit，同步 runCommand 一退出就杀掉后台子进程；PRoot 会话里桌面用
 *    LinuxSessionManager.spawnDetached 的常驻进程保持，chroot 会话由 init 收养不受影响。
 *  - XFCE 就绪与否由客体内 watcher 写 /tmp/dsh-desktop-ready 标记，宿主直接读 rootfs 文件，
 *    不再每次轮询都起一个 PRoot 进程跑 pgrep（那会把启动拖到几分钟）。
 */
class LinuxDesktopManager(private val sessions: LinuxSessionManager) {
    private val captures = ConcurrentHashMap<String, String>()

    private val toolProbe = """
        miss=""
        for c in Xvfb startxfce4 dbus-launch xdotool pgrep pkill; do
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
        rm -f /tmp/dsh-desktop-ready /tmp/xfce.log /tmp/xvfb.log /tmp/dsh-frame.jpg /tmp/.dsh-frame-next.jpg /tmp/dsh-input.fifo
        pkill -f '[s]tartxfce4' 2>/dev/null || true
        pkill -f '[x]fce4-session' 2>/dev/null || true
        pkill -f '[x]fwm4' 2>/dev/null || true
        pkill -f '[x]fce4-panel' 2>/dev/null || true
        pkill -f '[X]vfb :0' 2>/dev/null || true
        sleep 1
        rm -f /tmp/.X0-lock /tmp/.X0-lock.tmp /tmp/.tX0-lock /tmp/.X11-unix/X0 2>/dev/null || true
        command -v dbus-uuidgen >/dev/null 2>&1 && dbus-uuidgen --ensure=/etc/machine-id 2>/dev/null || true
        nohup Xvfb :0 -screen 0 1280x720x24 -nolisten tcp >/tmp/xvfb.log 2>&1 &
        for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40; do
          [ -S /tmp/.X11-unix/X0 ] && break
          sleep 0.25
        done
        if [ ! -S /tmp/.X11-unix/X0 ]; then
          echo fail > /tmp/dsh-desktop-ready.tmp && mv -f /tmp/dsh-desktop-ready.tmp /tmp/dsh-desktop-ready
          exit 1
        fi
        nohup dbus-launch --exit-with-session startxfce4 >/tmp/xfce.log 2>&1 &
    """.trimIndent()

    /** XFCE 起来后补浅色壁纸与根窗口颜色：不补的话首帧抓图是全黑。 */
    private val paintWallpaper = """
        export DISPLAY=:0
        export XDG_RUNTIME_DIR=/run/user/0
        mkdir -p /usr/share/backgrounds
        if [ ! -f /usr/share/backgrounds/dsh-paper.png ]; then
          if command -v convert >/dev/null 2>&1; then
            convert -size 1280x720 gradient:#f4f2f5-#e8ecf2 /usr/share/backgrounds/dsh-paper.png 2>/dev/null || true
          fi
        fi
        command -v xsetroot >/dev/null 2>&1 && xsetroot -solid #eceff4 2>/dev/null || true
        if [ -f /usr/share/backgrounds/dsh-paper.png ] && command -v xfconf-query >/dev/null 2>&1; then
          for i in 1 2 3 4 5 6 7 8 9 10; do
            xfconf-query -c xfce4-desktop -m >/dev/null 2>&1 && break
            sleep 0.5
          done
          xfconf-query -c xfce4-desktop -l 2>/dev/null | grep -E 'last-image$' > /tmp/dsh-wp.props 2>/dev/null || true
          while read -r prop; do
            [ -n "${'$'}prop" ] && xfconf-query -c xfce4-desktop -p "${'$'}prop" -s /usr/share/backgrounds/dsh-paper.png 2>/dev/null || true
          done < /tmp/dsh-wp.props
        fi
        if command -v xfdesktop >/dev/null 2>&1; then
          pkill -f "[x]fdesktop" 2>/dev/null || true
          nohup xfdesktop >/tmp/xfdesktop.log 2>&1 &
        fi
    """.trimIndent()

    private fun writeWallpaperScript(rootfs: String): File? {
        return try {
            val file = File(File(rootfs), "tmp/dsh-wallpaper.sh")
            file.parentFile?.mkdirs()
            file.writeText(paintWallpaper)
            file
        } catch (_: Exception) {
            null
        }
    }

    /** 客体内等待 XFCE 出现并写就绪标记；单次 proot 启动，宿主直接读文件。 */
    private val readyWatcher = """
        if timeout 60 sh -c 'until pgrep -f "[x]fce4-session|[x]fwm4" >/dev/null 2>&1; do sleep 0.25; done'; then
          echo ok > /tmp/dsh-desktop-ready.tmp && mv -f /tmp/dsh-desktop-ready.tmp /tmp/dsh-desktop-ready
        else
          echo fail > /tmp/dsh-desktop-ready.tmp && mv -f /tmp/dsh-desktop-ready.tmp /tmp/dsh-desktop-ready
        fi
    """.trimIndent()

    // 关键：脚本必须落到客体 /tmp 文件再执行，不能把正文内联进 /bin/sh -c。
    // 内联时 proot 主进程与客体内 shell 的 argv 会包含整段脚本（其中有 nohup Xvfb :0、
    // startxfce4 等字样），脚本第一行的 pkill -f 就会把承载自己的 shell / proot 杀掉，
    // 表现就是设备上 desktop_start_timeout（marker 永远不出现、日志为空）。
    private val desktopScript = """
        #!/bin/sh
        $startPrelude
        if [ "${'$'}1" = "wait" ]; then
          ( $readyWatcher ) &
          rm -f /tmp/dsh-input.fifo
          mkfifo /tmp/dsh-input.fifo 2>/dev/null || true
          (
            exec 3<> /tmp/dsh-input.fifo
            while :; do
              if IFS= read -r line <&3; then
                sh -c "${'$'}line" </dev/null >/dev/null 2>&1
              fi
            done
          ) &
          wait
        else
          $readyWatcher
        fi
    """.trimIndent() + "\n"

    private fun writeDesktopScript(rootfs: String): File? {
        return try {
            val file = File(File(rootfs), "tmp/dsh-desktop.sh")
            file.parentFile?.mkdirs()
            file.writeText(desktopScript)
            file
        } catch (_: Exception) {
            null
        }
    }

    private val stopCommand = """
        pkill -f '[s]tartxfce4' 2>/dev/null || true
        pkill -f '[x]fce4-session' 2>/dev/null || true
        pkill -f '[x]fwm4' 2>/dev/null || true
        pkill -f '[x]fce4-panel' 2>/dev/null || true
        pkill -f '[X]vfb :0' 2>/dev/null || true
        rm -f /tmp/dsh-desktop-ready /tmp/dsh-frame.jpg /tmp/.dsh-frame-next.jpg /tmp/dsh-input.fifo
        true
    """.trimIndent()

    // 方括号写法避免 pgrep/pkill -f 匹配到承载这条命令的 sh 自身（它的 cmdline 里就有模式串），
    // 否则 status 永远显示运行中，而 stop 会先把执行 stop 的 shell 自己杀掉。
    private val statusCommand = "pgrep -fl '[X]vfb|[x]fce4-session|[x]fwm4|[x]fce4-panel' 2>/dev/null; echo DISPLAY=\$DISPLAY"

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

    private fun logTail(rootfs: String): String {
        return try {
            val files = listOf("tmp/dsh-desktop.out", "tmp/dsh-desktop.log", "tmp/xfce.log", "tmp/xvfb.log")
            val text = files.mapNotNull { rel ->
                val f = File(rootfs, rel)
                if (f.isFile) f.readText() else null
            }.joinToString("\n").trim()
            if (text.length > 2000) text.takeLast(2000) else text
        } catch (_: Exception) {
            ""
        }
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
        val rootfs = sessions.rootfsOf(session) ?: return mapOf("ok" to false, "code" to "unknown_session")
        val mode = sessions.modeOf(session) ?: "proot"
        sessions.stopCapture(session)
        val script = writeDesktopScript(rootfs)
            ?: return mapOf("ok" to false, "code" to "desktop_script_failed")
        if (script.length() > 8192L) return mapOf("ok" to false, "code" to "desktop_script_too_long")
        val marker = File(File(rootfs), "tmp/dsh-desktop-ready")
        marker.delete()
        val prootLog = File(File(rootfs), "tmp/dsh-desktop.log")
        prootLog.delete()
        val result = if (mode == "proot") {
            sessions.spawnDetached(
                session,
                "/bin/sh /tmp/dsh-desktop.sh wait > /tmp/dsh-desktop.out 2>&1",
                prootLog,
            )
        } else {
            sessions.runCommand(session, "/bin/sh /tmp/dsh-desktop.sh > /tmp/dsh-desktop.out 2>&1", 75_000L)
        }
        if (result["ok"] != true) {
            return mapOf(
                "ok" to false, "code" to (result["code"] ?: "desktop_start_failed"),
                "log" to logTail(rootfs),
                "stderr" to (result["stderr"] ?: ""), "stdout" to (result["stdout"] ?: ""),
            )
        }
        // 宿主侧轮询客体内写出的标记文件，最多等 70 秒；不再为每轮启动 PRoot。
        var outcome = ""
        var waited = 0
        while (waited < 70_000) {
            if (marker.isFile) {
                // 只认完整写入的 ok/fail；写到一半或旧文件不算。
                val text = runCatching { marker.readText().trim() }.getOrDefault("")
                if (text == "ok" || text == "fail") {
                    outcome = text
                    break
                }
            }
            if (mode == "proot" && waited >= 1500 && !sessions.isDetachedAlive(session)) break
            Thread.sleep(250)
            waited += 250
        }
        if (outcome == "ok") {
            runCatching {
                writeWallpaperScript(rootfs)?.let {
                    sessions.runCommand(session, "/bin/sh /tmp/dsh-wallpaper.sh >/tmp/dsh-wallpaper.out 2>&1", 25_000L)
                }
            }
        }
        if (outcome != "ok") {
            val log = logTail(rootfs)
            if (mode == "proot") sessions.stopDetached(session)
            return mapOf(
                "ok" to false,
                "code" to if (outcome == "fail") "desktop_start_failed" else "desktop_start_timeout",
                "mode" to mode, "log" to log,
            )
        }
        return mapOf("ok" to true, "code" to "ok", "mode" to mode, "capture" to (p["capture"] ?: ""))
    }

    /**
     * 启动常驻抓帧循环（仅 PRoot）：一个 proot 里循环 magick import，把最新帧原子写到
     * /tmp/dsh-frame.jpg。页面在的时候才运行，宿主 frame() 读文件即可，不再每帧启一次 PRoot+magick。
     */
    fun startCapture(session: String): Map<String, Any?> {
        val rootfs = sessions.rootfsOf(session) ?: return mapOf("ok" to false, "code" to "unknown_session")
        if (sessions.modeOf(session) != "proot") return mapOf("ok" to false, "code" to "unsupported_mode")
        val capture = captures[session] ?: (probe(session)["capture"] as? String)
        if (capture.isNullOrEmpty()) return mapOf("ok" to false, "code" to "desktop_packages_missing")
        val cmd = captureExpression(capture)
        val script = File(File(rootfs), "tmp/dsh-capture.sh")
        val body = "#!/bin/sh\nexport DISPLAY=:0\nwhile :; do\n" +
            "  $cmd -window root -resize 960x540 -quality 60 /tmp/.dsh-frame-next.jpg 2>/dev/null && mv -f /tmp/.dsh-frame-next.jpg /tmp/dsh-frame.jpg\n" +
            "  sleep 0.5\ndone\n"
        return try {
            script.parentFile?.mkdirs()
            script.writeText(body)
            sessions.spawnCapture(session, "/bin/sh /tmp/dsh-capture.sh")
        } catch (e: Exception) {
            mapOf("ok" to false, "code" to e.javaClass.simpleName)
        }
    }

    fun stopCapture(session: String) {
        sessions.stopCapture(session)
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
        val file = File(File(rootfs), "tmp/dsh-frame.jpg")
        // 常驻抓帧循环写出的最新帧：5 秒内的文件直接读，零 Proot 启动开销。
        if (file.isFile && System.currentTimeMillis() - file.lastModified() < 5_000L) {
            val bytes = runCatching { file.readBytes() }.getOrNull()
            if (bytes != null) return mapOf("ok" to true, "bytes" to bytes)
        }
        var capture = captures[session]
        if (capture.isNullOrEmpty()) {
            capture = probe(session)["capture"] as? String
            if (capture.isNullOrEmpty()) return mapOf("ok" to false, "code" to "desktop_packages_missing")
        }
        // 兜底（chroot / 抓帧循环未启动）：单次抓帧。
        val command = "export DISPLAY=:0; ${captureExpression(capture)} -window root -resize 960x540 -quality 60 /tmp/dsh-frame.jpg 2>/tmp/dsh-frame.err && echo DSH_FRAME_OK"
        val result = sessions.runCommand(session, command, 12_000L)
        if (result["ok"] != true) return mapOf("ok" to false, "code" to (result["code"] ?: "capture_failed"), "stderr" to result["stderr"])
        if (!file.isFile) return mapOf("ok" to false, "code" to "frame_missing")
        return mapOf("ok" to true, "bytes" to file.readBytes())
    }

    // 键盘/鼠标输入走桌面 keeper 里的 FIFO 输入循环：宿主只写 FIFO，常驻客体内 shell
    // 依次执行 xdotool，不再每次按键/点击都重启 PRoot。FIFO 不存在或 keeper 不在时退回单次命令。
    private val inputKeys = setOf(
        "Return", "BackSpace", "Tab", "Escape", "Delete", "Home", "End",
        "Up", "Down", "Left", "Right", "Page_Up", "Page_Down",
    )

    private fun writeFifo(rootfs: String, command: String): Boolean {
        val path = File(File(rootfs), "tmp/dsh-input.fifo").path
        if (!File(path).exists()) return false
        return try {
            val fd = Os.open(path, OsConstants.O_WRONLY or OsConstants.O_NONBLOCK, 0)
            try {
                val bytes = (command.replace("\n", " ") + "\n").toByteArray(Charsets.UTF_8)
                var off = 0
                while (off < bytes.size) {
                    val n = Os.write(fd, bytes, off, bytes.size - off)
                    if (n <= 0) break
                    off += n
                }
                true
            } finally {
                Os.close(fd)
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun sendInput(session: String, command: String, timeoutMs: Long = 8_000L): Map<String, Any?> {
        val rootfs = sessions.rootfsOf(session)
        if (rootfs != null && sessions.isDetachedAlive(session) && writeFifo(rootfs, command)) {
            return mapOf("ok" to true)
        }
        val result = sessions.runCommand(session, "export DISPLAY=:0; $command", timeoutMs)
        return mapOf("ok" to result["ok"], "code" to result["code"])
    }

    /** 注入一次指针点击（客体坐标）。 */
    fun tap(session: String, x: Int, y: Int): Map<String, Any?> =
        sendInput(session, "xdotool mousemove --sync $x $y click 1")

    /** 注入文本输入。 */
    fun type(session: String, text: String): Map<String, Any?> {
        val escaped = text.replace("'", "'\\''")
        return sendInput(session, "xdotool type --delay 12 '$escaped'", 10_000L)
    }

    /** 特殊键（只允许白名单键名）。 */
    fun key(session: String, key: String): Map<String, Any?> {
        if (key !in inputKeys) return mapOf("ok" to false, "code" to "bad_key")
        return sendInput(session, "xdotool key --clearmodifiers $key")
    }

    /** 鼠标相对移动（客体像素）。 */
    fun move(session: String, dx: Int, dy: Int): Map<String, Any?> {
        val x = dx.coerceIn(-2000, 2000)
        val y = dy.coerceIn(-2000, 2000)
        if (x == 0 && y == 0) return mapOf("ok" to true)
        return sendInput(session, "xdotool mousemove_relative -- $x $y")
    }

    /** 鼠标按键，1=左键 3=右键。 */
    fun click(session: String, button: Int): Map<String, Any?> {
        if (button !in 1..5) return mapOf("ok" to false, "code" to "bad_button")
        return sendInput(session, "xdotool click $button")
    }

    /** 读取当前指针位置（进入鼠标模式时用来同步屏幕上的箭头）。 */
    fun pointer(session: String): Map<String, Any?> {
        val result = sessions.runCommand(session, "export DISPLAY=:0; xdotool getmouselocation --shell 2>/dev/null", 8_000L)
        val out = result["stdout"] as? String ?: ""
        val x = Regex("X=(-?\\d+)").find(out)?.groupValues?.get(1)?.toIntOrNull()
        val y = Regex("Y=(-?\\d+)").find(out)?.groupValues?.get(1)?.toIntOrNull()
        if (x == null || y == null) return mapOf("ok" to false, "code" to "pointer_unknown")
        return mapOf("ok" to true, "x" to x, "y" to y)
    }
}
