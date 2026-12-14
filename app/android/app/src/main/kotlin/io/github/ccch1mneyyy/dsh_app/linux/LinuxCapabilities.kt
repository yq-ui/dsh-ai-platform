package io.github.ccch1mneyyy.dsh_app.linux

import android.content.Context
import android.os.Build
import java.io.File

/** 设备能力探测结果。Linux 运行模式由这些字段决定，不凭猜测。 */
data class LinuxCapabilities(
    val rootAvailable: Boolean = false,
    val selinuxEnforcing: Boolean = false,
    val mountNamespaceIsolated: Boolean = false,
    val pidNamespaceAvailable: Boolean = false,
    val userNamespaceAvailable: Boolean = false,
    val chrootExecWorks: Boolean = false,
    val kvmAvailable: Boolean = false,
    val abi: String = "",
    val androidRelease: String = "",
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "rootAvailable" to rootAvailable,
        "selinuxEnforcing" to selinuxEnforcing,
        "mountNamespaceIsolated" to mountNamespaceIsolated,
        "pidNamespaceAvailable" to pidNamespaceAvailable,
        "userNamespaceAvailable" to userNamespaceAvailable,
        "chrootExecWorks" to chrootExecWorks,
        "kvmAvailable" to kvmAvailable,
        "abi" to abi,
        "androidRelease" to androidRelease,
    )

    /** 与 runtime/linux/runtime-policy.mjs 的 chooseMode 规则一致。 */
    fun selectedMode(): String {
        if (!rootAvailable) return "proot"
        val isolated = mountNamespaceIsolated && pidNamespaceAvailable &&
            userNamespaceAvailable && chrootExecWorks && selinuxEnforcing
        return if (isolated) "chroot" else "proot"
    }
}

object LinuxCapabilitiesProbe {
    /** 非特权部分的探测；root 相关字段由 LinuxRootHelper 的 probe 结果补齐。 */
    fun local(context: Context): LinuxCapabilities {
        val abi = Build.SUPPORTED_ABIS.firstOrNull() ?: ""
        val release = Build.VERSION.RELEASE ?: ""
        val selinux = readText("/sys/fs/selinux/enforce")?.trim() == "1"
        val kvm = File("/dev/kvm").exists()
        return LinuxCapabilities(selinuxEnforcing = selinux, kvmAvailable = kvm, abi = abi, androidRelease = release)
    }

    private fun readText(path: String): String? = try {
        File(path).readText()
    } catch (_: Exception) {
        null
    }
}
