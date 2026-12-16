/// Linux 工作台数据模型（与 MethodChannel dsh/linux 返回的 Map 对应）。
class LinuxCapabilities {
  const LinuxCapabilities({
    this.rootAvailable = false,
    this.selinuxEnforcing = false,
    this.mountNamespaceIsolated = false,
    this.pidNamespaceAvailable = false,
    this.userNamespaceAvailable = false,
    this.chrootExecWorks = false,
    this.kvmAvailable = false,
    this.abi = '',
    this.androidRelease = '',
    this.selectedMode = 'proot',
    this.rootChannel = '',
    this.rootError = '',
    this.rootAttempts = '',
    this.nativeReady = false,
    this.nativeRootfs = '',
    this.fullRootfs = '',
  });

  final bool rootAvailable;
  final bool selinuxEnforcing;
  final bool mountNamespaceIsolated;
  final bool pidNamespaceAvailable;
  final bool userNamespaceAvailable;
  final bool chrootExecWorks;
  final bool kvmAvailable;
  final String abi;
  final String androidRelease;
  final String selectedMode;
  final String rootChannel;
  final String rootError;
  final String rootAttempts;
  final bool nativeReady;
  final String nativeRootfs;
  final String fullRootfs;

  static bool _b(Object? v) => v == true;
  static String _s(Object? v, [String fallback = '']) =>
      v is String ? v : fallback;

  factory LinuxCapabilities.fromMap(Map<Object?, Object?> raw) =>
      LinuxCapabilities(
        rootAvailable: _b(raw['rootAvailable']),
        selinuxEnforcing: _b(raw['selinuxEnforcing']),
        mountNamespaceIsolated: _b(raw['mountNamespaceIsolated']),
        pidNamespaceAvailable: _b(raw['pidNamespaceAvailable']),
        userNamespaceAvailable: _b(raw['userNamespaceAvailable']),
        chrootExecWorks: _b(raw['chrootExecWorks']),
        kvmAvailable: _b(raw['kvmAvailable']),
        abi: _s(raw['abi']),
        androidRelease: _s(raw['androidRelease']),
        selectedMode: _s(raw['selectedMode'], 'proot'),
        rootChannel: _s(raw['rootChannel']),
        rootError: _s(raw['rootError']),
        rootAttempts: _s(raw['rootAttempts']),
        nativeReady: _b(raw['nativeReady']),
        nativeRootfs: _s(raw['nativeRootfs']),
        fullRootfs: _s(raw['fullRootfs']),
      );
}

class LinuxSession {
  const LinuxSession({
    required this.id,
    required this.mode,
    required this.rootfs,
  });
  final String id;
  final String mode;
  final String rootfs;

  static LinuxSession? fromMap(Map<Object?, Object?> raw) {
    final id = raw['session'];
    if (id is! String || id.isEmpty) return null;
    return LinuxSession(
      id: id,
      mode: raw['mode'] is String ? raw['mode'] as String : 'proot',
      rootfs: raw['rootfs'] is String ? raw['rootfs'] as String : '',
    );
  }
}

class LinuxExecResult {
  const LinuxExecResult({
    this.ok = false,
    this.code = 'error',
    this.exitCode,
    this.stdout = '',
    this.stderr = '',
  });
  final bool ok;
  final String code;
  final int? exitCode;
  final String stdout;
  final String stderr;

  factory LinuxExecResult.fromMap(Map<Object?, Object?> raw) => LinuxExecResult(
    ok: raw['ok'] == true,
    code: raw['ok'] == true
        ? 'ok'
        : (raw['code'] is String ? raw['code'] as String : 'failed'),
    exitCode: raw['exitCode'] is num ? (raw['exitCode'] as num).toInt() : null,
    stdout: raw['stdout'] is String ? raw['stdout'] as String : '',
    stderr: raw['stderr'] is String ? raw['stderr'] as String : '',
  );
}

class LinuxRootfsStatus {
  const LinuxRootfsStatus({
    this.installed = false,
    this.rootfs = '',
    this.version,
    this.codename,
  });
  final bool installed;
  final String rootfs;
  final String? version;
  final String? codename;

  factory LinuxRootfsStatus.fromMap(Map<Object?, Object?> raw) =>
      LinuxRootfsStatus(
        installed: raw['installed'] == true,
        rootfs: raw['rootfs'] is String ? raw['rootfs'] as String : '',
        version: raw['version'] as String?,
        codename: raw['codename'] as String?,
      );
}

/// 一次“一键启动”的结果：明确告诉界面现在跑的是哪套系统、有没有用完整版。
class LinuxReady {
  const LinuxReady({
    required this.ok,
    required this.full,
    required this.os,
    required this.mode,
    this.sessionId = '',
    this.rootfs = '',
    this.code = 'ok',
  });

  final bool ok;
  final bool full;
  final String os;
  final String mode;
  final String sessionId;
  final String rootfs;
  final String code;

  factory LinuxReady.fromMap(Map<Object?, Object?> raw) => LinuxReady(
    ok: raw['ok'] == true,
    full: raw['full'] == true,
    os: raw['os'] is String ? raw['os'] as String : '',
    mode: raw['mode'] is String ? raw['mode'] as String : 'proot',
    sessionId: raw['session'] is String ? raw['session'] as String : '',
    rootfs: raw['rootfs'] is String ? raw['rootfs'] as String : '',
    code: raw['code'] is String
        ? raw['code'] as String
        : (raw['ok'] == true ? 'ok' : 'failed'),
  );
}
