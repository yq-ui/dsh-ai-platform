package io.github.ccch1mneyyy.dsh_app.linux

import android.content.Context
import io.github.ccch1mneyyy.dsh_app.runtime.launchLinuxProcess
import org.json.JSONObject
import java.io.File
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

data class LinuxSession(
    val id: String,
    val mode: String,
    val rootfs: String,
    val state: String,
)

/** Linux 客体会话：PRoot 直接起进程，CHROOT 经受控 RootHelper。 */
class LinuxSessionManager(private val context: Context) {
    private val helper = LinuxRootHelper(context)
    private val sessions = ConcurrentHashMap<String, LinuxSession>()
    private val tmpDir: File get() = File(context.cacheDir, "linux-tmp").also { it.mkdirs() }

    fun capabilities(rootfs: String? = null): Map<String, Any?> = capabilities(rootfs, resetChannels = false)

    /** 协议层刷新：清掉缓存过的通道，重新把所有 su 通道试一遍。 */
    fun refreshCapabilities(rootfs: String? = null): Map<String, Any?> = capabilities(rootfs, resetChannels = true)

    /** App 自带的 Ubuntu 24.04 运行环境：DSH 引擎自己用的那一套，不完整但无需安装。 */
    private fun nativeInfo(): Map<String, Any?> {
        val native = File(context.filesDir, "runtime/rootfs")
        val ready = File(native, "bin/sh").isFile
        return mapOf(
            "nativeReady" to ready,
            "nativeRootfs" to if (ready) native.canonicalPath else "",
            "fullRootfs" to File(context.filesDir, "linux/debian13/rootfs").absolutePath,
        )
    }

    /** 读 rootfs 里 etc/os-release 的 PRETTY_NAME，证明会话落在哪套系统上。 */
    fun osRelease(rootfs: String): String {
        return try {
            val f = File(rootfs, "etc/os-release")
            if (!f.isFile) return ""
            f.readLines().firstOrNull { it.startsWith("PRETTY_NAME=") }
                ?.substringAfter('=')?.trim()?.trim('"') ?: ""
        } catch (_: Exception) {
            ""
        }
    }

    private fun capabilities(rootfs: String?, resetChannels: Boolean): Map<String, Any?> {
        val local = LinuxCapabilitiesProbe.local(context)
        if (resetChannels) helper.reset()
        val probe = helper.probe()
        if (!probe.optBoolean("ok")) {
            return local.toMap() + mapOf(
                "selectedMode" to "proot",
                "rootError" to probe.optString("error", "root_probe_failed"),
                "rootChannel" to "",
                "rootAttempts" to probe.optString("attempts"),
            ) + nativeInfo()
        }
        var chrootWorks = false
        if (probe.optInt("uid", -1) == 0 && rootfs != null && File(rootfs, "bin/sh").isFile) {
            // /proc 与 /dev/null 也要在，否则 shell 能跑、apt 却不能；缺一件就退回 proot。
            val test = helper.runCommand(
                rootfs, listOf("/bin/sh", "-c", "test -r /proc/self/status && test -c /dev/null && uname -m"), 8_000,
            )
            chrootWorks = test.optBoolean("ok") && test.optString("stdout").trim() == "aarch64"
        }
        val caps = local.copy(
            rootAvailable = probe.optInt("uid", -1) == 0,
            selinuxEnforcing = probe.optBoolean("selinuxEnforcing", local.selinuxEnforcing),
            mountNamespaceIsolated = probe.optBoolean("mountNamespaceIsolated"),
            pidNamespaceAvailable = probe.optBoolean("pidNamespaceAvailable"),
            userNamespaceAvailable = probe.optBoolean("userNamespaceAvailable"),
            chrootExecWorks = chrootWorks,
        )
        return caps.toMap() + mapOf(
            "selectedMode" to caps.selectedMode(),
            "rootChannel" to probe.optString("channel"),
            "rootAttempts" to probe.optString("attempts"),
        ) + nativeInfo()
    }

