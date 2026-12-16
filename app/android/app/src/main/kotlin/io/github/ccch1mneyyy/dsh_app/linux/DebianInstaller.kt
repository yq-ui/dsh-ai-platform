package io.github.ccch1mneyyy.dsh_app.linux

import android.content.Context
import io.github.ccch1mneyyy.dsh_app.runtime.AssetSeekableInputStream
import io.github.ccch1mneyyy.dsh_app.runtime.FileSeekableInputStream
import io.github.ccch1mneyyy.dsh_app.runtime.ParallelXZInputStream
import io.github.ccch1mneyyy.dsh_app.runtime.TarExtractor
import java.io.File
import java.io.FileInputStream
import java.io.RandomAccessFile
import java.security.MessageDigest
import java.util.UUID

/** Debian 13 ARM64 RootFS 的固定清单。与 runtime/rootfs/debian13.json 保持一致。 */
object Debian13Manifest {
    const val SHA256 = "d292be85fbc8c85bbfd96b0344def9ae1f17d2abfc40574a83ba4f850616ee3a"
    const val BYTES = 242424776L
    const val VERSION = "13"
    const val CODENAME = "trixie"
    val REQUIRED = listOf(
        "etc/os-release", "var/lib/dpkg/status", "bin/bash", "usr/bin/apt-get",
        "usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1",
    )
    // 完整版必须带内置桌面组件；只有基础系统的旧安装会被视为未安装并自动升级。
    val DESKTOP = listOf(
        "usr/bin/xfce4-session", "usr/bin/Xvfb", "usr/bin/xdotool", "usr/bin/pgrep",
    )
    const val LOADER = "usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1"
}

data class InstallResult(val ok: Boolean, val code: String, val rootfs: String? = null)

/**
 * 分阶段安装：校验 → 解压到 staging → 验证 → 原子改名。
 * 不触碰现有的 files/runtime/rootfs；旧的基础版 files/linux/debian13 会作为升级对象备份后替换。
 * xz 走 2 线程 ParallelXZInputStream（与引擎运行时的 rootfs 安装同一套），不再用单线程 XZInputStream。
 */
class DebianInstaller(private val context: Context) {
    private val linuxRoot get() = File(context.filesDir, "linux")
    val targetDir get() = File(linuxRoot, "debian13")
    val rootfsDir get() = File(targetDir, "rootfs")

    fun installed(): Boolean =
        File(rootfsDir, "etc/os-release").isFile &&
            Debian13Manifest.DESKTOP.all { File(rootfsDir, it).isFile }

    fun status(): Map<String, Any?> = mapOf(
        "installed" to installed(),
        "rootfs" to rootfsDir.absolutePath,
        "version" to if (installed()) Debian13Manifest.VERSION else null,
        "codename" to if (installed()) Debian13Manifest.CODENAME else null,
    )

    /** 从本地归档安装（手动兜底）。 */
    fun install(archive: File, onProgress: (Long, Long) -> Unit): InstallResult {
        if (installed()) return InstallResult(false, "already_installed")
        if (!archive.isFile) return InstallResult(false, "archive_missing")
        if (archive.length() != Debian13Manifest.BYTES) return InstallResult(false, "size_mismatch")
        val digest = sha256(archive) ?: return InstallResult(false, "hash_read_failed")
        if (!digest.equals(Debian13Manifest.SHA256, ignoreCase = true)) {
            return InstallResult(false, "sha256_mismatch")
        }
        val staging = newStaging()
        val root = File(staging, "rootfs")
        if (!root.mkdirs()) return InstallResult(false, "staging_failed")
        try {
            onProgress(0, archive.length())
            val progress: (Long) -> Unit = { read -> onProgress(read, archive.length()) }
            if (archive.name.endsWith(".xz") && archive.length() > 0) {
                val decoded = ParallelXZInputStream.open(
                    { FileSeekableInputStream(RandomAccessFile(archive, "r")) }, progress,
                )
                TarExtractor(root, cleanTarget = true, onProgress = progress).extractDecoded(decoded)
            } else {
                FileInputStream(archive).use { input ->
                    TarExtractor(root, cleanTarget = true, onProgress = progress).extract(input, archive.name)
                }
            }
            return activate(staging, root)
        } catch (e: Exception) {
            return InstallResult(false, e.javaClass.simpleName)
        } finally {
            if (staging.exists() && staging != targetDir) staging.deleteRecursively()
        }
    }

