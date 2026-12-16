package io.github.ccch1mneyyy.dsh_app.linux

import android.content.Context
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** RootFS 快照：应用私有目录内复制/恢复，名称严格校验。 */
class LinuxSnapshotManager(private val context: Context, private val installer: DebianInstaller) {
    private val nameRule = Regex("^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$")
    private val snapshots get() = File(context.filesDir, "linux/snapshots")

    fun list(): List<Map<String, Any?>> = snapshots.listFiles()?.filter { it.isDirectory }?.map {
        mapOf("name" to it.name, "bytes" to dirSize(it), "createdAt" to it.lastModified())
    } ?: emptyList()

    fun create(name: String): Map<String, Any?> {
        if (!nameRule.matches(name)) return mapOf("ok" to false, "code" to "invalid_name")
        val src = installer.rootfsDir
        if (!src.isDirectory) return mapOf("ok" to false, "code" to "rootfs_not_installed")
        val dst = File(snapshots, name)
        if (dst.exists()) return mapOf("ok" to false, "code" to "snapshot_exists")
        return try {
            src.copyRecursively(dst, overwrite = false)
            mapOf("ok" to true, "name" to name, "bytes" to dirSize(dst))
        } catch (e: Exception) {
            dst.deleteRecursively()
            mapOf("ok" to false, "code" to e.javaClass.simpleName)
        }
    }

    fun restore(name: String): Map<String, Any?> {
        if (!nameRule.matches(name)) return mapOf("ok" to false, "code" to "invalid_name")
        val snap = File(snapshots, name)
        if (!snap.isDirectory) return mapOf("ok" to false, "code" to "snapshot_missing")
        val target = installer.rootfsDir
        val backup = File(installer.targetDir, "rootfs.before-restore-${System.currentTimeMillis()}")
        var backedUp = false
        return try {
            if (target.exists()) {
                if (!target.renameTo(backup)) return mapOf("ok" to false, "code" to "backup_failed")
                backedUp = true
            }
            snap.copyRecursively(target, overwrite = true)
            backup.deleteRecursively()
            mapOf("ok" to true, "name" to name)
        } catch (e: Exception) {
            // 复制中途失败时把半截 rootfs 删掉、换回备份，否则一次失败的恢复会永久丢掉原系统。
            if (backedUp && backup.exists()) {
                target.deleteRecursively()
                backup.renameTo(target)
            }
            mapOf("ok" to false, "code" to e.javaClass.simpleName)
        }
    }

    private fun dirSize(dir: File): Long = dir.walkTopDown().filter { it.isFile }.sumOf { it.length() }
}