    fun start(requestedMode: String, rootfs: String): Map<String, Any?> {
        val root = File(rootfs).canonicalFile
        if (!root.isDirectory || !root.path.startsWith(context.filesDir.canonicalPath) || root.path.contains("..")) {
            return mapOf("ok" to false, "code" to "invalid_rootfs")
        }
        val mode = when (requestedMode) {
            "proot" -> "proot"
            "chroot" -> "chroot"
            "auto" -> capabilities(root.path)["selectedMode"] as? String ?: "proot"
            else -> return mapOf("ok" to false, "code" to "invalid_mode")
        }
        if (mode == "chroot") {
            val caps = capabilities(root.path)
            if (caps["rootAvailable"] != true) return mapOf("ok" to false, "code" to "no_root")
            if (caps["chrootExecWorks"] != true) return mapOf("ok" to false, "code" to "chroot_unverified")
        }
        // 只补 Debian（完整版）的 DNS 与软件源；原生 Ubuntu 运行环境由 App 自己管，不碰它。
        if (root.path.contains("/files/linux/")) ensureGuestNetwork(root)
        val id = "s_" + UUID.randomUUID().toString().take(8)
        sessions[id] = LinuxSession(id, mode, root.path, "running")
        return mapOf(
            "ok" to true, "session" to id, "mode" to mode, "rootfs" to root.path,
            "os" to osRelease(root.path), "full" to root.path.contains("/files/linux/"),
        )
    }

    /**
     * Debian 的 /etc/resolv.conf 常是指向 systemd-resolved 的悬空软链，客人里没有 systemd 时
     * DNS 会静默失败（apt update 卡在解析）。只在它缺失或指向不存在目标时补一份可用的；
     * 同时把 apt 源换成清华镜像，手机网络下装包更快。只动客人 rootfs 里的配置。
     */
    private fun ensureGuestNetwork(root: File) {
        val etc = File(root, "etc").also { it.mkdirs() }
        try {
            val resolv = File(etc, "resolv.conf")
            val symlink = java.nio.file.Files.isSymbolicLink(resolv.toPath())
            if (symlink || !resolv.isFile || resolv.length() == 0L) {
                if (resolv.exists() || symlink) resolv.delete()
                resolv.writeText("nameserver 223.5.5.5\nnameserver 119.29.29.29\nnameserver 8.8.8.8\n")
            }
        } catch (_: Exception) {
        }
        // Debian 12/13 可能把源写在 sources.list 或 DEB822 的 sources.list.d/*.sources 里，
        // 两种都替换成清华镜像；https 也改成 http，最小 rootfs 里未必有 CA 证书。
        try {
            val files = mutableListOf(File(etc, "apt/sources.list"))
            File(etc, "apt/sources.list.d").listFiles()?.forEach { f ->
                if (f.isFile && (f.name.endsWith(".list") || f.name.endsWith(".sources"))) files.add(f)
            }
            for (f in files) {
                if (!f.isFile) continue
                var text = f.readText()
                for (host in listOf("deb.debian.org", "security.debian.org", "ftp.debian.org")) {
                    text = text.replace("http://$host/", "http://mirrors.tuna.tsinghua.edu.cn/")
                        .replace("https://$host/", "http://mirrors.tuna.tsinghua.edu.cn/")
                }
                f.writeText(text)
            }
        } catch (_: Exception) {
        }
        try {
            val conf = File(etc, "apt/apt.conf.d/99dsh-app-guest")
            conf.parentFile?.mkdirs()
            conf.writeText(
                "// proot 里 _apt 降权会触发 setgroups/permission 噪声；直连 root 并强制 IPv4。\n" +
                    "APT::Sandbox::User \"root\";\n" +
                    "Acquire::ForceIPv4 \"true\";\n" +
                    "Acquire::Retries \"3\";\n" +
                    "Acquire::http::Timeout \"30\";\n" +
                    "Acquire::https::Timeout \"30\";\n",
            )
        } catch (_: Exception) {
        }
    }

    private val installLock = Any()

    @Volatile var installRead: Long = 0L
    @Volatile var installTotal: Long = 0L

    /** 把内置 Debian 归档解压进 files/linux/debian13；并发调用只做一次。 */
    fun prepareBundled(): Map<String, Any?> {
        val installer = DebianInstaller(context)
        if (installer.installed()) return mapOf("ok" to true, "code" to "already_installed")
        synchronized(installLock) {
            if (installer.installed()) return mapOf("ok" to true, "code" to "already_installed")
            return try {
                val r = installer.installBundled("linux/debian_13_rootfs.tar.xz") { read, total ->
                    installRead = read
                    installTotal = total
                }
                if (r.ok) mapOf("ok" to true, "code" to "ok") else mapOf("ok" to false, "code" to r.code)
            } catch (e: Exception) {
                mapOf("ok" to false, "code" to e.javaClass.simpleName)
            }
        }
    }

    /** 只保留最近一个会话：换系统或重启前先停掉旧的常驻进程。 */
    fun startFresh(requestedMode: String, rootfs: String): Map<String, Any?> {
        val old = sessions.keys.toList()
        for (k in old) {
            stopDetached(k)
            sessions.remove(k)
        }
        return start(requestedMode, rootfs)
    }

