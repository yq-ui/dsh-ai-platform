package io.github.ccch1mneyyy.dsh_app.linux

import android.content.Context
import io.github.ccch1mneyyy.dsh_app.runtime.launchLinuxProcess
import org.json.JSONObject
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * root 侧命令通道：逐条试遍手机上的 su 二进制与常见调用姿势，不绑定某个管理器。
 *
 * 每次探测只做 `id -u` 与几个只读查询；谁先稳定返回 uid=0 就用谁，结果和尝试记录
 * 一并回给工作台显示。只执行应用自己拼好的命令，rootfs 必须位于应用私有目录
 * files/linux/ 下；不写系统分区，不常驻，不改 su 管理器配置。
 */
class LinuxRootHelper(private val context: Context) {
    private data class Channel(val binary: String, val style: Int)

    private data class Raw(
        val exitCode: Int,
        val stdout: String,
        val stderr: String,
        val timedOut: Boolean,
        val error: String = "",
    )

    private var channel: Channel? = null
    private var attempts: List<String> = emptyList()
    private var lastFailureAt = 0L
    private var lastFailure: String? = null

    /** 按常见 root 方案的安装位置找 su，去重；一个都不存在时退回 PATH 里的 su。 */
    private fun suCandidates(): List<String> {
        val dirs = listOf("/system/bin", "/system/xbin", "/vendor/bin", "/product/bin", "/system_ext/bin")
        val out = LinkedHashSet<String>()
        for (dir in dirs) {
            val f = File(dir, "su")
            if (f.exists()) out += f.absolutePath
        }
        for (path in listOf("/su/bin/su", "/sbin/su", "/debug_ramdisk/su", "/data/adb/magisk/su", "/data/adb/ksu/bin/su")) {
            if (File(path).exists()) out += path
        }
        if (out.isEmpty()) out += "su"
        return out.toList()
    }

    private fun env(): Map<String, String> = mapOf(
        "PATH" to "/system/bin:/system/xbin:/vendor/bin:/product/bin:/system_ext/bin",
        "HOME" to context.filesDir.absolutePath,
        "ANDROID_ROOT" to "/system",
        "ANDROID_DATA" to "/data",
        "ANDROID_ART_ROOT" to "/apex/com.android.art",
        "ANDROID_I18N_ROOT" to "/apex/com.android.i18n",
        "ANDROID_TZDATA_ROOT" to "/apex/com.android.tzdata",
    )

    private fun styleName(style: Int): String = when (style) {
        0 -> "-c"
        1 -> "0 sh -c"
        2 -> "-- sh -c"
        else -> "root -c"
    }

    private fun argv(binary: String, style: Int, command: String): List<String> = when (style) {
        0 -> listOf(binary, "-c", command)
        1 -> listOf(binary, "0", "/system/bin/sh", "-c", command)
        2 -> listOf(binary, "--", "/system/bin/sh", "-c", command)
        else -> listOf(binary, "root", "-c", command)
    }

    /** 清掉已选通道，下一次探测会重新把所有 su 通道走一遍。 */
    @Synchronized
    fun reset() {
        channel = null
        attempts = emptyList()
        lastFailureAt = 0L
        lastFailure = null
    }

    private fun runWith(binary: String, style: Int, command: String, timeoutMs: Long): Raw {
        return try {
            val process = launchLinuxProcess(argv(binary, style, command), env(), context.filesDir)
            val out = StringBuilder()
            val err = StringBuilder()
            val t1 = Thread { process.inputStream.bufferedReader().use { it.forEachLine { l -> out.append(l).append('\n') } } }
            val t2 = Thread { process.errorStream.bufferedReader().use { it.forEachLine { l -> err.append(l).append('\n') } } }
            t1.isDaemon = true
            t2.isDaemon = true
            t1.start()
            t2.start()
            if (!process.waitFor(timeoutMs, TimeUnit.MILLISECONDS)) {
                process.destroyForcibly()
                return Raw(-1, out.toString().take(65536), err.toString().take(65536), true, "timeout")
            }
            t1.join(1000)
            t2.join(1000)
            Raw(process.exitValue(), out.toString().take(65536), err.toString().take(65536), false)
        } catch (e: Exception) {
            Raw(-1, "", e.javaClass.simpleName, false, e.javaClass.simpleName)
        }
    }

    /** 找到第一个能返回 uid=0 的 su 组合；每一步都有超时，不会卡住界面。 */
    private fun locate(): Boolean {
        channel?.let { return true }
        val log = mutableListOf<String>()
        for (binary in suCandidates()) {
            for (style in 0..3) {
                val raw = runWith(binary, style, "echo DSH_SU=\$(id -u 2>/dev/null)", 12_000)
                val uid = regexValue(raw.stdout, "DSH_SU")
                val note = when {
                    raw.timedOut -> "timeout"
                    raw.error.isNotEmpty() -> raw.error
                    raw.exitCode != 0 -> "exit ${raw.exitCode}"
                    uid == null -> "no_uid"
                    uid != "0" -> "uid=$uid"
                    else -> "uid=0"
                }
                log += "$binary ${styleName(style)}: $note"
                if (!raw.timedOut && raw.exitCode == 0 && uid == "0") {
                    channel = Channel(binary, style)
                    attempts = log
                    return true
                }
                // 超时多半是在等管理器弹授权框，换别的写法只会连着弹，跳过这个二进制的剩余姿势。
                if (raw.timedOut) break
            }
        }
        attempts = log
        return false
    }

