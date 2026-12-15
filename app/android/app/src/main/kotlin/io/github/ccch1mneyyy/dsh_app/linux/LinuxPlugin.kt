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
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink = events }
    override fun onCancel(arguments: Any?) { sink = null }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        worker.execute {
            val reply: Map<String, Any?> = try {
                when (call.method) {
                    "capabilities" -> manager.capabilities(call.argument<String>("rootfs"))
                    "refreshRoot" -> manager.refreshCapabilities(call.argument<String>("rootfs"))
                    "rootfsStatus" -> installer.status()
                    "installRootfs" -> {
                        val archive = File(call.argument<String>("archive") ?: "")
                        val r = installer.install(archive) { read, total ->
                            main.post { sink?.success(mapOf("event" to "installProgress", "read" to read, "total" to total)) }
                        }
                        mapOf("ok" to r.ok, "code" to r.code, "rootfs" to r.rootfs)
                    }
                    "sessionStart" -> manager.start(call.argument<String>("mode") ?: "auto", call.argument<String>("rootfs") ?: "")
                    "sessionStop" -> manager.stop(call.argument<String>("session") ?: "")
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
                    "installBundledRootfs" -> {
                        if (installer.installed()) {
                            mapOf("ok" to true, "code" to "already_installed", "rootfs" to installer.rootfsDir.absolutePath)
                        } else {
                            val staged = File(appContext.cacheDir, "debian13-bundled.tar.xz")
                            try {
                                // APK 里内置的归档先落到缓存，再走与外部归档相同的校验、解压、原子改名流程。
                                appContext.assets.open("linux/debian_13_rootfs.tar.xz").use { input ->
                                    staged.outputStream().use { output -> input.copyTo(output, 1 shl 16) }
                                }
                                val r = installer.install(staged) { read, total ->
                                    main.post { sink?.success(mapOf("event" to "installProgress", "read" to read, "total" to total)) }
                                }
                                mapOf("ok" to r.ok, "code" to r.code, "rootfs" to r.rootfs)
                            } catch (e: Exception) {
                                mapOf("ok" to false, "code" to e.javaClass.simpleName)
                            } finally {
                                staged.delete()
                            }
                        }
                    }
                    "installBox64" -> {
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