    fun stop(id: String): Map<String, Any?> {
        val session = sessions.remove(id) ?: return mapOf("ok" to false, "code" to "unknown_session")
        stopDetached(id)
        return mapOf("ok" to true, "session" to id, "mode" to session.mode)
    }

    fun rootfsOf(id: String): String? = sessions[id]?.rootfs

    fun status(): List<Map<String, Any?>> = sessions.values.map {
        mapOf("id" to it.id, "mode" to it.mode, "rootfs" to it.rootfs, "state" to it.state)
    }

    fun runCommand(id: String, command: String, timeoutMs: Long = 30_000L): Map<String, Any?> {
        val session = sessions[id] ?: return mapOf("ok" to false, "code" to "unknown_session")
        if (command.isEmpty() || command.length > 8192) return mapOf("ok" to false, "code" to "bad_command")
        val timeout = timeoutMs.coerceIn(1_000L, 2_400_000L)
        return if (session.mode == "chroot") {
            val response: JSONObject = helper.runCommand(session.rootfs, listOf("/bin/sh", "-c", command), timeout)
            val error = response.optString("error")
            if (error.isNotEmpty()) {
                return mapOf("ok" to false, "code" to error, "stderr" to response.optString("stderr"))
            }
            mapOf(
                "ok" to response.optBoolean("ok"),
                "exitCode" to response.optInt("exitCode", -1),
                "stdout" to response.optString("stdout"),
                "stderr" to response.optString("stderr"),
                "timedOut" to response.optBoolean("timedOut"),
            )
        } else prootExec(session.rootfs, command, timeout)
    }

    private val keepers = ConcurrentHashMap<String, Process>()
    // 桌面画面轮询用常驻抓帧进程；和桌面 keeper 分开管理，页面离开/停止时单独销毁。
    private val captureKeepers = ConcurrentHashMap<String, Process>()

    fun modeOf(id: String): String? = sessions[id]?.mode

    private fun prootArgv(rootfs: String, command: String): List<String> {
        val native = context.applicationInfo.nativeLibraryDir
        val root = File(rootfs)
        File(root, "var/lib/dsh-app/empty").mkdirs()
        File(root, "var/lib/dsh-app/shm").mkdirs()
        // PRoot --link2symlink 的硬链接后备目录（PROOT_L2S_DIR）。引擎运行时 rootfs
        // 由 rtbuild 预建了 root/.l2s，但 Debian 完整版 rootfs 没有；缺了它任何 link(2)
        // 都会返回 ENOENT（Xvfb 创建 /tmp/.X0-lock 即报 Linking lock file failed）。
        File(root, "root/.l2s").mkdirs()
        return mutableListOf(
            "$native/libproot.so", "--kill-on-exit", "--link2symlink", "--sysvipc", "-L", "-0",
            "--rootfs=$rootfs", "--cwd=/root",
            "-b", "/dev", "-b", "/dev/urandom:/dev/random", "-b", "/proc",
            "-b", "/proc/self/fd:/dev/fd", "-b", "/proc/self/fd/0:/dev/stdin",
            "-b", "/proc/self/fd/1:/dev/stdout", "-b", "/proc/self/fd/2:/dev/stderr",
            "-b", "/sys",
            "-b", "${root.path}/var/lib/dsh-app/empty:/sys/fs/selinux",
            "-b", "${root.path}/var/lib/dsh-app/shm:/dev/shm",
            "/usr/bin/env", "-i", "HOME=/root", "USER=root", "LOGNAME=root", "SHELL=/bin/bash",
            "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
            "LANG=C.UTF-8", "TERM=xterm-256color", "TMPDIR=/tmp",
            "/bin/sh", "-c", command,
        )
    }

    private fun startProot(rootfs: String, command: String): Process {
        val native = context.applicationInfo.nativeLibraryDir
        val root = File(rootfs)
        return launchLinuxProcess(prootArgv(rootfs, command), mapOf(
            "PROOT_LOADER" to "$native/libproot-loader.so",
            "PROOT_TMP_DIR" to tmpDir.absolutePath,
            "PROOT_L2S_DIR" to "${root.path}/root/.l2s",
            "LD_LIBRARY_PATH" to native,
        ), context.filesDir)
    }

    private fun drain(process: Process, out: StringBuilder, err: StringBuilder) {
        val t1 = Thread { process.inputStream.bufferedReader().use { reader -> reader.forEachLine { l -> if (out.length < 65536) out.append(l).append('\n') } } }
        val t2 = Thread { process.errorStream.bufferedReader().use { reader -> reader.forEachLine { l -> if (err.length < 65536) err.append(l).append('\n') } } }
        t1.isDaemon = true; t2.isDaemon = true; t1.start(); t2.start()
    }

