package io.github.ccch1mneyyy.dsh_app.linux

import android.content.Context
import io.github.ccch1mneyyy.dsh_app.runtime.TarExtractor
import java.io.File
import java.io.FileInputStream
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
    const val LOADER = "usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1"
}

data class InstallResult(val ok: Boolean, val code: String, val rootfs: String? = null)

/**
 * 分阶段安装：校验 → 解压到 staging → 验证 → 原子改名。
 * 不覆盖已有安装，不触碰现有的 files/runtime/rootfs。
 */
class DebianInstaller(private val context: Context) {
    private val linuxRoot get() = File(context.filesDir, "linux")
    val targetDir get() = File(linuxRoot, "debian13")
    val rootfsDir get() = File(targetDir, "rootfs")

    /** 完整版必须带内置桌面组件；只有基础系统的旧安装会被视为未安装并自动升级。 */
    fun installed(): Boolean =
        File(rootfsDir, "etc/os-release").isFile &&
            File(rootfsDir, "usr/bin/xfce4-session").isFile &&
            File(rootfsDir, "usr/bin/Xvfb").isFile &&
            File(rootfsDir, "usr/bin/xdotool").isFile &&
            File(rootfsDir, "usr/bin/pgrep").isFile

    fun status(): Map<String, Any?> = mapOf(
        "installed" to installed(),
        "rootfs" to rootfsDir.absolutePath,
        "version" to if (installed()) Debian13Manifest.VERSION else null,
        "codename" to if (installed()) Debian13Manifest.CODENAME else null,
    )

    fun install(archive: File, onProgress: (Long, Long) -> Unit): InstallResult {
        if (installed()) return InstallResult(false, "already_installed")
        if (!archive.isFile) return InstallResult(false, "archive_missing")
        if (archive.length() != Debian13Manifest.BYTES) return InstallResult(false, "size_mismatch")
        val digest = sha256(archive) ?: return InstallResult(false, "hash_read_failed")
        if (!digest.equals(Debian13Manifest.SHA256, ignoreCase = true)) {
            return InstallResult(false, "sha256_mismatch")
        }
        val staging = File(linuxRoot, "debian13.staging.${UUID.randomUUID().toString().take(8)}")
        val root = File(staging, "rootfs")
        if (!root.mkdirs()) return InstallResult(false, "staging_failed")
        try {
            FileInputStream(archive).use { input ->
                TarExtractor(root, onProgress = { read -> onProgress(read, archive.length()) }).extract(input, archive.name)
            }
            val missing = Debian13Manifest.REQUIRED.filter { !File(root, it).isFile }
            if (missing.isNotEmpty()) return InstallResult(false, "missing:${missing.joinToString(",")}")
            if (!isDebian13(root)) return InstallResult(false, "not_debian_13")
            if (!isAarch64Loader(File(root, Debian13Manifest.LOADER))) return InstallResult(false, "loader_not_aarch64")
            // 旧版本 rootfs（例如未预装桌面的 85MB 基础版）在这里作为升级对象：
            // 先改名为备份，新 rootfs 激活成功再删除，失败则换回旧目录。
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
        } catch (e: Exception) {
            return InstallResult(false, e.javaClass.simpleName)
        } finally {
            if (staging.exists() && staging != targetDir) staging.deleteRecursively()
        }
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
