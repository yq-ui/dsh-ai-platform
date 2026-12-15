package io.github.ccch1mneyyy.dsh_app.linux

import android.content.Context
import io.github.ccch1mneyyy.dsh_app.runtime.launchLinuxProcess
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.util.concurrent.TimeUnit

/**
 * 受控的 root 侧 Linux 助手。通过 `su -c` 启动固定的 app_process 服务，
 * 只接受 probe / exec 两个操作；rootfs 路径必须位于应用私有目录。
 * 不提供任意宿主 shell，不修改系统分区。
 */
class LinuxRootHelper(private val context: Context) {
    private var process: Process? = null
    private var writer: OutputStreamWriter? = null
    private var reader: BufferedReader? = null
    private val lock = Any()

    private fun quote(value: String): String = "'" + value.replace("'", "'\\''") + "'"

    private fun ensureProcess(): Boolean {
        process?.let { if (it.isAlive) return true }
        val info = context.applicationInfo
        val classpath = (listOf(info.sourceDir) + (info.splitSourceDirs?.toList() ?: emptyList())).joinToString(":")
        val command = "CLASSPATH=${quote(classpath)} exec /system/bin/app_process /system/bin ${LinuxRootHelperMain::class.java.name}"
        return try {
            val p = launchLinuxProcess(listOf("su", "-c", command), mapOf("PATH" to "/system/bin:/system/xbin", "HOME" to context.filesDir.absolutePath), context.filesDir)
            process = p
            writer = OutputStreamWriter(p.outputStream, Charsets.UTF_8)
            reader = BufferedReader(InputStreamReader(p.inputStream, Charsets.UTF_8))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun request(request: JSONObject, timeoutMs: Long = 30_000): JSONObject? = synchronized(lock) {
        if (!ensureProcess()) return null
        return try {
            writer?.write(request.toString() + "\n")
            writer?.flush()
            val line = reader?.readLine() ?: return null
            JSONObject(line)
        } catch (_: Exception) {
            close()
            null
        }
    }

    fun probe(): JSONObject? = request(JSONObject().put("op", "probe"), 15_000)

    fun runCommand(rootfs: String, argv: List<String>, timeoutMs: Long): JSONObject? {
        val body = JSONObject().put("op", "exec").put("rootfs", rootfs).put("timeoutMs", timeoutMs)
        body.put("argv", JSONArray(argv))
        return request(body, timeoutMs + 5_000)
    }

    fun close() {
        try { writer?.close() } catch (_: Exception) {}
        try { reader?.close() } catch (_: Exception) {}
        try { process?.destroyForcibly() } catch (_: Exception) {}
        process = null; writer = null; reader = null
    }
}

/** root 侧入口：从 stdin 读 JSON 行，向 stdout 写 JSON 行。 */
@androidx.annotation.Keep
object LinuxRootHelperMain {
    @JvmStatic
    fun main(args: Array<String>) {
        val input = BufferedReader(InputStreamReader(System.`in`, Charsets.UTF_8))
        val out = OutputStreamWriter(System.out, Charsets.UTF_8)
        while (true) {
            val line = input.readLine() ?: break
            val response = try {
                val req = JSONObject(line)
                when (req.optString("op")) {
                    "probe" -> probe()
                    "exec" -> runRequest(req)
                    else -> JSONObject().put("ok", false).put("error", "unknown_op")
                }
            } catch (e: Exception) {
                JSONObject().put("ok", false).put("error", e.javaClass.simpleName)
            }
            out.write(response.toString() + "\n")
            out.flush()
        }
    }

    private fun probe(): JSONObject {
        val out = JSONObject()
        out.put("ok", true)
        out.put("uid", android.os.Process.myUid())
        out.put("selinuxEnforcing", read("/sys/fs/selinux/enforce")?.trim() == "1")
        val parentNs = readlink("/proc/self/ns/mnt")
        val childNs = shell(listOf("unshare", "-m", "/system/bin/sh", "-c", "readlink /proc/self/ns/mnt"), 5_000)
        out.put("mountNamespaceIsolated", childNs.ok && parentNs != null && childNs.stdout.trim() != parentNs)
        out.put("pidNamespaceAvailable", shell(listOf("unshare", "-p", "-f", "/system/bin/true"), 5_000).ok)
        out.put("userNamespaceAvailable", shell(listOf("unshare", "-U", "/system/bin/true"), 5_000).ok)
        return out
    }

    private fun runRequest(req: JSONObject): JSONObject {
        val rootfs = req.optString("rootfs")
        val argvJson = req.optJSONArray("argv") ?: JSONArray()
        val argv = (0 until argvJson.length()).map { argvJson.optString(it) }
        if (!allowedRootfs(rootfs) || argv.isEmpty()) {
            return JSONObject().put("ok", false).put("error", "invalid_arguments")
        }
        val command = listOf("unshare", "-m", "/system/bin/sh", "-c", chrootScript(rootfs, argv))
        val result = shell(command, req.optLong("timeoutMs", 30_000L).coerceIn(1_000L, 640_000L))
        return JSONObject()
            .put("ok", result.ok)
            .put("exitCode", result.exitCode)
            .put("timedOut", result.timedOut)
            .put("stdout", result.stdout)
            .put("stderr", result.stderr)
    }

    private fun shellQuote(value: String): String = "'" + value.replace("'", "'\\''") + "'"

    /**
     * 只 chroot 不挂 /proc、/dev、/sys 的话，apt/dpkg 这类工具会直接失败（缺 /dev/null、/proc/self）。
     * 宿主在 unshare -m 出来的新 mount namespace 里绑好三处再 chroot，退出后自动回收，不污染宿主。
     */
    private fun chrootScript(rootfs: String, argv: List<String>): String {
        val root = shellQuote(rootfs)
        val procDir = shellQuote("$rootfs/proc")
        val devDir = shellQuote("$rootfs/dev")
        val sysDir = shellQuote("$rootfs/sys")
        val inner = argv.joinToString(" ") { shellQuote(it) }
        return "mkdir -p $procDir $devDir $sysDir && " +
            "mount -t proc proc $procDir && " +
            "mount --bind /dev $devDir && " +
            "mount --bind /sys $sysDir && " +
            "exec chroot $root $inner"
    }

    /** 只允许应用私有目录下的 files/linux/ 根，且不允许 .. 穿越。 */
    private fun allowedRootfs(path: String): Boolean {
        if (!path.startsWith("/data/") || path.contains("..")) return false
        if (!path.contains("/files/linux/")) return false
        return File(path).isDirectory
    }

    private data class ShellResult(
        val ok: Boolean, val exitCode: Int, val stdout: String, val stderr: String, val timedOut: Boolean,
    )

    private fun shell(command: List<String>, timeoutMs: Long): ShellResult {
        return try {
            val process = io.github.ccch1mneyyy.dsh_app.runtime.launchLinuxProcess(command, mapOf("PATH" to "/system/bin:/system/xbin"), null)
            val stdout = StringBuilder(); val stderr = StringBuilder()
            val t1 = Thread { process.inputStream.bufferedReader().use { it.forEachLine { l -> stdout.append(l).append('\n') } } }
            val t2 = Thread { process.errorStream.bufferedReader().use { it.forEachLine { l -> stderr.append(l).append('\n') } } }
            t1.isDaemon = true; t2.isDaemon = true; t1.start(); t2.start()
            if (!process.waitFor(timeoutMs, TimeUnit.MILLISECONDS)) {
                process.destroyForcibly()
                return ShellResult(false, -1, stdout.toString().take(65536), stderr.toString().take(65536), true)
            }
            t1.join(1000); t2.join(1000)
            ShellResult(process.exitValue() == 0, process.exitValue(), stdout.toString().take(65536), stderr.toString().take(65536), false)
        } catch (e: Exception) {
            ShellResult(false, -1, "", e.javaClass.simpleName, false)
        }
    }

    private fun read(path: String): String? = try { File(path).readText() } catch (_: Exception) { null }

    private fun readlink(path: String): String? = try {
        java.nio.file.Files.readSymbolicLink(File(path).toPath()).toString()
    } catch (_: Exception) { null }
}