    private fun prootExec(rootfs: String, command: String, timeout: Long): Map<String, Any?> {
        return try {
            val process = startProot(rootfs, command)
            val out = StringBuilder(); val err = StringBuilder()
            drain(process, out, err)
            val finished = process.waitFor(timeout, TimeUnit.MILLISECONDS)
            if (!finished) { process.destroyForcibly(); return mapOf("ok" to false, "code" to "timeout", "stdout" to out.toString().take(65536), "stderr" to err.toString().take(65536)) }
            mapOf(
                "ok" to (process.exitValue() == 0), "exitCode" to process.exitValue(),
                "stdout" to out.toString().take(65536), "stderr" to err.toString().take(65536),
            )
        } catch (e: Exception) {
            mapOf("ok" to false, "code" to e.javaClass.simpleName)
        }
    }

    /**
     * 起一个常驻 PRoot 进程（Xvfb/XFCE 等后台服务）。
     * PRoot 带 --kill-on-exit，同步 runCommand 一结束就会清掉它的所有 tracee，所以后台桌面必须
     * 用这里的常驻进程：命令里最后 `wait`，进程随桌面一起活着；stop 时先 pkill 再销毁进程。
     */
    fun spawnDetached(id: String, command: String, logFile: File? = null): Map<String, Any?> {
        val session = sessions[id] ?: return mapOf("ok" to false, "code" to "unknown_session")
        if (command.isEmpty() || command.length > 8192) return mapOf("ok" to false, "code" to "bad_command")
        if (session.mode != "proot") return mapOf("ok" to false, "code" to "unsupported_mode")
        return try {
            keepers.remove(id)?.destroyForcibly()
            val process = startProot(session.rootfs, command)
            keepers[id] = process
            // 排空输出，避免客人进程写满管道阻塞；退出后清掉登记。logFile 用于保留 proot 自身诊断。
            val sink: (String) -> Unit = { line ->
                if (logFile != null) synchronized(logFile) {
                    runCatching { logFile.appendText(line + "\n") }
                }
            }
            val t1 = Thread { runCatching { process.inputStream.bufferedReader().forEachLine { line -> sink(line) } } }
            val t2 = Thread { runCatching { process.errorStream.bufferedReader().forEachLine { line -> sink(line) } } }
            t1.isDaemon = true; t2.isDaemon = true; t1.start(); t2.start()
            Thread {
                runCatching { process.waitFor() }
                keepers.remove(id, process)
            }.apply { isDaemon = true }.start()
            mapOf("ok" to true)
        } catch (e: Exception) {
            mapOf("ok" to false, "code" to e.javaClass.simpleName, "message" to (e.message ?: ""))
        }
    }

    fun stopDetached(id: String) {
        keepers.remove(id)?.let { runCatching { it.destroyForcibly() } }
        stopCapture(id)
    }

    /** 常驻抓帧 PRoot 进程：循环写最新 JPEG，宿主 frame() 直接读文件，避免每帧重启 PRoot。 */
    fun spawnCapture(id: String, command: String): Map<String, Any?> {
        val session = sessions[id] ?: return mapOf("ok" to false, "code" to "unknown_session")
        if (command.isEmpty() || command.length > 8192) return mapOf("ok" to false, "code" to "bad_command")
        if (session.mode != "proot") return mapOf("ok" to false, "code" to "unsupported_mode")
        return try {
            captureKeepers.remove(id)?.destroyForcibly()
            val process = startProot(session.rootfs, command)
            captureKeepers[id] = process
            val t1 = Thread { runCatching { process.inputStream.bufferedReader().forEachLine { } } }
            val t2 = Thread { runCatching { process.errorStream.bufferedReader().forEachLine { } } }
            t1.isDaemon = true; t2.isDaemon = true; t1.start(); t2.start()
            Thread {
                runCatching { process.waitFor() }
                captureKeepers.remove(id, process)
            }.apply { isDaemon = true }.start()
            mapOf("ok" to true)
        } catch (e: Exception) {
            mapOf("ok" to false, "code" to e.javaClass.simpleName)
        }
    }

    fun stopCapture(id: String) {
        captureKeepers.remove(id)?.let { runCatching { it.destroyForcibly() } }
    }

    /** 常驻 PRoot 进程是否还活着；桌面启动用它尽早发现 keeper 异常退出。 */
    fun isDetachedAlive(id: String): Boolean = keepers[id]?.isAlive == true

    fun close() {
        keepers.values.forEach { runCatching { it.destroyForcibly() } }
        keepers.clear()
        captureKeepers.values.forEach { runCatching { it.destroyForcibly() } }
        captureKeepers.clear()
        helper.close()
        sessions.clear()
    }
}
