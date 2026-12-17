package io.github.ccch1mneyyy.dsh_app.linux

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** Flutter 桥：MethodChannel `dsh/linux`、EventChannel `dsh/linux/events`。 */
class LinuxPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private lateinit var methods: MethodChannel
    private lateinit var events: EventChannel
    private lateinit var appContext: Context
    private lateinit var manager: LinuxSessionManager
    private lateinit var installer: DebianInstaller
    private lateinit var desktop: LinuxDesktopManager
    private lateinit var snapshots: LinuxSnapshotManager
    private val worker = Executors.newSingleThreadExecutor()
    // 能力探测可能要等 root 授权对话框；放独立线程，别让它把会话/桌面调用堵在单线程队列后面。
    private val probeWorker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        manager = LinuxSessionManager(appContext)
        installer = DebianInstaller(appContext)
        desktop = LinuxDesktopManager(manager)
        snapshots = LinuxSnapshotManager(appContext, installer)
        methods = MethodChannel(binding.binaryMessenger, "dsh/linux").also { it.setMethodCallHandler(this) }
        events = EventChannel(binding.binaryMessenger, "dsh/linux/events").also { it.setStreamHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        manager.close()
        worker.shutdownNow()
        probeWorker.shutdownNow()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink = events }
    override fun onCancel(arguments: Any?) { sink = null }

    /** 开始新会话前，把旧会话的桌面和常驻 PRoot 进程一并停掉，避免 Xvfb 残留占用。 */
    private fun stopActiveSessions() {
        for (s in manager.status()) {
            val id = s["id"] as? String ?: continue
            desktop.stop(id)
            manager.stop(id)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        // 进度查询不走单线程 worker：解压时 worker 被占着，走队列会让进度一直停在 0。
        if (call.method == "installProgress") {
            result.success(mapOf("ok" to true, "read" to manager.installRead, "total" to manager.installTotal))
            return
        }
        val executor = if (call.method == "capabilities" || call.method == "refreshRoot") probeWorker else worker
        executor.execute {
            val reply: Map<String, Any?> = try {
                when (call.method) {
                    "capabilities" -> manager.capabilities(call.argument<String>("rootfs"))
                    "refreshRoot" -> manager.refreshCapabilities(call.argument<String>("rootfs"))
                    "rootfsStatus" -> installer.status()
                    "installRootfs" -> {
                        val archive = File(call.argument<String>("archive") ?: "")
                        val r = installer.install(archive) { read, total ->
                            manager.installRead = read
                            manager.installTotal = total
                            main.post { sink?.success(mapOf("event" to "installProgress", "read" to read, "total" to total)) }
                        }
                        mapOf("ok" to r.ok, "code" to r.code, "rootfs" to r.rootfs)
                    }
                    "sessionStart" -> manager.start(call.argument<String>("mode") ?: "auto", call.argument<String>("rootfs") ?: "")
                    "sessionInfo" -> {
                        val list = manager.status()
                        val first = list.firstOrNull()
                        val firstRoot = first?.get("rootfs") as? String
                        mapOf(
                            "ok" to true,
                            "session" to (first?.get("id") ?: ""),
                            "mode" to (first?.get("mode") ?: ""),
                            "rootfs" to (firstRoot ?: ""),
                            "os" to (if (firstRoot != null) manager.osRelease(firstRoot) else ""),
                            "full" to (firstRoot?.contains("/files/linux/") == true),
                        )
                    }
                    // 一键完整版：缺安装就解压内置归档，再起会话，返回真实 OS 名。
                    "readyFull" -> {
                        stopActiveSessions()
                        if (!installer.installed()) {
                            val r = manager.prepareBundled()
                            if (r["ok"] != true) {
                                mapOf("ok" to false, "code" to (r["code"] ?: "install_failed"), "full" to true, "os" to "", "mode" to "", "session" to "")
                            } else {
                                // 一键进入固定用 proot：不弹 su 授权、不因 root 探测卡住启动；
                                // root/chroot 仍可通过显式 sessionStart("chroot") 使用。
                                val started = manager.startFresh("proot", installer.rootfsDir.absolutePath)
                                mapOf(
                                    "ok" to started["ok"], "code" to (started["code"] ?: "ok"),
                                    "session" to (started["session"] ?: ""), "mode" to (started["mode"] ?: ""),
                                    "rootfs" to installer.rootfsDir.absolutePath,
                                    "os" to (started["os"] ?: ""), "full" to true,
                                )
                            }
                        } else {
                            val started = manager.startFresh("proot", installer.rootfsDir.absolutePath)
                            mapOf(
                                "ok" to started["ok"], "code" to (started["code"] ?: "session_start_failed"),
                                "session" to (started["session"] ?: ""), "mode" to (started["mode"] ?: ""),
                                "rootfs" to installer.rootfsDir.absolutePath,
                                "os" to (started["os"] ?: ""), "full" to true,
                            )
                        }
                    }
                    // 一键原生版：App 自带的 Ubuntu 运行环境起会话。
                    "readyNative" -> {
                        stopActiveSessions()
                        val native = File(appContext.filesDir, "runtime/rootfs")
                        if (!File(native, "bin/sh").isFile) {
                            mapOf("ok" to false, "code" to "native_not_ready", "full" to false, "os" to "", "mode" to "", "session" to "")
                        } else {
                            val started = manager.startFresh("proot", native.absolutePath)
                            mapOf(
                                "ok" to started["ok"], "code" to (started["code"] ?: "session_start_failed"),
                                "session" to (started["session"] ?: ""), "mode" to (started["mode"] ?: ""),
                                "rootfs" to native.absolutePath,
                                "os" to (started["os"] ?: ""), "full" to false,
                            )
                        }
                    }
                    "sessionStop" -> {
                        val id = call.argument<String>("session") ?: ""
                        desktop.stop(id)
                        manager.stop(id)
                    }
                    "sessionStatus" -> mapOf("ok" to true, "sessions" to manager.status())
                    "exec" -> manager.runCommand(call.argument<String>("session") ?: "", call.argument<String>("command") ?: "",
                        (call.argument<Number>("timeoutMs")?.toLong()) ?: 30_000L)
                    "packages" -> {
                        val plan = LinuxPackageManager.build(
                            call.argument<String>("action") ?: "list",
                            call.argument<List<String>>("packages") ?: emptyList(),
                            call.argument<String>("term") ?: "",
                        )
                        if (plan["ok"] != true) plan else manager.runCommand(
                            call.argument<String>("session") ?: "", plan["command"] as String,
                            (call.argument<Number>("timeoutMs")?.toLong()) ?: 1_800_000L,
                        )
                    }
                    "desktopStart" -> desktop.start(call.argument<String>("session") ?: "")
                    "desktopStop" -> desktop.stop(call.argument<String>("session") ?: "")
                    "desktopStartCapture" -> desktop.startCapture(call.argument<String>("session") ?: "")
                    "desktopStopCapture" -> {
                        desktop.stopCapture(call.argument<String>("session") ?: "")
                        mapOf("ok" to true)
                    }
                    "desktopStatus" -> desktop.status(call.argument<String>("session") ?: "")
                    "desktopFrame" -> {
                        val sid = call.argument<String>("session") ?: ""
                        val rootfs = manager.rootfsOf(sid)
                        if (rootfs == null) mapOf("ok" to false, "code" to "unknown_session")
                        else desktop.frame(sid, rootfs)
                    }
                    "desktopTap" -> desktop.tap(
                        call.argument<String>("session") ?: "",
                        call.argument<Number>("x")?.toInt() ?: 0,
                        call.argument<Number>("y")?.toInt() ?: 0,
                    )
                    "desktopType" -> desktop.type(call.argument<String>("session") ?: "", call.argument<String>("text") ?: "")
                    "desktopKey" -> desktop.key(call.argument<String>("session") ?: "", call.argument<String>("key") ?: "")
                    "desktopMove" -> desktop.move(
                        call.argument<String>("session") ?: "",
                        call.argument<Number>("dx")?.toInt() ?: 0,
                        call.argument<Number>("dy")?.toInt() ?: 0,
                    )
                    "desktopClick" -> desktop.click(
                        call.argument<String>("session") ?: "",
                        call.argument<Number>("button")?.toInt() ?: 1,
                    )
                    "desktopPointer" -> desktop.pointer(call.argument<String>("session") ?: "")
                    "installBundledRootfs" -> {
                        if (installer.installed()) {
                            mapOf("ok" to true, "code" to "already_installed", "rootfs" to installer.rootfsDir.absolutePath)
                        } else {
                            try {
                                // 直接从 APK 资产并行二次解压，不再先复制到 cache。
                                val r = installer.installBundled("linux/debian_13_rootfs.tar.xz") { read, total ->
                                    manager.installRead = read
                                    manager.installTotal = total
                                    main.post { sink?.success(mapOf("event" to "installProgress", "read" to read, "total" to total)) }
                                }
                                mapOf("ok" to r.ok, "code" to r.code, "rootfs" to r.rootfs)
                            } catch (e: Exception) {
                                mapOf("ok" to false, "code" to e.javaClass.simpleName)
                            }
                        }
                    }
                    "installBox64" -> {
                        // 目标只有完整版 rootfs。未安装时不能先建出 files/linux/debian13 目录：
                        // DebianInstaller.install 会把它当成“已存在安装”而拒绝首次解压。
                        if (!installer.installed()) {
                            mapOf("ok" to false, "code" to "rootfs_not_installed")
                        } else {
                            val target = java.io.File(installer.rootfsDir, "usr/local/bin/box64")
                            try {
                                target.parentFile?.mkdirs()
                                appContext.assets.open("runtime/box64/box64").use { input ->
                                    target.outputStream().use { output -> input.copyTo(output) }
                                }
                                target.setExecutable(true, false)
                                mapOf("ok" to true, "path" to target.absolutePath)
                            } catch (e: Exception) {
                                mapOf("ok" to false, "code" to e.javaClass.simpleName)
                            }
                        }
                    }
                    "box64Status" -> {
                        val r = manager.runCommand(call.argument<String>("session") ?: "", "command -v box64 && box64 --version 2>&1 | head -1", 10_000L)
                        mapOf("ok" to r["ok"], "installed" to ((r["stdout"] as? String)?.contains("Box64") == true), "raw" to r)
                    }
                    "snapshot" -> snapshots.create(call.argument<String>("name") ?: "")
                    "restore" -> snapshots.restore(call.argument<String>("name") ?: "")
                    "snapshotList" -> mapOf("ok" to true, "snapshots" to snapshots.list())
                    "logs" -> mapOf("ok" to true, "lines" to emptyList<Map<String, Any?>>())
                    "platformTools" -> mapOf("ok" to true, "tools" to PlatformToolCatalog.tools)
                    "teamPresets" -> mapOf("ok" to true, "roles" to TeamPresetCatalog.roles)
                    else -> mapOf("ok" to false, "code" to "unknown_method")
                }
            } catch (e: Exception) {
                mapOf("ok" to false, "code" to e.javaClass.simpleName)
            }
            main.post { result.success(reply) }
        }
    }
}