    private fun regexValue(stdout: String, key: String): String? {
        val prefix = "$key="
        return stdout.lineSequence()
            .map { it.trim() }
            .firstOrNull { it.startsWith(prefix) }
            ?.substring(prefix.length)
            ?.trim()
    }

    /** 只读探测 root、SELinux 与 namespace；返回 uid=0 时才认为 root 可用。 */
    @Synchronized
    fun probe(): JSONObject {
        // 失败的探测记住 60 秒：每次进页面都重试 su 会连续弹授权框、拖住界面。
        if (channel == null) {
            val cached = lastFailure
            if (cached != null && System.currentTimeMillis() - lastFailureAt < 60_000L) {
                return JSONObject(cached)
            }
        }
        fun failure(error: String): JSONObject {
            val obj = JSONObject()
                .put("ok", false)
                .put("error", error)
                .put("attempts", attempts.joinToString("\n"))
            lastFailureAt = System.currentTimeMillis()
            lastFailure = obj.toString()
            return obj
        }
        if (!locate()) return failure("no_su_channel")
        val script = listOf(
            "echo DSH_ID=\$(id -u 2>/dev/null)",
            "echo DSH_SEL=\$(cat /sys/fs/selinux/enforce 2>/dev/null)",
            "P=\$(readlink /proc/self/ns/mnt 2>/dev/null)",
            "C=\$(unshare -m /system/bin/sh -c 'readlink /proc/self/ns/mnt' 2>/dev/null)",
            "if [ -n \"\$C\" ] && [ -n \"\$P\" ] && [ \"\$C\" != \"\$P\" ]; then echo DSH_MNT=1; else echo DSH_MNT=0; fi",
            "unshare -p -f /system/bin/true >/dev/null 2>&1 && echo DSH_PID=1 || echo DSH_PID=0",
            "unshare -U /system/bin/true >/dev/null 2>&1 && echo DSH_USR=1 || echo DSH_USR=0",
        ).joinToString("\n")
        val raw = runRawOnChannel(script, 20_000)
        if (raw.timedOut || raw.error.isNotEmpty()) {
            return failure(if (raw.timedOut) "probe_timeout" else raw.error)
        }
        val values = mutableMapOf<String, String>()
        for (line in raw.stdout.lineSequence().map { it.trim() }) {
            if (!line.startsWith("DSH_")) continue
            val i = line.indexOf('=')
            if (i > 0) values[line.substring(0, i)] = line.substring(i + 1).trim()
        }
        val uid = values["DSH_ID"]?.toIntOrNull()
        if (uid == null) return failure("probe_no_uid")
        val ch = channel
        return JSONObject()
            .put("ok", true)
            .put("uid", uid)
            .put("selinuxEnforcing", values["DSH_SEL"] == "1")
            .put("mountNamespaceIsolated", values["DSH_MNT"] == "1")
            .put("pidNamespaceAvailable", values["DSH_PID"] == "1")
            .put("userNamespaceAvailable", values["DSH_USR"] == "1")
            .put("channel", if (ch == null) "" else "${ch.binary} ${styleName(ch.style)}")
            .put("attempts", attempts.joinToString("\n"))
    }

    private fun runRawOnChannel(command: String, timeoutMs: Long): Raw {
        val ch = channel ?: return Raw(-1, "", "no_channel", false, "no_channel")
        return runWith(ch.binary, ch.style, command, timeoutMs)
    }

    /**
     * 在已选的 su 通道里启动客体会话：新 mount namespace 里挂 /proc、/dev、/sys，
     * 再 chroot 进 rootfs 执行 argv。调用方只传信任的 argv（/bin/sh -c 命令串）。
     */
    @Synchronized
    fun runCommand(rootfs: String, argv: List<String>, timeoutMs: Long): JSONObject {
        if (!locate()) {
            return JSONObject()
                .put("ok", false)
                .put("error", "no_su_channel")
                .put("attempts", attempts.joinToString("\n"))
        }
        if (!allowedRootfs(rootfs) || argv.isEmpty()) {
            return JSONObject().put("ok", false).put("error", "invalid_arguments")
        }
        val root = quote(rootfs)
        val procDir = quote("$rootfs/proc")
        val devDir = quote("$rootfs/dev")
        val sysDir = quote("$rootfs/sys")
        val inner = argv.joinToString(" ") { quote(it) }
        val script = "mkdir -p $procDir $devDir $sysDir && " +
            "mount -t proc proc $procDir && " +
            "mount --bind /dev $devDir && " +
            "mount --bind /sys $sysDir && " +
            "exec chroot $root $inner"
        val raw = runRawOnChannel("unshare -m /system/bin/sh -c ${quote(script)}", timeoutMs.coerceIn(1_000L, 2_400_000L))
        val ok = raw.error.isEmpty() && !raw.timedOut && raw.exitCode == 0
        return JSONObject()
            .put("ok", ok)
            .put("exitCode", raw.exitCode)
            .put("timedOut", raw.timedOut)
            .put("stdout", raw.stdout)
            .put("stderr", raw.stderr.ifEmpty { raw.error })
            .put("error", raw.error)
    }

    private fun quote(value: String): String = "'" + value.replace("'", "'\\''") + "'"

    /** 只允许应用私有目录下的 files/linux/ 根，且不允许 .. 穿越。 */
    private fun allowedRootfs(path: String): Boolean {
        if (!path.startsWith("/data/") || path.contains("..")) return false
        if (!path.contains("/files/linux/")) return false
        return File(path).isDirectory
    }

    @Synchronized
    fun close() {
        reset()
    }
}