    /** 直接从 APK 资产解压内置 rootfs：不复制 242MB 到 cache，xz 多线程解压。 */
    fun installBundled(assetPath: String, onProgress: (Long, Long) -> Unit): InstallResult {
        if (installed()) return InstallResult(false, "already_installed")
        val size = try {
            context.assets.openFd(assetPath).use { it.length }
        } catch (e: Exception) {
            return InstallResult(false, "asset_missing")
        }
        if (size != Debian13Manifest.BYTES) return InstallResult(false, "size_mismatch")
        onProgress(0, size)
        val digest = try {
            val md = MessageDigest.getInstance("SHA-256")
            context.assets.open(assetPath).use { input ->
                val buffer = ByteArray(1 shl 16)
                while (true) {
                    val n = input.read(buffer)
                    if (n <= 0) break
                    md.update(buffer, 0, n)
                }
            }
            md.digest().joinToString("") { "%02x".format(it) }
        } catch (e: Exception) {
            return InstallResult(false, "hash_read_failed")
        }
        if (!digest.equals(Debian13Manifest.SHA256, ignoreCase = true)) return InstallResult(false, "sha256_mismatch")
        val staging = newStaging()
        val root = File(staging, "rootfs")
        if (!root.mkdirs()) return InstallResult(false, "staging_failed")
        try {
            onProgress(0, size)
            val progress: (Long) -> Unit = { read -> onProgress(read, size) }
            if (assetPath.endsWith(".xz")) {
                val decoded = ParallelXZInputStream.open(
                    { AssetSeekableInputStream(context.assets.openFd(assetPath)) }, progress,
                )
                TarExtractor(root, cleanTarget = true, onProgress = progress).extractDecoded(decoded)
            } else {
                context.assets.open(assetPath).use { input ->
                    TarExtractor(root, cleanTarget = true, onProgress = progress).extract(input, assetPath)
                }
            }
            return activate(staging, root)
        } catch (e: Exception) {
            return InstallResult(false, e.javaClass.simpleName)
        } finally {
            if (staging.exists() && staging != targetDir) staging.deleteRecursively()
        }
    }

    private fun newStaging(): File = File(linuxRoot, "debian13.staging.${UUID.randomUUID().toString().take(8)}")

    /** 校验已解压的 staging，并原子替换目标目录（旧安装先改名备份，成功后删除）。 */
    private fun activate(staging: File, root: File): InstallResult {
        val missing = Debian13Manifest.REQUIRED.filter { !File(root, it).isFile }
        if (missing.isNotEmpty()) return InstallResult(false, "missing:${missing.joinToString(",")}")
        if (!isDebian13(root)) return InstallResult(false, "not_debian_13")
        if (!isAarch64Loader(File(root, Debian13Manifest.LOADER))) return InstallResult(false, "loader_not_aarch64")
        if (Debian13Manifest.DESKTOP.any { !File(root, it).isFile }) return InstallResult(false, "desktop_missing")
        var backup: File? = null
        if (targetDir.exists()) {
            val old = File(linuxRoot, "debian13.old.${UUID.randomUUID().toString().take(8)}")
            if (!targetDir.renameTo(old)) return InstallResult(false, "activate_failed")
            backup = old
        }
        if (!staging.renameTo(targetDir)) {
            if (backup != null && !targetDir.exists()) backup.renameTo(targetDir)
            return InstallResult(false, "activate_failed")
        }
        backup?.deleteRecursively()
        return InstallResult(true, "ok", rootfsDir.absolutePath)
    }

    private fun isDebian13(root: File): Boolean {
        val os = File(root, "etc/os-release")
        if (!os.isFile) return false
        val text = try { os.readText() } catch (_: Exception) { return false }
        val fields = parseOsRelease(text)
        return fields["ID"] == "debian" && fields["VERSION_ID"] == Debian13Manifest.VERSION
    }

    private fun isAarch64Loader(file: File): Boolean {
        if (!file.isFile) return false
        val header = ByteArray(20)
        return try {
            FileInputStream(file).use { input ->
                if (input.read(header) < 20) return false
            }
            header[0].toInt() == 0x7f && header[1].toInt() == 0x45 &&
                header[2].toInt() == 0x4c && header[3].toInt() == 0x46 &&
                header[4].toInt() == 2 && header[5].toInt() == 1 &&
                (header[18].toInt() and 0xff) == 183 && header[19].toInt() == 0
        } catch (_: Exception) {
            false
        }
    }

    private fun sha256(file: File): String? = try {
        val digest = MessageDigest.getInstance("SHA-256")
        FileInputStream(file).use { input ->
            val buffer = ByteArray(1 shl 16)
            while (true) {
                val n = input.read(buffer)
                if (n <= 0) break
                digest.update(buffer, 0, n)
            }
        }
        digest.digest().joinToString("") { "%02x".format(it) }
    } catch (_: Exception) {
        null
    }

    companion object {
        fun parseOsRelease(text: String): Map<String, String> {
            val out = mutableMapOf<String, String>()
            for (raw in text.lineSequence()) {
                val line = raw.trim()
                if (line.isEmpty() || line.startsWith("#")) continue
                val idx = line.indexOf('=')
                if (idx <= 0) continue
                val key = line.substring(0, idx).trim()
                if (!key.all { it.isLetterOrDigit() || it == '_' }) continue
                out[key] = line.substring(idx + 1).trim().trim('"').trim('\'')
            }
            return out
        }
    }
}
